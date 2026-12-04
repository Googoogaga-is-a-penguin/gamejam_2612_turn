extends RefCounted
## Unified 3D obstacle queries, exact 2D OBB geometry, and anchor-relative 3D A*
## path planner with 3D string-pulling for rooftop_parkour police & target vehicles.
##
## All coordinates and sizes in this module are in METRES (Godot +Y = up).

const CAR_PLAYER_HEADROOM_M := 4.0
const CAR_SEP_MARGIN_M := 1.4
const STATIC_MARGIN_M := 1.2
const STATIC_TOP_MARGIN_M := 2.2
const STATIC_BOTTOM_MARGIN_M := 0.45

const JUMP_CORRIDOR_RADIUS_M := 0.45
const JUMP_CORRIDOR_Y_LO_M := 0.1
const JUMP_CORRIDOR_Y_HI_M := 1.9

const GRID_STEP_Y_M := 5.0
const MAX_EXPANSIONS := 480
const VERTICAL_MOVE_PENALTY := 0.42
const VERTICAL_MOVE_PENALTY_HF := 4.5
const DOWN_BELOW_PLANE_PENALTY := 0.85
const ALTITUDE_DEV_PENALTY := 0.04
const ALTITUDE_OVERSHOOT_PENALTY_HF := 1.6
const RAMP_DEV_PENALTY_HF := 0.55
const BELOW_PLANE_DEV_PENALTY := 0.35
const HEURISTIC_WEIGHT := 1.25
const MIN_SAFE_WORLD_Y_M := 12.0
const MAX_CLIMB_ABOVE_GOAL_M := 70.0
const MAX_DIP_BELOW_GOAL_M := 22.0
const MAX_CELLS := 48000

# ---- strict horizontal-plane 3m OBB connected component (must match traffic.gd) ----
const PLANE_DY_M := 2.8
const BRIDGE_EDGE_GAP_M := 3.0
# Extra reach beyond a component car's halo used when snapping grid nodes onto the
# continuous boundary (kills grid quantization holes when step_xz > BRIDGE_EDGE_GAP_M).
const COMPONENT_SNAP_MAX_MARGIN_M := 10.0

# Preallocated generation-stamped flat buffers for O(1) A* reset.
var _g_gen := PackedInt32Array()
var _closed_gen := PackedInt32Array()
var _clear_gen := PackedInt32Array()
var _clear_val := PackedByteArray()
var _g_score := PackedFloat32Array()
var _parent := PackedInt32Array()
var _heap_idx := PackedInt32Array()
var _heap_f := PackedFloat32Array()
var _heap_size := 0
var _gen := 0

# Per-plan unpacked flat obstacle buffers (zero Dictionary lookups in hot A* loop).
var _sb_n := 0
var _sb_min_x := PackedFloat32Array()
var _sb_max_x := PackedFloat32Array()
var _sb_min_y := PackedFloat32Array()
var _sb_max_y := PackedFloat32Array()
var _sb_min_z := PackedFloat32Array()
var _sb_max_z := PackedFloat32Array()

var _cb_n := 0
var _cb_px := PackedFloat32Array()
var _cb_pz := PackedFloat32Array()
var _cb_rxx := PackedFloat32Array()
var _cb_rxz := PackedFloat32Array()
var _cb_rzx := PackedFloat32Array()
var _cb_rzz := PackedFloat32Array()
var _cb_hx := PackedFloat32Array()
var _cb_hz := PackedFloat32Array()
var _cb_ymin := PackedFloat32Array()
var _cb_ymax := PackedFloat32Array()
var _cb_bb_minx := PackedFloat32Array()
var _cb_bb_maxx := PackedFloat32Array()
var _cb_bb_minz := PackedFloat32Array()
var _cb_bb_maxz := PackedFloat32Array()
var _cb_slab_hx := PackedFloat32Array()
var _cb_slab_hz := PackedFloat32Array()
var _cb_slab_ymin := PackedFloat32Array()
var _cb_slab_ymax := PackedFloat32Array()

# Precomputed 26-connectivity neighbor offsets (dx, dy, dz).
static var _NEIGHBORS_26: Array = []


func _init() -> void:
	_ensure_buffers()
	if _NEIGHBORS_26.is_empty():
		for dy in [0, 1, -1]:
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if dx == 0 and dy == 0 and dz == 0:
						continue
					_NEIGHBORS_26.append(Vector3i(dx, dy, dz))


func _ensure_buffers() -> void:
	if _g_gen.size() == MAX_CELLS:
		return
	_g_gen.resize(MAX_CELLS)
	_closed_gen.resize(MAX_CELLS)
	_clear_gen.resize(MAX_CELLS)
	_clear_val.resize(MAX_CELLS)
	_g_score.resize(MAX_CELLS)
	_parent.resize(MAX_CELLS)
	_heap_idx.resize(MAX_CELLS)
	_heap_f.resize(MAX_CELLS)
	_g_gen.fill(0)
	_closed_gen.fill(0)
	_clear_gen.fill(0)
	_gen = 0


# ================================================================== exact 2D OBB math
static func obb_overlap_xz(pos_a: Vector3, rx_a: Vector3, rz_a: Vector3, hx_a: float, hz_a: float,
		pos_b: Vector3, rx_b: Vector3, rz_b: Vector3, hx_b: float, hz_b: float, margin_m: float) -> Dictionary:
	var d := Vector2(pos_a.x - pos_b.x, pos_a.z - pos_b.z)
	var ax := Vector2(rx_a.x, rx_a.z)
	var az := Vector2(rz_a.x, rz_a.z)
	var bx := Vector2(rx_b.x, rx_b.z)
	var bz := Vector2(rz_b.x, rz_b.z)
	var ha_x := hx_a + margin_m * 0.5
	var ha_z := hz_a + margin_m * 0.5
	var hb_x := hx_b + margin_m * 0.5
	var hb_z := hz_b + margin_m * 0.5
	var best_pen := 1e9
	var best_axis := Vector2.ZERO
	for axis in [ax, az, bx, bz]:
		if axis.length_squared() < 1e-6:
			continue
		var proj_a := absf(ax.dot(axis)) * ha_x + absf(az.dot(axis)) * ha_z
		var proj_b := absf(bx.dot(axis)) * hb_x + absf(bz.dot(axis)) * hb_z
		var dist := d.dot(axis)
		var pen := (proj_a + proj_b) - absf(dist)
		if pen <= 0.0:
			return {"hit": false, "pen": 0.0, "push": Vector3.ZERO}
		if pen < best_pen:
			best_pen = pen
			best_axis = axis if dist >= 0.0 else -axis
	return {"hit": true, "pen": best_pen, "push": Vector3(best_axis.x, 0.0, best_axis.y) * best_pen}


## Fast allocation-free 4-axis SAT boolean overlap check in 2D XZ.
static func _obb_overlaps_fast(pax: float, paz: float, axx: float, axz: float, azx: float, azz: float,
		hax: float, haz: float, pbx: float, pbz: float, bxx: float, bxz: float, bzx: float, bzz: float,
		hbx: float, hbz: float, margin_m: float) -> bool:
	var dx := pax - pbx
	var dz := paz - pbz
	var half_m := margin_m * 0.5
	var ea_x := hax + half_m
	var ea_z := haz + half_m
	var eb_x := hbx + half_m
	var eb_z := hbz + half_m
	# Axis 1: ax
	var d1 := absf(dx * axx + dz * axz)
	var r1 := ea_x + absf(bxx * axx + bxz * axz) * eb_x + absf(bzx * axx + bzz * axz) * eb_z
	if d1 >= r1:
		return false
	# Axis 2: az
	var d2 := absf(dx * azx + dz * azz)
	var r2 := ea_z + absf(bxx * azx + bxz * azz) * eb_x + absf(bzx * azx + bzz * azz) * eb_z
	if d2 >= r2:
		return false
	# Axis 3: bx
	var d3 := absf(dx * bxx + dz * bxz)
	var r3 := eb_x + absf(axx * bxx + axz * bxz) * ea_x + absf(azx * bxx + azz * bxz) * ea_z
	if d3 >= r3:
		return false
	# Axis 4: bz
	var d4 := absf(dx * bzx + dz * bzz)
	var r4 := eb_z + absf(axx * bzx + axz * bzz) * ea_x + absf(azx * bzx + azz * bzz) * ea_z
	if d4 >= r4:
		return false
	return true


## Exact 2D Euclidean edge-to-edge distance between two oriented rectangles in XZ.
## Also returns the exact closest boundary segment endpoints (pt_a, pt_b) in 3D metres.
static func obb_edge_distance_xz(pos_a: Vector3, rx_a: Vector3, rz_a: Vector3, hx_a: float, hz_a: float,
		pos_b: Vector3, rx_b: Vector3, rz_b: Vector3, hx_b: float, hz_b: float) -> Dictionary:
	var ax := Vector2(rx_a.x, rx_a.z)
	var az := Vector2(rz_a.x, rz_a.z)
	var bx := Vector2(rx_b.x, rx_b.z)
	var bz := Vector2(rz_b.x, rz_b.z)
	ax = ax.normalized() if ax.length_squared() > 1e-6 else Vector2(1.0, 0.0)
	az = az.normalized() if az.length_squared() > 1e-6 else Vector2(0.0, 1.0)
	bx = bx.normalized() if bx.length_squared() > 1e-6 else Vector2(1.0, 0.0)
	bz = bz.normalized() if bz.length_squared() > 1e-6 else Vector2(0.0, 1.0)

	if _obb_overlaps_fast(pos_a.x, pos_a.z, ax.x, ax.y, az.x, az.y, hx_a, hz_a,
			pos_b.x, pos_b.z, bx.x, bx.y, bz.x, bz.y, hx_b, hz_b, 0.0):
		return {"dist": 0.0, "pt_a": pos_a, "pt_b": pos_b}

	var pa := Vector2(pos_a.x, pos_a.z)
	var pb := Vector2(pos_b.x, pos_b.z)
	var best_d2 := INF
	var sum_a := Vector2.ZERO
	var sum_b := Vector2.ZERO
	var tie_n := 0

	# For any two disjoint 2D convex polygons, a minimizing pair (p*, q*) always has
	# at least one endpoint at a polygon vertex. Averaging ties centers parallel edges.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var va := pa + ax * (sx * hx_a) + az * (sz * hz_a)
			var db := va - pb
			var lx := clampf(db.dot(bx), -hx_b, hx_b)
			var lz := clampf(db.dot(bz), -hz_b, hz_b)
			var qb := pb + bx * lx + bz * lz
			var d2 := va.distance_squared_to(qb)
			if d2 < best_d2 - 1e-4:
				best_d2 = d2
				sum_a = va
				sum_b = qb
				tie_n = 1
			elif absf(d2 - best_d2) <= 1e-4:
				sum_a += va
				sum_b += qb
				tie_n += 1

	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var vb := pb + bx * (sx * hx_b) + bz * (sz * hz_b)
			var da := vb - pa
			var lx := clampf(da.dot(ax), -hx_a, hx_a)
			var lz := clampf(da.dot(az), -hz_a, hz_a)
			var qa := pa + ax * lx + az * lz
			var d2 := qa.distance_squared_to(vb)
			if d2 < best_d2 - 1e-4:
				best_d2 = d2
				sum_a = qa
				sum_b = vb
				tie_n = 1
			elif absf(d2 - best_d2) <= 1e-4:
				sum_a += qa
				sum_b += vb
				tie_n += 1

	var inv_n := 1.0 / float(maxi(tie_n, 1))
	var avg_a := sum_a * inv_n
	var avg_b := sum_b * inv_n
	return {
		"dist": sqrt(maxf(best_d2, 0.0)),
		"pt_a": Vector3(avg_a.x, pos_a.y, avg_a.y),
		"pt_b": Vector3(avg_b.x, pos_b.y, avg_b.y),
	}


# ================================================================== exact 3D slab tests
static func segment_hits_aabb_f(ax: float, ay: float, az: float, bx: float, by: float, bz: float,
		min_x: float, min_y: float, min_z: float, max_x: float, max_y: float, max_z: float) -> bool:
	var tmin := 0.0
	var tmax := 1.0
	var dx := bx - ax
	if absf(dx) < 1e-8:
		if ax < min_x or ax > max_x:
			return false
	else:
		var inv_x := 1.0 / dx
		var t1 := (min_x - ax) * inv_x
		var t2 := (max_x - ax) * inv_x
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	var dy := by - ay
	if absf(dy) < 1e-8:
		if ay < min_y or ay > max_y:
			return false
	else:
		var inv_y := 1.0 / dy
		var t1 := (min_y - ay) * inv_y
		var t2 := (max_y - ay) * inv_y
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	var dz := bz - az
	if absf(dz) < 1e-8:
		if az < min_z or az > max_z:
			return false
	else:
		var inv_z := 1.0 / dz
		var t1 := (min_z - az) * inv_z
		var t2 := (max_z - az) * inv_z
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return false
	return true


static func _segment_aabb_interval_f(ax: float, ay: float, az: float, bx: float, by: float, bz: float,
		min_x: float, min_y: float, min_z: float, max_x: float, max_y: float, max_z: float) -> Vector2:
	var tmin := 0.0
	var tmax := 1.0
	var dx := bx - ax
	if absf(dx) < 1e-8:
		if ax < min_x or ax > max_x:
			return Vector2(1.0, -1.0)
	else:
		var inv_x := 1.0 / dx
		var t1 := (min_x - ax) * inv_x
		var t2 := (max_x - ax) * inv_x
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return Vector2(1.0, -1.0)
	var dy := by - ay
	if absf(dy) < 1e-8:
		if ay < min_y or ay > max_y:
			return Vector2(1.0, -1.0)
	else:
		var inv_y := 1.0 / dy
		var t1 := (min_y - ay) * inv_y
		var t2 := (max_y - ay) * inv_y
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return Vector2(1.0, -1.0)
	var dz := bz - az
	if absf(dz) < 1e-8:
		if az < min_z or az > max_z:
			return Vector2(1.0, -1.0)
	else:
		var inv_z := 1.0 / dz
		var t1 := (min_z - az) * inv_z
		var t2 := (max_z - az) * inv_z
		if t1 > t2:
			var tmp := t1; t1 = t2; t2 = tmp
		if t1 > tmin: tmin = t1
		if t2 < tmax: tmax = t2
		if tmin > tmax:
			return Vector2(1.0, -1.0)
	return Vector2(tmin, tmax)


# ================================================================== unified 3D clearance
## Multi-point + continuous 3D slab check for a player jump bridge between two decks.
static func is_deck_bridge_clear_3d(pt_a: Vector3, pt_b: Vector3, center_a: Vector3, center_b: Vector3,
		static_boxes: Array) -> bool:
	if static_boxes.is_empty():
		return true
	var r := JUMP_CORRIDOR_RADIUS_M
	for b in static_boxes:
		if not (b is Dictionary):
			continue
		var cx := float(b["cx"])
		var cz := float(b["cz"])
		var hx := float(b["hx"]) + r
		var hz := float(b["hz"]) + r
		var y_min := float(b["y0"]) - JUMP_CORRIDOR_Y_HI_M
		var y_max := float(b["y1"]) - JUMP_CORRIDOR_Y_LO_M
		if y_min >= y_max:
			continue
		if segment_hits_aabb_f(pt_a.x, pt_a.y, pt_a.z, pt_b.x, pt_b.y, pt_b.z,
				cx - hx, y_min, cz - hz, cx + hx, y_max, cz + hz):
			return false
		if segment_hits_aabb_f(center_a.x, center_a.y, center_a.z, center_b.x, center_b.y, center_b.z,
				cx - hx, y_min, cz - hz, cx + hx, y_max, cz + hz):
			return false
	return true


static func static_radius_for_car(car_half_m: Vector2) -> float:
	# Half-diagonal (not the max half extent): a rotated hull reaches up to
	# sqrt(hx^2 + hz^2) from its origin, so this guarantees zero overlap with
	# axis-aligned building/solid boxes at ANY heading.
	return sqrt(car_half_m.x * car_half_m.x + car_half_m.y * car_half_m.y) + STATIC_MARGIN_M


static func is_point_clear_static(pos_m: Vector3, radius_m: float, car_h: float, static_boxes: Array) -> bool:
	var y_top := pos_m.y + STATIC_TOP_MARGIN_M
	var y_bot := pos_m.y - car_h - STATIC_BOTTOM_MARGIN_M
	for b in static_boxes:
		if not (b is Dictionary):
			continue
		if y_top <= float(b["y0"]) or y_bot >= float(b["y1"]):
			continue
		if absf(pos_m.x - float(b["cx"])) < float(b["hx"]) + radius_m \
				and absf(pos_m.z - float(b["cz"])) < float(b["hz"]) + radius_m:
			return false
	return true


static func is_segment_clear_static(a_m: Vector3, b_m: Vector3, radius_m: float, car_h: float, static_boxes: Array) -> bool:
	if static_boxes.is_empty():
		return true
	var seg_min_x := minf(a_m.x, b_m.x) - radius_m
	var seg_max_x := maxf(a_m.x, b_m.x) + radius_m
	var seg_min_z := minf(a_m.z, b_m.z) - radius_m
	var seg_max_z := maxf(a_m.z, b_m.z) + radius_m
	var seg_min_y := minf(a_m.y, b_m.y) - car_h - STATIC_BOTTOM_MARGIN_M
	var seg_max_y := maxf(a_m.y, b_m.y) + STATIC_TOP_MARGIN_M
	for b in static_boxes:
		if not (b is Dictionary):
			continue
		var y0 := float(b["y0"])
		var y1 := float(b["y1"])
		if seg_max_y <= y0 or seg_min_y >= y1:
			continue
		var cx := float(b["cx"])
		var cz := float(b["cz"])
		var hx := float(b["hx"])
		var hz := float(b["hz"])
		if seg_max_x <= cx - hx or seg_min_x >= cx + hx:
			continue
		if seg_max_z <= cz - hz or seg_min_z >= cz + hz:
			continue
		if segment_hits_aabb_f(a_m.x, a_m.y, a_m.z, b_m.x, b_m.y, b_m.z,
				cx - hx - radius_m, y0 - STATIC_TOP_MARGIN_M, cz - hz - radius_m,
				cx + hx + radius_m, y1 + car_h + STATIC_BOTTOM_MARGIN_M, cz + hz + radius_m):
			return false
	return true


static func is_point_clear_cars(pos_m: Vector3, rx: Vector3, rz: Vector3, hx: float, hz: float,
		car_h: float, car_boxes: Array, margin_m := CAR_SEP_MARGIN_M) -> bool:
	var y_min_a := pos_m.y - car_h
	var y_max_a := pos_m.y + CAR_PLAYER_HEADROOM_M
	for ob in car_boxes:
		if y_min_a >= float(ob["y_max"]) or y_max_a <= float(ob["y_min"]):
			continue
		var op: Vector3 = ob["pos"]
		var o_rx: Vector3 = ob["rx"]
		var o_rz: Vector3 = ob["rz"]
		if _obb_overlaps_fast(pos_m.x, pos_m.z, rx.x, rx.z, rz.x, rz.z, hx, hz,
				op.x, op.z, o_rx.x, o_rx.z, o_rz.x, o_rz.z, float(ob["hx"]), float(ob["hz"]), margin_m):
			return false
	return true


static func is_segment_clear_cars(a_m: Vector3, b_m: Vector3, rx: Vector3, rz: Vector3,
		hx: float, hz: float, car_h: float, car_boxes: Array, margin_m := CAR_SEP_MARGIN_M) -> bool:
	if car_boxes.is_empty():
		return true
	var seg_min_y := minf(a_m.y, b_m.y) - car_h
	var seg_max_y := maxf(a_m.y, b_m.y) + CAR_PLAYER_HEADROOM_M
	var sub_r := sqrt(hx * hx + hz * hz) + margin_m
	var seg_min_x := minf(a_m.x, b_m.x) - sub_r
	var seg_max_x := maxf(a_m.x, b_m.x) + sub_r
	var seg_min_z := minf(a_m.z, b_m.z) - sub_r
	var seg_max_z := maxf(a_m.z, b_m.z) + sub_r
	for ob in car_boxes:
		var ob_y_min := float(ob["y_min"])
		var ob_y_max := float(ob["y_max"])
		if seg_max_y <= ob_y_min or seg_min_y >= ob_y_max:
			continue
		var op: Vector3 = ob["pos"]
		var ohx := float(ob["hx"])
		var ohz := float(ob["hz"])
		var ob_r := sqrt(ohx * ohx + ohz * ohz)
		if seg_max_x <= op.x - ob_r or seg_min_x >= op.x + ob_r:
			continue
		if seg_max_z <= op.z - ob_r or seg_min_z >= op.z + ob_r:
			continue
		var o_rx: Vector3 = ob["rx"]
		var o_rz: Vector3 = ob["rz"]
		var dax := a_m.x - op.x
		var daz := a_m.z - op.z
		var dbx := b_m.x - op.x
		var dbz := b_m.z - op.z
		var lax := dax * o_rx.x + daz * o_rx.z
		var laz := dax * o_rz.x + daz * o_rz.z
		var lbx := dbx * o_rx.x + dbz * o_rx.z
		var lbz := dbx * o_rz.x + dbz * o_rz.z
		var proj_x := absf(rx.x * o_rx.x + rx.z * o_rx.z) * hx + absf(rz.x * o_rx.x + rz.z * o_rx.z) * hz + margin_m
		var proj_z := absf(rx.x * o_rz.x + rx.z * o_rz.z) * hx + absf(rz.x * o_rz.x + rz.z * o_rz.z) * hz + margin_m
		var iv := _segment_aabb_interval_f(lax, a_m.y, laz, lbx, b_m.y, lbz,
				-ohx - proj_x, ob_y_min - CAR_PLAYER_HEADROOM_M, -ohz - proj_z,
				ohx + proj_x, ob_y_max + car_h, ohz + proj_z)
		if iv.x > iv.y:
			continue
		var t0 := iv.x
		var t1 := iv.y
		var tm := (t0 + t1) * 0.5
		for t_val: float in [tm, t0, t1]:
			var px := lerpf(a_m.x, b_m.x, t_val)
			var py := lerpf(a_m.y, b_m.y, t_val)
			var pz := lerpf(a_m.z, b_m.z, t_val)
			if py - car_h < ob_y_max and py + CAR_PLAYER_HEADROOM_M > ob_y_min:
				if _obb_overlaps_fast(px, pz, rx.x, rx.z, rz.x, rz.z, hx, hz,
						op.x, op.z, o_rx.x, o_rx.z, o_rz.x, o_rz.z, ohx, ohz, margin_m):
					return false
	return true


static func is_point_clear_3d(pos_m: Vector3, rx: Vector3, rz: Vector3, car_half_m: Vector2,
		car_h: float, static_boxes: Array, car_boxes: Array, car_margin_m := CAR_SEP_MARGIN_M) -> bool:
	var sr := static_radius_for_car(car_half_m)
	if not is_point_clear_static(pos_m, sr, car_h, static_boxes):
		return false
	return is_point_clear_cars(pos_m, rx, rz, car_half_m.x, car_half_m.y, car_h, car_boxes, car_margin_m)


static func is_segment_clear_3d(a_m: Vector3, b_m: Vector3, rx: Vector3, rz: Vector3, car_half_m: Vector2,
		car_h: float, static_boxes: Array, car_boxes: Array, car_margin_m := CAR_SEP_MARGIN_M) -> bool:
	var sr := static_radius_for_car(car_half_m)
	if not is_segment_clear_static(a_m, b_m, sr, car_h, static_boxes):
		return false
	return is_segment_clear_cars(a_m, b_m, rx, rz, car_half_m.x, car_half_m.y, car_h, car_boxes, car_margin_m)


# ================================================================== flat obstacle packing for A* hot loop
func _pack_obstacles(static_boxes: Array, car_boxes: Array, sr: float, car_h: float,
		rx: Vector3, rz: Vector3, hx: float, hz: float,
		wmin_x: float, wmax_x: float, wmin_y: float, wmax_y: float, wmin_z: float, wmax_z: float) -> void:
	_sb_n = 0
	var s_cap := static_boxes.size()
	if _sb_min_x.size() < s_cap:
		_sb_min_x.resize(s_cap)
		_sb_max_x.resize(s_cap)
		_sb_min_y.resize(s_cap)
		_sb_max_y.resize(s_cap)
		_sb_min_z.resize(s_cap)
		_sb_max_z.resize(s_cap)
	for b in static_boxes:
		if not (b is Dictionary):
			continue
		var cx := float(b["cx"])
		var cz := float(b["cz"])
		var bhx := float(b["hx"]) + sr
		var bhz := float(b["hz"]) + sr
		var y0 := float(b["y0"]) - STATIC_TOP_MARGIN_M
		var y1 := float(b["y1"]) + car_h + STATIC_BOTTOM_MARGIN_M
		if cx + bhx < wmin_x or cx - bhx > wmax_x:
			continue
		if cz + bhz < wmin_z or cz - bhz > wmax_z:
			continue
		if y1 < wmin_y or y0 > wmax_y:
			continue
		var i := _sb_n
		_sb_min_x[i] = cx - bhx
		_sb_max_x[i] = cx + bhx
		_sb_min_y[i] = y0
		_sb_max_y[i] = y1
		_sb_min_z[i] = cz - bhz
		_sb_max_z[i] = cz + bhz
		_sb_n += 1

	_cb_n = 0
	var c_cap := car_boxes.size()
	if _cb_px.size() < c_cap:
		_cb_px.resize(c_cap)
		_cb_pz.resize(c_cap)
		_cb_rxx.resize(c_cap)
		_cb_rxz.resize(c_cap)
		_cb_rzx.resize(c_cap)
		_cb_rzz.resize(c_cap)
		_cb_hx.resize(c_cap)
		_cb_hz.resize(c_cap)
		_cb_ymin.resize(c_cap)
		_cb_ymax.resize(c_cap)
		_cb_bb_minx.resize(c_cap)
		_cb_bb_maxx.resize(c_cap)
		_cb_bb_minz.resize(c_cap)
		_cb_bb_maxz.resize(c_cap)
		_cb_slab_hx.resize(c_cap)
		_cb_slab_hz.resize(c_cap)
		_cb_slab_ymin.resize(c_cap)
		_cb_slab_ymax.resize(c_cap)
	var sub_r := sqrt(hx * hx + hz * hz) + CAR_SEP_MARGIN_M
	for ob in car_boxes:
		var op: Vector3 = ob["pos"]
		var ohx := float(ob["hx"])
		var ohz := float(ob["hz"])
		var ob_r := sqrt(ohx * ohx + ohz * ohz) + sub_r
		var ymin := float(ob["y_min"])
		var ymax := float(ob["y_max"])
		var symin := ymin - CAR_PLAYER_HEADROOM_M
		var symax := ymax + car_h
		if op.x + ob_r < wmin_x or op.x - ob_r > wmax_x:
			continue
		if op.z + ob_r < wmin_z or op.z - ob_r > wmax_z:
			continue
		if symax < wmin_y or symin > wmax_y:
			continue
		var o_rx: Vector3 = ob["rx"]
		var o_rz: Vector3 = ob["rz"]
		var i := _cb_n
		_cb_px[i] = op.x
		_cb_pz[i] = op.z
		_cb_rxx[i] = o_rx.x
		_cb_rxz[i] = o_rx.z
		_cb_rzx[i] = o_rz.x
		_cb_rzz[i] = o_rz.z
		_cb_hx[i] = ohx
		_cb_hz[i] = ohz
		_cb_ymin[i] = ymin
		_cb_ymax[i] = ymax
		_cb_bb_minx[i] = op.x - ob_r
		_cb_bb_maxx[i] = op.x + ob_r
		_cb_bb_minz[i] = op.z - ob_r
		_cb_bb_maxz[i] = op.z + ob_r
		_cb_slab_hx[i] = ohx + absf(rx.x * o_rx.x + rx.z * o_rx.z) * hx + absf(rz.x * o_rx.x + rz.z * o_rx.z) * hz + CAR_SEP_MARGIN_M
		_cb_slab_hz[i] = ohz + absf(rx.x * o_rz.x + rx.z * o_rz.z) * hx + absf(rz.x * o_rz.x + rz.z * o_rz.z) * hz + CAR_SEP_MARGIN_M
		_cb_slab_ymin[i] = symin
		_cb_slab_ymax[i] = symax
		_cb_n += 1


func _packed_point_clear(px: float, py: float, pz: float,
		rxx: float, rxz: float, rzx: float, rzz: float, hx: float, hz: float) -> bool:
	for i in _sb_n:
		if py > _sb_min_y[i] and py < _sb_max_y[i] \
				and px > _sb_min_x[i] and px < _sb_max_x[i] \
				and pz > _sb_min_z[i] and pz < _sb_max_z[i]:
			return false
	for i in _cb_n:
		if py <= _cb_slab_ymin[i] or py >= _cb_slab_ymax[i]:
			continue
		if px <= _cb_bb_minx[i] or px >= _cb_bb_maxx[i] or pz <= _cb_bb_minz[i] or pz >= _cb_bb_maxz[i]:
			continue
		if _obb_overlaps_fast(px, pz, rxx, rxz, rzx, rzz, hx, hz,
				_cb_px[i], _cb_pz[i], _cb_rxx[i], _cb_rxz[i], _cb_rzx[i], _cb_rzz[i],
				_cb_hx[i], _cb_hz[i], CAR_SEP_MARGIN_M):
			return false
	return true


func _packed_segment_clear_static(ax: float, ay: float, az: float, bx: float, by: float, bz: float) -> bool:
	var s_min_x := minf(ax, bx)
	var s_max_x := maxf(ax, bx)
	var s_min_y := minf(ay, by)
	var s_max_y := maxf(ay, by)
	var s_min_z := minf(az, bz)
	var s_max_z := maxf(az, bz)
	for i in _sb_n:
		if s_max_y <= _sb_min_y[i] or s_min_y >= _sb_max_y[i]:
			continue
		if s_max_x <= _sb_min_x[i] or s_min_x >= _sb_max_x[i]:
			continue
		if s_max_z <= _sb_min_z[i] or s_min_z >= _sb_max_z[i]:
			continue
		if segment_hits_aabb_f(ax, ay, az, bx, by, bz,
				_sb_min_x[i], _sb_min_y[i], _sb_min_z[i],
				_sb_max_x[i], _sb_max_y[i], _sb_max_z[i]):
			return false
	return true


func _packed_segment_clear(ax: float, ay: float, az: float, bx: float, by: float, bz: float,
		rxx: float, rxz: float, rzx: float, rzz: float, hx: float, hz: float) -> bool:
	if not _packed_segment_clear_static(ax, ay, az, bx, by, bz):
		return false
	var s_min_x := minf(ax, bx)
	var s_max_x := maxf(ax, bx)
	var s_min_y := minf(ay, by)
	var s_max_y := maxf(ay, by)
	var s_min_z := minf(az, bz)
	var s_max_z := maxf(az, bz)
	for i in _cb_n:
		if s_max_y <= _cb_slab_ymin[i] or s_min_y >= _cb_slab_ymax[i]:
			continue
		if s_max_x <= _cb_bb_minx[i] or s_min_x >= _cb_bb_maxx[i]:
			continue
		if s_max_z <= _cb_bb_minz[i] or s_min_z >= _cb_bb_maxz[i]:
			continue
		var cpx := _cb_px[i]
		var cpz := _cb_pz[i]
		var orxx := _cb_rxx[i]
		var orxz := _cb_rxz[i]
		var orzx := _cb_rzx[i]
		var orzz := _cb_rzz[i]
		var dax := ax - cpx
		var daz := az - cpz
		var dbx := bx - cpx
		var dbz := bz - cpz
		var lax := dax * orxx + daz * orxz
		var laz := dax * orzx + daz * orzz
		var lbx := dbx * orxx + dbz * orxz
		var lbz := dbx * orzx + dbz * orzz
		var shx := _cb_slab_hx[i]
		var shz := _cb_slab_hz[i]
		var iv := _segment_aabb_interval_f(lax, ay, laz, lbx, by, lbz,
				-shx, _cb_slab_ymin[i], -shz, shx, _cb_slab_ymax[i], shz)
		if iv.x > iv.y:
			continue
		var t0 := iv.x
		var t1 := iv.y
		var tm := (t0 + t1) * 0.5
		var ohx := _cb_hx[i]
		var ohz := _cb_hz[i]
		var symin := _cb_slab_ymin[i]
		var symax := _cb_slab_ymax[i]
		var py := lerpf(ay, by, tm)
		if py > symin and py < symax:
			if _obb_overlaps_fast(lerpf(ax, bx, tm), lerpf(az, bz, tm), rxx, rxz, rzx, rzz, hx, hz,
					cpx, cpz, orxx, orxz, orzx, orzz, ohx, ohz, CAR_SEP_MARGIN_M):
				return false
		py = lerpf(ay, by, t0)
		if py > symin and py < symax:
			if _obb_overlaps_fast(lerpf(ax, bx, t0), lerpf(az, bz, t0), rxx, rxz, rzx, rzz, hx, hz,
					cpx, cpz, orxx, orxz, orzx, orzz, ohx, ohz, CAR_SEP_MARGIN_M):
				return false
		py = lerpf(ay, by, t1)
		if py > symin and py < symax:
			if _obb_overlaps_fast(lerpf(ax, bx, t1), lerpf(az, bz, t1), rxx, rxz, rzx, rzz, hx, hz,
					cpx, cpz, orxx, orxz, orzx, orzz, ohx, ohz, CAR_SEP_MARGIN_M):
				return false
	return true


# ================================================================== binary min-heap
func _heap_clear() -> void:
	_heap_size = 0


func _heap_push(idx: int, f_val: float) -> void:
	if _heap_size >= MAX_CELLS:
		return
	var i := _heap_size
	_heap_size += 1
	_heap_idx[i] = idx
	_heap_f[i] = f_val
	while i > 0:
		var p := (i - 1) >> 1
		if _heap_f[p] <= _heap_f[i]:
			break
		var ti := _heap_idx[p]
		var tf := _heap_f[p]
		_heap_idx[p] = _heap_idx[i]
		_heap_f[p] = _heap_f[i]
		_heap_idx[i] = ti
		_heap_f[i] = tf
		i = p


func _heap_pop() -> int:
	var top := _heap_idx[0]
	_heap_size -= 1
	if _heap_size > 0:
		_heap_idx[0] = _heap_idx[_heap_size]
		_heap_f[0] = _heap_f[_heap_size]
		var i := 0
		while true:
			var l := (i << 1) + 1
			if l >= _heap_size:
				break
			var r := l + 1
			var s := l
			if r < _heap_size and _heap_f[r] < _heap_f[l]:
				s = r
			if _heap_f[i] <= _heap_f[s]:
				break
			var ti := _heap_idx[i]
			var tf := _heap_f[i]
			_heap_idx[i] = _heap_idx[s]
			_heap_f[i] = _heap_f[s]
			_heap_idx[s] = ti
			_heap_f[s] = tf
			i = s
	return top


# ================================================================== 3D A* + string-pulling
static func local_to_world(local_p: Vector3, anchor_pos_m: Vector3, anchor_right: Vector3, anchor_fwd: Vector3) -> Vector3:
	return anchor_pos_m + anchor_right * local_p.x + Vector3(0.0, local_p.y, 0.0) + anchor_fwd * local_p.z


static func world_to_local(world_p: Vector3, anchor_pos_m: Vector3, anchor_right: Vector3, anchor_fwd: Vector3) -> Vector3:
	var d := world_p - anchor_pos_m
	return Vector3(d.dot(anchor_right), d.y, d.dot(anchor_fwd))


## Plans a collision-free 3D polyline in anchor-relative coordinates using backward 3D A*
## (goal -> start) for instant boxed-in dock detection, plus 3D swept string-pulling.
func plan_path_local(start_local: Vector3, goal_local: Vector3,
		anchor_pos_m: Vector3, anchor_right: Vector3, anchor_fwd: Vector3,
		car_half_m: Vector2, car_height_m: float,
		static_boxes: Array, car_boxes: Array,
		max_expansions := MAX_EXPANSIONS,
		max_climb_above_m := MAX_CLIMB_ABOVE_GOAL_M,
		max_dip_below_m := MAX_DIP_BELOW_GOAL_M,
		max_step_xz_m := 16.0,
		step_y_m := GRID_STEP_Y_M,
		horizontal_first := false,
		max_usec: int = 0) -> Dictionary:
	var t_start_usec := Time.get_ticks_usec()
	_ensure_buffers()
	var sr := static_radius_for_car(car_half_m)
	var start_w := local_to_world(start_local, anchor_pos_m, anchor_right, anchor_fwd)
	var goal_w := local_to_world(goal_local, anchor_pos_m, anchor_right, anchor_fwd)

	# 1. Verify goal itself is 3D-clear.
	if not is_point_clear_3d(goal_w, anchor_right, anchor_fwd, car_half_m, car_height_m, static_boxes, car_boxes):
		return {"reachable": false, "waypoints_local": [], "expansions": 0, "escaped_start": false}

	# 2. Fast path: direct 3D swept line-of-sight is already clear.
	var start_clear := is_point_clear_3d(start_w, anchor_right, anchor_fwd, car_half_m, car_height_m, static_boxes, car_boxes)
	if start_clear and is_segment_clear_3d(start_w, goal_w, anchor_right, anchor_fwd, car_half_m, car_height_m, static_boxes, car_boxes):
		var direct: Array[Vector3] = [start_local, goal_local]
		return {"reachable": true, "waypoints_local": direct, "expansions": 0, "escaped_start": false}

	# 3. Goal-anchored 3D grid so goal is ALWAYS exact cell (0, 0, 0) on the horizontal plane.
	var hdist := Vector2(start_local.x - goal_local.x, start_local.z - goal_local.z).length()
	var step_xz := (7.0 if hdist < 60.0 else (9.0 if hdist < 130.0 else (12.0 if hdist < 220.0 else 15.0))) if horizontal_first \
			else (5.5 if hdist < 45.0 else (6.5 if hdist < 105.0 else (8.0 if hdist < 200.0 else 11.0)))
	var step_y := maxf(step_y_m, 2.0)
	var pad_xz_m := (maxf(96.0, minf(180.0, hdist * 0.45)) if horizontal_first else maxf(56.0, minf(120.0, hdist * 0.25))) if max_step_xz_m > 16.0 else (84.0 if horizontal_first else 56.0)
	var goal_world_y := goal_w.y

	var sx := roundi((start_local.x - goal_local.x) / step_xz)
	var sy := roundi((start_local.y - goal_local.y) / step_y)
	var sz := roundi((start_local.z - goal_local.z) / step_xz)

	var pad_xz := maxi(7, int(ceil(pad_xz_m / step_xz)))
	var min_ix := mini(0, sx) - pad_xz
	var max_ix := maxi(0, sx) + pad_xz
	var min_iz := mini(0, sz) - pad_xz
	var max_iz := maxi(0, sz) + pad_xz
	var min_iy_dip := int(ceil(max_dip_below_m / step_y))
	var max_iy_climb := int(ceil(max_climb_above_m / step_y))
	var min_iy := mini(0, sy) - min_iy_dip
	var max_iy := maxi(0, sy) + max_iy_climb
	var min_allowed_iy := int(ceil((MIN_SAFE_WORLD_Y_M - goal_world_y) / step_y))
	min_iy = maxi(min_iy, mini(0, min_allowed_iy))

	var nx := max_ix - min_ix + 1
	var ny := max_iy - min_iy + 1
	var nz := max_iz - min_iz + 1
	while nx * ny * nz > MAX_CELLS and (step_xz < max_step_xz_m or step_y < 20.0):
		if step_xz < max_step_xz_m:
			step_xz = minf(step_xz + 2.0, max_step_xz_m)
			sx = roundi((start_local.x - goal_local.x) / step_xz)
			sz = roundi((start_local.z - goal_local.z) / step_xz)
			pad_xz = maxi(5, int(ceil(pad_xz_m / step_xz)))
			min_ix = mini(0, sx) - pad_xz
			max_ix = maxi(0, sx) + pad_xz
			min_iz = mini(0, sz) - pad_xz
			max_iz = maxi(0, sz) + pad_xz
			nx = max_ix - min_ix + 1
			nz = max_iz - min_iz + 1
		else:
			step_y = minf(step_y + 2.0, 20.0)
			sy = roundi((start_local.y - goal_local.y) / step_y)
			min_iy_dip = int(ceil(max_dip_below_m / step_y))
			max_iy_climb = int(ceil(max_climb_above_m / step_y))
			min_iy = mini(0, sy) - min_iy_dip
			max_iy = maxi(0, sy) + max_iy_climb
			min_allowed_iy = int(ceil((MIN_SAFE_WORLD_Y_M - goal_world_y) / step_y))
			min_iy = maxi(min_iy, mini(0, min_allowed_iy))
			ny = max_iy - min_iy + 1
	if nx * ny * nz > MAX_CELLS:
		return {"reachable": false, "waypoints_local": [], "expansions": 0, "escaped_start": false}

	# Pack obstacles within world bounding box of the 3D grid once for zero-dict hot loop.
	var grid_span_x := float(maxi(absi(min_ix), absi(max_ix))) * step_xz
	var grid_span_z := float(maxi(absi(min_iz), absi(max_iz))) * step_xz
	var grid_rad_xz := sqrt(grid_span_x * grid_span_x + grid_span_z * grid_span_z) + 12.0
	var wmin_x := goal_w.x - grid_rad_xz
	var wmax_x := goal_w.x + grid_rad_xz
	var wmin_z := goal_w.z - grid_rad_xz
	var wmax_z := goal_w.z + grid_rad_xz
	var wmin_y := goal_world_y + float(min_iy) * step_y - 10.0
	var wmax_y := goal_world_y + float(max_iy) * step_y + 10.0
	_pack_obstacles(static_boxes, car_boxes, sr, car_height_m, anchor_right, anchor_fwd,
			car_half_m.x, car_half_m.y, wmin_x, wmax_x, wmin_y, wmax_y, wmin_z, wmax_z)

	var rxx := anchor_right.x
	var rxz := anchor_right.z
	var rzx := anchor_fwd.x
	var rzz := anchor_fwd.z
	var hx := car_half_m.x
	var hz := car_half_m.y
	var gwx := goal_w.x
	var gwy := goal_w.y
	var gwz := goal_w.z
	var step_rx_x := rxx * step_xz
	var step_rx_z := rxz * step_xz
	var step_rz_x := rzx * step_xz
	var step_rz_z := rzz * step_xz

	_gen += 1
	if _gen >= 2000000000:
		_g_gen.fill(0)
		_closed_gen.fill(0)
		_clear_gen.fill(0)
		_gen = 1
	var gen := _gen
	var stride_z := nx
	var stride_y := nx * nz

	# 4. Determine target start cell (with start-escape if car started inside inflated safety margin).
	var esc_ix := sx
	var esc_iy := sy
	var esc_iz := sz
	var escaped_start := false
	var sc_wx := gwx + float(sx) * step_rx_x + float(sz) * step_rz_x
	var sc_wy := gwy + float(sy) * step_y
	var sc_wz := gwz + float(sx) * step_rx_z + float(sz) * step_rz_z
	var start_cell_ok := _packed_point_clear(sc_wx, sc_wy, sc_wz, rxx, rxz, rzx, rzz, hx, hz)
	if start_cell_ok and start_clear:
		if not _packed_segment_clear(start_w.x, start_w.y, start_w.z, sc_wx, sc_wy, sc_wz,
				rxx, rxz, rzx, rzz, hx, hz):
			start_cell_ok = false
	if not start_cell_ok:
		var found_escape := false
		var best_esc_score := INF
		for rad in range(1, 5):
			for dy in range(-rad, rad + 1):
				var ciy := sy + dy
				if ciy < min_iy or ciy > max_iy:
					continue
				for dz in range(-rad, rad + 1):
					var ciz := sz + dz
					if ciz < min_iz or ciz > max_iz:
						continue
					for dx in range(-rad, rad + 1):
						if maxi(absi(dx), maxi(absi(dy), absi(dz))) != rad:
							continue
						var cix := sx + dx
						if cix < min_ix or cix > max_ix:
							continue
						var cwx := gwx + float(cix) * step_rx_x + float(ciz) * step_rz_x
						var cwy := gwy + float(ciy) * step_y
						var cwz := gwz + float(cix) * step_rx_z + float(ciz) * step_rz_z
						if not _packed_point_clear(cwx, cwy, cwz, rxx, rxz, rzx, rzz, hx, hz):
							continue
						var c_loc := goal_local + Vector3(float(cix) * step_xz, float(ciy) * step_y, float(ciz) * step_xz)
						var score := c_loc.distance_to(start_local) + c_loc.distance_to(goal_local) * 0.15 - float(dy) * 1.2
						if score < best_esc_score:
							best_esc_score = score
							esc_ix = cix
							esc_iy = ciy
							esc_iz = ciz
							found_escape = true
			if found_escape:
				break
		if not found_escape:
			return {"reachable": false, "waypoints_local": [], "expansions": 0, "escaped_start": false}
		escaped_start = true

	var esc_local := goal_local + Vector3(float(esc_ix) * step_xz, float(esc_iy) * step_y, float(esc_iz) * step_xz)
	if escaped_start:
		var ewx := gwx + float(esc_ix) * step_rx_x + float(esc_iz) * step_rz_x
		var ewy := gwy + float(esc_iy) * step_y
		var ewz := gwz + float(esc_ix) * step_rx_z + float(esc_iz) * step_rz_z
		if _packed_segment_clear(ewx, ewy, ewz, gwx, gwy, gwz, rxx, rxz, rzx, rzz, hx, hz):
			var quick_esc: Array[Vector3] = [start_local, esc_local, goal_local]
			return {"reachable": true, "waypoints_local": quick_esc, "expansions": 0, "escaped_start": true}

	# 5. Backward 3D A* (from goal cell -> escape/start cell).
	var goal_idx := (0 - min_ix) + (0 - min_iz) * stride_z + (0 - min_iy) * stride_y
	var target_idx := (esc_ix - min_ix) + (esc_iz - min_iz) * stride_z + (esc_iy - min_iy) * stride_y

	_clear_gen[goal_idx] = gen
	_clear_val[goal_idx] = 1
	_clear_gen[target_idx] = gen
	_clear_val[target_idx] = 1

	_heap_clear()
	_g_gen[goal_idx] = gen
	_g_score[goal_idx] = 0.0
	_parent[goal_idx] = -1
	var v_move_pen := VERTICAL_MOVE_PENALTY_HF if horizontal_first else VERTICAL_MOVE_PENALTY
	var h0 := sqrt(float(esc_ix * esc_ix + esc_iz * esc_iz) * step_xz * step_xz + float(esc_iy * esc_iy) * step_y * step_y)
	if horizontal_first:
		h0 += absf(float(esc_iy) * step_y) * v_move_pen
	_heap_push(goal_idx, HEURISTIC_WEIGHT * h0)

	var y_band_lo := minf(start_w.y, goal_world_y)
	var y_band_hi := maxf(start_w.y, goal_world_y)
	var sg_dx := start_w.x - goal_w.x
	var sg_dz := start_w.z - goal_w.z
	var sg_h2 := sg_dx * sg_dx + sg_dz * sg_dz

	var n_count := _NEIGHBORS_26.size()
	var n_dx := PackedInt32Array()
	var n_dy := PackedInt32Array()
	var n_dz := PackedInt32Array()
	var n_diag := PackedByteArray()
	var n_costs := PackedFloat32Array()
	n_dx.resize(n_count)
	n_dy.resize(n_count)
	n_dz.resize(n_count)
	n_diag.resize(n_count)
	n_costs.resize(n_count)
	for ni in n_count:
		var off: Vector3i = _NEIGHBORS_26[ni]
		n_dx[ni] = off.x
		n_dy[ni] = off.y
		n_dz[ni] = off.z
		n_diag[ni] = 1 if (absi(off.x) + absi(off.y) + absi(off.z) >= 2) else 0
		var wx := float(off.x) * step_xz
		var wy := float(off.y) * step_y
		var wz := float(off.z) * step_xz
		var base_d := sqrt(wx * wx + wy * wy + wz * wz)
		if off.y != 0:
			base_d += absf(wy) * v_move_pen
		n_costs[ni] = base_d

	var expansions := 0
	var found := false
	while _heap_size > 0 and expansions < max_expansions:
		if max_usec > 0 and (expansions & 15) == 0 and (Time.get_ticks_usec() - t_start_usec) >= max_usec:
			break
		var u := _heap_pop()
		if _closed_gen[u] == gen:
			continue
		_closed_gen[u] = gen
		expansions += 1
		if u == target_idx:
			found = true
			break

		var rem := u
		var uy_off := rem / stride_y
		rem -= uy_off * stride_y
		var uz_off := rem / stride_z
		var ux_off := rem - uz_off * stride_z
		var uix := ux_off + min_ix
		var uiy := uy_off + min_iy
		var uiz := uz_off + min_iz
		var uwx := gwx + float(uix) * step_rx_x + float(uiz) * step_rz_x
		var uwy := gwy + float(uiy) * step_y
		var uwz := gwz + float(uix) * step_rx_z + float(uiz) * step_rz_z
		var u_g := _g_score[u]

		for ni in n_count:
			var vix := uix + n_dx[ni]
			var viy := uiy + n_dy[ni]
			var viz := uiz + n_dz[ni]
			if vix < min_ix or vix > max_ix or viy < min_iy or viy > max_iy or viz < min_iz or viz > max_iz:
				continue
			var v := (vix - min_ix) + (viz - min_iz) * stride_z + (viy - min_iy) * stride_y
			if _closed_gen[v] == gen:
				continue

			var vwx := gwx + float(vix) * step_rx_x + float(viz) * step_rz_x
			var vwy := gwy + float(viy) * step_y
			var vwz := gwz + float(vix) * step_rx_z + float(viz) * step_rz_z

			var alt_pen := 0.0
			if horizontal_first:
				if vwy > y_band_hi:
					alt_pen += (vwy - y_band_hi) * ALTITUDE_OVERSHOOT_PENALTY_HF
				elif vwy < y_band_lo:
					alt_pen += (y_band_lo - vwy) * ALTITUDE_OVERSHOOT_PENALTY_HF
				var frac := clampf(((vwx - gwx) * sg_dx + (vwz - gwz) * sg_dz) / sg_h2, 0.0, 1.0) if sg_h2 > 1.0 else 0.0
				var ideal_y := lerpf(goal_world_y, start_w.y, frac)
				alt_pen += absf(vwy - ideal_y) * RAMP_DEV_PENALTY_HF
			else:
				if viy > 0:
					alt_pen = float(viy) * step_y * ALTITUDE_DEV_PENALTY
				elif viy < 0:
					alt_pen = float(-viy) * step_y * BELOW_PLANE_DEV_PENALTY
					if n_dy[ni] != 0:
						alt_pen += step_y * DOWN_BELOW_PLANE_PENALTY
			var tent_g := u_g + n_costs[ni] + alt_pen
			if _g_gen[v] == gen and tent_g >= _g_score[v]:
				continue

			if _clear_gen[v] != gen:
				_clear_gen[v] = gen
				_clear_val[v] = 1 if _packed_point_clear(vwx, vwy, vwz, rxx, rxz, rzx, rzz, hx, hz) else 0
			if _clear_val[v] == 0:
				continue

			if n_diag[ni] == 1:
				if not _packed_segment_clear(uwx, uwy, uwz, vwx, vwy, vwz, rxx, rxz, rzx, rzz, hx, hz):
					continue
			else:
				if not _packed_segment_clear_static(uwx, uwy, uwz, vwx, vwy, vwz):
					continue

			_g_gen[v] = gen
			_g_score[v] = tent_g
			_parent[v] = u
			var dx_t := float(esc_ix - vix) * step_xz
			var dy_t := float(esc_iy - viy) * step_y
			var dz_t := float(esc_iz - viz) * step_xz
			var h_v := sqrt(dx_t * dx_t + dy_t * dy_t + dz_t * dz_t)
			if horizontal_first:
				h_v += absf(dy_t) * v_move_pen
			_heap_push(v, tent_g + HEURISTIC_WEIGHT * h_v)

	if not found:
		return {"reachable": false, "waypoints_local": [], "expansions": expansions, "escaped_start": escaped_start}

	# 6. Reconstruct path: walking parent pointers from target_idx -> goal_idx yields start -> goal!
	var raw_pts: Array[Vector3] = []
	raw_pts.append(start_local)
	var cur := target_idx
	while cur != -1:
		var r2 := cur
		var cy_off := r2 / stride_y
		r2 -= cy_off * stride_y
		var cz_off := r2 / stride_z
		var cx_off := r2 - cz_off * stride_z
		var cix := cx_off + min_ix
		var ciy := cy_off + min_iy
		var ciz := cz_off + min_iz
		var pt_loc := goal_local + Vector3(float(cix) * step_xz, float(ciy) * step_y, float(ciz) * step_xz)
		if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_squared_to(pt_loc) > 0.25:
			raw_pts.append(pt_loc)
		cur = _parent[cur]
	if raw_pts[raw_pts.size() - 1].distance_squared_to(goal_local) > 0.01:
		raw_pts.append(goal_local)

	# 7. 3D String-Pulling (greedy farthest-visible swept line-of-sight smoothing).
	var smoothed: Array[Vector3] = [raw_pts[0]]
	var idx := 0
	if escaped_start and raw_pts.size() > 1:
		smoothed.append(raw_pts[1])
		idx = 1
	while idx < raw_pts.size() - 1:
		var a_w := local_to_world(raw_pts[idx], anchor_pos_m, anchor_right, anchor_fwd)
		var best_j := idx + 1
		for j in range(raw_pts.size() - 1, idx + 1, -1):
			var b_w := local_to_world(raw_pts[j], anchor_pos_m, anchor_right, anchor_fwd)
			if _packed_segment_clear(a_w.x, a_w.y, a_w.z, b_w.x, b_w.y, b_w.z,
					rxx, rxz, rzx, rzz, hx, hz):
				best_j = j
				break
		smoothed.append(raw_pts[best_j])
		idx = best_j

	return {
		"reachable": true,
		"waypoints_local": smoothed,
		"expansions": expansions,
		"escaped_start": escaped_start,
	}


# ================================================================== whole connected-component 3D A*
## Whole-connected-component multi-goal 3D A*: the goal is NOT one pre-picked dock slot but
## ANY collision-free continuous pose that satisfies the strict horizontal-plane 3m OBB
## connected-component criterion against ANY car of `comp_boxes`:
##   1. |dy| <= PLANE_DY_M (2.8m) to that car's deck plane
##   2. exact 2D OBB deck edge gap <= BRIDGE_EDGE_GAP_M (3.0m)
##   3. unobstructed 3D deck bridge (city buildings + route solids)
##   4. the pose itself is 3D-clear of all static solids AND all car hulls
## Continuous boundary snapping removes grid-quantization holes (step_xz can be > 3m).
##
## comp_boxes: Array of car-box Dictionaries (pos/rx/rz/hx/hz/deck_hx/deck_hz/car) —
##             exactly traffic.gd::_car_box_m() rows for the component's cars.
## Returns {reachable, already_connected, waypoints_local, goal_local, host_id,
##          host_index, expansions, escaped_start}.
func plan_path_to_component_local(start_local: Vector3,
		anchor_pos_m: Vector3, anchor_right: Vector3, anchor_fwd: Vector3,
		car_half_m: Vector2, car_deck_half_m: Vector2, car_height_m: float,
		comp_boxes: Array, static_boxes: Array, car_boxes: Array,
		reserved_goals: Array = [], max_expansions := MAX_EXPANSIONS,
		max_usec: int = 0) -> Dictionary:
	var t_start_usec := Time.get_ticks_usec()
	_ensure_buffers()
	var fail := {
		"reachable": false,
		"already_connected": false,
		"waypoints_local": [],
		"goal_local": Vector3.ZERO,
		"host_id": -1,
		"host_index": -1,
		"expansions": 0,
		"escaped_start": false,
	}
	var c_pos: Array = []
	var c_rx: Array = []
	var c_rz: Array = []
	var c_hx: Array = []
	var c_hz: Array = []
	var c_dhx: Array = []
	var c_dhz: Array = []
	var c_ids: Array = []
	for cb_v in comp_boxes:
		if not (cb_v is Dictionary):
			continue
		var cb: Dictionary = cb_v
		if not cb.has("pos"):
			continue
		c_pos.append(cb["pos"])
		c_rx.append(cb.get("rx", anchor_right))
		c_rz.append(cb.get("rz", anchor_fwd))
		c_hx.append(float(cb.get("hx", car_half_m.x)))
		c_hz.append(float(cb.get("hz", car_half_m.y)))
		c_dhx.append(float(cb.get("deck_hx", cb.get("hx", car_deck_half_m.x))))
		c_dhz.append(float(cb.get("deck_hz", cb.get("hz", car_deck_half_m.y))))
		var cnode = cb.get("car", null)
		c_ids.append(cnode.get_instance_id() if (cnode != null and is_instance_valid(cnode)) else -1)
	var n_c := c_pos.size()
	if n_c == 0:
		return fail
	var start_w := local_to_world(start_local, anchor_pos_m, anchor_right, anchor_fwd)

	# 1. Fast path A: the car already satisfies the connected-component criterion right now.
	var start_host := _component_goal_host_at(start_w, anchor_right, anchor_fwd,
			car_half_m, car_deck_half_m, car_height_m,
			c_pos, c_rx, c_rz, c_dhx, c_dhz, static_boxes, car_boxes, false)
	if start_host >= 0:
		var wp_only: Array[Vector3] = [start_local]
		return {
			"reachable": true,
			"already_connected": true,
			"waypoints_local": wp_only,
			"goal_local": start_local,
			"host_id": c_ids[start_host],
			"host_index": start_host,
			"expansions": 0,
			"escaped_start": false,
		}

	# 2. Precompute every continuous boundary pose on the whole component (verified once).
	var snap_specs: Array = []
	var valid_poses: Array = []
	for i in n_c:
		var specs := _component_snap_specs(float(c_hx[i]), float(c_hz[i]), float(c_dhx[i]), float(c_dhz[i]),
				car_half_m, car_deck_half_m)
		var keep: Array = []
		var cpi: Vector3 = c_pos[i]
		var crix: Vector3 = c_rx[i]
		var criz: Vector3 = c_rz[i]
		for off_v in specs:
			var off: Vector2 = off_v
			var p := Vector3(
				cpi.x + crix.x * off.x + criz.x * off.y,
				cpi.y,
				cpi.z + crix.z * off.x + criz.z * off.y)
			var dup := false
			for vp in valid_poses:
				if (vp["p"] as Vector3).distance_squared_to(p) < 0.16:
					dup = true
					break
			if dup:
				continue
			if _component_goal_host_at(p, crix, criz, car_half_m, car_deck_half_m, car_height_m,
					c_pos, c_rx, c_rz, c_dhx, c_dhz, static_boxes, car_boxes, false) < 0:
				continue
			keep.append(off)
			valid_poses.append({"p": p, "host": i})
		snap_specs.append(keep)

	# 3. Fast path B: direct swept line-of-sight to the nearest clear boundary pose
	#    (near-identical reserved poses only get a soft distance penalty, never rejected).
	var start_clear := is_point_clear_3d(start_w, anchor_right, anchor_fwd, car_half_m, car_height_m, static_boxes, car_boxes)
	if start_clear and not valid_poses.is_empty():
		var res_pen2 := (car_deck_half_m.x * 2.0) * (car_deck_half_m.x * 2.0)
		var sorted_vp: Array = valid_poses.duplicate()
		sorted_vp.sort_custom(func(a, b) -> bool:
			return _component_pose_score(a["p"], start_w, reserved_goals, res_pen2) \
					< _component_pose_score(b["p"], start_w, reserved_goals, res_pen2))
		for vp in sorted_vp:
			var p: Vector3 = vp["p"]
			if not is_segment_clear_3d(start_w, p, anchor_right, anchor_fwd, car_half_m, car_height_m, static_boxes, car_boxes):
				continue
			var pl := world_to_local(p, anchor_pos_m, anchor_right, anchor_fwd)
			var wp_direct: Array[Vector3] = [start_local, pl]
			return {
				"reachable": true,
				"already_connected": false,
				"waypoints_local": wp_direct,
				"goal_local": pl,
				"host_id": c_ids[int(vp["host"])],
				"host_index": int(vp["host"]),
				"expansions": 0,
				"escaped_start": false,
			}

	# 4. Goal-region 3D grid anchored on the component centroid, covering start + every car.
	var cent := Vector3.ZERO
	for cp_v in c_pos:
		cent += cp_v
	cent /= float(n_c)
	var cent_local := world_to_local(cent, anchor_pos_m, anchor_right, anchor_fwd)
	var hdist := Vector2(start_w.x - cent.x, start_w.z - cent.z).length()
	var step_xz := 5.5 if hdist < 45.0 else (6.5 if hdist < 105.0 else 8.0)
	var step_y := GRID_STEP_Y_M
	var pad_xz_m := 56.0
	var dstart_w := start_w - cent
	var dstart_rx := dstart_w.dot(anchor_right)
	var dstart_rz := dstart_w.dot(anchor_fwd)
	var sx := roundi(dstart_rx / step_xz)
	var sy := roundi(dstart_w.y / step_y)
	var sz := roundi(dstart_rz / step_xz)
	var pad_xz := maxi(7, int(ceil(pad_xz_m / step_xz)))
	var min_ix := mini(0, sx) - pad_xz
	var max_ix := maxi(0, sx) + pad_xz
	var min_iz := mini(0, sz) - pad_xz
	var max_iz := maxi(0, sz) + pad_xz
	for i in n_c:
		var dc2: Vector3 = c_pos[i] - cent
		var crx := roundi(dc2.dot(anchor_right) / step_xz)
		var crz := roundi(dc2.dot(anchor_fwd) / step_xz)
		min_ix = mini(min_ix, crx - 2)
		max_ix = maxi(max_ix, crx + 2)
		min_iz = mini(min_iz, crz - 2)
		max_iz = maxi(max_iz, crz + 2)
	var min_iy_dip := int(ceil(MAX_DIP_BELOW_GOAL_M / step_y))
	var max_iy_climb := int(ceil(MAX_CLIMB_ABOVE_GOAL_M / step_y))
	var min_iy := mini(0, sy) - min_iy_dip
	var max_iy := maxi(0, sy) + max_iy_climb
	var min_allowed_iy := int(ceil((MIN_SAFE_WORLD_Y_M - cent.y) / step_y))
	min_iy = maxi(min_iy, mini(0, min_allowed_iy))
	var nx := max_ix - min_ix + 1
	var ny := max_iy - min_iy + 1
	var nz := max_iz - min_iz + 1
	while nx * ny * nz > MAX_CELLS and step_xz < 16.0:
		step_xz += 1.5
		sx = roundi(dstart_rx / step_xz)
		sz = roundi(dstart_rz / step_xz)
		pad_xz = maxi(5, int(ceil(pad_xz_m / step_xz)))
		min_ix = mini(0, sx) - pad_xz
		max_ix = maxi(0, sx) + pad_xz
		min_iz = mini(0, sz) - pad_xz
		max_iz = maxi(0, sz) + pad_xz
		for i in n_c:
			var dc3: Vector3 = c_pos[i] - cent
			var crx3 := roundi(dc3.dot(anchor_right) / step_xz)
			var crz3 := roundi(dc3.dot(anchor_fwd) / step_xz)
			min_ix = mini(min_ix, crx3 - 2)
			max_ix = maxi(max_ix, crx3 + 2)
			min_iz = mini(min_iz, crz3 - 2)
			max_iz = maxi(max_iz, crz3 + 2)
		nx = max_ix - min_ix + 1
		nz = max_iz - min_iz + 1
	if nx * ny * nz > MAX_CELLS:
		return fail

	var grid_span_x := float(maxi(absi(min_ix), absi(max_ix))) * step_xz
	var grid_span_z := float(maxi(absi(min_iz), absi(max_iz))) * step_xz
	var grid_rad_xz := sqrt(grid_span_x * grid_span_x + grid_span_z * grid_span_z) + 12.0
	var sr := static_radius_for_car(car_half_m)
	var wmin_x := cent.x - grid_rad_xz
	var wmax_x := cent.x + grid_rad_xz
	var wmin_z := cent.z - grid_rad_xz
	var wmax_z := cent.z + grid_rad_xz
	var wmin_y := cent.y + float(min_iy) * step_y - 10.0
	var wmax_y := cent.y + float(max_iy) * step_y + 10.0
	_pack_obstacles(static_boxes, car_boxes, sr, car_height_m, anchor_right, anchor_fwd,
			car_half_m.x, car_half_m.y, wmin_x, wmax_x, wmin_y, wmax_y, wmin_z, wmax_z)

	var rxx := anchor_right.x
	var rxz := anchor_right.z
	var rzx := anchor_fwd.x
	var rzz := anchor_fwd.z
	var hx := car_half_m.x
	var hz := car_half_m.y
	var step_rx_x := rxx * step_xz
	var step_rx_z := rxz * step_xz
	var step_rz_x := rzx * step_xz
	var step_rz_z := rzz * step_xz

	_gen += 1
	if _gen >= 2000000000:
		_g_gen.fill(0)
		_closed_gen.fill(0)
		_clear_gen.fill(0)
		_gen = 1
	var gen := _gen
	var stride_z := nx
	var stride_y := nx * nz

	# 5. Start cell (escape outward when the car sits inside inflated safety margins).
	var esc_ix := sx
	var esc_iy := sy
	var esc_iz := sz
	var escaped_start := false
	var sc_wx := cent.x + float(sx) * step_rx_x + float(sz) * step_rz_x
	var sc_wy := cent.y + float(sy) * step_y
	var sc_wz := cent.z + float(sx) * step_rx_z + float(sz) * step_rz_z
	var start_cell_ok := _packed_point_clear(sc_wx, sc_wy, sc_wz, rxx, rxz, rzx, rzz, hx, hz)
	if start_cell_ok and start_clear:
		if not _packed_segment_clear(start_w.x, start_w.y, start_w.z, sc_wx, sc_wy, sc_wz,
				rxx, rxz, rzx, rzz, hx, hz):
			start_cell_ok = false
	if not start_cell_ok:
		var found_escape := false
		var best_esc_score := INF
		for rad in range(1, 5):
			for dy in range(-rad, rad + 1):
				var ciy := sy + dy
				if ciy < min_iy or ciy > max_iy:
					continue
				for dz in range(-rad, rad + 1):
					var ciz := sz + dz
					if ciz < min_iz or ciz > max_iz:
						continue
					for dx in range(-rad, rad + 1):
						if maxi(absi(dx), maxi(absi(dy), absi(dz))) != rad:
							continue
						var cix := sx + dx
						if cix < min_ix or cix > max_ix:
							continue
						var cwx := cent.x + float(cix) * step_rx_x + float(ciz) * step_rz_x
						var cwy := cent.y + float(ciy) * step_y
						var cwz := cent.z + float(cix) * step_rx_z + float(ciz) * step_rz_z
						if not _packed_point_clear(cwx, cwy, cwz, rxx, rxz, rzx, rzz, hx, hz):
							continue
						var c_loc := cent_local + Vector3(float(cix) * step_xz, float(ciy) * step_y, float(ciz) * step_xz)
						var score := c_loc.distance_to(start_local) + c_loc.distance_to(cent_local) * 0.15 - float(dy) * 1.2
						if score < best_esc_score:
							best_esc_score = score
							esc_ix = cix
							esc_iy = ciy
							esc_iz = ciz
							found_escape = true
			if found_escape:
				break
		if not found_escape:
			return fail
		escaped_start = true

	var target_idx := (esc_ix - min_ix) + (esc_iz - min_iz) * stride_z + (esc_iy - min_iy) * stride_y
	var self_radius := sqrt(car_deck_half_m.x * car_deck_half_m.x + car_deck_half_m.y * car_deck_half_m.y)
	var c_near_r: Array = []
	for i in n_c:
		var dhx := float(c_dhx[i])
		var dhz := float(c_dhz[i])
		c_near_r.append(sqrt(dhx * dhx + dhz * dhz) + self_radius + BRIDGE_EDGE_GAP_M + 2.0)
	var snap_max := step_xz * 1.8 + COMPONENT_SNAP_MAX_MARGIN_M

	# 6. Forward 3D A* from the start cell toward the whole component goal region.
	_clear_gen[target_idx] = gen
	_clear_val[target_idx] = 1
	_heap_clear()
	_g_gen[target_idx] = gen
	_g_score[target_idx] = 0.0
	_parent[target_idx] = -1
	var sc_wx2 := cent.x + float(esc_ix) * step_rx_x + float(esc_iz) * step_rz_x
	var sc_wy2 := cent.y + float(esc_iy) * step_y
	var sc_wz2 := cent.z + float(esc_ix) * step_rx_z + float(esc_iz) * step_rz_z
	var h0 := _component_heuristic_at(sc_wx2, sc_wy2, sc_wz2, c_pos, c_rx, c_rz, c_dhx, c_dhz, self_radius)
	_heap_push(target_idx, HEURISTIC_WEIGHT * h0)

	var n_count := _NEIGHBORS_26.size()
	var n_dx := PackedInt32Array()
	var n_dy := PackedInt32Array()
	var n_dz := PackedInt32Array()
	var n_diag := PackedByteArray()
	var n_costs := PackedFloat32Array()
	n_dx.resize(n_count)
	n_dy.resize(n_count)
	n_dz.resize(n_count)
	n_diag.resize(n_count)
	n_costs.resize(n_count)
	for ni in n_count:
		var off: Vector3i = _NEIGHBORS_26[ni]
		n_dx[ni] = off.x
		n_dy[ni] = off.y
		n_dz[ni] = off.z
		n_diag[ni] = 1 if (absi(off.x) + absi(off.y) + absi(off.z) >= 2) else 0
		var wx := float(off.x) * step_xz
		var wy := float(off.y) * step_y
		var wz := float(off.z) * step_xz
		var base_d := sqrt(wx * wx + wy * wy + wz * wz)
		if off.y != 0:
			base_d += absf(wy) * VERTICAL_MOVE_PENALTY
		n_costs[ni] = base_d

	var expansions := 0
	var found := false
	var found_idx := -1
	var goal_w := start_w
	var host_idx := -1
	var snapped := false
	while _heap_size > 0 and expansions < max_expansions:
		if max_usec > 0 and (expansions & 15) == 0 and (Time.get_ticks_usec() - t_start_usec) >= max_usec:
			break
		var u := _heap_pop()
		if _closed_gen[u] == gen:
			continue
		_closed_gen[u] = gen
		expansions += 1
		var rem := u
		var uy_off := rem / stride_y
		rem -= uy_off * stride_y
		var uz_off := rem / stride_z
		var ux_off := rem - uz_off * stride_z
		var uix := ux_off + min_ix
		var uiy := uy_off + min_iy
		var uiz := uz_off + min_iz
		var uwx := cent.x + float(uix) * step_rx_x + float(uiz) * step_rz_x
		var uwy := cent.y + float(uiy) * step_y
		var uwz := cent.z + float(uix) * step_rx_z + float(uiz) * step_rz_z

		# Goal region acceptance: the grid node itself, or a continuous snapped boundary pose.
		var near_any := false
		for i in n_c:
			var cp: Vector3 = c_pos[i]
			if Vector2(uwx - cp.x, uwz - cp.z).length() <= float(c_near_r[i]) + snap_max:
				near_any = true
				break
		if near_any:
			var gh := _component_goal_host_at(Vector3(uwx, uwy, uwz), anchor_right, anchor_fwd,
					car_half_m, car_deck_half_m, car_height_m,
					c_pos, c_rx, c_rz, c_dhx, c_dhz, static_boxes, car_boxes, true)
			if gh >= 0:
				found = true
				found_idx = u
				goal_w = Vector3(uwx, uwy, uwz)
				host_idx = gh
				snapped = false
			else:
				var snap := _find_component_snap(Vector3(uwx, uwy, uwz), anchor_right, anchor_fwd,
						car_half_m, car_deck_half_m, car_height_m,
						c_pos, c_rx, c_rz, c_dhx, c_dhz, snap_specs, static_boxes, car_boxes,
						reserved_goals, snap_max)
				if bool(snap.get("found", false)):
					found = true
					found_idx = u
					goal_w = snap["p"]
					host_idx = int(snap["host"])
					snapped = true
		if found:
			break

		var u_g := _g_score[u]
		for ni in n_count:
			var vix := uix + n_dx[ni]
			var viy := uiy + n_dy[ni]
			var viz := uiz + n_dz[ni]
			if vix < min_ix or vix > max_ix or viy < min_iy or viy > max_iy or viz < min_iz or viz > max_iz:
				continue
			var v := (vix - min_ix) + (viz - min_iz) * stride_z + (viy - min_iy) * stride_y
			if _closed_gen[v] == gen:
				continue
			var vwx := cent.x + float(vix) * step_rx_x + float(viz) * step_rz_x
			var vwy := cent.y + float(viy) * step_y
			var vwz := cent.z + float(vix) * step_rx_z + float(viz) * step_rz_z
			var alt_pen := 0.0
			if viy > 0:
				alt_pen = float(viy) * step_y * ALTITUDE_DEV_PENALTY
			elif viy < 0:
				alt_pen = float(-viy) * step_y * BELOW_PLANE_DEV_PENALTY
				if n_dy[ni] != 0:
					alt_pen += step_y * DOWN_BELOW_PLANE_PENALTY
			var tent_g := u_g + n_costs[ni] + alt_pen
			if _g_gen[v] == gen and tent_g >= _g_score[v]:
				continue
			if _clear_gen[v] != gen:
				_clear_gen[v] = gen
				_clear_val[v] = 1 if _packed_point_clear(vwx, vwy, vwz, rxx, rxz, rzx, rzz, hx, hz) else 0
			if _clear_val[v] == 0:
				continue
			if n_diag[ni] == 1:
				if not _packed_segment_clear(uwx, uwy, uwz, vwx, vwy, vwz, rxx, rxz, rzx, rzz, hx, hz):
					continue
			else:
				if not _packed_segment_clear_static(uwx, uwy, uwz, vwx, vwy, vwz):
					continue
			_g_gen[v] = gen
			_g_score[v] = tent_g
			_parent[v] = u
			var h_v := _component_heuristic_at(vwx, vwy, vwz, c_pos, c_rx, c_rz, c_dhx, c_dhz, self_radius)
			_heap_push(v, tent_g + HEURISTIC_WEIGHT * h_v)

	if not found:
		var fail2 := fail.duplicate()
		fail2["expansions"] = expansions
		fail2["escaped_start"] = escaped_start
		return fail2

	# 7. Reconstruct path (cell chain target -> found), then 3D string-pull.
	var raw_pts: Array[Vector3] = []
	raw_pts.append(start_local)
	var chain: Array = []
	var cur := found_idx
	var guard := 0
	while cur != -1 and guard < MAX_CELLS:
		chain.append(cur)
		cur = _parent[cur]
		guard += 1
	chain.reverse()
	for idx_v in chain:
		var idx := int(idx_v)
		var r2 := idx
		var cy_off := r2 / stride_y
		r2 -= cy_off * stride_y
		var cz_off := r2 / stride_z
		var cx_off := r2 - cz_off * stride_z
		var pt_loc := cent_local + Vector3(float(cx_off + min_ix) * step_xz, float(cy_off + min_iy) * step_y, float(cz_off + min_iz) * step_xz)
		if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_squared_to(pt_loc) > 0.25:
			raw_pts.append(pt_loc)
	var goal_loc := world_to_local(goal_w, anchor_pos_m, anchor_right, anchor_fwd)
	if snapped or raw_pts[raw_pts.size() - 1].distance_squared_to(goal_loc) > 0.01:
		raw_pts.append(goal_loc)

	var smoothed: Array[Vector3] = [raw_pts[0]]
	var idx2 := 0
	while idx2 < raw_pts.size() - 1:
		var a_w := local_to_world(raw_pts[idx2], anchor_pos_m, anchor_right, anchor_fwd)
		var best_j := idx2 + 1
		for j in range(raw_pts.size() - 1, idx2 + 1, -1):
			var b_w := local_to_world(raw_pts[j], anchor_pos_m, anchor_right, anchor_fwd)
			if _packed_segment_clear(a_w.x, a_w.y, a_w.z, b_w.x, b_w.y, b_w.z,
					rxx, rxz, rzx, rzz, hx, hz):
				best_j = j
				break
		smoothed.append(raw_pts[best_j])
		idx2 = best_j

	# 8. Truncate at the first clearly-connected waypoint (prefix segments are all clear).
	var final_host := host_idx
	var trunc_n := smoothed.size()
	for si in range(1, smoothed.size()):
		var wpw := local_to_world(smoothed[si], anchor_pos_m, anchor_right, anchor_fwd)
		var hsi := _component_goal_host_at(wpw, anchor_right, anchor_fwd,
				car_half_m, car_deck_half_m, car_height_m,
				c_pos, c_rx, c_rz, c_dhx, c_dhz, static_boxes, car_boxes, false)
		if hsi >= 0:
			trunc_n = si + 1
			final_host = hsi
			break
	if trunc_n < smoothed.size():
		smoothed = smoothed.slice(0, trunc_n)

	var final_goal_loc: Vector3 = smoothed[smoothed.size() - 1]
	return {
		"reachable": true,
		"already_connected": false,
		"waypoints_local": smoothed,
		"goal_local": final_goal_loc,
		"host_id": c_ids[final_host] if (final_host >= 0 and final_host < c_ids.size()) else -1,
		"host_index": final_host,
		"expansions": expansions,
		"escaped_start": escaped_start,
	}


## Strict connected-component goal predicate for one continuous pose.
## Returns the component host index whose 3m deck halo the pose belongs to, or -1.
## Order matters: cheap plane + exact 2D OBB gap + bridge first, 3D clearance last.
func _component_goal_host_at(pos_w: Vector3, rx: Vector3, rz: Vector3,
		car_half_m: Vector2, car_deck_half_m: Vector2, car_height_m: float,
		c_pos: Array, c_rx: Array, c_rz: Array, c_dhx: Array, c_dhz: Array,
		static_boxes: Array, car_boxes: Array, skip_clear := false) -> int:
	if c_pos.is_empty():
		return -1
	var best_host := -1
	var best_gap := INF
	for i in c_pos.size():
		var cp: Vector3 = c_pos[i]
		if absf(pos_w.y - cp.y) > PLANE_DY_M:
			continue
		var gap := obb_edge_distance_xz(pos_w, rx, rz, car_deck_half_m.x, car_deck_half_m.y,
				cp, c_rx[i], c_rz[i], float(c_dhx[i]), float(c_dhz[i]))
		var gap_d := float(gap["dist"])
		if gap_d > BRIDGE_EDGE_GAP_M:
			continue
		if not is_deck_bridge_clear_3d(gap["pt_a"], gap["pt_b"], pos_w, cp, static_boxes):
			continue
		if gap_d < best_gap:
			best_gap = gap_d
			best_host = i
	if best_host < 0:
		return -1
	if not skip_clear:
		if not is_point_clear_3d(pos_w, rx, rz, car_half_m, car_height_m, static_boxes, car_boxes):
			return -1
	return best_host


## Admissible component-wide heuristic: minimum over all component cars of the
## lower-bound 3D distance to that car's BRIDGE_EDGE_GAP_M deck halo.  Small vertical
## tie-break bias keeps paths on the plane and prefers climbing over dipping under.
func _component_heuristic_at(px: float, py: float, pz: float,
		c_pos: Array, c_rx: Array, c_rz: Array, c_dhx: Array, c_dhz: Array,
		self_radius: float) -> float:
	var best := INF
	for i in c_pos.size():
		var cp: Vector3 = c_pos[i]
		var dx := px - cp.x
		var dz := pz - cp.z
		var rx: Vector3 = c_rx[i]
		var rz: Vector3 = c_rz[i]
		var lx := dx * rx.x + dz * rx.z
		var lz := dx * rz.x + dz * rz.z
		var ox := maxf(absf(lx) - float(c_dhx[i]) - self_radius, 0.0)
		var oz := maxf(absf(lz) - float(c_dhz[i]) - self_radius, 0.0)
		var hxz := maxf(sqrt(ox * ox + oz * oz) - BRIDGE_EDGE_GAP_M, 0.0)
		var dy := py - cp.y
		var hy := maxf(absf(dy) - PLANE_DY_M, 0.0)
		var hv := sqrt(hxz * hxz + hy * hy)
		hv += absf(dy) * 0.04
		if dy < 0.0:
			hv += -dy * 0.35
		if hv < best:
			best = hv
	if best == INF:
		return 0.0
	return best


## Chooses the preferred continuous boundary pose around one component car: per-axis offsets
## in the car's own frame whose deck edge gap (host frame) lands inside [need, 2.85m] and
## whose hull separation clears CAR_SEP_MARGIN_M. Geometry is exact-verified by the caller.
func _component_snap_specs(c_hull_hx: float, c_hull_hz: float, c_deck_hx: float, c_deck_hz: float,
		car_hull_m: Vector2, car_deck_m: Vector2) -> Array:
	var out: Array = []
	var need_x := maxf(c_hull_hx + car_hull_m.x + CAR_SEP_MARGIN_M - (c_deck_hx + car_deck_m.x), 0.35) + 0.05
	var need_z := maxf(c_hull_hz + car_hull_m.y + CAR_SEP_MARGIN_M - (c_deck_hz + car_deck_m.y), 0.35) + 0.05
	var base_x := c_deck_hx + car_deck_m.x
	var base_z := c_deck_hz + car_deck_m.y
	for s in [1.0, -1.0]:
		for dn in [0.0, 0.3, 0.75]:
			if need_x + dn <= 2.88:
				out.append(Vector2(s * (base_x + need_x + dn), 0.0))
			if need_z + dn <= 2.88:
				out.append(Vector2(0.0, s * (base_z + need_z + dn)))
	for sx in [1.0, -1.0]:
		for sz in [1.0, -1.0]:
			for dxn: float in [0.0, 0.2, 0.45]:
				for dzn: float in [0.0, 0.2, 0.45]:
					var gx := need_x + dxn
					var gz := need_z + dzn
					if sqrt(gx * gx + gz * gz) > 3.3:
						continue
					out.append(Vector2(sx * (base_x + gx), sz * (base_z + gz)))
	return out


## Soft score for a candidate goal pose: distance to the reference point plus a small
## penalty when another pursuer already reserved a near-identical spot (soft preference,
## NEVER a rejection of a collision-free connected pose).
func _component_pose_score(p: Vector3, ref_w: Vector3, reserved_goals: Array, res_pen: float) -> float:
	var score := p.distance_to(ref_w)
	for rg_v in reserved_goals:
		if (rg_v as Vector3).distance_squared_to(p) < res_pen:
			score += 8.0
			break
	return score


## Snaps a grid node onto the closest continuous connected-component boundary pose with a
## clear swept segment. Reserved poses only add a soft distance penalty (never a rejection).
func _find_component_snap(u_w: Vector3,
		anchor_right: Vector3, anchor_fwd: Vector3,
		car_half_m: Vector2, car_deck_half_m: Vector2, car_height_m: float,
		c_pos: Array, c_rx: Array, c_rz: Array, c_dhx: Array, c_dhz: Array,
		snap_specs: Array, static_boxes: Array, car_boxes: Array,
		reserved_goals: Array, snap_max: float) -> Dictionary:
	var order: Array = []
	for i in c_pos.size():
		if snap_specs[i] is Array and not (snap_specs[i] as Array).is_empty():
			order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		return u_w.distance_squared_to(c_pos[a]) < u_w.distance_squared_to(c_pos[b]))
	var rxx := anchor_right.x
	var rxz := anchor_right.z
	var rzx := anchor_fwd.x
	var rzz := anchor_fwd.z
	var hx := car_half_m.x
	var hz := car_half_m.y
	var best := {}
	var best_score := INF
	var res_pen := (car_half_m.x * 2.0) * (car_half_m.x * 2.0)
	for i_v in order:
		var i := int(i_v)
		var cp: Vector3 = c_pos[i]
		if Vector2(u_w.x - cp.x, u_w.z - cp.z).length() > snap_max + 14.0:
			continue
		var specs: Array = snap_specs[i]
		var y_var: Array = [cp.y]
		var dy_u := u_w.y - cp.y
		if absf(dy_u) <= PLANE_DY_M - 0.05 and absf(dy_u) > 0.05:
			y_var.append(u_w.y)
		for off_v in specs:
			var off: Vector2 = off_v
			for y_use in y_var:
				var p := Vector3(
					cp.x + (c_rx[i] as Vector3).x * off.x + (c_rz[i] as Vector3).x * off.y,
					float(y_use),
					cp.z + (c_rx[i] as Vector3).z * off.x + (c_rz[i] as Vector3).z * off.y)
				var d := p.distance_to(u_w)
				if d > snap_max:
					continue
				if absf(float(y_use) - cp.y) > 0.05:
					if _component_goal_host_at(p, c_rx[i], c_rz[i], car_half_m, car_deck_half_m, car_height_m,
							c_pos, c_rx, c_rz, c_dhx, c_dhz, static_boxes, car_boxes, false) < 0:
						continue
				if not _packed_segment_clear(u_w.x, u_w.y, u_w.z, p.x, p.y, p.z, rxx, rxz, rzx, rzz, hx, hz):
					continue
				var score := _component_pose_score(p, u_w, reserved_goals, res_pen)
				if score < best_score - 0.001:
					best_score = score
					best = {"found": true, "p": p, "host": i}
			if best_score <= 1.0:
				break
		if best_score <= 1.0:
			break
	if best.is_empty():
		return {"found": false}
	return best


## World-space 3D A* path query with adaptive vertical step and expanded search budget for
## long-range aerial navigation (target transition / high loop / ascent / return).
## Strongly prefers horizontal lateral detours within the start-to-goal altitude band
## before allowing vertical overflights over tall buildings.
func plan_path_world(start_w: Vector3, goal_w: Vector3,
		car_half_m: Vector2, car_height_m: float,
		static_boxes: Array, car_boxes: Array = [],
		max_expansions := 1600, max_climb_above_m := 120.0,
		max_dip_below_m := 40.0, max_usec: int = 9000) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var dy := absf(goal_w.y - start_w.y)
	var step_y_m := 5.0 if dy < 55.0 else (8.0 if dy < 140.0 else 12.0)
	var band_climb := minf(max_climb_above_m, maxf(start_w.y - goal_w.y, 0.0) + 18.0)
	var band_dip := minf(max_dip_below_m, maxf(goal_w.y - start_w.y, 0.0) + 18.0)
	var first_usec := int(max_usec * 0.70) if max_usec > 0 else 0
	var res := plan_path_local(
		start_w, goal_w,
		Vector3.ZERO, Vector3.RIGHT, Vector3.BACK,
		car_half_m, car_height_m,
		static_boxes, car_boxes,
		max_expansions, band_climb, band_dip, 20.0, step_y_m, true, first_usec)
	if not bool(res.get("reachable", false)) and (max_climb_above_m > band_climb + 2.0 or max_dip_below_m > band_dip + 2.0):
		var rem_usec := (max_usec - (Time.get_ticks_usec() - t0)) if max_usec > 0 else 0
		if max_usec <= 0 or rem_usec >= 1500:
			res = plan_path_local(
				start_w, goal_w,
				Vector3.ZERO, Vector3.RIGHT, Vector3.BACK,
				car_half_m, car_height_m,
				static_boxes, car_boxes,
				max_expansions, max_climb_above_m, max_dip_below_m, 24.0, step_y_m, true, rem_usec)
	return {
		"reachable": bool(res.get("reachable", false)),
		"waypoints_world": res.get("waypoints_local", []),
		"expansions": int(res.get("expansions", 0)),
		"escaped_start": bool(res.get("escaped_start", false)),
	}
