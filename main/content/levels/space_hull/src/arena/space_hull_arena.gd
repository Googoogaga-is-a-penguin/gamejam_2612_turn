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
const PLUME_SHADER := preload("res://space_hull/gfx/thruster_plume.gdshader")
const CONE_SHADER := preload("res://space_hull/gfx/volumetric_cone.gdshader")
const AA_BEAM_SHADER := preload("res://space_hull/gfx/aa_laser_beam.gdshader")
const PanopticonAirlock := preload("res://panopticon/src/arena/panopticon_airlock.gd")
const Kit := preload("res://src/arena/kit.gd")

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
	# 严格线性楔形（与主船体网格顶点 100% 精确一致，杜绝任何几何与碰撞偏差）
	var t := clampf((BOW_Z_M - z_m) / SHIP_LEN_M, 0.0, 1.0)
	return lerpf(24.0, STERN_HALF_W_M, t)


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
	var hull_boxes: Array[AABB] = []
	_build_wedge_hull(root, hull_mat, dark_hull_mat, hull_boxes)
	_build_command_bridge(root, hull_mat, dark_steel, window_cool, window_warm, hull_boxes)
	_build_greebles_and_antennas(root, steel_mat, dark_steel, window_warm, window_cool)
	_build_corporate_logos(root)
	var airlock_info := _build_lab_breach(root, dark_steel)
	var thrusters := _build_stern_thrusters(root, dark_steel)
	var dock_info := _build_stern_dock(root, dark_steel, steel_mat)
	var aa_zones := _build_aa_zones(root, dark_steel)
	var searchlights := _build_searchlights(root, dark_steel)

	# 桁架外伸式能量枢纽锚点（每个枢纽位于对应波次空域外侧，通过 42~52m 桁架伸出至太空）
	var hub_specs := [
		{
			"hub_pos": Vector3(38.0, dorsal_y_at_z_m(WAVE1_Z_M) + 78.0, WAVE1_Z_M - 32.0) * U,
			"hull_anchor": Vector3(16.0, dorsal_y_at_z_m(WAVE1_Z_M) + 26.0, WAVE1_Z_M - 32.0) * U,
		},
		{
			"hub_pos": Vector3(-42.0, dorsal_y_at_z_m(WAVE2_Z_M) + 96.0, WAVE2_Z_M - 34.0) * U,
			"hull_anchor": Vector3(-18.0, dorsal_y_at_z_m(WAVE2_Z_M) + 48.0, WAVE2_Z_M - 34.0) * U,
		},
		{
			"hub_pos": Vector3(42.0, dorsal_y_at_z_m(WAVE3_Z_M) + 122.0, WAVE3_Z_M - 36.0) * U,
			"hull_anchor": Vector3(18.0, dorsal_y_at_z_m(WAVE3_Z_M) + 74.0, WAVE3_Z_M - 36.0) * U,
		},
	]

	var spawn_pos: Vector3 = airlock_info["corridor_start"]
	# 面向船尾 (-Z)，Basis.IDENTITY 默认前向即为 -Z
	var spawn := Transform3D(Basis.IDENTITY, spawn_pos)

	var out := {
		"node": root,
		"kind": "space_hull",
		"name_cn": "裂阳驰舰外",
		"hint": "零重力太空战：Z 左滚 / X 右滚 · WASD+Shift 推进 · 空格 向上推进 · 摧毁桁架能量枢纽解除防空激光",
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
		"dock_mouth": dock_info["mouth"],
		"dock_radius": dock_info["radius"],
		"dock_interior_box": dock_info["interior_box"],
		"dock_red_beacons": dock_info["red_beacons"],
		"wave_z_m": [WAVE1_Z_M, WAVE2_Z_M, WAVE3_Z_M],
		"hull_boxes": hull_boxes,
		"airlock": airlock_info["airlock"],
		"airlock_start": airlock_info["corridor_start"],
		"airlock_exit": airlock_info["airlock_exit"],
		"airlock_mouth": airlock_info["airlock_mouth"],
	}
	ensure_hull_raycast_data(out)
	return out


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


## 阶梯上层装甲规格：[z_front, z_back, w_front, w_back, y_bottom_seated, y_top]
const TERRACE_SPECS := [
	[920.0, -1440.0, 42.0, 440.0, -24.0, 48.0],
	[380.0, -1420.0, 34.0, 310.0, 34.0, 74.0],
	[-220.0, -1400.0, 30.0, 210.0, 62.0, 102.0],
]


## 3,000 m 帝国歼星舰主楔形船体（100% 共享顶点封闭流形 + 深埋式无悬空阶梯装甲）
static func _build_wedge_hull(root: Node3D, hull_mat: Material, dark_hull_mat: Material,
		_hull_boxes: Array[AABB]) -> void:
	var hull_root := Node3D.new()
	hull_root.name = "StarDestroyerHull"
	root.add_child(hull_root)

	# 10 个共享顶点构成的完全封闭六面体双楔星舰（船头横截 + 船尾横截，零裂缝、零悬空）
	var bow_spine := Vector3(0.0, 0.0, BOW_Z_M) * U
	var bow_deck_l := Vector3(-24.0, -18.0, BOW_Z_M) * U
	var bow_deck_r := Vector3(24.0, -18.0, BOW_Z_M) * U
	var bow_trench_l := Vector3(-24.0, -52.0, BOW_Z_M) * U
	var bow_trench_r := Vector3(24.0, -52.0, BOW_Z_M) * U
	var bow_keel := Vector3(0.0, -72.0, BOW_Z_M) * U

	var stern_spine := Vector3(0.0, 42.0, STERN_Z_M) * U
	var stern_deck_l := Vector3(-STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_deck_r := Vector3(STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_trench_l := Vector3(-STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_trench_r := Vector3(STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_keel := Vector3(0.0, -HULL_DEPTH_M, STERN_Z_M) * U

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ref_in := Vector3(0.0, -45.0, 0.0) * U

	# 船背左/右斜坡（各由 2 个共边三角构成完整平面）
	_quad_out(st, bow_spine, stern_spine, stern_deck_l, bow_deck_l, ref_in)
	_quad_out(st, bow_spine, bow_deck_r, stern_deck_r, stern_spine, ref_in)
	# 左/右侧舷垂直装甲带
	_quad_out(st, bow_deck_l, stern_deck_l, stern_trench_l, bow_trench_l, ref_in)
	_quad_out(st, bow_deck_r, bow_trench_r, stern_trench_r, stern_deck_r, ref_in)
	# 船腹左/右斜底
	_quad_out(st, bow_trench_l, stern_trench_l, stern_keel, bow_keel, ref_in)
	_quad_out(st, bow_trench_r, bow_keel, stern_keel, stern_trench_r, ref_in)
	# 船头六边形端面完全封闭
	_tri_out(st, bow_spine, bow_deck_l, bow_trench_l, ref_in)
	_tri_out(st, bow_spine, bow_trench_l, bow_keel, ref_in)
	_tri_out(st, bow_spine, bow_keel, bow_trench_r, ref_in)
	_tri_out(st, bow_spine, bow_trench_r, bow_deck_r, ref_in)
	# 船尾六边形端面完全封闭
	_tri_out(st, stern_spine, stern_deck_r, stern_trench_r, ref_in)
	_tri_out(st, stern_spine, stern_trench_r, stern_keel, ref_in)
	_tri_out(st, stern_spine, stern_keel, stern_trench_l, ref_in)
	_tri_out(st, stern_spine, stern_trench_l, stern_deck_l, ref_in)

	st.generate_normals()
	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "PrimaryWedgeMesh"
	hull_mi.mesh = st.commit()
	hull_mi.material_override = hull_mat
	hull_root.add_child(hull_mi)

	# 3 层阶梯式上层装甲台：底部深埋入下层船体（零悬空缝隙），6 面全封闭
	for idx in TERRACE_SPECS.size():
		var sp: Array = TERRACE_SPECS[idx]
		var zf: float = sp[0]
		var zb: float = sp[1]
		var wf: float = sp[2]
		var wb: float = sp[3]
		var y0: float = sp[4]
		var y1: float = sp[5]
		var fl0 := Vector3(-wf, y0, zf) * U
		var fr0 := Vector3(wf, y0, zf) * U
		var bl0 := Vector3(-wb, y0, zb) * U
		var br0 := Vector3(wb, y0, zb) * U
		var fl1 := Vector3(-wf, y1, zf) * U
		var fr1 := Vector3(wf, y1, zf) * U
		var bl1 := Vector3(-wb, y1, zb) * U
		var br1 := Vector3(wb, y1, zb) * U
		var tref := Vector3(0.0, (y0 + y1) * 0.5, (zf + zb) * 0.5) * U

		var tst := SurfaceTool.new()
		tst.begin(Mesh.PRIMITIVE_TRIANGLES)
		_quad_out(tst, fl1, bl1, br1, fr1, tref) # 顶面
		_quad_out(tst, fl0, fr0, br0, bl0, tref) # 底面
		_quad_out(tst, fl0, fl1, fr1, fr0, tref) # 前端面
		_quad_out(tst, bl0, br0, br1, bl1, tref) # 后端面
		_quad_out(tst, fl0, bl0, bl1, fl1, tref) # 左侧面
		_quad_out(tst, fr0, fr1, br1, br0, tref) # 右侧面
		tst.generate_normals()
		var tmi := MeshInstance3D.new()
		tmi.name = "ArmorTerrace_%d" % idx
		tmi.mesh = tst.commit()
		tmi.material_override = dark_hull_mat if (idx % 2 == 1) else hull_mat
		hull_root.add_child(tmi)


static func _quad_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref_in: Vector3) -> void:
	_tri_out(st, a, b, c, ref_in)
	_tri_out(st, a, c, d, ref_in)


## Godot 4 正面绕序为顺时针(CW)，正面法线为 (c - a).cross(b - a)
static func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ref_inside: Vector3) -> void:
	var n := (c - a).cross(b - a)
	var center := (a + b + c) / 3.0
	if n.dot(center - ref_inside) < 0.0:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)
	else:
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)


static func _append_tri_out(tris: Array[Vector3], a: Vector3, b: Vector3, c: Vector3, ref_inside: Vector3) -> void:
	var n := (c - a).cross(b - a)
	var center := (a + b + c) / 3.0
	if n.dot(center - ref_inside) < 0.0:
		tris.append(a)
		tris.append(c)
		tris.append(b)
	else:
		tris.append(a)
		tris.append(b)
		tris.append(c)


static func _append_quad_out(tris: Array[Vector3], a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref_in: Vector3) -> void:
	_append_tri_out(tris, a, b, c, ref_in)
	_append_tri_out(tris, a, c, d, ref_in)


## 构建与渲染网格 100% 顶点一致的 56 三角船体解析射线网格（20 三角主双楔 + 36 三角三层阶梯装甲）。
## 顶点按 CW 绕序存储，外法线恒为 (v2 - v0).cross(v1 - v0)。
static func build_hull_triangles() -> PackedVector3Array:
	var tris: Array[Vector3] = []
	var bow_spine := Vector3(0.0, 0.0, BOW_Z_M) * U
	var bow_deck_l := Vector3(-24.0, -18.0, BOW_Z_M) * U
	var bow_deck_r := Vector3(24.0, -18.0, BOW_Z_M) * U
	var bow_trench_l := Vector3(-24.0, -52.0, BOW_Z_M) * U
	var bow_trench_r := Vector3(24.0, -52.0, BOW_Z_M) * U
	var bow_keel := Vector3(0.0, -72.0, BOW_Z_M) * U

	var stern_spine := Vector3(0.0, 42.0, STERN_Z_M) * U
	var stern_deck_l := Vector3(-STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_deck_r := Vector3(STERN_HALF_W_M, -18.0, STERN_Z_M) * U
	var stern_trench_l := Vector3(-STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_trench_r := Vector3(STERN_HALF_W_M, -96.0, STERN_Z_M) * U
	var stern_keel := Vector3(0.0, -HULL_DEPTH_M, STERN_Z_M) * U

	var ref_in := Vector3(0.0, -45.0, 0.0) * U
	_append_quad_out(tris, bow_spine, stern_spine, stern_deck_l, bow_deck_l, ref_in)
	_append_quad_out(tris, bow_spine, bow_deck_r, stern_deck_r, stern_spine, ref_in)
	_append_quad_out(tris, bow_deck_l, stern_deck_l, stern_trench_l, bow_trench_l, ref_in)
	_append_quad_out(tris, bow_deck_r, bow_trench_r, stern_trench_r, stern_deck_r, ref_in)
	_append_quad_out(tris, bow_trench_l, stern_trench_l, stern_keel, bow_keel, ref_in)
	_append_quad_out(tris, bow_trench_r, bow_keel, stern_keel, stern_trench_r, ref_in)
	_append_tri_out(tris, bow_spine, bow_deck_l, bow_trench_l, ref_in)
	_append_tri_out(tris, bow_spine, bow_trench_l, bow_keel, ref_in)
	_append_tri_out(tris, bow_spine, bow_keel, bow_trench_r, ref_in)
	_append_tri_out(tris, bow_spine, bow_trench_r, bow_deck_r, ref_in)
	_append_tri_out(tris, stern_spine, stern_deck_r, stern_trench_r, ref_in)
	_append_tri_out(tris, stern_spine, stern_trench_r, stern_keel, ref_in)
	_append_tri_out(tris, stern_spine, stern_keel, stern_trench_l, ref_in)
	_append_tri_out(tris, stern_spine, stern_trench_l, stern_deck_l, ref_in)

	for sp: Array in TERRACE_SPECS:
		var zf: float = sp[0]
		var zb: float = sp[1]
		var wf: float = sp[2]
		var wb: float = sp[3]
		var y0: float = sp[4]
		var y1: float = sp[5]
		var fl0 := Vector3(-wf, y0, zf) * U
		var fr0 := Vector3(wf, y0, zf) * U
		var bl0 := Vector3(-wb, y0, zb) * U
		var br0 := Vector3(wb, y0, zb) * U
		var fl1 := Vector3(-wf, y1, zf) * U
		var fr1 := Vector3(wf, y1, zf) * U
		var bl1 := Vector3(-wb, y1, zb) * U
		var br1 := Vector3(wb, y1, zb) * U
		var tref := Vector3(0.0, (y0 + y1) * 0.5, (zf + zb) * 0.5) * U
		_append_quad_out(tris, fl1, bl1, br1, fr1, tref)
		_append_quad_out(tris, fl0, fr0, br0, bl0, tref)
		_append_quad_out(tris, fl0, fl1, fr1, fr0, tref)
		_append_quad_out(tris, bl0, br0, br1, bl1, tref)
		_append_quad_out(tris, fl0, bl0, bl1, fl1, tref)
		_append_quad_out(tris, fr0, fr1, br1, br0, tref)

	return PackedVector3Array(tris)


static func build_dock_hull_boxes() -> Array[AABB]:
	var bay_w := 64.0 * U
	var bay_h := 34.0 * U
	var bay_d := 68.0 * U
	var wall_t := 8.0 * U
	var dock_pos := Vector3(0.0, 70.0, STERN_Z_M + 34.0) * U
	var specs := [
		[Vector3(bay_w + wall_t * 2.0, wall_t, bay_d), Vector3(0.0, bay_h * 0.5 + wall_t * 0.5, 0.0)],
		[Vector3(bay_w + wall_t * 2.0, wall_t, bay_d), Vector3(0.0, -bay_h * 0.5 - wall_t * 0.5, 0.0)],
		[Vector3(wall_t, bay_h, bay_d), Vector3(-bay_w * 0.5 - wall_t * 0.5, 0.0, 0.0)],
		[Vector3(wall_t, bay_h, bay_d), Vector3(bay_w * 0.5 + wall_t * 0.5, 0.0, 0.0)],
		[Vector3(bay_w + wall_t * 2.0, bay_h + wall_t * 2.0, wall_t), Vector3(0.0, 0.0, bay_d * 0.5 + wall_t * 0.5)],
	]
	var out: Array[AABB] = []
	for sp: Array in specs:
		var sz: Vector3 = sp[0]
		var center: Vector3 = dock_pos + (sp[1] as Vector3)
		out.append(AABB(center - sz * 0.5, sz))
	return out


## 为 space_hull 竞技场字典补全船体遮挡射线数据（兼容预烘焙 cooked 资产与未烘焙构建）。
static func ensure_hull_raycast_data(arena: Dictionary) -> void:
	if arena.is_empty():
		return
	var htris_v: Variant = arena.get("hull_tris")
	var htris: PackedVector3Array
	if htris_v is PackedVector3Array and (htris_v as PackedVector3Array).size() >= 3:
		htris = htris_v as PackedVector3Array
	else:
		htris = build_hull_triangles()
		arena["hull_tris"] = htris

	var hboxes_v: Variant = arena.get("hull_boxes")
	var hboxes: Array = []
	if hboxes_v is Array:
		hboxes = hboxes_v as Array
	else:
		arena["hull_boxes"] = hboxes
	if not bool(arena.get("_hull_dock_boxes_added", false)):
		for dbox: AABB in build_dock_hull_boxes():
			hboxes.append(dbox)
		arena["_hull_dock_boxes_added"] = true

	var haabb_v: Variant = arena.get("hull_aabb")
	if not (haabb_v is AABB and (haabb_v as AABB).has_volume()):
		var has_any := false
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for v: Vector3 in htris:
			lo = lo.min(v)
			hi = hi.max(v)
			has_any = true
		for hb_v in hboxes:
			if hb_v is AABB:
				var hb := hb_v as AABB
				lo = lo.min(hb.position)
				hi = hi.max(hb.end)
				has_any = true
		arena["hull_aabb"] = AABB(lo, hi - lo) if has_any else AABB()


## 实心星舰精确三维碰撞解算（与可视化网格 100% 同公式，零偏差、零穿模）：
## 覆盖 3km 线性双楔主船体 + 3 层精确梯形阶梯装甲 + 主舰桥/分舰桥/炮塔 AABB
static func resolve_hull_collision(pos: Vector3, radius: float, hull_boxes: Array) -> Dictionary:
	var p := pos
	var hit := false
	var out_n := Vector3.UP

	# 1. 主双楔船体精确解析碰撞
	var pm := p / U
	var rm := radius / U
	if pm.z >= STERN_Z_M - rm and pm.z <= BOW_Z_M + rm:
		var zc := clampf(pm.z, STERN_Z_M, BOW_Z_M)
		var tz := clampf((BOW_Z_M - zc) / SHIP_LEN_M, 0.0, 1.0)
		var hw := lerpf(24.0, STERN_HALF_W_M, tz)
		if absf(pm.x) <= hw + rm:
			var frac_x := clampf(absf(pm.x) / maxf(hw, 1.0), 0.0, 1.0)
			var y_spine := lerpf(0.0, 42.0, tz)
			var y_trench := lerpf(-52.0, -96.0, tz)
			var y_keel := lerpf(-72.0, -HULL_DEPTH_M, tz)
			var y_top := lerpf(y_spine, -18.0, frac_x)
			var y_bot := lerpf(y_keel, y_trench, frac_x)
			if pm.y <= y_top + rm and pm.y >= y_bot - rm:
				var pen_top := (y_top + rm) - pm.y
				var pen_bot := pm.y - (y_bot - rm)
				var pen_side := (hw + rm) - absf(pm.x)
				var pen_stern := pm.z - (STERN_Z_M - rm)
				var pen_bow := (BOW_Z_M + rm) - pm.z
				var best := pen_top
				var push := Vector3(0.0, pen_top, 0.0)
				var nrm := Vector3.UP
				if pen_bot < best:
					best = pen_bot; push = Vector3(0.0, -pen_bot, 0.0); nrm = Vector3.DOWN
				if pen_side < best:
					var sx := 1.0 if pm.x >= 0.0 else -1.0
					best = pen_side; push = Vector3(sx * pen_side, 0.0, 0.0); nrm = Vector3(sx, 0.0, 0.0)
				if pen_stern < best:
					best = pen_stern; push = Vector3(0.0, 0.0, -pen_stern); nrm = Vector3(0.0, 0.0, -1.0)
				if pen_bow < best:
					best = pen_bow; push = Vector3(0.0, 0.0, pen_bow); nrm = Vector3(0.0, 0.0, 1.0)
				p += push * U
				out_n = nrm
				hit = true

	# 2. 3 层阶梯装甲精确梯形解析碰撞（与网格顶点完全一致）
	for sp: Array in TERRACE_SPECS:
		pm = p / U
		var zf: float = sp[0]
		var zb: float = sp[1]
		var wf: float = sp[2]
		var wb: float = sp[3]
		var y0: float = sp[4]
		var y1: float = sp[5]
		if pm.z < zb - rm or pm.z > zf + rm or pm.y < y0 - rm or pm.y > y1 + rm:
			continue
		var tt := clampf((zf - pm.z) / maxf(zf - zb, 1.0), 0.0, 1.0)
		var tw := lerpf(wf, wb, tt)
		if absf(pm.x) > tw + rm:
			continue
		var pen_top := (y1 + rm) - pm.y
		var pen_bot := pm.y - (y0 - rm)
		var pen_side := (tw + rm) - absf(pm.x)
		var pen_front := (zf + rm) - pm.z
		var pen_back := pm.z - (zb - rm)
		var best := pen_top
		var push := Vector3(0.0, pen_top, 0.0)
		var nrm := Vector3.UP
		if pen_bot < best:
			best = pen_bot; push = Vector3(0.0, -pen_bot, 0.0); nrm = Vector3.DOWN
		if pen_side < best:
			var sx := 1.0 if pm.x >= 0.0 else -1.0
			best = pen_side; push = Vector3(sx * pen_side, 0.0, 0.0); nrm = Vector3(sx, 0.0, 0.0)
		if pen_front < best:
			best = pen_front; push = Vector3(0.0, 0.0, pen_front); nrm = Vector3(0.0, 0.0, 1.0)
		if pen_back < best:
			best = pen_back; push = Vector3(0.0, 0.0, -pen_back); nrm = Vector3(0.0, 0.0, -1.0)
		p += push * U
		out_n = nrm
		hit = true

	# 3. 主舰桥、分舰桥与炮座 AABB 碰撞
	for box_v in hull_boxes:
		var b: AABB = box_v
		var expanded := b.grow(radius)
		if not expanded.has_point(p):
			continue
		var dx0 := p.x - expanded.position.x
		var dx1 := expanded.end.x - p.x
		var dy0 := p.y - expanded.position.y
		var dy1 := expanded.end.y - p.y
		var dz0 := p.z - expanded.position.z
		var dz1 := expanded.end.z - p.z
		var best := dy1
		var push := Vector3(0.0, dy1, 0.0)
		var nrm := Vector3.UP
		if dy0 < best:
			best = dy0; push = Vector3(0.0, -dy0, 0.0); nrm = Vector3.DOWN
		if dx0 < best:
			best = dx0; push = Vector3(-dx0, 0.0, 0.0); nrm = Vector3.LEFT
		if dx1 < best:
			best = dx1; push = Vector3(dx1, 0.0, 0.0); nrm = Vector3.RIGHT
		if dz0 < best:
			best = dz0; push = Vector3(0.0, 0.0, -dz0); nrm = Vector3.FORWARD
		if dz1 < best:
			best = dz1; push = Vector3(0.0, 0.0, dz1); nrm = Vector3.BACK
		p += push
		out_n = nrm
		hit = true

	return {"pos": p, "hit": hit, "normal": out_n}


## 多层高耸主舰桥 + 两侧分舰桥 + 复杂通信塔尖
static func _build_command_bridge(root: Node3D, hull_mat: Material, dark_steel: Material,
		win_cool: Material, win_warm: Material, hull_boxes: Array[AABB]) -> void:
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
		hull_boxes.append(AABB(pos - sz * 0.5, sz))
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
		var sb_sz := Vector3(44.0, 42.0, 58.0) * U
		_box(bridge, "SubBridgeBase_%d" % idx, Vector3(44.0, 24.0, 58.0) * U, sb * U, hull_mat)
		hull_boxes.append(AABB(sb * U - Vector3(sb_sz.x * 0.5, 12.0 * U, sb_sz.z * 0.5), sb_sz))
		_box(bridge, "SubBridgeTop_%d" % idx, Vector3(28.0, 18.0, 34.0) * U, (sb + Vector3(0.0, 21.0, -4.0)) * U, dark_steel)
		_box(bridge, "SubBridgeWin_%d" % idx, Vector3(22.0, 2.0, 1.0) * U, (sb + Vector3(0.0, 24.0, 13.5)) * U, win_cool)


## 写实星舰表面设施：侧面舷窗、复杂天线桁架、雷达碟阵、多色航行/甲板指示灯与舰体照明泛光灯（零随机黑方块，零太阳能板）
static func _build_greebles_and_antennas(root: Node3D, steel_mat: Material, dark_steel: Material,
		win_warm: Material, win_cool: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20570302

	var red_led := _emissive_mat(Color(1.0, 0.16, 0.10), 5.0)
	var green_led := _emissive_mat(Color(0.16, 1.0, 0.36), 5.0)
	var amber_led := _emissive_mat(Color(1.0, 0.68, 0.14), 4.2)
	var cyan_led := _emissive_mat(Color(0.24, 0.86, 1.0), 4.2)

	# 1. 侧舷大量发光舷窗（精准贴合侧舷垂直装甲带）
	for batch in 2:
		var w_count := 820
		var w_mm := MultiMesh.new()
		w_mm.transform_format = MultiMesh.TRANSFORM_3D
		var w_box := BoxMesh.new()
		w_box.size = Vector3.ONE
		w_mm.mesh = w_box
		w_mm.instance_count = w_count
		for i in w_count:
			var side := -1.0 if (i % 2 == 0) else 1.0
			var z_m := rng.randf_range(STERN_Z_M + 40.0, BOW_Z_M - 60.0)
			var hw := half_width_at_z_m(z_m)
			var tz := clampf((BOW_Z_M - z_m) / SHIP_LEN_M, 0.0, 1.0)
			var y_lo := lerpf(-48.0, -90.0, tz)
			var deck_row := rng.randf_range(y_lo, -21.0)
			var pos := Vector3(side * (hw + 0.6), deck_row, z_m) * U
			var sz := Vector3(1.0, rng.randf_range(1.2, 2.5), rng.randf_range(2.4, 7.2)) * U
			w_mm.set_instance_transform(i, Transform3D(Basis.from_scale(sz), pos))
		var w_mmi := MultiMeshInstance3D.new()
		w_mmi.name = "SidePortholes_%d" % batch
		w_mmi.multimesh = w_mm
		w_mmi.material_override = win_warm if batch == 0 else win_cool
		w_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(w_mmi)

	# 2. 多色航行灯与甲板边缘示廓灯（左舷红灯、右舷绿灯、阶梯装甲边缘琥珀/青色示廓灯带）
	var nav_root := Node3D.new()
	nav_root.name = "ShipIndicatorLights"
	root.add_child(nav_root)
	for i in 22:
		var frac := float(i) / 21.0
		var z_m := lerpf(BOW_Z_M - 80.0, STERN_Z_M + 80.0, frac)
		var hw := half_width_at_z_m(z_m)
		# 左舷红航行灯 / 右舷绿航行灯
		var p_l := _box(nav_root, "PortNav_%d" % i, Vector3(2.2, 2.2, 5.5) * U,
			Vector3(-hw - 1.0, -17.0, z_m) * U, red_led)
		p_l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var p_r := _box(nav_root, "StarboardNav_%d" % i, Vector3(2.2, 2.2, 5.5) * U,
			Vector3(hw + 1.0, -17.0, z_m) * U, green_led)
		p_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 阶梯装甲边缘示廓灯（勾勒出清晰的歼星舰多层结构轮廓）
	for tidx in TERRACE_SPECS.size():
		var sp: Array = TERRACE_SPECS[tidx]
		var zf: float = sp[0]
		var zb: float = sp[1]
		var wf: float = sp[2]
		var wb: float = sp[3]
		var y1: float = sp[5]
		var led_mat := amber_led if tidx == 0 else (cyan_led if tidx == 1 else win_cool)
		for k in 14:
			var fk := float(k) / 13.0
			var zm := lerpf(zf - 25.0, zb + 25.0, fk)
			var wm := lerpf(wf, wb, fk)
			for side in [-1.0, 1.0]:
				var strip := _box(nav_root, "TerraceEdge_%d_%d_%d" % [tidx, k, int(side)],
					Vector3(1.6, 1.2, 16.0) * U,
					Vector3(side * (wm - 1.2), y1 + 0.6, zm) * U, led_mat)
				strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 3. 舰体外复杂天线桁架与雷达碟阵（坐落于真实船体/阶梯顶面，带红/青/琥珀多色航标灯）
	var ant_root := Node3D.new()
	ant_root.name = "ComplexAntennaAndRadar"
	root.add_child(ant_root)
	var ant_count := 32
	for i in ant_count:
		var side := -1.0 if (i % 2 == 0) else 1.0
		var z_m := lerpf(BOW_Z_M - 160.0, STERN_Z_M + 160.0, float(i) / float(ant_count - 1))
		var hw := half_width_at_z_m(z_m)
		var x_m := side * rng.randf_range(hw * 0.55, hw * 0.88)
		var y_base := lerpf(dorsal_y_at_z_m(z_m), -18.0, absf(x_m) / maxf(hw, 1.0))
		var mast_h := rng.randf_range(38.0, 102.0)
		var base := Vector3(x_m, y_base, z_m) * U

		# 桁架底座与主桅
		_box(ant_root, "AntFoot_%d" % i, Vector3(6.5, 4.0, 6.5) * U, base + Vector3(0.0, 2.0, 0.0) * U, dark_steel)
		_box(ant_root, "AntMast_%d" % i, Vector3(1.8, mast_h, 1.8) * U,
			base + Vector3(0.0, mast_h * 0.5, 0.0) * U, dark_steel)
		# 多层交叉细桁架横臂
		for k in 3:
			var frac := 0.40 + float(k) * 0.25
			var arm_w := rng.randf_range(12.0, 30.0)
			_box(ant_root, "AntCrossA_%d_%d" % [i, k], Vector3(arm_w, 0.8, 0.8) * U,
				base + Vector3(0.0, mast_h * frac, 0.0) * U, steel_mat)
			_box(ant_root, "AntCrossB_%d_%d" % [i, k], Vector3(0.8, 0.8, arm_w * 0.75) * U,
				base + Vector3(0.0, mast_h * frac, 0.0) * U, steel_mat)
		# 每 3 座天线附带一座倾斜雷达抛物面碟
		if i % 3 == 0:
			var dish := MeshInstance3D.new()
			var dm := CylinderMesh.new()
			dm.top_radius = 11.0 * U
			dm.bottom_radius = 2.5 * U
			dm.height = 4.0 * U
			dm.radial_segments = 16
			dish.mesh = dm
			dish.position = base + Vector3(0.0, mast_h * 0.72, 0.0) * U
			dish.rotation = Vector3(0.55, side * 0.6, 0.25)
			dish.material_override = steel_mat
			ant_root.add_child(dish)
		# 顶部多色航标警示灯
		var b_mat := red_led if (i % 3 == 0) else (amber_led if (i % 3 == 1) else cyan_led)
		var beacon := _box(ant_root, "AntBeacon_%d" % i, Vector3(1.8, 1.8, 1.8) * U,
			base + Vector3(0.0, mast_h + 1.2, 0.0) * U, b_mat)
		beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 4. 舰体结构照明泛光灯（沿背脊、阶梯装甲与舰桥分布，让星舰金属结构、Logo 与装甲层次清晰可见）
	var flood_root := Node3D.new()
	flood_root.name = "HullStructureFloodlights"
	root.add_child(flood_root)
	var flood_specs := [
		[Vector3(0.0, 82.0, 960.0), Color(0.86, 0.92, 1.0), 34.0, 260.0],
		[Vector3(0.0, 92.0, 600.0), Color(0.90, 0.94, 1.0), 38.0, 280.0],
		[Vector3(0.0, 118.0, 180.0), Color(0.86, 0.92, 1.0), 42.0, 320.0],
		[Vector3(0.0, 138.0, -240.0), Color(0.88, 0.93, 1.0), 44.0, 340.0],
		[Vector3(0.0, 152.0, -760.0), Color(0.90, 0.95, 1.0), 48.0, 380.0],
		[Vector3(0.0, 240.0, -1040.0), Color(0.88, 0.94, 1.0), 58.0, 420.0], # 照亮多层主舰桥
	]
	for fidx in flood_specs.size():
		var fs: Array = flood_specs[fidx]
		var fl := OmniLight3D.new()
		fl.name = "HullFlood_%d" % fidx
		fl.position = fs[0] * U
		fl.light_color = fs[1]
		fl.light_energy = float(fs[2])
		fl.omni_range = float(fs[3]) * U
		fl.omni_attenuation = 1.15
		fl.shadow_enabled = false
		flood_root.add_child(fl)


## 企业 Logo 巨幅装甲喷涂（Aethel Global）
static func _build_corporate_logos(root: Node3D) -> void:
	var logo_mat := StandardMaterial3D.new()
	logo_mat.albedo_texture = LOGO_TEX
	logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	logo_mat.albedo_color = Color(0.82, 0.86, 0.92, 0.72)
	logo_mat.metallic = 0.25
	logo_mat.roughness = 0.65

	var placements := [
		[Vector3(0.0, 48.8, 620.0), Vector2(88.0, 40.0)],
		[Vector3(-120.0, 74.8, -180.0), Vector2(128.0, 58.0)],
		[Vector3(120.0, 74.8, -180.0), Vector2(128.0, 58.0)],
		[Vector3(0.0, 102.8, -860.0), Vector2(148.0, 66.0)],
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


## 完整复用第三关回廊实验舱（Panopticon）材质、长廊道与舷外气闸，沿 -Z 水平朝船尾开口
static func _panopticon_palette() -> Dictionary:
	var deck := ShaderMaterial.new()
	deck.shader = preload("res://gfx/tile_floor.gdshader")
	deck.set_shader_parameter("base_col", Color("566169"))
	deck.set_shader_parameter("grout_col", Color("3e4950"))
	deck.set_shader_parameter("stain_col", Color("50575a"))
	deck.set_shader_parameter("tile", 4.30)
	deck.set_shader_parameter("grout", 0.032)
	deck.set_shader_parameter("stain", 0.15)
	deck.set_shader_parameter("wet", 0.04)
	deck.set_shader_parameter("rough", 0.46)
	deck.set_shader_parameter("metal", 0.42)
	return {
		"floor": deck,
		"frame": Kit.std(Color("394348"), 0.44, 0.52),
		"metal": Kit.std(Color("828d91"), 0.37, 0.58, {"bump": 0.04}),
		"dark": Kit.std(Color("202a31"), 0.48, 0.30, {"grime": 0.09}),
		"teal": Kit.std(Color("374b4e"), 0.50, 0.45),
		"amber_paint": Kit.std(Color("94816a"), 0.48, 0.32),
		"white": Kit.emissive(Color("e2ece8"), 2.3),
		"cyan": Kit.emissive(Color("91c8cd"), 1.5),
		"amber": Kit.emissive(Color("fac286"), 1.5),
		"red": Kit.emissive(Color("eb655b"), 2.2),
		"glass": Kit.glass(Color("81b6bc"), 0.20),
	}


static func _build_lab_breach(root: Node3D, dark_steel: Material) -> Dictionary:
	var deck_y_m := dorsal_y_at_z_m(SPAWN_Z_M)
	var airlock_root := Node3D.new()
	airlock_root.name = "PanopticonEjectionAirlock"
	# 水平架设在船头背脊上方，沿 -Z 朝向船尾外层空间（与实验室气闸方向 100% 统一且绝不穿模船壳）
	airlock_root.position = Vector3(0.0, (deck_y_m + 3.2) * U, SPAWN_Z_M * U)
	root.add_child(airlock_root)

	var palette := _panopticon_palette()

	# 1. 原版实验室舷外气闸（PanopticonAirlock）：z = 0.0 -> -12.35，内外气压门全开、远程解除联锁红灯
	var airlock := PanopticonAirlock.new()
	airlock.name = "LabAirlockShaft"
	airlock.position = Vector3.ZERO
	airlock_root.add_child(airlock)
	var dummy_solids: Array[AABB] = []
	airlock.build(palette, dummy_solids)
	airlock.set_doors(1.0, 1.0, null)
	airlock.set_override(true)
	if airlock.get("_exterior") != null:
		airlock._exterior.visible = false

	# 2. 实验室气闸前长廊道（与 panopticon_arena.gd _airlock_access 同规格，延伸 34u 形成纵深吸出通道）
	var corr_len := 34.0
	var corr_w := 7.28
	var half_w := corr_w * 0.5
	var corr_z_mid := corr_len * 0.5
	Kit.box(airlock_root, Vector3(corr_w + 0.74, 0.52, corr_len), Vector3(0.0, -0.26, corr_z_mid), palette["floor"])
	Kit.box(airlock_root, Vector3(corr_w + 0.74, 0.52, corr_len), Vector3(0.0, 6.65, corr_z_mid), palette["frame"])
	for side in [-1.0, 1.0]:
		var sx: float = side * (half_w + 0.24)
		Kit.box(airlock_root, Vector3(0.48, 6.39, corr_len), Vector3(sx, 3.195, corr_z_mid), palette["teal"])
		Kit.box(airlock_root, Vector3(0.22, 0.54, corr_len), Vector3(sx - side * 0.32, 0.28, corr_z_mid), palette["dark"])
		Kit.tube(airlock_root, Vector3(sx - side * 0.42, 5.45, 0.8), Vector3(sx - side * 0.42, 5.45, corr_len - 1.0), 0.11, palette["metal"])
		for zi in 9:
			var z := 2.0 + float(zi) * 3.6
			Kit.box(airlock_root, Vector3(0.22, 5.94, 0.30), Vector3(sx - side * 0.32, 3.08, z), palette["metal"])
			Kit.box(airlock_root, Vector3(0.06, 0.86, 0.10), Vector3(sx - side * 0.44, 2.90, z), palette["red"])
	for fi in 7:
		var fz := 2.4 + float(fi) * 4.6
		Kit.box(airlock_root, Vector3(3.40, 0.32, 0.68), Vector3(0.0, 6.22, fz), palette["dark"])
		Kit.box(airlock_root, Vector3(3.25, 0.13, 0.55), Vector3(0.0, 6.04, fz), palette["metal"])
		Kit.box(airlock_root, Vector3(3.00, 0.05, 0.34), Vector3(0.0, 5.96, fz), palette["white"])
		Kit.box(airlock_root, Vector3(6.20, 0.03, 0.50), Vector3(0.0, 0.02, fz), palette["dark"])
	# 廊道后端封板（衔接实验室主舱方向）
	Kit.box(airlock_root, Vector3(corr_w + 1.2, 7.2, 0.8), Vector3(0.0, 3.2, corr_len + 0.4), palette["teal"])
	Kit.box(airlock_root, Vector3(4.2, 3.8, 0.2), Vector3(0.0, 3.1, corr_len - 0.05), palette["red"])

	# 3. 船体外部重装甲舱罩与深埋基座（从外太空回看为完整星舰气闸舱段，不露薄壁也不悬空）
	var total_len := corr_len + 13.5
	var total_z_mid := (corr_len - 13.5) * 0.5
	_box(airlock_root, "AirlockBasePlinth", Vector3(13.5, 14.0, total_len + 4.0),
		Vector3(0.0, -7.5, total_z_mid), dark_steel)
	_box(airlock_root, "AirlockOuterRoof", Vector3(11.6, 2.2, total_len + 1.6),
		Vector3(0.0, 8.0, total_z_mid), dark_steel)
	for side in [-1.0, 1.0]:
		_box(airlock_root, "AirlockOuterWall_%d" % int(side), Vector3(1.8, 8.8, total_len + 1.6),
			Vector3(side * 5.0, 3.4, total_z_mid), dark_steel)
	# 气闸外口发射引道平台（衔接外太空）
	_box(airlock_root, "AirlockExitApron", Vector3(10.4, 0.8, 6.0),
		Vector3(0.0, -0.65, -15.6), dark_steel)
	for sx in [-1.0, 1.0]:
		Kit.box(airlock_root, Vector3(0.14, 0.14, 5.2), Vector3(sx * 3.1, -0.18, -15.4), palette["amber"])

	# 4. 廊道与气闸内部冷青 + 应急红橙照明
	for lz in [26.0, 15.0, 4.0]:
		var cl := OmniLight3D.new()
		cl.light_color = Color("b6dce6") if lz > 10.0 else Color(1.0, 0.42, 0.24)
		cl.light_energy = 3.2
		cl.omni_range = 18.0
		cl.position = Vector3(0.0, 5.2, lz)
		airlock_root.add_child(cl)

	airlock_root.add_child(PanopticonAirlock.make_exit_beacon())

	return {
		"airlock": airlock,
		"corridor_start": airlock_root.position + PanopticonAirlock.EJECT_CORRIDOR_START,
		"airlock_exit": airlock_root.position + PanopticonAirlock.EJECT_CORRIDOR_EXIT,
		"airlock_mouth": airlock_root.position + Vector3(0.0, 2.2, -13.0),
	}


## 船尾巨型推进器阵列 + 超长炽热橙红色尾焰
static func _build_stern_thrusters(root: Node3D, dark_steel: Material) -> Array:
	var t_root := Node3D.new()
	t_root.name = "SternThrusterFx"
	root.add_child(t_root)

	var flame_outer_mat := ShaderMaterial.new()
	flame_outer_mat.shader = PLUME_SHADER
	flame_outer_mat.set_shader_parameter("core_color", Vector3(1.0, 0.74, 0.22))
	flame_outer_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.26, 0.03))
	flame_outer_mat.set_shader_parameter("intensity", 3.0)
	flame_outer_mat.set_shader_parameter("speed", 6.5)

	var flame_inner_mat := ShaderMaterial.new()
	flame_inner_mat.shader = PLUME_SHADER
	flame_inner_mat.set_shader_parameter("core_color", Vector3(1.0, 0.96, 0.72))
	flame_inner_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.56, 0.10))
	flame_inner_mat.set_shader_parameter("intensity", 4.2)
	flame_inner_mat.set_shader_parameter("speed", 9.0)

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


## 船尾船坞入口（绕过主舰桥与船尾后方：开口朝后 -Z 的带纵深封底机库洞穴 + 洞口外闪烁红色点光源引导灯）
static func _build_stern_dock(root: Node3D, dark_steel: Material, steel_mat: Material) -> Dictionary:
	var dock_root := Node3D.new()
	dock_root.name = "SternHangarDock"
	# 位于船尾末端，洞口严格朝后（-Z，面向船尾外太空），玩家绕到船尾后方沿 +Z 飞入洞中
	var bay_w := 64.0 * U
	var bay_h := 34.0 * U
	var bay_d := 68.0 * U
	var wall_t := 8.0 * U
	var dock_pos := Vector3(0.0, 70.0, STERN_Z_M + 34.0) * U
	dock_root.position = dock_pos
	root.add_child(dock_root)

	# 船坞纵深洞穴外壳（顶 / 底 / 左 / 右 / +Z 深处封底舱壁，-Z 端完全敞开朝后）
	# The bulkhead owns the rear face. The other plates meet its inside edge.
	_box(dock_root, "DockRoof", Vector3(bay_w + wall_t * 2.0, wall_t, bay_d),
		Vector3(0.0, bay_h * 0.5 + wall_t * 0.5, 0.0), dark_steel)
	_box(dock_root, "DockFloor", Vector3(bay_w + wall_t * 2.0, wall_t, bay_d),
		Vector3(0.0, -bay_h * 0.5 - wall_t * 0.5, 0.0), steel_mat)
	_box(dock_root, "DockWallL", Vector3(wall_t, bay_h, bay_d),
		Vector3(-bay_w * 0.5 - wall_t * 0.5, 0.0, 0.0), dark_steel)
	_box(dock_root, "DockWallR", Vector3(wall_t, bay_h, bay_d),
		Vector3(bay_w * 0.5 + wall_t * 0.5, 0.0, 0.0), dark_steel)
	# 纵深洞穴尽头（+Z 端）封闭闸门背墙
	_box(dock_root, "DockBackBulkhead", Vector3(bay_w + wall_t * 2.0, bay_h + wall_t * 2.0, wall_t),
		Vector3(0.0, 0.0, bay_d * 0.5 + wall_t * 0.5), dark_steel)
	_box(dock_root, "DockInnerBlastDoor", Vector3(bay_w * 0.62, bay_h * 0.72, 2.2 * U),
		Vector3(0.0, -bay_h * 0.06, bay_d * 0.5 - 1.2 * U), steel_mat)

	# 洞内结构加强肋框与甲板引导光带
	var deck_strip_mat := _emissive_mat(Color(0.28, 0.88, 1.0), 3.2)
	for ri in 4:
		var rz := lerpf(-bay_d * 0.36, bay_d * 0.36, float(ri) / 3.0)
		_box(dock_root, "DockRibTop_%d" % ri, Vector3(bay_w, 2.2 * U, 2.6 * U),
			Vector3(0.0, bay_h * 0.5 - 1.1 * U, rz), steel_mat)
		for sx in [-1.0, 1.0]:
			_box(dock_root, "DockRibSide_%d_%d" % [ri, int(sx)], Vector3(2.2 * U, bay_h, 2.6 * U),
				Vector3(sx * (bay_w * 0.5 - 1.1 * U), 0.0, rz), steel_mat)
	for sx in [-1.0, 1.0]:
		var strip := _box(dock_root, "DockFloorStrip_%d" % int(sx),
			Vector3(1.4 * U, 0.5 * U, bay_d * 0.86),
			Vector3(sx * (bay_w * 0.28), -bay_h * 0.5 + 0.3 * U, 0.0), deck_strip_mat)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 船坞入口大气力场护盾（半透明淡青色，位于 -Z 洞口内侧）
	var field_mat := StandardMaterial3D.new()
	field_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	field_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	field_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	field_mat.albedo_color = Color(0.24, 0.82, 1.0, 0.20)
	field_mat.emission_enabled = true
	field_mat.emission = Color(0.28, 0.88, 1.0)
	field_mat.emission_energy_multiplier = 2.4
	var field := MeshInstance3D.new()
	var fm := QuadMesh.new()
	fm.size = Vector2(bay_w, bay_h)
	field.mesh = fm
	field.position = Vector3(0.0, 0.0, -bay_d * 0.42)
	field.material_override = field_mat
	dock_root.add_child(field)

	# -Z 洞口外侧闪烁红色引导灯 + 真实红色点光源（OmniLight3D），向后方太空延伸引导玩家绕后入洞
	var red_beacons: Array = []
	var mouth_z := -bay_d * 0.5
	var beacon_specs := [
		[Vector3(-bay_w * 0.52, bay_h * 0.36, mouth_z - 2.5 * U), 0.0],
		[Vector3(bay_w * 0.52, bay_h * 0.36, mouth_z - 2.5 * U), 0.0],
		[Vector3(-bay_w * 0.52, -bay_h * 0.36, mouth_z - 2.5 * U), 0.5],
		[Vector3(bay_w * 0.52, -bay_h * 0.36, mouth_z - 2.5 * U), 0.5],
		[Vector3(0.0, bay_h * 0.54, mouth_z - 2.5 * U), 1.0],
		[Vector3(-bay_w * 0.56, 0.0, mouth_z - 22.0 * U), 1.6],
		[Vector3(bay_w * 0.56, 0.0, mouth_z - 22.0 * U), 1.6],
		[Vector3(-bay_w * 0.60, 0.0, mouth_z - 46.0 * U), 2.3],
		[Vector3(bay_w * 0.60, 0.0, mouth_z - 46.0 * U), 2.3],
	]
	for bi in beacon_specs.size():
		var bpos: Vector3 = beacon_specs[bi][0]
		var bphase: float = float(beacon_specs[bi][1])
		var bmat := _emissive_mat(Color(1.0, 0.12, 0.06), 7.5)
		_box(dock_root, "RedBeaconHousing_%d" % bi, Vector3(3.6, 3.6, 3.6) * U,
			bpos + Vector3(0.0, 0.0, 1.4 * U), dark_steel)
		var bulb := MeshInstance3D.new()
		bulb.name = "RedBeaconBulb_%d" % bi
		var sm := SphereMesh.new()
		sm.radius = 2.1 * U
		sm.height = 4.2 * U
		sm.radial_segments = 14
		sm.rings = 8
		bulb.mesh = sm
		bulb.position = bpos
		bulb.material_override = bmat
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dock_root.add_child(bulb)

		var pl := OmniLight3D.new()
		pl.name = "RedBeaconPointLight_%d" % bi
		pl.light_color = Color(1.0, 0.14, 0.08)
		pl.light_energy = 28.0
		pl.omni_range = 115.0 * U
		pl.omni_attenuation = 1.1
		pl.shadow_enabled = false
		pl.position = bpos - Vector3(0.0, 0.0, 2.5 * U)
		dock_root.add_child(pl)
		red_beacons.append({"light": pl, "mat": bmat, "phase": bphase})

	# 洞穴内部冷青机库照明
	for iz in [-8.0 * U, 20.0 * U]:
		var dock_light := OmniLight3D.new()
		dock_light.light_color = Color(0.55, 0.90, 1.0)
		dock_light.light_energy = 14.0
		dock_light.omni_range = 120.0 * U
		dock_light.position = Vector3(0.0, 0.0, iz)
		dock_root.add_child(dock_light)

	# 严格判定区域：玩家必须从后方 (-Z) 飞越洞口进入纵深洞穴内部（深入至少 10m）才触发通关
	var inner_half_w := bay_w * 0.46
	var inner_half_h := bay_h * 0.46
	var inner_z_min := dock_pos.z - bay_d * 0.35
	var inner_z_max := dock_pos.z + bay_d * 0.48
	var interior_box := AABB(
		Vector3(dock_pos.x - inner_half_w, dock_pos.y - inner_half_h, inner_z_min),
		Vector3(inner_half_w * 2.0, inner_half_h * 2.0, inner_z_max - inner_z_min)
	)

	return {
		"center": dock_pos,
		"mouth": dock_pos + Vector3(0.0, 0.0, mouth_z),
		"radius": 32.0 * U,
		"interior_box": interior_box,
		"red_beacons": red_beacons,
	}


static func _aa_beam_mat(col: Color, detail: float, strength := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = AA_BEAM_SHADER
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("detail", detail)
	m.set_shader_parameter("strength", strength)
	return m


## 构建内外三层质感重型激光束（白热内核 + 橙红螺旋能量鞘 + 深红外层等离子辉光），对标 Wheel Sentry / Boss 激光
static func build_layered_laser(parent: Node3D, length: float, radius: float) -> Node3D:
	var holder := Node3D.new()
	parent.add_child(holder)

	var specs := [
		[radius * 0.38, Color("fff5cb"), 0.0, 1.35],
		[radius * 0.72, Color("ff5c24"), 0.58, 1.10],
		[radius * 1.18, Color("ff180c"), 1.0, 0.85],
	]
	for sp in specs:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = float(sp[0])
		cm.bottom_radius = float(sp[0])
		cm.height = length
		cm.radial_segments = 14
		cm.cap_top = false
		cm.cap_bottom = false
		mi.mesh = cm
		mi.position = Vector3(0.0, length * 0.5, 0.0)
		mi.material_override = _aa_beam_mat(sp[1], float(sp[2]), float(sp[3]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
	return holder


## 3 段防空激光阵列（重型装甲炮塔 + 同轴炮管炮口发射无限长内外三层激光束）
const AA_BEAM_INF_LEN := 25000.0

static func _build_aa_zones(root: Node3D, dark_steel: Material) -> Array:
	var aa_root := Node3D.new()
	aa_root.name = "AntiAirBeamZones"
	root.add_child(aa_root)

	var gunmetal := _metal_mat(Color(0.24, 0.27, 0.32), 0.88, 0.30)
	var ranges := [
		[AA1_Z_MIN_M, AA1_Z_MAX_M],
		[AA2_Z_MIN_M, AA2_Z_MAX_M],
		[AA3_Z_MIN_M, AA3_Z_MAX_M],
	]
	var zones: Array = []
	var muzzle_mat := _emissive_mat(Color(1.0, 0.36, 0.10), 6.5)

	for idx in ranges.size():
		var z_min_m: float = ranges[idx][0]
		var z_max_m: float = ranges[idx][1]
		var zone_node := Node3D.new()
		zone_node.name = "AAZone_%d" % idx
		aa_root.add_child(zone_node)

		var turrets: Array[Node3D] = []
		var barrels: Array[Node3D] = []
		var barrel_rests: Array[Basis] = []
		var muzzles: Array[Node3D] = []
		var beams: Array[Node3D] = []
		var lights: Array[OmniLight3D] = []

		# 每段布置 4 座重型双联装防空激光炮塔，炮管与无限长三层激光束严格同轴
		for k in 4:
			var side := -1.0 if (k % 2 == 0) else 1.0
			var tz_m := z_max_m - 12.0 if k < 2 else lerpf(z_max_m, z_min_m, 0.65)
			var tx_m := side * lerpf(62.0, 108.0, float(idx) * 0.42)
			var deck_tops := [48.0, 74.0, 102.0]
			var ty_m: float = deck_tops[idx]
			var tpos := Vector3(tx_m, ty_m, tz_m) * U

			var turret := Node3D.new()
			turret.name = "AATurret_%d_%d" % [idx, k]
			turret.position = tpos
			zone_node.add_child(turret)

			# 八角重装甲炮座 + 旋转炮塔壳体
			var plinth := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 7.5 * U
			pm.bottom_radius = 9.8 * U
			pm.height = 6.5 * U
			pm.radial_segments = 8
			plinth.mesh = pm
			plinth.position = Vector3(0.0, 3.25 * U, 0.0)
			plinth.material_override = dark_steel
			turret.add_child(plinth)

			_box(turret, "TurretHousing", Vector3(11.5, 6.2, 13.5) * U,
				Vector3(0.0, 8.8 * U, 0.0), gunmetal)
			_box(turret, "TurretCowl", Vector3(8.2, 3.6, 9.6) * U,
				Vector3(0.0, 12.8 * U, -0.8 * U), dark_steel)

			# 炮管俯仰万向节（+Y 为炮管炮口指向，与激光束严格同轴！）
			var barrel_pivot := Node3D.new()
			barrel_pivot.name = "BarrelPivot"
			barrel_pivot.position = Vector3(0.0, 11.8 * U, 0.0)
			barrel_pivot.rotation.z = side * 0.40
			turret.add_child(barrel_pivot)

			# 重型激光主炮管 + 两侧散热导轨 + 炮口箍环
			var main_barrel := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.top_radius = 1.45 * U
			bm.bottom_radius = 2.25 * U
			bm.height = 16.0 * U
			bm.radial_segments = 12
			main_barrel.mesh = bm
			main_barrel.position = Vector3(0.0, 8.0 * U, 0.0)
			main_barrel.material_override = dark_steel
			barrel_pivot.add_child(main_barrel)

			for rx in [-1.0, 1.0]:
				_box(barrel_pivot, "BarrelRail_%d" % int(rx), Vector3(0.65, 14.5, 1.1) * U,
					Vector3(rx * 2.05 * U, 7.6 * U, 0.0), gunmetal)

			var collar := MeshInstance3D.new()
			var cm_ring := CylinderMesh.new()
			cm_ring.top_radius = 2.05 * U
			cm_ring.bottom_radius = 2.05 * U
			cm_ring.height = 2.0 * U
			cm_ring.radial_segments = 12
			collar.mesh = cm_ring
			collar.position = Vector3(0.0, 15.2 * U, 0.0)
			collar.material_override = gunmetal
			barrel_pivot.add_child(collar)

			# 炮口发射点（位于炮管最前端 y = +16.0 * U）
			var muzzle_node := Node3D.new()
			muzzle_node.name = "MuzzlePoint"
			muzzle_node.position = Vector3(0.0, 16.0 * U, 0.0)
			barrel_pivot.add_child(muzzle_node)

			var muzzle_ball := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 1.95 * U
			sm.height = 3.9 * U
			muzzle_ball.mesh = sm
			muzzle_ball.material_override = muzzle_mat
			muzzle_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			muzzle_node.add_child(muzzle_ball)

			var mlight := OmniLight3D.new()
			mlight.light_color = Color(1.0, 0.24, 0.08)
			mlight.light_energy = 16.0
			mlight.omni_range = 90.0 * U
			muzzle_node.add_child(mlight)
			lights.append(mlight)

			# 从炮口沿炮管轴向射向无限深空（25,000 u ≈ 13.7 km，直至视距尽头无截断）
			var beam := build_layered_laser(muzzle_node, AA_BEAM_INF_LEN, 1.35 * U)
			beams.append(beam)
			turrets.append(turret)
			barrels.append(barrel_pivot)
			barrel_rests.append(barrel_pivot.transform.basis.orthonormalized())
			muzzles.append(muzzle_node)

		zones.append({
			"index": idx,
			"active": true,
			"z_min": z_min_m * U,
			"z_max": z_max_m * U,
			"node": zone_node,
			"turrets": turrets,
			"barrels": barrels,
			"barrel_rests": barrel_rests,
			"muzzles": muzzles,
			"beams": beams,
			"lights": lights,
			"curtain": null,
		})
	return zones


## 10 组舰体强光探照灯（真实 SpotLight3D 强光照亮金属船壳、玩家与怪物 + 极淡近灯头体积光晕）
static func _build_searchlights(root: Node3D, dark_steel: Material) -> Array:
	var sl_root := Node3D.new()
	sl_root.name = "SweepingSearchlightsAnim"
	root.add_child(sl_root)

	var cone_mat := ShaderMaterial.new()
	cone_mat.shader = CONE_SHADER
	cone_mat.set_shader_parameter("beam_color", Vector3(0.82, 0.92, 1.0))
	cone_mat.set_shader_parameter("opacity", 0.09)

	var lens_mat := _emissive_mat(Color(0.96, 0.99, 1.0), 10.0)

	var lights: Array = []
	for i in 10:
		var side := -1.0 if (i % 2 == 0) else 1.0
		var z_m := lerpf(SPAWN_Z_M - 80.0, DOCK_Z_M + 120.0, float(i) / 9.0)
		var x_m := side * lerpf(64.0, 155.0, float(i) / 9.0)
		var y_m := dorsal_y_at_z_m(z_m) + 26.0
		var pos := Vector3(x_m, y_m, z_m) * U

		var pivot := Node3D.new()
		pivot.position = pos
		pivot.rotation = Vector3(0.42, side * 0.35, 0.0)
		sl_root.add_child(pivot)
		_box(pivot, "SLHousing_%d" % i, Vector3(4.5, 4.5, 6.0) * U, Vector3.ZERO, dark_steel)
		var lens := _box(pivot, "SLLens_%d" % i, Vector3(3.4, 3.4, 0.8) * U, Vector3(0.0, 0.0, -3.2 * U), lens_mat)
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 真实强光聚光灯（实际照亮星舰装甲与战斗空域）
		var spot := SpotLight3D.new()
		spot.light_color = Color(0.92, 0.96, 1.0)
		spot.light_energy = 95.0
		spot.spot_range = 380.0 * U
		spot.spot_attenuation = 1.1
		spot.spot_angle = 26.0
		spot.spot_angle_attenuation = 0.65
		spot.shadow_enabled = false
		pivot.add_child(spot)

		# 极淡的近灯口体积微光（不再出现硬边白三角）
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.6 * U
		cm.bottom_radius = 24.0 * U
		cm.height = 140.0 * U
		cm.radial_segments = 16
		cm.cap_top = false
		cm.cap_bottom = false
		cone.mesh = cm
		cone.rotation.x = -PI * 0.5
		cone.position = Vector3(0.0, 0.0, -70.0 * U)
		cone.material_override = cone_mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(cone)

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
