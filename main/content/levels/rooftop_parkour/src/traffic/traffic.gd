extends Node3D
## Rooftop parkour traffic module.
##
## Public interface (world units unless a name ends in _m):
##   setup(ctx) / on_phase(phase) / on_checkpoint(phase)
##   get_ride_platforms() -> Array[{c,hx,hz,h,car,kind,group,target,boarding}]
##   get_ride_frame() / get_frame_prev() / get_frame_curr() / get_frame_delta()
##   get_target_frame() / get_target_frame_prev() / get_target_frame_curr()
##   get_ride_car_for_position(pos) / get_player_car() / is_player_engaged()
##   get_safe_respawn(phase) / get_convoy() / get_main_car() / get_target_car()
##   get_target_state() / get_target_ascent_progress() / is_target_arrived()
##   prepare_boarding() / notify_boarding() / release_boarding()
##   spawn_escort_police(kind) / spawn_target_car() / spawn_final_wave_cars()
##   begin_target_high_loop() / begin_target_ascent() / wait_for_player()
##   return_target_to_convoy() / get_final_wave_cars()
##
## Coordinates: routes are authored in METRES, every node/platform value handed
## back is in WORLD UNITS (1 u = 0.547 m).  Vehicle scenes stay metre-authored
## and are scaled by 1/U on their own root.

signal boarding_started
signal boarded(car)
signal target_spawned(car)
signal target_arrived(car)

const U := 1.0 / 0.547
const TrafficPath := preload("res://rooftop_parkour/src/traffic/traffic_path.gd")
const CarScript := preload("res://rooftop_parkour/src/traffic/traffic_car.gd")
const AmbientScript := preload("res://rooftop_parkour/src/traffic/traffic_ambient.gd")
const FlowScript := preload("res://rooftop_parkour/src/traffic/traffic_flow.gd")
const Lots := preload("res://rooftop_parkour/src/city/city_lots.gd")

const GAP_M := 8.5          # deck-edge gap inside a convoy
const ESCORT_LANE_M := 13.5
const CRUISE_LOWER := 32.0
const CRUISE_LOOP := 32.0
const BOARD_SPEED := 20.0
const BOARD_LIFT_M := 0.0
const MAX_CLIMB_PITCH_DEG := 18.0

# ---------------------------------------------------------------- routes (m)
const LOWER_POINTS := [
	Vector3(-2200, 62, 2000), Vector3(-1600, 62, 2000), Vector3(-900, 62, 2000),
	Vector3(-300, 62, 2000), Vector3(-100, 62, 2000), Vector3(100, 62, 2000),
	Vector3(300, 62, 2000), Vector3(560, 62.6, 2025),
	Vector3(660, 63.4, 2100), Vector3(700, 64, 2250), Vector3(720, 64, 2500),
	Vector3(765, 64, 2750), Vector3(805, 64, 2960), Vector3(805, 64, 3075),
	Vector3(765, 64, 3140), Vector3(650, 64, 3150),
]

const LOOP_POINTS := [
	Vector3(650, 64, 3150), Vector3(560, 64, 3205), Vector3(470, 64, 3235),
	Vector3(350, 64, 3250), Vector3(400, 64, 3380), Vector3(450, 64, 3500),
	Vector3(440, 64, 3750), Vector3(420, 64, 4000), Vector3(300, 64, 4180),
	Vector3(150, 64, 4300), Vector3(-50, 64, 4325), Vector3(-250, 64, 4330),
	Vector3(-400, 64, 4230), Vector3(-480, 64, 4100), Vector3(-470, 64, 3850),
	Vector3(-450, 64, 3600), Vector3(-420, 64, 3420), Vector3(-380, 64, 3280),
	Vector3(-500, 64, 3240), Vector3(-600, 64, 3210), Vector3(-660, 64, 3175),
	Vector3(-680, 64, 3130), Vector3(-650, 64, 3105), Vector3(-300, 64, 3105),
	Vector3(0, 64, 3105), Vector3(300, 64, 3105), Vector3(650, 64, 3105),
	Vector3(680, 64, 3125),
]

const TARGET_POINTS := [
	Vector3(0, 120, 4700), Vector3(250, 120, 4500), Vector3(350, 120, 4200),
	Vector3(0, 120, 4000), Vector3(-350, 120, 4200), Vector3(-250, 120, 4500),
]

const PARALLEL_POINTS := [
	Vector3(-850, 100, 3120), Vector3(-850, 100, 3600), Vector3(-850, 100, 4200),
	Vector3(-850, 100, 4680), Vector3(-920, 103, 4760), Vector3(-1030, 108, 4740),
	Vector3(-1100, 110, 4660), Vector3(-1100, 110, 4000), Vector3(-1100, 110, 3400),
	Vector3(-1100, 110, 3160), Vector3(-1010, 105, 3080), Vector3(-900, 102, 3090),
]

const VERTICAL_POINTS := [
	Vector3(1800, 150, 4900), Vector3(900, 150, 4900), Vector3(0, 150, 4900),
	Vector3(-900, 150, 4900), Vector3(-1780, 150, 4900), Vector3(-1880, 152, 4930),
	Vector3(-1780, 150, 4960), Vector3(-900, 150, 4960), Vector3(0, 150, 4960),
	Vector3(900, 150, 4960), Vector3(1780, 150, 4960), Vector3(1880, 152, 4930),
]

const EAST_PARALLEL_POINTS := [
	Vector3(880, 112, 3120), Vector3(880, 112, 3600), Vector3(880, 112, 4200),
	Vector3(880, 114, 4680), Vector3(950, 118, 4760), Vector3(1060, 120, 4740),
	Vector3(1120, 122, 4660), Vector3(1120, 122, 4000), Vector3(1120, 122, 3400),
	Vector3(1120, 120, 3160), Vector3(1020, 116, 3080), Vector3(920, 114, 3090),
]

const MID_VERTICAL_POINTS := [
	Vector3(-1450, 132, 3660), Vector3(-600, 132, 3660), Vector3(0, 132, 3660),
	Vector3(600, 132, 3660), Vector3(1450, 132, 3660), Vector3(1540, 134, 3690),
	Vector3(1450, 132, 3720), Vector3(600, 132, 3720), Vector3(0, 132, 3720),
	Vector3(-600, 132, 3720), Vector3(-1450, 132, 3720), Vector3(-1540, 134, 3690),
]

@export var autostart := true
@export var ambient_enabled := true
@export var use_placeholder_vehicles := false
@export var auto_boarding := true
@export var near_vehicle_limit := 14

var paused := false:
	set(v):
		paused = v
		if paused:
			_clear_car_motion()

var _ctx := {}
var _built := false
var _time := 0.0
var _phase := "roof_a"
var _flow_accum := 0.0
var _step_dt := 1.0 / 60.0
var _first_frame := true

var _routes := {}
var _cars: Array = []
var _convoy: Array = []
var _escorts: Array = []
var _police_pool: Array = []
var _platforms: Array = []

var _convoy_route = null
var _convoy_route_kind := "lower"
var _convoy_s := 0.0
var _convoy_speed := CRUISE_LOWER
var _convoy_target_speed := CRUISE_LOWER
var _convoy_on_loop := false
var _convoy_frame_prev := Transform3D.IDENTITY
var _convoy_frame_curr := Transform3D.IDENTITY
var _convoy_time := 0.0
var _blend_from := Basis.IDENTITY
var _blend_t := 99.0
var _blend_dur := 1.0
var _snap_frame := false

var _boarding := false
var _boarding_done := false
var _boarding_lift := 0.0
var _boarding_dir := 1.0
var _boarding_pause := 0.0
var _supplements: Array = []
var _retiring: Array = []
var _boarding_lift_target := 0.0
var _boarding_start_s := 0.0
var _boarding_end_s := 0.0

var _target_car = null
var _target_wave: Array = []
var _target_state := "none"     # none/lane/high/transition/ascent/arrived
var _target_route_kind := "lower"
var _target_s := 0.0
var _target_frame_prev := Transform3D.IDENTITY
var _target_frame_curr := Transform3D.IDENTITY
var _target_blend_from := Basis.IDENTITY
var _target_blend_t := 99.0
var _target_blend_dur := 1.0
var _target_snap := false
var _target_transition = null
var _target_transition_t := 0.0
var _target_transition_dur := 8.0
var _target_ascent = null
var _target_ascent_t := 0.0
var _target_ascent_dur := 60.0
var _target_landing := Transform3D.IDENTITY
var _target_waiting := false
var _target_high_pending := false
var _target_spawn_pending := false
var _target_rel_slots: Array = []   # Vector3 metres relative to target car
var _target_return_from := Transform3D.IDENTITY
var _target_return_t := 0.0
var _target_return_dur := 6.0
var _target_serial := 0
var _escort_serial := 0
var _target_lane_m := 12.0
var _target_anchor_slot := 0.0

var _player_car = null
var _debug_anchor_car = null
var _locked_car = null
var _last_player_car = null
var _last_ride_group := "convoy"
var _last_ride_time := -100.0
var _ride_group := "convoy"
var _engaged := false
var _frame_switch_frame := -1
var _checkpoint_timer := 0.0
var _checkpoint_keys := {}
var _cp_moments := {}
var _last_respawn_car: Node3D = null
var _boarding_grace := 0.0

var _ambient = null
var _flow = null
var _last_update_ms := 0.0


# ================================================================== lifecycle
func _ready() -> void:
	process_priority = -100
	# Capture-only escape hatch: the full shader prewarm can take several
	# minutes on a GTX 1650 once all near-car materials are collected.
	var capture_args := PackedStringArray()
	var session := get_node_or_null("/root/TurnSession")
	if session != null:
		var raw = session.call("level_arguments")
		if raw is PackedStringArray:
			capture_args = raw
	if "--traffic-skip-warmup" in capture_args:
		# Walk to the level scene root (the capture driver checks that node).
		var n: Node = self
		while n.get_parent() != null and n.get_parent() != get_tree().root:
			n = n.get_parent()
		if n != null:
			n.set_meta(&"skip_shader_warmup", true)
			print("[traffic] shader warmup skipped on scene root ", n.name)
	if autostart:
		build()


func setup(ctx: Dictionary) -> void:
	_ctx = ctx
	if not _built:
		build()
	# If the level builds the player after traffic, pick the rig up lazily.


func on_phase(phase: String) -> void:
	_phase = phase
	match phase:
		"roof_c", "river_wave":
			prepare_boarding()
		"upper_waves":
			if _boarding and not _boarding_done:
				# Player likely already on the convoy; stop the boarding pass.
				release_boarding()
		"ascent":
			pass


func on_checkpoint(phase: String) -> void:
	if phase == "river_wave" and not _boarding_done and _player_car == null:
		prepare_boarding()


func set_phase(phase: String) -> void:
	on_phase(phase)


# ================================================================== build
func build() -> void:
	if _built:
		return
	_built = true
	_routes["lower"] = _make_path(LOWER_POINTS, false)
	_routes["loop"] = _make_path(LOOP_POINTS, true)
	_routes["target"] = _make_path(TARGET_POINTS, true)
	_routes["parallel"] = _make_path(PARALLEL_POINTS, true)
	_routes["parallel_b"] = _make_path(EAST_PARALLEL_POINTS, true)
	_routes["vertical"] = _make_path(VERTICAL_POINTS, true)
	_routes["vertical_b"] = _make_path(MID_VERTICAL_POINTS, true)

	_boarding_start_s = _routes["lower"].closest_s(Vector3(0, 62, 2000))
	_boarding_end_s = _routes["lower"].closest_s(Vector3(120, 62, 2000))

	# Uniform continuous looping traffic stream (no special shuttle clump or convoy burst).
	_convoy.clear()
	_escorts.clear()
	_supplements.clear()
	_build_flow()
	_build_ambient()
	_build_police_pool()

	_convoy_route = _routes["lower"]
	_convoy_route_kind = "lower"
	_convoy_s = _boarding_start_s
	if _flow != null and _flow.has_method("closest_car_to"):
		_debug_anchor_car = _flow.closest_car_to(Vector3(0.0, 62.0, 2000.0), 400.0, "feeder")
	_update_convoy(1.0 / 60.0)
	_convoy_frame_prev = _convoy_frame_curr
	_update_platforms()
	if auto_boarding:
		prepare_boarding()
	print("[traffic] built: %d rideable stream cars, %d ambient, lower=%.0fm loop=%.0fm" % [
		_cars.size(), _ambient.get_instance_count() if _ambient != null else 0,
		_routes["lower"].total_length, _routes["loop"].total_length])


func _make_path(pts: Array, closed: bool) -> RefCounted:
	var p = TrafficPath.new()
	p.setup(pts, closed, 2.0)
	return p


func _build_convoy() -> void:
	var kinds := ["truck", "truck", "truck", "truck", "truck", "police", "luxury", "sedan"]
	for kind in kinds:
		var car = _spawn_car(kind, "convoy")
		_convoy.append(car)
	_supplements.clear()
	for i in range(4, _convoy.size()):
		_supplements.append(_convoy[i])
	_rebuild_convoy_slots()
	# Two escorts are part of the visible line from the start (C roof shot
	# shows six big cars).  spawn_escort_police() claims them for waves.
	for i in range(2):
		var car = _spawn_car("police", "convoy", 1.35)
		car.slot = Vector3(-ESCORT_LANE_M if i == 0 else ESCORT_LANE_M, 0.0, 23.0 if i == 0 else 45.0)
		car.set_engine(0.8)
		car.car_id = "escort_%d" % i
		car.apply_marker_palette()
		car.set_meta("escort_prebuilt", true)
		car.set_meta("escort_claimed", false)
		_escorts.append(car)


func _rebuild_convoy_slots() -> void:
	# Stagger trailing convoy decks in X and Y (Split-Fiction 3D feel) while keeping
	# the lead boarding decks cleanly reachable from Building C.
	const STAGGER := [
		Vector2(0.0, 0.0), Vector2(0.0, 0.0), Vector2(-1.8, -1.5), Vector2(2.0, 1.4),
		Vector2(-1.6, 2.2), Vector2(2.1, -1.2), Vector2(-2.0, 0.8), Vector2(1.8, 1.8),
	]
	var z := 0.0
	var prev_half := 0.0
	for i in range(_convoy.size()):
		var car = _convoy[i]
		if i == 0:
			z = 0.0
		else:
			z += prev_half + GAP_M + car.deck_half_m.y
		var off: Vector2 = STAGGER[mini(i, STAGGER.size() - 1)]
		car.slot = Vector3(off.x, off.y, z)
		prev_half = car.deck_half_m.y
	_escorts.clear()
	for car in _cars:
		if car.group == "convoy" and not _convoy.has(car):
			_escorts.append(car)


func _convoy_span_m() -> float:
	var z := 0.0
	for car in _convoy:
		z = maxf(z, car.slot.z + car.deck_half_m.y)
	return maxf(z, 40.0)


func _build_flow() -> void:
	if "--traffic-no-flow" in OS.get_cmdline_user_args():
		print("[traffic] flow disabled by flag")
		return
	_flow = FlowScript.new()
	_flow.name = "RiverFlow"
	_flow.set_process(false)
	add_child(_flow)
	_flow.build()
	for car in _flow.get_cars():
		# Same platform / carry contract as the story cars, different group so
		# the convoy logic never mistakes them for escorts.
		car.group = "flow"
		_cars.append(car)


func _build_ambient() -> void:
	if not ambient_enabled:
		return
	if "--traffic-no-ambient" in OS.get_cmdline_user_args():
		print("[traffic] ambient disabled by flag")
		return
	_ambient = AmbientScript.new()
	_ambient.name = "FarTraffic"
	add_child(_ambient)
	var defs := [
		{"path": _routes["parallel"], "count": 48, "lanes": [-6.0, 6.0], "y": 0.0, "speed": 54.0},
		{"path": _routes["parallel_b"], "count": 46, "lanes": [-6.0, 6.0], "y": 0.0, "speed": 58.0},
		{"path": _routes["vertical"], "count": 55, "lanes": [-6.0, 6.0], "y": 0.0, "speed": 62.0},
		{"path": _routes["vertical_b"], "count": 48, "lanes": [-5.5, 5.5], "y": 0.0, "speed": 56.0},
	]
	_ambient.setup(defs, 7123)


func _build_police_pool() -> void:
	_police_pool.clear()
	var scene := _vehicle_scene("police")
	for i in 7:
		var car = CarScript.new()
		car.combat_scale = 1.35
		car.name = "PoolPolice_%d" % i
		add_child(car)
		car.car_id = "pool_police_%d" % i
		car.configure("police", null if use_placeholder_vehicles else scene)
		car.group = "pool"
		car.visible = false
		car.process_mode = Node.PROCESS_MODE_DISABLED
		car.global_position = Vector3(0.0, -500.0 * U, 0.0)
		_police_pool.append(car)


func _take_pooled_police(group: String, combat := 1.35) -> Node3D:
	if not is_equal_approx(combat, 1.35):
		return null
	while not _police_pool.is_empty():
		var car = _police_pool.pop_back()
		if car != null and is_instance_valid(car):
			car.name = "Car_police_%d" % (_target_serial + _escort_serial + _cars.size())
			car.car_id = "%s_%d" % [group, _cars.size()]
			car.group = group
			car.visible = true
			car.process_mode = Node.PROCESS_MODE_INHERIT
			car.apply_marker_palette()
			_cars.append(car)
			return car
	return null


func _spawn_car(kind: String, group: String, combat := 1.0, target_flag := false) -> Node3D:
	if kind == "police":
		var pooled := _take_pooled_police(group, combat)
		if pooled != null:
			return pooled
	var near_count := 0
	for c in _cars:
		if is_instance_valid(c) and String(c.group) != "flow":
			near_count += 1
	if near_count >= near_vehicle_limit:
		push_warning("[traffic] near vehicle limit %d exceeded (%s)" % [near_vehicle_limit, kind])
	var car = CarScript.new()
	car.combat_scale = combat
	car.is_target = target_flag
	car.name = "Car_%s_%d" % [kind, _target_serial + _escort_serial + _cars.size()]
	add_child(car)
	var scene := _vehicle_scene(kind)
	car.car_id = "%s_%d" % [group, _cars.size()]
	car.configure(kind, null if use_placeholder_vehicles else scene)
	car.group = group
	car.apply_marker_palette()
	_cars.append(car)
	return car


func _vehicle_scene(kind: String) -> PackedScene:
	if use_placeholder_vehicles:
		return null
	# Relative to this script so it resolves both in the source tree
	# (…/src/traffic -> …/src/vehicles) and after prepare_game relocation
	# (…/traffic -> …/vehicles).  No hard-coded res:// path here: the build
	# script would treat a missing vehicle scene as an unresolved resource.
	var base: String = get_script().resource_path.get_base_dir()
	var path: String = base.path_join("../vehicles/%s/%s.tscn" % [kind, kind]).simplify_path()
	if ResourceLoader.exists(path):
		var packed = load(path)
		if packed is PackedScene:
			return packed
	return null


# ================================================================== per frame
func _process(dt: float) -> void:
	if paused or not _built:
		return
	dt = minf(dt, 0.05) * P.getf("rules.time_scale")
	var t0 := Time.get_ticks_usec()
	_step(dt)
	_last_update_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func advance(seconds: float) -> void:
	if not _built:
		return
	var dt := 1.0 / 60.0
	var left := seconds
	while left > 0.0:
		var step := minf(dt, left)
		_step(step)
		left -= step


func _step(dt: float) -> void:
	_step_dt = maxf(dt, 0.0001)
	_time += dt
	_convoy_time += dt
	_update_player_state()
	if _flow != null:
		if _phase == "roof_a":
			_flow_accum += dt
			if _flow_accum >= 0.066:
				_flow.advance(_flow_accum)
				_flow_accum = 0.0
		elif _phase == "parking":
			_flow_accum += dt
			if _flow_accum >= 0.033:
				_flow.advance(_flow_accum)
				_flow_accum = 0.0
		else:
			var fdt: float = dt
			if _flow_accum > 0.0:
				fdt += _flow_accum
				_flow_accum = 0.0
			_flow.advance(fdt)
	_update_convoy(dt)
	_update_escorts(dt)
	_update_retiring(dt)
	_update_target_group(dt)
	_update_boarding(dt)
	_update_platforms()
	_update_ride_group()
	_update_checkpoint(dt)
	_update_phase_safety(dt)


# ================================================================== anchor & aerial pathfinding
func _get_anchor_car() -> Node3D:
	if _player_car != null and is_instance_valid(_player_car):
		return _player_car
	if _last_player_car != null and is_instance_valid(_last_player_car):
		return _last_player_car
	if _debug_anchor_car != null and is_instance_valid(_debug_anchor_car):
		return _debug_anchor_car
	if _flow != null and _flow.has_method("closest_car_to"):
		var ppos := _player_pos()
		if ppos != Vector3.INF and ppos.z > 1940.0 * U:
			var c = _flow.closest_car_to(ppos / U, 300.0)
			if c != null:
				return c
		var fallback = _flow.closest_car_to(Vector3(0.0, 62.0, 2000.0), 400.0, "feeder")
		if fallback != null:
			return fallback
	return null


func _get_city_boxes_m(pos_m: Vector3, radius_m := 85.0) -> Array:
	var city = _ctx.get("city")
	if city != null and is_instance_valid(city) and city.has_method("get_building_boxes_near_m"):
		return city.get_building_boxes_near_m(pos_m, radius_m)
	return Lots.get_building_boxes_near_m(pos_m, radius_m, 1)


func _is_spot_clear_m(pos_m: Vector3, radius_m: float, boxes: Array) -> bool:
	for b in boxes:
		if not (b is Dictionary):
			continue
		# 车体甲板下方还有 ~4.2m 机身厚度，需同时检查车底不刮楼顶
		if pos_m.y < float(b["y0"]) - 2.0 or pos_m.y - 4.5 > float(b["y1"]):
			continue
		if absf(pos_m.x - float(b["cx"])) < float(b["hx"]) + radius_m \
				and absf(pos_m.z - float(b["cz"])) < float(b["hz"]) + radius_m:
			return false
	return true


func _is_segment_clear_m(a_m: Vector3, b_m: Vector3, radius_m: float, boxes: Array) -> bool:
	if boxes.is_empty():
		return true
	for si in range(1, 6):
		var sp := a_m.lerp(b_m, float(si) / 6.0)
		if not _is_spot_clear_m(sp, radius_m, boxes):
			return false
	return true


func _push_clear_of_buildings_m(pos_m: Vector3, radius_m: float, boxes: Array) -> Vector3:
	var p := pos_m
	for _pass_i in 4:
		var moved := false
		for b in boxes:
			if not (b is Dictionary):
				continue
			if p.y < float(b["y0"]) - 2.0 or p.y - 4.5 > float(b["y1"]):
				continue
			var cx: float = float(b["cx"])
			var cz: float = float(b["cz"])
			var hx: float = float(b["hx"]) + radius_m
			var hz: float = float(b["hz"]) + radius_m
			var dx: float = p.x - cx
			var dz: float = p.z - cz
			if absf(dx) >= hx or absf(dz) >= hz:
				continue
			var px := hx - absf(dx)
			var pz := hz - absf(dz)
			if px < pz:
				p.x = cx + hx * (1.0 if dx >= 0.0 else -1.0)
			else:
				p.z = cz + hz * (1.0 if dz >= 0.0 else -1.0)
			moved = true
		if not moved:
			break
	# 若夹在两栋楼之间无法在 XZ 推清，则回拉向最近街道走廊中心线（保证永不穿楼）
	if not _is_spot_clear_m(p, radius_m * 0.9, boxes):
		var rt_key := "loop" if p.z > 3020.0 else "lower"
		var cor_rt: RefCounted = _routes.get(rt_key, null)
		if cor_rt != null and cor_rt.is_ready():
			var cor_pt: Vector3 = cor_rt.point_at(cor_rt.closest_s(p))
			for alpha in [0.35, 0.65, 1.0]:
				var cand := Vector3(lerpf(p.x, cor_pt.x, alpha), maxf(p.y, cor_pt.y), lerpf(p.z, cor_pt.z, alpha))
				if _is_spot_clear_m(cand, radius_m * 0.9, boxes):
					return cand
			return Vector3(cor_pt.x, maxf(p.y, cor_pt.y), cor_pt.z)
	return p


const CORRIDOR_MAX_LAT_M := 20.0
const CORRIDOR_LANES_M := [0.0, -10.0, 10.0, -20.0, 20.0]
const CAR_PLAYER_HEADROOM_M := 4.0   # 车顶上方为站立玩家预留的净空高度（> PLAYER_HEIGHT 1.75m + 战斗/微跳余量）
const CAR_SEP_MARGIN_M := 1.4        # 两车水平碰撞箱之间的安全间隙
const ESCORT_RETIRE_DECEL_MPS2 := 10.5
const ESCORT_RETIRE_MIN_SPEED_MPS := 4.0
const ESCORT_RETIRE_MIN_TIME := 5.5
const ESCORT_RETIRE_MAX_TIME := 14.0
const ESCORT_RETIRE_HIDE_DIST_M := 95.0


func _corridor_frame_m(pos_m: Vector3) -> Dictionary:
	var rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
	var s_m: float = rt.closest_s(pos_m)
	var sm: Dictionary = rt.sample_at(s_m)
	var center: Vector3 = sm["pos"]
	var fwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if fwd.length_squared() < 1e-4:
		fwd = Vector3.RIGHT
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var lat := (pos_m - center).dot(right)
	return {"rt": rt, "s": s_m, "center": center, "fwd": fwd, "right": right, "lat": lat, "y_off": pos_m.y - center.y}


func _car_half_m(car: Node3D) -> Vector2:
	if car == null or not is_instance_valid(car):
		return Vector2(4.2, 6.7)
	if "hull_half_m" in car and (car.hull_half_m as Vector2).x > 0.1:
		return car.hull_half_m
	if "deck_half_m" in car and (car.deck_half_m as Vector2).x > 0.1:
		return car.deck_half_m
	return Vector2(4.2, 6.7)


func _car_height_m(car: Node3D) -> float:
	if car != null and is_instance_valid(car) and "deck_height_m" in car:
		return maxf(float(car.deck_height_m), 1.5)
	return 3.6


func _car_box_m(car: Node3D) -> Dictionary:
	var xf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var pos_m: Vector3 = xf.origin / U
	var fwd := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z)
	fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3.RIGHT
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var half := _car_half_m(car)
	var h := _car_height_m(car)
	return {
		"car": car,
		"pos": pos_m,
		"rx": right,
		"rz": fwd,
		"hx": half.x,
		"hz": half.y,
		"height": h,
		"y_min": pos_m.y - h,
		"y_max": pos_m.y + CAR_PLAYER_HEADROOM_M,
	}


func _boxes_overlap_y(y_min_a: float, y_max_a: float, y_min_b: float, y_max_b: float) -> bool:
	return y_min_a < y_max_b and y_min_b < y_max_a


func _obb_overlap_xz(pos_a: Vector3, rx_a: Vector3, rz_a: Vector3, hx_a: float, hz_a: float,
		pos_b: Vector3, rx_b: Vector3, rz_b: Vector3, hx_b: float, hz_b: float, margin_m: float) -> Dictionary:
	var d := Vector2(pos_a.x - pos_b.x, pos_a.z - pos_b.z)
	var ax := Vector2(rx_a.x, rx_a.z)
	var az := Vector2(rz_a.x, rz_a.z)
	var bx := Vector2(rx_b.x, rx_b.z)
	var bz := Vector2(rz_b.x, rz_b.z)
	var ha_x := hx_a + margin_m * 0.5
	var ha_z := hz_a + margin_m * 0.5
	var hb_x := hx_b + margin_m * 0.5
	var hb_z := hz_b + margin_m * 0.5
	var best_pen := 1e9
	var best_axis := Vector2.ZERO
	for axis in [ax, az, bx, bz]:
		if axis.length_squared() < 1e-6:
			continue
		var proj_a := absf(ax.dot(axis)) * ha_x + absf(az.dot(axis)) * ha_z
		var proj_b := absf(bx.dot(axis)) * hb_x + absf(bz.dot(axis)) * hb_z
		var dist := d.dot(axis)
		var pen := (proj_a + proj_b) - absf(dist)
		if pen <= 0.0:
			return {"hit": false, "pen": 0.0, "push": Vector3.ZERO}
		if pen < best_pen:
			best_pen = pen
			best_axis = axis if dist >= 0.0 else -axis
	return {"hit": true, "pen": best_pen, "push": Vector3(best_axis.x, 0.0, best_axis.y) * best_pen}


func _collect_nearby_cars(pos_m: Vector3, radius_m := 34.0, self_car: Node3D = null, extra_cars: Array = []) -> Array:
	var out: Array = []
	var seen := {}
	var r2 := radius_m * radius_m
	for group_arr in [extra_cars, _escorts, _target_wave]:
		for c in group_arr:
			if c == null or not is_instance_valid(c) or c == self_car or not c.visible:
				continue
			var cid: int = c.get_instance_id()
			if seen.has(cid):
				continue
			var cxf: Transform3D = c.curr_transform if "curr_transform" in c else c.global_transform
			var cm := cxf.origin / U
			var dx := cm.x - pos_m.x
			var dz := cm.z - pos_m.z
			if dx * dx + dz * dz <= r2:
				seen[cid] = true
				out.append(c)
	for single_c in [_target_car, _player_car]:
		if single_c == null or not is_instance_valid(single_c) or single_c == self_car or not single_c.visible:
			continue
		var sid: int = single_c.get_instance_id()
		if seen.has(sid):
			continue
		var sxf: Transform3D = single_c.curr_transform if "curr_transform" in single_c else single_c.global_transform
		var sm := sxf.origin / U
		var sdx := sm.x - pos_m.x
		var sdz := sm.z - pos_m.z
		if sdx * sdx + sdz * sdz <= r2:
			seen[sid] = true
			out.append(single_c)
	if _flow != null:
		for fc in _flow.cars:
			if fc == null or not is_instance_valid(fc) or fc == self_car or not fc.visible:
				continue
			var fid: int = fc.get_instance_id()
			if seen.has(fid):
				continue
			var fm: Vector3 = fc.curr_transform.origin / U
			var fdx := fm.x - pos_m.x
			var fdz := fm.z - pos_m.z
			if fdx * fdx + fdz * fdz <= r2:
				seen[fid] = true
				out.append(fc)
	return out


func _is_clear_of_other_cars_m(cand_m: Vector3, car_half_m: Vector2, avoid_cars: Array = [],
		self_car: Node3D = null, cand_fwd := Vector3.ZERO, car_height_m := 4.6) -> bool:
	var fwd := Vector3(cand_fwd.x, 0.0, cand_fwd.z)
	if fwd.length_squared() < 1e-4:
		var cf := _corridor_frame_m(cand_m)
		fwd = cf["fwd"]
	else:
		fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var y_min_a := cand_m.y - car_height_m
	var y_max_a := cand_m.y + CAR_PLAYER_HEADROOM_M
	var nearby := _collect_nearby_cars(cand_m, 34.0, self_car, avoid_cars)
	for oc in nearby:
		var ob := _car_box_m(oc)
		if not _boxes_overlap_y(y_min_a, y_max_a, float(ob["y_min"]), float(ob["y_max"])):
			continue
		var ov := _obb_overlap_xz(
			cand_m, right, fwd, car_half_m.x, car_half_m.y,
			ob["pos"], ob["rx"], ob["rz"], float(ob["hx"]), float(ob["hz"]), CAR_SEP_MARGIN_M
		)
		if bool(ov["hit"]):
			return false
	return true


func _push_clear_of_cars_m(car: Node3D, pos_m: Vector3, fwd: Vector3, boxes: Array, allow_lift := false) -> Dictionary:
	var p := pos_m
	var pushed_xz := Vector3.ZERO
	var f := Vector3(fwd.x, 0.0, fwd.z)
	f = f.normalized() if f.length_squared() > 1e-4 else Vector3.RIGHT
	var r := Vector3(-f.z, 0.0, f.x)
	var my_half := _car_half_m(car)
	var my_h := _car_height_m(car)
	var my_r := my_half.length() + 1.6
	var is_player_on_me: bool = (_player_car != null and is_instance_valid(_player_car) and _player_car == car)
	var nearby := _collect_nearby_cars(p, 34.0, car)
	if nearby.is_empty():
		return {"pos": p, "push_xz": Vector3.ZERO, "lifted": false}
	var lifted := false
	for _pass_i in 3:
		var moved := false
		for oc in nearby:
			var ob := _car_box_m(oc)
			var y_min_a := p.y - my_h
			var y_max_a := p.y + CAR_PLAYER_HEADROOM_M
			if not _boxes_overlap_y(y_min_a, y_max_a, float(ob["y_min"]), float(ob["y_max"])):
				continue
			var ov := _obb_overlap_xz(
				p, r, f, my_half.x, my_half.y,
				ob["pos"], ob["rx"], ob["rz"], float(ob["hx"]), float(ob["hz"]), CAR_SEP_MARGIN_M
			)
			if not bool(ov["hit"]):
				continue
			var push_vec: Vector3 = ov["push"]
			var pen: float = float(ov["pen"])
			# 玩家正站在这辆车上时，避免大幅弹跳；优先温和水平移开，不做剧烈垂直跳变
			if is_player_on_me:
				var gentle := push_vec.limit_length(minf(pen, 1.2))
				var cand_g := p + gentle
				if _is_spot_clear_m(cand_g, my_r, boxes):
					p = cand_g
					pushed_xz += gentle
					moved = true
				continue
			var lift_target_y := float(ob["y_max"]) + my_h + 0.35
			var lift_need := lift_target_y - p.y
			var cand_xz := p + push_vec
			var xz_clear := _is_spot_clear_m(cand_xz, my_r, boxes)
			if allow_lift and lift_need > 0.0 and (not xz_clear or (pen > 2.2 and lift_need < pen * 1.15)):
				p.y = maxf(p.y, lift_target_y)
				lifted = true
				moved = true
			elif xz_clear:
				p = cand_xz
				pushed_xz += push_vec
				moved = true
			elif lift_need > 0.0:
				# 水平方向被建筑夹住，则抬高到对方含玩家净空的碰撞箱上方，绝不把下面玩家刮下去
				p.y = maxf(p.y, lift_target_y)
				lifted = true
				moved = true
			else:
				p = cand_xz
				pushed_xz += push_vec
				moved = true
		if not moved:
			break
	return {"pos": p, "push_xz": pushed_xz, "lifted": lifted}


func _find_corridor_gap_m(pos_m: Vector3, car_half_m: Vector2, avoid_cars: Array = [],
		self_car: Node3D = null, car_height_m := 4.6) -> Dictionary:
	var cf := _corridor_frame_m(pos_m)
	var rt: RefCounted = cf["rt"]
	var base_s: float = float(cf["s"])
	var cur_lat: float = float(cf["lat"])
	var boxes := _get_city_boxes_m(pos_m, 95.0)
	var car_r := car_half_m.length() + 1.4
	# Order lanes closest to current lateral position (clamped inside corridor), biased inward
	var lanes_sorted := CORRIDOR_LANES_M.duplicate()
	lanes_sorted.sort_custom(func(a: float, b: float) -> bool:
		return absf(a - clampf(cur_lat, -CORRIDOR_MAX_LAT_M, CORRIDOR_MAX_LAT_M)) < absf(b - clampf(cur_lat, -CORRIDOR_MAX_LAT_M, CORRIDOR_MAX_LAT_M)))
	for s_off in [0.0, 18.0, -18.0, 34.0, -34.0]:
		var test_s: float = fposmod(base_s + s_off, rt.total_length) if rt.closed else clampf(base_s + s_off, 0.0, rt.total_length)
		var sm: Dictionary = rt.sample_at(test_s)
		var tfwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
		if tfwd.length_squared() < 1e-4:
			tfwd = cf["fwd"]
		var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		for lane_lat in lanes_sorted:
			var cand: Vector3 = (sm["pos"] as Vector3) + tright * float(lane_lat) + Vector3(0.0, clampf(float(cf["y_off"]), -2.0, 4.0), 0.0)
			if not _is_spot_clear_m(cand, car_r, boxes):
				continue
			if not _is_clear_of_other_cars_m(cand, car_half_m, avoid_cars, self_car, tfwd, car_height_m):
				continue
			return {"pos": cand, "lat": float(lane_lat), "y_off": clampf(float(cf["y_off"]), -2.0, 4.0), "found": true}
	var fallback: Vector3 = (cf["center"] as Vector3) + Vector3(0.0, 9.0, 0.0)
	return {"pos": fallback, "lat": 0.0, "y_off": 9.0, "found": false}


func _pick_clear_dock_m(anchor: Node3D, pref_side: float, z_off_m: float, car_half_m: Vector2,
		avoid_cars: Array = [], self_car: Node3D = null) -> Vector3:
	var xf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
	var pos_m: Vector3 = xf.origin / U
	var fwd := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
	if fwd.length_squared() < 1e-4:
		fwd = Vector3.RIGHT
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var cf := _corridor_frame_m(pos_m)
	var cor_right: Vector3 = cf["right"]
	var cor_center: Vector3 = cf["center"]
	var anchor_lat: float = float(cf["lat"])
	var inward_sign := -1.0 if anchor_lat > 2.0 else (1.0 if anchor_lat < -2.0 else pref_side)
	var a_half := _car_half_m(anchor)
	var lat_step := a_half.x + car_half_m.x + 2.6
	var lon := a_half.y + car_half_m.y + 5.0
	var self_h := _car_height_m(self_car)
	var avoid_all := avoid_cars.duplicate()
	if not avoid_all.has(anchor):
		avoid_all.append(anchor)
	# Prioritize FRONT and BACK of player's car (stays strictly within traffic corridor width!),
	# then inward-shifted front/back and inward adjacent lane (never outside |lat| <= 20m).
	var candidates := [
		pos_m + fwd * (lon + z_off_m),
		pos_m - fwd * (lon + z_off_m),
		pos_m + fwd * (lon + 10.0) + right * (inward_sign * 5.0),
		pos_m - fwd * (lon + 10.0) + right * (inward_sign * 5.0),
		pos_m + right * (inward_sign * lat_step) + fwd * (-z_off_m * 0.5),
		pos_m - right * (inward_sign * lat_step) + fwd * (-z_off_m * 0.5),
	]
	var boxes := _get_city_boxes_m(pos_m, 85.0)
	var car_r := car_half_m.length() + 1.4
	for cand in candidates:
		var cand_lat: float = (cand - cor_center).dot(cor_right)
		if absf(cand_lat) > CORRIDOR_MAX_LAT_M:
			continue
		if not _is_spot_clear_m(cand, car_r, boxes):
			continue
		if not _is_clear_of_other_cars_m(cand, car_half_m, avoid_all, self_car, fwd, self_h):
			continue
		return cand
	# Fallback: find an open gap inside the traffic corridor near anchor
	var gap := _find_corridor_gap_m(pos_m, car_half_m, avoid_all, self_car, self_h)
	return gap["pos"]


func _step_aerial_car(car: Node3D, goal_m: Vector3, goal_vel_m: Vector3, goal_fwd: Vector3, dt: float, holding_dock := false) -> void:
	var prev_xf: Transform3D = car.curr_transform
	var pos_m: Vector3 = prev_xf.origin / U
	var vel_m: Vector3 = car.get_meta("pilot_vel_m", goal_vel_m)
	var to_goal := goal_m - pos_m
	var dist := to_goal.length()
	var desired_vel := Vector3.ZERO
	var boxes := _get_city_boxes_m(pos_m, 95.0)
	var car_half: Vector2 = car.deck_half_m if "deck_half_m" in car else Vector2(4.2, 6.7)
	var straight_blocked: bool = (not holding_dock) and dist > 10.0 and (not _is_segment_clear_m(pos_m, goal_m, car_half.length() + 1.4, boxes))
	var approach_side := float(car.get_meta("escort_side", 0.0))
	if holding_dock:
		# Holding relative dock or cruising with stream: strictly match stream velocity (never high-speed pursuit)
		var hold_spd := goal_vel_m.length()
		if dist > 14.0:
			# Corridor lookahead target (e.g. _cruise_smoothly_along_corridor): steer smoothly at stream speed
			desired_vel = (to_goal.normalized() if dist > 0.1 else goal_fwd) * hold_spd
		else:
			var align := to_goal.normalized() * clampf(dist * 1.8, 0.0, 8.0) if dist > 0.25 else Vector3.ZERO
			desired_vel = goal_vel_m + align
			var cap_spd := hold_spd + 6.0
			if desired_vel.length() > cap_spd:
				desired_vel = desired_vel.normalized() * cap_spd
		if vel_m.length() > hold_spd + 6.0:
			vel_m = vel_m.normalized() * (hold_spd + 6.0)
	elif dist > 38.0 or straight_blocked:
		# Corridor-guided approach: follow open street spline whenever far OR direct line cuts a building corner
		var cor_rt: RefCounted = _routes["loop"] if (pos_m.z > 3020.0 and goal_m.z > 3020.0) else _routes["lower"]
		var my_s: float = cor_rt.closest_s(pos_m)
		var g_s: float = cor_rt.closest_s(goal_m)
		var rlen: float = float(cor_rt.total_length)
		var arc_diff: float = fposmod(g_s - my_s + rlen * 0.5, rlen) - rlen * 0.5 if cor_rt.closed else (g_s - my_s)
		var step_dir: float = 1.0 if arc_diff >= -12.0 else -1.0
		var look_s: float = my_s + step_dir * minf(absf(arc_diff), 36.0)
		if cor_rt.closed:
			look_s = fposmod(look_s, rlen)
		else:
			look_s = clampf(look_s, 0.0, rlen)
		var wp_sm: Dictionary = cor_rt.sample_at(look_s)
		var wp_tan := Vector3(wp_sm["tangent"].x, 0.0, wp_sm["tangent"].z).normalized()
		if wp_tan.length_squared() < 1e-4:
			wp_tan = goal_fwd
		var wp_right := Vector3(-wp_tan.z, 0.0, wp_tan.x).normalized()
		var wp_m: Vector3 = wp_sm["pos"] + wp_right * (approach_side * 16.0) + Vector3(0.0, clampf((dist - 25.0) * 0.14, 0.0, 9.0), 0.0)
		var wp_dir := (wp_m - pos_m).normalized() if wp_m.distance_to(pos_m) > 0.5 else goal_fwd
		desired_vel = wp_dir * maxf(goal_vel_m.length() + 48.0, 82.0)
	else:
		var pursuit := to_goal.normalized() * clampf(dist * 2.8, 0.0, 42.0) if dist > 0.25 else Vector3.ZERO
		desired_vel = goal_vel_m + pursuit
		var max_spd := 80.0 if dist > 16.0 else maxf(goal_vel_m.length() + 26.0, 54.0)
		if desired_vel.length() > max_spd:
			desired_vel = desired_vel.normalized() * max_spd

	# Prevent approaching aerial cars from flying directly across the player's current car deck.
	var is_player_on_me: bool = (_player_car != null and is_instance_valid(_player_car) and _player_car == car)
	if not holding_dock and _player_car != null and is_instance_valid(_player_car) and not is_player_on_me:
		var pxf: Transform3D = _player_car.curr_transform if "curr_transform" in _player_car else _player_car.global_transform
		var pm := pxf.origin / U
		var diff_xz := Vector2(pos_m.x - pm.x, pos_m.z - pm.z)
		var min_sep := 16.0
		if diff_xz.length() < min_sep and absf(pos_m.y - pm.y) < 10.0:
			var push_xz := diff_xz.normalized() if diff_xz.length_squared() > 1e-4 else Vector2(-goal_fwd.z, goal_fwd.x).normalized()
			desired_vel += Vector3(push_xz.x, 0.0, push_xz.y) * 42.0

	# Proactive car-to-car avoidance using taller boxes (includes CAR_PLAYER_HEADROOM_M above every deck)
	if not is_player_on_me:
		var my_h := _car_height_m(car)
		var my_half := _car_half_m(car)
		var my_fwd_cur := Vector3(-prev_xf.basis.z.x, 0.0, -prev_xf.basis.z.z)
		my_fwd_cur = my_fwd_cur.normalized() if my_fwd_cur.length_squared() > 1e-4 else goal_fwd
		var my_right_cur := Vector3(-my_fwd_cur.z, 0.0, my_fwd_cur.x)
		var car_avoid := Vector3.ZERO
		for oc in _collect_nearby_cars(pos_m, 28.0, car):
			var ob := _car_box_m(oc)
			if not _boxes_overlap_y(pos_m.y - my_h, pos_m.y + CAR_PLAYER_HEADROOM_M, float(ob["y_min"]), float(ob["y_max"])):
				continue
			var ov := _obb_overlap_xz(
				pos_m, my_right_cur, my_fwd_cur, my_half.x, my_half.y,
				ob["pos"], ob["rx"], ob["rz"], float(ob["hx"]), float(ob["hz"]), CAR_SEP_MARGIN_M + 2.0
			)
			if bool(ov["hit"]):
				var pvec: Vector3 = ov["push"]
				if pvec.length_squared() > 1e-4:
					car_avoid += pvec.normalized() * clampf(float(ov["pen"]) * 8.0, 6.0, 26.0)
				if not holding_dock and float(ov["pen"]) > 2.0:
					car_avoid.y = maxf(car_avoid.y, 12.0)
		if car_avoid.length_squared() > 0.25:
			desired_vel += car_avoid

	var probe_r := car_half.length() + 2.4
	var probe_dir := desired_vel.normalized() if desired_vel.length_squared() > 0.25 else goal_fwd
	var avoid := Vector3.ZERO
	var lift := 0.0
	for pd in [6.0, 14.0, 26.0, 44.0, 62.0]:
		var probe_d: float = float(pd)
		var pr: Vector3 = pos_m + probe_dir * probe_d
		for b in boxes:
			if not (b is Dictionary):
				continue
			if pr.y < float(b["y0"]) - 2.0 or pr.y > float(b["y1"]) + 2.5:
				continue
			var bx := float(b["cx"])
			var bz := float(b["cz"])
			var bhx := float(b["hx"]) + probe_r
			var bhz := float(b["hz"]) + probe_r
			if absf(pr.x - bx) < bhx and absf(pr.z - bz) < bhz:
				var away := Vector2(pos_m.x - bx, pos_m.z - bz)
				if away.length_squared() < 1e-4:
					away = Vector2(-probe_dir.z, probe_dir.x)
				var side_sign := 1.0 if Vector2(-probe_dir.z, probe_dir.x).dot(away) >= 0.0 else -1.0
				var tangent_steer := Vector3(-probe_dir.z, 0.0, probe_dir.x) * side_sign
				var radial := Vector3(away.x, 0.0, away.y).normalized()
				var weight: float = 1.0 - (probe_d / 75.0)
				avoid += (radial * 0.65 + tangent_steer * 0.85) * (46.0 * weight)
				if probe_d <= 22.0 and pr.y < float(b["y1"]) - 4.0:
					lift = maxf(lift, 14.0)
	# Also attract gently toward open corridor center when obstructed, preserving pursuit speed.
	if avoid.length_squared() > 1.0:
		var cor_rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
		var cor_pt: Vector3 = cor_rt.point_at(cor_rt.closest_s(pos_m))
		var to_cor := Vector3(cor_pt.x - pos_m.x, 0.0, cor_pt.z - pos_m.z)
		if to_cor.length_squared() > 4.0:
			avoid += to_cor.normalized() * 18.0
		var spd := desired_vel.length()
		var steered := desired_vel + avoid + Vector3(0.0, lift, 0.0)
		if steered.length_squared() > 0.01:
			desired_vel = steered.normalized() * spd

	vel_m = vel_m.move_toward(desired_vel, (88.0 if dist > 20.0 else 58.0) * dt)
	var raw_next_m := pos_m + vel_m * dt
	var next_m := _push_clear_of_buildings_m(raw_next_m, car_half.length() + 1.8, boxes)
	var push_diff := next_m - raw_next_m
	if push_diff.length_squared() > 0.01:
		# 撞墙推离后消去指向墙体的速度分量，沿建筑外立面平滑滑动，不再持续顶进楼里
		var n_out := Vector3(push_diff.x, 0.0, push_diff.z).normalized()
		if n_out.length_squared() > 0.5:
			var vn := vel_m.dot(n_out)
			if vn < 0.0:
				vel_m -= n_out * vn
	var fwd_goal := goal_fwd if dist < 18.0 else Vector3(vel_m.x, 0.0, vel_m.z)
	if fwd_goal.length_squared() < 0.04:
		fwd_goal = goal_fwd if goal_fwd.length_squared() > 0.04 else Vector3.RIGHT
	fwd_goal = fwd_goal.normalized()
	var prev_fwd := Vector3(-prev_xf.basis.z.x, 0.0, -prev_xf.basis.z.z).normalized()
	if prev_fwd.length_squared() < 0.04:
		prev_fwd = fwd_goal
	var steer_fwd := prev_fwd.slerp(fwd_goal, clampf(6.5 * dt, 0.0, 1.0)).normalized()
	var car_sep := _push_clear_of_cars_m(car, next_m, steer_fwd, boxes, not holding_dock)
	var sep_pos: Vector3 = car_sep["pos"]
	if sep_pos.distance_squared_to(next_m) > 1e-4:
		next_m = _push_clear_of_buildings_m(sep_pos, car_half.length() + 1.8, boxes)
		var cpush: Vector3 = car_sep["push_xz"]
		if cpush.length_squared() > 1e-4:
			var cn := Vector3(cpush.x, 0.0, cpush.z).normalized()
			var cvn := vel_m.dot(cn)
			if cvn < 0.0:
				vel_m -= cn * cvn
	car.set_meta("pilot_vel_m", vel_m)
	var right_v := Vector3(-steer_fwd.z, 0.0, steer_fwd.x)
	var bank := clampf(right_v.dot(vel_m - goal_vel_m) * 0.008, -0.07, 0.07)
	var basis := Basis.looking_at(steer_fwd, Vector3.UP) * Basis(Vector3(0, 0, 1), bank)
	var bob := sin(_convoy_time * 1.5 + float(car.get_instance_id() % 97)) * 0.08
	var next_xf := Transform3D(basis, (next_m + Vector3(0.0, bob * 0.15, 0.0)) * U)
	car.set_motion(next_xf, prev_xf, dt)


func _stream_speed_for_car(car: Node3D) -> float:
	if car.has_meta("cruise_speed_m"):
		return float(car.get_meta("cruise_speed_m"))
	var d_anchor = car.get_meta("dock_anchor", null)
	if d_anchor != null and is_instance_valid(d_anchor) and d_anchor != car and "world_velocity" in d_anchor:
		var spd := Vector2((d_anchor.world_velocity as Vector3).x, (d_anchor.world_velocity as Vector3).z).length() / U
		if spd >= 18.0:
			return clampf(spd, 29.0, 35.0)
	return CRUISE_LOOP


func _cruise_smoothly_along_corridor(car: Node3D, dt: float) -> void:
	var pos_m: Vector3 = car.curr_transform.origin / U
	var rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
	var cur_s: float = rt.closest_s(pos_m)
	var cur_sm: Dictionary = rt.sample_at(cur_s)
	var cur_tan := Vector3(cur_sm["tangent"].x, 0.0, cur_sm["tangent"].z).normalized()
	if cur_tan.length_squared() < 1e-4:
		cur_tan = Vector3.RIGHT
	var cur_right := Vector3(-cur_tan.z, 0.0, cur_tan.x).normalized()
	var lat_m: float
	if car.has_meta("cruise_lat_m"):
		lat_m = clampf(float(car.get_meta("cruise_lat_m")), -CORRIDOR_MAX_LAT_M, CORRIDOR_MAX_LAT_M)
	else:
		lat_m = clampf((pos_m - (cur_sm["pos"] as Vector3)).dot(cur_right), -CORRIDOR_MAX_LAT_M, CORRIDOR_MAX_LAT_M)
		car.set_meta("cruise_lat_m", lat_m)
	var y_off_m: float
	if car.has_meta("cruise_y_off_m"):
		y_off_m = float(car.get_meta("cruise_y_off_m"))
	else:
		y_off_m = clampf(pos_m.y - (cur_sm["pos"] as Vector3).y, -4.0, 8.0)
		car.set_meta("cruise_y_off_m", y_off_m)
	var spd := _stream_speed_for_car(car)
	car.set_meta("cruise_speed_m", spd)
	var look_s: float = fposmod(cur_s + 40.0, rt.total_length) if rt.closed else minf(rt.total_length, cur_s + 40.0)
	var sm: Dictionary = rt.sample_at(look_s)
	var tang := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if tang.length_squared() < 1e-4:
		tang = cur_tan
	var rgt := Vector3(-tang.z, 0.0, tang.x).normalized()
	var goal_m := (sm["pos"] as Vector3) + rgt * lat_m + Vector3(0.0, y_off_m, 0.0)
	var car_half_m: Vector2 = car.deck_half_m if "deck_half_m" in car else Vector2(4.2, 6.7)
	var boxes := _get_city_boxes_m(pos_m, 85.0)
	var car_r := car_half_m.length() + 1.4
	# Proactive building check ahead: if cruising toward a building, switch lane into an open corridor gap!
	var probe_a := pos_m + cur_tan * 20.0
	var probe_b := pos_m + cur_tan * 38.0
	if (not _is_spot_clear_m(probe_a, car_r, boxes)) or (not _is_spot_clear_m(probe_b, car_r, boxes)) or (not _is_spot_clear_m(goal_m, car_r, boxes)):
		var gap := _find_corridor_gap_m(pos_m, car_half_m, _escorts, car, _car_height_m(car))
		lat_m = float(gap["lat"])
		y_off_m = float(gap["y_off"])
		car.set_meta("cruise_lat_m", lat_m)
		car.set_meta("cruise_y_off_m", y_off_m)
		goal_m = (sm["pos"] as Vector3) + rgt * lat_m + Vector3(0.0, y_off_m, 0.0)
	_step_aerial_car(car, goal_m, tang * spd, tang, dt, true)


func _hold_docked_relative(car: Node3D, dt: float) -> bool:
	var d_anchor = car.get_meta("dock_anchor", null)
	if d_anchor == null or not is_instance_valid(d_anchor) or d_anchor == car:
		return false
	var d_local: Vector3 = car.get_meta("dock_rel_m", Vector3.ZERO)
	var axf: Transform3D = d_anchor.curr_transform if "curr_transform" in d_anchor else d_anchor.global_transform
	var apos_m := axf.origin / U
	if (car.curr_transform.origin / U).distance_to(apos_m) > 36.0:
		return false
	var afwd := Vector3(-axf.basis.z.x, 0.0, -axf.basis.z.z).normalized()
	if afwd.length_squared() < 1e-4:
		afwd = Vector3.RIGHT
	var aright := Vector3(-afwd.z, 0.0, afwd.x).normalized()
	var avel_m: Vector3 = (d_anchor.world_velocity / U) if "world_velocity" in d_anchor else afwd * CRUISE_LOOP
	var hold_goal_m := apos_m + aright * d_local.x + Vector3(0.0, d_local.y, 0.0) + afwd * d_local.z
	var car_half_m: Vector2 = car.deck_half_m if "deck_half_m" in car else Vector2(4.2, 6.7)
	var cf := _corridor_frame_m(hold_goal_m)
	var boxes := _get_city_boxes_m(hold_goal_m, 75.0)
	var car_r := car_half_m.length() + 1.4
	var probe_ahead := hold_goal_m + afwd * 24.0
	if absf(float(cf["lat"])) > CORRIDOR_MAX_LAT_M or (not _is_spot_clear_m(hold_goal_m, car_r, boxes)) or (not _is_spot_clear_m(probe_ahead, car_r, boxes)):
		# Lane-change into an open gap inside the traffic corridor so holding dock never clips a building
		var gap := _find_corridor_gap_m(hold_goal_m, car_half_m, _escorts, car, _car_height_m(car))
		hold_goal_m = gap["pos"]
		var new_rel := hold_goal_m - apos_m
		car.set_meta("dock_rel_m", Vector3(new_rel.dot(aright), new_rel.y, new_rel.dot(afwd)))
	_step_aerial_car(car, hold_goal_m, avel_m, afwd, dt, true)
	return true


func _is_player_airborne() -> bool:
	var player = _ctx.get("player")
	if player == null or not is_instance_valid(player):
		return false
	var rig = player.get("rig")
	if rig != null and is_instance_valid(rig):
		var js := String(rig.get("jump_state"))
		if js == "AIR" or js == "TAKEOFF":
			return true
	return _player_car == null or not is_instance_valid(_player_car)


func _escort_has_living_enemies(car: Node3D) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	var level = _ctx.get("level")
	if level != null and is_instance_valid(level):
		var waves = level.get("waves")
		if waves != null and is_instance_valid(waves) and waves.has_method("get_all_wave_enemies"):
			var we = waves.get_all_wave_enemies()
			if we is Array:
				for e in we:
					if e == null or not is_instance_valid(e) or not bool(e.get("alive")):
						continue
					if e.get_meta(&"deck", null) == car or e.get_meta(&"home_deck", null) == car:
						return true
		for key in ["enemies", "archers"]:
			var arr = level.get(key)
			if arr is Array:
				for e in arr:
					if e == null or not is_instance_valid(e) or not bool(e.get("alive")):
						continue
					if e.get_meta(&"deck", null) == car or e.get_meta(&"home_deck", null) == car:
						return true
	return false


func _is_escort_empty(car: Node3D) -> bool:
	if _escort_has_living_enemies(car):
		car.set_meta("had_enemies", true)
		return false
	return bool(car.get_meta("had_enemies", false)) or bool(car.get_meta(&"waves_claimed", false))


func _step_retiring_escort(car: Node3D, dt: float) -> void:
	var rt_t: float = float(car.get_meta("escort_retire_t", 0.0)) + dt
	car.set_meta("escort_retire_t", rt_t)
	var pos_m: Vector3 = car.curr_transform.origin / U
	var cf := _corridor_frame_m(pos_m)
	var rt: RefCounted = cf["rt"]
	var cur_s: float = float(cf["s"])
	var cur_tan: Vector3 = cf["fwd"]
	var cur_spd: float
	if car.has_meta("retire_speed_m"):
		cur_spd = float(car.get_meta("retire_speed_m"))
	else:
		var vel_v: Vector3 = car.get_meta("pilot_vel_m", cur_tan * CRUISE_LOOP)
		cur_spd = maxf(Vector2(vel_v.x, vel_v.z).length(), 14.0)
	cur_spd = maxf(ESCORT_RETIRE_MIN_SPEED_MPS, cur_spd - ESCORT_RETIRE_DECEL_MPS2 * dt)
	car.set_meta("retire_speed_m", cur_spd)
	var target_lat: float
	if car.has_meta("retire_lat_m"):
		target_lat = float(car.get_meta("retire_lat_m"))
	else:
		target_lat = CORRIDOR_MAX_LAT_M if float(cf["lat"]) >= 0.0 else -CORRIDOR_MAX_LAT_M
		car.set_meta("retire_lat_m", target_lat)
	var look_s: float = fposmod(cur_s + 24.0, rt.total_length) if rt.closed else minf(rt.total_length, cur_s + 24.0)
	var sm: Dictionary = rt.sample_at(look_s)
	var tang := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if tang.length_squared() < 1e-4:
		tang = cur_tan
	var rgt := Vector3(-tang.z, 0.0, tang.x).normalized()
	var y_off: float = clampf(float(cf["y_off"]), -4.0, 6.0)
	var goal_m: Vector3 = (sm["pos"] as Vector3) + rgt * target_lat + Vector3(0.0, y_off, 0.0)
	_step_aerial_car(car, goal_m, tang * cur_spd, tang, dt, true)

	var ppos := _player_pos()
	var ref_m := ppos / U if ppos != Vector3.INF else Vector3.INF
	if ref_m == Vector3.INF:
		var anc := _get_anchor_car()
		if anc != null and is_instance_valid(anc):
			ref_m = anc.curr_transform.origin / U
	var dist_m: float = (car.curr_transform.origin / U).distance_to(ref_m) if ref_m != Vector3.INF else 999.0
	if (rt_t >= ESCORT_RETIRE_MIN_TIME and dist_m >= ESCORT_RETIRE_HIDE_DIST_M) \
			or (rt_t >= ESCORT_RETIRE_MAX_TIME and dist_m >= 40.0):
		car.visible = false
		car.set_meta("retiring_escort", false)
		car.set_meta("retired_escort", true)


func _update_escorts(dt: float) -> void:
	if _escorts.is_empty():
		return
	var pcar: Node3D = _player_car
	var player_airborne := _is_player_airborne()
	var player_grounded := (not player_airborne) and (pcar != null and is_instance_valid(pcar))
	for i in _escorts.size():
		var car = _escorts[i]
		if car == null or not is_instance_valid(car) or not car.visible:
			continue
		var is_empty := _is_escort_empty(car)
		var is_retiring := bool(car.get_meta("retiring_escort", false))
		if is_retiring:
			# 如果玩家又落到了这辆车上，或者它上面重新刷了活敌人，则取消退场
			if pcar == car or not is_empty:
				car.set_meta("retiring_escort", false)
				car.remove_meta("escort_retire_t")
				car.remove_meta("retire_speed_m")
				car.remove_meta("retire_lat_m")
				car.set_engine(0.85)
			else:
				_step_retiring_escort(car, dt)
				continue
		elif is_empty and player_grounded and pcar != car:
			# 规则：当前警车是空的，且玩家不在上面，且玩家落在某个车的地面上而非在空中 -> 减速退出车流
			car.set_meta("retiring_escort", true)
			car.set_meta("escort_retire_t", 0.0)
			car.remove_meta("retire_speed_m")
			car.remove_meta("retire_lat_m")
			car.set_meta("docked", false)
			car.remove_meta("dock_anchor")
			car.remove_meta("dock_rel_m")
			car.set_engine(0.28)
			_step_retiring_escort(car, dt)
			continue
		var player_on_other: bool = player_grounded and pcar != car
		# Rule: Whenever the player is airborne, ALL police cars stay relatively stationary
		# with the traffic stream. Only when the player has landed on a different car (pcar != car)
		# does this police car perform pathfinding movement.
		if player_airborne or not player_on_other:
			if _hold_docked_relative(car, dt):
				continue
			_cruise_smoothly_along_corridor(car, dt)
			continue
		var target_anchor: Node3D = pcar
		if target_anchor == null or not is_instance_valid(target_anchor):
			_cruise_smoothly_along_corridor(car, dt)
			continue
		var axf: Transform3D = target_anchor.curr_transform if "curr_transform" in target_anchor else target_anchor.global_transform
		var apos_m := axf.origin / U
		if bool(car.get_meta("docked", false)) and car.get_meta("dock_anchor", null) == target_anchor:
			if (car.curr_transform.origin / U).distance_to(apos_m) <= 26.0 and _hold_docked_relative(car, dt):
				continue
			car.set_meta("docked", false)
		car.remove_meta("cruise_lat_m")
		car.remove_meta("cruise_y_off_m")
		car.remove_meta("cruise_speed_m")
		var afwd := Vector3(-axf.basis.z.x, 0.0, -axf.basis.z.z).normalized()
		if afwd.length_squared() < 1e-4:
			afwd = Vector3.RIGHT
		var avel_u: Vector3 = target_anchor.world_velocity if "world_velocity" in target_anchor else (afwd * CRUISE_LOOP * U)
		var avel_m := avel_u / U
		var pref_side := float(car.get_meta("escort_side", -1.0 if i % 2 == 0 else 1.0))
		var z_off := float(car.get_meta("escort_z_off", float(i / 2) * 14.0))
		var avoid_list: Array = []
		for j in i:
			if is_instance_valid(_escorts[j]) and _escorts[j].visible:
				avoid_list.append(_escorts[j])
		if _target_car != null and is_instance_valid(_target_car):
			avoid_list.append(_target_car)
		var goal_m := _pick_clear_dock_m(target_anchor, pref_side, z_off, _car_half_m(car), avoid_list, car)
		_step_aerial_car(car, goal_m, avel_m, afwd, dt)
		if (car.curr_transform.origin / U).distance_to(goal_m) < 2.5:
			var aright := Vector3(-afwd.z, 0.0, afwd.x).normalized()
			var rel_w: Vector3 = (car.curr_transform.origin / U) - apos_m
			car.set_meta("docked", true)
			car.set_meta("ever_docked", true)
			car.set_meta("dock_anchor", target_anchor)
			car.set_meta("dock_rel_m", Vector3(rel_w.dot(aright), rel_w.y, rel_w.dot(afwd)))
			car.set_meta("cruise_speed_m", clampf(avel_m.length(), 29.0, 35.0))


# ================================================================== anchor tracking (compat)
func _update_convoy(_dt: float) -> void:
	_convoy_frame_prev = _convoy_frame_curr
	var anchor := _get_anchor_car()
	if anchor != null and is_instance_valid(anchor):
		var xf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
		_convoy_frame_curr = xf
		var pos_m := xf.origin / U
		if pos_m.z > 3020.0:
			_convoy_route_kind = "loop"
			_convoy_route = _routes["loop"]
			_convoy_on_loop = true
			_convoy_target_speed = CRUISE_LOOP
		else:
			_convoy_route_kind = "lower"
			_convoy_route = _routes["lower"]
			_convoy_on_loop = false
			_convoy_target_speed = CRUISE_LOWER
		_convoy_s = _convoy_route.closest_s(pos_m)
		var wvel: Vector3 = anchor.world_velocity if "world_velocity" in anchor else Vector3.ZERO
		_convoy_speed = Vector2(wvel.x, wvel.z).length() / U
		if _convoy_speed < 5.0:
			_convoy_speed = _convoy_target_speed
	if _snap_frame or _first_frame:
		_convoy_frame_prev = _convoy_frame_curr
		_snap_frame = false
	_first_frame = false
	if _target_spawn_pending and can_spawn_target():
		_target_spawn_pending = false
		spawn_target_car()


func _place_in_frame(car: Node3D, prev_frame: Transform3D, curr_frame: Transform3D) -> void:
	var slot_xf := Transform3D(Basis.IDENTITY, car.slot * U)
	var prev := prev_frame * slot_xf
	var curr := curr_frame * slot_xf
	car.set_motion(curr, prev, _step_dt)


func _clear_car_motion() -> void:
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if car.get("world_velocity") != null:
			car.set("world_velocity", Vector3.ZERO)
		if car.get("step_delta") != null:
			car.set("step_delta", Vector3.ZERO)
		if car.get("yaw_delta") != null:
			car.set("yaw_delta", 0.0)
	_update_platforms()


func _advance_slots(dt: float) -> void:
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if not car.has_meta("slot_target"):
			continue
		var dst: Vector3 = car.get_meta("slot_target")
		var speed: float = float(car.get_meta("slot_speed", 24.0))
		car.slot = car.slot.move_toward(dst, speed * dt)
		if car.slot.distance_to(dst) < 0.05:
			car.slot = dst
			car.remove_meta("slot_target")
			car.remove_meta("slot_speed")


func _convoy_end_z() -> float:
	var z := 0.0
	for car in _convoy:
		z = maxf(z, car.slot.z + car.deck_half_m.y)
	return z


# ================================================================== target group
func _update_target_group(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	_target_frame_prev = _target_frame_curr
	match _target_state:
		"lane":
			_update_target_lane(dt)
		"high":
			_update_target_high(dt)
		"transition":
			_update_target_transition(dt)
		"ascent":
			_update_target_ascent(dt)
		"arrived":
			_update_target_arrived(dt)
		"return":
			_update_target_return(dt)
		_:
			pass

	if _target_snap:
		_target_frame_prev = _target_frame_curr
		_target_snap = false

	# Place or aerially steer the target and its final-wave satellites.
	if _target_state == "lane":
		var air := _is_player_airborne()
		# Target car either docks dynamically beside player's car or cruises loop once boarded.
		for i in range(_target_wave.size()):
			var wcar: Node3D = _target_wave[i]
			if not is_instance_valid(wcar):
				continue
			if air or _player_car == wcar:
				if _hold_docked_relative(wcar, dt):
					continue
				_cruise_smoothly_along_corridor(wcar, dt)
				continue
			var pref_s := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
			var wgoal_m := _pick_clear_dock_m(_target_car, pref_s, 14.0 if i == 2 else 0.0, _car_half_m(wcar), [_target_car], wcar)
			var tfwd := Vector3(-_target_frame_curr.basis.z.x, 0.0, -_target_frame_curr.basis.z.z).normalized()
			var tvel_m: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else tfwd * CRUISE_LOOP
			_step_aerial_car(wcar, wgoal_m, tvel_m, tfwd, dt)
	else:
		# High loop / transition / ascent: _target_car owns _target_frame_curr; wave escorts steer around buildings!
		_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
		var tfwd := Vector3(-_target_frame_curr.basis.z.x, 0.0, -_target_frame_curr.basis.z.z).normalized()
		var tvel_m: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else tfwd * 16.0
		var avoid: Array = [_target_car]
		for i in range(_target_wave.size()):
			var wcar2: Node3D = _target_wave[i]
			if not is_instance_valid(wcar2):
				continue
			var pside := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
			var zoff := 0.0 if i < 2 else 18.0
			var wgoal2 := _pick_clear_dock_m(_target_car, pside, zoff, _car_half_m(wcar2), avoid, wcar2)
			_step_aerial_car(wcar2, wgoal2, tvel_m, tfwd, dt)
			avoid.append(wcar2)


func _update_target_lane(dt: float) -> void:
	var pcar: Node3D = _player_car
	var player_airborne := _is_player_airborne()
	var player_grounded := (not player_airborne) and (pcar != null and is_instance_valid(pcar))
	var player_on_other: bool = player_grounded and pcar != _target_car
	if player_airborne or not player_on_other:
		if not _hold_docked_relative(_target_car, dt):
			_cruise_smoothly_along_corridor(_target_car, dt)
		_target_frame_curr = _target_car.curr_transform
		var pos_m: Vector3 = _target_car.curr_transform.origin / U
		var rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
		_target_s = rt.closest_s(pos_m)
		return
	var target_anchor: Node3D = pcar if player_on_other else _get_anchor_car()
	if target_anchor != null and is_instance_valid(target_anchor):
		var axf: Transform3D = target_anchor.curr_transform if "curr_transform" in target_anchor else target_anchor.global_transform
		var apos_m := axf.origin / U
		if bool(_target_car.get_meta("docked", false)) and _target_car.get_meta("dock_anchor", null) == target_anchor:
			if (_target_car.curr_transform.origin / U).distance_to(apos_m) <= 26.0 and _hold_docked_relative(_target_car, dt):
				_target_frame_curr = _target_car.curr_transform
				return
			_target_car.set_meta("docked", false)
		_target_car.remove_meta("cruise_lat_m")
		_target_car.remove_meta("cruise_y_off_m")
		_target_car.remove_meta("cruise_speed_m")
		var afwd := Vector3(-axf.basis.z.x, 0.0, -axf.basis.z.z).normalized()
		if afwd.length_squared() < 1e-4:
			afwd = Vector3.RIGHT
		var avel_m: Vector3 = (target_anchor.world_velocity / U) if "world_velocity" in target_anchor else afwd * CRUISE_LOOP
		var pref_s := 1.0 if _target_lane_m >= 0.0 else -1.0
		var goal_m := _pick_clear_dock_m(target_anchor, pref_s, 0.0, _car_half_m(_target_car), _escorts, _target_car)
		_step_aerial_car(_target_car, goal_m, avel_m, afwd, dt)
		if (_target_car.curr_transform.origin / U).distance_to(goal_m) < 5.5:
			var aright := Vector3(-afwd.z, 0.0, afwd.x).normalized()
			var rel_w: Vector3 = (_target_car.curr_transform.origin / U) - apos_m
			_target_car.set_meta("docked", true)
			_target_car.set_meta("ever_docked", true)
			_target_car.set_meta("dock_anchor", target_anchor)
			_target_car.set_meta("dock_rel_m", Vector3(rel_w.dot(aright), rel_w.y, rel_w.dot(afwd)))
			_target_car.set_meta("cruise_speed_m", clampf(avel_m.length(), 29.0, 35.0))
		_target_frame_curr = _target_car.curr_transform
		return
	var route: RefCounted = _routes["loop"]
	_target_s = fposmod(_target_s + 30.0 * dt, route.total_length)
	var sm2: Dictionary = route.sample_at(_target_s)
	var basis := _clamped_pitch_basis(sm2["tangent"], MAX_CLIMB_PITCH_DEG, 0.0)
	_target_frame_curr = Transform3D(basis, sm2["pos"] * U)
	_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)


func _update_target_return(dt: float) -> void:
	_update_target_lane(dt)
	var lane := _target_frame_curr
	_target_return_t += dt
	var w := smoothstep(0.0, 1.0, clampf(_target_return_t / _target_return_dur, 0.0, 1.0))
	_target_frame_curr = _target_return_from.interpolate_with(lane, w)
	if w >= 0.999:
		_target_state = "lane"
		_target_snap = true


func _clamped_pitch_basis(fwd: Vector3, max_pitch_deg := MAX_CLIMB_PITCH_DEG, bank_rad := 0.0) -> Basis:
	var flat := Vector2(fwd.x, fwd.z)
	var h_len := flat.length()
	if h_len < 1e-4:
		flat = Vector2(0.0, 1.0)
		h_len = 1.0
	var raw_pitch := atan2(fwd.y, h_len)
	var max_rad := deg_to_rad(max_pitch_deg)
	var clamped_pitch := clampf(raw_pitch, -max_rad, max_rad)
	var h_dir := flat / h_len
	var cp := cos(clamped_pitch)
	var sp := sin(clamped_pitch)
	var clamped_fwd := Vector3(h_dir.x * cp, sp, h_dir.y * cp).normalized()
	var basis := Basis.looking_at(clamped_fwd, Vector3.UP)
	if absf(bank_rad) > 1e-5:
		var max_bank := deg_to_rad(10.0)
		basis = basis * Basis(Vector3(0, 0, 1), clampf(bank_rad, -max_bank, max_bank))
	return basis


func _update_target_high(dt: float) -> void:
	_target_s += 14.0 * dt
	var route: RefCounted = _routes["target"]
	_target_s = fposmod(_target_s, route.total_length)
	var sm: Dictionary = route.sample_at(_target_s)
	var bank := clampf(-float(sm["curvature"]) * 196.0 * 0.010, -0.06, 0.06)
	var basis := _clamped_pitch_basis(sm["tangent"], MAX_CLIMB_PITCH_DEG, bank)
	if _target_blend_t < _target_blend_dur:
		_target_blend_t += dt
		basis = _target_blend_from.slerp(basis, smoothstep(0.0, 1.0, _target_blend_t / _target_blend_dur))
	var bob := sin(_convoy_time * 1.4 + 2.0) * 0.12
	var right := Vector3(-float(sm["tangent"].z), 0.0, float(sm["tangent"].x))
	if right.length_squared() > 1e-6:
		right = right.normalized()
	var hi_pos_m: Vector3 = sm["pos"] + right * _target_lane_m + Vector3(0, bob, 0)
	if _target_car != null and is_instance_valid(_target_car):
		hi_pos_m = _push_clear_of_buildings_m(hi_pos_m, _target_car.deck_half_m.length() + 2.0, _get_city_boxes_m(hi_pos_m, 80.0))
	_target_frame_curr = Transform3D(basis, hi_pos_m * U)


func _update_target_transition(dt: float) -> void:
	_target_transition_t += dt
	var t := clampf(_target_transition_t / _target_transition_dur, 0.0, 1.0)
	var e := smoothstep(0.0, 1.0, t)
	var sm: Dictionary = _target_transition.sample_at(e * _target_transition.total_length)
	var basis := _clamped_pitch_basis(sm["tangent"], MAX_CLIMB_PITCH_DEG, 0.035)
	var tr_pos_m: Vector3 = sm["pos"]
	if _target_car != null and is_instance_valid(_target_car):
		tr_pos_m = _push_clear_of_buildings_m(tr_pos_m, _target_car.deck_half_m.length() + 2.0, _get_city_boxes_m(tr_pos_m, 80.0))
	_target_frame_curr = Transform3D(basis, tr_pos_m * U)
	if t >= 1.0:
		_target_state = "high"
		_target_route_kind = "high"
		_target_s = _routes["target"].closest_s(_target_frame_curr.origin / U)
		_target_blend_from = _target_frame_curr.basis
		_target_blend_t = 0.0
		_target_blend_dur = 0.6
		_target_snap = true


func _update_target_ascent(dt: float) -> void:
	_target_ascent_t += dt
	var t := clampf(_target_ascent_t / _target_ascent_dur, 0.0, 1.0)
	var e := smoothstep(0.0, 1.0, t)
	var sm: Dictionary = _target_ascent.sample_at(e * _target_ascent.total_length)
	var fwd: Vector3 = sm["tangent"]
	var bank := sin(_convoy_time * 0.8) * 0.02
	var basis := _clamped_pitch_basis(fwd, MAX_CLIMB_PITCH_DEG, bank)
	basis = basis.slerp(_target_landing.basis, smoothstep(0.86, 0.99, t))
	var pos_m: Vector3 = sm["pos"]
	if is_instance_valid(_target_car):
		_target_car.set_headlight_beam_strength(1.0 - smoothstep(0.90, 0.975, t))
	if pos_m.y < 528.0 and _target_car != null and is_instance_valid(_target_car):
		pos_m = _push_clear_of_buildings_m(pos_m, _target_car.deck_half_m.length() + 2.0, _get_city_boxes_m(pos_m, 80.0))
	_target_frame_curr = Transform3D(basis, pos_m * U)
	if t >= 1.0:
		_target_state = "arrived"
		_target_frame_curr = _target_landing
		_target_snap = true
		if _target_car.has_method("set_engine"):
			_target_car.set_engine(0.35)
		for c in _target_wave:
			if is_instance_valid(c):
				c.set_engine(0.28)
		target_arrived.emit(_target_car)
		print("[traffic] target arrived at tower landing %s" % str(_target_landing.origin / U))


func _update_target_arrived(dt: float) -> void:
	var bob := sin(_convoy_time * 1.2) * 0.06
	_target_frame_curr = Transform3D(_target_landing.basis, _target_landing.origin + Vector3(0, bob * U, 0))


# ================================================================== boarding
func prepare_boarding() -> void:
	if not _built:
		return
	if _player_on_convoy():
		_boarding_done = true
		return
	if _boarding and not _boarding_done:
		# Already armed: do not jump the convoy back to the start.
		return
	_boarding = true
	_boarding_done = false
	_boarding_lift_target = BOARD_LIFT_M
	_convoy_target_speed = BOARD_SPEED
	_convoy_speed = BOARD_SPEED
	_convoy_route_kind = "lower"
	_convoy_route = _routes["lower"]
	_convoy_on_loop = false
	_convoy_s = _boarding_start_s
	_boarding_dir = 1.0
	_boarding_pause = 0.0
	_snap_frame = true
	for car in _convoy:
		car.set_boarding(car == _convoy[0])
		car.set_engine(0.9)
	boarding_started.emit()
	print("[traffic] boarding pass armed at x=%.0fm, deck y=%.0fm (C edge 77m)" % [
		_convoy_route.sample_at(_convoy_s)["pos"].x, 62.0 + _boarding_lift_target])


func notify_boarding() -> void:
	_on_boarded()


func release_boarding() -> void:
	if _boarding:
		_on_boarded()


func _update_boarding(_dt: float) -> void:
	if not _boarding:
		return
	if _player_car != null and is_instance_valid(_player_car):
		_on_boarded()
		return


func _update_phase_safety(dt: float) -> void:
	if _player_car == null or not is_instance_valid(_player_car):
		_boarding_grace = 0.0
		return
	_boarding_grace += dt
	if _boarding_grace < 0.35:
		return
	var level = _ctx.get("level")
	if level != null and level.has_method("current_phase") and level.has_method("set_phase"):
		if String(level.current_phase()) in ["parking", "roof_c"]:
			level.set_phase("river_wave")


func _on_boarded() -> void:
	if not _boarding:
		return
	_boarding = false
	_boarding_done = true
	_boarding_lift_target = 0.0
	_convoy_target_speed = CRUISE_LOOP if _convoy_on_loop else CRUISE_LOWER
	for car in _convoy:
		car.set_boarding(false)
		car.set_engine(0.75)
	_checkpoint_keys.erase("river_wave")
	_checkpoint_timer = 0.0
	boarded.emit(_player_car)
	print("[traffic] player boarded convoy at t=%.1fs" % _time)


func _retire_supplements() -> void:
	if _supplements.is_empty():
		return
	if _player_car != null and _supplements.has(_player_car):
		return
	for car in _supplements:
		if not is_instance_valid(car):
			continue
		_convoy.erase(car)
		car.group = "retired"
		car.set_boarding(false)
		car.set_engine(0.55)
		car.set_meta("retire_t", 0.0)
		_retiring.append(car)
	_supplements.clear()
	_rebuild_convoy_slots()
	print("[traffic] boarding supplements peeled off (%d main cars remain)" % _convoy.size())


func _update_retiring(dt: float) -> void:
	if _retiring.is_empty():
		return
	for car in _retiring.duplicate():
		if not is_instance_valid(car):
			_retiring.erase(car)
			continue
		var t: float = float(car.get_meta("retire_t", 0.0)) + dt
		car.set_meta("retire_t", t)
		var xf: Transform3D = car.curr_transform
		var target := Transform3D(xf.basis, xf.origin + Vector3(0.0, 7.0 * U * dt, 3.0 * U * dt))
		car.set_motion(target, target)
		if t > 3.2:
			_cars.erase(car)
			_retiring.erase(car)
			car.queue_free()


# ================================================================== waves
func spawn_escort_police(kind := "police") -> Node3D:
	if not _built:
		return null
	var vehicle_kind := "police"
	var placement := "parallel"
	if kind in ["police", "truck", "sedan", "luxury"]:
		vehicle_kind = kind
	else:
		placement = kind
	var lane_sign := -1.0 if _escort_serial % 2 == 0 else 1.0
	var z_off := float(floori(float(_escort_serial) * 0.5)) * 14.0
	_escort_serial += 1
	var car = _spawn_car(vehicle_kind, "escort", 1.35 if vehicle_kind == "police" else 1.0)
	car.set_meta("escort_side", lane_sign)
	car.set_meta("escort_z_off", z_off)
	var anchor := _get_anchor_car()
	var pos_m := Vector3(0.0, 82.0, 1900.0)
	var fwd := Vector3.RIGHT
	if anchor != null and is_instance_valid(anchor):
		var axf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
		var apos := axf.origin / U
		var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
		var as_m: float = rt.closest_s(apos)
		var spawn_back := 55.0
		var back_s: float = fposmod(as_m - spawn_back, rt.total_length) if rt.closed else maxf(0.0, as_m - spawn_back)
		var sm: Dictionary = rt.sample_at(back_s)
		fwd = Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
		if fwd.length_squared() < 1e-4:
			fwd = Vector3.RIGHT
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		# Near the riverfront (z < 2100), prefer the open river side (+right) so the escort
		# never spawns behind downtown buildings and catches up promptly during river crossing.
		var side_eff := 1.0 if apos.z < 2100.0 else lane_sign
		car.set_meta("escort_side", side_eff)
		pos_m = sm["pos"] + right * (side_eff * 12.0) + Vector3(0.0, 8.0, 0.0)
		if placement == "ahead":
			pos_m = apos + fwd * 65.0 + Vector3(0.0, 10.0, 0.0)
		pos_m = _push_clear_of_buildings_m(pos_m, car.deck_half_m.length() + 2.5, _get_city_boxes_m(pos_m, 75.0))
	var spawn_xf := Transform3D(Basis.looking_at(fwd, Vector3.UP), pos_m * U)
	car.set_motion(spawn_xf, spawn_xf, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", fwd * 76.0)
	car.set_meta("docked", false)
	car.set_meta("ever_docked", false)
	car.remove_meta("dock_anchor")
	car.remove_meta("dock_rel_m")
	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")
	car.remove_meta("had_enemies")
	car.remove_meta("retiring_escort")
	car.remove_meta("retired_escort")
	car.remove_meta("escort_retire_t")
	car.remove_meta("retire_speed_m")
	car.remove_meta("retire_lat_m")
	car.set_engine(0.85)
	_escorts.append(car)
	car.visible = true
	return car


func spawn_target_car(force := false) -> Node3D:
	if not _built:
		return null
	if _target_car != null and is_instance_valid(_target_car):
		return _target_car
	if not force and not can_spawn_target():
		_target_spawn_pending = true
		print("[traffic] target spawn deferred until upper city (main z=%.0fm)" % get_main_car_z_m())
		return null
	var car = _spawn_car("police_car", "target", CarScript.TARGET_POLICE_SCALE, true)
	car.is_target = true
	car.set_target(true)
	car.set_alert_color(Color(0.05, 0.35, 1.0))
	car.set_engine(0.85)
	car.car_id = "target"
	car.apply_marker_palette()
	_target_car = car
	_target_wave.clear()
	_target_rel_slots = [Vector3.ZERO]
	_target_state = "lane"
	_target_lane_m = 12.0
	var anchor := _get_anchor_car()
	var spawn_m := Vector3(0.0, 64.0, 3200.0)
	var fwd := Vector3.RIGHT
	if anchor != null and is_instance_valid(anchor):
		var axf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
		var apos := axf.origin / U
		fwd = Vector3(-axf.basis.z.x, 0.0, -axf.basis.z.z).normalized()
		if fwd.length_squared() < 1e-4:
			fwd = Vector3.RIGHT
		if force:
			spawn_m = _pick_clear_dock_m(anchor, 1.0, 0.0, _car_half_m(car), _escorts, car)
		else:
			var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
			var back_s := fposmod(rt.closest_s(apos) - 105.0, rt.total_length) if rt.closed else maxf(0.0, rt.closest_s(apos) - 105.0)
			var sm: Dictionary = rt.sample_at(back_s)
			fwd = Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
			var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
			spawn_m = _push_clear_of_buildings_m(sm["pos"] + right * 14.0 + Vector3(0, 18, 0), car.deck_half_m.length() + 2.5, _get_city_boxes_m(sm["pos"], 75.0))
	_target_frame_curr = Transform3D(Basis.looking_at(fwd, Vector3.UP), spawn_m * U)
	_target_frame_prev = _target_frame_curr
	car.set_motion(_target_frame_curr, _target_frame_curr, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", fwd * CRUISE_LOOP)
	car.set_meta("docked", false)
	car.set_meta("ever_docked", false)
	car.remove_meta("dock_anchor")
	car.remove_meta("dock_rel_m")
	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")
	car.remove_meta("retiring_escort")
	car.remove_meta("retired_escort")
	car.remove_meta("escort_retire_t")
	car.remove_meta("retire_speed_m")
	car.remove_meta("retire_lat_m")
	car.set_engine(0.85)
	car.visible = true
	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")
	_target_route_kind = "loop" if spawn_m.z > 3020.0 else "lower"
	_target_s = _routes[_target_route_kind].closest_s(spawn_m)
	_target_snap = true
	_target_serial += 1
	target_spawned.emit(car)
	print("[traffic] target car spawned at %s (anchor z=%.0fm)" % [str(spawn_m), get_main_car_z_m()])
	return car


func spawn_final_wave_cars(force := false) -> Array:
	if not _built:
		return []
	if _target_car == null or not is_instance_valid(_target_car):
		spawn_target_car(force)
	if _target_car == null:
		return []
	if not _target_wave.is_empty():
		return _target_wave.duplicate()
	var kinds := ["truck", "truck", "truck"]
	var plans := ["2wheel+1sentinel", "2wheel+1sentinel", "2duelist"]
	var txf: Transform3D = _target_car.curr_transform
	var tpos_m := txf.origin / U
	var tfwd := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z).normalized()
	if tfwd.length_squared() < 1e-4:
		tfwd = Vector3.RIGHT
	var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
	var boxes := _get_city_boxes_m(tpos_m, 140.0)
	for i in range(3):
		var car = _spawn_car(kinds[i], "target")
		car.car_id = "wave_%d" % i
		car.apply_marker_palette()
		car.enemy_plan = plans[i]
		car.set_meta("enemy_plan", plans[i])
		car.set_engine(0.9)
		var side := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
		var back_m := 95.0 + float(i) * 18.0
		var sp_m := _push_clear_of_buildings_m(tpos_m - tfwd * back_m + tright * (side * 16.0) + Vector3(0, 14.0, 0), car.deck_half_m.length() + 2.5, boxes)
		var sp_xf := Transform3D(Basis.looking_at(tfwd, Vector3.UP), sp_m * U)
		car.set_motion(sp_xf, sp_xf, 1.0 / 60.0)
		car.set_meta("pilot_vel_m", tfwd * 34.0)
		_target_rel_slots.append(Vector3(side * 15.0, 0.0, 18.0 if i == 2 else 0.0))
		_target_wave.append(car)
	print("[traffic] final wave: %s" % str(plans))
	return _target_wave.duplicate()


func get_final_wave_cars() -> Array:
	return _target_wave.duplicate()


func begin_target_high_loop() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state in ["high", "transition", "ascent", "arrived"]:
		return
	if not _convoy_on_loop:
		_target_high_pending = true
		print("[traffic] target high loop deferred until convoy reaches upper city")
		return
	var start_m: Vector3 = _target_frame_curr.origin / U
	_target_lane_m = 0.0
	var entry_s: float = _routes["target"].closest_s(start_m)
	var entry: Vector3 = _routes["target"].point_at(entry_s)
	var fwd: Vector3 = -_target_frame_curr.basis.z
	var pts := [
		start_m,
		start_m + fwd * 55.0 + Vector3(0, 12, 0),
		Vector3(lerp(start_m.x, entry.x, 0.35), 165.0, lerp(start_m.z, entry.z, 0.30)),
		Vector3(lerp(start_m.x, entry.x, 0.70), 135.0, lerp(start_m.z, entry.z, 0.65)),
		entry,
	]
	_target_transition = _make_path(pts, false)
	_target_transition_t = 0.0
	_target_transition_dur = 8.0
	_target_state = "transition"
	_target_route_kind = "high"
	_target_waiting = false
	_target_snap = true
	print("[traffic] target -> high line (%.0fm climb, 8s)" % (entry.y - start_m.y))


func begin_target_ascent() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state == "ascent" or _target_state == "arrived":
		return
	_target_landing = _get_landing_transform()
	var start_m: Vector3 = _target_frame_curr.origin / U
	var landing_m: Vector3 = _target_landing.origin / U
	var fwd: Vector3 = -_target_frame_curr.basis.z
	var pts := [
		start_m,
		start_m + fwd * 70.0 + Vector3(0, 26, 0),
		Vector3(lerp(start_m.x, 0.0, 0.35), 210.0, lerp(start_m.z, landing_m.z, 0.30)),
		Vector3(0.0, 330.0, landing_m.z - 420.0),
		Vector3(0.0, 470.0, landing_m.z - 260.0),
		Vector3(0.0, 620.0, landing_m.z - 158.0),
		landing_m + Vector3(0.0, 10.5, -88.0),
		landing_m + Vector3(0.0, 7.6, -55.0),
		landing_m + Vector3(0.0, 2.8, -25.0),
		landing_m,
	]
	_target_ascent = _make_path(pts, false)
	_target_ascent_t = 0.0
	_target_ascent_dur = clampf(_target_ascent.total_length / 28.0, 45.0, 78.0)
	_target_state = "ascent"
	_target_route_kind = "ascent"
	_target_waiting = false
	_target_snap = true
	_target_car.set_engine(1.0)
	for car in _target_wave:
		if is_instance_valid(car):
			car.set_engine(1.0)
	print("[traffic] target ascent started: %.0fm rise, %.0fs" % [
		landing_m.y - start_m.y, _target_ascent_dur])


func wait_for_player() -> void:
	_target_waiting = true
	if _target_car == null:
		return
	if _target_state == "none":
		_target_state = "lane"
	if _player_on_target_group():
		return
	if _target_state in ["high", "transition"]:
		# Player fell back to the main fleet: bring the target down so it is
		# catchable again instead of orbiting at y=120 forever.
		return_target_to_convoy()
	elif _target_state == "lane":
		pass


func return_target_to_convoy() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state == "ascent" or _target_state == "arrived":
		return
	_target_car.set_headlight_beam_strength(1.0)
	if _target_state == "lane":
		return
	_target_return_from = _target_frame_curr
	_target_return_t = 0.0
	_target_return_dur = 6.0
	_target_state = "return"
	_target_route_kind = _convoy_route_kind
	_target_anchor_slot = 0.0
	_target_lane_m = 12.0
	if _player_car != null and is_instance_valid(_player_car) and _player_car.group == "convoy":
		_target_anchor_slot = _player_car.slot.z
		if float(_player_car.slot.x) > 0.1:
			_target_lane_m = -12.0
	if _convoy_route_kind == "loop":
		_target_s = fposmod(_convoy_s - _target_anchor_slot, _routes["loop"].total_length)
	else:
		_target_s = maxf(0.0, _convoy_s - _target_anchor_slot)
	_target_snap = true


func _get_landing_transform() -> Transform3D:
	# The car origin is the top of the rideable deck. Leave space below the actual hull.
	var clearance := float(_target_car.deck_height) + 0.60 * U
	var central = _ctx.get("central")
	if central != null and is_instance_valid(central) and central.has_method("get_landing_transform"):
		var xf = central.get_landing_transform(clearance)
		if xf is Transform3D:
			return xf
	return Transform3D(Basis(Vector3.UP, PI), Vector3(0, 660, 5450) * U + Vector3.UP * clearance)


func get_target_state() -> Dictionary:
	return {
		"state": _target_state,
		"progress": get_target_ascent_progress(),
		"arrived": is_target_arrived(),
		"waiting": _target_waiting,
		"high_pending": _target_high_pending,
		"car": _target_car,
	}


func get_target_ascent_progress() -> float:
	if _target_state == "arrived":
		return 1.0
	if _target_state != "ascent" or _target_ascent_dur <= 0.01:
		return 0.0
	return clampf(_target_ascent_t / _target_ascent_dur, 0.0, 1.0)


func is_target_arrived() -> bool:
	return _target_state == "arrived"


# ================================================================== player / frames
func _player_pos() -> Vector3:
	var p = _ctx.get("player")
	if p == null:
		return Vector3.INF
	var rig = p.get("rig")
	if rig is Node3D:
		return rig.global_position
	if p is Node3D:
		return p.global_position
	return Vector3.INF


func _update_player_state() -> void:
	var prev_pc = _player_car
	_player_car = null
	_engaged = false
	var pos := _player_pos()
	if pos == Vector3.INF:
		return
	var player = _ctx.get("player")
	var player_rig = player.get("rig") if (player != null and is_instance_valid(player)) else null
	var player_riding = player.get("riding_car") if (player != null and is_instance_valid(player) and "riding_car" in player) else null
	var airborne := player_rig != null and String(player_rig.get("jump_state")) == "AIR"
	var best = null
	if player_riding != null and is_instance_valid(player_riding):
		best = player_riding
	elif not airborne:
		best = get_ride_car_for_position(pos)
		# Continuity only: keep the previous deck while the feet are still on it.
		if prev_pc != null and is_instance_valid(prev_pc) \
				and prev_pc.has_method("contains_point") \
				and bool(prev_pc.contains_point(pos, 2.5)):
			best = prev_pc
	_player_car = best
	if _flow != null and _flow.has_method("set_player_car"):
		_flow.set_player_car(_player_car)
	if best != null:
		_last_player_car = best
		_engaged = true
		if best.group == "target" and _target_car != null:
			_retire_supplements()
		_last_ride_group = best.group
		_last_ride_time = _time
		if best.group == "convoy":
			_boarding_grace = 0.0
		return
	# Airborne between cars: keep the frame running while close to a deck.
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if car.near_point(pos, 8.0, 7.0):
			_engaged = true
			break


func _player_on_convoy() -> bool:
	return _player_car != null and _player_car.group == "convoy"


func _player_on_target_group() -> bool:
	return _player_car != null and _player_car.group == "target"


func _player_near_convoy(radius_m: float) -> bool:
	var pos := _player_pos()
	if pos == Vector3.INF:
		return false
	return pos.distance_to(_convoy_frame_curr.origin) <= radius_m * U


func _update_ride_group() -> void:
	var group := "convoy"
	if _player_car != null:
		group = _player_car.group
	elif _target_car != null and _last_ride_group == "target" and (_time - _last_ride_time) < 2.5:
		group = "target"
	if group != _ride_group:
		_ride_group = group
		_frame_switch_frame = Engine.get_process_frames()
	# If the high-loop request was deferred, fire it once the convoy is up there.
	if _target_high_pending and _convoy_on_loop and _target_state == "lane":
		_target_high_pending = false
		begin_target_high_loop()


func get_ride_frame() -> Transform3D:
	if _ride_group == "target" and _target_car != null:
		return _target_frame_curr
	return _convoy_frame_curr


func get_frame_prev() -> Transform3D:
	if _ride_group == "target" and _target_car != null:
		return _target_frame_prev
	return _convoy_frame_prev


func get_frame_curr() -> Transform3D:
	if _ride_group == "target" and _target_car != null:
		return _target_frame_curr
	return _convoy_frame_curr


func get_frame_delta() -> Transform3D:
	if not _engaged:
		return Transform3D.IDENTITY
	if _frame_switch_frame == Engine.get_process_frames():
		return Transform3D.IDENTITY
	return get_frame_curr() * get_frame_prev().affine_inverse()


func get_target_frame() -> Transform3D:
	if _target_car == null or not is_instance_valid(_target_car):
		return Transform3D.IDENTITY
	return _target_car.deck_transform()


func get_target_frame_prev() -> Transform3D:
	return _target_frame_prev


func get_target_frame_curr() -> Transform3D:
	return _target_frame_curr


func get_target_frame_delta() -> Transform3D:
	if _target_car == null:
		return Transform3D.IDENTITY
	return _target_frame_curr * _target_frame_prev.affine_inverse()


func get_ride_car_for_position(pos: Vector3) -> Node3D:
	# Closest deck wins.  Picking the highest deck made overlapping/wrapped
	# cars steal the player from one frame to the next.
	var best: Node3D = null
	var best_score := INF
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if car.contains_point(pos, 0.7):
			# The deck directly under the feet wins; a higher overlapping
			# deck must not steal the player.
			var local: Vector3 = (car.deck_transform().affine_inverse() * pos) / U
			var score: float = absf(local.y) * 10.0 + car.deck_transform().origin.distance_squared_to(pos) * 0.001
			if score < best_score:
				best_score = score
				best = car
	return best


func get_player_car() -> Node3D:
	return _player_car


func is_player_engaged() -> bool:
	return _engaged


func get_ride_platforms() -> Array:
	return _platforms


func _update_platforms() -> void:
	_platforms.clear()
	var ppos := _player_pos()
	var has_p := ppos != Vector3.INF
	var skip_flow := (_phase == "roof_a")
	var river_focus := Vector3(0.0, 0.0, 2005.0 * U)
	var river_r2 := (220.0 * U) * (220.0 * U)
	var player_r2 := (260.0 * U) * (260.0 * U)
	var check_river := (_phase == "roof_c" or _phase == "parking" or not has_p)
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if not car.visible:
			continue
		var xf: Transform3D = car.curr_transform
		if car.group == "flow":
			if skip_flow:
				continue
			var near_player := false
			if has_p:
				var dxp := xf.origin.x - ppos.x
				var dzp := xf.origin.z - ppos.z
				near_player = dxp * dxp + dzp * dzp <= player_r2
			var near_river := false
			if check_river:
				var dxr := xf.origin.x - river_focus.x
				var dzr := xf.origin.z - river_focus.z
				near_river = dxr * dxr + dzr * dzr <= river_r2
			if not near_player and not near_river:
				continue
		var fx := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
		var fz := Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
		fx = fx.normalized() if fx.length_squared() > 1e-6 else Vector3.RIGHT
		fz = fz.normalized() if fz.length_squared() > 1e-6 else Vector3.BACK
		var flat_xf := Transform3D(Basis(fx, Vector3.UP, fz), xf.origin)
		var lx: float = car.hull_half.x if ("hull_half" in car and (car.hull_half as Vector2).x > 0.1) else car.deck_half.x
		var lz: float = car.hull_half.y if ("hull_half" in car and (car.hull_half as Vector2).y > 0.1) else car.deck_half.y
		var hx := absf(fx.x) * lx + absf(fz.x) * lz
		var hz := absf(fx.z) * lx + absf(fz.z) * lz
		var vel: Vector3 = car.world_velocity if "world_velocity" in car else Vector3.ZERO
		var sd: Vector3 = car.step_delta if "step_delta" in car else Vector3.ZERO
		var yd: float = float(car.yaw_delta) if "yaw_delta" in car else 0.0
		_platforms.append({
			"c": xf.origin,
			"hx": hx,
			"hz": hz,
			"local_hx": lx,
			"local_hz": lz,
			"xf": flat_xf,
			"inv_xf": flat_xf.affine_inverse(),
			"h": xf.origin.y,
			"hull_depth": car.deck_height,
			"support_hx": car.deck_half.x if car == _target_car and _target_state == "arrived" else lx,
			"support_hz": car.deck_half.y if car == _target_car and _target_state == "arrived" else lz,
			"vel": vel,
			"step_delta": sd,
			"yaw_delta": yd,
			"car": car,
			"car_id": car.car_id,
			"combat_scale": car.combat_scale,
			"kind": car.vehicle_kind,
			"group": car.group,
			"target": car.is_target,
			"boarding": car.boarding,
		})


func get_safe_respawn(phase := "") -> Transform3D:
	if phase in ["ascent", "finish"] and _target_car != null and is_instance_valid(_target_car):
		return _target_car.deck_transform()
	if _cp_moments.has(phase) and _flow != null and _flow.has_method("pick_random_car_near"):
		var m: Dictionary = _cp_moments[phase]
		var rcar: Node3D = _flow.pick_random_car_near(String(m.get("route", "feeder")), float(m.get("s_m", 820.0)), 95.0, _last_respawn_car)
		if rcar != null and is_instance_valid(rcar):
			return rcar.deck_transform()
	if _player_car != null and is_instance_valid(_player_car) and String(_player_car.group) == "flow":
		return _player_car.deck_transform()
	if _last_player_car != null and is_instance_valid(_last_player_car) and String(_last_player_car.group) == "flow":
		return _last_player_car.deck_transform()
	var anchor := _get_anchor_car()
	if anchor != null and is_instance_valid(anchor) and String(anchor.group) == "flow":
		return anchor.deck_transform()
	if _flow != null and _flow.has_method("pick_random_car_near"):
		var fcar: Node3D = _flow.pick_random_car_near("feeder", 820.0, 250.0, null)
		if fcar != null and is_instance_valid(fcar):
			return fcar.deck_transform()
	return Transform3D.IDENTITY


# ================================================================== checkpoints
func _update_checkpoint(_dt: float) -> void:
	# Checkpoints are strictly milestone-based (boarding + wave clears), never overwritten every 0.2s.
	if _player_car == null or not is_instance_valid(_player_car):
		return
	if not _cp_moments.has("river_wave") and String(_player_car.group) == "flow":
		record_checkpoint_moment("river_wave", false)


func record_checkpoint_moment(cp_phase: String, force := false) -> void:
	if not _built or cp_phase == "":
		return
	if not force and _cp_moments.has(cp_phase):
		return
	var pos_m := Vector3(0.0, 62.0, 2000.0)
	var rk := "feeder"
	if cp_phase == "river_wave":
		# river_wave 检查点固定定位在 C 楼正下方江面主车流起点，绝不偏移到上城区 loop。
		pos_m = Vector3(0.0, 62.0, 2000.0)
		rk = "feeder"
	else:
		if cp_phase in ["upper_waves", "target_appears", "ascent"]:
			pos_m = Vector3(650.0, 64.0, 3150.0)
		var src_car = _player_car if (_player_car != null and is_instance_valid(_player_car)) else _get_anchor_car()
		if src_car != null and is_instance_valid(src_car):
			var cp_m: Vector3 = src_car.curr_transform.origin / U
			if cp_m.z > 2950.0 or force:
				pos_m = cp_m
		rk = "loop" if pos_m.z > 3020.0 else "feeder"
		if cp_phase in ["upper_waves", "target_appears"] and rk != "loop" and _flow != null:
			rk = "loop"
			pos_m = Vector3(650.0, 64.0, 3150.0)
	var s_m := 820.0
	if _flow != null:
		var path: RefCounted = _flow.get_loop_path() if rk == "loop" else _flow.get_feeder_path()
		if path != null and path.is_ready():
			s_m = float(path.closest_s(pos_m))
	_cp_moments[cp_phase] = {"route": rk, "s_m": s_m, "pos_m": pos_m}
	_checkpoint_keys[cp_phase] = true
	print("[traffic] checkpoint moment '%s' saved (route=%s s=%.1fm pos=%s)" % [cp_phase, rk, s_m, str(pos_m)])


func prepare_respawn_car(cp_phase: String) -> Node3D:
	if not _built:
		return null
	if cp_phase == "ascent" and _target_car != null and is_instance_valid(_target_car):
		_player_car = _target_car
		_last_player_car = _target_car
		return _target_car
	var m: Dictionary = _cp_moments.get(cp_phase, {})
	var rk := "feeder" if cp_phase == "river_wave" else String(m.get("route", "loop" if cp_phase in ["upper_waves", "target_appears"] else "feeder"))
	var s_m := 820.0 if cp_phase == "river_wave" else float(m.get("s_m", 0.0 if rk == "loop" else 820.0))
	if cp_phase == "river_wave" and _flow != null:
		var fpath: RefCounted = _flow.get_feeder_path()
		if fpath != null and fpath.is_ready():
			s_m = float(fpath.closest_s(Vector3(0.0, 62.0, 2000.0)))
	var chosen: Node3D = null
	if _flow != null and _flow.has_method("pick_random_car_near"):
		chosen = _flow.pick_random_car_near(rk, s_m, 95.0, _last_respawn_car)
	if cp_phase == "river_wave" and chosen != null and _flow != null:
		# 确保 river_wave 重生车一定在 C 楼正下方江面附近（|s - s_m| <= 120m），不会飘到上城区。
		if String(chosen.route_kind) != "feeder" or absf(float(chosen.flow_s) - s_m) > 120.0:
			var fpath2: RefCounted = _flow.get_feeder_path()
			if fpath2 != null and fpath2.is_ready():
				chosen.switch_path(fpath2, s_m, "feeder")
				chosen.refresh_position(_time)
				chosen.prev_transform = chosen.curr_transform
				chosen.recompute_motion(0.0)
	if chosen == null:
		return null
	_last_respawn_car = chosen
	_player_car = chosen
	_last_player_car = chosen
	_debug_anchor_car = chosen
	_snap_frame = true
	reset_active_wave_cars_for_respawn(chosen, cp_phase)
	_update_convoy(0.0001)
	_update_platforms()
	return chosen


func reset_active_wave_cars_for_respawn(anchor_car: Node3D, cp_phase: String) -> void:
	if anchor_car == null or not is_instance_valid(anchor_car):
		return
	var axf: Transform3D = anchor_car.curr_transform if "curr_transform" in anchor_car else anchor_car.global_transform
	var apos := axf.origin / U
	var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
	if rt == null or not rt.is_ready():
		return
	var as_m := float(rt.closest_s(apos))
	for i in range(_escorts.size()):
		var car = _escorts[i]
		if car == null or not is_instance_valid(car) or not car.visible:
			continue
		var lane_sign := float(car.get_meta("escort_side", -1.0 if i % 2 == 0 else 1.0))
		var back_dist := 62.0 + float(i) * 14.0
		var back_s := fposmod(as_m - back_dist, rt.total_length) if rt.closed else maxf(0.0, as_m - back_dist)
		var sm: Dictionary = rt.sample_at(back_s)
		var fwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
		if fwd.length_squared() < 1e-4:
			fwd = Vector3.RIGHT
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		# 优先在街道走廊中心线附近安全复位，避免大横向偏移直接落进楼体
		var eboxes := _get_city_boxes_m(sm["pos"], 85.0)
		var erad: float = float(car.deck_half_m.length()) + 2.5
		var side_eff := 1.0 if apos.z < 2100.0 else lane_sign
		var pos_m: Vector3 = sm["pos"] + right * (side_eff * 8.0) + Vector3(0.0, 8.0, 0.0)
		if not _is_spot_clear_m(pos_m, erad, eboxes):
			pos_m = sm["pos"] + Vector3(0.0, 8.0, 0.0)
		pos_m = _push_clear_of_buildings_m(pos_m, erad, eboxes)
		var sp_xf := Transform3D(Basis.looking_at(fwd, Vector3.UP), pos_m * U)
		car.set_motion(sp_xf, sp_xf, 1.0 / 60.0)
		car.set_meta("pilot_vel_m", fwd * 76.0)
		car.set_meta("docked", false)
		car.set_meta("ever_docked", false)
		car.remove_meta("dock_anchor")
		car.remove_meta("dock_rel_m")
		car.remove_meta("cruise_lat_m")
		car.remove_meta("cruise_y_off_m")
		car.remove_meta("cruise_speed_m")
		car.remove_meta("retiring_escort")
		car.remove_meta("retired_escort")
		car.remove_meta("escort_retire_t")
		car.remove_meta("retire_speed_m")
		car.remove_meta("retire_lat_m")
		car.set_engine(0.85)
	if cp_phase in ["target_appears", "upper_waves"] and _target_car != null and is_instance_valid(_target_car):
		_target_state = "lane"
		_target_route_kind = "loop" if apos.z > 3020.0 else "lower"
		_target_transition = null
		_target_transition_t = 0.0
		_target_high_pending = false
		_target_snap = true
		var tback_s := fposmod(as_m - 85.0, rt.total_length) if rt.closed else maxf(0.0, as_m - 85.0)
		var tsm: Dictionary = rt.sample_at(tback_s)
		var tfwd := Vector3(tsm["tangent"].x, 0.0, tsm["tangent"].z).normalized()
		if tfwd.length_squared() < 1e-4:
			tfwd = Vector3.RIGHT
		var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		var tboxes := _get_city_boxes_m(tsm["pos"], 85.0)
		var trad: float = float(_target_car.deck_half_m.length()) + 2.5
		var tpos_m: Vector3 = tsm["pos"] + tright * 8.0 + Vector3(0.0, 12.0, 0.0)
		if not _is_spot_clear_m(tpos_m, trad, tboxes):
			tpos_m = tsm["pos"] + Vector3(0.0, 12.0, 0.0)
		tpos_m = _push_clear_of_buildings_m(tpos_m, trad, tboxes)
		_target_s = tback_s
		_target_frame_curr = Transform3D(Basis.looking_at(tfwd, Vector3.UP), tpos_m * U)
		_target_frame_prev = _target_frame_curr
		_target_car.set_motion(_target_frame_curr, _target_frame_curr, 1.0 / 60.0)
		_target_car.set_meta("pilot_vel_m", tfwd * CRUISE_LOOP)
		_target_car.set_meta("docked", false)
		_target_car.set_meta("ever_docked", false)
		_target_car.remove_meta("dock_anchor")
		_target_car.remove_meta("dock_rel_m")
		_target_car.remove_meta("cruise_lat_m")
		_target_car.remove_meta("cruise_y_off_m")
		_target_car.remove_meta("cruise_speed_m")
		for wi in range(_target_wave.size()):
			var wcar = _target_wave[wi]
			if wcar == null or not is_instance_valid(wcar):
				continue
			var wside := -1.0 if wi == 0 else (1.0 if wi == 1 else 0.0)
			var wback_s := fposmod(as_m - (110.0 + float(wi) * 18.0), rt.total_length) if rt.closed else maxf(0.0, as_m - (110.0 + float(wi) * 18.0))
			var wsm: Dictionary = rt.sample_at(wback_s)
			var wfwd := Vector3(wsm["tangent"].x, 0.0, wsm["tangent"].z).normalized()
			if wfwd.length_squared() < 1e-4:
				wfwd = Vector3.RIGHT
			var wright := Vector3(-wfwd.z, 0.0, wfwd.x).normalized()
			var wboxes := _get_city_boxes_m(wsm["pos"], 85.0)
			var wrad: float = float(wcar.deck_half_m.length()) + 2.5
			var wpos_m: Vector3 = wsm["pos"] + wright * (wside * 8.0) + Vector3(0.0, 14.0, 0.0)
			if not _is_spot_clear_m(wpos_m, wrad, wboxes):
				wpos_m = wsm["pos"] + Vector3(0.0, 14.0, 0.0)
			wpos_m = _push_clear_of_buildings_m(wpos_m, wrad, wboxes)
			var wxf := Transform3D(Basis.looking_at(wfwd, Vector3.UP), wpos_m * U)
			wcar.set_motion(wxf, wxf, 1.0 / 60.0)
			wcar.set_meta("pilot_vel_m", wfwd * 34.0)
			wcar.set_meta("docked", false)
			wcar.set_meta("ever_docked", false)
			wcar.remove_meta("dock_anchor")
			wcar.remove_meta("dock_rel_m")
			wcar.remove_meta("cruise_lat_m")
			wcar.remove_meta("cruise_y_off_m")
			wcar.remove_meta("cruise_speed_m")
	print("[traffic] reset %d escorts behind respawn car %s (phase=%s)" % [
		_escorts.size(), anchor_car.name, cp_phase])


# ================================================================== query
func redeploy_escort_behind_player(car: Node3D) -> void:
	if car == null or not is_instance_valid(car):
		return
	var anchor := _get_anchor_car()
	if anchor == null or not is_instance_valid(anchor):
		return
	var axf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
	var apos := axf.origin / U
	var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
	var as_m := float(rt.closest_s(apos))
	var back_s := fposmod(as_m - 60.0, rt.total_length) if rt.closed else maxf(0.0, as_m - 60.0)
	var sm: Dictionary = rt.sample_at(back_s)
	var fwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if fwd.length_squared() < 1e-4:
		fwd = Vector3.RIGHT
	var pos_m: Vector3 = _push_clear_of_buildings_m(sm["pos"] + Vector3(0.0, 8.0, 0.0), car.deck_half_m.length() + 2.2, _get_city_boxes_m(sm["pos"], 75.0))
	var sp_xf := Transform3D(Basis.looking_at(fwd, Vector3.UP), pos_m * U)
	car.set_motion(sp_xf, sp_xf, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", fwd * 76.0)
	car.set_meta("docked", false)
	car.set_meta("ever_docked", false)
	car.remove_meta("dock_anchor")
	car.remove_meta("dock_rel_m")
	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")
	car.remove_meta("retiring_escort")
	car.remove_meta("retired_escort")
	car.remove_meta("escort_retire_t")
	car.remove_meta("retire_speed_m")
	car.remove_meta("retire_lat_m")
	car.set_engine(0.85)
	car.visible = true


func get_convoy() -> Array:
	var a := _get_anchor_car()
	return [a] if a != null else []


func get_escorts() -> Array:
	return _escorts.duplicate()


func get_all_cars() -> Array:
	return _cars.duplicate()


func get_main_car() -> Node3D:
	return _get_anchor_car()


func get_target_car() -> Node3D:
	return _target_car


func get_main_car_z_m() -> float:
	var z := 0.0
	var anchor := _get_anchor_car()
	if anchor != null and is_instance_valid(anchor):
		z = anchor.global_position.z / U
	if _player_car != null and is_instance_valid(_player_car):
		z = maxf(z, _player_car.global_position.z / U)
	return z


func is_in_upper_city() -> bool:
	return get_main_car_z_m() > 3000.0


func can_spawn_target() -> bool:
	if not is_in_upper_city():
		return false
	if _convoy_on_loop:
		return true
	if _player_car != null and is_instance_valid(_player_car) and _player_car.global_position.z / U > 3020.0:
		return true
	return false


func get_vehicle_count() -> int:
	return _cars.size()


func get_ambient_count() -> int:
	return _ambient.get_instance_count() if _ambient != null else 0


func get_perf_stats() -> Dictionary:
	return {
		"update_ms": _last_update_ms,
		"cars": _cars.size(),
		"ambient": get_ambient_count(),
		"platforms": _platforms.size(),
	}


func get_route_lengths() -> Dictionary:
	if not _built:
		return {}
	return {
		"lower": _routes["lower"].total_length,
		"loop": _routes["loop"].total_length,
		"target": _routes["target"].total_length,
		"parallel": _routes["parallel"].total_length,
		"vertical": _routes["vertical"].total_length,
	}


# ================================================================== debug hooks
func debug_set_convoy_x(x_m: float, y_m := 62.0) -> void:
	if not _built:
		return
	_player_car = null
	_last_player_car = null
	if _flow != null:
		var best = null
		var best_score := 1e9
		for c in _flow.cars:
			if not is_instance_valid(c) or String(c.route_kind) != "feeder":
				continue
			var cp: Vector3 = c.curr_transform.origin / U
			if absf(cp.x - x_m) > 15.0 or cp.z < 1998.0 or cp.z > 2014.0:
				continue
			var sc := absf(cp.x - x_m) + absf(cp.z - 2006.0) * 0.6 + absf(cp.y - y_m) * 0.2
			if String(c.vehicle_kind) in ["truck", "police"]:
				sc -= 3.0
			if sc < best_score:
				best_score = sc
				best = c
		if best == null and _flow.has_method("closest_car_to"):
			best = _flow.closest_car_to(Vector3(x_m, y_m, 2005.0), 400.0, "feeder")
		_debug_anchor_car = best
	_snap_frame = true
	_update_convoy(0.0001)
	_update_platforms()


func debug_set_convoy_s(s: float, route := "lower") -> void:
	if not _built:
		return
	_player_car = null
	_last_player_car = null
	if _flow != null and _flow.has_method("car_at_s"):
		_debug_anchor_car = _flow.car_at_s(s, "loop" if route == "loop" else "feeder")
	_convoy_route = _routes[route]
	_convoy_route_kind = route
	_convoy_on_loop = route == "loop"
	_convoy_s = s
	_snap_frame = true
	_update_convoy(0.0001)
	_update_platforms()


func debug_target_x(x_m: float) -> void:
	if _target_car == null:
		return
	_target_state = "lane"
	_target_route_kind = "lower"
	_target_s = _routes["lower"].closest_s(Vector3(x_m, 62, 2000))
	_target_snap = true
	_update_target_group(0.0001)
	_update_platforms()
