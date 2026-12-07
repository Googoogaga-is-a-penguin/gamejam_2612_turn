extends RefCounted
## Single-source-of-truth pure visibility / frustum-clipping / 2D wall LOS math.
## Shared by BOTH live `BodyVision` (main thread) and lookahead `SimKinematics` /
## `DetSimWorld` (worker thread). Thread-safe, zero Node / Camera3D dependency.
## NOTE: Intentionally omits `class_name` so `prepare_game.py` staging never collides.

const _EPS := 1e-6


## Convert packed 24-float outward-normal frustum planes (6 * [nx, ny, nz, d]) to Array[Plane].
static func planes_from_f32(frustum_f32: PackedFloat32Array) -> Array[Plane]:
	var out: Array[Plane] = []
	if frustum_f32.size() < 24:
		return out
	out.resize(6)
	for i in 6:
		var k := i * 4
		out[i] = Plane(Vector3(frustum_f32[k], frustum_f32[k + 1], frustum_f32[k + 2]), frustum_f32[k + 3])
	return out


## Pure-math 6-plane perspective frustum builder from arbitrary 6-DOF camera Transform3D & cam_proj (tan_hx, tan_hy, near, far).
## Outward-pointing normals matching Camera3D.get_frustum(): plane.distance_to(p) = n.dot(p) - d > r => strictly outside.
static func build_frustum_planes_f32(cxf: Transform3D, cam_proj: Vector4) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if cam_proj.x <= 0.0 or cam_proj.y <= 0.0 or cam_proj.w <= cam_proj.z:
		return out
	out.resize(24)
	var b := cxf.basis.orthonormalized()
	var t := cxf.origin
	var rx := b.x
	var ry := b.y
	var rz := b.z
	var tx := cam_proj.x
	var ty := cam_proj.y
	var near_z := cam_proj.z
	var far_z := cam_proj.w
	var inv_lx := 1.0 / sqrt(1.0 + tx * tx)
	var inv_ly := 1.0 / sqrt(1.0 + ty * ty)
	# 0: Near (local +Z, d = -near_z)
	out[0] = rz.x; out[1] = rz.y; out[2] = rz.z; out[3] = rz.dot(t) - near_z
	# 1: Far (local -Z, d = far_z)
	out[4] = -rz.x; out[5] = -rz.y; out[6] = -rz.z; out[7] = (-rz).dot(t) + far_z
	# 2: Right (local normalize(+1, 0, tx))
	var nr := (rx + rz * tx) * inv_lx
	out[8] = nr.x; out[9] = nr.y; out[10] = nr.z; out[11] = nr.dot(t)
	# 3: Left (local normalize(-1, 0, tx))
	var nl := (-rx + rz * tx) * inv_lx
	out[12] = nl.x; out[13] = nl.y; out[14] = nl.z; out[15] = nl.dot(t)
	# 4: Top (local normalize(0, +1, ty))
	var nt := (ry + rz * ty) * inv_ly
	out[16] = nt.x; out[17] = nt.y; out[18] = nt.z; out[19] = nt.dot(t)
	# 5: Bottom (local normalize(0, -1, ty))
	var nb := (-ry + rz * ty) * inv_ly
	out[20] = nb.x; out[21] = nb.y; out[22] = nb.z; out[23] = nb.dot(t)
	return out


static func build_frustum_planes(cxf: Transform3D, cam_proj: Vector4) -> Array[Plane]:
	return planes_from_f32(build_frustum_planes_f32(cxf, cam_proj))


## Exact point-in-frustum test matching Camera3D.is_position_in_frustum (full 6-DOF roll/pitch/yaw).
static func point_in_frustum_exact(pt: Vector3, cam_inv_xf: Transform3D, cam_proj: Vector4,
		frustum_f32: PackedFloat32Array = PackedFloat32Array()) -> bool:
	if cam_proj.x > 0.0 and cam_proj.y > 0.0 and cam_proj.w > cam_proj.z:
		var loc := cam_inv_xf * pt
		var depth := -loc.z
		return depth >= cam_proj.z and depth <= cam_proj.w \
			and absf(loc.x) <= depth * cam_proj.x and absf(loc.y) <= depth * cam_proj.y
	if frustum_f32.size() < 24:
		return false
	for i in 6:
		var k := i * 4
		if frustum_f32[k] * pt.x + frustum_f32[k + 1] * pt.y + frustum_f32[k + 2] * pt.z - frustum_f32[k + 3] > 0.0:
			return false
	return true


## Broadphase sphere vs 6 frustum planes.
## Returns -1 (strictly outside), +1 (strictly completely inside), 0 (partial / straddling).
static func classify_sphere_frustum(frustum: Array[Plane], center: Vector3, radius: float) -> int:
	if frustum.size() < 6:
		return -1
	var all_inside := true
	for plane in frustum:
		var d: float = plane.distance_to(center)
		if d > radius:
			return -1
		if d > -radius:
			all_inside = false
	return 1 if all_inside else 0


## Exact sphere vs frustum hexahedron test (with float32-safe far clamp for space_hull far=28000).
static func sphere_intersects_frustum_exact(center: Vector3, radius: float, frustum: Array[Plane],
		cam_inv_xf: Transform3D, cam_proj: Vector4, is_perspective: bool = true) -> bool:
	if radius < 0.0:
		return false
	if frustum.size() >= 6:
		var cls := classify_sphere_frustum(frustum, center, radius)
		if cls == -1:
			return false
		if cls == 1:
			return true
	var c_loc: Vector3 = cam_inv_xf * center
	var tan_hx := cam_proj.x
	var tan_hy := cam_proj.y
	var near_z := cam_proj.z
	var real_far := cam_proj.w
	if not is_perspective:
		var clamped := Vector3(
			clampf(c_loc.x, -tan_hx, tan_hx),
			clampf(c_loc.y, -tan_hy, tan_hy),
			clampf(c_loc.z, -real_far, -near_z)
		)
		return c_loc.distance_squared_to(clamped) <= radius * radius

	var depth := -c_loc.z
	if depth < near_z - radius or depth > real_far + radius:
		return false
	if depth >= near_z and depth <= real_far \
			and absf(c_loc.x) <= depth * tan_hx \
			and absf(c_loc.y) <= depth * tan_hy:
		return true

	# Locally bound far distance around sphere depth to prevent float32 cancellation on space_hull (far=28000)
	var far_z := minf(real_far, maxf(depth + radius + 32.0, 250.0))
	var nx := near_z * tan_hx
	var ny := near_z * tan_hy
	var fx := far_z * tan_hx
	var fy := far_z * tan_hy
	var n00 := Vector3(-nx, -ny, -near_z)
	var n10 := Vector3(nx, -ny, -near_z)
	var n11 := Vector3(nx, ny, -near_z)
	var n01 := Vector3(-nx, ny, -near_z)
	var f00 := Vector3(-fx, -fy, -far_z)
	var f10 := Vector3(fx, -fy, -far_z)
	var f11 := Vector3(fx, fy, -far_z)
	var f01 := Vector3(-fx, fy, -far_z)

	var r2 := radius * radius
	if _tri_d2(c_loc, n00, n10, n11) <= r2 or _tri_d2(c_loc, n00, n11, n01) <= r2:
		return true
	if _tri_d2(c_loc, f00, f11, f10) <= r2 or _tri_d2(c_loc, f00, f01, f11) <= r2:
		return true
	if _tri_d2(c_loc, n00, f00, f01) <= r2 or _tri_d2(c_loc, n00, f01, n01) <= r2:
		return true
	if _tri_d2(c_loc, n10, n11, f11) <= r2 or _tri_d2(c_loc, n10, f11, f10) <= r2:
		return true
	if _tri_d2(c_loc, n01, f01, f11) <= r2 or _tri_d2(c_loc, n01, f11, n11) <= r2:
		return true
	if _tri_d2(c_loc, n00, n10, f10) <= r2 or _tri_d2(c_loc, n00, f10, f00) <= r2:
		return true
	return false


## Exact plane transform into local space (handles rotation + non-uniform scale + translation):
## plane.distance_to(xf * p) <= 0  <=>  local_plane.distance_to(p) <= 0.
static func transform_plane_to_local(xf: Transform3D, plane: Plane) -> Plane:
	var n_loc := Vector3(
		xf.basis.x.dot(plane.normal),
		xf.basis.y.dot(plane.normal),
		xf.basis.z.dot(plane.normal)
	)
	var n_len := n_loc.length()
	if n_len < 1e-8:
		return Plane(Vector3.UP, 1e9)
	var d_loc := plane.d - plane.normal.dot(xf.origin)
	return Plane(n_loc / n_len, d_loc / n_len)


## Tight world-space AABB enclosing a local-space AABB transformed by `xf`.
static func transform_aabb_world(bb: AABB, xf: Transform3D) -> AABB:
	var b := xf.basis
	var half := bb.size * 0.5
	var wc: Vector3 = xf * (bb.position + half)
	var ex: float = absf(b.x.x) * half.x + absf(b.y.x) * half.y + absf(b.z.x) * half.z
	var ey: float = absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z
	var ez: float = absf(b.x.z) * half.x + absf(b.y.z) * half.y + absf(b.z.z) * half.z
	return AABB(Vector3(wc.x - ex, wc.y - ey, wc.z - ez), Vector3(ex * 2.0, ey * 2.0, ez * 2.0))


## Exact local-space triangle soup vs local frustum planes (two-pass vertex check + polygon clip).
static func faces_in_frustum(bounds: AABB, faces: PackedVector3Array, local_frustum: Array[Plane]) -> bool:
	if faces.is_empty():
		return false
	var center := bounds.get_center()
	var half := bounds.size * 0.5
	var borders: Array[Plane] = []
	for plane in local_frustum:
		var distance := plane.distance_to(center)
		var extent := plane.normal.abs().dot(half)
		if distance > extent:
			return false
		if distance + extent > 0.0:
			borders.append(plane)
	if borders.is_empty():
		return true
	if borders.size() == 1:
		var b0 := borders[0]
		for point in faces:
			if b0.distance_to(point) <= 0.0:
				return true
		return false
	# Pass 1: zero-allocation fast vertex inside check
	var nb := borders.size()
	for pt in faces:
		var inside := true
		for bi in nb:
			if borders[bi].distance_to(pt) > 0.0:
				inside = false
				break
		if inside:
			return true
	# Pass 2: per-triangle rejection + exact frustum polygon clipping
	for i in range(0, faces.size() - 2, 3):
		var v0 := faces[i]
		var v1 := faces[i + 1]
		var v2 := faces[i + 2]
		var rejected := false
		for bi in nb:
			var pl := borders[bi]
			if pl.distance_to(v0) > 0.0 and pl.distance_to(v1) > 0.0 and pl.distance_to(v2) > 0.0:
				rejected = true
				break
		if rejected:
			continue
		var polygon := PackedVector3Array([v0, v1, v2])
		for plane in borders:
			polygon = Geometry3D.clip_polygon(polygon, plane)
			if polygon.size() < 3:
				break
		if polygon.size() >= 3:
			return true
	return false


## Compute tight world bounding sphere from POD pieces + simulated rig Transform3D.
static func bounding_sphere_from_pod_pieces(rig_xf: Transform3D, pod_pieces: Array, pad: float = 0.02) -> Dictionary:
	if pod_pieces.is_empty():
		return {"center": Vector3.ZERO, "radius": 0.0, "valid": false}
	var world_bb := AABB()
	var have_bb := false
	for p_v in pod_pieces:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var bb: AABB = p["bounds"]
		var lxf: Transform3D = p["local_xf"]
		var pbb := transform_aabb_world(bb, rig_xf * lxf)
		if not have_bb:
			world_bb = pbb
			have_bb = true
		else:
			world_bb = world_bb.merge(pbb)
	if not have_bb:
		return {"center": Vector3.ZERO, "radius": 0.0, "valid": false}
	return {
		"center": world_bb.get_center(),
		"radius": world_bb.size.length() * 0.5 + pad,
		"valid": true,
	}


## Two-stage exact frustum visibility on POD visual pieces (100% identical math to live BodyVision.body_in_view).
static func pieces_in_frustum_pod(rig_xf: Transform3D, pod_pieces: Array, frustum: Array[Plane], pad: float = 0.02) -> bool:
	if pod_pieces.is_empty() or frustum.size() < 6:
		return false
	var bs := bounding_sphere_from_pod_pieces(rig_xf, pod_pieces, pad)
	if not bool(bs["valid"]):
		return false
	var cls := classify_sphere_frustum(frustum, bs["center"] as Vector3, float(bs["radius"]))
	if cls == -1:
		return false
	if cls == 1:
		return true
	var local_planes: Array[Plane] = []
	local_planes.resize(frustum.size())
	for p_v in pod_pieces:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var xf: Transform3D = rig_xf * (p["local_xf"] as Transform3D)
		for i in frustum.size():
			local_planes[i] = transform_plane_to_local(xf, frustum[i])
		if faces_in_frustum(p["bounds"] as AABB, p["faces"] as PackedVector3Array, local_planes):
			return true
	return false


## 2D segment vs packed wall segments [ax, az, bx, bz, ...] LOS occlusion test.
static func los_blocked_2d(ax: float, az: float, bx: float, bz: float, walls_f32: PackedFloat32Array) -> bool:
	var n := walls_f32.size()
	if n < 4:
		return false
	var rx := bx - ax
	var rz := bz - az
	for k in range(0, n - 3, 4):
		var px := walls_f32[k]
		var pz := walls_f32[k + 1]
		var sx := walls_f32[k + 2] - px
		var sz := walls_f32[k + 3] - pz
		var den := rx * sz - rz * sx
		if absf(den) < 1e-6:
			continue
		var qpx := px - ax
		var qpz := pz - az
		var t := (qpx * sz - qpz * sx) / den
		var u := (qpx * rz - qpz * rx) / den
		if t > 0.01 and t < 0.99 and u >= 0.0 and u <= 1.0:
			return true
	return false


## Full POD enemy visibility check (exact BodyVision triangle frustum + optional 2D wall LOS).
static func is_enemy_seen_pod(rig_xf: Transform3D, pod_pieces: Array, frustum: Array[Plane],
		cam_pos: Vector3, walls_f32: PackedFloat32Array = PackedFloat32Array(),
		vision_occlusion: bool = false, los_center: Vector3 = Vector3.ZERO,
		has_los_center: bool = false) -> bool:
	if not pieces_in_frustum_pod(rig_xf, pod_pieces, frustum):
		return false
	if vision_occlusion and walls_f32.size() >= 4:
		var ctr := los_center
		if not has_los_center:
			var bs := bounding_sphere_from_pod_pieces(rig_xf, pod_pieces, 0.0)
			ctr = bs["center"] as Vector3 if bool(bs["valid"]) else rig_xf.origin
		if los_blocked_2d(cam_pos.x, cam_pos.z, ctr.x, ctr.z, walls_f32):
			return false
	return true


## Main-thread extractor: convert a live `BodyVision.build()` dictionary into worker-thread-safe
## POD pieces (sharing read-only PackedVector3Array face buffers with ZERO vertex copy).
static func extract_pod_pieces_from_built(root: Node3D, built: Dictionary) -> Array:
	var out: Array = []
	if root == null or not is_instance_valid(root) or built.is_empty():
		return out
	var pieces: Array = built.get("pieces", [])
	if pieces.is_empty():
		return out
	var root_inv: Transform3D = root.global_transform.affine_inverse()
	for p_v in pieces:
		if not (p_v is Dictionary):
			continue
		var piece := p_v as Dictionary
		var target_v: Variant = piece.get("target")
		if not (target_v is Node3D) or not is_instance_valid(target_v):
			continue
		var target := target_v as Node3D
		if bool(piece.get("check_visible", false)) and not target.is_visible_in_tree():
			continue
		var faces_v: Variant = piece.get("faces")
		if not (faces_v is PackedVector3Array) or (faces_v as PackedVector3Array).is_empty():
			continue
		out.append({
			"local_xf": root_inv * target.global_transform,
			"bounds": piece["bounds"],
			"faces": faces_v,
		})
	return out


## Point-to-triangle squared distance (Ericson Voronoi region algorithm).
static func _tri_d2(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return p.distance_squared_to(a)

	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return p.distance_squared_to(b)

	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		var v := d1 / (d1 - d3)
		return p.distance_squared_to(a + ab * v)

	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return p.distance_squared_to(c)

	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		var w := d2 / (d2 - d6)
		return p.distance_squared_to(a + ac * w)

	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		var w := (d4 - d3) / ((d4 - d3) + (d5 - d6))
		return p.distance_squared_to(b + (c - b) * w)

	var denom := 1.0 / (va + vb + vc)
	var v := vb * denom
	var w := vc * denom
	return p.distance_squared_to(a + ab * v + ac * w)
