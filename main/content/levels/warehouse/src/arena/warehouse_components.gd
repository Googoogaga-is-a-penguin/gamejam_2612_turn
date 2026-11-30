extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const U := 1.0 / 0.547
const SIZES := [Vector3(0.72, 0.11, 0.46), Vector3(0.47, 0.16, 0.39),
	Vector3(0.34, 0.44, 0.33), Vector3(0.43, 0.105, 0.31), Vector3(0.31, 0.29, 0.27)]


static func payload(parent: Node3D, m: Dictionary) -> void:
	for i in range(2, 5):
		var pocket := Node3D.new()
		pocket.name = "Payload%d" % i
		pocket.position = [Vector3(-0.63, 0.329, 0.05), Vector3(0, 0.389, -0.05),
			Vector3(0.60, 0.382, 0.09)][i - 2] * U
		parent.add_child(pocket)
		mesh(pocket, i, m)


static func mesh(parent: Node3D, index: int, m: Dictionary) -> void:
	match index:
		0, 1:
			_plate(parent, index, m)
		2:
			_cell(parent, m)
		3:
			_board(parent, m)
		4:
			_rotor(parent, m)


static func cradle(parent: Node3D, m: Dictionary) -> void:
	_box(parent, Vector3(0.91, 0.047, 0.40), Vector3.ZERO, m.dark)
	for x: float in [-0.35, 0.35]:
		_box(parent, Vector3(0.15, 0.062, 0.34), Vector3(x, 0.024, 0), m.metal)
		for z: float in [-0.11, 0.11]:
			_bolt(parent, Vector3(x, 0.064, z), m.steel)
	for z: float in [-0.149, 0.149]:
		_box(parent, Vector3(0.67, 0.042, 0.051), Vector3(0, 0.025, z), m.rubber)
		_box(parent, Vector3(0.57, 0.009, 0.013), Vector3(0, 0.053, z), m.copper)
	for x: float in [-0.22, 0.22]:
		for z: float in [-0.075, 0.075]:
			_box(parent, Vector3(0.103, 0.042, 0.075), Vector3(x, 0.022, z), m.rack)
	_box(parent, Vector3(0.074, 0.018, 0.030), Vector3(0.39, 0.064, 0.005), m.cyan)


static func liner(parent: Node3D, m: Dictionary, ruined := false) -> void:
	var lip_y := 0.595 if not ruined else 0.268
	var floor_y := 0.373 if not ruined else 0.114
	for side: float in [-1.0, 1.0]:
		_box(parent, Vector3(1.91, 0.031, 0.036), Vector3(0, lip_y, 0.677 * side), m.rubber)
		_box(parent, Vector3(0.037, 0.030, 1.30), Vector3(0.99 * side, lip_y, 0), m.rubber)
		for i in 7:
			var x := -0.82 + i * 0.27
			_box(parent, Vector3(0.145, 0.045, 0.105), Vector3(x, floor_y, 0.502 * side), m.rack)
			_bolt(parent, Vector3(x, lip_y + 0.012, 0.72 * side), m.steel)
		for i in 5:
			var z := -0.50 + i * 0.25
			_box(parent, Vector3(0.098, 0.071, 0.143), Vector3(0.88 * side, floor_y, z), m.metal)
	for z: float in [-0.31, 0.31]:
		_box(parent, Vector3(1.61, 0.032, 0.068), Vector3(0, floor_y, z), m.steel)
		for i in 6:
			_box(parent, Vector3(0.034, 0.025, 0.079), Vector3(-0.66 + i * 0.26, floor_y + 0.017, z), m.dark)


static func lid_liner(lid: Node3D, m: Dictionary) -> void:
	_box(lid, Vector3(1.84, 0.017, 1.22), Vector3(0, -0.067, 0.76), m.rubber)
	for x: float in [-0.62, 0.0, 0.62]:
		_box(lid, Vector3(0.14, 0.046, 1.13), Vector3(x, -0.086, 0.77), m.rack)
	for z: float in [0.34, 1.20]:
		for x: float in [-0.70, 0.70]:
			_bolt(lid, Vector3(x, -0.104, z), m.steel)
	for x: float in [-0.73, 0.73]:
		Kit.cylinder(lid, 0.048 * U, 0.25 * U, Vector3(x, 0.004, 0.045) * U, m.metal,
			Vector3(0, 0, PI * 0.5))


static func _plate(parent: Node3D, index: int, m: Dictionary) -> void:
	var size: Vector3 = SIZES[index]
	_box(parent, size * Vector3(0.92, 0.43, 0.87), Vector3.ZERO, m.rack)
	for side: float in [-1.0, 1.0]:
		var edge := Vector3(size.x * 0.43 * side, 0.021, 0)
		_box(parent, Vector3(0.055, size.y * 0.86, size.z), edge, m.steel,
			Vector3(0, 0, side * 0.14))
	for i in 5:
		var z := (i - 2) * size.z * 0.14
		_box(parent, Vector3(size.x * 0.83, 0.019, 0.026), Vector3(0, 0.031, z), m.dark)
	_box(parent, Vector3(size.x * 0.78, 0.038, 0.07), Vector3(0, 0.034, size.z * 0.36), m.copper)
	for x: float in [-0.30, 0.30]:
		_bolt(parent, Vector3(x * size.x, 0.059, size.z * 0.36), m.steel)


static func _cell(parent: Node3D, m: Dictionary) -> void:
	Kit.cylinder(parent, 0.124 * U, 0.34 * U, Vector3.ZERO, m.gold)
	for y: float in [-0.171, -0.116, 0.105, 0.178]:
		Kit.cylinder(parent, 0.151 * U, 0.050 * U, Vector3(0, y, 0) * U, m.steel)
	for i in 6:
		var angle := TAU * i / 6.0
		var axis := Vector3(sin(angle), 0, cos(angle))
		_box(parent, Vector3(0.038, 0.237, 0.037), axis * 0.130, m.dark, Vector3(0, angle, 0))
		_box(parent, Vector3(0.026, 0.104, 0.015), axis * 0.151, m.cyan, Vector3(0, angle, 0))
	for x: float in [-0.048, 0.048]:
		Kit.cylinder(parent, 0.023 * U, 0.038 * U, Vector3(x, 0.219, 0) * U, m.copper)


static func _board(parent: Node3D, m: Dictionary) -> void:
	_box(parent, Vector3(0.43, 0.027, 0.31), Vector3.ZERO, m.pcb)
	_box(parent, Vector3(0.17, 0.037, 0.16), Vector3(0.026, 0.032, -0.012), m.dark)
	for i in 7:
		var x := -0.093 + i * 0.034
		_box(parent, Vector3(0.011, 0.007, 0.18), Vector3(x, 0.016, 0.024), m.copper)
		_box(parent, Vector3(0.010, 0.04, 0.034), Vector3(x, 0.025, 0.12), m.steel)
	for i in 5:
		var z := -0.101 + i * 0.044
		_box(parent, Vector3(0.045, 0.018, 0.021), Vector3(-0.151, 0.027, z), m.rack)
		_box(parent, Vector3(0.024, 0.027, 0.020), Vector3(0.164, 0.027, z), m.gold)
	for x: float in [-0.18, 0.18]:
		for z: float in [-0.13, 0.13]:
			_bolt(parent, Vector3(x, 0.023, z), m.steel)
	_box(parent, Vector3(0.036, 0.016, 0.029), Vector3(0.121, 0.029, -0.108), m.cyan)


static func _rotor(parent: Node3D, m: Dictionary) -> void:
	Kit.cylinder(parent, 0.122 * U, 0.207 * U, Vector3.ZERO, m.dark)
	for y: float in [-0.104, -0.052, 0.006, 0.060, 0.112]:
		Kit.torus(parent, 0.109 * U, 0.017 * U, Vector3(0, y, 0) * U, m.copper, 18)
	Kit.cylinder(parent, 0.151 * U, 0.022 * U, Vector3(0, 0.125, 0) * U, m.steel)
	Kit.cylinder(parent, 0.071 * U, 0.031 * U, Vector3(0, 0.149, 0) * U, m.cyan)
	for i in 4:
		var angle := i * PI * 0.5
		var axis := Vector3(sin(angle), 0, cos(angle))
		_box(parent, Vector3(0.045, 0.120, 0.087), axis * 0.13, m.rack, Vector3(0, angle, 0))
		_bolt(parent, axis * 0.115 + Vector3.UP * 0.143, m.dark)


static func _bolt(parent: Node3D, at: Vector3, mat: Material) -> void:
	var piece := CylinderMesh.new()
	piece.height = 0.014 * U
	piece.top_radius = 0.019 * U
	piece.bottom_radius = 0.019 * U
	piece.radial_segments = 6
	var mesh_node := MeshInstance3D.new()
	mesh_node.mesh = piece
	mesh_node.material_override = mat
	mesh_node.position = at * U
	parent.add_child(mesh_node)


static func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	Kit.box(parent, size * U, at * U, mat, rot)
