extends EnemyUnit
## Uses the original projectile parry for light bolts and a fixed world-space lane for the heavy beam.

const Model = preload("res://scenes/ranged/wheel_sentry_model.tscn")
const Beam = preload("res://src/enemies/ranged/wheel_sentry_beam.gd")
const Knockdown = preload("res://src/enemies/ranged/wheel_sentry_knockdown.gd")
const Units = preload("res://src/core/units.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const SimRng = preload("res://core/sim_rng.gd")
const SimEnemyCore = preload("res://core/sim_enemy_core.gd")

enum Phase { PATROL, BRAKE, LIGHT, CHARGE, FIRING, RECOVERY }

const BEAM_CHARGE := 0.925
const BEAM_DURATION := 0.76
const BEAM_RADIUS := 0.84
const BEAM_COOLDOWN := 2.65
const LIGHTS_PER_BEAM := 2
const BRAKE_DURATION := 0.37
const RECOVER_DURATION := 0.34
const DRIVE_ACCELERATION := 24.0
const RETREAT_ACCELERATION := 64.0
const BRAKE_DECELERATION := 68.0
const STEERING_SPEED := 4.25
const RETREAT_STEERING_SPEED := 7.4
const RETREAT_LOOKAHEAD := 6.0 / Units.M_PER_UNIT
const EVASION_ANGLES := [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0, 180.0]
const APPROACH_SPEED := 1.4 / Units.M_PER_UNIT
const OVERLAP_DISTANCE := 1.6 / Units.M_PER_UNIT
const MIN_FIRE_DISTANCE := 3.8 / Units.M_PER_UNIT
const PRESSURED_BEAM_DISTANCE := 5.6 / Units.M_PER_UNIT
const ORBIT_STEER := deg_to_rad(34.0)
const BRACE_DURATION := 0.18
const MAX_GUN_PITCH := deg_to_rad(36.0)
const RETREAT_REPLAN := 0.12

var phase := Phase.PATROL
var phase_age := 0.0
var beam
var _fire_cd := 0.0
var _light_count := 0
var _light_duration := 0.55
var _strafe := 1.0
var _orbit_gear := 1.0
var _retreating := false
var _steer_delay := 0.0
var _escape_yaw := 0.0
var _ground_roll: Callable
var _ground_pose: Callable
var _ground_lift := 0.0
var _wheel_speed := 0.0
var _brace_amount := 0.0
var _beam_hit := false
var _beam_hull_spark_cd := 0.0
var _charge_sound := 0
var _recorded_audio: Node
var _charge_player: AudioStreamPlayer3D
var _locked_turret := Transform3D.IDENTITY
var _locked_position := Vector3.ZERO
var _locked_wheel_yaw := 0.0
var _locked_local_pos := Vector3.ZERO
var _locked_turret_local := Transform3D.IDENTITY
var _knockdown: Knockdown
var _fatal_contact: Dictionary = {}
var _spawn_yaw := 0.0
var _spawn_delay := 0.95
var _spawn_model_pose := Transform3D.IDENTITY
var zero_g_mode := false
var zero_g_vel := Vector3.ZERO
var _zg_strafe_axis := Vector3.UP
var _zg_orbit_dir := 1.0
var space_thruster: Node3D = null
var _beam_node: Node3D = null
var slot_idx: int = -1
var rng_state: int = 0x24E15E77
var zero_g_bob_t: float = 0.0
var last_causal_action_id: int = 0
var last_causal_kind: StringName = &""
var _sim_state: Dictionary = {}
var _sim_env: Dictionary = {}
var _sim_params: Dictionary = {}
var _sim_peers: Array = []


func set_causal_hit(action_id: int, ckind: StringName) -> void:
	last_causal_action_id = action_id
	last_causal_kind = ckind


func setup_sentry(yaw: float, first_shot_delay := 0.95) -> void:
	kind = "archer"
	display_name = "MX-02"
	weapon_name = "哨卫光束"
	_spawn_yaw = yaw
	_spawn_delay = first_shot_delay
	rng_state = SimRng.seed_for(0x24E15E77, maxi(slot_idx, 0))
	zero_g_bob_t = 0.0
	last_causal_action_id = 0
	last_causal_kind = &""
	_recorded_audio = get_node_or_null("/root/TurnEnemyAudio")
	_fire_cd = first_shot_delay
	max_hp = P.getf("archer.hp")
	hp = max_hp
	if rig == null:
		rig = Model.instantiate()
		add_child(rig)
		_spawn_model_pose = rig.transform
	if _beam_node == null or not is_instance_valid(_beam_node):
		_beam_node = Beam.new()
		_beam_node.name = "PrewarmedSentryBeam"
		add_child(_beam_node)
		_beam_node.preallocate(BEAM_RADIUS)
	rig.turret.rotation.y = yaw
	rig.wheel_frame.rotation.y = yaw
	if not zero_g_mode and level != null and level.has_method("sentry_ground_move"):
		_ground_roll = level.sentry_ground_move
		rig.support_ground = level.duelist_floor
	else:
		rig.support_ground = Callable()


func _on_respawn() -> void:
	_enter(Phase.PATROL)
	_fire_cd = _spawn_delay
	_light_count = 0
	_steer_delay = 0.0
	_escape_yaw = _spawn_yaw
	_fatal_contact.clear()
	_strafe = 1.0
	_orbit_gear = 1.0
	_retreating = false
	_wheel_speed = 0.0
	_ground_lift = 0.0
	_brace_amount = 0.0
	_beam_hit = false
	zero_g_vel = Vector3.ZERO
	zero_g_bob_t = 0.0
	rng_state = SimRng.seed_for(0x24E15E77, maxi(slot_idx, 0))
	last_causal_action_id = 0
	last_causal_kind = &""
	_locked_turret = Transform3D.IDENTITY
	_locked_position = Vector3.ZERO
	_locked_wheel_yaw = 0.0
	_clear_beam()
	if _recorded_audio != null:
		_recorded_audio.stop_one_shots(self)
	if _knockdown != null:
		_knockdown.restore(rig, self)
		_knockdown = null
	if rig != null:
		# reparent(..., keep_global=false) in Knockdown.restore used to leave the
		# rig carrying the wreck's final tilt; force the spawn transform so a
		# respawn always starts upright regardless of how it died.
		if rig.get_parent() != self:
			rig.reparent(self, false)
		var local_pose: Transform3D = spawn_rig_xf if not spawn_rig_xf.is_equal_approx(Transform3D.IDENTITY) else _spawn_model_pose
		rig.transform = local_pose
		rig.global_transform = spawn_xf * local_pose
		rig.wheel_frame.rotation.y = _spawn_yaw
		rig.wheel.rotation = Vector3.ZERO
		rig.set_deployment(0.0)
		rig.set_aim(_spawn_yaw, 0.0)
		rig.set_attack_charge(0.0, false)
		rig.set_defeat_power(0.0)


func center() -> Vector3:
	if rig != null and rig.has_method("body_bounding_sphere"):
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return bs["center"]
	return rig.turret.to_global(Vector3(0, 0, -0.15))


func mark_radius() -> float:
	if rig != null and rig.has_method("body_bounding_sphere"):
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return float(bs["radius"])
	return 1.62


func is_in_view(camera: Camera3D) -> bool:
	return rig != null and rig.body_in_view(camera)


func ground_position() -> Vector3:
	if rig == null:
		return global_position
	return rig.global_position if zero_g_mode else (rig.global_position - Vector3.UP * _ground_lift)


func body_radius() -> float:
	return 1.10


func body_height() -> float:
	return 3.66


func _pack_wheel_peers() -> void:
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
	if not alive or zero_g_mode or rig == null:
		return ground_position()
	var from := ground_position()
	var goal := Vector3(desired_gp.x, from.y, desired_gp.z)
	if has_meta(&"deck"):
		var car = get_meta(&"deck")
		if car is Node3D and is_instance_valid(car):
			var c3 := car as Node3D
			var half: Vector2 = c3.get("deck_half") if (c3.get("deck_half") is Vector2) else Vector2(3.5, 2.0)
			var margin := float(get_meta(&"deck_margin", 0.85))
			var lim_x := maxf(half.x - minf(margin, half.x * 0.35), 0.0)
			var lim_z := maxf(half.y - minf(margin, half.y * 0.25), 0.0)
			var lp: Vector3 = c3.global_transform.affine_inverse() * goal
			lp.x = clampf(lp.x, -lim_x, lim_x)
			lp.z = clampf(lp.z, -lim_z, lim_z)
			lp.y = 0.0
			goal = c3.global_transform * lp
	elif _ground_roll.is_valid():
		var rolled: Variant = _ground_roll.call(from, goal)
		if rolled is Vector3 and (rolled as Vector3).is_finite():
			goal = rolled as Vector3
	elif level != null and level.has_method("clamp_enemy_position"):
		var clamped: Vector3 = level.clamp_enemy_position(goal, scale_factor)
		goal = clamped if clamped.is_finite() else from
	if player != null and player.alive and player.rig != null:
		goal = ActorSep.constrain_enemy_from_player_xz(from, goal, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + body_radius(), _ground_roll)
	if phase == Phase.CHARGE or phase == Phase.FIRING:
		var delta := goal - from
		if has_meta(&"deck"):
			var car2 = get_meta(&"deck")
			if car2 is Node3D and is_instance_valid(car2):
				var new_local: Vector3 = (car2 as Node3D).global_transform.affine_inverse() * (goal + Vector3.UP * _ground_lift)
				_locked_local_pos = new_local
				rig.position = new_local
		else:
			_locked_position += delta
			_locked_turret.origin += delta
			rig.global_position = goal + Vector3.UP * _ground_lift
	else:
		_fit_ground_pose(goal, float(rig.wheel_frame.rotation.y))
	return ground_position()


func push_aside(delta_xz: Vector3) -> Vector3:
	if not alive or zero_g_mode or rig == null or phase == Phase.CHARGE or phase == Phase.FIRING:
		return Vector3.ZERO
	var flat := Vector3(delta_xz.x, 0.0, delta_xz.z)
	if flat.length_squared() < 1e-8:
		return Vector3.ZERO
	var from: Vector3 = rig.global_position - Vector3.UP * _ground_lift
	var travel := flat * 0.55
	var goal: Vector3 = _ground_roll.call(from, from + travel) if _ground_roll.is_valid() \
		else from + travel * _clear_roll(travel)
	_fit_ground_pose(goal, float(rig.wheel_frame.rotation.y))
	return (goal - from).slide(Vector3.UP)


func fire_origin() -> Vector3:
	return rig.shot_origin.global_position


func counter_origin() -> Vector3:
	return rig.intercept_origin.global_position


var _guard_broken := 0.0


func break_guard(_source: Vector3) -> void:
	_guard_broken = 1.2


func blocks_when_seen() -> bool:
	return _guard_broken <= 0.0


## 视野内近战格挡：发射一发格挡拦截弹直接挡开玩家的刀
func on_seen_block(source: Vector3) -> void:
	var origin := counter_origin()
	var target := source + Vector3.UP * 1.4
	if Fx != null:
		Fx.beam(origin, target, 0.14, Color(1.0, 0.42, 0.14), 0.14)
		Fx.spark(target, (origin - target).normalized(), 1.15)
		Fx.clang(target, (origin - target).normalized())
	_play_sound("laser_small", "laser", origin, {"gain": 1.05, "rate": 1.35, "prio": 3})


func can_counter() -> bool:
	return P.getb("archer.parry_counter")


func counter_in_view(observer: Camera3D) -> bool:
	return is_in_view(observer)


func hit_parts() -> Array:
	# 多圆柱体机身判定：按关节拟合、完全包含网格顶点（verify_body_parts.gd）。
	return rig.body_colliders()


func status_text() -> String:
	if phase == Phase.CHARGE:
		return "长束蓄力  ·  方向已锁定  ·  横移避开红色光道"
	if phase == Phase.FIRING:
		return "长束持续照射  ·  不可弹反"
	return ""


func _player_velocity_for_sim() -> Vector3:
	if player == null:
		return Vector3.ZERO
	if player.has_method("current_velocity"):
		var cv: Variant = player.current_velocity()
		if cv is Vector3:
			return cv as Vector3
	var drifting: Variant = player.get("zero_g_mode")
	var velocity: Variant = player.get("zero_g_velocity") if drifting is bool and drifting else null
	if velocity is not Vector3:
		velocity = player.get("measured_velocity")
	return velocity if velocity is Vector3 else player.rig.move_command


func step(dt: float, ctx: Dictionary) -> void:
	player = ctx.get("player")
	projectiles = ctx.get("projectiles")
	arena = ctx.get("arena", {})
	if not alive:
		advance_fatal_reaction(dt, Fx.time_scale)
		return
	if player == null or dt <= 0.0:
		return

	var base_pos: Vector3 = rig.global_position if zero_g_mode else (rig.global_position - Vector3.UP * _ground_lift)
	var prev_locked_pos := _locked_position
	var on_deck := has_meta(&"deck")
	if on_deck and (phase == Phase.CHARGE or phase == Phase.FIRING):
		_hold_beam_pose()
		base_pos = rig.global_position - Vector3.UP * _ground_lift

	_sim_params["archer.keep_dist"] = P.getf("archer.keep_dist")
	_sim_params["archer.aggro_range"] = P.getf("archer.aggro_range")
	_sim_params["archer.telegraph"] = P.getf("archer.telegraph")
	_sim_params["archer.fire_interval"] = P.getf("archer.fire_interval")
	_sim_params["archer.arrow_speed"] = P.getf("archer.arrow_speed")
	_sim_params["archer.arrow_damage"] = P.getf("archer.arrow_damage")
	_sim_params["sentry.speed"] = P.getf("sentry.speed")
	_sim_params["sentry.retreat_speed"] = P.getf("sentry.retreat_speed")

	_pack_wheel_peers()
	var my_car_id := 0
	if on_deck:
		var dc = get_meta(&"deck")
		if dc is Object and is_instance_valid(dc):
			my_car_id = (dc as Object).get_instance_id()
	_sim_state["id"] = get_instance_id()
	_sim_state["stand_car_id"] = my_car_id
	_sim_state["pos"] = base_pos
	_sim_state["vel"] = zero_g_vel if zero_g_mode else Vector3.ZERO
	_sim_state["yaw"] = float(rig.wheel_frame.rotation.y)
	_sim_state["turret_yaw"] = float(rig.turret.rotation.y)
	_sim_state["turret_pitch"] = float(rig.turret.rotation.x)
	_sim_state["deployment"] = float(rig.deployment)
	_sim_state["phase"] = int(phase)
	_sim_state["phase_age"] = phase_age
	_sim_state["fire_cd"] = _fire_cd
	_sim_state["guard_broken"] = _guard_broken
	_sim_state["light_count"] = _light_count
	_sim_state["light_duration"] = _light_duration
	_sim_state["strafe"] = _strafe
	_sim_state["orbit_gear"] = _orbit_gear
	_sim_state["retreating"] = _retreating
	_sim_state["steer_delay"] = _steer_delay
	_sim_state["escape_yaw"] = _escape_yaw
	_sim_state["wheel_speed"] = _wheel_speed
	_sim_state["brace_amount"] = _brace_amount
	_sim_state["beam_hit"] = _beam_hit
	_sim_state["beam_hull_spark_cd"] = _beam_hull_spark_cd
	_sim_state["has_beam"] = beam != null and is_instance_valid(beam)
	if beam != null and is_instance_valid(beam):
		_sim_state["beam_start"] = beam.start
		_sim_state["beam_dir"] = beam.direction
		_sim_state["beam_obstruction"] = beam.obstruction_distance
	else:
		_sim_state["beam_start"] = base_pos
		_sim_state["beam_dir"] = -rig.turret.global_basis.z.normalized()
		_sim_state["beam_obstruction"] = INF
	_sim_state["locked_pos"] = _locked_position
	_sim_state["locked_wheel_yaw"] = _locked_wheel_yaw
	_sim_state["locked_turret_yaw"] = float(rig.turret.rotation.y)
	_sim_state["locked_turret_pitch"] = float(rig.turret.rotation.x)
	_sim_state["zero_g_mode"] = zero_g_mode
	_sim_state["zero_g_vel"] = zero_g_vel
	_sim_state["zero_g_bob_t"] = zero_g_bob_t
	_sim_state["zg_orbit_dir"] = _zg_orbit_dir
	_sim_state["zg_strafe_axis"] = _zg_strafe_axis
	_sim_state["slot_idx"] = slot_idx
	_sim_state["rng_state"] = rng_state

	var p_up := Vector3.UP
	if zero_g_mode and player.rig != null:
		var bu: Vector3 = player.rig.global_basis.y
		if bu.length_squared() > 0.001:
			p_up = bu.normalized()
	var pvel_sim := _player_velocity_for_sim()
	var p_hvel: Vector3 = player.rig._vel_h if (player.rig != null and "_vel_h" in player.rig) else pvel_sim

	_sim_env["player_alive"] = player.alive
	_sim_env["player_pos"] = player.rig.global_position if player.rig != null else Vector3.ZERO
	_sim_env["player_vel"] = pvel_sim
	_sim_env["player_horiz_vel"] = p_hvel
	_sim_env["player_up"] = p_up
	_sim_env["level_state"] = String(level.state) if level != null else "fight"
	_sim_env["params"] = _sim_params
	_sim_env["arena"] = arena
	_sim_env["level_geometry"] = level.get("geometry") if level != null else null
	_sim_env["other_enemies"] = _sim_peers
	_sim_env["stand_car_id"] = my_car_id
	_sim_env["on_deck"] = on_deck
	_sim_env["deck_vel"] = _deck_velocity()
	_sim_env["rig_basis"] = rig.global_basis
	_sim_env["shot_origin_local"] = rig.shot_origin.position
	_sim_env["body_radius"] = body_radius()
	_sim_env["body_height"] = body_height()
	_sim_env["center_offset"] = center() - rig.global_position
	_sim_env["scale_factor"] = scale_factor
	_sim_env["ground_move"] = _ground_roll
	_sim_env["clamp_pos"] = Callable(level, "clamp_enemy_position") if (level != null and level.has_method("clamp_enemy_position")) else Callable()
	_sim_env["has_bounds"] = false

	var ev := SimEnemyCore.step_wheel_sentry(_sim_state, _sim_env, dt)

	# Sync state back from SimEnemyCore
	var prev_phase := phase
	phase = int(_sim_state["phase"]) as Phase
	phase_age = float(_sim_state["phase_age"])
	_fire_cd = float(_sim_state["fire_cd"])
	_guard_broken = float(_sim_state["guard_broken"])
	_light_count = int(_sim_state["light_count"])
	_light_duration = float(_sim_state["light_duration"])
	_strafe = float(_sim_state["strafe"])
	_orbit_gear = float(_sim_state["orbit_gear"])
	_retreating = bool(_sim_state["retreating"])
	_steer_delay = float(_sim_state["steer_delay"])
	_escape_yaw = float(_sim_state["escape_yaw"])
	_wheel_speed = float(_sim_state["wheel_speed"])
	_brace_amount = float(_sim_state["brace_amount"])
	_beam_hit = bool(_sim_state["beam_hit"])
	_beam_hull_spark_cd = float(_sim_state["beam_hull_spark_cd"])
	zero_g_vel = _sim_state["zero_g_vel"] as Vector3
	zero_g_bob_t = float(_sim_state["zero_g_bob_t"])
	_zg_orbit_dir = float(_sim_state["zg_orbit_dir"])
	rng_state = int(_sim_state["rng_state"])

	var new_pos: Vector3 = _sim_state["pos"] as Vector3
	var new_wyaw: float = float(_sim_state["yaw"])
	var new_tyaw: float = float(_sim_state["turret_yaw"])
	var new_tpitch: float = float(_sim_state["turret_pitch"])

	if zero_g_mode:
		rig.global_position = new_pos
		rig.wheel_frame.rotation.y = new_wyaw
		if prev_phase == Phase.CHARGE and (phase == Phase.CHARGE or phase == Phase.FIRING):
			var d_lock: Vector3 = (_sim_state["locked_pos"] as Vector3) - prev_locked_pos
			_locked_position = _sim_state["locked_pos"] as Vector3
			_locked_turret.origin += d_lock
	elif phase != Phase.CHARGE and phase != Phase.FIRING:
		rig.wheel_frame.rotation.y = new_wyaw
		_fit_ground_pose(new_pos, new_wyaw)
		if ev.has("wheel_roll_delta"):
			var wdelta := float(ev["wheel_roll_delta"])
			if not is_zero_approx(wdelta):
				rig.wheel.rotation.x = wrapf(rig.wheel.rotation.x - wdelta / rig.WHEEL_RADIUS, -PI, PI)

	if ev.has("deployment"):
		rig.set_deployment(float(ev["deployment"]))
	rig.set_aim(new_tyaw, new_tpitch)

	if ev.has("zero_g_accel") and space_thruster != null and is_instance_valid(space_thruster):
		space_thruster.update_thrust(ev["zero_g_accel"] as Vector3, dt)

	# Apply charge sound events
	if ev.has("charge_sound"):
		var cs: Dictionary = ev["charge_sound"] as Dictionary
		if String(cs.get("action", "")) == "stop":
			stop_charge_sound()
		else:
			_update_charge_sound(float(cs.get("progress", 0.0)), bool(cs.get("heavy", false)))

	# Apply projectile bolt spawns
	if ev.has("spawn_bolts") and projectiles != null:
		for b_it in ev["spawn_bolts"]:
			var bd: Dictionary = b_it as Dictionary
			_spawn_light_bolt_from_event(bd)

	# Apply beam lifecycle & VFX events
	var did_hold_pose := false
	if ev.has("beam_events"):
		for be_v in ev["beam_events"]:
			var be: Dictionary = be_v as Dictionary
			var btype := String(be.get("type", ""))
			match btype:
				"begin":
					if not zero_g_mode:
						rig.set_deployment(1.0)
					_locked_turret = rig.turret.global_transform
					_locked_position = rig.global_position
					_locked_wheel_yaw = rig.wheel_frame.rotation.y
					_locked_local_pos = rig.position
					_locked_turret_local = rig.turret.transform
					var b_start := fire_origin()
					var b_dir: Vector3 = -rig.turret.global_basis.z.normalized()
					beam = _acquire_beam()
					beam.configure(b_start, b_dir, BEAM_RADIUS, arena)
					_beam_hit = false
					_beam_hull_spark_cd = 0.0
				"update_aim":
					if beam != null and is_instance_valid(beam):
						beam.update_aim(be["start"] as Vector3, be["dir"] as Vector3, arena)
				"show_warning":
					_hold_beam_pose()
					did_hold_pose = true
					if beam != null and is_instance_valid(beam):
						beam.show_warning(float(be["progress"]))
				"fire_start":
					if beam != null and is_instance_valid(beam):
						var fdir: Vector3 = beam.direction
						Fx.spark(beam.start, fdir, 1.85)
						Fx.impact_ring(rig.global_position, 2.0, 1.7)
						Fx.shake(1.42)
				"show_fire":
					if not did_hold_pose:
						_hold_beam_pose()
						did_hold_pose = true
					if beam != null and is_instance_valid(beam):
						beam.show_fire(float(be["age"]), float(be["dur"]))
				"hull_spark":
					if beam != null and is_instance_valid(beam):
						Fx.spark(beam.end, -beam.direction, 1.05)
				"clear":
					_clear_beam()

	if ev.has("attack_charge"):
		rig.set_attack_charge(float(ev["attack_charge"]), bool(ev.get("attack_charge_heavy", false)))

	if ev.has("sfx"):
		for s_it in ev["sfx"]:
			var sd: Dictionary = s_it as Dictionary
			var opts := {"gain": float(sd.get("gain", 1.0))}
			if sd.has("rate"):
				opts["rate"] = float(sd["rate"])
			if sd.has("prio"):
				opts["prio"] = int(sd["prio"])
			_play_sound(String(sd["cue"]), String(sd.get("fallback", sd["cue"])), sd["pos"] as Vector3, opts)

	if bool(ev.get("beam_check_hit", false)):
		_check_beam_player_hit()


func _spawn_light_bolt_from_event(bd: Dictionary) -> void:
	var origin := fire_origin()
	var speed := float(bd.get("speed", _light_bolt_speed()))
	var direction: Vector3 = -rig.turret.global_basis.z.normalized()
	var aim_target: Vector3 = bd.get("aim_target", Vector3.INF) as Vector3
	if aim_target.is_finite() and (aim_target - origin).length_squared() > 0.01:
		direction = (aim_target - origin).normalized()
	var shot: Dictionary = projectiles.spawn_arrow(origin, direction, speed,
		float(bd.get("damage", P.getf("archer.arrow_damage"))), "enemy", Color("b27dff"), true)
	shot["rel_speed0"] = speed
	shot["defer_step"] = true
	var car_vel: Vector3 = bd.get("car_vel", _deck_velocity()) as Vector3
	if car_vel.length_squared() > 0.01:
		shot["vel"] = (shot["vel"] as Vector3) + car_vel
		shot["speed0"] = (shot["vel"] as Vector3).length()
	shot["source"] = self
	var fly_snd := int(shot.get("snd", 0))
	if fly_snd != 0:
		Snd.set_gain(fly_snd, 1.15)
	Fx.sentry_bolt_flash(origin, direction)
	Fx.shake(0.24)
	_play_sound("laser_small", "laser", origin, {"gain": 1.25, "rate": 1.15, "prio": 3})


func _check_beam_player_hit() -> void:
	if _beam_hit or not player.alive or player.invuln > 0.0 or beam == null or not is_instance_valid(beam):
		return
	var from: Vector3 = beam.start
	var direction: Vector3 = beam.direction
	var limit: float = beam.obstruction_distance
	if limit <= 0.0:
		return
	var end_at: Vector3 = beam.end
	var parts: Array = player.rig.hit_parts() if player.rig != null and player.rig.has_method("hit_parts") else []
	if not is_finite(limit):
		var reach := 0.0
		for p: Dictionary in parts:
			reach = maxf(reach, maxf((p["a"] - from).dot(direction), (p["b"] - from).dot(direction)))
		end_at = from + direction * reach
	var impact := Hit.sweep_sphere_parts(from, end_at, beam.radius, parts)
	if not impact.get("hit", false):
		return
	var contact: Vector3 = impact["point"]
	var distance := (contact - from).dot(direction)
	if distance < 0.0 or distance > limit:
		return
	_beam_hit = true
	player.hurt(P.getf("archer.arrow_damage"), impact.get("normal", Vector3.UP), "死于 MX-02 的约束光束")


func _patrol(dt: float) -> void:
	if not player.alive:
		return
	_aim_at(_target_point(), 1.0 - exp(-7.0 * dt))
	var distance := _navigate_zero_g(dt) if zero_g_mode else _navigate(dt)
	var aggro_range := 320.0 if zero_g_mode else P.getf("archer.aggro_range")
	if distance >= aggro_range:
		return
	if level != null and level.state != "fight":
		return
	# 零重力太空关：12 发短激光（3 发/秒）后发射 1 次锁定方向长激光；其他关卡保持原逻辑
	var lights_quota := 12 if zero_g_mode else LIGHTS_PER_BEAM
	var beam_due := _light_count >= lights_quota and _fire_cd <= 0.0
	var pressured := (not zero_g_mode) and _retreating and _light_count > 0 and distance <= PRESSURED_BEAM_DISTANCE
	var wants_beam := distance >= MIN_FIRE_DISTANCE and (beam_due or pressured)
	var wants_light := _light_count < lights_quota and _fire_cd <= 0.0
	if not (wants_beam or wants_light) or not _has_shot(_target_point()):
		return
	if wants_beam:
		if zero_g_mode:
			_begin_beam()
		else:
			_enter(Phase.BRAKE)
	else:
		_light_duration = 0.14 if zero_g_mode else maxf(0.05, P.getf("archer.telegraph"))
		_enter(Phase.LIGHT)


func _navigate(dt: float) -> float:
	var flat: Vector3 = (_target_point() - rig.global_position).slide(Vector3.UP)
	var distance := flat.length()
	var keep := P.getf("archer.keep_dist")
	var approach := distance > keep * 1.35
	var facing := _target_yaw(flat)
	if _wants_retreat(flat):
		_back_away(facing, dt)
	else:
		if distance < keep * 0.90:
			_orbit_gear = -1.0
		elif distance > keep * 1.10:
			_orbit_gear = 1.0
		var steer := deg_to_rad(14.0) if approach else ORBIT_STEER
		var pace := P.getf("sentry.speed") * (1.0 if approach else 0.62)
		_drive(facing, -_strafe * _orbit_gear * steer, pace * _orbit_gear, dt)
		rng_state = SimRng.step_state(rng_state)
		if SimRng.randf_from_state(rng_state) < dt * 0.4:
			_strafe = -_strafe
	return distance


func _wants_retreat(flat: Vector3) -> bool:
	var keep := P.getf("archer.keep_dist")
	# 用实际水平速度（含冲刺的真实瞬时速度），比 move_command 目标值更准
	var velocity: Vector3 = player.rig._vel_h
	var pressing := velocity.dot(-flat.normalized()) >= APPROACH_SPEED
	var factor := 0.94
	if pressing:
		factor = 1.28
	if _retreating:
		factor += 0.10
	_retreating = flat.length_squared() < pow(keep * factor, 2)
	return _retreating


func _back_away(facing: float, dt: float) -> void:
	_orbit_gear = -1.0
	var yaw: float = rig.wheel_frame.rotation.y
	var gap: Vector3 = (player.rig.global_position - rig.global_position).slide(Vector3.UP)
	# Retain the wheel's heading when player overlap makes the bearing unstable.
	if gap.length_squared() < OVERLAP_DISTANCE * OVERLAP_DISTANCE:
		facing = yaw
	if _steer_delay <= 0.0:
		_steer_delay = RETREAT_REPLAN
		_escape_yaw = facing
		var straight: Vector3 = (rig.global_basis * Vector3(sin(facing), 0.0, cos(facing))) * RETREAT_LOOKAHEAD
		if _clear_roll(straight) < 0.98 or absf(angle_difference(yaw, facing)) > deg_to_rad(50.0):
			var best := -INF
			for angle: float in EVASION_ANGLES:
				var turn := deg_to_rad(angle * _strafe)
				var heading := facing + turn
				var rear: Vector3 = (rig.global_basis * Vector3(sin(heading), 0.0, cos(heading))) * RETREAT_LOOKAHEAD
				var clearance := _clear_roll(rear)
				if not _ground_roll.is_valid():
					clearance = minf(clearance, _clear_roll(rear * 0.5))
				var score := clearance * 2.1 + cos(angle_difference(yaw, heading)) * 0.60 + cos(turn) * 0.32
				if score > best:
					best = score
					_escape_yaw = heading
	_drive(facing, angle_difference(facing, _escape_yaw), -P.getf("sentry.retreat_speed"), dt, true)


func _brake(dt: float) -> void:
	var target := _target_point()
	var offset: Vector3 = target - rig.global_position
	if _brace_amount < 0.63:
		_drive(_target_yaw(offset), 0.0, 0.0, dt)
	_aim_at(target, 1.0 - exp(-10.0 * dt))
	if not is_zero_approx(_wheel_speed):
		return
	_brace_amount = move_toward(_brace_amount, 1.0, dt / BRACE_DURATION)
	rig.set_deployment(smoothstep(0.0, 1.0, _brace_amount))
	rig.set_attack_charge(0.0, true)
	if phase_age < BRAKE_DURATION or _brace_amount < 1.0:
		return
	if not player.alive or not _has_shot(target):
		_recover(0.30)
	else:
		_begin_beam()


func _deck_velocity() -> Vector3:
	if has_meta(&"deck"):
		var car = get_meta(&"deck")
		if car != null and is_instance_valid(car) and "world_velocity" in car:
			return car.world_velocity
	return Vector3.ZERO


func _target_yaw(offset: Vector3) -> float:
	var loff: Vector3 = rig.global_basis.inverse() * offset if rig != null else offset
	if Vector2(loff.x, loff.z).length_squared() < 0.0001:
		return rig.wheel_frame.rotation.y
	return atan2(-loff.x, -loff.z)


func _drive(facing: float, steer: float, desired_speed: float, dt: float, evading := false) -> void:
	var changing_gear := _wheel_speed * desired_speed < 0.0
	var heading := facing if changing_gear else facing + steer
	var turn_speed := RETREAT_STEERING_SPEED if evading else STEERING_SPEED
	var yaw := rotate_toward(float(rig.wheel_frame.rotation.y), heading, turn_speed * dt)
	rig.wheel_frame.rotation.y = yaw
	# If the player crosses behind the machine, slow to realign before accelerating again.
	var deviation := absf(angle_difference(heading if evading else facing, yaw))
	var alignment := 1.0 - smoothstep(deg_to_rad(39.0), deg_to_rad(69.0), deviation)
	var speed := 0.0 if changing_gear else desired_speed * alignment
	var acceleration := RETREAT_ACCELERATION if evading else DRIVE_ACCELERATION
	if is_zero_approx(speed) or absf(speed) < absf(_wheel_speed):
		acceleration = BRAKE_DECELERATION
	_wheel_speed = move_toward(_wheel_speed, speed, acceleration * dt)
	var from: Vector3 = rig.global_position - Vector3.UP * _ground_lift
	if is_zero_approx(_wheel_speed):
		_fit_ground_pose(from, yaw)
		return
	var local_fwd := -Vector3(sin(yaw), 0.0, cos(yaw))
	var forward: Vector3 = (rig.global_basis * local_fwd).slide(Vector3.UP)
	forward = forward.normalized() if forward.length_squared() > 1e-4 else local_fwd
	var travel := forward * _wheel_speed * dt
	var goal: Vector3 = _ground_roll.call(from, from + travel) if _ground_roll.is_valid() \
		else from + travel * _clear_roll(travel)
	if player != null and player.alive and player.rig != null:
		goal = ActorSep.constrain_enemy_from_player_xz(from, goal, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + body_radius(), _ground_roll)
	_fit_ground_pose(goal, yaw)
	var distance := from.distance_to(goal) * signf(_wheel_speed)
	rig.wheel.rotation.x = wrapf(rig.wheel.rotation.x - distance / rig.WHEEL_RADIUS, -PI, PI)


func use_ground_pose(solve: Callable) -> void:
	_ground_pose = solve


func _fit_ground_pose(at: Vector3, yaw: float) -> void:
	_ground_lift = _ground_pose.call(at, yaw, rig.WHEEL_RADIUS) if _ground_pose.is_valid() else 0.0
	rig.global_position = at + Vector3.UP * _ground_lift


func _clear_roll(travel: Vector3) -> float:
	if level == null:
		return 1.0
	var from: Vector3 = rig.global_position - Vector3.UP * _ground_lift
	var goal := from + travel
	if _ground_roll.is_valid():
		if travel.is_zero_approx():
			return 1.0
		var reachable: Vector3 = _ground_roll.call(from, goal)
		return clampf((reachable - from).dot(travel) / travel.length_squared(), 0.0, 1.0)
	if level.clamp_enemy_position(goal, scale_factor).is_equal_approx(goal):
		return 1.0
	# Stop along the wheel's forward axis at a wall instead of sliding along it.
	var safe := 0.0
	var blocked := 1.0
	for i in 6:
		var share := (safe + blocked) * 0.5
		var point := from + travel * share
		if level.clamp_enemy_position(point, scale_factor).is_equal_approx(point):
			safe = share
		else:
			blocked = share
	return safe


func _light_bolt_speed() -> float:
	return maxf(P.getf("archer.arrow_speed"), 76.0) if zero_g_mode else P.getf("archer.arrow_speed")


func _max_gun_pitch() -> float:
	if zero_g_mode:
		return deg_to_rad(82.0)
	if has_meta(&"deck"):
		return deg_to_rad(52.0)
	return MAX_GUN_PITCH


func _target_point() -> Vector3:
	var up_axis := Vector3.UP
	if zero_g_mode and player != null and player.rig != null:
		var bu: Vector3 = player.rig.global_basis.y
		if bu.length_squared() > 0.001:
			up_axis = bu.normalized()
	return player.rig.global_position + up_axis * 2.15


func _aim_at(point: Vector3, weight: float) -> void:
	var aim := _gun_angles(point)
	var max_p := _max_gun_pitch()
	rig.set_aim(lerp_angle(rig.turret.rotation.y, aim.y, weight),
		lerpf(rig.turret.rotation.x, clampf(aim.x, -max_p, max_p), weight))


func _gun_angles(point: Vector3) -> Vector2:
	var lp: Vector3 = rig.to_local(point)
	var yaw: float = atan2(-lp.x, -lp.z) if Vector2(lp.x, lp.z).length_squared() >= 0.0001 else float(rig.turret.rotation.y)
	var horizontal := Vector2(lp.x, lp.z).length()
	var muzzle_y: float = rig.shot_origin.position.y
	var pitch := 0.0
	# Account for the muzzle below the pivot and the lift of the aiming ring in rig-local space.
	for _sample in 3:
		var dy: float = lp.y - float(rig.gun_height(pitch))
		var dlen := maxf(0.08, Vector2(horizontal, dy).length())
		pitch = atan2(dy, horizontal) - asin(clampf(muzzle_y / dlen, -1.0, 1.0))
	return Vector2(pitch, yaw)


func _has_shot(point: Vector3) -> bool:
	var aim := _gun_angles(point)
	if absf(aim.x) > _max_gun_pitch():
		return false
	var local_axes := Basis.from_euler(Vector3(aim.x, aim.y, 0.0))
	var muzzle: Vector3 = rig.to_global(Vector3.UP * rig.gun_height(aim.x) + local_axes * rig.shot_origin.position)
	var world_fwd: Vector3 = (rig.global_basis * (-local_axes.z)).normalized()
	var offset := point - muzzle
	return offset.dot(world_fwd) > 0.10 and Beam.trace_obstruction(muzzle, world_fwd, arena) >= offset.length()


func _charge_light(dt: float) -> void:
	if not player.alive:
		stop_charge_sound()
		rig.set_attack_charge(0.0, false)
		_enter(Phase.PATROL)
		return
	var origin := fire_origin()
	var speed := _light_bolt_speed()
	var target := _predict_player_intercept(origin, speed, dt)
	_aim_at(target, 1.0 - exp(-12.0 * dt))
	var progress := clampf(phase_age / _light_duration, 0.0, 1.0)
	rig.set_attack_charge(progress, false)
	if phase_age < _light_duration:
		_update_charge_sound(progress, false)
		return
	stop_charge_sound()
	if projectiles != null:
		if zero_g_mode:
			_aim_at(target, 1.0)
			target = _predict_player_intercept(fire_origin(), speed, 0.0)
			_aim_at(target, 1.0)
			fire_light_bolt(target)
		else:
			if _has_shot(target):
				_aim_at(target, 1.0)
				var refined := _predict_player_intercept(fire_origin(), speed, 0.0)
				if _has_shot(refined):
					target = refined
					_aim_at(target, 1.0)
				fire_light_bolt(target)
			elif _has_shot(_target_point()):
				target = _target_point()
				_aim_at(target, 1.0)
				fire_light_bolt(target)
	rig.set_attack_charge(0.0, false)
	# 零重力太空关：0.14s 前摇 + 0.193s 间隔 ≈ 0.333s（1 秒 3 发）
	_fire_cd = 0.193 if zero_g_mode else P.getf("archer.fire_interval")
	_enter(Phase.PATROL)


func fire_light_bolt(aim_target := Vector3.INF) -> void:
	var origin := fire_origin()
	var speed := _light_bolt_speed()
	var direction: Vector3 = -rig.turret.global_basis.z.normalized()
	if aim_target.is_finite() and (aim_target - origin).length_squared() > 0.01:
		direction = (aim_target - origin).normalized()
	var shot: Dictionary = projectiles.spawn_arrow(origin, direction, speed,
		P.getf("archer.arrow_damage"), "enemy", Color("b27dff"), true)
	shot["rel_speed0"] = speed
	shot["defer_step"] = true
	var car_vel := _deck_velocity()
	if car_vel.length_squared() > 0.01:
		shot["vel"] = (shot["vel"] as Vector3) + car_vel
		shot["speed0"] = (shot["vel"] as Vector3).length()
	shot["source"] = self
	var fly_snd := int(shot.get("snd", 0))
	if fly_snd != 0:
		Snd.set_gain(fly_snd, 1.15)
	_light_count += 1
	Fx.sentry_bolt_flash(origin, direction)
	Fx.shake(0.24)
	_play_sound("laser_small", "laser", origin, {"gain": 1.25, "rate": 1.15, "prio": 3})


func _begin_beam() -> void:
	# The supports are already down. Nothing in CHARGE or FIRING tracks the player.
	if not zero_g_mode:
		rig.set_deployment(1.0)
	_aim_at(_target_point(), 1.0)
	_locked_turret = rig.turret.global_transform
	_locked_position = rig.global_position
	_locked_wheel_yaw = rig.wheel_frame.rotation.y
	_locked_local_pos = rig.position
	_locked_turret_local = rig.turret.transform
	var start := fire_origin()
	var direction: Vector3 = -rig.turret.global_basis.z.normalized()
	beam = _acquire_beam()
	beam.configure(start, direction, BEAM_RADIUS, arena)
	_beam_hit = false
	_beam_hull_spark_cd = 0.0
	_enter(Phase.CHARGE)
	_update_charge_sound(0.0, true)


func _charge_beam(dt: float) -> void:
	if zero_g_mode:
		var brake_acc := -zero_g_vel * 8.0
		zero_g_vel += brake_acc * dt
		var step_d := zero_g_vel * dt
		_locked_position += step_d
		_locked_turret.origin += step_d
		if beam != null and is_instance_valid(beam):
			beam.update_aim(beam.start + step_d, beam.direction, arena)
		if space_thruster != null and is_instance_valid(space_thruster):
			space_thruster.update_thrust(brake_acc, dt)
	if not player.alive:
		_clear_beam()
		_recover(BEAM_COOLDOWN)
		return
	_hold_beam_pose()
	var progress := clampf(phase_age / BEAM_CHARGE, 0.0, 1.0)
	beam.show_warning(progress)
	rig.set_attack_charge(progress, true)
	if phase_age >= BEAM_CHARGE * 0.78 and phase_age - dt < BEAM_CHARGE * 0.78:
		_play_sound("laser_warning", "ping", beam.start, {"gain": 1.05, "rate": 1.32})
	if phase_age < BEAM_CHARGE:
		_update_charge_sound(progress, true)
		return
	stop_charge_sound()
	_light_count = 0
	_enter(Phase.FIRING)
	var direction: Vector3 = beam.direction
	Fx.spark(beam.start, direction, 1.85)
	Fx.impact_ring(rig.global_position, 2.0, 1.7)
	Fx.shake(1.42)
	_play_sound("laser_heavy", "laser", beam.start, {"gain": 1.45, "rate": 0.8, "prio": 4})
	_fire_beam(0.0)


func _fire_beam(dt: float) -> void:
	var beam_dur := 1.65 if zero_g_mode else BEAM_DURATION
	if phase_age >= beam_dur:
		_clear_beam()
		_recover(BEAM_COOLDOWN)
		return
	_hold_beam_pose()
	beam.show_fire(phase_age, beam_dur)
	if zero_g_mode and dt > 0.0 and is_instance_valid(beam) and is_finite(beam.obstruction_distance) and beam.obstruction_distance > 0.05:
		_beam_hull_spark_cd -= dt
		if _beam_hull_spark_cd <= 0.0:
			_beam_hull_spark_cd = 0.085
			Fx.spark(beam.end, -beam.direction, 1.05)
	rig.set_attack_charge(1.0 - phase_age / beam_dur, true)
	if _beam_hit or not player.alive or player.invuln > 0.0:
		return
	var from: Vector3 = beam.start
	var direction: Vector3 = beam.direction
	var limit: float = beam.obstruction_distance
	if limit <= 0.0:
		return
	var end_at: Vector3 = beam.end
	var parts: Array = player.rig.hit_parts() if player.rig != null and player.rig.has_method("hit_parts") else []
	if not is_finite(limit):
		# Test far enough to cover the target body, even past the visual mesh.
		var reach := 0.0
		for p: Dictionary in parts:
			reach = maxf(reach, maxf((p["a"] - from).dot(direction), (p["b"] - from).dot(direction)))
		end_at = from + direction * reach
	var impact := Hit.sweep_sphere_parts(from, end_at, beam.radius, parts)
	if not impact.get("hit", false):
		return
	var contact: Vector3 = impact["point"]
	# The rounded sweep can still touch a capsule just behind a wall.
	var distance := (contact - from).dot(direction)
	if distance < 0.0 or distance > limit:
		return
	_beam_hit = true
	player.hurt(P.getf("archer.arrow_damage"), impact.get("normal", Vector3.UP), "死于 MX-02 的约束光束")


func _hold_beam_pose() -> void:
	if has_meta(&"deck"):
		rig.position = _locked_local_pos
		rig.set_deployment(1.0)
		rig.turret.transform = _locked_turret_local
		rig.wheel_frame.rotation.y = _locked_wheel_yaw
		if beam != null and is_instance_valid(beam):
			var cur_start: Vector3 = fire_origin()
			var cur_dir: Vector3 = -rig.turret.global_basis.z.normalized()
			var beam_len: float = (beam.start as Vector3).distance_to(beam.end as Vector3)
			beam.start = cur_start
			beam.direction = cur_dir
			beam.end = cur_start + cur_dir * beam_len
			beam.global_position = cur_start
			var up := Vector3.FORWARD if absf(cur_dir.y) > 0.999 else Vector3.UP
			beam.look_at(cur_start + cur_dir, up)
		return
	rig.global_position = _locked_position
	rig.set_deployment(1.0)
	rig.turret.global_transform = _locked_turret
	rig.wheel_frame.rotation.y = _locked_wheel_yaw


func _enter(next: Phase) -> void:
	phase = next
	phase_age = 0.0
	if next == Phase.BRAKE:
		_brace_amount = 0.0


func _recover(cooldown: float) -> void:
	rig.set_attack_charge(0.0, true)
	_fire_cd = cooldown
	_enter(Phase.RECOVERY)


func _play_sound(cue: String, fallback: String, at: Vector3, options: Dictionary) -> void:
	if _recorded_audio != null and _recorded_audio.play_at(self, "wheel", cue, fallback, at, options, Snd):
		return
	Snd.play_at(fallback, at, options)


func _update_charge_sound(progress: float, heavy: bool) -> void:
	var gain := lerpf(0.32, 1.55, progress) if heavy else lerpf(0.50, 1.05, progress)
	var rate := lerpf(0.80, 2.10, progress * progress) if heavy else lerpf(1.50, 2.20, progress)
	if Snd != null and (Snd.master <= 0.001 or Snd._kind_gain("sentry_charge") * gain <= 0.0001):
		stop_charge_sound()
		return
	if _recorded_audio != null:
		var recording: AudioStream = _recorded_audio.stream("wheel", "charge_loop", true)
		if recording != null:
			if _charge_player == null:
				_charge_player = AudioStreamPlayer3D.new()
				_charge_player.stream = recording
				rig.shot_origin.add_child(_charge_player)
			_recorded_audio.mix(_charge_player, Snd, "sentry_charge", gain, rate)
			if not _charge_player.playing and Snd.master > 0.001 and Snd._kind_gain("sentry_charge") * gain > 0.0001:
				_charge_player.play()
			return
	if not Snd.set_loop_mix(_charge_sound, gain, rate):
		_charge_sound = Snd.loop_on("sentry_charge", rig.shot_origin, {"gain": gain, "rate": rate, "prio": 3})


func stop_charge_sound() -> void:
	if _charge_player != null:
		_charge_player.stop()
	if _charge_sound != 0:
		if Snd != null:
			Snd.stop(_charge_sound)
		_charge_sound = 0


func _acquire_beam() -> Node3D:
	if _beam_node == null or not is_instance_valid(_beam_node):
		_beam_node = Beam.new()
		_beam_node.name = "PrewarmedSentryBeam"
		add_child(_beam_node)
		_beam_node.preallocate(BEAM_RADIUS)
	return _beam_node


func _clear_beam() -> void:
	stop_charge_sound()
	if is_instance_valid(beam):
		if beam == _beam_node and beam.has_method("deactivate"):
			beam.deactivate()
		else:
			beam.hide()
			beam.queue_free()
	beam = null


func hurt(amount: float, normal := Vector3.UP, knock := 0.0) -> void:
	var planted := phase == Phase.CHARGE or phase == Phase.FIRING
	if alive and amount >= hp:
		if _fatal_contact.is_empty():
			_fatal_contact = {"point": center(), "force": -normal, "part": ""}
		knock = 0.0
	super.hurt(amount, normal, 0.0 if planted else knock)


func hurt_by_blade(amount: float, normal: Vector3, knock: float, travel: Vector3, contact: Dictionary) -> void:
	if not alive or amount <= 0.0:
		return
	if player != null:
		var aid := int(player.get("active_action_id"))
		if aid > 0:
			set_causal_hit(aid, &"slash")
			set_meta(&"causal_action_id", aid)
			set_meta(&"causal_kind", &"slash")
	if amount >= hp:
		var cut := travel.normalized()
		var inward := -normal.normalized()
		if cut.is_zero_approx():
			cut = inward
		elif cut.dot(inward) > 0.0:
			cut = cut.lerp(inward, 0.40).normalized()
		var force: Vector3 = contact.get("force", cut)
		var point: Vector3 = contact.get("contact", contact.get("blade_point", center()))
		var part: String = contact.get("part", "")
		var on_turret: Vector3 = rig.turret.to_local(point)
		if part == "turret" and on_turret.z < -1.10 and absf(on_turret.x) < 0.40:
			part = "optic"
		_fatal_contact = {"point": point, "force": force, "part": part, "travel": travel}
	hurt(amount, normal, knock)


func die() -> void:
	if not alive:
		return
	alive = false
	_clear_beam()
	rig.set_attack_charge(0.0, false)
	var point: Vector3 = _fatal_contact.get("point", center())
	var force: Vector3 = _fatal_contact.get("force", Vector3.ZERO)
	# 新物理死亡：DeathField 切割 ragdoll；旧 knockdown 路径保留做独立场景回退。
	var field: Object = level.get_meta(&"death_field") if level != null else null
	if field != null and not get_meta(&"death_done", false):
		set_meta(&"death_done", true)
		field.enemy_died(self, {"contact": point,
			"travel": _fatal_contact.get("travel", force)})
	else:
		_knockdown = Knockdown.new()
		var supports := smoothstep(0.0, 0.78, float(rig.deployment))
		_knockdown.begin(rig, arena, point, force, _fatal_contact.get("part", ""), _wheel_speed, supports)
	if level != null:
		level.on_enemy_died(self)


func advance_fatal_reaction(dt: float, rate: float) -> void:
	if _knockdown == null or dt <= 0.0 or not is_instance_valid(rig):
		return
	if is_zero_approx(_knockdown.age):
		Fx.spark(_fatal_contact.get("point", center()), _knockdown.force, 1.72)
	_knockdown.advance(rig, self, dt, rate)
	for event in _knockdown.take_contacts():
		var point: Vector3 = event["point"]
		match event["kind"]:
			"break":
				_play_sound("armor_break", "sentry_break", point, {"pos": point, "gain": 1.32, "prio": 4})
				Fx.spark(point, _knockdown.force, 1.18)
				var arc := point + Vector3.UP * 0.16 + _knockdown.force * 0.12
				Fx.beam(point, arc, 0.043, Color("c5aaff"), 0.075)
				Fx.beam(arc, arc + rig.global_basis.x.normalized() * 0.17, 0.029, Color("cae6ff"), 0.065)
			"rim":
				var normal: Vector3 = event["normal"]
				_play_sound("rim_scrape", "clang", point, {"pos": point, "gain": 1.05, "rate": 0.78})
				Fx.spark(point + normal * 0.045, normal * 0.7 - _knockdown.force * 0.75, 1.40)
				Fx.shake(0.16)
			"rim_spark":
				var normal: Vector3 = event["normal"]
				Fx.spark(point + normal * 0.045, normal * 0.7 - _knockdown.force * 0.75, 0.60)
			"shell":
				_play_sound("body_impact", "hit", point, {"pos": point, "gain": 1.7, "rate": 0.72, "prio": 4})
				Fx.spark(point + Vector3.UP * 0.055, Vector3.UP, 1.38)
				Fx.shake(0.50)


func _exit_tree() -> void:
	stop_charge_sound()


func hud_alert(target: PlayerUnit) -> bool:
	if phase != Phase.CHARGE or phase_age < BEAM_CHARGE - 0.55 or not is_instance_valid(beam):
		return false
	var parts: Array = target.rig.hit_parts() if target.rig != null and target.rig.has_method("hit_parts") else []
	var stop: Vector3 = beam.end
	if not is_finite(beam.obstruction_distance):
		var reach := 0.0
		for p: Dictionary in parts:
			reach = maxf(reach, (p["b"] - beam.start).length() + float(p["r"]))
		stop = beam.start + beam.direction * reach
	var hit := Hit.sweep_sphere_parts(beam.start, stop, beam.radius, parts)
	return hit.get("hit", false)


func _navigate_zero_g(dt: float) -> float:
	var target := _target_point()
	var to_p: Vector3 = target - rig.global_position
	var dist := to_p.length()
	var dir := to_p / maxf(dist, 0.001)
	var keep := P.getf("archer.keep_dist") * 1.45
	var tangent := dir.cross(_zg_strafe_axis)
	if tangent.length_squared() < 0.01:
		tangent = dir.cross(Vector3.RIGHT)
	tangent = tangent.normalized() * _zg_orbit_dir
	var radial := 0.0
	if dist > keep * 1.18:
		radial = 1.0
	elif dist < keep * 0.82:
		radial = -1.15
	zero_g_bob_t += dt
	var slot_phase := float((slot_idx if slot_idx >= 0 else 0) % 17)
	var vert_bob := sin(zero_g_bob_t * 1.8 + slot_phase) * 0.35
	var desired_dir := (dir * radial + tangent * 0.85 + Vector3.UP * vert_bob).normalized()
	# 太空远程怪机动性减半，便于玩家冲刺追上近战击破
	var max_spd := 10.0 if dist > keep * 1.4 else 7.0
	var desired_vel := desired_dir * max_spd
	var accel := (desired_vel - zero_g_vel).limit_length(14.0)
	zero_g_vel += accel * dt
	var prev_c := center()
	rig.global_position += zero_g_vel * dt
	if player != null and player.alive and player.rig != null:
		var cur_c := center()
		var p_c: Vector3 = player.rig.global_position + Vector3.UP * 1.85
		var p_vel: Vector3 = player.zero_g_velocity if player.get("zero_g_velocity") != null else Vector3.ZERO
		var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c, ActorSep.PLAYER_RADIUS + body_radius() + 0.1)
		if not safe_c.is_equal_approx(cur_c):
			rig.global_position += safe_c - cur_c
			zero_g_vel = ActorSep.cancel_closing_velocity_3d(zero_g_vel, p_vel, safe_c, p_c)
	rig.wheel_frame.rotation.y = rotate_toward(rig.wheel_frame.rotation.y, atan2(-dir.x, -dir.z), dt * 6.5)
	rng_state = SimRng.step_state(rng_state)
	if SimRng.randf_from_state(rng_state) < dt * 0.32:
		_zg_orbit_dir = -_zg_orbit_dir
	if space_thruster != null and is_instance_valid(space_thruster):
		space_thruster.update_thrust(accel, dt)
	return dist


func _solve_intercept_time(origin: Vector3, target_pos: Vector3, rel_vel: Vector3, bullet_speed: float, max_t := 8.0) -> float:
	return SimEnemyCore.solve_intercept_time(origin, target_pos, rel_vel, bullet_speed, max_t)


## 迭代法精确求解弹道交点（耦合炮口旋转偏移与目标匀速直线运动，全关卡通用）：
## 每轮求解精确二次拦截方程得到命中时间 t，再反算炮塔俯仰/偏航后的真实炮口位置，
## 迭代收敛至炮口射出的弹道与目标匀速轨迹精确重合。
func _predict_player_intercept(origin: Vector3, bullet_speed: float, _frame_dt := 0.0) -> Vector3:
	var t0 := _target_point()
	if player == null or bullet_speed <= 0.1:
		return t0
	var rel_vel := _player_velocity_for_sim() - _deck_velocity()
	return SimEnemyCore.predict_wheel_intercept(rig.global_position, rig.global_basis,
		float(rig.turret.rotation.y), float(rig.deployment), _max_gun_pitch(),
		origin, t0, rel_vel, bullet_speed, rig.shot_origin.position)
