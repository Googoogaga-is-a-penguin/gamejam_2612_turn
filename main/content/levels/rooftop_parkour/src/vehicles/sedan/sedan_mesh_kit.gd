extends RefCounted
## Procedural mesh helpers for the rooftop hover sedan.
##
## Everything is authored in CAR-LOCAL METERS: +X = right, +Y = up,
## -Z = forward, root origin = deck top centre.  Meshes are accumulated in
## one indexed SurfaceTool per material key so the finished car stays at a
## handful of draw calls.
##
## Godot's triangle front face is clockwise, so every triangle is oriented
## against a supplied "inside" reference point before it is emitted.  Smooth
## primitives (loft / lathe / torus / tube) share vertices and therefore get
## smooth normals from SurfaceTool.generate_normals().

var surfaces: Dictionary = {}
var materials: Dictionary = {}

var _counts: Dictionary = {}
var _cur: SurfaceTool
var _key := ""


func begin(key: String) -> void:
	if not surfaces.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[key] = st
		_counts[key] = 0
	_cur = surfaces[key]
	_key = key


func material(key: String, mat: Material) -> void:
	materials[key] = mat


# ---------------------------------------------------------------- low level

func _addv(p: Vector3, uv: Vector2) -> int:
	_cur.set_uv(uv)
	_cur.add_vertex(p)
	var i: int = _counts[_key]
	_counts[_key] = i + 1
	return i


func _tri_idx(i0: int, i1: int, i2: int, p0: Vector3, p1: Vector3, p2: Vector3, ref: Vector3) -> void:
	var n := (p2 - p0).cross(p1 - p0)
	if n.dot((p0 + p1 + p2) / 3.0 - ref) < 0.0:
		_cur.add_index(i0)
		_cur.add_index(i2)
		_cur.add_index(i1)
	else:
		_cur.add_index(i0)
		_cur.add_index(i1)
		_cur.add_index(i2)


func tri(key: String, p0: Vector3, p1: Vector3, p2: Vector3, ref: Vector3,
		uv0 := Vector2.ZERO, uv1 := Vector2.ZERO, uv2 := Vector2.ZERO) -> void:
	begin(key)
	var i0 := _addv(p0, uv0)
	var i1 := _addv(p1, uv1)
	var i2 := _addv(p2, uv2)
	_tri_idx(i0, i1, i2, p0, p1, p2, ref)


func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref: Vector3,
		uv_scale := 1.0) -> void:
	var u0 := Vector2.ZERO
	var u1 := Vector2(a.distance_to(b), 0.0) * uv_scale
	var u2 := u1 + Vector2(0.0, b.distance_to(c)) * uv_scale
	var u3 := Vector2(0.0, a.distance_to(d)) * uv_scale
	tri(key, a, b, c, ref, u0, u1, u2)
	tri(key, a, c, d, ref, u0, u2, u3)


# ---------------------------------------------------------------- solids

func box(key: String, center: Vector3, size: Vector3, basis := Basis.IDENTITY, uv_scale := 1.0) -> void:
	var h := size * 0.5
	var corners: Array[Vector3] = []
	for i in 8:
		var sx := 1.0 if (i & 1) else -1.0
		var sy := 1.0 if (i & 2) else -1.0
		var sz := 1.0 if (i & 4) else -1.0
		corners.append(center + basis * Vector3(sx * h.x, sy * h.y, sz * h.z))
	# indices: bit0 x, bit1 y, bit2 z
	var faces := [
		[0, 2, 6, 4], [1, 5, 7, 3],  # -X, +X
		[0, 4, 5, 1], [2, 3, 7, 6],  # -Y, +Y
		[0, 1, 3, 2], [4, 6, 7, 5],  # -Z, +Z
	]
	for f in faces:
		quad(key, corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]], center, uv_scale)


func lathe(key: String, profile: Array, center: Vector3, seg := 32, u_tiles := 6.0,
		v_scale := 1.0, cap_top := false, cap_bottom := false) -> void:
	# profile: Array[Vector2] of (radius, local y), any order.
	begin(key)
	var rings: Array = []
	var seg_count := seg
	for pi in profile.size():
		var r: float = profile[pi].x
		var y: float = profile[pi].y
		var ring: Array[int] = []
		for i in seg_count:
			var a := TAU * float(i) / float(seg_count)
			ring.append(_addv(center + Vector3(cos(a) * r, y, sin(a) * r),
				Vector2(float(i) / float(seg_count) * u_tiles, y * v_scale)))
		rings.append(ring)
	for pi in profile.size() - 1:
		var r0: float = profile[pi].x
		var r1: float = profile[pi + 1].x
		var y0: float = profile[pi].y
		var y1: float = profile[pi + 1].y
		var ref := center + Vector3(0.0, (y0 + y1) * 0.5, 0.0)
		for i in seg_count:
			var j := (i + 1) % seg_count
			var a := TAU * float(i) / float(seg_count)
			var b := TAU * float(j) / float(seg_count)
			var p0 := center + Vector3(cos(a) * r0, y0, sin(a) * r0)
			var p1 := center + Vector3(cos(b) * r0, y0, sin(b) * r0)
			var p2 := center + Vector3(cos(b) * r1, y1, sin(b) * r1)
			var p3 := center + Vector3(cos(a) * r1, y1, sin(a) * r1)
			_tri_idx(rings[pi][i], rings[pi][j], rings[pi + 1][j], p0, p1, p2, ref)
			_tri_idx(rings[pi][i], rings[pi + 1][j], rings[pi + 1][i], p0, p2, p3, ref)
	if cap_top:
		var r0: float = profile[0].x
		var y0: float = profile[0].y
		if r0 > 0.0005:
			var c0 := _addv(center + Vector3(0.0, y0, 0.0), Vector2(0.5, 0.5))
			var ref := center + Vector3(0.0, y0 - 0.2, 0.0)
			for i in seg_count:
				var j := (i + 1) % seg_count
				var a := TAU * float(i) / float(seg_count)
				var b := TAU * float(j) / float(seg_count)
				var p0 := center + Vector3(cos(a) * r0, y0, sin(a) * r0)
				var p1 := center + Vector3(cos(b) * r0, y0, sin(b) * r0)
				_tri_idx(rings[0][i], rings[0][j], c0, p0, p1, center + Vector3(0.0, y0, 0.0), ref)
	if cap_bottom:
		var n := profile.size() - 1
		var r0: float = profile[n].x
		var y0: float = profile[n].y
		if r0 > 0.0005:
			var c0 := _addv(center + Vector3(0.0, y0, 0.0), Vector2(0.5, 0.5))
			var ref := center + Vector3(0.0, y0 + 0.2, 0.0)
			for i in seg_count:
				var j := (i + 1) % seg_count
				var a := TAU * float(i) / float(seg_count)
				var b := TAU * float(j) / float(seg_count)
				var p0 := center + Vector3(cos(a) * r0, y0, sin(a) * r0)
				var p1 := center + Vector3(cos(b) * r0, y0, sin(b) * r0)
				_tri_idx(rings[n][i], rings[n][j], c0, p0, p1, center + Vector3(0.0, y0, 0.0), ref)


func torus(key: String, center: Vector3, major: float, minor: float, seg_u := 32, seg_v := 10,
		axis := Vector3.UP) -> void:
	begin(key)
	var basis := Basis.IDENTITY
	if axis.normalized().distance_to(Vector3.UP) > 0.001:
		basis = Basis(Quaternion(Vector3.UP, axis.normalized()).normalized())
	var rings: Array = []
	for i in seg_u:
		var a := TAU * float(i) / float(seg_u)
		var ca := Vector3(cos(a) * major, 0.0, sin(a) * major)
		var ring: Array[int] = []
		for j in seg_v:
			var b := TAU * float(j) / float(seg_v)
			var p := ca + Vector3(cos(a) * cos(b) * minor, sin(b) * minor, sin(a) * cos(b) * minor)
			ring.append(_addv(center + basis * p, Vector2(float(i) / float(seg_u) * 8.0, float(j) / float(seg_v))))
		rings.append(ring)
	for i in seg_u:
		var i2 := (i + 1) % seg_u
		var a := TAU * float(i) / float(seg_u)
		var a2 := TAU * float(i2) / float(seg_u)
		for j in seg_v:
			var j2 := (j + 1) % seg_v
			var b := TAU * float(j) / float(seg_v)
			var b2 := TAU * float(j2) / float(seg_v)
			var ca := Vector3(cos(a) * major, 0.0, sin(a) * major)
			var cb := Vector3(cos(a2) * major, 0.0, sin(a2) * major)
			var ref := center + basis * ((ca + cb) * 0.5)
			var p0 := basis * (ca + Vector3(cos(a) * cos(b) * minor, sin(b) * minor, sin(a) * cos(b) * minor)) + center
			var p1 := basis * (cb + Vector3(cos(a2) * cos(b) * minor, sin(b) * minor, sin(a2) * cos(b) * minor)) + center
			var p2 := basis * (cb + Vector3(cos(a2) * cos(b2) * minor, sin(b2) * minor, sin(a2) * cos(b2) * minor)) + center
			var p3 := basis * (ca + Vector3(cos(a) * cos(b2) * minor, sin(b2) * minor, sin(a) * cos(b2) * minor)) + center
			_tri_idx(rings[i][j], rings[i2][j], rings[i2][j2], p0, p1, p2, ref)
			_tri_idx(rings[i][j], rings[i2][j2], rings[i][j2], p0, p2, p3, ref)


func ellipsoid(key: String, center: Vector3, radii: Vector3, seg_u := 16, seg_v := 10,
		basis := Basis.IDENTITY) -> void:
	begin(key)
	var rings: Array = []
	for j in seg_v + 1:
		var phi := PI * float(j) / float(seg_v)
		var y := cos(phi)
		var rr := sin(phi)
		var ring: Array[int] = []
		for i in seg_u:
			var a := TAU * float(i) / float(seg_u)
			var local := Vector3(cos(a) * rr * radii.x, y * radii.y, sin(a) * rr * radii.z)
			ring.append(_addv(center + basis * local,
				Vector2(float(i) / float(seg_u) * 4.0, float(j) / float(seg_v))))
		rings.append(ring)
	for j in seg_v:
		for i in seg_u:
			var i2 := (i + 1) % seg_u
			var a := TAU * float(i) / float(seg_u)
			var a2 := TAU * float(i2) / float(seg_u)
			var ph0 := PI * float(j) / float(seg_v)
			var ph1 := PI * float(j + 1) / float(seg_v)
			var p0: Vector3 = center + basis * Vector3(cos(a) * sin(ph0) * radii.x, cos(ph0) * radii.y, sin(a) * sin(ph0) * radii.z)
			var p1: Vector3 = center + basis * Vector3(cos(a2) * sin(ph0) * radii.x, cos(ph0) * radii.y, sin(a2) * sin(ph0) * radii.z)
			var p2: Vector3 = center + basis * Vector3(cos(a2) * sin(ph1) * radii.x, cos(ph1) * radii.y, sin(a2) * sin(ph1) * radii.z)
			var p3: Vector3 = center + basis * Vector3(cos(a) * sin(ph1) * radii.x, cos(ph1) * radii.y, sin(a) * sin(ph1) * radii.z)
			_tri_idx(rings[j][i], rings[j][i2], rings[j + 1][i2], p0, p1, p2, center)
			_tri_idx(rings[j][i], rings[j + 1][i2], rings[j + 1][i], p0, p2, p3, center)


func tube(key: String, points: Array, radius: float, sides := 8, end_caps := false) -> void:
	begin(key)
	if points.size() < 2:
		return
	var rings: Array = []
	for pi in points.size():
		var p: Vector3 = points[pi]
		var tangent: Vector3
		if pi == 0:
			tangent = (points[1] - p).normalized()
		elif pi == points.size() - 1:
			tangent = (p - points[pi - 1]).normalized()
		else:
			tangent = ((points[pi + 1] - points[pi - 1]) as Vector3).normalized()
		var up := Vector3.UP
		if absf(tangent.dot(up)) > 0.94:
			up = Vector3.RIGHT
		var side := tangent.cross(up).normalized()
		var up2 := side.cross(tangent).normalized()
		var ring: Array[int] = []
		for i in sides:
			var a := TAU * float(i) / float(sides)
			var offset := side * cos(a) * radius + up2 * sin(a) * radius
			ring.append(_addv(p + offset, Vector2(float(i) / float(sides) * 4.0, float(pi) * 0.25)))
		rings.append(ring)
	for pi in points.size() - 1:
		var mid: Vector3 = ((points[pi] as Vector3) + (points[pi + 1] as Vector3)) * 0.5
		for i in sides:
			var j := (i + 1) % sides
			var a := TAU * float(i) / float(sides)
			var b := TAU * float(j) / float(sides)
			var t0: Vector3 = (points[pi + 1] - points[pi]).normalized()
			var up := Vector3.UP
			if absf(t0.dot(up)) > 0.94:
				up = Vector3.RIGHT
			var side := t0.cross(up).normalized()
			var up2 := side.cross(t0).normalized()
			var p0: Vector3 = points[pi] + side * cos(a) * radius + up2 * sin(a) * radius
			var p1: Vector3 = points[pi] + side * cos(b) * radius + up2 * sin(b) * radius
			var p2: Vector3 = points[pi + 1] + side * cos(b) * radius + up2 * sin(b) * radius
			var p3: Vector3 = points[pi + 1] + side * cos(a) * radius + up2 * sin(a) * radius
			_tri_idx(rings[pi][i], rings[pi][j], rings[pi + 1][j], p0, p1, p2, mid)
			_tri_idx(rings[pi][i], rings[pi + 1][j], rings[pi + 1][i], p0, p2, p3, mid)
	if end_caps:
		for pi in [0, points.size() - 1]:
			var p: Vector3 = points[pi]
			var tangent: Vector3 = ((points[1] - points[0]) as Vector3).normalized() if pi == 0 \
				else ((points[points.size() - 1] - points[points.size() - 2]) as Vector3).normalized()
			var c := _addv(p, Vector2(0.5, 0.5))
			var ref := p - tangent * 0.2 if pi == 0 else p + tangent * 0.2
			var n: int = points.size()
			var ring: Array = rings[0] if pi == 0 else rings[n - 1]
			for i in sides:
				var j := (i + 1) % sides
				var a := TAU * float(i) / float(sides)
				var b := TAU * float(j) / float(sides)
				var up := Vector3.UP
				if absf(tangent.dot(up)) > 0.94:
					up = Vector3.RIGHT
				var side := tangent.cross(up).normalized()
				var up2 := side.cross(tangent).normalized()
				var p0: Vector3 = p + side * cos(a) * radius + up2 * sin(a) * radius
				var p1: Vector3 = p + side * cos(b) * radius + up2 * sin(b) * radius
				_tri_idx(ring[i], ring[j], c, p0, p1, p, ref)


func disc(key: String, center: Vector3, radius: float, normal: Vector3, seg := 24,
		uv_scale := 1.0) -> void:
	begin(key)
	var n := normal.normalized()
	var side := n.cross(Vector3.UP)
	if side.length() < 0.001:
		side = n.cross(Vector3.RIGHT)
	side = side.normalized()
	var up2 := side.cross(n).normalized()
	var c := _addv(center, Vector2(0.5, 0.5) * uv_scale)
	var ring: Array[int] = []
	for i in seg:
		var a := TAU * float(i) / float(seg)
		var p := center + side * cos(a) * radius + up2 * sin(a) * radius
		ring.append(_addv(p, Vector2(0.5 + cos(a) * 0.5, 0.5 + sin(a) * 0.5) * uv_scale))
	var ref := center - n * 0.1
	for i in seg:
		var j := (i + 1) % seg
		_tri_idx(c, ring[i], ring[j], center, center + side * cos(TAU * float(i) / seg) * radius + up2 * sin(TAU * float(i) / seg) * radius,
			center + side * cos(TAU * float(j) / seg) * radius + up2 * sin(TAU * float(j) / seg) * radius, ref)


# ---------------------------------------------------------------- loft / bands

## rings: Array[PackedVector3Array] equally sized closed loops ordered so that
## consecutive loops do not overlap.  centers: matching inside reference points.
func loft(key: String, rings: Array, centers: Array, u_tiles := 7.0,
		v_scale := 1.0, cap_first := false, cap_last := false) -> void:
	begin(key)
	if rings.size() < 2:
		return
	var seg: int = (rings[0] as PackedVector3Array).size()
	var bases: Array = []
	for ri in rings.size():
		var ring: PackedVector3Array = rings[ri]
		var ring_bases: Array[int] = []
		for i in seg:
			var z: float = ring[i].z
			ring_bases.append(_addv(ring[i], Vector2(float(i) / float(seg) * u_tiles, z * v_scale)))
		bases.append(ring_bases)
	for ri in rings.size() - 1:
		var ra: PackedVector3Array = rings[ri]
		var rb: PackedVector3Array = rings[ri + 1]
		var ref: Vector3 = ((centers[ri] as Vector3) + (centers[ri + 1] as Vector3)) * 0.5
		var ba: Array = bases[ri]
		var bb: Array = bases[ri + 1]
		for i in seg:
			var j := (i + 1) % seg
			var i0: int = ba[i]
			var i1: int = ba[j]
			var i2: int = bb[j]
			var i3: int = bb[i]
			_tri_idx(i0, i1, i2, ra[i], ra[j], rb[j], ref)
			_tri_idx(i0, i2, i3, ra[i], rb[j], rb[i], ref)
	if cap_first:
		_cap(rings[0], centers[0], true, u_tiles)
	if cap_last:
		_cap(rings[rings.size() - 1], centers[centers.size() - 1], false, u_tiles)


func _cap(ring: PackedVector3Array, center: Vector3, flip: bool, u_tiles: float) -> void:
	var seg := ring.size()
	var c := _addv(center, Vector2(0.5, 0.5))
	var ring_idx: Array[int] = []
	for i in seg:
		ring_idx.append(_addv(ring[i], Vector2(float(i) / float(seg) * u_tiles, 0.5)))
	var ref := center
	for i in seg:
		var j := (i + 1) % seg
		var p0 := ring[i]
		var p1 := ring[j]
		var i0 := ring_idx[i]
		var i1 := ring_idx[j]
		if flip:
			_tri_idx(c, i0, i1, center, p0, p1, ref + Vector3(0.0, 0.0, 0.6))
		else:
			_tri_idx(c, i0, i1, center, p0, p1, ref - Vector3(0.0, 0.0, 0.6))


## Grid patch from a parameterised surface callback.
## rows x cols arrays of Vector3 + inside reference point per quad.
func grid(key: String, rows: Array, refs: Array) -> void:
	begin(key)
	var cols: int = (rows[0] as PackedVector3Array).size()
	var base: Array = []
	for r in rows.size():
		var row: PackedVector3Array = rows[r]
		var line: Array[int] = []
		for c in cols:
			line.append(_addv(row[c], Vector2(float(c) / float(cols - 1) * 4.0, float(r) * 0.35)))
		base.append(line)
	for r in rows.size() - 1:
		var ra: PackedVector3Array = rows[r]
		var rb: PackedVector3Array = rows[r + 1]
		for c in cols - 1:
			var ref: Vector3 = (refs[r][c] as Vector3)
			_tri_idx(base[r][c], base[r][c + 1], base[r + 1][c + 1],
				ra[c], ra[c + 1], rb[c + 1], ref)
			_tri_idx(base[r][c], base[r + 1][c + 1], base[r + 1][c],
				ra[c], rb[c + 1], rb[c], ref)


# ---------------------------------------------------------------- commit

func commit(parent: Node3D, detail: Node3D, tangent_keys: Array) -> int:
	var tris := 0
	for key in surfaces:
		var st: SurfaceTool = surfaces[key]
		st.generate_normals()
		if key in tangent_keys:
			st.generate_tangents()
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mat: Material = materials.get(key, null)
		if mat != null:
			mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh_" + String(key)
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if String(key).begins_with("glow") \
			or String(key).begins_with("detail") \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if String(key).begins_with("detail"):
			detail.add_child(mi)
		else:
			parent.add_child(mi)
		var arrays := mesh.surface_get_arrays(0)
		var idx = arrays[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and idx.size() > 0:
			tris += idx.size() / 3
		else:
			tris += arrays[Mesh.ARRAY_VERTEX].size() / 3
	return tris
