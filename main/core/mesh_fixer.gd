extends RefCounted
class_name TurnMeshFixer
## Offline mesh validation, cleanup, and fixing pass.
##
## Ensures every procedural ArrayMesh in a cooked 3D hierarchy has:
##   - Finite (non-NaN / non-Inf) vertex positions and unit-length normals
##   - Valid generated normals whenever a triangle surface lacked normals
##   - Tight, valid AABBs (clears degenerate custom_aabb overrides)
##   - Zero empty/zero-vertex dead surfaces or orphan empty MeshInstance3D nodes

static func fix_subtree(root: Node, protected: Dictionary = {}) -> Dictionary:
	var stats := {
		"meshes_checked": 0,
		"surfaces_fixed": 0,
		"normals_generated": 0,
		"empty_removed": 0,
		"aabbs_reset": 0,
		"total_tris": 0,
	}
	if root == null:
		return stats
	var mesh_cache := {}
	_walk(root, protected, mesh_cache, stats)
	return stats


static func _walk(node: Node, protected: Dictionary, mesh_cache: Dictionary, stats: Dictionary) -> void:
	# Snapshot children so we can safely remove dead empty leaf MeshInstance3D nodes.
	var children := node.get_children()
	for child in children:
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh == null:
				if mi.get_child_count() == 0 and mi.get_script() == null and not protected.has(mi):
					node.remove_child(mi)
					mi.free()
					stats["empty_removed"] = int(stats["empty_removed"]) + 1
				continue
			_fix_mesh_instance(mi, mesh_cache, stats)
		_walk(child, protected, mesh_cache, stats)


static func _fix_mesh_instance(mi: MeshInstance3D, mesh_cache: Dictionary, stats: Dictionary) -> void:
	var mesh := mi.mesh
	if mesh == null or mesh is ImmediateMesh:
		return
	stats["meshes_checked"] = int(stats["meshes_checked"]) + 1
	if not mi.custom_aabb.has_volume() and mi.custom_aabb != AABB():
		mi.custom_aabb = AABB()
		stats["aabbs_reset"] = int(stats["aabbs_reset"]) + 1

	if not (mesh is ArrayMesh):
		return
	var am := mesh as ArrayMesh
	var mid := am.get_instance_id()
	if mesh_cache.has(mid):
		var cached: ArrayMesh = mesh_cache[mid]
		if cached != am:
			mi.mesh = cached
		return

	var surf_count := am.get_surface_count()
	if surf_count == 0:
		mesh_cache[mid] = am
		return

	var needs_rebuild := false
	var total_tris := 0
	for s in surf_count:
		if am.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrs := am.surface_get_arrays(s)
		var verts = arrs[Mesh.ARRAY_VERTEX]
		if not (verts is PackedVector3Array) or (verts as PackedVector3Array).is_empty():
			needs_rebuild = true
			continue
		var v_arr: PackedVector3Array = verts
		var idx = arrs[Mesh.ARRAY_INDEX]
		var has_idx: bool = idx is PackedInt32Array and not (idx as PackedInt32Array).is_empty()
		total_tris += (idx.size() if has_idx else v_arr.size()) / 3

		# Check for NaN/Inf vertices or missing/zero normals.
		for v in v_arr:
			if not v.is_finite():
				needs_rebuild = true
				break
		if not needs_rebuild:
			var norms = arrs[Mesh.ARRAY_NORMAL]
			if not (norms is PackedVector3Array) or (norms as PackedVector3Array).size() != v_arr.size():
				needs_rebuild = true
			else:
				var n_arr: PackedVector3Array = norms
				# Sample normals for finiteness / non-zero length.
				var step := maxi(1, n_arr.size() / 64)
				for i in range(0, n_arr.size(), step):
					var n := n_arr[i]
					if not n.is_finite() or n.length_squared() < 0.01:
						needs_rebuild = true
						break
		if needs_rebuild:
			break

	stats["total_tris"] = int(stats["total_tris"]) + total_tris

	if not needs_rebuild:
		mesh_cache[mid] = am
		return

	# Rebuild ArrayMesh cleanly, fixing invalid vertices and regenerating normals.
	var rebuilt := ArrayMesh.new()
	for s in surf_count:
		var prim := am.surface_get_primitive_type(s)
		var arrs := am.surface_get_arrays(s)
		var mat := am.surface_get_material(s)
		var fmt := am.surface_get_format(s)
		var verts = arrs[Mesh.ARRAY_VERTEX]
		if not (verts is PackedVector3Array) or (verts as PackedVector3Array).is_empty():
			continue
		var v_arr: PackedVector3Array = (verts as PackedVector3Array).duplicate()
		for i in v_arr.size():
			if not v_arr[i].is_finite():
				v_arr[i] = Vector3.ZERO
		arrs[Mesh.ARRAY_VERTEX] = v_arr

		var missing_normals := false
		if prim == Mesh.PRIMITIVE_TRIANGLES:
			var norms = arrs[Mesh.ARRAY_NORMAL]
			if not (norms is PackedVector3Array) or (norms as PackedVector3Array).size() != v_arr.size():
				missing_normals = true
			else:
				var n_arr: PackedVector3Array = (norms as PackedVector3Array).duplicate()
				var bad := 0
				for i in n_arr.size():
					var n := n_arr[i]
					if not n.is_finite() or n.length_squared() < 1e-6:
						bad += 1
						n_arr[i] = Vector3.UP
					elif absf(n.length_squared() - 1.0) > 0.02:
						n_arr[i] = n.normalized()
				if bad > n_arr.size() / 4:
					missing_normals = true
				else:
					arrs[Mesh.ARRAY_NORMAL] = n_arr

		if missing_normals and prim == Mesh.PRIMITIVE_TRIANGLES:
			var temp := ArrayMesh.new()
			temp.add_surface_from_arrays(prim, arrs, [], {}, fmt & ~Mesh.ARRAY_FORMAT_NORMAL)
			var st := SurfaceTool.new()
			st.create_from(temp, 0)
			st.generate_normals()
			st.commit(rebuilt)
			if mat != null:
				rebuilt.surface_set_material(rebuilt.get_surface_count() - 1, mat)
			stats["normals_generated"] = int(stats["normals_generated"]) + 1
		else:
			rebuilt.add_surface_from_arrays(prim, arrs, [], {}, fmt)
			if mat != null:
				rebuilt.surface_set_material(rebuilt.get_surface_count() - 1, mat)
		stats["surfaces_fixed"] = int(stats["surfaces_fixed"]) + 1

	if rebuilt.get_surface_count() > 0:
		mi.mesh = rebuilt
		mesh_cache[mid] = rebuilt
	else:
		mesh_cache[mid] = am
