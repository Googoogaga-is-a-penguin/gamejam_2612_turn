extends RefCounted
## ============================================================================
## 主路线近景（A 楼起点 / B 停车坪与 S 通道 / 连廊 / C 楼顶）
##
## 全部设计坐标用米；落进 Godot 时统一乘 U = 1 / 0.547。
## build() 返回 rooftop_arena 可直接使用的 arena 字典，节点是程序生成的
## 高模几何，碰撞用解析元信息（solids / walls / cover / platforms），不建
## 物理碰撞体。近景构件按材质合并 batch，三角形预算 <= 600k。
##
## 与 level-core 的约定：
##   - B 主塔在停车坪 +X 侧（x 7.5..22.5），停车场在 x -7.5..7.5；
##   - 停车坪近端 z=1836，远端起跳边 z=1916；
##   - 连廊 8×8 @76，z 1928..1936；C 40×40 @77，z 1948..1988；
##   - A 60×60 楼体到 70，40×40 塔楼到 80，平台可站。
## ============================================================================

const KitLib := preload("res://rooftop_parkour/src/route/route_kit.gd")
const MatLib := preload("res://rooftop_parkour/src/route/route_mats.gd")

const U := 1.0 / 0.547

# A -------------------------------------------------------------------------
const A_CX := 0.0
const A_CZ := 1800.0
const A_BASE_HX := 30.0
const A_BASE_HZ := 30.0
const A_BASE_TOP := 70.0
const A_TOP_HX := 20.0
const A_TOP_HZ := 20.0
const A_ROOF := 80.0
const A_ROOF_Z0 := 1778.8    # 1.2 m rear service strip so spawn z=1780 is safe
const A_ROOF_Z1 := 1820.0
const A_JUMP_GAP := 4.5      # half width of the open take-off edge

# B -------------------------------------------------------------------------
const B_NEAR := 1836.0
const B_FAR := 1916.0
const B_HX := 7.5
const B_DECK := 75.0
const B_PODIUM := 72.0
const B_TOWER_X0 := 7.5
const B_TOWER_X1 := 22.5
const B_TOWER_H := 320.0
const B_TOWER_CX := (B_TOWER_X0 + B_TOWER_X1) * 0.5
const B_TOWER_HX := (B_TOWER_X1 - B_TOWER_X0) * 0.5
const B_DECK_CZ := (B_NEAR + B_FAR) * 0.5
const B_JUMP_GAP := 3.5      # half width of the far take-off opening

# Bridge --------------------------------------------------------------------
const BR_CX := 0.0
const BR_CZ := 1932.0
const BR_HX := 4.0
const BR_HZ := 4.0
const BR_TOP := 76.0
const BR_ROOF := 80.5

# C -------------------------------------------------------------------------
const C_CX := 0.0
const C_CZ := 1968.0
const C_HX := 20.0
const C_HZ := 20.0
const C_TOP := 77.0
const C_Z0 := 1948.0
const C_Z1 := 1988.0

# Meta ----------------------------------------------------------------------
const SPAWN := Vector3(0.0, A_ROOF, 1792.0)
const SPAWN_YAW := PI
const BOUNDS_M := AABB(Vector3(-150.0, 0.0, 1700.0), Vector3(300.0, 360.0, 310.0))

# Tints (the shaders multiply their base colour by vertex COLOR).
const C_CONC := Color(1.00, 0.99, 0.97)
const C_CONC_COOL := Color(0.90, 0.94, 1.00)
const C_CONC_WARM := Color(1.00, 0.94, 0.86)
const C_DARK := Color(0.88, 0.91, 0.96)
const C_METAL := Color(0.96, 1.00, 1.04)
const C_METAL_WARM := Color(1.05, 0.97, 0.88)
const C_PAINT_W := Color(1.0, 1.0, 1.0)
const C_PAINT_Y := Color(1.0, 1.0, 1.0)
const C_RAIL := Color(0.92, 0.97, 1.0)

static var _mats_cache := {}


static func build(origin: Vector3 = Vector3.ZERO) -> Dictionary:
	if _mats_cache.is_empty():
		_mats_cache = MatLib.build()
	var root := Node3D.new()
	root.name = "Arena_rooftop_route"
	var kit := KitLib.new(root, _mats_cache, origin)

	var ctx := {
		"origin": origin,
		"solids": [],
		"walls": [],
		"cover": [],
		"platforms": [],
		"walkables": [],
		"anchors": [],
		"combat_spaces": [],
		"nav_cutouts": [],
	}

	_build_a(kit, ctx)
	_build_b(kit, ctx)
	_build_bridge(kit, ctx)
	_build_c(kit, ctx)
	_lights(root, ctx)
	_build_c_jump_graffiti(root, origin)
	kit.commit()

	var bounds := AABB((BOUNDS_M.position + origin) * U, BOUNDS_M.size * U)
	var spawn := Transform3D(Basis(Vector3.UP, SPAWN_YAW), (SPAWN + origin) * U)

	var checkpoints := {
		"roof_a": {"pos": (Vector3(0.0, A_ROOF, 1792.0) + origin) * U, "yaw": SPAWN_YAW},
		"parking": {"pos": (Vector3(1.2, B_DECK, 1844.0) + origin) * U, "yaw": SPAWN_YAW},
		"roof_c": {"pos": (Vector3(0.0, C_TOP, 1962.0) + origin) * U, "yaw": SPAWN_YAW},
	}

	var nav_regions := [
		_region_poly(-A_TOP_HX, A_TOP_HX, A_ROOF_Z0, A_ROOF_Z1, A_ROOF, "a_roof", origin),
		_region_poly(-A_BASE_HX, A_BASE_HX, A_CZ - A_BASE_HZ, A_CZ + A_BASE_HZ, A_BASE_TOP, "a_base", origin),
		_region_poly(-B_HX, B_HX, B_NEAR, B_FAR, B_DECK, "b_deck", origin),
		_region_poly(-BR_HX, BR_HX, BR_CZ - BR_HZ, BR_CZ + BR_HZ, BR_TOP, "bridge", origin),
		_region_poly(-C_HX, C_HX, C_Z0, C_Z1, C_TOP, "c_roof", origin),
	]
	var nav_spec := {
		"explicit_surfaces": true,
		"regions": nav_regions,
		"walls_obstacles": true,
		"walls_sight": false,
		"cover_obstacles": true,
		"cover_shrink": 1.2,
		"floor_margin": 0.4 * U,
		"floor_default": B_DECK * U,
		"cutouts": ctx.nav_cutouts,
	}

	var hints := {
		"landing_center": (Vector3(0.0, B_DECK, 1841.0) + origin) * U,
		"landing_sentinels": [
			(Vector3(-4.4, B_DECK, 1842.5) + origin) * U,
			(Vector3(3.6, B_DECK, 1843.0) + origin) * U,
			(Vector3(0.6, B_DECK, 1846.5) + origin) * U,
		],
		"turns": [
			{"z": 1855.0, "phantom": (Vector3(4.6, B_DECK, 1856.0) + origin) * U,
				"sentinel": (Vector3(3.0, B_DECK, 1851.0) + origin) * U},
			{"z": 1871.0, "phantom": (Vector3(-4.6, B_DECK, 1872.0) + origin) * U,
				"sentinel": (Vector3(-3.0, B_DECK, 1867.0) + origin) * U},
			{"z": 1887.0, "phantom": (Vector3(4.6, B_DECK, 1888.0) + origin) * U,
				"sentinel": (Vector3(3.0, B_DECK, 1883.0) + origin) * U},
		],
		"c_roof_anchors": [
			(Vector3(-8.0, C_TOP, 1974.0) + origin) * U,
			(Vector3(8.0, C_TOP, 1976.0) + origin) * U,
		],
	}

	return {
		"node": root,
		"kind": "rooftop_parkour",
		"name_cn": "楼顶跑酷",
		"hint": "从 A 楼顶跃向 B 停车坪，绕过太阳能阵列与设备，经连廊抵达 C 楼顶；锁闭的检修门后是亮着灯的走廊。",
		"floor_y": 0.0,
		"bounds": bounds,
		"walls": ctx.walls,
		"cover": ctx.cover,
		"platforms": ctx.platforms,
		"solids": ctx.solids,
		"walkables": ctx.walkables,
		"camera_open": true,
		"ceiling": 0.0,
		"spawns": [],
		"wall_slots": [],
		"lamps": [],
		"player_spawn": spawn,
		"checkpoints": checkpoints,
		"route_guard": {"half_width": 45.0 * U, "z_min": 1755.0 * U, "z_max": 2008.0 * U},
		"nav_spec": nav_spec,
		"anchors": ctx.anchors,
		"combat_spaces": ctx.combat_spaces,
		"spawn_hints": hints,
		"triangles": kit.triangles,
	}


# ============================================================================
#  A 楼 —— 60×60 楼体到 70 m，40×40 塔楼到 80 m，楼顶 40×40 可站。
# ============================================================================
static func _build_a(kit, ctx: Dictionary) -> void:
	kit.set_zone("A")

	# ---- structural volumes / collision ----
	_solid(ctx, -A_BASE_HX, A_BASE_HX, 0.0, A_BASE_TOP, A_CZ - A_BASE_HZ, A_CZ + A_BASE_HZ, true)
	_solid(ctx, -A_TOP_HX, A_TOP_HX, A_BASE_TOP, A_ROOF, A_CZ - A_TOP_HZ, A_CZ + A_TOP_HZ, true)
	# 1.2 m rear service strip carrying the spawn edge (otherwise the spawn at
	# z=1780 would stand on a visual-only cantilever).
	_solid(ctx, -A_TOP_HX, A_TOP_HX, A_ROOF - 0.4, A_ROOF, A_ROOF_Z0, A_CZ - A_TOP_HZ, true)
	_platform(ctx, 0.0, (A_ROOF_Z0 + A_ROOF_Z1) * 0.5, A_TOP_HX, (A_ROOF_Z1 - A_ROOF_Z0) * 0.5, A_ROOF)
	_platform(ctx, 0.0, A_CZ, A_BASE_HX, A_BASE_HZ, A_BASE_TOP)

	# ---- base façade (0..70) ----
	_curtain(kit, "facade_office", Vector3(-A_BASE_HX, 0, A_CZ + A_BASE_HZ),
		Vector3(A_BASE_HX, 0, A_CZ + A_BASE_HZ), 0.0, A_BASE_TOP, Vector3(0, 0, 1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_BASE_HX, 0, A_CZ - A_BASE_HZ),
		Vector3(-A_BASE_HX, 0, A_CZ - A_BASE_HZ), 0.0, A_BASE_TOP, Vector3(0, 0, -1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_BASE_HX, 0, A_CZ + A_BASE_HZ),
		Vector3(A_BASE_HX, 0, A_CZ - A_BASE_HZ), 0.0, A_BASE_TOP, Vector3(1, 0, 0), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(-A_BASE_HX, 0, A_CZ - A_BASE_HZ),
		Vector3(-A_BASE_HX, 0, A_CZ + A_BASE_HZ), 0.0, A_BASE_TOP, Vector3(-1, 0, 0), 2.9, 3.5, C_CONC)

	# Base roof slab + parapet + mechanical band around the tower.
	_fbox(kit, "roof", -A_BASE_HX + 0.04, A_BASE_HX - 0.04, 69.35, 70.0, A_CZ - A_BASE_HZ + 0.04, A_CZ + A_BASE_HZ - 0.04, C_CONC_COOL)
	_parapet_rect(kit, ctx, -A_BASE_HX, A_BASE_HX, A_CZ - A_BASE_HZ, A_CZ + A_BASE_HZ,
		A_BASE_TOP, 0.9, 0.16, C_CONC, true)
	# Louver band under the tower (mechanical floor).
	_band(kit, "metal_dark", -A_TOP_HX - 0.4, A_TOP_HX + 0.4, A_BASE_TOP - 1.6, A_BASE_TOP - 0.2,
		A_CZ - A_TOP_HZ - 0.4, A_CZ + A_TOP_HZ + 0.4, C_DARK)
	# Corner pilasters.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_fbox(kit, "concrete_dark", sx * A_BASE_HX - 0.55, sx * A_BASE_HX + 0.55,
				0.0, A_BASE_TOP, A_CZ + sz * A_BASE_HZ - 0.55, A_CZ + sz * A_BASE_HZ + 0.55, C_CONC)

	# ---- tower façade (70..80) ----
	_curtain(kit, "facade_office", Vector3(-A_TOP_HX, 0, A_CZ + A_TOP_HZ),
		Vector3(A_TOP_HX, 0, A_CZ + A_TOP_HZ), A_BASE_TOP, A_ROOF, Vector3(0, 0, 1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_TOP_HX, 0, A_CZ - A_TOP_HZ),
		Vector3(-A_TOP_HX, 0, A_CZ - A_TOP_HZ), A_BASE_TOP, A_ROOF, Vector3(0, 0, -1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_TOP_HX, 0, A_CZ + A_TOP_HZ),
		Vector3(A_TOP_HX, 0, A_CZ - A_TOP_HZ), A_BASE_TOP, A_ROOF, Vector3(1, 0, 0), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(-A_TOP_HX, 0, A_CZ - A_TOP_HZ),
		Vector3(-A_TOP_HX, 0, A_CZ + A_TOP_HZ), A_BASE_TOP, A_ROOF, Vector3(-1, 0, 0), 2.9, 3.5, C_CONC)
	# Cornice beneath the terrace and a crown lip.
	_band(kit, "metal", -A_TOP_HX - 0.35, A_TOP_HX + 0.35, A_BASE_TOP - 0.35, A_BASE_TOP + 0.1,
		A_CZ - A_TOP_HZ - 0.35, A_CZ + A_TOP_HZ + 0.35, C_METAL)
	# 顶面留在 A_ROOF 以下 5 cm：与屋顶地板顶面共面会大面积 z-fighting，
	# 相机偏航 0.5° 就整片底面互相抢占，表现为屋顶亮度硬跳变。
	_band(kit, "concrete_dark", -A_TOP_HX - 0.30, A_TOP_HX + 0.30, A_ROOF - 0.45, A_ROOF - 0.05,
		A_CZ - A_TOP_HZ - 0.30, A_CZ + A_TOP_HZ + 0.30, C_CONC)

	# Roof deck surface + rear service strip.
	_fbox(kit, "roof", -A_TOP_HX + 0.04, A_TOP_HX - 0.04, A_ROOF - 0.35, A_ROOF, A_ROOF_Z0 + 0.04, A_ROOF_Z1 - 0.04, C_CONC_COOL)
	_fbox(kit, "concrete_dark", -A_TOP_HX, A_TOP_HX, A_ROOF - 0.30, A_ROOF - 0.02,
		A_ROOF_Z0, A_ROOF_Z0 + 0.55, C_CONC)
	# Expansion joints / painted lanes.
	for x in [-14.0, -7.0, 0.0, 7.0, 14.0]:
		_fbox(kit, "concrete_dark", x - 0.035, x + 0.035, A_ROOF + 0.002, A_ROOF + 0.006,
			A_ROOF_Z0 + 1.2, A_ROOF_Z1 - 0.6, C_CONC)
	_fbox(kit, "paint_yellow", -0.07, 0.07, A_ROOF + 0.008, A_ROOF + 0.016, 1786.0, 1818.6, C_PAINT_Y)
	for z in [1794.0, 1798.0, 1802.0, 1806.0, 1810.0, 1814.0, 1818.0]:
		_fbox(kit, "paint_white", -3.4, -0.9, A_ROOF + 0.009, A_ROOF + 0.017, z - 0.10, z + 0.10, C_PAINT_W)
		_fbox(kit, "paint_white", 0.9, 3.4, A_ROOF + 0.010, A_ROOF + 0.018, z - 0.10, z + 0.10, C_PAINT_W)

	# Parapets: west/east/back, and the south edge with a 9 m take-off gap.
	_parapet_x(kit, ctx, -A_TOP_HX + 0.22, A_ROOF_Z0 + 0.3, A_ROOF_Z1, A_ROOF, 1.05, 0.36, C_CONC, 1.0)
	_parapet_x(kit, ctx, A_TOP_HX - 0.22, A_ROOF_Z0 + 0.3, A_ROOF_Z1, A_ROOF, 1.05, 0.36, C_CONC, -1.0)
	_parapet_z(kit, ctx, A_ROOF_Z0 + 0.22, -A_TOP_HX, A_TOP_HX, A_ROOF, 1.05, 0.36, C_CONC, 1.0)
	_parapet_z(kit, ctx, A_ROOF_Z1 - 0.22, -A_TOP_HX, -A_JUMP_GAP, A_ROOF, 1.05, 0.36, C_CONC, -1.0)
	_parapet_z(kit, ctx, A_ROOF_Z1 - 0.22, A_JUMP_GAP, A_TOP_HX, A_ROOF, 1.05, 0.36, C_CONC, -1.0)
	# Take-off curb, hazard paint, edge lights.
	_fbox(kit, "concrete_dark", -A_JUMP_GAP, A_JUMP_GAP, A_ROOF, A_ROOF + 0.13,
		A_ROOF_Z1 - 0.42, A_ROOF_Z1 - 0.14, C_CONC)
	_fbox(kit, "paint_yellow", -A_JUMP_GAP + 0.2, A_JUMP_GAP - 0.2, A_ROOF + 0.132, A_ROOF + 0.145,
		A_ROOF_Z1 - 0.44, A_ROOF_Z1 - 0.12, C_PAINT_Y)
	for i in 12:
		var x := -A_JUMP_GAP + 0.45 + float(i) * (A_JUMP_GAP * 2.0 - 0.9) / 11.0
		_fbox(kit, "rubber", x - 0.22, x + 0.22, A_ROOF + 0.146, A_ROOF + 0.152,
			A_ROOF_Z1 - 0.44, A_ROOF_Z1 - 0.12, Color(0.8, 0.8, 0.8))
	for sx in [-1.0, 1.0]:
		kit.box("neon", Vector3(0.12, 0.05, 0.12), Vector3(sx * (A_JUMP_GAP + 0.35), A_ROOF + 0.18, A_ROOF_Z1 - 0.25),
			Basis.IDENTITY, Color(0.2, 0.9, 1.0, 0.45))
	kit.box("neon", Vector3(A_JUMP_GAP * 2.0 - 0.4, 0.035, 0.035),
		Vector3(0.0, A_ROOF + 0.035, A_ROOF_Z1 - 0.20), Basis.IDENTITY, Color(1.0, 0.55, 0.15, 0.35))
	# Take-off chevrons.  B 楼在 A 楼的 +Z 方向，箭头尖端必须严格朝 +Z；
	# 原来的单枚箭头中心 z=1818，翼板落在 z=1817.8，正好被 z=1817.58..1817.86、
	# 高 13 cm 的起跳硬边包住，看起来“箭头不在地上”。改成起跳边前 3 枚贴地箭头。
	for z in [1804.6, 1809.4, 1814.2]:
		_paint_chevron(kit, Vector3(0.0, A_ROOF, z), 4.0, 1.8, Color(1.0, 0.72, 0.12, 1.0), false)
	# Spawn ring + 3 枚贴地箭头（尖端朝 +Z，即 B 楼方向）。
	kit.ring("paint_white", 2.02, 2.45, Vector3(0.0, A_ROOF + 0.010, 1792.0), 56, C_PAINT_W)
	kit.ring("neon", 2.44, 2.48, Vector3(0.0, A_ROOF + 0.014, 1792.0), 56, Color(0.15, 0.80, 1.0, 0.35))
	kit.ring("neon", 2.74, 2.77, Vector3(0.0, A_ROOF + 0.014, 1792.0), 56, Color(0.9, 0.55, 0.2, 0.22))
	for i in 3:
		_paint_chevron(kit, Vector3(0.0, A_ROOF, 1795.2 + float(i) * 1.15), 1.6, 1.0,
			Color(1.0, 0.72, 0.12, 1.0), false)

	# ---- roof machinery ----
	_machine_room(kit, ctx, Vector3(-12.5, A_ROOF, 1787.0), Vector3(7.0, 3.6, 5.0))
	_hvac(kit, ctx, Vector3(12.5, A_ROOF, 1786.5), 2, 0.0)
	_water_tank(kit, ctx, Vector3(-12.5, A_ROOF, 1811.5), 2.35, 3.45)
	_antenna_mast(kit, ctx, Vector3(14.0, A_ROOF, 1813.0), 14.0, true)
	# Roof hatch, drains, vent pipes, cable tray.
	_fbox(kit, "concrete_dark", 6.2, 8.0, A_ROOF, A_ROOF + 0.38, 1792.4, 1794.2, C_CONC)
	_fbox(kit, "metal", 6.35, 7.85, A_ROOF + 0.38, A_ROOF + 0.44, 1792.55, 1794.05, C_METAL)
	_fbox(kit, "paint_yellow", 6.0, 8.2, A_ROOF + 0.008, A_ROOF + 0.016, 1791.9, 1794.7, C_PAINT_Y)
	for p in [Vector2(-18.5, 1782.0), Vector2(18.5, 1782.0), Vector2(-18.5, 1817.5), Vector2(18.5, 1817.5)]:
		kit.cyl("metal_dark", 0.34, 0.34, 0.05, Vector3(p.x, A_ROOF + 0.03, p.y), Basis.IDENTITY, 16, C_DARK)
		kit.cyl("rubber", 0.22, 0.22, 0.06, Vector3(p.x, A_ROOF + 0.06, p.y), Basis.IDENTITY, 16, Color(0.8, 0.8, 0.8))
	for i in 4:
		var x := -17.0 + float(i) * 1.4
		kit.cyl("metal_dark", 0.12, 0.12, 0.9, Vector3(x, A_ROOF + 0.45, 1818.2), Basis.IDENTITY, 10, C_DARK)
		kit.cyl("metal", 0.16, 0.16, 0.08, Vector3(x, A_ROOF + 0.94, 1818.2), Basis.IDENTITY, 10, C_METAL)
	# Cable tray along the west edge.
	for i in 8:
		var z := 1784.0 + float(i) * 4.4
		kit.box("metal_dark", Vector3(0.34, 0.10, 0.10), Vector3(-18.7, A_ROOF + 0.32, z), Basis.IDENTITY, C_DARK)
	kit.box("metal", Vector3(0.06, 0.08, 35.0), Vector3(-18.62, A_ROOF + 0.30, 1800.0), Basis.IDENTITY, C_METAL)
	kit.box("metal", Vector3(0.06, 0.08, 35.0), Vector3(-18.78, A_ROOF + 0.30, 1800.0), Basis.IDENTITY, C_METAL)
	# Aviation obstruction lights on the four corners.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_aviation_light(kit, Vector3(sx * (A_TOP_HX - 0.55), A_ROOF + 1.18, A_CZ + sz * (A_TOP_HZ - 0.55)))
	# Rain streaks on the crown façade.
	_streaks(kit, "A", -A_TOP_HX + 0.02, A_CZ + A_TOP_HZ - 4.0, 5.6, A_BASE_TOP + 0.4, 6.4)
	# Puddles / wet patches.
	for p in [Vector3(-6.0, A_ROOF + 0.012, 1798.0), Vector3(7.5, A_ROOF + 0.012, 1804.0),
			Vector3(-2.0, A_ROOF + 0.012, 1812.0), Vector3(15.5, A_ROOF + 0.012, 1798.0),
			Vector3(-16.5, A_ROOF + 0.012, 1800.0), Vector3(3.0, A_ROOF + 0.012, 1790.0)]:
		_puddle(kit, p, Vector2(2.8, 1.7), 0.35)

	# Base-roof billboard (visible when looking back from B).
	_billboard(kit, Vector3(-10.0, A_BASE_TOP, 1824.0), Vector2(12.0, 5.2), 1.0,
		Color(0.95, 0.32, 0.55, 0.9), Color(0.1, 0.7, 1.0, 0.9))
	# South facade sign.
	_wall_sign(kit, Vector3(0.0, 60.0, A_CZ + A_BASE_HZ + 0.12), Vector2(22.0, 7.0),
		Vector3(0, 0, 1), Color(1.0, 0.48, 0.18, 1.0), Color(0.2, 0.85, 1.0, 0.9))
	# East blade sign (seen from the roof / the city).
	_blade_sign(kit, Vector3(A_BASE_HX + 0.2, 48.0, 1806.0), Vector2(2.2, 22.0), 1.0,
		Color(0.9, 0.16, 0.55, 1.0), Color(1.0, 0.45, 0.12, 0.8))
	# Base mechanical band detail.
	for y in [18.0, 36.0, 54.0]:
		_louver_band(kit, -A_BASE_HX - 0.15, A_BASE_HX + 0.15, y, y + 1.25,
			A_CZ + A_BASE_HZ + 0.15, A_CZ + A_BASE_HZ + 0.15, true)

	# Checkpoint / spawn anchors.
	_a_roof_detail(kit, ctx)


# ============================================================================
#  B 楼 + 停车坪 + 锁门内景 + S 通道
# ============================================================================
static func _build_b(kit, ctx: Dictionary) -> void:
	kit.set_zone("B")

	# ---- volumes ----
	_solid(ctx, -B_HX, B_HX, 0.0, B_DECK, B_NEAR, B_FAR, true)              # parking podium
	_solid(ctx, B_TOWER_X0, B_TOWER_X1, 0.0, B_TOWER_H, B_NEAR, B_FAR, false) # tower
	_platform(ctx, 0.0, B_DECK_CZ, B_HX, (B_FAR - B_NEAR) * 0.5, B_DECK)

	# Podium façade (west / near / far) and deck slab.
	_curtain(kit, "facade_dark", Vector3(-B_HX, 0, B_NEAR), Vector3(-B_HX, 0, B_FAR),
		0.0, B_DECK, Vector3(-1, 0, 0), 2.4, 4.0, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(-B_HX, 0, B_NEAR), Vector3(B_HX, 0, B_NEAR),
		0.0, B_DECK, Vector3(0, 0, -1), 2.4, 4.0, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_HX, 0, B_FAR), Vector3(-B_HX, 0, B_FAR),
		0.0, B_DECK, Vector3(0, 0, 1), 2.4, 4.0, C_CONC_COOL)
	_fbox(kit, "deck", -B_HX - 0.25, B_HX + 0.25, B_DECK - 0.55, B_DECK, B_NEAR - 0.25, B_FAR + 0.25, C_CONC_COOL)
	# Drop edge / fascia.
	_fbox(kit, "metal_dark", -B_HX - 0.3, B_HX + 0.3, B_DECK - 1.15, B_DECK - 0.55,
		B_NEAR - 0.3, B_FAR + 0.3, C_DARK)

	# ---- tower shell ----
	# ---- tower shell (west face split around the locked service door) ----
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, B_NEAR), Vector3(B_TOWER_X0, 0, 1838.6),
		0.0, B_TOWER_H, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1844.6), Vector3(B_TOWER_X0, 0, B_FAR),
		0.0, B_TOWER_H, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1838.6), Vector3(B_TOWER_X0, 0, 1844.6),
		0.0, 74.9, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1838.6), Vector3(B_TOWER_X0, 0, 1844.6),
		78.4, B_TOWER_H, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X1, 0, B_FAR), Vector3(B_TOWER_X1, 0, B_NEAR),
		0.0, B_TOWER_H, Vector3(1, 0, 0), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, B_NEAR), Vector3(B_TOWER_X1, 0, B_NEAR),
		0.0, B_TOWER_H, Vector3(0, 0, -1), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X1, 0, B_FAR), Vector3(B_TOWER_X0, 0, B_FAR),
		0.0, B_TOWER_H, Vector3(0, 0, 1), 2.2, 4.1, C_CONC_COOL)
	# Setback cornices / service bands up the tower.
	for y in [90.0, 150.0, 210.0, 270.0]:
		_band(kit, "concrete_dark", B_TOWER_X0 - 0.5, B_TOWER_X1 + 0.5, y, y + 1.1,
			B_NEAR - 0.5, B_FAR + 0.5, C_CONC_COOL)
		_band(kit, "neon", B_TOWER_X0 - 0.55, B_TOWER_X0 - 0.45, y + 1.1, y + 1.22,
			B_NEAR + 0.6, B_FAR - 0.6, Color(0.2, 0.8, 1.0, 0.6))
	# Tower crown / beacons.
	_fbox(kit, "metal_dark", B_TOWER_X0 + 1.2, B_TOWER_X1 - 1.2, B_TOWER_H, B_TOWER_H + 4.2,
		B_NEAR + 2.0, B_FAR - 2.0, C_DARK)
	for y in [110.0, 220.0, 318.0]:
		for z in [B_NEAR + 1.5, B_FAR - 1.5]:
			_aviation_light(kit, Vector3(B_TOWER_X0 + 0.35, y, z))
	# Vertical neon spine on the tower west face (seen from the deck).
	kit.box("neon", Vector3(0.10, 220.0, 0.16), Vector3(B_TOWER_X0 - 0.13, 190.0, B_FAR - 16.0),
		Basis.IDENTITY, Color(0.15, 0.8, 1.0, 0.55))
	kit.box("neon", Vector3(0.10, 220.0, 0.16), Vector3(B_TOWER_X0 - 0.13, 190.0, B_NEAR + 16.0),
		Basis.IDENTITY, Color(0.9, 0.25, 0.55, 0.40))
	# Tower west-face pipe bank above the door/canopy (clear of the glazing).
	for i in 6:
		var y := 78.65 + float(i) * 0.24
		kit.tube("steel_dark", Vector3(B_TOWER_X0 - 0.16, y, B_NEAR + 1.2),
			Vector3(B_TOWER_X0 - 0.16, y, B_FAR - 1.2), 0.050, 8, C_METAL)
	for z in range(1840, 1916, 8):
		kit.box("metal_dark", Vector3(0.22, 1.7, 0.16), Vector3(B_TOWER_X0 - 0.18, 76.2, float(z)),
			Basis.IDENTITY, C_DARK)
	# Big sign high on the west face.
	_wall_sign(kit, Vector3(B_TOWER_X0 - 0.06, 100.0, 1869.0), Vector2(12.5, 15.0),
		Vector3(-1, 0, 0), Color(0.95, 0.35, 0.18, 1.0), Color(0.2, 0.9, 1.0, 0.9))
	# Tower west-face service band at deck level.
	_band(kit, "metal_dark", B_TOWER_X0 - 0.16, B_TOWER_X0 + 0.6, B_DECK + 3.4, B_DECK + 4.6,
		B_NEAR, B_FAR, C_DARK)
	_louver_panel(kit, Vector3(B_TOWER_X0 - 0.12, 82.0, 1869.0), Vector2(15.0, 4.2), Vector3(-1, 0, 0),
		Color(0.25, 0.8, 1.0, 0.7))
	_b_tower_detail(kit, ctx)
	_b_tower_south(kit, ctx)

	# ---- deck paint ----
	# Landing chevron / lane, S centre line and stall marks.
	_paint_chevron(kit, Vector3(0.0, B_DECK, 1841.5), 4.4, 1.8, Color(1.0, 0.72, 0.12, 1.0))
	_dash_line(kit, Vector2(0.6, 1844.0), Vector2(4.6, 1848.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(4.6, 1848.0), Vector2(4.6, 1863.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(4.6, 1863.0), Vector2(-4.6, 1866.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(-4.6, 1866.0), Vector2(-4.6, 1879.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(-4.6, 1879.0), Vector2(4.6, 1882.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(4.6, 1882.0), Vector2(4.6, 1895.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(4.6, 1895.0), Vector2(0.0, 1902.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	_dash_line(kit, Vector2(0.0, 1902.0), Vector2(0.0, 1915.0), 75.0 + 0.012, 0.16, 0.55, 0.35,
		Color(1.0, 0.75, 0.18, 1.0))
	for z in [1844.0, 1852.0, 1860.0, 1868.0, 1876.0, 1884.0, 1892.0, 1900.0]:
		_fbox(kit, "paint_white", -7.1, -6.85, B_DECK + 0.010, B_DECK + 0.018, z, z + 0.14, C_PAINT_W)
		_fbox(kit, "paint_white", 6.85, 7.1, B_DECK + 0.010, B_DECK + 0.018, z, z + 0.14, C_PAINT_W)
	kit.box("neon", Vector3(11.8, 0.04, 0.04), Vector3(-1.5, B_DECK + 0.04, B_NEAR + 0.10), Basis.IDENTITY,
		Color(1.0, 0.55, 0.15, 0.38))
	# Far-edge alarm chevrons and runway mark.
	for i in 5:
		var z := 1908.0 + float(i) * 1.45
		_paint_chevron(kit, Vector3(0.0, B_DECK, z), 3.0 + float(i) * 0.35, 1.0,
			Color(1.0, 0.55, 0.10, 1.0), false)
	_fbox(kit, "paint_yellow", -B_JUMP_GAP, B_JUMP_GAP, B_DECK + 0.008, B_DECK + 0.016,
		B_FAR - 0.45, B_FAR - 0.12, C_PAINT_Y)

	# ---- railings / curbs ----
	# West long edge (open city side).
	_railing(kit, ctx, Vector2(-B_HX + 0.16, B_NEAR + 0.25), Vector2(-B_HX + 0.16, B_FAR - 0.25),
		B_DECK, 1.15, Vector2(1, 0), true, Color(0.3, 0.85, 1.0, 0.8))
	# Near edge segments (landing mouth x -4.5..4.5 open).
	_railing(kit, ctx, Vector2(-B_HX + 0.2, B_NEAR + 0.16), Vector2(-4.5, B_NEAR + 0.16),
		B_DECK, 1.15, Vector2(0, 1), true, Color(0.3, 0.85, 1.0, 0.8))
	_railing(kit, ctx, Vector2(4.5, B_NEAR + 0.16), Vector2(B_HX - 0.12, B_NEAR + 0.16),
		B_DECK, 1.15, Vector2(0, 1), true, Color(0.3, 0.85, 1.0, 0.8))
	# Far edge, 7 m jump gap x -3.5..3.5.
	_railing(kit, ctx, Vector2(-B_HX + 0.2, B_FAR - 0.16), Vector2(-B_JUMP_GAP, B_FAR - 0.16),
		B_DECK, 1.15, Vector2(0, -1), true, Color(1.0, 0.55, 0.15, 0.9))
	_railing(kit, ctx, Vector2(B_JUMP_GAP, B_FAR - 0.16), Vector2(B_HX - 0.2, B_FAR - 0.16),
		B_DECK, 1.15, Vector2(0, -1), true, Color(1.0, 0.55, 0.15, 0.9))
	# Edge lights.
	for i in 9:
		var z := B_NEAR + 2.0 + float(i) * 9.0
		kit.box("neon", Vector3(0.10, 0.07, 0.28), Vector3(-B_HX + 0.34, B_DECK + 0.06, z),
			Basis.IDENTITY, Color(0.2, 0.75, 1.0, 0.7))
	for sx in [-1.0, 1.0]:
		for i in 3:
			kit.box("neon", Vector3(0.08, 0.08, 0.08),
				Vector3(sx * (B_JUMP_GAP - 0.25), B_DECK + 0.05, B_FAR - 0.6 - float(i) * 1.8),
				Basis.IDENTITY, Color(1.0, 0.42, 0.10, 0.9))

	# Landing / take-off marker posts with top lamps (readable from A).
	for spec in [[-4.7, B_NEAR + 0.5, Color(0.25, 0.85, 1.0, 0.9)],
			[4.7, B_NEAR + 0.5, Color(0.25, 0.85, 1.0, 0.9)],
			[-3.9, B_FAR - 0.5, Color(1.0, 0.55, 0.15, 0.9)],
			[3.9, B_FAR - 0.5, Color(1.0, 0.55, 0.15, 0.9)]]:
		var mx: float = spec[0]
		var mz: float = spec[1]
		var mc: Color = spec[2]
		kit.tube("steel_dark", Vector3(mx, B_DECK, mz), Vector3(mx, B_DECK + 2.35, mz), 0.05, 8, C_METAL)
		kit.box("lamp", Vector3(0.22, 0.12, 0.22), Vector3(mx, B_DECK + 2.42, mz), Basis.IDENTITY, mc)
		kit.box("metal_dark", Vector3(0.28, 0.06, 0.28), Vector3(mx, B_DECK + 2.34, mz), Basis.IDENTITY, C_DARK)
		_solid(ctx, mx - 0.10, mx + 0.10, B_DECK, B_DECK + 2.35, mz - 0.10, mz + 0.10, false)

	# ---- solar arrays (S path) ----
	_solar_array(kit, ctx, -7.3, 1.3, 1849.0, 1861.0, 0.0)
	_solar_array(kit, ctx, -1.3, 7.3, 1865.0, 1877.0, 0.55)
	_solar_array(kit, ctx, -7.3, 1.3, 1881.0, 1893.0, 1.1)

	# ---- ducts above the corridors (clear 3 m headroom) ----
	kit.box("metal", Vector3(0.95, 0.80, 64.0), Vector3(B_TOWER_X0 - 0.85, B_DECK + 3.55, 1876.0),
		Basis.IDENTITY, C_METAL)
	for z in range(1844, 1910, 4):
		kit.box("metal_dark", Vector3(1.05, 0.12, 0.18), Vector3(B_TOWER_X0 - 0.85, B_DECK + 3.53, float(z)),
			Basis.IDENTITY, C_DARK)
	for z in range(1848, 1910, 12):
		kit.box("lamp", Vector3(0.06, 0.05, 0.14), Vector3(B_TOWER_X0 - 1.36, B_DECK + 3.55, float(z)),
			Basis.IDENTITY, Color(0.35, 0.90, 1.0, 0.9))
	kit.tube("steel_dark", Vector3(-B_HX + 0.45, B_DECK + 2.85, B_NEAR + 2.0),
		Vector3(-B_HX + 0.45, B_DECK + 2.85, B_FAR - 2.0), 0.16, 10, C_METAL)
	for z in range(1840, 1914, 5):
		kit.tube("metal_dark", Vector3(-B_HX + 0.45, B_DECK + 2.85, float(z)),
			Vector3(-B_HX + 0.45, B_DECK + 2.4, float(z)), 0.07, 8, C_DARK)

	# ---- cabinets / vents / masts ----
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1843.6), Vector3(1.3, 1.9, 0.85), 0.0)
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1862.8), Vector3(1.15, 1.7, 0.8), 0.25)
	_cabinet(kit, ctx, Vector3(6.7, B_DECK, 1863.0), Vector3(1.2, 1.8, 0.85), 0.0)
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1879.2), Vector3(1.5, 2.0, 0.9), 0.1)
	_cabinet(kit, ctx, Vector3(6.7, B_DECK, 1894.2), Vector3(1.25, 1.85, 0.8), 0.0)
	_antenna_mast(kit, ctx, Vector3(-6.9, B_DECK, 1861.8), 6.5, false)
	_antenna_mast(kit, ctx, Vector3(6.9, B_DECK, 1878.8), 5.2, false)
	_antenna_mast(kit, ctx, Vector3(-6.9, B_DECK, 1895.0), 7.2, true)
	# Wall vents/signs on the tower face.
	for z in [1847.0, 1854.0, 1874.0, 1888.0, 1902.0]:
		_louver_panel(kit, Vector3(B_TOWER_X0 - 0.13, B_DECK + 1.2, z), Vector2(1.5, 1.1), Vector3(-1, 0, 0),
			Color(1.0, 0.55, 0.16, 0.7))
	# Small warning / info signs anchored on stanchion posts.
	for p in [Vector3(3.2, B_DECK + 2.2, 1847.5), Vector3(-3.2, B_DECK + 2.2, 1863.5),
			Vector3(3.2, B_DECK + 2.2, 1881.5)]:
		kit.box("steel_dark", Vector3(0.08, 2.2, 0.08), Vector3(p.x, B_DECK + 1.1, p.z), Basis.IDENTITY, C_METAL)
		kit.box("metal_dark", Vector3(1.4, 0.9, 0.08), p + Vector3(0, 0, 0), Basis.IDENTITY, C_DARK)
		kit.box("paint_yellow", Vector3(1.24, 0.12, 0.02), p + Vector3(0, 0.2, 0.05), Basis.IDENTITY, C_PAINT_Y)
		kit.box("paint_white", Vector3(1.24, 0.08, 0.02), p + Vector3(0, 0.0, 0.05), Basis.IDENTITY, C_PAINT_W)
	# Puddles and drain grates.
	for p in [Vector3(-1.5, B_DECK + 0.012, 1847.0), Vector3(2.6, B_DECK + 0.012, 1858.0),
			Vector3(-2.8, B_DECK + 0.012, 1866.0), Vector3(3.6, B_DECK + 0.012, 1879.0),
			Vector3(-4.4, B_DECK + 0.012, 1885.0), Vector3(1.2, B_DECK + 0.012, 1898.0),
			Vector3(-5.6, B_DECK + 0.012, 1908.0), Vector3(4.9, B_DECK + 0.012, 1906.0)]:
		_puddle(kit, p, Vector2(2.0, 1.15), 0.25)
	for z in [1847.5, 1863.5, 1879.5, 1895.5]:
		kit.box("metal_dark", Vector3(0.5, 0.03, 0.8), Vector3(-5.9, B_DECK + 0.02, z), Basis.IDENTITY, C_DARK)
		for i in 5:
			kit.box("steel_dark", Vector3(0.42, 0.02, 0.035), Vector3(-5.9, B_DECK + 0.04, z - 0.32 + float(i) * 0.16),
				Basis.IDENTITY, C_METAL)

	# ---- S 通道服务杂物：空调、电缆盘、风管、备件、警示 ----
	_ac_unit(kit, ctx, Vector3(6.35, B_DECK, 1854.2), PI)
	_ac_unit(kit, ctx, Vector3(-6.35, B_DECK, 1870.6), 0.0)
	_ac_unit(kit, ctx, Vector3(6.35, B_DECK, 1886.2), PI)
	_ac_unit(kit, ctx, Vector3(-6.35, B_DECK, 1902.0), 0.0)
	_cable_reel(kit, ctx, Vector3(-6.2, B_DECK, 1863.0), 0.85, 0.9)
	_cable_reel(kit, ctx, Vector3(6.1, B_DECK, 1879.6), 0.75, 0.8)
	_vent_stack(kit, ctx, Vector3(6.8, B_DECK, 1847.5), 1.8, 0.30)
	_vent_stack(kit, ctx, Vector3(6.8, B_DECK, 1863.2), 2.3, 0.34)
	_vent_stack(kit, ctx, Vector3(6.8, B_DECK, 1896.0), 1.6, 0.26)
	_crate_stack(kit, ctx, Vector3(-6.3, B_DECK, 1846.0))
	_crate_stack(kit, ctx, Vector3(-6.4, B_DECK, 1899.0))
	# Cable gantry across the east corridor (above head height).
	kit.box("steel_dark", Vector3(0.10, 0.10, 6.0), Vector3(6.9, B_DECK + 3.1, 1860.0), Basis.IDENTITY, C_METAL)
	for z in [1858.0, 1860.0, 1862.0]:
		kit.tube("steel_dark", Vector3(1.6, B_DECK + 3.1, z), Vector3(6.9, B_DECK + 3.1, z), 0.035, 6, C_METAL)
		kit.box("neon", Vector3(0.08, 0.08, 0.08), Vector3(1.6, B_DECK + 3.1, z), Basis.IDENTITY,
			Color(1.0, 0.5, 0.12, 0.55))
	# Turn arrows.
	_paint_chevron(kit, Vector3(4.55, B_DECK, 1857.0), 2.2, 1.4, Color(1.0, 0.72, 0.12, 1.0))
	_paint_chevron(kit, Vector3(-4.55, B_DECK, 1873.0), 2.2, 1.4, Color(1.0, 0.72, 0.12, 1.0))
	_paint_chevron(kit, Vector3(4.55, B_DECK, 1889.0), 2.2, 1.4, Color(1.0, 0.72, 0.12, 1.0))

	# ---- locked door + interior corridor ----
	_locked_door(kit, ctx)

	# ---- nav cutouts: solar arrays / cabinets / masts / AC / reels ----
	# NavField explicit mode does not turn solids into nav obstacles, so the
	# S-channel blockers are also registered as cutouts (surface_y = deck).
	for s in [
		{"x0": -7.3, "x1": 1.3, "z0": 1849.0, "z1": 1861.0, "h": 2.9},
		{"x0": -1.3, "x1": 7.3, "z0": 1865.0, "z1": 1877.0, "h": 2.9},
		{"x0": -7.3, "x1": 1.3, "z0": 1881.0, "z1": 1893.0, "h": 2.9},
		{"x0": -7.35, "x1": -6.05, "z0": 1843.18, "z1": 1844.03, "h": 1.9},
		{"x0": -7.28, "x1": -6.13, "z0": 1862.40, "z1": 1863.20, "h": 1.7},
		{"x0": 6.10, "x1": 7.30, "z0": 1862.58, "z1": 1863.43, "h": 1.8},
		{"x0": -7.45, "x1": -5.95, "z0": 1878.75, "z1": 1879.65, "h": 2.0},
		{"x0": 6.08, "x1": 7.33, "z0": 1893.80, "z1": 1894.60, "h": 1.85},
		{"x0": -7.45, "x1": -6.35, "z0": 1861.25, "z1": 1862.35, "h": 6.5},
		{"x0": 6.35, "x1": 7.45, "z0": 1878.25, "z1": 1879.35, "h": 5.2},
		{"x0": -7.45, "x1": -6.35, "z0": 1894.45, "z1": 1895.55, "h": 7.2},
		{"x0": 5.52, "x1": 7.18, "z0": 1853.67, "z1": 1854.73, "h": 1.48},
		{"x0": -7.18, "x1": -5.52, "z0": 1870.07, "z1": 1871.13, "h": 1.48},
		{"x0": 5.52, "x1": 7.18, "z0": 1885.67, "z1": 1886.73, "h": 1.48},
		{"x0": -7.18, "x1": -5.52, "z0": 1901.47, "z1": 1902.53, "h": 1.48},
		{"x0": -7.08, "x1": -5.32, "z0": 1862.12, "z1": 1863.88, "h": 1.9},
		{"x0": 5.32, "x1": 6.88, "z0": 1878.82, "z1": 1880.38, "h": 1.7},
		{"x0": 6.42, "x1": 7.18, "z0": 1847.12, "z1": 1847.88, "h": 1.9},
		{"x0": 6.42, "x1": 7.18, "z0": 1862.82, "z1": 1863.58, "h": 2.4},
		{"x0": 6.42, "x1": 7.18, "z0": 1895.65, "z1": 1896.35, "h": 1.7},
		{"x0": -7.08, "x1": -5.52, "z0": 1845.28, "z1": 1846.72, "h": 1.16},
		{"x0": -7.18, "x1": -5.62, "z0": 1898.28, "z1": 1899.72, "h": 1.16},
	]:
		_cutout(ctx, s["x0"], s["x1"], s["z0"], s["z1"], s["h"])

	# ---- combat anchors ----
	for p in [
		Vector3(0.0, B_DECK, 1842.0), Vector3(-2.8, B_DECK, 1844.0), Vector3(2.8, B_DECK, 1844.0),
		Vector3(4.4, B_DECK, 1852.0), Vector3(4.6, B_DECK, 1858.0), Vector3(3.2, B_DECK, 1855.0),
		Vector3(0.0, B_DECK, 1863.0), Vector3(-4.4, B_DECK, 1868.0), Vector3(-4.6, B_DECK, 1874.0),
		Vector3(-3.2, B_DECK, 1871.0), Vector3(0.0, B_DECK, 1879.0), Vector3(4.4, B_DECK, 1884.0),
		Vector3(4.6, B_DECK, 1890.0), Vector3(3.2, B_DECK, 1887.0), Vector3(0.0, B_DECK, 1908.0),
		Vector3(-3.0, B_DECK, 1912.0), Vector3(3.0, B_DECK, 1912.0),
	]:
		ctx.anchors.append((p + ctx.origin) * U)
	ctx.combat_spaces.append({
		"name": "parking_landing",
		"center": (Vector3(0.0, B_DECK, 1841.0) + ctx.origin) * U,
		"half": Vector2(7.2, 5.0) * U,
	})
	ctx.combat_spaces.append({
		"name": "turn_1", "center": (Vector3(4.4, B_DECK, 1855.0) + ctx.origin) * U,
		"half": Vector2(2.9, 6.0) * U,
	})
	ctx.combat_spaces.append({
		"name": "turn_2", "center": (Vector3(-4.4, B_DECK, 1871.0) + ctx.origin) * U,
		"half": Vector2(2.9, 6.0) * U,
	})
	ctx.combat_spaces.append({
		"name": "turn_3", "center": (Vector3(4.4, B_DECK, 1887.0) + ctx.origin) * U,
		"half": Vector2(2.9, 6.0) * U,
	})


# ============================================================================
#  连廊 —— 8×8 @76，两端敞开，顶棚 + 侧栏 + 灯带 + 支撑桁架。
# ============================================================================
static func _build_bridge(kit, ctx: Dictionary) -> void:
	kit.set_zone("X")
	_solid(ctx, BR_CX - BR_HX, BR_CX + BR_HX, BR_TOP - 0.55, BR_TOP, BR_CZ - BR_HZ, BR_CZ + BR_HZ, true)
	_platform(ctx, BR_CX, BR_CZ, BR_HX, BR_HZ, BR_TOP)

	# Floor slab + grating.
	_fbox(kit, "metal_dark", BR_CX - BR_HX, BR_CX + BR_HX, BR_TOP - 0.55, BR_TOP - 0.10,
		BR_CZ - BR_HZ, BR_CZ + BR_HZ, C_DARK)
	_fbox(kit, "metal_dark", BR_CX - BR_HX + 0.12, BR_CX + BR_HX - 0.12, BR_TOP - 0.10, BR_TOP,
		BR_CZ - BR_HZ + 0.12, BR_CZ + BR_HZ - 0.12, C_DARK)
	for i in 15:
		var z := BR_CZ - BR_HZ + 0.5 + float(i) * 0.5
		_fbox(kit, "rubber", BR_CX - BR_HX + 0.15, BR_CX + BR_HX - 0.15, BR_TOP + 0.002, BR_TOP + 0.008,
			z - 0.035, z + 0.035, Color(0.8, 0.8, 0.8))
		_fbox(kit, "steel_dark", BR_CX - 0.55, BR_CX + 0.55, BR_TOP + 0.009, BR_TOP + 0.013,
			z - 0.06, z + 0.06, C_METAL)
	_fbox(kit, "paint_white", -0.06, 0.06, BR_TOP + 0.01, BR_TOP + 0.018,
		BR_CZ - BR_HZ + 0.2, BR_CZ + BR_HZ - 0.2, C_PAINT_W)

	# Under-truss.
	_fbox(kit, "steel_dark", BR_CX - BR_HX, BR_CX + BR_HX, BR_TOP - 0.95, BR_TOP - 0.55,
		BR_CZ - 0.18, BR_CZ + 0.18, C_METAL)
	for sx in [-1.0, 1.0]:
		_fbox(kit, "steel_dark", sx * (BR_HX - 0.22) - 0.12, sx * (BR_HX - 0.22) + 0.12,
			BR_TOP - 1.1, BR_TOP - 0.55, BR_CZ - BR_HZ, BR_CZ + BR_HZ, C_METAL)
		for i in 4:
			var z := BR_CZ - BR_HZ + 0.6 + float(i) * 2.0
			kit.tube("steel_dark", Vector3(sx * (BR_HX - 0.3), BR_TOP - 0.55, z),
				Vector3(sx * 0.5, BR_TOP - 1.9, z + 1.0), 0.07, 8, C_METAL)
			kit.tube("steel_dark", Vector3(sx * (BR_HX - 0.3), BR_TOP - 0.55, z + 1.0),
				Vector3(sx * 0.5, BR_TOP - 1.9, z), 0.07, 8, C_METAL)
	# Support pylons and cross braces down to street level (76 m).
	for sx in [-1.0, 1.0]:
		kit.box("steel_dark", Vector3(0.55, BR_TOP - 0.9, 0.55), Vector3(sx * 2.9, (BR_TOP - 0.9) * 0.5, BR_CZ),
			Basis.IDENTITY, C_METAL)
		kit.box("concrete_dark", Vector3(0.8, 0.7, 0.8), Vector3(sx * 2.9, 0.35, BR_CZ), Basis.IDENTITY, C_CONC)
		for y in [18.0, 36.0, 54.0]:
			kit.tube("steel_dark", Vector3(sx * 2.9, y, BR_CZ),
				Vector3(sx * (BR_HX - 0.2), BR_TOP - 1.2, BR_CZ), 0.09, 8, C_METAL)
			kit.tube("steel_dark", Vector3(sx * 2.9, y + 8.0, BR_CZ),
				Vector3(sx * (BR_HX - 0.2), BR_TOP - 1.2, BR_CZ), 0.07, 8, C_METAL)

	# Side glass rails + posts (open at both z ends).
	for sx in [-1.0, 1.0]:
		_railing(kit, ctx, Vector2(sx * (BR_HX - 0.10), BR_CZ - BR_HZ + 0.1),
			Vector2(sx * (BR_HX - 0.10), BR_CZ + BR_HZ - 0.1), BR_TOP, 1.15,
			Vector2(-sx, 0), true, Color(0.3, 0.9, 1.0, 0.75))
		_fbox(kit, "glass_rail", sx * (BR_HX - 0.10) - 0.025, sx * (BR_HX - 0.10) + 0.025,
			BR_TOP + 0.12, BR_TOP + 1.05, BR_CZ - BR_HZ + 0.2, BR_CZ + BR_HZ - 0.2, Color.WHITE)

	# Roof canopy: 4 corner posts + open side mullions, deep fascia, neon underside, raised at 80.5.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_fbox(kit, "steel", sx * (BR_HX - 0.32) - 0.11, sx * (BR_HX - 0.32) + 0.11,
				BR_TOP, BR_ROOF - 0.25, BR_CZ + sz * (BR_HZ - 0.32) - 0.11, BR_CZ + sz * (BR_HZ - 0.32) + 0.11, C_METAL)
		for mz in [BR_CZ - 2.2, BR_CZ, BR_CZ + 2.2]:
			_fbox(kit, "steel_dark", sx * (BR_HX - 0.32) - 0.05, sx * (BR_HX - 0.32) + 0.05,
				BR_TOP + 1.15, BR_ROOF - 0.25, mz - 0.05, mz + 0.05, C_METAL)
		_fbox(kit, "steel_dark", sx * (BR_HX - 0.32) - 0.07, sx * (BR_HX - 0.32) + 0.07,
			BR_ROOF - 0.42, BR_ROOF - 0.25, BR_CZ - BR_HZ + 0.3, BR_CZ + BR_HZ - 0.3, C_DARK)
	_fbox(kit, "metal", -BR_HX - 0.35, BR_HX + 0.35, BR_ROOF - 0.25, BR_ROOF, BR_CZ - BR_HZ - 0.35, BR_CZ + BR_HZ + 0.35, C_METAL)
	_fbox(kit, "metal_dark", -BR_HX + 0.1, BR_HX - 0.1, BR_ROOF - 0.42, BR_ROOF - 0.25,
		BR_CZ - BR_HZ + 0.1, BR_CZ + BR_HZ - 0.1, C_DARK)
	for z in [BR_CZ - 3.1, BR_CZ - 1.0, BR_CZ + 1.0, BR_CZ + 3.1]:
		kit.box("lamp", Vector3(3.8, 0.07, 0.18), Vector3(0.0, BR_ROOF - 0.46, z), Basis.IDENTITY,
			Color(0.75, 0.9, 1.0, 0.9))
		kit.box("metal_dark", Vector3(4.2, 0.12, 0.30), Vector3(0.0, BR_ROOF - 0.38, z), Basis.IDENTITY, C_DARK)
	# Edge neon strips.
	for sx in [-1.0, 1.0]:
		kit.box("neon", Vector3(0.05, 0.04, BR_HZ * 2.0 - 0.3), Vector3(sx * (BR_HX - 0.03), BR_TOP + 0.03, BR_CZ),
			Basis.IDENTITY, Color(0.2, 0.80, 1.0, 0.45))
	kit.box("neon", Vector3(7.4, 0.05, 0.05), Vector3(0.0, BR_ROOF - 0.08, BR_CZ - BR_HZ - 0.18),
		Basis.IDENTITY, Color(0.25, 0.8, 1.0, 0.55))
	kit.box("neon", Vector3(7.4, 0.05, 0.05), Vector3(0.0, BR_ROOF - 0.08, BR_CZ + BR_HZ + 0.18),
		Basis.IDENTITY, Color(0.25, 0.8, 1.0, 0.45))
	# Support cables to B/C (above the jump arcs).
	_cable(kit, Vector3(-BR_HX, BR_ROOF - 0.1, BR_CZ + 2.6), Vector3(B_TOWER_X0 + 0.3, 82.5, 1920.0), 0.06, 7)
	_cable(kit, Vector3(BR_HX, BR_ROOF - 0.1, BR_CZ + 2.6), Vector3(C_CX - 13.0, 83.0, C_Z0 + 1.0), 0.06, 7)
	_cable(kit, Vector3(-BR_HX, BR_ROOF - 0.1, BR_CZ - 2.6), Vector3(-11.0, 82.5, 1948.0), 0.05, 7)
	# Far-end portal frame (frames the next roof, keeps the exit readable).
	for sx in [-1.0, 1.0]:
		_fbox(kit, "steel_dark", sx * 3.86 - 0.14, sx * 3.86 + 0.14, BR_TOP, 79.85,
			BR_CZ + BR_HZ - 0.10, BR_CZ + BR_HZ + 0.22, C_METAL)
		_solid(ctx, sx * 3.86 - 0.14, sx * 3.86 + 0.14, BR_TOP, 79.85,
			BR_CZ + BR_HZ - 0.10, BR_CZ + BR_HZ + 0.22, false)
	_fbox(kit, "steel_dark", -4.0, 4.0, 79.60, 79.95, BR_CZ + BR_HZ - 0.10, BR_CZ + BR_HZ + 0.22, C_METAL)
	kit.box("neon", Vector3(7.6, 0.035, 0.035), Vector3(0.0, 79.58, BR_CZ + BR_HZ + 0.25), Basis.IDENTITY,
		Color(0.2, 0.82, 1.0, 0.45))


# ============================================================================
#  C 楼 —— 40×40 @77，居民楼，屋顶设备/停机坪/栏杆/天线，河侧可俯瞰。
# ============================================================================
static func _build_c(kit, ctx: Dictionary) -> void:
	kit.set_zone("C")
	_solid(ctx, C_CX - C_HX, C_CX + C_HX, 0.0, C_TOP, C_Z0, C_Z1, true)
	_platform(ctx, C_CX, C_CZ, C_HX, C_HZ, C_TOP)

	# Façades (recess north curtain by 0.30 m so mullions/spandrels/pilasters stay <= C_Z1).
	var c_curtain_z1 := C_Z1 - 0.30
	_curtain(kit, "facade_res", Vector3(-C_HX, 0, c_curtain_z1), Vector3(C_HX, 0, c_curtain_z1),
		0.0, C_TOP, Vector3(0, 0, 1), 2.55, 3.1, C_CONC_WARM)
	_curtain(kit, "facade_res", Vector3(C_HX, 0, C_Z0), Vector3(-C_HX, 0, C_Z0),
		0.0, C_TOP, Vector3(0, 0, -1), 2.55, 3.1, C_CONC_WARM)
	_curtain(kit, "facade_res", Vector3(C_HX, 0, c_curtain_z1), Vector3(C_HX, 0, C_Z0),
		0.0, C_TOP, Vector3(1, 0, 0), 2.55, 3.1, C_CONC_WARM)
	_curtain(kit, "facade_res", Vector3(-C_HX, 0, C_Z0), Vector3(-C_HX, 0, c_curtain_z1),
		0.0, C_TOP, Vector3(-1, 0, 0), 2.55, 3.1, C_CONC_WARM)
	# Roof slab + cornice (flush at C_Z1 on the north river side).
	_fbox(kit, "roof", C_CX - C_HX - 0.35, C_CX + C_HX + 0.35, C_TOP - 0.40, C_TOP,
		C_Z0 - 0.35, C_Z1, C_CONC_WARM)
	_fbox(kit, "concrete_dark", C_CX - C_HX - 0.45, C_CX + C_HX + 0.45, C_TOP - 0.75, C_TOP - 0.40,
		C_Z0 - 0.45, C_Z1, C_CONC_WARM)
	# North-facing river-side balconies removed so Building C stays strictly <= C_Z1 (1988.0 m).
	# Facade neon corner strips.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("neon", Vector3(0.08, 58.0, 0.08),
				Vector3(sx * (C_HX - 0.12), 44.0, C_CZ + sz * (C_HZ - 0.12)),
				Basis.IDENTITY, Color(0.9, 0.3, 0.6, 0.42) if sx * sz > 0 else Color(0.18, 0.8, 1.0, 0.42))
	# Roof-edge LED strip.
	for sx in [-1.0, 1.0]:
		kit.box("neon", Vector3(0.06, 0.06, C_HZ * 2.0 - 0.6), Vector3(sx * (C_HX - 0.01), C_TOP + 0.03, C_CZ),
			Basis.IDENTITY, Color(0.2, 0.85, 1.0, 0.7))
	kit.box("neon", Vector3(C_HX * 2.0 - 0.6, 0.06, 0.06), Vector3(0.0, C_TOP + 0.03, C_Z0 + 0.01),
		Basis.IDENTITY, Color(1.0, 0.55, 0.2, 0.7))

	# Parapets: near edge opening x -4..4, sides full, river edge low curb + glass.
	_parapet_z(kit, ctx, C_Z0 + 0.20, -C_HX, -4.0, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0)
	_parapet_z(kit, ctx, C_Z0 + 0.20, 4.0, C_HX, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0)
	_parapet_x(kit, ctx, -C_HX + 0.20, C_Z0 + 0.3, C_Z1 - 0.3, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0)
	_parapet_x(kit, ctx, C_HX - 0.20, C_Z0 + 0.3, C_Z1 - 0.3, C_TOP, 1.05, 0.35, C_CONC_WARM, -1.0)
	# River edge: 0.42 m curb all across, glass balustrade except the centre jump window.
	_fbox(kit, "concrete_dark", -C_HX, C_HX, C_TOP, C_TOP + 0.42, C_Z1 - 0.42, C_Z1 - 0.10, C_CONC)
	for x0x1 in [[-C_HX + 0.2, -6.0], [6.0, C_HX - 0.2]]:
		_railing(kit, ctx, Vector2(x0x1[0], C_Z1 - 0.26), Vector2(x0x1[1], C_Z1 - 0.26),
			C_TOP + 0.42, 0.85, Vector2(0, -1), true, Color(0.35, 0.85, 1.0, 0.65))
		_fbox(kit, "glass_rail", x0x1[0] + 0.15, x0x1[1] - 0.15, C_TOP + 0.45, C_TOP + 1.12,
			C_Z1 - 0.30, C_Z1 - 0.24, Color.WHITE)
	# Landing hazard zone.
	_fbox(kit, "paint_yellow", -4.0, 4.0, C_TOP + 0.008, C_TOP + 0.016, C_Z0 + 0.55, C_Z0 + 0.95, C_PAINT_Y)
	for i in 9:
		var x := -3.6 + float(i) * 0.9
		_fbox(kit, "rubber", x - 0.18, x + 0.18, C_TOP + 0.017, C_TOP + 0.023,
			C_Z0 + 0.56, C_Z0 + 0.94, Color(0.8, 0.8, 0.8))
	# Center guidance line and helipad.
	_fbox(kit, "paint_white", -0.07, 0.07, C_TOP + 0.010, C_TOP + 0.018, C_Z0 + 2.0, C_Z1 - 2.0, C_PAINT_W)
	_helipad(kit, ctx, Vector3(10.0, C_TOP, 1971.0), 5.6)
	# HVAC, tank, penthouse, antenna.
	_hvac(kit, ctx, Vector3(-13.0, C_TOP, 1979.0), 2, 0.15)
	_water_tank(kit, ctx, Vector3(-14.0, C_TOP, 1957.0), 2.1, 3.1)
	_machine_room(kit, ctx, Vector3(-10.5, C_TOP, 1951.5), Vector3(5.2, 3.2, 4.2))
	_antenna_mast(kit, ctx, Vector3(14.5, C_TOP, 1982.5), 9.0, true)
	_c_roof_detail(kit, ctx)
	# Roof hatch, vents, cable tray, drains.
	_fbox(kit, "concrete_dark", 6.4, 8.2, C_TOP, C_TOP + 0.36, 1952.0, 1953.8, C_CONC)
	_fbox(kit, "metal", 6.55, 8.05, C_TOP + 0.36, C_TOP + 0.42, 1952.15, 1953.65, C_METAL)
	for p in [Vector2(-18.7, 1950.2), Vector2(18.7, 1950.2), Vector2(-18.7, 1986.4), Vector2(18.7, 1986.4)]:
		kit.cyl("metal_dark", 0.32, 0.32, 0.05, Vector3(p.x, C_TOP + 0.03, p.y), Basis.IDENTITY, 16, C_DARK)
		kit.cyl("rubber", 0.21, 0.21, 0.06, Vector3(p.x, C_TOP + 0.06, p.y), Basis.IDENTITY, 16, Color(0.8, 0.8, 0.8))
	# Puddles.
	for p in [Vector3(-6.0, C_TOP + 0.012, 1958.0), Vector3(6.0, C_TOP + 0.012, 1966.0),
			Vector3(-9.0, C_TOP + 0.012, 1982.0), Vector3(2.5, C_TOP + 0.012, 1981.0),
			Vector3(13.0, C_TOP + 0.012, 1956.0)]:
		_puddle(kit, p, Vector2(2.4, 1.5), 0.55)
	# Additional foreground clutter along the side edges (center path stays clear).
	for sx in [-1.0, 1.0]:
		_cabinet(kit, ctx, Vector3(sx * 8.4, C_TOP, 1970.0), Vector3(1.4, 1.9, 0.9), 0.0)
		_crate_stack(kit, ctx, Vector3(sx * 8.2, C_TOP, 1982.0))
		_vent_stack(kit, ctx, Vector3(sx * 12.6, C_TOP, 1974.0), 1.4, 0.28)
	# Barrels / cable reels by the west edge.
	for i in 3:
		kit.cyl("rust", 0.32, 0.32, 0.95, Vector3(-17.0 + float(i) * 0.8, C_TOP + 0.48, 1980.0),
			Basis.IDENTITY, 14, C_CONC)
		kit.box("paint_yellow", Vector3(0.55, 0.08, 0.02), Vector3(-17.0 + float(i) * 0.8, C_TOP + 0.72, 1980.3),
			Basis.IDENTITY, C_PAINT_Y)
	# Windsock near the river edge.
	kit.tube("steel_dark", Vector3(17.8, C_TOP, 1986.4), Vector3(17.8, C_TOP + 4.4, 1986.4), 0.06, 8, C_METAL)
	kit.cyl("paint_red", 0.30, 0.10, 0.75, Vector3(17.8, C_TOP + 4.1, 1986.9),
		Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), 12, Color.WHITE)
	kit.cyl("paint_white", 0.28, 0.08, 0.35, Vector3(17.8, C_TOP + 4.1, 1987.3),
		Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), 12, Color.WHITE)
	# River-edge amber marker lights (outside the open jump window).
	for x in [-18.0, -15.0, -12.0, -9.0, 9.0, 12.0, 15.0, 18.0]:
		kit.box("lamp", Vector3(0.12, 0.10, 0.12), Vector3(x, C_TOP + 0.48, C_Z1 - 0.24), Basis.IDENTITY,
			Color(1.0, 0.55, 0.20, 0.65))
	# More rooftop machinery flanking the central path.
	_ac_unit(kit, ctx, Vector3(6.6, C_TOP, 1963.0), PI)
	_ac_unit(kit, ctx, Vector3(-6.6, C_TOP, 1962.0), 0.0)
	_ac_unit(kit, ctx, Vector3(6.4, C_TOP, 1982.0), PI)
	_fbox(kit, "metal_dark", 16.4, 18.2, C_TOP, C_TOP + 2.3, 1957.8, 1959.4, C_DARK)
	_louver_panel(kit, Vector3(16.4, C_TOP + 1.1, 1958.6), Vector2(1.4, 1.1), Vector3(-1, 0, 0),
		Color(1.0, 0.5, 0.16, 0.6))
	kit.box("neon", Vector3(0.05, 0.05, 7.0), Vector3(18.17, C_TOP + 0.65, 1976.0), Basis.IDENTITY,
		Color(0.95, 0.35, 0.2, 0.5))
	kit.box("neon", Vector3(0.05, 0.05, 7.0), Vector3(18.17, C_TOP + 6.05, 1976.0), Basis.IDENTITY,
		Color(0.2, 0.85, 1.0, 0.5))
	_aviation_light(kit, Vector3(18.1, C_TOP + 5.6, 1976.0))
	# Near-face top-floor window bank (visible through the bridge portal).
	for i in 4:
		var wx := -3.6 + float(i) * 2.4
		_fbox(kit, "glass_warm", wx - 0.9, wx + 0.9, 73.4, 76.4, C_Z0 - 0.10, C_Z0 - 0.04, Color.WHITE)
		_fbox(kit, "metal", wx - 1.0, wx + 1.0, 73.3, 73.5, C_Z0 - 0.12, C_Z0 - 0.02, C_METAL)
		_fbox(kit, "metal", wx - 1.0, wx + 1.0, 76.4, 76.55, C_Z0 - 0.12, C_Z0 - 0.02, C_METAL)
		_fbox(kit, "metal", wx - 1.0, wx - 0.88, 73.4, 76.5, C_Z0 - 0.12, C_Z0 - 0.02, C_METAL)
		_fbox(kit, "metal", wx + 0.88, wx + 1.0, 73.4, 76.5, C_Z0 - 0.12, C_Z0 - 0.02, C_METAL)
	_fbox(kit, "metal_dark", -4.9, 4.9, 76.55, 76.75, C_Z0 - 0.30, C_Z0 + 0.05, C_DARK)
	# Near-face sign (seen from the skybridge).
	_wall_sign(kit, Vector3(0.0, 70.5, C_Z0 - 0.12), Vector2(15.0, 5.0),
		Vector3(0, 0, -1), Color(1.0, 0.55, 0.22, 0.9), Color(0.2, 0.85, 1.0, 0.9))
	# Aviation lights.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_aviation_light(kit, Vector3(sx * (C_HX - 0.7), C_TOP + 1.15, C_CZ + sz * (C_HZ - 0.7)))



# ============================================================================
#  构件 / 细节
# ============================================================================
static func _fbox(kit, mat: String, x0: float, x1: float, y0: float, y1: float,
		z0: float, z1: float, col := Color.WHITE) -> void:
	# Deck paint is a film, not a slab: keep the top face and thin it to 4 mm so
	# it stops reading as a floating plate at grazing angles.
	if mat.begins_with("paint"):
		y0 = maxf(y0, y1 - 0.004)
	var size := Vector3(x1 - x0, y1 - y0, z1 - z0)
	if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return
	kit.box(mat, size, Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Basis.IDENTITY, col)


static func _band(kit, mat: String, x0: float, x1: float, y0: float, y1: float,
		z0: float, z1: float, col := Color.WHITE) -> void:
	_fbox(kit, mat, x0, x1, y0, y1, z0, z1, col)


## Flat façade: a wall slab plus protruding mullions and spandrel bands.
## a/b are on the exterior plane at any y; the slab grows inward (-out_n).
static func _curtain(kit, mat: String, a: Vector3, b: Vector3, y0: float, y1: float,
		out_n: Vector3, bay: float, floor_h: float, col := Color.WHITE) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.01 or y1 <= y0:
		return
	var dir := d / length
	var thickness := 0.65
	var mid := (a + b) * 0.5 - out_n * thickness * 0.5
	mid.y = (y0 + y1) * 0.5
	var size := Vector3.ZERO
	if absf(dir.x) > absf(dir.z):
		size = Vector3(length, y1 - y0, thickness)
	else:
		size = Vector3(thickness, y1 - y0, length)
	kit.box(mat, size, mid, Basis.IDENTITY, col)
	# Vertical mullions on the outer plane.
	var count := maxi(2, int(round(length / bay)))
	for i in count + 1:
		var t := float(i) / float(count)
		var p := a.lerp(b, t) + out_n * 0.09
		p.y = (y0 + y1) * 0.5
		var msize := Vector3(0.16, y1 - y0, 0.20) if absf(dir.x) > absf(dir.z) else Vector3(0.20, y1 - y0, 0.16)
		kit.box("metal_dark", msize, p, Basis.IDENTITY, C_DARK)
	# Horizontal spandrel bands.
	var floors := maxi(1, int(floor((y1 - y0) / floor_h)))
	for f in floors:
		var y := y0 + float(f) * floor_h
		var p2 := (a + b) * 0.5 + out_n * 0.07
		p2.y = y
		var bsize := Vector3(length, 0.18, 0.14) if absf(dir.x) > absf(dir.z) else Vector3(0.14, 0.18, length)
		kit.box("concrete_dark", bsize, p2, Basis.IDENTITY, C_CONC)
	# Edge pilasters.
	for p3: Vector3 in [a, b]:
		var q := p3 + out_n * 0.06
		q.y = (y0 + y1) * 0.5
		var qsize := Vector3(0.45, y1 - y0, 0.45)
		kit.box("concrete_dark", qsize, q, Basis.IDENTITY, C_CONC)


static func _parapet_x(kit, ctx: Dictionary, x: float, z0: float, z1: float,
		base: float, h: float, t: float, col: Color, inward_x: float) -> void:
	_fbox(kit, "concrete", x - t * 0.5, x + t * 0.5, base, base + h, z0, z1, col)
	_fbox(kit, "metal", x - t * 0.5 - 0.04, x + t * 0.5 + 0.04, base + h, base + h + 0.08, z0, z1, C_METAL)
	_solid(ctx, x - t * 0.5, x + t * 0.5, base, base + h, z0, z1, false)
	ctx.walls.append(_wall_units(x, z0, x, z1, base, base + h, Vector2(inward_x, 0.0), ctx))
	# Outside neon line.
	kit.box("neon", Vector3(0.035, 0.035, z1 - z0), Vector3(x - inward_x * (t * 0.5 + 0.02), base + h + 0.05, (z0 + z1) * 0.5),
		Basis.IDENTITY, Color(0.2, 0.8, 1.0, 0.55))


static func _parapet_z(kit, ctx: Dictionary, z: float, x0: float, x1: float,
		base: float, h: float, t: float, col: Color, inward_z: float) -> void:
	_fbox(kit, "concrete", x0, x1, base, base + h, z - t * 0.5, z + t * 0.5, col)
	_fbox(kit, "metal", x0, x1, base + h, base + h + 0.08, z - t * 0.5 - 0.04, z + t * 0.5 + 0.04, C_METAL)
	_solid(ctx, x0, x1, base, base + h, z - t * 0.5, z + t * 0.5, false)
	ctx.walls.append(_wall_units(x0, z, x1, z, base, base + h, Vector2(0.0, inward_z), ctx))
	kit.box("neon", Vector3(x1 - x0, 0.035, 0.035), Vector3((x0 + x1) * 0.5, base + h + 0.05, z - inward_z * (t * 0.5 + 0.02)),
		Basis.IDENTITY, Color(0.2, 0.8, 1.0, 0.55))


static func _parapet_rect(kit, ctx: Dictionary, x0: float, x1: float, z0: float, z1: float,
		base: float, h: float, t: float, col: Color, neon: bool) -> void:
	_parapet_x(kit, ctx, x0 + t * 0.5, z0, z1, base, h, t, col, 1.0)
	_parapet_x(kit, ctx, x1 - t * 0.5, z0, z1, base, h, t, col, -1.0)
	_parapet_z(kit, ctx, z0 + t * 0.5, x0, x1, base, h, t, col, 1.0)
	_parapet_z(kit, ctx, z1 - t * 0.5, x0, x1, base, h, t, col, -1.0)


static func _railing(kit, ctx: Dictionary, a: Vector2, b: Vector2, base: float, h: float,
		inward: Vector2, glass: bool, neon_col: Color) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.1:
		return
	var dir := d / length
	# Solid + wall for player collision.
	var t := 0.16
	var x0 := minf(a.x, b.x) - t * 0.5
	var x1 := maxf(a.x, b.x) + t * 0.5
	var z0 := minf(a.y, b.y) - t * 0.5
	var z1 := maxf(a.y, b.y) + t * 0.5
	_solid(ctx, x0, x1, base, base + h, z0, z1, false)
	ctx.walls.append(_wall_units(a.x, a.y, b.x, b.y, base, base + h, inward, ctx))
	# Posts + top rail.
	var n := maxi(2, int(round(length / 2.1)))
	for i in n + 1:
		var t2 := float(i) / float(n)
		var p := a.lerp(b, t2)
		kit.box("steel_dark", Vector3(0.09, h, 0.09), Vector3(p.x, base + h * 0.5, p.y), Basis.IDENTITY, C_METAL)
	var mid := (a + b) * 0.5
	var yaw := atan2(-dir.y, dir.x)
	kit.box("steel", Vector3(length, 0.08, 0.10), Vector3(mid.x, base + h - 0.04, mid.y),
		Basis(Vector3.UP, yaw), C_METAL)
	kit.box("steel", Vector3(length, 0.05, 0.07), Vector3(mid.x, base + 0.42, mid.y),
		Basis(Vector3.UP, yaw), C_METAL)
	if glass:
		kit.box("glass_rail", Vector3(length - 0.2, h - 0.35, 0.03),
			Vector3(mid.x, base + (h - 0.35) * 0.5 + 0.18, mid.y), Basis(Vector3.UP, yaw), Color.WHITE)
	else:
		for i in n:
			var t3 := (float(i) + 0.5) / float(n)
			var p2 := a.lerp(b, t3)
			kit.box("steel_dark", Vector3(0.05, h - 0.35, 0.05), Vector3(p2.x, base + (h - 0.35) * 0.5 + 0.18, p2.y),
				Basis.IDENTITY, C_METAL)
	kit.box("neon", Vector3(length - 0.15, 0.035, 0.035),
		Vector3(mid.x, base + h + 0.025, mid.y), Basis(Vector3.UP, yaw), neon_col)


static func _wall_units(ax: float, az: float, bx: float, bz: float, y0: float, y1: float,
		n: Vector2, ctx: Dictionary) -> Dictionary:
	var o: Vector3 = ctx.origin
	return {
		"a": (Vector2(ax, az) + Vector2(o.x, o.z)) * U,
		"b": (Vector2(bx, bz) + Vector2(o.x, o.z)) * U,
		"base_y": (y0 + o.y) * U,
		"h": (y1 + o.y) * U,
		"n": n,
	}


# ------------------------------------------------------------------ props
static func _machine_room(kit, ctx: Dictionary, base: Vector3, size: Vector3) -> void:
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	var top := base.y + size.y
	var roof := top + 0.22
	_solid(ctx, x0, x1, base.y, roof, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, roof)
	_fbox(kit, "concrete_dark", x0, x1, base.y, top, z0, z1, C_CONC)
	_fbox(kit, "roof", x0 - 0.2, x1 + 0.2, top, top + 0.22, z0 - 0.2, z1 + 0.2, C_CONC_COOL)
	_fbox(kit, "metal_dark", x0 - 0.1, x1 + 0.1, top - 0.5, top, z0 - 0.1, z1 + 0.1, C_DARK)
	# Door with louvers and a small lamp on the +Z face.
	_fbox(kit, "metal", base.x - 0.7, base.x + 0.7, base.y, base.y + 2.2, z1, z1 + 0.08, C_METAL)
	for i in 7:
		_fbox(kit, "metal_dark", base.x - 0.58, base.x + 0.58, base.y + 0.25 + float(i) * 0.25, base.y + 0.33 + float(i) * 0.25,
			z1 + 0.09, z1 + 0.12, C_DARK)
	_fbox(kit, "paint_yellow", base.x - 0.9, base.x + 0.9, base.y, base.y + 0.05, z1 + 0.10, z1 + 0.55, C_PAINT_Y)
	kit.box("lamp", Vector3(0.35, 0.10, 0.16), Vector3(base.x, base.y + 2.55, z1 + 0.18), Basis.IDENTITY,
		Color(1.0, 0.75, 0.45, 0.8))
	# Vent hood + roof unit.
	_fbox(kit, "metal_dark", x1 - 1.5, x1 - 0.5, top + 0.22, top + 0.7, z0 + 0.5, z0 + 1.5, C_DARK)
	kit.cyl("metal", 0.28, 0.28, 0.18, Vector3(x1 - 1.0, top + 0.78, z0 + 1.0), Basis.IDENTITY, 14, C_METAL)
	# Downpipe.
	kit.tube("metal_dark", Vector3(x0 + 0.2, base.y, z1 + 0.06), Vector3(x0 + 0.2, base.y + size.y - 0.2, z1 + 0.06), 0.06, 8, C_DARK)


static func _hvac(kit, ctx: Dictionary, base: Vector3, count: int, phase: float) -> void:
	for i in count:
		var w := 3.2 - float(i) * 0.45
		var d := 2.05 - float(i) * 0.2
		var h := 1.55 + float(i) * 0.1
		var cx := base.x + (float(i) - 0.5) * 3.9
		var cz := base.z + float(i) * 0.9 * signf(sin(phase + 0.7))
		var x0 := cx - w * 0.5
		var x1 := cx + w * 0.5
		var z0 := cz - d * 0.5
		var z1 := cz + d * 0.5
		_solid(ctx, x0, x1, base.y, base.y + h + 0.13, z0, z1, true)
		_platform_box(ctx, x0, x1, z0, z1, base.y + h + 0.13)
		_fbox(kit, "concrete_dark", x0 - 0.25, x1 + 0.25, base.y, base.y + 0.22, z0 - 0.25, z1 + 0.25, C_CONC)
		_fbox(kit, "metal", x0, x1, base.y + 0.22, base.y + h, z0, z1, C_METAL)
		_fbox(kit, "metal_dark", x0 - 0.03, x1 + 0.03, base.y + h, base.y + h + 0.06, z0 - 0.03, z1 + 0.03, C_DARK)
		# Fan grilles on the top and a louver panel on one side.
		for fx in [-0.7, 0.7]:
			kit.cyl("metal_dark", 0.42, 0.42, 0.07, Vector3(cx + fx, base.y + h + 0.08, cz), Basis.IDENTITY, 18, C_DARK)
			for k in 6:
				var a := TAU * float(k) / 6.0
				kit.box("steel_dark", Vector3(0.5, 0.03, 0.05),
					Vector3(cx + fx, base.y + h + 0.13, cz) + Vector3(cos(a) * 0.22, 0.0, sin(a) * 0.22),
					Basis(Vector3.UP, a), C_METAL)
		for j in 6:
			_fbox(kit, "metal_dark", x0 - 0.02, x0 + 0.01, base.y + 0.38 + float(j) * 0.13,
				base.y + 0.44 + float(j) * 0.13, z0 + 0.16, z1 - 0.16, C_DARK)
		kit.box("paint_yellow", Vector3(0.5, 0.16, 0.02), Vector3(x1 - 0.5, base.y + h - 0.35, z1 + 0.02),
			Basis.IDENTITY, C_PAINT_Y)
		# status lamp + soft contact darkening so the unit reads at night
		kit.box("lamp", Vector3(0.10, 0.06, 0.04), Vector3(x1 - 0.35, base.y + h - 0.16, z1 + 0.03),
			Basis.IDENTITY, Color(0.35, 0.90, 1.0, 0.9))
		kit.disc("ao", maxf(w, d) * 0.62, Vector3(cx, base.y + 0.004, cz), 18, Color(1, 1, 1, 0.9))
		_fbox(kit, "steel", x0 + 0.25, x0 + 0.31, base.y, base.y + h, z1 - 0.1, z1 + 0.02, C_METAL)


static func _water_tank(kit, ctx: Dictionary, base: Vector3, radius: float, height: float) -> void:
	var legs := 0.85
	_cover(ctx, base.x, base.y, base.z, radius * 0.85, height + legs, true)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var p := Vector3(base.x + sx * radius * 0.62, base.y, base.z + sz * radius * 0.62)
			kit.tube("steel_dark", p, p + Vector3(0, legs, 0), 0.10, 8, C_METAL)
			kit.box("concrete_dark", Vector3(0.45, 0.14, 0.45), p + Vector3(0, 0.07, 0), Basis.IDENTITY, C_CONC)
	kit.cyl("steel_dark", radius, radius, height, Vector3(base.x, base.y + legs + height * 0.5, base.z),
		Basis.IDENTITY, 24, C_METAL)
	kit.cyl("metal", radius + 0.06, radius + 0.06, 0.12, Vector3(base.x, base.y + legs + height - 0.05, base.z),
		Basis.IDENTITY, 24, C_METAL)
	kit.cyl("concrete_dark", 0.32, 0.32, 0.22, Vector3(base.x, base.y + legs + height + 0.13, base.z),
		Basis.IDENTITY, 14, C_CONC)
	# Banding hoops.
	for i in 4:
		var y := base.y + legs + 0.25 + float(i) * (height - 0.4) / 3.0
		kit.cyl("metal_dark", radius + 0.03, radius + 0.03, 0.07, Vector3(base.x, y, base.z), Basis.IDENTITY, 24, C_DARK)
	# Ladder + downpipe.
	for i in 7:
		kit.box("steel_dark", Vector3(0.06, 0.05, 0.34), Vector3(base.x + radius + 0.10, base.y + legs + 0.25 + float(i) * 0.32, base.z),
			Basis.IDENTITY, C_METAL)
	for sx in [-1.0, 1.0]:
		kit.tube("steel_dark", Vector3(base.x + radius + 0.10 + sx * 0.15, base.y + legs,
			base.z), Vector3(base.x + radius + 0.10 + sx * 0.15, base.y + legs + height, base.z), 0.035, 6, C_METAL)
	kit.tube("metal_dark", Vector3(base.x - radius * 0.7, base.y + legs, base.z + radius), Vector3(base.x - radius * 0.7, base.y + 0.1, base.z + radius), 0.07, 8, C_DARK)


static func _antenna_mast(kit, ctx: Dictionary, base: Vector3, height: float, lattice: bool) -> void:
	_solid(ctx, base.x - 0.55, base.x + 0.55, base.y, base.y + 0.6, base.z - 0.55, base.z + 0.55, false)
	_fbox(kit, "concrete_dark", base.x - 0.55, base.x + 0.55, base.y, base.y + 0.55, base.z - 0.55, base.z + 0.55, C_CONC)
	if lattice:
		var r := 0.55
		var segs := maxi(4, int(height / 1.4))
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				kit.tube("steel_dark", Vector3(base.x + sx * r, base.y + 0.55, base.z + sz * r),
					Vector3(base.x + sx * r, base.y + height, base.z + sz * r), 0.035, 6, C_METAL)
		for i in segs:
			var y0 := base.y + 0.55 + float(i) * (height - 0.55) / float(segs)
			var y1 := base.y + 0.55 + float(i + 1) * (height - 0.55) / float(segs)
			for sx in [-1.0, 1.0]:
				kit.tube("steel_dark", Vector3(base.x + sx * r, y0, base.z - r), Vector3(base.x + sx * r, y1, base.z + r), 0.025, 5, C_METAL)
				kit.tube("steel_dark", Vector3(base.x + sx * r, y0, base.z + r), Vector3(base.x + sx * r, y1, base.z - r), 0.025, 5, C_METAL)
			kit.tube("steel_dark", Vector3(base.x - r, y0, base.z - r), Vector3(base.x + r, y0, base.z + r), 0.022, 5, C_METAL)
	else:
		kit.tube("steel", Vector3(base.x, base.y + 0.55, base.z), Vector3(base.x, base.y + height, base.z), 0.10, 10, C_METAL)
		for i in 3:
			kit.box("steel_dark", Vector3(0.85, 0.05, 0.05), Vector3(base.x, base.y + 1.0 + float(i) * 1.1, base.z),
				Basis.IDENTITY, C_METAL)
	# Dishes / arrays.
	var dish_y := base.y + height * 0.62
	_dish(kit, Vector3(base.x + 0.35, dish_y, base.z), 0.55, -0.5)
	_dish(kit, Vector3(base.x - 0.3, dish_y + 1.1, base.z + 0.2), 0.42, 0.7)
	kit.cyl("metal_dark", 0.10, 0.10, 0.24, Vector3(base.x, base.y + height + 0.12, base.z), Basis.IDENTITY, 10, C_DARK)
	kit.cyl("neon", 0.09, 0.09, 0.12, Vector3(base.x, base.y + height + 0.30, base.z), Basis.IDENTITY, 10,
		Color(1.0, 0.08, 0.04, 1.0))


static func _dish(kit, p: Vector3, r: float, tilt: float) -> void:
	var basis := Basis.from_euler(Vector3(PI * 0.5 + tilt, 0.4, 0.0))
	kit.cyl("metal", r, r * 0.24, 0.10, p, basis, 18, C_METAL)
	kit.tube("steel_dark", p, p + Vector3(0, -0.55, 0), 0.04, 6, C_METAL)
	kit.cyl("metal_dark", 0.06, 0.06, 0.22, p + Vector3(0, 0.05, 0), basis, 8, C_DARK)


static func _ac_unit(kit, ctx: Dictionary, base: Vector3, yaw: float) -> void:
	var w := 1.65
	var d := 1.05
	var h := 1.35
	_solid(ctx, base.x - w * 0.5, base.x + w * 0.5, base.y, base.y + h + 0.13, base.z - d * 0.5, base.z + d * 0.5, true)
	_platform_box(ctx, base.x - w * 0.5, base.x + w * 0.5, base.z - d * 0.5, base.z + d * 0.5, base.y + h + 0.13)
	_fbox(kit, "concrete_dark", base.x - w * 0.5 - 0.08, base.x + w * 0.5 + 0.08, base.y, base.y + 0.12,
		base.z - d * 0.5 - 0.08, base.z + d * 0.5 + 0.08, C_CONC)
	_fbox(kit, "metal", base.x - w * 0.5, base.x + w * 0.5, base.y + 0.12, base.y + h,
		base.z - d * 0.5, base.z + d * 0.5, C_METAL)
	_fbox(kit, "metal_dark", base.x - w * 0.5 - 0.03, base.x + w * 0.5 + 0.03, base.y + h,
		base.y + h + 0.07, base.z - d * 0.5 - 0.03, base.z + d * 0.5 + 0.03, C_DARK)
	for i in 2:
		var fx := base.x + (float(i) - 0.5) * 0.72
		kit.cyl("metal_dark", 0.30, 0.30, 0.05, Vector3(fx, base.y + h + 0.09, base.z), Basis.IDENTITY, 16, C_DARK)
		for k in 5:
			var a := TAU * float(k) / 5.0
			kit.box("steel_dark", Vector3(0.38, 0.025, 0.04),
				Vector3(fx + cos(a) * 0.16, base.y + h + 0.12, base.z + sin(a) * 0.16),
				Basis(Vector3.UP, a), C_METAL)
	for j in 5:
		_fbox(kit, "metal_dark", base.x - w * 0.5 + 0.12, base.x + w * 0.5 - 0.12,
			base.y + 0.30 + float(j) * 0.16, base.y + 0.35 + float(j) * 0.16,
			base.z + d * 0.5, base.z + d * 0.5 + 0.04, C_DARK)
	kit.box("neon", Vector3(0.10, 0.04, 0.03), Vector3(base.x + w * 0.5 - 0.18, base.y + h - 0.25, base.z + d * 0.5 + 0.05),
		Basis.IDENTITY, Color(0.25, 0.8, 1.0, 0.9))
	kit.box("lamp", Vector3(0.62, 0.04, 0.62), Vector3(base.x, base.y + h + 0.12, base.z), Basis.IDENTITY,
		Color(0.55, 0.75, 1.0, 0.8))
	kit.box("neon", Vector3(w - 0.3, 0.035, 0.03), Vector3(base.x, base.y + 0.16, base.z + d * 0.5 + 0.05),
		Basis.IDENTITY, Color(1.0, 0.55, 0.18, 0.7))
	# Pipe pair running to the tower wall.
	for sx in [-0.35, 0.35]:
		kit.tube("steel_dark", Vector3(base.x + sx, base.y + 0.55, base.z - d * 0.5),
			Vector3(base.x + sx, base.y + 0.55, base.z - d * 0.5 - 1.4), 0.05, 6, C_METAL)


static func _cable_reel(kit, ctx: Dictionary, base: Vector3, radius: float, width: float) -> void:
	_cover(ctx, base.x, base.y, base.z, radius, radius * 2.0 + 0.2, false)
	var axis := Basis(Vector3.BACK, PI * 0.5)
	kit.cyl("rubber", radius, radius, width, Vector3(base.x, base.y + radius, base.z), axis, 22, Color(0.6, 0.6, 0.6))
	for sx in [-1.0, 1.0]:
		kit.cyl("steel_dark", radius + 0.06, radius + 0.06, 0.08,
			Vector3(base.x + sx * (width * 0.5 + 0.04), base.y + radius, base.z), axis, 22, C_METAL)
		kit.cyl("metal_dark", radius * 0.35, radius * 0.35, 0.10,
			Vector3(base.x + sx * (width * 0.5 + 0.08), base.y + radius, base.z), axis, 12, C_DARK)
	# Pallet / stand.
	_fbox(kit, "metal_dark", base.x - radius * 0.7, base.x + radius * 0.7, base.y, base.y + 0.12,
		base.z - width * 0.5, base.z + width * 0.5, C_DARK)
	kit.box("paint_yellow", Vector3(0.35, 0.10, 0.05), Vector3(base.x, base.y + radius * 2.2, base.z),
		Basis.IDENTITY, C_PAINT_Y)


static func _vent_stack(kit, ctx: Dictionary, base: Vector3, height: float, radius: float) -> void:
	_cover(ctx, base.x, base.y, base.z, radius * 1.2, height, false)
	kit.cyl("steel_dark", radius, radius, 0.12, Vector3(base.x, base.y + 0.06, base.z), Basis.IDENTITY, 14, C_METAL)
	kit.cyl("metal", radius, radius, height, Vector3(base.x, base.y + height * 0.5, base.z), Basis.IDENTITY, 14, C_METAL)
	for i in 3:
		kit.cyl("metal_dark", radius + 0.035, radius + 0.035, 0.07,
			Vector3(base.x, base.y + 0.35 + float(i) * (height - 0.4) / 2.0, base.z), Basis.IDENTITY, 14, C_DARK)
	kit.cyl("metal_dark", radius * 1.28, radius * 1.28, 0.08, Vector3(base.x, base.y + height + 0.04, base.z),
		Basis.IDENTITY, 16, C_DARK)
	kit.cyl("metal_dark", radius * 0.95, radius * 0.18, 0.18, Vector3(base.x, base.y + height + 0.15, base.z),
		Basis.IDENTITY, 14, C_METAL)
	for i in 2:
		kit.box("steel_dark", Vector3(0.04, 0.025, radius * 1.5),
			Vector3(base.x, base.y + height + 0.05 + float(i) * 0.06, base.z), Basis.IDENTITY, C_METAL)
	kit.box("lamp", Vector3(0.09, 0.05, 0.03), Vector3(base.x, base.y + height - 0.28, base.z + radius + 0.02),
		Basis.IDENTITY, Color(0.35, 0.90, 1.0, 0.9))
	kit.disc("ao", radius * 1.9, Vector3(base.x, base.y + 0.004, base.z), 16, Color(1, 1, 1, 0.9))


static func _crate_stack(kit, ctx: Dictionary, base: Vector3) -> void:
	_solid(ctx, base.x - 0.75, base.x + 0.75, base.y, base.y + 1.16, base.z - 0.7, base.z + 0.7, true)
	_platform_box(ctx, base.x - 0.75, base.x + 0.75, base.z - 0.7, base.z + 0.7, base.y + 1.16)
	_fbox(kit, "metal_dark", base.x - 0.72, base.x + 0.72, base.y, base.y + 0.12, base.z - 0.66, base.z + 0.66, C_DARK)
	for i in 3:
		var y := base.y + 0.12 + float(i) * 0.36
		_fbox(kit, "rust", base.x - 0.66, base.x + 0.66, y, y + 0.32, base.z - 0.60, base.z + 0.60, C_CONC)
		for j in 3:
			_fbox(kit, "steel_dark", base.x - 0.64, base.x + 0.64, y + 0.05 + float(j) * 0.08,
				y + 0.065 + float(j) * 0.08, base.z + 0.61, base.z + 0.65, C_METAL)
	kit.box("paint_yellow", Vector3(0.3, 0.22, 0.02), Vector3(base.x, base.y + 0.75, base.z + 0.67),
		Basis.IDENTITY, C_PAINT_Y)


static func _b_tower_detail(kit, ctx: Dictionary) -> void:
	# West face (the wall the player sees from A and the deck): lit windows,
	# neon service bands, maintenance catwalks, pipe drops and rain streaks.
	var x := B_TOWER_X0 - 0.05
	for y in [80.8, 84.6, 88.4, 92.2, 96.0, 100.0, 104.0, 108.0]:
		for z in [1849.0, 1853.5, 1858.0, 1862.5, 1867.0, 1871.5, 1876.0, 1880.5, 1885.0, 1890.0, 1895.0, 1900.0, 1905.0]:
			var lit := fmod(absf(sin(float(int(y * 10.0) + int(z)) * 12.9898)), 1.0)
			if lit < 0.42:
				continue
			var col := Color(1.0, 0.66, 0.34, 0.75) if lit > 0.72 else Color(0.45, 0.68, 0.95, 0.65)
			kit.box("lamp", Vector3(0.05, 1.05, 1.55), Vector3(x, y, z), Basis.IDENTITY, col)
			for sy in [-1.0, 1.0]:
				kit.box("metal_dark", Vector3(0.06, 0.10, 1.72), Vector3(x + 0.01, y + sy * 0.59, z),
					Basis.IDENTITY, C_DARK)
			for sz in [-1.0, 1.0]:
				kit.box("metal_dark", Vector3(0.06, 1.18, 0.10), Vector3(x + 0.01, y, z + sz * 0.82),
					Basis.IDENTITY, C_DARK)
	# Horizontal neon service bands up the tower.
	for i in 9:
		var y := 76.6 + float(i) * 26.0
		var col := Color(0.18, 0.78, 1.0, 0.45) if i % 2 == 0 else Color(1.0, 0.5, 0.2, 0.4)
		if y < 78.4:
			kit.box("neon", Vector3(0.05, 0.05, 1.4), Vector3(B_TOWER_X0 - 0.10, y, 1837.4),
				Basis.IDENTITY, col)
			kit.box("neon", Vector3(0.05, 0.05, B_FAR - 1845.4), Vector3(B_TOWER_X0 - 0.10, y, 1880.7),
				Basis.IDENTITY, col)
		else:
			kit.box("neon", Vector3(0.05, 0.05, B_FAR - B_NEAR - 1.2),
				Vector3(B_TOWER_X0 - 0.10, y, B_DECK_CZ), Basis.IDENTITY, col)
	# Vertical mullion neons near the deck.
	for z in [1848.0, 1858.0, 1868.0, 1878.0, 1888.0, 1898.0, 1908.0]:
		kit.box("neon", Vector3(0.045, 44.0, 0.045), Vector3(B_TOWER_X0 - 0.10, 98.0, z), Basis.IDENTITY,
			Color(0.16, 0.72, 0.95, 0.35))
	# Louver banks / mechanical floors.
	_louver_panel(kit, Vector3(B_TOWER_X0 - 0.13, 120.0, 1876.0), Vector2(22.0, 5.0), Vector3(-1, 0, 0),
		Color(1.0, 0.5, 0.16, 0.6))
	_louver_panel(kit, Vector3(B_TOWER_X0 - 0.13, 146.0, 1852.0), Vector2(18.0, 4.0), Vector3(-1, 0, 0),
		Color(0.2, 0.8, 1.0, 0.55))
	# Maintenance catwalks + railings at three levels.
	for spec in [[84.0, 1848.0, 1892.0], [140.0, 1852.0, 1888.0], [200.0, 1855.0, 1885.0]]:
		var wy: float = spec[0]
		var wz0: float = spec[1]
		var wz1: float = spec[2]
		_fbox(kit, "steel_dark", B_TOWER_X0 - 0.95, B_TOWER_X0 + 0.05, wy, wy + 0.12, wz0, wz1, C_METAL)
		for i in 9:
			var z := lerpf(wz0, wz1, float(i) / 8.0)
			kit.box("steel", Vector3(0.06, 1.05, 0.06), Vector3(B_TOWER_X0 - 0.92, wy + 0.60, z),
				Basis.IDENTITY, C_METAL)
		kit.box("steel", Vector3(0.06, 0.06, wz1 - wz0), Vector3(B_TOWER_X0 - 0.92, wy + 1.12, (wz0 + wz1) * 0.5),
			Basis.IDENTITY, C_METAL)
		for z in [wz0 + 0.6, wz1 - 0.6]:
			kit.tube("steel_dark", Vector3(B_TOWER_X0 - 0.9, wy, z), Vector3(B_TOWER_X0 + 0.05, wy - 1.0, z), 0.05, 6, C_METAL)
	# Pipe drops with clamps.
	for z in [1847.0, 1905.0]:
		for i in 2:
			var px := B_TOWER_X0 - 0.18 - float(i) * 0.16
			kit.tube("steel_dark", Vector3(px, B_DECK, z), Vector3(px, 132.0, z), 0.07, 8, C_METAL)
			for yy in [78.0, 86.0, 94.0, 110.0]:
				kit.box("metal_dark", Vector3(0.25, 0.08, 0.08), Vector3(px - 0.05, yy, z), Basis.IDENTITY, C_DARK)
	# Rain run-off strips near the deck.
	for z in [1845.5, 1850.0, 1856.0, 1864.0, 1872.0, 1884.0, 1896.0, 1907.0]:
		kit.box("rubber", Vector3(0.03, 9.0 + fmod(z, 5.0), 0.12), Vector3(x - 0.02, 84.0, z),
			Basis.IDENTITY, Color(0.55, 0.60, 0.66))
	# Service signs: one above the door, one further down the wall.
	_wall_sign(kit, Vector3(x, 79.25, 1841.5), Vector2(5.0, 0.9), Vector3(-1, 0, 0),
		Color(1.0, 0.48, 0.16, 0.9), Color(0.2, 0.9, 1.0, 0.9))
	_wall_sign(kit, Vector3(x, 80.9, 1858.0), Vector2(7.0, 1.1), Vector3(-1, 0, 0),
		Color(1.0, 0.48, 0.16, 0.8), Color(0.2, 0.9, 1.0, 0.8))
	# Floodlight fixtures on the wall (subtle, no shadow).
	for z in [1852.0, 1874.0, 1896.0]:
		kit.box("metal_dark", Vector3(0.35, 0.18, 0.55), Vector3(B_TOWER_X0 - 0.22, 79.4, z), Basis.IDENTITY, C_DARK)
		kit.box("lamp", Vector3(0.05, 0.12, 0.42), Vector3(B_TOWER_X0 - 0.40, 79.34, z), Basis.IDENTITY,
			Color(0.8, 0.9, 1.0, 0.8))


static func _c_roof_detail(kit, ctx: Dictionary) -> void:
	# Foreground equipment layers on the C roof, kept out of the central path.
	# East-edge billboard (faces west, visible from the roof centre) — jump-down graffiti sign.
	_fbox(kit, "steel_dark", 17.85, 18.15, C_TOP, C_TOP + 5.2, 1971.6, 1971.9, C_METAL)
	_fbox(kit, "steel_dark", 17.85, 18.15, C_TOP, C_TOP + 5.2, 1980.1, 1980.4, C_METAL)
	# Dark metal backing + graffiti frame border.
	_fbox(kit, "metal_dark", 18.22, 18.44, C_TOP + 1.7, C_TOP + 6.1, 1972.2, 1979.8, C_DARK)
	_fbox(kit, "concrete_dark", 18.17, 18.23, C_TOP + 1.85, C_TOP + 5.95, 1972.35, 1979.65, Color(0.14, 0.16, 0.20))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.85, C_TOP + 1.96, 1972.3, 1979.7, Color(1.0, 0.72, 0.12, 0.92))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 5.84, C_TOP + 5.95, 1972.3, 1979.7, Color(1.0, 0.72, 0.12, 0.92))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.92, C_TOP + 5.88, 1972.3, 1972.42, Color(1.0, 0.52, 0.12, 0.85))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.92, C_TOP + 5.88, 1979.58, 1979.7, Color(1.0, 0.52, 0.12, 0.85))
	# Bold graffiti arrow pointing down-right (+Z toward river jump edge, -Y toward traffic below).
	var arr_col := Color(1.0, 0.78, 0.10, 0.98)
	kit.box_rot("lamp", Vector3(0.06, 0.36, 3.8), Vector3(18.13, C_TOP + 3.05, 1976.3),
		Vector3(0.42, 0.0, 0.0), arr_col)
	kit.box_rot("lamp", Vector3(0.06, 0.34, 1.55), Vector3(18.13, C_TOP + 2.82, 1977.85),
		Vector3(1.12, 0.0, 0.0), arr_col)
	kit.box_rot("lamp", Vector3(0.06, 0.34, 1.55), Vector3(18.13, C_TOP + 2.30, 1977.35),
		Vector3(-0.28, 0.0, 0.0), arr_col)
	_fbox(kit, "metal_dark", 18.0, 18.3, C_TOP + 1.6, C_TOP + 1.88, 1972.0, 1980.0, C_DARK)
	# Ground chevrons on C roof guiding straight to the river jump-off edge.
	for ci in 3:
		var cz := 1982.2 + float(ci) * 1.95
		_paint_chevron(kit, Vector3(0.0, C_TOP, cz), 3.2 + float(ci) * 0.3, 1.2, Color(1.0, 0.76, 0.12, 1.0), false)
	# West-edge duct bank + supports.
	for i in 3:
		var dx := -17.6 + float(i) * 1.15
		_fbox(kit, "metal", dx - 0.42, dx + 0.42, C_TOP + 0.25, C_TOP + 1.05, 1962.0, 1986.0, C_METAL)
		for z in [1964.0, 1971.0, 1978.0, 1985.0]:
			_fbox(kit, "steel_dark", dx - 0.50, dx + 0.50, C_TOP, C_TOP + 0.28, z - 0.10, z + 0.10, C_METAL)
		for z in range(1965, 1986, 3):
			_fbox(kit, "steel_dark", dx - 0.46, dx + 0.46, C_TOP + 1.05, C_TOP + 1.12, float(z), float(z) + 0.10, C_METAL)
	# AC condensers around the perimeter.
	_ac_unit(kit, ctx, Vector3(-13.2, C_TOP, 1962.0), 0.0)
	_ac_unit(kit, ctx, Vector3(-13.2, C_TOP, 1967.4), 0.0)
	_ac_unit(kit, ctx, Vector3(15.4, C_TOP, 1962.0), PI)
	_ac_unit(kit, ctx, Vector3(15.4, C_TOP, 1967.4), PI)
	_ac_unit(kit, ctx, Vector3(-11.8, C_TOP, 1985.2), 0.0)
	# Vent stacks near the corners (not in the central path).
	for p in [Vector3(-6.8, C_TOP, 1951.6), Vector3(6.8, C_TOP, 1951.6),
			Vector3(-6.8, C_TOP, 1984.6), Vector3(6.8, C_TOP, 1984.6)]:
		_vent_stack(kit, ctx, p, 1.6, 0.30)
	# Cable reels / crates at the edges.
	_cable_reel(kit, ctx, Vector3(12.2, C_TOP, 1957.0), 0.8, 0.9)
	_crate_stack(kit, ctx, Vector3(-7.8, C_TOP, 1984.0))
	# Cable trays along both side parapets.
	for sx in [-1.0, 1.0]:
		kit.box("metal_dark", Vector3(0.35, 0.10, 32.0), Vector3(sx * 18.9, C_TOP + 0.55, 1968.0),
			Basis.IDENTITY, C_DARK)
		for z in range(1952, 1985, 3):
			kit.box("steel_dark", Vector3(0.42, 0.05, 0.08), Vector3(sx * 18.9, C_TOP + 0.62, float(z)),
				Basis.IDENTITY, C_METAL)
	# Edge light posts on the river parapet (open jump window is x -6..6).
	for x in [-17.0, -11.0, 11.0, 17.0]:
		kit.tube("steel_dark", Vector3(x, C_TOP + 0.42, C_Z1 - 0.26), Vector3(x, C_TOP + 1.35, C_Z1 - 0.26), 0.05, 8, C_METAL)
		kit.box("lamp", Vector3(0.18, 0.10, 0.18), Vector3(x, C_TOP + 1.40, C_Z1 - 0.26), Basis.IDENTITY,
			Color(1.0, 0.58, 0.22, 0.75))
	# Helipad H accent strips (slightly brighter than paint).
	for sx in [-1.0, 1.0]:
		kit.box("neon", Vector3(0.08, 0.02, 5.0), Vector3(10.0 + sx * 1.2, C_TOP + 0.022, 1971.0),
			Basis.IDENTITY, Color(0.85, 0.9, 1.0, 0.35))
	kit.box("neon", Vector3(2.4, 0.02, 0.08), Vector3(10.0, C_TOP + 0.022, 1971.0), Basis.IDENTITY,
		Color(0.85, 0.9, 1.0, 0.35))
	# Roof hatch / cable hatch / drain covers.
	_fbox(kit, "metal_dark", 4.2, 5.6, C_TOP + 0.01, C_TOP + 0.18, 1986.2, 1987.1, C_DARK)
	_fbox(kit, "paint_yellow", 3.9, 5.9, C_TOP + 0.005, C_TOP + 0.012, 1985.9, 1987.3, C_PAINT_Y)
	for p in [Vector2(-18.2, 1953.0), Vector2(18.2, 1984.0), Vector2(-18.2, 1984.0)]:
		kit.box("metal_dark", Vector3(0.55, 0.04, 0.75), Vector3(p.x, C_TOP + 0.03, p.y), Basis.IDENTITY, C_DARK)
		for i in 5:
			kit.box("steel_dark", Vector3(0.42, 0.02, 0.035), Vector3(p.x, C_TOP + 0.05, p.y - 0.30 + float(i) * 0.15),
				Basis.IDENTITY, C_METAL)


static func _a_roof_detail(kit, ctx: Dictionary) -> void:
	# Pipe runs / cable trays / spare equipment on the A terrace.
	for i in 2:
		var y := A_ROOF + 3.0 + float(i) * 0.22
		kit.tube("steel_dark", Vector3(-18.0, y, 1782.6), Vector3(18.0, y, 1782.6), 0.10, 10, C_METAL)
		for px in [-15.0, -5.0, 5.0, 15.0]:
			kit.tube("metal_dark", Vector3(px, A_ROOF, 1782.6), Vector3(px, y, 1782.6), 0.05, 6, C_DARK)
	# Cable tray along the south edge.
	kit.box("metal_dark", Vector3(31.0, 0.10, 0.35), Vector3(0.0, A_ROOF + 0.30, 1817.4), Basis.IDENTITY, C_DARK)
	for x in range(-15, 16, 3):
		kit.box("steel_dark", Vector3(0.08, 0.28, 0.42), Vector3(float(x), A_ROOF + 0.16, 1817.4), Basis.IDENTITY, C_METAL)
	# Second condenser group + mushroom vents.
	_hvac(kit, ctx, Vector3(11.0, A_ROOF, 1800.5), 1, 0.6)
	for p in [Vector3(-5.8, A_ROOF, 1817.0), Vector3(5.8, A_ROOF, 1817.0), Vector3(-5.8, A_ROOF, 1796.0),
			Vector3(5.8, A_ROOF, 1796.0)]:
		kit.tube("steel_dark", p, p + Vector3(0, 1.1, 0), 0.18, 10, C_METAL)
		kit.cyl("metal_dark", 0.34, 0.30, 0.16, p + Vector3(0, 1.15, 0), Basis.IDENTITY, 14, C_DARK)
	# Spare equipment / crates near the machine room.
	_crate_stack(kit, ctx, Vector3(-6.8, A_ROOF, 1789.0))
	_cable_reel(kit, ctx, Vector3(7.6, A_ROOF, 1793.0), 0.7, 0.8)
	_cabinet(kit, ctx, Vector3(8.8, A_ROOF, 1807.0), Vector3(1.3, 1.8, 0.8), 0.0)
	# Roof billboard behind-left (visible when looking back / from B).
	_billboard(kit, Vector3(-16.0, A_ROOF, 1781.2), Vector2(7.0, 3.4), 1.0,
		Color(0.2, 0.75, 1.0, 0.8), Color(1.0, 0.4, 0.6, 0.8))
	# Safety rail around the roof hatch.
	for x in [6.0, 8.2]:
		kit.tube("steel_dark", Vector3(x, A_ROOF, 1791.8), Vector3(x, A_ROOF + 0.9, 1791.8), 0.035, 6, C_METAL)
		kit.tube("steel_dark", Vector3(x, A_ROOF, 1794.8), Vector3(x, A_ROOF + 0.9, 1794.8), 0.035, 6, C_METAL)
	for z in [1791.8, 1794.8]:
		kit.tube("steel_dark", Vector3(6.0, A_ROOF + 0.9, z), Vector3(8.2, A_ROOF + 0.9, z), 0.035, 6, C_METAL)
	# Warm door light on the machine room.
	kit.box("lamp", Vector3(0.5, 0.10, 0.18), Vector3(-12.5, A_ROOF + 2.6, 1789.6), Basis.IDENTITY,
		Color(1.0, 0.72, 0.38, 0.7))
	# A start-pad arrow, flat on the deck and pointing +Z at Building B.
	# (Previously two side rails + a rear crossbar: no tip, and the crossbar sat
	# on the -Z side, so it read as pointing back toward the spawn edge.)
	var pad_y := A_ROOF + 0.018
	kit.box("neon", Vector3(0.10, 0.016, 1.7), Vector3(0.0, pad_y, 1792.65), Basis.IDENTITY,
		Color(0.3, 0.8, 1.0, 0.5))
	for sx in [-1.0, 1.0]:
		kit.box_rot("neon", Vector3(0.9, 0.016, 0.10), Vector3(sx * 0.31, pad_y, 1793.15),
			Vector3(0.0, sx * 0.62, 0.0), Color(0.3, 0.8, 1.0, 0.5))


static func _b_tower_south(kit, ctx: Dictionary) -> void:
	# South face of the B tower (z=1836) + podium face below the deck.  This is
	# the wall A looks at across the jump, so it gets real window relief, neon
	# bands, louvers, a vertical banner and a big podium sign.
	var z := B_NEAR - 0.06
	# Lit windows on the tower south face.
	for y in [80.6, 84.7, 88.8, 92.9, 97.0, 101.1, 105.2, 109.3]:
		for x in [8.8, 10.6, 12.4, 14.2, 16.0, 17.8, 19.6, 21.4]:
			var h := fmod(absf(sin(float(int(y * 10.0) + int(x * 10.0)) * 7.31)), 1.0)
			if h < 0.48:
				continue
			var col := Color(1.0, 0.68, 0.34, 0.7) if h > 0.7 else Color(0.42, 0.66, 0.95, 0.6)
			kit.box("lamp", Vector3(1.35, 1.05, 0.05), Vector3(x, y, z - 0.01), Basis.IDENTITY, col)
			kit.box("metal_dark", Vector3(1.45, 0.08, 0.06), Vector3(x, y + 0.58, z - 0.02), Basis.IDENTITY, C_DARK)
			kit.box("metal_dark", Vector3(1.45, 0.08, 0.06), Vector3(x, y - 0.58, z - 0.02), Basis.IDENTITY, C_DARK)
	# Neon bands / verticals.
	for y in [77.0, 80.0, 83.0, 86.0, 90.0, 96.0, 104.0, 114.0, 128.0]:
		var col := Color(0.2, 0.82, 1.0, 0.45) if int(y) % 2 == 0 else Color(1.0, 0.48, 0.18, 0.40)
		kit.box("neon", Vector3(B_TOWER_X1 - B_TOWER_X0 - 0.8, 0.05, 0.05),
			Vector3(B_TOWER_CX, y, z - 0.10), Basis.IDENTITY, col)
	for x in [9.5, 12.5, 15.5, 18.5, 21.5]:
		kit.box("neon", Vector3(0.05, 52.0, 0.05), Vector3(x, 104.0, z - 0.10), Basis.IDENTITY,
			Color(0.16, 0.74, 0.96, 0.32))
	# Louver / mechanical band.
	_louver_panel(kit, Vector3(13.0, 82.5, z - 0.12), Vector2(10.0, 2.6), Vector3(0, 0, 1),
		Color(1.0, 0.5, 0.16, 0.55))
	# Vertical banner on the tower south face.
	_fbox(kit, "metal_dark", 16.6, 18.7, 84.0, 97.0, z - 0.22, z - 0.10, C_DARK)
	for i in 6:
		kit.box("neon", Vector3(1.6, 0.10, 0.04), Vector3(17.65, 85.2 + float(i) * 2.0, z - 0.24),
			Basis.IDENTITY, Color(1.0, 0.35, 0.5, 0.55) if i % 2 == 0 else Color(0.25, 0.85, 1.0, 0.5))
	# Big south-face sign visible from A across the jump.
	_fbox(kit, "metal_dark", 9.4, 20.6, 82.8, 89.2, 1835.72, 1835.88, C_DARK)
	_fbox(kit, "sign", 9.6, 20.4, 83.0, 89.0, 1835.66, 1835.72, Color(0.08, 0.24, 0.38))
	_fbox(kit, "neon", 9.6, 20.4, 83.02, 83.12, 1835.62, 1835.66, Color(0.2, 0.85, 1.0, 0.8))
	_fbox(kit, "neon", 9.6, 20.4, 88.88, 88.98, 1835.62, 1835.66, Color(1.0, 0.45, 0.16, 0.9))
	for i in 5:
		var bx := 10.6 + float(i) * 2.2
		_fbox(kit, "neon", bx, bx + 0.28, 83.6, 88.4, 1835.60, 1835.65,
			Color(1.0, 0.45, 0.16, 0.8) if i % 2 == 0 else Color(0.3, 0.9, 1.0, 0.75))
	_fbox(kit, "neon", 10.0, 20.0, 85.6, 85.9, 1835.60, 1835.65, Color(0.95, 0.8, 0.45, 0.7))
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			kit.box("steel_dark", Vector3(0.22, 0.22, 1.1),
				Vector3(15.0 + sx * 4.8, 86.0 + sy * 2.5, B_NEAR - 0.55), Basis.IDENTITY, C_METAL)
	# Podium face below the deck: big sign + lit service band.
	_fbox(kit, "metal_dark", -4.8, 4.8, 64.2, 71.8, B_NEAR - 0.18, B_NEAR - 0.06, C_DARK)
	_wall_sign(kit, Vector3(0.0, 68.0, B_NEAR - 0.20), Vector2(9.4, 6.2), Vector3(0, 0, 1),
		Color(1.0, 0.4, 0.2, 0.9), Color(0.2, 0.9, 1.0, 0.9), 1.0, Color(0.09, 0.26, 0.40))
	for y in [73.0, 74.0]:
		kit.box("neon", Vector3(14.0, 0.05, 0.05), Vector3(0.0, y, B_NEAR - 0.22), Basis.IDENTITY,
			Color(0.2, 0.8, 1.0, 0.45))
	# Service door / vents on the podium face.
	for x in [-5.8, 5.8]:
		_fbox(kit, "metal_dark", x - 0.9, x + 0.9, 72.0, 74.9, B_NEAR - 0.20, B_NEAR - 0.08, C_DARK)
		for i in 5:
			kit.box("steel_dark", Vector3(1.6, 0.06, 0.05), Vector3(x, 72.4 + float(i) * 0.45, B_NEAR - 0.23),
				Basis.IDENTITY, C_METAL)
	# Rain run-off strips on the tower south face.
	for x in [9.0, 13.0, 17.0, 21.0]:
		kit.box("rubber", Vector3(0.12, 18.0 + fmod(x, 6.0), 0.03), Vector3(x, 92.0, z - 0.08),
			Basis.IDENTITY, Color(0.55, 0.6, 0.66))


static func _cabinet(kit, ctx: Dictionary, base: Vector3, size: Vector3, yaw: float) -> void:
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	_solid(ctx, x0, x1, base.y, base.y + size.y, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, base.y + size.y)
	_fbox(kit, "metal", x0, x1, base.y, base.y + size.y, z0, z1, C_METAL)
	_fbox(kit, "concrete_dark", x0 - 0.1, x1 + 0.1, base.y, base.y + 0.12, z0 - 0.1, z1 + 0.1, C_CONC)
	_fbox(kit, "metal_dark", x0 + 0.08, x1 - 0.08, base.y + 0.16, base.y + size.y - 0.10, z1, z1 + 0.05, C_DARK)
	for i in 5:
		_fbox(kit, "steel_dark", x0 + 0.18, x1 - 0.18, base.y + 0.35 + float(i) * 0.24,
			base.y + 0.40 + float(i) * 0.24, z1 + 0.06, z1 + 0.10, C_METAL)
	kit.box("neon", Vector3(0.12, 0.05, 0.04), Vector3(x1 - 0.25, base.y + size.y - 0.32, z1 + 0.08),
		Basis.IDENTITY, Color(0.3, 0.85, 1.0, 0.8))
	kit.box("paint_yellow", Vector3(0.34, 0.22, 0.02), Vector3(x0 + 0.35, base.y + size.y - 0.38, z1 + 0.08),
		Basis.IDENTITY, C_PAINT_Y)
	kit.disc("ao", maxf(size.x, size.z) * 0.72, Vector3(base.x, base.y + 0.004, base.z), 16,
		Color(1, 1, 1, 0.9))


static func _solar_array(kit, ctx: Dictionary, x0: float, x1: float, z0: float, z1: float, phase: float) -> void:
	var height := 2.45
	# 顶面按可见面板最高边（第二层板 + 边框）取 2.90 m，注册成可站立平台，
	# 玩家跳上阵列后能正常落地/起跳，不再悬空。
	var roof := B_DECK + height + 0.45
	_solid(ctx, x0, x1, B_DECK, roof, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, roof)
	# Perimeter frame / hazard skirt.
	_fbox(kit, "metal_dark", x0, x1, B_DECK, B_DECK + 0.36, z0, z0 + 0.10, C_DARK)
	_fbox(kit, "metal_dark", x0, x1, B_DECK, B_DECK + 0.36, z1 - 0.10, z1, C_DARK)
	_fbox(kit, "metal_dark", x0, x0 + 0.10, B_DECK, B_DECK + 0.36, z0, z1, C_DARK)
	_fbox(kit, "metal_dark", x1 - 0.10, x1, B_DECK, B_DECK + 0.36, z0, z1, C_DARK)
	for sx in [x0 + 0.03, x1 - 0.03]:
		_fbox(kit, "paint_yellow", sx - 0.025, sx + 0.025, B_DECK + 0.36, B_DECK + 0.40,
			z0 + 0.15, z1 - 0.15, C_PAINT_Y)
	for sz in [z0 + 0.03, z1 - 0.03]:
		_fbox(kit, "paint_yellow", x0 + 0.15, x1 - 0.15, B_DECK + 0.36, B_DECK + 0.40,
			sz - 0.025, sz + 0.025, C_PAINT_Y)
	# Spine beams and legs.
	for i in 4:
		var x := lerpf(x0 + 0.6, x1 - 0.6, float(i) / 3.0)
		kit.box("steel_dark", Vector3(0.10, 0.10, z1 - z0 - 0.5), Vector3(x, B_DECK + 1.15, (z0 + z1) * 0.5),
			Basis.IDENTITY, C_METAL)
		for z in [z0 + 0.6, (z0 + z1) * 0.5, z1 - 0.6]:
			kit.tube("steel_dark", Vector3(x, B_DECK, z), Vector3(x, B_DECK + 1.15, z), 0.045, 6, C_METAL)
			kit.tube("steel_dark", Vector3(x - 0.35, B_DECK + 0.05, z), Vector3(x, B_DECK + 1.1, z), 0.035, 6, C_METAL)
	# Panels: 4 columns x 9 rows, tilted 20 deg around Z so the high edge faces the walkway.
	var cols := 4
	var rows := 9
	var px := (x1 - x0 - 0.9) / float(cols)
	var pz := (z1 - z0 - 0.9) / float(rows)
	for c in cols:
		for r in rows:
			var cx := x0 + 0.45 + (float(c) + 0.5) * px
			var cz := z0 + 0.45 + (float(r) + 0.5) * pz
			var w := px - 0.12
			var d := pz - 0.12
			var slope := 0.34
			var cy := B_DECK + 1.55 + (float(c) - 1.5) * 0.12 + sin(phase + float(r) * 0.2) * 0.03
			var a := Vector3(cx - w * 0.5, cy - slope * w * 0.5, cz - d * 0.5)
			var b := Vector3(cx + w * 0.5, cy + slope * w * 0.5, cz - d * 0.5)
			var cc := Vector3(cx + w * 0.5, cy + slope * w * 0.5, cz + d * 0.5)
			var dd := Vector3(cx - w * 0.5, cy - slope * w * 0.5, cz + d * 0.5)
			kit.quad_uv("solar", a, b, cc, dd, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			# Slim frame on the long edges.
			kit.tube("steel_dark", a, b, 0.028, 6, C_METAL)
			kit.tube("steel_dark", dd, cc, 0.028, 6, C_METAL)
			kit.tube("steel_dark", a, dd, 0.022, 6, C_METAL)
			kit.tube("steel_dark", b, cc, 0.022, 6, C_METAL)
			if (c + r) % 3 == 0:
				kit.box("metal_dark", Vector3(0.10, 0.16, 0.10), Vector3(cx, cy - 0.20, cz), Basis.IDENTITY, C_DARK)
	# End frames / hazard posts.
	for sx in [x0 + 0.18, x1 - 0.18]:
		kit.box("steel", Vector3(0.08, height, 0.08), Vector3(sx, B_DECK + height * 0.5, z0 + 0.2), Basis.IDENTITY, C_METAL)
		kit.box("steel", Vector3(0.08, height, 0.08), Vector3(sx, B_DECK + height * 0.5, z1 - 0.2), Basis.IDENTITY, C_METAL)
		kit.box("neon", Vector3(0.05, 0.05, 0.12), Vector3(sx, B_DECK + height + 0.03, z0 + 0.2), Basis.IDENTITY,
			Color(1.0, 0.55, 0.12, 0.7))
	# Second tier: a higher, steeper bank at the back of the array.
	for c in cols:
		for r in 4:
			var cx2 := x0 + 0.45 + (float(c) + 0.5) * px
			var cz2 := z0 + 0.6 + (float(r) + 0.5) * ((z1 - z0 - 1.2) / 4.0)
			var w2 := px - 0.30
			var d2 := (z1 - z0 - 1.2) / 4.0 - 0.20
			var cy2 := B_DECK + 2.28 + (float(c) - 1.5) * 0.10
			var slope2 := -0.52
			var a2 := Vector3(cx2 - w2 * 0.5, cy2 - slope2 * w2 * 0.5, cz2 - d2 * 0.5)
			var b2 := Vector3(cx2 + w2 * 0.5, cy2 + slope2 * w2 * 0.5, cz2 - d2 * 0.5)
			var c2 := Vector3(cx2 + w2 * 0.5, cy2 + slope2 * w2 * 0.5, cz2 + d2 * 0.5)
			var d2v := Vector3(cx2 - w2 * 0.5, cy2 - slope2 * w2 * 0.5, cz2 + d2 * 0.5)
			kit.quad_uv("solar", a2, b2, c2, d2v, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			kit.tube("steel_dark", a2, b2, 0.024, 5, C_METAL)
			kit.tube("steel_dark", d2v, c2, 0.024, 5, C_METAL)
			kit.tube("steel_dark", a2, d2v, 0.020, 5, C_METAL)
			kit.tube("steel_dark", b2, c2, 0.020, 5, C_METAL)
	# Vertical end banks: the S corridor reads as a wall of photovoltaic glass.
	for z_end in [z0 + 0.22, z1 - 0.22]:
		for c in 4:
			var ex := x0 + 0.55 + (float(c) + 0.5) * px
			var y_bot := B_DECK + 0.52
			var y_top := B_DECK + 2.22
			var ew := px - 0.35
			var a3 := Vector3(ex - ew * 0.5, y_bot, z_end)
			var b3 := Vector3(ex - ew * 0.5, y_top, z_end)
			var c3 := Vector3(ex + ew * 0.5, y_top, z_end)
			var d3 := Vector3(ex + ew * 0.5, y_bot, z_end)
			var n3 := Vector3(0, 0, 1.0 if z_end > (z0 + z1) * 0.5 else -1.0)
			var uv0 := Vector2(0, 0)
			var uv1 := Vector2(0, 1)
			var uv2 := Vector2(1, 1)
			var uv3 := Vector2(1, 0)
			if n3.z > 0.0:
				kit.quad_uv("solar", a3, d3, c3, b3, uv0, uv3, uv2, uv1)
			else:
				kit.quad_uv("solar", a3, b3, c3, d3, uv0, uv1, uv2, uv3)
			kit.tube("steel_dark", a3, b3, 0.025, 5, C_METAL)
			kit.tube("steel_dark", c3, d3, 0.025, 5, C_METAL)
		kit.box("neon", Vector3(x1 - x0 - 0.5, 0.045, 0.045),
			Vector3((x0 + x1) * 0.5, B_DECK + 2.24, z_end), Basis.IDENTITY, Color(0.25, 0.75, 1.0, 0.45))
	# Vertical long-side banks: blue cells face both corridors, so the array
	# reads as a photovoltaic wall from either side of the S channel.
	for x_side in [x0 + 0.035, x1 - 0.035]:
		var out := 1.0 if x_side > (x0 + x1) * 0.5 else -1.0
		for c in 4:
			var ez0 := z0 + 0.35 + float(c) * (z1 - z0 - 0.7) / 4.0
			var ez1 := ez0 + (z1 - z0 - 0.7) / 4.0 - 0.06
			var ey0 := B_DECK + 0.55
			var ey1 := B_DECK + 1.62
			var a3 := Vector3(x_side, ey0, ez0)
			var b3 := Vector3(x_side, ey1, ez0)
			var c3 := Vector3(x_side, ey1, ez1)
			var d3 := Vector3(x_side, ey0, ez1)
			var uv0 := Vector2(0, 0)
			var uv1 := Vector2(0, 1)
			var uv2 := Vector2(1, 1)
			var uv3 := Vector2(1, 0)
			if out > 0.0:
				kit.quad_uv("solar", a3, b3, c3, d3, uv0, uv1, uv2, uv3)
			else:
				kit.quad_uv("solar", a3, d3, c3, b3, uv0, uv3, uv2, uv1)
			kit.tube("steel_dark", a3, b3, 0.025, 5, C_METAL)
			kit.tube("steel_dark", c3, d3, 0.025, 5, C_METAL)
		kit.box("neon", Vector3(0.035, 0.035, z1 - z0 - 0.6),
			Vector3(x_side + out * 0.04, B_DECK + 1.66, (z0 + z1) * 0.5), Basis.IDENTITY,
			Color(0.25, 0.70, 1.0, 0.5))

	# Top rails and service lamps along the long sides.
	for sx in [x0 + 0.22, x1 - 0.22]:
		kit.box("steel", Vector3(0.08, 2.55, 0.08), Vector3(sx, B_DECK + 1.28, z0 + 0.3),
			Basis.IDENTITY, C_METAL)
		kit.box("steel", Vector3(0.08, 2.55, 0.08), Vector3(sx, B_DECK + 1.28, z1 - 0.3),
			Basis.IDENTITY, C_METAL)
		kit.box("neon", Vector3(0.045, 0.045, z1 - z0 - 0.7), Vector3(sx, B_DECK + 2.55, (z0 + z1) * 0.5),
			Basis.IDENTITY, Color(1.0, 0.55, 0.14, 0.5))
	# Hinged diagonal struts and cable drops.
	for c in 3:
		var sx2 := x0 + 0.9 + float(c) * (x1 - x0 - 1.8) / 2.0
		for z in [z0 + 1.2, z1 - 1.2]:
			kit.tube("steel_dark", Vector3(sx2, B_DECK + 0.15, z),
				Vector3(sx2, B_DECK + 2.35, z), 0.045, 6, C_METAL)
			kit.tube("steel_dark", Vector3(sx2 + 0.55, B_DECK + 0.1, z),
				Vector3(sx2, B_DECK + 1.9, z), 0.030, 5, C_METAL)
	kit.tube("rubber", Vector3(x0 + 0.6, B_DECK + 2.42, z0 + 0.6),
		Vector3(x1 - 0.6, B_DECK + 2.30, z1 - 0.6), 0.025, 4, Color(0.25, 0.25, 0.25))
	# A few service ladders.
	for z in [z0 + 1.8, z1 - 1.8]:
		for i in 5:
			kit.box("steel_dark", Vector3(0.05, 0.04, 0.3), Vector3(x1 - 0.18, B_DECK + 0.3 + float(i) * 0.32, z),
				Basis.IDENTITY, C_METAL)


static func _locked_door(kit, ctx: Dictionary) -> void:
	# 门嵌在 B 塔西墙里：门洞 6.0 m 宽 × 3.5 m 高，门后是 4.7 m 深、
	# 有吊顶管线与尽头内门的维修走廊。玩家进不去（塔体为实心碰撞），
	# 但可以隔着玻璃/门缝看到暖光内饰。
	var xw := B_TOWER_X0
	var xb := 12.25
	var z0 := 1838.7
	var z1 := 1844.5
	var y0 := B_DECK
	var y1 := B_DECK + 3.35
	# ---- corridor shell (inside the tower footprint) ----
	_fbox(kit, "interior_floor", xw, xb, y0 + 0.02, y0 + 0.14, z0, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y1 - 0.24, y1, z0, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y0 + 0.14, y1 - 0.24, z0, z0 + 0.14, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y0 + 0.14, y1 - 0.24, z1 - 0.14, z1, Color.WHITE)
	var door_z0 := 1840.72
	var door_z1 := 1842.32
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 0.14, y1 - 0.24, z0, door_z0, Color.WHITE)
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 0.14, y1 - 0.24, door_z1, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 2.48, y1 - 0.24, door_z0, door_z1, Color.WHITE)
	# A shallow corridor continues beyond the inner doorway (visible depth).
	_fbox(kit, "interior_floor", xb, 13.95, y0 + 0.02, y0 + 0.14, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y1 - 0.30, y1, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y0 + 0.14, y1 - 0.30, door_z0 - 0.25, door_z0 - 0.12, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y0 + 0.14, y1 - 0.30, door_z1 + 0.12, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", 13.82, 13.95, y0 + 0.14, y1 - 0.30, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	# Inner doorway frame + dark leaf at the very end.
	for zp in [door_z0 - 0.02, door_z1 + 0.02]:
		_fbox(kit, "metal", xb - 0.18, xb + 0.06, y0 + 0.14, y0 + 2.52, zp - 0.06, zp + 0.06, C_METAL)
	_fbox(kit, "metal", xb - 0.18, xb + 0.06, y0 + 2.44, y0 + 2.56, door_z0, door_z1, C_METAL)
	_fbox(kit, "metal_dark", 13.80, 13.86, y0 + 0.14, y0 + 2.48, door_z0 + 0.20, door_z1 - 0.20, C_DARK)
	kit.box("neon", Vector3(0.02, 2.1, 0.035), Vector3(13.79, y0 + 1.32, door_z0 + 0.26), Basis.IDENTITY,
		Color(0.45, 0.72, 1.0, 0.55))
	kit.box("lamp", Vector3(1.1, 0.05, 0.14), Vector3(13.1, y1 - 0.36, 1841.5), Basis.IDENTITY,
		Color(0.55, 0.72, 1.0, 0.7))
	# Dark skirting + wet floor edge.
	_fbox(kit, "rubber", xw, xb, y0 + 0.14, y0 + 0.28, z0, z0 + 0.16, Color(0.8, 0.8, 0.8))
	_fbox(kit, "rubber", xw, xb, y0 + 0.14, y0 + 0.28, z1 - 0.16, z1, Color(0.8, 0.8, 0.8))
	_fbox(kit, "paint_yellow", xw + 0.4, xb - 0.3, y0 + 0.141, y0 + 0.146, z0 + 0.45, z1 - 0.45,
		Color(1.0, 0.75, 0.3, 1.0))
	# ---- ceiling services: pipes along the corridor (X) + cable tray ----
	for z in [z0 + 0.75, z0 + 2.55, z1 - 0.65]:
		kit.tube("steel_dark", Vector3(xw + 0.1, y1 - 0.32, z), Vector3(xb - 0.25, y1 - 0.32, z), 0.055, 8, C_METAL)
	for z in [z0 + 1.2, z0 + 3.3, z1 - 1.1]:
		kit.box("metal_dark", Vector3(xb - xw - 0.4, 0.06, 0.16), Vector3((xw + xb) * 0.5, y1 - 0.40, z),
			Basis.IDENTITY, C_DARK)
	# Hanging linear lamps (along X) so the corridor reads in depth.
	for z in [z0 + 1.0, z0 + 2.75, z1 - 0.85]:
		kit.box("lamp", Vector3(3.6, 0.055, 0.16), Vector3((xw + xb) * 0.5, y1 - 0.30, z),
			Basis.IDENTITY, Color(1.0, 0.70, 0.38, 0.85))
		kit.box("metal_dark", Vector3(3.9, 0.10, 0.26), Vector3((xw + xb) * 0.5, y1 - 0.23, z),
			Basis.IDENTITY, C_DARK)
	# Cable tray on the -Z wall.
	_fbox(kit, "metal_dark", xw + 0.5, xb - 0.3, y1 - 0.85, y1 - 0.72, z0 + 0.14, z0 + 0.30, C_DARK)
	for i in 6:
		kit.box("steel_dark", Vector3(0.05, 0.08, 0.05), Vector3(xw + 0.8 + float(i) * 0.8, y1 - 0.70, z0 + 0.22),
			Basis.IDENTITY, C_METAL)
	# ---- far end: rack + beacon ----
	kit.box("lamp", Vector3(0.06, 0.06, 0.06), Vector3(xb - 0.28, y1 - 0.38, z1 - 0.45), Basis.IDENTITY,
		Color(1.0, 0.10, 0.05, 1.0))
	_fbox(kit, "metal", xb - 1.15, xb - 0.28, y0 + 0.14, y0 + 1.05, z1 - 0.95, z1 - 0.32, C_METAL)
	_fbox(kit, "paint_yellow", xb - 1.15, xb - 0.28, y0 + 1.05, y0 + 1.11, z1 - 0.95, z1 - 0.32, C_PAINT_Y)
	for i in 3:
		kit.box("metal_dark", Vector3(0.75, 0.03, 0.05), Vector3(xb - 0.72, y0 + 0.35 + float(i) * 0.22, z1 - 0.33),
			Basis.IDENTITY, C_DARK)
	# ---- door frame embedded in the tower wall ----
	var dz0 := z0 + 0.2
	var dz1 := z1 - 0.2
	var dy1 := y0 + 2.70
	_fbox(kit, "metal_dark", xw - 0.06, xw + 0.14, y0, y0 + 0.22, dz0 - 0.14, dz1 + 0.14, C_DARK)
	_fbox(kit, "metal_dark", xw - 0.06, xw + 0.14, dy1 + 0.14, dy1 + 0.40, dz0 - 0.14, dz1 + 0.14, C_DARK)
	for zp in [dz0, dz0 + 2.1, dz1 - 2.1, dz1]:
		_fbox(kit, "metal", xw - 0.08, xw + 0.14, y0 + 0.18, dy1 + 0.18, zp - 0.10, zp + 0.10, C_METAL)
	# Header beam / rain lip on the wall face.
	_fbox(kit, "steel", xw - 0.30, xw + 0.16, dy1 + 0.36, dy1 + 0.50, z0 - 0.15, z1 + 0.15, C_METAL)
	_fbox(kit, "metal_dark", xw - 0.08, xw + 0.22, 78.18, 78.46, z0 - 0.05, z1 + 0.05, C_DARK)
	# ---- glazing: central door leaf + two sidelights ----
	var gx0 := xw - 0.03
	var gx1 := xw + 0.02
	# door leaf (with a 4 cm ajar gap on the hinge side)
	_fbox(kit, "glass_warm", gx0, gx1, y0 + 0.30, dy1 - 0.04, dz0 + 2.16, dz1 - 2.08, Color.WHITE)
	_fbox(kit, "metal", gx0 - 0.02, gx1 + 0.02, y0 + 0.28, y0 + 0.36, dz0 + 2.10, dz1 - 2.02, C_METAL)
	_fbox(kit, "metal", gx0 - 0.02, gx1 + 0.02, dy1 - 0.10, dy1 - 0.02, dz0 + 2.10, dz1 - 2.02, C_METAL)
	_fbox(kit, "metal", gx0 - 0.02, gx1 + 0.02, y0 + 1.18, y0 + 1.26, dz0 + 2.10, dz1 - 2.02, C_METAL)
	kit.box("neon", Vector3(0.012, 2.15, 0.035), Vector3(xw - 0.045, y0 + 1.42, dz0 + 2.14), Basis.IDENTITY,
		Color(1.0, 0.62, 0.25, 0.85))
	# sidelights
	for span in [[dz0 + 0.12, dz0 + 2.06], [dz1 - 2.02, dz1 - 0.12]]:
		_fbox(kit, "glass_warm", gx0, gx1, y0 + 0.30, dy1 - 0.06, span[0], span[1], Color.WHITE)
		_fbox(kit, "metal", gx0 - 0.02, gx1 + 0.02, y0 + 0.26, y0 + 0.34, span[0] - 0.03, span[1] + 0.03, C_METAL)
		_fbox(kit, "metal", gx0 - 0.02, gx1 + 0.02, dy1 - 0.12, dy1 - 0.04, span[0] - 0.03, span[1] + 0.03, C_METAL)
	# Door hardware / keypad / red lock lamp.
	_fbox(kit, "steel", xw - 0.12, xw - 0.02, y0 + 0.98, y0 + 1.06, dz0 + 2.20, dz1 - 2.12, C_METAL)
	_fbox(kit, "metal_dark", xw - 0.16, xw - 0.04, y0 + 1.18, y0 + 1.52, dz1 - 2.52, dz1 - 2.28, C_DARK)
	for i in 3:
		kit.box("paint_white", Vector3(0.02, 0.035, 0.035), Vector3(xw - 0.17, y0 + 1.46 - float(i) * 0.075, dz1 - 2.40),
			Basis.IDENTITY, C_PAINT_W)
	kit.box("neon", Vector3(0.025, 0.09, 0.09), Vector3(xw - 0.18, y0 + 1.32, dz1 - 2.34), Basis.IDENTITY,
		Color(1.0, 0.06, 0.03, 1.0))
	_fbox(kit, "paint_red", xw - 0.10, xw - 0.06, y0 + 1.62, y0 + 2.00, dz0 + 4.62, dz0 + 5.02, C_PAINT_W)
	_fbox(kit, "paint_white", xw - 0.11, xw - 0.06, y0 + 1.70, y0 + 1.76, dz0 + 4.68, dz0 + 4.96, C_PAINT_W)
	_fbox(kit, "paint_white", xw - 0.11, xw - 0.06, y0 + 1.82, y0 + 1.87, dz0 + 4.68, dz0 + 4.96, C_PAINT_W)
	# ---- canopy + service sign above the door ----
	_fbox(kit, "metal_dark", xw - 1.15, xw + 0.20, y1 - 0.34, y1 - 0.14, z0 - 0.25, z1 + 0.25, C_DARK)
	_fbox(kit, "metal", xw - 1.20, xw + 0.18, y1 - 0.38, y1 - 0.34, z0 - 0.30, z1 + 0.30, C_METAL)
	for z in [z0 - 0.05, z1 + 0.05]:
		kit.tube("steel_dark", Vector3(xw - 1.05, y1 - 0.18, z), Vector3(xw - 0.1, y1 - 0.95, z), 0.04, 6, C_METAL)
	kit.box("lamp", Vector3(0.65, 0.06, 2.6), Vector3(xw - 0.55, y1 - 0.40, (z0 + z1) * 0.5), Basis.IDENTITY,
		Color(1.0, 0.68, 0.34, 0.65))
	# service plate (no CJK text; abstract glyph bars + hazard border)
	_fbox(kit, "metal_dark", xw - 0.14, xw - 0.02, y1 + 0.10, y1 + 0.78, z0 + 0.35, z1 - 0.35, C_DARK)
	_fbox(kit, "paint_yellow", xw - 0.15, xw - 0.02, y1 + 0.10, y1 + 0.17, z0 + 0.35, z1 - 0.35, C_PAINT_Y)
	for i in 4:
		kit.box("neon", Vector3(0.02, 0.07, 0.62), Vector3(xw - 0.155, y1 + 0.46, z0 + 0.85 + float(i) * 1.05),
			Basis.IDENTITY, Color(1.0, 0.42, 0.14, 0.7) if i % 2 == 0 else Color(0.2, 0.8, 1.0, 0.65))
	# Rain streaks around the opening.
	for z in [z0 - 0.35, z1 + 0.35]:
		kit.box("rubber", Vector3(0.04, 2.2, 0.18), Vector3(xw - 0.055, y1 + 1.1, z), Basis.IDENTITY,
			Color(0.6, 0.65, 0.7))
	# Collision: keep the locked glass plane solid.
	_solid(ctx, xw - 0.08, xw + 0.10, y0, y1, dz0 - 0.12, dz1 + 0.12, false)


static func _balcony(kit, x: float, y: float, z_face: float, has_ac: bool) -> void:
	var w := 3.4
	var d := 1.35
	_fbox(kit, "concrete_dark", x - w * 0.5, x + w * 0.5, y, y + 0.22, z_face - 0.05, z_face + d, C_CONC_WARM)
	_fbox(kit, "metal_dark", x - w * 0.5, x + w * 0.5, y + 0.22, y + 0.26, z_face + d - 0.06, z_face + d, C_DARK)
	# Glass railing.
	_fbox(kit, "glass_rail", x - w * 0.5 + 0.06, x + w * 0.5 - 0.06, y + 0.26, y + 0.98, z_face + d - 0.05, z_face + d - 0.01, Color.WHITE)
	_fbox(kit, "steel", x - w * 0.5 + 0.04, x + w * 0.5 - 0.04, y + 0.98, y + 1.05, z_face + d - 0.07, z_face + d + 0.02, C_METAL)
	for sx in [-1.0, 1.0]:
		_fbox(kit, "steel_dark", x + sx * (w * 0.5 - 0.08) - 0.03, x + sx * (w * 0.5 - 0.08) + 0.03,
			y + 0.26, y + 1.05, z_face + d - 0.07, z_face + d - 0.01, C_METAL)
	# Lit sliding door behind the balcony.
	_fbox(kit, "glass_warm", x - 0.75, x + 0.75, y + 0.22, y + 2.2, z_face - 0.08, z_face - 0.04, Color.WHITE)
	_fbox(kit, "metal", x - 0.85, x + 0.85, y + 0.22, y + 2.28, z_face - 0.10, z_face - 0.06, C_METAL)
	if has_ac:
		_fbox(kit, "metal", x + w * 0.5 - 0.95, x + w * 0.5 - 0.18, y + 0.26, y + 0.85, z_face + d - 0.45, z_face + d - 0.10, C_METAL)
		for i in 4:
			_fbox(kit, "metal_dark", x + w * 0.5 - 0.88, x + w * 0.5 - 0.25, y + 0.32 + float(i) * 0.13,
				y + 0.36 + float(i) * 0.13, z_face + d - 0.09, z_face + d - 0.06, C_DARK)
	# Laundry line / plant box.
	if not has_ac:
		kit.tube("steel_dark", Vector3(x - 1.1, y + 1.7, z_face + d - 0.15), Vector3(x + 1.1, y + 1.7, z_face + d - 0.15), 0.018, 4, C_METAL)
		_fbox(kit, "concrete_dark", x - 0.5, x + 0.5, y + 0.26, y + 0.55, z_face + d - 0.55, z_face + d - 0.25, C_CONC)


static func _helipad(kit, ctx: Dictionary, center: Vector3, radius: float) -> void:
	kit.ring("paint_white", radius - 0.22, radius, Vector3(center.x, center.y + 0.012, center.z), 48, C_PAINT_W)
	kit.ring("paint_yellow", radius - 2.2, radius - 2.02, Vector3(center.x, center.y + 0.012, center.z), 48, C_PAINT_Y)
	# H bars.
	_fbox(kit, "paint_white", center.x - 1.45, center.x - 0.95, center.y + 0.012, center.y + 0.018,
		center.z - 2.6, center.z + 2.6, C_PAINT_W)
	_fbox(kit, "paint_white", center.x + 0.95, center.x + 1.45, center.y + 0.012, center.y + 0.018,
		center.z - 2.6, center.z + 2.6, C_PAINT_W)
	_fbox(kit, "paint_white", center.x - 1.45, center.x + 1.45, center.y + 0.012, center.y + 0.018,
		center.z - 0.32, center.z + 0.32, C_PAINT_W)
	# Corner lights.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("neon", Vector3(0.16, 0.07, 0.16),
				Vector3(center.x + sx * radius * 0.72, center.y + 0.05, center.z + sz * radius * 0.72),
				Basis.IDENTITY, Color(1.0, 0.62, 0.18, 0.8))


static func _aviation_light(kit, p: Vector3) -> void:
	kit.cyl("metal_dark", 0.16, 0.13, 0.16, p + Vector3(0, 0.08, 0), Basis.IDENTITY, 10, C_DARK)
	kit.cyl("neon", 0.10, 0.10, 0.12, p + Vector3(0, 0.22, 0), Basis.IDENTITY, 10, Color(1.0, 0.07, 0.04, 1.0))


static func _louver_band(kit, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, front: bool) -> void:
	var z := z1 if front else z0
	var count := maxi(3, int((y1 - y0) / 0.22))
	for i in count:
		var y := y0 + float(i) * (y1 - y0) / float(count)
		kit.box("metal_dark", Vector3(x1 - x0, 0.10, 0.12), Vector3((x0 + x1) * 0.5, y, z + (0.10 if front else -0.10)),
			Basis.IDENTITY, C_DARK)


static func _louver_panel(kit, center: Vector3, size: Vector2, out_n: Vector3, neon_col: Color) -> void:
	var w := size.x
	var h := size.y
	var n := out_n.normalized()
	var waxis := Vector3.UP.cross(n).normalized()
	if waxis.length_squared() < 0.01:
		waxis = Vector3.RIGHT
	var basis := Basis(waxis, Vector3.UP, n)
	kit.box("metal_dark", Vector3(w, h, 0.12), center, basis, C_DARK)
	for i in 5:
		var y := -h * 0.5 + 0.12 + float(i) * (h - 0.2) / 4.0
		kit.box("steel_dark", Vector3(w - 0.14, 0.05, 0.05), center + Vector3.UP * y + n * 0.08, basis, C_METAL)
	kit.box("neon", Vector3(0.08, 0.05, 0.03),
		center + waxis * (w * 0.5 - 0.16) + Vector3.UP * (h * 0.5 - 0.16) + n * 0.07,
		basis, neon_col)


# ------------------------------------------------------------------ signage / paint
static func _billboard(kit, base: Vector3, size: Vector2, facing: float,
		neon_a: Color, neon_b: Color) -> void:
	var w := size.x
	var h := size.y
	var z := base.z + facing * 0.6
	for sx in [-1.0, 1.0]:
		kit.box("steel_dark", Vector3(0.28, h + 5.0, 0.28), Vector3(base.x + sx * (w * 0.5 - 0.5), base.y + (h + 5.0) * 0.5, base.z),
			Basis.IDENTITY, C_METAL)
	kit.box("metal_dark", Vector3(w, h, 0.30), Vector3(base.x, base.y + h * 0.5 + 2.4, base.z), Basis.IDENTITY, C_DARK)
	kit.box("sign", Vector3(w - 0.3, h - 0.3, 0.06), Vector3(base.x, base.y + h * 0.5 + 2.4, z), Basis.IDENTITY, Color(0.030, 0.038, 0.050))
	for i in 5:
		var bx := base.x - w * 0.5 + 0.9 + float(i) * (w - 1.8) / 4.0
		kit.box("neon", Vector3(0.09, h - 0.9, 0.06), Vector3(bx, base.y + h * 0.5 + 2.4, z + facing * 0.05),
			Basis.IDENTITY, neon_a if i % 2 == 0 else neon_b)
	kit.box("neon", Vector3(w, 0.06, 0.06), Vector3(base.x, base.y + h + 2.45, z + facing * 0.06), Basis.IDENTITY, neon_b)
	kit.box("neon", Vector3(w, 0.06, 0.06), Vector3(base.x, base.y + 2.35, z + facing * 0.06), Basis.IDENTITY, neon_a)


static func _wall_sign(kit, center: Vector3, size: Vector2, out_n: Vector3, neon_a: Color, neon_b: Color,
		_dummy := 1.0, face_tint := Color(0.035, 0.045, 0.058)) -> void:
	var w := size.x
	var h := size.y
	var n := out_n.normalized()
	var waxis := Vector3.UP.cross(n).normalized()
	if waxis.length_squared() < 0.01:
		waxis = Vector3.RIGHT
	var basis := Basis(waxis, Vector3.UP, n)
	var c := center + n * 0.02
	# Back plate.
	kit.box("metal_dark", Vector3(w, h, 0.16), c, basis, C_DARK)
	# Emissive face.
	var f := c + n * 0.10
	kit.box("sign", Vector3(w - 0.35, h - 0.35, 0.05), f, basis, Color(0.020, 0.035, 0.060))
	# Neon border.
	var bt := 0.08
	for sy: float in [-1.0, 1.0]:
		var p := f + Vector3.UP * (sy * (h * 0.5 - 0.10)) + n * 0.04
		kit.box("neon", Vector3(w - 0.2, bt, 0.05), p, basis, neon_b)
	for sx: float in [-1.0, 1.0]:
		var p := f + waxis * (sx * (w * 0.5 - 0.10)) + n * 0.04
		kit.box("neon", Vector3(bt, h - 0.2, 0.05), p, basis, neon_b)
	# Bold screen glyphs (read from 20 m; not a flat white panel).
	for i in 4:
		var px := -w * 0.30 + float(i) * w * 0.20
		var bw := maxf(0.16, w * 0.045)
		var p := f + waxis * px + Vector3.UP * (-h * 0.10) + n * 0.055
		kit.box("neon", Vector3(bw, h * 0.50, 0.05), p, basis, neon_a if i % 2 == 0 else neon_b)
		var p2 := f + waxis * px + Vector3.UP * (h * 0.30) + n * 0.055
		kit.box("neon", Vector3(w * 0.13, maxf(0.10, h * 0.05), 0.05), p2, basis, neon_a)
	kit.box("neon", Vector3(w * 0.58, maxf(0.12, h * 0.055), 0.05),
		f + Vector3.UP * (-h * 0.28) + n * 0.055, basis, neon_b)
	kit.box("neon", Vector3(w * 0.34, maxf(0.10, h * 0.045), 0.05),
		f + Vector3.UP * (h * 0.36) + n * 0.055, basis, neon_a)


static func _blade_sign(kit, center: Vector3, size: Vector2, _facing: float, neon_a: Color, neon_b: Color) -> void:
	var w := size.x
	var h := size.y
	kit.box("steel_dark", Vector3(0.22, h, 0.22), center, Basis.IDENTITY, C_METAL)
	kit.box("metal_dark", Vector3(w, h, 0.24), center + Vector3(w * 0.5, 0, 0), Basis.IDENTITY, C_DARK)
	for sz: float in [-1.0, 1.0]:
		var z := center.z + sz * 0.15
		kit.box("sign", Vector3(w - 0.3, h - 0.4, 0.03), center + Vector3(w * 0.5, 0, z), Basis.IDENTITY, Color(0.030, 0.038, 0.050))
		for i in 7:
			kit.box("neon", Vector3(w - 0.7, 0.10, 0.04),
				center + Vector3(w * 0.5, -h * 0.4 + float(i) * h * 0.13, z + sz * 0.03),
				Basis.IDENTITY, neon_a if i % 2 == 0 else neon_b)


static func _paint_chevron(kit, center: Vector3, half_w: float, depth: float, col: Color, forward := true) -> void:
	var mat := "paint_yellow" if col.r > 0.8 and col.g > 0.5 else "paint_white"
	var y := center.y + 0.014
	var angle := 0.65
	var arm_len := half_w * 0.68
	var tip_z := center.z + depth * 0.35
	for sx: float in [-1.0, 1.0]:
		var px := center.x + sx * (arm_len * 0.5 * cos(angle))
		var pz := tip_z - arm_len * 0.5 * sin(angle)
		kit.box_rot(mat, Vector3(arm_len, 0.008, 0.32), Vector3(px, y, pz),
			Vector3(0.0, sx * angle, 0.0), col)
	if forward:
		kit.box(mat, Vector3(0.24, 0.008, depth * 1.1),
			Vector3(center.x, y, tip_z - depth * 0.65), Basis.IDENTITY, col)


static func _build_c_jump_graffiti(root: Node3D, origin: Vector3) -> void:
	var lbl := Label3D.new()
	lbl.name = "CJumpGraffiti"
	lbl.text = "从这里往下跳"
	lbl.font_size = 132
	lbl.outline_size = 24
	lbl.pixel_size = 0.0085 * U
	lbl.modulate = Color(1.0, 0.84, 0.14, 1.0)
	lbl.outline_modulate = Color(0.06, 0.04, 0.02, 0.96)
	lbl.shaded = false
	lbl.double_sided = true
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var font_path := "res://" + "runtime/fonts/shared/" + "DroidSansFallbackFull.ttf"
	if ResourceLoader.exists(font_path):
		var f := FontFile.new()
		if f.load_dynamic_font(font_path) == OK:
			lbl.font = f
	lbl.position = (Vector3(18.08, C_TOP + 4.70, 1975.85) + origin) * U
	lbl.basis = Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.FORWARD, deg_to_rad(5.0))
	root.add_child(lbl)


static func _dash_line(kit, a: Vector2, b: Vector2, y: float, width: float, dash: float, gap: float, col: Color) -> void:
	var d := b - a
	var total := d.length()
	if total < 0.1:
		return
	var dir := d / total
	var n := int(total / (dash + gap))
	var yaw := atan2(-dir.y, dir.x)
	for i in n:
		var s := float(i) * (dash + gap) + dash * 0.5
		var c := a + dir * s
		kit.box("paint_yellow", Vector3(dash, 0.012, width), Vector3(c.x, y, c.y), Basis(Vector3.UP, yaw), col)


static func _puddle(kit, p: Vector3, size: Vector2, rot: float) -> void:
	kit.box_rot("puddle", Vector3(size.x, 0.006, size.y),
		Vector3(p.x, p.y + 0.004, p.z), Vector3(0.0, rot, 0.0), Color.WHITE)


static func _streaks(kit, _zone: String, x: float, z: float, h: float, y0: float, y1: float) -> void:
	# Dark rain run-off strips on a façade (near detail only).
	for i in 5:
		var dx := -0.9 + float(i) * 0.45
		kit.box("rubber", Vector3(0.07, y1 - y0, 0.02), Vector3(x + dx, (y0 + y1) * 0.5, z + 0.03),
			Basis.IDENTITY, Color(0.5, 0.55, 0.6))


static func _cable(kit, a: Vector3, b: Vector3, r: float, segments: int) -> void:
	var prev := a
	for i in range(1, segments + 1):
		var t := float(i) / float(segments)
		var p := a.lerp(b, t)
		p.y -= sin(PI * t) * 0.35
		kit.tube("steel_dark", prev, p, r, 5, C_METAL)
		prev = p


# ------------------------------------------------------------------ collision meta
static func _solid(ctx: Dictionary, x0: float, x1: float, y0: float, y1: float,
		z0: float, z1: float, walkable := false) -> void:
	var o: Vector3 = ctx.origin
	var box := AABB(Vector3(x0, y0, z0) * U + o * U,
		Vector3(maxf(x1 - x0, 0.02), maxf(y1 - y0, 0.02), maxf(z1 - z0, 0.02)) * U)
	ctx.solids.append(box)
	if walkable:
		ctx.walkables.append(box)


static func _platform(ctx: Dictionary, cx: float, cz: float, hx: float, hz: float, top: float) -> void:
	var o: Vector3 = ctx.origin
	ctx.platforms.append({
		"c": Vector3(cx, top, cz) * U + o * U,
		"hx": hx * U, "hz": hz * U, "h": (top + o.y) * U,
	})


## 设备/棚屋类实体的顶面注册为可站立平台：尺寸取完整矩形，高度取实体顶面。
## 与 _solid 的 AABB 顶面严格对齐，避免“站在箱顶却判在空中”。
static func _platform_box(ctx: Dictionary, x0: float, x1: float, z0: float, z1: float, top: float) -> void:
	var o: Vector3 = ctx.origin
	ctx.platforms.append({
		"c": Vector3((x0 + x1) * 0.5, top, (z0 + z1) * 0.5) * U + o * U,
		"hx": (x1 - x0) * 0.5 * U, "hz": (z1 - z0) * 0.5 * U, "h": (top + o.y) * U,
	})


static func _cover(ctx: Dictionary, x: float, y: float, z: float, r: float, h: float, cam := false) -> void:
	var o: Vector3 = ctx.origin
	ctx.cover.append({
		"c": Vector3(x, y, z) * U + o * U,
		"r": (r + 1.2) * U,
		"h": h * U,
		"cam": cam,
	})


static func _cutout(ctx: Dictionary, x0: float, x1: float, z0: float, z1: float, h: float) -> void:
	var o: Vector3 = ctx.origin
	ctx.nav_cutouts.append({
		"rect": Rect2(Vector2(x0 + o.x, z0 + o.z) * U, Vector2(x1 - x0, z1 - z0) * U),
		"surface_y": (B_DECK + o.y) * U,
		"height": h * U,
		"pad": "actor",
		"sight": true,
	})


static func _region_poly(x0: float, x1: float, z0: float, z1: float, y: float, id: String,
		o := Vector3.ZERO) -> Dictionary:
	return {
		"poly": PackedVector2Array([
			Vector2(x0 + o.x, z0 + o.z) * U, Vector2(x1 + o.x, z0 + o.z) * U,
			Vector2(x1 + o.x, z1 + o.z) * U, Vector2(x0 + o.x, z1 + o.z) * U]),
		"y0": (y + o.y) * U, "y1": (y + o.y) * U, "id": id,
	}


# ------------------------------------------------------------------ lights
static func _lights(root: Node3D, ctx: Dictionary) -> void:
	var o: Vector3 = ctx.origin
	# A roof.
	_omni(root, Vector3(0.0, 84.0, 1798.0) + o, Color(0.70, 0.82, 1.0), 8.0, 48.0)
	_omni(root, Vector3(-11.0, 83.0, 1795.0) + o, Color(1.0, 0.62, 0.30), 5.0, 20.0)
	_omni(root, Vector3(12.0, 82.5, 1806.0) + o, Color(1.0, 0.52, 0.22), 4.2, 22.0)
	_omni(root, Vector3(0.0, 82.0, 1814.0) + o, Color(0.72, 0.86, 1.0), 7.0, 22.0)
	_omni(root, Vector3(0.0, 81.2, 1818.6) + o, Color(1.0, 0.62, 0.30), 7.5, 15.0)
	_omni(root, Vector3(0.0, 82.4, 1784.0) + o, Color(1.0, 0.72, 0.42), 5.0, 16.0)
	# ---- deck lights: strong enough to read the S path, warm/cool alternating ----
	for i in 9:
		var z := 1841.5 + float(i) * 8.4
		var col := Color(0.86, 0.93, 1.0) if i % 2 == 0 else Color(1.0, 0.70, 0.40)
		_omni(root, Vector3(2.2, B_DECK + 3.95, z) + o, col, 7.5, 21.0)
	for z in [1855.0, 1871.0, 1887.0]:
		_omni(root, Vector3(4.6 if z != 1871.0 else -4.6, B_DECK + 3.4, z) + o,
			Color(1.0, 0.62, 0.30), 5.5, 14.0)
	_omni(root, Vector3(0.0, B_DECK + 4.2, 1908.0) + o, Color(1.0, 0.55, 0.22), 6.0, 16.0)
	_omni(root, Vector3(0.0, B_DECK + 3.2, 1841.5) + o, Color(1.0, 0.68, 0.34), 12.0, 22.0)
	for p in [Vector3(2.0, B_DECK + 2.2, 1855.0), Vector3(-2.0, B_DECK + 2.2, 1871.0),
			Vector3(2.0, B_DECK + 2.2, 1887.0)]:
		_omni(root, p + o, Color(0.35, 0.65, 1.0), 3.0, 7.0)
	# B tower west-face wash (reveals the curtain wall from A / the deck).
	for z in [1850.0, 1875.0, 1900.0]:
		_omni(root, Vector3(6.3, 83.0, z) + o, Color(0.62, 0.78, 1.0), 10.0, 22.0)
	# Door interior: warm near light + cooler depth light + deck spill.
	_omni(root, Vector3(6.7, B_DECK + 1.9, 1841.5) + o, Color(1.0, 0.64, 0.30), 3.4, 8.0)
	_omni(root, Vector3(11.3, B_DECK + 1.8, 1841.4) + o, Color(0.45, 0.62, 1.0), 2.2, 6.0)
	_omni(root, Vector3(13.25, B_DECK + 1.6, 1841.5) + o, Color(0.38, 0.55, 1.0), 2.4, 5.0)
	_omni(root, Vector3(4.7, B_DECK + 2.4, 1841.6) + o, Color(1.0, 0.55, 0.25), 1.2, 4.5)
	_omni(root, Vector3(6.2, B_DECK + 1.7, 1841.5) + o, Color(1.0, 0.58, 0.26), 3.4, 6.5)
	# Skybridge.
	_omni(root, Vector3(0.0, BR_TOP + 2.8, BR_CZ) + o, Color(0.72, 0.88, 1.0), 6.5, 16.0)
	_omni(root, Vector3(0.0, BR_TOP + 1.8, BR_CZ - BR_HZ + 0.8) + o, Color(1.0, 0.66, 0.34), 12.0, 14.0)
	_omni(root, Vector3(0.0, BR_TOP + 0.8, BR_CZ + BR_HZ - 1.0) + o, Color(0.55, 0.78, 1.0), 5.0, 8.0)
	_omni(root, Vector3(0.0, BR_TOP + 0.6, BR_CZ + 3.0) + o, Color(0.25, 0.75, 1.0), 2.0, 6.0)
	# C roof.
	_omni(root, Vector3(0.0, C_TOP + 4.6, 1962.0) + o, Color(0.70, 0.84, 1.0), 16.0, 50.0)
	_omni(root, Vector3(0.0, C_TOP + 9.0, 1978.0) + o, Color(0.58, 0.74, 1.0), 9.0, 34.0)
	_omni(root, Vector3(-12.0, C_TOP + 2.8, 1974.0) + o, Color(1.0, 0.62, 0.30), 5.0, 20.0)
	_omni(root, Vector3(10.0, C_TOP + 2.8, 1971.0) + o, Color(1.0, 0.55, 0.22), 4.5, 22.0)
	_omni(root, Vector3(0.0, C_TOP + 2.4, 1984.0) + o, Color(0.50, 0.80, 1.0), 4.0, 18.0)
	_omni(root, Vector3(15.0, C_TOP + 3.0, 1966.0) + o, Color(0.60, 0.78, 1.0), 4.0, 18.0)
	_omni(root, Vector3(0.0, C_TOP - 2.5, C_Z0 - 1.6) + o, Color(1.0, 0.62, 0.30), 3.5, 8.0)


static func _omni(root: Node3D, pos_m: Vector3, color: Color, energy: float, range_m: float,
		attenuation := 1.1) -> OmniLight3D:
	if energy < 4.5:
		return null
	var l := OmniLight3D.new()
	l.position = pos_m * U
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m * U
	l.omni_attenuation = attenuation
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = minf(range_m * 1.4, 18.0) * U
	l.distance_fade_length = minf(range_m * 0.6, 8.0) * U
	root.add_child(l)
	return l
