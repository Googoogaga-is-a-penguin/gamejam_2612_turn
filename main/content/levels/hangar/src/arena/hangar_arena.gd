extends RefCounted
## 三号船坞（最终关 · 自由号轨道巨型半开放船坞）—— 3x 宏阔尺度 + 写实精细机械结构。
##
## 空间格局（从内到外沿 Z 轴，真实米 × U 换算为世界单位）：
##   船坞总宽 162 m（x = ±81 m）、净高 56 m；
##   z = -175..-65 m : 深渊上方悬空泊位 —— 巨型企业逃生飞船（长 145m × 宽 72m × 高 46m，几乎填满整个船坞宽度），
##                     由 8 道牵引能量束、6 座巨型多关节泊位机械臂与巡航检修机器人固定；
##   z = -24.0 m     : 若隐若现的半透明波动六边形能量屏障（高透光，清晰透出后方 145m 逃生飞船）；
##   z = -21.5..+21.5: 独立悬空圆形作战平台（半径 21.5 m ≤ 1.5x Boss 臂展），下方为无底深渊；
##   z > +34 m       : 船坞外侧完全敞开面向近地轨道太空（繁星 + 地球蓝弧大气层）。

const Kit := preload("res://src/arena/kit.gd")
const Geo := preload("res://hangar/src/arena/hangar_geo.gd")
const U := 1.0 / 0.547
const BALL := 1.2

const PLAT_R := 21.5
const WALL_X := 81.0
const ROOF_H := 56.0
const BARRIER_Z := -24.0
const SHIP_POS_M := Vector3(0.0, 18.0, -128.0)
const SPAWN_M := Vector3(0.0, 0.0, 17.5)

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
		"walls_obstacles": true,
		"walls_sight": false,
		"cover_obstacles": true,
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

	_platform_bounds(walls, cover)

	var bounds := AABB(
		Vector3(-PLAT_R * U, 0.0, -PLAT_R * U),
		Vector3(PLAT_R * 2.0 * U, ROOF_H * U, PLAT_R * 2.0 * U))

	var spawn := Transform3D(Basis.IDENTITY, SPAWN_M * U)

	return {
		"node": root,
		"kind": "hangar",
		"name_cn": "三号船坞",
		"hint": "一阶段右键格挡触手后反击斩断；二阶段熄灯后勿直视红核，观察墙面影子迎击。",
		"floor_y": 0.0,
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


static func _pbr_glass(tint: Color, rim: Color, alpha := 0.34) -> ShaderMaterial:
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
	m.metallic = 0.65
	m.roughness = 0.32
	m.emission_enabled = true
	m.emission = Color(0.28, 0.46, 0.58)
	m.emission_energy_multiplier = 0.32
	return m

static func _mats() -> void:
	_M = {
		"deck": _pbr_deck(Color(0.138, 0.150, 0.166), Color(0.184, 0.194, 0.212), 0.56, 0.48, 2.8, 0.85, 0.48),
		"table": _pbr_deck(Color(0.172, 0.184, 0.200), Color(0.220, 0.232, 0.248), 0.48, 0.56, 2.4, 1.0, 0.50),
		"wall": _pbr_metal(Color(0.165, 0.178, 0.198), 0.60, 0.38,
			{"panel": 0.18, "seam": 0.58, "grime": 0.56, "wear": 0.34, "bump": 0.52}),
		"shadow_wall": _pbr_metal(Color(0.240, 0.254, 0.274), 0.68, 0.22,
			{"panel": 0.16, "seam": 0.36, "grime": 0.38, "wear": 0.22, "bump": 0.30}),
		"wall_dark": _pbr_metal(Color(0.052, 0.060, 0.072), 0.52, 0.58,
			{"panel": 0.45, "seam": 0.44, "grime": 0.42, "wear": 0.38}),
		"steel": _pbr_metal(Color(0.245, 0.265, 0.290), 0.36, 0.82,
			{"panel": 0.65, "seam": 0.34, "brush": 0.44, "grime": 0.32, "wear": 0.50}),
		"steel_hot": _pbr_metal(Color(0.330, 0.344, 0.360), 0.30, 0.88,
			{"panel": 0.72, "seam": 0.28, "brush": 0.48, "grime": 0.24, "wear": 0.54}),
		"hull": _pbr_metal(Color(0.152, 0.166, 0.186), 0.50, 0.56,
			{"panel": 0.26, "seam": 0.54, "grime": 0.48, "wear": 0.42}),
		"rust": _pbr_metal(Color(0.160, 0.092, 0.058), 0.72, 0.38,
			{"panel": 0.38, "seam": 0.40, "grime": 0.72, "dirt": Color(0.05, 0.025, 0.014)}),
		"paint": _pbr_metal(Color(0.550, 0.380, 0.068), 0.54, 0.26,
			{"panel": 0.65, "seam": 0.34, "grime": 0.42, "wear": 0.40}),
		"exec_hull": _pbr_metal(Color(0.072, 0.082, 0.102), 0.26, 0.86,
			{"panel": 0.14, "seam": 0.46, "brush": 0.38, "grime": 0.12, "wear": 0.54,
			"edge": Color(0.52, 0.60, 0.72)}),
		"exec_white": _pbr_metal(Color(0.74, 0.77, 0.82), 0.28, 0.52,
			{"panel": 0.18, "seam": 0.38, "brush": 0.26, "grime": 0.10, "wear": 0.36}),
		"exec_gold": _pbr_metal(Color(0.82, 0.62, 0.25), 0.22, 0.94,
			{"panel": 0.34, "seam": 0.24, "brush": 0.48, "grime": 0.06, "wear": 0.54,
			"edge": Color(1.0, 0.88, 0.58)}),
		"canopy": _pbr_glass(Color(0.08, 0.22, 0.38), Color(0.85, 0.72, 0.40), 0.46),
		"amber": Kit.emissive(Color(0.98, 0.62, 0.10), 1.7, 0.16),
		"cyan": Kit.emissive(Color(0.28, 0.84, 1.0), 2.2, 0.14),
		"red_alarm": Kit.emissive(Color(1.0, 0.10, 0.06), 3.6, 0.14),
		"lamp": Kit.emissive(Color(0.84, 0.92, 1.0), 2.8, 0.10),
		"warm": Kit.emissive(Color(1.0, 0.80, 0.48), 2.4, 0.12),
		"rubber": Kit.std(Color(0.028, 0.028, 0.032), 0.90, 0.0),
		"trim": _pbr_metal(Color(0.245, 0.265, 0.290), 0.36, 0.82,
			{"panel": 0.65, "seam": 0.34, "brush": 0.44, "grime": 0.32, "wear": 0.50}),
		"ship_hull": _pbr_metal(Color(0.072, 0.082, 0.102), 0.26, 0.86,
			{"panel": 0.14, "seam": 0.46, "brush": 0.38, "grime": 0.12, "wear": 0.54,
			"edge": Color(0.52, 0.60, 0.72)}),
		"ship_white": _pbr_metal(Color(0.76, 0.80, 0.86), 0.28, 0.52,
			{"panel": 0.18, "seam": 0.38, "brush": 0.26, "grime": 0.10, "wear": 0.36}),
		"ship_win": Kit.emissive(Color(1.0, 0.86, 0.54), 3.6, 0.12),
		"oil": Kit.std(Color(0.032, 0.036, 0.042), 0.18, 0.25),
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
	env.ambient_light_color = Color(0.16, 0.21, 0.28)
	env.ambient_light_energy = 0.42
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 3.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.96

	env.glow_enabled = true
	env.glow_intensity = 0.85
	env.glow_strength = 1.05
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 0.92
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.018, 0.034, 0.052)
	env.fog_light_energy = 0.30
	env.fog_depth_begin = 55.0 * U
	env.fog_depth_end = 360.0 * U
	env.fog_density = 0.28
	env.fog_sky_affect = 0.0

	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 2.2

	var we := WorldEnvironment.new()
	we.name = "HangarEnvRig"
	we.environment = env
	root.add_child(we)


# ================================================================== 独立悬空圆形作战平台（战损细节）
static func _platform(root: Node3D) -> void:
	Geo.smooth_cylinder(root, PLAT_R * U, (PLAT_R - 1.2) * U, 1.8 * U, 96,
		Vector3(0.0, -0.90, 0.0) * U, _M["deck"])
	Kit.annulus(root, (PLAT_R - 1.3) * U, PLAT_R * U, 96, 0.03 * U, _M["steel_hot"])
	Geo.smooth_cylinder(root, 14.5 * U, 14.5 * U, 0.07 * U, 96,
		Vector3(0.0, 0.035, 0.0) * U, _M["table"])
	Kit.annulus(root, 14.2 * U, 14.6 * U, 96, 0.075 * U, _M["amber"])

	# 战损感地面补丁板、排水格栅、电缆槽与外圈防撞系留柱
	for i in 12:
		var a := TAU * float(i) / 12.0
		var d := Vector3(cos(a), 0.0, sin(a))
		_b(root, Vector3(0.55, 0.04, 9.5), d * 9.2 + Vector3(0.0, 0.04, 0.0), _M["wall_dark"],
			Vector3(0.0, -a + PI * 0.5, 0.0))
		# 铆接维修补丁板（高低错落打破完美平面）
		var patch_r := 16.5 + float(i % 3) * 1.1
		_b(root, Vector3(2.4, 0.05, 1.6), d * patch_r + Vector3(0.0, 0.03, 0.0),
			_M["rust"] if i % 3 == 0 else _M["steel"], Vector3(0.0, -a, 0.0))
		# 平台边缘倒角护栏立柱 + 警示灯 + 外挂管线盒
		var edge_p := d * (PLAT_R - 0.55)
		_b(root, Vector3(0.55, 0.95, 0.55), edge_p + Vector3(0.0, 0.48, 0.0), _M["steel"])
		Geo.smooth_cylinder(root, 0.15 * U, 0.20 * U, 0.24 * U, 16,
			(edge_p + Vector3(0.0, 1.05, 0.0)) * U, _M["amber"])
	for i in 32:
		var a := TAU * float(i) / 32.0
		var p := Vector3(cos(a) * (PLAT_R - 0.42), 0.045, sin(a) * (PLAT_R - 0.42))
		_b(root, Vector3(1.9, 0.035, 0.40), p, _M["paint"] if i % 2 == 0 else _M["rubber"],
			Vector3(0.0, -a + PI * 0.5, 0.0))
	_label(root, "DOCK 03 // ORBITAL PLATFORM", Vector3(0.0, 0.07, 15.8), 1.0, Color(0.62, 0.72, 0.82), -90.0)


# ================================================================== 平台下方百米深渊结构
static func _abyss_structure(root: Node3D) -> void:
	Geo.smooth_cylinder(root, 6.8 * U, 4.6 * U, 48.0 * U, 36, Vector3(0.0, -25.0, 0.0) * U, _M["wall_dark"])
	for i in 12:
		var a := TAU * float(i) / 12.0
		var d := Vector3(cos(a), 0.0, sin(a))
		Kit.tube(root, (d * 5.2 + Vector3(0.0, -20.0, 0.0)) * U,
			(d * (PLAT_R - 1.0) + Vector3(0.0, -1.6, 0.0)) * U, 0.55 * U, _M["hull"])
		if i % 2 == 0:
			Geo.smooth_cylinder(root, 0.30 * U, 0.30 * U, 0.8 * U, 12,
				(d * 6.4 + Vector3(0.0, -14.0, 0.0)) * U, _M["red_alarm"])
	# 深渊两侧横向巨型龙骨与悬空线缆
	for sx: float in [-58.0, 58.0]:
		_b(root, Vector3(3.4, 4.5, 220.0), Vector3(sx, -30.0, -82.0), _M["wall_dark"])
		for rz in range(-170, 30, 24):
			_b(root, Vector3(2.2, 34.0, 2.4), Vector3(sx, -14.0, float(rz)), _M["hull"])


# ================================================================== 162m 宽半开放太空船坞巨构与精细壁面机械
static func _hangar_shell(root: Node3D, wall_slots: Array, lamps: Array) -> void:
	# 船坞向外部太空大幅延伸至 +115m（平台外侧留出近 95m 巨型发射通道，不再平台外面直接就是太空）
	var z_min := -185.0
	var z_max := 115.0
	var total_len := z_max - z_min
	var z_mid := (z_min + z_max) * 0.5

	for side: float in [-1.0, 1.0]:
		var wx: float = side * WALL_X
		# 1. 主舱壁（作战区投影壁 + 深处泊位壁 + 外部延伸发射通道巨壁）
		_b(root, Vector3(2.4, ROOF_H, 74.0), Vector3(wx + side * 1.2, ROOF_H * 0.5, 4.0), _M["shadow_wall"])
		_b(root, Vector3(2.8, ROOF_H + 14.0, 152.0), Vector3(wx + side * 1.4, (ROOF_H + 14.0) * 0.5 - 6.0, -109.0), _M["wall"])
		_b(root, Vector3(2.8, ROOF_H + 6.0, 78.0), Vector3(wx + side * 1.4, (ROOF_H + 6.0) * 0.5 - 2.0, 78.0), _M["wall"])
		# 底部重度油污防撞裙墙贯穿全舱（-185m..+115m）
		_b(root, Vector3(1.1, 4.8, total_len), Vector3(wx - side * 0.55, 2.4, z_mid), _M["rust"])
		# 三层贯通青/琥珀引导侧灯带（一直延伸到 +112m 外口）
		_b(root, Vector3(0.38, 0.50, total_len - 4.0), Vector3(wx - side * 0.25, 4.8, z_mid), _M["cyan"])
		_b(root, Vector3(0.38, 0.50, total_len - 4.0), Vector3(wx - side * 0.25, 19.5, z_mid), _M["amber"])
		_b(root, Vector3(0.38, 0.50, total_len - 4.0), Vector3(wx - side * 0.25, 34.5, z_mid), _M["amber"])
		_b(root, Vector3(0.38, 0.55, total_len - 4.0), Vector3(wx - side * 0.25, 49.5, z_mid), _M["cyan"])

		# 2. 三层贯通金属检修栈桥 + 扶手栏杆（能量护盾外侧 -32m..+110m 玩家主视野区完整覆盖！）
		for cy: float in [11.5, 25.5, 40.0]:
			_b(root, Vector3(4.2, 0.45, total_len - 8.0), Vector3(wx - side * 2.1, cy, z_mid), _M["trim"])
			_b(root, Vector3(0.16, 1.35, total_len - 8.0), Vector3(wx - side * 4.1, cy + 0.85, z_mid), _M["wall_dark"])
			# 栈桥斜撑三角支架
			for rz_b in range(-170, 112, 16):
				_b(root, Vector3(3.8, 0.42, 0.55), Vector3(wx - side * 1.9, cy - 1.5, float(rz_b)), _M["hull"], Vector3(0.0, 0.0, side * 0.58))

		# 3. 能量护盾外侧（作战区与外延通道 -32m..+108m）高密度精细舱壁机械结构！
		for rz in range(-176, 112, 16):
			var zf := float(rz)
			# 巨型工字钢结构主肋柱
			_b(root, Vector3(4.4, ROOF_H + 14.0, 2.5), Vector3(wx - side * 2.2, (ROOF_H - 6.0) * 0.5, zf), _M["hull"])
			_b(root, Vector3(2.8, 2.2, 2.9), Vector3(wx - side * 2.6, 5.2, zf), _M["trim"])
			_b(root, Vector3(2.8, 2.2, 2.9), Vector3(wx - side * 2.6, 46.5, zf), _M["trim"])
			# 柱间内凹冷却百叶格栅箱（上/下两排）
			if rz < 104:
				for bay_y: float in [15.8, 30.8]:
					_b(root, Vector3(1.6, 7.6, 10.4), Vector3(wx - side * 0.8, bay_y, zf + 8.0), _M["wall_dark"])
					for lv in range(5):
						_b(root, Vector3(0.6, 0.35, 9.6), Vector3(wx - side * 1.65, bay_y - 2.6 + float(lv) * 1.3, zf + 8.0), _M["trim"], Vector3(0.0, 0.0, side * 0.32))
				# 立式高压储液罐 + 金属抱箍（每隔一跨分布在作战区与外通道）
				if (rz / 16) % 2 == 0:
					for tz_off: float in [5.5, 10.5]:
						_cyl(root, 1.35, 1.35, 11.5, Vector3(wx - side * 2.8, 17.5, zf + tz_off), _M["hull"], Vector3.ZERO, 16)
						_cyl(root, 1.48, 1.48, 0.55, Vector3(wx - side * 2.8, 14.2, zf + tz_off), _M["amber"], Vector3.ZERO, 16)
						_cyl(root, 1.48, 1.48, 0.55, Vector3(wx - side * 2.8, 20.8, zf + tz_off), _M["amber"], Vector3.ZERO, 16)
				else:
					# 液压检修臂基座 + 警示灯 + 油污滴痕
					_b(root, Vector3(3.2, 5.5, 7.8), Vector3(wx - side * 1.8, 16.5, zf + 8.0), _M["trim"])
					_b(root, Vector3(0.8, 3.2, 4.6), Vector3(wx - side * 3.4, 16.8, zf + 8.0), _M["oil"])
					_b(root, Vector3(0.5, 0.9, 1.2), Vector3(wx - side * 3.6, 20.2, zf + 8.0), _M["amber"])
				# 粗大管汇（双排水平管道 + 垂直弯头）
				for py: float in [8.2, 9.5, 22.8, 37.5]:
					_cyl(root, 0.42, 0.42, 14.5, Vector3(wx - side * 1.4, py, zf + 8.0), _M["trim"], Vector3(PI * 0.5, 0.0, 0.0), 10)
				_cyl(root, 0.48, 0.48, 12.0, Vector3(wx - side * 1.9, 29.0, zf + 4.2), _M["rust"], Vector3.ZERO, 10)
				# 顶部悬垂重型动力电缆
				_cyl(root, 0.22, 0.22, 16.0, Vector3(wx - side * 4.6, 44.0, zf + 8.0), _M["wall_dark"], Vector3(0.18, 0.0, side * 0.25), 8)
				# 重度油污与锈蚀块（突出在作战区外侧墙壁可见处）
				_b(root, Vector3(0.28, 8.5, 6.2), Vector3(wx - side * 0.35, 7.2, zf + 8.0), _M["oil"])
				# 舱壁竖向维修通道红/青指引灯条
				_b(root, Vector3(0.32, 6.5, 0.32), Vector3(wx - side * 4.4, 24.0, zf), _M["cyan"] if (rz / 16) % 2 == 0 else _M["amber"])

		# 4. 船坞巨型企业 Logo（作战区与外延区双处巨幅喷涂）
		for lz: float in [-4.0, 56.0]:
			var q_logo := _quad(root, Vector2(26.0, 26.0), Vector3(wx - side * 0.42, 26.0, lz), _M["logo"],
				Vector3(0.0, -side * PI * 0.5, 0.0))
			q_logo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 注册二阶段 WallShadow 投影墙面（覆盖整段作战区对侧巨墙）
		var inward := Vector3(-side, 0.0, 0.0)
		var wall_c := Vector3((wx - side * 0.55) * U, 22.0 * U, 0.0)
		var bx := Vector3(0.0, 0.0, side)
		var by := Vector3.UP
		wall_slots.append({
			"plane": Plane(inward, wall_c),
			"xform": Transform3D(Basis(bx, by, inward), wall_c),
			"size": Vector2(68.0 * U, 44.0 * U),
		})
		lamps.append(Transform3D(Basis(bx, by, -inward), Vector3(-wx * 0.8 * U, 22.0 * U, 0.0)))

	# 5. 顶部跨度 162m 半镂空巨型桁架天穹 + 龙门行车横梁（贯穿 -182m..+114m）
	for rz in range(-180, 116, 20):
		var zf := float(rz)
		_b(root, Vector3(WALL_X * 2.0 + 4.0, 2.2, 2.2), Vector3(0.0, ROOF_H, zf), _M["hull"])
		for sx: float in [-1.0, 1.0]:
			_b(root, Vector3(32.0, 1.8, 1.8), Vector3(sx * (WALL_X - 16.0), ROOF_H - 9.0, zf), _M["trim"], Vector3(0.0, 0.0, sx * 0.44))
		# 外延通道每隔 40m 挂设黄色龙门行车大梁与引导灯
		if rz > 20 and rz % 40 == 0:
			_b(root, Vector3(WALL_X * 1.96, 2.8, 3.6), Vector3(0.0, ROOF_H - 4.5, zf), _M["amber"])
			for lx: float in [-48.0, -18.0, 18.0, 48.0]:
				_b(root, Vector3(4.5, 0.8, 1.2), Vector3(lx, ROOF_H - 6.2, zf), _M["cyan"])

	for sx: float in [-60.0, -28.0, 0.0, 28.0, 60.0]:
		_b(root, Vector3(1.9, 1.9, total_len), Vector3(sx, ROOF_H + 1.2, z_mid), _M["trim"])

	# 6. 外部太空发射巨型闸门框（位于 z = +115m，形成极具压迫感的半开放宇宙船坞出入口！）
	var gate_z := z_max
	_b(root, Vector3(WALL_X * 2.0 + 16.0, 8.5, 6.5), Vector3(0.0, ROOF_H + 2.0, gate_z), _M["hull"])
	_b(root, Vector3(WALL_X * 2.0 + 16.0, 4.5, 6.5), Vector3(0.0, -16.0, gate_z), _M["hull"])
	for sx: float in [-1.0, 1.0]:
		_b(root, Vector3(12.0, ROOF_H + 24.0, 7.5), Vector3(sx * (WALL_X + 2.0), 22.0, gate_z), _M["hull"])
		_b(root, Vector3(1.6, ROOF_H + 12.0, 1.8), Vector3(sx * (WALL_X - 4.2), 22.0, gate_z - 3.0), _M["amber"])
		# 闸门外侧进近跑道指引信标（延伸到 +112m）
		for bz in range(36, 114, 14):
			_b(root, Vector3(3.2, 1.4, 2.4), Vector3(sx * 24.0, -2.2, float(bz)), _M["trim"])
			_b(root, Vector3(1.4, 0.8, 1.4), Vector3(sx * 24.0, -1.2, float(bz)), _M["amber"])

	# 7. 最深处远端巨壁（z = -186m，逃生飞船后方）
	_b(root, Vector3(WALL_X * 2.0 + 12.0, ROOF_H + 34.0, 3.2), Vector3(0.0, 24.0, -186.0), _M["wall_dark"])
	for bx_r in range(-72, 73, 24):
		_b(root, Vector3(2.8, ROOF_H + 30.0, 4.8), Vector3(float(bx_r), 24.0, -183.5), _M["hull"])


static func _energy_barrier(root: Node3D) -> Dictionary:
	var rig := Node3D.new()
	rig.name = "EnergyBarrierRig"
	root.add_child(rig)

	for side: float in [-1.0, 1.0]:
		_b(rig, Vector3(3.6, ROOF_H, 3.8), Vector3(side * (WALL_X - 2.2), ROOF_H * 0.5, BARRIER_Z), _M["steel"])
		_b(rig, Vector3(0.65, ROOF_H - 4.0, 0.65), Vector3(side * (WALL_X - 4.2), ROOF_H * 0.5, BARRIER_Z), _M["cyan"])

	if _barrier_shader == null:
		_barrier_shader = load(BARRIER_SHADER_PATH)
	var bmat := ShaderMaterial.new()
	bmat.shader = _barrier_shader
	bmat.set_shader_parameter("dissolve", 0.0)
	bmat.set_shader_parameter("opacity", 0.13)

	var quad := Kit.quad(rig, Vector2((WALL_X * 2.0 - 6.0) * U, (ROOF_H - 2.0) * U),
		Vector3(0.0, (ROOF_H - 2.0) * 0.5, BARRIER_Z) * U, bmat)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	return {"node": rig, "mesh": quad, "mat": bmat}


# ================================================================== 145m 巨型企业逃生飞船（几乎填满 162m 船坞宽度）
static func _escape_ship_bay(root: Node3D) -> Dictionary:
	var ship_pos := Vector3(0.0, 19.0, -126.0)
	var ship := Node3D.new()
	ship.name = "EscapeShipRig"
	ship.position = ship_pos * U
	# 略微斜角停泊：左舷(-X)为流线型尖锐舰首与舰桥，右舷(+X)为中后部发动机与 4 联巨型主推进器
	ship.rotation = Vector3(0.02, 0.05, 0.0)
	root.add_child(ship)

	# 1. 主船体流线脊骨（全长 ~146m：-74m 尖锐舰首 -> +72m 尾部推进器舱）
	# 1a. 尖锐流线舰首锥体（x = -74m..-44m，多段收窄圆锥/楔形）
	_cyl(ship, 12.5, 2.2, 32.0, Vector3(-58.0, 0.5, 0.0), _M["ship_white"], Vector3(0.0, 0.0, -PI * 0.5), 24)
	_cyl(ship, 2.4, 0.35, 10.0, Vector3(-76.5, 0.2, 0.0), _M["ship_hull"], Vector3(0.0, 0.0, -PI * 0.5), 16)
	# 舰首下方装甲龙骨与探测雷达天线
	_b(ship, Vector3(28.0, 5.5, 14.0), Vector3(-52.0, -4.5, 0.0), _M["ship_hull"])
	_b(ship, Vector3(14.0, 1.2, 2.2), Vector3(-68.0, 3.2, 0.0), _M["amber"])

	# 1b. 中段主客舱/董事局豪华船身（x = -44m..+24m，宽 34m 高 22m 多层流线装甲）
	_b(ship, Vector3(68.0, 16.5, 30.0), Vector3(-10.0, 0.0, 0.0), _M["ship_hull"])
	_b(ship, Vector3(62.0, 8.0, 26.0), Vector3(-12.0, 10.2, 0.0), _M["ship_white"])
	_b(ship, Vector3(64.0, 6.2, 24.0), Vector3(-10.0, -10.5, 0.0), _M["wall_dark"])
	# 上下船身白色流线肩甲包覆
	for sz: float in [-1.0, 1.0]:
		_b(ship, Vector3(64.0, 4.8, 5.5), Vector3(-10.0, 6.8, sz * 15.8), _M["ship_white"], Vector3(sz * 0.28, 0.0, 0.0))
		_b(ship, Vector3(60.0, 4.2, 4.8), Vector3(-10.0, -5.8, sz * 15.2), _M["trim"], Vector3(-sz * 0.24, 0.0, 0.0))
		# 3 排清晰可辨的发光舷窗（上层观景窗 + 中层董事套房窗 + 下层甲板窗，朝向 +Z 玩家侧清晰可见！）
		for wx_i in range(-40, 22, 6):
			_b(ship, Vector3(3.6, 1.65, 0.55), Vector3(float(wx_i), 9.6, sz * 13.3), _M["ship_win"])
			_b(ship, Vector3(4.0, 1.85, 0.55), Vector3(float(wx_i), 2.8, sz * 15.35), _M["ship_win"])
			_b(ship, Vector3(3.2, 1.35, 0.55), Vector3(float(wx_i), -2.2, sz * 15.35), _M["cyan"])
		# 贯穿船身侧面的琥珀色航空识别灯带
		_b(ship, Vector3(96.0, 0.95, 0.65), Vector3(-6.0, 0.0, sz * 15.8), _M["amber"])

	# 2. 顶部舰桥塔楼（x = -24m..-2m，全景发光玻璃窗 + 通信雷达桅杆）
	_b(ship, Vector3(24.0, 9.5, 16.5), Vector3(-14.0, 17.5, 0.0), _M["ship_white"])
	_b(ship, Vector3(16.0, 4.2, 17.4), Vector3(-18.5, 18.8, 0.0), _M["cyan"])
	_b(ship, Vector3(18.0, 2.2, 15.0), Vector3(-14.0, 22.8, 0.0), _M["ship_hull"])
	# 双通信天线桅杆 + 顶红防撞信标
	_cyl(ship, 0.45, 0.85, 12.0, Vector3(-8.0, 29.0, 0.0), _M["trim"], Vector3.ZERO, 10)
	_cyl(ship, 0.30, 0.55, 8.5, Vector3(-14.0, 27.5, 4.0), _M["trim"], Vector3.ZERO, 10)
	_b(ship, Vector3(1.2, 1.2, 1.2), Vector3(-8.0, 35.2, 0.0), _M["red_alarm"])

	# 3. 两侧后掠星际稳定机翼与翼尖航行灯（从船身中后部向前/后伸展，显著增强飞船剪影！）
	for sz: float in [-1.0, 1.0]:
		_b(ship, Vector3(32.0, 2.6, 20.0), Vector3(6.0, -1.5, sz * 23.0), _M["ship_white"], Vector3(sz * 0.14, -sz * 0.22, 0.0))
		_b(ship, Vector3(18.0, 1.8, 12.0), Vector3(16.0, -3.2, sz * 34.0), _M["ship_hull"], Vector3(sz * 0.26, -sz * 0.32, 0.0))
		# 垂直翼梢小翼 + 航行灯
		_b(ship, Vector3(14.0, 9.5, 1.6), Vector3(18.0, 1.2, sz * 38.5), _M["ship_white"], Vector3(0.0, 0.0, -0.18))
		_b(ship, Vector3(1.6, 1.6, 1.6), Vector3(14.0, 6.2, sz * 39.0), _M["cyan"] if sz > 0 else _M["red_alarm"])
	# 尾部巨型垂直尾翼（x = +38m..+60m，让船尾一眼可辨！）
	_b(ship, Vector3(24.0, 18.0, 2.8), Vector3(46.0, 18.0, 0.0), _M["ship_white"], Vector3(0.0, 0.0, -0.28))
	_b(ship, Vector3(16.0, 2.2, 3.2), Vector3(48.0, 25.0, 0.0), _M["amber"])

	# 4. 推进器前方的反应堆与主发动机舱（x = +24m..+56m，外露发光冷却盘管与进气格栅——飞剑弧线斩击目标！）
	_b(ship, Vector3(32.0, 15.0, 26.0), Vector3(40.0, 0.0, 0.0), _M["wall_dark"])
	for ex: float in [28.0, 36.0, 44.0, 52.0]:
		# 发光反应堆散热环与能量导管
		_cyl(ship, 11.2, 11.2, 2.2, Vector3(ex, 0.0, 0.0), _M["trim"], Vector3(0.0, 0.0, PI * 0.5), 24)
		_cyl(ship, 10.2, 10.2, 1.0, Vector3(ex + 3.2, 0.0, 0.0), _M["cyan"], Vector3(0.0, 0.0, PI * 0.5), 24)
	for sz: float in [-1.0, 1.0]:
		_b(ship, Vector3(26.0, 5.2, 3.6), Vector3(40.0, 5.5, sz * 14.5), _M["amber"])
		_b(ship, Vector3(26.0, 4.4, 3.2), Vector3(40.0, -5.5, sz * 14.5), _M["ship_hull"])

	# 5. 尾部 4 联巨型主推进器喷口（x = +58m..+72m，硕大锥形金属喷管 + 内部灼热喷口核心）
	var nozzle_offs := [
		Vector3(64.0, 6.2, 8.8),
		Vector3(64.0, 6.2, -8.8),
		Vector3(64.0, -6.2, 8.8),
		Vector3(64.0, -6.2, -8.8),
	]
	for noff: Vector3 in nozzle_offs:
		_cyl(ship, 4.6, 6.4, 12.5, noff, _M["hull"], Vector3(0.0, 0.0, -PI * 0.5), 20)
		_cyl(ship, 4.8, 4.8, 1.2, noff + Vector3(6.2, 0.0, 0.0), _M["trim"], Vector3(0.0, 0.0, -PI * 0.5), 20)
		_cyl(ship, 4.1, 4.1, 0.8, noff + Vector3(5.8, 0.0, 0.0), _M["cyan"], Vector3(0.0, 0.0, -PI * 0.5), 18)

	# 6. 可点火推进器尾焰组（Boss 死后点火强行起飞时开启！）
	var plumes := Node3D.new()
	plumes.name = "ShipThrusterPlumesRig"
	plumes.visible = false
	ship.add_child(plumes)
	var pmat_core := StandardMaterial3D.new()
	pmat_core.albedo_color = Color(0.85, 0.96, 1.0, 0.92)
	pmat_core.emission_enabled = true
	pmat_core.emission = Color(0.45, 0.88, 1.0)
	pmat_core.emission_energy_multiplier = 7.0
	pmat_core.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat_core.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pmat_core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat_core.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pmat_outer := StandardMaterial3D.new()
	pmat_outer.albedo_color = Color(1.0, 0.52, 0.14, 0.65)
	pmat_outer.emission_enabled = true
	pmat_outer.emission = Color(1.0, 0.45, 0.08)
	pmat_outer.emission_energy_multiplier = 4.5
	pmat_outer.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat_outer.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pmat_outer.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat_outer.cull_mode = BaseMaterial3D.CULL_DISABLED
	for noff: Vector3 in nozzle_offs:
		# 内核蓝白高能喷流
		var cm := CylinderMesh.new()
		cm.top_radius = 0.4 * U
		cm.bottom_radius = 3.8 * U
		cm.height = 38.0 * U
		cm.radial_segments = 18
		var cmi := MeshInstance3D.new()
		cmi.mesh = cm
		cmi.material_override = pmat_core
		cmi.position = (noff + Vector3(25.0, 0.0, 0.0)) * U
		cmi.rotation = Vector3(0.0, 0.0, -PI * 0.5)
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plumes.add_child(cmi)
		# 外层橙金激波羽流
		var om := CylinderMesh.new()
		om.top_radius = 1.2 * U
		om.bottom_radius = 5.4 * U
		om.height = 48.0 * U
		om.radial_segments = 18
		var omi := MeshInstance3D.new()
		omi.mesh = om
		omi.material_override = pmat_outer
		omi.position = (noff + Vector3(30.0, 0.0, 0.0)) * U
		omi.rotation = Vector3(0.0, 0.0, -PI * 0.5)
		omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plumes.add_child(omi)
	var thrust_l := OmniLight3D.new()
	thrust_l.position = Vector3(84.0, 0.0, 0.0) * U
	thrust_l.light_color = Color(0.55, 0.85, 1.0)
	thrust_l.light_energy = 55.0
	thrust_l.omni_range = 120.0 * U
	thrust_l.shadow_enabled = false
	plumes.add_child(thrust_l)

	# 7. 固定飞船的巨型牵引能量束 + 悬臂机械夹爪（横跨 162m 船坞两侧）
	var clamps := Node3D.new()
	clamps.name = "ShipClampsRig"
	root.add_child(clamps)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(0.25, 0.85, 1.0, 0.42)
	beam_mat.emission_enabled = true
	beam_mat.emission = Color(0.22, 0.78, 1.0)
	beam_mat.emission_energy_multiplier = 3.2
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for sx: float in [-1.0, 1.0]:
		for bz: float in [-112.0, -140.0]:
			_b(clamps, Vector3(16.0, 3.2, 3.2), Vector3(sx * (WALL_X - 9.0), 22.0, bz), _M["trim"], Vector3(0.0, 0.0, -sx * 0.14))
			_cyl(clamps, 1.15, 1.45, 22.0, Vector3(sx * (WALL_X - 24.0), 20.5, bz), beam_mat, Vector3(0.0, 0.0, PI * 0.5), 14)

	return {"ship": ship, "clamps": clamps, "plumes": plumes}


static func _maintenance_drones(root: Node3D) -> Array:
	var drones: Array = []
	var specs := [
		{"c": Vector3(-42.0, 18.0, -68.0), "r": 12.0, "sp": 0.42, "ph": 0.0},
		{"c": Vector3(44.0, 24.0, -82.0), "r": 14.0, "sp": -0.36, "ph": 1.8},
		{"c": Vector3(-36.0, 32.0, -108.0), "r": 16.0, "sp": 0.30, "ph": 3.4},
		{"c": Vector3(38.0, 14.0, -112.0), "r": 15.0, "sp": -0.45, "ph": 5.1},
	]
	for idx in specs.size():
		var sp: Dictionary = specs[idx]
		var dr := Node3D.new()
		dr.name = "MaintDroneRig%d" % idx
		dr.position = (sp["c"] as Vector3) * U
		root.add_child(dr)
		var sph := SphereMesh.new()
		sph.radius = 1.15 * U
		sph.height = 2.30 * U
		sph.radial_segments = 24
		sph.rings = 14
		var mi := MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = _M["steel_hot"]
		dr.add_child(mi)
		Kit.torus(dr, 1.45 * U, 0.16 * U, Vector3.ZERO, _M["paint"], 24)
		Geo.smooth_cylinder(dr, 0.24 * U, 0.24 * U, 2.2 * U, 12,
			Vector3(0.0, -1.1, 0.85) * U, _M["steel"], Vector3(0.55, 0.0, 0.0))
		Geo.smooth_cylinder(dr, 0.28 * U, 0.28 * U, 0.24 * U, 12,
			Vector3(0.0, 0.20, 1.15) * U, _M["amber"], Vector3(PI * 0.5, 0.0, 0.0))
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
	sun.light_energy = 0.48
	sun.rotation_degrees = Vector3(-48.0, 26.0, 0.0)
	p1.add_child(sun)

	for lx: float in [-48.0, 0.0, 48.0]:
		for lz: float in [-18.0, 12.0]:
			_b(p1, Vector3(5.2, 0.45, 1.4), Vector3(lx, ROOF_H - 1.0, lz), _M["wall_dark"])
			var lmp := _b(p1, Vector3(4.6, 0.12, 0.85), Vector3(lx, ROOF_H - 1.35, lz), _M["lamp"])
			lmp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ol := OmniLight3D.new()
			ol.position = Vector3(lx, ROOF_H - 3.5, lz) * U
			ol.light_color = Color(0.82, 0.90, 1.0)
			ol.light_energy = 11.0
			ol.omni_range = 88.0 * U
			ol.omni_attenuation = 0.75
			ol.shadow_enabled = false
			p1.add_child(ol)

	for sz: float in [-72.0, -128.0]:
		var sl := OmniLight3D.new()
		sl.position = Vector3(0.0, 44.0, sz) * U
		sl.light_color = Color(0.70, 0.84, 1.0)
		sl.light_energy = 26.0
		sl.omni_range = 150.0 * U
		sl.shadow_enabled = false
		p1.add_child(sl)

	# 二阶段灯光组：常规灯全灭，只留一盏单向聚光灯 + 红色警报灯
	var p2 := Node3D.new()
	p2.name = "Phase2LightsRig"
	p2.visible = false
	root.add_child(p2)

	var spot := SpotLight3D.new()
	spot.name = "Phase2Spot"
	spot.position = Vector3(-68.0, 26.0, 4.0) * U
	spot.look_at_from_position(spot.position, Vector3(80.0, 16.0, 0.0) * U, Vector3.UP)
	spot.light_color = Color(1.0, 0.86, 0.78)
	spot.light_energy = 145.0
	spot.spot_range = 250.0 * U
	spot.spot_angle = 52.0
	spot.spot_attenuation = 0.55
	spot.shadow_enabled = true
	p2.add_child(spot)

	for side: float in [-1.0, 1.0]:
		var wall_wash := OmniLight3D.new()
		wall_wash.position = Vector3(side * (WALL_X - 12.0), 22.0, 0.0) * U
		wall_wash.light_color = Color(0.95, 0.22, 0.14)
		wall_wash.light_energy = 10.0
		wall_wash.omni_range = 58.0 * U
		wall_wash.shadow_enabled = false
		p2.add_child(wall_wash)

	var alarms: Array = []
	for side: float in [-1.0, 1.0]:
		for az: float in [-22.0, 0.0, 22.0]:
			var al := OmniLight3D.new()
			al.position = Vector3(side * (WALL_X - 3.0), 14.0, az) * U
			al.light_color = Color(1.0, 0.08, 0.04)
			al.light_energy = 14.0
			al.omni_range = 56.0 * U
			al.shadow_enabled = false
			p2.add_child(al)
			Geo.smooth_cylinder(p2, 0.55 * U, 0.55 * U, 1.4 * U, 14,
				Vector3(side * (WALL_X - 1.6), 14.0, az) * U, _M["red_alarm"])
			alarms.append(al)

	return {"p1": p1, "p2": p2, "alarms": alarms, "spot": spot}


# ================================================================== 平台碰撞边界
static func _platform_bounds(walls: Array, cover: Array) -> void:
	var n := 16
	var r := PLAT_R - 0.7
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector2(cos(a0) * r, sin(a0) * r)
		var p1 := Vector2(cos(a1) * r, sin(a1) * r)
		walls.append({"a": p0 * U, "b": p1 * U, "h": 4.0 * U, "n": Vector2.ZERO})
		var steps := 10
		for k in steps:
			var pt: Vector2 = p0.lerp(p1, float(k) / float(steps))
			cover.append({"c": Vector3(pt.x, 0.0, pt.y) * U, "r": 0.25 * U + BALL, "h": 4.0 * U, "cam": false})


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
