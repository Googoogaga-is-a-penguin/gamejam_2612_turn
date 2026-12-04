extends RefCounted
## 主路线近景 V4 重工业 PBR 材质库：
## 全部非发光表面材质（混凝土、耐火砖、铸铁、拉丝黑铁、钢材、橡胶、标识油漆、光伏板、积水）
## 严禁添加平涂环境 EMISSION，100% 依靠真实梯度法线凹凸、粗糙度对比与局部/天空光照。

const SURF := "res://rooftop_parkour/src/route/gfx/route_surface.gdshader"
const FACADE := "res://rooftop_parkour/src/route/gfx/route_facade.gdshader"
const GLASS := "res://rooftop_parkour/src/route/gfx/route_glass.gdshader"
const NEON := "res://rooftop_parkour/src/route/gfx/route_neon.gdshader"
const SOLAR := "res://rooftop_parkour/src/route/gfx/route_solar.gdshader"
const PUDDLE := "res://rooftop_parkour/src/route/gfx/route_puddle.gdshader"
const STEAM := "res://rooftop_parkour/src/route/gfx/route_steam.gdshader"

static var _sh_surf: Shader
static var _sh_facade: Shader
static var _sh_glass: Shader
static var _sh_neon: Shader
static var _sh_solar: Shader
static var _sh_puddle: Shader
static var _sh_steam: Shader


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


static func _steam(params: Dictionary) -> ShaderMaterial:
	if _sh_steam == null:
		_sh_steam = load(STEAM)
	var mat := ShaderMaterial.new()
	mat.shader = _sh_steam
	mat.render_priority = 3
	for k in params:
		mat.set_shader_parameter(k, params[k])
	return mat


## key -> Material. Batch keys are "<key>|<zone>".
static func build() -> Dictionary:
	var m := {}

	# Raw board/steel-formed brutalist concrete (rough 0.82 -> damp 0.38 -> puddle 0.04)
	m["concrete"] = _surface({
		"style": 0, "base_color": Color(0.325, 0.325, 0.350), "alt_color": Color(0.145, 0.150, 0.168),
		"dirt_color": Color(0.036, 0.035, 0.040), "rust_color": Color(0.24, 0.095, 0.042),
		"roughness_base": 0.82, "metallic_base": 0.02, "noise_scale": 0.95,
		"grime": 0.44, "streak": 0.42, "bump_strength": 1.35, "panel_size": 2.4,
		"rust": 0.0, "wetness": 0.68, "seed": 1.7,
	})
	m["concrete_dark"] = _surface({
		"style": 0, "base_color": Color(0.215, 0.222, 0.245), "alt_color": Color(0.095, 0.100, 0.115),
		"dirt_color": Color(0.028, 0.029, 0.034), "rust_color": Color(0.22, 0.09, 0.04),
		"roughness_base": 0.80, "metallic_base": 0.04, "noise_scale": 1.15,
		"grime": 0.48, "streak": 0.48, "bump_strength": 1.30, "panel_size": 2.0,
		"rust": 0.0, "wetness": 0.64, "seed": 3.1,
	})
	m["concrete_warm"] = _surface({
		"style": 0, "base_color": Color(0.305, 0.285, 0.275), "alt_color": Color(0.135, 0.125, 0.122),
		"dirt_color": Color(0.038, 0.034, 0.032), "rust_color": Color(0.25, 0.10, 0.045),
		"roughness_base": 0.84, "metallic_base": 0.02, "noise_scale": 1.05,
		"grime": 0.46, "streak": 0.44, "bump_strength": 1.28, "panel_size": 2.4,
		"rust": 0.0, "wetness": 0.60, "seed": 5.4,
	})
	# V4 Dark kiln-fired refractory furnace brick
	m["brick_dark"] = _surface({
		"style": 7, "base_color": Color(0.355, 0.175, 0.148), "alt_color": Color(0.165, 0.092, 0.082),
		"dirt_color": Color(0.035, 0.030, 0.032), "roughness_base": 0.76,
		"metallic_base": 0.04, "noise_scale": 1.10, "grime": 0.46, "streak": 0.45,
		"bump_strength": 1.45, "panel_size": 0.34, "rust": 0.0, "wetness": 0.62, "seed": 8.6,
	})

	# Wet precast concrete / gravel roof & armored parking deck
	m["roof"] = _surface({
		"style": 1, "base_color": Color(0.285, 0.290, 0.315), "alt_color": Color(0.155, 0.160, 0.180),
		"dirt_color": Color(0.032, 0.032, 0.036), "roughness_base": 0.84,
		"metallic_base": 0.02, "noise_scale": 1.0, "grime": 0.44, "streak": 0.30,
		"bump_strength": 1.25, "panel_size": 1.85, "wetness": 0.78, "seed": 2.3,
	})
	m["deck"] = _surface({
		"style": 1, "base_color": Color(0.255, 0.265, 0.292), "alt_color": Color(0.130, 0.136, 0.152),
		"dirt_color": Color(0.028, 0.029, 0.034), "roughness_base": 0.82,
		"metallic_base": 0.03, "noise_scale": 1.15, "grime": 0.46, "streak": 0.34,
		"bump_strength": 1.22, "panel_size": 1.65, "wetness": 0.80, "seed": 7.7,
	})

	# Cast / riveted heavy iron & brushed steel (roughness 0.32-0.42, metallic 0.74-0.86)
	m["metal"] = _surface({
		"style": 2, "base_color": Color(0.325, 0.345, 0.382), "alt_color": Color(0.150, 0.165, 0.188),
		"dirt_color": Color(0.030, 0.032, 0.038), "rust_color": Color(0.24, 0.098, 0.042),
		"roughness_base": 0.42, "metallic_base": 0.74, "noise_scale": 1.0,
		"grime": 0.32, "streak": 0.42, "bump_strength": 1.20, "panel_size": 1.20,
		"rust": 0.38, "wetness": 0.62, "seed": 4.4,
	})
	m["metal_dark"] = _surface({
		"style": 2, "base_color": Color(0.165, 0.178, 0.205), "alt_color": Color(0.082, 0.090, 0.106),
		"dirt_color": Color(0.020, 0.022, 0.026), "rust_color": Color(0.21, 0.085, 0.038),
		"roughness_base": 0.40, "metallic_base": 0.78, "noise_scale": 1.25,
		"grime": 0.38, "streak": 0.46, "bump_strength": 1.25, "panel_size": 0.95,
		"rust": 0.45, "wetness": 0.65, "seed": 6.8,
	})
	m["steel"] = _surface({
		"style": 3, "base_color": Color(0.505, 0.535, 0.575), "alt_color": Color(0.235, 0.250, 0.278),
		"dirt_color": Color(0.035, 0.038, 0.042), "rust_color": Color(0.22, 0.09, 0.04),
		"roughness_base": 0.32, "metallic_base": 0.86, "noise_scale": 1.4,
		"grime": 0.26, "streak": 0.34, "bump_strength": 0.95, "panel_size": 1.60,
		"rust": 0.14, "wetness": 0.56, "seed": 9.2,
	})
	m["steel_dark"] = _surface({
		"style": 3, "base_color": Color(0.245, 0.262, 0.295), "alt_color": Color(0.110, 0.120, 0.138),
		"dirt_color": Color(0.024, 0.026, 0.030), "rust_color": Color(0.22, 0.09, 0.04),
		"roughness_base": 0.34, "metallic_base": 0.80, "noise_scale": 1.3,
		"grime": 0.32, "streak": 0.40, "bump_strength": 1.05, "panel_size": 1.25,
		"rust": 0.22, "wetness": 0.62, "seed": 11.5,
	})
	m["copper"] = _surface({
		"style": 3, "base_color": Color(0.54, 0.32, 0.19), "alt_color": Color(0.25, 0.14, 0.09),
		"dirt_color": Color(0.04, 0.035, 0.03), "rust_color": Color(0.20, 0.34, 0.28),
		"roughness_base": 0.34, "metallic_base": 0.85, "noise_scale": 1.35,
		"grime": 0.28, "streak": 0.32, "bump_strength": 0.92, "panel_size": 0.95,
		"rust": 0.18, "wetness": 0.52, "seed": 14.2,
	})
	m["rust"] = _surface({
		"style": 2, "base_color": Color(0.31, 0.175, 0.125), "alt_color": Color(0.165, 0.105, 0.085),
		"dirt_color": Color(0.032, 0.026, 0.024), "rust_color": Color(0.29, 0.115, 0.048),
		"roughness_base": 0.66, "metallic_base": 0.48, "noise_scale": 1.35,
		"grime": 0.44, "streak": 0.52, "bump_strength": 1.28, "panel_size": 0.78,
		"rust": 0.92, "wetness": 0.58, "seed": 12.8,
	})

	m["interior_wall"] = _surface({
		"style": 4, "base_color": Color(0.34, 0.31, 0.27), "alt_color": Color(0.11, 0.10, 0.09),
		"dirt_color": Color(0.06, 0.05, 0.04), "roughness_base": 0.62,
		"metallic_base": 0.0, "noise_scale": 0.9, "grime": 0.42, "streak": 0.3,
		"bump_strength": 0.85, "panel_size": 0.42, "wetness": 0.15, "seed": 13.3,
	})
	m["interior_floor"] = _surface({
		"style": 4, "base_color": Color(0.23, 0.22, 0.205), "alt_color": Color(0.08, 0.075, 0.07),
		"dirt_color": Color(0.04, 0.038, 0.034), "roughness_base": 0.38,
		"metallic_base": 0.02, "noise_scale": 0.8, "grime": 0.5, "streak": 0.2,
		"bump_strength": 0.78, "panel_size": 0.60, "wetness": 0.3, "seed": 15.9,
	})

	# Crisp industrial road/stencil paint (ZERO emission; relies on real lights)
	m["paint_white"] = _surface({
		"style": 5, "base_color": Color(0.84, 0.85, 0.82), "alt_color": Color(0.32, 0.33, 0.34),
		"dirt_color": Color(0.05, 0.05, 0.055), "roughness_base": 0.56,
		"metallic_base": 0.0, "noise_scale": 1.4, "grime": 0.28, "streak": 0.18,
		"bump_strength": 0.55, "panel_size": 1.0, "wetness": 0.50, "seed": 17.1,
	})
	m["paint_yellow"] = _surface({
		"style": 5, "base_color": Color(0.94, 0.69, 0.12), "alt_color": Color(0.38, 0.26, 0.06),
		"dirt_color": Color(0.06, 0.05, 0.035), "roughness_base": 0.54,
		"metallic_base": 0.0, "noise_scale": 1.5, "grime": 0.26, "streak": 0.20,
		"bump_strength": 0.55, "panel_size": 1.0, "wetness": 0.52, "seed": 18.4,
	})
	m["paint_red"] = _surface({
		"style": 5, "base_color": Color(0.64, 0.13, 0.10), "alt_color": Color(0.24, 0.06, 0.05),
		"dirt_color": Color(0.05, 0.03, 0.025), "roughness_base": 0.56,
		"metallic_base": 0.0, "noise_scale": 1.5, "grime": 0.32, "streak": 0.22,
		"bump_strength": 0.55, "panel_size": 1.0, "wetness": 0.48, "seed": 19.6,
	})
	m["rubber"] = _surface({
		"style": 6, "base_color": Color(0.075, 0.078, 0.086), "alt_color": Color(0.028, 0.030, 0.035),
		"dirt_color": Color(0.015, 0.015, 0.018), "roughness_base": 0.90,
		"metallic_base": 0.0, "noise_scale": 1.2, "grime": 0.28, "streak": 0.12,
		"bump_strength": 0.75, "panel_size": 0.7, "wetness": 0.55, "seed": 21.2,
	})

	# V4 Heavy-Industrial Building Facades (only recessed lit rooms/furnace louvers emit)
	m["facade_office"] = _facade({
		"facade_mode": 0,
		"frame_color": Color(0.15, 0.16, 0.18), "spandrel_color": Color(0.28, 0.28, 0.31),
		"brick_color": Color(0.32, 0.16, 0.14), "glass_color": Color(0.018, 0.026, 0.040),
		"warm_color": Color(1.0, 0.56, 0.20), "cool_color": Color(0.52, 0.80, 0.98),
		"teal_color": Color(1.0, 0.26, 0.18), "floor_h": 3.5, "bay_w": 2.9,
		"lit_ratio": 0.24, "window_glow": 1.75, "wetness": 0.84, "seed": 2.0, "relief": 1.25,
	})
	m["facade_res"] = _facade({
		"facade_mode": 1,
		"frame_color": Color(0.14, 0.15, 0.17), "spandrel_color": Color(0.26, 0.25, 0.26),
		"brick_color": Color(0.34, 0.17, 0.14), "glass_color": Color(0.018, 0.026, 0.038),
		"warm_color": Color(1.0, 0.58, 0.22), "cool_color": Color(0.48, 0.80, 0.96),
		"teal_color": Color(1.0, 0.28, 0.18), "floor_h": 3.1, "bay_w": 2.55,
		"lit_ratio": 0.28, "window_glow": 1.80, "wetness": 0.84, "seed": 6.0, "relief": 1.25,
	})
	m["facade_dark"] = _facade({
		"facade_mode": 2,
		"frame_color": Color(0.13, 0.14, 0.16), "spandrel_color": Color(0.22, 0.23, 0.26),
		"brick_color": Color(0.28, 0.14, 0.12), "glass_color": Color(0.015, 0.022, 0.034),
		"warm_color": Color(1.0, 0.54, 0.18), "cool_color": Color(0.46, 0.82, 0.98),
		"teal_color": Color(1.0, 0.20, 0.16), "floor_h": 4.1, "bay_w": 2.2,
		"lit_ratio": 0.26, "window_glow": 1.85, "wetness": 0.88, "seed": 8.0, "relief": 1.35,
	})

	# Glazing (zero emission on open-air rail glass; interior warm glow only on doorway/window panes)
	m["glass"] = _glass({
		"tint_color": Color(0.055, 0.085, 0.115), "glow_color": Color(0.0, 0.0, 0.0),
		"base_alpha": 0.28, "glow_strength": 0.0, "rain_amount": 1.0, "seed": 2.7,
	})
	m["glass_warm"] = _glass({
		"tint_color": Color(0.055, 0.062, 0.072), "glow_color": Color(0.95, 0.55, 0.22),
		"base_alpha": 0.34, "glow_strength": 0.28, "rain_amount": 1.1, "seed": 5.1,
	})
	m["glass_rail"] = _glass({
		"tint_color": Color(0.085, 0.125, 0.155), "glow_color": Color(0.0, 0.0, 0.0),
		"base_alpha": 0.18, "glow_strength": 0.0, "rain_amount": 0.95, "seed": 8.2,
	})

	# True emissive fixtures (lamps, warning beacons, recessed furnace throats, graffiti lamps)
	m["neon"] = _neon({"energy": 1.55, "flicker": 0.08, "pattern": 0, "seed": 1.3})
	m["lamp"] = _neon({"energy": 1.15, "flicker": 0.04, "pattern": 1, "seed": 3.6})
	m["sign"] = _neon({"energy": 1.30, "flicker": 0.10, "pattern": 2, "scan_speed": 1.0, "seed": 6.9})
	m["furnace"] = _neon({"energy": 2.15, "flicker": 0.14, "pattern": 1, "seed": 4.8})

	# Non-emissive photovoltaic/capacitor panels & Fresnel rainwater puddles + matte AO decal
	m["solar"] = _solar({"cells_x": 6.0, "cells_y": 10.0, "rough_base": 0.13, "wetness": 0.86, "seed": 3.3})
	m["puddle"] = _puddle({"alpha_base": 0.54, "ripple_strength": 1.15, "seed": 4.0, "is_ao": false})
	m["ao"] = _puddle({"alpha_base": 0.72, "ripple_strength": 0.0, "seed": 9.7, "is_ao": true})

	# Rising geothermal / furnace steam plumes
	m["steam_warm"] = _steam({
		"steam_color": Color(1.0, 0.56, 0.24), "opacity": 0.22, "speed": 1.05, "seed": 2.1,
	})
	m["steam_cool"] = _steam({
		"steam_color": Color(0.72, 0.80, 0.92), "opacity": 0.18, "speed": 0.88, "seed": 6.4,
	})
	return m
