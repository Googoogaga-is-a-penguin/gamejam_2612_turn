extends RefCounted
## Small procedural mesh accumulator for the central tower & antenna plaza module.
##
## Every primitive is emitted into a per-material surface (SurfaceTool) and
## committed as one ArrayMesh. One surface == one draw call, so the whole tower
## body costs as many draw calls as it has material keys.
##
## Geometry is authored in METRES. The caller parents the MeshInstance under a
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
		var n: Vector3 = (b * (f[1] as Vector3)).normalized()
		var us: float = f[4]
		var vs: float = f[5]
		var q: Array[Vector3] = []
		for i in idx:
			q.append(corners[i])
		var uv0 := Vector2(0, 0) * uv_scale
		var uv1 := Vector2(us, 0) * uv_scale
		var uv2 := Vector2(us, vs) * uv_scale
		var uv3 := Vector2(0, vs) * uv_scale
		add_vertex(st, q[0], n, uv0, c)
		add_vertex(st, q[2], n, uv2, c)
		add_vertex(st, q[1], n, uv1, c)
		add_vertex(st, q[0], n, uv0, c)
		add_vertex(st, q[3], n, uv3, c)
		add_vertex(st, q[2], n, uv2, c)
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
	if caps and false:
		pass


## Smooth 3D tubular torus with normalized circumferential UV.x [0..uv_turns] and cross-section UV.y [0..1].
func torus(key: String, center: Vector3, rot: Basis, major_r: float, minor_r: float,
		segs: int, sides: int, c: Color, uv_turns := 1.0) -> void:
	var st := _tool(key)
	var n_seg := maxi(8, segs)
	var n_side := maxi(4, sides)
	for i in n_seg:
		var u0 := float(i) / float(n_seg)
		var u1 := float(i + 1) / float(n_seg)
		var a0 := u0 * TAU
		var a1 := u1 * TAU
		var rad0 := Vector3(cos(a0), 0.0, sin(a0))
		var rad1 := Vector3(cos(a1), 0.0, sin(a1))
		var c0 := center + rot * (rad0 * major_r)
		var c1 := center + rot * (rad1 * major_r)
		for j in n_side:
			var v0 := float(j) / float(n_side)
			var v1 := float(j + 1) / float(n_side)
			var b0 := v0 * TAU
			var b1 := v1 * TAU
			var sn00 := (rot * (rad0 * cos(b0) + Vector3.UP * sin(b0))).normalized()
			var sn01 := (rot * (rad0 * cos(b1) + Vector3.UP * sin(b1))).normalized()
			var sn11 := (rot * (rad1 * cos(b1) + Vector3.UP * sin(b1))).normalized()
			var sn10 := (rot * (rad1 * cos(b0) + Vector3.UP * sin(b0))).normalized()
			var p00 := c0 + sn00 * minor_r
			var p01 := c0 + sn01 * minor_r
			var p11 := c1 + sn11 * minor_r
			var p10 := c1 + sn10 * minor_r
			add_vertex(st, p00, sn00, Vector2(u0 * uv_turns, v0), c)
			add_vertex(st, p11, sn11, Vector2(u1 * uv_turns, v1), c)
			add_vertex(st, p10, sn10, Vector2(u1 * uv_turns, v0), c)
			add_vertex(st, p00, sn00, Vector2(u0 * uv_turns, v0), c)
			add_vertex(st, p01, sn01, Vector2(u0 * uv_turns, v1), c)
			add_vertex(st, p11, sn11, Vector2(u1 * uv_turns, v1), c)
			_verts[key] += 6
			_tris[key] += 2


## Crossed-ribbon astrolabe star-ring (both vertical cylindrical band and horizontal radial band
## so it reads with crisp volume from straight underneath AND from the side horizon!).
func ribbon_ring(key: String, center: Vector3, rot: Basis, radius: float,
		width_radial: float, height_axial: float, segs: int, c: Color) -> void:
	var n_seg := maxi(16, segs)
	var hr := width_radial * 0.5
	var hy := height_axial * 0.5
	for i in n_seg:
		var u0 := float(i) / float(n_seg)
		var u1 := float(i + 1) / float(n_seg)
		var a0 := u0 * TAU
		var a1 := u1 * TAU
		var r0 := Vector3(cos(a0), 0.0, sin(a0))
		var r1 := Vector3(cos(a1), 0.0, sin(a1))
		# Axial ribbon (visible from horizon & oblique angles)
		var v_a := center + rot * (r0 * radius - Vector3.UP * hy)
		var v_b := center + rot * (r1 * radius - Vector3.UP * hy)
		var v_c := center + rot * (r1 * radius + Vector3.UP * hy)
		var v_d := center + rot * (r0 * radius + Vector3.UP * hy)
		quad(key, v_a, v_b, v_c, v_d, c,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))
		# Radial disc ribbon (visible when looking straight up from the plaza deck!)
		var h_a := center + rot * (r0 * (radius - hr))
		var h_b := center + rot * (r1 * (radius - hr))
		var h_c := center + rot * (r1 * (radius + hr))
		var h_d := center + rot * (r0 * (radius + hr))
		quad(key, h_a, h_b, h_c, h_d, c,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0))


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
