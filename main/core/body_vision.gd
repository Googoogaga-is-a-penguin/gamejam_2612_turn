extends RefCounted
## 精确视野判定：先用「严格包含可见机身网格、修正几何中心」的动态包围球做粗筛
## （-1 严格在视锥外，+1 严格完全在视锥内，0 部分相交），仅在 0 时才做
## 逐三角面视锥裁切，保证真正在视野内不漏判、完全在视野外不误格挡。

const _EPS := 1e-6
const SimVisionCore = preload("res://core/sim_vision_core.gd")

# 刚体骨架模板缓存：key -> {"pieces": [{anchor_path, bounds, faces, corners}]}
static var _template_cache: Dictionary = {}
# 散件网格缓存（如 Shard Phantom 的 90 块浮动装甲共享 5 种 Mesh）：mesh_id -> {bounds, faces, corners}
static var _mesh_cache: Dictionary = {}
static var _cooked_loaded := false
# 单帧缓存：同帧内 build_markers / main._process / combat.player_swing 多次查同一敌人只算一次
static var _frame_cache_id := -1
static var _next_bv_id := 1
static var _sphere_cache: Dictionary = {}   # bv_id -> [origin: Vector3, basis_z: Vector3, center: Vector3, raw_radius: float]
static var _frustum_cache: Dictionary = {}  # cam_id -> [cam_xf: Transform3D, frustum: Array[Plane]]
static var _view_cache: Dictionary = {}     # cam_id -> Dictionary(bv_id -> [origin: Vector3, cam_xf: Transform3D, res: bool])


static func _first_anchor_pose(built: Dictionary) -> Array:
	var pieces: Array = built.get("pieces", [])
	for piece: Dictionary in pieces:
		var tv: Variant = piece.get("target")
		if tv is Node3D and is_instance_valid(tv):
			var xf: Transform3D = (tv as Node3D).global_transform
			return [xf.origin, xf.basis.z]
	return []


static func _ensure_frame_cache() -> void:
	var fr := Engine.get_process_frames()
	if fr != _frame_cache_id:
		_frame_cache_id = fr
		_sphere_cache.clear()
		_frustum_cache.clear()
		_view_cache.clear()


static func _bv_id(built: Dictionary) -> int:
	var bid := int(built.get("_bv_id", 0))
	if bid == 0:
		bid = _next_bv_id
		_next_bv_id += 1
		built["_bv_id"] = bid
	return bid


static func preload_cooked_templates() -> void:
	if _cooked_loaded:
		return
	_cooked_loaded = true
	if not TurnCookedAssets.enabled():
		return
	var data := TurnCookedAssets.load_bundle_data("enemies/rig_caches.res")
	var bv: Variant = data.get("body_vision", {})
	if bv is Dictionary:
		for k in (bv as Dictionary).keys():
			if not _template_cache.has(k):
				_template_cache[k] = bv[k]


static func aabb_corners(bb: AABB) -> PackedVector3Array:
	var lo := bb.position
	var hi := bb.end
	return PackedVector3Array([
		Vector3(lo.x, lo.y, lo.z),
		Vector3(hi.x, lo.y, lo.z),
		Vector3(lo.x, hi.y, lo.z),
		Vector3(hi.x, hi.y, lo.z),
		Vector3(lo.x, lo.y, hi.z),
		Vector3(hi.x, lo.y, hi.z),
		Vector3(lo.x, hi.y, hi.z),
		Vector3(hi.x, hi.y, hi.z),
	])


static func _cache_key(root: Node3D, anchors: Array) -> String:
	var scr: Variant = root.get_script()
	var tag: String = String((scr as Script).resource_path) if scr is Script else root.get_class()
	var names := PackedStringArray()
	for n in anchors:
		if n is Node3D:
			names.append(String((n as Node3D).name))
	return "%s|%d|%s" % [tag, anchors.size(), ",".join(names)]


static func _nearest_anchor(mi: Node3D, anchor_set: Dictionary) -> Node3D:
	if anchor_set.has(mi):
		return mi
	var n := mi.get_parent()
	while n != null:
		if anchor_set.has(n):
			return n
		n = n.get_parent()
	return null


static func _mesh_geom(mesh: Mesh) -> Dictionary:
	var mid := mesh.get_instance_id()
	if _mesh_cache.has(mid):
		return _mesh_cache[mid] as Dictionary
	var faces: PackedVector3Array = mesh.get_faces()
	var bounds := AABB()
	if not faces.is_empty():
		bounds = AABB(faces[0], Vector3.ZERO)
		for v in faces:
			bounds = bounds.expand(v)
	var entry := {
		"bounds": bounds,
		"faces": faces,
		"corners": aabb_corners(bounds) if not faces.is_empty() else PackedVector3Array(),
	}
	_mesh_cache[mid] = entry
	return entry


static func _bind_template(tmpl: Dictionary, root: Node3D, extra_nodes: Array) -> Dictionary:
	var pieces: Array = []
	for tp: Dictionary in tmpl["pieces"]:
		var rel: NodePath = tp["anchor_path"]
		var anchor: Node = root if rel.is_empty() else root.get_node_or_null(rel)
		if not (anchor is Node3D):
			return {}
		pieces.append({
			"target": anchor as Node3D,
			"bounds": tp["bounds"],
			"faces": tp["faces"],
			"corners": tp["corners"],
			"check_visible": false,
		})
	_append_extra_nodes(pieces, extra_nodes)
	return {"pieces": pieces}


static func _append_extra_nodes(pieces: Array, extra_nodes: Array) -> void:
	for node in extra_nodes:
		if not (node is MeshInstance3D):
			continue
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var g := _mesh_geom(mi.mesh)
		var faces: PackedVector3Array = g["faces"]
		if faces.is_empty():
			continue
		pieces.append({
			"target": mi,
			"bounds": g["bounds"],
			"faces": faces,
			"corners": g["corners"],
			"check_visible": true,
		})


## 从 rig 收集按锚点分组的局部网格三角面（用于动态包围球 + 精确视锥裁切）。
## spec: {"root": Node3D, "anchors": Array, "mesh_filter": Callable, "extra_nodes": Array}
static func build(spec: Dictionary) -> Dictionary:
	preload_cooked_templates()
	var root: Node3D = spec["root"]
	var anchors: Array = spec.get("anchors", [])
	var extra_nodes: Array = spec.get("extra_nodes", [])
	var ckey := _cache_key(root, anchors)
	if not ckey.is_empty() and _template_cache.has(ckey):
		var bound := _bind_template(_template_cache[ckey] as Dictionary, root, extra_nodes)
		if not bound.is_empty():
			return bound

	var anchor_set := {}
	for n in anchors:
		if n is Node3D:
			anchor_set[n] = true
	var mesh_filter: Callable = spec.get("mesh_filter", Callable())
	var inv_xf := {}
	for n in anchors:
		if n is Node3D:
			inv_xf[n] = (n as Node3D).global_transform.affine_inverse()
	var root_inv: Transform3D = root.global_transform.affine_inverse()

	var by_anchor := {}  # Node3D -> {"bounds": AABB, "faces": PackedVector3Array, "has": bool}
	var stack: Array = [root]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node != root and node is Node and bool((node as Node).get_meta(&"vision_ignore", false)):
			continue
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mi := node as MeshInstance3D
			if mesh_filter.is_null() or bool(mesh_filter.call(mi)):
				var anchor: Node3D = _nearest_anchor(mi, anchor_set)
				if anchor == null:
					anchor = root
				var inv: Transform3D = inv_xf.get(anchor, root_inv)
				var to_anchor: Transform3D = inv * mi.global_transform
				var m_faces: PackedVector3Array = mi.mesh.get_faces()
				if not m_faces.is_empty():
					var bucket: Dictionary = by_anchor.get(anchor, {"bounds": AABB(), "faces": PackedVector3Array(), "has": false})
					var dst_faces: PackedVector3Array = bucket["faces"]
					var bb: AABB = bucket["bounds"]
					var has_bb: bool = bool(bucket["has"])
					var base_idx := dst_faces.size()
					dst_faces.resize(base_idx + m_faces.size())
					for k in m_faces.size():
						var lp: Vector3 = to_anchor * m_faces[k]
						dst_faces[base_idx + k] = lp
						if not has_bb:
							bb = AABB(lp, Vector3.ZERO)
							has_bb = true
						else:
							bb = bb.expand(lp)
					bucket["faces"] = dst_faces
					bucket["bounds"] = bb
					bucket["has"] = has_bb
					by_anchor[anchor] = bucket
		for c in node.get_children():
			if c is Node3D:
				stack.append(c)

	var pieces: Array = []
	var t_pieces: Array = []
	for anchor in by_anchor:
		var bucket: Dictionary = by_anchor[anchor]
		if not bool(bucket["has"]):
			continue
		var anc := anchor as Node3D
		var bb: AABB = bucket["bounds"]
		var corners := aabb_corners(bb)
		pieces.append({
			"target": anc,
			"bounds": bb,
			"faces": bucket["faces"],
			"corners": corners,
			"check_visible": false,
		})
		var rel: NodePath = NodePath() if anc == root else root.get_path_to(anc)
		t_pieces.append({
			"anchor_path": rel,
			"bounds": bb,
			"faces": bucket["faces"],
			"corners": corners,
		})
	if not ckey.is_empty():
		_template_cache[ckey] = {"pieces": t_pieces}
	_append_extra_nodes(pieces, extra_nodes)
	return {"pieces": pieces}


## 计算严格包含全部当前可见身体网格顶点的动态包围球（修正几何中心）。
## 返回 {"center": Vector3, "radius": float, "valid": bool}。
static func bounding_sphere(built: Dictionary, pad := 0.02) -> Dictionary:
	var pieces: Array = built.get("pieces", [])
	if pieces.is_empty():
		return {"center": Vector3.ZERO, "radius": 0.0, "valid": false}
	_ensure_frame_cache()
	var bid := _bv_id(built)
	var ap := _first_anchor_pose(built)
	if not ap.is_empty() and _sphere_cache.has(bid):
		var ce: Array = _sphere_cache[bid]
		if (ce[0] as Vector3).is_equal_approx(ap[0]) and (ce[1] as Vector3).is_equal_approx(ap[1]):
			return {"center": ce[2], "radius": float(ce[3]) + pad, "valid": true}
	var world_bb := AABB()
	var have_bb := false
	for piece: Dictionary in pieces:
		var target_v: Variant = piece.get("target")
		if not (target_v is Node3D) or not is_instance_valid(target_v):
			continue
		var target := target_v as Node3D
		if bool(piece.get("check_visible", false)) and not target.is_visible_in_tree():
			continue
		var bb: AABB = piece["bounds"]
		var pbb := SimVisionCore.transform_aabb_world(bb, target.global_transform)
		if not have_bb:
			world_bb = pbb
			have_bb = true
		else:
			world_bb = world_bb.merge(pbb)
	if not have_bb:
		return {"center": Vector3.ZERO, "radius": 0.0, "valid": false}
	var center: Vector3 = world_bb.get_center()
	var raw_radius := world_bb.size.length() * 0.5
	if not ap.is_empty():
		_sphere_cache[bid] = [ap[0], ap[1], center, raw_radius]
	return {"center": center, "radius": raw_radius + pad, "valid": true}


## 粗筛：包围球相对相机 6 个视锥平面的状态。
## 返回 -1 = 严格完全在视锥外；+1 = 严格完全在视锥内；0 = 部分相交或跨近/远平面。
static func classify_sphere_frustum(frustum: Array[Plane], center: Vector3, radius: float) -> int:
	return SimVisionCore.classify_sphere_frustum(frustum, center, radius)


## 精确球体 vs 视锥体六面体相交检测（仅在球体与视锥部分相交时跑）。
static func sphere_intersects_frustum(cam: Camera3D, center: Vector3, radius: float) -> bool:
	if cam == null or radius < 0.0:
		return false
	var frustum := cam.get_frustum()
	var proj: Projection = cam.get_camera_projection()
	var tan_hx: float = 1.0 / maxf(absf(proj.x.x), _EPS)
	var tan_hy: float = 1.0 / maxf(absf(proj.y.y), _EPS)
	var cam_proj := Vector4(tan_hx, tan_hy, cam.near, cam.far)
	return SimVisionCore.sphere_intersects_frustum_exact(
		center, radius, frustum, cam.global_transform.affine_inverse(), cam_proj,
		cam.projection == Camera3D.PROJECTION_PERSPECTIVE)


## 精确平面变换（兼容旋转 + 非均匀缩放 + 平移）：plane.distance_to(xf * p) <= 0 等价于 local_plane.distance_to(p) <= 0
static func _transform_plane_to_local(xf: Transform3D, plane: Plane) -> Plane:
	return SimVisionCore.transform_plane_to_local(xf, plane)


static func faces_in_frustum(bounds: AABB, faces: PackedVector3Array, frustum: Array[Plane]) -> bool:
	return SimVisionCore.faces_in_frustum(bounds, faces, frustum)


## Main-thread POD visual piece extractor (zero-copy read-only triangle refs for worker-thread lookahead).
static func extract_pod_pieces(root: Node3D, built: Dictionary) -> Array:
	return SimVisionCore.extract_pod_pieces_from_built(root, built)


## Convenience lookup for enemy rig's cached BodyVision POD visual pieces (checks rig & inner rig).
static func get_rig_pod_pieces(rig: Node3D) -> Array:
	if rig == null or not is_instance_valid(rig):
		return []
	var built: Variant = rig.get("_body_vision")
	if built is Dictionary and not (built as Dictionary).is_empty():
		return SimVisionCore.extract_pod_pieces_from_built(rig, built as Dictionary)
	var inner: Variant = rig.get("rig")
	if inner is Node3D and is_instance_valid(inner):
		var built2: Variant = (inner as Node3D).get("_body_vision")
		if built2 is Dictionary and not (built2 as Dictionary).is_empty():
			return SimVisionCore.extract_pod_pieces_from_built(rig, built2 as Dictionary)
	if rig.has_method("_ensure_body_vision"):
		var built3: Variant = rig.call("_ensure_body_vision")
		if built3 is Dictionary and not (built3 as Dictionary).is_empty():
			return SimVisionCore.extract_pod_pieces_from_built(rig, built3 as Dictionary)
	return []


## 两阶段精确视野判定：
## 1) 动态严格包围球粗筛（-1 直接出局，+1 直接命中）；
## 2) 部分相交（0）时，逐部件逐三角面做精确视锥裁切。
static func body_in_view(camera: Camera3D, built: Dictionary, root: Node3D = null) -> bool:
	if camera == null or built.is_empty():
		return false
	if root != null and not root.is_visible_in_tree():
		return false
	_ensure_frame_cache()
	var cid := camera.get_instance_id()
	var bid := _bv_id(built)
	var cam_xf: Transform3D = camera.global_transform
	var ap := _first_anchor_pose(built)
	var cam_map: Dictionary = _view_cache.get(cid, {})
	if not ap.is_empty() and cam_map.has(bid):
		var vc: Array = cam_map[bid]
		if (vc[0] as Vector3).is_equal_approx(ap[0]) and (vc[1] as Vector3).is_equal_approx(ap[1]) \
				and (vc[2] as Transform3D).is_equal_approx(cam_xf):
			return bool(vc[3])
	var bs := bounding_sphere(built)
	if not bool(bs["valid"]):
		if not ap.is_empty():
			cam_map[bid] = [ap[0], ap[1], cam_xf, false]
			_view_cache[cid] = cam_map
		return false
	var frustum: Array[Plane]
	if _frustum_cache.has(cid) and ((_frustum_cache[cid] as Array)[0] as Transform3D).is_equal_approx(cam_xf):
		frustum = (_frustum_cache[cid] as Array)[1]
	else:
		frustum = camera.get_frustum()
		_frustum_cache[cid] = [cam_xf, frustum]
	var cls := classify_sphere_frustum(frustum, bs["center"] as Vector3, float(bs["radius"]))
	if cls == -1:
		if not ap.is_empty():
			cam_map[bid] = [ap[0], ap[1], cam_xf, false]
			_view_cache[cid] = cam_map
		return false
	if cls == 1:
		if not ap.is_empty():
			cam_map[bid] = [ap[0], ap[1], cam_xf, true]
			_view_cache[cid] = cam_map
		return true

	var visible_res := false
	var pieces: Array = built.get("pieces", [])
	for piece: Dictionary in pieces:
		var target_v: Variant = piece.get("target")
		if not (target_v is Node3D) or not is_instance_valid(target_v):
			continue
		var target := target_v as Node3D
		if bool(piece.get("check_visible", false)) and not target.is_visible_in_tree():
			continue
		var xf: Transform3D = target.global_transform
		var local_planes: Array[Plane] = []
		local_planes.resize(frustum.size())
		for i in frustum.size():
			local_planes[i] = _transform_plane_to_local(xf, frustum[i])
		if faces_in_frustum(piece["bounds"] as AABB, piece["faces"] as PackedVector3Array, local_planes):
			visible_res = true
			break
	if not ap.is_empty():
		cam_map[bid] = [ap[0], ap[1], cam_xf, visible_res]
		_view_cache[cid] = cam_map
	return visible_res


## 点到三角形最短平方距离（委托给 SimVisionCore 单一实现）
static func _tri_d2(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	return SimVisionCore._tri_d2(p, a, b, c)
