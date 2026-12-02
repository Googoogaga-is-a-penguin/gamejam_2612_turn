extends Control

const FONT_SIZE := 214
const BASELINE := 178.0
const WIDTH := 650.0
const HEIGHT := 228.0


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var display := FontVariation.new()
	display.base_font = get_theme_default_font()
	display.variation_embolden = 2.25
	display.spacing_glyph = -5
	_add_slice(display, PackedVector2Array([
		Vector2.ZERO, Vector2(WIDTH, 0), Vector2(WIDTH, 114), Vector2(400, 130), Vector2(0, 130),
	]), 0.0, Color("#f2f7ff"))
	_add_slice(display, PackedVector2Array([
		Vector2(0, 132), Vector2(400, 132), Vector2(WIDTH, 116),
		Vector2(WIDTH, 125), Vector2(400, 141), Vector2(0, 141),
	]), -6.0, Color("#72ccff"))
	_add_slice(display, PackedVector2Array([
		Vector2(0, 143), Vector2(400, 143), Vector2(WIDTH, 127),
		Vector2(WIDTH, 212), Vector2(0, 212),
	]), 6.0, Color("#c5a3ff"))


func _draw() -> void:
	var y := HEIGHT - 6.0
	var cx := WIDTH * 0.5
	var half := 148.0
	draw_line(Vector2(cx - half, y), Vector2(cx, y), Color("#72ccffaa"), 2.5, true)
	draw_line(Vector2(cx, y), Vector2(cx + half, y), Color("#c5a3ffaa"), 2.5, true)


func _add_slice(font: Font, points: PackedVector2Array, offset: float, tone: Color) -> void:
	var mask := Polygon2D.new()
	mask.polygon = points
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	add_child(mask)
	var lettering := Node2D.new()
	lettering.draw.connect(func() -> void:
		lettering.draw_string(font, Vector2(offset + 2.0, BASELINE), "TURN",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, tone))
	mask.add_child(lettering)
