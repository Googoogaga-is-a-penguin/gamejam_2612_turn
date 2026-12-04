extends RefCounted
## poster_atlas.gd — one-time procedural poster atlas.
##
## 16 wanted posters / advertisements / alerts are painted into a single
## 4096x2048 texture (4 x 4 cells of 1024x512).  The atlas is rendered once
## through a throw-away SubViewport, read back, given mipmaps and then the
## viewport is freed — nothing is repainted per frame.
##
## Screens share this one texture; each screen only needs its own material with
## a different `uv_rect` (see get_uv / get_poster_material).

const Art = preload("res://rooftop_parkour/src/billboards/poster_art.gd")
const SCREEN_SHADER = preload("res://rooftop_parkour/src/billboards/screen.gdshader")

const COLS := 4
const ROWS := 4
const CELL := Vector2i(1024, 512)
const ATLAS_SIZE := Vector2i(1024 * COLS, 512 * ROWS)
const CONTENT_ASPECT := 0.5  # cell height / width

## Accent light colour per poster (drives the spill light of a billboard).
const ACCENTS := [
	Color("#ff3a46"),  # 0 wanted vesper
	Color("#ffb86a"),  # 1 wanted last seen
	Color("#7cc4ff"),  # 2 aurora heights
	Color("#48f2e4"),  # 3 kira clinic
	Color("#ff64b4"),  # 4 volt cola
	Color("#ffa44a"),  # 5 tiger noodle
	Color("#ffc23c"),  # 6 acid rain
	Color("#ffbe62"),  # 7 koval
	Color("#6fb8ff"),  # 8 air lane
	Color("#ffd9a0"),  # 9 lost drone
	Color("#ff4a4a"),  # 10 sentinel
	Color("#c07cff"),  # 11 jackpot
	Color("#8ab8ff"),  # 12 curfew
	Color("#a8ff6a"),  # 13 chrome exchange
	Color("#ff5ec4"),  # 14 pulse club
	Color("#8fe0ff"),  # 15 skylink
]

static var _tex: Texture2D = null
static var _font: Font = null
static var _building := false
static var _waiters: Array[Callable] = []


static func poster_count() -> int:
	return COLS * ROWS


static func is_ready() -> bool:
	return _tex != null


static func get_atlas_texture() -> Texture2D:
	return _tex


## UV rect (x, y, w, h) of one poster inside the atlas.
static func get_uv(index: int) -> Rect2:
	var i := posmod(index, poster_count())
	var col := i % COLS
	var row := i / COLS
	return Rect2(float(col) / float(COLS), float(row) / float(ROWS),
		1.0 / float(COLS), 1.0 / float(ROWS))


static func get_accent(index: int) -> Color:
	return ACCENTS[posmod(index, ACCENTS.size())]


## Convenience: a ready-to-use screen material bound to this shared atlas.
## Call after the atlas is ready (or connect wait_atlas()).
static func get_poster_material(index: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SCREEN_SHADER
	mat.set_shader_parameter("poster_tex", _tex)
	var uv := get_uv(index)
	mat.set_shader_parameter("uv_rect", Vector4(uv.position.x, uv.position.y, uv.size.x, uv.size.y))
	mat.set_shader_parameter("content_aspect", CONTENT_ASPECT)
	mat.set_shader_parameter("seed", float(index) * 0.618)
	return mat


## Kick off generation (idempotent).  `tree` is used to host the SubViewport.
static func ensure(tree: SceneTree) -> void:
	if _tex != null or _building:
		return
	_building = true
	_build(tree)


## Awaitable helper for previews / loading screens.
static func wait_atlas() -> Texture2D:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return _tex
	ensure(tree)
	var guard := 0
	while _tex == null and _building and guard < 240:
		await tree.process_frame
		guard += 1
	return _tex


static func _build(tree: SceneTree) -> void:
	var t0 := Time.get_ticks_msec()
	_font = _load_font()
	if _font == null:
		push_error("poster_atlas: no CJK font available")
		_building = false
		return

	var is_sw := RenderingServer.get_video_adapter_name().to_lower().find("llvmpipe") >= 0
	var vp_scale := 0.25 if is_sw else 1.0
	var vp := SubViewport.new()
	vp.name = "PosterAtlasViewport"
	vp.size = Vector2i(int(ATLAS_SIZE.x * vp_scale), int(ATLAS_SIZE.y * vp_scale))
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	var painter := Control.new()
	painter.name = "PosterPainter"
	painter.size = Vector2(ATLAS_SIZE)
	painter.scale = Vector2(vp_scale, vp_scale)
	painter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	painter.draw.connect(_paint.bind(painter))
	vp.add_child(painter)
	# Deferred: _build can be triggered from another node's _ready(), where the
	# tree root is still busy adding children.
	tree.root.add_child.call_deferred(vp)
	painter.queue_redraw()

	# UPDATE_ONCE renders on the next frame; wait for the finished draw.
	var t_paint := Time.get_ticks_msec()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var t_read := Time.get_ticks_msec()

	var img: Image = null
	var tex := vp.get_texture()
	if tex != null:
		img = tex.get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		push_error("poster_atlas: viewport readback failed")
		_building = false
		return
	var t_img := Time.get_ticks_msec()
	img.generate_mipmaps()
	_tex = ImageTexture.create_from_image(img)
	print("[billboards] poster atlas %dx%d in %d ms (paint %d, readback %d, mips %d)" % [
		img.get_width(), img.get_height(), Time.get_ticks_msec() - t0,
		t_paint - t0, t_read - t_paint, Time.get_ticks_msec() - t_img])

	_building = false
	var pending := _waiters
	_waiters = []
	for cb in pending:
		if cb.is_valid():
			cb.call(_tex)


static func _paint(canvas: CanvasItem) -> void:
	for i in COLS * ROWS:
		var col := i % COLS
		var row := i / COLS
		Art.draw_poster(canvas, _font, i, Vector2(col * CELL.x, row * CELL.y))


## Register a one-shot callback that receives the finished texture.
static func when_ready(cb: Callable) -> void:
	if _tex != null:
		cb.call(_tex)
		return
	_waiters.append(cb)
	ensure(Engine.get_main_loop() as SceneTree)


## Project font stack: OpenSans for Latin, Droid for CJK, DejaVu for symbols —
## the same trio the campaign UI uses (ui_font.tres).
## Paths are built from fragments on purpose: prepare_game rewrites res://
## literals inside level modules and the shared fonts live in the runtime tree.
static func _load_font() -> Font:
	var latin := _font_file("OpenSans-Regular.ttf")
	var cjk := _font_file("DroidSansFallbackFull.ttf")
	var sym := _font_file("DejaVuSans.ttf")
	if latin == null or cjk == null:
		var fallback := ThemeDB.fallback_font
		push_warning("poster_atlas: shared fonts missing, using ThemeDB font")
		return fallback
	var variation := FontVariation.new()
	variation.base_font = latin
	var fb: Array[Font] = [cjk]
	if sym != null:
		fb.append(sym)
	variation.fallbacks = fb
	return variation


static func _font_file(file_name: String) -> FontFile:
	var path := "res://" + "runtime/fonts/shared/" + file_name
	if not ResourceLoader.exists(path):
		return null
	var font := FontFile.new()
	if font.load_dynamic_font(path) != OK:
		return null
	# System fallback scans cost ~5 ms per unique string and dominate the atlas
	# build; the bundled chain already covers latin + CJK + symbols.
	font.allow_system_fallback = false
	return font
