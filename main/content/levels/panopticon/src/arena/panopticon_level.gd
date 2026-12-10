extends "res://src/game/level.gd"

const Phantom = preload("res://src/game/shard_encounter.gd")
const Ending = preload("res://panopticon/src/arena/panopticon_ending.gd")
const Archive = preload("res://panopticon/src/arena/panopticon_archive.gd")
const SceneArena = preload("res://panopticon/src/arena/panopticon_arena.gd")
const MoveSolver = preload("res://core/move_solver.gd")
const KeycapPrompt = preload("res://ui/interaction/keycap_prompt.gd")
const BODY_RADIUS := 1.10
const BODY_HEIGHT := 3.80

var _ending := Ending.new()
var _reader := Archive.new()
var _reader_hud_visible := false
var _scan_inside := false
var _scan_clock := -1.0
var _armed := false
var _recorded_audio: Node
var _energy_hum: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()


func start_level() -> void:
	if _reader.visible and _reader.get_parent() != null:
		var hud: CanvasLayer = get_parent().get("hud")
		hud.visible = _reader_hud_visible
	super.start_level()
	_post_start_level()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	if _reader.visible and _reader.get_parent() != null:
		var hud: CanvasLayer = get_parent().get("hud")
		hud.visible = _reader_hud_visible
	await super.start_level_async(loading)
	_post_start_level()


func _post_start_level() -> void:
	# The room resolves ledges against solids after the shared controller advances.
	player.rig.follow_platform_height = false
	projectiles.clear_all()
	_armed = false
	arena["camera_geometry"] = geometry
	arena["control"]["archive_prompt"].hide()
	set_airlock_doors(0.0, 0.0)
	arena["scan"]["beam"].hide()
	_scan_inside = false
	_scan_clock = -1.0
	if _ending.get_parent() == null:
		add_child(_ending)
	if _reader.get_parent() == null:
		add_child(_reader)
	_reader.hide()
	_ending.reset(arena)
	_recorded_audio = get_node_or_null("/root/TurnEnemyAudio")
	if _recorded_audio != null:
		_recorded_audio.stop_one_shots(self)
		if _energy_hum == null:
			_energy_hum = _recorded_audio.make_level_loop(arena["energy_eye"], "energy_eye_hum_loop")
	arena["experiment_panel"]["prompt_label"].hide()
	arena["experiment_panel"]["experiment"].reset_experiment()
	if "--panopticon-after-flashback" in TurnSession.level_arguments():
		_start_after_flashback()
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func _start_after_flashback() -> void:
	for enemy in enemies:
		enemy.alive = false
		enemy.hide()
	_armed = true
	state = "return_console"
	var control: Dictionary = arena["control"]
	var station_basis: Basis = control["station_basis"]
	var stand: Vector3 = control["stand"]
	var entry := stand + station_basis * Vector3(-1.04, 0, 0.56)
	player.reset(Transform3D(Basis(Vector3.UP, control["facing_yaw"] - 0.58), entry))
	cam.snap(arena)
	_ending.start_after_flashback(self, cam.fp_transform(), cam.camera, get_parent().get("hud"), player.rig)


func set_airlock_doors(inner: float, outer: float) -> void:
	var changed: Vector2i = arena["airlock"].set_doors(inner, outer, geometry)
	if changed.x != 0:
		geometry = LevelGeometry.build(arena)
		arena["camera_geometry"] = geometry
	if changed.y != 0:
		nav = NavField.build(arena, SceneArena.nav_spec(arena))


func _spawn_enemies() -> void:
	for i in 3:
		_spawn_phantom_at(i)


func _spawn_enemies_async(_loading: Node = null) -> void:
	var tree := get_tree()
	for i in 3:
		_spawn_phantom_at(i)
		if tree != null:
			await tree.process_frame


func _spawn_phantom_at(i: int) -> void:
	var enemy := Phantom.new()
	enemy.level = self
	enemy.anchor_index = i
	add_child(enemy)
	enemy.global_position = arena["anchors"][i]
	enemy.spawn_xf = enemy.global_transform
	enemy.spawn_rig_xf = enemy.rig.transform
	enemies.append(enemy)


func _clamp_enemy(_enemy) -> void:
	# Shard Phantom only travels between grounded, validated socket positions.
	pass


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func phase_visible(enemy) -> bool:
	for offset: Vector3 in [Vector3(0, 0.45, 0), Vector3(0, 1.6, 0),
			Vector3(-0.75, 0.35, 0), Vector3(0.75, 0.35, 0)]:
		var sample: Vector3 = enemy.center() + offset
		if cam.camera.is_position_in_frustum(sample) and melee_clear(cam.camera.global_position, sample):
			return true
	return false


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func choose_phase_point(enemy) -> int:
	var choices: Array[int] = []
	var close: Vector3 = player.rig.global_position
	var start: Vector3 = enemy.ground_position() + Vector3.UP * 2.25
	for i in arena["anchors"].size():
		var at: Vector3 = arena["anchors"][i]
		var distance: float = at.distance_to(close)
		if i == enemy.anchor_index or distance < 4.2 or distance > 48.0:
			continue
		if not nav.can_stand(at, BODY_RADIUS) or not geometry.segment_clear(start, at + Vector3.UP * 2.25, 0.85):
			continue
		var occupied := false
		for other in enemies:
			if other == enemy or not other.alive:
				continue
			if other.anchor_index == i or other.get("_destination") == i:
				occupied = true
				break
		if not occupied:
			choices.append(i)
	if choices.is_empty():
		return -1
	return enemy.pick_behind_anchor(choices) if enemy.has_method("pick_behind_anchor") else choices[_rng.randi_range(0, choices.size() - 1)]


func on_enemy_died(_enemy) -> void:
	if alive_count() == 0 and state in ["intro", "fight"]:
		state = "explore"
		state_t = 0.0


func can_advance() -> bool:
	return _armed and state == "finished"


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	_step_checkpoint(dt)
	var experiment_panel: Dictionary = arena["experiment_panel"]
	experiment_panel["prompt_label"].hide()
	var control: Dictionary = arena["control"]
	var archive_prompt: Label3D = control["archive_prompt"]
	archive_prompt.hide()
	if not player.alive or _armed:
		return
	var eye := cam.fp_transform()
	var facing := -eye.basis.z
	var nearest: Dictionary = {}
	var distance := INF
	var devices := [experiment_panel]
	if state == "explore":
		devices.append({"prompt_label": archive_prompt, "stand": control["stand"]})
	for device: Dictionary in devices:
		var target: Vector3 = device["prompt_label"].global_position
		var offset := target - eye.origin
		var gap := offset.length()
		if gap >= distance or gap > 6.0 or facing.dot(offset.normalized()) < 0.56:
			continue
		if (player.rig.global_position - device["stand"]).length() > 4.35:
			continue
		if not melee_clear(eye.origin, target):
			continue
		nearest = device
		distance = gap
	if nearest.is_empty():
		return
	var prompt: Label3D = nearest["prompt_label"]
	KeycapPrompt.present(prompt, B.event_text("interact"))
	if not B.just("interact"):
		return
	if nearest.has("experiment"):
		var motor_at: Vector3 = nearest["experiment"].toggle_shutter()
		if _recorded_audio != null:
			_recorded_audio.play_level_at(self, "shutter_motor", motor_at, Snd, 0.78)
		Snd.play_at("clang", prompt.global_position, {"gain": 0.23})
		return
	Snd.play_at("ping", prompt.global_position, {"gain": 0.47})
	prompt.hide()
	var hud: CanvasLayer = get_parent().get("hud")
	_reader_hud_visible = hud.visible
	hud.hide()
	_reader.open()


func is_in_cinematic() -> bool:
	return _ending != null and _ending.running


func skip_cinematic() -> void:
	if _ending != null and _ending.running:
		if _ending.has_method("skip"):
			_ending.call("skip")
		state = "finished"


func step_cinematic(real_dt: float) -> bool:
	if _energy_hum != null:
		Snd.sync_params()
		_recorded_audio.update_level_loop(_energy_hum, Snd, 0.48)
	if _reader.visible:
		_reader.step(real_dt)
		if B.just("interact") and _reader.next():
			var hud: CanvasLayer = get_parent().get("hud")
			hud.visible = _reader_hud_visible
			_armed = true
			state = "memory"
			state_t = 0.0
			_ending.start_recall(cam.fp_transform(), cam.camera, hud, player.rig)
		return true
	if not _ending.running:
		return false
	if _ending.step(real_dt):
		state = "finished"
	return true


func _step_checkpoint(dt: float) -> void:
	var station: Dictionary = arena["scan"]
	var at: Vector3 = station["center"]
	var local: Vector3 = player.rig.global_position - at
	var inside := player.alive and absf(local.x) < 2.51 and absf(local.z) < 1.45 and local.y < 2.1
	var beam: Node3D = station["beam"]
	if inside and not _scan_inside:
		_scan_clock = 0.0
		beam.show()
		Snd.play_at("ping", at + Vector3.UP * 2.48, {"gain": 0.24})
	_scan_inside = inside
	if _scan_clock < 0.0:
		return
	_scan_clock += dt
	beam.position.y = at.y + lerpf(0.54, 5.14, smoothstep(0.0, 1.24, _scan_clock))
	if _scan_clock >= 1.24:
		_scan_clock = -1.0
		beam.hide()


func constrain_player(previous: Vector3) -> void:
	var rig = player.rig
	var target: Vector3 = rig.global_position
	var tank: Vector2 = arena["blade_center_cylinder"]
	var spec := {
		"solids": arena["solids"], "radius": BODY_RADIUS, "height": BODY_HEIGHT,
		"step_up": 0.5, "clamp_y": Vector2(0.0, 1e9),
		"circles": [{"c": Vector2(0, 0), "r": tank.x, "y1": tank.y}],
	}
	var resolved: Vector3 = MoveSolver.solve(previous, target, spec)
	var support := maxf(MoveSolver.floor_at(resolved, arena["solids"], BODY_RADIUS), 0.0)
	if target.y > previous.y and resolved.y < target.y - 0.025:
		rig.vertical_velocity = 0.0
	elif rig.jump_state == "AIR" and rig.vertical_velocity <= 0.0 and resolved.y <= support + 0.025:
		resolved.y = support
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	elif rig.jump_state in ["GROUND", "LANDING"]:
		if resolved.y <= support + 0.025:
			resolved.y = support
		else:
			rig.jump_state = "AIR"
			rig.jump_t = 0.0
			rig.vertical_velocity = 0.0
	rig.ground_height = support
	var delta: Vector3 = resolved - rig.global_position
	rig.global_position = resolved
	rig.weapon_xf.origin += delta
	player._swing_cur_xf.origin += delta


func setup_random_monster_collision_test(seed_override := -1) -> void:
	_clear_enemies()
	var p_pos := MonsterAudit.snap_to_walkable(nav, Vector3(0.0, 0.0, 52.0), Vector3(0.0, 0.0, 62.0), 0, 1.4)
	player.reset(Transform3D(Basis.IDENTITY, p_pos))
	player.rig.ground_height = 0.0
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(2)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("panopticon", 2, s_val, false)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	var center_p := MonsterAudit.snap_to_walkable(nav, Vector3(3.0, 0.0, 35.0), Vector3(-13.0, 0.0, 34.0), 0, 1.8)
	for i in roster.size():
		var rad := arng.randf_range(0.18, 0.65) if i < 3 else arng.randf_range(1.6, 5.4)
		var ang := arng.randf_range(0.0, TAU)
		var sp := center_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		sp = MonsterAudit.snap_to_walkable(nav, sp, center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		_spawn_audit_ground_mob(roster[i], sp, i, atan2(p_pos.x - sp.x, p_pos.z - sp.z))
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies)
