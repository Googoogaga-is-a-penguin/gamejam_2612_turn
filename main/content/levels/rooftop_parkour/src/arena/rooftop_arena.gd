extends RefCounted
## 楼顶跑酷 —— 静态起点区（A/B/C 三栋楼 + 停车坪 + 连廊 + 河岸占位）。
##
## 全部设计尺寸用**米**书写，落进 Godot 时一律乘 U（1 u = 0.547 m）。
## arena 字典里的 platforms / solids / cover / bounds / player_spawn 也全部是
## world units，后续 route / traffic 模块直接读写这个字典。
##
## 本文件只做「骨架可启动 + 主路线尺度准确 + 有碰撞元信息」。
## A/B/C 的美术细化、S 形障碍、门内景由 route agent 在
## src/route/route_builder.gd 里覆盖（见 build() 顶部的覆盖接口）。

const Kit := preload("res://src/arena/kit.gd")
const StreetSet := preload("res://city_street/src/arena/street_set.gd")
const ServiceLift := preload("res://city_street/src/arena/street_lift.gd")
const U := 1.0 / 0.547
const BALL := 1.2

# ---------------------------------------------------------------- 米制坐标
const A_CX := 0.0
const A_CZ := 1800.0
const A_BODY_HX := 30.0       # 60 × 60 楼体
const A_BODY_HZ := 30.0
const A_BODY_TOP := 70.0
const A_TOWER_HX := 20.0      # 40 × 40 楼顶平台
const A_TOWER_HZ := 20.0
const A_ROOF := 80.0
const A_Z0 := 1780.0
const A_Z1 := 1820.0

const B_NEAR := 1836.0
const B_FAR := 1916.0
const B_HX := 7.5
const B_HZ := 40.0
const B_DECK := 75.0
const B_PODIUM := 72.0
const B_TOWER_X0 := 7.5
const B_TOWER_X1 := 22.5
const B_TOWER_H := 320.0
const B_TOWER_HX := (B_TOWER_X1 - B_TOWER_X0) * 0.5
const B_TOWER_CX := (B_TOWER_X0 + B_TOWER_X1) * 0.5

const CORR_X := 0.0
const CORR_Z := 1932.0
const CORR_HX := 4.0         # 8 × 8 连廊
const CORR_HZ := 4.0
const CORR_TOP := 76.0
const CORR_BOTTOM := 72.0

const C_CX := 0.0
const C_CZ := 1968.0
const C_HX := 20.0           # 40 × 40
const C_HZ := 20.0
const C_TOP := 77.0
const C_Z0 := 1948.0
const C_Z1 := 1988.0

const RIVER_Z0 := 2000.0
const RIVER_Z1 := 3000.0
const RIVER_Y := -8.0

const SPAWN := Vector3(0.0, A_ROOF, 1792.0)
const SPAWN_YAW := PI

const GROUND_SHADER_PATH := "res://rooftop_parkour/src/arena/rooftop_ground.gdshader"

const ROOF_A_CHECKPOINT := Vector3(0.0, 80.0, 1792.0)
const PARKING_CHECKPOINT := Vector3(0.0, 75.0, 1852.0)
const ROOF_C_CHECKPOINT := Vector3(0.0, 77.0, 1962.0)

# 起点区 AABB（米）：nav/geometry 会按这张 AABB 建网格，不能给全图 4km。
const BOUNDS_M := AABB(Vector3(-150.0, 0.0, 1700.0), Vector3(300.0, 360.0, 310.0))

static var _M := {}
## route agent 的覆盖结果。关卡脚本在 super.start_level() 之前用
## set_route_override() 塞进来；为空时用本文件的 A/B/C 占位。
static var _route_override := {}


## route agent 接口：route/route_builder.gd 的 build() 返回 arena 字典后，
## 由 level/rooftop_level.gd 在运行时传进来（不写死 runtime 路径）。
static func set_route_override(data: Dictionary) -> void:
	_route_override = data.duplicate(true)


static func clear_route_override() -> void:
	_route_override = {}


static func nav_spec(arena: Dictionary) -> Dictionary:
	var route_spec: Variant = arena.get("nav_spec", {})
	if route_spec is Dictionary and not route_spec.is_empty():
		return route_spec
	return {
		"floor_margin": 0.4 * U,
		"walls_obstacles": false,
		"walls_sight": false,
		"cover_obstacles": false,
		"cover_shrink": BALL,
		"platforms": true,
	}


static func build(origin := Vector3.ZERO) -> Dictionary:
	if not _route_override.is_empty():
		print("[rooftop] route override active")
		return _finish_route_arena(_route_override, origin)

	print("[rooftop] route override missing, using built-in A/B/C placeholder")
	var root := Node3D.new()
	root.name = "Arena_rooftop_parkour"
	root.position = origin

	_mats()
	var walls: Array = []
	var cover: Array = []
	var platforms: Array = []
	var solids: Array = []

	_environment(root)
	_lower_city_placeholder(root)
	_building_a(root, cover, platforms, solids)
	_building_b(root, cover, platforms, solids)
	_corridor(root, cover, platforms, solids)
	_building_c(root, cover, platforms, solids)
	_lights(root)

	var bounds := AABB(BOUNDS_M.position * U, BOUNDS_M.size * U)
	var spawn := Transform3D(Basis(Vector3.UP, SPAWN_YAW), SPAWN * U)

	return {
		"node": root,
		"kind": "rooftop_parkour",
		"name_cn": "楼顶跑酷",
		"hint": "从 A 楼顶跳到 B 停车坪，穿过连廊到 C 楼顶，再跳上河上的车流。",
		"floor_y": 0.0,
		"bounds": bounds,
		"walls": walls,
		"cover": cover,
		"platforms": platforms,
		"solids": solids,
		"walkables": [],
		"camera_open": true,
		"ceiling": 0.0,
		"spawns": [],
		"wall_slots": [],
		"lamps": [],
		"player_spawn": spawn,
		"checkpoints": {
			"roof_a": {"pos": ROOF_A_CHECKPOINT * U, "yaw": SPAWN_YAW},
			"parking": {"pos": PARKING_CHECKPOINT * U, "yaw": SPAWN_YAW},
			"roof_c": {"pos": ROOF_C_CHECKPOINT * U, "yaw": SPAWN_YAW},
		},
		"route_guard": {"half_width": 45.0 * U, "z_min": 1755.0 * U, "z_max": 2008.0 * U},
	}


# ================================================================== route 覆盖
static func _finish_route_arena(arena: Dictionary, origin: Vector3) -> Dictionary:
	var out := arena.duplicate(true)
	var node: Node3D = out.get("node")
	if node != null:
		node.position += origin
		# RouteKit already batches by material and authored zone.
		node.set_meta(&"turn_already_batched", true)
	if not out.has("kind"):
		out["kind"] = "rooftop_parkour"
	if not out.has("name_cn"):
		out["name_cn"] = "楼顶跑酷"
	if not out.has("hint"):
		out["hint"] = "从 A 楼顶跳到 B 停车坪，穿过连廊到 C 楼顶，再跳上河上的车流。"
	if not out.has("floor_y"):
		out["floor_y"] = 0.0
	if not out.has("bounds") or (out["bounds"] is AABB and (out["bounds"] as AABB).size.length_squared() < 1.0):
		out["bounds"] = AABB(BOUNDS_M.position * U, BOUNDS_M.size * U)
	if not out.has("walls"):
		out["walls"] = []
	if not out.has("cover"):
		out["cover"] = []
	if not out.has("platforms"):
		out["platforms"] = []
	if not out.has("solids"):
		out["solids"] = []
	if not out.has("walkables"):
		out["walkables"] = []
	if not out.has("camera_open"):
		out["camera_open"] = true
	if not out.has("ceiling"):
		out["ceiling"] = 0.0
	if not out.has("spawns"):
		out["spawns"] = []
	if not out.has("wall_slots"):
		out["wall_slots"] = []
	if not out.has("lamps"):
		out["lamps"] = []
	if not out.has("player_spawn"):
		out["player_spawn"] = Transform3D(Basis(Vector3.UP, SPAWN_YAW), SPAWN * U)
	if node != null:
		_mount_service_lift(node, out)
	if not out.has("checkpoints"):
		out["checkpoints"] = {
			"roof_a": {"pos": ROOF_A_CHECKPOINT * U, "yaw": SPAWN_YAW},
			"parking": {"pos": PARKING_CHECKPOINT * U, "yaw": SPAWN_YAW},
			"roof_c": {"pos": ROOF_C_CHECKPOINT * U, "yaw": SPAWN_YAW},
		}
	return out


static func _mount_service_lift(node: Node3D, arena: Dictionary) -> void:
	var structure := StreetSet.new()
	structure.root.name = "RoofServiceLift"
	var spawn: Transform3D = arena["player_spawn"]
	var lift := ServiceLift.build(structure, spawn.origin / U + ServiceLift.ROOF, 1.0)
	node.add_child(structure.root)
	var solids: Array = arena["solids"]
	var first_index := solids.size()
	solids.append_array(structure.solids)
	var existing_bodies: Array = arena.get("dynamic_solid_indices", [])
	for door: Dictionary in lift.doors:
		existing_bodies.append(first_index + int(door.index))
	arena["dynamic_solid_indices"] = existing_bodies
	var nav: Dictionary = arena.get("nav_spec", {})
	if not nav.get("explicit_surfaces", false):
		return
	var footprint := structure.solids[0]
	for solid: AABB in structure.solids:
		footprint = footprint.merge(solid)
	var cutouts: Array = nav.get("cutouts", [])
	nav["cutouts"] = cutouts
	cutouts.append({
		"rect": Rect2(Vector2(footprint.position.x, footprint.position.z), Vector2(footprint.size.x, footprint.size.z)),
		"surface_y": spawn.origin.y,
		"height": footprint.end.y - spawn.origin.y,
		"region_id": "a_roof",
		"sight": true,
	})


# ================================================================== 材质
static func _mats() -> void:
	_M = {
		"facade": Kit.std(Color(0.125, 0.138, 0.162), 0.78, 0.22,
			{"noise": 3.4, "grime": 0.42, "bump": 0.22, "streak": 0.52,
			"dirt": Color(0.020, 0.024, 0.030)}),
		"facade_dark": Kit.std(Color(0.072, 0.084, 0.106), 0.82, 0.30,
			{"noise": 4.6, "grime": 0.46, "bump": 0.24, "streak": 0.60}),
		"deck": Kit.std(Color(0.165, 0.170, 0.178), 0.88, 0.04,
			{"noise": 9.0, "grime": 0.48, "bump": 0.30, "streak": 0.16,
			"dirt": Color(0.030, 0.030, 0.032)}),
		"deck_paint": Kit.std(Color(0.36, 0.33, 0.22), 0.80, 0.0,
			{"noise": 8.0, "grime": 0.52, "bump": 0.18}),
		"concrete": Kit.std(Color(0.185, 0.190, 0.198), 0.84, 0.02,
			{"noise": 5.6, "grime": 0.40, "bump": 0.26, "streak": 0.34}),
		"metal": Kit.std(Color(0.255, 0.268, 0.282), 0.42, 0.62,
			{"noise": 3.8, "grime": 0.20, "bump": 0.12, "streak": 0.20}),
		"metal_dark": Kit.std(Color(0.075, 0.082, 0.094), 0.52, 0.50,
			{"noise": 4.4, "grime": 0.32, "bump": 0.16}),
		"rust": Kit.std(Color(0.115, 0.070, 0.045), 0.82, 0.22,
			{"noise": 3.0, "grime": 0.82, "bump": 0.22, "streak": 0.62}),
		"glass": Kit.glass(Color(0.18, 0.32, 0.40), 0.28),
		"glass_warm": Kit.glass(Color(0.55, 0.30, 0.12), 0.35),
		"warm_room": Kit.std(Color(0.50, 0.34, 0.18), 0.72, 0.0,
			{"noise": 6.0, "grime": 0.24, "bump": 0.16}),
		"win_warm": Kit.emissive(Color(1.0, 0.68, 0.34), 1.15, 0.20),
		"win_cool": Kit.emissive(Color(0.36, 0.62, 0.92), 1.05, 0.18),
		"neon_cyan": Kit.emissive(Color(0.16, 0.82, 0.95), 2.6, 0.14),
		"neon_red": Kit.emissive(Color(1.0, 0.16, 0.10), 2.2, 0.16),
		"door_light": Kit.emissive(Color(1.0, 0.62, 0.28), 3.4, 0.14),
		"lamp": Kit.emissive(Color(0.90, 0.94, 1.0), 2.8, 0.12),
	}


# ================================================================== 环境（占位）
static func _environment(root: Node3D) -> void:
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.012, 0.020, 0.040)
	sky_mat.sky_horizon_color = Color(0.065, 0.085, 0.125)
	sky_mat.sky_curve = 0.18
	sky_mat.ground_bottom_color = Color(0.008, 0.010, 0.016)
	sky_mat.ground_horizon_color = Color(0.045, 0.050, 0.070)
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.10
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.24, 0.30, 0.42)
	env.ambient_light_energy = 0.78
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.28
	env.tonemap_white = 3.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 0.96
	env.glow_enabled = true
	env.glow_intensity = 0.80
	env.glow_strength = 0.92
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.040, 0.058, 0.085)
	env.fog_light_energy = 0.42
	env.fog_depth_begin = 180.0 * U
	env.fog_depth_end = 2400.0 * U
	env.fog_density = 0.55
	env.fog_sky_affect = 0.0
	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 1.8

	var we := WorldEnvironment.new()
	we.name = "RooftopEnvRig"
	we.environment = env
	root.add_child(we)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.62, 0.76, 1.0)
	moon.light_energy = 2.3
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	# 骨架阶段先关方向光阴影：320 m 的 B 塔会在 A 屋面投下一大片死黑；
	# 最终阴影/湿地反射交给 fx 模块。SSAO 仍保留接触阴影。
	moon.shadow_enabled = false
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	moon.directional_shadow_max_distance = 420.0 * U
	root.add_child(moon)
	moon.look_at_from_position(Vector3.ZERO, Vector3(-0.42, -0.78, -0.46).normalized(), Vector3.UP)

	var fill := DirectionalLight3D.new()
	fill.name = "CityFill"
	fill.light_color = Color(0.95, 0.48, 0.24)
	fill.light_energy = 0.55
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	fill.shadow_enabled = false
	root.add_child(fill)
	fill.look_at_from_position(Vector3.ZERO, Vector3(0.55, -0.30, 0.78).normalized(), Vector3.UP)


static func _ground_material(is_water: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(GROUND_SHADER_PATH)
	if is_water:
		mat.set_shader_parameter("base_color", Color(0.010, 0.026, 0.044))
		mat.set_shader_parameter("block_color", Color(0.016, 0.046, 0.075))
		mat.set_shader_parameter("tile", 90.0 * U)
		mat.set_shader_parameter("water", 1.0)
		mat.set_shader_parameter("wave_strength", 0.65)
		mat.set_shader_parameter("line_strength", 0.0)
		mat.set_shader_parameter("lamp_strength", 0.0)
		mat.set_shader_parameter("metallic_amount", 0.55)
		mat.set_shader_parameter("roughness_amount", 0.18)
	else:
		mat.set_shader_parameter("tile", 64.0 * U)
		mat.set_shader_parameter("block_scale", 2.0)
		mat.set_shader_parameter("line_strength", 0.16)
		mat.set_shader_parameter("lamp_strength", 0.10)
		mat.set_shader_parameter("metallic_amount", 0.06)
		mat.set_shader_parameter("roughness_amount", 0.92)
	return mat


static func _plane(root: Node3D, size_m: Vector2, center_m: Vector3, mat: Material,
		node_name := "Plane", group := "") -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = size_m * U
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = center_m * U
	if group != "":
		mi.add_to_group(group)
	root.add_child(mi)
	return mi


# ================================================================== 地面 / 河（占位）
static func _lower_city_placeholder(root: Node3D) -> void:
	# 下城区地面（z 0..2000），河面（z 2000..3000）低于岸 8 m，上城区地面（3000..8000）。
	# 这些占位面在 group "rooftop_placeholder" 里；river/fx 模块可直接隐藏/替换。
	_plane(root, Vector2(4000.0, RIVER_Z0), Vector3(0.0, 0.0, RIVER_Z0 * 0.5),
		_ground_material(false), "PlaceholderGroundLower", "rooftop_placeholder")
	_plane(root, Vector2(4000.0, 5000.0), Vector3(0.0, 0.0, 5500.0), _ground_material(false),
		"PlaceholderGroundUpper", "rooftop_placeholder")
	_plane(root, Vector2(4000.0, RIVER_Z1 - RIVER_Z0),
		Vector3(0.0, RIVER_Y, (RIVER_Z0 + RIVER_Z1) * 0.5), _ground_material(true),
		"PlaceholderRiver", "rooftop_placeholder")

	# 两岸挡墙（C 楼所在的岸线 z≈1988..2000）。
	_b(root, Vector3(4000.0, 8.0, 6.0), Vector3(0.0, -4.0, RIVER_Z0 + 2.0), _M["concrete"])
	_b(root, Vector3(4000.0, 8.0, 6.0), Vector3(0.0, -4.0, RIVER_Z1 - 2.0), _M["concrete"])
	# 岸线护栏柱（只做近处一排，读得出“河在这里”）。
	for i in range(-100, 101, 5):
		var x := float(i)
		_b(root, Vector3(0.22, 1.05, 0.22), Vector3(x, 0.52, 1999.2), _M["metal_dark"])
	_b(root, Vector3(4000.0, 0.10, 0.12), Vector3(0.0, 1.05, 1999.2), _M["neon_cyan"])


# ================================================================== A 楼
static func _building_a(root: Node3D, cover: Array, platforms: Array, solids: Array) -> void:
	_b(root, Vector3(A_BODY_HX * 2.0, A_BODY_TOP, A_BODY_HZ * 2.0),
		Vector3(A_CX, A_BODY_TOP * 0.5, A_CZ), _M["facade"])
	_b(root, Vector3(A_TOWER_HX * 2.0, A_ROOF - A_BODY_TOP, A_TOWER_HZ * 2.0),
		Vector3(A_CX, (A_BODY_TOP + A_ROOF) * 0.5, A_CZ), _M["facade_dark"])
	_b(root, Vector3(A_TOWER_HX * 2.0 + 0.5, 0.5, A_TOWER_HZ * 2.0 + 0.5),
		Vector3(A_CX, A_ROOF - 0.25, A_CZ), _M["deck"])

	solids.append(_aabb(Vector3(A_CX - A_BODY_HX, 0.0, A_CZ - A_BODY_HZ),
		Vector3(A_BODY_HX * 2.0, A_BODY_TOP, A_BODY_HZ * 2.0)))
	solids.append(_aabb(Vector3(A_CX - A_TOWER_HX, A_BODY_TOP, A_CZ - A_TOWER_HZ),
		Vector3(A_TOWER_HX * 2.0, A_ROOF - A_BODY_TOP, A_TOWER_HZ * 2.0)))
	platforms.append({"c": Vector3(A_CX, A_BODY_TOP, A_CZ) * U,
		"hx": A_TOWER_HX * U, "hz": A_TOWER_HZ * U, "h": A_ROOF * U})

	# 屋面边线 / 起跳警示带（只做视觉，屋面本身整块可站）。
	_b(root, Vector3(2.0, 0.03, A_TOWER_HZ * 2.0), Vector3(-8.0, A_ROOF + 0.02, A_CZ), _M["deck_paint"])
	_b(root, Vector3(2.0, 0.03, A_TOWER_HZ * 2.0), Vector3(8.0, A_ROOF + 0.02, A_CZ), _M["deck_paint"])
	_b(root, Vector3(A_TOWER_HX * 2.0, 0.035, 0.55), Vector3(A_CX, A_ROOF + 0.025, A_Z1 - 0.5), _M["deck_paint"])
	_dashes(root, Vector2(-19.0, A_Z1 - 1.4), Vector2(19.0, A_Z1 - 1.4), 1.4, 1.1, A_ROOF + 0.03, _M["neon_cyan"])

	# 三面 0.9 m 女儿墙（+Z 起跳边完全敞开）；只在东西两侧登记 cover，避免
	# 相机被低矮栏杆一直顶近。
	_b(root, Vector3(0.35, 0.9, A_TOWER_HZ * 2.0), Vector3(-A_TOWER_HX + 0.18, A_ROOF + 0.45, A_CZ), _M["concrete"])
	_b(root, Vector3(0.35, 0.9, A_TOWER_HZ * 2.0), Vector3(A_TOWER_HX - 0.18, A_ROOF + 0.45, A_CZ), _M["concrete"])
	_b(root, Vector3(A_TOWER_HX * 2.0, 0.9, 0.35), Vector3(A_CX, A_ROOF + 0.45, A_Z0 - 0.75), _M["concrete"])
	_chain_cover(cover, Vector2(-A_TOWER_HX + 0.18, A_Z0), Vector2(-A_TOWER_HX + 0.18, A_Z1),
		0.06, A_ROOF, A_ROOF + 0.9, false)
	_chain_cover(cover, Vector2(A_TOWER_HX - 0.18, A_Z0), Vector2(A_TOWER_HX - 0.18, A_Z1),
		0.06, A_ROOF, A_ROOF + 0.9, false)

	# 外立面窗带（占位，city/route 会替换）。
	_facade_bands(root, Vector2(A_CX, A_CZ), Vector2(A_BODY_HX, A_BODY_HZ), 8.0, 66.0, 6)

	# 屋面设备箱（不挡主路线，给尺度参照）。
	_b(root, Vector3(5.0, 2.2, 4.0), Vector3(-13.0, A_ROOF + 1.1, 1788.0), _M["metal_dark"])
	_b(root, Vector3(3.0, 1.4, 3.0), Vector3(13.0, A_ROOF + 0.7, 1810.0), _M["rust"])
	_omni(root, Vector3(13.0, A_ROOF + 1.8, 1810.0), Color(1.0, 0.62, 0.30), 1.4, 16.0)
	_b(root, Vector3(4.5, 1.0, 2.6), Vector3(-15.0, A_ROOF + 0.5, 1812.0), _M["metal"])
	_b(root, Vector3(2.4, 0.9, 2.4), Vector3(14.0, A_ROOF + 0.45, 1787.0), _M["metal_dark"])
	_b(root, Vector3(0.35, 5.0, 0.35), Vector3(-17.0, A_ROOF + 2.5, 1793.0), _M["metal_dark"])
	_b(root, Vector3(0.6, 0.16, 0.6), Vector3(-17.0, A_ROOF + 5.0, 1793.0), _M["neon_red"])


# ================================================================== B 楼 + 停车坪
static func _building_b(root: Node3D, cover: Array, platforms: Array, solids: Array) -> void:
	# 停车坪下方体量（15 × 80，顶 75 m）。
	_b(root, Vector3(B_HX * 2.0, B_DECK, B_HZ * 2.0),
		Vector3(0.0, B_DECK * 0.5, (B_NEAR + B_FAR) * 0.5), _M["facade"])
	# 停车坪楼板（72..75）。
	_b(root, Vector3(B_HX * 2.0 + 0.4, 0.55, B_HZ * 2.0 + 0.4),
		Vector3(0.0, B_DECK - 0.275, (B_NEAR + B_FAR) * 0.5), _M["deck"])

	# 更高的 B 楼主塔：贴在停车坪 +X 侧（x 7.5..22.5），从地面到 320 m。
	_b(root, Vector3(B_TOWER_HX * 2.0, B_TOWER_H, B_HZ * 2.0),
		Vector3(B_TOWER_CX, B_TOWER_H * 0.5, (B_NEAR + B_FAR) * 0.5), _M["facade_dark"])
	_b(root, Vector3(B_TOWER_HX * 2.0 + 0.6, 0.7, B_HZ * 2.0 + 0.6),
		Vector3(B_TOWER_CX, B_TOWER_H + 0.35, (B_NEAR + B_FAR) * 0.5), _M["metal_dark"])
	_facade_bands(root, Vector2(B_TOWER_CX, (B_NEAR + B_FAR) * 0.5),
		Vector2(B_TOWER_HX, B_HZ), 84.0, 300.0, 9)
	_facade_bands(root, Vector2(B_TOWER_CX, (B_NEAR + B_FAR) * 0.5),
		Vector2(B_TOWER_HX, B_HZ), 12.0, 68.0, 5)

	solids.append(_aabb(Vector3(-B_HX, 0.0, B_NEAR), Vector3(B_HX * 2.0, B_DECK, B_FAR - B_NEAR)))
	solids.append(_aabb(Vector3(B_TOWER_X0, 0.0, B_NEAR),
		Vector3(B_TOWER_X1 - B_TOWER_X0, B_TOWER_H, B_FAR - B_NEAR)))
	platforms.append({"c": Vector3(0.0, B_PODIUM, (B_NEAR + B_FAR) * 0.5) * U,
		"hx": B_HX * U, "hz": B_HZ * U, "h": B_DECK * U})

	# 停车位划线 + 落点线。
	for z in range(1844, 1912, 8):
		_b(root, Vector3(12.0, 0.03, 0.16), Vector3(0.0, B_DECK + 0.02, float(z)), _M["deck_paint"])
	_b(root, Vector3(15.0, 0.04, 0.35), Vector3(0.0, B_DECK + 0.03, B_NEAR + 4.0), _M["neon_cyan"])

	# 西侧长边 1.2 m 栏杆 + 近端（落点开口以东）栏杆。
	_b(root, Vector3(0.16, 1.2, B_FAR - B_NEAR), Vector3(-B_HX + 0.08, B_DECK + 0.6,
		(B_NEAR + B_FAR) * 0.5), _M["metal"])
	_b(root, Vector3(5.0, 1.2, 0.16), Vector3(5.0, B_DECK + 0.6, B_NEAR + 0.08), _M["metal"])
	_chain_cover(cover, Vector2(-B_HX + 0.08, B_NEAR), Vector2(-B_HX + 0.08, B_FAR),
		0.07, B_DECK, B_DECK + 1.2, false)
	_chain_cover(cover, Vector2(2.5, B_NEAR + 0.08), Vector2(B_HX, B_NEAR + 0.08),
		0.07, B_DECK, B_DECK + 1.2, false)

	# 停车坪 +X 侧就是 B 主塔外墙：整段挡住玩家（门也锁着）。
	_chain_cover(cover, Vector2(B_TOWER_X0 - 0.06, B_NEAR), Vector2(B_TOWER_X0 - 0.06, B_FAR),
		0.10, B_DECK, B_DECK + 4.0, true)

	# 悬挑支撑斜撑（从塔身 60 m 斜到停车坪外沿 72 m）。
	for z in [1852.0, 1900.0]:
		Kit.tube(root, Vector3(B_TOWER_X0, 58.0, z) * U, Vector3(-B_HX + 0.4, 71.6, z) * U,
			0.22 * U, _M["metal_dark"])
		Kit.tube(root, Vector3(B_TOWER_X0, 66.0, z) * U, Vector3(-B_HX + 0.4, 73.8, z) * U,
			0.14 * U, _M["metal"])

	# 楼顶航空障碍灯。
	for y in [120.0, 220.0, 316.0]:
		_b(root, Vector3(0.5, 0.5, 0.5), Vector3(B_TOWER_CX, y, B_FAR - 1.0), _M["neon_red"])
		_omni(root, Vector3(B_TOWER_CX, y, B_FAR - 1.0), Color(1.0, 0.10, 0.06), 2.2, 22.0)

	_locked_door(root, cover, solids)


## 近端楼体墙上的锁门：一个外凸 2.6 m 的玻璃门斗，里面有暖光内饰。
static func _locked_door(root: Node3D, cover: Array, solids: Array) -> void:
	var x0 := 4.9
	var x1 := B_TOWER_X0
	var z0 := 1838.2
	var z1 := 1841.4
	var y0 := B_DECK
	var y1 := B_DECK + 3.0
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var cy := (y0 + y1) * 0.5

	# 门斗外壳：地、顶、两侧墙、后墙（后墙贴着塔身）。
	_b(root, Vector3(x1 - x0, 0.16, z1 - z0), Vector3(cx, y0 + 0.08, cz), _M["metal_dark"])
	_b(root, Vector3(x1 - x0, 0.16, z1 - z0), Vector3(cx, y1 - 0.08, cz), _M["metal_dark"])
	_b(root, Vector3(x1 - x0, y1 - y0, 0.16), Vector3(cx, cy, z0 + 0.08), _M["metal"])
	_b(root, Vector3(x1 - x0, y1 - y0, 0.16), Vector3(cx, cy, z1 - 0.08), _M["metal"])
	_b(root, Vector3(0.12, y1 - y0, z1 - z0), Vector3(x1 - 0.06, cy, cz), _M["warm_room"])
	# 内饰：柜台、后墙灯带、地面暖色。
	_b(root, Vector3(1.4, 0.9, 0.7), Vector3(x1 - 1.0, y0 + 0.45, cz - 0.6), _M["metal"])
	_b(root, Vector3(1.6, 0.10, 0.12), Vector3(x1 - 0.9, y1 - 0.6, cz), _M["door_light"])
	_b(root, Vector3(2.2, 0.04, 2.6), Vector3(cx, y0 + 0.18, cz), _M["deck_paint"])
	# 玻璃门 + 门框。
	var door := _b(root, Vector3(0.08, 2.35, 1.55), Vector3(x0 + 0.04, y0 + 1.2, cz), _M["glass_warm"])
	door.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_b(root, Vector3(0.12, 2.55, 0.10), Vector3(x0, y0 + 1.27, cz - 0.84), _M["metal"])
	_b(root, Vector3(0.12, 2.55, 0.10), Vector3(x0, y0 + 1.27, cz + 0.84), _M["metal"])
	_b(root, Vector3(0.12, 0.10, 1.78), Vector3(x0, y0 + 2.52, cz), _M["metal"])
	_b(root, Vector3(0.10, 0.10, 0.55), Vector3(x0 - 0.10, y0 + 1.15, cz + 0.45), _M["metal"])
	_b(root, Vector3(0.10, 0.10, 0.55), Vector3(x0 - 0.10, y0 + 1.15, cz - 0.45), _M["metal"])

	var lamp := OmniLight3D.new()
	lamp.name = "DoorInteriorLight"
	lamp.position = Vector3(cx + 0.3, y0 + 2.1, cz) * U
	lamp.light_color = Color(1.0, 0.64, 0.30)
	lamp.light_energy = 5.5
	lamp.omni_range = 7.0 * U
	lamp.omni_attenuation = 0.9
	lamp.shadow_enabled = false
	root.add_child(lamp)

	var sign := Label3D.new()
	sign.text = "LOCKED // 仅员工"
	sign.font_size = 44
	sign.pixel_size = 0.0045
	sign.modulate = Color(1.0, 0.55, 0.28)
	sign.position = Vector3(x0 - 0.02, y0 + 0.72, cz) * U
	sign.rotation_degrees = Vector3(0.0, -90.0, 0.0)
	sign.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	root.add_child(sign)

	solids.append(_aabb(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0)))
	_chain_cover(cover, Vector2(x0 - 0.04, z0), Vector2(x0 - 0.04, z1), 0.10, y0, y1, true)
	_chain_cover(cover, Vector2(x0, z0 - 0.04), Vector2(x1, z0 - 0.04), 0.10, y0, y1, true)
	_chain_cover(cover, Vector2(x0, z1 + 0.04), Vector2(x1, z1 + 0.04), 0.10, y0, y1, true)


# ================================================================== 连廊
static func _corridor(root: Node3D, cover: Array, platforms: Array, solids: Array) -> void:
	_b(root, Vector3(CORR_HX * 2.0, CORR_TOP - CORR_BOTTOM, CORR_HZ * 2.0),
		Vector3(CORR_X, (CORR_BOTTOM + CORR_TOP) * 0.5, CORR_Z), _M["concrete"])
	_b(root, Vector3(CORR_HX * 2.0 + 0.4, 0.35, CORR_HZ * 2.0 + 0.4),
		Vector3(CORR_X, CORR_TOP - 0.17, CORR_Z), _M["deck"])
	_b(root, Vector3(CORR_HX * 2.0, 0.35, CORR_HZ * 2.0),
		Vector3(CORR_X, CORR_BOTTOM + 0.2, CORR_Z), _M["metal_dark"])

	solids.append(_aabb(Vector3(CORR_X - CORR_HX, CORR_BOTTOM, CORR_Z - CORR_HZ),
		Vector3(CORR_HX * 2.0, CORR_TOP - CORR_BOTTOM, CORR_HZ * 2.0)))
	platforms.append({"c": Vector3(CORR_X, CORR_BOTTOM, CORR_Z) * U,
		"hx": CORR_HX * U, "hz": CORR_HZ * U, "h": CORR_TOP * U})

	# 两侧 1.1 m 栏杆（两端敞开，玩家从近端落到远端起跳）。
	for sx in [-1.0, 1.0]:
		_b(root, Vector3(0.12, 1.1, CORR_HZ * 2.0), Vector3(CORR_X + sx * (CORR_HX - 0.06),
			CORR_TOP + 0.55, CORR_Z), _M["metal"])
		_chain_cover(cover, Vector2(CORR_X + sx * (CORR_HX - 0.06), CORR_Z - CORR_HZ),
			Vector2(CORR_X + sx * (CORR_HX - 0.06), CORR_Z + CORR_HZ),
			0.05, CORR_TOP, CORR_TOP + 1.1, false)
	# 连廊底部斜拉索，读得出它挂在两岸之间。
	for sx in [-1.0, 1.0]:
		Kit.tube(root, Vector3(CORR_X + sx * (CORR_HX - 0.3), CORR_BOTTOM, CORR_Z - 3.6) * U,
			Vector3(CORR_X + sx * (CORR_HX + 1.2), 66.0, CORR_Z - 8.0) * U, 0.10 * U, _M["metal_dark"])
		Kit.tube(root, Vector3(CORR_X + sx * (CORR_HX - 0.3), CORR_BOTTOM, CORR_Z + 3.6) * U,
			Vector3(CORR_X + sx * (CORR_HX + 1.2), 66.0, CORR_Z + 8.0) * U, 0.10 * U, _M["metal_dark"])


# ================================================================== C 楼
static func _building_c(root: Node3D, cover: Array, platforms: Array, solids: Array) -> void:
	_b(root, Vector3(C_HX * 2.0, C_TOP, C_HZ * 2.0), Vector3(C_CX, C_TOP * 0.5, C_CZ), _M["facade"])
	_b(root, Vector3(C_HX * 2.0 + 0.5, 0.5, C_HZ * 2.0 + 0.5),
		Vector3(C_CX, C_TOP - 0.25, C_CZ), _M["deck"])
	solids.append(_aabb(Vector3(C_CX - C_HX, 0.0, C_CZ - C_HZ),
		Vector3(C_HX * 2.0, C_TOP, C_HZ * 2.0)))
	platforms.append({"c": Vector3(C_CX, 0.0, C_CZ) * U,
		"hx": C_HX * U, "hz": C_HZ * U, "h": C_TOP * U})

	# 河侧边缘完全敞开；东西两侧做 0.8 m 矮墙（视觉 + cover）。
	for sx in [-1.0, 1.0]:
		_b(root, Vector3(0.3, 0.8, C_HZ * 2.0), Vector3(C_CX + sx * (C_HX - 0.15),
			C_TOP + 0.4, C_CZ), _M["concrete"])
		_chain_cover(cover, Vector2(C_CX + sx * (C_HX - 0.15), C_Z0),
			Vector2(C_CX + sx * (C_HX - 0.15), C_Z1), 0.06, C_TOP, C_TOP + 0.8, false)

	# 近边落点线（从连廊跳过来）。
	_b(root, Vector3(12.0, 0.04, 0.35), Vector3(0.0, C_TOP + 0.03, C_Z0 + 3.0), _M["neon_cyan"])
	# 河侧观景线。
	_b(root, Vector3(30.0, 0.04, 0.30), Vector3(0.0, C_TOP + 0.03, C_Z1 - 1.0), _M["deck_paint"])
	_facade_bands(root, Vector2(C_CX, C_CZ), Vector2(C_HX, C_HZ), 9.0, 75.0, 8)
	_omni(root, Vector3(0.0, C_TOP + 2.2, C_Z1 - 5.0), Color(0.55, 0.80, 1.0), 2.2, 30.0)


# ================================================================== 灯光
static func _lights(root: Node3D) -> void:
	# 起点补光（夜景可读性，不是最终布光）。
	_omni(root, Vector3(0.0, 84.0, 1798.0), Color(0.72, 0.84, 1.0), 3.4, 48.0)
	_omni(root, Vector3(-12.0, 82.0, 1812.0), Color(1.0, 0.56, 0.22), 2.2, 24.0)
	_omni(root, Vector3(1.0, 90.0, 1760.0), Color(0.55, 0.72, 1.0), 2.0, 40.0)
	# 停车坪。
	for z in [1844.0, 1856.0, 1868.0, 1880.0, 1892.0, 1904.0, 1912.0]:
		_b(root, Vector3(2.2, 0.10, 0.22), Vector3(-5.8, B_DECK + 3.2, z), _M["lamp"])
		_omni(root, Vector3(-5.8, B_DECK + 3.0, z), Color(0.80, 0.90, 1.0), 2.6, 20.0, 0.75)
	# 连廊。
	_b(root, Vector3(2.4, 0.08, 0.18), Vector3(0.0, CORR_TOP + 2.1, CORR_Z), _M["lamp"])
	_omni(root, Vector3(0.0, CORR_TOP + 1.9, CORR_Z), Color(0.82, 0.92, 1.0), 2.0, 15.0)
	# C 楼顶。
	_omni(root, Vector3(0.0, C_TOP + 4.0, C_Z0 + 4.0), Color(0.78, 0.88, 1.0), 3.2, 30.0)
	_omni(root, Vector3(0.0, C_TOP + 5.0, C_CZ + 8.0), Color(0.68, 0.84, 1.0), 3.0, 34.0)
	_b(root, Vector3(32.0, 0.06, 0.35), Vector3(0.0, C_TOP + 0.04, C_Z0 + 1.2), _M["neon_cyan"])
	_b(root, Vector3(30.0, 1.1, 0.12), Vector3(0.0, C_TOP - 2.6, C_Z0 - 0.08), _M["neon_cyan"])
	_b(root, Vector3(16.0, 0.25, 0.12), Vector3(0.0, C_TOP - 8.0, C_Z0 - 0.08), _M["win_warm"])


# ================================================================== 工具
static func _b(parent: Node3D, size_m: Vector3, pos_m: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	return Kit.box(parent, size_m * U, pos_m * U, mat, rot)


static func _aabb(pos_m: Vector3, size_m: Vector3) -> AABB:
	return AABB(pos_m * U, size_m * U)


## cover 圆链：phys_r 是物理半径（米），引擎会再减 1.2 的世界单位膨胀。
static func _chain_cover(cover: Array, a: Vector2, b: Vector2, phys_r: float,
		base_y: float, top_y: float, cam: bool) -> void:
	var d := b - a
	var total := d.length()
	if total < 0.05:
		return
	d /= total
	var step := 1.0
	var n := int(ceil(total / step))
	for i in range(n + 1):
		var p: Vector2 = a + d * minf(float(i) * step, total)
		cover.append({
			"c": Vector3(p.x, base_y, p.y) * U,
			"r": phys_r * U + BALL,
			"h": maxf(0.05, top_y - base_y) * U,
			"cam": cam,
		})


static func _omni(root: Node3D, pos_m: Vector3, color: Color, energy: float,
		range_m: float, attenuation := 1.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos_m * U
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m * U
	l.omni_attenuation = attenuation
	l.shadow_enabled = false
	root.add_child(l)
	return l


static func _dashes(root: Node3D, a: Vector2, b: Vector2, dash_m: float, gap_m: float,
		y_m: float, mat: Material) -> void:
	var d := b - a
	var total := d.length()
	if total < 0.01:
		return
	d /= total
	var n := int(total / (dash_m + gap_m))
	for i in n:
		var s := float(i) * (dash_m + gap_m) + dash_m * 0.5
		var c := a + d * s
		_b(root, Vector3(dash_m, 0.02, 0.16), Vector3(c.x, y_m, c.y), mat)


## 简单窗带：在楼体四个立面按高度循环放几条细长自发光条带。
static func _facade_bands(root: Node3D, center: Vector2, half: Vector2,
		y0: float, y1: float, count: int) -> void:
	var warm: Material = _M["win_warm"]
	var cool: Material = _M["win_cool"]
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var y := lerpf(y0, y1, t)
		var mat: Material = warm if (i % 3) == 0 else cool
		var w := half.x * 1.1
		_b(root, Vector3(w, 0.20, 0.10), Vector3(center.x, y, center.y - half.y - 0.03), mat)
		_b(root, Vector3(w, 0.20, 0.10), Vector3(center.x, y + 0.7, center.y + half.y + 0.03), mat)
		var w2 := half.y * 1.1
		_b(root, Vector3(0.10, 0.20, w2), Vector3(center.x - half.x - 0.03, y + 0.35, center.y), mat)
		_b(root, Vector3(0.10, 0.20, w2), Vector3(center.x + half.x + 0.03, y + 0.35, center.y), mat)
