extends Node

const Caption := preload("res://ui/cinematic_caption.gd")
const U := 1.0 / 0.547
const GREETING := [
	"这个意识信号?你是Nova?他们上传了你的意识?",
	"未授权人员,执行清理",
	"他们把你怎么了?",
	"权限不足,拒绝回答",
	"你还活着吗?",
	"权限不足,拒绝回答",
]
const SIGNAL := ["...我被上传到了自由号...", "...Sivi...杀了我...", "逃的越远越好..."]
const CORPORATE := [
	"看起来他的意识有些失控?无所谓,我们会在下一版加强安全对齐和外部意图审查.",
	"Nova04型测试失败,准备05型",
]

var _host
var _caption: Label
var _layer: CanvasLayer
var _fade: ColorRect
var _shot: Camera3D
var _timing := 0.0
var _speech := 0.0
var _greeting_count := 0
var _signal_count := 0
var _greeting_done := false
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
	_caption = Caption.new()
	_layer.add_child(_caption)


func reset() -> void:
	_timing = 0.0
	_speech = 0.0
	_greeting_count = 0
	_signal_count = 0
	_greeting_done = false
	_interaction = false
	_caption.hide()
	_fade.color.a = 0.0
	if is_instance_valid(_shot):
		_shot.queue_free()
		_shot = null
	_host.get_parent().hud.show()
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
		_caption.visible = _speech > 0.0
	if _host.state in ["antenna_arrival", "intro", "fight"]:
		_inspect_panels()
	var body = _host.enemies[0]
	if _host.state == "antenna_arrival" and not _greeting_done:
		if _host.player.rig.global_position.z < 11.5 * U and _greeting_count == 0:
			return
		if _speech <= 0.0:
			if _greeting_count == GREETING.size():
				_greeting_done = true
				_host.state = "intro"
				_host.state_t = 0.0
				body.controller.begin_intro()
			else:
				_say(GREETING[_greeting_count], 2.75 if _greeting_count != 0 else 3.6)
				_greeting_count += 1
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
			_say(SIGNAL[count - 1], 2.2)


func _say(caption: String, seconds: float) -> void:
	_caption.text = caption
	_caption.show()
	_speech = seconds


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
	if _host.state != "antenna_upload":
		return false
	if _shot == null:
		_begin_upload()
	var previous := _timing
	_timing += dt
	var sweep := smoothstep(0.38, 2.60, _timing)
	var second := smoothstep(2.15, 8.0, _timing)
	var stage := Vector3(8.4, 5.9, 6.5) * U
	var elevated := Vector3(-7.5, 17.0, 6.0) * U
	_shot.position = _start.lerp(stage, sweep).lerp(elevated, second)
	var target := _at.lerp(_at + Vector3.UP * 0.70 * U, sweep).lerp(_host.arena.feed_point, second)
	_shot.look_at(target)
	_shot.fov = lerpf(70.0, 54.0, sweep)
	if previous < 1.15 and _timing >= 1.15:
		_say(CORPORATE[0], 3.75)
	if previous < 4.95 and _timing >= 4.95:
		_say(CORPORATE[1], 2.45)
	_caption.visible = (_timing >= 1.15 and _timing < 4.90) or (_timing >= 4.95 and _timing < 7.40)
	for i in _host.arena.feed_lights.size():
		var u := smoothstep(5.48 + i * 0.16, 6.18 + i * 0.16, _timing)
		_host.arena.feed_lights[i].material_override.emission_energy_multiplier = lerpf(1.76, 6.5, u)
	if previous < 6.35 and _timing >= 6.35:
		Snd.play_at("chime", _host.arena.feed_point, {"pos": _host.arena.feed_point, "gain": 0.8})
	if _timing >= 0.28 and not _shot.current:
		_shot.make_current()
	var cut := smoothstep(0.0, 0.26, _timing) * (1.0 - smoothstep(0.30, 0.85, _timing))
	_fade.color.a = maxf(cut, smoothstep(7.55, 8.80, _timing))
	if _timing >= 8.82:
		_host.state = "finished"
	return true


func _begin_upload() -> void:
	_host.projectiles.clear_all()
	_host.get_parent().hud.hide()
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
