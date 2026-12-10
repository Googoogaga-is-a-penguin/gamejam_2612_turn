extends "res://src/game/enemy_base.gd"
## The elite duelist opens with one combo, then switches to melee pursuit.

const Units = preload("res://src/core/units.gd")
const HitMath = preload("res://src/core/hitgd.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const SimRng = preload("res://core/sim_rng.gd")
const SimEnemyCore = preload("res://core/sim_enemy_core.gd")
const CombatRig = preload("res://src/enemies/duelist/duelist_combat_rig.gd")
const Sequence = preload("res://src/enemies/duelist/duelist_sequence.gd")
const Pace = preload("res://src/enemies/duelist/duelist_pace.gd")
const Brace = preload("res://src/enemies/duelist/duelist_ground_brace.gd")
const Lunge = preload("res://src/enemies/duelist/duelist_lunge.gd")
const ReturnCut = preload("res://src/enemies/duelist/duelist_return_cut.gd")
const PursuitSweep = preload("res://src/enemies/duelist/duelist_pursuit_sweep.gd")
const Knockdown = preload("res://src/enemies/duelist/duelist_knockdown.gd")
const Wreckage = preload("res://src/enemies/duelist/duelist_wreckage.gd")
const MODEL_SCALE := 1.36
const BODY_RADIUS_SCALE := 0.78
const PACE_CENTER := Vector3(0.0, 0.0, 5.60)
const WAKE_RANGE := 20.0 / Units.M_PER_UNIT
const NORMAL_ATTACK_RATE := 2.0
const INTRO_PLANTED_AGE := Brace.CONTACT_TIME
const INTRO_HANDOFF_AGE := INTRO_PLANTED_AGE + 0.50
const ROUTED_STRIKE_REACH := 5.05
const STAIR_STRIKE_CLEARANCE := 2.85
const STAIR_MELEE_CLEARANCE := 3.05
const BLINK_PREFERRED_DIST := 5.4
const BLINK_MIN_DIST := 4.4
const BLINK_MAX_DIST := 6.2

enum Phase { PACING, SETTLING, OPENING, MELEE }

var sequence := Sequence.new()
var phase := Phase.PACING
var _normal_strike := 0
var _knockdown: Knockdown
var _wreckage: Wreckage
var _blade_impulse := Vector3.ZERO
var _blade_part := ""
var _blade_side := 0.0
var _pending_armor_break := false
var _break_point := Vector3.ZERO
var _pace_center := PACE_CENTER
var _cover: Array = []
var _bounds := AABB()
var _opening_pursuit := false
var _used_ground_motion := false
var _player_floor := Vector3.ZERO
var _fall_speed := 0.0
var _fall_horiz := Vector3.ZERO
var _airborne := false
var terrain_blade_step: Callable
var terrain_blade_reset: Callable
var _terrain_blocked_serial := -1
var zero_g_mode := false
var zero_g_vel := Vector3.ZERO
var _zg_opening_done := false
var _zg_opening_t := 0.0
var _zg_dash_dir := Vector3.FORWARD
var space_thruster: Node3D = null
var _blink_state := "idle"
var _blink_t := 0.0
var _blink_cd := 0.55
var _blink_stable_t := 0.0
var _blink_start := Vector3.ZERO
var _blink_dir := Vector3.FORWARD
var _blink_target_car: Node3D = null
var _blink_local_goal := Vector3.ZERO
var _blink_saved_ground_move: Callable
var _blink_saved_ground_sampler: Callable
var _blink_hover_vel := Vector3.ZERO
var _deck_synced_car: Node3D = null
var _deck_synced_xf := Transform3D.IDENTITY
var slot_idx: int = -1
var rng_state: int = 0x10E11571
var last_causal_action_id: int = 0
var last_causal_kind: StringName = &""
var _sim_state: Dictionary = {}
var _sim_env: Dictionary = {}
var _sim_peers: Array = []


func set_causal_hit(action_id: int, ckind: StringName) -> void:
	last_causal_action_id = action_id
	last_causal_kind = ckind


func setup_duelist(p_player: PlayerUnit, cover: Array, bounds := AABB(), spawn := Vector3.INF,
		health := 3.0, pace_yaw := 0.0) -> void:
	player = p_player
	kind = "duelist"
	display_name = "MX-03"
	weapon_name = "机甲格斗刀"
	max_hp = health
	hp = max_hp
	damage = 35.0
	scale_factor = MODEL_SCALE
	if rig == null:
		rig = CombatRig.new()
		rig.name = "Duelist"
		rig.scale = Vector3.ONE * MODEL_SCALE
		if level != null:
			rig.kerb = level.arena.get("kerb", Vector2(INF, 0.0))
		add_child(rig)
	rig.player_avoid_move = _avoid_player_ground
	if sequence.get_parent() == null:
		add_child(sequence)
	sequence.normal_attack_rate = NORMAL_ATTACK_RATE
	sequence.pace_yaw = pace_yaw
	var pace_center := PACE_CENTER
	if spawn.is_finite():
		var angle := Pace.START_ANGLE + pace_yaw
		pace_center = spawn - Vector3(sin(angle), 0, cos(angle)) * Pace.RADIUS
		rig.global_position = spawn
	_pace_center = pace_center
	_cover = cover
	_bounds = bounds
	sequence.setup(rig, pace_center, cover, bounds, Snd, func() -> float: return P.getf("audio.master"))
	if level != null and level.has_method("duelist_ground_move"):
		rig.ground_sampler = level.duelist_floor
		rig.attack_ground_move = level.duelist_ground_move
		rig.stair_lane = level.duelist_stair_lane
		rig.ground_support_normal = level.duelist_floor_normal
		sequence.can_strike_from = func(at: Vector3) -> bool: return level.duelist_can_strike(at, _player_floor)
		sequence.patrol.route_point = level.duelist_route_point
		sequence.patrol.ground_move = level.duelist_ground_move
		sequence.patrol.on_stairs = level.duelist_on_stairs
	_player_floor = player.rig.global_position
	sequence.advance_pacing(0.0, _focus(), false)


## 死亡演出是物理性的：碎甲剥成独立刚体、佩剑脱手、灯效被压低。
## 重建 rig 要 ~370ms（_ready 全量生成网格），所以重生做物理还原：
## 碎板挂回原父节点、碎片刚体销毁、灯效按基线重赋，关节姿态交给
## seek(0)+advance_pacing 逐帧重写（finish_pose 每帧把剑写回腕部）。
func _on_respawn() -> void:
	if terrain_blade_reset.is_valid():
		terrain_blade_reset.call()
	_terrain_blocked_serial = -1
	phase = Phase.PACING
	_opening_pursuit = false
	_used_ground_motion = false
	_fall_speed = 0.0
	_fall_horiz = Vector3.ZERO
	_airborne = false
	zero_g_vel = Vector3.ZERO
	_zg_opening_done = false
	_zg_opening_t = 0.0
	_blink_state = "idle"
	_blink_t = 0.0
	_blink_cd = 0.55
	_blink_stable_t = 0.0
	_blink_start = Vector3.ZERO
	_blink_dir = Vector3.FORWARD
	_blink_target_car = null
	_blink_local_goal = Vector3.ZERO
	_blink_hover_vel = Vector3.ZERO
	_deck_synced_car = null
	_deck_synced_xf = Transform3D.IDENTITY
	rng_state = SimRng.seed_for(0x10E11571, maxi(slot_idx, 0))
	last_causal_action_id = 0
	last_causal_kind = &""
	set_meta(&"deck_blink_active", false)
	if _blink_saved_ground_move.is_valid():
		rig.attack_ground_move = _blink_saved_ground_move
		_blink_saved_ground_move = Callable()
	if _blink_saved_ground_sampler.is_valid():
		rig.ground_sampler = _blink_saved_ground_sampler
		_blink_saved_ground_sampler = Callable()
	_player_floor = player.rig.global_position
	rig.cancel_strike()
	_normal_strike = 0
	_blade_impulse = Vector3.ZERO
	_blade_part = ""
	_blade_side = 0.0
	_pending_armor_break = false
	if _knockdown != null:
		_knockdown.restore()
		_knockdown = null
	if _wreckage != null:
		_wreckage.restore(rig)
		_wreckage = null
	rig.restore_power()
	sequence.seek(0.0, _focus())
	sequence.advance_pacing(0.0, _focus(), false)
	sequence.show()


func ground_position() -> Vector3:
	return rig.global_position


func uses_ground_motion() -> bool:
	return _used_ground_motion


func hit_parts() -> Array:
	return rig.hit_parts()


func center() -> Vector3:
	if rig != null and rig.has_method("body_bounding_sphere"):
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return bs["center"]
	return rig.torso.to_global(Vector3(0, 0.52, 0))


func mark_radius() -> float:
	if rig != null and rig.has_method("body_bounding_sphere"):
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return float(bs["radius"])
	return 2.8


func is_in_view(camera: Camera3D) -> bool:
	return rig.body_in_view(camera)


var _guard_broken := 0.0

func break_guard(_source: Vector3) -> void:
	_guard_broken = 1.2


func blocks_when_seen() -> bool:
	return _guard_broken <= 0.0


func body_radius() -> float:
	return BODY_RADIUS_SCALE * scale_factor


func body_height() -> float:
	if rig != null and rig.head != null:
		return maxf(3.0, (rig.head.global_position.y - rig.global_position.y) + 0.45 * scale_factor)
	return 4.4 * scale_factor


func constrain_player_motion(start: Vector3, goal: Vector3, radius: float, is_zero_g := false) -> Vector3:
	var min_dist := radius + body_radius()
	if is_zero_g:
		var up_off := Vector3.UP * 1.85
		return ActorSep.slide_around_3d(start + up_off, goal + up_off, center(), min_dist) - up_off
	var res := ActorSep.resolve_player_enemy_3d(start, goal, Vector3.ZERO,
		rig.global_position, body_radius(), body_height(), radius, false, 0.016)
	return res["pos"]


func push_aside(delta_xz: Vector3) -> Vector3:
	if not alive or zero_g_mode or rig == null or _airborne or _blink_state != "idle":
		return Vector3.ZERO
	var flat := Vector3(delta_xz.x, 0.0, delta_xz.z)
	if flat.length_squared() < 1e-8:
		return Vector3.ZERO
	var from: Vector3 = rig.global_position
	var desired := from + flat * 0.35
	var goal := desired
	if rig.attack_ground_move.is_valid():
		goal = rig.attack_ground_move.call(from, desired)
	elif sequence != null and sequence.patrol != null and sequence.patrol.ground_move.is_valid():
		goal = sequence.patrol.ground_move.call(from, desired)
	else:
		goal = HitMath.resolve_circles(desired, body_radius(), _cover, desired.y)
		if _bounds.size.length_squared() > 0.1:
			goal.x = clampf(goal.x, _bounds.position.x + 3.0, _bounds.end.x - 3.0)
			goal.z = clampf(goal.z, _bounds.position.z + 3.0, _bounds.end.z - 3.0)
	if has_meta(&"deck"):
		goal.y = rig.floor_height(goal, goal.y + 4.0)
	rig.global_position = goal
	if rig.get("_skeleton") != null:
		rig._skeleton.sync()
	return (goal - from).slide(Vector3.UP)


func _pack_duelist_peers() -> void:
	_sim_peers.clear()
	if level == null or not (level.get("enemies") is Array):
		return
	for other in level.get("enemies"):
		if other == self or not (other is Object):
			continue
		var pd := ActorSep.pack_live_enemy_peer_dict(other as Object)
		if not pd.is_empty():
			_sim_peers.append(pd)


func apply_separation_pos(desired_gp: Vector3) -> Vector3:
	if not alive or zero_g_mode or rig == null or _airborne or _blink_state != "idle":
		return ground_position()
	var from: Vector3 = rig.global_position
	var goal := Vector3(desired_gp.x, from.y, desired_gp.z)
	var my_car: Variant = get_meta(&"deck") if has_meta(&"deck") else null
	if my_car is Node3D and is_instance_valid(my_car):
		var c3 := my_car as Node3D
		var lim := _deck_usable_limits(c3)
		var lp: Vector3 = c3.global_transform.affine_inverse() * goal
		lp.x = clampf(lp.x, -float(lim["lim_x"]), float(lim["lim_x"]))
		lp.z = clampf(lp.z, -float(lim["lim_z"]), float(lim["lim_z"]))
		lp.y = 0.0
		goal = c3.global_transform * lp
	elif rig.attack_ground_move.is_valid():
		goal = rig.attack_ground_move.call(from, goal)
	elif sequence != null and sequence.patrol != null and sequence.patrol.ground_move.is_valid():
		goal = sequence.patrol.ground_move.call(from, goal)
	elif level != null and level.has_method("sentinel_ground_move"):
		goal = level.sentinel_ground_move(from, goal)
		goal.y = rig.floor_height(goal, goal.y + 0.65)
	else:
		goal = HitMath.resolve_circles(goal, body_radius(), _cover, goal.y)
		if _bounds.size.length_squared() > 0.1:
			goal.x = clampf(goal.x, _bounds.position.x + 2.2, _bounds.end.x - 2.2)
			goal.z = clampf(goal.z, _bounds.position.z + 2.2, _bounds.end.z - 2.2)
	if player != null and player.alive and player.rig != null:
		goal = ActorSep.constrain_enemy_from_player_xz(from, goal, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + body_radius(), rig.attack_ground_move)
	var delta := goal - from
	if delta.length_squared() > 1e-9:
		if my_car is Node3D and is_instance_valid(my_car) and get_parent() == my_car:
			position = (my_car as Node3D).global_transform.affine_inverse() * goal
			rig.position = Vector3.ZERO
		else:
			rig.global_position = goal
		sequence.shift_world_frame(delta)
		if rig.get("_skeleton") != null:
			rig._skeleton.sync()
	return rig.global_position


func _avoid_player_ground(from: Vector3, to: Vector3) -> Vector3:
	var safe := to
	if player != null and player.alive and player.rig != null:
		safe = ActorSep.constrain_enemy_from_player_xz(from, safe, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + body_radius())
	_pack_duelist_peers()
	if not _sim_peers.is_empty():
		var my_car_id := 0
		if has_meta(&"deck"):
			var dc = get_meta(&"deck")
			if dc is Object and is_instance_valid(dc):
				my_car_id = (dc as Object).get_instance_id()
		safe = ActorSep.constrain_enemy_from_peers_xz(get_instance_id(), slot_idx, from, safe,
			body_radius(), body_height(), _sim_peers, rig.attack_ground_move, my_car_id)
	return safe


func on_attack_blocked() -> void:
	if phase == Phase.PACING or phase == Phase.SETTLING:
		sequence.begin_guard()
	elif phase == Phase.MELEE and sequence.patrol.moving and sequence.normal_pose.is_empty() \
			and sequence.rebound_pose.is_empty():
		sequence.begin_guard()


func on_attack_parried(normal: Vector3) -> void:
	if phase == Phase.MELEE and _normal_strike == sequence.normal_move.STRIKES.size() - 1 \
			and sequence.begin_rebound(_focus(), normal):
		rig.cancel_strike()


func sync_deck_frame() -> Transform3D:
	if not has_meta(&"deck") or _blink_state != "idle":
		return Transform3D.IDENTITY
	var my_car: Variant = get_meta(&"deck", null)
	if my_car == null or not is_instance_valid(my_car):
		return Transform3D.IDENTITY
	if "curr_transform" in my_car and "prev_transform" in my_car:
		var curr_xf: Transform3D = my_car.curr_transform
		if _deck_synced_car == my_car and _deck_synced_xf.is_equal_approx(curr_xf):
			return Transform3D.IDENTITY
		var prev_xf: Transform3D = my_car.prev_transform
		_deck_synced_car = my_car
		_deck_synced_xf = curr_xf
		if prev_xf.is_equal_approx(curr_xf):
			return Transform3D.IDENTITY
		var frame_xf: Transform3D = curr_xf * prev_xf.affine_inverse()
		var yd := float(my_car.yaw_delta) if "yaw_delta" in my_car else 0.0
		sequence.shift_world_frame_xf(frame_xf, yd)
		return frame_xf
	return Transform3D.IDENTITY


func step(dt: float, ctx: Dictionary) -> void:
	_used_ground_motion = false
	if not alive:
		_guard_broken = maxf(0.0, _guard_broken - dt)
		if _blink_state != "idle":
			_abort_blink_cleanup(false)
		if _knockdown != null:
			_step_knockdown(dt, Fx.time_scale)
		return
	player = ctx.get("player")
	if not player.alive:
		_guard_broken = maxf(0.0, _guard_broken - dt)
		if _blink_state != "idle":
			_abort_blink_cleanup(true)
		sequence.sync_audio(true)
		return
	if zero_g_mode:
		_step_zero_g(dt)
		return
	_guard_broken = maxf(0.0, _guard_broken - dt)
	if has_meta(&"deck"):
		var frame_xf := Transform3D.IDENTITY
		var yd := 0.0
		if _blink_state == "idle":
			frame_xf = sync_deck_frame()
		else:
			_deck_synced_car = null
			if _blink_state == "slash" and get_meta(&"deck_blink_active", false):
				frame_xf = Transform3D(Basis.IDENTITY, _blink_hover_vel * dt)
			else:
				var my_car: Variant = get_meta(&"deck", null)
				if my_car != null and is_instance_valid(my_car):
					if "curr_transform" in my_car and "prev_transform" in my_car:
						var curr_xf: Transform3D = my_car.curr_transform
						var prev_xf: Transform3D = my_car.prev_transform
						if not prev_xf.is_equal_approx(curr_xf):
							frame_xf = curr_xf * prev_xf.affine_inverse()
					elif "step_delta" in my_car:
						frame_xf = Transform3D(Basis.IDENTITY, my_car.step_delta)
					if "yaw_delta" in my_car:
						yd = float(my_car.yaw_delta)
			sequence.shift_world_frame_xf(frame_xf, yd)
		if phase != Phase.MELEE:
			phase = Phase.MELEE
			sequence.time = Sequence.END
			if not sequence.patrol.active and sequence.normal_pose.is_empty():
				sequence.patrol.begin(rig, 0.08)
		if _step_deck_cross_car(dt, frame_xf):
			return
	if not _settle_on_ground(dt):
		return
	if player.rig.jump_state != "AIR":
		_player_floor = player.rig.global_position
	var previous_blade: Transform3D = rig.weapon_spin.global_transform
	var previous_root: Vector3 = rig.global_position
	sequence.show()
	match phase:
		Phase.PACING, Phase.SETTLING:
			var to_player: Vector3 = player.rig.global_position - rig.global_position
			if phase == Phase.PACING and to_player.slide(Vector3.UP).length() <= WAKE_RANGE:
				phase = Phase.SETTLING
			if sequence.advance_pacing(dt, _focus(), phase == Phase.SETTLING):
				phase = Phase.OPENING
		Phase.OPENING:
			if not _step_opening_route(dt):
				_step_opening(dt)
			if sequence.finished:
				phase = Phase.MELEE
		Phase.MELEE:
			_set_melee_route()
			_step_normal(dt)
			if has_meta(&"deck") and rig != null:
				rig.global_position.y = rig.floor_height(rig.global_position, rig.global_position.y + 4.0)
				if rig.body != null and rig.body.position.y < 0.55:
					rig.body.position.y = 0.55
			_used_ground_motion = rig.has_attack_lane(rig.global_position) or (sequence.patrol.ground_move.is_valid() \
				and sequence.normal_pose.is_empty() and not sequence.sprint_flashing \
				and sequence.sprint_windup < 0.0 and sequence.rebound_pose.is_empty())
	sequence.advance_guard(dt, _focus())
	var safe_pos := _avoid_player_ground(previous_root, rig.global_position)
	if not safe_pos.is_equal_approx(rig.global_position):
		if rig.attack_ground_move.is_valid():
			safe_pos = rig.attack_ground_move.call(previous_root, safe_pos)
		rig.global_position = safe_pos
		rig._skeleton.sync()
	if terrain_blade_step.is_valid():
		_finish_terrain_pose(previous_root, previous_blade, dt)


## Advance the real opening pose without running combat decisions or releasing the strike.
func step_scripted_intro(dt: float, settle: bool, brace_limit := INTRO_HANDOFF_AGE) -> float:
	_player_floor = player.rig.global_position
	if phase != Phase.OPENING:
		if settle:
			phase = Phase.SETTLING
		if sequence.advance_pacing(dt, _focus(), phase == Phase.SETTLING):
			phase = Phase.OPENING
		return 0.0
	var end := Pace.DURATION + INTRO_HANDOFF_AGE
	var available := Pace.DURATION + brace_limit - sequence.time
	var pose_dt := clampf(available, 0.0, dt)
	if pose_dt > 0.0:
		sequence.advance(pose_dt, _focus())
	sequence.sync_audio(brace_limit <= INTRO_PLANTED_AGE)
	if is_equal_approx(sequence.time, end):
		return 1.0
	return (sequence.time - Pace.DURATION) / INTRO_HANDOFF_AGE


func skip_scripted_intro() -> void:
	# Land the current step before applying the low charge pose.
	if phase != Phase.OPENING:
		step_scripted_intro(Pace.DURATION, true)
	step_scripted_intro(INTRO_HANDOFF_AGE, true)


func _settle_on_ground(dt: float) -> bool:
	if rig == null:
		return true
	if has_meta(&"deck") and not bool(get_meta(&"deck_blink_active", false)):
		rig.global_position.y = rig.floor_height(rig.global_position, rig.global_position.y + 4.0)
		_fall_speed = 0.0
		_fall_horiz = Vector3.ZERO
		_airborne = false
		return true
	var at: Vector3 = rig.global_position
	var floor_y: float = rig.floor_height(at, at.y + 0.55)
	if at.y > floor_y + 0.55:
		if not _airborne:
			_airborne = true
			_fall_speed = 0.0
			var fwd: Vector3 = (-rig.global_basis.z).slide(Vector3.UP)
			_fall_horiz = fwd.normalized() * 3.5 if fwd.length_squared() > 0.01 else Vector3.ZERO
			rig.cancel_strike()
		_fall_speed += P.getf("jump.gravity") * dt
		var next := at + _fall_horiz * dt
		next.y = maxf(floor_y, at.y - _fall_speed * dt)
		if level != null and level.has_method("position_clear"):
			var test_p := Vector3(next.x, at.y, next.z)
			if not level.position_clear(test_p, 1.75, false):
				next.x = at.x
				next.z = at.z
				_fall_horiz = Vector3.ZERO
		next = _avoid_player_ground(at, next)
		rig.global_position = next
		return false
	if _airborne:
		rig.global_position.y = floor_y
		_fall_speed = 0.0
		_fall_horiz = Vector3.ZERO
		_airborne = false
		if sequence.patrol.active:
			sequence.patrol.begin(rig, 0.10)
	return true


func _finish_terrain_pose(previous_root: Vector3, previous_blade: Transform3D, dt: float) -> void:
	if not _used_ground_motion:
		rig.global_position = rig.attack_step(previous_root, rig.global_position)
		_used_ground_motion = true
	var opening := phase == Phase.OPENING and sequence.time >= Sequence.ATTACK_AT and not _opening_pursuit
	var striking := opening or (phase == Phase.MELEE and not sequence.normal_pose.is_empty())
	var result: Dictionary = terrain_blade_step.call(rig, dt, swung_serial if striking else -1)
	if not result["impact"].is_empty():
		_terrain_blocked_serial = swung_serial
		var impact: Dictionary = result["impact"]
		sequence.play_sound("clang", impact["point"], {"gain": lerpf(0.44, 0.95, impact["strength"])})
		Fx.spark(impact["point"], impact["normal"], lerpf(0.4, 0.95, impact["strength"]))
	if result["recovering"] or (striking and _terrain_blocked_serial == swung_serial):
		sequence.break_terrain_trail()
	rig.use_terrain_sweep(previous_blade, result["was_recovering"] or
		(_terrain_blocked_serial == swung_serial and result["impact"].is_empty()))


func _step_opening_route(dt: float) -> bool:
	if not sequence.patrol.route_point.is_valid():
		return false
	if not _opening_pursuit:
		var charging := Sequence.ATTACK_AT - sequence.time
		if charging <= 0.0 or charging > dt or not sequence.dash.is_empty() \
			or not level.duelist_needs_route(rig.global_position, _player_floor):
			return false
		sequence.advance(charging, _focus())
		sequence.begin_routed_opening()
		sequence.sync_audio(true)
		_opening_pursuit = true
		dt -= charging
	_used_ground_motion = true
	var can_approach: bool = level.duelist_can_strike(rig.global_position, _player_floor)
	var gap: float = (rig.global_position - _player_floor).slide(Vector3.UP).length()
	var clearance := Lunge.TARGET_CLEARANCE if can_approach and gap < 12.0 else 0.0
	if gap < 12.0 and rig.has_attack_lane(rig.global_position) and rig.has_attack_lane(_player_floor):
		clearance = STAIR_STRIKE_CLEARANCE
	sequence.advance_routed_opening(dt, _focus(), _player_floor, clearance)
	if sequence.patrol.landed and player.rig.jump_state != "AIR" \
		and (rig.global_position - _player_floor).slide(Vector3.UP).length() <= ROUTED_STRIKE_REACH \
		and level.duelist_can_strike(rig.global_position, _player_floor):
		sequence.begin_routed_strike(_focus())
		_opening_pursuit = false
	return true


func _set_melee_route() -> void:
	if not sequence.patrol.route_point.is_valid():
		return
	var at: Vector3 = rig.global_position
	sequence.climbing = rig.has_attack_lane(at)
	sequence.seeking_level = not level.duelist_can_strike(at, _player_floor)
	var gap := (at - _player_floor).slide(Vector3.UP).length()
	sequence.stair_rush_ready = sequence.climbing and gap > Sequence.STAIR_SPRINT_MIN \
		and gap <= Sequence.STAIR_SPRINT_MAX and player.rig.jump_state != "AIR" \
		and level.duelist_can_rush(at, _player_floor, Sequence.STAIR_FLASH_CLEARANCE)
	sequence.patrol.route_goal = _player_floor if sequence.seeking_level or sequence.climbing else Vector3.INF
	sequence.patrol.route_clearance = STAIR_MELEE_CLEARANCE if sequence.climbing and not sequence.seeking_level else 0.0


func _step_opening(dt: float) -> void:
	var blade_before: Transform3D = rig.weapon_spin.global_transform
	var before := sequence.time - Sequence.ATTACK_AT
	var previous_end: Vector3 = sequence.dash.get("end", Vector3.INF)
	var previous_aim: float = sequence.dash.get("aim", INF)
	sequence.advance(dt, _focus())
	var after := sequence.time - Sequence.ATTACK_AT
	if before < 0.0 and after >= 0.0:
		swung_serial += 1
		if not sequence.dash.is_empty():
			rig.start_strike(sequence.dash, after)
	# A long frame can cross the first cut and the handoff. Resolve the first sweep before switching.
	if swung_serial == 1 and before >= Lunge.CUT_END and not sequence.return_pose.is_empty():
		swung_serial += 1
		rig.start_return(sequence.return_pose, after)
	elif before >= 0.0 and after < Lunge.DURATION and not sequence.dash.is_empty():
		var new_end: Vector3 = sequence.dash["end"]
		var new_aim: float = sequence.dash["aim"]
		if not previous_end.is_equal_approx(new_end) or not is_equal_approx(previous_aim, new_aim):
			rig.start_strike(sequence.dash, after)
	rig.update_strike(before, after, dt, blade_before)
	sequence.sync_audio(sequence.finished)


func _step_normal(dt: float) -> void:
	var blade_before: Transform3D = rig.weapon_spin.global_transform
	var serial := sequence.normal_serial
	var before := sequence.normal_time
	sequence.advance(dt, _focus())
	if sequence.normal_serial != serial:
		swung_serial += 1
		_normal_strike = 0
		before = 0.0
		rig.start_normal(sequence.normal_move, sequence.normal_pose, sequence.normal_time,
			sequence.normal_attack_rate, _normal_strike, sequence.normal_windup_extension)
	if not sequence.normal_pose.is_empty():
		var strikes: Array = sequence.normal_move.STRIKES
		var next := _normal_strike + 1
		# Resolve the current sweep before publishing the next hit serial.
		if next < strikes.size() and before >= strikes[_normal_strike].w and sequence.normal_time >= strikes[next].x:
			swung_serial += 1
			_normal_strike = next
			before = minf(before, strikes[next].z)
			rig.start_normal(sequence.normal_move, sequence.normal_pose, sequence.normal_time,
				sequence.normal_attack_rate, next, sequence.normal_windup_extension)
		rig.update_strike(before, sequence.normal_time, dt, blade_before)
	else:
		var end := Lunge.DURATION + ReturnCut.DURATION
		rig.update_strike(end, end, dt)


func hurt(amount: float, normal := Vector3.UP, _knock := 0.0) -> void:
	# Valid off-screen hits can weaken the opening, but cannot cancel the two cuts by killing the duelist.
	amount = SimEnemyCore.duelist_clamp_opening_damage(hp, max_hp, int(phase), amount)
	super.hurt(amount, normal, 0.0)


var _cut_point := Vector3.ZERO
var _cut_travel := Vector3.ZERO


func hurt_by_blade(amount: float, normal: Vector3, knock: float, travel: Vector3, contact: Dictionary) -> void:
	if player != null:
		var aid := int(player.get("active_action_id"))
		if aid > 0:
			set_causal_hit(aid, &"slash")
			set_meta(&"causal_action_id", aid)
			set_meta(&"causal_kind", &"slash")
	_blade_impulse = contact.get("force", travel if travel.slide(Vector3.UP).length_squared() > 0.001 else -normal)
	_blade_part = contact.get("part", "")
	_blade_side = contact.get("side", 0.0)
	_cut_point = contact.get("point", contact.get("blade_point", center()))
	_cut_travel = travel
	hurt(amount, normal, knock)
	if alive:
		_blade_impulse = Vector3.ZERO
		_blade_part = ""
		_blade_side = 0.0
		_cut_point = Vector3.ZERO
		_cut_travel = Vector3.ZERO


func die() -> void:
	if not alive:
		return
	alive = false
	rig.cancel_strike()
	sequence.sync_audio(true)
	sequence.hide()
	# 新物理死亡：DeathField 接手时走切割 ragdoll；旧 Knockdown/Wreckage
	# 演出保留但不再触发（重生兼容照旧）。
	var field: Object = level.get_meta(&"death_field") if level != null else null
	if field != null and not get_meta(&"death_done", false):
		set_meta(&"death_done", true)
		var travel := _cut_travel if _cut_travel.length_squared() > 0.001 \
			else _blade_impulse.slide(Vector3.UP)
		field.enemy_died(self, {"contact": _cut_point, "travel": travel})
	else:
		_knockdown = Knockdown.new()
		var path := {}
		var launch_dir := _blade_impulse.slide(Vector3.UP).normalized()
		if level != null and level.has_method("duelist_defeat_path") and not launch_dir.is_zero_approx():
			path = level.duelist_defeat_path(rig.global_position, launch_dir)
		_knockdown.begin(rig, _blade_impulse, path, _blade_part, _blade_side)
	if level != null:
		level.on_enemy_died(self)


func knockdown_landing_position() -> Vector3:
	return _knockdown.landing if _knockdown != null and _knockdown.launched else rig.global_position


func show_fatal_damage(point: Vector3) -> void:
	if alive or _knockdown == null or _pending_armor_break or _wreckage != null or _blade_part.is_empty():
		return
	_knockdown.capture_contact_pose(rig)
	_break_point = rig.to_local(point)
	_pending_armor_break = true


func advance_fatal_reaction(dt: float, rate: float) -> void:
	if not alive and _knockdown != null and rate > 0.0:
		_step_knockdown(dt, rate)


func _break_armor(rate: float) -> void:
	_pending_armor_break = false
	_wreckage = Wreckage.new()
	var point: Vector3 = rig.to_global(_break_point)
	if not _wreckage.begin(rig, point, _blade_impulse, _blade_part, _blade_side, rate):
		_wreckage = null
		return
	var source := _wreckage.breach.global_position
	sequence.play_sound("armor_snap", source, {"pos": source, "gain": 1.48, "prio": 5})


func _step_knockdown(dt: float, rate: float) -> void:
	var before := _knockdown.age
	_knockdown.advance(rig, dt, rate)
	var sound_time := Knockdown.HIT_LIFT_OFF if not _blade_part.is_empty() else 0.0
	if before <= sound_time and _knockdown.age > sound_time:
		sequence.play_sound("death", center(), {"gain": 0.62})
	if _wreckage != null:
		var previous := _wreckage.age
		_wreckage.step(dt, rate)
		for pulse: float in [0.082, 0.26, 0.51, 0.91]:
			if previous < pulse and _wreckage.age >= pulse:
				_short_circuit()
	elif _pending_armor_break and _knockdown.age >= Knockdown.ARMOR_RELEASE:
		_break_armor(rate)
	if _knockdown.body_contact_time == Knockdown.BODY_LAND and before < Knockdown.KNEEL and _knockdown.age >= Knockdown.KNEEL:
		var knee_contact: Vector3 = rig.legs[0]["knee"].global_position
		knee_contact.y = rig.global_position.y + 0.08
		sequence.play_sound("step", knee_contact, {"gain": 1.00, "rate": 0.84}, "knee_land")
		Fx.spark(knee_contact, -rig.global_basis.z, 0.35)
	if _knockdown.take_sword_impact(before):
		var contact: Vector3 = rig.weapon_root.global_position
		sequence.play_sound("clang", contact, {"gain": 0.86}, "sword_drop")
		Fx.spark(contact, Vector3.UP, 0.52)
	if before < _knockdown.body_contact_time and _knockdown.age >= _knockdown.body_contact_time:
		var shoulder_contact: Vector3 = rig.arms[0]["shoulder"].global_position
		shoulder_contact.y = rig.global_position.y + 0.12
		var power := 1.0 if _knockdown.launched else 0.62
		sequence.play_sound("hit", shoulder_contact, {"gain": 0.82 + power, "rate": 0.70}, "body_impact")
		Fx.spark(shoulder_contact, -rig.global_basis.x, power)
		Fx.shake(0.6 + power)


func _short_circuit() -> void:
	var housing: Node3D = _wreckage.breach
	var socket := housing.to_global(Vector3(0.05, -0.07, -0.11))
	var bend := housing.to_global(Vector3(-0.10, 0.03, -0.16))
	var wire := housing.to_global(Vector3(0.04, 0.13, -0.10))
	Fx.beam(socket, bend, 0.068, Color("bef5ff"), 0.06)
	Fx.beam(bend, wire, 0.049, Color("a2d9ff"), 0.06)
	Fx.spark(socket, -housing.global_basis.z, 0.62)


func pause_for_replay() -> void:
	sequence.sync_audio(true)
	sequence.hide()


func status_text() -> String:
	if not alive:
		return ""
	if sequence.guarding:
		return "架刀 · 格挡"
	if phase == Phase.PACING:
		return "侧身踱步 · 20 米内触发"
	if phase == Phase.SETTLING:
		return "落脚 · 准备蓄力"
	if not sequence.rebound_pose.is_empty():
		return "刀身回弹 · 收势"
	if sequence.sprint_flashing:
		return "闪进 · 冲刺斩"
	if sequence.sprint_windup >= 0.0:
		return "出刀预备 · 冲刺斩"
	if not sequence.normal_pose.is_empty():
		if sequence.normal_time < sequence.normal_move.WINDUP_END:
			return "出刀预备 · " + sequence.normal_move.DISPLAY_NAME
		if sequence.normal_move == PursuitSweep and sequence.normal_time < PursuitSweep.SECOND_WINDUP:
			return "追击 · 直刺"
		return "普通攻击 · " + sequence.normal_move.DISPLAY_NAME
	if sequence.patrol.active:
		return sequence.patrol.motion_label()
	if sequence.time >= Sequence.RETURN_AT + ReturnCut.TRAIL_START:
		return "第二刀 · 斜落回斩"
	if sequence.time >= Sequence.RETURN_AT:
		return "换重心 · 回斩预备"
	if sequence.time >= Sequence.ATTACK_AT:
		return "闪进斜斩"
	if sequence.time >= Pace.DURATION + Brace.CONTACT_TIME:
		return "低位蓄力 · 核心锁定"
	return "低位撑地"


func _focus() -> Vector3:
	return player.rig.global_position + Vector3.UP * P.getf("cam.first_height")


func _step_zero_g(dt: float) -> void:
	_player_floor = player.rig.global_position
	sequence.show()
	var saved_pos: Vector3 = rig.global_position
	var center_off: Vector3 = center() - saved_pos
	var in_normal := _zg_opening_done and not sequence.normal_pose.is_empty()
	if in_normal:
		_step_normal(dt)

	var pvel: Vector3 = player.zero_g_velocity if player.get("zero_g_velocity") != null else Vector3.ZERO
	var cur_move_name := "pursuit_sweep" if sequence.normal_move == PursuitSweep else "double_cut"
	var cur_windup: float = float(sequence.normal_move.WINDUP_END) if sequence.normal_move != null else 0.30

	_pack_duelist_peers()
	_sim_state["id"] = get_instance_id()
	_sim_state["slot_idx"] = slot_idx
	_sim_state["pos"] = saved_pos
	_sim_state["vel"] = zero_g_vel
	_sim_state["yaw"] = rig.rotation.y
	_sim_state["zero_g_mode"] = true
	_sim_state["zero_g_vel"] = zero_g_vel
	_sim_state["guard_broken"] = _guard_broken
	_sim_state["phase"] = int(phase)
	_sim_state["zg_opening_done"] = _zg_opening_done
	_sim_state["zg_opening_t"] = _zg_opening_t
	_sim_state["zg_dash_dir"] = _zg_dash_dir
	_sim_state["duel_normal_active"] = in_normal
	_sim_state["duel_normal_move"] = cur_move_name
	_sim_state["duel_normal_time"] = float(sequence.normal_time)
	_sim_state["duel_normal_windup"] = cur_windup
	_sim_state["duel_normal_rate"] = float(sequence.normal_attack_rate)
	_sim_state["duel_normal_ext"] = float(sequence.normal_windup_extension)
	_sim_state["normal_strike"] = _normal_strike
	_sim_state["swung_serial"] = swung_serial
	_sim_state["clip"] = "slash" if in_normal else ""
	_sim_state["clip_time"] = float(sequence.normal_time) if in_normal else 0.0

	_sim_env["player_alive"] = player.alive
	_sim_env["player_pos"] = player.rig.global_position
	_sim_env["player_vel"] = pvel
	_sim_env["body_radius"] = body_radius()
	_sim_env["body_height"] = body_height()
	_sim_env["center_offset"] = center_off
	_sim_env["other_enemies"] = _sim_peers
	_sim_env["advance_clip"] = false

	var ev := SimEnemyCore.step_mech_duelist(_sim_state, _sim_env, dt)

	_guard_broken = float(_sim_state["guard_broken"])
	phase = int(_sim_state["phase"]) as Phase
	_zg_opening_done = bool(_sim_state["zg_opening_done"])
	_zg_opening_t = float(_sim_state["zg_opening_t"])
	_zg_dash_dir = _sim_state["zg_dash_dir"] as Vector3
	zero_g_vel = _sim_state["zero_g_vel"] as Vector3
	swung_serial = int(_sim_state["swung_serial"])
	var new_zg_pos: Vector3 = _sim_state["pos"] as Vector3
	var zg_delta: Vector3 = new_zg_pos - (rig.global_position as Vector3)
	rig.global_position = new_zg_pos
	if in_normal and zg_delta.length_squared() > 1e-8:
		sequence.shift_world_frame(zg_delta)
	rig.rotation.y = float(_sim_state["yaw"])

	if ev.has("sfx"):
		for s_it in ev["sfx"]:
			var sd: Dictionary = s_it as Dictionary
			var opts := {"gain": float(sd.get("gain", 1.0))}
			if sd.has("rate"):
				opts["rate"] = float(sd["rate"])
			Snd.play_at(String(sd["cue"]), sd["pos"] as Vector3, opts)
	if ev.has("begin_normal"):
		var bn: Dictionary = ev["begin_normal"] as Dictionary
		var s_idx := int(bn.get("strike_idx", 0))
		sequence.begin_normal(_focus(), s_idx)
		if bool(bn.get("advance_strike", false)):
			_normal_strike = (s_idx + 1) % maxi(1, sequence.normal_move.STRIKES.size())
		else:
			_normal_strike = s_idx
	sequence.advance_guard(dt, _focus())
	var accel: Vector3 = ev.get("zero_g_accel", Vector3.ZERO) as Vector3
	if space_thruster != null and is_instance_valid(space_thruster):
		space_thruster.update_thrust(accel, dt)


func _face_world_xz(to_target: Vector3, rate := INF) -> void:
	var flat := to_target.slide(Vector3.UP)
	if flat.length_squared() < 1e-5:
		return
	var yaw := atan2(-flat.x, -flat.z)
	var target_basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * MODEL_SCALE)
	if is_finite(rate):
		rig.global_basis = rig.global_basis.orthonormalized().slerp(target_basis.orthonormalized(), clampf(rate, 0.0, 1.0)).scaled(Vector3.ONE * MODEL_SCALE)
	else:
		rig.global_basis = target_basis


func _deck_usable_limits(car: Node3D) -> Dictionary:
	var half: Vector2 = car.get("deck_half") if (car.get("deck_half") is Vector2) else Vector2(1.9, 1.1) / Units.M_PER_UNIT
	var raw_margin := float(get_meta(&"home_deck_margin", get_meta(&"deck_margin", 1.1 / Units.M_PER_UNIT)))
	var mx := minf(raw_margin, half.x * 0.35)
	var mz := minf(raw_margin, half.y * 0.25)
	return {
		"half": half, "mx": mx, "mz": mz,
		"lim_x": maxf(half.x - mx, 0.0),
		"lim_z": maxf(half.y - mz, 0.0),
	}


func _choose_car_landing_local(p_car: Node3D, from_world: Vector3) -> Vector3:
	if p_car == null or not is_instance_valid(p_car) or player == null or player.rig == null:
		return Vector3.ZERO
	var lim := _deck_usable_limits(p_car)
	var lim_x: float = float(lim["lim_x"])
	var lim_z: float = float(lim["lim_z"])
	var inv: Transform3D = p_car.global_transform.affine_inverse()
	var p_local: Vector3 = inv * player.rig.global_position
	var p2 := Vector2(p_local.x, p_local.z)
	var from_local: Vector3 = inv * from_world
	var approach2 := Vector2(from_local.x - p2.x, from_local.z - p2.y)
	if approach2.length_squared() < 1e-4:
		approach2 = Vector2(0.0, -1.0)
	else:
		approach2 = approach2.normalized()
	var p_fwd_w: Vector3 = (-player.rig.global_basis.z).slide(Vector3.UP)
	var p_fwd_l: Vector3 = inv.basis * p_fwd_w
	var view2 := Vector2(p_fwd_l.x, p_fwd_l.z)
	view2 = view2.normalized() if view2.length_squared() > 1e-4 else Vector2(0.0, -1.0)

	var cands: Array[Vector2] = [
		p2 + approach2 * BLINK_PREFERRED_DIST,
		Vector2(p2.x, p2.y - BLINK_PREFERRED_DIST),
		Vector2(p2.x, p2.y + BLINK_PREFERRED_DIST),
		Vector2(0.0, -lim_z),
		Vector2(0.0, lim_z),
		Vector2(p2.x, -lim_z),
		Vector2(p2.x, lim_z),
		Vector2(p2.x - BLINK_PREFERRED_DIST, p2.y),
		Vector2(p2.x + BLINK_PREFERRED_DIST, p2.y),
		Vector2(-lim_x, p2.y),
		Vector2(lim_x, p2.y),
		Vector2(-lim_x, -lim_z),
		Vector2(lim_x, -lim_z),
		Vector2(-lim_x, lim_z),
		Vector2(lim_x, lim_z),
	]
	for i in 12:
		var ang := TAU * float(i) / 12.0
		cands.append(p2 + Vector2(cos(ang), sin(ang)) * BLINK_PREFERRED_DIST)

	var deck_peers: Array[Vector3] = []
	if level != null and level.get("enemies") is Array:
		for other in level.get("enemies"):
			if other == self or not (other is Object) or not is_instance_valid(other):
				continue
			var sh_c := ActorSep.live_enemy_collision_shape(other as Object)
			if not bool(sh_c.get("active", false)) or sh_c.get("car") != p_car:
				continue
			var olp: Vector3 = inv * (sh_c["pos"] as Vector3)
			deck_peers.append(Vector3(olp.x, float(sh_c["r"]), olp.z))
	var best_c := Vector2(0.0, -lim_z if p2.y >= 0.0 else lim_z)
	var best_score := -INF
	for raw_c in cands:
		var c := Vector2(clampf(raw_c.x, -lim_x, lim_x), clampf(raw_c.y, -lim_z, lim_z))
		var peer_pen := 0.0
		for dp in deck_peers:
			var req_dp := body_radius() + dp.y + 0.20
			var d_dp := c.distance_to(Vector2(dp.x, dp.z))
			if d_dp < req_dp:
				peer_pen += (req_dp - d_dp) * 80.0
		var off := c - p2
		var d := off.length()
		var dir2 := off / d if d > 1e-4 else approach2
		var align_approach := dir2.dot(approach2)
		var align_view := dir2.dot(view2)
		var score := 0.0
		if d >= BLINK_MIN_DIST and d <= BLINK_MAX_DIST:
			score = 100.0 - absf(d - BLINK_PREFERRED_DIST) * 6.0 + align_approach * 2.5 + align_view * 2.0
			if lim_x > 0.1:
				score -= (absf(c.x) / lim_x) * 0.6
		elif d > BLINK_MAX_DIST:
			score = 60.0 - (d - BLINK_MAX_DIST) * 4.0 + align_approach * 1.5 + align_view * 1.5
		else:
			score = d * 12.0 + align_approach * 0.5 + align_view * 0.5
		score -= peer_pen
		if score > best_score:
			best_score = score
			best_c = c
	return Vector3(best_c.x, 0.0, best_c.y)


func _rebind_to_car(car: Node3D) -> void:
	if car == null or not is_instance_valid(car) or rig == null:
		return
	var world_pos: Vector3 = rig.global_position
	var world_basis: Basis = rig.global_basis
	if get_parent() != car:
		reparent(car, true)
	var inv: Transform3D = car.global_transform.affine_inverse()
	var local_p: Vector3 = inv * world_pos
	var lim := _deck_usable_limits(car)
	var half: Vector2 = lim["half"]
	var mx: float = float(lim["mx"])
	var mz: float = float(lim["mz"])
	var lim_x: float = float(lim["lim_x"])
	var lim_z: float = float(lim["lim_z"])
	local_p.x = clampf(local_p.x, -lim_x, lim_x)
	local_p.z = clampf(local_p.z, -lim_z, lim_z)
	local_p.y = 0.0
	if player != null and player.alive and player.rig != null:
		var p_local: Vector3 = inv * player.rig.global_position
		var off2 := Vector2(local_p.x - p_local.x, local_p.z - p_local.z)
		var min_sep := ActorSep.PLAYER_RADIUS + body_radius() + 0.45
		if off2.length() < min_sep:
			local_p = _choose_car_landing_local(car, world_pos)
	position = local_p
	rig.position = Vector3.ZERO
	rig.global_basis = world_basis
	set_meta(&"deck", car)
	set_meta(&"deck_half", half)
	set_meta(&"deck_margin", minf(mx, mz))
	set_meta(&"deck_blink_active", false)
	_deck_synced_car = car
	_deck_synced_xf = car.curr_transform if "curr_transform" in car else car.global_transform
	var floor_cb := func(at: Vector3, _ceiling: float = INF) -> float:
		if not is_instance_valid(car):
			return at.y
		var l: Vector3 = car.global_transform.affine_inverse() * at
		return (car.global_transform * Vector3(l.x, 0.0, l.z)).y
	var move_cb := func(_from: Vector3, to: Vector3) -> Vector3:
		if not is_instance_valid(car):
			return to
		var l: Vector3 = car.global_transform.affine_inverse() * to
		l.x = clampf(l.x, -lim_x, lim_x)
		l.z = clampf(l.z, -lim_z, lim_z)
		l.y = 0.0
		return car.global_transform * l
	rig.ground_sampler = floor_cb
	rig.attack_ground_move = move_cb
	sequence.patrol.ground_move = move_cb
	_blink_saved_ground_move = Callable()
	_blink_saved_ground_sampler = Callable()
	var wpos: Vector3 = car.global_transform * local_p
	sequence.center = wpos
	_pace_center = wpos
	sequence.patrol.reset()


func _is_cross_car_jump_ready(my_car: Node3D, p_car: Node3D, dist_u: float) -> bool:
	if my_car == null or not is_instance_valid(my_car):
		return false
	if p_car == null or not is_instance_valid(p_car) or p_car == my_car:
		return false
	if not bool(my_car.get_meta("docked", false)):
		return false
	if bool(my_car.get_meta("retiring_escort", false)) or bool(my_car.get_meta("retiring_wave", false)):
		return false
	if dist_u > 26.0 / Units.M_PER_UNIT:
		return false
	var my_xf: Transform3D = my_car.curr_transform if "curr_transform" in my_car else my_car.global_transform
	var p_xf: Transform3D = p_car.curr_transform if "curr_transform" in p_car else p_car.global_transform
	if absf(my_xf.origin.y - p_xf.origin.y) * Units.M_PER_UNIT > 3.2:
		return false
	var my_v: Vector3 = my_car.world_velocity if "world_velocity" in my_car else Vector3.ZERO
	var p_v: Vector3 = p_car.world_velocity if "world_velocity" in p_car else Vector3.ZERO
	var rel_v_m := (my_v - p_v) * Units.M_PER_UNIT
	if Vector2(rel_v_m.x, rel_v_m.z).length() > 4.5 or absf(rel_v_m.y) > 2.0:
		return false
	if "yaw_delta" in my_car and absf(float(my_car.yaw_delta)) > 0.04:
		return false
	return true


func _abort_blink_cleanup(return_to_spawn := false) -> void:
	visible = true
	if rig != null and is_instance_valid(rig):
		rig.visible = true
		rig.set_charge_state(-1.0)
		if rig.body != null:
			rig.body.position.y = float(rig.HIP_HEIGHT)
		if _blink_saved_ground_move.is_valid():
			rig.attack_ground_move = _blink_saved_ground_move
		if _blink_saved_ground_sampler.is_valid():
			rig.ground_sampler = _blink_saved_ground_sampler
		if return_to_spawn:
			rig.cancel_strike()
	_blink_saved_ground_move = Callable()
	_blink_saved_ground_sampler = Callable()
	set_meta(&"deck_blink_active", false)
	if return_to_spawn:
		if sequence != null:
			sequence.normal_pose.clear()
		if has_meta(&"spawn_local"):
			position = get_meta(&"spawn_local")
		if rig != null and is_instance_valid(rig):
			rig.position = Vector3.ZERO
	_blink_state = "idle"
	_blink_t = 0.0
	_blink_stable_t = 0.0
	_blink_target_car = null
	_blink_cd = 1.45


func _step_deck_cross_car(dt: float, frame_xf := Transform3D.IDENTITY) -> bool:
	var my_car: Node3D = get_meta(&"deck", null)
	var p_car: Node3D = player.get("riding_car") if "riding_car" in player else null
	if my_car == null or not is_instance_valid(my_car):
		if _blink_state != "idle":
			if p_car != null and is_instance_valid(p_car):
				_rebind_to_car(p_car)
			_abort_blink_cleanup(false)
		return false
	var same_car := (p_car != null and is_instance_valid(p_car) and p_car == my_car)
	var p_pos: Vector3 = player.rig.global_position
	var fighting: bool = level != null and level.state == "fight"

	if _blink_state == "idle":
		if same_car:
			_blink_stable_t = 0.0
			set_meta(&"deck_blink_active", false)
			if not sequence.patrol.active and sequence.normal_pose.is_empty():
				sequence.patrol.begin(rig, 0.06)
			return false
		# Keep footing on deck while player is on another car or airborne; stop edge pacing.
		sequence.patrol.reset()
		rig.global_position.y = rig.floor_height(rig.global_position, rig.global_position.y + 4.0)
		_face_world_xz(p_pos - rig.global_position, 1.0 - exp(-9.0 * dt))
		sequence.show()
		sequence.advance_guard(dt, _focus())
		_blink_cd = maxf(0.0, _blink_cd - dt)
		var dist: float = (p_pos - (rig.global_position as Vector3)).length()
		if fighting and _is_cross_car_jump_ready(my_car, p_car, dist):
			_blink_stable_t += dt
		else:
			_blink_stable_t = maxf(0.0, _blink_stable_t - dt * 2.0)
		if fighting and _blink_stable_t >= 0.75 and _blink_cd <= 0.0:
			_blink_stable_t = 0.0
			_blink_state = "charge"
			_blink_t = 0.0
			_blink_target_car = p_car if (p_car != null and is_instance_valid(p_car)) else null
			rig.cancel_strike()
			Fx.impact_ring(rig.global_position + Vector3.UP * 1.4, 2.2, 1.3)
			sequence.play_sound("step", rig.global_position, {"gain": 0.9, "rate": 0.85})
			Snd.play_at("ping", center(), {"gain": 0.85, "rate": 0.85})
		return true

	const CHARGE_DUR := 0.72
	const CHARGE_HARD_TIMEOUT := 1.25
	const DASH_DUR := 0.16
	const DASH_HARD_TIMEOUT := 0.45
	const SLASH_MAX_DUR := 1.15
	var step_dt := maxf(dt, 1.0 / 120.0)
	if _blink_state == "charge":
		# 一旦进入瞬移蓄力，即使两车不再相对静止或脱离 dock 也不再中途打断；
		# 仅当玩家已跳到决斗者自己所在车顶时才直接取消蓄力转入同车近战。
		if same_car:
			_abort_blink_cleanup(false)
			return false
		if p_car != null and is_instance_valid(p_car) and p_car.visible and p_car != my_car:
			_blink_target_car = p_car
		_blink_t += step_dt
		if _blink_t >= CHARGE_HARD_TIMEOUT:
			_abort_blink_cleanup(true)
			return false
		rig.global_position.y = rig.floor_height(rig.global_position, rig.global_position.y + 4.0)
		_face_world_xz(p_pos - rig.global_position, 1.0 - exp(-12.0 * dt))
		var u := clampf(_blink_t / CHARGE_DUR, 0.0, 1.0)
		var focus := _focus()
		if rig.body != null:
			var hip_h: float = float(rig.HIP_HEIGHT)
			rig.body.position.y = lerpf(hip_h, hip_h - 0.30, smoothstep(0.0, 0.60, u))
		rig.set_charge_state(lerpf(0.9, 2.0, u), 0.0, 1.0)
		sequence.advance_guard(dt, focus)
		if _blink_t >= CHARGE_DUR:
			_blink_state = "dash"
			_blink_t = 0.0
			if rig.body != null:
				rig.body.position.y = float(rig.HIP_HEIGHT)
			set_meta(&"deck_blink_active", true)
			_blink_saved_ground_move = rig.attack_ground_move
			_blink_saved_ground_sampler = rig.ground_sampler
			rig.attack_ground_move = Callable()
			rig.ground_sampler = Callable()
			_blink_start = rig.global_position
			var dir_xz: Vector3 = ((rig.global_position as Vector3) - p_pos).slide(Vector3.UP)
			if dir_xz.length_squared() < 0.04:
				dir_xz = (-player.rig.global_basis.z).slide(Vector3.UP)
			if dir_xz.length_squared() < 0.04:
				dir_xz = Vector3.FORWARD
			_blink_dir = dir_xz.normalized()
			var dst_car0: Node3D = p_car if (p_car != null and is_instance_valid(p_car) and p_car.visible) \
				else (_blink_target_car if (_blink_target_car != null and is_instance_valid(_blink_target_car) and _blink_target_car.visible) else null)
			_blink_target_car = dst_car0
			_blink_local_goal = _choose_car_landing_local(dst_car0, _blink_start) if dst_car0 != null else Vector3.ZERO
			Fx.spark(center(), -_blink_dir, 1.6)
			Snd.play_at("swing_heavy", center(), {"gain": 0.95, "rate": 1.15})
		return true

	if _blink_state == "dash":
		_blink_t += step_dt
		if not frame_xf.is_equal_approx(Transform3D.IDENTITY):
			_blink_start = frame_xf * _blink_start
		var u := clampf(_blink_t / DASH_DUR, 0.0, 1.0)
		var ease_u := 1.0 - pow(1.0 - u, 3.0)
		var dst_car: Node3D = p_car if (p_car != null and is_instance_valid(p_car) and p_car.visible) \
			else (_blink_target_car if (_blink_target_car != null and is_instance_valid(_blink_target_car) and _blink_target_car.visible) else null)
		var goal := p_pos + _blink_dir * BLINK_PREFERRED_DIST
		if dst_car != null and is_instance_valid(dst_car):
			var need_rechoose := _blink_target_car != dst_car
			if not need_rechoose:
				var cand_w: Vector3 = dst_car.global_transform * _blink_local_goal
				var min_keep := minf(BLINK_MIN_DIST * 0.80, ActorSep.PLAYER_RADIUS + body_radius() + 0.55)
				if (cand_w - p_pos).slide(Vector3.UP).length() < min_keep:
					need_rechoose = true
			if need_rechoose:
				_blink_target_car = dst_car
				_blink_local_goal = _choose_car_landing_local(dst_car, rig.global_position)
			goal = dst_car.global_transform * _blink_local_goal
		var prev_p: Vector3 = rig.global_position
		var cur_p := _blink_start.lerp(goal, ease_u)
		cur_p = _avoid_player_ground(prev_p, cur_p)
		rig.global_position = cur_p
		_face_world_xz(p_pos - cur_p)
		if prev_p.distance_squared_to(cur_p) > 0.01:
			Fx.beam(prev_p + Vector3.UP * 1.6, cur_p + Vector3.UP * 1.6, 0.14, Color(0.55, 0.85, 1.0), 0.12)
		if u >= 1.0 or _blink_t >= DASH_HARD_TIMEOUT:
			goal = _avoid_player_ground(prev_p, goal)
			rig.global_position = goal
			_face_world_xz(p_pos - goal)
			_player_floor = p_pos
			rig.set_charge_state(-1.0)
			if rig.body != null:
				rig.body.position.y = float(rig.HIP_HEIGHT)
			swung_serial += 1
			_normal_strike = 0
			if dst_car != null and is_instance_valid(dst_car) and dst_car.visible:
				_rebind_to_car(dst_car)
				_face_world_xz(p_pos - rig.global_position)
				phase = Phase.MELEE
				sequence.begin_cross_car_slash(_focus())
				rig.start_normal(sequence.normal_move, sequence.normal_pose, sequence.normal_time,
					sequence.normal_attack_rate, _normal_strike, sequence.normal_windup_extension)
				_blink_state = "idle"
				_blink_t = 0.0
				_blink_target_car = null
				_blink_cd = 1.45
			else:
				_blink_hover_vel = player.frame_velocity if "frame_velocity" in player else Vector3.ZERO
				phase = Phase.MELEE
				sequence.begin_cross_car_slash(_focus())
				rig.start_normal(sequence.normal_move, sequence.normal_pose, sequence.normal_time,
					sequence.normal_attack_rate, _normal_strike, sequence.normal_windup_extension)
				_blink_state = "slash"
				_blink_target_car = null
				_blink_t = 0.0
		return true

	if _blink_state == "slash":
		_blink_t += step_dt
		var prev_slash_p: Vector3 = rig.global_position
		var next_slash_p := prev_slash_p + _blink_hover_vel * dt
		next_slash_p.y = lerpf(next_slash_p.y, p_pos.y, clampf(dt * 8.0, 0.0, 1.0))
		rig.global_position = _avoid_player_ground(prev_slash_p, next_slash_p)
		_player_floor = p_pos
		_step_normal(dt)
		sequence.advance_guard(dt, _focus())
		if p_car != null and is_instance_valid(p_car) and p_car.visible:
			_rebind_to_car(p_car)
			_blink_state = "idle"
			_blink_t = 0.0
			_blink_target_car = null
			_blink_cd = 1.45
		elif sequence.normal_pose.is_empty() or _blink_t >= SLASH_MAX_DUR:
			_abort_blink_cleanup(true)
		return true

	# 兜底：任何未知状态都强制复位，杜绝永久卡死在瞬移状态
	_abort_blink_cleanup(false)
	return false
