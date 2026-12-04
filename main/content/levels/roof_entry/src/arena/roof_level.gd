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
const VIEW_END := 4.56
const ARRIVAL_END := 4.75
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

var _duelist: Node3D
var _dialogue_step := 0
var _speech_for := 0.0
var _interaction := false
var _arrival_time := 0.0
var _arrival_started := false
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
	if hud != null:
		hud.show()
		if hud.has_method("clear_message"):
			hud.clear_message()
	_move_lift(0.0)
	_dialogue_step = 0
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


func arrive_from_street() -> void:
	if state == "lift_arrival":
		return
	_arrival_started = true
	state = "lift_arrival"
	_arrival_time = 0.0
	P.set_value("cam.mode", "first")
	player.reset(Transform3D(Basis(Vector3.UP, -PI * 0.5), (Lift.ROOF + Lift.CABIN_STOP) * U))
	player.rig.follow_platform_height = false
	cam.pitch = -0.034
	cam.set_first_person(false)
	_frame_arrival(player.rig.global_position)
	get_parent().get("hud").hide()


func is_in_cinematic() -> bool:
	return state in ["lift_arrival", "roof_egress", "roof_departure"]


func skip_cinematic() -> void:
	if state == "lift_arrival":
		_arrival_time = ARRIVAL_END
		_move_lift(0.0)
		var rig = player.rig
		rig.facing_override = false
		rig.move_command = Vector3.ZERO
		rig.global_position = _arrival_feet(ARRIVAL_END)
		rig.ground_height = rig.global_position.y
		rig.heading = ROOF_YAW
		rig.rotation.y = ROOF_YAW
		rig.weapon_xf = rig.weapon_spin.global_transform
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		cam.yaw = ROOF_YAW
		cam.pitch = 0.0
		cam.snap(arena)
		state = "fight"
		state_t = 0.0
		var hud = get_parent().get("hud")
		if hud != null:
			hud.show()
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
	var rig = player.rig
	var previous: Vector3 = rig.global_position
	var at := _arrival_feet(_arrival_time)
	rig.move_command = (at - _arrival_feet(before)) / maxf(dt, 0.001)
	rig.facing_override = true
	rig.facing_heading = lerpf(-PI * 0.5, ROOF_YAW, smoothstep(2.63, WALK_STOP, _arrival_time))
	rig.advance(dt)
	rig.global_position = at
	EarthSet.resolve_feet(rig, previous, arena.solids)
	rig.weapon_xf = rig.weapon_spin.global_transform
	_frame_arrival(rig.global_position)
	if _arrival_time >= ARRIVAL_END:
		state = "fight"
		state_t = 0.0
		get_parent().get("hud").show()
	return true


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


func _frame_arrival(feet_world: Vector3) -> void:
	var t := _arrival_time
	var feet := feet_world / U
	var across_sill := smoothstep(1.89, 3.15, t)
	var step_out := smoothstep(1.53, 3.19, t)
	var handoff := smoothstep(3.22, VIEW_END, t)
	cam.yaw = lerpf(-PI * 0.5, ROOF_YAW, step_out)
	cam.pitch = lerpf(-0.034, 0.045, step_out)
	var side := lerpf(1.01, 0.78, across_sill)
	var eye := (feet + Vector3(lerpf(-0.90, -1.60, step_out), lerpf(1.97, 1.84, step_out), -side)) * U
	var target := (feet + Vector3(2.10, lerpf(1.51, 1.19, step_out), 0.14 + 0.51 * step_out)) * U
	var follow := Transform3D(Basis.looking_at(target - eye), eye)
	var first_view: Transform3D = cam.fp_transform()
	if handoff >= 0.79 and not cam.first_person:
		cam.set_first_person(true)
	var view := follow.interpolate_with(first_view, handoff)
	# Clear the near shoulder before settling at eye level.
	view.origin += Vector3(0.0, 0.37, -0.26) * (sin(PI * handoff) * U)
	cam.camera.global_transform = view
	cam.camera.fov = lerpf(lerpf(61.0, 72.0, step_out), P.getf("cam.first_fov"), handoff)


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
	duelist.setup_duelist(player, [], arena.bounds, Vector3(2.8, 0, -2.8) * U, 3.0)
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


func on_enemy_died(_enemy) -> void:
	if state == "fight" and alive_count() == 0:
		state = "roof_egress"
		state_t = 0.0
		projectiles.clear_all.call_deferred()
		if _dialogue_step < 4:
			_say(3, 2.30)


func step(dt: float, ctx: Dictionary) -> void:
	if player_can_act():
		_step_interactions()
	_tick_speech(dt)
	var feet: Vector3 = player.rig.global_position
	if player_can_act():
		if not _duelist.alive and _dialogue_step < 4:
			_say(3, 2.30)
		elif feet.x > -9.0 * U and _dialogue_step == 0:
			_say(0, 3.2)
		elif _dialogue_step == 1 and _speech_for <= 0.0:
			_say(1, 2.35)
		elif _dialogue_step == 2 and _speech_for <= 0.0 and _duelist.hp <= _duelist.max_hp * 0.67:
			_say(2, 2.40)
	super.step(dt, ctx)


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
