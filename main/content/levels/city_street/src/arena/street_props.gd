extends RefCounted
## Street-level V4 industrial props & flush subterranean furnace exhaust grates.
## All original `solid = true` collision footprints are 100% preserved.

const Set := preload("res://city_street/src/arena/street_set.gd")


static func market(a: Set) -> void:
	for at: Vector3 in [Vector3(14.5, 0, 8.2), Vector3(27.5, 0, 2.4), Vector3(39.6, 0, -7.6)]:
		_loading_pallet(a, at)
	for at: Vector3 in [Vector3(31, 0, 9.45), Vector3(40.8, 0, -9.22)]:
		_wall_tools(a, at)
	_cart(a, Vector3(35.6, 0, 4.9), false)
	_cart(a, Vector3(31.8, 0, -2.75), true)
	_drain(a, Vector3(27.2, 0, 5.3), 3.3, true)
	_drain(a, Vector3(36.4, 0, -5.32), 3.7, true)
	# Additional curbside subterranean furnace grates (flush, non-solid)
	_drain(a, Vector3(13.2, 0, -5.25), 3.1, true)
	_drain(a, Vector3(19.6, 0, 5.25), 3.2, false)


static func avenue(a: Set) -> void:
	_cart(a, Vector3(66.4, 0, -6.5), false)
	for at: Vector3 in [Vector3(47.8, 0, -7.55), Vector3(62.9, 0, 7.5)]:
		_bike_dock(a, at)
	for at: Vector3 in [Vector3(53.8, 0, 7.6), Vector3(72.5, 0, -6.75)]:
		_loading_pallet(a, at)
	_drain(a, Vector3(57.5, 0, -4.9), 4.0, true)
	_drain(a, Vector3(71.1, 0, 3.65), 4.6, true)
	_drain(a, Vector3(48.2, 0, 4.85), 3.5, false)


static func underpass(a: Set) -> void:
	for at: Vector3 in [Vector3(83.5, 0, -6.5), Vector3(94.1, 0, 6.46), Vector3(125.8, 0, -8.20)]:
		_service_rack(a, at)
	for at: Vector3 in [Vector3(89.6, 0, -6.52), Vector3(107.5, 0, 7.8), Vector3(123.0, 0, -9.15)]:
		_wall_tools(a, at)
	_cart(a, Vector3(110.5, 0, -1.8), true)
	_cart(a, Vector3(117.4, 0, 7.4), false)
	for idx in range(4):
		var x := 78 + idx * 8
		_drain(a, Vector3(x, 0, 3.85), 2.55, idx % 2 == 0)
	_drain(a, Vector3(113.2, 0, 5.65), 3.8, true)
	_drain(a, Vector3(127.4, 0, -5.45), 3.4, true)


static func _loading_pallet(a: Set, at: Vector3) -> void:
	for foot: float in [-0.88, 0.88]:
		a.box("iron_armor", Vector3(0.20, 0.24, 1.29), at + Vector3(foot, 0.12, 0), true)
	a.box("edge", Vector3(1.99, 0.10, 1.28), at + Vector3(0, 0.27, 0), true)
	a.box("yellow", Vector3(2.02, 0.04, 1.30), at + Vector3(0, 0.24, 0))
	for i in 3:
		var p := at + Vector3(i * 0.62 - 0.62, 0.32, 0.05 if i == 1 else -0.11)
		var height := 0.53 + 0.17 * (i % 2)
		a.box("zinc" if i != 1 else "cladding", Vector3(0.57, height, 0.83), p + Vector3.UP * height * 0.5, true)
		a.box("iron_armor", Vector3(0.60, 0.075, 0.86), p + Vector3.UP * (height - 0.055))
		for offset: float in [-0.20, 0.20]:
			a.box("edge", Vector3(0.07, height + 0.015, 0.042), p + Vector3(offset, height * 0.5, -0.428))
			a.box("edge", Vector3(0.07, height + 0.015, 0.042), p + Vector3(offset, height * 0.5, 0.428))
		if i == 1:
			a.box("furnace_amber", Vector3(0.16, 0.045, 0.025), p + Vector3(0.0, height * 0.68, 0.43))


static func _wall_tools(a: Set, at: Vector3) -> void:
	var dir_z := -signf(at.z) if not is_zero_approx(at.z) else 1.0
	a.box("iron_armor", Vector3(0.92, 1.1, 0.71), at + Vector3.UP * 0.55, true)
	a.box("yellow", Vector3(1.04, 0.12, 0.74), at + Vector3.UP * 1.06)
	for n in 4:
		a.box("edge", Vector3(0.64, 0.044, 0.075), at + Vector3(0, 0.39 + n * 0.14, dir_z * 0.369))
	a.box("crimson", Vector3(0.095, 0.075, 0.042), at + Vector3(0.31, 0.89, dir_z * 0.374))
	a.cyl_base("alloy", 0.11, 0.11, 0.05, at + Vector3(-0.24, 0.88, dir_z * 0.36), 12, Vector3(PI * 0.5, 0.0, 0.0))
	a.ring("crimson", 0.14, 0.025, at + Vector3(0.49, 0.62, 0.0), Vector3(0.0, 0.0, PI * 0.5), 14)


static func _drain(a: Set, at: Vector3, width: float, with_light := false) -> void:
	# Flush black-iron subterranean furnace pressure-relief grate (`solid = false`, max y <= 0.028m)
	var depth_z := 0.68
	a.box("iron_armor", Vector3(width + 0.18, 0.014, depth_z + 0.16), at + Vector3.UP * 0.007)
	# Molten orange-red subterranean furnace glow channel underneath cast-iron bars
	a.box("furnace_core", Vector3(width - 0.10, 0.010, depth_z - 0.12), at + Vector3.UP * 0.013)
	a.box("furnace_amber", Vector3((width - 0.24) * 0.65, 0.011, (depth_z - 0.24) * 0.55), at + Vector3.UP * 0.015)
	# Longitudinal & transverse heavy cast-iron grate bars
	for sz: float in [-0.20, 0.20]:
		a.box("iron_armor", Vector3(width, 0.014, 0.052), at + Vector3(0.0, 0.022, sz))
	var bar_cnt := maxi(4, floori(width / 0.145))
	for i in bar_cnt:
		var bx := -width * 0.5 + 0.08 + float(i) * (width - 0.16) / float(maxi(1, bar_cnt - 1))
		a.box("edge" if i % 4 == 0 else "iron_armor", Vector3(0.058, 0.016, depth_z - 0.04), at + Vector3(bx, 0.024, 0.0))
	if with_light:
		a.light(at + Vector3(0.0, 0.42, 0.0), Color("ff5a1f"), 1.38, 5.4)


static func _cart(a: Set, at: Vector3, sealed: bool) -> void:
	var length := 3.6 if sealed else 2.65
	a.box("iron_armor", Vector3(length, 0.31, 1.48), at + Vector3.UP * 0.48, true)
	a.box("yellow", Vector3(length + 0.04, 0.055, 1.51), at + Vector3.UP * 0.36)
	for x: float in [-0.82, 0.82]:
		for z: float in [-0.66, 0.66]:
			a.box("graphite", Vector3(0.42, 0.43, 0.19), at + Vector3(x, 0.27, z), true)
			a.box("edge", Vector3(0.18, 0.18, 0.032), at + Vector3(x, 0.27, z * 1.16))
	if sealed:
		a.box("alloy", Vector3(1.88, 1.04, 1.24), at + Vector3(0.27, 1.15, 0), true)
		a.box("iron_armor", Vector3(1.92, 0.10, 1.28), at + Vector3(0.27, 1.66, 0))
		a.box("glass", Vector3(0.055, 0.43, 1.01), at + Vector3(-0.70, 1.38, 0))
		for side: float in [-1.0, 1.0]:
			a.box("steel", Vector3(1.70, 0.17, 0.088), at + Vector3(0.28, 0.78, side * 0.66))
			a.box("cool", Vector3(0.065, 0.11, 0.19), at + Vector3(-length * 0.5, 0.52, side * 0.45))
			a.box("crimson", Vector3(0.065, 0.11, 0.19), at + Vector3(length * 0.5, 0.52, side * 0.45))
	else:
		a.box("zinc", Vector3(1.1, 0.59, 0.92), at + Vector3(0.32, 0.93, 0), true)
		a.cyl_base("iron_armor", 0.24, 0.24, 0.78, at + Vector3(-0.42, 0.64, 0.0), 12)
		a.ring("edge", 0.25, 0.03, at + Vector3(-0.42, 1.15, 0.0), Vector3.ZERO, 14)
		for side: float in [-1.0, 1.0]:
			a.line("edge", at + Vector3(-0.99, 0.62, side * 0.59), at + Vector3(-1.07, 1.18, side * 0.59), 0.068)
		a.line("steel", at + Vector3(-1.07, 1.18, -0.59), at + Vector3(-1.07, 1.18, 0.59), 0.071)


static func _bike_dock(a: Set, at: Vector3) -> void:
	a.box("iron_armor", Vector3(2.72, 0.16, 0.28), at + Vector3.UP * 0.08, true)
	for i in 4:
		var pos := at + Vector3(i * 0.78 - 1.17, 0, 0)
		a.line("alloy", pos, pos + Vector3(0, 0.76, 0), 0.095)
		a.line("alloy", pos + Vector3(0, 0.76, 0), pos + Vector3(0, 0.76, 0.55), 0.095)
		a.box("cool" if i % 2 == 0 else "furnace_amber", Vector3(0.11, 0.05, 0.12), pos + Vector3(0, 0.86, 0.11))


static func _service_rack(a: Set, at: Vector3) -> void:
	a.box("iron_armor", Vector3(2.9, 0.31, 1.61), at + Vector3.UP * 0.155, true)
	for i in 2:
		var p := at + Vector3(i * 1.35 - 0.68, 0.31, 0)
		a.box("graphite", Vector3(1.15, 1.50, 1.19), p + Vector3.UP * 0.75, true)
		a.box("alloy", Vector3(1.18, 0.12, 1.20), p + Vector3(0, 1.46, 0))
		for j in 5:
			a.box("edge", Vector3(0.86, 0.045, 0.068), p + Vector3(0, 0.53 + j * 0.125, 0.616))
		a.box("furnace_amber" if i == 0 else "cool", Vector3(0.22, 0.06, 0.04), p + Vector3(0.32, 1.26, 0.61))
		var riser := p + Vector3(0, 1.47, -0.29)
		a.flanged_pipe("zinc", "edge", riser, riser + Vector3(0, 0.52, 0), 0.135, 0.45)
		a.line("zinc", riser + Vector3(0, 0.52, 0), riser + Vector3(0, 0.52, 0.59), 0.135)
