extends "res://src/game/level.gd"

const BladeTerrain := preload("res://core/blade_terrain.gd")
const Caption := preload("res://ui/cinematic_caption.gd")
const Roof := preload("res://roof_entry/src/arena/roof_arena.gd")
const EarthSet := preload("res://city_street/src/arena/street_set.gd")
const Sentinel := preload("res://src/game/arc_encounter.gd")
const Duelist := preload("res://src/game/duelist_encounter.gd")
const U := Roof.U
const DUELIST_TEXT := [
	"即使经过初级的义体改造,你体内的神经信号传输速度仍然不到150m/s",
	"这样的你,接不住我的刀",
	"只有这点实力吗?太慢,太慢",
	"新人往往运气很好",
]

var _duelist: Node3D
var _dialogue_step := 0
var _speech: Label
var _speech_for := 0.0
var _interaction := false


func start_level() -> void:
	super.start_level()
	projectiles.clear_all()
	player.rig.follow_platform_height = false
	arena["camera_geometry"] = geometry
	cam.camera.far = 1060 * U
	cam.pitch = -0.06
	cam.snap(arena)
	_dialogue_step = 0
	_speech_for = 0.0
	_interaction = false
	if _speech == null:
		_speech = Caption.new()
		get_parent().get("hud").add_child(_speech)
	_speech.hide()
	for f: Dictionary in arena.fixtures:
		f.on = false
		f.hint.hide()
		f.screen.material_override.emission_energy_multiplier = 1.76
	for lamp: OmniLight3D in arena.lamps:
		lamp.light_energy = 2.92
	arena.relay_lamp.hide()
	state = "fight"


func _spawn_enemies() -> void:
	for p: Vector3 in [Vector3(18, 0, -4), Vector3(28, 0, 5.2)]:
		var unit := Sentinel.new()
		_register(unit, p * U)
		unit.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
	var duelist := Duelist.new()
	duelist.level = self
	add_child(duelist)
	duelist.setup_duelist(player, [], arena.bounds, Vector3(39, 0, -2.2) * U, 3.0)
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
	return state in ["fight", "roof_egress"]


func on_enemy_died(_enemy) -> void:
	if state == "fight" and alive_count() == 0:
		state = "roof_egress"


func step(dt: float, ctx: Dictionary) -> void:
	if player_can_act():
		_step_interactions()
	if _speech_for > 0.0:
		_speech_for = maxf(0.0, _speech_for - dt)
		_speech.visible = _speech_for > 0.0
	var feet: Vector3 = player.rig.global_position / U
	if player_can_act():
		if not _duelist.alive and _dialogue_step < 4:
			_say(3, 2.30)
		elif feet.x > 10.0 and _dialogue_step == 0:
			_say(0, 3.2)
		elif _dialogue_step == 1 and _speech_for <= 0.0:
			_say(1, 2.35)
		elif _dialogue_step == 2 and _speech_for <= 0.0 and _duelist.hp <= _duelist.max_hp * 0.67:
			_say(2, 2.40)
	super.step(dt, ctx)
	if state == "roof_egress" and feet.x >= Roof.EXIT.x and absf(feet.z) < 1.65 and feet.y >= 0.85:
		if _speech_for <= 0.0:
			state = "finished"


func _say(line: int, time: float) -> void:
	_dialogue_step = line + 1
	_speech.text = DUELIST_TEXT[line]
	_speech.show()
	_speech_for = time


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func constrain_player(previous: Vector3) -> void:
	EarthSet.resolve_feet(player.rig, previous, arena.solids, Roof.foot_support)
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
		f.hint.visible = player.rig.global_position.distance_to(at) < 3.1 * U and cam.camera.is_position_in_frustum(at) and melee_clear(cam.camera.global_position, at)
		if not f.hint.visible:
			continue
		f.hint.text = B.event_text("interact")
		if not used:
			continue
		used = false
		f.on = not f.on
		f.screen.material_override.emission_energy_multiplier = 2.5 if f.on else 1.76
		if i == 0:
			for lamp: OmniLight3D in arena.lamps:
				lamp.light_energy = 4.55 if f.on else 2.92
		else:
			arena.relay_lamp.visible = f.on
		Snd.play_at("ping", at, {"pos": at, "gain": 0.37})
