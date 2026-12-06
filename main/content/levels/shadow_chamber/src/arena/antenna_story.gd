extends Node

const CommVisor := preload("res://ui/comm_visor.gd")
const Style := preload("res://ui/turn_style.gd")
const KeycapPrompt = preload("res://ui/interaction/keycap_prompt.gd")
const TAKEOFF_END := 3.75
const FLIGHT_END := 8.5
const U := 1.0 / 0.547
const GREETING := [
	{"speaker": "Sivi", "text": "这个意识信号?你是Nova?他们上传了你的意识?", "voice": "03_nova_boss/sivi_01", "dur": 3.6},
	{"speaker": "NOVA-04", "text": "未授权人员,执行清理", "voice": "03_nova_boss/nova_01", "dur": 2.75},
	{"speaker": "Sivi", "text": "他们把你怎么了?", "voice": "03_nova_boss/sivi_02", "dur": 2.75},
	{"speaker": "NOVA-04", "text": "权限不足,拒绝回答", "voice": "03_nova_boss/nova_03", "dur": 2.75},
	{"speaker": "Sivi", "text": "你还活着吗?", "voice": "03_nova_boss/sivi_03", "dur": 2.75},
	{"speaker": "NOVA-04", "text": "权限不足,拒绝回答", "voice": "03_nova_boss/nova_03", "dur": 2.75},
]
const SIGNAL := [
	{"speaker": "NOVA", "text": "...我被上传到了自由号...", "voice": "03_nova_boss/nova_hp50", "dur": 2.4},
	{"speaker": "NOVA", "text": "...Sivi...杀了我...", "voice": "03_nova_boss/nova_hp02", "dur": 2.4},
	{"speaker": "NOVA", "text": "逃的越远越好...", "voice": "03_nova_boss/nova_hp01", "dur": 2.4},
]
const CORPORATE := [
	{"speaker": "AETHEL 研究员", "text": "看起来他的意识有些失控?无所谓,我们会在下一版加强安全对齐和外部意图审查.", "voice": "03_nova_boss/researcher_01", "dur": 3.75},
	{"speaker": "AETHEL 研究员", "text": "Nova04型测试失败,准备05型", "voice": "03_nova_boss/researcher_02", "dur": 2.45},
]

var _host
var _visor: CommVisor
var _layer: CanvasLayer
var _fade: ColorRect
var _shot: Camera3D
var _greeting_cam: Camera3D
var _greeting_t := 0.0
var _greeting_cam_from := Transform3D.IDENTITY
var _greeting_cam_fov_from := 70.0
var _timing := 0.0
var _speech := 0.0
var _greeting_count := 0
var _signal_count := 0
var _greeting_done := false
var _upload_step := 0
var _upload_t0 := 1.15
var _upload_dur0 := 3.75
var _upload_t1 := 5.15
var _upload_dur1 := 2.45
var _upload_end := 8.82
var _start := Vector3.ZERO
var _at := Vector3.ZERO
var _dock_vehicle
var _dock_start := Transform3D.IDENTITY
var _dock_time := 0.0
var _dock_hud_visible := true
var _interaction := false


func setup(host) -> void:
	_host = host
	_layer = CanvasLayer.new()
	_layer.layer = 24
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(Style.RECALL_DARK, 0.0)
	_layer.add_child(_fade)
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	frame.offset_top = -250
	frame.offset_bottom = -70
	frame.add_theme_constant_override("margin_left", 37)
	frame.add_theme_constant_override("margin_right", 37)
	frame.theme = Style.theme()
	_layer.add_child(frame)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	frame.add_child(column)
	_visor = CommVisor.new()
	_fit_visor()
	get_viewport().size_changed.connect(_fit_visor)
	column.add_child(_visor)


func _fit_visor() -> void:
	if _visor != null and is_instance_valid(_visor):
		_visor.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func reset() -> void:
	TurnEnemyAudio.stop_voice()
	_timing = 0.0
	_speech = 0.0
	_greeting_t = 0.0
	_greeting_count = 0
	_signal_count = 0
	_greeting_done = false
	_upload_step = 0
	_interaction = false
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	var hud = _host.get_parent().get("hud") if _host != null and _host.get_parent() != null else null
	if hud != null and hud.has_method("clear_message"):
		hud.clear_message()
	if is_instance_valid(_dock_vehicle):
		_dock_vehicle.queue_free()
	_dock_vehicle = null
	_fade.color.a = 0.0
	if is_instance_valid(_shot):
		_shot.queue_free()
		_shot = null
	if is_instance_valid(_greeting_cam):
		_greeting_cam.queue_free()
		_greeting_cam = null
	if hud != null:
		hud.show()
	_host.cam.camera.far = 4500.0
	_host.cam.camera.make_current()
	for strip: MeshInstance3D in _host.arena.feed_lights:
		strip.material_override.emission_energy_multiplier = 1.76


func step(dt: float) -> void:
	if is_instance_valid(_dock_vehicle):
		_advance_dock_vehicle(dt)
	_tick_dialogue(dt)
	if _host.state in ["antenna_arrival", "intro", "fight"]:
		_inspect_panels()
	if _host.state == "antenna_arrival":
		advance_greeting()
	elif _host.state == "fight" and _speech <= 0.0:
		var body = _host.enemies[0]
		var count := 0
		if body.hp <= body.controller.max_hp * 0.5:
			count = 1
		if body.hp <= 2.0:
			count = 2
		if body.hp <= 1.0:
			count = 3
		if count > _signal_count:
			_signal_count = count
			var sig: Dictionary = SIGNAL[count - 1]
			_say(String(sig["speaker"]), String(sig["text"]), float(sig["dur"]), String(sig["voice"]))


func advance_greeting() -> void:
	if _greeting_done or _speech > 0.0:
		return
	if _greeting_count >= GREETING.size():
		_greeting_done = true
		if _host != null and _host.state not in ["antenna_greeting", "antenna_dock_departure"]:
			_finish_greeting(false)
		return
	var line: Dictionary = GREETING[_greeting_count]
	_say(String(line["speaker"]), String(line["text"]), float(line["dur"]), String(line["voice"]))
	_greeting_count += 1


func begin_greeting(vehicle: Node3D = null) -> void:
	if _host == null:
		return
	var parent = _host.get_parent()
	var hud = parent.get("hud") if parent != null else null
	_dock_hud_visible = hud.visible if hud != null else true
	if hud != null:
		if hud.has_method("clear_message"):
			hud.clear_message()
		hud.hide()
	if is_instance_valid(_dock_vehicle):
		_dock_vehicle.queue_free()
	_dock_vehicle = vehicle
	if _dock_vehicle != null and is_instance_valid(_dock_vehicle):
		_dock_start = _dock_vehicle.global_transform
		_dock_time = 0.0
	else:
		_dock_time = 0.0
	_greeting_t = 0.0
	_greeting_done = false
	_greeting_count = 0
	_speech = 0.0
	if is_instance_valid(_greeting_cam):
		_greeting_cam.queue_free()
		_greeting_cam = null
	if _host.cam != null and _host.cam.camera != null:
		_greeting_cam_from = _host.cam.camera.global_transform
		_greeting_cam_fov_from = _host.cam.camera.fov
	else:
		_greeting_cam_from = Transform3D.IDENTITY
		_greeting_cam_fov_from = 70.0
	P.set_value("cam.mode", "third")
	if _host.cam != null:
		_host.cam.set_first_person(false)
	_greeting_cam = Camera3D.new()
	_greeting_cam.near = 0.08
	_greeting_cam.far = _host.cam.camera.far if (_host.cam != null and _host.cam.camera != null) else 20000.0
	if _host.cam != null and _host.cam.camera != null:
		_greeting_cam.cull_mask = _host.cam.camera.cull_mask
	_greeting_cam.global_transform = _greeting_cam_from
	_greeting_cam.fov = _greeting_cam_fov_from
	add_child(_greeting_cam)
	_greeting_cam.make_current()
	if _host.player != null and _host.player.rig != null:
		var rig = _host.player.rig
		rig.set_first_person_view(false)
		if rig.has_method("set_body_hidden"):
			rig.set_body_hidden(false)
		rig.move_command = Vector3.ZERO
	_host.state = "antenna_greeting"
	_host.state_t = 0.0
	advance_greeting()


func _step_greeting(dt: float) -> void:
	_greeting_t += dt
	_tick_dialogue(dt)
	advance_greeting()
	if is_instance_valid(_dock_vehicle):
		_advance_dock_vehicle(dt)
	if not _host.enemies.is_empty() and is_instance_valid(_host.enemies[0]):
		_host.enemies[0].controller.advance_intro(dt)
	if _host.player != null and _host.player.rig != null:
		var rig = _host.player.rig
		rig.move_command = Vector3.ZERO
		rig.advance(dt)
	if is_instance_valid(_greeting_cam) and _host.player != null and _host.player.rig != null and not _host.enemies.is_empty() and is_instance_valid(_host.enemies[0]):
		var p_pos: Vector3 = _host.player.rig.global_position
		var b_pos: Vector3 = _host.enemies[0].rig.global_position
		var dir: Vector3 = (b_pos - p_pos).slide(Vector3.UP)
		dir = dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD
		var right := Vector3(-dir.z, 0.0, dir.x).normalized()
		if _dock_time > 0.0 and _greeting_t < 3.2:
			var two_pos := p_pos - dir * (4.2 * U) + right * (2.6 * U) + Vector3.UP * (2.4 * U)
			var two_look := p_pos.lerp(b_pos, 0.45) + Vector3.UP * (1.8 * U)
			var two_basis := Basis.looking_at((two_look - two_pos).normalized(), Vector3.UP)
			var two_xf := Transform3D(two_basis, two_pos)
			var u_sw := smoothstep(0.0, 2.8, _greeting_t)
			_greeting_cam.global_transform = _greeting_cam_from.interpolate_with(two_xf, u_sw)
			_greeting_cam.fov = lerpf(_greeting_cam_fov_from, 56.0, u_sw)
		else:
			var line_idx := clampi(_greeting_count - 1, 0, GREETING.size() - 1)
			var speaker := String(GREETING[line_idx]["speaker"])
			var desired_pos: Vector3
			var desired_look: Vector3
			var desired_fov: float
			if speaker == "NOVA-04":
				desired_pos = p_pos - dir * (2.8 * U) + right * (1.85 * U) + Vector3.UP * (2.15 * U)
				desired_look = b_pos + Vector3.UP * (2.6 * U)
				desired_fov = 48.0
			else:
				desired_pos = p_pos + dir * (3.2 * U) - right * (1.9 * U) + Vector3.UP * (1.95 * U)
				desired_look = p_pos + Vector3.UP * (1.55 * U) + dir * (0.8 * U)
				desired_fov = 46.0
			var target_dir := desired_look - desired_pos
			if target_dir.length_squared() > 0.01:
				var look_xf := Transform3D(Basis.looking_at(target_dir.normalized(), Vector3.UP), desired_pos)
				var blend := 1.0 - exp(-2.8 * dt)
				_greeting_cam.global_transform = _greeting_cam.global_transform.interpolate_with(look_xf, blend)
				_greeting_cam.fov = lerpf(_greeting_cam.fov, desired_fov, blend)
	if _greeting_done:
		_finish_greeting(false)


func skip_greeting() -> void:
	_finish_greeting(true)


func _finish_greeting(skipped: bool) -> void:
	TurnEnemyAudio.stop_voice()
	_speech = 0.0
	_greeting_done = true
	_greeting_count = GREETING.size()
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	if is_instance_valid(_greeting_cam):
		_greeting_cam.queue_free()
		_greeting_cam = null
	if skipped and is_instance_valid(_dock_vehicle):
		_dock_vehicle.queue_free()
		_dock_vehicle = null
	var parent = _host.get_parent() if _host != null else null
	var hud = parent.get("hud") if parent != null else null
	if hud != null:
		if hud.has_method("clear_message"):
			hud.clear_message()
		hud.visible = _dock_hud_visible
	if _host == null:
		return
	if _host.player != null and _host.player.rig != null:
		_host.player.rig.facing_override = false
		_host.player.rig.move_command = Vector3.ZERO
	P.set_value("cam.mode", "first")
	if _host.cam != null:
		_host.cam.set_first_person(true)
		if _host.cam.camera != null:
			_host.cam.camera.make_current()
		_host.cam.snap(_host.arena)
	if not _host.enemies.is_empty() and is_instance_valid(_host.enemies[0]):
		_host.enemies[0].controller.release_intro()
		if skipped:
			_host.enemies[0].controller.advance_intro(10.0)
			_host.enemies[0].controller.finish_intro()
	_host.state = "fight" if skipped else "intro"
	_host.state_t = 0.0


func _say(speaker: String, caption: String, seconds: float, voice_cue := "") -> void:
	var vlen := TurnEnemyAudio.play_voice(voice_cue) if not voice_cue.is_empty() else 0.0
	var dur := maxf(seconds, vlen + 0.25)
	_speech = dur
	var hud = _host.get_parent().get("hud") if _host != null and _host.get_parent() != null else null
	if hud != null and hud.visible and hud.has_method("show_message"):
		if _visor != null and is_instance_valid(_visor):
			_visor.hide_immediate()
		hud.show_message(speaker, caption, false, dur)
	elif _visor != null and is_instance_valid(_visor):
		_visor.show_message(speaker, caption)


func _tick_dialogue(dt: float) -> void:
	if _speech <= 0.0:
		return
	_speech = maxf(0.0, _speech - dt)
	if _speech <= 0.0 and _visor != null and is_instance_valid(_visor):
		_visor.hide_animated()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and _host != null and not _host.get_parent()._menus_open():
		_interaction = true


func _inspect_panels() -> void:
	var fixtures: Array = _host.arena.get("fixtures", [])
	if fixtures.is_empty():
		_interaction = false
		return
	var used := _interaction
	_interaction = false
	for f: Dictionary in fixtures:
		var at: Vector3 = f.marker.global_position
		var nearby: bool = _host.player.rig.global_position.distance_to(at) < 3.2 * U
		if not nearby or not _host.cam.camera.is_position_in_frustum(at) or not _host.geometry.segment_clear(_host.cam.camera.global_position, at):
			f.marker.hide()
			continue
		KeycapPrompt.present(f.marker, B.event_text("interact"))
		if used:
			used = false
			f.lamp.visible = not f.lamp.visible
			f.screen.material_override.emission_energy_multiplier = 3.20 if f.lamp.visible else 1.76
			Snd.play_at("ping", at, {"pos": at, "gain": 0.39})


func begin_dock_departure(vehicle: Node3D) -> void:
	begin_greeting(vehicle)


func _step_dock_departure(dt: float) -> void:
	_step_greeting(dt)


func _advance_dock_vehicle(dt: float) -> void:
	_dock_time += dt
	var lift := smoothstep(0.16, 1.14, _dock_time)
	var travel := pow(clampf((_dock_time - 0.48) / (FLIGHT_END - 0.48), 0.0, 1.0), 1.75)
	var flight := Vector3.ZERO.bezier_interpolate(
		Vector3(-13, 0, 8), Vector3(-30, 13, 58), Vector3(-211, 142, 830), travel)
	var dock_pose := _dock_start
	dock_pose.origin += (Vector3.UP * 4.7 * lift + flight) * U
	var heading := smoothstep(0.55, 1.88, _dock_time)
	var outbound := Basis.looking_at(Vector3(-0.27, 0.14, 1.0).normalized(), Vector3.UP)
	dock_pose.basis = _dock_start.basis.slerp(outbound, heading)
	_dock_vehicle.global_transform = dock_pose
	_dock_vehicle.set_engine(lerpf(0.35, 0.98, smoothstep(0.16, 1.19, _dock_time)))
	if _dock_time >= FLIGHT_END:
		_dock_vehicle.queue_free()
		_dock_vehicle = null


func cinematic(dt: float) -> bool:
	if _host.state in ["antenna_greeting", "antenna_dock_departure"]:
		_step_greeting(dt)
		return true
	if _host.state != "antenna_upload":
		return false
	if _shot == null:
		_begin_upload()
	var previous := _timing
	_timing += dt
	var sweep := smoothstep(0.38, 2.60, _timing)
	var second := smoothstep(2.15, maxf(8.0, _upload_end - 0.8), _timing)
	var stage := _at + Vector3(6.5, 3.9, -6.5) * U
	var elevated := Vector3(-24.0, 20.0, 19.0) * U
	_shot.position = _start.lerp(stage, sweep).lerp(elevated, second)
	var dish: Vector3 = _host.arena.feed_point - Vector3.UP * 4.5 * U
	var target := _at.lerp(_at + Vector3.UP * 0.70 * U, sweep).lerp(dish, second)
	_shot.look_at(target)
	_shot.fov = lerpf(70.0, 54.0, sweep)
	if _upload_step == 0 and _timing >= _upload_t0:
		_upload_step = 1
		var c0: Dictionary = CORPORATE[0]
		_say(String(c0["speaker"]), String(c0["text"]), _upload_dur0, String(c0["voice"]))
	elif _upload_step == 1 and _timing >= _upload_t1:
		_upload_step = 2
		var c1: Dictionary = CORPORATE[1]
		_say(String(c1["speaker"]), String(c1["text"]), _upload_dur1, String(c1["voice"]))
	_tick_dialogue(dt)
	var light_start := maxf(5.48, _upload_t1 - 1.2)
	for i in _host.arena.feed_lights.size():
		var u := smoothstep(light_start + i * 0.35, light_start + 1.2 + i * 0.35, _timing)
		_host.arena.feed_lights[i].material_override.emission_energy_multiplier = lerpf(1.76, 6.5, u)
	var chime_t := light_start + 1.5
	if previous < chime_t and _timing >= chime_t:
		Snd.play_at("chime", _host.arena.feed_point, {"pos": _host.arena.feed_point, "gain": 0.8})
	if _timing >= 0.28 and not _shot.current:
		_shot.make_current()
	var cut := smoothstep(0.0, 0.26, _timing) * (1.0 - smoothstep(0.30, 0.85, _timing))
	_fade.color.a = maxf(cut, smoothstep(_upload_end - 1.25, _upload_end, _timing))
	if _timing >= _upload_end:
		_finish_upload()
	return true


func skip_upload() -> void:
	if _host != null and _host.state == "antenna_upload":
		_finish_upload()


func _finish_upload() -> void:
	TurnEnemyAudio.stop_voice()
	_speech = 0.0
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	if is_instance_valid(_shot):
		_shot.queue_free()
		_shot = null
	var parent = _host.get_parent() if _host != null else null
	var hud = parent.get("hud") if parent != null else null
	if hud != null:
		hud.show()
	_host.state = "finished"


func _begin_upload() -> void:
	_upload_step = 0
	_speech = 0.0
	var d0 := maxf(float(CORPORATE[0]["dur"]), TurnEnemyAudio.voice_duration(String(CORPORATE[0]["voice"])) + 0.30)
	var d1 := maxf(float(CORPORATE[1]["dur"]), TurnEnemyAudio.voice_duration(String(CORPORATE[1]["voice"])) + 0.30)
	_upload_t0 = 1.15
	_upload_dur0 = d0
	_upload_t1 = _upload_t0 + _upload_dur0 + 0.25
	_upload_dur1 = d1
	_upload_end = _upload_t1 + _upload_dur1 + 1.0
	_host.projectiles.clear_all()
	var hud = _host.get_parent().get("hud")
	if hud != null:
		if hud.has_method("clear_message"):
			hud.clear_message()
		hud.hide()
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	for f: Dictionary in _host.arena.get("fixtures", []):
		f.marker.hide()
	P.set_value("cam.mode", "third")
	_host.cam.set_first_person(false)
	_make_camera()
	var centre: Vector3 = _host.enemies[0].rig.global_position
	_at = centre + Vector3.UP * (1.65 * U)
	_start = centre + Vector3(8.8, 5.5, -4.5) * U
	_shot.global_transform = Transform3D(Basis.looking_at(_at - _start, Vector3.UP), _start)


func _make_camera() -> void:
	_shot = Camera3D.new()
	_shot.near = 0.08
	_shot.far = _host.cam.camera.far
	_shot.cull_mask = _host.cam.camera.cull_mask
	add_child(_shot)
