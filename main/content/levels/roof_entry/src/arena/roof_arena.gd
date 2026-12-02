extends RefCounted

const Set := preload("res://city_street/src/arena/street_set.gd")
const U := Set.U
const STAIR_START := 51.725
const STAIR_END := 55.505
const EXIT := Vector3(55.45, 1.02, 0)

var a := Set.new()
var stair_boxes: Array[AABB] = []


static func build(_origin := Vector3.ZERO) -> Dictionary:
	return new()._build()


static func nav_spec(_arena: Dictionary) -> Dictionary:
	return {"floor_polys": [Set.rect(-7, 55, -18.0, 18.0)],
		"regions": [{"poly": Set.rect(55.2, 58.1, -2.2, 2.2), "y0": 1.02 * U}],
		"lines": [{"a": Vector2(STAIR_START, 0) * U, "b": Vector2(STAIR_END, 0) * U,
			"y0": 0.0, "y1": 1.02 * U, "width": 4.60 * U, "kind": "ramp"}],
		"walls_obstacles": false, "cover_obstacles": false}


func _build() -> Dictionary:
	a.root.name = "Arena_A01_equipment_roof"
	a.environment()
	_floor_and_shell()
	_entry()
	_hvac(Vector3(14, 0, -9.6), -1.0)
	_hvac(Vector3(30, 0, 9.3), 1.0)
	_hvac(Vector3(43.6, 0, -10), -1.0)
	_machine_rack()
	_skyline()
	var roof_lamps: Array[OmniLight3D] = []
	for p: Vector3 in [Vector3(22, 3.4, -10), Vector3(36.0, 3.5, 8.6), Vector3(47.0, 3.1, -8)]:
		a.box("cladding", Vector3(0.24, p.y, 0.26), Vector3(p.x, p.y * 0.5, p.z), true)
		a.box("cool", Vector3(0.43, 0.06, 0.24), p)
		roof_lamps.append(a.light(p + Vector3.DOWN * 0.19, Color("c2e7fe"), 2.92, 15.0))
	a.rain(Vector3(25, 11, 0), Vector3(35, 2, 22), 2300)
	var switch := _controls(Vector3(8.0, 1.25, -2.82))
	var relay := _controls(Vector3(27.2, 1.25, 7.00))
	var fixtures := [switch, relay]
	return {"node": a.root, "name_cn": "楼顶", "hint": "", "floor_y": 0.0,
		"bounds": AABB(Vector3(-7, 0, -18.7) * U, Vector3(66, 22, 37.4) * U),
		"walls": [], "cover": [], "solids": a.solids, "blade_boxes": stair_boxes, "lamps": roof_lamps,
		"fixtures": fixtures, "relay_lamp": a.light(Vector3(28.0, 1.4, 7.0), Color("7acaff"), 1.2, 8),
		"player_spawn": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-5.0, 0, 0) * U),
	}


func _floor_and_shell() -> void:
	a.box("concrete", Vector3(66.4, 3.0, 38.0), Vector3(25.8, -1.50, 0), true)
	for x in range(-5, 57, 4):
		a.box("steel", Vector3(0.029, 0.013, 37), Vector3(x, 0.007, 0))
	for z: float in [-14.0, -7.0, 7.0, 14.0]:
		a.box("steel", Vector3(63.0, 0.012, 0.033), Vector3(25.5, 0.012, z))
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(66.4, 2.02, 0.72), Vector3(25.8, 1.01, side * 18.63), true)
		a.box("cladding", Vector3(66.4, 0.13, 0.84), Vector3(25.8, 2.06, side * 18.63))
		a.box("steel", Vector3(65.8, 0.10, 0.13), Vector3(25.8, 2.60, side * 18.51), true)
		for x in range(-6, 57, 4):
			a.box("edge", Vector3(0.085, 0.53, 0.085), Vector3(x, 2.32, side * 18.51), true)
		for x: float in [4, 18, 38, 51]:
			a.box("wet", Vector3(5.4, 0.012, 2.3), Vector3(x, 0.014, side * (5.0 + fmod(x, 3))))
		a.box("concrete", Vector3(0.75, 2.03, 15.42), Vector3(58.65, 1.015, side * 10.48), true)
	a.box("concrete", Vector3(0.55, 4.20, 36.6), Vector3(-6.78, 2.10, 0), true)


func _entry() -> void:
	for side: float in [-1.0, 1.0]:
		a.box("concrete", Vector3(14.0, 4.45, 0.50), Vector3(-0.1, 2.23, side * 3.20), true)
		a.box("cladding", Vector3(0.18, 4.12, 0.22), Vector3(7.0, 2.06, side * 2.92))
		a.box("warm", Vector3(0.055, 3.38, 0.042), Vector3(6.97, 1.96, side * 2.80))
		a.box("steel", Vector3(5.2, 0.56, 0.57), Vector3(56.21, 2.02, side * 2.44), true)
		a.box("concrete", Vector3(5.2, 4.3, 0.53), Vector3(56.21, 2.15, side * 2.67), true)
		a.box("cool", Vector3(0.458, 0.043, 0.16), Vector3(54.1, 3.70, side * 2.31))
	a.box("steel", Vector3(14.4, 0.3, 6.95), Vector3(-0.1, 4.43, 0), true)
	a.box("cladding", Vector3(5.5, 0.31, 5.32), Vector3(56.15, 4.33, 0), true)
	a.plaque(Vector3(7.03, 3.88, 0), PI * 0.5, "A-01   /   EQUIPMENT ROOF", 4.35)
	a.plaque(Vector3(53.44, 4.09, 0), -PI * 0.5, "A-01   /   UPPER ROOF", 3.60)
	a.light(Vector3(1.0, 3.65, 0), Color("ffe0b6"), 2.6, 9.5)
	a.light(Vector3(56, 3.62, 0), Color("c1ebff"), 2.4, 9.5)
	for n in 6:
		var height := 0.17 * (n + 1)
		_stair_piece("steel", Vector3(0.63, height, 4.60), Vector3(52.04 + n * 0.63, height / 2, 0))
		a.box("edge", Vector3(0.035, 0.015, 4.59), Vector3(51.73 + n * 0.63, height + 0.01, 0))
	_stair_piece("concrete", Vector3(3.33, 1.02, 4.60), Vector3(57.17, 0.51, 0))
	a.box("steel", Vector3(0.34, 4.18, 4.85), Vector3(58.6, 2.09, 0), true)


func _stair_piece(key: String, size: Vector3, at: Vector3) -> void:
	a.box(key, size, at)
	a.add_shape(a._body, at * U, size * U)
	stair_boxes.append(AABB((at - size * 0.5) * U, size * U))


static func foot_support(position: Vector3) -> float:
	var at := position / U
	if absf(at.z) > 2.30 or at.x < STAIR_START:
		return 0.0
	return 1.02 * U * clampf(inverse_lerp(STAIR_START, STAIR_END, at.x), 0.0, 1.0)


func _hvac(at: Vector3, side: float) -> void:
	a.box("concrete", Vector3(8.8, 0.32, 4.35), at + Vector3(0, 0.16, 0), true)
	a.box("cladding", Vector3(8.3, 3.70, 3.84), at + Vector3(0, 2.15, 0), true)
	a.box("steel", Vector3(8.55, 0.35, 4.05), at + Vector3(0, 4.02, 0))
	for bay in 4:
		var x := bay * 1.88 - 2.83
		a.box("steel", Vector3(1.55, 1.72, 0.09), at + Vector3(x, 2.55, -side * 1.971))
		for slat in 10:
			a.box("edge", Vector3(1.43, 0.038, 0.047), at + Vector3(x, 1.83 + slat * 0.15, -side * 2.037))
		a.box("warm", Vector3(0.21, 0.035, 0.025), at + Vector3(x, 1.44, -side * 2.04))
	a.line("steel", at + Vector3(-3.15, 4.31, side), at + Vector3(3.15, 4.31, side), 0.32)


func _machine_rack() -> void:
	for x: float in [4, 10, 17, 24, 31, 38, 45]:
		a.box("steel", Vector3(0.13, 1.95, 0.24), Vector3(x, 0.975, -16.3), true)
	for y: float in [0.70, 1.18, 1.56]:
		a.line("cladding", Vector3(3, y, -16.3), Vector3(47, y, -16.3), 0.062)
	a.box("concrete", Vector3(5.8, 1.15, 2.5), Vector3(25.6, 0.575, -7.7), true)
	a.box("cladding", Vector3(5.4, 0.21, 2.1), Vector3(25.6, 1.14, -7.7))
	for x in range(10, 51, 4):
		a.box("line", Vector3(0.92, 0.01, 0.055), Vector3(x, 0.022, 4.87))


func _controls(at: Vector3) -> Dictionary:
	a.box("cladding", Vector3(0.75, 1.58, 0.44), at + Vector3(0, -0.46, 0), true)
	a.box("steel", Vector3(0.53, 0.40, 0.08), at + Vector3(0.0, 0.16, 0.22))
	var view := a.box("cool", Vector3(0.27, 0.065, 0.026), at + Vector3(0.02, 0.12, 0.272))
	view.material_override = view.material_override.duplicate()
	var hint := Label3D.new()
	hint.font_size = 58
	hint.pixel_size = 0.004 * U
	hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hint.position = (at + Vector3(0, 0.04, 0.40)) * U
	a.root.add_child(hint)
	hint.hide()
	return {"screen": view, "hint": hint, "on": false}


func _skyline() -> void:
	for side: float in [-1.0, 1.0]:
		for i in 9:
			var x := -85.0 + i * 26.0
			var z := side * (34.0 + 16.0 * float((i + int(side + 1)) % 3))
			var h := 31.0 + float((i * 3 + int(side + 1)) % 7) * 7.4
			a.tower(x, z, 19.0, 22.0, h, i + 12, false)
	for x: float in [-108, -60, -24, 10, 49, 110, 146, 189]:
		a.tower(x, -103.0, 24.0, 23.0, 70.0 + fposmod(x, 32.0), int(x) + 125, false)
	a.box("cladding", Vector3(12.8, 18.8, 2.4), Vector3(44.0, 9.40, -28.36))
	a.screen(Vector3(44.0, 16.0, -26.87), Vector2(10, 5.4), 0.0, Set.CORPORATE, 1.08)
