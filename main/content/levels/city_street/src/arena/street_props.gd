extends RefCounted

const Set := preload("res://city_street/src/arena/street_set.gd")


static func market(a: Set) -> void:
	for at: Vector3 in [Vector3(14.5, 0, 8.2), Vector3(27.5, 0, 2.4), Vector3(39.6, 0, -7.6)]:
		_loading_pallet(a, at)
	for at: Vector3 in [Vector3(31, 0, 9.45), Vector3(40.8, 0, -9.22)]:
		_wall_tools(a, at)
	_cart(a, Vector3(35.6, 0, 4.9), false)
	_cart(a, Vector3(31.8, 0, -2.75), true)
	_drain(a, Vector3(27.2, 0, 5.3), 3.3)
	_drain(a, Vector3(36.4, 0, -5.32), 3.7)


static func avenue(a: Set) -> void:
	_cart(a, Vector3(66.4, 0, -6.5), false)
	for at: Vector3 in [Vector3(47.8, 0, -7.55), Vector3(62.9, 0, 7.5)]:
		_bike_dock(a, at)
	for at: Vector3 in [Vector3(53.8, 0, 7.6), Vector3(72.5, 0, -6.75)]:
		_loading_pallet(a, at)
	_drain(a, Vector3(57.5, 0, -4.9), 4.0)
	_drain(a, Vector3(71.1, 0, 3.65), 4.6)


static func underpass(a: Set) -> void:
	for at: Vector3 in [Vector3(83.5, 0, -6.5), Vector3(94.1, 0, 6.46), Vector3(125.8, 0, -8.20)]:
		_service_rack(a, at)
	for at: Vector3 in [Vector3(89.6, 0, -6.52), Vector3(107.5, 0, 7.8), Vector3(123.0, 0, -9.15)]:
		_wall_tools(a, at)
	_cart(a, Vector3(110.5, 0, -1.8), true)
	_cart(a, Vector3(117.4, 0, 7.4), false)
	for x in range(78, 104, 8):
		_drain(a, Vector3(x, 0, 3.85), 2.55)


static func _loading_pallet(a: Set, at: Vector3) -> void:
	for foot: float in [-0.88, 0.88]:
		a.box("steel", Vector3(0.20, 0.24, 1.29), at + Vector3(foot, 0.12, 0), true)
	a.box("edge", Vector3(1.99, 0.10, 1.28), at + Vector3(0, 0.27, 0), true)
	for i in 3:
		var p := at + Vector3(i * 0.62 - 0.62, 0.32, 0.05 if i == 1 else -0.11)
		var height := 0.53 + 0.17 * (i % 2)
		a.box("zinc" if i != 1 else "cladding", Vector3(0.57, height, 0.83), p + Vector3.UP * height * 0.5, true)
		a.box("steel", Vector3(0.59, 0.07, 0.86), p + Vector3.UP * (height - 0.055))
		for offset: float in [-0.20, 0.20]:
			a.box("edge", Vector3(0.07, height + 0.013, 0.038), p + Vector3(offset, height * 0.5, -0.428))


static func _wall_tools(a: Set, at: Vector3) -> void:
	a.box("graphite", Vector3(0.92, 1.1, 0.71), at + Vector3.UP * 0.55, true)
	a.box("yellow", Vector3(1.04, 0.12, 0.74), at + Vector3.UP * 1.06)
	for n in 4:
		a.box("edge", Vector3(0.64, 0.042, 0.075), at + Vector3(0, 0.39 + n * 0.14, 0.369))
	a.box("warning", Vector3(0.094, 0.075, 0.039), at + Vector3(0.31, 0.89, 0.374))


static func _drain(a: Set, at: Vector3, width: float) -> void:
	a.box("graphite", Vector3(width, 0.013, 0.4), at + Vector3.UP * 0.014)
	for i in floori(width / 0.125):
		a.box("edge", Vector3(0.059, 0.015, 0.34), at + Vector3(-width * 0.5 + 0.08 + i * 0.125, 0.025, 0))


static func _cart(a: Set, at: Vector3, sealed: bool) -> void:
	var length := 3.6 if sealed else 2.65
	a.box("steel", Vector3(length, 0.31, 1.48), at + Vector3.UP * 0.48, true)
	for x: float in [-0.82, 0.82]:
		for z: float in [-0.66, 0.66]:
			a.box("graphite", Vector3(0.42, 0.43, 0.19), at + Vector3(x, 0.27, z), true)
			a.box("edge", Vector3(0.15, 0.15, 0.022), at + Vector3(x, 0.29, z * 1.16))
	if sealed:
		a.box("alloy", Vector3(1.88, 1.04, 1.24), at + Vector3(0.27, 1.15, 0), true)
		a.box("glass", Vector3(0.055, 0.43, 1.01), at + Vector3(-0.70, 1.38, 0))
		for side: float in [-1.0, 1.0]:
			a.box("steel", Vector3(1.70, 0.17, 0.083), at + Vector3(0.28, 0.78, side * 0.66))
			a.box("cool", Vector3(0.062, 0.108, 0.17), at + Vector3(-length * 0.5, 0.52, side * 0.45))
	else:
		a.box("zinc", Vector3(1.1, 0.59, 0.92), at + Vector3(0.32, 0.93, 0), true)
		for side: float in [-1.0, 1.0]:
			a.line("edge", at + Vector3(-0.99, 0.62, side * 0.59), at + Vector3(-1.07, 1.18, side * 0.59), 0.068)
		a.line("steel", at + Vector3(-1.07, 1.18, -0.59), at + Vector3(-1.07, 1.18, 0.59), 0.071)


static func _bike_dock(a: Set, at: Vector3) -> void:
	a.box("steel", Vector3(2.72, 0.16, 0.28), at + Vector3.UP * 0.08, true)
	for i in 4:
		var pos := at + Vector3(i * 0.78 - 1.17, 0, 0)
		a.line("alloy", pos, pos + Vector3(0, 0.76, 0), 0.095)
		a.line("alloy", pos + Vector3(0, 0.76, 0), pos + Vector3(0, 0.76, 0.55), 0.095)
		a.box("cool", Vector3(0.105, 0.047, 0.11), pos + Vector3(0, 0.86, 0.11))


static func _service_rack(a: Set, at: Vector3) -> void:
	a.box("steel", Vector3(2.9, 0.31, 1.61), at + Vector3.UP * 0.155, true)
	for i in 2:
		var p := at + Vector3(i * 1.35 - 0.68, 0.31, 0)
		a.box("graphite", Vector3(1.15, 1.50, 1.19), p + Vector3.UP * 0.75, true)
		a.box("alloy", Vector3(1.16, 0.12, 1.17), p + Vector3(0, 1.44, 0))
		for j in 5:
			a.box("edge", Vector3(0.85, 0.043, 0.063), p + Vector3(0, 0.53 + j * 0.122, 0.616))
		var riser := p + Vector3(0, 1.47, -0.29)
		a.line("zinc", riser, riser + Vector3(0, 0.49, 0), 0.15)
		a.line("zinc", riser + Vector3(0, 0.49, 0), riser + Vector3(0, 0.49, 0.59), 0.15)
