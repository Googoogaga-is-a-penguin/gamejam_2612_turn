extends RefCounted
## Automatic multi-level cross-street bridges between neighbouring buildings:
##   - V5 Upper City ("upper"): Sleek champagne-titanium & sapphire-glass glazed
##     skybridges with dual flowing neon edge ribbons (supporting 140..440 m
##     high-altitude multi-level skybridges along the target car trajectory!).
##   - V4 Lower City ("lower"): Heavy black-iron Warren truss geothermal steam-pipe
##     bridges (`跨街黑铁蒸汽管廊桥`) with twin insulated main pipes, flange collars,
##     diagonal web struts, and a glowing molten-orange valve manifold!
##
## Strictly respects `ROUTE_RECT`, `Lots.is_segment_clear_of_corridors`, and
## 3D target-car trajectory / sloped ascent clearance.

const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const CorridorDetail = preload("res://rooftop_parkour/src/city/upper/upper_corridor_detail.gd")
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
	var out := build_with_records(lots, detail, neighbors, focus_m)
	last_actual = int(out.get("actual", 0))
	last_records = out.get("records", [])
	return out.get("parts", [])


static func build_with_records(lots: Array, detail: int, neighbors: Array = [], focus_m := Vector3.INF) -> Dictionary:
	var geos := {}
	var records: Array = []
	var actual := 0
	if lots.size() < 2:
		return {"parts": [], "records": records, "actual": 0}

	var is_upper_zone := String(lots[0].get("zone", "lower")) == "upper"
	var eff_detail := 1 if is_upper_zone else detail
	var any_corridor_near := false
	for l_chk in lots:
		if String(l_chk.get("zone", "lower")) == "upper":
			var c_chk: Vector3 = l_chk["center"]
			if CorridorDetail.is_near_target_trajectory(Vector2(c_chk.x, c_chk.z)):
				any_corridor_near = true
				break

	var made := 0
	var limit := (14 if any_corridor_near else 9) if eff_detail == 1 else (5 if any_corridor_near else 3)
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
			if d > 215.0 or d < 8.0:
				continue
			var dir2 := Vector2(cb.x - ca.x, cb.z - ca.z) / maxf(d, 0.001)
			var gap := d - (_ray_half(ca, fa, Vector3(dir2.x, 0, dir2.y)) + _ray_half(cb, fb, Vector3(dir2.x, 0, dir2.y)))
			if gap < -1.0 or gap > 94.0:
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
			if d > 215.0 or d < 8.0:
				continue
			var dir2 := Vector2(cb.x - ca.x, cb.z - ca.z) / maxf(d, 0.001)
			var gap := d - (_ray_half(ca, fa, Vector3(dir2.x, 0, dir2.y)) + _ray_half(cb, fb, Vector3(dir2.x, 0, dir2.y)))
			if gap < -1.0 or gap > 94.0:
				continue
			pairs.append([d, i, -1 - ni, 1])
	if is_upper_zone:
		pairs.sort_custom(func(x, y):
			if absf(float(x[0]) - float(y[0])) > 0.01:
				return float(x[0]) < float(y[0])
			return int(lots[x[1]]["seed"]) < int(lots[y[1]]["seed"]))
	else:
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
		if hmax < 28.0:
			continue
		var dir := Vector3(cb.x - ca.x, 0, cb.z - ca.z).normalized()
		var ya := _ray_half(ca, a["footprint"], dir)
		var yb := _ray_half(cb, b["footprint"], dir)
		var start := ca + dir * (ya + 1.0)
		var end := cb - dir * (yb + 1.0)
		var length := start.distance_to(end)
		if length < 6.0 or length > 116.0:
			continue
		var is_upper := String(a.get("zone", "lower")) == "upper"
		var mid_xz := Vector2((ca.x + cb.x) * 0.5, (ca.z + cb.z) * 0.5)
		var near_traj := is_upper and (
			CorridorDetail.is_near_target_trajectory(mid_xz)
			or CorridorDetail.is_near_target_trajectory(Vector2(ca.x, ca.z))
			or CorridorDetail.is_near_target_trajectory(Vector2(cb.x, cb.z)))

		# Lift the 205 m ceiling to 440 m for trajectory-adjacent upper-city towers!
		var y_cap := 440.0 if near_traj else 205.0
		var eff_top := minf(y_cap, hmax)
		var levels := 1 if eff_detail == 0 else (2 + int(absi(int(a["seed"]) + int(b["seed"])) % 2))
		if near_traj and eff_top >= 180.0 and eff_detail == 1:
			levels = mini(4, levels + 1)

		var candidate_ys: Array[float] = []
		var base_y := clampf(rng_height(a, b, is_upper), 22.0 if not is_upper else 34.0, minf(205.0, eff_top))
		var step := 26.0 if eff_detail == 0 else clampf(eff_top * 0.16, 20.0, 44.0)
		for k in levels:
			var y_std := base_y + step * float(k)
			if y_std <= eff_top:
				candidate_ys.append(y_std)

		# Dedicated high-altitude skybridge slots (140..440 m) along the high loop & ascent canyon!
		if near_traj and eff_top >= 145.0:
			var hi_seed := float(absi(int(a["seed"]) * 31 ^ int(b["seed"]) * 17) % 1000) / 1000.0
			var y_hi1 := lerpf(142.0, minf(285.0, eff_top), hi_seed)
			if _far_from_ys(y_hi1, candidate_ys, 24.0):
				candidate_ys.append(y_hi1)
			if eff_detail == 1 and eff_top >= 275.0:
				var y_hi2 := lerpf(265.0, eff_top, fposmod(hi_seed + 0.47, 1.0))
				if _far_from_ys(y_hi2, candidate_ys, 28.0):
					candidate_ys.append(y_hi2)

		var built := 0
		for y in candidate_ys:
			if made + built >= limit:
				break
			if y > eff_top or y > y_cap:
				continue
			# Pull start/end slightly deeper into tower shafts above 150 m so bridges anchor into tapered upper tiers
			var s_use := start
			var e_use := end
			if is_upper and y > 150.0:
				var inset_t := clampf((y - 140.0) / 340.0, 0.0, 0.32)
				s_use = ca + dir * (ya * (1.0 - inset_t))
				e_use = cb - dir * (yb * (1.0 - inset_t))
			var span_use := s_use.distance_to(e_use)
			if span_use < 6.0 or span_use > 122.0:
				continue
			if not _clear(s_use, e_use, y, near_traj):
				continue
			if is_upper:
				_add_upper_skybridge(geos, s_use, e_use, y, span_use, eff_detail, a, b, records)
			else:
				_add_lower_steampipe_bridge(geos, s_use, e_use, y, span_use, eff_detail, a, b)
			built += 1
		if built > 0:
			made += built
			actual += 1
	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if not g.is_empty():
			parts.append({"mesh": null, "arrays": g.build_arrays(), "xf": IDENTITY, "mat": mat})
	return {"parts": parts, "records": records, "actual": actual}


static func _far_from_ys(y: float, existing: Array[float], min_gap: float) -> bool:
	for ey in existing:
		if absf(y - ey) < min_gap:
			return false
	return true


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


static func _clear(start: Vector3, end: Vector3, y: float, check_traj := false) -> bool:
	var mid := (start + end) * 0.5
	if absf(y - ROUTE_CLEAR_Y) < ROUTE_CLEAR_HALF and Lots.ROUTE_RECT.grow(64.0).has_point(Vector2(mid.x, mid.z)):
		return false
	if not Lots.is_segment_clear_of_corridors(Vector2(start.x, start.z), Vector2(end.x, end.z), y, 12.0, 20.0):
		return false
	if check_traj or mid.z >= 3150.0:
		if not CorridorDetail.is_segment_clear_of_target_trajectory(start, end, y, 38.0):
			return false
	return true


static func _add_upper_skybridge(geos: Dictionary, start: Vector3, end: Vector3, y: float,
		length: float, _detail: int, a: Dictionary, b: Dictionary, records: Array = []) -> void:
	var mid := (start + end) * 0.5
	var dir := end - start
	dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.z, dir.x)
	var basis := Basis(Vector3.UP, yaw)
	var width := 4.4 + float(absi(int(a["seed"]) + int(b["seed"])) % 5) * 0.75
	if y >= 140.0:
		width += 0.6
	records.append({"start": start, "end": end, "y": y, "width": width})

	var champ := Color(0.80, 0.76, 0.68)
	var sapph := Color(0.58, 0.84, 1.00)
	var tint: Color = UPPER_NEON[absi(int(a["seed"]) + int(b["seed"])) % UPPER_NEON.size()]

	_geo(geos, "metal").add_box(Vector3(length + 3.2, 0.95, width + 0.5), mid + Vector3(0, y - 0.45, 0), yaw, champ)
	_geo(geos, "facade_glass").add_box(Vector3(length + 1.6, 3.2, width - 0.5), mid + Vector3(0, y + 1.55, 0), yaw, sapph)
	_geo(geos, "metal").add_box(Vector3(length + 2.4, 0.55, width + 0.4), mid + Vector3(0, y + 3.35, 0), yaw, champ)
	# Champagne structural arch ribs + dual flowing neon edge ribbons
	var ribs := clampi(int(length / 7.5), 3, 12)
	for ri in ribs:
		var t_r := -0.44 + 0.88 * float(ri) / float(maxi(1, ribs - 1))
		_geo(geos, "metal").add_box(Vector3(0.42, 3.9, width + 0.65),
			mid + basis * Vector3(length * t_r, 0, 0) + Vector3(0, y + 1.45, 0), yaw, champ)
	for s: float in [-1.0, 1.0]:
		var off := basis * Vector3(0, 0, float(s) * (width * 0.5 + 0.30))
		_geo(geos, "neon").add_box(Vector3(length + 1.2, 0.26, 0.22), mid + off + Vector3(0, y - 0.45, 0), yaw, tint)
		_geo(geos, "neon").add_box(Vector3(length + 1.2, 0.18, 0.18), mid + off + Vector3(0, y + 3.35, 0), yaw, tint)
	# High-altitude double-deck observation gallery & aviation warning beacon on y >= 140 m skybridges!
	if y >= 140.0:
		_geo(geos, "facade_glass").add_box(Vector3(length * 0.72, 1.65, width * 0.66), mid + Vector3(0, y + 4.45, 0), yaw, sapph)
		_geo(geos, "metal").add_box(Vector3(length * 0.74, 0.36, width * 0.72), mid + Vector3(0, y + 5.45, 0), yaw, champ)
		_geo(geos, "neon").add_box(Vector3(0.52, 0.52, 0.52), mid + Vector3(0, y + 5.90, 0), yaw, Color(1.0, 0.20, 0.26))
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

	_geo(geos, "metal").add_box(Vector3(length + 2.8, 0.42, width), mid + Vector3(0, y, 0), yaw, iron)
	for s: float in [-1.0, 1.0]:
		var off := basis * Vector3(0, 0, float(s) * (width * 0.5 - 0.16))
		_geo(geos, "metal").add_box(Vector3(length + 2.4, 0.32, 0.32), mid + off + Vector3(0, y + truss_h, 0), yaw, iron)
		_geo(geos, "metal").add_box(Vector3(length + 3.6, 1.15, 1.15),
			mid + basis * Vector3(0, 0, float(s) * (width * 0.30)) + Vector3(0, y + 1.15, 0), yaw, pipe_steel)

	_geo(geos, "metal").add_box(Vector3(3.6, 2.2, width + 0.8), mid + Vector3(0, y + 1.2, 0), yaw, iron)
	_geo(geos, "neon").add_box(Vector3(2.8, 0.85, width + 1.0), mid + Vector3(0, y + 1.2, 0), yaw, fcol)

	if detail == 0:
		return

	var bays := clampi(int(length / 5.5), 3, 14)
	for bi in bays:
		var t_b := -0.46 + 0.92 * float(bi) / float(maxi(1, bays - 1))
		var bx_off := basis * Vector3(length * t_b, 0, 0)
		for s: float in [-1.0, 1.0]:
			var z_off := basis * Vector3(0, 0, float(s) * (width * 0.5 - 0.16))
			_geo(geos, "metal").add_box(Vector3(0.28, truss_h, 0.28), mid + bx_off + z_off + Vector3(0, y + truss_h * 0.5, 0), yaw, iron)
			_geo(geos, "metal").add_box(Vector3(0.36, 1.48, 1.48),
				mid + bx_off + basis * Vector3(0, 0, float(s) * (width * 0.30)) + Vector3(0, y + 1.15, 0), yaw, iron)
		if bi % 2 == 0:
			_geo(geos, "metal").add_box(Vector3(0.28, 0.26, width), mid + bx_off + Vector3(0, y + truss_h, 0), yaw, iron)

	for e in [start, end]:
		var ep: Vector3 = e
		_geo(geos, "concrete").add_box(Vector3(2.6, 4.4, width + 1.6), ep + Vector3(0, y + 1.0, 0), yaw, con_col)
		_geo(geos, "neon").add_box(Vector3(0.45, 0.35, width + 1.8), ep + Vector3(0, y - 0.6, 0), yaw, fcol)
