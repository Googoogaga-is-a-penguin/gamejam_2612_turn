class_name RooftopParkourArena
extends RefCounted
## 楼顶跑酷（rooftop_parkour）场景组装器：
##   - 预热 RooftopCityMaterials 材质与着色器
##   - 依次构建近景跑酷楼群（1/2/3号楼 + 停车坪 + 天桥 + S形通道）、4km×2km 下城区远景、
##     弯折河流 + 上城区高楼群 + 体积云层 + 260m 中心最高楼
##   - 配置赛博雨夜环境光照（ACES 色调映射、微雾保证 3km+ 远景清晰、天光月影、MultiMesh 斜落雨丝）

const U := 1.0 / 0.547

const CityMat := preload("../gfx/city_materials.gd")
const DowntownNear := preload("downtown_near_builder.gd")
const DowntownFar := preload("downtown_far_builder.gd")
const UptownRiver := preload("uptown_and_river_builder.gd")


static func nav_spec(_arena: Dictionary) -> Dictionary:
	return {
		"floor_margin": 0.4 * U,
		"walls_obstacles": false,
		"walls_sight": false,
		"cover_obstacles": true,
		"platforms": false,
	}


static func build(origin := Vector3.ZERO) -> Dictionary:
	var root := Node3D.new()
	root.name = "Arena_rooftop_parkour"
	root.position = origin

	CityMat.prewarm_all()

	var near: Dictionary = DowntownNear.build(root)
	var far_builder := DowntownFar.new()
	root.add_child(far_builder)
	far_builder.build()
	var uptown: Dictionary = UptownRiver.build(root)

	_build_environment(root)
	var rain_node: MultiMeshInstance3D = _build_rain_streaks(root)

	var platforms: Array = []
	for p in near.get("platforms", []):
		platforms.append(p)
	for p in uptown.get("platforms", []):
		platforms.append(p)

	var cover: Array = near.get("cover", [])
	var walls: Array = near.get("walls", [])
	var solid_boxes: Array[AABB] = []
	for sb in near.get("solid_boxes", []):
		solid_boxes.append(sb)
	var third_edge: Vector3 = near.get("third_edge_pos", Vector3(19.5 * U, 76.5 * U, -180.4 * U))
	var goal_center: Vector3 = uptown.get("goal_center", Vector3(0.0, 260.0 * U, -3500.0 * U))
	# 260m 中心最高楼四周防风护栏（南侧 X in [-10m, +10m] 保持敞开供蓝灯警车停靠）
	for rail_spec in [
		[Vector3(0.0, 260.6, -3529.4), Vector3(55.0, 1.2, 0.5)],
		[Vector3(-29.4, 260.6, -3500.0), Vector3(0.5, 1.2, 55.0)],
		[Vector3(29.4, 260.6, -3500.0), Vector3(0.5, 1.2, 55.0)],
		[Vector3(-18.6, 260.6, -3470.6), Vector3(17.2, 1.2, 0.5)],
		[Vector3(18.6, 260.6, -3470.6), Vector3(17.2, 1.2, 0.5)],
	]:
		var rc_u: Vector3 = rail_spec[0] * U
		var rs_u: Vector3 = rail_spec[1] * U
		solid_boxes.append(AABB(rc_u - rs_u * 0.5, rs_u))

	return {
		"node": root,
		"kind": "rooftop_parkour",
		"name_cn": "悬流踏破云飞",
		"hint": "在雨夜楼顶与悬浮车流间跳跃穿行 · 击破警车防线 · 乘目标蓝灯网约车登顶中心大厦",
		"floor_y": -80.0 * U,
		"abyss_platform_r": 0.2,
		"abyss_floor_y": -80.0 * U,
		"fall_kill_y": -45.0 * U,
		"bounds": AABB(),
		"walls": walls,
		"solid_boxes": solid_boxes,
		"cover": cover,
		"platforms": platforms,
		"camera_open": true,
		"ceiling": 0.0,
		"spawns": [],
		"wall_slots": [],
		"lamps": [],
		"anchors": [],
		"player_spawn": near["player_spawn"],
		"parking_center": near["parking_center"],
		"s_turn_points": near["s_turn_points"],
		"third_edge_pos": third_edge,
		"goal_center": goal_center,
		"goal_radius_u": float(uptown.get("goal_radius_u", 25.0 * U)),
		"traffic_anchors": {
			"third_edge": third_edge,
			"goal": goal_center,
		},
		"downtown_far": far_builder,
		"uptown_river": uptown,
		"rain_node": rain_node,
	}


static func _build_environment(root: Node3D) -> void:
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.015, 0.022, 0.040)
	sky_mat.sky_horizon_color = Color(0.055, 0.075, 0.115)
	sky_mat.ground_bottom_color = Color(0.008, 0.012, 0.022)
	sky_mat.ground_horizon_color = Color(0.042, 0.058, 0.092)
	sky_mat.sky_curve = 0.22
	sky_mat.sky_energy_multiplier = 0.96

	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.24, 0.30, 0.44)
	env.ambient_light_energy = 0.48
	env.ambient_light_sky_contribution = 0.35

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env.glow_enabled = true
	env.glow_intensity = 0.48
	env.glow_bloom = 0.14

	var main_loop := Engine.get_main_loop() as SceneTree
	var turn_session: Node = main_loop.root.get_node_or_null("TurnSession") if main_loop != null and main_loop.root != null else null
	var post_fx: bool = bool(turn_session.call("get_option", "display.post_fx", true)) if turn_session != null else true
	env.ssr_enabled = false
	env.ssao_enabled = post_fx
	env.ssao_radius = 1.0
	env.ssao_intensity = 1.0

	# 雨夜薄雾：保持 3km+ 远处高楼、巨型灯牌与河流倒影清晰可见
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.00011
	env.fog_light_color = Color(0.055, 0.075, 0.115)
	env.fog_sky_affect = 0.24

	var we := WorldEnvironment.new()
	we.name = "RainNightWorldEnv"
	we.environment = env
	root.add_child(we)

	var moon := DirectionalLight3D.new()
	moon.name = "MoonSkylight"
	moon.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	moon.light_color = Color(0.70, 0.82, 1.0)
	moon.light_energy = 0.92
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 260.0
	root.add_child(moon)

	# 城市底部霓虹散射反向补光（无阴影、朝上斜照，照亮高楼立面、金属桁架与连廊底部）
	var underglow := DirectionalLight3D.new()
	underglow.name = "CityUnderGlow"
	underglow.rotation_degrees = Vector3(36.0, 142.0, 0.0)
	underglow.light_color = Color(0.32, 0.58, 0.92)
	underglow.light_energy = 0.34
	underglow.shadow_enabled = false
	root.add_child(underglow)


static func _build_rain_streaks(root: Node3D) -> MultiMeshInstance3D:
	const COUNT := 320
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = COUNT

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var radius_u := 44.0
	var height_u := 42.0
	for i in COUNT:
		var ang := rng.randf_range(0.0, TAU)
		var r := sqrt(rng.randf()) * radius_u
		var px := cos(ang) * r
		var pz := sin(ang) * r
		var py := rng.randf_range(-height_u * 0.5, height_u * 0.5)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(px, py, pz)))
		var shade := rng.randf_range(0.75, 1.0)
		mm.set_instance_color(i, Color(shade, shade, 1.0, 1.0))
		mm.set_instance_custom_data(i, Color(
			rng.randf_range(0.05, 0.99),
			rng.randf_range(0.82, 1.24),
			rng.randf_range(0.05, 0.99),
			1.0
		))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "RainStreaksFX"
	mmi.multimesh = mm
	mmi.material_override = CityMat.get_rain_streaks("rooftop_rain", {
		"streak_size": Vector2(0.055, 1.85),
		"opacity": 0.52,
	})
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 64.0
	root.add_child(mmi)
	return mmi
