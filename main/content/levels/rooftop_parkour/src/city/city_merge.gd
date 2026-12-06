extends RefCounted
## Geometry merger shared by the city streamer and the far skyline.
##
## Archetypes hand back parts in METRES:  {mesh: ArrayMesh, xf: Transform3D, mat: String}
## The merger bakes the part transform, subtracts the chunk origin, converts
## metres to game units (U = 1/0.547) and writes the material key into UV2.x.
## One ArrayMesh surface is produced per chunk, so a detail chunk costs one
## opaque draw call (including its ground).
##
## UV2 layout (frozen):  x = mat_id * 16 + style,  y = per-building seed [0,1].
## UV / COLOR are preserved from the source mesh (COLOR is a linear tint).

const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const U := 1.0 / 0.547
const GROUPS := {
	"facade_a": "facade", "facade_b": "facade", "facade_glass": "glass",
	"concrete": "struct", "metal": "struct", "roof": "struct",
	"ground_wet": "ground", "neon": "emissive", "billboard_frame": "emissive",
}
const GROUP_ORDER := ["facade", "glass", "struct", "ground", "emissive"]
const MAT_IDS := {
	"facade_a": 0, "facade_b": 1, "facade_glass": 2, "concrete": 3,
	"metal": 4, "roof": 5, "neon": 6, "billboard_frame": 7, "ground_wet": 8,
}


static func merge(parts: Array, origin_m: Vector3, material: Material,
		style := 0, seed := 0.0) -> Dictionary:
	var tint := Color.WHITE
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var tris := 0
	var used := 0
	var st := float(style)
	var sd := fposmod(float(seed), 1.0)
	for part in parts:
		if typeof(part) != TYPE_DICTIONARY:
			continue
		var xf: Transform3D = part.get("xf", Transform3D.IDENTITY)
		var key := String(part.get("mat", "concrete"))
		var mid := int(MAT_IDS.get(key, 3))
		var pst := float(part.get("_style", st))
		var psd := fposmod(float(part.get("_seed", sd)), 1.0)
		var code := Vector2(float(mid) * 16.0 + pst, psd)
		var surfs: Array = []
		var raw_arr = part.get("arrays", null)
		if raw_arr is Array and not raw_arr.is_empty():
			surfs.append(raw_arr)
		else:
			var mesh = part.get("mesh")
			if mesh == null or not (mesh is Mesh):
				continue
			var m: Mesh = mesh
			for si in m.get_surface_count():
				var a := m.surface_get_arrays(si)
				if not a.is_empty():
					surfs.append(a)
		for arr in surfs:
			if arr.is_empty():
				continue
			var raw_v = arr[Mesh.ARRAY_VERTEX]
			if raw_v == null:
				continue
			var v: PackedVector3Array = raw_v
			if v.is_empty():
				continue
			var n := PackedVector3Array()
			var uv := PackedVector2Array()
			var col := PackedColorArray()
			var ind := PackedInt32Array()
			if arr[Mesh.ARRAY_NORMAL] != null:
				n = arr[Mesh.ARRAY_NORMAL]
			if arr[Mesh.ARRAY_TEX_UV] != null:
				uv = arr[Mesh.ARRAY_TEX_UV]
			if arr[Mesh.ARRAY_COLOR] != null:
				col = arr[Mesh.ARRAY_COLOR]
			if arr[Mesh.ARRAY_INDEX] != null:
				ind = arr[Mesh.ARRAY_INDEX]
			var base := verts.size()
			var vc := v.size()
			var has_n := n.size() == vc
			var has_uv := uv.size() == vc
			var has_col := col.size() == vc
			var vs := PackedVector3Array()
			var ns := PackedVector3Array()
			vs.resize(vc)
			ns.resize(vc)
			for i in vc:
				var wp := xf * v[i]
				vs[i] = (wp - origin_m) * U
				if has_n:
					ns[i] = (xf.basis * n[i]).normalized()
				else:
					ns[i] = Vector3.UP
			verts.append_array(vs)
			norms.append_array(ns)
			if has_uv:
				uvs.append_array(uv)
			else:
				var fu := PackedVector2Array()
				fu.resize(vc)
				for i in vc:
					var wp := xf * v[i]
					fu[i] = Vector2(wp.x + wp.z, wp.y)
				uvs.append_array(fu)
			var codes := PackedVector2Array()
			codes.resize(vc)
			codes.fill(code)
			uv2s.append_array(codes)
			if has_col:
				if tint == Color.WHITE:
					cols.append_array(col)
				else:
					var fc := PackedColorArray()
					fc.resize(vc)
					for i in vc:
						var c := col[i] * tint
						c.a = col[i].a
						fc[i] = c
					cols.append_array(fc)
			else:
				var fw := PackedColorArray()
				fw.resize(vc)
				fw.fill(tint)
				cols.append_array(fw)
			if ind.is_empty():
				var fi := PackedInt32Array()
				fi.resize(vc)
				for i in vc:
					fi[i] = base + i
				idx.append_array(fi)
				tris += vc / 3
			else:
				var ic := ind.size()
				var fii := PackedInt32Array()
				fii.resize(ic)
				for i in ic:
					fii[i] = base + ind[i]
				idx.append_array(fii)
				tris += ic / 3
			used += 1
	if verts.is_empty():
		return {"mesh": null, "tris": 0, "surfaces": used, "verts": 0}
	var arr2 := []
	arr2.resize(Mesh.ARRAY_MAX)
	arr2[Mesh.ARRAY_VERTEX] = verts
	arr2[Mesh.ARRAY_NORMAL] = norms
	arr2[Mesh.ARRAY_TEX_UV] = uvs
	arr2[Mesh.ARRAY_TEX_UV2] = uv2s
	arr2[Mesh.ARRAY_COLOR] = cols
	arr2[Mesh.ARRAY_INDEX] = idx
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
	out.surface_set_material(0, material)
	return {"mesh": out, "tris": tris, "surfaces": used, "verts": verts.size()}


## Multi-surface variant for near chunks: one surface per material family
## (facade / glass / struct / ground / emissive), all sharing one cheap
## ShaderMaterial.
static func merge_groups(parts: Array, origin_m: Vector3, material: Material,
		style := 0, seed := 0.0) -> Dictionary:
	var raw := merge_groups_raw(parts, origin_m, style, seed)
	var surfaces: Array = raw["surfaces"]
	var out := ArrayMesh.new()
	for arr2 in surfaces:
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return {"mesh": out if out.get_surface_count() > 0 else null, "tris": int(raw["tris"]),
		"surfaces": out.get_surface_count(), "verts": 0}


static func merge_single_raw(parts: Array, origin_m: Vector3, style := 0, seed := 0.0) -> Dictionary:
	return merge_groups_raw(parts, origin_m, style, seed, true)


static func merge_groups_raw(parts: Array, origin_m: Vector3, style := 0, seed := 0.0,
		single_surface := false) -> Dictionary:
	var order: Array = ["all"] if single_surface else GROUP_ORDER
	var buckets := {}
	for g in order:
		buckets[g] = {
			"v": PackedVector3Array(), "n": PackedVector3Array(),
			"uv": PackedVector2Array(), "uv2": PackedVector2Array(),
			"c": PackedColorArray(), "i": PackedInt32Array(), "tris": 0,
		}
	var st := float(style)
	var sd := fposmod(float(seed), 1.0)
	var used := 0
	for part in parts:
		if typeof(part) != TYPE_DICTIONARY:
			continue
		var xf: Transform3D = part.get("xf", Transform3D.IDENTITY)
		var key := String(part.get("mat", "concrete"))
		var gname := "all" if single_surface else String(GROUPS.get(key, "struct"))
		var b: Dictionary = buckets[gname]
		var bv: PackedVector3Array = b["v"]
		var bn: PackedVector3Array = b["n"]
		var buv: PackedVector2Array = b["uv"]
		var buv2: PackedVector2Array = b["uv2"]
		var bc: PackedColorArray = b["c"]
		var bi: PackedInt32Array = b["i"]
		var btris: int = int(b["tris"])
		var mid := int(MAT_IDS.get(key, 3))
		var pst := float(part.get("_style", st))
		var psd := fposmod(float(part.get("_seed", sd)), 1.0)
		var code := Vector2(float(mid) * 16.0 + pst, psd)
		var tint: Color = Color.WHITE
		var surfs: Array = []
		var raw_arr = part.get("arrays", null)
		if raw_arr is Array and not raw_arr.is_empty():
			surfs.append(raw_arr)
		else:
			var mesh = part.get("mesh")
			if mesh == null or not (mesh is Mesh):
				continue
			var m: Mesh = mesh
			for si in m.get_surface_count():
				var a: Array = m.surface_get_arrays(si)
				if not a.is_empty():
					surfs.append(a)
		for arr in surfs:
			if arr.is_empty():
				continue
			var raw_v = arr[Mesh.ARRAY_VERTEX]
			if raw_v == null:
				continue
			var v: PackedVector3Array = raw_v
			if v.is_empty():
				continue
			var n := PackedVector3Array()
			var uv := PackedVector2Array()
			var col := PackedColorArray()
			var ind := PackedInt32Array()
			if arr[Mesh.ARRAY_NORMAL] != null: n = arr[Mesh.ARRAY_NORMAL]
			if arr[Mesh.ARRAY_TEX_UV] != null: uv = arr[Mesh.ARRAY_TEX_UV]
			if arr[Mesh.ARRAY_COLOR] != null: col = arr[Mesh.ARRAY_COLOR]
			if arr[Mesh.ARRAY_INDEX] != null: ind = arr[Mesh.ARRAY_INDEX]
			var base: int = bv.size()
			var vc := v.size()
			var vs := PackedVector3Array(); vs.resize(vc)
			var ns := PackedVector3Array(); ns.resize(vc)
			for i in vc:
				var wp := xf * v[i]
				vs[i] = (wp - origin_m) * U
				ns[i] = (xf.basis * n[i]).normalized() if n.size() == vc else Vector3.UP
			bv.append_array(vs)
			bn.append_array(ns)
			if uv.size() == vc:
				buv.append_array(uv)
			else:
				var fu := PackedVector2Array(); fu.resize(vc)
				for i in vc:
					var wp2 := xf * v[i]
					fu[i] = Vector2(wp2.x + wp2.z, wp2.y)
				buv.append_array(fu)
			var codes := PackedVector2Array(); codes.resize(vc); codes.fill(code)
			buv2.append_array(codes)
			var fc := PackedColorArray(); fc.resize(vc)
			if col.size() == vc:
				fc = col
			else:
				fc.fill(tint)
			bc.append_array(fc)
			var fi := PackedInt32Array()
			if ind.is_empty():
				fi.resize(vc)
				for i in vc: fi[i] = base + i
				btris += vc / 3
			else:
				fi.resize(ind.size())
				for i in ind.size(): fi[i] = base + ind[i]
				btris += ind.size() / 3
			bi.append_array(fi)
			used += 1
		b["v"] = bv
		b["n"] = bn
		b["uv"] = buv
		b["uv2"] = buv2
		b["c"] = bc
		b["i"] = bi
		b["tris"] = btris
	var surfaces: Array = []
	var total := 0
	for g in order:
		var b: Dictionary = buckets[g]
		if (b["v"] as PackedVector3Array).is_empty():
			continue
		var arr2 := []
		arr2.resize(Mesh.ARRAY_MAX)
		arr2[Mesh.ARRAY_VERTEX] = b["v"]
		arr2[Mesh.ARRAY_NORMAL] = b["n"]
		arr2[Mesh.ARRAY_TEX_UV] = b["uv"]
		arr2[Mesh.ARRAY_TEX_UV2] = b["uv2"]
		arr2[Mesh.ARRAY_COLOR] = b["c"]
		arr2[Mesh.ARRAY_INDEX] = b["i"]
		surfaces.append(arr2)
		total += int(b["tris"])
	return {"surfaces": surfaces, "tris": total}


## Adds a quad (four corners, metres) to a parts array.
static func quad_part(a: Vector3, b: Vector3, c: Vector3, d: Vector3, mat := "concrete") -> Dictionary:
	var arr := Kit.quad_arrays(a, b, c, d)
	return {"mesh": null, "arrays": arr, "xf": Transform3D.IDENTITY, "mat": mat}


static func box_part(size: Vector3, xf: Transform3D, mat := "concrete") -> Dictionary:
	var arr := Kit.box_arrays(size, xf)
	return {"mesh": null, "arrays": arr, "xf": Transform3D.IDENTITY, "mat": mat}
