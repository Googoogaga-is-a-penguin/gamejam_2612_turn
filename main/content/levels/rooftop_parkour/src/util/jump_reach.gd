extends RefCounted
class_name RooftopJumpReach
## 屋顶跑酷关卡跳跃极限距离与三维可达性测算工具（60Hz 精确复刻 mech_rig.gd + player.gd）。
##
## 所有常量严格取自游戏默认参数（禁止改动）：
##   - main/content/levels/shared/src/core/units.gd
##   - main/content/levels/shared/src/core/params.gd
##   - main/content/levels/shared/src/game/player.gd
##   - main/content/characters/vesper/scripts/mech/mech_rig.gd
##
## 供关卡构建脚本与验收脚本直接调用，无场景树依赖（headless 可直接运行）。

const M_PER_UNIT := 0.547
const DT := 1.0 / 60.0

# 移动默认参数（真实米）
const MOVE_SPEED_M := 5.20
const MOVE_ACCEL_M := 26.2
const MOVE_DECEL_M := 25.2
const MOVE_AIR_ACCEL_M := 10.5
const MOVE_AIR_DECEL_M := 2.0

# 跳跃默认参数（真实米 / 秒）
const JUMP_HEIGHT_M := 2.00
const JUMP_GRAVITY_M := 10.0
const JUMP_TAKEOFF_TIME := 0.10
const JUMP_LAND_TIME := 0.22
const JUMP_COYOTE_TIME := 0.10
const JUMP_BUFFER_TIME := 0.12
const JUMP_DOUBLE_JUMP := true

# 冲刺默认参数（真实米 / 秒）
const DASH_DISTANCE_M := 3.00
const DASH_DURATION := 0.28
const DASH_COOLDOWN := 0.80

# 平台边缘宽容（player.gd）
const SUPPORT_MARGIN_U := 0.6
const PLATFORM_GRACE_S := 0.16
const LAND_SNAP_TOL_U := 0.10

# 60Hz 派生帧常数（单跳最高点 = 38 帧 @0.633s，冲刺 = 17 帧 @0.283s）
const APEX_FRAME := 38
const DASH_FRAMES := 17


static func to_units(meters: float) -> float:
	return meters / M_PER_UNIT


static func to_meters(units: float) -> float:
	return units * M_PER_UNIT


static func jump_velocity_u() -> float:
	return sqrt(maxf(0.001, 2.0 * to_units(JUMP_GRAVITY_M) * to_units(JUMP_HEIGHT_M)))


static func jump_velocity_m() -> float:
	return to_meters(jump_velocity_u())


## 60Hz 精确单次跳跃轨迹模拟（世界单位内部积分，完全对齐 mech_rig.gd + player.gd）。
## dj_frame < 0 表示不二段跳；dash_frame < 0 表示不冲刺。
static func simulate_air_jump(
	delta_y_m: float,
	dj_frame: int = APEX_FRAME,
	dash_frame: int = 1,
	initial_speed_m: float = MOVE_SPEED_M,
	include_takeoff: bool = false,
	max_steps: int = 600
) -> Dictionary:
	var dt := DT
	var move_speed_u := to_units(MOVE_SPEED_M)
	var accel_u := to_units(MOVE_ACCEL_M)
	var decel_u := to_units(MOVE_DECEL_M)
	var air_accel_u := to_units(MOVE_AIR_ACCEL_M)
	var air_decel_u := to_units(MOVE_AIR_DECEL_M)
	var grav_u := to_units(JUMP_GRAVITY_M)
	var jvel_u := jump_velocity_u()
	var dash_dist_u := to_units(DASH_DISTANCE_M)
	var dash_dur := DASH_DURATION
	var dash_cd_val := DASH_COOLDOWN
	var target_y_u := to_units(delta_y_m)

	var pos_x := 0.0
	var pos_y := 0.0
	var vel_h := to_units(initial_speed_m)
	var move_cmd := move_speed_u

	var jump_state := "TAKEOFF" if include_takeoff else "AIR"
	var jump_t := 0.0
	var vert_vel := 0.0 if include_takeoff else jvel_u

	var air_jumps := 0
	var air_frames := 0
	var air_time := 0.0
	var dash_time := 0.0
	var dash_cooldown := 0.0
	var peak_y := 0.0
	var ever_cleared_target := (pos_y >= target_y_u)
	var reached := false

	for _step in range(max_steps):
		# 1. player.gd 输入触发（在 rig.advance(dt) 之前）
		if jump_state == "AIR":
			if dj_frame >= 0 and air_frames == dj_frame and JUMP_DOUBLE_JUMP and air_jumps < 1:
				air_jumps += 1
				vert_vel = jvel_u
				jump_state = "AIR"
				jump_t = 0.0
			if dash_frame >= 0 and air_frames == dash_frame and dash_cooldown <= 0.0:
				dash_time = dash_dur
				dash_cooldown = dash_cd_val

		# 2. mech_rig.gd:advance(dt)
		dash_cooldown = maxf(0.0, dash_cooldown - dt)

		var prev_y := pos_y
		if jump_state == "TAKEOFF":
			jump_t += dt
			if jump_t >= JUMP_TAKEOFF_TIME:
				jump_state = "AIR"
				jump_t = 0.0
				vert_vel = jvel_u
				air_time = 0.0
		elif jump_state == "AIR":
			air_time += dt
			air_frames += 1
			vert_vel -= grav_u * dt
			pos_y += vert_vel * dt
			if pos_y > peak_y:
				peak_y = pos_y
			if pos_y >= target_y_u:
				ever_cleared_target = true

		var in_air := (jump_state == "AIR")
		var moving := absf(move_cmd) > 0.05
		if dash_time <= 0.0:
			var accel := accel_u
			if not moving:
				accel = air_decel_u if in_air else decel_u
			elif in_air:
				accel = air_accel_u
			vel_h = move_toward(vel_h, move_cmd, accel * dt)

		var step_dx := 0.0
		if dash_time > 0.0:
			var dash_t := 1.0 - dash_time / maxf(dash_dur, 0.01)
			var dash_speed := move_speed_u \
				+ maxf(dash_dist_u / maxf(dash_dur, 0.01) - move_speed_u, 0.0) \
				* 3.0 * pow(1.0 - dash_t, 2.0)
			var dash_step := minf(dt, dash_time)
			step_dx = dash_speed * dash_step
			pos_x += step_dx
			vel_h = dash_speed
			dash_time = maxf(0.0, dash_time - dash_step)
		else:
			step_dx = vel_h * dt
			pos_x += step_dx

		# 落地检测（mech_rig.gd:339）
		if jump_state == "AIR" and vert_vel < 0.0 and pos_y <= target_y_u:
			if ever_cleared_target:
				if prev_y > target_y_u and (prev_y - pos_y) > 0.000001:
					var frac := (prev_y - target_y_u) / (prev_y - pos_y)
					pos_x -= step_dx * (1.0 - frac)
					air_time -= dt * (1.0 - frac)
				pos_y = target_y_u
				reached = true
				break
			else:
				if dj_frame < 0 or air_jumps >= 1 or air_frames > dj_frame:
					break

		if jump_state == "AIR" and pos_y < minf(0.0, target_y_u) - to_units(20.0):
			break

	return {
		"reached": reached,
		"horiz_u": pos_x if reached else 0.0,
		"horiz_m": to_meters(pos_x) if reached else 0.0,
		"peak_y_u": peak_y,
		"peak_y_m": to_meters(peak_y),
		"air_time_s": air_time,
		"air_frames": air_frames,
		"dj_frame": dj_frame,
		"dash_frame": dash_frame,
	}


## 求指定高度差（米）与动作顺序下的最大水平可达距离明细。
## sequence 可选：
##   - "jump_dash_apex_dj"（默认）：跳 → 冲刺 → 第一跳最高点二段跳（自然流畅跑酷基准）
##   - "jump_apex_dj_dash"：跳 → 最高点二段跳 → 二段跳后冲刺
##   - "jump_dash_immediate_dj"：跳 → 冲刺 → 冲刺结束立刻二段跳
##   - "optimal"：全合法时机搜索（含极限延迟二段跳，理论物理最大）
static func max_reach_detail(delta_y_m: float, sequence: String = "jump_dash_apex_dj") -> Dictionary:
	var best := {
		"reached": false,
		"horiz_u": 0.0,
		"horiz_m": 0.0,
		"peak_y_u": 0.0,
		"peak_y_m": 0.0,
		"air_time_s": 0.0,
		"air_frames": 0,
		"dj_frame": -1,
		"dash_frame": -1,
		"sequence": sequence,
	}

	match sequence:
		"jump_dash_immediate_dj":
			var r := simulate_air_jump(delta_y_m, DASH_FRAMES + 1, 1)
			r["sequence"] = sequence
			return r
		"jump_dash_apex_dj":
			var r := simulate_air_jump(delta_y_m, APEX_FRAME, 1)
			r["sequence"] = sequence
			return r
		"jump_apex_dj_dash":
			for dash_f in [APEX_FRAME + 1, APEX_FRAME + 10, APEX_FRAME + 20]:
				var r := simulate_air_jump(delta_y_m, APEX_FRAME, dash_f)
				if bool(r["reached"]) and float(r["horiz_m"]) > float(best["horiz_m"]):
					best = r
					best["sequence"] = sequence
			return best
		"optimal":
			for dj_f in range(1, 240):
				for dash_f in [0, 1, dj_f, dj_f + 1]:
					var r := simulate_air_jump(delta_y_m, dj_f, dash_f)
					if bool(r["reached"]) and float(r["horiz_m"]) > float(best["horiz_m"]):
						best = r
						best["sequence"] = sequence
			return best
		_:
			var r := simulate_air_jump(delta_y_m, APEX_FRAME, 1)
			r["sequence"] = "jump_dash_apex_dj"
			return r


## 求高度差 delta_y_m（真实米）下的最大水平可达距离（真实米）。
static func max_reach_m(delta_y_m: float, sequence: String = "jump_dash_apex_dj") -> float:
	var detail := max_reach_detail(delta_y_m, sequence)
	return float(detail["horiz_m"]) if bool(detail["reached"]) else 0.0


## 求高度差 delta_y_u（世界单位）下的最大水平可达距离（世界单位）。
static func max_reach_u(delta_y_u: float, sequence: String = "jump_dash_apex_dj") -> float:
	return to_units(max_reach_m(to_meters(delta_y_u), sequence))


## 通用三维点间可达性判定（全速起跑 + 空中2次跳跃 + 1次冲刺）。
## 默认 coords_in_units = true，直接接受 Godot 场景中的 Vector3 世界坐标，margin_m 单位为真实米。
static func can_jump_between(
	p1: Vector3,
	p2: Vector3,
	margin_m: float = 2.0,
	coords_in_units: bool = true,
	sequence: String = "jump_dash_apex_dj"
) -> Dictionary:
	var diff := p2 - p1
	var horiz_raw := Vector2(diff.x, diff.z).length()
	var horiz_m := to_meters(horiz_raw) if coords_in_units else horiz_raw
	var horiz_u := horiz_raw if coords_in_units else to_units(horiz_raw)
	var delta_y_m := to_meters(diff.y) if coords_in_units else diff.y
	var delta_y_u := diff.y if coords_in_units else to_units(diff.y)

	var detail := max_reach_detail(delta_y_m, sequence)
	var ok_arc := bool(detail["reached"])
	var max_m := float(detail["horiz_m"]) if ok_arc else 0.0
	var max_u := to_units(max_m)
	var target_m := maxf(0.0, max_m - margin_m) if ok_arc else 0.0
	var target_u := to_units(target_m)
	var surplus_m := (max_m - horiz_m) if ok_arc else -horiz_m
	var margin_surplus_m := (target_m - horiz_m) if ok_arc else -horiz_m

	return {
		"reachable": ok_arc and horiz_m <= max_m - margin_m,
		"reachable_raw": ok_arc and horiz_m <= max_m,
		"horiz_dist_m": horiz_m,
		"horiz_dist_u": horiz_u,
		"delta_y_m": delta_y_m,
		"delta_y_u": delta_y_u,
		"max_reach_m": max_m,
		"max_reach_u": max_u,
		"target_reach_m": target_m,
		"target_reach_u": target_u,
		"surplus_m": surplus_m,
		"surplus_u": to_units(surplus_m),
		"margin_surplus_m": margin_surplus_m,
		"margin_m": margin_m,
		"air_time_s": float(detail["air_time_s"]),
		"peak_y_m": float(detail["peak_y_m"]),
		"sequence": sequence,
	}


## 便捷入口：输入真实米坐标的 Vector3 进行可达性判定。
static func can_jump_between_m(
	p1_m: Vector3,
	p2_m: Vector3,
	margin_m: float = 2.0,
	sequence: String = "jump_dash_apex_dj"
) -> Dictionary:
	return can_jump_between(p1_m, p2_m, margin_m, false, sequence)
