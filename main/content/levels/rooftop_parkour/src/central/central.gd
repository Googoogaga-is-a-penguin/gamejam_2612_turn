extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## Central V5 Twin-Star Double-Helix Megatower (660 m), rooftop Nebula Antenna Plaza
## and Dual-Tone Cyan x Magenta Nebula Cloud Sea between y = 280 m and 380 m.
## Owned by the rooftop_parkour level (module "central").
##
## The whole module is authored in METRES. A single inner node is positioned at
## the tower centre (0, 0, 5450 m) and scaled by U = 1/0.547, so every shader can
## work in stable metre space while the world itself stays in engine units.
##
## Public API (world units, 100% preserved for level / traffic / boss modules):
##   get_platform()          -> {c, hx, hz, h}
##   get_landing_transform(clearance_u) -> Transform3D (car deck over the landing pad)
##   get_cloud_top()         -> float
##   get_cloud_bottom()      -> float
##   get_tower_center()      -> Vector3
##   get_platform_center()   -> Vector3
##   get_bounds()            -> AABB
##   get_nav_areas()         -> Array of {c, hx, hz, h}

const Builder = preload("res://rooftop_parkour/src/central/builder.gd")
const ScreenBatch = preload("res://rooftop_parkour/src/city/screen_batch.gd")
const Deck := preload("res://rooftop_parkour/src/central/antenna_deck.gd")
const FoldModel := preload("res://team/fold/scenes/phase_boss/phase_boss_model.tscn")
const FoldMotion := preload("res://team/fold/src/enemies/phase_boss/phase_boss_motion.gd")

const U := 1.0 / 0.547
const TOWER_X := 0.0
const TOWER_Z := 5450.0
const TOWER_HALF := 30.0
const DECK_Y := 660.0
const DECK_THICKNESS := 6.0
const WALK_OFF_Z := 9.6
const CLOUD_BOTTOM_M := 280.0
const CLOUD_TOP_M := 380.0
const CLOUD_SIZE_M := 4200.0

const C_CYAN := Color(0.14, 0.90, 1.00)
const C_MAGENTA := Color(1.00, 0.18, 0.62)
const C_AMBER := Color(1.00, 0.72, 0.34)
const C_WHITE := Color(0.88, 0.95, 1.00)
const C_GREEN := Color(0.28, 0.95, 0.72)
const C_RED := Color(1.00, 0.10, 0.08)

const C_CHAMPAGNE := Color(1.06, 0.97, 0.84, 0.0)
const C_TITANIUM := Color(0.86, 0.90, 0.96, 0.0)
const C_GUNMETAL := Color(0.54, 0.58, 0.66, 0.5)
const C_LOUVER := Color(0.56, 0.60, 0.68, 1.0)

# y0, y1, half width (metres) — stepped supertall Sapphire Curtain-Wall shaft.
const SECTIONS := [
	{"y0": 16.0, "y1": 150.0, "h": 30.0},
	{"y0": 150.0, "y1": 300.0, "h": 28.5},
	{"y0": 300.0, "y1": 450.0, "h": 27.0},
	{"y0": 450.0, "y1": 580.0, "h": 25.0},
	{"y0": 580.0, "y1": 642.0, "h": 23.0},
]
const MECH_Y := [54.0, 108.0, 162.0, 216.0, 270.0, 324.0, 378.0, 432.0, 486.0, 540.0, 594.0]
const SKY_LOBBY_Y := [150.0, 300.0, 450.0, 580.0]

const GLYPHS := {
	"V": ["10001", "10001", "10001", "10001", "01010", "01010", "00100"],
	"A": ["00100", "01010", "10001", "10001", "11111", "10001", "10001"],
	"N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
	"T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
}

var _built := false
var _ctx: Dictionary = {}
var _world: Node3D
var _mats: Dictionary = {}
var _normal_fine: ImageTexture
var _normal_coarse: ImageTexture

var _lift_cabs: Array[MeshInstance3D] = []
var _gondolas: Array[MeshInstance3D] = []
var _beacon_pivot: Node3D
var _overlay: MeshInstance3D
var _overlay_mat: ShaderMaterial
var _guide_beams: Array[Node3D] = []
var _searchlights: Array[Node3D] = []
var _time := 0.0
var _sleeping_fold: Node3D
var _sleep_motion: FoldMotion
var _sleep_breath := 0.0

var _cloud_layers: Array[MeshInstance3D] = []
static var _vol_shape_tex: ImageTexture3D
static var _vol_detail_tex: ImageTexture3D
static var _vol_weather_tex: ImageTexture


# ================================================================== lifecycle

func setup(ctx: Dictionary) -> void:
	_ctx = ctx
	process_mode = Node.PROCESS_MODE_ALWAYS
	if "--rooftop-capture" in OS.get_cmdline_user_args():
		var lvl := get_parent()
		var main_r := lvl.get_parent() if lvl != null else null
		if main_r != null:
			main_r.set_meta(&"skip_shader_warmup", true)
	if _built:
		return
	_built = true
	_build_materials()
	_build_world()
	_register_arena_platform()
	if not TurnNativeBridge.is_llvmpipe():
		_ensure_sleeping_fold()
	set_process(true)


func setup_async(ctx: Dictionary, _loading: Node = null) -> void:
	_ctx = ctx
	process_mode = Node.PROCESS_MODE_ALWAYS
	if "--rooftop-capture" in OS.get_cmdline_user_args():
		var lvl := get_parent()
		var main_r := lvl.get_parent() if lvl != null else null
		if main_r != null:
			main_r.set_meta(&"skip_shader_warmup", true)
	if _built:
		return
	_built = true
	var tree := get_tree()
	_build_materials()
	if tree != null:
		await tree.process_frame
	_world = Node3D.new()
	_world.name = "CentralMeters"
	_world.position = Vector3(TOWER_X, 0.0, TOWER_Z) * U
	_world.scale = Vector3(U, U, U)
	add_child(_world)
	if tree != null:
		await tree.process_frame
	_build_base(_world)
	_build_tower_near(_world)
	if tree != null:
		await tree.process_frame
	_build_tower_mid(_world)
	_build_tower_far(_world)
	if tree != null:
		await tree.process_frame
	var deck: Node3D = Deck.build()["node"]
	deck.position = get_platform_center()
	_apply_deck_far_lod(deck)
	add_child(deck)
	if tree != null:
		await tree.process_frame
	_build_clouds(_world)
	_build_corp_landmarks(_world)
	if tree != null:
		await tree.process_frame
	_build_beams(_world)
	_build_far_beacon(_world)
	_build_lights()
	_build_overlay()
	_build_collision()
	_register_arena_platform()
	if not TurnNativeBridge.is_llvmpipe():
		if tree != null:
			await tree.process_frame
		_ensure_sleeping_fold()
	else:
		for lc in _lift_cabs:
			if is_instance_valid(lc): lc.visibility_range_end = 1400.0 * U
		for gd in _gondolas:
			if is_instance_valid(gd): gd.visibility_range_end = 1400.0 * U
	set_process(true)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(_built)


func _process(delta: float) -> void:
	if not _built:
		return
	_time += delta
	_animate_lift_cabs()
	_animate_gondolas()
	if _beacon_pivot != null:
		_beacon_pivot.rotation.y = _time * 0.55
	for i in _searchlights.size():
		_searchlights[i].rotation.y = _time * (0.16 + 0.05 * float(i)) + float(i) * 2.4
	_update_cloud_overlay()
	if is_instance_valid(_sleeping_fold) and _sleeping_fold.visible:
		_sleep_breath += delta
		_sleep_motion.apply(_sleep_motion.sample("wake_intro", 0.0, _sleep_breath))


func _ensure_sleeping_fold() -> void:
	if is_instance_valid(_sleeping_fold):
		return
	_sleeping_fold = FoldModel.instantiate()
	_sleeping_fold.name = "SleepingFold"
	_sleeping_fold.position = get_platform_center() + Deck.FOLD_START * U
	_sleeping_fold.scale = Vector3.ONE * FoldMotion.ARENA_SCALE
	_sleeping_fold.visible = false
	add_child(_sleeping_fold)
	_sleep_motion = FoldMotion.new(_sleeping_fold)
	var rest := _sleep_motion.sample("wake_intro", 0.0)
	_sleep_motion.apply(rest)
	_sleeping_fold.set_motion_lights(0.0, 0.0, 0.0, 0.0, 0.0, rest.lamp_power)


func on_phase(phase: String) -> void:
	var approaching := phase in ["ascent", "finish"]
	if approaching:
		_ensure_sleeping_fold()
	if is_instance_valid(_sleeping_fold):
		_sleeping_fold.visible = approaching


func _half_at(y: float) -> float:
	for s in SECTIONS:
		if y >= float(s["y0"]) and y <= float(s["y1"]):
			return float(s["h"])
	if y < 16.0:
		return TOWER_HALF
	return 23.0


func _helix_radius_at(y: float) -> float:
	# Smoothly clears the sqrt(2)*h square shaft corners at every elevation (e.g. 42.4m at y=110m -> 46.8m)
	# and flares dramatically above y=600m to cradle the overhanging 104x104m (+-52m) Antenna Plaza!
	var h := _half_at(y)
	var base_r := h * 1.41421356 + 4.35
	var flare := smoothstep(596.0, 642.0, y) * 10.2
	return base_r + flare


func _register_arena_platform() -> void:
	if not _ctx.has("arena"):
		return
	var arena = _ctx.get("arena")
	if not (arena is Dictionary):
		return
	var plats = arena.get("platforms", [])
	if not (plats is Array):
		return
	var p := get_platform()
	for q in plats:
		if q is Dictionary and (q.get("c", Vector3.INF) as Vector3).distance_to(p["c"]) < 0.1:
			return
	plats.append(p)
	arena["platforms"] = plats


# ================================================================== materials

func _script_dir() -> String:
	var s = get_script()
	if s is Script and not String(s.resource_path).is_empty():
		return String(s.resource_path).get_base_dir()
	push_error("[central] cannot resolve script directory")
	return "."


func _load_shader(file: String) -> Shader:
	var path := _script_dir().path_join(file)
	var sh: Shader = load(path)
	if sh == null:
		push_error("[central] missing shader " + path)
	return sh


func _make_mat(file: String, params: Dictionary) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(file)
	for k in params:
		mat.set_shader_parameter(String(k), params[k])
	return mat


func _build_materials() -> void:
	_normal_fine = _make_normal_texture(96, 10, 4, 3.0, 1.0, 17)
	_normal_coarse = _make_normal_texture(96, 5, 4, 1.0, 1.0, 91)

	_mats["facade"] = _make_mat("facade.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_detail": 1.0,
		"u_lit": 0.34, "u_emissive": 1.22, "u_bay": 2.4, "u_floor": 4.0,
	})
	_mats["facade_mid"] = _make_mat("facade.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_detail": 0.55,
		"u_lit": 0.40, "u_emissive": 1.38, "u_bay": 2.4, "u_floor": 4.0,
	})
	_mats["facade_far"] = _make_mat("facade.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_detail": 0.0,
		"u_lit": 0.42, "u_emissive": 1.48, "u_bay": 2.4, "u_floor": 4.0,
	})
	_mats["metal"] = _make_mat("metal.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0,
		"u_base": Color(0.38, 0.39, 0.42),
		"u_dark": Color(0.095, 0.110, 0.138),
	})
	_mats["concrete"] = _make_mat("concrete.gdshader", {
		"u_normal": _normal_coarse, "u_seed": 0.0,
	})
	_mats["glass"] = _make_mat("glass.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_emissive": 1.25,
	})
	_mats["glass_dark"] = _make_mat("glass.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.4, "u_emissive": 0.32,
		"u_sky": Color(0.03, 0.055, 0.10), "u_interior": Color(0.06, 0.11, 0.18),
	})
	_mats["neon"] = _make_mat("neon.gdshader", {"u_intensity": 1.12})
	_mats["neon_soft"] = _make_mat("neon.gdshader", {"u_intensity": 0.46})
	_mats["neon_flow"] = _make_mat("neon.gdshader", {"u_intensity": 1.12, "u_flow": true})
	_mats["neon_flow_soft"] = _make_mat("neon.gdshader", {"u_intensity": 0.46, "u_flow": true})
	_mats["holo"] = _make_mat("holo.gdshader", {"u_bright": 1.65})
	_mats["beacon"] = _make_mat("beacon.gdshader", {})
	_mats["pad"] = _make_mat("pad.gdshader", {"u_normal": _normal_fine, "u_seed": 0.0})
	_mats["pad_mid"] = _make_mat("pad.gdshader", {"u_normal": _normal_fine, "u_seed": 0.0})
	_mats["screen"] = _make_mat("screen.gdshader", {"u_bright": 0.85})
	_mats["beam"] = _make_mat("beam.gdshader", {"u_tint": Color(0.35, 0.88, 1.0)})
	_mats["beam_warm"] = _make_mat("beam.gdshader", {
		"u_tint": Color(1.0, 0.68, 0.34), "u_strength": 0.24,
	})
	_mats["glow"] = _make_mat("far_glow.gdshader", {"u_intensity": 0.58})
	_mats["far_glow"] = _mats["glow"]
	_mats["far_halo"] = _make_mat("far_halo.gdshader", {"u_intensity": 0.55})
	_mats["near_halo"] = _make_mat("far_halo.gdshader", {"u_intensity": 0.65})
	_mats["beam_strong"] = _make_mat("beam.gdshader", {"u_tint": Color(0.45, 0.90, 1.0), "u_strength": 0.68})
	_mats["beam_beacon"] = _make_mat("beam.gdshader", {"u_tint": Color(0.52, 0.88, 1.0), "u_strength": 0.22})

	_mats["star_ring_cyan"] = _make_mat("star_ring.gdshader", {
		"u_secondary": Color(0.88, 0.96, 1.0), "u_energy": 2.65, "u_speed": 0.20, "u_ticks": 64.0,
	})
	_mats["star_ring_mag"] = _make_mat("star_ring.gdshader", {
		"u_secondary": Color(1.0, 0.78, 0.40), "u_energy": 2.55, "u_speed": 0.17, "u_ticks": 56.0,
	})

	# Dual-Tone Ice-Cyan x Cyber-Magenta Nebula Cloud Sea (280m..380m)
	_mats["cloud_floor"] = _make_mat("cloud_floor.gdshader", {
		"u_scale": 0.96, "u_edge": CLOUD_SIZE_M * 0.5, "u_seed": 0.0, "u_drift": 0.75,
		"u_shadow": Color(0.015, 0.022, 0.046),
		"u_lit": Color(0.135, 0.190, 0.310),
		"u_cyan": Color(0.14, 0.82, 1.00),
		"u_magenta": Color(1.00, 0.20, 0.62),
	})
	var layer_y := [314.0, 342.0, 370.0]
	for i in 3:
		var li := i + 1
		_mats["cloud_%d" % li] = _make_mat("cloud_layer.gdshader", {
			"u_layer_y": layer_y[i],
			"u_layer_t": float(li) / 3.0,
			"u_alpha": [0.64, 0.72, 0.80][i],
			"u_scale": [1.42, 1.12, 1.72][i],
			"u_cut": [0.41, 0.44, 0.46][i],
			"u_edge": CLOUD_SIZE_M * 0.5,
			"u_seed": float(li) * 7.3,
			"u_drift": 0.72 + 0.24 * float(li),
			"u_shadow": [Color(0.018, 0.026, 0.050), Color(0.024, 0.034, 0.062),
				Color(0.030, 0.042, 0.074)][i],
			"u_lit": [Color(0.150, 0.210, 0.330), Color(0.185, 0.250, 0.380),
				Color(0.220, 0.295, 0.430)][i],
			"u_warm": Color(0.30, 0.16, 0.28),
			"u_rim": Color(0.52, 0.72, 0.98),
			"u_cyan": Color(0.14, 0.82, 1.00),
			"u_magenta": Color(1.00, 0.22, 0.64),
		})
	_mats["puff"] = _make_mat("cloud_puff.gdshader", {
		"u_cyan": Color(0.14, 0.80, 1.00),
		"u_magenta": Color(0.98, 0.22, 0.62),
	})
	_mats["sky"] = _make_mat("sky_preview.gdshader", {})
	_ensure_volumetric_cloud_textures()
	_mats["volumetric_cloud"] = _make_mat("volumetric_cloud_sea.gdshader", {
		"u_shape_tex": _vol_shape_tex,
		"u_detail_tex": _vol_detail_tex,
		"u_weather_tex": _vol_weather_tex,
		"u_box_half": Vector3(2600.0, 72.0, 2800.0),
		"u_tower_xz_local": Vector2(0.0, 750.0),
		"u_unit": U,
		"u_coverage": 0.62,
		"u_density_scale": 0.044,
		"u_drift_speed": 1.0,
		"u_cyan": Color(0.14, 0.84, 1.00),
		"u_magenta": Color(1.00, 0.22, 0.64),
		"u_amber": Color(1.00, 0.74, 0.38),
	})
	_mats["overlay"] = _make_mat("cloud_overlay_3d.gdshader", {})
	_overlay_mat = _mats["overlay"]


func _make_normal_texture(size: int, period: int, octaves: int, stretch_x: float,
		stretch_y: float, seed_v: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var height := PackedFloat32Array()
	height.resize(size * size)
	for y in size:
		for x in size:
			var n := 0.0
			var amp := 0.55
			var freq := float(period)
			var px := float(x) / float(size)
			var py := float(y) / float(size)
			for o in octaves:
				n += amp * _wrap_noise(px * freq * stretch_x, py * freq * stretch_y,
					int(freq), seed_v + o * 31)
				freq *= 2.0
				amp *= 0.5
			height[y * size + x] = n
	for y in size:
		for x in size:
			var xm := (x - 1 + size) % size
			var xp := (x + 1) % size
			var ym := (y - 1 + size) % size
			var yp := (y + 1) % size
			var dx := height[y * size + xp] - height[y * size + xm]
			var dy := height[yp * size + x] - height[ym * size + x]
			var n := Vector3(-dx * 6.0, -dy * 6.0, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5,
				n.z * 0.5 + 0.5, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _wrap_noise(x: float, y: float, period: int, seed_v: int) -> float:
	var xi := int(floor(x))
	var yi := int(floor(y))
	var fx := x - float(xi)
	var fy := y - float(yi)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0 := posmod(xi, period)
	var y0 := posmod(yi, period)
	var x1 := posmod(xi + 1, period)
	var y1 := posmod(yi + 1, period)
	var a := _hash2(x0, y0, seed_v)
	var b := _hash2(x1, y0, seed_v)
	var c := _hash2(x0, y1, seed_v)
	var d := _hash2(x1, y1, seed_v)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


func _hash2(x: int, y: int, seed_v: int) -> float:
	var h := int(x) * 374761393 + int(y) * 668265263 + seed_v * 1274126177
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0x7fffffff) / float(0x7fffffff)


# ================================================================== world

func _build_world() -> void:
	_world = Node3D.new()
	_world.name = "CentralMeters"
	_world.position = Vector3(TOWER_X, 0.0, TOWER_Z) * U
	_world.scale = Vector3(U, U, U)
	add_child(_world)

	_build_base(_world)
	_build_tower_near(_world)
	_build_tower_mid(_world)
	_build_tower_far(_world)
	var deck: Node3D = Deck.build()["node"]
	deck.position = get_platform_center()
	_apply_deck_far_lod(deck)
	add_child(deck)
	_build_clouds(_world)
	_build_corp_landmarks(_world)
	_build_beams(_world)
	_build_far_beacon(_world)
	_build_lights()
	_build_overlay()
	_build_collision()


func _commit(b: Builder, node_name: String, mats: Dictionary, parent: Node,
		rng_begin: float, rng_end: float) -> MeshInstance3D:
	var mesh := b.commit()
	var keys := b.surface_keys()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	_log_mesh(mi, node_name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.extra_cull_margin = 65.0 * U
	for i in keys.size():
		var m: Material = mats.get(keys[i], null)
		if m != null:
			mesh.surface_set_material(i, m)
		mi.set_surface_override_material(i, m)
	if rng_end > 0.0:
		mi.visibility_range_begin = rng_begin * U
		mi.visibility_range_end = rng_end * U
		mi.visibility_range_begin_margin = 40.0 * U
		mi.visibility_range_end_margin = 75.0 * U
	parent.add_child(mi)
	return mi


# ================================================================== tower

func _build_tower_near(parent: Node) -> void:
	var b := Builder.new()
	_build_shaft(b, true, 16.0)
	_build_double_helix_exoskeleton(b, 84, true, 108.0)
	_build_crown(b, true)
	_build_signage(b, true, 16.0)
	_build_facade_detail(b)
	_build_lift_spine(b, 16.0)
	_build_wash_rig(b)
	_build_pipe_rack(b)
	_commit(b, "TowerNear", _mats, parent, 0.0, 1050.0)
	_build_lift_cabs(parent)
	_build_gondolas(parent)


func _build_tower_mid(parent: Node) -> void:
	var b := Builder.new()
	_build_shaft(b, false, 16.0)
	_build_double_helix_exoskeleton(b, 56, false, 108.0)
	_build_crown(b, false)
	_build_signage(b, false, 16.0)
	_build_lift_spine(b, 16.0)
	var mats := _mats.duplicate()
	mats["facade"] = _mats["facade_mid"]
	_commit(b, "TowerMid", mats, parent, 960.0, 3400.0)


func _build_tower_far(parent: Node) -> void:
	var b := Builder.new()
	for s in SECTIONS:
		var y0 := float(s["y0"])
		var y1 := float(s["y1"])
		var h := float(s["h"])
		b.box_at("facade", Vector3(0, (y0 + y1) * 0.5, 0),
			Vector3(2.0 * h, y1 - y0, 2.0 * h), Color(1.0, 0.98, 0.94))
	# Flared crown + 104x104m Antenna Plaza silhouette
	b.box_at("metal", Vector3(0, 648.0, 0), Vector3(93.5, 11.0, 93.5), C_GUNMETAL)
	b.box_at("metal", Vector3(0, 657.0, 0), Vector3(104.0, 6.0, 104.0), C_CHAMPAGNE)
	# Far LOD Double-Helix Silhouette + Glowing Cyan/Magenta Energy Ribbons!
	_build_double_helix_exoskeleton(b, 28, false, 108.0)
	for y in [150.0, 300.0, 450.0, 580.0, 642.0]:
		_square_ring(b, "neon", y, _half_at(y) + 0.9, 0.65, C_CYAN, 0.15)
	_square_ring(b, "neon", 659.2, 52.2, 0.85, C_CYAN, 0.5)
	var mats := _mats.duplicate()
	mats["facade"] = _mats["facade_far"]
	_commit(b, "TowerFar", mats, parent, 3250.0, 12500.0)


func _build_shaft(b: Builder, rich: bool, min_y := 16.0) -> void:
	# 1. Stepped Deep-Sea Sapphire Curtain-Wall Volumes + Champagne-Titanium Setback Cornices
	for s in SECTIONS:
		var y0 := maxf(float(s["y0"]), min_y)
		var y1 := float(s["y1"])
		if y1 <= y0:
			continue
		var h := float(s["h"])
		b.box_at("facade", Vector3(0, (y0 + y1) * 0.5, 0),
			Vector3(2.0 * h, y1 - y0, 2.0 * h), Color(1.04, 0.98, 0.90))
		var ledge_y := y1 + 0.20
		b.box_at("metal", Vector3(0, ledge_y, 0), Vector3(2.0 * h + 1.8, 0.95, 2.0 * h + 1.8), C_CHAMPAGNE)
		_square_ring(b, "neon", ledge_y - 0.52, h + 1.0, 0.22,
			C_CYAN if int(y1) % 2 == 0 else C_MAGENTA, y1 * 0.007)

	# 2. Chamfered Champagne-Titanium Corner Mega-Columns + Recessed Dual-Color Edge Light Channels
	for s in SECTIONS:
		var cy0 := maxf(float(s["y0"]), min_y)
		var cy1 := float(s["y1"])
		if cy1 <= cy0:
			continue
		var ch := float(s["h"])
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.box_at("metal", Vector3(sx * (ch - 1.1), (cy0 + cy1) * 0.5, sz * (ch - 1.1)),
					Vector3(2.8, cy1 - cy0, 2.8), C_CHAMPAGNE)
				b.box_at("metal", Vector3(sx * (ch + 0.15), (cy0 + cy1) * 0.5, sz * (ch + 0.15)),
					Vector3(1.1, cy1 - cy0, 1.1), C_GUNMETAL)
				var ec := _with_phase(C_MAGENTA if sx * sz > 0.0 else C_CYAN, absf(sx * 0.31 + sz * 0.17))
				b.box_at("neon", Vector3(sx * (ch + 0.74), (cy0 + cy1) * 0.5, sz * (ch - 0.85)),
					Vector3(0.13, cy1 - cy0 - 1.2, 0.13), ec)
				b.box_at("neon", Vector3(sx * (ch - 0.85), (cy0 + cy1) * 0.5, sz * (ch + 0.74)),
					Vector3(0.13, cy1 - cy0 - 1.2, 0.13), ec)

	# 3. Mechanical Louver Transfer Bands
	for my in MECH_Y:
		if float(my) < min_y:
			continue
		var h := _half_at(float(my)) + 0.75
		b.box_at("metal", Vector3(0, float(my), 0), Vector3(2.0 * h, 5.2, 2.0 * h), C_LOUVER)
		b.box_at("metal", Vector3(0, float(my) + 2.75, 0), Vector3(2.0 * h + 0.8, 0.45, 2.0 * h + 0.8), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, float(my) - 2.75, 0), Vector3(2.0 * h + 0.8, 0.45, 2.0 * h + 0.8), C_CHAMPAGNE)
		_square_ring(b, "neon_soft", float(my) + 2.95, h + 0.48, 0.18, C_AMBER, float(my) * 0.01)
		_square_ring(b, "neon_soft", float(my) - 2.95, h + 0.48, 0.18, C_CYAN, float(my) * 0.01 + 0.5)

	# 4. Sky-Garden Observation Terraces & Multi-Story Recessed Sky-Garden Atriums (SKY_LOBBY_Y)
	_build_sky_decks(b, rich, min_y)

	for ly in SKY_LOBBY_Y:
		if float(ly) < min_y:
			continue
		var h := _half_at(float(ly) + 6.0)
		# Lush multi-story sapphire glass atrium band + warm golden ceiling & emerald planter plinth
		b.box_at("glass", Vector3(0, float(ly) + 6.5, 0), Vector3(2.0 * h + 0.5, 12.6, 2.0 * h + 0.5),
			Color(0.95, 0.98, 1.0, 1.0))
		b.box_at("metal", Vector3(0, float(ly) - 0.2, 0), Vector3(2.0 * h + 2.6, 1.4, 2.0 * h + 2.6), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, float(ly) + 13.2, 0), Vector3(2.0 * h + 2.6, 1.4, 2.0 * h + 2.6), C_CHAMPAGNE)
		_square_ring(b, "neon", float(ly) + 12.6, h + 1.35, 0.22, C_AMBER, float(ly) * 0.01)
		_square_ring(b, "neon", float(ly) + 0.55, h + 1.15, 0.18, C_GREEN, float(ly) * 0.01 + 0.4)

		# Sculptural Champagne-Titanium V-Truss Atrium Colonnade around all 4 faces of each Sky-Garden!
		var v_bays := 6 if rich else 4
		for k in v_bays:
			var t0 := -h + 4.0 + float(k) * (2.0 * h - 8.0) / float(v_bays)
			var t1 := -h + 4.0 + float(k + 1) * (2.0 * h - 8.0) / float(v_bays)
			var tm := (t0 + t1) * 0.5
			for sz: float in [-1.0, 1.0]:
				var zf := sz * (h + 0.65)
				b.beam("metal", Vector3(t0, float(ly), zf), Vector3(tm, float(ly) + 12.8, zf), 0.36, 0.52, C_CHAMPAGNE)
				b.beam("metal", Vector3(t1, float(ly), zf), Vector3(tm, float(ly) + 12.8, zf), 0.36, 0.52, C_CHAMPAGNE)
			for sx: float in [-1.0, 1.0]:
				var xf := sx * (h + 0.65)
				b.beam("metal", Vector3(xf, float(ly), t0), Vector3(xf, float(ly) + 12.8, tm), 0.52, 0.36, C_CHAMPAGNE)
				b.beam("metal", Vector3(xf, float(ly), t1), Vector3(xf, float(ly) + 12.8, tm), 0.52, 0.36, C_CHAMPAGNE)

	# 5. Signature Champagne-Titanium Vertical Sun-Shading Fins along all 4 Curtain-Wall Faces
	for s in SECTIONS:
		var y0 := maxf(float(s["y0"]), min_y)
		var y1 := float(s["y1"])
		if y1 <= y0:
			continue
		var h := float(s["h"])
		var count := 11 if rich else 7
		for k in count:
			var t := -h + 3.2 + float(k) * (2.0 * h - 6.4) / float(count - 1)
			var fin_col := C_CHAMPAGNE if (k % 2 == 0) else C_TITANIUM
			b.box_at("metal", Vector3(h + 0.42, (y0 + y1) * 0.5, t),
				Vector3(0.88, y1 - y0 - 1.0, 0.38), fin_col)
			b.box_at("metal", Vector3(-h - 0.42, (y0 + y1) * 0.5, t),
				Vector3(0.88, y1 - y0 - 1.0, 0.38), fin_col)
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, h + 0.42),
				Vector3(0.38, y1 - y0 - 1.0, 0.88), fin_col)
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, -h - 0.42),
				Vector3(0.38, y1 - y0 - 1.0, 0.88), fin_col)

	# Horizontal champagne spandrel trims every 16 m
	var y := maxf(24.0, ceilf(min_y / 16.0) * 16.0)
	while y < 640.0:
		var h := _half_at(y) + 0.48
		b.box_at("metal", Vector3(0, y, 0), Vector3(2.0 * h, 0.28, 2.0 * h), C_CHAMPAGNE)
		y += 16.0

	if rich:
		_build_balconies(b, min_y)
		_build_aviation_lights(b, min_y)


# ==============================================================================
# V5 SIGNATURE +-180 DEG SYMMETRIC DOUBLE-HELIX EXOSKELETON MEGA-TRUSS (to 642m)
# ==============================================================================

func _build_double_helix_exoskeleton(b: Builder, segs: int, rich: bool, min_y := 108.0) -> void:
	var y_start := 109.0
	var y_end := 642.0
	var turns := 2.25 # 810 degrees of graceful counter-balanced twin helical ascent!
	var chord_sep := 4.4

	# Structural Champagne-Titanium Launch Collar Ring on the Podium Roof (y = 109m)
	if min_y <= 112.0:
		var r_launch := _helix_radius_at(y_start)
		b.torus("metal", Vector3(0.0, y_start, 0.0), Basis.IDENTITY, r_launch, 1.05, 48, 8, C_CHAMPAGNE)
		b.torus("neon", Vector3(0.0, y_start + 1.15, 0.0), Basis.IDENTITY, r_launch + 0.35, 0.20, 48, 6,
			_with_phase(C_CYAN, 0.1))

	# Intermediate Circular Stabilization Ring-Girders tying both +-180 deg helix strands together!
	for ring_y: float in [216.0, 324.0, 450.0, 580.0, 638.0]:
		if ring_y < min_y:
			continue
		var rr := _helix_radius_at(ring_y)
		b.torus("metal", Vector3(0.0, ring_y, 0.0), Basis.IDENTITY, rr, 0.82, 44, 8, C_CHAMPAGNE)
		b.torus("neon_soft", Vector3(0.0, ring_y - 0.9, 0.0), Basis.IDENTITY, rr + 0.25, 0.16, 44, 6,
			_with_phase(C_AMBER, ring_y * 0.01))

	for strand in 2:
		var phase_offset := float(strand) * PI
		var rail_col := C_CYAN if strand == 0 else C_MAGENTA
		for s in segs:
			var t0 := float(s) / float(segs)
			var t1 := float(s + 1) / float(segs)
			var y0 := lerpf(y_start, y_end, t0)
			var y1 := lerpf(y_start, y_end, t1)
			if y1 < min_y:
				continue
			var r0 := _helix_radius_at(y0)
			var r1 := _helix_radius_at(y1)
			var a0 := phase_offset + t0 * TAU * turns
			var a1 := phase_offset + t1 * TAU * turns

			var dir0 := Vector3(cos(a0), 0.0, sin(a0))
			var dir1 := Vector3(cos(a1), 0.0, sin(a1))
			var p0_low := dir0 * r0 + Vector3(0.0, y0 - chord_sep * 0.5, 0.0)
			var p1_low := dir1 * r1 + Vector3(0.0, y1 - chord_sep * 0.5, 0.0)
			var p0_high := dir0 * r0 + Vector3(0.0, y0 + chord_sep * 0.5, 0.0)
			var p1_high := dir1 * r1 + Vector3(0.0, y1 + chord_sep * 0.5, 0.0)
			var p0_mid := dir0 * (r0 + 0.65) + Vector3(0.0, y0, 0.0)
			var p1_mid := dir1 * (r1 + 0.65) + Vector3(0.0, y1, 0.0)

			# Upper & Lower Champagne-Titanium Mega-Chords
			b.beam("metal", p0_low, p1_low, 1.25, 1.05, C_CHAMPAGNE)
			b.beam("metal", p0_high, p1_high, 1.25, 1.05, C_CHAMPAGNE)

			# Warren Space-Truss Web Diagonals & Vertical Posts
			b.beam("metal", p0_low, p0_high, 0.52, 0.52, C_GUNMETAL)
			if s % 2 == 0:
				b.beam("metal", p0_low, p1_high, 0.56, 0.56, C_TITANIUM)
			else:
				b.beam("metal", p0_high, p1_low, 0.56, 0.56, C_TITANIUM)

			# Dynamic Flowing Ice-Cyan & Cyber-Magenta Neon Energy Rails (+ Champagne-Gold Inner Filament)
			var flow_phase := t0 * 5.0 + float(strand) * 0.5
			b.beam("neon_flow", p0_mid, p1_mid, 0.46, 0.52, _with_phase(rail_col, flow_phase))
			if rich:
				b.beam("neon_flow_soft", p0_high + dir0 * 0.58, p1_high + dir1 * 0.58, 0.16, 0.16,
					_with_phase(C_AMBER, flow_phase + 0.25))

			# Radial Champagne-Titanium Outrigger Tie-Struts anchoring the Double Helix into the Sapphire Shaft!
			if s % 3 == 0:
				var h_shaft := _half_at(y0)
				# Clamp anchor cleanly onto the square shaft perimeter
				var max_c := maxf(absf(dir0.x), absf(dir0.z))
				var shaft_pt := Vector3(dir0.x / max_c * h_shaft, y0 - 2.5, dir0.z / max_c * h_shaft)
				b.beam("metal", shaft_pt, p0_low, 0.78, 0.78, C_CHAMPAGNE)
				if rich:
					b.beam("metal", shaft_pt + Vector3(0.0, 5.0, 0.0), p0_high, 0.52, 0.52, C_GUNMETAL)
					b.box("metal", Transform3D(Basis(Vector3.UP, -a0), p0_mid), Vector3(1.8, 5.2, 1.4), C_CHAMPAGNE)


func _build_sky_decks(b: Builder, rich: bool, min_y := 16.0) -> void:
	# Projecting observation sky-garden rings at main setbacks (kept harmoniously inside the double helix!)
	var decks := [[150.0, 36.5], [300.0, 35.0], [450.0, 33.5], [580.0, 31.8]]
	for d in decks:
		var y := float(d[0])
		if y < min_y:
			continue
		var hh := float(d[1])
		var h := _half_at(y)
		b.box_at("concrete", Vector3(0, y + 0.85, 0), Vector3(2.0 * hh, 2.6, 2.0 * hh),
			Color(0.62, 0.64, 0.68, 1.0))
		b.box_at("metal", Vector3(0, y - 0.65, 0), Vector3(2.0 * hh + 1.0, 0.85, 2.0 * hh + 1.0), C_CHAMPAGNE)
		_square_ring(b, "neon", y - 1.15, hh - 0.2, 0.28, C_AMBER, y * 0.01)

		for i in 8:
			var sa := TAU * float(i) / 8.0 + PI / 8.0
			b.beam("metal", Vector3(cos(sa) * (h + 0.8), y - 14.0, sin(sa) * (h + 0.8)),
				Vector3(cos(sa) * (hh - 1.0), y - 1.0, sin(sa) * (hh - 1.0)),
				0.95, 0.95, C_CHAMPAGNE)

		for sx: float in [-1.0, 1.0]:
			b.box_at("glass", Vector3(sx * (hh - 0.35), y + 2.4, 0), Vector3(0.3, 2.4, 2.0 * hh - 0.8),
				Color(0.85, 0.96, 1.0, 0.9))
			b.box_at("glass", Vector3(0, y + 2.4, sx * (hh - 0.35)), Vector3(2.0 * hh - 0.8, 2.4, 0.3),
				Color(0.85, 0.96, 1.0, 0.9))
			b.box_at("metal", Vector3(sx * (hh - 0.35), y + 3.68, 0), Vector3(0.28, 0.20, 2.0 * hh), C_CHAMPAGNE)
			b.box_at("metal", Vector3(0, y + 3.68, sx * (hh - 0.35)), Vector3(2.0 * hh, 0.20, 0.28), C_CHAMPAGNE)
		_square_ring(b, "neon", y + 3.42, hh - 0.3, 0.16,
			C_CYAN if int(y) % 300 == 0 else C_MAGENTA, y * 0.013)
		if rich:
			for i in 8:
				var a := TAU * float(i) / 8.0
				b.beam("metal", Vector3(cos(a) * (h + 0.8), y - 18.0, sin(a) * (h + 0.8)),
					Vector3(cos(a) * (hh - 1.2), y - 0.7, sin(a) * (hh - 1.2)),
					0.78, 0.78, C_GUNMETAL)


func _build_balconies(b: Builder, min_y := 16.0) -> void:
	var spots := [
		[Vector3(0, 118, -30.6), -1.0], [Vector3(0, 252, -29.6), -1.0],
		[Vector3(30.6, 92, 8), 1.0], [Vector3(29.6, 352, -10), 1.0],
		[Vector3(0, 186, 30.6), 1.0], [Vector3(0, 486, 27.6), 1.0],
		[Vector3(-30.6, 74, -6), -1.0], [Vector3(-27.6, 410, 12), -1.0],
	]
	for s in spots:
		var p: Vector3 = s[0]
		if p.y < min_y:
			continue
		var sx: float = signf(p.x) if absf(p.x) > 1.0 else 0.0
		var sz: float = signf(p.z) if absf(p.z) > 1.0 else 0.0
		var out := Vector3(sx, 0, sz).normalized()
		var side := Vector3(-out.z, 0, out.x)
		var center := p + out * 1.6
		b.box_at("metal", center + Vector3(0, -0.25, 0), Vector3(6.0, 0.35, 3.6), C_CHAMPAGNE)
		for k in 5:
			var t := -2.6 + float(k) * 1.3
			b.box_at("metal", center + side * t + Vector3(0, 0.55, 0) + out * 1.55,
				Vector3(0.10, 1.15, 0.10), C_CHAMPAGNE)
		b.box_at("metal", center + Vector3(0, 1.12, 0) + out * 1.55,
			Vector3(5.6, 0.10, 0.10), C_CHAMPAGNE)
		var door_c := p - out * 0.2
		if sz != 0.0:
			b.box_at("glass", door_c, Vector3(2.0, 2.6, 0.25), Color(0.9, 1.0, 1.0, 1.0))
		else:
			b.box_at("glass", door_c, Vector3(0.25, 2.6, 2.0), Color(0.9, 1.0, 1.0, 1.0))
		b.box_at("neon", door_c + out * 0.2 + Vector3(0, 1.5, 0),
			Vector3(1.9, 0.10, 0.10) if sz != 0.0 else Vector3(0.10, 0.10, 1.9),
			_with_phase(C_AMBER, absf(p.y) * 0.01))


func _build_aviation_lights(b: Builder, min_y := 16.0) -> void:
	for y in [30.0, 90.0, 150.0, 210.0, 270.0, 330.0, 390.0, 450.0, 510.0, 570.0, 630.0]:
		if float(y) < min_y:
			continue
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var h := _half_at(float(y)) + 0.9
				b.box_at("beacon", Vector3(sx * h, float(y), sz * h), Vector3(0.85, 0.85, 0.85),
					Color(C_RED.r, C_RED.g, C_RED.b, _fract_hash(float(y) + sx * 3.0 + sz * 7.0)))


func _build_crown(b: Builder, rich: bool) -> void:
	# Monumental Flared Champagne-Titanium & Sapphire Space-Truss Crown (y = 618..643m)
	# Smoothly transitions the 46x46m upper shaft out to Deck's 93.5x93.5m collar & 104x104m Plaza!
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.box_at("metal", Vector3(sx * 22.0, 634.0, sz * 22.0), Vector3(4.2, 18.0, 4.2), C_CHAMPAGNE)
			# Sweeping corner raker mega-struts cradling the 93.5m collar (at +-46.5m, y = 643m)
			b.beam("metal", Vector3(sx * 23.0, 616.0, sz * 23.0),
				Vector3(sx * 45.8, 643.0, sz * 45.8), 1.65, 1.65, C_CHAMPAGNE)
			b.beam("metal", Vector3(sx * 23.0, 628.0, sz * 23.0),
				Vector3(sx * 45.8, 643.0, sz * 45.8), 1.15, 1.15, C_GUNMETAL)
			b.beam("neon", Vector3(sx * 23.6, 616.0, sz * 23.6),
				Vector3(sx * 46.2, 642.8, sz * 46.2), 0.24, 0.24,
				_with_phase(C_CYAN if sx * sz > 0.0 else C_MAGENTA, 0.3))

	# Cardinal & Intercardinal Radial Cantilever Trusses supporting all 4 sides of the 104m Deck!
	var n_ribs := 16 if rich else 8
	for i in n_ribs:
		var a := TAU * float(i) / float(n_ribs)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var max_c := maxf(absf(dir.x), absf(dir.z))
		var p_in := Vector3(dir.x / max_c * 23.0, 622.0, dir.z / max_c * 23.0)
		var p_out := Vector3(dir.x / max_c * 45.5, 643.0, dir.z / max_c * 45.5)
		b.beam("metal", p_in, p_out, 0.92, 0.92, C_CHAMPAGNE if i % 2 == 0 else C_GUNMETAL)

	# Illuminated Crown Sky-Gallery Ring at y = 636..642.5m (86x86m)
	for sx: float in [-1.0, 1.0]:
		b.box_at("metal", Vector3(0, 636.0, sx * 41.5), Vector3(86.0, 3.2, 4.2), C_CHAMPAGNE)
		b.box_at("metal", Vector3(sx * 41.5, 636.0, 0), Vector3(4.2, 3.2, 78.0), C_CHAMPAGNE)
		b.box_at("glass", Vector3(0, 639.8, sx * 42.6), Vector3(86.0, 4.4, 0.6), Color(0.92, 0.98, 1.0, 1.0))
		b.box_at("glass", Vector3(sx * 42.6, 639.8, 0), Vector3(0.6, 4.4, 86.0), Color(0.92, 0.98, 1.0, 1.0))
	_square_ring(b, "neon", 634.5, 43.2, 0.42, C_CYAN, 0.15)
	_square_ring(b, "neon", 642.2, 43.8, 0.38, C_MAGENTA, 0.65)


# ================================================================== facade detail

func _build_facade_detail(b: Builder) -> void:
	for s in SECTIONS:
		var y0 := maxf(float(s["y0"]), 16.0)
		var y1 := minf(float(s["y1"]), 326.0)
		if y1 <= y0:
			continue
		var h := float(s["h"])
		var bays := 24
		for k in bays + 1:
			var t := -h + float(k) * (2.0 * h) / float(bays)
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, -h - 0.12),
				Vector3(0.16, y1 - y0, 0.24), C_CHAMPAGNE)
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, h + 0.12),
				Vector3(0.16, y1 - y0, 0.24), C_CHAMPAGNE)
			b.box_at("metal", Vector3(-h - 0.12, (y0 + y1) * 0.5, t),
				Vector3(0.24, y1 - y0, 0.16), C_CHAMPAGNE)
			b.box_at("metal", Vector3(h + 0.12, (y0 + y1) * 0.5, t),
				Vector3(0.24, y1 - y0, 0.16), C_CHAMPAGNE)
		var y := y0 + 4.0
		while y < y1:
			b.box_at("metal", Vector3(0, y, -h - 0.18), Vector3(2.0 * h + 0.4, 0.22, 0.36), C_GUNMETAL)
			b.box_at("metal", Vector3(0, y, h + 0.18), Vector3(2.0 * h + 0.4, 0.22, 0.36), C_GUNMETAL)
			b.box_at("metal", Vector3(-h - 0.18, y, 0), Vector3(0.36, 0.22, 2.0 * h + 0.4), C_GUNMETAL)
			b.box_at("metal", Vector3(h + 0.18, y, 0), Vector3(0.36, 0.22, 2.0 * h + 0.4), C_GUNMETAL)
			y += 8.0


# ================================================================== sightseeing lifts

func _build_lift_spine(b: Builder, min_y := 16.0) -> void:
	# External Sapphire-Glass Sightseeing Lift Spines on BOTH +X face AND -Z (South bay-facing) face!
	for s in SECTIONS:
		var y0 := maxf(float(s["y0"]), min_y)
		var y1 := float(s["y1"])
		if y1 <= y0:
			continue
		var h := float(s["h"])
		# +X Sightseeing Spine
		b.box_at("glass", Vector3(h + 0.22, (y0 + y1) * 0.5, 0),
			Vector3(0.36, y1 - y0 - 0.4, 11.4), Color(0.92, 0.98, 1.0, 1.0))
		for sz: float in [-1.0, 1.0]:
			b.box_at("metal", Vector3(h + 0.58, (y0 + y1) * 0.5, sz * 6.0),
				Vector3(0.95, y1 - y0, 0.52), C_CHAMPAGNE)
			b.box_at("metal", Vector3(h + 1.28, (y0 + y1) * 0.5, sz * 5.5),
				Vector3(0.18, y1 - y0, 0.18), C_CHAMPAGNE)
			b.box_at("neon", Vector3(h + 1.38, (y0 + y1) * 0.5, sz * 6.15),
				Vector3(0.14, y1 - y0, 0.14), _with_phase(C_CYAN, 0.25 + sz * 0.15))

		# -Z South Twin-Sightseeing Spine (skipping the y=450..550 logo zones cleanly)
		if y1 <= 450.0 or y0 >= 580.0:
			b.box_at("glass", Vector3(0, (y0 + y1) * 0.5, -h - 0.22),
				Vector3(9.6, y1 - y0 - 0.4, 0.36), Color(0.92, 0.98, 1.0, 1.0))
			for sx: float in [-1.0, 1.0]:
				b.box_at("metal", Vector3(sx * 5.1, (y0 + y1) * 0.5, -h - 0.58),
					Vector3(0.52, y1 - y0, 0.95), C_CHAMPAGNE)
				b.box_at("neon", Vector3(sx * 5.25, (y0 + y1) * 0.5, -h - 1.15),
					Vector3(0.14, y1 - y0, 0.14), _with_phase(C_AMBER, 0.4 + sx * 0.15))


func _build_lift_cabs(parent: Node) -> void:
	# 6 High-Speed Glowing Sightseeing Elevator Cabs (3 on +X spine, 3 on -Z South spine!)
	for i in 6:
		var b := Builder.new()
		var south_cab := i >= 3
		var tint := C_AMBER if (i % 3 == 1) else (C_CYAN if i % 2 == 0 else C_MAGENTA)
		if south_cab:
			b.box_at("metal", Vector3.ZERO, Vector3(2.4, 3.8, 1.6), C_CHAMPAGNE)
			b.box_at("glass", Vector3(0, 0.2, -0.82), Vector3(2.0, 2.8, 0.12), Color(1.0, 1.0, 1.0, 1.0))
			b.box_at("neon", Vector3(0, -1.75, -0.88), Vector3(2.3, 0.16, 0.16), _with_phase(tint, 0.2))
			b.box_at("neon", Vector3(0, 1.75, -0.88), Vector3(2.3, 0.16, 0.16), _with_phase(tint, 0.7))
			b.box_at("neon", Vector3(0, 0.0, -0.92), Vector3(0.18, 2.8, 0.12), _with_phase(C_WHITE, 0.5))
		else:
			b.box_at("metal", Vector3.ZERO, Vector3(1.6, 3.8, 2.4), C_CHAMPAGNE)
			b.box_at("glass", Vector3(0.82, 0.2, 0), Vector3(0.12, 2.8, 2.0), Color(1.0, 1.0, 1.0, 1.0))
			b.box_at("neon", Vector3(0.88, -1.75, 0), Vector3(0.16, 0.16, 2.3), _with_phase(tint, 0.2))
			b.box_at("neon", Vector3(0.88, 1.75, 0), Vector3(0.16, 0.16, 2.3), _with_phase(tint, 0.7))
		var mesh := b.commit()
		var keys := b.surface_keys()
		var mi := MeshInstance3D.new()
		mi.name = "LiftCab%d" % i
		mi.mesh = mesh
		_log_mesh(mi, mi.name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for k in keys.size():
			var m: Material = _mats.get(keys[k], null)
			if m != null:
				mesh.surface_set_material(k, m)
			mi.set_surface_override_material(k, m)
		mi.set_meta("cab_index", i)
		parent.add_child(mi)
		_lift_cabs.append(mi)


func _build_wash_rig(b: Builder) -> void:
	for y in [208.0, 358.0, 518.0]:
		var h := _half_at(float(y)) + 1.0
		b.box_at("metal", Vector3(0, float(y), -h), Vector3(2.0 * h, 0.22, 0.22), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, float(y), h), Vector3(2.0 * h, 0.22, 0.22), C_CHAMPAGNE)
		b.box_at("metal", Vector3(-h, float(y), 0), Vector3(0.22, 0.22, 2.0 * h), C_CHAMPAGNE)
		b.box_at("metal", Vector3(h, float(y), 0), Vector3(0.22, 0.22, 2.0 * h), C_CHAMPAGNE)


func _build_gondolas(parent: Node) -> void:
	for i in 2:
		var b := Builder.new()
		b.box_at("metal", Vector3.ZERO, Vector3(3.0, 0.35, 1.4), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, 0.55, 1.35), Vector3(3.0, 0.9, 0.08), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, 0.55, -1.35), Vector3(3.0, 0.9, 0.08), C_CHAMPAGNE)
		b.box_at("metal", Vector3(-1.45, 0.55, 0), Vector3(0.08, 0.9, 2.8), C_CHAMPAGNE)
		b.box_at("beacon", Vector3(0, 1.05, 0), Vector3(0.24, 0.24, 0.24),
			Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.2))
		for sz: float in [-1.0, 1.0]:
			b.box_at("metal", Vector3(0, 5.0, sz * 1.1), Vector3(0.06, 9.0, 0.06), C_GUNMETAL)
		var mesh := b.commit()
		var keys := b.surface_keys()
		var mi := MeshInstance3D.new()
		mi.name = "WashGondola%d" % i
		mi.mesh = mesh
		_log_mesh(mi, mi.name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for k in keys.size():
			var m: Material = _mats.get(keys[k], null)
			if m != null:
				mesh.surface_set_material(k, m)
			mi.set_surface_override_material(k, m)
		parent.add_child(mi)
		_gondolas.append(mi)


func _build_pipe_rack(b: Builder) -> void:
	for z: float in [-11.0, -3.0, 5.0]:
		b.cyl("metal", Vector3(-31.2, 6.0, z), Vector3(-31.2, 402.0, z), 0.52, 0.52, 10, C_GUNMETAL)
	var y := 24.0
	while y < 400.0:
		b.box_at("metal", Vector3(-30.6, y, -3.0), Vector3(1.5, 0.24, 18.0), C_CHAMPAGNE)
		y += 24.0


# ================================================================== signage & screen frames

func _build_signage(b: Builder, rich: bool, min_y := 16.0) -> void:
	# Multi-tier Armored Champagne-Titanium & Streaming Neon Bezels around all ScreenBatch walls!
	var screen_frames := [
		{"y": 524.0, "w": 46.5, "h": 46.5, "faces": [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)], "c1": C_CYAN, "c2": C_MAGENTA},
		{"y": 456.0, "w": 48.5, "h": 20.0, "faces": [Vector3(0, 0, -1), Vector3(0, 0, 1)], "c1": C_AMBER, "c2": C_CYAN},
		{"y": 232.0, "w": 49.0, "h": 20.5, "faces": [Vector3(0, 0, -1)], "c1": C_MAGENTA, "c2": C_CYAN},
		{"y": 130.0, "w": 51.0, "h": 21.0, "faces": [Vector3(0, 0, -1)], "c1": C_CYAN, "c2": C_AMBER},
	]
	for sf: Dictionary in screen_frames:
		var sy: float = sf["y"]
		if sy < min_y:
			continue
		var sw: float = sf["w"]
		var sh: float = sf["h"]
		var hs := _half_at(sy)
		var c1: Color = sf["c1"]
		var c2: Color = sf["c2"]
		for n: Vector3 in sf["faces"]:
			if n.z != 0.0:
				var zc := n.z * (hs + 0.55)
				b.box_at("metal", Vector3(0, sy, zc), Vector3(sw + 1.6, sh + 1.8, 0.75), C_GUNMETAL)
				b.box_at("metal", Vector3(0, sy + sh * 0.5 + 0.85, zc + n.z * 0.15), Vector3(sw + 2.4, 0.65, 0.95), C_CHAMPAGNE)
				b.box_at("metal", Vector3(0, sy - sh * 0.5 - 0.85, zc + n.z * 0.15), Vector3(sw + 2.4, 0.65, 0.95), C_CHAMPAGNE)
				b.box_at("neon", Vector3(0, sy + sh * 0.5 + 1.25, zc + n.z * 0.45), Vector3(sw + 1.8, 0.36, 0.36), _with_phase(c1, sy * 0.01))
				b.box_at("neon", Vector3(0, sy - sh * 0.5 - 1.25, zc + n.z * 0.45), Vector3(sw + 1.8, 0.36, 0.36), _with_phase(c2, sy * 0.01 + 0.45))
			else:
				var xc := n.x * (hs + 0.55)
				var xw := minf(sw, 2.0 * hs - 4.0)
				b.box_at("metal", Vector3(xc, sy, 0), Vector3(0.75, sh + 1.8, xw + 1.6), C_GUNMETAL)
				b.box_at("neon", Vector3(xc + n.x * 0.45, sy + sh * 0.5 + 1.15, 0), Vector3(0.36, 0.36, xw + 1.4), _with_phase(c1, sy * 0.01 + 0.2))
				b.box_at("neon", Vector3(xc + n.x * 0.45, sy - sh * 0.5 - 1.15, 0), Vector3(0.36, 0.36, xw + 1.4), _with_phase(c2, sy * 0.01 + 0.65))

	# Vertical approach runway chase strips on South (-Z) facade
	for sx: float in [-14.5, 14.5]:
		if 360.0 >= min_y:
			b.box_at("neon_soft", Vector3(sx, 360.0, -_half_at(360.0) - 0.85),
				Vector3(0.38, 150.0, 0.22), _with_phase(C_CYAN, 0.15 + float(sx) * 0.01))
		b.box_at("neon_soft", Vector3(sx, 608.0, -_half_at(608.0) - 0.85),
			Vector3(0.38, 62.0, 0.22), _with_phase(C_CYAN, 0.15 + float(sx) * 0.01))

	if min_y <= 80.0:
		_billboard(b, Vector3(-16.0, 78.0, -_half_at(78.0) - 0.55), Vector3(24.0, 34.0, 0.3),
			Color(0.22, 0.82, 1.0, 0.52) if rich else Color(0.22, 0.82, 1.0, 0.26))
		_billboard(b, Vector3(-_half_at(190.0) - 0.55, 190.0, 6.0), Vector3(0.3, 30.0, 20.0),
			Color(1.0, 0.22, 0.62, 0.48) if rich else Color(1.0, 0.22, 0.62, 0.24))


func _billboard(b: Builder, center: Vector3, size: Vector3, tint: Color) -> void:
	var horizontal := size.x > size.z
	var back := size
	if horizontal:
		back.z = 0.35
		b.box_at("metal", center + Vector3(0, 0, 0.22 * signf(center.z) * -1.0),
			Vector3(size.x + 1.2, size.y + 1.2, 0.35), C_GUNMETAL)
	else:
		back.x = 0.35
		b.box_at("metal", center + Vector3(0.22 * signf(center.x) * -1.0, 0, 0),
			Vector3(0.35, size.y + 1.2, size.z + 1.2), C_GUNMETAL)
	b.box_at("holo", center, back, tint)


# ================================================================== base

func _build_base(parent: Node) -> void:
	var b := Builder.new()
	b.box_at("concrete", Vector3(0, 0.06, 0), Vector3(190.0, 0.30, 190.0),
		Color(0.58, 0.60, 0.64, 1.0))
	var tiers := [
		[120.0, 0.0, 28.0, C_CYAN],
		[104.0, 28.0, 52.0, C_MAGENTA],
		[88.0, 52.0, 78.0, C_AMBER],
		[74.0, 78.0, 108.0, C_CYAN],
	]
	for ti in tiers.size():
		var t: Array = tiers[ti]
		var w := float(t[0])
		var y0 := float(t[1])
		var y1 := float(t[2])
		var nc: Color = t[3]
		b.box_at("facade", Vector3(0, (y0 + y1) * 0.5, 0),
			Vector3(2.0 * w, y1 - y0, 2.0 * w), Color(1.02, 0.97, 0.90))
		b.box_at("concrete", Vector3(0, y1 + 0.65, 0), Vector3(2.0 * w + 2.2, 1.3, 2.0 * w + 2.2),
			Color(0.62, 0.63, 0.66, 1.0))
		b.box_at("metal", Vector3(0, y1 + 1.45, 0), Vector3(2.0 * w + 2.6, 0.45, 2.0 * w + 2.6), C_CHAMPAGNE)
		_square_ring(b, "neon", y1 + 1.15, w + 1.35, 0.32, nc, float(ti) * 0.18)

		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.box_at("metal", Vector3(sx * (w - 2.6), (y0 + y1) * 0.5, sz * (w - 2.6)),
					Vector3(4.6, y1 - y0, 4.6), C_CHAMPAGNE)

		for face in 4:
			for k in 9:
				var tt := -w + 8.0 + float(k) * (2.0 * w - 16.0) / 8.0
				var c := C_CHAMPAGNE if (k + ti) % 2 == 0 else C_GUNMETAL
				if face == 0:
					b.box_at("metal", Vector3(tt, (y0 + y1) * 0.5, -w - 0.42), Vector3(0.85, y1 - y0 - 1.0, 0.85), c)
				elif face == 1:
					b.box_at("metal", Vector3(tt, (y0 + y1) * 0.5, w + 0.42), Vector3(0.85, y1 - y0 - 1.0, 0.85), c)
				elif face == 2:
					b.box_at("metal", Vector3(-w - 0.42, (y0 + y1) * 0.5, tt), Vector3(0.85, y1 - y0 - 1.0, 0.85), c)
				else:
					b.box_at("metal", Vector3(w + 0.42, (y0 + y1) * 0.5, tt), Vector3(0.85, y1 - y0 - 1.0, 0.85), c)

	# Sweeping Twin Helical Podium Launch Buttresses spiraling from y=28m up into the y=109m Launch Ring!
	var r_top := _helix_radius_at(109.0)
	for strand in 2:
		var base_ang := float(strand) * PI - PI * 0.45
		var end_ang := float(strand) * PI
		var rail_c := C_CYAN if strand == 0 else C_MAGENTA
		for s in 14:
			var t0 := float(s) / 14.0
			var t1 := float(s + 1) / 14.0
			var y0 := lerpf(29.0, 109.0, t0)
			var y1 := lerpf(29.0, 109.0, t1)
			var r0 := lerpf(118.0, r_top, pow(t0, 0.78))
			var r1 := lerpf(118.0, r_top, pow(t1, 0.78))
			var a0 := lerpf(base_ang, end_ang, t0)
			var a1 := lerpf(base_ang, end_ang, t1)
			var p0 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p1 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			b.beam("metal", p0, p1, 1.85, 1.55, C_CHAMPAGNE)
			b.beam("neon", p0 + Vector3(0, 1.05, 0), p1 + Vector3(0, 1.05, 0), 0.45, 0.45, _with_phase(rail_c, t0))

	# Grand South Entrance Portal on the 120m Podium
	b.box_at("metal", Vector3(0, 22.0, -62.0), Vector3(48.0, 1.8, 10.5), C_CHAMPAGNE)
	b.box_at("glass", Vector3(0, 11.0, -60.6), Vector3(36.0, 20.0, 0.8), Color(0.88, 0.98, 1.0, 1.0))
	b.box_at("neon", Vector3(0, 21.2, -61.4), Vector3(46.0, 0.24, 0.24), _with_phase(C_CYAN, 0.4))
	b.box_at("neon", Vector3(0, 2.2, -61.4), Vector3(36.0, 0.16, 0.16), _with_phase(C_MAGENTA, 0.8))
	for i in 5:
		b.box_at("concrete", Vector3(0, 0.25 + float(i) * 0.35, -63.5 - float(i) * 1.4),
			Vector3(58.0 - float(i) * 2.0, 0.35, 2.4), Color(0.62, 0.63, 0.66, 1.0))
	b.box_at("neon", Vector3(0, 34.0, -61.4), Vector3(38.0, 0.45, 0.30), _with_phase(C_CYAN, 0.1))
	b.box_at("neon", Vector3(0, 28.5, -61.4), Vector3(30.0, 0.35, 0.25), _with_phase(C_MAGENTA, 0.4))

	for i in 20:
		var a := TAU * float(i) / 20.0
		b.cyl("metal", Vector3(cos(a) * 88.0, 0.0, sin(a) * 88.0),
			Vector3(cos(a) * 88.0, 1.6, sin(a) * 88.0), 0.24, 0.18, 8, C_CHAMPAGNE)
		b.box_at("neon", Vector3(cos(a) * 88.0, 1.65, sin(a) * 88.0), Vector3(0.22, 0.22, 0.22),
			_with_phase(C_AMBER, float(i) * 0.05))
	_billboard(b, Vector3(0, 48.0, -52.6), Vector3(32.0, 14.5, 0.3), Color(0.30, 0.86, 1.0, 0.48))
	_billboard(b, Vector3(53.0, 40.0, 0), Vector3(0.3, 16.0, 30.0), Color(1.0, 0.22, 0.62, 0.45))
	_commit(b, "TowerBase", _mats, parent, 0.0, 0.0)


# ================================================================== legacy platform helpers (kept for compatibility)

func _build_platform_near(parent: Node) -> void:
	var b := Builder.new()
	_build_deck(b, true)
	_build_deck_trim(b)
	_build_railing(b, true)
	_build_landing(b)
	_build_platform_equipment(b, true)
	_build_platform_gate(b)
	_build_platform_beacon(b)
	_build_platform_lights_geo(b, true)
	_commit(b, "PlatformNear", _mats, parent, 0.0, 220.0)
	_build_platform_anim(parent)


func _build_deck(b: Builder, rich: bool) -> void:
	b.box_at("concrete", Vector3(0, 657.0, 0), Vector3(60.0, 6.0, 60.0), Color(0.55, 0.56, 0.58, 1.0))
	b.plate("pad", 0.0, 0.0, 27.6, 27.6, DECK_Y + 0.035, Color.WHITE, Rect2(0, 0, 1, 1))
	if rich:
		for i in 4:
			var a := TAU * float(i) / 4.0 + PI * 0.25
			var p := Vector3(cos(a) * 28.8, DECK_Y + 0.02, sin(a) * 28.8)
			b.box_at("metal", p, Vector3(3.4, 0.5, 3.4), C_GUNMETAL)


func _build_deck_trim(b: Builder) -> void:
	for sx: float in [-1.0, 1.0]:
		b.box_at("metal", Vector3(sx * 29.44, DECK_Y + 0.08, 0), Vector3(1.2, 0.5, 60.08), C_CHAMPAGNE)
		b.box_at("metal", Vector3(0, DECK_Y + 0.08, sx * 29.44), Vector3(57.68, 0.5, 1.2), C_CHAMPAGNE)
		b.box_at("neon", Vector3(sx * 29.9, DECK_Y + 0.12, 0), Vector3(0.10, 0.10, 58.0), _with_phase(C_MAGENTA, 0.3))
		b.box_at("neon", Vector3(0, DECK_Y + 0.12, sx * 29.9), Vector3(58.0, 0.10, 0.10), _with_phase(C_MAGENTA, 0.6))


func _build_railing(b: Builder, rich: bool) -> void:
	var y0 := DECK_Y
	var r := 29.25
	var step := 2.5 if rich else 7.5
	var sides := [
		[Vector3(-r, 0, -r), Vector3(r, 0, -r)],
		[Vector3(r, 0, -r), Vector3(r, 0, r)],
		[Vector3(r, 0, r), Vector3(-r, 0, r)],
		[Vector3(-r, 0, r), Vector3(-r, 0, -r)],
	]
	for si in sides.size():
		var a: Vector3 = sides[si][0]
		var c: Vector3 = sides[si][1]
		var len := a.distance_to(c)
		var n := maxi(2, int(len / step))
		for k in n + 1:
			var t := float(k) / float(n)
			var p := a.lerp(c, t)
			if si == 0 and absf(p.x) < 8.3:
				continue
			b.box_at("metal", Vector3(p.x, y0 + 0.58, p.z), Vector3(0.12, 1.16, 0.12), C_CHAMPAGNE)
		if si == 0:
			for seg in 2:
				var sa := a if seg == 0 else Vector3(8.3, 0, -r)
				var sc := Vector3(-8.3, 0, -r) if seg == 0 else c
				_rail_segment(b, sa, sc, y0, true)
		else:
			_rail_segment(b, a, c, y0, true)


func _rail_segment(b: Builder, a: Vector3, c: Vector3, y0: float, neon: bool) -> void:
	var mid := (a + c) * 0.5
	var len := a.distance_to(c)
	var x_axis := absf(c.x - a.x) > absf(c.z - a.z)
	var size := Vector3(len, 0.09, 0.09) if x_axis else Vector3(0.09, 0.09, len)
	b.box_at("metal", Vector3(mid.x, y0 + 1.14, mid.z), size, C_CHAMPAGNE)
	b.box_at("metal", Vector3(mid.x, y0 + 0.68, mid.z), size, C_GUNMETAL)
	if neon:
		var lsize := Vector3(len - 0.2, 0.035, 0.035) if x_axis else Vector3(0.035, 0.035, len - 0.2)
		b.box_at("neon", Vector3(mid.x, y0 + 1.20, mid.z), lsize, _with_phase(C_CYAN, 0.7 if x_axis else 0.2))


func _build_landing(b: Builder) -> void:
	for side: float in [-1.0, 1.0]:
		b.box_at("neon", Vector3(side * 1.50, DECK_Y + 0.07, WALK_OFF_Z),
			Vector3(0.10, 0.045, 2.5), _with_phase(C_CYAN, 0.0))


func _build_platform_equipment(_b_unused: Builder, _rich: bool) -> void:
	pass


func _build_platform_gate(_b_unused: Builder) -> void:
	pass


func _build_platform_beacon(_b_unused: Builder) -> void:
	pass


func _build_platform_lights_geo(_b_unused: Builder, _rich: bool) -> void:
	pass


func _build_platform_anim(parent: Node) -> void:
	_beacon_pivot = Node3D.new()
	_beacon_pivot.name = "BeaconPivot"
	_beacon_pivot.position = Vector3(-22.0, DECK_Y + 10.3, 22.0)
	parent.add_child(_beacon_pivot)


# ================================================================== beams / landmarks / lights

func _build_far_beacon(parent: Node) -> void:
	var b := Builder.new()
	var bands := [150.0, 300.0, 450.0, 580.0, 658.0]
	for y in bands:
		var h := _half_at(float(y)) + 1.4
		b.box_at("glow", Vector3(0, float(y), -h), Vector3(2.0 * h + 4.0, 2.6, 0.45),
			Color(0.35, 0.88, 1.0, 0.16))
		b.box_at("glow", Vector3(0, float(y), h), Vector3(2.0 * h + 4.0, 2.6, 0.45),
			Color(0.35, 0.88, 1.0, 0.12))
		b.box_at("glow", Vector3(-h, float(y), 0), Vector3(0.45, 2.6, 2.0 * h + 4.0),
			Color(1.0, 0.25, 0.65, 0.12))
		b.box_at("glow", Vector3(h, float(y), 0), Vector3(0.45, 2.6, 2.0 * h + 4.0),
			Color(0.35, 0.88, 1.0, 0.16))
	# Skyward Quantum Uplink Beacon Column above the Star-Rings
	b.cyl("glow", Vector3(0, 680.0, 22.0), Vector3(0, 1020.0, 22.0), 2.8, 28.0, 20,
		Color(0.38, 0.86, 1.0, 0.12), false)
	b.cyl("glow", Vector3(0, 940.0, 22.0), Vector3(0, 1460.0, 22.0), 14.0, 62.0, 16,
		Color(0.45, 0.65, 1.0, 0.05), false)
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "FarBeacon"
	mi.mesh = mesh
	_log_mesh(mi, mi.name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		var m: Material = _mats.get(b.surface_keys()[i], null)
		if m != null:
			mesh.surface_set_material(i, m)
		mi.set_surface_override_material(i, m)
	mi.visibility_range_begin = 1500.0 * U
	mi.visibility_range_begin_margin = 120.0 * U
	mi.visibility_range_end = 13000.0 * U
	parent.add_child(mi)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var halo := MeshInstance3D.new()
	halo.name = "FarHalo"
	halo.mesh = quad
	halo.position = Vector3(0.0, 716.0, 22.0)
	halo.scale = Vector3(165.0, 165.0, 1.0)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	halo.material_override = _mats["far_halo"]
	halo.visibility_range_begin = 1500.0 * U
	halo.visibility_range_end = 13000.0 * U
	parent.add_child(halo)


func _build_corp_landmarks(parent: Node, min_y := 0.0, include_far_rings := true) -> void:
	# Multi-Tier Giant Corporate Holographic Ad Walls embedded along the Sapphire Curtain Wall!
	var batch := ScreenBatch.new()

	# Tier 1 (y = 524m): 4-Face Monumental Aethel Global Data-Center Emblem
	if 524.0 >= min_y:
		var sy := 524.0
		var hs := _half_at(sy) + 0.98
		batch.add_panel("corp_datacenter", Vector3(0, sy, -hs), Vector2(45.0, 45.0), Vector3(0, 0, -1), 3.25)
		batch.add_panel("corp_datacenter", Vector3(0, sy, hs), Vector2(45.0, 45.0), Vector3(0, 0, 1), 2.95)
		batch.add_panel("corp_datacenter", Vector3(-hs, sy, 0), Vector2(42.0, 42.0), Vector3(-1, 0, 0), 2.95)
		batch.add_panel("corp_datacenter", Vector3(hs, sy, 0), Vector2(42.0, 42.0), Vector3(1, 0, 0), 2.95)

	# Tier 2 (y = 456m): Panoramic Riverfront & Wide Cyber Banners
	if 456.0 >= min_y:
		var by := 456.0
		var hb := _half_at(by) + 0.98
		batch.add_panel("corp_riverfront", Vector3(0, by, -hb), Vector2(47.0, 18.8), Vector3(0, 0, -1), 3.05)
		batch.add_panel("corp_riverfront", Vector3(0, by, hb), Vector2(47.0, 18.8), Vector3(0, 0, 1), 2.75)
		batch.add_panel("ad_wide_01", Vector3(-hb, by, 0), Vector2(44.0, 17.6), Vector3(-1, 0, 0), 2.75)
		batch.add_panel("ad_wide_02", Vector3(hb, by, 0), Vector2(44.0, 17.6), Vector3(1, 0, 0), 2.75)

	# Tier 3 (y = 398m, right above the 380m Nebula Cloud Sea!): Twin Portrait & Wanted Holograms
	if 398.0 >= min_y:
		var cy := 398.0
		var hc := _half_at(cy) + 0.98
		batch.add_panel("portrait_01", Vector3(-13.5, cy, -hc), Vector2(20.0, 40.0), Vector3(0, 0, -1), 2.85)
		batch.add_panel("portrait_02", Vector3( 13.5, cy, -hc), Vector2(20.0, 40.0), Vector3(0, 0, -1), 2.85)
		batch.add_panel("wanted_01", Vector3(-hc, cy, 0), Vector2(22.0, 44.0), Vector3(-1, 0, 0), 2.75)
		batch.add_panel("portrait_03", Vector3(hc, cy, 0), Vector2(22.0, 44.0), Vector3(1, 0, 0), 2.75)

	# Tier 4 (y = 232m, below the 280m Cloud Sea — heroic Upper City street/rooftop vista!):
	if 232.0 >= min_y:
		var ly := 232.0
		var hl := _half_at(ly) + 0.98
		batch.add_panel("ad_wide_01", Vector3(0, ly, -hl), Vector2(48.0, 19.2), Vector3(0, 0, -1), 2.95)
		batch.add_panel("portrait_03", Vector3(-hl, ly, -12.0), Vector2(20.0, 40.0), Vector3(-1, 0, 0), 2.70)
		batch.add_panel("wanted_01", Vector3(hl, ly, -12.0), Vector2(20.0, 40.0), Vector3(1, 0, 0), 2.70)

	# Tier 5 (y = 130m, crowning the 108m Stepped Podium!):
	if 130.0 >= min_y:
		var py := 130.0
		var hp := _half_at(py) + 0.98
		batch.add_panel("ad_wide_02", Vector3(0, py, -hp), Vector2(50.0, 20.0), Vector3(0, 0, -1), 2.95)

	batch.commit(parent, "CentralCorpScreens")

	if not include_far_rings:
		return

	# Far-Horizon (+1600m..12000m) +-25 deg Dual-Tilt Holographic Star-Ring Silhouette
	# Matches Deck's STAR_HUB_LOW (y = 660 + 56 = 716m) & STAR_HUB_HIGH (y = 660 + 78 = 738m) 1-to-1!
	var b := Builder.new()
	var hub_low := Vector3(0.0, DECK_Y + 56.0, 22.0)
	var hub_high := Vector3(0.0, DECK_Y + 78.0, 22.0)
	var rot_p25 := Basis.from_euler(Vector3(deg_to_rad(25.0), deg_to_rad(16.0), deg_to_rad(25.0)))
	var rot_m25 := Basis.from_euler(Vector3(deg_to_rad(-25.0), deg_to_rad(-16.0), deg_to_rad(-25.0)))
	b.ribbon_ring("star_ring_cyan", hub_low, rot_p25, 46.5, 3.2, 3.0, 56, Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.18))
	b.ribbon_ring("star_ring_mag", hub_low, rot_m25, 41.2, 3.0, 2.8, 56, Color(C_MAGENTA.r, C_MAGENTA.g, C_MAGENTA.b, 0.74))
	b.ribbon_ring("star_ring_cyan", hub_high, rot_m25, 22.5, 2.2, 2.0, 40, Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.35))
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "CentralHoloRings"
	mi.visibility_range_begin = 1600.0 * U
	mi.visibility_range_begin_margin = 120.0 * U
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		var m: Material = _mats.get(b.surface_keys()[i], null)
		if m != null:
			mesh.surface_set_material(i, m)
		mi.set_surface_override_material(i, m)
	parent.add_child(mi)


func _build_beams(parent: Node) -> void:
	# Approach guide beams tucked cleanly below the 104x104m (+-52m) plaza skirt (y = 656m, z = -53m)
	var b := Builder.new()
	b.cyl("beam", Vector3(-14.0, DECK_Y - 3.5, -53.0), Vector3(-26.0, 600.0, -128.0),
		0.65, 11.0, 16, Color(1, 1, 1, 1), false)
	b.cyl("beam", Vector3(0.0, DECK_Y - 3.5, -53.0), Vector3(0.0, 592.0, -142.0),
		0.70, 13.0, 16, Color(1, 1, 1, 1), false)
	b.cyl("beam", Vector3(14.0, DECK_Y - 3.5, -53.0), Vector3(26.0, 600.0, -128.0),
		0.65, 11.0, 16, Color(1, 1, 1, 1), false)
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "ApproachBeams"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		mesh.surface_set_material(i, _mats["beam"])
		mi.set_surface_override_material(i, _mats["beam"])
	parent.add_child(mi)

	# Vertical Quantum Uplink Sky-Beam rising from the Parabolic Dish (-44, 689, 63.6) on远景!
	var b3 := Builder.new()
	b3.cyl("beam", Vector3(-44.0, DECK_Y + 32.0, 63.6), Vector3(0.0, DECK_Y + 460.0, 22.0),
		1.8, 16.0, 20, Color(0.42, 0.88, 1.0, 1.0), false)
	var mesh3 := b3.commit()
	var mi3 := MeshInstance3D.new()
	mi3.name = "NearBeaconColumn"
	mi3.mesh = mesh3
	mi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi3.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for k in b3.surface_keys().size():
		mesh3.surface_set_material(k, _mats["beam_beacon"])
		mi3.set_surface_override_material(k, _mats["beam_beacon"])
	mi3.visibility_range_begin = 900.0 * U
	mi3.visibility_range_begin_margin = 100.0 * U
	parent.add_child(mi3)

	var b2 := Builder.new()
	b2.cyl("beam_warm", Vector3(-48.0, DECK_Y - 4.0, -53.0), Vector3(-105.0, 535.0, -110.0),
		0.55, 9.5, 14, Color(1, 1, 1, 1), false)
	b2.cyl("beam_warm", Vector3(48.0, DECK_Y - 4.0, -53.0), Vector3(105.0, 535.0, -110.0),
		0.55, 9.5, 14, Color(1, 1, 1, 1), false)
	var mesh2 := b2.commit()
	var mi2 := MeshInstance3D.new()
	mi2.name = "ApproachBeamsWarm"
	mi2.mesh = mesh2
	mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi2.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b2.surface_keys().size():
		mesh2.surface_set_material(i, _mats["beam_warm"])
		mi2.set_surface_override_material(i, _mats["beam_warm"])
	parent.add_child(mi2)


func _build_platform_lights() -> void:
	_add_spot(Vector3(-20.0, DECK_Y + 5.2, 16.0), Vector3(0.0, DECK_Y + 0.2, 0.0),
		Color(0.72, 0.88, 1.0), 48.0, 90.0, 42.0)
	_add_spot(Vector3(20.0, DECK_Y + 5.2, -16.0), Vector3(0.0, DECK_Y + 0.2, 0.0),
		Color(1.0, 0.78, 0.55), 42.0, 90.0, 40.0)


func _build_lights() -> void:
	# Architectural grazing uplights revealing Champagne-Titanium Fins & Double-Helix Chords!
	_add_spot(Vector3(-24.0, 155.0, -44.0), Vector3(-16.0, 340.0, -32.0),
		Color(0.55, 0.86, 1.0), 52.0, 280.0, 34.0)
	_add_spot(Vector3(24.0, 340.0, -42.0), Vector3(14.0, 530.0, -29.0),
		Color(1.0, 0.78, 0.54), 52.0, 280.0, 34.0)
	_add_spot(Vector3(44.0, 210.0, 18.0), Vector3(32.0, 410.0, 12.0),
		Color(1.0, 0.42, 0.74), 44.0, 260.0, 30.0)
	_add_spot(Vector3(-42.0, 465.0, -18.0), Vector3(-28.0, 635.0, -12.0),
		Color(0.58, 0.88, 1.0), 46.0, 240.0, 30.0)


func _add_spot(pos_m: Vector3, target_m: Vector3, color: Color, energy: float,
		range_m: float, angle_deg: float) -> void:
	var l := SpotLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.spot_range = range_m * U
	l.spot_angle = angle_deg
	l.spot_angle_attenuation = 1.2
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 950.0 * U
	l.distance_fade_length = 250.0 * U
	l.light_specular = 0.85
	add_child(l)
	l.position = (Vector3(TOWER_X, 0, TOWER_Z) + pos_m) * U
	l.basis = Basis.looking_at(target_m - pos_m, Vector3.UP)


func _add_omni(pos_m: Vector3, color: Color, energy: float, range_m: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m * U
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 400.0 * U
	l.distance_fade_length = 120.0 * U
	add_child(l)
	l.position = (Vector3(TOWER_X, 0, TOWER_Z) + pos_m) * U


# ================================================================== clouds (280m..380m)

static func _ensure_volumetric_cloud_textures() -> void:
	# Headless Godot cannot serialize the volume slices stored in ImageTexture3D.
	if DisplayServer.get_name() == "headless":
		return
	if _vol_shape_tex != null and _vol_detail_tex != null and _vol_weather_tex != null:
		return
	var t0 := Time.get_ticks_usec()
	# 1. C++ Native Seamless 3D Inverted Cellular-Worley Cumulus Billow Texture (48 x 24 x 48, L8)
	var fn_shape := FastNoiseLite.new()
	fn_shape.seed = 20261204
	fn_shape.noise_type = FastNoiseLite.TYPE_CELLULAR
	fn_shape.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	fn_shape.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	fn_shape.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_shape.fractal_octaves = 3
	fn_shape.fractal_lacunarity = 2.05
	fn_shape.fractal_gain = 0.52
	fn_shape.frequency = 0.125
	var shape_slices := fn_shape.get_seamless_image_3d(48, 24, 48, true)
	_vol_shape_tex = ImageTexture3D.new()
	_vol_shape_tex.create(shape_slices[0].get_format(), 48, 24, 48, false, shape_slices)

	# 2. C++ Native Seamless 3D High-Frequency Turbulent Wisp Erosion Texture (32 x 24 x 32, L8)
	var fn_det := FastNoiseLite.new()
	fn_det.seed = 909173
	fn_det.noise_type = FastNoiseLite.TYPE_CELLULAR
	fn_det.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	fn_det.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	fn_det.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_det.fractal_octaves = 3
	fn_det.frequency = 0.21
	var det_slices := fn_det.get_seamless_image_3d(32, 24, 32, true)
	_vol_detail_tex = ImageTexture3D.new()
	_vol_detail_tex.create(det_slices[0].get_format(), 32, 24, 32, false, det_slices)

	# 3. C++ Native Seamless 2D Macro Weather & Cumulus Height Map (128 x 128, L8)
	var fn_w := FastNoiseLite.new()
	fn_w.seed = 55119
	fn_w.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn_w.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_w.fractal_octaves = 4
	fn_w.frequency = 0.032
	var w_img := fn_w.get_seamless_image(128, 128, false, false, 0.45)
	_vol_weather_tex = ImageTexture.create_from_image(w_img)

	var dt_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	print("[central] C++ 3D volumetric cloud textures baked: %.1f ms" % dt_ms)


func _build_clouds(parent: Node, _height_offset := 0.0, _with_puffs := true) -> void:
	_ensure_volumetric_cloud_textures()
	var box := BoxMesh.new()
	box.size = Vector3(5200.0, 144.0, 5600.0)
	var mat: ShaderMaterial = _mats.get("volumetric_cloud")
	box.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "CloudVolumetricSea"
	mi.mesh = box
	mi.material_override = mat
	if mat != null:
		mat.render_priority = 12
	# Centered at z = -750m relative to Central Tower (5450m) -> covers z = 1900m..7500m (entire Upper City & Tower).
	mi.position = Vector3(0.0, 332.0, -750.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.extra_cull_margin = 2400.0
	mi.ignore_occlusion_culling = true
	if TurnNativeBridge.is_llvmpipe():
		mi.visible = false
	parent.add_child(mi)
	_cloud_layers.append(mi)


func _build_overlay() -> void:
	_overlay = MeshInstance3D.new()
	_overlay.name = "CloudOverlayQuad"
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_overlay.mesh = quad
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_overlay.extra_cull_margin = 200.0
	_overlay.material_override = _overlay_mat
	_overlay.visible = false
	add_child(_overlay)


func _update_cloud_volumetric_gate(cam_y_m: float) -> void:
	if not TurnNativeBridge.is_llvmpipe():
		return
	var want_vis := cam_y_m >= 165.0
	for cl in _cloud_layers:
		if is_instance_valid(cl) and cl.visible != want_vis:
			cl.visible = want_vis


func _update_cloud_overlay() -> void:
	var vp_c := get_viewport() if is_inside_tree() else null
	var cam_c := vp_c.get_camera_3d() if vp_c != null else null
	if cam_c != null:
		_update_cloud_volumetric_gate(cam_c.global_position.y / U)
	if _overlay == null or _overlay_mat == null:
		return
	# CloudVolumetricSea raymarches seamlessly inside [260m, 404m] with zero near-plane clipping;
	# keep only a delicate visor mist hint right inside the densest condensation core.
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var y_m := cam.global_position.y / U
	var tower_w := Vector3(TOWER_X, 0, TOWER_Z) * U
	var dxz := Vector2(cam.global_position.x - tower_w.x, cam.global_position.z - tower_w.z + 750.0 * U).length() / U
	var vert := smoothstep(285.0, 315.0, y_m) * (1.0 - smoothstep(350.0, 385.0, y_m))
	var radial := 1.0 - smoothstep(2400.0, 2800.0, dxz)
	var immersion := clampf(vert * radial, 0.0, 1.0) * 0.14
	_overlay_mat.set_shader_parameter("u_immersion", immersion)
	if immersion <= 0.008:
		_overlay.visible = false
		return
	_overlay.visible = true
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var dist := 0.5
	var h := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) * 1.25
	var w := h * aspect * 1.25
	var b := cam.global_transform.basis
	_overlay.global_transform = Transform3D(
		b.scaled(Vector3(w, h, 1.0)),
		cam.global_position - b.z * dist)


# ================================================================== animation

func _animate_lift_cabs() -> void:
	for mi in _lift_cabs:
		if not is_instance_valid(mi):
			continue
		var idx := int(mi.get_meta("cab_index", 0))
		if idx < 3:
			# +X Sightseeing Spine (full 30m..620m run)
			var base := 30.0 + float(idx) * 185.0
			var span := 585.0
			var speed := 20.0 + float(idx) * 6.5
			var t := fmod(_time * speed + base * 1.7, span * 2.0)
			var y := base + (t if t < span else span * 2.0 - t)
			var h := _half_at(y)
			mi.position = Vector3(h + 1.38, y, -3.6 + float(idx) * 3.6)
		else:
			# -Z South Sightseeing Spine (145m..442m run, clear of podium & 524m emblem)
			var s_idx := idx - 3
			var span_s := 292.0
			var speed_s := 19.0 + float(s_idx) * 5.5
			var t_s := fmod(_time * speed_s + float(s_idx) * 95.0, span_s * 2.0)
			var y_s := 148.0 + (t_s if t_s < span_s else span_s * 2.0 - t_s)
			var h_s := _half_at(y_s)
			mi.position = Vector3(-3.2 + float(s_idx) * 3.2, y_s, -h_s - 1.38)


func _animate_gondolas() -> void:
	for i in _gondolas.size():
		var mi: MeshInstance3D = _gondolas[i]
		if not is_instance_valid(mi):
			continue
		if i == 0:
			var y := 216.0
			var x := sin(_time * 0.06) * 22.0
			mi.position = Vector3(x, y, -_half_at(y) - 1.6)
		else:
			var y := 366.0
			var z := sin(_time * 0.045 + 1.7) * 20.0
			mi.position = Vector3(-_half_at(y) - 1.6, y, z)


# ================================================================== collision / API

func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "CentralCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	add_child(body)
	_add_box_shape(body, Vector3(TOWER_X, 0, TOWER_Z) * U + Vector3(0, 330.0 * U, 0),
		Vector3(60.0 * U, 660.0 * U, 60.0 * U))


func _add_box_shape(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	cs.global_position = center


func _log_mesh(mi: MeshInstance3D, label: String) -> void:
	var mesh := mi.mesh
	if mesh == null:
		return
	for i in mesh.get_surface_count():
		var idx: int = mesh.surface_get_array_index_len(i)
		var verts: int = mesh.surface_get_array_len(i)
		if idx % 3 != 0:
			push_warning("[central] bad index count %s surf=%d verts=%d idx=%d" % [
				label, i, verts, idx])


func get_platform() -> Dictionary:
	return {
		"c": Vector3(TOWER_X, 0.0, TOWER_Z) * U,
		"hx": Deck.DECK_HALF * U,
		"hz": Deck.DECK_HALF * U,
		"h": DECK_Y * U,
	}


func get_platform_center() -> Vector3:
	return Vector3(TOWER_X, DECK_Y, TOWER_Z) * U


static func deck_center_m() -> Vector3:
	return Vector3(TOWER_X, DECK_Y, TOWER_Z)


static func deck_arrival() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.05, WALK_OFF_Z) * U)


func get_arrival_transform() -> Transform3D:
	var arrival := deck_arrival()
	arrival.origin += get_platform_center()
	return arrival


## Builds the V5 Under-Deck 660m Double-Helix Crown Shaft + 280..380m Dual-Tone Nebula Cloud Sea
## for `antenna_plaza` (where local y = 0 corresponds to DECK_Y = 660 m).
## Looking down through the cantilevered glass skywalks reveals the double-helix shaft plunging
## into the cyan x magenta cloud sea, with Upper City lights sparkling through cloud rifts!
static func build_antenna_undervista() -> Node3D:
	var source := new()
	source._build_materials()
	var view := Node3D.new()
	view.name = "CentralUnderdeckVista"
	var metres := Node3D.new()
	metres.name = "UnderdeckMeters"
	metres.scale = Vector3.ONE * U
	metres.position.y = -DECK_Y * U
	view.add_child(metres)

	var b := Builder.new()
	source._build_shaft(b, true, 260.0)
	source._build_double_helix_exoskeleton(b, 64, true, 260.0)
	source._build_crown(b, true)
	source._build_signage(b, true, 260.0)
	source._build_lift_spine(b, 260.0)
	source._commit(b, "UnderdeckTowerCrown", source._mats, metres, 0.0, 0.0)

	source._build_corp_landmarks(metres, 260.0, false)
	source._build_clouds(metres, 0.0, false)
	source._build_beams(metres)
	source.free()
	return view


static func restore_antenna_cloud_textures(arena_root: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cloud := arena_root.get_node_or_null("CentralUnderdeckVista/UnderdeckMeters/CloudVolumetricSea") as MeshInstance3D
	if cloud == null or not cloud.material_override is ShaderMaterial:
		return
	_ensure_volumetric_cloud_textures()
	var material := cloud.material_override as ShaderMaterial
	material.set_shader_parameter("u_shape_tex", _vol_shape_tex)
	material.set_shader_parameter("u_detail_tex", _vol_detail_tex)
	material.set_shader_parameter("u_weather_tex", _vol_weather_tex)


static func build_landing_view() -> Node3D:
	var source := new()
	source._build_materials()
	var view := Node3D.new()
	view.name = "CentralTowerLanding"
	var metres := Node3D.new()
	metres.scale = Vector3.ONE * U
	metres.position.y = -DECK_Y * U
	view.add_child(metres)
	source._build_platform_near(metres)
	source._build_clouds(metres, -DECK_Y, false)
	source._build_beams(metres)
	source._build_platform_lights()
	for light in source.get_children():
		source.remove_child(light)
		light.position -= deck_center_m() * U
		view.add_child(light)
	source.free()
	return view


static func deck_solids() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var parts := [
		[Vector3(0, -3, 0), Vector3(60, 6, 60)],
		[Vector3(0, 3.0, 25.0), Vector3(16.2, 6.6, 6.2)],
		[Vector3(-20.0, 2.4, 20.0), Vector3(10.0, 4.8, 8.0)],
		[Vector3(0, 0.60, 29.25), Vector3(58.5, 1.20, 0.12)],
		[Vector3(-22, 0.50, 22), Vector3(2.4, 1.0, 2.4)],
	]
	for side: float in [-1.0, 1.0]:
		parts.append([Vector3(side * 29.25, 0.60, 0), Vector3(0.12, 1.20, 58.5)])
		parts.append([Vector3(side * 18.775, 0.60, -29.25), Vector3(20.95, 1.20, 0.12)])
		parts.append([Vector3(17.0, 1.60, 19.5 + side * 3.0), Vector3(7.0, 3.2, 4.6)])
		parts.append([Vector3(22.0, 0.65, -16.75 + side * 2.25), Vector3(1.0, 1.3, 1.0)])
		parts.append([Vector3(side * 10.5, 0.9, 20.0), Vector3(1.4, 1.8, 0.8)])
		for depth: float in [-26.0, 26.0]:
			parts.append([Vector3(side * 26.0, 2.5, depth), Vector3(0.48, 5.0, 0.48)])
	for i in 3:
		parts.append([Vector3(-8.0 + float(i) * 3.4, 1.35, 26.2), Vector3(2.4, 2.6, 1.4)])
	for i in 6:
		var angle := TAU * float(i) / 6.0 + PI / 6.0
		var pod := Vector3(cos(angle) * 15.5, 0.3, sin(angle) * 15.5)
		parts.append([pod, Vector3(1.6, 0.55, 1.6)])
	for i in 4:
		var p := Vector3(-24.0 + float(i % 2) * 3.2, 0.8, -16.0 - float(i / 2) * 2.6)
		parts.append([p, Vector3(2.6, 1.5, 1.9)])
	for part: Array in parts:
		var size: Vector3 = part[1] * U
		boxes.append(AABB(part[0] * U - size * 0.5, size))
	return boxes


func get_landing_transform(clearance_u: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI), get_platform_center() + Vector3.UP * clearance_u)


func get_cloud_top() -> float:
	return CLOUD_TOP_M * U


func get_cloud_bottom() -> float:
	return CLOUD_BOTTOM_M * U


func get_tower_center() -> Vector3:
	return Vector3(TOWER_X, 0.0, TOWER_Z) * U


func get_bounds() -> AABB:
	return AABB(Vector3((TOWER_X - 32.0) * U, 0.0, (TOWER_Z - 32.0) * U),
		Vector3(64.0 * U, (DECK_Y + 14.0) * U, 64.0 * U))


func get_nav_areas() -> Array:
	return [get_platform()]


# ================================================================== helpers

func _square_ring(b: Builder, key: String, y: float, half: float, thick: float,
		color: Color, phase: float) -> void:
	var c := _with_phase(color, phase)
	b.box_at(key, Vector3(0, y, -half), Vector3(2.0 * half, thick, thick), c)
	b.box_at(key, Vector3(0, y, half), Vector3(2.0 * half, thick, thick), c)
	b.box_at(key, Vector3(-half, y, 0), Vector3(thick, thick, 2.0 * half), c)
	b.box_at(key, Vector3(half, y, 0), Vector3(thick, thick, 2.0 * half), c)


func _with_phase(c: Color, phase: float) -> Color:
	return Color(c.r, c.g, c.b, fposmod(phase, 1.0))


func _fract_hash(v: float) -> float:
	return fposmod(sin(v * 12.9898) * 43758.5453, 1.0)


func _apply_deck_far_lod(deck: Node) -> void:
	if deck == null:
		return
	for ch in deck.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			mi.visibility_range_end = 1720.0 * U
			mi.visibility_range_end_margin = 120.0 * U
		elif ch is OmniLight3D:
			var ol := ch as OmniLight3D
			ol.distance_fade_enabled = true
			ol.distance_fade_begin = 320.0 * U
			ol.distance_fade_length = 80.0 * U
