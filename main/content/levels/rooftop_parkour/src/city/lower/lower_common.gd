extends RefCounted
## Shared lower-city building grammar.
##
## All dimensions are metres.  The builder (`lower_geom.gd`) batches by material
## and converts to world units at commit time.  This file owns the recurring
## pieces that make lower-city blocks read as inhabited: recessed shopfronts,
## open parking decks with real cars, balconies with AC + laundry, corner pipes,
## roof tanks / solar / antennas, and the structural sockets for skybridges.

const Geom = preload("lower_geom.gd")
const Props = preload("lower_props.gd")

const C := {
	"facade_a": "76747a",
	"facade_b": "6c433a",
	"facade_glass": "445464",
	"concrete": "6e6c72",
	"metal": "343842",
	"roof": "3a3c42",
	"neon": "ff7d26",
	"billboard_frame": "181a20",
	"ground_wet": "1c1f26",
}

# V4 Subterranean Furnace Steam City palette: molten orange, industrial crimson, sodium amber, steam cyan
const NEON := ["ff7a24", "ff333d", "ffb042", "40cce6"]

static func hex(s: String) -> Color:
	return Color(s).srgb_to_linear()

static func pick(rng: RandomNumberGenerator, arr: Array) -> Color:
	return hex(arr[rng.randi() % arr.size()])

static func jitter(rng: RandomNumberGenerator, c: Color, amt: float = 0.05) -> Color:
	var f := 1.0 + rng.randf_range(-amt, amt)
	return Color(c.r * f, c.g * f, c.b * f, c.a)

static func facade_palette(rng: RandomNumberGenerator, style: int) -> Dictionary:
	var a: Color
	var b: Color
	match style:
		0: # Raw architectural poured concrete slab + dark foundry brick
			a = pick(rng, ["7a787e", "706e74", "828086", "68666c"])
			b = pick(rng, ["6a433a", "5e3c34", "724b42", "5a4c48"])
		1: # Weathered basalt concrete + black-iron clad shaft
			a = pick(rng, ["727178", "68676e", "7c7a80", "64636a"])
			b = pick(rng, ["664038", "583832", "624840", "4e5058"])
		2: # Heavy concrete industrial garage + refractory core
			a = pick(rng, ["767478", "6c6a6e", "7e7c80", "666468"])
			b = pick(rng, ["6e443b", "603a32", "68463e"])
		3: # Dark refractory brick market podium + concrete residential tower
			a = pick(rng, ["74483e", "6a4138", "7a5044", "6e6b70"])
			b = pick(rng, ["643d34", "58362e", "6c696e"])
		4: # Refractory brick & black-iron chamfered corner bastion
			a = pick(rng, ["70453c", "663e36", "764c42", "6c6a70"])
			b = pick(rng, ["583730", "4c4e56", "623c34"])
		_: # Boiler-house masonry & raw formwork concrete
			a = pick(rng, ["72473e", "6e6c72", "784e44", "66646a"])
			b = pick(rng, ["5e3a32", "545358", "68423a"])
	var neon := pick(rng, NEON)
	var dim := rng.randf_range(0.76, 1.05)
	neon = Color(neon.r * dim, neon.g * dim, neon.b * dim, 1.0)
	return {"a": jitter(rng, a, 0.05), "b": jitter(rng, b, 0.05),
		"trim": jitter(rng, hex("68666c"), 0.04),
		"dark": jitter(rng, hex("2d3038"), 0.04),
		"neon": neon}


# --------------------------------------------------------------- massing -----

static func tier_box(g, cx: float, cz: float, y0: float, y1: float, w: float, d: float,
		col: Color, bevel: float = 0.22, key: String = "facade_a") -> void:
	g.use(key, col)
	g.bevel_box(Vector3(cx, (y0 + y1) * 0.5, cz), Vector3(w, y1 - y0, d), bevel)


static func setback_ledge(g, cx: float, cz: float, y: float, w: float, d: float,
		col: Color) -> void:
	# slab + drip edge where the shaft steps back
	g.use("concrete", col)
	g.box(Vector3(cx, y - 0.18, cz), Vector3(w + 0.5, 0.36, d + 0.5))
	g.use("metal", Color(0.3, 0.31, 0.3))
	for sx in [-1.0, 1.0]:
		g.box(Vector3(cx + sx * (w * 0.5 + 0.1), y - 0.42, cz), Vector3(0.16, 0.2, d + 0.2))
	for sz in [-1.0, 1.0]:
		g.box(Vector3(cx, y - 0.42, cz + sz * (d * 0.5 + 0.1)), Vector3(w + 0.2, 0.2, 0.16))


static func floor_bands(g, cx: float, cz: float, w: float, d: float, y0: float, y1: float,
		floor_h: float, col: Color, every: int = 1, faces: int = 0xF) -> void:
	var y := y0 + floor_h
	var idx := 0
	while y < y1 - 1.0:
		if idx % every == 0:
			g.use("concrete", col)
			if faces & 1:
				g.box(Vector3(cx, y, cz + d * 0.5), Vector3(w + 0.08, 0.13, 0.24))
			if faces & 2:
				g.box(Vector3(cx, y, cz - d * 0.5), Vector3(w + 0.08, 0.13, 0.24))
			if faces & 4:
				g.box(Vector3(cx + w * 0.5, y, cz), Vector3(0.24, 0.13, d + 0.08))
			if faces & 8:
				g.box(Vector3(cx - w * 0.5, y, cz), Vector3(0.24, 0.13, d + 0.08))
		y += floor_h
		idx += 1


static func pilasters(g, cx: float, cz: float, w: float, d: float, y0: float, y1: float,
		step: float, col: Color, faces: int = 0xF) -> void:
	g.use("concrete", col)
	var n := maxi(2, int(w / step))
	for i in n:
		var x := cx - w * 0.5 + 0.5 + (w - 1.0) * float(i) / float(n - 1)
		if faces & 1:
			g.box(Vector3(x, (y0 + y1) * 0.5, cz + d * 0.5), Vector3(0.3, y1 - y0, 0.22))
		if faces & 2:
			g.box(Vector3(x, (y0 + y1) * 0.5, cz - d * 0.5), Vector3(0.3, y1 - y0, 0.22))
	var m := maxi(2, int(d / step))
	for i in m:
		var z := cz - d * 0.5 + 0.5 + (d - 1.0) * float(i) / float(m - 1)
		if faces & 4:
			g.box(Vector3(cx + w * 0.5, (y0 + y1) * 0.5, z), Vector3(0.22, y1 - y0, 0.3))
		if faces & 8:
			g.box(Vector3(cx - w * 0.5, (y0 + y1) * 0.5, z), Vector3(0.22, y1 - y0, 0.3))


static func corner_trim(g, cx: float, cz: float, w: float, d: float, y0: float, y1: float,
		col: Color) -> void:
	g.use("concrete", col)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			g.box(Vector3(cx + sx * w * 0.5, (y0 + y1) * 0.5, cz + sz * d * 0.5),
				Vector3(0.55, y1 - y0, 0.55))


static func ground_floor(g, w: float, d: float, tint: Color, trim: Color,
		rng: RandomNumberGenerator, shop: bool, height: float = 4.6,
		neon_col: Color = Color(0.8, 0.5, 0.3)) -> void:
	# dark wet plinth
	g.use("ground_wet", Color(0.12, 0.14, 0.16))
	g.box(Vector3(0, 0.14, 0), Vector3(w + 1.2, 0.28, d + 1.2))
	# recessed shop/lobby volume
	var inset := 0.9
	# dark interior volume, with the glazing proud of it so the shopfronts read
	g.use("facade_b", tint.darkened(0.32))
	g.box(Vector3(0, height * 0.5, 0), Vector3(w - inset * 2.0 - 0.8, height, d - inset * 2.0 - 0.8))
	g.use("facade_glass", Color(0.34, 0.44, 0.5))
	g.box(Vector3(0, height * 0.5, 0), Vector3(w - inset * 2.0 + 0.1, height * 0.78, d - inset * 2.0 + 0.1))
	# storefront mullions + warm interior light
	var bays := maxi(2, int(w / 5.0))
	for side in [-1.0, 1.0]:
		for i in bays:
			var x := -w * 0.5 + 1.0 + (w - 2.0) * (float(i) + 0.5) / float(bays)
			g.use("metal", Color(0.22, 0.23, 0.24))
			g.box(Vector3(x, height * 0.52, side * d * 0.5 - side * inset * 0.2),
				Vector3(0.14, height * 0.8, 0.2))
		g.use("neon", Color(0.8, 0.68, 0.48))
		g.box(Vector3(0, height * 0.85, side * d * 0.5 - side * inset),
			Vector3(w - 2.6, 0.1, 0.1))
	# perimeter columns
	g.use("concrete", trim)
	var cols := maxi(3, int(w / 4.5))
	for i in cols:
		var x := -w * 0.5 + 0.6 + (w - 1.2) * float(i) / float(cols - 1)
		for side in [-1.0, 1.0]:
			g.box(Vector3(x, height * 0.5, side * (d * 0.5 - 0.55)), Vector3(0.62, height, 0.62))
	# canopy
	g.use("concrete", trim)
	g.box(Vector3(0, height + 0.22, 0), Vector3(w + 1.6, 0.44, d + 1.6))
	g.use("metal", Color(0.28, 0.3, 0.31))
	g.box(Vector3(0, height + 0.48, 0), Vector3(w + 1.7, 0.06, d + 1.7))
	if shop:
		# awnings + hanging shop blades on the two long faces
		var cols2 := [Color(0.55, 0.22, 0.24), Color(0.22, 0.38, 0.36), Color(0.6, 0.48, 0.28)]
		for i in 3:
			var x := -w * 0.32 + float(i) * w * 0.32
			Props.awning(g, Vector3(x, height - 0.35, d * 0.5 - inset * 0.2),
				Vector3(0, 0, 1), 5.2, 1.5, 0.55, cols2[i])
			g.use("neon", Color(0.8, 0.5, 0.3) if i % 2 == 0 else Color(0.4, 0.68, 0.68))
			g.box(Vector3(x, height - 0.62, d * 0.5 + 0.06), Vector3(3.4, 0.1, 0.08))
		g.use("billboard_frame", Color(0.1, 0.11, 0.12))
		g.box(Vector3(-w * 0.5 + 1.4, 3.0, d * 0.5 + 0.15), Vector3(0.3, 3.2, 0.3))
	# entrance canopy + light
	g.use("neon", Color(0.75, 0.78, 0.8))
	g.box(Vector3(0, height - 0.55, d * 0.5 + 0.02), Vector3(w * 0.3, 0.08, 0.06))
	if shop:
		# near-view life at 0-4 m: recessed door, security grille, a small blade
		# sign, bins and a service pipe.  Kept under ~250 tris.
		var front_z := d * 0.5 - 0.55
		var dx := -w * 0.12
		Props.doorway(g, Vector3(dx, 0.0, front_z), Vector3(0, 0, 1), 1.5, 2.35)
		Props.guard_grille(g, Vector3(-w * 0.34, 1.7, front_z + 0.06),
			Vector3(0, 0, 1), 1.9, 1.5)
		Props.neon_blade(g, Vector3(w * 0.38, 0, d * 0.5 - 0.15), Vector3(0, 0, 1),
			2.1, 2.3, 0.85, neon_col * 0.75)
		Props.crate(g, Vector3(-w * 0.45, 0.3, d * 0.5 - 0.4), 0.55,
			Color(0.32, 0.29, 0.23))
		Props.barrel(g, Vector3(-w * 0.41, 0.3, d * 0.5 + 0.35), Color(0.2, 0.28, 0.24))
		g.use("metal", Color(0.3, 0.31, 0.32))
		g.tube(Vector3(w * 0.46, 0.35, d * 0.5 - 0.3),
			Vector3(w * 0.46, 4.2, d * 0.5 - 0.3), 0.06, 6)


# ---------------------------------------------------------------- roofs ------

static func parapet(g, w: float, d: float, h: float, col: Color) -> void:
	# roof deck waterproofing + puddles
	g.use("roof", hex("333532"))
	g.box(Vector3(0, h + 0.04, 0), Vector3(w - 0.4, 0.12, d - 0.4))
	g.use("ground_wet", Color(0.09, 0.11, 0.13))
	for i in 4:
		var px := (0.18 - 0.36 * float((i * 37) % 10) / 10.0) * w
		var pz := (0.16 - 0.32 * float((i * 71) % 10) / 10.0) * d
		g.box(Vector3(px, h + 0.105, pz), Vector3(1.6 + 0.6 * float(i % 3), 0.012, 1.1 + 0.4 * float(i % 2)))
	# parapet ring + coping
	g.use("concrete", col)
	var t := 0.34
	g.box(Vector3(0, h + 0.48, d * 0.5 - t * 0.5), Vector3(w, 0.96, t))
	g.box(Vector3(0, h + 0.48, -d * 0.5 + t * 0.5), Vector3(w, 0.96, t))
	g.box(Vector3(w * 0.5 - t * 0.5, h + 0.48, 0), Vector3(t, 0.96, d - t * 2.0))
	g.box(Vector3(-w * 0.5 + t * 0.5, h + 0.48, 0), Vector3(t, 0.96, d - t * 2.0))
	g.use("metal", Color(0.36, 0.37, 0.35))
	g.box(Vector3(0, h + 1.0, d * 0.5 - t * 0.5), Vector3(w + 0.2, 0.1, t + 0.18))
	g.box(Vector3(0, h + 1.0, -d * 0.5 + t * 0.5), Vector3(w + 0.2, 0.1, t + 0.18))
	g.box(Vector3(w * 0.5 - t * 0.5, h + 1.0, 0), Vector3(t + 0.18, 0.1, d - t * 2.0))
	g.box(Vector3(-w * 0.5 + t * 0.5, h + 1.0, 0), Vector3(t + 0.18, 0.1, d - t * 2.0))
	# scuppers + bird spikes, cheap and readable
	g.use("metal", Color(0.25, 0.26, 0.27))
	for sx in [-1.0, 1.0]:
		g.tube(Vector3(sx * w * 0.35, h + 0.1, d * 0.5 - 0.5),
			Vector3(sx * w * 0.35, h - 0.9, d * 0.5 + 0.35), 0.09, 6)
	g.use("metal", Color(0.18, 0.19, 0.2))
	for i in 3:
		g.box(Vector3(-w * 0.3 + i * w * 0.3, h + 1.14, d * 0.5 - 0.2),
			Vector3(0.03, 0.2, 0.03))


static func stair_bulkhead(g, base: Vector3, tint: Color) -> void:
	g.use("facade_b", tint)
	Props_door(g, base, Vector3(0, 0, 1))
	g.use("facade_b", tint.darkened(0.12))
	g.boxb(base, Vector3(3.4, 2.8, 3.0))
	g.use("concrete", Color(0.48, 0.47, 0.44))
	g.box(Vector3(base.x, base.y + 2.95, base.z), Vector3(3.8, 0.3, 3.4))
	g.use("metal", Color(0.3, 0.31, 0.32))
	g.boxb(base + Vector3(1.0, 2.9, 0.5), Vector3(0.9, 0.7, 0.9))
	g.use("neon", Color(0.95, 0.85, 0.65))
	g.box(Vector3(base.x, base.y + 2.45, base.z + 1.55), Vector3(0.8, 0.08, 0.08))


static func Props_door(g, base: Vector3, face_n: Vector3) -> void:
	# small roof access door on the bulkhead face
	g.use("billboard_frame", Color(0.08, 0.09, 0.1))
	g.box(base + Vector3(0, 1.0, 0) + face_n * 1.52, Vector3(0.9, 1.9, 0.06))


static func equipment_room(g, base: Vector3, size: Vector3, tint: Color) -> void:
	g.use("facade_b", tint.darkened(0.1))
	g.boxb(base, size)
	g.use("concrete", Color(0.46, 0.45, 0.42))
	g.box(Vector3(base.x, base.y + size.y + 0.12, base.z), Vector3(size.x + 0.35, 0.24, size.z + 0.35))
	# louvered vent bank
	var n := 5
	g.use("billboard_frame", Color(0.13, 0.14, 0.15))
	g.box(Vector3(base.x, base.y + size.y * 0.55, base.z + size.z * 0.5 + 0.02),
		Vector3(size.x * 0.55, size.y * 0.55, 0.12))
	g.use("metal", Color(0.42, 0.44, 0.45))
	for i in n:
		var yy := base.y + size.y * (0.32 + 0.09 * float(i))
		g.box(Vector3(base.x, yy, base.z + size.z * 0.5 + 0.09),
			Vector3(size.x * 0.5, 0.06, 0.12))
	# roof condenser
	g.use("metal", Color(0.4, 0.42, 0.43))
	g.box(Vector3(base.x - size.x * 0.2, base.y + size.y + 0.55, base.z), Vector3(1.2, 0.9, 0.9))
	g.use("billboard_frame", Color(0.16, 0.17, 0.18))
	g.disc(Vector3(base.x - size.x * 0.2, base.y + size.y + 0.55, base.z + 0.47),
		Vector3(0, 0, 1), 0.3, 8)
	g.use("neon", Color(0.95, 0.55, 0.2))
	g.box(Vector3(base.x + size.x * 0.32, base.y + 2.3, base.z + size.z * 0.5 + 0.06),
		Vector3(0.25, 0.1, 0.06))


static func antenna(g, base: Vector3, h: float, rng: RandomNumberGenerator) -> void:
	g.use("metal", Color(0.32, 0.34, 0.36))
	var seg := 4
	for i in seg:
		var f0 := float(i) / float(seg)
		var f1 := float(i + 1) / float(seg)
		g.tube(base + Vector3(0, h * f0, 0), base + Vector3(0, h * f1, 0),
			0.16 * (1.0 - 0.55 * f0), 6)
	for i in 3:
		var y := h * (0.45 + 0.17 * float(i))
		var w := 1.4 - 0.3 * float(i)
		g.tube(base + Vector3(-w, y, 0), base + Vector3(w, y, 0), 0.045, 5)
		g.tube(base + Vector3(0, y, -w), base + Vector3(0, y, w), 0.045, 5)
	# panel antennas
	g.use("billboard_frame", Color(0.2, 0.21, 0.22))
	for i in 3:
		var a := TAU * float(i) / 3.0
		var p := base + Vector3(cos(a), 0, sin(a)) * 0.35 + Vector3(0, h * 0.7, 0)
		g.box(p, Vector3(0.5, 1.1, 0.18))
	g.use("neon", Color(1.0, 0.12, 0.08))
	g.box(base + Vector3(0, h + 0.1, 0), Vector3(0.3, 0.24, 0.3))
	g.use("neon", Color(0.95, 0.9, 0.75))
	g.box(base + Vector3(0, h * 0.35, 0), Vector3(0.14, 0.14, 0.14))
	# dishes
	if rng.randf() < 0.8:
		Props.sat_dish(g, base + Vector3(0.6, 0.2, 0.2), Vector3(0.3, 0, 0.95).normalized(), 0.85)


static func solar_array(g, base: Vector3, rng: RandomNumberGenerator, count: int = 5,
		spread: Vector2 = Vector2(10, 5)) -> void:
	var cols := maxi(2, int(ceil(sqrt(float(count)))))
	var rows := maxi(1, int(ceil(float(count) / float(cols))))
	for i in count:
		var cx := -spread.x * 0.5 + spread.x * float(i % cols) / float(maxi(1, cols - 1))
		var cz := -spread.y * 0.5 + spread.y * float(int(float(i) / float(cols))) / float(maxi(1, rows - 1))
		Props.solar_panel(g, base + Vector3(cx, 0.0, cz), -0.5, 2.2, 3.6, 0.32)


static func water_tanks(g, base: Vector3, count: int, rng: RandomNumberGenerator) -> void:
	for i in count:
		var off := Vector3(-1.4 + 2.8 * float(i), 0, 1.6 * float(i % 2))
		Props.water_tank(g, base + off, 1.9 + 0.25 * float(i), 3.6 + 0.4 * float(i))


static func roof_clutter(g, cx: float, cz: float, w: float, d: float, h: float,
		rng: RandomNumberGenerator, detail: int) -> void:
	g.use("metal", Color(0.36, 0.38, 0.39))
	var n := 4 if detail > 0 else 0
	for i in n:
		var x := cx + rng.randf_range(-w * 0.32, w * 0.32)
		var z := cz + rng.randf_range(-d * 0.32, d * 0.32)
		Props.vent(g, Vector3(x, h + 0.1, z), 0.7 + rng.randf() * 0.5, 0.16)
	if detail > 0:
		for i in 3:
			var x := cx + rng.randf_range(-w * 0.3, w * 0.3)
			var z := cz + rng.randf_range(-d * 0.3, d * 0.3)
			Props.crate(g, Vector3(x, h + 0.1, z), 0.55 + rng.randf() * 0.3,
				Color(0.32, 0.3, 0.24))
		g.use("metal", Color(0.3, 0.31, 0.3))
		g.tube(Vector3(cx, h + 0.1, cz), Vector3(cx + w * 0.22, h + 0.1, cz + d * 0.1), 0.07, 6)


## Roof service pipes + a rectangular duct.  These read as strong lines from a
## 60 m driving/overview camera, where a bare grey roof slab would otherwise
## dominate.
static func roof_pipes(g, cx: float, cz: float, w: float, d: float, h: float,
		rng: RandomNumberGenerator) -> void:
	var y := h + 0.35
	for zoff in [-0.24, 0.2]:
		var z: float = cz + d * float(zoff)
		var a := Vector3(cx - w * 0.4, y, z)
		var b := Vector3(cx + w * 0.4, y, z)
		g.use("metal", Color(0.3, 0.32, 0.33))
		g.tube(a, b, 0.12, 6)
		for i in 5:
			var p := a.lerp(b, float(i) / 4.0)
			g.boxb(p - Vector3(0, 0.3, 0), Vector3(0.18, 0.3, 0.3))
		# elbows down to the roof
		g.tube(a, a + Vector3(-0.2, -0.35, 0.3), 0.12, 6)
		g.tube(b, b + Vector3(0.2, -0.35, -0.25), 0.12, 6)
		# valve wheels
		g.use("metal", Color(0.42, 0.4, 0.34))
		for i in 2:
			var p2 := a.lerp(b, 0.3 + 0.35 * float(i))
			g.disc(p2 + Vector3(0, 0.22, 0), Vector3.UP, 0.2, 8)
	# fat rectangular duct with joint rings
	g.use("metal", Color(0.34, 0.36, 0.37))
	var dc := Vector3(cx + w * 0.08, y + 0.42, cz - d * 0.02)
	g.box(dc, Vector3(w * 0.52, 0.8, 0.85))
	for i in 4:
		var p3 := Vector3(dc.x - w * 0.2 + w * 0.13 * float(i), dc.y, dc.z)
		g.box(p3, Vector3(0.16, 0.88, 0.93))
	g.use("metal", Color(0.22, 0.23, 0.24))
	g.box(dc + Vector3(0, 0.48, 0), Vector3(w * 0.2, 0.12, 0.5))


static func roof_helipad(g, cx: float, cz: float, w: float, d: float, h: float) -> void:
	var r := minf(w, d) * 0.16
	if r < 2.6:
		return
	var c := Vector3(cx, h + 0.16, cz)
	g.use("concrete", Color(0.13, 0.13, 0.12))
	g.disc(c, Vector3.UP, r, 20)
	g.use("neon", Color(0.62, 0.42, 0.2))
	for i in 20:
		var a0 := TAU * float(i) / 20.0
		var a1 := TAU * float(i + 1) / 20.0
		var p0 := c + Vector3(cos(a0), 0, sin(a0)) * r * 1.04
		var p1 := c + Vector3(cos(a1), 0, sin(a1)) * r * 1.04
		g.tube(p0, p1, 0.045, 4)
	g.use("neon", Color(0.72, 0.66, 0.5))
	g.box(c + Vector3(-r * 0.45, 0.02, 0), Vector3(0.16, 0.03, r * 1.1))
	g.box(c + Vector3(r * 0.45, 0.02, 0), Vector3(0.16, 0.03, r * 1.1))
	g.box(c + Vector3(0, 0.02, 0), Vector3(r * 0.9, 0.03, 0.16))
	g.use("neon", Color(0.9, 0.62, 0.3))
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		g.box(c + Vector3(cos(a), 0.08, sin(a)) * r * 1.08, Vector3(0.14, 0.14, 0.14))


static func roof_planters(g, cx: float, cz: float, w: float, d: float, h: float,
		rng: RandomNumberGenerator) -> void:
	for i in 3:
		var p := Vector3(cx + rng.randf_range(-w * 0.32, w * 0.32), h + 0.25,
			cz + rng.randf_range(-d * 0.3, d * 0.3))
		g.use("facade_b", Color(0.24, 0.2, 0.16))
		g.boxb(p - Vector3(0, 0.25, 0), Vector3(1.2, 0.5, 0.6))
		g.use("facade_b", Color(0.13, 0.26, 0.12))
		var t := Vector3(0.9, 0.8, 0.35)
		g.quad_n(p + Vector3(-t.x, 0.2, 0), p + Vector3(t.x, 0.2, 0),
			p + Vector3(t.x, t.y, 0), p + Vector3(-t.x, t.y, 0), Vector3(0, 0, 1))
		g.quad_n(p + Vector3(0, 0.2, -t.z), p + Vector3(0, 0.2, t.z),
			p + Vector3(0, t.y, t.z), p + Vector3(0, t.y, -t.z), Vector3(1, 0, 0))


static func roof_billboard(g, cx: float, cz: float, w: float, d: float, h: float,
		rng: RandomNumberGenerator) -> void:
	var bw := minf(w * 0.55, 8.0)
	if bw < 4.0:
		return
	var wall := Vector3(cx + rng.randf_range(-w * 0.2, w * 0.2), 0, cz + d * 0.5 - 0.4)
	Props.billboard(g, wall, Vector3(0, 0, 1), h + 1.2, bw, 3.4,
		Color(0.45, 0.42, 0.34), Color(0.55, 0.5, 0.36))


static func roof_deck(g, w: float, d: float, h: float, tint: Color,
		rng: RandomNumberGenerator, detail: int, kind: int) -> void:
	parapet(g, w, d, h, tint)
	# stair bulkhead / lift overrun
	g.use("facade_b", tint.darkened(0.2))
	var bx := -w * 0.28
	var bz := d * 0.18
	stair_bulkhead(g, Vector3(bx, h + 0.1, bz), tint)
	# equipment room
	g.use("facade_b", tint.darkened(0.15))
	equipment_room(g, Vector3(w * 0.22, h + 0.1, -d * 0.2), Vector3(2.8, 2.5, 2.4), tint)
	# kind: 0 slab, 1 tower, 2 garage, 3 market, 4 corner, 5 shantytown
	if kind == 0 or kind == 3:
		water_tanks(g, Vector3(w * 0.3, h + 0.1, d * 0.22), 2, rng)
	elif kind == 1 or kind == 4:
		water_tanks(g, Vector3(w * 0.26, h + 0.1, -d * 0.3), 1, rng)
	if detail > 0:
		var solar_n := 4
		if kind == 0:
			solar_n = 6
		elif kind == 3:
			solar_n = 4
		elif kind == 5:
			solar_n = 3
		solar_array(g, Vector3(-w * 0.18, h + 0.15, -d * 0.25), rng, solar_n,
			Vector2(minf(9.0, w * 0.5), minf(6.0, d * 0.42)))
	if kind == 1 or kind == 4:
		antenna(g, Vector3(0, h + 0.1, 0), 14.0 + 10.0 * rng.randf(), rng)
	elif kind == 0:
		antenna(g, Vector3(-w * 0.35, h + 0.1, -d * 0.3), 7.0 + 4.0 * rng.randf(), rng)
	elif kind == 2:
		antenna(g, Vector3(w * 0.38, h + 0.1, -d * 0.35), 6.0, rng)
	roof_clutter(g, 0, 0, w, d, h, rng, detail)
	if detail > 0:
		if g.budget_ok(900):
			roof_pipes(g, 0, 0, w, d, h, rng)
		if minf(w, d) > 17.0 and kind != 1 and kind != 4 and g.budget_ok(300):
			roof_helipad(g, 0, 0, w, d, h)
		if (kind == 0 or kind == 3 or kind == 5) and g.budget_ok(250):
			roof_planters(g, 0, 0, w, d, h, rng)
		if (kind == 0 or kind == 3 or kind == 5) and rng.randf() < 0.55 and g.budget_ok(260):
			roof_billboard(g, 0, 0, w, d, h, rng)
	if detail > 0:
		# rooftop laundry + water line, the little human trace
		g.use("metal", Color(0.4, 0.4, 0.38))
		Props.clothesline(g, Vector3(-w * 0.4, h + 0.8, d * 0.3),
			Vector3(-w * 0.15, h + 0.8, d * 0.3), 0.0)
		g.use("neon", Color(1.0, 0.72, 0.38))
		g.box(Vector3(w * 0.28, h + 2.7, d * 0.18), Vector3(0.5, 0.1, 0.1))


# ------------------------------------------------------------ facade kit -----

static func face_frame(w: float, d: float, face: int) -> Dictionary:
	match face:
		0:
			return {"wall": Vector3(0, 0, d * 0.5), "n": Vector3(0, 0, 1), "t": Vector3(1, 0, 0), "span": w}
		1:
			return {"wall": Vector3(w * 0.5, 0, 0), "n": Vector3(1, 0, 0), "t": Vector3(0, 0, -1), "span": d}
		2:
			return {"wall": Vector3(0, 0, -d * 0.5), "n": Vector3(0, 0, -1), "t": Vector3(-1, 0, 0), "span": w}
		_:
			return {"wall": Vector3(-w * 0.5, 0, 0), "n": Vector3(-1, 0, 0), "t": Vector3(0, 0, 1), "span": d}


static func ac_field(g, w: float, d: float, cy: float, floor_h: float, n: int,
		faces: Array, rng: RandomNumberGenerator, glass_col: Color) -> void:
	for i in n:
		var face: int = faces[rng.randi() % faces.size()]
		var f := face_frame(w, d, face)
		var span: float = f["span"]
		var tpos := rng.randf_range(-span * 0.38, span * 0.38)
		var yy := cy + floor_h * float(1 + rng.randi() % 10) + 0.2
		var p: Vector3 = f["wall"] + f["t"] * tpos + Vector3(0, yy, 0)
		Props.ac_unit(g, p, f["n"], rng.randf() < 0.25, glass_col)
		if rng.randf() < 0.35:
			# dripping condensate line
			g.use("metal", Color(0.3, 0.32, 0.32))
			g.tube(p + f["n"] * 0.5 + Vector3(0, 0.4, 0),
				p + f["n"] * 0.5 + Vector3(0, -1.6, 0), 0.025, 4)


static func balcony(g, w: float, d: float, face: int, tpos: float, y: float,
		width: float, depth: float, enclosed: bool, grille: bool,
		rng: RandomNumberGenerator, glass_col: Color) -> void:
	var f := face_frame(w, d, face)
	var wall: Vector3 = f["wall"] + Vector3(0, y, 0)
	var n: Vector3 = f["n"]
	var t: Vector3 = f["t"]
	var c := wall + n * (depth * 0.5) + t * tpos
	# slab + fascia + drip edge
	g.use("concrete", Color(0.46, 0.45, 0.42))
	g.box(c + Vector3(0, -0.09, 0), Vector3(absf(t.x) * width + absf(n.x) * depth,
		0.18, absf(t.z) * width + absf(n.z) * depth))
	g.use("metal", Color(0.3, 0.31, 0.3))
	g.box(c + n * (depth * 0.5) + Vector3(0, -0.2, 0),
		Vector3(absf(t.x) * width + absf(n.x) * 0.1, 0.1, absf(t.z) * width + absf(n.z) * 0.1))
	# side cheeks
	var cheek_off := t * (width * 0.5)
	for s in [-1.0, 1.0]:
		g.box(c + cheek_off * s + Vector3(0, 0.55, 0) - n * depth * 0.1,
			Vector3(absf(t.x) * 0.12 + absf(n.x) * depth * 0.9, 1.1,
				absf(t.z) * 0.12 + absf(n.z) * depth * 0.9))
	if enclosed:
		# sliding glass enclosure, very common in dense residential blocks
		g.use("facade_glass", glass_col)
		g.quad_n(c - t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 1.45, 0),
			c + t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 1.45, 0),
			c + t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 2.35, 0),
			c - t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 2.35, 0), n)
		g.use("metal", Color(0.24, 0.25, 0.26))
		g.box(c + n * (depth * 0.5) + Vector3(0, 2.38, 0),
			Vector3(absf(t.x) * width + absf(n.x) * 0.08, 0.07, absf(t.z) * width + absf(n.z) * 0.08))
	else:
		# parapet + metal handrail + posts
		g.use("facade_b", Color(0.3, 0.31, 0.3))
		g.box(c + n * (depth * 0.5) + Vector3(0, 0.5, 0),
			Vector3(absf(t.x) * width + absf(n.x) * 0.08, 0.95, absf(t.z) * width + absf(n.z) * 0.08))
		g.use("metal", Color(0.36, 0.38, 0.39))
		var a := c - t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 1.02, 0)
		var b := c + t * (width * 0.5) + n * (depth * 0.5) + Vector3(0, 1.02, 0)
		g.tube(a, b, 0.035, 5)
		g.tube(a - Vector3(0, 0.35, 0), b - Vector3(0, 0.35, 0), 0.025, 4)
		for i in 4:
			var p := a.lerp(b, float(i) / 3.0)
			g.box(p - Vector3(0, 0.5, 0), Vector3(0.045, 1.0, 0.045))
	if grille:
		var gc := c + n * (depth * 0.5 - 0.1) + Vector3(0, 1.4, 0)
		Props.guard_grille(g, gc, n, width * 0.82, 1.5)
	# AC unit / potted plant / laundry on the deck
	if rng.randf() < 0.7:
		Props.ac_unit(g, c + n * (depth * 0.42) + t * (width * 0.32) - Vector3(0, 0.1, 0), n,
			false, glass_col)
	if rng.randf() < 0.65:
		g.use("facade_b", Color(0.3, 0.24, 0.19))
		g.cyl(c - t * (width * 0.35) + n * (depth * 0.35) + Vector3(0, 0.02, 0), 0.2, 0.35, 8, true, false)
		g.use("neon", Color(0.62, 0.34, 1.00))
		g.quad_n(c + Vector3(-0.28, 0.37, 0.1) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(0.28, 0.37, -0.1) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(0.28, 1.05, -0.1) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(-0.28, 1.05, 0.1) - t * (width * 0.35) + n * (depth * 0.35), n)
		g.quad_n(c + Vector3(-0.1, 0.37, -0.28) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(0.1, 0.37, 0.28) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(0.1, 1.05, 0.28) - t * (width * 0.35) + n * (depth * 0.35),
			c + Vector3(-0.1, 1.05, -0.28) - t * (width * 0.35) + n * (depth * 0.35), n)
	if rng.randf() < 0.5:
		var a2 := c - t * (width * 0.4) + n * (depth * 0.6) + Vector3(0, 1.9, 0)
		var b2 := c + t * (width * 0.4) + n * (depth * 0.6) + Vector3(0, 1.9, 0)
		Props.clothesline(g, a2, b2, 0.0)


static func pipes(g, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	g.use("metal", Color(0.33, 0.34, 0.33))
	# two corner downpipes with brackets
	for sx in [-1.0, 1.0]:
		var x: float = sx * (w * 0.5 - 0.35)
		var z := d * 0.5 - 0.28
		var a := Vector3(x, 0.2, z)
		var b := Vector3(x, h - 0.4, z)
		g.tube(a, b, 0.09, 7)
		var n := int(h / 6.0)
		for i in n:
			var y := 1.0 + 6.0 * float(i)
			g.box(Vector3(x, y, z + 0.02), Vector3(0.3, 0.08, 0.18))
		# elbow into drain
		g.tube(b, b + Vector3(0, 0.4, 0.35), 0.09, 6)
	# horizontal service runs
	g.use("metal", Color(0.26, 0.27, 0.27))
	for i in 3:
		var y := h * (0.18 + 0.27 * float(i))
		g.tube(Vector3(-w * 0.38, y, d * 0.5 + 0.15), Vector3(w * 0.38, y, d * 0.5 + 0.15), 0.055, 5)
		for k in 5:
			var x := -w * 0.38 + w * 0.76 * float(k) / 4.0
			g.box(Vector3(x, y, d * 0.5 + 0.08), Vector3(0.08, 0.16, 0.14))
	# cable tray on the side face
	g.use("metal", Color(0.22, 0.23, 0.24))
	g.box(Vector3(w * 0.5 + 0.1, h * 0.55, 0), Vector3(0.18, h * 0.7, 0.6))
	g.use("neon", Color(0.9, 0.75, 0.4))
	g.box(Vector3(w * 0.5 + 0.22, h * 0.82, 0), Vector3(0.06, 0.25, 0.4))


static func neon_dressing(g, w: float, d: float, h: float, faces: Array,
		rng: RandomNumberGenerator, neon: Color, detail: int) -> void:
	if detail <= 0:
		return
	# Not every tenement gets a sign: the lower city should read as patchy,
	# improvised signage over a mostly dark concrete canyon.
	if rng.randf() < 0.72:
		var face: int = faces[rng.randi() % faces.size()]
		var f := face_frame(w, d, face)
		var span: float = f["span"]
		var tpos := rng.randf_range(-span * 0.3, span * 0.3)
		var sy := h * rng.randf_range(0.16, 0.52)
		var c := neon * rng.randf_range(0.45, 0.9)
		Props.neon_blade(g, f["wall"] + Vector3(0, sy, 0) + f["t"] * tpos, f["n"],
			0, 4.5 + rng.randf() * 4.5, 1.0, c)
	if rng.randf() < 0.42:
		var face2: int = faces[rng.randi() % faces.size()]
		var f2 := face_frame(w, d, face2)
		var span2: float = f2["span"]
		var p2: Vector3 = f2["wall"] + f2["t"] * rng.randf_range(-span2 * 0.25, span2 * 0.25)
		var glow := Color(0.55, 0.72, 0.72) if rng.randf() < 0.55 else Color(0.85, 0.55, 0.32)
		glow = glow * rng.randf_range(0.5, 0.85)
		Props.billboard(g, p2, f2["n"], h - 14.0 - rng.randf() * 6.0,
			minf(span2 * 0.52, 11.0), 3.8, neon * 0.8, glow)
	if rng.randf() < 0.55:
		var strips := 2 if rng.randf() < 0.45 else 1
		g.use("neon", neon * rng.randf_range(0.4, 0.8))
		for i in strips:
			var sx := -1.0 if i == 0 else 1.0
			var y0 := h * (0.14 + 0.22 * rng.randf())
			var y1 := minf(h - 4.0, y0 + 16.0 + rng.randf() * 18.0)
			g.tube(Vector3(sx * (w * 0.5 + 0.06), y0, d * 0.5 + 0.06),
				Vector3(sx * (w * 0.5 + 0.06), y1, d * 0.5 + 0.06), 0.04, 4)


static func rain_streaks(g, w: float, d: float, h: float, face: int, rng: RandomNumberGenerator,
		count: int) -> void:
	# physical grime runs: thin dark strips 3 cm proud of the wall, never decals
	var f := face_frame(w, d, face)
	var span: float = f["span"]
	for i in count:
		var tpos := rng.randf_range(-span * 0.45, span * 0.45)
		var y0 := rng.randf_range(2.0, maxf(3.0, h * 0.45))
		var length := rng.randf_range(3.0, 14.0)
		var wd := rng.randf_range(0.1, 0.42)
		var p: Vector3 = f["wall"] + f["t"] * tpos + Vector3(0, y0 + length * 0.5, 0) + f["n"] * 0.035
		var col := Color(0.19, 0.18, 0.16) if i % 3 != 0 else Color(0.25, 0.22, 0.17)
		g.use("facade_b", col)
		g.quad_n(p - f["t"] * (wd * 0.5) - Vector3(0, length * 0.5, 0),
			p + f["t"] * (wd * 0.5) - Vector3(0, length * 0.5, 0),
			p + f["t"] * (wd * 0.5) + Vector3(0, length * 0.5, 0),
			p - f["t"] * (wd * 0.5) + Vector3(0, length * 0.5, 0), f["n"])


static func bridge_hooks(g, w: float, d: float, h: float, face: int, detail: int) -> Array:
	var out: Array = []
	if detail <= 0:
		return out
	var f := face_frame(w, d, face)
	var span: float = f["span"]
	var heights := [h * 0.28, h * 0.55, h * 0.78]
	for i in heights.size():
		var yy: float = heights[i]
		if yy < 9.0 or yy > h - 8.0:
			continue
		var tpos := -span * 0.18 + span * 0.36 * float(i)
		var wall: Vector3 = f["wall"] + f["t"] * tpos + Vector3(0, yy, 0)
		Props.bridge_hook(g, wall, f["n"], 0.0, 3.4)
		out.append({"center": wall + f["n"] * 0.9 + Vector3(0, 0.35, 0),
			"size": Vector3(3.4, 0.35, 1.8), "kind": "bridge_hook"})
	return out


# --------------------------------------------------------------- parking -----

static func parking_pod(g, w: float, d: float, y: float, face: int, pod_w: float,
		detail: int, rng: RandomNumberGenerator, light: bool) -> Dictionary:
	var f := face_frame(w, d, face)
	var wall: Vector3 = f["wall"]
	var n: Vector3 = f["n"]
	var t: Vector3 = f["t"]
	var depth := 4.4
	var pod_h := 3.15
	var base := wall + Vector3(0, y, 0)
	var mid := base + n * (depth * 0.5)
	# floor + ceiling slabs (the deck is genuinely open, not a painted band)
	g.use("ground_wet", Color(0.13, 0.15, 0.17))
	g.box(mid + Vector3(0, 0.14, 0), Vector3(absf(t.x) * pod_w + absf(n.x) * depth,
		0.28, absf(t.z) * pod_w + absf(n.z) * depth))
	g.use("concrete", Color(0.42, 0.41, 0.38))
	g.box(mid + Vector3(0, pod_h - 0.14, 0), Vector3(absf(t.x) * pod_w + absf(n.x) * depth,
		0.28, absf(t.z) * pod_w + absf(n.z) * depth))
	# side walls
	for s in [-1.0, 1.0]:
		var c: Vector3 = base + t * (pod_w * 0.5 * s) + n * (depth * 0.5)
		g.use("concrete", Color(0.38, 0.37, 0.35))
		g.box(c + Vector3(0, pod_h * 0.5, 0),
			Vector3(absf(t.x) * 0.35 + absf(n.x) * depth, pod_h, absf(t.z) * 0.35 + absf(n.z) * depth))
	# perimeter columns
	g.use("concrete", Color(0.46, 0.45, 0.42))
	var cols := maxi(2, int(pod_w / 4.2) + 1)
	for i in cols:
		var off := -pod_w * 0.5 + pod_w * float(i) / float(cols - 1)
		var c := base + t * off + n * (depth - 0.35)
		g.box(c + Vector3(0, pod_h * 0.5, 0), Vector3(0.48, pod_h, 0.48))
		g.use("neon", Color(1.0, 0.82, 0.55))
		g.box(c + n * 0.26 + Vector3(0, 2.2, 0),
			Vector3(absf(t.x) * 0.22 + absf(n.x) * 0.04, 0.09, absf(t.z) * 0.22 + absf(n.z) * 0.04))
		g.use("concrete", Color(0.46, 0.45, 0.42))
	# open-edge parapet + handrail
	g.use("concrete", Color(0.36, 0.35, 0.33))
	g.box(base + n * depth + Vector3(0, 0.42, 0),
		Vector3(absf(t.x) * pod_w + absf(n.x) * 0.22, 0.56, absf(t.z) * pod_w + absf(n.z) * 0.22))
	g.use("metal", Color(0.34, 0.36, 0.38))
	var ra := base + n * (depth - 0.02) - t * (pod_w * 0.5) + Vector3(0, 1.0, 0)
	var rb := base + n * (depth - 0.02) + t * (pod_w * 0.5) + Vector3(0, 1.0, 0)
	g.tube(ra, rb, 0.04, 5)
	for i in 5:
		var p := ra.lerp(rb, float(i) / 4.0)
		g.tube(p, p - Vector3(0, 0.55, 0), 0.026, 4)
	# dark inner wall dressing (not an ad panel: this is a parking deck)
	g.use("concrete", Color(0.13, 0.12, 0.11))
	g.quad_n(base - t * (pod_w * 0.5) + Vector3(0, 0.3, 0) + n * 0.035,
		base + t * (pod_w * 0.5) + Vector3(0, 0.3, 0) + n * 0.035,
		base + t * (pod_w * 0.5) + Vector3(0, 2.75, 0) + n * 0.035,
		base - t * (pod_w * 0.5) + Vector3(0, 2.75, 0) + n * 0.035, n)
	# service door, level sign, fire cabinet
	var door_c := base + n * 0.06 + t * (-pod_w * 0.32) + Vector3(0, 1.0, 0)
	g.use("metal", Color(0.2, 0.21, 0.22))
	g.quad_n(door_c - t * 0.55 - Vector3(0, 1.0, 0), door_c + t * 0.55 - Vector3(0, 1.0, 0),
		door_c + t * 0.55 + Vector3(0, 1.2, 0), door_c - t * 0.55 + Vector3(0, 1.2, 0), n)
	g.use("neon", Color(0.95, 0.9, 0.75))
	g.box(door_c + Vector3(0, 1.45, 0) + n * 0.08, Vector3(1.0, 0.09, 0.06))
	g.use("billboard_frame", Color(0.1, 0.11, 0.12))
	g.box(base + n * 0.05 + t * (pod_w * 0.28) + Vector3(0, 1.9, 0), Vector3(0.8, 0.9, 0.08))
	g.use("neon", Color(0.2, 0.95, 1.0))
	g.box(base + n * 0.1 + t * (pod_w * 0.28) + Vector3(0, 1.9, 0), Vector3(0.42, 0.55, 0.02))
	# ceiling light strip (warm white) + optional real light
	g.use("neon", Color(1.0, 0.84, 0.62))
	g.box(mid + Vector3(0, pod_h - 0.3, 0) + n * 0.4,
		Vector3(absf(t.x) * pod_w * 0.55 + absf(n.x) * 0.16, 0.1, absf(t.z) * pod_w * 0.55 + absf(n.z) * 0.16))
	g.use("billboard_frame", Color(0.12, 0.13, 0.14))
	g.box(mid + Vector3(0, pod_h - 0.26, 0) + n * 0.4,
		Vector3(absf(t.x) * pod_w * 0.6 + absf(n.x) * 0.24, 0.12, absf(t.z) * pod_w * 0.6 + absf(n.z) * 0.24))
	# parked hover cars, nose-in
	var car_cols := [Color(0.3, 0.32, 0.35), Color(0.36, 0.3, 0.28), Color(0.24, 0.3, 0.32),
		Color(0.4, 0.38, 0.32), Color(0.28, 0.26, 0.3)]
	var nc := 2
	if pod_w > 15.0:
		nc = 3
	if detail <= 0:
		nc = 0
	var yaw := atan2(-n.z, -n.x)
	for i in nc:
		var off := -pod_w * 0.28 + pod_w * 0.28 * float(i)
		var p := base + t * off + n * 2.15 + Vector3(0, 0.28, 0)
		Props.parked_car(g, p, yaw, car_cols[(i + int(y * 0.37)) % car_cols.size()], i, Color(0.3, 0.4, 0.46))
	# clutter
	if detail > 0:
		Props.crate(g, base + t * (pod_w * 0.4) + n * 3.7 + Vector3(0, 0.28, 0), 0.65)
		Props.barrel(g, base + t * (pod_w * 0.46) + n * 1.0 + Vector3(0, 0.28, 0))
	# actual lamp (one per building, promoted by the caller)
	var lamp_pos := mid + Vector3(0, pod_h - 0.7, 0)
	return {"lamp": lamp_pos, "platform": {"center": mid + Vector3(0, 0.28, 0),
		"size": Vector3(absf(t.x) * pod_w + absf(n.x) * depth, 0.34,
			absf(t.z) * pod_w + absf(n.z) * depth), "kind": "parking_deck"}}


static func pod_ramp(g, w: float, d: float, face: int, pod_w: float,
		y0: float, y1: float, rng: RandomNumberGenerator) -> void:
	var f := face_frame(w, d, face)
	var wall: Vector3 = f["wall"]
	var n: Vector3 = f["n"]
	var t: Vector3 = f["t"]
	var a := wall + n * 3.9 + t * (pod_w * 0.5 - 1.0) + Vector3(0, y0 + 0.3, 0)
	var b := a + t * (-9.0) + n * (-1.6) + Vector3(0, y1 - y0, 0)
	sloped_slab(g, a, b, 2.8, 0.22)
	# rails both sides
	g.use("metal", Color(0.34, 0.36, 0.38))
	var side := Vector3(-t.z, 0, t.x).normalized()
	for s in [-1.0, 1.0]:
		rail_along(g, a + side * (1.35 * s) + Vector3(0, 0.15, 0),
			b + side * (1.35 * s) + Vector3(0, 0.15, 0), 1.0)
	# support legs
	g.use("metal", Color(0.3, 0.31, 0.32))
	for i in 3:
		var f0 := 0.25 + 0.25 * float(i)
		var p := a.lerp(b, f0)
		var ground := Vector3(p.x, 0.1, p.z)
		if p.y - ground.y > 2.0:
			g.tube(ground, p - Vector3(0, 0.35, 0), 0.13, 6)
	# tyre-stop hazard strip
	g.use("neon", Color(1.0, 0.6, 0.08))
	g.box(b + Vector3(0, 0.05, 0), Vector3(absf(t.x) * 2.8 + absf(n.x) * 0.3, 0.08, absf(t.z) * 2.8 + absf(n.z) * 0.3))


static func sloped_slab(g, a: Vector3, b: Vector3, width: float, thickness: float) -> void:
	var d := b - a
	var hdir := Vector3(-d.z, 0, d.x)
	if hdir.length_squared() < 1e-8:
		hdir = Vector3.RIGHT
	hdir = hdir.normalized()
	var side := hdir * (width * 0.5)
	var nrm := hdir.cross(d).normalized()
	if nrm.y < 0.0:
		nrm = -nrm
	var down := Vector3(0, -thickness, 0)
	# top + bottom
	g.quad_n(a - side, b - side, b + side, a + side, nrm)
	g.quad_n(a - side + down, b - side + down, b + side + down, a + side + down, -nrm)
	# sides
	var dn := (b - a).normalized().cross(nrm).normalized()
	for s in [-1.0, 1.0]:
		var off: Vector3 = side * s
		var nn: Vector3 = (dn * s).normalized()
		if nn.y < 0.0:
			nn = -nn
		g.quad_n(a + off, b + off, b + off + down, a + off + down, nn)
	g.quad_n(a - side, a + side, a + side + down, a - side + down, -d.normalized())
	g.quad_n(b - side, b + side, b + side + down, b - side + down, d.normalized())
	# edge fascia bright trim
	g.use("metal", Color(0.42, 0.44, 0.45))
	g.tube(a - side, b - side, 0.035, 4)
	g.tube(a + side, b + side, 0.035, 4)


static func rail_along(g, a: Vector3, b: Vector3, height: float) -> void:
	var l := (b - a).length()
	if l < 0.2:
		return
	g.tube(a + Vector3(0, height, 0), b + Vector3(0, height, 0), 0.04, 5)
	var posts := maxi(2, int(l / 2.2) + 1)
	for i in posts:
		var p := a.lerp(b, float(i) / float(posts - 1))
		g.boxb(p, Vector3(0.055, height, 0.055))
	g.tube(a + Vector3(0, height * 0.55, 0), b + Vector3(0, height * 0.55, 0), 0.025, 4)


## Stack of parking decks on one facade.  Returns {lights, platforms}.
static func parking_pods(g, w: float, d: float, h: float, face: int, floor_h: float,
		detail: int, rng: RandomNumberGenerator, max_pods: int = 6,
		start_y: float = 12.0) -> Dictionary:
	var out := {"lights": [], "platforms": []}
	var step := floor_h * 4.0
	var y := start_y
	var i := 0
	var last_y := -1.0
	var max_y := h - 13.0
	var pod_w := minf((w if face % 2 == 0 else d) * 0.68, 30.0)
	if pod_w < 7.0:
		return out
	while i < max_pods and y < max_y:
		var pod := parking_pod(g, w, d, y, face, pod_w, detail, rng, false)
		out["platforms"].append(pod["platform"])
		if i == 0:
			# warm white functional light at the lowest deck only
			out["lights"].append({"pos": pod["lamp"], "color": Color(1.0, 0.84, 0.62),
				"energy": 1.8, "range": 11.0})
		if detail > 0 and last_y > 0.0 and i <= 2:
			pod_ramp(g, w, d, face, pod_w, last_y, y, rng)
		last_y = y
		y += step
		i += 1
	if detail > 0:
		# P blade sign at the first deck
		var f := face_frame(w, d, face)
		Props.neon_blade(g, f["wall"] + Vector3(0, 13.5, 0) + f["t"] * (pod_w * 0.5 + 1.0),
			f["n"], 0.0, 3.2, 0.95, Color(0.4, 0.68, 0.72))
	return out


static func parking_pods_far(g, w: float, d: float, h: float, face: int, floor_h: float,
		max_pods: int = 6) -> void:
	var f := face_frame(w, d, face)
	var step := floor_h * 4.0
	var y := 12.0
	var pod_w := minf((w if face % 2 == 0 else d) * 0.68, 30.0)
	g.use("billboard_frame", Color(0.16, 0.17, 0.18))
	var i := 0
	while i < max_pods and y < h - 13.0:
		var c: Vector3 = f["wall"] + Vector3(0, y + 1.4, 0) + f["n"] * 0.08
		g.box(c, Vector3(absf(f["t"].x) * pod_w + absf(f["n"].x) * 0.16, 2.8,
			absf(f["t"].z) * pod_w + absf(f["n"].z) * 0.16))
		y += step
		i += 1


## Cyber-commercial street layer.  Lower-city blocks are not dormitories: the
## first 40 m carry stacked shop signs, media panels, banners, vending machines,
## delivery scooters and food carts.  Density and placement vary by style/seed,
## and every colour is low-saturation + randomly dimmed.
static func commercial_dressing(g, w: float, d: float, y_max: float, roof_h: float,
		style: int, rng: RandomNumberGenerator, pal: Dictionary, detail: int) -> void:
	if detail <= 0:
		return
	var f := face_frame(w, d, 0)
	var span: float = f["span"]
	var wall: Vector3 = f["wall"]
	var n: Vector3 = f["n"]
	var t: Vector3 = f["t"]
	var cols := [Color(0.82, 0.62, 0.3), Color(0.42, 0.62, 0.62),
		Color(0.62, 0.34, 0.48), Color(0.78, 0.72, 0.58),
		Color(0.58, 0.3, 0.27), Color(0.4, 0.58, 0.45)]
	var cyl := func() -> Color:
		var c: Color = cols[rng.randi() % cols.size()]
		return c * rng.randf_range(0.35, 0.85)

	# ---- ground / 0-4 m: vending, delivery scooter, street food
	if span > 11.0 and g.budget_ok(420):
		var vx := -span * 0.36
		Props.vending_machine(g, Vector3(vx, 0, d * 0.5 + 0.55), n, cyl.call())
		Props.vending_machine(g, Vector3(span * 0.34, 0, d * 0.5 + 0.55), n, cyl.call())
		if style != 2:
			Props.scooter(g, Vector3(span * 0.43, 0, d * 0.5 + 1.5), -0.4, Color(0.3, 0.3, 0.28))
		if style == 0 or style == 3 or style == 5:
			Props.food_cart(g, Vector3(-span * 0.12, 0, d * 0.5 + 2.1), n)

	# ---- shop blades at 5-14 m
	var blades := 2
	if style == 1 or style == 5:
		blades = 3
	elif style == 3:
		blades = 4
	for i in blades:
		if not g.budget_ok(220):
			break
		var tp := -span * 0.4 + span * 0.8 * (float(i) + 0.4) / float(blades)
		var yy := 4.6 + rng.randf() * maxf(1.0, minf(10.0, y_max - 8.0))
		Props.neon_blade(g, wall + Vector3(0, yy, 0) + t * tp, n, 0,
			2.4 + rng.randf() * 3.0, 0.8 + rng.randf() * 0.5, cyl.call())

	# ---- horizontal shop bands at 5 m / 8.5 m
	for i in 2:
		if not g.budget_ok(190):
			break
		var yy := 5.0 + 3.4 * float(i)
		if yy > y_max - 2.0:
			break
		Props.billboard(g, wall + t * rng.randf_range(-span * 0.3, span * 0.3), n, yy,
			minf(span * 0.28, 5.6), 1.3, cyl.call(), cyl.call())

	# ---- media panel at 10-18 m
	if y_max > 18.0 and g.budget_ok(260):
		Props.media_panel(g, wall + t * rng.randf_range(-span * 0.22, span * 0.22), n,
			rng.randf_range(9.0, 13.0), minf(span * 0.34, 6.4),
			rng.randf_range(2.2, 3.2), int(rng.randi()))

	# ---- large vertical banner at 16-30 m
	if y_max > 26.0 and g.budget_ok(280):
		Props.vertical_banner(g, wall + t * rng.randf_range(-span * 0.34, span * 0.34), n,
			rng.randf_range(14.0, 22.0), rng.randf_range(7.0, 11.0),
			1.6 + rng.randf() * 0.6, cyl.call())

	# ---- sky sign at 24-36 m
	if y_max > 32.0 and g.budget_ok(220):
		Props.billboard(g, wall + t * rng.randf_range(-span * 0.3, span * 0.3), n,
			rng.randf_range(24.0, 30.0), minf(span * 0.4, 7.6), 1.7,
			cyl.call(), cyl.call())

	# ---- vertical pipe light on the side
	if g.budget_ok(120):
		var pf := face_frame(w, d, 1)
		Props.pipe_light(g, pf["wall"] + pf["t"] * rng.randf_range(-d * 0.3, d * 0.3),
			minf(y_max - 2.0, 20.0), pf["n"], cyl.call())

	# ---- a short "data flow" chain of neon cells at 6-12 m
	if g.budget_ok(120):
		for i in 5:
			g.use("neon", cyl.call())
			g.box(wall + t * (span * 0.22) + Vector3(0, 6.2 + 1.1 * float(i), 0) + n * 0.12,
				Vector3(0.22, 0.6, 0.05))

	# ---- rooftop advertising light boxes (1-2 per building)
	var boxes := 2 if style != 2 else 1
	for i in boxes:
		if not g.budget_ok(140):
			break
		var bx := -w * 0.24 + w * 0.28 * float(i)
		Props.light_box(g, Vector3(bx, roof_h + 0.2, d * 0.22), 1.7, 1.15, 0.42, cyl.call())


# ------------------------------------------------ V4 Industrial Furnace Kit --

static func v4_buttress_ribs(g, w: float, d: float, h1: float, col: Color) -> void:
	if not g.budget_ok(160):
		return
	var bh := minf(h1 * 0.52, 34.0)
	g.use("concrete", col.darkened(0.06))
	for sx in [-0.36, 0.36]:
		for sz in [-1.0, 1.0]:
			g.box(Vector3(w * float(sx), bh * 0.5, float(sz) * (d * 0.5 + 0.42)),
				Vector3(1.55, bh, 0.95))
	g.use("metal", Color(0.22, 0.24, 0.28))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			g.box(Vector3(float(sx) * (w * 0.5 + 0.16), h1 * 0.5, float(sz) * (d * 0.5 + 0.16)),
				Vector3(0.68, h1 - 1.0, 0.68))


static func v4_furnace_grille(g, w: float, d: float, y_base: float, rng: RandomNumberGenerator) -> void:
	if w < 14.0 or not g.budget_ok(220):
		return
	var gw := minf(w * 0.48, 13.5)
	var gh := 2.5
	var gz := -d * 0.5 - 0.08
	# Dark armor housing + glowing molten-orange blast-furnace core + heavy black-iron bars!
	g.use("metal", Color(0.18, 0.20, 0.24))
	g.box(Vector3(0.0, y_base + gh * 0.5, gz), Vector3(gw + 0.9, gh + 0.6, 0.42))
	g.use("neon", Color(1.00, 0.46, 0.12))
	g.box(Vector3(0.0, y_base + gh * 0.5, gz - 0.12), Vector3(gw, gh, 0.22))
	g.use("metal", Color(0.20, 0.22, 0.26))
	var n_bars := maxi(4, int(gw / 1.35))
	for i in n_bars:
		var bx := -gw * 0.47 + gw * 0.94 * float(i) / float(maxi(1, n_bars - 1))
		g.box(Vector3(bx, y_base + gh * 0.5, gz - 0.24), Vector3(0.22, gh + 0.2, 0.18))
	for li in 3:
		var ly := y_base + gh * (0.22 + 0.28 * float(li))
		g.box(Vector3(0.0, ly, gz - 0.22), Vector3(gw + 0.2, 0.12, 0.22))


static func v4_cooling_tower(g, base: Vector3, radius: float, height: float) -> void:
	if radius < 2.4 or not g.budget_ok(240):
		return
	# Authentic V4 3-stage waisted hyperbolic concrete geothermal cooling tower!
	var h0 := height * 0.46
	var h1 := height * 0.32
	var h2 := height * 0.22
	g.use("concrete", Color(0.50, 0.49, 0.52))
	g.cyl(base, radius, h0, 12, true, false)
	g.use("concrete", Color(0.46, 0.45, 0.48))
	g.cyl(base + Vector3(0, h0, 0), radius * 0.76, h1, 12, true, false)
	g.use("concrete", Color(0.52, 0.51, 0.54))
	g.cyl(base + Vector3(0, h0 + h1, 0), radius * 0.88, h2, 12, false, false)
	# Black-iron tension rings + molten-orange geothermal throat glow!
	g.use("metal", Color(0.22, 0.24, 0.28))
	g.cyl(base + Vector3(0, h0 - 0.2, 0), radius * 0.92, 0.38, 12, false, false)
	g.cyl(base + Vector3(0, height - 0.35, 0), radius * 0.92, 0.42, 12, false, false)
	g.use("neon", Color(1.00, 0.46, 0.12))
	g.disc(base + Vector3(0, height - 0.25, 0), Vector3.UP, radius * 0.82, 12)
	g.cyl(base + Vector3(0, height - 0.55, 0), radius * 0.90, 0.26, 12, false, false)


static func v4_twin_smokestacks(g, base: Vector3, spacing: float, radius: float, height: float) -> void:
	if not g.budget_ok(240):
		return
	var half_s := spacing * 0.5
	for sx in [-1.0, 1.0]:
		var p := base + Vector3(float(sx) * half_s, 0.0, 0.0)
		g.use("concrete", Color(0.44, 0.43, 0.46))
		g.cyl(p, radius * 1.32, height * 0.18, 10, true, false)
		g.use("metal", Color(0.23, 0.25, 0.29))
		g.cyl(p + Vector3(0, height * 0.16, 0), radius, height * 0.84, 10, false, false)
		for rf in [0.45, 0.75, 0.95]:
			g.cyl(p + Vector3(0, height * float(rf), 0), radius * 1.16, 0.32, 10, false, false)
		g.use("neon", Color(1.00, 0.48, 0.14))
		g.cyl(p + Vector3(0, height - 0.45, 0), radius * 1.06, 0.32, 10, true, false)
		g.use("neon", Color(1.00, 0.16, 0.20))
		g.box(p + Vector3(0, height + 0.35, 0), Vector3(0.42, 0.42, 0.42))
	# Cross-braced steel tie frame between twin stacks
	g.use("metal", Color(0.26, 0.28, 0.32))
	for yf in [0.42, 0.72]:
		var yy := base.y + height * float(yf)
		g.box(Vector3(base.x, yy, base.z), Vector3(spacing, 0.28, 0.32))
	g.tube(base + Vector3(-half_s, height * 0.42, 0), base + Vector3(half_s, height * 0.72, 0), 0.10, 5)
	g.tube(base + Vector3(half_s, height * 0.42, 0), base + Vector3(-half_s, height * 0.72, 0), 0.10, 5)


static func v4_radome_turret(g, base: Vector3, radius: float) -> void:
	if radius < 1.8 or not g.budget_ok(200):
		return
	g.use("concrete", Color(0.46, 0.45, 0.48))
	g.cyl(base, radius * 1.05, radius * 0.52, 10, true, false)
	g.use("metal", Color(0.24, 0.26, 0.30))
	g.cyl(base + Vector3(0, radius * 0.50, 0), radius * 1.12, 0.32, 10, true, false)
	g.use("concrete", Color(0.60, 0.61, 0.65))
	g.sphere(base + Vector3(0, radius * 0.88, 0), radius * 0.88, 5, 10)
	g.use("metal", Color(0.22, 0.24, 0.28))
	g.cyl(base + Vector3(0, radius * 0.86, 0), radius * 0.92, 0.18, 10, false, false)
	g.tube(base + Vector3(0, radius * 1.72, 0), base + Vector3(0, radius * 2.55, 0), 0.10, 5)
	g.use("neon", Color(1.00, 0.18, 0.22))
	g.box(base + Vector3(0, radius * 2.62, 0), Vector3(0.38, 0.38, 0.38))
