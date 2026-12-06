extends RefCounted
## Static coarse LOD for city districts beyond the streamed radius, plus shared
## metropolis view (`rooftop_view`) used by `roof_entry` and `antenna_plaza`.
##
## Combines:
##   - V5 Upper City ("Twin-Star Bay Helical Skyport"): Helical twisted skyscrapers,
##     parabolic sail spires, cylindrical bio-garden eco-towers, crystal shards,
##     supertall sky-portals, suspended skybridges, multi-face & L-corner giant LED
##     advertisement curtains (`ScreenBatch` + `billboard_frame`), and flowing neon!
##   - V4 Lower City ("Subterranean Furnace Steam City"): Stepped brutalist concrete
##     & refractory brick bastions, hyperbolic geothermal cooling towers, twin exhaust
##     smokestacks, spherical radome turrets, recessed molten-orange furnace louvers,
##     and cross-street black-iron steam-pipe truss bridges!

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
	Color(0.14, 0.86, 1.00), # Ice Cyan
	Color(1.00, 0.24, 0.66), # Cyber Magenta
	Color(1.00, 0.76, 0.34), # Champagne Gold
	Color(0.24, 0.58, 1.00), # Electric Sapphire
	Color(0.14, 0.94, 0.78), # Bioluminescent Emerald-Teal
]
const LOWER_NEON := [
	Color(1.00, 0.48, 0.14), # Molten Furnace Orange
	Color(1.00, 0.18, 0.24), # Industrial Crimson Alert
	Color(1.00, 0.70, 0.28), # Sodium Amber
]


static func make_material(upper := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FAR_SHADER
	m.set_shader_parameter("upper_mode", 1.0 if upper else 0.0)
	m.set_shader_parameter("haze_color", Color(0.014, 0.022, 0.064) if upper else Color(0.016, 0.014, 0.022))
	m.set_shader_parameter("haze_top", Color(0.032, 0.046, 0.118) if upper else Color(0.028, 0.024, 0.038))
	m.set_shader_parameter("haze_start", 1850.0)
	m.set_shader_parameter("haze_end", 9200.0)
	m.set_shader_parameter("lit_ratio", 0.31 if upper else 0.20)
	m.set_shader_parameter("emissive_boost", 1.22 if upper else 0.96)
	return m


# Adjacent levels (`roof_entry`, `antenna_plaza`) use the same city lots and world orientation.
static func rooftop_view(origin_m: Vector3, include_central_tower: bool) -> Node3D:
	var view := Node3D.new()
	view.name = "ParkourCityBackdrop"
	if "--rooftop-capture" in OS.get_cmdline_user_args():
		view.tree_entered.connect(func() -> void:
			var cs := view.get_tree().current_scene
			if cs != null:
				cs.set_meta(&"skip_shader_warmup", true), CONNECT_ONE_SHOT)
	view.position = -origin_m * U
	var skyline := build(make_material(true), make_material(false), include_central_tower)
	if not include_central_tower:
		update_visibility(skyline["upper_bands"], skyline["lower_bands"], origin_m.z)
	view.add_child(skyline["upper_root"])
	view.add_child(skyline["lower_root"])
	view.add_child(FarSkyline.build())
	view.add_child(Landmarks.build(make_material(true)))
	var abyss := MeshInstance3D.new()
	abyss.name = "NightHarborAbyss"
	var apm := PlaneMesh.new()
	apm.size = Vector2(64000.0 * U, 64000.0 * U)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.010, 0.013, 0.028)
	amat.roughness = 0.18
	amat.metallic = 0.35
	abyss.mesh = apm
	abyss.material_override = amat
	abyss.position = Vector3(0.0, -1.5 * U, 3000.0 * U)
	abyss.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(abyss)
	return view


static func build(upper_material: Material, lower_material: Material = null,
		include_central_tower := true, stream_mask: Texture2D = null,
		include_upper := true) -> Dictionary:
	if lower_material == null:
		lower_material = upper_material
	if stream_mask != null:
		for material: ShaderMaterial in [upper_material, lower_material]:
			if material != null:
				material.set_shader_parameter("use_stream_mask", true)
				material.set_shader_parameter("stream_mask", stream_mask)
	var upper_root := Node3D.new()
	upper_root.name = "UpperBackdrop"
	var upper_bands: Array = []
	if include_upper:
		var cuts := [3000.0, 3250.0, 3500.0, 3750.0, 4000.0, 4250.0, 4500.0, 4750.0, 5000.0, 5250.0, 5500.0, 5750.0, 6000.0]
		for i in cuts.size() - 1:
			var mi := _band_mesh(cuts[i], cuts[i + 1], "upper", upper_material, include_central_tower and i == cuts.size() - 2, stream_mask)
			mi.name = "UpperBand%d" % i
			upper_root.add_child(mi)
			upper_bands.append({"node": mi, "z0": cuts[i], "z1": cuts[i + 1]})
	else:
		upper_root.visible = false
	var lower_root := Node3D.new()
	lower_root.name = "LowerBackdrop"
	var lower_bands: Array = []
	var lcuts := [0.0, 250.0, 500.0, 750.0, 1000.0, 1250.0, 1500.0, 1750.0, 2000.0]
	for i in lcuts.size() - 1:
		var mi := _band_mesh(lcuts[i], lcuts[i + 1], "lower", lower_material, false, stream_mask)
		mi.name = "LowerBand%d" % i
		lower_root.add_child(mi)
		lower_bands.append({"node": mi, "z0": lcuts[i], "z1": lcuts[i + 1]})
	return {"upper_root": upper_root, "upper_bands": upper_bands,
		"lower_root": lower_root, "lower_bands": lower_bands}


static func update_visibility(upper_bands: Array, lower_bands: Array, z_m: float, cam_fwd_z := 0.0) -> void:
	var is_sw := RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe")
	if is_sw:
		var max_uz := maxf(z_m + 1260.0, 3510.0)
		for band: Dictionary in upper_bands:
			var z0 := float(band["z0"])
			var vis := z0 >= z_m + 600.0 and z0 < max_uz
			var nd := band["node"] as Node3D
			nd.visible = vis
			if vis:
				var bs := nd.get_node_or_null("BackdropScreens") as Node3D
				if bs != null:
					bs.visible = (z0 - z_m) <= 1680.0
		for band: Dictionary in lower_bands:
			var z1 := float(band["z1"])
			band["node"].visible = (cam_fwd_z <= 0.42) and (z1 <= z_m - 600.0) and (z1 >= z_m - 1260.0)
		return
	for band: Dictionary in upper_bands:
		band["node"].visible = float(band["z0"]) >= z_m + 640.0
	for band: Dictionary in lower_bands:
		band["node"].visible = (cam_fwd_z <= 0.65) and (float(band["z1"]) <= z_m - 640.0)


static func _with_seed(c: Color, sa: float) -> Color:
	return Color(c.r, c.g, c.b, sa)


static func _band_mesh(z0: float, z1: float, zone: String, material: Material,
		with_central: bool, stream_mask: Texture2D) -> MeshInstance3D:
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

	# Cross-street bridges: V5 champagne-sapphire skybridges in Upper City;
	# V4 heavy black-iron twin geothermal steam-pipe bridges in Lower City!
	var bridges := 0
	var max_bridges := 56 if zone == "upper" else 38
	for i in towers.size():
		if bridges >= max_bridges:
			break
		var ca: Vector3 = towers[i]
		var best := -1
		var bd := 185.0 if zone == "upper" else 145.0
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
		var sa := clampf(0.05 + 0.90 * float(hash_y % 97) / 97.0, 0.03, 0.97)
		var levels := 2 if zone == "upper" and bridges % 3 != 2 else 1
		for li in levels:
			var yy := (38.0 + float(hash_y % 112) + float(li) * 44.0) if zone == "upper" else (24.0 + float(hash_y % 58))
			if yy > (195.0 if zone == "upper" else 92.0):
				continue
			if zone == "lower" and Lots.ROUTE_RECT.grow(65.0).has_point(Vector2(mid.x, mid.z)):
				continue
			if not Lots.is_segment_clear_of_corridors(Vector2(ca.x, ca.z), Vector2(cb2.x, cb2.z), yy, 14.0, 20.0):
				continue
			var perp := Vector3(sin(yaw), 0.0, cos(yaw))
			if zone == "upper":
				var cc := _with_seed(NEON[bridges % NEON.size()], sa)
				_geo(geos, "metal").add_box(Vector3(bd, 1.4, 6.8),
					Vector3(mid.x, yy - 1.6, mid.z), yaw, _with_seed(Color(0.76, 0.74, 0.68), sa))
				_geo(geos, "facade_glass").add_box(Vector3(bd * 0.96, 3.8, 5.2),
					Vector3(mid.x, yy + 0.8, mid.z), yaw, _with_seed(Color(0.58, 0.82, 1.00), sa))
				_geo(geos, "neon").add_box(Vector3(bd, 0.85, 0.65),
					Vector3(mid.x, yy - 1.8, mid.z) - perp * 3.4, yaw, cc)
				_geo(geos, "neon").add_box(Vector3(bd, 0.85, 0.65),
					Vector3(mid.x, yy - 1.8, mid.z) + perp * 3.4, yaw, cc)
			else:
				# V4 Heavy black-iron Warren truss + twin insulated steam pipes + glowing orange manifold!
				var iron := _with_seed(Color(0.24, 0.26, 0.30), sa)
				var fcol := _with_seed(LOWER_NEON[bridges % LOWER_NEON.size()], sa)
				_geo(geos, "metal").add_box(Vector3(bd, 3.2, 4.4),
					Vector3(mid.x, yy, mid.z), yaw, iron)
				_geo(geos, "metal").add_box(Vector3(bd, 1.35, 1.35),
					Vector3(mid.x, yy + 2.3, mid.z) - perp * 1.35, yaw, _with_seed(Color(0.36, 0.37, 0.40), sa))
				_geo(geos, "metal").add_box(Vector3(bd, 1.35, 1.35),
					Vector3(mid.x, yy + 2.3, mid.z) + perp * 1.35, yaw, _with_seed(Color(0.36, 0.37, 0.40), sa))
				_geo(geos, "neon").add_box(Vector3(5.2, 1.6, 4.8),
					Vector3(mid.x, yy + 2.2, mid.z), yaw, fcol)
			bridges += 1
			if bridges >= max_bridges:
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
		screens.commit(mi, "BackdropScreens", stream_mask)
	return mi


static func _far_tower(geos: Dictionary, lot: Dictionary, rng: RandomNumberGenerator,
		screens: ScreenBatch = null) -> void:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var zone := String(lot.get("zone", "upper"))
	var sa := rng.randf_range(0.03, 0.97)
	var uvo := Vector2(rng.randf() * 140.0, rng.randf() * 90.0)
	var raw_style := int(lot["style"])

	if zone == "lower":
		# ---------------- V4 Subterranean Furnace Steam City Backdrop ----------------
		h = maxf(h, 88.0) * 1.12 * rng.randf_range(0.62, 1.50)
		if rng.randf() < 0.14:
			h *= rng.randf_range(1.25, 1.55)
		var st_l := raw_style % 6
		var lmat := "facade_b" if (st_l == 1 or st_l == 3 or st_l == 5) else "facade_a"
		var lcol := _with_seed(Color(0.84, 0.84, 0.88), sa)
		var con_col := _with_seed(Color(0.68, 0.67, 0.70), sa)
		var iron_col := _with_seed(Color(0.30, 0.32, 0.36), sa)
		var furnace_c := _with_seed(Color(1.00, 0.48, 0.14), sa)
		var alert_c := _with_seed(Color(1.00, 0.18, 0.24), sa)

		var gl: Geo = _geo(geos, lmat)
		var gcon: Geo = _geo(geos, "concrete")
		var gmet: Geo = _geo(geos, "metal")
		var gnn: Geo = _geo(geos, "neon")

		# Stepped brutalist fortress massing + heavy buttress ribs
		var h1_l := h * rng.randf_range(0.56, 0.72)
		var h2_l := h - h1_l
		gl.add_box(Vector3(fp.x, h1_l, fp.y), c + Vector3(0, h1_l * 0.5, 0), 0.0, lcol, 1.0, uvo)
		var f2_l := fp * rng.randf_range(0.70, 0.86)
		gl.add_box(Vector3(f2_l.x, h2_l, f2_l.y), c + Vector3(0, h1_l + h2_l * 0.5, 0), 0.0, lcol, 1.0, uvo)
		_geo(geos, "roof").add_box(Vector3(f2_l.x * 0.94, 1.0, f2_l.y * 0.94), c + Vector3(0, h, 0), 0.0, con_col)
		for sx in [-0.38, 0.38]:
			gcon.add_box(Vector3(2.4, h1_l * 0.88, 2.2), c + Vector3(fp.x * float(sx), h1_l * 0.44, fp.y * 0.5 + 0.6), 0.0, con_col)

		# Recessed molten-orange blast-furnace heat-sink grill at base!
		if rng.randf() < 0.55:
			gnn.add_box(Vector3(fp.x * 0.66, 3.6, 0.6), c + Vector3(0, 5.2, fp.y * 0.5 + 0.35), 0.0, furnace_c)
			gnn.add_box(Vector3(fp.x * 0.66, 3.6, 0.6), c + Vector3(0, 5.2, -fp.y * 0.5 - 0.35), 0.0, furnace_c)

		# V4 Industrial Crown Landmarks: Hyperbolic Cooling Tower / Twin Smokestacks / Radome Bastion
		var v4_pick := rng.randi() % 5
		if v4_pick == 0 and minf(f2_l.x, f2_l.y) >= 18.0:
			var cr := minf(f2_l.x, f2_l.y) * 0.34
			var ch := clampf(h * 0.28, 18.0, 38.0)
			gcon.add_cylinder(cr, ch * 0.46, 12, c + Vector3(0, h, 0), con_col)
			gcon.add_cylinder(cr * 0.75, ch * 0.32, 12, c + Vector3(0, h + ch * 0.46, 0), con_col)
			gcon.add_cylinder(cr * 0.88, ch * 0.22, 12, c + Vector3(0, h + ch * 0.78, 0), con_col)
			gnn.add_cylinder(cr * 0.80, 0.9, 10, c + Vector3(0, h + ch - 0.4, 0), furnace_c)
		elif v4_pick == 1:
			var sh_s := clampf(h * 0.36, 22.0, 48.0)
			for sx2 in [-3.8, 3.8]:
				gmet.add_cylinder(1.8, sh_s, 10, c + Vector3(float(sx2), h, 0), iron_col)
				gnn.add_cylinder(1.95, 0.9, 10, c + Vector3(float(sx2), h + sh_s - 1.2, 0), furnace_c)
				gnn.add_box(Vector3(1.2, 1.2, 1.2), c + Vector3(float(sx2), h + sh_s + 0.6, 0), 0.0, alert_c)
		elif v4_pick == 2:
			var rr := minf(f2_l.x, f2_l.y) * 0.28
			gcon.add_cylinder(rr, rr * 0.75, 10, c + Vector3(0, h, 0), con_col)
			gcon.add_cylinder(rr * 0.72, rr * 0.55, 10, c + Vector3(0, h + rr * 0.75, 0), con_col)
			gnn.add_box(Vector3(1.3, 1.3, 1.3), c + Vector3(0, h + rr * 1.35, 0), 0.0, alert_c)
		else:
			var mast_h := rng.randf_range(14.0, 32.0)
			gmet.add_box(Vector3(1.6, mast_h, 1.6), c + Vector3(0, h + mast_h * 0.5, 0), 0.0, iron_col)
			gnn.add_box(Vector3(1.2, 1.2, 1.2), c + Vector3(0, h + mast_h, 0), 0.0, alert_c)
		return

	# ---------------- V5 Twin-Star Bay Helical Skyport Backdrop ----------------
	var bank_t := clampf((c.z - 3000.0) / 1500.0, 0.0, 1.0)
	var min_h := lerpf(142.0, 220.0, smoothstep(0.0, 0.55, bank_t))
	h = maxf(h, min_h) * 1.25 * rng.randf_range(0.68, 1.66)
	if rng.randf() < 0.24:
		h *= rng.randf_range(1.38, 1.82)

	var accents := [
		Color(0.58, 0.82, 1.00), Color(0.46, 0.74, 0.98),
		Color(0.72, 0.88, 1.00), Color(0.56, 0.88, 0.96), Color(0.74, 0.78, 1.00),
	]
	var bcol := _with_seed(accents[rng.randi() % accents.size()], sa)
	var champ := _with_seed(Color(0.78, 0.75, 0.68), sa)
	var rc := _with_seed(NEON[rng.randi() % NEON.size()], sa)
	var rc2 := _with_seed(NEON[(rng.randi() + 2) % NEON.size()], sa)

	var g: Geo = _geo(geos, "facade_glass")
	var g_mt: Geo = _geo(geos, "metal")
	var g_nn: Geo = _geo(geos, "neon")
	var g_rf: Geo = _geo(geos, "roof")
	var g_bb: Geo = _geo(geos, "billboard_frame")

	var st := raw_style % 8
	if st == 2 and rng.randf() < 0.45:
		st = 0 # More Helical Twist icons across skyline!
	elif st == 6 and rng.randf() < 0.45:
		st = 1 # More Parabolic Sail spires across skyline!

	var top_w := fp.x * 0.72
	var top_d := fp.y * 0.72
	var top_y := h
	var top_cx := 0.0

	if st == 0:
		# 0: Segmented Helical Twist Double-Spiral Skyscraper (6 progressively rotated tiers!)
		var span := minf(fp.x, fp.y) * 0.78
		var tdir := 1.0 if rng.randf() < 0.5 else -1.0
		var segs := 6
		var sh := h / float(segs)
		for s in segs:
			var t0 := float(s) / float(segs)
			var sc := lerpf(1.0, 0.72, t0)
			var yaw := t0 * deg_to_rad(82.0) * tdir
			var y_mid := (float(s) + 0.5) * sh
			var tw_s := span * sc
			var td_s := span * sc * 0.86
			g.add_box(Vector3(tw_s, sh - 0.35, td_s), c + Vector3(0, y_mid, 0), yaw, bcol, 1.0, uvo)
			g_mt.add_box(Vector3(tw_s + 0.9, 0.9, td_s + 0.9), c + Vector3(0, float(s + 1) * sh - 0.45, 0), yaw, champ)
			if s % 2 == 1:
				g_nn.add_box(Vector3(tw_s + 1.3, 1.1, td_s + 1.3), c + Vector3(0, float(s + 1) * sh, 0), yaw, rc if s == 1 else rc2)
		top_w = span * 0.68
		top_d = span * 0.60
	elif st == 1:
		# 1: Parabolic Sail / Burj-Shard Tapered Spire with Champagne Exoskeleton Spine!
		var bdir := 1.0 if rng.randf() < 0.5 else -1.0
		var segs2 := 5
		var sh2 := h / float(segs2)
		for s in segs2:
			var t1 := float(s + 1) / float(segs2)
			var sc2 := lerpf(0.96, 0.38, pow(t1, 1.15))
			var sx_off := -bdir * fp.x * 0.12 * t1
			g.add_box(Vector3(fp.x * sc2, sh2, fp.y * sc2 * 0.80), c + Vector3(sx_off, (float(s) + 0.5) * sh2, 0), 0.0, bcol, 1.0, uvo)
			if s == 1 or s == 3:
				g_nn.add_box(Vector3(fp.x * sc2 + 1.0, 1.0, fp.y * sc2 * 0.80 + 1.0), c + Vector3(sx_off, float(s + 1) * sh2, 0), 0.0, rc2)
		var spine_h := h + 38.0
		g_mt.add_box(Vector3(2.4, spine_h, 2.8), c + Vector3(bdir * fp.x * 0.28, spine_h * 0.5, 0), 0.0, champ)
		g_nn.add_box(Vector3(1.2, spine_h * 0.94, 1.2), c + Vector3(bdir * (fp.x * 0.28 + 1.2), spine_h * 0.48, -0.6), 0.0, rc)
		top_cx = -bdir * fp.x * 0.12
		top_w = fp.x * 0.36
		top_d = fp.y * 0.32
	elif st == 5:
		# 5: Cylindrical Bio-Garden Eco-Megatower with Recessed Glowing Emerald-Cyan Atriums!
		var rad := minf(fp.x, fp.y) * 0.45
		var bio_c := _with_seed(Color(0.12, 0.96, 0.78), sa)
		var drums := 4
		var gap_h := 7.5
		var dh := (h - gap_h * float(drums - 1)) / float(drums)
		for s in drums:
			var y0 := float(s) * (dh + gap_h)
			g.add_cylinder(rad * lerpf(1.0, 0.86, float(s) / float(drums)), dh, 16, c + Vector3(0, y0, 0), bcol)
			if s < drums - 1:
				var gr := rad * lerpf(1.0, 0.86, float(s) / float(drums))
				g_nn.add_cylinder(gr * 0.80, gap_h, 14, c + Vector3(0, y0 + dh, 0), bio_c)
				g_mt.add_cylinder(gr * 1.06, 1.1, 16, c + Vector3(0, y0 + dh, 0), champ)
				g_nn.add_cylinder(gr * 1.08, 0.85, 16, c + Vector3(0, y0 + dh + gap_h - 0.5, 0), rc)
		g_rf.add_cylinder(rad * 0.82, 1.4, 14, c + Vector3(0, h, 0), champ)
		top_w = rad * 1.3
		top_d = rad * 1.3
	elif st == 3:
		# 3: Twin Skybridge Towers + Suspended Circular Sky-Club Lounge
		top_y = h * 0.95
		top_cx = -fp.x * 0.25
		top_w = fp.x * 0.40
		top_d = fp.y * 0.68
		g.add_box(Vector3(top_w, top_y, top_d), c + Vector3(top_cx, top_y * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g.add_box(Vector3(top_w * 0.95, h * 0.84, top_d * 0.95), c + Vector3(fp.x * 0.25, h * 0.42, 0), 0.0, bcol, 1.0, uvo)
		var by := h * 0.60
		g.add_box(Vector3(fp.x * 0.56, 7.5, top_d * 0.44), c + Vector3(0, by, 0), 0.0, bcol, 1.0, uvo)
		g_mt.add_cylinder(minf(fp.x * 0.20, 10.5), 3.6, 14, c + Vector3(0, by - 4.5, 0), champ)
		g_nn.add_cylinder(minf(fp.x * 0.21, 11.0), 1.3, 14, c + Vector3(0, by - 3.2, 0), rc)
	elif st == 4:
		# 4: 45-Degree Rotated Crystal Diagrid Shard
		var s0 := h * 0.58
		var s1 := h - s0
		g.add_box(Vector3(fp.x * 0.78, s0, fp.y * 0.78), c + Vector3(0, s0 * 0.5, 0), PI * 0.25, bcol, 1.0, uvo)
		g.add_box(Vector3(fp.x * 0.56, s1, fp.y * 0.56), c + Vector3(0, s0 + s1 * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g_nn.add_box(Vector3(fp.x * 0.80, 1.2, fp.y * 0.80), c + Vector3(0, s0, 0), PI * 0.25, rc)
		for cs in [-1.0, 1.0]:
			g_nn.add_box(Vector3(1.1, h * 0.90, 1.1), c + Vector3(float(cs) * fp.x * 0.52, h * 0.45, 0), 0.0, rc2)
		top_w = fp.x * 0.52
		top_d = fp.y * 0.52
	elif st == 7:
		# 7: Supertall Sky-Portal Megatower (hollow illuminated sky-aperture near apex!)
		var body_h := h * 0.78
		var leg_h := h * 0.16
		var cap_h := h - body_h - leg_h
		g.add_box(Vector3(fp.x * 0.86, body_h, fp.y * 0.76), c + Vector3(0, body_h * 0.5, 0), 0.0, bcol, 1.0, uvo)
		var leg_w := fp.x * 0.24
		for lx in [-1.0, 1.0]:
			g.add_box(Vector3(leg_w, leg_h, fp.y * 0.68), c + Vector3(float(lx) * fp.x * 0.30, body_h + leg_h * 0.5, 0), 0.0, bcol, 1.0, uvo)
			g_nn.add_box(Vector3(1.1, leg_h, fp.y * 0.70), c + Vector3(float(lx) * fp.x * 0.17, body_h + leg_h * 0.5, 0), 0.0, rc)
		g.add_box(Vector3(fp.x * 0.84, cap_h, fp.y * 0.72), c + Vector3(0, body_h + leg_h + cap_h * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g_nn.add_box(Vector3(fp.x * 0.36, 1.4, fp.y * 0.70), c + Vector3(0, body_h + leg_h - 0.7, 0), 0.0, rc2)
		top_w = fp.x * 0.76
		top_d = fp.y * 0.68
	else:
		# 2 / 6: Stepped Champagne-Sapphire Setback / Galleria Tower
		var h1 := h * rng.randf_range(0.50, 0.66)
		var h2 := h - h1
		g.add_box(Vector3(fp.x, h1, fp.y), c + Vector3(0, h1 * 0.5, 0), 0.0, bcol, 1.0, uvo)
		var f2 := fp * rng.randf_range(0.66, 0.84)
		g.add_box(Vector3(f2.x, h2, f2.y), c + Vector3(0, h1 + h2 * 0.5, 0), 0.0, bcol, 1.0, uvo)
		g_nn.add_box(Vector3(fp.x + 0.8, 1.1, fp.y + 0.8), c + Vector3(0, h1, 0), 0.0, rc2)
		top_w = f2.x
		top_d = f2.y

	# Penthouse & Crown Trim
	var f3 := Vector2(top_w, top_d) * rng.randf_range(0.46, 0.66)
	var pent_h := 12.0 + rng.randf_range(0.0, 22.0)
	var top_pos := c + Vector3(top_cx, top_y, 0.0)
	g.add_box(Vector3(f3.x, pent_h, f3.y), top_pos + Vector3(0, pent_h * 0.5 - 0.5, 0), 0.0, bcol, 1.0, uvo)
	g_rf.add_box(Vector3(f3.x * 0.92, 0.9, f3.y * 0.92), top_pos + Vector3(0, pent_h - 0.5, 0), 0.0, champ)

	# Sleek lobby ribbon + vertical flowing comet fins + crown halo
	if rng.randf() < 0.70:
		g_nn.add_box(Vector3(fp.x * 0.88, 4.2, 0.8),
			c + Vector3(0, 6.5, -fp.y * 0.5 - 0.35), 0.0, rc)
	if rng.randf() < 0.78:
		for vx2 in [-0.46, 0.46]:
			g_nn.add_box(Vector3(1.05, h * 0.82, 1.05),
				c + Vector3(fp.x * float(vx2), h * 0.45, -fp.y * 0.5 - 0.35), 0.0, rc if float(vx2) < 0.0 else rc2)
	if rng.randf() < 0.78:
		g_nn.add_box(Vector3(f3.x + 1.0, 1.3, f3.y + 1.0),
			top_pos + Vector3(0, pent_h - 0.7, 0), 0.0, rc)

	# ---------------- Giant Multi-Storey Curtain Advertisements & L-Corner Screens ----------------
	if screens != null and h > 85.0:
		# Avoid curved cylinder / twisted shafts floating far off-wall by anchoring to actual shaft radius
		var eff_wx := fp.x * (0.68 if (st == 0 or st == 5) else 0.92)
		var eff_wz := fp.y * (0.68 if (st == 0 or st == 5) else 0.92)
		var face_z := c.z - eff_wz * 0.5 - 0.55

		if rng.randf() < 0.28 and h > 135.0 and st != 5:
			# L-shaped 90-degree wrap-around corner mega-screen!
			var corner_sx := -1.0 if c.x > 0.0 else 1.0
			var w_key: String = ScreenBatch.WIDE_KEYS[rng.randi() % ScreenBatch.WIDE_KEYS.size()]
			var wlen_x := clampf(eff_wx * 0.52, 16.0, 38.0)
			var wlen_z := clampf(eff_wz * 0.52, 16.0, 38.0)
			var wh := clampf(h * rng.randf_range(0.20, 0.34), 24.0, 58.0)
			var wy := clampf(h * rng.randf_range(0.36, 0.64), wh * 0.5 + 22.0, h - wh * 0.5 - 12.0)
			var corner_m := Vector3(c.x + corner_sx * (eff_wx * 0.5 + 0.55), wy, face_z)
			screens.add_corner_wrap(
				w_key,
				corner_m * U,
				Vector3(-corner_sx, 0, 0), wlen_x * U, Vector3(0, 0, -1),
				Vector3(0, 0, 1), wlen_z * U, Vector3(corner_sx, 0, 0),
				wh * U,
				2.55
			)
		elif rng.randf() < 0.84:
			# Giant river-facing (-Z) 6..15 storey advertisement curtain!
			var portrait := rng.randf() < 0.58
			var tex_key: String = ScreenBatch.PORTRAIT_KEYS[rng.randi() % ScreenBatch.PORTRAIT_KEYS.size()] \
				if portrait else ScreenBatch.WIDE_KEYS[rng.randi() % ScreenBatch.WIDE_KEYS.size()]
			var sw := clampf(eff_wx * (0.58 if portrait else 0.86), 20.0, 68.0)
			var sh := sw * (1.82 if portrait else 0.56)
			sh = minf(sh, h * 0.58)
			var sy := clampf(h * rng.randf_range(0.34, 0.66), sh * 0.5 + 18.0, h - sh * 0.5 - 8.0)
			var off := rng.randf_range(-eff_wx * 0.12, eff_wx * 0.12)
			g_mt.add_box(Vector3(sw + 1.8, sh + 1.8, 0.9),
				Vector3(c.x + off, sy, face_z + 0.42), 0.0, champ)
			screens.add_panel(tex_key, Vector3(c.x + off, sy, face_z - 0.12) * U,
				Vector2(sw, sh) * U, Vector3(0, 0, -1), 2.45)

			# Secondary flank giant screen facing inward toward X=0 on supertalls!
			if h > 190.0 and absf(c.x) > 160.0 and rng.randf() < 0.52:
				var in_sx := -1.0 if c.x > 0.0 else 1.0
				var flank_x := c.x + in_sx * (eff_wx * 0.5 + 0.55)
				var fkey: String = ScreenBatch.PORTRAIT_KEYS[rng.randi() % ScreenBatch.PORTRAIT_KEYS.size()]
				var fsw := clampf(eff_wz * 0.54, 18.0, 42.0)
				var fsh := minf(fsw * 1.85, h * 0.48)
				var fsy := clampf(h * rng.randf_range(0.42, 0.68), fsh * 0.5 + 24.0, h - fsh * 0.5 - 10.0)
				screens.add_panel(fkey, Vector3(flank_x, fsy, c.z) * U,
					Vector2(fsw, fsh) * U, Vector3(in_sx, 0, 0), 2.35)

	# Animated scrolling cyber-ticker / chevron banner (`mid == 7`) on podium/waist!
	if h > 110.0 and rng.randf() < 0.55:
		var bw := clampf(fp.x * 0.76, 18.0, 52.0)
		var by_t := clampf(h * rng.randf_range(0.16, 0.28), 18.0, 54.0)
		g_bb.add_billboard(Vector2(bw, 8.5), Vector3(c.x, by_t, c.z - fp.y * 0.5 - 0.65), PI, rc2)

	if h > 280.0:
		var spit_h := rng.randf_range(24.0, 64.0)
		g_mt.add_box(Vector3(2.2, spit_h, 2.2),
			top_pos + Vector3(0, pent_h + spit_h * 0.5 - 0.5, 0), 0.0, champ)
		neon_geo_add(geos, top_pos + Vector3(0, pent_h + spit_h - 0.2, 0))


static func neon_geo_add(geos: Dictionary, p: Vector3) -> void:
	var g: Geo = _geo(geos, "neon")
	g.add_box(Vector3(1.6, 1.6, 1.6), p, 0.0, Color(1.0, 0.16, 0.20, 0.55))


static func _central_beacon(geos: Dictionary) -> void:
	var c := Vector3(0, 0, 5450)
	var sa := 0.42
	var bcol := _with_seed(Color(0.58, 0.84, 1.0), sa)
	var champ := _with_seed(Color(0.82, 0.78, 0.70), sa)
	var g: Geo = _geo(geos, "facade_glass")
	var gm: Geo = _geo(geos, "metal")
	var ng: Geo = _geo(geos, "neon")

	# Twin-Star Helical Portal Spire (stepped sapphire core + champagne exoskeleton fins)
	for s in 6:
		var t0 := float(s) / 6.0
		var y_mid := 50.0 + float(s) * 95.0
		var w_s := lerpf(92.0, 64.0, t0)
		var yaw_s := t0 * deg_to_rad(45.0)
		g.add_box(Vector3(w_s, 94.0, w_s * 0.88), c + Vector3(0, y_mid, 0), yaw_s, bcol)
		gm.add_box(Vector3(w_s + 2.8, 2.6, w_s * 0.88 + 2.8), c + Vector3(0, y_mid + 47.0, 0), yaw_s, champ)
	g.add_box(Vector3(58.0, 110.0, 58.0), c + Vector3(0, 630.0, 0), 0.0, bcol)
	g.add_box(Vector3(38.0, 72.0, 38.0), c + Vector3(0, 721.0, 0), PI * 0.25, bcol)
	gm.add_box(Vector3(5.2, 135.0, 5.2), c + Vector3(0, 824.0, 0), 0.0, champ)

	ng.add_box(Vector3(96.0, 5.5, 96.0), c + Vector3(0, 576.0, 0), 0.0, _with_seed(Color(0.16, 0.86, 1.00), sa))
	for ring_spec in [
		[688.0, 44.0, Color(0.16, 0.86, 1.00)],
		[724.0, 33.0, Color(1.00, 0.78, 0.36)],
		[758.0, 23.0, Color(1.00, 0.24, 0.68)],
	]:
		var ry := float(ring_spec[0])
		var rr := float(ring_spec[1])
		var rc: Color = _with_seed(ring_spec[2], sa)
		ng.add_box(Vector3(rr * 2.0, 2.4, 2.4), c + Vector3(0, ry, -rr), 0.0, rc)
		ng.add_box(Vector3(rr * 2.0, 2.4, 2.4), c + Vector3(0, ry, rr), 0.0, rc)
		ng.add_box(Vector3(2.4, 2.4, rr * 2.0), c + Vector3(-rr, ry, 0), 0.0, rc)
		ng.add_box(Vector3(2.4, 2.4, rr * 2.0), c + Vector3(rr, ry, 0), 0.0, rc)
	ng.add_box(Vector3(9.0, 165.0, 9.0), c + Vector3(0, 880.0, 0), 0.0, _with_seed(Color(0.18, 0.86, 1.00), sa))
	ng.add_box(Vector3(6.5, 560.0, 6.5), c + Vector3(0, 300.0, -45.0), 0.0, _with_seed(Color(1.00, 0.24, 0.68), sa))
	ng.add_box(Vector3(18.0, 1480.0, 18.0), c + Vector3(0, 750.0, 0), 0.0, _with_seed(Color(0.18, 0.72, 1.00), sa))


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]
