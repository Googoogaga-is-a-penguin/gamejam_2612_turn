extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const U := 1.0 / 0.547
enum Part { CORNER, LID, CELL, BOARD, ROTOR, SENSOR, ACTUATOR, COOLER, CONNECTOR }

const PART_NAMES := ["ShellCorner", "LidShard", "PowerCell", "ControllerBoard", "CopperRotor",
	"OpticsModule", "HydraulicCartridge", "CoolingBlock", "CeramicCoupler"]
const MASSES := [0.55, 0.38, 0.86, 0.22, 0.94, 0.56, 1.08, 0.72, 0.36]


static func loadout(box_index: int) -> Array:
	var rear := Part.SENSOR if box_index % 3 != 1 else Part.CONNECTOR
	var front := Part.COOLER if box_index % 3 != 2 else Part.CONNECTOR
	return [
		_item(Part.CORNER, Vector3(-0.55, 0.66, 0.18)),
		_item(Part.LID, Vector3(0.52, 0.66, -0.14)),
		_item(Part.CELL, Vector3(-0.65, 0.28, -0.35), Vector3(0, 0, PI * 0.5)),
		_item(rear, Vector3(0.03, 0.27, -0.37), Vector3(0, 0.18, 0)),
		_item(Part.ROTOR, Vector3(0.65, 0.28, -0.36)),
		_item(Part.BOARD, Vector3(-0.66, 0.23, 0.28), Vector3(0, 0.12, 0)),
		_item(Part.ACTUATOR, Vector3(0.0, 0.27, 0.29), Vector3(0, -0.19, 0)),
		_item(front, Vector3(0.66, 0.27, 0.29), Vector3(0, 0.10, 0)),
	]


static func _item(kind: int, at: Vector3, rotation := Vector3.ZERO) -> Dictionary:
	return {"kind": kind, "pose": Transform3D(Basis.from_euler(rotation), at * U)}


static func mesh(parent: Node3D, index: int, m: Dictionary) -> void:
	match index:
		Part.CORNER, Part.LID:
			_plate(parent, index, m)
		Part.CELL:
			_cell(parent, m)
		Part.BOARD:
			_board(parent, m)
		Part.ROTOR:
			_rotor(parent, m)
		Part.SENSOR:
			_sensor(parent, m)
		Part.ACTUATOR:
			_actuator(parent, m)
		Part.COOLER:
			_cooler(parent, m)
		Part.CONNECTOR:
			_connector(parent, m)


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
	var corner := index == Part.CORNER
	var outline := PackedVector2Array([Vector2(-0.43, -0.18), Vector2(-0.30, -0.35),
		Vector2(0.42, -0.37), Vector2(0.31, -0.10), Vector2(0.45, 0.06),
		Vector2(0.26, 0.32), Vector2(-0.35, 0.37), Vector2(-0.43, 0.22)])
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in outline.size():
		var j := (i + 1) % outline.size()
		var a := Vector3(outline[i].x, 0.046, outline[i].y) * U
		var b := Vector3(outline[j].x, 0.046, outline[j].y) * U
		var down := Vector3.DOWN * 0.092 * U
		for vertex: Vector3 in [Vector3.UP * 0.046 * U, a, b, Vector3.DOWN * 0.046 * U, b + down, a + down,
				a, a + down, b + down, a, b + down, b]:
			mesh.set_uv(Vector2(vertex.x + vertex.y, vertex.z))
			mesh.add_vertex(vertex)
	mesh.generate_normals()
	var skin := MeshInstance3D.new()
	skin.mesh = mesh.commit()
	skin.material_override = m.composite if corner else m.composite_trim
	parent.add_child(skin)
	for z: float in [-0.14, 0.02, 0.18]:
		_box(parent, Vector3(0.54, 0.021, 0.045), Vector3(-0.03, 0.055, z), m.composite_trim if corner else m.rack)
	_box(parent, Vector3(0.068, 0.044, 0.47), Vector3(-0.29, -0.056, 0), m.dark)
	_box(parent, Vector3(0.12, 0.037, 0.21), Vector3(-0.32, 0.067, 0.079), m.rubber)
	for z: float in [-0.19, 0.19]:
		_bolt(parent, Vector3(-0.27, 0.060, z), m.steel)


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


static func _sensor(parent: Node3D, m: Dictionary) -> void:
	_box(parent, Vector3(0.32, 0.073, 0.31), Vector3(0, -0.092, 0), m.rack)
	Kit.cylinder(parent, 0.138 * U, 0.16 * U, Vector3(0, -0.01, 0) * U, m.alloy)
	Kit.cylinder(parent, 0.118 * U, 0.078 * U, Vector3(0, 0.082, 0) * U, m.dark)
	Kit.torus(parent, 0.098 * U, 0.011 * U, Vector3(0, 0.122, 0) * U, m.steel, 20)
	Kit.cylinder(parent, 0.078 * U, 0.014 * U, Vector3(0, 0.116, 0) * U, m.screen)
	Kit.torus(parent, 0.061 * U, 0.006 * U, Vector3(0, 0.124, 0) * U, m.violet, 18)
	Kit.cylinder(parent, 0.028 * U, 0.015 * U, Vector3(0, 0.121, 0) * U, m.cyan)
	for i in 8:
		var angle := TAU * i / 8.0
		var radial := Vector3(sin(angle), 0, cos(angle))
		_box(parent, Vector3(0.024, 0.107, 0.026), radial * 0.133, m.metal, Vector3(0, angle, 0))
	for x: float in [-0.113, 0.113]:
		for z: float in [-0.113, 0.113]:
			_bolt(parent, Vector3(x, -0.045, z), m.gold)


static func _actuator(parent: Node3D, m: Dictionary) -> void:
	var along := Vector3(0, 0, PI * 0.5)
	Kit.cylinder(parent, 0.105 * U, 0.32 * U, Vector3(-0.065, 0, 0) * U, m.alloy, along)
	Kit.cylinder(parent, 0.051 * U, 0.21 * U, Vector3(0.162, 0, 0) * U, m.steel, along)
	for x: float in [-0.22, 0.078]:
		Kit.cylinder(parent, 0.121 * U, 0.043 * U, Vector3(x, 0, 0) * U, m.rack, along)
		Kit.torus(parent, 0.105 * U, 0.013 * U, Vector3(x, 0, 0) * U, m.copper, 16).rotation.z = PI * 0.5
	_box(parent, Vector3(0.14, 0.031, 0.082), Vector3(-0.044, 0.103, 0), m.gold)
	Kit.torus(parent, 0.053 * U, 0.017 * U, Vector3(0.275, 0, 0) * U, m.steel, 16).rotation.x = PI * 0.5
	for x: float in [-0.169, 0.042]:
		_box(parent, Vector3(0.055, 0.074, 0.078), Vector3(x, -0.04, 0.099), m.dark)
		Kit.cylinder(parent, 0.027 * U, 0.053 * U, Vector3(x, -0.04, 0.146) * U,
			m.copper, Vector3(PI * 0.5, 0, 0))


static func _cooler(parent: Node3D, m: Dictionary) -> void:
	_box(parent, Vector3(0.43, 0.063, 0.34), Vector3(0, -0.071, 0), m.steel)
	_box(parent, Vector3(0.35, 0.087, 0.24), Vector3(0, -0.03, 0), m.copper)
	for i in 8:
		var x := -0.161 + 0.046 * i
		_box(parent, Vector3(0.017, 0.142, 0.26), Vector3(x, 0.052, 0), m.alloy)
	for x: float in [-0.183, 0.183]:
		for z: float in [-0.135, 0.135]:
			_bolt(parent, Vector3(x, -0.033, z), m.dark)
	for z: float in [-0.104, 0.104]:
		Kit.cylinder(parent, 0.024 * U, 0.37 * U, Vector3(0, 0.036, z) * U, m.copper,
			Vector3(0, 0, PI * 0.5))
	_box(parent, Vector3(0.10, 0.038, 0.024), Vector3(0, -0.061, 0.183), m.cyan)


static func _connector(parent: Node3D, m: Dictionary) -> void:
	_box(parent, Vector3(0.34, 0.127, 0.26), Vector3(0, -0.037, -0.018), m.rack)
	_box(parent, Vector3(0.27, 0.065, 0.21), Vector3(0, 0.052, -0.02), m.steel)
	_box(parent, Vector3(0.235, 0.087, 0.053), Vector3(0, -0.024, 0.118), m.dark)
	for i in 6:
		_box(parent, Vector3(0.017, 0.02, 0.081), Vector3(-0.091 + 0.036 * i, -0.008, 0.159), m.copper)
	for x: float in [-0.144, 0.144]:
		_box(parent, Vector3(0.049, 0.111, 0.13), Vector3(x, 0, 0.083), m.composite)
		_bolt(parent, Vector3(x, 0.063, 0.059), m.steel)
	_box(parent, Vector3(0.094, 0.016, 0.022), Vector3(0.081, 0.090, -0.023), m.amber)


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
