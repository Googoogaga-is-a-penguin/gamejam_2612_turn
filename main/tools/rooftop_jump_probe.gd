extends Node3D
## 楼顶跑酷 · 跳跃探针：用**真实 campaign_rig** 跑和 jump_envelope.gd 相同的输入。
##
## 由 ui/menu/menu.gd 在 `--rooftop-jump-probe` 时挂到场景树根。逐帧手动调用
## rig.advance(dt)（和 player.gd 一样：先后处理跳跃/二段跳/冲刺输入，再 advance），
## 目标平台的近边放在「解析极限 − 0.2 m」，所以落点必须靠真实物理自己产生。
##
## 用法：
##   godot --headless --path main -- --rooftop-jump-probe
##   godot --headless --path main -- --rooftop-jump-probe --probe-out=/tmp/x.json
##   DISPLAY=:10 godot --path main -- --rooftop-jump-probe   # 真 GPU 也跑得通
##
## 通过标准：|真实落点 − 解析落点| < 0.10 m（每个场景、每个帧率各自比较）。
## 另做 3 个「关卡实际间距」检查：A→B 16 m 降 5 m、B→连廊 12 m 升 1 m、
## 连廊→C 12 m 升 1 m，必须落在平台内且剩余进深 ≥ 2 m。
##
## 退出码：0 = 全部通过；1 = 有失败；2 = 环境缺件（模块未构建/rig 加载失败）。

const RIG_PATH := "res://runtime/characters/vesper/design/integration/campaign_rig.gd"
const ENV_PATH := "res://runtime/levels/rooftop_parkour/level/jump_envelope.gd"
const PARAMS_PATH := "res://runtime/systems/room_shared/core/params.gd"
const M_PER_UNIT := 0.547
const U := 1.0 / M_PER_UNIT
const TOL_M := 0.10

var _args := {}
var _p: Node
var _rig
var _env: Script
var _results: Array = []
var _fails := 0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[jump-probe] start")
	_env = load(ENV_PATH)
	if _env == null:
		printerr("[jump-probe] missing ", ENV_PATH, " (build the rooftop_parkour module first)")
		_finish(2)
		return
	var rig_script = load(RIG_PATH)
	if rig_script == null:
		printerr("[jump-probe] missing ", RIG_PATH)
		_finish(2)
		return
	# 显式建一个默认参数的 P 节点：既不读用户存档，又走一遍 envelope 的 P 接口。
	var params_script = load(PARAMS_PATH)
	if params_script == null:
		printerr("[jump-probe] missing ", PARAMS_PATH)
		_finish(2)
		return
	_p = params_script.new()
	_p.name = "JumpProbeParams"
	get_tree().root.add_child(_p)
	_p.reset_all()
	_env.use_params(_p)
	var snap: Dictionary = _env.params_snapshot()
	print("[jump-probe] params: ", snap)
	var model: Dictionary = _env.get_script_constant_map()["P_DEFAULTS"]
	for key in model:
		var live = _p.getm(key) if key != "jump.double_jump" else _p.getb(key)
		var same: bool = (live == model[key])
		print("  %-20s P=%-8s model=%-8s %s" % [key, live, model[key],
			"OK" if same else "MISMATCH"])
		if not same:
			_fails += 1

	var world := Node3D.new()
	world.name = "JumpProbeWorld"
	add_child(world)
	_rig = rig_script.new()
	_rig.name = "Mech"
	_rig.auto_step = false
	_rig.set_process(false)
	_rig.scale = Vector3.ONE * U
	world.add_child(_rig)
	_configure_rig()
	print("[jump-probe] rig ready, jump_vel=%.4f u/s (%.4f m/s), grav=%.4f u/s^2" % [
		_rig.jump_vel, _rig.jump_vel / U, _rig.grav])

	# ---- 1) 场景极限 vs 真实 rig 落点（两种帧率）
	var scenes := [
		{"name": "same-2j1d", "drop": 0.0, "rise": 0.0, "jumps": 2, "dashes": 1},
		{"name": "drop5-2j1d", "drop": 5.0, "rise": 0.0, "jumps": 2, "dashes": 1},
		{"name": "rise0.5-2j1d", "drop": 0.0, "rise": 0.5, "jumps": 2, "dashes": 1},
		{"name": "rise1-2j1d", "drop": 0.0, "rise": 1.0, "jumps": 2, "dashes": 1},
		{"name": "rise1.5-2j1d", "drop": 0.0, "rise": 1.5, "jumps": 2, "dashes": 1},
		{"name": "rise2-2j1d", "drop": 0.0, "rise": 2.0, "jumps": 2, "dashes": 1},
		{"name": "same-1j1d", "drop": 0.0, "rise": 0.0, "jumps": 1, "dashes": 1},
		{"name": "drop5-1j1d", "drop": 5.0, "rise": 0.0, "jumps": 1, "dashes": 1},
		{"name": "same-2j0d", "drop": 0.0, "rise": 0.0, "jumps": 2, "dashes": 0},
		{"name": "drop5-2j0d", "drop": 5.0, "rise": 0.0, "jumps": 2, "dashes": 0},
		{"name": "drop5-2j2d", "drop": 5.0, "rise": 0.0, "jumps": 2, "dashes": 2},
		{"name": "rise1-2j2d", "drop": 0.0, "rise": 1.0, "jumps": 2, "dashes": 2},
	]
	for dt in [1.0 / 120.0, 1.0 / 60.0]:
		print("\n[jump-probe] ---- dt=%.5f ----" % dt)
		print("  %-14s %8s %8s %8s %6s %s" % ["case", "sim_m", "rig_m", "err_m", "ok", "frames"])
		for sc: Dictionary in scenes:
			var sim: Dictionary = _env.simulate_at(dt, sc["drop"], sc["rise"],
				sc["jumps"], sc["dashes"])
			if not bool(sim.get("reachable", false)):
				print("  %-14s UNREACHABLE" % sc["name"])
				continue
			var expect := float(sim["distance_m"])
			# 平台近边比解析落点近 0.2 m：玩家必须自己飞过剩下的 0.2 m。
			var run := _run_rig(float(sc["rise"]) - float(sc["drop"]),
				expect - 0.2, float(sim["air_jump_time_s"]), int(sc["jumps"]),
				int(sc["dashes"]), dt)
			var err: float = absf(float(run["x_m"]) - expect)
			var ok: bool = bool(run["landed"]) and err <= TOL_M
			if not ok:
				_fails += 1
			print("  %-14s %8.3f %8.3f %8.3f %6s %d" % [sc["name"], expect,
				float(run["x_m"]), err, "PASS" if ok else "FAIL", int(run["frames"])])
			_results.append({"kind": "envelope", "case": sc["name"], "dt": dt,
				"sim_m": expect, "rig_m": float(run["x_m"]), "err_m": err,
				"landed": bool(run["landed"]), "air_jump_s": float(sim["air_jump_time_s"]),
				"pass": ok})

	# ---- 2) 关卡实际间距：落点必须 ≥ 近边 + 2 m
	var gaps := [
		{"name": "A->B 16m drop5", "drop": 5.0, "rise": 0.0, "gap": 16.0},
		{"name": "B->corridor 12m rise1", "drop": 0.0, "rise": 1.0, "gap": 12.0},
		{"name": "corridor->C 12m rise1", "drop": 0.0, "rise": 1.0, "gap": 12.0},
	]
	print("\n[jump-probe] ---- level gaps (need >= 2.0 m margin) ----")
	for g: Dictionary in gaps:
		var dt := 1.0 / 120.0
		var sim2: Dictionary = _env.simulate_at(dt, g["drop"], g["rise"], 2, 1)
		var run2 := _run_rig(float(g["rise"]) - float(g["drop"]), float(g["gap"]),
			float(sim2["air_jump_time_s"]), 2, 1, dt)
		var margin: float = float(run2["x_m"]) - float(g["gap"])
		var ok2: bool = bool(run2["landed"]) and margin >= 2.0
		if not ok2:
			_fails += 1
		print("  %-26s landed=%s x=%.3f margin=%+.3f limit=%.3f %s" % [g["name"],
			run2["landed"], float(run2["x_m"]), margin, float(sim2["distance_m"]),
			"PASS" if ok2 else "FAIL"])
		_results.append({"kind": "level_gap", "case": g["name"], "gap_m": float(g["gap"]),
			"limit_m": float(sim2["distance_m"]), "rig_m": float(run2["x_m"]),
			"margin_m": margin, "landed": bool(run2["landed"]), "pass": ok2})

	var out_path := String(_args.get("probe-out", "user://rooftop_jump_probe.json"))
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"params": snap, "results": _results,
			"fails": _fails, "tol_m": TOL_M}, "  "))
		f.close()
		print("\n[jump-probe] wrote ", ProjectSettings.globalize_path(out_path))
	print("[jump-probe] %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	_finish(0 if _fails == 0 else 1)


func _configure_rig() -> void:
	_rig.auto_step = false
	_rig.grav = _p.getf("jump.gravity")
	_rig.jump_vel = sqrt(maxf(0.001, 2.0 * _p.getf("jump.gravity") * _p.getf("jump.height")))
	_rig.takeoff_time = _p.getf("jump.takeoff_time")
	_rig.land_time = _p.getf("jump.land_time")
	_rig.dash_distance = _p.getf("dash.distance")
	_rig.dash_duration = _p.getf("dash.duration")
	_rig.dash_cd = _p.getf("dash.cooldown")
	_rig.move_speed = _p.getf("move.speed")
	_rig.accel_rate = _p.getf("move.accel")
	_rig.decel_rate = _p.getf("move.decel")
	_rig.air_accel_rate = _p.getf("move.air_accel")
	_rig.air_decel_rate = _p.getf("move.air_decel")
	_rig.terrain_blade_enabled = false
	_rig.arena_bounds = Vector2.ZERO
	_rig.follow_platform_height = true
	_rig.facing_override = true
	_rig.facing_heading = 0.0


## 真实 rig 跑一次：全程 -Z 全速，起跳同帧冲刺，air_jump_s 时二段跳。
## 浮空段的地面在平台近边之前放到 -30 m，避免「虚空默认地板」把落点吃掉。
func _run_rig(target_y: float, edge_m: float, air_jump_s: float, jumps: int,
		dashes: int, dt: float) -> Dictionary:
	var speed_u: float = _rig.move_speed
	_rig.ground_height = 0.0
	_rig.reset_demo(Vector3.ZERO, 0.0)
	_rig.position = Vector3.ZERO
	_rig.heading = 0.0
	_rig.rotation.y = 0.0
	_rig.facing_override = true
	_rig.facing_heading = 0.0
	_rig.move_command = Vector3(0, 0, -speed_u)
	_rig._vel_h = Vector3(0, 0, -speed_u)
	var target_u := target_y * U
	var void_u := (target_y - 30.0) * U
	var air_used := false
	var frames := 0
	var t := 0.0
	var landed := false
	var max_x := 0.0
	var dashes_used := 0
	var max_frames := int(8.0 / dt)
	while frames < max_frames:
		var x_m: float = -_rig.position.z / U
		max_x = maxf(max_x, x_m)
		_rig.ground_height = 0.0 if frames == 0 else (target_u if x_m >= edge_m else void_u)
		_rig.move_command = Vector3(0, 0, -speed_u)
		if frames == 0:
			_rig.request_jump()
		# 和 simulate() 一样：冷却一到就再冲一次（空中也能冲，游戏没有空中次数限制）。
		if dashes_used < dashes and _rig.dash_time <= 0.0 and _rig._dash_cooldown <= 0.0:
			_rig.request_dash(Vector3(0, 0, -1))
			dashes_used += 1
		if jumps >= 2 and not air_used and t + 1e-9 >= air_jump_s \
				and _rig.jump_state == "AIR":
			# player.gd 的二段跳：垂直速度整体重置，不是叠加
			_rig.vertical_velocity = _rig.jump_vel
			_rig.jump_state = "AIR"
			_rig.jump_t = 0.0
			air_used = true
		_rig.advance(dt)
		t += dt
		frames += 1
		if _rig.jump_state == "LANDING":
			landed = true
			break
		if _rig.position.y / U < target_y - 25.0:
			break
	return {"landed": landed, "x_m": -_rig.position.z / U,
		"y_m": _rig.position.y / U, "frames": frames, "max_x_m": max_x,
		"air_used": air_used}


func _finish(code: int) -> void:
	if code != 0:
		printerr("[jump-probe] failed with code ", code)
	var quit := String(_args.get("probe-quit", "1")) != "0"
	if quit:
		get_tree().quit(code)
