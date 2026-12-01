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

const GAP_M := 8.0          # deck-edge gap inside a convoy
const ESCORT_LANE_M := 12.0
const CRUISE_LOWER := 16.0
const CRUISE_LOOP := 20.0
const BOARD_SPEED := 6.5
const BOARD_LIFT_M := 0.0

# ---------------------------------------------------------------- routes (m)
const LOWER_POINTS := [
	Vector3(-2200, 62, 2000), Vector3(-1600, 62, 2000), Vector3(-900, 62, 2000),
	Vector3(-300, 62, 2000), Vector3(300, 62, 2000), Vector3(560, 62.6, 2025),
	Vector3(660, 63.4, 2100), Vector3(700, 64, 2250), Vector3(720, 64, 2500),
	Vector3(725, 64, 2750), Vector3(740, 64, 2950), Vector3(730, 64, 3070),
	Vector3(700, 64, 3125), Vector3(675, 64, 3140), Vector3(650, 64, 3150),
]

const LOOP_POINTS := [
	Vector3(650, 64, 3150), Vector3(620, 64, 3170), Vector3(560, 64, 3205),
	Vector3(470, 64, 3235), Vector3(350, 64, 3250), Vector3(400, 64, 3380),
	Vector3(450, 64, 3500), Vector3(440, 64, 3750), Vector3(420, 64, 4000),
	Vector3(300, 64, 4180), Vector3(150, 64, 4300), Vector3(-50, 64, 4325),
	Vector3(-250, 64, 4330), Vector3(-400, 64, 4230), Vector3(-480, 64, 4100),
	Vector3(-470, 64, 3850), Vector3(-450, 64, 3600), Vector3(-420, 64, 3420),
	Vector3(-380, 64, 3280), Vector3(-500, 64, 3240), Vector3(-600, 64, 3210),
	Vector3(-660, 64, 3175), Vector3(-680, 64, 3140), Vector3(-660, 64, 3105),
	Vector3(-610, 64, 3085), Vector3(-300, 64, 3078), Vector3(0, 64, 3076),
	Vector3(300, 64, 3078), Vector3(610, 64, 3085), Vector3(660, 64, 3105),
	Vector3(680, 64, 3130), Vector3(670, 64, 3140),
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

const LOWER_AMBIENT_POINTS := [
	Vector3(-2200, 58, 1986), Vector3(-900, 58, 1986), Vector3(-300, 58, 1986),
	Vector3(300, 58, 1986), Vector3(590, 59, 2028), Vector3(690, 60, 2120),
	Vector3(700, 60, 2300), Vector3(690, 60, 2600), Vector3(660, 60, 2900),
	Vector3(610, 60, 3040), Vector3(560, 59, 3080), Vector3(500, 58, 3050),
	Vector3(450, 58, 2980), Vector3(430, 58, 2700), Vector3(440, 58, 2350),
	Vector3(400, 58, 2160), Vector3(300, 58, 2086), Vector3(-300, 58, 2086),
	Vector3(-900, 58, 2086), Vector3(-2200, 58, 2086), Vector3(-2300, 58, 2036),
]

@export var autostart := true
@export var ambient_enabled := true
@export var use_placeholder_vehicles := false
@export var auto_boarding := true
@export var near_vehicle_limit := 10

var paused := false

var _ctx := {}
var _built := false
var _time := 0.0
var _first_frame := true

var _routes := {}
var _cars: Array = []
var _convoy: Array = []
var _escorts: Array = []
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
var _last_player_car = null
var _last_ride_group := "convoy"
var _last_ride_time := -100.0
var _ride_group := "convoy"
var _engaged := false
var _frame_switch_frame := -1
var _checkpoint_timer := 0.0
var _checkpoint_keys := {}
var _boarding_grace := 0.0

var _ambient = null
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
	_routes["vertical"] = _make_path(VERTICAL_POINTS, true)
	_routes["lower_ambient"] = _make_path(LOWER_AMBIENT_POINTS, true)

	_boarding_start_s = _routes["lower"].closest_s(Vector3(-60, 62, 2000))
	_boarding_end_s = _routes["lower"].closest_s(Vector3(300, 62, 2000))

	_build_convoy()
	_build_ambient()

	_convoy_route = _routes["lower"]
	_convoy_route_kind = "lower"
	_convoy_s = _routes["lower"].closest_s(Vector3(-600, 62, 2000))
	_update_convoy(1.0 / 60.0)
	_convoy_frame_prev = _convoy_frame_curr
	for car in _convoy:
		car.prev_transform = car.curr_transform
	_update_platforms()
	if auto_boarding:
		prepare_boarding()
	print("[traffic] built: %d near cars, %d ambient, lower=%.0fm loop=%.0fm" % [
		_cars.size(), _ambient.get_instance_count() if _ambient != null else 0,
		_routes["lower"].total_length, _routes["loop"].total_length])


func _make_path(pts: Array, closed: bool) -> RefCounted:
	var p = TrafficPath.new()
	p.setup(pts, closed, 2.0)
	return p


func _build_convoy() -> void:
	var kinds := ["truck", "truck", "truck"]
	for kind in kinds:
		var car = _spawn_car(kind, "convoy")
		_convoy.append(car)
	_rebuild_convoy_slots()
	# Two escorts are part of the visible line from the start (C roof shot
	# shows six big cars).  spawn_escort_police() claims them for waves.
	for i in range(2):
		var car = _spawn_car("police", "convoy", 1.35)
		car.slot = Vector3(-ESCORT_LANE_M if i == 0 else ESCORT_LANE_M, 0.0, 23.0 if i == 0 else 45.0)
		car.set_engine(0.8)
		car.car_id = "escort_%d" % i
		car.set_meta("escort_prebuilt", true)
		car.set_meta("escort_claimed", false)
		_escorts.append(car)


func _rebuild_convoy_slots() -> void:
	var z := 0.0
	var prev_half := 0.0
	for i in range(_convoy.size()):
		var car = _convoy[i]
		if i == 0:
			z = 0.0
		else:
			z += prev_half + GAP_M + car.deck_half_m.y
		car.slot = Vector3(0.0, 0.0, z)
		prev_half = car.deck_half_m.y
	_escorts.clear()
	for car in _cars:
		if car.group == "convoy" and not _convoy.has(car):
			_escorts.append(car)


func _build_ambient() -> void:
	if not ambient_enabled:
		return
	_ambient = AmbientScript.new()
	_ambient.name = "FarTraffic"
	add_child(_ambient)
	var defs := [
		{"path": _routes["loop"], "count": 100, "lanes": [-15.0, 15.0], "y": 1.0, "speed": 19.0},
		{"path": _routes["parallel"], "count": 60, "lanes": [-4.0, 4.0], "y": 0.0, "speed": 22.0},
		{"path": _routes["vertical"], "count": 80, "lanes": [-4.5, 4.5], "y": 0.0, "speed": 24.0},
		{"path": _routes["lower_ambient"], "count": 40, "lanes": [-4.0, 4.0], "y": 0.0, "speed": 17.0},
	]
	_ambient.setup(defs, 7123)


func _spawn_car(kind: String, group: String, combat := 1.0) -> Node3D:
	if _cars.size() >= near_vehicle_limit:
		push_warning("[traffic] near vehicle limit %d exceeded (%s)" % [near_vehicle_limit, kind])
	var car = CarScript.new()
	car.combat_scale = combat
	car.name = "Car_%s_%d" % [kind, _target_serial + _escort_serial + _cars.size()]
	add_child(car)
	var scene := _vehicle_scene(kind)
	car.configure(kind, null if use_placeholder_vehicles else scene)
	car.group = group
	car.car_id = "%s_%d" % [group, _cars.size()]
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
	_time += dt
	_convoy_time += dt
	_update_player_state()
	_update_convoy(dt)
	_update_target_group(dt)
	_update_boarding(dt)
	_update_platforms()
	_update_ride_group()
	_update_checkpoint(dt)
	_update_phase_safety(dt)


# ================================================================== convoy
func _update_convoy(dt: float) -> void:
	_convoy_frame_prev = _convoy_frame_curr
	_boarding_lift = move_toward(_boarding_lift, _boarding_lift_target, 3.0 * dt)
	_convoy_speed = lerpf(_convoy_speed, _convoy_target_speed, 1.0 - exp(-2.4 * dt))
	_convoy_s += _convoy_speed * dt
	_advance_slots(dt)

	if _convoy_route_kind == "lower":
		var lower_len: float = _routes["lower"].total_length
		if _convoy_s >= lower_len:
			_convoy_s -= lower_len
			_convoy_route_kind = "loop"
			_convoy_route = _routes["loop"]
			_convoy_on_loop = true
			_convoy_target_speed = CRUISE_LOOP
			_blend_from = _convoy_frame_curr.basis
			_blend_t = 0.0
			_blend_dur = 1.0
			print("[traffic] convoy entered upper loop at t=%.1fs" % _time)
	if _convoy_route_kind == "loop":
		_convoy_s = fposmod(_convoy_s, _convoy_route.total_length)

	var sm: Dictionary = _convoy_route.sample_at(_convoy_s)
	var fwd: Vector3 = sm["tangent"]
	var basis := Basis.looking_at(fwd, Vector3.UP)
	var bank := clampf(-float(sm["curvature"]) * _convoy_speed * _convoy_speed * 0.010, -0.055, 0.055)
	basis = basis * Basis(Vector3(0, 0, 1), bank)
	var pitch := sin(_convoy_time * 1.9 + 0.6) * 0.0045
	basis = basis * Basis(Vector3(1, 0, 0), pitch)
	if _blend_t < _blend_dur:
		_blend_t += dt
		basis = _blend_from.slerp(basis, smoothstep(0.0, 1.0, _blend_t / _blend_dur))

	var bob := sin(_convoy_time * 1.7) * 0.10 + sin(_convoy_time * 4.1 + 0.9) * 0.035
	var origin: Vector3 = sm["pos"] + Vector3(0.0, bob + _boarding_lift, 0.0)
	_convoy_frame_curr = Transform3D(basis, origin * U)

	if _snap_frame or _first_frame:
		_convoy_frame_prev = _convoy_frame_curr
		_snap_frame = false

	for car in _convoy:
		_place_in_frame(car, _convoy_frame_prev, _convoy_frame_curr)
	for car in _escorts:
		if is_instance_valid(car) and car.visible:
			_place_in_frame(car, _convoy_frame_prev, _convoy_frame_curr)
	_first_frame = false
	if _target_spawn_pending and can_spawn_target():
		_target_spawn_pending = false
		spawn_target_car()


func _place_in_frame(car: Node3D, prev_frame: Transform3D, curr_frame: Transform3D) -> void:
	var slot_xf := Transform3D(Basis.IDENTITY, car.slot * U)
	var prev := prev_frame * slot_xf
	var curr := curr_frame * slot_xf
	car.set_motion(curr, prev)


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

	# Place the target and its final-wave satellites.
	var cars := [_target_car]
	for c in _target_wave:
		if is_instance_valid(c):
			cars.append(c)
	for i in range(cars.size()):
		var car: Node3D = cars[i]
		var rel: Vector3 = _target_rel_slots[i] if i < _target_rel_slots.size() else Vector3.ZERO
		if i > 0:
			var off: Vector3 = car.get_meta("approach_offset", Vector3.ZERO)
			if off.length_squared() > 0.0001:
				off = off.move_toward(Vector3.ZERO, 22.0 * dt)
				car.set_meta("approach_offset", off)
			rel += off
		var slot_xf := Transform3D(Basis.IDENTITY, rel * U)
		car.set_motion(_target_frame_curr * slot_xf, _target_frame_prev * slot_xf)


func _update_target_lane(dt: float) -> void:
	if _target_route_kind == "lower" and _target_s >= _routes["lower"].total_length:
		_target_s -= _routes["lower"].total_length
		_target_route_kind = "loop"
		_target_blend_from = _target_frame_curr.basis
		_target_blend_t = 0.0
		_target_blend_dur = 0.8
	if _target_route_kind == "loop":
		_target_s = fposmod(_target_s, _routes["loop"].total_length)
	var route = _routes["lower"] if _target_route_kind == "lower" else _routes["loop"]
	var speed := _convoy_speed
	if _target_route_kind == _convoy_route_kind:
		var length: float = route.total_length
		var desired := _convoy_s - _target_anchor_slot
		if route.closed:
			var gap := fposmod(desired - _target_s + length * 0.5, length) - length * 0.5
			speed = _convoy_speed + clampf(gap * 0.8, -3.0, 18.0)
		else:
			var gap2 := desired - _target_s
			speed = _convoy_speed + clampf(gap2 * 0.8, -3.0, 18.0)
	_target_s += speed * dt
	var sm: Dictionary = route.sample_at(_target_s)
	var basis := Basis.looking_at(sm["tangent"], Vector3.UP)
	var bank := clampf(-float(sm["curvature"]) * speed * speed * 0.010, -0.055, 0.055)
	basis = basis * Basis(Vector3(0, 0, 1), bank)
	if _target_blend_t < _target_blend_dur:
		_target_blend_t += dt
		basis = _target_blend_from.slerp(basis, smoothstep(0.0, 1.0, _target_blend_t / _target_blend_dur))
	var bob := sin(_convoy_time * 1.55 + 1.2) * 0.10
	var tan: Vector3 = sm["tangent"]
	var right := Vector3(-tan.z, 0.0, tan.x)
	if right.length_squared() > 1e-6:
		right = right.normalized()
	_target_frame_curr = Transform3D(basis, (sm["pos"] + right * _target_lane_m + Vector3(0, bob, 0)) * U)


func _update_target_return(dt: float) -> void:
	_update_target_lane(dt)
	var lane := _target_frame_curr
	_target_return_t += dt
	var w := smoothstep(0.0, 1.0, clampf(_target_return_t / _target_return_dur, 0.0, 1.0))
	_target_frame_curr = _target_return_from.interpolate_with(lane, w)
	if w >= 0.999:
		_target_state = "lane"
		_target_snap = true


func _update_target_high(dt: float) -> void:
	_target_s += 14.0 * dt
	var route: RefCounted = _routes["target"]
	_target_s = fposmod(_target_s, route.total_length)
	var sm: Dictionary = route.sample_at(_target_s)
	var basis := Basis.looking_at(sm["tangent"], Vector3.UP)
	var bank := clampf(-float(sm["curvature"]) * 196.0 * 0.010, -0.06, 0.06)
	basis = basis * Basis(Vector3(0, 0, 1), bank)
	if _target_blend_t < _target_blend_dur:
		_target_blend_t += dt
		basis = _target_blend_from.slerp(basis, smoothstep(0.0, 1.0, _target_blend_t / _target_blend_dur))
	var bob := sin(_convoy_time * 1.4 + 2.0) * 0.12
	var right := Vector3(-float(sm["tangent"].z), 0.0, float(sm["tangent"].x))
	if right.length_squared() > 1e-6:
		right = right.normalized()
	_target_frame_curr = Transform3D(basis, (sm["pos"] + right * _target_lane_m + Vector3(0, bob, 0)) * U)


func _update_target_transition(dt: float) -> void:
	_target_transition_t += dt
	var t := clampf(_target_transition_t / _target_transition_dur, 0.0, 1.0)
	var e := smoothstep(0.0, 1.0, t)
	var sm: Dictionary = _target_transition.sample_at(e * _target_transition.total_length)
	var basis := Basis.looking_at(sm["tangent"], Vector3.UP)
	basis = basis * Basis(Vector3(0, 0, 1), 0.035)
	_target_frame_curr = Transform3D(basis, sm["pos"] * U)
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
	var basis := Basis.looking_at(fwd, Vector3.UP)
	var bank := sin(_convoy_time * 0.8) * 0.02
	basis = basis * Basis(Vector3(0, 0, 1), bank)
	_target_frame_curr = Transform3D(basis, sm["pos"] * U)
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


func _update_boarding(dt: float) -> void:
	if not _boarding:
		return
	if _player_on_convoy():
		_on_boarded()
		return
	if _convoy_route_kind == "lower" and _convoy_s > _boarding_end_s:
		if not _player_near_convoy(140.0):
			_convoy_s = _boarding_start_s
			_snap_frame = true
			print("[traffic] boarding pass looped (player missed)")


func _update_phase_safety(dt: float) -> void:
	if _player_car == null or _player_car.group != "convoy":
		_boarding_grace = 0.0
		return
	_boarding_grace += dt
	if _boarding_grace < 0.4:
		return
	var level = _ctx.get("level")
	if level != null and level.has_method("current_phase") and level.has_method("set_phase"):
		if String(level.current_phase()) == "roof_c":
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
		car.set_engine(0.7)
	_checkpoint_keys.erase("river_wave")
	_checkpoint_timer = 0.0
	boarded.emit(_player_car)
	print("[traffic] player boarded convoy at t=%.1fs" % _time)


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
	_escort_serial += 1
	# Claim one of the pre-built escorts first (keeps the near-car budget).
	if vehicle_kind == "police":
		for pre in _escorts:
			if is_instance_valid(pre) and bool(pre.get_meta("escort_prebuilt", false)) \
					and not bool(pre.get_meta("escort_claimed", false)):
				pre.set_meta("escort_claimed", true)
				var target := Vector3(ESCORT_LANE_M * lane_sign, 0.0, 23.0)
				if _escort_serial % 2 == 0:
					target = Vector3(ESCORT_LANE_M * lane_sign, 0.0, 45.0)
				if placement == "behind":
					target = Vector3(0.0, 0.0, _convoy_end_z() + GAP_M + pre.deck_half_m.y)
				elif placement == "ahead":
					target = Vector3(0.0, 0.0, -(_convoy[0].deck_half_m.y + GAP_M + pre.deck_half_m.y))
				pre.set_meta("slot_target", target)
				pre.set_meta("slot_speed", 18.0)
				return pre
	var car = _spawn_car(vehicle_kind, "convoy", 1.35 if vehicle_kind == "police" else 1.0)
	var target_slot: Vector3
	if placement == "ahead":
		target_slot = Vector3(0.0, 0.0, -(_convoy[0].deck_half_m.y + GAP_M + car.deck_half_m.y))
		car.slot = target_slot + Vector3(0.0, 0.0, -150.0)
	elif placement == "behind":
		target_slot = Vector3(0.0, 0.0, _convoy_end_z() + GAP_M + car.deck_half_m.y)
		car.slot = target_slot + Vector3(0.0, 0.0, 150.0)
	else:
		var z := 23.0
		if _escort_serial % 2 == 0:
			z = 45.0
		target_slot = Vector3(ESCORT_LANE_M * lane_sign, 0.0, z)
		car.slot = target_slot + Vector3(0.0, 0.0, 150.0)
	car.set_meta("slot_target", target_slot)
	car.set_meta("slot_speed", 24.0)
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
		# The target must appear in the upper city (z > 3000 m), over the river
		# bend; auto-spawn once the convoy gets there.  Autotest can pass true.
		_target_spawn_pending = true
		print("[traffic] target spawn deferred until upper city (main z=%.0fm)" % get_main_car_z_m())
		return null
	var car = _spawn_car("police", "target", 1.35)
	car.is_target = true
	car.set_target(true)
	car.set_alert_color(Color(0.05, 0.35, 1.0))
	car.set_engine(0.85)
	car.car_id = "target"
	_target_car = car
	_target_wave.clear()
	_target_rel_slots = [Vector3.ZERO]
	_target_state = "lane"
	_target_route_kind = _convoy_route_kind
	# Spawn beside the player's current car (or the convoy leader): the target
	# is immediately jumpable, not a kilometre behind on the route.
	_target_anchor_slot = 0.0
	_target_lane_m = 12.0
	if _player_car != null and is_instance_valid(_player_car) and _player_car.group == "convoy":
		_target_anchor_slot = _player_car.slot.z
		if float(_player_car.slot.x) > 0.1:
			_target_lane_m = -12.0
	_target_s = maxf(0.0, _convoy_s - _target_anchor_slot)
	if _convoy_route_kind == "loop":
		_target_route_kind = "loop"
		_target_s = fposmod(_convoy_s - _target_anchor_slot, _routes["loop"].total_length)
	_target_snap = true
	_target_serial += 1
	_update_target_group(0.0001)
	target_spawned.emit(car)
	print("[traffic] target car spawned at s=%.0f (convoy s=%.0f, z=%.0fm)" % [
		_target_s, _convoy_s, get_main_car_z_m()])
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
	var cursor := 0.0
	var prev_half: float = _target_car.deck_half_m.y
	for i in range(3):
		var car = _spawn_car(kinds[i], "target")
		car.car_id = "wave_%d" % i
		car.enemy_plan = plans[i]
		car.set_meta("enemy_plan", plans[i])
		car.set_engine(0.9)
		cursor += prev_half + GAP_M + car.deck_half_m.y
		_target_rel_slots.append(Vector3(0.0, 0.0, cursor))
		_target_wave.append(car)
		prev_half = car.deck_half_m.y
	# Start them strung out behind; the target group closes the gap in ~5 s.
	for i in range(_target_wave.size()):
		var car: Node3D = _target_wave[i]
		car.set_meta("approach_offset", Vector3(0.0, 0.0, 120.0 + i * 12.0))
		car.set_meta("wave_approach", true)
	for car in _target_wave:
		car.group = "target"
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
		Vector3(0.0, 585.0, landing_m.z - 110.0),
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
	var central = _ctx.get("central")
	if central != null and is_instance_valid(central) and central.has_method("get_landing_transform"):
		var xf = central.get_landing_transform()
		if xf is Transform3D:
			return xf
	return Transform3D(Basis.IDENTITY, Vector3(0, 660, 5450) * U)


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
	_player_car = null
	_engaged = false
	var pos := _player_pos()
	if pos == Vector3.INF:
		return
	var best: Node3D = null
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if car.contains_point(pos, 0.7):
			if best == null or car.deck_transform().origin.y > best.deck_transform().origin.y:
				best = car
	_player_car = best
	if best != null:
		_last_player_car = best
		_engaged = true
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
	var best: Node3D = null
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if car.contains_point(pos, 0.7):
			if best == null or car.deck_transform().origin.y > best.deck_transform().origin.y:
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
	for car in _cars:
		if not is_instance_valid(car):
			continue
		if not car.visible:
			continue
		var xf: Transform3D = car.curr_transform
		_platforms.append({
			"c": xf.origin,
			"hx": car.deck_half.x,
			"hz": car.deck_half.y,
			"h": xf.origin.y,
			"car": car,
			"car_id": car.car_id,
			"combat_scale": car.combat_scale,
			"kind": car.vehicle_kind,
			"group": car.group,
			"target": car.is_target,
			"boarding": car.boarding,
		})


func get_safe_respawn(phase := "") -> Transform3D:
	if _player_car != null and is_instance_valid(_player_car):
		return _player_car.deck_transform()
	if _last_player_car != null and is_instance_valid(_last_player_car):
		return _last_player_car.deck_transform()
	if phase in ["ascent", "finish"] and _target_car != null and is_instance_valid(_target_car):
		return _target_car.deck_transform()
	if not _convoy.is_empty() and is_instance_valid(_convoy[0]):
		return _convoy[0].deck_transform()
	return Transform3D.IDENTITY


# ================================================================== checkpoints
func _update_checkpoint(dt: float) -> void:
	if _player_car == null or not is_instance_valid(_player_car):
		_checkpoint_timer = 0.0
		return
	_checkpoint_timer -= dt
	if _checkpoint_timer > 0.0:
		return
	_checkpoint_timer = 0.2
	var level = _ctx.get("level")
	if level == null or not level.has_method("set_checkpoint"):
		return
	var key := "river_wave"
	if level.has_method("current_phase"):
		var p := String(level.current_phase())
		if p in ["upper_waves", "target_appears", "ascent", "finish"]:
			key = p
	var xf: Transform3D = _player_car.deck_transform()
	if not _checkpoint_keys.has(key):
		_checkpoint_keys[key] = true
		level.set_checkpoint(key, xf)
	var cps = level.get("checkpoints")
	if cps is Dictionary:
		cps[key] = {"xf": xf}


# ================================================================== query
func get_convoy() -> Array:
	return _convoy.duplicate()


func get_escorts() -> Array:
	return _escorts.duplicate()


func get_all_cars() -> Array:
	return _cars.duplicate()


func get_main_car() -> Node3D:
	return _convoy[0] if not _convoy.is_empty() else null


func get_target_car() -> Node3D:
	return _target_car


func get_main_car_z_m() -> float:
	if _convoy.is_empty() or not is_instance_valid(_convoy[0]):
		return 0.0
	return _convoy[0].global_position.z / U


func is_in_upper_city() -> bool:
	return get_main_car_z_m() > 3000.0


func can_spawn_target() -> bool:
	return is_in_upper_city() and _convoy_on_loop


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
	_convoy_s = _routes["lower"].closest_s(Vector3(x_m, y_m, 2000.0))
	_snap_frame = true
	_update_convoy(0.0001)
	_update_platforms()


func debug_set_convoy_s(s: float, route := "lower") -> void:
	if not _built:
		return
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
