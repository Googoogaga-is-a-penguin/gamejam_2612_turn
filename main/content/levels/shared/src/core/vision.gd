extends RefCounted
class_name Vision
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## 「你看见了吗」——本 demo 的核心判定。
##
## 规则（用户定的）：只按相机画面算，零余量。敌人包围球必须**完全落在画面之外**
## 才算「看不见」：只要球体与视锥体有任意交集，就算被看见（精确身体部位
## 判定进一步在部分相交时落到 BodyVision 网格级裁切）。
##
## 这个判定同时驱动三件事：
##   小怪  —— 被看见时 100% 格挡你的攻击
##   远程怪 —— 弹反瞬间正对它 → 它补射一箭打掉你的弹回箭
##   大怪  —— 被看见即激光秒杀

const BodyVision = preload("res://core/body_vision.gd")


static func fully_offscreen(cam: Camera3D, center: Vector3, radius: float) -> bool:
	return not BodyVision.sphere_intersects_frustum(cam, center, radius)


## 反过来：「画面里有人能看见某个点」——给 boss 激光/小怪格挡用同一套
static func is_visible(cam: Camera3D, center: Vector3, radius: float) -> bool:
	return not fully_offscreen(cam, center, radius)


## 视线是否被墙段挡住（2D 俯视），可选功能，由 rules.vision_occlusion 开关
static func los_blocked_2d(a: Vector2, b: Vector2, wall_segments: Array) -> bool:
	if wall_segments.is_empty():
		return false
	var tn := TurnNativeBridge.inst()
	if tn != null:
		return bool(tn.los_blocked_2d(a.x, a.y, b.x, b.y, TurnNativeBridge.get_walls_f32(wall_segments)))
	for w in wall_segments:
		var p0: Vector2 = w["a"]
		var p1: Vector2 = w["b"]
		if _segments_cross(a, b, p0, p1):
			return true
	return false


static func _segments_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var r := b - a
	var s := d - c
	var denom := r.x * s.y - r.y * s.x
	if absf(denom) < 1e-6:
		return false
	var t := ((c - a).x * s.y - (c - a).y * s.x) / denom
	var u := ((c - a).x * r.y - (c - a).y * r.x) / denom
	return t > 0.001 and t < 0.999 and u > 0.001 and u < 0.999
