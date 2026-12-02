extends "res://src/game/level.gd"

const Street := preload("res://city_street/src/arena/street_arena.gd")
const Sentinel := preload("res://src/game/arc_encounter.gd")
const Sentry := preload("res://src/game/wheel_encounter.gd")
const Phantom := preload("res://src/game/shard_encounter.gd")
const U := Street.U
const WAVES := [
	[Vector3(26, 0, 2.5), Vector3(56, 0, -3.4)],
	[Vector3(102, 0, 5), Vector3(137, 0, 1), Vector3(157, 0, -3.9)],
	[Vector3(192, 0, -3), Vector3(226, 0, 11)],
]
const WAVE_STARTS := [0.0, 64.0, 166.0]

var _wave := 0
var _pursuers: Array[Node3D] = []
var _shot: Camera3D
var _chase_start := Vector3.ZERO
var _chase_time := 0.0
var _gate_fraction := 0.0
var _interaction := false
var _hud: CanvasLayer
var _pursuer_prewarm := 0.0


func start_level() -> void:
	_clear_enemies()
	super.start_level()
	player.rig.follow_platform_height = false
	arena["camera_geometry"] = geometry
	P.set_value("cam.mode", "first")
	cam.set_first_person(true)
	cam.camera.far = 1020.0 * U
	cam.pitch = -0.060
	cam.camera.make_current()
	cam.snap(arena)
	for e in _pursuers:
		e.hide()
	if _shot != null:
		_shot.queue_free()
		_shot = null
	_hud = get_parent().get("hud")
	_hud.show()
	state = "fight"
	state_t = 0.0
	_wave = 0
	_launch_wave()
	_interaction = false
	_pursuer_prewarm = 0.0
	_move_gate(0.0)
	for fixture: Dictionary in arena.fixtures:
		fixture.open = false
		fixture.hatch.position.y = fixture.closed_y
		fixture.marker.hide()
		if is_instance_valid(fixture.lamp):
			fixture.lamp.hide()


func _spawn_enemy(enemy, at: Vector3, setup_yaw := 0.0) -> void:
	add_child(enemy)
	enemy.level = self
	enemy.position = at
	if enemy is Sentry:
		enemy.setup_sentry(setup_yaw, 0.85)
		archers.append(enemy)
	elif enemy is Sentinel:
		enemy.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
	enemy.spawn_xf = enemy.global_transform
	enemy.spawn_rig_xf = enemy.rig.transform
	enemies.append(enemy)
	total_enemies += 1


func _launch_wave() -> void:
	var positions: Array = WAVES[_wave]
	match _wave:
		0:
			for at: Vector3 in positions:
				_spawn_enemy(Sentinel.new(), at * U)
		1:
			_spawn_enemy(Sentry.new(), positions[0] * U, PI * 0.5)
			_spawn_enemy(Sentinel.new(), positions[1] * U)
			_spawn_enemy(Sentry.new(), positions[2] * U, PI * 0.5)
		2:
			_spawn_enemy(Sentinel.new(), positions[0] * U)
			_spawn_enemy(Phantom.new(), arena.anchors[0])
			_spawn_enemy(Sentinel.new(), positions[1] * U)
	_wave += 1


func player_can_act() -> bool:
	return state in ["fight", "street_exit"]


func can_advance() -> bool:
	return state == "finished"


func on_enemy_died(_enemy) -> void:
	if state == "fight" and _wave == WAVES.size() and alive_count() == 0:
		state = "street_exit"


func step(dt: float, ctx: Dictionary) -> void:
	var at: Vector3 = player.rig.global_position / U
	if player_can_act():
		_step_fixtures(dt)
		if at.x >= WAVE_STARTS[-1] and _pursuers.size() < 6:
			_pursuer_prewarm -= dt
			if _pursuer_prewarm <= 0.0:
				_build_pursuer()
				_pursuer_prewarm = 0.12
		while _wave < WAVES.size() and at.x >= WAVE_STARTS[_wave]:
			_launch_wave()
	super.step(dt, ctx)
	if state == "street_exit" and at.x > 241.0 and absf(at.z) < 2.1 and at.y < 0.3:
		_start_chase()


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func _clamp_enemy(_enemy) -> void:
	# These three encounter adapters own their path and support via the field.
	pass


func phase_visible(enemy) -> bool:
	for offset in [Vector3.ZERO, Vector3.UP, Vector3.LEFT * 0.66, Vector3.RIGHT * 0.66]:
		var p: Vector3 = enemy.center() + offset
		if cam.camera.is_position_in_frustum(p) and melee_clear(cam.camera.global_position, p):
			return true
	return false


func choose_phase_point(enemy) -> int:
	var choices: Array[int] = []
	for i in arena.anchors.size():
		var at: Vector3 = arena.anchors[i]
		if i != enemy.anchor_index and at.distance_to(player.rig.global_position) >= 5.0 and nav.can_stand(at, 1.40):
			choices.append(i)
	return enemy.pick_behind_anchor(choices)


func constrain_player(previous: Vector3) -> void:
	Street.Set.resolve_feet(player.rig, previous, arena.solids)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and player_can_act() and not get_parent()._menus_open():
		_interaction = true


func _step_fixtures(dt: float) -> void:
	var used := _interaction
	_interaction = false
	for f: Dictionary in arena.fixtures:
		var hit: Vector3 = f.marker.global_position
		var nearby: bool = player.rig.global_position.distance_to(hit) < 3.4 * U and cam.camera.is_position_in_frustum(hit)
		f.marker.visible = nearby and melee_clear(cam.camera.global_position, hit)
		if f.marker.visible:
			f.marker.text = B.event_text("interact")
			if used:
				f.open = not f.open
				used = false
				if is_instance_valid(f.lamp):
					f.lamp.visible = f.open
				Snd.play_at("ping", hit, {"pos": hit, "gain": 0.38})
		var goal: float = f.closed_y + (1.48 * U if f.open else 0.0)
		f.hatch.position.y = move_toward(f.hatch.position.y, goal, dt * 2.75 * U)


func _move_gate(amount: float) -> void:
	_gate_fraction = amount
	var offset := Vector3.UP * amount * 4.20 * U
	arena.gate.position = arena.gate_origin + offset
	var previous: AABB = arena.solids[arena.gate_index]
	var box: AABB = arena.gate_closed
	box.position += offset
	arena.solids[arena.gate_index] = box
	if not box.position.is_equal_approx(previous.position):
		geometry.translate_box(previous, box.position - previous.position, arena.gate.global_transform)


func _build_pursuer() -> void:
	var unit := Sentinel.new()
	unit.hide()
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(unit)
	unit.rig.play_anim("run")
	_pursuers.append(unit)


func _start_chase() -> void:
	state = "street_chase"
	state_t = 0.0
	_chase_time = 0.0
	_chase_start = player.rig.global_position
	projectiles.clear_all()
	_hud.hide()
	for f: Dictionary in arena.fixtures:
		f.marker.hide()
	P.set_value("cam.mode", "third")
	cam.set_first_person(false)
	_shot = Camera3D.new()
	_shot.fov = 72.0
	_shot.far = cam.camera.far
	_shot.cull_mask = cam.camera.cull_mask
	add_child(_shot)
	_shot.make_current()
	while _pursuers.size() < 6:
		_build_pursuer()
	for unit in _pursuers:
		unit.show()
	_pose_chase(0.0)


func step_cinematic(dt: float) -> bool:
	if state != "street_chase":
		return false
	var before := _chase_time
	_chase_time += dt
	_move_gate(smoothstep(0.55, 1.46, _chase_time) * (1.0 - smoothstep(2.99, 3.69, _chase_time)))
	_pose_chase(dt)
	if before < 3.70 and _chase_time >= 3.70:
		var gate_at: Vector3 = arena.gate.global_position
		Snd.play_at("slam", gate_at, {"pos": gate_at, "gain": 0.88})
	if _chase_time >= 4.72:
		state = "finished"
		_hud.show()
	return true


func _chase_feet(t: float) -> Vector3:
	var run := smoothstep(1.48, 3.50, t)
	return _chase_start.lerp(Vector3(259.1, 0, 0) * U, run)


func _pose_chase(dt: float) -> void:
	var rig = player.rig
	var at := _chase_feet(_chase_time)
	rig.move_command = (at - _chase_feet(_chase_time - dt)) / maxf(dt, 0.001)
	rig.facing_override = true
	rig.facing_heading = -PI * 0.5
	rig.advance(dt)
	rig.global_position = at
	for i in _pursuers.size():
		var unit = _pursuers[i]
		var x := minf(246.1, 224.0 - float(i / 2) * 3.2 + _chase_time * 7.5)
		unit.position = Vector3(x, 0, ((i % 2) * 2.0 - 1.0) * (1.18 + float(i / 2) * 0.21)) * U
		unit.rig.rotation.y = PI * 0.5
		var clip := "run" if x < 245.9 else "idle"
		if unit.rig.current_anim != clip:
			unit.rig.play_anim(clip)
		unit.rig.set_track_speed(9.4, 9.4)
		unit.rig._process(dt)
	if _chase_time < 1.21:
		_shot.position = Vector3(clampf(_chase_start.x / U - 3.5, 237.9, 243.1), 3.36, (8.45 - _chase_time * 0.56) * (-1.0 if _chase_start.z > 0.0 else 1.0)) * U
		_shot.look_at((Vector3(lerpf(227.0 + _chase_time * 6.1, at.x / U, 0.60), 1.33, 0.1)) * U)
	else:
		var feet := at / U
		_shot.fov = 64.0
		var inside := smoothstep(2.46, 3.10, _chase_time)
		_shot.position = Vector3(feet.x - lerpf(3.9, 2.7, inside), 2.26, feet.z - lerpf(0.95, 0.52, inside)) * U
		_shot.look_at(Vector3(feet.x + 2.1, 1.40, 0.0) * U)
