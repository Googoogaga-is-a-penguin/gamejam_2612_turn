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

const MAX_AVOIDS_PER_CAR := 3
const MAX_AVOID_LAT_M := 3.2
const MAX_AVOID_Y_M := 3.0
const MAX_DODGE_LAT_M := 4.5
const MIN_DODGE_Y_M := -10.0
const MAX_DODGE_Y_M := 24.0

var lane := 0
var lane_z := 2016.0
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
var _last_time := 0.0
var _prev_dt := 0.0
var _skip_accel_ticks := 2
var auto_wrap := true
var route_kind := "feeder"
var is_loop := false
var flow_index: int = -1
var desired_speed_mps := 32.0
var current_speed_mps := 32.0
var paint_color := Color(0.2, 0.3, 0.4)

var avoid_count: int = 0
var avoid_active := false
var avoid_t := 0.0
var avoid_dur := 2.8
var avoid_lat_amp := 0.0
var avoid_y_amp := 0.0
var avoid_cooldown := 0.0
var dodge_lat_m := 0.0
var dodge_y_m := 0.0
var dodge_lat_target := 0.0
var dodge_y_target := 0.0
var dodge_lat_vel := 0.0
var dodge_y_vel := 0.0
var dodge_hold_t := 0.0
var dodge_used := false
var just_teleported := false

var prev_transform := Transform3D.IDENTITY
var curr_transform := Transform3D.IDENTITY
var world_velocity := Vector3.ZERO
var prev_world_vel_m := Vector3.ZERO
var curr_world_vel_m := Vector3.ZERO
var inst_accel_mps2 := 0.0
var step_delta := Vector3.ZERO
var yaw_delta := 0.0
var _curr_yaw := 0.0
var _prev_yaw := 0.0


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
	lane_z = 2016.0 + lat_m
	lane_offset = (h - 0.5) * 0.16
	lane_offset_target = lane_offset
	base_y = 62.0 + y_off_m
	flow_s = s_m
	flow_x = s_m
	_path = path
	direction = dir
	bob_phase = float(serial) * 0.73
	avoid_count = 0
	avoid_active = false
	avoid_t = 0.0
	avoid_dur = 2.8
	avoid_lat_amp = 0.0
	avoid_y_amp = 0.0
	avoid_cooldown = 0.0
	dodge_lat_m = 0.0
	dodge_y_m = 0.0
	dodge_lat_target = 0.0
	dodge_y_target = 0.0
	dodge_lat_vel = 0.0
	dodge_y_vel = 0.0
	dodge_hold_t = 0.0
	dodge_used = false
	just_teleported = true
	car_id = "flow_%d_%d" % [lane, serial]
	name = "FlowCar_%d_%d" % [lane, serial]
	visible = true
	is_loop = (route_kind == "loop")
	refresh_position(0.0)
	_prev_yaw = _curr_yaw
	prev_transform = curr_transform
	world_velocity = Vector3.ZERO
	if _path != null and _path.has_method("is_ready") and _path.is_ready():
		var tan0: Vector3 = (_path.sample_at(flow_s)["tangent"] as Vector3) * direction
		if tan0.length_squared() > 1e-6:
			curr_world_vel_m = tan0.normalized() * current_speed_mps
		else:
			curr_world_vel_m = Vector3(direction * current_speed_mps, 0.0, 0.0)
	else:
		curr_world_vel_m = Vector3(direction * current_speed_mps, 0.0, 0.0)
	prev_world_vel_m = curr_world_vel_m
	inst_accel_mps2 = 0.0
	step_delta = Vector3.ZERO
	yaw_delta = 0.0


func start_avoidance(lat_amp: float, y_amp: float, dur := 2.8) -> bool:
	if avoid_count >= MAX_AVOIDS_PER_CAR or avoid_active:
		return false
	avoid_active = true
	avoid_t = 0.0
	avoid_dur = clampf(dur, 2.4, 3.2)
	avoid_lat_amp = clampf(lat_amp, -MAX_AVOID_LAT_M, MAX_AVOID_LAT_M)
	avoid_y_amp = clampf(y_amp, -MAX_AVOID_Y_M, MAX_AVOID_Y_M)
	avoid_count += 1
	return true


func avoid_offsets_at(t_val: float) -> Vector2:
	if not avoid_active or avoid_dur <= 0.001:
		return Vector2.ZERO
	var u := clampf(t_val / avoid_dur, 0.0, 1.0)
	var s := sin(PI * u)
	var bump := s * s
	return Vector2(avoid_lat_amp * bump, avoid_y_amp * bump)


func switch_path(new_path: RefCounted, new_s: float, new_kind: String) -> void:
	_path = new_path
	flow_s = new_s
	route_kind = new_kind
	is_loop = (new_kind == "loop")


func advance(dt: float, _x_min: float, _x_max: float, time: float) -> void:
	advance_opt(dt, time, true, true)


static func _step_dodge_axis(val: float, vel: float, target: float, max_v: float, accel: float, dt: float) -> Vector2:
	var err := target - val
	if absf(err) < 0.002 and absf(vel) < 0.05:
		return Vector2(target, 0.0)
	var stop_spd := sqrt(2.0 * accel * absf(err))
	var des_v := signf(err) * minf(max_v, minf(stop_spd, absf(err) / maxf(dt, 0.001)))
	var next_vel := move_toward(vel, des_v, accel * dt)
	var next_val := val + next_vel * dt
	if (err > 0.0 and next_val > target) or (err < 0.0 and next_val < target):
		next_val = target
		next_vel = 0.0
	return Vector2(next_val, next_vel)


func advance_s_only(dt: float) -> void:
	flow_s += direction * current_speed_mps * dt
	if auto_wrap and _path != null and _path.has_method("is_ready") and _path.is_ready():
		var total_len: float = float(_path.total_length)
		if total_len > 1.0 and (flow_s >= total_len or flow_s < 0.0):
			flow_s = fposmod(flow_s, total_len)
			_on_wrap()
	if lane_offset != lane_offset_target:
		lane_offset = move_toward(lane_offset, lane_offset_target, 0.55 * dt)
	if dodge_hold_t > 0.0:
		dodge_hold_t = maxf(0.0, dodge_hold_t - dt)
	if dodge_hold_t <= 0.0:
		if dodge_lat_target != 0.0:
			dodge_lat_target = move_toward(dodge_lat_target, 0.0, 4.0 * dt)
		if dodge_y_target != 0.0:
			dodge_y_target = move_toward(dodge_y_target, 0.0, 4.0 * dt)
	if dodge_lat_m != 0.0 or dodge_lat_target != 0.0 or dodge_lat_vel != 0.0:
		var lat_st := _step_dodge_axis(dodge_lat_m, dodge_lat_vel, clampf(dodge_lat_target, -MAX_DODGE_LAT_M, MAX_DODGE_LAT_M), 5.5, 24.0, dt)
		dodge_lat_m = clampf(lat_st.x, -MAX_DODGE_LAT_M, MAX_DODGE_LAT_M)
		dodge_lat_vel = lat_st.y
	if dodge_y_m != 0.0 or dodge_y_target != 0.0 or dodge_y_vel != 0.0:
		var y_st := _step_dodge_axis(dodge_y_m, dodge_y_vel, clampf(dodge_y_target, MIN_DODGE_Y_M, MAX_DODGE_Y_M), 9.0, 28.0, dt)
		dodge_y_m = clampf(y_st.x, MIN_DODGE_Y_M, MAX_DODGE_Y_M)
		dodge_y_vel = y_st.y
	if avoid_cooldown > 0.0:
		avoid_cooldown = maxf(0.0, avoid_cooldown - dt)
	if avoid_active:
		avoid_t += dt
		if avoid_t >= avoid_dur:
			avoid_active = false
			avoid_t = 0.0
			avoid_lat_amp = 0.0
			avoid_y_amp = 0.0
			avoid_cooldown = 16.0


func advance_opt(dt: float, time: float, sync_node_xf := true, update_motion := true) -> void:
	advance_s_only(dt)
	prev_transform = curr_transform
	refresh_position(time, sync_node_xf)
	if update_motion:
		recompute_motion(dt)


func recompute_motion(dt: float) -> void:
	var delta_world := curr_transform.origin - prev_transform.origin
	step_delta = Vector3(delta_world.x, 0.0, delta_world.z)
	if just_teleported:
		var dbob_dt := cos(_last_time * 1.35 + bob_phase) * (0.08 * 1.35) + cos(_last_time * 3.1 + bob_phase * 1.7) * (0.025 * 3.1)
		var fallback_v := (-curr_transform.basis.z).normalized() * current_speed_mps + Vector3(0.0, dbob_dt, 0.0)
		var vel_v := (delta_world * (1.0 / (U * dt))) if (dt > 0.0001 and delta_world.length_squared() > 1e-8) else fallback_v
		curr_world_vel_m = vel_v
		prev_world_vel_m = vel_v
		world_velocity = vel_v * U
		inst_accel_mps2 = 0.0
		yaw_delta = 0.0
		_prev_yaw = _curr_yaw
		_prev_dt = dt
		_skip_accel_ticks = 2
		just_teleported = false
		return
	if dt > 0.0001:
		var inv_dt := 1.0 / dt
		world_velocity = step_delta * inv_dt
		prev_world_vel_m = curr_world_vel_m
		curr_world_vel_m = delta_world * (inv_dt / U)
		if _skip_accel_ticks > 0 or (_prev_dt > 0.0001 and absf(dt - _prev_dt) > 0.012):
			if _skip_accel_ticks > 0:
				_skip_accel_ticks -= 1
			prev_world_vel_m = curr_world_vel_m
			inst_accel_mps2 = 0.0
		else:
			inst_accel_mps2 = (curr_world_vel_m - prev_world_vel_m).length() * inv_dt
		yaw_delta = wrapf(_curr_yaw - _prev_yaw, -PI, PI)
		_prev_dt = dt
	else:
		world_velocity = Vector3.ZERO
		inst_accel_mps2 = 0.0
		yaw_delta = 0.0


func _on_wrap() -> void:
	var h := fposmod(flow_s * 0.017 + float(lane) * 0.37, 1.0)
	lane_offset_target = (h - 0.5) * 0.16


func refresh_with_sample(pt: Vector3, tan: Vector3, time: float, sync_node_xf := true) -> void:
	_last_time = time
	_prev_yaw = _curr_yaw
	var bob := sin(time * 1.35 + bob_phase) * 0.08 + sin(time * 3.1 + bob_phase * 1.7) * 0.025
	var av_lat := 0.0
	var av_y := 0.0
	if avoid_active and avoid_dur > 0.001:
		var u := clampf(avoid_t / avoid_dur, 0.0, 1.0)
		var s := sin(PI * u)
		var bump := s * s
		av_lat = avoid_lat_amp * bump
		av_y = avoid_y_amp * bump
	var r_x := -tan.z
	var r_z := tan.x
	var r_len2 := r_x * r_x + r_z * r_z
	var fx: float
	var fz: float
	if r_len2 < 1e-6:
		r_x = 1.0
		r_z = 0.0
		fx = direction
		fz = 0.0
	else:
		var r_inv := 1.0 / sqrt(r_len2)
		r_x *= r_inv
		r_z *= r_inv
		fx = r_z * direction
		fz = -r_x * direction
	var lat_tot := lateral_m + lane_offset + av_lat + dodge_lat_m
	var y_tot := y_offset + bob + av_y + dodge_y_m
	var pos_u := Vector3((pt.x + r_x * lat_tot) * U, (pt.y + y_tot) * U, (pt.z + r_z * lat_tot) * U)
	# Keep deck strictly horizontal (pitch = 0, roll = 0) with direct translation on climbs/descents.
	var basis := Basis(Vector3(-fz, 0.0, fx), Vector3(0.0, 1.0, 0.0), Vector3(-fx, 0.0, -fz))
	_curr_yaw = atan2(fx, fz)
	curr_transform = Transform3D(basis, pos_u)
	if sync_node_xf:
		global_transform = curr_transform


func refresh_position(time: float, sync_node_xf := true) -> void:
	_last_time = time
	var bob := sin(time * 1.35 + bob_phase) * 0.08 + sin(time * 3.1 + bob_phase * 1.7) * 0.025
	var avoid_off := avoid_offsets_at(avoid_t) if avoid_active else Vector2.ZERO
	var pos_m: Vector3
	var fx := direction
	var fz := 0.0
	if _path != null and _path.is_ready():
		var sm: Dictionary = _path.sample_at(flow_s)
		var pt: Vector3 = sm["pos"]
		var tan: Vector3 = sm["tangent"]
		var r_x := -tan.z
		var r_z := tan.x
		var r_len2 := r_x * r_x + r_z * r_z
		if r_len2 < 1e-6:
			r_x = 1.0
			r_z = 0.0
		else:
			var r_inv := 1.0 / sqrt(r_len2)
			r_x *= r_inv
			r_z *= r_inv
		var lat_tot := lateral_m + lane_offset + avoid_off.x + dodge_lat_m
		pos_m = Vector3(pt.x + r_x * lat_tot, pt.y + y_offset + bob + avoid_off.y + dodge_y_m, pt.z + r_z * lat_tot)
		fx = tan.x * direction
		fz = tan.z * direction
		var f_len2 := fx * fx + fz * fz
		if f_len2 < 1e-6:
			fx = direction
			fz = 0.0
		else:
			var f_inv := 1.0 / sqrt(f_len2)
			fx *= f_inv
			fz *= f_inv
	else:
		pos_m = Vector3(flow_x, base_y + bob + avoid_off.y + dodge_y_m, lane_z + lane_offset + avoid_off.x + dodge_lat_m)
	# Keep deck strictly horizontal (pitch = 0, roll = 0) with direct translation on climbs/descents.
	var basis := Basis(Vector3(-fz, 0.0, fx), Vector3(0.0, 1.0, 0.0), Vector3(-fx, 0.0, -fz))
	_curr_yaw = atan2(fx, fz)
	curr_transform = Transform3D(basis, pos_m * U)
	if sync_node_xf:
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
