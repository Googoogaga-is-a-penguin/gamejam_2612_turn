extends Node3D
## Generic level still / camera-path capture + performance driver.
##
## Spawned by ui/menu/menu.gd when "--rooftop-capture" is in the user args.
## Lives directly under the scene tree root so it survives TurnSession scene
## switches.  It drives its own Camera3D, freezes gameplay (optional) and
## writes PNGs + manifest.json.
##
## Example:
##   DISPLAY=:10 godot --path main -- --rooftop-capture \
##       --capture-level=hangar --capture-out=/tmp/cap \
##       --capture-shots=/tmp/shots.json --capture-bench-seconds=5
##
## Args (all parsed from OS.get_cmdline_user_args):
##   --rooftop-capture               enable (checked by menu.gd)
##   --capture-level=<level_id>      level_catalog id, e.g. hangar
##   --capture-out=<dir>             output directory (default user://captures/<level>)
##   --capture-shots=<json>          [{name, position:[x,y,z], target:[x,y,z], fov?, wait?}]
##   --capture-size=WxH              default 1920x1080
##   --capture-wait=<sec>            load+settle budget, default 45, max 120
##   --capture-force-after=<sec>     debug: continue if loading overlay persists N s after scene ready
##   --capture-hud=0|1               default 0 (hide HUD / debug layers)
##   --capture-freeze=0|1            default 1 (pause gameplay, keep rendering)
##   --capture-path=<json>           [{position,target,fov?,duration?}] camera path
##   --capture-bench-seconds=<n>     path sampling seconds (2s warmup excluded)
##   --capture-bench-ablate=<list>   hide modules (e.g. city,central,fx) and re-run bench
##   --capture-shot-warmup=<sec>     per-shot warmup seconds (default 2.0)
##   --capture-shot-warmup-frames=<n> per-shot warmup frames (default 60)
##   --capture-shot-seconds=<sec>    steady-state sample window per shot (default 5.0)
##   --capture-shot-frames=<n>       minimum sampled frames per shot (default 30)
##   --capture-shot-every=<sec>      path mode: save a PNG every N seconds (0=off)
##   --capture-skip-intro=0|1        default 1: finish level intro cinematic
##   --capture-quit=0|1              default 1
##   --rooftop-autotest              wait for level.autotest_result PASS/FAIL, then exit
##
## Preview mode (no level needed):
##   --rooftop-preview=res://x.tscn  load any scene, auto 4 cameras around its AABB
##   --preview-env=0|1               default 1: dark rainy-night env + lights
##   --preview-ground=0|1            default 1: wet ground plane under the AABB

const Catalog = preload("res://core/level_catalog.gd")

const PREFIX := "[capture] "
const WARMUP_SECONDS := 2.0
const WORLD_TO_M := 0.547  # 1 world unit = 0.547 m (city streamer works in metres)
const DEFAULT_CAPTURE_WAIT := 45.0
const MAX_CAPTURE_WAIT := 120.0
const SETTLE_MIN_MS := 2000
const SETTLE_MAX_MS := 4000
const SETTLE_STREAM_MAX_MS := 120000

var _args := {}
var _level_id := ""
var _level_index := -1
var _out_dir := ""
var _shots_path := ""
var _path_path := ""
var _preview_scene := ""
var _preview_env := true
var _preview_ground := true
var _autotest := false
var _autotest_flag_logged := false
var _size := Vector2i(1920, 1080)
var _hud_on := false
var _freeze := true
var _skip_intro := true
var _quit_when_done := true
var _bench_seconds := 0.0
var _shot_every := 0.0
var _capture_wait := DEFAULT_CAPTURE_WAIT
var _force_after := 0.0
var _load_deadline_ms := 0
var _load_started_ms := 0
var _shot_warmup_seconds := 2.0
var _shot_warmup_frames := 60
var _shot_sample_seconds := 5.0
var _shot_sample_frames := 30
var _bench_ablate: Array = []
var _gpu_timing_enabled := false

var _cam: Camera3D
var _scene: Node = null
var _manifest := {}
var _started_usec := 0
var _path_saved := 0
var _hidden_layers: Array = []
var _shot_entries: Array = []
var _path_entries: Array = []
var _failed := false
var _manifest_written := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""


func _ready() -> void:
	_started_usec = Time.get_ticks_usec()
	_disable_focus_pause()
	print(PREFIX, "driver ready, args: ", _args)
	_run.call_deferred()


func _session() -> Node:
	return get_node_or_null("/root/TurnSession")


## 采集窗口在独立桌面上经常失焦；TurnSession 默认会因此弹出暂停菜单并
## 把 get_tree().paused 置 true。这里断开它的焦点失焦回调并清掉已有暂停层，
## 避免暂停 UI 混进截图。只动驱动自己的运行时状态，不改游戏逻辑。
func _disable_focus_pause() -> void:
	var s := _session()
	if s == null:
		return
	var win := get_window()
	var cb := Callable(s, "_pause_on_focus_loss")
	if win.focus_exited.is_connected(cb):
		win.focus_exited.disconnect(cb)
		print(PREFIX, "focus-loss auto-pause disabled")
	_ensure_no_pause()


func _ensure_no_pause() -> void:
	var s := _session()
	if s == null:
		return
	var menu = s.get("_pause_menu")
	if menu != null and is_instance_valid(menu):
		s.call("_close_pause")
		print(PREFIX, "closed an open pause menu before capture")
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if String(n.name) == "PauseMenu" and is_instance_valid(n):
			n.queue_free()
			print(PREFIX, "freed stale PauseMenu layer")
	if get_tree().paused:
		get_tree().paused = false
		print(PREFIX, "cleared SceneTree.paused")
	if not _hud_on and _scene != null:
		_hide_canvas_layers()


func _run() -> void:
	if not _parse_config():
		return

	_cam = Camera3D.new()
	_cam.name = "CaptureCamera"
	_cam.near = 0.05
	_cam.far = 20000.0
	_cam.fov = 70.0
	# 与游戏主相机一致：层 2 是墙影投影用的影子替身，主相机不渲染
	_cam.cull_mask = 0xFFFFF & ~(1 << 1)
	add_child(_cam)

	print(PREFIX, "setting window %dx%d (mode was %d)" % [_size.x, _size.y, get_window().mode])
	if not await _setup_window():
		return

	if _preview_scene != "":
		if not await _run_preview():
			return
		_write_manifest()
		print(PREFIX, "preview done in %.2fs -> %s" % [
			(Time.get_ticks_usec() - _started_usec) / 1000000.0, _out_dir])
		if _quit_when_done:
			get_tree().quit(0)
		return

	var t_load := Time.get_ticks_msec()
	var s := _session()
	if s == null:
		_fail("TurnSession autoload not found at /root/TurnSession")
		return
	s.call("open_level", _level_index)
	if not await _wait_for_level():
		return
	print(PREFIX, "level loaded in %d ms" % [Time.get_ticks_msec() - t_load])

	_scene = get_tree().current_scene
	if _autotest:
		await _run_autotest()
		return
	if _skip_intro:
		_skip_level_intro()
	_ensure_no_pause()
	print(PREFIX, "waiting for scene settle before freeze...")
	await _settle_scene()
	_ensure_no_pause()
	if _hud_on == false:
		_hide_hud()
	_enable_gpu_timing()
	await get_tree().process_frame
	await get_tree().process_frame

	if not _take_over_camera():
		return
	if _freeze:
		_freeze_world()
	await get_tree().process_frame
	_ensure_no_pause()
	_record_scene_stats()
	await get_tree().process_frame

	if _freeze:
		print(PREFIX, "world frozen (player/level/camera process disabled)")
	else:
		print(PREFIX, "--capture-freeze=0: level logic keeps running")

	if _shots_path != "":
		if not _load_configured_shots():
			return
	elif _path_path == "":
		_shot_entries = _auto_shots()

	if not _shot_entries.is_empty():
		if not await _capture_stills():
			return

	if _path_path != "" or _bench_seconds > 0.0:
		if _path_path != "":
			if not _load_configured_path():
				return
		elif not _shot_entries.is_empty():
			_path_entries = _shot_entries.duplicate(true)
		else:
			_path_entries = _auto_shots()
		if _path_entries.size() < 2:
			_fail("camera path needs at least 2 points, got %d" % _path_entries.size())
			return
		if not await _run_path_bench():
			return

	_write_manifest()
	print(PREFIX, "done in %.2fs -> %s" % [
		(Time.get_ticks_usec() - _started_usec) / 1000000.0, _out_dir])
	if _quit_when_done:
		get_tree().quit(0)


# ------------------------------------------------------------------ config

func _parse_config() -> bool:
	if DisplayServer.get_name() == "headless":
		_fail("headless display cannot produce screenshots; run with a real GPU display")
		return false
	_preview_scene = String(_args.get("rooftop-preview", ""))
	_autotest = _args.has("rooftop-autotest")
	if _autotest and _preview_scene != "":
		_fail("--rooftop-autotest cannot be combined with --rooftop-preview")
		return false
	var base_name := ""
	if _preview_scene != "":
		if not ResourceLoader.exists(_preview_scene):
			_fail("preview scene does not exist: %s" % _preview_scene)
			return false
		base_name = _preview_scene.get_file().get_basename()
	else:
		_level_id = String(_args.get("capture-level", ""))
		if _level_id.is_empty():
			_fail("--capture-level=<level_id> is required (e.g. --capture-level=hangar)")
			return false
		_level_index = Catalog.index_for_id(_level_id)
		if _level_index < 0:
			var ids: Array = []
			for i in Catalog.level_count():
				ids.append(Catalog.level_id(i))
			_fail("unknown level id '%s'; known ids: %s" % [_level_id, ", ".join(ids)])
			return false
		base_name = _level_id

	var size_arg := String(_args.get("capture-size", "1920x1080"))
	var parts := size_arg.to_lower().split("x", false, 1)
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		_fail("bad --capture-size='%s' (expected WxH, e.g. 1920x1080)" % size_arg)
		return false
	_size = Vector2i(int(parts[0]), int(parts[1]))
	if _size.x < 64 or _size.y < 64:
		_fail("--capture-size too small: %s" % size_arg)
		return false

	_out_dir = String(_args.get("capture-out", "user://captures/%s" % base_name))
	_out_dir = ProjectSettings.globalize_path(_out_dir) if _out_dir.begins_with("user://") or _out_dir.begins_with("res://") else _out_dir
	var mk := DirAccess.make_dir_recursive_absolute(_out_dir)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		_fail("cannot create output directory '%s': %s" % [_out_dir, error_string(mk)])
		return false

	_shots_path = String(_args.get("capture-shots", ""))
	_path_path = String(_args.get("capture-path", ""))
	_preview_env = _bool_arg("preview-env", true)
	_preview_ground = _bool_arg("preview-ground", true)
	_hud_on = _bool_arg("capture-hud", false)
	_freeze = _bool_arg("capture-freeze", true)
	_skip_intro = _bool_arg("capture-skip-intro", true)
	_quit_when_done = _bool_arg("capture-quit", true)
	_bench_seconds = maxf(0.0, float(_args.get("capture-bench-seconds", "0")))
	_shot_every = maxf(0.0, float(_args.get("capture-shot-every", "0")))
	_capture_wait = clampf(float(_args.get("capture-wait", str(DEFAULT_CAPTURE_WAIT))), 1.0, MAX_CAPTURE_WAIT)
	if _args.has("capture-load-timeout"):
		_capture_wait = clampf(float(_args["capture-load-timeout"]), 1.0, MAX_CAPTURE_WAIT)
	_force_after = clampf(float(_args.get("capture-force-after", "0")), 0.0, MAX_CAPTURE_WAIT)
	_shot_warmup_seconds = clampf(float(_args.get("capture-shot-warmup", "2.0")), 0.0, 30.0)
	_shot_warmup_frames = clampi(int(_args.get("capture-shot-warmup-frames", "60")), 0, 600)
	_shot_sample_seconds = clampf(float(_args.get("capture-shot-seconds", "5.0")), 0.5, 60.0)
	_shot_sample_frames = clampi(int(_args.get("capture-shot-frames", "30")), 1, 3000)
	_bench_ablate.clear()
	for token in String(_args.get("capture-bench-ablate", "")).split(",", false):
		var t := token.strip_edges()
		if not t.is_empty() and not _bench_ablate.has(t):
			_bench_ablate.append(t)

	for p in [_shots_path, _path_path]:
		if p != "" and not FileAccess.file_exists(p):
			_fail("input file not found: %s" % p)
			return false

	if _preview_scene != "":
		print(PREFIX, "preview=%s out=%s size=%dx%d hud=%s freeze=%s env=%s ground=%s" % [
			_preview_scene, _out_dir, _size.x, _size.y,
			str(_hud_on), str(_freeze), str(_preview_env), str(_preview_ground)])
	else:
		print(PREFIX, "level=%s (#%d) out=%s size=%dx%d hud=%s freeze=%s wait=%.1fs shots=%s path=%s bench=%s ablate=%s" % [
			_level_id, _level_index, _out_dir, _size.x, _size.y,
			str(_hud_on), str(_freeze), _capture_wait, _shots_path, _path_path, str(_bench_seconds), str(_bench_ablate)])

	_manifest = {
		"tool": "rooftop_capture",
		"mode": "autotest" if _autotest else ("preview" if _preview_scene != "" else "level"),
		"engine": Engine.get_version_info(),
		"started_at": Time.get_datetime_string_from_system(true),
		"started_unix": Time.get_unix_time_from_system(),
		"requested_size": [_size.x, _size.y],
		"capture_wait": _capture_wait,
		"force_after": _force_after,
		"shot_warmup_seconds": _shot_warmup_seconds,
		"shot_warmup_frames": _shot_warmup_frames,
		"shot_sample_seconds": _shot_sample_seconds,
		"shot_sample_frames": _shot_sample_frames,
		"bench_ablate": _bench_ablate,
		"hud": _hud_on,
		"frozen": _freeze,
		"shots": [],
		"path_shots": [],
	}
	if _preview_scene != "":
		_manifest["preview_scene"] = _preview_scene
		_manifest["preview_env"] = _preview_env
	else:
		_manifest["level_id"] = _level_id
		_manifest["level_name"] = String(Catalog.get_entry(_level_index)[0])
		_manifest["level_index"] = _level_index
	return true


func _bool_arg(key: String, default_value: bool) -> bool:
	if not _args.has(key):
		return default_value
	var v := String(_args[key]).strip_edges().to_lower()
	return v not in ["0", "false", "no", "off", ""]


func _setup_window() -> bool:
	var win := get_window()
	if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	win.size = _size
	win.position = Vector2i(80, 60)
	for i in 12:
		await get_tree().process_frame
		if win.size == _size:
			print(PREFIX, "window size confirmed %dx%d, vsync=off" % [win.size.x, win.size.y])
			return true
		win.size = _size
	_fail("window size is %s, expected %s (could not resize)" % [str(win.size), str(_size)])
	return false


func _wait_for_level() -> bool:
	var s := _session()
	if s == null:
		_fail("TurnSession autoload not found at /root/TurnSession")
		return false
	_load_started_ms = Time.get_ticks_msec()
	_load_deadline_ms = _load_started_ms + int(round(_capture_wait * 1000.0))
	var last_note := 0
	var ready_since := -1
	while true:
		await get_tree().process_frame
		_ensure_autotest_no_quit()
		var now := Time.get_ticks_msec()
		var cur := get_tree().current_scene
		var loading = s.get("_loading")
		var scene_ready := int(s.call("active_level_index")) == _level_index and cur != null \
				and cur.get("level") != null and cur.get("player") != null \
				and cur.get("hud") != null
		if scene_ready:
			if loading == null:
				await get_tree().process_frame
				print(PREFIX, "scene ready, loading overlay gone (%d ms)" % [now - _load_started_ms])
				return true
			if ready_since < 0:
				ready_since = now
			elif _force_after > 0.0 and now - ready_since >= int(_force_after * 1000.0):
				print(PREFIX, "WARNING: loading overlay still present %.1fs after scene ready; forcing continue (--capture-force-after=%.1f). Debug only, not final acceptance." % [
					(now - ready_since) / 1000.0, _force_after])
				_manifest["forced_after_loading"] = true
				return true
		else:
			ready_since = -1
		var elapsed := now - _load_started_ms
		if elapsed - last_note >= 2000:
			last_note = elapsed
			var stage := ""
			if loading != null and loading.get("_stage_text") != null:
				stage = String(loading.get("_stage_text"))
			print(PREFIX, "waiting for level... %d ms (active=%d/%d scene=%s level=%s player=%s hud=%s loading=%s %s)" % [
				elapsed, int(s.call("active_level_index")), _level_index,
				"ok" if cur != null else "null",
				"ok" if (cur != null and cur.get("level") != null) else "missing",
				"ok" if (cur != null and cur.get("player") != null) else "missing",
				"ok" if (cur != null and cur.get("hud") != null) else "missing",
				"yes" if loading != null else "no", stage])
		if now > _load_deadline_ms:
			_fail("timed out after %.0fs (--capture-wait) waiting for level '%s'" % [
				_capture_wait, _level_id])
			return false
	return false


## 加载完成后再给流式模块（城市 chunk）一点时间。至少 2s；若检测到
## pending_chunks/is_ready_around，则等到 pending=0 或 --capture-wait 预算耗尽。
func _settle_scene() -> bool:
	var streamers := _find_streamers()
	var start := Time.get_ticks_msec()
	var min_ms := SETTLE_MIN_MS
	var max_ms := SETTLE_STREAM_MAX_MS if not streamers.is_empty() else SETTLE_MAX_MS
	if _scene == null:
		return true
	var pending := _streamers_pending(streamers)
	var note_t := 0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		var elapsed := now - start
		pending = _streamers_pending(streamers)
		if elapsed >= min_ms and pending <= 0:
			break
		if elapsed >= max_ms:
			print(PREFIX, "settle cap reached (%.1fs); %d pending city/stream chunk(s) remain" % [
				elapsed / 1000.0, pending])
			break
		if now >= _load_deadline_ms:
			print(PREFIX, "settle truncated by --capture-wait budget; %d pending chunk(s)" % pending)
			break
		if elapsed - note_t >= 1000:
			note_t = elapsed
			print(PREFIX, "settling scene... %d ms (pending_chunks=%d)" % [elapsed, pending])
	print(PREFIX, "settle done in %.0f ms (streamers=%d pending=%d)" % [
		Time.get_ticks_msec() - start, streamers.size(), pending])
	_manifest["settle_ms"] = Time.get_ticks_msec() - start
	_manifest["stream_pending"] = pending
	return true


func _find_streamers() -> Array:
	var out: Array = []
	if _scene == null:
		return out
	for n in _scene.find_children("*", "", true, false):
		if n.has_method("pending_chunks") or n.has_method("is_ready_around"):
			out.append(n)
	return out


func _streamers_pending(streamers: Array) -> int:
	var total := 0
	for s in streamers:
		if not is_instance_valid(s):
			continue
		if s.has_method("pending_chunks"):
			total += maxi(0, int(s.call("pending_chunks")))
		elif s.has_method("is_ready_around"):
			var focus = null
			if s.has_method("get_focus_m"):
				focus = s.call("get_focus_m")
			if typeof(focus) == TYPE_VECTOR3 and not bool(s.call("is_ready_around", focus)):
				total += 1
	return total


func _hide_hud() -> void:
	_hide_canvas_layers()
	if _scene != null and _scene.has_method("_release_mouse"):
		_scene.call("_release_mouse")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var s := _session()
	if s != null and s.has_method("force_debug_hud_off"):
		s.call("force_debug_hud_off")
	print(PREFIX, "hud/debug layers hidden: %d CanvasLayer(s)" % _hidden_layers.size())


func _hide_canvas_layers() -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var cl := n as CanvasLayer
		if cl != null and cl.visible:
			cl.visible = false
			if not _hidden_layers.has(cl):
				_hidden_layers.append(cl)


func _enable_gpu_timing() -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_gpu_timing_enabled = true
	print(PREFIX, "GPU frame timing enabled (viewport measured render time)")


func _read_gpu_ms() -> float:
	if not _gpu_timing_enabled:
		return 0.0
	return float(RenderingServer.viewport_get_measured_render_time_gpu(
		get_viewport().get_viewport_rid()))


func _ensure_autotest_no_quit() -> void:
	if not _autotest:
		return
	var s := _session()
	if s == null:
		return
	var arr = s.get("_arguments")
	if arr is PackedStringArray and not arr.has("--autotest-quit=0"):
		arr.append("--autotest-quit=0")
		s.set("_arguments", arr)
		if not _autotest_flag_logged:
			_autotest_flag_logged = true
			print(PREFIX, "autotest: injected --autotest-quit=0 into level args")


func _run_autotest() -> void:
	var level = _scene.get("level") if _scene != null else null
	if level == null or level.get("autotest_result") == null:
		_fail("level '%s' has no autotest_result; --rooftop-autotest is only for levels with an autotest" % _level_id)
		return
	_ensure_autotest_no_quit()
	var start := Time.get_ticks_msec()
	var deadline := start + int(round(_capture_wait * 1000.0))
	var printed := 0
	print(PREFIX, "autotest mode: waiting for level autotest_result (max %.0fs)" % _capture_wait)
	while true:
		await get_tree().process_frame
		var log = level.get("autotest_log")
		if log is Array:
			while printed < log.size():
				print(PREFIX, "autotest log: %s" % String(log[printed]))
				printed += 1
		var result := String(level.get("autotest_result"))
		_manifest["autotest_result"] = result
		_manifest["autotest_log"] = log if log is Array else []
		if result == "PASS" or result == "FAIL":
			_manifest["autotest_seconds"] = snappedf((Time.get_ticks_msec() - start) / 1000.0, 0.01)
			_record_scene_stats()
			_write_manifest()
			print(PREFIX, "autotest RESULT %s (%.2fs)" % [
				result, (Time.get_ticks_msec() - start) / 1000.0])
			if _quit_when_done:
				get_tree().quit(0 if result == "PASS" else 1)
			return
		if Time.get_ticks_msec() > deadline:
			_fail("autotest timed out after %.0fs (last result='%s')" % [_capture_wait, result])
			return


func _find_city_module() -> Node:
	if _scene == null:
		return null
	var level = _scene.get("level")
	if level != null:
		var modules = level.get("modules")
		if modules is Dictionary:
			var city = modules.get("city")
			if city != null and is_instance_valid(city):
				return city
	for n in _scene.find_children("*", "", true, false):
		if n.has_method("force_build_around"):
			return n
	return null


## 城市流式模块平时跟随玩家；截图相机瞬移到上城/塔顶时玩家还在 A 顶，
## 画面里只剩远景方盒。这里按相机位置同步补建近景 chunk，再等 2 帧。
func _refocus_city() -> Dictionary:
	var city := _find_city_module()
	if city == null or not city.has_method("force_build_around"):
		return {}
	var pos_m: Vector3 = _cam.global_position * WORLD_TO_M
	var t0 := Time.get_ticks_usec()
	var result = city.call("force_build_around", pos_m, 450.0, 2500.0)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var info := {
		"pos_m": _v3(pos_m),
		"ms": snappedf(ms, 0.1),
	}
	if result is Dictionary:
		info["built"] = int(result.get("built", 0))
		info["chunks"] = int(result.get("chunks", 0))
		print(PREFIX, "city refocus at %s m: built=%d chunks=%d in %.0f ms" % [
			str(pos_m), info["built"], info["chunks"], ms])
	else:
		print(PREFIX, "city refocus at %s m in %.0f ms" % [str(pos_m), ms])
	return info


func _record_scene_stats() -> void:
	if _scene == null:
		return
	var level = _scene.get("level")
	if level == null:
		return
	var d := {
		"state": String(level.get("state")),
		"total_enemies": 0,
		"enemies_alive": 0,
	}
	var total = level.get("total_enemies")
	if total != null:
		d["total_enemies"] = int(total)
	var enemies = level.get("enemies")
	if enemies is Array:
		var alive := 0
		for e in enemies:
			if is_instance_valid(e) and e.get("alive") == true:
				alive += 1
		d["enemies_alive"] = alive
		d["enemies_list"] = enemies.size()
	var phase = level.get("phase")
	if phase != null:
		d["phase"] = String(phase)
	_manifest["scene"] = d
	print(PREFIX, "scene stats: state=%s enemies=%d/%d phase=%s" % [
		d["state"], d["enemies_alive"], d["total_enemies"], String(d.get("phase", ""))])


func _skip_level_intro() -> void:
	var level = _scene.get("level") if _scene != null else null
	if level == null:
		return
	var cg = level.get("_cg")
	if cg != null and is_instance_valid(cg) and cg.get("running") and cg.has_method("_finish_intro"):
		cg.call("_finish_intro")
		print(PREFIX, "intro cinematic finished via level _cg._finish_intro()")
	elif String(level.get("state")) == "intro" and level.has_method("on_intro_cg_finished"):
		level.call("on_intro_cg_finished")
		print(PREFIX, "intro state skipped via level.on_intro_cg_finished()")
	# _finish_intro() forces first-person while the body is still visible from the
	# cinematic rig; re-apply so captures show the real player view.
	var game_cam = _scene.get("cam") if _scene != null else null
	var player = _scene.get("player") if _scene != null else null
	if game_cam != null and bool(game_cam.get("first_person")) and player != null \
			and player.get("rig") != null and player.get("rig").has_method("set_first_person_view"):
		player.get("rig").call("set_first_person_view", false)
		player.get("rig").call("set_first_person_view", true)


func _take_over_camera() -> bool:
	if _scene == null or not is_instance_valid(_scene):
		_fail("current scene is not a level scene")
		return false
	var game_cam = _scene.get("cam")
	if game_cam != null:
		var inner = game_cam.get("camera")
		if inner is Camera3D:
			(inner as Camera3D).current = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cam.current = true
	print(PREFIX, "capture camera current (near=%.2f far=%.0f)" % [_cam.near, _cam.far])
	return true


func _freeze_world() -> void:
	if _scene == null:
		return
	_scene.process_mode = Node.PROCESS_MODE_DISABLED
	if _scene.has_method("_release_mouse"):
		_scene.call("_release_mouse")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ------------------------------------------------------------------ shots

func _load_configured_shots() -> bool:
	var items = _read_json_array(_shots_path)
	if items == null:
		return false
	var result: Array = []
	for i in items.size():
		var e: Dictionary = _normalize_view(items[i], "shot #%d" % i)
		if e.is_empty():
			return false
		e["name"] = String(items[i].get("name", "shot_%02d" % i))
		e["wait"] = maxf(0.0, float(items[i].get("wait", 0.0)))
		result.append(e)
	if result.is_empty():
		_fail("shots JSON '%s' is empty" % _shots_path)
		return false
	_shot_entries = result
	print(PREFIX, "loaded %d shot(s) from %s" % [result.size(), _shots_path])
	return true


func _load_configured_path() -> bool:
	var items = _read_json_array(_path_path)
	if items == null:
		return false
	var result: Array = []
	for i in items.size():
		var e: Dictionary = _normalize_view(items[i], "path point #%d" % i)
		if e.is_empty():
			return false
		if items[i].has("duration"):
			e["duration"] = maxf(0.05, float(items[i]["duration"]))
		result.append(e)
	_path_entries = result
	print(PREFIX, "loaded camera path with %d point(s) from %s" % [result.size(), _path_path])
	return true


func _read_json_array(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_fail("cannot open '%s': %s" % [path, error_string(FileAccess.get_open_error())])
		return null
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed == null:
		_fail("invalid JSON in '%s'" % path)
		return null
	if not (parsed is Array):
		_fail("JSON in '%s' must be an array" % path)
		return null
	return parsed


func _normalize_view(item, label: String) -> Dictionary:
	if not (item is Dictionary):
		_fail("%s must be an object" % label)
		return {}
	var pos = item.get("position", null)
	var target = item.get("target", null)
	if not _is_vec3(pos) or not _is_vec3(target):
		_fail("%s needs position:[x,y,z] and target:[x,y,z]" % label)
		return {}
	var p := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	var t := Vector3(float(target[0]), float(target[1]), float(target[2]))
	if p.distance_to(t) < 0.001:
		_fail("%s has identical position and target" % label)
		return {}
	var fov := 70.0
	if item.has("fov"):
		fov = clampf(float(item["fov"]), 1.0, 179.0)
	return {"position": p, "target": t, "fov": fov}


func _is_vec3(v) -> bool:
	if not (v is Array) or v.size() != 3:
		return false
	for i in 3:
		var x = v[i]
		if not (x is float or x is int):
			return false
	return true


func _auto_shots() -> Array:
	var center := Vector3.ZERO
	var player = _scene.get("player") if _scene != null else null
	if player != null and player.get("rig") != null:
		center = player.get("rig").global_position
	var result: Array = []
	for i in 8:
		var a := TAU * float(i) / 8.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var pos := center + dir * 14.0 + Vector3(0.0, 4.2, 0.0)
		var target := center + Vector3(0.0, 1.1, 0.0)
		result.append({
			"name": "auto_%02d" % i,
			"position": pos,
			"target": target,
			"fov": 70.0,
			"wait": 0.0,
		})
	print(PREFIX, "no shots JSON: generated 8 auto orbit shots around %s" % str(center))
	return result


# ------------------------------------------------------------------ preview

func _run_preview() -> bool:
	var packed = load(_preview_scene)
	if packed == null or not (packed is PackedScene):
		_fail("cannot load preview scene '%s'" % _preview_scene)
		return false
	var instance := (packed as PackedScene).instantiate()
	if instance == null:
		_fail("failed to instantiate preview scene '%s'" % _preview_scene)
		return false

	var old := get_tree().current_scene
	if old != null and is_instance_valid(old):
		old.free()
	get_tree().root.add_child(instance)
	get_tree().current_scene = instance
	_scene = instance
	await get_tree().process_frame
	await get_tree().process_frame

	var box := _scene_aabb(instance)
	if box.size == Vector3.ZERO:
		_fail("preview scene '%s' has no visible MeshInstance3D geometry" % _preview_scene)
		return false
	_manifest["aabb"] = {
		"position": _v3(box.position),
		"size": _v3(box.size),
		"center": _v3(box.get_center()),
	}
	print(PREFIX, "preview AABB pos=%s size=%s" % [str(box.position), str(box.size)])

	if _preview_env:
		_build_preview_environment(box)
		if _preview_ground:
			_build_preview_ground(box)
		_build_preview_lights(box)
		await get_tree().process_frame
		await get_tree().process_frame

	if _hud_on == false:
		_hide_hud()
	_enable_gpu_timing()
	if not _take_over_camera():
		return false
	if _freeze:
		_freeze_world()

	_shot_entries = _preview_shots(box)
	print(PREFIX, "preview cameras: %d around AABB center %s" % [
		_shot_entries.size(), str(box.get_center())])
	if not await _capture_stills():
		return false
	_manifest["preview_shots"] = _shot_entries.size()
	return true


func _scene_aabb(root: Node) -> AABB:
	var box := AABB()
	var has := false
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var b: AABB = mi.global_transform * mi.mesh.get_aabb()
		if not has:
			box = b
			has = true
		else:
			box = box.merge(b)
	if not has:
		return AABB(Vector3.ZERO, Vector3.ZERO)
	return box


func _preview_shots(box: AABB) -> Array:
	var center := box.get_center()
	var radius := maxf(0.25, maxf(box.size.x, maxf(box.size.y, box.size.z)) * 0.5)
	var fov := 45.0
	var dist := radius / tan(deg_to_rad(fov * 0.5)) * 1.18
	var dirs := [
		["front_34", Vector3(0.8, 0.38, 1.0).normalized()],
		["side", Vector3(1.0, 0.16, -0.12).normalized()],
		["back", Vector3(-0.15, 0.32, -1.0).normalized()],
		["bottom", Vector3(0.5, -0.52, 0.85).normalized()],
	]
	var result: Array = []
	for d in dirs:
		var pos: Vector3 = center + (d[1] as Vector3) * dist
		result.append({
			"name": "preview_%s" % d[0],
			"position": pos,
			"target": center,
			"fov": fov,
			"wait": 0.0,
		})
	return result


func _build_preview_environment(box: AABB) -> void:
	var radius := maxf(0.5, box.size.length() * 0.5)
	if _scene.find_children("*", "WorldEnvironment", true, false).is_empty():
		var we := WorldEnvironment.new()
		we.name = "PreviewWorld"
		var env := Environment.new()
		var sky_mat := ProceduralSkyMaterial.new()
		sky_mat.sky_top_color = Color(0.030, 0.040, 0.070)
		sky_mat.sky_horizon_color = Color(0.105, 0.115, 0.150)
		sky_mat.sky_curve = 0.14
		sky_mat.ground_bottom_color = Color(0.012, 0.014, 0.020)
		sky_mat.ground_horizon_color = Color(0.045, 0.048, 0.062)
		sky_mat.ground_curve = 0.12
		sky_mat.sun_angle_max = 8.0
		sky_mat.sun_curve = 0.10
		sky_mat.sky_energy_multiplier = 1.25
		var sky := Sky.new()
		sky.sky_material = sky_mat
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		env.background_mode = Environment.BG_SKY
		env.sky = sky
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 1.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 1.35
		env.tonemap_white = 6.0
		env.glow_enabled = true
		env.glow_intensity = 0.45
		env.glow_strength = 1.0
		env.glow_bloom = 0.04
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		env.glow_hdr_threshold = 1.1
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = Color(0.030, 0.038, 0.055)
		env.fog_light_energy = 0.55
		env.fog_density = 0.35
		env.fog_depth_begin = radius * 2.5
		env.fog_depth_end = radius * 16.0
		env.fog_sky_affect = 0.0
		we.environment = env
		add_child(we)
		print(PREFIX, "preview environment added (rainy night sky, glow, depth fog)")


func _build_preview_ground(box: AABB) -> void:
	var span := maxf(12.0, maxf(box.size.x, box.size.z) * 4.0)
	span = minf(span, 4000.0)
	var plane := PlaneMesh.new()
	plane.size = Vector2(span, span)
	var mi := MeshInstance3D.new()
	mi.name = "PreviewGround"
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.060, 0.068, 0.085)
	mat.roughness = 0.32
	mat.metallic = 0.40
	mi.material_override = mat
	mi.position = Vector3(box.get_center().x, box.position.y - 0.02, box.get_center().z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_preview_lights(box: AABB) -> void:
	var existing := _scene.find_children("*", "Light3D", true, false)
	if not existing.is_empty():
		print(PREFIX, "preview scene already has %d light(s); keeping them, adding fill" % existing.size())
	var radius := maxf(0.5, box.size.length() * 0.5)
	var center := box.get_center()

	var key := DirectionalLight3D.new()
	key.name = "PreviewKey"
	key.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	key.light_color = Color(0.86, 0.91, 1.0)
	key.light_energy = 1.6
	key.shadow_enabled = true
	key.shadow_bias = 0.02
	add_child(key)

	var rim := DirectionalLight3D.new()
	rim.name = "PreviewRim"
	rim.rotation_degrees = Vector3(-18.0, 158.0, 0.0)
	rim.light_color = Color(0.62, 0.40, 0.92)
	rim.light_energy = 0.85
	add_child(rim)

	var fill := OmniLight3D.new()
	fill.name = "PreviewFill"
	fill.position = center + Vector3(0.2, 0.35, 0.9) * radius * 2.2
	fill.light_color = Color(1.0, 0.62, 0.42)
	fill.light_energy = 3.0
	fill.omni_range = radius * 12.0
	# 场景自带灯光时只补一点暖色轮廓，避免过曝
	if not existing.is_empty():
		fill.light_energy = 1.0
	add_child(fill)
	print(PREFIX, "preview key/rim/fill lights added (r=%.2f)" % radius)


func _capture_stills() -> bool:
	for i in _shot_entries.size():
		var e: Dictionary = _shot_entries[i]
		_ensure_no_pause()
		var t0 := Time.get_ticks_usec()
		_apply_view(e)
		if float(e.get("wait", 0.0)) > 0.0:
			await get_tree().create_timer(float(e["wait"])).timeout
		var city_info: Dictionary = await _refocus_city()
		# first frame after the camera move (contains the shader-compile spike)
		var first_t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		var first_frame_ms := float(Time.get_ticks_usec() - first_t0) / 1000.0
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var warm: Dictionary = await _warmup_view()
		var stats: Dictionary = await _sample_fps_window(_shot_sample_seconds, _shot_sample_frames)
		var gpu: Dictionary = await _sample_gpu(14)
		_apply_view(e)
		var name := _safe_name(String(e["name"]))
		if name.is_empty():
			name = "shot_%02d" % i
		var file := _out_dir.path_join(name + ".png")
		await RenderingServer.frame_post_draw
		if not _write_png(file):
			return false
		var img_size = _last_png_size
		var entry := _view_manifest(e)
		entry["name"] = name
		entry["file"] = file
		entry["pixels"] = [img_size.x, img_size.y]
		entry["warmup_seconds"] = warm["seconds"]
		entry["warmup_frames"] = warm["frames"]
		entry["sample_frames"] = stats["frames"]
		entry["sample_seconds"] = stats["sampled_seconds"]
		entry["sample_window_seconds"] = stats["window_seconds"]
		entry["first_frame"] = {
			"ms": snappedf(first_frame_ms, 0.01),
			"fps": snappedf(1000.0 / maxf(0.0001, first_frame_ms), 0.1),
		}
		entry["first_frame_ms"] = snappedf(first_frame_ms, 0.01)
		entry["sample_first_frame_ms"] = stats["sample_first_frame_ms"]
		entry["city_refocus"] = city_info
		entry["fps"] = stats["avg"]
		entry["fps_sample"] = stats["avg"]
		entry["fps_p50"] = stats["median"]
		entry["fps_median"] = stats["median"]
		entry["frame_ms_p50"] = stats["median_ms"]
		entry["frame_ms_median"] = stats["median_ms"]
		entry["frame_ms_p95"] = stats["p95_ms"]
		entry["frame_ms_p99"] = stats["p99_ms"]
		entry["frame_ms_max"] = stats["max_ms"]
		entry["gpu_ms"] = gpu
		entry["monitors"] = stats["monitors"]
		entry["elapsed_ms"] = int((Time.get_ticks_usec() - t0) / 1000)
		entry["timestamp"] = Time.get_datetime_string_from_system(true)
		_manifest["shots"].append(entry)
		print(PREFIX, "shot %d/%d '%s' -> %s (%dx%d, %.1f fps sustained, p50 %.1f fps, p95 %.1f ms, max %.1f ms, gpu %.2f ms, %d frames/%.2fs)" % [
			i + 1, _shot_entries.size(), name, file, img_size.x, img_size.y,
			stats["avg"], stats["median"], stats["p95_ms"], stats["max_ms"],
			gpu.get("median", 0.0), stats["frames"], stats["sampled_seconds"]])
	return true


func _warmup_view() -> Dictionary:
	var start := Time.get_ticks_usec()
	var frames := 0
	var hard_cap_s := maxf(_shot_warmup_seconds + 20.0, 25.0)
	while true:
		var elapsed := (Time.get_ticks_usec() - start) / 1000000.0
		# require BOTH 2s and 60 frames so low-fps views still compile shaders
		if elapsed >= _shot_warmup_seconds and frames >= _shot_warmup_frames:
			break
		if elapsed >= hard_cap_s:
			print(PREFIX, "shot warmup capped at %.1fs (%d frames)" % [elapsed, frames])
			break
		await get_tree().process_frame
		frames += 1
	return {
		"seconds": snappedf((Time.get_ticks_usec() - start) / 1000000.0, 0.01),
		"frames": frames,
	}


func _apply_view(e: Dictionary) -> void:
	_cam.fov = float(e["fov"])
	_cam.global_position = e["position"]
	_aim(e["target"])
	if not _cam.current:
		_cam.current = true


func _aim(target: Vector3) -> void:
	var dir := target - _cam.global_position
	if dir.length() < 0.0001:
		return
	var up := Vector3.UP
	if absf(dir.normalized().dot(Vector3.UP)) > 0.999:
		up = Vector3.FORWARD
	_cam.look_at(target, up)


func _view_manifest(e: Dictionary) -> Dictionary:
	return {
		"position": _v3(e["position"]),
		"target": _v3(e["target"]),
		"fov": float(e["fov"]),
	}


func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _safe_name(raw: String) -> String:
	var re := RegEx.new()
	re.compile("[^A-Za-z0-9_.-]+")
	var out := re.sub(raw, "_", true).strip_edges()
	if out.length() > 96:
		out = out.substr(0, 96)
	return out


# ------------------------------------------------------------------ path bench

func _prepare_path() -> Dictionary:
	var points := _path_entries
	var raw: Array = []
	var sum := 0.0
	for i in points.size() - 1:
		var d: float = float(points[i].get("duration", 0.0))
		if d <= 0.0:
			var dist: float = (points[i]["position"] as Vector3).distance_to(points[i + 1]["position"])
			d = maxf(0.8, dist / 6.0)
		raw.append(d)
		sum += d
	if sum <= 0.0:
		_fail("camera path has zero duration")
		return {}
	var warmup := WARMUP_SECONDS
	var total := sum
	if _bench_seconds > 0.0:
		total = WARMUP_SECONDS + _bench_seconds
		var scale := total / sum
		for i in raw.size():
			raw[i] = raw[i] * scale
	else:
		if total < warmup + 0.5:
			warmup = total * 0.4
	total = 0.0
	for d in raw:
		total += d
	print(PREFIX, "path bench: %d segments, %.1fs total (%.1fs warmup, %.1fs window)" % [
		raw.size(), total, warmup, maxf(0.0, total - warmup)])
	return {"points": points, "durations": raw, "total": total, "warmup": warmup}


func _run_path_bench() -> bool:
	var prep := _prepare_path()
	if prep.is_empty():
		return false
	var base: Dictionary = await _sample_path(prep, "", true)
	if base.is_empty():
		_fail("path bench collected no frames after warmup (path too short?)")
		return false
	_manifest["bench"] = base
	print(PREFIX, "bench avg=%.1f fps  median=%.1f  p95=%.1f  p99=%.1f  min=%.1f  (sampled %.2fs / window %.2fs, unmeasured %.2fs)" % [
		base["avg"], base["median"], base["p95"], base["p99"], base["min"],
		base["sampled_seconds"], base["window_seconds"], base["unmeasured_seconds"]])
	print(PREFIX, "bench gpu median=%.2f ms p95=%.2f p99=%.2f | draw_calls=%d objects=%d primitives=%d video_mem=%.1f MB" % [
		base["gpu_ms"].get("median", 0.0), base["gpu_ms"].get("p95", 0.0), base["gpu_ms"].get("p99", 0.0),
		base["monitors"]["draw_calls"], base["monitors"]["objects"],
		base["monitors"]["primitives"], base["monitors"]["video_mem_mb"]])

	if _bench_ablate.is_empty():
		return true

	var ablations: Array = []
	var missing: Array = []
	for name in _bench_ablate:
		var target := _resolve_module(String(name))
		if target == null:
			missing.append(name)
			print(PREFIX, "ablation '%s': module not found, skipped" % name)
			continue
		var saved := _hide_target(target)
		await get_tree().process_frame
		await get_tree().process_frame
		print(PREFIX, "ablation '%s': hid %d node(s), re-running bench" % [name, saved.size()])
		var s: Dictionary = await _sample_path(prep, String(name), false)
		_restore_target(saved)
		await get_tree().process_frame
		await get_tree().process_frame
		if s.is_empty():
			print(PREFIX, "ablation '%s': no samples, discarded" % name)
			continue
		s["ablation"] = String(name)
		s["hidden_nodes"] = saved.size()
		ablations.append(s)
		print(PREFIX, "ablation '%s': avg=%.1f fps median=%.1f p95=%.1f p99=%.1f gpu=%.2f ms (draws=%d prims=%d)" % [
			name, s["avg"], s["median"], s["p95"], s["p99"], s["gpu_ms"].get("median", 0.0),
			s["monitors"]["draw_calls"], s["monitors"]["primitives"]])
	_manifest["ablations"] = ablations
	_manifest["ablation_missing"] = missing
	return true


func _sample_path(prep: Dictionary, label: String, write_shots: bool) -> Dictionary:
	var points: Array = prep["points"]
	var raw: Array = prep["durations"]
	var total: float = prep["total"]
	var warmup: float = prep["warmup"]

	_apply_path(0.0, points, raw)
	_ensure_no_pause()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	if write_shots:
		_path_saved = 0
	var start := Time.get_ticks_usec()
	var last := start
	var next_shot_at := 1.0
	var samples: Array = []
	var buckets := {}
	var gpu_vals: Array = []
	var sample_time := 0.0
	var skip_sample := true
	var last_gpu_us := 0
	var first_sample_ms := 0.0
	var blocked_us := 0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000000.0
		last = now
		var elapsed := float(now - start) / 1000000.0
		if elapsed >= total:
			break
		var frame_start := elapsed - dt
		_apply_path(minf(elapsed, total), points, raw)
		if not skip_sample and frame_start >= warmup and dt > 0.0001:
			if first_sample_ms <= 0.0:
				# first frame after warmup: keep separate, not in the window
				first_sample_ms = dt * 1000.0
			else:
				samples.append(dt)
				var b := int(sample_time)
				if not buckets.has(b):
					buckets[b] = {"frames": 0, "seconds": 0.0}
				buckets[b]["frames"] += 1
				buckets[b]["seconds"] += dt
				sample_time += dt
		skip_sample = false
		# GPU timer readback is synchronous; read ~4x/s and drop the next frame
		# from the fps sample so the readback cost doesn't skew it.
		if frame_start >= warmup and (last_gpu_us == 0 or now - last_gpu_us >= 250000):
			last_gpu_us = now
			var g := _read_gpu_ms()
			if g > 0.0:
				gpu_vals.append(g)
			skip_sample = true
		if write_shots and _shot_every > 0.0 and elapsed >= next_shot_at and elapsed < total - 0.05:
			next_shot_at += _shot_every
			_ensure_no_pause()
			var block_t0 := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			if not _capture_path_shot(elapsed):
				return {}
			blocked_us += Time.get_ticks_usec() - block_t0
			last = Time.get_ticks_usec()
			skip_sample = true

	if samples.is_empty():
		print(PREFIX, "path bench '%s' collected no frames after warmup" % label)
		return {}

	var stats := _fps_stats(samples)
	stats["label"] = label
	stats["total_seconds"] = snappedf(total, 0.01)
	stats["warmup_seconds"] = snappedf(warmup, 0.01)
	stats["window_seconds"] = snappedf(maxf(0.0, total - warmup), 0.01)
	stats["blocked_seconds"] = snappedf(blocked_us / 1000000.0, 0.01)
	stats["first_frame_ms"] = snappedf(first_sample_ms, 0.01)
	stats["unmeasured_seconds"] = snappedf(maxf(0.0, float(stats["window_seconds"]) - float(stats["sampled_seconds"])), 0.01)
	stats["buckets"] = _bucket_list(buckets)
	stats["gpu_ms"] = _stat_values(gpu_vals)
	stats["gpu_ms"]["enabled"] = _gpu_timing_enabled
	stats["monitors"] = _monitors()
	stats["path"] = _path_manifest(points)
	return stats


func _resolve_module(name: String) -> Node:
	if _scene == null:
		return null
	var level = _scene.get("level")
	if level != null:
		var modules = level.get("modules")
		if modules is Dictionary:
			if modules.has(name) and is_instance_valid(modules[name]):
				return modules[name]
			for k in modules.keys():
				if String(k).to_lower() == name.to_lower() and is_instance_valid(modules[k]):
					return modules[k]
	for n in _scene.find_children("*", "", true, false):
		if String(n.name).to_lower() == name.to_lower():
			return n
	return null


func _hide_target(target: Node) -> Array:
	var saved: Array = []
	_collect_and_hide(target, saved)
	return saved


func _collect_and_hide(n: Node, saved: Array) -> void:
	if n is Node3D:
		saved.append({"node": n, "visible": (n as Node3D).visible})
		(n as Node3D).visible = false
	elif n is CanvasItem:
		saved.append({"node": n, "visible": (n as CanvasItem).visible})
		(n as CanvasItem).visible = false
	else:
		for c in n.get_children():
			_collect_and_hide(c, saved)


func _restore_target(saved: Array) -> void:
	for rec in saved:
		var n = rec["node"]
		if is_instance_valid(n):
			if n is Node3D:
				(n as Node3D).visible = bool(rec["visible"])
			elif n is CanvasItem:
				(n as CanvasItem).visible = bool(rec["visible"])


func _apply_path(t: float, points: Array, durations: Array) -> void:
	var acc := 0.0
	var idx := -1
	for i in durations.size():
		if t < acc + float(durations[i]):
			idx = i
			break
		acc += float(durations[i])
	if idx < 0:
		idx = durations.size() - 1
		acc = 0.0
		for i in idx:
			acc += float(durations[i])
	var d: float = maxf(0.0001, float(durations[idx]))
	var u: float = clampf((t - acc) / d, 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var a: Dictionary = points[idx]
	var b: Dictionary = points[idx + 1]
	_cam.fov = lerpf(float(a["fov"]), float(b["fov"]), u)
	_cam.global_position = (a["position"] as Vector3).lerp(b["position"], u)
	_aim((a["target"] as Vector3).lerp(b["target"], u))
	if not _cam.current:
		_cam.current = true


func _capture_path_shot(elapsed: float) -> bool:
	var file := _out_dir.path_join("path_%03d.png" % _path_saved)
	if not _write_png(file):
		return false
	var entry := {
		"name": "path_%03d" % _path_saved,
		"file": file,
		"t": snappedf(elapsed, 0.01),
		"position": _v3(_cam.global_position),
		"fov": _cam.fov,
		"pixels": [_last_png_size.x, _last_png_size.y],
		"monitors": _monitors(),
		"timestamp": Time.get_datetime_string_from_system(true),
	}
	_manifest["path_shots"].append(entry)
	print(PREFIX, "path shot '%s' at t=%.2fs -> %s" % [entry["name"], elapsed, file])
	_path_saved += 1
	return true


func _path_manifest(points: Array) -> Array:
	var out: Array = []
	for e in points:
		out.append(_view_manifest(e))
	return out


func _bucket_list(buckets: Dictionary) -> Array:
	var keys: Array = buckets.keys()
	keys.sort()
	var out: Array = []
	for k in keys:
		var b: Dictionary = buckets[k]
		var secs := maxf(0.0001, float(b["seconds"]))
		var frames := int(b["frames"])
		out.append({
			"t": int(k),
			"frames": frames,
			"seconds": snappedf(secs, 0.01),
			"fps": snappedf(float(frames) / secs, 0.1),
		})
	return out


# ------------------------------------------------------------------ timing / png

var _last_png_size := Vector2i.ZERO


func _sample_fps_window(seconds: float, min_frames: int) -> Dictionary:
	var dts: Array = []
	var first_frame_ms := 0.0
	var start := 0
	var last := Time.get_ticks_usec()
	var elapsed := 0.0
	var hard_cap := maxf(seconds + 10.0, 15.0)
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000000.0
		last = now
		if first_frame_ms <= 0.0:
			# first frame after warmup, kept out of the steady-state window
			first_frame_ms = dt * 1000.0
			start = now
			continue
		if dt > 0.00001:
			dts.append(dt)
		elapsed = float(now - start) / 1000000.0
		if elapsed >= seconds and dts.size() >= min_frames:
			break
		if elapsed >= hard_cap:
			print(PREFIX, "shot sample capped at %.1fs (%d frames)" % [elapsed, dts.size()])
			break
	var stats := _fps_stats(dts)
	stats["window_seconds"] = snappedf(elapsed, 0.01)
	stats["sample_first_frame_ms"] = snappedf(first_frame_ms, 0.01)
	stats["monitors"] = _monitors()
	return stats


func _sample_gpu(count: int) -> Dictionary:
	var vals: Array = []
	for i in count:
		await get_tree().process_frame
		if i < 2:
			continue
		var g := _read_gpu_ms()
		if g > 0.0:
			vals.append(g)
	return _stat_values(vals)


func _fps_stats(dts: Array) -> Dictionary:
	var ms: Array = []
	var sum := 0.0
	for dt in dts:
		var d := float(dt)
		if d <= 0.0:
			continue
		ms.append(d * 1000.0)
		sum += d
	var n := ms.size()
	if n == 0:
		return {
			"frames": 0, "sampled_seconds": 0.0,
			"min": 0.0, "median": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "avg": 0.0,
			"median_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0,
			"fps": {"min": 0.0, "median": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "avg": 0.0, "max": 0.0},
		}
	ms.sort()
	var median_ms := float(ms[n / 2])
	var p95_ms := float(ms[mini(n - 1, int(floor(0.95 * float(n - 1))))])
	var p99_ms := float(ms[mini(n - 1, int(floor(0.99 * float(n - 1))))])
	var max_ms := float(ms[n - 1])
	var avg_fps := float(n) / maxf(0.000001, sum)
	return {
		"frames": n,
		"sampled_seconds": snappedf(sum, 0.01),
		"min": snappedf(1000.0 / max_ms, 0.1),
		"median": snappedf(1000.0 / median_ms, 0.1),
		"p50": snappedf(1000.0 / median_ms, 0.1),
		"p95": snappedf(1000.0 / p95_ms, 0.1),
		"p99": snappedf(1000.0 / p99_ms, 0.1),
		"avg": snappedf(avg_fps, 0.1),
		"median_ms": snappedf(median_ms, 0.01),
		"p50_ms": snappedf(median_ms, 0.01),
		"p95_ms": snappedf(p95_ms, 0.01),
		"p99_ms": snappedf(p99_ms, 0.01),
		"max_ms": snappedf(max_ms, 0.01),
		"fps": {
			"min": snappedf(1000.0 / max_ms, 0.1),
			"median": snappedf(1000.0 / median_ms, 0.1),
			"p50": snappedf(1000.0 / median_ms, 0.1),
			"p95": snappedf(1000.0 / p95_ms, 0.1),
			"p99": snappedf(1000.0 / p99_ms, 0.1),
			"avg": snappedf(avg_fps, 0.1),
			"max": snappedf(1000.0 / max_ms, 0.1),
		},
	}


func _stat_values(vals: Array) -> Dictionary:
	var v: Array = []
	for x in vals:
		v.append(float(x))
	if v.is_empty():
		return {"samples": 0, "avg": 0.0, "median": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
	v.sort()
	var n := v.size()
	var s := 0.0
	for x in v:
		s += float(x)
	return {
		"samples": n,
		"avg": snappedf(s / float(n), 0.01),
		"median": snappedf(float(v[n / 2]), 0.01),
		"p95": snappedf(float(v[mini(n - 1, int(floor(0.95 * float(n - 1))))]), 0.01),
		"p99": snappedf(float(v[mini(n - 1, int(floor(0.99 * float(n - 1))))]), 0.01),
		"max": snappedf(float(v[n - 1]), 0.01),
	}


func _monitors() -> Dictionary:
	var video_mem := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	return {
		"fps": int(Performance.get_monitor(Performance.TIME_FPS)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_bytes": int(video_mem),
		"video_mem_mb": snappedf(video_mem / 1048576.0, 0.1),
		"node_count": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"static_mem_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.1),
		"gpu_ms": snappedf(_read_gpu_ms(), 0.01),
	}


func _write_png(path: String) -> bool:
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_fail("viewport image is empty (no frame rendered) for '%s'" % path)
		return false
	var err := img.save_png(path)
	if err != OK:
		_fail("save_png('%s') failed: %s" % [path, error_string(err)])
		return false
	_last_png_size = img.get_size()
	if _last_png_size != _size:
		_fail("screenshot '%s' is %s, expected %s" % [path, str(_last_png_size), str(_size)])
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() <= 0:
		_fail("screenshot '%s' was not written or is empty" % path)
		return false
	f.close()
	return true


# ------------------------------------------------------------------ output

func _write_manifest() -> void:
	if _manifest_written:
		return
	_manifest_written = true
	_manifest["finished_at"] = Time.get_datetime_string_from_system(true)
	_manifest["elapsed_seconds"] = snappedf(
		(Time.get_ticks_usec() - _started_usec) / 1000000.0, 0.01)
	var win := get_window()
	_manifest["window_size"] = [win.size.x, win.size.y]
	var shot_size := _last_png_size if _last_png_size.x > 0 else _size
	_manifest["viewport_size"] = [shot_size.x, shot_size.y]
	_manifest["render_size"] = [shot_size.x, shot_size.y]
	_manifest["logical_size"] = [
		get_viewport().get_visible_rect().size.x,
		get_viewport().get_visible_rect().size.y]
	var path := _out_dir.path_join("manifest.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print(PREFIX, "ERROR: cannot write manifest '%s': %s" % [
			path, error_string(FileAccess.get_open_error())])
		push_error(PREFIX + "cannot write manifest " + path)
		return
	f.store_string(JSON.stringify(_manifest, "  ") + "\n")
	f.close()
	print(PREFIX, "manifest -> %s" % path)


func _fail(msg: String) -> void:
	print(PREFIX, "ERROR: ", msg)
	push_error(PREFIX + msg)
	if _failed:
		return
	_failed = true
	if not _manifest.is_empty() and _out_dir != "":
		_manifest["error"] = msg
		_write_manifest()
	get_tree().quit(1)
