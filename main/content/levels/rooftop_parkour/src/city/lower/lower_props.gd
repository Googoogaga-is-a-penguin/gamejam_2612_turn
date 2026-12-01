extends RefCounted
## Lower-city street furniture / rooftop clutter.
##
## All helpers take a LowerGeom builder and author in metres.  Nothing here is a
## texture: railings are tubes, AC units have fan discs and drip pipes, rooftop
## tanks have legs and ladders, signs have a physical frame plus neon tubes.

const Geom = preload("lower_geom.gd")


static func rail(g, a: Vector3, b: Vector3, height: float = 1.05,
		post_step: float = 1.6, bars: int = 3) -> void:
	# a and b are the bottom endpoints of the railing run
	var d := b - a
	var l := d.length()
	if l < 0.1:
		return
	var dir := d / l
	var posts := maxi(2, int(ceil(l / post_step)) + 1)
	for i in posts:
		var p := a + dir * (l * float(i) / float(posts - 1))
		g.boxb(p, Vector3(0.075, height, 0.075))
	for k in bars:
		var y := height * (float(k + 1) / float(bars + 1))
		g.tube(a + Vector3(0, y, 0), b + Vector3(0, y, 0), 0.035, 6)
	g.tube(a + Vector3(0, height, 0), b + Vector3(0, height, 0), 0.045, 6)


static func rail_box(g, center: Vector3, size: Vector2, height: float = 1.05) -> void:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var c := Vector3(center.x, center.y, center.z)
	rail(g, c + Vector3(-hx, 0, -hz), c + Vector3(hx, 0, -hz), height)
	rail(g, c + Vector3(hx, 0, -hz), c + Vector3(hx, 0, hz), height)
	rail(g, c + Vector3(hx, 0, hz), c + Vector3(-hx, 0, hz), height)
	rail(g, c + Vector3(-hx, 0, hz), c + Vector3(-hx, 0, -hz), height)


static func ladder(g, base: Vector3, height: float, face_n: Vector3, width: float = 0.55) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x).normalized()
	var a := base + face_n * 0.16 - t * (width * 0.5)
	var b := base + face_n * 0.16 + t * (width * 0.5)
	g.tube(a, a + Vector3(0, height, 0), 0.045, 6)
	g.tube(b, b + Vector3(0, height, 0), 0.045, 6)
	var rungs := maxi(2, int(height / 0.34))
	for i in rungs:
		var y := height * float(i + 1) / float(rungs + 1)
		g.tube(a + Vector3(0, y, 0), b + Vector3(0, y, 0), 0.028, 5)
	# stand-off brackets
	for i in 2:
		var y := height * (0.2 + 0.6 * float(i))
		g.tube(a + Vector3(0, y, 0), a + Vector3(0, y, 0) - face_n * 0.16, 0.03, 5)
		g.tube(b + Vector3(0, y, 0), b + Vector3(0, y, 0) - face_n * 0.16, 0.03, 5)


static func stairs(g, a: Vector3, b: Vector3, width: float = 1.1, steps: int = 10) -> void:
	var d := b - a
	var t := Vector3(-d.z, 0, d.x).normalized() if Vector3(d.x, 0, d.z).length() > 0.01 else Vector3.RIGHT
	for i in steps:
		var f0 := float(i) / float(steps)
		var f1 := float(i + 1) / float(steps)
		var p0 := a + d * f0
		var p1 := a + d * f1
		g.box(p0 + Vector3(0, 0.07, 0) + t * 0.0, Vector3(absf(d.x), 0.14, absf(d.z)) + Vector3(0.02, 0, 0.02))
		# side stringers every step keeps the flight readable from below
		g.box((p0 + p1) * 0.5 + Vector3(0, 0.45, 0) - t * (width * 0.5),
			Vector3(maxf(absf(d.x), 0.1), 0.1, maxf(absf(d.z), 0.1)) + Vector3(0, 0.8, 0))
		g.box((p0 + p1) * 0.5 + Vector3(0, 0.45, 0) + t * (width * 0.5),
			Vector3(maxf(absf(d.x), 0.1), 0.1, maxf(absf(d.z), 0.1)) + Vector3(0, 0.8, 0))


## Diagonal steel flight used by the shantytown fire escapes.
static func flight(g, a: Vector3, b: Vector3, width: float = 1.15) -> void:
	var d := b - a
	var l := Vector3(d.x, 0, d.z).length()
	if l < 0.1:
		return
	var dir := Vector3(d.x, 0, d.z) / l
	var t := Vector3(-dir.z, 0, dir.x)
	var steps := maxi(3, int(l / 0.36))
	for i in steps:
		var f := float(i) / float(steps)
		var p := a + d * f
		var tread := t * width * 0.5
		g.quad_n(p - tread + Vector3(0, 0.02, 0), p + tread + Vector3(0, 0.02, 0),
			p + tread + Vector3(0, 0.06, 0) + dir * (l / float(steps)),
			p - tread + Vector3(0, 0.06, 0) + dir * (l / float(steps)), Vector3.UP)
	# stringers
	var side := t * width * 0.5
	g.tube(a + side + Vector3(0, -0.06, 0), b + side + Vector3(0, -0.06, 0), 0.055, 5)
	g.tube(a - side + Vector3(0, -0.06, 0), b - side + Vector3(0, -0.06, 0), 0.055, 5)
	g.tube(a + side + Vector3(0, 1.0, 0), b + side + Vector3(0, 1.0, 0), 0.035, 5)
	g.tube(a - side + Vector3(0, 1.0, 0), b - side + Vector3(0, 1.0, 0), 0.035, 5)


static func ac_unit(g, pos: Vector3, face_n: Vector3, big: bool = false,
		glass_col: Color = Color(0.5, 0.6, 0.65)) -> void:
	var w := 0.95 if not big else 1.35
	var h := 0.72 if not big else 1.0
	var d := 0.42 if not big else 0.55
	var c := pos + face_n * (d * 0.5 + 0.02) + Vector3(0, h * 0.5, 0)
	g.use("metal", Color(0.42, 0.44, 0.46))
	g.boxb(c - Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	# fan grille on the outward face
	var fan_n := face_n
	var fan_c := c + fan_n * (d * 0.5 + 0.012)
	g.use("billboard_frame", Color(0.16, 0.17, 0.19))
	g.disc(fan_c, fan_n, h * 0.36, 10)
	g.use("metal", Color(0.55, 0.57, 0.58))
	g.disc(fan_c + fan_n * 0.005, fan_n, h * 0.12, 6)
	# bracket + drip pipe + cable
	g.use("metal", Color(0.3, 0.31, 0.33))
	g.boxb(pos + face_n * 0.12 - Vector3(0, 0.12, 0), Vector3(w * 0.9, 0.12, 0.36))
	g.tube(c + face_n * (d * 0.5) - Vector3(w * 0.3, h * 0.35, 0),
		c + face_n * (d * 0.5) - Vector3(w * 0.3, h * 0.35 + 1.5, 0), 0.025, 5)
	g.use("neon", Color(0.55, 0.95, 0.9))
	g.box(fan_c + fan_n * 0.015 - Vector3(w * 0.34, -h * 0.32, 0), Vector3(0.06, 0.06, 0.03))
	# a faintly lit window pane behind the unit, common in lower-city blocks
	g.use("facade_glass", glass_col)
	g.quad_n(pos + Vector3(-w, 0.15, 0), pos + Vector3(w, 0.15, 0),
		pos + Vector3(w, 2.0, 0), pos + Vector3(-w, 2.0, 0), face_n)


static func water_tank(g, base: Vector3, radius: float = 2.2, height: float = 4.0) -> void:
	g.use("metal", Color(0.34, 0.35, 0.33))
	g.cyl(base + Vector3(0, 1.1, 0), radius, height, 16, true, false)
	g.use("metal", Color(0.4, 0.41, 0.4))
	g.cyl(base + Vector3(0, 1.1, 0), radius * 1.03, 0.18, 16, false, false)
	g.cyl(base + Vector3(0, 1.1 + height - 0.18, 0), radius * 1.03, 0.18, 16, true, false)
	# cone lid
	g.use("roof", Color(0.28, 0.28, 0.27))
	g.cyl(base + Vector3(0, 1.1 + height, 0), radius * 0.75, 0.45, 16, true, false)
	# legs + cross bracing
	g.use("metal", Color(0.26, 0.27, 0.28))
	var legs := 4
	for i in legs:
		var a := TAU * float(i) / float(legs) + PI * 0.25
		var p := base + Vector3(cos(a), 0, sin(a)) * radius * 0.72
		g.boxb(p, Vector3(0.16, 1.1, 0.16))
	for i in legs:
		var a0 := TAU * float(i) / float(legs) + PI * 0.25
		var a1 := TAU * float(i + 1) / float(legs) + PI * 0.25
		var p0 := base + Vector3(cos(a0), 0.55, sin(a0)) * radius * 0.72
		var p1 := base + Vector3(cos(a1), 0.55, sin(a1)) * radius * 0.72
		g.tube(p0, p1, 0.05, 5)
	g.use("neon", Color(1.0, 0.35, 0.12))
	g.box(base + Vector3(0, 1.05, radius * 0.72), Vector3(0.18, 0.12, 0.18))
	g.use("metal", Color(0.42, 0.43, 0.4))
	ladder(g, base + Vector3(0, 0, radius * 0.86), 1.1 + height, Vector3(0, 0, 1), 0.5)


static func solar_panel(g, pos: Vector3, yaw: float, w: float = 2.3, l: float = 4.2,
		tilt: float = 0.28) -> void:
	var dir := Vector3(cos(yaw), 0, sin(yaw))
	var side := Vector3(-dir.z, 0, dir.x)
	var up := Vector3(0, 1, 0)
	var lift := dir * (l * 0.5)
	var rise := up * (sin(tilt) * l)
	var a := pos - side * (w * 0.5) - lift
	var b := pos + side * (w * 0.5) - lift
	var c := pos + side * (w * 0.5) + lift + rise
	var d := pos - side * (w * 0.5) + lift + rise
	var n := (up * cos(tilt) - dir * sin(tilt)).normalized()
	g.use("billboard_frame", Color(0.18, 0.2, 0.23))
	g.quad_n(a, b, c, d, n)
	g.quad_n(a, b, c, d, -n)
	# frame lip and legs
	g.use("metal", Color(0.38, 0.4, 0.42))
	var off := n * 0.06
	g.tube(a + off, b + off, 0.045, 5)
	g.tube(b + off, c + off, 0.045, 5)
	g.tube(c + off, d + off, 0.045, 5)
	g.tube(d + off, a + off, 0.045, 5)
	g.tube(a - off, c - off, 0.04, 5)
	g.boxb(pos - lift + Vector3(0, 0, 0), Vector3(0.11, maxf(0.4, sin(tilt) * l), 0.11))
	g.boxb(pos + lift * 0.85 + rise * 0.5, Vector3(0.11, maxf(0.25, sin(tilt) * l * 0.4), 0.11))
	# cable tray
	g.use("metal", Color(0.25, 0.26, 0.27))
	g.tube(pos + side * (w * 0.5) - lift, pos + side * (w * 0.5) + lift + rise, 0.035, 4)


static func solar_heater(g, pos: Vector3, yaw: float, w: float = 1.1, l: float = 2.2) -> void:
	solar_panel(g, pos, yaw, w, l, 0.5)
	var dir := Vector3(cos(yaw), 0, sin(yaw))
	var rise := Vector3(0, sin(0.5) * l, 0) + dir * (l * 0.5)
	g.use("metal", Color(0.45, 0.46, 0.44))
	g.cyl(pos + rise + Vector3(0, 0.25, 0), 0.26, w * 1.1, 10, true, true)


static func sat_dish(g, pos: Vector3, face_n: Vector3, radius: float = 0.9) -> void:
	var c := pos + face_n * (radius * 0.55) + Vector3(0, radius * 0.55, 0)
	g.use("metal", Color(0.5, 0.51, 0.5))
	g.disc(c, face_n, radius, 12)
	g.disc(c - face_n * 0.04, face_n, radius * 0.94, 12)
	g.use("metal", Color(0.3, 0.31, 0.33))
	g.tube(pos, c, 0.07, 6)
	g.tube(c, c + face_n * (radius * 0.55) + Vector3(0, radius * 0.35, 0), 0.04, 5)
	g.boxb(c + face_n * (radius * 0.55) + Vector3(0, radius * 0.35, 0), Vector3(0.16, 0.22, 0.16))


static func crate(g, base: Vector3, s: float = 0.8, col: Color = Color(0.36, 0.3, 0.22)) -> void:
	g.use("facade_b", col)
	g.boxb(base, Vector3(s, s * 0.82, s))
	g.use("metal", Color(0.3, 0.3, 0.28))
	g.boxb(base + Vector3(0, s * 0.3, 0), Vector3(s * 1.02, 0.05, s * 1.02))


static func barrel(g, base: Vector3, col: Color = Color(0.3, 0.34, 0.3)) -> void:
	g.use("metal", col)
	g.cyl(base, 0.3, 0.9, 10, true, true)
	g.use("metal", Color(0.22, 0.23, 0.22))
	g.cyl(base + Vector3(0, 0.28, 0), 0.31, 0.06, 10, false, false)
	g.cyl(base + Vector3(0, 0.62, 0), 0.31, 0.06, 10, false, false)


static func vent(g, base: Vector3, h: float = 1.0, r: float = 0.22) -> void:
	g.use("metal", Color(0.36, 0.38, 0.4))
	g.cyl(base, r, h, 8, true, false)
	g.use("billboard_frame", Color(0.18, 0.19, 0.2))
	g.cyl(base + Vector3(0, h, 0), r * 1.35, 0.12, 8, true, false)
	g.cyl(base + Vector3(0, h + 0.12, 0), r * 1.1, 0.08, 8, true, false)


static func clothesline(g, a: Vector3, b: Vector3, y: float) -> void:
	g.use("metal", Color(0.42, 0.42, 0.4))
	g.tube(a + Vector3(0, y, 0), a + Vector3(0, y + 0.45, 0), 0.03, 4)
	g.tube(b + Vector3(0, y, 0), b + Vector3(0, y + 0.45, 0), 0.03, 4)
	g.tube(a + Vector3(0, y + 0.38, 0), b + Vector3(0, y + 0.38, 0), 0.012, 3)
	# laundry: 3 limp cloth slabs with distinct washed-out colours
	var dir := (b - a)
	var l := dir.length()
	if l < 0.5:
		return
	dir /= l
	var side := Vector3(-dir.z, 0, dir.x)
	var cols := [Color(0.62, 0.28, 0.3), Color(0.34, 0.5, 0.55), Color(0.72, 0.66, 0.5)]
	for i in 3:
		var p := a + dir * (l * (0.25 + 0.25 * float(i))) + Vector3(0, y + 0.34, 0)
		g.use("facade_b", cols[i])
		g.box(p, Vector3(0.52, 0.62 + 0.18 * float(i % 2), 0.035))


static func awning(g, anchor: Vector3, face_n: Vector3, width: float, depth: float,
		drop: float, col: Color) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var a := anchor - t * (width * 0.5)
	var b := anchor + t * (width * 0.5)
	var c := b + face_n * depth + Vector3(0, -drop, 0)
	var d := a + face_n * depth + Vector3(0, -drop, 0)
	g.use("facade_b", col)
	g.quad_n(a, b, c, d, (face_n + Vector3(0, 0.5, 0)).normalized())
	g.quad_n(a, b, c, d, -(face_n + Vector3(0, 0.5, 0)).normalized())
	g.use("metal", Color(0.3, 0.31, 0.32))
	g.tube(a, d, 0.035, 4)
	g.tube(b, c, 0.035, 4)
	g.tube(a, b, 0.05, 5)
	g.tube(d, c, 0.05, 5)


static func neon_blade(g, wall: Vector3, face_n: Vector3, y: float, h: float,
		depth: float, col: Color, seed: int = 0) -> void:
	# a vertical blade sign sticking out perpendicular to the facade
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * (depth * 0.5 + 0.15) + Vector3(0, y + h * 0.5, 0)
	g.use("billboard_frame", Color(0.12, 0.13, 0.15))
	g.box(c, Vector3(depth, h, 0.16))
	g.use("neon", col)
	for i in 5:
		var yy := y + h * (0.12 + 0.17 * float(i))
		g.box(Vector3(c.x, yy, c.z) + face_n * (depth * 0.5 + 0.09),
			Vector3(depth * 0.62, 0.07, 0.035))
	g.box(Vector3(c.x, y + h, c.z), Vector3(0.06, 0.06, 0.06))
	# mounting arms
	g.use("metal", Color(0.28, 0.3, 0.32))
	g.tube(wall + Vector3(0, y + 0.18, 0) + face_n * 0.0,
		wall + Vector3(0, y + 0.18, 0) + face_n * (depth + 0.18) + t * 0.0, 0.04, 4)
	g.tube(wall + Vector3(0, y + h - 0.18, 0),
		wall + Vector3(0, y + h - 0.18, 0) + face_n * (depth + 0.18), 0.04, 4)


static func billboard(g, wall: Vector3, face_n: Vector3, y: float, w: float, h: float,
		col: Color, glow: Color) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * 0.16 + Vector3(0, y + h * 0.5, 0)
	g.use("billboard_frame", Color(0.13, 0.14, 0.16))
	g.box(c, Vector3(w, h, 0.22))
	# inset dark panel
	g.use("billboard_frame", Color(0.06, 0.07, 0.08))
	g.quad_n(c - t * (w * 0.42) - Vector3(0, h * 0.38, 0) + face_n * 0.115,
		c + t * (w * 0.42) - Vector3(0, h * 0.38, 0) + face_n * 0.115,
		c + t * (w * 0.42) + Vector3(0, h * 0.38, 0) + face_n * 0.115,
		c - t * (w * 0.42) + Vector3(0, h * 0.38, 0) + face_n * 0.115, face_n)
	# rough ad blocks / kanji-ish glyph bars
	g.use("neon", glow)
	for i in 3:
		var yy := c + Vector3(0, -h * 0.24 + h * 0.22 * float(i), 0)
		g.box(yy + face_n * 0.14, Vector3(w * (0.62 - 0.12 * float(i)), h * 0.07, 0.03))
	g.use("neon", col)
	g.box(c + face_n * 0.14 + Vector3(0, h * 0.32, 0), Vector3(w * 0.78, h * 0.035, 0.03))
	g.use("metal", Color(0.24, 0.26, 0.28))
	for sx in [-1.0, 1.0]:
		g.tube(wall + Vector3(0, y + 0.3, 0) + t * (sx * w * 0.34),
			c + Vector3(0, -h * 0.24, 0) + t * (sx * w * 0.34) + face_n * 0.1, 0.05, 5)


static func parked_car(g, base: Vector3, yaw: float, body: Color, seed: int = 0,
		glass_col: Color = Color(0.3, 0.42, 0.48)) -> void:
	var dir := Vector3(cos(yaw), 0, sin(yaw))
	var side := Vector3(-dir.z, 0, dir.x)
	var l := 4.2
	var w := 1.85
	var c := base + Vector3(0, 0.62, 0)
	# chassis: a chamfered pod, then a glass canopy, then four lift fans
	g.use("metal", body)
	g.bevel_box(c, Vector3(w, 1.0, l), 0.22)
	g.use("facade_glass", glass_col)
	g.bevel_box(c + Vector3(0, 0.48, -0.15), Vector3(w * 0.82, 0.62, l * 0.48), 0.16)
	g.use("metal", body.darkened(0.22))
	g.boxb(base + Vector3(0, 0.02, 0), Vector3(w * 0.9, 0.16, l * 0.86))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p: Vector3 = base + side * (sx * w * 0.42) + dir * (sz * l * 0.32)
			g.use("metal", Color(0.18, 0.19, 0.21))
			g.cyl(p, 0.34, 0.28, 8, true, true)
			g.use("neon", Color(1.0, 0.42, 0.1))
			g.cyl(p + Vector3(0, 0.02, 0), 0.24, 0.06, 8, true, false)
	g.use("neon", Color(0.95, 0.95, 0.82))
	g.box(c + dir * (l * 0.5) + Vector3(0, -0.08, 0), Vector3(w * 0.55, 0.09, 0.09))
	g.use("neon", Color(0.9, 0.08, 0.05))
	g.box(c - dir * (l * 0.5) + Vector3(0, -0.08, 0), Vector3(w * 0.62, 0.1, 0.08))
	g.use("metal", Color(0.24, 0.25, 0.27))
	g.boxb(base + Vector3(0, 0.0, 0), Vector3(w * 0.7, 0.12, l * 0.94))


static func guard_grille(g, center: Vector3, face_n: Vector3, w: float, h: float) -> void:
	# window security cage: perimeter + 5 bars each way
	var t := Vector3(-face_n.z, 0, face_n.x)
	g.use("metal", Color(0.22, 0.23, 0.24))
	for i in 6:
		var f := float(i) / 5.0
		var p := center + t * ((f - 0.5) * w) + face_n * 0.08
		g.boxb(p - Vector3(0, h * 0.5, 0), Vector3(0.035, h, 0.035))
	for i in 5:
		var f := float(i) / 4.0
		var p := center + Vector3(0, (f - 0.5) * h, 0) + face_n * 0.08
		g.boxb(p - Vector3(0, 0.0175, 0), Vector3(w, 0.035, 0.035))


static func doorway(g, wall: Vector3, face_n: Vector3, w: float = 1.4, h: float = 2.3) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * 0.03
	g.use("billboard_frame", Color(0.09, 0.1, 0.11))
	g.quad_n(c - t * (w * 0.5), c + t * (w * 0.5),
		c + t * (w * 0.5) + Vector3(0, h, 0), c - t * (w * 0.5) + Vector3(0, h, 0), face_n)
	g.use("metal", Color(0.26, 0.27, 0.28))
	g.boxb(c - t * (w * 0.5) - t * 0.06, Vector3(0.12, h, 0.12))
	g.boxb(c + t * (w * 0.5) - t * 0.06, Vector3(0.12, h, 0.12))
	g.boxb(c + Vector3(0, h, 0) - t * (w * 0.5 + 0.06), Vector3(w + 0.24, 0.12, 0.12))
	g.use("neon", Color(0.95, 0.55, 0.18))
	g.boxb(c + face_n * 0.04 + Vector3(0, h + 0.22, 0) - t * (w * 0.3), Vector3(0.3, 0.12, 0.12))


## Structural skybridge socket: two cantilever stubs, a walkable bracket, a
## recessed door and warning stripes.  city-core only has to span the gap.
static func bridge_hook(g, wall: Vector3, face_n: Vector3, y: float, width: float = 3.2) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * 0.0 + Vector3(0, y, 0)
	g.use("concrete", Color(0.46, 0.45, 0.42))
	# bracket platform (1.6 m cantilever) + underside knees
	g.box(c + face_n * 0.8 + Vector3(0, -0.18, 0), Vector3(width, 0.36, 1.6))
	for sx in [-1.0, 1.0]:
		g.tube(c + t * (sx * width * 0.42) + face_n * 0.05 - Vector3(0, 0.4, 0),
			c + t * (sx * width * 0.42) + face_n * 1.3 - Vector3(0, 0.35, 0), 0.09, 5)
	# steel stub beams waiting for the span
	g.use("metal", Color(0.3, 0.32, 0.34))
	for sx in [-1.0, 1.0]:
		var p: Vector3 = c + t * (sx * width * 0.34) + face_n * 0.9 + Vector3(0, -0.5, 0)
		g.box(p, Vector3(0.34, 0.62, 2.1))
		g.box(p + face_n * 1.0, Vector3(0.62, 0.7, 0.16))
		g.boxb(p + Vector3(0, 0.01, 0), Vector3(0.46, 0.06, 2.2))
	# railing on the open sides
	g.use("metal", Color(0.36, 0.38, 0.4))
	rail(g, c + face_n * 0.08 - t * (width * 0.46) + Vector3(0, 0, 0),
		c + face_n * 1.55 - t * (width * 0.46), 1.05, 1.4, 2)
	rail(g, c + face_n * 1.55 - t * (width * 0.46),
		c + face_n * 1.55 + t * (width * 0.46), 1.05, 1.4, 2)
	rail(g, c + face_n * 1.55 + t * (width * 0.46),
		c + face_n * 0.08 + t * (width * 0.46), 1.05, 1.4, 2)
	doorway(g, wall, face_n, 1.5, 2.25)
	# hazard stripes on the stub ends
	g.use("neon", Color(1.0, 0.55, 0.05))
	for sx in [-1.0, 1.0]:
		var p: Vector3 = c + t * (sx * width * 0.34) + face_n * 1.9 + Vector3(0, -0.2, 0)
		g.box(p, Vector3(0.36, 0.1, 0.05))
	g.use("neon", Color(0.85, 0.95, 1.0))
	g.box(c + face_n * 0.1 + Vector3(0, 2.55, 0), Vector3(0.7, 0.1, 0.1))


# ------------------------------------------------------ commercial dressing --

static func vending_machine(g, base: Vector3, face_n: Vector3, col: Color) -> void:
	var c := base + face_n * 0.4
	g.use("metal", Color(0.18, 0.19, 0.2))
	g.boxb(c, Vector3(0.95, 1.9, 0.72))
	g.use("facade_glass", Color(0.25, 0.35, 0.4))
	g.quad_n(c + face_n * 0.37 + Vector3(-0.38, 0.32, 0),
		c + face_n * 0.37 + Vector3(0.38, 0.32, 0),
		c + face_n * 0.37 + Vector3(0.38, 1.62, 0),
		c + face_n * 0.37 + Vector3(-0.38, 1.62, 0), face_n)
	g.use("neon", col)
	g.boxb(c + face_n * 0.38 + Vector3(-0.38, 1.66, 0), Vector3(0.76, 0.16, 0.04))
	for i in 3:
		g.use("neon", Color(0.55, 0.42, 0.3) if i % 2 == 0 else Color(0.45, 0.62, 0.6))
		g.boxb(c + face_n * 0.36 + Vector3(-0.32, 0.55 + 0.32 * float(i), 0),
			Vector3(0.64, 0.06, 0.02))
	g.use("metal", Color(0.28, 0.29, 0.3))
	g.boxb(c + face_n * 0.38 + Vector3(0.34, 0.2, 0), Vector3(0.12, 1.3, 0.06))


static func scooter(g, base: Vector3, yaw: float, col: Color) -> void:
	var dir := Vector3(cos(yaw), 0, sin(yaw))
	var side := Vector3(-dir.z, 0, dir.x)
	g.use("metal", Color(0.15, 0.16, 0.17))
	for s in [-1.0, 1.0]:
		var p: Vector3 = base + dir * (0.52 * s)
		g.cyl(p, 0.22, 0.12, 8, true, true)
	g.use("metal", col)
	g.boxb(base + Vector3(0, 0.28, 0), Vector3(0.42, 0.35, 1.15))
	g.boxb(base + Vector3(0, 0.62, -0.1), Vector3(0.38, 0.22, 0.55))
	g.use("facade_b", Color(0.42, 0.3, 0.2))
	g.boxb(base + Vector3(0, 0.65, 0.42), Vector3(0.5, 0.48, 0.45))
	g.use("neon", Color(0.9, 0.72, 0.4))
	g.boxb(base + dir * 0.62 + Vector3(0, 0.7, 0), Vector3(0.14, 0.12, 0.08))
	g.tube(base + Vector3(0, 0.4, 0.35), base + Vector3(0, 1.0, 0.3), 0.03, 4)


static func food_cart(g, base: Vector3, face_n: Vector3) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	g.use("metal", Color(0.3, 0.31, 0.32))
	g.boxb(base, Vector3(1.7, 0.9, 0.8))
	g.use("neon", Color(0.9, 0.6, 0.28))
	g.boxb(base + face_n * 0.42 + Vector3(0, 0.72, 0), Vector3(1.5, 0.08, 0.05))
	g.use("facade_b", Color(0.45, 0.2, 0.18))
	g.tube(base + Vector3(0, 0.9, 0), base + Vector3(0, 2.3, 0), 0.035, 5)
	# umbrella
	var top := base + Vector3(0, 2.25, 0)
	var a := top - t * 1.5
	var b := top + t * 1.5
	g.quad_n(a, b, top + face_n * 0.8 + Vector3(0, 0.15, 0), top - face_n * 0.8 + Vector3(0, 0.15, 0),
		Vector3(0, 0.7, face_n.z).normalized() if face_n.z != 0 else Vector3(0.7, 0, 0))
	g.quad_n(a, b, top + face_n * 0.8 + Vector3(0, 0.15, 0), top - face_n * 0.8 + Vector3(0, 0.15, 0),
		-Vector3(0, 0.7, face_n.z).normalized() if face_n.z != 0 else Vector3(-0.7, 0, 0))
	g.use("metal", Color(0.3, 0.32, 0.33))
	g.cyl(base + Vector3(0.55, 0.9, 0.2), 0.12, 0.5, 8, true, false)
	g.use("neon", Color(1.0, 0.55, 0.3))
	g.boxb(base + face_n * 0.45 + Vector3(-0.55, 1.0, 0), Vector3(0.3, 0.18, 0.05))


static func vertical_banner(g, wall: Vector3, face_n: Vector3, y: float, h: float,
		w: float, col: Color) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * 0.16 + Vector3(0, y + h * 0.5, 0)
	g.use("billboard_frame", Color(0.08, 0.09, 0.1))
	g.box(c, Vector3(w, h, 0.16))
	g.use("facade_b", Color(0.12, 0.12, 0.11))
	g.quad_n(c - t * (w * 0.42) - Vector3(0, h * 0.44, 0) + face_n * 0.09,
		c + t * (w * 0.42) - Vector3(0, h * 0.44, 0) + face_n * 0.09,
		c + t * (w * 0.42) + Vector3(0, h * 0.44, 0) + face_n * 0.09,
		c - t * (w * 0.42) + Vector3(0, h * 0.44, 0) + face_n * 0.09, face_n)
	g.use("neon", col)
	for i in 5:
		var yy := y + h * (0.08 + 0.185 * float(i))
		g.box(Vector3(c.x, yy, c.z) + face_n * 0.1,
			Vector3(w * (0.55 - 0.04 * float(i % 2)), 0.07, 0.03))
	g.use("metal", Color(0.22, 0.23, 0.24))
	g.tube(wall + Vector3(0, y + 0.3, 0), c + Vector3(0, -h * 0.4, 0) + face_n * 0.1, 0.04, 5)
	g.tube(wall + Vector3(0, y + h - 0.3, 0), c + Vector3(0, h * 0.4, 0) + face_n * 0.1, 0.04, 5)


static func media_panel(g, wall: Vector3, face_n: Vector3, y: float, w: float, h: float,
		seed: int) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var c := wall + face_n * 0.18 + Vector3(0, y + h * 0.5, 0)
	g.use("billboard_frame", Color(0.06, 0.07, 0.08))
	g.box(c, Vector3(w, h, 0.2))
	g.use("metal", Color(0.16, 0.17, 0.18))
	for i in 3:
		g.box(c + Vector3(0, -h * 0.3 + h * 0.3 * float(i), 0) + face_n * 0.1,
			Vector3(w * 0.98, 0.04, 0.03))
	var cols := [Color(0.55, 0.25, 0.18), Color(0.2, 0.5, 0.5), Color(0.55, 0.45, 0.2),
		Color(0.35, 0.32, 0.55), Color(0.6, 0.55, 0.4)]
	var rr := RandomNumberGenerator.new()
	rr.seed = seed
	var nx := 3
	var ny := 3
	for iy in ny:
		for ix in nx:
			var q := c + t * (w * (float(ix) / float(nx) - 0.5 + 0.5 / float(nx))) \
				+ Vector3(0, h * (float(iy) / float(ny) - 0.5 + 0.5 / float(ny)), 0) \
				+ face_n * 0.11
			var col: Color = cols[(ix + iy * 2 + seed) % cols.size()]
			col = col * rr.randf_range(0.35, 0.85)
			g.use("neon", col)
			g.box(q, Vector3(w / float(nx) * 0.72, h / float(ny) * 0.66, 0.02))


static func light_box(g, base: Vector3, w: float, h: float, d: float, col: Color) -> void:
	var c := base + Vector3(0, h * 0.5, 0)
	g.use("billboard_frame", Color(0.09, 0.1, 0.11))
	g.box(c, Vector3(w, h, d))
	g.use("neon", col)
	for side in [-1.0, 1.0]:
		g.quad_n(c + Vector3(-w * 0.42, -h * 0.36, side * (d * 0.5 + 0.01)),
			c + Vector3(w * 0.42, -h * 0.36, side * (d * 0.5 + 0.01)),
			c + Vector3(w * 0.42, h * 0.36, side * (d * 0.5 + 0.01)),
			c + Vector3(-w * 0.42, h * 0.36, side * (d * 0.5 + 0.01)),
			Vector3(0, 0, side))
	g.use("metal", Color(0.2, 0.21, 0.22))
	g.boxb(base, Vector3(w * 0.4, 0.18, d * 0.4))


static func pipe_light(g, base: Vector3, height: float, face_n: Vector3, col: Color) -> void:
	var t := Vector3(-face_n.z, 0, face_n.x)
	var p := base + face_n * 0.18
	g.use("neon", col)
	g.tube(p, p + Vector3(0, height, 0), 0.05, 4)
	g.use("metal", Color(0.22, 0.23, 0.24))
	for i in 3:
		var yy := height * (0.2 + 0.3 * float(i))
		g.box(p + Vector3(0, yy, 0), Vector3(0.14, 0.08, 0.14))
