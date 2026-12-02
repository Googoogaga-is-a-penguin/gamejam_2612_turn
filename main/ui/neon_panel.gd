extends StyleBox

var fill := Color.TRANSPARENT
var rim := Color.TRANSPARENT
var signal_color := Color.TRANSPARENT
var secondary_color := Color("#c5a3ff")


func _draw(item: RID, bounds: Rect2) -> void:
	if bounds.size.x <= 1.0 or bounds.size.y <= 1.0:
		return
	var end := bounds.end
	var start := bounds.position
	var slant := minf(12.0, bounds.size.x * 0.14)
	var a := start + Vector2(slant, 0.5)
	var b := Vector2(end.x - 0.5, start.y + 0.5)
	var c := end - Vector2(slant, 0.5)
	var d := Vector2(start.x + 0.5, end.y - 0.5)
	if fill.a > 0.0:
		var upper := Color(fill.r * 1.12, fill.g * 1.14, fill.b * 1.20, fill.a)
		var lower := fill.lerp(Color(secondary_color.r * 0.24, secondary_color.g * 0.22, secondary_color.b * 0.38, fill.a), 0.28)
		RenderingServer.canvas_item_add_polygon(item, PackedVector2Array([a, b, c, d]),
			PackedColorArray([upper, upper, lower, lower]))
		# Subtle top cold-glass inner highlight hairline
		var top_glint := PackedVector2Array([a + Vector2(2.0, 1.0), b + Vector2(-2.0, 1.0)])
		RenderingServer.canvas_item_add_polyline(item, top_glint,
			PackedColorArray([Color(0.90, 0.97, 1.0, 0.28), Color(0.90, 0.97, 1.0, 0.08)]), 1.0, true)
	if rim.a > 0.0:
		var rim_alt := Color(secondary_color.r, secondary_color.g, secondary_color.b, rim.a * 0.82)
		RenderingServer.canvas_item_add_polyline(item, PackedVector2Array([a, b, c, d, a]),
			PackedColorArray([rim, rim, rim_alt, rim_alt, rim]), 1.0, true)
	if signal_color.a > 0.0:
		var edge := PackedVector2Array([d + Vector2(4.0, -1.0), c + Vector2(-6.0, -1.0)])
		var edge_end := Color(secondary_color.r, secondary_color.g, secondary_color.b, signal_color.a * 0.75)
		RenderingServer.canvas_item_add_polyline(item, edge,
			PackedColorArray([Color(signal_color, 0.36), Color(edge_end, 0.28)]), 9.0, true)
		RenderingServer.canvas_item_add_polyline(item, edge,
			PackedColorArray([signal_color, edge_end]), 2.4, true)
