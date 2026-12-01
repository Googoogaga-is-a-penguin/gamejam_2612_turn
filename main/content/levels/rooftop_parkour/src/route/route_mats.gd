extends RefCounted
## 主路线近景材质库：全部 ShaderMaterial（程序噪声 + 导数法线），
## 每种材质一个 batch，顶点 COLOR 做逐件色差，避免上百个 draw call。
## 路径写死在本模块源码树内；prepare_game 会把它们搬到 runtime 对应目录。

const SURF := "res://rooftop_parkour/src/route/gfx/route_surface.gdshader"
const FACADE := "res://rooftop_parkour/src/route/gfx/route_facade.gdshader"
const GLASS := "res://rooftop_parkour/src/route/gfx/route_glass.gdshader"
const NEON := "res://rooftop_parkour/src/route/gfx/route_neon.gdshader"
const SOLAR := "res://rooftop_parkour/src/route/gfx/route_solar.gdshader"
const PUDDLE := "res://rooftop_parkour/src/route/gfx/route_puddle.gdshader"

static var _sh_surf: Shader
static var _sh_facade: Shader
static var _sh_glass: Shader
static var _sh_neon: Shader
static var _sh_solar: Shader
static var _sh_puddle: Shader


static func _surface(params: Dictionary) -> ShaderMaterial:
	if _sh_surf == null:
		_sh_surf = load(SURF)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_surf
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


static func _facade(params: Dictionary) -> ShaderMaterial:
	if _sh_facade == null:
		_sh_facade = load(FACADE)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_facade
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


static func _glass(params: Dictionary) -> ShaderMaterial:
	if _sh_glass == null:
		_sh_glass = load(GLASS)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_glass
	mat.render_priority = -1
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


static func _neon(params: Dictionary) -> ShaderMaterial:
	if _sh_neon == null:
		_sh_neon = load(NEON)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_neon
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


static func _solar(params: Dictionary) -> ShaderMaterial:
	if _sh_solar == null:
		_sh_solar = load(SOLAR)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_solar
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


static func _puddle(params: Dictionary) -> ShaderMaterial:
	if _sh_puddle == null:
		_sh_puddle = load(PUDDLE)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_puddle
	mat.render_priority = 2
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


## key -> Material.  Batch keys are "<key>|<zone>".
static func build() -> Dictionary:
	var m := {}

	m["concrete"] = _surface({
		"style": 0, "base_color": Color(0.175, 0.180, 0.190), "alt_color": Color(0.070, 0.074, 0.082),
		"dirt_color": Color(0.022, 0.023, 0.026), "roughness_base": 0.86,
		"metallic_base": 0.02, "noise_scale": 0.95, "grime": 0.50, "streak": 0.36,
		"bump_strength": 0.62, "panel_size": 3.6, "rust": 0.0, "wetness": 0.62, "seed": 1.7,
	})
	m["concrete_dark"] = _surface({
		"style": 0, "base_color": Color(0.125, 0.130, 0.138), "alt_color": Color(0.050, 0.054, 0.060),
		"dirt_color": Color(0.020, 0.021, 0.024), "roughness_base": 0.82,
		"metallic_base": 0.04, "noise_scale": 1.25, "grime": 0.55, "streak": 0.48,
		"bump_strength": 0.55, "panel_size": 2.4, "rust": 0.0, "wetness": 0.55, "seed": 3.1,
	})
	m["concrete_warm"] = _surface({
		"style": 0, "base_color": Color(0.170, 0.165, 0.160), "alt_color": Color(0.070, 0.066, 0.064),
		"dirt_color": Color(0.025, 0.023, 0.022), "roughness_base": 0.88,
		"metallic_base": 0.02, "noise_scale": 1.1, "grime": 0.5, "streak": 0.4,
		"bump_strength": 0.55, "panel_size": 3.0, "rust": 0.0, "wetness": 0.5, "seed": 5.4,
	})
	m["roof"] = _surface({
		"style": 1, "base_color": Color(0.345, 0.335, 0.318), "alt_color": Color(0.405, 0.392, 0.368),
		"dirt_color": Color(0.025, 0.024, 0.022), "roughness_base": 0.90,
		"metallic_base": 0.0, "noise_scale": 1.0, "grime": 0.50, "streak": 0.25,
		"bump_strength": 0.55, "panel_size": 1.25, "wetness": 0.72, "seed": 2.3,
	})
	m["deck"] = _surface({
		"style": 1, "base_color": Color(0.245, 0.250, 0.258), "alt_color": Color(0.120, 0.122, 0.128),
		"dirt_color": Color(0.022, 0.022, 0.024), "roughness_base": 0.86,
		"metallic_base": 0.02, "noise_scale": 1.2, "grime": 0.52, "streak": 0.3,
		"bump_strength": 0.5, "panel_size": 1.1, "wetness": 0.72, "seed": 7.7,
	})
	m["metal"] = _surface({
		"style": 2, "base_color": Color(0.307, 0.325, 0.342), "alt_color": Color(0.118, 0.130, 0.142),
		"dirt_color": Color(0.025, 0.026, 0.028), "rust_color": Color(0.20, 0.085, 0.035),
		"roughness_base": 0.48, "metallic_base": 0.62, "noise_scale": 1.0,
		"grime": 0.32, "streak": 0.42, "bump_strength": 0.5, "panel_size": 1.15,
		"rust": 0.45, "wetness": 0.55, "seed": 4.4,
	})
	m["metal_dark"] = _surface({
		"style": 2, "base_color": Color(0.112, 0.124, 0.136), "alt_color": Color(0.041, 0.047, 0.053),
		"dirt_color": Color(0.012, 0.014, 0.016), "rust_color": Color(0.14, 0.06, 0.03),
		"roughness_base": 0.55, "metallic_base": 0.55, "noise_scale": 1.3,
		"grime": 0.42, "streak": 0.5, "bump_strength": 0.45, "panel_size": 0.8,
		"rust": 0.55, "wetness": 0.6, "seed": 6.8,
	})
	m["steel"] = _surface({
		"style": 3, "base_color": Color(0.46, 0.49, 0.52), "alt_color": Color(0.2, 0.21, 0.23),
		"dirt_color": Color(0.03, 0.032, 0.035), "roughness_base": 0.34,
		"metallic_base": 0.86, "noise_scale": 1.5, "grime": 0.28, "streak": 0.35,
		"bump_strength": 0.3, "panel_size": 1.6, "rust": 0.12, "wetness": 0.5, "seed": 9.2,
	})
	m["steel_dark"] = _surface({
		"style": 3, "base_color": Color(0.22, 0.235, 0.25), "alt_color": Color(0.09, 0.10, 0.11),
		"dirt_color": Color(0.02, 0.022, 0.024), "roughness_base": 0.42,
		"metallic_base": 0.8, "noise_scale": 1.3, "grime": 0.36, "streak": 0.42,
		"bump_strength": 0.35, "panel_size": 1.2, "rust": 0.2, "wetness": 0.58, "seed": 11.5,
	})
	m["interior_wall"] = _surface({
		"style": 4, "base_color": Color(0.34, 0.31, 0.27), "alt_color": Color(0.11, 0.10, 0.09),
		"dirt_color": Color(0.06, 0.05, 0.04), "roughness_base": 0.62,
		"metallic_base": 0.0, "noise_scale": 0.9, "grime": 0.42, "streak": 0.3,
		"bump_strength": 0.5, "panel_size": 0.42, "wetness": 0.15, "seed": 13.3,
	})
	m["interior_floor"] = _surface({
		"style": 4, "base_color": Color(0.23, 0.22, 0.205), "alt_color": Color(0.08, 0.075, 0.07),
		"dirt_color": Color(0.04, 0.038, 0.034), "roughness_base": 0.38,
		"metallic_base": 0.02, "noise_scale": 0.8, "grime": 0.5, "streak": 0.2,
		"bump_strength": 0.45, "panel_size": 0.60, "wetness": 0.3, "seed": 15.9,
	})
	m["paint_white"] = _surface({
		"style": 5, "base_color": Color(0.719, 0.719, 0.687), "alt_color": Color(0.2, 0.2, 0.2),
		"dirt_color": Color(0.04, 0.04, 0.04), "roughness_base": 0.6,
		"metallic_base": 0.0, "noise_scale": 1.4, "grime": 0.42, "streak": 0.2,
		"bump_strength": 0.25, "panel_size": 1.0, "wetness": 0.45, "seed": 17.1,
	})
	m["paint_yellow"] = _surface({
		"style": 5, "base_color": Color(0.679, 0.503, 0.155), "alt_color": Color(0.19, 0.145, 0.055),
		"dirt_color": Color(0.05, 0.045, 0.03), "roughness_base": 0.62,
		"metallic_base": 0.0, "noise_scale": 1.5, "grime": 0.5, "streak": 0.25,
		"bump_strength": 0.25, "panel_size": 1.0, "wetness": 0.45, "seed": 18.4,
	})
	m["paint_red"] = _surface({
		"style": 5, "base_color": Color(0.449, 0.093, 0.069), "alt_color": Color(0.155, 0.045, 0.038),
		"dirt_color": Color(0.05, 0.03, 0.025), "roughness_base": 0.6,
		"metallic_base": 0.0, "noise_scale": 1.5, "grime": 0.5, "streak": 0.25,
		"bump_strength": 0.25, "panel_size": 1.0, "wetness": 0.45, "seed": 19.6,
	})
	m["rubber"] = _surface({
		"style": 6, "base_color": Color(0.055, 0.055, 0.058), "alt_color": Color(0.018, 0.018, 0.02),
		"dirt_color": Color(0.01, 0.01, 0.012), "roughness_base": 0.95,
		"metallic_base": 0.0, "noise_scale": 1.2, "grime": 0.3, "streak": 0.1,
		"bump_strength": 0.45, "panel_size": 0.7, "wetness": 0.55, "seed": 21.2,
	})

	m["facade_office"] = _facade({
		"frame_color": Color(0.032, 0.037, 0.045), "spandrel_color": Color(0.046, 0.052, 0.062),
		"glass_color": Color(0.010, 0.016, 0.025), "warm_color": Color(1.0, 0.72, 0.50),
		"cool_color": Color(0.58, 0.74, 1.0), "teal_color": Color(0.24, 0.86, 0.88),
		"floor_h": 3.5, "bay_w": 2.9, "lit_ratio": 0.22, "window_glow": 1.45,
		"wetness": 0.80, "seed": 2.0, "relief": 1.0,
	})
	m["facade_res"] = _facade({
		"frame_color": Color(0.036, 0.040, 0.048), "spandrel_color": Color(0.052, 0.056, 0.066),
		"glass_color": Color(0.012, 0.016, 0.024), "warm_color": Color(1.0, 0.70, 0.46),
		"cool_color": Color(0.62, 0.76, 0.98), "teal_color": Color(0.30, 0.78, 0.78),
		"floor_h": 3.1, "bay_w": 2.55, "lit_ratio": 0.22, "window_glow": 1.25,
		"wetness": 0.78, "seed": 6.0, "relief": 1.0,
	})
	m["facade_dark"] = _facade({
		"frame_color": Color(0.028, 0.032, 0.039), "spandrel_color": Color(0.042, 0.048, 0.058),
		"glass_color": Color(0.009, 0.014, 0.022), "warm_color": Color(1.0, 0.68, 0.42),
		"cool_color": Color(0.54, 0.72, 1.0), "teal_color": Color(0.18, 0.74, 0.86),
		"floor_h": 4.1, "bay_w": 2.2, "lit_ratio": 0.20, "window_glow": 1.50,
		"wetness": 0.9, "seed": 8.0, "relief": 1.0,
	})

	m["glass"] = _glass({
		"tint_color": Color(0.055, 0.095, 0.125), "glow_color": Color(0.18, 0.40, 0.55),
		"base_alpha": 0.28, "glow_strength": 0.22, "rain_amount": 1.0, "seed": 2.7,
	})
	m["glass_warm"] = _glass({
		"tint_color": Color(0.055, 0.062, 0.070), "glow_color": Color(0.95, 0.55, 0.24),
		"base_alpha": 0.34, "glow_strength": 0.22, "rain_amount": 1.1, "seed": 5.1,
	})
	m["glass_rail"] = _glass({
		"tint_color": Color(0.10, 0.15, 0.18), "glow_color": Color(0.10, 0.25, 0.32),
		"base_alpha": 0.16, "glow_strength": 0.10, "rain_amount": 0.9, "seed": 8.2,
	})

	m["neon"] = _neon({"energy": 1.55, "flicker": 0.10, "pattern": 0, "seed": 1.3})
	m["lamp"] = _neon({"energy": 0.95, "flicker": 0.04, "pattern": 1, "seed": 3.6})
	m["sign"] = _neon({"energy": 1.35, "flicker": 0.14, "pattern": 2, "scan_speed": 1.1, "seed": 6.9})
	m["solar"] = _solar({"cells_x": 6.0, "cells_y": 10.0, "rough_base": 0.16, "wetness": 0.85, "seed": 3.3})
	m["puddle"] = _puddle({"alpha_base": 0.52, "ripple_strength": 1.0, "seed": 4.0})
	m["ao"] = _puddle({"alpha_base": 0.78, "ripple_strength": 0.0, "seed": 9.7})
	return m
