extends RefCounted
## High-altitude architectural framing & mid-to-upper facade details along the
## Upper-City target car trajectory (high skyscraper loop, stadium oval, climb
## transition, and the z = 4700..5450 final ascent canyon).
##
## All geometry is authored in METRES and batched per-material via `Geo` so each
## chunk adds at most one ArrayMesh per material family (zero extra draw calls
## once merged by `city_merge.gd`) while respecting strict PBR rules (zero flat
## emission on concrete / metal / roof / unlit glass) and 100% corridor clearance.

const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")

const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY

const MAX_TRIS_D1 := 17200
const MAX_TRIS_D0 := 2300
const TRAJ_NEAR_DIST_M := 280.0
const ASCENT_CLEAR_X_M := 68.0
const CENTRAL_CLEAR_R_M := 72.0

# Target car high-altitude skyscraper loop (y = 120 m, half = 46 m)
const HIGH_LOOP_PTS := [
	Vector2(0.0, 4700.0),
	Vector2(250.0, 4500.0),
	Vector2(350.0, 4200.0),
	Vector2(0.0, 4000.0),
	Vector2(-350.0, 4200.0),
	Vector2(-250.0, 4500.0),
	Vector2(0.0, 4700.0),
]

# Transition climb polylines from low loop (y = 64 m) up into high loop (y = 120 m)
const CLIMB_EAST_PTS := [
	Vector3(350.0, 64.0, 3250.0),
	Vector3(412.0, 82.0, 3395.0),
	Vector3(450.0, 96.0, 3500.0),
	Vector3(420.0, 110.0, 4000.0),
	Vector3(350.0, 120.0, 4200.0),
]
const CLIMB_WEST_PTS := [
	Vector3(-380.0, 64.0, 3280.0),
	Vector3(-420.0, 88.0, 3420.0),
	Vector3(-450.0, 102.0, 3600.0),
	Vector3(-400.0, 114.0, 4100.0),
	Vector3(-350.0, 120.0, 4200.0),
]

# Stadium oval loop (y = 120 m, straight X = +-115 m, Z = 3335..4235, semicircle R = 115 m)
const OVAL_R_M := 115.0
const OVAL_Z0_M := 3335.0
const OVAL_Z1_M := 4235.0
const OVAL_Y_M := 120.0
const OVAL_HALF_M := 42.0

# Final high-speed ascent corridor waypoints (x = 0, climbing 120/145 m -> 660 m)
const ASCENT_3D_PTS := [
	Vector3(0.0, 135.0, 4700.0),
	Vector3(0.0, 215.0, 4880.0),
	Vector3(0.0, 330.0, 5060.0),
	Vector3(0.0, 465.0, 5220.0),
	Vector3(0.0, 595.0, 5350.0),
	Vector3(0.0, 660.0, 5450.0),
]

const V5_NEON := [
	Color(0.14, 0.86, 1.00), # Ice Cyan
	Color(1.00, 0.24, 0.66), # Cyber Magenta
	Color(1.00, 0.78, 0.36), # Champagne Gold
	Color(0.14, 0.95, 0.78), # Emerald Bio-Cyan
	Color(0.30, 0.60, 1.00), # Royal Sapphire
]

# Monumental V5 Ascent Canyon Gateway Megastructures placed strictly inside empty
# canyon pockets in chunks (cx = 7, 8; cz = 18, 19, 20, 21):
#   - Every bounding box [cx +- hx, 0..y1, cz +- hz] maintains |x|_min >= 74 m (>= 68 m),
#   - Clears CORRIDORS[3] (high loop), CORRIDORS[4] (ascent), CORRIDORS[7] (z = 4930 +- 42 m),
#   - Clears Central Tower shaft (r >= 145 m >> 72 m) & podium (|x| <= 121.5, z >= 5328.5),
#   - Zero overlap with procedural lots in both detail == 0 and detail == 1.
const GATEWAY_TOWERS := [
	# Pair 0 (cz = 18): South Ascent Threshold Twin Towers (roof 264 m, crown 284 m)
	{"id": 0, "cx_i": 7, "cz_i": 18, "side": -1.0, "cx": -96.0, "cz": 4730.0, "hx": 21.0, "hz": 17.5, "h": 264.0, "y1": 284.0, "pads": [142.0, 214.0], "seed": 8101},
	{"id": 1, "cx_i": 8, "cz_i": 18, "side":  1.0, "cx":  96.0, "cz": 4730.0, "hx": 21.0, "hz": 17.5, "h": 264.0, "y1": 284.0, "pads": [142.0, 214.0], "seed": 8102},
	# Pair 1 (cz = 19): Mid-Low Canyon Twin-Star Gate (roof 362 m, crown 384 m; south of z = 4930 highway)
	{"id": 2, "cx_i": 7, "cz_i": 19, "side": -1.0, "cx": -114.0, "cz": 4856.0, "hx": 34.0, "hz": 20.0, "h": 362.0, "y1": 384.0, "pads": [186.0, 276.0], "seed": 8203},
	{"id": 3, "cx_i": 8, "cz_i": 19, "side":  1.0, "cx":  114.0, "cz": 4856.0, "hx": 34.0, "hz": 20.0, "h": 362.0, "y1": 384.0, "pads": [186.0, 276.0], "seed": 8204},
	# Pair 2 (cz = 20): Cloud-Piercing Canyon Bastions (roof 462 m, crown 488 m)
	{"id": 4, "cx_i": 7, "cz_i": 20, "side": -1.0, "cx": -118.0, "cz": 5204.0, "hx": 39.0, "hz": 33.0, "h": 462.0, "y1": 488.0, "pads": [296.0, 412.0], "seed": 8305},
	{"id": 5, "cx_i": 8, "cz_i": 20, "side":  1.0, "cx":  118.0, "cz": 5204.0, "hx": 39.0, "hz": 33.0, "h": 462.0, "y1": 488.0, "pads": [296.0, 412.0], "seed": 8306},
	# Pair 3A (cz = 21): Apex Sanctuary Twin-Star Towers (roof 545 m, crown 574 m)
	{"id": 6, "cx_i": 7, "cz_i": 21, "side": -1.0, "cx": -114.0, "cz": 5288.0, "hx": 36.0, "hz": 29.0, "h": 545.0, "y1": 574.0, "pads": [356.0, 488.0], "seed": 8407},
	{"id": 7, "cx_i": 8, "cz_i": 21, "side":  1.0, "cx":  114.0, "cz": 5288.0, "hx": 36.0, "hz": 29.0, "h": 545.0, "y1": 574.0, "pads": [356.0, 488.0], "seed": 8408},
	# Pair 3B (cz = 21): Outer Ceremonial Wing Towers flanking Central Tower plaza (roof 448 m, crown 472 m)
	{"id": 8, "cx_i": 7, "cz_i": 21, "side": -1.0, "cx": -182.0, "cz": 5376.0, "hx": 33.0, "hz": 33.0, "h": 448.0, "y1": 472.0, "pads": [284.0, 392.0], "seed": 8509},
	{"id": 9, "cx_i": 8, "cz_i": 21, "side":  1.0, "cx":  182.0, "cz": 5376.0, "hx": 33.0, "hz": 33.0, "h": 448.0, "y1": 472.0, "pads": [284.0, 392.0], "seed": 8510},
]

# Cross-canyon double-deck High-Altitude Light-Portal Skybridges:
#   - Pair 0 (z = 4730): car y ~ 153 m -> bridge y = 228..236 m (+75 m overhead!)
#   - Pair 1 (z = 4856): car y ~ 206 m -> bridge y = 288..296 m (+82 m overhead!)
#   - Pair 2 (z = 5204): car y ~ 452 m -> bridge y = 374..382 m (-70 m cloud-skimming underpass!)
#   - Pair 3 (z = 5288): car y ~ 533 m -> bridge y = 452..460 m (-73 m high-altitude underpass!)
const CROSS_PORTAL_BRIDGES := [
	{"cz_i": 18, "z": 4730.0, "x_span": 93.0, "y": 230.0, "width": 7.6, "y0": 227.5, "y1": 237.5, "tint_idx": 0},
	{"cz_i": 19, "z": 4856.0, "x_span": 104.0, "y": 290.0, "width": 8.0, "y0": 287.5, "y1": 297.5, "tint_idx": 2},
	{"cz_i": 20, "z": 5204.0, "x_span": 106.0, "y": 376.0, "width": 8.4, "y0": 373.5, "y1": 383.5, "tint_idx": 3},
	{"cz_i": 21, "z": 5288.0, "x_span": 107.0, "y": 454.0, "width": 8.4, "y0": 451.5, "y1": 461.5, "tint_idx": 1},
]

# Same-side high-altitude wing skybridges linking Gateway Delta (z=5288) & Outer Wing (z=5376) in cz = 21
const WING_BRIDGES_CZ21 := [
	{"y": 246.0, "width": 6.4, "tint_idx": 0},
	{"y": 388.0, "width": 6.0, "tint_idx": 2},
]

static var _framing_boxes_cache: Array = []


# =================================================================== Public API

static func get_corridor_framing_boxes_m() -> Array:
	if not _framing_boxes_cache.is_empty():
		return _framing_boxes_cache
	var out: Array = []
	for gt in GATEWAY_TOWERS:
		out.append({
			"cx": float(gt["cx"]),
			"cz": float(gt["cz"]),
			"hx": float(gt["hx"]),
			"hz": float(gt["hz"]),
			"y0": 0.0,
			"y1": float(gt["y1"]),
		})
	for pb in CROSS_PORTAL_BRIDGES:
		out.append({
			"cx": 0.0,
			"cz": float(pb["z"]),
			"hx": float(pb["x_span"]),
			"hz": float(pb["width"]) * 0.5 + 1.2,
			"y0": float(pb["y0"]),
			"y1": float(pb["y1"]),
		})
	for side_s: float in [-1.0, 1.0]:
		var p_a := Vector2(side_s * 114.0, 5288.0)
		var p_b := Vector2(side_s * 182.0, 5376.0)
		var mid := (p_a + p_b) * 0.5
		for wb in WING_BRIDGES_CZ21:
			var wy := float(wb["y"])
			out.append({
				"cx": mid.x,
				"cz": mid.y,
				"hx": absf(p_b.x - p_a.x) * 0.5,
				"hz": absf(p_b.y - p_a.y) * 0.5,
				"y0": wy - 2.0,
				"y1": wy + 6.0,
			})
	_framing_boxes_cache = out
	return out


static func dist_to_target_trajectory(p_xz: Vector2) -> float:
	if p_xz.y < 3050.0:
		return 1e9
	var best := _dist_to_polyline_2d(p_xz, HIGH_LOOP_PTS)
	# Ascent centerline (0, 4700) -> (0, 5450)
	best = minf(best, _dist_point_seg_2d(p_xz, Vector2(0.0, 4700.0), Vector2(0.0, 5450.0)))
	# Stadium oval straights & end semicircles
	best = minf(best, _dist_point_seg_2d(p_xz, Vector2(OVAL_R_M, OVAL_Z0_M), Vector2(OVAL_R_M, OVAL_Z1_M)))
	best = minf(best, _dist_point_seg_2d(p_xz, Vector2(-OVAL_R_M, OVAL_Z0_M), Vector2(-OVAL_R_M, OVAL_Z1_M)))
	if p_xz.y >= OVAL_Z1_M:
		best = minf(best, absf(p_xz.distance_to(Vector2(0.0, OVAL_Z1_M)) - OVAL_R_M))
	elif p_xz.y <= OVAL_Z0_M:
		best = minf(best, absf(p_xz.distance_to(Vector2(0.0, OVAL_Z0_M)) - OVAL_R_M))
	# Transition climb arcs on east & west upper loop flanks
	for i in CLIMB_EAST_PTS.size() - 1:
		var a3: Vector3 = CLIMB_EAST_PTS[i]
		var b3: Vector3 = CLIMB_EAST_PTS[i + 1]
		best = minf(best, _dist_point_seg_2d(p_xz, Vector2(a3.x, a3.z), Vector2(b3.x, b3.z)))
	for i in CLIMB_WEST_PTS.size() - 1:
		var a3w: Vector3 = CLIMB_WEST_PTS[i]
		var b3w: Vector3 = CLIMB_WEST_PTS[i + 1]
		best = minf(best, _dist_point_seg_2d(p_xz, Vector2(a3w.x, a3w.z), Vector2(b3w.x, b3w.z)))
	return best


static func is_near_target_trajectory(p_xz: Vector2) -> bool:
	return p_xz.y >= 3120.0 and dist_to_target_trajectory(p_xz) < TRAJ_NEAR_DIST_M


static func nearest_trajectory_point_xz(p_xz: Vector2) -> Vector2:
	var best_pt := Vector2(0.0, clampf(p_xz.y, 3335.0, 5450.0))
	var best_d := 1e9
	var cands: Array[Vector2] = [
		_nearest_on_polyline_2d(p_xz, HIGH_LOOP_PTS),
		_nearest_on_seg_2d(p_xz, Vector2(0.0, 4700.0), Vector2(0.0, 5450.0)),
		_nearest_on_seg_2d(p_xz, Vector2(OVAL_R_M, OVAL_Z0_M), Vector2(OVAL_R_M, OVAL_Z1_M)),
		_nearest_on_seg_2d(p_xz, Vector2(-OVAL_R_M, OVAL_Z0_M), Vector2(-OVAL_R_M, OVAL_Z1_M)),
	]
	if p_xz.y >= OVAL_Z1_M:
		var dir_n := (p_xz - Vector2(0.0, OVAL_Z1_M))
		dir_n = dir_n.normalized() if dir_n.length_squared() > 1e-4 else Vector2(0.0, 1.0)
		cands.append(Vector2(0.0, OVAL_Z1_M) + dir_n * OVAL_R_M)
	elif p_xz.y <= OVAL_Z0_M:
		var dir_s := (p_xz - Vector2(0.0, OVAL_Z0_M))
		dir_s = dir_s.normalized() if dir_s.length_squared() > 1e-4 else Vector2(0.0, -1.0)
		cands.append(Vector2(0.0, OVAL_Z0_M) + dir_s * OVAL_R_M)
	for i in CLIMB_EAST_PTS.size() - 1:
		var ae: Vector3 = CLIMB_EAST_PTS[i]
		var be: Vector3 = CLIMB_EAST_PTS[i + 1]
		cands.append(_nearest_on_seg_2d(p_xz, Vector2(ae.x, ae.z), Vector2(be.x, be.z)))
	for i in CLIMB_WEST_PTS.size() - 1:
		var aw: Vector3 = CLIMB_WEST_PTS[i]
		var bw: Vector3 = CLIMB_WEST_PTS[i + 1]
		cands.append(_nearest_on_seg_2d(p_xz, Vector2(aw.x, aw.z), Vector2(bw.x, bw.z)))
	for q in cands:
		var d := p_xz.distance_to(q)
		if d < best_d:
			best_d = d
			best_pt = q
	return best_pt


static func target_altitude_at_z(z: float) -> float:
	if z <= 4700.0:
		return 120.0
	for i in ASCENT_3D_PTS.size() - 1:
		var a: Vector3 = ASCENT_3D_PTS[i]
		var b: Vector3 = ASCENT_3D_PTS[i + 1]
		if z <= b.z:
			var t := clampf((z - a.z) / maxf(b.z - a.z, 1.0), 0.0, 1.0)
			return lerpf(a.y, b.y, t)
	return 660.0


static func get_chunk_gateway_media_lots(cx: int, cz: int) -> Array:
	var out: Array = []
	for gt in GATEWAY_TOWERS:
		if int(gt["cx_i"]) == cx and int(gt["cz_i"]) == cz:
			out.append({
				"center": Vector3(float(gt["cx"]), 0.0, float(gt["cz"])),
				"footprint": Vector2(float(gt["hx"]) * 1.56, float(gt["hz"]) * 1.66),
				"height": float(gt["h"]),
				"seed": int(gt["seed"]),
				"zone": "upper",
				"style": 2,
				"is_gateway": true,
			})
	return out


static func is_box_clear_of_all_corridors(cx_m: float, cz_m: float, hx: float, hz: float,
		y0: float, y1: float, extra_h := 5.0, extra_y := 18.0) -> bool:
	var c2 := Vector2(cx_m, cz_m)
	var half_diag := sqrt(hx * hx + hz * hz)
	# 1. Central Tower shaft & ground stepped podium clearance
	if c2.distance_to(Lots.TOWER_C) < CENTRAL_CLEAR_R_M + half_diag:
		return false
	if y0 < 114.0 and absf(cx_m) - hx < 122.0 and cz_m + hz > 5328.0 and cz_m - hz < 5572.0:
		return false
	# 2. All published traffic corridors in Lots.CORRIDORS
	for cor in Lots.CORRIDORS:
		var cy := float(cor["y"])
		if y1 + extra_y < cy or y0 - extra_y > cy:
			continue
		var reach := float(cor["half"]) + extra_h
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			if _dist_box_seg_2d(cx_m, cz_m, hx, hz, pts[i], pts[i + 1]) < reach:
				return false
	# 3. Sloped 3D Ascent Canyon clearance (x = 0, z = 4685..5460)
	if cz_m + hz >= 4685.0 and cz_m - hz <= 5460.0:
		var min_abs_x := maxf(0.0, absf(cx_m) - hx)
		if min_abs_x < ASCENT_CLEAR_X_M:
			var ay0 := target_altitude_at_z(clampf(cz_m - hz, 4700.0, 5450.0))
			var ay1 := target_altitude_at_z(clampf(cz_m + hz, 4700.0, 5450.0))
			var t_lo := minf(ay0, ay1) - 38.0
			var t_hi := maxf(ay0, ay1) + 38.0
			if y1 >= t_lo and y0 <= t_hi:
				return false
	# 4. Stadium Oval loop (y = 120 m, R = 115 m, Z = 3335..4235)
	if y1 + extra_y >= OVAL_Y_M and y0 - extra_y <= OVAL_Y_M:
		if cz_m + hz >= OVAL_Z0_M - OVAL_R_M - 30.0 and cz_m - hz <= OVAL_Z1_M + OVAL_R_M + 30.0:
			var oval_d := _dist_to_oval_2d(c2)
			if oval_d < OVAL_HALF_M + half_diag + extra_h:
				return false
	# 5. Transition climb segments (east & west flanks, y = 64..120 m)
	for poly3 in [CLIMB_EAST_PTS, CLIMB_WEST_PTS]:
		var arr3: Array = poly3
		for i in arr3.size() - 1:
			var p0: Vector3 = arr3[i]
			var p1: Vector3 = arr3[i + 1]
			var cy_lo := minf(p0.y, p1.y) - extra_y - 6.0
			var cy_hi := maxf(p0.y, p1.y) + extra_y + 6.0
			if y1 < cy_lo or y0 > cy_hi:
				continue
			if _dist_box_seg_2d(cx_m, cz_m, hx, hz, Vector2(p0.x, p0.z), Vector2(p1.x, p1.z)) < 46.0 + extra_h:
				return false
	return true


static func is_segment_clear_of_target_trajectory(a_m: Vector3, b_m: Vector3, y: float,
		min_v_sep := 38.0) -> bool:
	var a2 := Vector2(a_m.x, a_m.z)
	var b2 := Vector2(b_m.x, b_m.z)
	if not Lots.is_segment_clear_of_corridors(a2, b2, y, 13.0, 21.0):
		return false
	var steps := 8
	for k in range(steps + 1):
		var t := float(k) / float(steps)
		var p := a2.lerp(b2, t)
		# Central tower disc
		if p.distance_to(Lots.TOWER_C) < CENTRAL_CLEAR_R_M + 8.0:
			return false
		# High loop
		if absf(y - 120.0) < min_v_sep and _dist_to_polyline_2d(p, HIGH_LOOP_PTS) < 54.0:
			return false
		# Stadium oval
		if absf(y - OVAL_Y_M) < min_v_sep and _dist_to_oval_2d(p) < OVAL_HALF_M + 10.0:
			return false
		# Sloped ascent corridor
		if p.y >= 4680.0 and p.y <= 5460.0 and absf(p.x) < ASCENT_CLEAR_X_M:
			var ay := target_altitude_at_z(p.y)
			if absf(y - ay) < min_v_sep:
				return false
		# Climb transition arcs
		for poly3 in [CLIMB_EAST_PTS, CLIMB_WEST_PTS]:
			var arr3: Array = poly3
			for i in arr3.size() - 1:
				var p0: Vector3 = arr3[i]
				var p1: Vector3 = arr3[i + 1]
				if _dist_point_seg_2d(p, Vector2(p0.x, p0.z), Vector2(p1.x, p1.z)) < 52.0:
					var seg_y := lerpf(p0.y, p1.y, 0.5)
					if absf(y - seg_y) < min_v_sep:
						return false
	return true


static func build_chunk_corridor_details(plan: Dictionary, lots: Array, detail: int,
		_focus_m := Vector3.INF) -> Dictionary:
	var empty := {"parts": [], "bridge_records": [], "billboards": []}
	var cx := int(plan.get("cx", -1))
	var cz := int(plan.get("cz", -1))
	if cz < 12 or cx < 0:
		return empty

	var rect: Rect2 = plan.get("rect", Lots.chunk_rect(cx, cz))
	var chunk_center := rect.get_center()
	if dist_to_target_trajectory(chunk_center) > TRAJ_NEAR_DIST_M + 220.0:
		return empty

	var geos := {}
	var bridge_records: Array = []
	var billboards: Array = []
	var max_tris := MAX_TRIS_D1 if detail >= 1 else MAX_TRIS_D0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan.get("seed", Lots.chunk_seed(cx, cz))) ^ 0x6a09e667

	# 1. Ascent Canyon Gateway Megastructures (cz = 18..21, cx = 7, 8)
	for gt in GATEWAY_TOWERS:
		if int(gt["cx_i"]) == cx and int(gt["cz_i"]) == cz:
			if _total_tris(geos) < max_tris - 200:
				_build_gateway_megastructure(geos, billboards, gt, detail)

	# 2. Cross-Canyon High-Altitude Light-Portal Skybridges (split cleanly at x = 0 per chunk!)
	if cx == 7 or cx == 8:
		for pb in CROSS_PORTAL_BRIDGES:
			if int(pb["cz_i"]) == cz and _total_tris(geos) < max_tris - 120:
				_build_half_portal_skybridge(geos, bridge_records, pb, cx, detail)

	# 3. Same-Side Ceremonial Wing Skybridges in cz = 21 (linking Gateway Delta & Outer Wing)
	if cz == 21 and (cx == 7 or cx == 8) and _total_tris(geos) < max_tris - 160:
		var side_s := -1.0 if cx == 7 else 1.0
		_build_wing_skybridges_cz21(geos, bridge_records, side_s, detail)

	# 4. Mid-to-High Altitude (75..450 m) Trajectory-Facing Details on Existing Skyscrapers
	var candidate_lots: Array = []
	for lot in lots:
		if String(lot.get("zone", "lower")) != "upper":
			continue
		var h := float(lot.get("height", 0.0))
		if h < 92.0:
			continue
		var c: Vector3 = lot["center"]
		var d_traj := dist_to_target_trajectory(Vector2(c.x, c.z))
		if d_traj < TRAJ_NEAR_DIST_M:
			candidate_lots.append({"lot": lot, "dist": d_traj})
	candidate_lots.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))

	var lot_cap := 8 if detail >= 1 else 6
	var enhanced := 0
	var enhanced_lots: Array = []
	for item in candidate_lots:
		if enhanced >= lot_cap:
			break
		if _total_tris(geos) >= max_tris - (550 if detail >= 1 else 80):
			break
		var lot_d: Dictionary = item["lot"]
		_enhance_trajectory_tower(geos, billboards, lot_d, float(item["dist"]), detail, rng)
		enhanced_lots.append(lot_d)
		enhanced += 1

	# 5. High-Altitude Multi-Level Skybridges (y = 155..495 m) between tall trajectory-side towers
	if enhanced_lots.size() >= 2 and _total_tris(geos) < max_tris - (350 if detail >= 1 else 60):
		_build_corridor_high_skybridges(geos, bridge_records, enhanced_lots, detail)

	var chunk_seed01 := float(int(plan.get("seed", 1)) & 0xffff) / 65535.0
	var parts: Array = []
	var mat_keys := geos.keys()
	mat_keys.sort()
	for mat_name in mat_keys:
		var g: Geo = geos[mat_name]
		if not g.is_empty():
			parts.append({
				"mesh": g.build(),
				"xf": IDENTITY,
				"mat": String(mat_name),
				"_style": 2,
				"_seed": chunk_seed01,
			})
	return {
		"parts": parts,
		"bridge_records": bridge_records,
		"billboards": billboards,
	}


# =================================================================== 1. Gateway Megastructures

static func _build_gateway_megastructure(geos: Dictionary, billboards: Array,
		gt: Dictionary, detail: int) -> void:
	var cx_m := float(gt["cx"])
	var cz_m := float(gt["cz"])
	var hx := float(gt["hx"])
	var hz := float(gt["hz"])
	var h := float(gt["h"])
	var y1_max := float(gt["y1"])
	var side := float(gt["side"]) # -1 on West (faces +X), +1 on East (faces -X)
	var inward := -side           # Direction pointing toward x = 0 ascent trajectory
	var seed_i := int(gt["seed"])
	var sa := clampf(0.05 + 0.90 * (float(seed_i % 997) / 997.0), 0.05, 0.95)

	var col_glass := Color(0.86, 0.94, 1.00, sa)
	var col_fac := Color(0.92, 0.94, 0.98, sa)
	var col_champ := Color(0.80, 0.76, 0.68, sa)
	var col_dark_m := Color(0.32, 0.36, 0.44, sa)
	var col_conc := Color(0.58, 0.60, 0.68, sa)
	var col_roof := Color(0.22, 0.24, 0.30, sa)
	var neon_pri := _with_a(V5_NEON[seed_i % V5_NEON.size()], sa)
	var neon_sec := _with_a(V5_NEON[(seed_i + 2) % V5_NEON.size()], sa)
	var neon_gold := _with_a(Color(1.00, 0.80, 0.38), sa)
	var neon_bio := _with_a(Color(0.14, 0.95, 0.78), sa)
	var neon_warn := _with_a(Color(1.00, 0.18, 0.24), sa)
	var uvo := Vector2(float(seed_i & 127) * 0.6, float((seed_i >> 7) & 127) * 0.5)

	var g_fa := _geo(geos, "facade_a")
	var g_gl := _geo(geos, "facade_glass")
	var g_mt := _geo(geos, "metal")
	var g_cn := _geo(geos, "concrete")
	var g_rf := _geo(geos, "roof")
	var g_nn := _geo(geos, "neon")
	var g_bb := _geo(geos, "billboard_frame")

	# Keep main tower core slightly shifted toward outer flank so canyon-facing
	# cantilevered helipads & sky-gardens stay 100% inside [cx +- hx, cz +- hz]!
	var core_shift_x := side * (hx * 0.12)
	var base_c := Vector3(cx_m + core_shift_x, 0.0, cz_m)
	var core_w := hx * 1.56
	var core_d := hz * 1.72

	if detail == 0:
		# Crisp Far-LOD stepped V5 silhouette matching detail == 1 massing (< 220 tris)
		var pod_h0 := 24.0
		g_fa.add_box(Vector3(core_w, pod_h0, core_d), base_c + Vector3(0, pod_h0 * 0.5, 0), 0.0, col_fac, 1.0, uvo)
		var t_fracs0 := [0.36, 0.68, 0.90, 1.0]
		var t_scs0 := [0.92, 0.76, 0.60, 0.46]
		var py0 := pod_h0
		for ti in 4:
			var ty1 := pod_h0 + (h - pod_h0) * float(t_fracs0[ti])
			var sc0 := float(t_scs0[ti])
			var tw0 := core_w * sc0
			var td0 := core_d * sc0
			g_gl.add_box(Vector3(tw0, ty1 - py0, td0), base_c + Vector3(0, (py0 + ty1) * 0.5, 0), 0.0, col_glass, 1.0, uvo)
			g_nn.add_box(Vector3(tw0 + 0.8, 0.85, td0 + 0.8), base_c + Vector3(0, ty1 - 0.5, 0), 0.0, neon_pri if ti % 2 == 0 else neon_gold)
			py0 = ty1
		# Far cantilevered helipad silhouette & vertical lift light-spine facing canyon
		var pad_list0: Array = gt["pads"]
		for py_v in pad_list0:
			var py_f := float(py_v)
			var px_f := cx_m + inward * (hx - 7.5)
			g_mt.add_cylinder(7.0, 1.4, 8, Vector3(px_f, py_f - 0.7, cz_m), col_champ)
			g_nn.add_cylinder(6.4, 0.45, 8, Vector3(px_f, py_f + 0.75, cz_m), neon_gold)
		g_nn.add_box(Vector3(0.9, h - 28.0, 1.4), Vector3(base_c.x + inward * (core_w * 0.36), 24.0 + (h - 28.0) * 0.5, cz_m), 0.0, neon_pri)
		# Far star-ring crown silhouette
		var cr_h0 := minf(18.0, y1_max - h)
		if cr_h0 > 4.0:
			g_mt.add_cylinder(core_w * 0.24, 1.4, 8, base_c + Vector3(0, h + cr_h0 * 0.42, 0), col_champ)
			g_nn.add_cylinder(core_w * 0.25, 0.8, 8, base_c + Vector3(0, h + cr_h0 * 0.42 + 0.4, 0), neon_sec)
			g_mt.add_cylinder(0.65, cr_h0, 6, base_c + Vector3(0, h, 0), col_champ)
			g_nn.add_box(Vector3(1.2, 1.2, 1.2), base_c + Vector3(0, h + cr_h0 - 0.8, 0), 0.0, neon_warn)
		return

	# ---------------- Full Detail == 1 V5 Stepped Twin-Star Megastructure ----------------
	# Ground plinth & illuminated double-height podium
	var pod_h := 26.0
	g_cn.add_box(Vector3(core_w + 3.2, 1.2, core_d + 3.2), base_c + Vector3(0, 0.6, 0), 0.0, col_conc)
	g_gl.add_box(Vector3(core_w * 0.96, 8.4, core_d * 0.96), base_c + Vector3(0, 4.8, 0), 0.0, col_glass, 1.0, uvo)
	g_fa.add_box(Vector3(core_w, pod_h - 8.4, core_d), base_c + Vector3(0, 8.4 + (pod_h - 8.4) * 0.5, 0), 0.0, col_fac, 1.0, uvo)
	g_mt.add_box(Vector3(core_w + 1.4, 0.9, core_d + 1.4), base_c + Vector3(0, pod_h + 0.45, 0), 0.0, col_champ)
	g_nn.add_box(Vector3(core_w + 1.6, 0.34, core_d + 1.6), base_c + Vector3(0, 8.8, 0), 0.0, neon_gold)
	g_nn.add_box(Vector3(core_w + 1.8, 0.36, core_d + 1.8), base_c + Vector3(0, pod_h + 0.95, 0), 0.0, neon_pri)

	# 4 Stepped Twin-Star Sapphire Shafts + Mechanical Louver Collars + Exterior X-Diagrid!
	var t_fracs := [0.34, 0.62, 0.84, 1.0]
	var t_scales := [0.92, 0.78, 0.64, 0.50]
	var prev_y := pod_h + 0.9
	for ti in 4:
		var ty1 := pod_h + (h - pod_h) * float(t_fracs[ti])
		var sc := float(t_scales[ti])
		var tw := core_w * sc
		var td := core_d * sc
		var th := ty1 - prev_y
		var mech_h := 4.4 if ti < 3 else 3.2
		var body_h := maxf(4.0, th - mech_h)

		# Twin-Star notched shaft: main sapphire curtain wall + twin flanking vertical wing buttresses
		g_gl.add_box(Vector3(tw, body_h, td * 0.86), base_c + Vector3(0, prev_y + body_h * 0.5, 0), 0.0, col_glass, 1.0, uvo)
		for sz_w: float in [-1.0, 1.0]:
			var wing_z := sz_w * td * 0.34
			g_fa.add_box(Vector3(tw * 0.84, body_h, td * 0.26),
				base_c + Vector3(0, prev_y + body_h * 0.5, wing_z), 0.0, col_fac, 1.0, uvo)
			# Corner champagne-titanium mega-columns
			for sx_c: float in [-1.0, 1.0]:
				g_mt.add_box(Vector3(1.3, body_h, 1.3),
					base_c + Vector3(sx_c * tw * 0.50, prev_y + body_h * 0.5, sz_w * td * 0.43), 0.0, col_champ)

		# Exterior Champagne-Titanium X-Diagrid ribs on canyon-facing & Z faces
		var diag_levels := clampi(int(body_h / 38.0), 1, 3)
		var dl_h := body_h / float(diag_levels)
		var x_canyon := base_c.x + inward * (tw * 0.5 + 0.26)
		for dl in diag_levels:
			var dy0 := prev_y + float(dl) * dl_h
			var dy1 := dy0 + dl_h
			var z_span := td * 0.40
			_geo_add_beam(g_mt, Vector3(x_canyon, dy0, cz_m - z_span), Vector3(x_canyon, dy1, cz_m + z_span), 0.48, 0.42, col_champ)
			_geo_add_beam(g_mt, Vector3(x_canyon, dy0, cz_m + z_span), Vector3(x_canyon, dy1, cz_m - z_span), 0.48, 0.42, col_champ)
			for sz_d: float in [-1.0, 1.0]:
				var z_face := cz_m + sz_d * (td * 0.47 + 0.24)
				var x_span := tw * 0.46
				_geo_add_beam(g_mt, Vector3(base_c.x - x_span, dy0, z_face), Vector3(base_c.x + x_span, dy1, z_face), 0.44, 0.38, col_champ)
				_geo_add_beam(g_mt, Vector3(base_c.x + x_span, dy0, z_face), Vector3(base_c.x - x_span, dy1, z_face), 0.44, 0.38, col_champ)

		# Mechanical refuge louver collar & setback sky-garden terrace at top of each tier
		var my0 := prev_y + body_h
		g_mt.add_box(Vector3(tw * 0.94, mech_h, td * 0.84), base_c + Vector3(0, my0 + mech_h * 0.5, 0), 0.0, col_dark_m)
		for li in 3:
			var ly := my0 + (float(li) + 0.5) * (mech_h / 3.0)
			g_mt.add_box(Vector3(tw + 0.7, 0.28, td * 0.88 + 0.7), base_c + Vector3(0, ly, 0), 0.0, col_champ)
		g_mt.add_box(Vector3(tw + 1.4, 0.75, td + 1.2), base_c + Vector3(0, ty1 - 0.38, 0), 0.0, col_champ)
		g_rf.add_box(Vector3(tw + 0.4, 0.24, td + 0.4), base_c + Vector3(0, ty1 + 0.10, 0), 0.0, col_roof)
		g_nn.add_box(Vector3(tw + 1.6, 0.34, td + 1.4), base_c + Vector3(0, ty1 - 0.15, 0), 0.0,
			neon_pri if (ti % 2 == 0) else neon_gold)

		# Setback Sky-Garden glass balustrade & bioluminescent planter beds on tiers 0..2
		if ti < 3:
			g_gl.add_box(Vector3(tw + 0.8, 1.35, 0.28), base_c + Vector3(0, ty1 + 0.72, td * 0.5 + 0.2), 0.0, col_glass)
			g_gl.add_box(Vector3(tw + 0.8, 1.35, 0.28), base_c + Vector3(0, ty1 + 0.72, -td * 0.5 - 0.2), 0.0, col_glass)
			g_nn.add_box(Vector3(tw * 0.62, 0.38, 1.2), base_c + Vector3(inward * tw * 0.12, ty1 + 0.35, td * 0.42), 0.0, neon_bio)
			g_nn.add_box(Vector3(tw * 0.62, 0.38, 1.2), base_c + Vector3(inward * tw * 0.12, ty1 + 0.35, -td * 0.42), 0.0, neon_bio)

			# Cantilevered Canyon-Facing Sky-Garden / Sky-Lobby Box on tiers 0 & 1
			if ti <= 1:
				var next_w := core_w * float(t_scales[ti + 1])
				var cant_reach := minf((hx - 1.2) - absf(core_shift_x), tw * 0.5 + 5.2)
				var box_w := maxf(6.0, cant_reach - next_w * 0.35)
				var box_cx := base_c.x + inward * (cant_reach - box_w * 0.5)
				var box_d := minf(td * 0.54, 18.0)
				var sky_h := 7.6
				g_mt.add_box(Vector3(box_w + 0.8, 0.8, box_d + 0.8), Vector3(box_cx, ty1 + 0.4, cz_m), 0.0, col_champ)
				g_gl.add_box(Vector3(box_w, sky_h, box_d), Vector3(box_cx, ty1 + 0.8 + sky_h * 0.5, cz_m), 0.0, col_glass, 1.0, uvo)
				g_mt.add_box(Vector3(box_w + 1.0, 0.7, box_d + 1.0), Vector3(box_cx, ty1 + 0.8 + sky_h + 0.35, cz_m), 0.0, col_champ)
				# Sun-shading titanium louvers on canyon face of Sky-Lobby
				for sl in 3:
					var sly := ty1 + 2.4 + float(sl) * 2.1
					g_mt.add_box(Vector3(0.45, 0.22, box_d + 0.6),
						Vector3(box_cx + inward * (box_w * 0.5 + 0.22), sly, cz_m), 0.0, col_champ)
				g_nn.add_box(Vector3(0.32, 0.32, box_d + 0.8),
					Vector3(box_cx + inward * (box_w * 0.5 + 0.32), ty1 + 0.45, cz_m), 0.0, neon_gold)
				g_nn.add_box(Vector3(0.30, 0.28, box_d * 0.84),
					Vector3(box_cx + inward * (box_w * 0.5 + 0.30), ty1 + 1.1 + sky_h, cz_m), 0.0, neon_bio)

		prev_y = ty1

	# Vertical Panoramic Sightseeing Elevator Shaft Light-Spine along Canyon Face (-Z/+Z offset so it doesn't collide with helipads)
	var lift_z := cz_m - core_d * 0.22
	var lift_h := h - pod_h - 6.0
	var lift_x := base_c.x + inward * (core_w * 0.25 + 0.6)
	g_gl.add_box(Vector3(3.4, lift_h, 3.8), Vector3(lift_x, pod_h + lift_h * 0.5, lift_z), 0.0, col_glass, 1.0, uvo)
	for sz_r: float in [-1.75, 1.75]:
		g_mt.add_box(Vector3(0.48, lift_h + 2.0, 0.48), Vector3(lift_x + inward * 1.6, pod_h + lift_h * 0.5, lift_z + sz_r), 0.0, col_champ)
	g_nn.add_box(Vector3(0.32, lift_h, 0.65), Vector3(lift_x + inward * 1.78, pod_h + lift_h * 0.5, lift_z), 0.0, neon_pri)
	# 3 Illuminated Panoramic Elevator Cabs along the vertical track
	for ci in 3:
		var cab_y := pod_h + lift_h * (0.20 + 0.31 * float(ci))
		g_mt.add_box(Vector3(2.6, 4.6, 3.2), Vector3(lift_x + inward * 1.2, cab_y, lift_z), 0.0, col_champ)
		g_nn.add_box(Vector3(0.42, 3.2, 2.4), Vector3(lift_x + inward * 2.45, cab_y, lift_z), 0.0, neon_gold if ci == 1 else neon_sec)

	# Canyon-Facing Integrated Cyber-Screens + Registered Billboard Slots
	var scr_y := pod_h + (h - pod_h) * 0.48
	var scr_w := minf(core_d * 0.52, 22.0)
	var scr_h := 13.5
	var scr_x := base_c.x + inward * (core_w * 0.39 + 0.55)
	var scr_yaw := PI * 0.5 if inward > 0.0 else -PI * 0.5
	g_mt.add_box(Vector3(0.8, scr_h + 1.0, scr_w + 1.0), Vector3(scr_x - inward * 0.42, scr_y, cz_m + core_d * 0.12), 0.0, col_dark_m)
	g_bb.add_billboard(Vector2(scr_w, scr_h), Vector3(scr_x, scr_y, cz_m + core_d * 0.12), scr_yaw, neon_pri)
	billboards.append({
		"center": Vector3(scr_x, scr_y, cz_m + core_d * 0.12) * U,
		"position": Vector3(scr_x, scr_y, cz_m + core_d * 0.12) * U,
		"normal": Vector3(inward, 0.0, 0.0),
		"yaw": scr_yaw,
		"size": Vector2(scr_w, scr_h) * U,
		"detail": 1,
	})

	# 2 Cantilevered High-Altitude Helipads (H marking + Docked Micro-Aerocraft + Breathing Warning Lights)
	var pad_list: Array = gt["pads"]
	for pi in pad_list.size():
		var py := float(pad_list[pi])
		var pad_r := clampf(minf(hx * 0.38, hz * 0.44), 6.8, 10.2)
		# Keep pad strictly within [cx_m - hx + 0.8, cx_m + hx - 0.8]!
		var pad_cx := cx_m + inward * (hx - pad_r - 1.0)
		var pad_cz := cz_m + (core_d * 0.16 if pi == 0 else -core_d * 0.06)
		pad_cz = clampf(pad_cz, cz_m - hz + pad_r + 1.0, cz_m + hz - pad_r - 1.0)
		var anchor_x := base_c.x + inward * (core_w * 0.24)
		_add_helipad_with_aerocraft(geos, Vector3(pad_cx, py, pad_cz), pad_r,
			Vector3(anchor_x, py - 8.5, pad_cz), inward, neon_gold if pi == 0 else neon_pri,
			neon_warn, col_champ, col_conc, col_roof, col_glass, sa, pi == 0)

	# Top Holographic Star-Ring Crown (`顶部全息星环冠冕`) strictly bounded inside y1_max
	_add_star_ring_crown(geos, base_c + Vector3(0, h, 0), core_w * 0.44, maxf(12.0, y1_max - h),
		neon_pri, neon_sec, neon_gold, neon_warn, col_champ, col_glass, sa)


static func _add_helipad_with_aerocraft(geos: Dictionary, pad_c: Vector3, pad_r: float,
		anchor_pt: Vector3, inward: float, col_mark: Color, col_warn: Color,
		col_champ: Color, col_conc: Color, col_roof: Color, col_glass: Color,
		sa: float, with_craft: bool) -> void:
	var g_mt := _geo(geos, "metal")
	var g_cn := _geo(geos, "concrete")
	var g_rf := _geo(geos, "roof")
	var g_nn := _geo(geos, "neon")
	var g_gl := _geo(geos, "facade_glass")

	# Structural deck + cantilevered under-truss struts anchored into tower shaft
	g_mt.add_cylinder(pad_r + 0.45, 0.85, 12, pad_c + Vector3(0, -0.85, 0), col_champ)
	g_cn.add_cylinder(pad_r, 0.42, 12, pad_c + Vector3(0, -0.10, 0), col_conc)
	g_rf.add_cylinder(pad_r * 0.94, 0.16, 12, pad_c + Vector3(0, 0.30, 0), col_roof)
	# Bridge neck tying pad back into tower core
	var neck_len := absf(pad_c.x - anchor_pt.x)
	if neck_len > 1.5:
		var neck_mid := Vector3((pad_c.x + anchor_pt.x) * 0.5, pad_c.y - 0.35, pad_c.z)
		g_mt.add_box(Vector3(neck_len, 0.9, pad_r * 0.82), neck_mid, 0.0, col_champ)
		for sz_b: float in [-1.0, 1.0]:
			_geo_add_beam(g_mt,
				anchor_pt + Vector3(0, 0, sz_b * pad_r * 0.36),
				pad_c + Vector3(inward * pad_r * 0.45, -0.75, sz_b * pad_r * 0.36),
				0.55, 0.55, col_champ)

	# Glowing "H" landing emblem + octagonal perimeter guide ring
	var surf_y := pad_c.y + 0.50
	var h_span := pad_r * 0.42
	g_nn.add_box(Vector3(h_span * 1.1, 0.08, 0.42), Vector3(pad_c.x, surf_y, pad_c.z - h_span * 0.48), 0.0, col_mark)
	g_nn.add_box(Vector3(h_span * 1.1, 0.08, 0.42), Vector3(pad_c.x, surf_y, pad_c.z + h_span * 0.48), 0.0, col_mark)
	g_nn.add_box(Vector3(0.44, 0.08, h_span * 1.02), Vector3(pad_c.x, surf_y, pad_c.z), 0.0, col_mark)

	# 8 Perimeter Breathing Aviation Warning Beacons (`周边呼吸警示灯`, driven by TIME pulse in city_surface mid==6!)
	for bi in 8:
		var ang := TAU * float(bi) / 8.0
		var bp := pad_c + Vector3(cos(ang) * (pad_r - 0.35), 0.56, sin(ang) * (pad_r - 0.35))
		var b_seed := clampf(fposmod(sa + float(bi) * 0.11, 0.94) + 0.03, 0.03, 0.97)
		var b_col := Color(col_warn.r, col_warn.g, col_warn.b, b_seed) if (bi % 2 == 0) \
			else Color(col_mark.r, col_mark.g, col_mark.b, b_seed)
		g_mt.add_box(Vector3(0.46, 0.24, 0.46), bp - Vector3(0, 0.12, 0), 0.0, col_champ)
		g_nn.add_box(Vector3(0.34, 0.30, 0.34), bp + Vector3(0, 0.12, 0), 0.0, b_col)
		# Segmented ring arc bar between beacons
		var ang_next := TAU * float(bi + 1) / 8.0
		var p_r0 := pad_c + Vector3(cos(ang) * (pad_r * 0.78), 0.49, sin(ang) * (pad_r * 0.78))
		var p_r1 := pad_c + Vector3(cos(ang_next) * (pad_r * 0.78), 0.49, sin(ang_next) * (pad_r * 0.78))
		_geo_add_beam(g_nn, p_r0, p_r1, 0.22, 0.07, col_mark)

	# Docked Micro-Aerocraft (`停靠微型浮空器`: sleek cyber hover-shuttle parked on pad!)
	if with_craft:
		var yaw_c := (PI * 0.5 if inward > 0.0 else -PI * 0.5) + 0.22
		var bs := Basis(Vector3.UP, yaw_c)
		var cp := pad_c + Vector3(inward * (pad_r * 0.12), 1.15, pad_r * 0.18)
		var dark_hull := Color(0.24, 0.28, 0.36, sa)
		var cyan_thr := Color(0.14, 0.90, 1.00, sa)
		# Landing skids
		for sx_s: float in [-1.1, 1.1]:
			g_mt.add_box(Vector3(0.22, 0.42, 3.6), cp + bs * Vector3(sx_s, -0.42, 0.0), yaw_c, dark_hull)
		# Faceted titanium fuselage + sapphire canopy + twin hover nacelles + glowing thruster vents
		g_mt.add_box(Vector3(2.2, 0.85, 5.2), cp, yaw_c, col_champ)
		g_gl.add_box(Vector3(1.65, 0.62, 2.5), cp + bs * Vector3(0.0, 0.52, 0.45), yaw_c, col_glass)
		for sx_n: float in [-1.45, 1.45]:
			g_mt.add_box(Vector3(0.72, 0.56, 3.2), cp + bs * Vector3(sx_n, -0.05, -0.2), yaw_c, dark_hull)
			g_nn.add_box(Vector3(0.54, 0.24, 2.4), cp + bs * Vector3(sx_n, -0.22, -0.2), yaw_c, cyan_thr)
		# Tail stabilizer fin + navigation strobe
		g_mt.add_box(Vector3(0.18, 1.05, 1.1), cp + bs * Vector3(0.0, 0.72, -2.0), yaw_c, col_champ)
		g_nn.add_box(Vector3(1.5, 0.18, 0.20), cp + bs * Vector3(0.0, 0.05, -2.62), yaw_c, col_warn)


static func _add_star_ring_crown(geos: Dictionary, apex_base: Vector3, crown_w: float,
		crown_h: float, neon_pri: Color, neon_sec: Color, neon_gold: Color,
		neon_warn: Color, col_champ: Color, col_glass: Color, _sa: float) -> void:
	var g_mt := _geo(geos, "metal")
	var g_gl := _geo(geos, "facade_glass")
	var g_nn := _geo(geos, "neon")

	var lan_h := minf(crown_h * 0.46, 11.0)
	g_gl.add_cylinder(crown_w * 0.42, lan_h, 10, apex_base, col_glass)
	g_mt.add_cylinder(crown_w * 0.48, 0.75, 10, apex_base + Vector3(0, lan_h, 0), col_champ)
	g_nn.add_cylinder(crown_w * 0.49, 0.38, 10, apex_base + Vector3(0, lan_h * 0.5, 0), neon_gold)

	# Dual Tilted Concentric Holographic Star-Rings (`全息星环冠冕`)
	var ring_c := apex_base + Vector3(0, minf(lan_h + 3.6, crown_h * 0.58), 0)
	var r_outer := maxf(5.5, crown_w * 0.64)
	var r_inner := maxf(3.8, crown_w * 0.44)
	var segs := 12
	var tilt_a := Basis(Vector3(1, 0, 0.35).normalized(), deg_to_rad(22.0))
	var tilt_b := Basis(Vector3(-0.35, 0, 1).normalized(), deg_to_rad(-24.0))
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0_o := ring_c + tilt_a * Vector3(cos(a0) * r_outer, 0.0, sin(a0) * r_outer)
		var p1_o := ring_c + tilt_a * Vector3(cos(a1) * r_outer, 0.0, sin(a1) * r_outer)
		_geo_add_beam(g_mt, p0_o, p1_o, 0.42, 0.42, col_champ)
		_geo_add_beam(g_nn, p0_o + Vector3(0, 0.28, 0), p1_o + Vector3(0, 0.28, 0), 0.32, 0.32, neon_pri)
		if i % 3 == 0:
			# Star-point radial spike & diagonal strut to lantern core
			var spike_tip := ring_c + tilt_a * Vector3(cos(a0) * (r_outer + 1.8), 0.0, sin(a0) * (r_outer + 1.8))
			_geo_add_beam(g_nn, p0_o, spike_tip, 0.26, 0.26, neon_gold)
			_geo_add_beam(g_mt, apex_base + Vector3(0, lan_h, 0), p0_o, 0.28, 0.28, col_champ)

		var p0_i := ring_c + tilt_b * Vector3(cos(a0) * r_inner, 0.0, sin(a0) * r_inner)
		var p1_i := ring_c + tilt_b * Vector3(cos(a1) * r_inner, 0.0, sin(a1) * r_inner)
		_geo_add_beam(g_nn, p0_i, p1_i, 0.30, 0.30, neon_sec)

	# Central needle spire + top crimson aviation strobe (clamped strictly inside crown_h)
	var spire_h := maxf(3.0, crown_h - lan_h - 0.8)
	g_mt.add_cylinder(0.62, spire_h, 6, apex_base + Vector3(0, lan_h, 0), col_champ)
	g_nn.add_box(Vector3(0.95, 0.95, 0.95), apex_base + Vector3(0, lan_h + spire_h, 0), 0.0, neon_warn)


# =================================================================== 2 & 3. High-Altitude Skybridges & Portals

static func _build_half_portal_skybridge(geos: Dictionary, bridge_records: Array,
		pb: Dictionary, cx: int, detail: int) -> void:
	# Chunk 7 builds [-x_span .. 0], Chunk 8 builds [0 .. +x_span] so geometry never crosses chunk border
	var x_span := float(pb["x_span"])
	var z := float(pb["z"])
	var y := float(pb["y"])
	var width := float(pb["width"])
	var tint_raw: Color = V5_NEON[int(pb["tint_idx"]) % V5_NEON.size()]
	var sa := 0.41
	var tint := _with_a(tint_raw, sa)
	var gold := _with_a(Color(1.00, 0.80, 0.38), sa)
	var warn := _with_a(Color(1.00, 0.18, 0.24), sa)
	var champ := Color(0.80, 0.76, 0.68, sa)
	var glass := Color(0.62, 0.86, 1.00, sa)

	var x0 := -x_span if cx == 7 else 0.0
	var x1 := 0.0 if cx == 7 else x_span
	var seg_len := x1 - x0
	var mid := Vector3((x0 + x1) * 0.5, y, z)
	var outer_x := -x_span if cx == 7 else x_span

	bridge_records.append({
		"start": Vector3(x0, 0.0, z),
		"end": Vector3(x1, 0.0, z),
		"y": y,
		"width": width,
	})

	var g_mt := _geo(geos, "metal")
	var g_gl := _geo(geos, "facade_glass")
	var g_nn := _geo(geos, "neon")

	# Lower structural keel + double-deck sapphire glass sky-gallery + upper aviation beacon truss
	g_mt.add_box(Vector3(seg_len + 0.4, 0.95, width + 0.7), mid + Vector3(0, -0.5, 0), 0.0, champ)
	g_gl.add_box(Vector3(seg_len + 0.2, 3.6, width - 0.6), mid + Vector3(0, 1.8, 0), 0.0, glass)
	g_mt.add_box(Vector3(seg_len + 0.4, 0.65, width + 0.6), mid + Vector3(0, 3.9, 0), 0.0, champ)
	for sz_n: float in [-1.0, 1.0]:
		var z_off := sz_n * (width * 0.5 + 0.36)
		g_nn.add_box(Vector3(seg_len, 0.34, 0.28), mid + Vector3(0, -0.5, z_off), 0.0, tint)
		g_nn.add_box(Vector3(seg_len, 0.26, 0.24), mid + Vector3(0, 3.95, z_off), 0.0, gold)

	if detail == 0:
		return

	# Upper second-tier observation truss & portal arch ribs
	g_gl.add_box(Vector3(seg_len, 2.2, width * 0.64), mid + Vector3(0, 5.3, 0), 0.0, glass)
	g_mt.add_box(Vector3(seg_len + 0.3, 0.45, width * 0.72), mid + Vector3(0, 6.6, 0), 0.0, champ)

	var bays := clampi(int(seg_len / 9.5), 4, 9)
	for bi in bays:
		var bx := lerpf(x0 + 2.0, x1 - 2.0, float(bi) / float(maxi(1, bays - 1)))
		g_mt.add_box(Vector3(0.46, 7.2, width + 0.85), Vector3(bx, y + 3.1, z), 0.0, champ)
		if bi % 2 == 0:
			g_nn.add_box(Vector3(0.40, 0.38, 0.40), Vector3(bx, y + 7.1, z), 0.0, warn)

	# Anchor portal collar where bridge meets Gateway Megastructure + Center Light-Gate Crest near x = 0
	g_mt.add_box(Vector3(3.2, 8.6, width + 2.2), Vector3(outer_x, y + 3.1, z), 0.0, champ)
	var gate_x := -3.2 if cx == 7 else 3.2
	g_mt.add_box(Vector3(6.2, 1.1, width + 2.6), Vector3(gate_x, y - 1.3, z), 0.0, champ)
	g_nn.add_box(Vector3(6.0, 0.48, width + 2.8), Vector3(gate_x, y - 1.85, z), 0.0, tint)
	g_nn.add_box(Vector3(5.6, 0.42, width + 1.8), Vector3(gate_x, y + 7.05, z), 0.0, gold)


static func _build_wing_skybridges_cz21(geos: Dictionary, bridge_records: Array,
		side_s: float, detail: int) -> void:
	var p_a := Vector3(side_s * 120.0, 0.0, 5294.0)
	var p_b := Vector3(side_s * 182.0, 0.0, 5370.0)
	for wb in WING_BRIDGES_CZ21:
		var wy := float(wb["y"])
		var width := float(wb["width"])
		var tint: Color = V5_NEON[int(wb["tint_idx"]) % V5_NEON.size()]
		_emit_streamlined_skybridge(geos, bridge_records, p_a, p_b, wy, width, tint, detail)


static func _build_corridor_high_skybridges(geos: Dictionary, bridge_records: Array,
		cand_lots: Array, detail: int) -> void:
	var max_bridges := 3 if detail >= 1 else 1
	var built := 0
	for i in cand_lots.size():
		if built >= max_bridges:
			break
		var a: Dictionary = cand_lots[i]
		var ca: Vector3 = a["center"]
		var fa: Vector2 = a["footprint"]
		var ha := float(a["height"])
		if ha < 175.0:
			continue
		for j in range(i + 1, cand_lots.size()):
			if built >= max_bridges:
				break
			var b: Dictionary = cand_lots[j]
			var cb: Vector3 = b["center"]
			var fb: Vector2 = b["footprint"]
			var hb := float(b["height"])
			if hb < 175.0:
				continue
			var d_xz := Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if d_xz < 16.0 or d_xz > 135.0:
				continue
			var dir := Vector3(cb.x - ca.x, 0.0, cb.z - ca.z).normalized()
			var ra := (absf(dir.x) * fa.x + absf(dir.z) * fa.y) * 0.36
			var rb := (absf(dir.x) * fb.x + absf(dir.z) * fb.y) * 0.36
			var start := ca + dir * ra
			var end := cb - dir * rb
			var span := start.distance_to(end)
			if span < 8.0 or span > 96.0:
				continue
			var h_cap := minf(minf(ha, hb) * 0.80, 505.0)
			if h_cap < 162.0:
				continue
			var seed_pair := absi(int(a["seed"]) ^ (int(b["seed"]) * 13))
			var y_try := lerpf(158.0, h_cap, float(seed_pair % 100) / 100.0)
			if not is_segment_clear_of_target_trajectory(start, end, y_try, 40.0):
				continue
			var tint: Color = V5_NEON[seed_pair % V5_NEON.size()]
			_emit_streamlined_skybridge(geos, bridge_records, start, end, y_try, 5.4, tint, detail)
			built += 1


static func _emit_streamlined_skybridge(geos: Dictionary, bridge_records: Array,
		start: Vector3, end: Vector3, y: float, width: float, tint_raw: Color, detail: int) -> void:
	var dir := end - start
	dir.y = 0.0
	var length := dir.length()
	if length < 6.0:
		return
	dir /= length
	var mid := (start + end) * 0.5
	var yaw := atan2(-dir.z, dir.x)
	var bs := Basis(Vector3.UP, yaw)
	var sa := clampf(fposmod(absf(mid.x * 0.017 + mid.z * 0.013), 0.90) + 0.05, 0.05, 0.95)
	var champ := Color(0.80, 0.76, 0.68, sa)
	var glass := Color(0.58, 0.85, 1.00, sa)
	var tint := _with_a(tint_raw, sa)
	var warn := _with_a(Color(1.00, 0.20, 0.26), sa)

	bridge_records.append({"start": start, "end": end, "y": y, "width": width})

	var g_mt := _geo(geos, "metal")
	var g_gl := _geo(geos, "facade_glass")
	var g_nn := _geo(geos, "neon")

	g_mt.add_box(Vector3(length + 3.0, 0.85, width + 0.5), mid + Vector3(0, y - 0.42, 0), yaw, champ)
	g_gl.add_box(Vector3(length + 1.6, 3.3, width - 0.5), mid + Vector3(0, y + 1.65, 0), yaw, glass)
	for s: float in [-1.0, 1.0]:
		var off := bs * Vector3(0.0, 0.0, float(s) * (width * 0.5 + 0.28))
		g_nn.add_box(Vector3(length + 1.0, 0.28, 0.24), mid + off + Vector3(0, y - 0.42, 0), yaw, tint)
	if detail == 0:
		return

	# Double-deck upper sky-walk + diagonal Warren beacon ribs
	g_mt.add_box(Vector3(length + 2.4, 0.55, width + 0.4), mid + Vector3(0, y + 3.55, 0), yaw, champ)
	g_gl.add_box(Vector3(length * 0.76, 1.8, width * 0.68), mid + Vector3(0, y + 4.7, 0), yaw, glass)
	g_mt.add_box(Vector3(length * 0.78, 0.40, width * 0.74), mid + Vector3(0, y + 5.8, 0), yaw, champ)
	var ribs := clampi(int(length / 8.5), 3, 10)
	for ri in ribs:
		var tr := -0.44 + 0.88 * float(ri) / float(maxi(1, ribs - 1))
		var rp := mid + bs * Vector3(length * tr, 0.0, 0.0)
		g_mt.add_box(Vector3(0.42, 4.3, width + 0.72), rp + Vector3(0, y + 1.7, 0), yaw, champ)
	g_nn.add_box(Vector3(0.55, 0.55, 0.55), mid + Vector3(0, y + 6.25, 0), yaw, warn)
	for ep in [start, end]:
		var ept: Vector3 = ep
		g_mt.add_box(Vector3(2.6, 5.2, width + 1.5), ept + Vector3(0, y + 1.6, 0), yaw, champ)


# =================================================================== 4. Existing Trajectory-Side Tower Enhancements

static func _enhance_trajectory_tower(geos: Dictionary, _billboards: Array,
		lot: Dictionary, dist_traj: float, detail: int, rng: RandomNumberGenerator) -> void:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h := float(lot["height"])
	var style := int(lot.get("style", 0)) % 8
	var seed_i := int(lot["seed"])
	var sa := clampf(0.04 + 0.92 * (float(seed_i & 0xffff) / 65535.0), 0.04, 0.96)

	var near_xz := nearest_trajectory_point_xz(Vector2(c.x, c.z))
	var to_traj := near_xz - Vector2(c.x, c.z)
	var n_face := Vector3(0.0, 0.0, -1.0)
	if absf(to_traj.x) >= absf(to_traj.y):
		n_face = Vector3(1.0 if to_traj.x >= 0.0 else -1.0, 0.0, 0.0)
	else:
		n_face = Vector3(0.0, 0.0, 1.0 if to_traj.y >= 0.0 else -1.0)
	var yaw := atan2(n_face.x, n_face.z)
	var right := Vector3(n_face.z, 0.0, -n_face.x)
	var face_w := fp.x if absf(n_face.z) > 0.5 else fp.y
	var half_d := (fp.y if absf(n_face.z) > 0.5 else fp.x) * 0.5

	var champ := Color(0.79, 0.75, 0.68, sa)
	var dark_m := Color(0.30, 0.34, 0.42, sa)
	var glass := Color(0.68, 0.88, 1.00, sa)
	var conc := Color(0.56, 0.59, 0.66, sa)
	var roof_c := Color(0.22, 0.24, 0.30, sa)
	var neon_a := _with_a(V5_NEON[seed_i % V5_NEON.size()], sa)
	var neon_w := _with_a(Color(1.00, 0.80, 0.40), sa)
	var neon_bio := _with_a(Color(0.14, 0.95, 0.78), sa)
	var neon_warn := _with_a(Color(1.00, 0.18, 0.24), sa)
	var uvo := Vector2(float(seed_i & 127) * 0.5, float((seed_i >> 7) & 127) * 0.4)

	var g_gl := _geo(geos, "facade_glass")
	var g_mt := _geo(geos, "metal")
	var g_nn := _geo(geos, "neon")

	# Pick mid-to-high altitude slots (78..445 m) biased toward eye-level of the local trajectory!
	var local_traj_y := target_altitude_at_z(c.z)
	var y_top_usable := minf(450.0, h * 0.82)
	if y_top_usable < 86.0 or face_w < 15.0:
		return

	var y_primary := clampf(local_traj_y + rng.randf_range(-18.0, 32.0), 82.0, y_top_usable)

	if detail == 0:
		# Lightweight far silhouette: mid-air sky-lobby collar + horizon neon ring (< 48 tris)
		var sc0 := _shaft_inset_at_y(style, y_primary, h)
		var w0 := face_w * sc0
		var d0 := half_d * sc0
		var p0 := c + n_face * (d0 * 0.55) + Vector3(0.0, y_primary, 0.0)
		var hx0 := (w0 * 0.46 if absf(n_face.z) > 0.5 else d0 * 0.65)
		var hz0 := (d0 * 0.65 if absf(n_face.z) > 0.5 else w0 * 0.46)
		if is_box_clear_of_all_corridors(p0.x, p0.z, hx0, hz0, y_primary - 4.0, y_primary + 4.5, 4.0):
			g_gl.add_box(Vector3(w0 * 0.86, 6.8, d0 * 1.15), p0, yaw, glass, 1.0, uvo)
			g_nn.add_box(Vector3(w0 * 0.90, 0.55, d0 * 1.20), p0 + Vector3(0, -3.5, 0), yaw, neon_a)
		return

	# ---------------- Detail == 1 Trajectory-Facing Sky-Lobby, Louver Belts, Fins & Drone-Pad ----------------
	var levels: Array[float] = [y_primary]
	if h >= 210.0 and y_top_usable - 82.0 > 75.0:
		var y_sec := clampf(y_primary + (78.0 if y_primary < h * 0.48 else -74.0), 80.0, y_top_usable)
		if absf(y_sec - y_primary) >= 38.0:
			levels.append(y_sec)
	if h >= 340.0 and dist_traj < 185.0:
		var y_third := clampf(h * 0.74, 240.0, y_top_usable)
		if absf(y_third - levels[0]) >= 42.0 and (levels.size() < 2 or absf(y_third - levels[1]) >= 42.0):
			levels.append(y_third)

	for li in levels.size():
		var yl := levels[li]
		var sc := _shaft_inset_at_y(style, yl, h)
		var eff_w := face_w * sc
		var eff_hd := half_d * sc
		if eff_w < 11.0 or eff_hd < 5.5:
			continue

		if li == 0:
			# 1) Double-Height Cantilevered Sky-Lobby (`双层挑高空中大堂`: glass box + titanium louvers + warm gold/ice cyan bands)
			# Anchored deep inside the shaft (from 0.25*eff_hd out to eff_hd + cant_out) so it NEVER floats on tapered/twisted shafts!
			var cant_out := minf(3.4, fp.x * 0.08)
			var box_depth := eff_hd * 0.78 + cant_out
			var box_w := clampf(eff_w * 0.76, 10.0, 34.0)
			var lobby_h := 8.2
			var center_offset := eff_hd + cant_out - box_depth * 0.5
			var l_pos := c + n_face * center_offset + Vector3(0.0, yl, 0.0)
			var b_hx := absf(right.x) * (box_w * 0.5 + 0.6) + absf(n_face.x) * (box_depth * 0.5 + 0.6)
			var b_hz := absf(right.z) * (box_w * 0.5 + 0.6) + absf(n_face.z) * (box_depth * 0.5 + 0.6)
			if is_box_clear_of_all_corridors(l_pos.x, l_pos.z, b_hx, b_hz, yl - 5.5, yl + 6.5, 6.0):
				g_mt.add_box(Vector3(box_w + 1.0, 0.85, box_depth + 0.8), l_pos + Vector3(0, -lobby_h * 0.5 - 0.4, 0), yaw, champ)
				g_gl.add_box(Vector3(box_w, lobby_h, box_depth), l_pos, yaw, glass, 1.0, uvo)
				g_mt.add_box(Vector3(box_w + 1.2, 0.75, box_depth + 1.0), l_pos + Vector3(0, lobby_h * 0.5 + 0.38, 0), yaw, champ)
				var front_p := c + n_face * (eff_hd + cant_out + 0.18) + Vector3(0.0, yl, 0.0)
				for k in 3:
					var ly_s := -2.2 + float(k) * 2.2
					g_mt.add_box(Vector3(box_w + 0.6, 0.22, 0.48), front_p + Vector3(0, ly_s, 0), yaw, champ)
				g_nn.add_box(Vector3(box_w + 0.8, 0.30, 0.28), front_p + Vector3(0, -lobby_h * 0.5 - 0.42, 0), yaw, neon_w)
				g_nn.add_box(Vector3(box_w * 0.92, 0.26, 0.26), front_p + Vector3(0, lobby_h * 0.5 + 0.42, 0), yaw, neon_a)
				# Terrace sky-garden planter on top of the Sky-Lobby roof!
				g_nn.add_box(Vector3(box_w * 0.68, 0.34, 0.95), front_p - n_face * 0.8 + Vector3(0, lobby_h * 0.5 + 0.92, 0), yaw, neon_bio)
		else:
			# 2) Mechanical Refuge Louver Belt & Setback Terrace Collar (`外立面机械设备层百叶带与退台露台`)
			var collar_wx := fp.x * sc + 1.2
			var collar_wz := fp.y * sc + 1.2
			if is_box_clear_of_all_corridors(c.x, c.z, collar_wx * 0.5, collar_wz * 0.5, yl - 3.0, yl + 3.5, 5.0):
				g_mt.add_box(Vector3(collar_wx * 0.97, 4.2, collar_wz * 0.97), c + Vector3(0, yl, 0), 0.0, dark_m)
				g_mt.add_box(Vector3(collar_wx, 0.55, collar_wz), c + Vector3(0, yl - 2.2, 0), 0.0, champ)
				g_mt.add_box(Vector3(collar_wx, 0.55, collar_wz), c + Vector3(0, yl + 2.2, 0), 0.0, champ)
				g_nn.add_box(Vector3(collar_wx + 0.3, 0.26, collar_wz + 0.3), c + Vector3(0, yl + 2.5, 0), 0.0, neon_a if li % 2 == 1 else neon_w)

	# 3) Cantilevered Drone-Dock / High-Altitude Helipad on close hero towers (strictly staying inside lot footprint + 3.2m safe lip!)
	if h >= 148.0 and dist_traj < 215.0 and (seed_i % 3 != 2):
		var y_pad := clampf(local_traj_y + ((seed_i % 5) - 2) * 14.0, 92.0, minf(430.0, h * 0.78))
		if absf(y_pad - y_primary) < 15.0:
			y_pad = clampf(y_primary + 24.0, 92.0, minf(435.0, h * 0.80))
		var sc_p := _shaft_inset_at_y(style, y_pad, h)
		var eff_hd_p := half_d * sc_p
		var pad_r := clampf(minf(face_w * sc_p * 0.24, 6.2), 4.2, 6.2)
		# Keep pad center close to shaft edge so outer rim stays within footprint + 2.4m
		var pad_pos := c + n_face * minf(eff_hd_p + pad_r * 0.52, half_d - pad_r * 0.48 + 2.2) + right * (face_w * sc_p * 0.16) + Vector3(0, y_pad, 0)
		if is_box_clear_of_all_corridors(pad_pos.x, pad_pos.z, pad_r + 1.0, pad_r + 1.0, y_pad - 6.0, y_pad + 4.0, 9.0):
			var anchor := c + n_face * (eff_hd_p * 0.45) + right * (face_w * sc_p * 0.16) + Vector3(0, y_pad - 5.2, 0)
			var inward_x := n_face.x if absf(n_face.x) > 0.5 else 1.0
			_add_helipad_with_aerocraft(geos, pad_pos, pad_r, anchor, inward_x,
				neon_w, neon_warn, champ, conc, roof_c, glass, sa, (seed_i % 2 == 0))

	# 4) Vertical Structural Blade Fins (`垂直结构翼片`) framing the trajectory-facing elevation (75m..min(430m, 0.78*h))
	if not (style in [0, 1]) and h >= 135.0:
		var fin_y0 := 72.0
		var fin_y1 := minf(430.0, h * 0.76)
		if fin_y1 - fin_y0 > 28.0:
			var sc_top := _shaft_inset_at_y(style, fin_y1, h)
			var sc_bot := _shaft_inset_at_y(style, fin_y0, h)
			for s_side: float in [-1.0, 1.0]:
				var lat_b := right * (s_side * face_w * sc_bot * 0.34)
				var lat_t := right * (s_side * face_w * sc_top * 0.34)
				var p_b := c + n_face * (half_d * sc_bot + 0.25) + lat_b + Vector3(0, fin_y0, 0)
				var p_t := c + n_face * (half_d * sc_top + 0.25) + lat_t + Vector3(0, fin_y1, 0)
				var mid_f := (p_b + p_t) * 0.5
				if is_box_clear_of_all_corridors(mid_f.x, mid_f.z, 1.2, 1.2, fin_y0, fin_y1, 5.0):
					_geo_add_beam(g_mt, p_b, p_t, 0.52, 0.95, champ)
					if s_side > 0.0:
						_geo_add_beam(g_nn, p_b + n_face * 0.32, p_t + n_face * 0.32, 0.24, 0.24, neon_a)


# =================================================================== Internal Geometry & Math Helpers

static func _shaft_inset_at_y(style: int, y: float, h: float) -> float:
	var t := clampf(y / maxf(h, 1.0), 0.0, 1.0)
	match style:
		0: # helical_twist (inscribed safe circle)
			return lerpf(0.64, 0.48, t)
		1: # parabolic_sail
			return lerpf(0.76, 0.40, t)
		2: # setback_terrace
			if t < 0.34: return 0.88
			if t < 0.58: return 0.74
			if t < 0.80: return 0.59
			return 0.45
		3: # twin_skybridge
			return 0.68
		4: # crystal_diagrid
			return lerpf(0.82, 0.48, t)
		5: # bio_garden_cylinder
			return 0.82
		6: # galleria_podium_tower
			return 0.64
		_: # supertall_portal
			return lerpf(0.80, 0.61, t)


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]


static func _total_tris(geos: Dictionary) -> int:
	var t := 0
	for k in geos:
		t += (geos[k] as Geo).tri_count()
	return t


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


## Appends an arbitrarily oriented 3D rectangular beam (12 tris) directly into a `Geo` bucket.
static func _geo_add_beam(g: Geo, a: Vector3, b_pt: Vector3, width: float, depth: float,
		tint: Color) -> void:
	var axis := b_pt - a
	var l := axis.length()
	if l < 0.05:
		return
	var dir_y := axis / l
	var ref := Vector3.UP if absf(dir_y.y) < 0.92 else Vector3.RIGHT
	var dir_x := ref.cross(dir_y).normalized()
	var dir_z := dir_x.cross(dir_y).normalized()
	var bs := Basis(dir_x, dir_y, dir_z)
	var pos := (a + b_pt) * 0.5
	var h := Vector3(width * 0.5, l * 0.5, depth * 0.5)
	var p := [
		pos + bs * Vector3(-h.x, -h.y, -h.z), pos + bs * Vector3(h.x, -h.y, -h.z),
		pos + bs * Vector3(h.x, h.y, -h.z), pos + bs * Vector3(-h.x, h.y, -h.z),
		pos + bs * Vector3(-h.x, -h.y, h.z), pos + bs * Vector3(h.x, -h.y, h.z),
		pos + bs * Vector3(h.x, h.y, h.z), pos + bs * Vector3(-h.x, h.y, h.z),
	]
	_geo_quad(g, p[1], p[2], p[6], p[5], bs * Vector3.RIGHT, depth, l, tint)
	_geo_quad(g, p[0], p[4], p[7], p[3], bs * Vector3.LEFT, depth, l, tint)
	_geo_quad(g, p[3], p[7], p[6], p[2], bs * Vector3.UP, width, depth, tint)
	_geo_quad(g, p[0], p[1], p[5], p[4], bs * Vector3.DOWN, width, depth, tint)
	_geo_quad(g, p[4], p[5], p[6], p[7], bs * Vector3.BACK, width, l, tint)
	_geo_quad(g, p[0], p[3], p[2], p[1], bs * Vector3.FORWARD, width, l, tint)


static func _geo_quad(g: Geo, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		n: Vector3, u_len: float, v_len: float, tint: Color) -> void:
	var base := g.verts.size()
	g.verts.append(a); g.verts.append(b); g.verts.append(c); g.verts.append(d)
	g.norms.append(n); g.norms.append(n); g.norms.append(n); g.norms.append(n)
	g.uvs.append(Vector2(0.0, 0.0))
	g.uvs.append(Vector2(u_len, 0.0))
	g.uvs.append(Vector2(u_len, v_len))
	g.uvs.append(Vector2(0.0, v_len))
	g.cols.append(tint); g.cols.append(tint); g.cols.append(tint); g.cols.append(tint)
	g.idx.append(base); g.idx.append(base + 2); g.idx.append(base + 1)
	g.idx.append(base); g.idx.append(base + 3); g.idx.append(base + 2)


static func _dist_to_oval_2d(p: Vector2) -> float:
	var d := minf(
		_dist_point_seg_2d(p, Vector2(OVAL_R_M, OVAL_Z0_M), Vector2(OVAL_R_M, OVAL_Z1_M)),
		_dist_point_seg_2d(p, Vector2(-OVAL_R_M, OVAL_Z0_M), Vector2(-OVAL_R_M, OVAL_Z1_M)))
	if p.y >= OVAL_Z1_M:
		d = minf(d, absf(p.distance_to(Vector2(0.0, OVAL_Z1_M)) - OVAL_R_M))
	elif p.y <= OVAL_Z0_M:
		d = minf(d, absf(p.distance_to(Vector2(0.0, OVAL_Z0_M)) - OVAL_R_M))
	return d


static func _nearest_on_seg_2d(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8:
		return a
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return a + ab * t


static func _dist_point_seg_2d(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(_nearest_on_seg_2d(p, a, b))


static func _nearest_on_polyline_2d(p: Vector2, pts: Array) -> Vector2:
	var best := p
	var bd := 1e20
	for i in pts.size() - 1:
		var q := _nearest_on_seg_2d(p, pts[i], pts[i + 1])
		var d := p.distance_to(q)
		if d < bd:
			bd = d
			best = q
	return best


static func _dist_to_polyline_2d(p: Vector2, pts: Array) -> float:
	return p.distance_to(_nearest_on_polyline_2d(p, pts))


static func _dist_box_seg_2d(cx_m: float, cz_m: float, hx: float, hz: float,
		a: Vector2, b: Vector2) -> float:
	# Exact conservative minimum 2D distance from axis-aligned rectangle [cx+-hx, cz+-hz] to segment ab
	var best := 1e20
	var corners := [
		Vector2(cx_m - hx, cz_m - hz),
		Vector2(cx_m + hx, cz_m - hz),
		Vector2(cx_m + hx, cz_m + hz),
		Vector2(cx_m - hx, cz_m + hz),
	]
	for cn in corners:
		best = minf(best, _dist_point_seg_2d(cn, a, b))
	for k in 5:
		var q := a.lerp(b, float(k) * 0.25)
		var dx := maxf(absf(q.x - cx_m) - hx, 0.0)
		var dz := maxf(absf(q.y - cz_m) - hz, 0.0)
		best = minf(best, sqrt(dx * dx + dz * dz))
	return best
