extends CanvasLayer

const RECORDS := preload("res://panopticon/assets/archive/lab_records.json")
const PLATES: Array[Texture2D] = [
	preload("res://panopticon/assets/archive/reconstruction.svg"),
	preload("res://panopticon/assets/archive/interrupted_transfer.svg"),
	preload("res://panopticon/assets/archive/eye_briefing.svg"),
]

var page := 0
var _panel: PanelContainer
var _shade: ColorRect
var _title: Label
var _subtitle: Label
var _number: Label
var _picture: TextureRect
var _body: RichTextLabel
var _action: Label
var _transition := 1.0


func _ready() -> void:
	layer = 18
	_shade = ColorRect.new()
	_shade.color = Color(0.014, 0.033, 0.053, 0.20)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)

	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.set_anchor_and_offset(SIDE_LEFT, 0.09, 0)
	_panel.set_anchor_and_offset(SIDE_TOP, 0.065, 0)
	_panel.set_anchor_and_offset(SIDE_RIGHT, 0.91, 0)
	_panel.set_anchor_and_offset(SIDE_BOTTOM, 0.935, 0)
	_panel.add_theme_stylebox_override("panel", _surface())
	add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	_subtitle = _label(17, Color("82c2d6"), top)
	_subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_number = _label(17, Color("82c2d6"), top)
	_title = _label(36, Color("d9f5fa"), column)
	var reading := HBoxContainer.new()
	reading.add_theme_constant_override("separation", 22)
	reading.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(reading)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_stretch_ratio = 3.15
	_body.add_theme_constant_override("line_separation", 6)
	_body.add_theme_font_size_override("normal_font_size", 21)
	_body.add_theme_font_size_override("bold_font_size", 21)
	_body.add_theme_color_override("default_color", Color("d5e7eb"))
	_body.add_theme_color_override("font_outline_color", Color("07131edb"))
	_body.add_theme_constant_override("outline_size", 2)
	reading.add_child(_body)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reading.add_child(_picture)
	var bottom := HBoxContainer.new()
	column.add_child(bottom)
	var browse := _label(16, Color("82c2d6"), bottom)
	browse.text = "滚轮 / Page Up / Page Down"
	browse.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action = _label(20, Color("b6eef6"), bottom)
	_action.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hide()


func open() -> void:
	show()
	page = 0
	_show_page()


func next() -> bool:
	if page == PLATES.size() - 1:
		hide()
		return true
	page += 1
	_show_page()
	return false


func step(dt: float) -> void:
	if Input.is_action_just_pressed("ui_left") and page > 0:
		page -= 1
		_show_page()
	var scroll := _body.get_v_scroll_bar()
	if Input.is_action_just_pressed("ui_page_down"):
		scroll.value += scroll.page * 0.83
	if Input.is_action_just_pressed("ui_page_up"):
		scroll.value -= scroll.page * 0.83
	_transition = move_toward(_transition, 1.0, dt * 5.5)
	_panel.modulate.a = lerpf(0.40, 1.0, smoothstep(0.0, 1.0, _transition))


func _show_page() -> void:
	var record: Dictionary = RECORDS.data[page]
	_title.text = record["title"]
	_subtitle.text = record["stamp"]
	_body.text = record["body"]
	_body.scroll_to_line(0)
	_picture.texture = PLATES[page]
	_number.text = "%02d  /  %02d" % [page + 1, PLATES.size()]
	var action := "关闭档案" if page == PLATES.size() - 1 else "下一篇"
	_action.text = "%s  %s" % [B.event_text("interact"), action]
	_transition = 0.0
	_panel.modulate.a = 0.40


func _label(size: int, tint: Color, parent: Control) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color("07131edb"))
	label.add_theme_constant_override("outline_size", 2)
	parent.add_child(label)
	return label


func _surface() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.022, 0.067, 0.10, 0.65)
	style.border_color = Color("357f92")
	style.set_border_width_all(1)
	style.content_margin_left = 25
	style.content_margin_right = 25
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	return style
