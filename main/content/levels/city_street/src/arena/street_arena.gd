extends RefCounted

const Set := preload("res://city_street/src/arena/street_set.gd")
const Kit := preload("res://src/arena/kit.gd")
const U := Set.U
const ENTRY_X := -1.8
const DOOR_X := 248.0
const LANDING_X := 259.0

var a := Set.new()
var fixtures: Array[Dictionary] = []


static func build(_origin := Vector3.ZERO) -> Dictionary:
	return new()._build()


static func nav_spec(_arena: Dictionary) -> Dictionary:
	return {"floor_polys": [Set.rect(-3.8, 68, -10.0, 10.0),
		Set.rect(67, 173, -23.2, 23.2), Set.rect(172, 245, -17.3, 17.3),
		Set.rect(244, 261.5, -2.6, 2.6)], "walls_obstacles": false,
		"cover_obstacles": false, "solid_shrink": 0.0}


func _build() -> Dictionary:
	a.root.name = "Arena_city_street"
	a.environment()
	_surface()
	_market_approach()
	_main_avenue()
	_roadside_detail()
	_checkpoint()
	_skyline()
	var gate := _entry_building()
	for span in [Vector2(37, 31), Vector2(118, 49), Vector2(230, 13)]:
		a.rain(Vector3(span.x, 12, 0), Vector3(span.y, 2.8, 23), 1000)
	for side: float in [-1.0, 1.0]:
		a.rain(Vector3(194, 12, side * 16.5), Vector3(20.8, 2.8, 2.2), 120)
		a.box("steel", Vector3(59.6, 2.18, 0.33), Vector3(38.2, 1.09, side * 10.57), true)
		a.box("concrete", Vector3(104.5, 1.34, 0.34), Vector3(120.4, 0.67, side * 23.85), true)
		a.box("steel", Vector3(71.8, 2.23, 0.42), Vector3(210.0, 1.115, side * 17.76), true)
	return {
		"node": a.root, "name_cn": "城市街道", "hint": "",
		"bounds": AABB(Vector3(-4, 0, -24) * U, Vector3(266, 25, 48) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "solids": a.solids,
		"player_spawn": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(ENTRY_X, 0, 0) * U),
		"anchors": [Vector3(186, 0, -12) * U, Vector3(205, 0, 10) * U,
			Vector3(219, 0, -12) * U, Vector3(230, 0, 8) * U],
		"gate": gate.body, "gate_origin": gate.body.position, "gate_index": gate.index,
		"gate_closed": gate.closed, "fixtures": fixtures,
	}


func _surface() -> void:
	for segment: Vector3 in [Vector3(31.6, 72.8, 21.6), Vector3(120.0, 104.0, 48.0),
			Vector3(208.5, 73, 36), Vector3(253.5, 17, 6)]:
		a.box("road", Vector3(segment.y, 0.42, segment.z), Vector3(segment.x, -0.21, 0), true)
	for interval: Vector3 in [Vector3(10, 66, 7), Vector3(69, 171, 14.4), Vector3(173, 243, 11.0)]:
		for side: float in [-1.0, 1.0]:
			var length := interval.y - interval.x
			a.box("walk", Vector3(length, 0.18, 3.4), Vector3((interval.x + interval.y) * 0.5, -0.022, interval.z * side))
			a.box("edge", Vector3(length, 0.105, 0.14), Vector3((interval.x + interval.y) * 0.5, 0.040, (interval.z - 1.68) * side))
			for x in range(ceili(interval.x) + 2, floori(interval.y), 3):
				a.box("steel", Vector3(0.025, 0.012, 3.28), Vector3(x, 0.075, interval.z * side))
			Kit.dashed_line(a.root, Vector2(interval.x, side * 3.25) * U,
				Vector2(interval.y, side * 3.25) * U, 0.105 * U, 2.0 * U, 2.28 * U, 0.018 * U, a.mats.line)
	for item: Vector3 in [Vector3(18, 3.8, -1.9), Vector3(42, 5.4, 5.2), Vector3(94, 12, -9), Vector3(123, 9, 7),
			Vector3(161, 7.7, -5), Vector3(188, 8, 5), Vector3(227, 8, -3), Vector3(237, 6, 4)]:
		var patch := a.box("wet", Vector3(item.y, 0.008, 1.25 + item.y * 0.10), Vector3(item.x, 0.008, item.z))
		patch.rotation.y = sin(item.x) * 0.09


func _market_approach() -> void:
	# Same clear width, cold liners and direction of travel as the black-market landing.
	a.box("concrete", Vector3(0.44, 7.4, 18), Vector3(-4.65, 3.7, 0), true)
	a.box("steel", Vector3(8.0, 0.26, 6.92), Vector3(-0.60, 4.40, 0), true)
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(8.0, 4.4, 0.34), Vector3(-0.60, 2.2, side * 3.45), true)
		a.box("cladding", Vector3(0.22, 3.84, 0.28), Vector3(2.83, 1.92, side * 2.60))
		a.box("cool", Vector3(0.09, 3.46, 0.08), Vector3(2.93, 1.92, side * 2.60))
		a.box("concrete", Vector3(4.9, 7.4, 7.0), Vector3(-1.95, 3.7, side * 6.85), true)
		for x: float in [6, 25, 43, 60]:
			a.tower(x + 4.0, side * 14.3, 18.8, 9.3, 11.6 + int(x + side * 8) % 10, int(x * side) + 70)
			if x > 10:
				a.box("steel", Vector3(2.2, 2.03, 0.94), Vector3(x - 1.0, 1.015, side * 8.99), true)
		for x: float in [10, 28, 46, 64]:
			_shop(x, side, 8.1)
			a.light(Vector3(x - 0.5, 3.5, side * 6.0), Color("ffc991"), 1.22, 12.0)
	a.plaque(Vector3(3.01, 3.88, 0), PI * 0.5, "SURFACE ACCESS", 3.4)
	a.light(Vector3(0.0, 3.7, 0), Color("caedff"), 1.92, 11.0)
	_cabinet(Vector3(20, 0, -4.7), Vector3(3.2, 2.1, 1.6))
	_cabinet(Vector3(43, 0, 3.6), Vector3(4.4, 2.3, 2.6))
	a.box("yellow", Vector3(8.25, 0.34, 2.72), Vector3(18.28, 3.39, -7.45))
	a.box("steel", Vector3(6.4, 3.40, 0.52), Vector3(20.05, 1.69, -8.79), true)
	for n in 12:
		a.box("edge", Vector3(5.89, 0.046, 0.071), Vector3(20.05, 0.23 + n * 0.248, -8.51))
	a.plaque(Vector3(20.0, 3.14, -8.45), 0.0, "HARDWARE SERVICE", 4.80)
	a.light(Vector3(20, 3.18, -7.07), Color("ffd19e"), 2.85, 14)
	_fixture(Vector3(36, 1.20, -9.17), 0.0, "INTAKE FILTER", false)


func _shop(x: float, side: float, z: float) -> void:
	a.box("cladding", Vector3(8.2, 0.36, 2.55), Vector3(x, 3.42, (z - 0.48) * side))
	a.box("warm", Vector3(6.7, 0.045, 0.10), Vector3(x, 3.195, (z - 1.63) * side))
	a.box("steel", Vector3(5.80, 2.9, 0.41), Vector3(x, 1.47, (z + 0.42) * side), true)
	a.box("glass", Vector3(4.65, 1.38, 0.05), Vector3(x, 1.87, (z + 0.186) * side))
	for j in 9:
		a.box("edge", Vector3(4.70, 0.031, 0.08), Vector3(x, 0.47 + j * 0.235, (z + 0.11) * side))
	for offset: float in [-3.9, 3.9]:
		a.box("edge", Vector3(0.15, 2.88, 0.15), Vector3(x + offset, 1.44, (z - 1.5) * side), true)


func _main_avenue() -> void:
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(2.2, 5.0, 15.8), Vector3(68, 2.5, side * 16.3), true)
		for block in 5:
			var x := 79.0 + block * 20.6
			a.tower(x, side * 31.1, 20.55, 15.7, 22.0 + 4.1 * ((block + int(side + 2)) % 4), block * 3 + int(side + 2))
			_lamp_post(x + 3, side * 15.5, side)
			if block in [0, 2, 4]:
				_shop(x, side, 20.0)
		for x: float in [94, 136, 159]:
			_cabinet(Vector3(x, 0, side * 7.1), Vector3(4.1, 2.65, 1.8))
		a.box("cladding", Vector3(11, 5.45, 1.0), Vector3(112, 2.72, side * 11.2), true)
		a.box("steel", Vector3(12.4, 0.35, 4.50), Vector3(112, 5.57, side * 10.12), true)
		a.box("cool", Vector3(9.8, 0.045, 0.09), Vector3(112, 5.37, side * 8))
		a.light(Vector3(112, 5.19, side * 8.1), Color("a6d8fe"), 1.9, 18.0)
		a.screen(Vector3(113, 4.05, side * 10.46), Vector2(4.7, 1.76), PI if side > 0 else 0.0, Set.RETAIL, 0.9)
	a.screen(Vector3(145, 14, 22.91), Vector2(3.8, 8.8), PI, Set.WANTED, 1.05)
	a.screen(Vector3(100, 12, -22.96), Vector2(9.6, 4.8), 0.0, Set.RETAIL, 1.18)
	a.box("cladding", Vector3(16.5, 0.40, 4.65), Vector3(150.6, 6.25, -20.8), true)
	a.box("glass", Vector3(12.6, 3.75, 0.22), Vector3(151.6, 4.24, -20.51))
	a.box("violet", Vector3(14.8, 0.078, 0.12), Vector3(150.6, 5.99, -18.57))
	a.light(Vector3(150.8, 5.71, -17.86), Color("d6d7fe"), 3.45, 20)
	_fixture(Vector3(115.9, 1.18, 10.49), PI, "SERVICE FEED", true)
	_cabinet(Vector3(127, 0, -1.6), Vector3(5.1, 2.35, 3.05))


func _roadside_detail() -> void:
	for x: float in [14.2, 52.8]:
		for n in 4:
			var y := 0.82 + n * 0.42
			a.line("cladding", Vector3(x - 2.3, y, -9.24), Vector3(x + 2.3, y, -9.24), 0.052)
			for edge: float in [-1.0, 1.0]:
				a.line("edge", Vector3(x + 2.27 * edge, y, -9.24), Vector3(x + 2.27 * edge, y, -10.12), 0.052)
		a.box("steel", Vector3(0.55, 2.76, 0.88), Vector3(x, 1.38, -9.50), true)
		a.box("warning", Vector3(0.11, 0.064, 0.025), Vector3(x, 2.09, -9.02))
	for at: Vector3 in [Vector3(81, 0, 16.6), Vector3(123, 0, -15.6), Vector3(159, 0, 16.3)]:
		a.box("concrete", Vector3(3.10, 0.32, 1.30), at + Vector3.UP * 0.16, true)
		a.box("cladding", Vector3(2.9, 0.14, 1.04), at + Vector3.UP * 0.40, true)
		for cap: float in [-1.04, 1.04]:
			a.box("steel", Vector3(0.13, 0.72, 1.05), at + Vector3(cap, 0.47, 0))
	for lane: float in [-1.0, 1.0]:
		for x in range(102, 117):
			a.box("yellow", Vector3(0.22, 0.013, 1.78), Vector3(x, 0.021, lane * 15.2))
	for i in range(2, 14):
		a.box("line", Vector3(0.34, 0.014, 0.19), Vector3(173.92, 0.021, i * 0.61 - 4.6))
	var shuttle := Vector3(150, 0, 15.9)
	a.box("steel", Vector3(6.4, 0.62, 2.52), shuttle + Vector3(0, 0.88, 0), true)
	a.box("cladding", Vector3(5.95, 0.52, 2.42), shuttle + Vector3(0.13, 1.40, 0), true)
	a.box("glass", Vector3(2.14, 0.69, 2.24), shuttle + Vector3(-1.42, 1.89, 0), true)
	a.box("edge", Vector3(2.13, 0.14, 2.23), shuttle + Vector3(-1.43, 2.28, 0))
	for side: float in [-1.0, 1.0]:
		for x: float in [-2.03, 2.03]:
			a.box("steel", Vector3(1.41, 0.57, 0.47), shuttle + Vector3(x, 0.44, side * 0.96), true)
			a.box("edge", Vector3(1.10, 0.16, 0.065), shuttle + Vector3(x, 0.71, side * 1.22))
		a.box("warm", Vector3(0.048, 0.17, 0.29), shuttle + Vector3(-3.24, 0.94, side * 0.82))
		a.box("warning", Vector3(0.043, 0.17, 0.29), shuttle + Vector3(3.24, 0.94, side * 0.82))


func _checkpoint() -> void:
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(4, 8.2, 13.5), Vector3(174, 4.1, side * 18.15), true)
		for x: float in [184, 204, 224, 241]:
			a.tower(x, side * 22.95, 19.8, 10.1, 19 + int(x + side) % 12, int(x))
		for x: float in [180.5, 193.4, 207.4]:
			a.box("concrete", Vector3(1.64, 7.45, 1.65), Vector3(x, 3.725, side * 7.7), true)
			a.box("cladding", Vector3(2.2, 0.63, 2.35), Vector3(x, 6.99, side * 7.7))
			a.box("yellow", Vector3(1.71, 0.12, 1.71), Vector3(x, 1.08, side * 7.7))
			a.light(Vector3(x, 5.8, side * 5.25), Color("b6dbff"), 2.48, 15.3)
		a.box("steel", Vector3(42.0, 0.46, 1.42), Vector3(192, 6.88, side * 7.7))
		a.box("edge", Vector3(41.0, 0.14, 0.16), Vector3(192, 6.56, side * 6.93))
		a.box("cladding", Vector3(0.85, 7.85, 19.8), Vector3(209, 3.925, side * 13.65), true)
		_cabinet(Vector3(220, 0, side * 5.9), Vector3(3.5, 2.45, 1.8))
	a.box("concrete", Vector3(42, 1.20, 26), Vector3(192, 8.05, 0), true)
	for x in range(173, 212, 5):
		a.box("steel", Vector3(0.35, 0.42, 24.4), Vector3(x, 7.43, 0))
	for z: float in [-4, 4]:
		a.box("steel", Vector3(31, 0.18, 0.64), Vector3(193, 6.88, z))
		a.box("cool", Vector3(28, 0.048, 0.13), Vector3(193, 6.764, z))
	for z: float in [-4.8, 4.8]:
		a.box("concrete", Vector3(1.38, 1.12, 3.4), Vector3(231, 0.56, z), true)
		a.box("yellow", Vector3(1.43, 0.10, 3.47), Vector3(231, 0.82, z))
	a.plaque(Vector3(170.6, 6.88, 0), -PI * 0.5, "TRANSIT  /  EAST RAMP", 4.3)
	a.screen(Vector3(232.5, 10, -17.20), Vector2(8.9, 4.35), 0.0, Set.CORPORATE, 1.15)
	_fixture(Vector3(216, 1.18, -16.88), 0.0, "TRAFFIC RELAY", true)


func _entry_building() -> Dictionary:
	# The door, jamb and interior use the same dimensions in all three representations.
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(8.75, 12.1, 14.78), Vector3(249.7, 6.05, side * 10.83), true)
		a.box("cladding", Vector3(0.28, 4.71, 0.26), Vector3(DOOR_X - 0.15, 2.35, side * 2.55))
		a.box("cool", Vector3(0.075, 3.55, 0.085), Vector3(DOOR_X - 0.31, 1.98, side * 2.43))
		a.box("concrete", Vector3(12, 4.28, 0.70), Vector3(255, 2.14, side * 2.85), true)
		for x: float in [251, 255, 259]:
			a.box("edge", Vector3(0.16, 3.45, 0.11), Vector3(x, 1.73, side * 2.46))
	a.box("steel", Vector3(5.4, 0.30, 6.25), Vector3(245.6, 4.80, 0), true)
	a.box("concrete", Vector3(13.7, 0.46, 5.1), Vector3(254, 4.43, 0), true)
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(0.45, 5.0, 1.50), Vector3(261.85, 2.50, side * 2.22), true)
		a.box("edge", Vector3(0.26, 3.25, 0.22), Vector3(261.60, 2.65, side * 1.47))
	a.box("steel", Vector3(0.38, 3.17, 2.83), Vector3(262.15, 2.61, 0), true)
	a.box("glass", Vector3(0.032, 0.52, 1.14), Vector3(261.94, 3.01, 0))
	a.box("edge", Vector3(0.08, 0.13, 0.39), Vector3(261.90, 2.30, 0.85))
	a.box("cladding", Vector3(0.43, 0.39, 2.97), Vector3(261.87, 4.22, 0), true)
	a.box("warm", Vector3(0.056, 0.052, 2.18), Vector3(261.61, 4.04, 0))
	a.light(Vector3(260.8, 3.83, 0), Color("ffe0b4"), 2.14, 7.0)
	for x: float in [242.9, 252.0, 257.4]:
		a.box("warm", Vector3(0.48, 0.06, 2.1), Vector3(x, 4.04, 0))
		a.light(Vector3(x, 3.85, 0), Color("ffd2a1"), 1.65, 9)
	a.plaque(Vector3(247.45, 4.31, 0), -PI * 0.5, "A-01   /   SERVICE ACCESS", 4.8)
	a.plaque(Vector3(261.57, 3.88, 0), -PI * 0.5, "STAIR A   /   ROOF", 2.63)
	for step in 6:
		a.box("steel", Vector3(0.28, 0.17 * (step + 1), 2.97),
			Vector3(259.78 + step * 0.28, 0.085 * (step + 1), 0), true)
	var gate := StaticBody3D.new()
	gate.name = "ServiceShutter"
	gate.collision_layer = 1
	gate.collision_mask = 0
	a.root.add_child(gate)
	gate.position = Vector3(DOOR_X, 2.015, 0) * U
	var size := Vector3(0.22, 4.03, 4.8) * U
	a.add_shape(gate, Vector3.ZERO, size)
	a.box("cladding", Vector3(0.22, 4.03, 4.8), Vector3.ZERO, false, gate)
	for bar in 13:
		a.box("edge", Vector3(0.033, 0.071, 4.62), Vector3(-0.135, -1.79 + 0.286 * bar, 0), false, gate)
	var closed := AABB(gate.position - size * 0.5, size)
	a.solids.append(closed)
	return {"body": gate, "index": a.solids.size() - 1, "closed": closed}


func _lamp_post(x: float, z: float, side: float) -> void:
	a.box("steel", Vector3(0.22, 6.8, 0.22), Vector3(x, 3.4, z), true)
	a.box("cladding", Vector3(0.29, 0.21, 2.0), Vector3(x, 6.66, z - side * 0.86))
	a.box("cool", Vector3(0.23, 0.039, 1.22), Vector3(x, 6.53, z - side * 1.03))
	a.light(Vector3(x, 6.31, z - side * 1.05), Color("b8d8fe"), 2.15, 21.0)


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


func _fixture(at: Vector3, angle: float, caption: String, lights: bool) -> void:
	var rack := Node3D.new()
	a.root.add_child(rack)
	rack.position = at * U
	rack.rotation.y = angle
	a.box("steel", Vector3(1.44, 1.52, 0.27), at, true)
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
		var lamp_point := at + Basis(Vector3.UP, angle) * Vector3(0, 3.1, 1.7)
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
