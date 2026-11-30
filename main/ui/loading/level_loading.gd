extends CanvasLayer
## Non-blocking animated loading overlay with live rotating spinner,
## smooth progress bar, percentage readout, stage status, and elapsed timer.

const Style = preload("res://ui/turn_style.gd")
const TRACK_WIDTH := 360.0
const PULSE_WIDTH := 88.0

var level_title := ""
var recall_fade := false
var _pulse: Control
var _fill: ColorRect
var _status_label: Label
var _percent_label: Label
var _spinner: _LoadingSpinner
var _clock := 0.0
var _elapsed := 0.0
var _target_progress := 0.06
var _shown_progress := 0.04
var _stage_text := "正在载入关卡"


class _LoadingSpinner extends Control:
	var angle := 0.0
	var accent := Color("#e09cff")
	var track_col := Color(0.30, 0.21, 0.35, 0.55)

	func _init() -> void:
		custom_minimum_size = Vector2(54, 54)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 4.0
		draw_arc(center, radius, 0.0, TAU, 40, track_col, 3.0, true)
		draw_arc(center, radius, angle, angle + PI * 1.15, 28, accent, 3.5, true)
		draw_arc(center, radius * 0.64, -angle * 1.4, -angle * 1.4 + PI * 0.85, 20,
			Color(accent.r, accent.g, accent.b, 0.55), 2.2, true)


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	if recall_fade:
		var veil := ColorRect.new()
		veil.color = Style.RECALL_DARK
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(veil)
		set_process(false)
		return
	var background := Style.shade(
		PackedColorArray([Style.INK, Color("#221536"), Color("#171325")]),
		PackedFloat32Array([0.0, 0.62, 1.0]), Vector2(1.0, 0.65))
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.theme = Style.theme()
	background.add_child(center)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	center.add_child(column)

	var spinner_box := CenterContainer.new()
	spinner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spinner = _LoadingSpinner.new()
	_spinner.accent = Style.FOCUS
	spinner_box.add_child(_spinner)
	column.add_child(spinner_box)

	var title := Style.label(level_title, 38)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var info_row := HBoxContainer.new()
	info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	info_row.add_theme_constant_override("separation", 12)
	column.add_child(info_row)

	_status_label = Style.label(_stage_text, 16, Style.MUTED)
	info_row.add_child(_status_label)

	_percent_label = Style.label("4%", 16, Style.FOCUS)
	info_row.add_child(_percent_label)

	var track := ColorRect.new()
	track.color = Color("#4b3658")
	track.clip_contents = true
	track.custom_minimum_size = Vector2(TRACK_WIDTH, 5)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(track)

	_fill = ColorRect.new()
	_fill.color = Style.FOCUS
	_fill.size = Vector2(TRACK_WIDTH * _shown_progress, 5)
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_fill)

	_pulse = Style.shade(
		PackedColorArray([Color(1.0, 1.0, 1.0, 0.0), Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)]),
		PackedFloat32Array([0.0, 0.55, 1.0]))
	_pulse.size = Vector2(PULSE_WIDTH, 5)
	_pulse.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_pulse)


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


func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	_elapsed += dt
	_clock = fposmod(_clock + dt, 1.15)
	_shown_progress = lerpf(_shown_progress, _target_progress, minf(1.0, dt * 10.0))
	if _spinner != null:
		_spinner.angle = fposmod(_spinner.angle + dt * 3.4, TAU)
		_spinner.queue_redraw()
	if _fill != null:
		var track_w := _fill.get_parent_control().size.x
		_fill.size.x = track_w * _shown_progress
	if _pulse != null:
		var track_w := _pulse.get_parent_control().size.x
		_pulse.position.x = lerpf(-PULSE_WIDTH, track_w, _clock / 1.15)
	_refresh_labels()
