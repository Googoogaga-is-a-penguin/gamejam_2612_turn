extends RefCounted
## Lightweight metre-space geometry accumulator used by the fallback
## archetypes, the far LOD path and the skybridge builder.
##
## Creating one ArrayMesh per box is the single biggest generation cost in
## GDScript.  Archetypes that build their own massing can keep one Geo per
## material key and emit a handful of meshes per building instead of dozens.
## The city merger still bakes transforms / UV2 afterwards.
##
## All inputs are metres.  `add_box` is centred on its position; `add_cylinder`
## starts at pos.y and grows upward; `add_billboard` is a +Z-facing 0..1-UV
## quad (used with the billboard_frame shader).

var verts := PackedVector3Array()
var norms := PackedVector3Array()
var uvs := PackedVector2Array()
var cols := PackedColorArray()
var idx := PackedInt32Array()


func is_empty() -> bool:
	return verts.is_empty()


func tri_count() -> int:
	return idx.size() / 3


func add_box(size: Vector3, pos: Vector3, yaw := 0.0, tint := Color.WHITE, uv_scale := 1.0, uv_offset := Vector2.ZERO) -> void:
	var h := size * 0.5
	var b := Basis(Vector3.UP, yaw)
	var p := [
		pos + b * Vector3(-h.x, -h.y, -h.z), pos + b * Vector3(h.x, -h.y, -h.z),
		pos + b * Vector3(h.x, h.y, -h.z), pos + b * Vector3(-h.x, h.y, -h.z),
		pos + b * Vector3(-h.x, -h.y, h.z), pos + b * Vector3(h.x, -h.y, h.z),
		pos + b * Vector3(h.x, h.y, h.z), pos + b * Vector3(-h.x, h.y, h.z),
	]
	_quad(p[1], p[2], p[6], p[5], b * Vector3.RIGHT, Vector2(0, 0) + uv_offset, Vector2(0, size.y) + uv_offset, Vector2(size.z, size.y) + uv_offset, Vector2(size.z, 0) + uv_offset, tint, uv_scale)
	_quad(p[0], p[4], p[7], p[3], b * Vector3.LEFT, Vector2(0, 0) + uv_offset, Vector2(size.z, 0) + uv_offset, Vector2(size.z, size.y) + uv_offset, Vector2(0, size.y) + uv_offset, tint, uv_scale)
	_quad(p[3], p[7], p[6], p[2], b * Vector3.UP, Vector2(0, 0) + uv_offset, Vector2(0, size.z) + uv_offset, Vector2(size.x, size.z) + uv_offset, Vector2(size.x, 0) + uv_offset, tint, uv_scale)
	_quad(p[0], p[1], p[5], p[4], b * Vector3.DOWN, Vector2(0, 0) + uv_offset, Vector2(size.x, 0) + uv_offset, Vector2(size.x, size.z) + uv_offset, Vector2(0, size.z) + uv_offset, tint, uv_scale)
	_quad(p[4], p[5], p[6], p[7], b * Vector3.BACK, Vector2(0, 0) + uv_offset, Vector2(size.x, 0) + uv_offset, Vector2(size.x, size.y) + uv_offset, Vector2(0, size.y) + uv_offset, tint, uv_scale)
	_quad(p[0], p[3], p[2], p[1], b * Vector3.FORWARD, Vector2(0, 0) + uv_offset, Vector2(0, size.y) + uv_offset, Vector2(size.x, size.y) + uv_offset, Vector2(size.x, 0) + uv_offset, tint, uv_scale)


func add_cylinder(radius: float, height: float, segments := 8, pos := Vector3.ZERO, tint := Color.WHITE) -> void:
	var segs := maxi(3, segments)
	var r := maxf(radius, 0.001)
	var step := TAU / float(segs)
	for i in segs:
		var a0 := i * step
		var a1 := (i + 1) * step
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var p00 := pos + Vector3(c0 * r, 0, s0 * r)
		var p01 := pos + Vector3(c0 * r, height, s0 * r)
		var p10 := pos + Vector3(c1 * r, 0, s1 * r)
		var p11 := pos + Vector3(c1 * r, height, s1 * r)
		var n0 := Vector3(c0, 0, s0)
		var n1 := Vector3(c1, 0, s1)
		var base := verts.size()
		verts.append(p00); verts.append(p10); verts.append(p11); verts.append(p01)
		norms.append(n0); norms.append(n1); norms.append(n1); norms.append(n0)
		uvs.append(Vector2(a0 * r, 0)); uvs.append(Vector2(a1 * r, 0))
		uvs.append(Vector2(a1 * r, height)); uvs.append(Vector2(a0 * r, height))
		cols.append(tint); cols.append(tint); cols.append(tint); cols.append(tint)
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
		idx.append(base); idx.append(base + 3); idx.append(base + 2)
	# top cap
	var top := verts.size()
	for i in segs:
		var a := i * step
		verts.append(pos + Vector3(cos(a) * r, height, sin(a) * r))
		norms.append(Vector3.UP); uvs.append(Vector2(cos(a) * r, sin(a) * r)); cols.append(tint)
	verts.append(pos + Vector3(0, height, 0)); norms.append(Vector3.UP); uvs.append(Vector2.ZERO); cols.append(tint)
	var ctop := verts.size() - 1
	for i in segs:
		idx.append(top + i); idx.append(top + (i + 1) % segs); idx.append(ctop)


func add_mesh(mesh: Mesh, tint := Color.WHITE) -> void:
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if v.is_empty():
			continue
		var vc := v.size()
		var n := PackedVector3Array()
		var uv := PackedVector2Array()
		var col := PackedColorArray()
		if arr[Mesh.ARRAY_NORMAL] != null:
			n = arr[Mesh.ARRAY_NORMAL]
		if arr[Mesh.ARRAY_TEX_UV] != null:
			uv = arr[Mesh.ARRAY_TEX_UV]
		if arr[Mesh.ARRAY_COLOR] != null:
			col = arr[Mesh.ARRAY_COLOR]
		var ind := PackedInt32Array()
		if arr[Mesh.ARRAY_INDEX] != null:
			ind = arr[Mesh.ARRAY_INDEX]
		var base := verts.size()
		verts.append_array(v)
		if n.size() == vc:
			norms.append_array(n)
		else:
			var nn := PackedVector3Array(); nn.resize(vc); nn.fill(Vector3.UP)
			norms.append_array(nn)
		if uv.size() == vc:
			uvs.append_array(uv)
		else:
			var uu := PackedVector2Array(); uu.resize(vc)
			uvs.append_array(uu)
		var fc := PackedColorArray()
		fc.resize(vc)
		if col.size() == vc:
			for i in vc:
				fc[i] = col[i] * tint if tint != Color.WHITE else col[i]
		else:
			fc.fill(tint)
		cols.append_array(fc)
		if ind.is_empty():
			for i in vc:
				idx.append(base + i)
		else:
			for i in ind.size():
				idx.append(base + ind[i])


func add_billboard(size: Vector2, pos: Vector3, yaw := 0.0, tint := Color.WHITE) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var b := Basis(Vector3.UP, yaw)
	var p := [
		pos + b * Vector3(-hx, -hy, 0), pos + b * Vector3(hx, -hy, 0),
		pos + b * Vector3(hx, hy, 0), pos + b * Vector3(-hx, hy, 0),
	]
	var n := b * Vector3.BACK
	var base := verts.size()
	for i in 4:
		verts.append(p[i])
		norms.append(n)
		cols.append(tint)
	uvs.append(Vector2(0, 1)); uvs.append(Vector2(1, 1)); uvs.append(Vector2(1, 0)); uvs.append(Vector2(0, 0))
	idx.append(base); idx.append(base + 2); idx.append(base + 1)
	idx.append(base); idx.append(base + 3); idx.append(base + 2)


func build_arrays() -> Array:
	if verts.is_empty():
		return []
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


func build() -> ArrayMesh:
	var arr := build_arrays()
	if arr.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, tint: Color, uv_scale: float) -> void:
	var base := verts.size()
	verts.append(a); verts.append(b); verts.append(c); verts.append(d)
	norms.append(n); norms.append(n); norms.append(n); norms.append(n)
	uvs.append(ua * uv_scale); uvs.append(ub * uv_scale)
	uvs.append(uc * uv_scale); uvs.append(ud * uv_scale)
	cols.append(tint); cols.append(tint); cols.append(tint); cols.append(tint)
	idx.append(base); idx.append(base + 2); idx.append(base + 1)
	idx.append(base); idx.append(base + 3); idx.append(base + 2)
