class_name RooftopTrafficManager
extends Node3D
## 3D Cyber-City Aerial Traffic & Combat Police State Machine for rooftop_parkour.
##
## World coordinate convention:
##   U = 1.0 / 0.547  (1 m = 1.82815356 u, M_PER_UNIT = 0.547)
##   Building 3 north jump edge: X = +19.5 m, Y = 76.5 m, Z = -180.4 m
##   River zone: Z in [-2000 m, -1000 m] (river bend reaches Z ~ -260 m, water Y = -12.0 m)
##   Uptown zone: Z in [-5000 m, -2000 m], central spire at (0, 0, -3500 m) with 60m x 60m deck at Y = 260.0 m
##   Volumetric cloud layer: Y in [92.0 m, 125.0 m]

const M_PER_UNIT: float = 0.547
const U: float = 1.0 / M_PER_UNIT

const _Factory := preload("vehicle_factory.gd")
const _JumpReach := preload("../util/jump_reach.gd")

# LOD & visibility culling thresholds (in meters)
const LOD0_MAX_DIST_M: float = 90.0
const LOD1_MAX_DIST_M: float = 180.0
const MAX_VISIBLE_DIST_M: float = 300.0
const MAX_VISIBLE_TRAFFIC_CARS: int = 20

# Police / Blue Target state machine phases
enum BluePoliceState {
	INACTIVE,
	APPROACH_RIVER_OR_UPTOWN, # Entering main loop & escorting near player for boarding
	LOOP_60M,                 # Orbiting on 60m main loop waiting for player to board
	LOOP_HIGH_95M,            # Player boarded -> ascended to 90-110m upper loop around central spire
	ASCENDING_TO_SPIRE,       # Wave 3 cleared -> climbing through 92-125m clouds to (0, 260m, -3500m)
	DOCKED_AT_SPIRE,          # Docked flush with 260.0m 60m x 60m summit platform edge
}


class HoverCar extends RefCounted:
	var id: int = 0
	var vehicle_type: String = "sedan_normal"
	var role: String = "main" # "main", "bg_parallel_a", "bg_parallel_b", "bg_cross", "police_red", "police_blue"
	var is_rideable: bool = true
	var is_target_blue: bool = false
	var node: Node3D = null
	var lod_level: int = 0

	# Path following state (all path points stored in world units u)
	var lane_id: String = "main_loop"
	var dist_u: float = 0.0
	var speed_mps: float = 16.0
	var yaw_rad: float = 0.0
	var pos_u: Vector3 = Vector3.ZERO
	var prev_pos_u: Vector3 = Vector3.ZERO
	var frame_delta_u: Vector3 = Vector3.ZERO

	# Deck metadata (in world units u)
	var deck_y_u: float = 0.0
	var half_x_u: float = 0.0
	var half_z_u: float = 0.0
	var plat_idx: int = -1

	# Custom flight state (used by police state machine)
	var police_state: int = BluePoliceState.INACTIVE
	var custom_pos_u: Vector3 = Vector3.ZERO
	var custom_yaw_rad: float = 0.0
	var state_t: float = 0.0
	var orbit_angle: float = 0.0
	var ascent_start_pos_u: Vector3 = Vector3.ZERO


var _arena: Dictionary = {}
var _lanes: Dictionary = {} # lane_id -> { "pts": PackedVector3Array, "cum_u": PackedFloat32Array, "total_u": float, "closed": bool }
var _cars: Array[HoverCar] = []
var _rideable_cars: Array[HoverCar] = []
var _plat_to_car: Dictionary = {} # plat_idx -> HoverCar
var _next_car_id: int = 1

var _river_police: HoverCar = null
var _uptown_police: Array[HoverCar] = []
var _blue_police: HoverCar = null
var _final_wave_police: Array[HoverCar] = []
var _blue_state: int = BluePoliceState.INACTIVE
var _sim_time: float = 0.0


static func _m(meters: float) -> float:
	return meters * U


static func _mv(x_m: float, y_m: float, z_m: float) -> Vector3:
	return Vector3(x_m * U, y_m * U, z_m * U)


## Initializes all aerial lanes, spawns main rideable traffic + background traffic,
## and registers rideable vehicle decks into arena["platforms"].
func setup(arena: Dictionary) -> void:
	clear()
	_arena = arena
	if not _arena.has("platforms"):
		_arena["platforms"] = []

	_build_all_lanes()
	_spawn_main_traffic()
	_spawn_background_traffic()


## Clears all spawned vehicles and resets state.
func clear() -> void:
	for car in _cars:
		if is_instance_valid(car.node):
			car.node.queue_free()
	_cars.clear()
	_rideable_cars.clear()
	_plat_to_car.clear()
	_lanes.clear()
	_river_police = null
	_uptown_police.clear()
	_blue_police = null
	_final_wave_police.clear()
	_blue_state = BluePoliceState.INACTIVE
	_next_car_id = 1
	_sim_time = 0.0


# =============================================================================
# LANE CONSTRUCTION (ALIGNED TO BUILDING 3, RIVER & UPTOWN SPIRE)
# =============================================================================

func _build_all_lanes() -> void:
	# 1. Main Boarding + Cross-River Approach Lane (open spline leading seamlessly into Uptown 60m loop)
	#    Building 3 north jump edge is at (+19.5m, 76.5m, -180.4m).
	#    Cars pass beneath & north of the edge at Z = -191.5m, Y = 70.5m (dy = -6.0m, dz = 11.1m),
	#    leaving Building 3's sightline to the river reflections completely unobstructed, then curve
	#    north across the river (Z = -260m..-2000m) inside X in [-120m, +120m] to join the 60m uptown loop.
	var approach_pts_m: Array[Vector3] = [
		Vector3( 110.0, 70.5, -191.5),
		Vector3(  52.0, 70.5, -191.5),
		Vector3(  19.5, 70.5, -191.5), # Boarding window below Building 3 north edge
		Vector3( -18.0, 70.5, -191.5),
		Vector3( -58.0, 69.0, -210.0),
		Vector3( -84.0, 66.5, -260.0), # Entering river bend
		Vector3( -72.0, 64.0, -520.0),
		Vector3(  24.0, 62.0, -980.0),
		Vector3(  88.0, 60.5, -1480.0),
		Vector3(  45.0, 60.0, -1920.0),
		Vector3(  -40.0, 60.0, -2120.0), # Joins Uptown 60m loop near south-west entry
	]
	_register_lane("main_approach", approach_pts_m, false)

	# 2. Uptown 60m Closed Combat Loop (Z in [-2120m, -3080m], X in [-240m, +240m])
	#    Weaves around multiple uptown skyscrapers at Y = 60.0m while explicitly avoiding
	#    the central spire at (0, 0, -3500m).
	var loop_60_pts_m: Array[Vector3] = [
		Vector3( -120.0, 60.0, -2120.0),
		Vector3( -235.0, 60.0, -2220.0),
		Vector3( -245.0, 60.0, -2520.0),
		Vector3( -230.0, 60.0, -2880.0),
		Vector3( -135.0, 60.0, -3060.0),
		Vector3(    0.0, 60.0, -3080.0), # North turn-around (420m south of central spire)
		Vector3(  145.0, 60.0, -3060.0),
		Vector3(  235.0, 60.0, -2860.0),
		Vector3(  245.0, 60.0, -2480.0),
		Vector3(  220.0, 60.0, -2180.0),
		Vector3(   80.0, 60.0, -2110.0),
		Vector3(  -40.0, 60.0, -2120.0),
	]
	_register_lane("main_loop", loop_60_pts_m, true)

	# 3. Uptown High Loop (Y = 96m..106m, closer to central spire (0, -3500m) for Phase 2 combat)
	#    Remains outside the central spire 60x60m footprint and below the 260m summit until Wave 3 clears.
	var loop_high_pts_m: Array[Vector3] = [
		Vector3( -185.0,  96.0, -2960.0),
		Vector3( -210.0, 102.0, -3350.0),
		Vector3( -170.0, 108.0, -3720.0),
		Vector3(    0.0, 110.0, -3840.0),
		Vector3(  175.0, 106.0, -3710.0),
		Vector3(  215.0, 100.0, -3340.0),
		Vector3(  180.0,  96.0, -2980.0),
		Vector3(    0.0,  94.0, -2900.0),
	]
	_register_lane("high_loop", loop_high_pts_m, true)

	# 4. Background Parallel Bifurcated Lanes (> 40m horizontal separation from main lanes, unjumpable)
	var bg_west_pts_m: Array[Vector3] = [
		Vector3(-190.0, 52.0,  -220.0),
		Vector3(-220.0, 50.0,  -950.0),
		Vector3(-340.0, 48.0, -1850.0),
		Vector3(-380.0, 54.0, -2450.0),
		Vector3(-370.0, 56.0, -3250.0),
		Vector3(-320.0, 54.0, -4100.0),
		Vector3(-180.0, 52.0, -4350.0),
		Vector3(-135.0, 50.0, -3350.0),
		Vector3(-140.0, 52.0, -2100.0),
		Vector3(-145.0, 52.0, -1050.0),
	]
	_register_lane("bg_parallel_west", bg_west_pts_m, true)

	var bg_east_pts_m: Array[Vector3] = [
		Vector3( 195.0, 68.0,  -240.0),
		Vector3( 235.0, 66.0, -1050.0),
		Vector3( 345.0, 68.0, -1950.0),
		Vector3( 390.0, 72.0, -2650.0),
		Vector3( 365.0, 74.0, -3450.0),
		Vector3( 310.0, 72.0, -4200.0),
		Vector3( 175.0, 68.0, -4300.0),
		Vector3( 140.0, 68.0, -3300.0),
		Vector3( 150.0, 68.0, -2150.0),
		Vector3( 155.0, 68.0, -1100.0),
	]
	_register_lane("bg_parallel_east", bg_east_pts_m, true)

	# 5. Background Perpendicular Cross-Traffic Lane (Y = 82.0m above the 60m main loop, safely separated)
	var bg_cross_pts_m: Array[Vector3] = [
		Vector3(-480.0, 82.0, -2580.0),
		Vector3( 480.0, 82.0, -2580.0),
		Vector3( 480.0, 82.0, -2820.0),
		Vector3(-480.0, 82.0, -2820.0),
	]
	_register_lane("bg_cross", bg_cross_pts_m, true)


func _register_lane(lane_id: String, pts_m: Array[Vector3], closed: bool) -> void:
	var pts_u := PackedVector3Array()
	for p_m in pts_m:
		pts_u.append(p_m * U)

	var cum_u := PackedFloat32Array()
	cum_u.append(0.0)
	var total: float = 0.0
	var seg_count: int = pts_u.size() if closed else (pts_u.size() - 1)
	for i in seg_count:
		var a: Vector3 = pts_u[i]
		var b: Vector3 = pts_u[(i + 1) % pts_u.size()]
		total += a.distance_to(b)
		cum_u.append(total)

	_lanes[lane_id] = {
		"pts": pts_u,
		"cum_u": cum_u,
		"total_u": total,
		"closed": closed,
	}


func _sample_lane(lane_id: String, dist_u: float) -> Dictionary:
	var lane: Dictionary = _lanes[lane_id]
	var pts: PackedVector3Array = lane["pts"]
	var cum: PackedFloat32Array = lane["cum_u"]
	var total: float = float(lane["total_u"])
	var closed: bool = bool(lane["closed"])

	var d: float = fposmod(dist_u, total) if closed else clampf(dist_u, 0.0, total)
	var seg_count: int = pts.size() if closed else (pts.size() - 1)
	var seg_idx: int = 0
	for i in seg_count:
		if d <= cum[i + 1] or i == seg_count - 1:
			seg_idx = i
			break

	var seg_start: float = cum[seg_idx]
	var seg_end: float = cum[seg_idx + 1]
	var seg_len: float = maxf(seg_end - seg_start, 0.0001)
	var t: float = clampf((d - seg_start) / seg_len, 0.0, 1.0)

	var p0: Vector3 = pts[seg_idx]
	var p1: Vector3 = pts[(seg_idx + 1) % pts.size()]
	var pos: Vector3 = p0.lerp(p1, t)
	var fwd: Vector3 = (p1 - p0)
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	# Vehicle forward is -Z, so yaw = atan2(-fwd.x, -fwd.z)
	var yaw: float = atan2(-fwd.x, -fwd.z)
	return {"pos": pos, "yaw": yaw, "fwd": fwd}


# =============================================================================
# VEHICLE SPAWNING & JUMPABILITY VALIDATION
# =============================================================================

func _spawn_main_traffic() -> void:
	var main_types := ["sedan_normal", "cargo_truck", "sedan_luxury", "sedan_normal", "cargo_truck"]
	var loop_len_u: float = float(_lanes["main_loop"]["total_u"])
	var approach_len_u: float = float(_lanes["main_approach"]["total_u"])

	# Edge-to-edge gap of 6.8m leaves > 4.0m surplus under RooftopJumpReach (max_reach ~13.0m, margin 2.0m -> target ~11.0m)
	const DECK_GAP_M: float = 6.8
	var gap_u: float = _m(DECK_GAP_M)
	var main_speed_mps: float = 16.5

	# 1. Populate Uptown 60m Closed Loop with jumpable spacing
	var cursor_u: float = 0.0
	var idx: int = 0
	while cursor_u < loop_len_u - _m(12.0):
		var vtype: String = main_types[idx % main_types.size()]
		var info: Dictionary = _Factory.get_deck_info(vtype)
		var half_z_u: float = float(info["half_z_u"])
		var center_dist: float = cursor_u + half_z_u
		if center_dist >= loop_len_u:
			break
		_create_car(vtype, "main", "main_loop", center_dist, main_speed_mps, true, false)
		cursor_u += (half_z_u * 2.0) + gap_u
		idx += 1

	# 2. Populate Lower-City Boarding + Cross-River Approach Lane (continuous stream from X=+110m past Building 3 to Uptown)
	var app_cursor_u: float = _m(6.0)
	var app_idx: int = 0
	while app_cursor_u < approach_len_u - _m(10.0):
		var vtype: String = main_types[(app_idx + 1) % main_types.size()]
		var info: Dictionary = _Factory.get_deck_info(vtype)
		var half_z_u: float = float(info["half_z_u"])
		var center_dist: float = app_cursor_u + half_z_u
		if center_dist >= approach_len_u:
			break
		_create_car(vtype, "main", "main_approach", center_dist, main_speed_mps, true, false)
		app_cursor_u += (half_z_u * 2.0) + gap_u
		app_idx += 1


func _spawn_background_traffic() -> void:
	var bg_types := ["sedan_normal", "sedan_luxury", "cargo_truck", "sedan_normal"]
	for lane_spec in [
		["bg_parallel_west", "bg_parallel_a", 14, 22.0],
		["bg_parallel_east", "bg_parallel_b", 14, 24.0],
		["bg_cross", "bg_cross", 10, 28.0],
	]:
		var lane_id: String = String(lane_spec[0])
		var role: String = String(lane_spec[1])
		var count: int = int(lane_spec[2])
		var speed: float = float(lane_spec[3])
		var total_u: float = float(_lanes[lane_id]["total_u"])
		for i in count:
			var vtype: String = bg_types[i % bg_types.size()]
			var d_u: float = (float(i) / float(count)) * total_u
			_create_car(vtype, role, lane_id, d_u, speed, false, false)


func _create_car(vtype: String, role: String, lane_id: String, dist_u: float,
		speed_mps: float, is_rideable: bool, is_target_blue: bool,
		initial_lod: int = 2) -> HoverCar:
	var car := HoverCar.new()
	car.id = _next_car_id
	_next_car_id += 1
	car.vehicle_type = vtype
	car.role = role
	car.lane_id = lane_id
	car.dist_u = dist_u
	car.speed_mps = speed_mps
	car.is_rideable = is_rideable
	car.is_target_blue = is_target_blue
	car.lod_level = initial_lod

	var info: Dictionary = _Factory.get_deck_info(vtype)
	car.deck_y_u = float(info["deck_y_u"])
	car.half_x_u = float(info["half_x_u"])
	car.half_z_u = float(info["half_z_u"])

	car.node = _Factory.create_vehicle(vtype, initial_lod, is_target_blue)
	_merge_vehicle_meshes_by_material(car.node)
	car.node.name = "TrafficCar_%d_%s" % [car.id, vtype]
	car.node.visible = (role == "police_red" or role == "police_blue")
	add_child(car.node)

	if lane_id != "" and _lanes.has(lane_id):
		var s: Dictionary = _sample_lane(lane_id, dist_u)
		car.pos_u = s["pos"]
		car.prev_pos_u = car.pos_u
		car.yaw_rad = float(s["yaw"])
		car.node.position = car.pos_u
		car.node.rotation.y = car.yaw_rad

	if is_rideable:
		var platforms: Array = _arena["platforms"]
		car.plat_idx = platforms.size()
		platforms.append(_make_platform_dict(car))
		_rideable_cars.append(car)
		_plat_to_car[car.plat_idx] = car

	_cars.append(car)
	return car


func _make_platform_dict(car: HoverCar) -> Dictionary:
	var ca: float = absf(cos(car.yaw_rad))
	var sa: float = absf(sin(car.yaw_rad))
	var hx_w: float = ca * car.half_x_u + sa * car.half_z_u
	var hz_w: float = sa * car.half_x_u + ca * car.half_z_u
	return {
		"c": car.pos_u,
		"hx": hx_w,
		"hz": hz_w,
		"h": car.pos_u.y + car.deck_y_u,
		"car_id": car.id,
		"vehicle_type": car.vehicle_type,
	}


# =============================================================================
# POLICE & BLUE TARGET CRUISER STATE MACHINE
# =============================================================================

## Phase 1: Spawns 1 flashing RED combat police cruiser during river crossing.
func spawn_river_police(near_player_pos_u: Vector3 = Vector3.ZERO) -> HoverCar:
	if _river_police != null and is_instance_valid(_river_police.node):
		return _river_police
	var d_u: float = _find_nearest_lane_dist("main_approach", near_player_pos_u)
	_river_police = _create_car("police_car", "police_red", "main_approach", d_u + _m(14.0), 16.5, true, false, 0)
	_river_police.pos_u += _mv(6.5, 0.4, 0.0) # Escort alongside main lane
	return _river_police


## Phase 2: Spawns 2 flashing RED combat police cruisers in the Uptown 60m loop.
func spawn_uptown_police_pair() -> Array[HoverCar]:
	if not _uptown_police.is_empty():
		return _uptown_police
	var total_u: float = float(_lanes["main_loop"]["total_u"])
	var p1: HoverCar = _create_car("police_car", "police_red", "main_loop", total_u * 0.18, 16.5, true, false, 0)
	var p2: HoverCar = _create_car("police_car", "police_red", "main_loop", total_u * 0.62, 16.5, true, false, 0)
	_uptown_police.append(p1)
	_uptown_police.append(p2)
	return _uptown_police


## Phase 3 (Only call after Wave 2 is cleared!): Spawns the flashing BLUE target police cruiser,
## cutting into the 60m main loop near the player so they can jump onto its combat deck.
func spawn_target_blue_police(player_pos_u: Vector3 = Vector3.ZERO) -> HoverCar:
	if _blue_police != null and is_instance_valid(_blue_police.node):
		return _blue_police
	var d_u: float = _find_nearest_lane_dist("main_loop", player_pos_u)
	_blue_police = _create_car("police_car", "police_blue", "main_loop", d_u + _m(10.0), 16.5, true, true, 0)
	_blue_state = BluePoliceState.LOOP_60M
	_blue_police.police_state = BluePoliceState.LOOP_60M
	return _blue_police


## Phase 4 (After Wave 3 starts / player boards Blue police): Spawns 3 final RED police cruisers
## escorting & surrounding the high-altitude loop.
func spawn_final_wave_police() -> Array[HoverCar]:
	if not _final_wave_police.is_empty():
		return _final_wave_police
	var total_u: float = float(_lanes["high_loop"]["total_u"])
	for i in 3:
		var d_u: float = (float(i) / 3.0) * total_u
		var p: HoverCar = _create_car("police_car", "police_red", "high_loop", d_u, 20.0, true, false, 0)
		_final_wave_police.append(p)
	return _final_wave_police


## Phase 5 (Only call after Wave 3 is cleared!): Detaches the Blue target police cruiser
## from the 90-110m high loop, climbs straight through the 92-125m volumetric cloud layer,
## and docks flush at the 60m x 60m summit platform edge of the central spire (0, 260m, -3500m).
func unlock_final_ascent() -> void:
	if _blue_police == null:
		return
	if _blue_state == BluePoliceState.ASCENDING_TO_SPIRE or _blue_state == BluePoliceState.DOCKED_AT_SPIRE:
		return
	_blue_state = BluePoliceState.ASCENDING_TO_SPIRE
	_blue_police.police_state = BluePoliceState.ASCENDING_TO_SPIRE
	_blue_police.state_t = 0.0
	_blue_police.ascent_start_pos_u = _blue_police.pos_u


func get_blue_police_state() -> int:
	return _blue_state


func get_blue_police() -> HoverCar:
	return _blue_police


# =============================================================================
# FRAME SIMULATION STEP, PLATFORM SYNC & LOD STREAMING
# =============================================================================

func step(dt: float, player_pos_u: Vector3) -> void:
	_sim_time += dt
	var platforms: Array = _arena.get("platforms", [])
	var max_dist_u: float = _m(MAX_VISIBLE_DIST_M)
	var max_dist_sq: float = max_dist_u * max_dist_u
	var traffic_candidates: Array = []

	for car in _cars:
		car.prev_pos_u = car.pos_u

		if car == _blue_police:
			_step_blue_police(car, dt, player_pos_u)
		else:
			_step_lane_car(car, dt)

		car.frame_delta_u = car.pos_u - car.prev_pos_u

		# Always sync rideable platform positions regardless of visual culling
		if car.is_rideable and car.plat_idx >= 0 and car.plat_idx < platforms.size():
			platforms[car.plat_idx] = _make_platform_dict(car)

		if not is_instance_valid(car.node):
			continue

		car.node.position = car.pos_u
		car.node.rotation.y = car.yaw_rad

		var is_police: bool = (car.role == "police_red" or car.role == "police_blue")
		var dist_sq: float = car.pos_u.distance_squared_to(player_pos_u)
		if is_police:
			car.node.visible = true
			_apply_car_lod(car, sqrt(dist_sq) * M_PER_UNIT)
		elif dist_sq <= max_dist_sq:
			traffic_candidates.append([dist_sq, car])
		else:
			if car.node.visible:
				car.node.visible = false

	# Sort nearby traffic cars and keep at most MAX_VISIBLE_TRAFFIC_CARS visible
	if traffic_candidates.size() > MAX_VISIBLE_TRAFFIC_CARS:
		traffic_candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))

	for i in traffic_candidates.size():
		var entry: Array = traffic_candidates[i]
		var car: HoverCar = entry[1]
		if i < MAX_VISIBLE_TRAFFIC_CARS:
			if not car.node.visible:
				car.node.visible = true
			_apply_car_lod(car, sqrt(float(entry[0])) * M_PER_UNIT)
		else:
			if car.node.visible:
				car.node.visible = false


func _step_lane_car(car: HoverCar, dt: float) -> void:
	if car.lane_id == "" or not _lanes.has(car.lane_id):
		return
	var step_u: float = _m(car.speed_mps) * dt
	car.dist_u += step_u

	var lane: Dictionary = _lanes[car.lane_id]
	var total_u: float = float(lane["total_u"])
	var closed: bool = bool(lane["closed"])

	# Seamless transition from open lower-city/river approach lane into Uptown 60m closed loop
	if not closed and car.lane_id == "main_approach" and car.dist_u >= total_u:
		car.lane_id = "main_loop"
		car.dist_u = fposmod(car.dist_u - total_u, float(_lanes["main_loop"]["total_u"]))

	var s: Dictionary = _sample_lane(car.lane_id, car.dist_u)
	var target_pos: Vector3 = s["pos"]
	# Subtle hover bob (amplitude 0.14m)
	target_pos.y += _m(0.14) * sin(_sim_time * 1.9 + float(car.id) * 0.7)
	car.pos_u = target_pos
	car.yaw_rad = lerp_angle(car.yaw_rad, float(s["yaw"]), clampf(dt * 4.5, 0.0, 1.0))


func _step_blue_police(car: HoverCar, dt: float, player_pos_u: Vector3) -> void:
	match _blue_state:
		BluePoliceState.LOOP_60M:
			_step_lane_car(car, dt)
			if is_player_on_blue_police(player_pos_u):
				_blue_state = BluePoliceState.LOOP_HIGH_95M
				car.police_state = BluePoliceState.LOOP_HIGH_95M
				car.lane_id = "high_loop"
				car.dist_u = _find_nearest_lane_dist("high_loop", car.pos_u)
				car.speed_mps = 20.0
				car.state_t = 0.0

		BluePoliceState.LOOP_HIGH_95M:
			# Smoothly climb from 60m up to high_loop (94-110m) while orbiting around central spire
			car.state_t += dt
			var step_u: float = _m(car.speed_mps) * dt
			car.dist_u += step_u
			var s: Dictionary = _sample_lane("high_loop", car.dist_u)
			var target_pos: Vector3 = s["pos"]
			target_pos.y += _m(0.16) * sin(_sim_time * 1.8)
			var climb_alpha: float = clampf(car.state_t / 3.5, 0.0, 1.0)
			car.pos_u = car.pos_u.lerp(target_pos, clampf(dt * (1.8 + 4.0 * climb_alpha), 0.0, 1.0))
			car.yaw_rad = lerp_angle(car.yaw_rad, float(s["yaw"]), clampf(dt * 3.5, 0.0, 1.0))

		BluePoliceState.ASCENDING_TO_SPIRE:
			# Climb straight through the 92m-125m volumetric cloud layer to the 260m central spire edge.
			# Central spire summit platform is 60m x 60m at (0, 260.0m, -3500.0m), so south edge is Z = -3470.0m.
			# Dock cruiser centered at (0, 260.0m - 2.2m = 257.8m, -3466.4m) so its deck (h = 260.0m) aligns flush!
			const ASCENT_DURATION: float = 8.5
			car.state_t += dt
			var u_t: float = clampf(car.state_t / ASCENT_DURATION, 0.0, 1.0)
			var smooth_t: float = u_t * u_t * (3.0 - 2.0 * u_t)
			var dock_pos_u: Vector3 = _mv(0.0, 260.0 - 2.20, -3466.4)
			car.pos_u = car.ascent_start_pos_u.lerp(dock_pos_u, smooth_t)
			var dir_xz: Vector3 = dock_pos_u - car.ascent_start_pos_u
			dir_xz.y = 0.0
			if dir_xz.length_squared() > 0.01:
				var target_yaw: float = atan2(-dir_xz.x, -dir_xz.z)
				car.yaw_rad = lerp_angle(car.yaw_rad, target_yaw, clampf(dt * 3.0, 0.0, 1.0))
			if u_t >= 1.0:
				_blue_state = BluePoliceState.DOCKED_AT_SPIRE
				car.police_state = BluePoliceState.DOCKED_AT_SPIRE
				car.pos_u = dock_pos_u
				car.yaw_rad = 0.0 # Facing -Z directly onto the 60m x 60m summit platform

		BluePoliceState.DOCKED_AT_SPIRE:
			car.pos_u = _mv(0.0, 260.0 - 2.20, -3466.4)
			car.yaw_rad = 0.0


func _apply_car_lod(car: HoverCar, dist_m: float) -> void:
	var target_lod: int = 0 if dist_m <= LOD0_MAX_DIST_M else (1 if dist_m <= LOD1_MAX_DIST_M else 2)
	if target_lod != car.lod_level:
		car.lod_level = target_lod
		var old_node: Node3D = car.node
		var new_node: Node3D = _Factory.create_vehicle(car.vehicle_type, target_lod, car.is_target_blue)
		_merge_vehicle_meshes_by_material(new_node)
		new_node.name = old_node.name
		new_node.position = car.pos_u
		new_node.rotation.y = car.yaw_rad
		new_node.visible = old_node.visible
		add_child(new_node)
		car.node = new_node
		old_node.queue_free()


## Merges static MeshInstance3D parts sharing identical (material_override, cast_shadow)
## inside a vehicle node to cut per-vehicle draw calls by ~75% without altering geometry.
static func _merge_vehicle_meshes_by_material(vehicle_root: Node3D) -> void:
	var groups: Dictionary = {}
	var children_to_free: Array[MeshInstance3D] = []
	for child in vehicle_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi.mesh == null or mi.material_override == null:
			continue
		var key: String = "%d_%d" % [mi.material_override.get_instance_id(), int(mi.cast_shadow)]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(mi)

	for key in groups:
		var arr: Array = groups[key]
		if arr.size() <= 1:
			continue
		var first_mi: MeshInstance3D = arr[0]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item in arr:
			var mi: MeshInstance3D = item as MeshInstance3D
			var xform: Transform3D = mi.transform
			var p: Node = mi.get_parent()
			while p != null and p != vehicle_root:
				if p is Node3D:
					xform = (p as Node3D).transform * xform
				p = p.get_parent()
			st.append_from(mi.mesh, 0, xform)
			children_to_free.append(mi)

		var merged_mi := MeshInstance3D.new()
		merged_mi.name = "Merged_%s" % first_mi.name
		merged_mi.mesh = st.commit()
		merged_mi.material_override = first_mi.material_override
		merged_mi.cast_shadow = first_mi.cast_shadow
		vehicle_root.add_child(merged_mi)

	for mi in children_to_free:
		if is_instance_valid(mi):
			mi.get_parent().remove_child(mi)
			mi.queue_free()


func _find_nearest_lane_dist(lane_id: String, ref_pos_u: Vector3) -> float:
	var lane: Dictionary = _lanes[lane_id]
	var total_u: float = float(lane["total_u"])
	var best_d: float = 0.0
	var best_dist_sq: float = INF
	var samples: int = 48
	for i in samples:
		var d: float = (float(i) / float(samples)) * total_u
		var s: Dictionary = _sample_lane(lane_id, d)
		var d2: float = (s["pos"] as Vector3).distance_squared_to(ref_pos_u)
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_d = d
	return best_d


# =============================================================================
# PUBLIC QUERY & PLATFORM SYNC API FOR LEVEL CONTROLLER
# =============================================================================

func get_car_by_platform(plat_idx: int) -> HoverCar:
	return _plat_to_car.get(plat_idx, null)


func get_all_rideable_cars() -> Array[HoverCar]:
	return _rideable_cars


func get_all_cars() -> Array[HoverCar]:
	return _cars


func is_player_on_blue_police(player_pos_u: Vector3) -> bool:
	if _blue_police == null:
		return false
	var c: Vector3 = _blue_police.pos_u
	var top_y: float = c.y + _blue_police.deck_y_u
	var dx: float = absf(player_pos_u.x - c.x)
	var dz: float = absf(player_pos_u.z - c.z)
	return dx <= _blue_police.half_x_u + 0.65 and dz <= _blue_police.half_z_u + 0.65 and absf(player_pos_u.y - top_y) <= 1.2


## Validates that all consecutive rideable vehicles on main_loop and main_approach
## satisfy RooftopJumpReach.can_jump_between() with >= 2.0m margin.
func validate_main_jumpability() -> Dictionary:
	var by_lane := {"main_loop": [], "main_approach": []}
	for car in _rideable_cars:
		if by_lane.has(car.lane_id):
			by_lane[car.lane_id].append(car)

	var worst_margin_surplus_m: float = 999.0
	var checked_pairs: int = 0
	var all_ok: bool = true
	var failures: Array[String] = []

	for lane_id in ["main_loop", "main_approach"]:
		var arr: Array = by_lane[lane_id]
		arr.sort_custom(func(a: HoverCar, b: HoverCar) -> bool: return a.dist_u < b.dist_u)
		var closed: bool = (lane_id == "main_loop")
		var pair_count: int = arr.size() if closed else maxi(0, arr.size() - 1)
		for i in pair_count:
			var a: HoverCar = arr[i]
			var b: HoverCar = arr[(i + 1) % arr.size()]
			var dir_xz: Vector3 = Vector3(b.pos_u.x - a.pos_u.x, 0.0, b.pos_u.z - a.pos_u.z)
			var center_dist: float = dir_xz.length()
			if center_dist < 0.001:
				continue
			var n_dir: Vector3 = dir_xz / center_dist
			var p1_edge: Vector3 = Vector3(a.pos_u.x, a.pos_u.y + a.deck_y_u, a.pos_u.z) + n_dir * a.half_z_u
			var p2_edge: Vector3 = Vector3(b.pos_u.x, b.pos_u.y + b.deck_y_u, b.pos_u.z) - n_dir * b.half_z_u
			var res: Dictionary = _JumpReach.can_jump_between(p1_edge, p2_edge, 2.0, true)
			checked_pairs += 1
			var surplus: float = float(res["margin_surplus_m"])
			if surplus < worst_margin_surplus_m:
				worst_margin_surplus_m = surplus
			if not bool(res["reachable"]):
				all_ok = false
				failures.append("%s[%d->%d]: horiz=%.2fm, max=%.2fm" % [
					lane_id, a.id, b.id, float(res["horiz_dist_m"]), float(res["max_reach_m"])
				])

	return {
		"all_reachable": all_ok,
		"checked_pairs": checked_pairs,
		"worst_margin_surplus_m": worst_margin_surplus_m,
		"failures": failures,
	}
