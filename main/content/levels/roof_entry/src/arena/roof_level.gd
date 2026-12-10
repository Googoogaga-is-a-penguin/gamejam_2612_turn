extends "res://src/game/level.gd"

const BladeTerrain := preload("res://core/blade_terrain.gd")
const Roof := preload("res://roof_entry/src/arena/roof_arena.gd")
const EarthSet := preload("res://city_street/src/arena/street_set.gd")
const Lift := preload("res://city_street/src/arena/street_lift.gd")
const Sentinel := preload("res://src/game/arc_encounter.gd")
const Duelist := preload("res://src/game/duelist_encounter.gd")
const KeycapPrompt = preload("res://ui/interaction/keycap_prompt.gd")
const U := Roof.U
const DOOR_OPEN := 1.36
const WALK_START := 0.92
const WALK_STOP := 3.26
const DIALOGUE_AT := 4.02
const DUELIST_REVEAL_END := 6.35
# In swordsman_02 the threat starts at 2.68 s. The knees start to load before the drop.
const CHALLENGE_BRACE_AT := 2.32
const CHALLENGE_SETTLE_LEAD := 1.42
const HANDOFF_BRACE_START := 0.28
const HANDOFF_MIN_DURATION := 1.8
const REACTION_CUT := 0.29
const GUARD_CUT := 0.58
const WIDE_CUT := 0.80
enum ArrivalShot { DUELIST, PLAYER, GUARD, WIDE, CHALLENGE }
const ROOF_YAW := -1.84
const DEPARTURE_TURN_SPEED := 3.4
const DEPARTURE_TOP_SPEED := 4.5 * U
const DEPARTURE_ACCEL := 6.0 * U
const DEPARTURE_STEP := 0.38
const PARKOUR_PITCH := -0.055
const DUELIST_TEXT := [
	"即使经过初级的义体改造,你体内的神经信号传输速度仍然不到150m/s",
	"这样的你,接不住我的刀",
	"只有这点实力吗?太慢,太慢",
	"新人往往运气很好",
]
const DUELIST_VOICE := [
	"02_rooftop/swordsman_01",
	"02_rooftop/swordsman_02",
	"02_rooftop/swordsman_03",
	"02_rooftop/swordsman_04",
]

var _duelist: Duelist
var _dialogue_step := 0
var _speech_for := 0.0
var _interaction := false
var _arrival_time := 0.0
var _arrival_started := false
var _opening_line_at := 0.0
var _opening_line_duration := 0.0
var _challenge_brace_at := 0.0
var _handoff_at := -1.0
var _handoff_duration := 0.0
var _departure_time := 0.0
var _departure_route: Array = []
var _departure_speed := 0.0
var _departure_stall := 0.0
var _departure_settle := 0.0
var _departure_camera := Transform3D.IDENTITY
var _departure_fov := 0.0
var _departure_was_first := true


func start_level() -> void:
	super.start_level()
	_reset_roof_state()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	await super.start_level_async(loading)
	_reset_roof_state()


func _reset_roof_state() -> void:
	TurnEnemyAudio.stop_voice()
	projectiles.clear_all()
	player.rig.follow_platform_height = false
	arena["camera_geometry"] = geometry
	cam.camera.far = 20000.0
	cam.yaw = player.rig.heading
	cam.pitch = -0.06
	cam.snap(arena)
	var hud = get_parent().get("hud")
	hud.show_cinematic_dialogue_only(false)
	hud.clear_message()
	hud.show()
	_move_lift(0.0)
	_dialogue_step = 2
	_speech_for = 0.0
	_interaction = false
	for f: Dictionary in arena.fixtures:
		f.on = false
		f.hint.hide()
		f.screen.material_override.emission_energy_multiplier = 1.76
	for lamp: OmniLight3D in arena.lamps:
		lamp.light_energy = float(lamp.get_meta(&"roof_base_energy", lamp.light_energy))
	arena.relay_lamp.hide()
	state = "fight"
	if not _arrival_started:
		arrive_from_street()
	_sync_duelist_hud()
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func arrive_from_street() -> void:
	if state == "lift_arrival":
		return
	_arrival_started = true
	state = "lift_arrival"
	_arrival_time = 0.0
	_dialogue_step = 0
	_opening_line_at = 0.0
	_opening_line_duration = 0.0
	_challenge_brace_at = 0.0
	_handoff_at = -1.0
	_handoff_duration = 0.0
	P.set_value("cam.mode", "first")
	player.reset(Transform3D(Basis(Vector3.UP, -PI * 0.5), (Lift.ROOF + Lift.CABIN_STOP) * U))
	player.rig.follow_platform_height = false
	cam.pitch = -0.034
	cam.set_first_person(false)
	_frame_arrival(player.rig.global_position, 0.0, 0.0)
	var hud = get_parent().get("hud")
	hud.show_cinematic_dialogue_only(true)
	hud.show()
	_sync_duelist_hud()


func is_in_cinematic() -> bool:
	return state in ["lift_arrival", "roof_egress", "roof_departure"]


func skip_cinematic() -> void:
	if state == "lift_arrival":
		_arrival_time = maxf(_arrival_time, WALK_STOP)
		_move_lift(0.0)
		var rig = player.rig
		rig.global_position = _arrival_feet(WALK_STOP)
		rig.ground_height = rig.global_position.y
		_duelist.skip_scripted_intro()
		_finish_arrival()
	elif state in ["roof_egress", "roof_departure"]:
		TurnEnemyAudio.stop_voice()
		_speech_for = 0.0
		if player != null and player.rig != null:
			player.rig.facing_override = false
			player.rig.move_command = Vector3.ZERO
		var hud = get_parent().get("hud")
		if hud != null:
			if hud.has_method("clear_message"):
				hud.clear_message()
			hud.show()
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		cam.camera.fov = P.getf("cam.first_fov")
		state = "finished"
		state_t = 0.0
		_sync_duelist_hud()


func step_cinematic(dt: float) -> bool:
	if state == "roof_egress":
		_step_egress(dt)
		return true
	if state == "roof_departure":
		_step_departure(dt)
		return true
	if state != "lift_arrival":
		return false
	var before := _arrival_time
	_arrival_time += dt
	var doors := smoothstep(0.42, DOOR_OPEN, _arrival_time) * (1.0 - smoothstep(3.55, 4.29, _arrival_time))
	_move_lift(doors)
	if before < 0.21 and _arrival_time >= 0.21:
		Snd.play_at("ping", Lift.ROOF * U, {"gain": 0.68})
	if before < 4.29 and _arrival_time >= 4.29:
		var doors_at := Lift.ROOF + Vector3(Lift.HALF_LENGTH, 1.25, 0.0)
		Snd.play_at("slam", doors_at * U, {"gain": 0.44, "rate": 1.05})
	var brace_progress := _step_arrival_dialogue(dt)
	var rig = player.rig
	var previous: Vector3 = rig.global_position
	var at := _arrival_feet(_arrival_time)
	rig.move_command = (at - _arrival_feet(before)) / maxf(dt, 0.001)
	rig.facing_override = true
	var arrival_yaw := lerpf(-PI * 0.5, ROOF_YAW, smoothstep(2.63, WALK_STOP, _arrival_time))
	rig.facing_heading = lerp_angle(arrival_yaw, _duelist_view_yaw(at), smoothstep(3.10, 5.65, _arrival_time))
	rig.advance(dt)
	rig.global_position = at
	EarthSet.resolve_feet(rig, previous, arena.solids)
	rig.weapon_xf = rig.weapon_spin.global_transform
	var handoff := _arrival_handoff(brace_progress)
	_frame_arrival(rig.global_position, brace_progress, handoff)
	if handoff >= 1.0 and brace_progress >= 1.0:
		_finish_arrival()
	return true


func _step_arrival_dialogue(dt: float) -> float:
	_tick_speech(dt)
	if _arrival_time >= DIALOGUE_AT and _speech_for <= 0.0 and _dialogue_step < 2:
		var line := _dialogue_step
		_say(line, 3.20 if line == 0 else 2.35)
		_opening_line_at = _arrival_time
		_opening_line_duration = _speech_for
		if line == 1:
			_challenge_brace_at = clampf(_opening_line_duration - 2.0, 0.0, CHALLENGE_BRACE_AT) \
				if _opening_line_duration > 2.35 else 0.0
	if _arrival_time < DOOR_OPEN:
		return 0.0
	var age := _arrival_time - _opening_line_at
	var challenge := _dialogue_step == 2
	var settle := challenge and age >= _challenge_brace_at - CHALLENGE_SETTLE_LEAD
	var brace_limit := Duelist.INTRO_HANDOFF_AGE
	if challenge and _speech_for > 0.0:
		brace_limit = Duelist.INTRO_PLANTED_AGE if age >= _challenge_brace_at else 0.0
	return _duelist.step_scripted_intro(dt, settle, brace_limit)


func _arrival_handoff(brace_progress: float) -> float:
	if _handoff_at < 0.0:
		var brace_age := brace_progress * Duelist.INTRO_HANDOFF_AGE
		# The brace clip starts lowering after its initial weight transfer.
		if brace_age < HANDOFF_BRACE_START:
			return 0.0
		_handoff_at = _arrival_time
		var charge_lead := Duelist.INTRO_HANDOFF_AGE - Duelist.INTRO_PLANTED_AGE
		_handoff_duration = maxf(HANDOFF_MIN_DURATION, maxf(_speech_for + charge_lead,
			Duelist.INTRO_HANDOFF_AGE - brace_age))
	# Follow one time curve even while the low pose waits for the voice to finish.
	return smoothstep(0.0, _handoff_duration, _arrival_time - _handoff_at)


func _finish_arrival() -> void:
	TurnEnemyAudio.stop_voice()
	_dialogue_step = 2
	_speech_for = 0.0
	var rig = player.rig
	rig.move_command = Vector3.ZERO
	rig.facing_override = false
	cam.yaw = _duelist_view_yaw(rig.global_position)
	cam.pitch = -0.06
	rig.heading = cam.yaw
	rig.rotation.y = cam.yaw
	rig.weapon_xf = rig.weapon_spin.global_transform
	P.set_value("cam.mode", "first")
	cam.set_first_person(true)
	cam.snap(arena)
	state = "fight"
	state_t = 0.0
	var hud = get_parent().get("hud")
	hud.clear_message()
	hud.show_cinematic_dialogue_only(false)
	hud.show()
	_sync_duelist_hud()


func _step_egress(dt: float) -> void:
	_tick_speech(dt)
	var rig = player.rig
	var previous: Vector3 = rig.global_position
	rig.move_command = Vector3.ZERO
	rig.advance(dt)
	EarthSet.resolve_feet(rig, previous, arena.solids)
	rig.weapon_xf = rig.weapon_spin.global_transform
	cam.step(dt, arena)
	super.step(dt, context())
	var settled: bool = rig.jump_state in ["GROUND", "LANDING"] and not rig.is_attacking and rig.dash_time <= 0.0
	if _speech_for <= 0.0 and (settled or state_t >= 4.2):
		_begin_departure()


func _begin_departure() -> void:
	state = "roof_departure"
	_departure_time = 0.0
	_departure_speed = 0.0
	_departure_stall = 0.0
	_departure_settle = 0.0
	_departure_camera = cam.camera.global_transform
	_departure_fov = cam.camera.fov
	_departure_was_first = cam.first_person
	_departure_route = []
	var feet: Vector3 = player.rig.global_position
	# The route is on the deck. A player stranded on equipment can still advance via the loader.
	if feet.y <= DEPARTURE_STEP and not EarthSet.has_left_deck(feet, arena.bounds):
		var route: Array = nav.path(feet, Vector3.ZERO, 1.2, DEPARTURE_STEP)
		if not route.is_empty() and route[-1].distance_to(Vector3.ZERO) < 0.08:
			_departure_route = route.duplicate()
	_sync_duelist_hud()
	get_parent().get("hud").hide()


func _step_departure(dt: float) -> void:
	_departure_time += dt
	var rig = player.rig
	var previous: Vector3 = rig.global_position
	var stride := Vector3.ZERO
	var yaw := Roof.PARKOUR_YAW
	if not _departure_route.is_empty():
		var waypoint: Vector3 = _departure_route[0]
		var offset := (waypoint - previous).slide(Vector3.UP)
		var pace := DEPARTURE_TOP_SPEED
		if _departure_route.size() == 1:
			pace = minf(pace, sqrt(2.0 * DEPARTURE_ACCEL * offset.length()))
		_departure_speed = move_toward(_departure_speed, pace, DEPARTURE_ACCEL * dt)
		stride = offset.limit_length(_departure_speed * dt)
		if offset.length() > 0.1:
			yaw = atan2(-offset.x, -offset.z)
	cam.yaw = rotate_toward(cam.yaw, yaw, DEPARTURE_TURN_SPEED * dt)
	cam.pitch = move_toward(cam.pitch, PARKOUR_PITCH, 1.2 * dt)
	rig.move_command = stride / maxf(dt, 0.001)
	rig.facing_override = true
	rig.facing_heading = cam.yaw
	rig.advance(dt)
	rig.global_position = Vector3(previous.x + stride.x, rig.global_position.y, previous.z + stride.z)
	EarthSet.resolve_feet(rig, previous, arena.solids)
	rig.weapon_xf = rig.weapon_spin.global_transform
	if not _departure_route.is_empty():
		var feet: Vector3 = rig.global_position
		if (feet - _departure_route[0]).slide(Vector3.UP).length() < 0.025:
			_departure_route.pop_front()
			_departure_stall = 0.0
		elif (feet - previous).slide(Vector3.UP).length() < 0.006:
			_departure_stall += dt
			if _departure_stall >= 0.6:
				_departure_route.clear()
		else:
			_departure_stall = 0.0
	var eye: Transform3D = cam.fp_transform()
	if not _departure_was_first:
		var eye_blend := smoothstep(0.06, 0.92, _departure_time)
		eye = _departure_camera.interpolate_with(eye, eye_blend)
		cam.camera.fov = lerpf(_departure_fov, P.getf("cam.first_fov"), eye_blend)
		if eye_blend > 0.76 and not cam.first_person:
			cam.set_first_person(true)
	cam.camera.global_transform = eye
	super.step(dt, context())
	if _departure_route.is_empty() and absf(angle_difference(cam.yaw, Roof.PARKOUR_YAW)) < 0.015 \
			and is_equal_approx(cam.pitch, PARKOUR_PITCH):
		_departure_settle += dt
	if _departure_settle >= 0.24 and (_departure_was_first or _departure_time >= 0.92):
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		cam.camera.fov = P.getf("cam.first_fov")
		state = "finished"


func _arrival_feet(t: float) -> Vector3:
	var stride := smoothstep(WALK_START, WALK_STOP, t)
	return (Lift.ROOF + Lift.CABIN_STOP.lerp(Lift.ROOF_STOP, stride)) * U


func _frame_arrival(feet_world: Vector3, brace_progress: float, handoff: float) -> void:
	var t := _arrival_time
	var feet := feet_world / U
	var across_sill := smoothstep(1.89, 3.15, t)
	var step_out := smoothstep(1.53, 3.19, t)
	var side := lerpf(1.01, 0.78, across_sill)
	var eye := (feet + Vector3(lerpf(-0.90, -1.60, step_out), lerpf(1.97, 1.84, step_out), -side)) * U
	var target := (feet + Vector3(2.10, lerpf(1.51, 1.19, step_out), 0.14 + 0.51 * step_out)) * U
	var follow := Transform3D(Basis.looking_at(target - eye), eye)

	var line_age := maxf(0.0, t - _opening_line_at)
	var line_progress := line_age / maxf(0.1, _opening_line_duration) if _dialogue_step > 0 else 0.0
	var shot := _dialogue_shot(line_progress)
	var reveal := smoothstep(2.85, DUELIST_REVEAL_END, t) if shot == ArrivalShot.DUELIST else 1.0
	var shot_eye := Vector3(-4.10, 1.75, 1.95)
	var shot_target := _duelist.ground_position() + Vector3.UP * 1.32 * U
	var shot_fov := 50.0
	match shot:
		ArrivalShot.DUELIST:
			shot_eye = shot_eye.lerp(Vector3(-3.6, 1.63, 1.42), smoothstep(0.0, REACTION_CUT, line_progress))
		ArrivalShot.PLAYER:
			var drift := smoothstep(REACTION_CUT, GUARD_CUT, line_progress)
			shot_eye = feet + Vector3(2.5, 1.83, -1.43).lerp(Vector3(2.28, 1.77, -1.15), drift)
			shot_target = feet_world + Vector3.UP * 1.58 * U
			shot_fov = 46.0
		ArrivalShot.GUARD:
			var drift := smoothstep(GUARD_CUT, WIDE_CUT, line_progress)
			var guard := (enemies[0].ground_position() as Vector3) / U
			shot_eye = guard + Vector3(-2.60, 1.47, 3.08).lerp(Vector3(-2.05, 1.50, 2.94), drift)
			shot_target = (guard + Vector3(0.0, 1.19, 0.0)) * U
			shot_fov = 47.0
		ArrivalShot.WIDE:
			var drift := smoothstep(WIDE_CUT, 1.0, line_progress)
			shot_eye = Vector3(-14.1, 6.0, 8.95).lerp(Vector3(-13.0, 6.38, 8.1), drift)
			shot_target = Vector3(-2.9, 0.81, -0.1) * U
			shot_fov = 59.0
		ArrivalShot.CHALLENGE:
			var drift := smoothstep(0.0, 0.44, line_progress)
			shot_eye = Vector3(-4.05, 1.59, 0.57).lerp(Vector3(-3.40, 1.54, 0.18), drift)
			shot_target.y = lerpf(1.30, 0.91, brace_progress) * U
			shot_fov = 49.0
	shot_eye *= U
	var dialogue_view := Transform3D(Basis.looking_at(shot_target - shot_eye), shot_eye)

	cam.yaw = lerp_angle(lerpf(-PI * 0.5, ROOF_YAW, step_out), _duelist_view_yaw(feet_world), handoff)
	cam.pitch = lerpf(-0.034, -0.06, handoff)
	var view := follow.interpolate_with(dialogue_view, reveal).interpolate_with(cam.fp_transform(), handoff)
	# Keep the returning camera above the near shoulder until it reaches the eye.
	view.origin += Vector3(0.0, 0.27, -0.22) * (sin(PI * handoff) * U)
	if handoff >= 0.86 and not cam.first_person:
		cam.set_first_person(true)
	cam.camera.global_transform = view
	var film_fov := lerpf(lerpf(61.0, 69.0, step_out), shot_fov, reveal)
	cam.camera.fov = lerpf(film_fov, P.getf("cam.first_fov"), handoff)


func _dialogue_shot(line_progress: float) -> ArrivalShot:
	if _dialogue_step == 2:
		return ArrivalShot.CHALLENGE
	if line_progress < REACTION_CUT:
		return ArrivalShot.DUELIST
	if line_progress < GUARD_CUT:
		return ArrivalShot.PLAYER
	if line_progress < WIDE_CUT:
		return ArrivalShot.GUARD
	return ArrivalShot.WIDE


func _duelist_view_yaw(feet: Vector3) -> float:
	var toward := _duelist.ground_position() - feet
	return atan2(-toward.x, -toward.z)


func _move_lift(amount: float) -> void:
	if Lift.open(arena.lift, arena.solids, geometry, amount):
		nav = NavField.build(arena, Roof.nav_spec(arena))


func _spawn_enemies() -> void:
	for p: Vector3 in [Vector3(-4.0, 0, -7.0), Vector3(6.0, 0, 4.8)]:
		var unit := Sentinel.new()
		_register(unit, p * U)
		unit.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
	_spawn_duelist()


func _spawn_enemies_async(_loading: Node = null) -> void:
	var tree := get_tree()
	for p: Vector3 in [Vector3(-4.0, 0, -7.0), Vector3(6.0, 0, 4.8)]:
		var unit := Sentinel.new()
		_register(unit, p * U)
		unit.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		if tree != null:
			await tree.process_frame
	_spawn_duelist()
	if tree != null:
		await tree.process_frame


func _spawn_duelist() -> void:
	var duelist := Duelist.new()
	duelist.level = self
	add_child(duelist)
	duelist.setup_duelist(player, [], arena.bounds, Vector3(2.8, 0, -2.8) * U, 3.0, PI)
	var blade := BladeTerrain.new()
	duelist.terrain_blade_step = _constrain_duelist_blade.bind(blade)
	duelist.terrain_blade_reset = blade.reset
	duelist.rig.blade_effect_endpoint = _terrain_blade_endpoint
	enemies.append(duelist)
	_duelist = duelist


func _register(unit: Node3D, p: Vector3) -> void:
	add_child(unit)
	unit.level = self
	unit.position = p
	unit.spawn_xf = unit.global_transform
	unit.spawn_rig_xf = unit.rig.transform
	enemies.append(unit)


func can_advance() -> bool:
	return state == "finished"


func player_can_act() -> bool:
	return state == "fight"


func _sync_duelist_hud() -> void:
	var host := get_parent()
	if host == null:
		return
	var hud = host.get("hud")
	if hud == null or not hud.has_method("set_boss_health"):
		return
	if hud.has_method("set_boss_phase"):
		hud.set_boss_phase("", "", 0.0, false)
	if state == "fight" and _duelist != null and is_instance_valid(_duelist) and _duelist.alive and _duelist.hp > 0.0:
		hud.set_boss_health(_duelist.display_name, _duelist.hp, _duelist.max_hp)
	else:
		hud.set_boss_health("", 0.0, 0.0)


func on_enemy_died(_enemy) -> void:
	if state == "fight" and alive_count() == 0:
		state = "roof_egress"
		state_t = 0.0
		projectiles.clear_all.call_deferred()
		if _dialogue_step < 4:
			_say(3, 2.30)
	_sync_duelist_hud()


func step(dt: float, ctx: Dictionary) -> void:
	if player_can_act():
		_step_interactions()
	_tick_speech(dt)
	if player_can_act() and is_instance_valid(_duelist) and _monster_audit.is_empty():
		if not _duelist.alive and _dialogue_step < 4:
			_say(3, 2.30)
		elif _dialogue_step == 2 and _speech_for <= 0.0 and _duelist.hp <= _duelist.max_hp * 0.67:
			_say(2, 2.40)
	super.step(dt, ctx)
	_sync_duelist_hud()


func _tick_speech(dt: float) -> void:
	if _speech_for > 0.0:
		_speech_for = maxf(0.0, _speech_for - dt)


func _say(line: int, time: float) -> void:
	_dialogue_step = line + 1
	var voice_cue := String(DUELIST_VOICE[line]) if line >= 0 and line < DUELIST_VOICE.size() else ""
	var vlen := TurnEnemyAudio.play_voice(voice_cue) if not voice_cue.is_empty() else 0.0
	var dur := maxf(time, vlen + 0.25)
	_speech_for = dur
	var hud = get_parent().get("hud")
	if hud != null and hud.has_method("show_message"):
		hud.show_message(_duelist.display_name, DUELIST_TEXT[line], false, dur)


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func constrain_player(previous: Vector3) -> void:
	EarthSet.resolve_feet(player.rig, previous, arena.solids)
	if EarthSet.has_left_deck(player.rig.global_position, arena.bounds):
		player.invuln = 0.0
		player.hurt(9999.0, Vector3.UP, "坠出设备屋面")


func _clamp_enemy(_enemy) -> void:
	pass


func _constrain_duelist_blade(rig, dt: float, strike: int, blade: BladeTerrain) -> Dictionary:
	var authored: Transform3D = rig.weapon_spin.global_transform
	var shoulder: Vector3 = rig.arms[1]["shoulder"].global_position
	var was_recovering := blade.recovering
	var pose := blade.advance(geometry, authored,
		Vector2(rig.BLADE_START, rig.BLADE_END), shoulder, dt, strike,
		rig.get("blade_proxy"))
	if blade.recovering or not pose.is_equal_approx(authored):
		rig.apply_terrain_blade(pose, blade.shoulder_recoil())
	return {"was_recovering": was_recovering, "recovering": blade.recovering, "impact": blade.impact}


func _terrain_blade_endpoint(from: Vector3, to: Vector3) -> Vector3:
	if from.is_equal_approx(to) or geometry == null:
		return to
	var hit: Dictionary = geometry.raycast(from, to)
	if hit.is_empty():
		return to
	var point: Vector3 = hit["point"]
	return from.move_toward(point, maxf(0.0, from.distance_to(point) - 0.025))


func terrain_blade_clear(from: Vector3, to: Vector3) -> bool:
	return _terrain_blade_endpoint(from, to).is_equal_approx(to)


func duelist_ground_move(from: Vector3, to: Vector3) -> Vector3:
	return nav.move_supported(from, to, 2.0, 0.44, 0.48)


func duelist_route_point(from: Vector3, to: Vector3, flowing := false) -> Vector3:
	if flowing:
		return nav.route_pull(from, to, 2.0, 3.2, 0.44, 0.48)
	return nav.next_waypoint(from, to, 2.0, 0.44)


func duelist_can_strike(from: Vector3, to: Vector3) -> bool:
	return absf(from.y - to.y) < 1.05 and melee_clear(from + Vector3.UP * 2.3, to + Vector3.UP * 2.3)


func duelist_needs_route(from: Vector3, to: Vector3) -> bool:
	return not duelist_can_strike(from, to)


func duelist_on_stairs(_at: Vector3) -> bool:
	return false


func duelist_stair_lane(_at: Vector3) -> Vector2:
	return Vector2.INF


func duelist_floor_normal(at: Vector3, _ceiling: float) -> Vector3:
	return nav.normal_at(at)


func duelist_can_rush(_from: Vector3, _goal: Vector3, _clearance: float) -> bool:
	return false


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and player_can_act() and not get_parent()._menus_open():
		_interaction = true


func _step_interactions() -> void:
	var used := _interaction
	_interaction = false
	for i in arena.fixtures.size():
		var f: Dictionary = arena.fixtures[i]
		var at: Vector3 = f.hint.global_position
		var nearby: bool = player.rig.global_position.distance_to(at) < 3.1 * U
		if not nearby or not cam.camera.is_position_in_frustum(at) or not melee_clear(cam.camera.global_position, at):
			f.hint.hide()
			continue
		KeycapPrompt.present(f.hint, B.event_text("interact"))
		if not used:
			continue
		used = false
		f.on = not f.on
		f.screen.material_override.emission_energy_multiplier = 2.5 if f.on else 1.76
		if i == 0:
			for lamp: OmniLight3D in arena.lamps:
				lamp.light_energy = float(lamp.get_meta(&"roof_base_energy")) * (1.45 if f.on else 1.0)
		else:
			arena.relay_lamp.visible = f.on
		Snd.play_at("ping", at, {"pos": at, "gain": 0.37})


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	return cam.camera.is_position_in_frustum(enemy.center()) and melee_clear(cam.camera.global_position, enemy.center())


func _bind_audit_duelist_blade(duelist) -> void:
	var blade := BladeTerrain.new()
	duelist.terrain_blade_step = _constrain_duelist_blade.bind(blade)
	duelist.terrain_blade_reset = blade.reset
	duelist.rig.blade_effect_endpoint = _terrain_blade_endpoint


func setup_random_monster_collision_test(seed_override := -1) -> void:
	if is_in_cinematic():
		skip_cinematic()
	var center_p := _duelist.ground_position() if is_instance_valid(_duelist) else (Vector3(2.8, 0.0, -2.8) * U)
	_clear_enemies()
	var p_pos := _arrival_feet(WALK_STOP)
	player.reset(Transform3D(Basis.IDENTITY, p_pos))
	player.rig.ground_height = p_pos.y
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(5)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("roof_entry", 5, s_val, false)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var rad := arng.randf_range(0.15, 0.60) if i < 3 else arng.randf_range(1.2, 4.0)
		var ang := arng.randf_range(0.0, TAU)
		var sp := MonsterAudit.snap_to_walkable(nav, center_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		var u_sp := _spawn_audit_ground_mob(roster[i], sp, i, PI)
		if roster[i] == "duelist" and not is_instance_valid(_duelist):
			_duelist = u_sp
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies)
