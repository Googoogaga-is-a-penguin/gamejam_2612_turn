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


static func box_arrays(size: Vector3, xf: Transform3D = Transform3D.IDENTITY, uv_scale := 1.0) -> Array:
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
	return _finish_arrays(verts, norms, uvs, idx, xf)


static func box(size: Vector3, xf: Transform3D = Transform3D.IDENTITY, uv_scale := 1.0) -> ArrayMesh:
	return _finish_from_arrays(box_arrays(size, xf, uv_scale))


static func make_uv_box(size: Vector3, xf: Transform3D = Transform3D.IDENTITY, uv_scale := 1.0) -> ArrayMesh:
	return box(size, xf, uv_scale)


static func quad_arrays(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> Array:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-12:
		n = (c - a).cross(d - b)
	if n.length_squared() < 1e-12:
		return []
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
	return _finish_arrays(verts, norms, uvs, idx, Transform3D.IDENTITY)


static func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> ArrayMesh:
	var arr := quad_arrays(a, b, c, d)
	if arr.is_empty():
		return null
	return _finish_from_arrays(arr)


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


static func _finish_arrays(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, idx: PackedInt32Array, xf: Transform3D) -> Array:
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
	return arr


static func _finish_from_arrays(arr: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


static func _finish(verts: PackedVector3Array, norms: PackedVector3Array,
		uvs: PackedVector2Array, idx: PackedInt32Array, xf: Transform3D) -> ArrayMesh:
	return _finish_from_arrays(_finish_arrays(verts, norms, uvs, idx, xf))


const PROFILE_SLICES := 16


static func new_lot_profile(center: Vector3, height: float) -> Dictionary:
	var h := maxf(height, 1.0)
	var slice_h := h / float(PROFILE_SLICES)
	var slices: Array = []
	slices.resize(PROFILE_SLICES)
	for i in PROFILE_SLICES:
		slices[i] = {"valid": false, "min_x": 1e20, "max_x": -1e20, "min_z": 1e20, "max_z": -1e20}
	return {
		"valid": false,
		"height": h,
		"slice_h": slice_h,
		"slices": slices,
		"outer_min": Vector3(1e20, 1e20, 1e20),
		"outer_max": Vector3(-1e20, -1e20, -1e20),
		"outer_aabb": AABB(center - Vector3(8.0, 0.0, 8.0), Vector3(16.0, h, 16.0)),
		"has_above_h": false,
		"above_min": Vector3(1e20, 1e20, 1e20),
		"above_max": Vector3(-1e20, -1e20, -1e20),
		"above_h_aabb": AABB(),
	}


static func _profile_add_tri(prof: Dictionary, tx0: float, tx1: float, ty0: float, ty1: float, tz0: float, tz1: float) -> void:
	var h: float = prof["height"]
	var slice_h: float = prof["slice_h"]
	var omin: Vector3 = prof["outer_min"]
	var omax: Vector3 = prof["outer_max"]
	prof["outer_min"] = Vector3(minf(omin.x, tx0), minf(omin.y, ty0), minf(omin.z, tz0))
	prof["outer_max"] = Vector3(maxf(omax.x, tx1), maxf(omax.y, ty1), maxf(omax.z, tz1))
	prof["valid"] = true
	if ty1 > h + 0.5:
		var amin: Vector3 = prof["above_min"]
		var amax: Vector3 = prof["above_max"]
		prof["above_min"] = Vector3(minf(amin.x, tx0), minf(amin.y, maxf(ty0, h + 0.5)), minf(amin.z, tz0))
		prof["above_max"] = Vector3(maxf(amax.x, tx1), maxf(amax.y, ty1), maxf(amax.z, tz1))
		prof["has_above_h"] = true
	if ty1 > 0.0 and ty0 < h:
		var s0 := clampi(int(floor(maxf(ty0, 0.0) / slice_h)), 0, PROFILE_SLICES - 1)
		var s1 := clampi(int(floor(minf(ty1, h - 0.001) / slice_h)), 0, PROFILE_SLICES - 1)
		var slices: Array = prof["slices"]
		for s in range(s0, s1 + 1):
			var sl: Dictionary = slices[s]
			sl["valid"] = true
			sl["min_x"] = minf(float(sl["min_x"]), tx0)
			sl["max_x"] = maxf(float(sl["max_x"]), tx1)
			sl["min_z"] = minf(float(sl["min_z"]), tz0)
			sl["max_z"] = maxf(float(sl["max_z"]), tz1)


static func _profile_finalize(prof: Dictionary) -> Dictionary:
	if bool(prof["valid"]):
		var omin: Vector3 = prof["outer_min"]
		var omax: Vector3 = prof["outer_max"]
		prof["outer_aabb"] = AABB(omin, omax - omin)
	if bool(prof["has_above_h"]):
		var amin: Vector3 = prof["above_min"]
		var amax: Vector3 = prof["above_max"]
		prof["above_h_aabb"] = AABB(amin, amax - amin)
	return prof


static func _part_arrays(p: Dictionary) -> Array:
	var arr = p.get("arrays", [])
	if arr is Array and not (arr as Array).is_empty():
		return arr
	var mm = p.get("mesh", null)
	if mm is ArrayMesh and (mm as ArrayMesh).get_surface_count() > 0:
		return (mm as ArrayMesh).surface_get_arrays(0)
	return []


static func merge_parts_into_profile(prof: Dictionary, parts: Array, filter_rect := Rect2()) -> Dictionary:
	var has_filter := filter_rect.size.x > 0.0 and filter_rect.size.y > 0.0
	var fx0 := filter_rect.position.x
	var fz0 := filter_rect.position.y
	var fx1 := fx0 + filter_rect.size.x
	var fz1 := fz0 + filter_rect.size.y
	for p in parts:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var arr := _part_arrays(p)
		if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var vc := verts.size()
		if vc < 3:
			continue
		var idx_var = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		var has_idx := idx_var is PackedInt32Array and (idx_var as PackedInt32Array).size() >= 3
		var xf: Transform3D = p.get("xf", Transform3D.IDENTITY)
		var is_ident := xf.basis == Basis.IDENTITY
		var off := xf.origin
		if has_idx:
			var idx: PackedInt32Array = idx_var
			var ic := idx.size()
			var k := 0
			while k + 2 < ic:
				var a := verts[idx[k]] + off if is_ident else xf * verts[idx[k]]
				var b := verts[idx[k + 1]] + off if is_ident else xf * verts[idx[k + 1]]
				var c := verts[idx[k + 2]] + off if is_ident else xf * verts[idx[k + 2]]
				k += 3
				var tx0 := minf(a.x, minf(b.x, c.x))
				var tx1 := maxf(a.x, maxf(b.x, c.x))
				var tz0 := minf(a.z, minf(b.z, c.z))
				var tz1 := maxf(a.z, maxf(b.z, c.z))
				if has_filter:
					var mx := 0.5 * (tx0 + tx1)
					var mz := 0.5 * (tz0 + tz1)
					if mx < fx0 or mx > fx1 or mz < fz0 or mz > fz1:
						continue
				var ty0 := minf(a.y, minf(b.y, c.y))
				var ty1 := maxf(a.y, maxf(b.y, c.y))
				_profile_add_tri(prof, tx0, tx1, ty0, ty1, tz0, tz1)
		else:
			var k := 0
			while k + 2 < vc:
				var a := verts[k] + off if is_ident else xf * verts[k]
				var b := verts[k + 1] + off if is_ident else xf * verts[k + 1]
				var c := verts[k + 2] + off if is_ident else xf * verts[k + 2]
				k += 3
				var tx0 := minf(a.x, minf(b.x, c.x))
				var tx1 := maxf(a.x, maxf(b.x, c.x))
				var tz0 := minf(a.z, minf(b.z, c.z))
				var tz1 := maxf(a.z, maxf(b.z, c.z))
				if has_filter:
					var mx := 0.5 * (tx0 + tx1)
					var mz := 0.5 * (tz0 + tz1)
					if mx < fx0 or mx > fx1 or mz < fz0 or mz > fz1:
						continue
				var ty0 := minf(a.y, minf(b.y, c.y))
				var ty1 := maxf(a.y, maxf(b.y, c.y))
				_profile_add_tri(prof, tx0, tx1, ty0, ty1, tz0, tz1)
	return _profile_finalize(prof)


static func compute_lot_profile(lot_parts: Array, center: Vector3, height: float, filter_rect := Rect2()) -> Dictionary:
	return merge_parts_into_profile(new_lot_profile(center, height), lot_parts, filter_rect)


static func merge_parts_into_profiles(lots: Array, parts: Array) -> void:
	if lots.is_empty() or parts.is_empty():
		return
	var rects: Array = []
	rects.resize(lots.size())
	var profs: Array = []
	profs.resize(lots.size())
	for li in lots.size():
		var lot: Dictionary = lots[li]
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var hx := fp.x * 0.5 + 6.0
		var hz := fp.y * 0.5 + 6.0
		rects[li] = [c.x - hx, c.x + hx, c.z - hz, c.z + hz]
		if not lot.has("_profile"):
			lot["_profile"] = new_lot_profile(c, float(lot["height"]))
		profs[li] = lot["_profile"]
	var n_lots := lots.size()
	for p in parts:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var arr := _part_arrays(p)
		if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var vc := verts.size()
		if vc < 3:
			continue
		var idx_var = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		var has_idx := idx_var is PackedInt32Array and (idx_var as PackedInt32Array).size() >= 3
		var xf: Transform3D = p.get("xf", Transform3D.IDENTITY)
		var is_ident := xf.basis == Basis.IDENTITY
		var off := xf.origin
		if has_idx:
			var idx: PackedInt32Array = idx_var
			var ic := idx.size()
			var k := 0
			while k + 2 < ic:
				var a := verts[idx[k]] + off if is_ident else xf * verts[idx[k]]
				var b := verts[idx[k + 1]] + off if is_ident else xf * verts[idx[k + 1]]
				var c2 := verts[idx[k + 2]] + off if is_ident else xf * verts[idx[k + 2]]
				k += 3
				var tx0 := minf(a.x, minf(b.x, c2.x))
				var tx1 := maxf(a.x, maxf(b.x, c2.x))
				var tz0 := minf(a.z, minf(b.z, c2.z))
				var tz1 := maxf(a.z, maxf(b.z, c2.z))
				var ty0 := minf(a.y, minf(b.y, c2.y))
				var ty1 := maxf(a.y, maxf(b.y, c2.y))
				var mx := 0.5 * (tx0 + tx1)
				var mz := 0.5 * (tz0 + tz1)
				for li in n_lots:
					var r: Array = rects[li]
					if mx >= float(r[0]) and mx <= float(r[1]) and mz >= float(r[2]) and mz <= float(r[3]):
						_profile_add_tri(profs[li], tx0, tx1, ty0, ty1, tz0, tz1)
		else:
			var k := 0
			while k + 2 < vc:
				var a := verts[k] + off if is_ident else xf * verts[k]
				var b := verts[k + 1] + off if is_ident else xf * verts[k + 1]
				var c2 := verts[k + 2] + off if is_ident else xf * verts[k + 2]
				k += 3
				var tx0 := minf(a.x, minf(b.x, c2.x))
				var tx1 := maxf(a.x, maxf(b.x, c2.x))
				var tz0 := minf(a.z, minf(b.z, c2.z))
				var tz1 := maxf(a.z, maxf(b.z, c2.z))
				var ty0 := minf(a.y, minf(b.y, c2.y))
				var ty1 := maxf(a.y, maxf(b.y, c2.y))
				var mx := 0.5 * (tx0 + tx1)
				var mz := 0.5 * (tz0 + tz1)
				for li in n_lots:
					var r: Array = rects[li]
					if mx >= float(r[0]) and mx <= float(r[1]) and mz >= float(r[2]) and mz <= float(r[3]):
						_profile_add_tri(profs[li], tx0, tx1, ty0, ty1, tz0, tz1)
	for li in n_lots:
		_profile_finalize(profs[li])
