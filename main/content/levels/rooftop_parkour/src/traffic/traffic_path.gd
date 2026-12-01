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
	var prev: Vector3 = _pt(0)
	_pos.append(prev)
	_cum.append(0.0)
	var acc := 0.0
	for seg in segs:
		var p0 := _pt(seg - 1)
		var p1 := _pt(seg)
		var p2 := _pt(seg + 1)
		var p3 := _pt(seg + 2)
		var seg_len := p1.distance_to(p2)
		var count := maxi(2, int(ceil(seg_len / _step)))
		for k in range(1, count + 1):
			var t := float(k) / float(count)
			var p: Vector3 = _cr(p0, p1, p2, p3, t)
			acc += p.distance_to(prev)
			_pos.append(p)
			_cum.append(acc)
			prev = p
			if _pos.size() >= _MAX_SAMPLES:
				break
		if _pos.size() >= _MAX_SAMPLES:
			break
	total_length = acc
	var m := _pos.size()
	if m < 2:
		return
	# Tangents (metres, unit) and signed yaw curvature.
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
		var ds := 0.0
		if i > 0:
			ds = _cum[i] - _cum[i - 1]
		elif m > 1:
			ds = _cum[1] - _cum[0]
		if ds < 1e-5:
			_curv.append(0.0)
		else:
			var t0 := _tan[i - 1] if i > 0 else _tan[i]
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
			var j := clampi(i + k, 0, m - 1)
			s += _curv[j]
			w += 1.0
		smooth[i] = s / w
	_curv = smooth


func _index_at(d: float) -> int:
	var lo := 0
	var hi := _cum.size() - 1
	if hi <= 0:
		return 0
	while lo + 1 < hi:
		var mid := (lo + hi) >> 1
		if _cum[mid] <= d:
			lo = mid
		else:
			hi = mid
	return lo


func sample_at(s: float) -> Dictionary:
	if not is_ready():
		return {"pos": Vector3.ZERO, "tangent": Vector3(0, 0, 1), "curvature": 0.0}
	var d := fposmod(s, total_length) if closed else clampf(s, 0.0, total_length)
	var i := _index_at(d)
	var j := mini(i + 1, _cum.size() - 1)
	var seg := maxf(1e-6, _cum[j] - _cum[i])
	var t := clampf((d - _cum[i]) / seg, 0.0, 1.0)
	var pos := _pos[i].lerp(_pos[j], t)
	var tan := _tan[i].lerp(_tan[j], t)
	if tan.length_squared() < 1e-8:
		tan = Vector3(0, 0, 1)
	var curv := lerpf(_curv[i], _curv[j], t)
	return {"pos": pos, "tangent": tan.normalized(), "curvature": curv}


func point_at(s: float) -> Vector3:
	return sample_at(s)["pos"]


func closest_s(p: Vector3) -> float:
	if not is_ready():
		return 0.0
	var best := INF
	var best_i := 0
	var m := _pos.size()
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
