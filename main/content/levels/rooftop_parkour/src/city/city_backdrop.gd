extends RefCounted
## Static coarse LOD for city districts that are beyond the 1400 m streamed
## radius.  Bands are 500 m deep along Z and are toggled by the streamer so the
## same buildings are never drawn twice: a band appears only when it is more
## than ~1.4 km ahead of / behind the player.
##
## This is what makes the upper city readable from C roof (3–6 km away):
## ~1300 silhouette towers at 145–620 m, neon crowns, skybridges and a 660 m
## central-tower beacon, all in 1 draw call per band.

const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const ScreenBatch = preload("res://rooftop_parkour/src/city/screen_batch.gd")
const FarSkyline = preload("res://rooftop_parkour/src/city/far_skyline.gd")
const Landmarks = preload("res://rooftop_parkour/src/city/city_landmarks.gd")
const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY
const FAR_SHADER := preload("res://rooftop_parkour/src/city/gfx/city_far.gdshader")
const NEON := [
	Color(0.50, 0.20, 1.00), Color(0.16, 0.48, 1.00), Color(0.36, 0.26, 1.00),
	Color(0.58, 0.72, 1.00),
]

static func make_material(upper := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FAR_SHADER
	m.set_shader_parameter("upper_mode", 1.0 if upper else 0.0)
	m.set_shader_parameter("haze_color", Color(0.008, 0.009, 0.024) if upper else Color(0.005, 0.006, 0.010))
	m.set_shader_parameter("haze_top", Color(0.020, 0.016, 0.052) if upper else Color(0.010, 0.011, 0.018))
	m.set_shader_parameter("haze_start", 850.0)
	m.set_shader_parameter("haze_end", 4800.0)
	m.set_shader_parameter("lit_ratio", 0.29 if upper else 0.18)
	m.set_shader_parameter("emissive_boost", 1.15 if upper else 0.85)
	return m


# Adjacent levels use the same city lots and world orientation as parkour.
static func rooftop_view(origin_m: Vector3, include_central_tower: bool) -> Node3D:
	var view := Node3D.new()
	view.name = "ParkourCityBackdrop"
	view.position = -origin_m * U
	var skyline := build(make_material(true), make_material(false), include_central_tower)
	if not include_central_tower:
		# Above the landing pad, mirror the streamer visibility for the near bands.
		update_visibility(skyline["upper_bands"], skyline["lower_bands"], origin_m.z)
	view.add_child(skyline["upper_root"])
	view.add_child(skyline["lower_root"])
	view.add_child(FarSkyline.build())
	view.add_child(Landmarks.build(make_material(true)))
	return view


static func build(upper_material: Material, lower_material: Material = null,
		include_central_tower := true) -> Dictionary:
	if lower_material == null:
		lower_material = upper_material
	var upper_root := Node3D.new()
	upper_root.name = "UpperBackdrop"
	var upper_bands: Array = []
	var cuts := [3000.0, 3250.0, 3500.0, 3750.0, 4000.0, 4250.0, 4500.0, 4750.0, 5000.0, 5250.0, 5500.0, 5750.0, 6000.0]
	for i in cuts.size() - 1:
		var mi := _band_mesh(cuts[i], cuts[i + 1], "upper", upper_material, include_central_tower and i == cuts.size() - 2)
		mi.name = "UpperBand%d" % i
		upper_root.add_child(mi)
		upper_bands.append({"node": mi, "z0": cuts[i], "z1": cuts[i + 1]})
	var lower_root := Node3D.new()
	lower_root.name = "LowerBackdrop"
	var lower_bands: Array = []
	var lcuts := [0.0, 250.0, 500.0, 750.0, 1000.0, 1250.0, 1500.0, 1750.0, 2000.0]
	for i in lcuts.size() - 1:
		var mi := _band_mesh(lcuts[i], lcuts[i + 1], "lower", lower_material, false)
		mi.name = "LowerBand%d" % i
		lower_root.add_child(mi)
		lower_bands.append({"node": mi, "z0": lcuts[i], "z1": lcuts[i + 1]})
	return {"upper_root": upper_root, "upper_bands": upper_bands,
		"lower_root": lower_root, "lower_bands": lower_bands}


static func update_visibility(upper_bands: Array, lower_bands: Array, z_m: float) -> void:
	# Inside this distance the normal city streamer shows the detail buildings.
	for band: Dictionary in upper_bands:
		band["node"].visible = float(band["z0"]) >= z_m + 660.0
	for band: Dictionary in lower_bands:
		band["node"].visible = float(band["z1"]) <= z_m - 660.0


static func _band_mesh(z0: float, z1: float, zone: String, material: Material,
		with_central: bool) -> MeshInstance3D:
	var geos := {}
	var screens := ScreenBatch.new() if zone == "upper" else null
	var towers: Array = []
	var cz0 := int(floor((z0 - Lots.CITY_Z0) / Lots.CHUNK))
	var cz1 := int(floor((z1 - 1.0 - Lots.CITY_Z0) / Lots.CHUNK))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(z0 * 17.0 + (1 if zone == "upper" else 7))
	for cz in range(maxi(0, cz0), mini(Lots.CZ_COUNT - 1, cz1) + 1):
		if not Lots.is_active(0, cz):
			continue
		for cx in Lots.CX_COUNT:
			if not Lots.is_active(cx, cz):
				continue
			var plan := Lots.plan_chunk(cx, cz, 0)
			var lots: Array = plan["lots"]
			for lot in lots:
				var c: Vector3 = lot["center"]
				if c.z < z0 or c.z >= z1:
					continue
				_far_tower(geos, lot, rng, screens)
				towers.append(lot["center"])
	# a handful of suspended skybridges per band (silhouette only)
	var bridges := 0
	for i in towers.size():
		if bridges >= 52:
			break
		var ca: Vector3 = towers[i]
		var best := -1
		var bd := 185.0
		for j in range(i + 1, mini(towers.size(), i + 30)):
			var cb: Vector3 = towers[j]
			var dd := Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if dd < bd and dd > 18.0:
				bd = dd
				best = j
		if best < 0:
			continue
		var cb2: Vector3 = towers[best]
		var mid := (ca + cb2) * 0.5
		var yaw := atan2(-(cb2.z - ca.z), cb2.x - ca.x)
		var hash_y := absi(int(ca.x * 3.1 + ca.z * 1.7 + cb2.x + cb2.z))
		# A lower and an upper walkway per pair; the lower one is visible from
		# the river and from the traffic loop at ~64 m.
		var levels := 2 if zone == "upper" and bridges % 3 != 2 else 1
		for li in levels:
			var yy := 34.0 + float(hash_y % 110) + float(li) * 42.0
			if yy > 190.0:
				continue
			if not Lots.is_segment_clear_of_corridors(Vector2(ca.x, ca.z), Vector2(cb2.x, cb2.z), yy, 14.0, 20.0):
				continue
			_geo(geos, "concrete").add_box(Vector3(bd, 4.2, 6.2),
				Vector3(mid.x, yy, mid.z), yaw)
			_geo(geos, "glass").add_box(Vector3(bd * 0.94, 2.6, 4.4),
				Vector3(mid.x, yy + 0.2, mid.z), yaw)
			var cc: Color = NEON[bridges % NEON.size()]
			var perp := Vector3(sin(yaw), 0.0, cos(yaw)) * 3.4
			_geo(geos, "neon").add_box(Vector3(bd, 1.4, 0.7),
				Vector3(mid.x, yy - 2.4, mid.z) - perp, yaw, cc)
			_geo(geos, "neon").add_box(Vector3(bd, 1.4, 0.7),
				Vector3(mid.x, yy - 2.4, mid.z) + perp, yaw, cc)
			bridges += 1
			if bridges >= 52:
				break
	if with_central:
		_central_beacon(geos)
	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if not g.is_empty():
			parts.append({"mesh": g.build(), "xf": IDENTITY, "mat": mat})
	var merged := Merge.merge(parts, Vector3.ZERO, material, 0, 0.35)
	var mi := MeshInstance3D.new()
	mi.mesh = merged["mesh"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.set_meta("tris", merged["tris"])
	mi.set_meta("zone", zone)
	if screens != null:
		screens.commit(mi, "BackdropScreens")
	return mi


static func _far_tower(geos: Dictionary, lot: Dictionary, rng: RandomNumberGenerator,
		screens: ScreenBatch = null) -> void:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var zone := String(lot.get("zone", "upper"))
	if zone == "upper":
		var bank_t := clampf((c.z - 3000.0) / 1500.0, 0.0, 1.0)
		var min_h := lerpf(135.0, 210.0, smoothstep(0.0, 0.55, bank_t))
		h = maxf(h, min_h) * 1.24 * rng.randf_range(0.65, 1.65)
		if rng.randf() < 0.22:
			h *= rng.randf_range(1.40, 1.85)
	else:
		h = maxf(h, 95.0) * 1.15 * rng.randf_range(0.60, 1.55)
		if rng.randf() < 0.12:
			h *= rng.randf_range(1.30, 1.65)
	var bcol := Color(0.84, 0.86, 0.90)
	if zone == "upper":
		var accents := [
			Color(0.58, 0.80, 1.00), Color(0.46, 0.72, 0.98),
			Color(0.70, 0.88, 1.00), Color(0.56, 0.86, 0.96), Color(0.68, 0.76, 1.00),
		]
		bcol = accents[rng.randi() % accents.size()]
	var style := int(lot["style"])
	var mat := "facade_glass" if zone == "upper" else ("facade_b" if style >= 3 else "facade_a")
	var uvo := Vector2(rng.randf() * 140.0, rng.randf() * 90.0)
	var h1 := h * rng.randf_range(0.52, 0.70)
	var h2 := h - h1
	var g: Geo = _geo(geos, mat)
	var st := style % 8
	var top_w := fp.x * 0.78
	var top_d := fp.y * 0.78
	var top_y := h
	var top_cx := 0.0
	if st == 1 or st == 6:
		var rad := minf(fp.x, fp.y) * 0.44
		top_y = h * 0.96
		g.add_cylinder(rad, top_y, 14, c, bcol)
		_geo(geos, "roof").add_cylinder(rad * 0.94, 1.2, 14, c + Vector3(0, top_y, 0))
		top_w = rad * 1.5
		top_d = rad * 1.5
	elif st == 3:
		top_y = h * 0.84
		top_cx = -fp.x * 0.12
		top_w = fp.x * 0.64
		top_d = fp.y
		g.add_box(Vector3(top_w, top_y, top_d), c + Vector3(top_cx, top_y * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.52, h * 0.66, fp.y * 0.62), c + Vector3(fp.x * 0.24, h * 0.33, -fp.y * 0.16), 0.0, bcol, 1.0, uvo)
	elif st == 4:
		top_y = h * 0.94
		top_cx = -fp.x * 0.24
		top_w = fp.x * 0.42
		top_d = fp.y * 0.44
		g.add_box(Vector3(top_w, top_y, top_d), c + Vector3(top_cx, top_y * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.42, h * 0.80, fp.y * 0.44), c + Vector3(fp.x * 0.24, h * 0.40, 0), 0.0, bcol, 1.0, uvo)
		_geo(geos, "facade_glass").add_box(Vector3(fp.x * 0.36, 8.0, fp.y * 0.32), c + Vector3(0, h * 0.56, 0), 0.0, bcol, 1.0, uvo)
	elif st == 5:
		top_y = h
		top_w = fp.x * 0.72
		top_d = fp.y * 0.78
		g.add_box(Vector3(fp.x * 1.08, h * 0.86, fp.y * 0.52), c + Vector3(0, h * 0.43, 0), 0.0, bcol, 1.0, uvo)
		g.add_box(Vector3(top_w, h * 0.14, top_d), c + Vector3(0, h * 0.93, 0), 0.0, bcol, 1.0, uvo)
	elif st == 7:
		g.add_box(Vector3(fp.x * 0.76, h, fp.y * 0.76), c + Vector3(0, h * 0.5, 0), PI * 0.25, bcol, 1.0, uvo)
	else:
		g.add_box(Vector3(fp.x, h1, fp.y), c + Vector3(0, h1 * 0.5, 0), 0.0, bcol, 1.0, uvo)
		var f2 := fp * rng.randf_range(0.68, 0.86)
		g.add_box(Vector3(f2.x, h2, f2.y), c + Vector3(0, h1 + h2 * 0.5, 0), 0.0, bcol, 1.0, uvo)
		top_w = f2.x
		top_d = f2.y
	var f3 := Vector2(top_w, top_d) * rng.randf_range(0.45, 0.65)
	var pent_h := 12.0 + rng.randf_range(0.0, 22.0)
	var top_pos := c + Vector3(top_cx, top_y, 0.0)
	g.add_box(Vector3(f3.x, pent_h, f3.y), top_pos + Vector3(0, pent_h * 0.5 - 0.5, 0), 0.0, bcol, 1.0, uvo)
	_geo(geos, "roof").add_box(Vector3(f3.x * 0.92, 0.9, f3.y * 0.92), top_pos + Vector3(0, pent_h - 0.5, 0))
	if zone == "upper":
		var rc: Color = NEON[rng.randi() % NEON.size()]
		# Sleek illuminated glass lobby base + vertical fin ribs anchored flush on facade.
		if rng.randf() < 0.65:
			_geo(geos, "neon").add_box(Vector3(fp.x * 0.88, 6.0, 0.8),
				c + Vector3(0, 7.0, -fp.y * 0.5 - 0.35), 0.0, rc)
		if rng.randf() < 0.72:
			for vx2 in [-0.46, 0.46]:
				_geo(geos, "neon").add_box(Vector3(0.95, h * 0.78, 0.95),
					c + Vector3(fp.x * vx2, h * 0.44, -fp.y * 0.5 - 0.3), 0.0, rc)
		# Slim crown neon trim seated flush at penthouse perimeter (no floating slabs).
		if rng.randf() < 0.70:
			_geo(geos, "neon").add_box(Vector3(f3.x + 0.6, 1.1, f3.y + 0.6),
				top_pos + Vector3(0, pent_h - 0.8, 0), 0.0, rc)
	# Upper city mega-screens mapped on flush facade quads via ScreenBatch.
	if zone == "upper" and screens != null and h > 85.0 and rng.randf() < 0.78:
		var face_z := c.z - fp.y * 0.5 - 0.45
		var portrait := rng.randf() < 0.62
		var tex_key: String = ScreenBatch.PORTRAIT_KEYS[rng.randi() % ScreenBatch.PORTRAIT_KEYS.size()] \
			if portrait else ScreenBatch.WIDE_KEYS[rng.randi() % ScreenBatch.WIDE_KEYS.size()]
		var sw := clampf(fp.x * (0.56 if portrait else 0.84), 18.0, 74.0)
		var sh := sw * (1.85 if portrait else 0.58)
		sh = minf(sh, h * 0.62)
		var sy := clampf(h * rng.randf_range(0.36, 0.62), sh * 0.5 + 18.0, h - sh * 0.5 - 8.0)
		var off := rng.randf_range(-fp.x * 0.14, fp.x * 0.14)
		_geo(geos, "metal").add_box(Vector3(sw + 1.6, sh + 1.6, 0.9),
			Vector3(c.x + off, sy, face_z + 0.35), 0.0, Color(0.04, 0.06, 0.14))
		screens.add_panel(tex_key, Vector3(c.x + off, sy, face_z - 0.15) * U,
			Vector2(sw, sh) * U, Vector3(0, 0, -1), 2.15)
	if h > 320.0:
		var spit_h := rng.randf_range(20.0, 56.0)
		_geo(geos, "metal").add_box(Vector3(2.2, spit_h, 2.2),
			top_pos + Vector3(0, pent_h + spit_h * 0.5 - 0.5, 0))
		neon_geo_add(geos, top_pos + Vector3(0, pent_h + spit_h - 0.2, 0))


static func neon_geo_add(geos: Dictionary, p: Vector3) -> void:
	var g: Geo = _geo(geos, "neon")
	g.add_box(Vector3(1.4, 1.4, 1.4), p, 0.0, Color(1.0, 0.14, 0.08))


static func _central_beacon(geos: Dictionary) -> void:
	var c := Vector3(0, 0, 5450)
	var g: Geo = _geo(geos, "facade_glass")
	g.add_box(Vector3(86.0, 600.0, 86.0), c + Vector3(0, 300.0, 0), 0.0, Color(0.55, 0.80, 1.0))
	g.add_box(Vector3(62.0, 110.0, 62.0), c + Vector3(0, 655.0, 0), 0.0, Color(0.55, 0.80, 1.0))
	g.add_box(Vector3(38.0, 65.0, 38.0), c + Vector3(0, 742.0, 0), 0.0, Color(0.55, 0.80, 1.0))
	_geo(geos, "metal").add_box(Vector3(5.0, 120.0, 5.0), c + Vector3(0, 830.0, 0))
	var ng: Geo = _geo(geos, "neon")
	ng.add_box(Vector3(92.0, 7.0, 92.0), c + Vector3(0, 600.0, 0), 0.0, Color(0.26, 0.58, 1.00))
	# Concentric glowing crown rings matching Central spire (Tokyo Night blue / violet / pink).
	for ring_spec in [[692.0, 44.0, Color(0.26, 0.58, 1.00)], [726.0, 33.0, Color(0.64, 0.34, 1.00)], [758.0, 23.0, Color(1.00, 0.24, 0.68)]]:
		var ry := float(ring_spec[0])
		var rr := float(ring_spec[1])
		var rc: Color = ring_spec[2]
		ng.add_box(Vector3(rr * 2.0, 2.2, 2.2), c + Vector3(0, ry, -rr), 0.0, rc)
		ng.add_box(Vector3(rr * 2.0, 2.2, 2.2), c + Vector3(0, ry, rr), 0.0, rc)
		ng.add_box(Vector3(2.2, 2.2, rr * 2.0), c + Vector3(-rr, ry, 0), 0.0, rc)
		ng.add_box(Vector3(2.2, 2.2, rr * 2.0), c + Vector3(rr, ry, 0), 0.0, rc)
	ng.add_box(Vector3(10.0, 160.0, 10.0), c + Vector3(0, 880.0, 0), 0.0, Color(0.28, 0.60, 1.00))
	ng.add_box(Vector3(8.0, 560.0, 8.0), c + Vector3(0, 300.0, 0), 0.0, Color(1.00, 0.24, 0.68))
	# long beacon column: readable across the whole lower city
	ng.add_box(Vector3(22.0, 1500.0, 22.0), c + Vector3(0, 750.0, 0), 0.0, Color(0.26, 0.58, 1.00))


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]
