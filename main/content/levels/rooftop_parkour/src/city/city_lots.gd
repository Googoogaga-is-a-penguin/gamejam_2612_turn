extends RefCounted
## Deterministic lot planner for the rooftop_parkour city.
##
## Coordinates here are METRES.  A 250 m chunk is split into 3x3 blocks, each
## block recursively split into parcels with alleys.  Lots are rejected inside
## the player route corridor, the river band, the central tower disc and every
## traffic corridor published in ARCH.md.  The result is a dense but navigable
## street grid with no fly-through collisions.

const CHUNK := 250.0
const CITY_X0 := -2000.0
const CITY_Z0 := 0.0
const CITY_X1 := 2000.0
const CITY_Z1 := 6000.0
const CX_COUNT := 16
const CZ_COUNT := 24
const RIVER_Z0 := 2000.0
const RIVER_Z1 := 3000.0

const ROUTE_RECT := Rect2(-120.0, 1700.0, 240.0, 320.0)
const TOWER_C := Vector2(0.0, 5450.0)
const TOWER_R := 250.0

# Traffic corridors from ARCH.md.  half = half width in metres; y = vehicle height.
const CORRIDORS := [
	{"half": 40.0, "y": 62.0, "pts": [Vector2(-2200, 2000), Vector2(-300, 2000), Vector2(300, 2000), Vector2(600, 2040), Vector2(700, 2300), Vector2(720, 2800), Vector2(650, 3150)]},
	{"half": 40.0, "y": 64.0, "pts": [Vector2(650, 3150), Vector2(350, 3250), Vector2(450, 3500), Vector2(420, 4000), Vector2(150, 4300), Vector2(-250, 4330), Vector2(-480, 4100), Vector2(-450, 3600), Vector2(-380, 3280), Vector2(-650, 3150), Vector2(-680, 3076), Vector2(680, 3076), Vector2(650, 3150)]},
	{"half": 25.0, "y": 100.0, "pts": [Vector2(-850, 3150), Vector2(-850, 4700)]},
	{"half": 25.0, "y": 110.0, "pts": [Vector2(-1100, 3150), Vector2(-1100, 4700)]},
	{"half": 30.0, "y": 150.0, "pts": [Vector2(-1800, 4900), Vector2(1800, 4900)]},
	{"half": 24.0, "y": 120.0, "pts": [Vector2(0, 4700), Vector2(250, 4500), Vector2(350, 4200), Vector2(0, 4000), Vector2(-350, 4200), Vector2(-250, 4500), Vector2(0, 4700)]},
]

static var _hash_cache := {}


static func chunk_origin(cx: int, cz: int) -> Vector3:
	return Vector3(CITY_X0 + float(cx) * CHUNK, 0.0, CITY_Z0 + float(cz) * CHUNK)


static func chunk_rect(cx: int, cz: int) -> Rect2:
	return Rect2(CITY_X0 + float(cx) * CHUNK, CITY_Z0 + float(cz) * CHUNK, CHUNK, CHUNK)


static func is_river_chunk(cx: int, cz: int) -> bool:
	return cz >= 8 and cz <= 11


static func is_active(cx: int, cz: int) -> bool:
	if cx < 0 or cx >= CX_COUNT or cz < 0 or cz >= CZ_COUNT:
		return false
	return not is_river_chunk(cx, cz)


static func is_active_point(x: float, z: float) -> bool:
	return x > CITY_X0 and x < CITY_X1 and z > CITY_Z0 and z < CITY_Z1 \
		and (z < RIVER_Z0 or z > RIVER_Z1)


static func chunk_seed(cx: int, cz: int) -> int:
	var key := (cx & 0xffff) | ((cz & 0xffff) << 16)
	if _hash_cache.has(key):
		return _hash_cache[key]
	var h: int = (cx * 374761393 + cz * 668265263 + 1442695041) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	if h < 0:
		h = -h
	_hash_cache[key] = h
	return h


static func plan_chunk(cx: int, cz: int, detail: int) -> Dictionary:
	var origin := chunk_origin(cx, cz)
	var rng := RandomNumberGenerator.new()
	rng.seed = chunk_seed(cx, cz)
	var lots: Array = []
	var plazas: Array = []
	var rect := Rect2(origin.x, origin.z, CHUNK, CHUNK)
	var inner := rect.grow(-10.0)
	var street := 9.0
	var cell := (inner.size.x - street * 2.0) / 3.0
	var cell_z := (inner.size.y - street * 2.0) / 3.0
	for by in 3:
		for bx in 3:
			var block := Rect2(
				inner.position.x + bx * (cell + street),
				inner.position.y + by * (cell_z + street),
				cell, cell_z)
			# occasional whole-block plaza or tower court
			var roll := rng.randf()
			if roll < 0.055:
				plazas.append(block.grow(-1.0))
				continue
			var parcels := _split_block(block, rng, 0 if detail == 0 else (1 if roll < 0.55 else 2))
			for p in parcels:
				var pr: Rect2 = p
				var shr := pr.grow(-rng.randf_range(0.4, 1.6))
				if shr.size.x < 11.0 or shr.size.y < 11.0:
					continue
				# parcels whose footprint is a sliver get used as a forecourt
				if shr.size.x / shr.size.y > 2.4 or shr.size.y / shr.size.x > 2.4:
					if rng.randf() < 0.5:
						plazas.append(shr)
						continue
				var c := shr.get_center()
				var footprint := shr.size
				var zone := "lower" if c.y < RIVER_Z0 else "upper"
				var height := _height_for(zone, c.x, c.y, rng)
				var style := _style_for(zone, height, rng)
				var lot := {
					"center": Vector3(c.x, 0.0, c.y),
					"footprint": footprint,
					"height": height,
					"seed": rng.randi() & 0x7fffffff,
					"zone": zone,
					"style": style,
				}
				if _blocked(Vector2(c.x, c.y), footprint, height):
					plazas.append(shr)
					continue
				lots.append(lot)
	return {
		"cx": cx, "cz": cz, "origin": origin, "rect": rect,
		"seed": chunk_seed(cx, cz), "lots": lots, "plazas": plazas,
		"detail": detail, "keep": true,
	}


static func _split_block(rect: Rect2, rng: RandomNumberGenerator, depth: int) -> Array:
	if depth <= 0:
		return [rect]
	var out: Array = []
	if rng.randf() < 0.5:
		out = _split_axis(rect, rng, true)
	else:
		out = _split_axis(rect, rng, false)
	var final: Array = []
	for r in out:
		if depth > 1 and r.size.x > 24.0 and r.size.y > 24.0 and rng.randf() < 0.72:
			final.append_array(_split_block(r, rng, depth - 1))
		else:
			final.append(r)
	return final


static func _split_axis(rect: Rect2, rng: RandomNumberGenerator, vertical: bool) -> Array:
	var gap := rng.randf_range(2.4, 5.2)
	var f := rng.randf_range(0.38, 0.62)
	if vertical and rect.size.x > 22.0:
		var w := (rect.size.x - gap) * f
		return [
			Rect2(rect.position.x, rect.position.y, w, rect.size.y),
			Rect2(rect.position.x + w + gap, rect.position.y, rect.size.x - w - gap, rect.size.y),
		]
	elif not vertical and rect.size.y > 22.0:
		var h := (rect.size.y - gap) * f
		return [
			Rect2(rect.position.x, rect.position.y, rect.size.x, h),
			Rect2(rect.position.x, rect.position.y + h + gap, rect.size.x, rect.size.y - h - gap),
		]
	return [rect]


static func _height_for(zone: String, x: float, z: float, rng: RandomNumberGenerator) -> float:
	var ax := clampf(absf(x) / 2000.0, 0.0, 1.0)
	var edge := 1.0 - smoothstep(0.60, 1.0, ax)
	var h := 40.0
	if zone == "lower":
		var t := clampf((z - 900.0) / 1100.0, 0.0, 1.0)
		h = lerpf(34.0, 255.0, smoothstep(0.0, 1.0, t))
		h *= lerpf(0.58, 1.0, edge)
		# downtown massing near the river
		h *= 0.78 + 0.42 * smoothstep(0.25, 1.0, edge)
		if rng.randf() < 0.075:
			h *= rng.randf_range(1.45, 1.95)
		h *= rng.randf_range(0.62, 1.30)
	else:
		var t := clampf((z - 3000.0) / 2400.0, 0.0, 1.0)
		h = lerpf(165.0, 395.0, smoothstep(0.0, 1.0, t))
		h *= lerpf(0.55, 1.0, edge)
		var d := Vector2(x, z).distance_to(TOWER_C)
		h += 185.0 * smoothstep(1100.0, 260.0, d)
		if rng.randf() < 0.07:
			h *= rng.randf_range(1.35, 1.75)
		h *= rng.randf_range(0.62, 1.30)
	return clampf(h, 18.0, 620.0)


static func _style_for(zone: String, height: float, rng: RandomNumberGenerator) -> int:
	if zone == "upper":
		if height > 230.0:
			return 7 if rng.randf() < 0.55 else (1 if rng.randf() < 0.55 else 4)
		if height > 110.0:
			return [1, 3, 4, 7, 2][rng.randi() % 5]
		return [0, 2, 3, 5, 6][rng.randi() % 5]
	if height > 150.0:
		return [1, 3, 4, 2][rng.randi() % 4]
	return [0, 2, 3, 5, 6, 3][rng.randi() % 6]


static func _blocked(c: Vector2, footprint: Vector2, height: float) -> bool:
	var half_diag := footprint.length() * 0.5
	if not is_active_point(c.x, c.y):
		return true
	if c.y > RIVER_Z0 and c.y < RIVER_Z1:
		return true
	if absf(c.x) > CITY_X1 - 8.0:
		return true
	# main player route + spawn approach
	if ROUTE_RECT.grow(half_diag).has_point(c):
		return true
	# central tower clear disc
	if c.distance_to(TOWER_C) < TOWER_R + half_diag + 20.0:
		return true
	# published traffic corridors (2D keep-out)
	for cor in CORRIDORS:
		var pts: Array = cor["pts"]
		var reach: float = float(cor["half"]) + half_diag
		for i in pts.size() - 1:
			if _dist_point_seg(c, pts[i], pts[i + 1]) < reach:
				return true
		if pts.size() == 1 and c.distance_to(pts[0]) < reach:
			return true
	return false


static func _dist_point_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)
