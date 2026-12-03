extends Node

const CommVisor := preload("res://ui/comm_visor.gd")
const Style := preload("res://ui/turn_style.gd")
const TAKEOFF_END := 3.75
const FLIGHT_END := 8.5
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
var _caption: CommVisor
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
var _dock_vehicle
var _dock_start := Transform3D.IDENTITY
var _dock_time := 0.0
var _dock_hud_visible := true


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
	var footer := VBoxContainer.new()
	footer.theme = Style.theme()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 37
	footer.offset_right = -37
	footer.offset_top = -250
	footer.offset_bottom = -70
	footer.alignment = BoxContainer.ALIGNMENT_END
	_layer.add_child(footer)
	_caption = CommVisor.new()
	footer.add_child(_caption)
	_fit_dialogue()
	get_viewport().size_changed.connect(_fit_dialogue)


func _fit_dialogue() -> void:
	_caption.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func reset() -> void:
	_timing = 0.0
	_speech = 0.0
	_greeting_count = 0
	_signal_count = 0
	_greeting_done = false
	_caption.hide_immediate()
	if is_instance_valid(_dock_vehicle):
		_dock_vehicle.queue_free()
	_dock_vehicle = null
	_fade.color.a = 0.0
	if is_instance_valid(_shot):
		_shot.queue_free()
		_shot = null
	_host.get_parent().hud.show()
	_host.cam.camera.make_current()
	for strip: MeshInstance3D in _host.arena.feed_lights:
		strip.material_override.emission_energy_multiplier = 1.76


func step(dt: float) -> void:
	if is_instance_valid(_dock_vehicle):
		_advance_dock_vehicle(dt)
	_tick_dialogue(dt)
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
			_say("NOVA-04", SIGNAL[count - 1], 2.2)


func advance_greeting() -> void:
	if _greeting_done or _speech > 0.0:
		return
	if _greeting_count == GREETING.size():
		_greeting_done = true
		_host.state = "intro"
		_host.state_t = 0.0
		_host.enemies[0].controller.release_intro()
		return
	var speaker := "SIVI" if _greeting_count % 2 == 0 else "NOVA-04"
	_say(speaker, GREETING[_greeting_count], 3.6 if _greeting_count == 0 else 2.75)
	_greeting_count += 1


func _say(speaker: String, line: String, seconds: float) -> void:
	_caption.show_message(speaker, line)
	_speech = seconds


func _tick_dialogue(dt: float) -> void:
	if _speech <= 0.0:
		return
	_speech = maxf(0.0, _speech - dt)
	if _speech <= 0.0:
		_caption.hide_animated()


func begin_dock_departure(vehicle: Node3D) -> void:
	_dock_vehicle = vehicle
	_dock_start = vehicle.global_transform
	_dock_hud_visible = _host.get_parent().hud.visible
	_host.get_parent().hud.hide()
	_host.state = "antenna_dock_departure"
	_dock_time = 0.0


func _step_dock_departure(dt: float) -> void:
	_tick_dialogue(dt)
	advance_greeting()
	_advance_dock_vehicle(dt)
	_host.enemies[0].controller.advance_intro(dt)
	_host.cam.step(dt, _host.arena)
	if _dock_time >= TAKEOFF_END:
		_host.get_parent().hud.visible = _dock_hud_visible
		_host.state = "antenna_arrival"
		_host.state_t = 0.0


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
	if _host.state == "antenna_dock_departure":
		_step_dock_departure(dt)
		return true
	if _host.state != "antenna_upload":
		return false
	if _shot == null:
		_begin_upload()
	_tick_dialogue(dt)
	var previous := _timing
	_timing += dt
	var sweep := smoothstep(0.38, 2.60, _timing)
	var second := smoothstep(2.15, 8.0, _timing)
	var stage := _at + Vector3(6.5, 3.9, -6.5) * U
	var elevated := Vector3(-24.0, 20.0, 19.0) * U
	_shot.position = _start.lerp(stage, sweep).lerp(elevated, second)
	var dish: Vector3 = _host.arena.feed_point - Vector3.UP * 4.5 * U
	var target := _at.lerp(_at + Vector3.UP * 0.70 * U, sweep).lerp(dish, second)
	_shot.look_at(target)
	_shot.fov = lerpf(70.0, 54.0, sweep)
	if previous < 1.15 and _timing >= 1.15:
		_say("AETHEL", CORPORATE[0], 3.75)
	if previous < 4.95 and _timing >= 4.95:
		_say("AETHEL", CORPORATE[1], 2.45)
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
