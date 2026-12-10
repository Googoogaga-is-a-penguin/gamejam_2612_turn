extends "res://src/game/level.gd"
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## 楼顶跑酷 —— 关卡流程骨架。
##
## 阶段：roof_a → parking → roof_c → river_wave → upper_waves →
##       target_appears → ascent → finish
##
## 目前只实现到 roof_c 的自动推进；river_wave 之后由 traffic/gameplay agent
## 调 set_phase()（或玩家真的落到车流平台上时自动推进）。
## 掉出主路线 / 掉到楼下 / 落水 → 与战斗死亡走同一条死亡路径（红屏死因 +
## player_death 音效 + state="dead"），重试后回当前检查点，不重建关卡。

const U := 1.0 / 0.547
const MoveSolver = preload("res://core/move_solver.gd")

## 玩家解析碰撞胶囊（world units）：与 panopticon/shared 关卡一致。
## 楼顶区用 arena["solids"] 挡住停车坪阵列/机柜/风管/门斗；车流阶段
## 玩家站在 traffic 甲板上，不跑 solids。
const BODY_RADIUS := 1.10
const BODY_HEIGHT := 3.80
const BODY_STEP_UP := 0.45
const DOCK_DEPART_DURATION := 2.4

const PHASES := [
	"roof_a", "parking", "roof_c", "river_wave",
	"upper_waves", "target_appears", "ascent", "finish",
]
const PHASE_LABELS := {
	"roof_a": "A 楼顶",
	"parking": "B 停车坪",
	"roof_c": "C 楼顶",
	"river_wave": "主车流",
	"upper_waves": "上城车流",
	"target_appears": "目标车出现",
	"ascent": "爬升",
	"finish": "中心塔平台",
}
const ROOF_PHASES := ["roof_a", "parking", "roof_c"]
const RIVER_PHASES := ["river_wave", "upper_waves", "target_appears", "ascent", "finish"]

## 模块加载顺序固定：city → route → river → central → traffic → fx。
## 路径相对关卡运行时根目录（res://runtime/levels/rooftop_parkour/）。
const MODULE_ORDER := ["city", "route", "river", "central", "traffic", "fx"]
const MODULE_SCENES := {
	"city": "city/city_root.tscn",
	"route": "route/route_root.tscn",
	"river": "river/river_root.tscn",
	"central": "central/central_root.tscn",
	"traffic": "traffic/traffic_root.tscn",
	# prepare_game 把 src/fx/ 映射到 runtime/vfx/<level>/（不是 levels/.../fx）。
	"fx": "vfx/rooftop_parkour/fx_root.tscn",
}

## 车流检查点占位：traffic agent 可用 set_checkpoint("river_wave", ...) 覆盖。
const RIVER_CHECKPOINT_FALLBACK := Vector3(0.0, 62.0, 2016.0)

var phase := "roof_a"
var checkpoint_phase := "roof_a"
var modules := {}
var module_ctx := {}
var checkpoints := {}

var _level_root := ""
var _spawn_xf := Transform3D(Basis.IDENTITY, Vector3.ZERO)
var _respawn_cd := 0.0
## --rooftop-respawn-test 专用：只验证检查点/复位位置，强制走即时复位而不进死亡态。
var _respawn_test_active := false
var _started_before := false
var _phase_announced := false
var _guard := {"enabled": true, "cx": 0.0, "half": 45.0, "z_min": 1755.0, "z_max": 2008.0}
var _start_bounds := AABB()
var _setup_done := {}
var _route_override_used := false
## 刷怪模块（recon-enemy 的 src/level/rooftop_waves.gd，无 class_name）。
## 缺失时保持 null，本关不刷任何敌人。
var waves = null
## 目标车登车检查点：玩家第一次踩上 _target_car 时置 true；重开后保留，
## 保证任何一次死亡重生都直接回到目标车甲板（绝不回随机车流）。
var _target_boarded_checkpoint := false
var _skip_done := false
var _autotest_running := false
## 端到端自动验收状态（供外部/日志读取）："" / "running" / "PASS" / "FAIL"
var autotest_result := ""
var autotest_log: Array = []
var _autotest_shots_dir := ""
var _autotest_shot_n := 0
## skip-to target/ascent 时把玩家钉在目标车甲板上，直到车转入稳定高线；
## 正常游玩为 null，不干预。
var _skip_ride_car = null
var _enemy_tick := 0
const CAR_STAND_UNLOCK_S := 0.16
var _car_stand_ref: Node3D = null
var _car_stand_stable_t := 0.0


# ================================================================== 启动
func _ready() -> void:
	process_priority = -50


func _process(_dt: float) -> void:
	if waves != null and waves.has_method("sync_platforms"):
		waves.sync_platforms()


func _lp(name: String, t0: int) -> void:
	print("[loadprof] %s=%.0fms" % [name, (Time.get_ticks_usec() - t0) / 1000.0])


func prepare_arena_async(loading: Node = null) -> void:
	if not is_instance_valid(arena_node) and not _preloaded_ready:
		await _configure_route_async()
	await super.prepare_arena_async(loading)


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	var resuming := _started_before
	if "--rooftop-skip-prewarm" in _cmd_flags():
		var scene_root := get_parent()
		if scene_root != null:
			scene_root.set_meta(&"skip_shader_warmup", true)
		set_meta(&"skip_shader_warmup", true)
	var _lp0 := Time.get_ticks_usec()
	if not is_instance_valid(arena_node) and not _preloaded_ready:
		await _configure_route_async()
	_lp("route_inject", _lp0)
	_lp0 = Time.get_ticks_usec()
	await super.start_level_async(loading)
	_lp("super_start_level", _lp0)
	_setup_spawn_and_checkpoints()
	_install_route_occluders()
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		await _load_modules_async(loading)
		if _hide_rain():
			_apply_rain_hide()
	_lp("load_modules", _lp0)
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		await _setup_waves_async(loading)
		if resuming and waves != null and is_instance_valid(waves) and waves.has_method("after_respawn"):
			waves.after_respawn()
	_lp("setup_waves", _lp0)
	_finalize_start_level(resuming)


func start_level() -> void:
	# capture/bench 的关卡级硬跳过：session 的 _warmup_shaders_sliced 看到
	# Main 根上的 meta 就直接 return（否则 GTX1650 上 18 个冷材质可卡 60s+）。
	var resuming := _started_before
	if "--rooftop-skip-prewarm" in _cmd_flags():
		var scene_root := get_parent()
		if scene_root != null:
			scene_root.set_meta(&"skip_shader_warmup", true)
		set_meta(&"skip_shader_warmup", true)
	var _lp0 := Time.get_ticks_usec()
	if not is_instance_valid(arena_node) and not _preloaded_ready:
		_configure_route()
	_lp("route_inject", _lp0)
	_lp0 = Time.get_ticks_usec()
	super.start_level()
	_lp("super_start_level", _lp0)
	_setup_spawn_and_checkpoints()
	_install_route_occluders()
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		_load_modules()
		if _hide_rain():
			_apply_rain_hide()
	_lp("load_modules", _lp0)
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		_setup_waves()
		_prewarm_parking_wave()
		if resuming and waves != null and is_instance_valid(waves) and waves.has_method("after_respawn"):
			waves.after_respawn()
	_lp("setup_waves", _lp0)
	_finalize_start_level(resuming)


func _setup_spawn_and_checkpoints() -> void:
	_spawn_xf = arena.get("player_spawn", Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 80.0, 1792.0) * U))
	if not _route_override_used and absf(_spawn_xf.origin.x) < 30.0 * U \
			and _spawn_xf.origin.z > 1750.0 * U and _spawn_xf.origin.z < 1835.0 * U:
		_spawn_xf.origin.z = 1792.0 * U
	_start_bounds = arena.get("bounds", AABB())

	_setup_camera()
	_read_checkpoints()
	if checkpoints.has("roof_a"):
		checkpoints["roof_a"]["xf"] = _spawn_xf

	if not _started_before:
		_started_before = true
		phase = "roof_a"
		checkpoint_phase = "roof_a"
		_target_boarded_checkpoint = false
		_install_guard()
		_place_at(_checkpoint_xf(), false)
	else:
		# 死亡重生：将阶段回退至当前检查点，并清除跳过挂载状态，避免目标车/波次状态错乱
		phase = checkpoint_phase
		_skip_ride_car = null
		_respawn_cd = 0.0
		if phase == "finish":
			_install_finish_checkpoint()
			state = "dock_exit"
		if not _mount_respawn_car_if_river(false):
			_place_at(_checkpoint_xf(), false)


func _finalize_start_level(resuming: bool) -> void:
	_notify_phase(phase)
	if resuming:
		var hud_cp = _hud()
		if hud_cp != null:
			hud_cp.show_checkpoint("检查点 · %s" % String(PHASE_LABELS.get(checkpoint_phase, checkpoint_phase)),
				"重生 · 已恢复到该检查点", 2.0)
	var boot_phase := _flag_value("rooftop-phase")
	if PHASES.has(boot_phase) and boot_phase != phase:
		set_phase(boot_phase, false)
	_maybe_skip_prewarm()
	if "--rooftop-god" in _cmd_flags() or "--rooftop-autotest" in _cmd_flags():
		P.set_value("rules.god_mode", true)
	if "--rooftop-autotest" in _cmd_flags() and not _autotest_running:
		_autotest_running = true
		_run_autotest.call_deferred()
	elif _flag_value("rooftop-skip-to") != "" and not _skip_done:
		var skip_phase := _flag_value("rooftop-skip-to")
		if PHASES.has(skip_phase):
			_skip_done = true
			_skip_to(skip_phase, true)
	if "--rooftop-collision-check" in _cmd_flags() and not _autotest_running:
		_run_collision_check.call_deferred()
	if "--rooftop-c-jump-test" in _cmd_flags() and not _autotest_running:
		_run_c_jump_test.call_deferred()
	if "--rooftop-respawn-test" in _cmd_flags() and not _autotest_running:
		_run_respawn_test.call_deferred()
	if "--rooftop-city-audit" in _cmd_flags() and not _autotest_running:
		_run_city_audit.call_deferred()

	var hud = _hud()
	if hud != null:
		# 集成版 HUD 的 set_level 只接收关卡索引（campaign_hud 已重写共享 main 的调用）。
		hud.set_level(index)
	print("[rooftop] start_level phase=%s checkpoint=%s modules=%s" % [
		phase, checkpoint_phase, str(modules.keys())])
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func _setup_camera() -> void:
	if cam == null or cam.camera == null:
		return
	cam.camera.far = 20000.0
	cam.camera.near = 0.2


func _read_checkpoints() -> void:
	checkpoints.clear()
	var from_arena: Variant = arena.get("checkpoints", {})
	if from_arena is Dictionary:
		for key in from_arena:
			var cp := _normalize_checkpoint(from_arena[key], String(key))
			if not cp.is_empty():
				checkpoints[String(key)] = cp
	if not checkpoints.has("roof_a"):
		# 关卡骨骼自己的 A 顶检查点：留 ~28 m 助跑到 z=1820 边缘。
		# route 覆盖若显式给 checkpoints.roof_a 则以 route 为准。
		checkpoints["roof_a"] = {"xf": Transform3D(Basis(Vector3.UP, PI),
			Vector3(0.0, 80.0, 1792.0) * U)}
	if not checkpoints.has("parking"):
		checkpoints["parking"] = {"xf": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 75.0, 1852.0) * U)}
	if not checkpoints.has("roof_c"):
		checkpoints["roof_c"] = {"xf": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 77.0, 1962.0) * U)}
	# 车流检查点：有 traffic 模块后再由它覆盖；先给一个占位，避免空引用。
	if not checkpoints.has("river_wave"):
		checkpoints["river_wave"] = {
			"xf": Transform3D(Basis(Vector3.UP, PI), RIVER_CHECKPOINT_FALLBACK * U),
			"placeholder": true,
		}


func _normalize_checkpoint(raw, key: String) -> Dictionary:
	if raw is Transform3D:
		return {"xf": raw}
	if raw is Vector3:
		return {"xf": Transform3D(Basis(Vector3.UP, PI), raw)}
	if raw is Dictionary:
		if raw.get("xf") is Transform3D:
			return {"xf": raw["xf"], "placeholder": bool(raw.get("placeholder", false))}
		var pos: Variant = raw.get("pos", raw.get("position"))
		if pos is Vector3:
			var yaw := float(raw.get("yaw", PI))
			return {"xf": Transform3D(Basis(Vector3.UP, yaw), pos),
				"placeholder": bool(raw.get("placeholder", false))}
	push_warning("[rooftop] bad checkpoint '%s': %s" % [key, str(raw)])
	return {}


## 把玩家（保留 HP）放到检查点。player.reset() 会把 y 拉回 ground_height=0，
## 所以 reset 之后必须把 rig 的 y / ground_height 手动改回来。
func _place_at(xf: Transform3D, keep_hp: bool) -> void:
	if player == null or player.rig == null:
		return
	var hp := float(player.hp)
	player.reset(xf)
	if keep_hp:
		player.hp = hp
	if "frame_velocity" in player:
		player.frame_velocity = Vector3.ZERO
	_car_stand_ref = null
	_car_stand_stable_t = 0.0
	if "riding_car" in player:
		player.riding_car = null
	if "_last_carried_car" in player:
		player._last_carried_car = null
	if "_last_carried_xf" in player:
		player._last_carried_xf = Transform3D.IDENTITY
	if "_prev_step_y" in player:
		player._prev_step_y = xf.origin.y
	if "_last_platform" in player:
		player._last_platform = xf.origin.y
	player.rig.position = xf.origin
	player.rig.ground_height = xf.origin.y
	player.rig.vertical_velocity = 0.0
	player.rig.set("_vel_h", Vector3.ZERO)
	player.rig.jump_state = "GROUND"
	player.rig.rotation.y = xf.basis.get_euler().y
	player.invuln = maxf(player.invuln, 0.35)
	if cam != null:
		cam.yaw = xf.basis.get_euler().y
		cam.snap(arena)


func _checkpoint_xf() -> Transform3D:
	# 只有车流阶段才把“当前乘坐车”当检查点；A/B/C 坠落仍回楼顶，
	# 否则在起点掉一次就会被直接塞到远处的车流里。
	if RIVER_PHASES.has(phase) or RIVER_PHASES.has(checkpoint_phase):
		var dynamic = _ride_checkpoint_xf()
		if dynamic is Transform3D:
			return dynamic
	var key := checkpoint_phase if checkpoints.has(checkpoint_phase) else "roof_a"
	var cp: Dictionary = checkpoints.get(key, {})
	var xf: Variant = cp.get("xf")
	if xf is Transform3D:
		return xf
	return _spawn_xf


func _install_guard() -> void:
	var raw: Variant = arena.get("route_guard", null)
	if raw is Dictionary:
		_guard = {
			"enabled": bool(raw.get("enabled", true)),
			"cx": float(raw.get("cx", 0.0)),
			"half": float(raw.get("half_width", 45.0 * U)),
			"z_min": float(raw.get("z_min", 1755.0 * U)),
			"z_max": float(raw.get("z_max", 2008.0 * U)),
		}
	_apply_guard_for_phase(phase)


func _apply_guard_for_phase(p: String) -> void:
	if p == "roof_c":
		# C 屋顶 → 车流：车流在 z≈2000 m、车长 8–16 m，前跳很容易越过起点区
		# 原来的 z_max=2008 m。这里放宽到 2045 m / x ±25 m，等落到车甲板、
		# phase 切到 river_wave 后再彻底关护栏。
		_guard = {"enabled": true, "cx": 0.0, "half": 25.0 * U,
			"z_min": 1900.0 * U, "z_max": 2045.0 * U}
		if _start_bounds.size.length_squared() > 0.1:
			arena["bounds"] = _start_bounds
		return
	if ROOF_PHASES.has(p):
		_guard["enabled"] = true
		if _start_bounds.size.length_squared() > 0.1:
			arena["bounds"] = _start_bounds
	else:
		# 车流阶段路线离开起点区：关掉起点区护栏并换大 AABB。
		# bounds 只影响 player._clamp_to_arena，不会重建 nav/geometry/DeathField。
		_guard["enabled"] = false
		arena["bounds"] = AABB(Vector3(-2200.0, -100.0, -200.0) * U,
			Vector3(4400.0, 900.0, 8200.0) * U)


## 验证开关（真命令行参数，不经 TurnSession.level_arguments()）：
##   --rooftop-skeleton / --rooftop-no-modules  不加载 city/river/central/traffic/fx 模块
func _cmd_flags() -> PackedStringArray:
	var raw = OS.call("get_cmdline_user_args")
	return raw if raw is PackedStringArray else PackedStringArray(raw)


func _skip_modules() -> bool:
	var flags := _cmd_flags()
	return "--rooftop-skeleton" in flags or "--rooftop-no-modules" in flags


func _hide_rain() -> bool:
	return "--rooftop-hide-rain" in _cmd_flags()


## --rooftop-skip-prewarm：把本关（arena + 已加载模块）的材质全部标记为
## shader_prewarmer 已热，session 的 _warmup_shaders_sliced 就会直接跳过。
## 只用于 capture/bench；正常游玩不传这个参数，仍走分帧预热。
func _maybe_skip_prewarm() -> void:
	if "--rooftop-skip-prewarm" not in _cmd_flags():
		return
	var session = get_node_or_null("/root/TurnSession")
	if session == null:
		return
	var prewarmer = session.get("shader_prewarmer")
	if prewarmer == null or not prewarmer.has_method("mark_material_warm"):
		return
	var marked := 0
	for node in find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		if _mark_warm(prewarmer, mi.material_override):
			marked += 1
		if mi.mesh != null:
			for si in mi.mesh.get_surface_count():
				if _mark_warm(prewarmer, mi.mesh.surface_get_material(si)):
					marked += 1
	for node2 in find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node2 as MultiMeshInstance3D
		if mmi == null:
			continue
		if _mark_warm(prewarmer, mmi.material_override):
			marked += 1
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			for si2 in mmi.multimesh.mesh.get_surface_count():
				if _mark_warm(prewarmer, mmi.multimesh.mesh.surface_get_material(si2)):
					marked += 1
	print("[rooftop] skip-prewarm: marked %d material refs warm" % marked)


func _mark_warm(prewarmer: Node, mat: Material) -> bool:
	if mat == null:
		return false
	prewarmer.call("mark_material_warm", mat)
	return true


func _flag_value(key: String) -> String:
	var prefix := "--" + key + "="
	for a in _cmd_flags():
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	return ""


## --rooftop-hide=city,route,river,central,traffic,fx：ablate 用，直接不加载。
func _hidden_modules() -> PackedStringArray:
	var raw := _flag_value("rooftop-hide")
	if raw.is_empty():
		return PackedStringArray()
	var out := PackedStringArray()
	for part in raw.split(",", false):
		out.append(part.strip_edges())
	return out


func _apply_rain_hide() -> void:
	var fx = modules.get("fx")
	if fx is Node:
		_hide_rain_branch(fx)
	# 其他模块里名字带 rain/splash 的节点也一并隐藏（fx 可能挂到别处）。
	for child in get_children():
		if child != fx and child is Node:
			_hide_rain_branch(child)


func _hide_rain_branch(node: Node) -> void:
	for child in node.get_children():
		var nm := String(child.name).to_lower()
		if nm.contains("rain") or nm.contains("splash"):
			if child is Node3D:
				(child as Node3D).visible = false
			if child is GPUParticles3D:
				(child as GPUParticles3D).emitting = false
		elif child is Node:
			_hide_rain_branch(child)


# ================================================================== 刷怪模块接线
func _setup_waves_async(loading: Node = null) -> void:
	if waves != null and is_instance_valid(waves):
		await waves.prewarm_parking_async(loading)
		return
	var path := _level_root.path_join("level/rooftop_waves.gd")
	if not ResourceLoader.exists(path):
		print("[rooftop] waves module missing: %s" % path)
		return
	var script: Script = await _load_res_async(path, "Script") as Script
	if script == null:
		return
	waves = script.new()
	if waves == null:
		return
	if waves is Node:
		(waves as Node).name = "RooftopWaves"
		add_child(waves)
	if waves.has_method("setup"):
		waves.setup(self, true)
	if waves.has_method("prewarm_parking_async") and not MonsterAudit.is_enabled():
		await waves.prewarm_parking_async(loading)
	print("[rooftop] waves module loaded (async): %s" % path)


func _setup_waves() -> void:
	if waves != null and is_instance_valid(waves):
		return
	var path := _level_root.path_join("level/rooftop_waves.gd")
	if not ResourceLoader.exists(path):
		print("[rooftop] waves module missing: %s" % path)
		return
	var script = load(path)
	if script == null or not (script is Script):
		return
	waves = script.new()
	if waves == null:
		return
	if waves is Node:
		(waves as Node).name = "RooftopWaves"
		add_child(waves)
	if waves.has_method("setup"):
		waves.setup(self)
	print("[rooftop] waves module loaded: %s" % path)


func _wave_call(method: String, args := []):
	if waves == null or not is_instance_valid(waves) or not waves.has_method(method):
		return null
	return waves.callv(method, args)


## A 顶预加载 parking 波：敌人节点/骨骼/材质在加载期建好，但隐藏且不进
## level.enemies（HUD 不会显示 9 个未激活敌人）。进入 parking 再激活，
## 避免「第一次到 B 坪」的长卡顿。
func _prewarm_parking_wave() -> void:
	if waves == null or not is_instance_valid(waves) or not waves.has_method("prewarm_parking"):
		return
	var t0 := Time.get_ticks_usec()
	waves.prewarm_parking()
	print("[rooftop] prewarm parking in %.1f ms (hidden, HUD total=%d)" % [
		(Time.get_ticks_usec() - t0) / 1000.0, total_enemies])


func _activate_parking_wave() -> void:
	if waves == null or not is_instance_valid(waves) or not waves.has_method("activate_parking_wave"):
		return
	var t0 := Time.get_ticks_usec()
	var group = waves.activate_parking_wave()
	if group is Array and not group.is_empty():
		_record_spawn(group)
		print("[rooftop] activate parking: %d enemies in %.1f ms" % [
			group.size(), (Time.get_ticks_usec() - t0) / 1000.0])


func _record_spawn(result) -> void:
	if result == null:
		return
	var list: Array = result if result is Array else [result]
	for e in list:
		if e == null or not is_instance_valid(e):
			continue
		if not enemies.has(e):
			enemies.append(e)
	_sync_enemy_counts()


## HUD 的 total_enemies 是「当前波数量」，不是本关累计：waves 清波时会把旧波
## 成员从 level.enemies 移除，但击杀后的尸体节点仍留在 enemies 里，所以有
## waves 时以它当前波组的大小为准。没有 waves 时退回 enemies.size()。
func _sync_enemy_counts() -> void:
	var total := enemies.size()
	var wave_name := ""
	if waves != null and is_instance_valid(waves) and waves.has_method("get_wave_enemies"):
		var group = waves.get_wave_enemies()
		if group is Array and not group.is_empty():
			var active := true
			if waves.has_method("parking_active") and waves.has_method("current_wave_name") \
					and String(waves.current_wave_name()) == "parking":
				active = bool(waves.parking_active())
			if active:
				total = group.size()
				if waves.has_method("current_wave_name"):
					wave_name = String(waves.current_wave_name())
	if total != total_enemies:
		total_enemies = total
		print("[rooftop] total_enemies -> %d (wave=%s)" % [total_enemies, wave_name])


# ================================================================== skip-to / autotest
func _traffic_node():
	var traffic = modules.get("traffic")
	return traffic if traffic != null and is_instance_valid(traffic) else null


func _car_for_phase(p: String):
	var traffic = _traffic_node()
	if traffic == null:
		return null
	if p == "target_appears" or p == "ascent":
		if traffic.has_method("spawn_target_car"):
			traffic.spawn_target_car(true)
		if traffic.has_method("get_target_car"):
			var t = traffic.get_target_car()
			if t != null and is_instance_valid(t):
				return t
		# 目标车没生成就不要退回主车流，否则 ascent/finish 会假通过。
		return null
	if traffic.has_method("get_main_car"):
		var m = traffic.get_main_car()
		if m != null and is_instance_valid(m):
			return m
	if traffic.has_method("get_player_car"):
		return traffic.get_player_car()
	return null


func _car_stand_xf(car) -> Transform3D:
	var xf: Transform3D = car.deck_transform() if car.has_method("deck_transform") else car.global_transform
	return _deck_stand_xf(xf)


func _deck_stand_xf(xf: Transform3D) -> Transform3D:
	var stand: Vector3 = xf.origin + Vector3.UP * 0.08 * U
	var fwd: Vector3 = -xf.basis.z
	var flat := Vector2(fwd.x, fwd.z)
	var yaw := PI
	if flat.length() > 0.01:
		yaw = atan2(-fwd.x, -fwd.z)
	return Transform3D(Basis(Vector3.UP, yaw), stand)


func _ride_checkpoint_xf():
	if ROOF_PHASES.has(phase) or phase == "finish":
		return null
	var traffic = _traffic_node()
	if traffic == null:
		return null
	# 首选 traffic 的安全重生点：当前车 → 最近乘坐过的车 → target/车队头。
	# 已登上目标车（或已在爬升）时强制回目标车甲板，绝不落到随机车流。
	var force_target := phase == "ascent" \
		or (phase == "target_appears" and _target_boarded_checkpoint)
	if traffic.has_method("get_safe_respawn"):
		var safe = traffic.get_safe_respawn("target_boarded" if force_target else phase, force_target)
		if safe is Transform3D and (safe as Transform3D).origin.length_squared() > 0.01:
			return _deck_stand_xf(safe)
	var car = null
	if traffic.has_method("get_player_car"):
		car = traffic.get_player_car()
	if car == null and (phase == "target_appears" or phase == "ascent") and traffic.has_method("get_target_car"):
		car = traffic.get_target_car()
	if car == null and traffic.has_method("get_main_car"):
		car = traffic.get_main_car()
	if car == null or not is_instance_valid(car):
		return null
	return _car_stand_xf(car)


func _mount_player_on_car(car: Node3D, keep_hp: bool) -> void:
	if car == null or not is_instance_valid(car) or player == null:
		return
	var traffic = _traffic_node()
	_place_at(_car_stand_xf(car), keep_hp)
	if traffic != null:
		traffic.set("_car_cache_serial", -1)
		if traffic.has_method("_update_platforms"):
			traffic.call("_update_platforms")
	if waves != null and is_instance_valid(waves) and waves.has_method("_sync_ride_platforms"):
		waves.call("_sync_ride_platforms")
	if "riding_car" in player:
		player.riding_car = car
	if "frame_velocity" in player and "world_velocity" in car:
		player.frame_velocity = car.world_velocity
	if "_last_carried_car" in player:
		player._last_carried_car = car
	if "_last_carried_xf" in player:
		player._last_carried_xf = car.curr_transform if "curr_transform" in car else car.global_transform
	_car_stand_ref = car
	_car_stand_stable_t = CAR_STAND_UNLOCK_S
	if traffic != null and traffic.has_method("mark_player_mounted_on_car"):
		traffic.call("mark_player_mounted_on_car", car)
	elif traffic != null and traffic.has_method("_update_player_state"):
		traffic.call("_update_player_state")


func _sync_traffic_flow_for_respawn(traffic) -> void:
	if traffic == null or not is_instance_valid(traffic):
		return
	traffic.set("_car_cache_serial", -1)
	var flow = traffic.get("_flow")
	if flow == null or not is_instance_valid(flow):
		return
	if flow.get("_native_flow") == null or not flow.has_method("_sync_one_car_from_native"):
		return
	var cars_t = flow.get("_cars_t")
	var cpx = flow.get("_car_px")
	var cpy = flow.get("_car_py")
	var cpz = flow.get("_car_pz")
	var crzx = flow.get("_car_rzx")
	var crzz = flow.get("_car_rzz")
	var cs = flow.get("_car_s")
	var cspd = flow.get("_car_spd")
	var cloop = flow.get("_car_is_loop")
	if not (cars_t is Array) or not (cpx is PackedFloat32Array):
		return
	var n := mini(cars_t.size(), cpx.size())
	for ci in n:
		if cpy[ci] < -1e8:
			continue
		flow.call("_sync_one_car_from_native", ci, cpx[ci], cpy[ci], cpz[ci],
			crzx[ci], crzz[ci], cs[ci], cspd[ci], cloop[ci], true, false, 60.0)
		var c = cars_t[ci]
		if c != null and is_instance_valid(c):
			c.prev_transform = c.curr_transform
			c.step_delta = Vector3.ZERO
			c.yaw_delta = 0.0
			c.just_teleported = false


func _finalize_respawn_car(traffic, rcar, cp_phase: String, force_target: bool) -> Node3D:
	if traffic == null or not is_instance_valid(traffic):
		return rcar
	var flow = traffic.get("_flow")
	if not force_target and cp_phase == "river_wave" and flow != null and is_instance_valid(flow):
		var bad_pos := (rcar == null or not is_instance_valid(rcar))
		if not bad_pos:
			var rxf: Transform3D = rcar.curr_transform if "curr_transform" in rcar else rcar.global_transform
			var rm := rxf.origin / U
			if String(rcar.get("route_kind")) != "feeder" or rm.z > 2150.0 or absf(rm.x) > 180.0:
				bad_pos = true
		if bad_pos and flow.has_method("closest_car_to"):
			var near_c = flow.call("closest_car_to", Vector3(0.0, 62.0, 2016.0), 400.0, "feeder")
			if near_c != null and is_instance_valid(near_c):
				rcar = near_c
				traffic.set("_player_car", rcar)
				traffic.set("_last_player_car", rcar)
				traffic.set("_debug_anchor_car", rcar)
				if traffic.has_method("reset_active_wave_cars_for_respawn"):
					traffic.call("reset_active_wave_cars_for_respawn", rcar, cp_phase)
	if rcar == null or not is_instance_valid(rcar):
		return null
	if flow != null and is_instance_valid(flow) and "flow_index" in rcar and "just_teleported" in rcar:
		if flow.get("_native_flow") != null:
			var fi := int(rcar.get("flow_index"))
			var cs = flow.get("_car_s")
			var cloop = flow.get("_car_is_loop")
			if cs is PackedFloat32Array and cloop is PackedByteArray and fi >= 0 and fi < cs.size() and fi < cloop.size():
				var want_loop := 1 if bool(rcar.get("is_loop")) else 0
				if absf(cs[fi] - float(rcar.get("flow_s"))) > 0.05 or int(cloop[fi]) != want_loop:
					rcar.set("just_teleported", true)
					if flow.has_method("_sync_native_flow_state"):
						flow.call("_sync_native_flow_state")
					if flow.has_method("_step_native"):
						flow.call("_step_native", 0.0)
					if rcar.has_method("refresh_position"):
						rcar.call("refresh_position", float(traffic.get("_time")), true)
					rcar.set("just_teleported", false)
	if "curr_transform" in rcar and "prev_transform" in rcar:
		rcar.prev_transform = rcar.curr_transform
	if "step_delta" in rcar:
		rcar.step_delta = Vector3.ZERO
	if "yaw_delta" in rcar:
		rcar.yaw_delta = 0.0
	return rcar


func _mount_respawn_car_if_river(keep_hp: bool) -> bool:
	if not RIVER_PHASES.has(checkpoint_phase) or checkpoint_phase == "finish":
		return false
	var traffic = _traffic_node()
	if traffic == null or not traffic.has_method("prepare_respawn_car"):
		return false
	_sync_traffic_flow_for_respawn(traffic)
	# Direct target-car respawn: boarded the target car (or already in the ascent) means the
	# player must ALWAYS come back on top of _target_car, never on a random flow car.
	var force_target := checkpoint_phase == "ascent" \
		or (checkpoint_phase == "target_appears" and _target_boarded_checkpoint)
	var rcar = traffic.prepare_respawn_car("target_boarded" if force_target else checkpoint_phase, force_target)
	rcar = _finalize_respawn_car(traffic, rcar, checkpoint_phase, force_target)
	if rcar == null or not is_instance_valid(rcar):
		return false
	_mount_player_on_car(rcar, keep_hp)
	return true


func _skip_to(p: String, announce := true) -> bool:
	if not PHASES.has(p):
		print("[rooftop] skip-to unknown phase: %s" % p)
		return false
	match p:
		"parking":
			set_phase("parking", false)
			if checkpoints.has("parking"):
				_place_at(checkpoints["parking"]["xf"], true)
			spawn_parking_wave()
			print("[rooftop] skip-to parking OK")
			return true
		"roof_c":
			set_phase("roof_c", false)
			if checkpoints.has("roof_c"):
				_place_at(checkpoints["roof_c"]["xf"], true)
			print("[rooftop] skip-to roof_c OK")
			return true
		"finish":
			_arrive_finish()
			print("[rooftop] skip-to finish OK")
			return true
		_:
			pass
	var skip_traffic = _traffic_node()
	if skip_traffic != null and (p == "upper_waves" or p == "target_appears" or p == "ascent"):
		# traffic 的 upper/target 门在 z>3000；capture skip-to 直接把主车流
		# 放到上城 loop 起点，目标车再用 spawn_target_car(true) 强制生成。
		if skip_traffic.has_method("debug_set_convoy_s"):
			skip_traffic.debug_set_convoy_s(0.0, "loop")
	var car = _car_for_phase(p)
	if car == null:
		print("[rooftop] skip-to %s FAIL: no traffic car" % p)
		return false
	_mount_player_on_car(car, true)
	set_phase(p, false)
	if skip_traffic != null and skip_traffic.has_method("record_checkpoint_moment"):
		skip_traffic.record_checkpoint_moment(p, true)
	if p == "target_appears" or p == "ascent":
		_skip_ride_car = car
	if skip_traffic != null and skip_traffic.has_method("_update_player_state"):
		if (p == "target_appears" or p == "ascent") and skip_traffic.has_method("get_player_car"):
			var pcar = skip_traffic.get_player_car()
			if pcar != car:
				_mount_player_on_car(car, true)
				pcar = skip_traffic.get_player_car()
			print("[rooftop] skip-to %s player_car==target: %s" % [p, str(pcar == car)])
	match p:
		"river_wave":
			spawn_river_wave()
		"upper_waves":
			spawn_upper_waves()
		"target_appears":
			# 玩家已在目标车甲板上；跳过模式直接刷满最终波（幂等），并保存登车检查点。
			on_target_car_boarded()
			spawn_final_wave()
		"ascent":
			on_target_car_boarded()
			var traffic = _traffic_node()
			if traffic != null and traffic.has_method("begin_target_ascent"):
				traffic.begin_target_ascent()
		_:
			pass
	if announce:
		var hud = _hud()
		if hud != null:
			hud.show_banner("跳过到 %s" % String(PHASE_LABELS.get(p, p)), "", 1.2)
	print("[rooftop] skip-to %s OK car=%s" % [p, str(car.name) if car is Node else "?"])
	return true


func _autotest_wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


# ================================================================== C 跳 / 重生自检
## --rooftop-c-jump-test：skip 到 roof_c，从 (0,77,1986) 前跑 + 跳 + 空中冲刺
## + 二段跳，记录是否在落到车甲板（y≈62）前被 _check_respawn 判死、是否落到
## ride car、phase 是否切 river_wave。只用验证 P0，不改正常输入。
var _ctest_active := false
var _ctest_respawned := false
var _ctest_respawn_y := 0.0


## 等 loading 结束 + 关卡真正开始 step：capture 冷启动可加载 30s+，期间
## 玩家不会 step。用 state!=intro + current_scene.process_mode 判定，
## 最多等 45s（capture freeze=1 时可能等满，ctest 请用 --capture-freeze=0）。
func _wait_scene_ready(label: String, max_s := 45.0) -> void:
	var t0 := Time.get_ticks_msec()
	var session = get_node_or_null("/root/TurnSession")
	while true:
		var loading = session.get("_loading") if session != null else null
		var scene: Node = get_tree().current_scene
		var scene_ready: bool = scene != null and scene.process_mode != Node.PROCESS_MODE_DISABLED
		var stepped: bool = String(state) != "intro" and String(state) != "dead"
		if loading == null and scene_ready and stepped:
			break
		if float(Time.get_ticks_msec() - t0) / 1000.0 >= max_s:
			break
		await get_tree().create_timer(0.2).timeout
	print("[%s] scene ready after %.1fs (state=%s process_mode=%d)" % [
		label, (Time.get_ticks_msec() - t0) / 1000.0, state, process_mode])


## capture 下 main.gd 会因为「未接管鼠标」跳过 player/level 模拟；测试期间
## 强制关掉这个门，让玩家真的 step（ctest 用 --capture-freeze=0）。
func _test_release_mouse_gate() -> void:
	var main_scene := get_parent()
	if main_scene != null and main_scene.get("_mouse_capture_enabled") != null:
		main_scene.set("_mouse_capture_enabled", false)
		print("[ctest] mouse capture gate disabled for test")


func _run_c_jump_test() -> void:
	print("[ctest] begin")
	_autotest_shots_dir = _flag_value("rooftop-autotest-shots")
	if not _autotest_shots_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_autotest_shots_dir)
	if player == null or player.rig == null:
		print("[ctest] FAIL: no player")
		get_tree().quit(1)
		return
	_test_release_mouse_gate()
	await _wait_scene_ready("ctest", 45.0)
	if not _skip_to("roof_c", false):
		print("[ctest] FAIL: skip-to roof_c")
		get_tree().quit(1)
		return
	var traffic = _traffic_node()
	var target_x := 0.0
	if traffic != null and traffic.has_method("debug_set_convoy_x"):
		traffic.debug_set_convoy_x(0.0, 62.0)
		var mcar = traffic.get_main_car() if traffic.has_method("get_main_car") else null
		if mcar != null and is_instance_valid(mcar):
			target_x = clampf(mcar.deck_transform().origin.x / U, -16.0, 16.0)
		if traffic.get("paused") != null:
			traffic.set("paused", true)
		print("[ctest] stream target pinned at x=%.1fm z=2000..2016 (traffic paused)" % target_x)
	await _autotest_wait(0.25)
	var rig = player.rig
	_place_at(Transform3D(Basis(Vector3.UP, PI), Vector3(target_x, 77.0, 1986.0) * U), true)
	rig.ground_height = 77.0 * U
	rig.vertical_velocity = 0.0
	rig.jump_state = "GROUND"
	_ctest_active = true
	_ctest_respawned = false
	_ctest_respawn_y = 0.0
	await _autotest_snap("c_before_jump")
	var shipped := false
	var min_y := 999.0
	var landed := false
	# 前跑 → 起跳 → 空中冲刺 → 二段跳（直接调 rig，不依赖真实输入映射）。
	Input.action_press("move_forward")
	await _autotest_wait(0.20)
	rig.request_jump()
	await _autotest_wait(0.16)
	rig.request_dash(Vector3(0, 0, -1))
	await _autotest_wait(0.30)
	rig.vertical_velocity = P.jump_velocity()
	rig.jump_state = "AIR"
	rig.jump_t = 0.0
	rig.air_time = 0.0
	for _i in 120:
		await _autotest_wait(0.05)
		if player == null or player.rig == null:
			break
		var pos: Vector3 = rig.global_position
		min_y = minf(min_y, pos.y / U)
		var top := _ride_platform_top(pos)
		if top > -INF * 0.5 and absf(pos.y - top) <= 1.6 * U and String(rig.jump_state) != "AIR":
			landed = true
			Input.action_release("move_forward")
		if phase == "river_wave":
			shipped = true
		if landed and shipped:
			break
	Input.action_release("move_forward")
	await _autotest_snap("c_landed")
	if traffic != null and is_instance_valid(traffic) and traffic.get("paused") != null:
		traffic.set("paused", false)
	var ok := (not _ctest_respawned) and landed and shipped and min_y >= 60.5
	print("[ctest] min_y=%.2fm landed=%s phase=%s respawned=%s (y=%.2f)" % [
		min_y, str(landed), phase, str(_ctest_respawned), _ctest_respawn_y])
	# 所有车都必须可站：随便挑一辆 continuous-flow 车，放上去后跟着它走，
	# 再确认 traffic 仍把玩家判在这辆车上（不是只有车队头车能站）。
	var flow_ok := false
	if traffic != null and is_instance_valid(traffic) and traffic.has_method("get_ride_platforms"):
		if traffic.get("paused") != null:
			traffic.set("paused", false)
		var flow_car = null
		for pl in traffic.get_ride_platforms():
			if pl is Dictionary and String(pl.get("group", "")) == "flow":
				var c = pl.get("car")
				if c != null and is_instance_valid(c):
					var cp: Vector3 = c.deck_transform().origin / U
					if float(c.get("direction")) > 0.0 and absf(cp.x) < 120.0 and cp.z < 2050.0:
						flow_car = c
						break
		if flow_car != null and is_instance_valid(flow_car):
			_place_at(_deck_stand_xf(flow_car.deck_transform()), true)
			var stand_from: Vector3 = player.rig.global_position
			var car_from: Vector3 = flow_car.deck_transform().origin
			await _autotest_wait(0.6)
			var pcar = traffic.get_player_car() if traffic.has_method("get_player_car") else null
			var stand_moved: float = player.rig.global_position.distance_to(stand_from)
			var car_moved: float = flow_car.deck_transform().origin.distance_to(car_from)
			flow_ok = pcar == flow_car and stand_moved > 2.0
			print("[ctest] flow car stand: car=%s at=%s player=%s pcar=%s at=%s moved=%.2f car=%.2f %s" % [
				str(flow_car.name), str(flow_car.deck_transform().origin / U),
				str(player.rig.global_position / U),
				str(pcar.name if pcar != null else "null"),
				str(pcar.deck_transform().origin / U if pcar != null and pcar.has_method("deck_transform") else Vector3.ZERO),
				stand_moved / U, car_moved / U, "OK" if flow_ok else "FAIL"])
			# Jump inheritance: leaving the fast car must keep its horizontal
			# world velocity in player.frame_velocity, keep relative _vel_h ~ 0,
			# and land right back on the same speeding car.
			rig.request_jump()
			await _autotest_wait(0.28)
			var vh: Variant = player.rig.get("_vel_h")
			var vh_vec: Vector3 = vh if vh is Vector3 else Vector3.ZERO
			var fvel: Vector3 = player.frame_velocity if "frame_velocity" in player else Vector3.ZERO
			var hv: float = (fvel + vh_vec).length() / U
			var rel_hv: float = vh_vec.length() / U
			var end_j := -1
			for _j in 240:
				await get_tree().process_frame
				if _j >= 8 and String(rig.jump_state) != "AIR" and String(rig.jump_state) != "TAKEOFF":
					end_j = _j
					break
			await get_tree().process_frame
			var pcar_after = traffic.get_player_car() if traffic.has_method("get_player_car") else null
			var rcar = player.get("riding_car")
			var relanded: bool = (pcar_after == flow_car)
			var jump_ok: bool = hv > 12.0 and rel_hv < 2.5 and relanded
			flow_ok = flow_ok and jump_ok
			print("[ctest] flow jump inherit world_vh=%.2f m/s rel_vh=%.2f m/s relanded=%s j=%d state=%s gh=%.2f rcar=%s pcar=%s p=%s car=%s %s" % [
				hv, rel_hv, str(relanded), end_j, String(rig.jump_state), float(rig.ground_height) / U,
				str(rcar.name if rcar != null else "null"),
				str(pcar_after.name if pcar_after != null else "null"),
				str(player.rig.global_position / U),
				str(flow_car.deck_transform().origin / U),
				"OK" if jump_ok else "FAIL"])
	ok = ok and flow_ok
	print("[ctest] %s" % ("PASS" if ok else "FAIL"))
	_ctest_active = false
	# 测试自己结束进程（capture 驱动 --capture-quit=0 只负责截图）。
	get_tree().quit(0 if ok else 1)


func _run_city_audit() -> void:
	print("[city-audit] begin")
	_test_release_mouse_gate()
	await _wait_scene_ready("city-audit", 45.0)
	var traffic = _traffic_node()
	var city = modules.get("city")
	var ok: bool = traffic != null and city != null and bool(city.has_method("get_building_boxes_near_m"))
	if not ok:
		print("[city-audit] FAIL: missing traffic/city")
		get_tree().quit(1)
		return
	var flow = traffic.get("_flow")
	var clip_count := 0
	var first_clips: Array = []
	# 1) Sweep ALL 5 lanes of feeder + uptown loop every 6 m for building overlap.
	if flow != null:
		var feeder_rt = flow.get_feeder_path()
		var loop_rt = flow.get_loop_path()
		for pair in [[feeder_rt, "feeder"], [loop_rt, "loop"]]:
			var rt = pair[0]
			var rname := String(pair[1])
			if rt == null:
				continue
			var s := 0.0
			while s < float(rt.total_length):
				var sm: Dictionary = rt.sample_at(s)
				var pt: Vector3 = sm["pos"]
				var tan: Vector3 = sm["tangent"]
				var right := Vector3(-tan.z, 0.0, tan.x).normalized()
				for lane in flow.LANES:
					var cpos: Vector3 = pt + right * float(lane["lat"]) + Vector3(0.0, float(lane["y_off"]), 0.0)
					var boxes: Array = city.get_building_boxes_near_m(cpos, 20.0)
					for b in boxes:
						if cpos.y >= float(b["y0"]) - 2.0 and cpos.y <= float(b["y1"]) + 2.0:
							if absf(cpos.x - float(b["cx"])) < float(b["hx"]) + 4.4 and absf(cpos.z - float(b["cz"])) < float(b["hz"]) + 4.4:
								clip_count += 1
								if first_clips.size() < 5:
									first_clips.append("%s s=%.0f at %s hit (%s,%s)" % [rname, s, str(cpos), str(b["cx"]), str(b["cz"])])
				s += 6.0
	var routes_dict = traffic.get("_routes")
	if routes_dict is Dictionary:
		for rname in ["parallel", "parallel_b", "vertical", "vertical_b", "target"]:
			var rt2 = routes_dict.get(rname)
			if rt2 == null:
				continue
			var s2 := 0.0
			while s2 < float(rt2.total_length):
				var sm2: Dictionary = rt2.sample_at(s2)
				var cpos2: Vector3 = sm2["pos"]
				for b in city.get_building_boxes_near_m(cpos2, 24.0):
					if cpos2.y >= float(b["y0"]) - 2.0 and cpos2.y <= float(b["y1"]) + 2.0:
						if absf(cpos2.x - float(b["cx"])) < float(b["hx"]) + 10.0 and absf(cpos2.z - float(b["cz"])) < float(b["hz"]) + 10.0:
							clip_count += 1
							if first_clips.size() < 5:
								first_clips.append("%s s=%.0f at %s hit (%s,%s)" % [rname, s2, str(cpos2), str(b["cx"]), str(b["cz"])])
				s2 += 10.0
	var flow_clear := clip_count == 0
	print("[city-audit] flow corridor clips=%d %s %s" % [clip_count, str(first_clips), "OK" if flow_clear else "FAIL"])
	ok = ok and flow_clear

	# 2) Uptown player building collision: fire player at 42 m/s toward a tall skyscraper wall.
	var col_ok := false
	var target_box := {}
	var boxes_up: Array = city.get_building_boxes_near_m(Vector3(150.0, 64.0, 3550.0), 320.0)
	for b in boxes_up:
		if float(b["y1"]) > 130.0 and float(b["hx"]) > 8.0 and float(b["hz"]) > 8.0:
			target_box = b
			break
	if not target_box.is_empty():
		var bx := float(target_box["cx"])
		var bz := float(target_box["cz"])
		var bhz := float(target_box["hz"])
		var test_p := Vector3(bx, 64.0, bz - bhz - 8.0) * U
		set_phase("river_wave", false)
		_place_at(Transform3D(Basis.IDENTITY, test_p), true)
		if waves != null and waves.has_method("_sync_building_boxes"):
			waves._building_box_pos = Vector3(1e12, 0, 0)
			waves._sync_building_boxes()
		player.frame_velocity = Vector3(0.0, 0.0, 42.0 * U)
		player.rig.jump_state = "AIR"
		player.rig.vertical_velocity = 0.0
		var penetrated := false
		for _f in 30:
			await get_tree().physics_frame
			var pm: Vector3 = player.rig.position / U
			if absf(pm.x - bx) < float(target_box["hx"]) + 0.3 and pm.z > bz - bhz + 0.1 and pm.z < bz + bhz - 0.1:
				penetrated = true
		col_ok = not penetrated and (player.rig.position.z / U) <= (bz - bhz + 0.05)
		print("[city-audit] player wall collision end_z=%.2fm wall_face=%.2fm penetrated=%s %s" % [
			player.rig.position.z / U, bz - bhz, str(penetrated), "OK" if col_ok else "FAIL"])
	ok = ok and col_ok

	# 3) Dynamic aerial escort pathfinding toward player's FlowCar in Uptown loop.
	var escort_ok := false
	if flow != null:
		var ucar = flow.car_at_s(1200.0, "loop")
		if ucar != null and is_instance_valid(ucar):
			set_phase("upper_waves", false)
			state = "fight"
			_mount_player_on_car(ucar, false)
			player.invuln = 30.0
			await _autotest_wait(0.3)
			var ecar = traffic.spawn_escort_police("police")
			var escort_clips := 0
			var flight_t := 0.0
			while flight_t < 7.0:
				await get_tree().process_frame
				flight_t += minf(get_process_delta_time(), 0.05)
				if ecar == null or not is_instance_valid(ecar):
					break
				var em: Vector3 = ecar.curr_transform.origin / U
				for b in city.get_building_boxes_near_m(em, 20.0):
					if em.y >= float(b["y0"]) - 1.0 and em.y <= float(b["y1"]) + 1.0:
						if absf(em.x - float(b["cx"])) < float(b["hx"]) + 1.5 and absf(em.z - float(b["cz"])) < float(b["hz"]) + 1.5:
							escort_clips += 1
			var dist_m: float = (ecar.curr_transform.origin - ucar.curr_transform.origin).length() / U if (ecar != null and is_instance_valid(ecar)) else 999.0
			var pcar_now = traffic.get_player_car() if traffic.has_method("get_player_car") else null
			escort_ok = escort_clips == 0 and dist_m <= 24.0 and pcar_now == ucar
			print("[city-audit] aerial escort clips=%d final_dist=%.1fm pcar==ucar:%s (p=%s u=%s rcar=%s) %s" % [
				escort_clips, dist_m, str(pcar_now == ucar),
				str(player.rig.global_position / U), str(ucar.curr_transform.origin / U),
				str(player.get("riding_car").name if player.get("riding_car") != null else "null"),
				"OK" if escort_ok else "FAIL"])
	ok = ok and escort_ok

	# 4) Turning curve centripetal sync: standing on a FlowCar taking a sharp bend must NOT fling player.
	var turn_ok := false
	if flow != null and flow.has_method("car_at_s"):
		var tcar_turn = flow.car_at_s(1380.0, "feeder")
		if tcar_turn != null and is_instance_valid(tcar_turn):
			set_phase("river_wave", false)
			state = "fight"
			if traffic != null and traffic.get("paused") != null:
				traffic.set("paused", false)
			_mount_player_on_car(tcar_turn, false)
			player.invuln = 30.0
			var start_fwd := Vector3(-tcar_turn.curr_transform.basis.z.x, 0.0, -tcar_turn.curr_transform.basis.z.z).normalized()
			var start_yaw := atan2(-start_fwd.x, -start_fwd.z)
			var max_drift := 0.0
			var stayed := true
			var t_turn := 0.0
			while t_turn < 5.5:
				await get_tree().physics_frame
				t_turn += get_physics_process_delta_time()
				if not is_instance_valid(tcar_turn):
					stayed = false
					break
				var loc: Vector3 = (tcar_turn.curr_transform.affine_inverse() * player.rig.global_position) / U
				var d_xz := Vector2(loc.x, loc.z).length()
				max_drift = maxf(max_drift, d_xz)
				if player.get("riding_car") != tcar_turn or d_xz >= 1.2:
					stayed = false
			var end_fwd := Vector3(-tcar_turn.curr_transform.basis.z.x, 0.0, -tcar_turn.curr_transform.basis.z.z).normalized()
			var end_yaw := atan2(-end_fwd.x, -end_fwd.z)
			var yaw_deg := absf(rad_to_deg(wrapf(end_yaw - start_yaw, -PI, PI)))
			turn_ok = stayed and max_drift < 1.0 and yaw_deg > 18.0
			print("[city-audit] turning curve carry drift=%.2fm yaw_delta=%.1fdeg stayed=%s %s" % [
				max_drift, yaw_deg, str(stayed), "OK" if turn_ok else "FAIL"])
	ok = ok and turn_ok

	# 5) Target car ascent climb pitch == 0 deg (level deck).
	var pitch_ok := false
	if traffic != null and traffic.has_method("spawn_target_car") and traffic.has_method("begin_target_ascent"):
		var tcar = traffic.spawn_target_car(true)
		if tcar != null and is_instance_valid(tcar):
			traffic.begin_target_ascent()
			var max_pitch_deg := 0.0
			var apath = traffic.get("_target_ascent")
			if apath != null and apath.has_method("sample_at"):
				var tlen := float(apath.total_length)
				for i in 41:
					var sm: Dictionary = apath.sample_at(tlen * float(i) / 40.0)
					var clamped_b: Basis = traffic._clamped_pitch_basis(sm["tangent"])
					var fwd_b: Vector3 = -clamped_b.z
					var flat_len := Vector2(fwd_b.x, fwd_b.z).length()
					var pdeg := absf(rad_to_deg(atan2(fwd_b.y, maxf(flat_len, 1e-4))))
					max_pitch_deg = maxf(max_pitch_deg, pdeg)
				pitch_ok = max_pitch_deg <= 0.01
			print("[city-audit] ascent max_pitch=%.2fdeg (==0deg) %s" % [
				max_pitch_deg, "OK" if pitch_ok else "FAIL"])
	ok = ok and pitch_ok

	print("[city-audit] RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


## --rooftop-respawn-test：parking 波未清时把玩家丢到 B 坪下方 / 走死亡复位，
## 必须回到 A 顶开局点 (0,80,1792)，checkpoint_phase 仍是 roof_a。
func _run_respawn_test() -> void:
	print("[respawn-test] begin")
	if player == null or player.rig == null:
		print("[respawn-test] FAIL: no player")
		get_tree().quit(1)
		return
	_test_release_mouse_gate()
	await _wait_scene_ready("respawn-test", 45.0)
	var rig = player.rig
	var spawn_a := Vector3(0.0, 80.0, 1792.0)
	var spawn_c := Vector3(0.0, 77.0, 1962.0)
	var ok := true
	# ---- 0) 坠落必须走战斗死亡同一条路：alive=false + 坠亡死因（红屏文案由 HUD 拼）----
	if P.getb("rules.god_mode"):
		print("[respawn-test] skip unified-death check (god mode)")
	else:
		_respawn_cd = 0.0
		rig.global_position = Vector3(0.0, -1.0, 1855.0) * U
		rig.ground_height = 0.0
		rig.vertical_velocity = 0.0
		rig.jump_state = "AIR"
		var triggered := _check_respawn()
		var died: bool = triggered and (not player.alive) and player.last_cause.begins_with("死于")
		ok = ok and died
		print("[respawn-test] unified_fall_death triggered=%s alive=%s cause='%s' %s" % [
			str(triggered), str(player.alive), player.last_cause, "OK" if died else "FAIL"])
		_respawn("测试恢复")
	# 后续用例只验证检查点/复位位置：强制即时复位，不再进入死亡态。
	_respawn_test_active = true
	# ---- 1) parking 未清：B 坪坠落必须回 A ----
	if not _skip_to("parking", false):
		print("[respawn-test] FAIL: skip-to parking")
		get_tree().quit(1)
		return
	await _autotest_wait(0.4)
	var alive_parking := int(_wave_call("wave_alive")) if _wave_call("wave_alive") != null else -1
	var cp_before := checkpoint_phase
	var fall_a := _force_fall_respawn(Vector3(0.0, -1.0, 1855.0))
	var case1 := fall_a.distance_to(spawn_a) < 1.5 and checkpoint_phase == "roof_a"
	ok = ok and case1 and cp_before == "roof_a"
	print("[respawn-test] parking_uncleared alive=%d checkpoint=%s fall->(%.2f, %.2f, %.2f) %s" % [
		alive_parking, cp_before, fall_a.x, fall_a.y, fall_a.z, "OK" if case1 else "FAIL"])
	# ---- 2) parking 已清：仍然回 A（B 坪不再作为检查点）----
	_wave_call("kill_all")
	await _autotest_wait(0.5)
	var alive_after := int(_wave_call("wave_alive")) if _wave_call("wave_alive") != null else -1
	var fall_a2 := _force_fall_respawn(Vector3(0.0, -1.0, 1860.0))
	var case2 := fall_a2.distance_to(spawn_a) < 1.5 and checkpoint_phase == "roof_a"
	ok = ok and case2
	print("[respawn-test] parking_cleared alive=%d checkpoint=%s fall->(%.2f, %.2f, %.2f) %s" % [
		alive_after, checkpoint_phase, fall_a2.x, fall_a2.y, fall_a2.z, "OK" if case2 else "FAIL"])
	# ---- 3) roof_c：回 C 楼顶 ----
	if not _skip_to("roof_c", false):
		print("[respawn-test] FAIL: skip-to roof_c")
		get_tree().quit(1)
		return
	await _autotest_wait(0.3)
	var fall_c := _force_fall_respawn(Vector3(0.0, -1.0, 1962.0))
	var case3 := fall_c.distance_to(spawn_c) < 1.5 and checkpoint_phase == "roof_c"
	ok = ok and case3
	print("[respawn-test] roof_c fall->(%.2f, %.2f, %.2f) checkpoint=%s %s" % [
		fall_c.x, fall_c.y, fall_c.z, checkpoint_phase, "OK" if case3 else "FAIL"])
	# ---- 3a) C 楼侧墙坠落必须走 constrain_player 的复位分支：复位是瞬移，
	# previous 还在楼外，若不提前 return，MoveSolver 会解算跨墙线段并把玩家
	# 顶到 C 侧护栏外（|x|≈20+）而不是检查点 (0, 77, 1962)。
	var side_prev := [Vector3(21.5, 2.0, 1965.0), Vector3(-21.5, 2.0, 1965.0)]
	var side_ok := true
	for side_i in side_prev.size():
		var prev_m: Vector3 = side_prev[side_i]
		var fall_side := _force_fall_respawn_via_constrain(
			prev_m, Vector3(prev_m.x, 0.5, prev_m.z))
		var at_cp := fall_side.distance_to(spawn_c) < 1.5
		var inside := absf(fall_side.x) < 19.0
		var side_case := at_cp and inside and checkpoint_phase == "roof_c"
		side_ok = side_ok and side_case
		print("[respawn-test] roof_c side_fall %s prev_x=%.1f ->(%.2f, %.2f, %.2f) %s" % [
			"E" if prev_m.x > 0.0 else "W", prev_m.x,
			fall_side.x, fall_side.y, fall_side.z, "OK" if side_case else "FAIL"])
	ok = ok and side_ok
	# ---- 3b) corridor (z=1932) must NOT trigger roof_c; only Building C (z=1955) triggers roof_c ----
	_skip_to("parking", false)
	await _autotest_wait(0.2)
	_place_at(Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 76.2, 1932.0) * U), true)
	_update_phase_from_player()
	var corridor_stayed := (phase == "parking")
	_place_at(Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 77.2, 1955.0) * U), true)
	_update_phase_from_player()
	var roofc_triggered := (phase == "roof_c")
	var case3b := corridor_stayed and roofc_triggered
	ok = ok and case3b
	print("[respawn-test] corridor_no_trigger=%s roof_c_trigger=%s %s" % [
		str(corridor_stayed), str(roofc_triggered), "OK" if case3b else "FAIL"])

	# ---- 4) river：里程碑检查点随机回中立车流 + 敌方警车重置靠拢 ----
	var traffic = _traffic_node()
	if traffic != null and traffic.has_method("debug_set_convoy_x"):
		traffic.debug_set_convoy_x(0.0, 62.0)
	await _autotest_wait(0.2)
	var car = traffic.get_main_car() if traffic != null and traffic.has_method("get_main_car") else null
	var car_ok := car != null and is_instance_valid(car)
	if car_ok:
		_mount_player_on_car(car, true)
		set_phase("river_wave", false)
		if traffic.has_method("record_checkpoint_moment"):
			traffic.record_checkpoint_moment("river_wave", true)
		spawn_river_wave()
		await _autotest_wait(0.25)
		var escorts: Array = traffic.get_escorts() if traffic.has_method("get_escorts") else []
		var escort_car = escorts[0] if not escorts.is_empty() else null
		if escort_car != null and is_instance_valid(escort_car):
			_mount_player_on_car(escort_car, true)
			await _autotest_wait(0.15)
		var fall_src_x: float = player.rig.global_position.x / U
		var fall_src_z: float = player.rig.global_position.z / U
		var fall_r := _force_fall_respawn(Vector3(fall_src_x, -3.0, fall_src_z))
		var resp_car = player.get("riding_car")
		var neutral_ok: bool = resp_car != null and is_instance_valid(resp_car) and resp_car != escort_car and String(resp_car.get("group")) == "flow"
		var escort_dist := 999.0
		if escort_car != null and is_instance_valid(escort_car):
			escort_dist = (escort_car.curr_transform.origin / U).distance_to(fall_r)
		var case4 := checkpoint_phase == "river_wave" and neutral_ok and escort_dist >= 60.0 and absf(fall_r.x) <= 130.0
		ok = ok and case4
		print("[respawn-test] river neutral=%s escort_reset_dist=%.1fm fall->(%.2f, %.2f, %.2f) checkpoint=%s %s" % [
			str(neutral_ok), escort_dist, fall_r.x, fall_r.y, fall_r.z, checkpoint_phase,
			"OK" if case4 else "FAIL"])
	else:
		ok = false
		print("[respawn-test] river FAIL: no convoy car")
	# ---- 5) target_appears：登车检查点重生必须直接骑在目标车上（绝不是随机车流），
	#      清掉旧最终波，并重开与首次登车完全一致的 10s 爬升延迟 + 第 1 段（2 wheel）。
	if not _skip_to("target_appears", false):
		ok = false
		print("[respawn-test] target_appears FAIL: skip-to")
	else:
		await _autotest_wait(0.4)
		var tcar = traffic.get_target_car() if traffic.has_method("get_target_car") else null
		var cars_before: Array = traffic.get_final_wave_cars() if traffic.has_method("get_final_wave_cars") else []
		var boarded_before := _target_boarded_checkpoint
		var pos_before: Vector3 = player.rig.global_position / U
		var fall_t := _force_fall_respawn(Vector3(pos_before.x, -3.0, pos_before.z))
		var on_target: bool = tcar != null and is_instance_valid(tcar) \
			and traffic.get_player_car() == tcar
		var deck_dist := 999.0
		if tcar != null and is_instance_valid(tcar):
			var local: Vector3 = tcar.deck_transform().affine_inverse() * player.rig.global_position / U
			deck_dist = Vector2(local.x, local.z).length()
		var cars_after: Array = traffic.get_final_wave_cars() if traffic.has_method("get_final_wave_cars") else []
		var final_alive_after := int(_wave_call("wave_alive", ["final"])) if _wave_call("wave_alive", ["final"]) != null else -1
		var fstate = _wave_call("final_wave_state")
		var stage_after := int((fstate as Dictionary).get("stage", -1)) if fstate is Dictionary else -1
		var case5 := boarded_before and on_target and deck_dist <= 6.0 and cars_before.size() == 3 \
			and cars_after.is_empty() and final_alive_after == 0 and stage_after == 0
		ok = ok and case5
		print("[respawn-test] target boarded=%s cars %d->%d on_target=%s deck_dist=%.2fm alive=%d stage=%d fall=(%.1f, %.1f) %s" % [
			str(boarded_before), cars_before.size(), cars_after.size(), str(on_target), deck_dist,
			final_alive_after, stage_after, fall_t.x, fall_t.z, "OK" if case5 else "FAIL"])
		await _autotest_wait(10.6)
		var cars1: Array = traffic.get_final_wave_cars() if traffic.has_method("get_final_wave_cars") else []
		var fstate1 = _wave_call("final_wave_state")
		var stage1 := int((fstate1 as Dictionary).get("stage", -1)) if fstate1 is Dictionary else -1
		var stage0_enemies = _wave_call("get_final_stage_enemies", [0])
		var wheel1 := 0
		if stage0_enemies is Array:
			for e in stage0_enemies:
				if e != null and is_instance_valid(e) and bool(e.get("alive")) and String(e.get("kind")) == "archer":
					wheel1 += 1
		var case5b := stage1 == 1 and cars1.size() == 1 and wheel1 == 2
		ok = ok and case5b
		print("[respawn-test] target stage1 stage=%d cars=%d wheel_alive=%d %s" % [
			stage1, cars1.size(), wheel1, "OK" if case5b else "FAIL"])
	print("[respawn-test] %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


## 把玩家放到指定位置并立即跑一次 _check_respawn；返回复位后的位置（米）。
func _force_fall_respawn(pos_m: Vector3) -> Vector3:
	var rig = player.rig
	_respawn_cd = 0.0
	rig.global_position = pos_m * U
	rig.ground_height = 0.0
	rig.vertical_velocity = 0.0
	rig.jump_state = "AIR"
	_check_respawn()
	return rig.global_position / U


## 同上，但走主循环的真实路径 constrain_player(previous)：previous 是坠落前
## 的位置（可能在楼体侧面楼外），当前位置已掉到街面，必须被复位到检查点。
func _force_fall_respawn_via_constrain(prev_m: Vector3, pos_m: Vector3) -> Vector3:
	var rig = player.rig
	_respawn_cd = 0.0
	rig.global_position = pos_m * U
	rig.ground_height = 0.0
	rig.vertical_velocity = -10.0 * U
	rig.jump_state = "AIR"
	constrain_player(prev_m * U)
	return rig.global_position / U


# ================================================================== 碰撞自检
## --rooftop-collision-check：用 0.12 m 小步长把玩家推进 B 坪阵列/机柜，
## 走真实 constrain_player 路径，必须被挡在障碍外；再沿 S 通道主路走一遍，
## 必须能走到远端（不卡死）。只用于 capture / 验证，正常游玩不跑。
func _walk_probe(from_m: Vector3, to_m: Vector3) -> Vector3:
	if player == null or player.rig == null:
		return to_m
	var rig = player.rig
	var pos: Vector3 = from_m * U
	rig.global_position = pos
	rig.ground_height = pos.y
	rig.vertical_velocity = 0.0
	rig.jump_state = "GROUND"
	var goal: Vector3 = to_m * U
	var flat := Vector2(goal.x - pos.x, goal.z - pos.z)
	var dist := flat.length()
	if dist < 0.001:
		return pos / U
	var dir := Vector3(flat.x, 0.0, flat.y) / dist
	var steps := maxi(1, ceili(dist / (0.12 * U)))
	var step := dist / float(steps)
	for _i in steps:
		var prev := pos
		pos += dir * step
		rig.global_position = pos
		constrain_player(prev)
		pos = rig.global_position
	return pos / U


func _run_collision_check() -> void:
	if player == null or player.rig == null:
		return
	set_phase("parking", false)
	if checkpoints.has("parking"):
		_place_at(checkpoints["parking"]["xf"], true)
	var ok := true
	# 阵列 1：x -7.3..1.3, z 1849..1861；从东侧走廊向 -x 撞。
	var solar := _walk_probe(Vector3(4.6, 75.4, 1855.0), Vector3(-2.5, 75.4, 1855.0))
	# +x 面 1.30 m，胶囊半径 1.1 u = 0.602 m → 停在 ≈1.90 m。
	var solar_ok := solar.x >= 1.70 and solar.x <= 2.10
	print("[rooftop] collision solar_array stop_x=%.2fm (face 1.30, expect 1.90) %s" % [
		solar.x, "OK" if solar_ok else "FAIL"])
	ok = ok and solar_ok
	# 机柜：x 6.10..7.30, z 1862.58..1863.43；从西侧向 +x 撞。
	var cab := _walk_probe(Vector3(4.6, 75.4, 1863.0), Vector3(7.4, 75.4, 1863.0))
	var cab_ok := cab.x >= 5.30 and cab.x <= 5.70
	print("[rooftop] collision cabinet stop_x=%.2fm (face 6.10, expect 5.50) %s" % [
		cab.x, "OK" if cab_ok else "FAIL"])
	ok = ok and cab_ok
	# S 通道主路：落点 → 右 → 左 → 右 → 远端。任何一处被挡都会停在中间。
	var path_pts := [
		Vector3(4.6, 75.4, 1848.0), Vector3(4.6, 75.4, 1863.0),
		Vector3(-4.6, 75.4, 1866.0), Vector3(-4.6, 75.4, 1879.0),
		Vector3(4.6, 75.4, 1882.0), Vector3(4.6, 75.4, 1895.0),
		Vector3(0.0, 75.4, 1902.0), Vector3(0.0, 75.4, 1910.0),
	]
	var p := _walk_probe(Vector3(0.6, 75.4, 1844.0), path_pts[0])
	for i in range(1, path_pts.size()):
		p = _walk_probe(p, path_pts[i])
	var path_ok := p.distance_to(path_pts[path_pts.size() - 1]) < 0.6
	print("[rooftop] collision s_channel end=(%.2f, %.2f) goal=(%.2f, %.2f) %s" % [
		p.x, p.z, path_pts[path_pts.size() - 1].x, path_pts[path_pts.size() - 1].z,
		"OK" if path_ok else "FAIL"])
	ok = ok and path_ok
	print("[rooftop] COLLISION %s" % ("PASS" if ok else "FAIL"))
	if "--rooftop-capture" in _cmd_flags():
		# 留一个「被阵列顶住」的姿势给 B 坪近景截图。
		player.rig.global_position = solar * U
		player.rig.ground_height = 75.0 * U
		player.rig.vertical_velocity = 0.0
		player.rig.jump_state = "GROUND"
		player.rig.rotation.y = -PI * 0.5
	else:
		get_tree().quit(0 if ok else 1)


func _at(line: String) -> void:
	autotest_log.append(line)
	print(line)


func _group_alive(group: Array) -> int:
	var n := 0
	for e in group:
		if e != null and is_instance_valid(e) and bool(e.get("alive")):
			n += 1
	return n


func _autotest_snap(label: String) -> void:
	if _autotest_shots_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null:
		return
	var img := vp.get_texture().get_image()
	if img == null or img.is_empty():
		return
	_autotest_shot_n += 1
	var path := _autotest_shots_dir.path_join("%02d_%s.png" % [_autotest_shot_n, label])
	var err := img.save_png(path)
	_at("[autotest] shot %s (%s)" % [path, str(err)])


func _autotest_wave(p: String, spawn_method: String, wave_name: String) -> bool:
	if not _skip_to(p, false):
		_at("[autotest] phase %s FAIL (skip-to)" % p)
		return false
	if p == "parking":
		# 到达 B 坪后让距离分片把剩余哨兵补完，再统计完整一波。
		await _autotest_wait(2.0)
	var group: Array = []
	for _try in 12:
		var spawned = _wave_call(spawn_method)
		group = spawned if spawned is Array else []
		if not group.is_empty():
			break
		await _autotest_wait(0.4)
	await _autotest_wait(0.4)
	await _autotest_snap("%s_wave_a" % p)
	await _autotest_wait(5.0)
	await _autotest_snap("%s_wave_b" % p)
	# 只统计本次 spawn 返回的组；清场的瞬间可能已经自动切下一阶段并刷下一波。
	var before := _group_alive(group)
	_wave_call("kill_all")
	await _autotest_wait(0.7)
	var after := _group_alive(group)
	var ok := before > 0 and after == 0
	_at("[autotest] phase %s %s (wave=%s group %d -> %d)" % [
		p, "OK" if ok else "FAIL", wave_name, before, after])
	return ok


func _wait_loading_done(label: String, max_s := 60.0) -> void:
	var t0 := Time.get_ticks_msec()
	var session := get_node_or_null("/root/TurnSession")
	while session != null and session.get("_loading") != null:
		if float(Time.get_ticks_msec() - t0) / 1000.0 >= max_s:
			break
		await get_tree().create_timer(0.2).timeout
	print("[%s] loading wait %.1fs" % [label, (Time.get_ticks_msec() - t0) / 1000.0])


func _run_autotest() -> void:
	autotest_result = "running"
	autotest_log.clear()
	await _wait_loading_done("autotest")
	_at("[autotest] loading done")
	_autotest_shots_dir = _flag_value("rooftop-autotest-shots")
	if not _autotest_shots_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_autotest_shots_dir)
	_at("[autotest] begin (shots=%s)" % _autotest_shots_dir)
	var ok := true
	ok = await _autotest_wave("parking", "spawn_parking_wave", "parking") and ok

	if _skip_to("roof_c", false):
		_at("[autotest] phase roof_c OK")
		await _autotest_snap("roof_c")
	else:
		ok = false
		_at("[autotest] phase roof_c FAIL")

	ok = await _autotest_wave("river_wave", "spawn_river_wave", "river") and ok

	# upper_waves / target 的 traffic 门在 z>3000（上城）；autotest 不能等 60s
	# 让车流自己开过去，直接把主车流切到上城 loop 起点。
	var traffic_up = _traffic_node()
	if traffic_up != null and traffic_up.has_method("debug_set_convoy_s"):
		traffic_up.debug_set_convoy_s(0.0, "loop")
		_at("[autotest] convoy -> upper loop")
		await _autotest_wait(0.2)

	ok = await _autotest_wave("upper_waves", "spawn_upper_waves", "upper") and ok

	var traffic = _traffic_node()
	var tcar = traffic.get_target_car() if traffic != null and traffic.has_method("get_target_car") else null
	# traffic 的警车加入/目标车生成需要时间；最多重试 5 s。
	for _try in 12:
		if tcar != null and is_instance_valid(tcar):
			break
		if traffic != null and traffic.has_method("spawn_target_car"):
			traffic.spawn_target_car()
		await _autotest_wait(0.4)
		tcar = traffic.get_target_car() if traffic != null and traffic.has_method("get_target_car") else null
	if tcar == null or not is_instance_valid(tcar):
		var cars_n := 0
		if traffic != null and traffic.has_method("get_all_cars"):
			var all = traffic.get_all_cars()
			cars_n = all.size() if all is Array else 0
		_at("[autotest] target spawn FAILED (all_cars=%d)" % cars_n)
	if _skip_to("target_appears", false):
		tcar = traffic.get_target_car() if traffic != null and traffic.has_method("get_target_car") else tcar
		if tcar != null and is_instance_valid(tcar):
			var ppos: Vector3 = player.rig.global_position
			var txf: Transform3D = tcar.deck_transform()
			var local: Vector3 = txf.affine_inverse() * ppos / U
			_at("[autotest] target diag p=%s deck=%s local=%s contains=%s pcar=%s" % [
				str(ppos / U), str(txf.origin / U), str(local),
				str(tcar.contains_point(ppos, 0.7)),
				str(traffic.get_player_car().name if traffic != null and traffic.has_method("get_player_car") and traffic.get_player_car() != null else "null")])
		# 等 traffic 的 _update_player_state 把 player_car 指到目标车；最多 2 s。
		var on_target := false
		for _i in 8:
			await _autotest_wait(0.25)
			var pcar = traffic.get_player_car() if traffic != null and traffic.has_method("get_player_car") else null
			if tcar != null and pcar == tcar:
				on_target = true
				break
		if not on_target and tcar != null:
			_place_at(_car_stand_xf(tcar), true)
			if traffic != null and traffic.has_method("_update_player_state"):
				traffic.call("_update_player_state")
			await _autotest_wait(0.4)
			var pcar2 = traffic.get_player_car() if traffic != null and traffic.has_method("get_player_car") else null
			on_target = pcar2 == tcar
		_at("[autotest] target car=%s player_car_on_target=%s" % [
			str(tcar.name) if tcar != null and is_instance_valid(tcar) else "null", str(on_target)])
		await _autotest_snap("target_car")
		var spawned = _wave_call("spawn_final_wave")
		var fgroup: Array = spawned if spawned is Array else []
		await _autotest_wait(0.6)
		var fcars: Array = traffic.get_final_wave_cars() if traffic != null and traffic.has_method("get_final_wave_cars") else []
		var wheel_n := 0
		var duelist_n := 0
		var other_n := 0
		for e in fgroup:
			match String(e.get("kind")):
				"archer":
					wheel_n += 1
				"duelist":
					duelist_n += 1
				_:
					other_n += 1
		var fstate = _wave_call("final_wave_state")
		var fstage := int((fstate as Dictionary).get("stage", -1)) if fstate is Dictionary else -1
		var before := _group_alive(fgroup)
		_wave_call("kill_all")
		await _autotest_wait(0.7)
		var after := _group_alive(fgroup)
		# 最终波规格：3 车 / 5 敌人（2 wheel + 1 duelist + 2 wheel），无 arc/sentinel。
		var comp_ok := fcars.size() == 3 and wheel_n == 4 and duelist_n == 1 and other_n == 0 and fstage == 3
		var boarded_ok := _target_boarded_checkpoint
		var target_ok := tcar != null and is_instance_valid(tcar) and on_target and boarded_ok \
			and before == 5 and after == 0 and comp_ok
		_at("[autotest] phase target_appears %s (target=%s boarded=%s cars=%d wheel=%d duelist=%d other=%d stage=%d %d -> %d)" % [
			"OK" if target_ok else "FAIL", str(tcar != null and is_instance_valid(tcar)), str(boarded_ok),
			fcars.size(), wheel_n, duelist_n, other_n, fstage, before, after])
		ok = ok and target_ok
	else:
		ok = false
		_at("[autotest] phase target_appears FAIL")

	if _skip_to("ascent", false):
		_at("[autotest] phase ascent OK")
		await _autotest_wait(5.0)
		await _autotest_snap("ascent")
	else:
		ok = false
		_at("[autotest] phase ascent FAIL")

	if _skip_to("finish", false):
		_at("[autotest] phase finish OK")
		await _autotest_snap("finish")
	else:
		ok = false
		_at("[autotest] phase finish FAIL")

	autotest_result = "PASS" if ok else "FAIL"
	_at("[autotest] RESULT %s" % autotest_result)
	if _flag_value("autotest-quit") != "0":
		get_tree().call_deferred("quit")


# ================================================================== 模块
func _skeleton_only() -> bool:
	var flags := _cmd_flags()
	return "--rooftop-skeleton" in flags or "--rooftop-no-route" in flags


func _configure_route_async() -> void:
	_level_root = get_script().resource_path.get_base_dir().get_base_dir()
	if _arena_builder == null:
		return
	if _skeleton_only():
		_arena_builder.call("clear_route_override")
		return
	if _level_root.is_empty():
		return
	var builder_path := _level_root.path_join("route/route_builder.gd")
	if not ResourceLoader.exists(builder_path):
		push_error("[rooftop] route_builder.gd not found: %s" % builder_path)
		_arena_builder.call("clear_route_override")
		return
	var script: Script = await _load_res_async(builder_path, "Script") as Script
	if script == null:
		push_error("[rooftop] failed to load route_builder.gd: %s" % builder_path)
		_arena_builder.call("clear_route_override")
		return
	var bg_res := [null]
	var task_id := WorkerThreadPool.add_task(func() -> void:
		bg_res[0] = script.call("build")
	)
	var tree := get_tree()
	while not WorkerThreadPool.is_task_completed(task_id):
		if tree != null:
			await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	var result = bg_res[0]
	if result is Dictionary and result.get("node") is Node3D:
		_arena_builder.call("set_route_override", result)
		_route_override_used = true
		print("[rooftop] route override (async) from ", builder_path)
	else:
		push_error("[rooftop] route builder returned no usable arena: %s" % builder_path)
		_arena_builder.call("clear_route_override")


func _load_res_async(path: String, type_hint: String) -> Resource:
	if ResourceLoader.load_threaded_request(path, type_hint) != OK:
		return load(path)
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(path, progress)
	var tree := get_tree()
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if tree != null:
			await tree.process_frame
		status = ResourceLoader.load_threaded_get_status(path, progress)
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		return load(path)
	return ResourceLoader.load_threaded_get(path)


func _configure_route() -> void:
	_level_root = get_script().resource_path.get_base_dir().get_base_dir()
	if _arena_builder == null:
		return
	if _skeleton_only():
		_arena_builder.call("clear_route_override")
		return
	_inject_route_override()


## route agent 若交付了 route/route_builder.gd，就在 arena 构建前把结果塞进去。
## 路径由关卡脚本自己的运行时位置推导，不写死 runtime。
func _inject_route_override() -> void:
	if _arena_builder == null or _level_root.is_empty():
		push_error("[rooftop] _inject_route_override skipped: missing _arena_builder or _level_root")
		return
	var builder_path := _level_root.path_join("route/route_builder.gd")
	if not ResourceLoader.exists(builder_path):
		push_error("[rooftop] route_builder.gd not found: %s" % builder_path)
		_arena_builder.call("clear_route_override")
		return
	var script = load(builder_path)
	if script == null or not (script is Script):
		push_error("[rooftop] failed to load route_builder.gd: %s" % builder_path)
		_arena_builder.call("clear_route_override")
		return
	var result = script.call("build")
	if result is Dictionary and result.get("node") is Node3D:
		_arena_builder.call("set_route_override", result)
		_route_override_used = true
		print("[rooftop] route override from ", builder_path)
	else:
		push_error("[rooftop] route builder returned no usable arena: %s" % builder_path)
		_arena_builder.call("clear_route_override")


func _load_modules_async(loading: Node = null) -> void:
	if _level_root.is_empty():
		return
	var tree := get_tree()
	var fresh: Array = []
	var hidden := _hidden_modules()
	for key in MODULE_ORDER:
		if hidden.has(key):
			continue
		if modules.has(key) and is_instance_valid(modules[key]):
			continue
		var rel := String(MODULE_SCENES[key])
		var candidates := [
			_level_root.path_join(rel),
			("res://" + "levels/rooftop_parkour/" + rel),
		]
		if key == "fx":
			candidates.push_front(_level_root.get_base_dir().get_base_dir().path_join(rel))
		var loaded := false
		for path in candidates:
			if not ResourceLoader.exists(path):
				continue
			var packed: PackedScene = await _load_res_async(path, "PackedScene") as PackedScene
			if packed == null:
				continue
			var holder := [null]
			var tid := WorkerThreadPool.add_task(func() -> void:
				holder[0] = packed.instantiate()
			)
			while not WorkerThreadPool.is_task_completed(tid):
				if tree != null:
					await tree.process_frame
			WorkerThreadPool.wait_for_task_completion(tid)
			var node = holder[0]
			if node == null:
				continue
			if key == "traffic":
				node.set("autostart", false)
			elif key in ["city", "river"]:
				node.set_meta(&"async_managed", true)
			node.name = "Rooftop" + String(key).capitalize()
			add_child(node)
			modules[key] = node
			fresh.append(key)
			loaded = true
			if tree != null:
				await tree.process_frame
			break
		if not loaded:
			print("[rooftop] module missing: %s" % String(candidates[0]))

	_rebuild_ctx()
	for idx_f in fresh.size():
		var key = fresh[idx_f]
		if _setup_done.has(key):
			continue
		_setup_done[key] = true
		var node = modules.get(key)
		if node != null and is_instance_valid(node):
			if is_instance_valid(loading):
				loading.call("set_stage", "正在后台构建城市场景 (%s)" % String(key), 0.76 + 0.10 * (float(idx_f + 1) / float(maxi(1, fresh.size()))))
			if node.has_method("setup_async"):
				await node.call("setup_async", module_ctx, loading)
			elif node.has_method("setup"):
				node.setup(module_ctx)
				if tree != null:
					await tree.process_frame
	_connect_traffic()
	_install_finish_checkpoint()


func _load_modules() -> void:
	if _level_root.is_empty():
		return
	var fresh: Array = []
	var hidden := _hidden_modules()
	for key in MODULE_ORDER:
		if hidden.has(key):
			print("[rooftop] module hidden by --rooftop-hide: %s" % key)
			continue
		if modules.has(key) and is_instance_valid(modules[key]):
			continue
		var rel := String(MODULE_SCENES[key])
		var candidates := [
			_level_root.path_join(rel),
			("res://" + "levels/rooftop_parkour/" + rel),
		]
		if key == "fx":
			# res://runtime/vfx/rooftop_parkour/fx_root.tscn
			candidates.push_front(_level_root.get_base_dir().get_base_dir().path_join(rel))
		var loaded := false
		for path in candidates:
			if not ResourceLoader.exists(path):
				continue
			var _mt0 := Time.get_ticks_usec()
			var packed = load(path)
			if packed == null or not (packed is PackedScene):
				continue
			var node = packed.instantiate()
			if node == null:
				continue
			_lp("module_instantiate_%s" % key, _mt0)
			node.name = "Rooftop" + String(key).capitalize()
			add_child(node)
			modules[key] = node
			fresh.append(key)
			print("[rooftop] module loaded: %s -> %s" % [key, path])
			loaded = true
			break
		if not loaded:
			print("[rooftop] module missing: %s" % String(candidates[0]))

	_rebuild_ctx()
	for key in fresh:
		if _setup_done.has(key):
			continue
		_setup_done[key] = true
		var node = modules.get(key)
		if node != null and is_instance_valid(node) and node.has_method("setup"):
			var _lt0 := Time.get_ticks_usec()
			node.setup(module_ctx)
			_lp("module_setup_%s" % key, _lt0)
	_connect_traffic()
	_install_finish_checkpoint()


func _connect_traffic() -> void:
	var traffic = modules.get("traffic")
	if traffic == null or not is_instance_valid(traffic):
		return
	if traffic.has_signal("target_arrived"):
		var cb := Callable(self, "_on_target_arrived")
		if not traffic.is_connected("target_arrived", cb):
			traffic.connect("target_arrived", cb)
			print("[rooftop] connected traffic.target_arrived")
	if traffic.has_signal("target_spawned"):
		var cb_sp := Callable(self, "_on_target_spawned")
		if not traffic.is_connected("target_spawned", cb_sp):
			traffic.connect("target_spawned", cb_sp)
			print("[rooftop] connected traffic.target_spawned")


func _on_target_spawned(_car = null) -> void:
	var hud = _hud()
	if hud != null and hud.has_method("show_banner"):
		hud.show_banner("Aethel 出行", "您的网约车已经赶到,车体闪烁蓝灯,请即时上车,Aethel伴您出行", 6.0)


func _on_target_arrived(car: Node3D = null) -> void:
	_arrive_finish(car)


func _install_finish_checkpoint() -> void:
	var central = modules.get("central")
	if central == null or not is_instance_valid(central) or not central.has_method("get_arrival_transform"):
		return
	checkpoints["finish"] = {"xf": central.get_arrival_transform()}


func _arrive_finish(car: Node3D = null) -> void:
	if phase == "finish":
		return
	_skip_ride_car = null
	set_phase("finish", false)
	if _autotest_running or not is_instance_valid(car):
		if checkpoints.has("finish"):
			_place_at(checkpoints["finish"]["xf"], true)
		if not _autotest_running:
			state = "clear"
			state_t = 0.0
		return
	# Leave the player on the vehicle. Crossing the marked pavement on foot completes the level.
	state = "dock_exit"
	state_t = 0.0
	var hud = _hud()
	if hud != null:
		hud.show_banner("Aethel 出行", "目的地已到达,扣费25信用点,期待与您下次相见", 5.0)


func _at_dock_exit() -> bool:
	if not player.alive or player.riding_car != null:
		return false
	if player.rig.jump_state != "GROUND" and player.rig.jump_state != "LANDING":
		return false
	var central = modules.get("central")
	var deck := Vector3(0.0, 660.0, 5450.0) * U
	if central != null and is_instance_valid(central) and central.has_method("get_platform_center"):
		deck = central.get_platform_center()
	elif checkpoints.has("finish"):
		deck = (checkpoints["finish"]["xf"] as Transform3D).origin
	var p: Vector3 = player.rig.global_position
	return absf(p.y - deck.y) < 1.5 * U and absf(p.x - deck.x) <= 58.0 * U and absf(p.z - deck.z) <= 58.0 * U


func _rebuild_ctx() -> void:
	module_ctx = {
		"level": self,
		"player": player,
		"cam": cam,
		"arena": arena,
		"phase": phase,
		"city": modules.get("city"),
		"route": modules.get("route"),
		"river": modules.get("river"),
		"central": modules.get("central"),
		"traffic": modules.get("traffic"),
		"fx": modules.get("fx"),
	}


func _notify_phase(p: String) -> void:
	module_ctx["phase"] = p
	if waves != null and is_instance_valid(waves) and waves.has_method("on_phase"):
		waves.on_phase(p)
	var an = arena.get("node") if arena is Dictionary else null
	if an is Node3D and is_instance_valid(an):
		(an as Node3D).visible = p in ["roof_a", "parking", "roof_c", "river_wave"]
	for key in MODULE_ORDER:
		var node = modules.get(key)
		if node != null and is_instance_valid(node) and node.has_method("on_phase"):
			node.on_phase(p)


func _notify_checkpoint(p: String) -> void:
	for key in MODULE_ORDER:
		var node = modules.get(key)
		if node != null and is_instance_valid(node) and node.has_method("on_checkpoint"):
			node.on_checkpoint(p)


# ================================================================== 阶段
func set_phase(p: String, announce := true) -> void:
	if not PHASES.has(p) or p == phase:
		return
	if state == "dead" or (player != null and not player.alive):
		return
	phase = p
	_apply_guard_for_phase(p)
	if p == "parking":
		_activate_parking_wave()
	var updated_checkpoint := false
	if RIVER_PHASES.has(p):
		var tnode = _traffic_node()
		if tnode != null and tnode.has_method("record_checkpoint_moment"):
			tnode.record_checkpoint_moment(p, false)
		checkpoint_phase = p
		_notify_checkpoint(p)
		updated_checkpoint = true
	# parking 不作为检查点（_checkpoint_ready("parking") == false）。
	elif checkpoints.has(p) and _checkpoint_ready(p):
		checkpoint_phase = p
		_notify_checkpoint(p)
		updated_checkpoint = true
	_notify_phase(p)
	if announce and updated_checkpoint:
		_phase_announced = true
		var hud = _hud()
		if hud != null:
			hud.show_checkpoint("检查点 · %s" % String(PHASE_LABELS.get(p, p)),
				"抵达新区域，重生点已同步", 1.8)
	print("[rooftop] phase -> %s (checkpoint=%s)" % [phase, checkpoint_phase])


func current_phase() -> String:
	return phase


## waves 模块检测到玩家第一次踩上 _target_car 时调用：保存「目标车登车」检查点，
## 只在这里做一次 HUD 提示。之后任何一次死亡重生都会直接回到目标车甲板。
func on_target_car_boarded() -> void:
	if state == "dead" or (player != null and not player.alive):
		return
	if _target_boarded_checkpoint:
		checkpoint_phase = "target_appears"
		return
	_target_boarded_checkpoint = true
	checkpoint_phase = "target_appears"
	var hud = _hud()
	if hud != null:
		hud.show_checkpoint("检查点 · 目标车", "已登上目标车 · 重生点已同步", 2.0)
	print("[rooftop] target-car boarded checkpoint saved")


func is_target_boarded_checkpoint() -> bool:
	return _target_boarded_checkpoint


## 重生点只保留三处：A 开局台、C 楼顶（进入 roof_c 后）、当前乘坐车。
## B 坪不作为检查点：parking 阶段死亡/坠落一律回 A。
func _checkpoint_ready(p: String) -> bool:
	return p != "parking"


func _car_deck_half_m_for_stand(car: Node3D) -> Vector2:
	var traffic = _traffic_node()
	if traffic != null and traffic.has_method("get_target_car") and traffic.get_target_car() == car and traffic.has_method("is_target_arrived") and bool(traffic.is_target_arrived()):
		var dhm = car.get("deck_half_m")
		if dhm is Vector2 and (dhm as Vector2).x > 0.05:
			return dhm as Vector2
	var hhm = car.get("hull_half_m")
	if hhm is Vector2 and (hhm as Vector2).x > 0.1 and (hhm as Vector2).y > 0.1:
		return hhm as Vector2
	var hm = car.get("deck_half_m")
	if hm is Vector2 and (hm as Vector2).x > 0.05 and (hm as Vector2).y > 0.05:
		return hm as Vector2
	var hu = car.get("deck_half")
	if hu is Vector2 and (hu as Vector2).x > 0.05 and (hu as Vector2).y > 0.05:
		return (hu as Vector2) / U
	return Vector2(2.2, 4.0)


func _is_feet_stably_on_car_deck(car: Node3D) -> bool:
	if car == null or not is_instance_valid(car) or player == null or player.rig == null or not player.alive:
		return false
	if String(player.rig.jump_state) != "GROUND":
		return false
	if absf(float(player.rig.vertical_velocity)) > 0.20 * U:
		return false
	var cxf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var local_m: Vector3 = (cxf.affine_inverse() * player.rig.global_position) / U
	var half_m := _car_deck_half_m_for_stand(car)
	if absf(local_m.x) > half_m.x + 0.18 or absf(local_m.z) > half_m.y + 0.18:
		return false
	return local_m.y >= -0.30 and local_m.y <= 0.18


func _update_car_stand_stability(dt: float) -> void:
	if player == null or player.rig == null or not player.alive or state in ["dead", "clear", "finished"]:
		_car_stand_ref = null
		_car_stand_stable_t = 0.0
		return
	var rcar: Node3D = player.riding_car if ("riding_car" in player and player.riding_car is Node3D) else null
	if rcar != null and is_instance_valid(rcar) and _is_feet_stably_on_car_deck(rcar):
		if _car_stand_ref == rcar:
			_car_stand_stable_t += maxf(dt, 0.0)
		else:
			_car_stand_ref = rcar
			_car_stand_stable_t = maxf(dt, 0.0)
	else:
		_car_stand_ref = null
		_car_stand_stable_t = 0.0


func is_player_stably_on_car(expected_car: Node3D = null) -> bool:
	if player == null or player.rig == null or not player.alive or state in ["dead", "clear", "finished"]:
		return false
	if _car_stand_ref == null or not is_instance_valid(_car_stand_ref):
		return false
	if expected_car != null and _car_stand_ref != expected_car:
		return false
	if _car_stand_stable_t < CAR_STAND_UNLOCK_S:
		return false
	return _is_feet_stably_on_car_deck(_car_stand_ref)


func on_player_died() -> void:
	_car_stand_ref = null
	_car_stand_stable_t = 0.0
	super.on_player_died()


func _update_phase_from_player() -> void:
	if player == null or player.rig == null or not player.alive or state in ["dead", "clear", "finished"]:
		return
	var p: Vector3 = player.rig.position / U
	var grounded: bool = String(player.rig.jump_state) in ["GROUND", "LANDING"]
	match phase:
		"roof_a":
			if grounded and absf(p.x) <= 8.0 and p.z >= 1836.5 and p.z <= 1916.5 and p.y >= 73.0 and p.y <= 77.2:
				set_phase("parking")
		"parking":
			if grounded and absf(p.x) <= 21.0 and p.z >= 1948.5 and p.z <= 1988.5 and p.y >= 75.5:
				set_phase("roof_c")
		"roof_c":
			# 必须真正落到车顶支撑面上并平稳站立（GROUND 持续稳定保持）才解锁车流重生点；
			# 空中近距离掠过或按 R 自杀绝不会解锁车流阶段。
			if p.z >= 1988.4 and is_player_stably_on_car():
				set_phase("river_wave")


## 玩家脚下最近的 ride platform 顶面（world units）；不在任何车甲板上方返回 -INF。
func _point_over_platform(pos: Vector3, pl: Dictionary, above_u: float) -> bool:
	var c: Vector3 = pl.get("c", Vector3.ZERO)
	var top := float(pl.get("h", c.y))
	if pos.y < top - 1.2 or pos.y > top + above_u:
		return false
	if pl.has("inv_xf"):
		var inv_xf: Transform3D = pl["inv_xf"]
		var lp: Vector3 = inv_xf * Vector3(pos.x, c.y, pos.z)
		var lhx := float(pl.get("local_hx", pl.get("hx", 0.0))) + 0.95
		var lhz := float(pl.get("local_hz", pl.get("hz", 0.0))) + 0.95
		return absf(lp.x) <= lhx and absf(lp.z) <= lhz
	var hx := float(pl.get("hx", 0.0))
	var hz := float(pl.get("hz", 0.0))
	return absf(pos.x - c.x) <= hx + 0.95 and absf(pos.z - c.z) <= hz + 0.95


func _ride_platform_top(pos: Vector3) -> float:
	var traffic = modules.get("traffic")
	if traffic == null or not is_instance_valid(traffic) or not traffic.has_method("get_ride_platforms"):
		return -INF
	var plats = traffic.get_ride_platforms()
	if not (plats is Array):
		return -INF
	var best := -INF
	for pl in plats:
		if not (pl is Dictionary):
			continue
		if _point_over_platform(pos, pl, 2.0):
			var c: Vector3 = pl.get("c", Vector3.ZERO)
			best = maxf(best, float(pl.get("h", c.y)))
	return best


func _over_ride_platform(pos: Vector3) -> bool:
	var traffic = modules.get("traffic")
	if traffic == null or not is_instance_valid(traffic) or not traffic.has_method("get_ride_platforms"):
		return false
	var plats = traffic.get_ride_platforms()
	if not (plats is Array):
		return false
	for pl in plats:
		if not (pl is Dictionary):
			continue
		if _point_over_platform(pos, pl, 4.0):
			return true
	return false


# ================================================================== 检查点 / 复位
func set_checkpoint(p: String, pos_or_xf, yaw := PI) -> void:
	var cp := _normalize_checkpoint(pos_or_xf if pos_or_xf is Transform3D else
		{"pos": pos_or_xf, "yaw": yaw}, p)
	if cp.is_empty():
		return
	cp.erase("placeholder")
	checkpoints[p] = cp
	print("[rooftop] checkpoint '%s' set" % p)


func respawn_at_checkpoint() -> void:
	_respawn("手动回检查点")


## 返回是否真的执行了传送；冷却中 / 无玩家时返回 false。
func _respawn(reason: String) -> bool:
	if _respawn_cd > 0.0 or player == null or player.rig == null:
		return false
	if _ctest_active:
		_ctest_respawned = true
		_ctest_respawn_y = player.rig.position.y / U
	_respawn_cd = 1.0
	# 坠落重生与战斗死亡重生保持一致：回退 phase、清投射物、回满血、重置当前波与警车
	phase = checkpoint_phase
	_apply_guard_for_phase(phase)
	_skip_ride_car = null
	if projectiles != null and projectiles.has_method("clear"):
		projectiles.clear()
	var df := LevelDeath.find(self)
	if df != null and df.has_method("reset"):
		df.reset()
	for e in enemies:
		if is_instance_valid(e) and e.has_method("respawn"):
			e.respawn()
	if not _mount_respawn_car_if_river(false):
		_place_at(_checkpoint_xf(), false)
	if waves != null and is_instance_valid(waves) and waves.has_method("after_respawn"):
		waves.after_respawn()
	_notify_phase(phase)
	_sync_enemy_counts()
	player.invuln = maxf(player.invuln, 1.0)
	print("[rooftop] respawn (%s) -> phase=%s checkpoint=%s" % [reason, phase, checkpoint_phase])
	var hud = _hud()
	if hud != null:
		hud.show_checkpoint("检查点 · %s" % String(PHASE_LABELS.get(checkpoint_phase, checkpoint_phase)),
			"坠落重生 · 已恢复到该检查点", 2.0)
	return true


func step_cinematic(real_dt: float) -> bool:
	if waves != null and is_instance_valid(waves) and waves.has_method("carry"):
		waves.carry(real_dt)
	return false


func constrain_player(previous: Vector3) -> void:
	_pin_skip_ride()
	# 复位是瞬移：previous 在坠落前的楼外，target 已在检查点楼内。继续跑
	# MoveSolver 会把 pre-fall → post-respawn 的跨墙线段判成穿墙，把玩家顶回楼外。
	if _check_respawn():
		return
	# 目标车甲板阶段：位置由 _pin_skip_ride / waves.carry 接管，不跑建筑 solids。
	if _skip_ride_car != null:
		return
	if player == null or player.rig == null or arena.is_empty():
		return
	if phase == "finish":
		var finish: Transform3D = checkpoints.get("finish", {}).get("xf", Transform3D.IDENTITY)
		var feet: Vector3 = player.rig.global_position
		if player.riding_car == null and player.rig.jump_state == "GROUND" and feet.y > finish.origin.y + 0.2 * U:
			player.rig.jump_state = "AIR"
			player.rig.jump_t = 0.0
			player.rig.vertical_velocity = 0.0
		return
	if not ROOF_PHASES.has(phase):
		return
	var solids: Array = arena.get("solids", [])
	if solids.is_empty():
		return
	var rig = player.rig
	var target: Vector3 = rig.global_position
	# route 的 solids：楼体 + 停车坪 S 通道的太阳能阵列/机柜/风管/门斗/立柱。
	# 只解算位置（坠落 / 检查点逻辑仍是 _check_respawn）。
	var resolved: Vector3 = MoveSolver.solve(previous, target, {
		"solids": solids,
		"radius": BODY_RADIUS,
		"height": BODY_HEIGHT,
		"step_up": BODY_STEP_UP,
	})
	if resolved.is_equal_approx(target):
		return
	var delta: Vector3 = resolved - target
	rig.global_position = resolved
	if player.riding_car == null and resolved.y > target.y + 0.001 and String(rig.jump_state) == "AIR" and rig.vertical_velocity <= 0.0:
		rig.ground_height = resolved.y
		rig.vertical_velocity = 0.0
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
	if rig.get("weapon_xf") is Transform3D:
		rig.weapon_xf.origin += delta
	if player.get("_swing_cur_xf") is Transform3D:
		player._swing_cur_xf.origin += delta


func _pin_skip_ride() -> void:
	if _skip_ride_car == null:
		return
	if not is_instance_valid(_skip_ride_car) or not (phase == "target_appears" or phase == "ascent"):
		_skip_ride_car = null
		return
	if player == null or player.rig == null:
		return
	var xf := _car_stand_xf(_skip_ride_car)
	player.rig.position = xf.origin
	player.rig.ground_height = xf.origin.y


func step(dt: float, ctx: Dictionary) -> void:
	_enemy_tick += 1
	state_t += dt
	var vp_step := get_viewport()
	var cam_step := vp_step.get_camera_3d() if vp_step != null else null
	var fplanes := TurnNativeBridge.get_frustum_planes(cam_step) if cam_step != null else PackedFloat32Array()
	var has_fplanes := fplanes.size() == 24 and not _autotest_running
	if has_fplanes:
		_cull_world_meshes(cam_step, fplanes)
		_cull_fp_lower_body(cam_step)
	var ppos: Vector3 = player.rig.global_position if (player != null and player.rig != null) else Vector3.ZERO
	var cull_proc_d2 := (32.0 * U) * (32.0 * U)
	var enemy_rad_w := 1.65 * U
	for idx in enemies.size():
		var e = enemies[idx]
		if not is_instance_valid(e):
			continue
		if phase == "parking" and not _autotest_running and bool(e.get("alive")) and ppos != Vector3.ZERO and e is Node3D:
			var n3: Node3D = e as Node3D
			var r_in = e.get("rig")
			var epos: Vector3 = (r_in as Node3D).global_position if (r_in is Node3D and is_instance_valid(r_in)) else n3.global_position
			var d2: float = epos.distance_squared_to(ppos)
			var in_view := true
			if has_fplanes:
				in_view = TurnNativeBridge.sphere_in_frustum(epos + Vector3(0.0, 1.05 * U, 0.0), enemy_rad_w, fplanes)
			if in_view and d2 > (8.5 * U) * (8.5 * U) and _sw_wall_segs_f32.size() >= 4:
				var tn_los := TurnNativeBridge.inst()
				if tn_los != null and cam_step != null:
					var cp := cam_step.global_position
					if absf(cp.y - epos.y) < 4.5 * U:
						var b_c: bool = tn_los.los_blocked_2d(cp.x, cp.z, epos.x, epos.z, _sw_wall_segs_f32)
						if b_c:
							var b_l: bool = tn_los.los_blocked_2d(cp.x, cp.z, epos.x - 0.85 * U, epos.z, _sw_wall_segs_f32)
							var b_r: bool = tn_los.los_blocked_2d(cp.x, cp.z, epos.x + 0.85 * U, epos.z, _sw_wall_segs_f32)
							if b_l and b_r:
								in_view = false
			_set_enemy_render_visible(n3, r_in, in_view)
			if d2 > cull_proc_d2:
				if n3.process_mode != Node.PROCESS_MODE_DISABLED:
					n3.process_mode = Node.PROCESS_MODE_DISABLED
				continue
			if n3.process_mode != Node.PROCESS_MODE_INHERIT:
				n3.process_mode = Node.PROCESS_MODE_INHERIT
		elif e is Node:
			var nd: Node = e as Node
			if nd.process_mode != Node.PROCESS_MODE_INHERIT:
				nd.process_mode = Node.PROCESS_MODE_INHERIT
			if nd is Node3D:
				var n3b := nd as Node3D
				var r_inb = e.get("rig")
				var epos_b: Vector3 = (r_inb as Node3D).global_position if (r_inb is Node3D and is_instance_valid(r_inb)) else n3b.global_position
				var in_view_b := true
				if has_fplanes and ppos != Vector3.ZERO:
					in_view_b = TurnNativeBridge.sphere_in_frustum(epos_b + Vector3(0.0, 1.05 * U, 0.0), enemy_rad_w, fplanes)
				_set_enemy_render_visible(n3b, r_inb, in_view_b)
		e.step(dt, ctx)
		_clamp_enemy(e)
	ActorSep.resolve_live_enemies_xz(enemies, Callable(self, "_clamp_enemy"))
	if not _monster_audit.is_empty():
		_step_test_deck_car(dt)
		MonsterAudit.record_step(_monster_audit, enemies, Callable(self, "_audit_rooftop_bounds"))
	if shadow != null and is_instance_valid(shadow):
		shadow.refresh()
		var v_inten: float = clampf(P.getf("boss.shadow_intensity"), 0.0, 1.0)
		if absf(v_inten - shadow.intensity) > 1e-4:
			shadow.set_intensity(v_inten)
		var v_soft: float = P.getf("boss.shadow_softness")
		if absf(v_soft - shadow.softness) > 1e-4:
			shadow.set_softness(v_soft)
		var v_size: float = P.getf("boss.shadow_size")
		if absf(v_size - shadow.caster_scale) > 1e-4:
			shadow.set_caster_scale(v_size)
	match state:
		"intro":
			if state_t > minf(1.4, P.getf("rules.banner_time") * 0.6):
				state = "fight"
				state_t = 0.0
		"fight":
			pass
		"dock_exit":
			if _at_dock_exit():
				var traffic_dep = modules.get("traffic")
				if traffic_dep != null and is_instance_valid(traffic_dep) and traffic_dep.has_method("begin_target_departure"):
					traffic_dep.begin_target_departure()
				state = "dock_departing"
				state_t = 0.0
		"dock_departing":
			if state_t >= DOCK_DEPART_DURATION:
				state = "finished"
				state_t = 0.0
		"clear":
			if state_t > P.getf("rules.banner_time"):
				state = "finished"
				state_t = 0.0
		"dead":
			pass
		"finished":
			pass
	if _respawn_cd > 0.0:
		_respawn_cd = maxf(0.0, _respawn_cd - dt)
	_update_car_stand_stability(dt)
	_update_phase_from_player()
	_check_respawn()
	# waves 直接 append 到 enemies，HUD 的 total_enemies 需要每帧跟上当前波。
	_sync_enemy_counts()
	if phase != "finish":
		var traffic = modules.get("traffic")
		if traffic != null and is_instance_valid(traffic) and traffic.has_method("is_target_arrived") and bool(traffic.is_target_arrived()):
			_arrive_finish(traffic.get_target_car())


## 把“坠落原因”翻译成 HUD 死因（combat_hud 会拼成
## “在又一条时间线上, Sivi 死于……”）。
func _fall_cause(reason: String) -> String:
	match reason:
		"坠入河面":
			return "死于坠河"
		"坠入主车流":
			return "死于坠入主车流"
		_:
			return "死于高空坠落"


## 非战斗死亡统一入口：走与战斗死亡完全相同的路径。
## player.hurt() 负责 last_cause / player_death 音效 / 死亡特效 / alive=false；
## 主循环随后调用 level.on_player_died() + hud.flash_death()，进入 state="dead"，
## 重试时走 start_level() 回 checkpoint_phase。无敌模式与自动测试保留即时复位，
## 避免永远掉出世界或验收卡死。
func _fall_death(reason: String) -> bool:
	if player == null or player.rig == null or not player.alive:
		return false
	if P.getb("rules.god_mode") or _respawn_test_active or _ctest_active:
		return _respawn(reason)
	var cause := _fall_cause(reason)
	# 致命坠落无视无敌帧：否则刚复活 / 下车后 1 s 内再掉下去会漏判。
	player.invuln = 0.0
	player.hp = 0.0
	player.hurt(9999.0, Vector3.DOWN, cause)
	if player.alive:
		# 兜底：hurt 被其他规则拦下时也进入同一死亡态，保证红屏一定出现。
		player.last_cause = cause
		player.alive = false
		player.rig.move_command = Vector3.ZERO
	print("[rooftop] fall death (%s): %s" % [reason, cause])
	return true


## 返回是否触发了死亡/复位（用于跳过同帧的 MoveSolver，避免跨瞬移解算）。
func _check_respawn() -> bool:
	if player == null or player.rig == null or not player.alive:
		return false
	if state == "dead" or _respawn_cd > 0.0:
		return false
	var p: Vector3 = player.rig.position
	var traffic = _traffic_node()
	if traffic != null and traffic.has_method("is_target_separated") \
			and traffic.has_method("is_target_car") and traffic.has_method("is_main_stream_car"):
		var riding = player.get("riding_car") if "riding_car" in player else null
		if bool(traffic.is_target_separated()) and not bool(traffic.is_target_car(riding)):
			if riding != null and bool(traffic.is_main_stream_car(riding)):
				return _fall_death("坠入主车流")
			if p.y <= 68.0 * U and (String(player.rig.jump_state) in ["GROUND", "LANDING"] or _over_ride_platform(p)):
				return _fall_death("坠入主车流")
	# 坠落阈值放在真正的地板上：A 顶 80 m / C 顶 77 m 跳车的路上无论怎么
	# 掉下去都先让玩家掉完，不再半空判死。河段水面 y=-8 m，掉进水里才复位。
	if p.y < -2.0 * U:
		return _fall_death("坠入河面")
	if p.y < 0.8 * U:
		return _fall_death("坠落到街面")
	# 只在贴近地面时才用横向护栏兜底（免得跳出去一点点就空中复位）。
	if bool(_guard.get("enabled", false)) and p.y < 30.0 * U:
		var half := float(_guard["half"])
		if absf(p.x - float(_guard["cx"])) > half \
				or p.z < float(_guard["z_min"]) or p.z > float(_guard["z_max"]):
			return _fall_death("离开主路线")
	return false


## 车流阶段由 traffic agent 调：参数均为 world units。
func set_route_guard(half_width: float, z_min: float, z_max: float, cx := 0.0) -> void:
	_guard = {"enabled": true, "cx": cx, "half": half_width, "z_min": z_min, "z_max": z_max}


func clear_route_guard() -> void:
	_guard["enabled"] = false


# ================================================================== 刷怪接口（待 gameplay agent）
func can_advance() -> bool:
	## 骨架阶段只有走到终点阶段才允许按 N 跳过；敌人/车流接入后按 phase 判断。
	return phase == "finish" and state not in ["dock_exit", "dock_departing"]


func _spawn_enemies() -> void:
	## 不在这里刷：由 waves 模块按阶段调用 spawn_*_wave()。
	pass


func _clamp_enemy(enemy) -> void:
	if waves != null and is_instance_valid(waves) and waves.has_method("clamp_enemy"):
		waves.clamp_enemy(enemy)
		return
	super._clamp_enemy(enemy)


func on_enemy_died(enemy) -> void:
	# 多波关卡不沿用基类的“场上清空 = 本关 clear”；清场判定交给 waves。
	if waves != null and is_instance_valid(waves) and waves.has_method("on_enemy_died"):
		waves.on_enemy_died(enemy)
	var next_p = _wave_call("next_phase")
	if next_p is String and PHASES.has(next_p):
		set_phase(next_p)


func current_wave_alive_count() -> int:
	if waves != null and is_instance_valid(waves) and waves.has_method("wave_alive"):
		return int(waves.wave_alive())
	return alive_count()


func get_prespawned_enemies() -> Array:
	if waves != null and is_instance_valid(waves) and waves.has_method("get_all_prespawned_enemies"):
		return waves.get_all_prespawned_enemies()
	return []


func has_pending_wave_reinforcements() -> bool:
	if waves == null or not is_instance_valid(waves):
		return false
	return (waves._current == "parking" and waves.has_pending_parking_units()) \
		or (waves._current == "upper" and not waves._upper_pending_plans.is_empty()) \
		or (waves._current == "final" and waves._final_stage < waves.FINAL_STAGE_PLANS.size())


## 给 waves/敌人 AI 的可选转发钩子。
func phase_visible(enemy) -> bool:
	var r = _wave_call("phase_visible", [enemy])
	return bool(r) if r != null else true


func choose_phase_point(enemy) -> int:
	# shard_encounter 期望 arena["anchors"] 的下标（int），不是坐标。
	var r = _wave_call("choose_phase_point", [enemy])
	return int(r) if r != null else -1


## 停车坪：落点左/右/前 3 sentinel + 3 弯 ×（shard phantom + sentinel）。
func spawn_parking_wave() -> void:
	_record_spawn(_wave_call("spawn_parking_wave"))


## 主车流：1 警车 → 1 刀客 + 2 wheel。
func spawn_river_wave() -> void:
	_record_spawn(_wave_call("spawn_river_wave"))


## 上城：2 组「1 刀客 + 1 wheel + 2 sentinel」。
func spawn_upper_waves() -> void:
	_record_spawn(_wave_call("spawn_upper_waves"))


## 目标车上的最终 3 车波。
func spawn_final_wave() -> void:
	_record_spawn(_wave_call("spawn_final_wave"))


## 目标车出现（蓝色警灯）。
func on_target_car_ready() -> void:
	_wave_call("on_target_car_ready")


func _hud():
	var parent := get_parent()
	return parent.get("hud") if parent != null else null


var _cull_nodes: Array[MeshInstance3D] = []
var _cull_aabbs_f32 := PackedFloat32Array()
var _cull_rescan_tick := -1000
var _fp_lower_cached_rig: Object = null
var _fp_lower_meshes: Array[Node3D] = []
var _fp_lower_hidden := false


func _rebuild_world_cull_list() -> void:
	_cull_nodes.clear()
	var an = arena.get("node") if arena is Dictionary else null
	if an is Node3D and is_instance_valid(an) and (an as Node3D).visible:
		_collect_static_cull_meshes(an)
	for mod_key in ["city", "route", "river", "central"]:
		var mod_node = modules.get(mod_key)
		if mod_node != null and is_instance_valid(mod_node):
			_collect_static_cull_meshes(mod_node)
	var n := _cull_nodes.size()
	_cull_aabbs_f32.resize(n * 6)
	var pad := 2.5 * U
	for i in n:
		var mi: MeshInstance3D = _cull_nodes[i]
		var wb: AABB = mi.global_transform * mi.get_aabb()
		var o := i * 6
		_cull_aabbs_f32[o + 0] = wb.position.x - pad
		_cull_aabbs_f32[o + 1] = wb.position.y - pad
		_cull_aabbs_f32[o + 2] = wb.position.z - pad
		_cull_aabbs_f32[o + 3] = wb.position.x + wb.size.x + pad
		_cull_aabbs_f32[o + 4] = wb.position.y + wb.size.y + pad
		_cull_aabbs_f32[o + 5] = wb.position.z + wb.size.z + pad


func _collect_static_cull_meshes(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var nm := String(node.name)
	if nm == "CloudVolumetricSea" or nm == "CloudOverlayQuad" or nm == "UpperBackdrop" or nm == "LowerBackdrop" or nm == "CityChunks" or nm == "FarSkyline" or "Boat" in nm or "Traffic" in nm:
		return
	if node is Node3D and not (node as Node3D).visible and not node.has_meta(&"frustum_culled"):
		return
	if node is MeshInstance3D and not (node is MultiMeshInstance3D):
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.get_aabb().size.length_squared() > 1.0:
			_cull_nodes.append(mi)
	for ch in node.get_children():
		_collect_static_cull_meshes(ch)


func _cull_world_meshes(_cam: Camera3D, planes: PackedFloat32Array) -> void:
	var tn := TurnNativeBridge.inst()
	if tn == null:
		return
	if _enemy_tick - _cull_rescan_tick >= 45 or _cull_nodes.is_empty():
		_cull_rescan_tick = _enemy_tick
		_rebuild_world_cull_list()
	if _cull_nodes.is_empty():
		return
	var vis: PackedByteArray = tn.cull_aabbs(_cull_aabbs_f32, planes)
	var cnt := mini(_cull_nodes.size(), vis.size())
	for i in cnt:
		var mi := _cull_nodes[i]
		if not is_instance_valid(mi):
			continue
		var want := vis[i] != 0
		if mi.visible != want:
			mi.visible = want
			if not want:
				mi.set_meta(&"frustum_culled", true)
			elif mi.has_meta(&"frustum_culled"):
				mi.remove_meta(&"frustum_culled")


func force_show_lower_body() -> void:
	_fp_lower_hidden = false
	for nd in _fp_lower_meshes:
		if is_instance_valid(nd):
			nd.visible = true
			if nd.has_meta(&"turn_fp_hidden"):
				nd.remove_meta(&"turn_fp_hidden")


func _cull_fp_lower_body(cam: Camera3D) -> void:
	if player == null or player.rig == null or not is_instance_valid(player.rig):
		return
	var rig_obj: Object = player.rig
	var inner = rig_obj.get("_mech") if "_mech" in rig_obj else rig_obj
	if inner == null or not is_instance_valid(inner):
		return
	if _fp_lower_cached_rig != inner:
		_fp_lower_cached_rig = inner
		if rig_obj is Node:
			_batch_vesper_exact_leaves(rig_obj as Node)
		_fp_lower_meshes.clear()
		_fp_lower_hidden = false
		var legs_v = inner.get("legs")
		if legs_v is Array:
			for leg in legs_v:
				if leg is Dictionary and leg.has("hip") and is_instance_valid(leg["hip"]):
					_fp_lower_meshes.append(leg["hip"])
		var body_n = inner.get("body")
		var torso_n = inner.get("torso")
		if body_n is Node3D:
			for ch in (body_n as Node3D).get_children():
				if ch is Node3D and ch != torso_n and not _fp_lower_meshes.has(ch):
					_fp_lower_meshes.append(ch)
	var host := get_parent()
	var in_cg := (host != null and host.has_method("is_cg_active") and bool(host.call("is_cg_active"))) \
		or (self.cam != null and not bool(self.cam.first_person))
	var is_fp := (P.gets("cam.mode") == "first") and not in_cg
	var cam_fwd_y := -cam.global_transform.basis.z.y
	var want_hide := is_fp and (cam_fwd_y > -0.48)
	if want_hide != _fp_lower_hidden:
		_fp_lower_hidden = want_hide
		for nd in _fp_lower_meshes:
			if is_instance_valid(nd):
				nd.visible = not want_hide
				if want_hide:
					nd.set_meta(&"turn_fp_hidden", true)
				elif nd.has_meta(&"turn_fp_hidden"):
					nd.remove_meta(&"turn_fp_hidden")


func _batch_vesper_exact_leaves(rig_root: Node) -> void:
	if rig_root == null or rig_root.has_meta(&"vesper_leaf_batched"):
		return
	rig_root.set_meta(&"vesper_leaf_batched", true)
	var protect := {}
	for key in ["head_green_dot", "reactor_ring", "contact_shadow", "weapon_root", "weapon_spin", "blade_base", "blade_tip", "hair", "_fp_neck_cap"]:
		var v = rig_root.get(key)
		if v is Object and is_instance_valid(v):
			protect[(v as Object).get_instance_id()] = true
	for arr_key in ["thruster_nodes", "engine_petals", "left_indicator_meshes"]:
		var arr = rig_root.get(arr_key)
		if arr is Array:
			for it in arr:
				if it is Object and is_instance_valid(it):
					protect[(it as Object).get_instance_id()] = true
				elif it is Dictionary:
					for dv in (it as Dictionary).values():
						if dv is Object and is_instance_valid(dv):
							protect[(dv as Object).get_instance_id()] = true
	var skip_tags := ["fx", "trail", "blade", "sword", "weapon", "hair", "thruster", "petal", "visor", "lens", "decal", "shadow", "ring", "indicator"]
	var groups := {}
	var stack: Array = [rig_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if protect.has(cur.get_instance_id()):
			continue
		var cnm := String(cur.name).to_lower()
		var bad_cur := false
		for tg in skip_tags:
			if cnm.find(tg) >= 0:
				bad_cur = true
				break
		if bad_cur and cur != rig_root:
			continue
		if cur is Node3D:
			for ch in cur.get_children():
				if ch is MeshInstance3D:
					var mi := ch as MeshInstance3D
					if protect.has(mi.get_instance_id()) or not mi.visible or mi.get_child_count() > 0 or mi.get_script() != null:
						continue
					var mnm := String(mi.name).to_lower()
					var bad_m := false
					for tg2 in skip_tags:
						if mnm.find(tg2) >= 0:
							bad_m = true
							break
					if bad_m or mi.mesh == null or not mi.skeleton.is_empty() or mi.material_overlay != null or mi.transparency > 0.001:
						continue
					if mi.mesh.get_surface_count() != 1:
						continue
					if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
						continue
					var mat := mi.material_override if mi.material_override != null else mi.get_active_material(0)
					if mat == null:
						continue
					var fmt := (mi.mesh as ArrayMesh).surface_get_format(0) if mi.mesh is ArrayMesh else 0
					var gkey := "%d|%d|%d|%d|%d" % [cur.get_instance_id(), mat.get_instance_id(), mi.layers, mi.gi_mode, fmt]
					if not groups.has(gkey):
						groups[gkey] = {"parent": cur, "mat": mat, "ref": mi, "items": []}
					(groups[gkey]["items"] as Array).append(mi)
				else:
					stack.append(ch)
		else:
			for ch2 in cur.get_children():
				stack.append(ch2)
	for gkey in groups:
		var g: Dictionary = groups[gkey]
		var items: Array = g["items"]
		if items.size() < 2:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for mi2: MeshInstance3D in items:
			st.append_from(mi2.mesh, 0, mi2.transform)
		var am := st.commit()
		if am == null or am.get_surface_count() == 0:
			continue
		var ref: MeshInstance3D = g["ref"]
		var out := MeshInstance3D.new()
		out.name = "VesperBatchLeaf"
		out.mesh = am
		out.material_override = g["mat"]
		out.cast_shadow = ref.cast_shadow
		out.layers = ref.layers
		out.gi_mode = ref.gi_mode
		(g["parent"] as Node).add_child(out)
		for mi3: MeshInstance3D in items:
			if is_instance_valid(mi3):
				mi3.visible = false
				if mi3.get_parent() != null:
					mi3.get_parent().remove_child(mi3)
				mi3.queue_free()

var _sw_occluder_root: Node3D = null
var _sw_wall_segs_f32 := PackedFloat32Array()

func _set_enemy_render_visible(n3: Node3D, r_in: Variant, vis: bool) -> void:
	n3.set_meta(&"_frustum_culled", not vis)
	if n3.visible != vis:
		n3.visible = vis
	if r_in is Node3D and is_instance_valid(r_in):
		var rn := r_in as Node3D
		if rn.visible != vis:
			rn.visible = vis
		var mf = rn.get("field") if "field" in rn else (rn.get("module_field") if "module_field" in rn else rn.get_node_or_null("Modules"))
		if mf is Node3D and is_instance_valid(mf) and (mf as Node3D).visible != vis:
			(mf as Node3D).visible = vis
			for mc in (mf as Node3D).get_children():
				if mc is Node3D and (mc as Node3D).visible != vis:
					(mc as Node3D).visible = vis

func _install_route_occluders() -> void:
	if _sw_occluder_root != null and is_instance_valid(_sw_occluder_root):
		return
	var solids: Array = arena.get("solids", []) if arena is Dictionary else []
	if solids.is_empty():
		return
	_sw_occluder_root = Node3D.new()
	_sw_occluder_root.name = "RouteBoxOccluders"
	add_child(_sw_occluder_root)
	var segs := PackedFloat32Array()
	var inset := 0.28 * U
	for item in solids:
		if not (item is AABB):
			continue
		var b: AABB = item as AABB
		# Collect tall partition walls on Building B (y crossing 75m..78m) for 2D enemy LOS culling
		if b.position.y <= 76.2 * U and (b.position.y + b.size.y) >= 77.2 * U and (b.size.x >= 2.2 * U or b.size.z >= 2.2 * U):
			var x0 := b.position.x; var z0 := b.position.z
			var x1 := x0 + b.size.x; var z1 := z0 + b.size.z
			segs.append_array(PackedFloat32Array([x0, z0, x1, z0, x1, z0, x1, z1, x1, z1, x0, z1, x0, z1, x0, z0]))
	_sw_wall_segs_f32 = segs


var _test_deck_car: Node3D = null
var _test_deck_t := 0.0

class AuditMovingDeckCar extends Node3D:
	var deck_half := Vector2(4.4, 3.2)
	var prev_transform := Transform3D.IDENTITY
	var curr_transform := Transform3D.IDENTITY
	var step_delta := Vector3.ZERO
	var yaw_delta := 0.0
	var world_velocity := Vector3.ZERO


func _step_test_deck_car(dt: float) -> void:
	if _test_deck_car == null or not is_instance_valid(_test_deck_car) or dt <= 0.0:
		return
	_test_deck_t += dt
	var prev_xf: Transform3D = _test_deck_car.global_transform
	_test_deck_car.set("prev_transform", prev_xf)
	var new_origin := Vector3(sin(_test_deck_t * 1.1) * 3.2 * U, 78.5 * U, (1862.0 + _test_deck_t * 2.4) * U)
	var new_yaw := sin(_test_deck_t * 0.7) * 0.18
	var curr_xf := Transform3D(Basis(Vector3.UP, new_yaw), new_origin)
	_test_deck_car.global_transform = curr_xf
	_test_deck_car.set("curr_transform", curr_xf)
	_test_deck_car.set("step_delta", curr_xf.origin - prev_xf.origin)
	_test_deck_car.set("yaw_delta", angle_difference(prev_xf.basis.get_euler().y, new_yaw))
	_test_deck_car.set("world_velocity", (curr_xf.origin - prev_xf.origin) / maxf(dt, 1e-4))


func _audit_rooftop_bounds(e, pos: Vector3) -> bool:
	if not pos.is_finite():
		return false
	if e is Object and (e as Object).has_meta(&"deck"):
		var car = (e as Object).get_meta(&"deck")
		if car is Node3D and is_instance_valid(car):
			var lp: Vector3 = (car as Node3D).global_transform.affine_inverse() * pos
			var dh: Vector2 = car.get("deck_half") if (car.get("deck_half") is Vector2) else Vector2(4.4, 3.2)
			return absf(lp.x) <= dh.x + 0.45 and absf(lp.z) <= dh.y + 0.45
	return pos.y >= 70.0 * U and absf(pos.x) <= 28.0 * U


func setup_random_monster_collision_test(seed_override := -1) -> void:
	set_phase("parking", false)
	if waves != null and is_instance_valid(waves):
		var pw = waves.get("_prewarmed_parking")
		if pw is Array:
			for pu in pw:
				if is_instance_valid(pu):
					pu.set("alive", false)
					if pu is Node3D:
						(pu as Node3D).visible = false
					if pu is Node:
						(pu as Node).process_mode = Node.PROCESS_MODE_DISABLED
			pw.clear()
	for e_old in enemies.duplicate():
		if is_instance_valid(e_old):
			e_old.set("alive", false)
			if e_old is Node3D:
				(e_old as Node3D).visible = false
			if e_old is Node:
				(e_old as Node).process_mode = Node.PROCESS_MODE_DISABLED
	enemies.clear()
	archers.clear()
	var p_pos := Vector3(0.0, 75.0, 1836.5) * U
	_place_at(Transform3D(Basis.IDENTITY, p_pos), true)
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(6)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("rooftop_parkour", 6, s_val, false)
	var center_p := Vector3(0.0, 75.0, 1845.2) * U
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var dx := arng.randf_range(-0.35, 0.35) * U if i < 3 else arng.randf_range(-3.6, 3.6) * U
		var dz := arng.randf_range(-0.35, 0.35) * U if i < 3 else arng.randf_range(-3.0, 3.2) * U
		var sp := center_p + Vector3(dx, 0.0, dz)
		sp.y = sentinel_support_floor(sp)
		_spawn_audit_ground_mob(roster[i], sp, i, 0.0)
	# 同时在移动飞车甲板上生成 2 Wheel Sentry + 1 Mech Duelist 验证车流甲板同种+异种防穿模与防推落
	if is_instance_valid(_test_deck_car):
		_test_deck_car.queue_free()
	_test_deck_car = AuditMovingDeckCar.new()
	_test_deck_car.name = "AuditMovingDeckCar"
	add_child(_test_deck_car)
	_test_deck_t = 0.0
	var car_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 78.5, 1862.0) * U)
	_test_deck_car.global_transform = car_xf
	_test_deck_car.set("prev_transform", car_xf)
	_test_deck_car.set("curr_transform", car_xf)
	var car_ref := _test_deck_car
	var lim_x := 3.6
	var lim_z := 2.4
	var deck_move := func(_from: Vector3, to: Vector3) -> Vector3:
		if not is_instance_valid(car_ref):
			return to
		var l: Vector3 = car_ref.global_transform.affine_inverse() * to
		l.x = clampf(l.x, -lim_x, lim_x)
		l.z = clampf(l.z, -lim_z, lim_z)
		l.y = 0.0
		return car_ref.global_transform * l
	var deck_floor := func(at: Vector3, _ceil: float = INF) -> float:
		if not is_instance_valid(car_ref):
			return at.y
		var l: Vector3 = car_ref.global_transform.affine_inverse() * at
		return (car_ref.global_transform * Vector3(l.x, 0.0, l.z)).y
	var deck_floor_arc := func(at: Vector3) -> float:
		return deck_floor.call(at, INF)
	var deck_specs := ["wheel", "wheel", "duelist"]
	for di in deck_specs.size():
		var lpos := Vector3((float(di) - 1.0) * 0.55, 0.0, 0.2 * float(di % 2))
		var wpos := car_xf * lpos
		var du: Node3D = null
		if deck_specs[di] == "wheel":
			var Wc: Script = load("res://src/game/wheel_encounter.gd")
			du = Wc.new()
			du.set("level", self)
			du.set("slot_idx", 20 + di)
			_test_deck_car.add_child(du)
			du.position = lpos
			du.call("setup_sentry", 0.0, 4.0)
			du.set("_strafe", 1.0 if di == 0 else -1.0)
			du.set("_ground_roll", deck_move)
			du.rig.support_ground = deck_floor_arc
			du.set_meta(&"deck", _test_deck_car)
			du.set_meta(&"deck_margin", 0.75)
			archers.append(du)
		else:
			var Dc: Script = load("res://src/game/duelist_encounter.gd")
			du = Dc.new()
			du.set("level", self)
			du.set("slot_idx", 20 + di)
			_test_deck_car.add_child(du)
			du.call("setup_duelist", player, [], AABB(), wpos, 3.0, 0.0)
			du.position = lpos
			du.rig.position = Vector3.ZERO
			du.set_meta(&"deck", _test_deck_car)
			du.set_meta(&"deck_margin", 0.75)
			du.rig.ground_sampler = deck_floor
			du.rig.attack_ground_move = deck_move
			du.sequence.patrol.ground_move = deck_move
			du.phase = du.Phase.MELEE
			du.sequence.time = du.Sequence.END
			du.sequence.patrol.begin(du.rig, 0.05)
		enemies.append(du)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies, Callable(self, "_clamp_enemy"))
