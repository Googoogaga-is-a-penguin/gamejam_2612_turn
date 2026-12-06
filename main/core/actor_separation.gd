extends RefCounted
## 双向防重叠工具：玩家与敌人在地面/跳台/零重力下均按身体半径与高度互不穿模。

const PLAYER_RADIUS := 0.78
const PLAYER_HEIGHT := 3.74


static func vertical_overlaps(pos_a: Vector3, h_a: float, pos_b: Vector3, h_b: float, slack := 0.05) -> bool:
	return pos_a.y < pos_b.y + h_b - slack and pos_b.y < pos_a.y + h_a - slack


## 水平面扫掠滑移避让：不穿透 (obstacle.xz, min_dist)，保留 y=goal.y 与切向滑行分量。
static func slide_around_xz(start: Vector3, goal: Vector3, obstacle: Vector3, min_dist: float) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var offset := Vector3(start.x - obstacle.x, 0.0, start.z - obstacle.z)
	var move := Vector3(goal.x - start.x, 0.0, goal.z - start.z)
	var r2 := min_dist * min_dist
	if offset.length_squared() < r2:
		var outward := offset.normalized()
		if outward.is_zero_approx():
			outward = -move.normalized() if not move.is_zero_approx() else Vector3.FORWARD
		offset = outward * min_dist
	var along := offset.dot(move)
	if along < 0.0:
		var len2 := move.length_squared()
		var gap := maxf(0.0, offset.length_squared() - r2)
		var disc := along * along - len2 * gap
		if disc > 0.0:
			var t := gap / (-along + sqrt(disc))
			if t < 1.0:
				offset += move * t
				move = (move * (1.0 - t)).slide(offset.normalized())
	var end_off := offset + move
	if end_off.length_squared() < r2:
		var dir := end_off.normalized()
		if dir.is_zero_approx():
			dir = Vector3.FORWARD
		end_off = dir * min_dist
	return Vector3(obstacle.x + end_off.x, goal.y, obstacle.z + end_off.z)


## 三维球体扫掠滑移避让（零重力用）：不穿透 (obstacle, min_dist)，保留切向滑行。
static func slide_around_3d(start: Vector3, goal: Vector3, obstacle: Vector3, min_dist: float) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var offset := start - obstacle
	var move := goal - start
	var r2 := min_dist * min_dist
	if offset.length_squared() < r2:
		var outward := offset.normalized()
		if outward.is_zero_approx():
			outward = -move.normalized() if not move.is_zero_approx() else Vector3.FORWARD
		offset = outward * min_dist
	var along := offset.dot(move)
	if along < 0.0:
		var len2 := move.length_squared()
		var gap := maxf(0.0, offset.length_squared() - r2)
		var disc := along * along - len2 * gap
		if disc > 0.0:
			var t := gap / (-along + sqrt(disc))
			if t < 1.0:
				offset += move * t
				move = (move * (1.0 - t)).slide(offset.normalized())
	var end_off := offset + move
	if end_off.length_squared() < r2:
		var dir := end_off.normalized()
		if dir.is_zero_approx():
			dir = Vector3.FORWARD
		end_off = dir * min_dist
	return obstacle + end_off


## 消除相对接近法向速度（防止零重力贴身后持续对撞穿模或弹飞）。
static func cancel_closing_velocity_3d(vel: Vector3, other_vel: Vector3, from_pos: Vector3, other_pos: Vector3) -> Vector3:
	var to_other := other_pos - from_pos
	if to_other.length_squared() < 1e-6:
		return vel
	var n := to_other.normalized()
	var closing := (vel - other_vel).dot(n)
	if closing > 0.0:
		return vel - n * closing
	return vel


static func _dome_height(enemy_h: float, min_dist: float) -> float:
	return clampf(min_dist * 0.72, 0.55, enemy_h * 0.42)


## 某高度处圆顶圆柱的有效水平分离半径（肩部以上向头顶平滑收窄，避免头顶空气平台）。
static func effective_separation_xz(player_pos: Vector3, enemy_gp: Vector3, enemy_h: float, min_dist: float) -> float:
	if min_dist <= 0.0 or enemy_h <= 0.0:
		return 0.0
	if player_pos.y >= enemy_gp.y + enemy_h - 0.02 or player_pos.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05:
		return 0.0
	var dome_h := _dome_height(enemy_h, min_dist)
	var dome_base_y := enemy_gp.y + enemy_h - dome_h
	if player_pos.y > dome_base_y:
		var v := clampf((player_pos.y - dome_base_y) / dome_h, 0.0, 1.0)
		return min_dist * sqrt(maxf(0.0, 1.0 - v * v))
	return min_dist


## 地面/台面敌人避让玩家：按圆顶轮廓检查垂直重叠并平滑避让，深重叠时渐进推开而不瞬移。
static func constrain_enemy_from_player_xz(start: Vector3, goal: Vector3, enemy_h: float,
		player_pos: Vector3, min_dist: float, ground_move := Callable(), max_push := 0.16) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var eff_goal := effective_separation_xz(player_pos, goal, enemy_h, min_dist)
	var eff_start := effective_separation_xz(player_pos, start, enemy_h, min_dist)
	var eff_dist := maxf(eff_goal, eff_start)
	if eff_dist <= 0.0:
		return goal
	var start_off := Vector3(start.x - player_pos.x, 0.0, start.z - player_pos.z)
	var safe := goal
	if start_off.length() < eff_dist - 0.04:
		var goal_off := Vector3(goal.x - player_pos.x, 0.0, goal.z - player_pos.z)
		var cur_d := goal_off.length()
		if cur_d >= eff_dist:
			return goal
		var dir := goal_off.normalized() if cur_d > 0.02 else (start_off.normalized() if start_off.length() > 0.02 else Vector3.FORWARD)
		var push := minf(eff_dist - cur_d, max_push)
		safe = Vector3(goal.x + dir.x * push, goal.y, goal.z + dir.z * push)
	else:
		safe = slide_around_xz(start, goal, player_pos, eff_dist)
	if ground_move.is_valid() and not safe.is_equal_approx(goal):
		safe = ground_move.call(start, safe)
	return safe


## 玩家与敌人 3D 分离与物理滑落/偏转：
## - 空中踩中/砸到敌人肩头时，沿圆顶曲面平滑滑落并偏转速度（带速度衰减）同时返回推开敌人的微推量，不水平瞬移。
## - 地面或侧面接触时做水平扫掠滑行（深重叠时平滑推离），不瞬移。
static func resolve_player_enemy_3d(start: Vector3, goal: Vector3, vel: Vector3,
		enemy_gp: Vector3, enemy_r: float, enemy_h: float, player_r: float,
		airborne: bool, dt: float, fallback_dir_xz := Vector3.FORWARD) -> Dictionary:
	var min_dist := player_r + enemy_r
	if enemy_r <= 0.0 or min_dist <= 0.0 or enemy_h <= 0.0:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	var top_y := enemy_gp.y + enemy_h
	if goal.y >= top_y - 0.02 and start.y >= top_y - 0.02:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	if goal.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05 and start.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

	var fb := Vector3(fallback_dir_xz.x, 0.0, fallback_dir_xz.z)
	fb = fb.normalized() if fb.length_squared() > 1e-6 else Vector3.FORWARD

	# 从下方跳起顶到高处敌人脚底：压住上升速度，不水平瞬移
	if start.y + PLAYER_HEIGHT <= enemy_gp.y + 0.12 and goal.y + PLAYER_HEIGHT > enemy_gp.y + 0.12:
		var under_r := Vector2(goal.x - enemy_gp.x, goal.z - enemy_gp.z).length()
		if under_r < min_dist * 0.92:
			var clamped_pos := Vector3(goal.x, enemy_gp.y - PLAYER_HEIGHT, goal.z)
			var out_v := vel
			out_v.y = minf(out_v.y, 0.0)
			return {"hit": true, "pos": clamped_pos, "vel": out_v, "nudge": Vector3.ZERO}
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

	var dome_h := _dome_height(enemy_h, min_dist)
	var dome_base_y := top_y - dome_h
	var dxz := Vector3(goal.x - enemy_gp.x, 0.0, goal.z - enemy_gp.z)
	var r_xz := dxz.length()
	var probe_pos := goal

	# 连续穿透保护：高速下落单帧从圆顶上方穿过 dome_base_y 时，先卡回圆顶表面做斜坡滑落
	if airborne and start.y >= dome_base_y - 0.05 and goal.y < dome_base_y and r_xz < min_dist:
		var u_g := clampf(r_xz / min_dist, 0.0, 1.0)
		var surf_y := dome_base_y + dome_h * sqrt(maxf(0.0, 1.0 - u_g * u_g))
		if start.y >= surf_y - 0.25:
			probe_pos.y = maxf(goal.y, surf_y - 0.04)

	if airborne and (probe_pos.y >= dome_base_y or (start.y >= dome_base_y - 0.05 and r_xz < min_dist)):
		var u := r_xz / min_dist
		var v := maxf(0.0, probe_pos.y - dome_base_y) / dome_h
		var s2 := u * u + v * v
		if s2 >= 1.0:
			return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

		var vel_xz := Vector3(vel.x, 0.0, vel.z)
		var start_xz := Vector3(start.x - enemy_gp.x, 0.0, start.z - enemy_gp.z)
		var dir_xz: Vector3
		if r_xz > 0.12:
			dir_xz = dxz / r_xz
		elif vel_xz.length_squared() > 0.04:
			dir_xz = vel_xz.normalized()
		elif start_xz.length_squared() > 0.0025:
			dir_xz = start_xz.normalized()
		else:
			dir_xz = fb

		var u_out: float
		var v_out: float
		if s2 > 1e-5:
			var inv_s := 1.0 / sqrt(s2)
			u_out = u * inv_s
			v_out = v * inv_s
		else:
			u_out = 0.14
			v_out = sqrt(1.0 - u_out * u_out)
		if u_out < 0.14:
			u_out = 0.14
			v_out = sqrt(1.0 - u_out * u_out)

		var new_r := u_out * min_dist
		var new_y := dome_base_y + v_out * dome_h
		var new_pos := Vector3(enemy_gp.x + dir_xz.x * new_r, new_y, enemy_gp.z + dir_xz.z * new_r)
		var h_shift := Vector3(new_pos.x - goal.x, 0.0, new_pos.z - goal.z)
		var max_h_shift := maxf(0.24, vel_xz.length() * maxf(dt, 0.016) + 6.0 * maxf(dt, 0.016))
		if h_shift.length() > max_h_shift:
			h_shift = h_shift.normalized() * max_h_shift
			new_pos.x = goal.x + h_shift.x
			new_pos.z = goal.z + h_shift.z

		var n := Vector3(dir_xz.x * (u_out / min_dist), v_out / dome_h, dir_xz.z * (u_out / min_dist)).normalized()
		var vn := vel.dot(n)
		var out_vel := vel
		if vn < 0.0:
			out_vel -= n * vn
		out_vel.x *= 0.82
		out_vel.z *= 0.82
		if out_vel.y < 0.0:
			out_vel.y *= 0.65
		var slide_speed := out_vel.x * dir_xz.x + out_vel.z * dir_xz.z
		var min_slide := lerpf(3.4, 5.2, clampf(u_out, 0.0, 1.0))
		if slide_speed < min_slide:
			var boost := min_slide - slide_speed
			out_vel.x += dir_xz.x * boost
			out_vel.z += dir_xz.z * boost
		var safe_dt := maxf(dt, 0.008)
		var nudge_mag := clampf(safe_dt * 4.0 + maxf(0.0, -vn) * safe_dt * 0.28, 0.02, 0.14)
		return {
			"hit": true,
			"pos": new_pos,
			"vel": _clamp_velocity(out_vel),
			"nudge": -dir_xz * nudge_mag,
		}

	# 地面或侧面柱体碰撞
	var start_off := Vector3(start.x - enemy_gp.x, 0.0, start.z - enemy_gp.z)
	if start_off.length() >= min_dist - 0.05:
		var slid := slide_around_xz(start, goal, enemy_gp, min_dist)
		if slid.is_equal_approx(goal):
			return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
		var n_xz := Vector3(slid.x - enemy_gp.x, 0.0, slid.z - enemy_gp.z)
		n_xz = n_xz.normalized() if n_xz.length_squared() > 1e-6 else fb
		var out_vel2 := vel
		var vn_xz := out_vel2.x * n_xz.x + out_vel2.z * n_xz.z
		var nudge := Vector3.ZERO
		if vn_xz < 0.0:
			out_vel2.x -= n_xz.x * vn_xz
			out_vel2.z -= n_xz.z * vn_xz
			out_vel2.x *= 0.92
			out_vel2.z *= 0.92
			var safe_dt2 := maxf(dt, 0.008)
			nudge = -n_xz * clampf(-vn_xz * safe_dt2 * 0.35, 0.01, 0.10)
		return {"hit": true, "pos": slid, "vel": out_vel2, "nudge": nudge}

	if r_xz >= min_dist:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	var dir2: Vector3
	if start_off.length_squared() > 0.0025:
		dir2 = start_off.normalized()
	elif r_xz > 0.05:
		dir2 = dxz / r_xz
	elif Vector2(vel.x, vel.z).length_squared() > 0.04:
		dir2 = Vector3(vel.x, 0.0, vel.z).normalized()
	else:
		dir2 = fb
	var safe_dt3 := maxf(dt, 0.008)
	var step_out := minf(min_dist - r_xz, maxf(0.18, 6.5 * safe_dt3))
	var pos_out := Vector3(goal.x + dir2.x * step_out, goal.y, goal.z + dir2.z * step_out)
	var out_vel3 := vel
	var vn3 := out_vel3.x * dir2.x + out_vel3.z * dir2.z
	if vn3 < 0.0:
		out_vel3.x -= dir2.x * vn3
		out_vel3.z -= dir2.z * vn3
	var nudge3 := -dir2 * clampf(safe_dt3 * 4.5 + maxf(0.0, -vn3) * safe_dt3 * 0.25, 0.02, 0.12)
	return {"hit": true, "pos": pos_out, "vel": out_vel3, "nudge": nudge3}


static func _clamp_velocity(v: Vector3) -> Vector3:
	return Vector3(clampf(v.x, -45.0, 45.0), clampf(v.y, -50.0, 35.0), clampf(v.z, -45.0, 45.0))
