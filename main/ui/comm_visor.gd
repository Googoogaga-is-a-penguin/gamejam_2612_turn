extends PanelContainer
## Translucent sci-fi HUD communication visor for Nova / ship alerts,
## with animated audio waveform bars and natural appear/disappear transitions.

const Style = preload("res://ui/turn_style.gd")

var _speaker_label: Label
var _line_label: Label
var _wave: _WaveMeter
var _emergency := false
var _tween: Tween
var _showing := false
var _ping_at := -1000


class _WaveMeter extends Control:
	var emergency := false
	var active := false
	var _t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(48, 40)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if not active:
			return
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var bar_w := 4.0
		var gap := 4.0
		var count := 5
		var total_w := count * bar_w + (count - 1) * gap
		var x0 := (size.x - total_w) * 0.5
		var base_y := size.y - 4.0
		for i in count:
			var phase := _t * 7.2 + float(i) * 1.15
			var amp := 0.28 + 0.72 * (0.5 + 0.5 * sin(phase))
			var h := maxf(5.0, (size.y - 8.0) * amp)
			var col := Style.DANGER if emergency else Style.FOCUS.lerp(Style.ACCENT_ALT, float(i) / 4.0)
			draw_rect(Rect2(x0 + float(i) * (bar_w + gap), base_y - h, bar_w, h), Color(col, 0.85))
		var sep_col := Color(Style.DANGER, 0.36) if emergency else Color(Style.FOCUS, 0.28)
		draw_line(Vector2(size.x - 1.0, 2.0), Vector2(size.x - 1.0, size.y - 2.0), sep_col, 1.2, true)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_theme_stylebox_override("panel", Style.comm_surface(false))

	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 6)
	add_child(pad)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	pad.add_child(row)

	_wave = _WaveMeter.new()
	_wave.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_wave)

	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	row.add_child(body)

	_speaker_label = Style.label("NOVA", 17, Style.FOCUS)
	body.add_child(_speaker_label)

	_line_label = Style.label("", 25, Style.TEXT)
	_line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_line_label)

	modulate.a = 0.0
	hide()


func show_message(speaker: String, text: String, emergency := false, cue := "ui_ping") -> void:
	if not text.strip_edges().is_empty():
		_play_popup_ping(cue)
	_emergency = emergency
	_showing = true
	if _speaker_label != null:
		_speaker_label.text = speaker
		_speaker_label.add_theme_color_override("font_color", Style.DANGER if emergency else Style.FOCUS)
	if _line_label != null:
		_line_label.text = text
	if _wave != null:
		_wave.emergency = emergency
		_wave.active = true
	add_theme_stylebox_override("panel", Style.comm_surface(emergency))
	_kill_tween()
	show()
	pivot_offset = size * 0.5
	modulate.a = 0.0
	scale = Vector2(0.92, 0.86)
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, 0.24)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.26)


## 所有消息弹窗共用一声提示音；同帧/连续多弹窗去抖一次。
func _play_popup_ping(cue: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _ping_at < 120:
		return
	_ping_at = now
	# UI 脚本不直接引用关卡服务：走 TurnSession 拿到当前关卡的音频总线
	var snd: Node = null
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null and sess.has_method("sound_service"):
		snd = sess.call("sound_service")
	if snd == null:
		snd = get_node_or_null("/root/Snd")
	if snd != null and snd.has_method("play_2d"):
		snd.call("play_2d", cue, {"gain": 0.55})


func hide_animated() -> void:
	if not _showing and not visible:
		return
	_showing = false
	if _wave != null:
		_wave.active = false
	_kill_tween()
	pivot_offset = size * 0.5
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(self, "modulate:a", 0.0, 0.20)
	_tween.tween_property(self, "scale", Vector2(1.03, 0.65), 0.20)
	_tween.chain().tween_callback(func() -> void:
		if not _showing:
			hide()
			scale = Vector2.ONE
	)


func hide_immediate() -> void:
	_showing = false
	if _wave != null:
		_wave.active = false
	_kill_tween()
	modulate.a = 0.0
	scale = Vector2.ONE
	hide()


func is_showing() -> bool:
	return _showing


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
