extends RefCounted
## The interaction keycap for world anchors and the archive reader.

const PLATE_NAME := "KeycapPlate"
const PLATE_PIXELS := 64
const PLATE_SIZE := 0.43

static var _texture: Texture2D


static func _install(prompt: Label3D) -> void:
	if prompt.has_node(PLATE_NAME):
		return
	prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	prompt.font_size = 48
	prompt.pixel_size = 0.0060
	prompt.modulate = Color("f2f5f7")
	prompt.outline_size = 4
	prompt.outline_modulate = Color("14202a")
	prompt.no_depth_test = true
	prompt.render_priority = 2
	prompt.outline_render_priority = 1

	var plate := Sprite3D.new()
	plate.name = PLATE_NAME
	plate.texture = _plate_texture()
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.pixel_size = PLATE_SIZE / PLATE_PIXELS
	plate.no_depth_test = true
	plate.render_priority = 0
	prompt.add_child(plate)


static func present(prompt: Label3D, key: String) -> void:
	if key.is_empty() or key == "—":
		prompt.hide()
		return
	_install(prompt)
	if prompt.text != key:
		prompt.text = key
		var font := prompt.font if prompt.font != null else ThemeDB.fallback_font
		var width := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, prompt.font_size).x
		var plate := prompt.get_node(PLATE_NAME) as Sprite3D
		plate.scale.x = maxf(1.0, (width * prompt.pixel_size + 0.16) / PLATE_SIZE)
	prompt.show()


static func style_label(prompt: Label) -> void:
	var box := StyleBoxTexture.new()
	box.texture = _plate_texture()
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, 13.0)
		box.set_content_margin(side, 8.0)
	prompt.add_theme_stylebox_override("normal", box)
	prompt.add_theme_color_override("font_color", Color("f2f5f7"))
	prompt.custom_minimum_size = Vector2(40, 40)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


static func _plate_texture() -> Texture2D:
	if _texture != null:
		return _texture
	var canvas := Image.create_empty(PLATE_PIXELS, PLATE_PIXELS, false, Image.FORMAT_RGBA8)
	var center := Vector2.ONE * (PLATE_PIXELS - 1) * 0.5
	for y in PLATE_PIXELS:
		var height := float(y) / float(PLATE_PIXELS - 1)
		var fill := Color("202c37").lerp(Color("10171f"), height)
		var rim := Color("cadde5").lerp(Color("748d9e"), height)
		for x in PLATE_PIXELS:
			var point := Vector2(x, y) - center
			var square := maxf(absf(point.x), absf(point.y)) - 28.0
			var corners := (absf(point.x - point.y) - 45.0) * 0.7071
			var edge := maxf(square, corners)
			var ink := fill.lerp(rim, smoothstep(-3.1, -2.0, edge))
			ink.a = 1.0 - smoothstep(-0.5, 0.5, edge)
			canvas.set_pixel(x, y, ink)
	_texture = ImageTexture.create_from_image(canvas)
	return _texture
