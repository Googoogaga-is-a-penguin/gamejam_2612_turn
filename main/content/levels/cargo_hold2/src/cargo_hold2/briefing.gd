extends CanvasLayer

const Style = preload("res://ui/turn_style.gd")
const CommVisor = preload("res://ui/comm_visor.gd")

var _fade: ColorRect
var _visor: CommVisor
var _instruction: Label
var _interaction_panel: PanelContainer
var _interaction: Label
var _fade_age := 0.0
var _line_left := 0.0
var _queued_lines: Array[String] = []
var _queued_times: Array[float] = []
var _speaker_name := "NOVA"
var _is_emergency := false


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

	_instruction = Style.label("", 23, Color(Style.BATTLE_CUE, 0.90))
	_instruction.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.10, 0.85))
	_instruction.add_theme_constant_override("outline_size", 4)
	_instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_instruction)
	_instruction.hide()

	var interaction_area := CenterContainer.new()
	interaction_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	interaction_area.anchor_right = 1.0
	interaction_area.anchor_top = 0.81
	interaction_area.anchor_bottom = 0.88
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
	_fade_age = 0.0
	_fade.color = Color(0.035, 0.045, 0.085, 0.60)
	_fade.show()
	_visor.hide_immediate()
	_queued_lines.clear()
	_queued_times.clear()
	_line_left = 0.0
	set_instruction("")
	set_interaction("")


func speak(text: String, duration: float, emergency := false) -> void:
	_speaker_name = "舰内警报" if emergency else "NOVA"
	_is_emergency = emergency
	_queued_lines.clear()
	_queued_times.clear()
	var sentences := text.replace(". ", ".\n").split("\n", false)
	var weight := 0.0
	for sentence in sentences:
		weight += float(maxi(sentence.length(), 10))
	for sentence in sentences:
		_queued_lines.append(sentence)
		_queued_times.append(duration * float(maxi(sentence.length(), 10)) / weight)
	_show_next_line()


func _show_next_line() -> void:
	if _queued_lines.is_empty():
		_visor.hide_animated()
		_instruction.visible = not _instruction.text.is_empty()
		return
	var next_text: String = _queued_lines.pop_front()
	_line_left = _queued_times.pop_front()
	_visor.show_message(_speaker_name, next_text, _is_emergency)
	_instruction.hide()


func set_instruction(text: String) -> void:
	_instruction.text = text
	_instruction.visible = not _visor.is_showing() and not text.is_empty()


func step(dt: float) -> void:
	if _fade.visible:
		_fade_age += dt
		_fade.color.a = 0.60 * (1.0 - smoothstep(0.0, 1.15, _fade_age))
		if _fade_age >= 1.15:
			_fade.hide()
	if _visor.is_showing():
		_line_left -= dt
		if _line_left <= 0.0:
			_show_next_line()


func set_interaction(text: String) -> void:
	_interaction.text = text
	_interaction_panel.visible = not text.is_empty()
