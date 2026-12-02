extends RefCounted

const Set := preload("res://content/levels/city_street/src/arena/street_set.gd")
const Kit = Set.Kit
const U := Set.U

var a := Set.new()
var fixtures: Array[Dictionary] = []
var feed_lights: Array[MeshInstance3D] = []


static func build() -> Dictionary:
	return new()._build()


func _build() -> Dictionary:
	a.root.name = "Arena_Aethel_antenna"
	a.environment()
	_platform()
	_arrival()
	_facilities(Vector3(-15.8, 0, 3.8), -1.0)
	_facilities(Vector3(15.0, 0, -4.9), 1.0)
	_build_mast()
	_farscape()
	a.rain(Vector3(0, 14, 0), Vector3(30, 3, 30), 2600)
	return {
		"node": a.root, "kind": "antenna", "name_cn": "天线广场", "hint": "",
		"bounds": AABB(Vector3(-29.5, 0, -29.5) * U, Vector3(59, 20, 59) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "wall_slots": [], "lamps": [],
		"solids": a.solids, "fixtures": fixtures, "feed_lights": feed_lights,
		"feed_point": Vector3(0, 20.1, -22.7) * U,
		"player_spawn": Transform3D(Basis.IDENTITY, Vector3(0, 0, 26.25) * U),
		"spawns": [Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -1.65) * U)],
	}


func _platform() -> void:
	a.box("concrete", Vector3(60.0, 3.0, 60.0), Vector3(0, -1.5, 0), true)
	for side: float in [-1, 1]:
		for x in range(-28, 29, 4):
			a.box("cladding", Vector3(2.8, 0.21, 0.24), Vector3(x, 1.13, side * 29.54))
		a.box("steel", Vector3(59.5, 1.10, 0.44), Vector3(0, 0.55, side * 29.72), true)
		a.box("steel", Vector3(0.44, 1.10, 59.5), Vector3(side * 29.72, 0.55, 0), true)
		for n in range(-28, 29, 4):
			a.box("edge", Vector3(0.085, 0.71, 0.085), Vector3(n, 1.43, side * 29.71), true)
			a.box("edge", Vector3(0.085, 0.71, 0.085), Vector3(side * 29.71, 1.43, n), true)
		a.box("cladding", Vector3(59.5, 0.11, 0.13), Vector3(0, 1.78, side * 29.71), true)
		a.box("cladding", Vector3(0.13, 0.11, 59.5), Vector3(side * 29.71, 1.78, 0), true)
	for x in range(-25, 26, 5):
		a.box("steel", Vector3(0.03, 0.012, 58), Vector3(x, 0.008, 0))
	for z in range(-25, 26, 5):
		a.box("steel", Vector3(58, 0.012, 0.031), Vector3(0, 0.012, z))
	for p: Vector3 in [Vector3(-6, 0, 11), Vector3(13, 0, 13), Vector3(-18, 0, -7), Vector3(3, 0, -13)]:
		a.box("wet", Vector3(5.6, 0.008, 2.5), p + Vector3.UP * 0.016)
	for x: float in [-23.5, 23.5]:
		for z: float in [-15, 4.0, 19]:
			a.box("steel", Vector3(0.34, 4.30, 0.39), Vector3(x, 2.15, z), true)
			a.box("edge", Vector3(0.80, 0.22, 0.53), Vector3(x - signf(x) * 0.31, 4.17, z))
			a.box("cool", Vector3(0.62, 0.040, 0.42), Vector3(x - signf(x) * 0.31, 4.03, z))
			a.light(Vector3(x, 3.92, z), Color("cbebff"), 3.0, 19.5)


func _arrival() -> void:
	a.box("steel", Vector3(10.0, 0.022, 5.20), Vector3(0, 0.014, 26.0))
	for x: float in [-4.8, 4.8]:
		a.box("cool", Vector3(0.07, 0.017, 4.72), Vector3(x, 0.035, 26.0))
	for side: float in [-1, 1]:
		a.box("concrete", Vector3(0.30, 3.75, 6.30), Vector3(side * 3.6, 1.88, 20.47), true)
		a.box("cladding", Vector3(0.15, 3.95, 0.27), Vector3(side * 3.38, 1.97, 17.24))
		a.box("warm", Vector3(0.07, 3.18, 0.08), Vector3(side * 3.24, 1.81, 17.20))
	a.box("steel", Vector3(7.6, 0.40, 6.6), Vector3(0, 3.88, 20.46), true)
	a.plaque(Vector3(0, 3.61, 23.82), 0.0, "AETHEL  /  A-DATA CENTRE", 4.83)
	a.light(Vector3(0, 3.45, 21), Color("ffd3ab"), 2.85, 13.0)


func _facilities(at: Vector3, side: float) -> void:
	a.box("concrete", Vector3(9.3, 4.85, 7.4), at + Vector3(0, 2.425, 0), true)
	a.box("cladding", Vector3(9.65, 0.40, 7.65), at + Vector3(0, 4.81, 0))
	a.box("warm", Vector3(8.20, 0.05, 0.09), at + Vector3(0, 4.50, 3.76))
	for offset: float in [-3.4, -1.12, 1.12, 3.4]:
		a.box("steel", Vector3(1.73, 2.10, 0.085), at + Vector3(offset, 2.43, 3.73))
		for slat in 9:
			a.box("edge", Vector3(1.60, 0.048, 0.095), at + Vector3(offset, 1.63 + slat * 0.19, 3.805))
	a.plaque(at + Vector3(0, 3.87, 3.776), 0.0, "COOLANT LOOP" if side < 0 else "SIGNAL RELAY", 3.30)
	a.light(at + Vector3(0, 4.14, 4.22), Color("ffca97"), 1.45, 12.2)
	var switch_at := at + Vector3(3.24, 1.22, 3.94)
	a.box("steel", Vector3(0.77, 0.69, 0.17), switch_at)
	var screen := a.box("cool", Vector3(0.47, 0.10, 0.029), switch_at + Vector3(0, 0.13, 0.10))
	screen.material_override = screen.material_override.duplicate()
	var marker := Label3D.new()
	marker.font_size = 58
	marker.pixel_size = 0.004 * U
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position = (switch_at + Vector3(0.19, -0.15, 0.39)) * U
	a.root.add_child(marker)
	marker.hide()
	var lamp := a.light(at + Vector3(-side * 2.3, 4.86, 1.0), Color("8ee4ff"), 3.40, 12)
	lamp.hide()
	fixtures.append({"marker": marker, "screen": screen, "lamp": lamp})


func _build_mast() -> void:
	const AT := Vector3(0, 0, -22.8)
	a.box("concrete", Vector3(9.6, 0.75, 7.1), AT + Vector3.UP * 0.375, true)
	a.box("steel", Vector3(7.65, 2.05, 5.80), AT + Vector3.UP * 1.77, true)
	a.box("cladding", Vector3(5.35, 1.30, 5.35), AT + Vector3.UP * 3.05)
	a.box("steel", Vector3(2.88, 15.60, 2.88), AT + Vector3.UP * 11.0)
	for corner in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		var bottom := AT + Vector3(corner.x * 3.5, 1.0, corner.y * 2.3)
		var top := AT + Vector3(corner.x * 0.62, 21.3, corner.y * 0.62)
		a.line("edge", bottom, top, 0.18)
		for n in 5:
			var p := bottom.lerp(top, n / 5.0)
			var q := bottom.lerp(top, (n + 1.0) / 5)
			a.line("cladding", p, Vector3(AT.x, q.y, q.z), 0.09)
	for h: float in [4.0, 8.3, 12.6, 16.9]:
		a.box("edge", Vector3(4.35, 0.17, 4.35), AT + Vector3.UP * h)
		feed_lights.append(a.box("cool", Vector3(0.19, 0.115, 4.46), AT + Vector3(1.64, h + 0.11, 0)))
	for sign: float in [-1,1]:
		a.line("edge", AT + Vector3(0, 16.9, 0), AT + Vector3(sign * 6.4, 20.2, 0), 0.178)
		a.line("steel", AT + Vector3(0, 20.2, 0), AT + Vector3(sign * 6.4, 20.2, 0), 0.22)
		a.box("steel", Vector3(3.8, 0.79, 1.88), AT + Vector3(sign * 4.12, 20.23, 0))
		var dish := Kit.annulus(a.root, 0.52 * U, 2.50 * U, 36, 0.0, a.mats.cladding)
		dish.position = (AT + Vector3(sign * 4.24, 20.95, 0)) * U
		dish.rotation = Vector3(0.35, 0, sign * -0.42)
		feed_lights.append(a.box("cool", Vector3(1.28, 0.13, 0.22), AT + Vector3(sign * 5.05, 21.02, 0.17)))
	for x: float in [-1.6, -1.25, -0.9, 0.9, 1.25, 1.60]:
		a.line("edge", Vector3(x, 0.19, -12.3), AT + Vector3(x, 0.18, 3.66), 0.071)
	a.plaque(AT + Vector3(0, 1.66, 2.94), 0.0, "ORBITAL TELEMETRY", 4.3)
	a.light(AT + Vector3(0, 5.4, 4.2), Color("acdaff"), 3.33, 17)


func _farscape() -> void:
	var far := Set.new()
	a.root.add_child(far.root)
	far.root.position.y = -198.0 * U
	for j in 3:
		for i in 8:
			var row := j + 1.0
			far.tower(-134.0 + i * 35.4 + row * 8.0, -69.0 - row * 36.0, 22.6, 18.3,
				100.0 + ((i * 5 + j * 3) % 11) * 7.3, i + j * 9, false)
	for i in 6:
		far.tower((i - 2.5) * 34.0, 91.0, 23, 21, 118.0 + ((i * 5) % 7) * 5.3, 43 + i, false)
