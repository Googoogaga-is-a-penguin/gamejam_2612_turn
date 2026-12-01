extends RefCounted
## Small procedural mesh accumulator for the central tower module.
##
## Every primitive is emitted into a per-material surface (SurfaceTool) and
## committed as one ArrayMesh.  One surface == one draw call, so the whole tower
## body costs as many draw calls as it has material keys.
##
## Geometry is authored in METRES.  The caller parents the MeshInstance under a
## node scaled by U (1/0.547) so the shaders can work in stable metre space.

var _tools := {}
var _order: Array[String] = []
var _tris := {}
var _verts := {}


func _tool(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
		_order.append(key)
		_tris[key] = 0
		_verts[key] = 0
	return _tools[key]


static func _basis_from_dir(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


func add_vertex(st: SurfaceTool, p: Vector3, n: Vector3, uv: Vector2, c: Color) -> void:
	st.set_normal(n)
	st.set_uv(uv)
	st.set_color(c)
	st.add_vertex(p)


## Axis-aligned-in-local box, transformed by xf.
func box(key: String, xf: Transform3D, size: Vector3, c: Color, uv_scale := 1.0) -> void:
	var st := _tool(key)
	var b := xf.basis
	var o := xf.origin
	var h := size * 0.5
	var corners := [
		o + b * Vector3(-h.x, -h.y, -h.z), o + b * Vector3(h.x, -h.y, -h.z),
		o + b * Vector3(h.x, h.y, -h.z), o + b * Vector3(-h.x, h.y, -h.z),
		o + b * Vector3(-h.x, -h.y, h.z), o + b * Vector3(h.x, -h.y, h.z),
		o + b * Vector3(h.x, h.y, h.z), o + b * Vector3(-h.x, h.y, h.z),
	]
	# face: [corner indices CCW from outside, normal, u axis, v axis, u size, v size]
	var faces := [
		[[4, 5, 6, 7], Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0), size.x, size.y],
		[[1, 0, 3, 2], Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0), size.x, size.y],
		[[5, 1, 2, 6], Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), size.z, size.y],
		[[0, 4, 7, 3], Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), size.z, size.y],
		[[7, 6, 2, 3], Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), size.x, size.z],
		[[0, 1, 5, 4], Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), size.x, size.z],
	]
	for f in faces:
		var idx: Array = f[0]
		var n: Vector3 = b * (f[1] as Vector3)
		var ua: Vector3 = b * (f[2] as Vector3)
		var va: Vector3 = b * (f[3] as Vector3)
		var us: float = f[4]
		var vs: float = f[5]
		var quad: Array[Vector3] = []
		for i in idx:
			quad.append(corners[i])
		var uv0 := Vector2(0, 0) * uv_scale
		var uv1 := Vector2(us, 0) * uv_scale
		var uv2 := Vector2(us, vs) * uv_scale
		var uv3 := Vector2(0, vs) * uv_scale
		add_vertex(st, quad[0], n, uv0, c)
		add_vertex(st, quad[2], n, uv2, c)
		add_vertex(st, quad[1], n, uv1, c)
		add_vertex(st, quad[0], n, uv0, c)
		add_vertex(st, quad[3], n, uv3, c)
		add_vertex(st, quad[2], n, uv2, c)
		_verts[key] += 6
		_tris[key] += 2


## Untransformed box helper (centre / size).
func box_at(key: String, center: Vector3, size: Vector3, c: Color, uv_scale := 1.0) -> void:
	box(key, Transform3D(Basis.IDENTITY, center), size, c, uv_scale)


## Oriented box between two points with a given cross-section (w along side, h along up).
func beam(key: String, p0: Vector3, p1: Vector3, w: float, h: float, c: Color,
		up := Vector3.UP, uv_scale := 1.0) -> void:
	var dir := p1 - p0
	var length := dir.length()
	if length < 0.0001:
		return
	var y := dir / length
	var ref := up
	if absf(y.dot(ref)) > 0.98:
		ref = Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	var b := Basis(x * w, y * length, z * h)
	var xf := Transform3D(b, (p0 + p1) * 0.5)
	box(key, xf, Vector3.ONE, c, uv_scale)


## Cylinder between two points.
func cyl(key: String, p0: Vector3, p1: Vector3, r0: float, r1: float, sides: int, c: Color,
		caps := true, uv_scale := 1.0) -> void:
	var st := _tool(key)
	var dir := p1 - p0
	var length := dir.length()
	if length < 0.0001:
		return
	var b := _basis_from_dir(dir)
	var x := b.x
	var z := b.z
	var circ := maxi(3, sides)
	for i in circ:
		var a0 := TAU * float(i) / float(circ)
		var a1 := TAU * float(i + 1) / float(circ)
		var d0 := x * cos(a0) + z * sin(a0)
		var d1 := x * cos(a1) + z * sin(a1)
		var q0 := p0 + d0 * r0
		var q1 := p0 + d1 * r0
		var q2 := p1 + d1 * r1
		var q3 := p1 + d0 * r1
		var n0 := (d0 + d1).normalized()
		var u0 := float(i) / float(circ) * TAU * maxf(r0, r1) * uv_scale
		var u1 := float(i + 1) / float(circ) * TAU * maxf(r0, r1) * uv_scale
		add_vertex(st, q0, n0, Vector2(u0, 0), c)
		add_vertex(st, q2, n0, Vector2(u1, length * uv_scale), c)
		add_vertex(st, q1, n0, Vector2(u1, 0), c)
		add_vertex(st, q0, n0, Vector2(u0, 0), c)
		add_vertex(st, q3, n0, Vector2(u0, length * uv_scale), c)
		add_vertex(st, q2, n0, Vector2(u1, length * uv_scale), c)
		_verts[key] += 6
		_tris[key] += 2
	# Caps are intentionally skipped: truss tubes are thin and open ends are
	# never visible; fan triangulation would double the vertex count.


## Free quad a-b-c-d (CCW seen from the front).
func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		uv0 := Vector2(0, 0), uv1 := Vector2(1, 0), uv2 := Vector2(1, 1), uv3 := Vector2(0, 1)) -> void:
	var st := _tool(key)
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-8:
		return
	n = n.normalized()
	add_vertex(st, a, n, uv0, col)
	add_vertex(st, c, n, uv2, col)
	add_vertex(st, b, n, uv1, col)
	add_vertex(st, a, n, uv0, col)
	add_vertex(st, d, n, uv3, col)
	add_vertex(st, c, n, uv2, col)
	_verts[key] += 6
	_tris[key] += 2


## Horizontal quad on the XZ plane at height y (upward normal).
func plate(key: String, cx: float, cz: float, hx: float, hz: float, y: float, col: Color,
		uv_rect := Rect2(0, 0, 1, 1)) -> void:
	quad(key,
		Vector3(cx - hx, y, cz + hz), Vector3(cx + hx, y, cz + hz),
		Vector3(cx + hx, y, cz - hz), Vector3(cx - hx, y, cz - hz), col,
		uv_rect.position,
		Vector2(uv_rect.end.x, uv_rect.position.y),
		uv_rect.end,
		Vector2(uv_rect.position.x, uv_rect.end.y))


func tri_count() -> int:
	var total := 0
	for k in _order:
		total += int(_tris[k])
	return total


func surface_keys() -> Array[String]:
	return _order.duplicate()


## Commit to an ArrayMesh; surfaces are in the same order as surface_keys().
func commit() -> ArrayMesh:
	var used: Array[String] = []
	for key in _order:
		if int(_tris[key]) > 0:
			used.append(key)
	_order = used
	var mesh := ArrayMesh.new()
	for key in _order:
		var st: SurfaceTool = _tools[key]
		st.index()
		st.generate_tangents()
		var arrays := st.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
