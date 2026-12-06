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

# Traffic corridors (metres).  half = symmetric clearance radius around centerline; y = deck height.
const CORRIDORS := [
	{"half": 58.0, "y": 62.0, "pts": [Vector2(-2200, 2016), Vector2(-300, 2016), Vector2(300, 2016), Vector2(560, 2025), Vector2(660, 2100), Vector2(700, 2250), Vector2(720, 2500), Vector2(765, 2750), Vector2(805, 2960), Vector2(805, 3075), Vector2(765, 3140), Vector2(650, 3150)]},
	{"half": 58.0, "y": 62.0, "pts": [Vector2(-680, 3105), Vector2(-740, 2800), Vector2(-750, 2400), Vector2(-720, 2090), Vector2(-690, 2015), Vector2(-650, 2016)]},
	{"half": 58.0, "y": 64.0, "pts": [Vector2(650, 3150), Vector2(560, 3205), Vector2(350, 3250), Vector2(450, 3500), Vector2(440, 3750), Vector2(420, 4000), Vector2(300, 4180), Vector2(150, 4300), Vector2(-50, 4325), Vector2(-250, 4330), Vector2(-400, 4230), Vector2(-480, 4100), Vector2(-470, 3850), Vector2(-450, 3600), Vector2(-420, 3420), Vector2(-380, 3280), Vector2(-500, 3240), Vector2(-660, 3175), Vector2(-680, 3125), Vector2(-650, 3105), Vector2(0, 3105), Vector2(650, 3105), Vector2(680, 3125), Vector2(650, 3150)]},
	{"half": 46.0, "y": 120.0, "pts": [Vector2(0, 4700), Vector2(250, 4500), Vector2(350, 4200), Vector2(0, 4000), Vector2(-350, 4200), Vector2(-250, 4500), Vector2(0, 4700)]},
	{"half": 44.0, "y": 180.0, "pts": [Vector2(0, 4700), Vector2(0, 5450)]},
	{"half": 36.0, "y": 100.0, "pts": [Vector2(-850, 3080), Vector2(-850, 4760), Vector2(-1100, 4760), Vector2(-1100, 3080), Vector2(-850, 3080)]},
	{"half": 36.0, "y": 112.0, "pts": [Vector2(880, 3080), Vector2(880, 4760), Vector2(1120, 4760), Vector2(1120, 3080), Vector2(880, 3080)]},
	{"half": 42.0, "y": 150.0, "pts": [Vector2(-1880, 4930), Vector2(1880, 4930)]},
	{"half": 42.0, "y": 132.0, "pts": [Vector2(-1540, 3690), Vector2(1540, 3690)]},
]

const UPPER_CORRIDOR_DETAIL_PATH := "res://rooftop_parkour/src/city/upper/upper_corridor_detail.gd"
static var _box_cache := {}
static var _corridor_detail_script = null
static var _corridor_detail_checked := false
static var _landmark_boxes_cache: Array = []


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
	var h: int = (cx * 374761393 + cz * 668265263 + 1442695041) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	if h < 0:
		h = -h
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
	var is_up_chunk := origin.z >= RIVER_Z1
	for by in 3:
		for bx in 3:
			var block := Rect2(
				inner.position.x + bx * (cell + street),
				inner.position.y + by * (cell_z + street),
				cell, cell_z)
			# occasional whole-block plaza or tower court
			var roll := rng.randf()
			if roll < (0.025 if is_up_chunk else 0.055):
				plazas.append(block.grow(-1.0))
				continue
			var split_depth := (0 if roll < 0.42 else 1) if is_up_chunk else (1 if roll < 0.55 else 2)
			var parcels := _split_block(block, rng, split_depth)
			var added := 0
			for p in parcels:
				if _try_append_parcel(p, is_up_chunk, rng, lots, plazas):
					added += 1
			if added == 0 and is_up_chunk and split_depth == 0:
				var fallback_parcels := _split_block(block, rng, 1)
				for fp_r in fallback_parcels:
					_try_append_parcel(fp_r, is_up_chunk, rng, lots, plazas)
	return {
		"cx": cx, "cz": cz, "origin": origin, "rect": rect,
		"seed": chunk_seed(cx, cz), "lots": lots, "plazas": plazas,
		"detail": 1 if origin.z >= RIVER_Z1 else detail, "keep": true,
	}


static func _try_append_parcel(p: Rect2, is_up_chunk: bool, rng: RandomNumberGenerator,
		lots: Array, plazas: Array) -> bool:
	var shr := p.grow(-rng.randf_range(0.2, 0.8) if is_up_chunk else -rng.randf_range(0.4, 1.6))
	if shr.size.x < 11.0 or shr.size.y < 11.0:
		return false
	var aspect_lim := 3.2 if is_up_chunk else 2.4
	var sliver_p := 0.25 if is_up_chunk else 0.5
	if shr.size.x / shr.size.y > aspect_lim or shr.size.y / shr.size.x > aspect_lim:
		if rng.randf() < sliver_p:
			plazas.append(shr)
			return false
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
		return false
	lots.append(lot)
	return true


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
		if z < 3120.0:
			var t_front := clampf((z - 3000.0) / 120.0, 0.0, 1.0)
			var f_edge := 1.0 - smoothstep(0.68, 1.0, ax)
			h = lerpf(62.0, 128.0, smoothstep(0.0, 1.0, t_front)) * lerpf(0.72, 1.0, f_edge)
			h *= rng.randf_range(0.75, 1.25)
			return clampf(h, 48.0, 185.0)
		var t := clampf((z - 3100.0) / 1800.0, 0.0, 1.0)
		var u_edge := 1.0 - smoothstep(0.68, 1.0, ax)
		h = lerpf(155.0, 445.0, pow(t, 0.55)) * lerpf(0.72, 1.0, u_edge)
		var d := Vector2(x, z).distance_to(TOWER_C)
		h += 180.0 * smoothstep(1150.0, 260.0, d)
		if rng.randf() < 0.22:
			h *= rng.randf_range(1.32, 1.72)
		h *= rng.randf_range(0.74, 1.28)
		return clampf(h, 85.0, 610.0)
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
	# Upper riverfront landmark strip (the "Bund" row) is hand-built by
	# city_landmarks.gd; keep procedural towers out of the mall footprints.
	# The promenade behind them stays buildable with low-rise roofs under the
	# upper traffic loop, so the district has no hard empty seam.
	if c.y > 2996.0 and c.y < 3048.0 and absf(c.x) < 820.0:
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
		var reach: float = float(cor["half"]) + half_diag + 6.0
		var hit := false
		for i in pts.size() - 1:
			if _dist_point_seg(c, pts[i], pts[i + 1]) < reach:
				hit = true
				break
		if not hit and pts.size() == 1 and c.distance_to(pts[0]) < reach:
			hit = true
		if hit:
			# Low roofs may sit under a traffic corridor only with generous vertical clearance.
			if height < float(cor["y"]) - 14.0:
				continue
			return true
	return false


static func is_segment_clear_of_corridors(a: Vector2, b: Vector2, y: float,
		margin_h := 12.0, margin_y := 18.0) -> bool:
	for k in 5:
		var t := float(k) * 0.25
		var p := a.lerp(b, t)
		for cor in CORRIDORS:
			if absf(y - float(cor["y"])) >= margin_y:
				continue
			var reach: float = float(cor["half"]) + margin_h
			var pts: Array = cor["pts"]
			for i in pts.size() - 1:
				if _dist_point_seg(p, pts[i], pts[i + 1]) < reach:
					return false
	return true


static func get_landmark_boxes_m() -> Array:
	if not _landmark_boxes_cache.is_empty():
		return _landmark_boxes_cache
	# Matches city_landmarks.gd (scaled vertically by V_SCALE = 1.4, BANK_Z = 3006.0)
	# and central.gd (shaft rises to y = 654.0 m below DECK_Y = 660.0 m).
	var out: Array = [
		# 1. XS[0] = -640: Atrium mall podium, barrel atrium, twin towers
		{"cx": -640.0, "cz": 3028.0, "hx": 99.0, "hz": 22.0, "y0": 0.0, "y1": 68.0},
		{"cx": -640.0, "cz": 3028.0, "hx": 25.0, "hz": 22.0, "y0": 0.0, "y1": 97.0},
		{"cx": -718.0, "cz": 3028.0, "hx": 14.5, "hz": 14.5, "y0": 0.0, "y1": 258.0},
		{"cx": -562.0, "cz": 3028.0, "hx": 14.5, "hz": 14.5, "y0": 0.0, "y1": 258.0},
		# 2. XS[1] = -320: Terraced mall podium + east tower
		{"cx": -320.0, "cz": 3026.0, "hx": 87.0, "hz": 22.0, "y0": 0.0, "y1": 70.0},
		{"cx": -250.0, "cz": 3024.0, "hx": 15.5, "hz": 15.5, "y0": 0.0, "y1": 226.0},
		# 3. XS[2] = 0: Aethel Global HQ podium, twin towers, central wide tower, upper spire & mast
		{"cx": 0.0, "cz": 3028.0, "hx": 93.0, "hz": 23.0, "y0": 0.0, "y1": 70.0},
		{"cx": -55.0, "cz": 3028.0, "hx": 24.5, "hz": 18.0, "y0": 0.0, "y1": 257.0},
		{"cx": 55.0, "cz": 3028.0, "hx": 24.5, "hz": 18.0, "y0": 0.0, "y1": 257.0},
		{"cx": 0.0, "cz": 3026.0, "hx": 62.0, "hz": 18.0, "y0": 0.0, "y1": 162.0},
		{"cx": 0.0, "cz": 3028.0, "hx": 32.0, "hz": 16.0, "y0": 0.0, "y1": 319.0},
		{"cx": 0.0, "cz": 3028.0, "hx": 3.0, "hz": 3.0, "y0": 318.0, "y1": 383.0},
		# 4. XS[3] = 320: Dome store podium, dome, rear office tower
		{"cx": 320.0, "cz": 3026.0, "hx": 79.0, "hz": 22.0, "y0": 0.0, "y1": 59.0},
		{"cx": 320.0, "cz": 3026.0, "hx": 26.0, "hz": 26.0, "y0": 0.0, "y1": 128.0},
		{"cx": 320.0, "cz": 3042.0, "hx": 21.5, "hz": 14.5, "y0": 0.0, "y1": 226.0},
		# 5. XS[4] = 640: Curved canal mall podium + twisted tower
		{"cx": 640.0, "cz": 3029.0, "hx": 89.0, "hz": 24.0, "y0": 0.0, "y1": 65.0},
		{"cx": 708.0, "cz": 3026.0, "hx": 16.5, "hz": 16.5, "y0": 0.0, "y1": 232.0},
		# High skybridges crossing above the z=3105 loop
		{"cx": -600.0, "cz": 3092.0, "hx": 3.5, "hz": 52.0, "y0": 101.5, "y1": 110.0},
		{"cx": -310.0, "cz": 3092.0, "hx": 4.0, "hz": 52.0, "y0": 112.7, "y1": 121.1},
		{"cx": 0.0, "cz": 3092.0, "hx": 5.0, "hz": 52.0, "y0": 107.1, "y1": 115.5},
		{"cx": 300.0, "cz": 3092.0, "hx": 3.5, "hz": 52.0, "y0": 118.3, "y1": 126.7},
		{"cx": 670.0, "cz": 3092.0, "hx": 4.0, "hz": 52.0, "y0": 104.3, "y1": 112.7},
		{"cx": -600.0, "cz": 3140.0, "hx": 4.0, "hz": 4.0, "y0": 0.0, "y1": 103.6},
		{"cx": -310.0, "cz": 3140.0, "hx": 4.0, "hz": 4.0, "y0": 0.0, "y1": 114.8},
		{"cx": 0.0, "cz": 3140.0, "hx": 4.0, "hz": 4.0, "y0": 0.0, "y1": 109.2},
		{"cx": 300.0, "cz": 3140.0, "hx": 4.0, "hz": 4.0, "y0": 0.0, "y1": 120.4},
		# Central Tower shaft (deck bottom is at 654m, landing pad at 660m)
		{"cx": 0.0, "cz": 5450.0, "hx": 36.0, "hz": 36.0, "y0": 0.0, "y1": 654.0},
	]
	if not _corridor_detail_checked:
		_corridor_detail_checked = true
		if ResourceLoader.exists(UPPER_CORRIDOR_DETAIL_PATH):
			_corridor_detail_script = load(UPPER_CORRIDOR_DETAIL_PATH)
	if _corridor_detail_script != null and _corridor_detail_script.has_method("get_corridor_framing_boxes_m"):
		out.append_array(_corridor_detail_script.call("get_corridor_framing_boxes_m"))
	_landmark_boxes_cache = out
	return out


static func chunk_boxes_m(cx: int, cz: int, detail := 1) -> Array:
	var det_use := 1 if chunk_origin(cx, cz).z >= RIVER_Z1 else detail
	var key := (cx & 0xfff) | ((cz & 0xfff) << 12) | ((det_use & 3) << 24)
	if _box_cache.has(key):
		return _box_cache[key]
	var out: Array = []
	if is_active(cx, cz):
		var plan := plan_chunk(cx, cz, det_use)
		for lot in plan.get("lots", []):
			var c: Vector3 = lot["center"]
			var fp: Vector2 = lot["footprint"]
			var h: float = float(lot["height"])
			# Upper-city tall towers carry architectural crowns/lanterns/pylons rising ~16-28m above h.
			if String(lot.get("zone", "")) == "upper" and h >= 170.0:
				h += 22.0
			out.append({
				"cx": c.x, "cz": c.z,
				"hx": fp.x * 0.5, "hz": fp.y * 0.5,
				"y0": 0.0, "y1": h,
			})
	_box_cache[key] = out
	return out


static func get_building_boxes_near_m(pos_m: Vector3, radius_m: float, detail := 1) -> Array:
	var out: Array = []
	var cx0 := maxi(0, int(floor((pos_m.x - radius_m - CITY_X0) / CHUNK)))
	var cx1 := mini(CX_COUNT - 1, int(floor((pos_m.x + radius_m - CITY_X0) / CHUNK)))
	var cz0 := maxi(0, int(floor((pos_m.z - radius_m - CITY_Z0) / CHUNK)))
	var cz1 := mini(CZ_COUNT - 1, int(floor((pos_m.z + radius_m - CITY_Z0) / CHUNK)))
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			for b in chunk_boxes_m(cx, cz, detail):
				var dx: float = maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
				var dz: float = maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
				if dx * dx + dz * dz <= radius_m * radius_m:
					out.append(b)
	for b in get_landmark_boxes_m():
		var dx2: float = maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
		var dz2: float = maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
		if dx2 * dx2 + dz2 * dz2 <= radius_m * radius_m:
			out.append(b)
	return out


static func _dist_point_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)
