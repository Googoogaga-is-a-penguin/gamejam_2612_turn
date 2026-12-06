extends RefCounted
## Upper-city procedural mesh kit (no class_name: preloaded by upper_archetypes).
##
## Authored in METRES around a lot-local origin (0,0,0 = lot centre at ground).
## `commit(origin_m)` returns one ArrayMesh per fixed material key, still in
## METRES; city_merge.gd bakes the transform, subtracts the chunk origin and
## converts to game units exactly once:
##
##     {"mesh": ArrayMesh, "xf": Transform3D, "mat": "facade_glass"}
##
## Vertex channels match the project's MB / lower-city convention:
##   VERTEX : local world-unit position
##   NORMAL : flat face normal
##   TEX_UV : surface coordinates in METRES, auto-projected per face
##   COLOR  : linear tint; alpha = emission multiplier (1 = plain surface)
##   INDEX  : triangle list
##
## All glass is opaque geometry; the surface shader supplies interior light.

const U := 1.0 / 0.547
const Kit := preload("res://rooftop_parkour/src/city/city_kit.gd")
const M_FACADE_A := "facade_a"
const M_FACADE_B := "facade_b"
const M_GLASS := "facade_glass"
const M_CONCRETE := "concrete"
const M_METAL := "metal"
const M_ROOF := "roof"
const M_NEON := "neon"
const M_FRAME := "billboard_frame"
const M_GROUND := "ground_wet"


class Bucket:
	var p := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()

	func verts() -> int:
		return p.size()


var buckets: Dictionary = {}
var micro_buckets: Dictionary = {}
var key := M_FACADE_A
var tint := Color(0.22, 0.24, 0.27)
var glow := 1.0
var tris := 0
var _layer := 0
var seed_value := 1
var rng := RandomNumberGenerator.new()

var xf := Transform3D.IDENTITY
var _xf_stack: Array[Transform3D] = []
var _identity := true

var _jit := 1.0
var _grime := 0.12
var _current: Bucket = null
var _base_col := Color(1, 1, 1, 1)

# Beams are batched into the current material bucket from a shared 24-vertex
# unit box.  This keeps one mesh per material (7 parts per building) while
# avoiding six quad_n calls per beam; city_merge then sees the same data it did
# before the optimisation.
static var _unit_verts: PackedVector3Array
static var _unit_norms: PackedVector3Array
static var _unit_uvs: PackedVector2Array
static var _unit_idx: PackedInt32Array
static var _unit_ready := false


func _init(s: int = 1) -> void:
	seed_value = s
	rng.seed = s


# ------------------------------------------------------------------ state

func set_layer(l: int) -> void:
	_layer = l
	_current = null


func get_layer() -> int:
	return _layer


func use(k: String, col: Color, glow_amt := 1.0) -> RefCounted:
	key = k
	tint = col
	glow = glow_amt
	_jit = 1.0 + rng.randf_range(-0.022, 0.022)
	_base_col = Color(col.r * _jit, col.g * _jit, col.b * _jit, glow)
	var bdict := micro_buckets if _layer == 1 else buckets
	if not bdict.has(k):
		bdict[k] = Bucket.new()
	_current = bdict[k]
	return self


func set_grime(g: float) -> RefCounted:
	_grime = g
	return self


func push(t: Transform3D) -> void:
	_xf_stack.append(xf)
	xf = xf * t
	_identity = false


func pop() -> void:
	if not _xf_stack.is_empty():
		xf = _xf_stack.pop_back()
		_identity = xf == Transform3D.IDENTITY


func count() -> int:
	return tris


func count_of(k: String) -> int:
	var n := 0
	if buckets.has(k):
		n += (buckets[k] as Bucket).idx.size() / 3
	if micro_buckets.has(k):
		n += (micro_buckets[k] as Bucket).idx.size() / 3
	return n


static func _ensure_unit() -> void:
	if _unit_ready:
		return
	var a: Array = Kit.box_arrays(Vector3.ONE)
	_unit_verts = a[Mesh.ARRAY_VERTEX]
	_unit_norms = a[Mesh.ARRAY_NORMAL]
	_unit_uvs = a[Mesh.ARRAY_TEX_UV]
	_unit_idx = a[Mesh.ARRAY_INDEX]
	_unit_ready = true


# ------------------------------------------------------------------ verts
# The emit functions append four/three vertices in one call.  They deliberately
# avoid per-vertex helper calls and colour maths: this path runs ~10k tris per
# near building and must stay inside the city-core 14 ms / 7k tri governor.

func _bucket() -> Bucket:
	if _current != null:
		return _current
	var bdict := micro_buckets if _layer == 1 else buckets
	if not bdict.has(key):
		bdict[key] = Bucket.new()
	_current = bdict[key]
	return _current


func _color_for(y: float) -> Color:
	if _grime <= 0.001 or y >= 6.0:
		return _base_col
	var g := clampf(1.0 - y / 6.0, 0.0, 1.0) * _grime
	return Color(_base_col.r * (1.0 - g), _base_col.g * (1.0 - g),
		_base_col.b * (1.0 - g), _base_col.a)


func _tri_n(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3) -> void:
	var b := _bucket()
	var base := b.p.size()
	var col := _color_for(p0.y)
	var t := Vector3(n.z, 0.0, -n.x)
	if t.length_squared() < 1e-10:
		t = Vector3.RIGHT
	else:
		t = t.normalized()
	if _identity:
		b.p.append(p0); b.p.append(p1); b.p.append(p2)
		b.n.append(n); b.n.append(n); b.n.append(n)
		b.uv.append(Vector2(p0.dot(t), p0.y))
		b.uv.append(Vector2(p1.dot(t), p1.y))
		b.uv.append(Vector2(p2.dot(t), p2.y))
	else:
		b.p.append(xf * p0); b.p.append(xf * p1); b.p.append(xf * p2)
		var wn := (xf.basis * n).normalized()
		b.n.append(wn); b.n.append(wn); b.n.append(wn)
		b.uv.append(Vector2(p0.dot(t), p0.y))
		b.uv.append(Vector2(p1.dot(t), p1.y))
		b.uv.append(Vector2(p2.dot(t), p2.y))
	b.c.append(col); b.c.append(col); b.c.append(col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	tris += 1


func _tri_uv(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2) -> void:
	var b := _bucket()
	var base := b.p.size()
	var col := _color_for(p0.y)
	if _identity:
		b.p.append(p0); b.p.append(p1); b.p.append(p2)
		b.n.append(n); b.n.append(n); b.n.append(n)
	else:
		b.p.append(xf * p0); b.p.append(xf * p1); b.p.append(xf * p2)
		var wn := (xf.basis * n).normalized()
		b.n.append(wn); b.n.append(wn); b.n.append(wn)
	b.uv.append(uv0); b.uv.append(uv1); b.uv.append(uv2)
	b.c.append(col); b.c.append(col); b.c.append(col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	tris += 1


## Quad with a normal hint; accepts any cyclic order and fixes winding.
func quad_n(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	var gn := (p1 - p0).cross(p2 - p0)
	if gn.dot(n) < 0.0:
		var tmp := p1
		p1 = p3
		p3 = tmp
	var t := Vector3(n.z, 0.0, -n.x)
	if t.length_squared() < 1e-10:
		t = Vector3.RIGHT
	else:
		t = t.normalized()
	var b := _bucket()
	var base := b.p.size()
	var col := _color_for(p0.y)
	if _identity:
		b.p.append(p0); b.p.append(p1); b.p.append(p2); b.p.append(p3)
		b.n.append(n); b.n.append(n); b.n.append(n); b.n.append(n)
		b.uv.append(Vector2(p0.dot(t), p0.y))
		b.uv.append(Vector2(p1.dot(t), p1.y))
		b.uv.append(Vector2(p2.dot(t), p2.y))
		b.uv.append(Vector2(p3.dot(t), p3.y))
	else:
		b.p.append(xf * p0); b.p.append(xf * p1)
		b.p.append(xf * p2); b.p.append(xf * p3)
		var wn := (xf.basis * n).normalized()
		b.n.append(wn); b.n.append(wn); b.n.append(wn); b.n.append(wn)
		b.uv.append(Vector2(p0.dot(t), p0.y))
		b.uv.append(Vector2(p1.dot(t), p1.y))
		b.uv.append(Vector2(p2.dot(t), p2.y))
		b.uv.append(Vector2(p3.dot(t), p3.y))
	b.c.append(col); b.c.append(col); b.c.append(col); b.c.append(col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	b.idx.append(base); b.idx.append(base + 3); b.idx.append(base + 2)
	tris += 2


## Quad with explicit UVs (billboard screens, hazard strips).
func quad_uv(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2) -> void:
	var gn := (p1 - p0).cross(p2 - p0)
	if gn.dot(n) < 0.0:
		var tp := p1
		p1 = p3
		p3 = tp
		var tu := uv1
		uv1 = uv3
		uv3 = tu
	var b := _bucket()
	var base := b.p.size()
	var col := _color_for(p0.y)
	if _identity:
		b.p.append(p0); b.p.append(p1); b.p.append(p2); b.p.append(p3)
		b.n.append(n); b.n.append(n); b.n.append(n); b.n.append(n)
	else:
		b.p.append(xf * p0); b.p.append(xf * p1)
		b.p.append(xf * p2); b.p.append(xf * p3)
		var wn := (xf.basis * n).normalized()
		b.n.append(wn); b.n.append(wn); b.n.append(wn); b.n.append(wn)
	b.uv.append(uv0); b.uv.append(uv1); b.uv.append(uv2); b.uv.append(uv3)
	b.c.append(col); b.c.append(col); b.c.append(col); b.c.append(col)
	b.idx.append(base); b.idx.append(base + 2); b.idx.append(base + 1)
	b.idx.append(base); b.idx.append(base + 3); b.idx.append(base + 2)
	tris += 2


# ------------------------------------------------------------------ boxes

func box(center: Vector3, size: Vector3, top := true, bottom := true) -> void:
	var h := size * 0.5
	var x0 := center.x - h.x
	var x1 := center.x + h.x
	var y0 := center.y - h.y
	var y1 := center.y + h.y
	var z0 := center.z - h.z
	var z1 := center.z + h.z
	quad_n(Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3.LEFT)
	quad_n(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT)
	if top:
		quad_n(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP)
	if bottom:
		quad_n(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)
	quad_n(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
	quad_n(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3.FORWARD)


func boxb(base: Vector3, size: Vector3) -> void:
	box(base + Vector3(0, size.y * 0.5, 0), size)


## Proper chamfered box: 6 inset faces + 12 edge strips + 8 corner tris = 44 tris.
func bevel_box(center: Vector3, size: Vector3, bevel := 0.10) -> void:
	var h := size * 0.5
	var b := clampf(bevel, 0.001, minf(h.x, minf(h.y, h.z)) * 0.45)
	var x0 := center.x - h.x
	var x1 := center.x + h.x
	var y0 := center.y - h.y
	var y1 := center.y + h.y
	var z0 := center.z - h.z
	var z1 := center.z + h.z

	quad_n(Vector3(x0, y0 + b, z1 - b), Vector3(x0, y0 + b, z0 + b),
		Vector3(x0, y1 - b, z0 + b), Vector3(x0, y1 - b, z1 - b), Vector3.LEFT)
	quad_n(Vector3(x1, y0 + b, z0 + b), Vector3(x1, y0 + b, z1 - b),
		Vector3(x1, y1 - b, z1 - b), Vector3(x1, y1 - b, z0 + b), Vector3.RIGHT)
	quad_n(Vector3(x0 + b, y1, z1 - b), Vector3(x1 - b, y1, z1 - b),
		Vector3(x1 - b, y1, z0 + b), Vector3(x0 + b, y1, z0 + b), Vector3.UP)
	quad_n(Vector3(x0 + b, y0, z0 + b), Vector3(x1 - b, y0, z0 + b),
		Vector3(x1 - b, y0, z1 - b), Vector3(x0 + b, y0, z1 - b), Vector3.DOWN)
	quad_n(Vector3(x0 + b, y0 + b, z1), Vector3(x1 - b, y0 + b, z1),
		Vector3(x1 - b, y1 - b, z1), Vector3(x0 + b, y1 - b, z1), Vector3.BACK)
	quad_n(Vector3(x1 - b, y0 + b, z0), Vector3(x0 + b, y0 + b, z0),
		Vector3(x0 + b, y1 - b, z0), Vector3(x1 - b, y1 - b, z0), Vector3.FORWARD)

	# edges along Z (x = +/-hx, y = +/-hy)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var xs0: float = center.x + sx * (h.x - b)
			var xs1: float = center.x + sx * h.x
			var ys: float = center.y + sy * h.y
			var yi: float = center.y + sy * (h.y - b)
			quad_n(
				Vector3(xs0, ys, z1 - b),
				Vector3(xs0, ys, z0 + b),
				Vector3(xs1, yi, z0 + b),
				Vector3(xs1, yi, z1 - b),
				Vector3(sx, sy, 0.0))
	# edges along Y (x = +/-hx, z = +/-hz)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var xs0: float = center.x + sx * (h.x - b)
			var xs1: float = center.x + sx * h.x
			var zs: float = center.z + sz * h.z
			var zi: float = center.z + sz * (h.z - b)
			quad_n(
				Vector3(xs0, y0 + b, zs),
				Vector3(xs0, y1 - b, zs),
				Vector3(xs1, y1 - b, zi),
				Vector3(xs1, y0 + b, zi),
				Vector3(sx, 0.0, sz))
	# edges along X (y = +/-hy, z = +/-hz)
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var ys: float = center.y + sy * h.y
			var yi: float = center.y + sy * (h.y - b)
			var zs: float = center.z + sz * h.z
			var zi: float = center.z + sz * (h.z - b)
			quad_n(
				Vector3(x0 + b, yi, zs),
				Vector3(x1 - b, yi, zs),
				Vector3(x1 - b, ys, zi),
				Vector3(x0 + b, ys, zi),
				Vector3(0.0, sy, sz))
	# corners
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_tri_n(
					Vector3(center.x + sx * h.x, center.y + sy * (h.y - b),
						center.z + sz * (h.z - b)),
					Vector3(center.x + sx * (h.x - b), center.y + sy * h.y,
						center.z + sz * (h.z - b)),
					Vector3(center.x + sx * (h.x - b), center.y + sy * (h.y - b),
						center.z + sz * h.z),
					Vector3(sx, sy, sz))


## Oriented rectangular beam between a and b (structural ribs, trusses, rails).
func beam(a: Vector3, b: Vector3, width: float, height: float) -> void:
	var axis := b - a
	var l := axis.length()
	if l < 1e-5:
		return
	axis /= l
	var up := Vector3.UP if absf(axis.y) < 0.92 else Vector3.RIGHT
	var right := axis.cross(up).normalized()
	var up2 := right.cross(axis).normalized()
	var basis := Basis(right * width, up2 * height, axis * l)
	var center := (a + b) * 0.5
	if not _identity:
		basis = xf.basis * basis
		center = xf * center
	_ensure_unit()
	var bucket := _bucket()
	var base := bucket.p.size()
	var col := _color_for(center.y)
	for i in 24:
		var v: Vector3 = _unit_verts[i]
		bucket.p.append(basis * v + center)
		bucket.n.append((basis * _unit_norms[i]).normalized())
		bucket.uv.append(_unit_uvs[i])
		bucket.c.append(col)
	for i in 36:
		bucket.idx.append(base + _unit_idx[i])
	tris += 12


## Square beam (fast path for thin details).
func beam_sq(a: Vector3, b: Vector3, t: float) -> void:
	beam(a, b, t, t)


# --------------------------------------------------------------- cylinders

func cyl(base: Vector3, radius: float, height: float, sides := 12,
		cap_top := true, cap_bottom := false, top_radius := -1.0) -> void:
	sides = maxi(3, sides)
	if top_radius < 0.0:
		top_radius = radius
	var top := base + Vector3(0, height, 0)
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p0 := base + d0 * radius
		var p1 := base + d1 * radius
		var p2 := top + d1 * top_radius
		var p3 := top + d0 * top_radius
		var nn := (d0 + d1).normalized()
		var u0 := a0 * radius
		var u1 := a1 * radius
		quad_uv(p0, p1, p2, p3, nn, Vector2(u0, 0), Vector2(u1, 0),
			Vector2(u1, height), Vector2(u0, height))
	if cap_top:
		var ctop := top
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var p0 := ctop + Vector3(cos(a0), 0, sin(a0)) * top_radius
			var p1 := ctop + Vector3(cos(a1), 0, sin(a1)) * top_radius
			_tri_uv(ctop, p0, p1, Vector3.UP, Vector2(ctop.x, ctop.z),
				Vector2(p0.x, p0.z), Vector2(p1.x, p1.z))
	if cap_bottom:
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var p0 := base + Vector3(cos(a0), 0, sin(a0)) * radius
			var p1 := base + Vector3(cos(a1), 0, sin(a1)) * radius
			_tri_uv(base, p1, p0, Vector3.DOWN, Vector2(base.x, base.z),
				Vector2(p1.x, p1.z), Vector2(p0.x, p0.z))


func tube(a: Vector3, b: Vector3, radius: float, sides := 8) -> void:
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
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := t1 * cos(a0) + t2 * sin(a0)
		var d1 := t1 * cos(a1) + t2 * sin(a1)
		var nn := (d0 + d1).normalized()
		quad_uv(a + d0 * radius, a + d1 * radius, b + d1 * radius, b + d0 * radius,
			nn, Vector2(a0 * radius, 0), Vector2(a1 * radius, 0),
			Vector2(a1 * radius, l), Vector2(a0 * radius, l))


func disc(center: Vector3, n: Vector3, radius: float, sides := 16) -> void:
	var nn := n.normalized()
	var up := Vector3.UP if absf(nn.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var t1 := nn.cross(up).normalized()
	var t2 := nn.cross(t1).normalized()
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var p0 := center + (t1 * cos(a0) + t2 * sin(a0)) * radius
		var p1 := center + (t1 * cos(a1) + t2 * sin(a1)) * radius
		_tri_uv(center, p0, p1, nn, Vector2(0, 0),
			Vector2(cos(a0), sin(a0)) * radius, Vector2(cos(a1), sin(a1)) * radius)


## Flat annulus in an arbitrary plane (helipad markings, corporate logo rings).
func ring(center: Vector3, n: Vector3, r0: float, r1: float, sides := 32) -> void:
	var nn := n.normalized()
	var up := Vector3.UP if absf(nn.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var t1 := nn.cross(up).normalized()
	var t2 := nn.cross(t1).normalized()
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := t1 * cos(a0) + t2 * sin(a0)
		var d1 := t1 * cos(a1) + t2 * sin(a1)
		quad_n(center + d0 * r0, center + d1 * r0,
			center + d1 * r1, center + d0 * r1, nn)


# --------------------------------------------------------------- prisms

## Extrude a CCW polygon in the XZ plane (chamfered tower footprints).
func prism(poly: PackedVector2Array, y0: float, y1: float,
		cap_top := true, cap_bottom := false) -> void:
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
		quad_n(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y),
			Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), nn)
	if cap_top or cap_bottom:
		var cx := 0.0
		var cz := 0.0
		for p in poly:
			cx += p.x
			cz += p.y
		cx /= float(n)
		cz /= float(n)
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if cap_top:
				_tri_uv(Vector3(cx, y1, cz), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y),
					Vector3.UP, Vector2(cx, cz), Vector2(a.x, a.y), Vector2(b.x, b.y))
			if cap_bottom:
				_tri_uv(Vector3(cx, y0, cz), Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y),
					Vector3.DOWN, Vector2(cx, cz), Vector2(b.x, b.y), Vector2(a.x, a.y))


## Horizontal slab between two polygons (terrace / setback plate).
func slab(top_poly: PackedVector2Array, bottom_poly: PackedVector2Array,
		y_top: float, y_bottom: float, cap_top := true) -> void:
	if top_poly.size() == bottom_poly.size() and top_poly.size() >= 3:
		var n := top_poly.size()
		for i in n:
			var a := top_poly[i]
			var b := top_poly[(i + 1) % n]
			var c := bottom_poly[(i + 1) % n]
			var d := bottom_poly[i]
			var nn := Vector3(b.y - a.y, 0.0, -(b.x - a.x)).normalized()
			quad_n(Vector3(a.x, y_bottom, a.y), Vector3(b.x, y_bottom, b.y),
				Vector3(c.x, y_top, c.y), Vector3(d.x, y_top, d.y), nn)
	if cap_top and top_poly.size() >= 3:
		var cx := 0.0
		var cz := 0.0
		for p in top_poly:
			cx += p.x
			cz += p.y
		cx /= float(top_poly.size())
		cz /= float(top_poly.size())
		for i in top_poly.size():
			var a := top_poly[i]
			var b := top_poly[(i + 1) % top_poly.size()]
			_tri_uv(Vector3(cx, y_top, cz), Vector3(a.x, y_top, a.y), Vector3(b.x, y_top, b.y),
				Vector3.UP, Vector2(cx, cz), Vector2(a.x, a.y), Vector2(b.x, b.y))


# ----------------------------------------------------------------- commit

static func _append_bucket_parts(bdict: Dictionary, layer_id: int, origin_m: Vector3,
		arrays_only: bool, parts: Array) -> void:
	var keys := bdict.keys()
	keys.sort()
	for k in keys:
		var b: Bucket = bdict[k]
		if b.idx.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = b.p
		arr[Mesh.ARRAY_NORMAL] = b.n
		arr[Mesh.ARRAY_TEX_UV] = b.uv
		arr[Mesh.ARRAY_COLOR] = b.c
		arr[Mesh.ARRAY_INDEX] = b.idx
		var mesh: ArrayMesh = null
		if not arrays_only:
			mesh = ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		parts.append({
			"mesh": mesh,
			"arrays": arr,
			"xf": Transform3D(Basis(), origin_m),
			"mat": k,
			"layer": layer_id,
		})


func commit(origin_m: Vector3, arrays_only := false) -> Array:
	var parts: Array = []
	_append_bucket_parts(buckets, 0, origin_m, arrays_only, parts)
	_append_bucket_parts(micro_buckets, 1, origin_m, arrays_only, parts)
	return parts
