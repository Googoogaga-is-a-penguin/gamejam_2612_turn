extends RefCounted
## Both maps use the same street coordinates for the surface-access doorway and forecourt.
## Preserves exact `apron` AABB and all `solid = true` collision boxes.

const Set := preload("res://city_street/src/arena/street_set.gd")
const MARKET_ORIGIN := Vector3(15.2, 3.0, -23.5)
const ENTRY_X := 0.4
const REVEAL_POSITION := Vector3(3.8, 0, 0)
const FIRST_WAVE := [Vector3(22, 0, -2.9), Vector3(25, 0, 5.0)]
const GROUND_END := 16.0
const PORTAL_X := -2.25
const APRON_HALF_WIDTH := 10.8


static func opening_sentinel_yaw(at: Vector3) -> float:
	var toward := REVEAL_POSITION - at
	return atan2(toward.x, toward.z)


static func build(a: Set, closed: bool) -> AABB:
	# Exact apron solid (must remain the first solid pushed here so `a.solids.back()` returns `apron`)
	a.box("road", Vector3(20.8, 0.42, APRON_HALF_WIDTH * 2.0), Vector3(5.6, -0.21, 0), true)
	var apron := a.solids.back() as AABB

	a.box("iron_armor", Vector3(2.7, 0.25, 7.2), Vector3(PORTAL_X - 0.88, 4.42, 0), true)
	a.box("cladding", Vector3(0.92, 0.68, 6.67), Vector3(PORTAL_X, 4.17, 0), true)
	a.box("steel", Vector3(0.76, 0.33, 5.1), Vector3(PORTAL_X, -0.157, 0), true)

	# Non-solid brutalist portal header armor & hazard sill
	a.box("yellow", Vector3(0.96, 0.08, 6.72), Vector3(PORTAL_X + 0.04, 3.84, 0.0))
	a.box("edge", Vector3(2.78, 0.09, 7.30), Vector3(PORTAL_X - 0.88, 4.56, 0.0))

	for side: float in [-1.0, 1.0]:
		a.box("iron_armor", Vector3(13.2, 2.18, 0.33), Vector3(1.8, 1.09, side * 10.57), true)
		for x: float in [-3.2, 0.4, 4.0, 7.6]:
			a.box("edge", Vector3(0.22, 2.24, 0.50), Vector3(x, 1.105, side * 10.54))
			a.box("cool", Vector3(0.22, 0.065, 0.095), Vector3(x, 1.75, side * 10.31))
		a.box("concrete", Vector3(3.15, 4.64, 7.55), Vector3(PORTAL_X - 0.88, 2.32, side * 6.42), true)
		# Battered concrete buttress flanking the entry portal (`solid = false`)
		a.tapered_pier("concrete_dark", Vector2(1.15, 1.35), Vector2(0.65, 0.85), 4.45,
			Vector3(PORTAL_X + 0.65, 0.0, side * 4.35), Vector2(-0.22, 0.0))
		a.flanged_pipe("iron_armor", "edge",
			Vector3(PORTAL_X + 0.55, 0.4, side * 5.65),
			Vector3(PORTAL_X + 0.55, 4.5, side * 5.65), 0.13, 1.4)

		a.box("iron_armor", Vector3(0.72, 3.91, 0.40), Vector3(PORTAL_X, 1.95, side * 2.62), true)
		for face: float in [-1.0, 1.0]:
			a.box("cool", Vector3(0.058, 3.42, 0.092), Vector3(PORTAL_X + face * 0.376, 1.94, side * 2.61))
			a.box("edge", Vector3(0.090, 0.92, 0.26), Vector3(PORTAL_X + face * 0.47, 1.38, side * 2.97))
			a.box("crimson", Vector3(0.026, 0.16, 0.072), Vector3(PORTAL_X + face * 0.526, 1.55, side * 2.97))

		var leaf_z := side * (1.235 if closed else 3.88)
		a.box("iron_armor", Vector3(0.22, 3.84, 2.47), Vector3(PORTAL_X, 1.92, leaf_z), closed)
		for band in 7:
			a.box("edge" if band % 2 == 0 else "steel", Vector3(0.038, 0.065, 2.37), Vector3(PORTAL_X + 0.12, 0.36 + band * 0.49, leaf_z))
		a.box("yellow", Vector3(0.042, 0.08, 2.38), Vector3(PORTAL_X + 0.125, 0.22, leaf_z))
		a.box("edge", Vector3(0.058, 3.06, 0.19), Vector3(PORTAL_X + 0.137, 1.89, leaf_z - side * 1.00))

		a.box("walk", Vector3(18.4, 0.17, 3.4), Vector3(6.8, -0.077, side * 7.0), true)
		a.box("edge", Vector3(18.4, 0.10, 0.16), Vector3(6.8, 0.035, side * 5.35))
		for x in range(0, 16, 2):
			a.box("steel", Vector3(0.028, 0.012, 3.25), Vector3(x, 0.014, side * 7.0))
		for x: float in [0.35, 4.6, 8.85, 13.1]:
			a.box("iron_armor", Vector3(0.25, 0.048, 0.24), Vector3(x, 0.024, side * 2.42))
			a.box("cool", Vector3(0.15, 0.014, 0.10), Vector3(x, 0.054, side * 2.42))

		# Flush curbside subterranean furnace grate in forecourt drainage channel (`solid = false`)
		var gz := side * 4.88
		a.box("iron_armor", Vector3(3.10, 0.014, 0.66), Vector3(6.4, 0.007, gz))
		a.box("furnace_core", Vector3(2.86, 0.010, 0.48), Vector3(6.4, 0.013, gz))
		for gi in 18:
			a.box("edge" if gi % 4 == 0 else "iron_armor", Vector3(0.055, 0.016, 0.56), Vector3(4.96 + gi * 0.17, 0.023, gz))
		a.light(Vector3(6.4, 0.45, gz), Color("ff5a1f"), 1.35, 5.2)

	for side: float in [-1.0, 1.0]:
		a.plaque(Vector3(PORTAL_X + side * 0.48, 4.14, 0), side * PI * 0.5, "SURFACE ACCESS", 4.65)
	a.light(Vector3(PORTAL_X + 0.47, 3.83, 0), Color("9ad4ff"), 2.25, 11.5)
	return apron
