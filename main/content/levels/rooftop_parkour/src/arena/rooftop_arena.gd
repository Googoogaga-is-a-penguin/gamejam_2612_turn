extends RefCounted
## 楼顶跑酷 —— 静态起点区（A/B/C 三栋楼 + 停车坪 + 连廊 + 河岸）。
##
## 全部几何与碰撞元信息由 src/route/route_builder.gd 生成；
## 关卡脚本必须在 build() 前通过 set_route_override() 注入，未注入则直接报错。

const StreetSet := preload("res://city_street/src/arena/street_set.gd")
const ServiceLift := preload("res://city_street/src/arena/street_lift.gd")
const U := 1.0 / 0.547

const A_ROOF := 80.0
const SPAWN := Vector3(0.0, A_ROOF, 1792.0)
const SPAWN_YAW := PI

const ROOF_A_CHECKPOINT := Vector3(0.0, 80.0, 1792.0)
const PARKING_CHECKPOINT := Vector3(0.0, 75.0, 1852.0)
const ROOF_C_CHECKPOINT := Vector3(0.0, 77.0, 1962.0)

# 起点区 AABB（米）：nav/geometry 会按这张 AABB 建网格，不能给全图 4km。
const BOUNDS_M := AABB(Vector3(-150.0, 0.0, 1700.0), Vector3(300.0, 360.0, 310.0))

static var _route_override := {}


## route/route_builder.gd 的 build() 返回 arena 字典后，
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
		"cover_shrink": 1.2,
		"platforms": true,
	}


static func build(origin := Vector3.ZERO) -> Dictionary:
	if not _route_override.is_empty() and _route_override.get("node") is Node3D:
		print("[rooftop] route override active")
		return _finish_route_arena(_route_override, origin)

	push_error("[rooftop] route_override missing! _inject_route_override() must run before RooftopArena.build()")
	var empty_root := Node3D.new()
	empty_root.name = "Arena_rooftop_parkour_ERROR"
	empty_root.position = origin
	return _finish_route_arena({"node": empty_root}, origin)


static func _finish_route_arena(arena: Dictionary, origin: Vector3) -> Dictionary:
	var out := arena.duplicate(true)
	var node: Node3D = out.get("node")
	if node != null and origin != Vector3.ZERO:
		node.position += origin
	if not out.has("kind"):
		out["kind"] = "rooftop_parkour"
	if not out.has("name_cn"):
		out["name_cn"] = "悬流踏破云飞"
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
