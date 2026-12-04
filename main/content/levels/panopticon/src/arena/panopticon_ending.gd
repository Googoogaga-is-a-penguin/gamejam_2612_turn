extends Node
## The archive recall and the return to the console are separate cinematics.

const Style := preload("res://ui/turn_style.gd")
const CommVisor := preload("res://ui/comm_visor.gd")
const Airlock := preload("res://panopticon/src/arena/panopticon_airlock.gd")

enum Shot { RECALL, RETURN, AIRLOCK }

const RECALL_DURATION := 12.2
const RETURN_HOLD := 2.8
const RETURN_MOVE_DURATION := 5.65
const RETURN_DURATION := RETURN_HOLD + RETURN_MOVE_DURATION
const PRESS_TIME := 3.20
const AIRLOCK_DURATION := 7.45
const DARK := Style.RECALL_DARK

var running := false
var _sequence := Shot.RECALL
var _time := 0.0
var _arena: Dictionary
var _room: Dictionary
var _level: Node
var _rig: Node3D
var _play_camera: Camera3D
var _hud: CanvasLayer
var _hud_visible := false
var _departure_view := Transform3D.IDENTITY
var _departure_fov := 58.0
var _initial_feet := Vector3.ZERO
var _last_feet := Vector3.ZERO
var _button_y := 0.0
var _armed := false
var _recall_sound := false
var _pulse_sound := false
var _override := false
var _gust := false
var _shot: Camera3D
var _overlay: CanvasLayer
var _fade: ColorRect
var _title: VBoxContainer
var _echo_visor: CommVisor
var _echo_line := ""
var _memory_tone: AudioStreamPlayer
var _wind: AudioStreamPlayer3D


func reset(arena: Dictionary) -> void:
	if _wind != null:
		_wind.stop()
	if _memory_tone != null:
		_memory_tone.stop()
	if running:
		if is_instance_valid(_play_camera):
			_play_camera.make_current()
		if _hud_visible and is_instance_valid(_hud):
			_hud.show()
		if is_instance_valid(_rig):
			_rig.weapon_root.show()
			_rig.set_first_person_view(P.gets("cam.mode") == "first")
	if _overlay != null:
		_overlay.hide()
	if not _room.is_empty():
		_room["indicator"].position.y = _button_y
	_arena = arena
	_room = arena["control"]
	_button_y = _room["indicator"].position.y
	_room["guard"].rotation.x = 0.0
	_display_text("arming", "SELF-DESTRUCT STANDBY", Color("ebba8a"))
	_display_text("memory_label", "OPTICAL RESPONSE")
	_room["alarm"].hide()
	_room["indicator"].material_override = _room["ready_material"]
	_set_display("armed", 0.0)
	_set_emergency_display(false)
	_set_display("override_mode", 0.0)
	_set_display("recall", 0.0)
	arena["energy_eye"].set_instability(0.0)
	arena["airlock"].set_override(false)
	arena["airlock"].pressure_stream(0.0)
	running = false
	_time = 0.0
	_armed = false
	_recall_sound = false
	_pulse_sound = false
	_override = false
	_gust = false


func start_recall(first_person: Transform3D, camera: Camera3D, hud: CanvasLayer, rig: Node3D) -> void:
	_enter(first_person, camera, hud, rig)
	_sequence = Shot.RECALL
	_memory_tone.volume_db = linear_to_db(0.62 * maxf(P.getf("audio.master"), 0.001))
	_memory_tone.play()


func start_after_flashback(level: Node, first_person: Transform3D, camera: Camera3D,
		hud: CanvasLayer, rig: Node3D) -> void:
	_enter(first_person, camera, hud, rig)
	_level = level
	_sequence = Shot.RETURN
	_wind.global_position = _arena["airlock"].global_position + Vector3(0, 2.0, -8.0)
	_fade.color = DARK


func _enter(first_person: Transform3D, camera: Camera3D, hud: CanvasLayer, rig: Node3D) -> void:
	if _shot == null:
		_create_view()
	_rig = rig
	_initial_feet = rig.global_position
	_last_feet = _initial_feet
	_rig.move_command = Vector3.ZERO
	_rig.cancel_attack()
	_rig.set_first_person_view(false)
	_rig.weapon_root.hide()
	_play_camera = camera
	_hud = hud
	_hud_visible = is_instance_valid(hud) and hud.visible
	if _hud_visible:
		hud.hide()
	_time = 0.0
	running = true
	_shot.global_transform = first_person
	_shot.fov = clampf(camera.fov, 56.0, 82.0)
	_shot.make_current()
	_fade.color = Color(DARK, 0.0)
	_title.modulate.a = 0.0
	_echo_line = ""
	if _echo_visor != null and is_instance_valid(_echo_visor):
		_echo_visor.hide_immediate()
	_overlay.show()


func step(dt: float) -> bool:
	_time += dt
	match _sequence:
		Shot.RECALL:
			_step_recall(dt)
			return _time >= RECALL_DURATION
		Shot.RETURN:
			_step_return(dt)
			if _time >= RETURN_DURATION:
				_initial_feet = _rig.global_position
				_departure_view = _shot.global_transform
				_departure_fov = _shot.fov
				_sequence = Shot.AIRLOCK
				_level.state = "decompression"
				_time = 0.0
		Shot.AIRLOCK:
			_step_pressure_loss(dt)
			return _time >= AIRLOCK_DURATION
	return false


func _step_recall(dt: float) -> void:
	var station_basis: Basis = _room["station_basis"]
	var feet: Vector3 = _room["stand"]
	var look_up := smoothstep(2.10, 6.55, _time)
	var settle := smoothstep(0.0, 2.95, _time)
	var sway := sin(_time * 1.17) * 0.024
	_pose_body(_initial_feet.lerp(feet, settle), _room["facing_yaw"], dt, 0.16 + sway, 0.0)
	_rig.head.rotation.x += lerpf(-0.22, 0.13, look_up)
	_rig.head.rotation.y -= 0.29 * (1.0 - look_up)
	_rig.sync_replay_pose()

	var display: Vector3 = _room["screen_aim"]
	var scope := display + station_basis * Vector3(5.03, -0.84, 0.72)
	_set_display("recall", smoothstep(0.40, 3.25, _time))
	if not _recall_sound and _time >= 1.15:
		_recall_sound = true
		_display_text("memory_label", "SOLUTION WAVEFORM")
		Snd.play_at("ping", scope, {"gain": 0.38, "rate": 0.75})
	if not _pulse_sound and _time >= 4.50:
		_pulse_sound = true
		Snd.play_at("chime", _rig.head.global_position, {"gain": 0.33, "rate": 0.54})
	var first_line := _time < 5.95
	var echo_text := "别看它。" if first_line else "转身，听它。"
	if echo_text != _echo_line:
		_echo_line = echo_text
		_echo_visor.show_message("NOVA", echo_text)
	var echo_at := _time - (3.80 if first_line else 6.03)
	var opacity := smoothstep(0.0, 0.26, echo_at) * (1.0 - smoothstep(1.57, 1.99, echo_at))
	_echo_visor.visible = opacity > 0.001
	_echo_visor.modulate.a = opacity

	# Keep the camera moving while the spoken fragments come and go.
	var travel := clampf(_time / 11.0, 0.0, 1.0)
	var local_at := Vector3(3.50, 4.86, 4.55).bezier_interpolate(
		Vector3(5.70, 4.66, -0.96), Vector3(2.88, 4.17, -3.75), Vector3(1.55, 4.04, -2.68), travel)
	var face := feet + Vector3.UP * 3.68
	var focus := scope.lerp(face, smoothstep(0.45, 5.84, _time))
	var at := feet + station_basis * local_at
	_shot.global_transform = Transform3D(Basis.IDENTITY, at).looking_at(focus, Vector3.UP)
	_shot.fov = lerpf(59.0, 47.0, travel)
	_fade.color = Color(DARK, smoothstep(9.06, 10.55, _time))
	_title.modulate.a = smoothstep(10.25, 11.22, _time)


func _step_return(dt: float) -> void:
	var cue := maxf(0.0, _time - RETURN_HOLD)
	var hold := 1.0 - smoothstep(0.26, RETURN_HOLD, _time)
	var button: Vector3 = _room["switch_aim"]
	var display: Vector3 = _room["screen_aim"]
	var station_basis: Basis = _room["station_basis"]
	var footing := button.slide(Vector3.UP) + station_basis * Vector3(0.43, 0.0, 1.42)
	var direction := (button - footing).slide(Vector3.UP)
	var console_yaw := atan2(-direction.x, -direction.z)
	var heading := lerp_angle(_room["facing_yaw"] - 0.58, console_yaw, smoothstep(0.30, 2.20, cue))
	var settle := smoothstep(0.24, 2.56, cue)
	_pose_body(_initial_feet.lerp(footing, settle), heading, dt, 0.14, 0.0)
	_rig.head.rotation.x += lerpf(0.10, -0.21, smoothstep(0.60, 2.77, cue))
	var reach := smoothstep(2.28, 3.07, cue) * (1.0 - smoothstep(3.64, 4.83, cue))
	var arm: Dictionary = _rig.arms[1]
	var hand: Node3D = arm["wrist"]
	var contact := button + station_basis * Vector3(0.012, 0.065, 0.012)
	var path := hand.global_position.lerp(contact, reach) + Vector3.UP * sin(reach * PI) * 0.15
	_rig._solve_arm(arm, _rig.torso.to_local(path), Vector3.UP, Vector3.RIGHT)
	_rig.sync_replay_pose()

	_room["guard"].rotation.x = -1.07 * smoothstep(2.22, 2.98, cue)
	var press := smoothstep(3.06, PRESS_TIME, cue) * (1.0 - smoothstep(3.31, 3.57, cue))
	_room["indicator"].position.y = _button_y - 0.052 * press
	if not _armed and cue >= PRESS_TIME:
		_apply_armed_state()
		Snd.play_at("clang", button, {"gain": 0.37, "rate": 1.31})
		Snd.play_at("ping", display, {"gain": 0.39, "rate": 0.75})
		var core: Node3D = _arena["energy_eye"]
		_play_recording("self_destruct_rise", core.global_position, 0.92)
	if _armed:
		var energy := smoothstep(PRESS_TIME, RETURN_MOVE_DURATION, cue)
		_arena["energy_eye"].set_instability(energy * 0.76)
		_set_display("armed", 0.30 + energy * 0.70)

	var travel := clampf(cue / RETURN_MOVE_DURATION, 0.0, 1.0)
	var local_at := Vector3(-3.02, 1.77, -0.98).bezier_interpolate(
		Vector3(-3.45, 1.08, 0.64), Vector3(-2.52, 1.63, 1.47), Vector3(1.08, 2.16, 6.60), travel)
	var at := button + station_basis * (local_at + Vector3(-0.45, 0.22, 0.36) * hold)
	var body_focus := footing + Vector3.UP * 3.38
	var aim := body_focus.lerp(button, smoothstep(0.98, 2.78, cue))
	aim = aim.lerp(_room["film_target"], smoothstep(3.34, RETURN_MOVE_DURATION, cue))
	_shot.global_transform = Transform3D(Basis.IDENTITY, at).looking_at(aim, Vector3.UP)
	_shot.fov = lerpf(56.0, 67.0, travel)
	_fade.color = Color(DARK, 1.0 - smoothstep(0.0, 0.78, _time))


func _apply_armed_state() -> void:
	_armed = true
	_display_text("arming", "SELF-DESTRUCT ARMED", Color("ffb08a"))
	_room["alarm"].show()
	_room["guard"].rotation.x = -1.07
	_room["indicator"].material_override = _room["active_material"]
	_set_display("armed", 1.0)
	_set_emergency_display(true)


func _set_emergency_display(enabled: bool) -> void:
	_set_display("emergency", float(enabled))
	var projector: ShaderMaterial = _room["projector_material"]
	projector.set_shader_parameter("emergency", float(enabled))
	for label: Label3D in _room["readouts"]:
		label.visible = not enabled
	for label: Label3D in _room["warnings"]:
		label.visible = enabled


func _display_text(key: String, value: String, tint := Color.TRANSPARENT) -> void:
	for label: Label3D in _room[key]:
		label.text = value
		if tint.a > 0.0:
			label.modulate = tint


func _set_display(parameter: StringName, value: float) -> void:
	for material: ShaderMaterial in _room["holograms"]:
		material.set_shader_parameter(parameter, value)


func _step_pressure_loss(dt: float) -> void:
	var airlock: Node3D = _arena["airlock"]
	var airlock_at := airlock.global_position
	var console: Vector3 = _room["screen_aim"]
	var inner_aim := airlock_at + Vector3(0.0, 3.0, -0.85)
	var inner := smoothstep(1.75, 2.72, _time)
	var outer := smoothstep(1.34, 2.28, _time)
	if outer > 0.0 and airlock.get("outer_fraction") == 0.0:
		_play_recording("airlock_door_drive", airlock.to_global(Vector3(0, 2.83, Airlock.OUTER_Z)), 0.75)
	if inner > 0.0 and airlock.get("inner_fraction") == 0.0:
		_play_recording("airlock_door_drive", airlock.to_global(Vector3(0, 2.83, Airlock.INNER_Z)), 0.66)
	_level.set_airlock_doors(inner, outer)
	if not _override and _time >= 0.83:
		_override = true
		airlock.set_override(true)
		_display_text("arming", "CORPORATE OVERRIDE")
		_display_text("memory_label", "INTERLOCK RELEASED")
		_set_display("override_mode", 1.0)
		Snd.play_at("chime", console, {"gain": 0.54, "rate": 0.59})
	if not _gust and _time >= 2.35:
		_gust = true
		_wind.play()
		Snd.play_at("slam", inner_aim, {"gain": 0.91, "rate": 0.56})
	var flow := smoothstep(2.30, 5.96, _time)
	airlock.pressure_stream(flow)
	if _gust:
		var wind_gain := smoothstep(2.35, 2.90, _time) * (1.0 - smoothstep(5.35, 6.33, _time))
		_wind.volume_db = linear_to_db(maxf(0.0001, wind_gain * 0.78 * P.getf("audio.master")))
	var lateral := smoothstep(2.43, 3.29, _time)
	var align := airlock_at + Vector3(0.19, 0.0, 2.13)
	var hall_turn := Vector3(align.x, 0.0, -54.0)
	var contracted := _initial_feet.lerp(hall_turn, lateral).lerp(align, smoothstep(2.87, 3.92, _time))
	var out := smoothstep(3.53, 6.73, _time)
	var through := airlock_at + Vector3(0.0, 1.83 * smoothstep(5.48, 6.99, _time), 2.13 - out * 22.7)
	var feet := contracted.lerp(through, smoothstep(3.67, 4.38, _time))
	var lift := smoothstep(5.49, 6.97, _time)
	var brace := smoothstep(2.22, 3.12, _time) * (1.0 - smoothstep(3.66, 4.82, _time))
	var turn := smoothstep(1.82, 2.91, _time)
	var heading := lerp_angle(_room["facing_yaw"], -0.72, turn)
	_pose_body(feet, lerp_angle(heading, 0.0, smoothstep(3.15, 5.22, _time)), dt, brace, lift)
	var phase := smoothstep(0.38, 2.86, _time)
	var travel := 0.80 * _time + 0.66 * _time * _time
	var camera := _departure_view.origin
	camera.x = lerpf(camera.x, airlock_at.x - 1.34, smoothstep(0.05, 2.65, _time)) - lift * 1.33
	camera.y = lerpf(camera.y, 3.52, smoothstep(1.19, 3.10, _time)) + lift * 1.67
	camera.z -= travel
	var shock := maxf(0.0, _time - 2.35)
	camera.y += sin(shock * 23.0) * exp(-shock * 8.0) * 0.067
	var look := (inner_aim + Vector3.FORWARD * out * 24.0).lerp(airlock_at + Vector3(-1.34, 1.38, -34.8), lift)
	var exit_view := Transform3D(Basis.IDENTITY, camera).looking_at(look, Vector3.UP)
	_shot.global_transform = Transform3D(_departure_view.basis.slerp(exit_view.basis, phase), camera)
	_shot.rotate_object_local(Vector3.BACK, -0.11 * brace + 0.25 * lift)
	_shot.fov = lerpf(_departure_fov, 77.0, out)
	_fade.color = Color(DARK, smoothstep(7.08, AIRLOCK_DURATION, _time))


func _play_recording(cue: String, at: Vector3, gain: float) -> void:
	var recordings := get_node_or_null("/root/TurnEnemyAudio")
	if recordings != null:
		recordings.play_level_at(_level, cue, at, Snd, gain)


func _pose_body(feet: Vector3, heading: float, dt: float, brace: float, drift: float) -> void:
	_rig.move_command = ((feet - _last_feet) / maxf(dt, 0.001)).slide(Vector3.UP).limit_length(9.0)
	_rig.facing_override = true
	_rig.facing_heading = heading
	_rig.rotation.x = 0.0
	_rig.rotation.z = 0.0
	_rig.advance(dt)
	_rig.global_position = feet
	_rig.body.position.y -= brace * 0.21
	_rig.rotate_object_local(Vector3.RIGHT, brace * -0.12 + drift * 0.27)
	_rig.rotate_object_local(Vector3.BACK, drift * 0.45)
	_rig.sync_replay_pose()
	_last_feet = feet


func _create_view() -> void:
	_shot = Camera3D.new()
	_shot.near = 0.11
	add_child(_shot)
	_wind = AudioStreamPlayer3D.new()
	var recordings := get_node_or_null("/root/TurnEnemyAudio")
	var wind_recording: AudioStream = recordings.level_stream("airlock_wind", true) if recordings != null else null
	_wind.stream = _wind_loop() if wind_recording == null else wind_recording
	_wind.unit_size = 10.0
	_wind.max_distance = 52.0
	_wind.volume_db = -80.0
	add_child(_wind)
	_overlay = CanvasLayer.new()
	_overlay.layer = 58
	add_child(_overlay)
	var bars := Control.new()
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(bars)
	_letterbox(bars, 0.0, 0.072)
	_letterbox(bars, 0.928, 1.0)
	_fade = ColorRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bars.add_child(_fade)
	var anchor := CenterContainer.new()
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bars.add_child(anchor)
	_title = VBoxContainer.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_constant_override("separation", 12)
	anchor.add_child(_title)
	_title.add_child(_card_text("闪回", 22, Color("95bdc3")))
	_title.add_child(_card_text("地球", 43, Color("e6eeef")))
	var subtitles := CenterContainer.new()
	subtitles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitles.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	subtitles.offset_top = -160
	subtitles.offset_bottom = -60
	subtitles.theme = Style.theme()
	bars.add_child(subtitles)
	_echo_visor = CommVisor.new()
	subtitles.add_child(_echo_visor)
	_fit_echo()
	get_viewport().size_changed.connect(_fit_echo)
	_echo_visor.hide_immediate()
	_memory_tone = AudioStreamPlayer.new()
	var recall_recording: AudioStream = recordings.level_stream("recall_tone") if recordings != null else null
	_memory_tone.stream = _recall_tone() if recall_recording == null else recall_recording
	add_child(_memory_tone)


func _fit_echo() -> void:
	if _echo_visor != null and is_instance_valid(_echo_visor):
		_echo_visor.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func _recall_tone() -> AudioStreamWAV:
	const RATE := 22050
	var samples := PackedByteArray()
	samples.resize(roundi(10.8 * RATE) * 2)
	for i in samples.size() / 2:
		var t := float(i) / RATE
		var envelope := smoothstep(0.10, 2.38, t) * (1.0 - smoothstep(8.35, 10.75, t))
		var pulse := 0.6 + 0.4 * sin(TAU * 0.28 * t)
		var note := sin(TAU * 110.0 * t) * 0.052 + sin(TAU * 164.81 * t + pulse * 0.31) * 0.037
		note += sin(TAU * 220.0 * t + 0.62) * 0.021 * smoothstep(2.40, 4.83, t)
		samples.encode_s16(i * 2, roundi(32767.0 * envelope * note * pulse))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = samples
	return stream


func _wind_loop() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 113821
	const RATE := 22050
	var samples := PackedByteArray()
	samples.resize(RATE * 2)
	var lower := 0.0
	var middle := 0.0
	for i in RATE:
		var noise := rng.randf_range(-1.0, 1.0)
		lower = lerpf(lower, noise, 0.021)
		middle = lerpf(middle, noise, 0.13)
		var edge := minf(float(i), float(RATE - i)) / float(RATE)
		var gain := smoothstep(0.0, 0.020, edge)
		var sample := clampf(lower * 2.05 + middle * 0.45 + noise * 0.07, -0.94, 0.94)
		samples.encode_s16(i * 2, roundi(sample * 32767.0 * gain))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = samples
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = RATE
	return stream


func _letterbox(parent: Control, top: float, bottom: float) -> void:
	var strip := ColorRect.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.color = Color(0.016, 0.023, 0.030)
	parent.add_child(strip)
	strip.anchor_right = 1.0
	strip.anchor_top = top
	strip.anchor_bottom = bottom


func _card_text(caption: String, size: int, tint: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	return label
