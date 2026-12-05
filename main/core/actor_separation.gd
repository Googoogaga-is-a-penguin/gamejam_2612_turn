extends RefCounted
## 双向防重叠工具：玩家与敌人在地面/跳台/零重力下均按身体半径与高度互不穿模。

const PLAYER_RADIUS := 1.05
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


## 地面/台面敌人避让玩家：检查垂直重叠后做水平滑移，并再过一遍地面/车顶合法移动约束。
static func constrain_enemy_from_player_xz(start: Vector3, goal: Vector3, enemy_h: float,
		player_pos: Vector3, min_dist: float, ground_move := Callable()) -> Vector3:
	if min_dist <= 0.0:
		return goal
	if not vertical_overlaps(goal, enemy_h, player_pos, PLAYER_HEIGHT) \
			and not vertical_overlaps(start, enemy_h, player_pos, PLAYER_HEIGHT):
		return goal
	var safe := slide_around_xz(start, goal, player_pos, min_dist)
	if ground_move.is_valid() and not safe.is_equal_approx(goal):
		safe = ground_move.call(start, safe)
	return safe
