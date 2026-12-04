extends CanvasLayer
## Non-blocking animated loading overlay with cursor-lit cold-metal grid,
## dual optical gyroscope spinner, segmented sky-blue/lavender progress bar,
## percentage readout, stage status, and wall-clock elapsed timer.
## All motion uses monotonic wall-clock time (Time.get_ticks_usec) so it stays
## decoupled from frame delta clamping during heavy background loading.

const Style = preload("res://ui/turn_style.gd")
const TRACK_WIDTH := 620.0
const SEGMENTS := 24

var level_title := ""
var recall_fade := false
var _status_label: Label
var _percent_label: Label
var _spinner: _LoadingSpinner
var _bar: _SegmentedBar
var _start_usec := 0
var _last_usec := 0
var _elapsed := 0.0
var _target_progress := 0.06
var _shown_progress := 0.04
var _stage_text := "正在载入关卡"


class _LoadingSpinner extends Control:
	var angle := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(118, 118)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 5.0
		draw_arc(center, radius, 0.0, TAU, 48, Color(0.70, 0.84, 1.0, 0.16), 1.5, true)
		draw_arc(center, radius, angle, angle + PI * 0.92, 28, Style.FOCUS, 2.6, true)
		draw_arc(center, radius, angle + PI, angle + PI * 1.72, 24, Style.ACCENT_ALT, 2.2, true)
		draw_arc(center, radius * 0.64, -angle * 1.45, -angle * 1.45 + PI * 0.88, 22,
			Color(Style.TEXT, 0.72), 1.8, true)
		var pulse := 0.85 + 0.15 * sin(angle * 2.0)
		draw_circle(center, 8.5 * pulse, Color(Style.DANGER, 0.24))
		draw_circle(center, 5.2 * pulse, Color(Style.DANGER, 0.88))
		draw_circle(center, 2.0, Color(1.0, 1.0, 1.0, 0.9))


class _SegmentedBar extends Control:
	var progress := 0.04
	var sweep := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(TRACK_WIDTH, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.08, 0.14, 0.36))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.69, 0.84, 1.0, 0.26), false, 1.0)
		var pad := 2.0
		var gap := 3.0
		var seg_w := (size.x - pad * 2.0 - gap * float(SEGMENTS - 1)) / float(SEGMENTS)
		var lit := int(round(clampf(progress, 0.0, 1.0) * float(SEGMENTS)))
		for i in SEGMENTS:
			var x := pad + float(i) * (seg_w + gap)
			var r := Rect2(x, pad, seg_w, size.y - pad * 2.0)
			if i < lit:
				var col := Style.FOCUS.lerp(Style.ACCENT_ALT, float(i) / float(SEGMENTS - 1))
				draw_rect(r, Color(col, 0.84))
			else:
				draw_rect(r, Color(0.80, 0.90, 1.0, 0.07))
		var sx := lerpf(-64.0, size.x + 64.0, sweep)
		var inner := Rect2(1.0, 1.0, maxf(0.0, size.x - 2.0), maxf(0.0, size.y - 2.0))
		var sweep_rect := Rect2(sx - 28.0, 1.0, 56.0, size.y - 2.0).intersection(inner)
		if sweep_rect.size.x > 0.0 and sweep_rect.size.y > 0.0:
			draw_rect(sweep_rect, Color(1.0, 1.0, 1.0, 0.26))


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_start_usec = Time.get_ticks_usec()
	_last_usec = _start_usec
	if recall_fade:
		var veil := ColorRect.new()
		veil.color = Style.RECALL_DARK
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(veil)
		set_process(false)
		return

	var background := Style.shade(
		PackedColorArray([Color("#0b1220"), Color("#070b14"), Color("#11192c")]),
		PackedFloat32Array([0.0, 0.55, 1.0]), Vector2(1.0, 0.72))
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)

	Style.add_metal_light(background, true, 0.44, true)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.theme = Style.theme()
	background.add_child(center)

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", Style.surface(Color(0.047, 0.075, 0.133, 0.24), Color(Style.FOCUS, 0.34), Style.ACCENT_ALT))
	center.add_child(card)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 42)
	pad.add_theme_constant_override("margin_right", 42)
	pad.add_theme_constant_override("margin_top", 36)
	pad.add_theme_constant_override("margin_bottom", 36)
	card.add_child(pad)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	pad.add_child(column)

	var spinner_box := CenterContainer.new()
	spinner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spinner = _LoadingSpinner.new()
	spinner_box.add_child(_spinner)
	column.add_child(spinner_box)

	var title := Style.label(level_title, 48, Style.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 12)
	column.add_child(info_row)

	_status_label = Style.label(_stage_text, 21, Style.MUTED)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(_status_label)

	_percent_label = Style.label("4%", 22, Style.FOCUS)
	info_row.add_child(_percent_label)

	_bar = _SegmentedBar.new()
	column.add_child(_bar)


func set_stage(stage_text: String, progress: float) -> void:
	_stage_text = stage_text
	_target_progress = clampf(maxf(_target_progress, progress), 0.0, 1.0)
	_refresh_labels()


func _refresh_labels() -> void:
	if _status_label == null:
		return
	var dots := ".".repeat(int(floor(_elapsed * 3.0)) % 4)
	_status_label.text = "%s%s  (%.1fs)" % [_stage_text, dots, _elapsed]
	_percent_label.text = "%d%%" % int(round(_shown_progress * 100.0))


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real_dt := maxf(0.0, float(now - _last_usec) / 1000000.0)
	_last_usec = now
	_elapsed = float(now - _start_usec) / 1000000.0
	_shown_progress = lerpf(_shown_progress, _target_progress, minf(1.0, real_dt * 8.0))
	if _spinner != null:
		_spinner.angle = fposmod(_elapsed * 2.8, TAU)
		_spinner.queue_redraw()
	if _bar != null:
		_bar.progress = _shown_progress
		_bar.sweep = fposmod(_elapsed, 1.25) / 1.25
		_bar.queue_redraw()
	_refresh_labels()
