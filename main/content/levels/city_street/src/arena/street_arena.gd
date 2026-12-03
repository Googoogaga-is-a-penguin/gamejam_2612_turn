extends RefCounted

const Set := preload("res://city_street/src/arena/street_set.gd")
const Access := preload("res://city_street/src/arena/street_access.gd")
const Architecture := preload("res://city_street/src/arena/street_architecture.gd")
const Props := preload("res://city_street/src/arena/street_props.gd")
const Lift := preload("res://city_street/src/arena/street_lift.gd")
const Kit := preload("res://src/arena/kit.gd")
const U := Set.U
const DOOR_X := Lift.DOOR_X
const EXIT_TRIGGER_X := DOOR_X - 7.0
const STREET_END_X := Lift.STREET.x + Lift.HALF_LENGTH + 1.0
# x0, x1, half width in metres. The same sections provide pavement and navigation.
const SECTIONS := [Vector3(Access.GROUND_END, 44.0, 10.8), Vector3(44, 76, 9.0),
	Vector3(76, 105, 7.8), Vector3(105, DOOR_X - 2.0, 10.3), Vector3(DOOR_X - 2.0, STREET_END_X, 3.0)]

var a := Set.new()
var fixtures: Array[Dictionary] = []


static func build(_origin := Vector3.ZERO) -> Dictionary:
	return new()._build()


static func build_market_forecourt() -> Dictionary:
	var street = new()
	street.a.root.name = "MarketSurfaceAccess"
	var apron := Access.build(street.a, false)
	street._surface()
	street._market_approach()
	Props.market(street.a)
	street._skyline()
	street._tower_facade()
	street.a.rain(Vector3(24, 12, 0), Vector3(19, 2.8, 12), 470)
	return {"node": street.a.root, "solids": street.a.solids, "apron": apron}


static func nav_spec(_arena: Dictionary) -> Dictionary:
	var floors := [Set.rect(-3.8, Access.GROUND_END + 0.2, -10.0, 10.0)]
	for span: Vector3 in SECTIONS:
		floors.append(Set.rect(span.x - 0.18, span.y + 0.18, -span.z + 0.23, span.z - 0.23))
	return {"floor_polys": floors, "walls_obstacles": false,
		"cover_obstacles": false, "solid_shrink": 0.0}


func _build() -> Dictionary:
	a.root.name = "Arena_city_street"
	a.environment()
	Access.build(a, true)
	_surface()
	_market_approach()
	_main_avenue()
	_checkpoint()
	Props.market(a)
	Props.avenue(a)
	Props.underpass(a)
	_skyline()
	var gate := _entry_building()
	var response_gate := _response_bay()
	var lift := Lift.build(a, Lift.STREET, -1.0)
	for span: Vector3 in [Vector3(23, 24, 10.5), Vector3(60, 16, 9), Vector3(120, 15, 10.3)]:
		a.rain(Vector3(span.x, 12, 0), Vector3(span.y, 2.8, span.z), 750)
	return {
		"node": a.root, "name_cn": "城市街道", "hint": "", "lift": lift, "compact_street": true,
		"bounds": AABB(Vector3(-4, 0, -10.8) * U, Vector3(STREET_END_X + 5.6, 25, 21.6) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "solids": a.solids,
		"player_spawn": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(Access.ENTRY_X, 0, 0) * U),
		"anchors": [Vector3(114, 0, 4.7) * U, Vector3(107, 0, -6.2) * U,
			Vector3(120, 0, -4.8) * U, Vector3(125, 0, 6.0) * U],
		"gate": gate.body, "gate_origin": gate.body.position, "gate_index": gate.index,
		"gate_closed": gate.closed, "response_gate": response_gate, "fixtures": fixtures,
	}


func _surface() -> void:
	for span: Vector3 in SECTIONS:
		var length := span.y - span.x
		var middle := (span.x + span.y) * 0.5
		a.box("road", Vector3(length, 0.42, span.z * 2.0), Vector3(middle, -0.21, 0), true)
		if span.x >= DOOR_X - 2.0:
			continue
		for side: float in [-1.0, 1.0]:
			if span.x > Access.GROUND_END:
				var boundary := (span.z - 0.15) * side
				a.box("graphite", Vector3(length, 0.58, 0.29), Vector3(middle, 0.29, boundary), true)
				for rail_y: float in [1.15, 2.17]:
					a.box("steel", Vector3(length, 0.12, 0.11), Vector3(middle, rail_y, boundary), true)
				for x in range(ceili(span.x) + 1, floori(span.y), 3):
					a.box("edge", Vector3(0.14, 1.68, 0.19), Vector3(x, 1.41, boundary))
			var sidewalk := (7.0 if span.x == Access.GROUND_END else span.z - 1.58) * side
			a.box("walk", Vector3(length, 0.18, 2.75), Vector3(middle, -0.082, sidewalk), true)
			a.box("edge", Vector3(length, 0.065, 0.12), Vector3(middle, 0.020, sidewalk - side * 1.34))
			for x in range(ceili(span.x) + 2, floori(span.y), 3):
				a.box("steel", Vector3(0.025, 0.012, 2.68), Vector3(x, 0.014, sidewalk))
			Kit.dashed_line(a.root, Vector2(span.x, side * 3.05) * U,
				Vector2(span.y, side * 3.05) * U, 0.105 * U, 1.7 * U, 2.1 * U, 0.018 * U, a.mats.line)
	for edge: Vector3 in [Vector3(44, 9.0, 10.8), Vector3(76, 7.8, 9.0),
			Vector3(105, 7.8, 10.3), Vector3(DOOR_X - 2.0, 3.0, 10.3)]:
		for side: float in [-1.0, 1.0]:
			var across := side * (edge.y + edge.z) * 0.5
			a.box("cladding", Vector3(0.38, 2.20, edge.z - edge.y + 0.12), Vector3(edge.x, 1.10, across), true)
			a.box("edge", Vector3(0.41, 0.12, edge.z - edge.y + 0.12), Vector3(edge.x, 2.17, across))
	for item: Vector3 in [Vector3(18, 3.8, -1.9), Vector3(37, 5.4, 5.2), Vector3(57, 6.4, -4),
			Vector3(71, 5.2, 3.7), Vector3(98, 6.3, 2.6), Vector3(112, 7.7, -2.8), Vector3(126, 6, 4)]:
		var patch := a.box("wet", Vector3(item.y, 0.008, 1.25 + item.y * 0.10), Vector3(item.x, 0.008, item.z))
		patch.rotation.y = sin(item.x) * 0.09


func _market_approach() -> void:
	for side: float in [-1.0, 1.0]:
		var guard_z := side * 10.57
		a.box("graphite", Vector3(35.6, 0.54, 0.37), Vector3(26.2, 0.27, guard_z), true)
		for y: float in [0.67, 1.33, 2.10]:
			a.box("steel", Vector3(35.6, 0.115, 0.15), Vector3(26.2, y, guard_z), true)
		for post in 15:
			var x_post := 8.45 + post * 2.46
			a.box("edge", Vector3(0.15, 1.66, 0.20), Vector3(x_post, 1.35, guard_z))
			for bar in range(1, 4):
				var x_bar := x_post + bar * 0.615
				if x_bar >= 44.0:
					break
				a.box("steel", Vector3(0.044, 1.54, 0.054), Vector3(x_bar, 1.34, guard_z))
		for block in 3:
			var x := 10.3 + block * 13.4 + (1.7 if side > 0 else 0.0)
			var depth := 7.9 + (block % 3) * 1.36
			var height := 12.85 + ((block * 3 + int(side + 1)) % 5) * 1.57
			var face := side * (10.4 + (block % 2) * 1.2)
			var style := Architecture.UTILITIES if block == 2 and side > 0 else Architecture.WORKSHOP
			Architecture.building(a, Vector2(x, face), Vector3(12.8 + block % 2 * 1.1, height, depth), side, style, 4 + block + int(side + 1))
			if block < 2:
				var infill := x + 6.7
				_lamp_post(infill, side * 8.92, side)
	_cabinet(Vector3(20, 0, -4.7), Vector3(3.2, 2.1, 1.6))
	_cabinet(Vector3(39, 0, 4.4), Vector3(2.8, 1.72, 1.7))
	a.box("yellow", Vector3(8.25, 0.34, 2.72), Vector3(18.28, 3.39, -7.45))
	a.box("steel", Vector3(6.4, 3.40, 0.52), Vector3(20.05, 1.69, -8.79), true)
	for x: float in [16.87, 23.23]:
		a.box("zinc", Vector3(0.22, 3.44, 2.43), Vector3(x, 1.72, -10.11), true)
	a.box("graphite", Vector3(6.5, 3.42, 0.26), Vector3(20.05, 1.71, -11.33), true)
	for n in 12:
		a.box("edge", Vector3(5.89, 0.046, 0.071), Vector3(20.05, 0.23 + n * 0.248, -8.51))
	a.plaque(Vector3(20.0, 3.14, -8.45), 0.0, "HARDWARE SERVICE", 4.80)
	a.light(Vector3(20, 3.18, -7.07), Color("ffd19e"), 2.85, 14)
	_fixture(Vector3(36, 1.20, -9.17), 0.0, "INTAKE FILTER", false)


func _main_avenue() -> void:
	for side: float in [-1.0, 1.0]:
		for block in 3:
			var x := 49.0 + block * 12.3 + (0.9 if side > 0 else 0.0)
			var face := side * (9.45 + 1.05 * (block % 2))
			Architecture.building(a, Vector2(x, face), Vector3(11.6,
				18.8 + 3.5 * ((block + int(side + 2)) % 4), 9.4), side, Architecture.OFFICES, block * 3 + int(side + 2))
		_lamp_post(46.0, side * 7.7, side)
		_lamp_post(72.6, side * 7.7, side)
	_transit_shelter()
	_wall_screen(Vector3(65.4, 10.8, 8.1), Vector2(3.2, 7.3), 12.2, Set.WANTED, 0.93)
	_wall_screen(Vector3(49.0, 10.3, -8.02), Vector2(7.2, 3.3), 11.0, Set.RETAIL, 0.98)
	_fixture(Vector3(63.5, 1.18, -7.87), 0.0, "SERVICE FEED", true)
	_maintenance_shuttle(Vector3(54.2, 0, 1.25))
	_cabinet(Vector3(70.4, 0, 5.45), Vector3(2.9, 1.64, 1.7))


func _transit_shelter() -> void:
	a.box("steel", Vector3(7.4, 3.36, 0.31), Vector3(59, 1.68, -7.65), true)
	for x: float in [55.55, 62.45]:
		a.box("alloy", Vector3(0.23, 3.43, 0.30), Vector3(x, 1.71, -5.78), true)
		a.line("edge", Vector3(x, 2.45, -5.78), Vector3(x, 3.26, -6.92), 0.09)
	for x: float in [56.52, 59.0, 61.48]:
		a.box("glass", Vector3(2.22, 1.79, 0.055), Vector3(x, 1.91, -7.46))
		a.box("edge", Vector3(0.061, 2.15, 0.075), Vector3(x - 1.12, 1.92, -7.43))
	a.box("steel", Vector3(7.68, 0.23, 2.30), Vector3(59, 3.36, -6.62), true)
	a.box("cool", Vector3(6.98, 0.04, 0.07), Vector3(59, 3.224, -5.56))
	a.box("alloy", Vector3(3.8, 0.13, 0.55), Vector3(59, 0.46, -7.13), true)
	for x: float in [57.6, 60.4]:
		a.box("steel", Vector3(0.13, 0.4, 0.43), Vector3(x, 0.20, -7.13), true)
	a.light(Vector3(59, 3.12, -5.6), Color("a6d8fe"), 1.52, 11)


func _maintenance_shuttle(at: Vector3) -> void:
	a.box("steel", Vector3(6.4, 0.62, 2.52), at + Vector3(0, 0.88, 0), true)
	a.box("cladding", Vector3(5.95, 0.52, 2.42), at + Vector3(0.13, 1.40, 0), true)
	a.box("glass", Vector3(2.14, 0.69, 2.24), at + Vector3(-1.42, 1.89, 0), true)
	a.box("edge", Vector3(2.13, 0.14, 2.23), at + Vector3(-1.43, 2.28, 0))
	for side: float in [-1.0, 1.0]:
		for x: float in [-2.03, 2.03]:
			a.box("steel", Vector3(1.41, 0.57, 0.47), at + Vector3(x, 0.44, side * 0.96), true)
			a.box("edge", Vector3(1.10, 0.16, 0.065), at + Vector3(x, 0.71, side * 1.22))
		a.box("warm", Vector3(0.048, 0.17, 0.29), at + Vector3(-3.24, 0.94, side * 0.82))
		a.box("warning", Vector3(0.043, 0.17, 0.29), at + Vector3(3.24, 0.94, side * 0.82))


func _checkpoint() -> void:
	for side: float in [-1.0, 1.0]:
		for x: float in [84.0, 98.5]:
			Architecture.building(a, Vector2(x, side * 8.08), Vector3(13.6, 16.8, 9.6),
				side, Architecture.UTILITIES, int(x))
		for x: float in [112.0, 126.0]:
			Architecture.building(a, Vector2(x, side * 10.55), Vector3(13.05, 19.2, 10.6),
				side, Architecture.OFFICES, int(x + side * 3.0))
		a.box("steel", Vector3(29, 0.46, 1.26), Vector3(90.5, 6.78, side * 6.95))
		a.box("edge", Vector3(28.6, 0.14, 0.16), Vector3(90.5, 6.49, side * 6.29))
		a.box("concrete", Vector3(0.82, 1.15, 2.74), Vector3(129.2, 0.575, side * 4.18), true)
		a.box("yellow", Vector3(0.86, 0.10, 2.79), Vector3(129.2, 0.86, side * 4.18))
	for x: float in [80.8, 89.8, 99.1]:
		var z := -1.68
		a.box("concrete", Vector3(1.52, 7.32, 1.48), Vector3(x, 3.66, z), true)
		a.box("cladding", Vector3(2.04, 0.58, 2.24), Vector3(x, 6.92, z))
		a.box("yellow", Vector3(1.56, 0.12, 1.52), Vector3(x, 1.08, z))
		a.light(Vector3(x, 5.75, z + 1.4), Color("b6dbff"), 1.66, 12.0)
	a.box("concrete", Vector3(29, 1.18, 17.1), Vector3(90.5, 7.91, 0), true)
	for x in range(77, 105, 4):
		a.box("steel", Vector3(0.35, 0.42, 16.0), Vector3(x, 7.21, 0))
	for z: float in [-4.9, 3.3]:
		a.box("steel", Vector3(26.6, 0.18, 0.51), Vector3(90.4, 6.93, z))
		a.box("cool", Vector3(25.6, 0.047, 0.108), Vector3(90.4, 6.82, z))
	a.box("steel", Vector3(0.76, 0.79, 5.03), Vector3(76.2, 7.13, 0), true)
	a.plaque(Vector3(75.79, 6.92, 0), -PI * 0.5, "TRANSIT  /  EAST RAMP", 4.3)
	_wall_screen(Vector3(121.5, 8.9, -9.0), Vector2(7.6, 3.8), 12.3, Set.CORPORATE, 1.07)
	_fixture(Vector3(98.4, 1.18, 6.4), PI, "TRAFFIC RELAY", true)


func _tower_facade() -> void:
	a.box("graphite", Vector3(32, 74.8, 38), Vector3(DOOR_X + 19.0, 42.6, 0), true)
	for floor_index in 17:
		var y := 8.0 + floor_index * 4.0
		a.box("alloy", Vector3(0.34, 0.22, 35), Vector3(DOOR_X + 2.83, y - 0.85, 0))
		for column in 8:
			var z := (column - 3.5) * 4.36
			var tint := "glass" if (floor_index * 5 + column * 9) % 8 > 2 else "office_cool"
			a.box(tint, Vector3(0.12, 2.16, 3.81), Vector3(DOOR_X + 2.96, y + 0.45, z))
	for z: float in [-15.8, -8.0, 0.0, 8.0, 15.8]:
		a.box("edge", Vector3(0.77, 63.6, 0.48), Vector3(DOOR_X + 2.72, 39.6, z))


func _entry_building() -> Dictionary:
	_tower_facade()
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(8.75, 12.1, 14.78), Vector3(DOOR_X + 1.7, 6.05, side * 10.83), true)
		a.box("cladding", Vector3(0.28, 4.71, 0.26), Vector3(DOOR_X - 0.15, 2.35, side * 2.55))
		a.box("cool", Vector3(0.075, 3.55, 0.085), Vector3(DOOR_X - 0.31, 1.98, side * 2.43))
		a.box("concrete", Vector3(12, 4.28, 0.70), Vector3(DOOR_X + 7.0, 2.14, side * 2.85), true)
		for dx: float in [3, 7, 11]:
			var x := DOOR_X + dx
			a.box("edge", Vector3(0.16, 3.45, 0.11), Vector3(x, 1.73, side * 2.46))
		for dx: float in [3.95, 6.15, 8.15]:
			var x := DOOR_X + dx
			a.box("cladding", Vector3(1.82, 2.82, 0.075), Vector3(x, 1.89, side * 2.464))
			a.box("edge", Vector3(1.83, 0.099, 0.092), Vector3(x, 3.28, side * 2.421))
			a.box("steel", Vector3(1.66, 1.08, 0.077), Vector3(x, 1.05, side * 2.414))
			for vent in 5:
				a.box("edge", Vector3(1.44, 0.041, 0.065), Vector3(x, 0.75 + vent * 0.13, side * 2.367))
		a.line("alloy", Vector3(DOOR_X + 1.0, 2.75, side * 2.37), Vector3(DOOR_X + 8.49, 2.75, side * 2.37), 0.09)
		a.line("alloy", Vector3(DOOR_X + 8.49, 2.75, side * 2.37), Vector3(DOOR_X + 8.82, 2.98, side * 2.24), 0.09)
		a.box("cool", Vector3(5.6, 0.048, 0.085), Vector3(DOOR_X + 5.55, 3.66, side * 2.384))
		a.box("line", Vector3(7.79, 0.017, 0.059), Vector3(DOOR_X + 4.61, 0.018, side * 1.75))
	for dx in range(1, 9):
		a.box("steel", Vector3(0.028, 0.012, 4.25), Vector3(DOOR_X + dx, 0.011, 0))
	a.box("steel", Vector3(5.4, 0.30, 6.25), Vector3(DOOR_X - 2.4, 4.80, 0), true)
	a.box("concrete", Vector3(13.7, 0.46, 5.1), Vector3(DOOR_X + 6.0, 4.43, 0), true)
	for dx: float in [-4.65, 4.0, 9.4]:
		var x := DOOR_X + dx
		var soffit := 4.65 if dx < 0.0 else 4.20
		a.box("steel", Vector3(0.53, 0.14, 2.22), Vector3(x, soffit - 0.067, 0))
		a.box("warm", Vector3(0.46, 0.035, 2.05), Vector3(x, soffit - 0.141, 0))
		a.light(Vector3(x, soffit - 0.33, 0), Color("ffd2a1"), 1.65, 9)
	a.box("cladding", Vector3(0.27, 0.55, 5.15), Vector3(DOOR_X - 0.38, 4.53, 0), true)
	a.plaque(Vector3(DOOR_X - 0.56, 4.31, 0), -PI * 0.5, "A-01   /   SERVICE ACCESS", 4.8)
	return _shutter("ServiceShutter", Vector3(DOOR_X, 0, 0), 4.03, 4.8, -1.0)


func _response_bay() -> Dictionary:
	for z: float in [-5.92, -10.02]:
		a.box("concrete", Vector3(12.8, 3.45, 0.27), Vector3(114.7, 1.725, z), true)
	a.box("alloy", Vector3(12.96, 0.33, 4.36), Vector3(114.7, 3.53, -7.97), true)
	a.box("concrete", Vector3(0.35, 3.45, 4.28), Vector3(108.3, 1.725, -7.97), true)
	for x: float in [109.55, 112.0, 114.45, 116.9, 119.35]:
		a.box("cladding", Vector3(2.25, 2.7, 0.10), Vector3(x, 1.46, -5.73))
		a.box("steel", Vector3(1.90, 0.73, 0.13), Vector3(x, 1.31, -5.65))
		for fin in 4:
			a.box("edge", Vector3(1.71, 0.045, 0.072), Vector3(x, 1.06 + fin * 0.14, -5.56))
	for z: float in [-9.8, -6.12]:
		a.box("alloy", Vector3(0.56, 3.38, 0.48), Vector3(121.13, 1.69, z), true)
		a.box("warning", Vector3(0.065, 0.83, 0.12), Vector3(121.44, 2.67, z))
	a.box("steel", Vector3(0.56, 0.47, 4.12), Vector3(121.13, 3.19, -7.96), true)
	a.light(Vector3(119.4, 2.63, -7.96), Color("ffae77"), 2.08, 5.8)
	return _shutter("ResponseShutter", Vector3(121.13, 0, -7.96), 2.96, 3.52, 1.0)


func _shutter(node_name: String, at: Vector3, height: float, width: float, face: float) -> Dictionary:
	var gate := StaticBody3D.new()
	gate.name = node_name
	gate.collision_layer = 1
	gate.collision_mask = 0
	a.root.add_child(gate)
	gate.position = (at + Vector3.UP * height * 0.5) * U
	var size := Vector3(0.22, height, width) * U
	a.add_shape(gate, Vector3.ZERO, size)
	a.box("cladding", Vector3(0.22, height, width), Vector3.ZERO, false, gate)
	for bar in 13:
		var y := (float(bar) / 13.0 - 0.46) * height
		a.box("edge", Vector3(0.033, 0.071, width - 0.18), Vector3(face * 0.135, y, 0), false, gate)
	var closed := AABB(gate.position - size * 0.5, size)
	a.solids.append(closed)
	return {"body": gate, "index": a.solids.size() - 1, "closed": closed}


func _lamp_post(x: float, z: float, side: float) -> void:
	a.box("steel", Vector3(0.22, 6.8, 0.22), Vector3(x, 3.4, z), true)
	a.box("cladding", Vector3(0.29, 0.21, 2.0), Vector3(x, 6.66, z - side * 0.86))
	a.box("cool", Vector3(0.23, 0.039, 1.22), Vector3(x, 6.53, z - side * 1.03))
	a.light(Vector3(x, 6.31, z - side * 1.05), Color("b8d8fe"), 2.15, 21.0)


func _wall_screen(at: Vector3, size: Vector2, wall_z: float, media: Texture2D, power: float) -> void:
	var side := signf(at.z)
	var span := wall_z - absf(at.z)
	for h: float in [-0.34, 0.34]:
		var rail := at + Vector3(0, size.y * h, side * span * 0.5)
		a.box("steel", Vector3(size.x * 0.75, 0.19, span), rail)
		for x: float in [-0.34, 0.34]:
			a.box("edge", Vector3(0.28, 0.48, 0.18), rail + Vector3(size.x * x, 0, side * span * 0.49))
	a.screen(at, size, PI if side > 0 else 0.0, media, power)


func _cabinet(at: Vector3, size: Vector3) -> void:
	a.box("cladding", size, at + Vector3.UP * size.y * 0.5, true)
	a.box("steel", Vector3(size.x + 0.08, 0.14, size.z + 0.10), at + Vector3.UP * 0.20)
	for side: float in [-1.0, 1.0]:
		var face := side * (size.z * 0.5 + 0.047)
		a.box("steel", Vector3(size.x - 0.40, 0.67, 0.075), at + Vector3(0, size.y * 0.69, face))
		for k in 5:
			a.box("edge", Vector3(size.x - 0.51, 0.027, 0.054),
				at + Vector3(0, size.y * 0.69 + k * 0.105 - 0.21, face + side * 0.048))
		a.box("warning", Vector3(0.17, 0.044, 0.047), at + Vector3(size.x * 0.39, size.y * 0.86, face))
		var end := side * (size.x * 0.5 + 0.019)
		a.box("steel", Vector3(0.075, size.y - 0.42, size.z - 0.21), at + Vector3(end, size.y * 0.55, 0))
		for bar in 4:
			a.box("edge", Vector3(0.060, 0.065, size.z * 0.62), at + Vector3(end + side * 0.046, size.y * 0.52 + bar * 0.16, 0))


func _fixture(at: Vector3, angle: float, caption: String, lights: bool) -> void:
	var rack := Node3D.new()
	a.root.add_child(rack)
	rack.position = at * U
	rack.rotation.y = angle
	a.box("steel", Vector3(1.44, 1.52, 0.27), at, true)
	a.box("cladding", Vector3(1.16, at.y - 0.75, 0.52), Vector3(at.x, (at.y - 0.75) * 0.5, at.z), true)
	for j in 4:
		a.box("edge", Vector3(0.23, 0.93, 0.16), Vector3(j * 0.29 - 0.43, -0.05, 0.18), false, rack)
		a.box("cool", Vector3(0.13, 0.085, 0.04), Vector3(j * 0.29 - 0.43, 0.13, 0.29), false, rack)
	var hatch := a.box("cladding", Vector3(1.33, 1.38, 0.13), Vector3(0, 0, 0.30), false, rack)
	a.box("edge", Vector3(0.10, 0.18, 0.07), Vector3(0.48, -0.21, 0.105), false, hatch)
	a.plaque(at + Vector3.UP * 0.99, angle, caption, 1.65)
	var marker := Label3D.new()
	marker.text = "F"
	marker.font_size = 58
	marker.pixel_size = 0.0045 * U
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position = Vector3(0.48, -0.23, 0.56) * U
	rack.add_child(marker)
	marker.hide()
	var lamp: OmniLight3D = null
	if lights:
		var mast := at + Basis(Vector3.UP, angle) * Vector3(0.64, 0, -0.14)
		a.box("steel", Vector3(0.18, at.y + 3.1, 0.19), Vector3(mast.x, (at.y + 3.1) * 0.5, mast.z), true)
		var lamp_point := at + Basis(Vector3.UP, angle) * Vector3(0, 3.1, 1.7)
		a.line("steel", Vector3(mast.x, lamp_point.y, mast.z), lamp_point, 0.11)
		a.box("cladding", Vector3(0.35, 0.26, 0.55), lamp_point)
		lamp = a.light(lamp_point + Vector3.DOWN * 0.34, Color("b4e2ff"), 2.5, 16.0)
		lamp.hide()
	fixtures.append({"hatch": hatch, "marker": marker, "lamp": lamp, "closed_y": hatch.position.y, "open": false})


func _skyline() -> void:
	for side: float in [-1.0, 1.0]:
		for i in 8:
			var x := 9.0 + i * 33.0
			var z := side * (52.0 + 19.0 * (i % 3))
			a.tower(x, z, 22.0 + (i % 4) * 3.6, 20.0, 34.0 + 7.3 * (i % 5), i + 5, false)
	for i in 7:
		var z := (i - 3.0) * 31.0
		var h := 41.0 + 14.6 * (i % 4)
		a.tower(291.0 + (i % 3) * 12.0, z, 23, 24.0, h, 19 + i, false)
	# The Aethel centre is visible down the avenue without being on the playable route.
	a.box("cladding", Vector3(46, 119, 33), Vector3(364, 59.5, -28))
	a.box("glass", Vector3(0.32, 89, 29), Vector3(340.84, 66, -28))
	for z: float in [-41.2, -32.9, -23.1, -14.8]:
		a.box("edge", Vector3(0.91, 112, 0.54), Vector3(340.50, 59.5, z))
		a.box("cool", Vector3(0.073, 31, 0.11), Vector3(340.01, 101, z))
	a.screen(Vector3(339.98, 104, -28), Vector2(22, 10.05), -PI * 0.5, Set.CORPORATE, 1.35)
	a.box("steel", Vector3(12, 13, 11), Vector3(361, 125, -28))
	a.box("edge", Vector3(1.1, 25, 1.1), Vector3(361, 141, -28))
	a.box("cool", Vector3(1.4, 0.75, 1.4), Vector3(361, 153.1, -28))
