class_name RooftopTrafficManager
extends Node3D
## 3D Cyber-City Aerial Traffic & Combat Police State Machine for rooftop_parkour.
##
## Features:
##   1. Dense, jumpable Main Rideable Traffic (Building 3 boarding at Z=-187.0m, Y=72.0m ->
##      River crossing -> Uptown 60m closed combat loop), speed 10.5 m/s, 3.5m deck gap,
##      40% wide flat-top cargo_truck ratio, endless conveyor recycling.
##   2. High-efficiency MultiMesh 3D Cyber-City Background Traffic (only 3 Draw Calls total
##      for ~210 vehicles, visible from 650m+ without aggressive culling):
##        - Signature Parallel Bifurcated West/East Lanes (55m-95m offset from main lane)
##        - Signature Perpendicular Cross-Traffic Lanes (Building 3 view, River, Uptown)
##        - 6-Layer Vertical City Streams (Y = 14m, 32m, 50m, 68m, 92m, 118m)
##   3. Combat Red Police & Target Blue Police State Machine (river -> 60m loop ->
##      94-110m upper loop -> cloud-piercing ascent -> 260.0m central spire summit dock).

const M_PER_UNIT: float = 0.547
const U: float = 1.0 / M_PER_UNIT

const _Factory := preload("vehicle_factory.gd")
const _JumpReach := preload("../util/jump_reach.gd")
const _BODY_SHADER: Shader = preload("../../gfx/vehicle_body.gdshader")
const _THRUSTER_SHADER: Shader = preload("../../gfx/vehicle_thruster.gdshader")
const _Textures := preload("vehicle_textures.gd")

# Main traffic LOD & visibility budget (in meters)
const LOD0_MAX_DIST_M: float = 95.0
const LOD1_MAX_DIST_M: float = 200.0
const MAX_VISIBLE_DIST_M: float = 420.0
const MAX_VISIBLE_TRAFFIC_CARS: int = 32

# Main lane gameplay tuning
const MAIN_SPEED_MPS: float = 10.5
const MAIN_DECK_GAP_M: float = 3.5

# Police / Blue Target state machine phases
enum BluePoliceState {
	INACTIVE,
	APPROACH_RIVER_OR_UPTOWN,
	LOOP_60M,
	LOOP_HIGH_95M,
	ASCENDING_TO_SPIRE,
	DOCKED_AT_SPIRE,
}


class HoverCar extends RefCounted:
	var id: int = 0
	var vehicle_type: String = "sedan_normal"
	var role: String = "main" # "main", "police_red", "police_blue"
	var is_rideable: bool = true
	var is_target_blue: bool = false
	var node: Node3D = null
	var lod_level: int = 0

	var lane_id: String = "main_loop"
	var dist_u: float = 0.0
	var speed_mps: float = MAIN_SPEED_MPS
	var yaw_rad: float = 0.0
	var pos_u: Vector3 = Vector3.ZERO
	var prev_pos_u: Vector3 = Vector3.ZERO
	var frame_delta_u: Vector3 = Vector3.ZERO

	var deck_y_u: float = 0.0
	var half_x_u: float = 0.0
	var half_z_u: float = 0.0
	var plat_idx: int = -1

	var police_state: int = BluePoliceState.INACTIVE
	var state_t: float = 0.0
	var ascent_start_pos_u: Vector3 = Vector3.ZERO


class AmbientCar extends RefCounted:
	var lane_id: String = ""
	var stream_group: String = "city" # "parallel_west", "parallel_east", "cross", "city_layer"
	var altitude_m: float = 50.0
	var dist_u: float = 0.0
	var speed_mps: float = 22.0
	var scale_vec: Vector3 = Vector3.ONE
	var bob_phase: float = 0.0


var _arena: Dictionary = {}
var _lanes: Dictionary = {}
var _cars: Array[HoverCar] = []
var _rideable_cars: Array[HoverCar] = []
var _plat_to_car: Dictionary = {}
var _next_car_id: int = 1

# 3-Draw-Call MultiMesh 3D ambient + signature background traffic
var _ambient_cars: Array[AmbientCar] = []
var _mm_bodies: MultiMeshInstance3D = null
var _mm_headlights: MultiMeshInstance3D = null
var _mm_taillights: MultiMeshInstance3D = null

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


func setup(arena: Dictionary) -> void:
	clear()
	_arena = arena
	if not _arena.has("platforms"):
		_arena["platforms"] = []

	_build_all_lanes()
	_spawn_main_traffic()
	_build_multimesh_ambient_traffic()


func clear() -> void:
	for car in _cars:
		if is_instance_valid(car.node):
			car.node.queue_free()
	_cars.clear()
	_rideable_cars.clear()
	_plat_to_car.clear()
	_ambient_cars.clear()
	for mm in [_mm_bodies, _mm_headlights, _mm_taillights]:
		if is_instance_valid(mm):
			mm.queue_free()
	_mm_bodies = null
	_mm_headlights = null
	_mm_taillights = null
	_lanes.clear()
	_river_police = null
	_uptown_police.clear()
	_blue_police = null
	_final_wave_police.clear()
	_blue_state = BluePoliceState.INACTIVE
	_next_car_id = 1
	_sim_time = 0.0


# =============================================================================
# LANE CONSTRUCTION
# =============================================================================

func _build_all_lanes() -> void:
	# 1. Main Boarding + Cross-River Approach Lane
	#    Building 3 north jump edge: (+19.5m, 76.5m, -180.4m).
	#    Cars pass right below at Z = -187.0m, Y = 72.0m (horiz gap = 6.6m, dy = -4.5m to bottom,
	#    dy = -0.9m..-3.0m to roof deck) — effortless single/double jump without blocking river view!
	var approach_pts_m: Array[Vector3] = [
		Vector3( 140.0, 72.0, -187.0),
		Vector3(  65.0, 72.0, -187.0),
		Vector3(  19.5, 72.0, -187.0), # Boarding window directly below Building 3 north edge
		Vector3( -22.0, 72.0, -187.0),
		Vector3( -62.0, 70.0, -212.0),
		Vector3( -84.0, 67.0, -270.0), # Sweeping north into river bend
		Vector3( -68.0, 64.0, -560.0),
		Vector3(  22.0, 62.0, -1020.0),
		Vector3(  82.0, 60.5, -1500.0),
		Vector3(  42.0, 60.0, -1930.0),
		Vector3( -40.0, 60.0, -2120.0), # Seamless merge into Uptown 60m loop
	]
	_register_lane("main_approach", approach_pts_m, false)

	# 2. Uptown 60m Closed Combat Loop (Z in [-2110m, -3080m], X in [-245m, +245m])
	var loop_60_pts_m: Array[Vector3] = [
		Vector3( -120.0, 60.0, -2120.0),
		Vector3( -235.0, 60.0, -2220.0),
		Vector3( -245.0, 60.0, -2520.0),
		Vector3( -230.0, 60.0, -2880.0),
		Vector3( -135.0, 60.0, -3060.0),
		Vector3(    0.0, 60.0, -3080.0),
		Vector3(  145.0, 60.0, -3060.0),
		Vector3(  235.0, 60.0, -2860.0),
		Vector3(  245.0, 60.0, -2480.0),
		Vector3(  220.0, 60.0, -2180.0),
		Vector3(   80.0, 60.0, -2110.0),
		Vector3(  -40.0, 60.0, -2120.0),
	]
	_register_lane("main_loop", loop_60_pts_m, true)

	# 3. Uptown High Loop (Y = 94m..110m around central spire (0, -3500m) for Wave 3)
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

	# 4. Signature Parallel Bifurcated Background Lanes (55m-95m offset from main lane: unjumpable yet vividly visible!)
	var par_west_pts_m: Array[Vector3] = [
		Vector3(-145.0, 62.0,  -240.0),
		Vector3(-150.0, 58.0,  -720.0),
		Vector3(-110.0, 56.0, -1380.0),
		Vector3(-155.0, 56.0, -2060.0),
		Vector3(-310.0, 58.0, -2450.0),
		Vector3(-315.0, 60.0, -2980.0),
		Vector3(-190.0, 62.0, -3260.0),
		Vector3(-165.0, 58.0, -2150.0),
		Vector3(-160.0, 60.0, -1100.0),
	]
	_register_lane("sig_parallel_west", par_west_pts_m, true)

	var par_east_pts_m: Array[Vector3] = [
		Vector3( 155.0, 76.0,  -235.0),
		Vector3( 148.0, 72.0,  -760.0),
		Vector3( 165.0, 68.0, -1420.0),
		Vector3( 175.0, 66.0, -2080.0),
		Vector3( 315.0, 66.0, -2480.0),
		Vector3( 310.0, 68.0, -3020.0),
		Vector3( 190.0, 70.0, -3250.0),
		Vector3( 165.0, 70.0, -2120.0),
		Vector3( 160.0, 74.0, -1080.0),
	]
	_register_lane("sig_parallel_east", par_east_pts_m, true)

	# 5. Signature Perpendicular Cross-Traffic Lanes (clearly visible from Building 3, River, & Uptown!)
	#    a) North of Building 3 (Z = -245m, Y = 50m & 88m — right in front of Building 3's vista)
	_register_lane("sig_cross_b3_low", [
		Vector3(-260.0, 50.0, -245.0), Vector3( 260.0, 50.0, -245.0),
		Vector3( 260.0, 50.0, -275.0), Vector3(-260.0, 50.0, -275.0),
	], true)
	_register_lane("sig_cross_b3_high", [
		Vector3( 280.0, 92.0, -255.0), Vector3(-280.0, 92.0, -255.0),
		Vector3(-280.0, 92.0, -290.0), Vector3( 280.0, 92.0, -290.0),
	], true)
	#    b) Mid-River Perpendicular Overpass (Z = -1050m, Y = 82m)
	_register_lane("sig_cross_river", [
		Vector3(-320.0, 82.0, -1050.0), Vector3( 320.0, 82.0, -1050.0),
		Vector3( 320.0, 82.0, -1120.0), Vector3(-320.0, 82.0, -1120.0),
	], true)
	#    c) Uptown Perpendicular Cross-Traffic (Y = 82m above 60m loop & Y = 44m below 60m loop)
	_register_lane("sig_cross_uptown_hi", [
		Vector3(-420.0, 82.0, -2560.0), Vector3( 420.0, 82.0, -2560.0),
		Vector3( 420.0, 82.0, -2800.0), Vector3(-420.0, 82.0, -2800.0),
	], true)
	_register_lane("sig_cross_uptown_lo", [
		Vector3( 420.0, 44.0, -2420.0), Vector3(-420.0, 44.0, -2420.0),
		Vector3(-420.0, 44.0, -2940.0), Vector3( 420.0, 44.0, -2940.0),
	], true)

	# 6. Multi-Layer 3D Cyber-City Canyon Streams across 6 altitudes (14m, 32m, 50m, 68m, 92m, 118m)
	#    Visible from Building 1, parking deck, skybridge, Building 3, river, and Uptown!
	_register_lane("city_y14_canyon", [
		Vector3(-95.0, 14.0,  110.0), Vector3(-95.0, 14.0, -320.0),
		Vector3( 95.0, 14.0, -320.0), Vector3( 95.0, 14.0,  110.0),
	], true)
	_register_lane("city_y32_cross", [
		Vector3(-240.0, 32.0,  -45.0), Vector3( 240.0, 32.0,  -45.0),
		Vector3( 240.0, 32.0, -135.0), Vector3(-240.0, 32.0, -135.0),
	], true)
	_register_lane("city_y50_flank", [
		Vector3( 120.0, 50.0,   90.0), Vector3( 120.0, 50.0, -340.0),
		Vector3(-120.0, 50.0, -340.0), Vector3(-120.0, 50.0,   90.0),
	], true)
	_register_lane("city_y68_skyway", [
		Vector3(-250.0, 68.0,   55.0), Vector3( 250.0, 68.0,   55.0),
		Vector3( 250.0, 68.0, -105.0), Vector3(-250.0, 68.0, -105.0),
	], true)
	_register_lane("city_y92_upper", [
		Vector3(-180.0, 92.0,  120.0), Vector3(-180.0, 92.0, -2200.0),
		Vector3( 180.0, 92.0, -2200.0), Vector3( 180.0, 92.0,   120.0),
	], true)
	_register_lane("city_y118_cloudline", [
		Vector3( 260.0, 118.0,   80.0), Vector3( 260.0, 118.0, -3650.0),
		Vector3(-260.0, 118.0, -3650.0), Vector3(-260.0, 118.0,    80.0),
	], true)
	_register_lane("city_y32_uptown", [
		Vector3(-340.0, 32.0, -2200.0), Vector3( 340.0, 32.0, -2200.0),
		Vector3( 340.0, 32.0, -3400.0), Vector3(-340.0, 32.0, -3400.0),
	], true)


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
	var fwd: Vector3 = p1 - p0
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	var yaw: float = atan2(-fwd.x, -fwd.z)
	return {"pos": pos, "yaw": yaw, "fwd": fwd}


# =============================================================================
# MAIN RIDEABLE TRAFFIC SPAWNING (DENSE, SLOW, WIDE-ROOF TRUCK BUFFER)
# =============================================================================

func _spawn_main_traffic() -> void:
	# 40% cargo_truck ratio (wide flat 11.5m x 3.8m roof every 2-3 vehicles) for effortless parkour landing!
	var main_types := ["cargo_truck", "sedan_normal", "sedan_luxury", "cargo_truck", "sedan_normal"]
	var loop_len_u: float = float(_lanes["main_loop"]["total_u"])
	var approach_len_u: float = float(_lanes["main_approach"]["total_u"])
	var gap_u: float = _m(MAIN_DECK_GAP_M)

	# 1. Populate Uptown 60m Closed Loop
	var cursor_u: float = 0.0
	var idx: int = 0
	while cursor_u < loop_len_u - _m(8.0):
		var vtype: String = main_types[idx % main_types.size()]
		var info: Dictionary = _Factory.get_deck_info(vtype)
		var half_z_u: float = float(info["half_z_u"])
		var center_dist: float = cursor_u + half_z_u
		if center_dist >= loop_len_u:
			break
		_create_car(vtype, "main", "main_loop", center_dist, MAIN_SPEED_MPS, true, false, 2)
		cursor_u += (half_z_u * 2.0) + gap_u
		idx += 1

	# 2. Populate Lower-City Boarding + Cross-River Approach Lane
	var app_cursor_u: float = _m(4.0)
	var app_idx: int = 0
	while app_cursor_u < approach_len_u - _m(8.0):
		var vtype: String = main_types[app_idx % main_types.size()]
		var info: Dictionary = _Factory.get_deck_info(vtype)
		var half_z_u: float = float(info["half_z_u"])
		var center_dist: float = app_cursor_u + half_z_u
		if center_dist >= approach_len_u:
			break
		_create_car(vtype, "main", "main_approach", center_dist, MAIN_SPEED_MPS, true, false, 2)
		app_cursor_u += (half_z_u * 2.0) + gap_u
		app_idx += 1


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
# 3-DRAW-CALL MULTIMESH 3D CYBER-CITY AMBIENT + SIGNATURE BACKGROUND TRAFFIC
# =============================================================================

func _build_multimesh_ambient_traffic() -> void:
	# Stream specs: [lane_id, group, altitude_m, car_count, speed_mps]
	# Total = 208 vehicles across 6 vertical altitude layers (14m, 32m, 50m, 68m, 92m, 118m)
	# + signature parallel west/east & perpendicular cross-traffic streams!
	var streams: Array = [
		["sig_parallel_west",  "parallel_west", 58.0, 28, 22.0],
		["sig_parallel_east",  "parallel_east", 68.0, 28, 24.0],
		["sig_cross_b3_low",   "cross",         50.0, 14, 24.0],
		["sig_cross_b3_high",  "cross",         92.0, 14, 28.0],
		["sig_cross_river",    "cross",         82.0, 16, 26.0],
		["sig_cross_uptown_hi","cross",         82.0, 18, 26.0],
		["sig_cross_uptown_lo","cross",         44.0, 18, 22.0],
		["city_y14_canyon",    "city_layer",    14.0, 12, 20.0],
		["city_y32_cross",     "city_layer",    32.0, 12, 22.0],
		["city_y50_flank",     "city_layer",    50.0, 12, 23.0],
		["city_y68_skyway",    "city_layer",    68.0, 12, 25.0],
		["city_y92_upper",     "city_layer",    92.0, 12, 28.0],
		["city_y118_cloudline","city_layer",   118.0, 12, 32.0],
		["city_y32_uptown",    "city_layer",    32.0, 14, 24.0],
	]

	for sp in streams:
		var lane_id: String = String(sp[0])
		var group: String = String(sp[1])
		var alt_m: float = float(sp[2])
		var count: int = int(sp[3])
		var speed: float = float(sp[4])
		var total_u: float = float(_lanes[lane_id]["total_u"])
		for i in count:
			var ac := AmbientCar.new()
			ac.lane_id = lane_id
			ac.stream_group = group
			ac.altitude_m = alt_m
			ac.dist_u = (float(i) / float(count)) * total_u
			ac.speed_mps = speed
			var kind_mod: int = i % 3
			if kind_mod == 0:
				ac.scale_vec = Vector3(1.55, 1.85, 1.90) # Heavy freighter silhouette
			elif kind_mod == 1:
				ac.scale_vec = Vector3(1.12, 0.90, 1.15) # Luxury wedge silhouette
			else:
				ac.scale_vec = Vector3(1.0, 1.0, 1.0)    # Standard hover sedan
			ac.bob_phase = float(i) * 0.9 + alt_m * 0.1
			_ambient_cars.append(ac)

	var total_n: int = _ambient_cars.size()

	# 1. Body MultiMesh (1 Draw Call)
	var body_mesh := BoxMesh.new()
	body_mesh.size = _mv(2.2, 1.35, 5.2)
	var tex_set: Dictionary = _Textures.get_texture_set("metal_armor")
	var body_mat := ShaderMaterial.new()
	body_mat.shader = _BODY_SHADER
	body_mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	body_mat.set_shader_parameter("normal_tex", tex_set["normal"])
	body_mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	body_mat.set_shader_parameter("tint_color", Color(0.20, 0.25, 0.34))
	body_mat.set_shader_parameter("metallic_val", 0.78)
	body_mat.set_shader_parameter("roughness_val", 0.26)
	body_mat.set_shader_parameter("wetness", 0.80)
	body_mat.set_shader_parameter("emission_color", Color(0.14, 0.36, 0.58))
	body_mat.set_shader_parameter("emission_energy", 0.65)
	_mm_bodies = _make_multimesh_node("AmbientTrafficBodies", body_mesh, body_mat, total_n)

	# 2. Forward Headlight Cones MultiMesh (1 Draw Call — 11m glowing forward beams)
	var head_mesh: ArrayMesh = _build_ambient_cone_mesh(_m(0.22), _m(1.55), _m(11.5), _m(-2.6))
	var head_mat := ShaderMaterial.new()
	head_mat.shader = _THRUSTER_SHADER
	head_mat.set_shader_parameter("outer_color", Color(0.25, 0.48, 0.82))
	head_mat.set_shader_parameter("mid_color", Color(0.84, 0.94, 1.0))
	head_mat.set_shader_parameter("core_color", Color(1.0, 1.0, 1.0))
	head_mat.set_shader_parameter("plume_mode", 0)
	head_mat.set_shader_parameter("energy", 0.95)
	head_mat.set_shader_parameter("flicker_speed", 1.2)
	head_mat.set_shader_parameter("length_power", 2.0)
	head_mat.set_shader_parameter("boost", 0.0)
	_mm_headlights = _make_multimesh_node("AmbientTrafficHeadlights", head_mesh, head_mat, total_n)

	# 3. Rear Crimson Taillight Ribbons MultiMesh (1 Draw Call — 5.5m glowing red trail)
	var tail_mesh: ArrayMesh = _build_ambient_tail_mesh(_m(1.85), _m(0.28), _m(5.8), _m(2.65))
	var tail_mat := ShaderMaterial.new()
	tail_mat.shader = _THRUSTER_SHADER
	tail_mat.set_shader_parameter("outer_color", Color(0.95, 0.04, 0.02))
	tail_mat.set_shader_parameter("mid_color", Color(1.0, 0.14, 0.05))
	tail_mat.set_shader_parameter("core_color", Color(1.0, 0.65, 0.45))
	tail_mat.set_shader_parameter("plume_mode", 0)
	tail_mat.set_shader_parameter("energy", 1.85)
	tail_mat.set_shader_parameter("flicker_speed", 1.5)
	tail_mat.set_shader_parameter("length_power", 1.6)
	tail_mat.set_shader_parameter("boost", 0.0)
	_mm_taillights = _make_multimesh_node("AmbientTrafficTaillights", tail_mesh, tail_mat, total_n)

	_update_ambient_multimeshes(0.0)


func _make_multimesh_node(node_name: String, mesh: Mesh, mat: Material, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Wide custom AABB so frustum culling never drops distant city light ribbons
	mmi.custom_aabb = AABB(_mv(-600.0, -50.0, -4600.0), _mv(1200.0, 400.0, 5000.0))
	add_child(mmi)
	return mmi


func _build_ambient_cone_mesh(r_near: float, r_far: float, length_u: float, z_start_u: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 8
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var p00 := Vector3(cos(a0) * r_near, sin(a0) * r_near, z_start_u)
		var p10 := Vector3(cos(a1) * r_near, sin(a1) * r_near, z_start_u)
		var p11 := Vector3(cos(a1) * r_far, sin(a1) * r_far, z_start_u - length_u)
		var p01 := Vector3(cos(a0) * r_far, sin(a0) * r_far, z_start_u - length_u)
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(p10)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p11)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p11)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


func _build_ambient_tail_mesh(width_u: float, height_u: float, trail_len_u: float, z_start_u: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width_u * 0.5
	var hh: float = height_u * 0.5
	# Horizontal red tail light ribbon extending +Z behind the vehicle
	var p00 := Vector3(-hw, 0.0, z_start_u)
	var p10 := Vector3( hw, 0.0, z_start_u)
	var p11 := Vector3( hw * 0.45, 0.0, z_start_u + trail_len_u)
	var p01 := Vector3(-hw * 0.45, 0.0, z_start_u + trail_len_u)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p00)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p10)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p11)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p00)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p11)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p01)
	# Vertical crossed ribbon so taillights read brightly from side & below as well
	var v00 := Vector3(0.0, -hh, z_start_u)
	var v10 := Vector3(0.0,  hh, z_start_u)
	var v11 := Vector3(0.0,  hh * 0.5, z_start_u + trail_len_u)
	var v01 := Vector3(0.0, -hh * 0.5, z_start_u + trail_len_u)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(v00)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(v10)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(v11)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(v00)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(v11)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(v01)
	st.generate_normals()
	return st.commit()


func _update_ambient_multimeshes(dt: float) -> void:
	if _mm_bodies == null or _ambient_cars.is_empty():
		return
	var mm_b: MultiMesh = _mm_bodies.multimesh
	var mm_h: MultiMesh = _mm_headlights.multimesh
	var mm_t: MultiMesh = _mm_taillights.multimesh

	for i in _ambient_cars.size():
		var ac: AmbientCar = _ambient_cars[i]
		ac.dist_u += _m(ac.speed_mps) * dt
		var s: Dictionary = _sample_lane(ac.lane_id, ac.dist_u)
		var pos: Vector3 = s["pos"]
		pos.y += _m(0.22) * sin(_sim_time * 1.6 + ac.bob_phase)
		var basis: Basis = Basis(Vector3.UP, float(s["yaw"])).scaled(ac.scale_vec)
		var xf := Transform3D(basis, pos)
		mm_b.set_instance_transform(i, xf)
		mm_h.set_instance_transform(i, xf)
		mm_t.set_instance_transform(i, xf)


# =============================================================================
# POLICE & BLUE TARGET CRUISER STATE MACHINE
# =============================================================================

func spawn_river_police(near_player_pos_u: Vector3 = Vector3.ZERO) -> HoverCar:
	if _river_police != null and is_instance_valid(_river_police.node):
		return _river_police
	var d_u: float = _find_nearest_lane_dist("main_approach", near_player_pos_u)
	_river_police = _create_car("police_car", "police_red", "main_approach", d_u + _m(12.0), MAIN_SPEED_MPS, true, false, 0)
	_river_police.pos_u += _mv(6.5, 0.4, 0.0)
	return _river_police


func spawn_uptown_police_pair() -> Array[HoverCar]:
	if not _uptown_police.is_empty():
		return _uptown_police
	var total_u: float = float(_lanes["main_loop"]["total_u"])
	var p1: HoverCar = _create_car("police_car", "police_red", "main_loop", total_u * 0.18, MAIN_SPEED_MPS, true, false, 0)
	var p2: HoverCar = _create_car("police_car", "police_red", "main_loop", total_u * 0.62, MAIN_SPEED_MPS, true, false, 0)
	_uptown_police.append(p1)
	_uptown_police.append(p2)
	return _uptown_police


func spawn_target_blue_police(player_pos_u: Vector3 = Vector3.ZERO) -> HoverCar:
	if _blue_police != null and is_instance_valid(_blue_police.node):
		return _blue_police
	var d_u: float = _find_nearest_lane_dist("main_loop", player_pos_u)
	_blue_police = _create_car("police_car", "police_blue", "main_loop", d_u + _m(9.0), MAIN_SPEED_MPS, true, true, 0)
	_blue_state = BluePoliceState.LOOP_60M
	_blue_police.police_state = BluePoliceState.LOOP_60M
	return _blue_police


func spawn_final_wave_police() -> Array[HoverCar]:
	if not _final_wave_police.is_empty():
		return _final_wave_police
	var total_u: float = float(_lanes["high_loop"]["total_u"])
	for i in 3:
		var d_u: float = (float(i) / 3.0) * total_u
		var p: HoverCar = _create_car("police_car", "police_red", "high_loop", d_u, 18.0, true, false, 0)
		_final_wave_police.append(p)
	return _final_wave_police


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
	_update_ambient_multimeshes(dt)

	var platforms: Array = _arena.get("platforms", [])
	var max_dist_u: float = _m(MAX_VISIBLE_DIST_M)
	var max_dist_sq: float = max_dist_u * max_dist_u
	var traffic_candidates: Array = []

	for car in _cars:
		car.prev_pos_u = car.pos_u

		if car == _blue_police:
			_step_blue_police(car, dt, player_pos_u)
		else:
			_step_lane_car(car, dt, player_pos_u)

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


func _step_lane_car(car: HoverCar, dt: float, player_pos_u: Vector3) -> void:
	if car.lane_id == "" or not _lanes.has(car.lane_id):
		return
	var step_u: float = _m(car.speed_mps) * dt
	car.dist_u += step_u

	var lane: Dictionary = _lanes[car.lane_id]
	var total_u: float = float(lane["total_u"])
	var closed: bool = bool(lane["closed"])

	# Keep main_approach endlessly populated below Building 3 while smoothly handing off any car near the player into main_loop!
	if not closed and car.lane_id == "main_approach" and car.dist_u >= total_u:
		var dist_to_player_m: float = car.pos_u.distance_to(player_pos_u) * M_PER_UNIT
		if dist_to_player_m <= 80.0:
			car.lane_id = "main_loop"
			car.dist_u = fposmod(car.dist_u - total_u, float(_lanes["main_loop"]["total_u"]))
		else:
			car.dist_u = fposmod(car.dist_u, total_u)

	var s: Dictionary = _sample_lane(car.lane_id, car.dist_u)
	var target_pos: Vector3 = s["pos"]
	target_pos.y += _m(0.14) * sin(_sim_time * 1.9 + float(car.id) * 0.7)
	car.pos_u = target_pos
	car.yaw_rad = lerp_angle(car.yaw_rad, float(s["yaw"]), clampf(dt * 4.5, 0.0, 1.0))


func _step_blue_police(car: HoverCar, dt: float, player_pos_u: Vector3) -> void:
	match _blue_state:
		BluePoliceState.LOOP_60M:
			_step_lane_car(car, dt, player_pos_u)
			if is_player_on_blue_police(player_pos_u):
				_blue_state = BluePoliceState.LOOP_HIGH_95M
				car.police_state = BluePoliceState.LOOP_HIGH_95M
				car.lane_id = "high_loop"
				car.dist_u = _find_nearest_lane_dist("high_loop", car.pos_u)
				car.speed_mps = 18.0
				car.state_t = 0.0

		BluePoliceState.LOOP_HIGH_95M:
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
				car.yaw_rad = 0.0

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
# PUBLIC QUERY & VALIDATION API
# =============================================================================

func get_car_by_platform(plat_idx: int) -> HoverCar:
	return _plat_to_car.get(plat_idx, null)


func get_all_rideable_cars() -> Array[HoverCar]:
	return _rideable_cars


func get_all_cars() -> Array[HoverCar]:
	return _cars


func get_ambient_car_count() -> int:
	return _ambient_cars.size()


func is_player_on_blue_police(player_pos_u: Vector3) -> bool:
	if _blue_police == null:
		return false
	var c: Vector3 = _blue_police.pos_u
	var top_y: float = c.y + _blue_police.deck_y_u
	var dx: float = absf(player_pos_u.x - c.x)
	var dz: float = absf(player_pos_u.z - c.z)
	return dx <= _blue_police.half_x_u + 0.65 and dz <= _blue_police.half_z_u + 0.65 and absf(player_pos_u.y - top_y) <= 1.2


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
