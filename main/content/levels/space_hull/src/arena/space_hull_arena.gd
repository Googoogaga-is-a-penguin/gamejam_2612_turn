extends RefCounted
## 自由号星舰外侧（3 km 帝国歼星舰构型）：
##   - 船长 3,000 m（船头 z = +1500 m，船尾 z = -1500 m），船尾最宽 1,360 m，深 420 m
##   - 棱角分明的多层阶梯装甲、多层高耸舰桥与分舰桥、侧面大量舷窗、复杂天线桁架（无太阳能板）
##   - 非重复多尺度写实金属装甲着色器 + 数千个 MultiMesh 3D 表面构件（杜绝 >100m² 重复与 >500m² 光滑面）
##   - Aethel Global 企业 Logo 喷涂、船尾巨型推进器阵列与超长橙红色尾焰、推进器旁船坞入口
##   - 3 段防空激光阵列（覆盖对应舰身纵轴区间）、10 组动态摆动强光探照灯
##   - 遥远地球（动态云气）+ 远距离点状太阳（火星/小行星带级弱环境光）

const U := 1.0 / 0.547
const SKY_SHADER := preload("res://space_hull/gfx/space_sky.gdshader")
const EARTH_SHADER := preload("res://space_hull/gfx/earth_distant.gdshader")
const HULL_SHADER := preload("res://space_hull/gfx/starship_hull.gdshader")
const LOGO_TEX := preload("res://assets/logos/aethel_global_stencil.svg")

# 3 km 星舰尺度（真实米）
const SHIP_LEN_M := 3000.0
const BOW_Z_M := 1500.0
const STERN_Z_M := -1500.0
const STERN_HALF_W_M := 680.0
const HULL_DEPTH_M := 410.0

# 均匀分布的关卡纵轴坐标（真实米，从船头 z=+1200m 向船尾 z=-1360m 推进）
const SPAWN_Z_M := 1200.0
const WAVE1_Z_M := 840.0
const AA1_Z_MAX_M := 660.0
const AA1_Z_MIN_M := 480.0
const WAVE2_Z_M := 240.0
const AA2_Z_MAX_M := 60.0
const AA2_Z_MIN_M := -120.0
const WAVE3_Z_M := -360.0
const AA3_Z_MAX_M := -540.0
const AA3_Z_MIN_M := -720.0
const DOCK_Z_M := -1320.0

const SUN_DIR := Vector3(-0.62, 0.34, -0.71)


static func half_width_at_z_m(z_m: float) -> float:
	# z = +1500 (船头尖端) -> 22m；z = -1500 (船尾) -> 680m
	var t := clampf((BOW_Z_M - z_m) / SHIP_LEN_M, 0.0, 1.0)
	return lerpf(22.0, STERN_HALF_W_M, pow(t, 0.94))


static func dorsal_y_at_z_m(z_m: float) -> float:
	# 船背微倾：船头约 y=0m，越靠近船尾装甲甲板略微抬升至 y=+42m
	var t := clampf((BOW_Z_M - z_m) / SHIP_LEN_M, 0.0, 1.0)
	return lerpf(0.0, 42.0, t)


static func build(origin := Vector3.ZERO) -> Dictionary:
	var root := Node3D.new()
	root.name = "Arena_space_hull"
	root.position = origin

	var hull_mat := ShaderMaterial.new()
	hull_mat.shader = HULL_SHADER

	var dark_hull_mat := ShaderMaterial.new()
	dark_hull_mat.shader = HULL_SHADER
	dark_hull_mat.set_shader_parameter("base_color", Vector3(0.16, 0.18, 0.21))
	dark_hull_mat.set_shader_parameter("dark_plate", Vector3(0.09, 0.10, 0.12))

	var steel_mat := _metal_mat(Color(0.22, 0.24, 0.28), 0.86, 0.34)
	var dark_steel := _metal_mat(Color(0.11, 0.13, 0.16), 0.88, 0.40)
	var window_warm := _emissive_mat(Color(1.0, 0.78, 0.45), 2.4)
	var window_cool := _emissive_mat(Color(0.62, 0.84, 1.0), 2.2)

	_build_environment(root)
	_build_celestial_bodies(root)
	_build_wedge_hull(root, hull_mat, dark_hull_mat)
	_build_command_bridge(root, hull_mat, dark_steel, window_cool, window_warm)
	_build_greebles_and_antennas(root, steel_mat, dark_steel, window_warm, window_cool)
	_build_corporate_logos(root)
	_build_lab_breach(root, dark_steel)
	var thrusters := _build_stern_thrusters(root, dark_steel)
	var dock_info := _build_stern_dock(root, dark_steel, steel_mat)
	var aa_zones := _build_aa_zones(root, dark_steel)
	var searchlights := _build_searchlights(root, dark_steel)

	# 桁架外伸式能量枢纽锚点（每个枢纽位于对应波次空域外侧，通过 42~52m 桁架伸出至太空）
	var hub_specs := [
		{
			"hub_pos": Vector3(26.0, dorsal_y_at_z_m(WAVE1_Z_M) + 56.0, WAVE1_Z_M - 32.0) * U,
			"hull_anchor": Vector3(14.0, dorsal_y_at_z_m(WAVE1_Z_M) + 2.0, WAVE1_Z_M - 32.0) * U,
		},
		{
			"hub_pos": Vector3(-30.0, dorsal_y_at_z_m(WAVE2_Z_M) + 60.0, WAVE2_Z_M - 34.0) * U,
			"hull_anchor": Vector3(-16.0, dorsal_y_at_z_m(WAVE2_Z_M) + 6.0, WAVE2_Z_M - 34.0) * U,
		},
		{
			"hub_pos": Vector3(28.0, dorsal_y_at_z_m(WAVE3_Z_M) + 64.0, WAVE3_Z_M - 36.0) * U,
			"hull_anchor": Vector3(16.0, dorsal_y_at_z_m(WAVE3_Z_M) + 10.0, WAVE3_Z_M - 36.0) * U,
		},
	]

	var spawn_pos := Vector3(0.0, dorsal_y_at_z_m(SPAWN_Z_M) + 52.0, SPAWN_Z_M) * U
	# 面向船尾 (-Z)，Basis.IDENTITY 默认前向即为 -Z
	var spawn := Transform3D(Basis.IDENTITY, spawn_pos)

	return {
		"node": root,
		"kind": "space_hull",
		"name_cn": "自由号 · 外壳空域",
		"hint": "零重力太空战：Z/X 滚转 · WASD+Shift 推进 · 空格 向上推进 · 摧毁桁架能量枢纽解除防空激光",
		"floor_y": -10000.0,
		"bounds": AABB(), # 无限外层空间，不设空气墙边界
		"walls": [],
		"cover": [],
		"platforms": [],
		"camera_open": true,
		"ceiling": 0.0,
		"spawns": [],
		"wall_slots": [],
		"lamps": [],
		"player_spawn": spawn,
		"hub_specs": hub_specs,
		"aa_zones": aa_zones,
		"searchlights": searchlights,
		"stern_thrusters": thrusters,
		"dock_center": dock_info["center"],
		"dock_radius": dock_info["radius"],
		"wave_z_m": [WAVE1_Z_M, WAVE2_Z_M, WAVE3_Z_M],
	}


static func _metal_mat(col: Color, met: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = met
	m.roughness = rough
	return m


static func _emissive_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col * 0.25
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


static func _build_environment(root: Node3D) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var smat := ShaderMaterial.new()
	smat.shader = SKY_SHADER
	smat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	sky.sky_material = smat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# 火星/小行星带距离：太阳光弱于近地轨道，深空环境光很暗
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.14, 0.18, 0.26)
	env.ambient_light_energy = 0.09
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.72
	env.glow_bloom = 0.22
	env.glow_hdr_threshold = 1.05
	env.fog_enabled = false

	var we := WorldEnvironment.new()
	we.name = "SpaceEnvironment"
	we.environment = env
	root.add_child(we)

	# 远距离太阳主方向光（强度显著弱于近地轨道）
	var sun := DirectionalLight3D.new()
	sun.name = "DistantSunLight"
	sun.light_color = Color(1.0, 0.94, 0.86)
	sun.light_energy = 0.68
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 650.0 * U
	sun.look_at_from_position(SUN_DIR.normalized() * 100.0, Vector3.ZERO, Vector3.UP)
	root.add_child(sun)

	# 极弱冷蓝地球反光补光
	var fill := DirectionalLight3D.new()
	fill.name = "EarthBounceFill"
	fill.light_color = Color(0.45, 0.64, 0.95)
	fill.light_energy = 0.14
	fill.shadow_enabled = false
	fill.look_at_from_position(Vector3(0.75, 0.42, 0.50) * 100.0, Vector3.ZERO, Vector3.UP)
	root.add_child(fill)


static func _build_celestial_bodies(root: Node3D) -> void:
	# 遥远的地球（含动态云气）— 位于火星/小行星带远视距，视角明显小于近地轨道
	var earth := MeshInstance3D.new()
	earth.name = "DistantEarth"
	var emesh := SphereMesh.new()
	emesh.radius = 620.0 * U
	emesh.height = 1240.0 * U
	emesh.radial_segments = 64
	emesh.rings = 32
	earth.mesh = emesh
	var emat := ShaderMaterial.new()
	emat.shader = EARTH_SHADER
	emat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	emat.set_shader_parameter("cloud_speed", 0.022)
	earth.material_override = emat
	earth.position = Vector3(5400.0, 2600.0, -4800.0) * U
	earth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(earth)

	# 远距离太阳实心光点核心（复用高能白热光晕感，远距下呈现紧凑锐利光点）
	var sun_node := MeshInstance3D.new()
	sun_node.name = "DistantSunCore"
	var smesh := SphereMesh.new()
	smesh.radius = 48.0 * U
	smesh.height = 96.0 * U
	smesh.radial_segments = 24
	smesh.rings = 16
	sun_node.mesh = smesh
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(1.0, 0.98, 0.90)
	smat.emission_enabled = true
	smat.emission = Color(1.0, 0.95, 0.82)
	smat.emission_energy_multiplier = 16.0
	sun_node.material_override = smat
	sun_node.position = SUN_DIR.normalized() * 12500.0 * U
	sun_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sun_node)


## 3,000 m 帝国歼星舰主楔形船体（分段多层阶梯装甲，棱角分明）
static func _build_wedge_hull(root: Node3D, hull_mat: Material, dark_hull_mat: Material) -> void:
	var hull_root := Node3D.new()
	hull_root.name = "StarDestroyerHull"
	root.add_child(hull_root)

	# 使用 SurfaceTool 精确构建锋利多面体楔形主船体（背脊、双斜坡装甲翼、侧舷垂直装甲沟槽、腹面楔体、船尾横壁）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var bow_tip := Vector3(0.0, 0.0, BOW_Z_M) * U
	var bow_l := Vector3(-22.0, -4.0, BOW_Z_M - 35.0) * U
	var bow_r := Vector3(22.0, -4.0, BOW_Z_M - 35.0) * U
	var bow_keel := Vector3(0.0, -48.0, BOW_Z_M - 55.0) * U

	var stern_spine := Vector3(0.0, 42.0, STERN_Z_M) * U
	var stern_deck_l := Vector3(-STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_deck_r := Vector3(STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_trench_l := Vector3(-STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_trench_r := Vector3(STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_keel := Vector3(0.0, -HULL_DEPTH_M, STERN_Z_M) * U

	# 背脊左/右主装甲面
	_tri(st, bow_tip, stern_spine, stern_deck_l)
	_tri(st, bow_tip, stern_deck_l, bow_l)
	_tri(st, bow_tip, bow_r, stern_deck_r)
	_tri(st, bow_tip, stern_deck_r, stern_spine)

	# 侧舷垂直装甲沟槽（左右两侧）
	_tri(st, bow_l, stern_deck_l, stern_trench_l)
	_tri(st, bow_l, stern_trench_l, bow_keel)
	_tri(st, bow_r, bow_keel, stern_trench_r)
	_tri(st, bow_r, stern_trench_r, stern_deck_r)

	# 腹面楔体
	_tri(st, bow_keel, stern_trench_l, stern_keel)
	_tri(st, bow_keel, stern_keel, stern_trench_r)

	# 船尾封口装甲壁
	_tri(st, stern_spine, stern_deck_r, stern_trench_r)
	_tri(st, stern_spine, stern_trench_r, stern_keel)
	_tri(st, stern_spine, stern_keel, stern_trench_l)
	_tri(st, stern_spine, stern_trench_l, stern_deck_l)

	st.generate_normals()
	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "PrimaryWedgeMesh"
	hull_mi.mesh = st.commit()
	hull_mi.material_override = hull_mat
	hull_root.add_child(hull_mi)

	# 沿船身纵向叠建 3 层阶梯式上层装甲台（歼星舰标志性的层叠压迫轮廓）
	var terrace_specs := [
		# [z_front, z_back, w_front, w_back, h_base, h_thick]
		[920.0, -1440.0, 34.0, 440.0, 22.0, 26.0],
		[380.0, -1420.0, 28.0, 310.0, 46.0, 28.0],
		[-220.0, -1400.0, 26.0, 210.0, 72.0, 30.0],
	]
	for idx in terrace_specs.size():
		var sp: Array = terrace_specs[idx]
		var tst := SurfaceTool.new()
		tst.begin(Mesh.PRIMITIVE_TRIANGLES)
		var zf: float = sp[0]
		var zb: float = sp[1]
		var wf: float = sp[2]
		var wb: float = sp[3]
		var y0: float = sp[4]
		var y1: float = sp[4] + sp[5]
		var fl0 := Vector3(-wf, y0, zf) * U
		var fr0 := Vector3(wf, y0, zf) * U
		var bl0 := Vector3(-wb, y0, zb) * U
		var br0 := Vector3(wb, y0, zb) * U
		var fl1 := Vector3(-wf * 0.88, y1, zf - 18.0) * U
		var fr1 := Vector3(wf * 0.88, y1, zf - 18.0) * U
		var bl1 := Vector3(-wb * 0.90, y1, zb + 10.0) * U
		var br1 := Vector3(wb * 0.90, y1, zb + 10.0) * U
		# 顶面
		_tri(tst, fl1, bl1, br1)
		_tri(tst, fl1, br1, fr1)
		# 前斜面
		_tri(tst, fl0, fl1, fr1)
		_tri(tst, fl0, fr1, fr0)
		# 左斜面
		_tri(tst, fl0, bl0, bl1)
		_tri(tst, fl0, bl1, fl1)
		# 右斜面
		_tri(tst, fr0, fr1, br1)
		_tri(tst, fr0, br1, br0)
		# 后壁
		_tri(tst, bl0, br0, br1)
		_tri(tst, bl0, br1, bl1)
		tst.generate_normals()
		var tmi := MeshInstance3D.new()
		tmi.name = "ArmorTerrace_%d" % idx
		tmi.mesh = tst.commit()
		tmi.material_override = dark_hull_mat if (idx % 2 == 1) else hull_mat
		hull_root.add_child(tmi)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## 多层高耸主舰桥 + 两侧分舰桥 + 复杂通信塔尖
static func _build_command_bridge(root: Node3D, hull_mat: Material, dark_steel: Material,
		win_cool: Material, win_warm: Material) -> void:
	var bridge := Node3D.new()
	bridge.name = "CommandBridgeSuperstructure"
	root.add_child(bridge)

	var bz := -1140.0
	var base_y := 96.0
	# 6 层递进式主舰桥塔体（高耸雄伟）
	var tiers := [
		[Vector3(240.0, 28.0, 220.0), Vector3(0.0, base_y + 14.0, bz)],
		[Vector3(186.0, 32.0, 165.0), Vector3(0.0, base_y + 44.0, bz - 12.0)],
		[Vector3(132.0, 42.0, 118.0), Vector3(0.0, base_y + 80.0, bz - 22.0)],
		[Vector3(78.0, 58.0, 74.0), Vector3(0.0, base_y + 128.0, bz - 30.0)],
		[Vector3(210.0, 34.0, 62.0), Vector3(0.0, base_y + 174.0, bz - 28.0)], # 标志性宽幅横翼舰桥
		[Vector3(110.0, 22.0, 48.0), Vector3(0.0, base_y + 202.0, bz - 30.0)],
	]
	for i in tiers.size():
		var sz: Vector3 = tiers[i][0] * U
		var pos: Vector3 = tiers[i][1] * U
		var mi := _box(bridge, "BridgeTier_%d" % i, sz, pos, hull_mat if i % 2 == 0 else dark_steel)
		# 每层舰桥前方和侧面点亮舷窗光带
		var wstrip := _box(bridge, "BridgeWin_%d" % i,
			Vector3(sz.x * 0.84, 2.2 * U, 1.2 * U),
			pos + Vector3(0.0, sz.y * 0.14, sz.z * 0.5 + 0.4 * U),
			win_cool if i >= 4 else win_warm)
		wstrip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 舰桥顶部双球形护盾/传感穹顶 + 复杂通信桁架尖塔
	for sx in [-1.0, 1.0]:
		var dome := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 22.0 * U
		sm.height = 44.0 * U
		sm.radial_segments = 16
		sm.rings = 10
		dome.mesh = sm
		dome.position = Vector3(sx * 64.0, base_y + 216.0, bz - 28.0) * U
		dome.material_override = dark_steel
		bridge.add_child(dome)

	# 中央通信尖塔与交叉天线
	_box(bridge, "CommSpireMain", Vector3(6.5, 95.0, 6.5) * U,
		Vector3(0.0, base_y + 258.0, bz - 30.0) * U, dark_steel)
	for h_off in [235.0, 265.0, 290.0]:
		_box(bridge, "CommCross_%d" % int(h_off), Vector3(58.0, 2.2, 2.2) * U,
			Vector3(0.0, base_y + h_off, bz - 30.0) * U, dark_steel)
		_box(bridge, "CommCrossZ_%d" % int(h_off), Vector3(2.2, 2.2, 46.0) * U,
			Vector3(0.0, base_y + h_off, bz - 30.0) * U, dark_steel)

	# 沿船身分布的 6 座分舰桥（Sub-bridges）
	var sub_bridges := [
		Vector3(-190.0, 32.0, 240.0),
		Vector3(195.0, 34.0, 120.0),
		Vector3(-280.0, 44.0, -320.0),
		Vector3(290.0, 46.0, -440.0),
		Vector3(-390.0, 48.0, -860.0),
		Vector3(385.0, 50.0, -920.0),
	]
	for idx in sub_bridges.size():
		var sb: Vector3 = sub_bridges[idx]
		_box(bridge, "SubBridgeBase_%d" % idx, Vector3(44.0, 24.0, 58.0) * U, sb * U, hull_mat)
		_box(bridge, "SubBridgeTop_%d" % idx, Vector3(28.0, 18.0, 34.0) * U, (sb + Vector3(0.0, 21.0, -4.0)) * U, dark_steel)
		_box(bridge, "SubBridgeWin_%d" % idx, Vector3(22.0, 2.0, 1.0) * U, (sb + Vector3(0.0, 24.0, 13.5)) * U, win_cool)


## 非重复 3D 表面细节（MultiMesh 批处理）：装甲突起、散热鳍、管线、侧面大量舷窗、复杂空间天线桁架（零太阳能板）
static func _build_greebles_and_antennas(root: Node3D, steel_mat: Material, dark_steel: Material,
		win_warm: Material, win_cool: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20570302

	# 1. 船背与侧舷非重复 3D 装甲突起/管线/设备舱（1,600 个不同尺寸与旋转的构件，消除光滑大平面）
	var g_count := 1600
	var g_mm := MultiMesh.new()
	g_mm.transform_format = MultiMesh.TRANSFORM_3D
	var g_box := BoxMesh.new()
	g_box.size = Vector3.ONE
	g_mm.mesh = g_box
	g_mm.instance_count = g_count
	for i in g_count:
		var z_m := rng.randf_range(STERN_Z_M + 40.0, BOW_Z_M - 80.0)
		var hw := half_width_at_z_m(z_m)
		var x_m := rng.randf_range(-hw * 0.90, hw * 0.90)
		var y_base := dorsal_y_at_z_m(z_m) - absf(x_m) / maxf(hw, 1.0) * 48.0
		var sx := rng.randf_range(4.5, 22.0) * U
		var sy := rng.randf_range(2.2, 12.0) * U
		var sz := rng.randf_range(6.0, 36.0) * U
		var pos := Vector3(x_m, y_base, z_m) * U + Vector3(0.0, sy * 0.42, 0.0)
		var b := Basis(Vector3.UP, rng.randf_range(-0.18, 0.18)) * Basis.from_scale(Vector3(sx, sy, sz))
		g_mm.set_instance_transform(i, Transform3D(b, pos))
	var g_mmi := MultiMeshInstance3D.new()
	g_mmi.name = "HullGreebles"
	g_mmi.multimesh = g_mm
	g_mmi.material_override = steel_mat
	root.add_child(g_mmi)

	# 2. 侧舷大量发光舷窗（暖色与冷色两批，沿 3km 两侧侧舷分布，非均匀聚类）
	for batch in 2:
		var w_count := 750
		var w_mm := MultiMesh.new()
		w_mm.transform_format = MultiMesh.TRANSFORM_3D
		var w_box := BoxMesh.new()
		w_box.size = Vector3.ONE
		w_mm.mesh = w_box
		w_mm.instance_count = w_count
		for i in w_count:
			var side := -1.0 if (i % 2 == 0) else 1.0
			var z_m := rng.randf_range(STERN_Z_M + 60.0, BOW_Z_M - 120.0)
			var hw := half_width_at_z_m(z_m)
			var deck_row := rng.randf_range(-78.0, -14.0)
			var pos := Vector3(side * (hw + 0.9), deck_row, z_m) * U
			var sz := Vector3(1.2, rng.randf_range(1.1, 2.4), rng.randf_range(2.2, 7.5)) * U
			w_mm.set_instance_transform(i, Transform3D(Basis.from_scale(sz), pos))
		var w_mmi := MultiMeshInstance3D.new()
		w_mmi.name = "SidePortholes_%d" % batch
		w_mmi.multimesh = w_mm
		w_mmi.material_override = win_warm if batch == 0 else win_cool
		w_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(w_mmi)

	# 3. 舰体外复杂天线桁架（竖向主桅 + 多层交叉横桁 + 空间探测碟，绝不含太阳能板）
	var ant_root := Node3D.new()
	ant_root.name = "ComplexAntennaTrusses"
	root.add_child(ant_root)
	var ant_count := 38
	for i in ant_count:
		var side := -1.0 if (i % 2 == 0) else 1.0
		var z_m := lerpf(BOW_Z_M - 180.0, STERN_Z_M + 180.0, float(i) / float(ant_count - 1))
		var hw := half_width_at_z_m(z_m)
		var x_m := side * rng.randf_range(hw * 0.35, hw * 0.88)
		var y_base := dorsal_y_at_z_m(z_m) - absf(x_m) / maxf(hw, 1.0) * 44.0
		var mast_h := rng.randf_range(36.0, 108.0)
		var base := Vector3(x_m, y_base, z_m) * U
		# 桁架主柱
		_box(ant_root, "AntMast_%d" % i, Vector3(1.8, mast_h, 1.8) * U,
			base + Vector3(0.0, mast_h * 0.5, 0.0) * U, dark_steel)
		# 多层交叉细桁架横臂
		for k in 3:
			var frac := 0.42 + float(k) * 0.24
			var arm_w := rng.randf_range(12.0, 32.0)
			_box(ant_root, "AntCrossA_%d_%d" % [i, k], Vector3(arm_w, 0.8, 0.8) * U,
				base + Vector3(0.0, mast_h * frac, 0.0) * U, steel_mat)
			_box(ant_root, "AntCrossB_%d_%d" % [i, k], Vector3(0.8, 0.8, arm_w * 0.75) * U,
				base + Vector3(0.0, mast_h * frac, 0.0) * U, steel_mat)
		# 顶部红/橙航标警示灯
		var beacon := _box(ant_root, "AntBeacon_%d" % i, Vector3(1.4, 1.4, 1.4) * U,
			base + Vector3(0.0, mast_h + 1.0, 0.0) * U,
			_emissive_mat(Color(1.0, 0.26, 0.12), 4.0))
		beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 企业 Logo 巨幅装甲喷涂（Aethel Global）
static func _build_corporate_logos(root: Node3D) -> void:
	var logo_mat := StandardMaterial3D.new()
	logo_mat.albedo_texture = LOGO_TEX
	logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	logo_mat.albedo_color = Color(0.82, 0.86, 0.92, 0.72)
	logo_mat.metallic = 0.25
	logo_mat.roughness = 0.65

	var placements := [
		[Vector3(0.0, 32.0, 620.0), Vector2(96.0, 44.0)],
		[Vector3(-120.0, 48.0, -180.0), Vector2(140.0, 64.0)],
		[Vector3(120.0, 48.0, -180.0), Vector2(140.0, 64.0)],
		[Vector3(0.0, 106.0, -960.0), Vector2(160.0, 72.0)],
	]
	for i in placements.size():
		var p: Vector3 = placements[i][0] * U
		var sz: Vector2 = placements[i][1] * U
		var mi := MeshInstance3D.new()
		mi.name = "CorpLogo_%d" % i
		var q := QuadMesh.new()
		q.size = sz
		mi.mesh = q
		mi.material_override = logo_mat
		mi.position = p
		mi.rotation.x = -PI * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


## 船头实验室爆炸破口（玩家起点后方）
static func _build_lab_breach(root: Node3D, dark_steel: Material) -> void:
	var breach := Node3D.new()
	breach.name = "LabExplosionBreach"
	breach.position = Vector3(0.0, dorsal_y_at_z_m(SPAWN_Z_M) + 6.0, SPAWN_Z_M + 48.0) * U
	root.add_child(breach)

	var glow_mat := _emissive_mat(Color(1.0, 0.42, 0.08), 5.5)
	_box(breach, "BreachGlowCore", Vector3(26.0, 12.0, 18.0) * U, Vector3.ZERO, glow_mat)

	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	for i in 14:
		var ang := float(i) / 14.0 * TAU
		var r := rng.randf_range(12.0, 22.0) * U
		var shard := _box(breach, "TornPlate_%d" % i,
			Vector3(rng.randf_range(4.0, 9.5), rng.randf_range(1.2, 2.8), rng.randf_range(5.0, 12.0)) * U,
			Vector3(cos(ang) * r, rng.randf_range(2.0, 10.0) * U, sin(ang) * r), dark_steel)
		shard.rotation = Vector3(rng.randf_range(-0.9, 0.9), ang, rng.randf_range(-0.7, 0.7))

	var bl := OmniLight3D.new()
	bl.light_color = Color(1.0, 0.48, 0.14)
	bl.light_energy = 14.0
	bl.omni_range = 95.0 * U
	bl.position = Vector3(0.0, 8.0, 0.0) * U
	breach.add_child(bl)


## 船尾巨型推进器阵列 + 超长炽热橙红色尾焰
static func _build_stern_thrusters(root: Node3D, dark_steel: Material) -> Array:
	var t_root := Node3D.new()
	t_root.name = "SternThrusterFx"
	root.add_child(t_root)

	var flame_outer_mat := StandardMaterial3D.new()
	flame_outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_outer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_outer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flame_outer_mat.albedo_color = Color(1.0, 0.30, 0.04, 0.78)
	flame_outer_mat.emission_enabled = true
	flame_outer_mat.emission = Color(1.0, 0.34, 0.05)
	flame_outer_mat.emission_energy_multiplier = 4.8

	var flame_inner_mat := StandardMaterial3D.new()
	flame_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flame_inner_mat.albedo_color = Color(1.0, 0.78, 0.30, 0.92)
	flame_inner_mat.emission_enabled = true
	flame_inner_mat.emission = Color(1.0, 0.74, 0.24)
	flame_inner_mat.emission_energy_multiplier = 7.2

	var core_glow := _emissive_mat(Color(1.0, 0.48, 0.10), 6.5)

	# 3 个巨型主引擎 + 4 个侧翼辅助引擎
	var specs := [
		[Vector3(0.0, -70.0, STERN_Z_M), 92.0, 520.0],
		[Vector3(-230.0, -68.0, STERN_Z_M), 84.0, 460.0],
		[Vector3(230.0, -68.0, STERN_Z_M), 84.0, 460.0],
		[Vector3(-420.0, -54.0, STERN_Z_M), 52.0, 310.0],
		[Vector3(420.0, -54.0, STERN_Z_M), 52.0, 310.0],
		[Vector3(-125.0, -175.0, STERN_Z_M), 56.0, 330.0],
		[Vector3(125.0, -175.0, STERN_Z_M), 56.0, 330.0],
	]
	var plumes: Array = []
	for i in specs.size():
		var pos: Vector3 = specs[i][0] * U
		var rad: float = float(specs[i][1]) * U
		var plen: float = float(specs[i][2]) * U

		# 引擎喷口外环
		var bell := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = rad * 0.82
		bm.bottom_radius = rad
		bm.height = rad * 0.85
		bm.radial_segments = 24
		bell.mesh = bm
		bell.rotation.x = PI * 0.5
		bell.position = pos - Vector3(0.0, 0.0, rad * 0.35)
		bell.material_override = dark_steel
		t_root.add_child(bell)

		# 燃烧室内核
		var disc := MeshInstance3D.new()
		var dm := CylinderMesh.new()
		dm.top_radius = rad * 0.76
		dm.bottom_radius = rad * 0.76
		dm.height = 4.0 * U
		dm.radial_segments = 20
		disc.mesh = dm
		disc.rotation.x = PI * 0.5
		disc.position = pos - Vector3(0.0, 0.0, rad * 0.55)
		disc.material_override = core_glow
		t_root.add_child(disc)

		# 超长橙红尾焰外锥（向 -Z 喷射）
		var outer := MeshInstance3D.new()
		var om := CylinderMesh.new()
		om.top_radius = rad * 0.04
		om.bottom_radius = rad * 0.88
		om.height = plen
		om.radial_segments = 20
		outer.mesh = om
		outer.rotation.x = -PI * 0.5
		outer.position = pos - Vector3(0.0, 0.0, rad * 0.55 + plen * 0.5)
		outer.material_override = flame_outer_mat
		outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t_root.add_child(outer)

		# 炽热内锥
		var inner := MeshInstance3D.new()
		var im := CylinderMesh.new()
		im.top_radius = rad * 0.02
		im.bottom_radius = rad * 0.50
		im.height = plen * 0.58
		im.radial_segments = 16
		inner.mesh = im
		inner.rotation.x = -PI * 0.5
		inner.position = pos - Vector3(0.0, 0.0, rad * 0.55 + plen * 0.29)
		inner.material_override = flame_inner_mat
		inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t_root.add_child(inner)

		plumes.append({"outer": outer, "inner": inner, "base_len": plen})

	# 尾焰橙红环境溢光（站在船坞入口即可直观看到推进器的炽热尾焰与辉光）
	var engine_light := OmniLight3D.new()
	engine_light.light_color = Color(1.0, 0.40, 0.08)
	engine_light.light_energy = 26.0
	engine_light.omni_range = 620.0 * U
	engine_light.position = Vector3(0.0, -40.0, STERN_Z_M - 180.0) * U
	t_root.add_child(engine_light)

	return plumes


## 船尾船坞入口（紧邻推进器阵列，衔接下一关三号船坞）
static func _build_stern_dock(root: Node3D, dark_steel: Material, steel_mat: Material) -> Dictionary:
	var dock_root := Node3D.new()
	dock_root.name = "SternHangarDock"
	var dock_pos := Vector3(0.0, 62.0, DOCK_Z_M) * U
	dock_root.position = dock_pos
	root.add_child(dock_root)

	var bay_w := 68.0 * U
	var bay_h := 36.0 * U
	var bay_d := 58.0 * U

	# 船坞门框（上/左/右/底）
	_box(dock_root, "DockRoof", Vector3(bay_w + 14.0 * U, 8.0 * U, bay_d), Vector3(0.0, bay_h * 0.5 + 4.0 * U, 0.0), dark_steel)
	_box(dock_root, "DockFloor", Vector3(bay_w + 14.0 * U, 8.0 * U, bay_d), Vector3(0.0, -bay_h * 0.5 - 4.0 * U, 0.0), steel_mat)
	_box(dock_root, "DockWallL", Vector3(8.0 * U, bay_h, bay_d), Vector3(-bay_w * 0.5 - 4.0 * U, 0.0, 0.0), dark_steel)
	_box(dock_root, "DockWallR", Vector3(8.0 * U, bay_h, bay_d), Vector3(bay_w * 0.5 + 4.0 * U, 0.0, 0.0), dark_steel)

	# 船坞内部大气力场护盾（半透明淡青色）
	var field_mat := StandardMaterial3D.new()
	field_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	field_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	field_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	field_mat.albedo_color = Color(0.24, 0.82, 1.0, 0.24)
	field_mat.emission_enabled = true
	field_mat.emission = Color(0.28, 0.88, 1.0)
	field_mat.emission_energy_multiplier = 2.6
	var field := MeshInstance3D.new()
	var fm := QuadMesh.new()
	fm.size = Vector2(bay_w, bay_h)
	field.mesh = fm
	field.position = Vector3(0.0, 0.0, bay_d * 0.35)
	field.material_override = field_mat
	dock_root.add_child(field)

	# 黄黑/琥珀引导信标灯列
	var beacon_mat := _emissive_mat(Color(1.0, 0.72, 0.14), 5.0)
	for i in 5:
		var z_off := (float(i) * 28.0 + 35.0) * U
		for sx in [-1.0, 1.0]:
			var b := _box(dock_root, "DockGuide_%d_%d" % [i, int(sx)],
				Vector3(2.4, 2.4, 8.0) * U,
				Vector3(sx * (bay_w * 0.48), -bay_h * 0.38, z_off), beacon_mat)
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var dock_light := OmniLight3D.new()
	dock_light.light_color = Color(0.55, 0.90, 1.0)
	dock_light.light_energy = 16.0
	dock_light.omni_range = 160.0 * U
	dock_light.position = Vector3(0.0, 0.0, 18.0 * U)
	dock_root.add_child(dock_light)

	return {"center": dock_pos, "radius": 46.0 * U}


## 3 段防空激光阵列（每段覆盖一片纵轴区间，摧毁对应能量枢纽后熄灭）
static func _build_aa_zones(root: Node3D, dark_steel: Material) -> Array:
	var aa_root := Node3D.new()
	aa_root.name = "AntiAirBeamZones"
	root.add_child(aa_root)

	var ranges := [
		[AA1_Z_MIN_M, AA1_Z_MAX_M],
		[AA2_Z_MIN_M, AA2_Z_MAX_M],
		[AA3_Z_MIN_M, AA3_Z_MAX_M],
	]
	var zones: Array = []
	for idx in ranges.size():
		var z_min_m: float = ranges[idx][0]
		var z_max_m: float = ranges[idx][1]
		var z_mid_m := (z_min_m + z_max_m) * 0.5
		var y_base_m := dorsal_y_at_z_m(z_mid_m)

		var zone_node := Node3D.new()
		zone_node.name = "AAZone_%d" % idx
		aa_root.add_child(zone_node)

		var laser_mat := StandardMaterial3D.new()
		laser_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		laser_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		laser_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		laser_mat.albedo_color = Color(1.0, 0.12, 0.08, 0.85)
		laser_mat.emission_enabled = true
		laser_mat.emission = Color(1.0, 0.10, 0.06)
		laser_mat.emission_energy_multiplier = 6.5

		var curtain_mat := StandardMaterial3D.new()
		curtain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		curtain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		curtain_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		curtain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		curtain_mat.albedo_color = Color(1.0, 0.10, 0.06, 0.13)
		curtain_mat.emission_enabled = true
		curtain_mat.emission = Color(1.0, 0.08, 0.04)
		curtain_mat.emission_energy_multiplier = 2.4

		var turrets: Array[Node3D] = []
		var beams: Array[MeshInstance3D] = []

		# 每段布置 6 座防空激光炮塔（左右各 3 座），发射交错红色致命激光束
		for k in 6:
			var side := -1.0 if (k % 2 == 0) else 1.0
			var frac := float(k / 2) / 2.0
			var tz_m := lerpf(z_max_m - 15.0, z_min_m + 15.0, frac)
			var tx_m := side * lerpf(55.0, 95.0, float(idx) * 0.4)
			var ty_m := dorsal_y_at_z_m(tz_m) + 4.0
			var tpos := Vector3(tx_m, ty_m, tz_m) * U

			var turret := Node3D.new()
			turret.position = tpos
			zone_node.add_child(turret)
			_box(turret, "TurretBase", Vector3(11.0, 7.5, 13.0) * U, Vector3.ZERO, dark_steel)
			var emitter := _box(turret, "TurretEmitter", Vector3(3.2, 3.2, 12.0) * U,
				Vector3(0.0, 5.0, 0.0) * U, laser_mat)
			emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			turrets.append(turret)

			# 防空激光束（向上空交错扫射，清晰标识致命防空区）
			var beam := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.top_radius = 0.65 * U
			bm.bottom_radius = 0.65 * U
			bm.height = 240.0 * U
			bm.radial_segments = 10
			beam.mesh = bm
			beam.material_override = laser_mat
			beam.position = Vector3(0.0, 120.0 * U, 0.0)
			beam.rotation.z = side * 0.36
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			turret.add_child(beam)
			beams.append(beam)

		# 警戒激光边界幕墙（位于防空区前沿 z_max，玩家从船头飞近时一眼可读）
		var wall_front := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(260.0 * U, 175.0 * U)
		wall_front.mesh = qm
		wall_front.position = Vector3(0.0, (y_base_m + 88.0), z_max_m) * U
		wall_front.material_override = curtain_mat
		wall_front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		zone_node.add_child(wall_front)

		zones.append({
			"index": idx,
			"active": true,
			"z_min": z_min_m * U,
			"z_max": z_max_m * U,
			"node": zone_node,
			"turrets": turrets,
			"beams": beams,
			"curtain": wall_front,
			"laser_mat": laser_mat,
		})
	return zones


## 10 组舰体强光聚光灯/探照灯（会在玩家所在的一定范围内动态摆动）
static func _build_searchlights(root: Node3D, dark_steel: Material) -> Array:
	var sl_root := Node3D.new()
	sl_root.name = "SweepingSearchlightsAnim"
	root.add_child(sl_root)

	var cone_mat := StandardMaterial3D.new()
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone_mat.albedo_color = Color(0.84, 0.92, 1.0, 0.075)
	cone_mat.emission_enabled = true
	cone_mat.emission = Color(0.85, 0.94, 1.0)
	cone_mat.emission_energy_multiplier = 1.6

	var lens_mat := _emissive_mat(Color(0.95, 0.98, 1.0), 8.0)

	var lights: Array = []
	for i in 10:
		var side := -1.0 if (i % 2 == 0) else 1.0
		var z_m := lerpf(SPAWN_Z_M - 80.0, DOCK_Z_M + 120.0, float(i) / 9.0)
		var x_m := side * lerpf(62.0, 150.0, float(i) / 9.0)
		var y_m := dorsal_y_at_z_m(z_m) + 12.0
		var pos := Vector3(x_m, y_m, z_m) * U

		var pivot := Node3D.new()
		pivot.position = pos
		sl_root.add_child(pivot)
		_box(pivot, "SLHousing_%d" % i, Vector3(4.5, 4.5, 6.0) * U, Vector3.ZERO, dark_steel)
		var lens := _box(pivot, "SLLens_%d" % i, Vector3(3.4, 3.4, 0.8) * U, Vector3(0.0, 0.0, -3.2 * U), lens_mat)
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 体积光锥（沿 -Z 方向射出）
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.6 * U
		cm.bottom_radius = 34.0 * U
		cm.height = 220.0 * U
		cm.radial_segments = 16
		cone.mesh = cm
		cone.rotation.x = -PI * 0.5
		cone.position = Vector3(0.0, 0.0, -110.0 * U)
		cone.material_override = cone_mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(cone)

		var spot := SpotLight3D.new()
		spot.light_color = Color(0.90, 0.95, 1.0)
		spot.light_energy = 12.0
		spot.spot_range = 240.0 * U
		spot.spot_angle = 20.0
		spot.shadow_enabled = false
		pivot.add_child(spot)

		lights.append({
			"pivot": pivot,
			"phase": float(i) * 1.17,
			"speed": 0.42 + float(i % 3) * 0.16,
		})
	return lights


static func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi
