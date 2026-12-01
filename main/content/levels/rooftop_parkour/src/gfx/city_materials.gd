class_name RooftopCityMaterials
extends RefCounted
## Procedural texture generator and cached ShaderMaterial factory for the
## `rooftop_parkour` cyberpunk rainy-night level.
##
## Guarantees:
##  - Zero flat/solid materials: every material pairs procedural ImageTextures
##    (Albedo + Tangent-Space Normal + Roughness/Noise, mipmapped) with custom
##    `.gdshader` shaders.
##  - Dual-pipeline compatibility: Godot 4.7.2 `gl_compatibility` & `forward_plus`.
##  - Built-in texture & material caching for MultiMesh / StaticBatch batching.

const SHADER_DIR := "res://content/levels/rooftop_parkour/gfx/"

const SHADER_BUILDING_FACADE := SHADER_DIR + "cyber_building_facade.gdshader"
const SHADER_WET_ROOFTOP := SHADER_DIR + "wet_rooftop.gdshader"
const SHADER_NEON_FLOW := SHADER_DIR + "neon_flow.gdshader"
const SHADER_RAIN_GLASS := SHADER_DIR + "rain_glass_door.gdshader"
const SHADER_CYBER_RIVER := SHADER_DIR + "cyber_river.gdshader"
const SHADER_VOLUMETRIC_CLOUD := SHADER_DIR + "volumetric_cloud.gdshader"
const SHADER_RAIN_STREAKS := SHADER_DIR + "rain_streaks.gdshader"

static var _shader_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}


# ============================================================================
# Public Cache Management
# ============================================================================

static func clear_cache() -> void:
	_mat_cache.clear()
	_tex_cache.clear()
	_shader_cache.clear()


static func get_cache_stats() -> Dictionary:
	return {
		"shaders": _shader_cache.size(),
		"textures": _tex_cache.size(),
		"materials": _mat_cache.size(),
	}


static func prewarm_all() -> void:
	get_downtown_facade()
	get_uptown_facade()
	get_wet_concrete()
	get_parking_deck()
	get_solar_panel()
	get_skybridge_metal()
	get_neon_strip()
	get_police_strobe()
	get_rain_glass()
	get_river_water()
	get_volumetric_cloud()
	get_rain_streaks()
	get_interior_wall()
	get_interior_floor()


# ============================================================================
# Public Material Factory Methods (Cached for MultiMesh / StaticBatch)
# ============================================================================

static func get_downtown_facade(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "downtown_facade:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_facade_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_BUILDING_FACADE)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("uptown_factor", 0.0)
	mat.set_shader_parameter("use_world_triplanar", true)
	mat.set_shader_parameter("world_uv_scale", 0.125)
	mat.set_shader_parameter("downtown_tint", Color(0.30, 0.34, 0.40))
	mat.set_shader_parameter("frame_color", Color(0.07, 0.085, 0.11))
	mat.set_shader_parameter("window_grid", Vector2(3.0, 2.0))
	mat.set_shader_parameter("window_border", Vector2(0.15, 0.19))
	mat.set_shader_parameter("window_lit_ratio", 0.38)
	mat.set_shader_parameter("parallax_depth", 0.55)
	mat.set_shader_parameter("emission_strength", 2.2)
	mat.set_shader_parameter("neon_band_strength", 0.45)
	mat.set_shader_parameter("neon_band_color", Color(0.14, 0.72, 0.88))
	mat.set_shader_parameter("wetness", 0.78)
	mat.set_shader_parameter("rain_streak_intensity", 0.62)
	mat.set_shader_parameter("normal_depth", 1.1)
	mat.set_shader_parameter("building_seed", float(abs(variant_key.hash()) % 997) * 0.13)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_uptown_facade(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "uptown_facade:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_facade_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_BUILDING_FACADE)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("uptown_factor", 1.0)
	mat.set_shader_parameter("use_world_triplanar", true)
	mat.set_shader_parameter("world_uv_scale", 0.125)
	mat.set_shader_parameter("uptown_tint", Color(0.14, 0.21, 0.32))
	mat.set_shader_parameter("frame_color", Color(0.05, 0.08, 0.13))
	mat.set_shader_parameter("window_grid", Vector2(4.0, 2.5))
	mat.set_shader_parameter("window_border", Vector2(0.10, 0.13))
	mat.set_shader_parameter("window_lit_ratio", 0.68)
	mat.set_shader_parameter("parallax_depth", 0.65)
	mat.set_shader_parameter("emission_strength", 3.6)
	mat.set_shader_parameter("neon_band_strength", 2.4)
	mat.set_shader_parameter("neon_band_color", Color(0.14, 0.92, 1.0))
	mat.set_shader_parameter("neon_band_spacing", 10.0)
	mat.set_shader_parameter("wetness", 0.65)
	mat.set_shader_parameter("rain_streak_intensity", 0.42)
	mat.set_shader_parameter("normal_depth", 0.9)
	mat.set_shader_parameter("building_seed", float(abs(variant_key.hash()) % 997) * 0.19)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_wet_concrete(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "wet_concrete:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_concrete_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.76, 0.80, 0.86))
	mat.set_shader_parameter("use_world_uv", true)
	mat.set_shader_parameter("world_uv_scale", 0.25)
	mat.set_shader_parameter("metallic_base", 0.05)
	mat.set_shader_parameter("roughness_dry", 0.72)
	mat.set_shader_parameter("roughness_wet", 0.06)
	mat.set_shader_parameter("wetness", 0.85)
	mat.set_shader_parameter("puddle_amount", 0.56)
	mat.set_shader_parameter("puddle_scale", 0.13)
	mat.set_shader_parameter("ripple_density", 2.4)
	mat.set_shader_parameter("ripple_speed", 1.15)
	mat.set_shader_parameter("ripple_strength", 0.48)
	mat.set_shader_parameter("neon_reflect_color_a", Color(0.12, 0.85, 1.0))
	mat.set_shader_parameter("neon_reflect_color_b", Color(1.0, 0.18, 0.62))
	mat.set_shader_parameter("neon_reflect_intensity", 0.58)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_parking_deck(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "parking_deck:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_parking_deck_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.88, 0.90, 0.94))
	mat.set_shader_parameter("use_world_uv", true)
	mat.set_shader_parameter("world_uv_scale", 0.16)
	mat.set_shader_parameter("metallic_base", 0.04)
	mat.set_shader_parameter("roughness_dry", 0.78)
	mat.set_shader_parameter("roughness_wet", 0.05)
	mat.set_shader_parameter("wetness", 0.88)
	mat.set_shader_parameter("puddle_amount", 0.64)
	mat.set_shader_parameter("puddle_scale", 0.11)
	mat.set_shader_parameter("ripple_density", 2.6)
	mat.set_shader_parameter("ripple_speed", 1.2)
	mat.set_shader_parameter("ripple_strength", 0.52)
	mat.set_shader_parameter("neon_reflect_color_a", Color(0.16, 0.88, 1.0))
	mat.set_shader_parameter("neon_reflect_color_b", Color(1.0, 0.42, 0.18))
	mat.set_shader_parameter("neon_reflect_intensity", 0.65)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_solar_panel(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "solar_panel:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_solar_panel_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.92, 0.96, 1.0))
	mat.set_shader_parameter("use_world_uv", false)
	mat.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
	mat.set_shader_parameter("metallic_base", 0.36)
	mat.set_shader_parameter("roughness_dry", 0.22)
	mat.set_shader_parameter("roughness_wet", 0.04)
	mat.set_shader_parameter("wetness", 0.72)
	mat.set_shader_parameter("puddle_amount", 0.25)
	mat.set_shader_parameter("ripple_density", 3.5)
	mat.set_shader_parameter("ripple_strength", 0.28)
	mat.set_shader_parameter("neon_reflect_color_a", Color(0.18, 0.86, 1.0))
	mat.set_shader_parameter("neon_reflect_color_b", Color(0.75, 0.22, 1.0))
	mat.set_shader_parameter("neon_reflect_intensity", 0.48)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_skybridge_metal(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "skybridge_metal:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_steel_plate_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.72, 0.78, 0.85))
	mat.set_shader_parameter("use_world_uv", true)
	mat.set_shader_parameter("world_uv_scale", 0.5)
	mat.set_shader_parameter("metallic_base", 0.82)
	mat.set_shader_parameter("roughness_dry", 0.42)
	mat.set_shader_parameter("roughness_wet", 0.08)
	mat.set_shader_parameter("normal_depth", 1.25)
	mat.set_shader_parameter("wetness", 0.80)
	mat.set_shader_parameter("puddle_amount", 0.35)
	mat.set_shader_parameter("ripple_density", 3.0)
	mat.set_shader_parameter("ripple_strength", 0.34)
	mat.set_shader_parameter("neon_reflect_color_a", Color(0.12, 0.90, 1.0))
	mat.set_shader_parameter("neon_reflect_color_b", Color(1.0, 0.20, 0.60))
	mat.set_shader_parameter("neon_reflect_intensity", 0.52)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_neon_strip(
	color: Color = Color(0.12, 0.90, 1.0),
	energy: float = 4.2,
	mode: String = "flow",
	variant_key: String = "",
	overrides: Dictionary = {}
) -> ShaderMaterial:
	var cache_id := variant_key if not variant_key.is_empty() else "%s_%.2f_%.2f_%.2f_%.1f" % [
		mode, color.r, color.g, color.b, energy
	]
	var key := "neon_strip:" + cache_id
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_neon_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_NEON_FLOW)
	mat.set_shader_parameter("pattern_tex", tex_set["pattern"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("primary_color", color)
	mat.set_shader_parameter("secondary_color", color.lerp(Color(1.0, 0.22, 0.65), 0.35))
	mat.set_shader_parameter("emission_energy", energy)
	mat.set_shader_parameter("core_hotness", 0.35)
	mat.set_shader_parameter("flicker_seed", float(abs(cache_id.hash()) % 997) * 0.07)

	match mode:
		"static":
			mat.set_shader_parameter("flow_intensity", 0.0)
			mat.set_shader_parameter("glitch_amount", 0.04)
			mat.set_shader_parameter("hue_shift_amount", 0.0)
			mat.set_shader_parameter("strobe_mode", 0.0)
		"glitch":
			mat.set_shader_parameter("flow_intensity", 0.45)
			mat.set_shader_parameter("flow_speed", 2.2)
			mat.set_shader_parameter("glitch_amount", 0.68)
			mat.set_shader_parameter("glitch_speed", 14.0)
			mat.set_shader_parameter("strobe_mode", 0.0)
		"rainbow":
			mat.set_shader_parameter("flow_intensity", 0.55)
			mat.set_shader_parameter("flow_speed", 1.4)
			mat.set_shader_parameter("glitch_amount", 0.08)
			mat.set_shader_parameter("hue_shift_speed", 0.9)
			mat.set_shader_parameter("hue_shift_amount", 0.85)
			mat.set_shader_parameter("strobe_mode", 0.0)
		"police":
			mat.set_shader_parameter("primary_color", Color(1.0, 0.08, 0.14))
			mat.set_shader_parameter("secondary_color", Color(0.08, 0.42, 1.0))
			mat.set_shader_parameter("emission_energy", max(energy, 5.5))
			mat.set_shader_parameter("strobe_mode", 1.0)
			mat.set_shader_parameter("strobe_speed", 8.5)
			mat.set_shader_parameter("glitch_amount", 0.0)
		_:
			# Default "flow"
			mat.set_shader_parameter("flow_intensity", 0.68)
			mat.set_shader_parameter("flow_speed", 1.65)
			mat.set_shader_parameter("flow_scale", 2.5)
			mat.set_shader_parameter("glitch_amount", 0.16)
			mat.set_shader_parameter("strobe_mode", 0.0)

	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_police_strobe(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	return get_neon_strip(Color(1.0, 0.08, 0.14), 5.8, "police", "police_" + variant_key, overrides)


static func get_rain_glass(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "rain_glass:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_glass_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_RAIN_GLASS)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("glass_tint", Color(0.07, 0.15, 0.21))
	mat.set_shader_parameter("reflection_color", Color(0.28, 0.56, 0.74))
	mat.set_shader_parameter("neon_glint_color", Color(0.20, 0.92, 1.0))
	mat.set_shader_parameter("base_alpha", 0.20)
	mat.set_shader_parameter("fresnel_alpha_boost", 0.42)
	mat.set_shader_parameter("fresnel_power", 3.2)
	mat.set_shader_parameter("reflection_strength", 0.78)
	mat.set_shader_parameter("rain_grid", Vector2(6.0, 3.0))
	mat.set_shader_parameter("rain_speed", 0.55)
	mat.set_shader_parameter("drop_normal_strength", 0.75)
	mat.set_shader_parameter("edge_condensation", 0.20)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_river_water(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "river_water:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_CYBER_RIVER)
	mat.set_shader_parameter("normal_tex", _get_water_normal_tex())
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("skyline_mask_tex", _get_skyline_reflection_tex())
	mat.set_shader_parameter("water_deep_color", Color(0.015, 0.032, 0.055))
	mat.set_shader_parameter("water_shallow_color", Color(0.035, 0.075, 0.115))
	mat.set_shader_parameter("flow_dir", Vector2(1.0, 0.12))
	mat.set_shader_parameter("flow_speed", 0.22)
	mat.set_shader_parameter("wave_scale_a", 0.09)
	mat.set_shader_parameter("wave_scale_b", 0.21)
	mat.set_shader_parameter("wave_strength", 0.70)
	mat.set_shader_parameter("ripple_density", 1.65)
	mat.set_shader_parameter("ripple_speed", 1.25)
	mat.set_shader_parameter("ripple_strength", 0.36)
	mat.set_shader_parameter("reflection_intensity", 2.45)
	mat.set_shader_parameter("reflection_distortion", 0.40)
	mat.set_shader_parameter("skyline_uv_scale", Vector2(0.014, 0.022))
	mat.set_shader_parameter("neon_color_1", Color(0.10, 0.90, 1.0))
	mat.set_shader_parameter("neon_color_2", Color(1.0, 0.16, 0.62))
	mat.set_shader_parameter("neon_color_3", Color(1.0, 0.72, 0.24))
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_volumetric_cloud(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "volumetric_cloud:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_VOLUMETRIC_CLOUD)
	mat.set_shader_parameter("cloud_noise_tex", _get_cloud_base_tex())
	mat.set_shader_parameter("detail_noise_tex", _get_cloud_detail_tex())
	mat.set_shader_parameter("cloud_base_color", Color(0.055, 0.068, 0.095))
	mat.set_shader_parameter("moonlight_color", Color(0.18, 0.22, 0.30))
	mat.set_shader_parameter("underglow_color_a", Color(0.09, 0.14, 0.22))
	mat.set_shader_parameter("underglow_color_b", Color(0.18, 0.13, 0.11))
	mat.set_shader_parameter("underglow_strength", 0.38)
	mat.set_shader_parameter("cloud_scale", 0.008)
	mat.set_shader_parameter("detail_scale", 0.022)
	mat.set_shader_parameter("cloud_coverage", 0.56)
	mat.set_shader_parameter("cloud_density", 0.60)
	mat.set_shader_parameter("edge_softness", 0.36)
	mat.set_shader_parameter("underglow_height_min", 75.0)
	mat.set_shader_parameter("underglow_height_max", 155.0)
	mat.set_shader_parameter("camera_fade_near", 3.5)
	mat.set_shader_parameter("camera_fade_far", 16.0)
	mat.set_shader_parameter("use_radial_uv_fade", true)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_rain_streaks(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "rain_streaks:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_RAIN_STREAKS)
	mat.set_shader_parameter("streak_tex", _get_rain_streak_tex())
	mat.set_shader_parameter("rain_color", Color(0.55, 0.72, 0.88))
	mat.set_shader_parameter("neon_tint_a", Color(0.15, 0.88, 1.0))
	mat.set_shader_parameter("neon_tint_b", Color(1.0, 0.22, 0.64))
	mat.set_shader_parameter("neon_tint_strength", 0.36)
	mat.set_shader_parameter("opacity", 0.42)
	mat.set_shader_parameter("fall_speed", 24.0)
	mat.set_shader_parameter("box_height", 42.0)
	mat.set_shader_parameter("wind_slant", Vector2(0.16, 0.08))
	mat.set_shader_parameter("streak_size", Vector2(0.032, 1.35))
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_interior_wall(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "interior_wall:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_interior_wall_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.92, 0.94, 0.96))
	mat.set_shader_parameter("use_world_uv", false)
	mat.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
	mat.set_shader_parameter("metallic_base", 0.16)
	mat.set_shader_parameter("roughness_dry", 0.56)
	mat.set_shader_parameter("roughness_wet", 0.45)
	mat.set_shader_parameter("normal_depth", 0.85)
	mat.set_shader_parameter("wetness", 0.0)
	mat.set_shader_parameter("puddle_amount", 0.0)
	mat.set_shader_parameter("ripple_strength", 0.0)
	mat.set_shader_parameter("neon_reflect_intensity", 0.0)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


static func get_interior_floor(variant_key: String = "default", overrides: Dictionary = {}) -> ShaderMaterial:
	var key := "interior_floor:" + variant_key
	if _mat_cache.has(key) and overrides.is_empty():
		return _mat_cache[key] as ShaderMaterial

	var tex_set := _get_interior_floor_textures()
	var mat := ShaderMaterial.new()
	mat.shader = _load_shader(SHADER_WET_ROOFTOP)
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"])
	mat.set_shader_parameter("normal_tex", tex_set["normal"])
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"])
	mat.set_shader_parameter("noise_tex", _get_fbm_noise_tex())
	mat.set_shader_parameter("base_tint", Color(0.88, 0.91, 0.95))
	mat.set_shader_parameter("use_world_uv", true)
	mat.set_shader_parameter("world_uv_scale", 0.45)
	mat.set_shader_parameter("metallic_base", 0.08)
	mat.set_shader_parameter("roughness_dry", 0.28)
	mat.set_shader_parameter("roughness_wet", 0.16)
	mat.set_shader_parameter("normal_depth", 0.75)
	mat.set_shader_parameter("wetness", 0.12)
	mat.set_shader_parameter("puddle_amount", 0.0)
	mat.set_shader_parameter("ripple_strength", 0.0)
	mat.set_shader_parameter("neon_reflect_color_a", Color(0.18, 0.82, 0.98))
	mat.set_shader_parameter("neon_reflect_color_b", Color(0.95, 0.72, 0.42))
	mat.set_shader_parameter("neon_reflect_intensity", 0.14)
	_apply_overrides(mat, overrides)

	if overrides.is_empty():
		_mat_cache[key] = mat
	return mat


# ============================================================================
# Internal Shader & Override Helpers
# ============================================================================

static func _load_shader(path: String) -> Shader:
	if _shader_cache.has(path):
		return _shader_cache[path] as Shader
	var sh := load(path) as Shader
	assert(sh != null, "RooftopCityMaterials: Failed to load shader at " + path)
	_shader_cache[path] = sh
	return sh


static func _apply_overrides(mat: ShaderMaterial, overrides: Dictionary) -> void:
	for param_name in overrides:
		mat.set_shader_parameter(String(param_name), overrides[param_name])


static func _make_texture(res: int, data: PackedByteArray, fmt: Image.Format, is_normal: bool = false) -> ImageTexture:
	var img := Image.create_from_data(res, res, false, fmt, data)
	img.generate_mipmaps(is_normal)
	return ImageTexture.create_from_image(img)


static func _height_to_normal_tex(res: int, heights: PackedFloat32Array, strength: float) -> ImageTexture:
	var pixels := PackedByteArray()
	pixels.resize(res * res * 3)
	var mask := res - 1
	for y in res:
		var ym := (y - 1) & mask
		var yp := (y + 1) & mask
		var row := y * res
		var row_m := ym * res
		var row_p := yp * res
		for x in res:
			var xm := (x - 1) & mask
			var xp := (x + 1) & mask
			var h_l := heights[row + xm]
			var h_r := heights[row + xp]
			var h_u := heights[row_m + x]
			var h_d := heights[row_p + x]
			var dx := (h_l - h_r) * strength
			var dy := (h_u - h_d) * strength
			var inv_len := 1.0 / sqrt(dx * dx + dy * dy + 1.0)
			var idx := (row + x) * 3
			pixels[idx] = clampi(int((dx * inv_len * 0.5 + 0.5) * 255.0), 0, 255)
			pixels[idx + 1] = clampi(int((dy * inv_len * 0.5 + 0.5) * 255.0), 0, 255)
			pixels[idx + 2] = clampi(int((inv_len * 0.5 + 0.5) * 255.0), 0, 255)
	return _make_texture(res, pixels, Image.FORMAT_RGB8, true)


static func _hash2(x: int, y: int) -> float:
	var n: int = (x * 374761393 + y * 668265263) ^ 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 65535) / 65535.0


static func _make_seamless_noise(seed_val: int, freq: float, octaves: int, lacunarity: float = 2.0, gain: float = 0.5) -> FastNoiseLite:
	var fnl := FastNoiseLite.new()
	fnl.seed = seed_val
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = freq
	fnl.fractal_type = FastNoiseLite.FRACTAL_FBM
	fnl.fractal_octaves = octaves
	fnl.fractal_lacunarity = lacunarity
	fnl.fractal_gain = gain
	return fnl


# ============================================================================
# Procedural Texture Generators (256x256 & 512x512, Mipmapped, Cached)
# ============================================================================

static func _get_fbm_noise_tex() -> ImageTexture:
	if _tex_cache.has("fbm_noise"):
		return _tex_cache["fbm_noise"] as ImageTexture
	var fnl := _make_seamless_noise(4207, 0.025, 4, 2.1, 0.52)
	var img := fnl.get_seamless_image(512, 512, false, false, true)
	img.generate_mipmaps(false)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache["fbm_noise"] = tex
	return tex


static func _get_cloud_base_tex() -> ImageTexture:
	if _tex_cache.has("cloud_base"):
		return _tex_cache["cloud_base"] as ImageTexture
	var fnl := _make_seamless_noise(8811, 0.012, 5, 2.05, 0.54)
	var img := fnl.get_seamless_image(512, 512, false, false, true)
	img.generate_mipmaps(false)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache["cloud_base"] = tex
	return tex


static func _get_cloud_detail_tex() -> ImageTexture:
	if _tex_cache.has("cloud_detail"):
		return _tex_cache["cloud_detail"] as ImageTexture
	var fnl := _make_seamless_noise(9931, 0.042, 4, 2.2, 0.48)
	var img := fnl.get_seamless_image(256, 256, false, false, true)
	img.generate_mipmaps(false)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache["cloud_detail"] = tex
	return tex


static func _get_water_normal_tex() -> ImageTexture:
	if _tex_cache.has("water_normal"):
		return _tex_cache["water_normal"] as ImageTexture
	var fnl := _make_seamless_noise(5173, 0.032, 4, 2.15, 0.48)
	var img := fnl.get_seamless_image(512, 512, false, false, true)
	img.bump_map_to_normal_map(4.2)
	img.generate_mipmaps(true)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache["water_normal"] = tex
	return tex


static func _get_facade_textures() -> Dictionary:
	if _tex_cache.has("facade_set"):
		return _tex_cache["facade_set"] as Dictionary

	const RES := 256
	var fnl := _make_seamless_noise(1103, 0.05, 3)
	var noise_img := fnl.get_seamless_image(RES, RES, false, false, true)
	var n_bytes := noise_img.get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		var py := int(floor(v * 4.0))
		var fy := fposmod(v * 4.0, 1.0)
		for x in RES:
			var u := float(x) / float(RES)
			var px := int(floor(u * 4.0))
			var fx := fposmod(u * 4.0, 1.0)
			var idx := y * RES + x
			var n_val := float(n_bytes[idx]) / 255.0

			var cell_rnd := _hash2(px, py)
			var seam_x := 1.0 if (fx < 0.035 or fx > 0.965) else 0.0
			var seam_y := 1.0 if (fy < 0.035 or fy > 0.965) else 0.0
			var seam := maxf(seam_x, seam_y)

			# Corner rivets on metal/concrete cladding panels
			var rx := minf(absf(fx - 0.09), absf(fx - 0.91))
			var ry := minf(absf(fy - 0.09), absf(fy - 0.91))
			var rivet := 1.0 if (rx * rx + ry * ry < 0.00045) else 0.0

			# Subtle brushed horizontal grain + vertical rain stain streaks
			var brush := 0.5 + 0.5 * sin(TAU * 32.0 * u + n_val * 2.5)
			var stain := clampf((1.0 - fy) * 0.22 * n_val, 0.0, 0.25)

			var base := (0.48 + (cell_rnd - 0.5) * 0.14 + (n_val - 0.5) * 0.16 + (brush - 0.5) * 0.04 - stain)
			base = lerpf(base, 0.16, seam * 0.85)
			base = lerpf(base, 0.62, rivet * 0.45)

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(base * 0.94 * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(base * 0.98 * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(base * 1.05 * 255.0), 0, 255)

			var r_val := clampf(0.48 + n_val * 0.28 + seam * 0.32 - rivet * 0.15, 0.12, 0.96)
			rough[idx] = clampi(int(r_val * 255.0), 0, 255)
			hmap[idx] = 0.55 - seam * 0.42 + rivet * 0.18 + (n_val - 0.5) * 0.14

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.8),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["facade_set"] = result
	return result


static func _get_concrete_textures() -> Dictionary:
	if _tex_cache.has("concrete_set"):
		return _tex_cache["concrete_set"] as Dictionary

	const RES := 256
	var fnl_macro := _make_seamless_noise(2207, 0.035, 4)
	var fnl_grain := _make_seamless_noise(2281, 0.18, 2)
	var b_macro := fnl_macro.get_seamless_image(RES, RES, false, false, true).get_data()
	var b_grain := fnl_grain.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		var fy := fposmod(v * 2.0, 1.0)
		for x in RES:
			var u := float(x) / float(RES)
			var fx := fposmod(u * 2.0, 1.0)
			var idx := y * RES + x

			var nm := float(b_macro[idx]) / 255.0
			var ng := float(b_grain[idx]) / 255.0
			var joint := 1.0 if (fx < 0.018 or fx > 0.982 or fy < 0.018 or fy > 0.982) else 0.0

			var val := 0.34 + (nm - 0.5) * 0.18 + (ng - 0.5) * 0.12
			val = lerpf(val, 0.11, joint * 0.85)

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(val * 0.95 * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(val * 0.98 * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(val * 1.04 * 255.0), 0, 255)

			rough[idx] = clampi(int(clampf(0.62 + (ng - 0.5) * 0.24 + joint * 0.28, 0.2, 0.98) * 255.0), 0, 255)
			hmap[idx] = 0.5 + (nm - 0.5) * 0.18 + (ng - 0.5) * 0.22 - joint * 0.38

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.2),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["concrete_set"] = result
	return result


static func _get_parking_deck_textures() -> Dictionary:
	if _tex_cache.has("parking_set"):
		return _tex_cache["parking_set"] as Dictionary

	const RES := 256
	var fnl_agg := _make_seamless_noise(3313, 0.22, 3)
	var fnl_wear := _make_seamless_noise(3391, 0.03, 3)
	var b_agg := fnl_agg.get_seamless_image(RES, RES, false, false, true).get_data()
	var b_wear := fnl_wear.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var idx := y * RES + x

			var na := float(b_agg[idx]) / 255.0
			var nw := float(b_wear[idx]) / 255.0

			# Dark weathered asphalt base
			var base := 0.14 + (na - 0.5) * 0.09 + (nw - 0.5) * 0.06
			var r := base * 0.96
			var g := base * 0.99
			var b := base * 1.06

			# Crisp parking bay stall dividers (white) + hazard yellow curb border
			var bay_line := (u > 0.02 and u < 0.055 and v > 0.12 and v < 0.88) or (u > 0.50 and u < 0.535 and v > 0.12 and v < 0.88)
			var lane_border := (v > 0.05 and v < 0.095)
			var chevron := (v > 0.92 and v < 0.98) and (int(floor((u + v) * 14.0)) % 2 == 0)
			var paint_wear := clampf(0.55 + nw * 0.45 - (1.0 - na) * 0.18, 0.25, 1.0)
			var paint_h := 0.0

			if chevron or lane_border:
				r = lerpf(r, 0.82, paint_wear)
				g = lerpf(g, 0.64, paint_wear)
				b = lerpf(b, 0.12, paint_wear)
				paint_h = 0.08 * paint_wear
			elif bay_line:
				r = lerpf(r, 0.78, paint_wear)
				g = lerpf(g, 0.80, paint_wear)
				b = lerpf(b, 0.82, paint_wear)
				paint_h = 0.07 * paint_wear

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(r * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(g * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(b * 255.0), 0, 255)

			var r_val := clampf(0.76 + (na - 0.5) * 0.20 - paint_h * 2.2, 0.35, 0.98)
			rough[idx] = clampi(int(r_val * 255.0), 0, 255)
			hmap[idx] = 0.45 + (na - 0.5) * 0.30 + paint_h

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.6),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["parking_set"] = result
	return result


static func _get_steel_plate_textures() -> Dictionary:
	if _tex_cache.has("steel_set"):
		return _tex_cache["steel_set"] as Dictionary

	const RES := 256
	var fnl := _make_seamless_noise(4421, 0.08, 3)
	var n_bytes := fnl.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var idx := y * RES + x
			var nv := float(n_bytes[idx]) / 255.0

			# Industrial diamond tread plate (alternating 45/-45 deg raised lozenges)
			var gx := u * 16.0
			var gy := v * 16.0
			var cx := int(floor(gx))
			var cy := int(floor(gy))
			var fx := fposmod(gx, 1.0) - 0.5
			var fy := fposmod(gy, 1.0) - 0.5

			var rot_a: float
			var rot_b: float
			if ((cx + cy) & 1) == 0:
				rot_a = (fx + fy) * 0.7071
				rot_b = (fx - fy) * 0.7071
			else:
				rot_a = (fx - fy) * 0.7071
				rot_b = (fx + fy) * 0.7071

			var tread_dist := sqrt((rot_a / 0.34) * (rot_a / 0.34) + (rot_b / 0.11) * (rot_b / 0.11))
			var tread := clampf(1.0 - maxf(tread_dist - 0.65, 0.0) / 0.35, 0.0, 1.0)

			# Outer plate seam
			var seam := 1.0 if (u < 0.015 or u > 0.985 or v < 0.015 or v > 0.985) else 0.0

			var val := 0.22 + tread * 0.18 + (nv - 0.5) * 0.08
			val = lerpf(val, 0.08, seam * 0.9)

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(val * 0.90 * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(val * 0.96 * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(val * 1.08 * 255.0), 0, 255)

			var r_val := clampf(0.50 - tread * 0.22 + (nv - 0.5) * 0.18 + seam * 0.30, 0.14, 0.92)
			rough[idx] = clampi(int(r_val * 255.0), 0, 255)
			hmap[idx] = 0.35 + tread * 0.52 - seam * 0.30 + (nv - 0.5) * 0.06

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 4.5),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["steel_set"] = result
	return result


static func _get_solar_panel_textures() -> Dictionary:
	if _tex_cache.has("solar_set"):
		return _tex_cache["solar_set"] as Dictionary

	const RES := 256
	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var idx := y * RES + x

			var frame := (u < 0.035 or u > 0.965 or v < 0.035 or v > 0.965)
			var cx := fposmod(u * 4.0, 1.0)
			var cy := fposmod(v * 8.0, 1.0)
			var cell_gap := (cx < 0.04 or cx > 0.96 or cy < 0.05 or cy > 0.95)
			var busbar := (absf(cx - 0.33) < 0.018 or absf(cx - 0.67) < 0.018)
			var micro_grid := (fposmod(v * 64.0, 1.0) < 0.08)

			var r: float
			var g: float
			var b: float
			var rv: float
			var hv: float

			if frame:
				r = 0.44
				g = 0.48
				b = 0.54
				rv = 0.36
				hv = 0.85
			elif cell_gap:
				r = 0.58
				g = 0.64
				b = 0.70
				rv = 0.45
				hv = 0.25
			else:
				# Deep crystalline silicon photovoltaic blue
				var shimmer := 0.03 * sin(TAU * 4.0 * u + TAU * 8.0 * v)
				r = 0.04 + shimmer * 0.4
				g = 0.09 + shimmer * 0.7
				b = 0.24 + shimmer
				if busbar:
					r = 0.62
					g = 0.68
					b = 0.76
				elif micro_grid:
					r += 0.08
					g += 0.11
					b += 0.14
				rv = 0.12
				hv = 0.52 + (0.04 if busbar else 0.0)

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(r * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(g * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(b * 255.0), 0, 255)
			rough[idx] = clampi(int(rv * 255.0), 0, 255)
			hmap[idx] = hv

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.2),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["solar_set"] = result
	return result


static func _get_interior_wall_textures() -> Dictionary:
	if _tex_cache.has("interior_wall_set"):
		return _tex_cache["interior_wall_set"] as Dictionary

	const RES := 256
	var fnl := _make_seamless_noise(6101, 0.09, 3)
	var n_bytes := fnl.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		var fy := fposmod(v * 2.0, 1.0)
		for x in RES:
			var u := float(x) / float(RES)
			var fx := fposmod(u * 3.0, 1.0)
			var idx := y * RES + x
			var nv := float(n_bytes[idx]) / 255.0

			var seam := 1.0 if (fx < 0.022 or fx > 0.978 or fy < 0.022 or fy > 0.978) else 0.0
			var trim := 1.0 if (absf(v - 0.16) < 0.018 or absf(v - 0.84) < 0.014) else 0.0

			var base := 0.36 + (nv - 0.5) * 0.06
			var r := base * 0.95
			var g := base * 0.99
			var b := base * 1.05
			if trim > 0.5:
				r = 0.14
				g = 0.17
				b = 0.21
			elif seam > 0.5:
				r *= 0.42
				g *= 0.44
				b *= 0.48

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(r * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(g * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(b * 255.0), 0, 255)
			rough[idx] = clampi(int(clampf(0.52 + (nv - 0.5) * 0.12 + seam * 0.28 - trim * 0.15, 0.2, 0.92) * 255.0), 0, 255)
			hmap[idx] = 0.55 - seam * 0.35 + trim * 0.14 + (nv - 0.5) * 0.06

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.0),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["interior_wall_set"] = result
	return result


static func _get_interior_floor_textures() -> Dictionary:
	if _tex_cache.has("interior_floor_set"):
		return _tex_cache["interior_floor_set"] as Dictionary

	const RES := 256
	var fnl := _make_seamless_noise(6203, 0.11, 3)
	var n_bytes := fnl.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var rough := PackedByteArray()
	rough.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		var ty := int(floor(v * 4.0))
		var fy := fposmod(v * 4.0, 1.0)
		for x in RES:
			var u := float(x) / float(RES)
			var tx := int(floor(u * 4.0))
			var fx := fposmod(u * 4.0, 1.0)
			var idx := y * RES + x
			var nv := float(n_bytes[idx]) / 255.0

			var grout := 1.0 if (fx < 0.025 or fx > 0.975 or fy < 0.025 or fy > 0.975) else 0.0
			var tile_rnd := _hash2(tx, ty)
			var base := 0.22 + (tile_rnd - 0.5) * 0.05 + (nv - 0.5) * 0.07
			base = lerpf(base, 0.09, grout * 0.85)

			var c_idx := idx * 3
			alb[c_idx] = clampi(int(base * 0.92 * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int(base * 0.97 * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int(base * 1.06 * 255.0), 0, 255)
			rough[idx] = clampi(int(clampf(0.26 + (nv - 0.5) * 0.10 + grout * 0.52, 0.12, 0.94) * 255.0), 0, 255)
			hmap[idx] = 0.55 - grout * 0.36 + (nv - 0.5) * 0.05

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 3.0),
		"roughness": _make_texture(RES, rough, Image.FORMAT_L8, false),
	}
	_tex_cache["interior_floor_set"] = result
	return result


static func _get_glass_textures() -> Dictionary:
	if _tex_cache.has("glass_set"):
		return _tex_cache["glass_set"] as Dictionary

	const RES := 256
	var fnl := _make_seamless_noise(7109, 0.04, 3)
	var n_bytes := fnl.get_seamless_image(RES, RES, false, false, true).get_data()

	var alb := PackedByteArray()
	alb.resize(RES * RES * 3)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		for x in RES:
			var idx := y * RES + x
			var nv := float(n_bytes[idx]) / 255.0
			var c_idx := idx * 3
			alb[c_idx] = clampi(int((0.78 + nv * 0.22) * 255.0), 0, 255)
			alb[c_idx + 1] = clampi(int((0.86 + nv * 0.14) * 255.0), 0, 255)
			alb[c_idx + 2] = clampi(int((0.92 + nv * 0.08) * 255.0), 0, 255)
			hmap[idx] = nv

	var result := {
		"albedo": _make_texture(RES, alb, Image.FORMAT_RGB8, false),
		"normal": _height_to_normal_tex(RES, hmap, 1.2),
	}
	_tex_cache["glass_set"] = result
	return result


static func _get_neon_textures() -> Dictionary:
	if _tex_cache.has("neon_set"):
		return _tex_cache["neon_set"] as Dictionary

	const RES := 256
	var pat := PackedByteArray()
	pat.resize(RES * RES)
	var hmap := PackedFloat32Array()
	hmap.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		var rib := 0.5 + 0.5 * sin(TAU * 24.0 * v)
		for x in RES:
			var u := float(x) / float(RES)
			var seg := 0.5 + 0.5 * sin(TAU * 8.0 * u)
			var idx := y * RES + x
			var val := 0.78 + 0.16 * rib + 0.06 * seg
			pat[idx] = clampi(int(val * 255.0), 0, 255)
			hmap[idx] = 0.5 + 0.35 * rib + 0.10 * seg

	var result := {
		"pattern": _make_texture(RES, pat, Image.FORMAT_L8, false),
		"normal": _height_to_normal_tex(RES, hmap, 2.2),
	}
	_tex_cache["neon_set"] = result
	return result


static func _get_skyline_reflection_tex() -> ImageTexture:
	if _tex_cache.has("skyline_reflection"):
		return _tex_cache["skyline_reflection"] as ImageTexture

	const RES := 256
	var pixels := PackedByteArray()
	pixels.resize(RES * RES * 3)

	# 16 stylized uptown cyberpunk towers with vibrant neon signage & lit window grids
	const NUM_TOWERS := 16
	var tower_h := PackedFloat32Array()
	var tower_pal := PackedInt32Array()
	tower_h.resize(NUM_TOWERS)
	tower_pal.resize(NUM_TOWERS)
	for i in NUM_TOWERS:
		tower_h[i] = 0.35 + 0.58 * _hash2(i, 7)
		tower_pal[i] = i % 4

	var palette: Array[Color] = [
		Color(0.10, 0.92, 1.0),
		Color(1.0, 0.18, 0.64),
		Color(1.0, 0.76, 0.26),
		Color(0.45, 0.42, 1.0),
	]

	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var t_idx := int(floor(u * float(NUM_TOWERS))) % NUM_TOWERS
			var tx := fposmod(u * float(NUM_TOWERS), 1.0)
			var h_max := tower_h[t_idx]

			var col := Color(0.01, 0.02, 0.04)
			if v < h_max:
				var neon_c := palette[tower_pal[t_idx]]
				# Vertical neon spire edge
				var edge_strip := (tx < 0.09 or tx > 0.91)
				# Horizontal penthouse / billboard glow bands
				var horiz_band := fposmod(v * 14.0, 1.0) < 0.14
				# Window grid cells
				var wx := int(floor(tx * 4.0))
				var wy := int(floor(v * 28.0))
				var win_lit := _hash2(t_idx * 17 + wx, wy) > 0.36

				if edge_strip:
					col = neon_c * 0.95
				elif horiz_band:
					col = neon_c * 0.85
				elif win_lit:
					col = neon_c.lerp(Color(0.95, 0.96, 1.0), 0.35) * (0.45 + 0.45 * (1.0 - v / h_max))
				else:
					col = Color(0.03, 0.05, 0.09)
			else:
				# Soft city atmospheric sky halo above towers
				var sky_glow := clampf(1.0 - (v - h_max) * 3.0, 0.0, 1.0)
				col = Color(0.08, 0.16, 0.28) * sky_glow

			var c_idx := (y * RES + x) * 3
			pixels[c_idx] = clampi(int(col.r * 255.0), 0, 255)
			pixels[c_idx + 1] = clampi(int(col.g * 255.0), 0, 255)
			pixels[c_idx + 2] = clampi(int(col.b * 255.0), 0, 255)

	var tex := _make_texture(RES, pixels, Image.FORMAT_RGB8, false)
	_tex_cache["skyline_reflection"] = tex
	return tex


static func _get_rain_streak_tex() -> ImageTexture:
	if _tex_cache.has("rain_streak"):
		return _tex_cache["rain_streak"] as ImageTexture

	const RES := 256
	var pixels := PackedByteArray()
	pixels.resize(RES * RES)

	for y in RES:
		var v := float(y) / float(RES)
		# Brighter droplet head near bottom, soft tapered tail toward top
		var v_prof := pow(sin(v * PI), 1.35) * (0.45 + 0.55 * v)
		for x in RES:
			var u := float(x) / float(RES)
			var dx := absf(u - 0.5) * 2.0
			var h_prof := clampf(1.0 - dx, 0.0, 1.0)
			h_prof = h_prof * h_prof
			pixels[y * RES + x] = clampi(int(v_prof * h_prof * 255.0), 0, 255)

	var tex := _make_texture(RES, pixels, Image.FORMAT_L8, false)
	_tex_cache["rain_streak"] = tex
	return tex
