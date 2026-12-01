extends RefCounted
## Automatic multi-level skybridges between neighbouring towers.
##
## Bridges are generated inside each 250 m chunk from the final lot list, so
## they never depend on loading order.  Deck, side rails, underside truss and a
## neon light strip are accumulated per material (3 meshes per chunk).
## Heights are chosen 30–200 m but keep 20 m clearance from the player's main
## route height, and never cut the traffic corridors published in ARCH.md.

const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const IDENTITY := Transform3D.IDENTITY
const NEON := [
	Color(0.95, 0.68, 0.34), Color(0.22, 0.68, 0.64), Color(0.62, 0.20, 0.38),
]
const ROUTE_CLEAR_Y := 77.0
const ROUTE_CLEAR_HALF := 20.0
static var last_actual := 0
static var last_records: Array = []


static func build(lots: Array, detail: int, neighbors: Array = [], focus_m := Vector3.INF) -> Array:
	last_actual = 0
	last_records.clear()
	var geos := {}
	if lots.size() < 2:
		return []
	var made := 0
	var limit := 8 if detail == 1 else 2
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
			if gap < -1.0 or gap > 82.0:
				continue
			pairs.append([d, i, j, 0])
	# Cross-chunk street bridges.  `neighbors` only contains lots from the
	# east/south chunks so each pair is owned by exactly one chunk.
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
			if gap < -1.0 or gap > 82.0:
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
		var hmax := minf(ha, hb) - 14.0
		if hmax < 34.0:
			continue
		var dir := Vector3(cb.x - ca.x, 0, cb.z - ca.z).normalized()
		var ya := _ray_half(ca, a["footprint"], dir)
		var yb := _ray_half(cb, b["footprint"], dir)
		var start := ca + dir * (ya + 1.0)
		var end := cb - dir * (yb + 1.0)
		var length := start.distance_to(end)
		if length < 6.0 or length > 108.0:
			continue
		var mid := (start + end) * 0.5
		var levels := 1 if detail == 0 else 2 + int(abs(int(a["seed"]) + int(b["seed"])) % 3)
		var base_y := clampf(rng_height(a, b), 32.0, minf(200.0, hmax))
		var step := 26.0 if detail == 0 else clampf(hmax * 0.13, 22.0, 38.0)
		var built := 0
		for k in levels:
			var y := base_y + step * float(k)
			if y > hmax or y > 200.0:
				break
			if not _clear(mid, y):
				continue
			_add_bridge(geos, start, end, y, length, detail, a, b)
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


static func rng_height(a: Dictionary, b: Dictionary) -> float:
	var s := int(a["seed"]) ^ (int(b["seed"]) << 7)
	var f := float(absi(s % 997)) / 997.0
	return 34.0 + f * 120.0


static func _clear(mid: Vector3, y: float) -> bool:
	if absf(y - ROUTE_CLEAR_Y) < ROUTE_CLEAR_HALF and Lots.ROUTE_RECT.grow(60.0).has_point(Vector2(mid.x, mid.z)):
		return false
	for cor in Lots.CORRIDORS:
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			if Lots._dist_point_seg(Vector2(mid.x, mid.z), pts[i], pts[i + 1]) < float(cor["half"]) + 4.0:
				if absf(y - float(cor["y"])) < 14.0:
					return false
	return true


static func _add_bridge(geos: Dictionary, start: Vector3, end: Vector3, y: float,
		length: float, detail: int, a: Dictionary, b: Dictionary) -> void:
	var mid := (start + end) * 0.5
	var dir := (end - start)
	dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.z, dir.x)
	var basis := Basis(Vector3.UP, yaw)
	var width := 3.6 + float(absi(int(a["seed"]) + int(b["seed"])) % 5) * 0.7
	last_records.append({"start": start, "end": end, "y": y, "width": width})
	_geo(geos, "metal").add_box(Vector3(length + 3.0, 1.25, width), mid + Vector3(0, y, 0), yaw)
	if detail == 0:
		_geo(geos, "neon").add_box(Vector3(length, 0.16, 0.16),
			mid + basis * Vector3(0, 0, width * 0.5) + Vector3(0, y - 0.8, 0),
			yaw, NEON[absi(int(a["seed"])) % NEON.size()])
		return
	for s in [-1.0, 1.0]:
		var off := basis * Vector3(0, 0, s * (width * 0.5 - 0.08))
		_geo(geos, "metal").add_box(Vector3(length + 2.0, 1.05, 0.16), mid + off + Vector3(0, y + 1.05, 0), yaw)
		_geo(geos, "metal").add_box(Vector3(length + 2.0, 0.10, 0.30), mid + off + Vector3(0, y + 1.62, 0), yaw)
	for s in [-0.36, 0.0, 0.36]:
		var off := basis * Vector3(0, 0, s * width)
		_geo(geos, "metal").add_box(Vector3(length, 0.45, 0.36), mid + off + Vector3(0, y - 0.9, 0), yaw)
	for e in [start, end]:
		var ep: Vector3 = e
		_geo(geos, "concrete").add_box(Vector3(2.2, 3.4, width + 1.0), ep + Vector3(0, y, 0), yaw)
	var tint: Color = NEON[absi(int(b["seed"])) % NEON.size()]
	_geo(geos, "neon").add_box(Vector3(length + 1.0, 0.16, 0.16),
		mid + basis * Vector3(0, 0, width * 0.5 + 0.02) + Vector3(0, y - 0.55, 0), yaw, tint)
	for e in [start, end]:
		var ep: Vector3 = e
		var inward := (mid - ep).normalized()
		_geo(geos, "metal").add_box(Vector3(1.2, 2.8, 2.0), ep + inward * 1.2 + Vector3(0, y, 0), yaw)
