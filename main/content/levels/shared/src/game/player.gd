extends Node3D
class_name PlayerUnit
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## 玩家：四足机甲 + 武士刀。
##
## 输入映射（全部可在 Esc 面板重绑）：
##   鼠标 = 视角         WASD = 相机相对移动        空格 = 跳       Shift = 冲刺
##   左键 = 攻击（配合 A/D/S 出 左斩/右斩/回身斩，不按 = 正前斩）
##   右键 = 架招：读威胁的轨迹 → 规划一条机械臂路径把刀送到它必经之路上
##          （剑挡剑：免伤 + 被击退；接箭：原路弹回）   空中下落 + 左键 = 重斩   E = 回旋斩（消耗格挡条）
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

const Rig = preload("res://team/vesper/integration/campaign_rig.gd")
const Units = preload("res://src/core/units.gd")
# 直接 preload：不依赖全局类缓存，headless / 首次 clone 都能跑
const InterceptS = preload("res://src/game/intercept.gd")
const ActiveParry = preload("res://core/active_parry.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const PlayerBladeTerrain = preload("res://core/player_blade_terrain.gd")
const SimPlayerCore = preload("res://core/sim_player_core.gd")
const IMPACT_SLIDE_TIME := 0.52
const MAX_REACH_EVALS := 48
const MAX_PLANB_STEPS := 32
const MAX_OUTER_CANDIDATES := 4

var det_mode: bool = false
var input_locked: bool = false
var cg_invuln: bool = false
var sim_tick: int = 0
var sim_time_s: float = 0.0
var active_action_id: int = 0
var active_action_kind: StringName = &""
var on_combat_action: Callable = Callable()
var _last_step_dt: float = 1.0 / 60.0

var rig_script: Script = Rig
var rig
var cam: GameCam
var alive := true
var parry_timer := 0.0        # 剩余弹反窗口
var parry_cd := 0.0
var block_push := Vector3.ZERO   # 格挡成功后被推开的残余速度
var last_attack := ""
var enemies: Array = []
var pending_hitstop := 0.0
var hurt_flash := 0.0
var swing_serial := 0
var hurt_serial := -1
var hurt_serials := {}
var measured_velocity := Vector3.ZERO
var _prev_rig_pos := Vector3.ZERO
var _has_prev_rig_pos := false
var _plan_vel := Vector3.ZERO
var last_cause := ""
var hp := 100.0
var invuln := 0.0
var air_jumps := 0
var air_dashes := 0
var jump_buffer_dt := 0.0
var coyote_left := 0.0
var _was_in_window := false
var _guard_cd_total := 0.72
var _spin_drain_active := false
var _spin_drain := 0.0
var _spin_drain_total := 0.0
var blade_terrain := PlayerBladeTerrain.new()
var projectiles = null
var _platform_grace := 0.0
var _last_platform := 0.0
var frame_velocity := Vector3.ZERO
var riding_car: Node3D = null
var _last_carried_car: Node3D = null
var _last_carried_xf: Transform3D = Transform3D.IDENTITY
var _prev_step_y := 0.0
var step_blade_frame_xf := Transform3D.IDENTITY
var step_body_frame_xf := Transform3D.IDENTITY
var zero_g_mode := false
var zero_g_velocity := Vector3.ZERO
var zero_g_boost_speed := 40.0
var zero_g_max_speed := 48.0

# 弹反拦截规划的运行状态
var _intercept_on := false
var _intercept_kind := ""
var _plan_point := Vector3.ZERO
var _plan_body_yaw := 0.0
var _plan_left := 0.0
var _plan_idle := 0.0      # 已经多久没看到威胁了（收势的触发条件）
var _reach_enemy := 0      # 换刀路径搜索的缓存：敌人 instance id
var _reach_serial := -1
var _reach_from := -1.0    # 该刀的判定窗口起点
var _reach_to := -1.0      # 该刀的判定窗口终点
var _reach_alt := {}       # 该刀的可达拦截点（搜一次，全刀复用，空=用原方案）
var _return_left := 0.0
var _lock_key := []        # 锁定迎击签名 [eid, serial, win_from, win_to]
var _lock_P := Vector3.ZERO
var _lock_hilt := Vector3.ZERO
var _lock_axis_w := Vector3.ZERO
var _parry_committed := false
var _parry_hold := 0.0
var _shot_target_id := 0
var _plan_body_basis := Basis.IDENTITY

# 迎击/格挡统计（parry bench + HUD 诊断）：swings=敌人挥刀数、blocks=挡下、
# hits=被打中、strikes=规划出的主动迎击、fallback=退回「架住等它来」次数
var parry_stats := {"swings": 0, "blocks": 0, "hits": 0, "strikes": 0, "fallback": 0}
var _swing_seen := {}
var _last_strike := {}      # 最近一次迎击方案 {P, e, enemy, plan_ms, eta}
var _impact_slide := Vector3.ZERO
var _impact_elapsed := IMPACT_SLIDE_TIME
var parry_contact := {}     # on_block 接触帧数值（play_bench 定格截图用）

var _last_swing_before := Transform3D.IDENTITY
var _swing_prev_xf := Transform3D.IDENTITY
var _swing_cur_xf := Transform3D.IDENTITY
var _fp_shadows_off := false
var _fp_shadow_restore: Array = []


func _ready() -> void:
	rig = (rig_script if rig_script != null else Rig).new()
	rig.name = "Mech"
	rig.auto_step = false
	rig.terrain_blade_enabled = true
	rig.follow_platform_height = true
	rig.set_process(false)
	rig.scale = Vector3.ONE * Units.to_units(1.0)
	add_child(rig)
	rig.footstep.connect(_on_footstep)
	rig.landed.connect(_on_landed)
	_sync_params()
	rig.facing_override = true


func set_camera(c: GameCam) -> void:
	cam = c
	_sync_fp_shadows()


func _sync_fp_shadows() -> void:
	if rig == null or not is_instance_valid(rig):
		return
	var want_off := (cam != null and bool(cam.first_person))
	if want_off == _fp_shadows_off:
		return
	_fp_shadows_off = want_off
	if want_off:
		_fp_shadow_restore.clear()
		var stack: Array = [rig]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is GeometryInstance3D:
				var gi := n as GeometryInstance3D
				if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					_fp_shadow_restore.append([gi, int(gi.cast_shadow)])
					gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					gi.set_meta(&"turn_fp_shadow_suppressed", true)
	else:
		for entry in _fp_shadow_restore:
			var gi: Variant = entry[0]
			if gi != null and is_instance_valid(gi):
				var gi3 := gi as GeometryInstance3D
				gi3.cast_shadow = int(entry[1])
				if gi3.has_meta(&"turn_fp_shadow_suppressed"):
					gi3.remove_meta(&"turn_fp_shadow_suppressed")
		_fp_shadow_restore.clear()


func _sync_params() -> void:
	rig.jump_vel = P.jump_velocity()
	rig.grav = P.getf("jump.gravity")
	rig.takeoff_time = P.getf("jump.takeoff_time")
	rig.land_time = P.getf("jump.land_time")
	rig.dash_distance = P.getf("dash.distance")
	rig.dash_duration = P.getf("dash.duration")
	rig.dash_cd = P.getf("dash.cooldown")
	rig.accel_rate = P.getf("move.accel")
	rig.decel_rate = P.getf("move.decel")
	rig.air_accel_rate = P.getf("move.air_accel")
	rig.air_decel_rate = P.getf("move.air_decel")
	rig.move_speed = P.getf("move.speed")
	var t := {}
	for id in ["slash_fwd", "slash_left", "slash_right", "slash_back", "heavy", "spin"]:
		t[id] = {
			"duration": P.getf("attack.%s.duration" % id),
			"windup": P.getf("attack.%s.windup" % id),
			"active": P.attack_active(id),
			"recovery": P.getf("attack.%s.recovery" % id),
		}
	rig.set_timings(t)
	_sync_fp_shadows()


func current_velocity() -> Vector3:
	if zero_g_mode:
		return zero_g_velocity
	var local_h := Vector3.ZERO
	var local_y := 0.0
	if rig != null:
		var vh: Variant = rig.get("_vel_h")
		if vh is Vector3:
			local_h = vh as Vector3
		if String(rig.jump_state) == "AIR":
			local_y = float(rig.vertical_velocity)
	if riding_car != null and is_instance_valid(riding_car):
		var car_v: Vector3 = riding_car.world_velocity if "world_velocity" in riding_car else frame_velocity
		return car_v + local_h + block_push + Vector3(0.0, local_y, 0.0)
	if frame_velocity.length_squared() > 0.0001:
		return frame_velocity + local_h + block_push + Vector3(0.0, local_y, 0.0)
	var an := local_h + block_push + Vector3(0.0, local_y, 0.0)
	if an.length_squared() > 0.0001:
		return an
	return measured_velocity


func _refresh_measured_velocity(dt: float) -> void:
	if zero_g_mode:
		measured_velocity = zero_g_velocity
		return
	var local_h := Vector3.ZERO
	var local_y := 0.0
	if rig != null:
		var vh: Variant = rig.get("_vel_h")
		if vh is Vector3:
			local_h = vh as Vector3
		if String(rig.jump_state) == "AIR":
			local_y = float(rig.vertical_velocity)
	if riding_car != null and is_instance_valid(riding_car):
		var car_v: Vector3 = riding_car.world_velocity if "world_velocity" in riding_car else frame_velocity
		measured_velocity = car_v + local_h + block_push + Vector3(0.0, local_y, 0.0)
		return
	if frame_velocity.length_squared() > 0.0001:
		measured_velocity = frame_velocity + local_h + block_push + Vector3(0.0, local_y, 0.0)
		return
	var an := local_h + block_push + Vector3(0.0, local_y, 0.0)
	if an.length_squared() > 0.0001:
		measured_velocity = an
	elif dt > 0.0001 and _has_prev_rig_pos:
		measured_velocity = (rig.global_position - _prev_rig_pos) / dt
	else:
		measured_velocity = Vector3.ZERO


func step(dt: float, arena: Dictionary, p_enemies: Array = []) -> void:
	enemies = p_enemies
	sim_tick += 1
	sim_time_s += dt
	_last_step_dt = dt
	_sync_params()
	step_blade_frame_xf = Transform3D.IDENTITY
	step_body_frame_xf = Transform3D.IDENTITY
	if not alive:
		measured_velocity = Vector3.ZERO
		return
	_refresh_measured_velocity(dt)
	_prev_rig_pos = rig.global_position
	_has_prev_rig_pos = true
	blade_terrain.begin_player_step(rig)
	parry_timer = maxf(0.0, parry_timer - dt)
	parry_cd = maxf(0.0, parry_cd - dt)
	_step_spin_drain(dt)
	hurt_flash = maxf(0.0, hurt_flash - dt)
	invuln = maxf(0.0, invuln - dt)
	jump_buffer_dt = 0.0 if input_locked else maxf(0.0, jump_buffer_dt - dt)
	if zero_g_mode:
		_step_zero_g(dt, arena)
		return

	var mv := Vector2.ZERO if input_locked else B.move_vector()
	var cam_yaw: float = cam.yaw if cam != null else rig.heading
	var fwd := Vector3(-sin(cam_yaw), 0, -cos(cam_yaw))
	var right := Vector3(cos(cam_yaw), 0, -sin(cam_yaw))
	var dir := Vector3.ZERO if input_locked else (right * mv.x + fwd * (-mv.y))

	# 单一移动速度：没有走/跑/冲刺分层，也没有持续移动自动提速。
	if dir.length() > 0.15:
		rig.move_command = dir.normalized() * P.getf("move.speed")
	else:
		rig.move_command = Vector3.ZERO

	# 朝向：相机前方 or 移动方向（input_locked 时保持当前朝向不被鼠标/相机覆盖）
	if input_locked:
		rig.facing_override = true
	elif P.gets("move.facing_mode") == "camera":
		rig.facing_override = true
		rig.facing_heading = cam_yaw
	else:
		rig.facing_override = dir.length() > 0.15

	# ---------------- 输入
	# 跳跃：输入缓冲 + 二段跳 + 落地宽容
	if rig.jump_state == "GROUND":
		air_jumps = 0
		air_dashes = 0
		coyote_left = P.getf("jump.coyote_time")
	else:
		coyote_left = maxf(0.0, coyote_left - dt)
	if not input_locked and B.just("jump"):
		jump_buffer_dt = P.getf("jump.buffer_time")
		if P.getb("jump.double_jump") and rig.jump_state == "AIR" and air_jumps < 1:
			air_jumps += 1
			rig.vertical_velocity = P.jump_velocity()
			rig.jump_state = "AIR"
			rig.jump_t = 0.0
			Snd.play_at("jump", rig.global_position, {"gain": 0.9, "rate": 1.12, "prio": 3})
			jump_buffer_dt = 0.0
	if not input_locked and jump_buffer_dt > 0.0 and (rig.jump_state == "GROUND"
			or (rig.jump_state == "LANDING" and rig.jump_t <= coyote_left)):
		rig.jump_vel = P.jump_velocity()
		rig.request_jump()
		Snd.play_at("jump", rig.global_position, {"gain": 0.8, "prio": 3})
		jump_buffer_dt = 0.0
	if not input_locked and B.just("dash"):
		# Shift = 沿当前移动输入方向冲刺（含前/后/左/右）；无输入默认朝前
		# 滞空冲刺次数受限（dash.air_max，默认 1 次），落地或重开清零
		var airborne: bool = rig.jump_state == "AIR" or rig.jump_state == "TAKEOFF"
		if not airborne or air_dashes < P.geti("dash.air_max"):
			var dash_before: float = rig.dash_time
			rig.request_dash(rig.global_transform.basis.inverse() * dir)
			if rig.dash_time > dash_before:
				Snd.play_at("dash", rig.global_position, {"gain": 0.8, "prio": 3})
				if airborne:
					air_dashes += 1
	if not input_locked:
		if B.just("parry"):
			_begin_parry()
		if B.just("attack_light"):
			_attack_from_input(mv)
		_handle_spin_input()

	# 先把乘坐车体的玩家搬运到本帧车体参考系，再做弹反拦截规划与跟踪刷新，
	# 保证 rig.global_position / heading / weapon_xf 与车顶敌人及本帧弹道完全同步。
	var sweep_start_pos: Vector3 = rig.position
	var carried_pre := false
	if riding_car != null and is_instance_valid(riding_car) and String(rig.jump_state) != "AIR":
		_pre_carry_on_car(riding_car)
		carried_pre = true
		_refresh_measured_velocity(dt)

	# 举刀 / 架招：点按一次仅拦截当前锁定目标；期间可按最新轨迹微调，但成功或超时即收刀结束。
	if _parry_committed:
		rig.guard = 0.0
		if _intercept_kind == "shot":
			_refresh_shot_intercept(dt)
		var pwin := SimPlayerCore.step_parry_committed_window(
			rig.strike_active(), rig._swing_path.done if rig.strike_active() else true,
			rig.blade_path_active(), rig._blade_path.done if rig.blade_path_active() else true,
			_parry_hold, dt)
		_parry_hold = float(pwin["parry_hold"])
		var still_running := bool(pwin["still_running"])
		if not still_running:
			_intercept_on = false
			_intercept_kind = ""
			_parry_committed = false
			_parry_hold = 0.0
			parry_timer = 0.0
			_shot_target_id = 0
			_return_left = maxf(P.getf("parry.pose_time"), 0.12)
			rig.plan_blade_return(_return_left)
	elif _return_left > 0.0:
		rig.guard = 0.0
		_return_left -= dt
		if parry_timer > 0.0 and P.getb("parry.auto_aim"):
			_plan_intercept(dt, enemies)
		if _parry_committed:
			_return_left = 0.0
		elif _return_left <= 0.0:
			_end_intercept()
	elif parry_timer > 0.0:
		_return_left = 0.0
		if P.getb("parry.auto_aim"):
			rig.guard = 0.0
			_plan_intercept(dt, enemies)
		else:
			rig.guard = 1.0
	else:
		rig.guard = 0.0
	if P.getf("dash.invuln") > 0.0 and rig.dash_time > 0.0:
		invuln = maxf(invuln, P.getf("dash.invuln"))

	# ---------------- 推进（记录刀的扫掠）
	var body_start_pos: Vector3 = rig.global_position
	_last_swing_before = rig.weapon_xf
	var prev_y := _prev_step_y
	if absf(rig.position.y - prev_y) > 8.0 or carried_pre:
		prev_y = rig.position.y
	var sample := _sample_platform(arena, prev_y)
	var ph: float = float(sample["h"])
	var best_plat: Dictionary = sample["plat"]
	var best_car: Node3D = best_plat.get("car", null)
	var abyss_r: float = float(arena.get("abyss_platform_r", 0.0))
	var over_abyss := abyss_r > 0.1 and Vector2(rig.position.x, rig.position.z).length() > abyss_r + 0.55
	var plats_v: Variant = arena.get("platforms", [])
	var has_platforms := (plats_v is Array and not (plats_v as Array).is_empty()) or abyss_r > 0.1
	if has_platforms:
		if ph > 0.01:
			_last_platform = ph
			_platform_grace = 0.06 if best_car != null else 0.16
			rig.ground_height = ph
		elif _platform_grace > 0.0 and rig.jump_state == "GROUND" and not over_abyss:
			# 刚走出箱沿：给缓冲，避免“一只脚还在台沿”就被判掉下去
			_platform_grace = maxf(0.0, _platform_grace - dt)
			rig.ground_height = _last_platform
		elif over_abyss:
			_platform_grace = 0.0
			rig.ground_height = float(arena.get("abyss_floor_y", -80.0))
		else:
			_platform_grace = 0.0
			rig.ground_height = 0.0
	var prev_pos: Vector3 = rig.position
	rig.advance(dt)
	_sync_spin_drain()
	# Swept deck catch ONLY when genuinely descending and feet have reached/crossed deck top (never mid-air flyby above deck).
	if String(rig.jump_state) == "AIR" and rig.vertical_velocity <= 0.0:
		var caught: Dictionary = _catch_swept_car(arena, prev_pos, rig.position)
		if caught.has("car") and (best_car == null or float(caught["h"]) >= ph):
			ph = float(caught["h"])
			best_plat = caught["plat"]
			best_car = best_plat.get("car", null)
			rig.position.y = ph
			rig.vertical_velocity = 0.0
			rig.jump_state = "LANDING"
			rig.jump_t = 0.0
	elif best_car != null and String(rig.jump_state) == "AIR" and rig.vertical_velocity <= 0.0 and rig.position.y <= ph + 0.005 and rig.position.y >= ph - 1.15:
		rig.position.y = ph
		rig.vertical_velocity = 0.0
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
	_apply_galilean_frame(dt, carried_pre, ph, best_plat, best_car)
	_refresh_measured_velocity(dt)
	_resolve_car_sides(arena)
	_resolve_building_boxes(arena, sweep_start_pos)
	_prev_step_y = rig.position.y
	# 格挡击退：被架住的那一刀把人推开
	if block_push.length_squared() > 0.0001:
		rig.position += block_push * dt
		block_push *= exp(-7.0 * dt)
		if block_push.length() < 0.05:
			block_push = Vector3.ZERO
	step_impact(dt, arena)
	if _resolve_enemy_bodies(body_start_pos, enemies, false, dt):
		_resolve_car_sides(arena)
		_resolve_building_boxes(arena, sweep_start_pos)
		_prev_step_y = rig.position.y
	_swing_prev_xf = _last_swing_before
	_swing_cur_xf = rig.weapon_xf

	# 挥剑风声：判定窗口打开的那一帧起风
	var in_win: bool = rig.in_hit_window()
	if in_win and not _was_in_window:
		var heavy: bool = rig.attack_name in ["HEAVY", "SPIN"]
		var blade: Vector3 = rig.weapon_xf * Vector3(0, 1.4, 0)
		Snd.play_at("swing_heavy" if heavy else "swing_light", blade,
			{"gain": 1.0 if heavy else 0.85})
	_was_in_window = in_win
	_clamp_to_arena(arena)


func _now_ms() -> int:
	return int(round(sim_time_s * 1000.0)) if det_mode else Time.get_ticks_msec()


func _enemy_key(enemy_obj, erig) -> int:
	if det_mode and enemy_obj != null:
		var s: Variant = enemy_obj.get("slot_idx")
		if s != null and int(s) >= 0:
			return int(s) + 1
	return erig.get_instance_id() if erig != null else (enemy_obj.get_instance_id() if enemy_obj != null else 0)


## 弹反拦截规划：找出最紧迫的威胁，把刀按规划好的路径送过去。
##
## 近战走 InterceptS.melee_threat（读敌人这一刀未来几帧的刀位姿），
## 远程走 InterceptS.projectile_threat（箭/刀气直线外推），两者共用同一套落点算法。
func _plan_intercept(dt: float, enemies: Array) -> void:
	var _plan_t0 := 0 if det_mode else Time.get_ticks_usec()
	var lead := P.getf("parry.plan_lead")
	var margin := P.getf("parry.intercept_margin")
	var best := {}
	# ---- 近战：读它的出剑轨迹
	if P.getb("parry.melee_block"):
		for e in enemies:
			if e == null or not is_instance_valid(e) or not e.alive:
				continue
			if e.has_method("sync_deck_frame"):
				e.sync_deck_frame()
			var e_key := _enemy_key(e, e)
			var serial := int(e.get("swung_serial")) if e.get("swung_serial") != null else -1
			if serial >= 0 and int(_swing_seen.get(e_key, -1)) != serial:
				_swing_seen[e_key] = serial
				parry_stats["swings"] += 1
			var _t0 := 0 if det_mode else Time.get_ticks_usec()
			var t: Dictionary = InterceptS.melee_threat(self, e, margin)
			if not det_mode:
				parry_stats["ms_threat"] = maxf(float(parry_stats.get("ms_threat", 0.0)),
					(Time.get_ticks_usec() - _t0) / 1000.0)
			parry_stats["n_threat"] = int(parry_stats.get("n_threat", 0)) + 1
			if not bool(t.get("ok", false)):
				continue
			if float(t["eta"]) > lead:
				continue
			if best.is_empty() or float(t["eta"]) < float(best["eta"]) - 0.02:
				best = t
	# ---- 远程：箭 / 刀气 / 手里剑 / 哨卫光束
	var shot_lead := maxf(lead, 1.05)
	if projectiles != null:
		for it in projectiles.items:
			if not bool(it["alive"]) or String(it["owner"]) != "enemy" or bool(it["spent"]):
				continue
			var t2: Dictionary = InterceptS.projectile_threat(self, it,
				P.getf("parry.radius"), P.getf("parry.plan_speed"), P.getf("parry.arc_deg"), shot_lead)
			if not bool(t2.get("ok", false)):
				continue
			if float(t2["eta"]) > shot_lead:
				continue
			if best.is_empty() or float(t2["eta"]) < float(best["eta"]) - 0.02:
				best = t2
	if best.is_empty():
		_plan_idle += dt
		_plan_left -= dt
		return
	_plan_idle = 0.0
	var point: Vector3 = best["point"]
	var eta: float = float(best["eta"])
	# 躯干在世界里的朝向（机体 + 腰环）：身体还在转的时候，刀要跟着重新规划
	var body_yaw: float = rig.heading + rig.torso.rotation.y
	var turned: float = absf(wrapf(body_yaw - _plan_body_yaw, -PI, PI))
	# 本击签名：一刀只搜一次可达拦截点（连段里每一击窗口不同）。
	# 用 slot_idx / instance id + 判定窗口做键（纯整数比较，零分配）。
	var erig = null
	var _enemy_obj = null
	if String(best["kind"]) == "melee":
		_enemy_obj = best.get("enemy")
		if _enemy_obj != null and _enemy_obj.has_method("predict_weapon_xf"):
			erig = _enemy_obj
		elif _enemy_obj != null and _enemy_obj.has_method("get"):
			erig = _enemy_obj.get("rig")
	var eid := 0
	var cur_serial := -1
	var win_from := -1.0
	var win_to := -1.0
	if erig != null:
		eid = _enemy_key(_enemy_obj, erig)
		if _enemy_obj != null and _enemy_obj.get("swung_serial") != null:
			cur_serial = int(_enemy_obj.get("swung_serial"))
		var _wf = erig.get("attack_hit_from")
		var _wt = erig.get("attack_hit_to")
		win_from = float(_wf) if _wf != null else -1.0
		win_to = float(_wt) if _wt != null else -1.0
	var now_ms := _now_ms()
	# 陈旧方案归因清理：敌刀新一击/挥砍结束很久后 _last_strike 不再有效，
	# 后续格挡应记 kind=fallback 而不是挂在过期方案上。
	if not _last_strike.is_empty() \
			and (eid != 0 and eid != int(_last_strike.get("eid", 0)) \
				or (not rig.strike_active() and now_ms - int(_last_strike.get("plan_ms", 0)) > 900)):
		_last_strike = {}
	# 换了一击必须重新规划，哪怕接触点位置几乎没变（超过 1.5s 的旧锁自动过期，避免对象池敌人重生后同 serial 撞锁）。
	if String(best["kind"]) == "melee" and eid != 0 and _lock_key == [eid, cur_serial, win_from, win_to] \
			and now_ms - int(parry_stats.get("_plan_stamp", 0)) < 1500:
		return
	var new_strike := eid != 0 and (eid != _reach_enemy or cur_serial != _reach_serial \
		or not is_equal_approx(win_from, _reach_from) or not is_equal_approx(win_to, _reach_to))
	var cur_vel := current_velocity()
	var vel_changed := (cur_vel - _plan_vel).length() > 1.5
	var urgent_shot := String(best["kind"]) == "shot" and eta < 0.30
	# ================= 主动迎击（近战）=================
	# 单次格挡只规划一次轨迹、挥出一次刀，不中途反复重算。
	if String(best["kind"]) == "melee" and eta <= lead:
		if eta > 0.28 and parry_timer > 0.06:
			return
		rig.set_strike_speed(P.getf("parry.plan_speed"))
		var _f0 := 0 if det_mode else Time.get_ticks_usec()
		var strike: Dictionary = ActiveParry.find(self, best["enemy"], margin,
			P.getf("parry.torso_turn"), P.getf("parry.plan_speed"))
		if not det_mode:
			parry_stats["ms_find"] = maxf(float(parry_stats.get("ms_find", 0.0)),
				(Time.get_ticks_usec() - _f0) / 1000.0)
		if strike.has("contact"):
			var cand_contact: Dictionary = strike["contact"]
			cand_contact["t_need"] = float(strike.get("t_need", 0.0))
			cand_contact["e_sample"] = float(strike.get("e_sample", -1.0))
			var _p0 := 0 if det_mode else Time.get_ticks_usec()
			var res2: Dictionary = rig.plan_strike(cand_contact, strike["e_world"],
				float(strike["eta"]), 0.35, 0.55, strike.get("src"),
				strike.get("b_world", Vector3.ZERO))
			if not det_mode:
				parry_stats["ms_strike"] = maxf(float(parry_stats.get("ms_strike", 0.0)),
					(Time.get_ticks_usec() - _p0) / 1000.0)
			if not res2.is_empty():
				parry_stats["strikes"] += 1
				_last_strike = {"P": strike.get("P", point),
					"e": strike["e_world"], "enemy": best["enemy"],
					"eid": eid,
					"plan_ms": now_ms, "eta": float(strike["eta"])}
				var cd: float = cand_contact.get("dist", 0.0)
				if cd > 0.0:
					parry_stats["contact_d"] = parry_stats.get("contact_d", [])
					parry_stats["contact_d"].append(snappedf(cd, 0.01))
				var evd: Dictionary = strike.get("eval", {})
				parry_stats["rej_self"] = int(parry_stats.get("rej_self", 0)) + int(evd.get("self", 0))
				parry_stats["rej_joints"] = int(parry_stats.get("rej_joints", 0)) + int(evd.get("joints", 0))
				parry_stats["rej_reach"] = int(parry_stats.get("rej_reach", 0)) + int(evd.get("reach", 0))
				parry_stats["rej_spin"] = int(parry_stats.get("rej_spin", 0)) + int(evd.get("spin", 0))
				_reach_enemy = eid
				_reach_serial = cur_serial
				_reach_from = win_from
				_reach_to = win_to
				_reach_alt = {}
				_lock_key = [eid, cur_serial, win_from, win_to]
				_lock_P = strike.get("P", point)
				_lock_hilt = cand_contact["hilt"]
				_lock_axis_w = strike.get("axis_w", cand_contact.get("axis_w", Vector3.ZERO))
				_intercept_on = true
				_intercept_kind = "melee"
				_parry_committed = true
				_parry_hold = 0.0
				parry_timer = 0.0
				_plan_point = point
				_plan_body_yaw = body_yaw
				_plan_vel = cur_vel
				_plan_left = float(res2.get("dur", 0.12))
				parry_stats["_plan_stamp"] = now_ms
				return
			# plan_strike 自身失败（世界→局部退化）也走 fallback
			parry_stats["fallback"] += 1
		else:
			var gk := "gate_" + String(strike.get("gate", "?"))
			parry_stats[gk] = int(parry_stats.get(gk, 0)) + 1
			var ev2: Dictionary = strike.get("eval", strike)
			parry_stats["rej_self"] = int(parry_stats.get("rej_self", 0)) + int(ev2.get("self", 0))
			parry_stats["rej_joints"] = int(parry_stats.get("rej_joints", 0)) + int(ev2.get("joints", 0))
			parry_stats["rej_reach"] = int(parry_stats.get("rej_reach", 0)) + int(ev2.get("reach", 0))
			parry_stats["rej_spin"] = int(parry_stats.get("rej_spin", 0)) + int(ev2.get("spin", 0))
			parry_stats["fallback"] += 1
	# 没有可行迎击候选 → 回退到旧的「架住等它来」并在 HUD 标注
	var _fb_kind := "melee_fallback" if String(best["kind"]) == "melee" else ""
	var dur := clampf(eta * 0.9, 0.05, 0.20)
	# 接触点够不到时（突进下劈等差离的招），在敌刀路径上换可达拦截点。
	# 搜索按「敌人 + 第几刀」缓存，一次出刀只搜一次：全帧搜索会拖垮帧率，
	# 而敌刀轨迹（predict 采样表）在整刀内不变，一个解可以一直用到刀走完。
	var plan_point := point
	var plan_axis: Vector3 = best["axis"]
	var plan_normal: Vector3 = best["normal"]
	var plan_eta := eta
	var is_shot := String(best["kind"]) == "shot"
	if is_shot:
		var shot_pose := _solve_best_shot_pose(best)
		plan_point = shot_pose["point"]
		plan_axis = shot_pose["axis"]
		plan_normal = shot_pose["normal"]
		plan_eta = float(shot_pose["eta"])
		var dur_shot := clampf(plan_eta * 0.45, 0.02, 0.085)
		var _ps := 0 if det_mode else Time.get_ticks_usec()
		var res_shot: Dictionary = rig.plan_blade_intercept(plan_point, plan_axis, plan_normal,
			1.0, dur_shot, P.getf("parry.plan_speed"), Vector3.ZERO, PI, true)
		if not det_mode:
			parry_stats["ms_planb"] = maxf(float(parry_stats.get("ms_planb", 0.0)),
				(Time.get_ticks_usec() - _ps) / 1000.0)
		if res_shot.is_empty():
			_plan_left = 0.0
			return
		_intercept_on = true
		_intercept_kind = "shot"
		_parry_committed = true
		_parry_hold = clampf(plan_eta + 0.26, 0.24, 1.05)
		parry_timer = 0.0
		_shot_target_id = int(best.get("shot_id", 0))
		_lock_axis_w = plan_axis.normalized()
		_plan_point = plan_point
		_plan_body_yaw = rig.heading
		_plan_body_basis = rig.global_basis.orthonormalized()
		_plan_vel = cur_vel
		_plan_left = float(res_shot.get("dur", dur_shot))
		parry_stats["_plan_stamp"] = now_ms
		return
	# 整条格挡路径墙钟预算：_find_reachable_intercept（8段×件×gap）+
	# plan_blade_intercept（IK）实测可达 140ms，是格挡卡顿主犯。
	var _r0 := 0 if det_mode else Time.get_ticks_usec()
	if rig.has_method("intercept_blade_segment") and eid != 0:
		if new_strike:
			_reach_enemy = eid
			_reach_serial = cur_serial
			_reach_from = win_from
			_reach_to = win_to
			if det_mode or (Time.get_ticks_usec() - _plan_t0) / 1000.0 <= 4.2:
				_reach_alt = _find_reachable_intercept(erig, best, P.getf("parry.torso_turn"))
			else:
				_reach_alt = {}
			if not det_mode:
				parry_stats["ms_reach"] = maxf(float(parry_stats.get("ms_reach", 0.0)),
					(Time.get_ticks_usec() - _r0) / 1000.0)
				if (Time.get_ticks_usec() - _r0) / 1000.0 > 4.0:
					parry_stats["gate_budget_reach"] = int(parry_stats.get("gate_budget_reach", 0)) + 1
		# 每次重规划都复核，缓存也要验：替换点只是「敌刀路径上有静态交点」
		# 远远不够 —— 换到机械臂够不到的点，表现就是格挡手被放到错误位置
		# （横斩举到头顶、上段劈垂到腰），刀明明举了却挡不住。
		if not _reach_alt.is_empty():
			# 只要求「机械臂够得着」：落点是否合适由 _find_reachable_intercept
			# 内部约束（判定窗、敌我之间、离原威胁点的距离）保证。
			var tt: float = P.getf("parry.torso_turn")
			var alt_miss: float = rig.blade_reach_miss(_reach_alt["point"], _reach_alt["axis"],
				best["normal"], tt)
			if alt_miss > 0.32:
				_reach_alt = {}
		# 缓存命中时也要每个重规划都用它，否则路径走完重新规划会退回原落点。
		if not _reach_alt.is_empty():
			plan_point = _reach_alt["point"]
			plan_axis = _reach_alt["axis"]
			plan_eta = float(_reach_alt["eta"])
	var dur2 := clampf(plan_eta * 0.65, 0.015, 0.10) if String(best["kind"]) == "melee" else clampf(plan_eta * 0.9, 0.02, 0.20)
	var _p1 := 0 if det_mode else Time.get_ticks_usec()
	var prefer_ax := _lock_axis_w if not new_strike else Vector3.ZERO
	var res: Dictionary = rig.plan_blade_intercept(plan_point, plan_axis, best["normal"],
		P.getf("parry.torso_turn"), dur2, P.getf("parry.plan_speed"), prefer_ax)
	if not det_mode:
		parry_stats["ms_planb"] = maxf(float(parry_stats.get("ms_planb", 0.0)),
			(Time.get_ticks_usec() - _p1) / 1000.0)
		if (Time.get_ticks_usec() - _p1) / 1000.0 > 6.0:
			parry_stats["gate_budget_planb"] = int(parry_stats.get("gate_budget_planb", 0)) + 1
	if res.is_empty():
		# 规划失败也要保持架着并立刻重试；否则刀停在上一帧的落点，
		# 会眼睁睁看着敌刀从旁边擦过去（_intercept_on 已是 true）。
		_plan_left = 0.0
		return
	_intercept_on = true
	_intercept_kind = _fb_kind if _fb_kind != "" else String(best["kind"])
	_parry_committed = true
	_parry_hold = clampf(plan_eta + 0.16, 0.20, 0.38)
	parry_timer = 0.0
	if eid != 0:
		_lock_key = [eid, cur_serial, win_from, win_to]
	if _lock_axis_w == Vector3.ZERO:
		_lock_axis_w = plan_axis.normalized()
	_plan_point = plan_point
	_plan_body_yaw = body_yaw
	_plan_vel = cur_vel
	_plan_left = float(res.get("dur", dur2))
	parry_stats["_plan_stamp"] = now_ms



## 在敌刀剩余预测路径上找「真碰撞可达」的拦截点（一次出刀算一次）。
##
## 格挡不是把刀架在接触点，而是挥刀砍向敌刀来路把它打歪。所以落点取
## 敌刀扫掠体与机械臂可达域的交集——时刻 × 刀身 disc × 刀轴联合搜索，
## 且只保留「敌刀砍到胶囊之前」的点。返回的候选必须比原落点的预测
## 段距明显更好才采用，否则返回空（调用方保持原方案，零回归）。
func _find_reachable_intercept(erig, best: Dictionary, torso_turn: float, t_start := -1.0) -> Dictionary:
	var _outer0 := 0 if det_mode else Time.get_ticks_usec()
	if erig == null or not erig.has_method("predict_weapon_xf"):
		return {}
	var hit_to: float = float(erig.get("attack_hit_to"))
	# 落点优先落在「判定窗内」：窗外的交叠不算格挡，刀架到窗外经过的
	# 位置，等窗口打开敌刀早已掠过去 → 看起来举刀了却没挡住。
	var hit_from: float = float(erig.get("attack_hit_from"))
	var t_elapsed: float = float(erig.get("attack_elapsed"))
	var t_now := t_start
	if t_now < 0.0:
		var strict := _find_reachable_intercept(erig, best, torso_turn,
			maxf(t_elapsed, hit_from))
		if not strict.is_empty() or hit_from <= t_elapsed + 0.001:
			return strict
		# 递归两遍=预算翻倍；非确定性模式下 strict 已耗时超 1.5ms 时不再放宽重搜
		if not det_mode and (Time.get_ticks_usec() - _outer0) / 1000.0 > 1.5:
			return {}
		# 窗内没有可达解（连段窗口极短）时才放宽到「从此刻起」。
		t_now = t_elapsed
	var eproxy: BladeProxy = erig.get("blade_proxy")
	if hit_to <= t_now or eproxy == null or eproxy.pieces.is_empty():
		return {}
	var out_dir: Vector3 = best["normal"]
	# Multi-cilindro del jugador: el contacto se estima contra las piezas
	# reales (requirement #2); la hoja enemiga se mide via BladeProxy (req #1).
	var parts: Array = TurnNativeBridge.get_hit_parts_entry(rig)["parts"] if rig.has_method("hit_parts") else []
	# 敌刀参与判定的轴区间：有 blade_span() 就用（duelist 的开刀扫掠段），
	# 否则取凸体代理自身的包围区间（arc sentinel）。
	var espan: Vector2 = erig.blade_span() if erig.has_method("blade_span") else eproxy.span
	# 敌刀全程刀位姿缓存 + 部件接触时刻（第一次有刀体碰到任一部件胶囊）。

	const STEPS := 8
	var det_steps := mini(STEPS, MAX_PLANB_STEPS) if det_mode else STEPS
	var dl := 0 if det_mode else (Time.get_ticks_usec() + 2500)    # 全程 2.5ms 硬顶：防止回退搜索造成单帧卡顿
	var e_times: Array = []
	var e_xfs: Array = []
	var e_segs: Array = []
	var e_contact := hit_to
	for i in det_steps + 1:
		if not det_mode and Time.get_ticks_usec() > dl:
			return {}
		var e: float = lerpf(t_now, hit_to, float(i) / float(det_steps))
		var xf: Transform3D = erig.predict_weapon_xf(e)
		e_times.append(e)
		e_xfs.append(xf)
		e_segs.append([xf * Vector3(0.0, espan.x, 0.0), xf * Vector3(0.0, espan.y, 0.0)])
		if i > 0 and e_contact >= hit_to:
			var es0: Vector3 = e_segs[i][0]
			var es1: Vector3 = e_segs[i][1]
			for part: Dictionary in parts:
				if _seg_seg_dist(es0, es1, part["a"], part["b"]) - float(part["r"]) <= 0.25:
					e_contact = e
					break

	if e_contact <= t_now + 0.02:
		return {}
	# 不回归的判据：原方案若静止姿态就能切进敌刀路径（gap≈0），一律不动。
	# 只有原方案静态不相交、而新候选静态真相交（gap≈0）时才替换。
	var orig_gap := _predicted_gap(rig, best["point"], best["axis"], out_dir,
		torso_turn, e_xfs, e_segs, eproxy, espan)
	# 与剑挡剑同口径：凸体表面间隙 ≤ 0.04 才算真正切进敌刀扫掠体。
	const CLASH_GAP := 0.04
	if orig_gap <= CLASH_GAP:
		return {}
	var best_gap := CLASH_GAP
	# 由上到下（时间升序）找第一个可行解就返回：越早拦越安全，也省算力。
	# 落点离胸口超过 ~2.7u（刀柄可达 + 整条刀长）时直接跳过，不做完整求解。
	var chest: Vector3 = rig.global_position + Vector3(0, 2.2, 0)
	# ── 优先：落点不动，只改刀轴 ──
	# 手要留在「敌刀真正威胁身体的位置」，只把刀转成横切来路。这样既挡得住，
	# 又不会出现「横斩把手举到头顶 / 上劈把刀垂到腰」这种明显错误的位置。
	var pick := {}
	var pick_miss := 1e9
	var base_pt: Vector3 = best["point"]
	var base_reach: float = rig.blade_reach_miss(base_pt, best["axis"], out_dir, torso_turn)
	var max_shift: float = 1.80 if base_reach > 0.30 else 0.90
	var base_axes: Array = [best["axis"]]
	if erig.has_method("predict_weapon_xf"):
		var b_ax0: Vector3 = ((e_xfs[0] as Transform3D).basis * Vector3(0, 1, 0)).normalized()
		var p_ax0: Vector3 = b_ax0.cross(out_dir)
		if p_ax0.length_squared() > 0.01:
			base_axes.append(p_ax0.normalized())
	base_axes.append_array([Vector3.UP, Vector3.FORWARD, Vector3.RIGHT])
	var reach_evals := 0
	var outer_axes_checked := 0
	for ax0 in base_axes:
		if not det_mode and Time.get_ticks_usec() > dl:
			return {}
		if ax0.length_squared() < 0.01:
			continue
		if det_mode:
			if outer_axes_checked >= MAX_OUTER_CANDIDATES or reach_evals >= MAX_REACH_EVALS:
				break
			outer_axes_checked += 1
			reach_evals += 1
		if _predicted_gap(rig, base_pt, ax0, out_dir, torso_turn, e_xfs, e_segs,
				eproxy, espan) > CLASH_GAP:
			continue
		var m0: float = rig.blade_reach_miss(base_pt, ax0, out_dir, torso_turn)
		if m0 <= 0.32 and m0 < pick_miss:
			pick_miss = m0
			pick = {"point": base_pt, "axis": ax0, "eta": maxf(float(best.get("eta", 0.05)), 0.04)}
	if not pick.is_empty():
		return pick
	pick_miss = 1e9
	const CANDIDATE_RANGE := 2.9
	# 贴脸点不许要：落在身体周围 1.45u 以内的话，刀放过去也来不及、
	# 而且会被身体自身挡住，表现就是「举起来了但没挡住」。
	const MIN_CANDIDATE_GAP := 1.45
	var cand_pts: Array = eproxy.sample_points(0.05)
	var best_cand := {}
	var best_cand_gap := orig_gap
	var planb_steps := 0
	for i in e_times.size():
		var e: float = e_times[i]
		if e >= e_contact:
			continue
		var xf: Transform3D = e_xfs[i]
		# 凸体顶点抽稀采样：逐帧全枚举会卡顿；抽稀后仍能覆盖整条刀身。
		for pi in range(0, cand_pts.size(), 8):
			if not det_mode and Time.get_ticks_usec() > dl:
				return best_cand
			var pt: Vector3 = xf * (cand_pts[pi] as Vector3)
			var chest_gap := pt.distance_to(chest)
			if chest_gap > CANDIDATE_RANGE or chest_gap < MIN_CANDIDATE_GAP:
				continue
			# 必须在我和敌人之间：跑到敌人身后（或超出敌我距离）的点
			# 看起来就是「手放到错误位置」，而且根本拦不到朝我来的刀。
			var mine_flat: Vector3 = (pt - rig.global_position).slide(Vector3.UP)
			var to_enemy_flat: Vector3 = (erig.global_position - rig.global_position).slide(Vector3.UP)
			if mine_flat.length() > to_enemy_flat.length() - 0.20:
				continue
			# 局部范围约束：原落点本来就够得到时只许微调（手不许乱跑）；
			# 原落点够不到时才放开半径去找真正可达的交点。
			if pt.distance_to(best["point"]) > max_shift:
				continue
			if det_mode:
				if planb_steps >= MAX_PLANB_STEPS or reach_evals >= MAX_REACH_EVALS:
					return best_cand
				planb_steps += 1
			# 刀尖前指 / 横切来路摆前面：这是拦预接触路径最有效的两个姿态
			var daxes: Array = []
			var jab: Vector3 = pt - chest
			if jab.length_squared() > 0.01:
				daxes.append(jab.normalized())
				var step_t: float = minf(e + 0.016, hit_to)
				var xf2: Transform3D = erig.predict_weapon_xf(step_t)
				var motion: Vector3 = xf2 * Vector3(0, 1.2, 0) - xf * Vector3(0, 1.2, 0)
				if motion.length_squared() > 0.0001:
					var chop: Vector3 = motion.normalized().cross(jab.normalized())
					if chop.length_squared() > 0.01:
						daxes.append(chop.normalized())
			daxes.append(best["axis"])
			var b_ax: Vector3 = (xf.basis * Vector3(0, 1, 0)).normalized()
			if jab.length_squared() > 0.01:
				var p_ax: Vector3 = b_ax.cross(jab.normalized())
				if p_ax.length_squared() > 0.01:
					daxes.append(p_ax.normalized())
			if daxes.is_empty():
				daxes.append(Vector3.UP)
			for ax in daxes:
				if not det_mode and Time.get_ticks_usec() > dl:
					return best_cand
				if ax.length_squared() < 0.01:
					continue
				if det_mode:
					if reach_evals >= MAX_REACH_EVALS:
						return best_cand
					reach_evals += 1
				var gap := _predicted_gap(rig, pt, ax, out_dir, torso_turn,
					e_xfs, e_segs, eproxy, espan)
				if gap < best_cand_gap:
					best_cand_gap = gap
					best_cand = {"point": pt, "axis": ax, "eta": clampf(e - t_now, 0.04, 0.20)}
				if gap < best_gap:
					# 兜底路径：沿敌刀路径取最早可达的交点（改刀轴失败的极端情况）
					return best_cand
	return best_cand


## 预测「刀架在该落点后，敌刀全程扫过来」的最小真实间隙。
## 先按刀轴线段距离粗筛（凸体半径上界），过关的候选再用凸体最短距离
## 精确度量——「架在那里都碰不到」才算挡不住，避免线模型把格挡判死。
func _predicted_gap(rig, point: Vector3, axis: Vector3, face: Vector3,
		torso_turn: float, e_xfs: Array, e_segs: Array,
		eproxy: BladeProxy, espan: Vector2) -> float:
	var res: Dictionary = rig.intercept_blade_xf(point, axis, face, torso_turn)
	if res.is_empty():
		return 1e9
	var wx: Transform3D = res["xf"]
	var ospan: Vector2 = rig.blade_span()
	var seg0: Vector3 = wx * Vector3(0.0, ospan.x, 0.0)
	var seg1: Vector3 = wx * Vector3(0.0, ospan.y, 0.0)
	# 粗筛：刀轴线段最小距离超过包络上界就肯定交不上
	const PRUNE := 0.55
	var min_axis := 1e9
	for k in e_segs.size():
		min_axis = minf(min_axis, _seg_seg_dist(seg0, seg1, e_segs[k][0], e_segs[k][1]))
	if min_axis > PRUNE:
		return min_axis
	var own: BladeProxy = rig.blade_proxy
	if own == null or own.pieces.is_empty():
		return min_axis
	var gap := 1e9
	var x_step := 2 if e_xfs.size() > 6 else 1
	for xi in range(0, e_xfs.size(), x_step):
		var g := BladeProxy.closest_gap(wx, own, e_xfs[xi], eproxy, ospan, espan)
		gap = minf(gap, float(g["gap"]))
		if gap <= 0.02:
			break
	return gap


static func _pt_seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
	return (p - (a + ab * t)).length()


## 两线段最短距离（Ericson, Real-Time Collision Detection）
static func _seg_seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 0.000001 and e <= 0.000001:
		return r.length()
	if a <= 0.000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 0.000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > 0.000001 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()


func _solve_best_shot_pose(best: Dictionary) -> Dictionary:
	var ray_pos: Vector3 = best.get("ray_pos", best["point"])
	var ray_vel: Vector3 = best.get("ray_vel", Vector3.ZERO)
	var sp := ray_vel.length()
	if sp < 0.2 or not rig.has_method("intercept_blade_segment"):
		return {
			"point": best["point"], "axis": best["axis"],
			"normal": best["normal"], "eta": float(best["eta"]), "ray_dist": 0.0,
		}
	var vdir := ray_vel / sp
	var body_up: Vector3 = best.get("body_up", Vector3.UP)
	var chest: Vector3 = best.get("chest", rig.global_position + body_up * 2.15)
	var r0 := ray_pos - chest
	var dist := r0.length()
	var s_cpa := maxf(-r0.dot(vdir), 0.0)
	var clear_r := 0.85 if dist > 1.05 else maxf(dist - 0.35, 0.25)
	var ray_start := ray_pos
	var ray_end := ray_pos + vdir * maxf(s_cpa - clear_r, 0.0)
	var best_score := 1e9
	var best_out := {
		"point": best["point"], "axis": best["axis"],
		"normal": best["normal"], "eta": float(best["eta"]), "ray_dist": 1e9,
	}
	var has_fast_solve: bool = rig.has_method("_solve_intercept") and rig.has_method("_torso_transform")
	var fast_span: Vector2 = rig.blade_span() if has_fast_solve else Vector2.ZERO
	var fast_spin_xf: Transform3D = rig.weapon_spin.transform if (has_fast_solve and rig.get("weapon_spin") != null) else Transform3D.IDENTITY
	var fast_torso_rx: float = float(rig.torso.rotation.x) if (has_fast_solve and rig.get("torso") != null) else 0.0
	var fast_torso_rz: float = float(rig.torso.rotation.z) if (has_fast_solve and rig.get("torso") != null) else 0.0
	for d_raw in [1.95, 1.65, 1.40]:
		var d_target := clampf(float(d_raw), 0.65, maxf(dist, 0.65))
		var bq := r0.dot(vdir)
		var cq := dist * dist - d_target * d_target
		var disc := bq * bq - cq
		var s := 0.0
		if dist <= d_target:
			s = clampf(-bq, 0.0, 2.0 * sp)
		elif disc >= 0.0:
			s = maxf(-bq - sqrt(disc), 0.0)
		else:
			s = maxf(-bq, 0.0)
		var cand_pt := ray_pos + vdir * s
		var cand_eta := s / sp
		var od := cand_pt - chest
		var cand_nrm := od.normalized() if od.length_squared() > 1e-4 else -vdir
		var base_ax := ray_vel.cross(cand_nrm)
		if base_ax.length_squared() < 0.05:
			base_ax = cand_nrm.cross(body_up)
			if base_ax.length_squared() < 0.05:
				base_ax = cand_nrm.cross(Vector3.RIGHT)
			if base_ax.length_squared() < 0.05:
				base_ax = Vector3.RIGHT
		base_ax = base_ax.normalized()
		var perp_ax := cand_nrm.cross(base_ax)
		if perp_ax.length_squared() < 0.01:
			perp_ax = base_ax.rotated(cand_nrm, PI * 0.5)
		perp_ax = perp_ax.normalized()
		var cand_axes: Array[Vector3] = [
			base_ax,
			(base_ax + perp_ax).normalized(),
			(base_ax - perp_ax).normalized(),
			perp_ax,
			(base_ax + cand_nrm * 0.85).normalized(),
			(-base_ax + cand_nrm * 0.85).normalized(),
			(perp_ax + cand_nrm * 0.85).normalized(),
			(-perp_ax + cand_nrm * 0.85).normalized(),
		]
		for ai in cand_axes.size():
			if ai == 4 and float(best_out["ray_dist"]) <= 0.04:
				break
			var cand_ax: Vector3 = cand_axes[ai]
			var seg0 := Vector3.ZERO
			var seg1 := Vector3.ZERO
			var miss := 0.0
			if has_fast_solve:
				var sol: Dictionary = rig._solve_intercept(cand_pt, cand_ax, cand_nrm, 1.0, -1.0, Vector3.ZERO, PI)
				if sol.is_empty():
					continue
				var target_torso: Transform3D = rig._torso_transform(Vector3(fast_torso_rx, float(sol["yaw"]), fast_torso_rz))
				var wx: Transform3D = target_torso * Transform3D(sol["basis"], sol["hilt"]) * fast_spin_xf
				seg0 = wx * Vector3(0.0, fast_span.x, 0.0)
				seg1 = wx * Vector3(0.0, fast_span.y, 0.0)
				miss = float(sol["miss"])
			else:
				var seg: Array = rig.intercept_blade_segment(cand_pt, cand_ax, cand_nrm, 1.0, PI)
				if seg.is_empty():
					continue
				seg0 = seg[0]
				seg1 = seg[1]
				miss = rig.blade_reach_miss(cand_pt, cand_ax, cand_nrm, 1.0, PI)
			var ray_d := _seg_seg_dist(seg0, seg1, ray_start, ray_end)
			var score := ray_d * 4.0 + miss * 0.25 + (0.04 if ai >= 4 else 0.0)
			if score < best_score:
				best_score = score
				best_out = {
					"point": cand_pt, "axis": cand_ax, "normal": cand_nrm,
					"eta": cand_eta, "ray_dist": ray_d,
				}
		if float(best_out["ray_dist"]) <= 0.02 and best_score <= 0.12:
			break
	return best_out


func _refresh_shot_intercept(_dt: float) -> void:
	if projectiles == null or not P.getb("parry.auto_aim"):
		return
	var shot_lead := maxf(P.getf("parry.plan_lead"), 1.05)
	var reach := P.getf("parry.radius")
	var blade_sp := P.getf("parry.plan_speed")
	var arc_deg := P.getf("parry.arc_deg")
	if _shot_target_id <= 0:
		return
	var found := false
	var target_it: Dictionary = {}
	var t := {}
	for it in projectiles.items:
		if int(it.get("id", 0)) == _shot_target_id and bool(it["alive"]) \
				and String(it["owner"]) == "enemy" and not bool(it["spent"]):
			found = true
			target_it = it
			t = InterceptS.projectile_threat(self, it, reach, blade_sp, arc_deg, shot_lead)
			break
	if not found:
		_shot_target_id = 0
		_parry_hold = minf(_parry_hold, 0.04)
		return
	var cur_vel := current_velocity()
	if not bool(t.get("ok", false)) or float(t.get("eta", 1e9)) > shot_lead:
		var p_pos: Vector3 = target_it["pos"]
		if not step_blade_frame_xf.is_equal_approx(Transform3D.IDENTITY):
			p_pos = step_blade_frame_xf * p_pos
		var p_vel: Vector3 = target_it["vel"]
		var chest_p: Vector3 = rig.global_position + Vector3.UP * 2.15
		if (p_vel - cur_vel).dot(chest_p - p_pos) <= 0.0:
			_shot_target_id = 0
			_parry_hold = minf(_parry_hold, 0.08)
		else:
			_parry_hold = minf(_parry_hold, 0.26)
		return
	var point: Vector3 = t["point"]
	var eta: float = float(t["eta"])
	_parry_hold = clampf(eta + 0.26, 0.24, 1.05)
	var body_yaw: float = rig.heading
	var cur_basis: Basis = (rig.global_basis as Basis).orthonormalized()
	var basis_turned: bool = cur_basis.z.dot(_plan_body_basis.z) < 0.990 or cur_basis.y.dot(_plan_body_basis.y) < 0.990
	var vel_changed: bool = (cur_vel - _plan_vel).length() > 3.5
	var hard_replan: bool = absf(wrapf(body_yaw - _plan_body_yaw, -PI, PI)) > 0.16 \
		or basis_turned or vel_changed
	var need_replan := hard_replan
	var live_ray_d := -1.0
	if not need_replan and rig._blade_path.done and rig.weapon_xf != Transform3D.IDENTITY:
		var ray_pos: Vector3 = t.get("ray_pos", point)
		var ray_vel: Vector3 = t.get("ray_vel", Vector3.ZERO)
		var sp := ray_vel.length()
		if sp > 0.2:
			var span: Vector2 = rig.blade_span()
			var s0: Vector3 = rig.weapon_xf * Vector3(0.0, span.x, 0.0)
			var s1: Vector3 = rig.weapon_xf * Vector3(0.0, span.y, 0.0)
			var vdir := ray_vel / sp
			var chest: Vector3 = t.get("chest", rig.global_position + Vector3.UP * 2.15)
			var r0 := ray_pos - chest
			var dist := r0.length()
			var s_cpa := maxf(-r0.dot(vdir), 0.0)
			var clear_r := 0.85 if dist > 1.05 else maxf(dist - 0.35, 0.25)
			var ray_end := ray_pos + vdir * maxf(s_cpa - clear_r, 0.0)
			live_ray_d = _seg_seg_dist(s0, s1, ray_pos, ray_end)
			# 弹丸临门一脚时若刀身已挡住前方射线，不触发重规划把刀扯开
			if live_ray_d > 0.10:
				if dist < 1.8 and _seg_seg_dist(s0, s1, ray_pos, ray_pos + vdir * s_cpa) <= 0.14:
					need_replan = false
				else:
					need_replan = true
	if not need_replan:
		return
	var shot_pose := _solve_best_shot_pose(t)
	if not hard_replan and live_ray_d >= 0.0 and float(shot_pose.get("ray_dist", 1e9)) >= live_ray_d - 0.03:
		return
	var plan_point: Vector3 = shot_pose["point"]
	var plan_axis: Vector3 = shot_pose["axis"]
	var plan_normal: Vector3 = shot_pose["normal"]
	var plan_eta := float(shot_pose["eta"])
	var dur2 := clampf(plan_eta * 0.40, 0.02, 0.055)
	var res: Dictionary = rig.plan_blade_intercept(plan_point, plan_axis, plan_normal,
		1.0, dur2, blade_sp, Vector3.ZERO, PI, true)
	if not res.is_empty():
		_plan_point = plan_point
		_plan_body_yaw = body_yaw
		_plan_body_basis = cur_basis
		_plan_vel = cur_vel
		_plan_left = float(res.get("dur", dur2))
		_parry_hold = clampf(plan_eta + 0.24, 0.22, 1.05)


func _end_intercept() -> void:
	_intercept_on = false
	_intercept_kind = ""
	_parry_committed = false
	_parry_hold = 0.0
	_shot_target_id = 0
	_plan_left = 0.0
	_plan_idle = 999.0
	_return_left = 0.0
	rig.clear_blade_path()


func _finish_parry_on_success() -> void:
	_intercept_on = false
	_intercept_kind = ""
	_parry_committed = false
	_parry_hold = 0.0
	parry_timer = 0.0
	_shot_target_id = 0
	_plan_left = 0.0
	rig.guard = 0.0
	if rig.strike_active() or rig.blade_path_active():
		_return_left = maxf(P.getf("parry.pose_time"), 0.12)
		rig.plan_blade_return(_return_left)


## 格挡成功：免伤，但被这一刀推开
func on_block(push_dir: Vector3, speed: float) -> void:
	if not alive:
		return
	parry_stats["blocks"] += 1
	_capture_parry_contact()
	_finish_parry_on_success()
	var d := push_dir
	d.y = 0.0
	if d.length_squared() < 0.0001:
		d = -rig.global_transform.basis.z
	block_push = d.normalized() * maxf(speed, 0.0)


func on_projectile_parried(_it: Dictionary) -> void:
	if not alive:
		return
	parry_stats["blocks"] += 1
	_finish_parry_on_success()


func launch_impact(push_dir: Vector3, distance_meters: float) -> void:
	_impact_slide = push_dir.slide(Vector3.UP).normalized() * Units.to_units(distance_meters)
	_impact_elapsed = 0.0
	block_push = Vector3.ZERO


func step_impact(dt: float, arena: Dictionary) -> void:
	if _impact_elapsed >= IMPACT_SLIDE_TIME:
		return
	var previous := 1.0 - _impact_elapsed / IMPACT_SLIDE_TIME
	_impact_elapsed = minf(_impact_elapsed + dt, IMPACT_SLIDE_TIME)
	var remaining := 1.0 - _impact_elapsed / IMPACT_SLIDE_TIME
	var from: Vector3 = rig.global_position
	rig.global_position += _impact_slide * (previous * previous * previous - remaining * remaining * remaining)
	_clamp_to_arena(arena)
	rig.weapon_xf = rig.weapon_xf.translated(rig.global_position - from)


func begin_service_climb() -> void:
	_end_intercept()
	parry_timer = 0.0
	jump_buffer_dt = 0.0
	block_push = Vector3.ZERO
	blade_terrain.reset()
	if rig.has_method("begin_ladder_pose"):
		rig.begin_ladder_pose()


func step_service_climb(dt: float, at: Vector3, yaw: float, weight: float, attached: bool) -> void:
	invuln = maxf(0.0, invuln - dt)
	hurt_flash = maxf(0.0, hurt_flash - dt)
	parry_cd = maxf(0.0, parry_cd - dt)
	measured_velocity = (at - _prev_rig_pos) / maxf(dt, 0.0001)
	if rig.has_method("step_ladder_pose"):
		rig.step_ladder_pose(dt, at, yaw, weight, attached)
	_prev_rig_pos = at


func sync_opening_handoff() -> void:
	_prev_rig_pos = rig.global_position
	_has_prev_rig_pos = true
	measured_velocity = Vector3.ZERO
	rig.weapon_prev_xf = rig.weapon_xf


## 接触帧数值：我方刀轴 a、敌刀轴 b、出刃向 e、速度 v、以及和预测接触
## 点/时刻的偏差。play_bench 用它定格截图 + 打日志。
func _swing_phase() -> String:
	if not rig.strike_active():
		return "idle"
	return ["approach", "strike", "recover"][rig._swing_path.phase()]


func _capture_parry_contact() -> void:
	var enemy = _last_strike.get("enemy")
	if enemy == null or not is_instance_valid(enemy):
		# fallback/旧路径格挡也记录（kind=fallback，无计划可对照）
		for e in enemies:
			if e != null and is_instance_valid(e) and e.get("alive") \
					and ActiveParry.strike_source(e) != null:
				enemy = e
				break
	if enemy == null or not is_instance_valid(enemy):
		return
	var src = ActiveParry.strike_source(enemy)
	if src == null or not src.has_method("predict_weapon_xf"):
		return
	var a_w: Vector3 = rig.weapon_spin.global_transform.basis.y.normalized()
	var my_span: Vector2 = rig.blade_span()
	var xf_my: Transform3D = rig.weapon_spin.global_transform
	var s0: Vector3 = xf_my * Vector3(0, my_span.x, 0)
	var s1: Vector3 = xf_my * Vector3(0, my_span.y, 0)
	# 敌刀轴优先真值（weapon_spin / _blade_now / weapon_xf），
	# 预测表兜底 —— 与 tracker 同源，量「实际」的 a·b。
	var xf_e := Transform3D.IDENTITY
	var live_spin = src.get("weapon_spin")
	if live_spin != null and is_instance_valid(live_spin):
		xf_e = live_spin.global_transform
	else:
		var live_xf = src.get("_blade_now")
		if live_xf is Transform3D and not live_xf.is_equal_approx(Transform3D.IDENTITY):
			xf_e = live_xf
		elif src.get("weapon_xf") is Transform3D \
				and not src.get("weapon_xf").is_equal_approx(Transform3D.IDENTITY):
			xf_e = src.get("weapon_xf")
		else:
			var v_t = src.get("attack_elapsed")
			if v_t == null:
				return
			xf_e = src.predict_weapon_xf(float(v_t))
	var b_w: Vector3 = (xf_e.basis * Vector3(0, 1, 0)).normalized()
	var es: Vector2 = src.blade_span() if src.has_method("blade_span") else src.get("blade_proxy").span
	var e0: Vector3 = xf_e * Vector3(0, es.x, 0)
	var e1: Vector3 = xf_e * Vector3(0, es.y, 0)
	var near := ActiveParry._seg_seg(s0, s1, e0, e1)
	var P_w: Vector3 = near["c0"]
	var chest: Vector3 = rig.global_position + Vector3(0, 2.2, 0)
	var n_dir: Vector3 = (P_w - chest)
	var v_w: Vector3 = Vector3(_last_strike.get("e", Vector3.ZERO))
	if v_w.length_squared() < 0.01:
		v_w = a_w.cross(b_w)
		if v_w.length_squared() < 0.01:
			v_w = n_dir
	v_w = v_w.normalized()
	var va: Vector3 = v_w.cross(a_w)
	var t_err := (_now_ms() - int(_last_strike.get("plan_ms", 0))) / 1000.0 \
		- float(_last_strike.get("eta", 0.0)) if not _last_strike.is_empty() else 99.0
	var ab := a_w.dot(b_w)
	# 实测刀速：连续两帧 weapon_xf 原点差分（不只是计划值）
	var v_meas := 0.0
	var ve_dot := 0.0
	if _swing_prev_xf != Transform3D.IDENTITY and _swing_cur_xf != Transform3D.IDENTITY:
		var dt_meas := _last_step_dt if det_mode else get_process_delta_time()
		var v_vec: Vector3 = (_swing_cur_xf.origin - _swing_prev_xf.origin) \
			/ maxf(dt_meas, 0.001)
		v_meas = v_vec.length()
		ve_dot = v_vec.dot(v_w)
	var pos_err := P_w.distance_to(_last_strike.get("P", P_w))
	# 归因 = 这次格挡发生时是否有迎击计划在飞（kind=="melee" 只有 strike
	# 计划置位，fallback 是 "melee_fallback"）+ 接触时刻基本吻合。
	# pos_err 只作指标不进 gate：敌刀是长段，两刃实际交点可以合理偏离 P。
	var tracked: bool = rig.strike_active() and _intercept_kind == "melee" \
		and absf(t_err) < 1.0 and not _last_strike.is_empty()
	# 主动迎击有效：|a·b|≤0.25（a⊥b）、e 朝敌（≥0.30）、接触时刻/位置偏差小
	var valid: bool = tracked and absf(ab) <= 0.25 \
		and v_w.dot(n_dir.normalized() if n_dir.length_squared() > 0.001 else Vector3.FORWARD) >= 0.30
	if valid:
		parry_stats["ab_ok"] = int(parry_stats.get("ab_ok", 0)) + 1
		parry_stats["active_valid"] = int(parry_stats.get("active_valid", 0)) + 1
	elif tracked:
		parry_stats["ab_bad"] = int(parry_stats.get("ab_bad", 0)) + 1
		parry_stats["active_invalid"] = int(parry_stats.get("active_invalid", 0)) + 1
	if _last_strike.is_empty():
		parry_stats["blocks_fb"] = int(parry_stats.get("blocks_fb", 0)) + 1
	parry_contact = {
		"seq": parry_stats["blocks"], "tracked": tracked, "valid": valid,
		"kind": "fallback" if _last_strike.is_empty() else "active",
		"phase": _swing_phase(),
		"tk": (rig._swing_path._track_b.is_valid()
			if rig._swing_path != null else false),
		"v_meas": snappedf(v_meas, 0.1),
		"ve_dot": snappedf(ve_dot, 0.1),
		"ab_dot": snappedf(ab, 0.001),
		"en_dot": snappedf(v_w.dot(n_dir.normalized()) if n_dir.length_squared() > 0.001 else 0.0, 0.001),
		"va_deg": snappedf(rad_to_deg(va.angle_to(v_w)), 0.1),
		"v_mag": snappedf(P.getf("parry.plan_speed"), 0.1),
		"pos_err": snappedf(P_w.distance_to(_last_strike.get("P", P_w)), 0.01),
		"t_err": snappedf(t_err, 0.01),
	}


func _on_footstep(pos: Vector3, strength: float) -> void:
	Snd.play_at("step", pos, {"gain": 0.30 + 0.25 * clampf(strength, 0.0, 1.5)})


func _on_landed(pos: Vector3, strength: float) -> void:
	# 落地冲击：区别于常规脚步（mech_rig 只在 AIR->LANDING 时发 landed）
	Snd.play_at("land", pos, {"gain": 0.55 + 0.30 * clampf(strength, 0.0, 1.0), "prio": 3})


func _sample_platform(arena: Dictionary, prev_y: float) -> Dictionary:
	var best_h := 0.0
	var best_plat := {}
	# 四足机甲不是质点：中心离台面边缘留支持余量
	const SUPPORT_MARGIN := 0.6
	const CAR_MARGIN := 0.22
	var jstate: String = String(rig.jump_state)
	var is_air: bool = jstate == "AIR"
	var is_airborne: bool = is_air or jstate == "TAKEOFF"
	var descending: bool = rig.vertical_velocity <= 0.0
	var plats_v: Variant = arena.get("platforms", [])
	if not (plats_v is Array):
		return {"h": best_h, "plat": best_plat}
	for p in (plats_v as Array):
		var c: Vector3 = p["c"]
		var top: float = float(p["h"])
		var is_car: bool = p.has("car") and p["car"] != null
		if is_car and is_airborne and not descending and not (riding_car != null and p["car"] == riding_car):
			continue
		var strict: bool = bool(p.get("strict", false))
		var margin: float = 0.0 if strict else (CAR_MARGIN if is_car else SUPPORT_MARGIN)
		if p.has("inv_xf"):
			var chx: float = float(p["hx"]) + margin + 0.5
			var chz: float = float(p["hz"]) + margin + 0.5
			if absf(rig.position.x - c.x) > chx or absf(rig.position.z - c.z) > chz:
				continue
			var inv_xf: Transform3D = p["inv_xf"]
			var lp: Vector3 = inv_xf * Vector3(rig.position.x, c.y, rig.position.z)
			var lhx: float = float(p.get("support_hx", p.get("local_hx", p["hx"]))) + margin
			var lhz: float = float(p.get("support_hz", p.get("local_hz", p["hz"]))) + margin
			if absf(lp.x) > lhx or absf(lp.z) > lhz:
				continue
		else:
			var mx: float = float(p["hx"]) + margin
			var mz: float = float(p["hz"]) + margin
			if absf(rig.position.x - c.x) > mx or absf(rig.position.z - c.z) > mz:
				continue
		var tol_below: float = 0.35 if is_car else 0.14
		var supported: bool = rig.position.y >= top - tol_below
		var swept_hi: float = top + 0.005 if is_car else top + 0.25
		var swept: bool = descending and prev_y >= top - 0.55 and rig.position.y <= swept_hi
		var hull_hi: float = top + 0.005 if is_airborne else top + 0.25
		var hull_catch: bool = is_car and ((is_air and descending) or (riding_car != null and p["car"] == riding_car)) and rig.position.y >= top - 1.15 and rig.position.y <= hull_hi
		if (supported or swept or hull_catch) and top >= best_h:
			best_h = top
			best_plat = p
	return {"h": best_h, "plat": best_plat}


func _platform_height(arena: Dictionary) -> float:
	return float(_sample_platform(arena, rig.position.y)["h"])


func _catch_swept_car(arena: Dictionary, prev_pos: Vector3, cur_pos: Vector3) -> Dictionary:
	var best_h := -1e9
	var best_plat := {}
	var best_car: Node3D = null
	var mid_pos: Vector3 = (prev_pos + cur_pos) * 0.5
	const SWEPT_MARGIN := 0.22
	var plats_v: Variant = arena.get("platforms", [])
	if plats_v is Array:
		for p in (plats_v as Array):
			if not p.has("car") or p["car"] == null:
				continue
			var c: Vector3 = p["c"]
			var top: float = float(p["h"])
			if top < best_h:
				continue
			var inv_xf_v = p.get("inv_xf", null)
			var hit_xz := false
			if inv_xf_v is Transform3D:
				var inv_xf: Transform3D = inv_xf_v
				var lhx: float = float(p.get("support_hx", p.get("local_hx", p["hx"]))) + SWEPT_MARGIN
				var lhz: float = float(p.get("support_hz", p.get("local_hz", p["hz"]))) + SWEPT_MARGIN
				for sp in [prev_pos, mid_pos, cur_pos]:
					var lp: Vector3 = inv_xf * Vector3(sp.x, c.y, sp.z)
					if absf(lp.x) <= lhx and absf(lp.z) <= lhz:
						hit_xz = true
						break
			else:
				var hx: float = float(p["hx"]) + SWEPT_MARGIN
				var hz: float = float(p["hz"]) + SWEPT_MARGIN
				for sp in [prev_pos, mid_pos, cur_pos]:
					if absf(sp.x - c.x) <= hx and absf(sp.z - c.z) <= hz:
						hit_xz = true
						break
			if not hit_xz:
				continue
			var crossed := (prev_pos.y >= top - 0.45 and cur_pos.y <= top + 0.005)
			var embedded := (prev_pos.y >= top - 1.15 and cur_pos.y >= top - 1.15 and cur_pos.y <= top + 0.005)
			if crossed or embedded:
				best_h = top
				best_plat = p
				best_car = p["car"]
	if best_car == null:
		return {}
	return {"h": best_h, "plat": best_plat, "car": best_car}


func _pre_carry_on_car(car: Node3D) -> void:
	var curr_xf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var prev_xf: Transform3D = _last_carried_xf if (_last_carried_car == car and _last_carried_xf != Transform3D.IDENTITY) else (car.prev_transform if "prev_transform" in car else curr_xf)
	if prev_xf.is_equal_approx(curr_xf):
		return
	var pos_before_carry: Vector3 = rig.position
	var sd: Vector3 = Vector3(curr_xf.origin.x - prev_xf.origin.x, 0.0, curr_xf.origin.z - prev_xf.origin.z)
	var prev_yaw := atan2(-prev_xf.basis.z.x, -prev_xf.basis.z.z)
	var curr_yaw := atan2(-curr_xf.basis.z.x, -curr_xf.basis.z.z)
	var yd: float = wrapf(curr_yaw - prev_yaw, -PI, PI)
	if absf(yd) > 0.00001:
		var pivot: Vector3 = prev_xf.origin
		var rel: Vector3 = rig.position - Vector3(pivot.x, rig.position.y, pivot.z)
		var rot_rel: Vector3 = rel.rotated(Vector3.UP, yd)
		rig.position.x += rot_rel.x - rel.x
		rig.position.z += rot_rel.z - rel.z
		rig.heading += yd
		rig.rotation.y = rig.heading
		var vh = rig.get("_vel_h")
		if vh is Vector3:
			rig.set("_vel_h", (vh as Vector3).rotated(Vector3.UP, yd))
		frame_velocity = frame_velocity.rotated(Vector3.UP, yd)
	rig.position.x += sd.x
	rig.position.z += sd.z
	if String(rig.jump_state) != "TAKEOFF" or rig.position.y < curr_xf.origin.y:
		rig.position.y = curr_xf.origin.y
	rig.ground_height = curr_xf.origin.y
	if cam != null and cam.has_method("shift_smooth_origin"):
		cam.shift_smooth_origin(rig.position - pos_before_carry)
	# 同步将上一帧刀位姿变换到当前车体伽利略参考系，避免 30~50 u/s 车速导致扫掠格挡漏判
	var car_frame_xf: Transform3D = curr_xf * prev_xf.affine_inverse()
	if rig.get("weapon_xf") is Transform3D and not rig.weapon_xf.is_equal_approx(Transform3D.IDENTITY):
		rig.weapon_xf = car_frame_xf * rig.weapon_xf
	if rig.get("weapon_prev_xf") is Transform3D and not rig.weapon_prev_xf.is_equal_approx(Transform3D.IDENTITY):
		rig.weapon_prev_xf = car_frame_xf * rig.weapon_prev_xf
	step_blade_frame_xf = car_frame_xf
	step_body_frame_xf = car_frame_xf
	_last_carried_car = car
	_last_carried_xf = curr_xf


func _apply_galilean_frame(dt: float, carried_pre: bool, ph: float, best_plat: Dictionary, best_car: Node3D) -> void:
	var prev_riding: Node3D = riding_car
	var jstate_now: String = String(rig.jump_state)
	var now_grounded: bool = jstate_now != "AIR"
	var on_car_surface: bool = best_car != null and (
		(best_car == prev_riding and now_grounded and absf(rig.position.y - ph) <= 0.65)
		or ((jstate_now == "GROUND" or jstate_now == "LANDING") and rig.position.y <= ph + 0.08 and rig.position.y >= ph - 0.45)
	)
	if on_car_surface:
		if not carried_pre:
			var shift_v := Vector3.ZERO
			var sd: Vector3 = best_plat.get("step_delta", Vector3.ZERO)
			if sd.length_squared() > 0.000001:
				shift_v = Vector3(sd.x, 0.0, sd.z)
			elif frame_velocity.length_squared() > 0.0001:
				var safe_dt := minf(dt, 0.05)
				shift_v = Vector3(frame_velocity.x * safe_dt, 0.0, frame_velocity.z * safe_dt)
			if shift_v.length_squared() > 0.000001:
				rig.position += shift_v
				if cam != null and cam.has_method("shift_smooth_origin"):
					cam.shift_smooth_origin(shift_v)
				if rig.get("weapon_xf") is Transform3D and not rig.weapon_xf.is_equal_approx(Transform3D.IDENTITY):
					rig.weapon_xf.origin += shift_v
				if rig.get("weapon_prev_xf") is Transform3D and not rig.weapon_prev_xf.is_equal_approx(Transform3D.IDENTITY):
					rig.weapon_prev_xf.origin += shift_v
				step_blade_frame_xf = Transform3D(Basis.IDENTITY, shift_v)
				step_body_frame_xf = Transform3D(Basis.IDENTITY, shift_v)
		var cvel: Vector3 = best_plat.get("vel", Vector3.ZERO)
		cvel.y = 0.0
		if best_car == prev_riding:
			# Staying on the same turning/accelerating car: all car acceleration acts synchronously.
			frame_velocity = cvel
		elif (cvel - frame_velocity).length() > 4.0:
			# Boarding a car with significantly different speed: snap velocity cleanly.
			frame_velocity = cvel
			rig._vel_h = Vector3.ZERO
			rig.speed = 0.0
			rig.dash_time = 0.0
		else:
			var vh = rig.get("_vel_h")
			if vh is Vector3:
				rig.set("_vel_h", (vh as Vector3) + (frame_velocity - cvel) * 0.25)
			frame_velocity = cvel
		riding_car = best_car
		_last_carried_car = best_car
		_last_carried_xf = best_car.curr_transform if "curr_transform" in best_car else best_car.global_transform
		if String(rig.jump_state) != "TAKEOFF" or rig.position.y < ph:
			rig.position.y = ph
		rig.ground_height = ph
	elif (jstate_now == "GROUND" or jstate_now == "LANDING") and ph > 0.01 and absf(rig.position.y - ph) <= 0.45:
		riding_car = null
		_last_carried_car = null
		_last_carried_xf = Transform3D.IDENTITY
		frame_velocity = Vector3.ZERO
	else:
		riding_car = null
		_last_carried_car = null
		_last_carried_xf = Transform3D.IDENTITY
		if not carried_pre and frame_velocity.length_squared() > 0.0001:
			var air_shift := frame_velocity * dt
			rig.position += air_shift
			if rig.get("weapon_xf") is Transform3D and not rig.weapon_xf.is_equal_approx(Transform3D.IDENTITY):
				rig.weapon_xf.origin += air_shift
			if rig.get("weapon_prev_xf") is Transform3D and not rig.weapon_prev_xf.is_equal_approx(Transform3D.IDENTITY):
				rig.weapon_prev_xf.origin += air_shift
			step_blade_frame_xf = Transform3D(Basis.IDENTITY, air_shift)
			step_body_frame_xf = Transform3D(Basis.IDENTITY, air_shift)


func _resolve_car_sides(arena: Dictionary) -> void:
	const PLAYER_HEIGHT := 3.2
	var y: float = rig.position.y
	var plats_v: Variant = arena.get("platforms", [])
	if not (plats_v is Array):
		return
	for p in (plats_v as Array):
		if not p.has("car") or p["car"] == null:
			continue
		if p["car"] == riding_car:
			continue
		var top: float = float(p["h"])
		var depth: float = float(p.get("hull_depth", 2.8))
		if y >= top - 0.35 or y + PLAYER_HEIGHT <= top - depth:
			continue
		var c: Vector3 = p["c"]
		var inv_xf: Transform3D = p.get("inv_xf", Transform3D.IDENTITY)
		var lhx: float = float(p.get("local_hx", p["hx"])) + 0.55
		var lhz: float = float(p.get("local_hz", p["hz"])) + 0.55
		var push_normal := Vector3.ZERO
		if p.has("inv_xf"):
			var lp: Vector3 = inv_xf * Vector3(rig.position.x, c.y, rig.position.z)
			if absf(lp.x) >= lhx or absf(lp.z) >= lhz:
				continue
			var pen_x: float = lhx - absf(lp.x)
			var pen_z: float = lhz - absf(lp.z)
			var xf: Transform3D = p.get("xf", inv_xf.affine_inverse())
			if pen_x < pen_z:
				var sx := 1.0 if lp.x >= 0.0 else -1.0
				lp.x = lhx * sx
				push_normal = (xf.basis.x * sx).normalized()
			else:
				var sz := 1.0 if lp.z >= 0.0 else -1.0
				lp.z = lhz * sz
				push_normal = (xf.basis.z * sz).normalized()
			var wp: Vector3 = xf * Vector3(lp.x, 0.0, lp.z)
			rig.position.x = wp.x
			rig.position.z = wp.z
		else:
			var dx: float = rig.position.x - c.x
			var dz: float = rig.position.z - c.z
			if absf(dx) >= lhx or absf(dz) >= lhz:
				continue
			if (lhx - absf(dx)) < (lhz - absf(dz)):
				var sx2 := 1.0 if dx >= 0.0 else -1.0
				rig.position.x = c.x + lhx * sx2
				push_normal = Vector3(sx2, 0.0, 0.0)
			else:
				var sz2 := 1.0 if dz >= 0.0 else -1.0
				rig.position.z = c.z + lhz * sz2
				push_normal = Vector3(0.0, 0.0, sz2)
		if push_normal.length_squared() > 0.5:
			var cvel: Vector3 = p.get("vel", Vector3.ZERO)
			cvel.y = 0.0
			var rel_v: Vector3 = (rig._vel_h + frame_velocity) - cvel
			var vn: float = rel_v.dot(push_normal)
			if vn < 0.0:
				rig._vel_h -= push_normal * vn


func _clamp_to_arena(arena: Dictionary) -> void:
	if arena.is_empty() or arena.get("player_bounds_managed_by_level", false):
		return
	# 圆形场地：按半径夹紧（AABB 的四个角会跑到圆外）
	var rc: float = float(arena.get("bounds_circle", 0.0))
	if rc > 0.01:
		var flat := Vector2(rig.position.x, rig.position.z)
		if flat.length() > rc:
			flat = flat.normalized() * rc
			rig.position.x = flat.x
			rig.position.z = flat.y
	# 头顶不能穿出天花板（引擎没有天花板碰撞，这里按机体高度夹一下）
	var ceil_h: float = float(arena.get("ceiling", 0.0))
	if ceil_h > 0.1:
		rig.position.y = minf(rig.position.y, ceil_h - 4.60)
	var b: AABB = arena.get("bounds", AABB())
	if b.size.length() > 0.1:
		var p: Vector3 = rig.position
		p.x = clampf(p.x, b.position.x + 3.0, b.position.x + b.size.x - 3.0)
		p.z = clampf(p.z, b.position.z + 3.0, b.position.z + b.size.z - 3.0)
		p = Hit.resolve_circles(p, 1.1, arena.get("cover", []), p.y)
		rig.position = p
	_resolve_building_boxes(arena, rig.position)


func _resolve_building_boxes(arena: Dictionary, prev_pos: Vector3) -> void:
	var boxes: Array = arena.get("building_boxes", [])
	if boxes.is_empty():
		return
	const BODY_R := 1.1
	var end_pos: Vector3 = rig.position
	var delta_xz := Vector2(end_pos.x - prev_pos.x, end_pos.z - prev_pos.z)
	var steps := clampi(int(ceil(delta_xz.length() / 1.5)), 1, 6)
	var blocked_x := false
	var blocked_z := false
	var cur := Vector3(prev_pos.x, end_pos.y, prev_pos.z)
	for s in range(1, steps + 1):
		var frac := float(s) / float(steps)
		if not blocked_x:
			cur.x = lerpf(prev_pos.x, end_pos.x, frac)
		if not blocked_z:
			cur.z = lerpf(prev_pos.z, end_pos.z, frac)
		for b in boxes:
			if not (b is Dictionary):
				continue
			if cur.y < float(b["y0"]) - 0.5 or cur.y >= float(b["y1"]) - 0.25:
				continue
			var cx: float = float(b["cx"])
			var cz: float = float(b["cz"])
			var hx: float = float(b["hx"]) + BODY_R
			var hz: float = float(b["hz"]) + BODY_R
			var dx: float = cur.x - cx
			var dz: float = cur.z - cz
			if absf(dx) >= hx or absf(dz) >= hz:
				continue
			var pen_x: float = hx - absf(dx)
			var pen_z: float = hz - absf(dz)
			if pen_x < pen_z:
				var sx := 1.0 if dx >= 0.0 else -1.0
				cur.x = cx + hx * sx
				if frame_velocity.x * sx < 0.0:
					frame_velocity.x = 0.0
				var vh = rig.get("_vel_h")
				if vh is Vector3 and (vh as Vector3).x * sx < 0.0:
					var nv: Vector3 = vh
					nv.x = 0.0
					rig.set("_vel_h", nv)
				blocked_x = true
			else:
				var sz := 1.0 if dz >= 0.0 else -1.0
				cur.z = cz + hz * sz
				if frame_velocity.z * sz < 0.0:
					frame_velocity.z = 0.0
				var vh2 = rig.get("_vel_h")
				if vh2 is Vector3 and (vh2 as Vector3).z * sz < 0.0:
					var nv2: Vector3 = vh2
					nv2.z = 0.0
					rig.set("_vel_h", nv2)
				blocked_z = true
	rig.position.x = cur.x
	rig.position.z = cur.z


func _begin_parry() -> void:
	if parry_cd > 0.0 or _spin_drain_active or rig.is_attacking or blade_terrain.recovering:
		return
	Snd.play_at("parry_ready", rig.global_position + Vector3(0, 1.2, 0), {"gain": 0.8, "prio": 3})
	var w := P.getf("parry.window")
	var cd := maxf(P.getf("parry.cooldown"), 0.25)
	parry_timer = w
	_guard_cd_total = cd
	parry_cd = cd + w
	_intercept_on = false
	_intercept_kind = ""
	_parry_committed = false
	_parry_hold = 0.0
	_shot_target_id = 0
	_lock_key.clear()
	_plan_left = 0.0
	_return_left = 0.0
	active_action_id += 1
	active_action_kind = &"parry"
	if on_combat_action.is_valid():
		on_combat_action.call(&"parry", &"")


func _is_airborne_falling() -> bool:
	return not zero_g_mode and rig != null \
		and String(rig.jump_state) == "AIR" \
		and rig.vertical_velocity < -0.25 \
		and rig.position.y - rig.ground_height > 0.25


## 「正对/侧/背」由按下瞬间按住的 WASD 决定；空中下落时按左键出重斩；前向再按敌人位置细分 4 种。
func _attack_from_input(mv: Vector2) -> void:
	if _is_airborne_falling():
		_attack("heavy", 0.0)
		return
	if absf(mv.x) > 0.5 and absf(mv.x) >= absf(mv.y):
		if mv.x < 0.0:
			_attack("slash_left")
		else:
			_attack("slash_right")
	elif mv.y > 0.5:
		_attack("slash_back")
	else:
		_attack(_front_attack_id())


## 4 种前向挥砍里选「能打到最近敌人」的那个；都够不到就默认 FRONT_R。
func _front_attack_id() -> String:
	var best: Node = null
	var best_d := 1e9
	for e in enemies:
		if e == null or not e.alive or e.rig == null:
			continue
		var d: float = rig.global_position.distance_to(e.rig.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best == null or best_d > 4.5:
		return "slash_fwd"
	var target: Vector3 = best.center() if best.has_method("center") \
		else best.rig.global_position + Vector3(0, 1.2, 0)
	var clip: String = rig.pick_front_clip(target, P.getf("attack.slash_fwd.lunge"))
	return "slash_fwd:" + clip


## 挥剑中强制停下立正（E 用）。
func _interrupt_swing(break_guard: bool) -> void:
	rig.cancel_attack()
	last_attack = ""
	if not break_guard:
		return
	var best: Node = null
	var best_d := 1e9
	for e in enemies:
		if e == null or not e.alive or e.rig == null:
			continue
		var d: float = rig.global_position.distance_to(e.rig.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best != null and best_d < 4.2 and best.has_method("break_guard"):
		best.break_guard(rig.global_position)


func has_guard_charge() -> bool:
	return parry_cd <= 0.0 and parry_timer <= 0.0 and not _spin_drain_active


func _is_rig_spinning() -> bool:
	if rig == null or not rig.is_attacking:
		return false
	var atk_name: Variant = rig.get("attack_name")
	return atk_name == null or String(atk_name) == "SPIN"


func _step_spin_drain(dt: float) -> void:
	if not _spin_drain_active:
		return
	if _is_rig_spinning():
		_spin_drain = maxf(0.0, _spin_drain - dt)
		parry_cd = _guard_cd_total + _spin_drain
	else:
		_spin_drain = 0.0
		_spin_drain_active = false
		parry_cd = minf(parry_cd, _guard_cd_total)


func _sync_spin_drain() -> void:
	if _spin_drain_active and not _is_rig_spinning():
		_spin_drain = 0.0
		_spin_drain_active = false
		parry_cd = minf(parry_cd, _guard_cd_total)


func _handle_spin_input() -> void:
	if not B.just("attack_spin"):
		return
	if not alive or blade_terrain.recovering or not has_guard_charge():
		return
	if rig.is_attacking:
		_interrupt_swing(false)
		return
	var prev_serial := swing_serial
	_attack("spin")
	if swing_serial != prev_serial:
		var spin_dur := maxf(P.getf("attack.spin.duration"), 0.05)
		var spin_cd := maxf(P.getf("parry.cooldown"), 0.72)
		_spin_drain_active = true
		_spin_drain_total = spin_dur
		_spin_drain = spin_dur
		_guard_cd_total = spin_cd
		parry_cd = spin_cd + spin_dur
		parry_timer = 0.0


func _attack(move_id: String, lunge_override := -1.0) -> void:
	if not alive or rig.is_attacking or blade_terrain.recovering:
		return
	# "slash_fwd:CLIP" = 按敌人位置细分出的前向 clip（slash_fwd_xx 系列）
	var clip := ""
	if move_id.begins_with("slash_fwd:"):
		clip = move_id.split(":", true, 1)[1]
		move_id = "slash_fwd"
	var lunge: float = P.getf("attack.%s.lunge" % move_id) if lunge_override < 0.0 else lunge_override
	if clip != "":
		rig.play_action_clip(move_id, clip, lunge)
	else:
		rig.play_action(move_id, lunge)
	last_attack = move_id
	swing_serial += 1
	active_action_id += 1
	active_action_kind = &"slash"
	if on_combat_action.is_valid():
		on_combat_action.call(&"slash", StringName(move_id))


func is_parrying() -> bool:
	return parry_timer > 0.0 or _parry_committed


## 刀现在是不是「架着的」：规划中 / 等它撞上来 / 收势中（刀还在外面）都算。
## 判定用的是刀的真实几何，所以只要是举着刀这个状态，物理上就该挡得住。
func is_guard_up() -> bool:
	# auto_aim 开时看刀是否真的送出去；手动格挡（auto_aim 关）下整个举刀窗口都算。
	return _intercept_on or (parry_timer > 0.0 and not P.getb("parry.auto_aim"))


## 当前正在架什么（HUD 显示用）：""=没在架，"它的刀"=近战，"飞行物"=远程
func parry_plan_label() -> String:
	if not _intercept_on:
		return ""
	if _intercept_kind == "melee_fallback":
		return "它的刀（守）"
	return "它的刀" if _intercept_kind == "melee" else "飞行物"


func parry_progress() -> float:
	var w := maxf(P.getf("parry.window"), 0.001)
	return clampf(1.0 - parry_timer / w, 0.0, 1.0)


## HUD 圆弧条：格挡条 = 窗口剩余 → 冷却回充；冲刺条 = 冲刺剩余 → 冷却回充。
## 两条都画「剩余量」：用时见底，回复回满。
func guard_fill() -> float:
	if parry_timer > 0.0:
		return clampf(parry_timer / maxf(P.getf("parry.window"), 0.001), 0.0, 1.0)
	if _spin_drain_active:
		return clampf(_spin_drain / maxf(_spin_drain_total, 0.001), 0.0, 1.0)
	var cd := maxf(_guard_cd_total, maxf(P.getf("parry.cooldown"), 0.001))
	var cooling := clampf((parry_cd - parry_timer) / cd, 0.0, 1.0)
	return 1.0 - cooling


func dash_fill() -> float:
	if rig == null:
		return 0.0
	if rig.dash_time > 0.0:
		return clampf(rig.dash_time / maxf(rig.dash_duration, 0.001), 0.0, 1.0)
	var cd := maxf(rig.dash_cd, 0.001)
	return 1.0 - clampf(rig._dash_cooldown / cd, 0.0, 1.0)


## ⚠ Sólo cápsula de contorno para queries gruesas (cámara/distancia).
## Prohibido usarla para daño o bloqueo: eso va por TurnNativeBridge.get_hit_parts_entry(rig)["parts"]
## (multi-cilindro, requirement #2).
func apply_body_collision(position_after_collision: Vector3) -> void:
	var correction: Vector3 = position_after_collision - rig.global_position
	if correction.is_zero_approx():
		return
	rig.global_position = position_after_collision
	rig.weapon_xf = rig.weapon_xf.translated(correction)
	_swing_cur_xf = rig.weapon_xf


func _resolve_enemy_bodies(start: Vector3, p_enemies: Array, is_zg := false, dt := 0.016) -> bool:
	if rig == null or p_enemies.is_empty():
		return false
	var goal: Vector3 = rig.global_position
	var resolved := goal
	if is_zg:
		var hit_enemy: Variant = null
		for _pass in 2:
			for enemy in p_enemies:
				if enemy == null or not is_instance_valid(enemy) or enemy.get("alive") != true:
					continue
				if String(enemy.get("enemy_id")) == "phase_boss":
					continue
				if not enemy.has_method("constrain_player_motion"):
					continue
				var next: Vector3 = enemy.constrain_player_motion(start, resolved, ActorSep.PLAYER_RADIUS, true)
				if not next.is_equal_approx(resolved):
					resolved = next
					hit_enemy = enemy
		if resolved.is_equal_approx(goal):
			return false
		apply_body_collision(resolved)
		if hit_enemy != null:
			var ev: Variant = hit_enemy.get("zero_g_vel")
			var other_vel: Vector3 = ev as Vector3 if ev is Vector3 else Vector3.ZERO
			var other_pos: Vector3 = hit_enemy.center() if hit_enemy.has_method("center") else (hit_enemy.rig.global_position if hit_enemy.get("rig") != null else goal)
			zero_g_velocity = ActorSep.cancel_closing_velocity_3d(zero_g_velocity, other_vel, resolved + Vector3.UP * 1.85, other_pos)
		return true

	var vel_h: Vector3 = rig.get("_vel_h") as Vector3 if rig.get("_vel_h") is Vector3 else Vector3.ZERO
	var cur_vel := Vector3(vel_h.x, float(rig.vertical_velocity), vel_h.z)
	var airborne: bool = String(rig.jump_state) == "AIR" or String(rig.jump_state) == "TAKEOFF"
	var fallback_fwd: Vector3 = -rig.global_transform.basis.z
	var any_hit := false
	for _pass in 2:
		for enemy in p_enemies:
			if enemy == null or not is_instance_valid(enemy) or enemy.get("alive") != true:
				continue
			if String(enemy.get("enemy_id")) == "phase_boss":
				continue
			if not enemy.has_method("body_radius") or not enemy.has_method("body_height") or not enemy.has_method("ground_position"):
				if enemy.has_method("constrain_player_motion"):
					var fallback_next: Vector3 = enemy.constrain_player_motion(start, resolved, ActorSep.PLAYER_RADIUS, false)
					if not fallback_next.is_equal_approx(resolved):
						resolved = fallback_next
						any_hit = true
				continue
			var er := float(enemy.body_radius())
			if er <= 0.0:
				continue
			var eh := float(enemy.body_height())
			var egp: Vector3 = enemy.ground_position()
			var res: Dictionary = ActorSep.resolve_player_enemy_3d(start, resolved, cur_vel,
				egp, er, eh, ActorSep.PLAYER_RADIUS, airborne, dt, fallback_fwd)
			if bool(res["hit"]):
				any_hit = true
				cur_vel = res["vel"]
				var nudge: Vector3 = res["nudge"]
				if nudge.length_squared() > 1e-8 and enemy.has_method("push_aside"):
					var pushed: Vector3 = enemy.push_aside(nudge)
					if pushed.length_squared() > 1e-8:
						egp = enemy.ground_position()
						res = ActorSep.resolve_player_enemy_3d(start, resolved, cur_vel,
							egp, er, eh, ActorSep.PLAYER_RADIUS, airborne, dt, fallback_fwd)
						cur_vel = res["vel"]
				resolved = res["pos"]
	if not any_hit:
		return false
	apply_body_collision(resolved)
	rig.set("_vel_h", Vector3(cur_vel.x, 0.0, cur_vel.z))
	if airborne:
		rig.vertical_velocity = cur_vel.y
	return true


func capsule() -> Dictionary:
	return rig.combat_capsule()


func hurt(_amount: float, _from_dir := Vector3.FORWARD, cause := "") -> void:
	if cg_invuln:
		return
	if _amount > 0.0:
		parry_stats["hits"] += 1     # 统计先于无敌：god_mode 也要知道漏了几刀
	if not alive or P.getb("rules.god_mode"):
		return
	if _amount <= 0.0:
		return          # 0 伤害的攻击不该致死（一击必死模式也一样）
	if invuln > 0.0:
		return
	last_cause = cause if cause != "" else "死于敌方单位"
	if not P.getb("rules.one_hit_kill"):
		# 非一击必死：按最大血量比例扣血 + 无敌帧
		var dmg: float = P.getf("rules.hit_damage_scale") * maxf(1.0, P.getf("rules.player_hp"))
		hp = maxf(0.0, hp - dmg)
		invuln = P.getf("rules.invuln_time")
		hurt_flash = 0.2
		if Fx != null:
			Fx.screen_flash(0.22, Color(0.85, 0.08, 0.08))
			Fx.shake(0.6)
		if hp > 0.0:
			return
	alive = false
	riding_car = null
	_last_carried_car = null
	_last_carried_xf = Transform3D.IDENTITY
	frame_velocity = Vector3.ZERO
	rig.move_command = Vector3.ZERO
	Snd.play_at("player_death", rig.global_position + Vector3(0, 2.0, 0))
	if Fx != null:
		Fx.death_burst(rig.global_position + Vector3(0, 2.0, 0))
		Fx.screen_flash(0.55, Color(0.8, 0.05, 0.05))
		Fx.shake(1.2)


func reset(pos: Transform3D) -> void:
	blade_terrain.reset()
	alive = true
	input_locked = false
	cg_invuln = false
	sim_tick = 0
	sim_time_s = 0.0
	active_action_id = 0
	active_action_kind = &""
	hp = P.getf("rules.player_hp")
	invuln = 0.0
	air_jumps = 0
	air_dashes = 0
	jump_buffer_dt = 0.0
	_guard_cd_total = maxf(P.getf("parry.cooldown"), 0.72)
	hurt_serial = -1
	hurt_serials = {}
	measured_velocity = Vector3.ZERO
	_prev_rig_pos = pos.origin
	_has_prev_rig_pos = true
	_plan_vel = Vector3.ZERO
	swing_serial = 0
	parry_stats = {"swings": 0, "blocks": 0, "hits": 0, "strikes": 0, "fallback": 0}
	_swing_seen = {}
	_lock_key = []
	_lock_P = Vector3.ZERO
	_lock_hilt = Vector3.ZERO
	_lock_axis_w = Vector3.ZERO
	_reach_enemy = 0
	_reach_serial = -1
	_reach_from = -1.0
	_reach_to = -1.0
	_reach_alt = {}
	_last_strike = {}
	parry_timer = 0.0
	parry_cd = 0.0
	_spin_drain_active = false
	_spin_drain = 0.0
	block_push = Vector3.ZERO
	frame_velocity = Vector3.ZERO
	riding_car = null
	_last_carried_car = null
	_last_carried_xf = Transform3D.IDENTITY
	_prev_step_y = pos.origin.y
	step_blade_frame_xf = Transform3D.IDENTITY
	step_body_frame_xf = Transform3D.IDENTITY
	zero_g_velocity = Vector3.ZERO
	_impact_slide = Vector3.ZERO
	_impact_elapsed = IMPACT_SLIDE_TIME
	last_cause = ""
	_end_intercept()
	rig.ground_height = pos.origin.y
	rig.reset_demo(pos.origin, pos.basis.get_euler().y)
	rig.facing_override = true
	rig.heading = pos.basis.get_euler().y
	rig.rotation.y = rig.heading
	if cam != null:
		cam.yaw = rig.heading
		cam.pitch = -0.16
		cam.set_first_person(P.gets("cam.mode") == "first")
	_sync_fp_shadows()


func set_zero_g(on: bool, initial_velocity := Vector3.ZERO, initial_basis := Basis.IDENTITY) -> void:
	zero_g_mode = on
	zero_g_velocity = initial_velocity
	if on:
		rig.follow_platform_height = false
		rig.grav = 0.0
		rig.jump_state = "AIR"
		rig.vertical_velocity = 0.0
		if cam != null:
			cam.set_zero_g(true, initial_basis)
	else:
		if cam != null:
			cam.set_zero_g(false)


func _step_zero_g(dt: float, _arena: Dictionary) -> void:
	var mv := Vector2.ZERO if input_locked else B.move_vector()
	var b: Basis = rig.global_transform.basis.orthonormalized() if input_locked else (cam.zero_g_basis.orthonormalized() if cam != null else rig.global_transform.basis.orthonormalized())
	var fwd := -b.z
	var right := b.x
	var up := b.y

	# 零重力下无地面移动与阻力：WASD 仅控制攻击方向和推进器冲刺方向
	rig.move_command = Vector3.ZERO
	rig.grav = 0.0
	rig.vertical_velocity = 0.0
	rig.jump_state = "AIR"
	rig.facing_override = true

	# 推进器推进：Shift 冲刺（配合 WASD 方向，无输入朝前）或 Space 向上推进，共用推进器冷却
	var want_dash := false if input_locked else B.just("dash")
	var want_jump := false if input_locked else B.just("jump")
	if (want_dash or want_jump) and rig._dash_cooldown <= 0.0 and not rig.is_attacking:
		zero_g_velocity = SimPlayerCore.step_zero_g_thrust(
			zero_g_velocity, b, mv, want_dash, want_jump,
			B.pressed("dash"), B.pressed("jump"), zero_g_boost_speed, zero_g_max_speed)
		rig.dash_time = rig.dash_duration
		rig._dash_cooldown = rig.dash_cd
		Snd.play_at("dash", rig.global_position, {"gain": 0.9, "rate": 0.72, "prio": 3})
		if Fx != null:
			Fx.shake(0.16)

	# 同步当前帧 6-DOF 机体朝向，确保本帧攻击、_plan_intercept 与 on_combat_action 均使用最新基
	rig.global_transform = Transform3D(b * Basis.from_scale(rig.scale), rig.global_position)

	# 攻击与弹反（WASD 依然决定左斩/右斩/回身斩/正前斩）
	if not input_locked:
		if B.just("parry"):
			_begin_parry()
		if B.just("attack_light"):
			_attack_from_input(mv)
		_handle_spin_input()

	# 弹反与架招状态机（复用原逻辑）
	if _parry_committed:
		rig.guard = 0.0
		if _intercept_kind == "shot":
			_refresh_shot_intercept(dt)
		var pwin := SimPlayerCore.step_parry_committed_window(
			rig.strike_active(), rig._swing_path.done if rig.strike_active() else true,
			rig.blade_path_active(), rig._blade_path.done if rig.blade_path_active() else true,
			_parry_hold, dt)
		_parry_hold = float(pwin["parry_hold"])
		var still_running := bool(pwin["still_running"])
		if not still_running:
			_intercept_on = false
			_intercept_kind = ""
			_parry_committed = false
			_parry_hold = 0.0
			parry_timer = 0.0
			_shot_target_id = 0
			_return_left = maxf(P.getf("parry.pose_time"), 0.12)
			rig.plan_blade_return(_return_left)
	elif _return_left > 0.0:
		rig.guard = 0.0
		_return_left -= dt
		if parry_timer > 0.0 and P.getb("parry.auto_aim"):
			_plan_intercept(dt, enemies)
		if _parry_committed:
			_return_left = 0.0
		elif _return_left <= 0.0:
			_end_intercept()
	elif parry_timer > 0.0:
		_return_left = 0.0
		if P.getb("parry.auto_aim"):
			rig.guard = 0.0
			_plan_intercept(dt, enemies)
		else:
			rig.guard = 1.0
	else:
		rig.guard = 0.0

	if P.getf("dash.invuln") > 0.0 and rig.dash_time > 0.0:
		invuln = maxf(invuln, P.getf("dash.invuln"))

	# 推进机体动画，同时保持完全 6-DOF 姿态与零阻力匀速直线位移
	_last_swing_before = rig.weapon_xf
	var saved_pos: Vector3 = rig.global_position
	var saved_dash_t: float = rig.dash_time
	var saved_dash_cd: float = rig._dash_cooldown
	rig.dash_time = 0.0
	rig._vel_h = Vector3.ZERO
	rig.advance(dt)
	_sync_spin_drain()
	rig.dash_time = maxf(0.0, saved_dash_t - dt)
	rig._dash_cooldown = maxf(0.0, saved_dash_cd - dt)

	var zg_res := SimPlayerCore.step_zero_g_motion(saved_pos, zero_g_velocity, block_push, dt)
	var new_pos: Vector3 = zg_res["pos"]
	block_push = zg_res["block_push"]
	rig.global_transform = Transform3D(b * Basis.from_scale(rig.scale), new_pos)
	_resolve_enemy_bodies(saved_pos, enemies, true)
	step_blade_frame_xf = Transform3D.IDENTITY
	step_body_frame_xf = Transform3D(Basis.IDENTITY, rig.global_position - saved_pos)
	rig.weapon_prev_xf = _last_swing_before
	rig.weapon_xf = rig.weapon_spin.global_transform
	_swing_prev_xf = _last_swing_before
	_swing_cur_xf = rig.weapon_xf

	var in_win: bool = rig.in_hit_window()
	if in_win and not _was_in_window:
		var heavy: bool = rig.attack_name in ["HEAVY", "SPIN"]
		var blade: Vector3 = rig.weapon_xf * Vector3(0, 1.4, 0)
		Snd.play_at("swing_heavy" if heavy else "swing_light", blade,
			{"gain": 1.0 if heavy else 0.85})
	_was_in_window = in_win
