extends Node3D
## Rooftop parkour traffic module.
##
## Public interface (world units unless a name ends in _m):
##   setup(ctx) / on_phase(phase) / on_checkpoint(phase)
##   get_ride_platforms() -> Array[{c,hx,hz,h,car,kind,group,target,boarding}]
##   get_ride_frame() / get_frame_prev() / get_frame_curr() / get_frame_delta()
##   get_target_frame() / get_target_frame_prev() / get_target_frame_curr()
##   get_ride_car_for_position(pos) / get_player_car() / is_player_engaged()
##   get_safe_respawn(phase, force_target_car) / get_convoy() / get_main_car() / get_target_car()
##   get_target_state() / get_target_ascent_progress() / is_target_arrived()
##   prepare_boarding() / notify_boarding() / release_boarding()
##   spawn_escort_police(kind) / spawn_target_car() / spawn_final_wave_cars()
##   spawn_final_wave_car(stage_idx, enemy_plan) / clear_final_wave_cars() / is_car_docked(car)
##   begin_target_high_loop() / begin_target_ascent() / wait_for_player()
##   return_target_to_convoy() / get_final_wave_cars()
##   prepare_respawn_car(phase, force_target_car) / reset_active_wave_cars_for_respawn(anchor, phase)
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
const Planner3D := preload("res://rooftop_parkour/src/traffic/traffic_planner_3d.gd")
const Lots := preload("res://rooftop_parkour/src/city/city_lots.gd")
const TurnNativeBridge := preload("res://core/turn_native_bridge.gd")

const GAP_M := 8.5          # deck-edge gap inside a convoy
const ESCORT_LANE_M := 13.5
const CRUISE_LOWER := 32.0
const CRUISE_LOOP := 32.0
const BOARD_SPEED := 20.0
const BOARD_LIFT_M := 0.0
const MAX_CLIMB_PITCH_DEG := 0.0

# ---------------------------------------------------------------- routes (m)
const LOWER_POINTS := [
	Vector3(-2200, 62, 2016), Vector3(-1600, 62, 2016), Vector3(-900, 62, 2016),
	Vector3(-300, 62, 2016), Vector3(-100, 62, 2016), Vector3(100, 62, 2016),
	Vector3(300, 62, 2016), Vector3(560, 62.6, 2025),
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
var _step_dt := 1.0 / 60.0
var _ext_flow_buf: Array = []
var _first_frame := true
var _external_step := false

var _routes := {}
var _cars: Array = []
var _non_flow_cars: Array = []
var _convoy: Array = []
var _escorts: Array = []
var _police_pool: Array = []
var _truck_pool: Array = []
var _target_pool: Array = []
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

const TARGET_DESCENT_DUR_S := 5.0
const TARGET_DEPART_DUR_S := 8.0

var _target_car = null
var _target_wave: Array = []
var _target_state := "none"     # none/lane/high/transition/ascent/landing_descent/arrived/departing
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
var _target_descent_t := 0.0
var _target_descent_start_m := Vector3.ZERO
var _target_descent_start_fwd := Vector3.BACK
var _target_depart_t := 0.0
var _target_depart_start := Transform3D.IDENTITY
var _target_waiting := false
var _target_high_pending := false
var _target_spawn_pending := false
var _target_rel_slots: Array = []   # Vector3 metres relative to target car
var _target_return_from := Transform3D.IDENTITY
var _target_return_t := 0.0
var _target_return_dur := 6.0
var _target_serial := 0
var _escort_serial := 0
var _target_lane_m := -29.5
var _target_anchor_slot := 0.0
var _target_nav_goals: Array = []
var _target_nav_goal_idx := 0
var _target_nav_wps: Array = []
var _target_nav_idx := 1
var _target_nav_last_plan_t := -1000.0
var _target_nav_last_chk_t := -1000.0
var _target_nav_car_plan_fail_t := -99.0
var _target_nav_replan_req := false
var _target_nav_forward_blocked := false
var _target_nav_eff_hspeed := 0.0
var _target_nav_stall_ref := INF
var _target_nav_stall_t := 0.0
var _target_ascent_total_m := 1.0
var _target_ascent_progress := 0.0

const TARGET_LOOP_Y_M := 120.0
const TARGET_LOOP_SPEED_MPS := 32.0
const TARGET_LOOP_TURN_R_M := 115.0
const TARGET_RISE_DUR_S := 5.0

var _target_high_wp_idx := 0

var _target_trans_segs: Array = []
var _target_high_segs: Array = []
var _target_high_dur := 69.4
var _target_high_t := 0.0
var _target_entry_high_t := 0.0
var _target_ascent_segs: Array = []

var _target_prev_vel_m := Vector3.ZERO
var _target_has_prev_vel := false
var _target_max_inst_accel_mps2 := 0.0
var _target_loop_accel_periods := 0
var _target_loop_accel_t := 0.0
var _target_loop_total_t := 0.0
var _target_in_loop_accel := false
var _target_loop_coast_t := 0.0
var _target_ascent_accel_periods := 0
var _target_in_ascent_accel := false
var _target_ascent_coast_t := 0.0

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
const STABLE_CAR_STAND_S := 0.16
var _stable_stand_car: Node3D = null
var _stable_stand_t := 0.0

var _ambient = null
var _flow = null
var _last_update_ms := 0.0

# ---- environmental SFX loops -------------------------------------------------
# 只维护一小组声部句柄（玩家车 + 最近警车/目标车 + 最近一队普通车流），
# 绝不为 400 辆环境车各开一条 hover_engine 循环。远场靠混音器距离衰减 +
# dormant 剔除自动静音。
const ENGINE_ESCORT_MAX := 3
const SIREN_ESCORT_MAX := 3
const HORN_COOLDOWN_S := 3.4
const HORN_NEAR_M := 16.0
const HORN_APPROACH_M := 7.0
const HORN_JUMP_LOW_M := 0.5
const HORN_JUMP_HIGH_M := 12.0
var _engine_voices := {}       # car instance_id -> Snd voice id
var _siren_voices := {}        # car instance_id -> Snd voice id
var _target_beacon_voice := 0
var _ascent_voice := 0
var _horn_cd := 0.0

var _step_serial := 0
var _comp_cache := {}
var _comp_cache_serial := -1
var _comp_cache_anchor = null
var _planner_3d = null
const _FRAME_PLAN_BUDGET_US := 1600
var _frame_plan_budget_us := 1600
var _frame_heavy_plans := 0
var _in_sync_advance := false
var _async_planner_pool: Array = []
var _inflight_plan_jobs := {}
var _target_inflight_job := {}
var _route_solids_m: Array = []
var _route_solids_src_count := -1
var _route_solids_min_x := INF
var _route_solids_max_x := -INF
var _route_solids_min_z := INF
var _route_solids_max_z := -INF
var _pilot_plans := {} # car instance_id -> 3D A* plan state Dictionary
var _astar_calls_this_frame := 0
const MAX_ASTAR_CALLS_PER_FRAME := 1
var _car_cache_serial := -1
var _car_cache_center := Vector3.INF
var _car_cache_radius := 265.0
var _car_cache_boxes: Array = []
var _static_cache_center := Vector3.INF
var _static_cache_radius := 260.0
var _static_cache_boxes: Array = []
var _static_cache_city_gen := -1
var _near_static_by_car := {}
var _step_static_queries: Array = []
var _step_static_queries_serial := -1
var _alive_enemy_deck_serial := -1
var _alive_enemy_deck_ids: Dictionary = {}
var _car_box_cache: Dictionary = {}
var _plat_cache: Dictionary = {}
const _INV_U := 0.547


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
	_route_solids_src_count = -1
	_comp_cache_serial = -1
	_car_cache_serial = -1
	_static_cache_center = Vector3.INF
	_static_cache_boxes.clear()
	_static_cache_city_gen = -1
	_near_static_by_car.clear()
	_step_static_queries.clear()
	_step_static_queries_serial = -1
	_alive_enemy_deck_serial = -1
	_alive_enemy_deck_ids.clear()
	_clear_target_nav()
	if not _built:
		build()
	# If the level builds the player after traffic, pick the rig up lazily.


func setup_async(ctx: Dictionary, loading: Node = null) -> void:
	_ctx = ctx
	_route_solids_src_count = -1
	_comp_cache_serial = -1
	_car_cache_serial = -1
	_static_cache_center = Vector3.INF
	_static_cache_boxes.clear()
	_static_cache_city_gen = -1
	_near_static_by_car.clear()
	_step_static_queries.clear()
	_step_static_queries_serial = -1
	_alive_enemy_deck_serial = -1
	_alive_enemy_deck_ids.clear()
	_clear_target_nav()
	if not _built:
		await build_async(loading)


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


const TRAFFIC_SFX_CUES: Array[String] = [
	"hover_engine",
	"police_siren",
	"car_horn",
	"target_beacon",
	"target_ascent",
	"board_cue",
]


func _prewarm_traffic_sfx() -> void:
	var ea: Node = get_node_or_null("/root/TurnEnemyAudio")
	if ea != null and ea.has_method("wave"):
		for cue in TRAFFIC_SFX_CUES:
			ea.call("wave", cue, 12000)


func _prewarm_traffic_sfx_async() -> void:
	var ea: Node = get_node_or_null("/root/TurnEnemyAudio")
	if ea == null or not ea.has_method("wave"):
		return
	var tree := get_tree()
	for cue in TRAFFIC_SFX_CUES:
		ea.call("wave", cue, 12000)
		if tree != null:
			await tree.process_frame


# ================================================================== build
func build() -> void:
	if _built:
		return
	_built = true
	_init_routes_and_convoy_clear()
	_build_flow()
	_build_ambient()
	_build_police_pool()
	_build_truck_pool()
	_build_target_pool()
	_prewarm_traffic_sfx()
	_finalize_build()


func build_async(loading: Node = null) -> void:
	if _built:
		return
	_built = true
	var tree := get_tree()
	_init_routes_and_convoy_clear()
	if tree != null:
		await tree.process_frame
	if is_instance_valid(loading):
		loading.call("set_stage", "正在后台生成悬浮车流", 0.84)
	await _build_flow_async()
	if tree != null:
		await tree.process_frame
	_build_ambient()
	if tree != null:
		await tree.process_frame
	await _build_police_pool_async()
	await _build_truck_pool_async()
	await _build_target_pool_async()
	await _prewarm_traffic_sfx_async()
	_finalize_build()


func _init_routes_and_convoy_clear() -> void:
	_planner_3d = Planner3D.new()
	_routes["lower"] = _make_path(LOWER_POINTS, false)
	_routes["loop"] = _make_path(LOOP_POINTS, true)
	_routes["target"] = _make_path(TARGET_POINTS, true)
	_routes["parallel"] = _make_path(PARALLEL_POINTS, true)
	_routes["parallel_b"] = _make_path(EAST_PARALLEL_POINTS, true)
	_routes["vertical"] = _make_path(VERTICAL_POINTS, true)
	_routes["vertical_b"] = _make_path(MID_VERTICAL_POINTS, true)

	_boarding_start_s = _routes["lower"].closest_s(Vector3(0, 62, 2016))
	_boarding_end_s = _routes["lower"].closest_s(Vector3(120, 62, 2016))
	_build_target_high_segs()

	# Uniform continuous looping traffic stream (no special shuttle clump or convoy burst).
	_convoy.clear()
	_escorts.clear()
	_supplements.clear()
	_non_flow_cars.clear()
	_near_static_by_car.clear()


func _finalize_build() -> void:
	_convoy_route = _routes["lower"]
	_convoy_route_kind = "lower"
	_convoy_s = _boarding_start_s
	if _flow != null and _flow.has_method("closest_car_to"):
		_debug_anchor_car = _flow.closest_car_to(Vector3(0.0, 62.0, 2016.0), 400.0, "feeder")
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


func _build_flow_async() -> void:
	if "--traffic-no-flow" in OS.get_cmdline_user_args():
		print("[traffic] flow disabled by flag")
		return
	_flow = FlowScript.new()
	_flow.name = "RiverFlow"
	_flow.set_process(false)
	add_child(_flow)
	await _flow.build_async()
	for car in _flow.get_cars():
		car.group = "flow"
		_cars.append(car)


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


func _build_vehicle_pool(pool: Array, kind: String, count: int, combat: float, name_prefix: String, id_prefix: String) -> void:
	pool.clear()
	var scene := _vehicle_scene(kind)
	for i in count:
		_add_pooled_car(pool, kind, combat, name_prefix, id_prefix, i, scene)


func _build_vehicle_pool_async(pool: Array, kind: String, count: int, combat: float, name_prefix: String, id_prefix: String) -> void:
	pool.clear()
	var scene := _vehicle_scene(kind)
	var tree := get_tree()
	for i in count:
		_add_pooled_car(pool, kind, combat, name_prefix, id_prefix, i, scene)
		if tree != null:
			await tree.process_frame


func _build_police_pool() -> void:
	_build_vehicle_pool(_police_pool, "police", 7, 1.35, "PoolPolice", "pool_police")


func _build_police_pool_async() -> void:
	await _build_vehicle_pool_async(_police_pool, "police", 7, 1.35, "PoolPolice", "pool_police")


func _build_truck_pool() -> void:
	_build_vehicle_pool(_truck_pool, "truck", 4, 1.0, "PoolTruck", "pool_truck")


func _build_truck_pool_async() -> void:
	await _build_vehicle_pool_async(_truck_pool, "truck", 4, 1.0, "PoolTruck", "pool_truck")


func _build_target_pool() -> void:
	_target_pool.clear()
	_add_pooled_target_car(0)


func _build_target_pool_async() -> void:
	_target_pool.clear()
	_add_pooled_target_car(0)
	var tree := get_tree()
	if tree != null:
		await tree.process_frame


func _add_pooled_target_car(i: int) -> void:
	var car = CarScript.new()
	car.combat_scale = CarScript.TARGET_POLICE_SCALE
	car.is_target = true
	car.name = "PoolTarget_%d" % i
	add_child(car)
	car.car_id = "pool_target_%d" % i
	var scene := _vehicle_scene("police_car")
	car.configure("police_car", null if use_placeholder_vehicles else scene)
	car.group = "pool"
	car.visible = false
	car.process_mode = Node.PROCESS_MODE_DISABLED
	car.global_position = Vector3(0.0, -500.0 * U, 0.0)
	_target_pool.append(car)


func _add_pooled_car(pool: Array, kind: String, combat: float, name_prefix: String, id_prefix: String, i: int, scene: PackedScene) -> void:
	var car = CarScript.new()
	car.combat_scale = combat
	car.name = "%s_%d" % [name_prefix, i]
	add_child(car)
	car.car_id = "%s_%d" % [id_prefix, i]
	car.configure(kind, null if use_placeholder_vehicles else scene)
	car.group = "pool"
	car.visible = false
	car.process_mode = Node.PROCESS_MODE_DISABLED
	car.global_position = Vector3(0.0, -500.0 * U, 0.0)
	pool.append(car)


func _take_pooled_car(pool: Array, kind: String, group: String, combat: float, expected_combat: float) -> Node3D:
	if not is_equal_approx(combat, expected_combat):
		return null
	while not pool.is_empty():
		var car = pool.pop_back()
		if car != null and is_instance_valid(car):
			car.name = "Car_%s_%d" % [kind, _target_serial + _escort_serial + _cars.size()]
			car.car_id = "%s_%d" % [group, _cars.size()]
			car.group = group
			car.visible = true
			car.process_mode = Node.PROCESS_MODE_INHERIT
			car.apply_marker_palette()
			_cars.append(car)
			if group != "flow":
				_non_flow_cars.append(car)
			return car
	return null


func _spawn_car(kind: String, group: String, combat := 1.0, target_flag := false) -> Node3D:
	if kind == "police":
		var pooled_p := _take_pooled_car(_police_pool, "police", group, combat, 1.35)
		if pooled_p != null:
			return pooled_p
	elif kind == "police_car" and target_flag:
		var pooled_tgt := _take_pooled_car(_target_pool, "police_car", group, combat, CarScript.TARGET_POLICE_SCALE)
		if pooled_tgt != null:
			pooled_tgt.is_target = true
			return pooled_tgt
	elif kind == "truck" and not target_flag:
		var pooled_t := _take_pooled_car(_truck_pool, "truck", group, combat, 1.0)
		if pooled_t != null:
			return pooled_t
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
	if group != "flow":
		_non_flow_cars.append(car)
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
func set_external_step(enabled: bool) -> void:
	_external_step = enabled
	if enabled:
		_drain_all_async_plans()


func is_external_step() -> bool:
	return _external_step


func _det_car_slot(car: Node) -> int:
	if car == null:
		return 0
	if car == _player_car:
		return 0
	if car == _target_car:
		return 1
	var ei := _escorts.find(car)
	if ei >= 0:
		return 2 + ei
	var ci := _convoy.find(car)
	if ci >= 0:
		return 100 + ci
	var ni := _non_flow_cars.find(car)
	if ni >= 0:
		return 200 + ni
	var ai := _cars.find(car)
	if ai >= 0:
		return 300 + ai
	return 0 if _external_step else int(car.get_instance_id())


func external_step(dt: float) -> void:
	if paused or not _built or dt <= 0.0:
		return
	_drain_all_async_plans()
	_in_sync_advance = true
	var t0 := Time.get_ticks_usec()
	_step(dt)
	_last_update_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	_in_sync_advance = false


func _process(dt: float) -> void:
	if paused or not _built or _external_step:
		return
	dt = minf(dt, 0.05) * (P.getf("rules.time_scale") if P != null else 1.0)
	var t0 := Time.get_ticks_usec()
	_step(dt)
	_last_update_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func _acquire_async_planner() -> RefCounted:
	_get_planner() # Ensures static _NEIGHBORS_26 is initialized on main thread
	if not _async_planner_pool.is_empty():
		return _async_planner_pool.pop_back()
	return Planner3D.new()


func _strip_boxes_for_worker(boxes: Array) -> Array:
	var out: Array = []
	out.resize(boxes.size())
	var n := 0
	for b in boxes:
		if not (b is Dictionary):
			continue
		var cnode = b.get("car", null)
		var cid: int = int(b["car_id"]) if b.has("car_id") else (int(cnode.get_instance_id()) if (cnode != null and is_instance_valid(cnode)) else -1)
		out[n] = {
			"car_id": cid,
			"pos": b["pos"],
			"rx": b["rx"],
			"rz": b["rz"],
			"hx": b["hx"],
			"hz": b["hz"],
			"deck_hx": b.get("deck_hx", b["hx"]),
			"deck_hz": b.get("deck_hz", b["hz"]),
			"height": b.get("height", 3.6),
			"y_min": b["y_min"],
			"y_max": b["y_max"],
		}
		n += 1
	if n < out.size():
		out.resize(n)
	return out


func _cancel_car_async_plan(cid: int) -> void:
	if not _inflight_plan_jobs.has(cid):
		return
	var job: Dictionary = _inflight_plan_jobs[cid]
	var tid := int(job.get("task_id", -1))
	if tid != -1:
		WorkerThreadPool.wait_for_task_completion(tid)
	var pl = job.get("planner", null)
	if pl != null:
		_async_planner_pool.append(pl)
	_inflight_plan_jobs.erase(cid)


func _cancel_target_async_plan() -> void:
	if _target_inflight_job.is_empty():
		return
	var tid := int(_target_inflight_job.get("task_id", -1))
	if tid != -1:
		WorkerThreadPool.wait_for_task_completion(tid)
	var pl = _target_inflight_job.get("planner", null)
	if pl != null:
		_async_planner_pool.append(pl)
	_target_inflight_job.clear()


func _drain_all_async_plans() -> void:
	var keys := _inflight_plan_jobs.keys()
	for cid in keys:
		_cancel_car_async_plan(int(cid))
	_cancel_target_async_plan()


func advance(seconds: float) -> void:
	if not _built:
		return
	_drain_all_async_plans()
	_in_sync_advance = true
	var dt := 1.0 / 60.0
	var left := seconds
	while left > 0.0:
		var step := minf(dt, left)
		_step(step)
		left -= step
	_in_sync_advance = false


func _step(dt: float) -> void:
	_step_dt = maxf(dt, 0.0001)
	_step_serial += 1
	_frame_plan_budget_us = _FRAME_PLAN_BUDGET_US
	_frame_heavy_plans = 0
	_astar_calls_this_frame = 0
	_time += dt
	_convoy_time += dt
	_update_player_state()
	if _flow != null:
		if _flow.has_method("set_external_cars"):
			_sync_external_cars_to_flow()
		_flow.advance(dt)
	_update_convoy(dt)
	_update_escorts(dt)
	_update_retiring(dt)
	_update_target_group(dt)
	_update_boarding(dt)
	_update_platforms()
	_update_ride_group()
	_update_checkpoint(dt)
	_update_phase_safety(dt)
	_update_target_arrow()
	_cull_and_lod_non_flow_cars()
	_update_sfx(dt)


func _cull_and_lod_non_flow_cars() -> void:
	if (_step_serial & 1) != 0:
		return
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	if cam == null or not is_instance_valid(cam):
		return
	var cpos := cam.global_position
	var planes := TurnNativeBridge.get_frustum_planes(cam)
	var has_pl := planes.size() == 24
	var near_lod_d2 := (72.0 * U) * (72.0 * U)
	for arr in [_non_flow_cars, _escorts, _target_wave]:
		for c in arr:
			if c == null or not is_instance_valid(c) or not c.visible:
				continue
			_apply_car_vis_lod(c, cpos, planes, has_pl, near_lod_d2)
	if _target_car != null and is_instance_valid(_target_car) and _target_car.visible:
		_apply_car_vis_lod(_target_car, cpos, planes, has_pl, near_lod_d2)


func _apply_car_vis_lod(c: Node3D, cpos: Vector3, planes: PackedFloat32Array, has_pl: bool, near_lod_d2: float) -> void:
	var is_pcar: bool = (c == _player_car)
	var gp := c.global_position
	var d2 := gp.distance_squared_to(cpos)
	var in_view := true
	if has_pl and not is_pcar and d2 > (14.0 * U) * (14.0 * U):
		in_view = TurnNativeBridge.sphere_in_frustum(gp, 18.0 * U, planes)
	if c.has_method("set_visual_culled"):
		c.set_visual_culled(not in_view)
	if in_view and c.has_method("set_lod"):
		c.set_lod(0 if (is_pcar or d2 <= near_lod_d2) else 1)


func _sync_external_cars_to_flow() -> void:
	_ext_flow_buf.clear()
	for c in _non_flow_cars:
		if c != null and is_instance_valid(c) and c.visible:
			_ext_flow_buf.append(c)
	if _target_car != null and is_instance_valid(_target_car) and _target_car.visible and not _ext_flow_buf.has(_target_car):
		_ext_flow_buf.append(_target_car)
	for c in _escorts:
		if c != null and is_instance_valid(c) and c.visible and not _ext_flow_buf.has(c):
			_ext_flow_buf.append(c)
	for c in _target_wave:
		if c != null and is_instance_valid(c) and c.visible and not _ext_flow_buf.has(c):
			_ext_flow_buf.append(c)
	_flow.set_external_cars(_ext_flow_buf)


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
		var fallback = _flow.closest_car_to(Vector3(0.0, 62.0, 2016.0), 400.0, "feeder")
		if fallback != null:
			return fallback
	return null


func _get_planner() -> RefCounted:
	if _planner_3d == null:
		_planner_3d = Planner3D.new()
	return _planner_3d


func _get_city_boxes_m(pos_m: Vector3, radius_m := 85.0) -> Array:
	var city = _ctx.get("city")
	if city != null and is_instance_valid(city) and city.has_method("get_building_boxes_near_m"):
		return city.get_building_boxes_near_m(pos_m, radius_m)
	if bool(_ctx.get("disable_default_city", false)):
		return []
	return Lots.get_building_boxes_near_m(pos_m, radius_m, 1)


func _refresh_route_solids_cache() -> void:
	var arena = _ctx.get("arena")
	if not (arena is Dictionary):
		if _route_solids_src_count != 0:
			_route_solids_m.clear()
			_route_solids_src_count = 0
			_route_solids_min_x = INF
			_route_solids_max_x = -INF
			_route_solids_min_z = INF
			_route_solids_max_z = -INF
		return
	var solids = arena.get("solids", [])
	if not (solids is Array):
		return
	if solids.size() == _route_solids_src_count:
		return
	_route_solids_src_count = solids.size()
	_route_solids_m.clear()
	_route_solids_min_x = INF
	_route_solids_max_x = -INF
	_route_solids_min_z = INF
	_route_solids_max_z = -INF
	for s in solids:
		var b := {}
		if s is AABB:
			var aabb: AABB = s
			if aabb.size.x <= 0.01 or aabb.size.y <= 0.01 or aabb.size.z <= 0.01:
				continue
			var p0: Vector3 = aabb.position / U
			var sz: Vector3 = aabb.size / U
			b = {
				"cx": p0.x + sz.x * 0.5,
				"cz": p0.z + sz.z * 0.5,
				"hx": sz.x * 0.5,
				"hz": sz.z * 0.5,
				"y0": p0.y,
				"y1": p0.y + sz.y,
			}
		elif s is Dictionary and s.has("cx") and s.has("cz"):
			b = {
				"cx": float(s["cx"]),
				"cz": float(s["cz"]),
				"hx": float(s["hx"]),
				"hz": float(s["hz"]),
				"y0": float(s["y0"]),
				"y1": float(s["y1"]),
			}
		else:
			continue
		_route_solids_m.append(b)
		var cx := float(b["cx"])
		var cz := float(b["cz"])
		var hx := float(b["hx"])
		var hz := float(b["hz"])
		_route_solids_min_x = minf(_route_solids_min_x, cx - hx)
		_route_solids_max_x = maxf(_route_solids_max_x, cx + hx)
		_route_solids_min_z = minf(_route_solids_min_z, cz - hz)
		_route_solids_max_z = maxf(_route_solids_max_z, cz + hz)


## Unified 3D static obstacle query (metres): merges ctx["city"] building boxes AND
## ctx["arena"]["solids"] route infrastructure (Roof A/B/C, skybridge, towers, etc.).
func _get_static_obstacles_m(pos_m: Vector3, radius_m := 95.0) -> Array:
	var prev_count := _route_solids_src_count
	_refresh_route_solids_cache()
	if _route_solids_src_count != prev_count:
		_static_cache_center = Vector3.INF
		_near_static_by_car.clear()
		_step_static_queries.clear()
	var city = _ctx.get("city")
	if city != null and is_instance_valid(city):
		var cg = city.get("_gen_count")
		if cg != null and int(cg) != _static_cache_city_gen:
			_static_cache_city_gen = int(cg)
			_static_cache_center = Vector3.INF
			_near_static_by_car.clear()
			_step_static_queries.clear()
	if _step_serial > 0:
		if _step_static_queries_serial != _step_serial:
			_step_static_queries_serial = _step_serial
			_step_static_queries.clear()
		else:
			for q in _step_static_queries:
				var qp: Vector3 = q["pos"]
				var qr: float = float(q["r"])
				if pos_m.distance_squared_to(qp) <= 0.25 and absf(radius_m - qr) <= 0.5:
					return q["boxes"]
	# Reuse cached 260m neighborhood sphere whenever the query fits inside it.
	if _static_cache_center != Vector3.INF \
			and pos_m.distance_to(_static_cache_center) + radius_m <= _static_cache_radius:
		var out_c: Array = []
		var r2_c := radius_m * radius_m
		for b in _static_cache_boxes:
			var dx := maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
			var dz := maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
			if dx * dx + dz * dz <= r2_c:
				out_c.append(b)
		if _step_serial > 0 and _step_static_queries.size() < 16:
			_step_static_queries.append({"pos": pos_m, "r": radius_m, "boxes": out_c})
		return out_c
	var cache_r := maxf(260.0, radius_m + 60.0)
	_static_cache_center = pos_m
	_static_cache_radius = cache_r
	var all_boxes := _get_city_boxes_m(pos_m, cache_r).duplicate()
	if not _route_solids_m.is_empty():
		if pos_m.x + cache_r >= _route_solids_min_x and pos_m.x - cache_r <= _route_solids_max_x \
				and pos_m.z + cache_r >= _route_solids_min_z and pos_m.z - cache_r <= _route_solids_max_z:
			var r2_all := cache_r * cache_r
			for b in _route_solids_m:
				var dx := maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
				var dz := maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
				if dx * dx + dz * dz <= r2_all:
					all_boxes.append(b)
	var tower_box := {"cx": 0.0, "cz": 5450.0, "hx": 54.0, "hz": 54.0, "y0": 0.0, "y1": 659.5}
	var t_dx := maxf(absf(pos_m.x - 0.0) - 54.0, 0.0)
	var t_dz := maxf(absf(pos_m.z - 5450.0) - 54.0, 0.0)
	if t_dx * t_dx + t_dz * t_dz <= cache_r * cache_r:
		all_boxes.append(tower_box)
	_static_cache_boxes = all_boxes
	var out: Array = []
	var r2 := radius_m * radius_m
	for b in all_boxes:
		var dx := maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
		var dz := maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
		if dx * dx + dz * dz <= r2:
			out.append(b)
	if _step_serial > 0 and _step_static_queries.size() < 16:
		_step_static_queries.append({"pos": pos_m, "r": radius_m, "boxes": out})
	return out


func _is_spot_clear_m(pos_m: Vector3, radius_m: float, boxes: Array, car_h := 4.6) -> bool:
	return Planner3D.is_point_clear_static(pos_m, radius_m, car_h, boxes)


func _is_segment_clear_m(a_m: Vector3, b_m: Vector3, radius_m: float, boxes: Array, car_h := 4.6) -> bool:
	return Planner3D.is_segment_clear_static(a_m, b_m, radius_m, car_h, boxes)


func _push_clear_of_buildings_m(pos_m: Vector3, radius_m: float, boxes: Array, car_h := 4.6) -> Vector3:
	var p := pos_m
	for _pass_i in 4:
		var moved := false
		for b in boxes:
			if not (b is Dictionary):
				continue
			var y0 := float(b["y0"])
			var y1 := float(b["y1"])
			if p.y + Planner3D.STATIC_TOP_MARGIN_M <= y0 or p.y - car_h - Planner3D.STATIC_BOTTOM_MARGIN_M >= y1:
				continue
			var cx := float(b["cx"])
			var cz := float(b["cz"])
			var hx := float(b["hx"]) + radius_m
			var hz := float(b["hz"]) + radius_m
			var dx := p.x - cx
			var dz := p.z - cz
			if absf(dx) >= hx or absf(dz) >= hz:
				continue
			var px := hx - absf(dx)
			var pz := hz - absf(dz)
			var py_up := (y1 + car_h + Planner3D.STATIC_BOTTOM_MARGIN_M) - p.y
			var py_dn := p.y - (y0 - Planner3D.STATIC_TOP_MARGIN_M)
			var min_h := minf(px, pz)
			if py_up > 0.0 and py_up < min_h and py_up < 6.0:
				p.y += py_up + 0.12
			elif py_dn > 0.0 and py_dn < min_h and py_dn < 6.0 and (p.y - py_dn) >= Planner3D.MIN_SAFE_WORLD_Y_M:
				p.y -= py_dn + 0.12
			elif px < pz:
				p.x = cx + (hx + 0.08) * (1.0 if dx >= 0.0 else -1.0)
			else:
				p.z = cz + (hz + 0.08) * (1.0 if dz >= 0.0 else -1.0)
			moved = true
		if not moved:
			break
	if not _is_spot_clear_m(p, radius_m * 0.9, boxes, car_h):
		var rt_key := "loop" if p.z > 3020.0 else "lower"
		var cor_rt: RefCounted = _routes.get(rt_key, null)
		if cor_rt != null and cor_rt.is_ready():
			var cor_pt: Vector3 = cor_rt.point_at(cor_rt.closest_s(p))
			if cor_pt.distance_to(p) < 85.0:
				for alpha in [0.35, 0.65, 1.0]:
					var cand := Vector3(lerpf(p.x, cor_pt.x, alpha), maxf(p.y, cor_pt.y), lerpf(p.z, cor_pt.z, alpha))
					if _is_spot_clear_m(cand, radius_m * 0.9, boxes, car_h):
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

# ---- strict horizontal-plane 3m OBB connected component ----
# Canonical values live in the 3D planner; aliased here so they can never drift apart.
const PLANE_DY_M := Planner3D.PLANE_DY_M
const BRIDGE_EDGE_GAP_M := Planner3D.BRIDGE_EDGE_GAP_M
const COMPONENT_NEAR_RADIUS_M := 90.0
const REPLAN_INTERVAL_S := 0.42
const EMERGENCY_REPLAN_MIN_S := 0.22
const DOCK_GOAL_SHIFT_REPLAN_M := 5.0
const STALL_WINDOW_S := 2.5
const STALL_MIN_PROGRESS_M := 1.5
const HOLD_RADIUS_M := 42.0
const HOLD_EXIT_RADIUS_M := 54.0
const HOLD_REATTEMPT_S := 1.8
const HOLD_COMP_SIZE_TOLERANCE := 4
const HOLD_STOP_DIST_M := 14.0

# ---- 3D A* waypoint follower flight limits ----
const PILOT_MAX_REL_HSPEED_MPS := 38.0
const PILOT_MAX_VSPEED_MPS := 24.0
const PILOT_H_ACCEL_MPS2 := 68.0
const PILOT_V_ACCEL_MPS2 := 54.0
const PILOT_HOLD_ACCEL_MPS2 := 42.0
const PILOT_WP_ADVANCE_M := 4.5
const PILOT_WP_LOOKAHEAD_M := 9.5
const DOCK_LATCH_HDIST_M := 2.0
const DOCK_LATCH_DY_M := 0.25
const DOCK_LATCH_VY_MPS := 1.4
# Instant connected-component latch: distance pre-filter (a valid 3m deck link can never
# exceed ~25m of centre distance) and the capped braking rendezvous used to stop smoothly.
const LATCH_NEAR_R_M := 42.0
const HOLD_CAPTURE_SPEED_MPS := 6.0
const HOLD_BRAKE_AHEAD_MAX_M := 16.0
## Target-car flight-state safety cap: the transition climb peaks around ~200 m/s, but the
## building push / corridor snap can jump tens of metres in a single frame at tower corners.
## A ridden target car must never teleport (it would fling the player and deck enemies off).
const TARGET_FRAME_MAX_STEP_MPS := 240.0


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


func _car_deck_half_m(car: Node3D) -> Vector2:
	if car == null or not is_instance_valid(car):
		return Vector2(4.2, 6.7)
	if "deck_half_m" in car and (car.deck_half_m as Vector2).x > 0.1:
		return car.deck_half_m
	return _car_half_m(car)


func _car_box_m(car: Node3D) -> Dictionary:
	var xf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var pos_m := xf.origin * _INV_U
	var fx := -xf.basis.z.x
	var fz := -xf.basis.z.z
	var fl2 := fx * fx + fz * fz
	var fwd: Vector3
	if fl2 > 1e-4:
		var finv := 1.0 / sqrt(fl2)
		fwd = Vector3(fx * finv, 0.0, fz * finv)
	else:
		fwd = Vector3.RIGHT
	var rx_x := xf.basis.x.x
	var rx_z := xf.basis.x.z
	var rl2 := rx_x * rx_x + rx_z * rx_z
	var right: Vector3
	if rl2 > 1e-4:
		var rinv := 1.0 / sqrt(rl2)
		right = Vector3(rx_x * rinv, 0.0, rx_z * rinv)
	else:
		right = Vector3(-fwd.z, 0.0, fwd.x)
	var cid := car.get_instance_id()
	var cached: Variant = _car_box_cache.get(cid)
	if cached is Dictionary:
		var cb: Dictionary = cached
		var h: float = float(cb["height"])
		cb["pos"] = pos_m
		cb["rx"] = right
		cb["rz"] = fwd
		cb["y_min"] = pos_m.y - h
		cb["y_max"] = pos_m.y + CAR_PLAYER_HEADROOM_M
		return cb
	var half := _car_half_m(car)
	var d_half := _car_deck_half_m(car)
	var h_new := _car_height_m(car)
	var rec := {
		"car": car,
		"pos": pos_m,
		"rx": right,
		"rz": fwd,
		"hx": half.x,
		"hz": half.y,
		"deck_hx": d_half.x,
		"deck_hz": d_half.y,
		"height": h_new,
		"y_min": pos_m.y - h_new,
		"y_max": pos_m.y + CAR_PLAYER_HEADROOM_M,
	}
	_car_box_cache[cid] = rec
	return rec


func _boxes_overlap_y(y_min_a: float, y_max_a: float, y_min_b: float, y_max_b: float) -> bool:
	return y_min_a < y_max_b and y_min_b < y_max_a


func _obb_overlap_xz(pos_a: Vector3, rx_a: Vector3, rz_a: Vector3, hx_a: float, hz_a: float,
		pos_b: Vector3, rx_b: Vector3, rz_b: Vector3, hx_b: float, hz_b: float, margin_m: float) -> Dictionary:
	return Planner3D.obb_overlap_xz(pos_a, rx_a, rz_a, hx_a, hz_a, pos_b, rx_b, rz_b, hx_b, hz_b, margin_m)


func _ensure_step_car_boxes_cache(focus_m: Vector3) -> void:
	if _car_cache_serial == _step_serial and _car_cache_center != Vector3.INF \
			and focus_m.distance_squared_to(_car_cache_center) < 3600.0:
		return
	_car_cache_serial = _step_serial
	_car_cache_center = focus_m
	_car_cache_boxes.clear()
	var fx := focus_m.x
	var fz := focus_m.z
	var r2_m := _car_cache_radius * _car_cache_radius
	var focus_u := focus_m * U
	var r2_u := (_car_cache_radius * U) * (_car_cache_radius * U)
	if _flow != null:
		var fc_arr: Array = _flow.cars
		var cpx: PackedFloat32Array = _flow._car_px
		var cpy: PackedFloat32Array = _flow._car_py
		var cpz: PackedFloat32Array = _flow._car_pz
		var nf := mini(fc_arr.size(), cpx.size())
		for i in nf:
			if cpy[i] < -1e8:
				continue
			var dxf := cpx[i] - fx
			var dzf := cpz[i] - fz
			if dxf * dxf + dzf * dzf <= r2_m:
				var fc = fc_arr[i]
				if fc != null and fc.visible:
					_car_cache_boxes.append(_car_box_m(fc))
	for c in _non_flow_cars:
		if c == null or not is_instance_valid(c) or not c.visible:
			continue
		var cu: Vector3 = c.curr_transform.origin
		var dx := cu.x - focus_u.x
		var dz := cu.z - focus_u.z
		if dx * dx + dz * dz <= r2_u:
			_car_cache_boxes.append(_car_box_m(c))
	for single_c in [_target_car, _player_car]:
		if single_c == null or not is_instance_valid(single_c) or not single_c.visible:
			continue
		if _non_flow_cars.has(single_c) or single_c.group == "flow":
			continue
		var su: Vector3 = single_c.curr_transform.origin
		var sdx := su.x - focus_u.x
		var sdz := su.z - focus_u.z
		if sdx * sdx + sdz * sdz <= r2_u:
			_car_cache_boxes.append(_car_box_m(single_c))


func _collect_nearby_cars(pos_m: Vector3, radius_m := 34.0, self_car: Node3D = null, extra_cars: Array = []) -> Array:
	var boxes := _collect_nearby_car_boxes(pos_m, radius_m, self_car, extra_cars)
	var out: Array = []
	for b in boxes:
		out.append(b["car"])
	return out


func _collect_nearby_car_boxes(pos_m: Vector3, radius_m := 95.0, self_car: Node3D = null, extra_cars: Array = []) -> Array:
	var anchor: Node3D = _player_car if (_player_car != null and is_instance_valid(_player_car)) else _get_anchor_car()
	var focus_m := pos_m
	if anchor != null and is_instance_valid(anchor):
		var axf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
		var ap := axf.origin / U
		if pos_m.distance_to(ap) + radius_m <= _car_cache_radius:
			focus_m = ap
	_ensure_step_car_boxes_cache(focus_m)
	var out: Array = []
	var seen := {}
	if self_car != null and is_instance_valid(self_car):
		seen[self_car.get_instance_id()] = true
	var r2 := radius_m * radius_m
	if pos_m.distance_to(_car_cache_center) + radius_m <= _car_cache_radius:
		for ob in _car_cache_boxes:
			var oc: Node3D = ob["car"]
			var cid: int = oc.get_instance_id()
			if seen.has(cid):
				continue
			var op: Vector3 = ob["pos"]
			var dx := op.x - pos_m.x
			var dz := op.z - pos_m.z
			if dx * dx + dz * dz <= r2:
				seen[cid] = true
				out.append(ob)
	else:
		for c in _cars:
			if c == null or not is_instance_valid(c) or not c.visible:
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
				out.append(_car_box_m(c))
	for ec in extra_cars:
		if ec == null or not is_instance_valid(ec) or not ec.visible:
			continue
		var eid: int = ec.get_instance_id()
		if seen.has(eid):
			continue
		var exf: Transform3D = ec.curr_transform if "curr_transform" in ec else ec.global_transform
		var em := exf.origin / U
		var edx := em.x - pos_m.x
		var edz := em.z - pos_m.z
		if edx * edx + edz * edz <= r2:
			seen[eid] = true
			out.append(_car_box_m(ec))
	return out


# ================================================================== player-plane 3m OBB component & docking
# 玩家所在车辆的严格水平面连通块：
#   1. |dy| <= PLANE_DY_M (2.8m)
#   2. 精确 2D OBB 边缘间距 <= BRIDGE_EDGE_GAP_M (3.0m)（按甲板 deck_half_m + 实际朝向）
#   3. 两车之间无统一静态障碍（城市建筑 + 路线 solids）阻挡跳跃走廊

func _box_deck_gap_info(ba: Dictionary, bb: Dictionary) -> Dictionary:
	if absf(float(ba["pos"].y) - float(bb["pos"].y)) > PLANE_DY_M:
		return {"dist": INF, "pt_a": ba["pos"], "pt_b": bb["pos"]}
	return Planner3D.obb_edge_distance_xz(
		ba["pos"], ba["rx"], ba["rz"], float(ba["deck_hx"]), float(ba["deck_hz"]),
		bb["pos"], bb["rx"], bb["rz"], float(bb["deck_hx"]), float(bb["deck_hz"])
	)


func _box_edge_gap_m(ba: Dictionary, bb: Dictionary) -> float:
	return float(_box_deck_gap_info(ba, bb)["dist"])


func _car_edge_gap_m(a: Node3D, b: Node3D) -> float:
	if a == null or b == null or not is_instance_valid(a) or not is_instance_valid(b):
		return INF
	return _box_edge_gap_m(_car_box_m(a), _car_box_m(b))


func _build_component_from(anchor: Node3D) -> Dictionary:
	var out := {"anchor": null, "cars": [], "ids": {}, "size": 0}
	if anchor == null or not is_instance_valid(anchor):
		return out
	var axf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
	var apos: Vector3 = axf.origin / U
	var boxes := _get_static_obstacles_m(apos, COMPONENT_NEAR_RADIUS_M + 25.0)
	var nearby: Array = []
	var nearby_boxes: Array = []
	var r2 := COMPONENT_NEAR_RADIUS_M * COMPONENT_NEAR_RADIUS_M
	if _step_serial > 0:
		_ensure_step_car_boxes_cache(apos)
		for cb in _car_cache_boxes:
			var c: Node3D = cb["car"]
			if c == null or not is_instance_valid(c) or not c.visible:
				continue
			if c != anchor:
				var cp: Vector3 = cb["pos"]
				if absf(cp.y - apos.y) > PLANE_DY_M:
					continue
				var dx := cp.x - apos.x
				var dz := cp.z - apos.z
				if dx * dx + dz * dz > r2:
					continue
			nearby.append(c)
			nearby_boxes.append(cb)
	else:
		for c in _cars:
			if c == null or not is_instance_valid(c) or not c.visible:
				continue
			var cxf: Transform3D = c.curr_transform if "curr_transform" in c else c.global_transform
			var cp: Vector3 = cxf.origin / U
			if c != anchor:
				if absf(cp.y - apos.y) > PLANE_DY_M:
					continue
				var dx := cp.x - apos.x
				var dz := cp.z - apos.z
				if dx * dx + dz * dz > r2:
					continue
			nearby.append(c)
			nearby_boxes.append(_car_box_m(c))
	var ids := {anchor.get_instance_id(): true}
	var comp: Array = [anchor]
	var comp_boxes: Array = [_car_box_m(anchor)]
	var i := 0
	while i < comp.size():
		var ab: Dictionary = comp_boxes[i]
		var ap_i: Vector3 = ab["pos"]
		var arad: float = float(ab["deck_hx"]) + float(ab["deck_hz"]) + BRIDGE_EDGE_GAP_M + 0.2
		i += 1
		for ci in nearby.size():
			var c = nearby[ci]
			var cid: int = c.get_instance_id()
			if ids.has(cid):
				continue
			var cb: Dictionary = nearby_boxes[ci]
			var cp_c: Vector3 = cb["pos"]
			if absf(ap_i.y - cp_c.y) > PLANE_DY_M:
				continue
			var max_sep: float = arad + float(cb["deck_hx"]) + float(cb["deck_hz"])
			if absf(ap_i.x - cp_c.x) > max_sep or absf(ap_i.z - cp_c.z) > max_sep:
				continue
			var gap_info := _box_deck_gap_info(ab, cb)
			if float(gap_info["dist"]) > BRIDGE_EDGE_GAP_M:
				continue
			if not boxes.is_empty():
				if not Planner3D.is_deck_bridge_clear_3d(gap_info["pt_a"], gap_info["pt_b"], ab["pos"], cb["pos"], boxes):
					continue
			ids[cid] = true
			comp.append(c)
			comp_boxes.append(cb)
	return {"anchor": anchor, "cars": comp, "ids": ids, "size": comp.size()}


var _tcomp_cache: Dictionary = {}
var _tcomp_cache_serial := -999
var _tcomp_cache_anchor: Node3D = null


func _target_component() -> Dictionary:
	var tc: Node3D = _target_car
	if _step_serial > 0 and _tcomp_cache_anchor == tc and (_step_serial - _tcomp_cache_serial) < 2:
		return _tcomp_cache
	_tcomp_cache = _build_component_from(tc)
	_tcomp_cache_serial = _step_serial
	_tcomp_cache_anchor = tc
	return _tcomp_cache


func _player_component() -> Dictionary:
	var pc = _player_car
	if _step_serial > 0 and _comp_cache_anchor == pc and (_step_serial - _comp_cache_serial) < 2:
		return _comp_cache
	_comp_cache = _build_component_from(pc)
	_comp_cache_serial = _step_serial
	_comp_cache_anchor = pc
	return _comp_cache


func _meta_or(car, key: String, dflt):
	if car == null or not is_instance_valid(car) or not car.has_meta(key):
		return dflt
	return car.get_meta(key)


func _comp_has(comp: Dictionary, car) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	var ids: Dictionary = comp.get("ids", {})
	return ids.has(car.get_instance_id())


func _component_gap_m(car: Node3D, comp: Dictionary) -> float:
	var best := INF
	var my_b := _car_box_m(car)
	for c in comp.get("cars", []):
		if c == null or not is_instance_valid(c) or c == car:
			continue
		var gap := _box_edge_gap_m(my_b, _car_box_m(c))
		if gap < best:
			best = gap
	return best


func _nearest_component_car(car: Node3D, comp: Dictionary) -> Node3D:
	var best: Node3D = null
	var best_gap := INF
	var my_b := _car_box_m(car)
	for c in comp.get("cars", []):
		if c == null or not is_instance_valid(c) or c == car:
			continue
		var gap := _box_edge_gap_m(my_b, _car_box_m(c))
		if gap < best_gap:
			best_gap = gap
			best = c
	return best


## Strict pose check against the connected component. Returns the component car whose 3m
## deck halo the pose satisfies, or null when the pose is not part of the component:
##   1. Same horizontal plane (|dy| <= PLANE_DY_M) as that component car
##   2. Exact 2D OBB deck edge-to-edge <= BRIDGE_EDGE_GAP_M (3.0m)
##   3. No static wall/building/route solid between the decks
##   4. The pose itself is 3D-clear of static obstacles and non-subject car hulls
## Cheap conditions run first so the per-frame latch check stays cheap.
func _pose_connected_host(pos_m: Vector3, rx: Vector3, rz: Vector3, car_half: Vector2,
		car_h: float, car_deck: Vector2, comp: Dictionary,
		static_boxes: Array, nearby_car_boxes: Array, self_car: Node3D = null) -> Node3D:
	var best: Node3D = null
	var best_gap := INF
	for c in comp.get("cars", []):
		if c == null or not is_instance_valid(c) or c == self_car:
			continue
		var cb := _car_box_m(c)
		if absf(pos_m.y - float(cb["pos"].y)) > PLANE_DY_M:
			continue
		var gap_info := Planner3D.obb_edge_distance_xz(
			pos_m, rx, rz, car_deck.x, car_deck.y,
			cb["pos"], cb["rx"], cb["rz"], float(cb["deck_hx"]), float(cb["deck_hz"]))
		var gap_d := float(gap_info["dist"])
		if gap_d > BRIDGE_EDGE_GAP_M:
			continue
		if not Planner3D.is_deck_bridge_clear_3d(gap_info["pt_a"], gap_info["pt_b"], pos_m, cb["pos"], static_boxes):
			continue
		if gap_d < best_gap:
			best_gap = gap_d
			best = c
	if best == null:
		return null
	if not Planner3D.is_point_clear_3d(pos_m, rx, rz, car_half, car_h, static_boxes, nearby_car_boxes):
		return null
	return best


## Strict check: car currently satisfies the connected-component criterion (see above).
func _is_car_connected_to_component(car: Node3D, comp: Dictionary,
		static_boxes: Array, nearby_car_boxes: Array) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	var my_b := _car_box_m(car)
	var host := _pose_connected_host(my_b["pos"], my_b["rx"], my_b["rz"],
		Vector2(float(my_b["hx"]), float(my_b["hz"])), float(my_b["height"]),
		Vector2(float(my_b["deck_hx"]), float(my_b["deck_hz"])),
		comp, static_boxes, nearby_car_boxes, car)
	return host != null


func _anchor_frame_m(anchor: Node3D) -> Dictionary:
	var xf: Transform3D = anchor.curr_transform if "curr_transform" in anchor else anchor.global_transform
	var apos: Vector3 = xf.origin / U
	var afwd := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z)
	afwd = afwd.normalized() if afwd.length_squared() > 1e-4 else Vector3.RIGHT
	var aright := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
	aright = aright.normalized() if aright.length_squared() > 1e-4 else Vector3(-afwd.z, 0.0, afwd.x)
	var avel := Vector3.ZERO
	if "current_speed_mps" in anchor and "direction" in anchor:
		avel = afwd * float(anchor.current_speed_mps)
	elif "world_velocity" in anchor:
		avel = anchor.world_velocity / U
	return {"pos": apos, "fwd": afwd, "right": aright, "vel": avel}


func _dock_rel_goal(anchor: Node3D, rel: Vector3) -> Vector3:
	var af := _anchor_frame_m(anchor)
	return (af["pos"] as Vector3) + (af["right"] as Vector3) * rel.x + Vector3(0.0, rel.y, 0.0) + (af["fwd"] as Vector3) * rel.z


## True when a flat landing (same XZ, host deck y) is clear, inside the 3m deck halo and
## bridge-connected — used to decide whether dock_rel_m.y may be snapped flush to 0.
func _flat_landing_ok(pos_m: Vector3, host: Node3D, rx: Vector3, rz: Vector3,
		car_half: Vector2, car_h: float, car_deck: Vector2,
		static_boxes: Array, car_boxes: Array) -> bool:
	if host == null or not is_instance_valid(host):
		return false
	var hf := _anchor_frame_m(host)
	var hpos: Vector3 = hf["pos"]
	var flat := Vector3(pos_m.x, hpos.y, pos_m.z)
	if not Planner3D.is_point_clear_3d(flat, rx, rz, car_half, car_h, static_boxes, car_boxes):
		return false
	var h_deck := _car_deck_half_m(host)
	var gap := Planner3D.obb_edge_distance_xz(flat, rx, rz, car_deck.x, car_deck.y,
		hpos, hf["right"], hf["fwd"], h_deck.x, h_deck.y)
	if float(gap["dist"]) > BRIDGE_EDGE_GAP_M:
		return false
	return Planner3D.is_deck_bridge_clear_3d(gap["pt_a"], gap["pt_b"], flat, hpos, static_boxes)


## Instant component latch: sets docked/ever_docked/dock_anchor/dock_rel_m right where the
## car currently satisfies the connected-component criterion and brakes smoothly to
## relative rest. Returns false (no latch) while the *settled* host-aligned pose would not
## be part of the component yet (transient in-flight orientation) so a docked car never
## drifts out of the 3m component once it has aligned. When relative speed is high the
## hold target is pushed along the exact acceleration-limited braking distance so the
## deceleration ends at rest with no overshoot.
func _latch_docked_to_component(car: Node3D, comp: Dictionary, host: Node3D, dt: float,
		static_boxes: Array, car_boxes: Array) -> bool:
	if car == null or not is_instance_valid(car) or host == null or not is_instance_valid(host):
		return false
	var car_pos: Vector3 = car.curr_transform.origin / U
	var xf: Transform3D = car.curr_transform
	var my_rx := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
	my_rx = my_rx.normalized() if my_rx.length_squared() > 1e-4 else Vector3.RIGHT
	var my_rz := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z)
	my_rz = my_rz.normalized() if my_rz.length_squared() > 1e-4 else Vector3(-my_rx.z, 0.0, my_rx.x)
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var car_deck := _car_deck_half_m(car)
	var hf := _anchor_frame_m(host)
	var hpos: Vector3 = hf["pos"]
	var hright: Vector3 = hf["right"]
	var hfwd: Vector3 = hf["fwd"]
	var hvel: Vector3 = hf["vel"]
	var pilot_vel: Vector3 = car.get_meta("pilot_vel_m", hvel)
	var rel_vel: Vector3 = pilot_vel - hvel
	var rel_w: Vector3 = car_pos - hpos
	if rel_vel.length() > HOLD_CAPTURE_SPEED_MPS:
		# Per-axis stopping distance of the accel-limited relative-hold controller.
		var brake_k := 1.0 / (2.0 * PILOT_HOLD_ACCEL_MPS2 * 0.92)
		var probe_full: Vector3 = car_pos + Vector3(
			signf(rel_vel.x) * rel_vel.x * rel_vel.x * brake_k,
			signf(rel_vel.y) * rel_vel.y * rel_vel.y * brake_k,
			signf(rel_vel.z) * rel_vel.z * rel_vel.z * brake_k)
		var ahead := probe_full - car_pos
		if ahead.length() > HOLD_BRAKE_AHEAD_MAX_M:
			probe_full = car_pos + ahead.normalized() * HOLD_BRAKE_AHEAD_MAX_M
			ahead = probe_full - car_pos
		# Verify the *settled* (host-aligned) pose. Prefer the exact braking rendezvous,
		# then the largest still-connected fraction so the residual overshoot stays tiny.
		for frac: float in [1.0, 0.72, 0.45, 0.22]:
			if frac < 0.99 and ahead.length() * frac < 0.4:
				continue
			var probe: Vector3 = car_pos + ahead * frac
			if _pose_connected_host(probe, hright, hfwd, car_half, car_h, car_deck, comp, static_boxes, car_boxes, car) == null:
				continue
			if not Planner3D.is_segment_clear_3d(car_pos, probe, my_rx, my_rz, car_half, car_h, static_boxes, car_boxes):
				continue
			rel_w = probe - hpos
			break
	var rel := Vector3(rel_w.dot(hright), clampf(rel_w.y, -PLANE_DY_M, PLANE_DY_M), rel_w.dot(hfwd))
	var settle_w := hpos + hright * rel.x + Vector3(0.0, rel.y, 0.0) + hfwd * rel.z
	if absf(rel.y) > 0.001 and _pose_connected_host(settle_w, hright, hfwd, car_half, car_h, car_deck, comp, static_boxes, car_boxes, car) != null \
			and _flat_landing_ok(car_pos, host, my_rx, my_rz, car_half, car_h, car_deck, static_boxes, car_boxes):
		rel.y = 0.0
		settle_w = hpos + hright * rel.x + Vector3(0.0, rel.y, 0.0) + hfwd * rel.z
	# Only latch when the settled (aligned) formation pose is itself part of the component.
	if _pose_connected_host(settle_w, hright, hfwd, car_half, car_h, car_deck, comp, static_boxes, car_boxes, car) == null:
		return false
	car.set_meta("docked", true)
	car.set_meta("ever_docked", true)
	car.set_meta("dock_anchor", host)
	car.set_meta("dock_rel_m", rel)
	car.set_meta("dock_pick_t", _time)
	car.set_meta("cruise_speed_m", clampf(hvel.length(), 29.0, 35.0))
	car.remove_meta("stationary_hold")
	car.remove_meta("hold_lock")
	_pilot_plans.erase(car.get_instance_id())
	_clear_pursuit_state(car)
	_hold_docked_relative(car, dt)
	return true


func _get_plan_state(car: Node3D) -> Dictionary:
	var cid := car.get_instance_id()
	if not _pilot_plans.has(cid):
		_pilot_plans[cid] = {
			"anchor": null,
			"rel": Vector3.ZERO,
			"waypoints": [],
			"wp_idx": 1,
			"last_plan_t": -1000.0,
			"block_t": 0.0,
			"replan_req": false,
			"unreach_count": 0,
			"macro_mode": false,
		}
	return _pilot_plans[cid]


func _other_pursuer_reserved_goals(self_car: Node3D) -> Array:
	var reserved: Array = []
	for cid in _pilot_plans.keys():
		if cid == self_car.get_instance_id():
			continue
		var st: Dictionary = _pilot_plans[cid]
		var anc = st.get("anchor", null)
		if anc != null and is_instance_valid(anc):
			reserved.append(_dock_rel_goal(anc, st.get("rel", Vector3.ZERO)))
	return reserved


# ================================================================== pursuit stall & stationary hold
func _track_pursuit_stall(car: Node3D, remaining_path_m: float, dt: float) -> bool:
	if not car.has_meta("stall_ref"):
		car.set_meta("stall_ref", remaining_path_m)
		car.set_meta("stall_t", 0.0)
		return false
	var ref_d := float(car.get_meta("stall_ref", remaining_path_m))
	var t := float(car.get_meta("stall_t", 0.0)) + dt
	if remaining_path_m < ref_d - STALL_MIN_PROGRESS_M:
		ref_d = remaining_path_m
		t = 0.0
		car.set_meta("stall_ref", ref_d)
	car.set_meta("stall_t", t)
	return t >= STALL_WINDOW_S


func _clear_pursuit_state(car: Node3D) -> void:
	if car == null or not is_instance_valid(car):
		return
	car.remove_meta("stall_ref")
	car.remove_meta("stall_t")


func _begin_stationary_hold(car: Node3D, anchor: Node3D, boxes: Array, comp_size: int) -> void:
	if car == null or not is_instance_valid(car):
		return
	if anchor == null or not is_instance_valid(anchor) or anchor == car:
		anchor = _get_anchor_car()
	if anchor == null or not is_instance_valid(anchor) or anchor == car:
		return
	var af := _anchor_frame_m(anchor)
	var apos: Vector3 = af["pos"]
	var afwd: Vector3 = af["fwd"]
	var aright: Vector3 = af["right"]
	var cpos: Vector3 = car.curr_transform.origin / U
	var c_half := _car_half_m(car)
	var c_h := _car_height_m(car)
	var sr := Planner3D.static_radius_for_car(c_half)
	var goal_w := cpos
	if not boxes.is_empty() and not Planner3D.is_point_clear_static(goal_w, sr, c_h, boxes):
		goal_w = _push_clear_of_buildings_m(goal_w, sr, boxes, c_h)
	# Hold on the horizontal plane (y == anchor.y) when clear; otherwise stay at current safe altitude.
	var rel_y := goal_w.y - apos.y
	if absf(rel_y) <= 4.0:
		var flat_cand := Vector3(goal_w.x, apos.y, goal_w.z)
		var near_car_boxes := _collect_nearby_car_boxes(flat_cand, 35.0, car)
		if Planner3D.is_point_clear_3d(flat_cand, aright, afwd, c_half, c_h, boxes, near_car_boxes):
			rel_y = 0.0
	var rel_w := goal_w - apos
	car.set_meta("dock_anchor", anchor)
	car.set_meta("dock_rel_m", Vector3(rel_w.dot(aright), rel_y, rel_w.dot(afwd)))
	car.set_meta("docked", true)
	car.set_meta("dock_pick_t", _time)
	car.set_meta("stationary_hold", true)
	car.set_meta("hold_until", _time + HOLD_REATTEMPT_S)
	car.set_meta("hold_player", _player_car)
	car.set_meta("hold_comp_size", comp_size)
	_pilot_plans.erase(car.get_instance_id())
	_clear_pursuit_state(car)
	car.remove_meta("dock_block_t")


func _stationary_hold_active(car: Node3D, comp: Dictionary) -> bool:
	if not bool(car.get_meta("stationary_hold", false)):
		return false
	var anchor = _meta_or(car, "dock_anchor", null)
	if anchor == null or not is_instance_valid(anchor) or anchor == car:
		_end_stationary_hold(car)
		return false
	var same_player: bool = _meta_or(car, "hold_player", null) == _player_car
	var expired: bool = _time >= float(car.get_meta("hold_until", 0.0))
	var size_changed: bool = absi(int(car.get_meta("hold_comp_size", 0)) - int(comp.get("size", 0))) > HOLD_COMP_SIZE_TOLERANCE
	if same_player and not expired and not size_changed:
		return true
	_end_stationary_hold(car)
	return false


func _end_stationary_hold(car: Node3D) -> void:
	if car == null or not is_instance_valid(car):
		return
	car.set_meta("stationary_hold", false)
	car.remove_meta("hold_until")
	car.remove_meta("hold_player")
	car.remove_meta("hold_comp_size")
	car.set_meta("docked", false)
	car.remove_meta("dock_anchor")
	car.remove_meta("dock_rel_m")
	car.remove_meta("dock_pick_t")
	car.remove_meta("dock_block_t")
	_pilot_plans.erase(car.get_instance_id())
	_clear_pursuit_state(car)


func _clear_pilot_state(car: Node3D) -> void:
	if car == null or not is_instance_valid(car):
		return
	for key in ["dock_anchor", "dock_rel_m", "dock_pick_t", "dock_block_t",
			"cruise_lat_m", "cruise_y_off_m", "cruise_speed_m", "slot_target", "slot_speed",
			"stationary_hold", "hold_until", "hold_player", "hold_comp_size",
			"stall_ref", "stall_t", "hold_lock", "pursuit_far", "rel_repick_t", "hold_bump_t",
			"overfly_active", "overfly_t", "overfly_cruise_y"]:
		car.remove_meta(key)
	car.set_meta("docked", false)
	_cancel_car_async_plan(car.get_instance_id())
	_pilot_plans.erase(car.get_instance_id())


func _update_target_arrow() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	var show := bool(_target_car.is_target)
	if _player_car == _target_car:
		show = false
	if _target_state in ["ascent", "landing_descent", "arrived", "departing"]:
		show = false
	_target_car.set_target_arrow_visible(show)
	if show:
		_target_car.update_target_arrow(_time)


# ================================================================== environmental SFX
var _sfx_dt_acc := 0.0

func _update_sfx(dt: float) -> void:
	if Snd == null:
		return
	_sfx_dt_acc += dt
	if _sfx_dt_acc < 0.065:
		return
	var step_dt := _sfx_dt_acc
	_sfx_dt_acc = 0.0
	_update_engine_sfx()
	_update_siren_sfx()
	_update_target_beacon_sfx()
	_update_ascent_sfx()
	_update_horn_sfx(step_dt)


## 当前所有应发出 hover_engine 的车（玩家车 + 最近若干警车/目标车 + 最近一辆普通车流车）。
func _engine_wanted_cars() -> Array:
	var wanted: Array = []
	if _player_car != null and is_instance_valid(_player_car):
		wanted.append(_player_car)
	var escorts: Array = []
	for car in _escorts:
		if is_instance_valid(car) and car.visible and not bool(car.get_meta("retiring_escort", false)):
			escorts.append(car)
	if escorts.size() > 1:
		escorts.sort_custom(func(a, b): return _car_dist2(a) < _car_dist2(b))
	for i in mini(escorts.size(), ENGINE_ESCORT_MAX):
		wanted.append(escorts[i])
	if _target_car != null and is_instance_valid(_target_car) and _target_car.visible and _target_car != _player_car:
		wanted.append(_target_car)
	var flow_car := _nearest_flow_car(60.0)
	if flow_car != null and flow_car != _player_car:
		wanted.append(flow_car)
	return wanted


func _update_engine_sfx() -> void:
	var wanted := _engine_wanted_cars()
	_prune_voice_map(_engine_voices, wanted)
	for car in wanted:
		var key: int = car.get_instance_id()
		var voice: int = int(_engine_voices.get(key, 0))
		if voice == 0 or not Snd.is_playing(voice):
			voice = Snd.loop_on("hover_engine", car, {"gain": 0.0, "prio": 1})
			if voice == 0:
				continue
			_engine_voices[key] = voice
		var raw_power = car.get("engine_power")
		var power: float = clampf(float(raw_power) if raw_power != null else 0.7, 0.0, 1.0)
		var raw_spd = car.get("current_speed_mps")
		var spd: float = float(raw_spd) if raw_spd != null else (float(car.world_velocity.length()) / U if "world_velocity" in car else 0.0)
		var raw_des = car.get("desired_speed_mps")
		var des: float = float(raw_des) if raw_des != null else (float(car.cruise_speed_mps) if "cruise_speed_mps" in car else CRUISE_LOOP)
		var speed01 := clampf(spd / des, 0.0, 1.3) if des > 1.0 else 0.85
		var gain := clampf(0.30 + 0.70 * power, 0.15, 1.0) * clampf(0.65 + 0.35 * speed01, 0.5, 1.1)
		Snd.set_gain(voice, gain)
		Snd.set_rate(voice, clampf(0.82 + 0.30 * power + 0.10 * (speed01 - 1.0), 0.6, 1.6))


## 正在执勤（未退场/未隐藏）的警车循环警报。
func _update_siren_sfx() -> void:
	var wanted: Array = []
	for car in _escorts:
		if not is_instance_valid(car) or not car.visible:
			continue
		if bool(car.get_meta("retiring_escort", false)):
			continue
		if String(car.vehicle_kind).begins_with("police"):
			wanted.append(car)
	if wanted.size() > SIREN_ESCORT_MAX:
		wanted.sort_custom(func(a, b): return _car_dist2(a) < _car_dist2(b))
		wanted = wanted.slice(0, SIREN_ESCORT_MAX)
	_prune_voice_map(_siren_voices, wanted)
	for car in wanted:
		var key: int = car.get_instance_id()
		var voice: int = int(_siren_voices.get(key, 0))
		if voice == 0 or not Snd.is_playing(voice):
			voice = Snd.loop_on("police_siren", car, {"gain": 1.0, "prio": 1})
			if voice == 0:
				continue
			_siren_voices[key] = voice
		Snd.set_gain(voice, 1.0)


## 目标车蓝色信标：生成时一击 + 玩家未登车前持续的空间脉冲。
func _update_target_beacon_sfx() -> void:
	var active: bool = _target_car != null and is_instance_valid(_target_car) and _target_car.visible \
		and _player_car != _target_car and not (_target_state in ["ascent", "landing_descent", "arrived", "departing"])
	if not active:
		if _target_beacon_voice != 0:
			Snd.stop(_target_beacon_voice)
			_target_beacon_voice = 0
		return
	if _target_beacon_voice == 0 or not Snd.is_playing(_target_beacon_voice):
		_target_beacon_voice = Snd.loop_on("target_beacon", _target_car, {"gain": 0.5, "prio": 2})
	else:
		Snd.set_gain(_target_beacon_voice, 0.5)


## 目标车全功率爬升推进器怒吼。
func _update_ascent_sfx() -> void:
	var active: bool = _target_car != null and is_instance_valid(_target_car) and _target_state in ["ascent", "landing_descent"]
	if not active:
		if _ascent_voice != 0:
			Snd.stop(_ascent_voice)
			_ascent_voice = 0
		return
	if _ascent_voice == 0 or not Snd.is_playing(_ascent_voice):
		_ascent_voice = Snd.loop_on("target_ascent", _target_car, {"gain": 1.0, "prio": 4})
	else:
		Snd.set_gain(_ascent_voice, 1.0)


## 玩家贴近或从普通车流车顶上方跃过时按冷却鸣笛。
func _update_horn_sfx(dt: float) -> void:
	_horn_cd = maxf(0.0, _horn_cd - dt)
	if _horn_cd > 0.0:
		return
	var flow_car := _nearest_flow_car(HORN_NEAR_M)
	if flow_car == null or flow_car == _player_car:
		return
	var p := _player_pos()
	if p == Vector3.INF:
		return
	var car_pos: Vector3 = flow_car.curr_transform.origin
	var horizontal := Vector2(p.x - car_pos.x, p.z - car_pos.z).length()
	var above_m := (p.y - car_pos.y) * 0.547
	var jumping_over := _is_player_airborne() and above_m > HORN_JUMP_LOW_M and above_m < HORN_JUMP_HIGH_M
	if jumping_over or horizontal < HORN_APPROACH_M * U:
		Snd.play_at("car_horn", car_pos + Vector3(0.0, 1.2 * U, 0.0), {"gain": 1.1, "prio": 2})
		_horn_cd = HORN_COOLDOWN_S


func _nearest_flow_car(max_dist_m: float) -> Node3D:
	if _flow == null:
		return null
	var p := _player_pos()
	if p == Vector3.INF:
		return null
	var best: Node3D = null
	var best_d2 := (max_dist_m * U) * (max_dist_m * U)
	if _car_cache_serial == _step_serial and not _car_cache_boxes.is_empty():
		for cb in _car_cache_boxes:
			var car: Node3D = cb["car"]
			if car == null or not is_instance_valid(car) or not car.visible or String(car.group) != "flow":
				continue
			var d2: float = car.curr_transform.origin.distance_squared_to(p)
			if d2 < best_d2:
				best_d2 = d2
				best = car
		return best
	var flow_list: Array = _flow.cars if ("cars" in _flow) else _flow.get_cars()
	for car in flow_list:
		if not is_instance_valid(car) or not car.visible:
			continue
		var d2: float = car.curr_transform.origin.distance_squared_to(p)
		if d2 < best_d2:
			best_d2 = d2
			best = car
	return best


func _car_dist2(car) -> float:
	var p := _player_pos()
	if p == Vector3.INF:
		return 1e12
	return car.curr_transform.origin.distance_squared_to(p)


func _prune_voice_map(map: Dictionary, wanted: Array) -> void:
	for key in map.keys():
		var keep := false
		for car in wanted:
			if car.get_instance_id() == key:
				keep = true
				break
		if not keep:
			Snd.stop(int(map[key]))
			map.erase(key)


func _stop_all_sfx() -> void:
	if Snd == null:
		return
	for key in _engine_voices.keys():
		Snd.stop(int(_engine_voices[key]))
	_engine_voices.clear()
	for key in _siren_voices.keys():
		Snd.stop(int(_siren_voices[key]))
	_siren_voices.clear()
	if _target_beacon_voice != 0:
		Snd.stop(_target_beacon_voice)
		_target_beacon_voice = 0
	if _ascent_voice != 0:
		Snd.stop(_ascent_voice)
		_ascent_voice = 0


func _exit_tree() -> void:
	_drain_all_async_plans()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_drain_all_async_plans()
	_stop_all_sfx()
	_car_box_cache.clear()
	_plat_cache.clear()


func _is_clear_of_other_cars_m(cand_m: Vector3, car_half_m: Vector2, avoid_cars: Array = [],
		self_car: Node3D = null, cand_fwd := Vector3.ZERO, car_height_m := 4.6) -> bool:
	var fwd := Vector3(cand_fwd.x, 0.0, cand_fwd.z)
	if fwd.length_squared() < 1e-4:
		var cf := _corridor_frame_m(cand_m)
		fwd = cf["fwd"]
	else:
		fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var nearby_boxes := _collect_nearby_car_boxes(cand_m, 36.0, self_car, avoid_cars)
	return Planner3D.is_point_clear_cars(cand_m, right, fwd, car_half_m.x, car_half_m.y, car_height_m, nearby_boxes)


## Last-resort emergency anti-clipping guard against other cars.
func _push_clear_of_cars_m(car: Node3D, pos_m: Vector3, fwd: Vector3, boxes: Array, allow_lift := false) -> Dictionary:
	var p := pos_m
	var pushed_xz := Vector3.ZERO
	var f := Vector3(fwd.x, 0.0, fwd.z)
	f = f.normalized() if f.length_squared() > 1e-4 else Vector3.RIGHT
	var r := Vector3(-f.z, 0.0, f.x)
	var my_half := _car_half_m(car)
	var my_h := _car_height_m(car)
	var my_r := Planner3D.static_radius_for_car(my_half)
	var is_player_on_me: bool = (_player_car != null and is_instance_valid(_player_car) and _player_car == car)
	var self_id := car.get_instance_id()
	var use_cache: bool = (_car_cache_serial == _step_serial and _car_cache_center != Vector3.INF \
			and p.distance_to(_car_cache_center) + 32.0 <= _car_cache_radius)
	var nearby: Array = _car_cache_boxes if use_cache else _collect_nearby_car_boxes(p, 32.0, car)
	if nearby.is_empty():
		return {"pos": p, "push_xz": Vector3.ZERO, "lifted": false, "other_vel": Vector3.ZERO}
	var lifted := false
	var hit_other_vel := Vector3.ZERO
	var hit_other_count := 0
	for _pass_i in 3:
		var moved := false
		for ob_raw in nearby:
			var oc_node: Node3D = ob_raw["car"]
			if oc_node == null or not is_instance_valid(oc_node) or not oc_node.visible or oc_node.get_instance_id() == self_id:
				continue
			var ob: Dictionary = ob_raw
			if use_cache and "group" in oc_node and String(oc_node.group) != "flow":
				var op_now: Vector3 = oc_node.curr_transform.origin / U
				if absf(op_now.x - p.x) > 28.0 or absf(op_now.z - p.z) > 28.0 or absf(op_now.y - p.y) > 16.0:
					continue
				ob = _car_box_m(oc_node)
			var op: Vector3 = ob["pos"]
			if absf(op.x - p.x) > 28.0 or absf(op.z - p.z) > 28.0 or absf(op.y - p.y) > 16.0:
				continue
			var y_min_a := p.y - my_h
			var y_max_a := p.y + CAR_PLAYER_HEADROOM_M
			if not _boxes_overlap_y(y_min_a, y_max_a, float(ob["y_min"]), float(ob["y_max"])):
				continue
			var ob_rx: Vector3 = ob["rx"]
			var ob_rz: Vector3 = ob["rz"]
			var ob_hx: float = float(ob["hx"])
			var ob_hz: float = float(ob["hz"])
			if not Planner3D._obb_overlaps_fast(p.x, p.z, r.x, r.z, f.x, f.z, my_half.x, my_half.y,
					op.x, op.z, ob_rx.x, ob_rx.z, ob_rz.x, ob_rz.z, ob_hx, ob_hz, CAR_SEP_MARGIN_M):
				continue
			var ov := _obb_overlap_xz(
				p, r, f, my_half.x, my_half.y,
				op, ob_rx, ob_rz, ob_hx, ob_hz, CAR_SEP_MARGIN_M
			)
			if not bool(ov["hit"]):
				continue
			if is_instance_valid(oc_node) and "world_velocity" in oc_node:
				hit_other_vel += (oc_node.world_velocity as Vector3) / U
				hit_other_count += 1
			var push_vec: Vector3 = ov["push"]
			var pen: float = float(ov["pen"])
			if is_player_on_me:
				var cand_g := p + push_vec
				if _is_spot_clear_m(cand_g, my_r, boxes, my_h):
					p = cand_g
					pushed_xz += push_vec
					moved = true
				else:
					var gentle := push_vec.limit_length(minf(pen, 1.2))
					var cand_g2 := p + gentle
					if _is_spot_clear_m(cand_g2, my_r, boxes, my_h):
						p = cand_g2
						pushed_xz += gentle
						moved = true
				continue
			var lift_target_y := float(ob["y_max"]) + my_h + 0.35
			var lift_need := lift_target_y - p.y
			var cand_xz := p + push_vec
			var xz_clear := _is_spot_clear_m(cand_xz, my_r, boxes, my_h)
			var lift_clear := lift_need > 0.0 and _is_spot_clear_m(Vector3(p.x, lift_target_y, p.z), my_r, boxes, my_h)
			if allow_lift and lift_clear and (not xz_clear or lift_need <= 0.35):
				p.y = maxf(p.y, lift_target_y)
				lifted = true
				moved = true
			elif xz_clear:
				p = cand_xz
				pushed_xz += push_vec
				moved = true
			elif lift_clear:
				p.y = maxf(p.y, lift_target_y)
				lifted = true
				moved = true
			else:
				var drop_target_y := float(ob["y_min"]) - CAR_PLAYER_HEADROOM_M - 0.35
				if drop_target_y >= Planner3D.MIN_SAFE_WORLD_Y_M + 8.0 and _is_spot_clear_m(Vector3(p.x, drop_target_y, p.z), my_r, boxes, my_h):
					p.y = drop_target_y
					lifted = true
					moved = true
				else:
					p = cand_xz
					pushed_xz += push_vec
					moved = true
		if not moved:
			break
	if hit_other_count > 0:
		hit_other_vel /= float(hit_other_count)
	return {"pos": p, "push_xz": pushed_xz, "lifted": lifted, "other_vel": hit_other_vel}


func _find_corridor_gap_m(pos_m: Vector3, car_half_m: Vector2, avoid_cars: Array = [],
		self_car: Node3D = null, car_height_m := 4.6) -> Dictionary:
	var cf := _corridor_frame_m(pos_m)
	var rt: RefCounted = cf["rt"]
	var base_s: float = float(cf["s"])
	var cur_lat: float = float(cf["lat"])
	var boxes := _get_static_obstacles_m(pos_m, 95.0)
	var car_r := Planner3D.static_radius_for_car(car_half_m)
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
			if not _is_spot_clear_m(cand, car_r, boxes, car_height_m):
				continue
			if not _is_clear_of_other_cars_m(cand, car_half_m, avoid_cars, self_car, tfwd, car_height_m):
				continue
			return {"pos": cand, "lat": float(lane_lat), "y_off": clampf(float(cf["y_off"]), -2.0, 4.0), "found": true}
	var fallback: Vector3 = (cf["center"] as Vector3) + Vector3(0.0, 9.0, 0.0)
	return {"pos": fallback, "lat": 0.0, "y_off": 9.0, "found": false}


func _pick_clear_dock_m(anchor: Node3D, pref_side: float, z_off_m: float, car_half_m: Vector2,
		avoid_cars: Array = [], self_car: Node3D = null) -> Vector3:
	var af := _anchor_frame_m(anchor)
	var pos_m: Vector3 = af["pos"]
	var fwd: Vector3 = af["fwd"]
	var right: Vector3 = af["right"]
	var a_half := _car_half_m(anchor)
	var lat_step := a_half.x + car_half_m.x + CAR_SEP_MARGIN_M + 0.5
	var lon := a_half.y + car_half_m.y + CAR_SEP_MARGIN_M + 0.6
	var self_h := _car_height_m(self_car)
	var side_s := 1.0 if pref_side >= 0.0 else -1.0
	var avoid_all := avoid_cars.duplicate()
	if not avoid_all.has(anchor):
		avoid_all.append(anchor)
	var candidates := [
		pos_m + right * (side_s * 35.5) + fwd * z_off_m,
		pos_m + right * (side_s * lat_step) + fwd * z_off_m,
		pos_m - right * (side_s * lat_step) + fwd * z_off_m,
		pos_m + fwd * (lon + z_off_m),
		pos_m - fwd * (lon + z_off_m),
		pos_m + right * (side_s * lat_step) - fwd * (z_off_m * 0.5) + Vector3(0.0, 10.5, 0.0),
		pos_m + Vector3(0.0, 10.5, 0.0),
	]
	var boxes := _get_static_obstacles_m(pos_m, 95.0)
	var car_r := Planner3D.static_radius_for_car(car_half_m)
	for cand_v in candidates:
		var cand: Vector3 = cand_v
		if not _is_spot_clear_m(cand, car_r, boxes, self_h):
			continue
		if not _is_clear_of_other_cars_m(cand, car_half_m, avoid_all, self_car, fwd, self_h):
			continue
		return cand
	var gap := _find_corridor_gap_m(pos_m, car_half_m, avoid_all, self_car, self_h)
	return gap["pos"]


# ================================================================== clean 3D waypoint follower
## Critically-damped 3D aerial flight controller. Zero reactive vector-field fighting:
## follows either a 3D A* waypoint (is_final_wp selects arrival damping vs cruise-through)
## or holds a relative dock / corridor cruise smoothly, with last-resort depenetration only.
## Returns true if emergency depenetration triggered (caller may request rate-limited replan).
func _step_aerial_car(car: Node3D, wp_m: Vector3, goal_vel_m: Vector3, goal_fwd: Vector3,
		dt: float, holding_dock := false, is_final_wp := true, final_goal_m := Vector3.INF,
		catch_up := false, max_hspeed_mps := -1.0, max_vspeed_mps := -1.0) -> bool:
	var h_max := max_hspeed_mps if max_hspeed_mps > 0.0 else PILOT_MAX_REL_HSPEED_MPS
	var v_max := max_vspeed_mps if max_vspeed_mps > 0.0 else PILOT_MAX_VSPEED_MPS
	var prev_xf: Transform3D = car.curr_transform
	var pos_m: Vector3 = prev_xf.origin / U
	var vel_m: Vector3 = car.get_meta("pilot_vel_m", goal_vel_m)
	var to_wp := wp_m - pos_m
	var h_err := Vector3(to_wp.x, 0.0, to_wp.z)
	var hdist := h_err.length()
	var dy := to_wp.y
	var dist := to_wp.length()
	var final_m := wp_m if final_goal_m == Vector3.INF else final_goal_m
	var final_hdist := Vector2(final_m.x - pos_m.x, final_m.z - pos_m.z).length()

	var desired_vel := goal_vel_m
	var high_speed: bool = (h_max > 60.0) or (car == _target_car and _target_state in ["ascent", "landing_descent"])
	var h_accel := (46.0 if high_speed else 28.0) if car == _target_car else (82.0 if high_speed else PILOT_H_ACCEL_MPS2)
	var v_accel := (34.0 if high_speed else 22.0) if car == _target_car else (48.0 if high_speed else PILOT_V_ACCEL_MPS2)
	if holding_dock:
		h_accel = PILOT_HOLD_ACCEL_MPS2
		v_accel = PILOT_HOLD_ACCEL_MPS2
		var hold_spd := goal_vel_m.length()
		if dist > HOLD_STOP_DIST_M and hold_spd > 1.0 and not catch_up:
			# Corridor lookahead cruise target: steer smoothly at stream speed.
			desired_vel = (to_wp / dist) * hold_spd
		else:
			# Critically-damped relative hold: zero overshoot, zero jitter.
			var corr_h := Vector3.ZERO
			if hdist > 0.03:
				var ch_spd := minf(hdist * 1.6, minf(6.5, sqrt(2.0 * 14.0 * hdist)))
				corr_h = (h_err / hdist) * ch_spd
			var corr_y := 0.0
			if absf(dy) > 0.02:
				var cy_spd := minf(absf(dy) * 2.6, minf(6.0, sqrt(2.0 * 16.0 * absf(dy))))
				corr_y = signf(dy) * cy_spd
			desired_vel = goal_vel_m + corr_h + Vector3(0.0, corr_y, 0.0)
	else:
		# Following a 3D A* smoothed waypoint: preserve exact 3D segment slope AND apply
		# continuous braking curve to final_hdist so approaching cars NEVER overshoot the dock!
		var brake_h_cap := sqrt(2.0 * (h_accel * 0.55) * maxf(final_hdist, 0.0))
		if is_final_wp:
			var max_h_arr := minf(h_max, minf(hdist * 2.6, brake_h_cap))
			var max_v_arr := minf(v_max, minf(absf(dy) * 3.0, sqrt(2.0 * 28.0 * absf(dy))))
			var rate := 1e9
			if hdist > 0.20:
				rate = minf(rate, max_h_arr / hdist)
			if absf(dy) > 0.20:
				rate = minf(rate, max_v_arr / absf(dy))
			var rel_v := Vector3.ZERO
			if rate < 1e8:
				rel_v = to_wp * rate
			else:
				rel_v = Vector3(h_err.x * 2.6, dy * 3.0, h_err.z * 2.6)
			desired_vel = goal_vel_m + rel_v
		else:
			var max_h_seg := h_max if ((h_max > 60.0 or car == _target_car) and final_goal_m == Vector3.INF) else minf(h_max, maxf(brake_h_cap, 4.0))
			var t_h := hdist / max_h_seg
			var t_v := absf(dy) / v_max
			var t_seg := maxf(t_h, t_v)
			var rel_v := (to_wp / t_seg) if t_seg > 0.005 else Vector3.ZERO
			desired_vel = goal_vel_m + rel_v

	var cur_vh := Vector2(vel_m.x, vel_m.z)
	var des_vh := Vector2(desired_vel.x, desired_vel.z)
	var nxt_vh := cur_vh.move_toward(des_vh, h_accel * dt)
	vel_m = Vector3(nxt_vh.x, move_toward(vel_m.y, desired_vel.y, v_accel * dt), nxt_vh.y)

	var raw_next_m := pos_m + vel_m * dt
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var static_r := Planner3D.static_radius_for_car(car_half)
	var boxes: Array
	var cid := car.get_instance_id()
	var nsc = _near_static_by_car.get(cid, null)
	if nsc is Dictionary and raw_next_m.distance_squared_to(nsc["center"]) <= 1225.0:
		boxes = nsc["boxes"]
	else:
		boxes = _get_static_obstacles_m(raw_next_m, 75.0)
		_near_static_by_car[cid] = {"center": raw_next_m, "boxes": boxes}
	var next_m := _push_clear_of_buildings_m(raw_next_m, static_r, boxes, car_h)
	var emergency_hit := false
	var push_diff := next_m - raw_next_m
	if push_diff.length_squared() > 0.0025:
		emergency_hit = true
		var n_out := push_diff.normalized()
		var vn := vel_m.dot(n_out)
		if vn < 0.0:
			vel_m -= n_out * vn

	# Smooth yaw: align with anchor forward when close to dock or holding; else follow flight velocity.
	var vel_h := Vector3(vel_m.x, 0.0, vel_m.z)
	var fwd_goal := goal_fwd
	if not holding_dock and final_hdist > 14.0 and vel_h.length_squared() > 9.0:
		fwd_goal = vel_h.normalized()
	elif holding_dock and dist > HOLD_STOP_DIST_M and vel_h.length_squared() > 9.0:
		fwd_goal = vel_h.normalized()
	if fwd_goal.length_squared() < 0.04:
		fwd_goal = Vector3.RIGHT
	fwd_goal = fwd_goal.normalized()

	var prev_fwd := Vector3(-prev_xf.basis.z.x, 0.0, -prev_xf.basis.z.z)
	prev_fwd = prev_fwd.normalized() if prev_fwd.length_squared() > 0.04 else fwd_goal
	var yaw_diff := prev_fwd.signed_angle_to(fwd_goal, Vector3.UP)
	var max_yaw_step := (2.1 if high_speed else 4.2) * dt
	var yaw_ease := clampf((4.5 if high_speed else 7.0) * dt, 0.0, 1.0)
	var yaw_step := clampf(yaw_diff * yaw_ease, -max_yaw_step, max_yaw_step)
	var steer_fwd := prev_fwd.rotated(Vector3.UP, yaw_step)
	steer_fwd = steer_fwd.normalized() if steer_fwd.length_squared() > 0.04 else fwd_goal

	# Last-resort car-vs-car depenetration guard (cancels only RELATIVE inward velocity!).
	var car_sep := _push_clear_of_cars_m(car, next_m, steer_fwd, boxes, not holding_dock)
	var sep_pos: Vector3 = car_sep["pos"]
	if sep_pos.distance_squared_to(next_m) > 0.0025:
		emergency_hit = true
		next_m = _push_clear_of_buildings_m(sep_pos, static_r, boxes, car_h)
		var cpush: Vector3 = car_sep["push_xz"]
		if cpush.length_squared() > 1e-4:
			var cn := Vector3(cpush.x, 0.0, cpush.z).normalized()
			var other_v: Vector3 = car_sep.get("other_vel", goal_vel_m)
			var rel_into := vel_m - other_v
			var cvn := rel_into.dot(cn)
			if cvn < 0.0:
				vel_m -= cn * cvn
		if bool(car_sep["lifted"]) and vel_m.y < 0.0:
			vel_m.y = 0.0

	car.set_meta("pilot_vel_m", vel_m)
	# Strictly pitch/roll-level deck (pitch = 0, bank = 0) so standing players never glitch.
	var basis := Basis.looking_at(steer_fwd, Vector3.UP)
	var bob_key: int = _det_car_slot(car) if _external_step else int(car.get_instance_id())
	var bob_off := 0.0 if (holding_dock or car == _target_car) else sin(_convoy_time * 1.5 + float(bob_key % 97)) * 0.010
	var prev_bob := float(car.get_meta("bob_off", 0.0))
	car.set_meta("bob_off", bob_off)
	var final_m_pos := next_m + Vector3(0.0, bob_off - prev_bob, 0.0)
	if absf(bob_off - prev_bob) > 1e-4:
		final_m_pos = _push_clear_of_buildings_m(final_m_pos, static_r, boxes, car_h)
	var next_xf := Transform3D(basis, final_m_pos * U)
	car.set_motion(next_xf, prev_xf, dt)
	return emergency_hit


func _remaining_path_length_m(car_pos_m: Vector3, anchor: Node3D, waypoints: Array, wp_idx: int) -> float:
	if waypoints.is_empty() or anchor == null or not is_instance_valid(anchor):
		return 0.0
	var af := _anchor_frame_m(anchor)
	var apos: Vector3 = af["pos"]
	var aright: Vector3 = af["right"]
	var afwd: Vector3 = af["fwd"]
	var idx := clampi(wp_idx, 0, waypoints.size() - 1)
	var cur_w := Planner3D.local_to_world(waypoints[idx], apos, aright, afwd)
	var total := car_pos_m.distance_to(cur_w)
	var prev_w := cur_w
	for j in range(idx + 1, waypoints.size()):
		var nxt_w := Planner3D.local_to_world(waypoints[j], apos, aright, afwd)
		total += prev_w.distance_to(nxt_w)
		prev_w = nxt_w
	return total


## Shared 3D A* + string-pulling pursuit, strict horizontal docking, and calm stationary hold
## for police escorts, the target car AND final-wave cars. `_pref_side` is kept for call-site
## compatibility (the component planner picks the nearest valid halo pose instead of one slot).
func _step_pursuer_car(car: Node3D, comp: Dictionary, pcar: Node3D, avoid_list: Array,
		_pref_side: float, dt: float) -> void:
	# 1. Active zero-jitter stationary hold (until player switches car / comp changes / cooldown expires).
	if _stationary_hold_active(car, comp):
		if _hold_docked_relative(car, dt):
			return
		_end_stationary_hold(car)

	# 2. Already docked to a valid host car in the 3m connected component -> calm relative hold.
	var d_anchor = _meta_or(car, "dock_anchor", null)
	if bool(car.get_meta("docked", false)) and _comp_has(comp, d_anchor):
		if _hold_docked_relative(car, dt):
			return
		car.set_meta("docked", false)

	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")

	var car_pos: Vector3 = car.curr_transform.origin / U
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var state := _get_plan_state(car)
	var pcar_pos: Vector3 = pcar.curr_transform.origin / U
	var my_cid := car.get_instance_id()
	if _inflight_plan_jobs.has(my_cid):
		var ajob: Dictionary = _inflight_plan_jobs[my_cid]
		var atid := int(ajob["task_id"])
		if WorkerThreadPool.is_task_completed(atid):
			WorkerThreadPool.wait_for_task_completion(atid)
			_async_planner_pool.append(ajob["planner"])
			_inflight_plan_jobs.erase(my_cid)
			var ares: Dictionary = (ajob["out"] as Array)[0]
			if bool(ares.get("reachable", false)):
				var is_mac := bool(ares.get("macro", false))
				var h_id := int(ares.get("host_id", ajob.get("anchor_id", -1)))
				var host_obj = instance_from_id(h_id) if h_id != -1 else null
				var host_c: Node3D = (host_obj as Node3D) if (host_obj != null and is_instance_valid(host_obj) and host_obj is Node3D) else pcar
				if host_c != null and is_instance_valid(host_c):
					var haf_a := _anchor_frame_m(host_c)
					var p_pos_a: Vector3 = ajob["paf_pos"]
					var p_rx_a: Vector3 = ajob["paf_right"]
					var p_rz_a: Vector3 = ajob["paf_fwd"]
					var wps_h: Array = []
					for wp_a in (ares["waypoints_local"] as Array):
						var wpw_a := Planner3D.local_to_world(wp_a, p_pos_a, p_rx_a, p_rz_a)
						wps_h.append(Planner3D.world_to_local(wpw_a, haf_a["pos"], haf_a["right"], haf_a["fwd"]))
					var gw_a := Planner3D.local_to_world(ares["goal_local"], p_pos_a, p_rx_a, p_rz_a)
					state["anchor"] = host_c
					state["rel"] = Planner3D.world_to_local(gw_a, haf_a["pos"], haf_a["right"], haf_a["fwd"])
					state["waypoints"] = wps_h
					state["wp_idx"] = 1
					state["last_plan_t"] = _time
					state["replan_req"] = false
					state["block_t"] = 0.0
					state["unreach_count"] = 0
					state["macro_mode"] = is_mac
			else:
				state["last_plan_t"] = _time
				state["replan_req"] = false
				state["unreach_count"] = int(state.get("unreach_count", 0)) + 1

	# 3. INSTANT connected-component latch: no velocity / plane-alignment / per-frame
	#    stagger / distance-to-player gates. The moment the car satisfies the strict
	#    plane+3m-deck-gap+unobstructed-bridge+collision-free criterion against ANY car
	#    of the component, it docks right there and brakes smoothly to relative rest
	#    instead of flying on toward some single pre-picked slot.
	var nearest_comp_dist := INF
	for cc in comp.get("cars", []):
		if cc == null or not is_instance_valid(cc) or cc == car:
			continue
		var ccd := car_pos.distance_to(cc.curr_transform.origin / U)
		if ccd < nearest_comp_dist:
			nearest_comp_dist = ccd
	if nearest_comp_dist <= LATCH_NEAR_R_M:
		var local_static := _get_static_obstacles_m(car_pos, 52.0)
		var local_cars := _collect_nearby_car_boxes(car_pos, 34.0, car, avoid_list)
		if _is_car_connected_to_component(car, comp, local_static, local_cars):
			var connected_host := _nearest_component_car(car, comp)
			if connected_host != null and is_instance_valid(connected_host):
				if _latch_docked_to_component(car, comp, connected_host, dt, local_static, local_cars):
					return

	# 4. Decide whether a 3D A* replan is needed (staggered per-car checks + conflict debounce + frame budget!).
	var cid_bits := (_det_car_slot(car) if _external_step else int(car.get_instance_id())) & 15
	var cid_stagger := float(cid_bits) * 0.013
	var eff_replan_iv := REPLAN_INTERVAL_S + cid_stagger * 1.4
	var eff_chk_iv := 0.10 + cid_stagger * 0.5
	var cur_anchor = state.get("anchor", null)
	var cur_wps: Array = state.get("waypoints", [])
	var cur_idx: int = int(state.get("wp_idx", 1))
	var anchor_valid: bool = cur_anchor != null and is_instance_valid(cur_anchor) and _comp_has(comp, cur_anchor)
	var plan_age := _time - float(state.get("last_plan_t", -1000.0))
	var need_replan := (not anchor_valid) or cur_wps.size() < 2
	if not need_replan and bool(state.get("replan_req", false)) and plan_age >= EMERGENCY_REPLAN_MIN_S + cid_stagger * 0.5:
		need_replan = true

	# Staggered upcoming-segment obstruction check and periodic full-path validation.
	var seg_chk_due: bool = (_time - float(state.get("last_chk_t", -float(cid_bits) * 0.007))) >= eff_chk_iv
	if not need_replan and (plan_age >= eff_replan_iv or (seg_chk_due and plan_age >= EMERGENCY_REPLAN_MIN_S)):
		state["last_chk_t"] = _time
		var af_chk := _anchor_frame_m(cur_anchor)
		var wp_idx_clamped := clampi(cur_idx, 0, cur_wps.size() - 1)
		var next_wp_w := Planner3D.local_to_world(cur_wps[wp_idx_clamped], af_chk["pos"], af_chk["right"], af_chk["fwd"])
		var mid_seg := (car_pos + next_wp_w) * 0.5
		var seg_r := car_pos.distance_to(next_wp_w) * 0.5 + 24.0
		var seg_static := _get_static_obstacles_m(mid_seg, seg_r)
		var seg_cars := _collect_nearby_car_boxes(mid_seg, seg_r, car, avoid_list)
		if not Planner3D.is_segment_clear_static(car_pos, next_wp_w, Planner3D.static_radius_for_car(car_half), car_h, seg_static):
			state["car_conf_n"] = 0
			need_replan = true
		elif not Planner3D.is_point_clear_cars(next_wp_w, af_chk["right"], af_chk["fwd"], car_half.x, car_half.y, car_h, seg_cars) 				or not Planner3D.is_segment_clear_cars(car_pos, next_wp_w, af_chk["right"], af_chk["fwd"], car_half.x, car_half.y, car_h, seg_cars):
			# Dynamic car-vs-car conflict debounce: avoid simultaneous mutual ping-pong replanning!
			var conf_n := int(state.get("car_conf_n", 0)) + 1
			state["car_conf_n"] = conf_n
			if car != _target_car and conf_n >= 2:
				need_replan = true
			elif car == _target_car and conf_n >= 3:
				need_replan = true
		else:
			state["car_conf_n"] = 0
		if not need_replan and plan_age >= eff_replan_iv:
			# Periodic check: validate remaining segments + final dock slot. Keep smooth path if still clear!
			var full_ok := not bool(state.get("macro_mode", false))
			if full_ok:
				var cur_goal_w := Planner3D.local_to_world(state["rel"], af_chk["pos"], af_chk["right"], af_chk["fwd"])
				var g_static := _get_static_obstacles_m(cur_goal_w, 45.0)
				var g_cars := _collect_nearby_car_boxes(cur_goal_w, 45.0, car, avoid_list)
				if not Planner3D.is_point_clear_3d(cur_goal_w, af_chk["right"], af_chk["fwd"], car_half, car_h, g_static, g_cars):
					var bt := float(state.get("block_t", 0.0)) + plan_age
					state["block_t"] = bt
					if bt >= 0.35:
						full_ok = false
				else:
					state["block_t"] = 0.0
				if full_ok:
					var prev_p := next_wp_w
					for si in range(wp_idx_clamped + 1, cur_wps.size()):
						var nxt_p := Planner3D.local_to_world(cur_wps[si], af_chk["pos"], af_chk["right"], af_chk["fwd"])
						var smid := (prev_p + nxt_p) * 0.5
						var sr_seg := prev_p.distance_to(nxt_p) * 0.5 + 20.0
						if not Planner3D.is_segment_clear_3d(prev_p, nxt_p, af_chk["right"], af_chk["fwd"], car_half, car_h,
								_get_static_obstacles_m(smid, sr_seg), _collect_nearby_car_boxes(smid, sr_seg, car, avoid_list)):
							full_ok = false
							break
						prev_p = nxt_p
				if full_ok:
					# The committed goal must still be a connected pose of the moving component;
					# otherwise replan toward the whole component again instead of drifting off it.
					var g_host := _pose_connected_host(cur_goal_w, af_chk["right"], af_chk["fwd"], car_half,
							car_h, _car_deck_half_m(car), comp, g_static, g_cars, car)
					if g_host == null:
						full_ok = false
			if full_ok:
				state["last_plan_t"] = _time
			else:
				need_replan = true

	# 5. Execute 3D A* + string-pulling replan when needed (off-thread WorkerThreadPool in live play!).
	if _inflight_plan_jobs.has(my_cid):
		if anchor_valid and cur_wps.size() >= 2:
			need_replan = false
		else:
			var paf_wait := _anchor_frame_m(pcar)
			_step_aerial_car(car, car_pos, paf_wait["vel"], paf_wait["fwd"], dt, true)
			return
	if need_replan and not _in_sync_advance and _inflight_plan_jobs.size() < 6:
		var plan_mid_q := (car_pos + pcar_pos) * 0.5
		var plan_r_q := clampf(car_pos.distance_to(pcar_pos) * 0.5 + 72.0, 95.0, 210.0)
		var sboxes_q := _get_static_obstacles_m(plan_mid_q, plan_r_q).duplicate()
		var cboxes_raw := _collect_nearby_car_boxes(plan_mid_q, plan_r_q, car, avoid_list)
		var comp_cars_q: Array = comp.get("cars", [])
		var comp_boxes_q: Array = []
		var comp_src_q: Array = []
		for cc_q in comp_cars_q:
			if cc_q == null or not is_instance_valid(cc_q) or cc_q == car:
				continue
			comp_boxes_q.append(_car_box_m(cc_q))
			comp_src_q.append(cc_q)
		var p_anchor_q: Node3D = pcar if (pcar != null and is_instance_valid(pcar)) else _get_anchor_car()
		if (p_anchor_q == null or not is_instance_valid(p_anchor_q) or p_anchor_q == car) and not comp_src_q.is_empty():
			p_anchor_q = comp_src_q[0]
		if not comp_boxes_q.is_empty() and p_anchor_q != null and is_instance_valid(p_anchor_q):
			var paf_q := _anchor_frame_m(p_anchor_q)
			var sloc_q := Planner3D.world_to_local(car_pos, paf_q["pos"], paf_q["right"], paf_q["fwd"])
			var resv_q := _other_pursuer_reserved_goals(car)
			var deck_h_q := _car_deck_half_m(car)
			# Instant 0-expansion main-thread line-of-sight check (<0.1ms):
			var fast_res: Dictionary = _get_planner().plan_path_to_component_local(
				sloc_q, paf_q["pos"], paf_q["right"], paf_q["fwd"],
				car_half, deck_h_q, car_h, comp_boxes_q, sboxes_q, cboxes_raw, resv_q, 0, true)
			if bool(fast_res.get("reachable", false)):
				var fh_i := int(fast_res.get("host_index", -1))
				var fh_c: Node3D = (comp_src_q[fh_i] as Node3D) if (fh_i >= 0 and fh_i < comp_src_q.size()) else p_anchor_q
				var fh_af := _anchor_frame_m(fh_c)
				var fwps: Array = []
				for fwp in (fast_res["waypoints_local"] as Array):
					var fwpw := Planner3D.local_to_world(fwp, paf_q["pos"], paf_q["right"], paf_q["fwd"])
					fwps.append(Planner3D.world_to_local(fwpw, fh_af["pos"], fh_af["right"], fh_af["fwd"]))
				var fgw := Planner3D.local_to_world(fast_res["goal_local"], paf_q["pos"], paf_q["right"], paf_q["fwd"])
				state["anchor"] = fh_c
				state["rel"] = Planner3D.world_to_local(fgw, fh_af["pos"], fh_af["right"], fh_af["fwd"])
				state["waypoints"] = fwps
				state["wp_idx"] = 1
				state["last_plan_t"] = _time
				state["replan_req"] = false
				state["block_t"] = 0.0
				state["unreach_count"] = 0
				state["macro_mode"] = false
				need_replan = false
			else:
				# Dispatch heavy 3D A* onto WorkerThreadPool so main thread has ZERO frame spike!
				var w_planner := _acquire_async_planner()
				var w_comp := _strip_boxes_for_worker(comp_boxes_q)
				var w_cars := _strip_boxes_for_worker(cboxes_raw)
				var w_ppos: Vector3 = paf_q["pos"]
				var w_prx: Vector3 = paf_q["right"]
				var w_prz: Vector3 = paf_q["fwd"]
				var w_exp := 900 if (car == _target_car or _escorts.has(car)) else mini(Planner3D.MAX_EXPANSIONS, 620)
				var w_out := [{}]
				var w_anc_id := p_anchor_q.get_instance_id()
				var w_tid := WorkerThreadPool.add_task(func() -> void:
					w_out[0] = w_planner.plan_path_to_component_local(
						sloc_q, w_ppos, w_prx, w_prz, car_half, deck_h_q, car_h,
						w_comp, sboxes_q, w_cars, resv_q, w_exp, false)
				)
				_inflight_plan_jobs[my_cid] = {
					"task_id": w_tid,
					"planner": w_planner,
					"out": w_out,
					"paf_pos": w_ppos,
					"paf_right": w_prx,
					"paf_fwd": w_prz,
					"anchor_id": w_anc_id,
				}
				state["replan_req"] = false
				if anchor_valid and cur_wps.size() >= 2:
					need_replan = false
				else:
					_step_aerial_car(car, car_pos, paf_q["vel"], paf_q["fwd"], dt, true)
					return
	if need_replan and _frame_heavy_plans >= 1 and _frame_plan_budget_us <= 0:
		var imm_static := _get_static_obstacles_m(car_pos, 38.0)
		var static_danger := not Planner3D.is_point_clear_static(car_pos, Planner3D.static_radius_for_car(car_half), car_h, imm_static)
		if not static_danger:
			state["replan_req"] = true
			if anchor_valid and cur_wps.size() >= 2:
				need_replan = false
			else:
				var paf_defer := _anchor_frame_m(pcar)
				_step_aerial_car(car, car_pos, paf_defer["vel"], paf_defer["fwd"], dt, true)
				return
	if need_replan and _astar_calls_this_frame >= MAX_ASTAR_CALLS_PER_FRAME and cur_wps.size() >= 2:
		state["replan_req"] = true
		need_replan = false
	if need_replan:
		var _t_plan_us0 := 0 if _external_step else Time.get_ticks_usec()
		_astar_calls_this_frame += 1
		var plan_mid := (car_pos + pcar_pos) * 0.5
		var plan_r := clampf(car_pos.distance_to(pcar_pos) * 0.5 + 72.0, 95.0, 210.0)
		var static_boxes := _get_static_obstacles_m(plan_mid, plan_r)
		var nearby_car_boxes := _collect_nearby_car_boxes(plan_mid, plan_r, car, avoid_list)
		var planner := _get_planner()
		var planned := false

		# Macro corridor approach only when very far (> 150m) along a curved highway loop.
		var hdist_player := Vector2(car_pos.x - pcar_pos.x, car_pos.z - pcar_pos.z).length()
		if hdist_player > 150.0 and _routes.has("loop") and _routes.has("lower"):
			var cor_rt: RefCounted = _routes["loop"] if (car_pos.z > 3020.0 and pcar_pos.z > 3020.0) else _routes["lower"]
			if cor_rt != null and cor_rt.is_ready():
				var my_s: float = cor_rt.closest_s(car_pos)
				var g_s: float = cor_rt.closest_s(pcar_pos)
				var rlen: float = float(cor_rt.total_length)
				var arc_diff: float = fposmod(g_s - my_s + rlen * 0.5, rlen) - rlen * 0.5 if cor_rt.closed else (g_s - my_s)
				var step_dir: float = 1.0 if arc_diff >= -12.0 else -1.0
				var look_s: float = my_s + step_dir * minf(absf(arc_diff), 95.0)
				look_s = fposmod(look_s, rlen) if cor_rt.closed else clampf(look_s, 0.0, rlen)
				var sm_raw: Vector3 = (cor_rt.sample_at(look_s)["pos"] as Vector3) + Vector3(0.0, 12.0, 0.0)
				var sm_m := _push_clear_of_buildings_m(sm_raw, Planner3D.static_radius_for_car(car_half), static_boxes, car_h)
				var paf := _anchor_frame_m(pcar)
				var start_loc := Planner3D.world_to_local(car_pos, paf["pos"], paf["right"], paf["fwd"])
				var goal_loc := Planner3D.world_to_local(sm_m, paf["pos"], paf["right"], paf["fwd"])
				var macro_exp := 960 if car == _target_car else Planner3D.MAX_EXPANSIONS
				var res: Dictionary = planner.plan_path_local(start_loc, goal_loc, paf["pos"], paf["right"], paf["fwd"],
						car_half, car_h, static_boxes, nearby_car_boxes, macro_exp, 110.0)
				if not bool(res["reachable"]) and (car == _target_car or _escorts.has(car)):
					var w_res: Dictionary = planner.plan_path_world(car_pos, sm_m, car_half, car_h, static_boxes, [], 1100, 180.0, 45.0, 0)
					if bool(w_res.get("reachable", false)):
						var wps_w: Array = []
						for wpt in (w_res["waypoints_world"] as Array):
							wps_w.append(Planner3D.world_to_local(wpt, paf["pos"], paf["right"], paf["fwd"]))
						res = {"reachable": true, "waypoints_local": wps_w}
				if bool(res["reachable"]):
					state["anchor"] = pcar
					state["rel"] = goal_loc
					state["waypoints"] = res["waypoints_local"]
					state["wp_idx"] = 1
					state["last_plan_t"] = _time
					state["replan_req"] = false
					state["block_t"] = 0.0
					state["unreach_count"] = 0
					state["macro_mode"] = true
					planned = true

		if not planned:
			# Whole-connected-component 3D A*: ONE call targeting the ENTIRE component
			# (player car + every already-docked car) instead of 4 pre-picked slots.
			var comp_cars: Array = comp.get("cars", [])
			var comp_boxes: Array = []
			var comp_src: Array = []
			for cc in comp_cars:
				if cc == null or not is_instance_valid(cc) or cc == car:
					continue
				comp_boxes.append(_car_box_m(cc))
				comp_src.append(cc)
			var plan_anchor: Node3D = pcar if (pcar != null and is_instance_valid(pcar)) else _get_anchor_car()
			if (plan_anchor == null or not is_instance_valid(plan_anchor) or plan_anchor == car) and not comp_src.is_empty():
				plan_anchor = comp_src[0]
			if not comp_boxes.is_empty() and plan_anchor != null and is_instance_valid(plan_anchor):
				var paf_c := _anchor_frame_m(plan_anchor)
				var start_loc_c := Planner3D.world_to_local(car_pos, paf_c["pos"], paf_c["right"], paf_c["fwd"])
				var reserved := _other_pursuer_reserved_goals(car)
				var comp_exp := 900 if (car == _target_car or _escorts.has(car)) else mini(Planner3D.MAX_EXPANSIONS, 620)
				var res_c: Dictionary = planner.plan_path_to_component_local(
					start_loc_c, paf_c["pos"], paf_c["right"], paf_c["fwd"],
					car_half, _car_deck_half_m(car), car_h,
					comp_boxes, static_boxes, nearby_car_boxes, reserved,
					comp_exp)
				if bool(res_c.get("reachable", false)):
					var host_idx := int(res_c.get("host_index", -1))
					var host_car: Node3D = null
					if host_idx >= 0 and host_idx < comp_src.size():
						host_car = comp_src[host_idx]
					if host_car == null:
						host_car = plan_anchor
					if host_car != null and is_instance_valid(host_car):
						var haf := _anchor_frame_m(host_car)
						var old_goal_w := Vector3.INF
						if anchor_valid and cur_wps.size() >= 2:
							var oaf := _anchor_frame_m(cur_anchor)
							old_goal_w = Planner3D.local_to_world(state["rel"], oaf["pos"], oaf["right"], oaf["fwd"])
						# Rebase the plan from the planning frame into the accepted host car's
						# frame so the goal pose and every waypoint track that car rigidly.
						var wps_host: Array = []
						for wp in (res_c["waypoints_local"] as Array):
							var wpw := Planner3D.local_to_world(wp, paf_c["pos"], paf_c["right"], paf_c["fwd"])
							wps_host.append(Planner3D.world_to_local(wpw, haf["pos"], haf["right"], haf["fwd"]))
						var goal_w := Planner3D.local_to_world(res_c["goal_local"], paf_c["pos"], paf_c["right"], paf_c["fwd"])
						var goal_host_loc := Planner3D.world_to_local(goal_w, haf["pos"], haf["right"], haf["fwd"])
						state["anchor"] = host_car
						state["rel"] = goal_host_loc
						state["waypoints"] = wps_host
						state["wp_idx"] = 1
						state["last_plan_t"] = _time
						state["replan_req"] = false
						state["block_t"] = 0.0
						state["unreach_count"] = 0
						state["macro_mode"] = false
						if old_goal_w != Vector3.INF and old_goal_w.distance_to(goal_w) > DOCK_GOAL_SHIFT_REPLAN_M:
							_clear_pursuit_state(car)
						planned = true

		if not planned:
			state["last_plan_t"] = _time
			state["replan_req"] = false
			var uc := int(state.get("unreach_count", 0)) + 1
			state["unreach_count"] = uc
			var paf2 := _anchor_frame_m(pcar)
			# Never freeze _target_car into a stationary hold when far from the player:
			# route via world-space 3D A* around the blocking obstacle toward the corridor/player.
			if (car == _target_car or _escorts.has(car)) and (hdist_player > HOLD_RADIUS_M or not Planner3D.is_point_clear_static(car_pos, Planner3D.static_radius_for_car(car_half), car_h, static_boxes)):
				var rec_wps := _plan_target_leg_3d(car_pos, pcar_pos, false, 180.0)
				var rec_wp: Vector3 = rec_wps[1] if rec_wps.size() >= 2 else (paf2["pos"] + Vector3(0.0, 14.0, 0.0))
				var rec_dir: Vector3 = (rec_wp - car_pos)
				var rec_fwd: Vector3 = Vector3(rec_dir.x, 0.0, rec_dir.z).normalized() if Vector2(rec_dir.x, rec_dir.z).length_squared() > 1e-4 else (paf2["fwd"] as Vector3)
				_frame_plan_budget_us -= (2000 if _external_step else (Time.get_ticks_usec() - _t_plan_us0))
				_frame_heavy_plans += 1
				_step_aerial_car(car, rec_wp, paf2["vel"], rec_fwd, dt, false, rec_wps.size() <= 2, pcar_pos)
				return
			# Genuinely unreachable (2 consecutive failed 3D A* ticks ~0.42s) -> calm stationary hold!
			if uc >= 2:
				_begin_stationary_hold(car, pcar, static_boxes, int(comp.get("size", 0)))
				_hold_docked_relative(car, dt)
				return
			_frame_plan_budget_us -= (2000 if _external_step else (Time.get_ticks_usec() - _t_plan_us0))
			_frame_heavy_plans += 1
			# Confirmation tick: smoothly match anchor velocity instead of oscillating into walls.
			_step_aerial_car(car, car_pos, paf2["vel"], paf2["fwd"], dt, true)
			return
		_frame_plan_budget_us -= (2000 if _external_step else (Time.get_ticks_usec() - _t_plan_us0))
		_frame_heavy_plans += 1

	# 6. Follow smoothed anchor-relative 3D waypoint polyline.
	var act_anchor: Node3D = state["anchor"]
	var wps: Array = state["waypoints"]
	if act_anchor == null or not is_instance_valid(act_anchor) or wps.size() < 2:
		var paf3 := _anchor_frame_m(pcar)
		_step_aerial_car(car, car_pos, paf3["vel"], paf3["fwd"], dt, true)
		return

	var af_act := _anchor_frame_m(act_anchor)
	var apos: Vector3 = af_act["pos"]
	var aright: Vector3 = af_act["right"]
	var afwd: Vector3 = af_act["fwd"]
	var avel: Vector3 = af_act["vel"]

	var wp_idx := clampi(int(state.get("wp_idx", 1)), 1, wps.size() - 1)
	# Advance through intermediate waypoints smoothly (arrival radius OR plane-pass OR clear lookahead).
	while wp_idx < wps.size() - 1:
		var wp_w := Planner3D.local_to_world(wps[wp_idx], apos, aright, afwd)
		var d_wp := car_pos.distance_to(wp_w)
		var passed := false
		if wp_idx > 0:
			var prev_w := Planner3D.local_to_world(wps[wp_idx - 1], apos, aright, afwd)
			var seg_v := wp_w - prev_w
			if seg_v.length_squared() > 1.0 and (car_pos - wp_w).dot(seg_v) >= 0.0:
				passed = true
		if d_wp <= PILOT_WP_ADVANCE_M or passed:
			wp_idx += 1
			continue
		if d_wp <= PILOT_WP_LOOKAHEAD_M:
			var nxt_w := Planner3D.local_to_world(wps[wp_idx + 1], apos, aright, afwd)
			var lk_mid := (car_pos + nxt_w) * 0.5
			var lk_r := car_pos.distance_to(nxt_w) * 0.5 + 18.0
			if Planner3D.is_segment_clear_3d(car_pos, nxt_w, aright, afwd, car_half, car_h,
					_get_static_obstacles_m(lk_mid, lk_r), _collect_nearby_car_boxes(lk_mid, lk_r, car, avoid_list)):
				wp_idx += 1
				continue
		break
	state["wp_idx"] = wp_idx

	var target_wp_w := Planner3D.local_to_world(wps[wp_idx], apos, aright, afwd)
	var final_goal_w := Planner3D.local_to_world(wps[wps.size() - 1], apos, aright, afwd)
	var is_macro := bool(state.get("macro_mode", false))
	var is_final := (wp_idx == wps.size() - 1) and (not is_macro)
	var approach_max_h := 48.0 if is_macro else -1.0
	var hit_guard := _step_aerial_car(car, target_wp_w, avel, afwd, dt, false, is_final, final_goal_w, false, approach_max_h)
	if hit_guard:
		state["replan_req"] = true

	# 7. Strict horizontal dock latch & remaining-polyline stall check.
	var car_now: Vector3 = car.curr_transform.origin / U
	var vel_now: Vector3 = car.get_meta("pilot_vel_m", Vector3.ZERO)
	if not bool(state.get("macro_mode", false)):
		var hdist_goal := Vector2(car_now.x - final_goal_w.x, car_now.z - final_goal_w.z).length()
		var dy_goal := absf(car_now.y - final_goal_w.y)
		if hdist_goal < DOCK_LATCH_HDIST_M and dy_goal < DOCK_LATCH_DY_M and absf(vel_now.y) < DOCK_LATCH_VY_MPS:
			var dock_rel: Vector3 = state["rel"]
			dock_rel.y = 0.0
			car.set_meta("docked", true)
			car.set_meta("ever_docked", true)
			car.set_meta("dock_anchor", act_anchor)
			car.set_meta("dock_rel_m", dock_rel)
			car.set_meta("dock_pick_t", _time)
			car.set_meta("cruise_speed_m", clampf(avel.length(), 29.0, 35.0))
			_pilot_plans.erase(car.get_instance_id())
			_clear_pursuit_state(car)
			return

	var rem_len := _remaining_path_length_m(car_now, act_anchor, wps, wp_idx)
	if _track_pursuit_stall(car, rem_len, dt):
		if (car == _target_car or _escorts.has(car)) and car_now.distance_to(final_goal_w) > HOLD_RADIUS_M:
			_clear_pursuit_state(car)
			state["replan_req"] = true
			state["waypoints"] = []
		else:
			var hboxes := _get_static_obstacles_m(car_now, 85.0)
			_begin_stationary_hold(car, act_anchor if is_instance_valid(act_anchor) else pcar, hboxes, int(comp.get("size", 0)))


func _stream_speed_for_car(car: Node3D) -> float:
	if car.has_meta("cruise_speed_m"):
		return float(car.get_meta("cruise_speed_m"))
	var d_anchor = _meta_or(car, "dock_anchor", null)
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
	var car_half_m := _car_half_m(car)
	var car_h := _car_height_m(car)
	var boxes := _get_static_obstacles_m(pos_m, 110.0)
	var car_r := Planner3D.static_radius_for_car(car_half_m)
	var probe_a := pos_m + cur_tan * 20.0
	var probe_b := pos_m + cur_tan * 38.0
	var seg_clear := Planner3D.is_segment_clear_static(pos_m, goal_m, car_r, car_h, boxes)
	if (not _is_spot_clear_m(probe_a, car_r, boxes, car_h)) or (not _is_spot_clear_m(probe_b, car_r, boxes, car_h)) or (not _is_spot_clear_m(goal_m, car_r, boxes, car_h)) or (not seg_clear):
		var gap := _find_corridor_gap_m(pos_m, car_half_m, _escorts, car, car_h)
		lat_m = float(gap["lat"])
		y_off_m = float(gap["y_off"])
		car.set_meta("cruise_lat_m", lat_m)
		car.set_meta("cruise_y_off_m", y_off_m)
		goal_m = _push_clear_of_buildings_m((sm["pos"] as Vector3) + rgt * lat_m + Vector3(0.0, y_off_m, 0.0), car_r, boxes, car_h)
		if not Planner3D.is_segment_clear_static(pos_m, goal_m, car_r, car_h, boxes):
			var wres: Dictionary = _get_planner().plan_path_world(pos_m, goal_m, car_half_m, car_h, boxes, [], 900, 120.0, 40.0)
			if bool(wres.get("reachable", false)):
				var ww: Array = wres.get("waypoints_world", [])
				if ww.size() >= 2:
					var detour_wp: Vector3 = ww[1]
					var d_dir: Vector3 = detour_wp - pos_m
					var d_fwd: Vector3 = Vector3(d_dir.x, 0.0, d_dir.z).normalized() if Vector2(d_dir.x, d_dir.z).length_squared() > 1e-4 else tang
					_step_aerial_car(car, detour_wp, d_fwd * spd, d_fwd, dt, false, false, goal_m)
					return
	_step_aerial_car(car, goal_m, tang * spd, tang, dt, true)


func _hold_docked_relative(car: Node3D, dt: float) -> bool:
	var d_anchor = _meta_or(car, "dock_anchor", null)
	if d_anchor == null or not is_instance_valid(d_anchor) or d_anchor == car:
		return false
	var is_stat_hold := bool(car.get_meta("stationary_hold", false))
	var d_local: Vector3 = car.get_meta("dock_rel_m", Vector3.ZERO)
	var af := _anchor_frame_m(d_anchor)
	var apos_m: Vector3 = af["pos"]
	var afwd: Vector3 = af["fwd"]
	var aright: Vector3 = af["right"]
	var avel_m: Vector3 = af["vel"]
	if not is_stat_hold:
		var lock := bool(car.get_meta("hold_lock", false))
		var hold_r := HOLD_EXIT_RADIUS_M if lock else HOLD_RADIUS_M
		if (car.curr_transform.origin / U).distance_to(apos_m) > hold_r:
			car.set_meta("hold_lock", false)
			return false
		car.set_meta("hold_lock", true)
	var hold_goal_m := apos_m + aright * d_local.x + Vector3(0.0, d_local.y, 0.0) + afwd * d_local.z
	var slot_vel_m := avel_m
	if is_stat_hold and d_local.length_squared() > 625.0:
		# Far stationary hold: match stream velocity directly at current pos to avoid rigid lever-arm whip on sharp corners.
		hold_goal_m = (car.curr_transform.origin / U) + avel_m * dt
	elif "yaw_delta" in d_anchor and _step_dt > 0.0001:
		# Rigid-body turn feed-forward so docked cars track sharp highway bends with zero lag.
		var a_omega: float = float(d_anchor.yaw_delta) / _step_dt
		var r_slot := hold_goal_m - apos_m
		slot_vel_m = avel_m + Vector3(a_omega * r_slot.z, 0.0, -a_omega * r_slot.x)
	if _time - float(car.get_meta("rel_repick_t", -1000.0)) >= 1.5:
		var car_half_m := _car_half_m(car)
		var car_h := _car_height_m(car)
		var boxes := _get_static_obstacles_m(hold_goal_m, 75.0)
		var car_r := Planner3D.static_radius_for_car(car_half_m)
		var probe_ahead := hold_goal_m + afwd * minf(avel_m.length() * 0.7, 24.0)
		if (not _is_spot_clear_m(hold_goal_m, car_r, boxes, car_h)) or (avel_m.length_squared() > 4.0 and not _is_spot_clear_m(probe_ahead, car_r, boxes, car_h)):
			var safe_p := _push_clear_of_buildings_m(hold_goal_m, car_r, boxes, car_h)
			var new_rel := safe_p - apos_m
			car.set_meta("dock_rel_m", Vector3(new_rel.dot(aright), new_rel.y, new_rel.dot(afwd)))
			car.set_meta("rel_repick_t", _time)
			hold_goal_m = safe_p
	var hit_hold := _step_aerial_car(car, hold_goal_m, slot_vel_m, afwd, dt, true, true, Vector3.INF, not is_stat_hold)
	if hit_hold:
		# Absorb the depenetrated position 100% so the car NEVER springs back into a passing car!
		var now_rel_w: Vector3 = (car.curr_transform.origin / U) - apos_m
		car.set_meta("dock_rel_m", Vector3(now_rel_w.dot(aright), d_local.y, now_rel_w.dot(afwd)))
		if not is_stat_hold:
			var bump_t := float(car.get_meta("hold_bump_t", 0.0)) + dt
			car.set_meta("hold_bump_t", bump_t)
			if bump_t >= 0.90 and _car_edge_gap_m(car, d_anchor) > BRIDGE_EDGE_GAP_M + 1.5:
				car.set_meta("hold_bump_t", 0.0)
				car.set_meta("docked", false)
				return false
	else:
		var bump_t := float(car.get_meta("hold_bump_t", 0.0))
		if bump_t > 0.0:
			car.set_meta("hold_bump_t", maxf(0.0, bump_t - dt * 0.5))
	return true


## Calm relative hold at the target car's altitude/velocity for a final-wave car that cannot
## use the pursuer pipeline this frame (player airborne, player riding this car, or empty
## component). Deliberately NEVER uses the lower-corridor cruise: during the high loop that
## would drag the car down to y≈64 and drop the player out of the fight.
func _hold_flying_with_target(car: Node3D, dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car) or car == _target_car:
		return
	var txf: Transform3D = _target_car.curr_transform
	var tpos_m: Vector3 = txf.origin / U
	var tfwd := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z).normalized()
	if tfwd.length_squared() < 1e-4:
		tfwd = Vector3.RIGHT
	var tvel_m: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else tfwd * 16.0
	var rel: Vector3
	if car.has_meta("fly_rel_m"):
		rel = car.get_meta("fly_rel_m")
	else:
		var to_car: Vector3 = (car.curr_transform.origin / U) - tpos_m
		if to_car.length_squared() <= 6400.0 and absf(to_car.y) <= 30.0:
			# Close already: keep the current formation offset, clamped to the plane.
			rel = Vector3(to_car.x, clampf(to_car.y, -PLANE_DY_M, PLANE_DY_M), to_car.z)
		else:
			var stage := int(car.get_meta("wave_stage", 0))
			var side := -1.0 if stage % 3 == 0 else (1.0 if stage % 3 == 1 else 0.0)
			var right := Vector3(-tfwd.z, 0.0, tfwd.x)
			rel = right * (side * 16.0) - tfwd * (30.0 + float(stage) * 8.0)
		car.set_meta("fly_rel_m", rel)
	var goal_m: Vector3 = tpos_m + rel
	_step_aerial_car(car, goal_m, tvel_m, tfwd, dt, true)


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


func _refresh_alive_enemy_decks() -> void:
	if _alive_enemy_deck_serial == _step_serial and _step_serial > 0:
		return
	_alive_enemy_deck_serial = _step_serial
	_alive_enemy_deck_ids.clear()
	var level = _ctx.get("level")
	if level == null or not is_instance_valid(level):
		return
	for key in ["enemies", "archers"]:
		var arr = level.get(key)
		if not (arr is Array):
			continue
		for e in arr:
			if e == null or not is_instance_valid(e) or e.get("alive") != true:
				continue
			var deck_car = e.get_meta(&"deck") if e.has_meta(&"deck") else (e.get_meta(&"home_deck") if e.has_meta(&"home_deck") else null)
			if deck_car != null and is_instance_valid(deck_car):
				_alive_enemy_deck_ids[deck_car.get_instance_id()] = true


func _escort_has_living_enemies(car: Node3D) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	if _step_serial > 0:
		_refresh_alive_enemy_decks()
		return _alive_enemy_deck_ids.has(car.get_instance_id())
	var level = _ctx.get("level")
	if level != null and is_instance_valid(level):
		var waves = level.get("waves")
		if waves != null and is_instance_valid(waves) and waves.has_method("get_all_wave_enemies"):
			var we = waves.get_all_wave_enemies()
			if we is Array:
				for e in we:
					if e == null or not is_instance_valid(e) or e.get("alive") != true:
						continue
					var dc = e.get_meta(&"deck") if e.has_meta(&"deck") else (e.get_meta(&"home_deck") if e.has_meta(&"home_deck") else null)
					if dc == car:
						return true
		for key in ["enemies", "archers"]:
			var arr = level.get(key)
			if arr is Array:
				for e in arr:
					if e == null or not is_instance_valid(e) or e.get("alive") != true:
						continue
					var dc = e.get_meta(&"deck") if e.has_meta(&"deck") else (e.get_meta(&"home_deck") if e.has_meta(&"home_deck") else null)
					if dc == car:
						return true
	return false


func _is_escort_empty(car: Node3D) -> bool:
	if _escort_has_living_enemies(car):
		car.set_meta("had_enemies", true)
		return false
	if bool(car.get_meta("had_enemies", false)) or bool(car.get_meta(&"waves_claimed", false)):
		return true
	# Once the target phase / separation starts, any unclaimed/cleared escort with no enemies should retire.
	return (_phase in ["target_appears", "ascent", "finish"]) or is_target_separated()


func _step_retiring_escort(car: Node3D, dt: float) -> void:
	var rt_t: float = float(car.get_meta("escort_retire_t", 0.0)) + dt
	car.set_meta("escort_retire_t", rt_t)
	var pos_m: Vector3 = car.curr_transform.origin / U
	var cf := _corridor_frame_m(pos_m)
	var rt: RefCounted = cf["rt"]
	var cur_s: float = float(cf["s"])
	var cur_tan: Vector3 = cf["fwd"]
	var cur_rgt: Vector3 = cf["right"]
	var cur_spd: float
	if car.has_meta("retire_speed_m"):
		cur_spd = float(car.get_meta("retire_speed_m"))
	else:
		var vel_v: Vector3 = car.get_meta("pilot_vel_m", cur_tan * CRUISE_LOOP)
		cur_spd = clampf(Vector2(vel_v.x, vel_v.z).length(), 8.0, 32.0)
	cur_spd = maxf(2.0, cur_spd - 18.0 * dt)
	car.set_meta("retire_speed_m", cur_spd)
	var target_lat: float
	if car.has_meta("retire_lat_m"):
		target_lat = float(car.get_meta("retire_lat_m"))
	else:
		var side_sign := 1.0 if float(cf["lat"]) >= 0.0 else -1.0
		if _target_car != null and is_instance_valid(_target_car):
			var t_orig_m: Vector3 = (_target_car.curr_transform as Transform3D).origin / U
			var t_rel_lat: float = (t_orig_m - pos_m).dot(cur_rgt)
			if absf(t_rel_lat) > 1.5:
				side_sign = -signf(t_rel_lat)
		target_lat = side_sign * (CORRIDOR_MAX_LAT_M + 12.0)
		var test_boxes := _get_static_obstacles_m(pos_m, 75.0)
		var test_pt: Vector3 = (cf["center"] as Vector3) + cur_rgt * target_lat
		if not _is_spot_clear_m(test_pt, Planner3D.static_radius_for_car(_car_half_m(car)), test_boxes, _car_height_m(car)):
			target_lat = side_sign * CORRIDOR_MAX_LAT_M
		car.set_meta("retire_lat_m", target_lat)
	var look_s: float = fposmod(cur_s + 14.0, rt.total_length) if rt.closed else minf(rt.total_length, cur_s + 14.0)
	var sm: Dictionary = rt.sample_at(look_s)
	var tang := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if tang.length_squared() < 1e-4:
		tang = cur_tan
	var rgt := Vector3(-tang.z, 0.0, tang.x).normalized()
	var y_off: float = clampf(float(cf["y_off"]), -6.0, 2.0)
	if pos_m.y > 72.0:
		y_off = minf(y_off, maxf(64.0 - float(sm["pos"].y), (pos_m.y - 8.0 * dt) - float(sm["pos"].y)))
	var goal_m: Vector3 = (sm["pos"] as Vector3) + rgt * target_lat + Vector3(0.0, y_off, 0.0)
	_step_aerial_car(car, goal_m, tang * cur_spd, tang, dt, true)

	var ppos := _player_pos()
	var ref_m := ppos / U if ppos != Vector3.INF else Vector3.INF
	if ref_m == Vector3.INF:
		var anc := _get_anchor_car()
		if anc != null and is_instance_valid(anc):
			ref_m = anc.curr_transform.origin / U
	var dist_m: float = pos_m.distance_to(ref_m) if ref_m != Vector3.INF else 999.0
	if _target_car != null and is_instance_valid(_target_car):
		dist_m = minf(dist_m, pos_m.distance_to(_target_car.curr_transform.origin / U))
	if (rt_t >= 2.0 and dist_m >= 55.0) \
			or (rt_t >= 4.5 and dist_m >= 25.0) \
			or rt_t >= 6.5:
		car.visible = false
		car.set_meta("retiring_escort", false)
		car.set_meta("retired_escort", true)
		car.set_engine(0.0)
		_clear_pilot_state(car)


func _update_escorts(dt: float) -> void:
	if _escorts.is_empty():
		return
	var has_visible := false
	for ec in _escorts:
		if ec != null and is_instance_valid(ec) and ec.visible:
			has_visible = true
			break
	if not has_visible:
		return
	var pcar: Node3D = _player_car
	var ppos := _player_pos()
	var ppos_m := ppos / U if ppos != Vector3.INF else Vector3.INF
	var player_airborne := _is_player_airborne()
	var player_grounded := (not player_airborne) and (pcar != null and is_instance_valid(pcar))
	var comp: Dictionary = {}
	if player_grounded:
		comp = _player_component()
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
		elif is_empty and pcar != car and (_target_state in ["ascent", "landing_descent"] or player_grounded or ppos_m == Vector3.INF or (car.curr_transform.origin / U).distance_squared_to(ppos_m) > 400.0):
			# 规则：当前警车是空的，且玩家不在上面，且玩家已落地或在20m外（或目标车正在高速爬升） -> 减速退出车流并消失
			car.set_meta("retiring_escort", true)
			car.set_meta("escort_retire_t", 0.0)
			car.remove_meta("retire_speed_m")
			car.remove_meta("retire_lat_m")
			car.set_engine(0.28)
			_clear_pilot_state(car)
			_step_retiring_escort(car, dt)
			continue
		var player_on_other: bool = player_grounded and pcar != car
		# Rule: Whenever the player is airborne, ALL police cars stay relatively stationary
		# with the traffic stream. Only when the player has landed on a different car (pcar != car)
		# does this police car perform pathfinding movement.
		if player_airborne or not player_on_other:
			_clear_pursuit_state(car)
			if pcar == car:
				# 玩家站在本车上：不要再跟随旧停靠锚点（避免锚点车退场时被拖走）。
				if car.has_meta("dock_anchor") or bool(car.get_meta("stationary_hold", false)):
					_clear_pilot_state(car)
			if _hold_docked_relative(car, dt):
				continue
			_cruise_smoothly_along_corridor(car, dt)
			continue
		# --- 玩家落在别的车上：3D A* + String-Pulling 规划到 3m 水平面连通块 ---
		var avoid_list: Array = []
		for j in _escorts.size():
			var other = _escorts[j]
			if other != car and is_instance_valid(other) and other.visible:
				avoid_list.append(other)
		for cc in comp.get("cars", []):
			if cc != car and not avoid_list.has(cc):
				avoid_list.append(cc)
		if _target_car != null and is_instance_valid(_target_car) and not avoid_list.has(_target_car):
			avoid_list.append(_target_car)
		var pref_side := float(car.get_meta("escort_side", -1.0 if i % 2 == 0 else 1.0))
		_step_pursuer_car(car, comp, pcar, avoid_list, pref_side, dt)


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


func _wave_slot_rel_m(stage: int, wcar: Node3D = null) -> Vector3:
	var th := _car_half_m(_target_car) if (_target_car != null and is_instance_valid(_target_car)) else Vector2(4.73, 7.74)
	var wh := _car_half_m(wcar) if (wcar != null and is_instance_valid(wcar)) else Vector2(4.45, 9.60)
	var side_x := th.x + wh.x + CAR_SEP_MARGIN_M + 0.45
	var rear_z := th.y + wh.y + CAR_SEP_MARGIN_M + 0.65
	if stage % 3 == 0:
		return Vector3(-side_x, 0.0, -4.0)
	if stage % 3 == 1:
		return Vector3(side_x, 0.0, -4.0)
	return Vector3(0.0, 0.0, -rear_z)


func _is_wave_car_empty(car: Node3D) -> bool:
	if _escort_has_living_enemies(car):
		car.set_meta("had_enemies", true)
		return false
	return bool(car.get_meta("had_enemies", false)) or (_target_state in ["ascent", "landing_descent"])


func _begin_wave_car_retire(car: Node3D) -> void:
	if car == null or not is_instance_valid(car) or bool(car.get_meta("retiring_wave", false)):
		return
	car.set_meta("retiring_wave", true)
	car.set_meta("retired_wave", false)
	car.set_meta("wave_retire_t", 0.0)
	car.set_meta("docked", false)
	car.set_engine(0.28)
	var side_sign := -1.0 if int(car.get_meta("wave_stage", 0)) % 2 == 0 else 1.0
	if _target_car != null and is_instance_valid(_target_car):
		var txf: Transform3D = _target_car.curr_transform
		var tpos_m: Vector3 = txf.origin / U
		var tfwd := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z)
		tfwd = tfwd.normalized() if tfwd.length_squared() > 1e-4 else Vector3.BACK
		var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		var lat: float = ((car.curr_transform.origin / U) - tpos_m).dot(tright)
		if absf(lat) > 1.0:
			side_sign = 1.0 if lat >= 0.0 else -1.0
	car.set_meta("retire_side", side_sign)
	_clear_pilot_state(car)


func _can_retire_wave_car(car: Node3D, ppos_m: Vector3, air: bool) -> bool:
	if _player_car == car:
		return false
	if _target_state in ["ascent", "landing_descent"] or not air or ppos_m == Vector3.INF:
		return true
	return (car.curr_transform.origin / U).distance_squared_to(ppos_m) > 196.0


func _step_retiring_wave_car(car: Node3D, dt: float) -> void:
	var rt_t: float = float(car.get_meta("wave_retire_t", 0.0)) + dt
	car.set_meta("wave_retire_t", rt_t)
	var prev_xf: Transform3D = car.curr_transform
	var pos_m: Vector3 = prev_xf.origin / U
	var prev_fwd := Vector3(-prev_xf.basis.z.x, 0.0, -prev_xf.basis.z.z)
	prev_fwd = prev_fwd.normalized() if prev_fwd.length_squared() > 1e-4 else Vector3.BACK
	var peel_fwd := prev_fwd
	var tpos_m := pos_m
	if _target_car != null and is_instance_valid(_target_car):
		var txf: Transform3D = _target_car.curr_transform
		tpos_m = txf.origin / U
		var tf := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z)
		if tf.length_squared() > 1e-4:
			peel_fwd = tf.normalized()
	var peel_right := Vector3(-peel_fwd.z, 0.0, peel_fwd.x).normalized()
	var side_sign := float(car.get_meta("retire_side", 1.0))
	var vel_m: Vector3 = car.get_meta("pilot_vel_m", peel_fwd * CRUISE_LOOP)
	var cur_fwd_spd := clampf(Vector2(vel_m.x, vel_m.z).dot(Vector2(peel_fwd.x, peel_fwd.z)), 0.0, 60.0)
	var tgt_fwd_spd := move_toward(cur_fwd_spd, 4.0, 28.0 * dt)
	var desired_h := peel_fwd * tgt_fwd_spd + peel_right * (side_sign * 24.0)
	var desired_y := -12.0 if pos_m.y > Planner3D.MIN_SAFE_WORLD_Y_M + 14.0 else 0.0
	vel_m = Vector3(
		move_toward(vel_m.x, desired_h.x, 48.0 * dt),
		move_toward(vel_m.y, desired_y, 32.0 * dt),
		move_toward(vel_m.z, desired_h.z, 48.0 * dt),
	)
	var next_m := pos_m + vel_m * dt
	next_m.y = maxf(next_m.y, Planner3D.MIN_SAFE_WORLD_Y_M + 12.0)
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var static_r := Planner3D.static_radius_for_car(car_half)
	var boxes := _get_static_obstacles_m(next_m, 75.0)
	next_m = _push_clear_of_buildings_m(next_m, static_r, boxes, car_h)
	next_m = _push_wave_car_clear_of_target(car, next_m, peel_fwd, boxes, vel_m, dt)
	var ret_sep := _push_clear_of_cars_m(car, next_m, peel_fwd, boxes, true)
	next_m = ret_sep["pos"]
	car.set_meta("pilot_vel_m", vel_m)
	var steer_dir := peel_fwd + peel_right * (side_sign * 0.35)
	steer_dir = prev_fwd.lerp(steer_dir.normalized(), clampf(6.0 * dt, 0.0, 1.0)).normalized()
	var next_xf := Transform3D(Basis.looking_at(steer_dir, Vector3.UP), next_m * U)
	car.set_motion(next_xf, prev_xf, dt)

	var dist_target := pos_m.distance_to(tpos_m) if (_target_car != null and is_instance_valid(_target_car)) else 999.0
	var ppos := _player_pos()
	var dist_player := pos_m.distance_to(ppos / U) if ppos != Vector3.INF else dist_target
	var dist_m := minf(dist_target, dist_player)
	if (rt_t >= 2.0 and dist_m >= 55.0) \
			or (rt_t >= 4.0 and dist_m >= 28.0) \
			or rt_t >= 5.5:
		car.visible = false
		car.set_meta("retiring_wave", false)
		car.set_meta("retired_wave", true)
		car.set_engine(0.0)
		_clear_pilot_state(car)


func _handle_wave_car_retire(wcar: Node3D, ppos_m: Vector3, air: bool, dt: float) -> bool:
	if not is_instance_valid(wcar) or not wcar.visible or bool(wcar.get_meta("retired_wave", false)):
		return true
	var is_empty := _is_wave_car_empty(wcar)
	if bool(wcar.get_meta("retiring_wave", false)):
		if _player_car == wcar or not is_empty:
			wcar.set_meta("retiring_wave", false)
			wcar.remove_meta("wave_retire_t")
			wcar.remove_meta("retire_side")
			wcar.set_engine(0.9)
			return false
		_step_retiring_wave_car(wcar, dt)
		return true
	if is_empty and _can_retire_wave_car(wcar, ppos_m, air):
		_begin_wave_car_retire(wcar)
		_step_retiring_wave_car(wcar, dt)
		return true
	return false


func _push_wave_car_clear_of_target(car: Node3D, pos_m: Vector3, fwd: Vector3, boxes: Array,
		vel_m_ref := Vector3.ZERO, _dt := 0.016, extra_sep := 0.0) -> Vector3:
	if _target_car == null or not is_instance_valid(_target_car) or car == _target_car:
		return pos_m
	var p := pos_m
	var tb := _car_box_m(_target_car)
	var my_half := _car_half_m(car)
	var my_h := _car_height_m(car)
	var my_r := Planner3D.static_radius_for_car(my_half)
	var f := Vector3(fwd.x, 0.0, fwd.z)
	f = f.normalized() if f.length_squared() > 1e-4 else Vector3.RIGHT
	var r := Vector3(-f.z, 0.0, f.x)
	var y_min_a := p.y - my_h
	var y_max_a := p.y + CAR_PLAYER_HEADROOM_M
	if _boxes_overlap_y(y_min_a, y_max_a, float(tb["y_min"]), float(tb["y_max"])):
		var ov := _obb_overlap_xz(
			p, r, f, my_half.x, my_half.y,
			tb["pos"], tb["rx"], tb["rz"], float(tb["hx"]), float(tb["hz"]),
			CAR_SEP_MARGIN_M + extra_sep
		)
		if bool(ov["hit"]):
			var cand := p + (ov["push"] as Vector3)
			var pushed := _push_clear_of_buildings_m(cand, my_r, boxes, my_h)
			var ov_after := _obb_overlap_xz(
				pushed, r, f, my_half.x, my_half.y,
				tb["pos"], tb["rx"], tb["rz"], float(tb["hx"]), float(tb["hz"]),
				CAR_SEP_MARGIN_M + extra_sep
			)
			if bool(ov_after["hit"]):
				var back_cand := _push_clear_of_buildings_m(p - f * (float(ov_after["pen"]) + 0.5), my_r, boxes, my_h)
				var ov_back := _obb_overlap_xz(
					back_cand, r, f, my_half.x, my_half.y,
					tb["pos"], tb["rx"], tb["rz"], float(tb["hx"]), float(tb["hz"]),
					CAR_SEP_MARGIN_M + extra_sep
				)
				if not bool(ov_back["hit"]):
					pushed = back_cand
				else:
					var lift_target_y: float = float(tb["y_max"]) + my_h + 0.35
					pushed = _push_clear_of_buildings_m(Vector3(pushed.x, maxf(pushed.y, lift_target_y), pushed.z), my_r, boxes, my_h)
			p = pushed
	return p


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
		"landing_descent":
			_update_target_landing_descent(dt)
		"arrived":
			_update_target_arrived(dt)
		"departing":
			_update_target_departing(dt)
		"return":
			_update_target_return(dt)
		_:
			pass

	if _target_snap:
		_target_frame_prev = _target_frame_curr
		_target_snap = false

	if _target_state == "arrived":
		_clamp_target_frame_step(dt)

	var ppos_u := _player_pos()
	var ppos_m := ppos_u / U if ppos_u != Vector3.INF else Vector3.INF
	var air_now := _is_player_airborne()

	# Place or aerially steer the target and its final-wave satellites.
	if _target_state == "lane":
		# Wave cars use the SAME whole-connected-component 3D A* pursuit pipeline as the
		# police escorts: they target the player's connected component (falling back to the
		# target car's own component when the player is not on a car), fly around buildings
		# and traffic, and latch "docked"/"ever_docked" the moment they dock.
		var wave_comp: Dictionary = {}
		var wave_anchor: Node3D = null
		if not air_now:
			if _player_car != null and is_instance_valid(_player_car):
				wave_anchor = _player_car
				wave_comp = _player_component()
			else:
				wave_anchor = _target_car
				wave_comp = _target_component()
		for i in range(_target_wave.size()):
			var wcar: Node3D = _target_wave[i]
			if _handle_wave_car_retire(wcar, ppos_m, air_now, dt):
				continue
			if air_now or _player_car == wcar:
				if _hold_docked_relative(wcar, dt):
					continue
				_cruise_smoothly_along_corridor(wcar, dt)
				continue
			if wave_anchor == null or wave_comp.is_empty():
				var pref_s0 := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
				var wgoal_m := _pick_clear_dock_m(_target_car, pref_s0, 14.0 if i == 2 else 0.0, _car_half_m(wcar), [_target_car], wcar)
				var tfwd0 := Vector3(-_target_frame_curr.basis.z.x, 0.0, -_target_frame_curr.basis.z.z).normalized()
				var tvel_m0: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else tfwd0 * CRUISE_LOOP
				_step_aerial_car(wcar, wgoal_m, tvel_m0, tfwd0, dt)
				continue
			var pref_s := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
			var wavoid: Array = []
			for wo in _target_wave:
				if wo != wcar and is_instance_valid(wo) and wo.visible and not wavoid.has(wo):
					wavoid.append(wo)
			for e in _escorts:
				if e != wcar and is_instance_valid(e) and e.visible and not wavoid.has(e):
					wavoid.append(e)
			for cc in wave_comp.get("cars", []):
				if cc != wcar and not wavoid.has(cc):
					wavoid.append(cc)
			if _target_car != wcar and is_instance_valid(_target_car) and not wavoid.has(_target_car):
				wavoid.append(_target_car)
			_step_pursuer_car(wcar, wave_comp, wave_anchor, wavoid, pref_s, dt)
	if _target_state in ["transition", "high", "ascent", "landing_descent"] and _target_car != null and is_instance_valid(_target_car):
		# Separated high/ascent trajectory: final-wave cars stay in tight formation at y >= 94m
		# (or rise smoothly with _target_car) and latch "docked"/"ever_docked" cleanly without
		# ever running 3D A* or dropping down into the y=64m main traffic stream.
		var txf: Transform3D = _target_car.curr_transform
		var tpos_m: Vector3 = txf.origin / U
		var tfwd := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z)
		tfwd = tfwd.normalized() if tfwd.length_squared() > 1e-4 else Vector3.RIGHT
		var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		var tvel_m: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else (_target_prev_vel_m if _target_has_prev_vel else tfwd * TARGET_LOOP_SPEED_MPS)
		var comp_sep: Dictionary = {}
		var local_static: Array = []
		var comp_built := false
		for i in range(_target_wave.size()):
			var wcar: Node3D = _target_wave[i]
			if _handle_wave_car_retire(wcar, ppos_m, air_now, dt):
				continue
			var stage := int(wcar.get_meta("wave_stage", i))
			var slot_rel := _wave_slot_rel_m(stage, wcar)
			var goal_m: Vector3 = tpos_m + tright * slot_rel.x + Vector3(0.0, slot_rel.y, 0.0) + tfwd * slot_rel.z
			if _target_state == "high":
				goal_m.y = maxf(goal_m.y, TARGET_LOOP_Y_M)
			elif tpos_m.y >= 76.0:
				goal_m.y = maxf(goal_m.y, 76.0)
			_step_separated_wave_car(wcar, goal_m, tvel_m, tfwd, dt)
			if not bool(wcar.get_meta("docked", false)):
				var wpos_m: Vector3 = wcar.curr_transform.origin / U
				if wpos_m.distance_to(goal_m) <= 4.2 and absf(wpos_m.y - goal_m.y) <= 2.2:
					if not comp_built:
						comp_sep = _target_component()
						local_static = _get_static_obstacles_m(tpos_m, 75.0)
						comp_built = true
					var w_car_boxes := _collect_nearby_car_boxes(wpos_m, 35.0, wcar)
					var w_half := _car_half_m(wcar)
					var w_h := _car_height_m(wcar)
					var w_sr := Planner3D.static_radius_for_car(w_half)
					var slot_ok := _is_car_connected_to_component(wcar, comp_sep, local_static, w_car_boxes) \
						or (wpos_m.distance_to(goal_m) <= 3.8 \
							and absf(wpos_m.y - goal_m.y) <= 2.2 \
							and Planner3D.is_point_clear_static(wpos_m, w_sr, w_h, local_static) \
							and _is_clear_of_other_cars_m(wpos_m, w_half, [], wcar, tfwd, w_h))
					if slot_ok:
						var host := _nearest_component_car(wcar, comp_sep)
						if host == null:
							host = _target_car
						wcar.set_meta("docked", true)
						wcar.set_meta("ever_docked", true)
						wcar.set_meta("dock_anchor", host)
						wcar.set_meta("dock_rel_m", slot_rel)
	elif _target_state == "return":
		var wave_comp: Dictionary = {}
		var wave_anchor: Node3D = null
		if _player_car != null and is_instance_valid(_player_car) \
				and (_player_car == _target_car or _target_wave.has(_player_car)):
			wave_anchor = _player_car
			wave_comp = _player_component()
		else:
			wave_anchor = _target_car
			wave_comp = _build_component_from(_target_car)
		for i in range(_target_wave.size()):
			var wcar: Node3D = _target_wave[i]
			if _handle_wave_car_retire(wcar, ppos_m, air_now, dt):
				continue
			if air_now or _player_car == wcar:
				if _hold_docked_relative(wcar, dt):
					continue
				_hold_flying_with_target(wcar, dt)
				continue
			if wave_anchor == null or wave_comp.is_empty():
				_hold_flying_with_target(wcar, dt)
				continue
			var pref_s := -1.0 if i == 0 else (1.0 if i == 1 else 0.0)
			var wavoid: Array = []
			for wo in _target_wave:
				if wo != wcar and is_instance_valid(wo) and wo.visible and not wavoid.has(wo):
					wavoid.append(wo)
			for e in _escorts:
				if e != wcar and is_instance_valid(e) and e.visible and not wavoid.has(e):
					wavoid.append(e)
			for cc in wave_comp.get("cars", []):
				if cc != wcar and not wavoid.has(cc):
					wavoid.append(cc)
			if _target_car != wcar and is_instance_valid(_target_car) and not wavoid.has(_target_car):
				wavoid.append(_target_car)
			_step_pursuer_car(wcar, wave_comp, wave_anchor, wavoid, pref_s, dt)
	else:
		# Arrived: hold final-wave cars calmly alongside _target_car.
		if _target_state == "arrived":
			_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
		var tfwd := Vector3(-_target_frame_curr.basis.z.x, 0.0, -_target_frame_curr.basis.z.z).normalized()
		var tvel_m: Vector3 = (_target_car.world_velocity / U) if "world_velocity" in _target_car else Vector3.ZERO
		for i in range(_target_wave.size()):
			var wcar2: Node3D = _target_wave[i]
			if _handle_wave_car_retire(wcar2, ppos_m, air_now, dt):
				continue
			var stage2 := int(wcar2.get_meta("wave_stage", i))
			var slot2 := _wave_slot_rel_m(stage2, wcar2)
			var tpos2 := _target_frame_curr.origin / U
			var tright2 := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
			var wgoal2 := tpos2 + tright2 * slot2.x + tfwd * slot2.z
			_step_separated_wave_car(wcar2, wgoal2, tvel_m, tfwd, dt)


func _step_separated_wave_car(car: Node3D, goal_m: Vector3, goal_vel_m: Vector3, goal_fwd: Vector3, dt: float) -> void:
	var prev_xf: Transform3D = car.curr_transform
	var pos_m: Vector3 = prev_xf.origin / U
	var vel_m: Vector3 = car.get_meta("pilot_vel_m", goal_vel_m)
	var to_goal := goal_m - pos_m
	var h_err := Vector3(to_goal.x, 0.0, to_goal.z)
	var hdist := h_err.length()
	var dy := to_goal.y
	var fast_climb := (_target_state in ["ascent", "landing_descent"]) or goal_vel_m.length() > 50.0 or vel_m.length() > 42.0
	var docked_now := bool(car.get_meta("docked", false))
	var max_ch := 68.0 if fast_climb else (68.0 if hdist > 10.0 else 36.0)
	var max_cy := 48.0 if fast_climb else 36.0
	var ha := 220.0 if fast_climb else (120.0 if docked_now else 85.0)
	var va := 180.0 if fast_climb else 140.0
	var corr_h := Vector3.ZERO
	if hdist > 0.02:
		var ch_spd := minf(max_ch, minf(hdist * 4.5, sqrt(2.0 * (48.0 if fast_climb else 32.0) * hdist)))
		corr_h = (h_err / hdist) * ch_spd
	var corr_y := 0.0
	if absf(dy) > 0.02:
		var cy_spd := minf(max_cy, minf(absf(dy) * 4.5, sqrt(2.0 * 44.0 * absf(dy))))
		corr_y = signf(dy) * cy_spd
	var desired_vel := goal_vel_m + corr_h + Vector3(0.0, corr_y, 0.0)
	vel_m = Vector3(
		move_toward(vel_m.x, desired_vel.x, ha * dt),
		move_toward(vel_m.y, desired_vel.y, va * dt),
		move_toward(vel_m.z, desired_vel.z, ha * dt),
	)
	var next_m := pos_m + vel_m * dt
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var static_r := Planner3D.static_radius_for_car(car_half)
	var sep_boxes := _get_static_obstacles_m(next_m, 75.0)
	if not bool(car.get_meta("docked", false)):
		next_m = _push_clear_of_buildings_m(next_m, static_r, sep_boxes, car_h)
	var prev_fwd := Vector3(-prev_xf.basis.z.x, 0.0, -prev_xf.basis.z.z)
	prev_fwd = prev_fwd.normalized() if prev_fwd.length_squared() > 0.04 else goal_fwd
	var steer_fwd := prev_fwd.lerp(goal_fwd, clampf(8.0 * dt, 0.0, 1.0)).normalized()
	next_m = _push_wave_car_clear_of_target(car, next_m, steer_fwd, sep_boxes)
	var wave_car_sep := _push_clear_of_cars_m(car, next_m, steer_fwd, sep_boxes, true)
	next_m = wave_car_sep["pos"]
	if (wave_car_sep["push_xz"] as Vector3).length_squared() > 1e-4 or bool(wave_car_sep["lifted"]):
		next_m = _push_wave_car_clear_of_target(car, next_m, steer_fwd, sep_boxes)
	if _target_car != null and is_instance_valid(_target_car):
		var tpos_y: float = float(_target_car.curr_transform.origin.y) / U
		if tpos_y >= 76.0:
			next_m.y = maxf(next_m.y, tpos_y - 3.0)
	car.set_meta("pilot_vel_m", vel_m)
	var basis := Basis.looking_at(steer_fwd, Vector3.UP)
	var next_xf := Transform3D(basis, next_m * U)
	car.set_motion(next_xf, prev_xf, dt)


## Clamp the target frame's per-step movement when arriving cleanly without discarding building collision.
func _clamp_target_frame_step(dt: float) -> void:
	var prev_m: Vector3 = _target_frame_prev.origin / U
	var cur_m: Vector3 = _target_frame_curr.origin / U
	var step := cur_m.distance_to(prev_m)
	var max_step := TARGET_FRAME_MAX_STEP_MPS * maxf(dt, 1.0 / 240.0)
	if step <= max_step or step < 0.0001:
		return
	var dir := (cur_m - prev_m) / step
	var clamped_m := prev_m + dir * max_step
	if _target_car != null and is_instance_valid(_target_car):
		var car_half := _car_half_m(_target_car)
		var car_h := _car_height_m(_target_car)
		var car_r := Planner3D.static_radius_for_car(car_half)
		var boxes := _get_static_obstacles_m(clamped_m, 95.0)
		if not _is_spot_clear_m(clamped_m, car_r, boxes, car_h):
			var pushed_m := _push_clear_of_buildings_m(clamped_m, car_r, boxes, car_h)
			if pushed_m.distance_to(prev_m) <= max_step * 1.5:
				clamped_m = pushed_m
			else:
				var slide_dir := pushed_m - prev_m
				var step_pt := prev_m + (slide_dir.normalized() * max_step if slide_dir.length_squared() > 1e-4 else Vector3.ZERO)
				clamped_m = _push_clear_of_buildings_m(step_pt, car_r, boxes, car_h)
				if not _is_spot_clear_m(clamped_m, car_r, boxes, car_h) and _is_spot_clear_m(prev_m, car_r, boxes, car_h):
					clamped_m = prev_m
	_target_frame_curr = Transform3D(_target_frame_curr.basis, clamped_m * U)


func _clear_target_nav() -> void:
	_cancel_target_async_plan()
	_target_nav_goals.clear()
	_target_nav_goal_idx = 0
	_target_nav_wps.clear()
	_target_nav_idx = 1
	_target_nav_last_plan_t = -1000.0
	_target_nav_last_chk_t = -1000.0
	_target_nav_car_plan_fail_t = -99.0
	_target_nav_replan_req = false
	_target_nav_forward_blocked = false
	_target_nav_eff_hspeed = 0.0
	_target_nav_stall_ref = INF
	_target_nav_stall_t = 0.0


func _ensure_target_point_clear_m(pt_m: Vector3, boxes: Array, min_y := 16.0) -> Vector3:
	if _target_car == null or not is_instance_valid(_target_car):
		return pt_m
	var car_half := _car_half_m(_target_car)
	var car_h := _car_height_m(_target_car)
	var car_r := Planner3D.static_radius_for_car(car_half)
	var p := Vector3(pt_m.x, maxf(pt_m.y, min_y), pt_m.z)
	p = _push_clear_of_buildings_m(p, car_r + 0.5, boxes, car_h)
	p.y = maxf(p.y, min_y)
	if not Planner3D.is_point_clear_static(p, car_r, car_h, boxes):
		var safe_y := p.y
		for b in boxes:
			if not (b is Dictionary):
				continue
			if absf(p.x - float(b["cx"])) < float(b["hx"]) + car_r + 1.0 \
					and absf(p.z - float(b["cz"])) < float(b["hz"]) + car_r + 1.0 \
					and p.y + Planner3D.STATIC_TOP_MARGIN_M > float(b["y0"]) \
					and p.y - car_h - Planner3D.STATIC_BOTTOM_MARGIN_M < float(b["y1"]):
				safe_y = maxf(safe_y, float(b["y1"]) + car_h + Planner3D.STATIC_BOTTOM_MARGIN_M + 2.5)
		p.y = safe_y
	return p


func _target_avoid_car_boxes(pos_m: Vector3, radius_m: float) -> Array:
	var excluded := {}
	for wcar in _target_wave:
		if is_instance_valid(wcar):
			excluded[wcar.get_instance_id()] = true
	for ecar in _escorts:
		if is_instance_valid(ecar):
			excluded[ecar.get_instance_id()] = true
	if _player_car != null and is_instance_valid(_player_car):
		excluded[_player_car.get_instance_id()] = true
	var out: Array = []
	for ob in _collect_nearby_car_boxes(pos_m, radius_m, _target_car):
		var oc: Node3D = ob.get("car", null)
		if oc == null or not is_instance_valid(oc):
			continue
		if excluded.has(oc.get_instance_id()):
			continue
		if bool(oc.get_meta("retiring_escort", false)) or bool(oc.get_meta("retiring_wave", false)):
			continue
		out.append(ob)
	return out


func _plan_target_leg_3d(start_m: Vector3, raw_goal_m: Vector3, include_cars := true, max_climb_m := 140.0, extra_margin_m := 0.0) -> Array:
	if _target_car == null or not is_instance_valid(_target_car):
		return [start_m, raw_goal_m]
	var _t_leg0 := 0 if _external_step else Time.get_ticks_usec()
	var car_half := _car_half_m(_target_car)
	var plan_half := car_half + Vector2(extra_margin_m, extra_margin_m) if extra_margin_m > 0.0 else car_half
	var car_h := _car_height_m(_target_car)
	var car_r := Planner3D.static_radius_for_car(car_half)
	var plan_r := Planner3D.static_radius_for_car(plan_half)
	var mid := (start_m + raw_goal_m) * 0.5
	var query_r := clampf(start_m.distance_to(raw_goal_m) * 0.5 + 160.0, 150.0, 440.0)
	var static_boxes := _get_static_obstacles_m(mid, query_r)
	var goal_m := _ensure_target_point_clear_m(raw_goal_m, static_boxes)
	var car_boxes: Array = _target_avoid_car_boxes(start_m, 85.0) if include_cars else []
	# Fast path 0: direct 3D swept line-of-sight is already clear (zero A* cost!).
	if Planner3D.is_point_clear_static(start_m, plan_r, car_h, static_boxes) \
			and Planner3D.is_segment_clear_static(start_m, goal_m, plan_r, car_h, static_boxes) \
			and Planner3D.is_segment_clear_cars(start_m, goal_m, Vector3.RIGHT, Vector3.BACK, plan_half.x, plan_half.y, car_h, car_boxes):
		return [start_m, goal_m]
	# Fast path 1: lightweight 2-segment horizontal bypass check before launching 3D grid A*.
	var h_span0 := Vector3(goal_m.x - start_m.x, 0.0, goal_m.z - start_m.z)
	if h_span0.length_squared() > 16.0:
		var h_perp0 := Vector3(-h_span0.z, 0.0, h_span0.x).normalized()
		var mid_h0 := Vector3(mid.x, lerpf(start_m.y, goal_m.y, 0.5), mid.z)
		for lat_off0 in [44.0, -44.0, 88.0, -88.0]:
			var cand0 := mid_h0 + h_perp0 * float(lat_off0)
			if Planner3D.is_point_clear_static(cand0, plan_r, car_h, static_boxes) \
					and Planner3D.is_segment_clear_static(start_m, cand0, plan_r, car_h, static_boxes) \
					and Planner3D.is_segment_clear_static(cand0, goal_m, plan_r, car_h, static_boxes) \
					and Planner3D.is_point_clear_cars(cand0, Vector3.RIGHT, Vector3.BACK, plan_half.x, plan_half.y, car_h, car_boxes) \
					and Planner3D.is_segment_clear_cars(start_m, cand0, Vector3.RIGHT, Vector3.BACK, plan_half.x, plan_half.y, car_h, car_boxes) \
					and Planner3D.is_segment_clear_cars(cand0, goal_m, Vector3.RIGHT, Vector3.BACK, plan_half.x, plan_half.y, car_h, car_boxes):
				return [start_m, cand0, goal_m]
	var planner := _get_planner()
	var t_plan0 := 0 if _external_step else Time.get_ticks_usec()
	var res: Dictionary = planner.plan_path_world(start_m, goal_m, plan_half, car_h, static_boxes, car_boxes, 900, max_climb_m, 45.0, 9000)
	if bool(res.get("reachable", false)):
		var ww_m: Array = res.get("waypoints_world", [])
		if ww_m.size() >= 2:
			_frame_plan_budget_us -= (2000 if _external_step else (Time.get_ticks_usec() - _t_leg0))
			_frame_heavy_plans += 1
			return ww_m
	if not car_boxes.is_empty():
		_target_nav_car_plan_fail_t = _time
	# Single consolidated static-only fallback with expanded vertical band.
	if not car_boxes.is_empty() or extra_margin_m > 0.0:
		var rem_u := 8000 if _external_step else maxi(3500, 14000 - (Time.get_ticks_usec() - t_plan0))
		res = planner.plan_path_world(start_m, goal_m, car_half, car_h, static_boxes, [], 1100, maxf(max_climb_m, 280.0), 60.0, mini(8000, rem_u))
		_frame_plan_budget_us -= (2000 if _external_step else (Time.get_ticks_usec() - _t_leg0))
		_frame_heavy_plans += 1
		if bool(res.get("reachable", false)):
			var ww1: Array = res.get("waypoints_world", [])
			if ww1.size() >= 2:
				return ww1
	# Fallback 2a: try horizontal lateral bypass midpoints around intervening buildings first.
	var h_span := Vector3(goal_m.x - start_m.x, 0.0, goal_m.z - start_m.z)
	if h_span.length_squared() > 4.0:
		var h_perp := Vector3(-h_span.z, 0.0, h_span.x).normalized()
		var mid_y := lerpf(start_m.y, goal_m.y, 0.5)
		var mid_h := Vector3(mid.x, mid_y, mid.z)
		for lat_off in [36.0, -36.0, 72.0, -72.0, 110.0, -110.0, 155.0, -155.0]:
			var cand_mid := mid_h + h_perp * float(lat_off)
			if Planner3D.is_point_clear_static(cand_mid, car_r, car_h, static_boxes) \
					and Planner3D.is_segment_clear_static(start_m, cand_mid, car_r, car_h, static_boxes) \
					and Planner3D.is_segment_clear_static(cand_mid, goal_m, car_r, car_h, static_boxes):
				return [start_m, cand_mid, goal_m]
	# Fallback 2b: guaranteed collision-free overflight over the tallest intervening skyscraper,
	# then 3D string-pulled against static boxes so no corner is clipped.
	var max_y := maxf(start_m.y, goal_m.y) + 18.0
	for b in static_boxes:
		if not (b is Dictionary):
			continue
		var cx := float(b["cx"])
		var cz := float(b["cz"])
		var hx := float(b["hx"]) + car_r + 2.0
		var hz := float(b["hz"]) + car_r + 2.0
		if Planner3D.segment_hits_aabb_f(start_m.x, 0.0, start_m.z, goal_m.x, 0.0, goal_m.z,
				cx - hx, -10.0, cz - hz, cx + hx, 10.0, cz + hz):
			max_y = maxf(max_y, float(b["y1"]) + car_h + Planner3D.STATIC_BOTTOM_MARGIN_M + 8.0)
	var raw_over: Array = [
		start_m,
		_ensure_target_point_clear_m(Vector3(start_m.x, max_y, start_m.z), static_boxes, max_y),
		_ensure_target_point_clear_m(Vector3(goal_m.x, max_y, goal_m.z), static_boxes, max_y),
		goal_m,
	]
	var pulled: Array = [raw_over[0]]
	var idx := 0
	while idx < raw_over.size() - 1:
		var best_j := idx + 1
		for j in range(raw_over.size() - 1, idx + 1, -1):
			if Planner3D.is_segment_clear_static(raw_over[idx], raw_over[j], car_r, car_h, static_boxes):
				best_j = j
				break
		pulled.append(raw_over[best_j])
		idx = best_j
	return pulled


func _build_corridor_arc_goals(rt: RefCounted, from_m: Vector3, to_m: Vector3,
		y_from: float, y_to: float, step_m := 220.0, skybridge_cap_y := -1.0) -> Array:
	var pts: Array = []
	if rt == null or not rt.is_ready():
		pts.append(to_m)
		return pts
	var s0: float = float(rt.closest_s(from_m))
	var s1: float = float(rt.closest_s(to_m))
	var rlen: float = float(rt.total_length)
	var diff: float = fposmod(s1 - s0 + rlen * 0.5, rlen) - rlen * 0.5 if rt.closed else (s1 - s0)
	var adiff := absf(diff)
	if adiff < 45.0:
		var pt_short := Vector3(to_m.x, y_to, to_m.z)
		if skybridge_cap_y > 0.0 and pt_short.z < 3165.0:
			pt_short.y = minf(pt_short.y, skybridge_cap_y)
		pts.append(pt_short)
		return pts
	var steps := maxi(1, int(ceil(adiff / step_m)))
	for k in range(1, steps + 1):
		var t := float(k) / float(steps)
		var sk := fposmod(s0 + diff * t, rlen) if rt.closed else clampf(s0 + diff * t, 0.0, rlen)
		var p: Vector3 = rt.point_at(sk)
		p.y = lerpf(y_from, y_to, t)
		# Stay cleanly underneath the high Bund skybridges (y0 >= 101.5m) until north of z=3165m.
		if skybridge_cap_y > 0.0 and p.z < 3165.0:
			p.y = minf(p.y, skybridge_cap_y)
		pts.append(p)
	return pts


func _step_target_nav(dt: float, max_hspeed: float, max_vspeed: float, final_fwd: Vector3,
		stop_at_end: bool, allow_car_avoid := true, max_climb_m := 140.0) -> bool:
	if _target_car == null or not is_instance_valid(_target_car):
		return false
	if _target_nav_goals.is_empty():
		return true
	var pos_m: Vector3 = _target_car.curr_transform.origin / U
	var car_half := _car_half_m(_target_car)
	var car_h := _car_height_m(_target_car)
	var high_speed_mode := (max_hspeed > 60.0)
	var plan_margin := 3.5 if high_speed_mode else 0.0
	var plan_half := car_half + Vector2(plan_margin, plan_margin)
	var plan_r := Planner3D.static_radius_for_car(plan_half)
	var car_r := Planner3D.static_radius_for_car(car_half)
	var cur_vel_m: Vector3 = _target_car.get_meta("pilot_vel_m", Vector3.ZERO)
	var vel_h := Vector3(cur_vel_m.x, 0.0, cur_vel_m.z)
	var cur_hspd := vel_h.length()

	var leg_adv_r := maxf(20.0, max_hspeed * 0.28)
	while _target_nav_goal_idx < _target_nav_goals.size() - 1:
		var g_cur: Vector3 = _target_nav_goals[_target_nav_goal_idx]
		var g_passed := false
		if _target_nav_goal_idx > 0:
			var g_seg := g_cur - (_target_nav_goals[_target_nav_goal_idx - 1] as Vector3)
			if g_seg.length_squared() > 1.0 and (pos_m - g_cur).dot(g_seg) >= 0.0 and pos_m.distance_to(g_cur) <= maxf(65.0, leg_adv_r * 1.8):
				g_passed = true
		if pos_m.distance_to(g_cur) <= leg_adv_r or g_passed:
			_target_nav_goal_idx += 1
			_target_nav_wps.clear()
			_target_nav_idx = 1
			_target_nav_stall_ref = INF
			_target_nav_stall_t = 0.0
		else:
			break

	var is_last_leg := (_target_nav_goal_idx == _target_nav_goals.size() - 1)
	var leg_goal: Vector3 = _target_nav_goals[_target_nav_goal_idx]
	if is_last_leg:
		var hdist_last := Vector2(pos_m.x - leg_goal.x, pos_m.z - leg_goal.z).length()
		var dy_last := absf(pos_m.y - leg_goal.y)
		if (stop_at_end and hdist_last < 1.5 and dy_last < 1.0) \
				or (not stop_at_end and pos_m.distance_to(leg_goal) < 18.0):
			_target_frame_curr = _target_car.curr_transform
			return true

	# Check whether the current polyline needs (re)planning or predictive braking.
	var age := _time - _target_nav_last_plan_t
	var min_replan_age := 0.55 if high_speed_mode else 0.80
	var chk_interval := 0.22 if high_speed_mode else 0.30
	if not high_speed_mode:
		_target_nav_forward_blocked = false
		_target_nav_eff_hspeed = 0.0
	var need_replan := _target_nav_wps.size() < 2
	if not need_replan and _target_nav_replan_req and age >= min_replan_age:
		need_replan = true
	if (_time - _target_nav_last_chk_t) >= chk_interval:
		_target_nav_last_chk_t = _time
		if not need_replan:
			var idx_chk := clampi(_target_nav_idx, 0, _target_nav_wps.size() - 1)
			var next_wp: Vector3 = _target_nav_wps[idx_chk]
			var seg_mid := (pos_m + next_wp) * 0.5
			var seg_r := pos_m.distance_to(next_wp) * 0.5 + 32.0
			var seg_static := _get_static_obstacles_m(seg_mid, seg_r)
			var static_bad := not Planner3D.is_segment_clear_static(pos_m, next_wp, car_r, car_h, seg_static)
			var dyn_bad := false
			if not static_bad and allow_car_avoid and pos_m.y < 88.0 and (_time - _target_nav_car_plan_fail_t) >= 1.2:
				var seg_len := pos_m.distance_to(next_wp)
				var near_end := next_wp if seg_len <= 45.0 else pos_m.lerp(next_wp, 45.0 / maxf(seg_len, 0.001))
				var near_mid := (pos_m + near_end) * 0.5
				var near_r := pos_m.distance_to(near_end) * 0.5 + 24.0
				var seg_cars := _target_avoid_car_boxes(near_mid, near_r)
				if not seg_cars.is_empty():
					dyn_bad = not Planner3D.is_segment_clear_3d(pos_m, near_end, Vector3.RIGHT, Vector3.BACK, car_half, car_h, [], seg_cars)
			var wp2_bad := false
			if not static_bad and not dyn_bad and high_speed_mode and idx_chk + 1 < _target_nav_wps.size():
				var next_wp2: Vector3 = _target_nav_wps[idx_chk + 1]
				var seg_mid2 := (next_wp + next_wp2) * 0.5
				var seg_r2 := next_wp.distance_to(next_wp2) * 0.5 + 32.0
				var seg_static2 := _get_static_obstacles_m(seg_mid2, seg_r2)
				if not Planner3D.is_segment_clear_static(next_wp, next_wp2, plan_r, car_h, seg_static2):
					wp2_bad = true
			if static_bad or dyn_bad or wp2_bad:
				var allow_now := (age >= min_replan_age) or (static_bad and pos_m.distance_to(next_wp) < 40.0 and age >= 0.35)
				if allow_now:
					need_replan = true
				else:
					_target_nav_replan_req = true
		_target_nav_forward_blocked = false
		if high_speed_mode and cur_hspd > 18.0:
			var vel_h_dir := vel_h / cur_hspd
			var probe_d := clampf(cur_hspd * 0.85, 32.0, 115.0)
			var probe_end := pos_m + vel_h_dir * probe_d
			var p_mid := (pos_m + probe_end) * 0.5
			var p_boxes := _get_static_obstacles_m(p_mid, probe_d * 0.5 + 24.0)
			if not Planner3D.is_segment_clear_static(pos_m, probe_end, car_r + 1.5, car_h, p_boxes):
				_target_nav_forward_blocked = true

	if not _target_inflight_job.is_empty():
		var t_tid := int(_target_inflight_job["task_id"])
		if WorkerThreadPool.is_task_completed(t_tid):
			WorkerThreadPool.wait_for_task_completion(t_tid)
			_async_planner_pool.append(_target_inflight_job["planner"])
			var t_res_wps: Array = (_target_inflight_job["out"] as Array)[0]
			var t_car_failed := bool((_target_inflight_job["out"] as Array)[1])
			var t_goal_chk: Vector3 = _target_inflight_job["goal"]
			var t_had_cars := bool(_target_inflight_job.get("had_cars", false))
			_target_inflight_job.clear()
			if t_had_cars and t_car_failed:
				_target_nav_car_plan_fail_t = _time
			if t_res_wps.size() >= 2 and t_goal_chk.distance_to(leg_goal) < 5.0:
				_target_nav_wps = t_res_wps
				_target_nav_idx = 1
				_target_nav_last_plan_t = _time
				_target_nav_replan_req = false
				need_replan = false
		else:
			if _target_nav_wps.size() >= 2:
				need_replan = false

	if need_replan and (_target_nav_wps.size() < 2 or not _in_sync_advance or _astar_calls_this_frame < MAX_ASTAR_CALLS_PER_FRAME):
		_target_nav_last_plan_t = _time
		_target_nav_replan_req = false
		if not _in_sync_advance and _target_inflight_job.is_empty():
			# Fast O(1) direct check on main thread; offload heavy 3D A* to WorkerThreadPool!
			var t_mid := (pos_m + leg_goal) * 0.5
			var t_qr := clampf(pos_m.distance_to(leg_goal) * 0.5 + 160.0, 150.0, 440.0)
			var t_sboxes := _get_static_obstacles_m(t_mid, t_qr).duplicate()
			var t_goal_m := _ensure_target_point_clear_m(leg_goal, t_sboxes)
			var t_cboxes_raw := _target_avoid_car_boxes(pos_m, 85.0) if allow_car_avoid else []
			if Planner3D.is_point_clear_static(pos_m, plan_r, car_h, t_sboxes) \
					and Planner3D.is_segment_clear_static(pos_m, t_goal_m, plan_r, car_h, t_sboxes) \
					and Planner3D.is_segment_clear_cars(pos_m, t_goal_m, Vector3.RIGHT, Vector3.BACK, plan_half.x, plan_half.y, car_h, t_cboxes_raw):
				_target_nav_wps = [pos_m, t_goal_m]
				_target_nav_idx = 1
			else:
				if _target_nav_wps.size() < 2:
					# Seed temporary direct waypoint so car moves smoothly for 1-2 frames while WorkerThreadPool finishes.
					_target_nav_wps = [pos_m, t_goal_m]
					_target_nav_idx = 1
				var tw_pl := _acquire_async_planner()
				var tw_cars := _strip_boxes_for_worker(t_cboxes_raw)
				var tw_out := [[], false]
				var tw_tid := WorkerThreadPool.add_task(func() -> void:
					var r1: Dictionary = tw_pl.plan_path_world(pos_m, t_goal_m, plan_half, car_h, t_sboxes, tw_cars, 1100, max_climb_m, 45.0, 0)
					if bool(r1.get("reachable", false)) and (r1.get("waypoints_world", []) as Array).size() >= 2:
						tw_out[0] = r1["waypoints_world"]
						return
					tw_out[1] = true
					var r2: Dictionary = tw_pl.plan_path_world(pos_m, t_goal_m, car_half, car_h, t_sboxes, [], 1400, maxf(max_climb_m, 280.0), 60.0, 0)
					if bool(r2.get("reachable", false)) and (r2.get("waypoints_world", []) as Array).size() >= 2:
						tw_out[0] = r2["waypoints_world"]
				)
				_target_inflight_job = {"task_id": tw_tid, "planner": tw_pl, "out": tw_out, "goal": leg_goal, "had_cars": not tw_cars.is_empty()}
		elif _in_sync_advance:
			_astar_calls_this_frame += 1
			_target_nav_wps = _plan_target_leg_3d(pos_m, leg_goal, allow_car_avoid, max_climb_m, plan_margin)
			_target_nav_idx = 1
	elif need_replan:
		_target_nav_replan_req = true

	var lk_dist := clampf(cur_hspd * 0.38, 24.0, 48.0) if high_speed_mode else 26.0
	var wp_idx := clampi(_target_nav_idx, 1, maxi(_target_nav_wps.size() - 1, 1))
	while wp_idx < _target_nav_wps.size() - 1:
		var cur_wp: Vector3 = _target_nav_wps[wp_idx]
		var d_wp := pos_m.distance_to(cur_wp)
		var passed := false
		if wp_idx > 0:
			var prev_wp: Vector3 = _target_nav_wps[wp_idx - 1]
			var seg_v := cur_wp - prev_wp
			if seg_v.length_squared() > 1.0 and (pos_m - cur_wp).dot(seg_v) >= 0.0:
				passed = true
		if d_wp <= maxf(6.5, max_hspeed * 0.12) or passed:
			wp_idx += 1
			continue
		if d_wp <= lk_dist:
			var nxt_wp: Vector3 = _target_nav_wps[wp_idx + 1]
			var lk_mid := (pos_m + nxt_wp) * 0.5
			var lk_r := pos_m.distance_to(nxt_wp) * 0.5 + 26.0
			var lk_boxes := _get_static_obstacles_m(lk_mid, lk_r)
			var lk_clear := Planner3D.is_segment_clear_static(pos_m, nxt_wp, car_r + 2.0, car_h, lk_boxes) if high_speed_mode \
					else Planner3D.is_segment_clear_3d(pos_m, nxt_wp, Vector3.RIGHT, Vector3.BACK, car_half, car_h, lk_boxes, [])
			if lk_clear:
				wp_idx += 1
				continue
		break
	_target_nav_idx = wp_idx

	var target_wp: Vector3 = _target_nav_wps[wp_idx] if wp_idx < _target_nav_wps.size() else leg_goal
	var eff_hspeed := max_hspeed
	var eff_vspeed := max_vspeed
	if high_speed_mode:
		var cur_dir_xz := Vector3(target_wp.x - pos_m.x, 0.0, target_wp.z - pos_m.z)
		if cur_dir_xz.length_squared() > 1.0:
			cur_dir_xz = cur_dir_xz.normalized()
			var next_pt := target_wp + final_fwd * 40.0
			if wp_idx + 1 < _target_nav_wps.size():
				next_pt = _target_nav_wps[wp_idx + 1]
			elif _target_nav_goal_idx + 1 < _target_nav_goals.size():
				next_pt = _target_nav_goals[_target_nav_goal_idx + 1]
			var next_dir_xz := Vector3(next_pt.x - target_wp.x, 0.0, next_pt.z - target_wp.z)
			if next_dir_xz.length_squared() > 1.0:
				next_dir_xz = next_dir_xz.normalized()
				var turn_rad := acos(clampf(cur_dir_xz.dot(next_dir_xz), -1.0, 1.0))
				var v_corner := max_hspeed
				if turn_rad > 1.35:
					v_corner = 28.0
				elif turn_rad > 0.18:
					v_corner = lerpf(max_hspeed, 34.0, smoothstep(0.18, 1.35, turn_rad))
				var d_to_wp_h := Vector2(target_wp.x - pos_m.x, target_wp.z - pos_m.z).length()
				var v_brake := sqrt(v_corner * v_corner + 2.0 * 34.0 * maxf(d_to_wp_h - 8.0, 0.0))
				eff_hspeed = minf(eff_hspeed, v_brake)
			if cur_hspd > 28.0:
				var cos_align := clampf((vel_h / cur_hspd).dot(cur_dir_xz), -1.0, 1.0)
				if cos_align < 0.90:
					var align_cap := lerpf(36.0, max_hspeed, clampf((cos_align - 0.5) / 0.4, 0.0, 1.0))
					eff_hspeed = minf(eff_hspeed, align_cap)
		if _target_nav_forward_blocked:
			eff_hspeed = minf(eff_hspeed, 42.0)
		eff_hspeed = clampf(eff_hspeed, 26.0, max_hspeed)
		if _target_nav_eff_hspeed <= 1.0:
			_target_nav_eff_hspeed = eff_hspeed
		else:
			var spd_rate := 58.0 if eff_hspeed < _target_nav_eff_hspeed else 42.0
			_target_nav_eff_hspeed = move_toward(_target_nav_eff_hspeed, eff_hspeed, spd_rate * dt)
		eff_hspeed = _target_nav_eff_hspeed
		eff_vspeed = max_vspeed * clampf(eff_hspeed / maxf(max_hspeed, 1.0), 0.35, 1.0)
	var final_stop_goal: Vector3 = leg_goal if (is_last_leg and stop_at_end) else Vector3.INF
	var is_final_stop := is_last_leg and stop_at_end and (wp_idx == _target_nav_wps.size() - 1)
	var hit_guard := _step_aerial_car(_target_car, target_wp, Vector3.ZERO, final_fwd, dt,
			false, is_final_stop, final_stop_goal, false, eff_hspeed, eff_vspeed)
	if hit_guard:
		_target_nav_replan_req = true

	var now_m: Vector3 = _target_car.curr_transform.origin / U
	_target_frame_curr = _target_car.curr_transform
	var rem_leg := now_m.distance_to(target_wp)
	for j in range(wp_idx, _target_nav_wps.size() - 1):
		rem_leg += (_target_nav_wps[j] as Vector3).distance_to(_target_nav_wps[j + 1] as Vector3)
	if _target_nav_stall_ref == INF:
		_target_nav_stall_ref = rem_leg
		_target_nav_stall_t = 0.0
	elif rem_leg < _target_nav_stall_ref - 2.0:
		_target_nav_stall_ref = rem_leg
		_target_nav_stall_t = 0.0
	else:
		_target_nav_stall_t += dt
		if _target_nav_stall_t >= 1.6 and _astar_calls_this_frame < MAX_ASTAR_CALLS_PER_FRAME:
			_astar_calls_this_frame += 1
			_target_nav_stall_t = 0.0
			_target_nav_stall_ref = rem_leg
			_target_nav_last_plan_t = _time
			_target_nav_wps = _plan_target_leg_3d(now_m, leg_goal, false, maxf(max_climb_m, 260.0), plan_margin)
			_target_nav_idx = 1

	if is_last_leg:
		var hdist_now := Vector2(now_m.x - leg_goal.x, now_m.z - leg_goal.z).length()
		var dy_now := absf(now_m.y - leg_goal.y)
		if (stop_at_end and hdist_now < 1.5 and dy_now < 1.0) \
				or (not stop_at_end and now_m.distance_to(leg_goal) < 18.0):
			return true
	return false


func _update_target_lane(dt: float) -> void:
	var pcar: Node3D = _player_car
	var player_airborne := _is_player_airborne()
	var player_grounded := (not player_airborne) and (pcar != null and is_instance_valid(pcar))
	var player_on_other: bool = player_grounded and pcar != _target_car
	if player_airborne or not player_on_other:
		_clear_pursuit_state(_target_car)
		if pcar == _target_car and (_target_car.has_meta("dock_anchor") or bool(_target_car.get_meta("stationary_hold", false))):
			# 玩家已登车：目标车独立巡航，不再跟随旧停靠锚点。
			_clear_pilot_state(_target_car)
		if not _hold_docked_relative(_target_car, dt):
			_cruise_smoothly_along_corridor(_target_car, dt)
		_target_frame_curr = _target_car.curr_transform
		var pos_m: Vector3 = _target_car.curr_transform.origin / U
		var rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
		_target_s = rt.closest_s(pos_m)
		return
	var comp := _player_component()
	var target_anchor: Node3D = pcar
	if target_anchor != null and is_instance_valid(target_anchor):
		var avoid_list: Array = []
		for e in _escorts:
			if e != _target_car and is_instance_valid(e) and e.visible and not avoid_list.has(e):
				avoid_list.append(e)
		for cc in comp.get("cars", []):
			if cc != _target_car and not avoid_list.has(cc):
				avoid_list.append(cc)
		for w in _target_wave:
			if w != _target_car and is_instance_valid(w) and not avoid_list.has(w):
				avoid_list.append(w)
		var pref_s := 1.0 if _target_lane_m >= 0.0 else -1.0
		_step_pursuer_car(_target_car, comp, target_anchor, avoid_list, pref_s, dt)
		_target_frame_curr = _target_car.curr_transform
		return
	var route: RefCounted = _routes["loop"]
	_target_s = fposmod(_target_s + 30.0 * dt, route.total_length)
	var sm2: Dictionary = route.sample_at(_target_s)
	var basis := _clamped_pitch_basis(sm2["tangent"], 0.0, 0.0)
	_target_frame_curr = Transform3D(basis, sm2["pos"] * U)
	_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)


func _update_target_return(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	var anchor := _get_anchor_car()
	var anchor_fwd := Vector3.RIGHT
	var anchor_m := Vector3(0.0, 64.0, 3105.0)
	if anchor != null and is_instance_valid(anchor) and anchor != _target_car:
		var af := _anchor_frame_m(anchor)
		anchor_m = af["pos"]
		anchor_fwd = af["fwd"]
		if not _target_nav_goals.is_empty():
			var last_g: Vector3 = _target_nav_goals[_target_nav_goals.size() - 1]
			var aim_m := anchor_m + Vector3(0.0, 12.0, 0.0)
			if last_g.distance_to(aim_m) > 45.0:
				_target_nav_goals[_target_nav_goals.size() - 1] = aim_m
				if _target_nav_goal_idx == _target_nav_goals.size() - 1:
					_target_nav_replan_req = true
	var done := _step_target_nav(dt, 48.0, 18.0, anchor_fwd, false, true, 140.0)
	var pos_m: Vector3 = _target_car.curr_transform.origin / U
	var near_anchor := pos_m.distance_to(anchor_m) <= 135.0 and pos_m.y <= anchor_m.y + 42.0
	if done or near_anchor:
		_clear_target_nav()
		_clear_pilot_state(_target_car)
		_target_state = "lane"
		_target_route_kind = _convoy_route_kind


func _clamped_pitch_basis(fwd: Vector3, _max_pitch_deg := MAX_CLIMB_PITCH_DEG, _bank_rad := 0.0) -> Basis:
	var flat := Vector2(fwd.x, fwd.z)
	var h_len := flat.length()
	if h_len < 1e-4:
		flat = Vector2(0.0, 1.0)
		h_len = 1.0
	var h_dir := flat / h_len
	return Basis.looking_at(Vector3(h_dir.x, 0.0, h_dir.y), Vector3.UP)


func _record_target_accel_telemetry(dt: float, analytic_vel_m := Vector3.INF) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	var dt_eff := maxf(dt, 0.0001)
	var step_vel_m := (_target_frame_curr.origin - _target_frame_prev.origin) / (U * dt_eff)
	var cur_vel_m := analytic_vel_m if analytic_vel_m != Vector3.INF else step_vel_m
	if _target_has_prev_vel and not _target_snap and dt > 0.0001 and _target_state in ["transition", "high", "ascent", "landing_descent"]:
		var inst_a := (cur_vel_m - _target_prev_vel_m).length() / dt_eff
		# Guard against any real spatial jump exceeding float32 ULP tolerance (0.12 m).
		if analytic_vel_m != Vector3.INF:
			var pos_err := (step_vel_m - cur_vel_m).length() * dt_eff
			if pos_err > 0.12:
				inst_a = maxf(inst_a, (pos_err / dt_eff) / dt_eff)
		_target_max_inst_accel_mps2 = maxf(_target_max_inst_accel_mps2, inst_a)
		var is_acc := inst_a > 0.85
		if _target_state in ["transition", "high"]:
			_target_loop_total_t += dt_eff
			if is_acc:
				_target_loop_accel_t += dt_eff
				_target_loop_coast_t = 0.0
				if not _target_in_loop_accel:
					_target_loop_accel_periods += 1
					_target_in_loop_accel = true
			elif inst_a < 0.55:
				_target_loop_coast_t += dt_eff
				if _target_loop_coast_t >= 0.14:
					_target_in_loop_accel = false
			else:
				_target_loop_coast_t = 0.0
		elif _target_state in ["ascent", "landing_descent"]:
			if is_acc:
				_target_ascent_coast_t = 0.0
				if not _target_in_ascent_accel:
					_target_ascent_accel_periods += 1
					_target_in_ascent_accel = true
			elif inst_a < 0.55:
				_target_ascent_coast_t += dt_eff
				if _target_ascent_coast_t >= 0.14:
					_target_in_ascent_accel = false
			else:
				_target_ascent_coast_t = 0.0
	_target_prev_vel_m = cur_vel_m
	_target_has_prev_vel = true


func _build_target_high_segs() -> void:
	_target_high_segs.clear()
	var y := TARGET_LOOP_Y_M
	var v := TARGET_LOOP_SPEED_MPS
	var R := TARGET_LOOP_TURN_R_M
	# 2-straight (1800 m = 71.4%) + 2-semicircle (722.6 m = 28.6%, R = 115 m) rounded stadium oval
	var raw: Array = [
		{"kind": "line", "p0": Vector3(R, y, 3335.0), "p1": Vector3(R, y, 4235.0), "v0": v, "v1": v},
		{"kind": "arc", "cx": 0.0, "cz": 4235.0, "y": y, "R": R, "a0": 0.0, "a1": PI, "v": v},
		{"kind": "line", "p0": Vector3(-R, y, 4235.0), "p1": Vector3(-R, y, 3335.0), "v0": v, "v1": v},
		{"kind": "arc", "cx": 0.0, "cz": 3335.0, "y": y, "R": R, "a0": PI, "a1": 2.0 * PI, "v": v},
	]
	var total_t := 0.0
	for seg in raw:
		var dur := 0.0
		if seg["kind"] == "line":
			dur = (seg["p0"] as Vector3).distance_to(seg["p1"] as Vector3) / v
		else:
			dur = absf(float(seg["a1"]) - float(seg["a0"])) * R / v
		seg["dur"] = dur
		seg["t0"] = total_t
		total_t += dur
		seg["t1"] = total_t
		_target_high_segs.append(seg)
	_target_high_dur = maxf(total_t, 1.0)


func _loop_scale_at_s(rt: RefCounted, s: float, lat: float) -> float:
	if absf(lat) < 0.05:
		return 1.0
	var sm_a: Dictionary = rt.sample_at(s)
	var sm_b: Dictionary = rt.sample_at(s + 1.0)
	var ta := Vector3(sm_a["tangent"].x, 0.0, sm_a["tangent"].z).normalized()
	var tb := Vector3(sm_b["tangent"].x, 0.0, sm_b["tangent"].z).normalized()
	var ra := Vector3(-ta.z, 0.0, ta.x)
	var rb := Vector3(-tb.z, 0.0, tb.x)
	var pa := (sm_a["pos"] as Vector3) + ra * lat
	var pb := (sm_b["pos"] as Vector3) + rb * lat
	return clampf(pa.distance_to(pb), 0.45, 2.5)


func _make_loop_climb_dur(start_m: Vector3, y1: float, dur: float, v0: float, _v1: float) -> Dictionary:
	var rt: RefCounted = _routes["loop"]
	var L := float(rt.total_length)
	var s0 := float(rt.closest_s(start_m))
	var sm0: Dictionary = rt.sample_at(s0)
	var tan0 := Vector3(sm0["tangent"].x, 0.0, sm0["tangent"].z).normalized()
	if tan0.length_squared() < 1e-4:
		tan0 = Vector3.RIGHT
	var rgt0 := Vector3(-tan0.z, 0.0, tan0.x)
	var off_vec0 := Vector3(start_m.x - float(sm0["pos"].x), 0.0, start_m.z - float(sm0["pos"].z))
	var lat0 := off_vec0.dot(rgt0)
	var off_err0 := off_vec0 - rgt0 * lat0
	if off_err0.length() > 6.0:
		off_err0 = Vector3.ZERO
	var sc_max := 1.0
	for k in 5:
		sc_max = maxf(sc_max, _loop_scale_at_s(rt, fposmod(s0 + v0 * dur * float(k) / 4.0, L), lat0))
	var v_s := minf(v0, v0 / sc_max)
	var s_end := fposmod(s0 + v_s * dur, L)
	var sm1: Dictionary = rt.sample_at(s_end)
	var tan1 := Vector3(sm1["tangent"].x, 0.0, sm1["tangent"].z).normalized()
	if tan1.length_squared() < 1e-4:
		tan1 = Vector3.RIGHT
	var rgt1 := Vector3(-tan1.z, 0.0, tan1.x)
	var end_cpos := Vector3(sm1["pos"].x, y1, sm1["pos"].z)
	var end_pos := Vector3(sm1["pos"].x + rgt1.x * lat0, y1, sm1["pos"].z + rgt1.z * lat0)
	var v1_world := v_s * _loop_scale_at_s(rt, s_end, lat0)
	return {
		"kind": "loop_climb", "s0": s0, "s_end": s_end, "ds_total": v_s * dur, "lat0": lat0, "off_err0": off_err0,
		"y0": start_m.y, "y1": y1, "v0": v_s * _loop_scale_at_s(rt, s0, lat0), "v1": v1_world,
		"vs0": v_s, "vs1": v_s, "dur": dur,
		"end_pos": end_pos, "end_cpos": end_cpos, "end_fwd": tan1, "end_v": v1_world,
	}


func _make_loop_climb_to_s(s0: float, lat0: float, y: float, target_cpos: Vector3, v0_world: float, v1_world: float) -> Dictionary:
	var rt: RefCounted = _routes["loop"]
	var L := float(rt.total_length)
	var s_end := float(rt.closest_s(target_cpos))
	var ds := fposmod(s_end - s0, L)
	if ds <= 0.5:
		return {}
	var vs0 := v0_world / maxf(_loop_scale_at_s(rt, s0, lat0), 0.45)
	var vs1 := v1_world / maxf(_loop_scale_at_s(rt, s_end, lat0), 0.45)
	var dur := maxf(ds / maxf(0.5 * (vs0 + vs1), 0.5), 0.05)
	var sm1: Dictionary = rt.sample_at(s_end)
	var tan1 := Vector3(sm1["tangent"].x, 0.0, sm1["tangent"].z).normalized()
	if tan1.length_squared() < 1e-4:
		tan1 = Vector3.RIGHT
	var rgt1 := Vector3(-tan1.z, 0.0, tan1.x)
	var end_cpos := Vector3(sm1["pos"].x, y, sm1["pos"].z)
	var end_pos := Vector3(sm1["pos"].x + rgt1.x * lat0, y, sm1["pos"].z + rgt1.z * lat0)
	return {
		"kind": "loop_climb", "s0": s0, "s_end": s_end, "ds_total": ds, "lat0": lat0, "off_err0": Vector3.ZERO,
		"y0": y, "y1": y, "v0": v0_world, "v1": v1_world, "vs0": vs0, "vs1": vs1, "dur": dur,
		"end_pos": end_pos, "end_cpos": end_cpos, "end_fwd": tan1, "end_v": v1_world,
	}


func _loop_climb_pos_at(seg: Dictionary, local_t: float) -> Vector3:
	var rt: RefCounted = _routes["loop"]
	var L := float(rt.total_length)
	var dur := maxf(float(seg["dur"]), 0.0001)
	var u := clampf(local_t / dur, 0.0, 1.0)
	var ds_total := float(seg.get("ds_total", 0.0))
	var vs0 := float(seg.get("vs0", 28.0))
	var vs1 := float(seg.get("vs1", vs0))
	var s_off := ds_total * u
	if absf(vs1 - vs0) > 0.01 and ds_total > 1e-4:
		var v_avg_s := maxf(0.5 * (vs0 + vs1), 0.1)
		var f_s := (vs0 * u + (vs1 - vs0) * (u * u * u - 0.5 * u * u * u * u)) / v_avg_s
		s_off = ds_total * clampf(f_s, 0.0, 1.0)
	var s_cur := fposmod(float(seg["s0"]) + s_off, L)
	var sm: Dictionary = rt.sample_at(s_cur)
	var tan_h := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if tan_h.length_squared() < 1e-4:
		tan_h = Vector3.RIGHT
	var rgt := Vector3(-tan_h.z, 0.0, tan_h.x)
	var lat0 := float(seg.get("lat0", 0.0))
	var h5 := u * u * u * (10.0 + u * (-15.0 + 6.0 * u))
	var y := lerpf(float(seg["y0"]), float(seg["y1"]), h5)
	var off_err: Vector3 = seg.get("off_err0", Vector3.ZERO) * (1.0 - h5)
	return Vector3(sm["pos"].x + rgt.x * lat0 + off_err.x, y, sm["pos"].z + rgt.z * lat0 + off_err.z)


func _finalize_segs(raw: Array) -> float:
	var total_t := 0.0
	for seg in raw:
		var k := String(seg["kind"])
		var dur := 0.0
		if k == "line":
			var l := (seg["p0"] as Vector3).distance_to(seg["p1"] as Vector3)
			var vavg := maxf(0.5 * (float(seg["v0"]) + float(seg["v1"])), 1.0)
			dur = l / vavg
		elif k == "arc":
			var va0 := float(seg.get("v0", seg.get("v", TARGET_LOOP_SPEED_MPS)))
			var va1 := float(seg.get("v1", va0))
			dur = absf(float(seg["a1"]) - float(seg["a0"])) * float(seg["R"]) / maxf(0.5 * (va0 + va1), 1.0)
		elif k == "loop_climb":
			dur = float(seg["dur"])
		elif k == "vflare":
			var l_arc := absf(float(seg["p1"]) - float(seg["p0"])) * float(seg["R_v"])
			var vavg2 := maxf(0.5 * (float(seg["v0"]) + float(seg["v1"])), 1.0)
			dur = l_arc / vavg2
		seg["dur"] = maxf(dur, 0.001)
		seg["t0"] = total_t
		total_t += float(seg["dur"])
		seg["t1"] = total_t
	return total_t


func _eval_target_segs(segs: Array, t_val: float) -> Dictionary:
	if segs.is_empty():
		return {"pos": Vector3(0.0, TARGET_LOOP_Y_M, 3400.0), "fwd": Vector3.BACK, "vel": Vector3.BACK * TARGET_LOOP_SPEED_MPS, "bank": 0.0}
	var last_seg: Dictionary = segs[segs.size() - 1]
	var total_t := float(last_seg["t1"])
	var t := clampf(t_val, 0.0, total_t)
	var seg: Dictionary = last_seg
	for s in segs:
		if t <= float(s["t1"]) + 1e-6:
			seg = s
			break
	var dur := maxf(float(seg["dur"]), 0.0001)
	var local_t := clampf(t - float(seg["t0"]), 0.0, dur)
	var u := clampf(local_t / dur, 0.0, 1.0)
	var kind := String(seg["kind"])
	if kind == "line":
		var p0: Vector3 = seg["p0"]
		var p1: Vector3 = seg["p1"]
		var v0 := float(seg["v0"])
		var v1 := float(seg["v1"])
		var d := p1 - p0
		var L := d.length()
		var fwd := d / maxf(L, 1e-5) if L > 1e-5 else Vector3.BACK
		var s_frac := u
		var spd := v0
		if absf(v1 - v0) > 0.01 and L > 1e-4:
			var sm3 := u * u * (3.0 - 2.0 * u)
			spd = lerpf(v0, v1, sm3)
			var dist_u := (v0 * local_t + (v1 - v0) * dur * (u * u * u - 0.5 * u * u * u * u))
			s_frac = clampf(dist_u / L, 0.0, 1.0)
		return {"pos": p0.lerp(p1, s_frac), "fwd": fwd, "vel": fwd * spd, "bank": 0.0}
	elif kind == "arc":
		var cx := float(seg["cx"])
		var cz := float(seg["cz"])
		var y := float(seg["y"])
		var R := float(seg["R"])
		var a0 := float(seg["a0"])
		var a1 := float(seg["a1"])
		var va0 := float(seg.get("v0", seg.get("v", TARGET_LOOP_SPEED_MPS)))
		var va1 := float(seg.get("v1", va0))
		var l_arc_h := absf(a1 - a0) * R
		var s_frac_a := u
		var v := va0
		if absf(va1 - va0) > 0.01 and l_arc_h > 1e-4:
			var sm3_a := u * u * (3.0 - 2.0 * u)
			v = lerpf(va0, va1, sm3_a)
			var dist_a := va0 * local_t + (va1 - va0) * dur * (u * u * u - 0.5 * u * u * u * u)
			s_frac_a = clampf(dist_a / l_arc_h, 0.0, 1.0)
		var a := lerpf(a0, a1, s_frac_a)
		var sgn := 1.0 if a1 >= a0 else -1.0
		var pos := Vector3(cx + R * cos(a), y, cz + R * sin(a))
		var fwd := Vector3(-sin(a) * sgn, 0.0, cos(a) * sgn).normalized()
		return {"pos": pos, "fwd": fwd, "vel": fwd * v, "bank": 0.0}
	elif kind == "loop_climb":
		var rt_lc: RefCounted = _routes["loop"]
		var L_lc := float(rt_lc.total_length)
		var ds_total_lc := float(seg.get("ds_total", 0.0))
		var vs0_lc := float(seg.get("vs0", 28.0))
		var vs1_lc := float(seg.get("vs1", vs0_lc))
		var s_off_lc := ds_total_lc * u
		var vs_cur := vs0_lc
		if absf(vs1_lc - vs0_lc) > 0.01 and ds_total_lc > 1e-4:
			var sm3_lc := u * u * (3.0 - 2.0 * u)
			vs_cur = lerpf(vs0_lc, vs1_lc, sm3_lc)
			var v_avg_lc := maxf(0.5 * (vs0_lc + vs1_lc), 0.1)
			var f_lc := (vs0_lc * u + (vs1_lc - vs0_lc) * (u * u * u - 0.5 * u * u * u * u)) / v_avg_lc
			s_off_lc = ds_total_lc * clampf(f_lc, 0.0, 1.0)
		var s_cur_lc := fposmod(float(seg["s0"]) + s_off_lc, L_lc)
		var sm_lc: Dictionary = rt_lc.sample_at(s_cur_lc)
		var tan_lc := Vector3(sm_lc["tangent"].x, 0.0, sm_lc["tangent"].z).normalized()
		if tan_lc.length_squared() < 1e-4:
			tan_lc = Vector3.RIGHT
		var rgt_lc := Vector3(-tan_lc.z, 0.0, tan_lc.x)
		var lat0_lc := float(seg.get("lat0", 0.0))
		var h5_lc := u * u * u * (10.0 + u * (-15.0 + 6.0 * u))
		var dh5_lc := (30.0 * u * u * (1.0 - u) * (1.0 - u)) / dur
		var y_lc := lerpf(float(seg["y0"]), float(seg["y1"]), h5_lc)
		var vy_lc := (float(seg["y1"]) - float(seg["y0"])) * dh5_lc
		var off_err_lc: Vector3 = seg.get("off_err0", Vector3.ZERO) * (1.0 - h5_lc)
		var off_vel_lc: Vector3 = -seg.get("off_err0", Vector3.ZERO) * dh5_lc
		var pos_lc := Vector3(sm_lc["pos"].x + rgt_lc.x * lat0_lc + off_err_lc.x, y_lc, sm_lc["pos"].z + rgt_lc.z * lat0_lc + off_err_lc.z)
		var sc_lc := _loop_scale_at_s(rt_lc, s_cur_lc, lat0_lc)
		var vel_lc := tan_lc * (vs_cur * sc_lc) + Vector3(off_vel_lc.x, vy_lc, off_vel_lc.z)
		var fwd_lc := vel_lc.normalized() if vel_lc.length_squared() > 1e-4 else tan_lc
		return {"pos": pos_lc, "fwd": fwd_lc, "vel": vel_lc, "bank": 0.0}
	elif kind == "vflare":
		var x := float(seg["x"])
		var cz := float(seg["cz"])
		var cy := float(seg["cy"])
		var R_v := float(seg["R_v"])
		var p0 := float(seg["p0"])
		var p1 := float(seg["p1"])
		var v0 := float(seg["v0"])
		var v1 := float(seg["v1"])
		var l_arc := absf(p1 - p0) * R_v
		var s_frac := u
		var spd := v0
		if absf(v1 - v0) > 0.01 and l_arc > 1e-4:
			var sm3 := u * u * (3.0 - 2.0 * u)
			spd = lerpf(v0, v1, sm3)
			var dist_u := (v0 * local_t + (v1 - v0) * dur * (u * u * u - 0.5 * u * u * u * u))
			s_frac = clampf(dist_u / l_arc, 0.0, 1.0)
		var theta := lerpf(p0, p1, s_frac)
		var pos: Vector3
		if p1 >= p0:
			pos = Vector3(x, cy - R_v * cos(theta), cz + R_v * sin(theta))
		else:
			pos = Vector3(x, cy + R_v * cos(theta), cz - R_v * sin(theta))
		var fwd := Vector3(0.0, sin(theta), cos(theta)).normalized()
		return {"pos": pos, "fwd": fwd, "vel": fwd * spd, "bank": 0.0}
	return {"pos": Vector3(0.0, TARGET_LOOP_Y_M, 3400.0), "fwd": Vector3.BACK, "vel": Vector3.BACK * TARGET_LOOP_SPEED_MPS, "bank": 0.0}


func _append_s_merge_xz(segs: Array, p_from: Vector3, dir_from: Vector3, lat_shift: float, v: float, R_min := 140.0) -> Vector3:
	var fwd := Vector3(dir_from.x, 0.0, dir_from.z).normalized()
	if fwd.length_squared() < 1e-4:
		fwd = Vector3.RIGHT
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var D := absf(lat_shift)
	if D < 0.2:
		return p_from
	var sgn := 1.0 if lat_shift >= 0.0 else -1.0
	var R := maxf(R_min, D * 0.52)
	var cos_a := clampf(1.0 - D / (2.0 * R), -0.95, 0.9999)
	var alpha := acos(cos_a)
	var heading := atan2(fwd.z, fwd.x)
	var c1 := p_from + right * (sgn * R)
	var a1_0 := atan2(p_from.z - c1.z, p_from.x - c1.x)
	var a1_1 := a1_0 + sgn * alpha
	if absf(a1_1 - a1_0) > 0.002:
		segs.append({"kind": "arc", "cx": c1.x, "cz": c1.z, "y": p_from.y, "R": R, "a0": a1_0, "a1": a1_1, "v": v})
	var p_mid := Vector3(c1.x + R * cos(a1_1), p_from.y, c1.z + R * sin(a1_1))
	var h_mid := heading + sgn * alpha
	var fwd_mid := Vector3(cos(h_mid), 0.0, sin(h_mid))
	var right_mid := Vector3(-fwd_mid.z, 0.0, fwd_mid.x)
	var c2 := p_mid - right_mid * (sgn * R)
	var a2_0 := atan2(p_mid.z - c2.z, p_mid.x - c2.x)
	var a2_1 := a2_0 - sgn * alpha
	if absf(a2_1 - a2_0) > 0.002:
		segs.append({"kind": "arc", "cx": c2.x, "cz": c2.z, "y": p_from.y, "R": R, "a0": a2_0, "a1": a2_1, "v": v})
	return Vector3(c2.x + R * cos(a2_1), p_from.y, c2.z + R * sin(a2_1))


func _build_target_transition_segs(start_m: Vector3) -> Array:
	var segs: Array = []
	var v_rise := 28.0
	var v := TARGET_LOOP_SPEED_MPS
	var R_turn := 135.0
	var R_oval := TARGET_LOOP_TURN_R_M
	var y_hi := TARGET_LOOP_Y_M
	var lc0 := _make_loop_climb_dur(start_m, y_hi, TARGET_RISE_DUR_S, v_rise, v_rise)
	segs.append(lc0)
	var s1 := float(lc0["s_end"])
	var lat0 := float(lc0["lat0"])
	var p1: Vector3 = lc0["end_pos"]
	var c1: Vector3 = lc0["end_cpos"]
	var fwd1: Vector3 = lc0["end_fwd"]
	var v1_w := float(lc0["end_v"])
	_target_entry_high_t = 0.0
	var z_n := 4235.0

	if c1.z < 3240.0 and c1.x <= 460.0:
		# South promenade (z=3105) or SW U-turn
		if fwd1.x < 0.94 or c1.x < -580.0:
			var lc_sw := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(-565.0, 64.0, 3105.0), v1_w, 34.5)
			if not lc_sw.is_empty():
				segs.append(lc_sw)
				p1 = lc_sw["end_pos"]
				v1_w = float(lc_sw["end_v"])
		if p1.x <= -255.0:
			var p_s2 := p1
			var v_s2 := v1_w
			if p1.x < -255.5:
				var p_tgt := Vector3(-255.0, y_hi, p1.z)
				var v_mid := 42.0 if p1.x < -420.0 else 34.0
				segs.append({"kind": "line", "p0": p1, "p1": p_tgt, "v0": v_s2, "v1": v_mid})
				p_s2 = p_tgt
				v_s2 = v_mid
			var p_m2 := _append_s_merge_xz(segs, p_s2, Vector3.RIGHT, 3220.0 - p_s2.z, 34.0, R_turn)
			if absf(v_s2 - 34.0) > 0.1 and segs.size() > 1:
				segs[segs.size() - 2]["v0"] = v_s2
				segs[segs.size() - 2]["v1"] = 34.0
			if p_m2.x < -0.2:
				segs.append({"kind": "line", "p0": p_m2, "p1": Vector3(0.0, y_hi, 3220.0), "v0": 34.0, "v1": v})
			elif p_m2.x > 0.2:
				var arc_m := clampf(p_m2.x, 0.0, 120.0) / R_oval
				segs.append({"kind": "line", "p0": p_m2, "p1": Vector3(0.0, y_hi, 3220.0), "v0": 34.0, "v1": v}) if p_m2.x <= 20.0 else segs.append({"kind": "arc", "cx": p_m2.x, "cz": 3220.0 + R_turn, "y": y_hi, "R": R_turn, "a0": -PI * 0.5, "a1": -PI * 0.5 + minf(arc_m, 0.1), "v": v})
			_target_entry_high_t = float(_target_high_segs[3]["t0"]) + 0.5 * float(_target_high_segs[3]["dur"])
		elif p1.x <= -160.0:
			# Gap between -310 and 0: 90L R=135 -> +Z -> S-merge onto (115, ~3480)
			segs.append({"kind": "arc", "cx": p1.x, "cz": p1.z + R_turn, "y": y_hi, "R": R_turn, "a0": -PI * 0.5, "a1": 0.0, "v0": v1_w, "v1": v})
			var p_e_mid := Vector3(p1.x + R_turn, y_hi, p1.z + R_turn)
			var p_e_out := _append_s_merge_xz(segs, p_e_mid, Vector3.BACK, p_e_mid.x - R_oval, v, R_turn)
			_target_entry_high_t = float(_target_high_segs[0]["t0"]) + clampf((p_e_out.z - 3335.0) / v, 0.0, float(_target_high_segs[0]["dur"]))
		elif p1.x <= 65.0:
			# Gap between 0 and +300: straight to >= +45, 90L R=135 -> +Z -> S-merge onto (115, ~3440)
			var p_s3 := Vector3(45.0, y_hi, p1.z)
			var v_s3 := v1_w
			if p1.x < 44.5:
				segs.append({"kind": "line", "p0": p1, "p1": p_s3, "v0": v1_w, "v1": v})
				v_s3 = v
			else:
				p_s3 = p1
			segs.append({"kind": "arc", "cx": p_s3.x, "cz": p_s3.z + R_turn, "y": y_hi, "R": R_turn, "a0": -PI * 0.5, "a1": 0.0, "v0": v_s3, "v1": v})
			var p_e3 := Vector3(p_s3.x + R_turn, y_hi, p_s3.z + R_turn)
			var p_e3b := _append_s_merge_xz(segs, p_e3, Vector3.BACK, p_e3.x - R_oval, v, R_turn)
			if p_e3b.z < 3335.0 - 0.2:
				segs.append({"kind": "line", "p0": p_e3b, "p1": Vector3(R_oval, y_hi, 3335.0), "v0": v, "v1": v})
				_target_entry_high_t = 0.0
			else:
				_target_entry_high_t = float(_target_high_segs[0]["t0"]) + clampf((p_e3b.z - 3335.0) / v, 0.0, float(_target_high_segs[0]["dur"]))
		else:
			var v_fast := 34.5
			var R_tight := 120.0
			var x_s4 := maxf(p1.x, 385.0)
			var v_a4 := v1_w
			if p1.x < x_s4 - 0.5:
				segs.append({"kind": "line", "p0": p1, "p1": Vector3(x_s4, y_hi, p1.z), "v0": v1_w, "v1": v_fast})
				v_a4 = v_fast
			var phi := deg_to_rad(165.0)
			var a1_end := -PI * 0.5 + phi
			segs.append({"kind": "arc", "cx": x_s4, "cz": p1.z + R_tight, "y": y_hi, "R": R_tight, "a0": -PI * 0.5, "a1": a1_end, "v0": v_a4, "v1": v_fast})
			var p_mid4 := Vector3(x_s4 + R_tight * cos(a1_end), y_hi, p1.z + R_tight + R_tight * sin(a1_end))
			var dir_diag := Vector3(-sin(a1_end), 0.0, cos(a1_end)).normalized()
			var x_turn2 := R_oval + R_tight * (1.0 - cos(a1_end))
			var L_diag := maxf((p_mid4.x - x_turn2) / maxf(-dir_diag.x, 0.2), 2.0)
			var p_t2 := p_mid4 + dir_diag * L_diag
			segs.append({"kind": "line", "p0": p_mid4, "p1": p_t2, "v0": v_fast, "v1": v_fast})
			var cx2 := R_oval + R_tight
			var cz2 := p_t2.z + R_tight * sin(a1_end)
			segs.append({"kind": "arc", "cx": cx2, "cz": cz2, "y": y_hi, "R": R_tight, "a0": a1_end - PI, "a1": -PI, "v0": v_fast, "v1": v})
			var z_fin := cz2
			if z_fin < 3335.0 - 0.2:
				segs.append({"kind": "line", "p0": Vector3(R_oval, y_hi, z_fin), "p1": Vector3(R_oval, y_hi, 3335.0), "v0": v, "v1": v})
				_target_entry_high_t = 0.0
			else:
				_target_entry_high_t = float(_target_high_segs[0]["t0"]) + clampf((z_fin - 3335.0) / v, 0.0, float(_target_high_segs[0]["dur"]))
	elif c1.x >= 200.0 and (c1.z >= 3240.0 or c1.x > 460.0) and c1.z <= 4100.0:
		# SE U-turn (incl. c1.x > 460) or East straight heading +Z
		var cur_p := p1
		var v_e := v1_w
		if fwd1.z < 0.94 or c1.z < 3415.0:
			var lc_e := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(400.0, 64.0, 3415.0), v1_w, 34.5)
			if not lc_e.is_empty():
				segs.append(lc_e)
				cur_p = lc_e["end_pos"]
				v_e = float(lc_e["end_v"])
		if cur_p.z <= 3880.0:
			var p_e2 := _append_s_merge_xz(segs, cur_p, Vector3.BACK, cur_p.x - R_oval, v_e, R_turn)
			if absf(v_e - v) > 0.1:
				if p_e2.z <= z_n - 80.0:
					var z_dec_e := minf(z_n, p_e2.z + 100.0)
					segs.append({"kind": "line", "p0": p_e2, "p1": Vector3(R_oval, y_hi, z_dec_e), "v0": v_e, "v1": v})
					p_e2.z = z_dec_e
				else:
					segs[segs.size() - 1]["v1"] = v
			if p_e2.z <= z_n:
				_target_entry_high_t = float(_target_high_segs[0]["t0"]) + maxf(p_e2.z - 3335.0, 0.0) / v
			else:
				segs.append({"kind": "arc", "cx": 0.0, "cz": p_e2.z, "y": y_hi, "R": R_oval, "a0": 0.0, "a1": PI, "v": v})
				if p_e2.z > z_n + 0.2:
					segs.append({"kind": "line", "p0": Vector3(-R_oval, y_hi, p_e2.z), "p1": Vector3(-R_oval, y_hi, z_n), "v0": v, "v1": v})
				_target_entry_high_t = float(_target_high_segs[2]["t0"])
		else:
			var R_u := 135.0
			var v_top := 34.0
			segs.append({"kind": "arc", "cx": cur_p.x - R_u, "cz": cur_p.z, "y": y_hi, "R": R_u, "a0": 0.0, "a1": PI * 0.5, "v0": v_e, "v1": v_top})
			var p_n1 := Vector3(cur_p.x - R_u, y_hi, cur_p.z + R_u)
			var p_n2 := Vector3(-R_oval + R_u, y_hi, p_n1.z)
			segs.append({"kind": "line", "p0": p_n1, "p1": p_n2, "v0": v_top, "v1": v_top})
			segs.append({"kind": "arc", "cx": p_n2.x, "cz": p_n2.z - R_u, "y": y_hi, "R": R_u, "a0": PI * 0.5, "a1": PI, "v0": v_top, "v1": v})
			var z_w_e := p_n2.z - R_u
			if z_w_e > z_n + 0.2:
				segs.append({"kind": "line", "p0": Vector3(-R_oval, y_hi, z_w_e), "p1": Vector3(-R_oval, y_hi, z_n), "v0": v, "v1": v})
				z_w_e = z_n
			_target_entry_high_t = float(_target_high_segs[2]["t0"]) + clampf((z_n - z_w_e) / v, 0.0, float(_target_high_segs[2]["dur"]))
	elif c1.z > 4100.0 or (c1.x >= -220.0 and c1.z >= 3800.0):
		# NE arch, North straight, or NW arch
		if c1.x >= -220.0:
			var cur_n := p1
			var v_n := v1_w
			if c1.x > 130.0 or c1.z < 4300.0:
				var lc_n := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(130.0, 64.0, 4310.0), v1_w, 34.0)
				if not lc_n.is_empty():
					segs.append(lc_n)
					cur_n = lc_n["end_pos"]
					v_n = float(lc_n["end_v"])
			var x_t_n := -R_oval + R_turn  # +20.0 m -> turns cleanly onto x = -115
			if cur_n.x >= x_t_n - 0.2:
				if cur_n.x > x_t_n + 0.5:
					segs.append({"kind": "line", "p0": cur_n, "p1": Vector3(x_t_n, y_hi, cur_n.z), "v0": v_n, "v1": 34.0})
					cur_n = Vector3(x_t_n, y_hi, cur_n.z)
					v_n = 34.0
				segs.append({"kind": "arc", "cx": cur_n.x, "cz": cur_n.z - R_turn, "y": y_hi, "R": R_turn, "a0": PI * 0.5, "a1": PI, "v0": v_n, "v1": v})
				var p_wn := Vector3(cur_n.x - R_turn, y_hi, cur_n.z - R_turn)
				if absf(p_wn.x + R_oval) > 0.2:
					p_wn = _append_s_merge_xz(segs, p_wn, Vector3.FORWARD, -R_oval - p_wn.x, v, R_turn)
				if p_wn.z > z_n + 0.5:
					segs.append({"kind": "line", "p0": p_wn, "p1": Vector3(-R_oval, y_hi, z_n), "v0": v, "v1": v})
					p_wn.z = z_n
				_target_entry_high_t = float(_target_high_segs[2]["t0"]) + clampf((z_n - p_wn.z) / v, 0.0, float(_target_high_segs[2]["dur"]))
			else:
				# West of +20 (k=05): 90L R=135 -> -Z -> S-merge right onto (-115, z <= 4235)
				segs.append({"kind": "arc", "cx": cur_n.x, "cz": cur_n.z - R_turn, "y": y_hi, "R": R_turn, "a0": PI * 0.5, "a1": PI, "v0": v_n, "v1": 34.0})
				var p_wn2 := Vector3(cur_n.x - R_turn, y_hi, cur_n.z - R_turn)
				var p_wn2b := _append_s_merge_xz(segs, p_wn2, Vector3.FORWARD, -R_oval - p_wn2.x, 34.0, R_turn)
				segs[segs.size() - 1]["v1"] = v
				if p_wn2b.z > z_n + 0.5:
					segs.append({"kind": "line", "p0": p_wn2b, "p1": Vector3(-R_oval, y_hi, z_n), "v0": v, "v1": v})
					p_wn2b.z = z_n
				_target_entry_high_t = float(_target_high_segs[2]["t0"]) + clampf((z_n - p_wn2b.z) / v, 0.0, float(_target_high_segs[2]["dur"]))
		else:
			var lc_w := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(-400.0, 64.0, 4120.0), v1_w, 34.0)
			var cur_w2 := p1
			var v_w2 := v1_w
			if not lc_w.is_empty():
				segs.append(lc_w)
				cur_w2 = lc_w["end_pos"]
				v_w2 = float(lc_w["end_v"])
			var p_w2 := _append_s_merge_xz(segs, cur_w2, Vector3.FORWARD, -R_oval - cur_w2.x, 34.0, R_turn)
			segs[segs.size() - 2]["v0"] = v_w2
			segs[segs.size() - 1]["v1"] = v
			var z_w2 := clampf(p_w2.z, 3335.0, z_n)
			_target_entry_high_t = float(_target_high_segs[2]["t0"]) + (z_n - z_w2) / v
	else:
		# West straight or SW upper corner
		if c1.z >= 3690.0 and fwd1.z < -0.5:
			var p_w3 := _append_s_merge_xz(segs, p1, Vector3.FORWARD, -R_oval - p1.x, 34.0, R_turn)
			if segs.size() >= 3:
				segs[1]["v0"] = v1_w
				segs[segs.size() - 1]["v1"] = v
			var z_w3 := clampf(p_w3.z, 3335.0, z_n)
			_target_entry_high_t = float(_target_high_segs[2]["t0"]) + (z_n - z_w3) / v
		elif c1.z >= 3370.0:
			var cur_w4 := p1
			var v_w4 := v1_w
			if fwd1.z > -0.94:
				var lc_w4 := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(-400.0, 64.0, 3420.0), v1_w, 34.0)
				if not lc_w4.is_empty():
					segs.append(lc_w4)
					cur_w4 = lc_w4["end_pos"]
					v_w4 = float(lc_w4["end_v"])
			if cur_w4.z > 3360.5:
				segs.append({"kind": "line", "p0": cur_w4, "p1": Vector3(cur_w4.x, y_hi, 3360.0), "v0": v_w4, "v1": 34.0})
				cur_w4 = Vector3(cur_w4.x, y_hi, 3360.0)
				v_w4 = 34.0
			var R_sw := 140.0
			segs.append({"kind": "arc", "cx": cur_w4.x + R_sw, "cz": cur_w4.z, "y": y_hi, "R": R_sw, "a0": PI, "a1": 1.5 * PI, "v0": v_w4, "v1": 34.0})
			var p_s_end := Vector3(cur_w4.x + R_sw, y_hi, cur_w4.z - R_sw)
			if p_s_end.x < -0.2:
				segs.append({"kind": "line", "p0": p_s_end, "p1": Vector3(0.0, y_hi, 3220.0), "v0": 34.0, "v1": v})
			_target_entry_high_t = float(_target_high_segs[3]["t0"]) + 0.5 * float(_target_high_segs[3]["dur"])
		else:
			# SW upper corner (k=09, k=10): follow LOOP_POINTS to (-565, 3105) if near hairpin, or direct left turn at c1.z >= 3250
			var p_sw2 := p1
			var v_sw2 := v1_w
			if c1.z >= 3250.0 and fwd1.x < -0.2:
				var R_c := 120.0
				var left_dir := Vector3(-fwd1.z, 0.0, fwd1.x).normalized()
				var c_sw := p1 + left_dir * R_c
				var a_sw0 := atan2(p1.z - c_sw.z, p1.x - c_sw.x)
				var a_sw1 := 1.5 * PI
				while a_sw1 < a_sw0:
					a_sw1 += 2.0 * PI
				segs.append({"kind": "arc", "cx": c_sw.x, "cz": c_sw.z, "y": y_hi, "R": R_c, "a0": a_sw0, "a1": a_sw1, "v0": v_sw2, "v1": 34.0})
				p_sw2 = Vector3(c_sw.x, y_hi, c_sw.z - R_c)
				v_sw2 = 34.0
			else:
				var lc_sw2 := _make_loop_climb_to_s(s1, lat0, y_hi, Vector3(-565.0, 64.0, 3105.0), v1_w, 34.5)
				if not lc_sw2.is_empty():
					segs.append(lc_sw2)
					p_sw2 = lc_sw2["end_pos"]
					v_sw2 = float(lc_sw2["end_v"])
			if p_sw2.x < -265.0:
				var p_m_go := Vector3(-255.0, y_hi, p_sw2.z)
				segs.append({"kind": "line", "p0": p_sw2, "p1": p_m_go, "v0": v_sw2, "v1": 34.5})
				p_sw2 = p_m_go
				v_sw2 = 34.5
			var p_m_sw := _append_s_merge_xz(segs, p_sw2, Vector3.RIGHT, 3220.0 - p_sw2.z, 34.5, 130.0)
			if segs.size() >= 2:
				segs[segs.size() - 2]["v0"] = v_sw2
			if p_m_sw.x < -0.2:
				segs.append({"kind": "line", "p0": p_m_sw, "p1": Vector3(0.0, y_hi, 3220.0), "v0": 34.5, "v1": v})
			_target_entry_high_t = float(_target_high_segs[3]["t0"]) + 0.5 * float(_target_high_segs[3]["dur"])
	return segs


func _build_target_ascent_segs(start_m: Vector3, landing_m: Vector3) -> Array:
	var segs: Array = []
	var y_hi := TARGET_LOOP_Y_M
	var R_oval := TARGET_LOOP_TURN_R_M
	var R_turn := 135.0
	var v_start := TARGET_LOOP_SPEED_MPS
	var cur := start_m
	if cur.y < y_hi - 2.0:
		var lc_a := _make_loop_climb_dur(cur, y_hi, TARGET_RISE_DUR_S, 28.0, v_start)
		segs.append(lc_a)
		cur = lc_a["end_pos"]
		v_start = float(lc_a["end_v"])

	var z_flare0 := 3685.0
	var z_uturn := 3450.0
	var z_n := 4235.0
	var align_segs: Array = []
	if absf(cur.x) <= 20.0 and cur.z <= z_flare0 + 5.0:
		if cur.z < z_flare0 - 0.5:
			align_segs.append({"kind": "line", "p0": Vector3(cur.x, y_hi, cur.z), "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
	elif cur.z < 3335.0 - 0.5:
		if cur.z < 3180.0:
			var x_t := clampf(cur.x, -140.0, 140.0)
			if cur.x < x_t - 0.5:
				align_segs.append({"kind": "line", "p0": cur, "p1": Vector3(x_t, y_hi, cur.z), "v0": v_start, "v1": v_start})
				cur = Vector3(x_t, y_hi, cur.z)
			align_segs.append({"kind": "arc", "cx": x_t, "cz": cur.z + R_turn, "y": y_hi, "R": R_turn, "a0": -PI * 0.5, "a1": 0.0, "v": v_start})
			var p_n := Vector3(x_t + R_turn, y_hi, cur.z + R_turn)
			var p_z := _append_s_merge_xz(align_segs, p_n, Vector3.BACK, p_n.x, v_start, R_turn)
			z_flare0 = maxf(z_flare0, p_z.z)
			if p_z.z < z_flare0 - 0.5:
				align_segs.append({"kind": "line", "p0": p_z, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
		else:
			var a_s := fposmod(atan2(cur.z - 3335.0, cur.x), 2.0 * PI)
			a_s = clampf(a_s, PI, 2.0 * PI)
			var p_arc_s := Vector3(R_oval * cos(a_s), y_hi, 3335.0 + R_oval * sin(a_s))
			if cur.distance_to(p_arc_s) > 0.2:
				align_segs.append({"kind": "line", "p0": cur, "p1": p_arc_s, "v0": v_start, "v1": v_start})
			var p_e := p_arc_s
			if a_s < 2.0 * PI - 0.002:
				align_segs.append({"kind": "arc", "cx": 0.0, "cz": 3335.0, "y": y_hi, "R": R_oval, "a0": a_s, "a1": 2.0 * PI, "v": v_start})
				p_e = Vector3(R_oval, y_hi, 3335.0)
			var p_z2 := _append_s_merge_xz(align_segs, p_e, Vector3.BACK, p_e.x, v_start, R_turn)
			z_flare0 = maxf(z_flare0, p_z2.z)
			if p_z2.z < z_flare0 - 0.5:
				align_segs.append({"kind": "line", "p0": p_z2, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
	elif cur.x >= 0.0 and cur.z <= z_n + 0.5:
		var p_east := Vector3(R_oval, y_hi, clampf(cur.z, 3335.0, z_n))
		if cur.distance_to(p_east) > 0.2:
			align_segs.append({"kind": "line", "p0": cur, "p1": p_east, "v0": v_start, "v1": v_start})
		if p_east.z <= 3400.0:
			var p_z3 := _append_s_merge_xz(align_segs, p_east, Vector3.BACK, p_east.x, v_start, R_turn)
			z_flare0 = maxf(z_flare0, p_z3.z)
			if p_z3.z < z_flare0 - 0.5:
				align_segs.append({"kind": "line", "p0": p_z3, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
		else:
			var z_u := p_east.z
			align_segs.append({"kind": "arc", "cx": 0.0, "cz": z_u, "y": y_hi, "R": R_oval, "a0": 0.0, "a1": PI, "v": v_start, "cap_v": 34.5})
			var z_ut := minf(z_u, z_uturn)
			if z_u > z_ut + 0.5:
				align_segs.append({"kind": "line", "p0": Vector3(-R_oval, y_hi, z_u), "p1": Vector3(-R_oval, y_hi, z_ut), "v0": v_start, "v1": v_start, "fast_line": true})
			align_segs.append({"kind": "arc", "cx": 0.0, "cz": z_ut, "y": y_hi, "R": R_oval, "a0": PI, "a1": 2.0 * PI, "v": v_start, "cap_v": 34.5})
			var p_s_out := _append_s_merge_xz(align_segs, Vector3(R_oval, y_hi, z_ut), Vector3.BACK, R_oval, v_start, R_turn)
			z_flare0 = maxf(z_flare0, p_s_out.z)
			if p_s_out.z < z_flare0 - 0.5:
				align_segs.append({"kind": "line", "p0": p_s_out, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
	elif cur.z > z_n:
		var a_n := clampf(atan2(cur.z - z_n, cur.x), 0.0, PI)
		var p_arc_n := Vector3(R_oval * cos(a_n), y_hi, z_n + R_oval * sin(a_n))
		if cur.distance_to(p_arc_n) > 0.2:
			align_segs.append({"kind": "line", "p0": cur, "p1": p_arc_n, "v0": v_start, "v1": v_start})
		var p_west_n := p_arc_n
		if a_n < PI - 0.002:
			align_segs.append({"kind": "arc", "cx": 0.0, "cz": z_n, "y": y_hi, "R": R_oval, "a0": a_n, "a1": PI, "v": v_start, "cap_v": 34.5})
			p_west_n = Vector3(-R_oval, y_hi, z_n)
		align_segs.append({"kind": "line", "p0": p_west_n, "p1": Vector3(-R_oval, y_hi, z_uturn), "v0": v_start, "v1": v_start, "fast_line": true})
		align_segs.append({"kind": "arc", "cx": 0.0, "cz": z_uturn, "y": y_hi, "R": R_oval, "a0": PI, "a1": 2.0 * PI, "v": v_start, "cap_v": 34.5})
		var p_s_out2 := _append_s_merge_xz(align_segs, Vector3(R_oval, y_hi, z_uturn), Vector3.BACK, R_oval, v_start, R_turn)
		z_flare0 = maxf(z_flare0, p_s_out2.z)
		if p_s_out2.z < z_flare0 - 0.5:
			align_segs.append({"kind": "line", "p0": p_s_out2, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})
	else:
		var p_west := Vector3(-R_oval, y_hi, clampf(cur.z, 3335.0, z_n))
		if cur.distance_to(p_west) > 0.2:
			align_segs.append({"kind": "line", "p0": cur, "p1": p_west, "v0": v_start, "v1": v_start})
		var z_ut2 := minf(p_west.z, z_uturn)
		if p_west.z > z_ut2 + 0.5:
			align_segs.append({"kind": "line", "p0": p_west, "p1": Vector3(-R_oval, y_hi, z_ut2), "v0": v_start, "v1": v_start, "fast_line": true})
		align_segs.append({"kind": "arc", "cx": 0.0, "cz": z_ut2, "y": y_hi, "R": R_oval, "a0": PI, "a1": 2.0 * PI, "v": v_start, "cap_v": 34.5})
		var p_s_out3 := _append_s_merge_xz(align_segs, Vector3(R_oval, y_hi, z_ut2), Vector3.BACK, R_oval, v_start, R_turn)
		z_flare0 = maxf(z_flare0, p_s_out3.z)
		if p_s_out3.z < z_flare0 - 0.5:
			align_segs.append({"kind": "line", "p0": p_s_out3, "p1": Vector3(0.0, y_hi, z_flare0), "v0": v_start, "v1": v_start})

	z_flare0 = minf(z_flare0, 3685.0)
	var z_lip := 5310.0
	var y_lip := landing_m.y
	var R1 := 230.0
	var R2 := 230.0
	var lo := 0.15
	var hi := 0.348
	for _it in 40:
		var mid := 0.5 * (lo + hi)
		var z1_t := z_flare0 + R1 * sin(mid)
		var y1_t := y_hi + R1 * (1.0 - cos(mid))
		var z2_t := z_lip - R2 * sin(mid)
		var y2_t := y_lip - R2 * (1.0 - cos(mid))
		var sl := atan2(y2_t - y1_t, maxf(z2_t - z1_t, 1.0))
		if sl > mid:
			lo = mid
		else:
			hi = mid
	var th := 0.5 * (lo + hi)
	var z1 := z_flare0 + R1 * sin(th)
	var y1 := y_hi + R1 * (1.0 - cos(th))
	var z2 := z_lip - R2 * sin(th)
	var y2 := y_lip - R2 * (1.0 - cos(th))

	var est_len := 0.0
	for s_r in align_segs:
		var s: Dictionary = s_r
		if s["kind"] == "line":
			est_len += (s["p0"] as Vector3).distance_to(s["p1"] as Vector3)
		elif s["kind"] == "arc":
			est_len += absf(float(s["a1"]) - float(s["a0"])) * float(s["R"])
	var decel_len := Vector3(0.0, y_lip, z_lip).distance_to(landing_m)
	var ramp_main_len := R1 * th + Vector3(0.0, y1, z1).distance_to(Vector3(0.0, y2, z2)) + R2 * th
	var rise_used := float(segs.size()) * TARGET_RISE_DUR_S
	var v_climb := 30.0
	var time_at_30 := rise_used + (est_len + ramp_main_len) / 30.0 + decel_len / 15.0
	if time_at_30 > 83.0:
		var v_need := (est_len + ramp_main_len + decel_len * 2.0) / maxf(78.0 - rise_used, 20.0)
		v_climb = clampf(v_need, 30.0, 42.5)
		var v_arc_fast := clampf(v_need, 30.0, 34.5)
		var v_str_fast := clampf(v_need * 1.25, 34.5, 54.0)
		var rebuilt: Array = []
		var cur_v := v_start
		for s_raw in align_segs:
			var s: Dictionary = s_raw
			if s["kind"] == "line":
				var p0_l: Vector3 = s["p0"]
				var p1_l: Vector3 = s["p1"]
				var s_len := p0_l.distance_to(p1_l)
				if bool(s.get("fast_line", false)) and s_len >= 420.0:
					var f_a := 180.0 / s_len
					var f_b := 1.0 - f_a
					var pa := p0_l.lerp(p1_l, f_a)
					var pb := p0_l.lerp(p1_l, f_b)
					rebuilt.append({"kind": "line", "p0": p0_l, "p1": pa, "v0": cur_v, "v1": v_str_fast})
					rebuilt.append({"kind": "line", "p0": pa, "p1": pb, "v0": v_str_fast, "v1": v_str_fast})
					rebuilt.append({"kind": "line", "p0": pb, "p1": p1_l, "v0": v_str_fast, "v1": v_arc_fast})
					cur_v = v_arc_fast
				else:
					var v_next := v_climb if not bool(s.get("fast_line", false)) else v_arc_fast
					if s_len < 120.0:
						v_next = cur_v
					rebuilt.append({"kind": "line", "p0": p0_l, "p1": p1_l, "v0": cur_v, "v1": v_next})
					cur_v = v_next
			else:
				var arc_len := absf(float(s["a1"]) - float(s["a0"])) * float(s["R"])
				var v_cap := minf(float(s.get("cap_v", 36.5)), v_climb)
				var v_end_a := v_cap if arc_len >= 180.0 else minf(cur_v, v_cap)
				var sc: Dictionary = s.duplicate()
				sc["v0"] = cur_v
				sc["v1"] = v_end_a
				rebuilt.append(sc)
				cur_v = v_end_a
		align_segs = rebuilt

	var v_flare_start := v_climb
	if not align_segs.is_empty():
		var last_a: Dictionary = align_segs[align_segs.size() - 1]
		v_flare_start = float(last_a.get("v1", last_a.get("v", v_climb)))

	segs.append_array(align_segs)
	segs.append({"kind": "vflare", "x": 0.0, "cz": z_flare0, "cy": y_hi + R1, "R_v": R1, "p0": 0.0, "p1": th, "v0": v_flare_start, "v1": v_climb})
	segs.append({"kind": "line", "p0": Vector3(0.0, y1, z1), "p1": Vector3(0.0, y2, z2), "v0": v_climb, "v1": v_climb})
	segs.append({"kind": "vflare", "x": 0.0, "cz": z_lip, "cy": y_lip - R2, "R_v": R2, "p0": th, "p1": 0.0, "v0": v_climb, "v1": v_climb})
	segs.append({"kind": "line", "p0": Vector3(0.0, y_lip, z_lip), "p1": landing_m, "v0": v_climb, "v1": 0.0})
	return segs


func _update_target_high(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_nav_goals.is_empty():
		_target_high_wp_idx = clampi(_target_high_wp_idx, 0, TARGET_POINTS.size() - 1)
		var pos_h0: Vector3 = _target_car.curr_transform.origin / U
		var first_tp: Vector3 = TARGET_POINTS[_target_high_wp_idx]
		if pos_h0.distance_to(first_tp) > 230.0:
			_target_nav_goals = [(pos_h0 + first_tp) * 0.5, first_tp]
		else:
			_target_nav_goals = [first_tp]
		_target_nav_goal_idx = 0
		_target_nav_wps.clear()
		_target_nav_idx = 1
	var cur_goal: Vector3 = _target_nav_goals[_target_nav_goals.size() - 1]
	var next_idx := (_target_high_wp_idx + 1) % TARGET_POINTS.size()
	var pos_cur_m: Vector3 = _target_car.curr_transform.origin / U
	var leg_dir: Vector3 = cur_goal - pos_cur_m
	leg_dir.y = 0.0
	var fin_fwd: Vector3 = leg_dir.normalized() if leg_dir.length_squared() > 1.0 else (TARGET_POINTS[next_idx] - cur_goal).normalized()
	var reached := _step_target_nav(dt, TARGET_LOOP_SPEED_MPS, 14.0, fin_fwd, false, true, 160.0)
	var pos_m: Vector3 = _target_car.curr_transform.origin / U
	if reached or pos_m.distance_to(cur_goal) <= 28.0:
		_target_high_wp_idx = next_idx
		var next_tp: Vector3 = TARGET_POINTS[_target_high_wp_idx]
		if pos_m.distance_to(next_tp) > 230.0:
			_target_nav_goals = [(pos_m + next_tp) * 0.5, next_tp]
		else:
			_target_nav_goals = [next_tp]
		_target_nav_goal_idx = 0
		_target_nav_wps.clear()
		_target_nav_idx = 1
		_target_nav_stall_ref = INF
		_target_nav_stall_t = 0.0
	_target_s = _routes["target"].closest_s(pos_m)
	_record_target_accel_telemetry(dt, Vector3(_target_car.get_meta("pilot_vel_m", Vector3.ZERO)))


func _update_target_transition(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	_target_transition_t += dt
	var leg_goal: Vector3 = _target_nav_goals[_target_nav_goals.size() - 1] if not _target_nav_goals.is_empty() else TARGET_POINTS[0]
	var pos0: Vector3 = _target_car.curr_transform.origin / U
	var fin_dir := leg_goal - pos0
	fin_dir.y = 0.0
	var fin_fwd := fin_dir.normalized() if fin_dir.length_squared() > 1.0 else Vector3.BACK
	var arrived_high := _step_target_nav(dt, 36.0, 16.0, fin_fwd, false, true, 180.0)
	var pos_m: Vector3 = _target_car.curr_transform.origin / U
	_target_s = _routes["target"].closest_s(pos_m)
	_record_target_accel_telemetry(dt, Vector3(_target_car.get_meta("pilot_vel_m", Vector3.ZERO)))
	if arrived_high or pos_m.distance_to(leg_goal) <= 24.0:
		_clear_target_nav()
		_target_state = "high"
		_target_route_kind = "high"
		_target_high_wp_idx = (_target_high_wp_idx + 1) % TARGET_POINTS.size()
		_target_nav_goals = [TARGET_POINTS[_target_high_wp_idx]]
		_target_nav_goal_idx = 0
		print("[traffic] target entered upper-city skyscraper loop (idx=%d pos=%s)" % [_target_high_wp_idx, str(pos_m)])


func _update_target_ascent(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	_target_ascent_t += dt
	var land_m := _target_landing.origin / U
	var overhead_entry_m := Vector3(land_m.x, land_m.y + 30.0, land_m.z - 26.0)
	var finished_a := _step_target_nav(dt, 132.0, 66.0, Vector3.RIGHT, false, false, 260.0)
	var pos_m: Vector3 = _target_car.curr_transform.origin / U
	# Hard vertical safety floor above central tower footprint (zero underside clipping).
	if absf(pos_m.x) <= 56.0 and pos_m.z >= 5392.0 and pos_m.z <= 5508.0 and pos_m.y < land_m.y + 14.0:
		pos_m.y = land_m.y + 14.0
		var clamped_xf := Transform3D(_target_car.curr_transform.basis, pos_m * U)
		_target_frame_curr = clamped_xf
		_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
	var d_rem := pos_m.distance_to(overhead_entry_m)
	var prog := 0.85 if finished_a else clampf((1.0 - d_rem / maxf(_target_ascent_total_m, 10.0)) * 0.85, 0.0, 0.85)
	_target_ascent_progress = maxf(_target_ascent_progress, prog)
	_record_target_accel_telemetry(dt, Vector3(_target_car.get_meta("pilot_vel_m", Vector3.ZERO)))
	if (finished_a or d_rem <= 22.0) and pos_m.y >= land_m.y + 18.0:
		_clear_target_nav()
		_target_state = "landing_descent"
		_target_descent_t = 0.0
		_target_descent_start_m = Vector3(pos_m.x, maxf(pos_m.y, land_m.y + 20.0), pos_m.z)
		var cur_f := Vector3(-_target_car.curr_transform.basis.z.x, 0.0, -_target_car.curr_transform.basis.z.z)
		_target_descent_start_fwd = cur_f.normalized() if cur_f.length_squared() > 1e-4 else Vector3.BACK
		_target_car.set_engine(0.75)
		print("[traffic] target reached tower overhead, beginning 5s spiral descent from %s" % str(_target_descent_start_m))


func _eval_landing_descent_m(u: float) -> Vector3:
	var cu := clampf(u, 0.0, 1.0)
	var land_m := _target_landing.origin / U
	var off0 := Vector2(_target_descent_start_m.x - land_m.x, _target_descent_start_m.z - land_m.z)
	var raw_r := off0.length()
	var r0 := maxf(raw_r, 20.0)
	var a0 := atan2(off0.y, off0.x) if raw_r > 1.0 else -PI * 0.5
	var h0 := maxf(_target_descent_start_m.y - land_m.y, 18.0)
	var ang := a0 + TAU * (1.0 - pow(1.0 - cu, 1.45))
	var r := r0 * pow(1.0 - smoothstep(0.0, 0.90, cu), 1.35)
	var y := land_m.y + h0 * (1.0 - smoothstep(0.0, 1.0, cu))
	var spiral := Vector3(land_m.x + cos(ang) * r, y, land_m.z + sin(ang) * r)
	if raw_r < 19.9:
		return _target_descent_start_m.lerp(spiral, smoothstep(0.0, 0.12, cu))
	return spiral


func _update_target_landing_descent(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	var prev_pos_m := _target_frame_prev.origin / U
	_target_descent_t += dt
	var u := clampf(_target_descent_t / TARGET_DESCENT_DUR_S, 0.0, 1.0)
	var land_fwd := Vector3(-_target_landing.basis.z.x, 0.0, -_target_landing.basis.z.z).normalized()
	if land_fwd.length_squared() < 1e-4:
		land_fwd = Vector3.BACK
	if u < 1.0:
		var pos_m := _eval_landing_descent_m(u)
		var pos_next_m := _eval_landing_descent_m(minf(u + 0.006, 1.0))
		var tang := Vector3(pos_next_m.x - pos_m.x, 0.0, pos_next_m.z - pos_m.z)
		var dir := tang.normalized() if tang.length_squared() > 1e-6 else land_fwd
		dir = _target_descent_start_fwd.slerp(dir, smoothstep(0.0, 0.14, u))
		dir = dir.slerp(land_fwd, smoothstep(0.72, 0.98, u)).normalized()
		var pose := Transform3D(Basis.looking_at(dir, Vector3.UP), pos_m * U)
		_target_frame_curr = pose
		_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
		var vel_m := (pos_m - prev_pos_m) / maxf(dt, 1e-4)
		_target_car.set_meta("pilot_vel_m", vel_m)
		_target_ascent_progress = lerpf(0.85, 0.995, u)
		_target_car.set_headlight_beam_strength(1.0 - smoothstep(0.35, 0.90, u))
		_target_car.set_engine(lerpf(0.75, 0.35, u))
		_record_target_accel_telemetry(dt, vel_m)
		return
	_target_ascent_progress = 1.0
	_target_state = "arrived"
	_target_frame_curr = _target_landing
	_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
	_target_car.set_meta("pilot_vel_m", Vector3.ZERO)
	_target_car.set_headlight_beam_strength(0.0)
	_target_snap = true
	if _target_car.has_method("set_engine"):
		_target_car.set_engine(0.35)
	for c in _target_wave:
		if is_instance_valid(c):
			c.set_engine(0.28)
	target_arrived.emit(_target_car)
	print("[traffic] target arrived at tower landing %s" % str(_target_landing.origin / U))


func begin_target_departure() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state == "departing":
		return
	_clear_target_nav()
	_target_state = "departing"
	_target_depart_t = 0.0
	_target_depart_start = _target_car.curr_transform
	_target_car.set_engine(0.95)
	print("[traffic] target ride-hailing car departing from tower deck")


func _update_target_departing(dt: float) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	_target_depart_t += dt
	var lift := smoothstep(0.10, 0.95, _target_depart_t)
	var travel := pow(clampf((_target_depart_t - 0.35) / (TARGET_DEPART_DUR_S - 0.35), 0.0, 1.0), 1.75)
	var flight := Vector3.ZERO.bezier_interpolate(
		Vector3(-13.0, 4.0, 8.0), Vector3(-34.0, 22.0, 62.0), Vector3(-211.0, 155.0, 830.0), travel)
	var pose := _target_depart_start
	pose.origin += (Vector3.UP * 5.2 * lift + flight) * U
	var heading := smoothstep(0.40, 1.65, _target_depart_t)
	var outbound := Basis.looking_at(Vector3(-0.27, 0.16, 1.0).normalized(), Vector3.UP)
	pose.basis = _target_depart_start.basis.slerp(outbound, heading)
	_target_frame_curr = pose
	_target_car.set_motion(_target_frame_curr, _target_frame_prev, dt)
	_target_car.set_engine(lerpf(0.35, 1.0, smoothstep(0.08, 0.95, _target_depart_t)))


func _update_target_arrived(_dt: float) -> void:
	_target_frame_curr = _target_landing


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
	if not _convoy.is_empty() and is_instance_valid(_convoy[0]):
		Snd.play_at("board_cue", _convoy[0].curr_transform.origin + Vector3(0.0, 2.0 * U, 0.0),
			{"gain": 1.2, "prio": 2})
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
	if _player_car != null and is_instance_valid(_player_car) and is_player_stably_standing_on_car(_player_car):
		_on_boarded()
		return


func _update_phase_safety(dt: float) -> void:
	if _player_car == null or not is_instance_valid(_player_car) or not is_player_stably_standing_on_car(_player_car):
		_boarding_grace = 0.0
		return
	_boarding_grace += dt
	if _boarding_grace < 0.35:
		return
	if not _is_player_alive_and_active():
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
	if Snd != null and _player_car != null and is_instance_valid(_player_car):
		Snd.play_at("board_cue", _player_car.curr_transform.origin + Vector3(0.0, 2.0 * U, 0.0),
			{"gain": 1.0, "prio": 2})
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
			_non_flow_cars.erase(car)
			_near_static_by_car.erase(car.get_instance_id())
			_retiring.erase(car)
			car.queue_free()


func _sample_distant_route_point(rt: RefCounted, apos_m: Vector3, base_back_m: float, min_horiz_m := 180.0) -> Dictionary:
	var as_m := float(rt.closest_s(apos_m))
	var best_sm: Dictionary = rt.sample_at(as_m)
	var best_d := -1.0
	for k in 8:
		var back_dist := base_back_m + float(k) * 75.0
		var cand_s := fposmod(as_m - back_dist, rt.total_length) if rt.closed else maxf(0.0, as_m - back_dist)
		var sm: Dictionary = rt.sample_at(cand_s)
		var p: Vector3 = sm["pos"]
		var d := Vector2(p.x - apos_m.x, p.z - apos_m.z).length()
		if d > best_d:
			best_d = d
			best_sm = sm
		if d >= min_horiz_m:
			return sm
	return best_sm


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
		var spawn_back := 190.0 + float((_escort_serial - 1) / 2) * 34.0
		var sm: Dictionary = _sample_distant_route_point(rt, apos, spawn_back, 185.0)
		fwd = Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
		if fwd.length_squared() < 1e-4:
			fwd = Vector3.RIGHT
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		# Near the riverfront (z < 2100), prefer the open river side (+right) so the escort
		# sweeps visibly in from far down the river channel; uptown spawns far back along the canyon.
		var side_eff := 1.0 if apos.z < 2100.0 else lane_sign
		car.set_meta("escort_side", side_eff)
		pos_m = sm["pos"] + right * (side_eff * 16.0) + Vector3(0.0, 28.0, 0.0)
		if placement == "ahead":
			pos_m = apos + fwd * 210.0 + Vector3(0.0, 32.0, 0.0)
		pos_m = _push_clear_of_buildings_m(pos_m, Planner3D.static_radius_for_car(_car_half_m(car)), _get_static_obstacles_m(pos_m, 110.0), _car_height_m(car))
	var spawn_xf := Transform3D(Basis.looking_at(fwd, Vector3.UP), pos_m * U)
	car.set_motion(spawn_xf, spawn_xf, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", fwd * 72.0)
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
	_clear_pilot_state(car)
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
	_target_lane_m = -35.5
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
			var avoid_spawn: Array = _escorts.duplicate()
			if _flow != null:
				for fc in _flow.cars:
					if is_instance_valid(fc) and fc.visible and (fc.curr_transform.origin / U).distance_squared_to(apos) <= 4225.0:
						avoid_spawn.append(fc)
			var rt_sp: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
			var s_sp := float(rt_sp.closest_s(apos))
			var sm_sp: Dictionary = rt_sp.sample_at(s_sp)
			var tf_sp := Vector3(sm_sp["tangent"].x, 0.0, sm_sp["tangent"].z).normalized()
			if tf_sp.length_squared() < 1e-4:
				tf_sp = fwd
			var rf_sp := Vector3(-tf_sp.z, 0.0, tf_sp.x).normalized()
			var prefer_inner: bool = (apos.x > 250.0 and apos.z >= 3360.0 and apos.z <= 3980.0)
			var primary_lat := 35.5 if prefer_inner else -35.5
			var cand_outer: Vector3 = (sm_sp["pos"] as Vector3) + rf_sp * primary_lat
			var cand_alt: Vector3 = (sm_sp["pos"] as Vector3) - rf_sp * primary_lat
			var car_h_sp := _car_height_m(car)
			var car_half_sp := _car_half_m(car)
			var boxes_sp := _get_static_obstacles_m(cand_outer, 75.0)
			if _is_spot_clear_m(cand_outer, Planner3D.static_radius_for_car(car_half_sp), boxes_sp, car_h_sp) \
					and _is_clear_of_other_cars_m(cand_outer, car_half_sp, avoid_spawn, car, tf_sp, car_h_sp):
				spawn_m = cand_outer
				_target_lane_m = primary_lat
				fwd = tf_sp
			elif _is_spot_clear_m(cand_alt, Planner3D.static_radius_for_car(car_half_sp), _get_static_obstacles_m(cand_alt, 75.0), car_h_sp) \
					and _is_clear_of_other_cars_m(cand_alt, car_half_sp, avoid_spawn, car, tf_sp, car_h_sp):
				spawn_m = cand_alt
				_target_lane_m = -primary_lat
				fwd = tf_sp
			else:
				spawn_m = _pick_clear_dock_m(anchor, 1.0 if prefer_inner else -1.0, 0.0, car_half_sp, avoid_spawn, car)
		else:
			var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
			var sm: Dictionary = _sample_distant_route_point(rt, apos, 210.0, 195.0)
			fwd = Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
			var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
			var cand_t: Vector3 = (sm["pos"] as Vector3) + right * 14.0 + Vector3(0, 30, 0)
			spawn_m = _push_clear_of_buildings_m(cand_t, Planner3D.static_radius_for_car(_car_half_m(car)), _get_static_obstacles_m(cand_t, 110.0), _car_height_m(car))
	_target_frame_curr = Transform3D(Basis.looking_at(fwd, Vector3.UP), spawn_m * U)
	_target_frame_prev = _target_frame_curr
	car.set_motion(_target_frame_curr, _target_frame_curr, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", fwd * 68.0)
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
	_clear_pilot_state(car)
	_clear_target_nav()
	car.set_engine(0.85)
	car.visible = true
	car.remove_meta("cruise_lat_m")
	car.remove_meta("cruise_y_off_m")
	car.remove_meta("cruise_speed_m")
	_target_route_kind = "loop" if spawn_m.z > 3020.0 else "lower"
	_target_s = _routes[_target_route_kind].closest_s(spawn_m)
	_target_snap = true
	_target_max_inst_accel_mps2 = 0.0
	_target_has_prev_vel = false
	_target_loop_accel_periods = 0
	_target_loop_accel_t = 0.0
	_target_loop_total_t = 0.0
	_target_in_loop_accel = false
	_target_loop_coast_t = 0.0
	_target_ascent_coast_t = 0.0
	_target_ascent_accel_periods = 0
	_target_in_ascent_accel = false
	_target_serial += 1
	if Snd != null:
		Snd.play_at("target_beacon", car.curr_transform.origin, {"gain": 1.4, "prio": 2})
	target_spawned.emit(car)
	print("[traffic] target car spawned at %s (anchor z=%.0fm)" % [str(spawn_m), get_main_car_z_m()])
	return car


## Spawns ONE staged final-wave truck near/behind `_target_car` (safe: pushed clear of
## buildings AND live traffic) and returns it. The car docks later via the unified
## whole-connected-component 3D A* pursuit pipeline; `docked`/`ever_docked` meta are set
## the moment it docks.
func spawn_final_wave_car(stage_idx: int, enemy_plan: String) -> Node3D:
	if not _built:
		return null
	if _target_car == null or not is_instance_valid(_target_car):
		spawn_target_car(true)
	if _target_car == null or not is_instance_valid(_target_car):
		return null
	var car = _spawn_car("truck", "target")
	if car == null or not is_instance_valid(car):
		return null
	car.car_id = "wave_%d" % stage_idx
	car.apply_marker_palette()
	car.enemy_plan = enemy_plan
	car.set_meta("enemy_plan", enemy_plan)
	car.set_meta("wave_stage", stage_idx)
	car.set_meta("docked", false)
	car.set_meta("ever_docked", false)
	car.set_engine(0.9)
	var txf: Transform3D = _target_car.curr_transform
	var tpos_m := txf.origin / U
	var tfwd := Vector3(-txf.basis.z.x, 0.0, -txf.basis.z.z).normalized()
	if tfwd.length_squared() < 1e-4:
		tfwd = Vector3.RIGHT
	var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
	var car_half := _car_half_m(car)
	var car_h := _car_height_m(car)
	var car_r := car_half.length() + 2.5
	var side := -1.0 if stage_idx % 3 == 0 else (1.0 if stage_idx % 3 == 1 else 0.0)
	var separated_now := (_target_state in ["transition", "high", "ascent", "landing_descent"])
	var back_dist_m := 185.0 + float(stage_idx) * 18.0
	var sp_m: Vector3
	if separated_now and _routes.has("target") and _target_state == "high":
		var trt: RefCounted = _routes["target"]
		var bsm: Dictionary = _sample_distant_route_point(trt, tpos_m, back_dist_m, 185.0)
		var bfwd := Vector3(bsm["tangent"].x, 0.0, bsm["tangent"].z).normalized()
		if bfwd.length_squared() > 1e-4:
			tfwd = bfwd
			tright = Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		sp_m = (bsm["pos"] as Vector3) + tright * (side * 22.0) + Vector3(0.0, 28.0, 0.0)
		sp_m.y = maxf(sp_m.y, maxf(tpos_m.y + 18.0, TARGET_LOOP_Y_M + 12.0))
	elif separated_now:
		sp_m = tpos_m - tfwd * back_dist_m + tright * (side * 22.0) + Vector3(0.0, 28.0, 0.0)
		sp_m.y = maxf(sp_m.y, maxf(tpos_m.y + 16.0, TARGET_LOOP_Y_M))
	else:
		var rrt: RefCounted = _routes["loop"] if tpos_m.z > 3020.0 else _routes["lower"]
		var rsm: Dictionary = _sample_distant_route_point(rrt, tpos_m, back_dist_m, 185.0)
		var rfwd := Vector3(rsm["tangent"].x, 0.0, rsm["tangent"].z).normalized()
		if rfwd.length_squared() > 1e-4:
			tfwd = rfwd
			tright = Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
		sp_m = (rsm["pos"] as Vector3) + tright * (side * 20.0) + Vector3(0.0, 28.0, 0.0)
	var boxes := _get_static_obstacles_m(sp_m, 140.0)
	var min_sp_y := maxf(tpos_m.y - 6.0, 72.0)
	sp_m.y = maxf(sp_m.y, min_sp_y)
	sp_m = _push_clear_of_buildings_m(sp_m, car_r, boxes, car_h)
	sp_m.y = maxf(sp_m.y, min_sp_y)
	var offsets := [
		Vector3.ZERO, -tfwd * 24.0, -tfwd * 48.0, tright * (24.0 if side <= 0.0 else -24.0),
		Vector3(0.0, 18.0, 0.0), -tfwd * 24.0 + Vector3(0.0, 18.0, 0.0),
	]
	for off in offsets:
		var cand: Vector3 = sp_m + off
		cand.y = maxf(cand.y, min_sp_y)
		var cboxes := _get_static_obstacles_m(cand, 90.0)
		cand = _push_clear_of_buildings_m(cand, car_r, cboxes, car_h)
		cand.y = maxf(cand.y, min_sp_y)
		if Planner3D.is_point_clear_cars(cand, tright, tfwd, car_half.x, car_half.y, car_h,
				_collect_nearby_car_boxes(cand, 42.0, car)) \
				and _is_spot_clear_m(cand, car_r * 0.9, cboxes, car_h):
			sp_m = cand
			break
	var sp_xf := Transform3D(Basis.looking_at(tfwd, Vector3.UP), sp_m * U)
	car.set_motion(sp_xf, sp_xf, 1.0 / 60.0)
	car.set_meta("pilot_vel_m", tfwd * 70.0)
	car.remove_meta("dock_anchor")
	car.remove_meta("dock_rel_m")
	car.remove_meta("stationary_hold")
	car.remove_meta("hold_lock")
	_clear_pursuit_state(car)
	car.visible = true
	if not _target_wave.has(car):
		_target_wave.append(car)
	return car


## Safely removes every staged final-wave car (free + bookkeeping + component cache).
func clear_final_wave_cars() -> void:
	for car in _target_wave:
		if car == null or not is_instance_valid(car):
			continue
		_cars.erase(car)
		_non_flow_cars.erase(car)
		_near_static_by_car.erase(car.get_instance_id())
		_pilot_plans.erase(car.get_instance_id())
		car.queue_free()
	_target_wave.clear()
	_target_rel_slots = [Vector3.ZERO] if (_target_car != null and is_instance_valid(_target_car)) else []
	_comp_cache_serial = -1
	_comp_cache_anchor = null


## True once the car has ever docked onto the connected component (sticky across
## temporary un-dock replans).
func is_car_docked(car: Node3D) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	return bool(car.get_meta("docked", false)) or bool(car.get_meta("ever_docked", false))


func spawn_final_wave_cars(force := false) -> Array:
	if not _built:
		return []
	if _target_car == null or not is_instance_valid(_target_car):
		spawn_target_car(force)
	if _target_car == null:
		return []
	if not _target_wave.is_empty():
		return _target_wave.duplicate()
	var plans := ["2wheel", "1duelist", "2wheel"]
	for i in range(plans.size()):
		spawn_final_wave_car(i, plans[i])
	print("[traffic] final wave: %s" % str(plans))
	return _target_wave.duplicate()


func get_final_wave_cars() -> Array:
	return _target_wave.duplicate()


func _sample_segs_to_path(segs: Array, total_dur: float) -> RefCounted:
	var pts: Array = []
	var steps := clampi(int(ceil(total_dur * 2.0)), 16, 180)
	for i in range(steps + 1):
		var t := total_dur * float(i) / float(steps)
		var st := _eval_target_segs(segs, t)
		var p: Vector3 = st["pos"]
		if pts.is_empty() or (pts[pts.size() - 1] as Vector3).distance_to(p) > 2.0:
			pts.append(p)
	if pts.size() < 2:
		pts.append(Vector3(0.0, TARGET_LOOP_Y_M, 3400.0))
	return _make_path(pts, false)


func begin_target_high_loop() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state in ["high", "transition", "ascent", "landing_descent", "arrived", "departing"]:
		return
	if not _convoy_on_loop:
		_target_high_pending = true
		print("[traffic] target high loop deferred until convoy reaches upper city")
		return
	_clear_target_nav()
	_clear_pilot_state(_target_car)
	var start_m: Vector3 = _target_car.curr_transform.origin / U
	_target_lane_m = 0.0
	_target_nav_goals.clear()
	var ref_pt: Vector3 = start_m
	if start_m.z < 3950.0 and _routes.has("loop"):
		var exit_m := Vector3(420.0, 112.0, 3980.0) if start_m.x >= -150.0 else Vector3(-460.0, 112.0, 3980.0)
		_target_nav_goals.append_array(_build_corridor_arc_goals(_routes["loop"], start_m, exit_m, start_m.y, 112.0, 190.0, 92.0))
		ref_pt = _target_nav_goals[_target_nav_goals.size() - 1] if not _target_nav_goals.is_empty() else exit_m
	var best_idx := 0
	var best_d2 := INF
	for i in range(TARGET_POINTS.size()):
		var tp: Vector3 = TARGET_POINTS[i]
		var d2 := ref_pt.distance_squared_to(tp)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	_target_high_wp_idx = best_idx
	var entry_pt: Vector3 = TARGET_POINTS[best_idx]
	var last_pt: Vector3 = _target_nav_goals[_target_nav_goals.size() - 1] if not _target_nav_goals.is_empty() else start_m
	if last_pt.distance_to(entry_pt) > 220.0:
		_target_nav_goals.append((last_pt + entry_pt) * 0.5)
	_target_nav_goals.append(entry_pt)
	_target_nav_goal_idx = 0
	_target_transition = _make_path([start_m] + _target_nav_goals, false)
	_target_transition_dur = maxf(_target_transition.total_length / TARGET_LOOP_SPEED_MPS, 4.0)
	_target_transition_t = 0.0
	_target_state = "transition"
	_target_route_kind = "high"
	_target_waiting = false
	_target_snap = true
	_target_max_inst_accel_mps2 = 0.0
	_target_prev_vel_m = Vector3(_target_car.get_meta("pilot_vel_m", Vector3.ZERO))
	_target_has_prev_vel = true
	_target_loop_accel_periods = 0
	_target_loop_accel_t = 0.0
	_target_loop_total_t = 0.0
	_target_in_loop_accel = false
	_target_loop_coast_t = 0.0
	_target_ascent_coast_t = 0.0
	print("[traffic] target -> 3D A* climb to deep upper-city skyscraper loop (entry_idx=%d target=%s)" % [best_idx, str(entry_pt)])


func begin_target_ascent() -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	if _target_state in ["ascent", "landing_descent", "arrived", "departing"]:
		return
	_clear_target_nav()
	_clear_pilot_state(_target_car)
	_target_landing = _get_landing_transform()
	var start_m: Vector3 = _target_car.curr_transform.origin / U
	var landing_m: Vector3 = _target_landing.origin / U
	var overhead_entry_m := Vector3(landing_m.x, landing_m.y + 30.0, landing_m.z - 26.0)
	_target_nav_goals.clear()
	if start_m.z < 3300.0 and _routes.has("loop"):
		var exit_m := Vector3(400.0, 92.0, 3410.0) if start_m.x >= -150.0 else Vector3(-420.0, 92.0, 3410.0)
		_target_nav_goals.append_array(_build_corridor_arc_goals(_routes["loop"], start_m, exit_m, start_m.y, 92.0, 190.0, 92.0))
	if start_m.z < 4620.0 and _routes.has("target"):
		var from_t: Vector3 = _target_nav_goals[_target_nav_goals.size() - 1] if not _target_nav_goals.is_empty() else start_m
		_target_nav_goals.append_array(_build_corridor_arc_goals(_routes["target"], from_t, Vector3(0.0, 145.0, 4700.0), from_t.y, 145.0, 190.0, -1.0))
	_target_nav_goals.append_array([
		Vector3(0.0, 220.0, 4840.0),
		Vector3(0.0, 355.0, 4980.0),
		Vector3(0.0, 500.0, 5120.0),
		Vector3(0.0, 640.0, 5240.0),
		Vector3(0.0, landing_m.y + 34.0, landing_m.z - 120.0),
		overhead_entry_m,
	])
	_target_nav_goal_idx = 0
	_target_ascent = _make_path([start_m] + _target_nav_goals, false)
	_target_ascent_total_m = maxf(start_m.distance_to(overhead_entry_m), 10.0)
	_target_ascent_dur = maxf(_target_ascent.total_length / 108.0, 4.0)
	_target_ascent_t = 0.0
	_target_ascent_progress = 0.0
	_target_state = "ascent"
	_target_route_kind = "ascent"
	_target_waiting = false
	_target_snap = true
	_target_prev_vel_m = Vector3(_target_car.get_meta("pilot_vel_m", Vector3.ZERO))
	_target_has_prev_vel = true
	_target_ascent_accel_periods = 0
	_target_in_ascent_accel = false
	_target_car.set_engine(1.0)
	for car in _target_wave:
		if is_instance_valid(car) and car.visible:
			if not _escort_has_living_enemies(car) and _player_car != car:
				_begin_wave_car_retire(car)
			else:
				car.set_engine(1.0)
	for ec in _escorts:
		if is_instance_valid(ec) and ec.visible and _player_car != ec and not _escort_has_living_enemies(ec):
			if not bool(ec.get_meta("retiring_escort", false)):
				ec.set_meta("retiring_escort", true)
				ec.set_meta("escort_retire_t", 0.0)
				ec.remove_meta("retire_speed_m")
				ec.remove_meta("retire_lat_m")
				ec.set_engine(0.28)
				_clear_pilot_state(ec)
	print("[traffic] target 3D A* tower ascent started: path=%.0fm (%.0fm rise)" % [
		_target_ascent.total_length, landing_m.y - start_m.y])


func wait_for_player() -> void:
	_target_waiting = true
	if _target_car == null:
		return
	if _target_state == "none":
		_target_state = "lane"
	# Separated target car never descends back to the main stream; falling causes player death.


func return_target_to_convoy() -> void:
	# Kept as public API stub; separated target car must never descend back onto main traffic.
	return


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
	if _target_state in ["arrived", "departing"]:
		return 1.0
	if not (_target_state in ["ascent", "landing_descent"]):
		return 0.0
	return _target_ascent_progress


func is_target_arrived() -> bool:
	return _target_state in ["arrived", "departing"]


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


func _is_player_alive_and_active() -> bool:
	var player = _ctx.get("player")
	if player == null or not is_instance_valid(player):
		return false
	if "alive" in player and not bool(player.get("alive")):
		return false
	var level = _ctx.get("level")
	if level != null and is_instance_valid(level) and String(level.get("state")) == "dead":
		return false
	return true


func _car_stand_half_m(car: Node3D) -> Vector2:
	if car == _target_car and _target_state == "arrived":
		var dhm = car.get("deck_half_m")
		if dhm is Vector2 and (dhm as Vector2).x > 0.05:
			return dhm as Vector2
	var hhm = car.get("hull_half_m")
	if hhm is Vector2 and (hhm as Vector2).x > 0.1 and (hhm as Vector2).y > 0.1:
		return hhm as Vector2
	var dm = car.get("deck_half_m")
	if dm is Vector2 and (dm as Vector2).x > 0.05 and (dm as Vector2).y > 0.05:
		return dm as Vector2
	var du = car.get("deck_half")
	if du is Vector2 and (du as Vector2).x > 0.05 and (du as Vector2).y > 0.05:
		return (du as Vector2) / U
	return Vector2(2.2, 4.0)


func _is_feet_on_car_surface(pos: Vector3, car: Node3D, margin_m := 0.18) -> bool:
	if car == null or not is_instance_valid(car) or not car.visible:
		return false
	var cxf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var local_m: Vector3 = (cxf.affine_inverse() * pos) / U
	var half_m := _car_stand_half_m(car)
	if absf(local_m.x) > half_m.x + margin_m or absf(local_m.z) > half_m.y + margin_m:
		return false
	return local_m.y >= -0.30 and local_m.y <= 0.18


func is_player_stably_standing_on_car(expected_car: Node3D = null) -> bool:
	if not _is_player_alive_and_active():
		return false
	if _stable_stand_car == null or not is_instance_valid(_stable_stand_car):
		return false
	if expected_car != null and _stable_stand_car != expected_car:
		return false
	return _stable_stand_t >= STABLE_CAR_STAND_S


func mark_player_mounted_on_car(car: Node3D) -> void:
	if car == null or not is_instance_valid(car):
		return
	_player_car = car
	_last_player_car = car
	_stable_stand_car = car
	_stable_stand_t = STABLE_CAR_STAND_S
	_engaged = true
	if _flow != null and _flow.has_method("set_player_car"):
		_flow.set_player_car(_player_car)


func _update_player_state() -> void:
	var prev_pc = _player_car
	_player_car = null
	_engaged = false
	if not _is_player_alive_and_active():
		_boarding_grace = 0.0
		_stable_stand_car = null
		_stable_stand_t = 0.0
		if _flow != null and _flow.has_method("set_player_car"):
			_flow.set_player_car(null)
		return
	var pos := _player_pos()
	if pos == Vector3.INF:
		_stable_stand_car = null
		_stable_stand_t = 0.0
		return
	var player = _ctx.get("player")
	var player_rig = player.get("rig") if (player != null and is_instance_valid(player)) else null
	var player_riding = player.get("riding_car") if (player != null and is_instance_valid(player) and "riding_car" in player) else null
	var jstate := String(player_rig.get("jump_state")) if player_rig != null else "AIR"
	var grounded := jstate == "GROUND" or jstate == "LANDING"
	var vvel := float(player_rig.get("vertical_velocity")) if player_rig != null else 0.0
	var best = null
	if grounded and absf(vvel) <= 0.25 * U:
		if player_riding != null and is_instance_valid(player_riding) and _is_feet_on_car_surface(pos, player_riding, 0.20):
			best = player_riding
		elif prev_pc != null and is_instance_valid(prev_pc) and _is_feet_on_car_surface(pos, prev_pc, 0.20):
			best = prev_pc
		else:
			var cand := get_ride_car_for_position(pos)
			if cand != null and _is_feet_on_car_surface(pos, cand, 0.18):
				best = cand
	if best != null and jstate == "GROUND" and absf(vvel) <= 0.20 * U and _is_feet_on_car_surface(pos, best, 0.18):
		if _stable_stand_car == best:
			_stable_stand_t += _step_dt
		else:
			_stable_stand_car = best
			_stable_stand_t = _step_dt
	else:
		_stable_stand_car = null
		_stable_stand_t = 0.0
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
	# Airborne between cars: keep the frame running while close to a deck (pre-filter by cheap XZ dist).
	var near_r2 := (26.0 * U) * (26.0 * U)
	var scan_list: Array = _non_flow_cars if (_phase == "roof_a" and not _non_flow_cars.is_empty()) else _cars
	for car in scan_list:
		if not is_instance_valid(car) or not car.visible:
			continue
		var co: Vector3 = car.curr_transform.origin
		var dx := co.x - pos.x
		var dz := co.z - pos.z
		if dx * dx + dz * dz > near_r2:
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
		_frame_switch_frame = _step_serial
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
	if _frame_switch_frame == _step_serial:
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
	var check_r2 := (24.0 * U) * (24.0 * U)
	var check_dy := 6.0 * U
	var scan_list: Array = _non_flow_cars if (_phase == "roof_a" and not _non_flow_cars.is_empty()) else _cars
	for car in scan_list:
		if not is_instance_valid(car) or not car.visible:
			continue
		var co: Vector3 = car.curr_transform.origin
		var dx := co.x - pos.x
		var dz := co.z - pos.z
		if dx * dx + dz * dz > check_r2 or absf(co.y - pos.y) > check_dy:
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
	var river_focus := Vector3(0.0, 0.0, 2016.0 * U)
	var river_r2 := (220.0 * U) * (220.0 * U)
	var player_r2 := (120.0 * U) * (120.0 * U)
	var check_river := (_phase == "roof_c" or _phase == "parking" or not has_p)
	var source_cars: Array = _non_flow_cars if (skip_flow and not _non_flow_cars.is_empty()) else []
	if source_cars.is_empty():
		if has_p and not check_river and _car_cache_serial == _step_serial and not _car_cache_boxes.is_empty() \
				and (ppos * _INV_U).distance_squared_to(_car_cache_center) < 100.0:
			for cb in _car_cache_boxes:
				source_cars.append(cb["car"])
			for ec in _escorts:
				if ec != null and is_instance_valid(ec) and not source_cars.has(ec):
					source_cars.append(ec)
			if _target_car != null and is_instance_valid(_target_car) and not source_cars.has(_target_car):
				source_cars.append(_target_car)
		else:
			if _flow != null and not skip_flow:
				var fc_arr: Array = _flow.cars
				var cpx: PackedFloat32Array = _flow._car_px
				var cpy: PackedFloat32Array = _flow._car_py
				var cpz: PackedFloat32Array = _flow._car_pz
				var px_m := ppos.x * _INV_U
				var pz_m := ppos.z * _INV_U
				var pr2_m := 120.0 * 120.0
				var rr2_m := 220.0 * 220.0
				var nf := mini(fc_arr.size(), cpx.size())
				for i in nf:
					if cpy[i] < -1e8:
						continue
					var near_p := false
					if has_p:
						var dxp_m := cpx[i] - px_m
						var dzp_m := cpz[i] - pz_m
						near_p = dxp_m * dxp_m + dzp_m * dzp_m <= pr2_m
					var near_r := false
					if check_river and not near_p:
						var dxr_m := cpx[i]
						var dzr_m := cpz[i] - 2016.0
						near_r = dxr_m * dxr_m + dzr_m * dzr_m <= rr2_m
					if near_p or near_r:
						source_cars.append(fc_arr[i])
			for nc in _non_flow_cars:
				source_cars.append(nc)
	for car in source_cars:
		if not is_instance_valid(car):
			continue
		if not car.visible:
			continue
		if car == _target_car and _target_state == "departing":
			continue
		var is_flow: bool = (car.group == "flow")
		if not is_flow:
			var is_ret := bool(car.get_meta("retiring_escort", false)) or bool(car.get_meta("retiring_wave", false))
			if is_ret and _player_car != car:
				if (_target_state in ["ascent", "landing_descent"] and _player_car == _target_car) \
						or (not has_p) \
						or (car.curr_transform.origin.distance_squared_to(ppos) > (8.0 * U) * (8.0 * U)):
					continue
		var xf: Transform3D = car.curr_transform
		if is_flow:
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
		var bx_x := xf.basis.x.x
		var bx_z := xf.basis.x.z
		var bx_l2 := bx_x * bx_x + bx_z * bx_z
		var fx: Vector3
		if absf(bx_l2 - 1.0) < 1e-4:
			fx = Vector3(bx_x, 0.0, bx_z)
		elif bx_l2 > 1e-6:
			var bx_inv := 1.0 / sqrt(bx_l2)
			fx = Vector3(bx_x * bx_inv, 0.0, bx_z * bx_inv)
		else:
			fx = Vector3.RIGHT
		var bz_x := xf.basis.z.x
		var bz_z := xf.basis.z.z
		var bz_l2 := bz_x * bz_x + bz_z * bz_z
		var fz: Vector3
		if absf(bz_l2 - 1.0) < 1e-4:
			fz = Vector3(bz_x, 0.0, bz_z)
		elif bz_l2 > 1e-6:
			var bz_inv := 1.0 / sqrt(bz_l2)
			fz = Vector3(bz_x * bz_inv, 0.0, bz_z * bz_inv)
		else:
			fz = Vector3.BACK
		var flat_b := Basis(fx, Vector3.UP, fz)
		var flat_xf := Transform3D(flat_b, xf.origin)
		var inv_b := flat_b.transposed()
		var inv_xf := Transform3D(inv_b, -(inv_b * xf.origin))
		var cid: int = car.get_instance_id()
		var pdict: Variant = _plat_cache.get(cid)
		if pdict is Dictionary:
			var d: Dictionary = pdict
			var lx: float = float(d["local_hx"])
			var lz: float = float(d["local_hz"])
			d["c"] = xf.origin
			d["hx"] = absf(fx.x) * lx + absf(fz.x) * lz
			d["hz"] = absf(fx.z) * lx + absf(fz.z) * lz
			d["xf"] = flat_xf
			d["inv_xf"] = inv_xf
			d["h"] = xf.origin.y
			if car == _target_car:
				d["support_hx"] = car.deck_half.x if _target_state == "arrived" else lx
				d["support_hz"] = car.deck_half.y if _target_state == "arrived" else lz
				d["target"] = car.is_target
				d["boarding"] = car.boarding
			elif not is_flow:
				d["boarding"] = car.boarding
			d["vel"] = car.world_velocity
			d["step_delta"] = car.step_delta
			d["yaw_delta"] = car.yaw_delta
			_platforms.append(d)
		else:
			var lx_new: float = car.hull_half.x if ("hull_half" in car and (car.hull_half as Vector2).x > 0.1) else car.deck_half.x
			var lz_new: float = car.hull_half.y if ("hull_half" in car and (car.hull_half as Vector2).y > 0.1) else car.deck_half.y
			var vel: Vector3 = car.world_velocity if "world_velocity" in car else Vector3.ZERO
			var sd: Vector3 = car.step_delta if "step_delta" in car else Vector3.ZERO
			var yd: float = float(car.yaw_delta) if "yaw_delta" in car else 0.0
			var rec := {
				"c": xf.origin,
				"hx": absf(fx.x) * lx_new + absf(fz.x) * lz_new,
				"hz": absf(fx.z) * lx_new + absf(fz.z) * lz_new,
				"local_hx": lx_new,
				"local_hz": lz_new,
				"xf": flat_xf,
				"inv_xf": inv_xf,
				"h": xf.origin.y,
				"hull_depth": car.deck_height,
				"support_hx": car.deck_half.x if car == _target_car and _target_state == "arrived" else lx_new,
				"support_hz": car.deck_half.y if car == _target_car and _target_state == "arrived" else lz_new,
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
			}
			_plat_cache[cid] = rec
			_platforms.append(rec)


func get_safe_respawn(phase := "", force_target_car := false) -> Transform3D:
	if (phase in ["ascent", "target_boarded", "finish"]) or force_target_car:
		if _target_car == null or not is_instance_valid(_target_car):
			spawn_target_car(true)
		if _target_car != null and is_instance_valid(_target_car):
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
	# Checkpoints are strictly milestone-based (stably standing on car + wave clears), never unlocked in mid-air or while dead.
	if _player_car == null or not is_instance_valid(_player_car) or not is_player_stably_standing_on_car(_player_car):
		return
	if not _cp_moments.has("river_wave") and String(_player_car.group) == "flow":
		record_checkpoint_moment("river_wave", false)


func record_checkpoint_moment(cp_phase: String, force := false) -> void:
	if not _built or cp_phase == "":
		return
	if not force and _cp_moments.has(cp_phase):
		return
	var pos_m := Vector3(0.0, 62.0, 2016.0)
	var rk := "feeder"
	if cp_phase == "river_wave":
		# river_wave 检查点固定定位在 C 楼正下方江面主车流起点，绝不偏移到上城区 loop。
		pos_m = Vector3(0.0, 62.0, 2016.0)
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


## Direct target-car respawn: for "ascent" / "target_boarded" (or force_target_car) the
## player is put straight onto `_target_car`, all final-wave cars are cleared and the
## target car is reset to the exact same clean lane/crawl state it has the moment the
## player first boards it (ready for begin_target_high_loop()).
func prepare_respawn_car(cp_phase: String, force_target_car := false) -> Node3D:
	if not _built:
		return null
	if (cp_phase in ["ascent", "target_boarded"]) or force_target_car:
		if _target_car == null or not is_instance_valid(_target_car):
			spawn_target_car(true)
		if _target_car == null or not is_instance_valid(_target_car):
			return null
		# Resolve a clean reset reference BEFORE claiming the target as the player car.
		var ref_pos := Vector3.INF
		var ref = _last_player_car if (_last_player_car != null and is_instance_valid(_last_player_car)) else null
		if ref == null and _player_car != null and is_instance_valid(_player_car):
			ref = _player_car
		if ref != null and is_instance_valid(ref) and ref != _target_car:
			ref_pos = (ref.curr_transform if "curr_transform" in ref else ref.global_transform).origin / U
		if ref_pos == Vector3.INF:
			var m0: Dictionary = _cp_moments.get(cp_phase, {})
			if m0.has("pos_m"):
				ref_pos = Vector3(m0["pos_m"])
		_player_car = _target_car
		_last_player_car = _target_car
		_debug_anchor_car = _target_car
		clear_final_wave_cars()
		_reset_target_car_for_respawn(ref_pos)
		reset_active_wave_cars_for_respawn(_target_car, cp_phase)
		_snap_frame = true
		_update_convoy(0.0001)
		_update_platforms()
		return _target_car
	var m: Dictionary = _cp_moments.get(cp_phase, {})
	var rk := "feeder" if cp_phase == "river_wave" else String(m.get("route", "loop" if cp_phase in ["upper_waves", "target_appears"] else "feeder"))
	var s_m := 820.0 if cp_phase == "river_wave" else float(m.get("s_m", 0.0 if rk == "loop" else 820.0))
	if cp_phase == "river_wave" and _flow != null:
		var fpath: RefCounted = _flow.get_feeder_path()
		if fpath != null and fpath.is_ready():
			s_m = float(fpath.closest_s(Vector3(0.0, 62.0, 2016.0)))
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


## Resets `_target_car` into the clean "lane" crawl state used right after the player
## first boards it: not "arrived", clear of buildings, on a route point, ready for
## begin_target_high_loop(). `ref_pos_m` is the world-metre reference to place it behind
## (Vector3.INF falls back to checkpoint/loop defaults).
func _reset_target_car_for_respawn(ref_pos_m := Vector3.INF) -> void:
	if _target_car == null or not is_instance_valid(_target_car):
		return
	var pos_m := ref_pos_m
	if pos_m == Vector3.INF:
		var ref = _last_player_car if (_last_player_car != null and is_instance_valid(_last_player_car)) else null
		if ref == null or ref == _target_car:
			ref = _get_anchor_car()
		if ref != null and is_instance_valid(ref) and ref != _target_car:
			pos_m = (ref.curr_transform if "curr_transform" in ref else ref.global_transform).origin / U
	if pos_m == Vector3.INF:
		pos_m = Vector3(650.0, 64.0, 3150.0)
	var rt: RefCounted = _routes["loop"] if pos_m.z > 3020.0 else _routes["lower"]
	if rt == null or not rt.is_ready():
		return
	var as_m := float(rt.closest_s(pos_m))
	var tback_s := fposmod(as_m - 85.0, rt.total_length) if rt.closed else maxf(0.0, as_m - 85.0)
	var tsm: Dictionary = rt.sample_at(tback_s)
	var tfwd := Vector3(tsm["tangent"].x, 0.0, tsm["tangent"].z).normalized()
	if tfwd.length_squared() < 1e-4:
		tfwd = Vector3.RIGHT
	var tright := Vector3(-tfwd.z, 0.0, tfwd.x).normalized()
	var tboxes := _get_static_obstacles_m(tsm["pos"], 90.0)
	var trad: float = float(_target_car.deck_half_m.length()) + 2.5
	var tpos_m: Vector3 = tsm["pos"] + tright * 8.0 + Vector3(0.0, 12.0, 0.0)
	if not _is_spot_clear_m(tpos_m, trad, tboxes):
		tpos_m = tsm["pos"] + Vector3(0.0, 12.0, 0.0)
	tpos_m = _push_clear_of_buildings_m(tpos_m, trad, tboxes)
	_target_state = "lane"
	_target_route_kind = "loop" if tpos_m.z > 3020.0 else "lower"
	if _target_route_kind == "loop":
		# Target-car respawn must ALWAYS kick off the exact same 8s climb + high-line crawl as
		# the first boarding: never let begin_target_high_loop() get deferred by a stale
		# lower-city convoy flag (e.g. the main fleet still downtown when the player dies on
		# the target car high above it).
		_convoy_on_loop = true
		_convoy_route = _routes["loop"]
		_convoy_route_kind = "loop"
		_convoy_target_speed = CRUISE_LOOP
	_target_transition = null
	_target_transition_t = 0.0
	_target_high_pending = false
	_target_waiting = false
	_target_lane_m = 12.0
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
	_clear_pilot_state(_target_car)
	_clear_target_nav()
	_target_snap = true
	_target_max_inst_accel_mps2 = 0.0
	_target_has_prev_vel = false
	_target_loop_accel_periods = 0
	_target_loop_accel_t = 0.0
	_target_loop_total_t = 0.0
	_target_in_loop_accel = false
	_target_loop_coast_t = 0.0
	_target_ascent_coast_t = 0.0
	_target_ascent_accel_periods = 0
	_target_in_ascent_accel = false
	_target_car.set_engine(0.85)
	_target_car.visible = true


func reset_active_wave_cars_for_respawn(anchor_car: Node3D, cp_phase: String) -> void:
	if anchor_car == null or not is_instance_valid(anchor_car):
		return
	var axf: Transform3D = anchor_car.curr_transform if "curr_transform" in anchor_car else anchor_car.global_transform
	var apos := axf.origin / U
	var rt: RefCounted = _routes["loop"] if apos.z > 3020.0 else _routes["lower"]
	if rt == null or not rt.is_ready():
		return
	var as_m := float(rt.closest_s(apos))
	var target_phase := cp_phase in ["target_appears", "target_boarded", "ascent"]
	for i in range(_escorts.size()):
		var car = _escorts[i]
		if car == null or not is_instance_valid(car) or not car.visible:
			continue
		if target_phase and not _escort_has_living_enemies(car) and car != anchor_car:
			car.visible = false
			car.set_meta("retiring_escort", false)
			car.set_meta("retired_escort", true)
			car.set_engine(0.0)
			_clear_pilot_state(car)
			continue
		var lane_sign := float(car.get_meta("escort_side", -1.0 if i % 2 == 0 else 1.0))
		var back_dist := 185.0 + float(i) * 30.0
		var back_s := fposmod(as_m - back_dist, rt.total_length) if rt.closed else maxf(0.0, as_m - back_dist)
		var sm: Dictionary = rt.sample_at(back_s)
		var fwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
		if fwd.length_squared() < 1e-4:
			fwd = Vector3.RIGHT
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		var eboxes := _get_static_obstacles_m(sm["pos"], 110.0)
		var erad: float = float(car.deck_half_m.length()) + 2.5
		var side_eff := 1.0 if apos.z < 2100.0 else lane_sign
		var pos_m: Vector3 = sm["pos"] + right * (side_eff * 12.0) + Vector3(0.0, 26.0, 0.0)
		if not _is_spot_clear_m(pos_m, erad, eboxes):
			pos_m = sm["pos"] + Vector3(0.0, 26.0, 0.0)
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
		_clear_pilot_state(car)
		car.set_engine(0.85)
	if cp_phase in ["target_appears", "upper_waves", "target_boarded", "ascent"] and _target_car != null and is_instance_valid(_target_car):
		# No leftover final-wave cars on any target-phase respawn, and never re-place them
		# beside the target car: the wave restarts from zero.
		clear_final_wave_cars()
		if _target_car != anchor_car:
			_reset_target_car_for_respawn(apos)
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
	var sm: Dictionary = _sample_distant_route_point(rt, apos, 185.0, 180.0)
	var fwd := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z).normalized()
	if fwd.length_squared() < 1e-4:
		fwd = Vector3.RIGHT
	var pos_m: Vector3 = _push_clear_of_buildings_m(sm["pos"] + Vector3(0.0, 26.0, 0.0), Planner3D.static_radius_for_car(_car_half_m(car)), _get_static_obstacles_m(sm["pos"], 110.0), _car_height_m(car))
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
	_clear_pilot_state(car)
	car.set_engine(0.85)
	car.visible = true


func get_convoy() -> Array:
	var a := _get_anchor_car()
	return [a] if a != null else []


func get_escorts() -> Array:
	return _escorts.duplicate()


func get_all_cars() -> Array:
	return _cars.duplicate()


func get_active_non_flow_cars() -> Array:
	var out: Array = []
	var seen := {}
	for arr in [_non_flow_cars, _escorts, _target_wave]:
		for c in arr:
			if c != null and is_instance_valid(c) and c.visible:
				var cid: int = c.get_instance_id()
				if not seen.has(cid):
					seen[cid] = true
					out.append(c)
	if _target_car != null and is_instance_valid(_target_car) and _target_car.visible:
		var tcid: int = _target_car.get_instance_id()
		if not seen.has(tcid):
			seen[tcid] = true
			out.append(_target_car)
	return out


func get_flow() -> Node3D:
	return _flow


func get_route_paths() -> Dictionary:
	return _routes.duplicate()


func get_snapshot_cars(center_w: Vector3, radius_m := 80.0, extra_center_w := Vector3.INF) -> Dictionary:
	var t_cars: Array = []
	for c in get_active_non_flow_cars():
		if t_cars.size() >= 12:
			break
		var cxf: Transform3D = c.curr_transform if "curr_transform" in c else c.global_transform
		var pxf: Transform3D = c.prev_transform if "prev_transform" in c else cxf
		t_cars.append({
			"car_ref": c,
			"instance_id": c.get_instance_id(),
			"car_id": String(c.car_id) if "car_id" in c else c.name,
			"group": String(c.group) if "group" in c else "convoy",
			"route_kind": "target" if c == _target_car else "convoy",
			"speed": float(c.cruise_speed_mps) if "cruise_speed_mps" in c else 0.0,
			"curr_transform": cxf,
			"prev_transform": pxf,
			"world_velocity": c.world_velocity if "world_velocity" in c else Vector3.ZERO,
			"step_delta": c.step_delta if "step_delta" in c else Vector3.ZERO,
			"yaw_delta": float(c.yaw_delta) if "yaw_delta" in c else 0.0,
			"deck_half_m": c.deck_half_m if "deck_half_m" in c else Vector2(4.3, 7.5),
			"deck_height_m": float(c.deck_height_m) if "deck_height_m" in c else 4.6,
			"hull_half_m": c.hull_half_m if "hull_half_m" in c else Vector2(4.3, 7.5),
			"is_target": bool(c.is_target) if "is_target" in c else (c == _target_car),
			"boarding": bool(c.boarding) if "boarding" in c else false,
		})
	var f_cars: Array = []
	if _flow != null and _flow.has_method("get_nearby_flow_cars"):
		f_cars = _flow.get_nearby_flow_cars(center_w, radius_m, extra_center_w)
	return {"traffic_cars": t_cars, "flow_cars": f_cars}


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


func is_target_separated() -> bool:
	if not (_target_state in ["transition", "high", "ascent", "landing_descent"]):
		return false
	if _target_car == null or not is_instance_valid(_target_car):
		return false
	return (_target_car.curr_transform.origin.y / U) >= 76.0


func is_target_car(car) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	return car == _target_car or _target_wave.has(car)


func is_main_stream_car(car) -> bool:
	if car == null or not is_instance_valid(car):
		return false
	if is_target_car(car):
		return false
	if "group" in car:
		var g := String(car.group)
		return g == "flow" or g == "convoy"
	return false


func retire_river_escorts(player_car = null) -> void:
	var ref_m := Vector3(0.0, 62.0, 2016.0)
	var ref_car: Node3D = player_car if (player_car != null and is_instance_valid(player_car)) else _get_anchor_car()
	if ref_car != null and is_instance_valid(ref_car):
		ref_m = (ref_car.curr_transform if "curr_transform" in ref_car else ref_car.global_transform).origin / U
	var rt: RefCounted = _routes.get("loop" if ref_m.z > 3020.0 else "lower")
	var base_s := float(rt.closest_s(ref_m)) if (rt != null and rt.is_ready()) else 0.0
	for i in range(_escorts.size()):
		var car = _escorts[i]
		if car == null or not is_instance_valid(car):
			continue
		if player_car != null and car == player_car:
			continue
		car.visible = false
		car.set_meta("retired_escort", true)
		car.set_meta("retiring_escort", false)
		_clear_pilot_state(car)
		var back_dist := 150.0 + float(i) * 24.0
		var far_m := ref_m - Vector3(back_dist, 0.0, 0.0)
		var far_fwd := Vector3.RIGHT
		if rt != null and rt.is_ready():
			var back_s := fposmod(base_s - back_dist, rt.total_length) if rt.closed else maxf(0.0, base_s - back_dist)
			var sm: Dictionary = rt.sample_at(back_s)
			far_m = sm["pos"]
			var t := Vector3(sm["tangent"].x, 0.0, sm["tangent"].z)
			if t.length_squared() > 1e-4:
				far_fwd = t.normalized()
		var far_xf := Transform3D(Basis.looking_at(far_fwd, Vector3.UP), far_m * U)
		car.set_motion(far_xf, far_xf, 1.0 / 60.0)
		car.set_meta("pilot_vel_m", Vector3.ZERO)


func reset_flow_telemetry() -> void:
	if _flow != null and _flow.has_method("reset_flow_telemetry"):
		_flow.reset_flow_telemetry()


func get_flow_stats() -> Dictionary:
	if _flow != null and _flow.has_method("get_flow_stats"):
		return _flow.get_flow_stats()
	return {"collisions": 0, "max_avoid_count": 0, "main_max_accel_mps2": 0.0, "car_count": 0}


func get_target_telemetry() -> Dictionary:
	var y_m: float = (float(_target_car.curr_transform.origin.y) / U) if (_target_car != null and is_instance_valid(_target_car)) else 0.0
	var frac := (_target_loop_accel_t / _target_loop_total_t) if _target_loop_total_t > 0.001 else 0.0
	return {
		"state": _target_state,
		"y_m": y_m,
		"max_inst_accel_mps2": _target_max_inst_accel_mps2,
		"loop_accel_periods": _target_loop_accel_periods,
		"loop_accel_frac": frac,
		"ascent_accel_periods": _target_ascent_accel_periods,
		"transition_dur_s": _target_transition_dur,
		"ascent_dur_s": _target_ascent_dur,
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
			if absf(cp.x - x_m) > 10.0 or cp.z < 1994.0 or cp.z > 2020.0:
				continue
			var sc := absf(cp.x - x_m) + absf(cp.z - 2005.0) * 0.8 + absf(cp.y - y_m) * 0.2
			if cp.z > 2012.0:
				sc += 12.0
			if String(c.vehicle_kind) in ["truck", "police"]:
				sc -= 3.0
			if sc < best_score:
				best_score = sc
				best = c
		if best == null and _flow.has_method("closest_car_to"):
			best = _flow.closest_car_to(Vector3(x_m, y_m, 2016.0), 400.0, "feeder")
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
	_target_s = _routes["lower"].closest_s(Vector3(x_m, 62, 2016))
	_target_snap = true
	_update_target_group(0.0001)
	_update_platforms()
