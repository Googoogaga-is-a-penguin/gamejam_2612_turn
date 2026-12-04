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
	Vector3(350, 64, 3250), Vector3(400, 64, 3380), Vector3(450, 64, 3500),
	Vector3(440, 64, 3750), Vector3(420, 64, 4000), Vector3(300, 64, 4180),
	Vector3(150, 64, 4300), Vector3(-50, 64, 4325), Vector3(-250, 64, 4330),
	Vector3(-400, 64, 4230), Vector3(-480, 64, 4100), Vector3(-470, 64, 3850),
	Vector3(-450, 64, 3600), Vector3(-420, 64, 3420), Vector3(-380, 64, 3280),
	Vector3(-500, 64, 3240), Vector3(-600, 64, 3210), Vector3(-660, 64, 3175),
	Vector3(-680, 64, 3130), Vector3(-650, 64, 3105), Vector3(-300, 64, 3105),
	Vector3(0, 64, 3105), Vector3(300, 64, 3105), Vector3(650, 64, 3105),
	Vector3(680, 64, 3125),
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

var cars: Array = []
var _feeder_lanes: Array = []
var _loop_lanes: Array = []
var _target_feeder_counts: Array = []
var _feeder_path: RefCounted = null
var _loop_path: RefCounted = null
var _loop_handoff_s := 0.0
var _avoid_buckets := {}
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
var _cursor := {}
var _meshes_near := {}
var _meshes_far := {}
var _light_mm: MultiMesh
var _light_mmi: MultiMeshInstance3D
var _light_mat: ShaderMaterial
var _light_local_xfs: Array = [] # 4 precomputed local Transform3Ds per car
var _car_mm_refs: Array = []     # cached MultiMesh ref per car index
var _car_mm_idxs: PackedInt32Array = PackedInt32Array()
var _step_tick := 0
var _collision_count := 0
var _main_max_accel_mps2 := 0.0
var _audit_buckets := {}
var _audit_px := PackedFloat32Array()
var _audit_py := PackedFloat32Array()
var _audit_pz := PackedFloat32Array()
var _audit_rxx := PackedFloat32Array()
var _audit_rxz := PackedFloat32Array()
var _audit_rzx := PackedFloat32Array()
var _audit_rzz := PackedFloat32Array()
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


func _finalize_flow_build() -> void:
	for _init_pass in 3:
		_resolve_residual_overlaps(0.0, true)
	for c in cars:
		c.refresh_position(0.0, true)
		c.prev_transform = c.curr_transform
		c.just_teleported = true
		c.inst_accel_mps2 = 0.0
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
	if VEHICLE_SCENES.has(kind):
		var scene_path := String(VEHICLE_SCENES[kind])
		var mesh := _bake_scene_mesh(scene_path)
		if mesh == null or mesh.get_surface_count() == 0:
			push_error("[traffic_flow] failed to bake vehicle scene: %s" % scene_path)
		_prepare_flow_material(mesh)
		_meshes_near[kind] = mesh
		_meshes_far[kind] = mesh
	elif kind in FACTORY_KINDS:
		var info: Dictionary = VehicleFactory.get_deck_info(kind)
		var deck_y_m: float = float(info.get("deck_y_m", 2.0))
		var to_meter := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE / U), Vector3(0.0, -deck_y_m, 0.0))
		var inst_near: Node3D = VehicleFactory.create_vehicle(kind, 1, false)
		var mesh_near := _bake_node_mesh(inst_near, to_meter)
		inst_near.free()
		var inst_far: Node3D = VehicleFactory.create_vehicle(kind, 2, false)
		var mesh_far := _bake_node_mesh(inst_far, to_meter)
		inst_far.free()
		_meshes_near[kind] = mesh_near
		_meshes_far[kind] = mesh_far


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
	for kind in KINDS:
		for near in [true, false]:
			var key: String = kind + ("_near" if near else "_far")
			var n := 0
			for car in cars:
				var is_near := bool(LANES[car.lane].get("near", false))
				if car.vehicle_kind == kind and is_near == near:
					n += 1
			if n <= 0:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.instance_count = n
			mm.mesh = _meshes_near[kind] if near else _meshes_far[kind]
			mm.custom_aabb = AABB(
				Vector3(-900.0, 40.0, 1950.0) * U,
				Vector3(1800.0, 64.0, 2500.0) * U)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Flow_" + key
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			add_child(mmi)
			_mm[key] = mm
			_mmi[key] = mmi
			_cursor[key] = 0
	for car in cars:
		var near: bool = bool(LANES[car.lane].get("near", false))
		var key: String = car.vehicle_kind + ("_near" if near else "_far")
		var mm: MultiMesh = _mm[key]
		var idx: int = int(_cursor.get(key, 0))
		_cursor[key] = idx + 1
		car.set_meta(&"mm_key", key)
		car.set_meta(&"mm_index", idx)
		mm.set_instance_color(idx, Color(1, 1, 1, 1))
		mm.set_instance_custom_data(idx, Color(car.paint_color.r, car.paint_color.g, car.paint_color.b, 1.0))
		mm.set_instance_transform(idx, car.curr_transform * Transform3D(
			Basis.IDENTITY.scaled(Vector3.ONE * U), Vector3.ZERO))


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
	_car_mm_refs.clear()
	_car_mm_refs.resize(cars.size())
	_car_mm_idxs.resize(cars.size())
	var i := 0
	for car in cars:
		var mm_key := String(car.get_meta(&"mm_key", ""))
		_car_mm_refs[i] = _mm.get(mm_key) if not mm_key.is_empty() else null
		_car_mm_idxs[i] = int(car.get_meta(&"mm_index", -1))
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
		_light_mm.set_instance_custom_data(i * 4 + 0, Color(front.r, front.g, front.b, 1.0))
		_light_mm.set_instance_custom_data(i * 4 + 1, Color(rear.r, rear.g, rear.b, 1.0))
		_light_mm.set_instance_custom_data(i * 4 + 2, Color(side.r, side.g, side.b, 1.0))
		_light_mm.set_instance_custom_data(i * 4 + 3, Color(side.r, side.g, side.b, 1.0))
		_update_light(i, car)
		i += 1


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


func _lane_scale_at(path: RefCounted, s_m: float, lat_m: float, dir: float) -> float:
	if path == null or not path.is_ready():
		return 1.0
	var curv: float = float(path.curvature_at(s_m)) * dir
	return clampf(1.0 + lat_m * curv, 0.25, 1.55)


func _lookahead_min_scale(path: RefCounted, s_m: float, lat_m: float, dir: float) -> float:
	var best := _lane_scale_at(path, s_m, lat_m, dir)
	for step_m in [14.0, 28.0, 42.0, 56.0, 70.0]:
		best = minf(best, _lane_scale_at(path, s_m + dir * step_m, lat_m, dir))
	return best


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


func _predict_car_pose(car, path: RefCounted, s_m: float, lat_off_m: float, y_off_m: float, use_car_dodge := true) -> Dictionary:
	var sm: Dictionary = path.sample_at(s_m)
	var pt: Vector3 = sm["pos"]
	var tan: Vector3 = sm["tangent"]
	var fwd: Vector3 = (tan * float(car.direction)).normalized()
	var right := Vector3(-tan.z, 0.0, tan.x)
	if right.length_squared() < 1e-6:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var d_lat: float = float(car.dodge_lat_m) if use_car_dodge else 0.0
	var d_y: float = float(car.dodge_y_m) if use_car_dodge else 0.0
	var pos_m: Vector3 = pt + right * (float(car.lateral_m) + float(car.lane_offset) + d_lat + lat_off_m) + Vector3(0.0, float(car.y_offset) + d_y + y_off_m, 0.0)
	var rx := Vector3(-fwd.z, 0.0, fwd.x)
	if rx.length_squared() < 1e-6:
		rx = Vector3.RIGHT
	else:
		rx = rx.normalized()
	return {"pos": pos_m, "rx": rx, "rz": fwd}


func _is_pose_obb_clear(car, path: RefCounted, s_m: float, margin_m := 2.0) -> bool:
	if path == null or not path.is_ready():
		return true
	var p_info := _predict_car_pose(car, path, s_m, 0.0, 0.0)
	var pos_a: Vector3 = p_info["pos"]
	var rx_a: Vector3 = p_info["rx"]
	var rz_a: Vector3 = p_info["rz"]
	var hax := float(car.deck_half_m.x)
	var haz := float(car.deck_half_m.y)
	for other in cars:
		if other == car or not is_instance_valid(other) or not other.visible:
			continue
		var xf_b: Transform3D = other.curr_transform
		var pos_b: Vector3 = xf_b.origin / U
		if absf(pos_b.x - pos_a.x) > 36.0 or absf(pos_b.z - pos_a.z) > 36.0:
			continue
		if _cars_vertically_clear(car, pos_a.y, other, pos_b.y, 0.4):
			continue
		var rx_b := Vector3(xf_b.basis.x.x, 0.0, xf_b.basis.x.z).normalized()
		var rz_b := Vector3(-xf_b.basis.z.x, 0.0, -xf_b.basis.z.z).normalized()
		if _obb_overlaps_xz_fast(pos_a.x, pos_a.z, rx_a.x, rx_a.z, rz_a.x, rz_a.z, hax, haz,
				pos_b.x, pos_b.z, rx_b.x, rx_b.z, rz_b.x, rz_b.z,
				float(other.deck_half_m.x), float(other.deck_half_m.y), margin_m):
			return false
	return true


func _step_lane_follow(arr: Array, path: RefCounted, span: float, dt: float, is_feeder: bool, lane_i: int) -> void:
	var n: int = arr.size()
	if n == 0 or path == null or not path.is_ready():
		return
	if n >= 2:
		_sort_lane(arr, span)
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4700.0
	var scales := PackedFloat32Array()
	scales.resize(n)
	for i in n:
		var ci = arr[i]
		scales[i] = _lane_scale_at(path, ci.flow_s, ci.lateral_m, ci.direction)
	for i in n:
		var car = arr[i]
		var scale_here := scales[i]
		var min_scale := _lookahead_min_scale(path, car.flow_s, car.lateral_m, car.direction)
		var target_world: float = car.desired_speed_mps

		if n >= 2 and (not is_feeder or i < n - 1):
			var ahead = arr[(i + 1) % n]
			var p: float = car.flow_s
			var pa: float = ahead.flow_s
			var ds := pa - p
			if ds <= 0.0:
				ds += span
			var a_scale := scales[(i + 1) % n]
			var a_min := _lookahead_min_scale(path, ahead.flow_s, ahead.lateral_m, ahead.direction)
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
			if rem < 220.0 and lane_i < _loop_lanes.size():
				var l_arr: Array = _loop_lanes[lane_i]
				for lc in l_arr:
					var ls: float = lc.flow_s
					var ds_off: float = fposmod(ls - _loop_handoff_s + loop_len * 0.5, loop_len) - loop_len * 0.5
					if ds_off >= 0.0 and ds_off < 140.0:
						var ds_merge: float = rem + ds_off
						var m_gap: float = ds_merge * min_scale - (float(car.deck_size_m.y) * 0.5 + float(lc.deck_size_m.y) * 0.5)
						if m_gap < 20.0:
							var lc_spd := float(lc.current_speed_mps) * _lane_scale_at(_loop_path, ls, lc.lateral_m, lc.direction)
							if m_gap < MIN_GAP_M + 1.0:
								target_world = minf(target_world, maxf(2.0, lc_spd - (MIN_GAP_M + 1.0 - m_gap) * 3.5))
							else:
								target_world = minf(target_world, lc_spd + maxf(0.0, (m_gap - (MIN_GAP_M + 1.0)) * 1.4))
		else:
			var rem_l: float = fposmod(_loop_handoff_s - float(car.flow_s), loop_len)
			if rem_l < 180.0 and lane_i < _feeder_lanes.size():
				var f_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2696.0
				var f_arr2: Array = _feeder_lanes[lane_i]
				for fc in f_arr2:
					var rem_f: float = f_len - float(fc.flow_s)
					if rem_f >= 180.0:
						continue
					var sep2 := rem_l - rem_f
					var req2: float = float(car.deck_size_m.y) * 0.5 + float(fc.deck_size_m.y) * 0.5 + MIN_GAP_M + 2.0
					if sep2 > 0.0 and sep2 < req2 + 12.0:
						var fc_spd := float(fc.current_speed_mps) * _lane_scale_at(_feeder_path, fc.flow_s, fc.lateral_m, fc.direction)
						if sep2 < req2:
							target_world = minf(target_world, maxf(2.0, fc_spd - (req2 - sep2) * 2.4))
						else:
							target_world = minf(target_world, fc_spd + (sep2 - req2) * 1.2)
		var target_s := minf(target_world / maxf(scale_here, 0.55), float(car.desired_speed_mps) * 1.08)
		var rate := 22.0 if target_s < car.current_speed_mps else 14.0
		car.current_speed_mps = move_toward(car.current_speed_mps, target_s, rate * dt)


func _verify_avoidance_obb_clear(car, path: RefCounted, lat_amp: float, y_amp: float, dur: float, neighbors: Array) -> bool:
	if path == null or not path.is_ready():
		return false
	var span := float(path.total_length)
	var closed := bool(path.closed)
	var hax := float(car.deck_half_m.x)
	var haz := float(car.deck_half_m.y)
	for k in 7:
		var u := float(k) / 6.0
		var t_off := dur * u
		var bump := sin(PI * u) * sin(PI * u)
		var s_a: float = car.flow_s + car.direction * car.current_speed_mps * t_off
		if closed:
			s_a = fposmod(s_a, span)
		elif s_a >= span:
			return false
		var pose_a := _predict_car_pose(car, path, s_a, lat_amp * bump, y_amp * bump)
		var pos_a: Vector3 = pose_a["pos"]
		# Keep Building C clearance on river span.
		if pos_a.z < 1992.0 and pos_a.x > -60.0 and pos_a.x < 60.0:
			return false
		var rx_a: Vector3 = pose_a["rx"]
		var rz_a: Vector3 = pose_a["rz"]
		for other in neighbors:
			var opath: RefCounted = other._path
			if opath == null or not opath.is_ready():
				continue
			var ospan := float(opath.total_length)
			var s_b: float = other.flow_s + other.direction * other.current_speed_mps * t_off
			if opath.closed:
				s_b = fposmod(s_b, ospan)
			else:
				s_b = clampf(s_b, 0.0, ospan)
			var ob_lat := 0.0
			var ob_y := 0.0
			if other.avoid_active and (other.avoid_t + t_off) < other.avoid_dur:
				var ooff: Vector2 = other.avoid_offsets_at(other.avoid_t + t_off)
				ob_lat = ooff.x
				ob_y = ooff.y
			var pose_b := _predict_car_pose(other, opath, s_b, ob_lat, ob_y)
			var pos_b: Vector3 = pose_b["pos"]
			if _cars_vertically_clear(car, pos_a.y, other, pos_b.y, 0.8):
				continue
			var rx_b: Vector3 = pose_b["rx"]
			var rz_b: Vector3 = pose_b["rz"]
			if _obb_overlaps_xz_fast(pos_a.x, pos_a.z, rx_a.x, rx_a.z, rz_a.x, rz_a.z, hax, haz,
					pos_b.x, pos_b.z, rx_b.x, rx_b.z, rz_b.x, rz_b.z,
					float(other.deck_half_m.x), float(other.deck_half_m.y), 1.2):
				return false
	return true


func _maybe_trigger_avoidances() -> void:
	if _time < 1.5:
		return
	var feeder_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2696.0
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4893.0
	var tick_mod := _step_tick & 7
	for lane_set in [[_feeder_lanes, _feeder_path, feeder_len, false], [_loop_lanes, _loop_path, loop_len, true]]:
		var lanes_arr: Array = lane_set[0]
		var path: RefCounted = lane_set[1]
		var span: float = float(lane_set[2])
		var closed: bool = bool(lane_set[3])
		if path == null or not path.is_ready():
			continue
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
				if not closed and (car.flow_s < 40.0 or span - car.flow_s < 120.0):
					continue
				if closed and (car.flow_s < 90.0 or span - car.flow_s < 90.0):
					continue
				var ahead = arr[(i + 1) % n]
				if not closed and i == n - 1:
					continue
				if car.desired_speed_mps <= ahead.desired_speed_mps + 0.4:
					continue
				var ds: float = ahead.flow_s - car.flow_s
				if ds <= 0.0:
					ds += span
				var gap: float = ds - (car.deck_size_m.y * 0.5 + ahead.deck_size_m.y * 0.5)
				if gap > 28.0:
					continue
				var curv := float(path.curvature_at(car.flow_s))
				if absf(curv) > 0.008:
					continue
				var pos_now: Vector3 = car.curr_transform.origin / U
				var neighbors: Array = []
				for other in cars:
					if other == car or not is_instance_valid(other) or not other.visible:
						continue
					var op: Vector3 = other.curr_transform.origin / U
					if absf(op.x - pos_now.x) <= 95.0 and absf(op.z - pos_now.z) <= 95.0:
						neighbors.append(other)
				var cands: Array = [
					Vector2(0.0, 2.8), Vector2(0.0, -2.8),
					Vector2(2.6, 2.4), Vector2(-2.6, 2.4),
					Vector2(2.6, -2.4), Vector2(-2.6, -2.4),
					Vector2(3.0, 0.0), Vector2(-3.0, 0.0),
				]
				for cand in cands:
					var lat_a: float = (cand as Vector2).x
					var y_a: float = (cand as Vector2).y
					if car.lane == 0 and lat_a < 0.0:
						continue
					if _verify_avoidance_obb_clear(car, path, lat_a, y_a, 2.6, neighbors):
						car.start_avoidance(lat_a, y_a, 2.6)
						break


func _separate_lane(arr: Array, path: RefCounted, span: float, closed_lane: bool, dt: float) -> void:
	var n2: int = arr.size()
	if n2 < 2 or path == null or not path.is_ready():
		return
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
		var scale := minf(_lane_scale_at(path, c1.flow_s, c1.lateral_m, c1.direction),
			_lane_scale_at(path, c2.flow_s, c2.lateral_m, c2.direction))
		var half_sum := float(c1.deck_size_m.y) * 0.5 + float(c2.deck_size_m.y) * 0.5
		var edge: float = gp * scale - half_sum
		if edge < 2.4:
			var target_spd := maxf(1.0, c2.current_speed_mps * (0.68 if edge < 0.8 else 0.86))
			c1.current_speed_mps = move_toward(c1.current_speed_mps, target_spd, 34.0 * maxf(dt, 0.0001))


func _build_avoid_spatial_hash(cell_m := 30.0) -> void:
	_avoid_buckets.clear()
	for i in cars.size():
		var car = cars[i]
		if not is_instance_valid(car) or not car.visible:
			continue
		var pos: Vector3 = car.curr_transform.origin / U
		var cx := int(floor(pos.x / cell_m)) + 4096
		var cz := int(floor(pos.z / cell_m)) + 4096
		var key := (cx << 14) | cz
		if not _avoid_buckets.has(key):
			_avoid_buckets[key] = [i]
		else:
			(_avoid_buckets[key] as Array).append(i)


func _collect_hash_neighbors(car_idx: int, px: float, pz: float, cell_m := 30.0) -> Array:
	var out: Array = []
	var cx := int(floor(px / cell_m)) + 4096
	var cz := int(floor(pz / cell_m)) + 4096
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := ((cx + dx) << 14) | (cz + dz)
			if not _avoid_buckets.has(key):
				continue
			for j in (_avoid_buckets[key] as Array):
				if j != car_idx:
					out.append(cars[j])
	return out


func _advance_pred_path_s(car, t_off: float, feeder_len: float, loop_len: float) -> Dictionary:
	var s_p: float = float(car.flow_s) + float(car.direction) * float(car.current_speed_mps) * t_off
	if String(car.route_kind) == "feeder":
		if s_p >= feeder_len:
			var ds := fposmod(_loop_handoff_s + (s_p - feeder_len), loop_len)
			return {"path": _loop_path, "s": ds}
		return {"path": _feeder_path, "s": clampf(s_p, 0.0, feeder_len)}
	return {"path": _loop_path, "s": fposmod(s_p, loop_len)}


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
		var span: float = float(_loop_path.total_length) if ra == 0 else float(_feeder_path.total_length)
		var ds: float = float(car_b.flow_s) - float(car_a.flow_s)
		if ra == 0:
			ds = fposmod(ds + span * 0.5, span) - span * 0.5
		if absf(ds) > 0.5:
			return ds < 0.0
	if car_a.lane != car_b.lane:
		return car_a.lane < car_b.lane
	return car_a.get_instance_id() < car_b.get_instance_id()


func _is_dodge_trajectory_clear(car_a, dlat: float, dy: float, neighbors: Array,
		t_samples: Array, feeder_len: float, loop_len: float, margin_xz: float, margin_y: float) -> bool:
	var hax := float(car_a.deck_half_m.x)
	var haz := float(car_a.deck_half_m.y)
	for t_val in t_samples:
		var t_off := float(t_val)
		var st_a := _advance_pred_path_s(car_a, t_off, feeder_len, loop_len)
		var pa_ref: RefCounted = st_a["path"]
		if pa_ref == null or not pa_ref.is_ready():
			continue
		var pose_a := _predict_car_pose(car_a, pa_ref, float(st_a["s"]), dlat, dy, false)
		var pos_a: Vector3 = pose_a["pos"]
		if pos_a.z < 1992.0 and absf(pos_a.x) < 65.0:
			return false
		var rx_a: Vector3 = pose_a["rx"]
		var rz_a: Vector3 = pose_a["rz"]
		for other in neighbors:
			var st_b := _advance_pred_path_s(other, t_off, feeder_len, loop_len)
			var pb_ref: RefCounted = st_b["path"]
			if pb_ref == null or not pb_ref.is_ready():
				continue
			var d_lat_b := float(other.dodge_lat_target) if t_off > 0.25 else float(other.dodge_lat_m)
			var d_y_b := float(other.dodge_y_target) if t_off > 0.25 else float(other.dodge_y_m)
			var pose_b := _predict_car_pose(other, pb_ref, float(st_b["s"]), d_lat_b, d_y_b, false)
			var pos_b: Vector3 = pose_b["pos"]
			if absf(pos_a.x - pos_b.x) > 26.0 or absf(pos_a.z - pos_b.z) > 26.0:
				continue
			if _cars_vertically_clear(car_a, pos_a.y, other, pos_b.y, margin_y):
				continue
			var rx_b: Vector3 = pose_b["rx"]
			var rz_b: Vector3 = pose_b["rz"]
			if _obb_overlaps_xz_fast(pos_a.x, pos_a.z, rx_a.x, rx_a.z, rz_a.x, rz_a.z, hax, haz,
					pos_b.x, pos_b.z, rx_b.x, rx_b.z, rz_b.x, rz_b.z,
					float(other.deck_half_m.x), float(other.deck_half_m.y), margin_xz):
				return false
	return true


func _step_local_avoidance(feeder_len: float, loop_len: float) -> void:
	_build_avoid_spatial_hash(32.0)
	const CHECK_TIMES := [0.0, 0.35, 0.75, 1.20]
	const CAND_TIMES := [0.0, 0.50, 1.00]
	for i in cars.size():
		var car_a = cars[i]
		if car_a == _player_car or not is_instance_valid(car_a) or not car_a.visible:
			continue
		var pos_now: Vector3 = car_a.curr_transform.origin / U
		var all_nbrs := _collect_hash_neighbors(i, pos_now.x, pos_now.z, 32.0)
		if all_nbrs.is_empty():
			continue
		var yield_nbrs: Array = []
		for other in all_nbrs:
			if not _car_holds_priority(car_a, other):
				yield_nbrs.append(other)
		if yield_nbrs.is_empty():
			continue
		var base_clear := _is_dodge_trajectory_clear(car_a, 0.0, 0.0, yield_nbrs, CHECK_TIMES, feeder_len, loop_len, 1.5, 0.9)
		if base_clear:
			continue
		if car_a.dodge_hold_t > 0.0 and (absf(car_a.dodge_lat_target) > 0.1 or absf(car_a.dodge_y_target) > 0.1):
			if _is_dodge_trajectory_clear(car_a, car_a.dodge_lat_target, car_a.dodge_y_target, all_nbrs, CAND_TIMES, feeder_len, loop_len, 0.9, 0.5):
				car_a.dodge_hold_t = maxf(car_a.dodge_hold_t, 0.65)
				continue
		for cand in _DODGE_CANDS:
			var dlat: float = (cand as Vector2).x
			var dy: float = (cand as Vector2).y
			if absf(float(car_a.lateral_m) + dlat) > 25.0:
				continue
			if _is_dodge_trajectory_clear(car_a, dlat, dy, all_nbrs, CAND_TIMES, feeder_len, loop_len, 0.9, 0.5):
				car_a.dodge_lat_target = dlat
				car_a.dodge_y_target = dy
				car_a.dodge_hold_t = 0.95
				car_a.dodge_used = true
				break


func _is_current_pose_clear(car_idx: int, car, pos_m: Vector3, rx: Vector3, rz: Vector3, nbrs: Array, margin_xz := 0.25) -> bool:
	if pos_m.z < 1992.0 and absf(pos_m.x) < 65.0:
		return false
	var hax := float(car.deck_half_m.x)
	var haz := float(car.deck_half_m.y)
	for other in nbrs:
		if other == car or not is_instance_valid(other) or not other.visible:
			continue
		var xf_b: Transform3D = other.curr_transform
		var pos_b: Vector3 = xf_b.origin / U
		if absf(pos_b.x - pos_m.x) > 26.0 or absf(pos_b.z - pos_m.z) > 26.0:
			continue
		if _cars_vertically_clear(car, pos_m.y, other, pos_b.y, 0.2):
			continue
		var rx_b := Vector3(xf_b.basis.x.x, 0.0, xf_b.basis.x.z).normalized()
		var rz_b := Vector3(-xf_b.basis.z.x, 0.0, -xf_b.basis.z.z).normalized()
		if _obb_overlaps_xz_fast(pos_m.x, pos_m.z, rx.x, rx.z, rz.x, rz.z, hax, haz,
				pos_b.x, pos_b.z, rx_b.x, rx_b.z, rz_b.x, rz_b.z,
				float(other.deck_half_m.x), float(other.deck_half_m.y), margin_xz):
			return false
	return true


func _resolve_residual_overlaps(_dt: float, is_init := false) -> void:
	_build_avoid_spatial_hash(24.0)
	for i in cars.size():
		var ca = cars[i]
		if not is_instance_valid(ca) or not ca.visible:
			continue
		var xfa: Transform3D = ca.curr_transform
		var pa := xfa.origin / U
		var rxa := Vector3(xfa.basis.x.x, 0.0, xfa.basis.x.z).normalized()
		var rza := Vector3(-xfa.basis.z.x, 0.0, -xfa.basis.z.z).normalized()
		var nbrs := _collect_hash_neighbors(i, pa.x, pa.z, 24.0)
		if nbrs.is_empty():
			continue
		var conflict = null
		for cb in nbrs:
			var xfb: Transform3D = cb.curr_transform
			var pb := xfb.origin / U
			if _cars_vertically_clear(ca, pa.y, cb, pb.y, 0.0):
				continue
			var rxb := Vector3(xfb.basis.x.x, 0.0, xfb.basis.x.z).normalized()
			var rzb := Vector3(-xfb.basis.z.x, 0.0, -xfb.basis.z.z).normalized()
			if _obb_overlaps_xz_fast(pa.x, pa.z, rxa.x, rxa.z, rza.x, rza.z, float(ca.deck_half_m.x), float(ca.deck_half_m.y),
					pb.x, pb.z, rxb.x, rxb.z, rzb.x, rzb.z, float(cb.deck_half_m.x), float(cb.deck_half_m.y), 0.05):
				conflict = cb
				break
		if conflict == null:
			continue
		var mover = conflict if _car_holds_priority(ca, conflict) else ca
		if mover == _player_car:
			mover = ca if conflict == _player_car else conflict
		if mover == _player_car:
			continue
		var m_idx := cars.find(mover)
		var m_xf: Transform3D = mover.curr_transform
		var mp := m_xf.origin / U
		var m_nbrs := _collect_hash_neighbors(m_idx, mp.x, mp.z, 24.0)
		var m_rx := Vector3(m_xf.basis.x.x, 0.0, m_xf.basis.x.z).normalized()
		var m_rz := Vector3(-m_xf.basis.z.x, 0.0, -m_xf.basis.z.z).normalized()
		var m_up := Vector3(mover.curr_transform.basis.x.x, 0.0, mover.curr_transform.basis.x.z).normalized()
		var resolved := false
		for cand in _DODGE_CANDS:
			var dlat: float = clampf((cand as Vector2).x, -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M)
			var dy: float = clampf((cand as Vector2).y, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
			if absf(float(mover.lateral_m) + dlat) > 25.0:
				continue
			var cand_p := mp + m_up * (dlat - float(mover.dodge_lat_m)) + Vector3(0.0, dy - float(mover.dodge_y_m), 0.0)
			if _is_current_pose_clear(m_idx, mover, cand_p, m_rx, m_rz, m_nbrs, 0.25):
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
				resolved = true
				break
		if not resolved and not is_init:
			mover.dodge_y_m = FlowCar.MAX_DODGE_Y_M
			mover.dodge_y_target = FlowCar.MAX_DODGE_Y_M
			mover.dodge_hold_t = 0.75
			mover.dodge_used = true
			mover.refresh_position(_time, true)


func _audit_step_collisions_and_accel() -> void:
	var n := cars.size()
	if _audit_px.size() != n:
		_audit_px.resize(n)
		_audit_py.resize(n)
		_audit_pz.resize(n)
		_audit_rxx.resize(n)
		_audit_rxz.resize(n)
		_audit_rzx.resize(n)
		_audit_rzz.resize(n)
	const CELL := 24.0
	_audit_buckets.clear()
	for i in n:
		var car = cars[i]
		if not is_instance_valid(car) or not car.visible:
			_audit_py[i] = -1e9
			continue
		if car.inst_accel_mps2 > _main_max_accel_mps2:
			_main_max_accel_mps2 = car.inst_accel_mps2
		var xf: Transform3D = car.curr_transform
		var px: float = xf.origin.x / U
		var py: float = xf.origin.y / U
		var pz: float = xf.origin.z / U
		_audit_px[i] = px
		_audit_py[i] = py
		_audit_pz[i] = pz
		var rxx := xf.basis.x.x
		var rxz := xf.basis.x.z
		var rx_inv := 1.0 / maxf(sqrt(rxx * rxx + rxz * rxz), 1e-6)
		_audit_rxx[i] = rxx * rx_inv
		_audit_rxz[i] = rxz * rx_inv
		var rzx := -xf.basis.z.x
		var rzz := -xf.basis.z.z
		var rz_inv := 1.0 / maxf(sqrt(rzx * rzx + rzz * rzz), 1e-6)
		_audit_rzx[i] = rzx * rz_inv
		_audit_rzz[i] = rzz * rz_inv
		var cx := int(floor(px / CELL)) + 4096
		var cz := int(floor(pz / CELL)) + 4096
		var key := (cx << 14) | cz
		if not _audit_buckets.has(key):
			_audit_buckets[key] = [i]
		else:
			(_audit_buckets[key] as Array).append(i)
	for i in n:
		var pay: float = _audit_py[i]
		if pay < -1e8:
			continue
		var car_a = cars[i]
		var pax: float = _audit_px[i]
		var paz: float = _audit_pz[i]
		var hax := float(car_a.deck_half_m.x)
		var haz := float(car_a.deck_half_m.y)
		var ha_y := float(car_a.deck_height_m)
		var cx := int(floor(pax / CELL)) + 4096
		var cz := int(floor(paz / CELL)) + 4096
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var key := ((cx + dx) << 14) | (cz + dz)
				if not _audit_buckets.has(key):
					continue
				for j in (_audit_buckets[key] as Array):
					if j <= i:
						continue
					var pby: float = _audit_py[j]
					if pby < -1e8:
						continue
					var car_b = cars[j]
					var hb_y := float(car_b.deck_height_m)
					if (pay - ha_y >= pby) or (pby - hb_y >= pay):
						continue
					if _obb_overlaps_xz_fast(pax, paz, _audit_rxx[i], _audit_rxz[i], _audit_rzx[i], _audit_rzz[i], hax, haz,
							_audit_px[j], _audit_pz[j], _audit_rxx[j], _audit_rxz[j], _audit_rzx[j], _audit_rzz[j],
							float(car_b.deck_half_m.x), float(car_b.deck_half_m.y), 0.0):
						_collision_count += 1


func _step(dt: float) -> void:
	_step_tick += 1
	var feeder_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2696.0
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4893.0
	for lane_i in _feeder_lanes.size():
		_step_lane_follow(_feeder_lanes[lane_i], _feeder_path, feeder_len, dt, true, lane_i)
	for lane_j in _loop_lanes.size():
		_step_lane_follow(_loop_lanes[lane_j], _loop_path, loop_len, dt, false, lane_j)
	_step_local_avoidance(feeder_len, loop_len)
	_maybe_trigger_avoidances()
	var ppos: Vector3 = _player_car.curr_transform.origin if (_player_car != null and is_instance_valid(_player_car)) else Vector3(1e12, 0, 0)
	var has_focus := ppos.x < 1e9
	for ci in cars.size():
		var car = cars[ci]
		car.advance_s_only(dt)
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
				var near_player: bool = (_player_car == car) or (has_focus and car.curr_transform.origin.distance_squared_to(ppos) < (240.0 * U) * (240.0 * U))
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
	for arr in _feeder_lanes:
		_separate_lane(arr, _feeder_path, feeder_len, false, dt)
	for arr2 in _loop_lanes:
		_separate_lane(arr2, _loop_path, loop_len, true, dt)
	for ci2 in cars.size():
		var car2 = cars[ci2]
		car2.prev_transform = car2.curr_transform
		car2.refresh_position(_time, true)
		if car2.just_teleported:
			car2.prev_transform = car2.curr_transform
	_resolve_residual_overlaps(dt, false)
	for ci3 in cars.size():
		cars[ci3].recompute_motion(dt)
	_audit_step_collisions_and_accel()
	for i in cars.size():
		var car = cars[i]
		var xf: Transform3D = car.curr_transform
		var mm: MultiMesh = _car_mm_refs[i]
		var idx: int = _car_mm_idxs[i]
		if mm != null and idx >= 0 and idx < mm.instance_count:
			mm.set_instance_transform(idx, xf * _SCALE_U_XF)
		var base := i * 4
		_light_mm.set_instance_transform(base + 0, xf * _light_local_xfs[base + 0])
		_light_mm.set_instance_transform(base + 1, xf * _light_local_xfs[base + 1])
		_light_mm.set_instance_transform(base + 2, xf * _light_local_xfs[base + 2])
		_light_mm.set_instance_transform(base + 3, xf * _light_local_xfs[base + 3])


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
