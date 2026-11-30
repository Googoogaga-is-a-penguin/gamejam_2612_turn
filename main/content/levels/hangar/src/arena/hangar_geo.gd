extends RefCounted
## 三号船坞高精度参数化曲面几何工具库。
##
## 用倒角棱柱、旋转曲面（Lathe）、超椭圆放样机身（Superellipse Loft）、
## 参数化翼型（NACA 剖面）与圆弧弯管替代原始低面数方块和粗圆柱，
## 让船坞所有结构件、逃生飞行器、穿梭机和储罐具备真实航天工业轮廓与倒角高光。


## 倒角工业盒：所有 12 条棱带 45° 倒角，共 26 个面（44+ 三角形），高光沿棱线自然过渡。
static func chamfer_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		bevel := 0.08, rot := Vector3.ZERO) -> MeshInstance3D:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var b := minf(bevel, minf(hx, minf(hy, hz)) * 0.35)
	if b < 0.002:
		var bm := BoxMesh.new()
		bm.size = size
		return _place(parent, bm, pos, mat, rot)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ix := hx - b
	var iy := hy - b
	var iz := hz - b

	# 6 个主平面
	_quad(st, Vector3(-ix, hy, -iz), Vector3(ix, hy, -iz), Vector3(ix, hy, iz), Vector3(-ix, hy, iz))
	_quad(st, Vector3(-ix, -hy, iz), Vector3(ix, -hy, iz), Vector3(ix, -hy, -iz), Vector3(-ix, -hy, -iz))
	_quad(st, Vector3(-ix, iy, hz), Vector3(ix, iy, hz), Vector3(ix, -iy, hz), Vector3(-ix, -iy, hz))
	_quad(st, Vector3(ix, iy, -hz), Vector3(-ix, iy, -hz), Vector3(-ix, -iy, -hz), Vector3(ix, -iy, -hz))
	_quad(st, Vector3(hx, iy, iz), Vector3(hx, iy, -iz), Vector3(hx, -iy, -iz), Vector3(hx, -iy, iz))
	_quad(st, Vector3(-hx, iy, -iz), Vector3(-hx, iy, iz), Vector3(-hx, -iy, iz), Vector3(-hx, -iy, -iz))

	# 12 条倒角棱
	# 顶部 4 棱
	_quad(st, Vector3(-ix, hy, iz), Vector3(ix, hy, iz), Vector3(ix, iy, hz), Vector3(-ix, iy, hz))
	_quad(st, Vector3(ix, hy, -iz), Vector3(-ix, hy, -iz), Vector3(-ix, iy, -hz), Vector3(ix, iy, -hz))
	_quad(st, Vector3(ix, hy, iz), Vector3(ix, hy, -iz), Vector3(hx, iy, -iz), Vector3(hx, iy, iz))
	_quad(st, Vector3(-ix, hy, -iz), Vector3(-ix, hy, iz), Vector3(-hx, iy, iz), Vector3(-hx, iy, -iz))
	# 底部 4 棱
	_quad(st, Vector3(-ix, -iy, hz), Vector3(ix, -iy, hz), Vector3(ix, -hy, iz), Vector3(-ix, -hy, iz))
	_quad(st, Vector3(ix, -iy, -hz), Vector3(-ix, -iy, -hz), Vector3(-ix, -hy, -iz), Vector3(ix, -hy, -iz))
	_quad(st, Vector3(hx, -iy, iz), Vector3(hx, -iy, -iz), Vector3(ix, -hy, -iz), Vector3(ix, -hy, iz))
	_quad(st, Vector3(-hx, -iy, -iz), Vector3(-hx, -iy, iz), Vector3(-ix, -hy, iz), Vector3(-ix, -hy, -iz))
	# 竖向 4 棱
	_quad(st, Vector3(ix, iy, hz), Vector3(hx, iy, iz), Vector3(hx, -iy, iz), Vector3(ix, -iy, hz))
	_quad(st, Vector3(-hx, iy, iz), Vector3(-ix, iy, hz), Vector3(-ix, -iy, hz), Vector3(-hx, -iy, iz))
	_quad(st, Vector3(hx, iy, -iz), Vector3(ix, iy, -hz), Vector3(ix, -iy, -hz), Vector3(hx, -iy, -iz))
	_quad(st, Vector3(-ix, iy, -hz), Vector3(-hx, iy, -iz), Vector3(-hx, -iy, -iz), Vector3(-ix, -iy, -hz))

	# 8 个角三角面
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var px := Vector3(sx * hx, sy * iy, sz * iz)
				var py := Vector3(sx * ix, sy * hy, sz * iz)
				var pz := Vector3(sx * ix, sy * iy, sz * hz)
				if sx * sy * sz > 0.0:
					_tri(st, px, py, pz)
				else:
					_tri(st, px, pz, py)

	st.generate_normals()
	return _place(parent, st.commit(), pos, mat, rot)


## 参数化旋转曲面（Lathe）：绕 +Y 轴旋转 profile = [[r, y], ...]，用于压力容器封头、
## 拉瓦尔喷管、鼻锥、法兰与气瓶肩部。
static func lathe(parent: Node3D, profile: Array, segments: int, pos: Vector3,
		mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := profile.size()
	if rings < 2:
		return null
	var total_h := maxf(absf(float(profile[rings - 1][1]) - float(profile[0][1])), 0.001)
	var y0 := float(profile[0][1])

	for i in range(rings - 1):
		var r0 := float(profile[i][0])
		var yy0 := float(profile[i][1])
		var r1 := float(profile[i + 1][0])
		var yy1 := float(profile[i + 1][1])
		var v0 := (yy0 - y0) / total_h
		var v1 := (yy1 - y0) / total_h
		for s in segments:
			var a0 := TAU * float(s) / float(segments)
			var a1 := TAU * float(s + 1) / float(segments)
			var u0 := float(s) / float(segments)
			var u1 := float(s + 1) / float(segments)
			var p00 := Vector3(cos(a0) * r0, yy0, sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, yy0, sin(a1) * r0)
			var p01 := Vector3(cos(a0) * r1, yy1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, yy1, sin(a1) * r1)
			if r0 > 0.0005:
				_tri_uv(st, p00, p01, p10, Vector2(u0, v0), Vector2(u0, v1), Vector2(u1, v0))
			if r1 > 0.0005:
				_tri_uv(st, p10, p01, p11, Vector2(u1, v0), Vector2(u0, v1), Vector2(u1, v1))

	st.generate_normals()
	return _place(parent, st.commit(), pos, mat, rot)


## 参数化超椭圆放样机身（沿 X 轴）：
## sections 为 [[x, half_z, half_y, y_offset, power], ...]
## 截面方程 |z/a|^p + |y/b|^p = 1，可精确塑造流线型航天器与企业高层逃生艇船体。
static func superellipse_loft(parent: Node3D, sections: Array, segments: int,
		pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_sec := sections.size()
	if n_sec < 2:
		return null

	var rings: Array = []
	for sec in sections:
		var x := float(sec[0])
		var az := float(sec[1])
		var ay := float(sec[2])
		var yoff := float(sec[3])
		var pw := float(sec[4])
		var exp_p := 2.0 / maxf(pw, 0.5)
		var ring: Array[Vector3] = []
		for s in segments + 1:
			var a := TAU * float(s) / float(segments)
			var ca := cos(a)
			var sa := sin(a)
			var z := signf(ca) * pow(absf(ca), exp_p) * az
			var y := yoff + signf(sa) * pow(absf(sa), exp_p) * ay
			ring.append(Vector3(x, y, z))
		rings.append(ring)

	for i in range(n_sec - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var v0 := float(i) / float(n_sec - 1)
		var v1 := float(i + 1) / float(n_sec - 1)
		for s in segments:
			var u0 := float(s) / float(segments)
			var u1 := float(s + 1) / float(segments)
			var p00: Vector3 = r0[s]
			var p10: Vector3 = r0[s + 1]
			var p01: Vector3 = r1[s]
			var p11: Vector3 = r1[s + 1]
			_tri_uv(st, p00, p10, p01, Vector2(u0, v0), Vector2(u1, v0), Vector2(u0, v1))
			_tri_uv(st, p10, p11, p01, Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))

	st.generate_normals()
	return _place(parent, st.commit(), pos, mat, rot)


## 参数化 NACA 翼型后掠机翼（沿 Z 轴向 side = ±1 展向放样）。
static func airfoil_wing(parent: Node3D, root_chord: float, tip_chord: float, span: float,
		sweep_x: float, thickness_ratio: float, dihedral_y: float, side: float,
		pos: Vector3, mat: Material, span_steps := 6, chord_steps := 14) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var sections: Array = []
	for j in span_steps + 1:
		var f := float(j) / float(span_steps)
		var chord := lerpf(root_chord, tip_chord, f)
		var lead_x := sweep_x * f
		var y_base := dihedral_y * f
		var z := side * span * f
		var ring: Array[Vector3] = []
		# 绕翼型轮廓一圈：上表面（前缘→后缘）+ 下表面（后缘→前缘）
		for i in chord_steps + 1:
			var t := float(i) / float(chord_steps)
			var yt := 5.0 * thickness_ratio * chord * (
				0.2969 * sqrt(maxf(t, 0.0)) - 0.1260 * t - 0.3516 * t * t + 0.2843 * t * t * t - 0.1015 * t * t * t * t
			)
			var camber := 0.025 * chord * sin(PI * t)
			ring.append(Vector3(lead_x - t * chord, y_base + camber + yt, z))
		for i in range(chord_steps - 1, 0, -1):
			var t := float(i) / float(chord_steps)
			var yt := 5.0 * thickness_ratio * chord * (
				0.2969 * sqrt(maxf(t, 0.0)) - 0.1260 * t - 0.3516 * t * t + 0.2843 * t * t * t - 0.1015 * t * t * t * t
			)
			var camber := 0.025 * chord * sin(PI * t)
			ring.append(Vector3(lead_x - t * chord, y_base + camber - yt * 0.72, z))
		ring.append(ring[0])
		sections.append(ring)

	var m: int = sections[0].size() - 1
	for j in span_steps:
		var r0: Array = sections[j]
		var r1: Array = sections[j + 1]
		for i in m:
			var p00: Vector3 = r0[i]
			var p10: Vector3 = r0[i + 1]
			var p01: Vector3 = r1[i]
			var p11: Vector3 = r1[i + 1]
			if side > 0.0:
				_tri(st, p00, p01, p10)
				_tri(st, p10, p01, p11)
			else:
				_tri(st, p00, p10, p01)
				_tri(st, p10, p11, p01)

	# 翼尖封口
	var tip_ring: Array = sections[span_steps]
	var tc := Vector3.ZERO
	for i in m:
		tc += tip_ring[i]
	tc /= float(m)
	for i in m:
		if side > 0.0:
			_tri(st, tc, tip_ring[i + 1], tip_ring[i])
		else:
			_tri(st, tc, tip_ring[i], tip_ring[i + 1])

	st.generate_normals()
	return _place(parent, st.commit(), pos, mat, Vector3.ZERO)


## 平滑圆弧弯管（XY 平面内绕原点从 0 弯到 arc_angle）。
static func pipe_elbow(parent: Node3D, bend_r: float, tube_r: float, arc_angle: float,
		arc_segs: int, tube_segs: int, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in arc_segs + 1:
		var a := arc_angle * float(i) / float(arc_segs)
		var ca := cos(a)
		var sa := sin(a)
		var c := Vector3(ca * bend_r, sa * bend_r, 0.0)
		var rad := Vector3(ca, sa, 0.0)
		var ring: Array[Vector3] = []
		for j in tube_segs + 1:
			var b := TAU * float(j) / float(tube_segs)
			ring.append(c + (rad * cos(b) + Vector3.BACK * sin(b)) * tube_r)
		rings.append(ring)
	for i in arc_segs:
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for j in tube_segs:
			_tri(st, r0[j], r1[j], r0[j + 1])
			_tri(st, r0[j + 1], r1[j], r1[j + 1])
	st.generate_normals()
	return _place(parent, st.commit(), pos, mat, rot)


## 高分段平滑圆柱。
static func smooth_cylinder(parent: Node3D, r_top: float, r_bot: float, height: float,
		segs: int, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = height
	cm.radial_segments = segs
	cm.rings = 2
	return _place(parent, cm, pos, mat, rot)


static func _place(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func _tri_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		uva: Vector2, uvb: Vector2, uvc: Vector2) -> void:
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_uv(uvc)
	st.add_vertex(c)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)
