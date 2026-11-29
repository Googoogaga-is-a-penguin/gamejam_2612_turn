extends RefCounted
## 三号船坞（最终关 · 自由号轨道半开放船坞）—— 按剧情从零重建。
##
## 空间格局（从内到外沿 Z 轴，真实米 × U 换算为世界单位）：
##   z = -170..-55 m : 深渊上方悬空泊位 —— 巨型企业高层逃生飞船（长 100m × 宽/高 50m），
##                     由 6 道牵引能量束、4 座巨型机械泊位臂与巡航检修机器人固定于半空；
##   z = -22.2 m     : 半透明波动六边形能量屏障（Boss 阵亡后解除）；
##   z = -21.5..+21.5: 独立悬空作战广场平台（半径 21.5 m ≤ 1.5x Boss 臂展），下方为无底深渊；
##                     中央为 Leviathan (Nova-05) 1.5x 作战位；
##   z > +26 m       : 船坞外侧完全敞开面向近地轨道太空（繁星 + 地球大气弧光）；
##   x = ±27 m       : 巨型写实航天船坞侧壁（油污装甲、大型企业 Logo、侧灯、管路、二阶段影子投影墙）。

const Kit := preload("res://src/arena/kit.gd")
const Geo := preload("res://hangar/src/arena/hangar_geo.gd")
const U := 1.0 / 0.547
const BALL := 1.2

const PLAT_R := 21.5
const WALL_X := 27.0
const ROOF_H := 34.0
const BARRIER_Z := -22.2
const SHIP_POS_M := Vector3(0.0, 14.0, -118.0)
const SPAWN_M := Vector3(0.0, 0.0, 18.2)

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

	# 独立作战平台八边形边界碰撞（防止玩家跌出平台或穿过能量屏障）
	_platform_bounds(walls, cover)

	var bounds := AABB(
		Vector3(-PLAT_R * U, 0.0, -PLAT_R * U),
		Vector3(PLAT_R * 2.0 * U, ROOF_H * U, PLAT_R * 2.0 * U))

	# 主角在 +Z 侧出生，面朝 -Z（正对 Boss、能量屏障与远处 100m 逃生飞船）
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
	m.set_shader_parameter("panel_scale", float(opts.get("panel", 0.45)))
	m.set_shader_parameter("seam_depth", float(opts.get("seam", 0.48)))
	m.set_shader_parameter("brush_strength", float(opts.get("brush", 0.30)))
	m.set_shader_parameter("scratch_strength", float(opts.get("scratch", 0.28)))
	m.set_shader_parameter("grime_strength", float(opts.get("grime", 0.34)))
	m.set_shader_parameter("edge_wear", float(opts.get("wear", 0.38)))
	m.set_shader_parameter("edge_color", opts.get("edge", col.lightened(0.42)))
	m.set_shader_parameter("grime_color", opts.get("dirt", Color(0.028, 0.030, 0.036)))
	m.set_shader_parameter("bump_strength", float(opts.get("bump", 0.42)))
	return m


static func _pbr_deck(base_c: Color, alt_c: Color, rough: float, metal: float,
		tile: float, radial: float, tread: float) -> ShaderMaterial:
	if _deck_shader == null:
		_deck_shader = load(DECK_SHADER_PATH)
	var m := ShaderMaterial.new()
	m.shader = _deck_shader
	m.set_shader_parameter("base_color", base_c)
	m.set_shader_parameter("plate_alt", alt_c)
	m.set_shader_parameter("oil_color", Color(0.020, 0.024, 0.030))
	m.set_shader_parameter("metallic_base", metal)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("tile_size", tile)
	m.set_shader_parameter("radial_mode", radial)
	m.set_shader_parameter("tread_strength", tread)
	return m


static func _pbr_glass(tint: Color, rim: Color, alpha := 0.32) -> ShaderMaterial:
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
		"deck": _pbr_deck(Color(0.145, 0.158, 0.176), Color(0.185, 0.198, 0.218), 0.46, 0.50, 3.2, 0.90, 0.42),
		"table": _pbr_deck(Color(0.185, 0.198, 0.218), Color(0.228, 0.242, 0.262), 0.40, 0.60, 2.6, 1.0, 0.45),
		"wall": _pbr_metal(Color(0.175, 0.190, 0.210), 0.58, 0.34,
			{"panel": 0.22, "seam": 0.55, "grime": 0.42, "wear": 0.28, "bump": 0.44}),
		"shadow_wall": _pbr_metal(Color(0.245, 0.260, 0.280), 0.68, 0.20,
			{"panel": 0.18, "seam": 0.32, "grime": 0.32, "wear": 0.18, "bump": 0.25}),
		"wall_dark": _pbr_metal(Color(0.058, 0.066, 0.078), 0.50, 0.58,
			{"panel": 0.55, "seam": 0.38, "grime": 0.30, "wear": 0.36}),
		"steel": _pbr_metal(Color(0.250, 0.270, 0.295), 0.34, 0.82,
			{"panel": 0.78, "seam": 0.30, "brush": 0.42, "wear": 0.48}),
		"steel_hot": _pbr_metal(Color(0.335, 0.348, 0.362), 0.28, 0.88,
			{"panel": 0.85, "seam": 0.24, "brush": 0.48, "wear": 0.52}),
		"hull": _pbr_metal(Color(0.160, 0.175, 0.195), 0.48, 0.54,
			{"panel": 0.32, "seam": 0.50, "grime": 0.36, "wear": 0.38}),
		"rust": _pbr_metal(Color(0.155, 0.095, 0.065), 0.68, 0.40,
			{"panel": 0.42, "seam": 0.35, "grime": 0.68, "dirt": Color(0.055, 0.028, 0.016)}),
		"paint": _pbr_metal(Color(0.560, 0.390, 0.072), 0.52, 0.28,
			{"panel": 0.72, "seam": 0.30, "grime": 0.34, "wear": 0.38}),
		"exec_hull": _pbr_metal(Color(0.065, 0.074, 0.092), 0.24, 0.86,
			{"panel": 0.18, "seam": 0.42, "brush": 0.36, "grime": 0.10, "wear": 0.52,
			"edge": Color(0.48, 0.56, 0.68)}),
		"exec_white": _pbr_metal(Color(0.72, 0.75, 0.80), 0.28, 0.52,
			{"panel": 0.22, "seam": 0.36, "brush": 0.24, "grime": 0.08, "wear": 0.34}),
		"exec_gold": _pbr_metal(Color(0.80, 0.60, 0.24), 0.22, 0.94,
			{"panel": 0.40, "seam": 0.22, "brush": 0.48, "grime": 0.05, "wear": 0.52,
			"edge": Color(1.0, 0.88, 0.56)}),
		"canopy": _pbr_glass(Color(0.08, 0.22, 0.38), Color(0.85, 0.72, 0.40), 0.45),
		"amber": Kit.emissive(Color(0.98, 0.62, 0.10), 1.6, 0.16),
		"cyan": Kit.emissive(Color(0.28, 0.84, 1.0), 2.2, 0.14),
		"red_alarm": Kit.emissive(Color(1.0, 0.10, 0.06), 3.4, 0.14),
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
	env.tonemap_exposure = 1.04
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
	env.fog_light_color = Color(0.020, 0.038, 0.056)
	env.fog_light_energy = 0.32
	env.fog_depth_begin = 38.0 * U
	env.fog_depth_end = 260.0 * U
	env.fog_density = 0.35
	env.fog_sky_affect = 0.0

	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 2.2

	var we := WorldEnvironment.new()
	we.name = "HangarEnvRig"
	we.environment = env
	root.add_child(we)


# ================================================================== 独立悬空作战广场平台
static func _platform(root: Node3D) -> void:
	# 主作战圆盘（r = 21.5m，96 分段平滑圆盘 + 倒角外环）
	Geo.smooth_cylinder(root, PLAT_R * U, (PLAT_R - 0.8) * U, 1.4 * U, 96,
		Vector3(0.0, -0.70, 0.0) * U, _M["deck"])
	Kit.annulus(root, (PLAT_R - 1.1) * U, PLAT_R * U, 96, 0.025 * U, _M["steel_hot"])
	# 中央 Boss 系留转盘（r = 14.5m）
	Geo.smooth_cylinder(root, 14.5 * U, 14.5 * U, 0.06 * U, 96,
		Vector3(0.0, 0.03, 0.0) * U, _M["table"])
	Kit.annulus(root, 14.2 * U, 14.6 * U, 96, 0.068 * U, _M["amber"])
	# 8 道径向导槽与系留座
	for i in 8:
		var a := TAU * float(i) / 8.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var mid := d * 9.0 + Vector3(0.0, 0.04, 0.0)
		_b(root, Vector3(0.42, 0.04, 10.5), mid, _M["wall_dark"], Vector3(0.0, -a + PI * 0.5, 0.0))
		# 平台边缘倒角护栏立柱 + 警示灯
		var edge_p := d * (PLAT_R - 0.55)
		_b(root, Vector3(0.48, 0.85, 0.48), edge_p + Vector3(0.0, 0.42, 0.0), _M["steel"])
		Geo.smooth_cylinder(root, 0.14 * U, 0.18 * U, 0.22 * U, 16,
			(edge_p + Vector3(0.0, 0.94, 0.0)) * U, _M["amber"])
	# 平台外圈 24 组系留环 + 黄黑警戒带
	for i in 24:
		var a := TAU * float(i) / 24.0
		var p := Vector3(cos(a) * (PLAT_R - 0.45), 0.04, sin(a) * (PLAT_R - 0.45))
		_b(root, Vector3(2.4, 0.03, 0.36), p, _M["paint"] if i % 2 == 0 else _M["rubber"],
			Vector3(0.0, -a + PI * 0.5, 0.0))
	# 地面编号
	_label(root, "DOCK 03 // ORBITAL PLATFORM", Vector3(0.0, 0.06, 15.8), 1.0, Color(0.62, 0.72, 0.82), -90.0)


# ================================================================== 平台下方深渊结构
static func _abyss_structure(root: Node3D) -> void:
	# 平台底部放射状重型悬臂钢桁架 + 中央反应堆竖井伸向深渊
	Geo.smooth_cylinder(root, 6.2 * U, 4.4 * U, 34.0 * U, 36, Vector3(0.0, -18.0, 0.0) * U, _M["wall_dark"])
	for i in 8:
		var a := TAU * float(i) / 8.0 + PI / 8.0
		var d := Vector3(cos(a), 0.0, sin(a))
		Kit.tube(root, (d * 5.0 + Vector3(0.0, -16.0, 0.0)) * U,
			(d * (PLAT_R - 1.2) + Vector3(0.0, -1.2, 0.0)) * U, 0.48 * U, _M["hull"])
		# 竖向深渊指示红灯
		Geo.smooth_cylinder(root, 0.24 * U, 0.24 * U, 0.6 * U, 12,
			(d * 5.8 + Vector3(0.0, -12.0, 0.0)) * U, _M["red_alarm"])
	# 深渊远方纵向龙骨梁（营造百米纵深悬空感）
	for sx: float in [-22.0, 22.0]:
		_b(root, Vector3(2.2, 3.0, 195.0), Vector3(sx, -24.0, -78.0), _M["wall_dark"])
		for rz in range(-160, 20, 22):
			_b(root, Vector3(1.4, 28.0, 1.8), Vector3(sx, -11.0, float(rz)), _M["hull"])


# ================================================================== 半开放太空船坞巨构外壳 + 二阶段影子投影墙
static func _hangar_shell(root: Node3D, wall_slots: Array, lamps: Array) -> void:
	# 左右两侧巨型船坞侧壁（x = ±27m，z = -175..+26m，高 34m；+Z 端完全敞开面向太空）
	for side: float in [-1.0, 1.0]:
		var wx := side * WALL_X
		# 主侧墙板（靠近作战区 z=-24..+24 段使用稍亮细腻的 shadow_wall 方便二阶段清晰投射 Boss 与主角剪影）
		_b(root, Vector3(1.2, ROOF_H, 52.0), Vector3(wx + side * 0.6, ROOF_H * 0.5, 0.0), _M["shadow_wall"])
		# 深处逃生飞船泊位段侧壁（z = -175..-26m）
		_b(root, Vector3(1.6, ROOF_H + 10.0, 152.0), Vector3(wx + side * 0.8, (ROOF_H + 10.0) * 0.5 - 4.0, -101.0), _M["wall"])
		# 墙脚油污防撞裙板
		_b(root, Vector3(0.35, 2.2, 52.0), Vector3(wx - side * 0.18, 1.1, 0.0), _M["rust"])
		# 侧壁水平灯带（青蓝）
		_b(root, Vector3(0.18, 0.24, 190.0), Vector3(wx - side * 0.14, 4.2, -72.0), _M["cyan"])
		_b(root, Vector3(0.18, 0.22, 190.0), Vector3(wx - side * 0.14, 22.0, -72.0), _M["amber"])

		# 垂直重型肋柱 + 弯管管廊 + 高架走道
		for rz in range(-164, 25, 16):
			_b(root, Vector3(1.5, ROOF_H + 6.0, 1.6), Vector3(wx - side * 0.75, (ROOF_H + 4.0) * 0.5, float(rz)), _M["hull"])
			# 顶部折角拱肋（连接侧壁与屋顶）
			Kit.tube(root, Vector3(wx - side * 1.2, ROOF_H - 6.0, float(rz)) * U,
				Vector3(side * 16.0, ROOF_H + 1.5, float(rz)) * U, 0.65 * U, _M["steel"])
		# 侧墙大口径冷却管束 + 弯头
		for py: float in [12.5, 14.2, 15.9]:
			Geo.smooth_cylinder(root, 0.32 * U, 0.32 * U, 170.0 * U, 18,
				Vector3(wx - side * 1.2, py, -74.0) * U, _M["steel_hot"], Vector3(PI * 0.5, 0.0, 0.0))
			Geo.pipe_elbow(root, 1.2 * U, 0.32 * U, PI * 0.5, 10, 14,
				Vector3(wx - side * 1.2, py - 1.2, 11.0) * U, _M["steel_hot"], Vector3(0.0, PI * 0.5, 0.0))

		# 大型 Aethel Global 企业 Logo（印在左右巨墙上）
		var logo_mat := StandardMaterial3D.new()
		logo_mat.albedo_texture = load("res://assets/logos/aethel_global_mark.svg")
		logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		logo_mat.metallic = 0.65
		logo_mat.roughness = 0.32
		logo_mat.emission_enabled = true
		logo_mat.emission = Color(0.28, 0.46, 0.58)
		logo_mat.emission_energy_multiplier = 0.28
		var q_logo := Kit.quad(root, Vector2(14.0 * U, 14.0 * U),
			Vector3(wx - side * 0.12, 17.5, -4.0) * U, logo_mat,
			Vector3(0.0, -side * PI * 0.5, 0.0))
		q_logo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 注册二阶段 WallShadow 投影墙面（左右两侧各一面，法线指向场内）
		var inward := Vector3(-side, 0.0, 0.0)
		var wall_c := Vector3((wx - side * 0.16) * U, 14.0 * U, 0.0)
		var bx := Vector3(0.0, 0.0, side)
		var by := Vector3.UP
		var xf := Transform3D(Basis(bx, by, inward), wall_c)
		wall_slots.append({
			"plane": Plane(inward, wall_c),
			"xform": xf,
			"size": Vector2(48.0 * U, 28.0 * U),
		})
		lamps.append(Transform3D(Basis(bx, by, -inward), Vector3(-wx * 0.85 * U, 14.0 * U, 0.0)))

	# 顶部桁架天穹（半镂空，透出上方深空星光）
	for rz in range(-164, 25, 16):
		_b(root, Vector3(WALL_X * 2.0, 1.4, 1.5), Vector3(0.0, ROOF_H + 1.5, float(rz)), _M["hull"])
	for rx: float in [-16.0, 0.0, 16.0]:
		_b(root, Vector3(1.1, 1.0, 195.0), Vector3(rx, ROOF_H + 2.2, -74.0), _M["steel"])


# ================================================================== 波动能量屏障（广场与逃生飞船之间）
static func _energy_barrier(root: Node3D) -> Dictionary:
	var rig := Node3D.new()
	rig.name = "EnergyBarrierRig"
	root.add_child(rig)

	# 左右重型屏障发射塔
	for side: float in [-1.0, 1.0]:
		_b(rig, Vector3(2.2, 28.0, 2.4), Vector3(side * 25.0, 14.0, BARRIER_Z), _M["steel"])
		_b(rig, Vector3(0.45, 25.0, 0.45), Vector3(side * 23.7, 13.5, BARRIER_Z), _M["cyan"])

	if _barrier_shader == null:
		_barrier_shader = load(BARRIER_SHADER_PATH)
	var bmat := ShaderMaterial.new()
	bmat.shader = _barrier_shader
	bmat.set_shader_parameter("dissolve", 0.0)
	bmat.set_shader_parameter("opacity", 0.46)

	var quad := Kit.quad(rig, Vector2(48.0 * U, 27.0 * U),
		Vector3(0.0, 13.5, BARRIER_Z) * U, bmat)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	return {"node": rig, "mesh": quad, "mat": bmat}


# ================================================================== 100m 巨型企业逃生飞船 + 牵引能量束 + 机械臂
static func _escape_ship_bay(root: Node3D) -> Dictionary:
	var ship_rig := Node3D.new()
	ship_rig.name = "EscapeShipRig"
	var base_pos := SHIP_POS_M * U
	ship_rig.position = base_pos
	# 略微斜置，让玩家在百米外一眼看清 100m 船长 × 50m 宽高的宏大轮廓
	ship_rig.rotation = Vector3(0.04, 0.22, 0.0)
	root.add_child(ship_rig)

	var obs: Material = _M["exec_hull"]
	var pearl: Material = _M["exec_white"]
	var gold: Material = _M["exec_gold"]
	var steel: Material = _M["steel_hot"]
	var canopy: Material = _M["canopy"]

	# 1. 主船体（沿 X 轴长 100m，宽/高 ~42–50m，高分段超椭圆参数化放样）
	var body_secs: Array = [
		[-50.0 * U, 8.5 * U, 6.2 * U, 2.0 * U, 2.4],
		[-40.0 * U, 18.0 * U, 12.5 * U, 1.2 * U, 2.8],
		[-22.0 * U, 24.5 * U, 17.5 * U, 0.0, 3.0],
		[4.0 * U, 25.0 * U, 18.0 * U, 0.0, 3.0],
		[24.0 * U, 20.5 * U, 14.8 * U, -1.2 * U, 2.7],
		[38.0 * U, 13.2 * U, 9.6 * U, -2.5 * U, 2.3],
		[47.0 * U, 5.2 * U, 3.8 * U, -3.4 * U, 2.0],
		[52.0 * U, 0.8 * U, 0.6 * U, -3.8 * U, 2.0],
	]
	Geo.superellipse_loft(ship_rig, body_secs, 40, Vector3.ZERO, obs)

	# 2. 上层白色陶瓷隔热背脊与企业舰桥塔楼
	var spine_secs: Array = [
		[-36.0 * U, 9.5 * U, 4.2 * U, 14.5 * U, 2.6],
		[-12.0 * U, 15.0 * U, 6.8 * U, 17.2 * U, 2.8],
		[14.0 * U, 13.8 * U, 6.0 * U, 16.5 * U, 2.6],
		[30.0 * U, 8.0 * U, 3.0 * U, 13.0 * U, 2.2],
	]
	Geo.superellipse_loft(ship_rig, spine_secs, 32, Vector3.ZERO, pearl)

	# 舰桥全景黑金落地观景窗
	var bridge_secs: Array = [
		[12.0 * U, 2.2 * U, 1.4 * U, 20.2 * U, 2.2],
		[18.0 * U, 10.8 * U, 4.8 * U, 19.6 * U, 2.5],
		[28.0 * U, 9.6 * U, 4.2 * U, 17.8 * U, 2.4],
		[35.0 * U, 4.2 * U, 1.8 * U, 15.2 * U, 2.2],
	]
	Geo.superellipse_loft(ship_rig, bridge_secs, 28, Vector3.ZERO, canopy)

	# 3. 两侧巨型 NACA 翼型安定翼 + 金色端板 + 6 座拉瓦尔主推进喷管
	var nozzle_prof: Array = [
		[4.6 * U, -9.0 * U], [4.0 * U, -6.2 * U], [3.2 * U, -3.0 * U],
		[4.4 * U, 1.2 * U], [5.4 * U, 6.2 * U], [5.6 * U, 9.0 * U],
	]
	var plume_prof: Array = [
		[4.0 * U, 0.0], [3.4 * U, 5.5 * U], [2.2 * U, 13.0 * U], [0.8 * U, 20.0 * U], [0.1 * U, 24.0 * U],
	]
	if _thruster_shader == null:
		_thruster_shader = load(THRUSTER_SHADER_PATH)
	var thruster_mats: Array = []
	for side: float in [-1.0, 1.0]:
		Geo.airfoil_wing(ship_rig, 34.0 * U, 14.0 * U, 22.0 * U, -12.0 * U, 0.13, -2.0 * U, side,
			Vector3(4.0 * U, -1.0 * U, side * 19.0 * U), obs, 8, 16)
		Geo.chamfer_box(ship_rig, Vector3(14.0, 10.5, 1.2) * U,
			Vector3(-12.0, -1.5, side * 41.2) * U, gold, 0.35 * U)
		# 船体两侧金色舷线 + 发光舷窗带
		Geo.chamfer_box(ship_rig, Vector3(64.0, 1.2, 0.8) * U,
			Vector3(-2.0, 4.2, side * 24.8) * U, gold, 0.25 * U)
		Geo.chamfer_box(ship_rig, Vector3(48.0, 0.9, 0.5) * U,
			Vector3(2.0, 7.2, side * 24.4) * U, _M["warm"], 0.12 * U)
		# 每侧 3 座大型推进器（共 6 座）
		for ky: float in [-5.5, 3.5]:
			var npos := Vector3(-50.5, ky, side * 10.5) * U
			Geo.lathe(ship_rig, nozzle_prof, 28, npos, steel, Vector3(0.0, 0.0, PI * 0.5))
			var tmat := ShaderMaterial.new()
			tmat.shader = _thruster_shader
			tmat.set_shader_parameter("throttle", 0.45)
			thruster_mats.append(tmat)
			var plume := Geo.lathe(ship_rig, plume_prof, 20,
				Vector3(-56.5, ky, side * 10.5) * U, tmat, Vector3(0.0, 0.0, PI * 0.5))
			plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 4. 固定逃生飞船的 6 道牵引能量束 + 4 座巨型泊位机械臂（从船坞侧壁伸出悬空托举）
	var clamp_rig := Node3D.new()
	clamp_rig.name = "ShipClampsRig"
	root.add_child(clamp_rig)
	if _beam_shader == null:
		_beam_shader = load(BEAM_SHADER_PATH)
	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = _beam_shader

	for side: float in [-1.0, 1.0]:
		for bz: float in [-86.0, -118.0, -148.0]:
			var emit_p := Vector3(side * (WALL_X - 1.2), 20.0, bz) * U
			var target_p := Vector3(side * 12.0, 14.0, bz) * U
			# 发射器基座
			_b(clamp_rig, Vector3(2.8, 3.6, 3.6), Vector3(side * (WALL_X - 1.4), 20.0, bz), _M["steel"])
			# 牵引能量束
			var bm := Kit.tube(clamp_rig, emit_p, target_p, 0.58 * U, beam_mat)
			if bm != null:
				bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# 2 座巨型 articulated 机械泊位臂（每侧 2 座，共 4 座）
		for az: float in [-98.0, -136.0]:
			var shoulder := Vector3(side * (WALL_X - 1.2), 8.0, az) * U
			var elbow := Vector3(side * 19.5, 22.0, az + 4.0) * U
			var wrist := Vector3(side * 14.5, 16.5, az) * U
			Kit.tube(clamp_rig, shoulder, elbow, 1.15 * U, _M["hull"])
			Kit.tube(clamp_rig, elbow, wrist, 0.85 * U, _M["steel_hot"])
			Geo.smooth_cylinder(clamp_rig, 1.6 * U, 1.6 * U, 2.2 * U, 20, elbow, _M["paint"])
			Geo.smooth_cylinder(clamp_rig, 1.1 * U, 1.1 * U, 1.8 * U, 18, wrist, _M["amber"])

	var ship_light := OmniLight3D.new()
	ship_light.position = Vector3(0.0, 28.0, -90.0) * U
	ship_light.light_color = Color(0.55, 0.78, 1.0)
	ship_light.light_energy = 14.0
	ship_light.omni_range = 95.0 * U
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
		{"c": Vector3(-16.0, 12.0, -56.0), "r": 5.5, "sp": 0.42, "ph": 0.0},
		{"c": Vector3(17.0, 16.0, -72.0), "r": 6.2, "sp": -0.36, "ph": 1.8},
		{"c": Vector3(-12.0, 22.0, -96.0), "r": 8.0, "sp": 0.30, "ph": 3.4},
		{"c": Vector3(15.0, 9.0, -104.0), "r": 7.0, "sp": -0.45, "ph": 5.1},
	]
	for idx in specs.size():
		var sp: Dictionary = specs[idx]
		var dr := Node3D.new()
		dr.name = "MaintDroneRig%d" % idx
		dr.position = (sp["c"] as Vector3) * U
		root.add_child(dr)
		# 球形机身 + 焊枪机械臂 + 巡检探照灯
		var sph := SphereMesh.new()
		sph.radius = 0.85 * U
		sph.height = 1.70 * U
		sph.radial_segments = 24
		sph.rings = 14
		var mi := MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = _M["steel_hot"]
		dr.add_child(mi)
		Kit.torus(dr, 1.05 * U, 0.12 * U, Vector3.ZERO, _M["paint"], 24)
		Geo.smooth_cylinder(dr, 0.18 * U, 0.18 * U, 1.6 * U, 12,
			Vector3(0.0, -0.85, 0.65) * U, _M["steel"], Vector3(0.55, 0.0, 0.0))
		Geo.smooth_cylinder(dr, 0.22 * U, 0.22 * U, 0.18 * U, 12,
			Vector3(0.0, 0.15, 0.86) * U, _M["amber"], Vector3(PI * 0.5, 0.0, 0.0))
		drones.append({"node": dr, "center": (sp["c"] as Vector3) * U, "r": float(sp["r"]) * U,
			"sp": float(sp["sp"]), "ph": float(sp["ph"])})
	return drones


# ================================================================== 一/二阶段动态灯光组
static func _lighting(root: Node3D) -> Dictionary:
	# ---- 一阶段灯光组：亮度适中、冷暖平衡
	var p1 := Node3D.new()
	p1.name = "Phase1LightsRig"
	root.add_child(p1)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.70, 0.80, 0.94)
	sun.light_energy = 0.42
	sun.rotation_degrees = Vector3(-48.0, 26.0, 0.0)
	p1.add_child(sun)

	for lx: float in [-14.0, 0.0, 14.0]:
		for lz: float in [-14.0, 0.0, 14.0]:
			_b(p1, Vector3(3.2, 0.28, 0.9), Vector3(lx, ROOF_H - 0.6, lz), _M["wall_dark"])
			var lmp := _b(p1, Vector3(2.8, 0.08, 0.55), Vector3(lx, ROOF_H - 0.82, lz), _M["lamp"])
			lmp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var ol := OmniLight3D.new()
			ol.position = Vector3(lx, ROOF_H - 2.2, lz) * U
			ol.light_color = Color(0.80, 0.88, 1.0)
			ol.light_energy = 6.5
			ol.omni_range = 48.0 * U
			ol.omni_attenuation = 0.8
			ol.shadow_enabled = false
			p1.add_child(ol)

	# 飞船泊位区域冷蓝补光（一阶段清晰展示 100m 逃生飞船）
	for sz: float in [-65.0, -118.0]:
		var sl := OmniLight3D.new()
		sl.position = Vector3(0.0, 30.0, sz) * U
		sl.light_color = Color(0.68, 0.82, 1.0)
		sl.light_energy = 16.0
		sl.omni_range = 90.0 * U
		sl.shadow_enabled = false
		p1.add_child(sl)

	# ---- 二阶段灯光组：所有常规灯熄灭，仅留一盏单向聚光灯 + 红色警报灯（初始隐藏）
	var p2 := Node3D.new()
	p2.name = "Phase2LightsRig"
	p2.visible = false
	root.add_child(p2)

	# 单向主聚光灯（从左侧壁高处横扫中央 Boss 与主角，打亮对侧投影墙）
	var spot := SpotLight3D.new()
	spot.name = "Phase2Spot"
	spot.position = Vector3(-24.5, 16.0, 2.0) * U
	spot.look_at_from_position(spot.position, Vector3(26.0, 10.0, 0.0) * U, Vector3.UP)
	spot.light_color = Color(1.0, 0.86, 0.78)
	spot.light_energy = 26.0
	spot.spot_range = 78.0 * U
	spot.spot_angle = 54.0
	spot.spot_attenuation = 0.65
	spot.shadow_enabled = true
	p2.add_child(spot)

	# 对侧墙面暗红低照度底光（确保二阶段 WallShadow 黑色剪影在墙上轮廓锐利清晰）
	for side: float in [-1.0, 1.0]:
		var wall_wash := OmniLight3D.new()
		wall_wash.position = Vector3(side * 22.0, 13.0, 0.0) * U
		wall_wash.light_color = Color(0.95, 0.24, 0.16)
		wall_wash.light_energy = 6.0
		wall_wash.omni_range = 34.0 * U
		wall_wash.shadow_enabled = false
		p2.add_child(wall_wash)

	# 红色警报灯组（二阶段脉冲闪烁）
	var alarms: Array = []
	for side: float in [-1.0, 1.0]:
		for az: float in [-16.0, 0.0, 16.0]:
			var al := OmniLight3D.new()
			al.position = Vector3(side * (WALL_X - 1.5), 8.5, az) * U
			al.light_color = Color(1.0, 0.08, 0.04)
			al.light_energy = 8.0
			al.omni_range = 28.0 * U
			al.shadow_enabled = false
			p2.add_child(al)
			Geo.smooth_cylinder(p2, 0.35 * U, 0.35 * U, 0.9 * U, 14,
				Vector3(side * (WALL_X - 0.8), 8.5, az) * U, _M["red_alarm"])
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


# ================================================================== 小工具
static func _b(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var s := size * U
	var mdim := minf(s.x, minf(s.y, s.z))
	if mdim >= 0.22:
		return Geo.chamfer_box(parent, s, pos * U, mat, minf(mdim * 0.12, 0.18), rot)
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
