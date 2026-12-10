extends RefCounted
## ============================================================================
## 主路线近景 V4（下城区「地下熔炉蒸汽城」重工业高精 PBR 升级版）
## （A 楼起点 & 楼顶竞技场共用 / B 停车坪与 320m 工业巨塔 / 钢桁架连廊 / C 楼顶）
##
## 全部设计坐标用米；落进 Godot 时统一乘 U = 1 / 0.547。
## 物理结构、碰撞盒 (solids / walls / cover / platforms / nav_cutouts)、导航与
## 三处跑酷引导标记（A出生点圆环+箭头、B楼S弯障碍与转向箭头、C楼涂鸦立牌与跳水箭头）
## 100% 保持精确一致。
## ============================================================================

const KitLib := preload("res://rooftop_parkour/src/route/route_kit.gd")
const MatLib := preload("res://rooftop_parkour/src/route/route_mats.gd")

const U := 1.0 / 0.547
# Both rooftop arenas bake this route. Bump the revision when its geometry changes.
const ROUTE_GEOMETRY_REVISION := 3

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
const A_BASE_Z0 := A_CZ - A_BASE_HZ
const A_BASE_Z1 := A_ROOF_Z1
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

# V4 Brutalist Concrete / Black-Iron / Furnace Palette (vertex COLOR tints).
const C_CONC := Color(0.98, 0.97, 0.99)
const C_CONC_COOL := Color(0.90, 0.93, 0.98)
const C_CONC_WARM := Color(1.00, 0.94, 0.88)
const C_BRICK := Color(1.00, 0.92, 0.88)
const C_DARK := Color(0.86, 0.89, 0.94)
const C_METAL := Color(0.96, 0.99, 1.03)
const C_METAL_WARM := Color(1.04, 0.95, 0.86)
const C_PAINT_W := Color(1.0, 1.0, 1.0)
const C_PAINT_Y := Color(1.0, 1.0, 1.0)
const C_RAIL := Color(0.92, 0.96, 1.0)

const COL_FURNACE := Color(1.0, 0.50, 0.14, 0.95)
const COL_TUNGSTEN := Color(1.0, 0.68, 0.34, 0.88)
const COL_STEEL_CYAN := Color(0.46, 0.82, 1.0, 0.78)
const COL_CRIMSON := Color(1.0, 0.14, 0.20, 0.95)

static var _mats_cache := {}


static func build(origin: Vector3 = Vector3.ZERO) -> Dictionary:
	if _mats_cache.is_empty():
		_mats_cache = MatLib.build()
	var root := Node3D.new()
	root.name = "Arena_rooftop_route"
	if "--rooftop-capture" in OS.get_cmdline_user_args():
		root.tree_entered.connect(func() -> void:
			var cs := root.get_tree().current_scene
			if cs != null:
				cs.set_meta(&"skip_shader_warmup", true), CONNECT_ONE_SHOT)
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
		_region_poly(-A_BASE_HX, A_BASE_HX, A_BASE_Z0, A_BASE_Z1, A_BASE_TOP, "a_base", origin),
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
		"route_geometry_revision": ROUTE_GEOMETRY_REVISION,
		"name_cn": "悬流踏破云飞",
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
#  A 楼 —— 60×60 粗野主义清水混凝土重工基座到 70 m，40×40 耐火砖/混凝土塔楼到 80 m
# ============================================================================
static func _build_a(kit, ctx: Dictionary) -> void:
	kit.set_zone("A")

	# ---- structural volumes / collision (A north/south face ends cleanly at A_ROOF_Z1 so A jumps straight to B) ----
	_solid(ctx, -A_BASE_HX, A_BASE_HX, 0.0, A_BASE_TOP, A_BASE_Z0, A_BASE_Z1, true)
	_solid(ctx, -A_TOP_HX, A_TOP_HX, A_BASE_TOP, A_ROOF, A_CZ - A_TOP_HZ, A_CZ + A_TOP_HZ, true)
	_solid(ctx, -A_TOP_HX, A_TOP_HX, A_ROOF - 0.4, A_ROOF, A_ROOF_Z0, A_CZ - A_TOP_HZ, true)
	_platform(ctx, 0.0, (A_ROOF_Z0 + A_ROOF_Z1) * 0.5, A_TOP_HX, (A_ROOF_Z1 - A_ROOF_Z0) * 0.5, A_ROOF)
	_platform(ctx, 0.0, (A_BASE_Z0 + A_BASE_Z1) * 0.5, A_BASE_HX, (A_BASE_Z1 - A_BASE_Z0) * 0.5, A_BASE_TOP)

	# ---- V4 base façade (0..70): brutalist concrete + refractory brick + mega-ribs ----
	# The slab caps the curtains. The end walls own the shell returns at each corner.
	var curtain_top := A_BASE_TOP - 0.58
	var landing_face := A_BASE_Z1 - 0.12
	_curtain(kit, "facade_office", Vector3(-A_BASE_HX, 0, landing_face),
		Vector3(A_BASE_HX, 0, landing_face), 0.0, curtain_top, Vector3(0, 0, 1), 3.0, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_BASE_HX, 0, A_BASE_Z0),
		Vector3(-A_BASE_HX, 0, A_BASE_Z0), 0.0, curtain_top, Vector3(0, 0, -1), 3.0, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_BASE_HX, 0, A_BASE_Z1),
		Vector3(A_BASE_HX, 0, A_BASE_Z0), 0.0, curtain_top, Vector3(1, 0, 0), 3.0, 3.5,
		C_CONC, Vector2(0.80, 0.68), Vector2i.ZERO)
	_curtain(kit, "facade_office", Vector3(-A_BASE_HX, 0, A_BASE_Z0),
		Vector3(-A_BASE_HX, 0, A_BASE_Z1), 0.0, curtain_top, Vector3(-1, 0, 0), 3.0, 3.5,
		C_CONC, Vector2(0.68, 0.80), Vector2i.ZERO)

	# External Neo-Brutalist battered concrete load-bearing buttress ribs along base (none protruding into A->B gap)
	for bi in 5:
		var off := -24.0 + float(bi) * 12.0
		kit.tapered_box("concrete", Vector3(off, 0.0, A_BASE_Z0 - 0.9),
			Vector2(2.2, 2.2), Vector2(1.15, 0.85), A_BASE_TOP - 0.6,
			Vector2(0.0, 0.65), 0.0, C_CONC)
		var rib_z := A_CZ + off
		if rib_z <= A_BASE_Z1 - 2.0:
			for sx: float in [-1.0, 1.0]:
				kit.tapered_box("concrete", Vector3(sx * (A_BASE_HX + 0.9), 0.0, rib_z),
					Vector2(2.2, 2.2), Vector2(0.85, 1.15), A_BASE_TOP - 0.6,
					Vector2(-sx * 0.65, 0.0), 0.0, C_CONC)
	# Corner monumental concrete pylons + dark refractory brick upper interlayer (flush at A_BASE_Z1)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var pz0: float = (A_BASE_Z0 - 0.95) if sz < 0.0 else (A_BASE_Z1 - 1.90)
			var pz1: float = (A_BASE_Z0 + 0.95) if sz < 0.0 else A_BASE_Z1 - 0.07
			_fbox(kit, "concrete_dark", sx * A_BASE_HX - 0.95, sx * A_BASE_HX + 0.95,
				0.0, A_BASE_TOP - 0.04, pz0, pz1, C_CONC)
	_band(kit, "brick_dark", -A_BASE_HX - 0.22, A_BASE_HX + 0.22, A_BASE_TOP - 4.8, A_BASE_TOP - 1.2,
		A_BASE_Z0 - 0.22, A_BASE_Z1, C_BRICK)
	_band(kit, "concrete_dark", -A_BASE_HX - 0.48, A_BASE_HX + 0.48, A_BASE_TOP - 1.2, A_BASE_TOP - 0.075,
		A_BASE_Z0 - 0.48, A_BASE_Z1, C_CONC)

	# Base roof slab + parapet (flush at A_BASE_Z1, no overhang into jump gap)
	_fbox(kit, "roof", -A_BASE_HX + 0.04, A_BASE_HX - 0.04, 69.35, 70.0, A_BASE_Z0 + 0.04, A_BASE_Z1 - 0.04, C_CONC_COOL)
	_parapet_rect(kit, ctx, -A_BASE_HX, A_BASE_HX, A_BASE_Z0, A_BASE_Z1,
		A_BASE_TOP, 0.9, 0.16, C_CONC, true)

	# ---- V4 upper tower shell (70..80): refractory brick interlayer + concrete mega-ribs ----
	var upper_landing_face := A_CZ + A_TOP_HZ - 0.05
	_curtain(kit, "facade_office", Vector3(-A_TOP_HX, 0, upper_landing_face),
		Vector3(A_TOP_HX, 0, upper_landing_face), A_BASE_TOP, A_ROOF - 2.2,
		Vector3(0, 0, 1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_TOP_HX, 0, A_CZ - A_TOP_HZ),
		Vector3(-A_TOP_HX, 0, A_CZ - A_TOP_HZ), A_BASE_TOP, A_ROOF - 2.2, Vector3(0, 0, -1), 2.9, 3.5, C_CONC)
	_curtain(kit, "facade_office", Vector3(A_TOP_HX, 0, A_CZ + A_TOP_HZ),
		Vector3(A_TOP_HX, 0, A_CZ - A_TOP_HZ), A_BASE_TOP, A_ROOF - 2.2, Vector3(1, 0, 0), 2.9, 3.5,
		C_CONC, Vector2(0.73, 0.68), Vector2i.ZERO)
	_curtain(kit, "facade_office", Vector3(-A_TOP_HX, 0, A_CZ - A_TOP_HZ),
		Vector3(-A_TOP_HX, 0, A_CZ + A_TOP_HZ), A_BASE_TOP, A_ROOF - 2.2, Vector3(-1, 0, 0), 2.9, 3.5,
		C_CONC, Vector2(0.68, 0.73), Vector2i.ZERO)

	# Dark refractory brick mechanical belt (77.6..79.4) + heavy concrete cornice lip (79.4..80.0)
	_band(kit, "brick_dark", -A_TOP_HX - 0.18, A_TOP_HX + 0.18, A_ROOF - 2.4, A_ROOF - 0.58,
		A_CZ - A_TOP_HZ - 0.18, A_CZ + A_TOP_HZ + 0.18, C_BRICK)
	_band(kit, "metal_dark", -A_TOP_HX - 0.42, A_TOP_HX + 0.42, A_BASE_TOP - 1.6, A_BASE_TOP + 0.18,
		A_CZ - A_TOP_HZ - 0.42, A_CZ + A_TOP_HZ + 0.42, C_DARK)
	# Recess the cornice cap below the roof slab so their faces never share a plane.
	_band(kit, "concrete_dark", -A_TOP_HX - 0.42, A_TOP_HX + 0.42, A_ROOF - 0.58, A_ROOF - 0.075,
		A_CZ - A_TOP_HZ - 0.42, A_CZ + A_TOP_HZ + 0.42, C_CONC)

	# External concrete buttress ribs & steel diagonal rakers on rear/side 70m terrace (none on +Z gap face!)
	for ri in 5:
		var roff := -16.0 + float(ri) * 8.0
		var sz := -1.0
		var rz := A_CZ + sz * (A_TOP_HZ + 0.55)
		kit.tapered_box("concrete", Vector3(roff, A_BASE_TOP, rz),
			Vector2(1.25, 1.35), Vector2(0.85, 0.55), 9.45, Vector2(0.0, -sz * 0.38), 0.0, C_CONC)
		if ri % 2 == 0:
			kit.i_beam("steel_dark", Vector3(roff, A_BASE_TOP + 0.3, A_CZ + sz * (A_TOP_HZ + 5.6)),
				Vector3(roff, A_ROOF - 1.1, A_CZ + sz * (A_TOP_HZ + 0.25)), 0.38, 0.24, 0.05, C_METAL)
			_fbox(kit, "concrete_dark", roff - 0.7, roff + 0.7, A_BASE_TOP, A_BASE_TOP + 0.85,
				A_CZ + sz * (A_TOP_HZ + 5.6) - 0.7, A_CZ + sz * (A_TOP_HZ + 5.6) + 0.7, C_CONC)
		for sx: float in [-1.0, 1.0]:
			var rx := sx * (A_TOP_HX + 0.55)
			kit.tapered_box("concrete", Vector3(rx, A_BASE_TOP, A_CZ + roff),
				Vector2(1.35, 1.25), Vector2(0.55, 0.85), 9.45, Vector2(-sx * 0.38, 0.0), 0.0, C_CONC)
			if ri % 2 == 0:
				kit.i_beam("steel_dark", Vector3(sx * (A_TOP_HX + 5.6), A_BASE_TOP + 0.3, A_CZ + roff),
					Vector3(sx * (A_TOP_HX + 0.25), A_ROOF - 1.1, A_CZ + roff), 0.38, 0.24, 0.05, C_METAL)

	# Recessed warm-orange furnace exhaust vents under A's crown cornice (east, west, south)
	for fx in [-12.0, -6.5, 6.5, 12.0]:
		_furnace_louver(kit, Vector3(fx, A_ROOF - 1.45, A_ROOF_Z1 + 0.20), Vector2(3.6, 1.25), Vector3(0, 0, 1))
	for fz in [1788.0, 1800.0, 1812.0]:
		_furnace_louver(kit, Vector3(-A_TOP_HX - 0.20, A_ROOF - 1.45, fz), Vector2(3.6, 1.25), Vector3(-1, 0, 0))
		_furnace_louver(kit, Vector3(A_TOP_HX + 0.20, A_ROOF - 1.45, fz), Vector2(3.6, 1.25), Vector3(1, 0, 0))

	# Heavy flanged black-iron geothermal steam headers + corner exhaust stacks on the 70m terrace
	for sx: float in [-1.0, 1.0]:
		kit.flanged_pipe("metal_dark", "steel_dark",
			Vector3(sx * 20.55, A_ROOF - 0.85, A_ROOF_Z0 + 1.5),
			Vector3(sx * 20.55, A_ROOF - 0.85, A_ROOF_Z1 - 0.5), 0.24, 5.5, 10, C_DARK, C_METAL)
		kit.flanged_pipe("metal_dark", "steel_dark",
			Vector3(sx * 24.5, A_BASE_TOP + 1.2, 1775.0),
			Vector3(sx * 24.5, A_BASE_TOP + 1.2, 1818.0), 0.42, 7.5, 12, C_DARK, C_METAL)
		# Terrace industrial smokestack at rear -Z corner (top at y=78.4 < 80.0)
		var sp := Vector3(sx * 25.5, A_BASE_TOP, 1775.0)
		kit.cyl("concrete", 1.55, 1.18, 8.4, sp + Vector3(0, 4.2, 0), Basis.IDENTITY, 16, C_CONC)
		for hy: float in [2.6, 5.4, 8.0]:
			kit.cyl("metal_dark", 1.52 - hy * 0.035, 1.52 - hy * 0.035, 0.22, sp + Vector3(0, hy, 0), Basis.IDENTITY, 16, C_DARK)
		kit.cyl("furnace", 0.96, 0.96, 0.24, sp + Vector3(0, 8.32, 0), Basis.IDENTITY, 14, COL_FURNACE)
		kit.steam_plume("steam_warm", sp + Vector3(0, 8.4, 0), 4.6, 7.8, 0.2 + sx * 0.15)

	# ---- Roof deck surface + rear service strip ----
	_fbox(kit, "roof", -A_TOP_HX + 0.04, A_TOP_HX - 0.04, A_ROOF - 0.35, A_ROOF, A_ROOF_Z0 + 0.04, A_ROOF_Z1 - 0.04, C_CONC_COOL)
	_fbox(kit, "concrete_dark", -A_TOP_HX, A_TOP_HX, A_ROOF - 0.30, A_ROOF - 0.02,
		A_ROOF_Z0, A_ROOF_Z0 + 0.55, C_CONC)
	# Expansion joints / painted lanes.
	for x in [-14.0, -7.0, 0.0, 7.0, 14.0]:
		_fbox(kit, "concrete_dark", x - 0.035, x + 0.035, A_ROOF + 0.002, A_ROOF + 0.006,
			A_ROOF_Z0 + 1.2, A_ROOF_Z1 - 0.6, C_CONC)

	# ==== MANDATORY GUIDANCE (1): A楼出生点圆环、"A"地标、正前方3个黄色地面引导箭头与起跳大箭头 ====
	_fbox(kit, "paint_yellow", -0.07, 0.07, A_ROOF + 0.008, A_ROOF + 0.016, 1786.0, 1818.6, C_PAINT_Y)
	for z in [1794.0, 1798.0, 1802.0, 1806.0, 1810.0, 1814.0, 1818.0]:
		_fbox(kit, "paint_white", -3.4, -0.9, A_ROOF + 0.009, A_ROOF + 0.017, z - 0.10, z + 0.10, C_PAINT_W)
		_fbox(kit, "paint_white", 0.9, 3.4, A_ROOF + 0.010, A_ROOF + 0.018, z - 0.10, z + 0.10, C_PAINT_W)

	# Parapets: west/east/back, and the south edge with a 9 m take-off gap (100% unchanged collision).
	_parapet_x(kit, ctx, -A_TOP_HX + 0.22, A_ROOF_Z0 + 0.3, A_ROOF_Z1, A_ROOF, 1.05, 0.36, C_CONC, 1.0, Vector2(0.10, 0.40))
	_parapet_x(kit, ctx, A_TOP_HX - 0.22, A_ROOF_Z0 + 0.3, A_ROOF_Z1, A_ROOF, 1.05, 0.36, C_CONC, -1.0, Vector2(0.10, 0.40))
	_parapet_z(kit, ctx, A_ROOF_Z0 + 0.22, -A_TOP_HX, A_TOP_HX, A_ROOF, 1.05, 0.36, C_CONC, 1.0)
	_parapet_z(kit, ctx, A_ROOF_Z1 - 0.22, -A_TOP_HX, -A_JUMP_GAP, A_ROOF, 1.05, 0.36, C_CONC, -1.0)
	_parapet_z(kit, ctx, A_ROOF_Z1 - 0.22, A_JUMP_GAP, A_TOP_HX, A_ROOF, 1.05, 0.36, C_CONC, -1.0)

	# Take-off curb, hazard paint, edge lights + big jump chevron.
	_fbox(kit, "concrete_dark", -A_JUMP_GAP, A_JUMP_GAP, A_ROOF, A_ROOF + 0.13,
		A_ROOF_Z1 - 0.42, A_ROOF_Z1 - 0.14, C_CONC)
	_fbox(kit, "paint_yellow", -A_JUMP_GAP + 0.2, A_JUMP_GAP - 0.2, A_ROOF + 0.132, A_ROOF + 0.145,
		A_ROOF_Z1 - 0.44, A_ROOF_Z1 - 0.12, C_PAINT_Y)
	for i in 12:
		var x := -A_JUMP_GAP + 0.45 + float(i) * (A_JUMP_GAP * 2.0 - 0.9) / 11.0
		_fbox(kit, "rubber", x - 0.22, x + 0.22, A_ROOF + 0.146, A_ROOF + 0.152,
			A_ROOF_Z1 - 0.44, A_ROOF_Z1 - 0.12, Color(0.8, 0.8, 0.8))
	for sx in [-1.0, 1.0]:
		kit.box("lamp", Vector3(0.24, 0.12, 0.24), Vector3(sx * (A_JUMP_GAP + 0.35), A_ROOF + 0.20, A_ROOF_Z1 - 0.25),
			Basis.IDENTITY, COL_FURNACE)
		kit.box("metal_dark", Vector3(0.32, 0.08, 0.32), Vector3(sx * (A_JUMP_GAP + 0.35), A_ROOF + 0.10, A_ROOF_Z1 - 0.25),
			Basis.IDENTITY, C_DARK)
	kit.box("neon", Vector3(A_JUMP_GAP * 2.0 - 0.4, 0.045, 0.045),
		Vector3(0.0, A_ROOF + 0.04, A_ROOF_Z1 - 0.16), Basis.IDENTITY, COL_FURNACE)
	# Take-off chevrons (3 ground chevrons pointing +Z toward Building B, clear of the raised curb).
	for z in [1804.6, 1809.4, 1814.2]:
		_paint_chevron(kit, Vector3(0.0, A_ROOF, z), 4.0, 1.8, Color(1.0, 0.72, 0.12, 1.0), false)

	# Spawn ring + 3 forward yellow chevrons (z = 1795.2, 1796.35, 1797.5).
	kit.ring("paint_white", 2.02, 2.45, Vector3(0.0, A_ROOF + 0.010, 1792.0), 56, C_PAINT_W)
	kit.ring("neon", 2.47, 2.55, Vector3(0.0, A_ROOF + 0.014, 1792.0), 56, Color(0.35, 0.82, 1.0, 0.65))
	kit.ring("neon", 2.72, 2.80, Vector3(0.0, A_ROOF + 0.014, 1792.0), 56, Color(1.0, 0.56, 0.18, 0.55))
	for i in 3:
		_paint_chevron(kit, Vector3(0.0, A_ROOF, 1795.2 + float(i) * 1.15), 1.6, 1.0,
			Color(1.0, 0.72, 0.12, 1.0), false)

	# ---- roof machinery (exact collision envelopes preserved) ----
	_machine_room(kit, ctx, Vector3(-12.5, A_ROOF, 1787.0), Vector3(7.0, 3.6, 5.0))
	_hvac(kit, ctx, Vector3(12.5, A_ROOF, 1786.5), 2, 0.0)
	_water_tank(kit, ctx, Vector3(-12.5, A_ROOF, 1811.5), 2.35, 3.45)
	_antenna_mast(kit, ctx, Vector3(14.0, A_ROOF, 1813.0), 14.0, true)

	# Armored roof hatch, cast-iron drains, pressure relief risers & perimeter cable raceway.
	_fbox(kit, "concrete_dark", 6.2, 8.0, A_ROOF, A_ROOF + 0.38, 1792.4, 1794.2, C_CONC)
	_fbox(kit, "metal_dark", 6.32, 7.88, A_ROOF + 0.38, A_ROOF + 0.46, 1792.52, 1794.08, C_DARK)
	_fbox(kit, "steel", 6.48, 7.72, A_ROOF + 0.46, A_ROOF + 0.50, 1792.70, 1793.90, C_METAL)
	_fbox(kit, "paint_yellow", 6.0, 8.2, A_ROOF + 0.008, A_ROOF + 0.016, 1791.9, 1794.7, C_PAINT_Y)
	for p in [Vector2(-18.5, 1782.0), Vector2(18.5, 1782.0), Vector2(-18.5, 1817.5), Vector2(18.5, 1817.5)]:
		kit.cyl("metal_dark", 0.38, 0.38, 0.05, Vector3(p.x, A_ROOF + 0.03, p.y), Basis.IDENTITY, 16, C_DARK)
		kit.cyl("steel_dark", 0.26, 0.26, 0.06, Vector3(p.x, A_ROOF + 0.05, p.y), Basis.IDENTITY, 16, C_METAL)
	for i in 4:
		var x := -17.0 + float(i) * 1.4
		kit.flanged_pipe("metal_dark", "steel_dark",
			Vector3(x, A_ROOF, 1818.4), Vector3(x, A_ROOF + 1.15, 1818.4), 0.13, 0.55, 10, C_DARK, C_METAL)
		kit.cyl("copper", 0.18, 0.12, 0.14, Vector3(x, A_ROOF + 1.22, 1818.4), Basis.IDENTITY, 10, Color.WHITE)
	# Heavy perimeter cable & steam conduit tray along west & east parapets (outside combat center).
	for sx_edge: float in [-1.0, 1.0]:
		for i in 8:
			var z := 1783.5 + float(i) * 4.6
			if sx_edge < 0.0 and z > 1790.5 and z < 1797.5:
				continue # keep freight lift doorway 100% clear on roof_entry!
			kit.box("metal_dark", Vector3(0.38, 0.14, 0.14), Vector3(sx_edge * 19.25, A_ROOF + 0.34, z), Basis.IDENTITY, C_DARK)
		if sx_edge > 0.0:
			kit.flanged_pipe("steel_dark", "metal_dark",
				Vector3(19.25, A_ROOF + 0.52, 1782.0), Vector3(19.25, A_ROOF + 0.52, 1817.5), 0.12, 4.5, 10, C_METAL, C_DARK)
	# Aviation crimson beacons on the four corners.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_aviation_light(kit, Vector3(sx * (A_TOP_HX - 0.55), A_ROOF + 1.18, A_CZ + sz * (A_TOP_HZ - 0.55)))
	# Puddles / wet patches.
	for p in [Vector3(-6.0, A_ROOF + 0.012, 1798.0), Vector3(7.5, A_ROOF + 0.012, 1804.0),
			Vector3(-2.0, A_ROOF + 0.012, 1812.0), Vector3(15.5, A_ROOF + 0.012, 1798.0),
			Vector3(-16.5, A_ROOF + 0.012, 1802.5), Vector3(3.2, A_ROOF + 0.012, 1790.0)]:
		_puddle(kit, p, Vector2(3.1, 1.9), 0.35)

	# Industrial warning boards on base (flush on A_BASE_Z1 facing B, zero protruding gap terrace).
	_wall_sign(kit, Vector3(0.0, 60.0, A_BASE_Z1 + 0.18), Vector2(22.0, 6.8),
		Vector3(0, 0, 1), COL_FURNACE, COL_CRIMSON)
	_blade_sign(kit, Vector3(A_BASE_HX + 0.25, 48.0, 1806.0), Vector2(2.4, 22.0), 1.0, COL_CRIMSON, COL_FURNACE)
	for y in [18.0, 36.0, 54.0]:
		_louver_band(kit, -A_BASE_HX - 0.18, A_BASE_HX + 0.18, y, y + 1.35,
			A_BASE_Z1 + 0.18, A_BASE_Z1 + 0.18, true)

	_a_roof_detail(kit, ctx)


# ============================================================================
#  B 楼 + 停车坪 S 通道 + 锁门内景 + 320m V4 重工业蒸汽巨塔
# ============================================================================
static func _build_b(kit, ctx: Dictionary) -> void:
	kit.set_zone("B")

	# ---- volumes (100% unchanged) ----
	_solid(ctx, -B_HX, B_HX, 0.0, B_DECK, B_NEAR, B_FAR, true)              # parking podium
	_solid(ctx, B_TOWER_X0, B_TOWER_X1, 0.0, B_TOWER_H, B_NEAR, B_FAR, false) # tower
	_platform(ctx, 0.0, B_DECK_CZ, B_HX, (B_FAR - B_NEAR) * 0.5, B_DECK)

	# Recess the podium curtain into the deck slab so the slab owns the edge.
	_curtain(kit, "facade_dark", Vector3(-B_HX, 0, B_NEAR), Vector3(-B_HX, 0, B_FAR),
		0.0, B_DECK - 0.52, Vector3(-1, 0, 0), 2.5, 4.0, C_CONC_COOL, Vector2(0.68, 0.68))
	_curtain(kit, "facade_dark", Vector3(-B_HX, 0, B_NEAR), Vector3(B_HX, 0, B_NEAR),
		0.0, B_DECK - 0.52, Vector3(0, 0, -1), 2.5, 4.0, C_CONC_COOL, Vector2.ZERO, Vector2i(1, 0))
	_curtain(kit, "facade_dark", Vector3(B_HX, 0, B_FAR), Vector3(-B_HX, 0, B_FAR),
		0.0, B_DECK - 0.52, Vector3(0, 0, 1), 2.5, 4.0, C_CONC_COOL, Vector2.ZERO, Vector2i(0, 1))
	_fbox(kit, "deck", -B_HX - 0.28, B_HX + 0.28, B_DECK - 0.58, B_DECK, B_NEAR - 0.28, B_FAR + 0.28, C_CONC_COOL)
	_fbox(kit, "metal_dark", -B_HX - 0.36, B_HX + 0.36, B_DECK - 1.35, B_DECK - 0.58,
		B_NEAR - 0.36, B_FAR + 0.36, C_DARK)
	# Podium west-side cantilevered steel corbels & black-iron geothermal header below deck
	for pz in range(1840, 1916, 10):
		kit.tapered_box("concrete_dark", Vector3(-B_HX - 0.55, B_DECK - 5.2, float(pz)),
			Vector2(0.55, 1.1), Vector2(1.45, 1.4), 4.0, Vector2(-0.35, 0.0), 0.0, C_CONC)
	kit.flanged_pipe("metal_dark", "steel_dark",
		Vector3(-B_HX - 0.85, B_DECK - 2.1, B_NEAR + 1.0),
		Vector3(-B_HX - 0.85, B_DECK - 2.1, B_FAR - 1.0), 0.34, 6.5, 10, C_DARK, C_METAL)

	# ---- 320m V4 Industrial Tower Shell (west face split around the locked service door) ----
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, B_NEAR), Vector3(B_TOWER_X0, 0, 1838.6),
		0.0, B_TOWER_H - 2.9, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL, Vector2(0.68, 0.0))
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1844.6), Vector3(B_TOWER_X0, 0, B_FAR),
		0.0, B_TOWER_H - 2.9, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL, Vector2(0.0, 0.68))
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1838.6), Vector3(B_TOWER_X0, 0, 1844.6),
		0.0, 74.9, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL, Vector2.ZERO, Vector2i.ZERO)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, 1838.6), Vector3(B_TOWER_X0, 0, 1844.6),
		78.4, B_TOWER_H - 2.9, Vector3(-1, 0, 0), 2.2, 4.1, C_CONC_COOL, Vector2.ZERO, Vector2i.ZERO)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X1, 0, B_FAR), Vector3(B_TOWER_X1, 0, B_NEAR),
		0.0, B_TOWER_H - 2.9, Vector3(1, 0, 0), 2.2, 4.1, C_CONC_COOL, Vector2(0.68, 0.68))
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X0, 0, B_NEAR), Vector3(B_TOWER_X1, 0, B_NEAR),
		0.0, B_TOWER_H - 2.9, Vector3(0, 0, -1), 2.2, 4.1, C_CONC_COOL)
	_curtain(kit, "facade_dark", Vector3(B_TOWER_X1, 0, B_FAR), Vector3(B_TOWER_X0, 0, B_FAR),
		0.0, B_TOWER_H - 2.9, Vector3(0, 0, 1), 2.2, 4.1, C_CONC_COOL)

	# Heavy brutalist structural transfer collars & refractory brick boiler belts up the 320m tower
	for y in [90.0, 126.0, 168.0, 214.0, 264.0]:
		_band(kit, "brick_dark", B_TOWER_X0 - 0.32, B_TOWER_X1 + 0.32, y - 3.2, y,
			B_NEAR - 0.32, B_FAR + 0.32, C_BRICK)
		_band(kit, "concrete_dark", B_TOWER_X0 - 0.72, B_TOWER_X1 + 0.72, y, y + 1.65,
			B_NEAR - 0.72, B_FAR + 0.72, C_CONC)
		_band(kit, "metal_dark", B_TOWER_X0 - 0.80, B_TOWER_X1 + 0.80, y + 1.65, y + 1.98,
			B_NEAR - 0.80, B_FAR + 0.80, C_DARK)
		kit.box("neon", Vector3(0.08, 0.14, B_FAR - B_NEAR - 1.2),
			Vector3(B_TOWER_X0 - 0.82, y + 1.82, B_DECK_CZ), Basis.IDENTITY, COL_FURNACE)

	# Tower crown fortress cap & beacons.
	_fbox(kit, "concrete_dark", B_TOWER_X0 - 0.6, B_TOWER_X1 + 0.6, B_TOWER_H - 3.0, B_TOWER_H,
		B_NEAR - 0.6, B_FAR + 0.6, C_CONC)
	_fbox(kit, "metal_dark", B_TOWER_X0 + 1.0, B_TOWER_X1 - 1.0, B_TOWER_H, B_TOWER_H + 5.2,
		B_NEAR + 1.8, B_FAR - 1.8, C_DARK)
	for y in [110.0, 220.0, 318.0]:
		for z in [B_NEAR + 1.2, B_FAR - 1.2]:
			_aviation_light(kit, Vector3(B_TOWER_X0 - 0.25, y, z))

	# Tower west-face horizontal flanged steam manifold right above player headroom (y = 79.1..80.4)
	_band(kit, "metal_dark", B_TOWER_X0 - 0.22, B_TOWER_X0 + 0.5, B_DECK + 3.45, B_DECK + 4.65,
		B_NEAR + 0.08, B_FAR - 0.08, C_DARK)
	for hi in 2:
		var hy := 79.15 + float(hi) * 0.72
		kit.flanged_pipe("metal_dark", "steel",
			Vector3(B_TOWER_X0 - 0.42, hy, B_NEAR + 0.8),
			Vector3(B_TOWER_X0 - 0.42, hy, B_FAR - 0.8), 0.22, 6.0, 10, C_DARK, C_METAL)
	for z in range(1846, 1916, 8):
		# Flush riveted steel pilaster brackets at deck height (x = 7.36..7.50 so S-path width stays 100% clear)
		kit.box("metal_dark", Vector3(0.16, 3.4, 0.34), Vector3(B_TOWER_X0 - 0.08, B_DECK + 1.7, float(z)),
			Basis.IDENTITY, C_DARK)

	_b_tower_detail(kit, ctx)
	_b_tower_south(kit, ctx)

	# ==== MANDATORY GUIDANCE (2): B楼S弯黄色虚线轨迹、着陆箭头、3处弯道转向箭头与远端起跳箭头 ====
	_paint_chevron(kit, Vector3(0.0, B_DECK, 1841.5), 4.4, 1.8, Color(1.0, 0.78, 0.12, 1.0))
	_dash_line(kit, Vector2(0.6, 1844.0), Vector2(4.6, 1848.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(4.6, 1848.0), Vector2(4.6, 1863.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(4.6, 1863.0), Vector2(-4.6, 1866.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(-4.6, 1866.0), Vector2(-4.6, 1879.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(-4.6, 1879.0), Vector2(4.6, 1882.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(4.6, 1882.0), Vector2(4.6, 1895.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(4.6, 1895.0), Vector2(0.0, 1902.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	_dash_line(kit, Vector2(0.0, 1902.0), Vector2(0.0, 1915.0), 75.0 + 0.012, 0.18, 0.58, 0.32,
		Color(1.0, 0.78, 0.16, 1.0))
	for z in [1844.0, 1852.0, 1860.0, 1868.0, 1876.0, 1884.0, 1892.0, 1900.0]:
		_fbox(kit, "paint_white", -7.1, -6.85, B_DECK + 0.010, B_DECK + 0.018, z, z + 0.14, C_PAINT_W)
		_fbox(kit, "paint_white", 6.85, 7.1, B_DECK + 0.010, B_DECK + 0.018, z, z + 0.14, C_PAINT_W)
	kit.box("neon", Vector3(11.8, 0.045, 0.045), Vector3(-1.5, B_DECK + 0.04, B_NEAR + 0.10), Basis.IDENTITY,
		COL_FURNACE)
	# Far-edge alarm chevrons and runway mark.
	for i in 5:
		var z := 1908.0 + float(i) * 1.45
		_paint_chevron(kit, Vector3(0.0, B_DECK, z), 3.0 + float(i) * 0.35, 1.0,
			Color(1.0, 0.72, 0.10, 1.0), false)
	_fbox(kit, "paint_yellow", -B_JUMP_GAP, B_JUMP_GAP, B_DECK + 0.008, B_DECK + 0.016,
		B_FAR - 0.45, B_FAR - 0.12, C_PAINT_Y)

	# ---- railings / curbs (100% unchanged collision) ----
	_railing(kit, ctx, Vector2(-B_HX + 0.16, B_NEAR + 0.25), Vector2(-B_HX + 0.16, B_FAR - 0.25),
		B_DECK, 1.15, Vector2(1, 0), true, COL_STEEL_CYAN)
	_railing(kit, ctx, Vector2(-B_HX + 0.2, B_NEAR + 0.16), Vector2(-4.5, B_NEAR + 0.16),
		B_DECK, 1.15, Vector2(0, 1), true, COL_STEEL_CYAN)
	_railing(kit, ctx, Vector2(4.5, B_NEAR + 0.16), Vector2(B_HX - 0.12, B_NEAR + 0.16),
		B_DECK, 1.15, Vector2(0, 1), true, COL_STEEL_CYAN)
	_railing(kit, ctx, Vector2(-B_HX + 0.2, B_FAR - 0.16), Vector2(-B_JUMP_GAP, B_FAR - 0.16),
		B_DECK, 1.15, Vector2(0, -1), true, COL_FURNACE)
	_railing(kit, ctx, Vector2(B_JUMP_GAP, B_FAR - 0.16), Vector2(B_HX - 0.2, B_FAR - 0.16),
		B_DECK, 1.15, Vector2(0, -1), true, COL_FURNACE)
	# Edge lights.
	for i in 9:
		var z := B_NEAR + 2.0 + float(i) * 9.0
		kit.box("lamp", Vector3(0.12, 0.08, 0.30), Vector3(-B_HX + 0.34, B_DECK + 0.06, z),
			Basis.IDENTITY, COL_TUNGSTEN if i % 2 == 0 else COL_STEEL_CYAN)
	for sx in [-1.0, 1.0]:
		for i in 3:
			kit.box("lamp", Vector3(0.10, 0.09, 0.10),
				Vector3(sx * (B_JUMP_GAP - 0.25), B_DECK + 0.05, B_FAR - 0.6 - float(i) * 1.8),
				Basis.IDENTITY, COL_FURNACE)

	# Landing / take-off marker posts with armored beacon cages (exact collision preserved).
	for spec in [[-4.7, B_NEAR + 0.5, COL_STEEL_CYAN],
			[4.7, B_NEAR + 0.5, COL_STEEL_CYAN],
			[-3.9, B_FAR - 0.5, COL_FURNACE],
			[3.9, B_FAR - 0.5, COL_FURNACE]]:
		var mx: float = spec[0]
		var mz: float = spec[1]
		var mc: Color = spec[2]
		kit.flanged_pipe("metal_dark", "steel", Vector3(mx, B_DECK, mz), Vector3(mx, B_DECK + 2.35, mz), 0.06, 1.1, 8, C_DARK, C_METAL)
		kit.box("lamp", Vector3(0.24, 0.16, 0.24), Vector3(mx, B_DECK + 2.44, mz), Basis.IDENTITY, mc)
		kit.box("metal_dark", Vector3(0.32, 0.07, 0.32), Vector3(mx, B_DECK + 2.34, mz), Basis.IDENTITY, C_DARK)
		kit.box("metal_dark", Vector3(0.32, 0.06, 0.32), Vector3(mx, B_DECK + 2.55, mz), Basis.IDENTITY, C_DARK)
		_solid(ctx, mx - 0.10, mx + 0.10, B_DECK, B_DECK + 2.35, mz - 0.10, mz + 0.10, false)

	# ---- 3 Heavy Armored Solar / Capacitor Arrays (S path, 100% exact footprints) ----
	_solar_array(kit, ctx, -7.3, 1.3, 1849.0, 1861.0, 0.0)
	_solar_array(kit, ctx, -1.3, 7.3, 1865.0, 1877.0, 0.55)
	_solar_array(kit, ctx, -7.3, 1.3, 1881.0, 1893.0, 1.1)

	# ---- Heavy overhead ducts & 3 steel pipe gantries above the corridors (>4.2m headroom) ----
	kit.box("metal_dark", Vector3(1.05, 0.88, 66.0), Vector3(B_TOWER_X0 - 0.88, B_DECK + 3.68, 1877.0),
		Basis.IDENTITY, C_DARK)
	for z in range(1845, 1910, 4):
		kit.box("steel_dark", Vector3(1.16, 0.98, 0.16), Vector3(B_TOWER_X0 - 0.88, B_DECK + 3.68, float(z)),
			Basis.IDENTITY, C_METAL)
	for z in range(1848, 1910, 10):
		kit.box("lamp", Vector3(0.18, 0.08, 0.42), Vector3(B_TOWER_X0 - 0.95, B_DECK + 3.20, float(z)),
			Basis.IDENTITY, COL_TUNGSTEN if (z % 20 == 8) else COL_STEEL_CYAN)
	kit.flanged_pipe("metal_dark", "steel_dark",
		Vector3(-B_HX + 0.42, B_DECK + 3.05, B_NEAR + 2.0),
		Vector3(-B_HX + 0.42, B_DECK + 3.05, B_FAR - 2.0), 0.18, 5.0, 10, C_DARK, C_METAL)
	for z in range(1840, 1914, 6):
		kit.tube("steel_dark", Vector3(-B_HX + 0.18, B_DECK + 1.15, float(z)),
			Vector3(-B_HX + 0.18, B_DECK + 3.15, float(z)), 0.055, 8, C_METAL)
	# Overhead steel I-beam pipe gantries spanning B_DECK at y = B_DECK + 4.55 m (zero player interference)
	for gz in [1855.0, 1873.0, 1891.0]:
		kit.tube("metal_dark", Vector3(-B_HX + 0.18, B_DECK + 1.15, gz),
			Vector3(-B_HX + 0.18, B_DECK + 4.75, gz), 0.11, 8, C_DARK)
		kit.i_beam("steel_dark", Vector3(-B_HX + 0.10, B_DECK + 4.65, gz),
			Vector3(B_TOWER_X0 + 0.1, B_DECK + 4.65, gz), 0.42, 0.24, 0.05, C_METAL)
		kit.flanged_pipe("metal_dark", "copper", Vector3(-B_HX + 0.15, B_DECK + 4.22, gz),
			Vector3(B_TOWER_X0 + 0.1, B_DECK + 4.22, gz), 0.15, 3.6, 8, C_DARK, Color.WHITE)
		kit.box("lamp", Vector3(0.65, 0.08, 0.22), Vector3(0.0, B_DECK + 4.38, gz), Basis.IDENTITY, COL_TUNGSTEN)

	# ---- cabinets / vents / masts (100% exact positions & collision) ----
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1843.6), Vector3(1.3, 1.9, 0.85), 0.0)
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1862.8), Vector3(1.15, 1.7, 0.8), 0.25)
	_cabinet(kit, ctx, Vector3(6.7, B_DECK, 1863.0), Vector3(1.2, 1.8, 0.85), 0.0)
	_cabinet(kit, ctx, Vector3(-6.7, B_DECK, 1879.2), Vector3(1.5, 2.0, 0.9), 0.1)
	_cabinet(kit, ctx, Vector3(6.7, B_DECK, 1894.2), Vector3(1.25, 1.85, 0.8), 0.0)
	_antenna_mast(kit, ctx, Vector3(-6.9, B_DECK, 1861.8), 6.5, false)
	_antenna_mast(kit, ctx, Vector3(6.9, B_DECK, 1878.8), 5.2, false)
	_antenna_mast(kit, ctx, Vector3(-6.9, B_DECK, 1895.0), 7.2, true)
	# Recessed warm furnace boiler vents on the tower face along the S-channel!
	for z in [1847.5, 1854.8, 1873.5, 1888.5, 1903.0]:
		_furnace_louver(kit, Vector3(B_TOWER_X0 - 0.06, B_DECK + 1.35, z), Vector2(1.65, 1.15), Vector3(-1, 0, 0))
	# Industrial warning signs anchored on stanchion posts (inside array corners).
	for p in [Vector3(3.2, B_DECK + 2.2, 1847.5), Vector3(-3.2, B_DECK + 2.2, 1863.5),
			Vector3(3.2, B_DECK + 2.2, 1881.5)]:
		kit.box("steel_dark", Vector3(0.09, 2.25, 0.09), Vector3(p.x, B_DECK + 1.12, p.z), Basis.IDENTITY, C_METAL)
		kit.box("metal_dark", Vector3(1.45, 0.92, 0.10), p, Basis.IDENTITY, C_DARK)
		kit.box("paint_yellow", Vector3(1.28, 0.16, 0.02), p + Vector3(0, 0.22, 0.06), Basis.IDENTITY, C_PAINT_Y)
		kit.box("paint_yellow", Vector3(1.28, 0.16, 0.02), p + Vector3(0, 0.22, -0.06), Basis.IDENTITY, C_PAINT_Y)
		kit.box("paint_white", Vector3(1.24, 0.08, 0.02), p + Vector3(0, -0.04, 0.06), Basis.IDENTITY, C_PAINT_W)
	# Puddles and drain grates (with recessed faint furnace trench glow in drain pits).
	for p in [Vector3(-1.5, B_DECK + 0.012, 1847.0), Vector3(2.6, B_DECK + 0.012, 1858.0),
			Vector3(-2.8, B_DECK + 0.012, 1866.0), Vector3(3.6, B_DECK + 0.012, 1879.0),
			Vector3(-4.4, B_DECK + 0.012, 1885.0), Vector3(1.2, B_DECK + 0.012, 1898.0),
			Vector3(-5.6, B_DECK + 0.012, 1908.0), Vector3(4.9, B_DECK + 0.012, 1906.0)]:
		_puddle(kit, p, Vector2(2.3, 1.35), 0.25)
	for z in [1847.5, 1863.5, 1879.5, 1895.5]:
		kit.box("metal_dark", Vector3(0.56, 0.03, 0.88), Vector3(-5.9, B_DECK + 0.018, z), Basis.IDENTITY, C_DARK)
		kit.box("furnace", Vector3(0.38, 0.01, 0.68), Vector3(-5.9, B_DECK + 0.026, z), Basis.IDENTITY,
			Color(1.0, 0.45, 0.12, 0.42))
		for i in 6:
			kit.box("steel_dark", Vector3(0.48, 0.022, 0.042), Vector3(-5.9, B_DECK + 0.042, z - 0.35 + float(i) * 0.14),
				Basis.IDENTITY, C_METAL)

	# ---- S 通道服务杂物 (100% exact positions & collision) ----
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
	# Turn arrows (z = 1857, 1873, 1889 — 100% preserved & vivid).
	_paint_chevron(kit, Vector3(4.55, B_DECK, 1857.0), 2.2, 1.4, Color(1.0, 0.78, 0.12, 1.0))
	_paint_chevron(kit, Vector3(-4.55, B_DECK, 1873.0), 2.2, 1.4, Color(1.0, 0.78, 0.12, 1.0))
	_paint_chevron(kit, Vector3(4.55, B_DECK, 1889.0), 2.2, 1.4, Color(1.0, 0.78, 0.12, 1.0))

	# ---- locked door + interior corridor ----
	_locked_door(kit, ctx)

	# ---- nav cutouts (100% unchanged) ----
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

	# ---- combat anchors (100% unchanged) ----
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
#  连廊 —— 8×8 @76，V4 悬臂重钢梁桁架 + 两侧地热蒸汽管线桥 + 装甲顶棚
# ============================================================================
static func _build_bridge(kit, ctx: Dictionary) -> void:
	kit.set_zone("X")
	_solid(ctx, BR_CX - BR_HX, BR_CX + BR_HX, BR_TOP - 0.55, BR_TOP, BR_CZ - BR_HZ, BR_CZ + BR_HZ, true)
	_platform(ctx, BR_CX, BR_CZ, BR_HX, BR_HZ, BR_TOP)

	# Heavy armored floor deck + wet steel grating + center white mark.
	_fbox(kit, "metal_dark", BR_CX - BR_HX - 0.12, BR_CX + BR_HX + 0.12, BR_TOP - 0.62, BR_TOP - 0.10,
		BR_CZ - BR_HZ, BR_CZ + BR_HZ, C_DARK)
	_fbox(kit, "deck", BR_CX - BR_HX + 0.10, BR_CX + BR_HX - 0.10, BR_TOP - 0.10, BR_TOP,
		BR_CZ - BR_HZ + 0.10, BR_CZ + BR_HZ - 0.10, C_CONC_COOL)
	for i in 15:
		var z := BR_CZ - BR_HZ + 0.5 + float(i) * 0.5
		_fbox(kit, "metal_dark", BR_CX - BR_HX + 0.15, BR_CX + BR_HX - 0.15, BR_TOP + 0.002, BR_TOP + 0.009,
			z - 0.04, z + 0.04, C_DARK)
		_fbox(kit, "steel", BR_CX - 0.75, BR_CX + 0.75, BR_TOP + 0.009, BR_TOP + 0.015,
			z - 0.065, z + 0.065, C_METAL)
	_fbox(kit, "paint_white", -0.07, 0.07, BR_TOP + 0.012, BR_TOP + 0.019,
		BR_CZ - BR_HZ + 0.2, BR_CZ + BR_HZ - 0.2, C_PAINT_W)
	for z_lip in [BR_CZ - BR_HZ + 0.22, BR_CZ + BR_HZ - 0.22]:
		_fbox(kit, "paint_yellow", -3.4, 3.4, BR_TOP + 0.010, BR_TOP + 0.018, z_lip - 0.12, z_lip + 0.12, C_PAINT_Y)
	_puddle(kit, Vector3(1.1, BR_TOP + 0.012, BR_CZ + 0.4), Vector2(2.2, 1.6), 0.2)

	# Heavy underslung steel I-beam Warren truss + canyon support pylons (strictly below BR_TOP - 0.55!).
	for sx in [-1.0, 1.0]:
		var gx: float = float(sx) * (BR_HX - 0.18)
		kit.i_beam("steel_dark", Vector3(gx, BR_TOP - 1.15, BR_CZ - BR_HZ - 0.4),
			Vector3(gx, BR_TOP - 1.15, BR_CZ + BR_HZ + 0.4), 0.65, 0.34, 0.06, C_METAL)
		# Long underslung raker girders tying the skybridge back to B podium & C wall below jump arcs!
		kit.i_beam("steel_dark", Vector3(sx * 3.6, B_DECK - 4.8, B_FAR),
			Vector3(gx, BR_TOP - 1.25, BR_CZ - BR_HZ + 0.4), 0.52, 0.28, 0.055, C_METAL)
		kit.i_beam("steel_dark", Vector3(gx, BR_TOP - 1.25, BR_CZ + BR_HZ - 0.4),
			Vector3(sx * 3.6, C_TOP - 5.2, C_Z0), 0.52, 0.28, 0.055, C_METAL)
		for i in 4:
			var z := BR_CZ - BR_HZ + 0.5 + float(i) * 1.9
			if sx > 0.0:
				kit.i_beam("metal_dark", Vector3(-gx, BR_TOP - 1.15, z),
					Vector3(gx, BR_TOP - 1.15, z), 0.42, 0.22, 0.05, C_DARK)
			kit.tube("steel_dark", Vector3(gx, BR_TOP - 0.65, z),
				Vector3(sx * 0.8, BR_TOP - 2.35, z + 0.95), 0.085, 8, C_METAL)
			kit.tube("steel_dark", Vector3(gx, BR_TOP - 0.65, z + 0.95),
				Vector3(sx * 0.8, BR_TOP - 2.35, z), 0.085, 8, C_METAL)

		# Massive 75m vertical steel-concrete support legs down to canyon floor
		kit.tapered_box("concrete_dark", Vector3(sx * 3.1, 0.0, BR_CZ),
			Vector2(2.2, 2.6), Vector2(1.1, 1.3), 24.0, Vector2(0.0, 0.0), 0.0, C_CONC)
		kit.box("metal_dark", Vector3(0.72, BR_TOP - 24.8, 0.78),
			Vector3(sx * 3.1, 24.0 + (BR_TOP - 24.8) * 0.5, BR_CZ), Basis.IDENTITY, C_DARK)
		if sx > 0.0:
			for y in [26.0, 42.0, 58.0]:
				kit.i_beam("steel_dark", Vector3(-3.1, y, BR_CZ), Vector3(3.1, y, BR_CZ), 0.42, 0.22, 0.05, C_METAL)
				kit.tube("steel_dark", Vector3(-3.1, y, BR_CZ), Vector3(3.1, y + 12.0, BR_CZ), 0.09, 8, C_METAL)
				kit.tube("steel_dark", Vector3(3.1, y, BR_CZ), Vector3(-3.1, y + 12.0, BR_CZ), 0.09, 8, C_METAL)

		# Cantilevered flanking geothermal pipe-bridges outside |x| > 4.45 m (100% clear of walkway!)
		var px: float = float(sx) * 4.95
		for oz in [B_FAR + 2.0, BR_CZ - 3.2, BR_CZ, BR_CZ + 3.2, C_Z0 - 2.0]:
			if absf(oz - BR_CZ) <= 4.0:
				kit.i_beam("steel_dark", Vector3(sx * 3.85, BR_TOP - 0.45, oz),
					Vector3(px + sx * 0.45, BR_TOP - 0.15, oz), 0.28, 0.18, 0.045, C_METAL)
		kit.flanged_pipe("metal_dark", "steel",
			Vector3(px, BR_TOP + 0.15, B_FAR - 0.4),
			Vector3(px, C_TOP - 0.45, C_Z0 + 0.4), 0.28, 4.8, 10, C_DARK, C_METAL)
		kit.flanged_pipe("copper", "metal_dark",
			Vector3(px + sx * 0.42, BR_TOP - 0.35, B_FAR - 0.4),
			Vector3(px + sx * 0.42, C_TOP - 0.95, C_Z0 + 0.4), 0.13, 4.8, 8, Color.WHITE, C_DARK)

		# Walkable collision boxes for the flanking connecting pipe-rods (B -> Bridge -> C)
		# and underslung raker steel I-beams, keeping the central jump gap completely open.
		var pipe_z0 := B_FAR - 0.4
		var pipe_z1 := C_Z0 + 0.4
		var pipe_xa := minf(float(sx) * 4.67, float(sx) * 5.45)
		var pipe_xb := maxf(float(sx) * 4.67, float(sx) * 5.45)
		var pipe_segs := 16
		for pi in pipe_segs:
			var t0 := float(pi) / float(pipe_segs)
			var t1 := float(pi + 1) / float(pipe_segs)
			var tm := (t0 + t1) * 0.5
			var seg_z0 := lerpf(pipe_z0, pipe_z1, t0)
			var seg_z1 := lerpf(pipe_z0, pipe_z1, t1)
			var pipe_top := lerpf(BR_TOP + 0.15, C_TOP - 0.45, tm) + 0.28
			_solid(ctx, pipe_xa, pipe_xb, pipe_top - 0.88, pipe_top, seg_z0, seg_z1, true)
			_platform_box_strict(ctx, pipe_xa - 0.58, pipe_xb + 0.58, seg_z0 - 0.12, seg_z1 + 0.12, pipe_top)

		var raker_b_segs := 72
		var rb_z_end := BR_CZ - BR_HZ
		for ri in raker_b_segs:
			var rz0 := lerpf(B_FAR, rb_z_end, float(ri) / float(raker_b_segs))
			var rz1 := lerpf(B_FAR, rb_z_end, float(ri + 1) / float(raker_b_segs))
			var rzm := (rz0 + rz1) * 0.5
			var rt := (rzm - B_FAR) / ((BR_CZ - BR_HZ + 0.4) - B_FAR)
			var rxc := lerpf(float(sx) * 3.6, gx, rt)
			var ryc := lerpf(B_DECK - 4.8, BR_TOP - 1.25, rt)
			var rtop := ryc + 0.277
			_solid(ctx, rxc - 0.14, rxc + 0.14, ryc - 0.277, rtop, rz0, rz1, true)
			_platform_box_strict(ctx, rxc - 0.72, rxc + 0.72, rz0 - 0.08, rz1 + 0.08, rtop)

		var raker_c_segs := 60
		var rc_z_start := BR_CZ + BR_HZ
		for ri2 in raker_c_segs:
			var cz0 := lerpf(rc_z_start, C_Z0, float(ri2) / float(raker_c_segs))
			var cz1 := lerpf(rc_z_start, C_Z0, float(ri2 + 1) / float(raker_c_segs))
			var czm := (cz0 + cz1) * 0.5
			var ct := (czm - (BR_CZ + BR_HZ - 0.4)) / (C_Z0 - (BR_CZ + BR_HZ - 0.4))
			var cxc := lerpf(gx, float(sx) * 3.6, ct)
			var cyc := lerpf(BR_TOP - 1.25, C_TOP - 5.2, ct)
			var ctop := cyc + 0.268
			_solid(ctx, cxc - 0.14, cxc + 0.14, cyc - 0.268, ctop, cz0, cz1, true)
			_platform_box_strict(ctx, cxc - 0.72, cxc + 0.72, cz0 - 0.08, cz1 + 0.08, ctop)

	# Steam vent erupting from the east flanking pipe manifold below deck
	kit.cyl("furnace", 0.24, 0.24, 0.16, Vector3(4.95, BR_TOP + 0.52, BR_CZ + 1.5), Basis.IDENTITY, 10, COL_FURNACE)
	kit.steam_plume("steam_warm", Vector3(4.95, BR_TOP + 0.55, BR_CZ + 1.5), 3.6, 6.2, 0.4)

	# Side glass rails + posts (100% unchanged collision, open at both z ends).
	for sx in [-1.0, 1.0]:
		_railing(kit, ctx, Vector2(sx * (BR_HX - 0.10), BR_CZ - BR_HZ + 0.1),
			Vector2(sx * (BR_HX - 0.10), BR_CZ + BR_HZ - 0.1), BR_TOP, 1.15,
			Vector2(-sx, 0), true, COL_STEEL_CYAN)

	# Heavy industrial steel canopy @ BR_ROOF (80.5m) with riveted gussets & bulkhead cage lamps.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_fbox(kit, "metal_dark", sx * (BR_HX - 0.32) - 0.14, sx * (BR_HX - 0.32) + 0.14,
				BR_TOP, BR_ROOF - 0.20, BR_CZ + sz * (BR_HZ - 0.32) - 0.14, BR_CZ + sz * (BR_HZ - 0.32) + 0.14, C_DARK)
		for mz in [BR_CZ - 2.2, BR_CZ, BR_CZ + 2.2]:
			_fbox(kit, "steel_dark", sx * (BR_HX - 0.32) - 0.06, sx * (BR_HX - 0.32) + 0.06,
				BR_TOP + 1.15, BR_ROOF - 0.20, mz - 0.06, mz + 0.06, C_METAL)
		_fbox(kit, "steel_dark", sx * (BR_HX - 0.32) - 0.10, sx * (BR_HX - 0.32) + 0.10,
			BR_ROOF - 0.50, BR_ROOF - 0.20, BR_CZ - BR_HZ + 0.2, BR_CZ + BR_HZ - 0.2, C_METAL)
	_fbox(kit, "metal_dark", -BR_HX - 0.45, BR_HX + 0.45, BR_ROOF - 0.22, BR_ROOF + 0.12,
		BR_CZ - BR_HZ - 0.45, BR_CZ + BR_HZ + 0.45, C_DARK)
	for z in [BR_CZ - 3.0, BR_CZ - 1.0, BR_CZ + 1.0, BR_CZ + 3.0]:
		kit.i_beam("steel", Vector3(-BR_HX + 0.2, BR_ROOF - 0.34, z),
			Vector3(BR_HX - 0.2, BR_ROOF - 0.34, z), 0.22, 0.16, 0.04, C_METAL)
		kit.box("lamp", Vector3(2.8, 0.07, 0.20), Vector3(0.0, BR_ROOF - 0.48, z), Basis.IDENTITY,
			COL_TUNGSTEN if absf(z - BR_CZ) > 2.0 else COL_STEEL_CYAN)
		kit.box("metal_dark", Vector3(3.1, 0.10, 0.32), Vector3(0.0, BR_ROOF - 0.41, z), Basis.IDENTITY, C_DARK)

	# Heavy suspension cables anchoring canopy to B tower & C building (high above jump arcs).
	_cable(kit, Vector3(-BR_HX, BR_ROOF + 0.05, BR_CZ - 2.8), Vector3(-6.8, 82.0, B_FAR - 1.0), 0.065, 7)
	_cable(kit, Vector3(BR_HX, BR_ROOF + 0.05, BR_CZ - 2.8), Vector3(B_TOWER_X0 + 0.2, 85.0, 1918.0), 0.075, 7)
	_cable(kit, Vector3(-BR_HX, BR_ROOF + 0.05, BR_CZ + 2.8), Vector3(-11.5, 82.0, C_Z0 + 0.8), 0.065, 7)
	_cable(kit, Vector3(BR_HX, BR_ROOF + 0.05, BR_CZ + 2.8), Vector3(11.5, 82.0, C_Z0 + 0.8), 0.065, 7)

	# Far-end portal frame (exact collision preserved).
	for sx in [-1.0, 1.0]:
		_fbox(kit, "steel_dark", sx * 3.86 - 0.14, sx * 3.86 + 0.14, BR_TOP, 79.85,
			BR_CZ + BR_HZ - 0.10, BR_CZ + BR_HZ + 0.22, C_METAL)
		_solid(ctx, sx * 3.86 - 0.14, sx * 3.86 + 0.14, BR_TOP, 79.85,
			BR_CZ + BR_HZ - 0.10, BR_CZ + BR_HZ + 0.22, false)
	_fbox(kit, "metal_dark", -4.05, 4.05, 79.55, 79.98, BR_CZ + BR_HZ - 0.12, BR_CZ + BR_HZ + 0.24, C_DARK)
	kit.box("neon", Vector3(7.5, 0.045, 0.045), Vector3(0.0, 79.52, BR_CZ + BR_HZ + 0.26), Basis.IDENTITY,
		COL_FURNACE)


# ============================================================================
#  C 楼 —— 40×40 @77，V4 耐火砖/清水混凝土重工居民混合体 + 排烟管阵 + 河岸跳水口
# ============================================================================
static func _build_c(kit, ctx: Dictionary) -> void:
	kit.set_zone("C")
	_solid(ctx, C_CX - C_HX, C_CX + C_HX, 0.0, C_TOP, C_Z0, C_Z1, true)
	_platform(ctx, C_CX, C_CZ, C_HX, C_HZ, C_TOP)

	# V4 Refractory-brick & poured-concrete facades + external brutalist buttress piers
	# (recess north curtain by 0.30 m and trim north overhang/balconies so Building C stays <= C_Z1).
	var c_curtain_z1 := C_Z1 - 0.30
	_curtain(kit, "facade_res", Vector3(-C_HX, 0, c_curtain_z1), Vector3(C_HX, 0, c_curtain_z1),
		0.0, C_TOP - 0.37, Vector3(0, 0, 1), 2.55, 3.1, C_CONC_WARM)
	_curtain(kit, "facade_res", Vector3(C_HX, 0, C_Z0), Vector3(-C_HX, 0, C_Z0),
		0.0, C_TOP - 0.37, Vector3(0, 0, -1), 2.55, 3.1, C_CONC_WARM)
	_curtain(kit, "facade_res", Vector3(C_HX, 0, c_curtain_z1), Vector3(C_HX, 0, C_Z0),
		0.0, C_TOP - 0.37, Vector3(1, 0, 0), 2.55, 3.1, C_CONC_WARM, Vector2(0.68, 0.68))
	_curtain(kit, "facade_res", Vector3(-C_HX, 0, C_Z0), Vector3(-C_HX, 0, c_curtain_z1),
		0.0, C_TOP - 0.37, Vector3(-1, 0, 0), 2.55, 3.1, C_CONC_WARM, Vector2(0.68, 0.68))

	for bi in 5:
		var off := -16.0 + float(bi) * 8.0
		kit.tapered_box("concrete_warm", Vector3(-C_HX - 0.65, 0.0, C_CZ + off),
			Vector2(1.5, 1.6), Vector2(0.75, 1.0), C_TOP - 0.8, Vector2(0.35, 0.0), 0.0, C_CONC_WARM)
		kit.tapered_box("concrete_warm", Vector3(C_HX + 0.65, 0.0, C_CZ + off),
			Vector2(1.5, 1.6), Vector2(0.75, 1.0), C_TOP - 0.8, Vector2(-0.35, 0.0), 0.0, C_CONC_WARM)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var pz0: float = C_CZ + sz * C_HZ - 0.85
			var pz1: float = minf(C_CZ + sz * C_HZ + 0.85, C_Z1 - 0.08)
			_fbox(kit, "concrete_dark", sx * C_HX - 0.85, sx * C_HX + 0.85,
				0.0, C_TOP - 0.4, pz0, pz1, C_CONC)

	# Roof slab + heavy cast-iron cornice (flush at C_Z1 on north river side) & south furnace vents.
	_fbox(kit, "roof", C_CX - C_HX - 0.35, C_CX + C_HX + 0.35, C_TOP - 0.42, C_TOP,
		C_Z0 - 0.35, C_Z1, C_CONC_WARM)
	_fbox(kit, "metal_dark", C_CX - C_HX - 0.52, C_CX + C_HX + 0.52, C_TOP - 0.95, C_TOP - 0.42,
		C_Z0 - 0.52, C_Z1, C_DARK)
	for fx in [-14.0, -8.5, 8.5, 14.0]:
		_furnace_louver(kit, Vector3(fx, C_TOP - 1.85, C_Z0 - 0.22), Vector2(3.6, 1.25), Vector3(0, 0, -1))

	# Parapets: near edge opening x -4..4, sides full, river edge low curb + glass (100% unchanged collision).
	_parapet_z(kit, ctx, C_Z0 + 0.20, -C_HX, -4.0, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0)
	_parapet_z(kit, ctx, C_Z0 + 0.20, 4.0, C_HX, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0)
	_parapet_x(kit, ctx, -C_HX + 0.20, C_Z0 + 0.3, C_Z1 - 0.3, C_TOP, 1.05, 0.35, C_CONC_WARM, 1.0, Vector2(0.075, 0.0))
	_parapet_x(kit, ctx, C_HX - 0.20, C_Z0 + 0.3, C_Z1 - 0.3, C_TOP, 1.05, 0.35, C_CONC_WARM, -1.0, Vector2(0.075, 0.0))
	# River edge: 0.42 m curb all across, glass balustrade except the centre jump window x -6..6.
	_fbox(kit, "concrete_dark", -C_HX, C_HX, C_TOP, C_TOP + 0.42, C_Z1 - 0.42, C_Z1 - 0.10, C_CONC)
	_fbox(kit, "paint_yellow", -5.8, 5.8, C_TOP + 0.422, C_TOP + 0.432, C_Z1 - 0.42, C_Z1 - 0.12, C_PAINT_Y)
	for x0x1 in [[-C_HX + 0.2, -6.0], [6.0, C_HX - 0.2]]:
		_railing(kit, ctx, Vector2(x0x1[0], C_Z1 - 0.26), Vector2(x0x1[1], C_Z1 - 0.26),
			C_TOP + 0.42, 0.85, Vector2(0, -1), true, COL_STEEL_CYAN)
	# Landing hazard zone.
	_fbox(kit, "paint_yellow", -4.0, 4.0, C_TOP + 0.008, C_TOP + 0.016, C_Z0 + 0.55, C_Z0 + 0.95, C_PAINT_Y)
	for i in 9:
		var x := -3.6 + float(i) * 0.9
		_fbox(kit, "rubber", x - 0.18, x + 0.18, C_TOP + 0.017, C_TOP + 0.023,
			C_Z0 + 0.56, C_Z0 + 0.94, Color(0.8, 0.8, 0.8))
	# Center guidance line and helipad.
	_fbox(kit, "paint_white", -0.07, 0.07, C_TOP + 0.010, C_TOP + 0.018, C_Z0 + 2.0, C_Z1 - 2.0, C_PAINT_W)
	_helipad(kit, ctx, Vector3(10.0, C_TOP, 1971.0), 5.6)

	# HVAC, tank, penthouse, antenna (100% exact collision).
	_hvac(kit, ctx, Vector3(-13.0, C_TOP, 1979.0), 2, 0.15)
	_water_tank(kit, ctx, Vector3(-14.0, C_TOP, 1957.0), 2.1, 3.1)
	_machine_room(kit, ctx, Vector3(-10.5, C_TOP, 1951.5), Vector3(5.2, 3.2, 4.2))
	_antenna_mast(kit, ctx, Vector3(14.5, C_TOP, 1982.5), 9.0, true)
	_c_roof_detail(kit, ctx)

	# Roof hatch, vents, drains.
	_fbox(kit, "concrete_dark", 6.4, 8.2, C_TOP, C_TOP + 0.36, 1952.0, 1953.8, C_CONC)
	_fbox(kit, "metal_dark", 6.55, 8.05, C_TOP + 0.36, C_TOP + 0.44, 1952.15, 1953.65, C_DARK)
	for p in [Vector2(-18.7, 1950.2), Vector2(18.7, 1950.2), Vector2(-18.7, 1986.4), Vector2(18.7, 1986.4)]:
		kit.cyl("metal_dark", 0.34, 0.34, 0.05, Vector3(p.x, C_TOP + 0.03, p.y), Basis.IDENTITY, 16, C_DARK)
		kit.cyl("steel_dark", 0.22, 0.22, 0.06, Vector3(p.x, C_TOP + 0.06, p.y), Basis.IDENTITY, 16, C_METAL)
	# Puddles.
	for p in [Vector3(-6.0, C_TOP + 0.012, 1958.0), Vector3(6.0, C_TOP + 0.012, 1966.0),
			Vector3(-9.0, C_TOP + 0.012, 1982.0), Vector3(2.5, C_TOP + 0.012, 1981.0),
			Vector3(13.0, C_TOP + 0.012, 1956.0), Vector3(-1.8, C_TOP + 0.012, 1973.5)]:
		_puddle(kit, p, Vector2(2.7, 1.7), 0.55)
	# Foreground equipment along side edges (exact collision preserved; center path stays 100% clear).
	for sx in [-1.0, 1.0]:
		_cabinet(kit, ctx, Vector3(sx * 8.4, C_TOP, 1970.0), Vector3(1.4, 1.9, 0.9), 0.0)
		_crate_stack(kit, ctx, Vector3(sx * 8.2, C_TOP, 1982.0))
		_vent_stack(kit, ctx, Vector3(sx * 12.6, C_TOP, 1974.0), 1.4, 0.28)
	# Rusted oil drums by the west edge.
	for i in 3:
		kit.cyl("rust", 0.32, 0.32, 0.95, Vector3(-17.0 + float(i) * 0.8, C_TOP + 0.48, 1980.0),
			Basis.IDENTITY, 14, Color.WHITE)
		kit.cyl("metal_dark", 0.335, 0.335, 0.05, Vector3(-17.0 + float(i) * 0.8, C_TOP + 0.68, 1980.0),
			Basis.IDENTITY, 14, C_DARK)
		kit.box("paint_yellow", Vector3(0.42, 0.08, 0.02), Vector3(-17.0 + float(i) * 0.8, C_TOP + 0.72, 1980.32),
			Basis.IDENTITY, C_PAINT_Y)
	# Windsock near the river edge.
	kit.tube("steel_dark", Vector3(17.8, C_TOP, 1986.4), Vector3(17.8, C_TOP + 4.4, 1986.4), 0.06, 8, C_METAL)
	kit.cyl("paint_red", 0.30, 0.10, 0.75, Vector3(17.8, C_TOP + 4.1, 1986.9),
		Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), 12, Color.WHITE)
	kit.cyl("paint_white", 0.28, 0.08, 0.35, Vector3(17.8, C_TOP + 4.1, 1987.3),
		Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), 12, Color.WHITE)
	# River-edge amber marker lights (outside the open jump window x -6..6).
	for x in [-18.0, -15.0, -12.0, -9.0, -6.3, 6.3, 9.0, 12.0, 15.0, 18.0]:
		kit.box("lamp", Vector3(0.16, 0.11, 0.16), Vector3(x, C_TOP + 0.50, C_Z1 - 0.24), Basis.IDENTITY,
			COL_FURNACE)
	# More rooftop machinery flanking the central path (exact collision preserved).
	_ac_unit(kit, ctx, Vector3(6.6, C_TOP, 1963.0), PI)
	_ac_unit(kit, ctx, Vector3(-6.6, C_TOP, 1962.0), 0.0)
	_ac_unit(kit, ctx, Vector3(6.4, C_TOP, 1982.0), PI)
	_fbox(kit, "metal_dark", 16.4, 18.2, C_TOP, C_TOP + 2.3, 1957.8, 1959.4, C_DARK)
	_furnace_louver(kit, Vector3(16.38, C_TOP + 1.15, 1958.6), Vector2(1.4, 1.1), Vector3(-1, 0, 0))
	_aviation_light(kit, Vector3(18.1, C_TOP + 6.45, 1976.0))
	# Near-face top-floor industrial window bank (visible through the bridge portal).
	for i in 4:
		var wx := -3.6 + float(i) * 2.4
		_fbox(kit, "glass_warm", wx - 0.9, wx + 0.9, 73.4, 76.4, C_Z0 - 0.10, C_Z0 - 0.04, Color.WHITE)
		_fbox(kit, "metal_dark", wx - 1.0, wx + 1.0, 73.3, 73.5, C_Z0 - 0.14, C_Z0 - 0.02, C_DARK)
		_fbox(kit, "metal_dark", wx - 1.0, wx + 1.0, 76.4, 76.58, C_Z0 - 0.14, C_Z0 - 0.02, C_DARK)
		_fbox(kit, "metal_dark", wx - 1.0, wx - 0.86, 73.5, 76.4, C_Z0 - 0.14, C_Z0 - 0.02, C_DARK)
		_fbox(kit, "metal_dark", wx + 0.86, wx + 1.0, 73.5, 76.4, C_Z0 - 0.14, C_Z0 - 0.02, C_DARK)
	_fbox(kit, "metal_dark", -4.9, 4.9, 76.55, 76.78, C_Z0 - 0.34, C_Z0 + 0.05, C_DARK)
	# Near-face industrial sector sign (seen from the skybridge).
	_wall_sign(kit, Vector3(0.0, 70.2, C_Z0 - 0.16), Vector2(15.0, 4.8),
		Vector3(0, 0, -1), COL_FURNACE, COL_CRIMSON)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_aviation_light(kit, Vector3(sx * (C_HX - 0.7), C_TOP + 1.15, C_CZ + sz * (C_HZ - 0.7)))


# ============================================================================
#  构件 / V4 重工业建筑细节
# ============================================================================
static func _fbox(kit, mat: String, x0: float, x1: float, y0: float, y1: float,
		z0: float, z1: float, col := Color.WHITE) -> void:
	if mat.begins_with("paint"):
		y0 = maxf(y0, y1 - 0.004)
	var size := Vector3(x1 - x0, y1 - y0, z1 - z0)
	if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return
	kit.box(mat, size, Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Basis.IDENTITY, col)


static func _band(kit, mat: String, x0: float, x1: float, y0: float, y1: float,
		z0: float, z1: float, col := Color.WHITE) -> void:
	_fbox(kit, mat, x0, x1, y0, y1, z0, z1, col)


## Recessed warm-orange furnace exhaust louver vent with heavy cast-iron slats (zero collision).
static func _furnace_louver(kit, center: Vector3, size: Vector2, out_n: Vector3) -> void:
	var w := size.x
	var h := size.y
	var n := out_n.normalized()
	var waxis := Vector3.UP.cross(n).normalized()
	if waxis.length_squared() < 0.01:
		waxis = Vector3.RIGHT
	var basis := Basis(waxis, Vector3.UP, n)
	# Heavy cast-iron outer frame
	kit.box("metal_dark", Vector3(w, h, 0.16), center, basis, C_DARK)
	# Raise the diffuser clear of the backing while keeping it behind the slats.
	kit.box("furnace", Vector3(w - 0.22, h - 0.22, 0.05), center + n * 0.077, basis,
		Color(1.0, 0.46, 0.12, 0.90))
	var slats := maxi(4, int(round(h / 0.18)))
	for i in slats:
		var y := -h * 0.5 + 0.12 + (float(i) + 0.5) * (h - 0.24) / float(slats)
		kit.box("metal_dark", Vector3(w - 0.16, 0.065, 0.10),
			center + Vector3.UP * y + n * 0.085, basis, C_DARK)
	for sx: float in [-0.28, 0.28]:
		kit.box("steel_dark", Vector3(0.05, h - 0.12, 0.11),
			center + waxis * (w * sx) + n * 0.09, basis, C_METAL)


## V4 Heavy-industrial facade: recessed bay wall + deep cast-iron mullions + concrete spandrels.
static func _curtain(kit, mat: String, a: Vector3, b: Vector3, y0: float, y1: float,
		out_n: Vector3, bay: float, floor_h: float, col := Color.WHITE,
		shell_insets := Vector2.ZERO, end_trim := Vector2i.ONE) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.01 or y1 <= y0:
		return
	var dir := d / length
	var thickness := 0.68
	# The adjoining facade owns the corner return. Butt this shell up to its inside face.
	var shell_a := a + dir * shell_insets.x
	var shell_b := b - dir * shell_insets.y
	var shell_length := length - shell_insets.x - shell_insets.y
	var mid := (shell_a + shell_b) * 0.5 - out_n * thickness * 0.5
	mid.y = (y0 + y1) * 0.5
	var size := Vector3(shell_length, y1 - y0, thickness) if absf(dir.x) > absf(dir.z) else Vector3(thickness, y1 - y0, shell_length)
	kit.box(mat, size, mid, Basis.IDENTITY, col)
	# Deep cast-iron structural mullions
	var count := maxi(2, int(round(length / bay)))
	for i in range(1 - end_trim.x, count + end_trim.y):
		var t := float(i) / float(count)
		var p := a.lerp(b, t) + out_n * 0.10
		p.y = (y0 + y1) * 0.5
		var is_major := (i % 3 == 0)
		var mw := 0.28 if is_major else 0.16
		var md := 0.28 if is_major else 0.18
		var msize := Vector3(mw, y1 - y0, md) if absf(dir.x) > absf(dir.z) else Vector3(md, y1 - y0, mw)
		kit.box("concrete_dark" if is_major else "metal_dark", msize, p, Basis.IDENTITY, C_CONC if is_major else C_DARK)
	# Poured-concrete horizontal floor ledges
	var floors := maxi(1, int(floor((y1 - y0) / floor_h)))
	for f in floors:
		var y := y0 + float(f) * floor_h
		var p2 := (a + b) * 0.5 + out_n * 0.08
		p2.y = y
		var bsize := Vector3(length, 0.24, 0.18) if absf(dir.x) > absf(dir.z) else Vector3(0.18, 0.24, length)
		kit.box("concrete_dark", bsize, p2, Basis.IDENTITY, C_CONC)
	# Corner pilasters
	for i in 2:
		if end_trim[i] == 0:
			continue
		var q := (a if i == 0 else b) + out_n * 0.08
		q.y = (y0 + y1) * 0.5
		kit.box("concrete_dark", Vector3(0.52, y1 - y0, 0.52), q, Basis.IDENTITY, C_CONC)


static func _parapet_x(kit, ctx: Dictionary, x: float, z0: float, z1: float,
		base: float, h: float, t: float, col: Color, inward_x: float, trim := Vector2.ZERO) -> void:
	# End parapets own the corners. Their metal caps extend 6 cm beyond the concrete.
	var cap_start := z0 + trim.x + (0.06 if trim.x > 0.0 else 0.0)
	var cap_end := z1 - trim.y - (0.06 if trim.y > 0.0 else 0.0)
	_fbox(kit, "concrete", x - t * 0.5, x + t * 0.5, base, base + h, z0 + trim.x, z1 - trim.y, col)
	_fbox(kit, "metal_dark", x - t * 0.5 - 0.06, x + t * 0.5 + 0.06,
		base + h, base + h + 0.09, cap_start, cap_end, C_DARK)
	_solid(ctx, x - t * 0.5, x + t * 0.5, base, base + h, z0, z1, false)
	ctx.walls.append(_wall_units(x, z0, x, z1, base, base + h, Vector2(inward_x, 0.0), ctx))
	# Exterior cast-iron stiffening ribs along outside face only (zero inward protrusion!)
	var n_ribs := maxi(2, int(floor((z1 - z0) / 4.8)))
	for ri in n_ribs:
		var rz := lerpf(z0 + 1.2, z1 - 1.2, float(ri) / float(maxi(n_ribs - 1, 1)))
		var rx_out := x - inward_x * (t * 0.5 + 0.11)
		kit.box("metal_dark", Vector3(0.20, h + 0.05, 0.22), Vector3(rx_out, base + h * 0.5, rz), Basis.IDENTITY, C_DARK)


static func _parapet_z(kit, ctx: Dictionary, z: float, x0: float, x1: float,
		base: float, h: float, t: float, col: Color, inward_z: float) -> void:
	_fbox(kit, "concrete", x0, x1, base, base + h, z - t * 0.5, z + t * 0.5, col)
	_fbox(kit, "metal_dark", x0, x1, base + h, base + h + 0.09, z - t * 0.5 - 0.06, z + t * 0.5 + 0.06, C_DARK)
	_solid(ctx, x0, x1, base, base + h, z - t * 0.5, z + t * 0.5, false)
	ctx.walls.append(_wall_units(x0, z, x1, z, base, base + h, Vector2(0.0, inward_z), ctx))
	var n_ribs := maxi(2, int(floor((x1 - x0) / 4.8)))
	for ri in n_ribs:
		var rx := lerpf(x0 + 1.0, x1 - 1.0, float(ri) / float(maxi(n_ribs - 1, 1)))
		var rz_out := z - inward_z * (t * 0.5 + 0.11)
		kit.box("metal_dark", Vector3(0.22, h + 0.05, 0.20), Vector3(rx, base + h * 0.5, rz_out), Basis.IDENTITY, C_DARK)


static func _parapet_rect(kit, ctx: Dictionary, x0: float, x1: float, z0: float, z1: float,
		base: float, h: float, t: float, col: Color, _neon: bool) -> void:
	_parapet_x(kit, ctx, x0 + t * 0.5, z0, z1, base, h, t, col, 1.0, Vector2(t, t))
	_parapet_x(kit, ctx, x1 - t * 0.5, z0, z1, base, h, t, col, -1.0, Vector2(t, t))
	_parapet_z(kit, ctx, z0 + t * 0.5, x0, x1, base, h, t, col, 1.0)
	_parapet_z(kit, ctx, z1 - t * 0.5, x0, x1, base, h, t, col, -1.0)


static func _railing(kit, ctx: Dictionary, a: Vector2, b: Vector2, base: float, h: float,
		inward: Vector2, glass: bool, neon_col: Color) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.1:
		return
	var dir := d / length
	# Solid + wall for player collision (100% unchanged!).
	var t := 0.16
	var x0 := minf(a.x, b.x) - t * 0.5
	var x1 := maxf(a.x, b.x) + t * 0.5
	var z0 := minf(a.y, b.y) - t * 0.5
	var z1 := maxf(a.y, b.y) + t * 0.5
	_solid(ctx, x0, x1, base, base + h, z0, z1, false)
	ctx.walls.append(_wall_units(a.x, a.y, b.x, b.y, base, base + h, inward, ctx))
	# Heavy industrial stanchions + brushed steel handrail + kickplate
	var n := maxi(2, int(round(length / 2.0)))
	for i in n + 1:
		var t2 := float(i) / float(n)
		var p := a.lerp(b, t2)
		var post_height := h - 0.08
		kit.box("metal_dark", Vector3(0.11, post_height, 0.11), Vector3(p.x, base + post_height * 0.5, p.y), Basis.IDENTITY, C_DARK)
		kit.box("steel_dark", Vector3(0.16, 0.06, 0.16), Vector3(p.x, base + 0.03, p.y), Basis.IDENTITY, C_METAL)
	var mid := (a + b) * 0.5
	var yaw := atan2(-dir.y, dir.x)
	kit.box("steel", Vector3(length, 0.085, 0.14), Vector3(mid.x, base + h - 0.04, mid.y),
		Basis(Vector3.UP, yaw), C_METAL)
	kit.box("metal_dark", Vector3(length, 0.14, 0.06), Vector3(mid.x, base + 0.09, mid.y),
		Basis(Vector3.UP, yaw), C_DARK)
	kit.box("steel_dark", Vector3(length, 0.05, 0.07), Vector3(mid.x, base + 0.46, mid.y),
		Basis(Vector3.UP, yaw), C_METAL)
	if glass:
		kit.box("glass_rail", Vector3(length - 0.2, h - 0.36, 0.03),
			Vector3(mid.x, base + (h - 0.36) * 0.5 + 0.20, mid.y), Basis(Vector3.UP, yaw), Color.WHITE)
	else:
		for i in n:
			var t3 := (float(i) + 0.5) / float(n)
			var p2 := a.lerp(b, t3)
			kit.box("steel_dark", Vector3(0.05, h - 0.35, 0.05), Vector3(p2.x, base + (h - 0.35) * 0.5 + 0.18, p2.y),
				Basis.IDENTITY, C_METAL)
	kit.box("neon", Vector3(length - 0.2, 0.028, 0.028),
		Vector3(mid.x, base + h + 0.02, mid.y), Basis(Vector3.UP, yaw), neon_col)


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


# ------------------------------------------------------------------ V4 Heavy-Industrial Props
static func _machine_room(kit, ctx: Dictionary, base: Vector3, size: Vector3) -> void:
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	var top := base.y + size.y
	var roof := top + 0.22
	_solid(ctx, x0, x1, base.y, roof, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, roof)

	# Brutalist poured-concrete lower bunker + dark refractory brick upper belt + armored overhang
	_fbox(kit, "concrete", x0, x1, base.y, top - 1.15, z0, z1, C_CONC)
	_fbox(kit, "brick_dark", x0 + 0.04, x1 - 0.04, top - 1.15, top - 0.32, z0 + 0.04, z1 - 0.04, C_BRICK)
	_fbox(kit, "metal_dark", x0 - 0.08, x1 + 0.08, top - 0.32, top, z0 - 0.08, z1 + 0.08, C_DARK)
	_fbox(kit, "roof", x0 - 0.16, x1 + 0.16, top, roof, z0 - 0.16, z1 + 0.16, C_CONC_COOL)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var cx := base.x + sx * (size.x * 0.5 - 0.22)
			var cz := base.z + sz * (size.z * 0.5 - 0.22)
			_fbox(kit, "concrete_dark", cx - 0.26, cx + 0.26, base.y, top + 0.04, cz - 0.26, cz + 0.26, C_CONC)

	# Heavy black-iron riveted blast door + locking handwheel + bulkhead cage lamp on +Z face
	_fbox(kit, "metal_dark", base.x - 0.88, base.x + 0.88, base.y, base.y + 2.38, z1 - 0.02, z1 + 0.08, C_DARK)
	_fbox(kit, "steel_dark", base.x - 0.72, base.x + 0.72, base.y + 0.06, base.y + 2.24, z1 + 0.06, z1 + 0.13, C_METAL)
	kit.cyl("steel", 0.20, 0.20, 0.05, Vector3(base.x + 0.34, base.y + 1.18, z1 + 0.16),
		Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), 12, C_METAL)
	for i in 5:
		_fbox(kit, "metal_dark", base.x - 0.56, base.x + 0.56, base.y + 0.24 + float(i) * 0.14,
			base.y + 0.30 + float(i) * 0.14, z1 + 0.12, z1 + 0.16, C_DARK)
	_fbox(kit, "paint_yellow", base.x - 0.95, base.x + 0.95, base.y + 0.004, base.y + 0.014, z1 + 0.10, z1 + 0.52, C_PAINT_Y)
	kit.box("metal_dark", Vector3(0.56, 0.16, 0.26), Vector3(base.x, base.y + 2.62, z1 + 0.16), Basis.IDENTITY, C_DARK)
	kit.box("lamp", Vector3(0.42, 0.10, 0.18), Vector3(base.x, base.y + 2.54, z1 + 0.18), Basis.IDENTITY, COL_TUNGSTEN)

	# Recessed furnace pressure-relief louver on +X wall (facing combat arena)
	_furnace_louver(kit, Vector3(x1 + 0.04, base.y + 1.65, base.z), Vector2(minf(size.z - 1.4, 2.8), 1.25), Vector3(1, 0, 0))

	# Rooftop steam manifold, copper relief valve & rising steam plume (above top = y + size.y)
	_fbox(kit, "metal_dark", x1 - 1.85, x1 - 0.45, top + 0.22, top + 0.86, z0 + 0.45, z0 + 1.75, C_DARK)
	kit.flanged_pipe("steel_dark", "metal_dark",
		Vector3(x0 + 0.8, top + 0.46, base.z), Vector3(x1 - 0.8, top + 0.46, base.z), 0.16, 1.8, 10, C_METAL, C_DARK)
	kit.cyl("metal_dark", 0.32, 0.26, 0.55, Vector3(x1 - 1.15, top + 1.12, z0 + 1.10), Basis.IDENTITY, 12, C_DARK)
	kit.cyl("furnace", 0.20, 0.20, 0.10, Vector3(x1 - 1.15, top + 1.38, z0 + 1.10), Basis.IDENTITY, 10, COL_FURNACE)
	kit.steam_plume("steam_warm", Vector3(x1 - 1.15, top + 1.40, z0 + 1.10), 2.8, 4.8, 0.35)
	kit.flanged_pipe("metal_dark", "steel_dark",
		Vector3(x0 + 0.25, base.y, z1 + 0.06), Vector3(x0 + 0.25, top + 0.15, z1 + 0.06), 0.08, 1.4, 8, C_DARK, C_METAL)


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
		_fbox(kit, "concrete_dark", x0 - 0.22, x1 + 0.22, base.y, base.y + 0.22, z0 - 0.22, z1 + 0.22, C_CONC)
		_fbox(kit, "metal_dark", x0, x1, base.y + 0.22, base.y + h, z0, z1, C_DARK)
		_fbox(kit, "steel_dark", x0 - 0.04, x1 + 0.04, base.y + h, base.y + h + 0.08, z0 - 0.04, z1 + 0.04, C_METAL)
		# Twin industrial turbine fan shrouds + copper heat-exchanger coil header
		for fx in [-0.68, 0.68]:
			kit.cyl("metal_dark", 0.46, 0.44, 0.14, Vector3(cx + fx, base.y + h + 0.12, cz), Basis.IDENTITY, 18, C_DARK)
			for k in 6:
				var a := TAU * float(k) / 6.0
				kit.box("steel", Vector3(0.52, 0.03, 0.055),
					Vector3(cx + fx, base.y + h + 0.18, cz) + Vector3(cos(a) * 0.21, 0.0, sin(a) * 0.21),
					Basis(Vector3.UP, a), C_METAL)
		kit.flanged_pipe("copper", "metal_dark",
			Vector3(x0 + 0.25, base.y + h * 0.65, z1 - 0.02),
			Vector3(x1 - 0.25, base.y + h * 0.65, z1 - 0.02), 0.065, 0.85, 8, Color.WHITE, C_DARK)
		# Leave a depth gap on both sides of the glowing exchanger face.
		kit.box("furnace", Vector3(0.02, 0.66, d - 0.45), Vector3(x0 - 0.017, base.y + 0.82, cz),
			Basis.IDENTITY, Color(1.0, 0.45, 0.12, 0.65))
		for j in 6:
			_fbox(kit, "metal_dark", x0 - 0.055, x0 + 0.02, base.y + 0.42 + float(j) * 0.14,
				base.y + 0.48 + float(j) * 0.14, z0 + 0.18, z1 - 0.18, C_DARK)
		kit.box("paint_yellow", Vector3(0.48, 0.16, 0.02), Vector3(x1 - 0.48, base.y + h - 0.30, z1 + 0.02),
			Basis.IDENTITY, C_PAINT_Y)
		kit.box("lamp", Vector3(0.12, 0.06, 0.04), Vector3(x1 - 0.32, base.y + h - 0.14, z1 + 0.03),
			Basis.IDENTITY, COL_FURNACE)
		kit.disc("ao", maxf(w, d) * 0.64, Vector3(cx, base.y + 0.004, cz), 18, Color(1, 1, 1, 0.85))


static func _water_tank(kit, ctx: Dictionary, base: Vector3, radius: float, height: float) -> void:
	var legs := 0.85
	_cover(ctx, base.x, base.y, base.z, radius * 0.85, height + legs, true)
	# Heavy concrete footings + cross-braced black-iron legs
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var p := Vector3(base.x + sx * radius * 0.62, base.y, base.z + sz * radius * 0.62)
			kit.tube("metal_dark", p, p + Vector3(0, legs + 0.25, 0), 0.13, 8, C_DARK)
			kit.box("concrete_dark", Vector3(0.55, 0.18, 0.55), p + Vector3(0, 0.09, 0), Basis.IDENTITY, C_CONC)
		kit.tube("steel_dark",
			Vector3(base.x + sx * radius * 0.62, base.y + 0.18, base.z - radius * 0.62),
			Vector3(base.x + sx * radius * 0.62, base.y + legs, base.z + radius * 0.62), 0.045, 6, C_METAL)
	# Pressurized riveted iron accumulator drum + heavy steel tension hoops + domed cap
	kit.cyl("metal_dark", radius, radius, height, Vector3(base.x, base.y + legs + height * 0.5, base.z),
		Basis.IDENTITY, 24, C_DARK)
	kit.cyl("steel_dark", radius, radius * 0.68, 0.34, Vector3(base.x, base.y + legs + height + 0.17, base.z),
		Basis.IDENTITY, 24, C_METAL)
	for i in 5:
		var y := base.y + legs + 0.20 + float(i) * (height - 0.35) / 4.0
		kit.cyl("steel", radius + 0.045, radius + 0.045, 0.09, Vector3(base.x, y, base.z), Basis.IDENTITY, 24, C_METAL)
	# Top copper pressure relief valve + steam wisp
	kit.cyl("copper", 0.26, 0.22, 0.28, Vector3(base.x, base.y + legs + height + 0.42, base.z), Basis.IDENTITY, 12, Color.WHITE)
	kit.steam_plume("steam_cool", Vector3(base.x, base.y + legs + height + 0.55, base.z), 2.2, 3.8, 0.6)
	# Maintenance ladder + flanged geothermal riser pipe
	for i in 8:
		kit.box("steel_dark", Vector3(0.06, 0.05, 0.36),
			Vector3(base.x + radius + 0.11, base.y + legs + 0.22 + float(i) * 0.34, base.z), Basis.IDENTITY, C_METAL)
	for sz_l in [-0.16, 0.16]:
		kit.tube("steel_dark", Vector3(base.x + radius + 0.11, base.y + 0.2, base.z + sz_l),
			Vector3(base.x + radius + 0.11, base.y + legs + height + 0.25, base.z + sz_l), 0.035, 6, C_METAL)
	kit.flanged_pipe("steel_dark", "copper",
		Vector3(base.x - radius * 0.68, base.y + 0.05, base.z + radius * 0.78),
		Vector3(base.x - radius * 0.68, base.y + legs + height * 0.85, base.z + radius * 0.78),
		0.11, 1.1, 8, C_METAL, Color.WHITE)


static func _antenna_mast(kit, ctx: Dictionary, base: Vector3, height: float, lattice: bool) -> void:
	_solid(ctx, base.x - 0.55, base.x + 0.55, base.y, base.y + 0.6, base.z - 0.55, base.z + 0.55, false)
	_fbox(kit, "concrete_dark", base.x - 0.55, base.x + 0.55, base.y, base.y + 0.58, base.z - 0.55, base.z + 0.55, C_CONC)
	if lattice:
		var r := 0.52
		var segs := maxi(4, int(height / 1.4))
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				kit.tube("metal_dark", Vector3(base.x + sx * r, base.y + 0.55, base.z + sz * r),
					Vector3(base.x + sx * r * 0.35, base.y + height, base.z + sz * r * 0.35), 0.045, 6, C_DARK)
		for i in segs:
			var t0 := float(i) / float(segs)
			var t1 := float(i + 1) / float(segs)
			var y0 := base.y + 0.55 + t0 * (height - 0.55)
			var y1 := base.y + 0.55 + t1 * (height - 0.55)
			var r0 := lerpf(r, r * 0.35, t0)
			var r1 := lerpf(r, r * 0.35, t1)
			for sx in [-1.0, 1.0]:
				kit.tube("steel_dark", Vector3(base.x + sx * r0, y0, base.z - r0), Vector3(base.x + sx * r1, y1, base.z + r1), 0.026, 5, C_METAL)
				kit.tube("steel_dark", Vector3(base.x + sx * r0, y0, base.z + r0), Vector3(base.x + sx * r1, y1, base.z - r1), 0.026, 5, C_METAL)
	else:
		kit.flanged_pipe("metal_dark", "steel", Vector3(base.x, base.y + 0.55, base.z),
			Vector3(base.x, base.y + height, base.z), 0.11, 2.0, 10, C_DARK, C_METAL)
		for i in 3:
			kit.box("steel_dark", Vector3(0.90, 0.06, 0.06), Vector3(base.x, base.y + 1.2 + float(i) * 1.2, base.z),
				Basis.IDENTITY, C_METAL)
	var dish_y := base.y + height * 0.62
	_dish(kit, Vector3(base.x + 0.35, dish_y, base.z), 0.58, -0.5)
	_dish(kit, Vector3(base.x - 0.32, dish_y + 1.1, base.z + 0.2), 0.44, 0.7)
	kit.cyl("metal_dark", 0.14, 0.14, 0.26, Vector3(base.x, base.y + height + 0.13, base.z), Basis.IDENTITY, 10, C_DARK)
	kit.cyl("neon", 0.12, 0.12, 0.22, Vector3(base.x, base.y + height + 0.35, base.z), Basis.IDENTITY, 10, COL_CRIMSON)


static func _dish(kit, p: Vector3, r: float, tilt: float) -> void:
	var basis := Basis.from_euler(Vector3(PI * 0.5 + tilt, 0.4, 0.0))
	kit.cyl("steel", r, r * 0.24, 0.12, p, basis, 18, C_METAL)
	kit.tube("metal_dark", p, p + Vector3(0, -0.55, 0), 0.045, 6, C_DARK)
	kit.cyl("copper", 0.07, 0.05, 0.24, p + Vector3(0, 0.06, 0), basis, 8, Color.WHITE)


static func _ac_unit(kit, ctx: Dictionary, base: Vector3, _yaw: float) -> void:
	var w := 1.65
	var d := 1.05
	var h := 1.35
	_solid(ctx, base.x - w * 0.5, base.x + w * 0.5, base.y, base.y + h + 0.13, base.z - d * 0.5, base.z + d * 0.5, true)
	_platform_box(ctx, base.x - w * 0.5, base.x + w * 0.5, base.z - d * 0.5, base.z + d * 0.5, base.y + h + 0.13)
	_fbox(kit, "concrete_dark", base.x - w * 0.5 - 0.06, base.x + w * 0.5 + 0.06, base.y, base.y + 0.13,
		base.z - d * 0.5 - 0.06, base.z + d * 0.5 + 0.06, C_CONC)
	_fbox(kit, "metal_dark", base.x - w * 0.5, base.x + w * 0.5, base.y + 0.13, base.y + h,
		base.z - d * 0.5, base.z + d * 0.5, C_DARK)
	_fbox(kit, "steel_dark", base.x - w * 0.5 - 0.02, base.x + w * 0.5 + 0.02, base.y + h - 0.06,
		base.y + h + 0.04, base.z - d * 0.5 - 0.02, base.z + d * 0.5 + 0.02, C_METAL)
	for i in 2:
		var fx := base.x + (float(i) - 0.5) * 0.72
		kit.cyl("metal_dark", 0.31, 0.31, 0.07, Vector3(fx, base.y + h + 0.07, base.z), Basis.IDENTITY, 16, C_DARK)
		for k in 5:
			var a := TAU * float(k) / 5.0
			kit.box("steel", Vector3(0.38, 0.025, 0.045),
				Vector3(fx + cos(a) * 0.15, base.y + h + 0.11, base.z + sin(a) * 0.15),
				Basis(Vector3.UP, a), C_METAL)
	for j in 5:
		_fbox(kit, "steel_dark", base.x - w * 0.5 + 0.12, base.x + w * 0.5 - 0.12,
			base.y + 0.28 + float(j) * 0.17, base.y + 0.34 + float(j) * 0.17,
			base.z + d * 0.5 - 0.01, base.z + d * 0.5 + 0.03, C_METAL)
	kit.box("copper", Vector3(0.16, h - 0.32, 0.12), Vector3(base.x - w * 0.5 + 0.14, base.y + h * 0.5 + 0.04, base.z),
		Basis.IDENTITY, Color.WHITE)
	kit.box("lamp", Vector3(0.11, 0.05, 0.03), Vector3(base.x + w * 0.5 - 0.20, base.y + h - 0.22, base.z + d * 0.5 + 0.03),
		Basis.IDENTITY, COL_FURNACE)
	kit.box("paint_yellow", Vector3(0.32, 0.14, 0.02), Vector3(base.x - w * 0.5 + 0.32, base.y + h - 0.24, base.z + d * 0.5 + 0.02),
		Basis.IDENTITY, C_PAINT_Y)
	kit.disc("ao", maxf(w, d) * 0.68, Vector3(base.x, base.y + 0.004, base.z), 16, Color(1, 1, 1, 0.85))


static func _cable_reel(kit, ctx: Dictionary, base: Vector3, radius: float, width: float) -> void:
	_cover(ctx, base.x, base.y, base.z, radius, radius * 2.0 + 0.2, false)
	var axis := Basis(Vector3.BACK, PI * 0.5)
	kit.cyl("rubber", radius * 0.84, radius * 0.84, width, Vector3(base.x, base.y + radius, base.z), axis, 22, Color(0.75, 0.75, 0.78))
	kit.cyl("copper", radius * 0.86, radius * 0.86, width * 0.32, Vector3(base.x, base.y + radius, base.z), axis, 20, Color.WHITE)
	for sx in [-1.0, 1.0]:
		kit.cyl("metal_dark", radius, radius, 0.09,
			Vector3(base.x + sx * (width * 0.5 + 0.04), base.y + radius, base.z), axis, 22, C_DARK)
		kit.cyl("steel", radius * 0.34, radius * 0.34, 0.13,
			Vector3(base.x + sx * (width * 0.5 + 0.07), base.y + radius, base.z), axis, 12, C_METAL)
	_fbox(kit, "metal_dark", base.x - radius * 0.75, base.x + radius * 0.75, base.y, base.y + 0.14,
		base.z - width * 0.52, base.z + width * 0.52, C_DARK)
	kit.box("paint_yellow", Vector3(0.32, 0.10, 0.04), Vector3(base.x, base.y + radius * 1.95, base.z),
		Basis.IDENTITY, C_PAINT_Y)


static func _vent_stack(kit, ctx: Dictionary, base: Vector3, height: float, radius: float) -> void:
	_cover(ctx, base.x, base.y, base.z, radius * 1.2, height, false)
	kit.cyl("concrete_dark", radius * 1.25, radius * 1.15, 0.18, Vector3(base.x, base.y + 0.09, base.z), Basis.IDENTITY, 14, C_CONC)
	kit.flanged_pipe("metal_dark", "steel", Vector3(base.x, base.y + 0.15, base.z),
		Vector3(base.x, base.y + height, base.z), radius, 0.65, 14, C_DARK, C_METAL)
	kit.cyl("metal_dark", radius * 1.32, radius * 1.32, 0.08, Vector3(base.x, base.y + height + 0.04, base.z),
		Basis.IDENTITY, 16, C_DARK)
	kit.cyl("furnace", radius * 0.75, radius * 0.75, 0.08, Vector3(base.x, base.y + height + 0.02, base.z),
		Basis.IDENTITY, 12, COL_FURNACE)
	kit.cyl("steel_dark", radius * 1.05, radius * 0.20, 0.20, Vector3(base.x, base.y + height + 0.18, base.z),
		Basis.IDENTITY, 14, C_METAL)
	kit.disc("ao", radius * 1.9, Vector3(base.x, base.y + 0.004, base.z), 16, Color(1, 1, 1, 0.85))


static func _crate_stack(kit, ctx: Dictionary, base: Vector3) -> void:
	_solid(ctx, base.x - 0.75, base.x + 0.75, base.y, base.y + 1.16, base.z - 0.7, base.z + 0.7, true)
	_platform_box(ctx, base.x - 0.75, base.x + 0.75, base.z - 0.7, base.z + 0.7, base.y + 1.16)
	_fbox(kit, "metal_dark", base.x - 0.72, base.x + 0.72, base.y, base.y + 0.12, base.z - 0.66, base.z + 0.66, C_DARK)
	for i in 3:
		var y := base.y + 0.12 + float(i) * 0.36
		var mat_name := "rust" if i < 2 else "metal_dark"
		_fbox(kit, mat_name, base.x - 0.66, base.x + 0.66, y, y + 0.33, base.z - 0.60, base.z + 0.60, Color.WHITE)
		for sx: float in [-0.52, 0.0, 0.52]:
			_fbox(kit, "steel_dark", base.x + sx - 0.05, base.x + sx + 0.05, y, y + 0.34, base.z - 0.62, base.z + 0.62, C_METAL)
	kit.box("paint_yellow", Vector3(0.34, 0.20, 0.02), Vector3(base.x, base.y + 0.76, base.z + 0.63),
		Basis.IDENTITY, C_PAINT_Y)


static func _b_tower_detail(kit, _ctx: Dictionary) -> void:
	# West face of the 320m B Tower (seen up-close for 80 m along the S-channel!):
	# Concrete exoskeleton piers, giant diagonal steel X-bracing trusses, 4 flanged
	# black-iron geothermal steam risers with steam plumes, multi-tier grating catwalks,
	# and deep-recessed industrial observation windows (warm tungsten & cool cyan).
	var x := B_TOWER_X0 - 0.05

	# 1) Deep-recessed armored observation windows (alternating warm tungsten & cool cyan)
	for y in [81.2, 85.4, 89.6, 93.8, 98.0, 102.2, 106.4, 110.6]:
		for z in [1849.0, 1854.0, 1859.0, 1864.0, 1869.0, 1874.0, 1879.0, 1884.0, 1889.0, 1894.0, 1899.0, 1904.0, 1909.0]:
			var lit := fmod(absf(sin(float(int(y * 10.0) + int(z)) * 12.9898)), 1.0)
			if lit < 0.44:
				continue
			var col := Color(1.0, 0.58, 0.22, 0.85) if lit > 0.68 else Color(0.46, 0.82, 1.0, 0.75)
			kit.box("lamp", Vector3(0.06, 1.15, 1.65), Vector3(x + 0.008, y, z), Basis.IDENTITY, col)
			# Heavy cast-iron hooded window frame
			kit.box("metal_dark", Vector3(0.28, 0.16, 1.92), Vector3(x - 0.08, y + 0.64, z), Basis.IDENTITY, C_DARK)
			kit.box("metal_dark", Vector3(0.22, 0.14, 1.92), Vector3(x - 0.06, y - 0.64, z), Basis.IDENTITY, C_DARK)
			for sz in [-0.88, 0.0, 0.88]:
				kit.box("steel_dark", Vector3(0.20, 1.32, 0.10), Vector3(x - 0.06, y, z + sz), Basis.IDENTITY, C_METAL)

	# 2) Monumental Concrete Exoskeleton Piers & Diagonal Steel Mega-Trusses (above y = 79.6 m!)
	var pier_zs := [1837.2, 1852.0, 1868.0, 1884.0, 1900.0, 1914.8]
	for pz in pier_zs:
		kit.tapered_box("concrete", Vector3(B_TOWER_X0 - 0.52, 79.6, pz),
			Vector2(1.05, 1.45), Vector2(0.75, 1.15), 145.0, Vector2(0.15, 0.0), 0.0, C_CONC)
		# Concrete corbel bracket transitioning cleanly at y = 79.6 m
		kit.tapered_box("concrete_dark", Vector3(B_TOWER_X0 - 0.08, 77.8, pz),
			Vector2(0.20, 1.35), Vector2(1.05, 1.45), 1.8, Vector2(-0.44, 0.0), 0.0, C_CONC)
	for bi in range(pier_zs.size() - 1):
		var z_a: float = pier_zs[bi]
		var z_b: float = pier_zs[bi + 1]
		for tier_y: float in [88.0, 118.0, 154.0, 194.0]:
			kit.i_beam("steel_dark", Vector3(B_TOWER_X0 - 0.62, tier_y, z_a),
				Vector3(B_TOWER_X0 - 0.62, tier_y + 22.0, z_b), 0.45, 0.26, 0.055, C_METAL)
			# Stagger the crossed beams in depth where their flanges meet.
			kit.i_beam("steel_dark", Vector3(B_TOWER_X0 - 0.76, tier_y + 22.0, z_a),
				Vector3(B_TOWER_X0 - 0.76, tier_y, z_b), 0.45, 0.26, 0.055, C_METAL)

	# 3) Rows of Heavy Black-Iron Geothermal Steam Risers + Flanged Saddle Clamps + Steam Plumes!
	for rz_base in [1845.8, 1861.2, 1877.2, 1893.2, 1908.6]:
		for pair_i in 2:
			var rz: float = rz_base + float(pair_i) * 1.15
			var rad: float = 0.26 if pair_i == 0 else 0.17
			var mat_p: String = "metal_dark" if pair_i == 0 else "steel_dark"
			# Main high-rise riser from y = 79.5 to 220 m
			kit.flanged_pipe(mat_p, "steel",
				Vector3(B_TOWER_X0 - 0.48, 79.5, rz), Vector3(B_TOWER_X0 - 0.48, 220.0, rz),
				rad, 7.5, 10, C_DARK if pair_i == 0 else C_METAL, C_METAL)
			# Flush feeder drop down to deck manifold (x = 7.38 so S-channel stays 100% clear)
			kit.flanged_pipe(mat_p, "metal_dark",
				Vector3(B_TOWER_X0 - 0.12, B_DECK + 0.1, rz), Vector3(B_TOWER_X0 - 0.12, 79.6, rz),
				0.10, 2.4, 8, C_METAL, C_DARK)
		# Heavy steel pipe clamp saddle every 12m
		for cy in [83.0, 95.0, 107.0, 122.0, 140.0]:
			kit.box("metal_dark", Vector3(0.68, 0.34, 2.2), Vector3(B_TOWER_X0 - 0.38, cy, rz_base + 0.58),
				Basis.IDENTITY, C_DARK)
	# Geothermal relief valves & rising warm furnace steam plumes on West Face
	for sv_p in [Vector3(B_TOWER_X0 - 0.72, 84.8, 1853.0), Vector3(B_TOWER_X0 - 0.72, 86.2, 1877.2),
			Vector3(B_TOWER_X0 - 0.72, 84.8, 1901.5)]:
		kit.cyl("copper", 0.24, 0.20, 0.42, sv_p, Basis.IDENTITY, 10, Color.WHITE)
		kit.cyl("furnace", 0.18, 0.18, 0.12, sv_p + Vector3(0, 0.22, 0), Basis.IDENTITY, 10, COL_FURNACE)
		kit.steam_plume("steam_warm", sv_p + Vector3(-0.15, 0.25, 0), 3.8, 6.8, fmod(sv_p.z * 0.13, 1.0))

	# 4) Multi-Tier Steel Grating Catwalks + Diagonal Raker Struts + Cage Ladders
	for spec in [[83.6, 1846.0, 1906.0], [99.2, 1848.0, 1902.0], [120.5, 1850.0, 1898.0], [152.0, 1854.0, 1894.0]]:
		var wy: float = spec[0]
		var wz0: float = spec[1]
		var wz1: float = spec[2]
		_fbox(kit, "metal_dark", B_TOWER_X0 - 1.35, B_TOWER_X0 + 0.05, wy, wy + 0.18, wz0, wz1, C_DARK)
		var n_posts := maxi(6, int((wz1 - wz0) / 5.0))
		for i in n_posts + 1:
			var z := lerpf(wz0, wz1, float(i) / float(n_posts))
			kit.box("steel_dark", Vector3(0.08, 1.15, 0.08), Vector3(B_TOWER_X0 - 1.30, wy + 0.62, z),
				Basis.IDENTITY, C_METAL)
			if i % 2 == 0:
				kit.i_beam("steel_dark", Vector3(B_TOWER_X0 - 1.28, wy, z),
					Vector3(B_TOWER_X0 + 0.02, wy - 1.65, z), 0.18, 0.12, 0.04, C_METAL)
		kit.box("steel", Vector3(0.08, 0.08, wz1 - wz0), Vector3(B_TOWER_X0 - 1.30, wy + 1.18, (wz0 + wz1) * 0.5),
			Basis.IDENTITY, C_METAL)
		kit.box("steel_dark", Vector3(0.05, 0.06, wz1 - wz0), Vector3(B_TOWER_X0 - 1.30, wy + 0.58, (wz0 + wz1) * 0.5),
			Basis.IDENTITY, C_METAL)

	# 5) Recessed Furnace Boiler Louver Banks & Giant Riveted Industrial Sector Plaques
	_furnace_louver(kit, Vector3(B_TOWER_X0 - 0.18, 91.5, 1860.0), Vector2(11.0, 3.4), Vector3(-1, 0, 0))
	_furnace_louver(kit, Vector3(B_TOWER_X0 - 0.18, 91.5, 1892.0), Vector2(11.0, 3.4), Vector3(-1, 0, 0))
	_furnace_louver(kit, Vector3(B_TOWER_X0 - 0.18, 112.0, 1876.0), Vector2(16.0, 4.2), Vector3(-1, 0, 0))
	_wall_sign(kit, Vector3(B_TOWER_X0 - 0.32, 105.0, 1869.0), Vector2(13.5, 9.5),
		Vector3(-1, 0, 0), COL_FURNACE, COL_CRIMSON)
	_wall_sign(kit, Vector3(x, 79.35, 1841.5), Vector2(5.2, 0.95), Vector3(-1, 0, 0),
		COL_FURNACE, COL_CRIMSON)
	_wall_sign(kit, Vector3(x - 0.25, 81.2, 1858.0), Vector2(7.2, 1.25), Vector3(-1, 0, 0),
		COL_FURNACE, COL_STEEL_CYAN)

	# Downward floodlight housings illuminating the S-channel
	for z in [1852.0, 1868.0, 1884.0, 1900.0]:
		kit.box("metal_dark", Vector3(0.42, 0.22, 0.65), Vector3(B_TOWER_X0 - 0.30, 79.6, z), Basis.IDENTITY, C_DARK)
		kit.box("lamp", Vector3(0.28, 0.08, 0.50), Vector3(B_TOWER_X0 - 0.38, 79.48, z), Basis.IDENTITY, COL_TUNGSTEN)


static func _b_tower_south(kit, _ctx: Dictionary) -> void:
	# South face of B Tower (z = 1836) + Podium south face below B_DECK (facing A-roof jump!):
	# Brutalist exoskeleton buttresses, heavy diagonal steel X-braces, twin Ø0.6m black-iron
	# geothermal risers, south maintenance catwalks, recessed furnace grates & sector plaque!
	var z := B_NEAR - 0.06

	# Lit industrial control-room windows on tower south face
	for y in [80.8, 85.0, 89.2, 93.4, 97.6, 101.8, 106.0, 110.2]:
		for x in [9.2, 11.4, 13.6, 16.4, 18.6, 20.8]:
			var h := fmod(absf(sin(float(int(y * 10.0) + int(x * 10.0)) * 7.31)), 1.0)
			if h < 0.44:
				continue
			var col := Color(1.0, 0.58, 0.22, 0.85) if h > 0.66 else Color(0.46, 0.82, 1.0, 0.72)
			kit.box("lamp", Vector3(1.45, 1.12, 0.06), Vector3(x, y, z - 0.033), Basis.IDENTITY, col)
			kit.box("metal_dark", Vector3(1.65, 0.14, 0.24), Vector3(x, y + 0.62, z - 0.10), Basis.IDENTITY, C_DARK)
			kit.box("metal_dark", Vector3(1.65, 0.12, 0.20), Vector3(x, y - 0.62, z - 0.08), Basis.IDENTITY, C_DARK)

	# Monumental South-Face Concrete Exoskeleton Piers + Giant Steel X-Braces
	for px in [B_TOWER_X0 + 0.4, B_TOWER_CX, B_TOWER_X1 - 0.4]:
		kit.tapered_box("concrete", Vector3(px, 0.0, B_NEAR - 0.62),
			Vector2(1.55, 1.35), Vector2(0.95, 0.85), 240.0, Vector2(0.0, 0.22), 0.0, C_CONC)
	for tier_y in [62.0, 96.0, 132.0, 172.0, 214.0]:
		kit.i_beam("steel_dark", Vector3(B_TOWER_X0 + 0.5, tier_y, B_NEAR - 0.68),
			Vector3(B_TOWER_X1 - 0.5, tier_y + 26.0, B_NEAR - 0.68), 0.48, 0.28, 0.06, C_METAL)
		kit.i_beam("steel_dark", Vector3(B_TOWER_X1 - 0.5, tier_y, B_NEAR - 0.82),
			Vector3(B_TOWER_X0 + 0.5, tier_y + 26.0, B_NEAR - 0.82), 0.48, 0.28, 0.06, C_METAL)

	# Twin Giant Black-Iron Geothermal Risers climbing South Face + Steam Relief Plume
	for sx_pipe in [8.85, 21.15]:
		kit.flanged_pipe("metal_dark", "steel",
			Vector3(sx_pipe, 10.0, B_NEAR - 0.52), Vector3(sx_pipe, 230.0, B_NEAR - 0.52),
			0.30, 8.0, 12, C_DARK, C_METAL)
	kit.flanged_pipe("metal_dark", "copper",
		Vector3(8.85, 78.6, B_NEAR - 0.52), Vector3(21.15, 78.6, B_NEAR - 0.52), 0.24, 4.0, 10, C_DARK, Color.WHITE)
	kit.steam_plume("steam_warm", Vector3(9.0, 82.0, B_NEAR - 0.85), 4.2, 7.2, 0.15)

	# South-Face Cantilevered Steel Grating Catwalk at y = 79.8 m & 94.5 m
	for cy in [79.8, 94.5]:
		_fbox(kit, "metal_dark", B_TOWER_X0 + 0.8, B_TOWER_X1 - 0.8, cy, cy + 0.18, B_NEAR - 1.35, B_NEAR - 0.05, C_DARK)
		kit.box("steel", Vector3(B_TOWER_X1 - B_TOWER_X0 - 1.6, 0.08, 0.08),
			Vector3(B_TOWER_CX, cy + 1.15, B_NEAR - 1.30), Basis.IDENTITY, C_METAL)
		for cx_p in [9.5, 13.2, 16.8, 20.5]:
			kit.box("steel_dark", Vector3(0.08, 1.15, 0.08), Vector3(cx_p, cy + 0.58, B_NEAR - 1.30), Basis.IDENTITY, C_METAL)
			kit.i_beam("steel_dark", Vector3(cx_p, cy, B_NEAR - 1.28),
				Vector3(cx_p, cy - 1.55, B_NEAR - 0.08), 0.18, 0.12, 0.04, C_METAL)

	# Recessed molten furnace boiler louver + Heavy Industrial Sector Plaque visible from A!
	_furnace_louver(kit, Vector3(B_TOWER_CX, 76.2, z - 0.18), Vector2(10.8, 2.4), Vector3(0, 0, -1))
	_wall_sign(kit, Vector3(B_TOWER_CX, 85.8, B_NEAR - 0.58), Vector2(11.4, 6.2),
		Vector3(0, 0, -1), COL_FURNACE, COL_CRIMSON)

	# Podium south face below B_DECK (y = 58..75.0, strictly below landing mouth!):
	# Cantilevered steel corbel trusses, recessed furnace exhaust grates & warning sign!
	for px in [-6.4, -3.2, 0.0, 3.2, 6.4]:
		kit.i_beam("steel_dark", Vector3(px, B_DECK - 6.2, B_NEAR - 0.12),
			Vector3(px, B_DECK - 0.65, B_NEAR - 0.95), 0.36, 0.22, 0.05, C_METAL)
		kit.box("metal_dark", Vector3(0.32, 0.42, 0.95), Vector3(px, B_DECK - 0.78, B_NEAR - 0.48), Basis.IDENTITY, C_DARK)
	_furnace_louver(kit, Vector3(-4.2, 71.8, B_NEAR - 0.18), Vector2(4.4, 1.9), Vector3(0, 0, -1))
	_furnace_louver(kit, Vector3(4.2, 71.8, B_NEAR - 0.18), Vector2(4.4, 1.9), Vector3(0, 0, -1))
	_wall_sign(kit, Vector3(0.0, 67.2, B_NEAR - 0.24), Vector2(9.8, 5.4), Vector3(0, 0, -1),
		COL_FURNACE, COL_CRIMSON)


static func _cabinet(kit, ctx: Dictionary, base: Vector3, size: Vector3, _yaw: float) -> void:
	var x0 := base.x - size.x * 0.5
	var x1 := base.x + size.x * 0.5
	var z0 := base.z - size.z * 0.5
	var z1 := base.z + size.z * 0.5
	_solid(ctx, x0, x1, base.y, base.y + size.y, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, base.y + size.y)
	_fbox(kit, "concrete_dark", x0 - 0.08, x1 + 0.08, base.y, base.y + 0.14, z0 - 0.08, z1 + 0.08, C_CONC)
	_fbox(kit, "metal_dark", x0, x1, base.y + 0.14, base.y + size.y, z0, z1, C_DARK)
	_fbox(kit, "steel_dark", x0 - 0.03, x1 + 0.03, base.y + size.y - 0.08, base.y + size.y + 0.04, z0 - 0.03, z1 + 0.03, C_METAL)
	# Twin recessed armored switchgear doors + copper busbar window + status indicators
	for sx: float in [-0.24, 0.24]:
		var cx := base.x + sx * size.x
		_fbox(kit, "metal", cx - size.x * 0.20, cx + size.x * 0.20, base.y + 0.22, base.y + size.y - 0.16,
			z1 - 0.01, z1 + 0.04, C_METAL)
	for i in 4:
		_fbox(kit, "steel_dark", x0 + 0.16, x1 - 0.16, base.y + 0.34 + float(i) * 0.22,
			base.y + 0.39 + float(i) * 0.22, z1 + 0.04, z1 + 0.07, C_METAL)
	kit.box("lamp", Vector3(0.10, 0.05, 0.03), Vector3(x1 - 0.22, base.y + size.y - 0.28, z1 + 0.06),
		Basis.IDENTITY, COL_FURNACE)
	kit.box("lamp", Vector3(0.10, 0.05, 0.03), Vector3(x1 - 0.36, base.y + size.y - 0.28, z1 + 0.06),
		Basis.IDENTITY, COL_STEEL_CYAN)
	kit.box("paint_yellow", Vector3(0.32, 0.20, 0.02), Vector3(x0 + 0.32, base.y + size.y - 0.34, z1 + 0.06),
		Basis.IDENTITY, C_PAINT_Y)
	kit.disc("ao", maxf(size.x, size.z) * 0.72, Vector3(base.x, base.y + 0.004, base.z), 16, Color(1, 1, 1, 0.85))


static func _solar_array(kit, ctx: Dictionary, x0: float, x1: float, z0: float, z1: float, phase: float) -> void:
	# V4 Heavy-Industrial Armored Capacitor & Photovoltaic Collector Bank:
	# 100% strictly inside original collision envelope [x0..x1, B_DECK..B_DECK+3.6, z0..z1]!
	var height := 2.45
	var roof := B_DECK + height + 0.45
	_solid(ctx, x0, x1, B_DECK, roof, z0, z1, true)
	_platform_box(ctx, x0, x1, z0, z1, roof)

	# 1) Heavy riveted black-iron & concrete blast curb + crisp yellow caution trim
	_fbox(kit, "concrete_dark", x0 + 0.02, x1 - 0.02, B_DECK, B_DECK + 0.28, z0 + 0.02, z1 - 0.02, C_CONC)
	_fbox(kit, "metal_dark", x0, x1, B_DECK + 0.24, B_DECK + 0.44, z0, z0 + 0.14, C_DARK)
	_fbox(kit, "metal_dark", x0, x1, B_DECK + 0.24, B_DECK + 0.44, z1 - 0.14, z1, C_DARK)
	_fbox(kit, "metal_dark", x0, x0 + 0.14, B_DECK + 0.24, B_DECK + 0.44, z0, z1, C_DARK)
	_fbox(kit, "metal_dark", x1 - 0.14, x1, B_DECK + 0.24, B_DECK + 0.44, z0, z1, C_DARK)
	for sx in [x0 + 0.04, x1 - 0.04]:
		_fbox(kit, "paint_yellow", sx - 0.035, sx + 0.035, B_DECK + 0.44, B_DECK + 0.47,
			z0 + 0.14, z1 - 0.14, C_PAINT_Y)
	for sz in [z0 + 0.04, z1 - 0.04]:
		_fbox(kit, "paint_yellow", x0 + 0.14, x1 - 0.14, B_DECK + 0.44, B_DECK + 0.47,
			sz - 0.035, sz + 0.035, C_PAINT_Y)

	# 2) Internal Heavy Capacitor Drums, Copper Busbars & Heatsink Transformer Cores (y = B_DECK+0.28..1.35)
	var mid_x := (x0 + x1) * 0.5
	for ri in 4:
		var rz := lerpf(z0 + 1.6, z1 - 1.6, float(ri) / 3.0)
		# Twin horizontal black-iron high-voltage capacitor drums
		var drum_axis := Basis(Vector3.BACK, PI * 0.5)
		kit.cyl("metal_dark", 0.36, 0.36, (x1 - x0) * 0.68, Vector3(mid_x, B_DECK + 0.72, rz), drum_axis, 14, C_DARK)
		for cx_ring in [mid_x - 1.8, mid_x, mid_x + 1.8]:
			kit.cyl("copper", 0.39, 0.39, 0.10, Vector3(cx_ring, B_DECK + 0.72, rz), drum_axis, 14, Color.WHITE)
		# Recessed furnace/charge core slit under the collector rack
		kit.box("furnace", Vector3((x1 - x0) * 0.52, 0.08, 0.12), Vector3(mid_x, B_DECK + 0.48, rz),
			Basis.IDENTITY, Color(1.0, 0.48, 0.14, 0.65))
	# Longitudinal copper collector busbars & steel I-beam spine girders
	for i in 4:
		var x := lerpf(x0 + 0.65, x1 - 0.65, float(i) / 3.0)
		kit.i_beam("steel_dark", Vector3(x, B_DECK + 1.18, z0 + 0.4),
			Vector3(x, B_DECK + 1.18, z1 - 0.4), 0.18, 0.12, 0.04, C_METAL)
		if i == 1 or i == 2:
			kit.tube("copper", Vector3(x + 0.16, B_DECK + 1.02, z0 + 0.5),
				Vector3(x + 0.16, B_DECK + 1.02, z1 - 0.5), 0.045, 8, Color.WHITE)
		for z in [z0 + 0.65, (z0 + z1) * 0.5, z1 - 0.65]:
			kit.tube("metal_dark", Vector3(x, B_DECK + 0.28, z), Vector3(x, B_DECK + 1.22, z), 0.06, 8, C_DARK)
			kit.tube("steel_dark", Vector3(x - 0.35, B_DECK + 0.28, z), Vector3(x, B_DECK + 1.15, z), 0.04, 6, C_METAL)

	# 3) Tilted Armored Dark-Silicon Collector Panels (4 cols x 9 rows + upper tier)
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
			var cy := B_DECK + 1.58 + (float(c) - 1.5) * 0.12 + sin(phase + float(r) * 0.2) * 0.02
			var a := Vector3(cx - w * 0.5, cy - slope * w * 0.5, cz - d * 0.5)
			var b := Vector3(cx + w * 0.5, cy + slope * w * 0.5, cz - d * 0.5)
			var cc := Vector3(cx + w * 0.5, cy + slope * w * 0.5, cz + d * 0.5)
			var dd := Vector3(cx - w * 0.5, cy - slope * w * 0.5, cz + d * 0.5)
			kit.quad_uv("solar", a, b, cc, dd, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			kit.tube("metal_dark", a, b, 0.030, 6, C_DARK)
			kit.tube("metal_dark", dd, cc, 0.030, 6, C_DARK)
			kit.tube("steel_dark", a, dd, 0.024, 6, C_METAL)
			kit.tube("steel_dark", b, cc, 0.024, 6, C_METAL)

	for c in cols:
		for r in 4:
			var cx2 := x0 + 0.45 + (float(c) + 0.5) * px
			var cz2 := z0 + 0.6 + (float(r) + 0.5) * ((z1 - z0 - 1.2) / 4.0)
			var w2 := px - 0.30
			var d2 := (z1 - z0 - 1.2) / 4.0 - 0.20
			var cy2 := B_DECK + 2.30 + (float(c) - 1.5) * 0.10
			var slope2 := -0.52
			var a2 := Vector3(cx2 - w2 * 0.5, cy2 - slope2 * w2 * 0.5, cz2 - d2 * 0.5)
			var b2 := Vector3(cx2 + w2 * 0.5, cy2 + slope2 * w2 * 0.5, cz2 - d2 * 0.5)
			var c2 := Vector3(cx2 + w2 * 0.5, cy2 + slope2 * w2 * 0.5, cz2 + d2 * 0.5)
			var d2v := Vector3(cx2 - w2 * 0.5, cy2 - slope2 * w2 * 0.5, cz2 + d2 * 0.5)
			kit.quad_uv("solar", a2, b2, c2, d2v, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			kit.tube("metal_dark", a2, b2, 0.026, 5, C_DARK)
			kit.tube("metal_dark", d2v, c2, 0.026, 5, C_DARK)

	# 4) Armored Vertical End & Side Heatsink Louvers / Photovoltaic Walls
	for z_end in [z0 + 0.20, z1 - 0.20]:
		var out_z := 1.0 if z_end > (z0 + z1) * 0.5 else -1.0
		for c in 4:
			var ex := x0 + 0.55 + (float(c) + 0.5) * px
			var y_bot := B_DECK + 0.52
			var y_top := B_DECK + 2.22
			var ew := px - 0.32
			var a3 := Vector3(ex - ew * 0.5, y_bot, z_end)
			var b3 := Vector3(ex - ew * 0.5, y_top, z_end)
			var c3 := Vector3(ex + ew * 0.5, y_top, z_end)
			var d3 := Vector3(ex + ew * 0.5, y_bot, z_end)
			if out_z > 0.0:
				kit.quad_uv("solar", a3, d3, c3, b3, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			else:
				kit.quad_uv("solar", a3, b3, c3, d3, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
			kit.box("metal_dark", Vector3(0.08, y_top - y_bot, 0.08), Vector3(ex - ew * 0.5, (y_bot + y_top) * 0.5, z_end), Basis.IDENTITY, C_DARK)
			kit.box("metal_dark", Vector3(0.08, y_top - y_bot, 0.08), Vector3(ex + ew * 0.5, (y_bot + y_top) * 0.5, z_end), Basis.IDENTITY, C_DARK)
		kit.box("metal_dark", Vector3(x1 - x0 - 0.2, 0.14, 0.14),
			Vector3(mid_x, B_DECK + 2.26, z_end), Basis.IDENTITY, C_DARK)
		kit.box("lamp", Vector3(1.8, 0.05, 0.05),
			Vector3(mid_x, B_DECK + 2.28, z_end + out_z * 0.06), Basis.IDENTITY, COL_FURNACE)

	for x_side in [x0 + 0.06, x1 - 0.06]:
		var out_x := 1.0 if x_side > mid_x else -1.0
		for c in 4:
			var ez0 := z0 + 0.35 + float(c) * (z1 - z0 - 0.7) / 4.0
			var ez1 := ez0 + (z1 - z0 - 0.7) / 4.0 - 0.08
			var ey0 := B_DECK + 0.54
			var ey1 := B_DECK + 1.66
			var a3 := Vector3(x_side, ey0, ez0)
			var b3 := Vector3(x_side, ey1, ez0)
			var c3 := Vector3(x_side, ey1, ez1)
			var d3 := Vector3(x_side, ey0, ez1)
			if out_x > 0.0:
				kit.quad_uv("solar", a3, b3, c3, d3, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
			else:
				kit.quad_uv("solar", a3, d3, c3, b3, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
			kit.box("metal_dark", Vector3(0.09, ey1 - ey0, 0.09), Vector3(x_side, (ey0 + ey1) * 0.5, ez0), Basis.IDENTITY, C_DARK)

	# Corner structural gantry posts & amber warning beacons
	for sx in [x0 + 0.20, x1 - 0.20]:
		for sz in [z0 + 0.22, z1 - 0.22]:
			kit.box("metal_dark", Vector3(0.14, 2.55, 0.14), Vector3(sx, B_DECK + 1.28, sz), Basis.IDENTITY, C_DARK)
			kit.box("lamp", Vector3(0.16, 0.10, 0.16), Vector3(sx, B_DECK + 2.60, sz), Basis.IDENTITY, COL_FURNACE)


static func _locked_door(kit, ctx: Dictionary) -> void:
	# 门嵌在 B 塔西墙里：门洞 6.0 m 宽 × 3.5 m 高，门后是亮着暖钨丝灯的工业维修走廊。
	var xw := B_TOWER_X0
	var xb := 12.25
	var z0 := 1838.7
	var z1 := 1844.5
	var y0 := B_DECK
	var y1 := B_DECK + 3.35
	_fbox(kit, "interior_floor", xw, xb, y0 + 0.02, y0 + 0.14, z0, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y1 - 0.24, y1, z0, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y0 + 0.14, y1 - 0.24, z0, z0 + 0.14, Color.WHITE)
	_fbox(kit, "interior_wall", xw, xb, y0 + 0.14, y1 - 0.24, z1 - 0.14, z1, Color.WHITE)
	var door_z0 := 1840.72
	var door_z1 := 1842.32
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 0.14, y1 - 0.24, z0, door_z0, Color.WHITE)
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 0.14, y1 - 0.24, door_z1, z1, Color.WHITE)
	_fbox(kit, "interior_wall", xb - 0.16, xb, y0 + 2.48, y1 - 0.24, door_z0, door_z1, Color.WHITE)
	_fbox(kit, "interior_floor", xb, 13.95, y0 + 0.02, y0 + 0.14, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y1 - 0.30, y1, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y0 + 0.14, y1 - 0.30, door_z0 - 0.25, door_z0 - 0.12, Color.WHITE)
	_fbox(kit, "interior_wall", xb, 13.95, y0 + 0.14, y1 - 0.30, door_z1 + 0.12, door_z1 + 0.25, Color.WHITE)
	_fbox(kit, "interior_wall", 13.82, 13.95, y0 + 0.14, y1 - 0.30, door_z0 - 0.25, door_z1 + 0.25, Color.WHITE)
	for zp in [door_z0 - 0.02, door_z1 + 0.02]:
		_fbox(kit, "metal_dark", xb - 0.18, xb + 0.06, y0 + 0.14, y0 + 2.52, zp - 0.06, zp + 0.06, C_DARK)
	_fbox(kit, "metal_dark", xb - 0.18, xb + 0.06, y0 + 2.44, y0 + 2.56, door_z0, door_z1, C_DARK)
	_fbox(kit, "metal_dark", 13.80, 13.86, y0 + 0.14, y0 + 2.48, door_z0 + 0.20, door_z1 - 0.20, C_DARK)
	kit.box("neon", Vector3(0.02, 2.1, 0.035), Vector3(13.79, y0 + 1.32, door_z0 + 0.26), Basis.IDENTITY, COL_STEEL_CYAN)
	kit.box("lamp", Vector3(1.1, 0.05, 0.14), Vector3(13.1, y1 - 0.36, 1841.5), Basis.IDENTITY, COL_STEEL_CYAN)
	_fbox(kit, "rubber", xw, xb, y0 + 0.14, y0 + 0.28, z0 + 0.14, z0 + 0.17, Color(0.8, 0.8, 0.8))
	_fbox(kit, "rubber", xw, xb, y0 + 0.14, y0 + 0.28, z1 - 0.17, z1 - 0.14, Color(0.8, 0.8, 0.8))
	_fbox(kit, "paint_yellow", xw + 0.4, xb - 0.3, y0 + 0.141, y0 + 0.146, z0 + 0.45, z1 - 0.45, C_PAINT_Y)
	for z in [z0 + 0.75, z0 + 2.55, z1 - 0.65]:
		kit.flanged_pipe("copper", "metal_dark", Vector3(xw + 0.1, y1 - 0.32, z), Vector3(xb - 0.25, y1 - 0.32, z), 0.065, 1.4, 8, Color.WHITE, C_DARK)
	for z in [z0 + 1.0, z0 + 2.75, z1 - 0.85]:
		kit.box("lamp", Vector3(3.6, 0.06, 0.18), Vector3((xw + xb) * 0.5, y1 - 0.30, z),
			Basis.IDENTITY, COL_TUNGSTEN)
		kit.box("metal_dark", Vector3(3.9, 0.10, 0.28), Vector3((xw + xb) * 0.5, y1 - 0.23, z),
			Basis.IDENTITY, C_DARK)
	_fbox(kit, "metal_dark", xb - 1.15, xb - 0.28, y0 + 0.14, y0 + 1.05, z1 - 0.95, z1 - 0.32, C_DARK)
	_fbox(kit, "paint_yellow", xb - 1.15, xb - 0.28, y0 + 1.05, y0 + 1.11, z1 - 0.95, z1 - 0.32, C_PAINT_Y)

	# Heavy armored blast-door frame embedded in B-Tower west wall
	var dz0 := z0 + 0.2
	var dz1 := z1 - 0.2
	var dy1 := y0 + 2.70
	_fbox(kit, "metal_dark", xw - 0.08, xw + 0.16, y0, y0 + 0.24, dz0 - 0.18, dz1 + 0.18, C_DARK)
	_fbox(kit, "metal_dark", xw - 0.10, xw + 0.18, dy1 + 0.12, dy1 + 0.44, dz0 - 0.18, dz1 + 0.18, C_DARK)
	for zp in [dz0, dz0 + 2.1, dz1 - 2.1, dz1]:
		_fbox(kit, "steel_dark", xw - 0.10, xw + 0.16, y0 + 0.18, dy1 + 0.18, zp - 0.12, zp + 0.12, C_METAL)
	_fbox(kit, "steel", xw - 0.32, xw + 0.16, dy1 + 0.38, dy1 + 0.52, z0 - 0.18, z1 + 0.18, C_METAL)
	var gx0 := xw - 0.03
	var gx1 := xw + 0.02
	_fbox(kit, "glass_warm", gx0, gx1, y0 + 0.30, dy1 - 0.04, dz0 + 2.16, dz1 - 2.08, Color.WHITE)
	_fbox(kit, "metal_dark", gx0 - 0.03, gx1 + 0.03, y0 + 0.26, y0 + 0.38, dz0 + 2.10, dz1 - 2.02, C_DARK)
	_fbox(kit, "metal_dark", gx0 - 0.03, gx1 + 0.03, dy1 - 0.12, dy1 - 0.02, dz0 + 2.10, dz1 - 2.02, C_DARK)
	_fbox(kit, "steel", gx0 - 0.04, gx1 + 0.03, y0 + 1.16, y0 + 1.28, dz0 + 2.10, dz1 - 2.02, C_METAL)
	kit.box("neon", Vector3(0.015, 2.15, 0.04), Vector3(xw - 0.048, y0 + 1.42, dz0 + 2.14), Basis.IDENTITY, COL_FURNACE)
	for span in [[dz0 + 0.12, dz0 + 2.06], [dz1 - 2.02, dz1 - 0.12]]:
		_fbox(kit, "glass_warm", gx0, gx1, y0 + 0.30, dy1 - 0.06, span[0], span[1], Color.WHITE)
		_fbox(kit, "metal_dark", gx0 - 0.03, gx1 + 0.03, y0 + 0.24, y0 + 0.36, span[0] - 0.03, span[1] + 0.03, C_DARK)
		_fbox(kit, "metal_dark", gx0 - 0.03, gx1 + 0.03, dy1 - 0.12, dy1 - 0.02, span[0] - 0.03, span[1] + 0.03, C_DARK)
	# Heavy security lock keypad + crimson LOCKED indicator
	_fbox(kit, "metal_dark", xw - 0.16, xw - 0.04, y0 + 1.18, y0 + 1.56, dz1 - 2.54, dz1 - 2.26, C_DARK)
	kit.box("neon", Vector3(0.03, 0.11, 0.11), Vector3(xw - 0.18, y0 + 1.36, dz1 - 2.38), Basis.IDENTITY, COL_CRIMSON)
	_fbox(kit, "paint_red", xw - 0.11, xw - 0.06, y0 + 1.62, y0 + 2.00, dz0 + 4.62, dz0 + 5.02, C_PAINT_W)
	_fbox(kit, "paint_white", xw - 0.12, xw - 0.06, y0 + 1.78, y0 + 1.85, dz0 + 4.68, dz0 + 4.96, C_PAINT_W)
	# Heavy riveted steel rain canopy above door (above y1 - 0.38 = 77.97 m)
	_fbox(kit, "metal_dark", xw - 1.25, xw + 0.20, y1 - 0.32, y1 - 0.10, z0 - 0.28, z1 + 0.28, C_DARK)
	_fbox(kit, "steel", xw - 1.30, xw + 0.14, y1 - 0.38, y1 - 0.32, z0 - 0.32, z1 + 0.32, C_METAL)
	for z in [z0 - 0.05, z1 + 0.05]:
		kit.tube("steel_dark", Vector3(xw - 1.15, y1 - 0.12, z), Vector3(xw - 0.08, y1 + 0.65, z), 0.045, 6, C_METAL)
	kit.box("lamp", Vector3(0.70, 0.06, 2.8), Vector3(xw - 0.58, y1 - 0.40, (z0 + z1) * 0.5), Basis.IDENTITY, COL_TUNGSTEN)
	# Collision: keep the locked glass plane solid (100% unchanged).
	_solid(ctx, xw - 0.08, xw + 0.10, y0, y1, dz0 - 0.12, dz1 + 0.12, false)


static func _c_roof_detail(kit, ctx: Dictionary) -> void:
	# ==== MANDATORY GUIDANCE (3): C楼东侧“从这里往下跳”立牌、亮黄色斜向下涂鸦箭头与中轴3个地面引导箭头 ====
	# Heavy riveted steel frame & rear raker braces behind x = 18.22 (0% front occlusion!)
	_fbox(kit, "steel_dark", 17.85, 18.18, C_TOP, C_TOP + 6.15, 1971.55, 1971.92, C_METAL)
	_fbox(kit, "steel_dark", 17.85, 18.18, C_TOP, C_TOP + 6.15, 1980.08, 1980.45, C_METAL)
	for rz_brace in [1971.75, 1976.0, 1980.25]:
		kit.i_beam("metal_dark", Vector3(18.35, C_TOP + 5.8, rz_brace),
			Vector3(19.55, C_TOP + 0.2, rz_brace), 0.22, 0.15, 0.04, C_DARK)
	kit.i_beam("steel_dark", Vector3(18.02, C_TOP + 6.22, 1971.4),
		Vector3(18.02, C_TOP + 6.22, 1980.6), 0.24, 0.18, 0.045, C_METAL)
	# Overhead gooseneck floodlight hoods (at y = C_TOP + 6.38, high above the 6.1m sign top!)
	for fz in [1973.5, 1976.0, 1978.5]:
		kit.tube("steel_dark", Vector3(18.05, C_TOP + 6.25, fz), Vector3(17.35, C_TOP + 6.38, fz), 0.04, 6, C_METAL)
		kit.box("metal_dark", Vector3(0.32, 0.12, 0.44), Vector3(17.32, C_TOP + 6.36, fz), Basis.IDENTITY, C_DARK)
		kit.box("lamp", Vector3(0.24, 0.06, 0.34), Vector3(17.34, C_TOP + 6.278, fz), Basis.IDENTITY,
			Color(1.0, 0.84, 0.52, 0.95))

	# Dark armored backing + vivid amber border + bright yellow diagonal graffiti arrow!
	_fbox(kit, "metal_dark", 18.22, 18.48, C_TOP + 1.65, C_TOP + 6.12, 1972.15, 1979.85, C_DARK)
	_fbox(kit, "concrete_dark", 18.17, 18.23, C_TOP + 1.87, C_TOP + 5.95, 1972.35, 1979.65, Color(0.12, 0.13, 0.16))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.85, C_TOP + 1.98, 1972.3, 1979.7, Color(1.0, 0.76, 0.12, 0.96))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 5.82, C_TOP + 5.95, 1972.3, 1979.7, Color(1.0, 0.76, 0.12, 0.96))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.98, C_TOP + 5.82, 1972.3, 1972.44, Color(1.0, 0.56, 0.12, 0.90))
	_fbox(kit, "lamp", 18.14, 18.18, C_TOP + 1.98, C_TOP + 5.82, 1979.56, 1979.7, Color(1.0, 0.56, 0.12, 0.90))
	var arr_col := Color(1.0, 0.82, 0.10, 1.0)
	kit.box_rot("lamp", Vector3(0.06, 0.38, 3.85), Vector3(18.13, C_TOP + 3.05, 1976.3),
		Vector3(0.42, 0.0, 0.0), arr_col)
	kit.box_rot("lamp", Vector3(0.06, 0.36, 1.58), Vector3(18.105, C_TOP + 2.82, 1977.85),
		Vector3(1.12, 0.0, 0.0), arr_col)
	kit.box_rot("lamp", Vector3(0.06, 0.36, 1.58), Vector3(18.08, C_TOP + 2.30, 1977.35),
		Vector3(-0.28, 0.0, 0.0), arr_col)
	_fbox(kit, "metal_dark", 18.0, 18.32, C_TOP + 1.56, C_TOP + 1.86, 1972.0, 1980.0, C_DARK)

	# 3 Ground yellow chevrons along C roof central axis guiding straight to the river jump-off edge!
	for ci in 3:
		var cz := 1982.2 + float(ci) * 1.95
		_paint_chevron(kit, Vector3(0.0, C_TOP, cz), 3.2 + float(ci) * 0.3, 1.2, Color(1.0, 0.80, 0.12, 1.0), false)

	# V4 Heavy 3-Barrel Flanged Industrial Ventilation Manifold + Twin Perimeter Exhaust Stacks (west side!)
	for i in 3:
		var dx := -17.7 + float(i) * 1.18
		kit.flanged_pipe("metal_dark" if i == 1 else "steel_dark", "steel",
			Vector3(dx, C_TOP + 0.72, 1961.5), Vector3(dx, C_TOP + 0.72, 1985.8),
			0.44, 3.8, 12, C_DARK if i == 1 else C_METAL, C_METAL)
		for z in [1963.5, 1970.5, 1977.5, 1984.5]:
			_fbox(kit, "metal_dark", dx - 0.52, dx + 0.52, C_TOP, C_TOP + 0.42, z - 0.14, z + 0.14, C_DARK)
	# Twin heavy industrial exhaust smokestacks on the NW/SW perimeter (x = -17.4, well outside path!)
	for sz_st: float in [1953.0, 1985.2]:
		var sp := Vector3(-17.4, C_TOP, sz_st)
		kit.tapered_box("concrete_dark", sp, Vector2(2.2, 2.2), Vector2(1.7, 1.7), 1.4, Vector2.ZERO, 0.0, C_CONC)
		kit.cyl("metal_dark", 0.72, 0.56, 6.8, sp + Vector3(0, 4.8, 0), Basis.IDENTITY, 14, C_DARK)
		for hy: float in [2.8, 5.0, 7.2]:
			kit.cyl("steel", 0.74 - (hy - 1.4) * 0.02, 0.74 - (hy - 1.4) * 0.02, 0.14,
				sp + Vector3(0, hy, 0), Basis.IDENTITY, 14, C_METAL)
		kit.cyl("furnace", 0.46, 0.46, 0.18, sp + Vector3(0, 8.15, 0), Basis.IDENTITY, 12, COL_FURNACE)
		kit.cyl("neon", 0.60, 0.60, 0.08, sp + Vector3(0, 7.85, 0), Basis.IDENTITY, 14, COL_CRIMSON)
		kit.steam_plume("steam_warm", sp + Vector3(0, 8.22, 0), 3.6, 6.4, fmod(sz_st * 0.1, 1.0))

	# AC condensers, vent stacks, reels & crates (100% exact collision preserved).
	_ac_unit(kit, ctx, Vector3(-13.2, C_TOP, 1962.0), 0.0)
	_ac_unit(kit, ctx, Vector3(-13.2, C_TOP, 1967.4), 0.0)
	_ac_unit(kit, ctx, Vector3(15.4, C_TOP, 1962.0), PI)
	_ac_unit(kit, ctx, Vector3(15.4, C_TOP, 1967.4), PI)
	_ac_unit(kit, ctx, Vector3(-11.8, C_TOP, 1985.2), 0.0)
	for p in [Vector3(-6.8, C_TOP, 1951.6), Vector3(6.8, C_TOP, 1951.6),
			Vector3(-6.8, C_TOP, 1984.6), Vector3(6.8, C_TOP, 1984.6)]:
		_vent_stack(kit, ctx, p, 1.6, 0.30)
	_cable_reel(kit, ctx, Vector3(12.2, C_TOP, 1957.0), 0.8, 0.9)
	_crate_stack(kit, ctx, Vector3(-7.8, C_TOP, 1984.0))

	# Cable trays & flanged pipes along both side parapets.
	for sx in [-1.0, 1.0]:
		kit.box("metal_dark", Vector3(0.38, 0.12, 32.0), Vector3(sx * 19.0, C_TOP + 0.55, 1968.0),
			Basis.IDENTITY, C_DARK)
		for z in range(1952, 1985, 3):
			kit.box("steel_dark", Vector3(0.45, 0.06, 0.10), Vector3(sx * 19.0, C_TOP + 0.63, float(z)),
				Basis.IDENTITY, C_METAL)

	# River-parapet industrial beacon stanchions flanking the 12m jump mouth (x = ±6.4..±17.0).
	for x in [-17.0, -11.0, -6.35, 6.35, 11.0, 17.0]:
		var post_h := 1.85 if absf(x) < 7.0 else 1.40
		kit.flanged_pipe("metal_dark", "steel",
			Vector3(x, C_TOP + 0.42, C_Z1 - 0.26), Vector3(x, C_TOP + post_h, C_Z1 - 0.26), 0.065, 0.65, 8, C_DARK, C_METAL)
		kit.box("lamp", Vector3(0.22, 0.12, 0.22), Vector3(x, C_TOP + post_h + 0.06, C_Z1 - 0.26), Basis.IDENTITY,
			COL_FURNACE if absf(x) < 7.0 else COL_TUNGSTEN)

	# Helipad H subtle marker bars + drains.
	for sx in [-1.0, 1.0]:
		kit.box("neon", Vector3(0.08, 0.02, 5.0), Vector3(10.0 + sx * 1.2, C_TOP + 0.022, 1971.0),
			Basis.IDENTITY, Color(1.0, 0.65, 0.25, 0.35))
	kit.box("neon", Vector3(2.32, 0.02, 0.08), Vector3(10.0, C_TOP + 0.022, 1971.0), Basis.IDENTITY,
		Color(1.0, 0.65, 0.25, 0.35))
	_fbox(kit, "metal_dark", 4.2, 5.6, C_TOP + 0.01, C_TOP + 0.18, 1986.2, 1987.1, C_DARK)
	_fbox(kit, "paint_yellow", 3.9, 5.9, C_TOP + 0.005, C_TOP + 0.012, 1985.9, 1987.3, C_PAINT_Y)
	for p in [Vector2(-18.2, 1953.0), Vector2(18.2, 1984.0), Vector2(-18.2, 1984.0)]:
		kit.box("metal_dark", Vector3(0.55, 0.04, 0.75), Vector3(p.x, C_TOP + 0.03, p.y), Basis.IDENTITY, C_DARK)
		for i in 5:
			kit.box("steel_dark", Vector3(0.42, 0.02, 0.035), Vector3(p.x, C_TOP + 0.05, p.y - 0.30 + float(i) * 0.15),
				Basis.IDENTITY, C_METAL)


static func _a_roof_detail(kit, ctx: Dictionary) -> void:
	# V4 Overhead Flanged Geothermal Steam Pipe Gantry along rear edge (z = 1781.8, y = 83.2)
	for i in 2:
		var y := A_ROOF + 3.15 + float(i) * 0.42
		kit.flanged_pipe("metal_dark" if i == 0 else "steel_dark", "steel",
			Vector3(-18.6, y, 1781.8), Vector3(18.6, y, 1781.8),
			0.18 if i == 0 else 0.12, 4.5, 10, C_DARK if i == 0 else C_METAL, C_METAL)
	for px in [-17.2, -8.2, 8.2, 17.2]:
		kit.i_beam("steel_dark", Vector3(px, A_ROOF, 1781.8), Vector3(px, A_ROOF + 3.75, 1781.8), 0.22, 0.15, 0.04, C_METAL)
	kit.steam_plume("steam_warm", Vector3(-8.2, A_ROOF + 3.65, 1781.8), 2.8, 4.6, 0.2)

	# Heavy cable raceway along south edge flanking the jump gap (leaving x in [-5.2..5.2] 100% flush!)
	for seg_x in [[-18.2, -5.6], [5.6, 18.2]]:
		var sx0: float = seg_x[0]
		var sx1: float = seg_x[1]
		kit.box("metal_dark", Vector3(sx1 - sx0, 0.14, 0.42),
			Vector3((sx0 + sx1) * 0.5, A_ROOF + 0.26, 1818.8), Basis.IDENTITY, C_DARK)
		for x_p in [sx0 + 1.0, (sx0 + sx1) * 0.5, sx1 - 1.0]:
			kit.box("steel_dark", Vector3(0.12, 0.30, 0.48), Vector3(x_p, A_ROOF + 0.15, 1818.8), Basis.IDENTITY, C_METAL)

	# Second condenser group + mushroom pressure vents (100% exact collision preserved).
	_hvac(kit, ctx, Vector3(11.0, A_ROOF, 1800.5), 1, 0.6)
	for p in [Vector3(-5.8, A_ROOF, 1817.0), Vector3(5.8, A_ROOF, 1817.0), Vector3(-5.8, A_ROOF, 1796.0),
			Vector3(5.8, A_ROOF, 1796.0)]:
		kit.flanged_pipe("metal_dark", "steel", p, p + Vector3(0, 1.08, 0), 0.18, 0.5, 10, C_DARK, C_METAL)
		kit.cyl("steel_dark", 0.36, 0.28, 0.18, p + Vector3(0, 1.15, 0), Basis.IDENTITY, 14, C_METAL)

	# Spare equipment / crates / reel / cabinet (100% exact collision preserved!).
	_crate_stack(kit, ctx, Vector3(-6.8, A_ROOF, 1789.0))
	_cable_reel(kit, ctx, Vector3(7.6, A_ROOF, 1793.0), 0.7, 0.8)
	_cabinet(kit, ctx, Vector3(8.8, A_ROOF, 1807.0), Vector3(1.3, 1.8, 0.8), 0.0)

	# Roof industrial warning billboard behind-left.
	_billboard(kit, Vector3(-16.0, A_ROOF, 1781.0), Vector2(7.0, 3.4), 1.0, COL_FURNACE, COL_CRIMSON)

	# Safety rail around the roof hatch.
	for x in [6.0, 8.2]:
		kit.tube("steel_dark", Vector3(x, A_ROOF, 1791.8), Vector3(x, A_ROOF + 0.9, 1791.8), 0.035, 6, C_METAL)
		kit.tube("steel_dark", Vector3(x, A_ROOF, 1794.8), Vector3(x, A_ROOF + 0.9, 1794.8), 0.035, 6, C_METAL)
	for z in [1791.8, 1794.8]:
		kit.tube("steel_dark", Vector3(6.0, A_ROOF + 0.9, z), Vector3(8.2, A_ROOF + 0.9, z), 0.035, 6, C_METAL)

	# ==== MANDATORY "A" GLYPH ON SPAWN PAD (z = 1791.5..1792.0) ====
	kit.box("neon", Vector3(0.09, 0.02, 1.45), Vector3(-0.6, A_ROOF + 0.022, 1792.0), Basis.IDENTITY,
		Color(0.38, 0.85, 1.0, 0.72))
	kit.box("neon", Vector3(0.09, 0.02, 1.45), Vector3(0.6, A_ROOF + 0.022, 1792.0), Basis.IDENTITY,
		Color(0.38, 0.85, 1.0, 0.72))
	kit.box("neon", Vector3(1.11, 0.02, 0.09), Vector3(0.0, A_ROOF + 0.022, 1791.5), Basis.IDENTITY,
		Color(0.38, 0.85, 1.0, 0.72))
	# A start-pad arrow, flat on the deck and pointing +Z at Building B.
	var pad_y := A_ROOF + 0.018
	kit.box("neon", Vector3(0.10, 0.016, 1.7), Vector3(0.0, pad_y, 1792.65), Basis.IDENTITY,
		Color(0.3, 0.8, 1.0, 0.5))
	for sx in [-1.0, 1.0]:
		kit.box_rot("neon", Vector3(0.9, 0.016, 0.10), Vector3(sx * 0.31, pad_y, 1793.15),
			Vector3(0.0, sx * 0.62, 0.0), Color(0.3, 0.8, 1.0, 0.5))


static func _balcony(kit, x: float, y: float, z_face: float, has_ac: bool) -> void:
	var w := 3.4
	var d := 1.35
	_fbox(kit, "concrete_dark", x - w * 0.5, x + w * 0.5, y, y + 0.24, z_face - 0.05, z_face + d, C_CONC_WARM)
	_fbox(kit, "metal_dark", x - w * 0.5, x + w * 0.5, y + 0.24, y + 1.05, z_face + d - 0.08, z_face + d, C_DARK)
	_fbox(kit, "steel", x - w * 0.5 + 0.04, x + w * 0.5 - 0.04, y + 1.02, y + 1.09, z_face + d - 0.10, z_face + d + 0.02, C_METAL)
	_fbox(kit, "glass_warm", x - 0.75, x + 0.75, y + 0.24, y + 2.2, z_face - 0.08, z_face - 0.04, Color.WHITE)
	_fbox(kit, "metal_dark", x - 0.85, x + 0.85, y + 0.24, y + 2.28, z_face - 0.10, z_face - 0.06, C_DARK)
	if has_ac:
		_fbox(kit, "metal_dark", x + w * 0.5 - 0.95, x + w * 0.5 - 0.18, y + 0.26, y + 0.85, z_face + d - 0.45, z_face + d - 0.10, C_DARK)


static func _helipad(kit, _ctx: Dictionary, center: Vector3, radius: float) -> void:
	kit.ring("paint_white", radius - 0.22, radius, Vector3(center.x, center.y + 0.012, center.z), 48, C_PAINT_W)
	kit.ring("paint_yellow", radius - 2.2, radius - 2.02, Vector3(center.x, center.y + 0.012, center.z), 48, C_PAINT_Y)
	_fbox(kit, "paint_white", center.x - 1.45, center.x - 0.95, center.y + 0.012, center.y + 0.018,
		center.z - 2.6, center.z + 2.6, C_PAINT_W)
	_fbox(kit, "paint_white", center.x + 0.95, center.x + 1.45, center.y + 0.012, center.y + 0.018,
		center.z - 2.6, center.z + 2.6, C_PAINT_W)
	_fbox(kit, "paint_white", center.x - 0.95, center.x + 0.95, center.y + 0.012, center.y + 0.018,
		center.z - 0.32, center.z + 0.32, C_PAINT_W)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("lamp", Vector3(0.16, 0.08, 0.16),
				Vector3(center.x + sx * radius * 0.72, center.y + 0.05, center.z + sz * radius * 0.72),
				Basis.IDENTITY, COL_FURNACE)


static func _aviation_light(kit, p: Vector3) -> void:
	kit.cyl("metal_dark", 0.17, 0.14, 0.18, p + Vector3(0, 0.09, 0), Basis.IDENTITY, 10, C_DARK)
	kit.cyl("neon", 0.11, 0.11, 0.16, p + Vector3(0, 0.24, 0), Basis.IDENTITY, 10, COL_CRIMSON)


static func _louver_band(kit, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, front: bool) -> void:
	var z := z1 if front else z0
	var count := maxi(3, int((y1 - y0) / 0.22))
	for i in count:
		var y := y0 + float(i) * (y1 - y0) / float(count)
		kit.box("metal_dark", Vector3(x1 - x0, 0.10, 0.14), Vector3((x0 + x1) * 0.5, y, z + (0.10 if front else -0.10)),
			Basis.IDENTITY, C_DARK)


static func _louver_panel(kit, center: Vector3, size: Vector2, out_n: Vector3, neon_col: Color) -> void:
	var w := size.x
	var h := size.y
	var n := out_n.normalized()
	var waxis := Vector3.UP.cross(n).normalized()
	if waxis.length_squared() < 0.01:
		waxis = Vector3.RIGHT
	var basis := Basis(waxis, Vector3.UP, n)
	kit.box("metal_dark", Vector3(w, h, 0.14), center, basis, C_DARK)
	for i in 5:
		var y := -h * 0.5 + 0.12 + float(i) * (h - 0.2) / 4.0
		kit.box("steel_dark", Vector3(w - 0.14, 0.055, 0.06), center + Vector3.UP * y + n * 0.08, basis, C_METAL)
	kit.box("neon", Vector3(0.10, 0.06, 0.03),
		center + waxis * (w * 0.5 - 0.18) + Vector3.UP * (h * 0.5 - 0.18) + n * 0.08,
		basis, neon_col)


# ------------------------------------------------------------------ V4 Industrial Signage & Guidance Paint
static func _billboard(kit, base: Vector3, size: Vector2, facing: float,
		neon_a: Color, neon_b: Color) -> void:
	var w := size.x
	var h := size.y
	var z := base.z + facing * 0.6
	for sx in [-1.0, 1.0]:
		kit.i_beam("steel_dark",
			Vector3(base.x + sx * (w * 0.5 - 0.5), base.y, base.z),
			Vector3(base.x + sx * (w * 0.5 - 0.5), base.y + h + 2.8, base.z),
			0.28, 0.20, 0.05, C_METAL)
	kit.box("metal_dark", Vector3(w, h, 0.34), Vector3(base.x, base.y + h * 0.5 + 2.4, base.z), Basis.IDENTITY, C_DARK)
	kit.box("sign", Vector3(w - 0.36, h - 0.36, 0.06), Vector3(base.x, base.y + h * 0.5 + 2.4, z * 0.0 + base.z + facing * 0.18),
		Basis.IDENTITY, Color(0.06, 0.03, 0.03))
	for i in 5:
		var bx := base.x - w * 0.5 + 0.9 + float(i) * (w - 1.8) / 4.0
		kit.box("neon", Vector3(0.12, h - 1.1, 0.05), Vector3(bx, base.y + h * 0.5 + 2.4, base.z + facing * 0.22),
			Basis.IDENTITY, neon_a if i % 2 == 0 else neon_b)
	kit.box("paint_yellow", Vector3(w - 0.2, 0.18, 0.04), Vector3(base.x, base.y + 2.52, base.z + facing * 0.19), Basis.IDENTITY, C_PAINT_Y)
	kit.box("neon", Vector3(w, 0.06, 0.06), Vector3(base.x, base.y + h + 2.44, base.z + facing * 0.22), Basis.IDENTITY, neon_b)


static func _wall_sign(kit, center: Vector3, size: Vector2, out_n: Vector3, neon_a: Color, neon_b: Color,
		_dummy := 1.0, _face_tint := Color(0.05, 0.03, 0.03)) -> void:
	var w := size.x
	var h := size.y
	var n := out_n.normalized()
	var waxis := Vector3.UP.cross(n).normalized()
	if waxis.length_squared() < 0.01:
		waxis = Vector3.RIGHT
	var basis := Basis(waxis, Vector3.UP, n)
	var c := center + n * 0.04
	# Heavy riveted iron backing frame
	kit.box("metal_dark", Vector3(w, h, 0.22), c, basis, C_DARK)
	kit.box("steel_dark", Vector3(w + 0.18, 0.14, 0.28), c + Vector3.UP * (h * 0.5), basis, C_METAL)
	kit.box("steel_dark", Vector3(w + 0.18, 0.14, 0.28), c - Vector3.UP * (h * 0.5), basis, C_METAL)
	var f := c + n * 0.12
	kit.box("sign", Vector3(w - 0.40, h - 0.40, 0.05), f, basis, Color(0.055, 0.030, 0.028))
	kit.box("paint_yellow", Vector3(w - 0.30, maxf(0.12, h * 0.08), 0.04),
		f - Vector3.UP * (h * 0.5 - maxf(0.24, h * 0.10)) + n * 0.03, basis, C_PAINT_Y)
	var bt := 0.08
	for sy: float in [-1.0, 1.0]:
		kit.box("neon", Vector3(w - 0.24, bt, 0.05), f + Vector3.UP * (sy * (h * 0.5 - 0.12)) + n * 0.04, basis, neon_b)
	for i in 4:
		var px := -w * 0.30 + float(i) * w * 0.20
		var bw := maxf(0.16, w * 0.045)
		kit.box("neon", Vector3(bw, h * 0.44, 0.05), f + waxis * px + Vector3.UP * (-h * 0.04) + n * 0.055,
			basis, neon_a if i % 2 == 0 else neon_b)
	kit.box("neon", Vector3(w * 0.52, maxf(0.10, h * 0.05), 0.05),
		f + Vector3.UP * (h * 0.30) + n * 0.055, basis, neon_a)


static func _blade_sign(kit, center: Vector3, size: Vector2, _facing: float, neon_a: Color, neon_b: Color) -> void:
	var w := size.x
	var h := size.y
	kit.box("steel_dark", Vector3(0.26, h, 0.26), center, Basis.IDENTITY, C_METAL)
	kit.box("metal_dark", Vector3(w, h, 0.28), center + Vector3(w * 0.5, 0, 0), Basis.IDENTITY, C_DARK)
	for sz: float in [-1.0, 1.0]:
		var z := center.z + sz * 0.16
		kit.box("sign", Vector3(w - 0.3, h - 0.4, 0.03), Vector3(center.x + w * 0.5, center.y, z),
			Basis.IDENTITY, Color(0.05, 0.03, 0.03))
		for i in 7:
			kit.box("neon", Vector3(w - 0.7, 0.11, 0.04),
				Vector3(center.x + w * 0.5, center.y - h * 0.4 + float(i) * h * 0.13, z + sz * 0.03),
				Basis.IDENTITY, neon_a if i % 2 == 0 else neon_b)


static func _paint_chevron(kit, center: Vector3, half_w: float, depth: float, col: Color, forward := true) -> void:
	var mat := "paint_yellow" if col.r > 0.8 and col.g > 0.5 else "paint_white"
	var y := center.y + 0.015
	var angle := 0.65
	var arm_len := half_w * 0.68
	var tip_z := center.z + depth * 0.35
	for sx: float in [-1.0, 1.0]:
		var px := center.x + sx * (arm_len * 0.5 * cos(angle))
		var pz := tip_z - arm_len * 0.5 * sin(angle)
		kit.box_rot(mat, Vector3(arm_len, 0.008, 0.34), Vector3(px, y, pz),
			Vector3(0.0, sx * angle, 0.0), col)
	if forward:
		kit.box(mat, Vector3(0.26, 0.008, depth * 1.12),
			Vector3(center.x, y, tip_z - depth * 0.65), Basis.IDENTITY, col)


static func _build_c_jump_graffiti(root: Node3D, origin: Vector3) -> void:
	var lbl := Label3D.new()
	lbl.name = "CJumpGraffiti"
	lbl.text = "从这里往下跳"
	lbl.font_size = 132
	lbl.outline_size = 26
	lbl.pixel_size = 0.0085 * U
	lbl.modulate = Color(1.0, 0.86, 0.14, 1.0)
	lbl.outline_modulate = Color(0.05, 0.03, 0.02, 0.98)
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
	var center := p + Vector3.UP * 0.012
	var x := Vector3.RIGHT.rotated(Vector3.UP, rot) * size.x * 0.5
	var z := Vector3.BACK.rotated(Vector3.UP, rot) * size.y * 0.5
	kit.quad("puddle", center - x - z, center - x + z, center + x + z, center + x - z)


static func _streaks(kit, _zone: String, x: float, z: float, _h: float, y0: float, y1: float) -> void:
	for i in 5:
		var dx := -0.9 + float(i) * 0.45
		kit.box("rubber", Vector3(0.07, y1 - y0, 0.02), Vector3(x + dx, (y0 + y1) * 0.5, z + 0.03),
			Basis.IDENTITY, Color(0.5, 0.55, 0.6))


static func _cable(kit, a: Vector3, b: Vector3, r: float, segments: int) -> void:
	var prev := a
	for i in range(1, segments + 1):
		var t := float(i) / float(segments)
		var p := a.lerp(b, t)
		p.y -= sin(PI * t) * 0.42
		kit.tube("steel_dark", prev, p, r, 5, C_METAL)
		prev = p


# ------------------------------------------------------------------ collision meta (100% unchanged)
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


static func _platform_box_strict(ctx: Dictionary, x0: float, x1: float, z0: float, z1: float, top: float) -> void:
	var o: Vector3 = ctx.origin
	ctx.platforms.append({
		"c": Vector3((x0 + x1) * 0.5, top, (z0 + z1) * 0.5) * U + o * U,
		"hx": (x1 - x0) * 0.5 * U, "hz": (z1 - z0) * 0.5 * U, "h": (top + o.y) * U,
		"strict": true,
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


# ------------------------------------------------------------------ V4 Physically-Calibrated Lights
static func _lights(root: Node3D, ctx: Dictionary) -> void:
	var o: Vector3 = ctx.origin

	# ---- ZONE A: Roof Entry & Parkour Spawn ----
	# Cold steel moonlight fill + warm tungsten & furnace highlights across wet concrete, pipes & arrows
	_omni(root, Vector3(0.0, 86.0, 1797.0) + o, Color(0.68, 0.80, 0.98), 7.5, 32.0)
	_omni(root, Vector3(-11.5, 83.2, 1791.2) + o, Color(1.0, 0.62, 0.26), 6.2, 18.0) # machine room blast door
	_omni(root, Vector3(11.5, 83.0, 1796.0) + o, Color(0.84, 0.72, 0.56), 5.4, 20.0) # east machinery fill
	_omni(root, Vector3(-11.5, 83.5, 1811.0) + o, Color(1.0, 0.54, 0.20), 4.8, 17.0) # pressurized tank
	_omni(root, Vector3(0.0, 82.8, 1816.5) + o, Color(0.92, 0.74, 0.52), 7.6, 20.0)   # A jump chevron & edge highlight
	_spot(root, Vector3(0.0, 87.5, 1788.0) + o, Vector3(0.0, 80.0, 1796.5) + o,
		Color(0.92, 0.94, 1.0), 11.0, 24.0, 48.0, true) # Hero spotlight over Spawn Ring & 3 Yellow Arrows

	# ---- ZONE B: Parking Deck, Locked Door, S-Channel & 320m Industrial Tower ----
	# South face & Podium furnace glow (seen across the A -> B jump)
	_omni(root, Vector3(8.0, 81.0, 1833.5) + o, Color(1.0, 0.55, 0.20), 11.5, 24.0)
	# Landing mouth & Locked Maintenance Door corridor depth
	_spot(root, Vector3(-2.5, B_DECK + 6.5, 1837.5) + o, Vector3(1.5, B_DECK, 1843.0) + o,
		Color(1.0, 0.68, 0.36), 12.5, 22.0, 52.0, true)
	_omni(root, Vector3(9.8, B_DECK + 2.0, 1841.5) + o, Color(1.0, 0.66, 0.32), 5.2, 10.5)

	# S-channel overhead warm/cool rhythm (merged from 8+3 overlapping omnis to 4 spaced + exit)
	for i in 4:
		var z := 1848.0 + float(i) * 18.0
		var col := Color(0.76, 0.88, 1.0) if i % 2 == 0 else Color(1.0, 0.64, 0.30)
		_omni(root, Vector3(1.2, B_DECK + 4.15, z) + o, col, 8.2, 17.0)
	_omni(root, Vector3(0.0, B_DECK + 3.8, 1911.0) + o, Color(1.0, 0.58, 0.22), 8.2, 16.0)
	# Grazing cool-steel & warm-steam lights washing up B-Tower's west exoskeleton & pipes
	_omni(root, Vector3(5.5, 92.0, 1862.0) + o, Color(0.64, 0.80, 1.0), 11.0, 24.0)
	_omni(root, Vector3(5.5, 96.0, 1894.0) + o, Color(1.0, 0.56, 0.22), 10.0, 24.0)

	# ---- SKYBRIDGE ----
	_omni(root, Vector3(0.0, BR_TOP + 3.2, BR_CZ - 1.5) + o, Color(1.0, 0.66, 0.32), 8.5, 15.0)
	_omni(root, Vector3(0.0, BR_TOP + 3.2, BR_CZ + 1.8) + o, Color(0.66, 0.84, 1.0), 7.5, 15.0)

	# ---- ZONE C: Rooftop Equipment, "从这里往下跳" Sign & River Jump Mouth ----
	_omni(root, Vector3(0.0, C_TOP + 6.5, 1960.0) + o, Color(0.70, 0.82, 1.0), 11.0, 30.0)
	_omni(root, Vector3(-13.5, C_TOP + 3.6, 1974.0) + o, Color(1.0, 0.56, 0.22), 6.5, 18.0)
	_omni(root, Vector3(10.0, C_TOP + 3.8, 1969.0) + o, Color(0.66, 0.82, 1.0), 6.0, 18.0)
	# Dedicated floodlight & fill right on the East-Edge "从这里往下跳" Graffiti Sign & Yellow Arrow!
	_spot(root, Vector3(12.2, C_TOP + 6.8, 1975.8) + o, Vector3(18.15, C_TOP + 3.8, 1976.0) + o,
		Color(1.0, 0.86, 0.58), 11.5, 18.0, 52.0, false)
	_omni(root, Vector3(16.2, C_TOP + 4.2, 1976.0) + o, Color(1.0, 0.76, 0.38), 6.8, 14.0)
	# Dedicated spotlight & warm beacon wash over C-Roof's 3 Central Ground Jump Chevrons (z = 1982..1986)!
	_spot(root, Vector3(0.0, C_TOP + 7.2, 1978.0) + o, Vector3(0.0, C_TOP, 1984.8) + o,
		Color(1.0, 0.82, 0.52), 12.0, 22.0, 50.0, true)
	_omni(root, Vector3(0.0, C_TOP + 2.8, 1985.0) + o, Color(1.0, 0.62, 0.24), 6.5, 16.0)


static func _omni(root: Node3D, pos_m: Vector3, color: Color, energy: float, range_m: float,
		attenuation := 1.15) -> OmniLight3D:
	if energy < 0.8:
		return null
	var l := OmniLight3D.new()
	l.position = pos_m * U
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m * U
	l.omni_attenuation = attenuation
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = clampf(range_m * 1.25, 22.0, 34.0) * U
	l.distance_fade_length = 10.0 * U
	root.add_child(l)
	return l


static func _spot(root: Node3D, pos_m: Vector3, target_m: Vector3, color: Color,
		energy: float, range_m: float, angle_deg: float, cast_shadows := false) -> SpotLight3D:
	var s := SpotLight3D.new()
	s.position = pos_m * U
	var dir := (target_m - pos_m)
	if dir.length_squared() > 0.001:
		var up_v := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
		s.basis = Basis.looking_at(dir, up_v)
	s.light_color = color
	s.light_energy = energy
	s.spot_range = range_m * U
	s.spot_angle = angle_deg
	s.spot_attenuation = 1.15
	s.shadow_enabled = false
	if cast_shadows:
		s.shadow_bias = 0.04
		s.shadow_normal_bias = 1.4
	s.distance_fade_enabled = true
	s.distance_fade_begin = clampf(range_m * 1.35, 26.0, 36.0) * U
	s.distance_fade_length = 10.0 * U
	root.add_child(s)
	return s
