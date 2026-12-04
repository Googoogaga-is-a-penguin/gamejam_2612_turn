extends CanvasLayer
## Non-intrusive bottom-right CG skip hint ("按 Tab 跳过").
## Stays hidden during normal playback, fades in on any key/mouse press,
## and fades back out after an idle timeout.

const Style = preload("res://ui/turn_style.gd")

const IDLE_TIMEOUT := 3.2

var _panel: PanelContainer
var _label: Label
var _cg_active := false
var _idle_left := 0.0
var _showing := false
var _tween: Tween


func _ready() -> void:
	layer = 85
	process_mode = Node.PROCESS_MODE_ALWAYS

	var anchor := MarginContainer.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	anchor.offset_left = -260.0
	anchor.offset_top = -78.0
	anchor.offset_right = -28.0
	anchor.offset_bottom = -24.0
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.theme = Style.theme()
	add_child(anchor)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	_panel.add_theme_stylebox_override("panel", Style.surface(
		Color(0.045, 0.075, 0.135, 0.56), Color(Style.FOCUS, 0.42), Style.ACCENT_ALT))
	anchor.add_child(_panel)

	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(pad)

	_label = Style.label("按 Tab 跳过", 20, Style.TEXT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pad.add_child(_label)

	_panel.modulate.a = 0.0
	_panel.hide()


func set_cg_active(active: bool) -> void:
	if _cg_active == active:
		return
	_cg_active = active
	if not _cg_active:
		hide_immediate()


func poke() -> void:
	if not _cg_active or _panel == null:
		return
	_idle_left = IDLE_TIMEOUT
	if _showing and _panel.visible and _panel.modulate.a > 0.9:
		return
	_showing = true
	_kill_tween()
	_panel.show()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, "modulate:a", 1.0, 0.18)


func hide_immediate() -> void:
	_showing = false
	_idle_left = 0.0
	_kill_tween()
	if _panel != null:
		_panel.modulate.a = 0.0
		_panel.hide()


func _process(delta: float) -> void:
	if not _cg_active or not _showing:
		return
	if _idle_left > 0.0:
		_idle_left = maxf(0.0, _idle_left - delta)
		if _idle_left <= 0.0:
			_fade_out()


func _fade_out() -> void:
	_showing = false
	_kill_tween()
	if _panel == null:
		return
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(_panel, "modulate:a", 0.0, 0.28)
	_tween.tween_callback(func() -> void:
		if not _showing and is_instance_valid(_panel):
			_panel.hide()
	)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
