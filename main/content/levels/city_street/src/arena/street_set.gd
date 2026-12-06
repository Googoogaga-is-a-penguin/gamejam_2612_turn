extends RefCounted
## Shared construction details for the Earth exterior stages. Dimensions are in metres.

const MoveSolver := preload("res://core/move_solver.gd")
const Kit := preload("res://src/arena/kit.gd")
const U := 1.0 / 0.547
const CORPORATE := preload("res://rooftop_parkour/assets/billboards/aethel_corp.png")
const WANTED := preload("res://rooftop_parkour/assets/billboards/wanted_sivi_vertical.png")
const RETAIL := preload("res://rooftop_parkour/assets/billboards/sky_drive_ad.png")
const CORPORATE_EMIS := preload("res://rooftop_parkour/assets/billboards/aethel_corp_emission.png")
const WANTED_EMIS := preload("res://rooftop_parkour/assets/billboards/wanted_sivi_vertical_emission.png")
const RETAIL_EMIS := preload("res://rooftop_parkour/assets/billboards/sky_drive_ad_emission.png")
const WANTED_WIDE := preload("res://rooftop_parkour/assets/billboards/wanted_sivi_wide.png")
const WANTED_WIDE_EMIS := preload("res://rooftop_parkour/assets/billboards/wanted_sivi_wide_emission.png")
const MAXWELL := preload("res://rooftop_parkour/assets/billboards/maxwell_eye_ad.png")
const MAXWELL_EMIS := preload("res://rooftop_parkour/assets/billboards/maxwell_eye_ad_emission.png")
const NEURO := preload("res://rooftop_parkour/assets/billboards/neuro_luxury.png")
const NEURO_EMIS := preload("res://rooftop_parkour/assets/billboards/neuro_luxury_emission.png")
const NIGHT_SKY := preload("res://city_street/gfx/street_sky.gdshader")
const SCREEN_SHADER := preload("res://city_street/gfx/street_screen.gdshader")
const ROAD_SHADER := preload("res://city_street/gfx/street_road.gdshader")
const PBR_SHADER := preload("res://city_street/gfx/street_pbr.gdshader")
const FACADE_SHADER := preload("res://city_street/gfx/street_facade.gdshader")
const STEAM_SHADER := preload("res://city_street/gfx/street_steam.gdshader")
const NOISE_TEX := preload("res://city_street/gfx/street_noise.png")

var root := Node3D.new()
var solids: Array[AABB] = []
var mats: Dictionary
var _body := StaticBody3D.new()
var _vfx := Node3D.new()


static func _road_mat(mode: int, albedo: Color, rough: float, metal: float, opts := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ROAD_SHADER
	m.set_shader_parameter("noise_tex", NOISE_TEX)
	m.set_shader_parameter("road_mode", mode)
	m.set_shader_parameter("base_albedo", albedo)
	m.set_shader_parameter("sec_albedo", opts.get("sec", albedo * 0.50))
	m.set_shader_parameter("grime_col", opts.get("grime", Color(0.032, 0.030, 0.036)))
	m.set_shader_parameter("base_roughness", rough)
	m.set_shader_parameter("base_metallic", metal)
	m.set_shader_parameter("wetness", float(opts.get("wetness", 0.88)))
	m.set_shader_parameter("puddle_amount", float(opts.get("puddle", 0.60)))
	return m


static func _pbr(mode: int, albedo: Color, rough: float, metal: float, opts := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PBR_SHADER
	m.set_shader_parameter("noise_tex", NOISE_TEX)
	m.set_shader_parameter("surf_mode", mode)
	m.set_shader_parameter("base_albedo", albedo)
	m.set_shader_parameter("sec_albedo", opts.get("sec", albedo * 0.52))
	m.set_shader_parameter("grime_col", opts.get("grime", Color(0.032, 0.030, 0.036)))
	m.set_shader_parameter("base_roughness", rough)
	m.set_shader_parameter("base_metallic", metal)
	m.set_shader_parameter("wetness", float(opts.get("wetness", 0.82)))
	m.set_shader_parameter("rib_freq", float(opts.get("rib", 0.0)))
	return m


static func _facade_mat(mode: int, frame_col: Color, glass_col: Color, warm_col: Color, cool_col: Color, accent_col: Color, lit_prob := 0.28, energy := 1.45) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FACADE_SHADER
	m.set_shader_parameter("arch_mode", mode)
	m.set_shader_parameter("frame_albedo", frame_col)
	m.set_shader_parameter("spandrel_albedo", frame_col * 0.46)
	m.set_shader_parameter("glass_tint", glass_col)
	m.set_shader_parameter("room_warm", warm_col)
	m.set_shader_parameter("room_cool", cool_col)
	m.set_shader_parameter("accent_neon", accent_col)
	m.set_shader_parameter("lit_probability", lit_prob)
	m.set_shader_parameter("interior_energy", energy)
	return m


func _init() -> void:
	_body.name = "StreetCollision"
	_body.collision_layer = 1
	_body.collision_mask = 0
	root.add_child(_body)
	_vfx.name = "StreetSteamVfx"
	root.add_child(_vfx)
	mats = {
		# Core 21 contract keys (zero fake ambient emission on non-emissive surfaces)
		"concrete": _pbr(2, Color("424652"), 0.75, 0.05, {"wetness": 0.82}),
		"cladding": _pbr(6, Color("384656"), 0.42, 0.74, {"rib": 7.0, "wetness": 0.80}),
		"steel": _pbr(5, Color("242c3a"), 0.38, 0.82, {"wetness": 0.82}),
		"edge": _pbr(6, Color("6c7d92"), 0.26, 0.86, {"rib": 0.0, "wetness": 0.75}),
		"road": _road_mat(0, Color("252b36"), 0.56, 0.06, {"sec": Color("131720"), "wetness": 0.90, "puddle": 0.63}),
		"wet": _road_mat(1, Color("17202d"), 0.05, 0.38, {"wetness": 0.96}),
		"walk": _road_mat(2, Color("3e4756"), 0.56, 0.06, {"wetness": 0.82, "puddle": 0.44}),
		"line": _road_mat(3, Color("909aa8"), 0.58, 0.04, {"wetness": 0.84}),
		"yellow": _road_mat(3, Color("bf8e44"), 0.56, 0.06, {"wetness": 0.82}),
		"glass": _pbr(8, Color("0e1a2c"), 0.06, 0.80, {"wetness": 0.86}),
		"cool": Kit.emissive(Color("7fd4ff"), 1.95, 0.42),
		"warm": Kit.emissive(Color("ffae62"), 1.85, 0.42),
		"violet": Kit.emissive(Color("b47ef0"), 1.55, 0.38),
		"dim_window": Kit.emissive(Color("7d563c"), 0.52, 0.28),
		"warning": Kit.emissive(Color("ff682b"), 2.25, 0.40),
		"graphite": _pbr(5, Color("1a1f2b"), 0.44, 0.76, {"wetness": 0.82}),
		"zinc": _pbr(6, Color("62544a"), 0.48, 0.68, {"rib": 5.5, "wetness": 0.80}),
		"alloy": _pbr(6, Color("5a707e"), 0.30, 0.84, {"rib": 0.0, "wetness": 0.78}),
		"office_cool": Kit.emissive(Color("66b4d6"), 0.86, 0.34),
		"office_warm": Kit.emissive(Color("df8b46"), 0.96, 0.34),
		"office_violet": Kit.emissive(Color("9d78ba"), 0.68, 0.30),
		# Extended V4 Furnace Undercity + V5 Upper Skyline keys
		"concrete_dark": _pbr(2, Color("2d313b"), 0.78, 0.05, {"wetness": 0.86}),
		"brick": _pbr(4, Color("4e2820"), 0.68, 0.10, {"sec": Color("2e1612"), "wetness": 0.84}),
		"iron_armor": _pbr(5, Color("181d27"), 0.32, 0.86, {"wetness": 0.86}),
		"furnace_core": Kit.emissive(Color("ff5a1f"), 3.25, 0.35),
		"furnace_amber": Kit.emissive(Color("ff8833"), 2.35, 0.30),
		"crimson": Kit.emissive(Color("ff2238"), 2.85, 0.28),
		"cyan_neon": Kit.emissive(Color("22d6ff"), 2.55, 0.26),
		"magenta_neon": Kit.emissive(Color("ff328e"), 2.45, 0.26),
		"gold_neon": Kit.emissive(Color("ffb648"), 2.20, 0.28),
		"v4_monolith": _facade_mat(1, Color("343944"), Color("080f1a"), Color("ff7a2e"), Color("78b8e0"), Color("ff2438"), 0.30, 1.50),
		"v5_sapphire": _facade_mat(0, Color("3b4960"), Color("061124"), Color("ffd096"), Color("58c8ff"), Color("22d6ff"), 0.32, 1.55),
		"v5_champagne": _facade_mat(0, Color("5a5652"), Color("081322"), Color("ffcf92"), Color("7ed4ff"), Color("ff328e"), 0.34, 1.55),
		"glass_clear": Kit.glass(Color(0.08, 0.16, 0.26), 0.56),
	}


func box(key: String, size: Vector3, at: Vector3, solid := false, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	var mesh := Kit.box(parent, size * U, at * U, mats[key])
	if solid:
		solid_box(size, at)
	return mesh


func solid_box(size: Vector3, at: Vector3) -> void:
	solids.append(AABB((at - size * 0.5) * U, size * U))
	add_shape(_body, at * U, size * U)


func box_rot(key: String, size: Vector3, at: Vector3, rot_rad := Vector3.ZERO, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	return Kit.box(parent, size * U, at * U, mats[key], rot_rad)


func cyl_base(key: String, r_bottom: float, r_top: float, height: float, base_at: Vector3, sides := 14, rot_rad := Vector3.ZERO, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	var cm := CylinderMesh.new()
	cm.bottom_radius = r_bottom * U
	cm.top_radius = r_top * U
	cm.height = height * U
	cm.radial_segments = maxi(6, sides)
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mats[key]
	mi.position = (base_at + Vector3.UP * (height * 0.5)) * U
	mi.rotation = rot_rad
	parent.add_child(mi)
	return mi


func ring(key: String, major_r: float, tube_r: float, at: Vector3, rot_rad := Vector3.ZERO, rings := 18, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	var mi := Kit.torus(parent, major_r * U, tube_r * U, at * U, mats[key], rings)
	mi.rotation = rot_rad
	return mi


func tapered_pier(key: String, bottom_xz: Vector2, top_xz: Vector2, height: float, base_at: Vector3, top_shift := Vector2.ZERO, yaw := 0.0, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	var basis := Basis(Vector3.UP, yaw)
	var bx := bottom_xz.x * 0.5
	var bz := bottom_xz.y * 0.5
	var tx := top_xz.x * 0.5
	var tz := top_xz.y * 0.5
	var ox := top_shift.x
	var oz := top_shift.y
	var b := [
		(base_at + basis * Vector3(-bx, 0.0, -bz)) * U,
		(base_at + basis * Vector3( bx, 0.0, -bz)) * U,
		(base_at + basis * Vector3( bx, 0.0,  bz)) * U,
		(base_at + basis * Vector3(-bx, 0.0,  bz)) * U,
	]
	var t := [
		(base_at + basis * Vector3(-tx + ox, height, -tz + oz)) * U,
		(base_at + basis * Vector3( tx + ox, height, -tz + oz)) * U,
		(base_at + basis * Vector3( tx + ox, height,  tz + oz)) * U,
		(base_at + basis * Vector3(-tx + ox, height,  tz + oz)) * U,
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in 4:
		var j := (i + 1) % 4
		_push_quad(st, b[j], b[i], t[i], t[j])
	_push_quad(st, t[3], t[2], t[1], t[0])
	# The underside faces down where the pier meets the pavement.
	_push_quad(st, b[0], b[1], b[2], b[3])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mats[key]
	parent.add_child(mi)
	return mi


static func _push_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	var n := (p2 - p0).cross(p1 - p0)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	st.set_normal(n); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p2)
	st.set_normal(n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p1)
	st.set_normal(n); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p3)
	st.set_normal(n); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p2)


static func _push_beam(st: SurfaceTool, p0: Vector3, p1: Vector3, thickness: float) -> void:
	var d := p1 - p0
	var length := d.length()
	if length < 0.005:
		return
	var y := d / length
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.94 else Vector3.RIGHT
	var x := y.cross(ref).normalized() * (thickness * 0.5)
	var z := x.normalized().cross(y) * (thickness * 0.5)
	var c := [
		p0 - x - z, p0 + x - z, p0 + x + z, p0 - x + z,
		p1 - x - z, p1 + x - z, p1 + x + z, p1 - x + z,
	]
	_push_quad(st, c[0], c[1], c[5], c[4])
	_push_quad(st, c[1], c[2], c[6], c[5])
	_push_quad(st, c[2], c[3], c[7], c[6])
	_push_quad(st, c[3], c[0], c[4], c[7])


static func _push_cyl(st: SurfaceTool, p0: Vector3, p1: Vector3, radius: float, segs := 10) -> void:
	var d := p1 - p0
	var length := d.length()
	if length < 0.002:
		return
	var y := d / length
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.94 else Vector3.RIGHT
	var x := y.cross(ref).normalized() * radius
	var z := x.normalized().cross(y) * radius
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var r0 := x * cos(a0) + z * sin(a0)
		var r1 := x * cos(a1) + z * sin(a1)
		_push_quad(st, p0 + r0, p0 + r1, p1 + r1, p1 + r0)


func add_shape(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	body.add_child(collision)


func line(key: String, a: Vector3, b: Vector3, width: float) -> void:
	Kit.tube(root, a * U, b * U, width * U, mats[key])


func flanged_pipe(key_pipe: String, key_flange: String, a_pt: Vector3, b_pt: Vector3, radius: float, flange_step := 4.2) -> void:
	var d := b_pt - a_pt
	var total := d.length()
	if total < 0.02:
		return
	var st_pipe := SurfaceTool.new()
	st_pipe.begin(Mesh.PRIMITIVE_TRIANGLES)
	_push_cyl(st_pipe, a_pt * U, b_pt * U, radius * U, 12)
	var mi_pipe := MeshInstance3D.new()
	mi_pipe.mesh = st_pipe.commit()
	mi_pipe.material_override = mats[key_pipe]
	root.add_child(mi_pipe)

	var dir := d / total
	var half_h := dir * (radius * 0.23)
	var count := maxi(2, int(total / maxf(flange_step, 0.8)) + 1)
	var st_fl := SurfaceTool.new()
	st_fl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in count:
		var frac := float(i) / float(maxi(1, count - 1))
		var pos := a_pt.lerp(b_pt, clampf(frac, 0.04, 0.96))
		_push_cyl(st_fl, (pos - half_h) * U, (pos + half_h) * U, (radius * 1.34) * U, 12)
	var mi_fl := MeshInstance3D.new()
	mi_fl.mesh = st_fl.commit()
	mi_fl.material_override = mats[key_flange]
	root.add_child(mi_fl)


func light(at: Vector3, tint: Color, power: float, reach: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	root.add_child(lamp)
	lamp.position = at * U
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.omni_range = reach * U
	lamp.omni_attenuation = 1.30
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = minf(reach * 1.25, 24.0) * U
	lamp.distance_fade_length = minf(reach * 0.45, 10.0) * U
	return lamp


func spot(at: Vector3, target: Vector3, tint: Color, power: float, reach: float, angle_deg := 52.0, _with_shadow := false) -> SpotLight3D:
	var lamp := SpotLight3D.new()
	root.add_child(lamp)
	var p0 := at * U
	var p1 := target * U
	if p0.distance_squared_to(p1) < 0.001:
		p1 = p0 + Vector3.DOWN
	var dir := (p1 - p0).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
	lamp.look_at_from_position(p0, p1, up)
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.spot_range = reach * U
	lamp.spot_angle = angle_deg
	lamp.spot_angle_attenuation = 0.78
	lamp.spot_attenuation = 1.20
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = minf(reach * 1.25, 26.0) * U
	lamp.distance_fade_length = minf(reach * 0.45, 10.0) * U
	return lamp


func steam(at: Vector3, size: Vector2, tint := Color(1.0, 0.56, 0.22), opacity := 0.26, seed_val := 0.0) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = STEAM_SHADER
	mat.set_shader_parameter("noise_tex", NOISE_TEX)
	mat.set_shader_parameter("steam_col", tint)
	mat.set_shader_parameter("opacity", opacity)
	mat.set_shader_parameter("seed", seed_val)
	var qm := QuadMesh.new()
	qm.size = size * U
	var mi := MeshInstance3D.new()
	mi.mesh = qm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = (at + Vector3.UP * (size.y * 0.44)) * U
	_vfx.add_child(mi)


func _resolve_emission_tex(texture: Texture2D) -> Texture2D:
	if texture == CORPORATE:
		return CORPORATE_EMIS
	if texture == WANTED:
		return WANTED_EMIS
	if texture == RETAIL:
		return RETAIL_EMIS
	if texture == WANTED_WIDE:
		return WANTED_WIDE_EMIS
	if texture == MAXWELL:
		return MAXWELL_EMIS
	if texture == NEURO:
		return NEURO_EMIS
	return null


func screen(at: Vector3, size: Vector2, yaw: float, texture: Texture2D, power := 1.0) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = SCREEN_SHADER
	material.set_shader_parameter("media", texture)
	material.set_shader_parameter("power", power)
	var emis_tex := _resolve_emission_tex(texture)
	if emis_tex != null:
		material.set_shader_parameter("media_emission", emis_tex)
		material.set_shader_parameter("has_emission_tex", true)

	var structure := Node3D.new()
	root.add_child(structure)
	structure.position = at * U
	structure.rotation.y = yaw

	box("iron_armor", Vector3(size.x + 0.34, size.y + 0.36, 0.32), Vector3.ZERO, false, structure)
	box("edge", Vector3(size.x + 0.44, 0.085, 0.36), Vector3(0.0, size.y * 0.5 + 0.16, 0.12), false, structure)
	box("edge", Vector3(size.x + 0.40, 0.065, 0.24), Vector3(0.0, -size.y * 0.5 - 0.15, 0.08), false, structure)
	for sx: float in [-1.0, 1.0]:
		box("steel", Vector3(0.11, size.y + 0.40, 0.24), Vector3(sx * (size.x * 0.5 + 0.14), 0.0, 0.08), false, structure)
		box("cladding", Vector3(0.16, size.y * 0.78, 0.26), Vector3(sx * size.x * 0.38, 0.0, -0.24), false, structure)
		for sy: float in [-1.0, 1.0]:
			box("alloy", Vector3(0.26, 0.26, 0.12), Vector3(sx * (size.x * 0.5 + 0.10), sy * (size.y * 0.5 + 0.10), 0.16), false, structure)
			box("crimson" if sy > 0.0 else "furnace_amber", Vector3(0.08, 0.08, 0.05),
				Vector3(sx * (size.x * 0.5 + 0.12), sy * (size.y * 0.5 + 0.12), 0.23), false, structure)
	return Kit.quad(structure, size * U, Vector3(0.0, 0.0, 0.172) * U, material)


func plaque(at: Vector3, yaw: float, caption: String, width: float) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	frame.position = at * U
	frame.rotation.y = yaw
	box("iron_armor", Vector3(width + 0.08, 0.50, 0.095), Vector3.ZERO, false, frame)
	box("edge", Vector3(width + 0.10, 0.035, 0.11), Vector3(0.0, 0.245, 0.005), false, frame)
	box("edge", Vector3(width + 0.10, 0.035, 0.11), Vector3(0.0, -0.245, 0.005), false, frame)
	box("cool", Vector3(0.085, 0.28, 0.016), Vector3(-width * 0.5 + 0.13, 0.0, 0.052), false, frame)
	box("furnace_amber", Vector3(0.045, 0.28, 0.016), Vector3(width * 0.5 - 0.11, 0.0, 0.052), false, frame)
	var label := Label3D.new()
	label.text = caption
	label.font_size = 54
	label.pixel_size = 0.0034 * U
	label.outline_size = 4
	label.outline_modulate = Color(0.02, 0.03, 0.05, 0.9)
	label.modulate = Color("d6e8f6")
	label.position.z = 0.060 * U
	frame.add_child(label)


func tower(x: float, z: float, length: float, depth: float, height: float, _seed: int, solid := true) -> void:
	var host_n: Node3D = null
	if not solid:
		host_n = Node3D.new()
		root.add_child(host_n)
	var body_key := "v4_monolith" if not solid else "concrete"
	box(body_key, Vector3(length, height, depth), Vector3(x, height * 0.5, z), solid, host_n)
	var side := signf(z)
	if is_zero_approx(side):
		side = 1.0
	var face := z - side * (depth * 0.5 + 0.06)
	for offset: float in [-0.46, 0.46]:
		box("concrete_dark", Vector3(0.52, height - 0.3, 0.55), Vector3(x + offset * length, height * 0.5, face - side * 0.16), false, host_n)
	box("iron_armor", Vector3(length + 0.70, 0.72, depth + 0.70), Vector3(x, height + 0.26, z), false, host_n)
	box("steel", Vector3(length * 0.42, 3.8, depth * 0.42), Vector3(x - length * 0.14, height + 2.1, z), false, host_n)
	box("crimson", Vector3(0.55, 0.55, 0.55), Vector3(x - length * 0.14, height + 6.4, z), false, host_n)
	if host_n != null:
		_disable_shadows_recursive(host_n)



static func _disable_shadows_recursive(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_disable_shadows_recursive(c)

func hyperbolic_cooler(base_at: Vector3, r_base: float, r_throat: float, r_top: float, height: float, with_steam := true) -> void:
	var rings := 9
	var sides := 18
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings:
		var t0 := float(r) / float(rings)
		var t1 := float(r + 1) / float(rings)
		var y0 := t0 * height
		var y1 := t1 * height
		var u0 := (t0 - 0.68) / 0.68
		var u1 := (t1 - 0.68) / 0.68
		var rad0 := r_throat + ((r_base - r_throat) if t0 < 0.68 else (r_top - r_throat) * 2.15) * u0 * u0
		var rad1 := r_throat + ((r_base - r_throat) if t1 < 0.68 else (r_top - r_throat) * 2.15) * u1 * u1
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var p0 := (base_at + Vector3(cos(a0) * rad0, y0, sin(a0) * rad0)) * U
			var p1 := (base_at + Vector3(cos(a1) * rad0, y0, sin(a1) * rad0)) * U
			var p2 := (base_at + Vector3(cos(a1) * rad1, y1, sin(a1) * rad1)) * U
			var p3 := (base_at + Vector3(cos(a0) * rad1, y1, sin(a0) * rad1)) * U
			_push_quad(st, p0, p1, p2, p3)
			if r >= 5:
				_push_quad(st, p1, p0, p3, p2)
	for i in range(0, sides, 2):
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		_push_beam(st,
			(base_at + Vector3(cos(a0) * r_base * 1.05, -2.4, sin(a0) * r_base * 1.05)) * U,
			(base_at + Vector3(cos(a1) * r_base * 0.98, 0.8, sin(a1) * r_base * 0.98)) * U,
			0.42 * U)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mats["concrete"]
	root.add_child(mi)

	cyl_base("concrete_dark", r_base * 1.12, r_base * 1.06, 3.2, base_at - Vector3(0.0, 3.2, 0.0), 16)
	ring("iron_armor", r_throat * 1.03, 0.26, base_at + Vector3(0.0, height * 0.68, 0.0), Vector3.ZERO, 18)
	ring("iron_armor", r_top * 1.02, 0.28, base_at + Vector3(0.0, height, 0.0), Vector3.ZERO, 18)
	cyl_base("furnace_amber", r_throat * 0.74, r_throat * 0.74, 0.55, base_at + Vector3(0.0, height * 0.68, 0.0), 12)
	ring("crimson", r_top * 1.05, 0.11, base_at + Vector3(0.0, height - 1.2, 0.0), Vector3.ZERO, 18)
	if with_steam:
		steam(base_at + Vector3(0.0, height + 0.4, 0.0), Vector2(r_top * 2.5, r_top * 3.6), Color(1.0, 0.56, 0.24), 0.30, base_at.x * 0.13 + base_at.z * 0.07)


func helical_tower(base_at: Vector3, rx: float, rz: float, height: float, twist_deg: float, mat_curtain: String, mat_accent: String) -> void:
	var pod_h := 16.0
	tapered_pier("v4_monolith", Vector2(rx * 2.35, rz * 2.35), Vector2(rx * 2.10, rz * 2.10), pod_h, base_at)
	var segs := 18
	var sides := 8
	var shaft_h := height - pod_h
	var st_glass := SurfaceTool.new()
	st_glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_spine := SurfaceTool.new()
	st_spine.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_acc := SurfaceTool.new()
	st_acc.begin(Mesh.PRIMITIVE_TRIANGLES)

	for s in segs:
		var t0 := float(s) / float(segs)
		var t1 := float(s + 1) / float(segs)
		var y0 := pod_h + t0 * shaft_h
		var y1 := pod_h + t1 * shaft_h
		var a0 := deg_to_rad(t0 * twist_deg)
		var a1 := deg_to_rad(t1 * twist_deg)
		var tap0 := lerpf(1.0, 0.74, t0)
		var tap1 := lerpf(1.0, 0.74, t1)
		for k in sides:
			var phi0 := TAU * float(k) / float(sides)
			var phi1 := TAU * float(k + 1) / float(sides)
			var p00 := (base_at + Vector3(cos(phi0 + a0) * rx * tap0, y0, sin(phi0 + a0) * rz * tap0)) * U
			var p10 := (base_at + Vector3(cos(phi1 + a0) * rx * tap0, y0, sin(phi1 + a0) * rz * tap0)) * U
			var p11 := (base_at + Vector3(cos(phi1 + a1) * rx * tap1, y1, sin(phi1 + a1) * rz * tap1)) * U
			var p01 := (base_at + Vector3(cos(phi0 + a1) * rx * tap1, y1, sin(phi0 + a1) * rz * tap1)) * U
			_push_quad(st_glass, p00, p10, p11, p01)
			_push_beam(st_spine, p00, p01, 0.52 * U)
			if k % 2 == 0 and s % 2 == 0:
				_push_beam(st_acc, p00, p01, 0.28 * U)

	var mi_g := MeshInstance3D.new()
	mi_g.mesh = st_glass.commit()
	mi_g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi_g.material_override = mats[mat_curtain]
	root.add_child(mi_g)

	var mi_s := MeshInstance3D.new()
	mi_s.mesh = st_spine.commit()
	mi_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi_s.material_override = mats["edge"]
	root.add_child(mi_s)

	var mi_a := MeshInstance3D.new()
	mi_a.mesh = st_acc.commit()
	mi_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi_a.material_override = mats[mat_accent]
	root.add_child(mi_a)

	ring(mat_accent, minf(rx, rz) * 0.74, 0.26, base_at + Vector3(0.0, height + 0.5, 0.0), Vector3.ZERO, 18)
	cyl_base("edge", 0.52, 0.14, 28.0, base_at + Vector3(0.0, height, 0.0), 6)
	box("crimson", Vector3(0.75, 0.75, 0.75), base_at + Vector3(0.0, height + 28.4, 0.0))


func sail_tower(base_at: Vector3, width: float, depth: float, height: float, yaw_deg: float, mat_curtain: String, mat_accent: String) -> void:
	var yaw := deg_to_rad(yaw_deg)
	var basis := Basis(Vector3.UP, yaw)
	var pod_h := 15.0
	tapered_pier("v4_monolith", Vector2(width * 1.14, depth * 1.14), Vector2(width * 1.04, depth * 1.04), pod_h, base_at, Vector2.ZERO, yaw)
	tapered_pier(mat_curtain, Vector2(width, depth), Vector2(width * 0.42, depth * 0.42), height - pod_h, base_at + Vector3(0.0, pod_h, 0.0), Vector2(-width * 0.12, 0.0), yaw)

	var st_rib := SurfaceTool.new()
	st_rib.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_acc := SurfaceTool.new()
	st_acc.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sail_segs := 10
	for s in sail_segs:
		var t0 := float(s) / float(sail_segs)
		var t1 := float(s + 1) / float(sail_segs)
		var y0 := pod_h + t0 * (height - pod_h + 22.0)
		var y1 := pod_h + t1 * (height - pod_h + 22.0)
		var bow0 := sin(t0 * PI * 0.86) * (width * 0.30) + lerpf(width * 0.50, width * 0.10, t0)
		var bow1 := sin(t1 * PI * 0.86) * (width * 0.30) + lerpf(width * 0.50, width * 0.10, t1)
		var p0 := (base_at + basis * Vector3(bow0, y0, 0.0)) * U
		var p1 := (base_at + basis * Vector3(bow1, y1, 0.0)) * U
		_push_beam(st_rib, p0, p1, 0.85 * U)
		if s % 2 == 0:
			var anchor := (base_at + basis * Vector3(lerpf(width * 0.44, width * 0.14, t0) - t0 * width * 0.12, y0, 0.0)) * U
			_push_beam(st_rib, anchor, p0, 0.40 * U)
			_push_beam(st_acc, p0, p1, 0.32 * U)
	var mi_rib := MeshInstance3D.new()
	mi_rib.mesh = st_rib.commit()
	mi_rib.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi_rib.material_override = mats["edge"]
	root.add_child(mi_rib)

	var mi_acc := MeshInstance3D.new()
	mi_acc.mesh = st_acc.commit()
	mi_acc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi_acc.material_override = mats[mat_accent]
	root.add_child(mi_acc)

	for frac: float in [0.46, 0.76]:
		var ty := pod_h + (height - pod_h) * frac
		var sc := lerpf(1.0, 0.42, frac)
		var sh := -frac * width * 0.12
		box_rot(mat_accent, Vector3(width * sc + 1.4, 0.28, depth * sc + 1.4), base_at + basis * Vector3(sh, ty, 0.0), Vector3(0.0, yaw, 0.0))
	box("crimson", Vector3(0.70, 0.70, 0.70), base_at + basis * Vector3(width * 0.16, height + 22.4, 0.0))


func environment() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = NIGHT_SKY
	sky_mat.set_shader_parameter("noise_tex", NOISE_TEX)
	sky.sky_material = sky_mat
	env.sky = sky

	# Clean cold steel-blue night ambient + SSR + SSAO (avoids off-thread custom Sky radiance uniform_set bug)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("3a4b6e")
	env.ambient_light_energy = 0.68

	# Filmic tonemapping with crisp contrast
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.10
	env.tonemap_white = 2.85
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.05

	# Screen-Space Reflections & SSAO (strictly NO sdfgi or volumetric_fog!)
	env.ssr_enabled = true
	env.ssr_max_steps = 20
	env.ssr_fade_in = 0.11
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.32

	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 2.95
	env.ssao_power = 1.80
	env.ssao_detail = 0.0
	env.ssao_light_affect = 0.50

	env.sdfgi_enabled = false
	env.ssil_enabled = false
	env.volumetric_fog_enabled = false

	# Depth & aerial perspective fog for deep V4/V5 canyon scale
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color("192236")
	env.fog_light_energy = 0.60
	env.fog_depth_begin = 44.0 * U
	env.fog_depth_end = 560.0 * U
	env.fog_depth_curve = 1.32
	env.fog_aerial_perspective = 0.28
	env.fog_sky_affect = 0.20

	# Restrained HDR bloom only on true emissives
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_strength = 0.90
	env.glow_bloom = 0.06
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.12

	world.environment = env
	root.add_child(world)

	# Primary Cold Steel-Blue Moonlight DirectionalLight3D with sharp 2-split street shadows
	var moon_key := DirectionalLight3D.new()
	moon_key.name = "MoonKeyLight"
	moon_key.rotation_degrees = Vector3(-38.0, 128.0, 0.0)
	moon_key.light_color = Color("b6cffc")
	moon_key.light_energy = 1.68
	moon_key.light_angular_distance = 1.2
	moon_key.shadow_enabled = true
	moon_key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon_key.directional_shadow_max_distance = 96.0 * U
	moon_key.directional_shadow_split_1 = 0.21
	moon_key.directional_shadow_blend_splits = true
	moon_key.shadow_bias = 0.032
	moon_key.shadow_normal_bias = 1.35
	root.add_child(moon_key)

	# Subtle Secondary Warm Furnace Rim Light (no shadows, sculpts concrete & black-iron silhouettes)
	var furnace_rim := DirectionalLight3D.new()
	furnace_rim.name = "FurnaceRimLight"
	furnace_rim.rotation_degrees = Vector3(-24.0, -52.0, 0.0)
	furnace_rim.light_color = Color("f2643a")
	furnace_rim.light_energy = 0.52
	furnace_rim.shadow_enabled = false
	root.add_child(furnace_rim)


func rain(at: Vector3, half: Vector3, count: int) -> void:
	# The baked GPU emitter can lose its draw bindings on D3D12. This small rain field
	# uses CPU particle motion and still draws the streaks as one instanced mesh.
	var streaks := CPUParticles3D.new()
	streaks.name = "StreetRain"
	streaks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	streaks.emission_box_extents = half * U
	streaks.direction = Vector3(0.12, -1, 0.09).normalized()
	streaks.spread = 1.6
	streaks.initial_velocity_min = 13.5 * U
	streaks.initial_velocity_max = 17.5 * U
	streaks.gravity = Vector3(0, -2.7, 0)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.0085, 0.28) * U
	var wet := StandardMaterial3D.new()
	wet.albedo_color = Color(0.68, 0.80, 0.98, 0.19)
	wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wet.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wet.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mesh.material = wet
	streaks.amount = mini(count, 360)
	streaks.lifetime = 1.26
	streaks.preprocess = 1.0
	streaks.fixed_fps = 30
	streaks.mesh = mesh
	streaks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	streaks.position = at * U
	root.add_child(streaks)


static func rect(x0: float, x1: float, z0: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, z0) * U, Vector2(x1, z0) * U,
		Vector2(x1, z1) * U, Vector2(x0, z1) * U])


static func resolve_feet(rig: Node3D, previous: Vector3, solids: Array, sample_floor := Callable()) -> void:
	var wanted: Vector3 = rig.global_position
	var resolved := MoveSolver.solve(previous, wanted, {"solids": solids,
		"radius": 1.10, "height": 3.8, "step_up": 0.4, "clamp_y": Vector2(0, 35)})
	var floor_y := maxf(0.0, MoveSolver.floor_at(resolved, solids, 1.10, previous.y + 0.50))
	if sample_floor.is_valid():
		floor_y = maxf(floor_y, float(sample_floor.call(resolved)))
	if wanted.y > previous.y and resolved.y < wanted.y - 0.025:
		rig.vertical_velocity = 0.0
	if rig.jump_state in ["GROUND", "LANDING"] and resolved.y < floor_y + 0.23:
		resolved.y = floor_y
	elif rig.jump_state == "AIR" and rig.vertical_velocity <= 0.0 and resolved.y <= floor_y + 0.02:
		resolved.y = floor_y
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	elif rig.jump_state in ["GROUND", "LANDING"]:
		rig.jump_state = "AIR"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	rig.ground_height = floor_y
	rig.weapon_xf.origin += resolved - rig.global_position
	rig.global_position = resolved


static func has_left_deck(point: Vector3, deck: AABB) -> bool:
	const GRACE := 0.36 * U
	return point.x < deck.position.x - GRACE or point.x > deck.end.x + GRACE \
		or point.z < deck.position.z - GRACE or point.z > deck.end.z + GRACE
