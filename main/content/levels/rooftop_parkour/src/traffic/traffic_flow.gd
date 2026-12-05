extends Node3D
## Continuous, always-jumpable traffic field over the lower-city river.
##
## Every car is a real platform (deck top / prev+curr transform / carry maths)
## and every vehicle family is represented.  Rendering is batched into one
## MultiMesh per kind plus one additive head/tail light MultiMesh.
##
## The field is packed by physical car length, not a uniform truck pitch, so
## varying types still keep >50% top-view density.  Speeds are per-car; a
## simple car-following rule keeps gaps valid while relative spacing changes.

const U := 1.0 / 0.547
const TrafficPath := preload("res://rooftop_parkour/src/traffic/traffic_path.gd")
const FlowCar := preload("res://rooftop_parkour/src/traffic/traffic_flow_car.gd")
const VehicleFactory := preload("res://rooftop_parkour/src/vehicles/vehicle_factory.gd")
const CityLots := preload("res://rooftop_parkour/src/city/city_lots.gd")

const VEHICLE_SCENES := {
	"truck": "res://rooftop_parkour/src/vehicles/truck/truck.tscn",
	"sedan": "res://rooftop_parkour/src/vehicles/sedan/sedan.tscn",
	"luxury": "res://rooftop_parkour/src/vehicles/luxury/luxury.tscn",
}
const FACTORY_KINDS := ["cargo_truck", "sedan_normal", "sedan_luxury"]
const KINDS := ["truck", "sedan", "luxury", "cargo_truck", "sedan_normal", "sedan_luxury"]
const KIND_PATTERN := [
	"truck", "sedan", "luxury", "cargo_truck", "sedan_normal", "sedan_luxury",
	"cargo_truck", "sedan_normal", "truck", "sedan_luxury", "sedan", "luxury",
]

const FEEDER_POINTS := [
	Vector3(-820, 62, 2016), Vector3(-550, 62, 2016), Vector3(-300, 62, 2016),
	Vector3(-100, 62, 2016), Vector3(100, 62, 2016), Vector3(300, 62, 2016),
	Vector3(560, 62.6, 2025), Vector3(660, 63.4, 2100), Vector3(700, 64, 2250),
	Vector3(720, 64, 2500), Vector3(765, 64, 2750), Vector3(805, 64, 2960),
	Vector3(805, 64, 3075), Vector3(765, 64, 3140), Vector3(650, 64, 3150),
]

const LOOP_POINTS := [
	Vector3(650, 64, 3150), Vector3(560, 64, 3205), Vector3(470, 64, 3235),
	Vector3(382, 64, 3260), Vector3(378, 64, 3315), Vector3(412, 64, 3395),
	Vector3(450, 64, 3500), Vector3(440, 64, 3750), Vector3(420, 64, 4000),
	Vector3(300, 64, 4180), Vector3(150, 64, 4300), Vector3(-50, 64, 4325),
	Vector3(-250, 64, 4330), Vector3(-400, 64, 4230), Vector3(-480, 64, 4100),
	Vector3(-470, 64, 3850), Vector3(-450, 64, 3600), Vector3(-420, 64, 3420),
	Vector3(-388, 64, 3288), Vector3(-500, 64, 3240), Vector3(-600, 64, 3202),
	Vector3(-665, 64, 3168), Vector3(-694, 64, 3136), Vector3(-682, 64, 3108),
	Vector3(-635, 64, 3105), Vector3(-500, 64, 3105), Vector3(-300, 64, 3105),
	Vector3(0, 64, 3105), Vector3(300, 64, 3105), Vector3(500, 64, 3105),
	Vector3(645, 64, 3105), Vector3(692, 64, 3110), Vector3(716, 64, 3128),
	Vector3(696, 64, 3148),
]

const LANES := [
	{"lat": -20.0, "y_off": -2.6, "dir": 1.0, "speed": 30.0, "near": false, "feeder": 30, "loop": 46},
	{"lat": -10.0, "y_off":  2.4, "dir": 1.0, "speed": 32.0, "near": true,  "feeder": 34, "loop": 52},
	{"lat":   0.0, "y_off": -0.4, "dir": 1.0, "speed": 34.0, "near": true,  "feeder": 36, "loop": 56},
	{"lat":  10.0, "y_off":  2.8, "dir": 1.0, "speed": 32.0, "near": true,  "feeder": 34, "loop": 52},
	{"lat":  20.0, "y_off": -2.2, "dir": 1.0, "speed": 30.0, "near": false, "feeder": 30, "loop": 46},
]
const BASE_Y := 62.0
const MIN_GAP_M := 4.5

const LIGHT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
varying vec3 c;
void vertex() { c = INSTANCE_CUSTOM.rgb; }
void fragment() { ALBEDO = c * 3.2; }
"""

const FAR_BODY_SHADER := """
shader_type spatial;
render_mode shadows_disabled;
varying vec3 paint_c;
void vertex() { paint_c = INSTANCE_CUSTOM.rgb; }
void fragment() {
	ALBEDO = mix(paint_c * 1.15, COLOR.rgb, COLOR.a);
	METALLIC = 0.45;
	ROUGHNESS = 0.38;
}
"""

var cars: Array = []
var _feeder_lanes: Array = []
var _loop_lanes: Array = []
var _target_feeder_counts: Array = []
var _feeder_path: RefCounted = null
var _loop_path: RefCounted = null
var _loop_handoff_s := 0.0
const _DODGE_CANDS := [
	Vector2(0.0, 5.8), Vector2(0.0, -2.4), Vector2(0.0, 7.4),
	Vector2(2.8, 5.2), Vector2(-2.8, 5.2),
	Vector2(3.4, 0.0), Vector2(-3.4, 0.0),
	Vector2(3.6, 6.8), Vector2(-3.6, 6.8),
	Vector2(0.0, 8.8), Vector2(4.2, -2.2), Vector2(-4.2, -2.2),
	Vector2(0.0, 10.6), Vector2(0.0, 12.2),
	Vector2(3.2, 10.6), Vector2(-3.2, 10.6),
]
var _player_car = null
var _built := false
var _time := 0.0
var _mm := {}
var _mmi := {}
var _mm_near := {}
var _mm_far := {}
var _mm_near_arr: Array = []
var _mm_far_arr: Array = []
var _mm_near_cnt := PackedInt32Array()
var _mm_far_cnt := PackedInt32Array()
var _car_kind_idx := PackedInt32Array()
var _car_paint_custom: Array = []
var _car_light_cols: Array = []
var _far_body_mat: ShaderMaterial = null
var _cursor := {}
var _meshes_near := {}
var _meshes_far := {}
var _light_mm: MultiMesh
var _light_mmi: MultiMeshInstance3D
var _light_mat: ShaderMaterial
var _light_local_xfs: Array = [] # 4 precomputed local Transform3Ds per car
var _step_tick := 0
var _collision_count := 0
var _main_max_accel_mps2 := 0.0

# Pre-baked 1m path lookup tables (eliminates per-frame sample_at/curvature_at Dictionary allocs).
const _PATH_STEP_M := 1.0
var _f_pos := PackedVector3Array()
var _f_tan := PackedVector3Array()
var _f_curv := PackedFloat32Array()
var _f_min_c70 := PackedFloat32Array()
var _f_max_c70 := PackedFloat32Array()
var _f_len := 0.0
var _f_count := 0
var _l_pos := PackedVector3Array()
var _l_tan := PackedVector3Array()
var _l_curv := PackedFloat32Array()
var _l_min_c70 := PackedFloat32Array()
var _l_max_c70 := PackedFloat32Array()
var _l_len := 0.0
var _l_count := 0
var _samp_pt := Vector3.ZERO
var _samp_tan := Vector3(1, 0, 0)

# Static building / landmark / Building-C obstacle grid along corridors.
var _obs_cx := PackedFloat32Array()
var _obs_cz := PackedFloat32Array()
var _obs_hx := PackedFloat32Array()
var _obs_hz := PackedFloat32Array()
var _obs_y0 := PackedFloat32Array()
var _obs_y1 := PackedFloat32Array()
var _obs_grid := {}
const _OBS_CELL_M := 40.0

# Flat SoA car state & zero-allocation linked-list spatial hash.
const _HASH_SIZE := 2048
const _HASH_MASK := 2047
var _car_px := PackedFloat32Array()
var _car_py := PackedFloat32Array()
var _car_pz := PackedFloat32Array()
var _car_rxx := PackedFloat32Array()
var _car_rxz := PackedFloat32Array()
var _car_rzx := PackedFloat32Array()
var _car_rzz := PackedFloat32Array()
var _car_hx := PackedFloat32Array()
var _car_hz := PackedFloat32Array()
var _car_hy := PackedFloat32Array()
var _car_cx := PackedInt32Array()
var _car_cz := PackedInt32Array()
var _hash_head := PackedInt32Array()
var _hash_next := PackedInt32Array()
var _nbr_buf := PackedInt32Array()
var _yield_buf := PackedInt32Array()
var _follow_scales := PackedFloat32Array()
var _follow_min_scales := PackedFloat32Array()
const _SCALE_U_XF := Transform3D(Basis(Vector3(U, 0, 0), Vector3(0, U, 0), Vector3(0, 0, U)), Vector3.ZERO)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func build() -> void:
	if _built:
		return
	_built = true
	_build_paths_and_clear()
	_build_meshes()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var serial := 0
	for lane_i in LANES.size():
		serial = _build_lane(lane_i, serial, rng)
	_finalize_flow_build()


func build_async() -> void:
	if _built:
		return
	_built = true
	var tree := get_tree()
	_build_paths_and_clear()
	for kind in KINDS:
		_build_mesh_kind(kind)
		if tree != null:
			await tree.process_frame
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var serial := 0
	for lane_i in LANES.size():
		serial = _build_lane(lane_i, serial, rng)
		if tree != null:
			await tree.process_frame
	_finalize_flow_build()


func _build_paths_and_clear() -> void:
	_feeder_path = TrafficPath.new()
	_feeder_path.setup(FEEDER_POINTS, false, 2.5)
	_loop_path = TrafficPath.new()
	_loop_path.setup(LOOP_POINTS, true, 2.5)
	_loop_handoff_s = float(_loop_path.closest_s(FEEDER_POINTS[FEEDER_POINTS.size() - 1]))
	_feeder_lanes.clear()
	_loop_lanes.clear()
	_target_feeder_counts.clear()
	_bake_path_tables()
	_build_static_obstacle_grid()


func _bake_path_tables() -> void:
	for is_loop in [false, true]:
		var path: RefCounted = _loop_path if is_loop else _feeder_path
		var total_len: float = float(path.total_length)
		var count: int = maxi(2, int(ceil(total_len / _PATH_STEP_M)) + 1)
		var pos_arr := PackedVector3Array()
		var tan_arr := PackedVector3Array()
		var curv_arr := PackedFloat32Array()
		var min_c_arr := PackedFloat32Array()
		var max_c_arr := PackedFloat32Array()
		pos_arr.resize(count)
		tan_arr.resize(count)
		curv_arr.resize(count)
		min_c_arr.resize(count)
		max_c_arr.resize(count)
		for k in count:
			var s_m := minf(float(k) * _PATH_STEP_M, total_len)
			var sm: Dictionary = path.sample_at(s_m)
			pos_arr[k] = sm["pos"]
			tan_arr[k] = sm["tangent"]
			curv_arr[k] = float(sm["curvature"])
		if is_loop:
			pos_arr[count - 1] = pos_arr[0]
			tan_arr[count - 1] = tan_arr[0]
			curv_arr[count - 1] = curv_arr[0]
		var look_steps := int(ceil(70.0 / _PATH_STEP_M))
		var wrap_n := count - 1
		for k in count:
			var mn := curv_arr[k]
			var mx := mn
			for d in range(1, look_steps + 1):
				var idx := posmod(k + d, wrap_n) if is_loop else mini(k + d, count - 1)
				var cv := curv_arr[idx]
				mn = minf(mn, cv)
				mx = maxf(mx, cv)
			min_c_arr[k] = mn
			max_c_arr[k] = mx
		if is_loop:
			_l_pos = pos_arr
			_l_tan = tan_arr
			_l_curv = curv_arr
			_l_min_c70 = min_c_arr
			_l_max_c70 = max_c_arr
			_l_len = total_len
			_l_count = count
		else:
			_f_pos = pos_arr
			_f_tan = tan_arr
			_f_curv = curv_arr
			_f_min_c70 = min_c_arr
			_f_max_c70 = max_c_arr
			_f_len = total_len
			_f_count = count


func _build_static_obstacle_grid() -> void:
	_obs_grid.clear()
	var cands: Array = []
	for cz in range(0, 24):
		for cx in range(0, 16):
			for b in CityLots.chunk_boxes_m(cx, cz, 1):
				cands.append(b)
	for b in CityLots.get_landmark_boxes_m():
		cands.append(b)
	# Keep-out for Building C rooftop/facade south of feeder spawn (C_Z1 = 1988.0).
	cands.append({"cx": 0.0, "cz": 1956.0, "hx": 60.0, "hz": 32.0, "y0": 0.0, "y1": 76.0})

	var kept: Array = []
	for b in cands:
		var bx := float(b["cx"])
		var bz := float(b["cz"])
		var bhx := float(b["hx"])
		var bhz := float(b["hz"])
		var near_corridor := false
		for path_pts in [_f_pos, _l_pos]:
			var p_arr: PackedVector3Array = path_pts
			var p_cnt := p_arr.size()
			var step := 6
			var k := 0
			while k < p_cnt:
				var p := p_arr[k]
				var dx := maxf(absf(p.x - bx) - bhx, 0.0)
				var dz := maxf(absf(p.z - bz) - bhz, 0.0)
				if dx <= 64.0 and dz <= 64.0:
					near_corridor = true
					break
				k += step
			if near_corridor:
				break
		if near_corridor:
			kept.append(b)

	var kn := kept.size()
	_obs_cx.resize(kn)
	_obs_cz.resize(kn)
	_obs_hx.resize(kn)
	_obs_hz.resize(kn)
	_obs_y0.resize(kn)
	_obs_y1.resize(kn)
	for oi in kn:
		var b: Dictionary = kept[oi]
		var bx := float(b["cx"])
		var bz := float(b["cz"])
		var bhx := float(b["hx"])
		var bhz := float(b["hz"])
		_obs_cx[oi] = bx
		_obs_cz[oi] = bz
		_obs_hx[oi] = bhx
		_obs_hz[oi] = bhz
		_obs_y0[oi] = float(b["y0"])
		_obs_y1[oi] = float(b["y1"])
		var x0 := int(floor((bx - bhx - 16.0) / _OBS_CELL_M))
		var x1 := int(floor((bx + bhx + 16.0) / _OBS_CELL_M))
		var z0 := int(floor((bz - bhz - 16.0) / _OBS_CELL_M))
		var z1 := int(floor((bz + bhz + 16.0) / _OBS_CELL_M))
		for gz in range(z0, z1 + 1):
			for gx in range(x0, x1 + 1):
				var key := ((gx + 1024) << 12) | (gz + 1024)
				if not _obs_grid.has(key):
					_obs_grid[key] = PackedInt32Array([oi])
				else:
					var arr: PackedInt32Array = _obs_grid[key]
					arr.append(oi)
					_obs_grid[key] = arr


func _build_lane(lane_i: int, serial: int, rng: RandomNumberGenerator) -> int:
	var feeder_len: float = float(_feeder_path.total_length)
	var loop_len: float = float(_loop_path.total_length)
	var lane: Dictionary = LANES[lane_i]
	var lat := float(lane["lat"])
	var y_off := float(lane["y_off"])
	var dir := float(lane["dir"])
	var lane_speed := float(lane["speed"])
	var feeder_count := int(lane["feeder"])
	var loop_count := int(lane["loop"])
	_target_feeder_counts.append(feeder_count)

	var f_list: Array = []
	var f_step := feeder_len / float(feeder_count)
	for i in feeder_count:
		var kind: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
		var s_m := clampf((float(i) + 0.5 + rng.randf_range(-0.08, 0.08)) * f_step, 10.0, feeder_len - 12.0)
		var car = FlowCar.new()
		car.auto_wrap = false
		car.route_kind = "feeder"
		car.just_teleported = true
		car.setup(kind, lane_i, lat + rng.randf_range(-0.10, 0.10), y_off + rng.randf_range(-0.20, 0.20), s_m, dir, serial, _feeder_path, lane_speed)
		car.flow_index = cars.size()
		add_child(car)
		cars.append(car)
		f_list.append(car)
		serial += 1
	_enforce_initial_lane_clearance(f_list, _feeder_path, feeder_len, false)
	_feeder_lanes.append(f_list)

	var l_list: Array = []
	var l_step := loop_len / float(loop_count)
	for i in loop_count:
		var kind2: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
		var s_m2 := fposmod((float(i) + 0.5 + rng.randf_range(-0.08, 0.08)) * l_step, loop_len)
		var car2 = FlowCar.new()
		car2.auto_wrap = false
		car2.route_kind = "loop"
		car2.just_teleported = true
		car2.setup(kind2, lane_i, lat + rng.randf_range(-0.10, 0.10), y_off + rng.randf_range(-0.20, 0.20), s_m2, dir, serial, _loop_path, lane_speed)
		car2.flow_index = cars.size()
		add_child(car2)
		cars.append(car2)
		l_list.append(car2)
		serial += 1
	_enforce_initial_lane_clearance(l_list, _loop_path, loop_len, true)
	_loop_lanes.append(l_list)
	return serial


func _enforce_initial_lane_clearance(arr: Array, path: RefCounted, span: float, closed: bool) -> void:
	var n := arr.size()
	if n < 2 or path == null or not path.is_ready():
		return
	_sort_lane(arr, span)
	var limit := n if closed else n - 1
	for _pass in 4:
		var changed := false
		for i in limit:
			var c1 = arr[i]
			var c2 = arr[(i + 1) % n]
			var ds: float = c2.flow_s - c1.flow_s
			if ds <= 0.0:
				ds += span
			var scale: float = minf(_lane_scale_at(path, c1.flow_s, c1.lateral_m, c1.direction),
				_lane_scale_at(path, c2.flow_s, c2.lateral_m, c2.direction))
			var req_ds: float = (float(c1.deck_size_m.y) * 0.5 + float(c2.deck_size_m.y) * 0.5 + MIN_GAP_M + 1.5) / maxf(scale, 0.25)
			if ds < req_ds:
				var shift: float = req_ds - ds
				c1.flow_s = fposmod(c1.flow_s - shift, span) if closed else maxf(8.0, c1.flow_s - shift)
				c1.just_teleported = true
				c1.refresh_position(0.0)
				c1.prev_transform = c1.curr_transform
				changed = true
		if not changed:
			break
		_sort_lane(arr, span)


func _init_car_soa() -> void:
	var n := cars.size()
	_car_px.resize(n)
	_car_py.resize(n)
	_car_pz.resize(n)
	_car_rxx.resize(n)
	_car_rxz.resize(n)
	_car_rzx.resize(n)
	_car_rzz.resize(n)
	_car_hx.resize(n)
	_car_hz.resize(n)
	_car_hy.resize(n)
	_car_cx.resize(n)
	_car_cz.resize(n)
	_hash_head.resize(_HASH_SIZE)
	_hash_head.fill(-1)
	_hash_next.resize(n)
	_nbr_buf.resize(128)
	_yield_buf.resize(128)
	for i in n:
		var c = cars[i]
		c.flow_index = i
		_car_hx[i] = float(c.deck_half_m.x)
		_car_hz[i] = float(c.deck_half_m.y)
		_car_hy[i] = float(c.deck_height_m)
	_sync_car_soa_from_transforms()


func _finalize_flow_build() -> void:
	_init_car_soa()
	for _init_pass in 3:
		_resolve_residual_overlaps(0.0, true)
		_sync_car_soa_from_transforms()
	for c in cars:
		c.refresh_position(0.0, true)
		c.prev_transform = c.curr_transform
		c.just_teleported = true
		c.inst_accel_mps2 = 0.0
	_sync_car_soa_from_transforms()
	_build_multimeshes()
	_build_lights()
	var feeder_len: float = float(_feeder_path.total_length)
	var loop_len: float = float(_loop_path.total_length)
	var density := _density_percent()
	print("[traffic] uniform curved flow: %d feeder + %d uptown loop = %d cars over %d lanes (feeder=%.0fm loop=%.0fm, density %.0f%%)" % [
		_count_route("feeder"), _count_route("loop"), cars.size(), LANES.size(), feeder_len, loop_len, density])


func _build_meshes() -> void:
	for kind in KINDS:
		_build_mesh_kind(kind)


func _build_mesh_kind(kind: String) -> void:
	if _far_body_mat == null:
		_far_body_mat = ShaderMaterial.new()
		var fsh := Shader.new()
		fsh.code = FAR_BODY_SHADER
		_far_body_mat.shader = fsh
	if VEHICLE_SCENES.has(kind):
		var scene_path := String(VEHICLE_SCENES[kind])
		var mesh := _bake_scene_mesh(scene_path)
		if mesh == null or mesh.get_surface_count() == 0:
			push_error("[traffic_flow] failed to bake vehicle scene: %s" % scene_path)
		_prepare_flow_material(mesh)
		_meshes_near[kind] = mesh
		_meshes_far[kind] = _build_far_silhouette_mesh(kind)
	elif kind in FACTORY_KINDS:
		var info: Dictionary = VehicleFactory.get_deck_info(kind)
		var deck_y_m: float = float(info.get("deck_y_m", 2.0))
		var to_meter := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE / U), Vector3(0.0, -deck_y_m, 0.0))
		var inst_near: Node3D = VehicleFactory.create_vehicle(kind, 1, false)
		var mesh_near := _bake_node_mesh(inst_near, to_meter)
		inst_near.free()
		_meshes_near[kind] = mesh_near
		_meshes_far[kind] = _build_far_silhouette_mesh(kind)


func _build_far_silhouette_mesh(kind: String) -> ArrayMesh:
	var def: Dictionary = FlowCar.KINDS.get(kind, FlowCar.KINDS["truck"])
	var sz: Vector2 = def["size"]
	var h: float = float(def["height"])
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull_y0 := -h
	var hull_y1 := -h * 0.34
	_append_box_to_st(st, Vector3(0.0, (hull_y0 + hull_y1) * 0.5, 0.0), Vector3(hx, (hull_y1 - hull_y0) * 0.5, hz), Color(0.0, 0.0, 0.0, 0.0))
	var cab_y0 := hull_y1
	var cab_y1 := 0.0
	_append_box_to_st(st, Vector3(0.0, (cab_y0 + cab_y1) * 0.5, hz * 0.04), Vector3(hx * 0.86, (cab_y1 - cab_y0) * 0.5, hz * 0.76), Color(0.06, 0.09, 0.14, 0.72))
	st.generate_normals()
	st.set_material(_far_body_mat)
	var out := ArrayMesh.new()
	st.commit(out)
	return out


static func _append_box_to_st(st: SurfaceTool, center: Vector3, half: Vector3, col: Color) -> void:
	var x0 := center.x - half.x
	var x1 := center.x + half.x
	var y0 := center.y - half.y
	var y1 := center.y + half.y
	var z0 := center.z - half.z
	var z1 := center.z + half.z
	var c000 := Vector3(x0, y0, z0)
	var c100 := Vector3(x1, y0, z0)
	var c110 := Vector3(x1, y1, z0)
	var c010 := Vector3(x0, y1, z0)
	var c001 := Vector3(x0, y0, z1)
	var c101 := Vector3(x1, y0, z1)
	var c111 := Vector3(x1, y1, z1)
	var c011 := Vector3(x0, y1, z1)
	var faces := [
		[c001, c101, c111, c011], # +Z
		[c100, c000, c010, c110], # -Z
		[c101, c100, c110, c111], # +X
		[c000, c001, c011, c010], # -X
		[c011, c111, c110, c010], # +Y
		[c000, c100, c101, c001], # -Y
	]
	st.set_color(col)
	for f in faces:
		st.add_vertex(f[0])
		st.add_vertex(f[1])
		st.add_vertex(f[2])
		st.add_vertex(f[0])
		st.add_vertex(f[2])
		st.add_vertex(f[3])


func _bake_scene_mesh(scene_path: String) -> ArrayMesh:
	if not ResourceLoader.exists(scene_path):
		push_error("[traffic_flow] missing vehicle scene: %s" % scene_path)
		return ArrayMesh.new()
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return ArrayMesh.new()
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return ArrayMesh.new()
	add_child(inst)
	var mesh := _bake_node_mesh(inst, Transform3D.IDENTITY)
	remove_child(inst)
	inst.free()
	return mesh


func _bake_node_mesh(root: Node3D, base_xf: Transform3D) -> ArrayMesh:
	var buckets := {}
	var mat_order: Array = []
	_collect_baked_surfaces(root, base_xf, buckets, mat_order)
	var out := ArrayMesh.new()
	for mat in mat_order:
		var st: SurfaceTool = buckets[mat]
		if mat != null:
			st.set_material(mat)
		st.commit(out)
	return out


func _collect_baked_surfaces(node: Node, parent_xf: Transform3D, buckets: Dictionary, mat_order: Array) -> void:
	if node is Node3D and not (node as Node3D).visible:
		return
	var lname := node.name.to_lower()
	if "rain" in lname or "beam" in lname or "cone" in lname or "smoke" in lname or "particle" in lname:
		return
	var cur_xf := parent_xf
	if node is Node3D:
		cur_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var sc := mi.mesh.get_surface_count()
			for s in sc:
				if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var mat: Material = mi.get_active_material(s)
				if not buckets.has(mat):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					buckets[mat] = st
					mat_order.append(mat)
				(buckets[mat] as SurfaceTool).append_from(mi.mesh, s, cur_xf)
	for child in node.get_children():
		_collect_baked_surfaces(child, cur_xf, buckets, mat_order)


func _prepare_flow_material(mesh: ArrayMesh) -> void:
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var m = mesh.surface_get_material(s)
		if m is ShaderMaterial:
			var sm: ShaderMaterial = m
			var spath := sm.shader.resource_path if sm.shader != null else ""
			if spath.ends_with("vehicle_paint.gdshader"):
				sm.set_shader_parameter("metallic", 0.55)
				sm.set_shader_parameter("roughness", 0.36)
				sm.set_shader_parameter("clearcoat_amount", 0.28)
				sm.set_shader_parameter("use_instance_color", true)


func _build_multimeshes() -> void:
	var k_counts := PackedInt32Array()
	k_counts.resize(KINDS.size())
	k_counts.fill(0)
	_car_kind_idx.resize(cars.size())
	_car_paint_custom.resize(cars.size())
	for ci in cars.size():
		var car = cars[ci]
		var ki := KINDS.find(String(car.vehicle_kind))
		if ki < 0:
			ki = 0
		_car_kind_idx[ci] = ki
		k_counts[ki] += 1
		_car_paint_custom[ci] = Color(car.paint_color.r, car.paint_color.g, car.paint_color.b, 1.0)

	_mm_near_arr.resize(KINDS.size())
	_mm_far_arr.resize(KINDS.size())
	_mm_near_cnt.resize(KINDS.size())
	_mm_far_cnt.resize(KINDS.size())
	var aabb_world := AABB(Vector3(-900.0, 40.0, 1950.0) * U, Vector3(1800.0, 64.0, 2500.0) * U)
	for ki in KINDS.size():
		var kind: String = KINDS[ki]
		var n := k_counts[ki]
		if n <= 0:
			_mm_near_arr[ki] = null
			_mm_far_arr[ki] = null
			continue
		for near in [true, false]:
			var key: String = kind + ("_near" if near else "_far")
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.instance_count = n
			mm.visible_instance_count = 0
			mm.mesh = _meshes_near[kind] if near else _meshes_far[kind]
			mm.custom_aabb = aabb_world
			for j in n:
				mm.set_instance_color(j, Color(1, 1, 1, 1))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Flow_" + key
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			add_child(mmi)
			_mm[key] = mm
			_mmi[key] = mmi
			if near:
				_mm_near[kind] = mm
				_mm_near_arr[ki] = mm
			else:
				_mm_far[kind] = mm
				_mm_far_arr[ki] = mm
	_pack_multimeshes(false, Vector3.ZERO, 0.0, 1.0, false)


func _build_lights() -> void:
	_light_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = LIGHT_SHADER
	_light_mat.shader = sh
	var bar := BoxMesh.new()
	bar.size = Vector3(1.0, 1.0, 1.0) * U
	_light_mm = MultiMesh.new()
	_light_mm.transform_format = MultiMesh.TRANSFORM_3D
	_light_mm.use_custom_data = true
	_light_mm.instance_count = cars.size() * 4
	_light_mm.mesh = bar
	_light_mm.custom_aabb = AABB(
		Vector3(-900.0, 40.0, 1950.0) * U,
		Vector3(1800.0, 64.0, 2500.0) * U)
	_light_mmi = MultiMeshInstance3D.new()
	_light_mmi.name = "FlowLights"
	_light_mmi.multimesh = _light_mm
	_light_mmi.material_override = _light_mat
	_light_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_light_mmi)
	_light_local_xfs.clear()
	_light_local_xfs.resize(cars.size() * 4)
	_car_light_cols.clear()
	_car_light_cols.resize(cars.size() * 4)
	var i := 0
	for car in cars:
		var half_x: float = car.deck_size_m.x * 0.5
		var half_z: float = car.deck_size_m.y * 0.5
		var front_b := Basis.IDENTITY.scaled(Vector3(maxf(1.2, car.deck_size_m.x * 0.74), 0.24, 0.32))
		var rear_b := Basis.IDENTITY.scaled(Vector3(maxf(1.2, car.deck_size_m.x * 0.78), 0.22, 0.28))
		var side_b := Basis.IDENTITY.scaled(Vector3(0.18, 0.20, maxf(1.8, car.deck_size_m.y * 0.64)))
		_light_local_xfs[i * 4 + 0] = Transform3D(front_b, Vector3(0.0, -0.34, -half_z + 0.12) * U)
		_light_local_xfs[i * 4 + 1] = Transform3D(rear_b, Vector3(0.0, -0.34, half_z - 0.12) * U)
		_light_local_xfs[i * 4 + 2] = Transform3D(side_b, Vector3(-half_x - 0.05, -0.44, 0.0) * U)
		_light_local_xfs[i * 4 + 3] = Transform3D(side_b, Vector3(half_x + 0.05, -0.44, 0.0) * U)
		var front := Color(1.0, 0.90, 0.72)
		var rear := Color(1.0, 0.10, 0.06)
		var side := Color(1.0, 0.56, 0.14)
		if car.vehicle_kind in ["police", "police_car"]:
			front = Color(0.65, 0.84, 1.0)
			rear = Color(1.0, 0.10, 0.08)
			side = Color(0.32, 0.72, 1.0)
		elif car.vehicle_kind in ["luxury", "sedan_luxury"]:
			front = Color(0.84, 0.94, 1.0)
			side = Color(0.38, 0.92, 1.0)
		elif car.vehicle_kind in ["sedan", "sedan_normal"]:
			front = Color(1.0, 0.80, 0.48)
			side = Color(0.95, 0.36, 0.65)
		var fc := Color(front.r, front.g, front.b, 1.0)
		var rc := Color(rear.r, rear.g, rear.b, 1.0)
		var sc := Color(side.r, side.g, side.b, 1.0)
		_car_light_cols[i * 4 + 0] = fc
		_car_light_cols[i * 4 + 1] = rc
		_car_light_cols[i * 4 + 2] = sc
		_car_light_cols[i * 4 + 3] = sc
		_light_mm.set_instance_custom_data(i * 4 + 0, fc)
		_light_mm.set_instance_custom_data(i * 4 + 1, rc)
		_light_mm.set_instance_custom_data(i * 4 + 2, sc)
		_light_mm.set_instance_custom_data(i * 4 + 3, sc)
		_update_light(i, car)
		i += 1
	_light_mm.visible_instance_count = cars.size() * 4


func _pack_multimeshes(has_cam: bool, cam_pos_m: Vector3, cam_fwd_x: float, cam_fwd_z: float, do_lights: bool) -> void:
	_mm_near_cnt.fill(0)
	_mm_far_cnt.fill(0)
	var l_vis := 0
	const NEAR_D2 := 98.0 * 98.0
	const FAR_D2 := 1550.0 * 1550.0
	const LIGHT_D2 := 950.0 * 950.0
	for i in cars.size():
		var car = cars[i]
		if _car_py[i] < -1e8:
			continue
		var xf: Transform3D = car.curr_transform
		var use_near := true
		var draw_light := do_lights
		if has_cam:
			var dx := _car_px[i] - cam_pos_m.x
			var dy := _car_py[i] - cam_pos_m.y
			var dz := _car_pz[i] - cam_pos_m.z
			var d2_xz := dx * dx + dz * dz
			var d2 := d2_xz + dy * dy
			if d2 > FAR_D2:
				continue
			if d2_xz > 2025.0 and absf(dy) < 120.0: # beyond 45m horizontally, cull behind camera
				var dot := dx * cam_fwd_x + dz * cam_fwd_z
				if dot < 0.0 and (dot * dot) > 0.12 * d2_xz:
					continue
			use_near = (car == _player_car) or (d2 < NEAR_D2)
			draw_light = do_lights and (d2 < LIGHT_D2)
		var ki := _car_kind_idx[i]
		if use_near:
			var mm: MultiMesh = _mm_near_arr[ki]
			if mm != null:
				var idx := _mm_near_cnt[ki]
				_mm_near_cnt[ki] = idx + 1
				mm.set_instance_transform(idx, xf * _SCALE_U_XF)
				mm.set_instance_custom_data(idx, _car_paint_custom[i])
		else:
			var mmf: MultiMesh = _mm_far_arr[ki]
			if mmf != null:
				var idx2 := _mm_far_cnt[ki]
				_mm_far_cnt[ki] = idx2 + 1
				mmf.set_instance_transform(idx2, xf * _SCALE_U_XF)
				mmf.set_instance_custom_data(idx2, _car_paint_custom[i])
		if draw_light:
			var src_b := i * 4
			var dst_b := l_vis * 4
			_light_mm.set_instance_transform(dst_b + 0, xf * _light_local_xfs[src_b + 0])
			_light_mm.set_instance_transform(dst_b + 1, xf * _light_local_xfs[src_b + 1])
			_light_mm.set_instance_transform(dst_b + 2, xf * _light_local_xfs[src_b + 2])
			_light_mm.set_instance_transform(dst_b + 3, xf * _light_local_xfs[src_b + 3])
			_light_mm.set_instance_custom_data(dst_b + 0, _car_light_cols[src_b + 0])
			_light_mm.set_instance_custom_data(dst_b + 1, _car_light_cols[src_b + 1])
			_light_mm.set_instance_custom_data(dst_b + 2, _car_light_cols[src_b + 2])
			_light_mm.set_instance_custom_data(dst_b + 3, _car_light_cols[src_b + 3])
			l_vis += 1
	for ki in KINDS.size():
		var mmn: MultiMesh = _mm_near_arr[ki]
		if mmn != null:
			mmn.visible_instance_count = _mm_near_cnt[ki]
		var mmf: MultiMesh = _mm_far_arr[ki]
		if mmf != null:
			mmf.visible_instance_count = _mm_far_cnt[ki]
	if do_lights and _light_mm != null:
		_light_mm.visible_instance_count = l_vis * 4


func _update_light(index: int, car) -> void:
	var xf: Transform3D = car.curr_transform
	var base := index * 4
	_light_mm.set_instance_transform(base + 0, xf * _light_local_xfs[base + 0])
	_light_mm.set_instance_transform(base + 1, xf * _light_local_xfs[base + 1])
	_light_mm.set_instance_transform(base + 2, xf * _light_local_xfs[base + 2])
	_light_mm.set_instance_transform(base + 3, xf * _light_local_xfs[base + 3])


func get_feeder_path() -> RefCounted:
	return _feeder_path


func get_loop_path() -> RefCounted:
	return _loop_path


func set_player_car(car) -> void:
	_player_car = car


func closest_car_to(pos_m: Vector3, max_dist_m := 120.0, route_filter := ""):
	var best = null
	var best_d2 := max_dist_m * max_dist_m
	var p := pos_m * U
	for car in cars:
		if not is_instance_valid(car):
			continue
		if not route_filter.is_empty() and String(car.route_kind) != route_filter:
			continue
		var d2: float = car.curr_transform.origin.distance_squared_to(p)
		if d2 < best_d2:
			best_d2 = d2
			best = car
	return best


func car_at_s(s_m: float, route_filter := "loop"):
	var path: RefCounted = _loop_path if route_filter == "loop" else _feeder_path
	if path == null:
		return null
	var target_m: Vector3 = path.point_at(s_m)
	return closest_car_to(target_m, 400.0, route_filter)


func pick_random_car_near(route_kind: String, target_s_m: float, radius_m := 95.0, exclude_car = null) -> Node3D:
	var rk := "loop" if route_kind == "loop" else "feeder"
	var path: RefCounted = _loop_path if rk == "loop" else _feeder_path
	if path == null or not path.is_ready():
		return null
	var total_len := float(path.total_length)
	var mid_cands: Array = []
	var all_cands: Array = []
	for r_mult in [1.0, 2.2, 5.0]:
		var lim := radius_m * float(r_mult)
		mid_cands.clear()
		all_cands.clear()
		for car in cars:
			if not is_instance_valid(car) or not car.visible:
				continue
			if String(car.route_kind) != rk:
				continue
			var ds := absf(float(car.flow_s) - target_s_m)
			if rk == "loop" and total_len > 1.0:
				ds = minf(ds, total_len - ds)
			if ds > lim:
				continue
			all_cands.append(car)
			if int(car.lane) in [1, 2, 3]:
				mid_cands.append(car)
		if not mid_cands.is_empty() or not all_cands.is_empty():
			break
	var pool: Array = mid_cands if not mid_cands.is_empty() else all_cands
	if pool.size() > 1 and exclude_car != null:
		var filtered: Array = []
		for c in pool:
			if c != exclude_car:
				filtered.append(c)
		if not filtered.is_empty():
			pool = filtered
	if pool.is_empty():
		return closest_car_to(path.point_at(target_s_m), 600.0, rk)
	return pool[randi() % pool.size()]


func _count_route(route_kind: String) -> int:
	var n := 0
	for car in cars:
		if is_instance_valid(car) and String(car.route_kind) == route_kind:
			n += 1
	return n


func _density_percent() -> float:
	var solid := 0.0
	var lat0 := INF
	var lat1 := -INF
	for car in cars:
		solid += car.deck_size_m.x * car.deck_size_m.y
		lat0 = minf(lat0, car.lateral_m - car.deck_half_m.x - 0.4)
		lat1 = maxf(lat1, car.lateral_m + car.deck_half_m.x + 0.4)
	var feeder_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2100.0
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4600.0
	var band: float = (feeder_len + loop_len) * maxf(lat1 - lat0, 1.0)
	return 100.0 * solid / maxf(band, 1.0)


func _process(_dt: float) -> void:
	# Advanced exactly once per traffic step by traffic.gd.
	pass


func advance(dt: float) -> void:
	if not _built:
		return
	_time += dt
	_step(dt)


func _sort_lane(arr: Array, span: float) -> void:
	for i in range(1, arr.size()):
		var cur = arr[i]
		var pcur: float = cur.flow_s if cur.direction > 0.0 else (span - cur.flow_s)
		var j := i - 1
		while j >= 0:
			var aj = arr[j]
			var paj: float = aj.flow_s if aj.direction > 0.0 else (span - aj.flow_s)
			if paj <= pcur:
				break
			arr[j + 1] = aj
			j -= 1
		arr[j + 1] = cur


func _curv_at_fast(is_loop: bool, s_m: float) -> float:
	if is_loop:
		if _l_count < 2:
			return 0.0
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		return lerpf(_l_curv[i0], _l_curv[i0 + 1], d - float(i0))
	if _f_count < 2:
		return 0.0
	var d2 := clampf(s_m, 0.0, _f_len)
	var i2 := mini(int(d2), _f_count - 2)
	return lerpf(_f_curv[i2], _f_curv[i2 + 1], d2 - float(i2))


func _lane_scale_at(path: RefCounted, s_m: float, lat_m: float, dir: float) -> float:
	if path == _loop_path:
		return clampf(1.0 + lat_m * _curv_at_fast(true, s_m) * dir, 0.25, 1.55)
	if path == _feeder_path:
		return clampf(1.0 + lat_m * _curv_at_fast(false, s_m) * dir, 0.25, 1.55)
	if path == null or not path.is_ready():
		return 1.0
	var curv: float = float(path.curvature_at(s_m)) * dir
	return clampf(1.0 + lat_m * curv, 0.25, 1.55)


func _lookahead_min_scale_fast(is_loop: bool, s_m: float, lat_m: float, dir: float) -> float:
	var ld := lat_m * dir
	if is_loop:
		if _l_count < 2:
			return 1.0
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		var c := _l_min_c70[i0] if ld >= 0.0 else _l_max_c70[i0]
		return clampf(1.0 + ld * c, 0.25, 1.55)
	if _f_count < 2:
		return 1.0
	var d2 := clampf(s_m, 0.0, _f_len)
	var i2 := mini(int(d2), _f_count - 2)
	var c2 := _f_min_c70[i2] if ld >= 0.0 else _f_max_c70[i2]
	return clampf(1.0 + ld * c2, 0.25, 1.55)


func _fill_sample(is_loop: bool, s_m: float) -> void:
	if is_loop:
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		var t := d - float(i0)
		_samp_pt = _l_pos[i0].lerp(_l_pos[i0 + 1], t)
		_samp_tan = _l_tan[i0].lerp(_l_tan[i0 + 1], t)
	else:
		var d2 := clampf(s_m, 0.0, _f_len)
		var i2 := mini(int(d2), _f_count - 2)
		var t2 := d2 - float(i2)
		_samp_pt = _f_pos[i2].lerp(_f_pos[i2 + 1], t2)
		_samp_tan = _f_tan[i2].lerp(_f_tan[i2 + 1], t2)


func _is_pose_clear_of_obstacles(px: float, py: float, pz: float,
		rxx: float, rxz: float, rzx: float, rzz: float,
		hx: float, hz: float, hy: float, margin_xz := 1.2) -> bool:
	var ex := absf(rxx) * hx + absf(rzx) * hz
	var ez := absf(rxz) * hx + absf(rzz) * hz
	if absf(px) < 62.0 + ex and pz - ez < 1990.0 and py > 0.0 and (py - hy) < 76.0:
		return false
	if _obs_grid.is_empty():
		return true
	var gx0 := int(floor((px - ex - margin_xz) / _OBS_CELL_M))
	var gx1 := int(floor((px + ex + margin_xz) / _OBS_CELL_M))
	var gz0 := int(floor((pz - ez - margin_xz) / _OBS_CELL_M))
	var gz1 := int(floor((pz + ez + margin_xz) / _OBS_CELL_M))
	for gz in range(gz0, gz1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := ((gx + 1024) << 12) | (gz + 1024)
			if not _obs_grid.has(key):
				continue
			var arr: PackedInt32Array = _obs_grid[key]
			for idx in arr.size():
				var oi := arr[idx]
				if py <= _obs_y0[oi] + 0.1 or (py - hy - 0.5) >= _obs_y1[oi]:
					continue
				if absf(px - _obs_cx[oi]) < _obs_hx[oi] + ex + margin_xz and absf(pz - _obs_cz[oi]) < _obs_hz[oi] + ez + margin_xz:
					return false
	return true


func _cars_vertically_clear(car_a, pos_a_y: float, car_b, pos_b_y: float, margin_y := 0.8) -> bool:
	var h_a := float(car_a.deck_height_m)
	var h_b := float(car_b.deck_height_m)
	return (pos_a_y - h_a - margin_y >= pos_b_y) or (pos_b_y - h_b - margin_y >= pos_a_y)


static func _obb_overlaps_xz_fast(pax: float, paz: float, axx: float, axz: float, azx: float, azz: float,
		hax: float, haz: float, pbx: float, pbz: float, bxx: float, bxz: float, bzx: float, bzz: float,
		hbx: float, hbz: float, margin_m: float) -> bool:
	var dx := pax - pbx
	var dz := paz - pbz
	var half_m := margin_m * 0.5
	var ea_x := hax + half_m
	var ea_z := haz + half_m
	var eb_x := hbx + half_m
	var eb_z := hbz + half_m
	if absf(dx * axx + dz * axz) >= ea_x + absf(bxx * axx + bxz * axz) * eb_x + absf(bzx * axx + bzz * axz) * eb_z:
		return false
	if absf(dx * azx + dz * azz) >= ea_z + absf(bxx * azx + bxz * azz) * eb_x + absf(bzx * azx + bzz * azz) * eb_z:
		return false
	if absf(dx * bxx + dz * bxz) >= eb_x + absf(axx * bxx + axz * bxz) * ea_x + absf(azx * bxx + azz * bxz) * ea_z:
		return false
	if absf(dx * bzx + dz * bzz) >= eb_z + absf(axx * bzx + axz * bzz) * ea_x + absf(azx * bzx + azz * bzz) * ea_z:
		return false
	return true


func _sync_car_soa_from_transforms() -> void:
	var n := cars.size()
	for i in n:
		var car = cars[i]
		if not is_instance_valid(car) or not car.visible:
			_car_py[i] = -1e9
			continue
		var xf: Transform3D = car.curr_transform
		_car_px[i] = xf.origin.x / U
		_car_py[i] = xf.origin.y / U
		_car_pz[i] = xf.origin.z / U
		var rxx := xf.basis.x.x
		var rxz := xf.basis.x.z
		var rx_inv := 1.0 / maxf(sqrt(rxx * rxx + rxz * rxz), 1e-6)
		_car_rxx[i] = rxx * rx_inv
		_car_rxz[i] = rxz * rx_inv
		var rzx := -xf.basis.z.x
		var rzz := -xf.basis.z.z
		var rz_inv := 1.0 / maxf(sqrt(rzx * rzx + rzz * rzz), 1e-6)
		_car_rzx[i] = rzx * rz_inv
		_car_rzz[i] = rzz * rz_inv


func _sync_one_car_soa(i: int, car) -> void:
	var xf: Transform3D = car.curr_transform
	_car_px[i] = xf.origin.x / U
	_car_py[i] = xf.origin.y / U
	_car_pz[i] = xf.origin.z / U
	var rxx := xf.basis.x.x
	var rxz := xf.basis.x.z
	var rx_inv := 1.0 / maxf(sqrt(rxx * rxx + rxz * rxz), 1e-6)
	_car_rxx[i] = rxx * rx_inv
	_car_rxz[i] = rxz * rx_inv
	var rzx := -xf.basis.z.x
	var rzz := -xf.basis.z.z
	var rz_inv := 1.0 / maxf(sqrt(rzx * rzx + rzz * rzz), 1e-6)
	_car_rzx[i] = rzx * rz_inv
	_car_rzz[i] = rzz * rz_inv


func _rebuild_flat_hash(cell_m: float) -> void:
	_hash_head.fill(-1)
	var inv_c := 1.0 / cell_m
	for i in cars.size():
		if _car_py[i] < -1e8:
			_hash_next[i] = -1
			continue
		var cx := int(floor(_car_px[i] * inv_c)) + 4096
		var cz := int(floor(_car_pz[i] * inv_c)) + 4096
		_car_cx[i] = cx
		_car_cz[i] = cz
		var h := ((cx * 73856093) ^ (cz * 19349663)) & _HASH_MASK
		_hash_next[i] = _hash_head[h]
		_hash_head[h] = i


func _collect_flat_nbrs(car_idx: int, px: float, pz: float, cell_m: float, cell_rad := 1) -> int:
	var inv_c := 1.0 / cell_m
	var cx := int(floor(px * inv_c)) + 4096
	var cz := int(floor(pz * inv_c)) + 4096
	var cnt := 0
	for dz in range(-cell_rad, cell_rad + 1):
		var ncz := cz + dz
		for dx in range(-cell_rad, cell_rad + 1):
			var ncx := cx + dx
			var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
			var j := _hash_head[h]
			while j != -1:
				if j != car_idx and _car_cx[j] == ncx and _car_cz[j] == ncz:
					if cnt < 128:
						_nbr_buf[cnt] = j
						cnt += 1
				j = _hash_next[j]
	return cnt


func _step_lane_follow(arr: Array, path: RefCounted, span: float, dt: float, is_feeder: bool, lane_i: int) -> void:
	var n: int = arr.size()
	if n == 0 or path == null or not path.is_ready():
		return
	if n >= 2:
		_sort_lane(arr, span)
	var is_loop := not is_feeder
	var loop_len: float = _l_len if _l_count >= 2 else 4700.0
	if _follow_scales.size() < n:
		_follow_scales.resize(n)
		_follow_min_scales.resize(n)
	for i in n:
		var ci = arr[i]
		_follow_scales[i] = clampf(1.0 + float(ci.lateral_m) * _curv_at_fast(is_loop, float(ci.flow_s)) * float(ci.direction), 0.25, 1.55)
		_follow_min_scales[i] = _lookahead_min_scale_fast(is_loop, float(ci.flow_s), float(ci.lateral_m), float(ci.direction))
	var loop_merge_cands: Array = []
	var feeder_merge_cands: Array = []
	if is_feeder and lane_i < _loop_lanes.size():
		for lc0 in _loop_lanes[lane_i]:
			var ds0: float = fposmod(float(lc0.flow_s) - _loop_handoff_s + loop_len * 0.5, loop_len) - loop_len * 0.5
			if ds0 >= 0.0 and ds0 < 140.0:
				loop_merge_cands.append(lc0)
	elif not is_feeder and lane_i < _feeder_lanes.size():
		var f_len0: float = _f_len if _f_count >= 2 else 2696.0
		for fc0 in _feeder_lanes[lane_i]:
			if f_len0 - float(fc0.flow_s) < 180.0:
				feeder_merge_cands.append(fc0)
	for i in n:
		var car = arr[i]
		var scale_here := _follow_scales[i]
		var min_scale := _follow_min_scales[i]
		var target_world: float = car.desired_speed_mps

		if n >= 2 and (not is_feeder or i < n - 1):
			var ni := (i + 1) % n
			var ahead = arr[ni]
			var p: float = car.flow_s
			var pa: float = ahead.flow_s
			var ds := pa - p
			if ds <= 0.0:
				ds += span
			var a_scale := _follow_scales[ni]
			var a_min := _follow_min_scales[ni]
			var eff_scale := minf(min_scale, minf(a_scale, a_min))
			var world_gap: float = ds * eff_scale - (car.deck_size_m.y * 0.5 + ahead.deck_size_m.y * 0.5)
			var skip_brake := false
			if car.avoid_active or ahead.avoid_active or absf(car.dodge_y_m - ahead.dodge_y_m) > 0.6 or absf(car.dodge_lat_m - ahead.dodge_lat_m) > 1.2:
				var y_a := float(car.curr_transform.origin.y / U)
				var y_b := float(ahead.curr_transform.origin.y / U)
				if _cars_vertically_clear(car, y_a, ahead, y_b, 0.7):
					skip_brake = true
			if not skip_brake and world_gap < 16.0:
				var ahead_world: float = ahead.current_speed_mps * a_scale
				if world_gap < MIN_GAP_M:
					target_world = minf(target_world, maxf(2.0, ahead_world - (MIN_GAP_M - world_gap) * 3.8))
				else:
					target_world = minf(target_world, ahead_world + maxf(0.0, (world_gap - MIN_GAP_M) * 1.4))

		if is_feeder:
			var rem: float = span - car.flow_s
			if rem < 220.0 and not loop_merge_cands.is_empty():
				for lc in loop_merge_cands:
					var ls: float = lc.flow_s
					var ds_off: float = fposmod(ls - _loop_handoff_s + loop_len * 0.5, loop_len) - loop_len * 0.5
					var ds_merge: float = rem + ds_off
					var m_gap: float = ds_merge * min_scale - (float(car.deck_size_m.y) * 0.5 + float(lc.deck_size_m.y) * 0.5)
					if m_gap < 20.0:
						var lc_spd := float(lc.current_speed_mps) * clampf(1.0 + float(lc.lateral_m) * _curv_at_fast(true, ls) * float(lc.direction), 0.25, 1.55)
						if m_gap < MIN_GAP_M + 1.0:
							target_world = minf(target_world, maxf(2.0, lc_spd - (MIN_GAP_M + 1.0 - m_gap) * 3.5))
						else:
							target_world = minf(target_world, lc_spd + maxf(0.0, (m_gap - (MIN_GAP_M + 1.0)) * 1.4))
		else:
			var rem_l: float = fposmod(_loop_handoff_s - float(car.flow_s), loop_len)
			if rem_l < 180.0 and not feeder_merge_cands.is_empty():
				var f_len: float = _f_len if _f_count >= 2 else 2696.0
				for fc in feeder_merge_cands:
					var rem_f: float = f_len - float(fc.flow_s)
					var sep2 := rem_l - rem_f
					var req2: float = float(car.deck_size_m.y) * 0.5 + float(fc.deck_size_m.y) * 0.5 + MIN_GAP_M + 2.0
					if sep2 > 0.0 and sep2 < req2 + 12.0:
						var fc_spd := float(fc.current_speed_mps) * clampf(1.0 + float(fc.lateral_m) * _curv_at_fast(false, float(fc.flow_s)) * float(fc.direction), 0.25, 1.55)
						if sep2 < req2:
							target_world = minf(target_world, maxf(2.0, fc_spd - (req2 - sep2) * 2.4))
						else:
							target_world = minf(target_world, fc_spd + (sep2 - req2) * 1.2)
		var target_s := minf(target_world / maxf(scale_here, 0.55), float(car.desired_speed_mps) * 1.08)
		var rate := 22.0 if target_s < car.current_speed_mps else 14.0
		car.current_speed_mps = move_toward(car.current_speed_mps, target_s, rate * dt)
		# Inline edge separation to avoid a second full-lane pass.
		if n >= 2 and (not is_feeder or i < n - 1):
			var ni_s := (i + 1) % n
			var ahead_s = arr[ni_s]
			var skip_sep := false
			if car.avoid_active or ahead_s.avoid_active or absf(car.dodge_y_m - ahead_s.dodge_y_m) > 0.6 or absf(car.dodge_lat_m - ahead_s.dodge_lat_m) > 1.2:
				var ys1 := float(car.curr_transform.origin.y / U)
				var ys2 := float(ahead_s.curr_transform.origin.y / U)
				if _cars_vertically_clear(car, ys1, ahead_s, ys2, 0.6):
					skip_sep = true
			if not skip_sep:
				var gp_s: float = ahead_s.flow_s - car.flow_s
				if gp_s <= 0.0:
					gp_s += span
				var sc_s := minf(scale_here, _follow_scales[ni_s])
				var edge_s: float = gp_s * sc_s - (float(car.deck_size_m.y) * 0.5 + float(ahead_s.deck_size_m.y) * 0.5)
				if edge_s < 2.4:
					var tspd_s := maxf(1.0, float(ahead_s.current_speed_mps) * (0.68 if edge_s < 0.8 else 0.86))
					car.current_speed_mps = move_toward(car.current_speed_mps, tspd_s, 34.0 * maxf(dt, 0.0001))


func _verify_avoidance_obb_clear(car, is_loop: bool, lat_amp: float, y_amp: float, dur: float, nbr_cnt: int) -> bool:
	var span := _l_len if is_loop else _f_len
	if span < 1.0:
		return false
	var hax := float(car.deck_half_m.x)
	var haz := float(car.deck_half_m.y)
	var hay := float(car.deck_height_m)
	var car_dir := float(car.direction)
	var car_spd := float(car.current_speed_mps)
	var car_base_lat := float(car.lateral_m) + float(car.lane_offset) + float(car.dodge_lat_m)
	var car_base_y := float(car.y_offset) + float(car.dodge_y_m)
	for k in 7:
		var u := float(k) / 6.0
		var t_off := dur * u
		var bump := sin(PI * u) * sin(PI * u)
		var s_a: float = float(car.flow_s) + car_dir * car_spd * t_off
		if is_loop:
			s_a = fposmod(s_a, span)
		elif s_a >= span:
			return false
		_fill_sample(is_loop, s_a)
		var ta := _samp_tan
		var rxa_x := -ta.z
		var rxa_z := ta.x
		var rxa_l2 := rxa_x * rxa_x + rxa_z * rxa_z
		if rxa_l2 < 1e-6:
			rxa_x = 1.0
			rxa_z = 0.0
		else:
			var rxa_inv := 1.0 / sqrt(rxa_l2)
			rxa_x *= rxa_inv
			rxa_z *= rxa_inv
		var tot_lat_a := car_base_lat + lat_amp * bump
		var pax := _samp_pt.x + rxa_x * tot_lat_a
		var pay := _samp_pt.y + car_base_y + y_amp * bump
		var paz := _samp_pt.z + rxa_z * tot_lat_a
		var rza_x := ta.x * car_dir
		var rza_z := ta.z * car_dir
		var rza_l2 := rza_x * rza_x + rza_z * rza_z
		if rza_l2 < 1e-6:
			rza_x = car_dir
			rza_z = 0.0
		else:
			var rza_inv := 1.0 / sqrt(rza_l2)
			rza_x *= rza_inv
			rza_z *= rza_inv
		var axx := -rza_z
		var axz := rza_x
		if not _is_pose_clear_of_obstacles(pax, pay, paz, axx, axz, rza_x, rza_z, hax, haz, hay, 1.2):
			return false
		for ni in nbr_cnt:
			var j := _nbr_buf[ni]
			var other = cars[j]
			var o_is_loop := String(other.route_kind) == "loop"
			var ospan := _l_len if o_is_loop else _f_len
			var odir := float(other.direction)
			var s_b: float = float(other.flow_s) + odir * float(other.current_speed_mps) * t_off
			if o_is_loop:
				s_b = fposmod(s_b, ospan)
			else:
				s_b = clampf(s_b, 0.0, ospan)
			var ob_lat := 0.0
			var ob_y := 0.0
			if other.avoid_active and (other.avoid_t + t_off) < other.avoid_dur:
				var ooff: Vector2 = other.avoid_offsets_at(other.avoid_t + t_off)
				ob_lat = ooff.x
				ob_y = ooff.y
			_fill_sample(o_is_loop, s_b)
			var tb := _samp_tan
			var rxb_x := -tb.z
			var rxb_z := tb.x
			var rxb_l2 := rxb_x * rxb_x + rxb_z * rxb_z
			if rxb_l2 < 1e-6:
				rxb_x = 1.0
				rxb_z = 0.0
			else:
				var rxb_inv := 1.0 / sqrt(rxb_l2)
				rxb_x *= rxb_inv
				rxb_z *= rxb_inv
			var tot_lat_b := float(other.lateral_m) + float(other.lane_offset) + float(other.dodge_lat_m) + ob_lat
			var pbx := _samp_pt.x + rxb_x * tot_lat_b
			var pby := _samp_pt.y + float(other.y_offset) + float(other.dodge_y_m) + ob_y
			var pbz := _samp_pt.z + rxb_z * tot_lat_b
			if absf(pax - pbx) > 28.0 or absf(paz - pbz) > 28.0:
				continue
			if (pay - hay - 0.8 >= pby) or (pby - _car_hy[j] - 0.8 >= pay):
				continue
			var rzb_x := tb.x * odir
			var rzb_z := tb.z * odir
			var rzb_l2 := rzb_x * rzb_x + rzb_z * rzb_z
			if rzb_l2 < 1e-6:
				rzb_x = odir
				rzb_z = 0.0
			else:
				var rzb_inv := 1.0 / sqrt(rzb_l2)
				rzb_x *= rzb_inv
				rzb_z *= rzb_inv
			if _obb_overlaps_xz_fast(pax, paz, axx, axz, rza_x, rza_z, hax, haz,
					pbx, pbz, -rzb_z, rzb_x, rzb_x, rzb_z, _car_hx[j], _car_hz[j], 1.2):
				return false
	return true


func _maybe_trigger_avoidances() -> void:
	if _time < 1.5:
		return
	var feeder_len: float = _f_len if _f_count >= 2 else 2696.0
	var loop_len: float = _l_len if _l_count >= 2 else 4893.0
	var tick_mod := _step_tick & 7
	const AVOID_CANDS := [
		Vector2(0.0, 2.8), Vector2(0.0, -2.8),
		Vector2(2.6, 2.4), Vector2(-2.6, 2.4),
		Vector2(2.6, -2.4), Vector2(-2.6, -2.4),
		Vector2(3.0, 0.0), Vector2(-3.0, 0.0),
	]
	for lane_set in [[_feeder_lanes, false, feeder_len], [_loop_lanes, true, loop_len]]:
		var lanes_arr: Array = lane_set[0]
		var is_loop: bool = bool(lane_set[1])
		var span: float = float(lane_set[2])
		for lane_i in lanes_arr.size():
			var arr: Array = lanes_arr[lane_i]
			var n := arr.size()
			if n < 2:
				continue
			for i in n:
				if (i & 7) != tick_mod:
					continue
				var car = arr[i]
				if car == _player_car or not is_instance_valid(car) or not car.visible:
					continue
				if car.avoid_count >= FlowCar.MAX_AVOIDS_PER_CAR or car.avoid_active or car.avoid_cooldown > 0.0:
					continue
				if not is_loop and (car.flow_s < 40.0 or span - car.flow_s < 120.0):
					continue
				if is_loop and (car.flow_s < 90.0 or span - car.flow_s < 90.0):
					continue
				var ahead = arr[(i + 1) % n]
				if not is_loop and i == n - 1:
					continue
				if car.desired_speed_mps <= ahead.desired_speed_mps + 0.4:
					continue
				var ds: float = ahead.flow_s - car.flow_s
				if ds <= 0.0:
					ds += span
				var gap: float = ds - (car.deck_size_m.y * 0.5 + ahead.deck_size_m.y * 0.5)
				if gap > 28.0:
					continue
				var curv := _curv_at_fast(is_loop, car.flow_s)
				if absf(curv) > 0.008:
					continue
				var ci := int(car.flow_index)
				var nbr_cnt := _collect_flat_nbrs(ci, _car_px[ci], _car_pz[ci], 32.0, 2)
				for cand in AVOID_CANDS:
					var lat_a: float = (cand as Vector2).x
					var y_a: float = (cand as Vector2).y
					if car.lane == 0 and lat_a < 0.0:
						continue
					if car.lane == LANES.size() - 1 and lat_a > 0.0:
						continue
					if _verify_avoidance_obb_clear(car, is_loop, lat_a, y_a, 2.6, nbr_cnt):
						car.start_avoidance(lat_a, y_a, 2.6)
						break


func _separate_lane(arr: Array, path: RefCounted, span: float, closed_lane: bool, dt: float) -> void:
	var n2: int = arr.size()
	if n2 < 2 or path == null or not path.is_ready():
		return
	var is_loop := closed_lane
	var limit: int = n2 if closed_lane else n2 - 1
	for i in limit:
		var c1 = arr[i]
		var c2 = arr[(i + 1) % n2]
		if c1.avoid_active or c2.avoid_active or absf(c1.dodge_y_m - c2.dodge_y_m) > 0.6 or absf(c1.dodge_lat_m - c2.dodge_lat_m) > 1.2:
			var y1 := float(c1.curr_transform.origin.y / U)
			var y2 := float(c2.curr_transform.origin.y / U)
			if _cars_vertically_clear(c1, y1, c2, y2, 0.6):
				continue
		var gp: float = c2.flow_s - c1.flow_s
		if gp <= 0.0:
			gp += span
		var scale := minf(
			clampf(1.0 + float(c1.lateral_m) * _curv_at_fast(is_loop, float(c1.flow_s)) * float(c1.direction), 0.25, 1.55),
			clampf(1.0 + float(c2.lateral_m) * _curv_at_fast(is_loop, float(c2.flow_s)) * float(c2.direction), 0.25, 1.55))
		var half_sum := float(c1.deck_size_m.y) * 0.5 + float(c2.deck_size_m.y) * 0.5
		var edge: float = gp * scale - half_sum
		if edge < 2.4:
			var target_spd := maxf(1.0, c2.current_speed_mps * (0.68 if edge < 0.8 else 0.86))
			c1.current_speed_mps = move_toward(c1.current_speed_mps, target_spd, 34.0 * maxf(dt, 0.0001))


func _car_holds_priority(car_a, car_b) -> bool:
	if car_a == _player_car:
		return true
	if car_b == _player_car:
		return false
	var ra := 0 if String(car_a.route_kind) == "loop" else 1
	var rb := 0 if String(car_b.route_kind) == "loop" else 1
	if ra != rb:
		return ra < rb
	if car_a.lane == car_b.lane:
		var span: float = _l_len if ra == 0 else _f_len
		var ds: float = float(car_b.flow_s) - float(car_a.flow_s)
		if ra == 0:
			ds = fposmod(ds + span * 0.5, span) - span * 0.5
		if absf(ds) > 0.5:
			return ds < 0.0
	if car_a.lane != car_b.lane:
		return car_a.lane < car_b.lane
	return car_a.get_instance_id() < car_b.get_instance_id()


func _is_dodge_trajectory_clear_fast(car_a, dlat: float, dy: float, buf: PackedInt32Array, nbr_cnt: int,
		t_samples: Array, feeder_len: float, loop_len: float, margin_xz: float, margin_y: float) -> bool:
	var hax := float(car_a.deck_half_m.x)
	var haz := float(car_a.deck_half_m.y)
	var hay := float(car_a.deck_height_m)
	var a_is_feeder := String(car_a.route_kind) == "feeder"
	var a_s0 := float(car_a.flow_s)
	var a_dir := float(car_a.direction)
	var a_spd := float(car_a.current_speed_mps)
	var a_lat_base := float(car_a.lateral_m) + float(car_a.lane_offset) + dlat
	var a_y_base := float(car_a.y_offset) + dy
	for t_val in t_samples:
		var t_off := float(t_val)
		var sa := a_s0 + a_dir * a_spd * t_off
		var pa_loop := not a_is_feeder
		if a_is_feeder:
			if sa >= feeder_len:
				pa_loop = true
				sa = fposmod(_loop_handoff_s + (sa - feeder_len), loop_len)
			else:
				sa = clampf(sa, 0.0, feeder_len)
		else:
			sa = fposmod(sa, loop_len)
		_fill_sample(pa_loop, sa)
		var ta := _samp_tan
		var rxa_x := -ta.z
		var rxa_z := ta.x
		var rxa_l2 := rxa_x * rxa_x + rxa_z * rxa_z
		if rxa_l2 < 1e-6:
			rxa_x = 1.0
			rxa_z = 0.0
		else:
			var rxa_inv := 1.0 / sqrt(rxa_l2)
			rxa_x *= rxa_inv
			rxa_z *= rxa_inv
		var pax := _samp_pt.x + rxa_x * a_lat_base
		var pay := _samp_pt.y + a_y_base
		var paz := _samp_pt.z + rxa_z * a_lat_base
		var rza_x := ta.x * a_dir
		var rza_z := ta.z * a_dir
		var rza_l2 := rza_x * rza_x + rza_z * rza_z
		if rza_l2 < 1e-6:
			rza_x = a_dir
			rza_z = 0.0
		else:
			var rza_inv := 1.0 / sqrt(rza_l2)
			rza_x *= rza_inv
			rza_z *= rza_inv
		var axx := -rza_z
		var axz := rza_x
		if not _is_pose_clear_of_obstacles(pax, pay, paz, axx, axz, rza_x, rza_z, hax, haz, hay, 1.2):
			return false
		var a_plain := (dlat == 0.0 and dy == 0.0)
		for ni in nbr_cnt:
			var j := buf[ni]
			var other = cars[j]
			var b_is_feeder := String(other.route_kind) == "feeder"
			if a_plain and a_is_feeder == b_is_feeder and car_a.lane != other.lane:
				if absf(float(other.dodge_lat_m)) < 0.08 and absf(float(other.dodge_lat_target)) < 0.08 and not other.avoid_active:
					continue
			var b_dir := float(other.direction)
			var sb := float(other.flow_s) + b_dir * float(other.current_speed_mps) * t_off
			var pb_loop := not b_is_feeder
			if b_is_feeder:
				if sb >= feeder_len:
					pb_loop = true
					sb = fposmod(_loop_handoff_s + (sb - feeder_len), loop_len)
				else:
					sb = clampf(sb, 0.0, feeder_len)
			else:
				sb = fposmod(sb, loop_len)
			var d_lat_b := float(other.dodge_lat_target) if t_off > 0.25 else float(other.dodge_lat_m)
			var d_y_b := float(other.dodge_y_target) if t_off > 0.25 else float(other.dodge_y_m)
			_fill_sample(pb_loop, sb)
			var tb := _samp_tan
			var rxb_x := -tb.z
			var rxb_z := tb.x
			var rxb_l2 := rxb_x * rxb_x + rxb_z * rxb_z
			if rxb_l2 < 1e-6:
				rxb_x = 1.0
				rxb_z = 0.0
			else:
				var rxb_inv := 1.0 / sqrt(rxb_l2)
				rxb_x *= rxb_inv
				rxb_z *= rxb_inv
			var b_lat := float(other.lateral_m) + float(other.lane_offset) + d_lat_b
			var pbx := _samp_pt.x + rxb_x * b_lat
			var pby := _samp_pt.y + float(other.y_offset) + d_y_b
			var pbz := _samp_pt.z + rxb_z * b_lat
			if absf(pax - pbx) > 26.0 or absf(paz - pbz) > 26.0:
				continue
			if (pay - hay - margin_y >= pby) or (pby - _car_hy[j] - margin_y >= pay):
				continue
			var rzb_x := tb.x * b_dir
			var rzb_z := tb.z * b_dir
			var rzb_l2 := rzb_x * rzb_x + rzb_z * rzb_z
			if rzb_l2 < 1e-6:
				rzb_x = b_dir
				rzb_z = 0.0
			else:
				var rzb_inv := 1.0 / sqrt(rzb_l2)
				rzb_x *= rzb_inv
				rzb_z *= rzb_inv
			if _obb_overlaps_xz_fast(pax, paz, axx, axz, rza_x, rza_z, hax, haz,
					pbx, pbz, -rzb_z, rzb_x, rzb_x, rzb_z, _car_hx[j], _car_hz[j], margin_xz):
				return false
	return true


func _step_local_avoidance(feeder_len: float, loop_len: float, focus_pos_m: Vector3, has_focus: bool,
		cam_fwd_x: float, cam_fwd_z: float, has_cam_fwd: bool) -> void:
	_rebuild_flat_hash(32.0)
	const CHECK_TIMES := [0.0, 0.35, 0.75, 1.20]
	const CAND_TIMES := [0.0, 0.50, 1.00]
	var near_bucket := _step_tick & 3
	var merge_bucket := _step_tick & 1
	var bg_bucket := _step_tick & 63
	for i in cars.size():
		var car_a = cars[i]
		if car_a == _player_car or _car_py[i] < -1e8:
			continue
		var active_dodge := float(car_a.dodge_hold_t) > 0.0 or absf(float(car_a.dodge_lat_m)) > 0.05 or absf(float(car_a.dodge_y_m)) > 0.05
		var is_f := String(car_a.route_kind) == "feeder"
		if active_dodge:
			if (i & 3) != near_bucket:
				continue
		else:
			var near_or_view := false
			if has_focus:
				var fdx := _car_px[i] - focus_pos_m.x
				var fdz := _car_pz[i] - focus_pos_m.z
				var fd2 := fdx * fdx + fdz * fdz
				if fd2 < 25600.0: # 160m near player/camera -> 15 Hz
					near_or_view = true
				elif has_cam_fwd and fd2 < 90000.0: # 300m in view cone -> 15 Hz
					var dot := fdx * cam_fwd_x + fdz * cam_fwd_z
					if dot > 0.0 and dot * dot > 0.08 * fd2:
						near_or_view = true
			if near_or_view:
				if (i & 3) != near_bucket:
					continue
			else:
				var fs := float(car_a.flow_s)
				var in_merge := (is_f and fs > feeder_len - 180.0) or ((not is_f) and (absf(fs - _loop_handoff_s) < 160.0 or absf(fs - _loop_handoff_s) > loop_len - 160.0))
				if in_merge:
					if (i & 3) != near_bucket:
						continue
				elif (i & 63) != bg_bucket:
					continue
		var nbr_cnt := _collect_flat_nbrs(i, _car_px[i], _car_pz[i], 32.0, 1)
		if nbr_cnt == 0:
			continue
		var yield_cnt := 0
		var a_lane := int(car_a.lane)
		for ni in nbr_cnt:
			var j := _nbr_buf[ni]
			var other = cars[j]
			if not active_dodge and (String(other.route_kind) == "feeder") == is_f and int(other.lane) != a_lane:
				if absf(float(other.dodge_lat_m)) < 0.08 and absf(float(other.dodge_lat_target)) < 0.08 and not other.avoid_active:
					continue
			if not _car_holds_priority(car_a, other):
				_yield_buf[yield_cnt] = j
				yield_cnt += 1
		if yield_cnt == 0:
			continue
		var base_clear := _is_dodge_trajectory_clear_fast(car_a, 0.0, 0.0, _yield_buf, yield_cnt, CHECK_TIMES, feeder_len, loop_len, 1.5, 0.9)
		if base_clear:
			continue
		if car_a.dodge_hold_t > 0.0 and (absf(car_a.dodge_lat_target) > 0.1 or absf(car_a.dodge_y_target) > 0.1):
			if _is_dodge_trajectory_clear_fast(car_a, car_a.dodge_lat_target, car_a.dodge_y_target, _nbr_buf, nbr_cnt, CAND_TIMES, feeder_len, loop_len, 0.9, 0.5):
				car_a.dodge_hold_t = maxf(car_a.dodge_hold_t, 0.65)
				continue
		for cand in _DODGE_CANDS:
			var dlat: float = (cand as Vector2).x
			var dy: float = (cand as Vector2).y
			if absf(float(car_a.lateral_m) + dlat) > 24.0:
				continue
			if _is_dodge_trajectory_clear_fast(car_a, dlat, dy, _nbr_buf, nbr_cnt, CAND_TIMES, feeder_len, loop_len, 0.9, 0.5):
				car_a.dodge_lat_target = dlat
				car_a.dodge_y_target = dy
				car_a.dodge_hold_t = 0.95
				car_a.dodge_used = true
				break


func _is_current_pose_clear_flat(car_idx: int, px: float, py: float, pz: float,
		rxx: float, rxz: float, rzx: float, rzz: float, hax: float, haz: float, hay: float,
		nbr_cnt: int, margin_xz := 0.25) -> bool:
	if not _is_pose_clear_of_obstacles(px, py, pz, rxx, rxz, rzx, rzz, hax, haz, hay, 1.2):
		return false
	for ni in nbr_cnt:
		var j := _nbr_buf[ni]
		if j == car_idx or _car_py[j] < -1e8:
			continue
		var pbx := _car_px[j]
		var pbz := _car_pz[j]
		if absf(pbx - px) > 26.0 or absf(pbz - pz) > 26.0:
			continue
		var pby := _car_py[j]
		if (py - hay - 0.2 >= pby) or (pby - _car_hy[j] - 0.2 >= py):
			continue
		if _obb_overlaps_xz_fast(px, pz, rxx, rxz, rzx, rzz, hax, haz,
				pbx, pbz, _car_rxx[j], _car_rxz[j], _car_rzx[j], _car_rzz[j],
				_car_hx[j], _car_hz[j], margin_xz):
			return false
	return true


func _resolve_residual_overlaps(_dt: float, is_init := false) -> bool:
	if not is_init and (_step_tick & 1) != 0:
		return false
	_rebuild_flat_hash(24.0)
	var moved_any := false
	var resolved_cnt := 0
	for i in cars.size():
		if not is_init and resolved_cnt >= 8:
			break
		var pay := _car_py[i]
		if pay < -1e8:
			continue
		var ca = cars[i]
		var pax := _car_px[i]
		var paz := _car_pz[i]
		var rxx := _car_rxx[i]
		var rxz := _car_rxz[i]
		var rzx := _car_rzx[i]
		var rzz := _car_rzz[i]
		var hax := _car_hx[i]
		var haz := _car_hz[i]
		var hay := _car_hy[i]
		var cx := _car_cx[i]
		var cz := _car_cz[i]
		var conflict = null
		for dz in range(-1, 2):
			var ncz := cz + dz
			for dx in range(-1, 2):
				var ncx := cx + dx
				var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				var j := _hash_head[h]
				while j != -1:
					if j > i and _car_cx[j] == ncx and _car_cz[j] == ncz:
						var pby := _car_py[j]
						if pby > -1e8 and not ((pay - hay >= pby) or (pby - _car_hy[j] >= pay)):
							if _obb_overlaps_xz_fast(pax, paz, rxx, rxz, rzx, rzz, hax, haz,
									_car_px[j], _car_pz[j], _car_rxx[j], _car_rxz[j], _car_rzx[j], _car_rzz[j],
									_car_hx[j], _car_hz[j], 0.05):
								conflict = cars[j]
								break
					j = _hash_next[j]
			if conflict != null:
				break
		if conflict == null:
			continue
		var mover = conflict if _car_holds_priority(ca, conflict) else ca
		if mover == _player_car:
			mover = ca if conflict == _player_car else conflict
		if mover == _player_car:
			continue
		var m_idx := int(mover.flow_index)
		var mp_x := _car_px[m_idx]
		var mp_y := _car_py[m_idx]
		var mp_z := _car_pz[m_idx]
		var m_nbr_cnt := _collect_flat_nbrs(m_idx, mp_x, mp_z, 24.0, 1)
		var m_rxx := _car_rxx[m_idx]
		var m_rxz := _car_rxz[m_idx]
		var m_rzx := _car_rzx[m_idx]
		var m_rzz := _car_rzz[m_idx]
		var m_hx := _car_hx[m_idx]
		var m_hz := _car_hz[m_idx]
		var m_hy := _car_hy[m_idx]
		var resolved := false
		for cand in _DODGE_CANDS:
			var dlat: float = clampf((cand as Vector2).x, -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M)
			var dy: float = clampf((cand as Vector2).y, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
			if absf(float(mover.lateral_m) + dlat) > 24.0:
				continue
			var d_lat_delta := dlat - float(mover.dodge_lat_m)
			var cpx := mp_x + m_rxx * d_lat_delta
			var cpy := mp_y + (dy - float(mover.dodge_y_m))
			var cpz := mp_z + m_rxz * d_lat_delta
			if _is_current_pose_clear_flat(m_idx, cpx, cpy, cpz, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, m_nbr_cnt, 0.25):
				mover.dodge_lat_m = dlat
				mover.dodge_y_m = dy
				mover.dodge_lat_target = dlat
				mover.dodge_y_target = dy
				mover.dodge_lat_vel = 0.0
				mover.dodge_y_vel = 0.0
				mover.dodge_hold_t = 0.75
				mover.dodge_used = true
				mover.refresh_position(_time, not is_init)
				if is_init:
					mover.prev_transform = mover.curr_transform
				_sync_one_car_soa(m_idx, mover)
				moved_any = true
				resolved = true
				resolved_cnt += 1
				break
		if not resolved and not is_init:
			mover.dodge_y_m = FlowCar.MAX_DODGE_Y_M
			mover.dodge_y_target = FlowCar.MAX_DODGE_Y_M
			mover.dodge_hold_t = 0.75
			mover.dodge_used = true
			mover.refresh_position(_time, true)
			_sync_one_car_soa(m_idx, mover)
			moved_any = true
	if moved_any and not is_init:
		_rebuild_flat_hash(24.0)
	return moved_any


func _audit_step_collisions_and_accel() -> void:
	# Reuses _car_px.._car_hy and _hash_head/_hash_next (24m cells) built right before this.
	var n := cars.size()
	for i in n:
		var pay := _car_py[i]
		if pay < -1e8:
			continue
		var car_a = cars[i]
		if car_a.inst_accel_mps2 > _main_max_accel_mps2:
			_main_max_accel_mps2 = car_a.inst_accel_mps2
		var pax := _car_px[i]
		var paz := _car_pz[i]
		var hax := _car_hx[i]
		var haz := _car_hz[i]
		var ha_y := _car_hy[i]
		var rxxa := _car_rxx[i]
		var rxza := _car_rxz[i]
		var rzxa := _car_rzx[i]
		var rzza := _car_rzz[i]
		var cx := _car_cx[i]
		var cz := _car_cz[i]
		for dz in range(-1, 2):
			var ncz := cz + dz
			for dx in range(-1, 2):
				var ncx := cx + dx
				var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				var j := _hash_head[h]
				while j != -1:
					if j > i and _car_cx[j] == ncx and _car_cz[j] == ncz:
						var pby := _car_py[j]
						if pby > -1e8:
							var hb_y := _car_hy[j]
							if not ((pay - ha_y >= pby) or (pby - hb_y >= pay)):
								if _obb_overlaps_xz_fast(pax, paz, rxxa, rxza, rzxa, rzza, hax, haz,
										_car_px[j], _car_pz[j], _car_rxx[j], _car_rxz[j], _car_rzx[j], _car_rzz[j],
										_car_hx[j], _car_hz[j], 0.0):
									_collision_count += 1
					j = _hash_next[j]


func _step(dt: float) -> void:
	_step_tick += 1
	var feeder_len: float = _f_len if _f_count >= 2 else 2696.0
	var loop_len: float = _l_len if _l_count >= 2 else 4893.0
	var focus_pos_m := Vector3.ZERO
	var has_focus := false
	var cam_fwd_x := 0.0
	var cam_fwd_z := 1.0
	var has_cam_fwd := false
	var ppos := Vector3(1e12, 0, 0)
	var has_player := false
	if _player_car != null and is_instance_valid(_player_car):
		ppos = _player_car.curr_transform.origin
		has_player = true
		focus_pos_m = ppos / U
		has_focus = true
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	var has_cam := false
	var cam_pos_m := focus_pos_m
	if cam != null and is_instance_valid(cam):
		has_cam = true
		cam_pos_m = cam.global_position / U
		var cfwd := -cam.global_transform.basis.z
		var fl2 := cfwd.x * cfwd.x + cfwd.z * cfwd.z
		if fl2 > 1e-6:
			var finv := 1.0 / sqrt(fl2)
			cam_fwd_x = cfwd.x * finv
			cam_fwd_z = cfwd.z * finv
			has_cam_fwd = true
		if not has_focus:
			focus_pos_m = cam_pos_m
			has_focus = true

	for lane_i in _feeder_lanes.size():
		_step_lane_follow(_feeder_lanes[lane_i], _feeder_path, feeder_len, dt, true, lane_i)
	for lane_j in _loop_lanes.size():
		_step_lane_follow(_loop_lanes[lane_j], _loop_path, loop_len, dt, false, lane_j)
	_step_local_avoidance(feeder_len, loop_len, focus_pos_m, has_focus, cam_fwd_x, cam_fwd_z, has_cam_fwd)
	_maybe_trigger_avoidances()
	for ci in cars.size():
		cars[ci].advance_s_only(dt)
	# Seamless route handoff: feeder end -> uptown loop start; unoccupied loop wrap -> replenish feeder.
	for lane_i in LANES.size():
		var f_arr: Array = _feeder_lanes[lane_i]
		var l_arr: Array = _loop_lanes[lane_i]
		for fi in range(f_arr.size() - 1, -1, -1):
			var car = f_arr[fi]
			if car.flow_s >= feeder_len:
				var dst_s := fposmod(_loop_handoff_s + (car.flow_s - feeder_len), loop_len)
				car.switch_path(_loop_path, dst_s, "loop")
				f_arr.remove_at(fi)
				l_arr.append(car)
		var target_fc: int = int(_target_feeder_counts[lane_i])
		for li in range(l_arr.size() - 1, -1, -1):
			var car = l_arr[li]
			if car.flow_s >= loop_len:
				var wrapped_s: float = fposmod(float(car.flow_s), loop_len)
				var near_player: bool = (_player_car == car) or (has_player and car.curr_transform.origin.distance_squared_to(ppos) < (240.0 * U) * (240.0 * U))
				if f_arr.size() < target_fc and not near_player:
					var tail_s: float = feeder_len
					for fc in f_arr:
						tail_s = minf(tail_s, fc.flow_s)
					if tail_s > 20.0:
						car.switch_path(_feeder_path, wrapped_s, "feeder")
						l_arr.remove_at(li)
						f_arr.append(car)
						car.just_teleported = true
						continue
				car.flow_s = wrapped_s
	var f_count_m2 := _f_count - 2
	var l_count_m2 := _l_count - 2
	for ci2 in cars.size():
		var car2 = cars[ci2]
		car2.prev_transform = car2.curr_transform
		var is_loop2 := String(car2.route_kind) == "loop"
		var pt2: Vector3
		var tan2: Vector3
		if is_loop2:
			var d := fposmod(float(car2.flow_s), _l_len)
			var i0 := mini(int(d), l_count_m2)
			var t := d - float(i0)
			pt2 = _l_pos[i0].lerp(_l_pos[i0 + 1], t)
			tan2 = _l_tan[i0].lerp(_l_tan[i0 + 1], t)
		else:
			var d2 := clampf(float(car2.flow_s), 0.0, _f_len)
			var i2 := mini(int(d2), f_count_m2)
			var t2 := d2 - float(i2)
			pt2 = _f_pos[i2].lerp(_f_pos[i2 + 1], t2)
			tan2 = _f_tan[i2].lerp(_f_tan[i2 + 1], t2)
		var sync_xf: bool = not has_focus or car2 == _player_car
		if not sync_xf:
			var fx_d := pt2.x - focus_pos_m.x
			var fz_d := pt2.z - focus_pos_m.z
			sync_xf = (fx_d * fx_d + fz_d * fz_d) < 122500.0 # 350m radius
		car2.refresh_with_sample(pt2, tan2, _time, sync_xf)
		if car2.just_teleported:
			car2.prev_transform = car2.curr_transform
		if not car2.visible:
			_car_py[ci2] = -1e9
		else:
			var xfc: Transform3D = car2.curr_transform
			_car_px[ci2] = xfc.origin.x / U
			_car_py[ci2] = xfc.origin.y / U
			_car_pz[ci2] = xfc.origin.z / U
			_car_rxx[ci2] = xfc.basis.x.x
			_car_rxz[ci2] = xfc.basis.x.z
			_car_rzx[ci2] = -xfc.basis.z.x
			_car_rzz[ci2] = -xfc.basis.z.z
	var moved_any := _resolve_residual_overlaps(dt, false)
	if moved_any:
		for ci3 in cars.size():
			cars[ci3].recompute_motion(dt)
		_audit_step_collisions_and_accel()
	else:
		for ci3 in cars.size():
			var c3 = cars[ci3]
			c3.recompute_motion(dt)
			if c3.visible and float(c3.inst_accel_mps2) > _main_max_accel_mps2:
				_main_max_accel_mps2 = float(c3.inst_accel_mps2)
	_pack_multimeshes(has_cam, cam_pos_m, cam_fwd_x, cam_fwd_z, true)


func reset_flow_telemetry() -> void:
	_collision_count = 0
	_main_max_accel_mps2 = 0.0
	for car in cars:
		if is_instance_valid(car) and "inst_accel_mps2" in car:
			car.inst_accel_mps2 = 0.0


func get_flow_stats() -> Dictionary:
	var max_avoid := 0
	var dodge_cars := 0
	for car in cars:
		if is_instance_valid(car):
			if "avoid_count" in car:
				max_avoid = maxi(max_avoid, int(car.avoid_count))
			if "dodge_used" in car and bool(car.dodge_used):
				dodge_cars += 1
	return {
		"collisions": _collision_count,
		"max_avoid_count": max_avoid,
		"dodge_cars": dodge_cars,
		"main_max_accel_mps2": _main_max_accel_mps2,
		"car_count": cars.size(),
	}


func get_cars() -> Array:
	return cars


func set_active(on: bool) -> void:
	visible = on
