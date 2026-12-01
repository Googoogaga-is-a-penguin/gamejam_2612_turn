extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const Freight := preload("res://warehouse/src/arena/warehouse_freight.gd")
const Fixtures := preload("res://warehouse/src/arena/warehouse_fixtures.gd")
const Wall := preload("res://warehouse/src/arena/warehouse_wall.gd")
const U := 1.0 / 0.547
const RAMP_START := Vector3(0, 0, -22)
const RAMP_CORNER := Vector3(0, 2, -33)
const RAMP_TURN := Vector3(4.2, 2, -36.3)
const RAMP_END := Vector3(16.8, 4.8, -36.3)
const GATE_CENTER := Vector3(0, 1.87, -16)
const GATE_SIZE := Vector3(7.6, 3.74, 0.34)
const GATE_TRAVEL := 3.91
const COMBAT_SPAWN := Vector3(-6.90, 0, 10.12)
const COMBAT_YAW := -0.275


static func build(origin := Vector3.ZERO) -> Dictionary:
	var root := Node3D.new()
	root.name = "Arena_black_market"
	root.position = origin
	var arena := {
		"node": root, "name_cn": "黑市", "hint": "",
		"bounds": AABB(Vector3(-24, 0, -42) * U, Vector3(48, 11, 62) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "solids": [], "platforms": [],
		"ramp_surfaces": [], "dynamic_solid_indices": [],
		"player_spawn": Transform3D(Basis(Vector3.UP, COMBAT_YAW), COMBAT_SPAWN * U),
		"anchors": [Vector3(0, 0, -8.2) * U, Vector3(-4, 0, -5) * U,
			Vector3(4, 0, 0) * U, Vector3(-4, 0, 8) * U, Vector3(4, 0, 10) * U],
	}
	var m := {
		"floor": Kit.std(Color("#333d45"), 0.57, 0.45),
		"wall": Kit.std(Color("#303a44"), 0.72, 0.28),
		"dark": Kit.std(Color("#202630"), 0.55, 0.72),
		"metal": Kit.std(Color("#606c72"), 0.47, 0.69),
		"rack": Kit.std(Color("#404c56"), 0.49, 0.71),
		"screen": Kit.std(Color("#142a35"), 0.28, 0.68),
		"gold": Kit.std(Color("#887257"), 0.48, 0.60),
		"rubber": Kit.std(Color("#161d25"), 0.91, 0.13),
		"cyan": Kit.emissive(Color("#68e1f0"), 1.26),
		"ice": Kit.emissive(Color("#cce9ff"), 1.62),
		"amber": Kit.emissive(Color("#ffc18a"), 1.22),
		"violet": Kit.emissive(Color("#ab98e1"), 1.18),
		"mauve": Kit.std(Color("#565162"), 0.54, 0.57),
		"alloy": Kit.std(Color("#4a5863"), 0.38, 0.81),
		"composite": Kit.std(Color("#929c89"), 0.78, 0.10, {"noise": 5.2, "grime": 0.21}),
		"composite_trim": Kit.std(Color("#546457"), 0.80, 0.12),
		"steel": Kit.std(Color("#a3adb2"), 0.35, 0.74),
		"copper": Kit.std(Color("#a87245"), 0.39, 0.80),
		"pcb": Kit.std(Color("#294a40"), 0.49, 0.27),
	}
	_environment(root)
	_shell(root, arena, m)
	Freight.build(root, arena, m)
	Fixtures.build(root, arena, m)
	Wall.build(root, arena, m)
	_dispatch_wall(root, m)
	_egress(root, arena, m)
	return arena


static func nav_spec(arena: Dictionary) -> Dictionary:
	var ignored: Array = []
	for index: int in arena["freight_passive_nav"]:
		ignored.append(arena["solids"][index])
	return {
		"ignore_box": ignored,
		"floor_polys": [_rect(-22, 22, -16, 18), _rect(-3.8, 3.8, -22.12, -15.88)],
		"regions": [
			{"poly": _rect(-4.2, 4.26, -39.6, -33), "y0": 2 * U, "id": "turn_landing"},
			{"poly": _rect(16.8, 21, -39.6, -33), "y0": 4.8 * U, "id": "top_landing"},
		],
		"lines": [_nav_ramp(RAMP_START, RAMP_CORNER, 8.4), _nav_ramp(RAMP_TURN, RAMP_END, 6.6)],
	}


static func support(at: Vector3) -> float:
	var p := at / U
	if p.x >= 4.2 and p.x <= 21.35 and p.z >= -39.9 and p.z <= -32.7:
		return lerpf(2.0, 4.8, clampf(inverse_lerp(RAMP_TURN.x, RAMP_END.x, p.x), 0.0, 1.0)) * U
	if absf(p.x) <= 4.45 and p.z <= -22 and p.z >= -39.9:
		return lerpf(0.0, 2.0, clampf(inverse_lerp(RAMP_START.z, RAMP_CORNER.z, p.z), 0.0, 1.0)) * U
	return 0.0


static func _rect(x0: float, x1: float, z0: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, z0) * U, Vector2(x1, z0) * U,
		Vector2(x1, z1) * U, Vector2(x0, z1) * U])


static func _nav_ramp(a: Vector3, b: Vector3, width: float) -> Dictionary:
	return {"a": Vector2(a.x, a.z) * U, "b": Vector2(b.x, b.z) * U,
		"y0": a.y * U, "y1": b.y * U, "width": width * U, "kind": "ramp"}


static func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return Kit.box(parent, size * U, at * U, mat, rot)


static func _solid(parent: Node3D, arena: Dictionary, size: Vector3, at: Vector3, mat: Material) -> void:
	_box(parent, size, at, mat)
	arena["solids"].append(AABB((at - size * 0.5) * U, size * U))


static func _node(parent: Node3D, name_text: String, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = name_text
	parent.add_child(node)
	node.position = at * U
	return node


static func _light(parent: Node3D, at: Vector3, tint: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	parent.add_child(light)
	light.position = at * U
	light.light_color = tint
	light.light_energy = energy
	light.omni_range = reach * U
	return light


static func _sign(parent: Node3D, caption: String, at: Vector3, tint: Color, size: float) -> void:
	var label := Label3D.new()
	label.text = caption
	label.font_size = 42
	label.pixel_size = size * U / 42.0
	label.modulate = tint
	label.outline_size = 0
	label.no_depth_test = false
	label.shaded = false
	parent.add_child(label)
	label.position = at * U


static func _environment(root: Node3D) -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#171f2b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a9bbcc")
	env.ambient_light_energy = 0.86
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.62
	env.glow_bloom = 0.12
	world.environment = env
	root.add_child(world)
	var fill := DirectionalLight3D.new()
	root.add_child(fill)
	fill.rotation_degrees = Vector3(-52, -33, 0)
	fill.light_color = Color("#d5e0ff")
	fill.light_energy = 0.24


static func _shell(root: Node3D, arena: Dictionary, m: Dictionary) -> void:
	_box(root, Vector3(44, 0.35, 34), Vector3(0, -0.175, 1), m.floor)
	_solid(root, arena, Vector3(44.8, 0.48, 35), Vector3(0, 7.95, 1), m.dark)
	for side: float in [-1.0, 1.0]:
		_solid(root, arena, Vector3(0.48, 7.8, 34.6), Vector3(side * 22.23, 3.9, 1), m.wall)
		_solid(root, arena, Vector3(18.4, 7.8, 0.56), Vector3(side * 13.0, 3.9, -16.0), m.wall)
		_box(root, Vector3(0.09, 0.18, 33.5), Vector3(side * 21.96, 2.35, 1), m.rack)
		for z: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
			_box(root, Vector3(0.43, 7.76, 0.62), Vector3(side * 21.80, 3.9, z), m.dark)
			_box(root, Vector3(0.22, 3.30, 4.75), Vector3(side * 21.9, 4.8, z + 2.5), m.rack)
			for offset: float in [0.0, 0.24, 0.48]:
				_box(root, Vector3(0.23, 0.07, 3.55), Vector3(side * 21.74, 4.15 + offset, z + 2.5), m.dark)
			_box(root, Vector3(0.12, 0.07, 2.35), Vector3(side * 21.7, 3.05, z + 2.5), m.cyan)
		_aisle_track(root, side, m)
	_solid(root, arena, Vector3(44.8, 7.8, 0.50), Vector3(0, 3.9, 18.25), m.wall)
	_solid(root, arena, Vector3(7.60, 4.0, 0.56), Vector3(0, 5.8, -16.0), m.wall)
	arena["service_ceiling"] = []
	for z: float in [-12.0, -5.0, 2.0, 9.0, 16.0]:
		_box(root, Vector3(44, 0.35, 0.54), Vector3(0, 7.55, z), m.rack)
		for x: float in [-13.0, 0.0, 13.0]:
			_box(root, Vector3(6.4, 0.23, 0.98), Vector3(x, 7.30, z), m.dark)
			var strips: Array = []
			for offset: float in [-0.21, 0.21]:
				strips.append(_box(root, Vector3(5.8, 0.045, 0.16), Vector3(x, 7.17, z + offset), m.ice))
			if z == 16.0:
				var work_light := _light(root, Vector3(x, 6.55, z), Color("#e3edff"), 0.45, 14.5)
				arena["service_ceiling"].append({"light": work_light, "strips": strips})
			else:
				_light(root, Vector3(x, 6.55, z), Color("#d1e2ff"), 1.22, 13.5)
	arena["gate_lamps"] = []
	for x: float in [-4.07, 4.07]:
		_box(root, Vector3(0.51, 4.45, 0.54), Vector3(x, 2.22, -15.63), m.rack)
		var socket := _node(root, "GateLamp_anim", Vector3(x, 1.85, -15.34))
		_box(socket, Vector3(0.16, 3.48, 0.08), Vector3.ZERO, m.dark)
		_box(socket, Vector3(0.11, 3.4, 0.05), Vector3(0, 0, 0.048), m.amber)
		var exit_lamp := _box(socket, Vector3(0.11, 3.4, 0.055), Vector3(0, 0, 0.077), m.cyan)
		exit_lamp.hide()
		arena["gate_lamps"].append(exit_lamp)
	_box(root, Vector3(9.0, 0.62, 0.62), Vector3(0, 4.27, -15.59), m.dark)
	_sign(root, "FREIGHT ACCESS", Vector3(0, 4.27, -15.24), Color("#bfcdd4"), 0.23)
	_light(root, Vector3(0, 3.75, -14.2), Color("#ffcda4"), 0.80, 10.5)
	var gate := _node(root, "FreightGate_anim", GATE_CENTER)
	_box(gate, GATE_SIZE, Vector3.ZERO, m.rack)
	for i in 6:
		_box(gate, Vector3(7.25, 0.07, 0.05), Vector3(0, -1.40 + i * 0.53, 0.19), m.dark)
	_box(gate, Vector3(7.25, 0.13, 0.055), Vector3(0, -1.60, 0.20), m.gold)
	arena["gate"] = gate
	arena["gate_solid"] = arena["solids"].size()
	arena["dynamic_solid_indices"].append(arena["gate_solid"])
	arena["solids"].append(AABB((GATE_CENTER - GATE_SIZE * 0.5) * U, GATE_SIZE * U))
	_body(gate, Vector3.ZERO, GATE_SIZE * U)


static func _aisle_track(root: Node3D, side: float, m: Dictionary) -> void:
	for z in range(-15, 18, 2):
		_box(root, Vector3(0.11, 0.013, 1.43), Vector3(side * 4.50, 0.012, z), m.gold)
		_box(root, Vector3(0.035, 0.013, 1.43), Vector3(side * 4.72, 0.012, z), m.rack)
	for z in range(-15, 18, 3):
		_box(root, Vector3(6.7, 0.013, 0.033), Vector3(side * 13.7, 0.008, z), m.dark)
		_box(root, Vector3(0.033, 0.013, 2.98), Vector3(side * 17.05, 0.008, z + 1.5), m.dark)
	for z in range(-14, 16, 4):
		for offset: float in [0.0, 0.22]:
			_box(root, Vector3(4.0, 0.014, 0.032), Vector3(side * 14.5, 0.009, z + offset), m.rack)


static func _dispatch_wall(root: Node3D, m: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		var console := _node(root, "FreightSorter", Vector3(9.7 * side, 2.73, -15.61))
		_box(console, Vector3(6.8, 2.75, 0.33), Vector3.ZERO, m.dark)
		_box(console, Vector3(6.56, 0.055, 0.064), Vector3(0, 1.25, 0.20), m.metal)
		_box(console, Vector3(4.9, 1.60, 0.05), Vector3(0, 0.02, 0.193), m.screen)
		_sign(console, "INTAKE GRID" if side < 0.0 else "PARCEL ROUTING",
			Vector3(0, 1.01, 0.208), Color("#cad8df"), 0.21)
		for col in 8:
			for row in 3:
				var at := Vector3(-1.94 + col * 0.55, -0.45 + row * 0.37, 0.225)
				var live := (row + col * 3) % 5 < 2
				_box(console, Vector3(0.425, 0.25, 0.018), at, m.rack)
				_box(console, Vector3(0.28, 0.035, 0.021), at + Vector3(0, 0.068, 0.014),
					(m.cyan if side < 0.0 else m.violet) if live else m.metal)
		for x: float in [-2.92, 2.92]:
			for row in 7:
				_box(console, Vector3(0.49, 0.042, 0.022), Vector3(x, -0.93 + row * 0.225, 0.18), m.rack)
		for x: float in [5.0, 14.5, 20.4]:
			_box(root, Vector3(0.30, 7.74, 0.48), Vector3(x * side, 3.87, -15.5), m.rack)
			_box(root, Vector3(0.07, 2.72, 0.03), Vector3(x * side, 4.78, -15.24), m.metal)


static func _egress(root: Node3D, arena: Dictionary, m: Dictionary) -> void:
	_box(root, Vector3(8.4, 0.32, 6.0), Vector3(0, -0.16, -19), m.floor)
	_landing(root, arena, Vector3(8.4, 0.36, 6.6), Vector3(0, 1.82, -36.3), m.rack)
	_landing(root, arena, Vector3(4.4, 0.36, 6.6), Vector3(19.0, 4.62, -36.3), m.rack)
	_ramp(root, arena, RAMP_START, RAMP_CORNER, 8.4, m)
	_ramp(root, arena, RAMP_TURN, RAMP_END, 6.6, m)
	_solid(root, arena, Vector3(0.40, 9.4, 24), Vector3(-4.4, 4.7, -28), m.wall)
	_solid(root, arena, Vector3(0.40, 9.4, 17), Vector3(4.4, 4.7, -24.5), m.wall)
	_solid(root, arena, Vector3(26.0, 9.4, 0.40), Vector3(8.4, 4.7, -39.8), m.wall)
	_solid(root, arena, Vector3(17.2, 9.4, 0.40), Vector3(12.8, 4.7, -32.8), m.wall)
	_solid(root, arena, Vector3(0.45, 9.4, 7.0), Vector3(21.2, 4.7, -36.3), m.wall)
	_solid(root, arena, Vector3(9, 0.35, 24), Vector3(0, 9.40, -28), m.dark)
	_solid(root, arena, Vector3(17.2, 0.35, 7.0), Vector3(12.95, 9.40, -36.3), m.dark)
	for z: float in [-18.5, -22.0, -26.0, -30.0, -34.0, -38.0]:
		var y := support(Vector3(0, 0, z) * U) / U
		_box(root, Vector3(0.13, 0.16, 1.55), Vector3(-4.14, y + 0.54, z), m.cyan)
		_light(root, Vector3(0, y + 3.25, z), Color("#badfff"), 1.07, 7.7)
		_box(root, Vector3(8.35, 0.25, 0.33), Vector3(0, 9.10, z), m.rack)
		_box(root, Vector3(1.90, 0.12, 0.48), Vector3(0, 8.94, z), m.dark)
		_box(root, Vector3(1.55, 0.037, 0.18), Vector3(0, 8.87, z), m.ice)
	for x: float in [7.2, 10.8, 14.4, 18.0]:
		var y := support(Vector3(x, 0, -36.3) * U) / U
		_box(root, Vector3(1.66, 0.13, 0.09), Vector3(x, y + 0.54, -39.54), m.cyan)
		_light(root, Vector3(x, y + 2.70, -36.3), Color("#d3ecff"), 1.10, 8.2)
		for wall_z: float in [-39.52, -33.08]:
			_box(root, Vector3(0.16, 9.18 - y, 0.15), Vector3(x, (9.18 + y) * 0.5, wall_z), m.rack)
		_box(root, Vector3(0.33, 0.25, 6.66), Vector3(x, 9.10, -36.3), m.rack)
		_box(root, Vector3(0.48, 0.12, 1.90), Vector3(x, 8.94, -36.3), m.dark)
		_box(root, Vector3(0.18, 0.037, 1.55), Vector3(x, 8.87, -36.3), m.ice)
	var exit_frame := _node(root, "RampEnd", Vector3(20.73, 4.8, -36.3))
	exit_frame.rotation.y = -PI * 0.5
	for x: float in [-2.60, 2.60]:
		_box(exit_frame, Vector3(0.28, 3.84, 0.22), Vector3(x, 1.92, 0), m.rack)
		_box(exit_frame, Vector3(0.08, 3.46, 0.04), Vector3(x, 1.92, 0.13), m.cyan)
	_box(exit_frame, Vector3(5.35, 0.27, 0.24), Vector3(0, 3.84, 0), m.rack)
	_box(exit_frame, Vector3(4.93, 2.97, 0.09), Vector3(0, 1.50, 0.05), m.dark)
	_sign(exit_frame, "SURFACE ACCESS", Vector3(0, 3.33, 0.11), Color("#a9e8fa"), 0.22)


static func _landing(root: Node3D, arena: Dictionary, size: Vector3, at: Vector3, mat: Material) -> void:
	_box(root, size, at, mat)
	# Landing floor shares the same support path as the sloped slabs.
	_register_surface(root, arena, Transform3D(Basis.IDENTITY, at * U), size * U)


static func _ramp(root: Node3D, arena: Dictionary, first: Vector3, last: Vector3, width: float, m: Dictionary) -> void:
	var slope := (last - first).normalized()
	var across := Vector3.UP.cross(slope).normalized()
	var up := slope.cross(across).normalized()
	var frame := Transform3D(Basis(across, up, slope), ((first + last) * 0.5 - up * 0.17) * U)
	var mesh := _box(root, Vector3(width, 0.34, first.distance_to(last)), Vector3.ZERO, m.floor)
	mesh.transform = frame
	_register_surface(root, arena, frame, Vector3(width, 0.34, first.distance_to(last)) * U)
	for side: float in [-1.0, 1.0]:
		var curb := _box(root, Vector3(0.19, 0.075, first.distance_to(last)), Vector3.ZERO, m.rack)
		curb.transform = Transform3D(frame.basis, ((first + last) * 0.5
			+ across * side * (width * 0.5 - 0.13) + up * 0.025) * U)
	for index in range(1, 10):
		var at := first.lerp(last, index / 10.0) + up * 0.012
		var seam := _box(root, Vector3(width - 0.4, 0.022, 0.045), Vector3.ZERO, m.rack)
		seam.transform = Transform3D(frame.basis, at * U)


static func _register_surface(root: Node3D, arena: Dictionary, frame: Transform3D, size: Vector3) -> void:
	arena["ramp_surfaces"].append({"transform": frame, "size": size})
	var stand := _node(root, "RampCollision", Vector3.ZERO)
	stand.transform = frame
	_body(stand, Vector3.ZERO, size)


static func _body(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	parent.add_child(body)
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
