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
	Vector3(-820, 62, 2000), Vector3(-550, 62, 2000), Vector3(-300, 62, 2000),
	Vector3(-100, 62, 2000), Vector3(100, 62, 2000), Vector3(300, 62, 2000),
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


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func build() -> void:
	if _built:
		return
	_built = true
	_feeder_path = TrafficPath.new()
	_feeder_path.setup(FEEDER_POINTS, false, 2.5)
	_loop_path = TrafficPath.new()
	_loop_path.setup(LOOP_POINTS, true, 2.5)
	_build_meshes()
	_feeder_lanes.clear()
	_loop_lanes.clear()
	_target_feeder_counts.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var serial := 0
	var feeder_len: float = float(_feeder_path.total_length)
	var loop_len: float = float(_loop_path.total_length)
	for lane_i in LANES.size():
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
			var s_m := clampf((float(i) + 0.5 + rng.randf_range(-0.10, 0.10)) * f_step, 10.0, feeder_len - 10.0)
			var car = FlowCar.new()
			car.auto_wrap = false
			car.route_kind = "feeder"
			car.setup(kind, lane_i, lat + rng.randf_range(-0.5, 0.5), y_off + rng.randf_range(-0.6, 0.6), s_m, dir, serial, _feeder_path, lane_speed)
			add_child(car)
			cars.append(car)
			f_list.append(car)
			serial += 1
		_feeder_lanes.append(f_list)

		var l_list: Array = []
		var l_step := loop_len / float(loop_count)
		for i in loop_count:
			var kind2: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
			var s_m2 := fposmod((float(i) + 0.5 + rng.randf_range(-0.10, 0.10)) * l_step, loop_len)
			var car2 = FlowCar.new()
			car2.auto_wrap = false
			car2.route_kind = "loop"
			car2.setup(kind2, lane_i, lat + rng.randf_range(-0.5, 0.5), y_off + rng.randf_range(-0.6, 0.6), s_m2, dir, serial, _loop_path, lane_speed)
			add_child(car2)
			cars.append(car2)
			l_list.append(car2)
			serial += 1
		_loop_lanes.append(l_list)
	_build_multimeshes()
	_build_lights()
	var density := _density_percent()
	print("[traffic] uniform curved flow: %d feeder + %d uptown loop = %d cars over %d lanes (feeder=%.0fm loop=%.0fm, density %.0f%%)" % [
		_count_route("feeder"), _count_route("loop"), cars.size(), LANES.size(), feeder_len, loop_len, density])


func _build_meshes() -> void:
	for kind in KINDS:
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
				Vector3(1800.0, 48.0, 2500.0) * U)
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
		Vector3(1800.0, 48.0, 2500.0) * U)
	_light_mmi = MultiMeshInstance3D.new()
	_light_mmi.name = "FlowLights"
	_light_mmi.multimesh = _light_mm
	_light_mmi.material_override = _light_mat
	_light_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_light_mmi)
	var i := 0
	for car in cars:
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
	var half_x: float = car.deck_size_m.x * 0.5
	var half_z: float = car.deck_size_m.y * 0.5
	var xf: Transform3D = car.curr_transform
	var front_b := Basis.IDENTITY.scaled(Vector3(maxf(1.2, car.deck_size_m.x * 0.74), 0.24, 0.32))
	var rear_b := Basis.IDENTITY.scaled(Vector3(maxf(1.2, car.deck_size_m.x * 0.78), 0.22, 0.28))
	var side_b := Basis.IDENTITY.scaled(Vector3(0.18, 0.20, maxf(1.8, car.deck_size_m.y * 0.64)))
	var front_local := Vector3(0.0, -0.34, -half_z + 0.12) * U
	var rear_local := Vector3(0.0, -0.34, half_z - 0.12) * U
	var left_local := Vector3(-half_x - 0.05, -0.44, 0.0) * U
	var right_local := Vector3(half_x + 0.05, -0.44, 0.0) * U
	_light_mm.set_instance_transform(index * 4 + 0, xf * Transform3D(front_b, front_local))
	_light_mm.set_instance_transform(index * 4 + 1, xf * Transform3D(rear_b, rear_local))
	_light_mm.set_instance_transform(index * 4 + 2, xf * Transform3D(side_b, left_local))
	_light_mm.set_instance_transform(index * 4 + 3, xf * Transform3D(side_b, right_local))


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


func _step_lane_follow(arr: Array, span: float, dt: float) -> void:
	var n: int = arr.size()
	if n < 2:
		return
	_sort_lane(arr, span)
	for i in n:
		var car = arr[i]
		var ahead = arr[(i + 1) % n]
		if car.route_kind == "feeder" and i == n - 1:
			car.current_speed_mps = move_toward(car.current_speed_mps, car.desired_speed_mps, 14.0 * dt)
			continue
		var p: float = car.flow_s
		var pa: float = ahead.flow_s
		var gap := pa - p
		if gap <= 0.0:
			gap += span
		gap -= (car.deck_size_m.y * 0.5 + ahead.deck_size_m.y * 0.5)
		var target: float = car.desired_speed_mps
		if gap < 14.0:
			target = minf(car.desired_speed_mps, ahead.current_speed_mps + maxf(0.0, (gap - MIN_GAP_M) * 1.4))
		car.current_speed_mps = move_toward(car.current_speed_mps, target, 18.0 * dt)


func _separate_lane(arr: Array, span: float, closed_lane: bool, dt: float) -> void:
	var n2: int = arr.size()
	if n2 < 2:
		return
	var limit: int = n2 if closed_lane else n2 - 1
	for i in limit:
		var c1 = arr[i]
		var c2 = arr[(i + 1) % n2]
		var gp: float = c2.flow_s - c1.flow_s
		if gp <= 0.0:
			gp += span
		var edge: float = gp - (c1.deck_size_m.y * 0.5 + c2.deck_size_m.y * 0.5)
		if edge < 2.2:
			var push: float = (2.2 - edge)
			c1.flow_s = fposmod(c1.flow_s - push, span) if closed_lane else maxf(0.0, c1.flow_s - push)
			c1.current_speed_mps = minf(c1.current_speed_mps, c2.current_speed_mps)
			c1.refresh_position(_time)
			c1.recompute_motion(dt)


func _step(dt: float) -> void:
	var feeder_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2100.0
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4600.0
	for arr in _feeder_lanes:
		_step_lane_follow(arr, feeder_len, dt)
	for arr2 in _loop_lanes:
		_step_lane_follow(arr2, loop_len, dt)
	for car in cars:
		if is_instance_valid(car):
			car.advance(dt, 0.0, loop_len, _time)
	# Seamless route handoff: feeder end -> uptown loop start; unoccupied loop wrap -> replenish feeder.
	var ppos: Vector3 = _player_car.curr_transform.origin if (_player_car != null and is_instance_valid(_player_car)) else Vector3(1e12, 0, 0)
	for lane_i in LANES.size():
		var f_arr: Array = _feeder_lanes[lane_i]
		var l_arr: Array = _loop_lanes[lane_i]
		for car in f_arr.duplicate():
			if car.flow_s >= feeder_len:
				car.switch_path(_loop_path, fposmod(car.flow_s - feeder_len, loop_len), "loop")
				f_arr.erase(car)
				l_arr.append(car)
		var target_fc: int = int(_target_feeder_counts[lane_i])
		for car in l_arr.duplicate():
			if car.flow_s >= loop_len:
				var wrapped_s: float = fposmod(float(car.flow_s), loop_len)
				var near_player: bool = (_player_car == car) or (ppos.x < 1e9 and car.curr_transform.origin.distance_squared_to(ppos) < (240.0 * U) * (240.0 * U))
				if f_arr.size() < target_fc and not near_player:
					# Recycle to feeder head only if tail of feeder lane has clearance.
					var tail_s: float = feeder_len
					for fc in f_arr:
						tail_s = minf(tail_s, fc.flow_s)
					if tail_s > 28.0:
						car.switch_path(_feeder_path, wrapped_s, "feeder")
						l_arr.erase(car)
						f_arr.append(car)
						car.refresh_position(_time)
						car.prev_transform = car.curr_transform
						car.recompute_motion(0.0)
						continue
				car.flow_s = wrapped_s
	for arr in _feeder_lanes:
		_separate_lane(arr, feeder_len, false, dt)
	for arr2 in _loop_lanes:
		_separate_lane(arr2, loop_len, true, dt)
	for car in cars:
		if not is_instance_valid(car):
			continue
		var key := String(car.get_meta(&"mm_key", ""))
		if not key.is_empty():
			var mm: MultiMesh = _mm.get(key)
			var idx: int = int(car.get_meta(&"mm_index", -1))
			if mm != null and idx >= 0 and idx < mm.instance_count:
				mm.set_instance_transform(idx, car.curr_transform * Transform3D(
					Basis.IDENTITY.scaled(Vector3.ONE * U), Vector3.ZERO))
	for i in cars.size():
		var car = cars[i]
		if is_instance_valid(car):
			_update_light(i, car)


func get_cars() -> Array:
	return cars


func set_active(on: bool) -> void:
	visible = on
