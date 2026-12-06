extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## Rooftop parkour — weather / atmosphere module.
##
## Owns: procedural sky, WorldEnvironment (glow, exponential depth haze, SSAO,
## lightweight SSR, Filmic tonemap), moon/fill/lightning lights, camera-following
## rain (particles + far curtains), ground splash layer, wet-lens overlay,
## reflection probes and neon-halo helpers.
##
## Deliberately NEVER enables Environment.sdfgi_enabled (Mesa LLVM 15 crash) or
## Environment.volumetric_fog_enabled (full-screen froxel grid artifact).

const U := 1.0 / 0.547

const SKY_SHADER := preload("res://rooftop_parkour/src/fx/gfx/sky.gdshader")
const RAIN_SHADER := preload("res://rooftop_parkour/src/fx/gfx/rain_streak.gdshader")
const VEIL_SHADER := preload("res://rooftop_parkour/src/fx/gfx/rain_veil.gdshader")
const SPLASH_SHADER := preload("res://rooftop_parkour/src/fx/gfx/rain_splash.gdshader")
const GLOW_SHADER := preload("res://rooftop_parkour/src/fx/gfx/fx_glow.gdshader")
const LENS_SHADER := preload("res://rooftop_parkour/src/fx/gfx/wet_lens.gdshader")
const SKY_DOME_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled, shadows_disabled, ambient_light_disabled;
uniform sampler2D sky_pano : filter_linear, repeat_enable;
uniform vec3 lightning_col = vec3(0.62, 0.74, 1.0);
uniform float flash = 0.0;
varying vec3 v_dir;
void vertex() {
	v_dir = VERTEX;
}
void fragment() {
	vec3 d = normalize(v_dir);
	float u = atan(d.z, d.x) * 0.15915494309 + 0.5;
	float v = clamp(0.5 - asin(clamp(d.y, -1.0, 1.0)) * 0.31830988618, 0.002, 0.998);
	vec3 col = texture(sky_pano, vec2(u, v)).rgb;
	col += lightning_col * flash * vec3(0.14, 0.17, 0.22);
	ALBEDO = col * 0.90;
}
"""
var _using_baked_sky := false
var _baked_sky_mood := ""
var _sw_sky_dome: MeshInstance3D = null

const MOODS := {
	"storm": {
		# Deep sapphire-indigo night sky with crisp silver-blue moonlight and
		# balanced warm-furnace / cool-bay horizon bounce so both V4 raw concrete
		# and V5 sapphire-champagne skyscrapers read with true PBR depth.
		"zenith": Vector3(0.0055, 0.0095, 0.0290),
		"mid": Vector3(0.0185, 0.0265, 0.0700),
		"horizon": Vector3(0.0680, 0.0740, 0.1620),
		"glow_a": Vector3(0.520, 0.240, 0.680),
		"glow_b": Vector3(0.110, 0.440, 0.820),
		"cloud_dark": Vector3(0.0065, 0.0095, 0.0240),
		"cloud_lit": Vector3(0.0420, 0.0480, 0.1050),
		"cloud_cover": 0.78,
		"cloud_soft": 0.48,
		"moon": 0.58,
		"stars": 0.10,
		"fog_col": Color(0.048, 0.062, 0.130),
		"fog_energy": 0.62,
		"fog_density": 0.000105,
		"fog_height": 0.0,
		"fog_height_density": 0.0,
		"ambient_col": Color(0.135, 0.175, 0.320),
		"ambient_energy": 0.42,
		"exposure": 0.90,
		"glow_intensity": 0.44,
		"glow_threshold": 1.22,
		"sat": 1.05,
		"contrast": 1.13,
		"rain": 0.82,
		"lens": 0.48,
		"flash_min": 8.0,
		"flash_max": 18.0,
	},
	"neon": {
		"zenith": Vector3(0.0065, 0.0085, 0.0320),
		"mid": Vector3(0.0220, 0.0200, 0.0680),
		"horizon": Vector3(0.082, 0.056, 0.148),
		"glow_a": Vector3(1.020, 0.250, 0.560),
		"glow_b": Vector3(0.120, 0.560, 0.880),
		"cloud_dark": Vector3(0.0075, 0.0075, 0.0220),
		"cloud_lit": Vector3(0.048, 0.038, 0.086),
		"cloud_cover": 0.70,
		"cloud_soft": 0.52,
		"moon": 0.54,
		"stars": 0.09,
		"fog_col": Color(0.058, 0.054, 0.126),
		"fog_energy": 0.64,
		"fog_density": 0.000095,
		"fog_height": 70.0,
		"fog_height_density": 0.0,
		"ambient_col": Color(0.20, 0.19, 0.36),
		"ambient_energy": 0.86,
		"exposure": 1.02,
		"glow_intensity": 0.46,
		"glow_threshold": 1.20,
		"sat": 1.07,
		"contrast": 1.14,
		"rain": 0.60,
		"lens": 0.45,
		"flash_min": 14.0,
		"flash_max": 28.0,
	},
	"deep": {
		"zenith": Vector3(0.0040, 0.0065, 0.0200),
		"mid": Vector3(0.0130, 0.0180, 0.0460),
		"horizon": Vector3(0.052, 0.042, 0.085),
		"glow_a": Vector3(0.680, 0.280, 0.140),
		"glow_b": Vector3(0.080, 0.340, 0.640),
		"cloud_dark": Vector3(0.0050, 0.0065, 0.0160),
		"cloud_lit": Vector3(0.028, 0.024, 0.044),
		"cloud_cover": 0.86,
		"cloud_soft": 0.40,
		"moon": 0.52,
		"stars": 0.05,
		"fog_col": Color(0.038, 0.046, 0.086),
		"fog_energy": 0.52,
		"fog_density": 0.000125,
		"fog_height": 60.0,
		"fog_height_density": 0.0,
		"ambient_col": Color(0.15, 0.18, 0.30),
		"ambient_energy": 0.68,
		"exposure": 0.92,
		"glow_intensity": 0.38,
		"glow_threshold": 1.35,
		"sat": 1.00,
		"contrast": 1.15,
		"rain": 0.38,
		"lens": 0.40,
		"flash_min": 15.0,
		"flash_max": 32.0,
	},
	"monsoon": {
		"zenith": Vector3(0.0055, 0.0085, 0.0240),
		"mid": Vector3(0.0180, 0.0240, 0.0540),
		"horizon": Vector3(0.068, 0.048, 0.092),
		"glow_a": Vector3(0.950, 0.380, 0.180),
		"glow_b": Vector3(0.110, 0.420, 0.720),
		"cloud_dark": Vector3(0.0065, 0.0080, 0.0180),
		"cloud_lit": Vector3(0.038, 0.034, 0.056),
		"cloud_cover": 0.90,
		"cloud_soft": 0.55,
		"moon": 0.42,
		"stars": 0.04,
		"fog_col": Color(0.048, 0.058, 0.102),
		"fog_energy": 0.60,
		"fog_density": 0.000145,
		"fog_height": 0.0,
		"fog_height_density": 0.0,
		"ambient_col": Color(0.17, 0.20, 0.33),
		"ambient_energy": 0.76,
		"exposure": 0.95,
		"glow_intensity": 0.40,
		"glow_threshold": 1.32,
		"sat": 1.02,
		"contrast": 1.12,
		"rain": 0.95,
		"lens": 0.56,
		"flash_min": 6.0,
		"flash_max": 14.0,
	},
}
var _ctx: Dictionary = {}
var _built := false

var _env: Environment
var _world_env: WorldEnvironment
var _sky_mat: ShaderMaterial
var _key: DirectionalLight3D
var _fill: DirectionalLight3D
var _bolt: DirectionalLight3D

var _world_root: Node3D
var _rain_near: GPUParticles3D
var _sw_rain_mmi: MultiMeshInstance3D
var _sw_rain_seeds: PackedFloat32Array
var _rain_mid: GPUParticles3D
var _splash: GPUParticles3D
var _veil_near: MeshInstance3D
var _veil_far: MeshInstance3D
var _veil_near_mat: ShaderMaterial
var _veil_far_mat: ShaderMaterial

var _lens_layer: CanvasLayer
var _lens_mat: ShaderMaterial
var _lens_enabled := true

var _probe: ReflectionProbe
var _probe_center := Vector3(0, 0, 0)
var _probe_refresh_at := -1.0
var _probe_always_until := -1.0

var _player: Node3D
var _cam: Camera3D
var _last_cam_pos := Vector3.ZERO
var _have_cam := false

var _mood := "storm"
var _pal_cur: Dictionary = {}
var _sky_cache: Dictionary = {}
var _pal_target: Dictionary = {}

var _rain := 0.0
var _rain_target := 0.82
var _rain_override := false
var _lens_scale := 1.0

var _splash_y := 0.0
var _splash_ok := false
var _splash_timer := 0.0

var _flash := 0.0
var _flash_t := -1.0
var _flash_pulses: Array = []
var _next_flash := 9.0
var _thunder_pending := -1.0     # 闪电后雷声延迟（秒），<0 表示无待播
var _rain_voice := 0             # 雨声循环声部 id

var _time := 0.0
var _rng := RandomNumberGenerator.new()

var _glows: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	set_process(true)


func setup(ctx: Dictionary) -> void:
	_ctx = ctx if ctx is Dictionary else {}
	if _built:
		_apply_ctx()
		return

	_build_environment()
	_build_lights()
	_build_weather()
	_build_splash()
	_build_lens()
	_build_probe()

	_pal_cur = MOODS["storm"].duplicate(true)
	_pal_target = MOODS["storm"].duplicate(true)
	_mood = "storm"
	_apply_ctx()
	_rain = _pal_cur["rain"]
	_rain_target = _rain
	_apply_palette_full()
	_apply_rain()
	_built = true
	_log("fx ready (env=%s, rain=%.2f)" % [str(_env != null), _rain])


func _apply_ctx() -> void:
	var p = _ctx.get("player")
	_player = null
	if p is Node3D:
		_player = p as Node3D
		var rig = p.get("rig")
		if rig is Node3D:
			_player = rig as Node3D
	var c = _ctx.get("cam")
	if c is Node3D:
		var inner = c.get("camera")
		if inner is Camera3D:
			_cam = inner as Camera3D
	if _probe != null and _probe.is_inside_tree() and _player != null:
		_probe_center = _player.global_position + Vector3(0.0, 12.0, 60.0)
		_probe.global_position = _probe_center
		_probe_refresh_at = _time + 1.2


# ------------------------------------------------------------------ public API

func set_rain(intensity: float) -> void:
	_rain_override = true
	_rain_target = clampf(intensity, 0.0, 1.0)


func set_night_mood(mood: String, instant := false) -> void:
	var key := mood if MOODS.has(mood) else "storm"
	_mood = key
	_pal_target = MOODS[key].duplicate(true)
	if instant:
		_pal_cur = _pal_target.duplicate(true)
		_apply_palette_full()
	if not _rain_override:
		_rain_target = float(_pal_target["rain"])
	_log("mood -> %s" % key)


func landing_weather() -> Dictionary:
	return {
		"palette": _pal_cur.duplicate(),
		"mood": _mood,
		"rain": _rain,
		"rain_target": _rain_target,
		"rain_override": _rain_override,
		"lens_scale": _lens_scale,
		"flash": _flash,
		"flash_time": _flash_t,
		"flash_pulses": _flash_pulses.duplicate(),
		"next_flash": _next_flash,
	}


func apply_landing_weather(weather: Dictionary) -> void:
	if weather.is_empty():
		return
	_mood = weather.mood
	_pal_cur = weather.palette
	_pal_target = MOODS[_mood].duplicate()
	_rain = weather.rain
	_rain_target = weather.rain_target
	_rain_override = weather.rain_override
	_lens_scale = weather.lens_scale
	_lens_enabled = _lens_scale > 0.001
	_flash = weather.flash
	_flash_t = weather.flash_time
	_flash_pulses = weather.flash_pulses
	_next_flash = weather.next_flash
	_update_camera(0.0)
	_update_palette(0.0)
	_apply_environment()
	_apply_rain()


func get_environment() -> Environment:
	return _env


func get_sky_material() -> ShaderMaterial:
	return _sky_mat


func get_reflection_probe() -> ReflectionProbe:
	return _probe


func get_weather_root() -> Node3D:
	return _world_root


func refresh_reflections(center := Vector3.INF) -> void:
	if _probe == null or not _probe.is_inside_tree():
		return
	if center != Vector3.INF:
		_probe_center = center
		_probe.global_position = center
	_probe_refresh_at = _time + 0.4


func set_lens_drops(value: float) -> void:
	_lens_scale = clampf(value, 0.0, 1.5)
	_lens_enabled = _lens_scale > 0.001
	if _lens_layer != null:
		_lens_layer.visible = true


func add_light_glow(pos: Vector3, col: Color, radius: float,
		strength := 1.0, flicker := 0.0) -> Node3D:
	if _world_root == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = GLOW_SHADER
	mat.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("flicker", flicker)
	mat.set_shader_parameter("seed", _rng.randf() * 100.0)
	var q := QuadMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	q.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "NeonGlow"
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_world_root.add_child(mi)
	mi.global_position = pos
	_glows.append(mi)
	return mi


func clear_light_glows() -> void:
	for g in _glows:
		if is_instance_valid(g):
			g.queue_free()
	_glows.clear()


func on_phase(_phase: String) -> void:
	if _probe != null and _probe.visible:
		var center = _player.global_position if _player != null else _probe_center
		refresh_reflections(center + Vector3(0.0, 12.0, 50.0))


func on_checkpoint(_phase: String) -> void:
	if _probe != null and _probe.visible:
		refresh_reflections()


# ------------------------------------------------------------------ build

static func mount_rooftop_environment(parent: Node3D) -> void:
	var weather := new()
	weather._pal_cur = MOODS["storm"].duplicate(true)
	weather._pal_target = weather._pal_cur.duplicate(true)
	weather._rain = float(weather._pal_cur["rain"])
	weather._build_environment()
	weather._build_lights()
	weather._apply_palette_full()
	for child in [weather._world_env, weather._key, weather._fill]:
		weather.remove_child(child)
		parent.add_child(child)
	weather.free()


func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var is_sw_sky := TurnNativeBridge.is_llvmpipe()
	var sky := Sky.new()
	sky.sky_material = ShaderMaterial.new()
	_sky_mat = sky.sky_material
	if is_sw_sky and TurnNativeBridge.inst() != null:
		var psh := Shader.new()
		psh.code = SKY_DOME_SHADER_CODE
		_sky_mat.shader = psh
		_using_baked_sky = true
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	else:
		_sky_mat.shader = SKY_SHADER
		_using_baked_sky = false
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.sky = sky

	if is_sw_sky:
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_env.ambient_light_color = Color(0.19, 0.24, 0.42)
		_env.ambient_light_sky_contribution = 0.0
		_env.ambient_light_energy = 0.85
		_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	else:
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_env.ambient_light_color = Color(0.135, 0.175, 0.320)
		_env.ambient_light_sky_contribution = 0.65
		_env.ambient_light_energy = 0.42
		_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	var is_sw_tm := TurnNativeBridge.is_llvmpipe()
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if is_sw_tm else Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.0 if is_sw_tm else 0.90
	_env.tonemap_white = 2.65

	_env.adjustment_enabled = not is_sw_tm
	_env.adjustment_brightness = 1.0
	_env.adjustment_contrast = 1.13
	_env.adjustment_saturation = 1.05

	var is_sw := TurnNativeBridge.is_llvmpipe()
	_env.glow_enabled = not is_sw
	_env.glow_intensity = 0.44
	_env.glow_strength = 0.84
	_env.glow_bloom = 0.03
	_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_env.glow_hdr_threshold = 1.22
	_env.glow_hdr_scale = 1.15
	_env.glow_normalized = false
	var levels := [0.0, 0.18, 0.38, 0.62, 0.76, 0.58, 0.34]
	for i in 7:
		_env.set_glow_level(i, levels[i])

	# Exponential distance haze only. NEVER enable volumetric_fog_enabled!
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_light_color = Color(0.048, 0.062, 0.130)
	_env.fog_light_energy = 0.62
	_env.fog_density = 0.000105
	_env.fog_height = 0.0
	_env.fog_height_density = 0.0
	_env.fog_sky_affect = 0.28
	_env.fog_aerial_perspective = 0.0 if is_sw else 0.42
	_env.volumetric_fog_enabled = false

	# Physically-based contact occlusion & wet-surface / curtain-wall reflections.
	# NEVER enable sdfgi_enabled (Mesa LLVM 15 crash)!
	_env.ssao_enabled = not is_sw
	_env.ssao_radius = 2.4
	_env.ssao_intensity = 2.65
	_env.ssao_power = 1.85
	_env.ssao_detail = 0.75
	_env.ssao_horizon = 0.04
	_env.ssao_sharpness = 0.92
	_env.ssao_light_affect = 0.25

	_env.ssr_enabled = not is_sw
	_env.ssr_max_steps = 16
	_env.ssr_fade_in = 0.15
	_env.ssr_fade_out = 2.0
	_env.ssr_depth_tolerance = 0.45

	_env.ssil_enabled = false
	_env.sdfgi_enabled = false

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = null if _using_baked_sky else _env
	add_child(_world_env)


func _build_lights() -> void:
	# Primary shadow-casting silver-sapphire moonlight angled at 3/4 front-flank
	# (-42 pitch, 145 yaw) so river-facing Upper City curtain walls, Bund arches,
	# and Lower City brutalist concrete bastions catch crisp PBR highlights & shadows.
	_key = DirectionalLight3D.new()
	_key.name = "MoonKey"
	_key.light_color = Color(0.68, 0.80, 1.0)
	_key.light_energy = 0.86
	_key.light_angular_distance = 0.65
	_key.rotation_degrees = Vector3(-42.0, 145.0, 0.0)
	_key.shadow_enabled = not TurnNativeBridge.is_llvmpipe()
	if TurnNativeBridge.is_llvmpipe():
		RenderingServer.directional_shadow_atlas_set_size(512, true)
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
		_key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		_key.directional_shadow_blend_splits = false
		_key.directional_shadow_max_distance = 50.0
	else:
		_key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_key.directional_shadow_blend_splits = true
		_key.directional_shadow_max_distance = 185.0
	_key.directional_shadow_split_1 = 0.24
	_key.shadow_bias = 0.085
	_key.shadow_normal_bias = 2.1
	_key.light_volumetric_fog_energy = 0.0
	add_child(_key)

	# Warm-magenta / amber urban rim fill from the opposite azimuth so shadow
	# flanks retain physical form and metallic edge sheen without flat emission.
	_fill = DirectionalLight3D.new()
	_fill.name = "CityBounce"
	_fill.light_color = Color(0.32, 0.44, 0.78)
	_fill.light_energy = 0.16
	_fill.light_angular_distance = 2.0
	_fill.rotation_degrees = Vector3(-26.0, -40.0, 0.0)
	_fill.shadow_enabled = false
	_fill.light_volumetric_fog_energy = 0.0
	if TurnNativeBridge.is_llvmpipe():
		_fill.visible = false
	add_child(_fill)

	_bolt = DirectionalLight3D.new()
	_bolt.name = "LightningBolt"
	_bolt.light_color = Color(0.72, 0.84, 1.0)
	_bolt.light_energy = 0.0
	_bolt.light_angular_distance = 3.0
	_bolt.rotation_degrees = Vector3(-58.0, 132.0, 0.0)
	_bolt.shadow_enabled = false
	_bolt.light_volumetric_fog_energy = 0.0
	_bolt.visible = false
	add_child(_bolt)


func _build_weather() -> void:
	_world_root = Node3D.new()
	_world_root.name = "WeatherWorld"
	_world_root.top_level = true
	_world_root.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_world_root)

	var near_mat := ShaderMaterial.new()
	near_mat.shader = RAIN_SHADER
	near_mat.set_shader_parameter("tint", Vector3(0.68, 0.78, 0.96))
	var is_sw_w := TurnNativeBridge.is_llvmpipe()
	near_mat.set_shader_parameter("alpha", 0.36 if is_sw_w else 0.30)
	near_mat.set_shader_parameter("brightness", 0.90 if is_sw_w else 0.85)
	near_mat.set_shader_parameter("near_fade", 1.0)
	if is_sw_w:
		_rain_near = null
		_build_sw_rain_mmi(near_mat)
		if _using_baked_sky:
			var dome_mesh := SphereMesh.new()
			dome_mesh.radius = 16500.0
			dome_mesh.height = 33000.0
			dome_mesh.radial_segments = 24
			dome_mesh.rings = 12
			_sw_sky_dome = MeshInstance3D.new()
			_sw_sky_dome.name = "SkyDomeSW"
			_sw_sky_dome.mesh = dome_mesh
			_sw_sky_dome.material_override = _sky_mat
			_sw_sky_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_sw_sky_dome.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			_world_root.add_child(_sw_sky_dome)
	else:
		_rain_near = _make_rain("RainNear", 1400, 1.05, 40,
			Vector3(0.30, -1.0, 0.14), 39.0, Vector2(0.011, 0.54), near_mat,
			Vector3(64.0, 64.0, 64.0), 40)

	var mid_mat := ShaderMaterial.new()
	mid_mat.shader = RAIN_SHADER
	mid_mat.set_shader_parameter("tint", Vector3(0.60, 0.72, 0.92))
	mid_mat.set_shader_parameter("alpha", 0.15)
	mid_mat.set_shader_parameter("brightness", 0.65)
	mid_mat.set_shader_parameter("near_fade", 1.0)
	mid_mat.set_shader_parameter("near_begin", 10.0)
	mid_mat.set_shader_parameter("near_end", 42.0)
	_rain_mid = null if is_sw_w else _make_rain("RainMid", 600, 1.7, 100,
		Vector3(0.30, -1.0, 0.14), 35.0, Vector2(0.020, 0.80), mid_mat,
		Vector3(160.0, 140.0, 160.0), 25)

	_veil_near_mat = ShaderMaterial.new()
	_veil_near_mat.shader = VEIL_SHADER
	_veil_near_mat.set_shader_parameter("tint", Vector3(0.60, 0.70, 0.94))
	_veil_near_mat.set_shader_parameter("alpha", 0.05)
	_veil_near_mat.set_shader_parameter("lines", 150.0)
	_veil_near_mat.set_shader_parameter("scroll_speed", 2.8)
	_veil_near_mat.set_shader_parameter("seed", 1.0)
	_veil_near = null if is_sw_w else _make_veil("RainVeilNear", 62.0, 140.0, _veil_near_mat)
	_veil_far = null


func _make_rain(name: String, amount: int, lifetime: float, half_extent: float,
		wind: Vector3, speed: float, quad_size: Vector2, mat: ShaderMaterial,
		aabb_ext: Vector3, fps: int) -> GPUParticles3D:
	var quad := QuadMesh.new()
	quad.size = quad_size
	quad.material = mat
	var p := GPUParticles3D.new()
	p.name = name
	p.amount = amount
	p.lifetime = lifetime
	p.preprocess = minf(lifetime, 1.2)
	p.fixed_fps = fps
	p.local_coords = false
	p.explosiveness = 0.0
	p.randomness = 0.7
	p.amount_ratio = 0.0
	p.visibility_aabb = AABB(-aabb_ext, aabb_ext * 2.0)
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(half_extent, half_extent * 0.62, half_extent)
	pm.direction = wind.normalized()
	pm.spread = 1.6
	pm.initial_velocity_min = speed * 0.86
	pm.initial_velocity_max = speed * 1.16
	pm.gravity = Vector3(0.0, -7.0, 0.0)
	pm.lifetime_randomness = 0.35
	pm.scale_min = 0.65
	pm.scale_max = 1.45
	pm.particle_flag_align_y = true
	pm.color = Color(1, 1, 1, 1)
	pm.color_ramp = _alpha_ramp(0.0, 0.9, 0.0)
	p.process_material = pm
	_world_root.add_child(p)
	p.emitting = false
	return p


func _make_veil(name: String, radius: float, height: float, mat: ShaderMaterial) -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 32
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = mat
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = cyl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visible = false
	_world_root.add_child(mi)
	return mi


func _build_splash() -> void:
	if TurnNativeBridge.is_llvmpipe():
		return
	var mat := ShaderMaterial.new()
	mat.shader = SPLASH_SHADER
	mat.set_shader_parameter("tint", Vector3(0.64, 0.74, 0.94))
	mat.set_shader_parameter("alpha", 0.30)
	mat.set_shader_parameter("brightness", 1.0)
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.34, 0.34)
	plane.material = mat

	_splash = GPUParticles3D.new()
	_splash.name = "RainSplash"
	_splash.amount = 160
	_splash.lifetime = 0.55
	_splash.preprocess = 0.5
	_splash.fixed_fps = 30
	_splash.local_coords = false
	_splash.randomness = 0.9
	_splash.amount_ratio = 0.0
	_splash.visibility_aabb = AABB(Vector3(-30, -4, -30), Vector3(60, 12, 60))
	_splash.draw_pass_1 = plane
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_splash.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(15.0, 0.01, 15.0)
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 38.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3(0.0, -8.0, 0.0)
	pm.scale_min = 0.35
	pm.scale_max = 0.7
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(1.0, 1.0))
	var tex := CurveTexture.new()
	tex.curve = curve
	pm.scale_curve = tex
	pm.color = Color(1, 1, 1, 1)
	pm.color_ramp = _alpha_ramp(0.0, 0.85, 0.0)
	_splash.process_material = pm
	_world_root.add_child(_splash)
	_splash.emitting = false


func _build_lens() -> void:
	if TurnNativeBridge.is_llvmpipe():
		return
	_lens_layer = CanvasLayer.new()
	_lens_layer.name = "FxPostLayer"
	_lens_layer.layer = 1
	add_child(_lens_layer)
	var rect := ColorRect.new()
	rect.name = "LensDrops"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color(1, 1, 1, 1)
	_lens_mat = ShaderMaterial.new()
	_lens_mat.shader = LENS_SHADER
	_lens_mat.set_shader_parameter("strength", 0.0)
	_lens_mat.set_shader_parameter("post_strength", 0.85)
	_lens_mat.set_shader_parameter("ca_strength", 0.0012)
	_lens_mat.set_shader_parameter("grain_strength", 0.008)
	_lens_mat.set_shader_parameter("scatter_strength", 0.045)
	_lens_mat.set_shader_parameter("scatter_lod", 2.4)
	_lens_mat.set_shader_parameter("highlight_desat", 0.24)
	_lens_mat.set_shader_parameter("shadow_tint", Vector3(0.012, 0.022, 0.046))
	_lens_mat.set_shader_parameter("highlight_tint", Vector3(0.035, 0.012, -0.004))
	rect.material = _lens_mat
	_lens_layer.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lens_layer.visible = true


func _build_probe() -> void:
	if RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe"):
		return
	_probe = ReflectionProbe.new()
	_probe.name = "WetCityProbe"
	_probe.size = Vector3(520.0, 260.0, 520.0)
	_probe.box_projection = true
	_probe.interior = false
	_probe.blend_distance = 10.0
	_probe.max_distance = 2200.0
	_probe.enable_shadows = false
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_probe.cull_mask = 0xFFFFF
	_probe.visible = false
	add_child(_probe)


func _alpha_ramp(a0: float, a1: float, a2: float) -> GradientTexture1D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, a0))
	g.set_color(1, Color(1, 1, 1, a2))
	g.add_point(0.25, Color(1, 1, 1, a1))
	var tex := GradientTexture1D.new()
	tex.gradient = g
	return tex


# ------------------------------------------------------------------ frame update

func _process(delta: float) -> void:
	if not _built:
		return
	_time += delta

	_update_camera(delta)
	_update_palette(delta)
	_update_lightning(delta)
	_update_rain(delta)
	_update_splash(delta)
	_update_probe(delta)
	_apply_environment()


func _update_camera(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		cam = _cam
	if cam != null and is_instance_valid(cam):
		_cam = cam
		var jumped := _have_cam and _last_cam_pos.distance_to(cam.global_position) > 80.0
		_last_cam_pos = cam.global_position
		_have_cam = true
		if _world_root != null:
			if _rain_near != null:
				_rain_near.global_position = cam.global_position
			if _sw_rain_mmi != null:
				_sw_rain_mmi.global_position = cam.global_position
			if _sw_sky_dome != null:
				_sw_sky_dome.global_position = cam.global_position
			if _rain_mid != null:
				_rain_mid.global_position = cam.global_position
			if _veil_near != null:
				_veil_near.global_position = cam.global_position + Vector3(0.0, 18.0, 0.0)
			if _veil_far != null:
				_veil_far.global_position = cam.global_position + Vector3(0.0, 30.0, 0.0)
			if jumped:
				_restart_weather()
	elif _player != null and _world_root != null:
		if _rain_near != null:
			_rain_near.global_position = _player.global_position
		if _rain_mid != null:
			_rain_mid.global_position = _player.global_position
		if _veil_near != null:
			_veil_near.global_position = _player.global_position + Vector3(0.0, 18.0, 0.0)
		if _veil_far != null:
			_veil_far.global_position = _player.global_position + Vector3(0.0, 30.0, 0.0)


func _restart_weather() -> void:
	if _rain_near != null and _rain > 0.02:
		_rain_near.restart(true)
	if _rain_mid != null and _rain > 0.02:
		_rain_mid.restart(true)
	if _splash != null:
		_splash.restart(true)


func _update_palette(delta: float) -> void:
	if _pal_cur.is_empty():
		return
	var k := clampf(delta * 0.9, 0.0, 1.0)
	for key in _pal_target.keys():
		var target = _pal_target[key]
		var cur = _pal_cur.get(key, target)
		match typeof(target):
			TYPE_INT, TYPE_FLOAT:
				cur = lerpf(float(cur), float(target), k)
			TYPE_COLOR:
				cur = (cur as Color).lerp(target as Color, k)
			TYPE_VECTOR3:
				cur = (cur as Vector3).lerp(target as Vector3, k)
			_:
				cur = target
		_pal_cur[key] = cur
	if _sky_mat != null:
		if _using_baked_sky:
			if _baked_sky_mood != _mood:
				_rebake_sky_pano()
			if _flash > 0.01 or float(_sky_cache.get("flash", 0.0)) > 0.01:
				_set_sky_param_dirty("flash", _flash)
		else:
			_set_sky_param_dirty("zenith_col", _pal_cur["zenith"])
			_set_sky_param_dirty("mid_col", _pal_cur["mid"])
			_set_sky_param_dirty("horizon_col", _pal_cur["horizon"])
			_set_sky_param_dirty("city_glow", _pal_cur["glow_a"])
			_set_sky_param_dirty("city_glow_2", _pal_cur["glow_b"])
			_set_sky_param_dirty("cloud_dark", _pal_cur["cloud_dark"])
			_set_sky_param_dirty("cloud_lit", _pal_cur["cloud_lit"])
			_set_sky_param_dirty("cloud_cover", float(_pal_cur["cloud_cover"]) + _rain * 0.04)
			_set_sky_param_dirty("cloud_soft", _pal_cur["cloud_soft"])
			_set_sky_param_dirty("moon_energy", _pal_cur["moon"])
			_set_sky_param_dirty("stars", _pal_cur["stars"])
			_set_sky_param_dirty("smog", 0.48 + 0.24 * _rain)
			_set_sky_param_dirty("rain_haze", 0.30 + 0.55 * _rain)
			_set_sky_param_dirty("flash", _flash)
	if _key != null:
		_key.light_color = Color(0.74, 0.85, 1.0).lerp(Color(0.82, 0.80, 1.0), _flash)
		_key.light_energy = (1.12 if _using_baked_sky else 1.85) + _flash * (0.95 if _using_baked_sky else 0.70)
	if _bolt != null:
		var show_bolt := (_flash > 0.01) and not _using_baked_sky
		if _bolt.visible != show_bolt:
			_bolt.visible = show_bolt
		if show_bolt:
			_bolt.light_energy = _flash * 2.2
	if _fill != null and not _using_baked_sky:
		_fill.light_energy = 0.48 + 0.08 * _rain


func _apply_environment() -> void:
	if _using_baked_sky or _env == null or _pal_cur.is_empty():
		return
	var p := _pal_cur
	_env.tonemap_exposure = float(p["exposure"])
	_env.fog_light_color = p["fog_col"] as Color
	_env.fog_light_energy = float(p["fog_energy"])
	_env.fog_density = float(p["fog_density"]) * (0.82 + 0.60 * _rain)
	_env.fog_height = 0.0
	_env.fog_height_density = 0.0
	var amb_c := p["ambient_col"] as Color
	if _using_baked_sky:
		amb_c = amb_c.lerp(Color(0.24, 0.33, 0.58), 0.35)
	_env.ambient_light_color = amb_c
	_env.ambient_light_energy = (float(p["ambient_energy"]) * (0.78 if _using_baked_sky else 1.0)) * (1.0 + 0.5 * _flash)
	_env.glow_intensity = float(p["glow_intensity"]) * (1.0 + 0.10 * _rain)
	_env.glow_hdr_threshold = float(p["glow_threshold"])
	_env.adjustment_saturation = float(p["sat"])
	_env.adjustment_contrast = float(p["contrast"])


func _apply_palette_full() -> void:
	if _pal_cur.is_empty():
		return
	_update_palette(1.0)
	_apply_environment()


func _apply_rain() -> void:
	var r := clampf(_rain, 0.0, 1.0)
	var near_on := r > 0.015
	if _rain_near != null:
		_rain_near.emitting = near_on
		_rain_near.amount_ratio = clampf(0.12 + 0.88 * r, 0.0, 1.0)
	if _sw_rain_mmi != null:
		_sw_rain_mmi.visible = near_on
		_step_sw_rain(r)
	if _rain_mid != null:
		_rain_mid.emitting = near_on
		_rain_mid.amount_ratio = clampf(0.10 + 0.90 * r, 0.0, 1.0)
	if _veil_near != null:
		_veil_near.visible = r > 0.05
		_veil_near_mat.set_shader_parameter("alpha", 0.012 + 0.045 * r)
	if _veil_far != null:
		_veil_far.visible = r > 0.05
		_veil_far_mat.set_shader_parameter("alpha", 0.010 + 0.030 * r)
	if _splash != null:
		_splash.emitting = r > 0.04
		_splash.amount_ratio = clampf(0.15 + 0.85 * r, 0.0, 1.0)
	if _lens_mat != null:
		var s := 0.28 * r * _lens_scale if _lens_enabled else 0.0
		_lens_mat.set_shader_parameter("strength", s)
		if _lens_layer != null:
			_lens_layer.visible = true
	# 雨声：随雨量连续变化的环境底噪（global，不受距离听阈剔除）
	if Snd == null:
		return
	if r > 0.02:
		if _rain_voice == 0 or not Snd.is_playing(_rain_voice):
			_rain_voice = Snd.loop_on("rain", self, {"global": true, "gain": 0.0, "prio": 1})
		Snd.set_gain(_rain_voice, 0.35 + 0.65 * r)
	elif _rain_voice != 0:
		Snd.stop(_rain_voice)
		_rain_voice = 0


func _update_rain(delta: float) -> void:
	_rain = move_toward(_rain, _rain_target, delta * 0.42)
	_apply_rain()


func _update_splash(delta: float) -> void:
	if _splash == null:
		return
	_splash_timer -= delta
	if _splash_timer <= 0.0:
		_splash_timer = 0.22
		_anchor_splash()
	if _splash_ok:
		var anchor = _player.global_position if _player != null else _last_cam_pos
		_splash.global_position = Vector3(anchor.x, _splash_y, anchor.z)
		_splash.emitting = _rain > 0.04
	else:
		_splash.emitting = false


func _anchor_splash() -> void:
	var anchor := Vector3.ZERO
	if _player != null:
		anchor = _player.global_position
	elif _have_cam:
		anchor = _last_cam_pos
	else:
		return
	var space := get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(
			anchor + Vector3(0.0, 25.0, 0.0),
			anchor + Vector3(0.0, -160.0, 0.0))
		q.collide_with_areas = false
		q.collide_with_bodies = true
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			_splash_y = float(hit["position"].y) + 0.04
			_splash_ok = true
			return
	if _player != null:
		_splash_y = _player.global_position.y + 0.04
		_splash_ok = true
	elif _have_cam:
		_splash_y = _last_cam_pos.y - 30.0
		_splash_ok = true
	else:
		_splash_ok = false


func _update_lightning(delta: float) -> void:
	# 雷声比闪电晚一点到：真实雷暴里先见光后闻声
	if _thunder_pending >= 0.0:
		_thunder_pending -= delta
		if _thunder_pending <= 0.0:
			_thunder_pending = -1.0
			Snd.play_2d("thunder", {"gain": 0.9, "prio": 3})
	_next_flash -= delta
	if _next_flash <= 0.0 and _flash_t < 0.0:
		_start_flash()
	if _flash_t >= 0.0:
		_flash_t += delta
		var e := 0.0
		for pulse in _flash_pulses:
			var dt: float = _flash_t - float(pulse[0])
			if dt < -0.25 or dt > 0.8:
				continue
			var w: float = float(pulse[1])
			e += float(pulse[2]) * exp(-(dt * dt) / (w * w))
		_flash = clampf(e, 0.0, 1.0)
		if _flash_t > 1.1:
			_flash_t = -1.0
			_flash = 0.0
			var fmin := float(_pal_target.get("flash_min", 8.0))
			var fmax := float(_pal_target.get("flash_max", 18.0))
			_next_flash = _rng.randf_range(fmin, fmax)
	else:
		_flash = maxf(0.0, _flash - delta * 6.0)


func _start_flash() -> void:
	_flash_t = 0.0
	_thunder_pending = _rng.randf_range(0.40, 1.60)
	_flash_pulses = [
		[0.0, 0.045, 0.9],
		[_rng.randf_range(0.09, 0.16), 0.030, _rng.randf_range(0.35, 0.7)],
		[_rng.randf_range(0.24, 0.36), 0.055, _rng.randf_range(0.5, 0.95)],
	]


func _update_probe(_delta: float) -> void:
	if _probe != null and _probe.update_mode != ReflectionProbe.UPDATE_ONCE:
		_probe.update_mode = ReflectionProbe.UPDATE_ONCE


func _log(msg: String) -> void:
	print("[rooftop-fx] ", msg)


func _set_sky_param_dirty(key: String, val: Variant) -> void:
	if _sky_cache.has(key):
		var old_v: Variant = _sky_cache[key]
		if typeof(val) == TYPE_FLOAT and absf(float(val) - float(old_v)) < 0.002:
			return
		if typeof(val) == TYPE_COLOR:
			var c1: Color = val
			var c0: Color = old_v
			if absf(c1.r - c0.r) + absf(c1.g - c0.g) + absf(c1.b - c0.b) < 0.003:
				return
	_sky_cache[key] = val
	_sky_mat.set_shader_parameter(key, val)

func _rebake_sky_pano() -> void:
	var tn := TurnNativeBridge.inst()
	if tn == null or _sky_mat == null or _pal_cur.is_empty():
		return
	_baked_sky_mood = _mood
	var z: Vector3 = _pal_cur["zenith"]
	var m: Vector3 = _pal_cur["mid"]
	var h: Vector3 = _pal_cur["horizon"]
	var ga: Vector3 = _pal_cur["glow_a"]
	var gb: Vector3 = _pal_cur["glow_b"]
	var cd: Vector3 = _pal_cur["cloud_dark"]
	var cl: Vector3 = _pal_cur["cloud_lit"]
	var r := float(_pal_cur.get("rain", 0.82))
	var params := PackedFloat32Array([
		z.x, z.y, z.z,
		m.x, m.y, m.z,
		h.x, h.y, h.z,
		ga.x, ga.y, ga.z,
		gb.x, gb.y, gb.z,
		cd.x, cd.y, cd.z,
		cl.x, cl.y, cl.z,
		float(_pal_cur["cloud_cover"]) + r * 0.04,
		float(_pal_cur["moon"]),
		0.34, 0.46, -0.82,
		float(_pal_cur["stars"]),
		0.48 + 0.24 * r,
		0.30 + 0.55 * r,
		2.15,
	])
	var bytes: PackedByteArray = tn.bake_rooftop_sky_pano(512, 256, params)
	if bytes.size() == 512 * 256 * 12:
		var img := Image.create_from_data(512, 256, false, Image.FORMAT_RGBF, bytes)
		var tex := ImageTexture.create_from_image(img)
		_sky_mat.set_shader_parameter("sky_pano", tex)

func _build_sw_rain_mmi(mat: ShaderMaterial) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.62)
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = 96
	mm.mesh = quad
	_sw_rain_seeds.resize(96 * 4)
	var tilt := Basis(Vector3(0.0, 0.0, 1.0), 0.28)
	var buf := PackedFloat32Array()
	buf.resize(96 * 16)
	for i in 96:
		var rx := _rng.randf_range(-26.0, 26.0)
		var ry := _rng.randf_range(-18.0, 22.0)
		var rz := _rng.randf_range(-26.0, 26.0)
		var sp := _rng.randf_range(34.0, 44.0)
		_sw_rain_seeds[i * 4 + 0] = rx
		_sw_rain_seeds[i * 4 + 1] = ry
		_sw_rain_seeds[i * 4 + 2] = rz
		_sw_rain_seeds[i * 4 + 3] = sp
		var o := i * 16
		buf[o + 0] = tilt.x.x; buf[o + 1] = tilt.y.x; buf[o + 2] = tilt.z.x; buf[o + 3] = rx
		buf[o + 4] = tilt.x.y; buf[o + 5] = tilt.y.y; buf[o + 6] = tilt.z.y; buf[o + 7] = ry
		buf[o + 8] = tilt.x.z; buf[o + 9] = tilt.y.z; buf[o + 10] = tilt.z.z; buf[o + 11] = rz
		buf[o + 12] = 1.0; buf[o + 13] = 1.0; buf[o + 14] = 1.0; buf[o + 15] = 0.78
	mm.buffer = buf
	_sw_rain_mmi = MultiMeshInstance3D.new()
	_sw_rain_mmi.name = "RainNearSW"
	_sw_rain_mmi.multimesh = mm
	_sw_rain_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sw_rain_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_world_root.add_child(_sw_rain_mmi)

func _step_sw_rain(r: float) -> void:
	if _sw_rain_mmi == null or _sw_rain_mmi.multimesh == null:
		return
	var cnt := int(clampf(24.0 + 72.0 * r, 0.0, 96.0))
	_sw_rain_mmi.multimesh.visible_instance_count = cnt
	var buf: PackedFloat32Array = _sw_rain_mmi.multimesh.buffer
	if buf.size() < 96 * 16:
		return
	var t := _time
	for i in cnt:
		var rx := _sw_rain_seeds[i * 4 + 0]
		var ry0 := _sw_rain_seeds[i * 4 + 1]
		var rz := _sw_rain_seeds[i * 4 + 2]
		var sp := _sw_rain_seeds[i * 4 + 3]
		var fall := fmod(t * sp - ry0 + 22.0, 40.0)
		var o := i * 16
		buf[o + 3] = rx + fall * 0.28
		buf[o + 7] = 22.0 - fall
		buf[o + 11] = rz + fall * 0.12
	_sw_rain_mmi.multimesh.buffer = buf
