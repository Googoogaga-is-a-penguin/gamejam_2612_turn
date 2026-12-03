extends Node3D
## One car of the continuous river traffic field.
##
## Lightweight transform/platform node; the flow manager renders all cars via
## MultiMeshes and updates speed / light state.  Same deck contract as
## traffic_car.gd (root origin = deck top centre, local -Z = forward).

const U := 1.0 / 0.547
const KINDS := {
	"truck": {"size": Vector2(8.8, 16.0), "height": 4.6, "speed": 40.0},
	"police": {"size": Vector2(8.4, 13.4), "height": 3.4, "speed": 50.0},
	"luxury": {"size": Vector2(3.2, 6.0), "height": 1.8, "speed": 56.0},
	"sedan": {"size": Vector2(3.2, 6.2), "height": 2.2, "speed": 52.0},
	"cargo_truck": {"size": Vector2(4.2, 11.5), "height": 3.6, "speed": 42.0},
	"sedan_normal": {"size": Vector2(2.4, 4.8), "height": 1.5, "speed": 53.0},
	"sedan_luxury": {"size": Vector2(2.6, 5.4), "height": 1.35, "speed": 57.0},
	"police_car": {"size": Vector2(4.6, 7.2), "height": 2.2, "speed": 51.0},
}
const PAINT := [
	Color(0.075, 0.200, 0.340), Color(0.040, 0.250, 0.235), Color(0.250, 0.075, 0.170),
	Color(0.320, 0.170, 0.055), Color(0.275, 0.300, 0.335), Color(0.125, 0.095, 0.235),
	Color(0.230, 0.055, 0.065), Color(0.090, 0.220, 0.115), Color(0.270, 0.225, 0.075),
	Color(0.075, 0.085, 0.115),
]

var vehicle_kind := "truck"
var deck_size_m := Vector2(8.6, 15.0)
var deck_half_m := Vector2(4.3, 7.5)
var deck_height_m := 4.6
var deck_half := Vector2.ZERO
var deck_height := 0.0

var car_id := ""
var group := "flow"
var combat_scale := 1.0
var is_target := false
var boarding := false
var enemy_plan := ""
var marker_color := Color.WHITE
var engine_power := 0.7

var lane := 0
var lane_z := 2009.5
var lateral_m := 0.0
var y_offset := 0.0
var lane_offset := 0.0
var lane_offset_target := 0.0
var direction := 1.0
var base_y := 62.0
var bob_phase := 0.0
var flow_x := 0.0
var flow_s := 0.0
var _path: RefCounted = null
var auto_wrap := true
var route_kind := "feeder"
var desired_speed_mps := 32.0
var current_speed_mps := 32.0
var paint_color := Color(0.2, 0.3, 0.4)

var prev_transform := Transform3D.IDENTITY
var curr_transform := Transform3D.IDENTITY
var world_velocity := Vector3.ZERO
var step_delta := Vector3.ZERO
var yaw_delta := 0.0


func setup(kind: String, lane_index: int, lat_m: float, y_off_m: float, s_m: float,
		dir: float, serial: int, path: RefCounted = null, cruise_speed_mps := -1.0) -> void:
	vehicle_kind = kind
	var def: Dictionary = KINDS.get(kind, KINDS["truck"])
	deck_size_m = def["size"]
	deck_height_m = float(def["height"])
	deck_half_m = deck_size_m * 0.5
	deck_half = deck_half_m * U
	deck_height = deck_height_m * U
	var h := float((serial * 1103515245 + 12345) & 0x7fffffff) / 2147483647.0
	if cruise_speed_mps > 0.0:
		desired_speed_mps = cruise_speed_mps * lerpf(0.985, 1.015, h)
	else:
		var base_speed := float(def["speed"])
		desired_speed_mps = base_speed * lerpf(0.92, 1.08, h)
	current_speed_mps = desired_speed_mps
	paint_color = PAINT[absi(serial * 7 + lane_index * 3) % PAINT.size()]
	lane = lane_index
	lateral_m = lat_m
	y_offset = y_off_m
	lane_z = 2000.0 + lat_m
	lane_offset = (h - 0.5) * 0.42
	lane_offset_target = lane_offset
	base_y = 62.0 + y_off_m
	flow_s = s_m
	flow_x = s_m
	_path = path
	direction = dir
	bob_phase = float(serial) * 0.73
	car_id = "flow_%d_%d" % [lane, serial]
	name = "FlowCar_%d_%d" % [lane, serial]
	visible = true
	refresh_position(0.0)
	prev_transform = curr_transform
	world_velocity = Vector3.ZERO
	step_delta = Vector3.ZERO
	yaw_delta = 0.0


func switch_path(new_path: RefCounted, new_s: float, new_kind: String) -> void:
	_path = new_path
	flow_s = new_s
	route_kind = new_kind


func advance(dt: float, _x_min: float, _x_max: float, time: float) -> void:
	var total_len: float = _path.total_length if (_path != null and _path.has_method("is_ready") and _path.is_ready()) else 0.0
	flow_s += direction * current_speed_mps * dt
	if auto_wrap and total_len > 1.0:
		if flow_s >= total_len or flow_s < 0.0:
			flow_s = fposmod(flow_s, total_len)
			_on_wrap()
	lane_offset = move_toward(lane_offset, lane_offset_target, 0.55 * dt)
	prev_transform = curr_transform
	refresh_position(time)
	recompute_motion(dt)


func recompute_motion(dt: float) -> void:
	step_delta = Vector3(curr_transform.origin.x - prev_transform.origin.x, 0.0, curr_transform.origin.z - prev_transform.origin.z)
	if dt > 0.0001:
		world_velocity = step_delta / dt
		var prev_yaw := atan2(-prev_transform.basis.z.x, -prev_transform.basis.z.z)
		var curr_yaw := atan2(-curr_transform.basis.z.x, -curr_transform.basis.z.z)
		yaw_delta = wrapf(curr_yaw - prev_yaw, -PI, PI)
	else:
		world_velocity = Vector3.ZERO
		yaw_delta = 0.0


func _on_wrap() -> void:
	var h := fposmod(flow_s * 0.017 + float(lane) * 0.37, 1.0)
	lane_offset_target = (h - 0.5) * 0.65


func refresh_position(time: float) -> void:
	var bob := sin(time * 1.35 + bob_phase) * 0.08 + sin(time * 3.1 + bob_phase * 1.7) * 0.025
	var pos_m: Vector3
	var fwd: Vector3
	var curv := 0.0
	if _path != null and _path.is_ready():
		var sm: Dictionary = _path.sample_at(flow_s)
		var pt: Vector3 = sm["pos"]
		var tan: Vector3 = sm["tangent"]
		var right := Vector3(-tan.z, 0.0, tan.x)
		if right.length_squared() < 1e-6:
			right = Vector3.RIGHT
		right = right.normalized()
		pos_m = pt + right * (lateral_m + lane_offset) + Vector3(0.0, y_offset + bob, 0.0)
		fwd = (tan * direction).normalized()
		curv = float(sm.get("curvature", 0.0)) * direction
	else:
		pos_m = Vector3(flow_x, base_y + bob, lane_z + lane_offset)
		fwd = Vector3(direction, 0.0, 0.0)
	var basis := Basis.looking_at(fwd, Vector3.UP)
	var bank := clampf(-curv * current_speed_mps * current_speed_mps * 0.008, -0.055, 0.055)
	basis = basis * Basis(Vector3(0, 0, 1), bank)
	var pos := pos_m * U
	curr_transform = Transform3D(basis, pos)
	global_transform = curr_transform


func deck_transform() -> Transform3D:
	return curr_transform


func contains_point(p_world: Vector3, margin_m := 0.7) -> bool:
	var l := (curr_transform.affine_inverse() * p_world) / U
	if absf(l.x) > deck_half_m.x + margin_m:
		return false
	if absf(l.z) > deck_half_m.y + margin_m:
		return false
	return l.y >= -2.4 and l.y <= 2.2


func near_point(p_world: Vector3, above_m: float, lateral_m: float) -> bool:
	var l := (curr_transform.affine_inverse() * p_world) / U
	if absf(l.x) > deck_half_m.x + lateral_m:
		return false
	if absf(l.z) > deck_half_m.y + lateral_m:
		return false
	return l.y >= -3.0 and l.y <= above_m


func set_lod(_level: int) -> void:
	pass


func set_engine(_power: float) -> void:
	pass
