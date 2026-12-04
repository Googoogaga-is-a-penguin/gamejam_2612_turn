extends Node

const CommVisor := preload("res://ui/comm_visor.gd")
const Style := preload("res://ui/turn_style.gd")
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
var _interaction := false


func setup(host) -> void:
	_host = host
	_layer = CanvasLayer.new()
	_layer.layer = 24
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0.005, 0.007, 0.016, 0.0)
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
	for f: Dictionary in _host.arena.fixtures:
		f.marker.hide()
		f.lamp.hide()
		f.screen.material_override.emission_energy_multiplier = 1.76
	for strip: MeshInstance3D in _host.arena.feed_lights:
		strip.material_override = strip.material_override.duplicate()
		strip.material_override.emission_energy_multiplier = 1.76


func step(dt: float) -> void:
	if _speech > 0.0:
		_speech = maxf(0.0, _speech - dt)
		if _speech <= 0.0 and _visor != null and is_instance_valid(_visor):
			_visor.hide_animated()
	if _host.state in ["antenna_arrival", "intro", "fight"]:
		_inspect_panels()
	var body = _host.enemies[0]
	if _host.state == "antenna_arrival" and not _greeting_done:
		if _host.player.rig.global_position.z >= 11.5 * U:
			_begin_greeting()
	if _host.state == "fight" and _speech <= 0.0:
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


func _begin_greeting() -> void:
	_host.state = "antenna_greeting"
	_host.state_t = 0.0
	_greeting_t = 0.0
	_greeting_count = 0
	_speech = 0.0
	var hud = _host.get_parent().get("hud") if _host != null and _host.get_parent() != null else null
	if hud != null:
		if hud.has_method("clear_message"):
			hud.clear_message()
		hud.hide()
	_host.projectiles.clear_all()
	for f: Dictionary in _host.arena.fixtures:
		f.marker.hide()
	var rig = _host.player.rig
	rig.cancel_attack()
	rig.move_command = Vector3.ZERO
	var body = _host.enemies[0]
	var to_boss: Vector3 = (body.global_position - rig.global_position).slide(Vector3.UP)
	if to_boss.length_squared() > 0.001:
		var yaw := atan2(-to_boss.x, -to_boss.z)
		rig.heading = yaw
		rig.rotation.y = yaw
		_host.cam.yaw = yaw
	rig.set_first_person_view(false)
	_greeting_cam_from = _host.cam.camera.global_transform
	if is_instance_valid(_greeting_cam):
		_greeting_cam.queue_free()
	_greeting_cam = Camera3D.new()
	_greeting_cam.near = 0.08
	_greeting_cam.far = 4500.0
	_greeting_cam.cull_mask = _host.cam.camera.cull_mask
	_greeting_cam.fov = 58.0
	add_child(_greeting_cam)
	_greeting_cam.global_transform = _greeting_cam_from
	_greeting_cam.make_current()
	var first_line: Dictionary = GREETING[0]
	_say(String(first_line["speaker"]), String(first_line["text"]), float(first_line["dur"]), String(first_line["voice"]))
	_greeting_count = 1


func _step_greeting(dt: float) -> void:
	_greeting_t += dt
	if _speech > 0.0:
		_speech = maxf(0.0, _speech - dt)
	var rig = _host.player.rig
	rig.move_command = Vector3.ZERO
	rig.advance(dt)
	var body = _host.enemies[0]
	var p_pos: Vector3 = rig.global_position + Vector3.UP * 1.45 * U
	var b_pos: Vector3 = body.global_position + Vector3.UP * 1.55 * U
	var mid: Vector3 = p_pos.lerp(b_pos, 0.52)
	var dir: Vector3 = (b_pos - p_pos).slide(Vector3.UP).normalized()
	var side: Vector3 = dir.cross(Vector3.UP).normalized()
	var active_speaker := String(GREETING[mini(maxi(0, _greeting_count - 1), GREETING.size() - 1)]["speaker"])
	var focus := b_pos if active_speaker == "NOVA-04" else p_pos.lerp(mid, 0.55)
	var orbit := clampf(_greeting_t * 0.04, 0.0, 1.0)
	var cam_pos := mid + side * lerpf(5.8, 4.4, orbit) * U - dir * lerpf(2.2, 0.6, orbit) * U + Vector3.UP * 1.35 * U
	var target_xf := Transform3D(Basis.IDENTITY, cam_pos).looking_at(focus, Vector3.UP)
	if is_instance_valid(_greeting_cam):
		var blend := smoothstep(0.0, 0.75, _greeting_t)
		_greeting_cam.global_transform = _greeting_cam_from.interpolate_with(target_xf, blend)
		_greeting_cam.fov = lerpf(_host.cam.camera.fov, 54.0, blend)
	if _speech <= 0.0:
		if _greeting_count >= GREETING.size():
			_finish_greeting()
		else:
			var line: Dictionary = GREETING[_greeting_count]
			_greeting_count += 1
			_say(String(line["speaker"]), String(line["text"]), float(line["dur"]), String(line["voice"]))


func skip_greeting() -> void:
	if _host != null and _host.state == "antenna_greeting":
		_finish_greeting()


func _finish_greeting() -> void:
	TurnEnemyAudio.stop_voice()
	_speech = 0.0
	_greeting_done = true
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	if is_instance_valid(_greeting_cam):
		_greeting_cam.queue_free()
		_greeting_cam = null
	var hud = _host.get_parent().get("hud") if _host != null and _host.get_parent() != null else null
	if hud != null:
		hud.show()
	P.set_value("cam.mode", "first")
	_host.cam.set_first_person(true)
	_host.cam.camera.make_current()
	_host.cam.snap(_host.arena)
	_host.state = "intro"
	_host.state_t = 0.0
	_host.enemies[0].controller.begin_intro()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and _host != null and not _host.get_parent()._menus_open():
		_interaction = true


func _inspect_panels() -> void:
	var used := _interaction
	_interaction = false
	for f: Dictionary in _host.arena.fixtures:
		var at: Vector3 = f.marker.global_position
		f.marker.visible = _host.player.rig.global_position.distance_to(at) < 3.2 * U and _host.cam.camera.is_position_in_frustum(at) and _host.geometry.segment_clear(_host.cam.camera.global_position, at)
		if f.marker.visible:
			f.marker.text = B.event_text("interact")
			if used:
				used = false
				f.lamp.visible = not f.lamp.visible
				f.screen.material_override.emission_energy_multiplier = 3.20 if f.lamp.visible else 1.76
				Snd.play_at("ping", at, {"pos": at, "gain": 0.39})


func cinematic(dt: float) -> bool:
	if _host.state == "antenna_greeting":
		_step_greeting(dt)
		return true
	if _host.state != "antenna_upload":
		return false
	if _shot == null:
		_begin_upload()
	var previous := _timing
	_timing += dt
	var sweep := smoothstep(0.38, 3.80, _timing)
	var second := smoothstep(2.60, maxf(8.0, _upload_end - 0.8), _timing)
	var stage := Vector3(8.4, 5.9, 6.5) * U
	var elevated := Vector3(-7.5, 17.0, 6.0) * U
	_shot.position = _start.lerp(stage, sweep).lerp(elevated, second)
	var target := _at.lerp(_at + Vector3.UP * 0.70 * U, sweep).lerp(_host.arena.feed_point, second)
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
	if _speech > 0.0:
		_speech = maxf(0.0, _speech - dt)
		if _speech <= 0.0 and _visor != null and is_instance_valid(_visor):
			_visor.hide_animated()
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
	for f: Dictionary in _host.arena.fixtures:
		f.marker.hide()
	P.set_value("cam.mode", "third")
	_host.cam.set_first_person(false)
	_shot = Camera3D.new()
	_shot.near = 0.08
	_shot.far = 4500.0
	_shot.cull_mask = _host.cam.camera.cull_mask
	add_child(_shot)
	_start = Vector3(9.5, 5.55, 4.5) * U
	_at = _host.arena.spawns[0].origin + Vector3.UP * 1.50 * U
	_shot.position = _start
	_shot.look_at(_at)
