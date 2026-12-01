extends RefCounted
## Lower-city procedural mesh kit (batched).
##
## Geometry is authored in METRES around a local origin (0,0,0 = lot centre,
## ground level).  `commit(origin)` returns one ArrayMesh per material key in
## metres and a translation-only xf.  city_merge applies the xf, subtracts the
## chunk origin and converts metres -> world units (U = 1/0.547), exactly in the
## shape requested by lower_archetypes.build_lot():
##
##     {"mesh": ArrayMesh, "xf": Transform3D, "mat": "facade_a"}
##
## Vertex channels: VERTEX / NORMAL / TEX_UV (metres) / COLOR (linear tint) /
## INDEX.  The city shader reads UV2.x for the material family; the streamer
## supplies it at merge time, so meshes here stay family-agnostic.
##
## The hot path (box / cylinder / tube / rail) appends vertices inline instead
## of calling one helper per vertex.  This is worth ~4x on GDScript and keeps a
## 12-16k triangle building under the streaming governor's budget.

const Kit = preload("../city_kit.gd")
const TAU_LOCAL := TAU


class Bucket:
	var p := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()

	func verts() -> int:
		return p.size()


var buckets: Dictionary = {}
var key := "facade_a"
var tint := Color(0.52, 0.48, 0.42)
var _col := Color(0.52, 0.48, 0.42)
var _cur: Bucket
var tris := 0
var limit := 25000
var uv_scale := 1.0
var rng := RandomNumberGenerator.new()
var seed_value := 1
var _jit := 1.0
var _grime := 0.20


func _init(s: int = 1, tri_limit: int = 25000) -> void:
	seed_value = s
	rng.seed = s
	limit = tri_limit
	_cur = Bucket.new()
	buckets["facade_a"] = _cur


# ------------------------------------------------------------------ state ----

func use(k: String, col: Color) -> RefCounted:
	key = k
	tint = col
	_jit = 1.0 + rng.randf_range(-0.035, 0.035)
	_col = Color(col.r * _jit, col.g * _jit, col.b * _jit, col.a)
	var b = buckets.get(k)
	if b == null:
		b = Bucket.new()
		buckets[k] = b
	_cur = b
	return self


func shade(f: float) -> RefCounted:
	_jit = f
	_col = Color(tint.r * f, tint.g * f, tint.b * f, tint.a)
	return self


func set_uv_scale(s: float) -> RefCounted:
	uv_scale = s
	return self


func set_grime(g: float) -> RefCounted:
	_grime = g
	return self


func budget_ok(extra: int) -> bool:
	return tris + extra <= limit


func count() -> int:
	return tris


func count_of(k: String) -> int:
	if not buckets.has(k):
		return 0
	return buckets[k].idx.size() / 3


# --------------------------------------------------------------- low level --

## Generic quad, explicit metre UVs.  `n` must be unit length.
func _quad_ex(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		u0: Vector2, u1: Vector2, u2: Vector2, u3: Vector2) -> void:
	# Godot front faces are clockwise; flip any CW/CCW mismatch once per quad.
	if (p1 - p0).cross(p2 - p0).dot(n) < 0.0:
		var tp := p1
		p1 = p3
		p3 = tp
		var tu := u1
		u1 = u3
		u3 = tu
	var b := _cur
	var base := b.p.size()
	b.p.append(p0); b.p.append(p1); b.p.append(p2); b.p.append(p3)
	b.n.append(n); b.n.append(n); b.n.append(n); b.n.append(n)
	b.uv.append(u0 * uv_scale); b.uv.append(u1 * uv_scale)
	b.uv.append(u2 * uv_scale); b.uv.append(u3 * uv_scale)
	b.c.append(_col); b.c.append(_col); b.c.append(_col); b.c.append(_col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	b.idx.append(base); b.idx.append(base + 3); b.idx.append(base + 2)
	tris += 2


## Generic quad with surface-gradient UVs (vertical faces get (u,y), horizontal
## faces get (x,z)).  `n` may be non-unit; it is normalised once here.
func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n_hint: Vector3) -> void:
	var n := n_hint.normalized()
	if n.y > 0.7 or n.y < -0.7:
		_quad_ex(p0, p1, p2, p3, n,
			Vector2(p0.x, p0.z), Vector2(p1.x, p1.z),
			Vector2(p2.x, p2.z), Vector2(p3.x, p3.z))
		return
	var t := Vector3(n.z, 0.0, -n.x).normalized()
	_quad_ex(p0, p1, p2, p3, n,
		Vector2(p0.dot(t), p0.y), Vector2(p1.dot(t), p1.y),
		Vector2(p2.dot(t), p2.y), Vector2(p3.dot(t), p3.y))


func _tri_ex(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2) -> void:
	if (p1 - p0).cross(p2 - p0).dot(n) < 0.0:
		var tp := p1
		p1 = p2
		p2 = tp
		var tu := uv1
		uv1 = uv2
		uv2 = tu
	var b := _cur
	var base := b.p.size()
	b.p.append(p0); b.p.append(p1); b.p.append(p2)
	b.n.append(n); b.n.append(n); b.n.append(n)
	b.uv.append(uv0 * uv_scale); b.uv.append(uv1 * uv_scale); b.uv.append(uv2 * uv_scale)
	b.c.append(_col); b.c.append(_col); b.c.append(_col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	tris += 1


## Quad with a normal hint; accepts any cyclic order and fixes winding.
func quad_n(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	_quad(p0, p1, p2, p3, n.normalized())


func quad_uv(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2) -> void:
	_quad_ex(p0, p1, p2, p3, n.normalized(), uv0, uv1, uv2, uv3)



## Fast axis-aligned quad for the six faces of a box.  Winding is supplied by
## the caller (already outward); no cross product is spent here.
func _face6(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		plane: int) -> void:
	var b := _cur
	var base := b.p.size()
	b.p.append(p0); b.p.append(p1); b.p.append(p2); b.p.append(p3)
	b.n.append(n); b.n.append(n); b.n.append(n); b.n.append(n)
	if plane == 0:
		b.uv.append(Vector2(p0.z, p0.y)); b.uv.append(Vector2(p1.z, p1.y))
		b.uv.append(Vector2(p2.z, p2.y)); b.uv.append(Vector2(p3.z, p3.y))
	elif plane == 1:
		b.uv.append(Vector2(p0.x, p0.z)); b.uv.append(Vector2(p1.x, p1.z))
		b.uv.append(Vector2(p2.x, p2.z)); b.uv.append(Vector2(p3.x, p3.z))
	else:
		b.uv.append(Vector2(p0.x, p0.y)); b.uv.append(Vector2(p1.x, p1.y))
		b.uv.append(Vector2(p2.x, p2.y)); b.uv.append(Vector2(p3.x, p3.y))
	var cc := _col
	b.c.append(cc); b.c.append(cc); b.c.append(cc); b.c.append(cc)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	b.idx.append(base); b.idx.append(base + 3); b.idx.append(base + 2)
	tris += 2


# ------------------------------------------------------------------ boxes ---

func box(center: Vector3, size: Vector3) -> void:
	var x0 := center.x - size.x * 0.5
	var x1 := center.x + size.x * 0.5
	var y0 := center.y - size.y * 0.5
	var y1 := center.y + size.y * 0.5
	var z0 := center.z - size.z * 0.5
	var z1 := center.z + size.z * 0.5
	# winding is pre-ordered outward for each face
	_face6(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT, 0)
	_face6(Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3.RIGHT, 0)
	_face6(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP, 1)
	_face6(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, 1)
	_face6(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK, 2)
	_face6(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3.FORWARD, 2)


func boxb(base: Vector3, size: Vector3) -> void:
	box(base + Vector3(0, size.y * 0.5, 0), size)


## Chamfered box: 6 inset faces + 12 edge strips + 8 corner triangles = 44 tris.
func bevel_box(center: Vector3, size: Vector3, bevel: float = 0.10) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var b := clampf(bevel, 0.001, minf(hx, minf(hy, hz)) * 0.45)
	var x0 := center.x - hx
	var x1 := center.x + hx
	var y0 := center.y - hy
	var y1 := center.y + hy
	var z0 := center.z - hz
	var z1 := center.z + hz
	_face6(Vector3(x0, y0 + b, z0 + b), Vector3(x0, y0 + b, z1 - b), Vector3(x0, y1 - b, z1 - b), Vector3(x0, y1 - b, z0 + b), Vector3.LEFT, 0)
	_face6(Vector3(x1, y0 + b, z1 - b), Vector3(x1, y0 + b, z0 + b), Vector3(x1, y1 - b, z0 + b), Vector3(x1, y1 - b, z1 - b), Vector3.RIGHT, 0)
	_face6(Vector3(x0 + b, y1, z1 - b), Vector3(x1 - b, y1, z1 - b), Vector3(x1 - b, y1, z0 + b), Vector3(x0 + b, y1, z0 + b), Vector3.UP, 1)
	_face6(Vector3(x0 + b, y0, z0 + b), Vector3(x1 - b, y0, z0 + b), Vector3(x1 - b, y0, z1 - b), Vector3(x0 + b, y0, z1 - b), Vector3.DOWN, 1)
	_face6(Vector3(x0 + b, y0 + b, z1), Vector3(x1 - b, y0 + b, z1), Vector3(x1 - b, y1 - b, z1), Vector3(x0 + b, y1 - b, z1), Vector3.BACK, 2)
	_face6(Vector3(x1 - b, y0 + b, z0), Vector3(x0 + b, y0 + b, z0), Vector3(x0 + b, y1 - b, z0), Vector3(x1 - b, y1 - b, z0), Vector3.FORWARD, 2)
	# 12 edge strips
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var xx := x1 if sx > 0.0 else x0
			var yy := y1 if sy > 0.0 else y0
			_quad(Vector3(xx, yy - sy * b, z0 + b), Vector3(xx, yy - sy * b, z1 - b),
				Vector3(xx - sx * b, yy, z1 - b), Vector3(xx - sx * b, yy, z0 + b),
				Vector3(sx, sy, 0.0))
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var yy2 := y1 if sy > 0.0 else y0
			var zz := z1 if sz > 0.0 else z0
			_quad(Vector3(x0, yy2, zz - sz * b), Vector3(x1, yy2, zz - sz * b),
				Vector3(x1, yy2 - sy * b, zz), Vector3(x0, yy2 - sy * b, zz),
				Vector3(0.0, sy, sz))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var xx2 := x1 if sx > 0.0 else x0
			var zz2 := z1 if sz > 0.0 else z0
			_quad(Vector3(xx2, y0, zz2 - sz * b), Vector3(xx2, y1, zz2 - sz * b),
				Vector3(xx2 - sx * b, y1, zz2), Vector3(xx2 - sx * b, y0, zz2),
				Vector3(sx, 0.0, sz))
	# 8 corner triangles
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var px := x1 if sx > 0.0 else x0
				var py := y1 if sy > 0.0 else y0
				var pz := z1 if sz > 0.0 else z0
				var n := Vector3(sx, sy, sz).normalized()
				var t := Vector3(n.z, 0.0, -n.x)
				if t.length_squared() < 1e-8:
					t = Vector3.RIGHT
				t = t.normalized()
				var pa := Vector3(px, py - sy * b, pz - sz * b)
				var pb := Vector3(px - sx * b, py, pz - sz * b)
				var pc := Vector3(px - sx * b, py - sy * b, pz)
				_tri_ex(pa, pb, pc, n, Vector2(pa.dot(t), pa.y),
					Vector2(pb.dot(t), pb.y), Vector2(pc.dot(t), pc.y))


func boxb_bevel(base: Vector3, size: Vector3, bevel: float = 0.08) -> void:
	bevel_box(base + Vector3(0, size.y * 0.5, 0), size, bevel)


# ------------------------------------------------------------ cylinders -----

func cyl(base: Vector3, radius: float, height: float, sides: int = 12,
		cap_top: bool = true, cap_bottom: bool = false) -> void:
	sides = maxi(3, sides)
	var top := base + Vector3(0, height, 0)
	for i in sides:
		var a0 := TAU_LOCAL * float(i) / float(sides)
		var a1 := TAU_LOCAL * float(i + 1) / float(sides)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p0 := base + d0 * radius
		var p1 := base + d1 * radius
		var p2 := top + d1 * radius
		var p3 := top + d0 * radius
		var n := (d0 + d1).normalized()
		var u0 := a0 * radius
		var u1 := a1 * radius
		_quad_ex(p0, p1, p2, p3, n,
			Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, height), Vector2(u0, height))
		if cap_top:
			_tri_ex(top, p3, p2, Vector3.UP,
				Vector2(top.x, top.z), Vector2(p3.x, p3.z), Vector2(p2.x, p2.z))
		if cap_bottom:
			_tri_ex(base, p1, p0, Vector3.DOWN,
				Vector2(base.x, base.z), Vector2(p1.x, p1.z), Vector2(p0.x, p0.z))


func tube(a: Vector3, b: Vector3, radius: float, sides: int = 8,
		cap: bool = false) -> void:
	var axis := b - a
	var l := axis.length()
	if l < 1e-5:
		return
	axis /= l
	var up := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var t1 := axis.cross(up).normalized()
	var t2 := axis.cross(t1).normalized()
	sides = maxi(3, sides)
	for i in sides:
		var a0 := TAU_LOCAL * float(i) / float(sides)
		var a1 := TAU_LOCAL * float(i + 1) / float(sides)
		var d0 := t1 * cos(a0) + t2 * sin(a0)
		var d1 := t1 * cos(a1) + t2 * sin(a1)
		var n := (d0 + d1).normalized()
		var u0 := a0 * radius
		var u1 := a1 * radius
		_quad_ex(a + d0 * radius, a + d1 * radius, b + d1 * radius, b + d0 * radius,
			n, Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, l), Vector2(u0, l))
	if cap:
		_tri_ex(a, a + t1 * radius, a + t2 * radius, -axis,
			Vector2(0, 0), Vector2(radius, 0), Vector2(0, radius))
		_tri_ex(b, b + t2 * radius, b + t1 * radius, axis,
			Vector2(0, 0), Vector2(radius, 0), Vector2(0, radius))


func disc(center: Vector3, n: Vector3, radius: float, sides: int = 12) -> void:
	var nn := n.normalized()
	var up := Vector3.UP if absf(nn.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var t1 := nn.cross(up).normalized()
	var t2 := nn.cross(t1).normalized()
	for i in sides:
		var a0 := TAU_LOCAL * float(i) / float(sides)
		var a1 := TAU_LOCAL * float(i + 1) / float(sides)
		var p0 := center + (t1 * cos(a0) + t2 * sin(a0)) * radius
		var p1 := center + (t1 * cos(a1) + t2 * sin(a1)) * radius
		_tri_ex(center, p0, p1, nn,
			Vector2(0, 0), Vector2(cos(a0), sin(a0)) * radius, Vector2(cos(a1), sin(a1)) * radius)


func sphere(center: Vector3, radius: float, rings: int = 4, seg: int = 8) -> void:
	for r in rings:
		var v0 := float(r) / float(rings)
		var v1 := float(r + 1) / float(rings)
		var y0 := cos(v0 * PI) * radius
		var y1 := cos(v1 * PI) * radius
		var rr0 := sin(v0 * PI) * radius
		var rr1 := sin(v1 * PI) * radius
		for i in seg:
			var a0 := TAU_LOCAL * float(i) / float(seg)
			var a1 := TAU_LOCAL * float(i + 1) / float(seg)
			var p00 := center + Vector3(cos(a0) * rr0, y0, sin(a0) * rr0)
			var p01 := center + Vector3(cos(a1) * rr0, y0, sin(a1) * rr0)
			var p10 := center + Vector3(cos(a0) * rr1, y1, sin(a0) * rr1)
			var p11 := center + Vector3(cos(a1) * rr1, y1, sin(a1) * rr1)
			var nn := (p00 - center + p11 - center).normalized()
			_quad(p00, p01, p11, p10, nn)


# --------------------------------------------------------------- prisms -----

## Extrude a CCW polygon in the XZ plane. Used for chamfered corner towers.
func prism(poly: PackedVector2Array, y0: float, y1: float,
		cap_top: bool = true, cap_bottom: bool = false) -> void:
	var n := poly.size()
	if n < 3:
		return
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var d := b - a
		if d.length_squared() < 1e-8:
			continue
		var nn := Vector3(d.y, 0.0, -d.x).normalized()
		_quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y),
			Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), nn)
	if cap_top or cap_bottom:
		var cxp := 0.0
		var czp := 0.0
		for p in poly:
			cxp += p.x
			czp += p.y
		cxp /= float(n)
		czp /= float(n)
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if cap_top:
				_tri_ex(Vector3(cxp, y1, czp), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y),
					Vector3.UP, Vector2(cxp, czp), Vector2(a.x, a.y), Vector2(b.x, b.y))
			if cap_bottom:
				_tri_ex(Vector3(cxp, y0, czp), Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y),
					Vector3.DOWN, Vector2(cxp, czp), Vector2(b.x, b.y), Vector2(a.x, a.y))


# ----------------------------------------------------------------- commit ---

func commit(origin_m: Vector3) -> Array:
	var parts: Array = []
	var keys := buckets.keys()
	keys.sort()
	for k in keys:
		var b: Bucket = buckets[k]
		if b.idx.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = b.p
		arr[Mesh.ARRAY_NORMAL] = b.n
		arr[Mesh.ARRAY_TEX_UV] = b.uv
		arr[Mesh.ARRAY_COLOR] = b.c
		arr[Mesh.ARRAY_INDEX] = b.idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		parts.append({
			"mesh": mesh,
			"xf": Transform3D(Basis(), origin_m),
			"mat": k,
		})
	return parts
