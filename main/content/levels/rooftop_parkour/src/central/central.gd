extends Node3D
## Central megatower, rooftop landing platform and the cloud decks between
## y = 280 m and 380 m.  Owned by the rooftop_parkour level (module "central").
##
## The whole module is authored in METRES.  A single inner node is positioned at
## the tower centre (0, 0, 5450 m) and scaled by U = 1/0.547, so every shader can
## work in stable metre space while the world itself stays in engine units.
##
## Public API (world units, as required by the level / traffic modules):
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

const C_CYAN := Color(0.12, 0.90, 1.00)
const C_MAGENTA := Color(1.00, 0.12, 0.60)
const C_AMBER := Color(1.00, 0.55, 0.12)
const C_WHITE := Color(0.86, 0.94, 1.00)
const C_GREEN := Color(0.35, 1.00, 0.70)
const C_RED := Color(1.00, 0.10, 0.08)

# y0, y1, half width (metres) — 1.0-1.5 m setbacks per section.
const SECTIONS := [
	{"y0": 16.0, "y1": 150.0, "h": 30.0},
	{"y0": 150.0, "y1": 300.0, "h": 28.5},
	{"y0": 300.0, "y1": 450.0, "h": 27.0},
	{"y0": 450.0, "y1": 580.0, "h": 25.0},
	{"y0": 580.0, "y1": 642.0, "h": 23.0},
]
const MECH_Y := [54.0, 108.0, 162.0, 216.0, 270.0, 324.0, 378.0, 432.0, 486.0, 540.0, 594.0]
const SKY_LOBBY_Y := [150.0, 300.0, 450.0, 580.0]

# 5x7 block glyphs for the corporate sign.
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

var _cloud_layers: Array[MeshInstance3D] = []


# ================================================================== lifecycle

func setup(ctx: Dictionary) -> void:
	_ctx = ctx
	# keep the camera-following cloud wash running even when capture tools freeze
	# the rest of the level
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _built:
		return
	_built = true
	_build_materials()
	_build_world()
	_register_arena_platform()
	set_process(true)


func setup_async(ctx: Dictionary, _loading: Node = null) -> void:
	_ctx = ctx
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	_build_platform_near(_world)
	_build_platform_mid(_world)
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


func _half_at(y: float) -> float:
	for s in SECTIONS:
		if y >= float(s["y0"]) and y <= float(s["y1"]):
			return float(s["h"])
	if y < 16.0:
		return TOWER_HALF
	return 23.0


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
		"u_lit": 0.26, "u_emissive": 0.80, "u_bay": 2.0, "u_floor": 4.0,
	})
	_mats["facade_mid"] = _make_mat("facade.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_detail": 0.4,
		"u_lit": 0.52, "u_emissive": 1.45, "u_bay": 2.0, "u_floor": 4.0,
	})
	_mats["facade_far"] = _make_mat("facade.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_detail": 0.0,
		"u_lit": 0.48, "u_emissive": 1.55, "u_bay": 2.0, "u_floor": 4.0,
	})
	_mats["metal"] = _make_mat("metal.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0,
	})
	_mats["concrete"] = _make_mat("concrete.gdshader", {
		"u_normal": _normal_coarse, "u_seed": 0.0,
	})
	_mats["glass"] = _make_mat("glass.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.0, "u_emissive": 1.2,
	})
	_mats["glass_dark"] = _make_mat("glass.gdshader", {
		"u_normal": _normal_fine, "u_seed": 0.4, "u_emissive": 0.30,
		"u_sky": Color(0.02, 0.035, 0.055), "u_interior": Color(0.05, 0.09, 0.13),
	})
	_mats["neon"] = _make_mat("neon.gdshader", {})
	_mats["neon_soft"] = _make_mat("neon.gdshader", {"u_intensity": 0.36})
	_mats["holo"] = _make_mat("holo.gdshader", {"u_bright": 1.5})
	_mats["beacon"] = _make_mat("beacon.gdshader", {})
	_mats["pad"] = _make_mat("pad.gdshader", {"u_normal": _normal_fine, "u_seed": 0.0})
	_mats["pad_mid"] = _make_mat("pad.gdshader", {"u_normal": _normal_fine, "u_seed": 0.0})
	_mats["screen"] = _make_mat("screen.gdshader", {"u_bright": 0.75})
	_mats["beam"] = _make_mat("beam.gdshader", {"u_tint": Color(0.35, 0.85, 1.0)})
	_mats["beam_warm"] = _make_mat("beam.gdshader", {
		"u_tint": Color(1.0, 0.62, 0.28), "u_strength": 0.22,
	})
	_mats["far_glow"] = _make_mat("far_glow.gdshader", {"u_intensity": 0.55})
	_mats["far_halo"] = _make_mat("far_halo.gdshader", {"u_intensity": 0.55})
	_mats["near_halo"] = _make_mat("far_halo.gdshader", {"u_intensity": 0.7})
	_mats["beam_strong"] = _make_mat("beam.gdshader", {"u_tint": Color(0.5, 0.9, 1.0), "u_strength": 0.68})
	_mats["beam_beacon"] = _make_mat("beam.gdshader", {"u_tint": Color(0.55, 0.86, 1.0), "u_strength": 0.20})
	_mats["cloud_floor"] = _make_mat("cloud_floor.gdshader", {
		"u_scale": 0.95, "u_edge": CLOUD_SIZE_M * 0.5, "u_seed": 0.0, "u_drift": 0.7,
		"u_shadow": Color(0.018, 0.024, 0.034),
		"u_lit": Color(0.100, 0.130, 0.180),
	})
	var layer_y := [314.0, 342.0, 370.0]
	for i in 3:
		var li := i + 1
		_mats["cloud_%d" % li] = _make_mat("cloud_layer.gdshader", {
			"u_layer_y": layer_y[i],
			"u_layer_t": float(li) / 3.0,
			"u_alpha": [0.62, 0.72, 0.84][i],
			"u_scale": [1.45, 1.10, 1.75][i],
			"u_cut": [0.42, 0.45, 0.46][i],
			"u_edge": CLOUD_SIZE_M * 0.5,
			"u_seed": float(li) * 7.3,
			"u_drift": 0.7 + 0.25 * float(li),
			"u_shadow": [Color(0.020, 0.027, 0.038), Color(0.026, 0.034, 0.048),
				Color(0.032, 0.042, 0.058)][i],
			"u_lit": [Color(0.140, 0.180, 0.240), Color(0.180, 0.230, 0.300),
				Color(0.220, 0.280, 0.360)][i],
			"u_warm": Color(0.30, 0.18, 0.10),
			"u_rim": Color(0.48, 0.60, 0.82),
		})
	_mats["puff"] = _make_mat("cloud_puff.gdshader", {})
	_mats["sky"] = _make_mat("sky_preview.gdshader", {})
	_mats["overlay"] = _make_mat("cloud_overlay_3d.gdshader", {})
	_overlay_mat = _mats["overlay"]


## Generate a seamless procedural tangent-space normal map as an ImageTexture.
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
	# normal from central differences (wrapped)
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


## Value noise on a wrapping lattice so the normal map tiles seamlessly.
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
	_build_platform_near(_world)
	_build_platform_mid(_world)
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
	mi.extra_cull_margin = 40.0 * U
	for i in keys.size():
		mi.set_surface_override_material(i, mats.get(keys[i], null))
	if rng_end > 0.0:
		mi.visibility_range_begin = rng_begin * U
		mi.visibility_range_end = rng_end * U
		mi.visibility_range_begin_margin = 30.0 * U
		mi.visibility_range_end_margin = 60.0 * U
	parent.add_child(mi)
	return mi


# ================================================================== tower

func _build_tower_near(parent: Node) -> void:
	var b := Builder.new()
	_build_shaft(b, true)
	_build_crown(b, true)
	_build_signage(b, true)
	_build_facade_detail(b)
	_build_lift_spine(b)
	_build_wash_rig(b)
	_build_pipe_rack(b)
	var mi := _commit(b, "TowerNear", _mats, parent, 0.0, 900.0)
	_build_lift_cabs(parent)
	_build_gondolas(parent)


func _build_tower_mid(parent: Node) -> void:
	var b := Builder.new()
	_build_shaft(b, false)
	_build_crown(b, false)
	_build_signage(b, false)
	_build_lift_spine(b)
	var mats := _mats.duplicate()
	mats["facade"] = _mats["facade_mid"]
	_commit(b, "TowerMid", mats, parent, 820.0, 3300.0)


func _build_tower_far(parent: Node) -> void:
	var b := Builder.new()
	for s in SECTIONS:
		var y0 := float(s["y0"])
		var y1 := float(s["y1"])
		var h := float(s["h"])
		b.box_at("facade", Vector3(0, (y0 + y1) * 0.5, 0),
			Vector3(2.0 * h, y1 - y0, 2.0 * h), Color.WHITE)
	# crown + platform slab silhouette
	b.box_at("facade", Vector3(0, 651.0, 0), Vector3(49.0, 18.0, 49.0), Color.WHITE)
	b.box_at("metal", Vector3(0, 657.0, 0), Vector3(60.0, 6.0, 60.0), Color(0.6, 0.6, 0.6, 0.5))
	# a few neon bands keep the distant silhouette readable
	for y in [150.0, 300.0, 450.0, 580.0, 640.0]:
		_square_ring(b, "neon", y, _half_at(y) + 0.8, 0.55, C_CYAN, 0.15)
	_square_ring(b, "neon", 656.0, 30.3, 0.8, C_MAGENTA, 0.5)
	# big logo bar
	b.box_at("neon", Vector3(0, 511.0, -26.8), Vector3(48.0, 10.0, 0.5),
		Color(0.75, 0.92, 1.0, 0.3))
	var mats := _mats.duplicate()
	mats["facade"] = _mats["facade_far"]
	_commit(b, "TowerFar", mats, parent, 3150.0, 12000.0)


func _build_shaft(b: Builder, rich: bool) -> void:
	# main volume
	for s in SECTIONS:
		var y0 := float(s["y0"])
		var y1 := float(s["y1"])
		var h := float(s["h"])
		b.box_at("facade", Vector3(0, (y0 + y1) * 0.5, 0),
			Vector3(2.0 * h, y1 - y0, 2.0 * h), Color.WHITE)
		# setback ledge + neon rim
		var ledge_y := y1 + 0.15
		b.box_at("metal", Vector3(0, ledge_y, 0), Vector3(2.0 * h + 1.5, 0.8, 2.0 * h + 1.5),
			Color(0.72, 0.76, 0.82, 0.5))
		_square_ring(b, "neon", ledge_y - 0.5, h + 0.9, 0.22, C_CYAN if int(y1) % 2 == 0 else C_MAGENTA, 0.2)

	# corner mega-columns, stepped with the setbacks
	for s in SECTIONS:
		var cy0 := float(s["y0"])
		var cy1 := float(s["y1"])
		var ch := float(s["h"])
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				b.box_at("metal", Vector3(sx * (ch - 1.2), (cy0 + cy1) * 0.5, sz * (ch - 1.2)),
					Vector3(2.4, cy1 - cy0, 2.4), Color(0.62, 0.66, 0.72, 0.5))
				# L-shaped edge light on the outer corner
				var ec := _with_phase(C_MAGENTA if sx * sz > 0.0 else C_CYAN,
					absf(sx * 7.0 + sz * 3.0))
				b.box_at("neon", Vector3(sx * (ch + 0.06), (cy0 + cy1) * 0.5, sz * (ch - 1.25)),
					Vector3(0.12, cy1 - cy0 - 1.0, 0.12), ec)
				b.box_at("neon", Vector3(sx * (ch - 1.25), (cy0 + cy1) * 0.5, sz * (ch + 0.06)),
					Vector3(0.12, cy1 - cy0 - 1.0, 0.12), ec)

	# mechanical service bands (louvers + warm light inside)
	for my in MECH_Y:
		var h := _half_at(float(my)) + 0.7
		b.box_at("metal", Vector3(0, float(my), 0), Vector3(2.0 * h, 5.0, 2.0 * h),
			Color(0.55, 0.58, 0.64, 1.0))
		_square_ring(b, "neon", float(my) + 2.75, h + 0.4, 0.20, C_AMBER, 0.12)
		_square_ring(b, "neon", float(my) - 2.75, h + 0.4, 0.20, C_CYAN, 0.42)
		if rich:
			# louver ribs and exterior pipe elbows
			for i in 8:
				var t := -h + 4.0 + float(i) * (2.0 * h - 8.0) / 7.0
				b.box_at("metal", Vector3(0, float(my) + 2.4, -h), Vector3(2.0 * h, 0.12, 0.3),
					Color(0.5, 0.52, 0.58, 0.5))

	_build_sky_decks(b, rich)

	# sky lobbies: recessed glass bands wrapping the tower
	for ly in SKY_LOBBY_Y:
		var h := _half_at(float(ly) + 6.0)
		b.box_at("glass", Vector3(0, float(ly) + 6.0, 0), Vector3(2.0 * h + 0.4, 11.4, 2.0 * h + 0.4),
			Color(0.75, 0.9, 1.0, 1.0))
		b.box_at("metal", Vector3(0, float(ly) - 0.5, 0), Vector3(2.0 * h + 2.0, 1.2, 2.0 * h + 2.0),
			Color(0.66, 0.70, 0.76, 0.5))
		b.box_at("metal", Vector3(0, float(ly) + 12.5, 0), Vector3(2.0 * h + 2.0, 1.2, 2.0 * h + 2.0),
			Color(0.66, 0.70, 0.76, 0.5))
		_square_ring(b, "neon", float(ly) + 12.1, h + 0.9, 0.16, C_CYAN, 0.6)
		if rich:
			# vertical mullions over the glass
			for sz in [-1.0, 1.0]:
				for k in 9:
					var t := -h + 3.6 + float(k) * (2.0 * h - 7.2) / 8.0
					b.box_at("metal", Vector3(t, float(ly) + 6.0, sz * (h + 0.3)),
						Vector3(0.22, 11.4, 0.55), Color(0.6, 0.65, 0.72, 0.5))
			for sx in [-1.0, 1.0]:
				for k in 9:
					var t := -h + 3.6 + float(k) * (2.0 * h - 7.2) / 8.0
					b.box_at("metal", Vector3(sx * (h + 0.3), float(ly) + 6.0, t),
						Vector3(0.55, 11.4, 0.22), Color(0.6, 0.65, 0.72, 0.5))

	# vertical fins (one per two window bays), continuous per section
	for s in SECTIONS:
		var y0 := float(s["y0"])
		var y1 := float(s["y1"])
		var h := float(s["h"])
		var count := 8 if rich else 5
		for k in count:
			var t := -h + 3.4 + float(k) * (2.0 * h - 6.8) / float(count - 1)
			var tint := 0.82 + 0.16 * _fract_hash(float(k) + y0)
			b.box_at("metal", Vector3(h + 0.34, (y0 + y1) * 0.5, t),
				Vector3(0.75, y1 - y0 - 1.0, 0.48), Color(tint, tint, tint * 1.05, 0.0))
			b.box_at("metal", Vector3(-h - 0.34, (y0 + y1) * 0.5, t),
				Vector3(0.75, y1 - y0 - 1.0, 0.48), Color(tint, tint, tint * 1.05, 0.0))
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, h + 0.34),
				Vector3(0.48, y1 - y0 - 1.0, 0.75), Color(tint, tint, tint * 1.05, 0.0))
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, -h - 0.34),
				Vector3(0.48, y1 - y0 - 1.0, 0.75), Color(tint, tint, tint * 1.05, 0.0))

	# horizontal ledges every 12 m
	var y := 22.0
	while y < 640.0:
		var h := _half_at(y) + 0.45
		b.box_at("metal", Vector3(0, y, 0), Vector3(2.0 * h, 0.24, 2.0 * h),
			Color(0.60, 0.64, 0.70, 0.5))
		y += 12.0

	# exoskeleton megacolumns above the cloud deck: widen the silhouette to ~71 m
	# while the 60x60 core stays the architectural body
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.box_at("metal", Vector3(sx * 33.0, 511.0, sz * 33.0), Vector3(5.2, 262.0, 5.2),
				Color(0.58, 0.62, 0.68, 0.5))
			b.box_at("neon_soft", Vector3(sx * 35.7, 511.0, sz * 32.0), Vector3(0.12, 256.0, 0.12),
				_with_phase(C_CYAN, 0.3 + float(sx + sz) * 0.1))
			b.box_at("neon_soft", Vector3(sx * 32.0, 511.0, sz * 35.7), Vector3(0.12, 256.0, 0.12),
				_with_phase(C_CYAN, 0.3 + float(sx + sz) * 0.1))
	# X bracing between the exoskeleton corners
	for face in 4:
		var by := 384.0
		while by < 630.0:
			var y2 := by + 26.0
			var a: Vector3
			var c: Vector3
			match face:
				0:
					a = Vector3(-33.0, by, -33.0); c = Vector3(33.0, by, -33.0)
				1:
					a = Vector3(33.0, by, 33.0); c = Vector3(-33.0, by, 33.0)
				2:
					a = Vector3(-33.0, by, 33.0); c = Vector3(-33.0, by, -33.0)
				_:
					a = Vector3(33.0, by, -33.0); c = Vector3(33.0, by, 33.0)
			var a2 := Vector3(a.x, y2, a.z)
			var c2 := Vector3(c.x, y2, c.z)
			b.beam("metal", a, c2, 0.8, 0.8, Color(0.56, 0.60, 0.66, 0.5))
			b.beam("metal", c, a2, 0.8, 0.8, Color(0.56, 0.60, 0.66, 0.5))
			by = y2
	# horizontal mega-frames tying the exoskeleton together
	for fy in [450.0, 560.0, 636.0]:
		_square_ring(b, "metal", fy, 33.0, 3.0, Color(0.58, 0.62, 0.68, 0.5), 0.0)
		_square_ring(b, "neon_soft", fy + 1.8, 35.2, 0.22, C_AMBER, 0.2)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				b.beam("metal", Vector3(sx * 33.0, fy, sz * 33.0), Vector3(sx * 23.0, fy + 12.0, sz * 23.0),
					1.2, 1.2, Color(0.56, 0.60, 0.66, 0.5))

	# projecting structural frames on the mechanical bands above the clouds
	for my in MECH_Y:
		if float(my) >= 378.0:
			var mh := _half_at(float(my)) + 0.9
			b.box_at("metal", Vector3(0, float(my) + 3.4, 0), Vector3(2.0 * mh + 4.0, 1.4, 2.0 * mh + 4.0),
				Color(0.55, 0.58, 0.64, 0.5))
			b.box_at("metal", Vector3(0, float(my) - 3.4, 0), Vector3(2.0 * mh + 4.0, 1.4, 2.0 * mh + 4.0),
				Color(0.55, 0.58, 0.64, 0.5))
			_square_ring(b, "neon_soft", float(my) + 4.1, mh + 2.0, 0.22, C_AMBER, 0.2)

	# soft architectural strips: floor-line accents + fin ribs
	for yl in range(22, 641, 24):
		var lh := _half_at(float(yl)) + 0.55
		var lc := _with_phase(C_AMBER, float(yl) * 0.013)
		b.box_at("neon_soft", Vector3(0, float(yl), -lh), Vector3(2.0 * lh, 0.07, 0.07), lc)
		b.box_at("neon_soft", Vector3(0, float(yl), lh), Vector3(2.0 * lh, 0.07, 0.07), lc)
		b.box_at("neon_soft", Vector3(-lh, float(yl), 0), Vector3(0.07, 0.07, 2.0 * lh), lc)
		b.box_at("neon_soft", Vector3(lh, float(yl), 0), Vector3(0.07, 0.07, 2.0 * lh), lc)
	for s in SECTIONS:
		var sy0 := float(s["y0"])
		var sy1 := float(s["y1"])
		var sh := float(s["h"])
		for k in 4:
			var t := -sh + 6.4 + float(k) * (2.0 * sh - 12.8) / 3.0
			var sc := _with_phase(C_CYAN, float(k) * 0.17 + sy0 * 0.01)
			b.box_at("neon_soft", Vector3(sh + 0.5, (sy0 + sy1) * 0.5, t),
				Vector3(0.07, sy1 - sy0 - 2.0, 0.07), sc)
			b.box_at("neon_soft", Vector3(-sh - 0.5, (sy0 + sy1) * 0.5, t),
				Vector3(0.07, sy1 - sy0 - 2.0, 0.07), sc)
			b.box_at("neon_soft", Vector3(t, (sy0 + sy1) * 0.5, sh + 0.5),
				Vector3(0.07, sy1 - sy0 - 2.0, 0.07), sc)
			b.box_at("neon_soft", Vector3(t, (sy0 + sy1) * 0.5, -sh - 0.5),
				Vector3(0.07, sy1 - sy0 - 2.0, 0.07), sc)

	# exposed exoskeleton truss band above the cloud deck
	if rich:
		_build_truss_band(b)
		_build_balconies(b)
		_build_aviation_lights(b)


func _build_sky_decks(b: Builder, rich: bool) -> void:
	# Projecting observation decks at the main setbacks: 78 / 74 / 68 m wide.
	var decks := [[150.0, 39.0], [300.0, 37.0], [450.0, 50.0], [560.0, 46.0]]
	for d in decks:
		var y := float(d[0])
		var hh := float(d[1])
		var h := _half_at(y)
		b.box_at("concrete", Vector3(0, y + 1.1, 0), Vector3(2.0 * hh, 3.4, 2.0 * hh),
			Color(0.52, 0.54, 0.57, 1.0))
		b.box_at("metal", Vector3(0, y - 0.8, 0), Vector3(2.0 * hh + 0.8, 0.8, 2.0 * hh + 0.8),
			Color(0.55, 0.58, 0.64, 0.5))
		_square_ring(b, "neon", y - 1.3, hh - 0.3, 0.35, C_AMBER, 0.3)
		for i in 8:
			var sa := TAU * float(i) / 8.0 + PI / 8.0
			b.beam("metal", Vector3(cos(sa) * (h + 1.0), y - 18.0, sin(sa) * (h + 1.0)),
				Vector3(cos(sa) * (hh - 1.0), y - 1.5, sin(sa) * (hh - 1.0)),
				1.1, 1.1, Color(0.56, 0.60, 0.66, 0.5))
		# glass parapet ring
		for sx in [-1.0, 1.0]:
			b.box_at("glass", Vector3(sx * (hh - 0.35), y + 2.6, 0), Vector3(0.3, 2.6, 2.0 * hh - 0.8),
				Color(0.7, 0.95, 1.0, 0.85))
			b.box_at("glass", Vector3(0, y + 2.6, sx * (hh - 0.35)), Vector3(2.0 * hh - 0.8, 2.6, 0.3),
				Color(0.7, 0.95, 1.0, 0.85))
			b.box_at("metal", Vector3(sx * (hh - 0.35), y + 2.95, 0), Vector3(0.22, 0.18, 2.0 * hh),
				Color(0.7, 0.74, 0.8, 0.5))
			b.box_at("metal", Vector3(0, y + 2.95, sx * (hh - 0.35)), Vector3(2.0 * hh, 0.18, 0.22),
				Color(0.7, 0.74, 0.8, 0.5))
		_square_ring(b, "neon", y + 2.35, hh - 0.3, 0.16,
			C_CYAN if y < 200.0 else C_MAGENTA, y * 0.01)
		_square_ring(b, "neon", y - 0.32, hh - 0.1, 0.30, C_AMBER, y * 0.02)
		# underside support struts
		if rich:
			for i in 8:
				var a := TAU * float(i) / 8.0 + PI / 8.0
				b.beam("metal", Vector3(cos(a) * (h + 1.0), y - 24.0, sin(a) * (h + 1.0)),
					Vector3(cos(a) * (hh - 1.5), y - 0.8, sin(a) * (hh - 1.5)),
					1.0, 1.0, Color(0.58, 0.62, 0.68, 0.5))


func _build_truss_band(b: Builder) -> void:
	var y := 156.0
	while y < 330.0:
		var h := _half_at(y) + 0.8
		var y2 := y + 24.0
		# horizontals
		b.beam("metal", Vector3(-h, y, -h), Vector3(h, y, -h), 0.7, 0.7, Color(0.66, 0.70, 0.76, 0.5))
		b.beam("metal", Vector3(-h, y, h), Vector3(h, y, h), 0.7, 0.7, Color(0.66, 0.70, 0.76, 0.5))
		b.beam("metal", Vector3(-h, y, -h), Vector3(-h, y, h), 0.7, 0.7, Color(0.66, 0.70, 0.76, 0.5))
		b.beam("metal", Vector3(h, y, -h), Vector3(h, y, h), 0.7, 0.7, Color(0.66, 0.70, 0.76, 0.5))
		# X braces on all four faces
		for face in 4:
			var a: Vector3
			var c: Vector3
			var d: Vector3
			match face:
				0:
					a = Vector3(-h, y, -h); c = Vector3(h, y, -h); d = Vector3(h, y2, -h)
				1:
					a = Vector3(h, y, h); c = Vector3(-h, y, h); d = Vector3(-h, y2, h)
				2:
					a = Vector3(-h, y, h); c = Vector3(-h, y, -h); d = Vector3(-h, y2, -h)
				_:
					a = Vector3(h, y, -h); c = Vector3(h, y, h); d = Vector3(h, y2, h)
			var a2 := Vector3(a.x, y2, a.z)
			var c2 := Vector3(c.x, y2, c.z)
			b.beam("metal", a, c2, 0.55, 0.55, Color(0.58, 0.62, 0.68, 0.5))
			b.beam("metal", c, a2, 0.55, 0.55, Color(0.58, 0.62, 0.68, 0.5))
			b.box_at("metal", a, Vector3(1.3, 1.3, 1.3), Color(0.7, 0.74, 0.8, 0.5))
		y += 24.0


func _build_balconies(b: Builder) -> void:
	var spots := [
		[Vector3(0, 118, -30.6), -1.0], [Vector3(0, 252, -29.6), -1.0],
		[Vector3(30.6, 92, 8), 1.0], [Vector3(29.6, 352, -10), 1.0],
		[Vector3(0, 186, 30.6), 1.0], [Vector3(0, 486, 27.6), 1.0],
		[Vector3(-30.6, 74, -6), -1.0], [Vector3(-27.6, 410, 12), -1.0],
	]
	for s in spots:
		var p: Vector3 = s[0]
		var sx: float = signf(p.x) if absf(p.x) > 1.0 else 0.0
		var sz: float = signf(p.z) if absf(p.z) > 1.0 else 0.0
		var out := Vector3(sx, 0, sz).normalized()
		var side := Vector3(-out.z, 0, out.x)
		var center := p + out * 1.6
		# deck
		b.box_at("metal", center + Vector3(0, -0.25, 0), Vector3(6.0, 0.35, 3.6),
			Color(0.55, 0.58, 0.64, 0.5))
		# railing posts + rails
		for k in 5:
			var t := -2.6 + float(k) * 1.3
			b.box_at("metal", center + side * t + Vector3(0, 0.55, 0) + out * 1.55,
				Vector3(0.10, 1.15, 0.10), Color(0.62, 0.66, 0.72, 0.5))
		b.box_at("metal", center + Vector3(0, 1.12, 0) + out * 1.55,
			Vector3(5.6, 0.10, 0.10), Color(0.62, 0.66, 0.72, 0.5))
		# glowing access door recessed into the facade
		var door_c := p - out * 0.2
		var door_xf := Transform3D(Basis.IDENTITY, door_c)
		if sz != 0.0:
			b.box_at("glass", door_c, Vector3(2.0, 2.6, 0.25), Color(0.9, 1.0, 1.0, 1.0))
		else:
			b.box_at("glass", door_c, Vector3(0.25, 2.6, 2.0), Color(0.9, 1.0, 1.0, 1.0))
		b.box_at("neon", door_c + out * 0.2 + Vector3(0, 1.5, 0),
			Vector3(1.9, 0.10, 0.10) if sz != 0.0 else Vector3(0.10, 0.10, 1.9),
			_with_phase(C_AMBER, absf(p.y) * 0.01))


func _build_aviation_lights(b: Builder) -> void:
	for y in [30.0, 90.0, 150.0, 210.0, 270.0, 330.0, 390.0, 450.0, 510.0, 570.0, 630.0]:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var h := _half_at(float(y)) + 0.7
				b.box_at("beacon", Vector3(sx * h, float(y), sz * h), Vector3(0.8, 0.8, 0.8),
					Color(C_RED.r, C_RED.g, C_RED.b, _fract_hash(float(y) + sx * 3.0 + sz * 7.0)))


func _build_crown(b: Builder, rich: bool) -> void:
	# open steel crown between the shaft and the overhanging 60x60 platform
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.box_at("metal", Vector3(sx * 22.0, 648.0, sz * 22.0), Vector3(4.0, 16.0, 4.0),
				Color(0.55, 0.58, 0.64, 0.5))
			b.beam("metal", Vector3(sx * 24.5, 642.0, sz * 24.5),
				Vector3(sx * 29.6, 654.0, sz * 29.6), 1.1, 1.1, Color(0.6, 0.64, 0.7, 0.5))
	if rich:
		for i in 8:
			var a := TAU * float(i) / 8.0
			var p0 := Vector3(cos(a) * 22.0, 646.0, sin(a) * 22.0)
			var p1 := Vector3(cos(a) * 29.6, 653.5, sin(a) * 29.6)
			b.beam("metal", p0, p1, 0.75, 0.75, Color(0.6, 0.64, 0.7, 0.5))
			b.box_at("metal", p1, Vector3(1.6, 1.2, 1.6), Color(0.7, 0.74, 0.8, 0.5))
	# service machinery hanging under the slab
	for i in 6:
		var a := TAU * float(i) / 6.0 + 0.4
		b.box_at("metal", Vector3(cos(a) * 16.0, 651.0, sin(a) * 16.0),
			Vector3(5.0, 2.2, 3.0), Color(0.5, 0.53, 0.58, 0.5))
		b.cyl("metal", Vector3(cos(a) * 16.0, 649.8, sin(a) * 16.0),
			Vector3(cos(a) * 16.0, 646.0, sin(a) * 16.0), 0.45, 0.35, 10,
			Color(0.55, 0.58, 0.64, 0.0))
	# 84 x 84 crown ring: the widest silhouette above the cloud deck
	for sx in [-1.0, 1.0]:
		b.box_at("metal", Vector3(0, 642.0, sx * 38.0), Vector3(84.0, 12.0, 8.0),
			Color(0.52, 0.55, 0.61, 0.5))
		b.box_at("metal", Vector3(sx * 38.0, 642.0, 0), Vector3(8.0, 12.0, 68.0),
			Color(0.52, 0.55, 0.61, 0.5))
		b.box_at("glass", Vector3(0, 649.0, sx * 39.0), Vector3(84.0, 2.6, 0.6),
			Color(0.7, 0.9, 1.0, 0.8))
		b.box_at("glass", Vector3(sx * 39.0, 649.0, 0), Vector3(0.6, 2.6, 84.0),
			Color(0.7, 0.9, 1.0, 0.8))
		b.box_at("metal", Vector3(0, 650.6, sx * 39.0), Vector3(84.0, 0.25, 0.5),
			Color(0.7, 0.74, 0.8, 0.5))
		b.box_at("metal", Vector3(sx * 39.0, 650.6, 0), Vector3(0.5, 0.25, 84.0),
			Color(0.7, 0.74, 0.8, 0.5))
	_square_ring(b, "neon", 636.2, 42.2, 0.55, C_CYAN, 0.15)
	_square_ring(b, "neon", 648.2, 42.2, 0.40, C_MAGENTA, 0.65)
	_square_ring(b, "neon", 653.8, 29.9, 0.35, C_MAGENTA, 0.7)
	_square_ring(b, "neon", 648.0, 24.4, 0.22, C_CYAN, 0.25)
	if rich:
		for i in 4:
			var a := TAU * float(i) / 4.0 + PI / 4.0
			var p0 := Vector3(cos(a) * 23.0, 634.0, sin(a) * 23.0)
			var p1 := Vector3(cos(a) * 39.0, 640.0, sin(a) * 39.0)
			b.beam("metal", p0, p1, 1.4, 1.4, Color(0.58, 0.62, 0.68, 0.5))
			b.beam("metal", p1, Vector3(cos(a) * 39.0, 648.0, sin(a) * 39.0),
				1.0, 1.0, Color(0.58, 0.62, 0.68, 0.5))
	# four antenna masts on the crown ring
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.cyl("metal", Vector3(sx * 34.0, 648.0, sz * 34.0),
				Vector3(sx * 34.0, 690.0, sz * 34.0), 1.2, 0.35, 8,
				Color(0.55, 0.58, 0.64, 0.0), false)
			for yy in [662.0, 674.0, 684.0]:
				b.box_at("metal", Vector3(sx * 34.0, yy, sz * 34.0),
					Vector3(4.2, 0.25, 0.25) if sx > 0.0 else Vector3(4.2, 0.25, 0.25),
					Color(0.6, 0.64, 0.7, 0.5))
				b.box_at("metal", Vector3(sx * 34.0, yy, sz * 34.0),
					Vector3(0.25, 0.25, 4.2), Color(0.6, 0.64, 0.7, 0.5))
			b.box_at("beacon", Vector3(sx * 34.0, 691.0, sz * 34.0), Vector3(1.0, 1.0, 1.0),
				Color(C_RED.r, C_RED.g, C_RED.b, absf(float(sx) + float(sz)) * 0.2))
			b.box_at("neon", Vector3(sx * 34.0, 676.0, sz * 34.0), Vector3(0.45, 26.0, 0.45),
				_with_phase(C_CYAN, float(sx + sz) * 0.12))


# ================================================================== facade detail

func _build_facade_detail(b: Builder) -> void:
	# dense mullions / sills only on the lower 320 m (the "300 m is still close"
	# zone); above that the fins + facade shader carry the detail.
	for s in SECTIONS:
		var y0 := maxf(float(s["y0"]), 16.0)
		var y1 := minf(float(s["y1"]), 326.0)
		if y1 <= y0:
			continue
		var h := float(s["h"])
		var bays := 25
		for k in bays + 1:
			var t := -h + float(k) * (2.0 * h) / float(bays)
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, -h - 0.11),
				Vector3(0.16, y1 - y0, 0.24), Color(0.58, 0.62, 0.68, 0.5))
			b.box_at("metal", Vector3(t, (y0 + y1) * 0.5, h + 0.11),
				Vector3(0.16, y1 - y0, 0.24), Color(0.58, 0.62, 0.68, 0.5))
			b.box_at("metal", Vector3(-h - 0.11, (y0 + y1) * 0.5, t),
				Vector3(0.24, y1 - y0, 0.16), Color(0.58, 0.62, 0.68, 0.5))
			b.box_at("metal", Vector3(h + 0.11, (y0 + y1) * 0.5, t),
				Vector3(0.24, y1 - y0, 0.16), Color(0.58, 0.62, 0.68, 0.5))
		var y := y0 + 2.0
		while y < y1:
			b.box_at("metal", Vector3(0, y, -h - 0.13), Vector3(2.0 * h, 0.14, 0.26),
				Color(0.62, 0.66, 0.72, 0.5))
			b.box_at("metal", Vector3(0, y, h + 0.13), Vector3(2.0 * h, 0.14, 0.26),
				Color(0.62, 0.66, 0.72, 0.5))
			b.box_at("metal", Vector3(-h - 0.13, y, 0), Vector3(0.26, 0.14, 2.0 * h),
				Color(0.62, 0.66, 0.72, 0.5))
			b.box_at("metal", Vector3(h + 0.13, y, 0), Vector3(0.26, 0.14, 2.0 * h),
				Color(0.62, 0.66, 0.72, 0.5))
			y += 3.6
		# projecting sills every 7.2 m
		y = y0 + 4.0
		while y < y1:
			b.box_at("metal", Vector3(0, y, -h - 0.2), Vector3(2.0 * h + 0.5, 0.26, 0.42),
				Color(0.64, 0.68, 0.74, 0.5))
			b.box_at("metal", Vector3(0, y, h + 0.2), Vector3(2.0 * h + 0.5, 0.26, 0.42),
				Color(0.64, 0.68, 0.74, 0.5))
			b.box_at("metal", Vector3(-h - 0.2, y, 0), Vector3(0.42, 0.26, 2.0 * h + 0.5),
				Color(0.64, 0.68, 0.74, 0.5))
			b.box_at("metal", Vector3(h + 0.2, y, 0), Vector3(0.42, 0.26, 2.0 * h + 0.5),
				Color(0.64, 0.68, 0.74, 0.5))
			y += 7.2


func _build_lift_spine(b: Builder) -> void:
	# external glass lift core on the +X face; 3 cabins ride it (animated)
	for s in SECTIONS:
		var y0 := float(s["y0"])
		var y1 := float(s["y1"])
		var h := float(s["h"])
		b.box_at("glass", Vector3(h + 0.16, (y0 + y1) * 0.5, 0),
			Vector3(0.3, y1 - y0 - 0.4, 11.6), Color(0.85, 1.0, 1.0, 1.0))
		for sz in [-1.0, 1.0]:
			b.box_at("metal", Vector3(h + 0.5, (y0 + y1) * 0.5, sz * 6.1),
				Vector3(0.9, y1 - y0, 0.55), Color(0.62, 0.66, 0.72, 0.5))
		var y := y0 + 6.0
		while y < y1:
			b.box_at("metal", Vector3(h + 0.45, y, 0), Vector3(0.8, 0.25, 12.2),
				Color(0.58, 0.62, 0.68, 0.5))
			y += 12.0
		# guide rails
		for sz in [-1.0, 1.0]:
			b.box_at("metal", Vector3(h + 1.25, (y0 + y1) * 0.5, sz * 5.6),
				Vector3(0.18, y1 - y0, 0.18), Color(0.7, 0.74, 0.8, 0.5))
	# light strip along the outside edge of the core
	b.box_at("neon", Vector3(31.2, 330.0, -6.3), Vector3(0.15, 620.0, 0.15),
		_with_phase(C_CYAN, 0.3))
	b.box_at("neon", Vector3(31.2, 330.0, 6.3), Vector3(0.15, 620.0, 0.15),
		_with_phase(C_CYAN, 0.6))


func _build_lift_cabs(parent: Node) -> void:
	for i in 3:
		var b := Builder.new()
		var tint := C_CYAN if i != 1 else C_AMBER
		b.box_at("metal", Vector3.ZERO, Vector3(1.4, 3.0, 2.3), Color(0.55, 0.58, 0.64, 0.5))
		b.box_at("glass", Vector3(0.72, 0.3, 0), Vector3(0.08, 2.2, 1.9), Color(0.9, 1.0, 1.0, 1.0))
		b.box_at("neon", Vector3(0.78, -1.35, 0), Vector3(0.10, 0.08, 2.2), _with_phase(tint, 0.2))
		b.box_at("neon", Vector3(0.78, 1.62, 0), Vector3(0.10, 0.08, 2.2), _with_phase(tint, 0.7))
		var mesh := b.commit()
		var keys := b.surface_keys()
		var mi := MeshInstance3D.new()
		mi.name = "LiftCab%d" % i
		mi.mesh = mesh
		_log_mesh(mi, mi.name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for k in keys.size():
			mi.set_surface_override_material(k, _mats.get(keys[k], null))
		mi.set_meta("cab_index", i)
		parent.add_child(mi)
		_lift_cabs.append(mi)


func _build_wash_rig(b: Builder) -> void:
	# window-washing track rings + rails
	for y in [208.0, 358.0, 518.0]:
		var h := _half_at(float(y)) + 1.0
		b.box_at("metal", Vector3(0, float(y), -h), Vector3(2.0 * h, 0.22, 0.22),
			Color(0.65, 0.68, 0.74, 0.5))
		b.box_at("metal", Vector3(0, float(y), h), Vector3(2.0 * h, 0.22, 0.22),
			Color(0.65, 0.68, 0.74, 0.5))
		b.box_at("metal", Vector3(-h, float(y), 0), Vector3(0.22, 0.22, 2.0 * h),
			Color(0.65, 0.68, 0.74, 0.5))
		b.box_at("metal", Vector3(h, float(y), 0), Vector3(0.22, 0.22, 2.0 * h),
			Color(0.65, 0.68, 0.74, 0.5))


func _build_gondolas(parent: Node) -> void:
	for i in 2:
		var b := Builder.new()
		b.box_at("metal", Vector3.ZERO, Vector3(3.0, 0.35, 1.4), Color(0.62, 0.66, 0.72, 0.5))
		b.box_at("metal", Vector3(0, 0.55, 1.35), Vector3(3.0, 0.9, 0.08), Color(0.62, 0.66, 0.72, 0.5))
		b.box_at("metal", Vector3(0, 0.55, -1.35), Vector3(3.0, 0.9, 0.08), Color(0.62, 0.66, 0.72, 0.5))
		b.box_at("metal", Vector3(-1.45, 0.55, 0), Vector3(0.08, 0.9, 2.8), Color(0.62, 0.66, 0.72, 0.5))
		b.box_at("beacon", Vector3(0, 1.05, 0), Vector3(0.22, 0.22, 0.22),
			Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.2))
		for sz in [-1.0, 1.0]:
			b.box_at("metal", Vector3(0, 5.0, sz * 1.1), Vector3(0.06, 9.0, 0.06),
				Color(0.6, 0.64, 0.7, 0.5))
		var mesh := b.commit()
		var keys := b.surface_keys()
		var mi := MeshInstance3D.new()
		mi.name = "WashGondola%d" % i
		mi.mesh = mesh
		_log_mesh(mi, mi.name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for k in keys.size():
			mi.set_surface_override_material(k, _mats.get(keys[k], null))
		parent.add_child(mi)
		_gondolas.append(mi)


func _build_pipe_rack(b: Builder) -> void:
	# industrial pipe run on the west face
	for z in [-11.0, -3.0, 5.0]:
		b.cyl("metal", Vector3(-31.4, 6.0, z), Vector3(-31.4, 402.0, z), 0.55, 0.55, 10,
			Color(0.55, 0.58, 0.64, 0.0))
	for y in [180.0, 360.0]:
		b.cyl("metal", Vector3(-31.4, y, -16.0), Vector3(-31.4, y, 10.0), 0.38, 0.38, 10,
			Color(0.58, 0.61, 0.66, 0.0))
	var y := 24.0
	while y < 400.0:
		b.box_at("metal", Vector3(-30.7, y, -3.0), Vector3(1.6, 0.22, 18.0),
			Color(0.52, 0.55, 0.60, 0.5))
		y += 24.0


# ================================================================== signage

func _build_signage(b: Builder, rich: bool) -> void:
	# Sleek structural housing frame around the monumental Aethel Global screens on South/North/Side faces.
	var sy := 520.0
	var h := _half_at(sy)
	b.box_at("metal", Vector3(0, sy, -h - 0.35), Vector3(47.0, 47.0, 0.7), Color(0.08, 0.11, 0.18, 0.8))
	b.box_at("metal", Vector3(0, sy, h + 0.35), Vector3(47.0, 47.0, 0.7), Color(0.08, 0.11, 0.18, 0.8))
	b.box_at("neon", Vector3(0, sy + 24.0, -h - 0.85), Vector3(48.0, 0.55, 0.45), _with_phase(C_CYAN, 0.15))
	b.box_at("neon", Vector3(0, sy - 24.0, -h - 0.85), Vector3(48.0, 0.55, 0.45), _with_phase(C_MAGENTA, 0.45))

	# landing guide: two chase strips frame the approach, skipping the logo window
	for sx in [-12.0, 12.0]:
		b.box_at("neon_soft", Vector3(sx, 360.0, -_half_at(360.0) - 0.85),
			Vector3(0.40, 160.0, 0.22), _with_phase(C_CYAN, 0.15 + float(sx) * 0.01))
		b.box_at("neon_soft", Vector3(sx, 608.0, -_half_at(608.0) - 0.85),
			Vector3(0.40, 88.0, 0.22), _with_phase(C_CYAN, 0.15 + float(sx) * 0.01))
		for k in 9:
			var gy := 316.0 + float(k) * 40.0
			if gy > 480.0 and gy < 565.0:
				continue
			b.box_at("neon", Vector3(sx, gy, -_half_at(gy) - 1.15),
				Vector3(0.85, 0.85, 0.24), _with_phase(C_WHITE, float(k) * 0.08))

	# holo billboards low on the shaft
	_billboard(b, Vector3(-12.0, 78.0, -_half_at(78.0) - 0.55), Vector3(26.0, 38.0, 0.3),
		Color(0.25, 0.75, 1.0, 0.55) if rich else Color(0.25, 0.75, 1.0, 0.28))
	_billboard(b, Vector3(-_half_at(190.0) - 0.55, 190.0, 6.0), Vector3(0.3, 30.0, 20.0),
		Color(1.0, 0.22, 0.62, 0.50) if rich else Color(1.0, 0.22, 0.62, 0.24))
	_billboard(b, Vector3(12.0, 132.0, -_half_at(132.0) - 0.55), Vector3(20.0, 16.0, 0.3),
		Color(1.0, 0.55, 0.14, 0.42) if rich else Color(1.0, 0.55, 0.14, 0.18))


func _billboard(b: Builder, center: Vector3, size: Vector3, tint: Color) -> void:
	var horizontal := size.x > size.z
	var back := size
	if horizontal:
		back.z = 0.35
		b.box_at("metal", center + Vector3(0, 0, 0.22 * signf(center.z) * -1.0),
			Vector3(size.x + 1.2, size.y + 1.2, 0.35), Color(0.35, 0.38, 0.42, 0.5))
	else:
		back.x = 0.35
		b.box_at("metal", center + Vector3(0.22 * signf(center.x) * -1.0, 0, 0),
			Vector3(0.35, size.y + 1.2, size.z + 1.2), Color(0.35, 0.38, 0.42, 0.5))
	b.box_at("holo", center, back, tint)


# ================================================================== base

func _build_base(parent: Node) -> void:
	var b := Builder.new()
	# giant corporate podium: 120 x 120 m stepped down to the 60 x 60 shaft
	b.box_at("concrete", Vector3(0, 0.06, 0), Vector3(190.0, 0.30, 190.0),
		Color(0.55, 0.56, 0.58, 1.0))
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
			Vector3(2.0 * w, y1 - y0, 2.0 * w), Color(0.95, 0.95, 1.0))
		b.box_at("concrete", Vector3(0, y1 + 0.65, 0), Vector3(2.0 * w + 2.0, 1.3, 2.0 * w + 2.0),
			Color(0.60, 0.60, 0.62, 1.0))
		_square_ring(b, "neon", y1 + 1.05, w + 0.75, 0.30, nc, float(ti) * 0.13)
		# massive corner piers
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				b.box_at("metal", Vector3(sx * (w - 2.6), (y0 + y1) * 0.5, sz * (w - 2.6)),
					Vector3(4.2, y1 - y0, 4.2), Color(0.55, 0.58, 0.64, 0.5))
		# deep vertical fins on each face
		for face in 4:
			for k in 7:
				var tt := -w + 9.0 + float(k) * (2.0 * w - 18.0) / 6.0
				var tint := 0.62 + 0.10 * float((k + ti) % 3)
				var c := Color(tint, tint + 0.03, tint + 0.06, 0.5)
				if face == 0:
					b.box_at("metal", Vector3(tt, (y0 + y1) * 0.5, -w - 0.35),
						Vector3(0.8, y1 - y0 - 1.0, 0.7), c)
				elif face == 1:
					b.box_at("metal", Vector3(tt, (y0 + y1) * 0.5, w + 0.35),
						Vector3(0.8, y1 - y0 - 1.0, 0.7), c)
				elif face == 2:
					b.box_at("metal", Vector3(-w - 0.35, (y0 + y1) * 0.5, tt),
						Vector3(0.7, y1 - y0 - 1.0, 0.8), c)
				else:
					b.box_at("metal", Vector3(w + 0.35, (y0 + y1) * 0.5, tt),
						Vector3(0.7, y1 - y0 - 1.0, 0.8), c)
		# terrace parapet on the cap
		for sx in [-1.0, 1.0]:
			b.box_at("metal", Vector3(0, y1 + 1.6, sx * (w - 0.6)), Vector3(2.0 * w, 1.1, 0.35),
				Color(0.62, 0.66, 0.72, 0.5))
			b.box_at("metal", Vector3(sx * (w - 0.6), y1 + 1.6, 0), Vector3(0.35, 1.1, 2.0 * w),
				Color(0.62, 0.66, 0.72, 0.5))
			b.box_at("neon_soft", Vector3(0, y1 + 2.15, sx * (w - 0.6)), Vector3(2.0 * w - 1.0, 0.06, 0.06),
				_with_phase(C_CYAN, 0.3 + float(ti) * 0.1))
			b.box_at("neon_soft", Vector3(sx * (w - 0.6), y1 + 2.15, 0), Vector3(0.06, 0.06, 2.0 * w - 1.0),
				_with_phase(C_CYAN, 0.5 + float(ti) * 0.1))

	# main entrance on the south face of the 120 m podium
	b.box_at("metal", Vector3(0, 22.0, -62.0), Vector3(46.0, 1.6, 10.0), Color(0.50, 0.54, 0.60, 0.5))
	b.box_at("glass", Vector3(0, 11.0, -60.6), Vector3(34.0, 20.0, 0.8), Color(0.7, 0.95, 1.0, 1.0))
	b.box_at("neon", Vector3(0, 21.2, -61.4), Vector3(44.0, 0.20, 0.20), _with_phase(C_CYAN, 0.4))
	b.box_at("neon", Vector3(0, 2.2, -61.4), Vector3(34.0, 0.14, 0.14), _with_phase(C_MAGENTA, 0.8))
	for i in 5:
		b.box_at("concrete", Vector3(0, 0.25 + float(i) * 0.35, -63.5 - float(i) * 1.4),
			Vector3(58.0 - float(i) * 2.0, 0.35, 2.4), Color(0.6, 0.6, 0.62, 1.0))
	# Sleek neon plinth trim on the podium entrance (replacing old VANTA voxel glyphs).
	b.box_at("neon", Vector3(0, 34.0, -61.4), Vector3(36.0, 0.45, 0.30), _with_phase(C_CYAN, 0.1))
	b.box_at("neon", Vector3(0, 28.5, -61.4), Vector3(28.0, 0.35, 0.25), _with_phase(C_MAGENTA, 0.4))
	# plaza bollards + approach lights
	for i in 20:
		var a := TAU * float(i) / 20.0
		b.cyl("metal", Vector3(cos(a) * 88.0, 0.0, sin(a) * 88.0),
			Vector3(cos(a) * 88.0, 1.6, sin(a) * 88.0), 0.24, 0.18, 8,
			Color(0.55, 0.58, 0.64, 0.0))
		b.box_at("neon", Vector3(cos(a) * 88.0, 1.65, sin(a) * 88.0), Vector3(0.2, 0.2, 0.2),
			_with_phase(C_AMBER, float(i) * 0.05))
	_billboard(b, Vector3(0, 48.0, -52.6), Vector3(30.0, 14.0, 0.3), Color(0.35, 0.85, 1.0, 0.45))
	_billboard(b, Vector3(53.0, 40.0, 0), Vector3(0.3, 16.0, 30.0), Color(1.0, 0.22, 0.62, 0.42))
	_commit(b, "TowerBase", _mats, parent, 0.0, 0.0)


# ================================================================== platform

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
	var mi := _commit(b, "PlatformNear", _mats, parent, 0.0, 220.0)
	_build_platform_anim(parent)


func _build_platform_mid(parent: Node) -> void:
	var b := Builder.new()
	b.box_at("concrete", Vector3(0, 657.0, 0), Vector3(60.0, 6.0, 60.0), Color(0.55, 0.56, 0.58, 1.0))
	b.plate("pad_mid", 0.0, 0.0, 27.5, 27.5, DECK_Y + 0.03, Color.WHITE,
		Rect2(0, 0, 1, 1))
	_build_railing(b, false)
	_build_platform_gate(b)
	# simplified masts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.cyl("metal", Vector3(sx * 26.0, DECK_Y, sz * 26.0),
				Vector3(sx * 26.0, DECK_Y + 5.0, sz * 26.0), 0.22, 0.18, 6,
				Color(0.55, 0.58, 0.64, 0.0))
			b.box_at("neon", Vector3(sx * 26.0, DECK_Y + 5.1, sz * 26.0), Vector3(1.1, 0.35, 0.7),
				_with_phase(C_WHITE, 0.3))
	b.cyl("metal", Vector3(-22.0, DECK_Y, 22.0), Vector3(-22.0, DECK_Y + 10.0, 22.0),
		0.35, 0.25, 8, Color(0.55, 0.58, 0.64, 0.0))
	b.box_at("beacon", Vector3(-22.0, DECK_Y + 10.2, 22.0), Vector3(0.7, 0.7, 0.7), C_RED)
	var mats := _mats.duplicate()
	mats["pad"] = _mats["pad_mid"]
	_commit(b, "PlatformMid", mats, parent, 200.0, 3300.0)


func _build_deck(b: Builder, rich: bool) -> void:
	b.box_at("concrete", Vector3(0, 657.0, 0), Vector3(60.0, 6.0, 60.0), Color(0.55, 0.56, 0.58, 1.0))
	b.plate("pad", 0.0, 0.0, 27.6, 27.6, DECK_Y + 0.035, Color.WHITE, Rect2(0, 0, 1, 1))
	if rich:
		# composite edge band under the pad
		for i in 4:
			var a := TAU * float(i) / 4.0 + PI * 0.25
			var p := Vector3(cos(a) * 28.8, DECK_Y + 0.02, sin(a) * 28.8)
			b.box_at("metal", p, Vector3(3.4, 0.5, 3.4), Color(0.45, 0.48, 0.53, 0.5))


func _build_deck_trim(b: Builder) -> void:
	# chamfered metal border around the pad
	for sx in [-1.0, 1.0]:
		b.box_at("metal", Vector3(sx * 29.44, DECK_Y + 0.08, 0), Vector3(1.2, 0.5, 60.08),
			Color(0.5, 0.53, 0.58, 0.5))
		b.box_at("metal", Vector3(0, DECK_Y + 0.08, sx * 29.44), Vector3(57.68, 0.5, 1.2),
			Color(0.5, 0.53, 0.58, 0.5))
		b.box_at("neon", Vector3(sx * 29.9, DECK_Y + 0.12, 0), Vector3(0.10, 0.10, 58.0),
			_with_phase(C_MAGENTA, 0.3))
		b.box_at("neon", Vector3(0, DECK_Y + 0.12, sx * 29.9), Vector3(58.0, 0.10, 0.10),
			_with_phase(C_MAGENTA, 0.6))
	# under-slab truss + ring lights (visible from below / through clouds)
	for i in 8:
		var a := TAU * float(i) / 8.0
		b.box_at("metal", Vector3(cos(a) * 18.0, 652.0, sin(a) * 18.0),
			Vector3(1.0, 2.2, 1.0), Color(0.55, 0.58, 0.64, 0.5))
		b.beam("metal", Vector3(0, 654.5, 0), Vector3(cos(a) * 29.0, 655.5, sin(a) * 29.0),
			0.8, 0.8, Color(0.55, 0.58, 0.64, 0.5))
	_square_ring(b, "neon", 654.4, 29.6, 0.55, C_CYAN, 0.1)
	_square_ring(b, "neon", 653.6, 29.2, 0.25, C_MAGENTA, 0.8)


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
			b.box_at("metal", Vector3(p.x, y0 + 0.58, p.z), Vector3(0.12, 1.16, 0.12),
				Color(0.60, 0.64, 0.70, 0.5))
			if absf(p.x) > 28.5 and absf(p.z) > 28.5:
				b.box_at("beacon", Vector3(p.x, y0 + 1.32, p.z), Vector3(0.24, 0.24, 0.24),
					Color(C_RED.r, C_RED.g, C_RED.b, _fract_hash(float(k) + float(si))))
		if si == 0:
			# two rail segments leaving the car-approach gap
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
	b.box_at("metal", Vector3(mid.x, y0 + 1.14, mid.z), size, Color(0.68, 0.72, 0.78, 0.5))
	var mid2 := Vector3(mid.x, y0 + 0.68, mid.z)
	b.box_at("metal", mid2, size, Color(0.55, 0.58, 0.64, 0.5))
	if neon:
		var lsize := Vector3(len - 0.2, 0.035, 0.035) if x_axis else Vector3(0.035, 0.035, len - 0.2)
		b.box_at("neon", Vector3(mid.x, y0 + 1.20, mid.z), lsize,
			_with_phase(C_CYAN, 0.7 if x_axis else 0.2))


func _build_landing(b: Builder) -> void:
	for side in [-1.0, 1.0]:
		b.box_at("neon", Vector3(side * 1.50, DECK_Y + 0.07, WALK_OFF_Z),
			Vector3(0.10, 0.045, 2.5), _with_phase(C_CYAN, 0.0))
	# a real chase-light ring around the 11.6 m landing circle
	for i in 32:
		var a := TAU * float(i) / 32.0
		var p := Vector3(cos(a) * 11.6, DECK_Y + 0.09, sin(a) * 11.6)
		var tangent := Vector3(-sin(a), 0.0, cos(a))
		var xf := Transform3D(Basis.looking_at(tangent, Vector3.UP), p)
		b.box("neon", xf, Vector3(0.05, 0.05, 1.05),
			_with_phase(C_CYAN if i % 4 != 0 else C_AMBER, float(i) / 32.0))
	# six landing pods on the circle + two rows of approach lights
	for i in 6:
		var a := TAU * float(i) / 6.0 + PI / 6.0
		var p := Vector3(cos(a) * 15.5, DECK_Y + 0.3, sin(a) * 15.5)
		b.box_at("metal", p, Vector3(1.6, 0.55, 1.6), Color(0.5, 0.53, 0.58, 0.5))
		b.box_at("neon", p + Vector3(0, 0.34, 0), Vector3(1.25, 0.12, 1.25),
			_with_phase(C_CYAN if i % 2 == 0 else C_AMBER, float(i) * 0.08))
	for side in [-1.0, 1.0]:
		for k in 6:
			var p := Vector3(side * 2.2, DECK_Y + 0.16, -24.0 - float(k) * 1.6)
			b.box_at("metal", p + Vector3(0, -0.1, 0), Vector3(0.9, 0.2, 0.9),
				Color(0.5, 0.53, 0.58, 0.5))
			b.box_at("neon", p + Vector3(0, 0.04, 0), Vector3(0.6, 0.08, 0.6),
				_with_phase(C_AMBER, float(k) * 0.09))


func _build_platform_equipment(b: Builder, rich: bool) -> void:
	# HVAC cluster, cabinets, dishes, crates, cable trays
	var units := [Vector3(17.0, 661.6, 16.5), Vector3(17.0, 661.6, 22.5)]
	for u in units:
		var up: Vector3 = u
		b.box_at("metal", up, Vector3(7.0, 3.2, 4.6), Color(0.46, 0.49, 0.54, 0.5))
		b.box_at("metal", up + Vector3(0, 1.75, 0), Vector3(7.4, 0.35, 5.0),
			Color(0.52, 0.55, 0.60, 0.5))
		for i in 3:
			var fp: Vector3 = up + Vector3(-2.2 + float(i) * 2.2, 1.98, 0)
			b.cyl("metal", fp, fp + Vector3(0, 0.16, 0), 1.05, 1.05, 12,
				Color(0.36, 0.38, 0.42, 0.0))
			b.box_at("metal", fp + Vector3(0, 0.18, 0), Vector3(0.18, 0.06, 2.0),
				Color(0.55, 0.58, 0.64, 0.5))
		for i in 2:
			b.box_at("neon", up + Vector3(-2.6 + float(i) * 5.2, 0.2, 2.33),
				Vector3(0.3, 0.12, 0.06), _with_phase(C_AMBER, float(i)))
	# electrical cabinets
	for i in 3:
		var p := Vector3(-8.0 + float(i) * 3.4, 661.35, 26.2)
		b.box_at("metal", p, Vector3(2.4, 2.6, 1.4), Color(0.40, 0.43, 0.48, 1.0))
		b.box_at("screen", p + Vector3(0, 0.2, -0.72), Vector3(1.4, 0.9, 0.06),
			Color(0.8, 1.0, 1.0, 0.8))
	# dishes
	for i in 2:
		var base := Vector3(22.0, DECK_Y + 0.1, -19.0 + float(i) * 4.5)
		b.cyl("metal", base, base + Vector3(0, 1.2, 0), 0.5, 0.4, 8,
			Color(0.55, 0.58, 0.64, 0.0))
		b.cyl("metal", base + Vector3(0, 1.2, 0), base + Vector3(0, 2.1, 0),
			0.35, 1.9, 16, Color(0.62, 0.66, 0.72, 0.0), false)
		b.cyl("metal", base + Vector3(0, 2.1, 0), base + Vector3(0, 3.3, 0),
			0.08, 0.08, 6, Color(0.7, 0.74, 0.8, 0.0))
	# crates
	for i in 4:
		var p := Vector3(-24.0 + float(i % 2) * 3.2, 660.8, -16.0 - float(i / 2) * 2.6)
		b.box_at("metal", p, Vector3(2.6, 1.5, 1.9), Color(0.38, 0.40, 0.45, 0.5))
		b.box_at("neon", p + Vector3(0, 0.78, 0), Vector3(2.2, 0.05, 1.5),
			_with_phase(C_AMBER, float(i) * 0.1))
	# cable tray / pipes along the north parapet
	for i in 2:
		b.cyl("metal", Vector3(-20.0, 660.5 + float(i) * 0.55, 27.0),
			Vector3(12.0, 660.5 + float(i) * 0.55, 27.0), 0.18, 0.18, 8,
			Color(0.55, 0.58, 0.64, 0.0))
	for k in 5:
		b.box_at("metal", Vector3(-16.0 + float(k) * 6.0, 660.55, 27.0),
			Vector3(0.3, 1.4, 0.3), Color(0.5, 0.53, 0.58, 0.5))
	if rich:
		# stair / lift headhouse
		b.box_at("concrete", Vector3(-20.0, 662.4, 20.0), Vector3(10.0, 4.8, 8.0),
			Color(0.58, 0.59, 0.61, 1.0))
		b.box_at("metal", Vector3(-20.0, 664.9, 20.0), Vector3(10.6, 0.4, 8.6),
			Color(0.5, 0.53, 0.58, 0.5))
		b.box_at("glass_dark", Vector3(-20.0, 662.2, 15.92), Vector3(3.0, 2.4, 0.2),
			Color(0.75, 0.92, 1.0, 1.0))
		b.box_at("neon", Vector3(-20.0, 663.6, 15.8), Vector3(3.4, 0.12, 0.12),
			_with_phase(C_AMBER, 0.4))
		b.box_at("screen", Vector3(-20.0, 662.9, 15.78), Vector3(1.2, 0.5, 0.05),
			Color(0.8, 1.0, 1.0, 0.7))
		# vent stack
		b.cyl("metal", Vector3(-26.0, 660.0, 12.0), Vector3(-26.0, 665.0, 12.0),
			0.5, 0.4, 10, Color(0.5, 0.53, 0.58, 0.0))
		b.box_at("metal", Vector3(-26.0, 665.1, 12.0), Vector3(1.6, 0.2, 1.6),
			Color(0.55, 0.58, 0.64, 0.5))


func _build_platform_gate(b: Builder) -> void:
	# terminal / access gate (future content placeholder) at the north edge
	var gz := 25.0
	for sx in [-1.0, 1.0]:
		b.box_at("metal", Vector3(sx * 7.2, DECK_Y + 3.0, gz), Vector3(1.8, 6.0, 6.0),
			Color(0.38, 0.40, 0.45, 0.5))
		b.box_at("neon", Vector3(sx * 6.3, DECK_Y + 3.0, gz - 3.05), Vector3(0.12, 5.4, 0.12),
			_with_phase(C_CYAN, 0.2 + float(sx) * 0.3))
	b.box_at("metal", Vector3(0, DECK_Y + 6.3, gz), Vector3(16.2, 1.2, 6.2),
		Color(0.42, 0.45, 0.50, 0.5))
	b.box_at("glass_dark", Vector3(0, DECK_Y + 2.7, gz - 3.0), Vector3(12.2, 5.4, 0.3),
		Color(0.45, 0.7, 0.85, 1.0))
	b.box_at("neon", Vector3(0, DECK_Y + 5.55, gz - 3.2), Vector3(14.0, 0.14, 0.14),
		_with_phase(C_MAGENTA, 0.6))
	b.box_at("screen", Vector3(0, DECK_Y + 7.1, gz - 2.85), Vector3(6.0, 1.7, 0.12),
		Color(1.0, 1.0, 1.0, 0.7))
	# side holo terminals
	for sx in [-1.0, 1.0]:
		b.box_at("metal", Vector3(sx * 10.5, DECK_Y + 0.9, gz - 5.0), Vector3(1.4, 1.8, 0.8),
			Color(0.45, 0.48, 0.53, 0.5))
		b.box_at("screen", Vector3(sx * 10.5, DECK_Y + 1.7, gz - 5.45), Vector3(1.2, 0.9, 0.06),
			Color(0.8, 1.0, 1.0, 0.8))


func _build_platform_beacon(b: Builder) -> void:
	var p := Vector3(-22.0, DECK_Y, 22.0)
	b.cyl("concrete", p, p + Vector3(0, 1.0, 0), 1.6, 1.2, 10, Color(0.6, 0.6, 0.62, 1.0))
	b.cyl("metal", p + Vector3(0, 1.0, 0), p + Vector3(0, 9.6, 0), 0.42, 0.26, 10,
		Color(0.55, 0.58, 0.64, 0.0))
	for i in 3:
		var y := DECK_Y + 3.0 + float(i) * 2.2
		b.box_at("metal", Vector3(p.x, y, p.z), Vector3(2.4, 0.14, 1.0),
			Color(0.6, 0.64, 0.70, 0.5))
	b.box_at("metal", Vector3(p.x, DECK_Y + 9.7, p.z), Vector3(1.6, 0.5, 1.6),
		Color(0.5, 0.53, 0.58, 0.5))
	b.box_at("beacon", Vector3(p.x, DECK_Y + 10.1, p.z), Vector3(0.7, 0.7, 0.7),
		Color(C_RED.r, C_RED.g, C_RED.b, 0.1))


func _build_platform_lights_geo(b: Builder, rich: bool) -> void:
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var base := Vector3(sx * 26.0, DECK_Y, sz * 26.0)
			b.cyl("metal", base, base + Vector3(0, 5.0, 0), 0.24, 0.18, 8,
				Color(0.5, 0.53, 0.58, 0.0))
			var head := base + Vector3(0, 5.05, 0)
			b.box_at("metal", head, Vector3(1.8, 0.4, 0.9), Color(0.45, 0.48, 0.53, 0.5))
			b.box_at("neon", head + Vector3(0, -0.24, 0), Vector3(1.4, 0.06, 0.62),
				_with_phase(C_WHITE, float(sx + sz) * 0.1))
			if rich:
				b.box_at("metal", head + Vector3(0, 0.3, 0), Vector3(0.3, 0.3, 0.3),
					Color(0.55, 0.58, 0.64, 0.5))


func _build_platform_anim(parent: Node) -> void:
	# rotating beacon pivot + beam
	_beacon_pivot = Node3D.new()
	_beacon_pivot.name = "BeaconPivot"
	_beacon_pivot.position = Vector3(-22.0, DECK_Y + 10.3, 22.0)
	parent.add_child(_beacon_pivot)
	var b := Builder.new()
	# cone lying along +Z, apex at pivot
	b.cyl("beam", Vector3.ZERO, Vector3(0, -10.0, 120.0), 0.4, 14.0, 18,
		Color(0.4, 0.85, 1.0, 1.0), false)
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "BeaconBeam"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.set_surface_override_material(0, _mats["beam"])
	_beacon_pivot.add_child(mi)

	# two slow crown searchlights, 500 m shafts visible from the city
	for i in 2:
		var pivot := Node3D.new()
		pivot.name = "CrownSearchlight%d" % i
		pivot.position = Vector3(-34.0 if i == 0 else 34.0, 650.0, -34.0 if i == 0 else 34.0)
		parent.add_child(pivot)
		var sb := Builder.new()
		sb.cyl("beam", Vector3.ZERO, Vector3(0.0, 80.0, -480.0), 1.2, 22.0, 18,
			Color(0.45, 0.85, 1.0, 1.0), false)
		sb.box_at("neon", Vector3.ZERO, Vector3(3.0, 2.2, 3.0), _with_phase(C_WHITE, 0.2))
		var smesh := sb.commit()
		var smi := MeshInstance3D.new()
		smi.mesh = smesh
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for k in sb.surface_keys().size():
			var sk := sb.surface_keys()[k]
			smi.set_surface_override_material(k, _mats["neon"] if sk == "neon" else _mats["beam_strong"])
		pivot.add_child(smi)
		_searchlights.append(pivot)


# ================================================================== beams / lights

func _build_far_beacon(parent: Node) -> void:
	# Fog-immune silhouette layer for the 3.4 km view from C rooftop.
	var b := Builder.new()
	var bands := [150.0, 300.0, 450.0, 580.0, 650.0]
	for y in bands:
		var h := _half_at(float(y)) + 1.2
		b.box_at("glow", Vector3(0, float(y), -h), Vector3(2.0 * h + 3.0, 2.6, 0.45),
			Color(0.45, 0.85, 1.0, 0.16))
		b.box_at("glow", Vector3(0, float(y), h), Vector3(2.0 * h + 3.0, 2.6, 0.45),
			Color(0.45, 0.85, 1.0, 0.12))
		b.box_at("glow", Vector3(-h, float(y), 0), Vector3(0.45, 2.6, 2.0 * h + 3.0),
			Color(0.45, 0.85, 1.0, 0.12))
		b.box_at("glow", Vector3(h, float(y), 0), Vector3(0.45, 2.6, 2.0 * h + 3.0),
			Color(0.45, 0.85, 1.0, 0.16))
	# vertical guide column above the crown
	b.cyl("glow", Vector3(0, 656.0, 0), Vector3(0, 980.0, 0), 2.4, 26.0, 20,
		Color(0.42, 0.86, 1.0, 0.12), false)
	b.cyl("glow", Vector3(0, 900.0, 0), Vector3(0, 1400.0, 0), 14.0, 60.0, 16,
		Color(0.35, 0.70, 1.0, 0.05), false)
	# corporate logo back-light on the south face
	b.box_at("glow", Vector3(0, 511.0, -_half_at(511.0) - 1.35), Vector3(52.0, 13.0, 0.4),
		Color(0.55, 0.9, 1.0, 0.22))
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "FarBeacon"
	mi.mesh = mesh
	_log_mesh(mi, mi.name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		mi.set_surface_override_material(i, _mats.get(b.surface_keys()[i], null))
	mi.visibility_range_begin = 1400.0 * U
	mi.visibility_range_begin_margin = 100.0 * U
	mi.visibility_range_end = 13000.0 * U
	parent.add_child(mi)

	var nquad := QuadMesh.new()
	nquad.size = Vector2(1.0, 1.0)
	var nhalo := MeshInstance3D.new()
	nhalo.name = "NearHalo"
	nhalo.mesh = nquad
	nhalo.position = Vector3(0.0, 650.0, 0.0)
	nhalo.scale = Vector3(30.0, 30.0, 1.0)
	nhalo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nhalo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	nhalo.material_override = _mats["near_halo"]
	parent.add_child(nhalo)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var halo := MeshInstance3D.new()
	halo.name = "FarHalo"
	halo.mesh = quad
	halo.position = Vector3(0.0, 661.0, 0.0)
	halo.scale = Vector3(150.0, 150.0, 1.0)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	halo.material_override = _mats["far_halo"]
	halo.visibility_range_begin = 1400.0 * U
	halo.visibility_range_end = 13000.0 * U
	parent.add_child(halo)


func _build_corp_landmarks(parent: Node) -> void:
	# Focal Landmark #2: Monumental Aethel Global emblem + wide wordmark on the Central Data-Center Tower
	# plus 3 concentric glowing holographic rings crowning the spire above DECK_Y=660m.
	var batch := ScreenBatch.new()
	var sy := 520.0
	var hs := _half_at(sy) + 0.9
	batch.add_panel("corp_datacenter", Vector3(0, sy, -hs), Vector2(45.0, 45.0), Vector3(0, 0, -1), 3.35)
	batch.add_panel("corp_datacenter", Vector3(0, sy, hs), Vector2(45.0, 45.0), Vector3(0, 0, 1), 3.0)
	batch.add_panel("corp_datacenter", Vector3(-hs, sy, 0), Vector2(42.0, 42.0), Vector3(-1, 0, 0), 3.0)
	batch.add_panel("corp_datacenter", Vector3(hs, sy, 0), Vector2(42.0, 42.0), Vector3(1, 0, 0), 3.0)
	var by := 456.0
	var hb := _half_at(by) + 0.9
	batch.add_panel("corp_riverfront", Vector3(0, by, -hb), Vector2(48.0, 19.2), Vector3(0, 0, -1), 3.1)
	batch.add_panel("wanted_01", Vector3(-hb, 370.0, 0), Vector2(24.0, 48.0), Vector3(-1, 0, 0), 2.8)
	batch.add_panel("portrait_03", Vector3(hb, 370.0, 0), Vector2(24.0, 48.0), Vector3(1, 0, 0), 2.8)
	batch.commit(parent, "CentralCorpScreens")

	# Concentric glowing holographic rings around the spire above y=660m (clear of the 60x60 deck).
	var b := Builder.new()
	var ring_specs := [
		{"y": 692.0, "r": 42.0, "thick": 0.95, "col": C_CYAN, "tilt": Vector3(0.22, 0.0, 0.14)},
		{"y": 726.0, "r": 32.0, "thick": 0.85, "col": Color(1.0, 0.72, 0.28), "tilt": Vector3(-0.18, 0.4, -0.20)},
		{"y": 758.0, "r": 22.0, "thick": 0.75, "col": C_MAGENTA, "tilt": Vector3(0.14, 0.9, 0.24)},
	]
	for rs in ring_specs:
		var ry: float = rs["y"]
		var rad: float = rs["r"]
		var th: float = rs["thick"]
		var col: Color = rs["col"]
		var rot := Basis.from_euler(rs["tilt"])
		var segs := 28
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			var p0 := Vector3(0, ry, 0) + rot * Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
			var p1 := Vector3(0, ry, 0) + rot * Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
			b.beam("neon", p0, p1, th, th, _with_phase(col, float(i) * 0.12))
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "CentralHoloRings"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		mi.set_surface_override_material(i, _mats.get(b.surface_keys()[i], null))
	parent.add_child(mi)


func _build_beams(parent: Node) -> void:
	var b := Builder.new()
	# three approach guide beams rising from the landing gap
	b.cyl("beam", Vector3(-9.0, DECK_Y + 1.0, -29.0), Vector3(-18.0, 610.0, -96.0),
		0.6, 11.0, 16, Color(1, 1, 1, 1), false)
	b.cyl("beam", Vector3(0.0, DECK_Y + 1.0, -29.0), Vector3(0.0, 600.0, -110.0),
		0.6, 13.0, 16, Color(1, 1, 1, 1), false)
	b.cyl("beam", Vector3(9.0, DECK_Y + 1.0, -29.0), Vector3(18.0, 610.0, -96.0),
		0.6, 11.0, 16, Color(1, 1, 1, 1), false)
	var mesh := b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "ApproachBeams"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b.surface_keys().size():
		mi.set_surface_override_material(i, _mats["beam"])
	parent.add_child(mi)

	# vertical guide column above the platform (near-field beacon)
	var b3 := Builder.new()
	b3.cyl("beam", Vector3(-22.0, DECK_Y + 10.0, 22.0), Vector3(-22.0, DECK_Y + 420.0, 22.0),
		2.0, 18.0, 20, Color(0.42, 0.86, 1.0, 1.0), false)
	b3.cyl("beam", Vector3(-22.0, DECK_Y + 10.0, 22.0), Vector3(-22.0, DECK_Y + 620.0, 22.0),
		0.8, 6.0, 16, Color(0.62, 0.92, 1.0, 1.0), false)
	var mesh3 := b3.commit()
	var mi3 := MeshInstance3D.new()
	mi3.name = "NearBeaconColumn"
	mi3.mesh = mesh3
	mi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi3.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for k in b3.surface_keys().size():
		mi3.set_surface_override_material(k, _mats["beam_beacon"])
	parent.add_child(mi3)

	var b2 := Builder.new()
	b2.cyl("beam_warm", Vector3(-27.0, DECK_Y + 1.0, -27.0), Vector3(-80.0, 540.0, -80.0),
		0.5, 9.0, 14, Color(1, 1, 1, 1), false)
	b2.cyl("beam_warm", Vector3(27.0, DECK_Y + 1.0, -27.0), Vector3(80.0, 540.0, -80.0),
		0.5, 9.0, 14, Color(1, 1, 1, 1), false)
	var mesh2 := b2.commit()
	var mi2 := MeshInstance3D.new()
	mi2.name = "ApproachBeamsWarm"
	mi2.mesh = mesh2
	mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi2.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for i in b2.surface_keys().size():
		mi2.set_surface_override_material(i, _mats["beam_warm"])
	parent.add_child(mi2)


func _build_platform_lights() -> void:
	# The level owns the environment, so the platform carries its own practicals.
	_add_spot(Vector3(-20.0, DECK_Y + 5.2, 16.0), Vector3(0.0, DECK_Y + 0.2, 0.0),
		Color(0.72, 0.86, 1.0), 55.0, 90.0, 42.0)
	_add_spot(Vector3(20.0, DECK_Y + 5.2, -16.0), Vector3(0.0, DECK_Y + 0.2, 0.0),
		Color(1.0, 0.78, 0.55), 48.0, 90.0, 40.0)
	_add_spot(Vector3(20.0, DECK_Y + 5.2, 16.0), Vector3(2.0, DECK_Y + 0.2, 2.0),
		Color(0.80, 0.90, 1.0), 40.0, 80.0, 38.0)
	_add_spot(Vector3(-20.0, DECK_Y + 5.2, -16.0), Vector3(-2.0, DECK_Y + 0.2, -2.0),
		Color(1.0, 0.72, 0.45), 40.0, 80.0, 38.0)
	_add_omni(Vector3(-20.0, DECK_Y + 3.0, 20.0), Color(0.55, 0.8, 1.0), 9.0, 42.0)
	_add_omni(Vector3(17.0, DECK_Y + 3.0, 18.0), Color(1.0, 0.62, 0.35), 8.0, 38.0)
	_add_omni(Vector3(0.0, DECK_Y + 8.5, 0.0), Color(0.78, 0.88, 1.0), 12.0, 50.0)


func _build_lights() -> void:
	_build_platform_lights()
	# architectural uplights on the shaft (reveal fins / ledges at 300 m)
	_add_spot(Vector3(-18.0, 160.0, -36.0), Vector3(-14.0, 340.0, -30.0),
		Color(0.65, 0.82, 1.0), 45.0, 260.0, 30.0)
	_add_spot(Vector3(18.0, 340.0, -34.0), Vector3(12.0, 520.0, -27.0),
		Color(0.72, 0.86, 1.0), 45.0, 260.0, 30.0)
	_add_spot(Vector3(36.0, 210.0, 16.0), Vector3(30.0, 400.0, 11.0),
		Color(1.0, 0.74, 0.48), 42.0, 240.0, 28.0)
	_add_spot(Vector3(32.0, 470.0, -16.0), Vector3(27.0, 620.0, -11.0),
		Color(1.0, 0.70, 0.42), 36.0, 220.0, 26.0)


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
	l.distance_fade_begin = 90.0 * U
	l.distance_fade_length = 35.0 * U
	l.light_specular = 0.6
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
	l.distance_fade_begin = 90.0 * U
	l.distance_fade_length = 35.0 * U
	add_child(l)
	l.position = (Vector3(TOWER_X, 0, TOWER_Z) + pos_m) * U


# ================================================================== clouds

func _build_clouds(parent: Node, height_offset := 0.0, with_puffs := true) -> void:
	var layer_y := [286.0, 314.0, 342.0, 370.0]
	for i in 4:
		var plane := PlaneMesh.new()
		plane.size = Vector2(CLOUD_SIZE_M, CLOUD_SIZE_M)
		var mi := MeshInstance3D.new()
		mi.name = "CloudLayer%d" % i
		mi.mesh = plane
		mi.position = Vector3(0.0, layer_y[i], 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.extra_cull_margin = 800.0
		mi.ignore_occlusion_culling = true
		var material: ShaderMaterial = _mats["cloud_floor"] if i == 0 else _mats["cloud_%d" % i]
		if i > 0 and not is_zero_approx(height_offset):
			material.set_shader_parameter("u_layer_y", layer_y[i] + height_offset)
		mi.set_surface_override_material(0, material)
		parent.add_child(mi)
		_cloud_layers.append(mi)

	if with_puffs:
		_build_cloud_puffs(parent)


func _build_cloud_puffs(parent: Node) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	var count := 180
	mm.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x51A0C1
	for i in count:
		var ang := rng.randf() * TAU
		var pick := rng.randf()
		var near := pick < 0.52
		var rim := pick > 0.80
		var radius := rng.randf_range(160.0, 760.0) if near else (
			rng.randf_range(1800.0, 2080.0) if rim else rng.randf_range(760.0, 1800.0))
		var y := rng.randf_range(350.0, 379.0) if near else (
			rng.randf_range(362.0, 379.0) if rim else rng.randf_range(320.0, 378.0))
		var s := rng.randf_range(120.0, 420.0) if near else (
			rng.randf_range(320.0, 620.0) if rim else rng.randf_range(100.0, 360.0))
		# fewer puffs right around the shaft so the facade reads
		if radius < 90.0:
			radius += 120.0
		var p := Vector3(cos(ang) * radius, y, sin(ang) * radius)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.72, 1.0))
		mm.set_instance_transform(i, Transform3D(basis, p))
		var a := rng.randf_range(0.20, 0.50)
		mm.set_instance_color(i, Color(1.0, 1.0, 1.0, a))
	# dense collar around the shaft: a camera inside the cloud deck must be
	# veiled by 3D billows (the capture harness hides CanvasLayer overlays)
	for i in 50:
		var idx := count - 50 + i
		var cang := rng.randf() * TAU
		var cradius := rng.randf_range(95.0, 560.0)
		var cy := rng.randf_range(286.0, 377.0)
		var cs := rng.randf_range(150.0, 420.0)
		var cp := Vector3(cos(cang) * cradius, cy, sin(cang) * cradius)
		var cb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(cs, cs * 0.78, 1.0))
		mm.set_instance_transform(idx, Transform3D(cb, cp))
		mm.set_instance_color(idx, Color(1.0, 1.0, 1.0, rng.randf_range(0.32, 0.62)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "CloudPuffs"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.custom_aabb = AABB(Vector3(-2700, 250, -2700), Vector3(5400, 180, 5400))
	mmi.extra_cull_margin = 600.0
	mmi.ignore_occlusion_culling = true
	mmi.material_override = _mats["puff"]
	parent.add_child(mmi)


func _build_overlay() -> void:
	# A screen-covering 3D quad placed just ahead of the active camera.  It is
	# world-space (survives capture tools that hide CanvasLayers) and not
	# volumetric fog, so it cannot produce froxel mesh artifacts.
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


func _update_cloud_overlay() -> void:
	if _overlay == null or _overlay_mat == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var y_m := cam.global_position.y / U
	var tower_w := Vector3(TOWER_X, 0, TOWER_Z) * U
	var dxz := Vector2(cam.global_position.x - tower_w.x, cam.global_position.z - tower_w.z).length() / U
	var vert := smoothstep(276.0, 302.0, y_m) * (1.0 - smoothstep(358.0, 392.0, y_m))
	var radial := 1.0 - smoothstep(2600.0, 3000.0, dxz)
	var immersion := clampf(vert * radial, 0.0, 1.0)
	_overlay_mat.set_shader_parameter("u_immersion", immersion)
	if immersion <= 0.012:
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
		var base := 30.0 + float(idx) * 200.0
		var span := 590.0
		var speed := 18.0 + float(idx) * 7.0
		var t := fmod(_time * speed + base * 1.7, span * 2.0)
		var y := base + (t if t < span else span * 2.0 - t)
		var h := _half_at(y)
		mi.position = Vector3(h + 1.35, y, -3.6 + float(idx) * 3.6)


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
	# whole tower body (coarse) + landing deck + terminal
	_add_box_shape(body, Vector3(TOWER_X, 0, TOWER_Z) * U + Vector3(0, 330.0 * U, 0),
		Vector3(60.0 * U, 660.0 * U, 60.0 * U))
	_add_box_shape(body, Vector3(TOWER_X, 0, TOWER_Z) * U + Vector3(0, 657.0 * U, 0),
		Vector3(60.0 * U, 6.0 * U, 60.0 * U))
	_add_box_shape(body, Vector3(TOWER_X, 0, TOWER_Z) * U + Vector3(0, 663.0 * U, 25.0 * U),
		Vector3(16.2 * U, 6.6 * U, 6.2 * U))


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
		"hx": TOWER_HALF * U,
		"hz": TOWER_HALF * U,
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


# The antenna encounter uses the same landing pad and cloud deck at a local
# ground height of zero, as required by its player movement and boss arena.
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
