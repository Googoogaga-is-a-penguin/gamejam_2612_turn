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
	street._overhead_market_infrastructure()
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
	_surface(true)
	_market_approach()
	_main_avenue()
	_checkpoint()
	_overhead_market_infrastructure()
	_overhead_avenue_and_sector_infrastructure()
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
		"node": a.root, "name_cn": "雨陌突重围", "hint": "", "lift": lift, "compact_street": true,
		"bounds": AABB(Vector3(-4, 0, -10.8) * U, Vector3(STREET_END_X + 5.6, 25, 21.6) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "solids": a.solids,
		"player_spawn": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(Access.ENTRY_X, 0, 0) * U),
		"anchors": [Vector3(114, 0, 4.7) * U, Vector3(107, 0, -6.2) * U,
			Vector3(120, 0, -4.8) * U, Vector3(125, 0, 6.0) * U],
		"gate": gate.body, "gate_origin": gate.body.position, "gate_index": gate.index,
		"gate_closed": gate.closed, "response_gate": response_gate, "fixtures": fixtures, "fixture_buttons": true,
	}


func _surface(has_lift := false) -> void:
	for span: Vector3 in SECTIONS:
		var length := span.y - span.x
		var middle := (span.x + span.y) * 0.5
		if span.x >= DOOR_X - 2.0:
			if has_lift:
				_lift_approach_surface(span)
			else:
				_road_slice(span.x, span.y, -span.z, span.z, true)
			continue
		_road_slice(span.x, span.y, -span.z, span.z, true)
		for side: float in [-1.0, 1.0]:
			if span.x > Access.GROUND_END:
				var boundary := (span.z - 0.15) * side
				a.box("graphite", Vector3(length, 0.58, 0.29), Vector3(middle, 0.29, boundary), true)
				for rail_y: float in [1.15, 2.17]:
					a.box("iron_armor", Vector3(length, 0.12, 0.11), Vector3(middle, rail_y, boundary), true)
				for x in range(ceili(span.x) + 1, floori(span.y), 3):
					a.box("edge", Vector3(0.16, 1.68, 0.21), Vector3(x, 1.41, boundary))
			var sidewalk := (7.0 if span.x == Access.GROUND_END else span.z - 1.58) * side
			a.box("walk", Vector3(length, 0.18, 2.75), Vector3(middle, -0.082, sidewalk), true)
			a.box("edge", Vector3(length, 0.068, 0.13), Vector3(middle, 0.020, sidewalk - side * 1.34))
			# Subtle recessed subterranean furnace glow slit tucked under curb lip (`solid = false`)
			a.box("furnace_core", Vector3(length * 0.92, 0.024, 0.045), Vector3(middle, 0.012, sidewalk - side * 1.42))
			for x in range(ceili(span.x) + 2, floori(span.y), 3):
				a.box("steel", Vector3(0.028, 0.012, 2.68), Vector3(x, 0.014, sidewalk))
			Kit.dashed_line(a.root, Vector2(span.x, side * 3.05) * U,
				Vector2(span.y, side * 3.05) * U, 0.105 * U, 1.7 * U, 2.1 * U, 0.018 * U, a.mats.line)

	for edge: Vector3 in [Vector3(44, 9.0, 10.8), Vector3(76, 7.8, 9.0),
			Vector3(105, 7.8, 10.3), Vector3(DOOR_X - 2.0, 3.0, 10.3)]:
		for side: float in [-1.0, 1.0]:
			var across := side * (edge.y + edge.z) * 0.5
			a.box("iron_armor", Vector3(0.38, 2.20, edge.z - edge.y + 0.12), Vector3(edge.x, 1.10, across), true)
			a.box("edge", Vector3(0.42, 0.12, edge.z - edge.y + 0.14), Vector3(edge.x, 2.17, across))
			a.box("yellow", Vector3(0.40, 0.09, edge.z - edge.y + 0.08), Vector3(edge.x, 1.05, across))


func _lift_approach_surface(span: Vector3) -> void:
	var left := Lift.STREET.x - Lift.FLOOR_SIZE.x * 0.5
	var right := Lift.STREET.x + Lift.FLOOR_SIZE.x * 0.5
	var half_width := Lift.FLOOR_SIZE.z * 0.5
	# Keep continuous ground collision, but leave the visible cabin footprint to the lift.
	a.solid_box(Vector3(span.y - span.x, 0.42, span.z * 2.0), Vector3((span.x + span.y) * 0.5, -0.21, 0))
	_road_slice(span.x, left, -span.z, span.z)
	_road_slice(right, span.y, -span.z, span.z)
	_road_slice(left, right, -span.z, -half_width)
	_road_slice(left, right, half_width, span.z)


func _road_slice(x0: float, x1: float, z0: float, z1: float, solid := false) -> void:
	a.box("road", Vector3(x1 - x0, 0.42, z1 - z0), Vector3((x0 + x1) * 0.5, -0.21, (z0 + z1) * 0.5), solid)


func _market_approach() -> void:
	for side: float in [-1.0, 1.0]:
		var guard_z := side * 10.57
		a.box("graphite", Vector3(35.6, 0.54, 0.37), Vector3(26.2, 0.27, guard_z), true)
		for y: float in [0.67, 1.33, 2.10]:
			a.box("iron_armor", Vector3(35.6, 0.115, 0.15), Vector3(26.2, y, guard_z), true)
		for post in 15:
			var x_post := 8.45 + post * 2.46
			a.box("edge", Vector3(0.16, 1.66, 0.21), Vector3(x_post, 1.35, guard_z))
			for bar in range(1, 4):
				var x_bar := x_post + bar * 0.615
				if x_bar >= 44.0:
					break
				a.box("steel", Vector3(0.046, 1.54, 0.056), Vector3(x_bar, 1.34, guard_z))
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
				# Setback alley subterranean geothermal riser + rising warm furnace steam (`solid = false`, outside fence!)
				_alley_furnace_vent(infill + 0.9, side * 11.45, side)

	_cabinet(Vector3(20, 0, -4.7), Vector3(3.2, 2.1, 1.6))
	_cabinet(Vector3(39, 0, 4.4), Vector3(2.8, 1.72, 1.7))

	# Hardware Service Workshop Bay (`solid = true` preserved + armored roller shutter & furnace forge glow)
	a.box("yellow", Vector3(8.25, 0.34, 2.72), Vector3(18.28, 3.39, -7.45))
	a.box("iron_armor", Vector3(8.35, 0.12, 2.78), Vector3(18.28, 3.58, -7.45))
	a.box("iron_armor", Vector3(6.4, 3.40, 0.52), Vector3(20.05, 1.69, -8.79), true)
	for x: float in [16.87, 23.23]:
		a.box("zinc", Vector3(0.22, 3.44, 2.43), Vector3(x, 1.72, -10.11), true)
		a.tapered_pier("concrete_dark", Vector2(0.58, 0.64), Vector2(0.36, 0.42), 3.35, Vector3(x, 0.0, -8.78))
	a.box("graphite", Vector3(6.5, 3.42, 0.26), Vector3(20.05, 1.71, -11.33), true)
	for n in 12:
		a.box("edge" if n % 3 == 0 else "steel", Vector3(5.89, 0.054, 0.078), Vector3(20.05, 0.23 + n * 0.248, -8.50))
	a.box("furnace_amber", Vector3(5.4, 0.05, 0.10), Vector3(20.05, 3.19, -7.35))
	a.plaque(Vector3(20.0, 3.14, -8.38), 0.0, "HARDWARE SERVICE", 4.80)
	a.light(Vector3(20, 3.12, -7.02), Color("ff9e54"), 2.95, 14.5)

	# Market section wall billboard (`WANTED_WIDE`)
	_wall_screen(Vector3(25.2, 9.8, 10.1), Vector2(6.8, 3.4), 11.6, Set.WANTED_WIDE, 1.02)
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
		_alley_furnace_vent(55.2, side * 9.85, side)
	_transit_shelter()
	_wall_screen(Vector3(65.4, 10.8, 8.1), Vector2(3.4, 7.5), 10.5, Set.WANTED, 1.05)
	_wall_screen(Vector3(49.0, 10.3, -8.02), Vector2(7.4, 3.5), 9.45, Set.RETAIL, 1.04)
	_fixture(Vector3(63.5, 1.18, -7.87), 0.0, "SERVICE FEED", true)
	_maintenance_shuttle(Vector3(54.2, 0, 1.25))
	_cabinet(Vector3(70.4, 0, 5.45), Vector3(2.9, 1.64, 1.7))


func _overhead_market_infrastructure() -> void:
	# Longitudinal black-iron geothermal mains along market canyon cornices (`y = 8.75m`, `solid = false`)
	for side: float in [-1.0, 1.0]:
		a.flanged_pipe("iron_armor", "edge", Vector3(4.0, 8.75, side * 10.1), Vector3(43.5, 8.75, side * 10.1), 0.34, 5.5)
	# Heavy Geothermal Steam Pipe Truss Bridge spanning the Market Approach (`x = 26.8m, y = 9.6m >= 8.5m`)
	_geothermal_pipe_bridge(26.8, 9.6, 22.8, true)
	# Overhead sagging high-voltage catenary cables (`y >= 11.2m`)
	for cx: float in [16.5, 34.5]:
		Kit.cable(a.root, Vector3(cx, 12.2, -10.2) * U, Vector3(cx + 2.2, 12.5, 10.2) * U, 1.15 * U, 0.036 * U, a.mats.iron_armor, 10)


func _overhead_avenue_and_sector_infrastructure() -> void:
	# Longitudinal cornice steam mains along Main Avenue & Sector Forecourt (`y = 8.85m`, `solid = false`)
	for side: float in [-1.0, 1.0]:
		a.flanged_pipe("iron_armor", "edge", Vector3(44.5, 8.85, side * 8.85), Vector3(75.5, 8.85, side * 8.85), 0.32, 5.2)
		a.flanged_pipe("iron_armor", "edge", Vector3(105.5, 8.95, side * 9.95), Vector3(DOOR_X - 1.5, 8.95, side * 9.95), 0.34, 5.2)

	# 1) Sector-04 Brutalist Security Checkpoint Gantry at Section 1->2 choke (`x = 43.4m, clear y = 9.1m >= 8.5m`)
	_security_gantry(43.4, 9.1, 22.2, "SECTOR 04  /  FURNACE SECURITY", true)

	# 2) Giant Double-Deck Geothermal Pipe Bridge + Suspended Holo-Billboards at Main Avenue (`x = 61.6m, y = 11.0m`)
	_geothermal_pipe_bridge(61.6, 11.0, 20.6, true)
	for sx_br: float in [-2.6, 2.6]:
		a.box("iron_armor", Vector3(3.75, 0.18, 0.22), Vector3(61.6, 12.6, sx_br))
	a.screen(Vector3(59.82, 12.6, 0.0), Vector2(6.6, 2.8), -PI * 0.5, Set.MAXWELL, 1.08)
	a.screen(Vector3(63.38, 12.6, 0.0), Vector2(6.6, 2.8), PI * 0.5, Set.NEURO, 1.05)

	# 3) Sector A-01 High-Security Citadel Gantry & Steam Bridge before ServiceShutter (`x = 117.2m, clear y = 9.6m`)
	_security_gantry(117.2, 9.6, 21.8, "SECTOR A-01  /  RESTRICTED ACCESS", true)
	_geothermal_pipe_bridge(128.4, 10.8, 21.6, false)

	# Sagging catenary power cables across Main Avenue & Forecourt (`y >= 11.5m`)
	for cx: float in [51.5, 69.0, 110.5, 124.5]:
		var span_z := 8.9 if cx < 80.0 else 9.9
		Kit.cable(a.root, Vector3(cx, 12.8, -span_z) * U, Vector3(cx + 2.4, 13.1, span_z) * U, 1.20 * U, 0.036 * U, a.mats.iron_armor, 10)


func _geothermal_pipe_bridge(x_pos: float, y_clear: float, span_z: float, with_spotlight: bool) -> void:
	var hz := span_z * 0.5
	# Concrete wall corbels anchored outside roadway (`solid = false`)
	for side: float in [-1.0, 1.0]:
		a.tapered_pier("concrete_dark", Vector2(2.8, 1.4), Vector2(3.2, 2.8), 2.8,
			Vector3(x_pos, y_clear - 2.6, side * (hz + 0.5)), Vector2(0.0, -side * 0.55))

	# Warren black-iron truss box frame (`y >= y_clear`)
	var top_y := y_clear + 3.1
	for sx: float in [-1.35, 1.35]:
		a.line("iron_armor", Vector3(x_pos + sx, y_clear, -hz), Vector3(x_pos + sx, y_clear, hz), 0.14)
		a.line("iron_armor", Vector3(x_pos + sx, top_y, -hz), Vector3(x_pos + sx, top_y, hz), 0.14)
		var bays := 6
		for b in bays:
			var z0 := lerpf(-hz, hz, float(b) / float(bays))
			var z1 := lerpf(-hz, hz, float(b + 1) / float(bays))
			a.line("steel", Vector3(x_pos + sx, y_clear, z0), Vector3(x_pos + sx, top_y, z0), 0.09)
			if b % 2 == 0:
				a.line("edge", Vector3(x_pos + sx, y_clear, z0), Vector3(x_pos + sx, top_y, z1), 0.075)
			else:
				a.line("edge", Vector3(x_pos + sx, top_y, z0), Vector3(x_pos + sx, y_clear, z1), 0.075)
	for b in 7:
		var zb := lerpf(-hz, hz, float(b) / 6.0)
		a.box("iron_armor", Vector3(3.1, 0.18, 0.22), Vector3(x_pos, y_clear, zb))
		a.box("steel", Vector3(2.9, 0.14, 0.18), Vector3(x_pos, top_y, zb))

	# Twin Ø1.05m armored black-iron geothermal steam mains + upper alloy return pipes
	for px_off: float in [-0.68, 0.68]:
		a.flanged_pipe("iron_armor", "edge",
			Vector3(x_pos + px_off, y_clear + 0.88, -hz - 1.2),
			Vector3(x_pos + px_off, y_clear + 0.88, hz + 1.2), 0.48, 3.8)
		a.flanged_pipe("alloy", "iron_armor",
			Vector3(x_pos + px_off * 0.85, y_clear + 2.28, -hz - 1.0),
			Vector3(x_pos + px_off * 0.85, y_clear + 2.28, hz + 1.0), 0.26, 4.6)

	# Central pressure-relief furnace manifold + molten orange status slit + rising steam plume
	a.box("iron_armor", Vector3(2.4, 1.65, 2.2), Vector3(x_pos, y_clear + 1.55, 1.6))
	a.box("furnace_core", Vector3(0.14, 0.28, 1.55), Vector3(x_pos - 1.22, y_clear + 1.15, 1.6))
	a.box("crimson", Vector3(0.14, 0.16, span_z * 0.68), Vector3(x_pos - 1.42, y_clear + 0.14, 0.0))
	a.steam(Vector3(x_pos, top_y + 0.2, 1.6), Vector2(4.6, 6.8), Color(1.0, 0.56, 0.22), 0.27, x_pos * 0.21)

	if with_spotlight:
		a.spot(Vector3(x_pos, y_clear - 0.15, 0.0), Vector3(x_pos + 3.5, 0.0, 0.0),
			Color("ff8c42"), 4.2, y_clear + 16.0, 56.0, true)


func _security_gantry(x_pos: float, clear_h: float, span_z: float, caption: String, with_turret: bool) -> void:
	var pier_z := span_z * 0.5 + 0.65
	# Battered Neo-Brutalist concrete piers strictly outside the street guardrails (`solid = false`)
	for side: float in [-1.0, 1.0]:
		a.tapered_pier("concrete", Vector2(2.6, 2.4), Vector2(1.8, 1.7), clear_h + 2.2,
			Vector3(x_pos, 0.0, side * pier_z), Vector2(0.0, -side * 0.55))
		a.line("iron_armor", Vector3(x_pos, 6.4, side * (pier_z - side * 0.6)),
			Vector3(x_pos, clear_h - 0.1, side * (pier_z - side * 2.6)), 0.22)
		a.box("crimson", Vector3(0.18, 3.4, 0.16), Vector3(x_pos - 0.96, 4.8, side * (pier_z - side * 0.85)))

	# Heavy armored cross-beam & sensor ribs at `y = clear_h .. clear_h + 2.0m`
	var beam_y := clear_h + 1.05
	a.box("iron_armor", Vector3(2.35, 1.95, span_z + 2.4), Vector3(x_pos, beam_y, 0.0))
	for r_i in 7:
		var rz := lerpf(-span_z * 0.44, span_z * 0.44, float(r_i) / 6.0)
		a.box("edge", Vector3(2.58, 2.12, 0.22), Vector3(x_pos, beam_y, rz))
	a.box("crimson", Vector3(0.14, 0.14, span_z * 0.78), Vector3(x_pos - 1.22, clear_h + 0.14, 0.0))
	a.box("cool", Vector3(0.12, 0.10, span_z * 0.64), Vector3(x_pos + 1.22, clear_h + 0.14, 0.0))
	a.plaque(Vector3(x_pos - 1.24, beam_y + 0.12, 0.0), -PI * 0.5, caption, 5.6)

	if with_turret:
		for tz: float in [-4.2, 4.2]:
			a.cyl_base("alloy", 0.68, 0.52, 0.88, Vector3(x_pos, clear_h + 2.02, tz), 12)
			a.cyl_base("iron_armor", 0.50, 0.18, 0.55, Vector3(x_pos, clear_h + 2.90, tz), 12)
			a.box("crimson", Vector3(0.24, 0.14, 0.24), Vector3(x_pos - 0.52, clear_h + 2.45, tz))
		a.spot(Vector3(x_pos - 0.6, clear_h - 0.08, 0.0), Vector3(x_pos - 5.5, 0.0, 0.0),
			Color("7cc8ff"), 4.6, clear_h + 17.0, 54.0, true)


func _alley_furnace_vent(x: float, z: float, side: float) -> void:
	# Curbside / setback geothermal valve riser + furnace glow + rising warm steam (`solid = false`)
	a.cyl_base("iron_armor", 0.36, 0.30, 2.05, Vector3(x, 0.0, z), 12)
	a.ring("edge", 0.40, 0.065, Vector3(x, 1.68, z), Vector3.ZERO, 16)
	a.box("furnace_core", Vector3(0.28, 0.28, 0.12), Vector3(x, 1.28, z - side * 0.32))
	a.steam(Vector3(x, 2.05, z), Vector2(3.6, 5.8), Color(1.0, 0.54, 0.20), 0.26, x * 0.37 + z)


func _transit_shelter() -> void:
	a.box("iron_armor", Vector3(7.4, 3.36, 0.31), Vector3(59, 1.68, -7.65), true)
	for x: float in [55.55, 62.45]:
		a.box("alloy", Vector3(0.23, 3.43, 0.30), Vector3(x, 1.71, -5.78), true)
		a.line("edge", Vector3(x, 2.45, -5.78), Vector3(x, 3.26, -6.92), 0.09)
	for x: float in [56.52, 59.0, 61.48]:
		a.box("glass", Vector3(2.22, 1.79, 0.055), Vector3(x, 1.91, -7.46))
		a.box("edge", Vector3(0.068, 2.15, 0.082), Vector3(x - 1.12, 1.92, -7.43))
	a.box("iron_armor", Vector3(7.68, 0.23, 2.30), Vector3(59, 3.36, -6.62), true)
	a.box("edge", Vector3(7.74, 0.07, 2.36), Vector3(59, 3.49, -6.62))
	a.box("cool", Vector3(6.98, 0.045, 0.08), Vector3(59, 3.224, -5.56))
	a.box("alloy", Vector3(3.8, 0.13, 0.55), Vector3(59, 0.46, -7.13), true)
	for x: float in [57.6, 60.4]:
		a.box("iron_armor", Vector3(0.13, 0.4, 0.43), Vector3(x, 0.20, -7.13), true)
	a.light(Vector3(59, 3.10, -5.6), Color("8cd0ff"), 1.85, 11.5)


func _maintenance_shuttle(at: Vector3) -> void:
	# Exact solid vehicle hull preserved + armored APC / heavy cargo truck detailing (`solid = false`)
	a.box("iron_armor", Vector3(6.4, 0.62, 2.52), at + Vector3(0, 0.88, 0), true)
	a.box("cladding", Vector3(5.95, 0.52, 2.42), at + Vector3(0.13, 1.40, 0), true)
	a.box("glass", Vector3(2.14, 0.69, 2.24), at + Vector3(-1.42, 1.89, 0), true)
	a.box("edge", Vector3(2.16, 0.15, 2.26), at + Vector3(-1.43, 2.28, 0))
	# Rear armored cargo canopy ribs + rooftop warning lightbar + front bullbar
	a.box("iron_armor", Vector3(3.35, 0.58, 2.32), at + Vector3(1.38, 1.92, 0.0))
	for rib_x: float in [0.1, 1.38, 2.65]:
		a.box("edge", Vector3(0.11, 0.62, 2.38), at + Vector3(rib_x, 1.93, 0.0))
	a.box("crimson", Vector3(0.28, 0.11, 1.32), at + Vector3(-1.10, 2.39, 0.0))
	a.box("yellow", Vector3(6.44, 0.08, 2.55), at + Vector3(0.0, 0.62, 0.0))
	for side: float in [-1.0, 1.0]:
		for x: float in [-2.03, 2.03]:
			a.box("iron_armor", Vector3(1.41, 0.57, 0.47), at + Vector3(x, 0.44, side * 0.96), true)
			a.box("edge", Vector3(1.12, 0.17, 0.075), at + Vector3(x, 0.71, side * 1.22))
			a.cyl_base("alloy", 0.24, 0.24, 0.06, at + Vector3(x, 0.40, side * 1.20), 12, Vector3(PI * 0.5, 0.0, 0.0))
		a.box("warm", Vector3(0.06, 0.19, 0.34), at + Vector3(-3.24, 0.94, side * 0.82))
		a.box("crimson", Vector3(0.055, 0.19, 0.34), at + Vector3(3.24, 0.94, side * 0.82))


func _checkpoint() -> void:
	for side: float in [-1.0, 1.0]:
		for x: float in [84.0, 98.5]:
			Architecture.building(a, Vector2(x, side * 8.08), Vector3(13.6, 16.8, 9.6),
				side, Architecture.UTILITIES, int(x))
		for x: float in [112.0, 126.0]:
			Architecture.building(a, Vector2(x, side * 10.55), Vector3(13.05, 19.2, 10.6),
				side, Architecture.OFFICES, int(x + side * 3.0))
		a.box("iron_armor", Vector3(29, 0.46, 1.26), Vector3(90.5, 6.78, side * 6.95))
		a.box("edge", Vector3(28.6, 0.14, 0.16), Vector3(90.5, 6.49, side * 6.29))
		# Underslung geothermal steam conduit under checkpoint viaduct edge
		a.flanged_pipe("zinc", "edge", Vector3(76.4, 6.32, side * 6.85), Vector3(104.6, 6.32, side * 6.85), 0.24, 4.4)
		# Blast chicane barricades before ServiceShutter (`solid = true` preserved!)
		a.box("concrete", Vector3(0.82, 1.15, 2.74), Vector3(129.2, 0.575, side * 4.18), true)
		a.box("iron_armor", Vector3(0.88, 0.16, 2.80), Vector3(129.2, 1.16, side * 4.18))
		a.box("yellow", Vector3(0.86, 0.10, 2.79), Vector3(129.2, 0.86, side * 4.18))
		a.box("crimson", Vector3(0.90, 0.07, 0.48), Vector3(129.2, 1.02, side * 3.02))

	for x: float in [80.8, 89.8, 99.1]:
		var z := -1.68
		a.box("concrete", Vector3(1.52, 7.32, 1.48), Vector3(x, 3.66, z), true)
		a.box("iron_armor", Vector3(2.08, 0.62, 2.28), Vector3(x, 6.92, z))
		a.box("iron_armor", Vector3(1.66, 0.36, 1.62), Vector3(x, 0.18, z))
		a.box("yellow", Vector3(1.58, 0.13, 1.54), Vector3(x, 1.08, z))
		a.light(Vector3(x, 5.75, z + 1.45), Color("94ceff"), 1.95, 12.5)

	# Elevated concrete & black-iron armored viaduct (`solid = true` preserved!)
	a.box("concrete", Vector3(29, 1.18, 17.1), Vector3(90.5, 7.91, 0), true)
	for face_x: float in [76.0, 105.0]:
		a.box("iron_armor", Vector3(0.32, 1.48, 17.2), Vector3(face_x, 8.25, 0.0))
		a.box("crimson", Vector3(0.38, 0.12, 15.8), Vector3(face_x, 8.88, 0.0))
	for x in range(77, 105, 4):
		a.box("iron_armor", Vector3(0.38, 0.44, 16.0), Vector3(x, 7.21, 0))
	for z: float in [-4.9, 3.3]:
		a.box("steel", Vector3(26.6, 0.18, 0.51), Vector3(90.4, 6.93, z))
		a.box("cool" if z < 0.0 else "furnace_amber", Vector3(25.6, 0.052, 0.115), Vector3(90.4, 6.82, z))
	a.box("iron_armor", Vector3(0.76, 0.79, 5.03), Vector3(76.2, 7.13, 0), true)
	a.plaque(Vector3(75.76, 6.92, 0), -PI * 0.5, "TRANSIT  /  EAST RAMP", 4.3)
	_wall_screen(Vector3(121.5, 8.9, -9.0), Vector2(7.8, 3.9), 10.55, Set.CORPORATE, 1.12)
	_wall_screen(Vector3(113.0, 10.6, 9.2), Vector2(3.5, 7.4), 10.55, Set.WANTED, 1.06)
	_fixture(Vector3(98.4, 1.18, 6.4), PI, "TRAFFIC RELAY", true)


func _tower_facade() -> void:
	# Exact solid Sector A-01 Citadel Tower core preserved
	a.box("v4_monolith", Vector3(32, 74.8, 38), Vector3(DOOR_X + 19.0, 42.6, 0), true)

	# Monumental Neo-Brutalist corner & central concrete buttress ribs + horizontal armor collars (`solid = false`)
	for side_s: float in [-1.0, 1.0]:
		a.tapered_pier("concrete_dark", Vector2(4.2, 4.6), Vector2(2.2, 2.4), 56.0,
			Vector3(DOOR_X + 3.4, 0.0, side_s * 17.8), Vector2(1.2, -side_s * 1.2))
	for floor_index in 17:
		var y := 8.0 + floor_index * 4.0
		a.box("iron_armor" if floor_index % 4 == 0 else "alloy", Vector3(0.46, 0.28, 36.2), Vector3(DOOR_X + 2.82, y - 0.85, 0))
		for column in 8:
			var z := (column - 3.5) * 4.36
			var sel := (floor_index * 5 + column * 9) % 11
			var tint := "glass" if sel > 3 else ("office_cool" if sel < 2 else "furnace_amber")
			a.box(tint, Vector3(0.12, 2.18, 3.80), Vector3(DOOR_X + 2.95, y + 0.45, z))
	for z: float in [-15.8, -8.0, 0.0, 8.0, 15.8]:
		a.box("edge", Vector3(0.85, 65.0, 0.56), Vector3(DOOR_X + 2.68, 39.6, z))
	for z_rib: float in [-15.8, 15.8]:
		a.box("crimson", Vector3(0.18, 48.0, 0.18), Vector3(DOOR_X + 2.22, 52.0, z_rib))

	# High-elevation Aethel Corporate holographic crest overlooking the avenue + rooftop cooling stack
	a.screen(Vector3(DOOR_X + 2.38, 48.5, 0.0), Vector2(14.6, 7.4), -PI * 0.5, Set.CORPORATE, 1.22)
	a.hyperbolic_cooler(Vector3(DOOR_X + 18.0, 80.2, -9.5), 4.2, 2.8, 3.3, 12.5, true)
	a.cyl_base("edge", 0.35, 0.10, 16.0, Vector3(DOOR_X + 14.0, 80.0, 10.5), 8)
	a.box("crimson", Vector3(0.65, 0.65, 0.65), Vector3(DOOR_X + 14.0, 96.3, 10.5))


func _entry_building() -> Dictionary:
	_tower_facade()
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(8.75, 12.1, 14.78), Vector3(DOOR_X + 1.7, 6.05, side * 10.83), true)
		# Sloped concrete blast buttress flanking the A-01 Service Shutter (`|z| = 4.35m`, completely clear of corridor!)
		a.tapered_pier("concrete_dark", Vector2(2.6, 2.2), Vector2(1.4, 1.4), 9.6,
			Vector3(DOOR_X - 3.6, 0.0, side * 4.45), Vector2(1.1, 0.0))
		a.flanged_pipe("iron_armor", "edge",
			Vector3(DOOR_X - 2.85, 0.4, side * 6.2),
			Vector3(DOOR_X - 2.85, 11.6, side * 6.2), 0.24, 2.4)

		a.box("iron_armor", Vector3(0.32, 4.72, 0.30), Vector3(DOOR_X - 0.15, 2.35, side * 2.55))
		a.box("crimson", Vector3(0.08, 3.55, 0.09), Vector3(DOOR_X - 0.33, 1.98, side * 2.43))
		a.box("concrete", Vector3(12, 4.28, 0.70), Vector3(DOOR_X + 7.0, 2.14, side * 2.85), true)
		for dx: float in [3, 7, 11]:
			var x := DOOR_X + dx
			a.box("edge", Vector3(0.18, 3.45, 0.12), Vector3(x, 1.73, side * 2.46))
		for dx: float in [3.95, 6.15, 8.15]:
			var x := DOOR_X + dx
			a.box("cladding", Vector3(1.82, 2.82, 0.075), Vector3(x, 1.89, side * 2.464))
			a.box("edge", Vector3(1.83, 0.099, 0.092), Vector3(x, 3.28, side * 2.421))
			a.box("iron_armor", Vector3(1.66, 1.08, 0.077), Vector3(x, 1.05, side * 2.414))
			for vent in 5:
				a.box("edge", Vector3(1.44, 0.041, 0.065), Vector3(x, 0.75 + vent * 0.13, side * 2.367))
		a.line("alloy", Vector3(DOOR_X + 1.0, 2.75, side * 2.37), Vector3(DOOR_X + 8.49, 2.75, side * 2.37), 0.09)
		a.line("alloy", Vector3(DOOR_X + 8.49, 2.75, side * 2.37), Vector3(DOOR_X + 8.82, 2.98, side * 2.24), 0.09)
		a.box("cool", Vector3(5.6, 0.048, 0.085), Vector3(DOOR_X + 5.55, 3.66, side * 2.384))
		a.box("yellow", Vector3(7.79, 0.017, 0.075), Vector3(DOOR_X + 4.61, 0.018, side * 1.75))

	for dx in range(1, 9):
		a.box("steel", Vector3(0.028, 0.012, 4.25), Vector3(DOOR_X + dx, 0.011, 0))
	a.box("iron_armor", Vector3(5.4, 0.30, 6.25), Vector3(DOOR_X - 2.4, 4.80, 0), true)
	a.box("yellow", Vector3(0.10, 0.12, 6.28), Vector3(DOOR_X - 5.12, 4.80, 0.0))
	a.box("concrete", Vector3(13.7, 0.46, 5.1), Vector3(DOOR_X + 6.0, 4.43, 0), true)
	for dx: float in [-4.65, 4.0, 9.4]:
		var x := DOOR_X + dx
		var soffit := 4.65 if dx < 0.0 else 4.20
		a.box("iron_armor", Vector3(0.56, 0.14, 2.26), Vector3(x, soffit - 0.067, 0))
		a.box("warm", Vector3(0.48, 0.038, 2.08), Vector3(x, soffit - 0.141, 0))
		a.light(Vector3(x, soffit - 0.33, 0), Color("ffb978"), 1.95, 9.5)
	a.box("iron_armor", Vector3(0.27, 0.55, 5.15), Vector3(DOOR_X - 0.38, 4.53, 0), true)
	a.plaque(Vector3(DOOR_X - 0.56, 4.31, 0), -PI * 0.5, "A-01   /   SERVICE ACCESS", 4.8)
	return _shutter("ServiceShutter", Vector3(DOOR_X, 0, 0), 4.03, 4.8, -1.0)


func _response_bay() -> Dictionary:
	for z: float in [-5.92, -10.02]:
		a.box("concrete", Vector3(12.8, 3.45, 0.27), Vector3(114.7, 1.725, z), true)
	a.box("iron_armor", Vector3(12.96, 0.33, 4.36), Vector3(114.7, 3.53, -7.97), true)
	a.box("concrete", Vector3(0.35, 3.45, 4.28), Vector3(108.3, 1.725, -7.97), true)
	for x: float in [109.55, 112.0, 114.45, 116.9, 119.35]:
		a.box("cladding", Vector3(2.25, 2.7, 0.10), Vector3(x, 1.46, -5.73))
		a.box("iron_armor", Vector3(1.90, 0.73, 0.13), Vector3(x, 1.31, -5.65))
		for fin in 4:
			a.box("edge", Vector3(1.71, 0.045, 0.072), Vector3(x, 1.06 + fin * 0.14, -5.56))
	for z: float in [-9.8, -6.12]:
		a.box("alloy", Vector3(0.56, 3.38, 0.48), Vector3(121.13, 1.69, z), true)
		a.box("crimson", Vector3(0.075, 0.88, 0.13), Vector3(121.44, 2.67, z))
	a.box("iron_armor", Vector3(0.56, 0.47, 4.12), Vector3(121.13, 3.19, -7.96), true)
	a.light(Vector3(119.4, 2.63, -7.96), Color("ff7a3c"), 2.25, 6.4)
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

	# Heavy riveted black-iron blast shutter (`host = gate` so all ribs & hazard trim slide up smoothly!)
	a.box("iron_armor", Vector3(0.22, height, width), Vector3.ZERO, false, gate)
	a.box("yellow", Vector3(0.25, 0.14, width - 0.10), Vector3(0.0, -height * 0.46, 0.0), false, gate)
	for sz: float in [-width * 0.34, width * 0.34]:
		a.box("steel", Vector3(0.26, height - 0.22, 0.14), Vector3(0.0, 0.0, sz), false, gate)
	for bar in 14:
		var y := (float(bar) / 14.0 - 0.45) * height
		a.box("edge" if bar % 3 == 0 else "cladding", Vector3(0.042, 0.078, width - 0.16), Vector3(face * 0.135, y, 0), false, gate)
	a.box("crimson", Vector3(0.045, 0.09, width * 0.42), Vector3(face * 0.14, height * 0.24, 0.0), false, gate)

	var closed := AABB(gate.position - size * 0.5, size)
	a.solids.append(closed)
	return {"body": gate, "index": a.solids.size() - 1, "closed": closed}


func _lamp_post(x: float, z: float, side: float) -> void:
	a.box("iron_armor", Vector3(0.22, 6.8, 0.22), Vector3(x, 3.4, z), true)
	a.box("concrete_dark", Vector3(0.44, 0.72, 0.44), Vector3(x, 0.36, z))
	a.box("iron_armor", Vector3(0.32, 0.23, 2.08), Vector3(x, 6.66, z - side * 0.86))
	a.line("edge", Vector3(x, 5.65, z), Vector3(x, 6.56, z - side * 0.92), 0.055)
	a.box("cool", Vector3(0.25, 0.045, 1.28), Vector3(x, 6.52, z - side * 1.03))
	a.light(Vector3(x, 6.28, z - side * 1.05), Color("96ccff"), 2.35, 21.5)


func _wall_screen(at: Vector3, size: Vector2, wall_z: float, media: Texture2D, power: float) -> void:
	var side := signf(at.z)
	var span := maxf(0.35, wall_z - absf(at.z))
	for h: float in [-0.36, 0.36]:
		var rail := at + Vector3(0, size.y * h, side * span * 0.5)
		a.box("iron_armor", Vector3(size.x * 0.78, 0.20, span), rail)
		for x: float in [-0.36, 0.36]:
			a.box("edge", Vector3(0.30, 0.52, 0.20), rail + Vector3(size.x * x, 0, side * span * 0.49))
			a.line("steel", rail + Vector3(size.x * x, 0, -side * span * 0.42),
				rail + Vector3(size.x * x, -0.55 * signf(h), side * span * 0.45), 0.055)
	a.screen(at, size, PI if side > 0 else 0.0, media, power)


func _cabinet(at: Vector3, size: Vector3) -> void:
	a.box("cladding", size, at + Vector3.UP * size.y * 0.5, true)
	a.box("iron_armor", Vector3(size.x + 0.10, 0.16, size.z + 0.12), at + Vector3.UP * 0.08)
	a.box("iron_armor", Vector3(size.x + 0.12, 0.11, size.z + 0.14), at + Vector3.UP * (size.y + 0.04))
	for side: float in [-1.0, 1.0]:
		var face := side * (size.z * 0.5 + 0.047)
		a.box("iron_armor", Vector3(size.x - 0.38, 0.69, 0.08), at + Vector3(0, size.y * 0.69, face))
		for k in 5:
			a.box("edge", Vector3(size.x - 0.50, 0.030, 0.058),
				at + Vector3(0, size.y * 0.69 + k * 0.105 - 0.21, face + side * 0.048))
		a.box("furnace_amber" if side < 0.0 else "cool", Vector3(0.19, 0.048, 0.05), at + Vector3(size.x * 0.38, size.y * 0.86, face))
		var end := side * (size.x * 0.5 + 0.019)
		a.box("iron_armor", Vector3(0.08, size.y - 0.40, size.z - 0.20), at + Vector3(end, size.y * 0.55, 0))
		for bar in 4:
			a.box("edge", Vector3(0.062, 0.065, size.z * 0.62), at + Vector3(end + side * 0.046, size.y * 0.52 + bar * 0.16, 0))


func _fixture(at: Vector3, angle: float, caption: String, lights: bool) -> void:
	var rack := Node3D.new()
	a.root.add_child(rack)
	rack.position = at * U
	rack.rotation.y = angle
	# Exact collision boxes preserved
	a.box("iron_armor", Vector3(1.44, 1.52, 0.27), at, true)
	a.box("cladding", Vector3(1.16, at.y - 0.75, 0.52), Vector3(at.x, (at.y - 0.75) * 0.5, at.z), true)

	# Rich non-solid industrial telemetry rack details (`solid = false`, attached to `rack`)
	a.box("iron_armor", Vector3(1.56, 0.11, 0.48), Vector3(0.0, 0.80, 0.09), false, rack)
	a.box("yellow", Vector3(1.52, 0.055, 0.46), Vector3(0.0, -0.76, 0.08), false, rack)
	for side_f: float in [-0.76, 0.76]:
		a.line("zinc", at + Basis(Vector3.UP, angle) * Vector3(side_f, -at.y, -0.06),
			at + Basis(Vector3.UP, angle) * Vector3(side_f, 0.62, -0.06), 0.055)
	for j in 4:
		a.box("edge", Vector3(0.23, 0.93, 0.16), Vector3(j * 0.29 - 0.43, -0.05, 0.18), false, rack)
		a.box("cool" if j < 3 else "furnace_amber", Vector3(0.14, 0.09, 0.045), Vector3(j * 0.29 - 0.43, 0.14, 0.29), false, rack)
		a.box("crimson" if j == 0 else "dim_window", Vector3(0.11, 0.05, 0.04), Vector3(j * 0.29 - 0.43, -0.26, 0.285), false, rack)

	# Sliding hatch with a riveted handle and hazard trim.
	var hatch := a.box("cladding", Vector3(1.33, 1.38, 0.13), Vector3(0, 0, 0.30), false, rack)
	a.box("iron_armor", Vector3(1.36, 0.09, 0.145), Vector3(0.0, 0.64, 0.0), false, hatch)
	a.box("yellow", Vector3(1.35, 0.075, 0.145), Vector3(0.0, -0.63, 0.0), false, hatch)
	a.box("edge", Vector3(0.11, 0.24, 0.08), Vector3(0.48, -0.21, 0.105), false, hatch)
	a.box("furnace_amber", Vector3(0.20, 0.045, 0.03), Vector3(-0.38, 0.42, 0.075), false, hatch)

	a.plaque(at + Vector3.UP * 0.99, angle, caption, 1.65)
	var control := Vector3(0.80, -0.24, 0.32)
	a.box("iron_armor", Vector3(0.21, 0.36, 0.14), control, false, rack)
	a.box("steel", Vector3(0.14, 0.15, 0.08), control + Vector3(0, 0, 0.081), false, rack)
	a.box("cool", Vector3(0.08, 0.026, 0.022), control + Vector3(0, 0.022, 0.13), false, rack)
	var marker := Label3D.new()
	marker.position = (control + Vector3(0, 0.22, 0.19)) * U
	rack.add_child(marker)
	marker.hide()

	var lamp: OmniLight3D = null
	if lights:
		var mast := at + Basis(Vector3.UP, angle) * Vector3(0.64, 0, -0.14)
		a.box("iron_armor", Vector3(0.18, at.y + 3.1, 0.19), Vector3(mast.x, (at.y + 3.1) * 0.5, mast.z), true)
		var lamp_point := at + Basis(Vector3.UP, angle) * Vector3(0, 3.1, 1.7)
		a.line("steel", Vector3(mast.x, lamp_point.y, mast.z), lamp_point, 0.11)
		a.box("iron_armor", Vector3(0.38, 0.26, 0.58), lamp_point)
		a.box("cool", Vector3(0.28, 0.04, 0.44), lamp_point + Vector3.DOWN * 0.13)
		lamp = a.light(lamp_point + Vector3.DOWN * 0.34, Color("a8dcff"), 2.65, 16.0)
		lamp.hide()
	fixtures.append({"hatch": hatch, "marker": marker, "lamp": lamp, "closed_y": hatch.position.y, "open": false})


func _twin_smokestack(base_at: Vector3, total_h: float) -> void:
	var plinth_h := 14.0
	a.tapered_pier("concrete_dark", Vector2(14.0, 19.0), Vector2(11.6, 16.2), plinth_h, base_at)
	var stack_h := total_h - plinth_h
	for sz: float in [-4.2, 4.2]:
		var sp := base_at + Vector3(0.0, plinth_h, sz)
		a.cyl_base("concrete", 2.85, 2.15, stack_h, sp, 16)
		for rf: float in [0.30, 0.62, 0.88]:
			var ry := plinth_h + stack_h * rf
			var rr := lerpf(2.85, 2.15, rf) + 0.15
			a.ring("iron_armor", rr, 0.22, base_at + Vector3(0.0, ry, sz), Vector3.ZERO, 20)
		a.cyl_base("furnace_core", 1.85, 1.85, 0.65, base_at + Vector3(0.0, total_h - 0.55, sz), 14)
		a.ring("crimson", 2.30, 0.11, base_at + Vector3(0.0, total_h - 1.1, sz), Vector3.ZERO, 20)
		if sz < 0.0:
			a.steam(base_at + Vector3(0.0, total_h + 0.3, sz), Vector2(6.5, 9.5), Color(1.0, 0.55, 0.22), 0.26, base_at.x * 0.19)
	# Cross-bracing steel collar linking twin stacks
	var by := plinth_h + stack_h * 0.56
	a.box("iron_armor", Vector3(3.2, 1.8, 9.2), base_at + Vector3(0.0, by, 0.0))
	a.line("edge", base_at + Vector3(0.0, by - 3.6, -4.2), base_at + Vector3(0.0, by + 1.8, 4.2), 0.20)
	a.line("edge", base_at + Vector3(0.0, by - 3.6, 4.2), base_at + Vector3(0.0, by + 1.8, -4.2), 0.20)


func _skyline() -> void:
	# =========================================================================
	# 1. FLANKING V4 FURNACE UNDERCITY SKYLINE (Cooling Towers, Twin Smokestacks & Monoliths)
	# =========================================================================
	for side: float in [-1.0, 1.0]:
		for i in 8:
			var x := 8.0 + i * 28.0
			var z := side * (56.0 + 18.0 * (i % 3))
			a.tower(x, z, 22.0 + (i % 4) * 3.6, 20.0, 34.0 + 7.5 * (i % 5), i + 5, false)

	# 6 Monumental V4 Hyperbolic Geothermal Cooling Towers flanking both sides of the canyon
	var cooler_sites := [
		Vector4(24.0, -44.0, 7.6, 38.0),
		Vector4(62.0, 44.0, 8.2, 44.0),
		Vector4(94.0, -46.0, 7.8, 42.0),
		Vector4(128.0, 48.0, 8.5, 46.0),
		Vector4(168.0, -54.0, 9.0, 50.0),
		Vector4(176.0, 56.0, 8.8, 48.0),
	]
	for cs: Vector4 in cooler_sites:
		var cp := Vector3(cs.x, 8.5, cs.y)
		var rb := cs.z
		a.box("concrete_dark", Vector3(rb * 2.5, 9.0, rb * 2.5), Vector3(cs.x, 4.5, cs.y))
		a.hyperbolic_cooler(cp, rb, rb * 0.64, rb * 0.78, cs.w, true)

	# 4 Heavy V4 Twin-Linked Furnace Smokestack Clusters
	_twin_smokestack(Vector3(42.0, 0.0, 42.0), 60.0)
	_twin_smokestack(Vector3(78.0, 0.0, -40.0), 64.0)
	_twin_smokestack(Vector3(114.0, 0.0, 44.0), 62.0)
	_twin_smokestack(Vector3(146.0, 0.0, -46.0), 68.0)

	# =========================================================================
	# 2. DISTANT +X HORIZON: V5 TWIN-STAR BAY HELICAL & WIND-SAIL SUPERTALL CBD
	# =========================================================================
	# Counter-Rotating Twin-Star Helical Portal Skyscrapers framing the avenue vista (`z = +-46m`)
	a.helical_tower(Vector3(276.0, 0.0, -46.0), 17.5, 17.5, 228.0, 116.0, "v5_sapphire", "cyan_neon")
	a.helical_tower(Vector3(280.0, 0.0, 46.0), 17.5, 17.5, 234.0, -116.0, "v5_champagne", "magenta_neon")

	# High-Altitude Twin-Star Suspended Sky-Club & Truss Skybridge (`y = 144m`, soaring above the 80m entry tower!)
	var bridge_x := 278.0
	var bridge_y := 144.0
	a.box("iron_armor", Vector3(5.6, 2.2, 74.0), Vector3(bridge_x, bridge_y, 0.0))
	a.box("glass_clear", Vector3(5.2, 4.4, 70.0), Vector3(bridge_x, bridge_y + 3.2, 0.0))
	a.box("cyan_neon", Vector3(0.45, 0.38, 74.0), Vector3(bridge_x - 2.9, bridge_y - 0.8, 0.0))
	a.box("magenta_neon", Vector3(0.45, 0.38, 74.0), Vector3(bridge_x - 2.9, bridge_y + 5.5, 0.0))
	# Central floating circular Sky-Club Observatory pod in the middle of the skybridge (`z = 0`)
	a.cyl_base("alloy", 11.5, 12.8, 2.6, Vector3(bridge_x, bridge_y - 2.2, 0.0), 20)
	a.cyl_base("glass_clear", 12.4, 11.6, 7.2, Vector3(bridge_x, bridge_y + 0.4, 0.0), 20)
	a.cyl_base("warm", 8.8, 8.4, 4.8, Vector3(bridge_x, bridge_y + 1.2, 0.0), 16)
	a.ring("cyan_neon", 13.0, 0.28, Vector3(bridge_x, bridge_y + 0.5, 0.0), Vector3.ZERO, 28)
	a.ring("magenta_neon", 11.8, 0.24, Vector3(bridge_x, bridge_y + 7.6, 0.0), Vector3.ZERO, 28)
	for sz_cab: float in [-1.0, 1.0]:
		a.line("edge", Vector3(bridge_x, bridge_y + 28.0, sz_cab * 35.0), Vector3(bridge_x, bridge_y + 7.2, sz_cab * 10.5), 0.28)

	# Outer Helical Guardians (`z = +-104m`)
	a.helical_tower(Vector3(336.0, 0.0, -104.0), 18.5, 18.5, 256.0, -124.0, "v5_champagne", "gold_neon")
	a.helical_tower(Vector3(342.0, 0.0, 106.0), 18.5, 18.5, 262.0, 124.0, "v5_sapphire", "cyan_neon")

	# Sculpted V5 Parabolic Wind-Sail Shard Skyscrapers across the Twin-Star Bay horizon
	a.sail_tower(Vector3(248.0, 0.0, -82.0), 32.0, 26.0, 192.0, 165.0, "v5_sapphire", "cyan_neon")
	a.sail_tower(Vector3(252.0, 0.0, 84.0), 32.0, 26.0, 198.0, -165.0, "v5_champagne", "magenta_neon")
	a.sail_tower(Vector3(322.0, 0.0, -24.0), 34.0, 28.0, 278.0, 172.0, "v5_sapphire", "cyan_neon")
	a.sail_tower(Vector3(328.0, 0.0, 28.0), 34.0, 28.0, 268.0, -172.0, "v5_champagne", "gold_neon")
	a.sail_tower(Vector3(374.0, 0.0, -68.0), 36.0, 30.0, 296.0, 160.0, "v5_champagne", "magenta_neon")
	a.sail_tower(Vector3(378.0, 0.0, 72.0), 36.0, 30.0, 304.0, -160.0, "v5_sapphire", "cyan_neon")
	a.sail_tower(Vector3(308.0, 0.0, -146.0), 34.0, 28.0, 212.0, 155.0, "v5_sapphire", "gold_neon")
	a.sail_tower(Vector3(312.0, 0.0, 148.0), 34.0, 28.0, 218.0, -155.0, "v5_champagne", "cyan_neon")

	# 420m Central Supertall Aethel Crown Spire (`x = 408m, z = -12m`)
	var cx := 408.0
	var cz := -12.0
	var tiers := [
		Vector4(0.0, 110.0, 56.0, 56.0),
		Vector4(110.0, 215.0, 46.0, 46.0),
		Vector4(215.0, 310.0, 38.0, 38.0),
		Vector4(310.0, 378.0, 30.0, 30.0),
	]
	for t_idx in tiers.size():
		var tr: Vector4 = tiers[t_idx]
		var th := tr.y - tr.x
		var mat_k := "v5_sapphire" if t_idx % 2 == 0 else "v5_champagne"
		a.box(mat_k, Vector3(tr.z, th, tr.w), Vector3(cx, tr.x + th * 0.5, cz))
		# Sky-lobby luminous ring & corner steel mega-columns
		a.box("gold_neon" if t_idx == 1 else "cyan_neon", Vector3(tr.z + 2.4, 1.2, tr.w + 2.4), Vector3(cx, tr.y, cz))
		for sz_c: float in [-1.0, 1.0]:
			a.box("edge", Vector3(1.8, th, 1.8), Vector3(cx - tr.z * 0.5, tr.x + th * 0.5, cz + sz_c * tr.w * 0.48))
	a.cyl_base("edge", 1.4, 0.25, 58.0, Vector3(cx, 378.0, cz), 10)
	a.ring("magenta_neon", 12.5, 0.45, Vector3(cx, 382.0, cz), Vector3(0.22, 0.0, 0.18), 28)
	a.ring("cyan_neon", 9.2, 0.36, Vector3(cx, 392.0, cz), Vector3(-0.24, 0.0, -0.16), 24)
	a.box("crimson", Vector3(1.8, 1.8, 1.8), Vector3(cx, 436.5, cz))

	# Giant High-Altitude Holographic Billboards across the V5 Upper Skyline (facing -X down the avenue!)
	a.screen(Vector3(384.0, 248.0, cz), Vector2(34.0, 17.5), -PI * 0.5, Set.CORPORATE, 0.84)
	a.screen(Vector3(260.0, 118.0, -46.0), Vector2(22.0, 11.5), -PI * 0.5 + 0.18, Set.RETAIL, 0.76)
	a.screen(Vector3(264.0, 122.0, 46.0), Vector2(22.0, 11.5), -PI * 0.5 - 0.18, Set.MAXWELL, 0.76)
	a.screen(Vector3(304.0, 186.0, -24.0), Vector2(24.0, 12.5), -PI * 0.5, Set.NEURO, 0.78)

	# Upper-City Luminous Elevated Skyway Corridors weaving through the V5 CBD
	a.box("iron_armor", Vector3(4.2, 1.4, 280.0), Vector3(258.0, 92.0, 0.0))
	a.box("cyan_neon", Vector3(0.55, 0.35, 280.0), Vector3(255.8, 92.2, 0.0))
	a.box("iron_armor", Vector3(4.2, 1.4, 310.0), Vector3(348.0, 126.0, 0.0))
	a.box("magenta_neon", Vector3(0.55, 0.35, 310.0), Vector3(345.8, 126.2, 0.0))
