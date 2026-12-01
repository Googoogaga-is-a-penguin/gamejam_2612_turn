extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const Components := preload("res://warehouse/src/arena/warehouse_components.gd")
const Freight := preload("res://warehouse/src/arena/warehouse_freight.gd")
const Debris := preload("res://core/death_field.gd")
const U := Freight.U
const LIFT := 0.98
const CABINET_DOOR := Vector3(1.60, 0.91, 0.072)
const CLOSED := Vector3(0.0, 0.0, 0.305)


static func build(root: Node3D, arena: Dictionary, m: Dictionary) -> void:
	arena["wall_cabinets"] = []
	_cabinet(root, arena, m, Vector3(-21.59, 1.26, -9.35), PI * 0.5, false)
	_cabinet(root, arena, m, Vector3(-21.59, 1.26, 5.37), PI * 0.5, true)
	_cabinet(root, arena, m, Vector3(21.59, 1.26, -4.47), -PI * 0.5, true)
	_cabinet(root, arena, m, Vector3(21.59, 1.26, 10.28), -PI * 0.5, false)
	var hint := Label3D.new()
	hint.name = "CabinetInteraction_anim"
	hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hint.modulate = Color("#e6e8ed")
	hint.outline_modulate = Color("#141620")
	hint.outline_size = 9
	hint.font_size = 40
	hint.pixel_size = 0.0065
	hint.hide()
	root.add_child(hint)
	arena["cabinet_hint"] = hint


static func _cabinet(root: Node3D, arena: Dictionary, m: Dictionary, at: Vector3,
		yaw: float, power: bool) -> void:
	var case_node := Node3D.new()
	case_node.position = at * U
	case_node.rotation.y = yaw
	root.add_child(case_node)
	_frame(case_node, arena, Vector3(1.80, 1.65, 0.15), Vector3(0, 0.14, -0.27), m.dark)
	_frame(case_node, arena, Vector3(1.83, 1.14, 0.74), Vector3(0, 1.06, 0.015), m.rack)
	_frame(case_node, arena, Vector3(1.81, 0.14, 0.60), Vector3(0, -0.53, -0.026), m.rack)
	for x: float in [-0.86, 0.86]:
		_frame(case_node, arena, Vector3(0.12, 0.96, 0.59), Vector3(x, 0, -0.026), m.metal)
	var front := Node3D.new()
	front.name = "CabinetShutter_anim"
	front.position = CLOSED * U
	case_node.add_child(front)
	_box(front, CABINET_DOOR, Vector3.ZERO, m.rack)
	for i in 6:
		_box(front, Vector3(1.52, 0.034, 0.018), Vector3(0, -0.34 + 0.134 * i, 0.043), m.dark)
	_box(front, Vector3(0.27, 0.047, 0.05), Vector3(0.59, -0.33, 0.05), m.metal)
	var panel := Vector3(0.96, -0.29, 0.31)
	_box(case_node, Vector3(0.23, 0.39, 0.17), panel, m.dark)
	_box(case_node, Vector3(0.112, 0.071, 0.015), panel + Vector3(0, 0.025, 0.091), m.amber if power else m.cyan)
	var grip := Marker3D.new()
	grip.position = (panel + Vector3(0, 0.085, 0.131)) * U
	case_node.add_child(grip)
	for i in 3:
		var x := -0.50 + i * 0.50
		if power:
			_box(case_node, Vector3(0.30, 0.62, 0.20), Vector3(x, -0.054, -0.055), m.metal)
			_box(case_node, Vector3(0.15, 0.28, 0.025), Vector3(x, -0.06, 0.056), m.amber)
			_box(case_node, Vector3(0.33, 0.068, 0.24), Vector3(x, 0.23, -0.051), m.dark)
		else:
			var pipe_at := Vector3(x, -0.06, -0.035)
			Kit.cylinder(case_node, 0.12 * U, 0.63 * U, pipe_at * U, m.metal)
			for y: float in [-0.23, -0.1, 0.03, 0.17]:
				Kit.torus(case_node, 0.119 * U, 0.017 * U, Vector3(x, y, -0.035) * U, m.cyan, 12)
			_box(case_node, Vector3(0.29, 0.09, 0.33), Vector3(x, 0.247, -0.023), m.dark)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 0.25, 0.18) * U
	light.light_color = Color("#ffc486") if power else Color("#73e4ff")
	light.light_energy = 0.68
	light.omni_range = 2.8 * U
	light.hide()
	case_node.add_child(light)

	var closed := _world_box(case_node, CABINET_DOOR, CLOSED)
	var index: int = arena["solids"].size()
	arena["solids"].append(closed)
	arena["dynamic_solid_indices"].append(index)
	# These fronts travel against the bulkhead, above the permanent collision at foot level.
	arena["freight_passive_nav"].append(index)
	arena["wall_cabinets"].append({"front": front, "control": grip, "lamp": light,
		"body": Freight.collider(root, closed, true).get_parent(),
		"closed": closed, "solid": index, "target": false, "travel": 0.0})


static func _frame(parent: Node3D, arena: Dictionary, size: Vector3, at: Vector3, mat: Material) -> void:
	_box(parent, size, at, mat)
	arena["solids"].append(_world_box(parent, size, at))


static func _world_box(parent: Node3D, size: Vector3, at: Vector3) -> AABB:
	return parent.transform * AABB((at - size * 0.5) * U, size * U)


static func _box(node: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	return Kit.box(node, size * U, at * U, mat)


static func move(cabinet: Dictionary, arena: Dictionary, geometry, fraction: float) -> bool:
	var visual: Node3D = cabinet["front"]
	var body: Node3D = cabinet["body"]
	var lamp: OmniLight3D = cabinet["lamp"]
	var index: int = cabinet["solid"]
	var old: AABB = arena["solids"][index]
	var closed: AABB = cabinet["closed"]
	var offset := Vector3.UP * LIFT * U * smoothstep(0.0, 1.0, fraction)
	var bounds := AABB(closed.position + offset, closed.size)
	cabinet["travel"] = fraction
	visual.position.y = offset.y
	body.position = bounds.get_center()
	lamp.visible = fraction > 0.44
	arena["solids"][index] = bounds
	return geometry.translate_box(old, bounds.position - old.position)


static func drop_carrier(root: Node3D, m: Dictionary, pose: Transform3D,
		velocity: Vector3, direction: Vector3) -> void:
	var body := RigidBody3D.new()
	body.name = "DisabledThrusterDeck"
	body.collision_layer = Debris.DEBRIS_LAYER
	body.collision_mask = Debris.WORLD_LAYER | Debris.DEBRIS_LAYER
	body.mass = 3.5
	body.continuous_cd = true
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 0.66
	body.physics_material_override.bounce = 0.06
	root.add_child(body)
	body.global_transform = pose
	_box(body, Vector3(2.14, 0.14, 1.49), Vector3(0, -0.055, 0), m.dark)
	for side: float in [-0.66, 0.66]:
		_box(body, Vector3(0.21, 0.09, 1.23), Vector3(side, 0.056, 0), m.alloy)
	Freight.thrusters(body, m, false)
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.14, 0.325, 1.49) * U
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3.DOWN * 0.105 * U
	body.add_child(collision)
	body.linear_velocity = velocity + direction * 0.71 * U
	body.angular_velocity = Vector3(direction.z, 0.36, -direction.x) * 1.25


static func spill(root: Node3D, models: Array, loadout: Array, pose: Transform3D, hit_at: Vector3,
		travel: Vector3, velocity: Vector3, source: PhysicsBody3D) -> void:
	for part: Dictionary in loadout:
		var kind: int = part["kind"]
		var model: Dictionary = models[kind]
		var body := RigidBody3D.new()
		body.name = Components.PART_NAMES[kind]
		body.collision_layer = Debris.DEBRIS_LAYER
		body.collision_mask = Debris.WORLD_LAYER | Debris.DEBRIS_LAYER
		body.mass = Components.MASSES[kind]
		body.continuous_cd = true
		var shell := kind <= Components.Part.LID
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.friction = 0.72 if shell else 0.46
		body.physics_material_override.bounce = 0.09 if shell else 0.20
		var art := MeshInstance3D.new()
		art.mesh = model["mesh"]
		body.add_child(art)
		var collision := CollisionShape3D.new()
		collision.shape = model["shape"]
		body.add_child(collision)
		root.add_child(body)
		var installed: Transform3D = part["pose"]
		body.global_transform = pose * installed
		body.add_collision_exception_with(source)
		body.linear_velocity = velocity
		var from_hit := body.global_position - hit_at
		var near := 1.0 - smoothstep(0.05, 1.75, from_hit.length() / U)
		var outward := (body.global_position - pose.origin).slide(Vector3.UP).normalized()
		var impulse := (travel * lerpf(0.24, 1.75, near)
			+ outward * lerpf(1.08, 1.87, near) + Vector3.UP * (1.03 if shell else 0.65)) * U
		body.apply_impulse(impulse * sqrt(body.mass), -from_hit.limit_length((0.28 if shell else 0.13) * U))
