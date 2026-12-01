extends RefCounted
## poster_art.gd — procedural artwork for the billboard poster atlas.
##
## All 16 poster designs are painted with CanvasItem primitives into a 4x4 grid of
## 1024x512 cells.  Everything is generated once at runtime by poster_atlas.gd, so
## no image files ship with the level.
##
## Style rules for every cell:
##   * never a flat fill — gradient + grid/halftone + grain + scanlines + vignette
##   * printed look — ink edges, registration marks, barcode, print serial
##   * bilingual (中文 + English) copy, CJK from the project font
##   * wear — torn corner, scratches, drips, faded streaks.

const CW := 1024.0
const CH := 512.0

# ------------------------------------------------------------------ palette
const INK := Color("#080b11")
const NIGHT := Color("#0d1420")
const STEEL := Color("#2b3648")
const PAPER := Color("#d8cbb0")
const PAPER_DIM := Color("#b9ab8e")
const RED := Color("#e0243a")
const RED_DEEP := Color("#8f1220")
const AMBER := Color("#ffb24a")
const GOLD := Color("#ffd25e")
const CYAN := Color("#3fe2ea")
const TEAL := Color("#167f8a")
const MAGENTA := Color("#e5459c")
const VIOLET := Color("#7b5cff")
const GREEN := Color("#7ce36b")
const BONE := Color("#f2ead6")

## Text is snapped to this ladder: every extra rasterisation size forces the CJK
## font to re-render its glyph set, which is the only slow part of atlas build.
const TEXT_SIZES := [10, 12, 14, 17, 20, 24, 29, 35, 42, 50, 60, 72, 87, 105, 127]

## A tiny painting context: cell offset + font + deterministic rng.
class Pen:
	var c: CanvasItem
	var f: Font
	var ox := 0.0
	var oy := 0.0
	var rng := RandomNumberGenerator.new()
	var grain: Texture2D

	func qs(size: float) -> int:
		var best: int = TEXT_SIZES[0]
		var best_d := 1.0e9
		for step in TEXT_SIZES:
			var d: float = absf(float(step) - size)
			if d < best_d:
				best_d = d
				best = step
		return best

	func _init(canvas: CanvasItem, font: Font, origin: Vector2, seed_value: int) -> void:
		c = canvas
		f = font
		ox = origin.x
		oy = origin.y
		rng.seed = seed_value

	# -------------------------------------------------------------- primitives
	func rect(x: float, y: float, w: float, h: float, col: Color) -> void:
		c.draw_rect(Rect2(ox + x, oy + y, w, h), col, true)

	func line(a: Vector2, b: Vector2, col: Color, width := 1.0, aa := false) -> void:
		c.draw_line(Vector2(ox + a.x, oy + a.y), Vector2(ox + b.x, oy + b.y), col, width, aa)

	func multiline(points: PackedVector2Array, col: Color, width := 1.0) -> void:
		var moved := PackedVector2Array()
		moved.resize(points.size())
		for i in points.size():
			moved[i] = Vector2(ox + points[i].x, oy + points[i].y)
		c.draw_multiline(moved, col, width)

	func poly(points: PackedVector2Array, col: Color) -> void:
		var moved := PackedVector2Array()
		moved.resize(points.size())
		for i in points.size():
			moved[i] = Vector2(ox + points[i].x, oy + points[i].y)
		c.draw_colored_polygon(moved, col)

	func polyline(points: PackedVector2Array, col: Color, width := 1.5, aa := true) -> void:
		var moved := PackedVector2Array()
		moved.resize(points.size())
		for i in points.size():
			moved[i] = Vector2(ox + points[i].x, oy + points[i].y)
		c.draw_polyline(moved, col, width, aa)

	func disc(x: float, y: float, radius: float, col: Color) -> void:
		c.draw_circle(Vector2(ox + x, oy + y), radius, col, true, -1.0, false)

	func disc_aa(x: float, y: float, radius: float, col: Color) -> void:
		c.draw_circle(Vector2(ox + x, oy + y), radius, col, true, -1.0, true)

	func ring(x: float, y: float, radius: float, col: Color, width := 1.5) -> void:
		c.draw_arc(Vector2(ox + x, oy + y), radius, 0.0, TAU, 64, col, width, true)

	func arc(x: float, y: float, radius: float, from: float, to: float, col: Color, width := 2.0) -> void:
		c.draw_arc(Vector2(ox + x, oy + y), radius, from, to, 48, col, width, true)

	# ------------------------------------------------------------------ text
	func t(x: float, y: float, s: String, size: float, col: Color,
			align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
		c.draw_string(f, Vector2(ox + x, oy + y), s, align, width, qs(size), col)

	func tw(s: String, size: float) -> float:
		return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, qs(size)).x

	func th(size: float) -> float:
		return f.get_string_size("汉", HORIZONTAL_ALIGNMENT_LEFT, -1, qs(size)).y

	## Letter-spaced text (title work, signage).
	func tracked(x: float, y: float, s: String, size: float, col: Color, spacing: float) -> void:
		var cx := x
		var qsize := qs(size)
		for i in s.length():
			var ch := s[i]
			c.draw_string(f, Vector2(ox + cx, oy + y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, qsize, col)
			cx += f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, qsize).x + spacing

	func tracked_w(s: String, size: float, spacing: float) -> float:
		var total := 0.0
		var qsize := qs(size)
		for i in s.length():
			total += f.get_string_size(s[i], HORIZONTAL_ALIGNMENT_LEFT, -1, qsize).x + spacing
		return total - spacing if s.length() > 0 else 0.0

	func vtext(x: float, y: float, s: String, size: float, col: Color, spacing := 2.0) -> void:
		var cy := y
		var qsize := qs(size)
		var line_h := f.get_string_size("汉", HORIZONTAL_ALIGNMENT_LEFT, -1, qsize).y
		for i in s.length():
			c.draw_string(f, Vector2(ox + x, oy + cy), s[i], HORIZONTAL_ALIGNMENT_LEFT, -1, qsize, col)
			cy += line_h * 0.78 + spacing

	## Faux-bold: multi-pass offset stamp (the CJK face has no bold cut).
	func heavy(x: float, y: float, s: String, size: float, col: Color, weight := 1.0) -> void:
		var o := maxf(0.7, size * 0.016) * weight
		t(x, y, s, size, col)
		t(x + o, y, s, size, col)
		t(x, y + o, s, size, col)
		t(x + o, y + o, s, size, col)
		if weight > 1.15:
			t(x - o * 0.6, y + o * 0.5, s, size, col)
			t(x + o * 0.5, y - o * 0.6, s, size, col)

	func heavy_tracked(x: float, y: float, s: String, size: float, col: Color, spacing: float) -> void:
		var o := maxf(0.7, size * 0.016)
		tracked(x, y, s, size, col, spacing)
		tracked(x + o, y, s, size, col, spacing)
		tracked(x, y + o, s, size, col, spacing)
		tracked(x + o, y + o, s, size, col, spacing)

	## Outlined headline (dark halo keeps text legible over busy art).
	func outline_heavy(x: float, y: float, s: String, size: float, col: Color, halo: Color, pad := 3.0) -> void:
		var steps := 8
		for i in steps:
			var a := TAU * float(i) / float(steps)
			t(x + cos(a) * pad, y + sin(a) * pad, s, size, halo)
		heavy(x, y, s, size, col, 1.1)

	func clock_text(x: float, y: float, s: String, size: float, col: Color) -> void:
		heavy_tracked(x, y, s, size, col, size * 0.06)

	# ------------------------------------------------------------ decorations
	## Vertical gradient: one quad, interpolated vertex colours (1 draw command).
	func grad_v(x: float, y: float, w: float, h: float, top: Color, bottom: Color, _steps := 0) -> void:
		var pts := PackedVector2Array([
			Vector2(ox + x, oy + y), Vector2(ox + x + w, oy + y),
			Vector2(ox + x + w, oy + y + h), Vector2(ox + x, oy + y + h),
		])
		c.draw_polygon(pts, PackedColorArray([top, top, bottom, bottom]))

	func grad_h(x: float, y: float, w: float, h: float, left: Color, right: Color, _steps := 0) -> void:
		var pts := PackedVector2Array([
			Vector2(ox + x, oy + y), Vector2(ox + x + w, oy + y),
			Vector2(ox + x + w, oy + y + h), Vector2(ox + x, oy + y + h),
		])
		c.draw_polygon(pts, PackedColorArray([left, right, right, left]))

	## Radial glow: stacked translucent discs.
	func glow(x: float, y: float, radius: float, col: Color, strength := 0.55, steps := 12) -> void:
		for i in steps:
			var f0 := 1.0 - float(i) / float(steps)
			disc(x, y, radius * f0, Color(col.r, col.g, col.b, col.a * strength / float(steps)))

	func grid(x: float, y: float, w: float, h: float, step: float, col: Color, width := 1.0) -> void:
		var pts := PackedVector2Array()
		var gx := x
		while gx <= x + w:
			pts.append(Vector2(gx, y))
			pts.append(Vector2(gx, y + h))
			gx += step
		var gy := y
		while gy <= y + h:
			pts.append(Vector2(x, gy))
			pts.append(Vector2(x + w, gy))
			gy += step
		multiline(pts, col, width)

	## Dot screen / halftone. One multiline call = cheap.
	func halftone(x: float, y: float, w: float, h: float, step: float, col: Color, dot := 1.4) -> void:
		var pts := PackedVector2Array()
		var gy := y
		while gy <= y + h:
			var gx := x
			while gx <= x + w:
				pts.append(Vector2(gx, gy))
				pts.append(Vector2(gx + dot, gy))
				gx += step
			gy += step
		multiline(pts, col, dot)

	func scanlines(x: float, y: float, w: float, h: float, step: float, col: Color) -> void:
		var pts := PackedVector2Array()
		var gy := y
		while gy <= y + h:
			pts.append(Vector2(x, gy))
			pts.append(Vector2(x + w, gy))
			gy += step
		multiline(pts, col, 1.0)

	func speckle(x: float, y: float, w: float, h: float, count: int, col: Color, size_max := 2.4) -> void:
		for i in count:
			var px := x + rng.randf() * w
			var py := y + rng.randf() * h
			var s := 0.6 + rng.randf() * size_max
			var a := col.a * (0.25 + rng.randf() * 0.75)
			rect(px, py, s, s * rng.randf_range(0.5, 1.6), Color(col.r, col.g, col.b, a))

	func vignette(x: float, y: float, w: float, h: float, col: Color, _steps := 0, inset := 90.0) -> void:
		var clear := Color(col.r, col.g, col.b, 0.0)
		_quad_grad(x, y, w, inset, col, clear, clear, col)                       # top
		_quad_grad(x, y + h - inset, w, inset, clear, col, col, clear)            # bottom
		_quad_grad(x, y, inset, h, col, col, clear, clear)                        # left
		_quad_grad(x + w - inset, y, inset, h, clear, clear, col, col)            # right
		# corner deepening
		for corner in [Vector2(x, y), Vector2(x + w - inset, y),
				Vector2(x, y + h - inset), Vector2(x + w - inset, y + h - inset)]:
			_quad_grad(corner.x, corner.y, inset, inset, Color(col.r, col.g, col.b, col.a * 0.5),
				clear, clear, clear)

	func grain_overlay() -> void:
		c.draw_texture_rect(grain, Rect2(ox, oy, CW, CH), true, Color(1, 1, 1, 0.10))
		c.draw_texture_rect(grain, Rect2(ox, oy, CW, CH), true, Color(0.0, 0.0, 0.0, 0.16))

	func _quad_grad(x: float, y: float, w: float, h: float, c0: Color, c1: Color, c2: Color, c3: Color) -> void:
		c.draw_polygon(PackedVector2Array([
			Vector2(ox + x, oy + y), Vector2(ox + x + w, oy + y),
			Vector2(ox + x + w, oy + y + h), Vector2(ox + x, oy + y + h),
		]), PackedColorArray([c0, c1, c2, c3]))

	## Barcode: one multiline command instead of one rect per bar.
	func barcode(x: float, y: float, w: float, h: float, col: Color, thin := 2.0) -> void:
		var pts := PackedVector2Array()
		var cx := x
		while cx < x + w - 1.0:
			pts.append(Vector2(ox + cx, oy + y))
			pts.append(Vector2(ox + cx, oy + y + h))
			cx += thin * rng.randf_range(1.1, 3.2)
		c.draw_multiline(pts, col, maxf(1.0, thin * 0.8))

	func notch(x: float, y: float, w: float, h: float, col: Color) -> void:
		## corner registration / printer mark
		rect(x, y, w, 2.0, col)
		rect(x, y, 2.0, h, col)
		rect(x + w - 2.0, y, 2.0, h, col)
		rect(x, y + h - 2.0, w, 2.0, col)
		rect(x + 6.0, y + 6.0, 3.0, 3.0, col)

	func box(x: float, y: float, w: float, h: float, fill: Color, border: Color, bw := 3.0) -> void:
		rect(x, y, w, h, fill)
		notch(x, y, w, h, border)

	func chevron(x: float, y: float, w: float, h: float, col: Color, flip := false) -> void:
		var pts := PackedVector2Array([
			Vector2(x, y + h), Vector2(x + w * 0.5, y),
			Vector2(x + w, y + h), Vector2(x + w * 0.68, y + h),
			Vector2(x + w * 0.5, y + h * 0.5), Vector2(x + w * 0.32, y + h),
		])
		if flip:
			pts = PackedVector2Array([
				Vector2(x, y), Vector2(x + w * 0.5, y + h),
				Vector2(x + w, y), Vector2(x + w * 0.68, y),
				Vector2(x + w * 0.5, y + h * 0.5), Vector2(x + w * 0.32, y),
			])
		poly(pts, col)

	## Rotated rubber stamp; restores the canvas transform.
	func stamp(x: float, y: float, s: String, size: float, col: Color, angle := -0.12) -> void:
		c.draw_set_transform(Vector2(ox + x, oy + y), angle, Vector2.ONE)
		c.draw_string(f, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size), col)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# ---------------------------------------------------------------- damage
	func wear_edges(x: float, y: float, w: float, h: float, base: Color) -> void:
		# chipped paint along the perimeter, packed into one multiline command
		var pts := PackedVector2Array()
		for i in 30:
			var side := rng.randi() % 4
			var px := x + rng.randf() * w
			var py := y + rng.randf() * h
			var half := rng.randf_range(2.0, 9.0)
			match side:
				0: py = y + 1.0; pts.append(Vector2(ox + px - half, oy + py)); pts.append(Vector2(ox + px + half, oy + py))
				1: py = y + h - 1.0; pts.append(Vector2(ox + px - half, oy + py)); pts.append(Vector2(ox + px + half, oy + py))
				2: px = x + 1.0; pts.append(Vector2(ox + px, oy + py - half)); pts.append(Vector2(ox + px, oy + py + half))
				_: px = x + w - 1.0; pts.append(Vector2(ox + px, oy + py - half)); pts.append(Vector2(ox + px, oy + py + half))
		c.draw_multiline(pts, Color(base.r, base.g, base.b, 0.42), 3.0)

	func scratch(x: float, y: float, w: float, h: float, col: Color, count := 5, length := 90.0) -> void:
		for i in count:
			var px := x + rng.randf() * w
			var py := y + rng.randf() * h
			var ang := rng.randf_range(-1.25, -0.25)
			var l := length * rng.randf_range(0.35, 1.0)
			line(Vector2(px, py), Vector2(px + cos(ang) * l, py + sin(ang) * l),
				Color(col.r, col.g, col.b, col.a * rng.randf_range(0.3, 1.0)), rng.randf_range(0.8, 1.8))

	func drip(x: float, y: float, length: float, width: float, col: Color) -> void:
		rect(x, y, width, length, col)
		rect(x - width * 0.35, y - width * 0.4, width * 1.7, width * 0.8, col)

	func torn_corner(x: float, y: float, size: float, paper_col: Color, hole := true) -> void:
		## ragged corner peel at the top-right of a cell
		if hole:
			poly(PackedVector2Array([
				Vector2(x - size * 1.2, y - 2.0), Vector2(x + 2.0, y - 2.0),
				Vector2(x + 2.0, y + size * 1.4),
			]), Color(0, 0, 0, 0.92))
		var pts := PackedVector2Array([
			Vector2(x - size, y),
			Vector2(x - size * 0.10, y + size * 0.80),
			Vector2(x + size * 0.22, y + size),
		])
		poly(pts, paper_col)
		polyline(PackedVector2Array([
			Vector2(x - size * 0.10, y + size * 0.80),
			Vector2(x - size * 0.42, y + size * 0.46),
		]), Color(0, 0, 0, 0.35), 2.0)

	func printer_marks(x: float, y: float, w: float, h: float, col: Color) -> void:
		# registration crosses in the four corners
		for p in [Vector2(x + 26, y + 26), Vector2(x + w - 26, y + 26),
				Vector2(x + 26, y + h - 26), Vector2(x + w - 26, y + h - 26)]:
			line(Vector2(p.x - 9, p.y), Vector2(p.x + 9, p.y), col, 1.2)
			line(Vector2(p.x, p.y - 9), Vector2(p.x, p.y + 9), col, 1.2)
			ring(p.x, p.y, 5.0, col, 1.0)


# ====================================================================== entry
static func draw_poster(canvas: CanvasItem, font: Font, index: int, origin: Vector2) -> void:
	var pen := Pen.new(canvas, font, origin, 7919 + index * 104729)
	match index % 16:
		0: _wanted_vesper(pen)
		1: _wanted_last_seen(pen)
		2: _aurora_heights(pen)
		3: _kira_clinic(pen)
		4: _volt_cola(pen)
		5: _tiger_noodle(pen)
		6: _acid_rain(pen)
		7: _koval(pen)
		8: _air_lane(pen)
		9: _lost_drone(pen)
		10: _sentinel_watch(pen)
		11: _jackpot(pen)
		12: _curfew(pen)
		13: _chrome_exchange(pen)
		14: _pulse_club(pen)
		_: _skylink(pen)
	_finish(pen, index)


static var _grain: Texture2D


## 256x256 white-ish noise with an alpha ramp; used as a tiled print-grain
## overlay so we do not pay for thousands of individual speckle rects.
static func _grain_texture() -> Texture2D:
	if _grain != null:
		return _grain
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX
	fn.frequency = 0.09
	fn.fractal_octaves = 2
	fn.seed = 991
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var n := fn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var a := clampf(absf(n - 0.5) * 2.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_grain = ImageTexture.create_from_image(img)
	return _grain


static func _finish(p: Pen, index: int) -> void:
	# print grain + faint scanlines tie every design together.
	if p.grain != null:
		p.grain_overlay()
	p.speckle(0, 0, CW, CH, 26, Color(1, 1, 1, 0.035), 1.8)
	p.speckle(0, 0, CW, CH, 18, Color(0, 0, 0, 0.10), 2.4)
	p.scanlines(0, 0, CW, CH, 4.0, Color(0, 0, 0, 0.055))
	p.vignette(0, 0, CW, CH, Color(0, 0, 0, 0.75), 9, 110.0)
	p.wear_edges(0, 0, CW, CH, Color(0, 0, 0, 0.55))
	p.scratch(0, 0, CW, CH, Color(1, 1, 1, 0.10), 3, 130.0)
	# serial bottom-right in every poster
	p.t(CW - 34.0, CH - 18.0, "PRINT %02d · UC-2087" % index, 12, Color(1, 1, 1, 0.30),
		HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	p.printer_marks(0, 0, CW, CH, Color(1, 1, 1, 0.10))


# ====================================================================== 00
static func _wanted_vesper(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#14060a"), Color("#05070c"))
	# deep red diagonal banner
	p.poly(PackedVector2Array([Vector2(0, 0), Vector2(660, 0), Vector2(420, CH), Vector2(0, CH)]),
		Color(0.42, 0.05, 0.08, 0.55))
	p.poly(PackedVector2Array([Vector2(520, 0), Vector2(700, 0), Vector2(470, CH), Vector2(330, CH)]),
		Color(0.75, 0.09, 0.14, 0.22))
	p.grid(0, 0, CW, CH, 42.0, Color(1, 1, 1, 0.045))
	p.speckle(0, 0, CW, CH, 500, Color(0.9, 0.2, 0.2, 0.16), 3.0)

	# header
	p.rect(0, 0, CW, 44, Color(0, 0, 0, 0.55))
	p.rect(0, 44, CW, 2, Color(RED.r, RED.g, RED.b, 0.85))
	p.tracked(28, 30, "UPPER CITY SECURITY BUREAU", 19, Color(0.85, 0.82, 0.78, 0.92), 2.2)
	p.t(994, 30, "上城安保局", 20, Color(0.85, 0.82, 0.78, 0.92), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	p.t(636, 74, "CASE № VSP-07-Δ  /  档案编号", 13, Color(1, 0.85, 0.6, 0.55), HORIZONTAL_ALIGNMENT_LEFT, 0.0)

	# headline
	p.stamp(30, 196, "WANTED", 128, Color("#ef2233"), -0.055)
	p.tracked(36, 238, "UPPER CITY SECURITY · PRIORITY 07", 13, Color(1, 0.86, 0.6, 0.7), 2.4)
	p.t(36, 300, "通 缉", 60, Color("#f4e6cd"))
	p.t(36, 332, "悬赏 · BOUNTY", 17, Color(1, 0.85, 0.55, 0.8), HORIZONTAL_ALIGNMENT_LEFT, 0.0)
	p.rect(36, 344, 214, 2, Color(1, 1, 1, 0.25))
	p.heavy(36, 404, "₡ 2,500,000", 46, Color("#ffd25e"))
	p.t(38, 438, "生死不论  DEAD OR ALIVE", 19, Color("#ff9c8a"))
	p.t(38, 456, "持有或藏匿同罪 / AIDING IS A FELONY", 13, Color(1, 1, 1, 0.55))
	p.barcode(38, 470, 250, 13, Color(1, 1, 1, 0.55), 1.3)
	p.t(300, 481, "VSP-07-Δ-882", 11, Color(1, 1, 1, 0.45))

	# mech bust
	_bust(p, 566, 78, 286, 372, Color("#141821"), Color("#ff3546"), Color("#3fe2ea"))
	# mugshot height ruler
	p.rect(556, 96, 2, 330, Color(1, 1, 1, 0.22))
	for i in 9:
		var yy := 96.0 + i * 40.0
		p.rect(548, yy, 10 if i % 2 == 0 else 6, 1.5, Color(1, 1, 1, 0.4))

	# right column
	p.rect(864, 96, 132, 2, Color(1, 1, 1, 0.2))
	p.t(864, 132, "VESPER", 40, Color("#f2ead6"))
	p.t(864, 158, "代号 · 夜祷", 18, Color(1, 0.8, 0.55, 0.9))
	p.t(864, 190, "机甲叛逃者", 20, Color("#ff8f7a"))
	p.t(864, 212, "MECH DEFECTOR", 15, Color(1, 1, 1, 0.62))
	p.t(864, 250, "危险等级 THREAT", 12, Color(1, 1, 1, 0.5))
	for i in 5:
		p.rect(864 + i * 26, 258, 22, 9, Color("#e0243a") if i < 5 else Color(1, 1, 1, 0.2))
	p.t(864, 300, "最后出现 LAST SEEN", 12, Color(1, 1, 1, 0.5))
	p.t(864, 320, "第 7 区 · 河岸", 17, Color("#f2ead6"))
	p.t(864, 340, "SECTOR 7 / RIVERSIDE", 13, Color(1, 1, 1, 0.55))
	p.t(864, 378, "上城安保热线", 12, Color(1, 1, 1, 0.5))
	p.heavy(864, 404, "0800-773-001", 22, Color("#ffd25e"))

	# red warning tape bottom
	p.rect(0, CH - 20, CW, 20, Color(0.55, 0.06, 0.08, 0.92))
	p.tracked(28, CH - 5, "WARNING · 全城通缉 · APPROACH WITH LETHAL FORCE · 允许致命武力", 12,
		Color(1, 0.86, 0.62, 0.9), 1.2)

	p.torn_corner(CW - 8, 8, 74, Color(0.16, 0.13, 0.11, 1.0))
	p.drip(470, 44, 60, 3.0, Color(0.55, 0.05, 0.07, 0.55))
	p.drip(438, 44, 34, 2.0, Color(0.55, 0.05, 0.07, 0.45))


static func _bust(p: Pen, x: float, y: float, w: float, h: float,
		base: Color, rim: Color, visor: Color) -> void:
	# backlight halo
	p.glow(x + w * 0.5, y + h * 0.42, w * 0.62, Color(rim.r, rim.g, rim.b, 1.0), 0.30, 18)
	# shoulders / armoured torso
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.10, y + h), Vector2(x + w * 0.16, y + h * 0.72),
		Vector2(x + w * 0.34, y + h * 0.60), Vector2(x + w * 0.50, y + h * 0.57),
		Vector2(x + w * 0.66, y + h * 0.60), Vector2(x + w * 0.84, y + h * 0.72),
		Vector2(x + w * 0.90, y + h),
	]), base)
	# collar armour plates
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.30, y + h * 0.66), Vector2(x + w * 0.44, y + h * 0.60),
		Vector2(x + w * 0.44, y + h * 0.80), Vector2(x + w * 0.28, y + h * 0.86),
	]), base.lerp(rim, 0.10))
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.70, y + h * 0.66), Vector2(x + w * 0.56, y + h * 0.60),
		Vector2(x + w * 0.56, y + h * 0.80), Vector2(x + w * 0.72, y + h * 0.86),
	]), base.lerp(rim, 0.10))
	# neck
	p.rect(x + w * 0.42, y + h * 0.50, w * 0.16, h * 0.14, base)
	# head shell
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.36, y + h * 0.20), Vector2(x + w * 0.52, y + h * 0.06),
		Vector2(x + w * 0.68, y + h * 0.17), Vector2(x + w * 0.72, y + h * 0.34),
		Vector2(x + w * 0.64, y + h * 0.48), Vector2(x + w * 0.44, y + h * 0.49),
		Vector2(x + w * 0.35, y + h * 0.36),
	]), base.lerp(Color.WHITE, 0.03))
	# rim light
	p.polyline(PackedVector2Array([
		Vector2(x + w * 0.36, y + h * 0.22), Vector2(x + w * 0.52, y + h * 0.065),
		Vector2(x + w * 0.68, y + h * 0.175),
	]), Color(rim.r, rim.g, rim.b, 0.85), 3.0)
	p.polyline(PackedVector2Array([
		Vector2(x + w * 0.68, y + h * 0.20), Vector2(x + w * 0.73, y + h * 0.35),
		Vector2(x + w * 0.64, y + h * 0.48),
	]), Color(rim.r, rim.g, rim.b, 0.45), 2.0)
	# visor slit
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.40, y + h * 0.265), Vector2(x + w * 0.66, y + h * 0.245),
		Vector2(x + w * 0.65, y + h * 0.31), Vector2(x + w * 0.41, y + h * 0.325),
	]), Color(visor.r, visor.g, visor.b, 0.92))
	p.glow(x + w * 0.53, y + h * 0.29, 34.0, Color(visor.r, visor.g, visor.b, 1.0), 0.55)
	p.rect(x + w * 0.40, y + h * 0.265, w * 0.26, 2.0, Color(1, 1, 1, 0.6))
	# helmet crest + antenna
	p.poly(PackedVector2Array([
		Vector2(x + w * 0.50, y + h * 0.05), Vector2(x + w * 0.58, y + h * 0.02),
		Vector2(x + w * 0.60, y + h * 0.10), Vector2(x + w * 0.52, y + h * 0.11),
	]), base.lerp(Color.WHITE, 0.10))
	p.line(Vector2(x + w * 0.70, y + h * 0.16), Vector2(x + w * 0.78, y + h * 0.02),
		Color(rim.r, rim.g, rim.b, 0.8), 2.0)
	p.disc(x + w * 0.78, y + h * 0.02, 3.0, Color(1, 0.4, 0.4, 0.95))
	# jaw vents + panel seams
	for i in 3:
		p.rect(x + w * 0.47 + i * 0.045 * w, y + h * 0.39, w * 0.03, 3.0, Color(1, 1, 1, 0.16))
	p.line(Vector2(x + w * 0.50, y + h * 0.60), Vector2(x + w * 0.50, y + h * 0.98),
		Color(1, 1, 1, 0.08), 2.0)
	# crosshair
	p.ring(x + w * 0.53, y + h * 0.30, w * 0.30, Color(1, 1, 1, 0.10), 1.0)
	p.line(Vector2(x + w * 0.53 - 40, y + h * 0.30), Vector2(x + w * 0.53 - 26, y + h * 0.30), Color(1, 1, 1, 0.25), 1.5)
	p.line(Vector2(x + w * 0.53 + 26, y + h * 0.30), Vector2(x + w * 0.53 + 40, y + h * 0.30), Color(1, 1, 1, 0.25), 1.5)


# ====================================================================== 01
static func _wanted_last_seen(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#cfc1a4"), Color("#a99a7d"))
	# aged paper stains
	p.glow(180, 120, 260, Color(0.35, 0.26, 0.13, 1.0), 0.22)
	p.glow(880, 430, 240, Color(0.30, 0.22, 0.10, 1.0), 0.20)
	p.grid(0, 0, CW, CH, 64.0, Color(0.25, 0.2, 0.12, 0.10))
	p.speckle(0, 0, CW, CH, 700, Color(0.2, 0.15, 0.08, 0.20), 2.6)
	p.halftone(0, 0, CW, 150, 5.0, Color(0.2, 0.15, 0.08, 0.05), 1.5)

	p.rect(0, 0, CW, 56, Color("#14110c"))
	p.tracked(28, 36, "PUBLIC NOTICE · 公共告示", 24, Color("#e8dcc0"), 3.0)
	p.t(996, 36, "07 / 第7区", 20, Color("#e8dcc0"), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)

	p.heavy(30, 132, "最后目击", 74, Color("#1a1610"))
	p.tracked(32, 164, "LAST SEEN", 30, Color("#7c2418"), 7.0)
	p.rect(30, 178, 430, 3, Color("#1a1610"))

	# portrait frame + profile silhouette
	p.rect(36, 196, 300, 236, Color("#241d13"))
	p.rect(44, 204, 284, 220, Color("#c2b394"))
	p.grid(44, 204, 284, 220, 28.0, Color(0.30, 0.24, 0.15, 0.25))
	# side profile bust (face pointing right)
	p.poly(PackedVector2Array([
		Vector2(132, 420), Vector2(130, 366), Vector2(150, 346), Vector2(152, 322),
		Vector2(162, 302), Vector2(156, 286), Vector2(166, 262), Vector2(182, 246),
		Vector2(208, 240), Vector2(228, 246), Vector2(240, 260), Vector2(246, 276),
		Vector2(238, 284), Vector2(254, 298), Vector2(246, 310), Vector2(252, 320),
		Vector2(241, 326), Vector2(247, 336), Vector2(235, 342), Vector2(241, 354),
		Vector2(228, 364), Vector2(216, 370), Vector2(206, 388), Vector2(204, 420),
	]), Color("#1c1710"))
	# hair mass + ear
	p.poly(PackedVector2Array([
		Vector2(160, 300), Vector2(164, 262), Vector2(184, 244), Vector2(210, 240),
		Vector2(222, 250), Vector2(196, 262), Vector2(180, 288),
	]), Color("#0f0c08"))
	p.disc(196, 302, 9, Color("#2a2116"))
	p.arc(196, 302, 11, -1.1, 1.1, Color(0.12, 0.1, 0.06, 0.8), 2.0)
	p.disc(214, 292, 3.4, Color("#7c2418"))
	p.line(Vector2(210, 316), Vector2(238, 312), Color(0.75, 0.16, 0.1, 0.65), 2.0)
	p.line(Vector2(176, 350), Vector2(198, 344), Color(0.12, 0.1, 0.06, 0.55), 1.6)
	p.line(Vector2(150, 380), Vector2(210, 380), Color(1, 1, 1, 0.20), 2.0)
	p.poly(PackedVector2Array([
		Vector2(86, 424), Vector2(96, 404), Vector2(128, 396), Vector2(178, 392),
		Vector2(238, 394), Vector2(276, 404), Vector2(292, 424),
	]), Color("#1c1710"))
	p.line(Vector2(128, 396), Vector2(178, 392), Color(1, 1, 1, 0.18), 1.6)
	p.line(Vector2(238, 394), Vector2(276, 404), Color(1, 1, 1, 0.12), 1.4)
	p.rect(44, 204, 284, 3, Color(0.15, 0.12, 0.08, 0.7))
	for i in 6:
		p.t(52, 224 + i * 34, "%d" % (180 + i * 10), 10, Color(0.3, 0.24, 0.15, 0.5))

	p.t(40, 456, "身高 1.87m · 机械义肢 · 左臂编号 07", 14, Color(0.15, 0.12, 0.08, 0.85))

	# right column copy
	var x := 372.0
	p.t(x, 214, "姓名 UNKNOWN", 14, Color(0.25, 0.2, 0.12, 0.7))
	p.heavy(x, 250, "VESPER", 34, Color("#1a1610"))
	p.rect(x, 262, 400, 2, Color(0.2, 0.16, 0.1, 0.5))
	p.t(x, 292, "身份：前 KOVAL 动力实验体", 17, Color("#2a2318"))
	p.t(x, 318, "IDENT: EX-KOVAL DYNAMICS SUBJECT", 13, Color(0.3, 0.25, 0.15, 0.8))
	p.t(x, 352, "危险 · 携带军用级推进器", 17, Color("#7c2418"))
	p.t(x, 376, "ARMED · MILITARY THRUSTER RIG", 13, Color(0.3, 0.25, 0.15, 0.8))

	p.rect(x, 396, 620, 62, Color("#1a1610"))
	p.t(x + 16, 420, "提供线索奖励 REWARD FOR INFO", 14, Color("#d8cbb0"))
	p.heavy(x + 16, 448, "₡ 800,000", 30, Color("#ffd25e"))
	p.t(x + 330, 424, "热线 HOTLINE", 12, Color("#c9bca0"))
	p.heavy(x + 330, 448, "0800-VESPER", 24, Color("#e8dcc0"))

	p.t(x, 490, "禁止包庇 · AIDING A FUGITIVE IS A FELONY · 上城安保局", 13, Color(0.2, 0.16, 0.1, 0.75))
	p.barcode(760, 452, 220, 26, Color(0.15, 0.12, 0.08, 0.75), 1.4)
	p.stamp(660, 126, "通缉 WANTED", 38, Color(0.72, 0.12, 0.10, 0.52), -0.10)
	p.ring(858, 108, 52, Color(0.72, 0.12, 0.10, 0.20), 5.0)
	p.drip(700, 56, 74, 4.0, Color(0.35, 0.27, 0.15, 0.35))
	p.torn_corner(CW - 6, 6, 60, Color("#c9bb9e"))


# ====================================================================== 02
static func _aurora_heights(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#0a1430"), Color("#2a1a4d"), 72)
	p.glow(700, 150, 340, Color(0.35, 0.55, 1.0, 1.0), 0.45)
	p.glow(820, 330, 200, Color(0.85, 0.35, 0.75, 1.0), 0.30)
	# moon
	p.disc(846, 98, 34, Color(0.92, 0.94, 1.0, 0.9))
	p.disc(858, 90, 30, Color("#0d1733"))
	# skyline
	var bx := 0.0
	for i in 9:
		var bw := 54.0 + (i % 3) * 26.0
		var bh := 90.0 + float((i * 37) % 150)
		var by := CH - 96.0 - bh
		p.rect(bx, by, bw, bh + 96.0, Color(0.06, 0.09, 0.18, 0.95))
		for wy in range(int(by) + 8, int(CH) - 90, 16):
			for wx in range(int(bx) + 6, int(bx + bw) - 8, 13):
				if p.rng.randf() < 0.5:
					p.rect(wx, wy, 5, 6, Color(0.55, 0.85, 1.0, p.rng.randf_range(0.2, 0.8)))
		bx += bw + 6.0
	# hero tower with lit crown
	p.rect(688, 168, 116, CH - 168, Color("#111b38"))
	p.rect(688, 168, 116, 6, Color(CYAN.r, CYAN.g, CYAN.b, 0.85))
	for wy in range(186, 400, 15):
		for wx in range(698, 792, 14):
			if p.rng.randf() < 0.62:
				p.rect(wx, wy, 8, 8, Color(0.55, 0.9, 1.0, p.rng.randf_range(0.25, 0.9)))
	for i in 4:
		p.rect(700 + i * 26, 150 - i * 10, 6, 18, Color(CYAN.r, CYAN.g, CYAN.b, 0.75))
	p.line(Vector2(746, 168), Vector2(746, 120), Color(CYAN.r, CYAN.g, CYAN.b, 0.8), 2.0)
	p.disc(746, 118, 3.5, Color(1, 0.35, 0.45, 1.0))
	# rain / haze overlay
	p.speckle(0, 0, CW, CH, 260, Color(0.6, 0.8, 1.0, 0.12), 1.6)

	# copy block left
	p.rect(0, 0, 640, 0, Color(0, 0, 0, 0))  # no-op keeps layout readable
	p.grad_v(0, 0, 420, CH, Color(0.03, 0.05, 0.13, 0.92), Color(0.03, 0.05, 0.13, 0.0), 56)
	p.t(44, 106, "上城地产 · 云顶系列", 19, Color(0.62, 0.86, 0.95, 0.9))
	p.heavy(40, 196, "极光公寓", 88, Color("#f2f6ff"))
	p.tracked(44, 236, "AURORA HEIGHTS", 26, Color(CYAN.r, CYAN.g, CYAN.b, 0.95), 8.0)
	p.t(46, 288, "住在云层之上 · 产权 999 年", 20, Color(0.75, 0.83, 0.95, 0.92))
	p.t(46, 314, "OWN THE SKYLINE · 999-YEAR DEED", 13, Color(0.55, 0.65, 0.8, 0.8))
	p.rect(46, 336, 340, 2, Color(0.55, 0.8, 1.0, 0.35))
	p.t(46, 372, "88F – 140F   ·   从", 20, Color(0.9, 0.94, 1.0, 0.9))
	p.heavy(180, 376, "₡ 3.2M", 34, Color(GOLD))
	p.t(46, 400, "起 / STARTING", 13, Color(0.6, 0.7, 0.85, 0.8))
	p.rect(46, 424, 300, 44, Color(0.06, 0.12, 0.24, 0.9))
	p.rect(46, 424, 300, 2, Color(CYAN.r, CYAN.g, CYAN.b, 0.9))
	p.t(60, 452, "售楼热线 0800-AURORA", 19, Color("#d9f3ff"))
	p.t(46, 490, "KOVAL DYNAMICS 承建 · 销售中心：第 2 区 云环 88 号", 12, Color(0.55, 0.65, 0.8, 0.75))
	p.torn_corner(CW - 10, 10, 64, Color(0.1, 0.12, 0.2, 1.0))


# ====================================================================== 03
static func _kira_clinic(p: Pen) -> void:
	p.grad_h(0, 0, CW, CH, Color("#04181c"), Color("#0a2b33"))
	p.grid(0, 0, CW, CH, 48.0, Color(0.25, 0.9, 0.9, 0.06))
	p.glow(270, 260, 290, Color(0.20, 0.95, 0.92, 1.0), 0.40)
	# big eye graphic on the left
	var ex := 250.0
	var ey := 256.0
	# circuit traces
	for i in 12:
		var a := TAU * float(i) / 12.0
		var pts := PackedVector2Array()
		var rx := ex + cos(a) * 150.0
		var ry := ey + sin(a) * 110.0
		pts.append(Vector2(rx, ry))
		pts.append(Vector2(ex + cos(a) * 226.0, ey + sin(a) * 168.0))
		pts.append(Vector2(ex + cos(a) * 226.0 + (14 if i % 2 == 0 else -14), ey + sin(a) * 168.0))
		p.polyline(pts, Color(0.3, 0.85, 0.85, 0.35), 1.5)
		p.disc(ex + cos(a) * 226.0, ey + sin(a) * 168.0, 3.0, Color(0.45, 1.0, 0.95, 0.6))
	# eye almond
	p.poly(PackedVector2Array([
		Vector2(ex - 170, ey), Vector2(ex - 80, ey - 74), Vector2(ex + 80, ey - 74),
		Vector2(ex + 170, ey), Vector2(ex + 80, ey + 74), Vector2(ex - 80, ey + 74),
	]), Color("#0b1f22"))
	p.polyline(PackedVector2Array([
		Vector2(ex - 170, ey), Vector2(ex - 80, ey - 74), Vector2(ex + 80, ey - 74),
		Vector2(ex + 170, ey),
	]), Color(0.45, 1.0, 0.95, 0.9), 3.0)
	# iris
	p.disc_aa(ex, ey, 62, Color(0.08, 0.35, 0.38, 1.0))
	p.ring(ex, ey, 62, Color(0.5, 1.0, 0.96, 0.95), 3.0)
	p.ring(ex, ey, 44, Color(0.35, 0.9, 0.9, 0.55), 1.5)
	for i in 24:
		var a2 := TAU * float(i) / 24.0
		p.line(Vector2(ex + cos(a2) * 46, ey + sin(a2) * 46),
			Vector2(ex + cos(a2) * 58, ey + sin(a2) * 58), Color(0.4, 1.0, 0.95, 0.6), 1.5)
	p.disc_aa(ex, ey, 22, Color(0.01, 0.05, 0.06, 1.0))
	p.disc_aa(ex - 8, ey - 8, 7, Color(1, 1, 1, 0.85))
	# lens flares
	p.glow(ex, ey, 150, Color(0.3, 1.0, 0.95, 1.0), 0.22)

	# right copy
	var x := 520.0
	p.rect(x - 20, 44, 2, CH - 88, Color(0.35, 0.95, 0.9, 0.35))
	p.t(x, 90, "KIRA 神经义体诊所", 20, Color(0.55, 1.0, 0.95, 0.9))
	p.tracked(x, 116, "KIRA NEUROCLINIC", 14, Color(0.4, 0.75, 0.75, 0.85), 4.0)
	p.heavy(x, 190, "换一双", 58, Color("#eafffb"))
	p.heavy(x, 250, "看得见雨的", 58, Color("#eafffb"))
	p.heavy(x, 310, "眼睛", 58, Color(CYAN))
	p.t(x, 346, "OPTIC REBUILD · 义眼重建 · 12 期免息", 18, Color(0.7, 0.95, 0.95, 0.9))
	p.rect(x, 366, 470, 2, Color(0.35, 0.95, 0.9, 0.4))

	# price / promo chips
	p.box(x, 386, 214, 62, Color(0.03, 0.12, 0.13, 0.9), Color(0.35, 0.95, 0.9, 0.7), 2.0)
	p.t(x + 12, 410, "全套眼科手术", 13, Color(0.6, 0.9, 0.9, 0.8))
	p.heavy(x + 12, 436, "₡ 18,000 起", 22, Color(GOLD))
	p.box(x + 234, 386, 236, 62, Color(0.03, 0.12, 0.13, 0.9), Color(0.35, 0.95, 0.9, 0.7), 2.0)
	p.t(x + 246, 410, "第 7 区 河岸街 12 号", 13, Color(0.6, 0.9, 0.9, 0.8))
	p.t(x + 246, 436, "24H 急诊 · 无痛换肢", 17, Color("#d9fffb"))
	p.t(x, 486, "KIRA MEDICAL GROUP · 执照 UC-MED-7719 · 幻痛治疗 · 记忆备份", 12, Color(0.4, 0.65, 0.65, 0.8))
	p.torn_corner(CW - 8, 8, 58, Color(0.05, 0.18, 0.2, 1.0))


# ====================================================================== 04
static func _volt_cola(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#160b2c"), Color("#2a0f33"), 64)
	p.glow(700, 210, 330, Color(0.9, 0.25, 0.6, 1.0), 0.42)
	p.glow(760, 240, 160, Color(0.3, 0.9, 0.95, 1.0), 0.30)
	p.grid(0, 0, CW, CH, 36.0, Color(1, 0.5, 0.9, 0.07))
	# lightning bolt backdrop
	p.poly(PackedVector2Array([
		Vector2(560, 20), Vector2(660, 20), Vector2(600, 210),
		Vector2(700, 210), Vector2(520, 500), Vector2(580, 270),
		Vector2(500, 270),
	]), Color(0.85, 0.25, 0.65, 0.16))
	p.glow(610, 260, 220, Color(0.9, 0.3, 0.7, 1.0), 0.20)

	# can
	var cx := 760.0
	var cy := 250.0
	p.rect(cx - 78, cy - 128, 156, 250, Color("#121826"))
	p.rect(cx - 78, cy - 128, 156, 14, Color("#8b93a5"))
	p.rect(cx - 78, cy + 108, 156, 16, Color("#8b93a5"))
	p.grad_h(cx - 78, cy - 114, 156, 222, Color("#e5459c"), Color("#3fe2ea"), 48)
	p.rect(cx - 78, cy - 114, 46, 222, Color(1, 1, 1, 0.18))
	p.rect(cx + 18, cy - 114, 20, 222, Color(1, 1, 1, 0.10))
	p.rect(cx - 78, cy - 40, 156, 52, Color(0.04, 0.05, 0.1, 0.85))
	p.heavy(cx - 70, cy - 2, "VOLT", 38, Color("#f6f1ff"))
	p.t(cx - 70, cy + 22, "电解能量饮", 15, Color(0.9, 0.85, 1.0, 0.9))
	# bubbles
	for i in 26:
		var bx := cx - 70 + p.rng.randf() * 140.0
		var by := cy - 110 + p.rng.randf() * 210.0
		p.ring(bx, by, p.rng.randf_range(2.0, 7.0), Color(1, 1, 1, 0.35), 1.2)
	p.rect(cx - 84, cy - 136, 168, 8, Color(0.9, 0.95, 1.0, 0.35))

	# copy
	p.tracked(48, 62, "VOLT NEON ELECTROLYTE", 16, Color(1, 0.55, 0.85, 0.9), 4.0)
	p.heavy(44, 160, "今夜", 76, Color("#f7efff"))
	p.heavy(44, 236, "不断电", 76, Color("#ff6fb5"))
	p.tracked(48, 276, "STAY WIRED", 26, Color(CYAN.r, CYAN.g, CYAN.b, 0.95), 9.0)
	p.t(48, 318, "电解质 + 咖啡因 + 微量锂", 17, Color(0.85, 0.8, 0.95, 0.85))
	p.t(48, 342, "ELECTROLYTES · CAFFEINE · TRACE LITHIUM", 12, Color(0.65, 0.6, 0.8, 0.75))
	p.rect(48, 362, 380, 2, Color(1, 0.5, 0.8, 0.35))
	p.heavy(48, 412, "₡ 12.50", 40, Color(GOLD))
	p.t(48, 440, "500ml · 每罐", 14, Color(0.8, 0.75, 0.9, 0.75))
	p.t(48, 486, "上城自动贩卖机 · 24H 配送 · 未成年人禁止饮用", 12, Color(0.6, 0.55, 0.7, 0.7))
	p.stamp(300, 470, "ICE COLD", 22, Color(0.6, 0.95, 1.0, 0.65), 0.14)
	p.torn_corner(CW - 8, 8, 56, Color(0.12, 0.07, 0.16, 1.0))


# ====================================================================== 05
static func _tiger_noodle(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#2a0b08"), Color("#160707"), 64)
	p.glow(300, 300, 320, Color(1.0, 0.45, 0.15, 1.0), 0.38)
	p.grid(0, 0, CW, CH, 56.0, Color(1, 0.6, 0.3, 0.05))
	# lantern glow
	for i in 3:
		var lx := 860.0 - i * 190.0
		p.line(Vector2(lx, 0), Vector2(lx, 70), Color(0.9, 0.7, 0.4, 0.5), 2.0)
		p.disc(lx, 88, 26, Color(0.95, 0.35, 0.12, 0.9))
		p.disc(lx, 88, 20, Color(1, 0.72, 0.35, 0.95))
		p.glow(lx, 88, 60, Color(1, 0.5, 0.2, 1.0), 0.35)
		p.rect(lx - 2, 108, 4, 14, Color(0.85, 0.6, 0.3, 0.7))
	# bowl
	var bx := 300.0
	var by := 330.0
	p.poly(PackedVector2Array([
		Vector2(bx - 210, by - 40), Vector2(bx + 210, by - 40),
		Vector2(bx + 150, by + 128), Vector2(bx - 150, by + 128),
	]), Color("#161013"))
	p.poly(PackedVector2Array([
		Vector2(bx - 210, by - 40), Vector2(bx + 210, by - 40),
		Vector2(bx + 200, by - 14), Vector2(bx - 200, by - 14),
	]), Color("#b8331f"))
	p.polyline(PackedVector2Array([
		Vector2(bx - 210, by - 40), Vector2(bx - 150, by + 128), Vector2(bx + 150, by + 128),
		Vector2(bx + 210, by - 40),
	]), Color(1, 0.55, 0.25, 0.55), 3.0)
	# broth
	p.poly(PackedVector2Array([
		Vector2(bx - 196, by - 34), Vector2(bx + 196, by - 34),
		Vector2(bx + 160, by + 34), Vector2(bx - 160, by + 34),
	]), Color("#e6a03a"))
	p.poly(PackedVector2Array([
		Vector2(bx - 176, by - 26), Vector2(bx + 120, by - 26),
		Vector2(bx + 100, by + 6), Vector2(bx - 150, by + 6),
	]), Color("#ffcf6a"))
	# noodles
	for i in 7:
		var pts := PackedVector2Array()
		for j in 9:
			pts.append(Vector2(bx - 170 + j * 40.0, by - 10 + sin(j * 1.3 + i) * 9.0 + i * 3.0))
		p.polyline(pts, Color(1, 0.92, 0.68, 0.9), 4.0)
	# egg + nori + chopsticks
	p.disc(bx + 96, by - 6, 30, Color("#f7f0e0"))
	p.disc(bx + 96, by - 6, 15, Color("#f2a33c"))
	p.rect(bx - 150, by - 30, 54, 44, Color("#1d2a22"))
	p.line(Vector2(bx + 120, by - 150), Vector2(bx + 210, by - 30), Color(0.75, 0.55, 0.35, 1.0), 6.0)
	p.line(Vector2(bx + 152, by - 156), Vector2(bx + 236, by - 40), Color(0.75, 0.55, 0.35, 1.0), 6.0)
	# steam
	for i in 4:
		var pts2 := PackedVector2Array()
		for j in 10:
			pts2.append(Vector2(bx - 110 + i * 70.0 + sin(j * 0.7 + i) * 16.0, by - 60 - j * 16.0))
		p.polyline(pts2, Color(1, 0.92, 0.82, 0.18 - i * 0.02), 10.0)
	p.glow(bx, by - 120, 130, Color(1, 0.7, 0.4, 1.0), 0.15)

	# copy right
	p.heavy(566, 150, "虎口拉面", 72, Color("#ffe9c8"))
	p.tracked(568, 190, "TIGER NOODLE", 24, Color(AMBER.r, AMBER.g, AMBER.b, 0.95), 7.0)
	p.t(568, 240, "24H 热汤 · 现拉现煮", 20, Color(1, 0.82, 0.6, 0.9))
	p.rect(568, 258, 400, 2, Color(1, 0.6, 0.3, 0.4))
	p.t(568, 300, "第 7 区 · 河岸店", 18, Color(1, 0.85, 0.65, 0.9))
	p.t(568, 324, "SECTOR 7 · RIVERSIDE", 13, Color(0.9, 0.65, 0.45, 0.8))
	p.t(568, 360, "招牌辣汤 + 溏心蛋", 16, Color(1, 0.9, 0.75, 0.85))
	p.heavy(568, 410, "一碗 8₡", 34, Color(GOLD))
	p.t(568, 440, "加面 2₡ · 通宵营业", 14, Color(0.9, 0.7, 0.5, 0.85))
	p.t(568, 486, "雨天免费加汤 · 本店不接待未登记义体 · 现金/信用点", 12, Color(0.75, 0.55, 0.4, 0.7))
	p.stamp(740, 470, "OPEN 24H", 22, Color(1, 0.75, 0.45, 0.6), -0.05)
	p.torn_corner(CW - 8, 8, 60, Color(0.16, 0.07, 0.05, 1.0))


# ====================================================================== 06
static func _acid_rain(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#1a1405"), Color("#2a1e06"), 56)
	# hazard stripes top/bottom
	_hazard(p, 0, 0, CW, 40)
	_hazard(p, 0, CH - 40, CW, 40)
	p.glow(716, 250, 300, Color(1.0, 0.75, 0.15, 1.0), 0.26)
	p.grid(0, 0, CW, CH, 40.0, Color(1, 0.85, 0.3, 0.06))
	# cloud
	var cx := 716.0
	var cy := 286.0
	for i in 8:
		var a := float(i) / 7.0
		var r := 34.0 + sin(a * PI) * 30.0
		p.disc(cx - 112 + i * 32.0, cy - sin(a * PI) * 20.0, r, Color(0.14, 0.145, 0.17, 0.98))
	for i in 5:
		p.disc(cx - 104 + i * 52.0, cy + 12, 32, Color(0.14, 0.145, 0.17, 0.98))
	p.arc(cx - 30, cy - 6, 84, PI * 1.10, PI * 1.62, Color(1, 0.78, 0.34, 0.30), 3.0)
	p.arc(cx - 30, cy - 6, 62, PI * 1.15, PI * 1.55, Color(1, 0.86, 0.5, 0.18), 6.0)
	# rain
	for i in 40:
		var rx := cx - 130 + p.rng.randf() * 260.0
		var ry := cy + 34 + p.rng.randf() * 118.0
		p.line(Vector2(rx, ry), Vector2(rx - 5, ry + 22), Color(0.75, 0.95, 0.45, 0.42), 1.6)
	# warning triangle
	var tx := 780.0
	var ty := 120.0
	p.poly(PackedVector2Array([Vector2(tx, ty - 74), Vector2(tx + 84, ty + 66), Vector2(tx - 84, ty + 66)]),
		Color(1, 0.72, 0.1, 0.95))
	p.poly(PackedVector2Array([Vector2(tx, ty - 58), Vector2(tx + 70, ty + 56), Vector2(tx - 70, ty + 56)]),
		Color(0.08, 0.07, 0.06, 1.0))
	p.heavy(tx - 10, ty + 30, "!", 62, Color(1, 0.8, 0.2))
	# copy
	p.t(40, 88, "上城气象局 · 橙色预警", 20, Color(1, 0.88, 0.5, 0.95))
	p.heavy(36, 160, "酸雨警报", 78, Color("#ffd25e"))
	p.tracked(40, 196, "ACID RAIN AMBER ALERT", 22, Color(1, 0.72, 0.25, 0.95), 5.0)
	p.t(40, 240, "pH 3.1 · 能见度 400m · 腐蚀性强", 17, Color(1, 0.9, 0.7, 0.9))
	p.t(40, 266, "22:00 – 05:00 避免露天行走", 17, Color(1, 0.9, 0.7, 0.9))
	# big stat block
	p.rect(40, 300, 250, 96, Color(0.08, 0.07, 0.04, 0.85))
	p.rect(40, 300, 250, 3, Color(1, 0.72, 0.15, 0.9))
	p.t(56, 326, "pH 值", 14, Color(1, 0.85, 0.5, 0.8))
	p.heavy(56, 376, "3.1", 52, Color("#ffd25e"))
	p.t(200, 326, "雨量", 14, Color(1, 0.85, 0.5, 0.8))
	p.heavy(200, 376, "42mm", 30, Color("#ffb24a"))
	p.rect(310, 300, 2, 96, Color(1, 0.8, 0.3, 0.3))
	p.t(330, 326, "防护建议", 14, Color(1, 0.85, 0.5, 0.8))
	p.t(330, 350, "密封义体接口 / 避免淋雨", 15, Color(1, 0.9, 0.75, 0.9))
	p.t(330, 372, "SEAL CYBERWARE · STAY COVERED", 11, Color(0.95, 0.8, 0.55, 0.8))
	p.t(330, 394, "第 7 区 排水系统超载 78%", 12, Color(0.9, 0.75, 0.5, 0.8))
	p.t(40, CH - 54, "UC WEATHER GRID · 数据更新 每 90 秒 · 紧急情况拨打 112", 12, Color(0.9, 0.75, 0.45, 0.78))
	p.torn_corner(CW - 8, 8, 58, Color(0.13, 0.11, 0.05, 1.0))


static func _hazard(p: Pen, x: float, y: float, w: float, h: float) -> void:
	p.rect(x, y, w, h, Color("#f2c02a"))
	var step := 34.0
	var sx := x - h
	while sx < x + w:
		p.poly(PackedVector2Array([
			Vector2(sx, y + h), Vector2(sx + step * 0.5, y + h),
			Vector2(sx + h + step * 0.5, y), Vector2(sx + h, y),
		]), Color(0.06, 0.055, 0.05, 0.92))
		sx += step
	p.rect(x, y, w, 2, Color(0, 0, 0, 0.35))
	p.rect(x, y + h - 2, w, 2, Color(0, 0, 0, 0.35))


# ====================================================================== 07
static func _koval(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#0c1119"), Color("#161d28"), 56)
	p.grid(0, 0, CW, CH, 64.0, Color(0.6, 0.75, 0.95, 0.06))
	p.glow(760, 240, 300, Color(1.0, 0.7, 0.25, 1.0), 0.25)
	# geometric K mark
	var kx := 760.0
	var ky := 120.0
	p.poly(PackedVector2Array([
		Vector2(kx, ky), Vector2(kx + 54, ky), Vector2(kx + 54, ky + 250), Vector2(kx, ky + 250),
	]), Color("#e8eef7"))
	p.poly(PackedVector2Array([
		Vector2(kx + 58, ky + 110), Vector2(kx + 112, ky + 54), Vector2(kx + 180, ky + 54),
		Vector2(kx + 100, ky + 140), Vector2(kx + 58, ky + 140),
	]), Color("#ffb24a"))
	p.poly(PackedVector2Array([
		Vector2(kx + 58, ky + 140), Vector2(kx + 100, ky + 140), Vector2(kx + 186, ky + 250),
		Vector2(kx + 118, ky + 250),
	]), Color("#ffd25e"))
	p.ring(kx + 96, ky + 126, 118, Color(1, 0.75, 0.3, 0.18), 2.0)
	# tower silhouettes behind mark
	for i in 5:
		var tw := 26.0 + i * 8.0
		var th2 := 90.0 + i * 26.0
		p.rect(900 + i * 22, CH - 90 - th2, tw, th2 + 90, Color(0.08, 0.11, 0.16, 0.9))
		for j in range(0, int(th2) - 10, 12):
			p.rect(904 + i * 22, CH - 86 - th2 + j, tw - 8, 4, Color(1, 0.8, 0.45, 0.35))
	p.rect(0, CH - 90, CW, 90, Color(0.03, 0.045, 0.07, 0.95))
	p.rect(0, CH - 90, CW, 2, Color(1, 0.72, 0.25, 0.5))

	p.tracked(44, 76, "KOVAL DYNAMICS", 22, Color(0.65, 0.78, 0.92, 0.95), 5.0)
	p.t(44, 100, "科瓦尔动力 · 上城基础设施", 15, Color(0.45, 0.58, 0.72, 0.9))
	p.heavy(42, 210, "建造", 74, Color("#f2f6ff"))
	p.heavy(42, 284, "未来", 74, Color("#ffb24a"))
	p.tracked(46, 330, "BUILD THE FUTURE", 24, Color(0.75, 0.85, 0.95, 0.9), 8.0)
	p.t(46, 372, "142 座塔楼 · 4.2M 居住单元 · 0 次停机", 16, Color(0.55, 0.68, 0.82, 0.9))
	p.t(46, 394, "142 TOWERS · 4.2M UNITS · ZERO DOWNTIME", 11, Color(0.45, 0.55, 0.7, 0.75))
	p.rect(46, 414, 420, 2, Color(1, 0.75, 0.3, 0.35))
	p.t(46, 444, "天际线 · 能源 · 义体 · 安防", 18, Color("#e8eef7"))
	p.t(46, 468, "SKYLINE · POWER · CHROME · SECURITY", 11, Color(0.5, 0.62, 0.76, 0.8))
	p.t(44, CH - 22, "KOVAL DYNAMICS · 第 2 区 云环 1 号 · 2087", 12, Color(0.4, 0.5, 0.62, 0.8))
	p.torn_corner(CW - 8, 8, 54, Color(0.08, 0.1, 0.14, 1.0))


# ====================================================================== 08
static func _air_lane(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#071427"), Color("#0c2340"), 56)
	p.grid(0, 0, CW, CH, 48.0, Color(0.35, 0.7, 1.0, 0.08))
	# perspective lane diagram
	var vx := 470.0
	var vy := 120.0
	p.poly(PackedVector2Array([Vector2(120, CH), Vector2(330, vy), Vector2(620, vy), Vector2(830, CH)]),
		Color(0.06, 0.14, 0.26, 0.9))
	for i in 4:
		var t := float(i) / 3.0
		var lx := lerpf(180.0, 700.0, t)
		p.line(Vector2(lx, CH), Vector2(lerpf(370.0, 580.0, t), vy), Color(0.4, 0.8, 1.0, 0.35), 2.0)
	# lane labels
	p.t(160, 470, "L1", 20, Color(0.6, 0.9, 1.0, 0.8))
	p.t(300, 470, "L2", 20, Color(0.6, 0.9, 1.0, 0.8))
	p.t(470, 470, "L3", 20, Color(0.55, 0.85, 1.0, 0.55))
	p.t(650, 470, "L4", 20, Color(1, 0.35, 0.3, 0.9))
	# L4 closed X
	p.line(Vector2(640, 300), Vector2(800, 440), Color(1, 0.28, 0.24, 0.9), 10.0)
	p.line(Vector2(800, 300), Vector2(640, 440), Color(1, 0.28, 0.24, 0.9), 10.0)
	p.rect(600, 292, 240, 160, Color(0.6, 0.05, 0.05, 0.18))
	# cars as chevrons
	for i in 6:
		var cy := 200.0 + i * 46.0
		var cw := 26.0 + i * 10.0
		p.chevron(vx - cw * 0.5 + 0.0, cy, cw, cw * 0.55, Color(0.5, 0.9, 1.0, 0.55), true)
	# detour arrow
	p.line(Vector2(560, 250), Vector2(440, 330), Color(1, 0.8, 0.3, 0.9), 7.0)
	p.poly(PackedVector2Array([
		Vector2(440, 330), Vector2(500, 322), Vector2(478, 370),
	]), Color(1, 0.8, 0.3, 0.95))

	p.rect(0, 0, CW, 74, Color(0.02, 0.05, 0.1, 0.92))
	p.rect(0, 74, CW, 2, Color(0.4, 0.8, 1.0, 0.6))
	p.tracked(30, 34, "上城交通局 · AIR LANE CONTROL", 18, Color(0.65, 0.85, 1.0, 0.95), 3.0)
	p.t(994, 50, "04:00 – 06:00", 24, Color("#ffd25e"), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	p.heavy(30, 130, "车道 4 关闭", 44, Color("#f2f7ff"))
	p.tracked(32, 158, "LANE 4 CLOSED · 改道 LANE 2", 16, Color(0.6, 0.85, 1.0, 0.9), 3.0)

	# right copy panel
	p.rect(700, 90, 300, 170, Color(0.03, 0.08, 0.15, 0.88))
	p.rect(700, 90, 300, 3, Color(1, 0.35, 0.3, 0.85))
	p.t(716, 118, "管制原因 CAUSE", 12, Color(0.55, 0.75, 0.95, 0.8))
	p.t(716, 144, "第 44 号塔吊装作业", 16, Color(0.85, 0.92, 1.0, 0.95))
	p.t(716, 166, "TOWER 44 RIGGING", 11, Color(0.5, 0.68, 0.88, 0.8))
	p.t(716, 200, "建议改道  L2 / L3", 15, Color(1, 0.85, 0.5, 0.95))
	p.t(716, 222, "DETOUR VIA LANE 2 OR 3", 11, Color(0.5, 0.68, 0.88, 0.8))
	p.rect(716, 236, 268, 10, Color(1, 0.35, 0.3, 0.55))
	p.t(716, 252, "拥堵指数 7.4 / 10", 10, Color(0.6, 0.75, 0.9, 0.8))
	p.t(30, 490, "SKYLINK TRAFFIC AUTHORITY · 违规穿越管制区 罚款 2,000₡ · 实时路况 频道 7", 12,
		Color(0.5, 0.7, 0.9, 0.78))
	p.torn_corner(CW - 8, 8, 56, Color(0.04, 0.09, 0.16, 1.0))


# ====================================================================== 09
static func _lost_drone(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#d6c9ad"), Color("#b8a888"), 48)
	p.grid(0, 0, CW, CH, 52.0, Color(0.2, 0.16, 0.1, 0.10))
	p.speckle(0, 0, CW, CH, 420, Color(0.25, 0.2, 0.12, 0.16), 2.6)
	p.halftone(600, 40, 380, 220, 6.0, Color(0.2, 0.16, 0.1, 0.08), 1.6)
	# header
	p.rect(0, 0, CW, 58, Color("#1a1610"))
	p.heavy(28, 40, "寻机启事", 30, Color("#e8dcc0"))
	p.tracked(220, 38, "LOST DRONE · REWARD", 16, Color(0.9, 0.82, 0.65, 0.9), 3.0)
	p.t(996, 38, "S/N KX-88-114", 16, Color(0.85, 0.78, 0.6, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	# sketch frame
	p.rect(36, 80, 380, 300, Color(0.16, 0.13, 0.09, 0.9))
	p.rect(44, 88, 364, 284, Color("#c9bb9e"))
	p.grid(44, 88, 364, 284, 26.0, Color(0.25, 0.2, 0.12, 0.18))
	# drone sketch (top view)
	var dx := 226.0
	var dy := 230.0
	p.line(Vector2(dx - 120, dy - 80), Vector2(dx + 120, dy + 80), Color(0.12, 0.1, 0.06, 0.9), 5.0)
	p.line(Vector2(dx + 120, dy - 80), Vector2(dx - 120, dy + 80), Color(0.12, 0.1, 0.06, 0.9), 5.0)
	for px in [Vector2(dx - 120, dy - 80), Vector2(dx + 120, dy - 80), Vector2(dx - 120, dy + 80), Vector2(dx + 120, dy + 80)]:
		p.line(Vector2(px.x - 26, px.y - 10), Vector2(px.x + 26, px.y - 10), Color(0.12, 0.1, 0.06, 0.9), 4.0)
		p.ring(px.x, px.y - 2, 30, Color(0.12, 0.1, 0.06, 0.8), 2.0)
		p.line(Vector2(px.x - 30, px.y - 2), Vector2(px.x + 30, px.y - 2), Color(0.12, 0.1, 0.06, 0.5), 1.0)
	p.poly(PackedVector2Array([
		Vector2(dx - 46, dy - 24), Vector2(dx + 46, dy - 24), Vector2(dx + 56, dy + 8),
		Vector2(dx + 30, dy + 30), Vector2(dx - 30, dy + 30), Vector2(dx - 56, dy + 8),
	]), Color(0.85, 0.8, 0.7, 1.0))
	p.polyline(PackedVector2Array([
		Vector2(dx - 46, dy - 24), Vector2(dx + 46, dy - 24), Vector2(dx + 56, dy + 8),
		Vector2(dx + 30, dy + 30), Vector2(dx - 30, dy + 30), Vector2(dx - 56, dy + 8),
		Vector2(dx - 46, dy - 24),
	]), Color(0.12, 0.1, 0.06, 0.95), 2.5)
	p.disc(dx, dy + 2, 11, Color(0.12, 0.1, 0.06, 0.9))
	p.disc(dx, dy + 2, 5, Color(0.6, 0.15, 0.1, 0.9))
	p.t(150, 350, "机体编号 KX-88-114 · 红色指示灯", 11, Color(0.2, 0.16, 0.1, 0.8))
	p.t(150, 368, "BODY KX-88-114 · RED BEACON", 9, Color(0.25, 0.2, 0.12, 0.7))

	# right copy
	p.heavy(440, 128, "它叫「小八」", 40, Color("#1a1610"))
	p.t(440, 158, "ITS NAME IS HACHI · 配送无人机", 13, Color(0.3, 0.24, 0.15, 0.85))
	p.t(440, 196, "于 11 月 27 日 21:40 在第 7 区", 15, Color("#2a2318"))
	p.t(440, 218, "河岸街附近失联。最后信号来自", 15, Color("#2a2318"))
	p.t(440, 240, "一栋亮着蓝光的塔楼裙楼。", 15, Color("#2a2318"))
	p.t(440, 276, "若你见到它，请勿拆解 —— 它的", 14, Color("#3a3020"))
	p.t(440, 296, "电池组已老化，拆开可能起火。", 14, Color("#3a3020"))
	p.rect(440, 316, 440, 2, Color(0.25, 0.2, 0.12, 0.4))
	p.t(440, 348, "归还奖励 REWARD", 14, Color(0.3, 0.24, 0.15, 0.85))
	p.heavy(440, 394, "₡ 500", 46, Color("#7c2418"))
	p.t(440, 422, "或 等价义体配件 / OR CHROME PARTS", 12, Color(0.3, 0.24, 0.15, 0.8))
	p.barcode(720, 380, 170, 34, Color(0.18, 0.14, 0.08, 0.8), 1.4)
	# tear-off tabs
	for i in 9:
		var tx2 := 440.0 + i * 56.0
		p.rect(tx2, 440, 52, 62, Color(0.82, 0.76, 0.62, 0.95))
		p.line(Vector2(tx2, 440), Vector2(tx2, 502), Color(0.2, 0.15, 0.08, 0.5), 1.0)
		p.t(tx2 + 6, 458, "寻机", 10, Color(0.2, 0.15, 0.08, 0.85))
		p.t(tx2 + 6, 476, "0800-", 9, Color(0.25, 0.2, 0.1, 0.8))
		p.t(tx2 + 6, 490, "HACHI", 9, Color(0.25, 0.2, 0.1, 0.8))
	p.torn_corner(CW - 22, 6, 52, Color("#c2b394"))


# ====================================================================== 10
static func _sentinel_watch(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#0a0a0f"), Color("#160b0f"), 48)
	p.grid(0, 0, CW, CH, 48.0, Color(1, 0.2, 0.2, 0.06))
	p.glow(512, 240, 380, Color(0.9, 0.12, 0.14, 1.0), 0.35)
	# surveillance eye graphic, right
	var ex := 740.0
	var ey := 240.0
	p.ring(ex, ey, 170, Color(0.9, 0.15, 0.18, 0.20), 10.0)
	p.ring(ex, ey, 150, Color(0.9, 0.15, 0.18, 0.30), 2.0)
	p.poly(PackedVector2Array([
		Vector2(ex - 130, ey), Vector2(ex - 46, ey - 78), Vector2(ex + 46, ey - 78),
		Vector2(ex + 130, ey), Vector2(ex + 46, ey + 78), Vector2(ex - 46, ey + 78),
	]), Color("#15080b"))
	p.polyline(PackedVector2Array([
		Vector2(ex - 130, ey), Vector2(ex - 46, ey - 78), Vector2(ex + 46, ey - 78), Vector2(ex + 130, ey),
	]), Color(0.95, 0.2, 0.22, 0.95), 4.0)
	p.disc_aa(ex, ey, 62, Color(0.55, 0.05, 0.08, 1.0))
	p.ring(ex, ey, 62, Color(1, 0.3, 0.3, 0.95), 4.0)
	p.disc_aa(ex, ey, 40, Color(0.08, 0.02, 0.03, 1.0))
	p.disc_aa(ex - 12, ey - 12, 8, Color(1, 0.7, 0.7, 0.9))
	for i in 18:
		var a := TAU * float(i) / 18.0
		p.line(Vector2(ex + cos(a) * 132, ey + sin(a) * 96),
			Vector2(ex + cos(a) * 150, ey + sin(a) * 112), Color(0.9, 0.2, 0.2, 0.35), 2.0)
	# camera icon top
	p.rect(880, 60, 96, 46, Color(0.1, 0.08, 0.09, 1.0))
	p.rect(892, 70, 40, 26, Color(0.35, 0.1, 0.1, 1.0))
	p.poly(PackedVector2Array([Vector2(940, 70), Vector2(966, 60), Vector2(966, 106), Vector2(940, 96)]),
		Color(0.15, 0.1, 0.11, 1.0))
	p.ring(912, 83, 9, Color(0.9, 0.25, 0.25, 0.9), 2.0)

	# copy
	p.tracked(40, 68, "UPPER CITY SURVEILLANCE", 15, Color(1, 0.4, 0.4, 0.85), 4.0)
	p.heavy(36, 140, "整座城市", 58, Color("#f4e6e6"))
	p.heavy(36, 200, "都在看着你", 58, Color("#ff3b3b"))
	p.tracked(40, 236, "THE CITY IS WATCHING", 18, Color(0.9, 0.5, 0.5, 0.85), 5.0)
	p.t(40, 280, "上城安防 · 24/7 全域监控", 18, Color(0.9, 0.85, 0.85, 0.9))
	p.t(40, 304, "SENTINEL PATROL · NO BLIND SPOTS", 12, Color(0.7, 0.55, 0.55, 0.8))
	p.rect(40, 320, 400, 2, Color(0.9, 0.25, 0.25, 0.4))
	p.t(40, 352, "举报可疑机械生命体", 17, Color(1, 0.75, 0.75, 0.92))
	p.t(40, 374, "REPORT SUSPICIOUS SYNTHETICS", 11, Color(0.7, 0.55, 0.55, 0.8))
	p.heavy(40, 414, "0800-SENTINEL", 26, Color("#ffd25e"))
	p.t(40, 440, "举报有奖 · 最高 5,000₡", 14, Color(1, 0.7, 0.7, 0.85))
	p.t(40, 486, "违反宵禁、损坏摄像头、遮挡镜头 均属违法 · 本告示由 上城安防局 发布", 11,
		Color(0.65, 0.5, 0.5, 0.75))
	p.rect(0, CH - 18, CW, 18, Color(0.6, 0.06, 0.08, 0.85))
	p.tracked(20, CH - 5, "REC ●  LIVE  ·  CAM 07-114  ·  2087-11-30  23:41", 11, Color(1, 0.75, 0.75, 0.9), 1.2)
	p.torn_corner(CW - 8, 8, 54, Color(0.09, 0.05, 0.06, 1.0))


# ====================================================================== 11
static func _jackpot(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#1a0a33"), Color("#33103f"), 56)
	p.glow(512, 120, 420, Color(0.75, 0.3, 1.0, 1.0), 0.35)
	p.glow(760, 300, 260, Color(1.0, 0.7, 0.2, 1.0), 0.35)
	p.grid(0, 0, CW, CH, 40.0, Color(1, 0.6, 1.0, 0.06))
	# starburst
	for i in 18:
		var a := TAU * float(i) / 18.0
		p.poly(PackedVector2Array([
			Vector2(760, 240),
			Vector2(760 + cos(a - 0.05) * 420, 240 + sin(a - 0.05) * 420),
			Vector2(760 + cos(a + 0.05) * 420, 240 + sin(a + 0.05) * 420),
		]), Color(1, 0.75, 0.3, 0.035))
	# slot reels
	var ry := 150.0
	for i in 3:
		var rx := 620.0 + i * 118.0
		p.rect(rx, ry, 104, 190, Color("#0b0716"))
		p.rect(rx + 4, ry + 4, 96, 182, Color("#21103a"))
		p.rect(rx, ry + 84, 104, 22, Color(1, 0.85, 0.35, 0.16))
		p.heavy(rx + 30, ry + 138, "7", 92, Color(GOLD) if i < 2 else Color("#f2f2f2"))
		p.rect(rx - 3, ry - 3, 110, 3, Color(1, 0.8, 0.4, 0.6))
	# coin sparkle
	for i in 22:
		var sx := 560.0 + p.rng.randf() * 420.0
		var sy := 80.0 + p.rng.randf() * 330.0
		p.line(Vector2(sx - 5, sy), Vector2(sx + 5, sy), Color(1, 0.9, 0.55, 0.7), 1.4)
		p.line(Vector2(sx, sy - 5), Vector2(sx, sy + 5), Color(1, 0.9, 0.55, 0.7), 1.4)

	p.tracked(38, 62, "NEON JACKPOT · 霓虹彩票", 16, Color(1, 0.7, 1.0, 0.9), 3.0)
	p.heavy(34, 150, "¥ 头奖", 44, Color("#ffd25e"))
	p.heavy(34, 232, "88,000,000", 70, Color("#fff2c8"))
	p.t(36, 268, "₡ 88 MILLION · 单注 20₡", 17, Color(1, 0.85, 0.6, 0.9))
	p.t(36, 300, "今晚 23:00 开奖", 20, Color(1, 0.9, 0.95, 0.95))
	p.tracked(38, 324, "DRAWN TONIGHT 23:00", 12, Color(0.85, 0.7, 1.0, 0.85), 3.0)
	# ticket strip
	p.rect(36, 352, 330, 86, Color(0.08, 0.04, 0.14, 0.92))
	p.notch(36, 352, 330, 86, Color(1, 0.75, 0.3, 0.5))
	for i in 4:
		p.rect(52 + i * 78, 368, 60, 54, Color(1, 1, 1, 0.05))
		p.t(58 + i * 78, 404, "%d%d" % [i + 1, 7 - i], 30, Color(1, 0.85, 0.55, 0.9))
	p.t(40, 486, "未满 21 岁禁止购买 · 赌博有害 · 上城彩券管理局 许可 UC-LOT-2087", 12,
		Color(0.7, 0.6, 0.85, 0.8))
	p.stamp(430, 470, "PLAY NOW", 26, Color(1, 0.6, 0.9, 0.7), -0.08)
	p.torn_corner(CW - 8, 8, 56, Color(0.11, 0.06, 0.16, 1.0))


# ====================================================================== 12
static func _curfew(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#0a1220"), Color("#121b2c"), 48)
	p.grid(0, 0, CW, CH, 44.0, Color(0.5, 0.7, 1.0, 0.06))
	p.glow(790, 250, 300, Color(0.25, 0.55, 1.0, 1.0), 0.30)
	# clock
	var cx := 790.0
	var cy := 240.0
	p.disc_aa(cx, cy, 150, Color("#0a1424"))
	p.ring(cx, cy, 150, Color(0.45, 0.75, 1.0, 0.55), 4.0)
	p.ring(cx, cy, 132, Color(0.45, 0.75, 1.0, 0.18), 1.0)
	for i in 12:
		var a := TAU * float(i) / 12.0 - PI * 0.5
		var r0 := 132.0 if i % 3 == 0 else 124.0
		p.line(Vector2(cx + cos(a) * r0, cy + sin(a) * r0),
			Vector2(cx + cos(a) * 114, cy + sin(a) * 114),
			Color(0.7, 0.85, 1.0, 0.7), 3.0 if i % 3 == 0 else 1.5)
	# hands at 22:00
	var ha := -PI * 0.5 + TAU * fmod(22.0, 12.0) / 12.0
	var ma := -PI * 0.5
	p.line(Vector2(cx, cy), Vector2(cx + cos(ha) * 62, cy + sin(ha) * 62), Color("#e8f2ff"), 8.0)
	p.line(Vector2(cx, cy), Vector2(cx + cos(ma) * 96, cy + sin(ma) * 96), Color("#e8f2ff"), 5.0)
	p.disc(cx, cy, 9, Color(1, 0.35, 0.3))
	p.t(cx - 58, cy + 74, "22:00", 34, Color("#d8e8ff"))
	p.t(cx - 84, cy + 104, "CURFEW 宵禁", 16, Color(1, 0.55, 0.5, 0.9))
	# locked gate icon left
	p.rect(60, 300, 120, 100, Color(0.08, 0.12, 0.2, 1.0))
	p.notch(60, 300, 120, 100, Color(0.4, 0.7, 1.0, 0.6))
	p.arc(120, 300, 36, PI, TAU, Color(0.5, 0.8, 1.0, 0.8), 5.0)
	p.disc(120, 330, 7, Color(1, 0.4, 0.35, 0.9))

	p.tracked(38, 62, "SECTOR 7 · NIGHT LOCKDOWN", 15, Color(0.55, 0.8, 1.0, 0.85), 3.5)
	p.heavy(34, 140, "宵禁", 72, Color("#eaf3ff"))
	p.tracked(38, 174, "CURFEW · 22:00 – 05:00", 18, Color(1, 0.65, 0.55, 0.9), 3.0)
	p.t(38, 212, "第 7 区 夜间管制 · 禁止通行", 18, Color(0.8, 0.88, 1.0, 0.9))
	p.t(38, 236, "SECTOR 7 RESIDENTS ONLY", 11, Color(0.55, 0.7, 0.9, 0.8))
	p.rect(38, 256, 330, 2, Color(0.5, 0.75, 1.0, 0.35))
	p.t(38, 288, "违者拘留 72 小时", 16, Color(1, 0.72, 0.6, 0.9))
	p.t(38, 310, "DETAINEES HELD 72 HOURS", 11, Color(0.55, 0.7, 0.9, 0.8))
	p.t(38, 348, "通行许可 · 医疗/消防/安保", 13, Color(0.7, 0.82, 0.95, 0.85))
	p.t(38, 368, "PERMIT: MEDICAL · FIRE · SECURITY", 10, Color(0.5, 0.65, 0.85, 0.75))
	p.barcode(38, 400, 300, 34, Color(0.75, 0.85, 1.0, 0.6), 1.6)
	p.t(38, 458, "UC CIVIC AUTHORITY · 上城市政厅 · 2087-11", 12, Color(0.5, 0.65, 0.85, 0.7))
	p.rect(0, CH - 30, CW, 30, Color(0.55, 0.75, 1.0, 0.10))
	p.tracked(22, CH - 9, "夜间请留在室内 · STAY INDOORS · 紧急电话 112", 13, Color(0.75, 0.88, 1.0, 0.85), 1.6)
	p.torn_corner(CW - 8, 8, 50, Color(0.06, 0.1, 0.16, 1.0))


# ====================================================================== 13
static func _chrome_exchange(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#131a12"), Color("#1e2418"), 48)
	p.grid(0, 0, CW, CH, 40.0, Color(0.7, 0.9, 0.6, 0.06))
	p.glow(760, 260, 280, Color(0.6, 0.9, 0.4, 1.0), 0.22)
	# mechanical arm graphic
	var ax := 700.0
	var ay := 90.0
	p.rect(ax, ay, 62, 250, Color("#2a3126"))
	p.rect(ax, ay, 62, 250, Color(1, 1, 1, 0.03))
	p.rect(ax + 8, ay + 16, 46, 218, Color("#3b4536"))
	for i in 5:
		p.rect(ax + 14, ay + 30 + i * 42, 34, 10, Color(0.75, 0.95, 0.65, 0.35))
	# shoulder joint
	p.disc_aa(ax + 31, ay + 8, 46, Color("#1a2018"))
	p.ring(ax + 31, ay + 8, 46, Color(0.55, 0.8, 0.45, 0.6), 3.0)
	p.ring(ax + 31, ay + 8, 30, Color(0.55, 0.8, 0.45, 0.35), 2.0)
	# forearm
	p.rect(ax + 4, ay + 250, 54, 130, Color("#39422f"))
	p.rect(ax + 4, ay + 250, 54, 130, Color(0, 0, 0, 0.2))
	# hand / fingers
	for i in 4:
		p.rect(ax + 8 + i * 12, ay + 376, 9, 52 - i * 6, Color("#4a5540"))
	p.rect(ax + 4, ay + 366, 56, 16, Color("#5a6650"))
	# joint sparks
	for i in 12:
		var sx := ax + 10 + p.rng.randf() * 60.0
		var sy := ay + 250 + p.rng.randf() * 30.0
		p.line(Vector2(sx, sy), Vector2(sx + p.rng.randf_range(-8, 8), sy + p.rng.randf_range(-8, 8)),
			Color(0.8, 1.0, 0.5, 0.7), 1.4)
	# price tags
	p.rect(560, 420, 180, 56, Color(0.08, 0.12, 0.07, 0.92))
	p.notch(560, 420, 180, 56, Color(0.6, 0.9, 0.4, 0.5))
	p.t(572, 442, "整臂 ARM", 11, Color(0.6, 0.85, 0.5, 0.8))
	p.heavy(572, 466, "₡ 4,000", 22, Color(GOLD))

	p.tracked(38, 60, "CHROME EXCHANGE · 义体回收", 15, Color(0.65, 0.9, 0.5, 0.85), 3.0)
	p.heavy(34, 140, "旧肢", 64, Color("#eaf7e0"))
	p.heavy(34, 204, "换新机", 64, Color("#9fe36b"))
	p.tracked(38, 240, "TRADE IN YOUR CHROME", 18, Color(0.6, 0.85, 0.45, 0.9), 5.0)
	p.t(38, 286, "任何品牌 · 任何年份 · 现场估价", 16, Color(0.85, 0.95, 0.8, 0.9))
	p.t(38, 310, "ANY BRAND · ANY YEAR · INSTANT QUOTE", 11, Color(0.55, 0.7, 0.5, 0.8))
	p.rect(38, 330, 380, 2, Color(0.6, 0.9, 0.45, 0.35))
	p.t(38, 362, "最高抵扣 4,000₡", 22, Color("#ffd25e"))
	p.t(38, 386, "UP TO 4,000₡ OFF · 以旧换新", 11, Color(0.55, 0.72, 0.5, 0.8))
	p.t(38, 424, "回收 · 翻新 · 改装 · 保修 90 天", 15, Color(0.85, 0.95, 0.8, 0.9))
	p.t(38, 448, "RECYCLE · REFURB · MOD · 90-DAY WARRANTY", 10, Color(0.5, 0.65, 0.45, 0.75))
	p.t(38, 486, "第 7 区 河岸街 44 号 B1 · 义体登记号 UC-CHR-4412 · 仅限合法来源", 12,
		Color(0.55, 0.7, 0.5, 0.75))
	p.stamp(400, 470, "CASH 4 CHROME", 20, Color(0.7, 0.95, 0.5, 0.6), 0.1)
	p.torn_corner(CW - 8, 8, 52, Color(0.08, 0.11, 0.07, 1.0))


# ====================================================================== 14
static func _pulse_club(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#0b0410"), Color("#1b0722"), 56)
	p.glow(724, 280, 380, Color(0.9, 0.2, 0.55, 1.0), 0.38)
	p.glow(724, 280, 170, Color(0.4, 0.3, 1.0, 1.0), 0.32)
	p.grid(0, 0, CW, CH, 32.0, Color(1, 0.4, 0.8, 0.05))
	# equalizer bars across the bottom
	for i in 21:
		var h := 34.0 + absf(sin(float(i) * 0.9 + 0.6)) * 118.0 + p.rng.randf() * 26.0
		var col := MAGENTA.lerp(CYAN, float(i) / 21.0)
		col.a = 0.50
		p.rect(392 + i * 29, CH - 90 - h, 19, h, col)
		p.rect(392 + i * 29, CH - 90 - h, 19, 3, Color(1, 1, 1, 0.45))
	p.rect(0, CH - 90, CW, 90, Color(0.03, 0.02, 0.05, 0.92))
	# ring / speaker
	p.ring(724, 232, 190, Color(1, 0.35, 0.7, 0.16), 2.0)
	p.ring(724, 232, 148, Color(1, 0.35, 0.7, 0.24), 2.0)
	p.ring(724, 232, 108, Color(0.4, 0.85, 1.0, 0.26), 2.0)
	# neon frame
	p.notch(18, 18, CW - 36, CH - 36, Color(1, 0.35, 0.7, 0.45))

	p.tracked(60, 78, "PULSE · 脉冲俱乐部", 18, Color(1, 0.5, 0.85, 0.9), 4.0)
	p.heavy(56, 196, "脉冲", 84, Color("#ffe9f6"))
	p.tracked(60, 236, "PULSE", 34, Color(MAGENTA.r, MAGENTA.g, MAGENTA.b, 0.95), 16.0)
	p.t(58, 288, "雨夜不打烊 · OPEN TILL DAWN", 17, Color(0.9, 0.75, 0.95, 0.9))
	p.t(58, 314, "今晚 DJ VANTA · 02:00 主舞台", 16, Color(0.75, 0.9, 1.0, 0.9))
	p.heavy(58, 372, "入场 30₡", 30, Color(GOLD))
	p.t(58, 400, "第 7 区 河岸 B2 · 会员免排队", 13, Color(0.8, 0.7, 0.9, 0.8))
	p.t(58, 486, "18+ · 禁止携带武器 · 上城娱乐牌照 UC-CLB-2077", 11, Color(0.7, 0.6, 0.85, 0.7))
	p.stamp(806, 330, "LIVE", 44, Color(0.4, 0.95, 1.0, 0.55), -0.06)
	p.torn_corner(CW - 8, 8, 54, Color(0.09, 0.04, 0.12, 1.0))


# ====================================================================== 15
static func _skylink(p: Pen) -> void:
	p.grad_v(0, 0, CW, CH, Color("#e7e2d6"), Color("#cdc7b8"), 40)
	p.grid(0, 0, CW, CH, 36.0, Color(0.15, 0.2, 0.3, 0.07))
	p.speckle(0, 0, CW, CH, 260, Color(0.2, 0.25, 0.3, 0.10), 2.0)
	# top band
	p.rect(0, 0, CW, 76, Color("#0f2e4a"))
	p.tracked(30, 32, "SKYLINK · 天轨", 20, Color("#e8f2ff"), 4.0)
	p.t(994, 32, "LINE 7 · 07 号线", 18, Color("#9fd8ff"), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	p.t(994, 58, "每 90 秒一班 · EVERY 90 SECONDS", 12, Color(0.7, 0.85, 1.0, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	# route map
	var ry := 300.0
	p.line(Vector2(60, ry), Vector2(960, ry), Color("#0f2e4a"), 10.0)
	p.line(Vector2(60, ry), Vector2(960, ry), Color("#7fd8ff"), 4.0)
	var names := ["云环", "极光", "河岸", "旧港", "市厅", "星港"]
	for i in 6:
		var sx := 80.0 + i * 166.0
		p.disc(sx, ry, 15, Color("#f4f1e8"))
		p.ring(sx, ry, 15, Color("#0f2e4a"), 4.0)
		p.disc(sx, ry, 7, Color("#7fd8ff") if i < 4 else Color("#e0243a"))
		p.t(sx - 26, ry + 44, names[i], 16, Color("#16324a"))
		p.t(sx - 40, ry + 62, "S%d" % (i + 1), 9, Color(0.2, 0.3, 0.4, 0.7))
	# you-are-here
	p.ring(80, ry, 24, Color(0.9, 0.15, 0.2, 0.55), 2.0)
	p.t(56, ry - 34, "当前位置", 11, Color(0.6, 0.1, 0.1, 0.9))
	# info panel
	p.rect(60, 110, 900, 120, Color(0.12, 0.24, 0.36, 0.08))
	p.notch(60, 110, 900, 120, Color(0.1, 0.2, 0.3, 0.25))
	p.heavy(78, 158, "天轨 7 号线", 40, Color("#12324a"))
	p.tracked(78, 186, "SKYLINK LINE 7 · 云环 ⇄ 星港", 14, Color(0.15, 0.25, 0.35, 0.9), 2.0)
	p.t(78, 214, "首班 05:30 · 末班 03:30 · 全程 24 分钟", 14, Color(0.2, 0.3, 0.4, 0.9))
	p.rect(700, 124, 240, 92, Color("#0f2e4a"))
	p.t(716, 150, "下一班 NEXT", 12, Color(0.6, 0.85, 1.0, 0.9))
	p.heavy(716, 186, "01:12", 40, Color("#9ff0ff"))
	p.t(716, 206, "月台 PLATFORM 2", 10, Color(0.6, 0.8, 1.0, 0.9))
	# footer
	p.rect(0, CH - 44, CW, 44, Color("#16324a"))
	p.t(24, CH - 16, "上城轨道局 · 请勿靠近站台边缘 · 雨天地滑", 12, Color(0.75, 0.88, 1.0, 0.95))
	p.t(996, CH - 16, "SKYLINK · UC TRANSIT · 2087", 11, Color(0.55, 0.7, 0.9, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	p.barcode(620, 236, 160, 26, Color(0.12, 0.22, 0.32, 0.8), 1.3)
	p.torn_corner(CW - 8, 8, 48, Color("#d8d2c2"))
