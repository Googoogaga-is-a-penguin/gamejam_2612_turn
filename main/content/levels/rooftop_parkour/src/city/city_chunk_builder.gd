extends RefCounted
## Builds one 250 m chunk: plan lots -> archetype parts -> skybridges ->
## ground / plinths / street furniture -> one merged ArrayMesh + one Media mesh.

const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Connectors = preload("res://rooftop_parkour/src/city/city_connectors.gd")
const Fallback = preload("res://rooftop_parkour/src/city/city_fallback_archetypes.gd")
const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const CityMedia = preload("res://rooftop_parkour/src/city/city_media.gd")
const UpperCorridorDetail = preload("res://rooftop_parkour/src/city/upper/upper_corridor_detail.gd")
const UpperGround = preload("res://rooftop_parkour/src/city/upper/upper_ground_detail.gd")

const LOWER_PATH := "res://rooftop_parkour/src/city/lower/lower_archetypes.gd"
const UPPER_PATH := "res://rooftop_parkour/src/city/upper/upper_archetypes.gd"

static var _lower = null
static var _upper = null
static var _loaded := false
static var _lower_ok := false
static var _upper_ok := false

static var _hero_cache := {}
static var _hero_order: Array = []
static var _hero_ms := 0.0
static var _cache_mutex := Mutex.new()
static var _gov := {
	"lower": {"d1_ms": 0.0, "d1_tris": 0.0, "d0_ms": 0.0, "d0_tris": 0.0, "cool": 0, "warned": false},
	"upper": {"d1_ms": 0.0, "d1_tris": 0.0, "d0_ms": 0.0, "d0_tris": 0.0, "cool": 0, "warned": false},
}


static func archetype_status() -> Dictionary:
	_ensure_loaded()
	return {"lower": _lower_ok, "upper": _upper_ok}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_lower = _load_archetype(LOWER_PATH)
	_upper = _load_archetype(UPPER_PATH)
	_lower_ok = _lower != null
	_upper_ok = _upper != null
	print("[city] archetypes: lower=%s upper=%s (fallback fills any gap)" % [
		"ok" if _lower_ok else "missing", "ok" if _upper_ok else "missing"])
	_calibrate()


static func _load_archetype(path: String):
	if not ResourceLoader.exists(path):
		return null
	var s = load(path)
	if s == null or not (s is Script):
		return null
	var methods: Array = s.get_script_method_list()
	for m in methods:
		if String(m.get("name", "")) == "build_lot":
			return s
	return null


static func build(cx: int, cz: int, detail: int, mats: Dictionary, material: Material, focus_m := Vector3.INF) -> Dictionary:
	if not Lots.is_active(cx, cz):
		return {"mesh": null, "tris": 0, "lots": 0, "keep": false}
	_ensure_loaded()
	var is_upper_chunk := Lots.chunk_origin(cx, cz).z >= Lots.RIVER_Z1
	var eff_detail := 1 if is_upper_chunk else detail
	var t_plan0 := Time.get_ticks_usec()
	var plan := Lots.plan_chunk(cx, cz, eff_detail)
	var t_plan1 := Time.get_ticks_usec()
	if not plan.get("keep", false):
		return {"mesh": null, "tris": 0, "lots": 0, "keep": false}
	var parts: Array = []
	var micro_parts: Array = []
	var platforms: Array = []
	var lights: Array = []
	var billboards: Array = []
	var lots: Array = plan["lots"]
	var hero_built := 0
	var upper_mats := {"arrays_only": true}
	var origin_m: Vector3 = plan["origin"]
	var mid_x := origin_m.x + Lots.CHUNK * 0.5
	var mid_z := origin_m.z + Lots.CHUNK * 0.5
	var quad_parts: Array = [[], [], [], []]
	var is_sw_cb := RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe")
	if is_upper_chunk:
		var up_lot_det := 1 if is_sw_cb else 2
		for lot in lots:
			var style := int(lot["style"])
			var seed01 := _seed01(int(lot["seed"]))
			var lc: Vector3 = lot["center"]
			var q_idx := (1 if lc.x >= mid_x else 0) + (2 if lc.z >= mid_z else 0)
			var q_arr: Array = quad_parts[q_idx]
			var res := _build_lot(lot, up_lot_det, upper_mats)
			if res.is_empty():
				res = Fallback.build_lot(lot, 1, mats)
			var lot_all_parts: Array = []
			for rp in res.get("parts", []):
				if typeof(rp) != TYPE_DICTIONARY:
					continue
				lot_all_parts.append(rp)
				if int(rp.get("layer", 0)) == 1:
					_append_parts(micro_parts, [rp], style, seed01)
				else:
					_append_parts(q_arr, [rp], style, seed01)
			var shell_rng := RandomNumberGenerator.new()
			shell_rng.seed = int(lot["seed"]) ^ 0x2f6e2b1
			var shell := _near_shell(lot, shell_rng, true)
			var shell_parts: Array = shell.get("parts", [])
			for sp in shell_parts:
				if typeof(sp) == TYPE_DICTIONARY:
					lot_all_parts.append(sp)
			lot["_profile"] = Kit.compute_lot_profile(lot_all_parts, lot["center"], float(lot["height"]))
			_append_parts(micro_parts, shell_parts, style, seed01)
			hero_built += 1
			for p in res.get("platforms", []):
				if typeof(p) == TYPE_DICTIONARY:
					platforms.append(p)
			for l in res.get("lights", []):
				if typeof(l) == TYPE_DICTIONARY:
					lights.append(l)
			var bb_aabbs: Array[AABB] = []
			for existing_b in billboards:
				bb_aabbs.append(_billboard_slot_aabb(existing_b))
			for b in res.get("billboards", []):
				if typeof(b) == TYPE_DICTIONARY:
					var ba := _billboard_slot_aabb(b)
					var overlaps_b := false
					for prev_ba in bb_aabbs:
						if ba.intersects(prev_ba):
							overlaps_b = true
							break
					if not overlaps_b:
						bb_aabbs.append(ba)
						billboards.append(b)
	elif eff_detail == 0:
		_far_lod_parts(parts, lots)
	else:
		var detailed := 0
		var detail_tris := 0
		var far_tris := 0
		var hero_count := 0
		var hero2_count := 0
		for lot in lots:
			var style := int(lot["style"])
			var seed01 := _seed01(int(lot["seed"]))
			var c: Vector3 = lot["center"]
			var ld := eff_detail
			var hero := eff_detail == 1 and _is_hero_lot(lot)
			var hlevel := 1
			var near_target_cor := false
			if eff_detail == 1:
				var dist := Vector2(c.x - focus_m.x, c.z - focus_m.z).length()
				var max_heroes := 4
				var max_h_dist := 260.0
				var max_det := 6
				if hero:
					if hero_count >= max_heroes or dist > max_h_dist:
						ld = 0
				elif detailed >= max_det or detail_tris >= 160000 or dist > 235.0:
					ld = 0
			var res := {}
			if ld == 0:
				if _arch_allowed(lot, 0):
					res = _build_lot(lot, 0, mats)
				if res.is_empty():
					res = _cheap_far_lot(lot)
			elif ld == 1 and hero:
				var t_hero := Time.get_ticks_usec()
				res = _hero_detail(lot, mats)
				if not res.is_empty():
					hero_count += 1
					hero_built += 1
					var hms := float(Time.get_ticks_usec() - t_hero) / 1000.0
					if hms > 0.01:
						_hero_ms = lerpf(_hero_ms, hms, 0.4)
			elif _arch_allowed(lot, ld):
				var t_arch := Time.get_ticks_usec()
				res = _build_lot(lot, ld, mats)
				var arch_ms := float(Time.get_ticks_usec() - t_arch) / 1000.0
				if not res.is_empty():
					_record_arch(lot, ld, arch_ms, _res_tris(res))
			if res.is_empty():
				res = Fallback.build_lot(lot, ld, mats)
			var lt := _res_tris(res)
			if ld == 1:
				var cap := 22000 if hero else 28000
				if lt > cap or detail_tris + lt > 96000:
					res = _cheap_far_lot(lot)
					lt = _res_tris(res)
					ld = 0
			if ld == 0:
				if lt > 4500 or far_tris + lt > 18000:
					res = _cheap_far_lot(lot)
					lt = _res_tris(res)
				far_tris += lt
			else:
				detailed += 1
				detail_tris += lt
			_append_parts(parts, res.get("parts", []), style, seed01)
			if ld == 1:
				var shell_rng := RandomNumberGenerator.new()
				shell_rng.seed = int(lot["seed"]) ^ 0x2f6e2b1
				var shell := _near_shell(lot, shell_rng, hero and hlevel == 2)
				_append_parts(parts, shell.get("parts", []), style, seed01)
			for p in res.get("platforms", []):
				if typeof(p) == TYPE_DICTIONARY:
					platforms.append(p)
			for l in res.get("lights", []):
				if typeof(l) == TYPE_DICTIONARY:
					lights.append(l)
			if eff_detail == 1:
				var bb_aabbs: Array[AABB] = []
				for existing_b in billboards:
					bb_aabbs.append(_billboard_slot_aabb(existing_b))
				for b in res.get("billboards", []):
					if typeof(b) == TYPE_DICTIONARY:
						var ba := _billboard_slot_aabb(b)
						var overlaps_b := false
						for prev_ba in bb_aabbs:
							if ba.intersects(prev_ba):
								overlaps_b = true
								break
						if not overlaps_b:
							bb_aabbs.append(ba)
							billboards.append(b)
	var t_parts1 := Time.get_ticks_usec()
	var neighbors: Array = []
	if eff_detail == 1:
		for off in [Vector2i(1, 0), Vector2i(0, 1)]:
			var oo: Vector2i = off
			var nx: int = cx + oo.x
			var nz: int = cz + oo.y
			if not Lots.is_active(nx, nz):
				continue
			var np := Lots.plan_chunk(nx, nz, 1 if is_upper_chunk else 0)
			for nl in np["lots"]:
				neighbors.append({"lot": nl, "cx": nx, "cz": nz})
	var conn := Connectors.build_with_records(lots, eff_detail, neighbors, Vector3.INF if is_upper_chunk else focus_m)
	var br: Array = conn.get("parts", [])
	for p in br:
		if is_upper_chunk:
			micro_parts.append(p)
		else:
			parts.append(p)
	var cdet := UpperCorridorDetail.build_chunk_corridor_details(plan, lots, eff_detail, Vector3.INF if is_upper_chunk else focus_m)
	for cp in cdet.get("parts", []):
		if is_upper_chunk:
			var cq := _part_quadrant(cp, mid_x, mid_z)
			(quad_parts[cq] as Array).append(cp)
		else:
			parts.append(cp)
	var bridge_recs: Array = []
	if eff_detail == 1:
		bridge_recs.append_array(conn.get("records", []))
		bridge_recs.append_array(cdet.get("bridge_records", []))
		for cbb in cdet.get("billboards", []):
			if typeof(cbb) == TYPE_DICTIONARY:
				billboards.append(cbb)
	var ground_detail_parts: Array = []
	if is_upper_chunk:
		var rect: Rect2 = plan["rect"]
		var hx := rect.size.x * 0.5
		var hz := rect.size.y * 0.5
		for qz_i in 2:
			for qx_i in 2:
				var qx0 := rect.position.x + float(qx_i) * hx
				var qz0 := rect.position.y + float(qz_i) * hz
				(quad_parts[qx_i + qz_i * 2] as Array).append(Merge.quad_part(
					Vector3(qx0, 0.0, qz0),
					Vector3(qx0, 0.0, qz0 + hz),
					Vector3(qx0 + hx, 0.0, qz0 + hz),
					Vector3(qx0 + hx, 0.0, qz0), "ground_wet"))
		UpperGround.add_upper_ground(ground_detail_parts, plan, 1, lots, Vector3.INF)
		Kit.merge_parts_into_profiles(lots, cdet.get("parts", []))
	else:
		_add_ground(parts, plan, eff_detail, lots, focus_m)
	var media_ctx := {"cdet_parts": cdet.get("parts", []), "cdet_billboards": cdet.get("billboards", [])} if is_upper_chunk else {}
	var media := CityMedia.build_chunk(plan, lots, eff_detail, Vector3.INF if is_upper_chunk else focus_m, bridge_recs, is_upper_chunk, media_ctx)
	var t_ground := Time.get_ticks_usec()
	var chunk_seed01 := _seed01(int(plan["seed"]))
	if is_upper_chunk:
		var core_quads: Array = []
		var core_t := 0
		for qi in 4:
			var q_arr2: Array = quad_parts[qi]
			if q_arr2.is_empty():
				continue
			var q_raw := Merge.merge_single_raw(q_arr2, plan["origin"], 0, chunk_seed01)
			var q_surfs: Array = q_raw["surfaces"]
			if not q_surfs.is_empty():
				core_quads.append(q_surfs)
				core_t += int(q_raw["tris"])
		var micro_raw := {"surfaces": [], "tris": 0}
		if not micro_parts.is_empty():
			micro_raw = Merge.merge_single_raw(micro_parts, plan["origin"], 0, chunk_seed01)
		var gd_raw := {"surfaces": [], "tris": 0}
		if not ground_detail_parts.is_empty():
			gd_raw = Merge.merge_single_raw(ground_detail_parts, plan["origin"], 0, chunk_seed01)
		var t_merge_u := Time.get_ticks_usec()
		var cdet_br_u := (cdet.get("bridge_records", []) as Array).size()
		var micro_t := int(micro_raw["tris"])
		var gd_t := int(gd_raw["tris"])
		var occ_verts := PackedVector3Array()
		var occ_indices := PackedInt32Array()
		_append_upper_occluders(lots, plan["origin"], occ_verts, occ_indices)
		var first_surfs: Array = core_quads[0] if not core_quads.is_empty() else []
		return {
			"mesh": null,
			"occluder_verts": occ_verts,
			"occluder_indices": occ_indices,
			"core_quads": core_quads,
			"core_surfaces": first_surfs,
			"micro_surfaces": micro_raw["surfaces"],
			"ground_detail_surfaces": gd_raw["surfaces"],
			"tris": core_t + micro_t + gd_t,
			"core_tris": core_t,
			"micro_tris": micro_t,
			"ground_detail_tris": gd_t,
			"lots": lots.size(),
			"bridges": br.size() + cdet_br_u,
			"bridge_count": int(conn.get("actual", 0)) + cdet_br_u,
			"platforms": platforms, "lights": lights, "billboards": billboards,
			"keep": true, "detail": eff_detail, "cx": cx, "cz": cz,
			"seed": plan["seed"], "hero_built": hero_built, "hero_ms": _hero_ms,
			"t_plan_ms": float(t_plan1 - t_plan0) / 1000.0,
			"t_parts_ms": float(t_parts1 - t_plan1) / 1000.0,
			"t_conn_ms": float(t_ground - t_parts1) / 1000.0,
			"t_merge_ms": float(t_merge_u - t_ground) / 1000.0,
			"surfaces": core_quads.size(),
			"parts": parts.size() + micro_parts.size(), "verts": 0,
			"media_mesh": null,
			"giant_media_mesh": null,
			"mid_media_mesh": null,
			"small_media_mesh": null,
			"giant_media_arrays": media.get("giant_arrays", []),
			"mid_media_arrays": media.get("mid_arrays", []),
			"small_media_arrays": media.get("small_arrays", []),
			"media_panels": int(media.get("panels", 0)),
			"giant_panels": int(media.get("giant_panels", 0)),
			"upper_lots": int(media.get("upper_lots", 0)),
			"media_tris": int(media.get("tris", 0)),
		}
	var merged := {}
	if eff_detail == 1:
		merged = Merge.merge_groups(parts, plan["origin"], material, 0, chunk_seed01)
	else:
		merged = Merge.merge(parts, plan["origin"], material, 0, chunk_seed01)
	var t_merge := Time.get_ticks_usec()
	var cdet_br_n := (cdet.get("bridge_records", []) as Array).size()
	var total_tris := int(merged["tris"])
	return {
		"mesh": merged["mesh"], "tris": total_tris, "lots": lots.size(),
		"ground_detail_mesh": null,
		"ground_detail_tris": 0,
		"bridges": br.size() + cdet_br_n, "bridge_count": int(conn.get("actual", 0)) + cdet_br_n,
		"platforms": platforms, "lights": lights, "billboards": billboards,
		"keep": true, "detail": eff_detail, "cx": cx, "cz": cz,
		"seed": plan["seed"], "hero_built": hero_built, "hero_ms": _hero_ms,
		"t_plan_ms": float(t_plan1 - t_plan0) / 1000.0,
		"t_parts_ms": float(t_parts1 - t_plan1) / 1000.0,
		"t_conn_ms": float(t_ground - t_parts1) / 1000.0,
		"t_merge_ms": float(t_merge - t_ground) / 1000.0, "surfaces": int(merged.get("surfaces", 1)),
		"parts": parts.size(), "verts": merged.get("verts", 0),
		"media_mesh": media.get("mesh", null),
		"giant_media_mesh": media.get("giant_mesh", null),
		"mid_media_mesh": media.get("mid_mesh", null),
		"small_media_mesh": media.get("small_mesh", null),
		"media_panels": int(media.get("panels", 0)),
		"giant_panels": int(media.get("giant_panels", 0)),
		"upper_lots": int(media.get("upper_lots", 0)),
		"media_tris": int(media.get("tris", 0)),
	}


static func _far_lod_parts(parts: Array, lots: Array) -> void:
	# Batched mid-range (180..620 m) silhouettes for V4 Lower City industrial furnace bastions.
	var geos := {}
	for lot in lots:
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var seed_i := int(lot["seed"])
		var raw_st := int(lot["style"])
		var zone := String(lot.get("zone", "lower"))
		if zone == "upper":
			continue
		var sa := clampf(0.03 + 0.94 * _seed01(seed_i), 0.03, 0.97)
		var wcol := Color(1.0, 1.0, 1.0, sa)
		var uvo := Vector2(float(seed_i & 255) * 0.7, float((seed_i >> 8) & 255) * 0.5)
		if true:
			# V4 Lower City industrial / brutalist silhouettes + cooling towers + smokestacks + furnace vents!
			var st_l := raw_st % 6
			var mat := "facade_b" if (st_l == 3 or st_l == 5) else "facade_a"
			var g: Geo = _geo(geos, mat)
			var g_con: Geo = _geo(geos, "concrete")
			var g_met: Geo = _geo(geos, "metal")
			var g_nn2: Geo = _geo(geos, "neon")
			var furnace_col := Color(1.0, 0.48, 0.14, sa)
			var alert_col := Color(1.0, 0.18, 0.24, sa)

			var lower_h := h * 0.68
			var upper_h := h - lower_h
			g.add_box(Vector3(fp.x, lower_h, fp.y), c + Vector3(0, lower_h * 0.5, 0), 0.0, wcol, 1.0, uvo)
			if upper_h > 3.0:
				g.add_box(Vector3(fp.x * 0.78, upper_h, fp.y * 0.78), c + Vector3(0, lower_h + upper_h * 0.5, 0), 0.0, wcol, 1.0, uvo)
			_geo(geos, "roof").add_box(Vector3(fp.x * 0.74, 0.6, fp.y * 0.74), c + Vector3(0, h + 0.3, 0))

			# Recessed ground-level blast-furnace heat-sink glow on 45% of Lower City blocks
			if (seed_i % 5) < 2:
				g_nn2.add_box(Vector3(fp.x * 0.68, 2.4, 0.35), c + Vector3(0, 3.8, fp.y * 0.5 + 0.08), 0.0, furnace_col)

			# Rooftop V4 industrial landmarks: Hyperbolic Cooling Tower OR Twin Smokestacks!
			var ind_pick := posmod(seed_i, 7)
			if ind_pick == 0 and minf(fp.x, fp.y) >= 22.0 and _roof_clear_of_corridors(c, h, 24.0):
				var cr := minf(fp.x, fp.y) * 0.24
				var ch := clampf(h * 0.22, 12.0, 24.0)
				g_con.add_cylinder(cr, ch * 0.48, 12, c + Vector3(0, h, 0))
				g_con.add_cylinder(cr * 0.76, ch * 0.32, 12, c + Vector3(0, h + ch * 0.48, 0))
				g_con.add_cylinder(cr * 0.88, ch * 0.20, 12, c + Vector3(0, h + ch * 0.80, 0))
				g_nn2.add_cylinder(cr * 0.80, 0.5, 10, c + Vector3(0, h + ch - 0.3, 0), furnace_col)
			elif ind_pick == 1 and fp.x >= 20.0 and _roof_clear_of_corridors(c, h, 30.0):
				var sh_s := clampf(h * 0.32, 16.0, 30.0)
				for sx in [-3.2, 3.2]:
					g_met.add_cylinder(1.4, sh_s, 10, c + Vector3(sx, h, 0))
					g_nn2.add_cylinder(1.5, 0.55, 10, c + Vector3(sx, h + sh_s - 0.8, 0), furnace_col)
					g_nn2.add_box(Vector3(0.7, 0.7, 0.7), c + Vector3(sx, h + sh_s + 0.4, 0), 0.0, alert_col)

	for mat in geos:
		var g2: Geo = geos[mat]
		if not g2.is_empty():
			parts.append({"mesh": g2.build(), "xf": Transform3D.IDENTITY, "mat": mat})


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]


static func _is_hero_lot(lot: Dictionary) -> bool:
	var c: Vector3 = lot["center"]
	if c.z > 1520.0 and c.z < 2120.0 and absf(c.x) < 340.0:
		return true
	if c.z >= 3000.0 and c.z <= 3360.0 and absf(c.x) < 880.0:
		return true
	var p := Vector2(c.x, c.z)
	for cor in Lots.CORRIDORS:
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			if Lots._dist_point_seg(p, pts[i], pts[i + 1]) < 215.0:
				return true
	return false


static func _hero_key(lot: Dictionary) -> String:
	var fp: Vector2 = lot["footprint"]
	return "%s|%d|%d|%d|%d|%d" % [
		String(lot["zone"]), int(lot["seed"]), int(lot["style"]),
		int(round(fp.x)), int(round(fp.y)), int(round(float(lot["height"])))]


static func _hero_detail(lot: Dictionary, mats: Dictionary) -> Dictionary:
	var key := _hero_key(lot)
	_cache_mutex.lock()
	var cached = _hero_cache.get(key, null)
	_cache_mutex.unlock()
	if cached != null:
		return cached
	var t0 := Time.get_ticks_usec()
	var res := _build_lot(lot, 1, mats)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if res.is_empty():
		return {}
	_cache_mutex.lock()
	_hero_cache[key] = res
	_hero_order.append(key)
	while _hero_order.size() > 72:
		var old = _hero_order.pop_front()
		_hero_cache.erase(old)
	var csz := _hero_cache.size()
	_cache_mutex.unlock()
	print("[city] hero detail %s cached: %.1f ms, %d tris (cache %d)" % [
		String(lot["zone"]), ms, _res_tris(res), csz])
	return res


static func _arch_allowed(lot: Dictionary, detail: int) -> bool:
	var zone := String(lot.get("zone", "lower"))
	var script = _lower if zone == "lower" else _upper
	if script == null:
		return false
	_cache_mutex.lock()
	var st: Dictionary = _gov[zone]
	var cool_until := int(st["cool"])
	var d1_ms := float(st["d1_ms"])
	var d1_tris := float(st["d1_tris"])
	var d0_ms := float(st["d0_ms"])
	var d0_tris := float(st["d0_tris"])
	_cache_mutex.unlock()
	if cool_until > Time.get_ticks_msec():
		return false
	if detail == 1:
		return d1_ms <= 80.0 and d1_tris <= 25000.0
	return d0_ms <= 2.5 and d0_tris <= 1200.0


static func _record_arch(lot: Dictionary, detail: int, ms: float, tris: int) -> void:
	var zone := String(lot.get("zone", "lower"))
	var mk := "d1_ms" if detail == 1 else "d0_ms"
	var tk := "d1_tris" if detail == 1 else "d0_tris"
	_cache_mutex.lock()
	var st: Dictionary = _gov[zone]
	st[mk] = lerpf(float(st[mk]), ms, 0.4)
	st[tk] = lerpf(float(st[tk]), float(tris), 0.4)
	var over := (detail == 1 and (ms > 150.0 or tris > 42000)) or (detail == 0 and (ms > 10.0 or tris > 4000))
	var warn_now := false
	if over:
		st["cool"] = Time.get_ticks_msec() + 120000
		if not bool(st["warned"]):
			st["warned"] = true
			warn_now = true
	_cache_mutex.unlock()
	if warn_now:
		print("[city] perf guard: %s archetype detail=%d is %.1f ms / %d tris; using fast fallback for 120 s" % [
			zone, detail, ms, tris])


static func perf_report() -> Dictionary:
	var out := {}
	for z in _gov:
		var st: Dictionary = _gov[z]
		out[z] = {
			"d1_ms": snappedf(float(st["d1_ms"]), 0.01),
			"d1_tris": int(float(st["d1_tris"])),
			"d0_ms": snappedf(float(st["d0_ms"]), 0.01),
			"d0_tris": int(float(st["d0_tris"])),
			"cooling": int(st["cool"]) > Time.get_ticks_msec(),
		}
	return out


static func _calibrate() -> void:
	var samples := [
		{"zone": "lower", "script": _lower, "lot": {"center": Vector3(0, 0, 1800), "footprint": Vector2(42, 46), "height": 130.0, "seed": 424242, "zone": "lower", "style": 3}},
		{"zone": "upper", "script": _upper, "lot": {"center": Vector3(180, 0, 3600), "footprint": Vector2(40, 40), "height": 210.0, "seed": 919191, "zone": "upper", "style": 1}},
	]
	for s in samples:
		var script = s["script"]
		if script == null:
			continue
		for d in ([1] if String(s["zone"]) == "upper" else [1, 0]):
			var t0 := Time.get_ticks_usec()
			var res = null
			if script.has_method("build_lot"):
				res = script.call("build_lot", s["lot"], d, {})
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			if res is Dictionary:
				_record_arch(s["lot"], d, ms, _res_tris(res))
				print("[city] calibrate %s detail=%d: %.1f ms, %d tris" % [
					String(s["zone"]), d, ms, _res_tris(res)])


static func _res_tris(res: Dictionary) -> int:
	var t := 0
	for p in res.get("parts", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var m = p.get("mesh")
		if m == null or not (m is Mesh):
			continue
		var mm: Mesh = m
		for s in mm.get_surface_count():
			var arr: Array = mm.surface_get_arrays(s)
			if arr.is_empty():
				continue
			if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null:
				t += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
				t += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t


static func _cheap_far_lot(lot: Dictionary) -> Dictionary:
	var parts: Array = []
	_far_lod_parts(parts, [lot])
	return {"parts": parts, "platforms": [], "lights": []}


static func _near_shell(lot: Dictionary, rng: RandomNumberGenerator, dense := false) -> Dictionary:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var zone := String(lot.get("zone", "lower"))
	var geos := {}
	var con: Geo = _geo(geos, "concrete")
	var met: Geo = _geo(geos, "metal")
	var neon: Geo = _geo(geos, "neon")

	if zone == "upper":
		# V5 Upper City: UpperArchetypes already sculpts twisted/sail/cylindrical shafts.
		# Only dress the ground-level podium forecourt with sleek champagne-titanium canopies
		# & glowing curb guide strips so nothing floats outside tapered/twisted upper shafts!
		var n_col: Color = [
			Color(0.14, 0.86, 1.00), Color(1.00, 0.24, 0.66), Color(1.00, 0.78, 0.36),
		][rng.randi() % 3]
		var pod_y := 7.2
		for sz in [-1.0, 1.0]:
			met.add_box(Vector3(fp.x * 0.72, 0.36, 2.2), Vector3(c.x, pod_y, c.z + sz * (fp.y * 0.5 + 0.9)), 0.0, Color(0.76, 0.74, 0.68))
			neon.add_box(Vector3(fp.x * 0.68, 0.14, 0.14), Vector3(c.x, pod_y - 0.18, c.z + sz * (fp.y * 0.5 + 1.9)), 0.0, n_col)
		var parts_u: Array = []
		for mat_u in geos:
			var gu: Geo = geos[mat_u]
			if not gu.is_empty():
				parts_u.append({"mesh": null, "arrays": gu.build_arrays(), "xf": Transform3D.IDENTITY, "mat": mat_u})
		return {"parts": parts_u, "platforms": [], "lights": []}

	# V4 Lower City: Heavy raw concrete ledges, black-iron geothermal risers, AC cages & molten-orange vents!
	var col: Color = [
		Color(1.00, 0.52, 0.16), Color(1.00, 0.20, 0.26), Color(1.00, 0.72, 0.30), Color(0.28, 0.80, 0.92),
	][rng.randi() % 4]
	var y := 10.0
	while y < h - 8.0:
		con.add_box(Vector3(fp.x + 1.0, 0.34, 0.75), Vector3(c.x, y, c.z + fp.y * 0.5 + 0.32))
		con.add_box(Vector3(0.75, 0.34, fp.y + 1.0), Vector3(c.x + fp.x * 0.5 + 0.32, y, c.z))
		y += rng.randf_range(4.2, 6.4) if dense else rng.randf_range(7.5, 13.5)

	# Heavy black-iron geothermal vertical pipe risers with flange collars
	var pipes := rng.randi_range(2, 4)
	for i in pipes:
		var z := c.z + rng.randf_range(-fp.y * 0.38, fp.y * 0.38)
		var p := Vector3(c.x + fp.x * 0.5 + 0.58, 0.5, z)
		var pr := rng.randf_range(0.24, 0.42)
		met.add_cylinder(pr, h - 1.5, 8, p, Color(0.24, 0.26, 0.30))
		for rf in [0.25, 0.55, 0.82]:
			met.add_cylinder(pr * 1.35, 0.38, 8, p + Vector3(0, h * float(rf), 0), Color(0.42, 0.44, 0.48))

	# Recessed ground-level blast-furnace heat-sink grill with molten orange core!
	if fp.x > 16.0 and rng.randf() < 0.72:
		var gw := minf(fp.x * 0.58, 16.0)
		var gz := c.z + fp.y * 0.5 + 0.22
		neon.add_box(Vector3(gw, 2.8, 0.16), Vector3(c.x, 3.2, gz), 0.0, Color(1.0, 0.46, 0.12))
		var bars := maxi(4, int(gw / 1.4))
		for bi in bars:
			var bx := c.x - gw * 0.48 + gw * 0.96 * float(bi) / float(bars - 1)
			met.add_box(Vector3(0.24, 3.1, 0.34), Vector3(bx, 3.2, gz + 0.10), 0.0, Color(0.18, 0.20, 0.24))

	# AC units & brutalist concrete buttress piers
	for i in rng.randi_range(6, 12) if dense else rng.randi_range(3, 7):
		var p_ac := Vector3(c.x + rng.randf_range(-fp.x * 0.38, fp.x * 0.38), rng.randf_range(8.0, h - 8.0), c.z + fp.y * 0.5 + 0.62)
		met.add_box(Vector3(1.35, 0.85, 0.70), p_ac)

	for sx in [-1.0, 1.0]:
		con.add_box(Vector3(1.8, minf(22.0, h * 0.38), 1.6),
			Vector3(c.x + sx * (fp.x * 0.36), minf(11.0, h * 0.19), c.z - fp.y * 0.5 - 0.65))

	# Rooftop industrial plant & crimson aviation beacon
	var roof := h
	for i in rng.randi_range(3, 6):
		var sz := Vector3(rng.randf_range(2.2, 5.2), rng.randf_range(1.2, 2.8), rng.randf_range(2.2, 5.2))
		var p_r := c + Vector3(rng.randf_range(-fp.x * 0.32, fp.x * 0.32), roof + 0.3 + sz.y * 0.5,
			rng.randf_range(-fp.y * 0.32, fp.y * 0.32))
		(con if rng.randf() < 0.4 else met).add_box(sz, p_r)

	var ah := rng.randf_range(9.0, 22.0)
	if _roof_clear_of_corridors(c, roof, ah + 1.0):
		var ap := c + Vector3(rng.randf_range(-fp.x * 0.2, fp.x * 0.2), roof + 0.4, rng.randf_range(-fp.y * 0.2, fp.y * 0.2))
		met.add_cylinder(0.16, ah, 6, ap)
		neon.add_box(Vector3(0.55, 0.55, 0.55), ap + Vector3(0, ah, 0), 0.0, Color(1.0, 0.18, 0.22))
	neon.add_box(Vector3(fp.x + 0.5, 0.16, 0.16), Vector3(c.x, 6.8, c.z + fp.y * 0.5 + 0.28), 0.0, col)

	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if not g.is_empty():
			parts.append({"mesh": null, "arrays": g.build_arrays(), "xf": Transform3D.IDENTITY, "mat": mat})
	return {"parts": parts, "platforms": [], "lights": []}


static func _arrays_0_1(arr: Array) -> Array:
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	if uv.size() != 4:
		return arr
	var lo := Vector2(1e20, 1e20)
	var hi := Vector2(-1e20, -1e20)
	for k in 4:
		lo = Vector2(minf(lo.x, uv[k].x), minf(lo.y, uv[k].y))
		hi = Vector2(maxf(hi.x, uv[k].x), maxf(hi.y, uv[k].y))
	var ds := Vector2(maxf(hi.x - lo.x, 0.001), maxf(hi.y - lo.y, 0.001))
	var nuv := PackedVector2Array()
	for k in 4:
		nuv.append(Vector2((uv[k].x - lo.x) / ds.x, (uv[k].y - lo.y) / ds.y))
	var out := arr.duplicate()
	out[Mesh.ARRAY_TEX_UV] = nuv
	return out


static func _arrays_metric_uv(arr: Array) -> Array:
	var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	if vv.size() != 4:
		return arr
	var n := Vector3.UP
	if nn.size() == 4:
		n = nn[0].normalized()
	var an := n.abs()
	var ua := Vector3.RIGHT
	var va := Vector3.UP
	if an.y >= an.x and an.y >= an.z:
		ua = Vector3.RIGHT
		va = Vector3.BACK
	elif an.x >= an.z:
		ua = Vector3.BACK
		va = Vector3.UP
	else:
		ua = Vector3.RIGHT
		va = Vector3.UP
	var nuv := PackedVector2Array()
	for k in 4:
		nuv.append(Vector2(vv[k].dot(ua), vv[k].dot(va)))
	var out := arr.duplicate()
	out[Mesh.ARRAY_TEX_UV] = nuv
	return out


static func _build_lot(lot: Dictionary, detail: int, mats: Dictionary) -> Dictionary:
	var script = _lower if String(lot["zone"]) == "lower" else _upper
	if script == null:
		return {}
	var res = null
	if script.has_method("build_lot"):
		res = script.call("build_lot", lot, detail, mats)
	if not (res is Dictionary):
		if script.can_instantiate():
			var inst = script.new()
			if inst != null and inst.has_method("build_lot"):
				res = inst.call("build_lot", lot, detail, mats)
	if res is Dictionary:
		var parts = res.get("parts", [])
		if typeof(parts) == TYPE_ARRAY and not parts.is_empty():
			return res
		if int(res.get("tris", 0)) > 0:
			return res
	return {}


static func _append_parts(out: Array, parts: Array, style: int, seed01: float) -> void:
	for p in parts:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var has_arrays := p.get("arrays") is Array and not (p.get("arrays") as Array).is_empty()
		var mm = p.get("mesh", null)
		if not has_arrays and mm == null:
			continue
		var q: Dictionary = p.duplicate()
		var aa: Array = q["arrays"] if has_arrays else []
		if aa.is_empty() and mm is Mesh and (mm as Mesh).get_surface_count() > 0:
			aa = (mm as Mesh).surface_get_arrays(0)
		if not aa.is_empty():
			var vv: PackedVector3Array = aa[Mesh.ARRAY_VERTEX] if (aa.size() > Mesh.ARRAY_VERTEX and aa[Mesh.ARRAY_VERTEX] != null) else PackedVector3Array()
			if vv.size() == 4:
				var uu: PackedVector2Array = aa[Mesh.ARRAY_TEX_UV] if (aa.size() > Mesh.ARRAY_TEX_UV and aa[Mesh.ARRAY_TEX_UV] != null) else PackedVector2Array()
				var wide := false
				if uu.size() == 4:
					var lo := Vector2(1e20, 1e20)
					var hi := Vector2(-1e20, -1e20)
					for k in 4:
						lo = Vector2(minf(lo.x, uu[k].x), minf(lo.y, uu[k].y))
						hi = Vector2(maxf(hi.x, uu[k].x), maxf(hi.y, uu[k].y))
					wide = (hi.x - lo.x) > 1.2 or (hi.y - lo.y) > 1.2
				if wide or String(q.get("mat", "")) == "neon":
					q["arrays"] = _arrays_0_1(aa)
					q["mesh"] = null
					q["mat"] = "billboard_frame"
				elif String(q.get("mat", "")).begins_with("facade"):
					q["arrays"] = _arrays_metric_uv(aa)
					q["mesh"] = null
		q["_style"] = style
		q["_seed"] = seed01
		out.append(q)


static func _roof_clear_of_corridors(c: Vector3, roof_y: float, extra_h: float) -> bool:
	var p := Vector2(c.x, c.z)
	for cor in Lots.CORRIDORS:
		var cy := float(cor["y"])
		if roof_y + extra_h < cy - 8.0 or roof_y > cy + 8.0:
			continue
		var reach := float(cor["half"]) + 24.0
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			if Lots._dist_point_seg(p, pts[i], pts[i + 1]) < reach:
				return false
	return true


static func _billboard_slot_aabb(slot: Dictionary) -> AABB:
	var center: Vector3 = slot.get("center", slot.get("position", Vector3.ZERO))
	var sz: Vector2 = slot.get("size", Vector2(30.0, 15.0))
	var n: Vector3 = (slot.get("normal", Vector3.BACK) as Vector3).normalized()
	var right := Vector3(n.z, 0.0, -n.x)
	var half := Vector3(
		absf(right.x) * sz.x * 0.5 + absf(n.x) * 1.2 + 0.5,
		sz.y * 0.5 + 0.5,
		absf(right.z) * sz.x * 0.5 + absf(n.z) * 1.2 + 0.5
	)
	return AABB(center - half, half * 2.0)


static func _seed01(s: int) -> float:
	return float(s & 0xffff) / 65535.0


static func _part_quadrant(p: Variant, mid_x: float, mid_z: float) -> int:
	if typeof(p) != TYPE_DICTIONARY:
		return 0
	var pd: Dictionary = p
	var arr = pd.get("arrays", [])
	if not (arr is Array) or (arr as Array).size() <= Mesh.ARRAY_VERTEX:
		var mm = pd.get("mesh", null)
		if mm is ArrayMesh and (mm as ArrayMesh).get_surface_count() > 0:
			arr = (mm as ArrayMesh).surface_get_arrays(0)
	if not (arr is Array) or (arr as Array).size() <= Mesh.ARRAY_VERTEX:
		return 0
	var vv = (arr as Array)[Mesh.ARRAY_VERTEX]
	if not (vv is PackedVector3Array) or (vv as PackedVector3Array).is_empty():
		return 0
	var verts: PackedVector3Array = vv
	var xf: Transform3D = pd.get("xf", Transform3D.IDENTITY)
	var v0 := xf * verts[0]
	var vm := xf * verts[verts.size() / 2]
	var mp := 0.5 * (v0 + vm)
	return (1 if mp.x >= mid_x else 0) + (2 if mp.z >= mid_z else 0)


static func _append_upper_occluders(lots: Array, origin_m: Vector3,
		out_verts: PackedVector3Array, out_indices: PackedInt32Array) -> void:
	for lot in lots:
		var style := int(lot.get("style", 0)) % 8
		if style == 3:
			continue
		var h := float(lot.get("height", 0.0))
		if h < 75.0:
			continue
		var prof: Dictionary = lot.get("_profile", {})
		if not bool(prof.get("valid", false)):
			continue
		var slices: Array = prof["slices"]
		if slices.size() < 13:
			continue
		var x0 := -1e20
		var x1 := 1e20
		var z0 := -1e20
		var z1 := 1e20
		var all_ok := true
		for s in range(2, 13):
			var sl: Dictionary = slices[s]
			if not bool(sl["valid"]):
				all_ok = false
				break
			x0 = maxf(x0, float(sl["min_x"]))
			x1 = minf(x1, float(sl["max_x"]))
			z0 = maxf(z0, float(sl["min_z"]))
			z1 = minf(z1, float(sl["max_z"]))
		if not all_ok:
			continue
		x0 += 1.8; x1 -= 1.8
		z0 += 1.8; z1 -= 1.8
		if x1 - x0 < 5.0 or z1 - z0 < 5.0:
			continue
		var y0 := 2.0
		var y1 := h * 0.76
		var bx0 := (x0 - origin_m.x) * Kit.U
		var bx1 := (x1 - origin_m.x) * Kit.U
		var bz0 := (z0 - origin_m.z) * Kit.U
		var bz1 := (z1 - origin_m.z) * Kit.U
		var by0 := (y0 - origin_m.y) * Kit.U
		var by1 := (y1 - origin_m.y) * Kit.U
		var base := out_verts.size()
		out_verts.append(Vector3(bx0, by0, bz0))
		out_verts.append(Vector3(bx1, by0, bz0))
		out_verts.append(Vector3(bx1, by1, bz0))
		out_verts.append(Vector3(bx0, by1, bz0))
		out_verts.append(Vector3(bx0, by0, bz1))
		out_verts.append(Vector3(bx1, by0, bz1))
		out_verts.append(Vector3(bx1, by1, bz1))
		out_verts.append(Vector3(bx0, by1, bz1))
		var qidx: Array[int] = [
			4, 5, 6, 7,
			1, 0, 3, 2,
			5, 1, 2, 6,
			0, 4, 7, 3,
			7, 6, 2, 3,
			0, 1, 5, 4,
		]
		# Emit top/bottom/side quads using exact CW winding matching _Geo.add_quad
		var i := 0
		while i < 24:
			var a := base + qidx[i]
			var b := base + qidx[i + 1]
			var c2 := base + qidx[i + 2]
			var d := base + qidx[i + 3]
			out_indices.append(a); out_indices.append(c2); out_indices.append(b)
			out_indices.append(a); out_indices.append(d); out_indices.append(c2)
			i += 4


static func _add_ground(parts: Array, plan: Dictionary, detail: int, lots: Array, focus_m := Vector3.INF) -> void:
	var rect: Rect2 = plan["rect"]
	var x0 := rect.position.x
	var z0 := rect.position.y
	var x1 := rect.position.x + rect.size.x
	var z1 := rect.position.y + rect.size.y
	parts.append(Merge.quad_part(
		Vector3(x0, 0.0, z0), Vector3(x0, 0.0, z1),
		Vector3(x1, 0.0, z1), Vector3(x1, 0.0, z0), "ground_wet"))
	if z0 >= 2950.0:
		UpperGround.add_upper_ground(parts, plan, detail, lots, focus_m)
		return
	if detail == 1:
		var is_upper := z0 >= 2950.0
		var geos := {}
		var con: Geo = _geo(geos, "concrete")
		var met: Geo = _geo(geos, "metal")
		var neon: Geo = _geo(geos, "neon")
		for lot in lots:
			var c: Vector3 = lot["center"]
			var fp: Vector2 = lot["footprint"]
			con.add_box(Vector3(fp.x + 5.0, 0.30, fp.y + 5.0), Vector3(c.x, 0.15, c.z), 0.0,
				Color(0.55, 0.58, 0.66) if is_upper else Color(0.42, 0.42, 0.45))
		for plaza in plan["plazas"]:
			var pr: Rect2 = plaza
			var pc := pr.get_center()
			con.add_box(Vector3(pr.size.x, 0.14, pr.size.y), Vector3(pc.x, 0.07, pc.y), 0.0,
				Color(0.48, 0.50, 0.58) if is_upper else Color(0.35, 0.36, 0.40))
			if pr.size.x > 16.0 and pr.size.y > 16.0:
				var ring_c := Color(0.16, 0.84, 1.0) if is_upper else Color(1.0, 0.50, 0.16)
				neon.add_box(Vector3(pr.size.x * 0.72, 0.08, 0.18), Vector3(pc.x, 0.16, pc.y + pr.size.y * 0.36), 0.0, ring_c)
				if not is_upper:
					# V4 Subterranean furnace exhaust grate in lower-city plazas!
					met.add_box(Vector3(4.8, 0.18, 3.2), Vector3(pc.x, 0.16, pc.y), 0.0, Color(0.20, 0.22, 0.26))
					neon.add_box(Vector3(3.8, 0.12, 2.2), Vector3(pc.x, 0.20, pc.y), 0.0, Color(1.0, 0.48, 0.14))
		for k in geos:
			var gk: Geo = geos[k]
			if not gk.is_empty():
				parts.append({"mesh": gk.build(), "xf": Transform3D.IDENTITY, "mat": k})
		_street_props(parts, plan, detail)


static func _street_props(parts: Array, plan: Dictionary, _detail: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan["seed"]) ^ 0x51ed270b
	var rect: Rect2 = plan["rect"]
	var is_upper := rect.position.y >= 2950.0
	var lamp_col := Color(0.18, 0.86, 1.0) if is_upper else Color(1.0, 0.58, 0.22)
	for i in 5:
		var x := rect.position.x + rng.randf_range(18.0, rect.size.x - 18.0)
		var z := rect.position.y + (9.0 if i % 2 == 0 else rect.size.y - 9.0)
		parts.append({"mesh": Kit.cylinder(0.14, 7.6, 6, Transform3D(Basis(), Vector3(x, 0.0, z))),
			"xf": Transform3D.IDENTITY, "mat": "metal"})
		parts.append({"mesh": Kit.tint(Kit.box(Vector3(0.65, 0.18, 0.65),
			Transform3D(Basis(), Vector3(x, 7.7, z))), lamp_col),
			"xf": Transform3D.IDENTITY, "mat": "neon"})
	for i in mini(2, plan["plazas"].size()):
		var pr: Rect2 = plan["plazas"][i]
		var p := pr.get_center()
		if pr.size.x < 8.0 or pr.size.y < 8.0:
			continue
		var kp := Vector3(p.x, 0.0, p.y)
		parts.append(Merge.box_part(Vector3(3.4, 3.0, 2.6),
			Transform3D(Basis(), kp + Vector3(0, 1.5, 0)), "metal"))
		parts.append({"mesh": Kit.tint(Kit.box(Vector3(2.8, 0.20, 0.16),
			Transform3D(Basis(), kp + Vector3(0, 2.7, 1.38))), lamp_col),
			"xf": Transform3D.IDENTITY, "mat": "neon"})
