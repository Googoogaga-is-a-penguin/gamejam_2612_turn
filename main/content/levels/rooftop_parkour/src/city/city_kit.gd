class_name RooftopCityKit
extends RefCounted
## Shared mesh kit for rooftop_parkour city archetypes.
##
## All geometry is authored in METRES and with metre-scaled UVs.  The city
## streamer converts metres to game units once, at the streamed world root.
##
## Frozen interface (lower/upper archetypes rely on this):
##   box(size: Vector3, xf: Transform3D = IDENTITY, uv_scale := 1.0) -> ArrayMesh
##   quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> ArrayMesh
##   cylinder(radius: float, height: float, segments: int, xf: Transform3D) -> ArrayMesh
##
## `box` is centred on its origin.  `cylinder` starts at y=0 and grows to +height
## (so a pipe can be placed directly with xf.origin).  `quad` takes four corners
## in winding order and bakes them as-is (no transform).
##
## Meshes are single-surface ArrayMesh resources with VERTEX / NORMAL / TEX_UV /
## INDEX.  Archetypes return them from build_lot() together with a material key;
## the city core merges them per chunk and applies the shared shader.

const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY


static func box(size: Vector3, xf: Transform3D = Transform3D.IDENTITY, uv_scale := 1.0) -> ArrayMesh:
	var h := size * 0.5
	var p := [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z),
		Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	# Same face order / winding as the project's proven encounter kit.
	_add_quad(verts, norms, uvs, idx, p[1], p[2], p[6], p[5], Vector3.RIGHT,
		Vector2(0, 0), Vector2(0, size.y), Vector2(size.z, size.y), Vector2(size.z, 0), uv_scale)
	_add_quad(verts, norms, uvs, idx, p[0], p[4], p[7], p[3], Vector3.LEFT,
		Vector2(0, 0), Vector2(size.z, 0), Vector2(size.z, size.y), Vector2(0, size.y), uv_scale)
	_add_quad(verts, norms, uvs, idx, p[3], p[7], p[6], p[2], Vector3.UP,
		Vector2(0, 0), Vector2(0, size.z), Vector2(size.x, size.z), Vector2(size.x, 0), uv_scale)
	_add_quad(verts, norms, uvs, idx, p[0], p[1], p[5], p[4], Vector3.DOWN,
		Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.z), Vector2(0, size.z), uv_scale)
	_add_quad(verts, norms, uvs, idx, p[4], p[5], p[6], p[7], Vector3.BACK,
		Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.y), Vector2(0, size.y), uv_scale)
	_add_quad(verts, norms, uvs, idx, p[0], p[3], p[2], p[1], Vector3.FORWARD,
		Vector2(0, 0), Vector2(0, size.y), Vector2(size.x, size.y), Vector2(size.x, 0), uv_scale)
	return _finish(verts, norms, uvs, idx, xf)


static func make_uv_box(size: Vector3, xf: Transform3D = Transform3D.IDENTITY, uv_scale := 1.0) -> ArrayMesh:
	return box(size, xf, uv_scale)


static func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-12:
		n = (c - a).cross(d - b)
	if n.length_squared() < 1e-12:
		return null
	n = n.normalized()
	# Planar metric UVs chosen from the dominant normal axis.  This keeps
	# textures at 1 metre per UV unit on arbitrarily oriented quads.
	var an := n.abs()
	var ua := Vector2.ZERO
	var va := Vector2.ZERO
	if an.x >= an.y and an.x >= an.z:
		ua = Vector2(0, 1)   # z
		va = Vector2(0, 0)   # y
	elif an.y >= an.z:
		ua = Vector2(1, 0)   # x
		va = Vector2(0, 1)   # z
	else:
		ua = Vector2(1, 0)   # x
		va = Vector2(0, 0)   # y
	var pts := [a, b, c, d]
	for i in 4:
		verts.append(pts[i])
		norms.append(n)
		uvs.append(Vector2(pts[i].dot(Vector3(ua.x, 0, ua.y)), pts[i].dot(Vector3(va.x, 0, va.y))))
	idx.append(0); idx.append(2); idx.append(1)
	idx.append(0); idx.append(3); idx.append(2)
	return _finish(verts, norms, uvs, idx, Transform3D.IDENTITY)


static func cylinder(radius: float, height: float, segments := 10,
		xf: Transform3D = Transform3D.IDENTITY, caps := true) -> ArrayMesh:
	segments = maxi(3, segments)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var step := TAU / float(segments)
	var r := maxf(radius, 0.001)
	for i in segments:
		var a0 := i * step
		var a1 := (i + 1) * step
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var n0 := Vector3(c0, 0, s0)
		var n1 := Vector3(c1, 0, s1)
		var p00 := Vector3(c0 * r, 0, s0 * r)
		var p01 := Vector3(c0 * r, height, s0 * r)
		var p10 := Vector3(c1 * r, 0, s1 * r)
		var p11 := Vector3(c1 * r, height, s1 * r)
		var base := verts.size()
		verts.append(p00); verts.append(p10); verts.append(p11); verts.append(p01)
		norms.append(n0); norms.append(n1); norms.append(n1); norms.append(n0)
		uvs.append(Vector2(a0 * r, 0)); uvs.append(Vector2(a1 * r, 0))
		uvs.append(Vector2(a1 * r, height)); uvs.append(Vector2(a0 * r, height))
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
		idx.append(base); idx.append(base + 3); idx.append(base + 2)
	if caps:
		if height >= 0.0:
			var top_base := verts.size()
			for i in segments:
				var a := i * step
				verts.append(Vector3(cos(a) * r, height, sin(a) * r))
				norms.append(Vector3.UP)
				uvs.append(Vector2(cos(a) * r, sin(a) * r))
			for i in segments:
				idx.append(top_base + i)
				idx.append(top_base + (i + 1) % segments)
				idx.append(top_base + segments)  # will be clamped below
			# replace the accidental centre index with a real centre vertex
			verts.append(Vector3(0, height, 0)); norms.append(Vector3.UP); uvs.append(Vector2.ZERO)
			var centre := verts.size() - 1
			var tail := idx.size()
			for i in segments:
				idx[tail - segments * 3 + i * 3 + 2] = centre
		var bot_base := verts.size()
		for i in segments:
			var a := i * step
			verts.append(Vector3(cos(a) * r, 0, sin(a) * r))
			norms.append(Vector3.DOWN)
			uvs.append(Vector2(cos(a) * r, sin(a) * r))
		for i in segments:
			idx.append(bot_base + i)
			idx.append(bot_base + (i + 1) % segments)
			idx.append(bot_base + segments)
		verts.append(Vector3(0, 0, 0)); norms.append(Vector3.DOWN); uvs.append(Vector2.ZERO)
		var c2 := verts.size() - 1
		var tail2 := idx.size()
		for i in segments:
			idx[tail2 - segments * 3 + i * 3 + 2] = c2
	return _finish(verts, norms, uvs, idx, xf)


## Pipe / cable helper: a capped cylinder between two world-space (metre) points.
static func cylinder_between(a: Vector3, b: Vector3, radius := 0.08, segments := 8) -> ArrayMesh:
	var d := b - a
	var len := d.length()
	if len < 0.0001:
		return null
	var y := d / len
	var helper := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := y.cross(helper).normalized()
	var z := x.cross(y).normalized()
	var basis := Basis(x, y, z).scaled(Vector3.ONE)
	var xf := Transform3D(basis, a)
	return cylinder(radius, len, segments, xf)


## Frustum box: bottom `size`, top footprint scaled by `top_scale` around Y.
static func prism(size: Vector3, top_scale := Vector2(1, 1), xf: Transform3D = Transform3D.IDENTITY) -> ArrayMesh:
	var h := size * 0.5
	var tx := h.x * top_scale.x
	var tz := h.z * top_scale.y
	var b := [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
	]
	var t := [
		Vector3(-tx, h.y, -tz), Vector3(tx, h.y, -tz),
		Vector3(tx, h.y, tz), Vector3(-tx, h.y, tz),
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in 4:
		var j := (i + 1) % 4
		var bb: Vector3 = b[i]
		var bj: Vector3 = b[j]
		var tt: Vector3 = t[i]
		var n: Vector3 = (bj - bb).cross(tt - bb).normalized()
		var base := verts.size()
		verts.append(b[i]); verts.append(b[j]); verts.append(t[j]); verts.append(t[i])
		for k in 4:
			norms.append(n)
		uvs.append(Vector2(0, 0))
		uvs.append(Vector2(b[i].distance_to(b[j]), 0))
		uvs.append(Vector2(b[i].distance_to(b[j]), size.y))
		uvs.append(Vector2(0, size.y))
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
		idx.append(base); idx.append(base + 3); idx.append(base + 2)
	# top and bottom
	var tb := verts.size()
	for v in t:
		verts.append(v); norms.append(Vector3.UP)
		uvs.append(Vector2(v.x, v.z))
	idx.append(tb); idx.append(tb + 2); idx.append(tb + 1)
	idx.append(tb); idx.append(tb + 3); idx.append(tb + 2)
	var bb := verts.size()
	for v in b:
		verts.append(v); norms.append(Vector3.DOWN)
		uvs.append(Vector2(v.x, v.z))
	idx.append(bb); idx.append(bb + 2); idx.append(bb + 1)
	idx.append(bb); idx.append(bb + 3); idx.append(bb + 2)
	return _finish(verts, norms, uvs, idx, xf)


## Flat billboard panel in local XY, facing +Z, with 0..1 UVs (unlike boxes,
## whose UVs are metre-scaled).  Used for emissive shop signs / rooftop boards.
static func billboard(size: Vector2, xf: Transform3D = Transform3D.IDENTITY) -> ArrayMesh:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var verts := PackedVector3Array([
		Vector3(-hx, -hy, 0), Vector3(hx, -hy, 0),
		Vector3(hx, hy, 0), Vector3(-hx, hy, 0),
	])
	var norms := PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	var uvs := PackedVector2Array([
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
	])
	var idx := PackedInt32Array([0, 2, 1, 0, 3, 2])
	return _finish(verts, norms, uvs, idx, xf)


## Returns a copy of `mesh` with a flat vertex-colour tint.  The city shader
## multiplies COLOR into the procedural albedo / emission.
static func tint(mesh: ArrayMesh, color: Color) -> ArrayMesh:
	if mesh == null:
		return null
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var vc: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var cols := PackedColorArray()
		cols.resize(vc)
		cols.fill(color)
		arr[Mesh.ARRAY_COLOR] = cols
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mesh.surface_get_format(s))
	return out


static func xf_at(pos: Vector3, yaw := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), pos)


static func mesh_from_arrays(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, idx: PackedInt32Array) -> ArrayMesh:
	return _finish(verts, norms, uvs, idx, Transform3D.IDENTITY)


# ---------------------------------------------------------------- internals ---

static func _add_quad(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, idx: PackedInt32Array,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, uv_scale: float) -> void:
	var base := verts.size()
	verts.append(a); verts.append(b); verts.append(c); verts.append(d)
	norms.append(n); norms.append(n); norms.append(n); norms.append(n)
	uvs.append(ua * uv_scale); uvs.append(ub * uv_scale)
	uvs.append(uc * uv_scale); uvs.append(ud * uv_scale)
	idx.append(base); idx.append(base + 2); idx.append(base + 1)
	idx.append(base); idx.append(base + 3); idx.append(base + 2)


static func _finish(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, idx: PackedInt32Array, xf: Transform3D) -> ArrayMesh:
	var identity := xf == Transform3D.IDENTITY
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	if identity:
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
	else:
		var v2 := PackedVector3Array()
		var n2 := PackedVector3Array()
		v2.resize(verts.size())
		n2.resize(norms.size())
		for i in verts.size():
			v2[i] = xf * verts[i]
			n2[i] = (xf.basis * norms[i]).normalized()
		arr[Mesh.ARRAY_VERTEX] = v2
		arr[Mesh.ARRAY_NORMAL] = n2
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
