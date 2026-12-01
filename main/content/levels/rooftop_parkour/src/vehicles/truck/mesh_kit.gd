extends RefCounted
## Hard-surface mesh accumulator for the heavy hauler.
##
## Convention: X = left/right, Y = up, Z = back (the truck drives towards -Z).
## UVs are metric so procedural shaders get a constant texel density.
## Every vertex carries COLOR = (part seed, 0, 0, wear) for per-part variation.
## Geometry is merged per material (and per LOD bucket) into ArrayMeshes.

var mats: Dictionary = {}
var groups: Dictionary = {}
var order: Array = []
var rng := RandomNumberGenerator.new()

var tris_main := 0
var tris_detail := 0

var _xf := Transform3D.IDENTITY
var _stack: Array = []
var _seed := 0.5
var _wear := 1.0
var _detail := false


func _init(seed_value: int = 20261130) -> void:
	rng.seed = seed_value


func material(key: String, m: Material) -> void:
	mats[key] = m


func begin(seed_value := -1.0, wear := 1.0, detail := false) -> void:
	_seed = seed_value if seed_value >= 0.0 else rng.randf()
	_wear = wear
	_detail = detail


func seed() -> float:
	return _seed


# ------------------------------------------------------------------ transforms
func push(t: Transform3D) -> void:
	_stack.append(_xf)
	_xf = _xf * t


func pop() -> void:
	if not _stack.is_empty():
		_xf = _stack.pop_back()


func set_xf(t: Transform3D) -> void:
	_xf = t


func xf() -> Transform3D:
	return _xf


func local(p: Vector3) -> Vector3:
	return _xf * p


# -------------------------------------------------------------------- vertices
func _group(key: String) -> Dictionary:
	if not mats.has(key):
		push_error("MeshKit: unknown material '%s'" % key)
		key = "metal"
	var gk := key + ("|d" if _detail else "|m")
	if not groups.has(gk):
		groups[gk] = {
			"mat": key, "detail": _detail,
			"v": PackedVector3Array(), "n": PackedVector3Array(),
			"t": PackedVector2Array(), "c": PackedColorArray(),
			"i": PackedInt32Array(),
		}
		order.append(gk)
	return groups[gk]


func _color() -> Color:
	return Color(_seed, 0.0, 0.0, _wear)


func vert(g: Dictionary, p: Vector3, n: Vector3, uv: Vector2) -> void:
	g.v.append(_xf * p)
	g.n.append((_xf.basis * n).normalized())
	g.t.append(uv)
	g.c.append(_color())


func tri(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var face := (b - a).cross(c - a)
	if face.dot(n) > 0.0:
		var tb := b
		b = c
		c = tb
		var tub := ub
		ub = uc
		uc = tub
	var g := _group(key)
	var base: int = g.v.size()
	vert(g, a, n, ua)
	vert(g, b, n, ub)
	vert(g, c, n, uc)
	g.i.append(base)
	g.i.append(base + 1)
	g.i.append(base + 2)
	_count()


func quad_n(key: String, pts: Array, norms: Array, uvs: Array) -> void:
	var navg: Vector3 = (norms[0] + norms[1] + norms[2] + norms[3]).normalized()
	var face: Vector3 = (pts[1] - pts[0]).cross(pts[2] - pts[0])
	if face.dot(navg) > 0.0:
		var tp = pts[1]
		pts[1] = pts[3]
		pts[3] = tp
		var tn = norms[1]
		norms[1] = norms[3]
		norms[3] = tn
		var tu = uvs[1]
		uvs[1] = uvs[3]
		uvs[3] = tu
	var g := _group(key)
	var base: int = g.v.size()
	for k in 4:
		vert(g, pts[k], norms[k], uvs[k])
	g.i.append(base)
	g.i.append(base + 1)
	g.i.append(base + 2)
	g.i.append(base)
	g.i.append(base + 2)
	g.i.append(base + 3)
	_count()
	_count()


func _count() -> void:
	if _detail:
		tris_detail += 1
	else:
		tris_main += 1


func metric_uv(p: Vector3, n: Vector3) -> Vector2:
	var an := Vector3(absf(n.x), absf(n.y), absf(n.z))
	if an.x >= an.y and an.x >= an.z:
		return Vector2(p.z, p.y)
	if an.y >= an.z:
		return Vector2(p.x, p.z)
	return Vector2(p.x, p.y)


func quad(key: String, pts: Array, n: Vector3, uvs: Array = []) -> void:
	if uvs.size() != 4:
		uvs = [metric_uv(pts[0], n), metric_uv(pts[1], n),
			metric_uv(pts[2], n), metric_uv(pts[3], n)]
	var face: Vector3 = (pts[1] - pts[0]).cross(pts[2] - pts[0])
	if face.dot(n) > 0.0:
		var tp = pts[1]
		pts[1] = pts[3]
		pts[3] = tp
		var tu = uvs[1]
		uvs[1] = uvs[3]
		uvs[3] = tu
	var g := _group(key)
	var base: int = g.v.size()
	for k in 4:
		vert(g, pts[k], n, uvs[k])
	g.i.append(base)
	g.i.append(base + 1)
	g.i.append(base + 2)
	g.i.append(base)
	g.i.append(base + 2)
	g.i.append(base + 3)
	_count()
	_count()


func poly(key: String, pts: Array, n: Vector3) -> void:
	for k in range(1, pts.size() - 1):
		tri(key, pts[0], pts[k], pts[k + 1], n,
			metric_uv(pts[0], n), metric_uv(pts[k], n), metric_uv(pts[k + 1], n))


# ------------------------------------------------------------------------- box
func box(key: String, size: Vector3, origin: Vector3 = Vector3.ZERO) -> void:
	var h := size * 0.5
	var p0 := origin + Vector3(-h.x, -h.y, -h.z)
	var p1 := origin + Vector3(h.x, -h.y, -h.z)
	var p2 := origin + Vector3(h.x, h.y, -h.z)
	var p3 := origin + Vector3(-h.x, h.y, -h.z)
	var p4 := origin + Vector3(-h.x, -h.y, h.z)
	var p5 := origin + Vector3(h.x, -h.y, h.z)
	var p6 := origin + Vector3(h.x, h.y, h.z)
	var p7 := origin + Vector3(-h.x, h.y, h.z)
	quad(key, [p1, p2, p6, p5], Vector3.RIGHT)
	quad(key, [p0, p4, p7, p3], Vector3.LEFT)
	quad(key, [p3, p7, p6, p2], Vector3.UP)
	quad(key, [p0, p1, p5, p4], Vector3.DOWN)
	quad(key, [p4, p5, p6, p7], Vector3.BACK)
	quad(key, [p0, p3, p2, p1], Vector3.FORWARD)


func box_bevel(key: String, size: Vector3, origin: Vector3 = Vector3.ZERO, bevel := 0.03) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	var axis := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var harr := [h.x, h.y, h.z]
	for a in 3:
		for s in [-1.0, 1.0]:
			var n: Vector3 = axis[a] * s
			var ua: int = (a + 1) % 3
			var ub: int = (a + 2) % 3
			var cs := []
			var uvs := []
			for cc in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var pt := Vector3.ZERO
				pt[a] = s * harr[a]
				pt[ua] = cc.x * (harr[ua] - b)
				pt[ub] = cc.y * (harr[ub] - b)
				cs.append(origin + pt)
				uvs.append(metric_uv(origin + pt, n))
			quad(key, cs, n, uvs)
	for a in 3:
		for bb in range(a + 1, 3):
			for sa in [-1.0, 1.0]:
				for sb in [-1.0, 1.0]:
					var n := Vector3.ZERO
					n[a] = sa
					n[bb] = sb
					n = n.normalized()
					var free: int = 3 - a - bb
					var pts := []
					for sc in [-1.0, 1.0]:
						var p1 := Vector3.ZERO
						var p2 := Vector3.ZERO
						p1[a] = sa * (harr[a] - b)
						p1[bb] = sb * harr[bb]
						p2[a] = sa * harr[a]
						p2[bb] = sb * (harr[bb] - b)
						p1[free] = sc * (harr[free] - b)
						p2[free] = sc * (harr[free] - b)
						pts.append([origin + p1, origin + p2])
					quad(key, [pts[0][0], pts[1][0], pts[1][1], pts[0][1]], n)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var n := Vector3(sx, sy, sz).normalized()
				var v1 := origin + Vector3(sx * h.x, sy * (h.y - b), sz * (h.z - b))
				var v2 := origin + Vector3(sx * (h.x - b), sy * h.y, sz * (h.z - b))
				var v3 := origin + Vector3(sx * (h.x - b), sy * (h.y - b), sz * h.z)
				tri(key, v1, v2, v3, n,
					metric_uv(v1, n), metric_uv(v2, n), metric_uv(v3, n))


# ------------------------------------------------------------------ cylinders
func cyl(key: String, r0: float, r1: float, h: float, segs: int,
		origin: Vector3 = Vector3.ZERO, caps := true) -> void:
	var step := TAU / float(segs)
	var slope := (r0 - r1) / maxf(h, 0.0001)
	for i in segs:
		var a0 := i * step
		var a1 := (i + 1) * step
		var n0 := Vector3(cos(a0), slope, sin(a0)).normalized()
		var n1 := Vector3(cos(a1), slope, sin(a1)).normalized()
		var p00 := origin + Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p01 := origin + Vector3(cos(a0) * r1, h, sin(a0) * r1)
		var p10 := origin + Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		var p11 := origin + Vector3(cos(a1) * r1, h, sin(a1) * r1)
		var rmid := (r0 + r1) * 0.5
		quad_n(key, [p00, p10, p11, p01], [n0, n1, n1, n0],
			[Vector2(a0 * rmid, 0.0), Vector2(a1 * rmid, 0.0),
			 Vector2(a1 * rmid, h), Vector2(a0 * rmid, h)])
	if caps:
		if r1 > 0.001:
			var ring := []
			for i in segs:
				var a := i * step
				ring.append(origin + Vector3(cos(a) * r1, h, sin(a) * r1))
			poly(key, ring, Vector3.UP)
		if r0 > 0.001:
			var ring2 := []
			for i in segs:
				var a := i * step
				ring2.append(origin + Vector3(cos(a) * r0, 0.0, sin(a) * r0))
			poly(key, ring2, Vector3.DOWN)


## Revolve a (radius, y) profile around local Y axis.
func lathe(key: String, profile: Array, segs: int, origin: Vector3 = Vector3.ZERO,
		caps := true) -> void:
	var step := TAU / float(segs)
	var pn: Array = []
	for k in profile.size():
		var nsum := Vector2.ZERO
		if k > 0:
			var d0: Vector2 = profile[k] - profile[k - 1]
			nsum += Vector2(d0.y, -d0.x).normalized()
		if k < profile.size() - 1:
			var d1: Vector2 = profile[k + 1] - profile[k]
			nsum += Vector2(d1.y, -d1.x).normalized()
		pn.append(nsum.normalized() if nsum.length() > 0.0001 else Vector2.UP)
	var vdist := 0.0
	for k in profile.size() - 1:
		var p0: Vector2 = profile[k]
		var p1: Vector2 = profile[k + 1]
		var nr0: Vector2 = pn[k]
		var nr1: Vector2 = pn[k + 1]
		var seglen := p0.distance_to(p1)
		for i in segs:
			var a0 := i * step
			var a1 := (i + 1) * step
			var q00 := origin + Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var q01 := origin + Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var q10 := origin + Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var q11 := origin + Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var n00 := Vector3(cos(a0) * nr0.x, nr0.y, sin(a0) * nr0.x).normalized()
			var n01 := Vector3(cos(a0) * nr1.x, nr1.y, sin(a0) * nr1.x).normalized()
			var n10 := Vector3(cos(a1) * nr0.x, nr0.y, sin(a1) * nr0.x).normalized()
			var n11 := Vector3(cos(a1) * nr1.x, nr1.y, sin(a1) * nr1.x).normalized()
			var uu0 := a0 * maxf(p0.x, 0.01)
			var uu1 := a1 * maxf(p0.x, 0.01)
			quad_n(key, [q00, q10, q11, q01], [n00, n10, n11, n01],
				[Vector2(uu0, vdist), Vector2(uu1, vdist),
				 Vector2(uu1, vdist + seglen), Vector2(uu0, vdist + seglen)])
		vdist += seglen
	if caps:
		if profile[0].x > 0.001:
			var ring := []
			for i in segs:
				var a := i * step
				ring.append(origin + Vector3(cos(a) * profile[0].x, profile[0].y,
					sin(a) * profile[0].x))
			poly(key, ring, Vector3.UP)
		if profile[profile.size() - 1].x > 0.001:
			var ring2 := []
			for i in segs:
				var a := i * step
				ring2.append(origin + Vector3(cos(a) * profile[profile.size() - 1].x,
					profile[profile.size() - 1].y, sin(a) * profile[profile.size() - 1].x))
			poly(key, ring2, Vector3.DOWN)


func torus(key: String, major: float, minor: float, segs: int, sides: int,
		origin: Vector3 = Vector3.ZERO) -> void:
	var step := TAU / float(segs)
	var sstep := TAU / float(sides)
	for i in segs:
		var a0 := i * step
		var a1 := (i + 1) * step
		for j in sides:
			var b0 := j * sstep
			var b1 := (j + 1) * sstep
			var pts := []
			var norms := []
			var uvs := []
			for ab in [[a0, b0], [a1, b0], [a1, b1], [a0, b1]]:
				var a: float = ab[0]
				var b: float = ab[1]
				var rr := major + cos(b) * minor
				var p := origin + Vector3(cos(a) * rr, sin(b) * minor, sin(a) * rr)
				pts.append(p)
				norms.append(Vector3(cos(a) * cos(b), sin(b), sin(a) * cos(b)).normalized())
				uvs.append(Vector2(a * major, b * minor))
			quad_n(key, pts, norms, uvs)


func sphere(key: String, radius: float, segs: int, origin: Vector3 = Vector3.ZERO,
		rings := 0) -> void:
	rings = rings if rings > 0 else maxi(4, segs / 2)
	var step := TAU / float(segs)
	var vstep := PI / float(rings)
	for j in rings:
		var v0 := -PI * 0.5 + j * vstep
		var v1 := v0 + vstep
		for i in segs:
			var u0 := i * step
			var u1 := (i + 1) * step
			var pts := []
			var norms := []
			var uvs := []
			for uv in [[u0, v0], [u1, v0], [u1, v1], [u0, v1]]:
				var u: float = uv[0]
				var v: float = uv[1]
				var n := Vector3(cos(v) * cos(u), sin(v), cos(v) * sin(u))
				pts.append(origin + n * radius)
				norms.append(n)
				uvs.append(Vector2(u * radius, v * radius))
			quad_n(key, pts, norms, uvs)


func _basis_y(dir: Vector3) -> Basis:
	var y := dir.normalized()
	# Prefer world X as the beam's width axis so plates lie flat instead of
	# standing on edge when the beam has a vertical component.
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.92 else Vector3.BACK
	var x := (ref - y * ref.dot(y)).normalized()
	var z := x.cross(y)
	return Basis(x, y, z)


## Straight beam between two points (w across local X, d across local Z).
func beam(key: String, a: Vector3, b: Vector3, w: float, d: float, bevel := 0.02) -> void:
	var mid := (a + b) * 0.5
	var len := a.distance_to(b)
	if len < 0.001:
		return
	push(Transform3D(_basis_y(b - a), _xf * mid))
	box_bevel(key, Vector3(w, len, d), Vector3.ZERO, bevel)
	pop()


## Pipe polyline; open ends, small sphere elbows.
func pipe(key: String, points: Array, radius: float, segs := 8,
		caps := false, joints := true) -> void:
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var len := a.distance_to(b)
		if len < 0.001:
			continue
		push(Transform3D(_basis_y(b - a), _xf * a))
		cyl(key, radius, radius, len, segs, Vector3.ZERO, caps and i == points.size() - 2)
		pop()
		if joints and i > 0:
			sphere(key, radius * 1.15, 8, points[i])


## Downward thrust plume: profile = [(radius, distance_down), ...].
## UV.x wraps 0..1, UV.y runs 0 at the nozzle to 1 at the tail.
func funnel(key: String, profile: Array, segs: int, origin: Vector3 = Vector3.ZERO) -> void:
	var total := 0.0
	for i in profile.size() - 1:
		total += (profile[i] as Vector2).distance_to(profile[i + 1])
	total = maxf(total, 0.0001)
	var step := TAU / float(segs)
	var vdist := 0.0
	for k in profile.size() - 1:
		var p0: Vector2 = profile[k]
		var p1: Vector2 = profile[k + 1]
		var d := Vector2(p1.x - p0.x, -(p1.y - p0.y))
		var n0 := Vector2(d.y, d.x).normalized()
		var d1 := Vector2(p1.x - p0.x, -(p1.y - p0.y))
		var n1 := Vector2(d1.y, d1.x).normalized()
		var seglen := p0.distance_to(p1)
		for i in segs:
			var a0 := i * step
			var a1 := (i + 1) * step
			var q00 := origin + Vector3(cos(a0) * p0.x, -p0.y, sin(a0) * p0.x)
			var q01 := origin + Vector3(cos(a0) * p1.x, -p1.y, sin(a0) * p1.x)
			var q10 := origin + Vector3(cos(a1) * p0.x, -p0.y, sin(a1) * p0.x)
			var q11 := origin + Vector3(cos(a1) * p1.x, -p1.y, sin(a1) * p1.x)
			var n00 := Vector3(cos(a0) * n0.x, n0.y, sin(a0) * n0.x).normalized()
			var n01 := Vector3(cos(a0) * n1.x, n1.y, sin(a0) * n1.x).normalized()
			var n10 := Vector3(cos(a1) * n0.x, n0.y, sin(a1) * n0.x).normalized()
			var n11 := Vector3(cos(a1) * n1.x, n1.y, sin(a1) * n1.x).normalized()
			var v0 := vdist / total
			var v1 := (vdist + seglen) / total
			quad_n(key, [q00, q10, q11, q01], [n00, n10, n11, n01],
				[Vector2(float(i) / segs, v0), Vector2(float(i + 1) / segs, v0),
				 Vector2(float(i + 1) / segs, v1), Vector2(float(i) / segs, v1)])
		vdist += seglen


# -------------------------------------------------------------------- commit
func _tangents(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, indices: PackedInt32Array) -> PackedFloat32Array:
	var tang := PackedVector3Array()
	var bitan := PackedVector3Array()
	tang.resize(verts.size())
	bitan.resize(verts.size())
	var t := 0
	while t + 2 < indices.size():
		var i0 := indices[t]
		var i1 := indices[t + 1]
		var i2 := indices[t + 2]
		t += 3
		var p0 := verts[i0]
		var e1 := verts[i1] - p0
		var e2 := verts[i2] - p0
		var u1 := uvs[i1] - uvs[i0]
		var u2 := uvs[i2] - uvs[i0]
		var det := u1.x * u2.y - u2.x * u1.y
		if absf(det) < 1e-9:
			continue
		var r := 1.0 / det
		var vt := (e1 * u2.y - e2 * u1.y) * r
		var vb := (e2 * u1.x - e1 * u2.x) * r
		for idx in [i0, i1, i2]:
			tang[idx] += vt
			bitan[idx] += vb
	var out := PackedFloat32Array()
	out.resize(verts.size() * 4)
	for i in verts.size():
		var n := norms[i]
		var tv := tang[i] - n * n.dot(tang[i])
		if tv.length_squared() < 1e-10:
			tv = Vector3.RIGHT - n * n.dot(Vector3.RIGHT)
			if tv.length_squared() < 1e-10:
				tv = Vector3.BACK - n * n.dot(Vector3.BACK)
		tv = tv.normalized()
		var w := 1.0 if n.cross(tv).dot(bitan[i]) >= 0.0 else -1.0
		out[i * 4] = tv.x
		out[i * 4 + 1] = tv.y
		out[i * 4 + 2] = tv.z
		out[i * 4 + 3] = w
	return out


func commit(parent: Node, prefix := "") -> Array:
	var made: Array = []
	for gk in order:
		var g: Dictionary = groups[gk]
		if g.v.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = g.v
		arrays[Mesh.ARRAY_NORMAL] = g.n
		arrays[Mesh.ARRAY_TEX_UV] = g.t
		arrays[Mesh.ARRAY_COLOR] = g.c
		arrays[Mesh.ARRAY_INDEX] = g.i
		arrays[Mesh.ARRAY_TANGENT] = _tangents(g.v, g.n, g.t, g.i)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mats[g.mat])
		var mi := MeshInstance3D.new()
		mi.name = prefix + String(g.mat).capitalize().replace(" ", "") \
			+ ("Detail" if g.detail else "")
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(mi)
		made.append(mi)
	return made
