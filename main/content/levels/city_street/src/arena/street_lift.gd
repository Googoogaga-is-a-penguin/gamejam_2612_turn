extends RefCounted
## A through-car service lift. Its west doors open at street level and its east doors open on the roof.

const Set := preload("res://city_street/src/arena/street_set.gd")
const U := Set.U
const DOOR_X := 136.0
const STREET := Vector3(DOOR_X + 11.05, 0, 0)
const ROOF := Vector3(-14.1, 0, 2.05)
const CABIN_STOP := Vector3(-0.67, 0, 0)
const ROOF_STOP := Vector3(3.55, 0, 0)
const HALF_LENGTH := 2.02


static func build(a: Set, at: Vector3, exit_side: float) -> Dictionary:
	a.box("zinc", Vector3(4.15, 0.26, 5.24), at + Vector3(0, -0.124, 0), true)
	a.box("graphite", Vector3(4.25, 0.39, 5.33), at + Vector3(0, 3.39, 0), true)
	for side: float in [-1.0, 1.0]:
		a.box("alloy", Vector3(4.12, 3.25, 0.26), at + Vector3(0, 1.625, side * 2.48), true)
		for x: float in [-1.47, -0.50, 0.47, 1.44]:
			a.box("steel", Vector3(0.032, 2.9, 0.038), at + Vector3(x, 1.59, side * 2.336))
			a.box("cladding", Vector3(0.063, 2.88, 0.055), at + Vector3(x, 1.59, side * 2.639))
		for y: float in [0.19, 0.96]:
			a.box("edge", Vector3(3.81, 0.096, 0.14), at + Vector3(0.0, y, side * 2.285))
		for x: float in [-1.26, 0.0, 1.26]:
			a.box("warm", Vector3(0.48, 0.026, 0.16), at + Vector3(x, 3.178, side * 1.68))
	for x: float in [-1.75, 1.75]:
		a.box("yellow", Vector3(0.08, 0.012, 2.84), at + Vector3(x, 0.015, 0))
	var moving: Array[Dictionary] = []
	for face: float in [-1.0, 1.0]:
		var frame_x := face * HALF_LENGTH
		a.box("steel", Vector3(0.31, 0.60, 5.02), at + Vector3(frame_x, 2.96, 0), true)
		for side: float in [-1.0, 1.0]:
			a.box("graphite", Vector3(0.43, 2.70, 1.27), at + Vector3(frame_x, 1.35, side * 1.915), true)
			a.box("zinc", Vector3(0.47, 2.69, 0.115), at + Vector3(frame_x, 1.37, side * 1.31))
			a.box("cool", Vector3(0.065, 2.28, 0.06), at + Vector3(frame_x + face * 0.25, 1.28, side * 1.35))
			var leaf_at := at + Vector3(frame_x, 1.32, side * 0.64)
			var size := Vector3(0.156, 2.64, 1.28)
			if face == exit_side:
				var body := StaticBody3D.new()
				body.name = "LiftDoor"
				body.position = leaf_at * U
				body.collision_layer = 1
				body.collision_mask = 0
				a.root.add_child(body)
				a.add_shape(body, Vector3.ZERO, size * U)
				_leaf(a, Vector3.ZERO, size, body)
				var closed := AABB((leaf_at - size * 0.5) * U, size * U)
				moving.append({"body": body, "origin": body.position, "closed": closed, "index": a.solids.size(), "side": side})
				a.solids.append(closed)
			else:
				a.box("cladding", size, leaf_at, true)
				_leaf_trim(a, leaf_at, null)
		var panel_x := frame_x - face * 0.224
		a.box("steel", Vector3(0.135, 0.51, 0.64), at + Vector3(panel_x, 1.54, 1.68))
		a.box("cool", Vector3(0.061, 0.092, 0.12), at + Vector3(panel_x - face * 0.087, 1.44, 1.68))
		a.plaque(at + Vector3(frame_x + face * 0.245, 2.94, 0), face * PI * 0.5, "A-01   /   SERVICE LIFT", 2.8)
	var floor_label := Label3D.new()
	floor_label.name = "LiftFloorDisplay"
	floor_label.text = "RF" if exit_side > 0.0 else "01"
	floor_label.font_size = 56
	floor_label.pixel_size = 0.0045 * U
	floor_label.outline_size = 0
	floor_label.modulate = Color("aadcfa")
	floor_label.rotation.y = -PI * 0.5
	floor_label.position = (at + Vector3(1.705, 1.64, 1.68)) * U
	a.root.add_child(floor_label)
	a.light(at + Vector3(0.15, 2.95, 0), Color("ffe0aa"), 2.65, 6.3)
	return {"doors": moving, "indicator": floor_label}


static func _leaf(a: Set, at: Vector3, size: Vector3, host: Node3D) -> void:
	a.box("cladding", size, at, false, host)
	_leaf_trim(a, at, host)


static func _leaf_trim(a: Set, at: Vector3, host: Node3D) -> void:
	for face: float in [-1.0, 1.0]:
		for y: float in [-0.86, 0.82]:
			a.box("steel", Vector3(0.044, 0.21, 1.11), at + Vector3(face * 0.088, y, 0), false, host)


static func open(lift: Dictionary, solids: Array, geometry: RefCounted, amount: float) -> bool:
	var moved := false
	for leaf: Dictionary in lift.doors:
		var box: AABB = leaf.closed
		var displacement := Vector3(0, 0, 1.32 * U * amount * float(leaf.side))
		var previous: AABB = solids[leaf.index]
		box.position += displacement
		if previous.position.is_equal_approx(box.position):
			continue
		leaf.body.position = leaf.origin + displacement
		solids[leaf.index] = box
		geometry.translate_box(previous, box.position - previous.position, leaf.body.global_transform)
		moved = true
	return moved and (is_zero_approx(amount) or is_equal_approx(amount, 1.0))
