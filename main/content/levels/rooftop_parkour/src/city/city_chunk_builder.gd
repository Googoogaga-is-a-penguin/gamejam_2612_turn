extends RefCounted
## Builds one 250 m chunk: plan lots -> archetype parts -> skybridges ->
## ground / plinths / street furniture -> one merged ArrayMesh.
##
## Detail 1 chunks use the full archetype pass.  Detail 0 chunks use the same
## deterministic lots with detail=0 so silhouettes line up exactly, plus simple
## ground and one-line bridges.

const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Connectors = preload("res://rooftop_parkour/src/city/city_connectors.gd")
const Fallback = preload("res://rooftop_parkour/src/city/city_fallback_archetypes.gd")
const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const CityMedia = preload("res://rooftop_parkour/src/city/city_media.gd")

const LOWER_PATH := "res://rooftop_parkour/src/city/lower/lower_archetypes.gd"
const UPPER_PATH := "res://rooftop_parkour/src/city/upper/upper_archetypes.gd"

static var _lower = null
static var _upper = null
static var _loaded := false
static var _lower_ok := false
static var _upper_ok := false
# Adaptive performance governor.  Lower/upper archetypes are authored per
# building; until they meet the per-building budget the streamer must not let
# one heavy building stall a chunk.  These EMAs are measured from real calls.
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
		# Far LOD always uses the cheap batched shell: archetype far passes are
		# not worth 10–100 ms/chunk and the silhouette is identical.
		_far_lod_parts(parts, lots)
	else:
		# Hard budget guard.  Archetypes are authored per building; a chunk can
		# hold 10–18 lots, so only the nearest few receive the full detail pass.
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
					and hero2_count < 1 and _hero2_cache.size() < 10:
				hlevel = 2
			if detail == 1:
				var dist := Vector2(c.x - focus_m.x, c.z - focus_m.z).length()
				if hero:
					if hero_count >= 1:
						ld = 0
				elif detailed >= 4 or detail_tris >= 150000 or dist > 190.0:
					ld = 0
			var res := {}
			if ld == 0:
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
				var cap := 22000 if hlevel == 2 else (18000 if hero else 28000)
				if lt > cap:
					# A single building cannot eat the whole chunk budget.
					res = _cheap_far_lot(lot)
					lt = _res_tris(res)
					ld = 0
				elif detail_tris + lt > 75000:
					res = _cheap_far_lot(lot)
					lt = _res_tris(res)
					ld = 0
			if ld == 0:
				if lt > 4000 or far_tris + lt > 12000:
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
				for b in res.get("billboards", []):
					if typeof(b) == TYPE_DICTIONARY:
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
	_add_ground(parts, plan, detail, lots)
	var media := {"mesh": null, "panels": 0, "tris": 0}
	if detail == 1:
		media = CityMedia.build_chunk(plan, lots, detail, focus_m, Connectors.last_records)
	var t_ground := Time.get_ticks_usec()
	var merged := {}
	if detail == 1:
		merged = Merge.merge_groups(parts, plan["origin"], material, 0, _seed01(int(plan["seed"])))
	else:
		merged = Merge.merge(parts, plan["origin"], material, 0, _seed01(int(plan["seed"])))
	var t_merge := Time.get_ticks_usec()
	return {
		"mesh": merged["mesh"], "tris": merged["tris"], "lots": lots.size(),
		"bridges": br.size(), "bridge_count": Connectors.last_actual, "platforms": platforms, "lights": lights, "billboards": billboards,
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
	# Cheap silhouette when no archetype module is installed: two stacked
	# boxes + a roof cap, batched per material (2–4 meshes for the chunk).
	var geos := {}
	for lot in lots:
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var style := int(lot["style"])
		var lower_h := h * (0.62 if style % 2 == 0 else 0.78)
		var upper_h := h - lower_h
		var mat := "facade_glass" if (style == 1 or style == 7) else ("facade_b" if style >= 3 else "facade_a")
		var g: Geo = _geo(geos, mat)
		var uvo := Vector2(float(int(lot["seed"]) & 255) * 0.7, float((int(lot["seed"]) >> 8) & 255) * 0.5)
		g.add_box(Vector3(fp.x, lower_h, fp.y), c + Vector3(0, lower_h * 0.5, 0), 0.0, Color.WHITE, 1.0, uvo)
		var cap_w := fp.x
		var cap_d := fp.y
		var cap_h := lower_h
		if style == 3:
			g.add_box(Vector3(fp.x * 0.45, h * 0.66, fp.y * 0.55),
				c + Vector3(fp.x * 0.28, h * 0.33, -fp.y * 0.2), 0.0, Color.WHITE, 1.0, uvo)
		elif style == 4:
			g.add_box(Vector3(fp.x * 0.30, h * 0.86, fp.y * 0.38),
				c + Vector3(fp.x * 0.26, h * 0.43, fp.y * 0.16), 0.0, Color.WHITE, 1.0, uvo)
		elif style == 5:
			g.add_box(Vector3(fp.x * 0.46, h * 0.90, fp.y * 0.26),
				c + Vector3(-fp.x * 0.18, h * 0.45, -fp.y * 0.28), 0.0, Color.WHITE, 1.0, uvo)
		elif style == 6:
			g.add_cylinder(minf(fp.x, fp.y) * 0.28, h * 0.9, 12,
				c + Vector3(fp.x * 0.14, lower_h * 0.2, fp.y * 0.12))
		elif style == 2:
			cap_h = h
			for sx in [-1.0, 1.0]:
				_geo(geos, "metal").add_box(Vector3(0.5, h - 2.0, 0.5),
					c + Vector3(sx * fp.x * 0.5, h * 0.5, fp.y * 0.5))
		else:
			if upper_h > 2.0:
				var up_fp := Vector2(fp.x * 0.84, fp.y * 0.84)
				g.add_box(Vector3(up_fp.x, upper_h, up_fp.y),
					c + Vector3(0, lower_h + upper_h * 0.5, 0), 0.0, Color.WHITE, 1.0, uvo)
				cap_w = up_fp.x
				cap_d = up_fp.y
				cap_h = h
		_geo(geos, "roof").add_box(Vector3(cap_w * 0.9, 0.6, cap_d * 0.9), c + Vector3(0, cap_h + 0.3, 0))
		if style >= 5 and h > 130.0 and (int(lot["seed"]) & 3) == 0:
			_geo(geos, "neon").add_box(Vector3(0.35, 0.5, fp.y * 0.32),
				c + Vector3(fp.x * 0.5 + 0.15, h * 0.72, 0), 0.0, Color(0.35, 0.62, 0.58))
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
	# A/B/C route block
	if c.z > 1550.0 and c.z < 2100.0 and absf(c.x) < 300.0:
		return true
	# upper-city main traffic loop (the player rides this at ~64 m)
	var p := Vector2(c.x, c.z)
	var pts: Array = Lots.CORRIDORS[1]["pts"]
	for i in pts.size() - 1:
		if Lots._dist_point_seg(p, pts[i], pts[i + 1]) < 175.0:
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
	while _hero_order.size() > 64:
		var old = _hero_order.pop_front()
		_hero_cache.erase(old)
	var tris := _res_tris(res)
	print("[city] hero detail %s cached: %.1f ms, %d tris (cache %d)" % [
		String(lot["zone"]), ms, tris, _hero_cache.size()])
	return res


static func _is_hero2_lot(lot: Dictionary) -> bool:
	var c: Vector3 = lot["center"]
	if String(lot.get("zone", "lower")) != "upper":
		return false
	var p := Vector2(c.x, c.z)
	var pts: Array = Lots.CORRIDORS[1]["pts"]
	for i in pts.size() - 1:
		if Lots._dist_point_seg(p, pts[i], pts[i + 1]) < 150.0:
			return true
	return false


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
	while _hero2_order.size() > 12:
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
	return float(st["d0_ms"]) <= 1.0 and float(st["d0_tris"]) <= 700.0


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
	# Pay one representative build during level load instead of hitching the
	# first time the player approaches a building.  The governor then decides
	# whether archetypes stay in the streaming path.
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
	# City-core applied facade depth for the closest hero buildings: floor
	# ledges, vertical ribs, AC boxes, drain pipes and balconies.  This keeps
	# near facades from reading as a flat window grid even when an archetype
	# is minimal.
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var geos := {}
	var con: Geo = _geo(geos, "concrete")
	var met: Geo = _geo(geos, "metal")
	var neon: Geo = _geo(geos, "neon")
	var col: Color = [Color(0.95, 0.68, 0.34), Color(0.22, 0.68, 0.64), Color(0.62, 0.20, 0.38), Color(0.92, 0.84, 0.70)][rng.randi() % 4]
	# floor ledges on the two most visible faces
	var y := 10.0
	while y < h - 8.0:
		con.add_box(Vector3(fp.x + 1.2, 0.30, 0.80), Vector3(c.x, y, c.z + fp.y * 0.5 + 0.35))
		con.add_box(Vector3(0.80, 0.30, fp.y + 1.2), Vector3(c.x + fp.x * 0.5 + 0.35, y, c.z))
		y += rng.randf_range(3.6, 5.2) if dense else rng.randf_range(7.0, 13.0)
	# vertical ribs / mullions
	var nx := maxi(2, int(fp.x / 5.0))
	for i in nx:
		var x := c.x - fp.x * 0.5 + (float(i) + 0.5) * fp.x / float(nx)
		met.add_box(Vector3(0.26, h - 4.0, 0.30), Vector3(x, (h - 4.0) * 0.5 + 2.0, c.z + fp.y * 0.5 + 0.10))
	var nz := maxi(2, int(fp.y / (3.0 if dense else 5.0)))
	for i in nz:
		var z := c.z - fp.y * 0.5 + (float(i) + 0.5) * fp.y / float(nz)
		met.add_box(Vector3(0.30, h - 4.0, 0.26), Vector3(c.x + fp.x * 0.5 + 0.10, (h - 4.0) * 0.5 + 2.0, z))
		if dense:
			met.add_box(Vector3(0.26, h - 4.0, 0.30), Vector3(c.x - fp.x * 0.5 - 0.10, (h - 4.0) * 0.5 + 2.0, z))
	# AC units and drain pipes
	for i in rng.randi_range(10, 20) if dense else rng.randi_range(4, 9):
		var face := rng.randi() % 2
		if face == 0:
			var p := Vector3(c.x + rng.randf_range(-fp.x * 0.38, fp.x * 0.38), rng.randf_range(8.0, h - 8.0), c.z + fp.y * 0.5 + 0.65)
			met.add_box(Vector3(1.35, 0.85, 0.70), p)
			met.add_box(Vector3(0.10, 0.55, 0.10), p + Vector3(0.5, -0.65, -0.2))
		else:
			var p2 := Vector3(c.x + fp.x * 0.5 + 0.65, rng.randf_range(8.0, h - 8.0), c.z + rng.randf_range(-fp.y * 0.38, fp.y * 0.38))
			met.add_box(Vector3(0.70, 0.85, 1.35), p2)
	var pipes := rng.randi_range(1, 3)
	for i in pipes:
		var z := c.z + rng.randf_range(-fp.y * 0.42, fp.y * 0.42)
		var p := Vector3(c.x + fp.x * 0.5 + 0.55, 1.0, z)
		met.add_cylinder(rng.randf_range(0.14, 0.26), h - 2.0, 8, p)
	# a few balconies
	for i in rng.randi_range(8, 16) if dense else rng.randi_range(2, 5):
		var yy := rng.randf_range(10.0, maxf(12.0, h - 10.0))
		var bw := minf(fp.x * 0.26, 4.5)
		var p := Vector3(c.x + rng.randf_range(-fp.x * 0.25, fp.x * 0.25), yy, c.z + fp.y * 0.5 + 0.55)
		con.add_box(Vector3(bw, 0.20, 1.20), p)
		met.add_box(Vector3(bw, 0.95, 0.10), p + Vector3(0, 0.48, 0.60))
	# rooftop plant: HVAC, cooling towers, solar array, antenna, access box,
	# railings and low-saturation maintenance lights (visible from traffic loop)
	var roof := h
	var con2: Geo = _geo(geos, "concrete")
	var met2: Geo = _geo(geos, "metal")
	for i in rng.randi_range(6, 11) if dense else rng.randi_range(3, 6):
		var sz := Vector3(rng.randf_range(2.0, 5.5), rng.randf_range(1.0, 2.6), rng.randf_range(2.0, 5.5))
		var p := c + Vector3(rng.randf_range(-fp.x * 0.34, fp.x * 0.34), roof + 0.3 + sz.y * 0.5,
			rng.randf_range(-fp.y * 0.34, fp.y * 0.34))
		(con2 if rng.randf() < 0.35 else met2).add_box(sz, p)
	for i in rng.randi_range(1, 3):
		var rr := rng.randf_range(1.4, 3.0)
		var ch := rng.randf_range(3.0, 6.5)
		var p2 := c + Vector3(rng.randf_range(-fp.x * 0.28, fp.x * 0.28), roof + 0.3,
			rng.randf_range(-fp.y * 0.28, fp.y * 0.28))
		met2.add_cylinder(rr, ch, 12, p2)
		met2.add_cylinder(rr * 1.08, 0.5, 12, p2 + Vector3(0, ch, 0))
	for i in rng.randi_range(2, 4):
		var p3 := c + Vector3(rng.randf_range(-fp.x * 0.32, fp.x * 0.32), roof + 0.55,
			rng.randf_range(-fp.y * 0.32, fp.y * 0.32))
		met2.add_box(Vector3(rng.randf_range(3.0, 6.0), 0.18, rng.randf_range(2.0, 3.5)),
			p3, rng.randf_range(-0.4, 0.4), Color(0.42, 0.46, 0.52))
	var ah := rng.randf_range(8.0, 26.0)
	var ap := c + Vector3(rng.randf_range(-fp.x * 0.2, fp.x * 0.2), roof + 0.4,
		rng.randf_range(-fp.y * 0.2, fp.y * 0.2))
	met2.add_cylinder(0.12, ah, 6, ap)
	neon.add_box(Vector3(0.4, 0.4, 0.4), ap + Vector3(0, ah, 0), 0.0, Color(0.85, 0.30, 0.18))
	con2.add_box(Vector3(rng.randf_range(3.5, 5.5), 2.8, rng.randf_range(3.0, 4.5)),
		c + Vector3(fp.x * 0.26, roof + 1.4, -fp.y * 0.28))
	# parapet rail
	for side in 2:
		var off := fp.y * 0.5 if side == 0 else -fp.y * 0.5
		met2.add_box(Vector3(fp.x + 0.4, 0.10, 0.10), c + Vector3(0, roof + 1.25, off))
		met2.add_box(Vector3(0.10, 0.10, fp.y + 0.4), c + Vector3(fp.x * 0.5 if side == 0 else -fp.x * 0.5, roof + 1.25, 0))
	# low-saturation roof maintenance light pools
	for i in rng.randi_range(1, 3):
		var tint2: Color = [Color(0.60, 0.48, 0.32), Color(0.28, 0.50, 0.48), Color(0.52, 0.30, 0.38)][rng.randi() % 3]
		neon.add_box(Vector3(rng.randf_range(1.2, 2.4), 0.05, rng.randf_range(1.2, 2.4)),
			c + Vector3(rng.randf_range(-fp.x * 0.3, fp.x * 0.3), roof + 0.12,
				rng.randf_range(-fp.y * 0.3, fp.y * 0.3)), 0.0, tint2)
	# thin neon seam every few floors
	var ny := rng.randi_range(1, 3)
	for i in ny:
		var yy2 := rng.randf_range(14.0, maxf(15.0, h - 10.0))
		neon.add_box(Vector3(fp.x + 1.4, 0.10, 0.10), Vector3(c.x, yy2, c.z + fp.y * 0.5 + 0.42), 0.0, col)
	# vertical neon spines at two corners + podium light band
	var sh := h * rng.randf_range(0.30, 0.52)
	if rng.randf() < 0.45:
		var sx: float = -1.0 if rng.randf() < 0.5 else 1.0
		neon.add_box(Vector3(0.16, sh, 0.16), Vector3(c.x + sx * (fp.x * 0.5 + 0.18), h * 0.26, c.z + fp.y * 0.5 + 0.18), 0.0, col)
	var by := rng.randf_range(5.5, 8.5)
	neon.add_box(Vector3(fp.x + 0.6, 0.14, 0.14), Vector3(c.x, by, c.z + fp.y * 0.5 + 0.30), 0.0, col)
	neon.add_box(Vector3(fp.x + 0.6, 0.14, 0.14), Vector3(c.x, by, c.z - fp.y * 0.5 - 0.30), 0.0, col)
	# one glowing facade board with a dark frame
	if h > 55.0 and rng.randf() < 0.70:
		var yaw2 := 0.0
		var off2 := Vector3(0, 0, fp.y * 0.5 + 0.45)
		if rng.randf() < 0.5:
			yaw2 = PI
			off2 = Vector3(0, 0, -fp.y * 0.5 - 0.45)
		var bw := minf(fp.x * 0.55, 16.0)
		var bh := rng.randf_range(3.0, 6.0)
		var yy3 := clampf(rng.randf_range(16.0, h * 0.5), 16.0, h - 10.0)
		var anchor := c + off2
		var bb := Basis(Vector3.UP, yaw2)
		con.add_box(Vector3(bw + 0.8, bh + 0.8, 0.35), anchor + Vector3(0, yy3, 0), yaw2)
		_geo(geos, "billboard_frame").add_billboard(Vector2(bw, bh), anchor + bb * Vector3(0, yy3, 0.22), yaw2, col)
		for s2 in 2:
			neon.add_box(Vector3(bw + 0.5, 0.12, 0.12),
				anchor + bb * Vector3(0, yy3 + (bh * 0.5 + 0.42) * (1 if s2 == 0 else -1), 0.26), yaw2, col)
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
	# Static build_lot is callable on the script resource; instances are a
	# fallback for scripts that declare it non-static.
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
		# Upper archetypes sometimes emit a 4-vertex neon backplate for a
		# billboard screen.  A flat neon quad reads as a pure colour slab; route
		# these quads through the patterned billboard_frame shader instead.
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


static func _seed01(s: int) -> float:
	return float(s & 0xffff) / 65535.0


static func _add_ground(parts: Array, plan: Dictionary, detail: int, lots: Array) -> void:
	var rect: Rect2 = plan["rect"]
	var x0 := rect.position.x
	var z0 := rect.position.y
	var x1 := rect.position.x + rect.size.x
	var z1 := rect.position.y + rect.size.y
	# whole-chunk wet ground (no single city-wide quad: one 250 m tile)
	parts.append(Merge.quad_part(
		Vector3(x0, 0.0, z0), Vector3(x0, 0.0, z1),
		Vector3(x1, 0.0, z1), Vector3(x1, 0.0, z0), "ground_wet"))
	# building plinths / raised forecourts
	if detail == 1:
		var geos := {}
		var con: Geo = _geo(geos, "concrete")
		for lot in lots:
			var c: Vector3 = lot["center"]
			var fp: Vector2 = lot["footprint"]
			con.add_box(Vector3(fp.x + 5.0, 0.26, fp.y + 5.0), Vector3(c.x, 0.13, c.z), 0.0, Color(0.42, 0.44, 0.47))
		for plaza in plan["plazas"]:
			var pr: Rect2 = plaza
			var pc := pr.get_center()
			con.add_box(Vector3(pr.size.x, 0.10, pr.size.y), Vector3(pc.x, 0.05, pc.y), 0.0, Color(0.35, 0.37, 0.40))
		parts.append({"mesh": con.build(), "xf": Transform3D.IDENTITY, "mat": "concrete"})
		_street_props(parts, plan, detail)


static func _street_props(parts: Array, plan: Dictionary, _detail: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan["seed"]) ^ 0x51ed270b
	var rect: Rect2 = plan["rect"]
	# lamp posts along the chunk border streets
	for i in 5:
		var x := rect.position.x + rng.randf_range(18.0, rect.size.x - 18.0)
		var z := rect.position.y + (9.0 if i % 2 == 0 else rect.size.y - 9.0)
		parts.append({"mesh": Kit.cylinder(0.13, 7.4, 6, Transform3D(Basis(), Vector3(x, 0.0, z))),
			"xf": Transform3D.IDENTITY, "mat": "metal"})
		parts.append({"mesh": Kit.tint(Kit.box(Vector3(0.55, 0.16, 0.55),
			Transform3D(Basis(), Vector3(x, 7.5, z))), Color(1.0, 0.62, 0.30)),
			"xf": Transform3D.IDENTITY, "mat": "neon"})
	# two kiosks in plaza space
	for i in mini(2, plan["plazas"].size()):
		var pr: Rect2 = plan["plazas"][i]
		var p := pr.get_center()
		if pr.size.x < 8.0 or pr.size.y < 8.0:
			continue
		var kp := Vector3(p.x, 0.0, p.y)
		parts.append(Merge.box_part(Vector3(3.2, 2.9, 2.4),
			Transform3D(Basis(), kp + Vector3(0, 1.45, 0)), "metal"))
		parts.append({"mesh": Kit.tint(Kit.box(Vector3(2.6, 0.18, 0.14),
			Transform3D(Basis(), kp + Vector3(0, 2.6, 1.28))), Color(0.1, 0.9, 1.0)),
			"xf": Transform3D.IDENTITY, "mat": "neon"})
