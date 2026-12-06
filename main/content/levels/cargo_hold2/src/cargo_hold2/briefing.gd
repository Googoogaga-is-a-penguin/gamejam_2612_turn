extends CanvasLayer

signal dialogue_finished

const Style = preload("res://ui/turn_style.gd")
const CommVisor = preload("res://ui/comm_visor.gd")

var _fade: ColorRect
var _visor: CommVisor
var _interaction_panel: PanelContainer
var _interaction: Label
var _fade_age := 0.0
var _line_left := 0.0
var _queued_lines: Array[String] = []
var _queued_times: Array[float] = []
var _queued_voices: Array[String] = []
var _speaker_name := "NOVA"
var _is_emergency := false
var _active_text := ""


func _ready() -> void:
	layer = 43
	_fade = ColorRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)

	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	frame.offset_top = -250
	frame.offset_bottom = -70
	frame.add_theme_constant_override("margin_left", 37)
	frame.add_theme_constant_override("margin_right", 37)
	frame.theme = Style.theme()
	add_child(frame)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	frame.add_child(column)

	_visor = CommVisor.new()
	_fit_dialogue()
	get_viewport().size_changed.connect(_fit_dialogue)
	column.add_child(_visor)

	var interaction_area := CenterContainer.new()
	interaction_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	interaction_area.anchor_right = 1.0
	interaction_area.anchor_top = 0.72
	interaction_area.anchor_bottom = 0.79
	interaction_area.theme = frame.theme
	add_child(interaction_area)

	_interaction_panel = PanelContainer.new()
	_interaction_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_interaction_panel.add_theme_stylebox_override("panel", Style.surface(Color(0.047, 0.078, 0.140, 0.22), Color(Style.FOCUS, 0.34), Style.ACCENT_ALT))
	_interaction_panel.hide()
	interaction_area.add_child(_interaction_panel)

	_interaction = Style.label("", 24, Color(Style.TEXT, 0.90))
	_interaction_panel.add_child(_interaction)


func _fit_dialogue() -> void:
	if _visor != null and is_instance_valid(_visor):
		_visor.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func reset() -> void:
	TurnEnemyAudio.stop_voice()
	_fade_age = 0.0
	_fade.color = Color(0.035, 0.045, 0.085, 0.60)
	_fade.show()
	_visor.hide_immediate()
	var hud = _hud()
	if hud != null and hud.has_method("clear_message"):
		hud.clear_message()
	_queued_lines.clear()
	_queued_times.clear()
	_queued_voices.clear()
	_line_left = 0.0
	_active_text = ""
	set_instruction("")
	set_interaction("")


func speak(text: String, duration: float, emergency := false) -> void:
	_speaker_name = "舰内警报" if emergency else "NOVA"
	_is_emergency = emergency
	_queued_lines.clear()
	_queued_times.clear()
	_queued_voices.clear()
	var sentences := text.replace(". ", ".\n").split("\n", false)
	var weight := 0.0
	for sentence in sentences:
		weight += float(maxi(sentence.length(), 10))
	for sentence in sentences:
		_queued_lines.append(sentence)
		_queued_times.append(duration * float(maxi(sentence.length(), 10)) / weight)
		_queued_voices.append("")
	_show_next_line()


func speak_lines(entries: Array, emergency := false) -> void:
	_speaker_name = "舰内警报" if emergency else "NOVA"
	_is_emergency = emergency
	_queued_lines.clear()
	_queued_times.clear()
	_queued_voices.clear()
	for entry in entries:
		if entry is Dictionary:
			_queued_lines.append(String(entry.get("text", "")))
			_queued_times.append(float(entry.get("dur", 3.0)))
			_queued_voices.append(String(entry.get("voice", "")))
	_show_next_line()


func _hud():
	var parent := get_parent()
	return parent.get("hud") if parent != null else null


func is_speaking() -> bool:
	return not _active_text.is_empty() or not _queued_lines.is_empty()


func skip_dialogue() -> void:
	TurnEnemyAudio.stop_voice()
	_queued_lines.clear()
	_queued_times.clear()
	_queued_voices.clear()
	_line_left = 0.0
	_active_text = ""
	_visor.hide_immediate()
	var hud = _hud()
	if hud != null and hud.has_method("clear_message"):
		hud.clear_message()


func _show_next_line() -> void:
	if _queued_lines.is_empty():
		var had_text := not _active_text.is_empty()
		_active_text = ""
		_visor.hide_animated()
		var hud = _hud()
		if hud != null and hud.has_method("clear_message"):
			hud.clear_message()
		if had_text:
			dialogue_finished.emit()
		return
	var next_text: String = _queued_lines.pop_front()
	var base_dur: float = _queued_times.pop_front()
	var voice_cue: String = _queued_voices.pop_front() if not _queued_voices.is_empty() else ""
	var vlen := TurnEnemyAudio.play_voice(voice_cue) if not voice_cue.is_empty() else 0.0
	_line_left = maxf(base_dur, vlen + 0.25)
	_active_text = next_text
	var hud = _hud()
	if hud != null and hud.visible and hud.has_method("show_message"):
		# 游戏内统一走 HUD 的 CommVisor，保证 hint 自动抬升、只存在一个消息框
		_visor.hide_animated()
		hud.show_message(_speaker_name, next_text, _is_emergency, _line_left)
	else:
		# 开场 CG 期间 HUD 被隐藏，使用简报层自带的 CommVisor
		_visor.show_message(_speaker_name, next_text, _is_emergency)


func set_instruction(text: String) -> void:
	# 目标统一走 HUD 顶部开放式目标栏，底部仅保留 CommVisor 消息框，杜绝重叠。
	var hud = _hud()
	if hud == null or not hud.has_method("set_objective"):
		return
	if text.strip_edges().is_empty():
		hud.clear_objective()
	else:
		hud.set_objective(text)


func step(dt: float) -> void:
	if _fade.visible:
		_fade_age += dt
		_fade.color.a = 0.60 * (1.0 - smoothstep(0.0, 1.15, _fade_age))
		if _fade_age >= 1.15:
			_fade.hide()
	var hud = _hud()
	if hud != null and hud.visible and not _active_text.is_empty() and _visor.is_showing():
		# 开场 CG 结束、HUD 重新显示的瞬间，把仍在播放的简报句迁移到统一消息框
		_visor.hide_immediate()
		hud.show_message(_speaker_name, _active_text, _is_emergency, maxf(_line_left, 0.6))
	if _line_left > 0.0:
		_line_left = maxf(0.0, _line_left - dt)
		if _line_left <= 0.0 and not _active_text.is_empty():
			_show_next_line()


func set_interaction(text: String) -> void:
	_interaction.text = text
	_interaction_panel.visible = not text.is_empty()
