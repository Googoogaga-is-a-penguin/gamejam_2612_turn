extends Label
## One line at a time, using the campaign's cyan cinematic typography.

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 44
	offset_right = -44
	offset_top = -126
	offset_bottom = -65
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_theme_font_size_override("font_size", 23)
	add_theme_color_override("font_color", Color("c7e8f5"))
	add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.11, 0.95))
	add_theme_constant_override("outline_size", 7)
	hide()
