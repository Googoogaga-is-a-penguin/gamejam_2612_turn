extends RefCounted
## A through-car armored industrial freight lift.
## Its west doors open at street level and its east doors open on the roof.
## The street approach uses FLOOR_SIZE to end its paving at the cabin threshold.

const Set := preload("res://city_street/src/arena/street_set.gd")
const U := Set.U
const DOOR_X := 136.0
const STREET := Vector3(DOOR_X + 11.05, 0, 0)
const ROOF := Vector3(-14.1, 0, 2.05)
const CABIN_STOP := Vector3(-0.67, 0, 0)
const ROOF_STOP := Vector3(3.55, 0, 0)
const HALF_LENGTH := 2.02
const FLOOR_TOP := 0.032
const FLOOR_SIZE := Vector3(4.15, 0.254 + FLOOR_TOP, 5.24)


static func build(a: Set, at: Vector3, exit_side: float) -> Dictionary:
	# Clear the roof deck's inlaid seams with a single solid cabin floor.
	a.box("iron_armor", FLOOR_SIZE, at + Vector3(0, FLOOR_TOP - FLOOR_SIZE.y * 0.5, 0), true)
	a.box("graphite", Vector3(4.25, 0.39, 5.33), at + Vector3(0, 3.39, 0), true)

	# Heavy grated industrial ceiling frame + recessed warm/cool cabin luminaires (`solid = false`)
	for rx: float in [-1.35, 0.0, 1.35]:
		a.box("steel", Vector3(0.16, 0.09, 4.72), at + Vector3(rx, 3.16, 0.0))
	a.box("iron_armor", Vector3(2.85, 0.06, 1.45), at + Vector3(0.0, 3.18, 0.0))
	a.box("warm", Vector3(2.42, 0.03, 1.05), at + Vector3(0.0, 3.145, 0.0))

	for side: float in [-1.0, 1.0]:
		# Exact solid side walls preserved
		a.box("alloy", Vector3(4.12, 3.25, 0.26), at + Vector3(0, 1.625, side * 2.48), true)
		# Interior armored wall ribs, protective freight bumpers & vertical guide channels (`solid = false`)
		for x: float in [-1.47, -0.50, 0.47, 1.44]:
			a.box("iron_armor", Vector3(0.095, 2.96, 0.065), at + Vector3(x, 1.59, side * 2.325))
			a.box("cladding", Vector3(0.11, 2.92, 0.085), at + Vector3(x, 1.59, side * 2.645))
		for y: float in [0.22, 0.98, 2.18]:
			a.box("edge" if y < 2.0 else "steel", Vector3(3.86, 0.11, 0.14), at + Vector3(0.0, y, side * 2.285))
		a.box("yellow", Vector3(3.84, 0.055, 0.15), at + Vector3(0.0, 0.22, side * 2.248))
		for x: float in [-1.26, 0.0, 1.26]:
			a.box("warm", Vector3(0.56, 0.032, 0.18), at + Vector3(x, 3.175, side * 1.68))

	# Threshold safety strips & floor tread ribs (`solid = false`)
	for x: float in [-1.75, 1.75]:
		a.box("yellow", Vector3(0.11, 0.012, 2.86), at + Vector3(x, FLOOR_TOP + 0.008, 0))
	for z_rib: float in [-1.2, -0.4, 0.4, 1.2]:
		a.box("edge", Vector3(3.2, 0.008, 0.045), at + Vector3(0.0, FLOOR_TOP + 0.006, z_rib))

	var moving: Array[Dictionary] = []
	for face: float in [-1.0, 1.0]:
		var frame_x := face * HALF_LENGTH
		a.box("iron_armor", Vector3(0.31, 0.60, 5.02), at + Vector3(frame_x, 2.96, 0), true)
		# Hydraulic door header actuator bar
		a.line("edge", at + Vector3(frame_x + face * 0.19, 2.82, -1.65), at + Vector3(frame_x + face * 0.19, 2.82, 1.65), 0.045)
		for side: float in [-1.0, 1.0]:
			a.box("graphite", Vector3(0.43, 2.70, 1.27), at + Vector3(frame_x, 1.35, side * 1.915), true)
			a.box("zinc", Vector3(0.47, 2.69, 0.115), at + Vector3(frame_x, 1.37, side * 1.31))
			a.box("cool", Vector3(0.068, 2.28, 0.065), at + Vector3(frame_x + face * 0.25, 1.28, side * 1.35))
			a.box("furnace_amber", Vector3(0.06, 0.16, 0.12), at + Vector3(frame_x + face * 0.24, 2.52, side * 1.58))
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
				a.box("iron_armor", size, leaf_at, true)
				_leaf_trim(a, leaf_at, null, side)

		var panel_x := frame_x - face * 0.224
		a.box("iron_armor", Vector3(0.145, 0.66, 0.68), at + Vector3(panel_x, 1.54, 1.68))
		a.box("edge", Vector3(0.155, 0.045, 0.70), at + Vector3(panel_x, 1.86, 1.68))
		a.box("cool", Vector3(0.062, 0.095, 0.14), at + Vector3(panel_x - face * 0.087, 1.40, 1.56))
		a.box("furnace_amber", Vector3(0.062, 0.065, 0.09), at + Vector3(panel_x - face * 0.087, 1.40, 1.79))
		a.plaque(at + Vector3(frame_x + face * 0.245, 2.94, 0), face * PI * 0.5, "A-01   /   SERVICE LIFT", 2.8)

	var floor_label := Label3D.new()
	floor_label.name = "LiftFloorDisplay"
	floor_label.text = "RF" if exit_side > 0.0 else "01"
	floor_label.font_size = 56
	floor_label.pixel_size = 0.0045 * U
	floor_label.outline_size = 4
	floor_label.outline_modulate = Color(0.02, 0.04, 0.08, 0.9)
	floor_label.modulate = Color("aadcfa")
	floor_label.rotation.y = -PI * 0.5
	floor_label.position = (at + Vector3(1.705, 1.64, 1.68)) * U
	a.root.add_child(floor_label)

	a.light(at + Vector3(0.15, 2.95, 0), Color("ffd8a2"), 2.85, 6.8)
	return {"doors": moving, "indicator": floor_label}


static func _leaf(a: Set, at: Vector3, size: Vector3, host: Node3D) -> void:
	a.box("iron_armor", size, at, false, host)
	_leaf_trim(a, at, host, 0.0)


static func _leaf_trim(a: Set, at: Vector3, host: Node3D, side_hint: float) -> void:
	for face: float in [-1.0, 1.0]:
		for y: float in [-0.92, -0.32, 0.28, 0.86]:
			a.box("edge" if absf(y) > 0.5 else "steel", Vector3(0.046, 0.14, 1.14), at + Vector3(face * 0.086, y, 0), false, host)
		a.box("yellow", Vector3(0.048, 0.065, 1.14), at + Vector3(face * 0.088, -1.12, 0), false, host)
		# Narrow armored vision slit
		a.box("glass", Vector3(0.050, 0.42, 0.20), at + Vector3(face * 0.086, 0.56, -0.26 * (1.0 if is_zero_approx(side_hint) else side_hint)), false, host)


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
