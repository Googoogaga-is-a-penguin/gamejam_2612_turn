extends RefCounted
## Compact procedural hard-surface mesh accumulator for the police interceptor.
##
## One kit batches geometry per material key, so the whole car collapses into a
## dozen MeshInstance3D nodes / draw calls. Geometry is authored in vehicle
## metres: root origin is the deck top, -Z is forward, +Y is up.
##
## The primitives are trimmed-down versions of the city encounter kit, keeping
## its conventions: clockwise winding is front-facing (fixed up automatically),
## UVs are metric, and every mesh can generate tangents for normal mapping.

const TANGENT_KEYS := ["paint", "armor", "steel", "deck", "glass", "rubber"]

var mats: Dictionary = {}
var _keys: Array = []
var _v: Dictionary = {}
var _n: Dictionary = {}
var _t: Dictionary = {}
var _i: Dictionary = {}

var rng := RandomNumberGenerator.new()
var tri_count := 0
var total_tris := 0

var _xf := Transform3D.IDENTITY
var _stack: Array = []


func _init(seed_value: int = 20261201) -> void:
	rng.seed = seed_value


# ------------------------------------------------------------------ material --
func material(key: String, m: Material) -> void:
	if mats.has(key):
		mats[key] = m
		return
	mats[key] = m
	_keys.append(key)
	_v[key] = PackedVector3Array()
	_n[key] = PackedVector3Array()
	_t[key] = PackedVector2Array()
	_i[key] = PackedInt32Array()


func has_material(key: String) -> bool:
	return mats.has(key)


# ---------------------------------------------------------------- transforms --
func push_xf(t: Transform3D) -> void:
	_stack.append(_xf)
	_xf = _xf * t


func pop_xf() -> void:
	if _stack.size() > 0:
		_xf = _stack.pop_back()


func local(p: Vector3) -> Vector3:
	return _xf * p


# ------------------------------------------------------------------ vertices --
func vert(key: String, p: Vector3, n: Vector3, uv: Vector2) -> void:
	if not mats.has(key):
		push_error("PoliceMeshKit: material '%s' is not registered" % key)
		return
	var wp := _xf * p
	var wn := (_xf.basis * n).normalized()
	_v[key].append(wp)
	_n[key].append(wn)
	_t[key].append(uv)


func tri(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var nn: Vector3 = (b - a).cross(c - a)
	if nn.dot(n) > 0.0:
		var tb := b
		b = c
		c = tb
		var tub := ub
		ub = uc
		uc = tub
	var base: int = _v[key].size() if mats.has(key) else 0
	vert(key, a, n, ua)
	vert(key, b, n, ub)
	vert(key, c, n, uc)
	_i[key].append(base)
	_i[key].append(base + 1)
	_i[key].append(base + 2)
	tri_count += 1


func metric_uv(p: Vector3, n: Vector3) -> Vector2:
	var an := Vector3(absf(n.x), absf(n.y), absf(n.z))
	if an.x >= an.y and an.x >= an.z:
		return Vector2(p.z, p.y)
	elif an.y >= an.z:
		return Vector2(p.x, p.z)
	return Vector2(p.x, p.y)


func quad(key: String, pts: Array, n: Vector3, uvs: Array = []) -> void:
	if uvs.size() != 4:
		uvs = [metric_uv(pts[0], n), metric_uv(pts[1], n),
				metric_uv(pts[2], n), metric_uv(pts[3], n)]
	var nn: Vector3 = (pts[1] - pts[0]).cross(pts[2] - pts[0])
	if nn.dot(n) > 0.0:
		var p1 = pts[1]
		pts[1] = pts[3]
		pts[3] = p1
		var u1 = uvs[1]
		uvs[1] = uvs[3]
		uvs[3] = u1
	var base: int = _v[key].size() if mats.has(key) else 0
	for k in 4:
		vert(key, pts[k], n, uvs[k])
	_i[key].append(base)
	_i[key].append(base + 1)
	_i[key].append(base + 2)
	_i[key].append(base)
	_i[key].append(base + 2)
	_i[key].append(base + 3)
	tri_count += 2


func quad_n(key: String, pts: Array, norms: Array, uvs: Array) -> void:
	var navg: Vector3 = (norms[0] + norms[1] + norms[2] + norms[3]).normalized()
	var g: Vector3 = (pts[1] - pts[0]).cross(pts[2] - pts[0])
	if g.dot(navg) > 0.0:
		var tp = pts[1]
		pts[1] = pts[3]
		pts[3] = tp
		var tn = norms[1]
		norms[1] = norms[3]
		norms[3] = tn
		var tu = uvs[1]
		uvs[1] = uvs[3]
		uvs[3] = tu
	var base: int = _v[key].size() if mats.has(key) else 0
	for k in 4:
		vert(key, pts[k], norms[k], uvs[k])
	_i[key].append(base)
	_i[key].append(base + 1)
	_i[key].append(base + 2)
	_i[key].append(base)
	_i[key].append(base + 2)
	_i[key].append(base + 3)
	tri_count += 2


func poly(key: String, pts: Array, n: Vector3) -> void:
	for k in range(1, pts.size() - 1):
		tri(key, pts[0], pts[k], pts[k + 1], n,
			metric_uv(pts[0], n), metric_uv(pts[k], n), metric_uv(pts[k + 1], n))


# ----------------------------------------------------------------------- box --
func box(key: String, size: Vector3, origin: Vector3 = Vector3.ZERO) -> void:
	var h := size * 0.5
	var p := [
		origin + Vector3(-h.x, -h.y, -h.z), origin + Vector3(h.x, -h.y, -h.z),
		origin + Vector3(h.x, h.y, -h.z), origin + Vector3(-h.x, h.y, -h.z),
		origin + Vector3(-h.x, -h.y, h.z), origin + Vector3(h.x, -h.y, h.z),
		origin + Vector3(h.x, h.y, h.z), origin + Vector3(-h.x, h.y, h.z),
	]
	quad(key, [p[1], p[2], p[6], p[5]], Vector3.RIGHT)
	quad(key, [p[0], p[4], p[7], p[3]], Vector3.LEFT)
	quad(key, [p[3], p[7], p[6], p[2]], Vector3.UP)
	quad(key, [p[0], p[1], p[5], p[4]], Vector3.DOWN)
	quad(key, [p[4], p[5], p[6], p[7]], Vector3.BACK)
	quad(key, [p[0], p[3], p[2], p[1]], Vector3.FORWARD)


## Chamfered box: reads as machined armour instead of a stretched cube.
func box_bevel(key: String, size: Vector3, origin: Vector3 = Vector3.ZERO,
		bevel: float = 0.03) -> void:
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
			for cc in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]:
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
				tri(key, v1, v2, v3, n, metric_uv(v1, n), metric_uv(v2, n), metric_uv(v3, n))


# ---------------------------------------------------------------- cylinders --
func cyl(key: String, r0: float, r1: float, h: float, segs: int,
		origin: Vector3 = Vector3.ZERO, caps: bool = true) -> void:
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


## Revolve a (radius, height) profile around local Y.
func lathe(key: String, profile: Array, segs: int, origin: Vector3 = Vector3.ZERO,
		angle: float = TAU, offset_angle: float = 0.0, caps: bool = true) -> void:
	var step := angle / float(segs)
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
			var a0 := offset_angle + i * step
			var a1 := offset_angle + (i + 1) * step
			var q00 := origin + Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var q01 := origin + Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var q10 := origin + Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var q11 := origin + Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var n00 := Vector3(cos(a0) * nr0.x, nr0.y, sin(a0) * nr0.x).normalized()
			var n01 := Vector3(cos(a0) * nr1.x, nr1.y, sin(a0) * nr1.x).normalized()
			var n10 := Vector3(cos(a1) * nr0.x, nr0.y, sin(a1) * nr0.x).normalized()
			var n11 := Vector3(cos(a1) * nr1.x, nr1.y, sin(a1) * nr1.x).normalized()
			var uu0 := (a0 - offset_angle) * maxf(p0.x, 0.01)
			var uu1 := (a1 - offset_angle) * maxf(p0.x, 0.01)
			quad_n(key, [q00, q10, q11, q01], [n00, n10, n11, n01],
				[Vector2(uu0, vdist), Vector2(uu1, vdist),
				 Vector2(uu1, vdist + seglen), Vector2(uu0, vdist + seglen)])
		vdist += seglen
	if caps and profile[0].x > 0.001:
		var ring := []
		for i in segs:
			var a := offset_angle + i * step
			ring.append(origin + Vector3(cos(a) * profile[0].x, profile[0].y, sin(a) * profile[0].x))
		poly(key, ring, Vector3.DOWN)
	if caps and profile[profile.size() - 1].x > 0.001:
		var ring2 := []
		for i in segs:
			var a := offset_angle + i * step
			ring2.append(origin + Vector3(cos(a) * profile[-1].x, profile[-1].y, sin(a) * profile[-1].x))
		poly(key, ring2, Vector3.UP)


func torus(key: String, major: float, minor: float, segs_major: int, segs_minor: int,
		origin: Vector3 = Vector3.ZERO) -> void:
	var fm := TAU / float(segs_major)
	var fn := TAU / float(segs_minor)
	for i in segs_major:
		var a0 := i * fm
		var a1 := (i + 1) * fm
		for j in segs_minor:
			var b0 := j * fn
			var b1 := (j + 1) * fn
			var pts := []
			var norms := []
			var uvs := []
			for pair in [[a0, b0], [a1, b0], [a1, b1], [a0, b1]]:
				var a: float = pair[0]
				var b: float = pair[1]
				var rr := major + minor * cos(b)
				pts.append(origin + Vector3(cos(a) * rr, minor * sin(b), sin(a) * rr))
				norms.append(Vector3(cos(a) * cos(b), sin(b), sin(a) * cos(b)))
				uvs.append(Vector2(a * major, b * minor))
			quad_n(key, pts, norms, uvs)


## Sweep a circle along a polyline using parallel-transport frames.
func tube(key: String, points: Array, radius: float, segs: int, caps: bool = true) -> void:
	if points.size() < 2:
		return
	var frames := []
	var prev_n := Vector3.ZERO
	for i in points.size():
		var t: Vector3
		if i == 0:
			t = (points[1] - points[0]).normalized()
		elif i == points.size() - 1:
			t = (points[i] - points[i - 1]).normalized()
		else:
			t = (points[i + 1] - points[i - 1]).normalized()
		var n: Vector3
		if i == 0:
			var arb := Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT
			n = t.cross(arb).normalized()
		else:
			n = (prev_n - t * prev_n.dot(t)).normalized()
			if n.length() < 0.01:
				n = t.cross(Vector3.UP).normalized()
		var b := t.cross(n).normalized()
		frames.append([n, b, t])
		prev_n = n
	var step := TAU / float(segs)
	var total := 0.0
	for i in points.size() - 1:
		var p0: Vector3 = points[i]
		var p1: Vector3 = points[i + 1]
		var seglen := p0.distance_to(p1)
		var f0: Array = frames[i]
		var f1: Array = frames[i + 1]
		for j in segs:
			var a0 := j * step
			var a1 := (j + 1) * step
			var n0: Vector3 = f0[0] * cos(a0) + f0[1] * sin(a0)
			var n1: Vector3 = f0[0] * cos(a1) + f0[1] * sin(a1)
			var n2: Vector3 = f1[0] * cos(a1) + f1[1] * sin(a1)
			var n3: Vector3 = f1[0] * cos(a0) + f1[1] * sin(a0)
			quad_n(key, [p0 + n0 * radius, p0 + n1 * radius, p1 + n2 * radius, p1 + n3 * radius],
				[n0, n1, n2, n3],
				[Vector2(a0 * radius, total), Vector2(a1 * radius, total),
				 Vector2(a1 * radius, total + seglen), Vector2(a0 * radius, total + seglen)])
		total += seglen
	if caps:
		var f_first: Array = frames[0]
		var ring := []
		for j in segs:
			var a := j * step
			ring.append(points[0] + (f_first[0] * cos(a) + f_first[1] * sin(a)) * radius)
		poly(key, ring, -f_first[2])
		var f_last: Array = frames[-1]
		var ring2 := []
		for j in segs:
			var a := j * step
			ring2.append(points[-1] + (f_last[0] * cos(a) + f_last[1] * sin(a)) * radius)
		poly(key, ring2, f_last[2])


## Extrude a 2D profile (local XY) along local Z.
func prism(key: String, profile: Array, depth: float, origin: Vector3 = Vector3.ZERO) -> void:
	var hz := depth * 0.5
	for i in profile.size():
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % profile.size()]
		var p0 := origin + Vector3(a.x, a.y, -hz)
		var p1 := origin + Vector3(b.x, b.y, -hz)
		var p2 := origin + Vector3(b.x, b.y, hz)
		var p3 := origin + Vector3(a.x, a.y, hz)
		var n := Vector3(b.y - a.y, -(b.x - a.x), 0.0).normalized()
		quad(key, [p0, p1, p2, p3], n,
			[Vector2(0.0, 0.0), Vector2(a.distance_to(b), 0.0),
			 Vector2(a.distance_to(b), depth), Vector2(0.0, depth)])
	var front := []
	var back := []
	for i in profile.size():
		front.append(origin + Vector3(profile[i].x, profile[i].y, hz))
		back.append(origin + Vector3(profile[i].x, profile[i].y, -hz))
	poly(key, front, Vector3.BACK)
	poly(key, back, Vector3.FORWARD)


## Open jet cone along local +Z. UV.y runs 0 (nozzle) -> 1 (tip) so the flame
## shader can erode the plume and vertex() can throttle its length.
func flame_cone(key: String, radius: float, length: float, segs: int = 20,
		rows: int = 4, origin: Vector3 = Vector3.ZERO) -> void:
	var profile := [0.58, 1.0, 0.93, 0.66, 0.20]
	var step := TAU / float(segs)
	for j in rows:
		var t0 := float(j) / float(rows)
		var t1 := float(j + 1) / float(rows)
		var r0 := radius * _profile_at(profile, t0)
		var r1 := radius * _profile_at(profile, t1)
		for i in segs:
			var a0 := i * step
			var a1 := (i + 1) * step
			# Ragged silhouette: deterministic per-angle wobble so neighbouring
			# quads keep sharing vertices (no cracks).
			var w00 := 1.0 + 0.055 * sin(a0 * 3.0 + t0 * 5.0) + 0.030 * sin(a0 * 7.0 - t0 * 3.0)
			var w01 := 1.0 + 0.055 * sin(a0 * 3.0 + t1 * 5.0) + 0.030 * sin(a0 * 7.0 - t1 * 3.0)
			var w10 := 1.0 + 0.055 * sin(a1 * 3.0 + t0 * 5.0) + 0.030 * sin(a1 * 7.0 - t0 * 3.0)
			var w11 := 1.0 + 0.055 * sin(a1 * 3.0 + t1 * 5.0) + 0.030 * sin(a1 * 7.0 - t1 * 3.0)
			var z00 := t0 * length * (1.0 + 0.035 * sin(a0 * 5.0 + 1.0))
			var z01 := t1 * length * (1.0 + 0.035 * sin(a0 * 5.0 + 1.0))
			var z10 := t0 * length * (1.0 + 0.035 * sin(a1 * 5.0 + 1.0))
			var z11 := t1 * length * (1.0 + 0.035 * sin(a1 * 5.0 + 1.0))
			var p00 := origin + Vector3(cos(a0) * r0 * w00, sin(a0) * r0 * w00, z00)
			var p01 := origin + Vector3(cos(a0) * r1 * w01, sin(a0) * r1 * w01, z01)
			var p10 := origin + Vector3(cos(a1) * r0 * w10, sin(a1) * r0 * w10, z10)
			var p11 := origin + Vector3(cos(a1) * r1 * w11, sin(a1) * r1 * w11, z11)
			var n0 := Vector3(cos(a0), sin(a0), 0.35).normalized()
			var n1 := Vector3(cos(a1), sin(a1), 0.35).normalized()
			quad_n(key, [p00, p10, p11, p01], [n0, n1, n1, n0],
				[Vector2(a0 / TAU, t0), Vector2(a1 / TAU, t0),
				 Vector2(a1 / TAU, t1), Vector2(a0 / TAU, t1)])


func _profile_at(profile: Array, t: float) -> float:
	var f := t * float(profile.size() - 1)
	var i := clampi(int(floor(f)), 0, profile.size() - 2)
	return lerpf(profile[i], profile[i + 1], f - float(i))


# ------------------------------------------------------------------- commit ---
func commit(parent: Node3D, node_name: String, cast_shadow: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	for key in _keys:
		if _i[key].size() == 0:
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _v[key]
		arrays[Mesh.ARRAY_NORMAL] = _n[key]
		arrays[Mesh.ARRAY_TEX_UV] = _t[key]
		arrays[Mesh.ARRAY_INDEX] = _i[key]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if key in TANGENT_KEYS:
			var surface := SurfaceTool.new()
			surface.create_from(mesh, 0)
			surface.generate_tangents()
			mesh = surface.commit()
		mesh.surface_set_material(0, mats[key])
		var mi := MeshInstance3D.new()
		mi.name = "%s_%s" % [node_name, key]
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	parent.add_child(root)
	total_tris += tri_count
	_clear_geometry()
	return root


func _clear_geometry() -> void:
	for key in _keys:
		_v[key] = PackedVector3Array()
		_n[key] = PackedVector3Array()
		_t[key] = PackedVector2Array()
		_i[key] = PackedInt32Array()
	tri_count = 0


func triangle_total() -> int:
	return total_tris + tri_count
