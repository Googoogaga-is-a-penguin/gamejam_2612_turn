extends Control

const FONT_SIZE := 153
const BASELINE := 128.0
const WIDTH := 460.0
const HEIGHT := 162.0


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var display := FontVariation.new()
	display.base_font = get_theme_default_font()
	display.variation_embolden = 2.25
	display.spacing_glyph = -4
	_add_slice(display, PackedVector2Array([
		Vector2.ZERO, Vector2(WIDTH, 0), Vector2(WIDTH, 82), Vector2(284, 93), Vector2(0, 93),
	]), 0.0, Color("#f2f7ff"))
	_add_slice(display, PackedVector2Array([
		Vector2(0, 94), Vector2(284, 94), Vector2(WIDTH, 83),
		Vector2(WIDTH, 89), Vector2(284, 100), Vector2(0, 100),
	]), -4.0, Color("#72ccff"))
	_add_slice(display, PackedVector2Array([
		Vector2(0, 101), Vector2(284, 101), Vector2(WIDTH, 90),
		Vector2(WIDTH, 150), Vector2(0, 150),
	]), 4.0, Color("#c5a3ff"))


func _draw() -> void:
	var y := HEIGHT - 4.0
	var cx := WIDTH * 0.5
	var half := 96.0
	draw_line(Vector2(cx - half, y), Vector2(cx, y), Color("#72ccff99"), 2.0, true)
	draw_line(Vector2(cx, y), Vector2(cx + half, y), Color("#c5a3ff99"), 2.0, true)


func _add_slice(font: Font, points: PackedVector2Array, offset: float, tone: Color) -> void:
	var mask := Polygon2D.new()
	mask.polygon = points
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	add_child(mask)
	var lettering := Node2D.new()
	lettering.draw.connect(func() -> void:
		lettering.draw_string(font, Vector2(offset + 1.0, BASELINE), "TURN",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, tone))
	mask.add_child(lettering)
