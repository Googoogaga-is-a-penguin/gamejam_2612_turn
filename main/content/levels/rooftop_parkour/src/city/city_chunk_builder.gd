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
static var _hero2_cache := {}
static var _hero2_order: Array = []
static var _hero_ms := 0.0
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
	var t_plan0 := Time.get_ticks_usec()
	var plan := Lots.plan_chunk(cx, cz, detail)
	var t_plan1 := Time.get_ticks_usec()
	if not plan.get("keep", false):
		return {"mesh": null, "tris": 0, "lots": 0, "keep": false}
	var parts: Array = []
	var platforms: Array = []
	var lights: Array = []
	var billboards: Array = []
	var lots: Array = plan["lots"]
	var hero_built := 0
	if detail == 0:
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
			var ld := detail
			var hero := detail == 1 and _is_hero_lot(lot)
			var hlevel := 1
			if hero and String(lot["zone"]) == "upper" and _is_hero2_lot(lot) \
					and hero2_count < 2 and _hero2_cache.size() < 24:
				hlevel = 2
			var near_target_cor := String(lot["zone"]) == "upper" and UpperCorridorDetail.is_near_target_trajectory(Vector2(c.x, c.z))
			if detail == 1:
				var dist := Vector2(c.x - focus_m.x, c.z - focus_m.z).length()
				var max_heroes := 7 if near_target_cor else 4
				var max_h_dist := 310.0 if near_target_cor else 260.0
				var max_det := 9 if near_target_cor else 6
				if hero:
					if hero_count >= max_heroes or dist > max_h_dist:
						ld = 0
				elif detailed >= max_det or detail_tris >= 160000 or dist > (275.0 if near_target_cor else 235.0):
					ld = 0
			var res := {}
			if ld == 0:
				if _arch_allowed(lot, 0):
					res = _build_lot(lot, 0, mats)
				if res.is_empty():
					res = _cheap_far_lot(lot)
			elif ld == 1 and hero:
				var t_hero := Time.get_ticks_usec()
				res = _hero2_detail(lot, mats) if hlevel == 2 else _hero_detail(lot, mats)
				if not res.is_empty():
					hero_count += 1
					hero_built += 1
					if hlevel == 2:
						hero2_count += 1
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
				var cap := 26000 if hlevel == 2 else (22000 if hero else 28000)
				if lt > cap or detail_tris + lt > (122000 if near_target_cor else 96000):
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
			if detail == 1:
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
	if detail == 1:
		for off in [Vector2i(1, 0), Vector2i(0, 1)]:
			var oo: Vector2i = off
			var nx: int = cx + oo.x
			var nz: int = cz + oo.y
			if not Lots.is_active(nx, nz):
				continue
			var np := Lots.plan_chunk(nx, nz, 0)
			for nl in np["lots"]:
				neighbors.append({"lot": nl, "cx": nx, "cz": nz})
	var br := Connectors.build(lots, detail, neighbors, focus_m)
	for p in br:
		parts.append(p)
	var cdet := UpperCorridorDetail.build_chunk_corridor_details(plan, lots, detail, focus_m)
	for cp in cdet.get("parts", []):
		parts.append(cp)
	var bridge_recs: Array = []
	if detail == 1:
		bridge_recs.append_array(Connectors.last_records)
		bridge_recs.append_array(cdet.get("bridge_records", []))
		for cbb in cdet.get("billboards", []):
			if typeof(cbb) == TYPE_DICTIONARY:
				billboards.append(cbb)
	_add_ground(parts, plan, detail, lots, focus_m)
	# Media layer runs on both detail==1 (full billboards + wrap screens + flowing neon)
	# and detail==0 (lightweight single-quad mega-ads + comet spines for seamless mid-ground).
	var media := CityMedia.build_chunk(plan, lots, detail, focus_m, bridge_recs)
	var t_ground := Time.get_ticks_usec()
	var merged := {}
	if detail == 1:
		merged = Merge.merge_groups(parts, plan["origin"], material, 0, _seed01(int(plan["seed"])))
	else:
		merged = Merge.merge(parts, plan["origin"], material, 0, _seed01(int(plan["seed"])))
	var t_merge := Time.get_ticks_usec()
	var cdet_br_n := (cdet.get("bridge_records", []) as Array).size()
	return {
		"mesh": merged["mesh"], "tris": merged["tris"], "lots": lots.size(),
		"bridges": br.size() + cdet_br_n, "bridge_count": Connectors.last_actual + cdet_br_n,
		"platforms": platforms, "lights": lights, "billboards": billboards,
		"keep": true, "detail": detail, "cx": cx, "cz": cz,
		"seed": plan["seed"], "hero_built": hero_built, "hero_ms": _hero_ms,
		"t_plan_ms": float(t_plan1 - t_plan0) / 1000.0,
		"t_parts_ms": float(t_parts1 - t_plan1) / 1000.0,
		"t_conn_ms": float(t_ground - t_parts1) / 1000.0,
		"t_merge_ms": float(t_merge - t_ground) / 1000.0, "surfaces": int(merged.get("surfaces", 1)),
		"parts": parts.size(), "verts": merged.get("verts", 0),
		"media_mesh": media.get("mesh", null), "media_panels": int(media.get("panels", 0)),
		"media_tris": int(media.get("tris", 0)),
	}


static func _far_lod_parts(parts: Array, lots: Array) -> void:
	# Batched mid-range (180..620 m) silhouettes matching V5 Upper City sculptural
	# skyscrapers and V4 Lower City industrial furnace bastions!
	var geos := {}
	var upper_neons := [
		Color(0.14, 0.86, 1.00), Color(1.00, 0.24, 0.66),
		Color(1.00, 0.76, 0.34), Color(0.16, 0.94, 0.76),
	]
	for lot in lots:
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var seed_i := int(lot["seed"])
		var raw_st := int(lot["style"])
		var zone := String(lot.get("zone", "lower"))
		var sa := clampf(0.03 + 0.94 * _seed01(seed_i), 0.03, 0.97)
		var wcol := Color(1.0, 1.0, 1.0, sa)
		var uvo := Vector2(float(seed_i & 255) * 0.7, float((seed_i >> 8) & 255) * 0.5)

		if zone == "upper":
			var st := raw_st % 8
			if st == 7:
				var pool := [0, 1, 3, 4, 5, 7, 0, 7]
				st = pool[posmod(seed_i, pool.size())]
			elif st == 1 and (seed_i % 3 == 0):
				st = 0
			var g_gl: Geo = _geo(geos, "facade_glass")
			var g_mt: Geo = _geo(geos, "metal")
			var g_nn: Geo = _geo(geos, "neon")
			var ncol_raw: Color = upper_neons[posmod(seed_i, upper_neons.size())]
			var ncol := Color(ncol_raw.r, ncol_raw.g, ncol_raw.b, sa)
			var ph := minf(clampf(h * 0.08, 4.0, 22.0), h * 0.22)
			_geo(geos, "facade_a").add_box(Vector3(fp.x * 0.96, ph, fp.y * 0.96), c + Vector3(0, ph * 0.5, 0), 0.0, wcol, 1.0, uvo)

			if st == 0: # Helical Twist (5 rotated stacked glass tiers!)
				var span := minf(fp.x, fp.y) * 0.68
				var tdir := 1.0 if (seed_i & 1) == 0 else -1.0
				var segs := 5
				var sh := (h - ph) / float(segs)
				for s in segs:
					var t0 := float(s) / float(segs)
					var sc := lerpf(1.0, 0.74, t0)
					var yaw := t0 * deg_to_rad(75.0) * tdir
					var y_mid := ph + (float(s) + 0.5) * sh
					g_gl.add_box(Vector3(span * sc, sh - 0.3, span * sc * 0.88), c + Vector3(0, y_mid, 0), yaw, wcol, 1.0, uvo)
					if s == 2 or s == 4:
						g_nn.add_box(Vector3(span * sc + 0.6, 0.55, span * sc * 0.88 + 0.6), c + Vector3(0, ph + float(s + 1) * sh, 0), yaw, ncol)
				if h >= 170.0:
					g_mt.add_cylinder(0.45, 20.5, 6, c + Vector3(0, h, 0))
			elif st == 1: # Parabolic Sail (4 asymmetric tapering tiers + arch rib + mast)
				var bdir := 1.0 if (seed_i & 2) == 0 else -1.0
				var segs2 := 4
				var sh2 := (h - ph) / float(segs2)
				for s in segs2:
					var t1 := float(s + 1) / float(segs2)
					var sc2 := lerpf(0.92, 0.42, t1)
					var sx_off := -bdir * fp.x * 0.10 * t1
					g_gl.add_box(Vector3(fp.x * sc2, sh2, fp.y * sc2 * 0.82), c + Vector3(sx_off, ph + (float(s) + 0.5) * sh2, 0), 0.0, wcol, 1.0, uvo)
				var mast_ext := 16.0 if h >= 170.0 else 0.0
				g_mt.add_box(Vector3(1.1, h - ph + mast_ext, 1.4), c + Vector3(bdir * fp.x * 0.24, ph + (h - ph + mast_ext) * 0.5, 0))
				g_nn.add_box(Vector3(0.55, h - ph + minf(mast_ext, 14.0), 0.55), c + Vector3(bdir * (fp.x * 0.24 + 0.6), ph + (h - ph + minf(mast_ext, 14.0)) * 0.5, 0), 0.0, ncol)
			elif st == 3: # Twin Skybridge + Sky-Club Pod
				var sw := fp.x * 0.36
				var sd := fp.y * 0.72
				var off := fp.x * 0.27
				g_gl.add_box(Vector3(sw, h - ph, sd), c + Vector3(-off, ph + (h - ph) * 0.5, 0), 0.0, wcol, 1.0, uvo)
				g_gl.add_box(Vector3(sw * 0.94, (h * 0.88) - ph, sd * 0.94), c + Vector3(off, ph + (h * 0.88 - ph) * 0.5, 0), 0.0, wcol, 1.0, uvo)
				var by := h * 0.62
				g_gl.add_box(Vector3(off * 2.0, 5.2, sd * 0.38), c + Vector3(0, by, 0), 0.0, wcol, 1.0, uvo)
				g_nn.add_cylinder(minf(off * 0.55, 7.5), 1.2, 12, c + Vector3(0, by - 3.0, 0), ncol)
			elif st == 5: # Bio-Garden Cylinder (3 drum segments + glowing emerald-cyan atrium rings!)
				var rad := minf(fp.x, fp.y) * 0.43
				var bio_c := Color(0.14, 0.95, 0.78, sa)
				var dh := (h - ph - 14.0) / 3.0
				for s in 3:
					var y0 := ph + float(s) * (dh + 6.0)
					g_gl.add_cylinder(rad, dh, 14, c + Vector3(0, y0, 0), wcol)
					if s < 2:
						g_nn.add_cylinder(rad * 0.82, 5.8, 12, c + Vector3(0, y0 + dh, 0), bio_c)
						g_mt.add_cylinder(rad * 1.04, 0.7, 14, c + Vector3(0, y0 + dh, 0))
			elif st == 4 or st == 7: # Crystal Shard / Supertall Portal
				var tiers3 := 3
				var sh3 := (h - ph) / float(tiers3)
				for s in tiers3:
					var sc3 := lerpf(0.84, 0.48, float(s) / float(tiers3))
					var yaw3 := PI * 0.25 if (st == 4 and s == 1) else 0.0
					g_gl.add_box(Vector3(fp.x * sc3, sh3, fp.y * sc3), c + Vector3(0, ph + (float(s) + 0.5) * sh3, 0), yaw3, wcol, 1.0, uvo)
					g_nn.add_box(Vector3(fp.x * sc3 + 0.6, 0.65, fp.y * sc3 + 0.6), c + Vector3(0, ph + float(s + 1) * sh3 - 0.5, 0), yaw3, ncol)
				if h >= 170.0:
					g_mt.add_cylinder(0.55, 20.5, 6, c + Vector3(0, h, 0))
					g_nn.add_box(Vector3(0.9, 0.9, 0.9), c + Vector3(0, h + 20.5, 0), 0.0, Color(1.0, 0.2, 0.28))
			else: # Setback Terrace / Galleria Tower
				var h1 := (h - ph) * 0.56
				var h2 := (h - ph) - h1
				g_gl.add_box(Vector3(fp.x * 0.86, h1, fp.y * 0.86), c + Vector3(0, ph + h1 * 0.5, 0), 0.0, wcol, 1.0, uvo)
				g_gl.add_box(Vector3(fp.x * 0.62, h2, fp.y * 0.62), c + Vector3(0, ph + h1 + h2 * 0.5, 0), 0.0, wcol, 1.0, uvo)
				g_nn.add_box(Vector3(fp.x * 0.88, 0.6, fp.y * 0.88), c + Vector3(0, ph + h1, 0), 0.0, ncol)
				g_nn.add_box(Vector3(fp.x * 0.64, 0.6, fp.y * 0.64), c + Vector3(0, h - 0.6, 0), 0.0, Color(1.0, 0.78, 0.36, sa))
		else:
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


static func _is_hero2_lot(lot: Dictionary) -> bool:
	var c: Vector3 = lot["center"]
	if String(lot.get("zone", "lower")) != "upper":
		return false
	if c.z >= 3000.0 and c.z <= 3320.0 and absf(c.x) < 820.0:
		return true
	var p := Vector2(c.x, c.z)
	for idx in [0, 1, 2, 3, 4]:
		if idx >= Lots.CORRIDORS.size():
			continue
		var pts: Array = Lots.CORRIDORS[idx]["pts"]
		for i in pts.size() - 1:
			if Lots._dist_point_seg(p, pts[i], pts[i + 1]) < 165.0:
				return true
	return false


static func _hero_key(lot: Dictionary) -> String:
	var fp: Vector2 = lot["footprint"]
	return "%s|%d|%d|%d|%d|%d" % [
		String(lot["zone"]), int(lot["seed"]), int(lot["style"]),
		int(round(fp.x)), int(round(fp.y)), int(round(float(lot["height"])))]


static func _hero_detail(lot: Dictionary, mats: Dictionary) -> Dictionary:
	var key := _hero_key(lot)
	if _hero_cache.has(key):
		return _hero_cache[key]
	var t0 := Time.get_ticks_usec()
	var res := _build_lot(lot, 1, mats)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if res.is_empty():
		return {}
	_hero_cache[key] = res
	_hero_order.append(key)
	while _hero_order.size() > 72:
		var old = _hero_order.pop_front()
		_hero_cache.erase(old)
	print("[city] hero detail %s cached: %.1f ms, %d tris (cache %d)" % [
		String(lot["zone"]), ms, _res_tris(res), _hero_cache.size()])
	return res


static func _hero2_detail(lot: Dictionary, mats: Dictionary) -> Dictionary:
	var key := _hero_key(lot) + "|h2"
	if _hero2_cache.has(key):
		return _hero2_cache[key]
	var t0 := Time.get_ticks_usec()
	var res := _build_lot(lot, 2, mats)
	if res.is_empty():
		res = _build_lot(lot, 1, mats)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if res.is_empty():
		return {}
	_hero2_cache[key] = res
	_hero2_order.append(key)
	while _hero2_order.size() > 24:
		var old = _hero2_order.pop_front()
		_hero2_cache.erase(old)
	print("[city] hero2 detail %s cached: %.1f ms, %d tris (cache %d)" % [
		String(lot["zone"]), ms, _res_tris(res), _hero2_cache.size()])
	return res


static func _arch_allowed(lot: Dictionary, detail: int) -> bool:
	var zone := String(lot.get("zone", "lower"))
	var script = _lower if zone == "lower" else _upper
	if script == null:
		return false
	var st: Dictionary = _gov[zone]
	if int(st["cool"]) > Time.get_ticks_msec():
		return false
	if detail == 1:
		return float(st["d1_ms"]) <= 80.0 and float(st["d1_tris"]) <= 25000.0
	return float(st["d0_ms"]) <= 2.5 and float(st["d0_tris"]) <= 1200.0


static func _record_arch(lot: Dictionary, detail: int, ms: float, tris: int) -> void:
	var zone := String(lot.get("zone", "lower"))
	var st: Dictionary = _gov[zone]
	var mk := "d1_ms" if detail == 1 else "d0_ms"
	var tk := "d1_tris" if detail == 1 else "d0_tris"
	st[mk] = lerpf(float(st[mk]), ms, 0.4)
	st[tk] = lerpf(float(st[tk]), float(tris), 0.4)
	var over := (detail == 1 and (ms > 150.0 or tris > 42000)) or (detail == 0 and (ms > 10.0 or tris > 4000))
	if over:
		st["cool"] = Time.get_ticks_msec() + 120000
		if not bool(st["warned"]):
			st["warned"] = true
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
		for d in [1, 0]:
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
				parts_u.append({"mesh": gu.build(), "xf": Transform3D.IDENTITY, "mat": mat_u})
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
			parts.append({"mesh": g.build(), "xf": Transform3D.IDENTITY, "mat": mat})
	return {"parts": parts, "platforms": [], "lights": []}


static func _quad_0_1(mesh: Mesh) -> ArrayMesh:
	var arr: Array = mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	if uv.size() != 4:
		return mesh as ArrayMesh
	var lo := Vector2(1e20, 1e20)
	var hi := Vector2(-1e20, -1e20)
	for k in 4:
		lo = Vector2(minf(lo.x, uv[k].x), minf(lo.y, uv[k].y))
		hi = Vector2(maxf(hi.x, uv[k].x), maxf(hi.y, uv[k].y))
	var ds := Vector2(maxf(hi.x - lo.x, 0.001), maxf(hi.y - lo.y, 0.001))
	var nuv := PackedVector2Array()
	for k in 4:
		nuv.append(Vector2((uv[k].x - lo.x) / ds.x, (uv[k].y - lo.y) / ds.y))
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = arr[Mesh.ARRAY_VERTEX]
	out[Mesh.ARRAY_NORMAL] = arr[Mesh.ARRAY_NORMAL]
	out[Mesh.ARRAY_TEX_UV] = nuv
	out[Mesh.ARRAY_INDEX] = arr[Mesh.ARRAY_INDEX]
	if arr[Mesh.ARRAY_COLOR] != null:
		out[Mesh.ARRAY_COLOR] = arr[Mesh.ARRAY_COLOR]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return am


static func _quad_metric_uv(mesh: Mesh) -> ArrayMesh:
	var arr: Array = mesh.surface_get_arrays(0)
	var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	if vv.size() != 4:
		return mesh as ArrayMesh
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
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = vv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_TEX_UV] = nuv
	out[Mesh.ARRAY_INDEX] = arr[Mesh.ARRAY_INDEX]
	if arr[Mesh.ARRAY_COLOR] != null:
		out[Mesh.ARRAY_COLOR] = arr[Mesh.ARRAY_COLOR]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return am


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
		if p.get("mesh") == null:
			continue
		var q: Dictionary = p.duplicate()
		var mm = q.get("mesh")
		if mm is Mesh and (mm as Mesh).get_surface_count() > 0:
			var aa: Array = (mm as Mesh).surface_get_arrays(0)
			if aa.is_empty():
				q["_style"] = style
				q["_seed"] = seed01
				out.append(q)
				continue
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
					q["mesh"] = _quad_0_1(mm)
					q["mat"] = "billboard_frame"
				elif String(q.get("mat", "")).begins_with("facade"):
					q["mesh"] = _quad_metric_uv(mm)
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
