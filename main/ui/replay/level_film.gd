extends CanvasLayer
## Presentation replay runs against a paused level and restores its captured live pose on exit.

const History = preload("res://core/film_history.gd")
const AudioHistory = preload("res://core/film_audio.gd")
const VideoWriter = preload("res://core/film_avi.gd")
const Style = preload("res://ui/turn_style.gd")
const SAMPLE_INTERVAL := 1.0 / History.SAMPLE_RATE
const EXPORT_FPS := 30

signal closed

enum View { ORBIT, FIRST, ORIGINAL }

var active := false
var _history: History
var _audio: AudioHistory
var _scene: Node3D
var _rig: Node3D
var _game_camera: Node
var _camera: Camera3D
var _live_camera: Camera3D
var _was_paused := false
var _used_occlusion := false
var _layers: Array[CanvasLayer] = []
var _paused_nodes: Dictionary[Node, int] = {}
var _master_muted := false
var _time := 0.0
var _last_sample := -1.0
var _next_sample := 0.0
var _time_stamps := PackedFloat64Array()
var _recorded := []
var _opening_mouse := false

var _cursor := 0.0
var _in := 0.0
var _out := 0.0
var _playing := false
var _exporting := false
var _mode := View.ORBIT
var _yaw := 0.6
var _pitch := -0.18
var _distance := 8.0
var _lens := 61.0
var _keyframes: Array[Dictionary] = []
var _preview_uses_keyframes := true
var _timeline: HSlider
var _time_label: Label
var _status: Label
var _play_button: Button
var _view_button: Button
var _export_button: Button
var _export_dialog: FileDialog
var _controls: PanelContainer
var _hint_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 180
	layer = 124
	hide()
	_build_ui()


func record_level(scene: Node3D) -> void:
	clear_recording()
	_scene = scene
	var player: Variant = scene.get("player")
	_rig = player.get("rig") as Node3D if is_instance_valid(player) else null
	_game_camera = scene.get("cam") as Node
	if not is_instance_valid(_rig) or not is_instance_valid(_game_camera):
		return
	_history = History.new()
	if not _history.setup(scene, _rig):
		_history = null
		return
	_audio = AudioHistory.new()
	if _audio.setup() == OK:
		_audio.resume(0.0)
	else:
		_audio.dispose()
		_audio = null
	_record_frame()


func clear_recording() -> void:
	if _history != null:
		_history.dispose()
		_history = null
	if _audio != null:
		_audio.dispose()
		_audio = null
	_scene = null
	_rig = null
	_game_camera = null
	_time = 0.0
	_last_sample = -1.0
	_next_sample = 0.0
	_time_stamps.clear()
	_recorded.clear()


func _exit_tree() -> void:
	clear_recording()


func _process(delta: float) -> void:
	var elapsed := delta / maxf(Engine.time_scale, 0.001)
	if active:
		if _playing and not _exporting:
			_seek(minf(_cursor + elapsed, _out), _preview_uses_keyframes)
			if _cursor >= _out:
				_set_playing(false)
		return
	if _history == null or not is_instance_valid(_scene):
		return
	if get_tree().paused:
		if _audio != null:
			_audio.suspend(_time)
		return
	if _audio != null:
		_audio.resume(_time)
	_time += elapsed
	if _audio != null:
		_audio.drain(_time)
	if _time >= _next_sample:
		_record_frame()


func _record_frame() -> void:
	var live := get_viewport().get_camera_3d()
	if not is_instance_valid(live):
		return
	_history.record(_time)
	_time_stamps.append(_time)
	var first: bool = bool(_game_camera.get("first_person")) and _game_camera.get("camera") == live
	var eye: Transform3D = live.global_transform if first else _game_camera.call("fp_transform")
	_recorded.append([live.global_transform, eye, live.fov, first, live.near, live.far, live.environment, live.cull_mask])
	_last_sample = _time
	_next_sample = (floorf(_time / SAMPLE_INTERVAL) + 1.0) * SAMPLE_INTERVAL


func open() -> bool:
	if active or _history == null or not is_instance_valid(_scene):
		return false
	if _time > _last_sample:
		_record_frame()
	if _recorded.is_empty():
		return false
	_was_paused = get_tree().paused
	_opening_mouse = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	_live_camera = get_viewport().get_camera_3d()
	if not is_instance_valid(_live_camera):
		return false
	if _audio != null:
		_audio.suspend(_time)
	if _scene.has_method("_release_mouse"):
		_scene.call("_release_mouse")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_pause_level_processing(_scene)
	active = true
	_master_muted = AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, true)
	_layers.clear()
	for node in _scene.find_children("*", "CanvasLayer", true, false):
		var canvas := node as CanvasLayer
		if canvas.visible:
			_layers.append(canvas)
			canvas.hide()
	_used_occlusion = get_viewport().use_occlusion_culling
	get_viewport().use_occlusion_culling = false
	_history.begin_playback(self)
	_camera = Camera3D.new()
	_camera.name = "ReplayCamera"
	add_child(_camera)
	_camera.make_current()
	_keyframes.clear()
	_preview_uses_keyframes = true
	_mode = View.ORIGINAL
	_yaw = 0.6
	_pitch = -0.18
	_distance = 8.0
	_lens = 61.0
	_in = 0.0
	_out = _last_sample
	_timeline.max_value = maxf(_out, 0.001)
	_status.text = "" if _audio != null else "音轨缓存不可用，无法导出"
	if _hint_label != null:
		var film_key := TurnSession.binding_label("debug_film")
		if film_key == "—":
			film_key = "F9"
		_hint_label.text = "右键拖动绕拍    滚轮调整距离    Ctrl＋滚轮调整视野    %s / Esc 返回" % film_key
	show()
	_seek(0.0)
	_set_playing(_out > 0.0)
	return true


func _pause_level_processing(node: Node) -> void:
	if node.process_mode in [Node.PROCESS_MODE_ALWAYS, Node.PROCESS_MODE_WHEN_PAUSED]:
		_paused_nodes[node] = node.process_mode
		node.process_mode = Node.PROCESS_MODE_PAUSABLE
	for child in node.get_children(true):
		_pause_level_processing(child)


func close() -> void:
	if not active or _exporting:
		return
	_set_playing(false)
	if is_instance_valid(_export_dialog):
		_export_dialog.queue_free()
	_history.end_playback()
	get_viewport().use_occlusion_culling = _used_occlusion
	if is_instance_valid(_live_camera):
		_live_camera.make_current()
		_history.show_traffic_frame(-1, _live_camera)
	if is_instance_valid(_camera):
		_camera.queue_free()
	_camera = null
	for canvas in _layers:
		if is_instance_valid(canvas):
			canvas.show()
	_layers.clear()
	AudioServer.set_bus_mute(0, _master_muted)
	for node in _paused_nodes:
		if is_instance_valid(node):
			node.process_mode = _paused_nodes[node]
	_paused_nodes.clear()
	active = false
	hide()
	if _audio != null and not _was_paused:
		_audio.resume(_time)
	get_tree().paused = _was_paused
	if _opening_mouse and get_window().has_focus() and is_instance_valid(_scene) and _scene.has_method("_capture_mouse"):
		_scene.call("_capture_mouse")
	closed.emit()


func _seek(time: float, use_keys := false) -> void:
	_cursor = clampf(time, 0.0, _last_sample)
	_timeline.set_value_no_signal(_cursor)
	var i := clampi(_time_stamps.bsearch(_cursor, false) - 1, 0, _recorded.size() - 1)
	var f: Array = _recorded[i]
	var next: Array = _recorded[mini(i + 1, _recorded.size() - 1)]
	var gap := _time_stamps[mini(i + 1, _time_stamps.size() - 1)] - _time_stamps[i]
	var a := 0.0 if gap <= 0.0 or gap > 0.2 else (_cursor - _time_stamps[i]) / gap
	var shot := _shot_at(_cursor) if use_keys and not _keyframes.is_empty() else _current_shot()
	_apply_camera_settings(shot)
	var mode := _mode
	_history.apply(_cursor, mode == View.FIRST or (mode == View.ORIGINAL and f[3]))
	_camera.near = f[4]
	_camera.far = f[5]
	_camera.environment = f[6]
	_camera.cull_mask = f[7]
	match mode:
		View.FIRST:
			_camera.global_transform = (f[1] as Transform3D).interpolate_with(next[1], a)
			_camera.fov = f[2] if f[3] else 70.0
		View.ORIGINAL:
			# A camera cut should remain a cut.
			var pose: Transform3D = f[0]
			if pose.origin.distance_to((next[0] as Transform3D).origin) < 3.0 \
					and pose.basis.z.dot((next[0] as Transform3D).basis.z) > 0.85:
				pose = pose.interpolate_with(next[0], a)
			_camera.global_transform = pose
			_camera.fov = f[2]
		_:
			var eye: Transform3D = (f[1] as Transform3D).interpolate_with(next[1], a)
			var center := _rig.global_position.lerp(eye.origin, 0.67)
			var basis := Basis.from_euler(Vector3(float(shot["pitch"]), float(shot["yaw"]), 0))
			var at := center + basis.z * float(shot["distance"])
			_camera.global_transform = Transform3D(basis, at)
			_camera.fov = shot["lens"]
	_history.show_traffic_frame(i, _camera)
	_refresh_labels()


func _current_shot() -> Dictionary:
	return {"time": _cursor, "mode": _mode, "yaw": _yaw, "pitch": _pitch, "distance": _distance, "lens": _lens}


func _apply_camera_settings(shot: Dictionary) -> void:
	_mode = shot["mode"]
	_yaw = shot["yaw"]
	_pitch = shot["pitch"]
	_distance = shot["distance"]
	_lens = shot["lens"]


func _store_shot() -> void:
	_set_playing(false)
	_preview_uses_keyframes = true
	var shot := _current_shot()
	for i in _keyframes.size():
		if absf(_keyframes[i]["time"] - _cursor) < 0.02:
			_keyframes[i] = shot
			_status.text = "已更新 %s 的镜头" % _stamp(_cursor)
			return
	_keyframes.append(shot)
	_keyframes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
	_status.text = "已添加 %s 的镜头" % _stamp(_cursor)


func _shot_at(time: float) -> Dictionary:
	for i in range(1, _keyframes.size()):
		var b := _keyframes[i]
		if time < float(b["time"]):
			var a := _keyframes[i - 1]
			if time <= float(a["time"]) or a["mode"] != b["mode"]:
				return a
			var t := inverse_lerp(a["time"], b["time"], time)
			return {
				"mode": a["mode"], "yaw": lerp_angle(a["yaw"], b["yaw"], t),
				"pitch": lerpf(a["pitch"], b["pitch"], t),
				"distance": lerpf(a["distance"], b["distance"], t),
				"lens": lerpf(a["lens"], b["lens"], t),
			}
	return _keyframes.back()


func _unhandled_input(event: InputEvent) -> void:
	if not active or _exporting:
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_mode = View.ORBIT
		_yaw -= event.relative.x * 0.006
		_pitch = clampf(_pitch - event.relative.y * 0.006, -1.37, 1.37)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_mode = View.ORBIT
		var direction := -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
		if event.ctrl_pressed:
			_lens = clampf(_lens + direction * 4.0, 18.0, 100.0)
		else:
			_distance = clampf(_distance * pow(1.13, direction), 1.2, 85.0)
	else:
		return
	_update_manual_preview()
	get_viewport().set_input_as_handled()


func _set_playing(value: bool) -> void:
	_playing = value
	_play_button.text = "暂停" if value else "播放"


func _cycle_view() -> void:
	_mode = (_mode + 1) % 3
	_update_manual_preview()


func _update_manual_preview() -> void:
	_preview_uses_keyframes = false
	if not _playing:
		_seek(_cursor)


func _build_ui() -> void:
	var layout := Control.new()
	layout.theme = Style.theme()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_controls = PanelContainer.new()
	_controls.add_theme_stylebox_override("panel", Style.surface(Color(0.035, 0.063, 0.11, 0.94), Color(Style.ACCENT_ALT, 0.65), Style.ACCENT_ALT))
	layout.add_child(_controls)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_controls.offset_left = 32
	_controls.offset_right = -32
	_controls.offset_top = -166
	_controls.offset_bottom = -24
	var content := VBoxContainer.new()
	_controls.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_time_label = Label.new()
	header.add_child(_time_label)
	_time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status = Label.new()
	_status.modulate = Style.MUTED
	header.add_child(_status)
	_timeline = HSlider.new()
	_timeline.custom_minimum_size.y = 31
	_timeline.step = 0.001
	content.add_child(_timeline)
	_timeline.value_changed.connect(func(t: float) -> void:
		_set_playing(false)
		_preview_uses_keyframes = true
		_seek(t, true))
	var actions := HBoxContainer.new()
	content.add_child(actions)
	_play_button = _button(actions, "播放", func() -> void:
		if _cursor >= _out:
			_seek(_in, _preview_uses_keyframes)
		_set_playing(not _playing))
	_view_button = _button(actions, "第三人称", _cycle_view)
	_button(actions, "设起点", func() -> void:
		_in = minf(_cursor, _out)
		_refresh_labels())
	_button(actions, "设终点", func() -> void:
		_out = maxf(_cursor, _in)
		_refresh_labels())
	_button(actions, "标记镜头", _store_shot)
	_export_button = _button(actions, "导出选段", _choose_export_path)
	_button(actions, "返回实战", close)
	_hint_label = Label.new()
	_hint_label.text = "右键拖动绕拍    滚轮调整距离    Ctrl＋滚轮调整视野    F9 / Esc 返回"
	_hint_label.modulate = Style.MUTED
	_hint_label.add_theme_font_size_override("font_size", 16)
	content.add_child(_hint_label)


func _button(parent: Control, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _stamp(seconds: float) -> String:
	var tenths := maxi(0, int(seconds * 10.0))
	return "%02d:%02d.%d" % [tenths / 600, (tenths / 10) % 60, tenths % 10]


func _refresh_labels() -> void:
	_time_label.text = "录像回放     %s / %s    ·    选段 %s – %s" % [_stamp(_cursor), _stamp(_last_sample), _stamp(_in), _stamp(_out)]
	_view_button.text = ["第三人称", "第一人称", "原始镜头"][_mode]
	_export_button.disabled = _audio == null or _out - _in < 1.0 / EXPORT_FPS


func dismiss_export_dialog() -> bool:
	if is_instance_valid(_export_dialog):
		_export_dialog.queue_free()
		_export_dialog = null
		return true
	return false


func _default_export_dir() -> String:
	for candidate in [
		OS.get_system_dir(OS.SYSTEM_DIR_MOVIES),
		OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS),
		OS.get_user_data_dir(),
	]:
		if not candidate.is_empty() and DirAccess.dir_exists_absolute(candidate):
			return candidate
	return ProjectSettings.globalize_path("user://")


func _choose_export_path() -> void:
	if is_instance_valid(_export_dialog):
		return
	_set_playing(false)
	var dialog := FileDialog.new()
	_export_dialog = dialog
	dialog.title = "导出录像选段"
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.add_filter("*.avi", "AVI 视频与立体声音轨")
	dialog.current_dir = _default_export_dir()
	dialog.current_file = "TURN-%d.avi" % int(Time.get_unix_time_from_system())
	dialog.file_selected.connect(func(path: String) -> void:
		dialog.queue_free()
		export_clip(path))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func export_clip(path: String) -> Error:
	if not active or _exporting or _out - _in < 1.0 / EXPORT_FPS:
		return ERR_INVALID_PARAMETER
	if _audio == null:
		return ERR_UNAVAILABLE
	_set_playing(false)
	_exporting = true
	if not path.to_lower().ends_with(".avi"):
		path += ".avi"
	var temporary := "%s.%d.part" % [path, OS.get_process_id()]
	var saved_cursor := _cursor
	var saved_shot := _current_shot()
	var count := int(ceil((_out - _in) * EXPORT_FPS))
	var audio_begin := _audio.frame_at(_in)
	var audio_end := _audio.frame_at(_out)
	var writer := VideoWriter.new()
	var size := Vector2i(get_viewport().get_visible_rect().size)
	if size.x > 1920:
		size = Vector2i(1920, roundi(1920.0 * size.y / size.x))
	var error := writer.start(temporary, size, EXPORT_FPS, _audio.sample_rate)
	if error == OK:
		for i in count:
			_seek(minf(_out, _in + float(i) / EXPORT_FPS), true)
			hide()
			await RenderingServer.frame_post_draw
			var frame := get_viewport().get_texture().get_image()
			if frame.get_size() != size:
				frame.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
			var first_sample := audio_begin + _audio.frame_at(float(i) / EXPORT_FPS)
			var next_sample := audio_begin + _audio.frame_at(float(i + 1) / EXPORT_FPS)
			var pcm := _audio.read_pcm(first_sample, next_sample - first_sample, audio_end)
			error = writer.add_frame(frame.save_jpg_to_buffer(0.9), pcm)
			if error != OK:
				break
			show()
			_controls.show()
			_status.text = "正在导出 %d%%" % roundi(100.0 * (i + 1) / count)
			await get_tree().process_frame
	if error == OK:
		error = writer.finish()
	else:
		writer.cancel()
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	if error != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	_exporting = false
	show()
	_apply_camera_settings(saved_shot)
	_seek(saved_cursor, _preview_uses_keyframes)
	_status.text = "已导出 " + path.get_file() if error == OK else "导出失败 · " + error_string(error)
	return error
