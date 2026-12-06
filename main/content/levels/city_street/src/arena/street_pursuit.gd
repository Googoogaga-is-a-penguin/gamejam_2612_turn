extends RefCounted

const Arc := preload("res://team/arc/scripts/ch/arc_sentinel.gd")
const Sentry := preload("res://src/game/wheel_encounter.gd")
const Phantom := preload("res://src/game/shard_encounter.gd")
const Solver := preload("res://core/move_solver.gd")
const DeathFracture := preload("res://core/death_fracture.gd")
const Lift := preload("res://city_street/src/arena/street_lift.gd")
const U := Lift.U
const COUNT := 6
const THRESHOLD_X := Lift.STREET.x - Lift.HALF_LENGTH
const GUN_START := Vector3(119.56, 0.0, -9.12)
const PHANTOM_START := Vector3(119.68, 0.0, -6.85)
const ROW_SPACING := 3.42
const PURSUIT_SPACING := 4.16
const TRACK_SPEED := 4.8
const SECOND_COLUMN_DELAY := 2.60

var actors: Array[Node3D] = []
var gunner: Sentry
var phantom: Phantom

func reset(host: Node3D) -> void:
	if actors.is_empty():
		for i in COUNT:
			_spawn_response_sentinel(host, i)
		_spawn_response_gunner(host)
		_spawn_response_phantom(host)
	_apply_reset(host)


func reset_async(host: Node3D) -> void:
	var tree := host.get_tree()
	if actors.is_empty():
		for i in COUNT:
			_spawn_response_sentinel(host, i)
			if tree != null:
				await tree.process_frame
		_spawn_response_gunner(host)
		if tree != null:
			await tree.process_frame
		_spawn_response_phantom(host)
		if tree != null:
			await tree.process_frame
	_apply_reset(host)


func _spawn_response_sentinel(host: Node3D, i: int) -> void:
	var model := Arc.new()
	model.name = "ResponseSentinel%d" % (i + 1)
	model.scale = Vector3.ONE * U
	model.process_mode = Node.PROCESS_MODE_DISABLED
	host.add_child(model)
	actors.append(model)


func _spawn_response_gunner(host: Node3D) -> void:
	gunner = Sentry.new()
	gunner.name = "ResponseWheelSentry"
	gunner.process_mode = Node.PROCESS_MODE_DISABLED
	gunner.level = host
	gunner.position = GUN_START * U
	host.add_child(gunner)
	gunner.setup_sentry(-PI * 0.5)
	# Respawn restores the chassis from these transforms, even for cinematic actors.
	gunner.spawn_xf = gunner.global_transform
	gunner.spawn_rig_xf = gunner.rig.transform
	# The lead gunner stays standing after one reflected bolt.
	gunner.set_health(maxf(gunner.max_hp, P.getf("archer.arrow_damage") + 1.0))


func _spawn_response_phantom(host: Node3D) -> void:
	phantom = Phantom.new()
	phantom.name = "ResponseShardPhantom"
	phantom.process_mode = Node.PROCESS_MODE_DISABLED
	phantom.level = host
	phantom.set_meta(&"death_fx_scale", 0.42)
	host.add_child(phantom)
	DeathFracture.prepare(phantom, phantom.rig)


func _apply_reset(host: Node3D) -> void:
	gunner.respawn()
	gunner.projectiles = host.get("projectiles")
	gunner.rig.wheel_frame.rotation.y = -PI * 0.5
	gunner.rig.wheel.rotation.x = 0.0
	gunner.rig.set_aim(-PI * 0.5, 0.0)
	gunner.rig.set_attack_charge(0.0, false)
	phantom.respawn()
	phantom.position = PHANTOM_START * U
	phantom.rotation = Vector3(0.0, PI * 0.5, 0.0)
	phantom.rig.reset_encounter()
	for i in actors.size():
		var model = actors[i]
		model.position = _starting_point(i) * U
		model.rotation.y = PI * 0.5
		model.play_anim("idle")
		model.set_track_speed(0.0, 0.0)
		model._process(0.0)


func step(t: float, dt: float, solids: Array) -> void:
	var collision := {"solids": solids, "radius": 0.76, "height": 2.35, "step_up": 0.0}
	var row_delay := (PURSUIT_SPACING - ROW_SPACING) / TRACK_SPEED
	for i in actors.size():
		var model = actors[i]
		var row := floori(i * 0.5)
		var lane := float(i % 2)
		var start := _starting_point(i)
		# Lead the next column around the tight bend once the first has cleared it.
		var run_time := maxf(t - (0.58 + row * row_delay + lane * SECOND_COLUMN_DELAY), 0.0)
		# The two specialists lead. Reserve a full chassis and blade length between track rows.
		var stop := THRESHOLD_X - 7.52 - row * PURSUIT_SPACING - lane * 0.24
		var x := minf(stop, start.x + TRACK_SPEED * run_time)
		var previous: Vector3 = model.position
		var target := _track_lane(x, lane) * U
		var next := Solver.solve(previous, target, collision)
		var travelled := (next - previous).slide(Vector3.UP)
		model.position = next
		var pace := travelled.length() / maxf(dt * U, 0.001)
		if pace > 0.05:
			model.rotation.y = rotate_toward(model.rotation.y, atan2(travelled.x, travelled.z), dt * 9.0)
		var clip := "run" if pace > 0.05 else "idle"
		if model.current_anim != clip:
			model.play_anim(clip)
		model.set_track_speed(pace, pace)
		model._process(dt)
	var previous := gunner.position
	gunner.position = _follow(previous, GUN_START, t, 0.14, 5.67, THRESHOLD_X - 3.87, -0.78, collision)
	var travelled := gunner.position - previous
	if travelled.length_squared() > 0.0001:
		var heading := atan2(-travelled.x, -travelled.z)
		gunner.rig.wheel_frame.rotation.y = rotate_toward(gunner.rig.wheel_frame.rotation.y, heading, 9.0 * dt)
		gunner.rig.wheel.rotation.x = wrapf(gunner.rig.wheel.rotation.x - travelled.length() / gunner.rig.WHEEL_RADIUS, -PI, PI)


func step_phantom(t: float, dt: float, solids: Array) -> void:
	var collision := {"solids": solids, "radius": 0.76, "height": 2.35, "step_up": 0.0}
	if phantom.visible:
		var from := phantom.position
		phantom.position = _follow(from, PHANTOM_START, t, 0.64, 5.70, THRESHOLD_X - 1.76, 1.43, collision)
		var travel := phantom.position - from
		if travel.length_squared() > 0.0001:
			phantom.rotation.y = rotate_toward(phantom.rotation.y, atan2(travel.x, travel.z), 9.0 * dt)
		phantom.rig._process(dt)


static func _follow(previous: Vector3, start: Vector3, time: float, delay: float,
		speed: float, stop: float, lane: float, collision: Dictionary) -> Vector3:
	var x := minf(stop, start.x + maxf(0.0, time - delay) * speed)
	var z := lerpf(start.z, lane, smoothstep(121.8, 129.4, x))
	return Solver.solve(previous, Vector3(x, 0, z) * U, collision)


static func _starting_point(index: int) -> Vector3:
	return _track_lane(116.31 - floori(index * 0.5) * ROW_SPACING - (index % 2) * 0.26,
		float(index % 2))


static func _track_lane(x: float, lane: float) -> Vector3:
	var bend := clampf(inverse_lerp(121.2, 131.15, x), 0.0, 1.0)
	var center := Vector3(x, 0.0, lerpf(-7.96, 0.0, smoothstep(0.0, 1.0, bend)))
	var slope := 7.96 * 6.0 * bend * (1.0 - bend) / 9.95
	var across := Vector3(-slope, 0.0, 1.0).normalized()
	var half_width := lerpf(1.16, 1.37, smoothstep(0.0, 1.0, bend))
	return center + across * half_width * (lane * 2.0 - 1.0)
