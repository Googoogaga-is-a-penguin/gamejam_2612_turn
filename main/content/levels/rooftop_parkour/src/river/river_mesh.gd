extends RefCounted
## Compact procedural mesh builder for the river module.
##
## Input units are METRES; commit() bakes them into Godot world units (1 u = 0.547 m)
## so the river lives at the same scale as the rest of the level.
##
## Per-vertex channels:
##   COLOR  : linear tint (multiplies the procedural albedo)
##   CUSTOM0: (material_id, seed, emissive_strength, style) as 4 bytes
##   UV     : surface coordinates in metres (projected per face, side-on surfaces keep
##            the horizontal axis + Y so pipes/strips tile along their length)
##
## Vertex layout matches the project's MB convention, which keeps one draw call for
## arbitrarily varied architecture.

const U := 1.0 / 0.547
const MAT_CONCRETE := 0
const MAT_STEEL := 1
const MAT_PAINT := 2
const MAT_RUST := 3
const MAT_NEON := 4
const MAT_GLASS := 5
const MAT_RUBBER := 6
const MAT_WOOD := 7
const MAT_ASPHALT := 8
const MAT_SCREEN := 9

class Buf:
	var P := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var UV := PackedVector2Array()
	var A := PackedByteArray()
	var I := PackedInt32Array()

var xf := Transform3D.IDENTITY
var _stack: Array[Transform3D] = []

var mat := MAT_CONCRETE
var tint := Color(1, 1, 1)
var seed := 0.5
var emis := 0.0
var style := 0.0
var uv_scale := 1.0
var flat := true

var _b := Buf.new()


# ------------------------------------------------------------------ state

func setm(m: int, t := Color(1, 1, 1), s := 0.5, e := 0.0, st := 0.0) -> RefCounted:
	mat = m
	tint = t
	seed = s
	emis = e
	style = st
	return self


func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t


func pop() -> void:
	if not _stack.is_empty():
		xf = _stack.pop_back()


func reset_xf() -> void:
	xf = Transform3D.IDENTITY
	_stack.clear()


func vcount() -> int:
	return _b.P.size()


func tri_count() -> int:
	return _b.I.size() / 3


func _uv_for(wp_local: Vector3, wn: Vector3) -> Vector2:
	if absf(wn.y) > 0.72:
		return Vector2(wp_local.x, wp_local.z) * uv_scale
	var t := Vector3(wn.z, 0.0, -wn.x)
	if t.length_squared() < 1e-12:
		t = Vector3.RIGHT
	t = t.normalized()
	return Vector2(wp_local.dot(t), wp_local.y) * uv_scale


func vert(p: Vector3, n: Vector3, uv := Vector2.INF) -> void:
	var wp: Vector3 = xf * p
	var wn := (xf.basis * n).normalized()
	if uv == Vector2.INF:
		uv = _uv_for(p, wn)
	_b.P.append(wp)
	_b.N.append(wn)
	_b.C.append(tint)
	_b.UV.append(uv)
	_b.A.append(mat & 0xFF)
	_b.A.append(clampi(int(seed * 255.0), 0, 255))
	_b.A.append(clampi(int(emis / 5.0 * 255.0), 0, 255))
	_b.A.append(clampi(int(style * 255.0), 0, 255))


func tri_n(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var i := vcount()
	vert(a, n)
	vert(b, n)
	vert(c, n)
	_b.I.append(i)
	_b.I.append(i + 2)
	_b.I.append(i + 1)


func tri(a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	var l := n.length()
	if l < 1e-10:
		return
	tri_n(a, b, c, n / l)


## Winding convention (same as the project MB): (b-a) x (d-a) is the outward normal.
func quad_n(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var i := vcount()
	vert(a, n)
	vert(b, n)
	vert(c, n)
	vert(d, n)
	_b.I.append(i)
	_b.I.append(i + 2)
	_b.I.append(i + 1)
	_b.I.append(i)
	_b.I.append(i + 3)
	_b.I.append(i + 2)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var n := (b - a).cross(d - a)
	var l := n.length()
	if l < 1e-10:
		return
	quad_n(a, b, c, d, n / l)


## Double-sided quad: guarantees a closed silhouette on thin procedural hulls even
## if a station's width crosses zero. Back-face culling keeps the extra copy free.
func quad_ds(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	quad(a, b, c, d)
	quad(a, d, c, b)


# ------------------------------------------------------------------ primitives

func box(center: Vector3, size: Vector3, top := true, bottom := true,
		px := true, nx := true, pz := true, nz := true) -> void:
	var h := size * 0.5
	var x0 := center.x - h.x
	var x1 := center.x + h.x
	var y0 := center.y - h.y
	var y1 := center.y + h.y
	var z0 := center.z - h.z
	var z1 := center.z + h.z
	if px:
		quad(Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x1, y0, z1))
	if nx:
		quad(Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(x0, y0, z0))
	if top:
		quad(Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0))
	if bottom:
		quad(Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1))
	if pz:
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1))
	if nz:
		quad(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0))


func obox(center: Vector3, size: Vector3, basis: Basis, top := true) -> void:
	var h := size * 0.5
	var c := [
		center + basis * Vector3(-h.x, -h.y, -h.z),
		center + basis * Vector3(h.x, -h.y, -h.z),
		center + basis * Vector3(h.x, -h.y, h.z),
		center + basis * Vector3(-h.x, -h.y, h.z),
		center + basis * Vector3(-h.x, h.y, -h.z),
		center + basis * Vector3(h.x, h.y, -h.z),
		center + basis * Vector3(h.x, h.y, h.z),
		center + basis * Vector3(-h.x, h.y, h.z),
	]
	quad(c[1], c[5], c[6], c[2])
	quad(c[3], c[7], c[4], c[0])
	if top:
		quad(c[4], c[7], c[6], c[5])
	quad(c[4], c[5], c[1], c[0])
	quad(c[3], c[2], c[6], c[7])
	quad(c[0], c[1], c[2], c[3])


func beam(a: Vector3, b: Vector3, w: float, h := -1.0) -> void:
	if h < 0.0:
		h = w
	var d := b - a
	var l := d.length()
	if l < 1e-5:
		return
	var n := d / l
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var t1 := n.cross(up).normalized()
	var t2 := n.cross(t1).normalized()
	obox((a + b) * 0.5, Vector3(w, h, l), Basis(t1, t2, n))


## Cylinder between two arbitrary points. Smooth-ish side normals.
func cyl(a: Vector3, b: Vector3, r: float, segs := 10, caps := true, r_b := -1.0) -> void:
	if r_b < 0.0:
		r_b = r
	var d := b - a
	var l := d.length()
	if l < 1e-5:
		return
	var axis := d / l
	var up := Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT
	var t1 := axis.cross(up).normalized()
	var t2 := axis.cross(t1).normalized()
	var ra := []
	for i in segs + 1:
		var ang := TAU * float(i) / float(segs)
		ra.append(t1 * cos(ang) + t2 * sin(ang))
	for i in segs:
		var n0: Vector3 = ra[i]
		var n1: Vector3 = ra[i + 1]
		quad(Vector3(a + Vector3(n0.x * r, n0.y * r, n0.z * r)),
			Vector3(a + Vector3(n0.x * r_b, n0.y * r_b, n0.z * r_b)),
			Vector3(b + Vector3(n0.x * r_b, n0.y * r_b, n0.z * r_b)),
			Vector3(b + Vector3(n0.x * r, n0.y * r, n0.z * r)))
	if caps:
		for i in segs:
			var n0: Vector3 = ra[i]
			var n1: Vector3 = ra[i + 1]
			tri_n(a, a + n1 * r, a + n0 * r, -axis)
			tri_n(b, b + n0 * r_b, b + n1 * r_b, axis)


## Polyline pipe with mitred rings.
func pipe(pts: Array, r: float, segs := 8) -> void:
	for k in pts.size() - 1:
		cyl(pts[k], pts[k + 1], r, segs, k == 0, r if k < pts.size() - 2 else r)


## Convex polygon (x,z) extruded from y0 to y1.
func extrude(poly: PackedVector2Array, y0: float, y1: float, cap_top := true, cap_bottom := false) -> void:
	if poly.size() < 3:
		return
	var p := poly
	var area := 0.0
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		area += a.x * b.y - b.x * a.y
	if area < 0.0:
		p.reverse()
	var n := p.size()
	for i in n:
		var a := p[i]
		var b := p[(i + 1) % n]
		if a.distance_to(b) < 1e-6:
			continue
		quad(Vector3(a.x, y0, a.y), Vector3(a.x, y1, a.y),
			Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y))
	if cap_top:
		for i in range(1, n - 1):
			tri(Vector3(p[0].x, y1, p[0].y), Vector3(p[i + 1].x, y1, p[i + 1].y),
				Vector3(p[i].x, y1, p[i].y))
	if cap_bottom:
		for i in range(1, n - 1):
			tri(Vector3(p[0].x, y0, p[0].y), Vector3(p[i].x, y0, p[i].y),
				Vector3(p[i + 1].x, y0, p[i + 1].y))


func sphere(center: Vector3, r: float, segs := 10, rings := 6, squash := 1.0) -> void:
	for j in rings:
		var v0 := float(j) / float(rings)
		var v1 := float(j + 1) / float(rings)
		for i in segs:
			var u0 := float(i) / float(segs)
			var u1 := float(i + 1) / float(segs)
			var p00 := _sph(center, r, u0, v0, squash)
			var p01 := _sph(center, r, u1, v0, squash)
			var p11 := _sph(center, r, u1, v1, squash)
			var p10 := _sph(center, r, u0, v1, squash)
			var n00 := (p00 - center) / r
			var n01 := (p01 - center) / r
			var n11 := (p11 - center) / r
			var n10 := (p10 - center) / r
			var idx := vcount()
			vert(p00, n00)
			vert(p01, n01)
			vert(p11, n11)
			vert(p10, n10)
			_b.I.append(idx)
			_b.I.append(idx + 2)
			_b.I.append(idx + 1)
			_b.I.append(idx)
			_b.I.append(idx + 3)
			_b.I.append(idx + 2)


func _sph(c: Vector3, r: float, u: float, v: float, squash: float) -> Vector3:
	var phi := u * TAU
	var theta := v * PI
	return c + Vector3(sin(theta) * cos(phi), cos(theta) * squash, sin(theta) * sin(phi)) * r


## Horizontal disc/ring facing up (or a normal).
func disc_y(center: Vector3, r: float, segs := 16, r_in := 0.0) -> void:
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		if r_in <= 0.0:
			tri_n(center, center + d1 * r, center + d0 * r, Vector3.UP)
		else:
			quad_n(center + d0 * r_in, center + d1 * r_in, center + d1 * r, center + d0 * r, Vector3.UP)


## Flat ribbon along a 3D polyline; widths are horizontal (metres).
func ribbon(pts: Array, half_width: float, y: float, side_normals := true) -> void:
	if pts.size() < 2:
		return
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		a.y = y
		b.y = y
		var d := b - a
		var l := d.length()
		if l < 1e-4:
			continue
		var t := d / l
		var side := Vector3(t.z, 0.0, -t.x)
		quad(a + side * half_width, b + side * half_width, b - side * half_width, a - side * half_width)


## Lofted boat hull. Profile points are (z, half_beam, keel_y, sheer_y, chine_frac, thick)
## sampled front (+Z) to back (-Z); the mesh is double-sided so thin hulls never vanish.
func loft(stations: Array) -> void:
	if stations.size() < 2:
		return
	for k in stations.size() - 1:
		var s0: Dictionary = stations[k]
		var s1: Dictionary = stations[k + 1]
		var z0: float = s0["z"]
		var z1: float = s1["z"]
		var b0: float = s0["b"]
		var b1: float = s1["b"]
		var k0: float = s0["k"]
		var k1: float = s1["k"]
		var d0: float = s0["d"]
		var d1: float = s1["d"]
		var c0: float = s0.get("c", 0.55)
		var c1: float = s1.get("c", 0.55)
		var ch0 := lerpf(k0, d0, c0)
		var ch1 := lerpf(k1, d1, c1)
		# deck (up), port side, starboard side, bottom V, transom handled by caller
		quad_n(Vector3(-b0, d0, z0), Vector3(b0, d0, z0), Vector3(b1, d1, z1), Vector3(-b1, d1, z1), Vector3.UP)
		quad_ds(Vector3(-b0, d0, z0), Vector3(-b1, d1, z1), Vector3(-b1, ch1, z1), Vector3(-b0, ch0, z0))
		quad_ds(Vector3(b0, d0, z0), Vector3(b0, ch0, z0), Vector3(b1, ch1, z1), Vector3(b1, d1, z1))
		quad_ds(Vector3(-b0, ch0, z0), Vector3(-b0, k0, z0), Vector3(-b1, k1, z1), Vector3(-b1, ch1, z1))
		quad_ds(Vector3(b0, ch0, z0), Vector3(b1, ch1, z1), Vector3(b1, k1, z1), Vector3(b0, k0, z0))
		quad_ds(Vector3(-b0, k0, z0), Vector3(0.0, k0 - 0.02, z0), Vector3(0.0, k1 - 0.02, z1), Vector3(-b1, k1, z1))
		quad_ds(Vector3(0.0, k0 - 0.02, z0), Vector3(b0, k0, z0), Vector3(b1, k1, z1), Vector3(0.0, k1 - 0.02, z1))


## Merge another builder's triangles into this one (applies the given transform in metres).
func merge(other: RefCounted, t := Transform3D.IDENTITY) -> void:
	if other == null:
		return
	var ob = other._b
	var base := vcount()
	for i in ob.P.size():
		_b.P.append(t * ob.P[i])
		_b.N.append((t.basis * ob.N[i]).normalized() if not t.basis.is_equal_approx(Basis.IDENTITY) else ob.N[i])
		_b.C.append(ob.C[i])
		_b.UV.append(ob.UV[i])
		_b.A.append(ob.A[i * 4])
		_b.A.append(ob.A[i * 4 + 1])
		_b.A.append(ob.A[i * 4 + 2])
		_b.A.append(ob.A[i * 4 + 3])
	for idx in ob.I:
		_b.I.append(base + idx)


# ------------------------------------------------------------------ commit

func is_empty() -> bool:
	return _b.P.is_empty()


func commit(material: Material, cast_shadow := false) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	if not _b.P.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		var P := PackedVector3Array()
		P.resize(_b.P.size())
		for i in _b.P.size():
			P[i] = _b.P[i] * U
		arr[Mesh.ARRAY_VERTEX] = P
		arr[Mesh.ARRAY_NORMAL] = _b.N
		arr[Mesh.ARRAY_COLOR] = _b.C
		arr[Mesh.ARRAY_TEX_UV] = _b.UV
		arr[Mesh.ARRAY_CUSTOM0] = _b.A
		arr[Mesh.ARRAY_INDEX] = _b.I
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
