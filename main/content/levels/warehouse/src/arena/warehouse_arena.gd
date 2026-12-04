extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const Freight := preload("res://warehouse/src/arena/warehouse_freight.gd")
const Fixtures := preload("res://warehouse/src/arena/warehouse_fixtures.gd")
const Wall := preload("res://warehouse/src/arena/warehouse_wall.gd")
const Street := preload("res://city_street/src/arena/street_arena.gd")
const Access := preload("res://city_street/src/arena/street_access.gd")
const U := 1.0 / 0.547
const RAMP_START := Vector3(0, 0, Access.MARKET_ORIGIN.z)
const RAMP_END := Access.MARKET_ORIGIN - Vector3(4.8, 0, 0)
const REVEAL_HEIGHT := 1.15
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
		"node": root, "name_cn": "地宫寻剑出", "hint": "",
		"bounds": AABB(Vector3(-24, 0, -47) * U, Vector3(66.2, 11, 67) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "solids": [], "platforms": [],
		"ramp_surfaces": [], "dynamic_solid_indices": [],
		"street_origin": Access.MARKET_ORIGIN * U, "compact_street_preview": true,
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
		"floor_polys": [_rect(-22, 22, -16, 18), _rect(-3.8, 0.15, -26.8, -20.16),
			_rect(-3.8, 3.8, -20.28, -15.88)],
		"regions": [
			{"poly": _rect(RAMP_END.x, Access.MARKET_ORIGIN.x + 2.0, -26.2, -20.8),
				"y0": RAMP_END.y * U, "id": "top_landing"},
		],
		"lines": [_nav_ramp(RAMP_START, RAMP_END, 6.6)],
	}


static func support(at: Vector3) -> float:
	var p := at / U
	var across := absf(p.z - RAMP_START.z)
	if p.x >= RAMP_END.x and p.x <= Access.MARKET_ORIGIN.x + Access.GROUND_END and across <= Access.APRON_HALF_WIDTH:
		return Access.MARKET_ORIGIN.y * U
	if p.x >= RAMP_START.x and p.x < RAMP_END.x and across <= 3.3:
		return RAMP_END.y * U * inverse_lerp(RAMP_START.x, RAMP_END.x, p.x)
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
	_box(root, Vector3(9.0, 0.62, 0.58), Vector3(0, 4.27, -15.58), m.dark)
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
	var turn_z := RAMP_START.z
	var ramp_length := RAMP_END.x
	_landing(root, arena, Vector3(8.4, 0.34, 4.3), Vector3(0, -0.17, -18.15), m.floor)
	_landing(root, arena, Vector3(4.2, 0.34, 6.6), Vector3(-2.1, -0.17, turn_z), m.floor)
	_ramp(root, arena, RAMP_START, RAMP_END, 6.6, m)
	_solid(root, arena, Vector3(0.40, 7.2, 11.25), Vector3(-4.4, 3.6, -21.55), m.wall)
	_solid(root, arena, Vector3(0.40, 7.2, 4.28), Vector3(4.4, 3.6, -18.06), m.wall)
	_solid(root, arena, Vector3(4.4 + ramp_length, 7.55, 0.40), Vector3((ramp_length - 4.4) * 0.5, 3.775, turn_z - 3.51), m.wall)
	_solid(root, arena, Vector3(ramp_length - 4.2, 7.55, 0.40), Vector3((ramp_length + 4.2) * 0.5, 3.775, turn_z + 3.51), m.wall)
	_solid(root, arena, Vector3(8.75, 0.34, 11.15), Vector3(0, 7.55, -21.6), m.dark)
	_solid(root, arena, Vector3(ramp_length - 4.30, 0.34, 7.0), Vector3((ramp_length + 4.36) * 0.5, 7.55, turn_z), m.dark)
	for z: float in [-18.3, -22.5, -25.9]:
		_box(root, Vector3(0.13, 0.16, 1.28), Vector3(-4.14, 0.54, z), m.cyan)
		_light(root, Vector3(0, 3.45, z), Color("#badfff"), 1.07, 7.7)
		_box(root, Vector3(1.62, 0.07, 0.21), Vector3(0, 7.32, z), m.ice)
	for x: float in [2.7, 5.55, 8.4]:
		var y := support(Vector3(x, 0, turn_z) * U) / U
		_box(root, Vector3(1.42, 0.11, 0.08), Vector3(x, y + 0.54, turn_z - 3.25), m.cyan)
		_light(root, Vector3(x, y + 2.52, turn_z), Color("#d3ecff"), 1.10, 8.2)
		_box(root, Vector3(0.30, 0.22, 6.75), Vector3(x, 7.25, turn_z), m.rack)
		_box(root, Vector3(0.18, 0.037, 1.50), Vector3(x, 7.10, turn_z), m.ice)
	var forecourt := Street.build_market_forecourt()
	var street_origin: Vector3 = arena.street_origin
	root.add_child(forecourt.node)
	forecourt.node.position = street_origin
	for box: AABB in forecourt.solids:
		if box == forecourt.apron:
			# A flat continuation of the slope, with the same support rules as the landing.
			arena.ramp_surfaces.append({"transform": Transform3D(Basis.IDENTITY, box.get_center() + street_origin), "size": box.size})
		else:
			arena.solids.append(AABB(box.position + street_origin, box.size))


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
