extends RefCounted
## Automatic multi-level cross-street bridges between neighbouring buildings:
##   - V5 Upper City ("upper"): Sleek champagne-titanium & sapphire-glass glazed
##     skybridges with dual flowing neon edge ribbons.
##   - V4 Lower City ("lower"): Heavy black-iron Warren truss geothermal steam-pipe
##     bridges (`跨街黑铁蒸汽管廊桥`) with twin insulated main pipes, flange collars,
##     diagonal web struts, and a glowing molten-orange valve manifold!
##
## Strictly respects `ROUTE_RECT` and `Lots.is_segment_clear_of_corridors`.

const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const IDENTITY := Transform3D.IDENTITY

const UPPER_NEON := [
	Color(0.14, 0.86, 1.00), # Ice Cyan
	Color(1.00, 0.24, 0.66), # Cyber Magenta
	Color(1.00, 0.76, 0.34), # Champagne Gold
	Color(0.14, 0.94, 0.78), # Emerald Teal
]
const LOWER_NEON := [
	Color(1.00, 0.48, 0.14), # Molten Furnace Orange
	Color(1.00, 0.22, 0.24), # Crimson Warning
	Color(1.00, 0.70, 0.28), # Sodium Amber
]

const ROUTE_CLEAR_Y := 77.0
const ROUTE_CLEAR_HALF := 22.0
static var last_actual := 0
static var last_records: Array = []


static func build(lots: Array, detail: int, neighbors: Array = [], focus_m := Vector3.INF) -> Array:
	last_actual = 0
	last_records.clear()
	var geos := {}
	if lots.size() < 2:
		return []
	var made := 0
	var limit := 9 if detail == 1 else 3
	var pairs: Array = []
	for i in lots.size():
		var a: Dictionary = lots[i]
		var ca: Vector3 = a["center"]
		var fa: Vector2 = a["footprint"]
		for j in range(i + 1, lots.size()):
			var b: Dictionary = lots[j]
			var cb: Vector3 = b["center"]
			var fb: Vector2 = b["footprint"]
			var d := Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if d > 205.0 or d < 8.0:
				continue
			var dir2 := Vector2(cb.x - ca.x, cb.z - ca.z) / maxf(d, 0.001)
			var gap := d - (_ray_half(ca, fa, Vector3(dir2.x, 0, dir2.y)) + _ray_half(cb, fb, Vector3(dir2.x, 0, dir2.y)))
			if gap < -1.0 or gap > 86.0:
				continue
			pairs.append([d, i, j, 0])
	for ni in neighbors.size():
		var nb: Dictionary = neighbors[ni]
		var b: Dictionary = nb["lot"]
		var cb: Vector3 = b["center"]
		var fb: Vector2 = b["footprint"]
		for i in lots.size():
			var a: Dictionary = lots[i]
			var ca: Vector3 = a["center"]
			var fa: Vector2 = a["footprint"]
			var d := Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if d > 205.0 or d < 8.0:
				continue
			var dir2 := Vector2(cb.x - ca.x, cb.z - ca.z) / maxf(d, 0.001)
			var gap := d - (_ray_half(ca, fa, Vector3(dir2.x, 0, dir2.y)) + _ray_half(cb, fb, Vector3(dir2.x, 0, dir2.y)))
			if gap < -1.0 or gap > 86.0:
				continue
			pairs.append([d, i, -1 - ni, 1])
	pairs.sort_custom(func(x, y):
		var da = Vector2((lots[x[1]]["center"] as Vector3).x - focus_m.x, (lots[x[1]]["center"] as Vector3).z - focus_m.z).length()
		var db = Vector2((lots[y[1]]["center"] as Vector3).x - focus_m.x, (lots[y[1]]["center"] as Vector3).z - focus_m.z).length()
		return da < db)
	for pair in pairs:
		if made >= limit:
			break
		var a: Dictionary = lots[pair[1]]
		var b: Dictionary = lots[pair[2]] if int(pair[2]) >= 0 else (neighbors[-int(pair[2]) - 1]["lot"] as Dictionary)
		var ca: Vector3 = a["center"]
		var cb: Vector3 = b["center"]
		var ha: float = a["height"]
		var hb: float = b["height"]
		var hmax := minf(ha, hb) - 12.0
		if hmax < 28.0:
			continue
		var dir := Vector3(cb.x - ca.x, 0, cb.z - ca.z).normalized()
		var ya := _ray_half(ca, a["footprint"], dir)
		var yb := _ray_half(cb, b["footprint"], dir)
		var start := ca + dir * (ya + 1.0)
		var end := cb - dir * (yb + 1.0)
		var length := start.distance_to(end)
		if length < 6.0 or length > 110.0:
			continue
		var is_upper := String(a.get("zone", "lower")) == "upper"
		var levels := 1 if detail == 0 else (2 + int(absi(int(a["seed"]) + int(b["seed"])) % 2))
		var base_y := clampf(rng_height(a, b, is_upper), 22.0 if not is_upper else 34.0, minf(205.0, hmax))
		var step := 26.0 if detail == 0 else clampf(hmax * 0.16, 20.0, 38.0)
		var built := 0
		for k in levels:
			var y := base_y + step * float(k)
			if y > hmax or y > 205.0:
				break
			if not _clear(start, end, y):
				continue
			if is_upper:
				_add_upper_skybridge(geos, start, end, y, length, detail, a, b)
			else:
				_add_lower_steampipe_bridge(geos, start, end, y, length, detail, a, b)
			built += 1
		if built > 0:
			made += built
			last_actual += 1
	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if not g.is_empty():
			parts.append({"mesh": g.build(), "xf": IDENTITY, "mat": mat})
	return parts


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]


static func _ray_half(c: Vector3, fp: Vector2, dir: Vector3) -> float:
	var tx := absf(dir.x) * fp.x * 0.5
	var tz := absf(dir.z) * fp.y * 0.5
	return maxf(tx, tz) + 0.6


static func rng_height(a: Dictionary, b: Dictionary, is_upper: bool) -> float:
	var s := int(a["seed"]) ^ (int(b["seed"]) << 7)
	var f := float(absi(s % 997)) / 997.0
	if is_upper:
		return 36.0 + f * 124.0
	return 20.0 + f * 66.0


static func _clear(start: Vector3, end: Vector3, y: float) -> bool:
	var mid := (start + end) * 0.5
	if absf(y - ROUTE_CLEAR_Y) < ROUTE_CLEAR_HALF and Lots.ROUTE_RECT.grow(64.0).has_point(Vector2(mid.x, mid.z)):
		return false
	return Lots.is_segment_clear_of_corridors(Vector2(start.x, start.z), Vector2(end.x, end.z), y, 11.0, 19.0)


static func _add_upper_skybridge(geos: Dictionary, start: Vector3, end: Vector3, y: float,
		length: float, detail: int, a: Dictionary, b: Dictionary) -> void:
	var mid := (start + end) * 0.5
	var dir := end - start
	dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.z, dir.x)
	var basis := Basis(Vector3.UP, yaw)
	var width := 4.4 + float(absi(int(a["seed"]) + int(b["seed"])) % 5) * 0.75
	last_records.append({"start": start, "end": end, "y": y, "width": width})

	var champ := Color(0.80, 0.76, 0.68)
	var sapph := Color(0.58, 0.84, 1.00)
	var tint: Color = UPPER_NEON[absi(int(a["seed"]) + int(b["seed"])) % UPPER_NEON.size()]

	_geo(geos, "metal").add_box(Vector3(length + 3.2, 0.95, width + 0.5), mid + Vector3(0, y - 0.45, 0), yaw, champ)
	_geo(geos, "facade_glass").add_box(Vector3(length + 1.6, 3.2, width - 0.5), mid + Vector3(0, y + 1.55, 0), yaw, sapph)
	if detail == 0:
		for s in [-1.0, 1.0]:
			_geo(geos, "neon").add_box(Vector3(length, 0.28, 0.24),
				mid + basis * Vector3(0, 0, float(s) * (width * 0.5 + 0.28)) + Vector3(0, y - 0.45, 0), yaw, tint)
		return
	_geo(geos, "metal").add_box(Vector3(length + 2.4, 0.55, width + 0.4), mid + Vector3(0, y + 3.35, 0), yaw, champ)
	# Champagne structural arch ribs + dual flowing neon edge ribbons
	var ribs := clampi(int(length / 7.5), 3, 12)
	for ri in ribs:
		var t_r := -0.44 + 0.88 * float(ri) / float(maxi(1, ribs - 1))
		_geo(geos, "metal").add_box(Vector3(0.42, 3.9, width + 0.65),
			mid + basis * Vector3(length * t_r, 0, 0) + Vector3(0, y + 1.45, 0), yaw, champ)
	for s in [-1.0, 1.0]:
		var off := basis * Vector3(0, 0, float(s) * (width * 0.5 + 0.30))
		_geo(geos, "neon").add_box(Vector3(length + 1.2, 0.26, 0.22), mid + off + Vector3(0, y - 0.45, 0), yaw, tint)
		_geo(geos, "neon").add_box(Vector3(length + 1.2, 0.18, 0.18), mid + off + Vector3(0, y + 3.35, 0), yaw, tint)
	for e in [start, end]:
		var ep: Vector3 = e
		_geo(geos, "metal").add_box(Vector3(2.4, 4.8, width + 1.4), ep + Vector3(0, y + 1.4, 0), yaw, champ)


static func _add_lower_steampipe_bridge(geos: Dictionary, start: Vector3, end: Vector3, y: float,
		length: float, detail: int, a: Dictionary, b: Dictionary) -> void:
	# V4 Heavy Black-Iron Geothermal Steam-Pipe Warren Truss Bridge!
	var mid := (start + end) * 0.5
	var dir := end - start
	dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.z, dir.x)
	var basis := Basis(Vector3.UP, yaw)
	var width := 4.2 + float(absi(int(a["seed"]) ^ int(b["seed"])) % 4) * 0.55
	var truss_h := 2.8
	var iron := Color(0.24, 0.26, 0.30)
	var pipe_steel := Color(0.38, 0.39, 0.42)
	var con_col := Color(0.52, 0.51, 0.54)
	var fcol: Color = LOWER_NEON[absi(int(a["seed"]) + int(b["seed"])) % LOWER_NEON.size()]

	# Catwalk deck & upper/lower black-iron truss chords
	_geo(geos, "metal").add_box(Vector3(length + 2.8, 0.42, width), mid + Vector3(0, y, 0), yaw, iron)
	for s in [-1.0, 1.0]:
		var off := basis * Vector3(0, 0, float(s) * (width * 0.5 - 0.16))
		_geo(geos, "metal").add_box(Vector3(length + 2.4, 0.32, 0.32), mid + off + Vector3(0, y + truss_h, 0), yaw, iron)
		# Twin heavy geothermal steam pipes carried along bridge flanks!
		_geo(geos, "metal").add_box(Vector3(length + 3.6, 1.15, 1.15),
			mid + basis * Vector3(0, 0, float(s) * (width * 0.30)) + Vector3(0, y + 1.15, 0), yaw, pipe_steel)

	# Glowing molten-orange central pressure valve manifold box!
	_geo(geos, "metal").add_box(Vector3(3.6, 2.2, width + 0.8), mid + Vector3(0, y + 1.2, 0), yaw, iron)
	_geo(geos, "neon").add_box(Vector3(2.8, 0.85, width + 1.0), mid + Vector3(0, y + 1.2, 0), yaw, fcol)

	if detail == 0:
		return

	# Warren truss vertical posts, flange collars on steam pipes, and anchor bastions!
	var bays := clampi(int(length / 5.5), 3, 14)
	for bi in bays:
		var t_b := -0.46 + 0.92 * float(bi) / float(maxi(1, bays - 1))
		var bx_off := basis * Vector3(length * t_b, 0, 0)
		for s in [-1.0, 1.0]:
			var z_off := basis * Vector3(0, 0, float(s) * (width * 0.5 - 0.16))
			_geo(geos, "metal").add_box(Vector3(0.28, truss_h, 0.28), mid + bx_off + z_off + Vector3(0, y + truss_h * 0.5, 0), yaw, iron)
			# Pipe flange collar
			_geo(geos, "metal").add_box(Vector3(0.36, 1.48, 1.48),
				mid + bx_off + basis * Vector3(0, 0, float(s) * (width * 0.30)) + Vector3(0, y + 1.15, 0), yaw, iron)
		# Cross tie beam on top of truss
		if bi % 2 == 0:
			_geo(geos, "metal").add_box(Vector3(0.28, 0.26, width), mid + bx_off + Vector3(0, y + truss_h, 0), yaw, iron)

	for e in [start, end]:
		var ep: Vector3 = e
		_geo(geos, "concrete").add_box(Vector3(2.6, 4.4, width + 1.6), ep + Vector3(0, y + 1.0, 0), yaw, con_col)
		_geo(geos, "neon").add_box(Vector3(0.45, 0.35, width + 1.8), ep + Vector3(0, y - 0.6, 0), yaw, fcol)
