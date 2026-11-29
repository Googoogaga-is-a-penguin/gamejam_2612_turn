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
	for side: float in [-1.0, 1.0]:
		var wx: float = side * WALL_X
		# 作战区段主投影壁 + 深处泊位巨壁
		_b(root, Vector3(2.4, ROOF_H, 68.0), Vector3(wx + side * 1.2, ROOF_H * 0.5, 0.0), _M["shadow_wall"])
		_b(root, Vector3(2.8, ROOF_H + 14.0, 160.0), Vector3(wx + side * 1.4, (ROOF_H + 14.0) * 0.5 - 6.0, -114.0), _M["wall"])
		# 底部重度油污防撞裙墙
		_b(root, Vector3(0.8, 4.2, 220.0), Vector3(wx - side * 0.4, 2.1, -78.0), _M["rust"])
		# 双层贯通青/琥珀侧灯带
		_b(root, Vector3(0.32, 0.42, 215.0), Vector3(wx - side * 0.25, 6.5, -78.0), _M["cyan"])
		_b(root, Vector3(0.32, 0.38, 215.0), Vector3(wx - side * 0.25, 36.0, -78.0), _M["amber"])

		# 精细复杂壁面机械结构：巨型结构肋柱、三层悬挑检修栈桥、散热百叶舱、壁挂压力储罐、多管径弯管管廊、垂吊线缆
		for rz in range(-176, 33, 20):
			var fz := float(rz)
			# 重型阶梯肋柱 + 斜撑拱肋
			_b(root, Vector3(3.2, ROOF_H + 6.0, 3.0), Vector3(wx - side * 1.6, (ROOF_H + 4.0) * 0.5, fz), _M["hull"])
			_b(root, Vector3(4.6, 8.0, 4.2), Vector3(wx - side * 2.3, 4.0, fz), _M["steel"])
			Kit.tube(root, Vector3(wx - side * 2.4, ROOF_H - 12.0, fz) * U,
				Vector3(side * 52.0, ROOF_H + 2.0, fz) * U, 1.15 * U, _M["steel"])
			# 壁挂散热百叶舱与变压器箱组
			if absf(fz) > 18.0:
				_b(root, Vector3(2.2, 9.5, 11.0), Vector3(wx - side * 1.1, 16.0, fz + 10.0), _M["wall_dark"])
				for lv in 6:
					_b(root, Vector3(0.35, 0.55, 9.4),
						Vector3(wx - side * 2.3, 12.2 + float(lv) * 1.35, fz + 10.0), _M["steel_hot"])
				# 壁挂高压储罐（旋转曲面）
				Geo.smooth_cylinder(root, 1.35 * U, 1.35 * U, 7.5 * U, 24,
					Vector3(wx - side * 3.0, 29.0, fz + 10.0) * U, _M["steel"])
				Kit.torus(root, 1.45 * U, 0.14 * U, Vector3(wx - side * 3.0, 27.0, fz + 10.0) * U, _M["paint"], 20)
				Kit.torus(root, 1.45 * U, 0.14 * U, Vector3(wx - side * 3.0, 31.0, fz + 10.0) * U, _M["paint"], 20)
			# 悬挑检修栈桥 + 栏杆
			for cy: float in [11.0, 24.0, 40.0]:
				_b(root, Vector3(3.6, 0.38, 19.6), Vector3(wx - side * 2.8, cy, fz + 10.0), _M["steel"])
				_b(root, Vector3(0.18, 1.1, 19.6), Vector3(wx - side * 4.5, cy + 0.72, fz + 10.0), _M["paint"])
			# 垂吊重型工业电缆
			Kit.cable(root, Vector3(wx - side * 3.2, 42.0, fz) * U,
				Vector3(wx - side * 3.2, 42.0, fz + 20.0) * U, 3.6 * U, 0.18 * U, _M["rubber"], 10)

		# 贯通大口径冷却管束 + 90° 圆弧弯头
		for py: float in [18.5, 20.8, 23.1, 44.5, 46.8]:
			Geo.smooth_cylinder(root, 0.52 * U, 0.52 * U, 210.0 * U, 18,
				Vector3(wx - side * 2.2, py, -76.0) * U, _M["steel_hot"], Vector3(PI * 0.5, 0.0, 0.0))
			Geo.pipe_elbow(root, 2.0 * U, 0.52 * U, PI * 0.5, 10, 14,
				Vector3(wx - side * 2.2, py - 2.0, 26.0) * U, _M["steel_hot"], Vector3(0.0, PI * 0.5, 0.0))

		# 巨型 Aethel Global 企业 Logo（印在左右 162m 巨墙中央）
		var logo_mat := StandardMaterial3D.new()
		logo_mat.albedo_texture = load("res://assets/logos/aethel_global_mark.svg")
		logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		logo_mat.metallic = 0.65
		logo_mat.roughness = 0.32
		logo_mat.emission_enabled = true
		logo_mat.emission = Color(0.28, 0.46, 0.58)
		logo_mat.emission_energy_multiplier = 0.30
		var q_logo := Kit.quad(root, Vector2(24.0 * U, 24.0 * U),
			Vector3(wx - side * 0.20, 28.0, -2.0) * U, logo_mat,
			Vector3(0.0, -side * PI * 0.5, 0.0))
		q_logo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 注册二阶段 WallShadow 投影墙面（覆盖整段作战区对侧巨墙）
		var inward := Vector3(-side, 0.0, 0.0)
		var wall_c := Vector3((wx - side * 0.22) * U, 22.0 * U, 0.0)
		var bx := Vector3(0.0, 0.0, side)
		var by := Vector3.UP
		wall_slots.append({
			"plane": Plane(inward, wall_c),
			"xform": Transform3D(Basis(bx, by, inward), wall_c),
			"size": Vector2(64.0 * U, 44.0 * U),
		})
		lamps.append(Transform3D(Basis(bx, by, -inward), Vector3(-wx * 0.8 * U, 22.0 * U, 0.0)))

	# 顶部跨度 162m 半镂空巨型桁架天穹（透出上方轨道深空星海）
	for rz in range(-176, 33, 20):
		_b(root, Vector3(WALL_X * 2.0, 2.2, 2.2), Vector3(0.0, ROOF_H + 2.0, float(rz)), _M["hull"])
	for rx: float in [-52.0, -24.0, 0.0, 24.0, 52.0]:
		_b(root, Vector3(1.6, 1.5, 220.0), Vector3(rx, ROOF_H + 3.2, -76.0), _M["steel"])


# ================================================================== 若隐若现的高透光波动能量屏障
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
	var ship_rig := Node3D.new()
	ship_rig.name = "EscapeShipRig"
	var base_pos := SHIP_POS_M * U
	ship_rig.position = base_pos
	# 船身沿 X 轴横跨 145m（几乎填满 162m 宽度），略微俯仰面向船坞广场
	ship_rig.rotation = Vector3(0.04, 0.08, 0.0)
	root.add_child(ship_rig)

	var obs: Material = _M["exec_hull"]
	var pearl: Material = _M["exec_white"]
	var gold: Material = _M["exec_gold"]
	var steel: Material = _M["steel_hot"]
	var canopy: Material = _M["canopy"]

	# 1. 主船体（总长 146m，宽 66m，高 44m，超椭圆流线放样）
	var body_secs: Array = [
		[-72.0 * U, 12.0 * U, 9.0 * U, 2.5 * U, 2.4],
		[-58.0 * U, 24.0 * U, 16.5 * U, 1.5 * U, 2.8],
		[-32.0 * U, 32.0 * U, 22.0 * U, 0.0, 3.0],
		[8.0 * U, 33.0 * U, 22.5 * U, 0.0, 3.0],
		[36.0 * U, 27.0 * U, 18.5 * U, -1.5 * U, 2.7],
		[56.0 * U, 17.0 * U, 12.0 * U, -3.2 * U, 2.3],
		[69.0 * U, 6.8 * U, 4.8 * U, -4.5 * U, 2.0],
		[75.0 * U, 1.0 * U, 0.8 * U, -5.0 * U, 2.0],
	]
	Geo.superellipse_loft(ship_rig, body_secs, 44, Vector3.ZERO, obs)

	# 2. 白色陶瓷隔热背脊 + 舰桥塔楼 + 全景黑金观景窗
	var spine_secs: Array = [
		[-52.0 * U, 13.0 * U, 5.5 * U, 18.5 * U, 2.6],
		[-16.0 * U, 20.0 * U, 8.8 * U, 22.0 * U, 2.8],
		[20.0 * U, 18.0 * U, 7.6 * U, 21.0 * U, 2.6],
		[44.0 * U, 10.5 * U, 4.0 * U, 16.5 * U, 2.2],
	]
	Geo.superellipse_loft(ship_rig, spine_secs, 32, Vector3.ZERO, pearl)

	var bridge_secs: Array = [
		[16.0 * U, 3.0 * U, 1.8 * U, 26.0 * U, 2.2],
		[25.0 * U, 14.5 * U, 6.2 * U, 25.0 * U, 2.5],
		[40.0 * U, 12.8 * U, 5.4 * U, 22.5 * U, 2.4],
		[50.0 * U, 5.5 * U, 2.4 * U, 19.2 * U, 2.2],
	]
	Geo.superellipse_loft(ship_rig, bridge_secs, 28, Vector3.ZERO, canopy)

	# 3. 巨型 NACA 翼型安定翼 + 金色端板 + 舷窗灯带 + 8 座巨型拉瓦尔推进喷管
	var nozzle_prof: Array = [
		[6.0 * U, -11.0 * U], [5.2 * U, -7.5 * U], [4.2 * U, -3.5 * U],
		[5.8 * U, 1.5 * U], [7.0 * U, 7.5 * U], [7.4 * U, 11.0 * U],
	]
	var plume_prof: Array = [
		[5.2 * U, 0.0], [4.4 * U, 7.0 * U], [2.8 * U, 16.5 * U], [1.0 * U, 25.0 * U], [0.1 * U, 30.0 * U],
	]
	if _thruster_shader == null:
		_thruster_shader = load(THRUSTER_SHADER_PATH)
	var thruster_mats: Array = []
	for side: float in [-1.0, 1.0]:
		Geo.airfoil_wing(ship_rig, 46.0 * U, 18.0 * U, 28.0 * U, -16.0 * U, 0.13, -2.8 * U, side,
			Vector3(6.0 * U, -1.5 * U, side * 25.0 * U), obs, 8, 16)
		Geo.chamfer_box(ship_rig, Vector3(18.0, 13.5, 1.6) * U,
			Vector3(-16.0, -2.0, side * 53.2) * U, gold, 0.45 * U)
		Geo.chamfer_box(ship_rig, Vector3(92.0, 1.6, 1.1) * U,
			Vector3(-2.0, 5.2, side * 32.8) * U, gold, 0.30 * U)
		Geo.chamfer_box(ship_rig, Vector3(72.0, 1.2, 0.7) * U,
			Vector3(4.0, 9.2, side * 32.4) * U, _M["warm"], 0.15 * U)
		for ky: float in [-7.0, 4.8]:
			var npos := Vector3(-73.0, ky, side * 14.0) * U
			Geo.lathe(ship_rig, nozzle_prof, 28, npos, steel, Vector3(0.0, 0.0, PI * 0.5))
			var tmat := ShaderMaterial.new()
			tmat.shader = _thruster_shader
			tmat.set_shader_parameter("throttle", 0.45)
			thruster_mats.append(tmat)
			var plume := Geo.lathe(ship_rig, plume_prof, 20,
				Vector3(-81.0, ky, side * 14.0) * U, tmat, Vector3(0.0, 0.0, PI * 0.5))
			plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 4. 固定逃生飞船的 8 道牵引能量束 + 6 座巨型泊位机械臂
	var clamp_rig := Node3D.new()
	clamp_rig.name = "ShipClampsRig"
	root.add_child(clamp_rig)
	if _beam_shader == null:
		_beam_shader = load(BEAM_SHADER_PATH)
	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = _beam_shader

	for side: float in [-1.0, 1.0]:
		for bz: float in [-86.0, -112.0, -138.0, -162.0]:
			var emit_p := Vector3(side * (WALL_X - 2.2), 26.0, bz) * U
			var target_p := Vector3(side * 44.0, 18.0, bz) * U
			_b(clamp_rig, Vector3(4.2, 5.2, 5.2), Vector3(side * (WALL_X - 2.4), 26.0, bz), _M["steel"])
			var bm := Kit.tube(clamp_rig, emit_p, target_p, 0.85 * U, beam_mat)
			if bm != null:
				bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for az: float in [-96.0, -128.0, -154.0]:
			var shoulder := Vector3(side * (WALL_X - 2.0), 12.0, az) * U
			var elbow := Vector3(side * 64.0, 34.0, az + 5.0) * U
			var wrist := Vector3(side * 52.0, 22.0, az) * U
			Kit.tube(clamp_rig, shoulder, elbow, 1.75 * U, _M["hull"])
			Kit.tube(clamp_rig, elbow, wrist, 1.35 * U, _M["steel_hot"])
			Geo.smooth_cylinder(clamp_rig, 2.4 * U, 2.4 * U, 3.2 * U, 20, elbow, _M["paint"])
			Geo.smooth_cylinder(clamp_rig, 1.6 * U, 1.6 * U, 2.4 * U, 18, wrist, _M["amber"])

	var ship_light := OmniLight3D.new()
	ship_light.position = Vector3(0.0, 42.0, -96.0) * U
	ship_light.light_color = Color(0.62, 0.82, 1.0)
	ship_light.light_energy = 24.0
	ship_light.omni_range = 155.0 * U
	ship_light.shadow_enabled = false
	root.add_child(ship_light)

	return {
		"node": ship_rig,
		"clamps": clamp_rig,
		"base_pos": base_pos,
		"thruster_mats": thruster_mats,
		"ship_light": ship_light,
	}


# ================================================================== 悬空巡航检修机器人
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
