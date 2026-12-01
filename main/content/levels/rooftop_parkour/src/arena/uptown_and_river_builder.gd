class_name RooftopUptownRiverBuilder
extends RefCounted
## 上城区、弯折河流、体积云层与中心最高楼建模构建器（rooftop_parkour）。
##
## 世界尺度：1 m = 1.82815356 u（M_PER_UNIT = 0.547, U_PER_M = 1.0 / 0.547）
## 严格禁止纯色与低模：全部几何均采用程序化 SurfaceTool 高模与 RooftopCityMaterials /
## RooftopVehicleTextures / RooftopBillboardFactory，并通过 MultiMeshInstance3D 合批。

const CityMaterials := preload("../gfx/city_materials.gd")
const BillboardFactory := preload("../assets/billboard_factory.gd")
const VehicleTextures := preload("../vehicles/vehicle_textures.gd")

const M_PER_UNIT: float = 0.547
const U_PER_M: float = 1.0 / M_PER_UNIT

# 核心坐标与尺度常量（米）
const ABYSS_BASE_Y_M: float = -80.0
const RIVER_Y_M: float = -12.0
const RIVER_BANK_TOP_M: float = -3.8
const RIVER_BANK_BOT_M: float = -18.0
const RIVER_SAMPLES: int = 84

const CLOUD_MIN_Y_M: float = 92.0
const CLOUD_MAX_Y_M: float = 125.0

const GOAL_POS_M: Vector3 = Vector3(0.0, 260.0, -3500.0)
const GOAL_HALF_SIZE_M: float = 30.0 # 60m x 60m 方形平台
const GOAL_RADIUS_M: float = 25.0

const UPTOWN_CENTER_Z_M: float = -3600.0
const BILLBOARD_MAX_DIST_U: float = 4200.0 * U_PER_M

static var _active_controller: UptownRiverController = null


static func _m(meters: float) -> float:
	return meters * U_PER_M


static func _mv(x_m: float, y_m: float, z_m: float) -> Vector3:
	return Vector3(x_m * U_PER_M, y_m * U_PER_M, z_m * U_PER_M)


## 构建完整上城区、弯折河流、体积云与中心最高楼。
## 返回 Dictionary：
##   "node": Node3D
##   "controller": UptownRiverController (Node3D)
##   "platforms": Array[Dictionary]
##   "goal_center": Vector3
##   "goal_radius_u": float
##   "step_boats": Callable
##   "update_lod": Callable
##   "stats": Dictionary
static func build(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "UptownAndRiverZone"
	if parent != null:
		parent.add_child(root)

	var controller := UptownRiverController.new()
	controller.name = "UptownRiverController"
	root.add_child(controller)
	_active_controller = controller

	var stats: Dictionary = {
		"multimesh_nodes": 0,
		"building_instances": 0,
		"neon_instances": 0,
		"stair_instances": 0,
		"billboard_count": 0,
		"boat_count": 0,
		"cloud_layers": 0,
	}

	# 1. 弯折河流区（4km x 1km 主河道 + 延伸至 Z=-260m 河湾 + 防洪堤岸 + 航标 + 跨河大桥 + 飘动船只）
	var river_curve: PackedVector2Array = _sample_river_centerline_m()
	_build_curved_river_and_banks(root, river_curve, stats)
	_build_river_bridges(root, river_curve, stats)
	_build_river_boats(root, controller, river_curve, stats)

	# 2. 上城区立体高楼群（4km x 3km 核心区 + 4km x 8km 天际线边界）+ 霓虹灯带 + 楼外盘旋楼梯
	_build_uptown_skyline(root, stats)

	# 3. 巨型广告灯牌群（24 座，含多座希微通缉令、Aethel Global、麦克斯韦之瞳）
	_build_billboard_cluster(root, controller, stats)

	# 4. 体积云层（Y = 92m ~ 125m，严格高于 85m）
	_build_volumetric_clouds(root, stats)

	# 5. 中心最高楼（260.0m，顶部 60m x 60m 方形平台）
	var platforms: Array[Dictionary] = []
	_build_central_skyscraper(root, platforms)

	var goal_center: Vector3 = _mv(GOAL_POS_M.x, GOAL_POS_M.y, GOAL_POS_M.z)
	var goal_radius_u: float = _m(GOAL_RADIUS_M)

	return {
		"node": root,
		"controller": controller,
		"platforms": platforms,
		"goal_center": goal_center,
		"goal_radius_u": goal_radius_u,
		"step_boats": Callable(controller, "step_boats"),
		"update_lod": Callable(controller, "update_lod"),
		"stats": stats,
	}


static func step_boats(dt: float) -> void:
	if _active_controller != null and is_instance_valid(_active_controller):
		_active_controller.step_boats(dt)


static func update_lod(player_pos: Vector3) -> void:
	if _active_controller != null and is_instance_valid(_active_controller):
		_active_controller.update_lod(player_pos)


# ==============================================================================
# 1. 弯折河流区（X in [-2000m, +2000m], Z in [-2000m, -1000m] + Z=-260m 河湾）
# ==============================================================================

## 生成带有明显 S 型弯折的河道中心线（米制 XZ）：
## 从西北 (-2000, -1720) 蜿蜒向南折入 Z = -260m（进入第三栋楼前下方俯瞰视野），再折向东北 (+2000, -1420)
static func _sample_river_centerline_m() -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(RIVER_SAMPLES + 1)
	for i in range(RIVER_SAMPLES + 1):
		var t: float = float(i) / float(RIVER_SAMPLES)
		var x_m: float = lerpf(-2050.0, 2050.0, t)
		# 基线在 Z = -1420m，在 X ≈ +70m 处产生一个向南突出至 Z ≈ -260m 的壮观大河湾
		var bend_south: float = 1140.0 * exp(-pow((x_m - 70.0) / 410.0, 2.0))
		var meander_w: float = -240.0 * sin(t * TAU * 1.35 + 0.45)
		var meander_fine: float = 95.0 * cos(t * TAU * 3.0)
		var z_m: float = -1420.0 + bend_south + meander_w + meander_fine
		# 确保最南端河湾中心在 Z ≈ -340m（水面半宽 ~125m -> 南岸到达 Z ≈ -215m..-260m）
		z_m = clampf(z_m, -1860.0, -350.0)
		pts[i] = Vector2(x_m, z_m)
	return pts


static func _river_half_width_m(x_m: float) -> float:
	# 河湾处略收窄至 ~115m（总宽 230m），主航道区宽至 ~155m（总宽 310m）
	var bend_t: float = exp(-pow((x_m - 70.0) / 460.0, 2.0))
	return lerpf(155.0, 112.0, bend_t)


static func _build_curved_river_and_banks(root: Node3D, curve: PackedVector2Array, stats: Dictionary) -> void:
	var river_group := Node3D.new()
	river_group.name = "CurvedRiverZone"
	root.add_child(river_group)

	var st_water := SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_bank := SurfaceTool.new()
	st_bank.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_rail := SurfaceTool.new()
	st_rail.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n_pts: int = curve.size()
	var left_edge := PackedVector2Array()
	var right_edge := PackedVector2Array()
	var tangents := PackedVector2Array()
	left_edge.resize(n_pts)
	right_edge.resize(n_pts)
	tangents.resize(n_pts)

	for i in n_pts:
		var p: Vector2 = curve[i]
		var p_prev: Vector2 = curve[maxi(i - 1, 0)]
		var p_next: Vector2 = curve[mini(i + 1, n_pts - 1)]
		var tangent: Vector2 = (p_next - p_prev).normalized()
		if tangent.length_squared() < 0.001:
			tangent = Vector2.RIGHT
		var normal: Vector2 = Vector2(-tangent.y, tangent.x)
		var hw: float = _river_half_width_m(p.x)
		tangents[i] = tangent
		left_edge[i] = p + normal * hw
		right_edge[i] = p - normal * hw

	var y_water: float = _m(RIVER_Y_M)
	var y_bot: float = _m(RIVER_BANK_BOT_M)
	var y_ledge: float = _m(RIVER_Y_M + 1.8)
	var y_top: float = _m(RIVER_BANK_TOP_M)

	# 构建主弯折河道水面 + 两侧阶梯式防洪堤岸（含斜坡护岸、立面挡土墙、顶部防洪堤步道）
	for i in range(n_pts - 1):
		var l0: Vector2 = left_edge[i]
		var l1: Vector2 = left_edge[i + 1]
		var r0: Vector2 = right_edge[i]
		var r1: Vector2 = right_edge[i + 1]

		var n0: Vector2 = Vector2(-tangents[i].y, tangents[i].x)
		var n1: Vector2 = Vector2(-tangents[i + 1].y, tangents[i + 1].x)

		# 水面（含横向 4 分段以提升顶点平滑度）
		for s in 4:
			var f0: float = float(s) / 4.0
			var f1: float = float(s + 1) / 4.0
			var a0: Vector2 = r0.lerp(l0, f0)
			var b0: Vector2 = r0.lerp(l0, f1)
			var a1: Vector2 = r1.lerp(l1, f0)
			var b1: Vector2 = r1.lerp(l1, f1)
			_add_quad_up(
				st_water,
				Vector3(_m(a0.x), y_water, _m(a0.y)),
				Vector3(_m(b0.x), y_water, _m(b0.y)),
				Vector3(_m(b1.x), y_water, _m(b1.y)),
				Vector3(_m(a1.x), y_water, _m(a1.y))
			)

		# 左岸 & 右岸防洪堤剖面（水面下斜坡 -> 亲水平台 -> 垂直挡墙 -> 顶部堤岸路面）
		_add_bank_segment(st_bank, st_rail, l0, l1, n0, n1, 1.0, y_bot, y_ledge, y_top)
		_add_bank_segment(st_bank, st_rail, r0, r1, n0, n1, -1.0, y_bot, y_ledge, y_top)

	# 在 Z in [-1950m, -1480m] 补充北部蓄水主河盆，强化 4km x 1km 河流区的纵深水域感
	_add_quad_up(
		st_water,
		_mv(-2000.0, RIVER_Y_M - 0.15, -1960.0),
		_mv(2000.0, RIVER_Y_M - 0.15, -1960.0),
		_mv(2000.0, RIVER_Y_M - 0.15, -1380.0),
		_mv(-2000.0, RIVER_Y_M - 0.15, -1380.0)
	)

	var water_mi := MeshInstance3D.new()
	water_mi.name = "CyberRiverWater"
	st_water.generate_normals()
	st_water.generate_tangents()
	water_mi.mesh = st_water.commit()
	water_mi.material_override = CityMaterials.get_river_water("uptown_river", {"reflection_intensity": 3.15, "wave_scale_a": 0.045, "wave_scale_b": 0.11})
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	river_group.add_child(water_mi)

	var bank_mi := MeshInstance3D.new()
	bank_mi.name = "FloodEmbankments"
	st_bank.generate_normals()
	st_bank.generate_tangents()
	bank_mi.mesh = st_bank.commit()
	bank_mi.material_override = CityMaterials.get_wet_concrete("river_embankment")
	river_group.add_child(bank_mi)

	var rail_mi := MeshInstance3D.new()
	rail_mi.name = "EmbankmentSteelTrim"
	st_rail.generate_normals()
	st_rail.generate_tangents()
	rail_mi.mesh = st_rail.commit()
	rail_mi.material_override = CityMaterials.get_skybridge_metal("river_trim")
	river_group.add_child(rail_mi)

	# 沿河岸布置高模防洪堤扶壁墩与发光航标（MultiMesh 合批）
	_build_bank_beacons_and_buttresses(river_group, left_edge, right_edge, tangents, stats)


static func _add_bank_segment(
	st_bank: SurfaceTool,
	st_rail: SurfaceTool,
	p0: Vector2,
	p1: Vector2,
	n0: Vector2,
	n1: Vector2,
	side_sign: float,
	y_bot: float,
	y_ledge: float,
	y_top: float
) -> void:
	var dir0: Vector2 = n0 * side_sign
	var dir1: Vector2 = n1 * side_sign

	var w0_in: Vector2 = p0 - dir0 * 3.0
	var w1_in: Vector2 = p1 - dir1 * 3.0
	var w0_ledge: Vector2 = p0 + dir0 * 3.5
	var w1_ledge: Vector2 = p1 + dir1 * 3.5
	var w0_wall: Vector2 = p0 + dir0 * 4.5
	var w1_wall: Vector2 = p1 + dir1 * 4.5
	var w0_out: Vector2 = p0 + dir0 * 14.0
	var w1_out: Vector2 = p1 + dir1 * 14.0

	# 1. 水下护坡
	_add_quad_auto(
		st_bank,
		Vector3(_m(w0_in.x), y_bot, _m(w0_in.y)),
		Vector3(_m(w1_in.x), y_bot, _m(w1_in.y)),
		Vector3(_m(p1.x), y_ledge, _m(p1.y)),
		Vector3(_m(p0.x), y_ledge, _m(p0.y)),
		side_sign < 0.0
	)
	# 2. 亲水检修步道
	_add_quad_auto(
		st_bank,
		Vector3(_m(p0.x), y_ledge, _m(p0.y)),
		Vector3(_m(p1.x), y_ledge, _m(p1.y)),
		Vector3(_m(w1_ledge.x), y_ledge, _m(w1_ledge.y)),
		Vector3(_m(w0_ledge.x), y_ledge, _m(w0_ledge.y)),
		side_sign < 0.0
	)
	# 3. 垂直防洪挡墙
	_add_quad_auto(
		st_bank,
		Vector3(_m(w0_ledge.x), y_ledge, _m(w0_ledge.y)),
		Vector3(_m(w1_ledge.x), y_ledge, _m(w1_ledge.y)),
		Vector3(_m(w1_wall.x), y_top, _m(w1_wall.y)),
		Vector3(_m(w0_wall.x), y_top, _m(w0_wall.y)),
		side_sign < 0.0
	)
	# 4. 顶部防洪堤路基
	_add_quad_auto(
		st_bank,
		Vector3(_m(w0_wall.x), y_top, _m(w0_wall.y)),
		Vector3(_m(w1_wall.x), y_top, _m(w1_wall.y)),
		Vector3(_m(w1_out.x), y_top, _m(w1_out.y)),
		Vector3(_m(w0_out.x), y_top, _m(w0_out.y)),
		side_sign < 0.0
	)
	# 5. 堤顶金属护栏梁
	var r0_a: Vector2 = w0_wall + dir0 * 0.4
	var r1_a: Vector2 = w1_wall + dir1 * 0.4
	var y_rail_top: float = y_top + _m(1.3)
	_add_quad_auto(
		st_rail,
		Vector3(_m(r0_a.x), y_top + _m(0.8), _m(r0_a.y)),
		Vector3(_m(r1_a.x), y_top + _m(0.8), _m(r1_a.y)),
		Vector3(_m(r1_a.x), y_rail_top, _m(r1_a.y)),
		Vector3(_m(r0_a.x), y_rail_top, _m(r0_a.y)),
		side_sign < 0.0
	)


static func _build_bank_beacons_and_buttresses(
	river_group: Node3D,
	left_edge: PackedVector2Array,
	right_edge: PackedVector2Array,
	tangents: PackedVector2Array,
	stats: Dictionary
) -> void:
	# 扶壁墩网格（多段阶梯金属混凝土墩）
	var buttress_mesh: ArrayMesh = _make_buttress_mesh()
	var beacon_pole_mesh: ArrayMesh = _make_beacon_pole_mesh()
	var beacon_light_mesh: ArrayMesh = _make_box_mesh(Vector3(_m(1.2), _m(3.4), _m(1.2)))

	var buttress_xforms: Array[Transform3D] = []
	var pole_xforms: Array[Transform3D] = []
	var light_xforms: Array[Transform3D] = []
	var light_colors: Array[Color] = []

	var n_pts: int = left_edge.size()
	var y_top: float = _m(RIVER_BANK_TOP_M)
	var y_water: float = _m(RIVER_Y_M)

	var st_shore_cyan := SurfaceTool.new()
	st_shore_cyan.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_shore_amber := SurfaceTool.new()
	st_shore_amber.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(n_pts - 1):
		var n0: Vector2 = Vector2(-tangents[i].y, tangents[i].x)
		var n1: Vector2 = Vector2(-tangents[i + 1].y, tangents[i + 1].x)
		var l0: Vector2 = left_edge[i] + n0 * 4.7
		var l1: Vector2 = left_edge[i + 1] + n1 * 4.7
		var r0: Vector2 = right_edge[i] - n0 * 4.7
		var r1: Vector2 = right_edge[i + 1] - n1 * 4.7
		var y_lip: float = y_top + _m(0.75)
		_add_xform_strut_m(st_shore_cyan, Vector3(_m(l0.x), y_lip, _m(l0.y)), Vector3(_m(l1.x), y_lip, _m(l1.y)), 0.72)
		_add_xform_strut_m(st_shore_amber, Vector3(_m(r0.x), y_lip, _m(r0.y)), Vector3(_m(r1.x), y_lip, _m(r1.y)), 0.72)

	var shore_cyan_mi := MeshInstance3D.new()
	shore_cyan_mi.name = "RiverShorelineNeon_North"
	st_shore_cyan.generate_normals()
	shore_cyan_mi.mesh = st_shore_cyan.commit()
	shore_cyan_mi.material_override = CityMaterials.get_neon_strip(Color(0.14, 0.94, 1.0), 4.2, "flow", "river_shore_cyan")
	shore_cyan_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	river_group.add_child(shore_cyan_mi)

	var shore_amber_mi := MeshInstance3D.new()
	shore_amber_mi.name = "RiverShorelineNeon_South"
	st_shore_amber.generate_normals()
	shore_amber_mi.mesh = st_shore_amber.commit()
	shore_amber_mi.material_override = CityMaterials.get_neon_strip(Color(1.0, 0.46, 0.16), 4.2, "flow", "river_shore_amber")
	shore_amber_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	river_group.add_child(shore_amber_mi)

	for i in range(1, n_pts - 1):
		var tan2: Vector2 = tangents[i]
		var yaw: float = atan2(tan2.x, tan2.y)
		var basis_rot := Basis(Vector3.UP, yaw)
		var n2: Vector2 = Vector2(-tan2.y, tan2.x)
		var in_bend: bool = (left_edge[i].y > -1080.0 or right_edge[i].y > -1080.0)

		# 河湾内加密扶壁墩，外围每 4 点放一座
		if (in_bend and i % 2 == 0) or (not in_bend and i % 4 == 0):
			var lp: Vector2 = left_edge[i] + n2 * 4.2
			var rp: Vector2 = right_edge[i] - n2 * 4.2
			buttress_xforms.append(Transform3D(basis_rot, Vector3(_m(lp.x), y_water, _m(lp.y))))
			buttress_xforms.append(Transform3D(basis_rot.rotated(Vector3.UP, PI), Vector3(_m(rp.x), y_water, _m(rp.y))))

		# 河湾处加密岸线航标灯（每 2 点一对），外围每 4 点一对，清晰勾勒弯折河岸线
		if (in_bend and i % 2 == 0) or (not in_bend and i % 4 == 0):
			var lp_b: Vector2 = left_edge[i] + n2 * 5.2
			var rp_b: Vector2 = right_edge[i] - n2 * 5.2
			pole_xforms.append(Transform3D(basis_rot, Vector3(_m(lp_b.x), y_top, _m(lp_b.y))))
			pole_xforms.append(Transform3D(basis_rot, Vector3(_m(rp_b.x), y_top, _m(rp_b.y))))

			light_xforms.append(Transform3D(basis_rot, Vector3(_m(lp_b.x), y_top + _m(7.6), _m(lp_b.y))))
			light_colors.append(Color(0.12, 0.96, 1.0))

			light_xforms.append(Transform3D(basis_rot, Vector3(_m(rp_b.x), y_top + _m(7.6), _m(rp_b.y))))
			light_colors.append(Color(1.0, 0.42, 0.14))

	_add_multimesh(river_group, "RiverButtresses", buttress_mesh, CityMaterials.get_skybridge_metal("buttress"), buttress_xforms, [], 0.0, stats)
	_add_multimesh(river_group, "RiverBeaconPoles", beacon_pole_mesh, CityMaterials.get_skybridge_metal("beacon_pole"), pole_xforms, [], _m(2600.0), stats)
	_add_multimesh(
		river_group,
		"RiverBeaconLights",
		beacon_light_mesh,
		CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 5.6, "flow", "river_beacon_flow"),
		light_xforms,
		light_colors,
		_m(3400.0),
		stats
	)
	stats["river_beacon_count"] = light_xforms.size()


static func _build_river_bridges(root: Node3D, curve: PackedVector2Array, stats: Dictionary) -> void:
	# 在 X ≈ -680m 与 X ≈ +760m 处搭建两座跨河赛博斜拉高架桥，增强河流立体层次
	var bridge_indices: Array[int] = [28, 58]
	var deck_mat: ShaderMaterial = CityMaterials.get_skybridge_metal("river_bridge")
	var neon_mat: ShaderMaterial = CityMaterials.get_neon_strip(Color(0.14, 0.92, 1.0), 4.4, "flow", "bridge_neon")

	var st_struct := SurfaceTool.new()
	st_struct.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_neon := SurfaceTool.new()
	st_neon.begin(Mesh.PRIMITIVE_TRIANGLES)

	for idx in bridge_indices:
		var p: Vector2 = curve[idx]
		var tan2: Vector2 = (curve[idx + 1] - curve[idx - 1]).normalized()
		var norm2: Vector2 = Vector2(-tan2.y, tan2.x)
		var span_m: float = _river_half_width_m(p.x) * 2.0 + 42.0
		var yaw: float = atan2(norm2.x, norm2.y)
		var b_basis := Basis(Vector3.UP, yaw)
		var deck_pos := Vector3(_m(p.x), _m(16.0), _m(p.y))

		# 桥面主梁与桥下箱梁腹板
		_add_xform_box(st_struct, Transform3D(b_basis, deck_pos), Vector3(_m(18.0), _m(3.6), _m(span_m)))
		_add_xform_box(st_struct, Transform3D(b_basis, deck_pos + Vector3(0.0, _m(-2.4), 0.0)), Vector3(_m(12.8), _m(1.8), _m(span_m)))

		# 桥侧防撞护栏（混凝土/钢制防撞墙基座 + 上下双道防撞钢梁 + 定期立柱）
		for sx in [-1.0, 1.0]:
			var rail_x: float = 8.9 * sx
			# 防撞基座矮墙
			_add_xform_box(st_struct, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(rail_x), _m(2.15), 0.0)), Vector3(_m(0.85), _m(0.75), _m(span_m)))
			# 上下双道防撞钢梁
			_add_xform_box(st_struct, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(rail_x), _m(3.25), 0.0)), Vector3(_m(0.34), _m(0.28), _m(span_m)))
			_add_xform_box(st_struct, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(rail_x), _m(2.72), 0.0)), Vector3(_m(0.28), _m(0.20), _m(span_m)))
			# 护栏立柱
			var post_count: int = maxi(10, int(round(span_m / 12.0)))
			for pi in range(post_count + 1):
				var pz_m: float = lerpf(-span_m * 0.49, span_m * 0.49, float(pi) / float(post_count))
				_add_xform_box(st_struct, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(rail_x), _m(2.80), _m(pz_m))), Vector3(_m(0.42), _m(1.45), _m(0.42)))

		# 两侧霓虹护栏灯带
		_add_xform_box(st_neon, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(9.25), _m(2.4), 0.0)), Vector3(_m(0.32), _m(0.55), _m(span_m)))
		_add_xform_box(st_neon, Transform3D(b_basis, deck_pos + b_basis * Vector3(_m(-9.25), _m(2.4), 0.0)), Vector3(_m(0.32), _m(0.55), _m(span_m)))

		# 两座斜拉桥塔 + 桥墩桁架底座 + 高模斜拉索
		var deck_top_y: float = 17.8
		var tower_base_y: float = RIVER_Y_M - 4.0
		for side in [-1.0, 1.0]:
			var tower_z_m: float = span_m * 0.28 * side
			var tower_offset: Vector3 = b_basis * Vector3(0.0, 0.0, _m(tower_z_m))
			var tower_base: Vector3 = Vector3(_m(p.x), _m(tower_base_y), _m(p.y)) + tower_offset

			# H 型双柱塔身（左右主塔柱 + 顶部横梁 + 桥下横梁 + 塔冠）
			for sx in [-1.0, 1.0]:
				var leg_off: Vector3 = b_basis * Vector3(_m(9.2 * sx), _m(48.0), 0.0)
				_add_xform_box(st_struct, Transform3D(b_basis, tower_base + leg_off), Vector3(_m(3.4), _m(96.0), _m(5.2)))
			_add_xform_box(st_struct, Transform3D(b_basis, tower_base + Vector3(0.0, _m(88.0), 0.0)), Vector3(_m(21.6), _m(4.8), _m(5.4)))
			_add_xform_box(st_struct, Transform3D(b_basis, tower_base + Vector3(0.0, _m(56.0), 0.0)), Vector3(_m(19.6), _m(3.6), _m(4.4)))
			_add_xform_box(st_struct, Transform3D(b_basis, tower_base + Vector3(0.0, _m(29.0), 0.0)), Vector3(_m(20.4), _m(3.8), _m(5.2)))

			# 桥墩桁架底座（水下承台 + 水线阶梯防撞墩 + 桁架斜撑 K-bracing + 托架斜撑）
			_add_xform_box(st_struct, Transform3D(b_basis, tower_base + Vector3(0.0, _m(3.5), 0.0)), Vector3(_m(25.5), _m(7.0), _m(11.5)))
			_add_xform_box(st_struct, Transform3D(b_basis, tower_base + Vector3(0.0, _m(9.0), 0.0)), Vector3(_m(22.5), _m(4.0), _m(8.5)))
			# 桥墩 K 型桁架斜撑（从承台连至桥面下方横梁）
			_add_xform_strut_m(st_struct, tower_base + b_basis * Vector3(_m(-9.0), _m(10.5), 0.0), tower_base + b_basis * Vector3(0.0, _m(28.0), 0.0), 1.35)
			_add_xform_strut_m(st_struct, tower_base + b_basis * Vector3(_m(9.0), _m(10.5), 0.0), tower_base + b_basis * Vector3(0.0, _m(28.0), 0.0), 1.35)
			# 纵向桥墩斜撑托臂（承托桥面主梁）
			for dz in [-1.0, 1.0]:
				for sx in [-1.0, 1.0]:
					var pier_pt: Vector3 = tower_base + b_basis * Vector3(_m(6.4 * sx), _m(11.5), _m(3.8 * dz))
					var deck_pt: Vector3 = deck_pos + b_basis * Vector3(_m(6.4 * sx), _m(-2.4), _m(tower_z_m + 14.5 * dz))
					_add_xform_strut_m(st_struct, pier_pt, deck_pt, 1.15)

			# 高模斜拉索（每座塔左右两侧、内外跨各 4 根扇形斜拉索）
			var cable_offsets_m: Array[float] = [14.0, 26.0, 38.0, 50.0]
			for ci in cable_offsets_m.size():
				var anchor_y_m: float = 54.0 + float(ci) * 8.0
				var reach_m: float = minf(cable_offsets_m[ci], span_m * 0.21)
				for sx in [-1.0, 1.0]:
					var top_pt: Vector3 = tower_base + b_basis * Vector3(_m(8.9 * sx), _m(anchor_y_m), 0.0)
					var in_z: float = tower_z_m - side * reach_m
					var out_z: float = clampf(tower_z_m + side * reach_m, -span_m * 0.48, span_m * 0.48)
					var deck_in_pt: Vector3 = Vector3(_m(p.x), _m(deck_top_y), _m(p.y)) + b_basis * Vector3(_m(8.9 * sx), 0.0, _m(in_z))
					var deck_out_pt: Vector3 = Vector3(_m(p.x), _m(deck_top_y), _m(p.y)) + b_basis * Vector3(_m(8.9 * sx), 0.0, _m(out_z))
					_add_xform_strut_m(st_struct, top_pt, deck_in_pt, 0.36)
					_add_xform_strut_m(st_struct, top_pt, deck_out_pt, 0.36)

			# 塔身垂直霓虹灯带
			for sx in [-1.0, 1.0]:
				var n_off: Vector3 = b_basis * Vector3(_m(9.2 * sx), _m(52.0), 0.0)
				_add_xform_box(st_neon, Transform3D(b_basis, tower_base + n_off), Vector3(_m(3.75), _m(86.0), _m(0.75)))

	var bridge_mi := MeshInstance3D.new()
	bridge_mi.name = "RiverViaductBridges"
	st_struct.generate_normals()
	st_struct.generate_tangents()
	bridge_mi.mesh = st_struct.commit()
	bridge_mi.material_override = deck_mat
	root.add_child(bridge_mi)

	var bridge_neon_mi := MeshInstance3D.new()
	bridge_neon_mi.name = "RiverBridgeNeons"
	st_neon.generate_normals()
	bridge_neon_mi.mesh = st_neon.commit()
	bridge_neon_mi.material_override = neon_mat
	bridge_neon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bridge_neon_mi)
	stats["neon_instances"] = int(stats["neon_instances"]) + 6


# ==============================================================================
# 1B. 河面飘动赛博驳船 / 巡逻艇（程序化金属纹理 + 着色器船灯 + step_boats）
# ==============================================================================

static func _build_river_boats(
	root: Node3D,
	controller: UptownRiverController,
	curve: PackedVector2Array,
	stats: Dictionary
) -> void:
	var barge_mesh: ArrayMesh = _make_cyber_barge_mesh()
	var patrol_mesh: ArrayMesh = _make_patrol_boat_mesh()
	var boat_light_mesh: ArrayMesh = _make_boat_dual_lights_mesh()

	var barge_mat: ShaderMaterial = _make_procedural_metal_material("corrugated_cargo", Color(0.72, 0.78, 0.86), 0.78, 0.42)
	var patrol_mat: ShaderMaterial = _make_procedural_metal_material("police_armor", Color(0.68, 0.76, 0.88), 0.85, 0.32)
	var light_mat: ShaderMaterial = CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 7.2, "flow", "boat_nav_lights")

	var barge_count: int = 8
	var patrol_count: int = 6

	var mm_barge := MultiMeshInstance3D.new()
	mm_barge.name = "RiverCyberBarges"
	mm_barge.multimesh = MultiMesh.new()
	mm_barge.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm_barge.multimesh.instance_count = barge_count
	mm_barge.multimesh.mesh = barge_mesh
	mm_barge.material_override = barge_mat
	root.add_child(mm_barge)

	var mm_patrol := MultiMeshInstance3D.new()
	mm_patrol.name = "RiverPatrolBoats"
	mm_patrol.multimesh = MultiMesh.new()
	mm_patrol.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm_patrol.multimesh.instance_count = patrol_count
	mm_patrol.multimesh.mesh = patrol_mesh
	mm_patrol.material_override = patrol_mat
	root.add_child(mm_patrol)

	var mm_lights := MultiMeshInstance3D.new()
	mm_lights.name = "RiverBoatShaderLights"
	mm_lights.multimesh = MultiMesh.new()
	mm_lights.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm_lights.multimesh.use_colors = false
	mm_lights.multimesh.instance_count = barge_count + patrol_count
	mm_lights.multimesh.mesh = boat_light_mesh
	mm_lights.material_override = light_mat
	mm_lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mm_lights)

	# 精选初始巡航点：确保 5 艘船初始位于前下方可视河湾（t in [0.43, 0.60], Z in [-280m, -850m]）
	var barge_t_list: Array[float] = [0.10, 0.24, 0.44, 0.50, 0.56, 0.70, 0.82, 0.92]
	var patrol_t_list: Array[float] = [0.16, 0.34, 0.47, 0.54, 0.66, 0.86]

	var boat_records: Array[Dictionary] = []
	for i in barge_count:
		var t0: float = barge_t_list[i]
		var dir: float = 1.0 if (i % 2 == 0) else -1.0
		boat_records.append({
			"kind": "barge",
			"index": i,
			"light_index": i,
			"t": t0,
			"speed_t": dir * (0.0038 + 0.0010 * float(i % 3)),
			"lane_m": (32.0 if dir > 0.0 else -32.0) + float((i % 3) - 1) * 9.0,
			"phase": float(i) * 1.37,
			"light_y_m": 6.6,
			"light_scale": Vector3(1.25, 1.0, 1.85),
		})

	for j in patrol_count:
		var t0: float = patrol_t_list[j]
		var dir: float = -1.0 if (j % 2 == 0) else 1.0
		boat_records.append({
			"kind": "patrol",
			"index": j,
			"light_index": barge_count + j,
			"t": t0,
			"speed_t": dir * (0.0075 + 0.0018 * float(j % 3)),
			"lane_m": (52.0 if dir > 0.0 else -52.0),
			"phase": float(j) * 2.11,
			"light_y_m": 4.2,
			"light_scale": Vector3(0.85, 0.85, 1.15),
		})

	controller.setup_boats(curve, mm_barge, mm_patrol, mm_lights, boat_records, _m(RIVER_Y_M), U_PER_M)
	controller.step_boats(0.0)

	stats["multimesh_nodes"] = int(stats["multimesh_nodes"]) + 3
	stats["boat_count"] = barge_count + patrol_count


# ==============================================================================
# 2. 上城区立体高楼群（4km x 3km + 4km x 8km 天际线）+ 霓虹灯带 + 盘旋楼梯
# ==============================================================================

static func _make_uptown_facade_mat(
	variant_key: String,
	emission_strength: float,
	neon_band_strength: float,
	window_lit_ratio: float,
	win_a: Color,
	win_b: Color,
	win_c: Color,
	band_col: Color
) -> ShaderMaterial:
	return CityMaterials.get_uptown_facade(
		variant_key,
		{
			"world_uv_scale": 0.048,
			"window_grid": Vector2(2.2, 1.5),
			"window_border": Vector2(0.18, 0.22),
			"window_lit_ratio": window_lit_ratio,
			"emission_strength": emission_strength,
			"neon_band_strength": neon_band_strength,
			"neon_band_spacing": 42.0,
			"neon_band_color": band_col,
			"uptown_win_color_a": win_a,
			"uptown_win_color_b": win_b,
			"uptown_win_color_c": win_c,
			"wetness": 0.62,
			"rain_streak_intensity": 0.35,
		}
	)


static func _get_light_cone_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
varying vec3 v_col;
varying float v_uv_y;
varying vec3 v_normal_v;
void vertex() {
	v_col = COLOR.rgb;
	v_uv_y = UV.y;
	v_normal_v = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float v_fade = smoothstep(0.0, 0.32, v_uv_y) * smoothstep(1.0, 0.12, v_uv_y);
	float edge_fade = pow(clamp(abs(v_normal_v.z), 0.0, 1.0), 1.35);
	float alpha = v_fade * edge_fade * 0.42;
	ALBEDO = v_col * 1.45;
	ALPHA = alpha;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


static func _build_uptown_skyline(root: Node3D, stats: Dictionary) -> void:
	var uptown_group := Node3D.new()
	uptown_group.name = "UptownSkyline"
	root.add_child(uptown_group)

	var tower_mesh_a: ArrayMesh = _make_skyscraper_archetype_a()
	var tower_mesh_b: ArrayMesh = _make_skyscraper_archetype_b()
	var tower_mesh_c: ArrayMesh = _make_skyscraper_archetype_c()

	var xforms_a: Array[Transform3D] = []
	var xforms_b: Array[Transform3D] = []
	var xforms_c: Array[Transform3D] = []

	# 动态动画灯光（严格控制在 4 个 MultiMesh 批次、总数 <= 600 实例）
	var neon_flow_xforms: Array[Transform3D] = []
	var neon_flow_cols: Array[Color] = []
	var neon_rim_xforms: Array[Transform3D] = []
	var neon_rim_cols: Array[Color] = []
	var neon_rainbow_xforms: Array[Transform3D] = []
	var neon_rainbow_cols: Array[Color] = []
	var neon_glitch_xforms: Array[Transform3D] = []
	var neon_glitch_cols: Array[Color] = []

	var stair_frame_xforms: Array[Transform3D] = []
	var stair_neon_xforms: Array[Transform3D] = []
	var stair_neon_cols: Array[Color] = []

	# 空中连廊 & 悬臂路灯 & 漂浮路灯
	var bridge_frame_xforms: Array[Transform3D] = []
	var bridge_neon_xforms: Array[Transform3D] = []
	var bridge_neon_cols: Array[Color] = []

	var canti_arm_xforms: Array[Transform3D] = []
	var canti_cone_xforms: Array[Transform3D] = []
	var canti_cone_cols: Array[Color] = []

	var float_ring_xforms: Array[Transform3D] = []
	var float_cone_xforms: Array[Transform3D] = []
	var float_cone_cols: Array[Color] = []

	var core_towers: Array[Dictionary] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = 261209

	var cyan := Color(0.12, 0.94, 1.0)
	var magenta := Color(1.0, 0.20, 0.64)
	var gold := Color(1.0, 0.76, 0.22)
	var violet := Color(0.60, 0.30, 1.0)
	var palette: Array[Color] = [cyan, magenta, gold, violet]

	# A. 上城区核心区：X in [-1960m, +1960m], Z in [-4960m, -2040m]
	var step_x: float = 205.0
	var step_z: float = 210.0
	var gx: float = -1900.0
	while gx <= 1900.0:
		var gz: float = -4920.0
		while gz <= -2060.0:
			var px_m: float = gx + rng.randf_range(-28.0, 28.0)
			var pz_m: float = gz + rng.randf_range(-28.0, 28.0)

			var dist_goal: float = Vector2(px_m - GOAL_POS_M.x, pz_m - GOAL_POS_M.z).length()
			var in_corridor: bool = absf(px_m) < 78.0 and pz_m > -3450.0
			if dist_goal < 118.0 or in_corridor:
				gz += step_z
				continue

			var dist_center: float = Vector2(px_m, pz_m - UPTOWN_CENTER_Z_M).length()
			var radial_t: float = clampf(1.0 - dist_center / 1650.0, 0.0, 1.0)
			var h_min: float = lerpf(100.0, 180.0, radial_t)
			var h_max: float = lerpf(160.0, 240.0, radial_t)
			var height_m: float = rng.randf_range(h_min, h_max)
			var footprint_m: float = rng.randf_range(46.0, 74.0)

			var rot_y: float = float(rng.randi_range(0, 3)) * (PI * 0.5)
			var total_h_m: float = height_m - ABYSS_BASE_Y_M
			var b_basis := Basis(Vector3.UP, rot_y).scaled(Vector3(_m(footprint_m), _m(total_h_m), _m(footprint_m)))
			var b_xform := Transform3D(b_basis, _mv(px_m, ABYSS_BASE_Y_M, pz_m))

			var arch_idx: int = rng.randi_range(0, 2)
			match arch_idx:
				0:
					xforms_a.append(b_xform)
				1:
					xforms_b.append(b_xform)
				_:
					xforms_c.append(b_xform)

			core_towers.append({
				"x": px_m,
				"z": pz_m,
				"h": height_m,
				"f": footprint_m,
			})

			var col_a: Color = palette[rng.randi_range(0, palette.size() - 1)]
			var col_b: Color = palette[rng.randi_range(0, palette.size() - 1)]
			var half_f: float = footprint_m * 0.48
			var rot_b := Basis(Vector3.UP, rot_y)

			# 1. 细锐中空楼顶描边霓虹（绝不使用整块面状发光顶盖）
			if neon_rim_xforms.size() < 78 and (absf(px_m) < 1200.0 or rng.randf() < 0.45):
				var rim_xform := Transform3D(
					rot_b.scaled(Vector3(_m(footprint_m * 0.66), _m(0.85), _m(footprint_m * 0.66))),
					_mv(px_m, height_m + 0.4, pz_m)
				)
				neon_rim_xforms.append(rim_xform)
				neon_rim_cols.append(col_a)

			# 2. 垂直流动光柱（仅在近中景与航道区密集布置以控制总数）
			if neon_flow_xforms.size() < 86 and absf(px_m) < 1100.0:
				var corner_s: float = 1.0 if (rng.randi() % 2 == 0) else -1.0
				var local_off := Vector3(_m(half_f * corner_s), _m(height_m * 0.48), _m(half_f * corner_s))
				neon_flow_xforms.append(Transform3D(
					rot_b.scaled(Vector3(_m(0.95), _m(height_m * 0.82), _m(0.95))),
					_mv(px_m, 0.0, pz_m) + rot_b * local_off
				))
				neon_flow_cols.append(col_a)

			# 3. 楼腰环形跑马灯带（中空细框，rainbow 动态渐变）
			if neon_rainbow_xforms.size() < 62 and absf(px_m) < 1050.0:
				var belt_y: float = height_m * rng.randf_range(0.42, 0.72)
				neon_rainbow_xforms.append(Transform3D(
					rot_b.scaled(Vector3(_m(footprint_m * 0.87), _m(1.35), _m(footprint_m * 0.87))),
					_mv(px_m, belt_y, pz_m)
				))
				neon_rainbow_cols.append(col_b)

			# 4. 侧面多层扫描光流灯带 & 侧挂竖幅灯箱（glitch 动画模式）
			if neon_glitch_xforms.size() < 62 and absf(px_m) < 950.0:
				var side_dir: Vector3 = rot_b * Vector3(_m(half_f + 0.6), 0.0, 0.0)
				var scan_y: float = height_m * rng.randf_range(0.28, 0.78)
				neon_glitch_xforms.append(Transform3D(
					rot_b.scaled(Vector3(_m(0.7), _m(1.1), _m(footprint_m * 0.62))),
					_mv(px_m, scan_y, pz_m) + side_dir
				))
				neon_glitch_cols.append(col_b)

			# 5. 主航道两侧高楼外挂盘旋楼梯（最多 30 组）
			if stair_frame_xforms.size() < 30 and absf(px_m) < 680.0 and pz_m > -4200.0 and rng.randf() < 0.45:
				var stair_h_m: float = minf(height_m * 0.65, 130.0)
				var stair_pos := _mv(px_m, 10.0, pz_m) + rot_b * Vector3(_m(footprint_m * 0.52), 0.0, 0.0)
				var stair_xform := Transform3D(
					rot_b.scaled(Vector3(_m(14.0), _m(stair_h_m), _m(14.0))),
					stair_pos
				)
				stair_frame_xforms.append(stair_xform)
				stair_neon_xforms.append(stair_xform)
				stair_neon_cols.append(col_b)

			# 6. 楼侧伸出悬臂路灯（6m ~ 9m 悬臂 + 向下柔光锥）
			if canti_arm_xforms.size() < 46 and absf(px_m) < 880.0 and pz_m > -4400.0:
				var face_sign: float = -1.0 if px_m > 0.0 else 1.0
				var yaw_face: float = 0.0 if face_sign > 0.0 else PI
				var arm_reach_m: float = rng.randf_range(6.5, 9.0)
				var lamp_y_m: float = rng.randf_range(42.0, minf(height_m - 22.0, 145.0))
				var wall_x_m: float = px_m + face_sign * (footprint_m * 0.48)
				var arm_basis := Basis(Vector3.UP, yaw_face).scaled(Vector3(_m(arm_reach_m), _m(1.0), _m(1.0)))
				var arm_pos := _mv(wall_x_m, lamp_y_m, pz_m)
				canti_arm_xforms.append(Transform3D(arm_basis, arm_pos))

				var tip_pos := _mv(wall_x_m + face_sign * (arm_reach_m - 0.8), lamp_y_m - 0.5, pz_m)
				var cone_xf := Transform3D(Basis.IDENTITY.scaled(Vector3(_m(10.0), _m(22.0), _m(10.0))), tip_pos)
				canti_cone_xforms.append(cone_xf)
				canti_cone_cols.append(col_a)

			gz += step_z
		gx += step_x

	# B. 上城区高楼间高可视度空中连廊（目标 102 座，优先密集覆盖核心主航道视野区）
	var core_corridor_towers: Array[Dictionary] = []
	var mid_uptown_towers: Array[Dictionary] = []
	for t_item in core_towers:
		var tx: float = float(t_item["x"])
		var tz: float = float(t_item["z"])
		if absf(tx) <= 360.0 and tz >= -3350.0 and tz <= -2060.0:
			core_corridor_towers.append(t_item)
		if absf(tx) <= 950.0:
			mid_uptown_towers.append(t_item)

	var bridge_colors: Array[Color] = [cyan, magenta, gold]
	var target_bridges: int = 102

	# Pass 1: 主航道核心视野区（X in [-260m, +260m], Z in [-2100m, -3200m], Y in [45m, 140m]）
	# 包含跨航道双层/三层发光连廊与同侧相邻楼层叠连廊
	var n_corr: int = core_corridor_towers.size()
	for i in n_corr:
		if bridge_frame_xforms.size() >= 68:
			break
		var ta: Dictionary = core_corridor_towers[i]
		for j in range(i + 1, n_corr):
			if bridge_frame_xforms.size() >= 68:
				break
			var tb: Dictionary = core_corridor_towers[j]
			var dx: float = float(tb["x"]) - float(ta["x"])
			var dz: float = float(tb["z"]) - float(ta["z"])
			var dist_m: float = sqrt(dx * dx + dz * dz)
			var crosses_corridor: bool = (float(ta["x"]) * float(tb["x"]) < 0.0)
			if crosses_corridor:
				if dist_m < 140.0 or dist_m > 420.0 or absf(dz) > 170.0:
					continue
			else:
				if dist_m < 110.0 or dist_m > 280.0:
					continue
			var mid_x: float = (float(ta["x"]) + float(tb["x"])) * 0.5
			var mid_z: float = (float(ta["z"]) + float(tb["z"])) * 0.5
			if absf(mid_x) > 280.0 or mid_z < -3240.0 or mid_z > -2080.0:
				continue
			if Vector2(mid_x - GOAL_POS_M.x, mid_z - GOAL_POS_M.z).length() < 95.0:
				continue
			var max_common_h: float = minf(float(ta["h"]), float(tb["h"])) - 14.0
			if max_common_h < 56.0:
				continue
			var levels: int = 2 if (crosses_corridor and max_common_h > 105.0) else 1
			var yaw_b: float = atan2(dx, dz)
			var span_m: float = maxf(dist_m - (float(ta["f"]) + float(tb["f"])) * 0.34, 48.0)
			for lv in levels:
				if bridge_frame_xforms.size() >= 68:
					break
				var y_lo: float = 48.0 if lv == 0 else 96.0
				var y_hi: float = minf(max_common_h, 88.0 if lv == 0 else 138.0)
				if y_hi < y_lo + 4.0:
					continue
				var bridge_y: float = rng.randf_range(y_lo, y_hi)
				var br_basis := Basis(Vector3.UP, yaw_b).scaled(Vector3(_m(6.8), _m(4.6), _m(span_m)))
				var br_pos := _mv(mid_x, bridge_y, mid_z)
				bridge_frame_xforms.append(Transform3D(br_basis, br_pos))
				bridge_neon_xforms.append(Transform3D(br_basis, br_pos))
				bridge_neon_cols.append(bridge_colors[bridge_neon_xforms.size() % bridge_colors.size()])

	# Pass 2: 上城区中景环带补充连廊至 target_bridges (102 座)
	var n_mid: int = mid_uptown_towers.size()
	for i in n_mid:
		if bridge_frame_xforms.size() >= target_bridges:
			break
		var ta: Dictionary = mid_uptown_towers[i]
		if absf(float(ta["x"])) < 260.0 and float(ta["z"]) > -3250.0:
			continue
		for j in range(i + 1, n_mid):
			if bridge_frame_xforms.size() >= target_bridges:
				break
			var tb: Dictionary = mid_uptown_towers[j]
			var dx: float = float(tb["x"]) - float(ta["x"])
			var dz: float = float(tb["z"]) - float(ta["z"])
			var dist_m: float = sqrt(dx * dx + dz * dz)
			if dist_m < 115.0 or dist_m > 265.0:
				continue
			var mid_x: float = (float(ta["x"]) + float(tb["x"])) * 0.5
			var mid_z: float = (float(ta["z"]) + float(tb["z"])) * 0.5
			if Vector2(mid_x - GOAL_POS_M.x, mid_z - GOAL_POS_M.z).length() < 95.0:
				continue
			var max_common_h: float = minf(float(ta["h"]), float(tb["h"])) - 16.0
			if max_common_h < 54.0:
				continue
			var bridge_y: float = clampf(rng.randf_range(46.0, minf(max_common_h, 152.0)), 45.0, 155.0)
			var yaw_b: float = atan2(dx, dz)
			var span_m: float = maxf(dist_m - (float(ta["f"]) + float(tb["f"])) * 0.36, 44.0)
			var br_basis := Basis(Vector3.UP, yaw_b).scaled(Vector3(_m(6.4), _m(4.4), _m(span_m)))
			var br_pos := _mv(mid_x, bridge_y, mid_z)
			bridge_frame_xforms.append(Transform3D(br_basis, br_pos))
			bridge_neon_xforms.append(Transform3D(br_basis, br_pos))
			bridge_neon_cols.append(bridge_colors[bridge_neon_xforms.size() % bridge_colors.size()])

	# C. 主车流航道两侧与楼间空域布置“空中漂浮路灯”
	for k in 42:
		var side_s: float = -1.0 if (k % 2 == 0) else 1.0
		var fz_m: float = -2050.0 - float(k) * 32.0
		var fx_m: float = side_s * rng.randf_range(58.0, 155.0)
		if k > 32:
			fx_m = side_s * rng.randf_range(190.0, 420.0)
			fz_m = -2250.0 - float(k - 32) * 110.0
		var fy_m: float = rng.randf_range(58.0, 155.0)
		var f_pos := _mv(fx_m, fy_m, fz_m)
		float_ring_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(_m(5.6), _m(2.4), _m(5.6))), f_pos))
		float_cone_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(_m(11.0), _m(24.0), _m(11.0))), f_pos - Vector3(0.0, _m(0.8), 0.0)))
		float_cone_cols.append(cyan if (k % 3 != 0) else gold)

	# D. 4km x 8km 城市天际线外围边界（四象限合批 + visibility_range_end = 2400m*U）
	var perim_north: Array[Transform3D] = []
	var perim_south: Array[Transform3D] = []
	var perim_west: Array[Transform3D] = []
	var perim_east: Array[Transform3D] = []
	for ix in range(-1900, 1950, 280):
		var h_n: float = rng.randf_range(95.0, 165.0) - ABYSS_BASE_Y_M
		var f_n: float = rng.randf_range(52.0, 82.0)
		perim_north.append(Transform3D(
			Basis(Vector3.UP, float(rng.randi_range(0, 3)) * PI * 0.5).scaled(Vector3(_m(f_n), _m(h_n), _m(f_n))),
			_mv(float(ix), ABYSS_BASE_Y_M, -5350.0 + rng.randf_range(-160.0, 140.0))
		))
		if absf(float(ix)) > 260.0:
			var h_s: float = rng.randf_range(95.0, 165.0) - ABYSS_BASE_Y_M
			var f_s: float = rng.randf_range(52.0, 82.0)
			perim_south.append(Transform3D(
				Basis(Vector3.UP, float(rng.randi_range(0, 3)) * PI * 0.5).scaled(Vector3(_m(f_s), _m(h_s), _m(f_s))),
				_mv(float(ix), ABYSS_BASE_Y_M, 1950.0 + rng.randf_range(-220.0, 240.0))
			))
	for iz in range(-1000, 1900, 320):
		var h_w: float = rng.randf_range(95.0, 165.0) - ABYSS_BASE_Y_M
		var f_w: float = rng.randf_range(52.0, 82.0)
		perim_west.append(Transform3D(
			Basis(Vector3.UP, float(rng.randi_range(0, 3)) * PI * 0.5).scaled(Vector3(_m(f_w), _m(h_w), _m(f_w))),
			_mv(-1840.0 + rng.randf_range(-120.0, 120.0), ABYSS_BASE_Y_M, float(iz))
		))
		var h_e: float = rng.randf_range(95.0, 165.0) - ABYSS_BASE_Y_M
		var f_e: float = rng.randf_range(52.0, 82.0)
		perim_east.append(Transform3D(
			Basis(Vector3.UP, float(rng.randi_range(0, 3)) * PI * 0.5).scaled(Vector3(_m(f_e), _m(h_e), _m(f_e))),
			_mv(1840.0 + rng.randf_range(-120.0, 120.0), ABYSS_BASE_Y_M, float(iz))
		))

	# 提交所有 MultiMesh 合批节点
	var mat_a := _make_uptown_facade_mat("uptown_a", 1.55, 1.35, 0.50, Color(0.18, 0.86, 1.0), Color(0.84, 0.24, 0.94), Color(1.0, 0.72, 0.30), Color(0.14, 0.90, 1.0))
	var mat_b := _make_uptown_facade_mat("uptown_b", 1.48, 1.30, 0.48, Color(0.24, 0.74, 1.0), Color(0.98, 0.22, 0.62), Color(0.64, 0.36, 1.0), Color(0.94, 0.24, 0.72))
	var mat_c := _make_uptown_facade_mat("uptown_c", 1.65, 1.40, 0.54, Color(0.16, 0.90, 0.96), Color(1.0, 0.34, 0.56), Color(1.0, 0.80, 0.36), Color(0.20, 0.94, 0.90))

	var perim_vis_u: float = _m(2400.0)
	_add_multimesh(uptown_group, "UptownTowers_A", tower_mesh_a, mat_a, xforms_a, [], 0.0, stats)
	_add_multimesh(uptown_group, "UptownTowers_B", tower_mesh_b, mat_b, xforms_b, [], 0.0, stats)
	_add_multimesh(uptown_group, "UptownTowers_C", tower_mesh_c, mat_c, xforms_c, [], 0.0, stats)
	_add_multimesh(uptown_group, "UptownPerimeter_North", tower_mesh_a, mat_a, perim_north, [], perim_vis_u, stats)
	_add_multimesh(uptown_group, "UptownPerimeter_South", tower_mesh_a, mat_a, perim_south, [], perim_vis_u, stats)
	_add_multimesh(uptown_group, "UptownPerimeter_West", tower_mesh_a, mat_a, perim_west, [], perim_vis_u, stats)
	_add_multimesh(uptown_group, "UptownPerimeter_East", tower_mesh_a, mat_a, perim_east, [], perim_vis_u, stats)

	# 4 个动态动画霓虹灯批处理
	var flow_mat := CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 4.8, "flow", "uptown_neon_flow")
	var rainbow_mat := CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 4.6, "rainbow", "uptown_neon_rainbow")
	var glitch_mat := CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 4.6, "glitch", "uptown_neon_glitch")
	var hollow_rim_mesh: ArrayMesh = _make_hollow_rim_mesh(1.0, 0.045)

	_add_multimesh(uptown_group, "UptownNeon_FlowColumns", _make_box_mesh(Vector3(1.0, 1.0, 1.0)), flow_mat, neon_flow_xforms, neon_flow_cols, _m(3600.0), stats)
	_add_multimesh(uptown_group, "UptownNeon_RooftopRims", hollow_rim_mesh, flow_mat, neon_rim_xforms, neon_rim_cols, _m(3400.0), stats)
	_add_multimesh(uptown_group, "UptownNeon_BeltRainbow", hollow_rim_mesh, rainbow_mat, neon_rainbow_xforms, neon_rainbow_cols, _m(3200.0), stats)
	_add_multimesh(uptown_group, "UptownNeon_ScanGlitch", _make_box_mesh(Vector3(1.0, 1.0, 1.0)), glitch_mat, neon_glitch_xforms, neon_glitch_cols, _m(3000.0), stats)

	# 盘旋楼梯
	_add_multimesh(uptown_group, "UptownExteriorSpiralStairs", _make_spiral_stair_frame_mesh(), CityMaterials.get_skybridge_metal("uptown_stairs"), stair_frame_xforms, [], _m(2200.0), stats)
	_add_multimesh(uptown_group, "UptownSpiralStairNeons", _make_spiral_stair_neon_mesh(), CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 4.4, "flow", "uptown_stair_neon"), stair_neon_xforms, stair_neon_cols, _m(2400.0), stats)

	# 空中连廊
	_add_multimesh(uptown_group, "UptownSkybridges_Frame", _make_skybridge_mesh(), CityMaterials.get_skybridge_metal("uptown_skybridge"), bridge_frame_xforms, [], _m(3200.0), stats)
	_add_multimesh(uptown_group, "UptownSkybridges_Neon", _make_skybridge_neon_mesh(), CityMaterials.get_neon_strip(Color(1.0, 1.0, 1.0), 5.6, "flow", "skybridge_rail_neon"), bridge_neon_xforms, bridge_neon_cols, _m(3200.0), stats)

	# 悬臂路灯与空中漂浮路灯（0 OmniLight3D，使用半透明柔光锥着色器）
	var cone_mat := _get_light_cone_material()
	var cone_mesh := _make_light_cone_mesh()
	_add_multimesh(uptown_group, "UptownCantileverLampArms", _make_cantilever_arm_mesh(), CityMaterials.get_skybridge_metal("lamp_arm"), canti_arm_xforms, [], _m(2200.0), stats)
	_add_multimesh(uptown_group, "UptownCantileverLampCones", cone_mesh, cone_mat, canti_cone_xforms, canti_cone_cols, _m(2200.0), stats)

	_add_multimesh(uptown_group, "UptownFloatingLampRings", _make_floating_lamp_mesh(), CityMaterials.get_skybridge_metal("float_lamp"), float_ring_xforms, [], _m(2600.0), stats)
	_add_multimesh(uptown_group, "UptownFloatingLampCones", cone_mesh, cone_mat, float_cone_xforms, float_cone_cols, _m(2600.0), stats)

	stats["building_instances"] = xforms_a.size() + xforms_b.size() + xforms_c.size() + perim_north.size() + perim_south.size() + perim_west.size() + perim_east.size()
	stats["neon_instances"] = int(stats["neon_instances"]) + neon_flow_xforms.size() + neon_rim_xforms.size() + neon_rainbow_xforms.size() + neon_glitch_xforms.size() + stair_neon_xforms.size() + bridge_neon_xforms.size()
	stats["stair_instances"] = stair_frame_xforms.size()
	stats["skybridge_count"] = bridge_frame_xforms.size()
	stats["cantilever_lamp_count"] = canti_arm_xforms.size()
	stats["floating_lamp_count"] = float_ring_xforms.size()


# ==============================================================================
# 3. 巨型广告灯牌群（24 座，含多座希微 Sivi 通缉令、Aethel Global、麦克斯韦之瞳）
# ==============================================================================

static func _build_billboard_cluster(
	root: Node3D,
	controller: UptownRiverController,
	stats: Dictionary
) -> void:
	var bb_group := Node3D.new()
	bb_group.name = "UptownMegaBillboards"
	root.add_child(bb_group)

	# 24 座巨型广告牌配置：[style_idx, width_m, height_m, pos_m, yaw_deg, is_near_corridor]
	# style_idx: 0=Sivi竖版通缉令, 1=Sivi横版通缉令, 2=Aethel Global, 3=麦克斯韦之瞳, 4=NeuroLuxury, 5=SkyDrive
	var specs: Array[Array] = [
		# 近主航道两侧高模 LOD 0（醒目展示希微通缉令、Aethel Global、麦克斯韦之瞳）
		[0, 18.0, 32.0, Vector3(-115.0, 96.0, -2120.0), 22.0, true],
		[1, 34.0, 17.0, Vector3(120.0, 110.0, -2180.0), -24.0, true],
		[2, 40.0, 20.0, Vector3(-135.0, 132.0, -2420.0), 18.0, true],
		[3, 34.0, 17.0, Vector3(135.0, 128.0, -2520.0), -20.0, true],
		[0, 20.0, 36.0, Vector3(125.0, 148.0, -2780.0), -18.0, true],
		[1, 36.0, 18.0, Vector3(-130.0, 152.0, -2860.0), 16.0, true],
		[2, 42.0, 21.0, Vector3(0.0, 182.0, -3380.0), 0.0, true],
		[0, 22.0, 38.0, Vector3(-140.0, 168.0, -3180.0), 14.0, true],
		[3, 36.0, 18.0, Vector3(145.0, 170.0, -3220.0), -14.0, true],
		[4, 18.0, 28.0, Vector3(-165.0, 118.0, -2280.0), 30.0, true],
		[5, 32.0, 16.0, Vector3(175.0, 115.0, -2340.0), -28.0, true],
		[0, 20.0, 34.0, Vector3(-155.0, 140.0, -2640.0), 20.0, true],
		# 河岸与外围上城区中远景简模 LOD 1（配合 visibility_range 远距剔除）
		[1, 38.0, 19.0, Vector3(-340.0, 92.0, -1920.0), 12.0, false],
		[2, 44.0, 22.0, Vector3(360.0, 98.0, -1960.0), -12.0, false],
		[3, 38.0, 19.0, Vector3(-420.0, 134.0, -2560.0), 25.0, false],
		[0, 22.0, 38.0, Vector3(440.0, 142.0, -2680.0), -25.0, false],
		[5, 36.0, 18.0, Vector3(-480.0, 150.0, -3040.0), 18.0, false],
		[1, 40.0, 20.0, Vector3(490.0, 158.0, -3120.0), -18.0, false],
		[2, 46.0, 23.0, Vector3(-360.0, 186.0, -3660.0), 10.0, false],
		[3, 40.0, 20.0, Vector3(380.0, 188.0, -3720.0), -10.0, false],
		[4, 20.0, 32.0, Vector3(-680.0, 128.0, -2350.0), 35.0, false],
		[0, 22.0, 38.0, Vector3(720.0, 132.0, -2480.0), -35.0, false],
		[1, 40.0, 20.0, Vector3(-760.0, 152.0, -3350.0), 22.0, false],
		[2, 44.0, 22.0, Vector3(780.0, 160.0, -3420.0), -22.0, false],
	]

	var bb_nodes: Array[Node3D] = []
	for i in specs.size():
		var s: Array = specs[i]
		var style_idx: int = int(s[0])
		var w_m: float = float(s[1])
		var h_m: float = float(s[2])
		var pos_m: Vector3 = s[3]
		var yaw_deg: float = float(s[4])
		var is_near: bool = bool(s[5])
		var lod_level: int = 0 if is_near else 1

		var bb: Node3D = BillboardFactory.create_billboard(style_idx, w_m, h_m, lod_level)
		bb.position = _mv(pos_m.x, pos_m.y, pos_m.z)
		bb.rotation = Vector3(0.0, deg_to_rad(yaw_deg), 0.0)
		bb.scale = Vector3.ONE * U_PER_M

		var vis_end_u: float = _m(3600.0) if is_near else _m(2800.0)
		_apply_visibility_range_recursive(bb, vis_end_u)

		bb_group.add_child(bb)
		bb_nodes.append(bb)

	controller.setup_billboards(bb_nodes, BILLBOARD_MAX_DIST_U)
	stats["billboard_count"] = bb_nodes.size()


static func _apply_visibility_range_recursive(node: Node, max_dist_u: float) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		gi.visibility_range_end = max_dist_u
		gi.visibility_range_end_margin = _m(180.0)
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child in node.get_children():
		_apply_visibility_range_recursive(child, max_dist_u)


# ==============================================================================
# 4. 体积云层（Y = 92m ~ 125m，高于 85m）
# ==============================================================================

static func _build_volumetric_clouds(root: Node3D, stats: Dictionary) -> void:
	var cloud_mat: ShaderMaterial = CityMaterials.get_volumetric_cloud(
		"uptown_deck",
		{
			"cloud_scale": 0.0042,
			"detail_scale": 0.014,
			"underglow_height_min": _m(86.0),
			"underglow_height_max": _m(132.0),
			"camera_fade_near": _m(3.5),
			"camera_fade_far": _m(18.0),
			"cloud_coverage": 0.58,
			"cloud_density": 0.72,
		}
	)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var layer_altitudes_m: Array[float] = [96.0, 114.0]
	var cloud_xforms: Array[Transform3D] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = 92125

	for alt_m in layer_altitudes_m:
		var x_m: float = -1900.0
		while x_m <= 1900.0:
			var z_m: float = -4600.0
			while z_m <= 200.0:
				var jx: float = x_m + rng.randf_range(-140.0, 140.0)
				var jz: float = z_m + rng.randf_range(-140.0, 140.0)
				var jy: float = clampf(alt_m + rng.randf_range(-1.2, 1.5), CLOUD_MIN_Y_M, CLOUD_MAX_Y_M)
				var size_m: float = rng.randf_range(640.0, 860.0)
				var rot_y: float = rng.randf_range(0.0, TAU)
				var basis_c := Basis(Vector3.RIGHT, -PI * 0.5).rotated(Vector3.UP, rot_y).scaled(Vector3(_m(size_m), 1.0, _m(size_m)))
				cloud_xforms.append(Transform3D(basis_c, _mv(jx, jy, jz)))
				z_m += 1080.0
			x_m += 1080.0

	var mm_cloud := MultiMeshInstance3D.new()
	mm_cloud.name = "VolumetricCloudDeck"
	mm_cloud.multimesh = MultiMesh.new()
	mm_cloud.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm_cloud.multimesh.instance_count = cloud_xforms.size()
	mm_cloud.multimesh.mesh = quad
	for i in cloud_xforms.size():
		mm_cloud.multimesh.set_instance_transform(i, cloud_xforms[i])
	mm_cloud.material_override = cloud_mat
	mm_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mm_cloud)

	stats["multimesh_nodes"] = int(stats["multimesh_nodes"]) + 1
	stats["cloud_layers"] = layer_altitudes_m.size()


# ==============================================================================
# 5. 中心最高楼（终点：260.0m，顶部 60m x 60m 方形平台）
# ==============================================================================

static func _build_central_skyscraper(root: Node3D, platforms: Array[Dictionary]) -> void:
	var tower := Node3D.new()
	tower.name = "CentralApexSkyscraper"
	tower.position = _mv(GOAL_POS_M.x, 0.0, GOAL_POS_M.z)
	root.add_child(tower)

	var facade_mat: ShaderMaterial = _make_uptown_facade_mat(
		"central_apex_tower",
		1.78,
		1.45,
		0.56,
		Color(0.20, 0.86, 1.0),
		Color(0.86, 0.28, 0.72),
		Color(1.0, 0.78, 0.34),
		Color(0.16, 0.92, 1.0)
	)
	var metal_mat: ShaderMaterial = CityMaterials.get_skybridge_metal("central_apex_metal")
	var concrete_mat: ShaderMaterial = CityMaterials.get_wet_concrete("central_apex_deck")
	var neon_cyan: ShaderMaterial = CityMaterials.get_neon_strip(Color(0.12, 0.94, 1.0), 5.2, "flow", "apex_neon_cyan")
	var neon_gold: ShaderMaterial = CityMaterials.get_neon_strip(Color(1.0, 0.72, 0.18), 4.8, "flow", "apex_neon_gold")

	# 1. 主体阶梯式摩天塔身（Y = -20m 到 Y = 258m）
	var st_facade := SurfaceTool.new()
	st_facade.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 下段巨型基座（深入深渊基底 -80m ~ 110m，84m x 84m）
	_add_box_m(st_facade, Vector3(0.0, 15.0, 0.0), Vector3(84.0, 190.0, 84.0))
	# 中段主塔身（110m ~ 210m，70m x 70m）
	_add_box_m(st_facade, Vector3(0.0, 160.0, 0.0), Vector3(70.0, 100.0, 70.0))
	# 上段核心塔冠（210m ~ 258m，58m x 58m）
	_add_box_m(st_facade, Vector3(0.0, 234.0, 0.0), Vector3(58.0, 48.0, 58.0))

	var facade_mi := MeshInstance3D.new()
	facade_mi.name = "TowerFacade"
	st_facade.generate_normals()
	st_facade.generate_tangents()
	facade_mi.mesh = st_facade.commit()
	facade_mi.material_override = facade_mat
	tower.add_child(facade_mi)

	# 2. 外骨骼钢结构扶壁柱与观景挑台环（高模结构细节）
	var st_metal := SurfaceTool.new()
	st_metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			# 四角巨型斜撑立柱（扎根深渊 -80m ~ 258m）
			_add_box_m(st_metal, Vector3(36.0 * sx, 89.0, 36.0 * sz), Vector3(6.5, 338.0, 6.5))
			# 顶部四角多段式航空警示塔桅（基座 + 阶梯塔身 + 避雷环，位于平台外角）
			_add_box_m(st_metal, Vector3(28.5 * sx, 260.6, 28.5 * sz), Vector3(2.8, 1.2, 2.8))
			_add_box_m(st_metal, Vector3(28.5 * sx, 263.2, 28.5 * sz), Vector3(1.6, 4.2, 1.6))
			_add_box_m(st_metal, Vector3(28.5 * sx, 266.0, 28.5 * sz), Vector3(0.8, 2.0, 0.8))
			_add_box_m(st_metal, Vector3(28.5 * sx, 265.2, 28.5 * sz), Vector3(2.2, 0.28, 2.2))

	# 观景挑台钢环（Y = 110m 与 Y = 210m）
	_add_box_m(st_metal, Vector3(0.0, 110.0, 0.0), Vector3(88.0, 4.0, 88.0))
	_add_box_m(st_metal, Vector3(0.0, 210.0, 0.0), Vector3(74.0, 4.0, 74.0))

	# 顶部 60m x 60m 平台周圈低矮防风护栏（高度 1.05m，南侧 Z=+29.5m 留出 X in [-10m, +10m] 蓝灯警车停靠入口）
	# 北侧完整护栏（Z = -29.4m, X in [-27.2, +27.2]）
	_add_windbreak_rail_x_m(st_metal, -27.2, 27.2, -29.4, 260.0)
	# 西侧 & 东侧完整护栏（X = ±29.4m, Z in [-27.2, +27.2]）
	_add_windbreak_rail_z_m(st_metal, -27.2, 27.2, -29.4, 260.0)
	_add_windbreak_rail_z_m(st_metal, -27.2, 27.2, 29.4, 260.0)
	# 南侧左右两段护栏（Z = +29.4m，中心 [-10m, +10m] 保持完全敞开供蓝灯警车停靠）
	_add_windbreak_rail_x_m(st_metal, -27.2, -10.0, 29.4, 260.0)
	_add_windbreak_rail_x_m(st_metal, 10.0, 27.2, 29.4, 260.0)
	# 入口两侧停靠引导防撞墩柱（X = ±10.2m, Z = +29.4m）
	for sx in [-1.0, 1.0]:
		_add_box_m(st_metal, Vector3(10.2 * sx, 260.65, 29.4), Vector3(0.85, 1.30, 0.85))
		_add_box_m(st_metal, Vector3(10.2 * sx, 261.35, 29.4), Vector3(1.05, 0.18, 1.05))

	# 停机坪导航雷达信标塔（位于北侧边缘 X = 0.0, Z = -26.8m，不占用停机坪核心降落区，不新增 Light3D）
	var r_x: float = 0.0
	var r_z: float = -26.8
	# 底座承台
	_add_box_m(st_metal, Vector3(r_x, 260.35, r_z), Vector3(4.2, 0.70, 3.4))
	# 四根格构钢桁架塔柱 + 多层水平环梁与 X 型斜撑
	for rx_s in [-1.0, 1.0]:
		for rz_s in [-1.0, 1.0]:
			_add_xform_strut_m(st_metal, _mv(r_x + 1.45 * rx_s, 260.7, r_z + 1.15 * rz_s), _mv(r_x + 0.65 * rx_s, 271.2, r_z + 0.55 * rz_s), 0.24)
	for tier_y in [263.4, 266.8, 270.2]:
		var frac: float = (tier_y - 260.7) / 10.5
		var hx: float = lerpf(1.45, 0.65, frac)
		var hz: float = lerpf(1.15, 0.55, frac)
		_add_box_m(st_metal, Vector3(r_x, tier_y, r_z + hz), Vector3(hx * 2.1, 0.18, 0.18))
		_add_box_m(st_metal, Vector3(r_x, tier_y, r_z - hz), Vector3(hx * 2.1, 0.18, 0.18))
		_add_box_m(st_metal, Vector3(r_x + hx, tier_y, r_z), Vector3(0.18, 0.18, hz * 2.1))
		_add_box_m(st_metal, Vector3(r_x - hx, tier_y, r_z), Vector3(0.18, 0.18, hz * 2.1))
	# 塔顶雷达设备平台 + 旋转雷达扫描臂架 + 球形雷达罩基座
	_add_box_m(st_metal, Vector3(r_x, 271.4, r_z), Vector3(2.8, 0.35, 2.4))
	_add_box_m(st_metal, Vector3(r_x, 272.2, r_z), Vector3(1.1, 1.3, 1.1))
	_add_box_m(st_metal, Vector3(r_x, 273.3, r_z), Vector3(4.6, 0.48, 0.62))
	_add_box_m(st_metal, Vector3(r_x, 274.4, r_z), Vector3(0.32, 2.4, 0.32))

	var metal_mi := MeshInstance3D.new()
	metal_mi.name = "TowerExoskeleton"
	st_metal.generate_normals()
	st_metal.generate_tangents()
	metal_mi.mesh = st_metal.commit()
	metal_mi.material_override = metal_mat
	tower.add_child(metal_mi)

	# 3. 顶部 60m x 60m 方形湿润混凝土停机坪平台（Y = 258m ~ 260.0m）
	var deck_mi := MeshInstance3D.new()
	deck_mi.name = "HelipadDeck60x60"
	deck_mi.mesh = _make_box_mesh(Vector3(_m(60.0), _m(2.0), _m(60.0)))
	deck_mi.position = Vector3(0.0, _m(259.0), 0.0)
	deck_mi.material_override = concrete_mat
	tower.add_child(deck_mi)

	# 碰撞体（确保射线与物理均匹配 60m x 60m 顶面 Y = 260.0m）
	var col_body := StaticBody3D.new()
	col_body.name = "HelipadCollision"
	var col_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(_m(60.0), _m(2.0), _m(60.0))
	col_shape.shape = box_shape
	col_shape.position = Vector3(0.0, _m(259.0), 0.0)
	col_body.add_child(col_shape)
	tower.add_child(col_body)

	# 4. 塔身垂直霓虹脊线 & 停机坪边界灯（get_neon_strip）
	var st_cyan := SurfaceTool.new()
	st_cyan.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_m(st_cyan, Vector3(39.4 * sx, 88.0, 39.4 * sz), Vector3(0.9, 336.0, 0.9))

	# 停机坪四边边界霓虹灯带（Y = 260.12m）
	_add_box_m(st_cyan, Vector3(0.0, 260.12, -29.2), Vector3(58.4, 0.24, 0.7))
	_add_box_m(st_cyan, Vector3(0.0, 260.12, 29.2), Vector3(58.4, 0.24, 0.7))
	_add_box_m(st_cyan, Vector3(-29.2, 260.12, 0.0), Vector3(0.7, 0.24, 58.4))
	_add_box_m(st_cyan, Vector3(29.2, 260.12, 0.0), Vector3(0.7, 0.24, 58.4))
	# 导航雷达扫描臂发光条 & 南侧警车停靠入口引导灯条
	_add_box_m(st_cyan, Vector3(0.0, 273.3, -26.42), Vector3(4.2, 0.22, 0.16))
	for sx in [-1.0, 1.0]:
		_add_box_m(st_cyan, Vector3(10.2 * sx, 261.25, 29.4), Vector3(0.95, 0.14, 0.95))

	var cyan_mi := MeshInstance3D.new()
	cyan_mi.name = "TowerAndPadNeonCyan"
	st_cyan.generate_normals()
	cyan_mi.mesh = st_cyan.commit()
	cyan_mi.material_override = neon_cyan
	cyan_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tower.add_child(cyan_mi)

	# 停机坪中心“H”字形降落标识与四角警示灯（金色霓虹）
	var st_gold := SurfaceTool.new()
	st_gold.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_m(st_gold, Vector3(-6.5, 260.10, 0.0), Vector3(1.6, 0.20, 18.0))
	_add_box_m(st_gold, Vector3(6.5, 260.10, 0.0), Vector3(1.6, 0.20, 18.0))
	_add_box_m(st_gold, Vector3(0.0, 260.10, 0.0), Vector3(11.4, 0.20, 1.8))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_m(st_gold, Vector3(28.5 * sx, 267.4, 28.5 * sz), Vector3(2.2, 1.4, 2.2))
	# 雷达信标塔顶航空警示信标（仅几何发光材质，不新增 Light3D）
	_add_box_m(st_gold, Vector3(0.0, 275.8, -26.8), Vector3(0.75, 0.65, 0.75))

	var gold_mi := MeshInstance3D.new()
	gold_mi.name = "HelipadMarkingsGold"
	st_gold.generate_normals()
	gold_mi.mesh = st_gold.commit()
	gold_mi.material_override = neon_gold
	gold_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tower.add_child(gold_mi)

	# 注册可站立终点平台（世界坐标 u）
	platforms.append({
		"c": _mv(GOAL_POS_M.x, GOAL_POS_M.y, GOAL_POS_M.z),
		"hx": _m(GOAL_HALF_SIZE_M),
		"hz": _m(GOAL_HALF_SIZE_M),
		"h": _m(GOAL_POS_M.y),
		"name": "central_apex_helipad",
	})


# ==============================================================================
# 程序化高模网格与材质辅助函数
# ==============================================================================

static func _make_procedural_metal_material(
	tex_kind: String,
	tint: Color,
	metallic: float,
	roughness: float
) -> ShaderMaterial:
	var tex_set: Dictionary = VehicleTextures.get_texture_set(tex_kind)
	var sh: Shader = load("res://content/levels/rooftop_parkour/gfx/vehicle_body.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", tex_set["albedo"] as Texture2D)
	mat.set_shader_parameter("normal_tex", tex_set["normal"] as Texture2D)
	mat.set_shader_parameter("roughness_tex", tex_set["roughness"] as Texture2D)
	mat.set_shader_parameter("tint_color", tint)
	mat.set_shader_parameter("uv_scale", Vector2(2.0, 2.0))
	mat.set_shader_parameter("metallic_val", metallic)
	mat.set_shader_parameter("roughness_val", roughness)
	mat.set_shader_parameter("normal_depth", 1.15)
	mat.set_shader_parameter("wetness", 0.65)
	return mat


static func _make_cyber_barge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 主船体（44m x 5.2m x 12m）
	_add_box_m(st, Vector3(0.0, 2.2, 0.0), Vector3(12.0, 4.4, 42.0))
	# 楔形船首破浪艏
	_add_box_m(st, Vector3(0.0, 2.4, -23.0), Vector3(8.5, 3.8, 6.0))
	_add_box_m(st, Vector3(0.0, 2.6, -26.5), Vector3(4.6, 3.0, 4.0))
	# 甲板集装箱堆叠
	_add_box_m(st, Vector3(-2.6, 5.8, -5.0), Vector3(4.2, 3.2, 12.0))
	_add_box_m(st, Vector3(2.6, 5.8, -4.0), Vector3(4.2, 3.2, 12.0))
	_add_box_m(st, Vector3(0.0, 5.8, 9.0), Vector3(9.4, 3.2, 10.0))
	# 舰桥上层建筑
	_add_box_m(st, Vector3(0.0, 7.6, 17.0), Vector3(8.0, 6.4, 6.0))
	_add_box_m(st, Vector3(0.0, 11.8, 17.5), Vector3(1.2, 3.2, 1.2))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_patrol_boat_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 流畅双体巡逻艇船身（20m）
	_add_box_m(st, Vector3(-2.4, 1.4, 0.0), Vector3(1.8, 2.6, 19.0))
	_add_box_m(st, Vector3(2.4, 1.4, 0.0), Vector3(1.8, 2.6, 19.0))
	_add_box_m(st, Vector3(0.0, 2.2, 1.0), Vector3(6.2, 1.6, 15.0))
	# 尖锐舰首与流线驾驶舱
	_add_box_m(st, Vector3(0.0, 1.8, -9.5), Vector3(4.2, 1.8, 5.0))
	_add_box_m(st, Vector3(0.0, 3.6, 0.5), Vector3(4.0, 2.0, 7.0))
	# 雷达桅杆
	_add_box_m(st, Vector3(0.0, 5.4, 2.2), Vector3(0.7, 2.2, 0.7))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_buttress_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_m(st, Vector3(0.0, 4.5, 0.0), Vector3(3.2, 9.0, 3.6))
	_add_box_m(st, Vector3(0.8, 7.2, 0.0), Vector3(4.4, 4.5, 2.4))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_beacon_pole_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_m(st, Vector3(0.0, 0.6, 0.0), Vector3(2.4, 1.2, 2.4))
	_add_box_m(st, Vector3(0.0, 4.4, 0.0), Vector3(0.75, 7.6, 0.75))
	_add_box_m(st, Vector3(0.0, 9.5, 0.0), Vector3(1.6, 0.6, 1.6))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_skyscraper_archetype_a() -> ArrayMesh:
	# 单位化高模摩天楼（基底 Y=0..1, XZ in [-0.5, 0.5]）：阶梯退台 + 顶部塔冠 + 避雷针
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(0.0, 0.16, 0.0), Vector3(1.0, 0.32, 1.0))
	_add_box_unit(st, Vector3(0.0, 0.54, 0.0), Vector3(0.84, 0.44, 0.84))
	_add_box_unit(st, Vector3(0.0, 0.86, 0.0), Vector3(0.66, 0.22, 0.66))
	_add_box_unit(st, Vector3(0.0, 0.99, 0.0), Vector3(0.18, 0.06, 0.18))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_skyscraper_archetype_b() -> ArrayMesh:
	# 双翼结构肋板摩天楼
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(0.0, 0.44, 0.0), Vector3(0.82, 0.88, 0.82))
	_add_box_unit(st, Vector3(-0.44, 0.38, 0.0), Vector3(0.14, 0.76, 0.56))
	_add_box_unit(st, Vector3(0.44, 0.38, 0.0), Vector3(0.14, 0.76, 0.56))
	_add_box_unit(st, Vector3(0.0, 0.93, 0.0), Vector3(0.54, 0.14, 0.54))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_skyscraper_archetype_c() -> ArrayMesh:
	# 悬挑错位赛博巨构大厦
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(0.0, 0.24, 0.0), Vector3(0.96, 0.48, 0.88))
	_add_box_unit(st, Vector3(0.08, 0.62, -0.05), Vector3(0.86, 0.32, 0.86))
	_add_box_unit(st, Vector3(-0.06, 0.88, 0.04), Vector3(0.68, 0.22, 0.68))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_spiral_stair_frame_mesh() -> ArrayMesh:
	# 单位化盘旋外挂楼梯框架（Y=0..1, 半径 ~0.5）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 中心支撑柱
	_add_box_unit(st, Vector3(0.0, 0.5, 0.0), Vector3(0.22, 1.0, 0.22))
	var steps: int = 24
	for i in steps:
		var t: float = float(i) / float(steps)
		var ang: float = t * TAU * 3.0
		var pos := Vector3(cos(ang) * 0.36, t + 0.02, sin(ang) * 0.36)
		var rot := Basis(Vector3.UP, -ang)
		_add_xform_box(st, Transform3D(rot, pos), Vector3(0.46, 0.022, 0.16))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_spiral_stair_neon_mesh() -> ArrayMesh:
	# 盘旋楼梯外侧护栏霓虹灯带
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps: int = 24
	for i in steps:
		var t: float = float(i) / float(steps)
		var ang: float = t * TAU * 3.0
		var pos := Vector3(cos(ang) * 0.56, t + 0.035, sin(ang) * 0.56)
		var rot := Basis(Vector3.UP, -ang)
		_add_xform_box(st, Transform3D(rot, pos), Vector3(0.06, 0.035, 0.22))
	st.generate_normals()
	return st.commit()


static func _make_box_mesh(size_u: Vector3) -> ArrayMesh:
	var bm := BoxMesh.new()
	bm.size = size_u
	var st := SurfaceTool.new()
	st.create_from(bm, 0)
	return st.commit()


static func _add_multimesh(
	parent: Node3D,
	node_name: String,
	mesh: Mesh,
	mat: Material,
	xforms: Array[Transform3D],
	colors: Array[Color],
	vis_range_end_u: float,
	stats: Dictionary
) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.instance_count = xforms.size()
	mm.mesh = mesh
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors and i < colors.size():
			mm.set_instance_color(i, colors[i])
	mmi.multimesh = mm
	mmi.material_override = mat
	if vis_range_end_u > 0.1:
		mmi.visibility_range_end = vis_range_end_u
		mmi.visibility_range_end_margin = _m(160.0)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	parent.add_child(mmi)
	stats["multimesh_nodes"] = int(stats["multimesh_nodes"]) + 1
	return mmi


static func _add_quad_up(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(p0)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(p1)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(p2)

	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(p0)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(p2)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(p3)


static func _add_quad_auto(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, flip: bool) -> void:
	if flip:
		_add_quad_up(st, p0, p3, p2, p1)
	else:
		_add_quad_up(st, p0, p1, p2, p3)


static func _add_xform_strut_m(st: SurfaceTool, a_u: Vector3, b_u: Vector3, thickness_m: float) -> void:
	var diff: Vector3 = b_u - a_u
	var length: float = diff.length()
	if length < 0.001:
		return
	var dir: Vector3 = diff / length
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var y_axis: Vector3 = dir.cross(x_axis).normalized()
	var t_u: float = _m(thickness_m)
	_add_xform_box(st, Transform3D(Basis(x_axis, y_axis, dir), (a_u + b_u) * 0.5), Vector3(t_u, t_u, length))


static func _add_windbreak_rail_x_m(st: SurfaceTool, x0_m: float, x1_m: float, z_m: float, y_base_m: float) -> void:
	var span: float = absf(x1_m - x0_m)
	var cx: float = (x0_m + x1_m) * 0.5
	# 底部挡风踢脚板 + 中横梁 + 顶部斜角防风扶手
	_add_box_m(st, Vector3(cx, y_base_m + 0.16, z_m), Vector3(span, 0.32, 0.22))
	_add_box_m(st, Vector3(cx, y_base_m + 0.62, z_m), Vector3(span, 0.10, 0.12))
	_add_box_m(st, Vector3(cx, y_base_m + 1.02, z_m), Vector3(span, 0.12, 0.22))
	var posts: int = maxi(2, int(round(span / 4.2)))
	for i in range(posts + 1):
		var px: float = lerpf(x0_m, x1_m, float(i) / float(posts))
		_add_box_m(st, Vector3(px, y_base_m + 0.54, z_m), Vector3(0.20, 1.08, 0.24))


static func _add_windbreak_rail_z_m(st: SurfaceTool, z0_m: float, z1_m: float, x_m: float, y_base_m: float) -> void:
	var span: float = absf(z1_m - z0_m)
	var cz: float = (z0_m + z1_m) * 0.5
	_add_box_m(st, Vector3(x_m, y_base_m + 0.16, cz), Vector3(0.22, 0.32, span))
	_add_box_m(st, Vector3(x_m, y_base_m + 0.62, cz), Vector3(0.12, 0.10, span))
	_add_box_m(st, Vector3(x_m, y_base_m + 1.02, cz), Vector3(0.22, 0.12, span))
	var posts: int = maxi(2, int(round(span / 4.2)))
	for i in range(posts + 1):
		var pz: float = lerpf(z0_m, z1_m, float(i) / float(posts))
		_add_box_m(st, Vector3(x_m, y_base_m + 0.54, pz), Vector3(0.24, 1.08, 0.20))


static func _add_box_m(st: SurfaceTool, center_m: Vector3, size_m: Vector3) -> void:
	_add_xform_box(st, Transform3D(Basis.IDENTITY, center_m * U_PER_M), size_m * U_PER_M)


static func _add_box_unit(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	_add_xform_box(st, Transform3D(Basis.IDENTITY, center), size)


static func _add_xform_box(st: SurfaceTool, xf: Transform3D, size: Vector3) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var corners: Array[Vector3] = [
		xf * Vector3(-hx, -hy, -hz),
		xf * Vector3(hx, -hy, -hz),
		xf * Vector3(hx, hy, -hz),
		xf * Vector3(-hx, hy, -hz),
		xf * Vector3(-hx, -hy, hz),
		xf * Vector3(hx, -hy, hz),
		xf * Vector3(hx, hy, hz),
		xf * Vector3(-hx, hy, hz),
	]
	var faces: Array[Array] = [
		[3, 2, 1, 0], # -Z
		[4, 5, 6, 7], # +Z
		[0, 4, 7, 3], # -X
		[1, 2, 6, 5], # +X
		[3, 7, 6, 2], # +Y
		[0, 1, 5, 4], # -Y
	]
	for f in faces:
		_add_quad_up(st, corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]])


# ==============================================================================
# 运行时控制器：船只巡航更新（step_boats）与距离剔除（update_lod）
# ==============================================================================

class UptownRiverController extends Node3D:
	var _curve: PackedVector2Array = PackedVector2Array()
	var _mm_barge: MultiMeshInstance3D = null
	var _mm_patrol: MultiMeshInstance3D = null
	var _mm_lights: MultiMeshInstance3D = null
	var _boats: Array[Dictionary] = []
	var _y_water_u: float = 0.0
	var _u_per_m: float = 1.82815356
	var _elapsed: float = 0.0

	var _billboards: Array[Node3D] = []
	var _bb_max_dist_u: float = 7600.0

	func setup_boats(
		curve: PackedVector2Array,
		mm_barge: MultiMeshInstance3D,
		mm_patrol: MultiMeshInstance3D,
		mm_lights: MultiMeshInstance3D,
		boats: Array[Dictionary],
		y_water_u: float,
		u_per_m: float
	) -> void:
		_curve = curve
		_mm_barge = mm_barge
		_mm_patrol = mm_patrol
		_mm_lights = mm_lights
		_boats = boats
		_y_water_u = y_water_u
		_u_per_m = u_per_m

	func setup_billboards(billboards: Array[Node3D], max_dist_u: float) -> void:
		_billboards = billboards
		_bb_max_dist_u = max_dist_u

	func step_boats(dt: float) -> void:
		if _curve.size() < 2 or _boats.is_empty():
			return
		_elapsed += maxf(dt, 0.0)
		var max_seg: int = _curve.size() - 1

		for b in _boats:
			var t: float = float(b["t"]) + float(b["speed_t"]) * dt
			if t > 0.98:
				t = 0.02 + fmod(t - 0.98, 0.96)
			elif t < 0.02:
				t = 0.98 - fmod(0.02 - t, 0.96)
			b["t"] = t

			var f_idx: float = t * float(max_seg)
			var i0: int = clampi(int(floor(f_idx)), 0, max_seg - 1)
			var frac: float = f_idx - float(i0)
			var p0: Vector2 = _curve[i0]
			var p1: Vector2 = _curve[i0 + 1]
			var pos_m: Vector2 = p0.lerp(p1, frac)
			var tan2: Vector2 = (p1 - p0).normalized()
			if float(b["speed_t"]) < 0.0:
				tan2 = -tan2
			var norm2: Vector2 = Vector2(-tan2.y, tan2.x)
			var final_m: Vector2 = pos_m + norm2 * float(b["lane_m"])

			var phase: float = float(b["phase"])
			var bob_u: float = sin(_elapsed * 1.45 + phase) * 0.22 * _u_per_m
			var roll: float = sin(_elapsed * 1.15 + phase * 1.3) * 0.028
			var pitch: float = cos(_elapsed * 0.95 + phase) * 0.015

			# 船头朝向 -Z（匹配 vehicle_factory 约定）
			var yaw: float = atan2(-tan2.x, -tan2.y)
			var basis_b := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, roll) * Basis(Vector3.RIGHT, pitch)
			var world_pos := Vector3(final_m.x * _u_per_m, _y_water_u + bob_u, final_m.y * _u_per_m)
			var xf := Transform3D(basis_b, world_pos)

			var idx: int = int(b["index"])
			if String(b["kind"]) == "barge" and _mm_barge != null:
				_mm_barge.multimesh.set_instance_transform(idx, xf)
			elif _mm_patrol != null:
				_mm_patrol.multimesh.set_instance_transform(idx, xf)

			if _mm_lights != null:
				var l_scale: Vector3 = b["light_scale"]
				var l_off: Vector3 = basis_b * Vector3(0.0, float(b["light_y_m"]) * _u_per_m, 0.0)
				var l_xf := Transform3D(basis_b.scaled(l_scale), world_pos + l_off)
				_mm_lights.multimesh.set_instance_transform(int(b["light_index"]), l_xf)

	func update_lod(player_pos: Vector3) -> void:
		if _billboards.is_empty():
			return
		var max_dist_sq: float = _bb_max_dist_u * _bb_max_dist_u
		for bb in _billboards:
			if not is_instance_valid(bb):
				continue
			var d_sq: float = bb.position.distance_squared_to(player_pos)
			bb.visible = d_sq <= max_dist_sq


static func _make_hollow_rim_mesh(size_xz: float, rim_t: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = size_xz * 0.5
	var t: float = rim_t
	_add_box_unit(st, Vector3(0.0, 0.0, -h + t * 0.5), Vector3(size_xz, 1.0, t))
	_add_box_unit(st, Vector3(0.0, 0.0, h - t * 0.5), Vector3(size_xz, 1.0, t))
	_add_box_unit(st, Vector3(-h + t * 0.5, 0.0, 0.0), Vector3(t, 1.0, size_xz - 2.0 * t))
	_add_box_unit(st, Vector3(h - t * 0.5, 0.0, 0.0), Vector3(t, 1.0, size_xz - 2.0 * t))
	st.generate_normals()
	return st.commit()


static func _make_skybridge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 桁架桥底板与顶梁 + 两侧结构肋
	_add_box_unit(st, Vector3(0.0, -0.35, 0.0), Vector3(1.0, 0.25, 1.0))
	_add_box_unit(st, Vector3(0.0, 0.42, 0.0), Vector3(0.92, 0.16, 1.0))
	_add_box_unit(st, Vector3(-0.46, 0.04, 0.0), Vector3(0.10, 0.72, 1.0))
	_add_box_unit(st, Vector3(0.46, 0.04, 0.0), Vector3(0.10, 0.72, 1.0))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_cantilever_arm_mesh() -> ArrayMesh:
	# 沿着 +X 伸出的悬臂路灯支架（长度 1.0 单位）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(0.08, 0.0, 0.0), Vector3(0.16, 1.8, 0.9))
	_add_box_unit(st, Vector3(0.52, 0.35, 0.0), Vector3(0.92, 0.35, 0.45))
	_add_box_unit(st, Vector3(0.92, 0.05, 0.0), Vector3(0.28, 0.45, 0.85))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_floating_lamp_mesh() -> ArrayMesh:
	# 反重力悬浮路灯环与中心信标舱
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(0.0, 0.35, 0.0), Vector3(0.42, 0.70, 0.42))
	_add_box_unit(st, Vector3(0.0, 0.0, -0.45), Vector3(1.0, 0.22, 0.16))
	_add_box_unit(st, Vector3(0.0, 0.0, 0.45), Vector3(1.0, 0.22, 0.16))
	_add_box_unit(st, Vector3(-0.45, 0.0, 0.0), Vector3(0.16, 0.22, 0.74))
	_add_box_unit(st, Vector3(0.45, 0.0, 0.0), Vector3(0.16, 0.22, 0.74))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _make_light_cone_mesh() -> ArrayMesh:
	# 向下照射的八角截头锥体光柱（顶 Y=0 窄，底 Y=-1 宽）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 8
	var r_top: float = 0.12
	var r_bot: float = 0.50
	for i in segs:
		var a0: float = float(i) / float(segs) * TAU
		var a1: float = float(i + 1) / float(segs) * TAU
		var t0 := Vector3(cos(a0) * r_top, 0.0, sin(a0) * r_top)
		var t1 := Vector3(cos(a1) * r_top, 0.0, sin(a1) * r_top)
		var b0 := Vector3(cos(a0) * r_bot, -1.0, sin(a0) * r_bot)
		var b1 := Vector3(cos(a1) * r_bot, -1.0, sin(a1) * r_bot)
		st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(t0)
		st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(t1)
		st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b1)
		st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(t0)
		st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b1)
		st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b0)
	st.generate_normals()
	return st.commit()


static func _make_skybridge_neon_mesh() -> ArrayMesh:
	# 合并左右双侧流动霓虹护栏灯条 + 桥底导引灯条（单实例渲染三道发光轮廓）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_unit(st, Vector3(-0.52, 0.16, 0.0), Vector3(0.08, 0.22, 0.98))
	_add_box_unit(st, Vector3(0.52, 0.16, 0.0), Vector3(0.08, 0.22, 0.98))
	_add_box_unit(st, Vector3(0.0, -0.50, 0.0), Vector3(0.28, 0.14, 0.96))
	st.generate_normals()
	return st.commit()


static func _make_boat_dual_lights_mesh() -> ArrayMesh:
	# 船头暖橙主航行灯 + 船尾/舰桥青蓝轮廓灯（顶点色着色，俯瞰双色清晰可辨）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var warm_orange := Color(1.0, 0.46, 0.12)
	var cool_cyan := Color(0.10, 0.94, 1.0)
	_add_colored_box_m(st, Vector3(0.0, 0.0, -6.2), Vector3(4.2, 1.35, 5.2), warm_orange)
	_add_colored_box_m(st, Vector3(-2.6, -0.2, 0.0), Vector3(0.85, 0.95, 11.5), warm_orange)
	_add_colored_box_m(st, Vector3(2.6, -0.2, 0.0), Vector3(0.85, 0.95, 11.5), cool_cyan)
	_add_colored_box_m(st, Vector3(0.0, 1.2, 6.8), Vector3(4.8, 1.45, 4.6), cool_cyan)
	st.generate_normals()
	return st.commit()


static func _add_colored_box_m(st: SurfaceTool, center_m: Vector3, size_m: Vector3, col: Color) -> void:
	var xf := Transform3D(Basis.IDENTITY, center_m * U_PER_M)
	var sz: Vector3 = size_m * U_PER_M
	var hx: float = sz.x * 0.5
	var hy: float = sz.y * 0.5
	var hz: float = sz.z * 0.5
	var corners: Array[Vector3] = [
		xf * Vector3(-hx, -hy, -hz),
		xf * Vector3(hx, -hy, -hz),
		xf * Vector3(hx, hy, -hz),
		xf * Vector3(-hx, hy, -hz),
		xf * Vector3(-hx, -hy, hz),
		xf * Vector3(hx, -hy, hz),
		xf * Vector3(hx, hy, hz),
		xf * Vector3(-hx, hy, hz),
	]
	var faces: Array[Array] = [
		[3, 2, 1, 0],
		[4, 5, 6, 7],
		[0, 4, 7, 3],
		[1, 2, 6, 5],
		[3, 7, 6, 2],
		[0, 1, 5, 4],
	]
	for f in faces:
		st.set_color(col); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(corners[f[0]])
		st.set_color(col); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(corners[f[1]])
		st.set_color(col); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(corners[f[2]])
		st.set_color(col); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(corners[f[0]])
		st.set_color(col); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(corners[f[2]])
		st.set_color(col); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(corners[f[3]])
