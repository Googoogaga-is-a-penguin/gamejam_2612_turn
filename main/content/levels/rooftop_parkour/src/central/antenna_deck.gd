extends RefCounted
## Shared V5 model of the 660m Central Tower's Nebula Antenna Plaza & Quantum Uplink, in local metres.
## Preserves 100% of gameplay, Boss-arena collision ([-52..+52]m completely flush at y=0),
## DockedBluePolice flight corridor, and phase-boss upload cinematic contracts.

const Set := preload("res://content/levels/city_street/src/arena/street_set.gd")
const Builder := preload("res://rooftop_parkour/src/central/builder.gd")
const DeckShader := preload("res://rooftop_parkour/src/central/antenna_deck.gdshader")
const MetalShader := preload("res://rooftop_parkour/src/central/metal.gdshader")
const NeonShader := preload("res://rooftop_parkour/src/central/neon.gdshader")
const StarRingShader := preload("res://rooftop_parkour/src/central/star_ring.gdshader")
const BeaconShader := preload("res://rooftop_parkour/src/central/beacon.gdshader")
const BeamShader := preload("res://rooftop_parkour/src/central/beam.gdshader")

const U := Set.U
const DECK_HALF := 52.0
const FOLD_START := Vector3(0, 0, 27.0)
const MAST_BASE := Vector3(-44.0, -11.5, 63.6)
const REFLECTOR := Vector3(-44.0, 29.2, 63.6)
const DISH_RADIUS := 8.4
const DISH_DEPTH := 2.85
const DISH_SECTORS := 24
const DISH_SLICE := TAU / float(DISH_SECTORS)

const STAR_HUB_LOW := Vector3(0.0, 56.0, 22.0)
const STAR_HUB_HIGH := Vector3(0.0, 78.0, 22.0)

const C_CHAMPAGNE := Color(1.06, 0.97, 0.84, 0.0)
const C_TITANIUM := Color(0.86, 0.90, 0.96, 0.0)
const C_GUNMETAL := Color(0.54, 0.58, 0.66, 0.5)
const C_LOUVER := Color(0.58, 0.62, 0.70, 1.0)
const C_CYAN := Color(0.14, 0.88, 1.00)
const C_MAGENTA := Color(1.00, 0.20, 0.62)
const C_GOLD_GLOW := Color(1.00, 0.74, 0.36)
const C_RED := Color(1.00, 0.12, 0.10)

var a := Set.new()
var feed_lights: Array[MeshInstance3D] = []
var _b := Builder.new()
var _mats := {}


static func build() -> Dictionary:
	return new()._build()


func _build() -> Dictionary:
	a.root.name = "CentralTowerLandingDeck"
	_init_pbr_materials()
	_build_flat_deck()
	_build_armored_skirt()
	var feed := _build_uplink()
	_build_cantilever_skywalks()
	_build_quantum_relay_subtowers()
	_build_celestial_star_rings()
	_commit_v5_architecture()
	_build_practical_lighting()
	return {
		"node": a.root,
		"solids": a.solids,
		"feed_lights": feed_lights,
		"feed_point": feed * U,
	}


func _init_pbr_materials() -> void:
	var nrm := _make_micro_normal(64, 19)

	var m_metal := ShaderMaterial.new()
	m_metal.shader = MetalShader
	m_metal.set_shader_parameter("u_normal", nrm)
	m_metal.set_shader_parameter("u_base", Color(0.38, 0.39, 0.42))
	m_metal.set_shader_parameter("u_dark", Color(0.095, 0.110, 0.138))
	_mats["metal"] = m_metal

	var m_neon := ShaderMaterial.new()
	m_neon.shader = NeonShader
	m_neon.set_shader_parameter("u_intensity", 1.12)
	_mats["neon"] = m_neon

	var m_neon_soft := ShaderMaterial.new()
	m_neon_soft.shader = NeonShader
	m_neon_soft.set_shader_parameter("u_intensity", 0.58)
	_mats["neon_soft"] = m_neon_soft

	var m_ring_cyan := ShaderMaterial.new()
	m_ring_cyan.shader = StarRingShader
	m_ring_cyan.set_shader_parameter("u_secondary", Color(0.88, 0.96, 1.0))
	m_ring_cyan.set_shader_parameter("u_energy", 2.85)
	m_ring_cyan.set_shader_parameter("u_speed", 0.20)
	m_ring_cyan.set_shader_parameter("u_ticks", 72.0)
	_mats["star_ring_cyan"] = m_ring_cyan

	var m_ring_mag := ShaderMaterial.new()
	m_ring_mag.shader = StarRingShader
	m_ring_mag.set_shader_parameter("u_secondary", Color(1.0, 0.78, 0.40))
	m_ring_mag.set_shader_parameter("u_energy", 2.75)
	m_ring_mag.set_shader_parameter("u_speed", 0.17)
	m_ring_mag.set_shader_parameter("u_ticks", 60.0)
	_mats["star_ring_mag"] = m_ring_mag

	var m_ring_gold := ShaderMaterial.new()
	m_ring_gold.shader = StarRingShader
	m_ring_gold.set_shader_parameter("u_secondary", Color(0.22, 0.90, 1.0))
	m_ring_gold.set_shader_parameter("u_energy", 2.45)
	m_ring_gold.set_shader_parameter("u_speed", 0.24)
	m_ring_gold.set_shader_parameter("u_ticks", 48.0)
	_mats["star_ring_gold"] = m_ring_gold

	var m_beacon := ShaderMaterial.new()
	m_beacon.shader = BeaconShader
	_mats["beacon"] = m_beacon

	var m_beam := ShaderMaterial.new()
	m_beam.shader = BeamShader
	m_beam.set_shader_parameter("u_tint", Color(0.52, 0.86, 1.0))
	m_beam.set_shader_parameter("u_strength", 0.34)
	_mats["beam"] = m_beam

	# True transparent armored sapphire glass for cantilevered skywalk floors & wind-parapets
	var m_glass := StandardMaterial3D.new()
	m_glass.albedo_color = Color(0.08, 0.18, 0.28, 0.28)
	m_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m_glass.metallic = 0.86
	m_glass.roughness = 0.045
	m_glass.metallic_specular = 0.92
	m_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	m_glass.vertex_color_use_as_albedo = true
	_mats["skywalk_glass"] = m_glass


func _make_micro_normal(size: int, seed_v: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var nx := sin(float(x) * 0.39 + float(seed_v)) * cos(float(y) * 0.19) * 0.12
			var ny := cos(float(x) * 0.23) * sin(float(y) * 0.41 + float(seed_v)) * 0.12
			var v := Vector3(nx, ny, 1.0).normalized()
			img.set_pixel(x, y, Color(v.x * 0.5 + 0.5, v.y * 0.5 + 0.5, v.z * 0.5 + 0.5, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ==============================================================================
# 1. PLAYABLE FLUSH ARMORED HELIPAD DECK ([-52..+52]m strictly flat at y = 0)
# ==============================================================================

func _build_flat_deck() -> void:
	var width := DECK_HALF * 2.0
	# The finished deck owns the visible y = 0 surface. Recess the backing slab
	# while keeping the original collider flush with the walking surface.
	var slab_size := Vector3(width, 5.8, width)
	var slab_center := Vector3(0, -2.90, 0)
	a.solids.append(AABB((slab_center - slab_size * 0.5) * U, slab_size * U))
	a.add_shape(a._body, slab_center * U, slab_size * U)
	a.box("concrete", slab_size - Vector3.UP * 0.10, slab_center - Vector3.UP * 0.05)
	a.box("graphite", Vector3(93.5, 11.2, 93.5), Vector3(0, -11.4, 0))

	var skin := PlaneMesh.new()
	skin.size = Vector2.ONE * width
	skin.subdivide_width = 32
	skin.subdivide_depth = 32
	var fn := FastNoiseLite.new()
	fn.seed = 5505
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 4
	fn.frequency = 0.022
	var nimg := fn.get_seamless_image(256, 256)
	nimg.generate_mipmaps()
	var ntex := ImageTexture.create_from_image(nimg)
	var finish := ShaderMaterial.new()
	finish.shader = DeckShader
	finish.set_shader_parameter("u_noise", ntex)
	finish.set_shader_parameter("deck_half", DECK_HALF)
	finish.set_shader_parameter("wetness", 0.88)
	finish.set_shader_parameter("puddle_coverage", 0.46)
	var surface := MeshInstance3D.new()
	surface.name = "FlushLandingDeck"
	surface.mesh = skin
	surface.material_override = finish
	surface.scale = Vector3.ONE * U
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.root.add_child(surface)


# ==============================================================================
# 2. REINFORCED PERIMETER FENDER-ARMOR SKIRT & AVIATION OBSTACLE STROBES (y < 0)
# ==============================================================================

func _build_armored_skirt() -> void:
	var e := DECK_HALF + 0.18
	var collar := 46.75

	# Continuous champagne-titanium top fascia trim & recessed horizon LED lines (strictly below y = 0!)
	for side: float in [-1.0, 1.0]:
		_b.box_at("metal", Vector3(0.0, -0.46, side * e), Vector3(DECK_HALF * 2.0 + 0.7, 0.82, 0.42), C_CHAMPAGNE)
		_b.box_at("metal", Vector3(side * e, -0.46, 0.0), Vector3(0.42, 0.82, DECK_HALF * 2.0 + 0.7), C_CHAMPAGNE)
		_b.box_at("metal", Vector3(0.0, -3.25, side * (e - 0.12)), Vector3(DECK_HALF * 2.0 + 0.2, 4.6, 0.36), C_GUNMETAL)
		_b.box_at("metal", Vector3(side * (e - 0.12), -3.25, 0.0), Vector3(0.36, 4.6, DECK_HALF * 2.0 + 0.2), C_GUNMETAL)
		# Louvered service band under the deck overhang
		_b.box_at("metal", Vector3(0.0, -8.2, side * (collar + 0.3)), Vector3(93.8, 3.6, 0.5), C_LOUVER)
		_b.box_at("metal", Vector3(side * (collar + 0.3), -8.2, 0.0), Vector3(0.5, 3.6, 93.8), C_LOUVER)

		# Continuous precision horizon light lines along the fascia lip
		_b.box_at("neon", Vector3(0.0, -0.24, side * (e + 0.22)), Vector3(DECK_HALF * 2.0 - 1.2, 0.09, 0.09),
			_phase(C_CYAN, 0.15 if side < 0.0 else 0.65))
		_b.box_at("neon", Vector3(side * (e + 0.22), -0.24, 0.0), Vector3(0.09, 0.09, DECK_HALF * 2.0 - 1.2),
			_phase(C_CYAN, 0.40 if side < 0.0 else 0.90))
		_b.box_at("neon_soft", Vector3(0.0, -5.45, side * (e + 0.05)), Vector3(DECK_HALF * 2.0 - 2.0, 0.11, 0.11),
			_phase(C_GOLD_GLOW, 0.25))
		_b.box_at("neon_soft", Vector3(side * (e + 0.05), -5.45, 0.0), Vector3(0.11, 0.11, DECK_HALF * 2.0 - 2.0),
			_phase(C_GOLD_GLOW, 0.75))

		# Segmented heavy fender armor bumpers & diagonal outrigger ribs every 10.4m
		for k in 9:
			var off := -41.6 + float(k) * 10.4
			# Z-edges
			_b.box_at("metal", Vector3(off, -2.65, side * (e + 0.26)), Vector3(2.1, 4.4, 0.52), C_CHAMPAGNE)
			_b.beam("metal", Vector3(off, -5.4, side * (e - 0.2)), Vector3(off, -15.6, side * collar),
				0.72, 0.72, C_CHAMPAGNE)
			# X-edges
			_b.box_at("metal", Vector3(side * (e + 0.26), -2.65, off), Vector3(0.52, 4.4, 2.1), C_CHAMPAGNE)
			_b.beam("metal", Vector3(side * (e - 0.2), -5.4, off), Vector3(side * collar, -15.6, off),
				0.72, 0.72, C_CHAMPAGNE)
			if k % 2 == 0:
				_b.box_at("beacon", Vector3(off, -0.32, side * (e + 0.54)), Vector3(0.36, 0.24, 0.36),
					Color(C_RED.r, C_RED.g, C_RED.b, fposmod(float(k) * 0.19, 1.0)))
				_b.box_at("beacon", Vector3(side * (e + 0.54), -0.32, off), Vector3(0.36, 0.24, 0.36),
					Color(C_RED.r, C_RED.g, C_RED.b, fposmod(float(k) * 0.19 + 0.5, 1.0)))

	# Heavy chamfered corner fenderbastions + ICAO corner strobe clusters (all below y = 0)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var cp := Vector3(sx * (e + 0.35), -3.1, sz * (e + 0.35))
			_b.box_at("metal", cp, Vector3(2.8, 5.8, 2.8), C_CHAMPAGNE)
			_b.beam("metal", Vector3(sx * (e + 0.2), -5.8, sz * (e + 0.2)),
				Vector3(sx * collar, -16.4, sz * collar), 1.15, 1.15, C_CHAMPAGNE)
			_b.box_at("beacon", Vector3(sx * (e + 1.1), -0.28, sz * (e + 1.1)), Vector3(0.68, 0.48, 0.68),
				Color(C_RED.r, C_RED.g, C_RED.b, fposmod(sx * 0.2 + sz * 0.35, 1.0)))


# ==============================================================================
# 3. PARABOLIC QUANTUM UPLINK MAIN ANTENNA (MAST_BASE & REFLECTOR preserved!)
# ==============================================================================

func _build_uplink() -> Vector3:
	# Structural saddle & collision anchors below/outside the playable roof (identical safe solid bounds)
	for x: float in [-48.0, -40.0]:
		var flange := Vector3(x, -4.1, 51.7)
		a.box("steel", Vector3(2.35, 3.0, 0.84), flange, true)
		_b.beam("metal", flange, MAST_BASE + Vector3(x - MAST_BASE.x, 0.4, -2.2), 0.92, 0.92, C_CHAMPAGNE)
		_b.beam("metal", flange - Vector3.UP * 2.2, MAST_BASE + Vector3(x - MAST_BASE.x, -6.5, 1.2), 0.68, 0.68, C_GUNMETAL)
	var corner_seat := Vector3(-51.9, -5.8, 47.0)
	a.box("steel", Vector3(0.82, 2.2, 3.2), corner_seat, true)
	_b.beam("metal", corner_seat, MAST_BASE + Vector3(-3.8, 0.4, 4.4), 0.82, 0.82, C_CHAMPAGNE)
	_b.beam("metal", Vector3(-44.0, -14.5, 46.8), MAST_BASE + Vector3(0.0, -1.0, 2.5), 1.25, 1.25, C_CHAMPAGNE)

	# Armored Mast Pedestal Plinth
	a.box("graphite", Vector3(11.4, 1.55, 11.4), MAST_BASE, true)
	_b.box_at("metal", MAST_BASE + Vector3(0.0, 0.92, 0.0), Vector3(11.8, 0.38, 11.8), C_CHAMPAGNE)
	_b.box_at("neon", MAST_BASE + Vector3(0.0, 1.15, 0.0), Vector3(11.2, 0.10, 11.2), _phase(C_CYAN, 0.1))

	_build_mast()

	var bore := Vector3(0.52, 0.58, -0.62).normalized()
	var horizontal := Vector3.UP.cross(bore).normalized()
	var orientation := Basis(horizontal, bore.cross(horizontal), bore)
	var feed := REFLECTOR + bore * 5.75
	_build_reflector(orientation, feed)

	# Dual Volumetric Service Spotlights illuminating the Dish & Space-Truss
	var flood_a := MAST_BASE + Vector3(3.6, 36.8, -3.4)
	var flood_b := MAST_BASE + Vector3(-3.6, 36.8, -3.2)
	for fp: Vector3 in [flood_a, flood_b]:
		_b.box_at("metal", fp, Vector3(0.85, 0.52, 0.72), C_CHAMPAGNE)
		_b.box_at("neon", fp + Vector3(0.0, 0.12, -0.38), Vector3(0.62, 0.24, 0.08), _phase(Color(0.88, 0.95, 1.0), 0.0))
		_b.cyl("beam", fp, (REFLECTOR + bore * 2.2), 0.28, 3.8, 14, Color(0.65, 0.88, 1.0, 0.85), false)

	var lamp := SpotLight3D.new()
	lamp.name = "ReflectorServiceLight"
	a.root.add_child(lamp)
	lamp.position = flood_a * U
	lamp.transform = lamp.transform.looking_at((REFLECTOR + bore * 1.6) * U)
	lamp.light_color = Color("cce6ff")
	lamp.light_energy = 34.0
	lamp.spot_range = 28.0 * U
	lamp.spot_angle = 58.0
	lamp.spot_attenuation = 1.2

	var lamp_warm := SpotLight3D.new()
	lamp_warm.name = "ReflectorRimLight"
	a.root.add_child(lamp_warm)
	lamp_warm.position = flood_b * U
	lamp_warm.transform = lamp_warm.transform.looking_at(REFLECTOR * U)
	lamp_warm.light_color = Color("ffd9a8")
	lamp_warm.light_energy = 22.0
	lamp_warm.spot_range = 26.0 * U
	lamp_warm.spot_angle = 54.0
	lamp_warm.spot_attenuation = 1.25

	return feed


func _build_mast() -> void:
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	# Central high-frequency armored waveguide core running up the axis of the space-truss
	_b.cyl("metal", MAST_BASE + Vector3(0, 0.8, 0), MAST_BASE + Vector3(0, 36.8, 0), 0.62, 0.42, 12, C_GUNMETAL)

	for bay in 6:
		var lower_y := float(bay) * 6.0 + 0.8
		var upper_y := lower_y + 6.0
		var mid_y := (lower_y + upper_y) * 0.5
		var bottom := lerpf(4.65, 1.58, float(bay) / 6.0)
		var top := lerpf(4.65, 1.58, float(bay + 1) / 6.0)
		var mid_r := (bottom + top) * 0.5

		# Waveguide plasma coupler ring inside each bay
		_b.torus("neon", MAST_BASE + Vector3(0, mid_y, 0), Basis.IDENTITY, 0.76, 0.08, 16, 6,
			_phase(C_CYAN if bay % 2 == 0 else C_GOLD_GLOW, float(bay) * 0.16))

		for i in corners.size():
			var c: Vector2 = corners[i]
			var n: Vector2 = corners[(i + 1) % corners.size()]
			var from := MAST_BASE + Vector3(c.x * bottom, lower_y, c.y * bottom)
			var to := MAST_BASE + Vector3(c.x * top, upper_y, c.y * top)
			var next_bot := MAST_BASE + Vector3(n.x * bottom, lower_y, n.y * bottom)
			var next_top := MAST_BASE + Vector3(n.x * top, upper_y, n.y * top)

			# Champagne-titanium primary corner chords + bolted collar gussets
			_b.beam("metal", from, to, 0.36, 0.36, C_CHAMPAGNE)
			_b.box_at("metal", to, Vector3(0.62, 0.52, 0.62), C_CHAMPAGNE)
			# Gunmetal horizontal ring girts + symmetric X-bracing
			_b.beam("metal", to, next_top, 0.24, 0.24, C_GUNMETAL)
			_b.beam("metal", from, next_top, 0.15, 0.15, C_GUNMETAL)
			_b.beam("metal", next_bot, to, 0.15, 0.15, C_GUNMETAL)
			# Secondary mid-bay horizontal tie
			var m_a := from.lerp(to, 0.5)
			var m_b := next_bot.lerp(next_top, 0.5)
			_b.beam("metal", m_a, m_b, 0.12, 0.12, C_CHAMPAGNE)

		# Energy guide strip running up the plaza-facing (-Z) chords
		var f_l := MAST_BASE + Vector3(-bottom - 0.18, lower_y, -bottom - 0.18)
		var t_l := MAST_BASE + Vector3(-top - 0.18, upper_y, -top - 0.18)
		var f_r := MAST_BASE + Vector3(bottom + 0.18, lower_y, -bottom - 0.18)
		var t_r := MAST_BASE + Vector3(top + 0.18, upper_y, -top - 0.18)
		_b.beam("neon", f_l, t_l, 0.08, 0.08, _phase(C_CYAN, float(bay) * 0.15))
		_b.beam("neon", f_r, t_r, 0.08, 0.08, _phase(C_GOLD_GLOW, float(bay) * 0.15 + 0.4))

		# Service catwalk decks + preserved feed_lights for upload cinematic!
		if bay in [0, 2, 4]:
			var at := MAST_BASE + Vector3(0, upper_y, -top - 0.25)
			_b.box_at("metal", at, Vector3(top * 1.85, 0.92, 0.85), C_GUNMETAL)
			_b.box_at("metal", at + Vector3(0, 0.52, 0), Vector3(top * 1.95, 0.14, 0.95), C_CHAMPAGNE)
			_add_feed_light(at - Vector3(0, 0, 0.46), Vector3(top * 1.50, 0.18, 0.12))
			# Mid-height internal catwalk grating
			_b.box_at("metal", MAST_BASE + Vector3(0, mid_y, 0), Vector3(mid_r * 1.85, 0.18, mid_r * 1.85), C_GUNMETAL)

	# Upper Azimuth Turntable Deck & Dual-Arm Elevation Gimbal Yoke
	var top_deck := MAST_BASE + Vector3.UP * 36.8
	_b.box_at("metal", top_deck, Vector3(6.2, 1.35, 6.2), C_GUNMETAL)
	_b.box_at("metal", top_deck + Vector3.UP * 0.75, Vector3(6.6, 0.24, 6.6), C_CHAMPAGNE)
	_b.torus("metal", top_deck + Vector3.UP * 1.05, Basis.IDENTITY, 2.45, 0.28, 24, 8, C_CHAMPAGNE)
	_b.torus("neon", top_deck + Vector3.UP * 1.05, Basis.IDENTITY, 2.76, 0.07, 24, 6, _phase(C_CYAN, 0.3))

	# Heavy gimbal pedestal & Y-arms cradling REFLECTOR
	var gimbal_base := top_deck + Vector3.UP * 1.15
	_b.cyl("metal", gimbal_base, REFLECTOR - Vector3.UP * 1.8, 1.65, 1.35, 16, C_GUNMETAL)
	for sx: float in [-1.0, 1.0]:
		_b.beam("metal", REFLECTOR - Vector3(0, 2.0, 0), REFLECTOR + Vector3(sx * 2.6, 0.2, 0.0), 0.72, 0.85, C_CHAMPAGNE)
		var warn_at := top_deck + Vector3(2.95 * sx, 1.35, -2.95)
		_b.cyl("metal", warn_at - Vector3.UP * 0.55, warn_at, 0.08, 0.06, 8, C_CHAMPAGNE)
		_b.box_at("beacon", warn_at + Vector3.UP * 0.16, Vector3(0.38, 0.28, 0.38),
			Color(C_RED.r, C_RED.g, C_RED.b, 0.25 if sx < 0.0 else 0.75))


func _build_reflector(orientation: Basis, feed: Vector3) -> void:
	# True PBR Champagne-Titanium & Brushed Alloy Segmented Parabolic Dish (ZERO fake self-emission!)
	var dish_mat := StandardMaterial3D.new()
	dish_mat.albedo_color = Color(0.62, 0.65, 0.72)
	dish_mat.metallic = 0.88
	dish_mat.roughness = 0.24
	dish_mat.metallic_specular = 0.86
	dish_mat.emission_enabled = false
	dish_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dish_mat.vertex_color_use_as_albedo = true

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bands := 8
	for sector in DISH_SECTORS:
		var start := float(sector) * DISH_SLICE
		var is_gold_panel := (sector % 4 == 0)
		for band in bands:
			var near := lerpf(0.06, 1.0, float(band) / float(bands))
			var far := lerpf(0.06, 1.0, float(band + 1) / float(bands))
			var panel_tint := Color(0.96, 0.88, 0.76) if (is_gold_panel and band >= 5) else (
				Color(0.84, 0.89, 0.96) if (sector + band) % 2 == 0 else Color(0.68, 0.74, 0.82)
			)
			st.set_color(panel_tint)
			for sub in 3:
				var a0 := start + lerpf(0.008, DISH_SLICE - 0.008, float(sub) / 3.0)
				var a1 := start + lerpf(0.008, DISH_SLICE - 0.008, float(sub + 1) / 3.0)
				var p0 := _dish_point(orientation, a0, near)
				var p1 := _dish_point(orientation, a1, near)
				var p2 := _dish_point(orientation, a0, far)
				var p3 := _dish_point(orientation, a1, far)
				for vertex: Vector3 in [p0, p2, p1, p1, p2, p3]:
					st.add_vertex(vertex * U)

		# Front surface fine radial seam ribs + Rear space-frame stiffening ribs!
		for r_step in 5:
			var r0 := float(r_step) / 5.0
			var r1 := float(r_step + 1) / 5.0
			var fp0 := _dish_point(orientation, start, r0)
			var fp1 := _dish_point(orientation, start, r1)
			_b.beam("metal", fp0, fp1, 0.09, 0.09, C_CHAMPAGNE)

			# Deep rear backing truss rib (-orientation.z)
			var back_d0 := lerpf(1.65, 0.32, r0)
			var back_d1 := lerpf(1.65, 0.32, r1)
			var bp0 := fp0 - orientation.z * back_d0
			var bp1 := fp1 - orientation.z * back_d1
			_b.beam("metal", bp0, bp1, 0.16, 0.16, C_CHAMPAGNE if sector % 2 == 0 else C_GUNMETAL)
			if r_step in [1, 3]:
				_b.beam("metal", fp1, bp1, 0.11, 0.11, C_GUNMETAL)

	st.generate_normals()
	var dish := MeshInstance3D.new()
	dish.name = "ParabolicUplinkReflector"
	dish.mesh = st.commit()
	dish.material_override = dish_mat
	a.root.add_child(dish)

	# Rear Hub Drum, Counterweight Boom & Concentric Backing Ring-Trusses
	var rear_hub := REFLECTOR - orientation.z * 1.45
	_b.cyl("metal", REFLECTOR + orientation.z * 0.25, rear_hub - orientation.z * 1.1, 1.85, 1.35, 18, C_GUNMETAL)
	_b.torus("metal", rear_hub, Basis(orientation.x, orientation.z, orientation.y), 1.92, 0.16, 24, 8, C_CHAMPAGNE)
	for ring_frac: float in [0.40, 0.72, 1.0]:
		var seg_n := 48
		for i in seg_n:
			var a0 := float(i) * TAU / float(seg_n)
			var a1 := float(i + 1) * TAU / float(seg_n)
			var p0 := _dish_point(orientation, a0, ring_frac)
			var p1 := _dish_point(orientation, a1, ring_frac)
			if is_equal_approx(ring_frac, 1.0):
				# Outer armored rim collar + intermittent ice-cyan & gold calibration arcs
				_b.beam("metal", p0, p1, 0.24, 0.28, C_CHAMPAGNE)
				if i % 12 < 5:
					_b.beam("neon", p0 + orientation.z * 0.14, p1 + orientation.z * 0.14, 0.065, 0.065,
						_phase(C_CYAN if (i / 12) % 2 == 0 else C_GOLD_GLOW, float(i) / float(seg_n)))
			else:
				var back_off := lerpf(1.65, 0.32, ring_frac)
				_b.beam("metal", p0 - orientation.z * back_off, p1 - orientation.z * back_off, 0.16, 0.16, C_GUNMETAL)

	# Quad-Strut Aerofoil Sub-Reflector Mount + High-Frequency Quantum Waveguide Feed Pod
	for q in 4:
		var q_ang := TAU * float(q) / 4.0 + PI * 0.25
		var rim_anchor := _dish_point(orientation, q_ang, 0.76)
		var pod_anchor := feed - orientation.z * 0.35 + (orientation.x * cos(q_ang) + orientation.y * sin(q_ang)) * 0.52
		_b.beam("metal", rim_anchor, pod_anchor, 0.16, 0.22, C_CHAMPAGNE)
		_b.beam("neon_soft", rim_anchor.lerp(pod_anchor, 0.15), rim_anchor.lerp(pod_anchor, 0.88),
			0.045, 0.045, _phase(C_CYAN, float(q) * 0.25))

	# Central Cassegrain vertex cone inside dish
	_b.cyl("metal", REFLECTOR, REFLECTOR + orientation.z * 1.45, 0.95, 0.32, 16, C_CHAMPAGNE)
	_b.torus("neon", REFLECTOR + orientation.z * 0.35, Basis(orientation.x, orientation.z, orientation.y),
		1.02, 0.06, 18, 6, _phase(C_CYAN, 0.5))

	# Detailed Waveguide Feed Horn Pod at `feed`
	var pod_axis := Basis(orientation.x, orientation.z, orientation.y)
	_b.cyl("metal", feed - orientation.z * 1.35, feed + orientation.z * 0.95, 0.48, 0.68, 16, C_GUNMETAL)
	_b.cyl("metal", feed - orientation.z * 1.85, feed - orientation.z * 1.30, 0.72, 0.44, 16, C_CHAMPAGNE)
	for ch in 3:
		var cy := -0.85 + float(ch) * 0.62
		_b.torus("metal", feed + orientation.z * cy, pod_axis, 0.72, 0.08, 18, 6, C_CHAMPAGNE)
	# Preserved feed_light emitter core at feed + orientation.z * 0.62!
	_add_feed_light(feed + orientation.z * 0.62, Vector3(0.76, 0.68, 0.76))
	_add_feed_light(feed - orientation.z * 1.65, Vector3(0.54, 0.54, 0.54))


func _dish_point(orientation: Basis, angle: float, radius: float) -> Vector3:
	return REFLECTOR + orientation * Vector3(
		cos(angle) * radius * DISH_RADIUS,
		sin(angle) * radius * DISH_RADIUS,
		DISH_DEPTH * radius * radius
	)


func _add_feed_light(at: Vector3, size: Vector3) -> void:
	var strip := a.box("cool", size, at)
	strip.material_override = strip.material_override.duplicate()
	feed_lights.append(strip)


# ==============================================================================
# 4. CANTILEVERED TRANSPARENT GLASS OBSERVATION SKYWALKS (Outside +-52m, solid=false)
# ==============================================================================

func _build_cantilever_skywalks() -> void:
	# 1. South Grand Overlook (-Z edge: faces the 1,300+ Upper City skyscrapers & 280-380m Nebula Cloud Sea!)
	_build_single_skywalk(
		Vector3(0.0, -0.03, -(DECK_HALF + 0.30)),
		Vector3(0.0, 0.0, -1.0),
		14.8, 34.0, C_CYAN, C_GOLD_GLOW
	)
	# 2. West Bay Overlook (-X edge)
	_build_single_skywalk(
		Vector3(-(DECK_HALF + 0.30), -0.03, -2.0),
		Vector3(-1.0, 0.0, 0.0),
		12.6, 28.0, C_MAGENTA, C_CYAN
	)
	# 3. East Bay Overlook (+X edge)
	_build_single_skywalk(
		Vector3(DECK_HALF + 0.30, -0.03, -2.0),
		Vector3(1.0, 0.0, 0.0),
		12.6, 28.0, C_CYAN, C_MAGENTA
	)
	# 4. North-East Overlook (+Z edge, x in [+8..+32], leaving DockedBluePolice flight lane clear!)
	_build_single_skywalk(
		Vector3(20.0, -0.03, DECK_HALF + 0.30),
		Vector3(0.0, 0.0, 1.0),
		12.0, 24.0, C_GOLD_GLOW, C_CYAN
	)


func _build_single_skywalk(edge_center: Vector3, out_dir: Vector3, reach: float, span_w: float,
		col_a: Color, col_b: Color) -> void:
	var out_n := out_dir.normalized()
	var lat_n := out_n.cross(Vector3.UP).normalized()
	var half_w := span_w * 0.5
	var tip_c := edge_center + out_n * reach

	# Transparent Laminated Sapphire-Glass Floor Deck (see straight down 660m to Cloud Sea & Upper City!)
	var glass_c := edge_center + out_n * (reach * 0.5) - Vector3(0.0, 0.06, 0.0)
	var floor_sz := Vector3(
		absf(out_n.x) * (reach - 0.3) + absf(lat_n.x) * (span_w - 0.4),
		0.10,
		absf(out_n.z) * (reach - 0.3) + absf(lat_n.z) * (span_w - 0.4)
	)
	_b.box_at("skywalk_glass", glass_c, floor_sz, Color(0.85, 0.95, 1.0, 0.92))

	# Seat the ribs below the glass so the upper faces cannot compete for the same depth.
	var rib_y := glass_c.y - floor_sz.y * 0.5 - 0.14
	for s_i in 5:
		var lat_off := lerpf(-half_w, half_w, float(s_i) / 4.0)
		var p0 := edge_center + lat_n * lat_off
		var p1 := tip_c + lat_n * lat_off
		p0.y = rib_y
		p1.y = rib_y
		var thick := 0.42 if (s_i == 0 or s_i == 4) else 0.18
		_b.beam("metal", p0, p1, thick, 0.28, C_CHAMPAGNE if (s_i == 0 or s_i == 4) else C_GUNMETAL)

	for r_i in 5:
		var d_off := float(r_i) / 4.0 * reach
		var rc := edge_center + out_n * d_off
		rc.y = rib_y
		var thick_r := 0.46 if (r_i == 0 or r_i == 4) else 0.18
		_b.beam("metal", rc - lat_n * half_w, rc + lat_n * half_w, thick_r, 0.28, C_CHAMPAGNE)

	# Outer Tip Nose Bumper + Luminous Horizon Cove Strip
	_b.beam("metal", tip_c - lat_n * (half_w + 0.35) - Vector3(0, 0.08, 0),
		tip_c + lat_n * (half_w + 0.35) - Vector3(0, 0.08, 0), 0.56, 0.42, C_CHAMPAGNE)
	_b.beam("neon", tip_c + out_n * 0.34 - lat_n * half_w,
		tip_c + out_n * 0.34 + lat_n * half_w, 0.14, 0.14, _phase(col_a, 0.15))

	# Transparent Glass Wind-Barrier Parapets + Champagne Top Handrails (strictly outside +-52.3m!)
	var rail_h := 1.28
	# Outer front glass parapet
	var front_glass_sz := Vector3(
		absf(out_n.x) * 0.08 + absf(lat_n.x) * (span_w - 0.2),
		rail_h,
		absf(out_n.z) * 0.08 + absf(lat_n.z) * (span_w - 0.2)
	)
	_b.box_at("skywalk_glass", tip_c + Vector3(0.0, rail_h * 0.5, 0.0), front_glass_sz, Color(0.82, 0.96, 1.0, 0.85))
	_b.beam("metal", tip_c - lat_n * half_w + Vector3(0.0, rail_h + 0.05, 0.0),
		tip_c + lat_n * half_w + Vector3(0.0, rail_h + 0.05, 0.0), 0.18, 0.12, C_CHAMPAGNE)
	_b.beam("neon", tip_c - lat_n * half_w + Vector3(0.0, rail_h - 0.04, 0.0),
		tip_c + lat_n * half_w + Vector3(0.0, rail_h - 0.04, 0.0), 0.05, 0.05, _phase(col_b, 0.55))

	# Side glass parapets & heavy diagonal under-deck cantilever struts anchored into tower skirt!
	for s_side: float in [-1.0, 1.0]:
		var s_lat := lat_n * (s_side * half_w)
		var side_start := edge_center + out_n * 0.45 + s_lat
		var side_end := tip_c + s_lat
		var glass_end := side_end - out_n * 0.10
		var side_mid := (side_start + glass_end) * 0.5
		var side_len := side_start.distance_to(glass_end)
		var side_glass_sz := Vector3(
			absf(out_n.x) * side_len + absf(lat_n.x) * 0.08,
			rail_h,
			absf(out_n.z) * side_len + absf(lat_n.z) * 0.08
		)
		_b.box_at("skywalk_glass", side_mid + Vector3(0.0, rail_h * 0.5, 0.0), side_glass_sz, Color(0.82, 0.96, 1.0, 0.85))
		_b.beam("metal", side_start + Vector3(0.0, rail_h + 0.05, 0.0),
			side_end + Vector3(0.0, rail_h + 0.05, 0.0), 0.18, 0.12, C_CHAMPAGNE)
		_b.beam("neon", side_start + Vector3(0.0, 0.08, 0.0),
			glass_end - out_n * 0.04 + Vector3(0.0, 0.08, 0.0), 0.09, 0.09, _phase(col_a, 0.35))

		# Stanchion posts along side & front
		for p_i in 4:
			var sp := side_start.lerp(side_end, float(p_i) / 3.0)
			_b.beam("metal", sp, sp + Vector3(0.0, rail_h + 0.06, 0.0), 0.12, 0.12, C_CHAMPAGNE)

		# Monumental diagonal cantilever raker struts plunging to y = -13.8m on the collar
		var collar_anchor := edge_center - out_n * 4.8 + s_lat * 0.92 + Vector3(0.0, -13.8, 0.0)
		_b.beam("metal", collar_anchor, side_end - out_n * 1.2 - Vector3(0.0, 0.30, 0.0), 0.68, 0.68, C_CHAMPAGNE)
		_b.beam("metal", collar_anchor + Vector3(0.0, 5.2, 0.0), side_start + out_n * (reach * 0.48) - Vector3(0.0, 0.28, 0.0),
			0.46, 0.46, C_GUNMETAL)

	# Sleek Swept Portal Light-Arches over the outer half of the cantilevered skywalk
	for a_idx in 2:
		var d_arch := reach * (0.48 + float(a_idx) * 0.38)
		var ac := edge_center + out_n * d_arch
		var arch_h := 3.6 - float(a_idx) * 0.25
		var l_base := ac - lat_n * half_w
		var r_base := ac + lat_n * half_w
		var l_top := l_base + Vector3(0.0, arch_h, 0.0) + out_n * 0.55
		var r_top := r_base + Vector3(0.0, arch_h, 0.0) + out_n * 0.55
		_b.beam("metal", l_base, l_top, 0.24, 0.24, C_CHAMPAGNE)
		_b.beam("metal", r_base, r_top, 0.24, 0.24, C_CHAMPAGNE)
		_b.beam("metal", l_top, r_top, 0.26, 0.22, C_CHAMPAGNE)
		_b.beam("neon", l_top - Vector3(0.0, 0.14, 0.0), r_top - Vector3(0.0, 0.14, 0.0),
			0.08, 0.08, _phase(col_a if a_idx == 0 else col_b, float(a_idx) * 0.45))


# ==============================================================================
# 5. 3 SYMMETRICAL QUANTUM RELAY BEACON SUB-TOWERS (Outside +-52m, solid=false)
# ==============================================================================

func _build_quantum_relay_subtowers() -> void:
	var specs := [
		{"base": Vector3( 44.0, -5.8,  60.5), "h": 26.0, "col": C_CYAN,    "sec": C_GOLD_GLOW, "seed": 0.15},
		{"base": Vector3( 44.0, -5.8, -60.5), "h": 23.5, "col": C_MAGENTA, "sec": C_GOLD_GLOW, "seed": 0.48},
		{"base": Vector3(-44.0, -5.8, -60.5), "h": 23.5, "col": C_CYAN,    "sec": C_MAGENTA,   "seed": 0.81},
	]
	for sp: Dictionary in specs:
		var bp: Vector3 = sp["base"]
		var h: float = sp["h"]
		var col: Color = sp["col"]
		var sec: Color = sp["sec"]
		var ph: float = sp["seed"]
		var sz_sign := signf(bp.z)

		# Heavy cantilevered structural saddle tying sub-tower into the deck skirt (all outside +-52m!)
		for dx: float in [-2.6, 2.6]:
			var skirt_pt := Vector3(bp.x + dx, -3.6, sz_sign * (DECK_HALF + 0.1))
			_b.beam("metal", skirt_pt, bp + Vector3(dx * 0.75, 0.2, -sz_sign * 1.6), 0.65, 0.65, C_CHAMPAGNE)
			_b.beam("metal", skirt_pt - Vector3(0.0, 8.2, sz_sign * 5.0), bp + Vector3(dx * 0.6, -1.2, 0.0), 0.52, 0.52, C_GUNMETAL)

		# Octagonal/stepped Armored Base Plinth
		_b.cyl("metal", bp - Vector3(0, 1.8, 0), bp + Vector3(0, 0.8, 0), 3.4, 2.6, 8, C_GUNMETAL)
		_b.cyl("metal", bp + Vector3(0, 0.8, 0), bp + Vector3(0, 1.3, 0), 2.75, 2.2, 8, C_CHAMPAGNE)
		_b.torus("neon", bp + Vector3(0, 0.95, 0), Basis.IDENTITY, 2.72, 0.07, 18, 6, _phase(col, ph))

		# Luminous Crystalline Quantum Core Column + Twin Swept Champagne-Titanium Blades
		var top_p := bp + Vector3(0.0, h, 0.0)
		_b.cyl("skywalk_glass", bp + Vector3(0, 1.3, 0), top_p - Vector3(0, 2.2, 0), 0.78, 0.46, 14,
			Color(0.85, 0.96, 1.0, 0.75))
		_b.cyl("neon", bp + Vector3(0, 1.5, 0), top_p - Vector3(0, 2.4, 0), 0.34, 0.18, 10, _phase(col, ph))

		var to_hub := (Vector3(STAR_HUB_LOW.x, bp.y, STAR_HUB_LOW.z) - bp).normalized()
		var side := to_hub.cross(Vector3.UP).normalized()
		for sf: float in [-1.0, 1.0]:
			var b0 := bp + side * (sf * 1.85) + Vector3(0, 0.9, 0)
			var b_mid := bp + side * (sf * 1.35) - to_hub * 0.55 + Vector3(0, h * 0.52, 0)
			var b1 := bp + side * (sf * 0.55) - to_hub * 0.95 + Vector3(0, h + 0.8, 0)
			_b.beam("metal", b0, b_mid, 0.42, 0.68, C_CHAMPAGNE)
			_b.beam("metal", b_mid, b1, 0.30, 0.52, C_CHAMPAGNE)
			_b.beam("neon", b0 + to_hub * 0.32, b1 + to_hub * 0.25, 0.07, 0.07, _phase(sec, ph + 0.3))

		# Floating Gyroscopic Calibration Rings along the Relay Spire
		for rf: float in [0.38, 0.68, 0.92]:
			var ry := bp + Vector3(0.0, h * rf, 0.0)
			var rr := lerpf(1.95, 1.15, rf)
			_b.torus("metal", ry, Basis.IDENTITY, rr, 0.11, 20, 6, C_CHAMPAGNE)
			_b.torus("neon", ry + Vector3(0, 0.14, 0), Basis.IDENTITY, rr * 0.94, 0.055, 20, 6,
				_phase(col if rf < 0.7 else sec, ph + rf))

		# Miniature Phased-Array Dish aimed skyward at STAR_HUB_LOW + Aviation Strobe Tip
		var dish_pos := bp + to_hub * 1.05 + Vector3(0.0, h * 0.74, 0.0)
		var aim_dir := (STAR_HUB_LOW - dish_pos).normalized()
		var d_side := Vector3.UP.cross(aim_dir).normalized()
		var d_basis := Basis(d_side, aim_dir.cross(d_side), aim_dir)
		_b.cyl("metal", dish_pos - aim_dir * 0.45, dish_pos + aim_dir * 0.35, 0.38, 1.55, 16, C_CHAMPAGNE)
		_b.torus("neon", dish_pos + aim_dir * 0.36, Basis(d_basis.x, d_basis.z, d_basis.y), 1.52, 0.06, 20, 6, _phase(col, ph))
		_b.cyl("beam", dish_pos + aim_dir * 0.4, dish_pos + aim_dir * 18.0, 0.22, 1.65, 12, Color(col.r, col.g, col.b, 0.65), false)

		_b.cyl("metal", top_p - Vector3(0, 2.2, 0), top_p + Vector3(0, 2.4, 0), 0.24, 0.08, 8, C_CHAMPAGNE)
		_b.box_at("beacon", top_p + Vector3(0, 2.65, 0), Vector3(0.52, 0.52, 0.52),
			Color(C_RED.r, C_RED.g, C_RED.b, ph))


# ==============================================================================
# 6. HIGH-ALTITUDE +-25 DEG DUAL-TILT INTERLOCKING HOLOGRAPHIC STAR-RING ARRAY
# ==============================================================================

func _build_celestial_star_rings() -> void:
	# Primary Lower Astrolabe Pair at STAR_HUB_LOW (y = 56m above deck = 716m altitude!)
	# Ring A: +25 deg Ice-Cyan x White Precision Astrolabe Star-Ring (R = 46.5m, 93m diameter!)
	var rot_plus25 := Basis.from_euler(Vector3(deg_to_rad(25.0), deg_to_rad(16.0), deg_to_rad(25.0)))
	_b.ribbon_ring("star_ring_cyan", STAR_HUB_LOW, rot_plus25, 46.5, 2.8, 2.5, 96,
		Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.18))
	_b.ribbon_ring("star_ring_cyan", STAR_HUB_LOW, rot_plus25, 43.2, 1.1, 0.9, 80,
		Color(0.55, 0.95, 1.0, 0.62))
	_add_star_ring_filigree(STAR_HUB_LOW, rot_plus25, 48.2, C_CHAMPAGNE, C_CYAN)

	# Ring B: -25 deg Cyber-Magenta x Champagne-Gold Counter-Tilted Star-Ring (R = 41.2m, 82.4m diameter!)
	var rot_minus25 := Basis.from_euler(Vector3(deg_to_rad(-25.0), deg_to_rad(-16.0), deg_to_rad(-25.0)))
	_b.ribbon_ring("star_ring_mag", STAR_HUB_LOW, rot_minus25, 41.2, 2.6, 2.3, 96,
		Color(C_MAGENTA.r, C_MAGENTA.g, C_MAGENTA.b, 0.74))
	_b.ribbon_ring("star_ring_gold", STAR_HUB_LOW, rot_minus25, 38.0, 1.15, 0.95, 80,
		Color(C_GOLD_GLOW.r, C_GOLD_GLOW.g, C_GOLD_GLOW.b, 0.32))
	_add_star_ring_filigree(STAR_HUB_LOW, rot_minus25, 42.8, C_CHAMPAGNE, C_MAGENTA)

	# Secondary Upper Harmonic Crown Pair at STAR_HUB_HIGH (y = 78m above deck = 738m altitude!)
	var rot_high_a := Basis.from_euler(Vector3(deg_to_rad(25.0), deg_to_rad(-38.0), deg_to_rad(-25.0)))
	var rot_high_b := Basis.from_euler(Vector3(deg_to_rad(-25.0), deg_to_rad(38.0), deg_to_rad(25.0)))
	_b.ribbon_ring("star_ring_gold", STAR_HUB_HIGH, rot_high_a, 24.5, 1.85, 1.65, 72,
		Color(C_GOLD_GLOW.r, C_GOLD_GLOW.g, C_GOLD_GLOW.b, 0.22))
	_b.ribbon_ring("star_ring_cyan", STAR_HUB_HIGH, rot_high_b, 20.8, 1.65, 1.45, 72,
		Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.78))


func _add_star_ring_filigree(hub: Vector3, rot: Basis, radius: float, metal_col: Color, glow_col: Color) -> void:
	# 4 Partial Champagne-Titanium Gyroscopic Structural Arcs + Cardinal Calibration Nodes
	for q in 4:
		var base_a := float(q) * (TAU * 0.25) + 0.18
		var span_a := 0.58
		var steps := 8
		for s in steps:
			var a0 := base_a + span_a * (float(s) / float(steps))
			var a1 := base_a + span_a * (float(s + 1) / float(steps))
			var p0 := hub + rot * Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
			var p1 := hub + rot * Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
			_b.beam("metal", p0, p1, 0.34, 0.34, metal_col)
		var node_a := base_a + span_a * 0.5
		var np := hub + rot * Vector3(cos(node_a) * radius, 0.0, sin(node_a) * radius)
		_b.box("metal", Transform3D(rot, np), Vector3(1.4, 0.85, 2.2), metal_col)
		_b.box("neon", Transform3D(rot, np), Vector3(1.65, 0.24, 0.85), _phase(glow_col, float(q) * 0.25))


# ==============================================================================
# 7. COMMIT BATCHED MESHES & PRACTICAL PBR LIGHTING
# ==============================================================================

func _commit_v5_architecture() -> void:
	var mesh := _b.commit()
	var keys := _b.surface_keys()
	# Emit 1 MeshInstance3D per material surface with explicit material_override so BOTH
	# StaticBatch and CookedAssets serialize and render every surface in 1 draw call!
	for i in keys.size():
		var key := keys[i]
		var mat: Material = _mats.get(key, null)
		var sub := ArrayMesh.new()
		var arrs := mesh.surface_get_arrays(i)
		sub.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
		if mat != null:
			sub.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = "V5Deck_" + key
		mi.mesh = sub
		mi.material_override = mat
		mi.scale = Vector3.ONE * U
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 90.0 * U
		a.root.add_child(mi)


func _build_practical_lighting() -> void:
	# High-contrast 4-light PBR rig across the wet brushed-titanium & puddle surface:
	a.light(Vector3(0.0, 11.5, 6.0), Color("a8dcff"), 17.5, 58.0)
	a.light(Vector3(-21.0, 10.5, 24.0), Color("70ccff"), 19.5, 54.0)
	a.light(Vector3(25.0, 9.0, 16.0), Color("ffcb8e"), 15.0, 52.0)
	a.light(Vector3(-16.0, 10.5, -24.0), Color("ff74b8"), 12.0, 48.0)


func _phase(c: Color, p: float) -> Color:
	return Color(c.r, c.g, c.b, fposmod(p, 1.0))
