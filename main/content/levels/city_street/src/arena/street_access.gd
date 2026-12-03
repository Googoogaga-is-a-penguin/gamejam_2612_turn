extends RefCounted
## Both maps use the same street coordinates for the surface-access doorway and forecourt.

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
	a.box("road", Vector3(20.8, 0.42, APRON_HALF_WIDTH * 2.0), Vector3(5.6, -0.21, 0), true)
	var apron := a.solids.back() as AABB
	a.box("steel", Vector3(2.7, 0.25, 7.2), Vector3(PORTAL_X - 0.88, 4.42, 0), true)
	a.box("cladding", Vector3(0.92, 0.68, 6.67), Vector3(PORTAL_X, 4.17, 0), true)
	a.box("steel", Vector3(0.76, 0.33, 5.1), Vector3(PORTAL_X, -0.157, 0), true)
	for side: float in [-1.0, 1.0]:
		a.box("steel", Vector3(13.2, 2.18, 0.33), Vector3(1.8, 1.09, side * 10.57), true)
		for x: float in [-3.2, 0.4, 4.0, 7.6]:
			a.box("edge", Vector3(0.18, 2.21, 0.47), Vector3(x, 1.105, side * 10.54))
			a.box("cool", Vector3(0.20, 0.061, 0.09), Vector3(x, 1.75, side * 10.31))
		a.box("concrete", Vector3(3.15, 4.64, 7.55), Vector3(PORTAL_X - 0.88, 2.32, side * 6.42), true)
		a.box("steel", Vector3(0.72, 3.91, 0.40), Vector3(PORTAL_X, 1.95, side * 2.62), true)
		for face: float in [-1.0, 1.0]:
			a.box("cool", Vector3(0.055, 3.42, 0.088), Vector3(PORTAL_X + face * 0.376, 1.94, side * 2.61))
			a.box("edge", Vector3(0.085, 0.92, 0.25), Vector3(PORTAL_X + face * 0.47, 1.38, side * 2.97))
			a.box("warning", Vector3(0.021, 0.15, 0.065), Vector3(PORTAL_X + face * 0.526, 1.55, side * 2.97))
		var leaf_z := side * (1.235 if closed else 3.88)
		a.box("cladding", Vector3(0.22, 3.84, 2.47), Vector3(PORTAL_X, 1.92, leaf_z), closed)
		for band in 7:
			a.box("steel", Vector3(0.034, 0.059, 2.37), Vector3(PORTAL_X + 0.12, 0.36 + band * 0.49, leaf_z))
		a.box("edge", Vector3(0.055, 3.06, 0.18), Vector3(PORTAL_X + 0.137, 1.89, leaf_z - side * 1.00))
		a.box("walk", Vector3(18.4, 0.17, 3.4), Vector3(6.8, -0.077, side * 7.0), true)
		a.box("edge", Vector3(18.4, 0.10, 0.16), Vector3(6.8, 0.035, side * 5.35))
		for x in range(0, 16, 2):
			a.box("steel", Vector3(0.028, 0.012, 3.25), Vector3(x, 0.014, side * 7.0))
		for x: float in [0.35, 4.6, 8.85, 13.1]:
			a.box("steel", Vector3(0.23, 0.048, 0.22), Vector3(x, 0.024, side * 2.42))
			a.box("cool", Vector3(0.14, 0.012, 0.095), Vector3(x, 0.054, side * 2.42))
	for side: float in [-1.0, 1.0]:
		a.plaque(Vector3(PORTAL_X + side * 0.48, 4.14, 0), side * PI * 0.5, "SURFACE ACCESS", 4.65)
	a.light(Vector3(PORTAL_X + 0.47, 3.83, 0), Color("b4dafa"), 2.12, 10.5)
	return apron
