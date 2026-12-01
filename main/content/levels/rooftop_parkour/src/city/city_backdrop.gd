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
const IDENTITY := Transform3D.IDENTITY
const FAR_SHADER := preload("res://rooftop_parkour/src/city/gfx/city_far.gdshader")
const NEON := [
	Color(0.95, 0.68, 0.34), Color(0.20, 0.68, 0.64), Color(0.62, 0.20, 0.38),
	Color(0.92, 0.84, 0.70),
]

static func make_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FAR_SHADER
	m.set_shader_parameter("haze_color", Color(0.050, 0.062, 0.090))
	m.set_shader_parameter("haze_top", Color(0.09, 0.09, 0.15))
	m.set_shader_parameter("haze_start", 700.0)
	m.set_shader_parameter("haze_end", 4300.0)
	m.set_shader_parameter("lit_ratio", 0.13)
	m.set_shader_parameter("emissive_boost", 0.30)
	return m


static func build(material: Material) -> Dictionary:
	var upper_root := Node3D.new()
	upper_root.name = "UpperBackdrop"
	var upper_bands: Array = []
	var cuts := [3000.0, 3250.0, 3500.0, 3750.0, 4000.0, 4250.0, 4500.0, 4750.0, 5000.0, 5250.0, 5500.0, 5750.0, 6000.0]
	for i in cuts.size() - 1:
		var mi := _band_mesh(cuts[i], cuts[i + 1], "upper", material, i == cuts.size() - 2)
		mi.name = "UpperBand%d" % i
		upper_root.add_child(mi)
		upper_bands.append({"node": mi, "z0": cuts[i], "z1": cuts[i + 1]})
	var lower_root := Node3D.new()
	lower_root.name = "LowerBackdrop"
	var lower_bands: Array = []
	var lcuts := [0.0, 250.0, 500.0, 750.0, 1000.0, 1250.0, 1500.0, 1750.0, 2000.0]
	for i in lcuts.size() - 1:
		var mi := _band_mesh(lcuts[i], lcuts[i + 1], "lower", material, false)
		mi.name = "LowerBand%d" % i
		lower_root.add_child(mi)
		lower_bands.append({"node": mi, "z0": lcuts[i], "z1": lcuts[i + 1]})
	return {"upper_root": upper_root, "upper_bands": upper_bands,
		"lower_root": lower_root, "lower_bands": lower_bands}


static func _band_mesh(z0: float, z1: float, zone: String, material: Material,
		with_central: bool) -> MeshInstance3D:
	var geos := {}
	var towers: Array = []
	var cz0 := int(floor((z0 - Lots.CITY_Z0) / Lots.CHUNK))
	var cz1 := int(floor((z1 - 1.0 - Lots.CITY_Z0) / Lots.CHUNK))
	var neon_geo: Geo = _geo(geos, "neon")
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
				_far_tower(geos, lot, rng)
				towers.append(lot["center"])
	# a handful of suspended skybridges per band (silhouette only)
	var bridges := 0
	for i in towers.size():
		if bridges >= 18:
			break
		var ca: Vector3 = towers[i]
		var best := -1
		var bd := 150.0
		for j in range(i + 1, mini(towers.size(), i + 24)):
			var cb: Vector3 = towers[j]
			var dd := Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if dd < bd and dd > 20.0:
				bd = dd
				best = j
		if best < 0:
			continue
		var cb2: Vector3 = towers[best]
		var mid := (ca + cb2) * 0.5
		var yaw := atan2(-(cb2.z - ca.z), cb2.x - ca.x)
		var yy := 55.0 + float(absi(int(ca.x + ca.z)) % 150)
		_geo(geos, "concrete").add_box(Vector3(bd, 4.0, 6.0), Vector3(mid.x, yy, mid.z), yaw)
		_geo(geos, "neon").add_box(Vector3(bd, 0.5, 0.5), Vector3(mid.x, yy - 2.4, mid.z), yaw, NEON[bridges % NEON.size()])
		bridges += 1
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
	return mi


static func _far_tower(geos: Dictionary, lot: Dictionary, rng: RandomNumberGenerator) -> void:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var zone := String(lot.get("zone", "upper"))
	if zone == "upper":
		h = maxf(h, 185.0) * 1.18 * rng.randf_range(0.55, 1.55)
		if rng.randf() < 0.16:
			h *= rng.randf_range(1.45, 1.95)
	else:
		h = maxf(h, 95.0) * 1.15 * rng.randf_range(0.60, 1.55)
		if rng.randf() < 0.12:
			h *= rng.randf_range(1.30, 1.65)
	var style := int(lot["style"])
	var mat := "facade_glass" if (style == 1 or style == 7) else ("facade_b" if style >= 3 else "facade_a")
	var uvo := Vector2(rng.randf() * 140.0, rng.randf() * 90.0)
	var h1 := h * rng.randf_range(0.52, 0.70)
	var h2 := h - h1
	var g: Geo = _geo(geos, mat)
	var st := style % 8
	if st == 1 or st == 6:
		g.add_cylinder(minf(fp.x, fp.y) * 0.42, h * 0.96, 14, c, Color.WHITE)
		_geo(geos, "roof").add_cylinder(minf(fp.x, fp.y) * 0.44, 1.6, 14, c + Vector3(0, h * 0.96, 0))
	elif st == 3:
		g.add_box(Vector3(fp.x * 0.62, h * 0.80, fp.y), c + Vector3(-fp.x * 0.12, h * 0.40, 0), 0.0, Color.WHITE, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.5, h * 0.62, fp.y * 0.6), c + Vector3(fp.x * 0.26, h * 0.31, -fp.y * 0.18), 0.0, Color.WHITE, 1.0, uvo)
	elif st == 4:
		g.add_box(Vector3(fp.x * 0.42, h * 0.9, fp.y * 0.42), c + Vector3(-fp.x * 0.24, h * 0.45, 0), 0.0, Color.WHITE, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.42, h * 0.76, fp.y * 0.42), c + Vector3(fp.x * 0.24, h * 0.38, 0), 0.0, Color.WHITE, 1.0, uvo)
	elif st == 5:
		g.add_box(Vector3(fp.x * 1.15, h * 0.84, fp.y * 0.45), c + Vector3(0, h * 0.42, 0), 0.0, Color.WHITE, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.7, h * 0.14, fp.y * 0.8), c + Vector3(0, h * 0.91, 0), 0.0, Color.WHITE, 1.0, uvo)
	elif st == 7:
		g.add_box(Vector3(fp.x * 0.72, h, fp.y * 0.72), c + Vector3(0, h * 0.5, 0), PI * 0.25, Color.WHITE, 1.0, uvo)
	else:
		g.add_box(Vector3(fp.x, h1, fp.y), c + Vector3(0, h1 * 0.5, 0), 0.0, Color.WHITE, 1.0, uvo)
		var f2 := fp * rng.randf_range(0.68, 0.86)
		g.add_box(Vector3(f2.x, h2, f2.y), c + Vector3(0, h1 + h2 * 0.5, 0), 0.0, Color.WHITE, 1.0, uvo)
	var f3 := fp * rng.randf_range(0.42, 0.62)
	g.add_box(Vector3(f3.x, 14.0 + rng.randf_range(0, 26), f3.y),
		c + Vector3(0, h + 8.0, 0), 0.0, Color.WHITE, 1.0, uvo)
	_geo(geos, "roof").add_box(Vector3(fp.x * 0.9, 0.8, fp.y * 0.9), c + Vector3(0, h + 0.4, 0))
	if h > 180.0 and rng.randf() < 0.32:
		var cc: Color = NEON[rng.randi() % NEON.size()]
		_geo(geos, "neon").add_box(Vector3(fp.x + 1.2, 0.35, 0.55),
			c + Vector3(0, h - 2.4, fp.y * 0.5 + 0.5), 0.0, cc)
		_geo(geos, "neon").add_box(Vector3(fp.x + 1.2, 0.35, 0.55),
			c + Vector3(0, h - 2.4, -fp.y * 0.5 - 0.5), 0.0, cc)
		_geo(geos, "neon").add_box(Vector3(0.55, 0.35, fp.y + 1.2),
			c + Vector3(fp.x * 0.5 + 0.5, h - 2.4, 0), 0.0, cc)
		if rng.randf() < 0.28:
			_geo(geos, "neon").add_box(Vector3(2.0, h * rng.randf_range(0.22, 0.42), 2.0),
				c + Vector3(fp.x * 0.5, h * 0.30, fp.y * 0.5), 0.0, cc)
	if h > 320.0:
		_geo(geos, "metal").add_box(Vector3(2.4, rng.randf_range(18, 50), 2.4),
			c + Vector3(0, h + 30.0, 0))
		neon_geo_add(geos, c + Vector3(0, h + 52.0, 0))


static func neon_geo_add(geos: Dictionary, p: Vector3) -> void:
	var g: Geo = _geo(geos, "neon")
	g.add_box(Vector3(1.4, 1.4, 1.4), p, 0.0, Color(1.0, 0.14, 0.08))


static func _central_beacon(geos: Dictionary) -> void:
	var c := Vector3(0, 0, 5450)
	var g: Geo = _geo(geos, "facade_glass")
	g.add_box(Vector3(86.0, 600.0, 86.0), c + Vector3(0, 300.0, 0))
	g.add_box(Vector3(62.0, 110.0, 62.0), c + Vector3(0, 655.0, 0))
	g.add_box(Vector3(38.0, 50.0, 38.0), c + Vector3(0, 735.0, 0))
	_geo(geos, "metal").add_box(Vector3(5.0, 110.0, 5.0), c + Vector3(0, 815.0, 0))
	var ng: Geo = _geo(geos, "neon")
	ng.add_box(Vector3(92.0, 7.0, 92.0), c + Vector3(0, 600.0, 0), 0.0, Color(0.1, 0.9, 1.0))
	ng.add_box(Vector3(10.0, 160.0, 10.0), c + Vector3(0, 880.0, 0), 0.0, Color(0.25, 0.95, 1.0))
	ng.add_box(Vector3(8.0, 560.0, 8.0), c + Vector3(0, 300.0, 0), 0.0, Color(1.0, 0.22, 0.6))
	# long beacon column: readable across the whole lower city
	ng.add_box(Vector3(22.0, 1500.0, 22.0), c + Vector3(0, 750.0, 0), 0.0, Color(0.18, 0.9, 1.0))


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]
