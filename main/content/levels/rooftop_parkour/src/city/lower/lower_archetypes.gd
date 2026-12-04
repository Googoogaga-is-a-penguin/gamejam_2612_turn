extends RefCounted
## Lower-city building archetypes.
##
## Public entry point (frozen by ARCH):
##   static build_lot(lot: Dictionary, detail: int, mats: Dictionary) -> Dictionary
##     lot = {center: Vector3 (m), footprint: Vector2 (m), height: float (m),
##            seed: int, zone: "lower", style: int}
##     detail: 1 = near (<= 25k tris), 0 = far (<= 800 tris)
##   return {parts: [{mesh: ArrayMesh, xf: Transform3D, mat: String}],
##           platforms: [{center, size, kind}], lights: [{pos, color, energy, range}]}
##
## Everything is authored in METRES around the lot centre.  city_merge applies
## the part xf, subtracts the chunk origin and converts to game units, so meshes
## here must NOT pre-scale by U.  Meshes batch by material key and carry metre
## UVs plus a linear COLOR tint.

const Geom = preload("lower_geom.gd")
const Common = preload("lower_common.gd")
const Props = preload("lower_props.gd")
const Kit = preload("../city_kit.gd")

const U := 1.0 / 0.547
const NAMES := ["residential_slab", "narrow_tower", "parking_garage",
	"market_podium", "corner_tower", "roof_addition"]


## Canonical footprints per style (width x depth, metres).  The per-lot
## transform scales the cached template to the planned footprint, so a chunk
## never pays GDScript vertex generation cost for a routine building.
const CANON := [
	[[34.0, 16.0], [52.0, 20.0]],
	[[15.0, 26.0]],
	[[38.0, 34.0]],
	[[46.0, 38.0], [72.0, 54.0]],
	[[26.0, 30.0]],
	[[34.0, 26.0]],
]
const H_BANDS := [55.0, 90.0, 135.0, 190.0]
const H_CUTS := [72.5, 112.0, 162.0]

## key = style * 100 + height_band * 10 + width_variant
static var _templates := _make_templates()


static func _seed_for(style: int, band: int, vi: int) -> int:
	return 7001 + style * 977 + band * 131 + vi * 17


static func _tpl_key(style: int, band: int, vi: int) -> int:
	return style * 100 + band * 10 + vi


static func _band_for(h: float) -> int:
	if h <= H_CUTS[0]:
		return 0
	if h <= H_CUTS[1]:
		return 1
	if h <= H_CUTS[2]:
		return 2
	return 3


static func _variant_for(style: int, w: float) -> int:
	var list: Array = CANON[style]
	if list.size() == 1:
		return 0
	return 0 if w < (float(list[0][0]) + float(list[1][0])) * 0.5 else 1


static func _make_templates() -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var total := 0
	var out := {}
	for style in 6:
		var list: Array = CANON[style]
		for band in 4:
			for vi in list.size():
				var wp: Array = list[vi]
				var key := _tpl_key(style, band, vi)
				var tpl := _make_template(style, float(wp[0]), float(wp[1]),
					float(H_BANDS[band]), _seed_for(style, band, vi))
				out[key] = tpl
				total += int(tpl["tris"])
	print("[lower] templates: %d variants, %d tris, %.1f ms, static %.1f MB" % [
		out.size(), total, float(Time.get_ticks_msec() - t0),
		float(OS.get_static_memory_usage()) / 1048576.0])
	return out


static func _make_template(style: int, w: float, d: float, h: float, seed: int) -> Dictionary:
	var g = Geom.new(seed, 26000)
	g.set_grime(0.24)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed ^ 0x1f2e3d4c
	var pal := Common.facade_palette(rng, style)
	var platforms: Array = []
	var lights: Array = []
	var info := {"platforms": platforms, "lights": lights}
	# plinth, matching build_lot's ground contact
	g.use("concrete", Color(0.32, 0.32, 0.3))
	g.box(Vector3(0, 0.16, 0), Vector3(w + 1.4, 0.32, d + 1.4))
	match style:
		0:
			_residential_slab(g, w, d, h, true, rng, pal, info)
		1:
			_narrow_tower(g, w, d, h, true, rng, pal, info)
		2:
			_parking_garage(g, w, d, h, true, rng, pal, info)
		3:
			_market_podium(g, w, d, h, true, rng, pal, info)
		4:
			_corner_tower(g, w, d, h, true, rng, pal, info)
		_:
			_roof_addition(g, w, d, h, true, rng, pal, info)
	if not lights.is_empty():
		lights = [lights[0]]
	# Far LOD is baked at the same canonical dimensions, so scaling it to the
	# lot keeps the silhouette identical to the near version.  detail=0 then
	# costs a dictionary lookup instead of a second geometry pass.
	var frng := RandomNumberGenerator.new()
	frng.seed = seed ^ 0x5bd1e995
	var fpal := Common.facade_palette(frng, style)
	var fm := {"w": w, "d": d, "h": h, "platforms": platforms,
		"podium_h": float(info.get("podium_h", 0.0)),
		"deck_top": float(info.get("deck_top", 0.0)),
		"has_upper": bool(info.get("has_upper", false))}
	var gf = Geom.new(seed + 17, 800)
	gf.set_grime(0.24)
	gf.use("concrete", Color(0.32, 0.32, 0.3))
	gf.box(Vector3(0, 0.16, 0), Vector3(w + 1.4, 0.32, d + 1.4))
	_far_building(gf, w, d, h, style, frng, fpal, fm)
	var far_parts := gf.commit(Vector3.ZERO)
	var far_tris := gf.count()
	var meta := {
		"w": w, "d": d, "h": h,
		"podium_h": float(info.get("podium_h", 0.0)),
		"deck_top": float(info.get("deck_top", 0.0)),
		"has_upper": bool(info.get("has_upper", false)),
	}
	return {
		"parts": g.commit(Vector3.ZERO),
		"far_parts": far_parts,
		"far_tris": far_tris,
		"platforms": platforms,
		"lights": lights,
		"tris": g.count(),
		"meta": meta,
		"w": w, "d": d, "h": h,
		"podium_h": meta["podium_h"],
		"deck_top": meta["deck_top"],
		"has_upper": meta["has_upper"],
		"archetype": NAMES[style],
	}


static func build_lot(lot: Dictionary, detail: int, mats: Dictionary) -> Dictionary:
	var center: Vector3 = lot.get("center", Vector3.ZERO)
	var fp: Vector2 = lot.get("footprint", Vector2(24, 24))
	var w := clampf(fp.x, 8.0, 90.0)
	var d := clampf(fp.y, 8.0, 90.0)
	var h := clampf(float(lot.get("height", 60.0)), 40.0, 220.0)
	var raw_style := int(lot.get("style", 0))
	var style := raw_style
	if raw_style == 6:
		style = 5          # low old blocks with rooftop additions
	elif raw_style == 7:
		style = 1          # tall curtain-wall towers
	elif raw_style > 7:
		style = raw_style % 6
	var band := _band_for(h)
	var vi := _variant_for(style, w)
	var key := _tpl_key(style, band, vi)
	var tpl = _templates.get(key)
	if tpl == null:
		# Defensive: a script hot-reload or an unusual style must never break
		# the level.  Generate once and cache.
		var wp: Array = CANON[style][vi]
		tpl = _make_template(style, float(wp[0]), float(wp[1]), float(H_BANDS[band]),
			_seed_for(style, band, vi))
		_templates[key] = tpl

	if detail <= 0:
		var fx := w / float(tpl["w"])
		var fy := h / float(tpl["h"])
		var fz := d / float(tpl["d"])
		var fxf := Transform3D(Basis().scaled(Vector3(fx, fy, fz)), center)
		var fparts: Array = []
		for p in tpl["far_parts"]:
			fparts.append({"mesh": p["mesh"], "xf": fxf, "mat": p["mat"]})
		return {
			"parts": fparts, "platforms": [], "lights": [],
			"tris": int(tpl["far_tris"]), "archetype": NAMES[style],
		}

	var sx := w / float(tpl["w"])
	var sy := h / float(tpl["h"])
	var sz := d / float(tpl["d"])
	var basis := Basis().scaled(Vector3(sx, sy, sz))
	var xf := Transform3D(basis, center)
	var parts: Array = []
	for p in tpl["parts"]:
		parts.append({"mesh": p["mesh"], "xf": xf, "mat": p["mat"]})
	var total_tris := int(tpl["tris"])
	# landmark-scale media near A/B/C and the river: 15x30..30x45 m boards at
	# 25-80 m, plus a corner light-flow spine and a rooftop ad.  Kept outside
	# the cached template so the physical size does not scale with the lot.
	var hero := _hero_media(center, w, d, h, style, int(lot.get("seed", 1)),
		24950 - total_tris)
	if not hero.is_empty():
		parts.append_array(hero["parts"])
		total_tris += int(hero["tris"])
	var platforms: Array = []
	for p in tpl["platforms"]:
		var pc: Vector3 = p["center"]
		var ps: Vector3 = p["size"]
		platforms.append({
			# platforms/lights cross the module boundary in GAME UNITS, while
			# the mesh/xf stay in metres for city_merge.
			"center": (center + Vector3(pc.x * sx, pc.y * sy, pc.z * sz)) * U,
			"size": Vector3(ps.x * sx, ps.y * sy, ps.z * sz) * U,
			"kind": p.get("kind", "deck"),
		})
	var lights: Array = []
	for l in tpl["lights"]:
		var lp: Vector3 = l["pos"]
		lights.append({
			"pos": (center + Vector3(lp.x * sx, lp.y * sy, lp.z * sz)) * U,
			"color": l["color"], "energy": l["energy"],
			"range": float(l["range"]) * minf(sx, sz) * U,
		})
	return {
		"parts": parts,
		"platforms": platforms,
		"lights": lights,
		"tris": total_tris,
		"archetype": NAMES[style],
		"template": key,
	}


# --------------------------------------------------------------- style 0 ----
## Residential slab: wide, 40-90 m, laundry balconies on the long facade,
## parking decks carved into the short side, tanks + antenna on the roof.
static func _residential_slab(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, true, 4.6, pal["neon"])
	var h1 := h * 0.78
	Common.tier_box(g, 0, 0, 4.6, h1, w, d, pal["a"])
	Common.setback_ledge(g, 0, 0, h1, w, d, pal["trim"])
	Common.tier_box(g, 0, 0, h1, h, w - 3.0, d - 2.0, pal["a"].darkened(0.06))
	Common.floor_bands(g, 0, 0, w, d, 4.6, h1, 3.2, pal["trim"], 2)
	Common.pilasters(g, 0, 0, w, d, 4.6, h1, 5.5, pal["trim"], 0x5)
	Common.corner_trim(g, 0, 0, w, d, 4.6, h1, pal["trim"])
	Common.corner_trim(g, 0, 0, w - 3.0, d - 2.0, h1, h, pal["trim"])
	if near:
		# balconies march along the long +Z face; AC and laundry alternate
		var cols := maxi(3, int(w / 6.0))
		var floors := int((h1 - 10.0) / 9.6)
		for f in floors:
			for c in cols:
				if (c + f) % 2 != 0:
					continue
				var x := -w * 0.5 + 2.2 + (w - 4.4) * float(c) / float(maxi(1, cols - 1))
				var y := 7.4 + 9.6 * float(f)
				if y > h1 - 3.0:
					continue
				Common.balcony(g, w, d, 0, x, y, 3.4, 1.45, (c + f) % 5 == 0,
					f < 2, rng, Color(0.28, 0.38, 0.44))
		var yu := h1 + 4.5
		var fu := 0
		while yu < h - 3.0 and fu < 3:
			for c in maxi(2, int((w - 3.0) / 8.0)):
				var xu := -(w - 3.0) * 0.5 + 2.2 + (w - 3.0 - 4.4) * float(c) / float(maxi(1, maxi(2, int((w - 3.0) / 8.0)) - 1))
				Common.balcony(g, w - 3.0, d - 2.0, 0, xu, yu, 3.0, 1.3, fu == 1, false, rng,
					Color(0.28, 0.38, 0.44))
			yu += 9.6
			fu += 1
		Common.ac_field(g, w, d, 6.0, 3.2, 8, [2, 3], rng, Color(0.3, 0.4, 0.46))
		Common.pipes(g, w, d, h, rng)
		Common.rain_streaks(g, w, d, h, 0, rng, 10)
		Common.rain_streaks(g, w, d, h, 2, rng, 6)
		Common.neon_dressing(g, w, d, h, [0, 2], rng, pal["neon"], 1)
		Common.commercial_dressing(g, w, d, h, h, 0, rng, pal, 1)
	# parking decks on the -X flank (away from balconies)
	var pk := Common.parking_pods(g, w, d, h, 3, 3.2, 1 if near else 0, rng, 4)
	info["platforms"].append_array(pk["platforms"])
	if near and not pk["lights"].is_empty():
		info["lights"].append(pk["lights"][0])
	elif not near:
		Common.parking_pods_far(g, w, d, h, 3, 3.2)
	# corridor sockets on +X
	var hooks := Common.bridge_hooks(g, w, d, h, 1, 1 if near else 0)
	info["platforms"].append_array(hooks)
	if near:
		Common.v4_buttress_ribs(g, w, d, h1, pal["trim"])
		Common.v4_furnace_grille(g, w, d, 1.8, rng)
		Common.roof_deck(g, w, d, h, pal["trim"], rng, 1, 0)
		Common.v4_twin_smokestacks(g, Vector3(-w * 0.22, h + 0.12, -d * 0.14), 4.0, 0.95, clampf(h * 0.24, 14.0, 24.0))
	else:
		Common.parapet(g, w - 3.0, d - 2.0, h, pal["trim"])


# --------------------------------------------------------------- style 1 ----
## Narrow tower: 12-18 m frontage, 95-220 m, three setbacks, dense stacked
## balconies, external pipes, lift shaft, a mast that disappears into the rain.
static func _narrow_tower(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, true, 4.6, pal["neon"])
	var t1 := h * 0.52
	var t2 := h * 0.8
	Common.tier_box(g, 0, 0, 4.6, t1, w, d, pal["a"], 0.22, "facade_a")
	Common.setback_ledge(g, 0, 0, t1, w, d, pal["trim"])
	Common.tier_box(g, 0, 0, t1, t2, w - 2.4, d - 2.2, pal["b"], 0.22, "facade_b")
	Common.setback_ledge(g, 0, 0, t2, w - 2.4, d - 2.2, pal["trim"])
	Common.tier_box(g, 0, 0, t2, h, w - 4.2, d - 3.0, pal["a"].darkened(0.08), 0.22, "facade_a")
	Common.floor_bands(g, 0, 0, w, d, 4.6, t1, 3.2, pal["trim"], 1)
	Common.floor_bands(g, 0, 0, w - 2.4, d - 2.2, t1, t2, 3.2, pal["trim"], 2)
	Common.pilasters(g, 0, 0, w, d, 4.6, t1, 3.4, pal["trim"], 0x5)
	Common.corner_trim(g, 0, 0, w, d, 4.6, t1, pal["trim"])
	Common.corner_trim(g, 0, 0, w - 2.4, d - 2.2, t1, t2, pal["trim"])
	Common.corner_trim(g, 0, 0, w - 4.2, d - 3.0, t2, h, pal["trim"])
	if near:
		# balconies on -Z, every second floor, with occasional enclosed bays
		var cols := 2 if w < 17.0 else 3
		var f := 0
		var y := 7.0
		while y < t1 - 3.0 and f < 8:
			for c in cols:
				var x := -w * 0.5 + 1.7 + (w - 3.4) * float(c) / float(maxi(1, cols - 1))
				Common.balcony(g, w, d, 0, x, y, 2.6, 1.25, (c + f) % 4 == 0,
					f < 2, rng, Color(0.26, 0.36, 0.42))
			y += 9.6
			f += 1
		# upper setbacks get their own leaner balcony rows so the tower does
		# not go dead above the first tier
		var uw := w - 2.4
		var ud := d - 2.2
		var y2 := t1 + 5.0
		var f2 := 0
		while y2 < t2 - 4.0 and f2 < 4:
			for c in 2:
				var x2 := -uw * 0.5 + 2.0 + (uw - 4.0) * float(c)
				Common.balcony(g, uw, ud, 0, x2, y2, 2.4, 1.15, f2 == 1, false, rng,
					Color(0.28, 0.38, 0.44))
			y2 += 9.6
			f2 += 1
		var y3 := t2 + 5.0
		var f3 := 0
		while y3 < h - 4.0 and f3 < 3:
			for c in 2:
				var x3 := -(w - 4.2) * 0.5 + 2.0 + (w - 4.2 - 4.0) * float(c)
				Common.balcony(g, w - 4.2, d - 3.0, 0, x3, y3, 2.2, 1.05, false, false, rng,
					Color(0.28, 0.38, 0.44))
			y3 += 9.6
			f3 += 1
		Common.ac_field(g, w, d, 8.0, 3.2, 14, [2, 3], rng, Color(0.28, 0.38, 0.44))
		Common.pipes(g, w, d, h, rng)
		Common.rain_streaks(g, w, d, h, 0, rng, 12)
		Common.rain_streaks(g, w, d, h, 3, rng, 5)
		Common.neon_dressing(g, w, d, h, [0, 1], rng, pal["neon"], 1)
		Common.commercial_dressing(g, w, d, h, h, 1, rng, pal, 1)
		_glass_elevator(g, w, d, h, -1.0)
		# sky lobby glass bands
		for i in 2:
			var yy := h * (0.34 + 0.18 * float(i))
			_glass_band(g, w - 2.4, d - 2.2, yy, 4.2, pal["trim"])
	var pk := Common.parking_pods(g, w, d, h, 1, 3.2, 1 if near else 0, rng, 4)
	info["platforms"].append_array(pk["platforms"])
	if near and not pk["lights"].is_empty():
		info["lights"].append(pk["lights"][0])
	elif not near:
		Common.parking_pods_far(g, w, d, h, 1, 3.2)
	var hooks := Common.bridge_hooks(g, w, d, h, 3, 1 if near else 0)
	info["platforms"].append_array(hooks)
	if near:
		Common.v4_buttress_ribs(g, w, d, t1, pal["trim"])
		Common.v4_furnace_grille(g, w, d, 1.8, rng)
		Common.roof_deck(g, w - 4.2, d - 3.0, h, pal["trim"], rng, 1, 1)
		Common.v4_radome_turret(g, Vector3(0, h + 0.15, 0), minf(w - 4.2, d - 3.0) * 0.28)
	else:
		Common.parapet(g, w - 4.2, d - 3.0, h, pal["trim"])


static func _glass_band(g, w: float, d: float, y: float, band_h: float, trim: Color) -> void:
	g.use("concrete", trim)
	g.box(Vector3(0, y - 0.12, 0), Vector3(w + 0.5, 0.24, d + 0.5))
	g.box(Vector3(0, y + band_h + 0.12, 0), Vector3(w + 0.5, 0.24, d + 0.5))
	g.use("facade_glass", Color(0.35, 0.47, 0.53))
	for sx in [-1.0, 1.0]:
		g.quad_n(Vector3(-w * 0.5 + 0.1, y, sx * d * 0.5),
			Vector3(w * 0.5 - 0.1, y, sx * d * 0.5),
			Vector3(w * 0.5 - 0.1, y + band_h, sx * d * 0.5),
			Vector3(-w * 0.5 + 0.1, y + band_h, sx * d * 0.5), Vector3(0, 0, sx))
	for sz in [-1.0, 1.0]:
		g.quad_n(Vector3(sz * w * 0.5, y, -d * 0.5 + 0.1),
			Vector3(sz * w * 0.5, y, d * 0.5 - 0.1),
			Vector3(sz * w * 0.5, y + band_h, d * 0.5 - 0.1),
			Vector3(sz * w * 0.5, y + band_h, -d * 0.5 + 0.1), Vector3(sz, 0, 0))
	g.use("metal", Color(0.2, 0.22, 0.24))
	var n := maxi(2, int(w / 2.2))
	for i in n:
		var x := -w * 0.5 + w * float(i) / float(n - 1)
		for sz2 in [-1.0, 1.0]:
			g.box(Vector3(x, y + band_h * 0.5, sz2 * d * 0.5), Vector3(0.1, band_h, 0.08))


static func _glass_elevator(g, w: float, d: float, h: float, side: float = 1.0) -> void:
	var x := side * (w * 0.5 + 1.6)
	var z := -d * 0.22
	var top := h * 0.86
	g.use("metal", Color(0.24, 0.26, 0.28))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			g.box(Vector3(x + sx * 1.55, top * 0.5, z + sz * 1.35), Vector3(0.16, top, 0.16))
	g.use("facade_glass", Color(0.28, 0.45, 0.52))
	for sx in [-1.0, 1.0]:
		g.quad_n(Vector3(x + sx * 1.45, 0.4, z - 1.25), Vector3(x + sx * 1.45, 0.4, z + 1.25),
			Vector3(x + sx * 1.45, top, z + 1.25), Vector3(x + sx * 1.45, top, z - 1.25), Vector3(sx, 0, 0))
	for sz in [-1.0, 1.0]:
		g.quad_n(Vector3(x - 1.45, 0.4, z + sz * 1.25), Vector3(x + 1.45, 0.4, z + sz * 1.25),
			Vector3(x + 1.45, top, z + sz * 1.25), Vector3(x - 1.45, top, z + sz * 1.25), Vector3(0, 0, sz))
	g.use("metal", Color(0.3, 0.32, 0.34))
	for i in int(top / 6.0):
		var y := 3.0 + 6.0 * float(i)
		g.box(Vector3(x, y, z), Vector3(3.1, 0.14, 2.8))
	g.use("neon", Color(0.45, 0.68, 0.72))
	g.box(Vector3(x, top * 0.55, z - 1.3), Vector3(0.1, 2.2, 0.06))
	g.use("metal", Color(0.26, 0.28, 0.3))
	g.box(Vector3(x, top + 1.6, z), Vector3(3.4, 3.2, 3.0))
	g.use("neon", Color(0.95, 0.3, 0.2))
	g.box(Vector3(x, top + 3.3, z), Vector3(0.3, 0.2, 0.3))


# --------------------------------------------------------------- style 2 ----
## Parking garage: the building is a stack of open decks around a solid core,
## with a zig-zag drive ramp on one flank and a big P sign.
static func _parking_garage(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, true, 4.0, pal["neon"])
	var deck_h := 4.6
	var has_upper := h > 72.0
	var decks: int
	if has_upper:
		decks = 6
	else:
		decks = clampi(int((h - 5.0) / deck_h), 6, 12)
	var top := 4.0 + deck_h * float(decks)
	info["deck_top"] = top
	info["has_upper"] = has_upper
	# service core
	g.use("facade_b", pal["b"].darkened(0.1))
	var cw := minf(10.0, w * 0.3)
	var cd := minf(9.0, d * 0.3)
	var core := Vector3(-w * 0.28, top * 0.5, -d * 0.24)
	g.box(core, Vector3(cw, top, cd))
	g.use("concrete", pal["trim"])
	g.box(Vector3(core.x, top + 0.2, core.z), Vector3(cw + 0.6, 0.4, cd + 0.6))
	g.use("neon", Color(0.9, 0.9, 0.8))
	for i in 3:
		g.box(Vector3(core.x, 3.0 + i * 4.0, core.z + cd * 0.5 + 0.03), Vector3(0.25, 0.1, 0.06))
	# deck slabs and perimeter structure
	for k in decks + 1:
		var y := 4.0 + deck_h * float(k)
		g.use("concrete", Color(0.29, 0.285, 0.265))
		g.box(Vector3(0, y, 0), Vector3(w, 0.32, d))
		if k == decks:
			break
		# perimeter columns + spandrel rail
		g.use("concrete", Color(0.35, 0.345, 0.32))
		var nx := maxi(2, int(w / 7.0))
		var nz := maxi(2, int(d / 7.0))
		for i in nx:
			var x := -w * 0.5 + 0.6 + (w - 1.2) * float(i) / float(nx - 1)
			for sz in [-1.0, 1.0]:
				g.box(Vector3(x, y + deck_h * 0.5, sz * (d * 0.5 - 0.35)), Vector3(0.55, deck_h, 0.55))
		for i in nz:
			var z := -d * 0.5 + 0.6 + (d - 1.2) * float(i) / float(nz - 1)
			for sx in [-1.0, 1.0]:
				g.box(Vector3(sx * (w * 0.5 - 0.35), y + deck_h * 0.5, z), Vector3(0.55, deck_h, 0.55))
		g.use("concrete", Color(0.25, 0.245, 0.23))
		g.box(Vector3(0, y + 1.15, d * 0.5 - 0.2), Vector3(w, 0.5, 0.22))
		g.box(Vector3(0, y + 1.15, -d * 0.5 + 0.2), Vector3(w, 0.5, 0.22))
		g.box(Vector3(w * 0.5 - 0.2, y + 1.15, 0), Vector3(0.22, 0.5, d))
		g.box(Vector3(-w * 0.5 + 0.2, y + 1.15, 0), Vector3(0.22, 0.5, d))
		if near:
			# cable guard above the spandrel
			g.use("metal", Color(0.36, 0.38, 0.39))
			Common.rail_along(g, Vector3(-w * 0.5 + 0.6, y + 1.4, d * 0.5 - 0.25),
				Vector3(w * 0.5 - 0.6, y + 1.4, d * 0.5 - 0.25), 0.65)
			Common.rail_along(g, Vector3(-w * 0.5 + 0.6, y + 1.4, -d * 0.5 + 0.25),
				Vector3(w * 0.5 - 0.6, y + 1.4, -d * 0.5 + 0.25), 0.65)
			# bay numbers + warm ceiling strip
			g.use("neon", Color(1.0, 0.84, 0.62))
			for i in 3:
				g.box(Vector3(-w * 0.18 + w * 0.18 * float(i), y + deck_h - 0.22, 0),
					Vector3(w * 0.13, 0.1, 0.18))
			# cars scattered across the deck
			var nc := 3
			for i in nc:
				var px := rng.randf_range(-w * 0.36, w * 0.36)
				var pz := rng.randf_range(-d * 0.3, d * 0.3)
				if absf(px - core.x) < cw * 0.7 and absf(pz - core.z) < cd * 0.7:
					pz += d * 0.25
				Props.parked_car(g, Vector3(px, y + 0.34, pz), rng.randf_range(0, TAU),
					[Color(0.28, 0.3, 0.33), Color(0.36, 0.32, 0.28), Color(0.24, 0.32, 0.34),
					Color(0.4, 0.38, 0.3)][i % 4], i, Color(0.3, 0.4, 0.46))
			# crates / barrels + oily puddles near the core
			Props.crate(g, Vector3(core.x + cw * 0.6, y + 0.34, core.z + cd * 0.6), 0.7)
			Props.barrel(g, Vector3(core.x + cw * 0.8, y + 0.34, core.z - cd * 0.4))
			g.use("ground_wet", Color(0.07, 0.08, 0.09))
			for j in 2:
				g.box(Vector3(-w * 0.1 + w * 0.22 * float(j), y + 0.35, -d * 0.1 + d * 0.2 * float(j)),
					Vector3(1.6 + 0.7 * float(j), 0.015, 1.1 + 0.4 * float(j)))
			g.use("concrete", Color(0.35, 0.345, 0.32))
		# parking platform record for the streamer / gameplay
		info["platforms"].append({"center": Vector3(0, y + 0.32, 0),
			"size": Vector3(w - 1.0, 0.3, d - 1.0), "kind": "parking_deck"})
		# only the lowest deck needs a real light
		if k == 0:
			info["lights"].append({"pos": Vector3(0, y + deck_h - 0.7, 0),
				"color": Color(1.0, 0.84, 0.62), "energy": 2.2, "range": 14.0})
	# zig-zag external ramp on +X
	_zigzag_ramp(g, w, d, 4.0, deck_h, decks, near)
	# P sign + level strips on the front
	_parking_sign(g, w, d, 4.0, deck_h, decks)
	if near:
		Common.commercial_dressing(g, w, d, 4.6, top, 2, rng, pal, 1)
	if has_upper:
		# garage podium carrying a residential/office shaft: keeps the lot's
		# planned skyline height instead of truncating a 220 m lot at 30 m.
		Common.parapet(g, w, d, top, pal["trim"])
		_garage_upper(g, w, d, top, h, near, rng, pal, info)
	else:
		# rooftop equipment on the top deck
		Common.parapet(g, w, d, top, pal["trim"])
		if near:
			Common.v4_furnace_grille(g, w, d, 1.6, rng)
			Common.equipment_room(g, Vector3(w * 0.24, top + 0.1, -d * 0.15), Vector3(3.2, 2.6, 2.6), pal["trim"])
			Common.v4_cooling_tower(g, Vector3(-w * 0.18, top + 0.12, d * 0.10), minf(w, d) * 0.19, clampf(top * 0.42, 13.0, 20.0))
			Common.antenna(g, Vector3(w * 0.34, top + 0.1, d * 0.3), 7.0, rng)
			Common.water_tanks(g, Vector3(-w * 0.28, top + 0.1, -d * 0.25), 1, rng)
			Common.roof_clutter(g, 0, 0, w, d, top, rng, 1)
		info["platforms"].append({"center": Vector3(0, top + 0.4, 0),
			"size": Vector3(w, 0.3, d), "kind": "garage_roof"})


static func _garage_upper(g, w: float, d: float, y0: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	var tw := w * 0.56
	var td := d * 0.56
	var t1 := maxf(y0 + 8.0, h * 0.78)
	g.use("concrete", pal["trim"])
	g.box(Vector3(0, y0 + 0.16, 0), Vector3(tw + 1.0, 0.32, td + 1.0))
	Common.tier_box(g, 0, 0, y0, t1, tw, td, pal["a"].darkened(0.03))
	Common.setback_ledge(g, 0, 0, t1, tw, td, pal["trim"])
	Common.tier_box(g, 0, 0, t1, h, tw - 2.0, td - 1.5, pal["a"].darkened(0.08))
	Common.floor_bands(g, 0, 0, tw, td, y0, t1, 3.2, pal["trim"], 2)
	Common.pilasters(g, 0, 0, tw, td, y0, t1, 4.2, pal["trim"], 0x5)
	Common.corner_trim(g, 0, 0, tw, td, y0, t1, pal["trim"])
	Common.corner_trim(g, 0, 0, tw - 2.0, td - 1.5, t1, h, pal["trim"])
	if near:
		var cols := 2 if tw < 22.0 else 3
		var f := 0
		var y := y0 + 5.0
		while y < t1 - 4.0 and f < 5:
			for c in cols:
				if (c + f) % 2 != 0:
					continue
				var x := -tw * 0.5 + 2.0 + (tw - 4.0) * float(c) / float(maxi(1, cols - 1))
				Common.balcony(g, tw, td, 2, x, y, 2.8, 1.3, f == 1, f < 1, rng,
					Color(0.28, 0.38, 0.44))
			y += 9.6
			f += 1
		Common.ac_field(g, tw, td, y0 + 2.0, 3.2, 8, [0, 3], rng, Color(0.3, 0.4, 0.46))
		Common.pipes(g, tw, td, h, rng)
		Common.rain_streaks(g, tw, td, h, 0, rng, 6)
		Common.neon_dressing(g, tw, td, h, [0, 2], rng, pal["neon"], 1)
		Common.roof_deck(g, tw - 2.0, td - 1.5, h, pal["trim"], rng, 1, 2)
		var pk := Common.parking_pods(g, tw, td, h, 1, 3.2, 1, rng, 2, y0 + 10.0)
		for p in pk["platforms"]:
			info["platforms"].append(p)
		if not pk["lights"].is_empty():
			info["lights"].append(pk["lights"][0])
		var hooks := Common.bridge_hooks(g, tw, td, h, 1, 1)
		info["platforms"].append_array(hooks)
	else:
		Common.parapet(g, tw - 2.0, td - 1.5, h, pal["trim"])
	info["platforms"].append({"center": Vector3(0, h + 0.4, 0),
		"size": Vector3(tw - 2.0, 0.3, td - 1.5), "kind": "garage_tower_roof"})


static func _zigzag_ramp(g, w: float, d: float, y0: float, deck_h: float,
		decks: int, near: bool) -> void:
	if not near:
		return
	var x := w * 0.5 + 2.6
	var z := -d * 0.35
	var width := 3.0
	var run := 7.0
	g.use("concrete", Color(0.42, 0.41, 0.38))
	for k in mini(decks, 8):
		var y := y0 + deck_h * float(k)
		var dir := 1.0 if k % 2 == 0 else -1.0
		var a := Vector3(x, y + 0.12, z)
		var b := Vector3(x, y + deck_h + 0.12, z + dir * run)
		Common.sloped_slab(g, a, b, width, 0.24)
		g.use("concrete", Color(0.4, 0.39, 0.36))
		g.box(Vector3(x, y + deck_h + 0.05, z + dir * run), Vector3(width, 0.32, 3.0))
		g.use("metal", Color(0.34, 0.36, 0.38))
		Common.rail_along(g, Vector3(x - width * 0.5, y + 0.3, z),
			Vector3(x - width * 0.5, y + deck_h + 0.3, z + dir * run), 0.9)
		g.use("concrete", Color(0.42, 0.41, 0.38))


static func _parking_sign(g, w: float, d: float, y0: float, deck_h: float, decks: int) -> void:
	var x := -w * 0.5 - 0.35
	var z := d * 0.28
	var y := y0 + deck_h * float(decks) * 0.55
	# big blue P built from four bars
	g.use("billboard_frame", Color(0.08, 0.09, 0.11))
	g.box(Vector3(x, y, z), Vector3(0.3, 8.5, 6.0))
	g.use("neon", Color(0.38, 0.68, 0.72))
	g.box(Vector3(x, y, z), Vector3(0.34, 5.4, 0.55))
	g.box(Vector3(x, y + 2.4, z), Vector3(0.34, 0.55, 3.1))
	g.box(Vector3(x, y + 0.4, z), Vector3(0.34, 0.55, 2.6))
	g.box(Vector3(x, y + 2.4, z + 1.4), Vector3(0.34, 2.5, 0.55))
	# level chevrons
	for k in decks:
		g.use("neon", Color(1.0, 0.7, 0.25))
		var yy := y0 + deck_h * float(k) + 2.0
		g.box(Vector3(w * 0.5 + 0.03, yy, d * 0.5 - 1.0), Vector3(0.06, 0.28, 0.9))


# --------------------------------------------------------------- style 3 ----
## Market podium: 3-storey wet-market / arcade base with stalls and canopies,
## a set-back residential tower, and a market roof crowded with tanks.
static func _market_podium(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	var podium_h := minf(16.0, maxf(11.0, h * 0.26))
	info["podium_h"] = podium_h
	Common.tier_box(g, 0, 0, 4.4, podium_h, w, d, pal["a"], 0.3, "facade_b")
	# cut the ground into an open arcade: columns + canopy + stalls
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, false, 4.4, pal["neon"])
	g.use("concrete", pal["trim"])
	g.box(Vector3(0, 4.5, 0), Vector3(w + 2.4, 0.4, d + 2.4))
	g.use("neon", Color(1.0, 0.55, 0.25))
	g.box(Vector3(0, 4.25, d * 0.5 + 1.1), Vector3(w * 0.8, 0.08, 0.1))
	if near:
		_market_stalls(g, w, d, rng)
	# second-floor ribbon windows + awnings
	g.use("facade_glass", Color(0.33, 0.42, 0.48))
	for sz in [-1.0, 1.0]:
		g.quad_n(Vector3(-w * 0.42, 5.6, sz * d * 0.5), Vector3(w * 0.42, 5.6, sz * d * 0.5),
			Vector3(w * 0.42, podium_h - 1.2, sz * d * 0.5),
			Vector3(-w * 0.42, podium_h - 1.2, sz * d * 0.5), Vector3(0, 0, sz))
	g.use("metal", Color(0.22, 0.23, 0.25))
	for i in 7:
		var x := -w * 0.42 + w * 0.84 * float(i) / 6.0
		for sz in [-1.0, 1.0]:
			g.box(Vector3(x, (5.6 + podium_h - 1.2) * 0.5, sz * d * 0.5),
				Vector3(0.12, podium_h - 6.8, 0.1))
	if near:
		# continuous market canopies + hanging lanterns along the arcade
		for i in 6:
			var x := -w * 0.36 + w * 0.144 * float(i)
			Props.awning(g, Vector3(x, 5.2, d * 0.5 + 0.1), Vector3(0, 0, 1), 7.2, 2.2, 0.5,
				[Color(0.55, 0.22, 0.24), Color(0.22, 0.4, 0.36), Color(0.6, 0.5, 0.3)][i % 3])
			g.use("neon", Color(1.0, 0.55, 0.25) if i % 2 == 0 else Color(0.3, 0.95, 0.95))
			g.box(Vector3(x, 4.85, d * 0.5 + 1.1), Vector3(5.6, 0.09, 0.09))
			for k in 3:
				g.use("neon", Color(1.0, 0.72, 0.35) if k % 2 == 0 else Color(0.95, 0.3, 0.35))
				g.box(Vector3(x - 1.8 + 1.8 * float(k), 4.55, d * 0.5 + 1.9),
					Vector3(0.18, 0.28, 0.18))
		# big vertical market blade at the +X corner
		var f := Common.face_frame(w, d, 1)
		Props.neon_blade(g, f["wall"] + Vector3(0, 7.0, -d * 0.28), f["n"], 0.0, 11.0, 2.0,
			Color(0.62, 0.38, 0.55))
		Props.billboard(g, Vector3(-w * 0.22, 0, d * 0.5), Vector3(0, 0, 1), podium_h + 3.0,
			12.0, 4.5, Color(0.5, 0.65, 0.68), Color(0.8, 0.55, 0.3))
		Common.commercial_dressing(g, w, d, podium_h, podium_h, 3, rng, pal, 1)
	# tower above, offset to +X
	var tw := w * 0.54
	var td := d * 0.62
	var tx := 0.0
	var tz := 0.0
	var ttop := h
	Common.tier_box(g, tx, tz, podium_h, ttop, tw, td, pal["a"].darkened(0.04), 0.22, "facade_a")
	Common.setback_ledge(g, tx, tz, podium_h, tw, td, pal["trim"])
	Common.floor_bands(g, tx, tz, tw, td, podium_h, ttop, 3.2, pal["trim"], 2)
	Common.pilasters(g, tx, tz, tw, td, podium_h, ttop, 4.2, pal["trim"], 0x5)
	Common.corner_trim(g, tx, tz, tw, td, podium_h, ttop, pal["trim"])
	if near:
		var cols := 2 if tw < 22.0 else 3
		var f := 0
		var y := podium_h + 4.0
		while y < ttop - 4.0 and f < 9:
			for c in cols:
				if (c + f) % 2 != 0:
					continue
				var x := -tw * 0.5 + 2.0 + (tw - 4.0) * float(c) / float(maxi(1, cols - 1))
				Common.balcony(g, tw, td, 0, x, y, 2.8, 1.3, f % 3 == 0, f < 1, rng,
					Color(0.28, 0.38, 0.44))
			y += 9.6
			f += 1
		Common.ac_field(g, tw, td, podium_h + 2.0, 3.2, 10, [2, 3], rng, Color(0.3, 0.4, 0.46))
		Common.neon_dressing(g, w, d, h, [0, 1], rng, pal["neon"], 1)
	# parking pods on the tower's +X, above the podium roof
	var pk := Common.parking_pods(g, tw, td, ttop, 1, 3.2, 1 if near else 0, rng, 3,
		podium_h + 10.0)
	for p in pk["platforms"]:
		p["center"] += Vector3(tx, 0, tz)
		info["platforms"].append(p)
	if near and not pk["lights"].is_empty():
		info["lights"].append(pk["lights"][0])
	elif not near:
		Common.parking_pods_far(g, tw, td, ttop, 1, 3.2)
	if near:
		# podium roof: open market parking deck + big billboard
		g.use("concrete", Color(0.15, 0.15, 0.14))
		g.box(Vector3(-w * 0.18, podium_h + 0.16, 0), Vector3(w * 0.5, 0.3, d * 0.8))
		g.use("neon", Color(0.95, 0.75, 0.4))
		for i in 5:
			g.box(Vector3(-w * 0.4 + w * 0.05 * float(i), podium_h + 0.33, 0),
				Vector3(0.08, 0.03, d * 0.62))
		g.use("metal", Color(0.34, 0.36, 0.38))
		Props.rail_box(g, Vector3(-w * 0.18, podium_h + 0.4, 0), Vector2(w * 0.5, d * 0.8), 1.0)
		for i in 4:
			Props.parked_car(g, Vector3(-w * 0.32 + w * 0.1 * float(i), podium_h + 0.55, 0),
				0.3, [Color(0.3, 0.32, 0.35), Color(0.38, 0.32, 0.28), Color(0.24, 0.32, 0.34),
				Color(0.34, 0.36, 0.3)][i], i, Color(0.3, 0.4, 0.46))
		var f := Common.face_frame(tw, td, 0)
		Props.billboard(g, Vector3(tx, 0, tz) + f["wall"], f["n"], ttop - 12.0,
			minf(tw * 0.7, 11.0), 4.5, pal["neon"], Color(1.0, 0.45, 0.1))
		Common.v4_furnace_grille(g, w, d, 1.6, rng)
		Common.roof_deck(g, tw, td, ttop, pal["trim"], rng, 1, 3)
		Common.v4_cooling_tower(g, Vector3(-tw * 0.16, ttop + 0.12, -td * 0.12), minf(tw, td) * 0.22, clampf(h * 0.18, 14.0, 24.0))
		Common.pipes(g, tw, td, ttop, rng)
		Common.rain_streaks(g, tw, td, ttop, 0, rng, 8)
	else:
		Common.parapet(g, tw, td, ttop, pal["trim"])


static func _market_stalls(g, w: float, d: float, rng: RandomNumberGenerator) -> void:
	# six street stalls in front of the arcade, plus hanging bulbs
	for i in 5:
		var x := -w * 0.34 + w * 0.17 * float(i)
		var z := d * 0.5 + 1.4 + 0.8 * float(i % 2)
		g.use("metal", Color(0.3, 0.31, 0.32))
		for sx in [-1.0, 1.0]:
			g.boxb(Vector3(x + sx * 1.6, 0.35, z), Vector3(0.08, 2.4, 0.08))
		g.use("ground_wet", Color(0.2, 0.22, 0.2))
		g.boxb(Vector3(x, 0.35, z), Vector3(3.0, 0.9, 1.2))
		g.use("facade_b", [Color(0.5, 0.22, 0.2), Color(0.22, 0.4, 0.36),
			Color(0.55, 0.48, 0.26), Color(0.35, 0.3, 0.45)][i % 4])
		Props.awning(g, Vector3(x, 2.7, z - 0.2), Vector3(0, 0, 1), 3.4, 1.8, 0.4,
			[Color(0.55, 0.22, 0.24), Color(0.24, 0.42, 0.4), Color(0.6, 0.5, 0.3)][i % 3])
		g.use("neon", Color(1.0, 0.7, 0.35))
		g.box(Vector3(x, 2.45, z + 0.7), Vector3(2.2, 0.06, 0.06))
		for k in 3:
			g.use("neon", Color(1.0, 0.55, 0.25) if k % 2 == 0 else Color(0.3, 0.95, 0.95))
			g.box(Vector3(x - 0.8 + 0.8 * float(k), 2.2, z + 0.25), Vector3(0.1, 0.1, 0.1))
		# produce crates
		for k in 2:
			Props.crate(g, Vector3(x - 0.6 + 1.2 * float(k), 0.4, z + 0.1), 0.45,
				Color(0.35, 0.28, 0.2))
	# steam vents
	for i in 2:
		g.use("metal", Color(0.3, 0.32, 0.33))
		g.cyl(Vector3(-w * 0.2 + w * 0.4 * float(i), 0.35, d * 0.5 + 2.2), 0.18, 1.2, 8, true, false)


# --------------------------------------------------------------- style 4 ----
## Corner tower: chamfered plan, glass lift shaft, wrap balconies on the 45 deg
## corner, neon edges, a crown that steps back into an antenna.
static func _corner_tower(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, true, 4.6, pal["neon"])
	# chamfer the +X/+Z corner by 6 m
	var ch := minf(7.0, minf(w, d) * 0.28)
	var poly := PackedVector2Array([
		Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5),
		Vector2(w * 0.5, d * 0.5 - ch), Vector2(w * 0.5 - ch, d * 0.5),
		Vector2(-w * 0.5, d * 0.5),
	])
	var h1 := h * 0.82
	g.use("facade_b", pal["a"])
	g.prism(poly, 4.6, h1, true, false)
	# upper crown, inset polygon
	var sh := minf(2.5, minf(w, d) * 0.08)
	var poly2 := PackedVector2Array()
	for p in poly:
		poly2.append(Vector2(p.x * (1.0 - sh / (w * 0.5)), p.y * (1.0 - sh / (d * 0.5))))
	g.use("facade_a", pal["a"].darkened(0.06))
	g.prism(poly2, h1, h, true, false)
	# ledges at the setback
	g.use("concrete", pal["trim"])
	g.box(Vector3(0, h1 - 0.15, 0), Vector3(w * 0.99, 0.3, d * 0.99))
	# vertical edge trim + neon strips on the chamfer
	var edges := [Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5),
		Vector2(w * 0.5, d * 0.5 - ch), Vector2(w * 0.5 - ch, d * 0.5), Vector2(-w * 0.5, d * 0.5)]
	g.use("metal", Color(0.3, 0.32, 0.34))
	for p in edges:
		g.box(Vector3(p.x, (4.6 + h1) * 0.5, p.y), Vector3(0.45, h1 - 4.6, 0.45))
	if near and rng.randf() < 0.6:
		g.use("neon", pal["neon"] * 0.55)
		for i in [2, 3]:
			var p: Vector2 = edges[i]
			var q: Vector2 = edges[(i + 1) % edges.size()]
			var m := (p + q) * 0.5
			g.tube(Vector3(m.x, 6.0, m.y), Vector3(m.x, h * 0.82, m.y), 0.06, 4)
		# wrap balconies on the chamfer face
		var n := Vector2(1, 1).normalized()
		for k in 9:
			var y := 10.0 + 8.2 * float(k)
			if y > h1 - 4.0:
				break
			var c := Vector3((w * 0.5 - ch * 0.5), y, (d * 0.5 - ch * 0.5))
			g.use("concrete", Color(0.46, 0.45, 0.42))
			g.box(c + Vector3(0, -0.09, 0), Vector3(6.0, 0.18, 1.5))
			g.use("metal", Color(0.36, 0.38, 0.39))
			g.tube(c + Vector3(-3.0, 1.0, 0.75), c + Vector3(3.0, 1.0, 0.75), 0.04, 5)
			for i in 5:
				var x := -3.0 + 1.5 * float(i)
				g.box(c + Vector3(x, 0.5, 0.75), Vector3(0.05, 1.0, 0.05))
			g.use("facade_glass", Color(0.28, 0.4, 0.48))
			g.quad_n(c + Vector3(-2.8, 0.1, -0.7), c + Vector3(2.8, 0.1, -0.7),
				c + Vector3(2.8, 2.4, -0.7), c + Vector3(-2.8, 2.4, -0.7), Vector3(-1, 0, 0))
		Common.ac_field(g, w, d, 8.0, 3.2, 8, [1, 2], rng, Color(0.3, 0.4, 0.46))
		Common.pipes(g, w, d, h, rng)
		Common.rain_streaks(g, w, d, h, 2, rng, 8)
		Common.neon_dressing(g, w, d, h, [1, 2], rng, pal["neon"], 1)
		Common.commercial_dressing(g, w, d, h, h, 4, rng, pal, 1)
		_glass_elevator(g, w - 4.0, d - 4.0, h)
	# parking pods on the flat -Z face (face 2)
	var pk := Common.parking_pods(g, w, d, h, 2, 3.2, 1 if near else 0, rng, 4)
	info["platforms"].append_array(pk["platforms"])
	if near and not pk["lights"].is_empty():
		info["lights"].append(pk["lights"][0])
	elif not near:
		Common.parking_pods_far(g, w, d, h, 2, 3.2)
	var hooks := Common.bridge_hooks(g, w, d, h, 3, 1 if near else 0)
	info["platforms"].append_array(hooks)
	if near:
		Common.v4_furnace_grille(g, w, d, 1.8, rng)
		Common.roof_deck(g, w - 2.0, d - 2.0, h, pal["trim"], rng, 1, 4)
		Common.v4_twin_smokestacks(g, Vector3(-w * 0.12, h + 0.15, -d * 0.12), 3.8, 0.90, clampf(h * 0.22, 15.0, 25.0))
	else:
		Common.parapet(g, w - 2.0, d - 2.0, h, pal["trim"])


# --------------------------------------------------------------- style 5 ----
## Rooftop addition: 45-75 m old concrete block with a full fire escape,
## improvised containers / greenhouse / tanks on the roof, cables everywhere.
static func _roof_addition(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary, info: Dictionary) -> void:
	Common.ground_floor(g, w, d, pal["a"], pal["trim"], rng, true, 4.6, pal["neon"])
	var base_top := h * 0.9
	Common.tier_box(g, 0, 0, 4.6, base_top, w, d, pal["a"], 0.22, "facade_b")
	Common.floor_bands(g, 0, 0, w, d, 4.6, base_top, 3.1, pal["trim"], 1)
	Common.pilasters(g, 0, 0, w, d, 4.6, base_top, 6.0, pal["trim"], 0x5)
	Common.corner_trim(g, 0, 0, w, d, 4.6, base_top, pal["trim"])
	if near:
		var cols := maxi(2, int(w / 6.0))
		for f in 5:
			for c in cols:
				if (c + f) % 2 != 0:
					continue
				var x := -w * 0.5 + 2.3 + (w - 4.6) * float(c) / float(maxi(1, cols - 1))
				Common.balcony(g, w, d, 0, x, 7.5 + 9.3 * float(f), 3.0, 1.3,
					f % 4 == 1, f < 2, rng, Color(0.28, 0.38, 0.44))
		Common.ac_field(g, w, d, 7.0, 3.1, 12, [0, 2, 3], rng, Color(0.3, 0.4, 0.46))
		Common.pipes(g, w, d, base_top, rng)
		Common.rain_streaks(g, w, d, base_top, 0, rng, 14)
		_fire_escape(g, w, d, base_top, rng)
		Common.neon_dressing(g, w, d, base_top, [0, 2], rng, pal["neon"], 1)
		Common.commercial_dressing(g, w, d, base_top, base_top, 5, rng, pal, 1)
		# security grilles over the lowest shop windows
		for i in 4:
			Props.guard_grille(g, Vector3(-w * 0.3 + w * 0.2 * float(i), 2.6, d * 0.5),
				Vector3(0, 0, 1), 1.8, 1.6)
	var pk := Common.parking_pods(g, w, d, base_top, 3, 3.2, 1 if near else 0, rng, 2)
	info["platforms"].append_array(pk["platforms"])
	if near and not pk["lights"].is_empty():
		info["lights"].append(pk["lights"][0])
	elif not near:
		Common.parking_pods_far(g, w, d, base_top, 3, 3.2)
	# rooftop shantytown, always visible even at far LOD as silhouette blocks
	_shanty_roof(g, w, d, base_top, near, rng, pal)
	var hooks := Common.bridge_hooks(g, w, d, base_top, 1, 1 if near else 0)
	info["platforms"].append_array(hooks)
	if near:
		Common.v4_buttress_ribs(g, w, d, base_top, pal["trim"])
		Common.v4_furnace_grille(g, w, d, 1.8, rng)
		Common.v4_cooling_tower(g, Vector3(w * 0.18, base_top + 0.15, -d * 0.12), minf(w, d) * 0.20, clampf(h * 0.24, 12.0, 20.0))
		Common.parapet(g, w, d, base_top + 0.0, pal["trim"])


static func _fire_escape(g, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	var x := w * 0.5 + 0.9
	var z := -d * 0.28
	var floors := maxi(4, int((h - 5.0) / 3.1))
	floors = mini(floors, 12)
	g.use("metal", Color(0.24, 0.25, 0.26))
	for i in floors:
		var y := 5.0 + 3.1 * float(i)
		g.box(Vector3(x, y, z), Vector3(1.6, 0.12, 3.2))
		g.use("metal", Color(0.3, 0.31, 0.32))
		Common.rail_along(g, Vector3(x + 0.75, y + 0.1, z - 1.5), Vector3(x + 0.75, y + 0.1, z + 1.5), 1.0)
		Common.rail_along(g, Vector3(x - 0.75, y + 0.1, z - 1.5), Vector3(x - 0.75, y + 0.1, z + 1.5), 1.0)
		var dz := 2.4 if i % 2 == 0 else -2.4
		var a := Vector3(x, y + 0.1, z + dz * 0.5)
		var b := Vector3(x, y + 3.1, z - dz * 0.5)
		Props.flight(g, a, b, 1.2)
		g.use("metal", Color(0.24, 0.25, 0.26))
	# support brackets into the wall
	g.use("metal", Color(0.22, 0.23, 0.24))
	for i in floors:
		var y := 5.0 + 3.1 * float(i)
		g.tube(Vector3(w * 0.5, y, z), Vector3(x - 0.7, y, z), 0.06, 5)


static func _shanty_roof(g, w: float, d: float, h: float, near: bool,
		rng: RandomNumberGenerator, pal: Dictionary) -> void:
	# three container/shed volumes with ribbed walls
	var specs := [
		{"p": Vector3(-w * 0.24, 0, d * 0.12), "s": Vector3(6.0, 2.7, 2.9), "c": Color(0.32, 0.36, 0.34)},
		{"p": Vector3(w * 0.12, 0, -d * 0.2), "s": Vector3(4.6, 2.5, 3.2), "c": Color(0.38, 0.3, 0.26)},
		{"p": Vector3(w * 0.28, 0, d * 0.26), "s": Vector3(3.4, 2.3, 2.6), "c": Color(0.3, 0.33, 0.36)},
	]
	for si in specs.size():
		var sp: Dictionary = specs[si]
		var p: Vector3 = sp["p"] + Vector3(0, h + 0.15, 0)
		var s: Vector3 = sp["s"]
		g.use("facade_b", sp["c"])
		g.boxb(p, s)
		if near:
			g.use("metal", Color(0.26, 0.27, 0.27))
			var ribs := int(s.x / 0.42)
			for i in ribs:
				var x := p.x - s.x * 0.5 + 0.2 + float(i) * 0.42
				g.box(Vector3(x, p.y + s.y * 0.5, p.z + s.z * 0.5 + 0.03),
					Vector3(0.05, s.y * 0.94, 0.06))
				g.box(Vector3(x, p.y + s.y * 0.5, p.z - s.z * 0.5 - 0.03),
					Vector3(0.05, s.y * 0.94, 0.06))
			g.use("billboard_frame", Color(0.1, 0.11, 0.12))
			g.box(Vector3(p.x - s.x * 0.22, p.y + 1.0, p.z + s.z * 0.5 + 0.06), Vector3(0.9, 1.8, 0.06))
			g.use("neon", Color(1.0, 0.72, 0.35))
			g.box(Vector3(p.x + s.x * 0.18, p.y + s.y - 0.4, p.z + s.z * 0.5 + 0.06), Vector3(0.5, 0.08, 0.04))
			Props.ac_unit(g, Vector3(p.x + s.x * 0.5, p.y + 0.8, p.z), Vector3(1, 0, 0), false)
	# greenhouse: frame + translucent panels
	if near:
		var gp := Vector3(-w * 0.02, h + 0.15, -d * 0.3)
		g.use("metal", Color(0.3, 0.32, 0.33))
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				g.boxb(gp + Vector3(sx * 2.2, 0, sz * 1.7), Vector3(0.09, 2.2, 0.09))
		g.use("facade_glass", Color(0.35, 0.5, 0.52))
		for sx in [-1.0, 1.0]:
			g.quad_n(gp + Vector3(sx * 2.2, 0.2, -1.6), gp + Vector3(sx * 2.2, 0.2, 1.6),
				gp + Vector3(sx * 2.2, 2.1, 1.6), gp + Vector3(sx * 2.2, 2.1, -1.6), Vector3(sx, 0, 0))
		g.quad_n(gp + Vector3(-2.1, 2.15, -1.6), gp + Vector3(2.1, 2.15, -1.6),
			gp + Vector3(2.1, 2.15, 1.6), gp + Vector3(-2.1, 2.15, 1.6), Vector3.UP)
	# water tanks, solar heaters, dishes, antenna forest
	Common.water_tanks(g, Vector3(w * 0.05, h + 0.2, d * 0.34), 2, rng)
	for i in 3:
		Props.solar_heater(g, Vector3(-w * 0.3 + w * 0.12 * float(i), h + 0.3, -d * 0.34),
			0.4, 1.0, 2.0)
	Props.sat_dish(g, Vector3(w * 0.38, h + 0.4, 0.5), Vector3(0.7, 0, 0.7).normalized(), 0.9)
	Props.sat_dish(g, Vector3(w * 0.42, h + 0.4, -1.5), Vector3(0.9, 0, 0.3).normalized(), 0.7)
	Common.antenna(g, Vector3(-w * 0.4, h + 0.2, 0), 9.0, rng)
	# cables drooping over the edge
	g.use("metal", Color(0.15, 0.16, 0.17))
	for i in 2:
		var a := Vector3(w * 0.42, h + 0.4, -d * 0.1 + d * 0.2 * float(i))
		g.tube(a, a + Vector3(0.6, -h * 0.7, 0.1), 0.03, 4)
	# laundry lines on the roof
	if near:
		g.use("metal", Color(0.4, 0.4, 0.38))
		Props.clothesline(g, Vector3(-w * 0.4, h + 2.2, d * 0.36),
			Vector3(-w * 0.05, h + 2.2, d * 0.36), 0.0)


# ---------------------------------------------------------------- far LOD ---
## <= 800 triangles.  The silhouette has to line up with the near version:
## identical tier heights, identical parking-band rhythm, rooftop masses.
static func _far_building(g, w: float, d: float, h: float, style: int,
		rng: RandomNumberGenerator, pal: Dictionary, tpl: Dictionary = {}) -> void:
	match style:
		0:
			var h1 := h * 0.78
			g.use("facade_a", pal["a"])
			g.box(Vector3(0, (4.6 + h1) * 0.5, 0), Vector3(w, h1 - 4.6, d))
			g.use("facade_a", pal["a"].darkened(0.07))
			g.box(Vector3(0, (h1 + h) * 0.5, 0), Vector3(w - 3.0, h - h1, d - 2.0))
			_far_bands(g, tpl, w, d, h)
			_far_roof(g, w, d, h, 0, rng)
		1:
			var t1 := h * 0.52
			var t2 := h * 0.8
			g.use("facade_glass", pal["a"])
			g.box(Vector3(0, (4.6 + t1) * 0.5, 0), Vector3(w, t1 - 4.6, d))
			g.use("facade_glass", pal["a"].darkened(0.05))
			g.box(Vector3(0, (t1 + t2) * 0.5, 0), Vector3(w - 2.4, t2 - t1, d - 2.2))
			g.use("facade_glass", pal["a"].darkened(0.1))
			g.box(Vector3(0, (t2 + h) * 0.5, 0), Vector3(w - 4.2, h - t2, d - 3.0))
			_far_bands(g, tpl, w, d, h)
			_far_roof(g, w - 4.2, d - 3.0, h, 1, rng)
		2:
			var deck_h := 4.6
			var decks := clampi(int((h - 4.0) / deck_h), 6, 10)
			var top := 4.0 + deck_h * float(decks)
			if not tpl.is_empty() and float(tpl.get("deck_top", 0.0)) > 0.0:
				top = float(tpl["deck_top"]) * (h / float(tpl["h"]))
				decks = maxi(6, int(round((top - 4.0) / deck_h)))
			g.use("facade_b", pal["b"])
			g.box(Vector3(-w * 0.28, top * 0.5, -d * 0.24), Vector3(minf(10.0, w * 0.3), top, minf(9.0, d * 0.3)))
			g.use("concrete", Color(0.4, 0.39, 0.36))
			for k in decks + 1:
				g.box(Vector3(0, 4.0 + deck_h * float(k), 0), Vector3(w, 0.32, d))
			g.use("concrete", Color(0.34, 0.33, 0.31))
			for k in decks:
				var y := 4.0 + deck_h * float(k) + 1.15
				g.box(Vector3(0, y, d * 0.5 - 0.2), Vector3(w, 0.5, 0.22))
				g.box(Vector3(0, y, -d * 0.5 + 0.2), Vector3(w, 0.5, 0.22))
			g.use("metal", Color(0.34, 0.36, 0.38))
			g.box(Vector3(w * 0.5 + 2.6, top * 0.5, -d * 0.2), Vector3(2.6, top, 7.0))
			g.use("neon", Color(0.38, 0.68, 0.72))
			g.box(Vector3(w * 0.5 + 4.0, top * 0.5, -d * 0.2), Vector3(0.2, top * 0.5, 2.6))
			if h > top + 12.0:
				g.use("facade_a", pal["a"])
				g.box(Vector3(0, (top + h) * 0.5, 0), Vector3(w * 0.56, h - top, d * 0.56))
				g.use("facade_a", pal["a"].darkened(0.08))
				g.box(Vector3(0, (h * 0.78 + h) * 0.5, 0), Vector3(w * 0.56 - 2.0, h * 0.22, d * 0.56 - 1.5))
				Common.parking_pods_far(g, w * 0.56, d * 0.56, h, 1, 3.2, 2)
				_far_roof(g, w * 0.56 - 2.0, d * 0.56 - 1.5, h, 2, rng)
			else:
				_far_roof(g, w, d, top, 2, rng)
		3:
			var podium_h := minf(16.0, maxf(11.0, h * 0.26))
			if not tpl.is_empty() and float(tpl.get("podium_h", 0.0)) > 0.0:
				podium_h = float(tpl["podium_h"]) * (h / float(tpl["h"]))
			var tw := w * 0.54
			var td := d * 0.62
			g.use("facade_b", pal["a"])
			g.box(Vector3(0, (4.4 + podium_h) * 0.5, 0), Vector3(w, podium_h - 4.4, d))
			g.use("facade_glass", pal["a"].darkened(0.04))
			g.box(Vector3(0, (podium_h + h) * 0.5, 0), Vector3(tw, h - podium_h, td))
			_far_bands(g, tpl, w, d, h)
			g.use("billboard_frame", Color(0.07, 0.08, 0.09))
			g.box(Vector3(-w * 0.3, podium_h + 6.0, d * 0.5 + 0.2), Vector3(11.0, 4.5, 0.3))
			g.use("neon", pal["neon"])
			g.box(Vector3(-w * 0.3, podium_h + 7.4, d * 0.5 + 0.4), Vector3(8.0, 0.6, 0.1))
			_far_roof(g, tw, td, h, 3, rng)
		4:
			var h1 := h * 0.82
			var ch := minf(7.0, minf(w, d) * 0.28)
			var poly := PackedVector2Array([
				Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5),
				Vector2(w * 0.5, d * 0.5 - ch), Vector2(w * 0.5 - ch, d * 0.5),
				Vector2(-w * 0.5, d * 0.5)])
			g.use("facade_glass", pal["a"])
			g.prism(poly, 4.6, h1, true, false)
			g.use("facade_glass", pal["a"].darkened(0.06))
			g.prism(poly, h1, h, true, false)
			_far_bands(g, tpl, w, d, h)
			_far_roof(g, w - 2.0, d - 2.0, h, 4, rng)
		_:
			var base_top := h * 0.9
			g.use("facade_b", pal["a"])
			g.box(Vector3(0, (4.6 + base_top) * 0.5, 0), Vector3(w, base_top - 4.6, d))
			_far_bands(g, tpl, w, d, base_top)
			g.use("facade_b", Color(0.32, 0.36, 0.34))
			g.box(Vector3(-w * 0.24, base_top + 1.5, d * 0.12), Vector3(6.0, 3.0, 2.9))
			g.use("facade_b", Color(0.38, 0.3, 0.26))
			g.box(Vector3(w * 0.12, base_top + 1.4, -d * 0.2), Vector3(4.6, 2.8, 3.2))
			g.use("metal", Color(0.36, 0.38, 0.39))
			g.box(Vector3(w * 0.05, base_top + 2.0, d * 0.34), Vector3(3.4, 4.0, 3.4))
			g.use("facade_b", pal["b"])
			g.box(Vector3(w * 0.3, base_top + 1.2, d * 0.26), Vector3(3.4, 2.4, 2.6))
			_far_roof(g, w, d, base_top + 0.0, 5, rng)


static func _far_bands(g, tpl: Dictionary, w: float, d: float, h: float) -> void:
	if tpl.is_empty():
		return
	var sx := w / float(tpl["w"])
	var sy := h / float(tpl["h"])
	var sz := d / float(tpl["d"])
	g.use("billboard_frame", Color(0.16, 0.17, 0.18))
	for p in tpl.get("platforms", []):
		if String(p.get("kind", "")) != "parking_deck":
			continue
		var c: Vector3 = p["center"]
		var sz3: Vector3 = p["size"]
		g.box(Vector3(c.x * sx, c.y * sy + 1.35, c.z * sz),
			Vector3(maxf(sz3.x * sx, 0.5), 2.7, maxf(sz3.z * sz, 0.5)))


static func _far_roof(g, w: float, d: float, h: float, kind: int,
		rng: RandomNumberGenerator) -> void:
	# one low parapet ring (4 boxes), one or two roof masses, one mast
	g.use("concrete", Color(0.42, 0.41, 0.38))
	g.box(Vector3(0, h + 0.4, d * 0.5 - 0.2), Vector3(w, 0.8, 0.4))
	g.box(Vector3(0, h + 0.4, -d * 0.5 + 0.2), Vector3(w, 0.8, 0.4))
	g.box(Vector3(w * 0.5 - 0.2, h + 0.4, 0), Vector3(0.4, 0.8, d))
	g.box(Vector3(-w * 0.5 + 0.2, h + 0.4, 0), Vector3(0.4, 0.8, d))
	g.use("facade_b", Color(0.42, 0.4, 0.37))
	g.box(Vector3(-w * 0.2, h + 1.6, d * 0.15), Vector3(3.4, 2.8, 3.0))
	if kind == 0 or kind == 3:
		g.use("metal", Color(0.34, 0.35, 0.33))
		g.box(Vector3(w * 0.28, h + 2.2, d * 0.18), Vector3(2.2, 3.4, 2.2))
	elif kind == 5:
		g.use("metal", Color(0.34, 0.35, 0.33))
		g.box(Vector3(w * 0.3, h + 2.4, d * 0.2), Vector3(2.6, 3.6, 2.2))
	if kind == 0 or kind == 4:
		var sh_f := clampf(h * 0.22, 14.0, 24.0)
		for sxf in [-2.0, 2.0]:
			g.use("metal", Color(0.24, 0.26, 0.30))
			g.cyl(Vector3(-w * 0.16 + float(sxf), h, -d * 0.12), 0.92, sh_f, 8, false, false)
			g.use("neon", Color(1.0, 0.48, 0.14))
			g.cyl(Vector3(-w * 0.16 + float(sxf), h + sh_f - 0.5, -d * 0.12), 1.0, 0.4, 8, true, false)
	elif kind == 1:
		var rr_f := minf(w, d) * 0.26
		g.use("concrete", Color(0.58, 0.59, 0.63))
		g.sphere(Vector3(0, h + rr_f * 0.9, 0), rr_f * 0.88, 4, 8)
		g.use("neon", Color(1.0, 0.16, 0.20))
		g.box(Vector3(0, h + rr_f * 2.2, 0), Vector3(0.5, 0.5, 0.5))
	else:
		var cr_f := minf(w, d) * 0.20
		var ch_f := clampf(h * 0.20, 12.0, 22.0)
		g.use("concrete", Color(0.48, 0.47, 0.50))
		g.cyl(Vector3(-w * 0.15, h, -d * 0.12), cr_f, ch_f * 0.55, 10, false, false)
		g.cyl(Vector3(-w * 0.15, h + ch_f * 0.55, -d * 0.12), cr_f * 0.82, ch_f * 0.45, 10, false, false)
		g.use("neon", Color(1.0, 0.48, 0.14))
		g.cyl(Vector3(-w * 0.15, h + ch_f - 0.4, -d * 0.12), cr_f * 0.85, 0.35, 10, true, false)
	g.use("neon", pal_neon(rng))
	g.box(Vector3(w * 0.3, h + 3.0, d * 0.25), Vector3(0.5, 0.8, 0.5))


static func pal_neon(rng: RandomNumberGenerator) -> Color:
	return Common.hex(Common.NEON[rng.randi() % Common.NEON.size()])


# ---------------------------------------------------------- hero media -------
## A/B/C/river-adjacent lots need landmark-scale media, not another 3 m shop
## sign.  These are authored outside the cached template (absolute sizes, 25-80
## m up) so a 15x30..30x45 m board keeps its real-world size regardless of the
## lot's template scaling.

static func _near_hero_anchor(c: Vector3) -> bool:
	if c.z > 1400.0 and c.z < 2120.0 and absf(c.x) < 640.0:
		return true
	# the lower traffic line (y=62) also deserves a commercial face
	if c.z > 1850.0 and c.z < 2100.0 and absf(c.x) < 1400.0:
		return true
	return false


static func _panel_size(n: Vector3, w: float, h: float, depth: float) -> Vector3:
	return Vector3(absf(n.z) * w + absf(n.x) * depth, h,
		absf(n.x) * w + absf(n.z) * depth)


static func _hero_col(rng: RandomNumberGenerator) -> Color:
	var cols := [Color(0.82, 0.62, 0.3), Color(0.42, 0.62, 0.62),
		Color(0.62, 0.34, 0.48), Color(0.52, 0.46, 0.36),
		Color(0.58, 0.3, 0.27), Color(0.4, 0.58, 0.45),
		Color(0.5, 0.55, 0.75), Color(0.66, 0.45, 0.55)]
	return cols[rng.randi() % cols.size()] * rng.randf_range(0.4, 0.9)


static func _hero_board(g, wall: Vector3, n: Vector3, face_len: float,
		y: float, bw: float, bh: float, seed: int) -> bool:
	if g.budget_ok(260) == false:
		return false
	var t := Vector3(n.z, 0, -n.x)
	bw = minf(bw, face_len - 1.4)
	if bw < 8.0 or bh < 8.0:
		return false
	var c := wall + n * 0.8 + Vector3(0, y, 0)
	# dark housing
	g.use("billboard_frame", Color(0.06, 0.07, 0.08))
	g.box(c, _panel_size(n, bw + 1.6, bh + 1.6, 1.1))
	# support arms into the facade
	g.use("metal", Color(0.24, 0.26, 0.28))
	for sy in [-0.35, 0.35]:
		g.box(wall + n * 0.4 + Vector3(0, y + sy * bh, 0),
			_panel_size(n, 0.6, 0.6, 1.8))
	# screen: one continuous dark panel + a bold poster composition (bars,
	# ring, brand blocks), not a window-like cell grid
	var rr := RandomNumberGenerator.new()
	rr.seed = seed
	var main := _hero_col(rr)
	var accent := _hero_col(rr)
	var tw := (bw - 1.2) * 0.5
	var th := (bh - 1.2) * 0.5
	var pc := c + n * 0.57
	var corners := [
		pc - t * tw - Vector3(0, th, 0), pc + t * tw - Vector3(0, th, 0),
		pc + t * tw + Vector3(0, th, 0), pc - t * tw + Vector3(0, th, 0)]
	# One poster per board: explicit 0..1 UVs stop the billboard shader from
	# tiling its glyph field every 11 x 6.5 m (which made every board look like
	# the same white window grid).
	g.use("billboard_frame", main * 0.28)
	g.quad_uv(corners[0], corners[1], corners[2], corners[3], n,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	# lit border
	g.use("neon", main * 0.55)
	g.box(pc + Vector3(0, th, 0), _panel_size(n, bw - 0.6, 0.15, 0.05))
	g.box(pc - Vector3(0, th, 0), _panel_size(n, bw - 0.6, 0.15, 0.05))
	g.box(pc - t * tw, _panel_size(n, 0.15, bh - 0.6, 0.05))
	g.box(pc + t * tw, _panel_size(n, 0.15, bh - 0.6, 0.05))
	# poster: four layouts keyed by seed so a row of buildings never repeats
	# the same giant glyph composition
	var layout := seed % 4
	if layout == 0:
		g.use("neon", main)
		g.box(pc + t * (-tw * 0.34) + Vector3(0, th * 0.18, 0) + n * 0.06,
			_panel_size(n, bw * 0.13, bh * 0.62, 0.04))
		g.box(pc + t * (tw * 0.12) + Vector3(0, th * 0.32, 0) + n * 0.06,
			_panel_size(n, bw * 0.46, bh * 0.11, 0.04))
		g.use("neon", accent)
		var ring_c := pc + t * (tw * 0.38) + Vector3(0, th * 0.48, 0) + n * 0.07
		var ring_r := minf(bw, bh) * 0.16
		g.disc(ring_c, n, ring_r, 14)
		g.use("billboard_frame", Color(0.03, 0.03, 0.035))
		g.disc(ring_c + n * 0.02, n, ring_r * 0.62, 12)
	elif layout == 1:
		g.use("neon", main)
		g.disc(pc + t * (-tw * 0.28) + Vector3(0, th * 0.12, 0) + n * 0.07,
			n, minf(bw, bh) * 0.24, 16)
		g.use("neon", accent * 0.8)
		g.box(pc + t * (tw * 0.22) + Vector3(0, th * 0.52, 0) + n * 0.06,
			_panel_size(n, bw * 0.34, bh * 0.08, 0.04))
		g.box(pc + t * (tw * 0.18) + Vector3(0, th * 0.2, 0) + n * 0.06,
			_panel_size(n, bw * 0.24, bh * 0.06, 0.04))
		g.box(pc + t * (-tw * 0.05) + Vector3(0, -th * 0.3, 0) + n * 0.06,
			_panel_size(n, bw * 0.52, bh * 0.05, 0.04))
	elif layout == 2:
		g.use("neon", main)
		for i in 3:
			g.box(pc + Vector3(0, th * (0.5 - 0.32 * float(i)), 0) + n * 0.06,
				_panel_size(n, bw * (0.62 - 0.12 * float(i)), bh * 0.1, 0.04))
		g.use("neon", accent)
		g.box(pc + t * (tw * 0.42) + Vector3(0, -th * 0.2, 0) + n * 0.06,
			_panel_size(n, bw * 0.08, bh * 0.52, 0.04))
	else:
		g.use("neon", main)
		g.tube(pc + t * (-tw * 0.55) + Vector3(0, -th * 0.52, 0) + n * 0.06,
			pc + t * (tw * 0.5) + Vector3(0, th * 0.3, 0) + n * 0.06, 0.7, 6)
		g.tube(pc + t * (-tw * 0.55) + Vector3(0, th * 0.42, 0) + n * 0.06,
			pc + t * (tw * 0.5) + Vector3(0, -th * 0.35, 0) + n * 0.06, 0.55, 6)
		g.use("neon", accent)
		g.disc(pc + t * (tw * 0.5) + Vector3(0, -th * 0.62, 0) + n * 0.07,
			n, minf(bw, bh) * 0.1, 12)
	g.use("neon", accent * 0.9)
	g.box(pc + Vector3(0, -th * 0.72, 0) + n * 0.06,
		_panel_size(n, bw * 0.72, bh * 0.07, 0.04))
	g.box(pc + t * (tw * 0.22) + Vector3(0, -th * 0.56, 0) + n * 0.06,
		_panel_size(n, bw * 0.3, bh * 0.035, 0.04))
	g.use("neon", main * 0.5)
	g.box(c + Vector3(0, bh * 0.5 + 0.9, 0), _panel_size(n, bw + 0.2, 0.12, 0.06))
	return true


static func _hero_flow(g, corner: Vector3, y0: float, y1: float, seed: int) -> void:
	var rr := RandomNumberGenerator.new()
	rr.seed = seed
	var cols := [Color(0.82, 0.62, 0.3), Color(0.42, 0.62, 0.62),
		Color(0.62, 0.34, 0.48), Color(0.78, 0.72, 0.58)]
	var n := int((y1 - y0) / 2.2)
	for i in n:
		if not g.budget_ok(40):
			break
		g.use("neon", cols[i % cols.size()] * rr.randf_range(0.35, 0.8))
		g.box(corner + Vector3(0, y0 + 2.2 * float(i) + 1.1, 0),
			Vector3(0.26, 1.7, 0.26))


static func _hero_roof_ad(g, c: Vector3, w: float, d: float, h: float,
		n: Vector3, seed: int) -> void:
	if not g.budget_ok(190):
		return
	var face_len := d if absf(n.x) > 0.5 else w
	var bw := minf(18.0, face_len * 0.6)
	var bh := 6.0
	if bw < 9.0:
		return
	var base := c + n * ((w if absf(n.x) > 0.5 else d) * 0.5 - 0.6) + Vector3(0, h + 1.0, 0)
	g.use("metal", Color(0.22, 0.24, 0.26))
	for sx in [-0.35, 0.35]:
		g.box(base + Vector3(0, 2.0, 0) + Vector3(n.z, 0, -n.x) * (bw * sx),
			Vector3(0.18, 3.4, 0.18))
	_hero_board(g, base + Vector3(0, 2.2, 0), n, face_len, 0.0, bw, bh, seed)


static func _hero_media(c: Vector3, w: float, d: float, h: float, style: int,
		seed: int, budget: int) -> Dictionary:
	if h < 55.0 or budget < 300 or not _near_hero_anchor(c):
		return {}
	var g = Geom.new(seed ^ 0x2f6e1a3b, budget)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed ^ 0x51ed270b
	var made := 0
	# primary: face the start/route for buildings beside it; otherwise face
	# A (start) or the river depending on which side of the route we are on.
	var n: Vector3
	var wall: Vector3
	var face_len: float
	if absf(c.x) > 140.0:
		n = Vector3(-1.0 if c.x > 0.0 else 1.0, 0, 0)
		wall = c + n * (w * 0.5)
		face_len = d
	else:
		n = Vector3(0, 0, -1.0 if c.z > 1780.0 else 1.0)
		wall = c + n * (d * 0.5)
		face_len = w
	var szv := RandomNumberGenerator.new()
	szv.seed = seed ^ 0x6a09e667
	var bw := clampf(face_len * szv.randf_range(0.46, 0.72), 15.0, 30.0)
	var bh := clampf(h * szv.randf_range(0.24, 0.36), 24.0, 42.0)
	if h < 82.0:
		bh = clampf(h * szv.randf_range(0.22, 0.32), 18.0, 28.0)
	var y := clampf(45.0, 25.0 + bh * 0.5, maxf(25.0 + bh * 0.5, minf(78.0, h - bh * 0.5 - 5.0)))
	if _hero_board(g, wall, n, face_len, y, bw, bh, seed):
		made += 1
	# secondary board on the z face toward the start (A), so the same building
	# also reads as a billboard from the roof-camera / start-side view.  The
	# primary faces the route (x), which is what lower_street sees.
	if g.budget_ok(240):
		var n2 := Vector3(0, 0, -1.0 if c.z > 1780.0 else 1.0)
		var wall2 := c + n2 * (d * 0.5)
		var fl2 := w
		var bw2 := clampf(fl2 * 0.55, 14.0, 24.0)
		var bh2 := clampf(h * 0.22, 20.0, 32.0)
		var y2 := clampf(42.0, 25.0 + bh2 * 0.5, maxf(25.0 + bh2 * 0.5, minf(68.0, h - bh2 * 0.5 - 5.0)))
		if _hero_board(g, wall2, n2, fl2, y2, bw2, bh2, seed + 11):
			made += 1
	# corner light-flow spine
	if g.budget_ok(150):
		var t := Vector3(n.z, 0, -n.x)
		_hero_flow(g, wall + t * (face_len * 0.47) + n * 0.12, 10.0, minf(52.0, h - 5.0), seed + 3)
	# rooftop large ad facing the river/start
	if h > 62.0:
		_hero_roof_ad(g, c, w, d, h, n, seed + 5)
	# hero geometry is authored in WORLD metres (it deliberately does not scale
	# with the template), so commit with an identity xf; city_merge subtracts
	# the chunk origin and converts to units.
	var parts := g.commit(Vector3.ZERO)
	return {"parts": parts, "tris": g.count(), "boards": made}
