extends RefCounted
## Static geometry batcher for the rooftop route.
## One SurfaceTool per (material, zone); commit() emits one MeshInstance3D per
## batch.  Every helper takes METERS and converts with U = 1 / 0.547.
## Box/quad winding follows the project's clockwise-front convention:
## for quad(a,b,c,d) with (b-a) x (d-a) = outward normal, triangles are
## (0,2,1) and (0,3,2).

const U := 1.0 / 0.547

var root: Node3D
var mats: Dictionary
var origin_m := Vector3.ZERO
var zone := "A"
var triangles := 0
var vertices := 0
var _verts := 0

var _batches := {}
var _order: Array = []
var _cur_key := ""


func _init(node: Node3D, materials: Dictionary, origin := Vector3.ZERO) -> void:
	root = node
	mats = materials
	origin_m = origin
	root.name = "RouteGeometry"


func set_zone(z: String) -> void:
	zone = z


func _w(p: Vector3) -> Vector3:
	return (p + origin_m) * U


func _st(mat: String) -> SurfaceTool:
	var key := mat + "|" + zone
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {"st": st, "mat": mat, "tri": 0, "n": 0}
		_order.append(key)
	_cur_key = key
	return _batches[key]["st"]


func _tally(mat: String, ntri: int) -> void:
	var key := mat + "|" + zone
	_batches[key]["tri"] = int(_batches[key]["tri"]) + ntri
	triangles += ntri


func _vert(st: SurfaceTool, p: Vector3, n: Vector3, uv: Vector2, col: Color) -> void:
	st.set_normal(n.normalized())
	st.set_uv(uv)
	st.set_color(col)
	st.add_vertex(_w(p))
	_verts += 1
	_batches[_cur_key]["n"] = int(_batches[_cur_key]["n"]) + 1


func _next_index() -> int:
	return int(_batches[_cur_key]["n"])


# ------------------------------------------------------------------ quads
func quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col := Color.WHITE, uv := Rect2(0, 0, 1, 1)) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-12:
		return
	quad_n(mat, a, b, c, d, n.normalized(), col, uv)


func quad_n(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		col := Color.WHITE, uv := Rect2(0, 0, 1, 1)) -> void:
	var st := _st(mat)
	var i := _next_index()
	var u0 := uv.position
	var u1 := Vector2(uv.end.x, uv.position.y)
	var u2 := uv.end
	var u3 := Vector2(uv.position.x, uv.end.y)
	_vert(st, a, n, u0, col)
	_vert(st, b, n, u1, col)
	_vert(st, c, n, u2, col)
	_vert(st, d, n, u3, col)
	st.add_index(i)
	st.add_index(i + 2)
	st.add_index(i + 1)
	st.add_index(i)
	st.add_index(i + 3)
	st.add_index(i + 2)
	_tally(mat, 2)


func quad_uv(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2, col := Color.WHITE) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-12:
		return
	quad_nv(mat, a, b, c, d, n.normalized(), n.normalized(), n.normalized(), n.normalized(),
		uv_a, uv_b, uv_c, uv_d, col)


func quad_nv(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3,
		uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2, col := Color.WHITE) -> void:
	var st := _st(mat)
	var i := _next_index()
	_vert(st, a, na, uv_a, col)
	_vert(st, b, nb, uv_b, col)
	_vert(st, c, nc, uv_c, col)
	_vert(st, d, nd, uv_d, col)
	st.add_index(i)
	st.add_index(i + 2)
	st.add_index(i + 1)
	st.add_index(i)
	st.add_index(i + 3)
	st.add_index(i + 2)
	_tally(mat, 2)


# ------------------------------------------------------------------ boxes
func box(mat: String, size: Vector3, center: Vector3, basis := Basis.IDENTITY,
		col := Color.WHITE) -> void:
	var h := size * 0.5
	var p := [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z),
		Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
	]
	for k in p.size():
		p[k] = basis * (p[k] as Vector3) + center
	var nx := basis * Vector3.RIGHT
	var ny := basis * Vector3.UP
	var nz := basis * Vector3.BACK
	# +X, -X, +Y, -Y, +Z, -Z
	quad_n(mat, p[1], p[5], p[6], p[2], nx, col)
	quad_n(mat, p[3], p[7], p[4], p[0], -nx, col)
	quad_n(mat, p[4], p[7], p[6], p[5], ny, col)
	quad_n(mat, p[3], p[0], p[1], p[2], -ny, col)
	quad_n(mat, p[2], p[6], p[7], p[3], nz, col)
	quad_n(mat, p[0], p[4], p[5], p[1], -nz, col)


func box_yaw(mat: String, size: Vector3, center: Vector3, yaw: float,
		col := Color.WHITE) -> void:
	box(mat, size, center, Basis(Vector3.UP, yaw), col)


func box_rot(mat: String, size: Vector3, center: Vector3, euler: Vector3,
		col := Color.WHITE) -> void:
	box(mat, size, center, Basis.from_euler(euler), col)


# ------------------------------------------------------------------ cylinders
## Y-axis cylinder (optionally rotated by basis).  bottom_r / top_r in meters.
func cyl(mat: String, bottom_r: float, top_r: float, height: float, center: Vector3,
		basis := Basis.IDENTITY, segs := 16, col := Color.WHITE, caps := true) -> void:
	var br := maxf(bottom_r, 0.0005)
	var tr := maxf(top_r, 0.0005)
	var y0 := -height * 0.5
	var y1 := height * 0.5
	var st := _st(mat)
	var ring0: Array[Vector3] = []
	var ring1: Array[Vector3] = []
	var n0: Array[Vector3] = []
	var n1: Array[Vector3] = []
	for i in segs:
		var a := TAU * float(i) / float(segs)
		var ca := cos(a)
		var sa := sin(a)
		var d := Vector3(ca, 0.0, sa)
		ring0.append(basis * (Vector3(ca * br, y0, sa * br)) + center)
		ring1.append(basis * (Vector3(ca * tr, y1, sa * tr)) + center)
		var slope := (br - tr) / maxf(height, 0.0001)
		n0.append((basis * (Vector3(ca, slope, sa))).normalized())
		n1.append((basis * (Vector3(ca, slope, sa))).normalized())
	for i in segs:
		var j := (i + 1) % segs
		var i0 := _next_index()
		_vert(st, ring0[i], n0[i], Vector2(float(i) / segs, 0.0), col)
		_vert(st, ring1[i], n1[i], Vector2(float(i) / segs, 1.0), col)
		_vert(st, ring1[j], n1[j], Vector2(float(j) / segs, 1.0), col)
		_vert(st, ring0[j], n0[j], Vector2(float(j) / segs, 0.0), col)
		st.add_index(i0)
		st.add_index(i0 + 2)
		st.add_index(i0 + 1)
		st.add_index(i0)
		st.add_index(i0 + 3)
		st.add_index(i0 + 2)
	_tally(mat, segs * 2)
	if caps:
		var up := (basis * Vector3.UP).normalized()
		var dn := -up
		var c1: Vector3 = basis * Vector3(0.0, y1, 0.0) + center
		var c0: Vector3 = basis * Vector3(0.0, y0, 0.0) + center
		for i in segs:
			var j := (i + 1) % segs
			var k := _next_index()
			_vert(st, c1, up, Vector2(0.5, 0.5), col)
			_vert(st, ring1[j], up, Vector2(0.5, 0.5), col)
			_vert(st, ring1[i], up, Vector2(0.5, 0.5), col)
			st.add_index(k)
			st.add_index(k + 1)
			st.add_index(k + 2)
			k = _next_index()
			_vert(st, c0, dn, Vector2(0.5, 0.5), col)
			_vert(st, ring0[i], dn, Vector2(0.5, 0.5), col)
			_vert(st, ring0[j], dn, Vector2(0.5, 0.5), col)
			st.add_index(k)
			st.add_index(k + 1)
			st.add_index(k + 2)
		_tally(mat, segs * 2)


func tube(mat: String, a: Vector3, b: Vector3, r: float, segs := 8, col := Color.WHITE) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return
	var q := Quaternion(Vector3.UP, d / length)
	cyl(mat, r, r, length, (a + b) * 0.5, Basis(q), segs, col, true)


# ------------------------------------------------------------------ rings / discs
## Horizontal annulus, normal +Y.
func ring(mat: String, inner: float, outer: float, center: Vector3, segs := 48,
		col := Color.WHITE) -> void:
	var st := _st(mat)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var i0 := center + Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var o0 := center + Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var o1 := center + Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		var i1 := center + Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		var k := _next_index()
		_vert(st, i0, Vector3.UP, Vector2(0, 0), col)
		_vert(st, i1, Vector3.UP, Vector2(0, 1), col)
		_vert(st, o1, Vector3.UP, Vector2(1, 1), col)
		_vert(st, o0, Vector3.UP, Vector2(1, 0), col)
		st.add_index(k)
		st.add_index(k + 2)
		st.add_index(k + 1)
		st.add_index(k)
		st.add_index(k + 3)
		st.add_index(k + 2)
	_tally(mat, segs * 2)


func disc(mat: String, radius: float, center: Vector3, segs := 32,
		col := Color.WHITE, up := true) -> void:
	var st := _st(mat)
	var n := Vector3.UP if up else Vector3.DOWN
	var c := _next_index()
	_vert(st, center, n, Vector2(0.5, 0.5), col)
	for i in segs + 1:
		var a := TAU * float(i) / float(segs)
		_vert(st, center + Vector3(cos(a) * radius, 0.0, sin(a) * radius), n,
			Vector2(cos(a) * 0.5 + 0.5, sin(a) * 0.5 + 0.5), col)
	if up:
		for i in segs:
			st.add_index(c)
			st.add_index(c + i + 2)
			st.add_index(c + i + 1)
	else:
		for i in segs:
			st.add_index(c)
			st.add_index(c + i + 1)
			st.add_index(c + i + 2)
	_tally(mat, segs)


# ------------------------------------------------------------------ commit
func commit(cast_off := ["glass", "glass_warm", "glass_rail", "neon", "lamp", "sign",
		"puddle", "ao", "paint_white", "paint_yellow", "paint_red"]) -> void:
	for key in _order:
		var entry: Dictionary = _batches[key]
		var mat_name := String(entry["mat"])
		var st: SurfaceTool = entry["st"]
		var mesh := st.commit()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + key.replace("|", "_")
		mi.mesh = mesh
		mi.material_override = mats.get(mat_name)
		if mi.material_override == null:
			push_warning("route_kit: missing material " + mat_name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			if cast_off.has(mat_name) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(mi)
	vertices = _verts
	print("[route] geometry: %d tris, %d verts, %d batches, %.1f k tris" % [triangles, vertices, _order.size(),
		float(triangles) / 1000.0])
