extends RefCounted
## Procedural geometry for the luxury hover sedan.
##
## Everything is authored in metres in the vehicle root space:
##   root origin = top-centre of the standable deck, local -Z = forward.
##   The coachwork lives entirely below y = 0, the thruster ring and the
##   flame curtain hang under the hull.
##
## The builder returns flat-shaded, faceted meshes: every triangle keeps its
## own normal so the hard creases stay crisp under the preview lights.

const DECK_PLAN := [
	Vector2(0.00, -3.40),
	Vector2(0.88, -2.92),
	Vector2(1.58, -1.60),
	Vector2(1.70, 0.95),
	Vector2(1.18, 3.38),
	Vector2(-1.18, 3.38),
	Vector2(-1.70, 0.95),
	Vector2(-1.58, -1.60),
	Vector2(-0.88, -2.92),
]
const PLAN_CENTER := Vector2(0.0, 0.30)
const BOTTOM_TRI := [
	Vector2(0.00, -1.95),
	Vector2(1.36, 1.95),
	Vector2(-1.36, 1.95),
]

const Y_MID := -0.045
const Y_EDGE := -0.115
const Y_GLASS_TOP := -0.165
const Y_GLASS_SILL := -0.655
const Y_HIP := -0.865
const Y_BOTTOM := -1.56
const Y_RING_TOP := -1.48
const Y_MOUTH := -1.66
const Y_KEEL := -1.745
const Y_LOW := -1.795

const RING_SEGMENTS := 160
const RING_HALF_WIDTH := 0.086

var _body := {}
var _detail := {}
var _current := {}
var _ring_path: Array = []
var _ring_normals: Array = []
var _sides: Array[float] = [-1.0, 1.0]


func build(body: Dictionary = {}) -> Dictionary:
	_body = body
	_current = _body
	_deck()
	_canopy()
	_lower_hull()
	_underside()
	_lights()
	_interior()
	_current = _detail
	_details()
	return _body



func build_flames() -> Dictionary:
	var out := {}
	_current = out
	_flame_shell(out, "flame_core", 0.055, 0.040, 0.020, 0.52, 0.06)
	_flame_shell(out, "flame_plume", 0.084, 0.135, -0.018, 0.92, 0.10)
	_flame_shell(out, "flame_halo", 0.100, 0.190, -0.040, 1.16, 0.20)
	return commit(out)


# ------------------------------------------------------------------ helpers

func _bucket(mat: String) -> Dictionary:
	if not _current.has(mat):
		_current[mat] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array()}
	return _current[mat]


func _push(mat: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		uva := Vector2.ZERO, uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	var nn := n.normalized()
	# Godot treats clockwise winding as front-facing: keep the geometric
	# cross product opposite to the outward normal.
	if (b - a).cross(c - a).dot(nn) > 0.0:
		var tmp := b
		b = c
		c = tmp
		var tu := uvb
		uvb = uvc
		uvc = tu
	var bkt := _bucket(mat)
	bkt.v.append(a)
	bkt.v.append(b)
	bkt.v.append(c)
	bkt.n.append(nn)
	bkt.n.append(nn)
	bkt.n.append(nn)
	bkt.uv.append(uva)
	bkt.uv.append(uvb)
	bkt.uv.append(uvc)


func _tri(mat: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		uva := Vector2.ZERO, uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	_push(mat, a, b, c, n, uva, uvb, uvc)


func _quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		n: Vector3, uva := Vector2.ZERO, uvb := Vector2.ZERO,
		uvc := Vector2.ZERO, uvd := Vector2.ZERO) -> void:
	_push(mat, a, b, c, n, uva, uvb, uvc)
	_push(mat, a, c, d, n, uva, uvc, uvd)


func _quad_ref(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref: Vector3) -> void:
	var n1 := (b - a).cross(c - a)
	var n2 := (c - a).cross(d - a)
	var n := n1 + n2
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var mid := (a + b + c + d) * 0.25
	if n.dot(mid - ref) < 0.0:
		n = -n
	_quad(mat, a, b, c, d, n)


func _fan(mat: String, pts: Array, n: Vector3, y: float) -> void:
	var c := Vector3.ZERO
	for p in pts:
		c += p
	c /= float(pts.size())
	c.y = y
	for i in pts.size():
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % pts.size()]
		_tri(mat, c, a, b, n)


func _strip(mat: String, a: Array, b: Array, ref: Vector3, u_from := 0.0, u_to := 1.0) -> void:
	var count: int = mini(a.size(), b.size())
	for i in count - 1:
		var u0 := lerpf(u_from, u_to, float(i) / float(maxi(1, count - 1)))
		var u1 := lerpf(u_from, u_to, float(i + 1) / float(maxi(1, count - 1)))
		_quad_ref(mat, a[i], a[i + 1], b[i + 1], b[i], ref)


func _line_strip(mat: String, path_a: Array, path_b: Array, n: Vector3, u_from := 0.0, u_to := 1.0) -> void:
	var count: int = mini(path_a.size(), path_b.size())
	for i in count - 1:
		var u0 := lerpf(u_from, u_to, float(i) / float(maxi(1, count - 1)))
		var u1 := lerpf(u_from, u_to, float(i + 1) / float(maxi(1, count - 1)))
		_quad(mat, path_a[i], path_a[i + 1], path_b[i + 1], path_b[i], n,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))


func _box(mat: String, center: Vector3, half: Vector3, basis := Basis.IDENTITY,
		uv_override := false, uv_scale := Vector2.ONE) -> void:
	var axes := [basis.x, basis.y, basis.z]
	var signs := [
		[Vector3(1, 0, 0), -1], [Vector3(1, 0, 0), 1],
		[Vector3(0, 1, 0), -1], [Vector3(0, 1, 0), 1],
		[Vector3(0, 0, 1), -1], [Vector3(0, 0, 1), 1],
	]
	var corners := []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(center + basis.x * (half.x * sx) + basis.y * (half.y * sy) + basis.z * (half.z * sz))
	# index layout: (sx,sy,sz) -> (sx+1)*4 + (sy+1)*2 + (sz+1)
	var faces := [
		[0, 1, 3, 2, -1, 0, 0], [4, 6, 7, 5, 1, 0, 0],
		[0, 4, 5, 1, 0, -1, 0], [2, 3, 7, 6, 0, 1, 0],
		[0, 2, 6, 4, 0, 0, -1], [1, 5, 7, 3, 0, 0, 1],
	]
	for f in faces:
		var idx: Array = [f[0], f[1], f[2], f[3]]
		var n := (basis.x * float(f[4]) + basis.y * float(f[5]) + basis.z * float(f[6])).normalized()
		# Per-face UVs: use the two local axes perpendicular to the face normal.
		var lx := 0
		var ly := 0
		if absf(float(f[4])) > 0.5:
			lx = 2
			ly = 1
		elif absf(float(f[5])) > 0.5:
			lx = 0
			ly = 2
		else:
			lx = 0
			ly = 1
		var uvs := []
		for k in idx:
			var local: Vector3 = (corners[k] - center)
			var u := local.dot(axes[lx]) / maxf(0.0001, half[lx])
			var v := local.dot(axes[ly]) / maxf(0.0001, half[ly])
			uvs.append(Vector2(u, v) * 0.5 + Vector2(0.5, 0.5))
		_quad(mat, corners[idx[0]], corners[idx[1]], corners[idx[2]], corners[idx[3]], n,
			uvs[0], uvs[1], uvs[2], uvs[3])


func _beam(mat: String, a: Vector3, b: Vector3, width: float, depth: float, up_hint := Vector3.UP) -> void:
	var dir := (b - a)
	if dir.length_squared() < 1e-10:
		return
	dir = dir.normalized()
	var side := dir.cross(up_hint)
	if side.length_squared() < 1e-8:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(dir).normalized()
	var basis := Basis(side, up, dir)
	_box(mat, (a + b) * 0.5, Vector3(width * 0.5, depth * 0.5, (b - a).length() * 0.5), basis)


func _scale_poly(poly: Array, s: float, sz := -1.0) -> Array:
	var out := []
	var zs := s if sz < 0.0 else sz
	for p in poly:
		out.append(PLAN_CENTER + Vector2((p.x - PLAN_CENTER.x) * s, (p.y - PLAN_CENTER.y) * zs))
	return out


func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


func _offset_path(pts: Array, normals: Array, d: float, y: float) -> Array:
	var out := []
	for i in pts.size():
		var p: Vector2 = pts[i]
		var n: Vector2 = normals[i]
		out.append(Vector3(p.x + n.x * d, y, p.y + n.y * d))
	return out


func _tri_edge(a: Vector2, b: Vector2, t: float) -> Vector2:
	return a.lerp(b, t)


# ------------------------------------------------------------------ deck

func _deck() -> void:
	var top := _scale_poly(DECK_PLAN, 0.885)
	var mid := _scale_poly(DECK_PLAN, 0.893)
	var edge := _scale_poly(DECK_PLAN, 0.900)
	var top_rise := _scale_poly(DECK_PLAN, 0.868)

	# Standable deck: flat carbon plate at y = 0.
	_fan("carbon", _to3(top, 0.0), Vector3.UP, 0.0)

	# Chamfered rim: a bright chrome pinstripe catches the neon.
	var mid_pts := _to3(mid, Y_MID)
	var top_pts := _to3(top, 0.0)
	var edge_pts := _to3(edge, Y_EDGE)
	_strip("chrome", top_pts, mid_pts, Vector3(0.0, -0.8, 0.2))
	_strip("paint", mid_pts, edge_pts, Vector3(0.0, -0.8, 0.2))

	# Laser-cut inlay pinstripe just inside the deck edge.
	var in_a := _to3(_scale_poly(DECK_PLAN, 0.832), 0.0015)
	var in_b := _to3(_scale_poly(DECK_PLAN, 0.816), 0.0015)
	_strip("chrome", in_a, in_b, Vector3(0.0, -1.0, 0.2))
	_strip("carbon", _to3(top_rise, 0.0), in_a, Vector3(0.0, -1.0, 0.2))

	# Underside lip of the deck (thin shadow gap above the canopy).
	var lip := _to3(_scale_poly(DECK_PLAN, 0.872), Y_GLASS_TOP)
	_strip("paint", edge_pts, lip, Vector3(0.0, -0.8, 0.2))


func _to3(poly: Array, y: float) -> Array:
	var out := []
	for p in poly:
		out.append(Vector3(p.x, y, p.y))
	return out


# ------------------------------------------------------------------ canopy

func _canopy() -> void:
	var top := _to3(_scale_poly(DECK_PLAN, 0.868), Y_GLASS_TOP)
	var sill := _to3(_scale_poly(DECK_PLAN, 0.935), Y_GLASS_SILL)
	var hip_in := _to3(_scale_poly(DECK_PLAN, 0.958), -0.715)
	var hip := _to3(_scale_poly(DECK_PLAN, 1.000), Y_HIP)

	for i in 4:
		_quad_ref("glass", top[i], top[i + 1], sill[i + 1], sill[i], Vector3(0.0, -0.4, 0.2))
	_quad_ref("paint", top[4], top[5], sill[5], sill[4], Vector3(0.0, -0.4, 0.2))
	for i in range(5, 8):
		_quad_ref("glass", top[i], top[i + 1], sill[i + 1], sill[i], Vector3(0.0, -0.4, 0.2))
	_quad_ref("glass", top[8], top[0], sill[0], sill[8], Vector3(0.0, -0.4, 0.2))
	# Chrome window sill, then the flared hip shoulder in paint.
	_strip("chrome", sill, hip_in, Vector3(0.0, -0.6, 0.2))
	_strip("paint", hip_in, hip, Vector3(0.0, -0.6, 0.2))
	_strip("chrome", top, _to3(_scale_poly(DECK_PLAN, 0.874), -0.138), Vector3(0.0, -0.4, 0.2))

	# A / B / C pillars. The canopy is a wrap-around band, so the pillars are
	# slender chrome blades laid over the glass.
	for idx in [2, 3, 5, 6]:
		var a: Vector3 = top[idx]
		var b: Vector3 = sill[idx]
		var inward := (Vector3(PLAN_CENTER.x, 0.0, PLAN_CENTER.y) - a)
		inward.y = 0.0
		inward = inward.normalized()
		var pa := a + inward * 0.004 + Vector3(0.0, 0.004, 0.0)
		var pb := b + inward * 0.004
		_beam("chrome", pa, pb, 0.052, 0.020, Vector3.UP)

	# Interior ambient cove, tucked just under the deck rim.
	var cove_top := _to3(_scale_poly(DECK_PLAN, 0.872), -0.205)
	var cove_bot := _to3(_scale_poly(DECK_PLAN, 0.872), -0.228)
	_strip("cabin_light", cove_top, cove_bot, Vector3(0.0, -0.2, 0.2), 0.0, 1.0)


# ------------------------------------------------------------------ lower hull

func _lower_hull() -> void:
	var hip := _to3(_scale_poly(DECK_PLAN, 1.000), Y_HIP)
	var tri := _to3(BOTTOM_TRI, Y_BOTTOM)
	var center_ref := Vector3(0.0, -0.9, 0.2)

	var right_top := [hip[0], hip[1], hip[2], hip[3], hip[4]]
	var right_bot := [tri[0], tri[0].lerp(tri[1], 0.25), tri[0].lerp(tri[1], 0.5), tri[0].lerp(tri[1], 0.75), tri[1]]
	for i in 4:
		_hull_bands(right_top[i], right_top[i + 1], right_bot[i], right_bot[i + 1], center_ref)

	_hull_bands(hip[4], hip[5], tri[1], tri[2], center_ref)

	var left_top := [hip[5], hip[6], hip[7], hip[8], hip[0]]
	var left_bot := [tri[2], tri[1].lerp(tri[2], 0.25), tri[1].lerp(tri[2], 0.5), tri[1].lerp(tri[2], 0.75), tri[0]]
	for i in 4:
		_hull_bands(left_top[i], left_top[i + 1], left_bot[i], left_bot[i + 1], center_ref)

	# Chrome beltline along the shoulder: a long catch-light that defines the
	# widest part of the hull in near-silhouette.
	var belt_a := _to3(_scale_poly(DECK_PLAN, 1.006), -0.858)
	var belt_b := _to3(_scale_poly(DECK_PLAN, 1.006), -0.890)
	for i in range(0, 8):
		_quad_ref("chrome", belt_a[i], belt_a[i + 1], belt_b[i + 1], belt_b[i], center_ref)
	_quad_ref("chrome", belt_a[8], belt_a[0], belt_b[0], belt_b[8], center_ref)

	# Chrome crease blade down the prow and the rear shoulder.
	_beam("chrome", Vector3(0.0, Y_HIP + 0.01, -3.02), Vector3(0.0, Y_BOTTOM - 0.01, -1.97), 0.016, 0.011, Vector3.UP)
	for side in _sides:
		_beam("chrome", Vector3(side * 1.55, Y_HIP - 0.02, 2.55), Vector3(side * 1.20, Y_BOTTOM + 0.02, 1.96), 0.016, 0.011, Vector3.UP)

	# Side skirt blade + light line, derived from the lower facets.
	for side in _sides:
		var arc_top: Array = right_top if side < 0.0 else left_top
		var arc_bot: Array = right_bot if side < 0.0 else left_bot
		var samples := 9
		var path_hi := []
		var path_lo := []
		for k in samples:
			var t := lerpf(0.30, 3.72, float(k) / float(samples - 1))
			var i := int(floor(t))
			var f := t - float(i)
			i = clampi(i, 0, 3)
			var s := 0.62
			var p := _arc_point(arc_top, arc_bot, float(i) + f, s)
			var n := _arc_normal(arc_top, arc_bot, float(i) + f, s)
			path_hi.append(p + n * 0.005 + Vector3(0.0, 0.006, 0.0))
			path_lo.append(p + n * 0.005 - Vector3(0.0, 0.006, 0.0))
		_line_strip("sidelight", path_hi, path_lo, _avg_normal(path_hi, path_lo), 0.0, 1.0)

	# Rear tail lip: a thin chrome blade on the boat-tail panel.
	_beam("chrome", Vector3(-1.02, -0.905, 2.82), Vector3(1.02, -0.905, 2.82), 0.030, 0.050, Vector3.UP)


## Two-tone lower coachwork: paint shoulder, chrome character line, machined
## lower blade. The crease follows the ruled facets so the wedge reads even in
## near-silhouette lighting.
func _hull_bands(top0: Vector3, top1: Vector3, bot0: Vector3, bot1: Vector3, ref: Vector3) -> void:
	var a1 := top0.lerp(bot0, 0.40)
	var a2 := top1.lerp(bot1, 0.40)
	var b1 := top0.lerp(bot0, 0.445)
	var b2 := top1.lerp(bot1, 0.445)
	_quad_ref("paint", top0, top1, a2, a1, ref)
	_quad_ref("chrome", a1, a2, b2, b1, ref)
	_quad_ref("paint_lower", b1, b2, bot1, bot0, ref)


func _arc_point(arc_top: Array, arc_bot: Array, i: float, s: float) -> Vector3:
	var i0 := clampi(int(floor(i)), 0, arc_top.size() - 2)
	var f := clampf(i - float(i0), 0.0, 1.0)
	var a: Vector3 = (arc_top[i0] as Vector3).lerp(arc_bot[i0], s)
	var b: Vector3 = (arc_top[i0 + 1] as Vector3).lerp(arc_bot[i0 + 1], s)
	return a.lerp(b, f)


func _arc_normal(arc_top: Array, arc_bot: Array, i: float, s: float) -> Vector3:
	var p := _arc_point(arc_top, arc_bot, i, s)
	var p_i := _arc_point(arc_top, arc_bot, i + 0.02, s)
	var p_s := _arc_point(arc_top, arc_bot, i, s + 0.02)
	var n := (p_i - p).cross(p_s - p)
	if n.length_squared() < 1e-12:
		return Vector3.UP
	n = n.normalized()
	# The hull facets face away from the car centre line.
	if n.dot(p - Vector3(0.0, -0.9, 0.2)) < 0.0:
		n = -n
	return n


func _avg_normal(a: Array, b: Array) -> Vector3:
	var n := Vector3.ZERO
	for i in a.size():
		n += (a[i] - (a[i] + b[i]) * 0.5)
	n = n.normalized()
	return Vector3.UP if n.length_squared() < 0.1 else n


# ------------------------------------------------------------------ underside

func _underside() -> void:
	_build_ring_path()
	var center_ref := Vector3(0.0, -1.2, 0.2)

	# Bottom plate, inset to the ring's inner edge.
	var inner := []
	for i in _ring_path.size():
		var p: Vector2 = _ring_path[i]
		var n: Vector2 = _ring_normals[i]
		inner.append(Vector3(p.x - n.x * (RING_HALF_WIDTH + 0.012), Y_BOTTOM, p.y - n.y * (RING_HALF_WIDTH + 0.012)))
	_fan("under", inner, Vector3.DOWN, Y_BOTTOM)

	# Continuous annular nozzle duct: outer wall, lower lip, glowing mouth,
	# inner wall. The mouth band faces down, so the triangle reads as a solid
	# ribbon of plasma from below instead of three points.
	var outer_top := []
	var outer_lip := []
	var inner_lip := []
	var inner_top := []
	var mouth_outer := []
	var mouth_inner := []
	for i in _ring_path.size():
		var p: Vector2 = _ring_path[i]
		var n: Vector2 = _ring_normals[i]
		outer_top.append(Vector3(p.x + n.x * RING_HALF_WIDTH, Y_RING_TOP, p.y + n.y * RING_HALF_WIDTH))
		outer_lip.append(Vector3(p.x + n.x * (RING_HALF_WIDTH + 0.012), Y_MOUTH + 0.012, p.y + n.y * (RING_HALF_WIDTH + 0.012)))
		inner_lip.append(Vector3(p.x - n.x * (RING_HALF_WIDTH + 0.012), Y_MOUTH + 0.012, p.y - n.y * (RING_HALF_WIDTH + 0.012)))
		inner_top.append(Vector3(p.x - n.x * RING_HALF_WIDTH, Y_RING_TOP + 0.02, p.y - n.y * RING_HALF_WIDTH))
		mouth_outer.append(Vector3(p.x + n.x * RING_HALF_WIDTH, Y_MOUTH, p.y + n.y * RING_HALF_WIDTH))
		mouth_inner.append(Vector3(p.x - n.x * RING_HALF_WIDTH, Y_MOUTH, p.y - n.y * RING_HALF_WIDTH))

	_strip("chrome", outer_top, outer_lip, center_ref)
	_strip("chrome", outer_lip, inner_lip, center_ref)
	_strip("throat", inner_lip, inner_top, center_ref, 0.0, 1.0)
	# Mouth band, explicitly wound downward.
	var count: int = _ring_path.size()
	for i in count:
		var j: int = (i + 1) % count
		var u0 := float(i) / float(count)
		var u1 := float(i + 1) / float(count)
		_quad("throat", mouth_outer[i], mouth_outer[j], mouth_inner[j], mouth_inner[i],
			Vector3.DOWN, Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.0), Vector2(u0, 0.0))

	# Keel spine: the lowest, sharpest line of the flattened tetrahedron.
	var keel_a := Vector3(0.0, Y_BOTTOM, -1.30)
	var keel_b := Vector3(0.0, Y_KEEL, 0.15)
	var keel_c := Vector3(0.0, Y_BOTTOM, 1.48)
	var keel_l := Vector3(-0.24, Y_BOTTOM, 0.15)
	var keel_r := Vector3(0.24, Y_BOTTOM, 0.15)
	_tri("chrome", keel_a, keel_b, keel_l, Vector3(-0.55, -0.72, 0.0))
	_tri("chrome", keel_a, keel_r, keel_b, Vector3(0.55, -0.72, 0.0))
	_tri("chrome", keel_b, keel_c, keel_l, Vector3(-0.45, -0.85, 0.25))
	_tri("chrome", keel_b, keel_r, keel_c, Vector3(0.45, -0.85, 0.25))
	_tri("under", keel_a, keel_l, keel_r, Vector3.DOWN)
	_tri("under", keel_c, keel_r, keel_l, Vector3.DOWN)

	# Two recessed hover intakes either side of the keel.
	for side in _sides:
		var x := side * 0.58
		_box("under", Vector3(x, Y_BOTTOM + 0.002, 0.25), Vector3(0.24, 0.006, 0.42))
		for k in 4:
			_beam("chrome", Vector3(x - 0.20, Y_BOTTOM - 0.004, -0.12 + k * 0.22),
				Vector3(x + 0.20, Y_BOTTOM - 0.004, -0.12 + k * 0.22), 0.018, 0.012, Vector3.UP)

	# Nozzle heat-sink ribs on the outer duct wall.
	var ribs := 26
	for k in ribs:
		var idx := int(float(k) / float(ribs) * float(count))
		var p2: Vector2 = _ring_path[idx]
		var n2: Vector2 = _ring_normals[idx]
		var p3 := Vector3(p2.x + n2.x * (RING_HALF_WIDTH + 0.018), Y_MOUTH + 0.055, p2.y + n2.y * (RING_HALF_WIDTH + 0.018))
		var tangent := Vector3(-n2.y, 0.0, n2.x)
		var basis := Basis(tangent.normalized(), Vector3.UP, Vector3(n2.x, 0.0, n2.y).normalized())
		_box("chrome", p3, Vector3(0.012, 0.026, 0.016), basis)


func _build_ring_path() -> void:
	var raw := []
	# Rounded triangle centreline.
	var r := 0.22
	for i in 3:
		var p: Vector2 = BOTTOM_TRI[i]
		var prev: Vector2 = BOTTOM_TRI[(i + 2) % 3]
		var next: Vector2 = BOTTOM_TRI[(i + 1) % 3]
		var din := (p - prev).normalized()
		var dout := (next - p).normalized()
		var start := p - din * r
		var end := p + dout * r
		for k in 5:
			var t := float(k) / 4.0
			var q := start.lerp(p, t).lerp(p.lerp(end, t), t)
			raw.append(q)
		raw.append(end)
	# Resample to a fixed number of equally spaced points.
	var lens := []
	var total := 0.0
	for i in raw.size():
		var a: Vector2 = raw[i]
		var b: Vector2 = raw[(i + 1) % raw.size()]
		var d := a.distance_to(b)
		lens.append(d)
		total += d
	_ring_path = []
	var step := total / float(RING_SEGMENTS)
	var acc := 0.0
	var seg := 0
	for k in RING_SEGMENTS:
		var target := float(k) * step
		while seg < raw.size() - 1 and acc + lens[seg] < target:
			acc += lens[seg]
			seg += 1
		var t: float = 0.0 if lens[seg] < 1e-6 else (target - acc) / lens[seg]
		_ring_path.append((raw[seg] as Vector2).lerp(raw[(seg + 1) % raw.size()], t))
	_ring_normals = []
	for i in RING_SEGMENTS:
		var a: Vector2 = _ring_path[i]
		var b: Vector2 = _ring_path[(i + 1) % RING_SEGMENTS]
		var t := (b - a).normalized()
		_ring_normals.append(Vector2(t.y, -t.x))


# ------------------------------------------------------------------ lights

func _lights() -> void:
	# Headlight pods on the prow facets.
	var hip := _to3(_scale_poly(DECK_PLAN, 1.000), Y_HIP)
	var tri := _to3(BOTTOM_TRI, Y_BOTTOM)
	var right_top := [hip[0], hip[1], hip[2], hip[3], hip[4]]
	var right_bot := [tri[0], tri[0].lerp(tri[1], 0.25), tri[0].lerp(tri[1], 0.5), tri[0].lerp(tri[1], 0.75), tri[1]]
	var left_top := [hip[5], hip[6], hip[7], hip[8], hip[0]]
	var left_bot := [tri[2], tri[1].lerp(tri[2], 0.25), tri[1].lerp(tri[2], 0.5), tri[1].lerp(tri[2], 0.75), tri[0]]

	for side in _sides:
		var arc_top: Array = right_top if side < 0.0 else left_top
		var arc_bot: Array = right_bot if side < 0.0 else left_bot
		var i := 0.62
		var s := 0.16
		var p := _arc_point(arc_top, arc_bot, i, s)
		var n := _arc_normal(arc_top, arc_bot, i, s)
		var d_i := _arc_point(arc_top, arc_bot, i + 0.03, s) - p
		var xax := (d_i - n * d_i.dot(n)).normalized()
		var yax := n.cross(xax)
		if yax.y < 0.0:
			yax = -yax
			xax = -xax
		var basis := Basis(xax, yax, n)
		_box("chrome", p + n * 0.012 + yax * 0.020, Vector3(0.275, 0.062, 0.026), basis)
		_box("headlight", p + n * 0.037 + yax * 0.020, Vector3(0.245, 0.040, 0.014), basis)
		# A thin DRL signature tucked under the main lamp.
		_box("headlight", p + n * 0.026 - yax * 0.062, Vector3(0.215, 0.012, 0.010), basis)

	# Centre nose blade + emblem.
	var nose_ref := Vector3(0.0, -0.62, -2.92)
	var nose_n := Vector3(0.0, 0.44, -0.90).normalized()
	var nose_basis := Basis(Vector3.RIGHT, nose_n.cross(Vector3.RIGHT).normalized(), nose_n)
	_box("chrome", nose_ref, Vector3(0.078, 0.050, 0.014), nose_basis)
	_box("headlight", nose_ref - nose_n * 0.008 + Vector3(0.0, 0.0, 0.0), Vector3(0.052, 0.010, 0.006), nose_basis)

	# Full-width rear light blade.
	var rear_basis := Basis(Vector3.RIGHT, Vector3.UP, Vector3(0.0, 0.10, 1.0).normalized())
	_box("taillight", Vector3(0.0, -0.735, 3.285), Vector3(0.92, 0.030, 0.012), rear_basis, true)
	_box("chrome", Vector3(0.0, -0.780, 3.270), Vector3(0.98, 0.016, 0.014), rear_basis, true)
	for side in _sides:
		_box("taillight", Vector3(side * 0.735, -0.700, 3.245), Vector3(0.022, 0.075, 0.010), rear_basis, true)

	# Door sill light line, just under the chrome window sill.
	var sill_a := _to3(_scale_poly(DECK_PLAN, 0.940), Y_GLASS_SILL - 0.018)
	var sill_b := _to3(_scale_poly(DECK_PLAN, 0.940), Y_GLASS_SILL - 0.034)
	_strip("sidelight", sill_a, sill_b, Vector3(0.0, -0.5, 0.2), 0.0, 1.0)


# ------------------------------------------------------------------ interior

func _interior() -> void:
	var floor_poly := _to3(_scale_poly(DECK_PLAN, 0.800), -0.600)
	_fan("interior_floor", floor_poly, Vector3.UP, -0.600)

	# Sills and centre console frame the two seats.
	for side in _sides:
		_box("interior", Vector3(side * 1.02, -0.585, 0.55), Vector3(0.10, 0.030, 1.22))
		_box("chrome", Vector3(side * 1.06, -0.612, 0.55), Vector3(0.012, 0.012, 1.08))
	_box("interior", Vector3(0.0, -0.585, 0.05), Vector3(0.075, 0.028, 0.82))

	# Seats: two low carbon-leather buckets (driver offset to the left).
	for side in _sides:
		var x := side * 0.47
		_box("interior", Vector3(x, -0.555, 0.62), Vector3(0.235, 0.055, 0.250))
		var back_basis := Basis(Vector3.RIGHT, Vector3.UP, Vector3(0.0, 0.0, 1.0))
		_box("interior", Vector3(x, -0.470, 0.845), Vector3(0.225, 0.160, 0.050), back_basis)
		_box("interior", Vector3(x, -0.360, 0.905), Vector3(0.140, 0.055, 0.038), back_basis)
		# Emissive piping along the seat bolster.
		_box("cabin_light", Vector3(x - 0.235, -0.555, 0.62), Vector3(0.006, 0.028, 0.235))
		_box("cabin_light", Vector3(x + 0.235, -0.555, 0.62), Vector3(0.006, 0.028, 0.235))

	# Dash + screen + yoke.
	_box("interior", Vector3(0.0, -0.500, -1.03), Vector3(0.72, 0.075, 0.13))
	_box("screen", Vector3(-0.25, -0.470, -0.985), Vector3(0.24, 0.042, 0.008))
	_box("screen", Vector3(0.30, -0.475, -0.985), Vector3(0.13, 0.030, 0.008))
	var yoke_basis := Basis(Vector3.RIGHT, Vector3.UP, Vector3(0.0, 0.22, -1.0).normalized())
	_box("interior", Vector3(-0.47, -0.455, -0.780), Vector3(0.165, 0.022, 0.085), yoke_basis)
	_box("cabin_light", Vector3(-0.47, -0.440, -0.780), Vector3(0.120, 0.006, 0.008), yoke_basis)

	# Rear parcel shelf / bench hint.
	_box("interior", Vector3(0.0, -0.560, 1.65), Vector3(0.84, 0.038, 0.36))
	_box("cabin_light", Vector3(0.0, -0.548, 1.60), Vector3(0.70, 0.008, 0.012))


# ------------------------------------------------------------------ details

func _details() -> void:
	_rear_vents()
	_mirror_pods()
	_handles()
	_diffuser()


func _rear_vents() -> void:
	# Louvered rear-quarter intakes, one set per side.
	for side in _sides:
		var x := side * 1.52
		for k in 4:
			var z := 1.30 + float(k) * 0.16
			var y := -0.98 - float(k) * 0.015
			var basis := Basis(Vector3(0.0, 0.0, 1.0), Vector3(0.22 * side, 0.975, 0.0).normalized(), Vector3(side, 0.0, 0.0))
			_box("chrome", Vector3(x, y, z), Vector3(0.028, 0.075, 0.012), basis)


func _mirror_pods() -> void:
	for side in _sides:
		var base := Vector3(side * 1.51, -0.410, -0.64)
		_beam("chrome", Vector3(side * 1.40, -0.430, -0.66), base, 0.024, 0.018, Vector3.UP)
		var pod := base + Vector3(side * 0.075, 0.012, -0.055)
		_box("chrome", pod, Vector3(0.090, 0.038, 0.048))
		_box("glass", pod + Vector3(side * 0.082, 0.0, 0.0), Vector3(0.010, 0.030, 0.040))


func _handles() -> void:
	for side in _sides:
		var x := side * 1.665
		_box("chrome", Vector3(x, -0.735, 0.45), Vector3(0.014, 0.012, 0.135))


func _under_grilles() -> void:
	for side in _sides:
		var x := side * 0.58
		_box("under", Vector3(x, Y_BOTTOM + 0.002, 0.25), Vector3(0.24, 0.006, 0.42))
		for k in 4:
			_beam("chrome", Vector3(x - 0.20, Y_BOTTOM - 0.004, -0.12 + k * 0.22),
				Vector3(x + 0.20, Y_BOTTOM - 0.004, -0.12 + k * 0.22), 0.018, 0.012, Vector3.UP)


func _diffuser() -> void:
	for k in 5:
		var x := -0.72 + float(k) * 0.36
		_box("chrome", Vector3(x, -1.690, 1.72), Vector3(0.014, 0.090, 0.20))
	_box("under", Vector3(0.0, -1.700, 1.66), Vector3(0.86, 0.010, 0.10))


func _bolts() -> void:
	# Small machined fasteners along the hip shoulder.
	for side in _sides:
		for k in 5:
			var z := -1.2 + float(k) * 0.85
			var x := side * (1.66 - absf(z) * 0.02)
			_box("chrome", Vector3(x, -0.866, z), Vector3(0.012, 0.012, 0.012))


# ------------------------------------------------------------------ flames

func _flame_shell(out: Dictionary, mat: String, half_start: float, half_end: float,
		inner_end: float, length: float, inward: float) -> void:
	var seg: int = _ring_path.size()
	var rows := 4
	var outer_walls := []
	var inner_walls := []
	for row in rows:
		var v := float(row) / float(rows - 1)
		var y := -length * pow(v, 0.92)
		var half := lerpf(half_start, half_end, pow(v, 1.25))
		var in_half := lerpf(half_start * 0.82, inner_end, pow(v, 0.9)) - inward * v * 0.0
		var o_pts := []
		var i_pts := []
		for i in seg:
			var p: Vector2 = _ring_path[i]
			var n: Vector2 = _ring_normals[i]
			o_pts.append(Vector3(p.x + n.x * half, y, p.y + n.y * half))
			i_pts.append(Vector3(p.x - n.x * absf(in_half), y, p.y - n.y * absf(in_half)))
		outer_walls.append(o_pts)
		inner_walls.append(i_pts)

	var bkt := _bucket(mat)
	for row in rows - 1:
		for i in seg:
			var j := (i + 1) % seg
			var u0 := float(i) / float(seg)
			var u1 := float(i + 1) / float(seg)
			var v0 := float(row) / float(rows - 1)
			var v1 := float(row + 1) / float(rows - 1)
			# Outer wall (faces out), inner wall (faces in).
			var o0: Vector3 = outer_walls[row][i]
			var o1: Vector3 = outer_walls[row][j]
			var o2: Vector3 = outer_walls[row + 1][j]
			var o3: Vector3 = outer_walls[row + 1][i]
			var nrm_o := (o1 - o0).cross(o2 - o0).normalized()
			_quad(mat, o0, o1, o2, o3, nrm_o,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
			var i0: Vector3 = inner_walls[row][i]
			var i1: Vector3 = inner_walls[row][j]
			var i2: Vector3 = inner_walls[row + 1][j]
			var i3: Vector3 = inner_walls[row + 1][i]
			var nrm_i := (i1 - i0).cross(i2 - i0).normalized()
			_quad(mat, i0, i1, i2, i3, nrm_i,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
	# Tip cap connects the two walls at the very end.
	for i in seg:
		var j := (i + 1) % seg
		var u0 := float(i) / float(seg)
		var u1 := float(i + 1) / float(seg)
		_quad(mat, inner_walls[rows - 1][i], inner_walls[rows - 1][j],
			outer_walls[rows - 1][j], outer_walls[rows - 1][i], Vector3.DOWN,
			Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 1.0), Vector2(u0, 1.0))


# ------------------------------------------------------------------ commit

func commit(buckets: Dictionary) -> Dictionary:
	var out := {}
	for mat in buckets.keys():
		var b: Dictionary = buckets[mat]
		if b.v.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b.v
		arrays[Mesh.ARRAY_NORMAL] = b.n
		arrays[Mesh.ARRAY_TEX_UV] = b.uv
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out[mat] = mesh
	return out


func triangle_count(buckets: Dictionary) -> int:
	var total := 0
	for mat in buckets.keys():
		total += (buckets[mat].v.size() / 3)
	return total


func body_buckets() -> Dictionary:
	return _body


func detail_buckets() -> Dictionary:
	return _detail
