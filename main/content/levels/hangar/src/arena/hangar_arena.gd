extends RefCounted
## 三号船坞（最终关 · 自由号轨道巨型半开放船坞）—— 2x 巨构尺度（总宽 324m × 净高 112m × 长 590m），
## 中央悬空作战平台保持半径 21.5m 不变，边缘无空气墙，坠落深渊致死。

const Kit := preload("res://src/arena/kit.gd")
const Geo := preload("res://hangar/src/arena/hangar_geo.gd")
const U := 1.0 / 0.547
const BALL := 1.2

const PLAT_R := 21.5
const WALL_X := 162.0
const ROOF_H := 112.0
const BARRIER_Z := -26.0
const SHIP_POS_M := Vector3(-26.0, 34.0, -242.0)
const SHIP_SCALE := 1.68
const SPAWN_M := Vector3(0.0, 0.0, 16.5)

const METAL_SHADER_PATH := "res://hangar/gfx/hangar_metal.gdshader"
const DECK_SHADER_PATH := "res://hangar/gfx/hangar_deck.gdshader"
const GLASS_SHADER_PATH := "res://hangar/gfx/hangar_glass.gdshader"
const THRUSTER_SHADER_PATH := "res://hangar/gfx/hangar_thruster.gdshader"
const BARRIER_SHADER_PATH := "res://hangar/gfx/hangar_barrier.gdshader"
const BEAM_SHADER_PATH := "res://hangar/gfx/hangar_beam.gdshader"
const SKY_SHADER_PATH := "res://hangar/gfx/hangar_space_sky.gdshader"

static var _metal_shader: Shader
static var _deck_shader: Shader
static var _glass_shader: Shader
static var _thruster_shader: Shader
static var _barrier_shader: Shader
static var _beam_shader: Shader
static var _sky_shader: Shader
static var _M := {}


static func nav_spec(_arena: Dictionary) -> Dictionary:
	return {
		"floor_margin": 0.4 * U,
		"walls_obstacles": false,
		"walls_sight": false,
		"cover_obstacles": false,
		"cover_shrink": BALL,
		"platforms": true,
	}


static func build(origin := Vector3.ZERO) -> Dictionary:
	var root := Node3D.new()
	root.name = "Arena_hangar"
	root.position = origin

	_mats()
	var walls: Array = []
	var cover: Array = []
	var platforms: Array = []
	var wall_slots: Array = []
	var lamps: Array = []

	_environment(root)
	_platform(root)
	_abyss_structure(root)
	_hangar_shell(root, wall_slots, lamps)
	var barrier := _energy_barrier(root)
	var escape_ship := _escape_ship_bay(root)
	var drones := _maintenance_drones(root)
	var lighting := _lighting(root)

	# 战斗平台边缘无空气墙，允许跌落深渊；仅以整个船坞外轮廓作 AABB
	var bounds := AABB(
		Vector3(-(WALL_X - 8.0) * U, -100.0 * U, -340.0 * U),
		Vector3((WALL_X - 8.0) * 2.0 * U, (ROOF_H + 100.0) * U, 560.0 * U))

	var spawn := Transform3D(Basis.IDENTITY, SPAWN_M * U)

	return {
		"node": root,
		"kind": "hangar",
		"name_cn": "白焰与君归",
		"hint": "一阶段右键格挡触手后反击斩断；二阶段熄灯后勿直视红核，观察墙面影子迎击。",
		"floor_y": 0.0,
		"abyss_platform_r": PLAT_R * U,
		"abyss_floor_y": -80.0 * U,
		"bounds": bounds,
		"walls": walls,
		"cover": cover,
		"platforms": platforms,
		"camera_open": true,
		"ceiling": ROOF_H * U,
		"spawns": [],
		"wall_slots": wall_slots,
		"lamps": lamps,
		"player_spawn": spawn,
		"barrier": barrier,
		"escape_ship": escape_ship,
		"drones": drones,
		"lighting": lighting,
	}


# ================================================================== PBR 材质
static func _pbr_metal(col: Color, rough: float, metal: float, opts := {}) -> ShaderMaterial:
	if _metal_shader == null:
		_metal_shader = load(METAL_SHADER_PATH)
	var m := ShaderMaterial.new()
	m.shader = _metal_shader
	m.set_shader_parameter("albedo_color", col)
	m.set_shader_parameter("metallic_base", metal)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("panel_scale", float(opts.get("panel", 0.35)))
	m.set_shader_parameter("seam_depth", float(opts.get("seam", 0.55)))
	m.set_shader_parameter("brush_strength", float(opts.get("brush", 0.34)))
	m.set_shader_parameter("scratch_strength", float(opts.get("scratch", 0.32)))
	m.set_shader_parameter("grime_strength", float(opts.get("grime", 0.52)))
	m.set_shader_parameter("edge_wear", float(opts.get("wear", 0.42)))
	m.set_shader_parameter("edge_color", opts.get("edge", col.lightened(0.42)))
	m.set_shader_parameter("grime_color", opts.get("dirt", Color(0.022, 0.025, 0.030)))
	m.set_shader_parameter("bump_strength", float(opts.get("bump", 0.48)))
	return m


static func _pbr_deck(base_c: Color, alt_c: Color, rough: float, metal: float,
		tile: float, radial: float, tread: float) -> ShaderMaterial:
	if _deck_shader == null:
		_deck_shader = load(DECK_SHADER_PATH)
	var m := ShaderMaterial.new()
	m.shader = _deck_shader
	m.set_shader_parameter("base_color", base_c)
	m.set_shader_parameter("plate_alt", alt_c)
	m.set_shader_parameter("oil_color", Color(0.016, 0.019, 0.024))
	m.set_shader_parameter("rust_color", Color(0.165, 0.075, 0.038))
	m.set_shader_parameter("metallic_base", metal)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("tile_size", tile)
	m.set_shader_parameter("radial_mode", radial)
	m.set_shader_parameter("tread_strength", tread)
	return m


static func _pbr_glass(tint: Color, rim: Color, alpha := 0.28) -> ShaderMaterial:
	if _glass_shader == null:
		_glass_shader = load(GLASS_SHADER_PATH)
	var m := ShaderMaterial.new()
	m.shader = _glass_shader
	m.set_shader_parameter("tint_color", tint)
	m.set_shader_parameter("rim_color", rim)
	m.set_shader_parameter("base_alpha", alpha)
	return m


static func _aethel_logo_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/logos/aethel_global_mark.svg")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.55
	m.roughness = 0.36
	m.emission_enabled = true
	m.emission = Color(0.24, 0.34, 0.44)
	m.emission_energy_multiplier = 0.16
	m.render_priority = -2
	return m


static func _mats() -> void:
	_M = {
		"deck": _pbr_deck(Color(0.090, 0.098, 0.112), Color(0.128, 0.138, 0.152), 0.50, 0.64, 2.8, 0.85, 0.52),
		"table": _pbr_deck(Color(0.118, 0.128, 0.144), Color(0.156, 0.166, 0.184), 0.44, 0.68, 2.4, 1.0, 0.52),
		"wall": _pbr_metal(Color(0.092, 0.100, 0.114), 0.54, 0.70,
			{"panel": 0.14, "seam": 0.62, "grime": 0.64, "wear": 0.42, "bump": 0.56}),
		"shadow_wall": _pbr_metal(Color(0.30, 0.315, 0.335), 0.64, 0.28,
			{"panel": 0.12, "seam": 0.24, "grime": 0.22, "wear": 0.16, "bump": 0.18}),
		"wall_dark": _pbr_metal(Color(0.032, 0.038, 0.046), 0.46, 0.80,
			{"panel": 0.42, "seam": 0.48, "grime": 0.52, "wear": 0.44}),
		"steel": _pbr_metal(Color(0.26, 0.28, 0.31), 0.32, 0.88,
			{"panel": 0.60, "seam": 0.36, "brush": 0.52, "grime": 0.30, "wear": 0.55}),
		"steel_hot": _pbr_metal(Color(0.40, 0.42, 0.45), 0.26, 0.92,
			{"panel": 0.68, "seam": 0.28, "brush": 0.56, "grime": 0.22, "wear": 0.58}),
		"silver_metal": _pbr_metal(Color(0.54, 0.57, 0.62), 0.26, 0.88,
			{"panel": 0.22, "seam": 0.42, "brush": 0.48, "grime": 0.18, "wear": 0.46}),
		"hull": _pbr_metal(Color(0.088, 0.096, 0.110), 0.44, 0.76,
			{"panel": 0.24, "seam": 0.56, "grime": 0.54, "wear": 0.46}),
		"trim": _pbr_metal(Color(0.20, 0.22, 0.25), 0.34, 0.86,
			{"panel": 0.52, "seam": 0.38, "brush": 0.48, "grime": 0.34, "wear": 0.50}),
		"rust": _pbr_metal(Color(0.085, 0.062, 0.048), 0.74, 0.48,
			{"panel": 0.38, "seam": 0.44, "grime": 0.78, "dirt": Color(0.03, 0.02, 0.014)}),
		"paint": _pbr_metal(Color(0.18, 0.20, 0.23), 0.42, 0.78,
			{"panel": 0.55, "seam": 0.36, "grime": 0.42, "wear": 0.46}),
		"exec_hull": _pbr_metal(Color(0.064, 0.072, 0.088), 0.24, 0.90,
			{"panel": 0.16, "seam": 0.48, "brush": 0.44, "grime": 0.16, "wear": 0.56,
			"edge": Color(0.56, 0.62, 0.72)}),
		"ship_white": _pbr_metal(Color(0.48, 0.51, 0.56), 0.28, 0.84,
			{"panel": 0.20, "seam": 0.44, "brush": 0.42, "grime": 0.18, "wear": 0.48}),
		"canopy": _pbr_glass(Color(0.04, 0.08, 0.12), Color(0.42, 0.52, 0.64), 0.28),
		# 克制的真实工业灯材（去塑料感：低饱和、微弱辉光、配合暗金属灯罩）
		"amber": Kit.emissive(Color(0.58, 0.64, 0.72), 0.45, 0.28),
		"micro_amber": Kit.emissive(Color(0.82, 0.46, 0.16), 0.85, 0.22),
		"cyan": Kit.emissive(Color(0.32, 0.58, 0.74), 0.75, 0.24),
		"red_alarm": Kit.emissive(Color(1.0, 0.08, 0.04), 4.2, 0.14),
		"lamp": Kit.emissive(Color(0.84, 0.88, 0.94), 1.6, 0.16),
		"ship_strip": Kit.emissive(Color(0.96, 0.86, 0.68), 2.6, 0.18),
		"ship_console": Kit.emissive(Color(0.32, 0.68, 0.86), 1.8, 0.20),
		"ship_vent": Kit.emissive(Color(0.72, 0.34, 0.12), 0.60, 0.32),
		"ship_lens": Kit.emissive(Color(0.90, 0.94, 1.0), 1.45, 0.14),
		"ship_nav_r": Kit.emissive(Color(0.95, 0.14, 0.08), 1.5, 0.18),
		"ship_nav_w": Kit.emissive(Color(0.86, 0.92, 0.98), 1.4, 0.18),
		"interior_wall": _pbr_metal(Color(0.18, 0.20, 0.24), 0.58, 0.38,
			{"panel": 0.40, "seam": 0.30, "grime": 0.18, "wear": 0.20}),
		"oil": Kit.std(Color(0.025, 0.028, 0.034), 0.16, 0.32),
		"rubber": Kit.std(Color(0.024, 0.025, 0.028), 0.90, 0.0),
		"logo": _aethel_logo_mat(),
	}


# ================================================================== 深空环境
static func _environment(root: Node3D) -> void:
	if _sky_shader == null:
		_sky_shader = load(SKY_SHADER_PATH)
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = _sky_shader
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.15, 0.20, 0.26)
	env.ambient_light_energy = 0.16
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.92
	env.tonemap_white = 3.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.94

	env.glow_enabled = true
	env.glow_intensity = 0.72
	env.glow_strength = 0.95
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.014, 0.024, 0.038)
	env.fog_light_energy = 0.22
	env.fog_depth_begin = 90.0 * U
	env.fog_depth_end = 680.0 * U
	env.fog_density = 0.24
	env.fog_sky_affect = 0.0

	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 2.2

	var we := WorldEnvironment.new()
	we.name = "HangarEnvRig"
	we.environment = env
	root.add_child(we)


# ================================================================== 独立悬空圆形作战平台（大小不变：半径 21.5m）
static func _platform(root: Node3D) -> void:
	Geo.smooth_cylinder(root, PLAT_R * U, (PLAT_R - 1.2) * U, 1.8 * U, 96,
		Vector3(0.0, -0.90, 0.0) * U, _M["deck"])
	Kit.annulus(root, (PLAT_R - 1.3) * U, PLAT_R * U, 96, 0.03 * U, _M["steel_hot"])
	Geo.smooth_cylinder(root, 14.5 * U, 14.5 * U, 0.07 * U, 96,
		Vector3(0.0, 0.035, 0.0) * U, _M["table"])
	Kit.annulus(root, 14.2 * U, 14.6 * U, 96, 0.075 * U, _M["amber"])

	for i in 12:
		var a := TAU * float(i) / 12.0
		var d := Vector3(cos(a), 0.0, sin(a))
		_b(root, Vector3(0.55, 0.04, 9.5), d * 9.2 + Vector3(0.0, 0.04, 0.0), _M["wall_dark"],
			Vector3(0.0, -a + PI * 0.5, 0.0))
		var patch_r := 16.5 + float(i % 3) * 1.1
		_b(root, Vector3(2.4, 0.05, 1.6), d * patch_r + Vector3(0.0, 0.03, 0.0),
			_M["rust"] if i % 3 == 0 else _M["steel"], Vector3(0.0, -a, 0.0))
		# 低矮边缘系留桩（视觉提示悬崖边界，无空气墙）
		var edge_p := d * (PLAT_R - 0.55)
		_b(root, Vector3(0.55, 0.65, 0.55), edge_p + Vector3(0.0, 0.33, 0.0), _M["steel"])
		Geo.smooth_cylinder(root, 0.14 * U, 0.18 * U, 0.18 * U, 12,
			(edge_p + Vector3(0.0, 0.72, 0.0)) * U, _M["micro_amber"])
	for i in 32:
		var a := TAU * float(i) / 32.0
		var p := Vector3(cos(a) * (PLAT_R - 0.42), 0.045, sin(a) * (PLAT_R - 0.42))
		_b(root, Vector3(1.9, 0.035, 0.40), p, _M["paint"] if i % 2 == 0 else _M["rubber"],
			Vector3(0.0, -a + PI * 0.5, 0.0))
	_label(root, "DOCK 03 // ORBITAL PLATFORM", Vector3(0.0, 0.07, 15.8), 1.0, Color(0.62, 0.72, 0.82), -90.0)


# ================================================================== 平台下方深渊巨构（2x 尺度）
static func _abyss_structure(root: Node3D) -> void:
	Geo.smooth_cylinder(root, 6.8 * U, 4.6 * U, 84.0 * U, 36, Vector3(0.0, -43.0, 0.0) * U, _M["wall_dark"])
	for i in 12:
		var a := TAU * float(i) / 12.0
		var d := Vector3(cos(a), 0.0, sin(a))
		Kit.tube(root, (d * 5.2 + Vector3(0.0, -24.0, 0.0)) * U,
			(d * (PLAT_R - 1.0) + Vector3(0.0, -1.6, 0.0)) * U, 0.55 * U, _M["hull"])
		if i % 2 == 0:
			Geo.smooth_cylinder(root, 0.30 * U, 0.30 * U, 0.8 * U, 12,
				(d * 6.4 + Vector3(0.0, -16.0, 0.0)) * U, _M["red_alarm"])
	for sx: float in [-118.0, 118.0]:
		_b(root, Vector3(6.0, 8.0, 460.0), Vector3(sx, -56.0, -120.0), _M["wall_dark"])
		for rz in range(-320, 160, 48):
			_b(root, Vector3(4.0, 60.0, 4.4), Vector3(sx, -26.0, float(rz)), _M["hull"])


# ================================================================== 324m 宽 × 112m 高巨型船坞（2x 放大）
static func _hangar_shell(root: Node3D, wall_slots: Array, lamps: Array) -> void:
	var z_min := -360.0
	var z_max := 230.0
	var total_len := z_max - z_min
	var z_mid := (z_min + z_max) * 0.5

	for side: float in [-1.0, 1.0]:
		var wx: float = side * WALL_X
		# 1. 主舱壁（3 段重装甲巨壁）
		_b(root, Vector3(4.2, ROOF_H + 24.0, 160.0), Vector3(wx + side * 2.18, ROOF_H * 0.5 - 6.0, 0.0), _M["wall"])
		_b(root, Vector3(4.8, ROOF_H + 28.0, 280.0), Vector3(wx + side * 2.48, ROOF_H * 0.5 - 8.0, -220.0), _M["wall"])
		_b(root, Vector3(4.8, ROOF_H + 20.0, 152.0), Vector3(wx + side * 2.48, ROOF_H * 0.5 - 4.0, 156.0), _M["wall"])
		# 底部重度油污防撞钢裙墙
		_b(root, Vector3(2.2, 8.0, total_len), Vector3(wx - side * 1.1, 4.0, z_mid), _M["wall_dark"])
		# 细窄工业引导线
		_b(root, Vector3(0.32, 0.32, total_len - 8.0), Vector3(wx - side * 0.45, 8.2, z_mid), _M["cyan"])
		_b(root, Vector3(0.32, 0.30, total_len - 8.0), Vector3(wx - side * 0.45, ROOF_H - 12.0, z_mid), _M["amber"])

		# 2. 三层贯通黑/银金属检修栈桥（+X 侧 -56..+56m 留空给无遮挡投影巨墙 + 企业 Logo）
		for cy: float in [20.0, 48.0, 78.0]:
			if side > 0.0:
				_b(root, Vector3(7.5, 0.85, 300.0), Vector3(wx - side * 3.8, cy, -208.0), _M["trim"])
				_b(root, Vector3(0.28, 2.2, 300.0), Vector3(wx - side * 7.4, cy + 1.3, -208.0), _M["silver_metal"])
				_b(root, Vector3(7.5, 0.85, 170.0), Vector3(wx - side * 3.8, cy, 143.0), _M["trim"])
				_b(root, Vector3(0.28, 2.2, 170.0), Vector3(wx - side * 7.4, cy + 1.3, 143.0), _M["silver_metal"])
			else:
				_b(root, Vector3(7.5, 0.85, total_len - 12.0), Vector3(wx - side * 3.8, cy, z_mid), _M["trim"])
				_b(root, Vector3(0.28, 2.2, total_len - 12.0), Vector3(wx - side * 7.4, cy + 1.3, z_mid), _M["silver_metal"])

		# 3. 全舱高密度黑/银金属机械结构（+X 墙 -56..+56m 严格留空）
		for rz in range(-344, 224, 32):
			var zf := float(rz)
			if side > 0.0 and zf >= -56.0 and zf <= 56.0:
				continue
			_b(root, Vector3(7.2, ROOF_H + 22.0, 4.4), Vector3(wx - side * 3.66, (ROOF_H - 8.0) * 0.5, zf), _M["hull"])
			_b(root, Vector3(4.8, 3.8, 5.2), Vector3(wx - side * 4.4, 9.5, zf), _M["silver_metal"])
			_b(root, Vector3(4.8, 3.8, 5.2), Vector3(wx - side * 4.4, 92.0, zf), _M["silver_metal"])
			if rz < 200:
				for bay_y: float in [30.0, 62.0]:
					_b(root, Vector3(2.8, 13.0, 19.0), Vector3(wx - side * 1.43, bay_y, zf + 16.0), _M["wall_dark"])
					for lv in range(4):
						_b(root, Vector3(1.1, 0.65, 17.5), Vector3(wx - side * 2.9, bay_y - 4.2 + float(lv) * 2.8, zf + 16.0), _M["steel"], Vector3(0.0, 0.0, side * 0.30))
				if (rz / 32) % 2 == 0:
					for tz_off: float in [11.0, 21.0]:
						_cyl(root, 2.5, 2.5, 21.0, Vector3(wx - side * 5.0, 32.0, zf + tz_off), _M["silver_metal"], Vector3.ZERO, 16)
						_cyl(root, 2.75, 2.75, 0.9, Vector3(wx - side * 5.0, 26.0, zf + tz_off), _M["wall_dark"], Vector3.ZERO, 16)
						_cyl(root, 2.75, 2.75, 0.9, Vector3(wx - side * 5.0, 38.0, zf + tz_off), _M["wall_dark"], Vector3.ZERO, 16)
				else:
					_b(root, Vector3(5.6, 10.5, 14.5), Vector3(wx - side * 3.0, 32.0, zf + 16.0), _M["trim"])
					_b(root, Vector3(1.4, 6.2, 8.8), Vector3(wx - side * 5.8, 32.5, zf + 16.0), _M["oil"])
				for py: float in [15.0, 42.0, 72.0]:
					_cyl(root, 0.78, 0.78, 28.0, Vector3(wx - side * 2.4, py, zf + 16.0), _M["steel"], Vector3(PI * 0.5, 0.0, 0.0), 10)
				_b(root, Vector3(0.45, 15.0, 12.0), Vector3(wx - side * 0.6, 13.0, zf + 16.0), _M["oil"])

	# 4. +X 侧专设无遮挡银灰金属投影巨幕（x = +154.0m, z = -46..+46m, y = -4..+48m，底部覆盖至平台下方以确保 Sivi 完整投影！）
	var proj_x := WALL_X - 8.0
	_b(root, Vector3(2.0, 56.0, 96.0), Vector3(proj_x + 1.1, 22.0, 0.0), _M["shadow_wall"])
	_b(root, Vector3(10.0, 3.6, 98.0), Vector3(proj_x + 4.5, 51.0, 0.0), _M["steel"])
	_b(root, Vector3(10.0, 3.6, 98.0), Vector3(proj_x + 4.5, -6.5, 0.0), _M["steel"])
	# 巨型企业 Logo 直接置于无遮挡的 +X 投影巨墙上（清晰无任何管线/栈桥遮挡！）
	var q_logo_proj := _quad(root, Vector2(32.0, 32.0), Vector3(proj_x - 0.08, 25.0, 0.0), _M["logo"],
		Vector3(0.0, -PI * 0.5, 0.0))
	q_logo_proj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 对侧 -X 墙高处也留一枚无遮挡企业 Logo（凸出栈桥内侧）
	var q_logo_west := _quad(root, Vector2(32.0, 32.0), Vector3(-WALL_X + 8.2, 62.0, 70.0), _M["logo"],
		Vector3(0.0, PI * 0.5, 0.0))
	q_logo_west.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 注册唯一一侧 (+X) 的 WallShadow 投影槽：覆盖 y = -4..+48m，确保 Leviathan（含 8 触手）与 Sivi（y=0..1.8m）全部清晰投影！
	var inward_p := Vector3(-1.0, 0.0, 0.0)
	var wall_c := Vector3((proj_x - 0.14) * U, 22.0 * U, 0.0)
	wall_slots.append({
		"plane": Plane(inward_p, wall_c),
		"xform": Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3.UP, inward_p), wall_c),
		"size": Vector2(92.0 * U, 52.0 * U),
	})
	lamps.append(Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3.UP, -inward_p), Vector3(-(WALL_X - 14.0) * U, 26.0 * U, 0.0)))

	# 5. 顶部跨度 324m 巨型黑/银金属桁架天穹 + 实体重型装甲金属天花板
	for rz in range(-350, 232, 40):
		var zf := float(rz)
		_b(root, Vector3(WALL_X * 2.0 + 8.0, 4.2, 4.2), Vector3(0.0, ROOF_H, zf), _M["hull"])
		for sx: float in [-1.0, 1.0]:
			_b(root, Vector3(60.0, 3.4, 3.4), Vector3(sx * (WALL_X - 30.0), ROOF_H - 17.0, zf), _M["silver_metal"], Vector3(0.0, 0.0, sx * 0.44))
		if rz > 30 and rz % 80 == 0:
			_b(root, Vector3(WALL_X * 1.96, 4.6, 5.4), Vector3(0.0, ROOF_H - 8.5, zf), _M["steel"])

	for sx: float in [-120.0, -56.0, 0.0, 56.0, 120.0]:
		_b(root, Vector3(3.6, 3.6, total_len), Vector3(sx, ROOF_H + 2.2, z_mid), _M["trim"])
	# 实体装甲金属天花板顶盖（全封闭顶部，仅 +Z 闸门向外太空敞开）
	_b(root, Vector3(WALL_X * 2.0 + 18.0, 4.4, total_len + 8.0), Vector3(0.0, ROOF_H + 6.0, z_mid), _M["wall_dark"])
	for cz in range(-344, 224, 48):
		_b(root, Vector3(WALL_X * 1.92, 1.6, 22.0), Vector3(0.0, ROOF_H + 3.6, float(cz)), _M["hull"])
		for cx_p: float in [-88.0, 88.0]:
			_cyl(root, 1.4, 1.4, 44.0, Vector3(cx_p, ROOF_H - 2.4, float(cz)), _M["steel"], Vector3(PI * 0.5, 0.0, 0.0), 10)

	# 6. 外部太空发射巨型闸门框（位于 z = +230m，全部与侧墙固连，无悬浮结构）
	var gate_z := z_max
	_b(root, Vector3(WALL_X * 2.0 + 28.0, 15.0, 11.0), Vector3(0.0, ROOF_H + 4.0, gate_z), _M["hull"])
	_b(root, Vector3(WALL_X * 2.0 + 28.0, 8.5, 11.0), Vector3(0.0, -32.0, gate_z), _M["hull"])
	for sx: float in [-1.0, 1.0]:
		_b(root, Vector3(22.0, ROOF_H + 46.0, 13.0), Vector3(sx * (WALL_X + 4.0), 40.0, gate_z), _M["hull"])
		_b(root, Vector3(2.6, ROOF_H + 24.0, 2.6), Vector3(sx * (WALL_X - 8.0), 40.0, gate_z - 5.0), _M["silver_metal"])
		for gz in range(72, 220, 44):
			_b(root, Vector3(26.0, 2.4, 3.2), Vector3(sx * (WALL_X - 13.0), 6.0, float(gz)), _M["steel"])
			_b(root, Vector3(26.0, 2.0, 2.6), Vector3(sx * (WALL_X - 13.0), -3.5, float(gz)), _M["hull"], Vector3(0.0, 0.0, sx * 0.35))

	# 7. 最深处远端巨壁（z = -362m）
	_b(root, Vector3(WALL_X * 2.0 + 22.0, ROOF_H + 64.0, 6.0), Vector3(0.0, 44.0, -362.0), _M["wall_dark"])
	for bx_r in range(-144, 145, 48):
		_b(root, Vector3(5.2, ROOF_H + 56.0, 8.5), Vector3(float(bx_r), 44.0, -357.5), _M["hull"])


static func _energy_barrier(root: Node3D) -> Dictionary:
	var rig := Node3D.new()
	rig.name = "EnergyBarrierRig"
	root.add_child(rig)

	for side: float in [-1.0, 1.0]:
		_b(rig, Vector3(6.0, ROOF_H, 6.4), Vector3(side * (WALL_X - 3.15), ROOF_H * 0.5, BARRIER_Z), _M["steel"])
		_b(rig, Vector3(1.1, ROOF_H - 8.0, 1.1), Vector3(side * (WALL_X - 7.12), ROOF_H * 0.5, BARRIER_Z), _M["cyan"])

	if _barrier_shader == null:
		_barrier_shader = load(BARRIER_SHADER_PATH)
	var bmat := ShaderMaterial.new()
	bmat.shader = _barrier_shader
	bmat.set_shader_parameter("dissolve", 0.0)
	bmat.set_shader_parameter("opacity", 0.065)

	var quad := Kit.quad(rig, Vector2((WALL_X * 2.0 - 12.0) * U, (ROOF_H - 4.0) * U),
		Vector3(0.0, (ROOF_H - 4.0) * 0.5, BARRIER_Z) * U, bmat)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	return {"node": rig, "mesh": quad, "mat": bmat}


# ================================================================== 270m 巨型参数化逃生飞船（前后两半截独立结构 + 写实工业灯光 + 喷口锁定尾焰）
static func _escape_ship_bay(root: Node3D) -> Dictionary:
	var ship := Node3D.new()
	ship.name = "EscapeShipRig"
	ship.position = SHIP_POS_M * U
	ship.scale = Vector3.ONE * SHIP_SCALE
	ship.rotation = Vector3(0.02, 0.05, 0.0)
	root.add_child(ship)

	# 前后两半截以发动机舱前端 x = +26m 为斩断平面，战前无缝拼合，斩断后向两侧分离沉降！
	var front := Node3D.new()
	front.name = "ShipFrontHalf"
	ship.add_child(front)

	var rear := Node3D.new()
	rear.name = "ShipRearHalf"
	ship.add_child(rear)

	# 1a. 前半截参数化超椭圆主船体（-76m 舰首 -> +26m 斩断截面）
	var front_hull_secs := [
		[-76.0 * U,  0.4 * U,  0.4 * U,  0.0 * U, 2.0],
		[-68.0 * U,  3.8 * U,  2.8 * U,  0.2 * U, 2.2],
		[-56.0 * U,  9.2 * U,  5.8 * U,  0.4 * U, 2.5],
		[-42.0 * U, 14.5 * U,  8.8 * U,  0.5 * U, 2.8],
		[-24.0 * U, 17.5 * U, 10.6 * U,  0.4 * U, 3.0],
		[  0.0 * U, 18.2 * U, 11.2 * U,  0.2 * U, 3.0],
		[ 22.0 * U, 17.0 * U, 10.4 * U,  0.0 * U, 2.8],
		[ 26.0 * U, 16.4 * U, 10.0 * U,  0.0 * U, 2.7],
	]
	Geo.superellipse_loft(front, front_hull_secs, 28, Vector3.ZERO, _M["exec_hull"])
	# 前半截切口处内部金属隔舱封板（分离时露出暗钢断面）
	_cyl(front, 10.2, 10.2, 1.2, Vector3(25.4, 0.0, 0.0), _M["wall_dark"], Vector3(0.0, 0.0, PI * 0.5), 20)

	# 1b. 后半截参数化主船体（+26m 斩断截面 -> +60m 尾端）
	var rear_hull_secs := [
		[ 26.0 * U, 16.4 * U, 10.0 * U,  0.0 * U, 2.7],
		[ 38.0 * U, 14.2 * U,  9.0 * U,  0.0 * U, 2.6],
		[ 54.0 * U, 12.6 * U,  8.4 * U,  0.0 * U, 2.4],
		[ 60.0 * U,  9.8 * U,  7.2 * U,  0.0 * U, 2.2],
	]
	Geo.superellipse_loft(rear, rear_hull_secs, 28, Vector3.ZERO, _M["exec_hull"])
	_cyl(rear, 10.0, 10.0, 1.2, Vector3(26.6, 0.0, 0.0), _M["wall_dark"], Vector3(0.0, 0.0, PI * 0.5), 20)

	# 背部拉丝银色脊背（前后两段无缝衔接）
	var spine_front := [
		[-54.0 * U,  4.2 * U, 1.8 * U,  6.2 * U, 2.4],
		[-36.0 * U, 10.8 * U, 4.2 * U,  9.4 * U, 2.8],
		[-12.0 * U, 12.6 * U, 5.0 * U, 10.8 * U, 3.0],
		[ 14.0 * U, 11.8 * U, 4.6 * U, 10.2 * U, 2.8],
		[ 26.0 * U,  9.8 * U, 3.8 * U,  9.2 * U, 2.6],
	]
	Geo.superellipse_loft(front, spine_front, 24, Vector3.ZERO, _M["silver_metal"])
	var spine_rear := [
		[ 26.0 * U,  9.8 * U, 3.8 * U,  9.2 * U, 2.6],
		[ 32.0 * U,  8.5 * U, 3.2 * U,  8.6 * U, 2.4],
	]
	Geo.superellipse_loft(rear, spine_rear, 24, Vector3.ZERO, _M["silver_metal"])

	# 下腹部龙骨装甲曲面（前后两段）
	var keel_front := [
		[-52.0 * U,  4.8 * U, 2.2 * U, -5.8 * U, 2.2],
		[-20.0 * U, 11.2 * U, 4.0 * U, -9.8 * U, 2.6],
		[ 16.0 * U, 10.4 * U, 3.8 * U, -9.4 * U, 2.6],
		[ 26.0 * U,  9.2 * U, 3.4 * U, -8.8 * U, 2.5],
	]
	Geo.superellipse_loft(front, keel_front, 20, Vector3.ZERO, _M["wall_dark"])
	var keel_rear := [
		[ 26.0 * U,  9.2 * U, 3.4 * U, -8.8 * U, 2.5],
		[ 44.0 * U,  7.2 * U, 2.8 * U, -7.8 * U, 2.4],
	]
	Geo.superellipse_loft(rear, keel_rear, 20, Vector3.ZERO, _M["wall_dark"])

	# 2. 透明玻璃观景舷窗 + 真实照明内部内饰（挂在前半截）
	_b(front, Vector3(44.0, 0.65, 4.2), Vector3(-10.0, 1.2, 19.6), _M["interior_wall"])
	_b(front, Vector3(44.0, 0.65, 4.2), Vector3(-10.0, 6.6, 19.6), _M["steel"])
	_b(front, Vector3(44.0, 5.6, 0.5), Vector3(-10.0, 3.9, 17.8), _M["interior_wall"])
	_b(front, Vector3(0.7, 5.8, 4.2), Vector3(-32.0, 3.9, 19.6), _M["steel"])
	_b(front, Vector3(0.7, 5.8, 4.2), Vector3( 12.0, 3.9, 19.6), _M["steel"])
	for ix in range(-29, 10, 7):
		var xf := float(ix)
		_b(front, Vector3(0.50, 5.2, 3.8), Vector3(xf, 3.9, 19.6), _M["steel"])
		_b(front, Vector3(2.8, 1.25, 1.4), Vector3(xf + 3.5, 2.15, 19.4), _M["wall_dark"])
		_b(front, Vector3(1.8, 0.14, 0.55), Vector3(xf + 3.5, 2.84, 19.35), _M["ship_console"])
		_b(front, Vector3(3.6, 0.10, 0.26), Vector3(xf + 3.5, 6.22, 19.55), _M["ship_strip"])
	for cx_l: float in [-22.0, -10.0, 2.0]:
		var cabin_light := OmniLight3D.new()
		cabin_light.position = Vector3(cx_l, 4.4, 19.8) * U
		cabin_light.light_color = Color(0.98, 0.88, 0.72)
		cabin_light.light_energy = 11.5
		cabin_light.omni_range = 26.0 * U
		cabin_light.shadow_enabled = false
		front.add_child(cabin_light)
	var q_win := _quad(front, Vector2(44.0, 5.0), Vector3(-10.0, 3.9, 21.6), _M["canopy"])
	q_win.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_b(front, Vector3(45.0, 0.55, 0.7), Vector3(-10.0, 6.5, 21.6), _M["silver_metal"])
	_b(front, Vector3(45.0, 0.55, 0.7), Vector3(-10.0, 1.3, 21.6), _M["silver_metal"])
	for ix2 in range(-29, 12, 7):
		_b(front, Vector3(0.42, 5.2, 0.6), Vector3(float(ix2), 3.9, 21.65), _M["silver_metal"])

	# 2b. 顶部全景流线舰桥（挂在前半截）
	var bridge_secs := [
		[-28.0 * U, 4.5 * U, 2.0 * U, 15.2 * U, 2.4],
		[-18.0 * U, 8.6 * U, 4.6 * U, 17.2 * U, 2.8],
		[ -4.0 * U, 8.2 * U, 4.4 * U, 16.8 * U, 2.8],
		[  6.0 * U, 4.2 * U, 2.0 * U, 15.0 * U, 2.4],
	]
	Geo.superellipse_loft(front, bridge_secs, 20, Vector3.ZERO, _M["silver_metal"])
	_b(front, Vector3(16.0, 0.55, 3.6), Vector3(-12.0, 15.8, 9.2), _M["interior_wall"])
	_b(front, Vector3(16.0, 0.55, 3.6), Vector3(-12.0, 19.6, 9.2), _M["steel"])
	_b(front, Vector3(9.2, 1.05, 1.3), Vector3(-12.0, 16.6, 9.4), _M["wall_dark"])
	_b(front, Vector3(7.5, 0.16, 0.45), Vector3(-12.0, 17.22, 9.4), _M["ship_console"])
	_b(front, Vector3(11.0, 0.10, 0.28), Vector3(-12.0, 19.25, 9.4), _M["ship_strip"])
	var bridge_light := OmniLight3D.new()
	bridge_light.position = Vector3(-12.0, 18.0, 9.6) * U
	bridge_light.light_color = Color(0.92, 0.88, 0.78)
	bridge_light.light_energy = 12.0
	bridge_light.omni_range = 22.0 * U
	bridge_light.shadow_enabled = false
	front.add_child(bridge_light)
	var q_bwin := _quad(front, Vector2(16.0, 3.6), Vector3(-12.0, 17.7, 10.9), _M["canopy"])
	q_bwin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for bx_m in range(-19, -4, 5):
		_b(front, Vector3(0.36, 3.8, 0.5), Vector3(float(bx_m), 17.7, 10.95), _M["silver_metal"])

	# 3. 雷达锅、多天线阵列与精细航行灯（挂在前半截）
	var dish_prof := [
		[0.0 * U, 0.0 * U], [1.4 * U, 0.25 * U], [2.8 * U, 0.9 * U], [4.0 * U, 1.9 * U],
	]
	Geo.lathe(front, dish_prof, 20, Vector3(-6.0, 23.2, -1.5) * U, _M["silver_metal"], Vector3(0.35, 0.2, 0.45))
	_cyl(front, 0.28, 0.65, 14.0, Vector3(-10.0, 28.0, 0.0), _M["steel"], Vector3.ZERO, 10)
	_cyl(front, 0.14, 0.32, 10.5, Vector3(-15.5, 26.2, 3.2), _M["silver_metal"], Vector3(0.0, 0.0, 0.12), 8)
	_cyl(front, 0.12, 0.24, 9.0, Vector3(-2.0, 25.0, -3.5), _M["silver_metal"], Vector3(0.0, 0.0, -0.15), 8)
	_cyl(front, 0.10, 0.42, 12.0, Vector3(-80.0, 0.0, 0.0), _M["silver_metal"], Vector3(0.0, 0.0, PI * 0.5), 10)
	for cross_y: float in [24.0, 27.5, 31.0]:
		_b(front, Vector3(5.8, 0.28, 0.28), Vector3(-10.0, cross_y, 0.0), _M["silver_metal"])
	_cyl(front, 0.32, 0.38, 0.35, Vector3(-10.0, 35.1, 0.0), _M["wall_dark"], Vector3.ZERO, 10)
	_cyl(front, 0.20, 0.20, 0.22, Vector3(-10.0, 35.38, 0.0), _M["ship_nav_r"], Vector3.ZERO, 10)

	# 4. 参数化 NACA 翼型后掠主翼（前半截）+ 尾部稳定尾翼（后半截）
	for sz: float in [-1.0, 1.0]:
		Geo.airfoil_wing(front, 30.0 * U, 11.0 * U, 24.0 * U, 16.0 * U, 0.11, -2.5 * U, sz,
			Vector3(14.0, -1.8, sz * 15.5) * U, _M["ship_white"], 6, 14)
		Geo.chamfer_box(front, Vector3(11.0, 7.8, 1.2) * U, Vector3(20.0, 0.8, sz * 39.2) * U, _M["exec_hull"], 0.25 * U, Vector3(0.0, 0.0, -0.22))
		_b(front, Vector3(0.55, 0.45, 0.45), Vector3(16.0, 4.65, sz * 39.3), _M["wall_dark"])
		_b(front, Vector3(0.24, 0.24, 0.24), Vector3(15.7, 4.72, sz * 39.55), _M["ship_nav_w"] if sz > 0 else _M["ship_nav_r"])
	Geo.chamfer_box(rear, Vector3(22.0, 16.5, 2.2) * U, Vector3(44.0, 16.5, 0.0) * U, _M["exec_hull"], 0.55 * U, Vector3(0.0, 0.0, -0.32))
	Geo.chamfer_box(rear, Vector3(16.0, 2.2, 2.5) * U, Vector3(46.0, 22.8, 0.0) * U, _M["silver_metal"], 0.30 * U, Vector3(0.0, 0.0, -0.32))

	# 5. 推进器前方反应堆与主发动机舱（后半截 x = +28..+54m）
	for ex: float in [28.0, 36.0, 44.0, 52.0]:
		var ring_prof := [
			[10.2 * U, -1.2 * U], [11.6 * U, -0.6 * U], [11.6 * U, 0.6 * U], [10.2 * U, 1.2 * U],
		]
		Geo.lathe(rear, ring_prof, 24, Vector3(ex, 0.0, 0.0) * U, _M["silver_metal"], Vector3(0.0, 0.0, PI * 0.5))
		_cyl(rear, 9.6, 9.6, 1.4, Vector3(ex + 3.4, 0.0, 0.0), _M["wall_dark"], Vector3(0.0, 0.0, PI * 0.5), 24)
		_cyl(rear, 9.75, 9.75, 0.22, Vector3(ex + 3.4, 0.0, 0.0), _M["ship_vent"], Vector3(0.0, 0.0, PI * 0.5), 24)
	for sz: float in [-1.0, 1.0]:
		_b(rear, Vector3(30.0, 0.85, 0.85), Vector3(41.0, 7.2, sz * 12.8), _M["steel"])
		_b(rear, Vector3(30.0, 0.85, 0.85), Vector3(41.0, -7.2, sz * 12.8), _M["steel"])
		for tx in range(28, 55, 8):
			_b(rear, Vector3(0.75, 14.8, 0.75), Vector3(float(tx), 0.0, sz * 12.8), _M["silver_metal"])
			_b(rear, Vector3(0.55, 16.5, 0.55), Vector3(float(tx) + 4.0, 0.0, sz * 12.8), _M["steel"], Vector3(0.0, 0.0, 0.48))
			_b(rear, Vector3(0.55, 16.5, 0.55), Vector3(float(tx) + 4.0, 0.0, sz * 12.8), _M["steel"], Vector3(0.0, 0.0, -0.48))

	# 6. 写实嵌入式云台探照灯（挂在前半截）
	for sl_pos: Vector3 in [Vector3(-48.0, -4.5, 10.5), Vector3(18.0, -6.5, 14.5)]:
		_cyl(front, 0.95, 1.15, 2.0, sl_pos, _M["wall_dark"], Vector3(PI * 0.5, 0.0, 0.0), 14)
		_cyl(front, 0.72, 0.72, 0.14, sl_pos + Vector3(0.0, 0.0, 0.95), _M["ship_lens"], Vector3(PI * 0.5, 0.0, 0.0), 14)
		var sl := SpotLight3D.new()
		sl.position = (sl_pos + Vector3(0.0, 0.0, 1.4)) * U
		sl.look_at_from_position(sl.position, Vector3(sl_pos.x * 0.35, -18.0, 130.0) * U, Vector3.UP)
		sl.light_color = Color(0.86, 0.92, 1.0)
		sl.light_energy = 16.0
		sl.spot_range = 160.0 * U
		sl.spot_angle = 20.0
		sl.shadow_enabled = false
		front.add_child(sl)

	# 7. 尾部 4 联参数化拉瓦尔钟形主推进器喷管（挂在后半截）
	var nozzle_offs := [
		Vector3(62.0, 5.8, 8.2),
		Vector3(62.0, 5.8, -8.2),
		Vector3(62.0, -5.8, 8.2),
		Vector3(62.0, -5.8, -8.2),
	]
	var bell_prof := [
		[3.2 * U, 0.0 * U], [2.6 * U, 2.2 * U], [4.2 * U, 6.5 * U], [5.8 * U, 12.0 * U], [6.1 * U, 13.2 * U],
	]
	for noff: Vector3 in nozzle_offs:
		Geo.lathe(rear, bell_prof, 22, noff * U, _M["steel_hot"], Vector3(0.0, 0.0, -PI * 0.5))
		_cyl(rear, 3.2, 3.2, 1.0, noff + Vector3(5.8, 0.0, 0.0), _M["wall_dark"], Vector3(0.0, 0.0, -PI * 0.5), 18)

	# 8. 可点火推进器尾焰组（每个喷口以喷口端面为原点建 PlumePivot，缩放只沿轴向伸长，绝不前后位移或与飞船分体！）
	var plumes := Node3D.new()
	plumes.name = "ShipThrusterPlumesRig"
	plumes.visible = false
	rear.add_child(plumes)
	if _thruster_shader == null:
		_thruster_shader = load(THRUSTER_SHADER_PATH)
	var outer_flame_mat := ShaderMaterial.new()
	outer_flame_mat.shader = _thruster_shader
	outer_flame_mat.set_shader_parameter("core_color", Vector3(1.0, 0.74, 0.22))
	outer_flame_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.26, 0.03))
	outer_flame_mat.set_shader_parameter("intensity", 3.0)
	outer_flame_mat.set_shader_parameter("speed", 6.5)
	var inner_flame_mat := ShaderMaterial.new()
	inner_flame_mat.shader = _thruster_shader
	inner_flame_mat.set_shader_parameter("core_color", Vector3(1.0, 0.96, 0.72))
	inner_flame_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.56, 0.10))
	inner_flame_mat.set_shader_parameter("intensity", 4.2)
	inner_flame_mat.set_shader_parameter("speed", 9.0)
	var core_glow := Kit.emissive(Color(1.0, 0.48, 0.10), 6.5, 0.12)
	var rad_p := 5.6
	var plen := 35.0
	for n_i in nozzle_offs.size():
		var noff: Vector3 = nozzle_offs[n_i]
		# 燃烧室内核盘：内嵌在喷管内膛深处，绝不浮在喷管前面
		var dm := CylinderMesh.new()
		dm.top_radius = rad_p * 0.72 * U
		dm.bottom_radius = rad_p * 0.72 * U
		dm.height = 0.8 * U
		dm.radial_segments = 18
		var dmi := MeshInstance3D.new()
		dmi.mesh = dm
		dmi.material_override = core_glow
		dmi.position = (noff + Vector3(11.2, 0.0, 0.0)) * U
		dmi.rotation = Vector3(0.0, 0.0, -PI * 0.5)
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plumes.add_child(dmi)

		# 喷口锚定枢轴（原点精确钉在喷管出口 x = noff.x + 13.2m）
		var piv := Node3D.new()
		piv.name = "PlumePivot%d" % n_i
		piv.position = (noff + Vector3(13.2, 0.0, 0.0)) * U
		plumes.add_child(piv)

		var om := CylinderMesh.new()
		om.top_radius = rad_p * 0.04 * U
		om.bottom_radius = rad_p * 0.86 * U
		om.height = plen * U
		om.radial_segments = 20
		var omi := MeshInstance3D.new()
		omi.mesh = om
		omi.material_override = outer_flame_mat
		omi.position = Vector3(plen * 0.5, 0.0, 0.0) * U
		omi.rotation = Vector3(0.0, 0.0, -PI * 0.5)
		omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piv.add_child(omi)

		var im := CylinderMesh.new()
		im.top_radius = rad_p * 0.02 * U
		im.bottom_radius = rad_p * 0.48 * U
		im.height = (plen * 0.58) * U
		im.radial_segments = 16
		var imi := MeshInstance3D.new()
		imi.mesh = im
		imi.material_override = inner_flame_mat
		imi.position = Vector3(plen * 0.29, 0.0, 0.0) * U
		imi.rotation = Vector3(0.0, 0.0, -PI * 0.5)
		imi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piv.add_child(imi)

	var thrust_l := OmniLight3D.new()
	thrust_l.position = Vector3(92.0, 0.0, 0.0) * U
	thrust_l.light_color = Color(1.0, 0.44, 0.10)
	thrust_l.light_energy = 42.0
	thrust_l.omni_range = 135.0 * U
	thrust_l.shadow_enabled = false
	plumes.add_child(thrust_l)

	# 9. 固定飞船的巨型金属悬臂夹爪 + 牵引能量束（锚固到 ±162m 巨壁）
	var clamps := Node3D.new()
	clamps.name = "ShipClampsRig"
	root.add_child(clamps)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(0.24, 0.68, 0.88, 0.24)
	beam_mat.emission_enabled = true
	beam_mat.emission = Color(0.18, 0.60, 0.84)
	beam_mat.emission_energy_multiplier = 1.6
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for sx: float in [-1.0, 1.0]:
		for bz: float in [-215.0, -268.0]:
			_b(clamps, Vector3(28.0, 5.2, 5.2), Vector3(sx * (WALL_X - 15.0), 38.0, bz), _M["steel"], Vector3(0.0, 0.0, -sx * 0.12))
			_cyl(clamps, 1.6, 2.0, 38.0, Vector3(sx * (WALL_X - 42.0), 36.0, bz), beam_mat, Vector3(0.0, 0.0, PI * 0.5), 14)

	return {"ship": ship, "front": front, "rear": rear, "clamps": clamps, "plumes": plumes}


static func _maintenance_drones(root: Node3D) -> Array:
	var drones: Array = []
	var specs := [
		{"c": Vector3(-76.0, 32.0, -118.0), "r": 22.0, "sp": 0.36, "ph": 0.0},
		{"c": Vector3(78.0, 42.0, -148.0), "r": 24.0, "sp": -0.32, "ph": 1.8},
		{"c": Vector3(-68.0, 54.0, -196.0), "r": 26.0, "sp": 0.28, "ph": 3.4},
		{"c": Vector3(72.0, 28.0, -206.0), "r": 24.0, "sp": -0.40, "ph": 5.1},
	]
	for idx in specs.size():
		var sp: Dictionary = specs[idx]
		var dr := Node3D.new()
		dr.name = "MaintDroneRig%d" % idx
		dr.position = (sp["c"] as Vector3) * U
		root.add_child(dr)
		var sph := SphereMesh.new()
		sph.radius = 1.6 * U
		sph.height = 3.2 * U
		sph.radial_segments = 20
		sph.rings = 12
		var mi := MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = _M["steel_hot"]
		dr.add_child(mi)
		Kit.torus(dr, 2.0 * U, 0.22 * U, Vector3.ZERO, _M["paint"], 20)
		Geo.smooth_cylinder(dr, 0.32 * U, 0.32 * U, 2.8 * U, 10,
			Vector3(0.0, -1.5, 1.1) * U, _M["steel"], Vector3(0.55, 0.0, 0.0))
		Geo.smooth_cylinder(dr, 0.36 * U, 0.36 * U, 0.30 * U, 10,
			Vector3(0.0, 0.28, 1.55) * U, _M["micro_amber"], Vector3(PI * 0.5, 0.0, 0.0))
		drones.append({"node": dr, "center": (sp["c"] as Vector3) * U, "r": float(sp["r"]) * U,
			"sp": float(sp["sp"]), "ph": float(sp["ph"])})
	return drones


# ================================================================== 一/二阶段动态灯光组
static func _lighting(root: Node3D) -> Dictionary:
	var p1 := Node3D.new()
	p1.name = "Phase1LightsRig"
	root.add_child(p1)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.72, 0.82, 0.96)
	sun.light_energy = 0.45
	sun.rotation_degrees = Vector3(-48.0, 26.0, 0.0)
	p1.add_child(sun)

	for lx: float in [-86.0, 0.0, 86.0]:
		for lz: float in [-24.0, 20.0]:
			_b(p1, Vector3(8.5, 0.8, 2.2), Vector3(lx, ROOF_H - 2.0, lz), _M["wall_dark"])
			var lmp := _b(p1, Vector3(7.4, 0.20, 1.4), Vector3(lx, ROOF_H - 2.55, lz), _M["lamp"])
			lmp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ol := OmniLight3D.new()
			ol.position = Vector3(lx, ROOF_H - 6.0, lz) * U
			ol.light_color = Color(0.82, 0.90, 1.0)
			ol.light_energy = 16.0
			ol.omni_range = 175.0 * U
			ol.omni_attenuation = 0.72
			ol.shadow_enabled = false
			p1.add_child(ol)

	# 船坞深处泊位常驻环境/泛光照明（全程常亮，专照 270m 逃生飞船，射程严格止于 z=-90m 之前，绝不照亮战斗平台！）
	var ship_bay_lights := Node3D.new()
	ship_bay_lights.name = "ShipBayLightsRig"
	root.add_child(ship_bay_lights)
	for sp_cfg in [
		{"p": Vector3(-110.0, 88.0, -155.0), "t": Vector3(-55.0, 34.0, -242.0), "e": 72.0, "c": Color(0.76, 0.86, 0.98)},
		{"p": Vector3(   0.0, 96.0, -150.0), "t": Vector3(  0.0, 38.0, -242.0), "e": 82.0, "c": Color(0.84, 0.90, 0.98)},
		{"p": Vector3( 110.0, 88.0, -155.0), "t": Vector3( 65.0, 34.0, -242.0), "e": 76.0, "c": Color(0.86, 0.88, 0.94)},
		{"p": Vector3(   0.0, 14.0, -158.0), "t": Vector3(  0.0, 32.0, -238.0), "e": 48.0, "c": Color(0.70, 0.82, 0.96)},
	]:
		var bsl := SpotLight3D.new()
		bsl.position = (sp_cfg["p"] as Vector3) * U
		bsl.look_at_from_position(bsl.position, (sp_cfg["t"] as Vector3) * U, Vector3.UP)
		bsl.light_color = sp_cfg["c"]
		bsl.light_energy = float(sp_cfg["e"])
		bsl.spot_range = 175.0 * U
		bsl.spot_angle = 44.0
		bsl.spot_attenuation = 0.48
		bsl.shadow_enabled = false
		ship_bay_lights.add_child(bsl)
	for ox: float in [-85.0, 85.0]:
		var bay_o := OmniLight3D.new()
		bay_o.position = Vector3(ox, 56.0, -242.0) * U
		bay_o.light_color = Color(0.74, 0.84, 0.96)
		bay_o.light_energy = 26.0
		bay_o.omni_range = 128.0 * U
		bay_o.omni_attenuation = 0.75
		bay_o.shadow_enabled = false
		ship_bay_lights.add_child(bay_o)

	# 二阶段灯光组：平台区域常规灯全灭，留一盏自 -X 侧打向 +X 投影巨墙的单向聚光灯 + 高亮脉冲红色警报灯！
	var p2 := Node3D.new()
	p2.name = "Phase2LightsRig"
	p2.visible = false
	root.add_child(p2)

	var spot := SpotLight3D.new()
	spot.name = "Phase2Spot"
	spot.position = Vector3(-(WALL_X - 14.0), 22.0, 0.0) * U
	spot.look_at_from_position(spot.position, Vector3(WALL_X - 8.0, 20.0, 0.0) * U, Vector3.UP)
	spot.light_color = Color(1.0, 0.86, 0.76)
	spot.light_energy = 18.0
	spot.spot_range = 460.0 * U
	spot.spot_angle = 19.0
	spot.spot_attenuation = 0.38
	spot.shadow_enabled = false
	p2.add_child(spot)

	var alarms: Array = []
	for side: float in [-1.0, 1.0]:
		for az: float in [-42.0, 0.0, 42.0]:
			var al := OmniLight3D.new()
			al.position = Vector3(side * (WALL_X - 6.0), 20.0, az) * U
			al.light_color = Color(1.0, 0.06, 0.03)
			al.light_energy = 14.0
			al.omni_range = 72.0 * U
			al.shadow_enabled = false
			p2.add_child(al)
			Geo.smooth_cylinder(p2, 0.85 * U, 0.85 * U, 2.2 * U, 12,
				Vector3(side * (WALL_X - 3.2), 20.0, az) * U, _M["red_alarm"])
			alarms.append(al)

	return {"p1": p1, "p2": p2, "alarms": alarms, "spot": spot}


static func _cyl(parent: Node3D, top_r: float, bot_r: float, h: float, pos: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO, segs: int = 16) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = top_r * U
	cm.bottom_radius = bot_r * U
	cm.height = h * U
	cm.radial_segments = segs
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos * U
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _quad(parent: Node3D, sz: Vector2, pos: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var qm := QuadMesh.new()
	qm.size = sz * U
	var mi := MeshInstance3D.new()
	mi.mesh = qm
	mi.material_override = mat
	mi.position = pos * U
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _b(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var s := size * U
	var mdim := minf(s.x, minf(s.y, s.z))
	if mdim >= 0.24:
		return Geo.chamfer_box(parent, s, pos * U, mat, minf(mdim * 0.12, 0.22), rot)
	return Kit.box(parent, s, pos * U, mat, rot)


static func _label(parent: Node3D, txt: String, pos: Vector3, size: float, col: Color,
		pitch := -90.0, rot := Vector3.ZERO) -> void:
	var lab := Label3D.new()
	lab.text = txt
	lab.font_size = 64
	lab.pixel_size = 0.0024 * size
	lab.modulate = col
	lab.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lab.no_depth_test = false
	lab.position = pos * U
	lab.rotation_degrees = Vector3(pitch, 0.0, 0.0) + rot
	parent.add_child(lab)
