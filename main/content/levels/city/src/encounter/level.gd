extends LevelUnit
const SceneArena = preload("res://src/encounter/arena.gd")
const Sentinel = preload("res://src/game/arc_encounter.gd")
const Sentry = preload("res://src/game/wheel_encounter.gd")
const Phase = preload("res://src/game/shard_encounter.gd")
const LevelDeathField = preload("res://core/death_field.gd")
const MoveSolver = preload("res://core/move_solver.gd")
const ACTOR_RADIUS := 1.75
const PLAYER_RADIUS := 1.10
const PLAYER_HEIGHT := 3.80
var plunge_armed := false
var drop_start_height := 0.0
var was_airborne := false
var rng := RandomNumberGenerator.new()
var player_previous := Vector3.ZERO

func start_level(_idx: int) -> void:
	index = 0
	if arena_node == null:
		arena = SceneArena.build()
		arena_node = arena["node"]
		add_child(arena_node)
		preload("res://src/encounter/neon_gi.gd").install(arena_node,not arena["vertical"])
		_spawn_encounters()
	else:
		# 场景与敌人阵容固定：重生只复位，不重建（原实现敌人重 build 要几秒）
		for e in enemies:
			if is_instance_valid(e):
				e.respawn()
	if projectiles != null:
		projectiles.clear_all()
	player.rig.ground_height = arena["player_spawn"].origin.y
	player.reset(arena["player_spawn"])
	plunge_armed = false
	drop_start_height = player.rig.global_position.y
	if nav == null:
		nav = NavField.build(arena, SceneArena.nav_spec(arena))
		geometry = LevelGeometry.build(arena)
	player.rig.arena_bounds = Vector2.ZERO
	player_previous = player.rig.global_position
	cam.yaw = 0
	cam.pitch = -0.12
	cam.snap(arena)
	rng.randomize()
	LevelDeathField.install(self)
	total_enemies = enemies.size()
	state = "fight"
	state_t = 0
	Snd.set_arena(arena)
	if on_level_changed.is_valid():
		on_level_changed.call(0, arena["name_cn"], arena["hint"])


func _spawn_encounters() -> void:
	for entry in arena["encounters"]:
		var enemy
		match entry["kind"]:
			"phase":
				enemy = Phase.new()
				enemy.anchor_index = entry["pad"]
			"archer":
				enemy = Sentry.new()
			_:
				enemy = Sentinel.new()
		add_child(enemy)
		enemy.level = self
		enemy.global_position = arena["anchors"][entry["pad"]] if entry["kind"] == "phase" else entry["pos"]
		if entry["kind"] == "archer":
			enemy.setup_sentry(PI, 0.95 + float(archers.size()) * 0.35)
			archers.append(enemy)
		elif entry["kind"] == "mob":
			enemy.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		enemy.spawn_xf = enemy.global_transform
		if enemy.rig != null:
			enemy.spawn_rig_xf = enemy.rig.transform
		enemies.append(enemy)

func step(dt: float, ctx: Dictionary) -> void:
	state_t += dt
	if state == "fight":
		for enemy in enemies:
			enemy.step(dt, ctx)
	elif state == "clear":
		# Finish this independent room; never load the demo's next arena.
		for enemy in enemies:
			enemy.step(dt, ctx)
		if state_t > 1.4:
			state = "finished"
	elif state == "dead" and state_t > P.getf("rules.death_delay"):
		start_level(0)

func constrain_player() -> void:
	var rig = player.rig
	var resolved: Vector3 = MoveSolver.solve(player_previous, rig.global_position, {
		"solids": arena["solids"], "radius": PLAYER_RADIUS, "height": PLAYER_HEIGHT,
		"step_up": 0.5, "clamp_y": Vector2(0.0, SceneArena.CEILING - 5.0),
		"clamp_xz": Vector4(-SceneArena.HALF_WIDTH + 2.3, SceneArena.HALF_WIDTH - 2.3,
			-SceneArena.HALF_DEPTH + 2.3, SceneArena.HALF_DEPTH - 2.3),
	})
	if resolved.y < rig.global_position.y-0.01 and rig.vertical_velocity>0:
		rig.vertical_velocity = 0
	var floor_y := maxf(MoveSolver.floor_at(resolved, arena["solids"], PLAYER_RADIUS), 0.0)
	if rig.jump_state in ["GROUND","LANDING"]:
		if resolved.y-floor_y > 0.5:
			rig.jump_state = "AIR"
			rig.vertical_velocity = 0.0
			rig.jump_t = 0.0
		else:
			resolved.y = floor_y
	elif rig.jump_state == "AIR" and rig.vertical_velocity<=0 and resolved.y<=floor_y and player_previous.y>=floor_y-0.1:
		resolved.y = floor_y
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	rig.ground_height = floor_y
	if plunge_armed and was_airborne and rig.jump_state == "LANDING":
		land_plunge(resolved)
	for enemy in enemies:
		if not enemy.alive or absf(resolved.y-enemy.ground_position().y)>3 \
				or enemy.hit_parts().is_empty():
			continue
		var offset: Vector3 = resolved-enemy.ground_position()
		offset.y = 0
		if offset.length()<2.6:
			if offset.length_squared()<0.001:
				offset = Vector3.FORWARD
			var separation: Vector3 = enemy.ground_position()+offset.normalized()*2.6
			separation.y = resolved.y
			resolved = MoveSolver.solve(resolved, separation, {
				"solids": arena["solids"], "radius": PLAYER_RADIUS, "height": PLAYER_HEIGHT,
				"step_up": 0.5, "clamp_y": Vector2(0.0, SceneArena.CEILING - 5.0)})
	rig.weapon_xf.origin += resolved-rig.global_position
	rig.global_position = resolved
	player_previous = resolved

func resolve_motion(from: Vector3, target: Vector3, can_step := true) -> Vector3:
	var count := maxi(1,ceili(Vector2(target.x-from.x,target.z-from.z).length()/0.25))
	var delta := (target-from)/float(count)
	var pos := from
	for i in count:
		pos.y = lerpf(from.y,target.y,float(i+1)/count)
		for axis in [0,2]:
			var next := pos
			next[axis] += delta[axis]
			next.x = clampf(next.x,-SceneArena.HALF_WIDTH+2.3,SceneArena.HALF_WIDTH-2.3)
			next.z = clampf(next.z,-SceneArena.HALF_DEPTH+2.3,SceneArena.HALF_DEPTH-2.3)
			if position_clear(next,ACTOR_RADIUS,can_step):
				pos = next
	pos.y = clampf(target.y,0,SceneArena.CEILING-5.0)
	if target.y>from.y:
		for box: AABB in arena["solids"]:
			if from.y+4.6<=box.position.y and target.y+4.6>box.position.y and Rect2(box.position.x-ACTOR_RADIUS,box.position.z-ACTOR_RADIUS,box.size.x+ACTOR_RADIUS*2,box.size.z+ACTOR_RADIUS*2).has_point(Vector2(pos.x,pos.z)):
				pos.y = minf(pos.y,box.position.y-4.6)
	# Downward sweep also lands on cover tops; no falling through vehicles or cabinets.
	if target.y<from.y:
		for box: AABB in arena["solids"]:
			if from.y>=box.end.y-0.03 and pos.y<box.end.y and Rect2(box.position.x,box.position.z,box.size.x,box.size.z).has_point(Vector2(pos.x,pos.z)):
				pos.y = box.end.y
	return pos

func position_clear(pos: Vector3, radius := ACTOR_RADIUS, can_step := true) -> bool:
	for box: AABB in arena.get("solids",[]):
		var step_height := 0.45 if can_step and arena["walkables"].has(box) else 0.05
		if pos.y>=box.end.y-step_height or pos.y+4.6<=box.position.y:
			continue
		# Tread noses have zero horizontal padding: support is resolved at the actor center.
		var padding := 0.0 if can_step and arena["walkables"].has(box) else radius
		if Rect2(box.position.x-padding,box.position.z-padding,box.size.x+padding*2,box.size.z+padding*2).has_point(Vector2(pos.x,pos.z)):
			return false
	return true

func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	# Test actual body samples, not only an oversized bounding sphere.
	for offset in [Vector3(0,2.3,0), Vector3(0,3.8,0), Vector3(-1.0,2.5,0), Vector3(1.0,2.5,0), Vector3(0,1,0)]:
		var point: Vector3 = enemy.center() + offset - Vector3.UP * 2.3
		if not cam.camera.is_position_in_frustum(point):
			continue
		var blocked := false
		for box: AABB in arena["solids"]:
			if box.intersects_segment(cam.camera.global_position, point) != null:
				blocked = true
				break
		if not blocked:
			return true
	return false

func choose_phase_point(enemy) -> int:
	var choices: Array[int] = []
	for i in arena["anchors"].size():
		if i == enemy.anchor_index:
			continue
		var pos: Vector3 = arena["anchors"][i]
		if pos.distance_to(player.rig.global_position) < ACTOR_RADIUS*2.0:
			continue
		var occupied := false
		for other in enemies:
			if other != enemy and other.alive and other.ground_position().distance_to(pos) < ACTOR_RADIUS*2.0:
				occupied = true
				break
		if not occupied:
			choices.append(i)
	if choices.is_empty():
		return -1
	return enemy.pick_behind_anchor(choices) if enemy.has_method("pick_behind_anchor") else choices[rng.randi_range(0,choices.size()-1)]




func combat_targets() -> Array:
	var targets: Array = []
	for enemy in enemies:
		if enemy.alive and melee_clear(player.rig.global_position+Vector3(0,2.3,0), enemy.center()):
			targets.append(enemy)
	return targets

func constrain_camera() -> void:
	var focus: Vector3 = player.rig.global_position + Vector3(0,2.8,0)
	var desired := cam.camera.global_position
	desired.x = clampf(desired.x,-SceneArena.HALF_WIDTH+0.5,SceneArena.HALF_WIDTH-0.5)
	desired.y = clampf(desired.y,0.3,SceneArena.CEILING-0.5)
	desired.z = clampf(desired.z,-SceneArena.HALF_DEPTH+0.5,SceneArena.HALF_DEPTH-0.5)
	var direction := (desired-focus).normalized()
	var nearest := focus.distance_to(desired)
	for box: AABB in arena["solids"]:
		var hit = box.grow(0.22).intersects_segment(focus,desired)
		if hit != null:
			nearest = minf(nearest, maxf(0.1, focus.distance_to(hit)-0.15))
	cam.camera.global_position = focus + direction*nearest

func floor_at(pos: Vector3, max_height: float) -> float:
	var height := 0.0
	for box: AABB in arena.get("solids",[]):
		if box.end.y <= max_height and Rect2(box.position.x,box.position.z,box.size.x,box.size.z).has_point(Vector2(pos.x,pos.z)):
			height = maxf(height,box.end.y)
	return height

func prepare_player() -> void:
	var rig = player.rig
	var pos: Vector3 = rig.global_position
	was_airborne = rig.jump_state == "AIR"
	if rig.jump_state == "GROUND":
		drop_start_height = pos.y
	rig.ground_height = floor_at(pos,pos.y+0.45)
	if arena.get("vertical",false) and rig.jump_state == "AIR" and drop_start_height>=6.0 and pos.y-rig.ground_height>1.0 and B.just("attack_light") and not plunge_armed:
		arm_plunge()

func arm_plunge() -> void:
	if player.blade_terrain.recovering:
		return
	plunge_armed = true
	player.rig.vertical_velocity = minf(player.rig.vertical_velocity,-18.0)
	player.rig.play_action("plunge", 0.0)
	player.last_attack = "heavy"
	player.swing_serial += 1
	Fx.beam(player.rig.global_position+Vector3(0,4,0),player.rig.global_position,0.15,Color("79dbe7"))

func land_plunge(pos: Vector3) -> void:
	plunge_armed = false
	if drop_start_height-pos.y < 3.0:
		return
	Fx.impact_ring(pos+Vector3(0,0.12,0),7.0,1.5)
	Fx.shake(0.65)
	Snd.play_at("hit",pos,{"gain":1.1})
	for enemy in enemies:
		if enemy.alive and enemy.ground_position().distance_to(pos)<7.0 and melee_clear(pos+Vector3(0,1.5,0),enemy.center()):
			enemy.hurt(90.0,enemy.rig.global_position-pos,1.2)

func separate_enemies() -> void:
	for enemy in enemies:
		if not enemy.alive or enemy.kind=="phase":
			continue
		var old: Vector3 = enemy.rig.global_position
		var pos := old
		for other in enemies:
			if other==enemy or not other.alive:
				continue
			var away: Vector3 = pos-other.ground_position()
			away.y = 0
			var dist := away.length()
			if dist<3.2:
				if dist<0.001:
					away = Vector3.RIGHT if enemy.get_instance_id()>other.get_instance_id() else Vector3.LEFT
			pos = resolve_motion(pos,pos+away.normalized()*(3.2-dist)*0.55,false)
		enemy.rig.global_position = pos


func clamp_enemy_position(point: Vector3, _scale_factor: float = 1.0) -> Vector3:
	return resolve_motion(point, point, false) if position_clear(point, 1.8, false) else Vector3.INF
