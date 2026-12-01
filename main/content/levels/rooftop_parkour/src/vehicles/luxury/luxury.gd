extends Node3D
## Luxury hover sedan — "Vespera" class.
##
## Contract (see design/vehicle_interface.md):
##   * root origin = centre of the standable deck top, deck plane at y = 0
##   * local -Z is forward, body below y = 0, dimensions authored in metres
##   * Deck marker + Flames parent exist as children
##   * vehicle_kind / length_m / width_m / height_m / deck_size_m / cruise_speed_mps
##   * set_engine(power), set_lod(level)
##
## The coachwork is a flat-faceted flattened tetrahedron with a continuous
## triangular thruster ring and a three-layer plasma curtain.

const Builder = preload("res://rooftop_parkour/src/vehicles/luxury/hull_builder.gd")

@export var vehicle_kind: String = "luxury"
@export var length_m: float = 6.78
@export var width_m: float = 3.40
@export var height_m: float = 1.80
@export var deck_size_m: Vector2 = Vector2(4.0, 2.4)
@export var cruise_speed_mps: float = 22.0
@export var engine_power: float = 0.72

const Y_MOUTH := -1.66

var _dir := ""
var _built := false
var _lod := 0
var _engine := 0.72
var _textures := {}
var _shaders := {}
var _mats := {}
var _body: Node3D
var _details: Node3D
var _interior: Node3D
var _flames: Node3D
var _flame_meshes := {}
var _tri_count := 0


func _ready() -> void:
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	_dir = get_script().resource_path.get_base_dir()
	_engine = clampf(engine_power, 0.0, 1.0)

	_body = _ensure_node("Body")
	_details = _ensure_node("Details")
	_interior = _ensure_node("Interior")
	_flames = _ensure_node("Flames")
	_flames.position = Vector3(0.0, Y_MOUTH, 0.0)
	var deck := get_node_or_null("Deck")
	if deck == null:
		deck = Marker3D.new()
		deck.name = "Deck"
		add_child(deck)
	deck.position = Vector3.ZERO

	_make_textures()
	_make_materials()

	var builder = Builder.new()
	builder.build()
	var body_meshes := builder.commit(builder.body_buckets())
	var detail_meshes := builder.commit(builder.detail_buckets())
	_tri_count = builder.triangle_count(builder.body_buckets()) + builder.triangle_count(builder.detail_buckets())

	for key in body_meshes.keys():
		var mi := _instance(body_meshes[key], key)
		if key == "interior" or key == "interior_floor" or key == "screen" or key == "cabin_light":
			_interior.add_child(mi)
		else:
			_body.add_child(mi)
	for key in detail_meshes.keys():
		var mi2 := _instance(detail_meshes[key], key)
		_details.add_child(mi2)

	_build_flames(builder)
	_tri_count += _flame_tri_count()
	set_engine(_engine)
	set_lod(_lod)


func _ensure_node(node_name: String) -> Node3D:
	var n := get_node_or_null(node_name)
	if n is Node3D:
		return n
	var created := Node3D.new()
	created.name = node_name
	add_child(created)
	return created


func _instance(mesh: Mesh, key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "MI_" + key
	mi.mesh = mesh
	mi.material_override = _mats.get(key, null)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if key in ["glass", "throat", "headlight", "taillight", "sidelight", "cabin_light", "screen"]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build_flames(builder) -> void:
	var surfaces: Dictionary = builder.build_flames()
	var params := {
		"flame_core": {
			"core_color": Color(0.80, 0.95, 1.0), "mid_color": Color(0.52, 0.88, 1.0),
			"tip_color": Color(0.16, 0.48, 1.0), "intensity": 0.155, "speed": 10.0,
			"alpha_scale": 0.72, "layer": 0.0, "turbulence": 0.92, "pulse": 0.10,
			"render_priority": 5,
		},
		"flame_plume": {
			"core_color": Color(0.78, 0.96, 1.0), "mid_color": Color(0.30, 0.72, 1.0),
			"tip_color": Color(0.03, 0.18, 0.85), "intensity": 0.070, "speed": 7.5,
			"alpha_scale": 0.52, "layer": 1.0, "turbulence": 0.98, "pulse": 0.16,
			"render_priority": 4,
		},
		"flame_halo": {
			"core_color": Color(0.45, 0.82, 1.0), "mid_color": Color(0.12, 0.42, 1.0),
			"tip_color": Color(0.01, 0.05, 0.45), "intensity": 0.022, "speed": 5.2,
			"alpha_scale": 0.26, "layer": 2.0, "turbulence": 1.0, "pulse": 0.22,
			"render_priority": 3,
		},
	}
	for key in surfaces.keys():
		if not params.has(key):
			continue
		var mat: ShaderMaterial = _mats[key]
		var p: Dictionary = params[key]
		var layer: float = float(p.get("layer", 0.0))
		var shared_layer := 1.0 if layer < 0.5 else (0.55 if layer < 1.5 else 0.0)
		var gain := float(p.get("intensity", 0.08)) * 12.0
		mat.set_shader_parameter("core_color", p.get("core_color", Color(0.8, 0.95, 1.0)))
		mat.set_shader_parameter("sheath_color", p.get("mid_color", Color(0.4, 0.8, 1.0)))
		mat.set_shader_parameter("outer_color", p.get("tip_color", Color(0.1, 0.4, 1.0)))
		mat.set_shader_parameter("energy", gain)
		mat.set_shader_parameter("intensity", 1.0)
		mat.set_shader_parameter("layer", shared_layer)
		mat.set_shader_parameter("speed", p.get("speed", 8.0))
		mat.set_shader_parameter("turbulence", p.get("turbulence", 0.9))
		mat.set_shader_parameter("pulse", p.get("pulse", 0.1))
		mat.set_shader_parameter("alpha_scale", p.get("alpha_scale", 0.7))
		mat.set_shader_parameter("length_power", 1.4)
		mat.set_shader_parameter("power", _engine)
		if p.has("render_priority"):
			mat.render_priority = int(p["render_priority"])
		var mi := MeshInstance3D.new()
		mi.name = "MI_" + key
		mi.mesh = surfaces[key]
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_flames.add_child(mi)
		_flame_meshes[key] = mi


func _flame_tri_count() -> int:
	var total := 0
	for key in _flame_meshes.keys():
		var mi: MeshInstance3D = _flame_meshes[key]
		if mi.mesh != null:
			total += mi.mesh.get_faces().size() / 3
	return total


# ------------------------------------------------------------------ textures

func _make_textures() -> void:
	_textures["fine"] = _normal_tex(256, 0.028, 11, 4, 1.6)
	_textures["flake"] = _normal_tex(128, 0.30, 27, 2, 3.2)
	_textures["brush"] = _brush_normal_tex(256, 32, 41, 2.6)
	_textures["weave"] = _weave_normal_tex(128, 0.85)


func _normal_tex(size: int, freq: float, seed_value: int, octaves: int, strength: float) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = freq
	noise.fractal_octaves = octaves
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	var h: Image = noise.get_seamless_image(size, size)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var xl := h.get_pixel((x - 1 + size) % size, y).r
			var xr := h.get_pixel((x + 1) % size, y).r
			var yu := h.get_pixel(x, (y - 1 + size) % size).r
			var yd := h.get_pixel(x, (y + 1) % size).r
			var n := Vector3((xl - xr) * strength, (yu - yd) * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _brush_normal_tex(size: int, streak: float, seed_value: int, strength: float) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.35
	noise.fractal_octaves = 2
	var h := PackedFloat32Array()
	h.resize(size * size)
	for y in size:
		for x in size:
			h[y * size + x] = noise.get_noise_2d(float(x) * 0.12, float(y) * 9.0) * 0.8 \
				+ noise.get_noise_2d(float(x) * 0.9, float(y) * 26.0) * 0.2
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var xl := h[y * size + ((x - 1 + size) % size)]
			var xr := h[y * size + ((x + 1) % size)]
			var yu := h[((y - 1 + size) % size) * size + x]
			var yd := h[((y + 1) % size) * size + x]
			var n := Vector3((xl - xr) * 0.30, (yu - yd) * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _weave_normal_tex(size: int, strength: float) -> ImageTexture:
	var h := PackedFloat32Array()
	h.resize(size * size)
	for y in size:
		for x in size:
			var u := float(x) / float(size) * 6.28318 * 8.0
			var v := float(y) / float(size) * 6.28318 * 8.0
			var block := int((x / 8 + y / 8) % 2)
			var weave := sin(v) if block == 0 else sin(u)
			h[y * size + x] = weave * 0.5 + sin(u * 0.5) * 0.12
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var xl := h[y * size + ((x - 1 + size) % size)]
			var xr := h[y * size + ((x + 1) % size)]
			var yu := h[((y - 1 + size) % size) * size + x]
			var yd := h[((y + 1) % size) * size + x]
			var n := Vector3((xl - xr) * strength, (yu - yd) * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ materials

func _shader(file: String) -> Shader:
	if _shaders.has(file):
		return _shaders[file]
	var s: Shader
	match file:
		"luxury_paint.gdshader", "luxury_carbon.gdshader":
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
		"luxury_chrome.gdshader", "luxury_under.gdshader", "luxury_interior.gdshader":
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_metal.gdshader")
		"luxury_glass.gdshader":
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_glass.gdshader")
		"luxury_light.gdshader":
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
		"luxury_throat.gdshader", "luxury_flame.gdshader":
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")
		_:
			s = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
	_shaders[file] = s
	return s


func _style_for(key: String, shader_file: String) -> int:
	if shader_file == "luxury_carbon.gdshader":
		return 4
	if shader_file == "luxury_paint.gdshader":
		return 1
	if shader_file == "luxury_chrome.gdshader":
		return 1
	if shader_file == "luxury_under.gdshader":
		return 2
	if shader_file == "luxury_interior.gdshader":
		return 3
	if shader_file == "luxury_glass.gdshader":
		return 1
	if shader_file == "luxury_light.gdshader":
		return 1
	return 0


func _mat(key: String, shader_file: String, params: Dictionary) -> void:
	var m := ShaderMaterial.new()
	m.shader = _shader(shader_file)
	var style := _style_for(key, shader_file)
	if shader_file == "luxury_light.gdshader" and params.has("style"):
		params["lens_style"] = params["style"]
	params["style"] = style
	for k in params.keys():
		m.set_shader_parameter(k, params[k])
	_mats[key] = m


func _make_materials() -> void:
	_mat("paint", "luxury_paint.gdshader", {
		"normal_tex": _textures["fine"],
		"flake_tex": _textures["flake"],
		"paint_deep": Color(0.032, 0.041, 0.058),
		"paint_top": Color(0.022, 0.034, 0.058),
		"sheen_color": Color(0.14, 0.38, 0.78),
		"flake_color": Color(0.55, 0.74, 1.0),
		"flake_amount": 0.55,
		"flake_scale": 20.0,
		"normal_strength": 0.55,
		"roughness_base": 0.25,
		"seam_strength": 1.0,
		"rain_amount": 0.55,
		"wear_amount": 0.30,
	})
	_mat("carbon", "luxury_carbon.gdshader", {
		"weave_tex": _textures["weave"],
		"normal_tex": _textures["fine"],
		"weave_scale": 20.0,
		"weave_strength": 0.30,
		"rain_amount": 0.7,
	})
	_mat("chrome", "luxury_chrome.gdshader", {
		"brush_tex": _textures["brush"],
		"normal_tex": _textures["fine"],
		"chrome_color": Color(0.62, 0.66, 0.72),
		"chrome_tint": Color(0.30, 0.48, 0.68),
		"brush_strength": 0.72,
		"roughness_base": 0.11,
		"grime_amount": 0.22,
	})
	_mat("glass", "luxury_glass.gdshader", {
		"normal_tex": _textures["fine"],
		"tint_alpha": 0.58,
		"rain_amount": 0.90,
		"haze_strength": 0.07,
	})
	_mat("under", "luxury_under.gdshader", {
		"normal_tex": _textures["fine"],
		"rib_scale": 15.0,
		"rib_strength": 1.0,
	})
	_mat("interior", "luxury_interior.gdshader", {
		"normal_tex": _textures["fine"],
		"quilt_scale": 5.5,
		"cove_strength": 0.16,
	})
	_mat("interior_floor", "luxury_interior.gdshader", {
		"normal_tex": _textures["fine"],
		"leather_dark": Color(0.007, 0.008, 0.011),
		"leather_light": Color(0.020, 0.023, 0.030),
		"quilt_scale": 1.1,
		"cove_strength": 0.0,
	})
	_mat("headlight", "luxury_light.gdshader", {
		"normal_tex": _textures["fine"],
		"light_color": Color(0.76, 0.92, 1.0),
		"core_color": Color(0.96, 1.0, 1.0),
		"intensity": 2.6,
		"style": 0,
	})
	_mat("taillight", "luxury_light.gdshader", {
		"normal_tex": _textures["fine"],
		"light_color": Color(0.82, 0.03, 0.02),
		"core_color": Color(1.0, 0.22, 0.12),
		"intensity": 0.95,
		"style": 2,
		"led_density": 22.0,
	})
	_mat("sidelight", "luxury_light.gdshader", {
		"normal_tex": _textures["fine"],
		"light_color": Color(0.24, 0.72, 1.0),
		"core_color": Color(0.85, 0.98, 1.0),
		"intensity": 0.34,
		"style": 0,
		"pulse_speed": 0.0,
	})
	_mat("cabin_light", "luxury_light.gdshader", {
		"normal_tex": _textures["fine"],
		"light_color": Color(0.26, 0.68, 1.0),
		"core_color": Color(0.72, 0.92, 1.0),
		"intensity": 0.85,
		"style": 3,
	})
	_mat("screen", "luxury_light.gdshader", {
		"normal_tex": _textures["fine"],
		"light_color": Color(0.12, 0.40, 1.0),
		"core_color": Color(0.55, 0.82, 1.0),
		"intensity": 0.55,
		"style": 1,
		"led_density": 30.0,
	})
	_mat("paint_lower", "luxury_paint.gdshader", {
		"normal_tex": _textures["fine"],
		"flake_tex": _textures["flake"],
		"paint_deep": Color(0.022, 0.028, 0.040),
		"paint_top": Color(0.095, 0.120, 0.155),
		"sheen_color": Color(0.06, 0.16, 0.34),
		"flake_color": Color(0.30, 0.42, 0.62),
		"flake_amount": 0.18,
		"flake_boost": 0.35,
		"flake_scale": 16.0,
		"normal_strength": 0.45,
		"roughness_base": 0.44,
		"metallic_base": 0.14,
		"seam_strength": 0.0,
		"rain_amount": 0.35,
		"wear_amount": 0.18,
	})
	var throat := ShaderMaterial.new()
	throat.shader = _shader("luxury_throat.gdshader")
	throat.set_shader_parameter("style", 4)
	throat.set_shader_parameter("glow_color", Color(0.55, 0.90, 1.0))
	throat.set_shader_parameter("hot_color", Color(0.95, 1.0, 1.0))
	throat.set_shader_parameter("strength", 0.55)
	throat.set_shader_parameter("radial_power", 2.1)
	throat.render_priority = 2
	_mats["throat"] = throat
	for key in ["flame_core", "flame_plume", "flame_halo"]:
		var fm := ShaderMaterial.new()
		fm.shader = _shader("luxury_flame.gdshader")
		fm.set_shader_parameter("style", 0)
		fm.set_shader_parameter("power", _engine)
		_mats[key] = fm


# ------------------------------------------------------------------ api

func set_engine(power: float) -> void:
	_engine = clampf(power, 0.0, 1.0)
	engine_power = _engine
	if not _built:
		return
	var length_scale := lerpf(0.26, 1.0, pow(_engine, 0.9))
	_flames.scale = Vector3(1.0, length_scale, 1.0)
	for key in ["flame_core", "flame_plume", "flame_halo"]:
		if _mats.has(key):
			(_mats[key] as ShaderMaterial).set_shader_parameter("engine", _engine)
			(_mats[key] as ShaderMaterial).set_shader_parameter("power", _engine)
	if _mats.has("throat"):
		(_mats["throat"] as ShaderMaterial).set_shader_parameter("strength", 0.22 + 0.62 * _engine)
	if _mats.has("sidelight"):
		(_mats["sidelight"] as ShaderMaterial).set_shader_parameter("intensity", 0.26 + 0.12 * _engine)


func set_lod(level: int) -> void:
	_lod = 1 if level >= 1 else 0
	if not _built:
		return
	_details.visible = _lod == 0
	_interior.visible = _lod == 0
	if _flame_meshes.has("flame_halo"):
		_flame_meshes["flame_halo"].visible = _lod == 0
	var shadows := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Only the solid coachwork projects shadows; lamps, glass, throat and flame
	# stay shadowless so their glow is never clipped by a hard shadow.
	var shadow_mats := ["MI_paint", "MI_paint_lower", "MI_carbon", "MI_chrome", "MI_under"]
	for n in _body.get_children():
		if n is MeshInstance3D and String(n.name) in shadow_mats:
			(n as MeshInstance3D).cast_shadow = shadows


func get_triangle_count() -> int:
	return _tri_count


func get_deck_size_m() -> Vector2:
	return deck_size_m


func get_far_mesh() -> Mesh:
	# The traffic module can fall back to scene instancing; a single merged
	# far mesh would lose the emissive ring, so no MultiMesh proxy is offered.
	return null
