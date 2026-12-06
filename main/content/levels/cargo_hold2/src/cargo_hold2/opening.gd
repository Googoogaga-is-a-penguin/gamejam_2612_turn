extends RefCounted

const CargoArena = preload("res://src/cargo_hold2/arena.gd")
const OpeningRig = preload("res://src/cargo_hold2/opening_rig.gd")

const SHOT_TORSO := 2.15
const SHOT_THRUSTER := 4.40
const SHOT_HEAD := 6.10
const PRINT_DONE := 7.75
const TRANSFER_START := 8.15
const TRANSFER_CUT := 10.05
const WAKE_SHOT := 10.65
const BIRTH_DOOR_START := 11.84
const BIRTH_DOOR_END := 13.23
const WALK_START := OpeningRig.WALK_START
const EYE_SHOT := 17.70
const DURATION := 19.10

var active := false
var time := 0.0
var _player: PlayerUnit
var _cam: GameCam
var _printer: Dictionary
var _fx: Node3D
var _sound_cue := 0
var _printer_voice := -1
var _voice := -1
var _printing := false
var _machining_at := Vector3.ZERO
var _last_cue_stage := -1
var _birth_door_fraction := -1.0


func begin(player: PlayerUnit, cam: GameCam, arena: Dictionary) -> void:
	_player = player
	_cam = cam
	_printer = arena["printer"]
	_fx = _printer["effects"]
	if _printer_voice >= 0:
		Snd.stop(_printer_voice)
	_printer_voice = -1
	if _voice >= 0:
		Snd.stop(_voice)
	_voice = -1
	if _fx != null:
		_fx.finish_print()
	active = true
	time = 0.0
	_sound_cue = 0
	_printing = true
	_last_cue_stage = -1
	_birth_door_fraction = -1.0
	if _cam != null:
		_cam.set_first_person(false)
		if _cam.camera != null:
			_cam.camera.make_current()
	_player.rig.opening_pose = true
	_player.rig.opening_iris = 0.0
	_player.rig.ground_height = CargoArena.PRINT_BED_HEIGHT
	_player.rig.global_position = CargoArena.PLAYER_SPAWN + Vector3.UP * CargoArena.PRINT_BED_HEIGHT
	_pose_actor(0.001)
	if _fx != null:
		_fx.begin(_player.rig)
	_apply_frame(0.0)


func skip() -> void:
	if _printer_voice >= 0:
		Snd.stop(_printer_voice)
		_printer_voice = -1
	if _voice >= 0:
		Snd.stop(_voice)
		_voice = -1
	var walk_dist := 0.0
	var steps := 60
	var step_dt := OpeningRig.WALK_LENGTH / float(steps)
	for i in steps:
		var age := (float(i) + 0.5) * step_dt
		walk_dist += OpeningRig.walk_speed_at(age) * step_dt
	time = DURATION
	active = false
	if _player != null and _player.rig != null:
		var rig = _player.rig
		rig.opening_pose = false
		rig.opening_time = DURATION
		rig.opening_iris = -1.0
		rig.suspension_rest = 0.0
		rig.boot_light = 1.0
		rig.restore_energy_blade()
		rig.wake_shift = 0.0
		rig.wake_gaze = 0.0
		rig.facing_override = false
		rig.move_command = Vector3.ZERO
		rig.heading = 0.0
		rig.rotation.y = 0.0
		rig.global_position = Vector3(CargoArena.PLAYER_SPAWN.x, 0.0, CargoArena.PLAYER_SPAWN.z - walk_dist)
		rig.ground_height = 0.0
		rig.advance(0.0)
	if _fx != null:
		_fx.finish_print()
	_printing = false
	_pose_printer(0.0)
	_pose_birth_door()
	if not _printer.is_empty() and _printer.has("exit_body"):
		var body: StaticBody3D = _printer["exit_body"]
		if is_instance_valid(body) and body.get_child_count() > 0:
			var col := body.get_child(0) as CollisionShape3D
			if col != null:
				col.disabled = true
	if _cam != null:
		_cam.set_first_person(true)
		_cam.pitch = -0.16
		_cam.yaw = 0.0
		if _cam.camera != null:
			_cam.camera.fov = P.getf("cam.first_fov")


func step(dt: float) -> void:
	time = minf(time + dt, DURATION)
	_apply_frame(dt)
	active = time < DURATION
	if not active:
		_player.rig.opening_pose = false
		_player.rig.opening_iris = -1.0
		_player.rig.restore_energy_blade()
		_player.rig.move_command = Vector3.ZERO


func _apply_frame(dt: float) -> void:
	_pose_actor(dt)
	_pose_printer(dt)
	_pose_birth_door()
	_sound()
	_shot()


func _pose_birth_door() -> void:
	var fraction := smoothstep(BIRTH_DOOR_START, BIRTH_DOOR_END, time)
	if fraction == _birth_door_fraction:
		return
	_birth_door_fraction = fraction
	var shutter: Node3D = _printer["exit_shutter"]
	var height := CargoArena.BIRTH_DOOR_SIZE.y
	var bottom := height * fraction
	var pitch := height / shutter.get_child_count()
	for i in shutter.get_child_count():
		var slat: Node3D = shutter.get_child(i)
		slat.position.y = bottom + (i + 0.5) * pitch
		slat.visible = slat.position.y - pitch * 0.5 < height - 0.001
	var body: StaticBody3D = _printer["exit_body"]
	var collision: CollisionShape3D = body.get_child(0)
	var size := CargoArena.BIRTH_DOOR_SIZE
	size.y = maxf(0.01, height - bottom)
	body.position.y = bottom + size.y * 0.5
	(collision.shape as BoxShape3D).size = size
	collision.set_deferred("disabled", fraction >= 1.0)


func _pose_actor(dt: float) -> void:
	var rig = _player.rig
	rig.opening_time = time
	var weight := smoothstep(WAKE_SHOT + 0.24, WAKE_SHOT + 0.85, time)
	var rise := smoothstep(WAKE_SHOT + 0.65, WALK_START + 0.25, time)
	rig.suspension_rest = 1.0 - rise
	var receiving := smoothstep(TRANSFER_START + 0.18, TRANSFER_START + 0.68, time) * (1.0 - smoothstep(TRANSFER_CUT - 0.01, TRANSFER_CUT + 0.09, time))
	var diagnostic := receiving * (0.065 + 0.042 * pow(absf(sin(time * 8.4)), 9.0))
	rig.boot_light = smoothstep(WAKE_SHOT + 0.08, WAKE_SHOT + 0.98, time) + diagnostic
	rig.wake_shift = weight * (1.0 - smoothstep(WALK_START - 0.43, WALK_START + 0.52, time))
	rig.wake_gaze = smoothstep(WAKE_SHOT + 0.13, WAKE_SHOT + 0.87, time) * (1.0 - rise)
	rig.blade_power = smoothstep(EYE_SHOT - 0.35, EYE_SHOT + 0.60, time)
	# Preflight iris valve self-test cycle during the rear thruster close-up
	var iris_phase := clampf((time - (SHOT_THRUSTER + 0.14)) / maxf((SHOT_HEAD - SHOT_THRUSTER) - 0.16, 0.2), 0.0, 1.0)
	rig.opening_iris = sin(PI * iris_phase) * 0.92 if (time >= SHOT_THRUSTER + 0.10 and time <= SHOT_HEAD + 0.25) else 0.0
	rig.facing_heading = 0.0
	rig.facing_override = true
	var walk_age := time - WALK_START
	if walk_age > 0.0 and walk_age < OpeningRig.WALK_LENGTH:
		var spd: float = OpeningRig.walk_speed_at(walk_age)
		rig.move_command = Vector3(0.0, 0.0, -spd)
	else:
		rig.move_command = Vector3.ZERO
	rig.advance(dt)
	var support := smoothstep(CargoArena.PRINT_BED_FRONT - 0.85, CargoArena.PRINT_BED_FRONT + 0.85, rig.global_position.z) * CargoArena.PRINT_BED_HEIGHT
	rig.ground_height = support
	rig.position.y = support


func _print_height_at(t: float) -> float:
	if t <= SHOT_TORSO:
		return lerpf(0.12, 1.56, smoothstep(0.05, SHOT_TORSO, t))
	if t <= SHOT_THRUSTER:
		return lerpf(1.56, 2.38, smoothstep(SHOT_TORSO, SHOT_THRUSTER, t))
	if t <= SHOT_HEAD:
		return lerpf(2.38, 2.66, smoothstep(SHOT_THRUSTER, SHOT_HEAD, t))
	return lerpf(2.66, 3.68, smoothstep(SHOT_HEAD, PRINT_DONE, t))


func _pose_printer(dt: float) -> void:
	if _printing and time <= TRANSFER_START + 0.28:
		_machine_print(dt)
	elif _printing:
		_fx.finish_print()
		_printing = false

	var phase := time - TRANSFER_START
	var loss := smoothstep(TRANSFER_CUT - 0.06, TRANSFER_CUT + 0.11, time)
	var carrier := smoothstep(0.0, 0.31, phase) * (1.0 - loss)
	var interference := loss * (1.0 - smoothstep(TRANSFER_CUT + 0.22, TRANSFER_CUT + 0.51, time))
	_update_readout(phase, carrier, interference)


func _machine_print(dt: float) -> void:
	var print_y := _print_height_at(time)
	var active_print := time < PRINT_DONE
	_fx.set_print_height(print_y, active_print)
	var orbit := time * 1.18 + sin(time * 2.9) * 0.16
	var location: Vector3 = _fx.sample_layer(print_y, orbit)
	var nozzle := location + Vector3.UP * 0.24
	var load := smoothstep(0.08, 0.35, time) * (1.0 - smoothstep(PRINT_DONE - 0.25, PRINT_DONE, time))
	if not active_print:
		var lift := smoothstep(PRINT_DONE, PRINT_DONE + 0.22, time)
		var retreat := smoothstep(PRINT_DONE + 0.08, TRANSFER_START + 0.24, time)
		var park := Vector3(CargoArena.PLAYER_SPAWN.x + 2.30, 3.44, 41.64)
		nozzle += Vector3.UP * lift * 0.85
		nozzle = nozzle.lerp(park, retreat)

	var bridge: Node3D = _printer["bridge"]
	var head: Node3D = _printer["head"]
	var optic: Node3D = _printer["optic"]
	var ram: Node3D = _printer["spindle"]
	var lamp: OmniLight3D = _printer["lamp"]
	bridge.position.z = clampf(nozzle.z, 35.3, 41.7)
	head.position.x = clampf(nozzle.x - bridge.global_position.x, -2.55, 2.55)
	optic.position.y = clampf(nozzle.y - head.global_position.y + 0.47, -3.55, -0.45)
	optic.rotation.y = minf(time, PRINT_DONE) * 2.1
	ram.position.y = -0.58
	ram.scale.y = maxf(0.13, ram.position.y - optic.position.y - 0.09)
	var power := load * (0.82 + 0.18 * pow(absf(sin(time * 42.0)), 7.0)) if active_print else 0.0
	lamp.light_energy = 0.14 + power * 0.55
	_fx.machine(dt, nozzle, location, power)
	_machining_at = location
	var stage := 0 if time < SHOT_TORSO else (1 if time < SHOT_THRUSTER else (2 if time < SHOT_HEAD else 3))
	if power > 0.25 and _last_cue_stage != stage:
		_last_cue_stage = stage
		Snd.play_at("fabricator_contact", location, {"gain": 0.60, "prio": 3})


func _update_readout(phase: float, carrier: float, interference: float) -> void:
	var fabrication: Label3D = _printer["fabrication"]
	var transfer: Label3D = _printer["transfer"]
	var display: ShaderMaterial = _printer["display"]
	var printed := time >= PRINT_DONE
	var dropped := time >= TRANSFER_CUT
	var print_pct := clampf(time / PRINT_DONE, 0.0, 1.0)
	fabrication.text = "COMPLETE" if printed else "SINTER %02d%%" % roundi(print_pct * 100.0)
	fabrication.modulate = Color("a6f9ff") if printed else Color("7edee6")
	transfer.text = "LINK LOST" if dropped else ("SYNCING" if phase > 0.0 else "STANDBY")
	transfer.modulate = Color("ff8a75") if dropped else Color("b4b0ff")
	var held_segments := floorf(minf(maxf(phase, 0.0) * 4.5, 7.0))
	var waiting := smoothstep(1.35, 1.55, phase) * (1.0 - smoothstep(TRANSFER_CUT - 0.03, TRANSFER_CUT + 0.02, time))
	display.set_shader_parameter("printed", print_pct)
	display.set_shader_parameter("received", held_segments / 12.0)
	display.set_shader_parameter("pending", waiting)
	display.set_shader_parameter("carrier", carrier)
	display.set_shader_parameter("fault", interference)
	display.set_shader_parameter("interrupted", 1.0 if dropped else 0.0)


func _shot() -> void:
	var camera := _cam.camera
	var rig = _player.rig
	var x := CargoArena.PLAYER_SPAWN.x
	var at: Vector3 = rig.global_position
	if time < SHOT_TORSO:
		# Shot 1: Low-angle sweeping orbit watching legs & pelvis materialize layer by layer.
		var u := smoothstep(0.0, SHOT_TORSO, time)
		var cam_pos := Vector3(lerpf(x - 2.65, x - 1.55, u), lerpf(0.75, 1.48, u), lerpf(36.35, 36.15, u))
		var target := Vector3(x, lerpf(0.75, 1.55, u), 38.85).lerp(_machining_at, 0.25)
		camera.fov = lerpf(56.0, 46.0, u)
		camera.look_at_from_position(cam_pos, target)
	elif time < SHOT_THRUSTER:
		# Shot 2: Front 3/4 hero close-up sweeping across sculpted torso armor, sapphire core & pauldrons.
		var u := smoothstep(SHOT_TORSO, SHOT_THRUSTER, time)
		var chest_pos: Vector3 = rig.torso.global_transform * Vector3(0.0, 0.27, -0.06)
		var cam_start := chest_pos + Vector3(0.88, 0.06, -1.26)
		var cam_end := chest_pos + Vector3(-0.98, 0.24, -0.92)
		var cam_pos := cam_start.lerp(cam_end, u)
		camera.fov = lerpf(42.0, 38.0, u)
		camera.look_at_from_position(cam_pos, chest_pos + Vector3(0.0, lerpf(0.02, 0.08, u), 0.0))
	elif time < SHOT_HEAD:
		# Shot 3: Rear 3/4 close-up framing silver-white back + enlarged blue emblem + cycling thruster iris valves.
		var u := smoothstep(SHOT_THRUSTER, SHOT_HEAD, time)
		var pack_aim: Vector3 = rig.torso.global_transform * Vector3(0.0, 0.27, 0.11)
		var cam_pos := pack_aim + Vector3(lerpf(-1.05, 0.52, u), lerpf(0.06, 0.26, u), lerpf(1.22, 1.26, u))
		camera.fov = lerpf(42.0, 38.0, u)
		camera.look_at_from_position(cam_pos, pack_aim)
	elif time < TRANSFER_START:
		# Shot 4: Tight front 3/4 face & smoked visor close-up as head completes & gantry lifts.
		var u := smoothstep(SHOT_HEAD, TRANSFER_START, time)
		var head_aim: Vector3 = rig.head.global_transform * Vector3(0.0, 0.01, -0.05)
		var cam_pos := head_aim + Vector3(lerpf(0.88, 0.56, u), lerpf(-0.18, 0.04, u), lerpf(-1.05, -0.82, u))
		camera.fov = lerpf(34.0, 30.0, u)
		camera.look_at_from_position(cam_pos, head_aim)
	elif time < WAKE_SHOT:
		# Shot 5: Fabricator diagnostic terminal showing failed neural transfer.
		var screen: Vector3 = _printer["screen"]
		var push := smoothstep(TRANSFER_START, TRANSFER_CUT - 0.15, time)
		var recoil := smoothstep(TRANSFER_CUT, TRANSFER_CUT + 0.26, time)
		var camera_at := screen + Vector3(-3.45 + 0.32 * push - 0.72 * recoil,
			0.16 - 0.10 * recoil, -0.96 + 0.16 * push - 0.32 * recoil)
		camera.fov = 39.0 + 5.0 * recoil
		camera.look_at_from_position(camera_at, screen + Vector3(0, -0.04, 0.0))
	elif time < WALK_START:
		# Shot 6: Dramatic wakeup & sapphire optic ignition as suspension rises.
		var u := smoothstep(WAKE_SHOT, WALK_START, time)
		var head_aim: Vector3 = rig.head.global_transform * Vector3(0.0, -0.02, -0.06)
		var cam_pos := Vector3(lerpf(x - 1.65, x - 2.15, u), lerpf(1.75, 2.10, u), lerpf(36.35, 35.80, u))
		camera.fov = lerpf(42.0, 49.0, u)
		camera.look_at_from_position(cam_pos, head_aim.lerp(at + Vector3(0.0, 2.0, -0.2), u * 0.55))
	elif time < EYE_SHOT:
		# Shot 7: Hero wide tracking shot as VESPER walks down the container aisle.
		var outside := smoothstep(WALK_START + 0.35, EYE_SHOT - 0.20, time)
		var camera_at := Vector3(x - lerpf(2.25, 4.15, outside), lerpf(2.05, 2.15, outside),
			clampf(at.z - lerpf(3.40, 4.85, outside), 23.4, 35.3))
		camera.fov = lerpf(52.0, 63.0, outside)
		camera.look_at_from_position(camera_at, at + Vector3(0.16, lerpf(2.15, 1.92, outside), -0.20))
	else:
		if not _cam.first_person:
			_cam.set_first_person(true)
		var settle := smoothstep(EYE_SHOT, DURATION, time)
		_cam.pitch = lerpf(-0.22, -0.16, settle)
		var eye := _cam.fp_transform()
		eye.origin.y -= 0.16 * (1.0 - settle)
		camera.global_transform = eye
		camera.fov = lerpf(74.0, P.getf("cam.first_fov"), settle)


func _sound() -> void:
	var at: Vector3 = _player.rig.global_position
	if _sound_cue == 0 and time >= 0.14:
		_printer_voice = Snd.play_at("fabricator_servo", at + Vector3.UP * 3.5, {"gain": 0.78, "prio": 3})
		_sound_cue = 1
	elif _sound_cue == 1 and time >= TRANSFER_START:
		_voice = Snd.play_at("fabricator_transfer", _printer["feed_at"], {"gain": 0.70, "prio": 3})
		_sound_cue = 2
	elif _sound_cue == 2 and time >= TRANSFER_CUT:
		Snd.stop(_voice)
		_voice = Snd.play_at("cargo_radio", _printer["screen"], {"gain": 0.68, "prio": 3})
		_sound_cue = 3
	elif _sound_cue == 3 and time >= WAKE_SHOT + 0.45:
		_voice = Snd.play_at("step", at, {"gain": 0.46, "prio": 2})
		_sound_cue = 4
