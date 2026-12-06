extends RefCounted
## Arc-length parameterised Catmull-Rom path.  All points / lengths are METRES.
##
## No class_name on purpose: prepare_game rejects duplicate global classes inside
## one room module.  Instantiate via  PathScript.new().

const _MAX_SAMPLES := 12000

var points: Array = []          # Array[Vector3], metres
var closed := false
var total_length := 0.0

var _pos := PackedVector3Array()
var _tan := PackedVector3Array()
var _curv := PackedFloat32Array()   # signed yaw curvature, rad / m
var _cum := PackedFloat32Array()
var _step := 2.0
var _idx_lut := PackedInt32Array()
var _inv_lut_step := 0.0
const _BLOCK_STRIDE := 16
var _blk_pos := PackedVector3Array()
var _blk_rad := PackedFloat32Array()
var _blk_start := PackedInt32Array()
var _blk_end := PackedInt32Array()
var samp_pos := Vector3.ZERO
var samp_tan := Vector3(0, 0, 1)
var samp_curv := 0.0


func setup(pts: Array, is_closed: bool, step_m := 2.0) -> void:
	points.clear()
	for p in pts:
		points.append(p as Vector3)
	closed = is_closed
	_step = maxf(0.4, step_m)
	_sample()


func is_ready() -> bool:
	return total_length > 0.01


func _pt(i: int) -> Vector3:
	var n := points.size()
	if n == 0:
		return Vector3.ZERO
	if closed:
		return points[posmod(i, n)]
	return points[clampi(i, 0, n - 1)]


static func _cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _sample() -> void:
	_pos.clear()
	_tan.clear()
	_curv.clear()
	_cum.clear()
	total_length = 0.0
	var n := points.size()
	if n < 2:
		return
	var segs := n if closed else n - 1
	var raw := PackedVector3Array()
	var prev: Vector3 = _pt(0)
	raw.append(prev)
	for seg in segs:
		var p0 := _pt(seg - 1)
		var p1 := _pt(seg)
		var p2 := _pt(seg + 1)
		var p3 := _pt(seg + 2)
		var seg_len := p1.distance_to(p2)
		var count := maxi(4, int(ceil(seg_len / 0.5)))
		for k in range(1, count + 1):
			var t := float(k) / float(count)
			raw.append(_cr(p0, p1, p2, p3, t))
	# Uniform exact arc-length resampling (guarantees identical segment lengths across closed-loop seams).
	var raw_cum := PackedFloat32Array()
	raw_cum.resize(raw.size())
	raw_cum[0] = 0.0
	var raw_acc := 0.0
	for ri in range(1, raw.size()):
		raw_acc += raw[ri - 1].distance_to(raw[ri])
		raw_cum[ri] = raw_acc
	if raw_acc < 0.05:
		return
	var target_step := clampf(_step * 0.6, 1.0, 1.5)
	var seg_cnt := clampi(int(round(raw_acc / target_step)), 4, _MAX_SAMPLES - 2)
	var ds_unif := raw_acc / float(seg_cnt)
	var acc := 0.0
	var ri_cur := 1
	_pos.append(raw[0])
	_cum.append(0.0)
	for si in range(1, seg_cnt):
		var target_d := float(si) * ds_unif
		while ri_cur < raw.size() - 1 and raw_cum[ri_cur] < target_d:
			ri_cur += 1
		var c0 := raw_cum[ri_cur - 1]
		var c1 := raw_cum[ri_cur]
		var f := clampf((target_d - c0) / maxf(c1 - c0, 1e-6), 0.0, 1.0)
		var up := raw[ri_cur - 1].lerp(raw[ri_cur], f)
		acc += _pos[_pos.size() - 1].distance_to(up)
		_pos.append(up)
		_cum.append(acc)
	var pend := raw[0] if closed else raw[raw.size() - 1]
	acc += _pos[_pos.size() - 1].distance_to(pend)
	_pos.append(pend)
	_cum.append(acc)
	var m := _pos.size()
	if m < 2:
		total_length = acc
		return
	# Light 3-pass smoothing on interior knots (0 shift on straight spans) to suppress d(kappa)/ds discretization spikes at lat=+-20m.
	var tmp_p := PackedVector3Array()
	tmp_p.resize(m)
	for _pass in 3:
		for i in m:
			if closed and m > 2:
				var pa2: Vector3 = _pos[posmod(i - 1, m - 1)]
				var pc2: Vector3 = _pos[posmod(i + 1, m - 1)]
				tmp_p[i] = pa2 * 0.25 + _pos[i] * 0.5 + pc2 * 0.25
			elif i > 1 and i < m - 2:
				tmp_p[i] = _pos[i - 1] * 0.25 + _pos[i] * 0.5 + _pos[i + 1] * 0.25
			else:
				tmp_p[i] = _pos[i]
		for i in m:
			_pos[i] = tmp_p[i]
		if closed and m > 2:
			_pos[m - 1] = _pos[0]
	acc = 0.0
	_cum[0] = 0.0
	for i in range(1, m):
		acc += _pos[i - 1].distance_to(_pos[i])
		_cum[i] = acc
	total_length = acc
	# Tangents (metres, unit) first across all samples, then signed yaw curvature.
	for i in m:
		var a: Vector3
		var b: Vector3
		if closed:
			a = _pos[posmod(i - 1, m - 1)]
			b = _pos[posmod(i + 1, m - 1)]
		else:
			a = _pos[maxi(0, i - 1)]
			b = _pos[mini(m - 1, i + 1)]
		var d := b - a
		if d.length_squared() < 1e-8:
			d = Vector3(0.0, 0.0, 1.0)
		_tan.append(d.normalized())
	for i in m:
		var ds := 0.0
		if i > 0:
			ds = _cum[i] - _cum[i - 1]
		elif m > 1:
			ds = (_cum[m - 1] - _cum[m - 2]) if closed else (_cum[1] - _cum[0])
		if ds < 1e-5:
			_curv.append(0.0)
		else:
			var t0 := (_tan[m - 2] if closed and i == 0 else _tan[i - 1]) if (i > 0 or (closed and m > 2)) else _tan[i]
			var t1 := _tan[i]
			var cross_y := t0.z * t1.x - t0.x * t1.z
			var dot := t0.x * t1.x + t0.z * t1.z
			_curv.append(atan2(cross_y, dot) / ds)
	# Smooth curvature a little so bank does not jitter.
	var smooth := PackedFloat32Array()
	smooth.resize(m)
	for i in m:
		var s := 0.0
		var w := 0.0
		for k in range(-2, 3):
			var j := posmod(i + k, m - 1) if (closed and m > 2) else clampi(i + k, 0, m - 1)
			s += _curv[j]
			w += 1.0
		smooth[i] = s / w
	_curv = smooth
	const LUT_N := 1024
	_idx_lut.resize(LUT_N)
	_inv_lut_step = float(LUT_N - 1) / maxf(total_length, 1e-4)
	var cur_i := 0
	for k in LUT_N:
		var d_target := float(k) / _inv_lut_step
		while cur_i + 1 < m and _cum[cur_i + 1] <= d_target:
			cur_i += 1
		_idx_lut[k] = cur_i
	var nb := (m + _BLOCK_STRIDE - 1) / _BLOCK_STRIDE
	_blk_pos.resize(nb)
	_blk_rad.resize(nb)
	_blk_start.resize(nb)
	_blk_end.resize(nb)
	for bi in nb:
		var s0 := bi * _BLOCK_STRIDE
		var s1 := mini(m, s0 + _BLOCK_STRIDE)
		var mid := (s0 + s1 - 1) >> 1
		var mp := _pos[mid]
		var max_r2 := 0.0
		for si in range(s0, s1):
			var d2 := mp.distance_squared_to(_pos[si])
			if d2 > max_r2:
				max_r2 = d2
		_blk_pos[bi] = mp
		_blk_rad[bi] = sqrt(max_r2) + 1e-4
		_blk_start[bi] = s0
		_blk_end[bi] = s1


func _index_at(d: float) -> int:
	var hi := _cum.size() - 1
	if hi <= 0:
		return 0
	if _idx_lut.size() > 0:
		var li := clampi(int(d * _inv_lut_step), 0, _idx_lut.size() - 1)
		var i := _idx_lut[li]
		while i + 1 < hi and _cum[i + 1] <= d:
			i += 1
		while i > 0 and _cum[i] > d:
			i -= 1
		return i
	var lo := 0
	while lo + 1 < hi:
		var mid := (lo + hi) >> 1
		if _cum[mid] <= d:
			lo = mid
		else:
			hi = mid
	return lo


func curvature_at(s: float) -> float:
	if not is_ready():
		return 0.0
	var d := fposmod(s, total_length) if closed else clampf(s, 0.0, total_length)
	var i := _index_at(d)
	var j := mini(i + 1, _cum.size() - 1)
	var seg := maxf(1e-6, _cum[j] - _cum[i])
	var t := clampf((d - _cum[i]) / seg, 0.0, 1.0)
	return lerpf(_curv[i], _curv[j], t)


static func _bs(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	var omt := 1.0 - t
	return (
		(omt * omt * omt) * p0
		+ (3.0 * t3 - 6.0 * t2 + 4.0) * p1
		+ (-3.0 * t3 + 3.0 * t2 + 3.0 * t + 1.0) * p2
		+ t3 * p3
	) * (1.0 / 6.0)


func sample_at(s: float) -> Dictionary:
	if not is_ready():
		return {"pos": Vector3.ZERO, "tangent": Vector3(0, 0, 1), "curvature": 0.0}
	var m := _cum.size()
	var d := fposmod(s, total_length) if closed else clampf(s, 0.0, total_length)
	var i := _index_at(d)
	var j := mini(i + 1, m - 1)
	var seg := maxf(1e-6, _cum[j] - _cum[i])
	var t := clampf((d - _cum[i]) / seg, 0.0, 1.0)
	var pb := _pos[i]
	var pc := _pos[j]
	var pa: Vector3
	var pd: Vector3
	if closed and m > 2:
		pa = _pos[posmod(i - 1, m - 1)]
		pd = _pos[posmod(j + 1, m - 1)]
	else:
		pa = _pos[i - 1] if i > 0 else (pb - (pc - pb))
		pd = _pos[j + 1] if j + 1 < m else (pc + (pc - pb))
	var pos := _bs(pa, pb, pc, pd, t)
	var t2 := t * t
	var omt := 1.0 - t
	var tan := 0.5 * (
		-(omt * omt) * pa
		+ (3.0 * t2 - 4.0 * t) * pb
		+ (-3.0 * t2 + 2.0 * t + 1.0) * pc
		+ t2 * pd
	)
	if tan.length_squared() < 1e-8:
		tan = _tan[i].lerp(_tan[j], t)
	if tan.length_squared() < 1e-8:
		tan = Vector3(0, 0, 1)
	var curv := lerpf(_curv[i], _curv[j], t)
	return {"pos": pos, "tangent": tan.normalized(), "curvature": curv}


func sample_fast(s: float) -> void:
	if not is_ready():
		samp_pos = Vector3.ZERO
		samp_tan = Vector3(0, 0, 1)
		samp_curv = 0.0
		return
	var m := _cum.size()
	var d := fposmod(s, total_length) if closed else clampf(s, 0.0, total_length)
	var i := _index_at(d)
	var j := mini(i + 1, m - 1)
	var seg := maxf(1e-6, _cum[j] - _cum[i])
	var t := clampf((d - _cum[i]) / seg, 0.0, 1.0)
	var pb := _pos[i]
	var pc := _pos[j]
	var pa: Vector3
	var pd: Vector3
	if closed and m > 2:
		pa = _pos[posmod(i - 1, m - 1)]
		pd = _pos[posmod(j + 1, m - 1)]
	else:
		pa = _pos[i - 1] if i > 0 else (pb - (pc - pb))
		pd = _pos[j + 1] if j + 1 < m else (pc + (pc - pb))
	samp_pos = _bs(pa, pb, pc, pd, t)
	var t2 := t * t
	var omt := 1.0 - t
	var tan := 0.5 * (
		-(omt * omt) * pa
		+ (3.0 * t2 - 4.0 * t) * pb
		+ (-3.0 * t2 + 2.0 * t + 1.0) * pc
		+ t2 * pd
	)
	if tan.length_squared() < 1e-8:
		tan = _tan[i].lerp(_tan[j], t)
	if tan.length_squared() < 1e-8:
		tan = Vector3(0, 0, 1)
	samp_tan = tan.normalized()
	samp_curv = lerpf(_curv[i], _curv[j], t)


func point_at(s: float) -> Vector3:
	sample_fast(s)
	return samp_pos


func closest_s(p: Vector3) -> float:
	if not is_ready():
		return 0.0
	var best := INF
	var best_i := 0
	var m := _pos.size()
	var nb := _blk_pos.size()
	if nb > 0:
		# Exact 2-pass triangle-inequality block pruning (100% identical best_i to full scan).
		for bi in nb:
			var d_mid := _blk_pos[bi].distance_squared_to(p)
			if d_mid < best:
				best = d_mid
				best_i = (_blk_start[bi] + _blk_end[bi] - 1) >> 1
		var best_r := sqrt(best)
		for bi in nb:
			var lim := best_r + _blk_rad[bi]
			if _blk_pos[bi].distance_squared_to(p) > lim * lim:
				continue
			var s0 := _blk_start[bi]
			var s1 := _blk_end[bi]
			for i in range(s0, s1):
				var d := _pos[i].distance_squared_to(p)
				if d < best:
					best = d
					best_i = i
					best_r = sqrt(best)
	else:
		for i in m:
			var d := _pos[i].distance_squared_to(p)
			if d < best:
				best = d
				best_i = i
	# Refine against the two neighbouring segments.
	var best_s := _cum[best_i]
	var local_best := INF
	for k in range(best_i - 1, best_i + 2):
		if k < 0:
			if not closed:
				continue
			k = m - 2
		if k >= m - 1:
			if not closed:
				continue
			k = m - 2
		var a := _pos[k]
		var b := _pos[k + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 < 1e-8:
			continue
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		var q := a + ab * t
		var dist := q.distance_squared_to(p)
		if dist < local_best:
			local_best = dist
			best_s = _cum[k] + ab.length() * t
	return fposmod(best_s, total_length) if closed else clampf(best_s, 0.0, total_length)


func debug_polyline(step_m := 25.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not is_ready():
		return out
	var d := 0.0
	while d <= total_length:
		out.append(point_at(d))
		d += step_m
	return out
