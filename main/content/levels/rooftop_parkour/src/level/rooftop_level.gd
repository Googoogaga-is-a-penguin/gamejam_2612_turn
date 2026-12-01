extends "res://src/game/level.gd"
## 楼顶跑酷 —— 关卡流程骨架。
##
## 阶段：roof_a → parking → roof_c → river_wave → upper_waves →
##       target_appears → ascent → finish
##
## 目前只实现到 roof_c 的自动推进；river_wave 之后由 traffic/gameplay agent
## 调 set_phase()（或玩家真的落到车流平台上时自动推进）。
## 掉出主路线 / 掉到楼下 → 回当前检查点（保留 HP），不重建关卡。

const U := 1.0 / 0.547
const MoveSolver = preload("res://core/move_solver.gd")

## 玩家解析碰撞胶囊（world units）：与 panopticon/shared 关卡一致。
## 楼顶区用 arena["solids"] 挡住停车坪阵列/机柜/风管/门斗；车流阶段
## 玩家站在 traffic 甲板上，不跑 solids。
const BODY_RADIUS := 1.10
const BODY_HEIGHT := 3.80
const BODY_STEP_UP := 0.45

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
const RIVER_CHECKPOINT_FALLBACK := Vector3(0.0, 62.0, 2000.0)

## 本关性能档：3D 渲染分辨率默认降到 0.82（capture 与正常游玩一致）。
## --perf-scale=1 用于截图验收/性能对照。
const DEFAULT_PERF_SCALE := 0.82

var phase := "roof_a"
var checkpoint_phase := "roof_a"
var modules := {}
var module_ctx := {}
var checkpoints := {}

var _level_root := ""
var _spawn_xf := Transform3D(Basis.IDENTITY, Vector3.ZERO)
var _respawn_cd := 0.0
var _started_before := false
var _phase_announced := false
var _guard := {"enabled": true, "cx": 0.0, "half": 45.0, "z_min": 1755.0, "z_max": 2008.0}
var _start_bounds := AABB()
var _setup_done := {}
var _route_override_used := false
## 刷怪模块（recon-enemy 的 src/level/rooftop_waves.gd，无 class_name）。
## 缺失时保持 null，本关不刷任何敌人。
var waves = null
var _skip_done := false
var _autotest_running := false
## 端到端自动验收状态（供外部/日志读取）："" / "running" / "PASS" / "FAIL"
var autotest_result := ""
var autotest_log: Array = []
## skip-to target/ascent 时把玩家钉在目标车甲板上，直到车转入稳定高线；
## 正常游玩为 null，不干预。
var _skip_ride_car = null


# ================================================================== 启动
func _lp(name: String, t0: int) -> void:
	print("[loadprof] %s=%.0fms" % [name, (Time.get_ticks_usec() - t0) / 1000.0])


func start_level() -> void:
	# capture/bench 的关卡级硬跳过：session 的 _warmup_shaders_sliced 看到
	# Main 根上的 meta 就直接 return（否则 GTX1650 上 18 个冷材质可卡 60s+）。
	if "--rooftop-skip-prewarm" in _cmd_flags():
		var scene_root := get_parent()
		if scene_root != null:
			scene_root.set_meta(&"skip_shader_warmup", true)
		set_meta(&"skip_shader_warmup", true)
	var _lp0 := Time.get_ticks_usec()
	_level_root = get_script().resource_path.get_base_dir().get_base_dir()
	if not _skeleton_only():
		_inject_route_override()
	_lp("route_inject", _lp0)
	_lp0 = Time.get_ticks_usec()
	super.start_level()
	_lp("super_start_level", _lp0)
	_spawn_xf = arena.get("player_spawn", Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 80.0, 1792.0) * U))
	# 主路线验收要求 A 顶出生 z=1792（28 m 助跑）。route 当前给 1780，
	# 在 A 屋面上的出生点统一硬推到 1792。
	if absf(_spawn_xf.origin.x) < 30.0 * U and _spawn_xf.origin.z > 1750.0 * U and _spawn_xf.origin.z < 1835.0 * U:
		_spawn_xf.origin.z = 1792.0 * U
	_start_bounds = arena.get("bounds", AABB())

	_lp0 = Time.get_ticks_usec()
	_setup_camera()
	_read_checkpoints()
	if checkpoints.has("roof_a"):
		checkpoints["roof_a"]["xf"] = _spawn_xf

	if not _started_before:
		_started_before = true
		phase = "roof_a"
		checkpoint_phase = "roof_a"
		_install_guard()
		_place_at(_checkpoint_xf(), false)
	else:
		_place_at(_checkpoint_xf(), true)

	_lp("checkpoints", _lp0)
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		_load_modules()
		if _hide_rain():
			_apply_rain_hide()
	_lp("load_modules", _lp0)
	_lp0 = Time.get_ticks_usec()
	if not _skip_modules():
		_setup_waves()
	_lp("setup_waves", _lp0)
	_lp0 = Time.get_ticks_usec()
	_notify_phase(phase)
	_lp("notify_phase", _lp0)
	var boot_phase := _flag_value("rooftop-phase")
	if PHASES.has(boot_phase) and boot_phase != phase:
		set_phase(boot_phase, false)
	_lp0 = Time.get_ticks_usec()
	_maybe_skip_prewarm()
	_lp("maybe_skip_prewarm", _lp0)
	# session 在 add_child 之后还会调 _apply_render_options()（会把 3D scale 复位
	# 到 1.0），所以延后一帧再写本关的性能档，保证 capture / 正常游玩都生效。
	_apply_perf_scale.call_deferred()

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

	var hud = _hud()
	if hud != null:
		# 集成版 HUD 的 set_level 只接收关卡索引（campaign_hud 已重写共享 main 的调用）。
		hud.set_level(index)
	print("[rooftop] start_level phase=%s checkpoint=%s modules=%s" % [
		phase, checkpoint_phase, str(modules.keys())])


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
	player.rig.position = xf.origin
	player.rig.ground_height = xf.origin.y
	player.rig.vertical_velocity = 0.0
	player.rig.jump_state = "GROUND"
	player.rig.rotation.y = xf.basis.get_euler().y
	player.invuln = maxf(player.invuln, 0.35)
	if cam != null:
		cam.yaw = xf.basis.get_euler().y
		cam.snap(arena)


func _checkpoint_xf() -> Transform3D:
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
##   --rooftop-skeleton       = --rooftop-no-route + --rooftop-no-modules
##   --rooftop-no-route       强制用内置 A/B/C 占位
##   --rooftop-no-modules     不加载 city/route/... 模块
func _cmd_flags() -> PackedStringArray:
	var raw = OS.call("get_cmdline_user_args")
	return raw if raw is PackedStringArray else PackedStringArray(raw)


func _skeleton_only() -> bool:
	var flags := _cmd_flags()
	return "--rooftop-skeleton" in flags or "--rooftop-no-route" in flags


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


## 本关性能档：--perf-scale=<0.5..1.0>，默认 0.82。
## Godot 4.7 的 3D 缩放模式用 FSR（动态分辨率升采样）；scale=1 时用 bilinear。
## session 的 --perf-* 解析会先设一次，这里延后覆盖成关卡默认值/本关参数。
func _apply_perf_scale() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var scale := DEFAULT_PERF_SCALE
	var raw := _flag_value("perf-scale")
	if raw != "":
		scale = clampf(float(raw), 0.5, 1.0)
	var vp := get_viewport()
	if vp == null:
		return
	vp.scaling_3d_scale = scale
	if scale < 0.999:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	print("[rooftop] perf-scale=%.2f (3d_scale=%.2f mode=%s)" % [
		scale, vp.scaling_3d_scale,
		"FSR" if vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR else "BILINEAR"])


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
	set_phase(p, false)
	_place_at(_car_stand_xf(car), true)
	if p == "target_appears" or p == "ascent":
		_skip_ride_car = car
	# 立刻让 traffic 把 player_car 指到刚放上去的车，waves 的 carry 才会带着
	# 玩家跟车走（目标车 spawn 后可能马上进入 high-line transition）。
	if skip_traffic != null and skip_traffic.has_method("_update_player_state"):
		skip_traffic.call("_update_player_state")
		# capture / autotest 都要求 get_player_car() == 目标车：甲板判定的偏差
		# （车在动、bob 抬升）偶尔会让刚放下的一帧判不到，重放一次并记录。
		if (p == "target_appears" or p == "ascent") and skip_traffic.has_method("get_player_car"):
			var pcar = skip_traffic.get_player_car()
			if pcar != car:
				_place_at(_car_stand_xf(car), true)
				skip_traffic.call("_update_player_state")
				pcar = skip_traffic.get_player_car()
			print("[rooftop] skip-to %s player_car==target: %s" % [p, str(pcar == car)])
	match p:
		"river_wave":
			spawn_river_wave()
		"upper_waves":
			spawn_upper_waves()
		"target_appears":
			# 玩家已在目标车甲板上；按正常流程刷最终波（幂等）。
			spawn_final_wave()
		"ascent":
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


func _autotest_wave(p: String, spawn_method: String, wave_name: String) -> bool:
	if not _skip_to(p, false):
		_at("[autotest] phase %s FAIL (skip-to)" % p)
		return false
	var group: Array = []
	for _try in 12:
		var spawned = _wave_call(spawn_method)
		group = spawned if spawned is Array else []
		if not group.is_empty():
			break
		await _autotest_wait(0.4)
	await _autotest_wait(0.4)
	# 只统计本次 spawn 返回的组；清场的瞬间可能已经自动切下一阶段并刷下一波。
	var before := _group_alive(group)
	_wave_call("kill_all")
	await _autotest_wait(0.7)
	var after := _group_alive(group)
	var ok := before > 0 and after == 0
	_at("[autotest] phase %s %s (wave=%s group %d -> %d)" % [
		p, "OK" if ok else "FAIL", wave_name, before, after])
	return ok


func _run_autotest() -> void:
	autotest_result = "running"
	autotest_log.clear()
	_at("[autotest] begin")
	var ok := true
	ok = await _autotest_wave("parking", "spawn_parking_wave", "parking") and ok

	if _skip_to("roof_c", false):
		_at("[autotest] phase roof_c OK")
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
		var spawned = _wave_call("spawn_final_wave")
		var fgroup: Array = spawned if spawned is Array else []
		await _autotest_wait(0.6)
		var before := _group_alive(fgroup)
		_wave_call("kill_all")
		await _autotest_wait(0.7)
		var after := _group_alive(fgroup)
		var target_ok := tcar != null and is_instance_valid(tcar) and on_target and before > 0 and after == 0
		_at("[autotest] phase target_appears %s (target=%s final %d -> %d)" % [
			"OK" if target_ok else "FAIL", str(tcar != null and is_instance_valid(tcar)), before, after])
		ok = ok and target_ok
	else:
		ok = false
		_at("[autotest] phase target_appears FAIL")

	if _skip_to("ascent", false):
		_at("[autotest] phase ascent OK")
	else:
		ok = false
		_at("[autotest] phase ascent FAIL")

	if _skip_to("finish", false):
		_at("[autotest] phase finish OK")
	else:
		ok = false
		_at("[autotest] phase finish FAIL")

	autotest_result = "PASS" if ok else "FAIL"
	_at("[autotest] RESULT %s" % autotest_result)
	if _flag_value("autotest-quit") != "0":
		get_tree().call_deferred("quit")


# ================================================================== 模块
## route agent 若交付了 route/route_builder.gd，就在 arena 构建前把结果塞进去。
## 路径由关卡脚本自己的运行时位置推导，不写死 runtime。
func _inject_route_override() -> void:
	if _arena_builder == null or _level_root.is_empty():
		return
	var builder_path := _level_root.path_join("route/route_builder.gd")
	if not ResourceLoader.exists(builder_path):
		_arena_builder.call("clear_route_override")
		return
	var script = load(builder_path)
	if script == null or not (script is Script):
		_arena_builder.call("clear_route_override")
		return
	var result = script.call("build")
	if result is Dictionary and result.get("node") is Node3D:
		_arena_builder.call("set_route_override", result)
		_route_override_used = true
		print("[rooftop] route override from ", builder_path)
	else:
		print("[rooftop] route builder returned no usable arena: ", builder_path)
		_arena_builder.call("clear_route_override")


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


func _on_target_arrived(_car = null) -> void:
	_arrive_finish()


func _install_finish_checkpoint() -> void:
	var central = modules.get("central")
	if central == null or not is_instance_valid(central) or not central.has_method("get_platform_center"):
		return
	var c: Vector3 = central.get_platform_center()
	checkpoints["finish"] = {"xf": Transform3D(Basis(Vector3.UP, PI), c + Vector3.UP * 0.05 * U)}


func _arrive_finish() -> void:
	if phase == "finish":
		return
	_skip_ride_car = null
	set_phase("finish", false)
	if checkpoints.has("finish"):
		_place_at(checkpoints["finish"]["xf"], true)
	print("[rooftop] target arrived -> finish")
	var hud = _hud()
	if hud != null:
		hud.show_banner("抵达中心塔", "本关完成", 2.5)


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
	phase = p
	_apply_guard_for_phase(p)
	if checkpoints.has(p):
		checkpoint_phase = p
		_notify_checkpoint(p)
	_notify_phase(p)
	if announce:
		_phase_announced = true
		var hud = _hud()
		if hud != null:
			hud.show_banner("抵达 %s" % String(PHASE_LABELS.get(p, p)), "检查点已更新", 1.6)
	print("[rooftop] phase -> %s (checkpoint=%s)" % [phase, checkpoint_phase])


func current_phase() -> String:
	return phase


func _update_phase_from_player() -> void:
	if player == null or not player.alive:
		return
	var p: Vector3 = player.rig.position / U
	match phase:
		"roof_a":
			if absf(p.x) <= 8.0 and p.z >= 1836.5 and p.z <= 1916.5 and p.y >= 73.0 and p.y <= 77.2:
				set_phase("parking")
		"parking":
			if absf(p.x) <= 8.0 and p.z >= 1928.0 and p.z <= 1988.5 and p.y >= 74.0:
				set_phase("roof_c")
			elif absf(p.x) <= 21.0 and p.z >= 1948.5 and p.z <= 1988.5 and p.y >= 75.0:
				set_phase("roof_c")
		"roof_c":
			if p.z >= 1988.4 and p.y < 76.5 and _over_ride_platform(player.rig.position):
				set_phase("river_wave")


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
		var c: Vector3 = pl.get("c", Vector3.ZERO)
		var top := float(pl.get("h", c.y))
		var hx := float(pl.get("hx", 0.0))
		var hz := float(pl.get("hz", 0.0))
		if absf(pos.x - c.x) <= hx + 0.8 and absf(pos.z - c.z) <= hz + 0.8 \
				and pos.y >= top - 1.2 and pos.y <= top + 4.0:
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


func _respawn(reason: String) -> void:
	if _respawn_cd > 0.0 or player == null or player.rig == null:
		return
	_respawn_cd = 1.0
	_skip_ride_car = null
	_place_at(_checkpoint_xf(), true)
	if waves != null and is_instance_valid(waves) and waves.has_method("after_respawn"):
		waves.after_respawn()
	player.invuln = maxf(player.invuln, 1.0)
	print("[rooftop] respawn (%s) -> checkpoint %s" % [reason, checkpoint_phase])
	var hud = _hud()
	if hud != null:
		hud.show_banner("坠落", "回到检查点 · %s" % String(PHASE_LABELS.get(checkpoint_phase, checkpoint_phase)), 1.3)


func step_cinematic(real_dt: float) -> bool:
	if waves != null and is_instance_valid(waves) and waves.has_method("carry"):
		waves.carry(real_dt)
	return false


func constrain_player(previous: Vector3) -> void:
	_pin_skip_ride()
	_check_respawn()
	# 目标车甲板阶段：位置由 _pin_skip_ride / waves.carry 接管，不跑建筑 solids。
	if _skip_ride_car != null:
		return
	if player == null or player.rig == null or arena.is_empty():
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
	super.step(dt, ctx)
	if _respawn_cd > 0.0:
		_respawn_cd = maxf(0.0, _respawn_cd - dt)
	_update_phase_from_player()
	_check_respawn()
	# waves 直接 append 到 enemies，HUD 的 total_enemies 需要每帧跟上当前波。
	_sync_enemy_counts()
	if phase != "finish":
		var traffic = modules.get("traffic")
		if traffic != null and is_instance_valid(traffic) and traffic.has_method("is_target_arrived") and bool(traffic.is_target_arrived()):
			_arrive_finish()


func _check_respawn() -> void:
	if player == null or player.rig == null or not player.alive:
		return
	if state == "dead" or _respawn_cd > 0.0:
		return
	var p: Vector3 = player.rig.position
	if p.y < -20.0 * U:
		_respawn("低于 -20 m")
		return
	var cp := _checkpoint_xf()
	var drop_m := 8.0 if ROOF_PHASES.has(checkpoint_phase) else 20.0
	if p.y < cp.origin.y - drop_m * U:
		_respawn("坠落")
		return
	if bool(_guard.get("enabled", false)):
		var half := float(_guard["half"])
		if absf(p.x - float(_guard["cx"])) > half \
				or p.z < float(_guard["z_min"]) or p.z > float(_guard["z_max"]):
			_respawn("离开主路线")


## 车流阶段由 traffic agent 调：参数均为 world units。
func set_route_guard(half_width: float, z_min: float, z_max: float, cx := 0.0) -> void:
	_guard = {"enabled": true, "cx": cx, "half": half_width, "z_min": z_min, "z_max": z_max}


func clear_route_guard() -> void:
	_guard["enabled"] = false


# ================================================================== 刷怪接口（待 gameplay agent）
func can_advance() -> bool:
	## 骨架阶段只有走到终点阶段才允许按 N 跳过；敌人/车流接入后按 phase 判断。
	return phase == "finish"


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
