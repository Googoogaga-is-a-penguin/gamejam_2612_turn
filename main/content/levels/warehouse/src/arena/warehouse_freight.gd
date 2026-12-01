extends RefCounted

const Components := preload("res://warehouse/src/arena/warehouse_components.gd")
const Kit := preload("res://src/arena/kit.gd")
const PLUME_SHADER := preload("res://space_hull/gfx/thruster_plume.gdshader")
const U := 1.0 / 0.547
const PARCEL := Vector3(-9.7, 0.66, 7.8)
const BAY_Z := [-11.8, -6.9, -2.0, 2.9, 7.8, 12.7]
const OUTER_BAY_X := 18.24
const BODY_SIZE := Vector3(2.2, 0.95, 1.55)
const BODY_CENTER := Vector3(0, 0.24, 0)
const PODS_PER_ROUTE := 6
const FLIGHT_PROXY := Vector3(2.20, 0.966, 1.55)
const TRAFFIC_BOUNDS := AABB(Vector3(-19.4, -0.35, -16.8) * U, Vector3(38.8, 6.85, 33.6) * U)
const EXHAUST_OFF := Transform3D(Basis.IDENTITY, Vector3(0, -12, 0))
const ROUTE_SECONDS := [29.0, 36.0, 33.0, 31.0]
const ROUTE_SLOTS := [
	[0.0, 0.152, 0.336, 0.478, 0.662, 0.841],
	[0.02, 0.189, 0.350, 0.522, 0.684, 0.851],
	[0.01, 0.174, 0.359, 0.507, 0.695, 0.842],
	[0.029, 0.193, 0.364, 0.524, 0.694, 0.863],
]


static func build(root: Node3D, arena: Dictionary, m: Dictionary) -> void:
	var bulk := [[], [], []]
	var traffic := [[], [], [], []]
	var shell_materials := [m.alloy, m.rack, m.mauve]
	arena["breakable_freight"] = []
	arena["freight_passive_nav"] = []
	arena["solid_orientations"] = {}
	arena["freight_drop_materials"] = m
	arena["freight_piece_models"] = _piece_models(m)
	arena["wall_exhaust_poses"] = []
	for side: float in [-1.0, 1.0]:
		for row in 2:
			var x := side * (9.7 if row == 0 else OUTER_BAY_X)
			for i in BAY_Z.size():
				var at := Vector3(x, 0.66, BAY_Z[i])
				_dock(root, arena, at, m, side)
				var variant := (i + row + (0 if side < 0.0 else 1)) % 3
				if at.is_equal_approx(PARCEL):
					_pickup(root, arena, m, shell_materials[variant])
				elif row == 0 and i % 2 == 1:
					_breakable(root, arena, at - Vector3.UP * 0.22, m)
				else:
					bulk[variant].append(Transform3D(Basis.IDENTITY, at * U))
					_parked_collision(arena, at)
		_wall_berths(root, arena, bulk, m, side)
		_route_guides(root, m, side)
		for lane in 2:
			var route := _route(side, lane == 1)
			var id := lane + (0 if side < 0.0 else 2)
			# Leave every other slot on the central lanes empty. The composite carriers use odd slots.
			var slot_step := 2 if lane == 0 else 1
			for i in range(slot_step - 1, PODS_PER_ROUTE, slot_step):
				var variant := (i + lane + id) % 3
				var carries_composite := i == (2 * id + 1) % PODS_PER_ROUTE
				traffic[3 if carries_composite else variant].append({"route": route, "cycle": ROUTE_SECONDS[id],
					"phase": ROUTE_SLOTS[id][i] + 0.073 * id, "transfer": lane == 0,
					"lane_id": id, "trim": 2.4 * i + 1.13 * id})

	arena["cargo_traffic"] = []
	arena["parked_cargo_batches"] = []
	arena["cargo_parked_count"] = 1 + arena["breakable_freight"].size()
	for variant in shell_materials.size():
		var template := Node3D.new()
		_steel_armor(template, _build_crate(template, m, shell_materials[variant]), m)
		var model := _crate_mesh(template)
		template.free()
		arena["cargo_parked_count"] += bulk[variant].size()
		var parked := _instances(root, model, bulk[variant], "CargoParked")
		arena["parked_cargo_batches"].append({"batch": parked, "poses": bulk[variant]})
		var poses: Array = []
		for flight: Dictionary in traffic[variant]:
			var pose := _flight_pose(flight, 0.0)
			poses.append(pose)
			var position := pose.origin + BODY_CENTER * U
			var box := AABB(position - FLIGHT_PROXY * U * 0.5, FLIGHT_PROXY * U)
			flight["solid"] = arena["solids"].size()
			var body := collider(root, box, true).get_parent() as Node3D
			body.basis = pose.basis
			flight["body"] = body
			arena["solid_orientations"][box] = pose.basis
			arena["dynamic_solid_indices"].append(flight["solid"])
			arena["freight_passive_nav"].append(flight["solid"])
			arena["solids"].append(box)
		var batch := _instances(root, model, poses, "CargoTraffic_anim")
		arena["cargo_traffic"].append({"batch": batch, "lanes": traffic[variant]})

	_flying_composite(root, arena, m, traffic[3])
	_build_exhaust(root, arena)


static func restore_parked_rendering(arena: Dictionary) -> void:
	# Keep the parked transforms in the arena bundle, independent of the headless rendering buffer.
	for entry: Dictionary in arena["parked_cargo_batches"]:
		var geometry: MultiMesh = entry["batch"].multimesh
		_set_instance_poses(geometry, entry["poses"])
	var exhaust: MultiMesh = arena["cargo_exhaust"].multimesh
	var parked_exhaust: Array = arena["wall_exhaust_poses"]
	var first := exhaust.instance_count - parked_exhaust.size()
	for i in parked_exhaust.size():
		exhaust.set_instance_transform(first + i, parked_exhaust[i])


static func _flying_composite(root: Node3D, arena: Dictionary, m: Dictionary, lanes: Array) -> void:
	var template := Node3D.new()
	_composite(template, m)
	var model := _crate_mesh(template)
	template.free()
	for flight: Dictionary in lanes:
		var id: int = arena["breakable_freight"].size()
		var pose := _flight_pose(flight, 0.0)
		var crate := MeshInstance3D.new()
		crate.name = "CompositeCarrier%02d_anim" % id
		crate.mesh = model
		crate.transform = pose
		root.add_child(crate)
		var center := pose.origin + BODY_CENTER * U
		var box := AABB(center - FLIGHT_PROXY * U * 0.5, FLIGHT_PROXY * U)
		var index: int = arena["solids"].size()
		var shape := collider(root, box, true)
		flight["solid"] = index
		var body := shape.get_parent() as Node3D
		body.basis = pose.basis
		flight["body"] = body
		arena["solid_orientations"][box] = pose.basis
		flight["breakable"] = id
		arena["solids"].append(box)
		arena["dynamic_solid_indices"].append(index)
		arena["freight_passive_nav"].append(index)
		arena["breakable_freight"].append({"crate": crate, "shape": shape,
			"bounds": box, "solid": index, "broken": false, "flying": true, "velocity": Vector3.ZERO,
			"loadout": Components.loadout(id)})
	arena["cargo_traffic"].append({"lanes": lanes})


static func _build_exhaust(root: Node3D, arena: Dictionary) -> void:
	var material := ShaderMaterial.new()
	material.shader = PLUME_SHADER
	material.set_shader_parameter("core_color", Color("#d9fbff"))
	material.set_shader_parameter("outer_color", Color("#38a6ff"))
	material.set_shader_parameter("intensity", 4.6)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.007 * U
	cone.bottom_radius = 0.172 * U
	cone.height = U
	cone.radial_segments = 12
	cone.rings = 2
	cone.cap_top = false
	cone.cap_bottom = false
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var aim_down := Basis(Vector3.RIGHT, PI)
	for x: float in [-0.69, 0.69]:
		for z: float in [-0.52, 0.52]:
			surface.append_from(cone, 0, Transform3D(aim_down, Vector3(x, -0.5, z) * U))
	surface.set_material(material)
	var poses: Array = []
	for flow: Dictionary in arena["cargo_traffic"]:
		for flight: Dictionary in flow["lanes"]:
			flight["exhaust_slot"] = poses.size()
			if flight.has("breakable"):
				arena["breakable_freight"][flight["breakable"]]["exhaust_slot"] = poses.size()
			poses.append(_exhaust_pose(_flight_pose(flight, 0.0), flight["trim"], 0.0))
	poses.append_array(arena["wall_exhaust_poses"])
	var exhaust := _instances(root, surface.commit(), poses, "CargoExhaust_anim")
	exhaust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	exhaust.multimesh.custom_aabb = AABB(Vector3(-22.1, -0.35, -16.8) * U, Vector3(44.2, 6.85, 33.6) * U)
	arena["cargo_exhaust"] = exhaust


static func _exhaust_pose(pose: Transform3D, phase: float, seconds: float) -> Transform3D:
	var pulse := 0.86 + 0.085 * sin(seconds * 18.0 + phase) + 0.04 * cos(seconds * 33.0 + phase)
	var ground_clearance := maxf(0.05, pose.origin.y / U - 0.29)
	var length := minf(pulse, ground_clearance)
	return pose * Transform3D(Basis.from_scale(Vector3(1, length, 1)), Vector3.DOWN * 0.252 * U)


static func update_traffic(arena: Dictionary, seconds: float, geometry, dt := 0.0) -> bool:
	var indexed := true
	var solids: Array = arena["solids"]
	var orientations: Dictionary = arena["solid_orientations"]
	var exhaust: MultiMesh = arena["cargo_exhaust"].multimesh
	for flow: Dictionary in arena["cargo_traffic"]:
		var batch: MultiMesh = flow["batch"].multimesh if flow.has("batch") else null
		var lanes: Array = flow["lanes"]
		for i in lanes.size():
			var flight: Dictionary = lanes[i]
			var freight: Dictionary = arena["breakable_freight"][flight["breakable"]] if flight.has("breakable") else {}
			if freight.get("broken", false):
				continue
			var pose := _flight_pose(flight, seconds)
			exhaust.set_instance_transform(flight["exhaust_slot"], _exhaust_pose(pose, flight["trim"], seconds))
			var index: int = flight["solid"]
			var old: AABB = solids[index]
			var body: Node3D = flight["body"]
			var center := pose.origin + BODY_CENTER * U
			var bounds := AABB(center - old.size * 0.5, old.size)
			var delta := center - body.position
			if flight.has("breakable"):
				var cargo: MeshInstance3D = freight["crate"]
				cargo.transform = pose
				freight["bounds"] = bounds
				freight["velocity"] = delta / dt if dt > 0.0 else Vector3.ZERO
			else:
				batch.set_instance_transform(i, pose)
			if bounds == old and body.basis == pose.basis:
				continue
			body.transform = Transform3D(pose.basis, center)
			orientations.erase(old)
			orientations[bounds] = pose.basis
			solids[index] = bounds
			if not geometry.set_oriented_box(index, bounds, pose.basis, pose):
				indexed = false
	return indexed


static func _route(side: float, express: bool) -> Curve3D:
	var points: PackedVector3Array
	if express:
		# The low section sits in the cross-aisle between the two storage banks.
		points = PackedVector3Array([Vector3(15.90, 3.16, -7.5), Vector3(15.70, 1.85, -1.5),
			Vector3(15.80, 0.57, 3.2), Vector3(15.67, 0.60, 6.35), Vector3(15.90, 2.95, 11.9),
			Vector3(14.55, 4.56, 14.35), Vector3(12.45, 4.09, 8.1), Vector3(12.49, 3.89, -1.3),
			Vector3(12.52, 3.25, -8.5), Vector3(14.45, 3.52, -13.0)])
	else:
		# A gradual drop and long straight approach make the moving deck boardable.
		points = PackedVector3Array([Vector3(2.84, 0.53, -0.65), Vector3(2.64, 0.49, 2.65),
			Vector3(3.37, 1.38, 7.1), Vector3(4.20, 2.87, 11.2), Vector3(6.30, 3.62, 12.70),
			Vector3(6.60, 3.78, 7.50), Vector3(6.48, 3.20, -1.20), Vector3(6.70, 3.89, -8.8),
			Vector3(5.90, 3.22, -13.6), Vector3(3.27, 2.45, -12.0), Vector3(2.68, 1.65, -7.6)])
	for i in points.size():
		# Keep both boarding stretches flat. Their approach and return legs vary by side.
		if points[i].y > 0.9:
			var offset := i * 1.87 + (0.4 if express else 1.5)
			points[i] += Vector3(0.18 * sin(offset), 0.18 * cos(offset), 0.33 * sin(offset + 0.65)) * side
		points[i].x *= side
	var route := Curve3D.new()
	route.bake_interval = 0.28 * U
	for i in points.size() + 1:
		var slot := i % points.size()
		var current := points[slot]
		var before := points[posmod(slot - 1, points.size())]
		var next := points[(slot + 1) % points.size()]
		var tangent := (next - before) * 0.145
		if current.y < 0.82:
			tangent.y = 0.0
		route.add_point(current * U, -tangent * U, tangent * U)
	return route


static func _flight_pose(flight: Dictionary, seconds: float) -> Transform3D:
	var route: Curve3D = flight["route"]
	var lane: int = flight["lane_id"]
	var trim: float = flight["trim"]
	# A slow change in throughput applies to each lane. The small individual trim
	# breaks the parade spacing without letting one carrier overtake another.
	var traffic := 0.023 * sin(seconds * (0.31 + 0.043 * lane) + lane * 1.4)
	var individual := (0.012 if flight["transfer"] else 0.007) * sin(seconds * (0.25 + 0.029 * lane) + trim)
	var phase := fposmod(seconds / float(flight["cycle"]) + float(flight["phase"]) + traffic + individual, 1.0)
	var wave := TAU * phase
	var rhythm := 0.56 if flight["transfer"] else 0.50
	var berth := 0.04 if flight["transfer"] else 0.26
	var progress := fposmod(phase - rhythm * sin(wave - TAU * berth) / TAU, 1.0)
	var length := route.get_baked_length()
	var distance := progress * length
	var position := route.sample_baked(distance, true)
	var cruise := smoothstep(1.0 * U, 2.0 * U, position.y)
	position.y += 0.09 * U * cruise * sin(seconds * 0.77 + trim)
	var ahead := route.sample_baked(fposmod(distance + 0.40 * U, length), true)
	var behind := route.sample_baked(fposmod(distance - 0.40 * U, length), true)
	var forward := (ahead - behind).slide(Vector3.UP).normalized()
	return Transform3D(Basis.looking_at(forward, Vector3.UP, true), position)


static func collider(root: Node3D, box: AABB, movable := false) -> CollisionShape3D:
	var body: StaticBody3D
	if movable:
		var animated := AnimatableBody3D.new()
		animated.sync_to_physics = false
		body = animated
	else:
		body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = box.get_center()
	root.add_child(body)
	return _box_shape(body, box.size, Vector3.ZERO)


static func _box_shape(body: StaticBody3D, size: Vector3, at: Vector3) -> CollisionShape3D:
	var bounds := BoxShape3D.new()
	bounds.size = size
	var shape := CollisionShape3D.new()
	shape.position = at
	shape.shape = bounds
	body.add_child(shape)
	return shape


static func _breakable(root: Node3D, arena: Dictionary, at: Vector3, m: Dictionary) -> void:
	# Separate moving nodes keep the fractured shell and lid out of static batching.
	var id: int = arena["breakable_freight"].size()
	var crate := _node(root, "SalvageCargo%02d_anim" % id, at)
	_composite(crate, m)
	var contents := Components.loadout(id)
	for part: Dictionary in contents:
		if part["kind"] <= Components.Part.LID:
			continue
		var payload := MeshInstance3D.new()
		payload.mesh = arena["freight_piece_models"][part["kind"]]["mesh"]
		payload.transform = part["pose"]
		crate.add_child(payload)
	var box := _parked_collision(arena, at)
	var remnant_at := Vector3(at.x, 0.257, at.z)
	var remnant := _node(root, "CargoRemnant%02d_anim" % id, remnant_at)
	_case(remnant, Vector3(2.16, 0.30, 1.52), Vector3(0, 0.115, 0), m.composite, true)
	_case(remnant, Vector3(2.07, 0.06, 1.40), Vector3(0, -0.034, 0), m.dark)
	Components.liner(remnant, m, true)
	for x: float in [-0.69, 0.69]:
		_box(remnant, Vector3(0.21, 0.13, 0.33), Vector3(x, 0.126, 0.11), m.steel,
			Vector3(0.11, 0.21 * signf(x), 0.35 * signf(x)))
	remnant.hide()
	var remains := AABB((remnant_at + Vector3(-1.08, -0.055, -0.76)) * U, Vector3(2.16, 0.32, 1.52) * U)
	var index: int = arena["solids"].size() - 1
	var remnant_body := _remnant_collider(remnant)
	arena["dynamic_solid_indices"].append(index)
	arena["breakable_freight"].append({"crate": crate, "shape": collider(root, box),
		"remnant": remnant, "remnant_body": remnant_body, "remains": remains,
		"bounds": box, "solid": index, "broken": false, "flying": false, "loadout": contents})


static func _remnant_collider(remnant: Node3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 0
	remnant.add_child(body)
	# Loose cargo can settle inside the tray or hit the ribs instead of resting on its rim height.
	_box_shape(body, Vector3(2.06, 0.14, 1.42) * U, Vector3(0, 0.01, 0) * U)
	for side: float in [-1.0, 1.0]:
		_box_shape(body, Vector3(0.133, 0.20, 1.38) * U, Vector3(1.01 * side, 0.171, 0) * U)
		_box_shape(body, Vector3(1.98, 0.20, 0.131) * U, Vector3(0, 0.171, 0.696 * side) * U)
		_box_shape(body, Vector3(1.61, 0.055, 0.072) * U, Vector3(0, 0.105, 0.31 * side) * U)
	return body


static func _piece_models(m: Dictionary) -> Array:
	var models: Array = []
	for kind in Components.Part.size():
		var art := Node3D.new()
		Components.mesh(art, kind, m)
		var model := _crate_mesh(art)
		art.free()
		models.append({"mesh": model, "shape": model.create_convex_shape(true, true)})
	return models


static func _composite(crate: Node3D, m: Dictionary) -> void:
	var lid := _build_crate(crate, m, m.composite, true, true)
	# Molded ribs and flush straps read as a different shell even under low light.
	for side: float in [-1.0, 1.0]:
		var x := 0.67 * side
		_case(lid, Vector3(0.11, 0.017, 1.40), Vector3(x, 0.070, 0.765), m.composite_trim)
		_case(lid, Vector3(0.15, 0.031, 0.17), Vector3(x, 0.078, 1.06), m.rubber)
		for front: float in [-1.0, 1.0]:
			_case(crate, Vector3(0.13, 0.48, 0.075), Vector3(x, 0.27, 0.773 * front), m.composite_trim)
			_case(crate, Vector3(0.26, 0.21, 0.12), Vector3(0.96 * side, 0.11, 0.735 * front), m.rubber)
		for i in 4:
			var z := -0.53 + i * 0.348
			_case(crate, Vector3(0.058, 0.35, 0.12), Vector3(1.07 * side, 0.22, z), m.composite_trim)



static func _steel_armor(crate: Node3D, lid: Node3D, m: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		_case(lid, Vector3(0.21, 0.026, 1.44), Vector3(0.80 * side, 0.076, 0.765), m.steel)
		for front: float in [-1.0, 1.0]:
			_case(crate, Vector3(0.26, 0.56, 0.10), Vector3(0.93 * side, 0.272, 0.754 * front), m.steel)
			for y: float in [0.11, 0.45]:
				Kit.cylinder(crate, 0.031 * U, 0.037 * U,
					Vector3(0.93 * side, y, 0.810 * front) * U, m.dark,
					Vector3(PI * 0.5, 0, 0))
		_case(crate, Vector3(0.095, 0.24, 1.23), Vector3(1.04 * side, 0.23, 0), m.metal)


static func _dock(root: Node3D, arena: Dictionary, cargo_at: Vector3, m: Dictionary, side: float) -> void:
	var base := Vector3(cargo_at.x, 0.0, cargo_at.z)
	_box(root, Vector3(2.68, 0.12, 1.92), base + Vector3.UP * 0.06, m.dark)
	arena["solids"].append(AABB((base - Vector3(1.34, 0, 0.96)) * U, Vector3(2.68, 0.12, 1.92) * U))
	var accent: Material = m.cyan if side < 0.0 else m.violet
	for x: float in [-1.27, 1.27]:
		_box(root, Vector3(0.062, 0.022, 1.63), base + Vector3(x, 0.129, 0), accent)
	for x: float in [-0.69, 0.69]:
		for z: float in [-0.52, 0.52]:
			Kit.cylinder(root, 0.202 * U, 0.032 * U, (base + Vector3(x, 0.136, z)) * U, m.rack)


static func _wall_berths(root: Node3D, arena: Dictionary, bulk: Array, m: Dictionary, side: float) -> void:
	var accent: Material = m.cyan if side < 0.0 else m.violet
	for tier in 2:
		var y := 3.25 + tier * 2.12
		var x := side * 20.68
		_box(root, Vector3(0.14, 0.14, 27.0), Vector3(side * 21.78, y + 0.06, 0.75), m.metal)
		for i in 5:
			var z: float = BAY_Z[i] + 1.15 * tier
			var at := Vector3(x, y, z)
			bulk[(i + tier + 1) % 3].append(Transform3D(Basis.IDENTITY, at * U))
			var hover_length := 0.40 + 0.055 * sin(z * 1.7 + side)
			var nozzles := (at - Vector3.UP * 0.252) * U
			arena["wall_exhaust_poses"].append(Transform3D(Basis.from_scale(Vector3(1, hover_length, 1)), nozzles))
			_parked_collision(arena, at)
			_box(root, Vector3(0.23, 0.69, 0.69), Vector3(side * 21.93, y + 0.05, z), m.rack)
			_box(root, Vector3(0.18, 0.31, 0.38), Vector3(side * 21.79, y + 0.03, z), accent)


static func _route_guides(root: Node3D, m: Dictionary, side: float) -> void:
	var tint := Color("#78c7ed") if side < 0.0 else Color("#b59ce5")
	for x: float in [9.87, 15.68]:
		_box(root, Vector3(0.23, 0.15, 22), Vector3(x * side, 7.32, 0), m.rack)
		for z: float in [-10.0, -5.0, 0.0, 5.0, 10.0]:
			_box(root, Vector3(0.055, 0.028, 1.90), Vector3(x * side, 7.23, z), m.cyan if side < 0.0 else m.violet)
	for z: float in [-0.65, 1.0, 2.65]:
		for x: float in [1.54, 3.94]:
			_box(root, Vector3(0.055, 0.02, 0.98), Vector3(x * side, 0.012, z),
				m.cyan if side < 0.0 else m.violet)
	for z: float in [-10.3, 0.0, 10.3]:
		var light := OmniLight3D.new()
		light.position = Vector3(side * 13.15, 4.6, z) * U
		light.light_color = tint
		light.light_energy = 0.82
		light.omni_range = 8.6 * U
		root.add_child(light)


static func _pickup(root: Node3D, arena: Dictionary, m: Dictionary, material: Material) -> void:
	var crate := _node(root, "PickupCargo_anim", PARCEL)
	var lid := _build_crate(crate, m, material, true)
	arena["parcel_lid"] = lid
	var handle := _node(lid, "LatchGrip", Vector3(-0.48, -0.008, 1.64))
	arena["parcel_latch"] = handle
	for x: float in [-0.125, 0.125]:
		_box(handle, Vector3(0.05, 0.084, 0.18), Vector3(x, -0.014, -0.10), m.dark)
	_box(handle, Vector3(0.29, 0.045, 0.045), Vector3.ZERO, m.metal)
	_parked_collision(arena, PARCEL)
	var tray := _node(crate, "ParcelTray_anim", Vector3(0, 0.447, 0.28))
	arena["parcel_tray"] = tray
	Components.cradle(tray, m)
	for x: float in [-0.26, 0.26]:
		Kit.cylinder(tray, 0.034 * U, 0.29 * U, Vector3(x, -0.17, -0.07) * U, m.copper)
		Kit.cylinder(tray, 0.058 * U, 0.093 * U, Vector3(x, -0.251, -0.07) * U, m.dark)
	for x: float in [-0.68, 0.67]:
		var junction := _node(crate, "CradleJunction", Vector3(x, 0.40, -0.21))
		Components.mesh(junction, 3, m)
		Kit.tube(crate, Vector3(x, 0.402, -0.112) * U, Vector3(x, 0.402, 0.33) * U, 0.022 * U, m.copper)
	arena["parcel_sword"] = _node(tray, "ParcelWeapon_anim", Vector3(0, 0.077, 0))
	var light := OmniLight3D.new()
	light.position = Vector3(-0.36, 1.62, 0.5) * U
	light.light_color = Color("#daeaff")
	light.light_energy = 1.05
	light.omni_range = 5.0 * U
	crate.add_child(light)


static func _parked_collision(arena: Dictionary, at: Vector3) -> AABB:
	var bounds := AABB((at + BODY_CENTER - BODY_SIZE * 0.5) * U, BODY_SIZE * U)
	arena["solids"].append(bounds)
	return bounds


static func _build_crate(crate: Node3D, m: Dictionary, material: Material, access := false, composite := false) -> Node3D:
	_case(crate, Vector3(2.16, 0.73, 1.51), Vector3(0, 0.232, 0), material, access)
	_case(crate, Vector3(2.23, 0.16, 1.57), Vector3(0, -0.085, 0), m.dark)
	if access:
		_case(crate, Vector3(1.81, 0.054, 1.18), Vector3(0, 0.348, 0), m.rubber)
		Components.liner(crate, m)
	var lid := _node(crate, "ContainerLid_anim", Vector3(0, 0.635, -0.765))
	_case(lid, Vector3(2.22, 0.125, 1.55), Vector3(0, 0, 0.765), m.composite_trim if composite else m.metal)
	if access:
		Components.lid_liner(lid, m)
	_case(lid, Vector3(1.67, 0.022, 1.11), Vector3(0, 0.070, 0.765), material)
	for z: float in [0.19, 1.34]:
		_box(lid, Vector3(1.65, 0.03, 0.05), Vector3(0, 0.07, z), m.rack)
	for x: float in [-0.84, 0.84]:
		_box(lid, Vector3(0.17, 0.07, 0.07), Vector3(x, -0.005, 1.549), m.dark)
		_box(lid, Vector3(0.082, 0.027, 0.025), Vector3(x, -0.005, 1.590), m.gold)
	for front: float in [-1.0, 1.0]:
		if composite:
			_case(crate, Vector3(0.86, 0.19, 0.070), Vector3(0, 0.31, front * 0.758), m.composite_trim)
			_case(crate, Vector3(0.52, 0.09, 0.061), Vector3(0, 0.31, front * 0.789), m.rubber)
		else:
			_box(crate, Vector3(1.64, 0.37, 0.038), Vector3(0, 0.28, front * 0.765), m.dark)
			_box(crate, Vector3(0.34, 0.08, 0.025), Vector3(-0.43, 0.33, front * 0.794), m.amber)
			for i in 5:
				_box(crate, Vector3(0.028, 0.20, 0.02), Vector3(0.34 + i * 0.076, 0.28, front * 0.792), m.metal)
	thrusters(crate, m, true)
	return lid


static func thrusters(crate: Node3D, m: Dictionary, powered: bool) -> void:
	for x: float in [-0.69, 0.69]:
		for z: float in [-0.52, 0.52]:
			var at := Vector3(x, -0.155, z)
			Kit.cylinder(crate, 0.215 * U, 0.17 * U, at * U, m.dark)
			Kit.torus(crate, 0.151 * U, 0.018 * U, (at - Vector3.UP * 0.087) * U,
				m.cyan if powered else m.metal, 16)
			Kit.cylinder(crate, 0.10 * U, 0.021 * U,
				(at - Vector3.UP * 0.092) * U, m.ice if powered else m.rubber)


static func _case(parent: Node3D, size: Vector3, at: Vector3, material: Material, access := false) -> void:
	var h := size * U * 0.5
	# Shallow guards and straps need a narrower bevel than the main shell.
	var cut := minf(0.13 * U, minf(h.y * 0.56, minf(h.x, h.z) * 0.38))
	var upper := _profile(h.x - cut, h.z - cut, h.y, cut)
	var shoulder := _profile(h.x, h.z, h.y - cut, cut * 1.4)
	var waist := _profile(h.x, h.z, -h.y + cut, cut * 1.4)
	var lower := _profile(h.x - cut, h.z - cut, -h.y, cut)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ring_strip(surface, upper, shoulder)
	_ring_strip(surface, shoulder, waist)
	_ring_strip(surface, waist, lower)
	if access:
		var inner_top := _profile(h.x - 0.15 * U, h.z - 0.15 * U, h.y, 0.10 * U)
		var inner_floor := _profile(h.x - 0.17 * U, h.z - 0.17 * U, h.y - 0.20 * U, 0.11 * U)
		_ring_strip(surface, inner_top, upper)
		_ring_strip(surface, inner_floor, inner_top)
	else:
		for i in range(1, 7):
			_tri(surface, upper[0], upper[i], upper[i + 1])
	for i in range(1, 7):
		_tri(surface, lower[0], lower[i + 1], lower[i])
	surface.generate_normals()
	surface.index()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	mesh.material_override = material
	mesh.position = at * U
	parent.add_child(mesh)


static func _profile(x: float, z: float, y: float, cut: float) -> PackedVector3Array:
	return PackedVector3Array([Vector3(-x + cut, y, -z), Vector3(x - cut, y, -z),
		Vector3(x, y, -z + cut), Vector3(x, y, z - cut), Vector3(x - cut, y, z),
		Vector3(-x + cut, y, z), Vector3(-x, y, z - cut), Vector3(-x, y, -z + cut)])


static func _ring_strip(surface: SurfaceTool, top: PackedVector3Array, bottom: PackedVector3Array) -> void:
	for i in 8:
		var j := (i + 1) % 8
		_tri(surface, top[i], bottom[i], bottom[j])
		_tri(surface, top[i], bottom[j], top[j])


static func _tri(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v in [a, b, c]:
		surface.set_uv(Vector2(v.x + v.y, v.z + v.y))
		surface.add_vertex(v)


static func _crate_mesh(root: Node3D) -> ArrayMesh:
	var pieces := {}
	_collect(root, Transform3D.IDENTITY, pieces)
	var result := ArrayMesh.new()
	for material: Material in pieces:
		var surface: SurfaceTool = pieces[material]
		surface.set_material(material)
		surface.commit(result)
	return result


static func _collect(parent: Node3D, frame: Transform3D, pieces: Dictionary) -> void:
	for child: Node3D in parent.get_children():
		var pose := frame * child.transform
		if child is MeshInstance3D:
			var material: Material = child.material_override
			if not pieces.has(material):
				var surface := SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				pieces[material] = surface
			pieces[material].append_from(child.mesh, 0, pose)
		else:
			_collect(child, pose, pieces)


static func _instances(root: Node3D, model: ArrayMesh, poses: Array, label: String) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	batch.name = label
	var geometry := MultiMesh.new()
	geometry.resource_local_to_scene = true
	geometry.transform_format = MultiMesh.TRANSFORM_3D
	geometry.mesh = model
	geometry.instance_count = poses.size()
	_set_instance_poses(geometry, poses)
	if label == "CargoTraffic_anim":
		# Include the raised return legs, the box roofs and the clearance under the thrusters.
		geometry.custom_aabb = TRAFFIC_BOUNDS
	elif not poses.is_empty():
		var mesh_bounds := model.get_aabb()
		var bounds: AABB = poses[0] * mesh_bounds
		for i in range(1, poses.size()):
			bounds = bounds.merge(poses[i] * mesh_bounds)
		geometry.custom_aabb = bounds
	batch.multimesh = geometry
	root.add_child(batch)
	return batch


static func _set_instance_poses(geometry: MultiMesh, poses: Array) -> void:
	for i in poses.size():
		geometry.set_instance_transform(i, poses[i])


static func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return Kit.box(parent, size * U, at * U, mat, rot)


static func _node(parent: Node3D, label: String, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = at * U
	parent.add_child(node)
	return node
