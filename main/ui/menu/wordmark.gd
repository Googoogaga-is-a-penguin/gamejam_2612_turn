extends Control

const Style := preload("res://ui/turn_style.gd")
const WIDTH := 970.0
const HEIGHT := 360.0


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	accessibility_name = Style.game_title()
	var display := FontVariation.new()
	display.base_font = get_theme_default_font()
	display.variation_embolden = 1.45
	display.spacing_glyph = 1
	_add_line(display, "How Much", 109.0, 118)
	_add_line(display, "of the World", 227.0, 118)
	_add_line(display, "Can You Turn Your Back On", 305.0, 58)


func _draw() -> void:
	var y := HEIGHT - 6.0
	var cx := WIDTH * 0.5
	var half := 148.0
	draw_line(Vector2(cx - half, y), Vector2(cx, y), Color("#72ccffaa"), 2.5, true)
	draw_line(Vector2(cx, y), Vector2(cx + half, y), Color("#c5a3ffaa"), 2.5, true)


func _add_line(font: Font, line: String, baseline: float, point_size: int) -> void:
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, point_size).x
	var text_at := Vector2((WIDTH - width) * 0.5, baseline)
	var left := text_at.x - 12.0
	var right := text_at.x + width + 12.0
	var kink := lerpf(left, right, 0.62)
	var top := baseline - font.get_ascent(point_size) - 2.0
	var bottom := baseline + font.get_descent(point_size) + 2.0
	var split := baseline - point_size * 0.23
	var slope := point_size * 0.075
	var band := point_size * 0.045
	var gap := maxf(1.0, point_size * 0.009)
	var offset := point_size * 0.028
	_add_slice(font, line, text_at, point_size, 0.0, Style.TEXT, PackedVector2Array([
		Vector2(left, top), Vector2(right, top), Vector2(right, split - slope),
		Vector2(kink, split), Vector2(left, split),
	]))
	_add_slice(font, line, text_at, point_size, -offset, Style.FOCUS, PackedVector2Array([
		Vector2(left, split + gap), Vector2(kink, split + gap), Vector2(right, split - slope + gap),
		Vector2(right, split - slope + gap + band), Vector2(kink, split + gap + band), Vector2(left, split + gap + band),
	]))
	var lower := split + gap * 2.0 + band
	_add_slice(font, line, text_at, point_size, offset, Style.ACCENT_ALT, PackedVector2Array([
		Vector2(left, lower), Vector2(kink, lower), Vector2(right, lower - slope),
		Vector2(right, bottom), Vector2(left, bottom),
	]))


func _add_slice(font: Font, line: String, at: Vector2, point_size: int, offset: float,
		tone: Color, points: PackedVector2Array) -> void:
	var mask := Polygon2D.new()
	mask.polygon = points
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	add_child(mask)
	var lettering := Node2D.new()
	lettering.draw.connect(func() -> void:
		lettering.draw_string(font, at + Vector2(offset, 0.0), line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, point_size, tone))
	mask.add_child(lettering)
