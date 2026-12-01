extends RefCounted
## Placeholder archetype used when src/city/lower/lower_archetypes.gd or
## src/city/upper/upper_archetypes.gd is missing (or returns nothing).
##
## Generic near-future towers: podium + tapered shaft + roof clutter, metre-UV
## boxes, shader facades, neon storefront strips and occasional rooftop
## billboards.  Background massing, not the hero route buildings.
##
## Geometry is accumulated in city_geo.Geo buckets per material so a building
## emits ~4 meshes instead of ~40.  All coordinates are metres.

const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const IDENTITY := Transform3D.IDENTITY
const NEON_COLORS := [
	Color(0.16, 0.48, 1.00),   # electric sapphire blue
	Color(0.50, 0.20, 1.00),   # royal violet
	Color(0.36, 0.26, 1.00),   # indigo violet
	Color(0.58, 0.74, 1.00),   # ice periwinkle
	Color(0.24, 0.42, 0.98),   # deep cobalt
]


static func build_lot(lot: Dictionary, detail: int, _mats: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(lot.get("seed", 1))
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var height: float = lot["height"]
	var style := int(lot.get("style", 0))
	var zone := String(lot.get("zone", "lower"))
	var geos := {}
	var facade := _facade_key(style)
	var warm: Color = NEON_COLORS[rng.randi() % NEON_COLORS.size()]
	var podium_h := clampf(height * rng.randf_range(0.08, 0.16), 4.5, 22.0)
	var podium_fp := fp * rng.randf_range(1.02, 1.10)
	# street-level plinth
	_b(geos, Vector3(podium_fp.x, podium_h, podium_fp.y), c + Vector3(0, podium_h * 0.5, 0), "metal", Color(0.55, 0.58, 0.62))
	_b(geos, Vector3(podium_fp.x + 1.2, 0.35, podium_fp.y + 1.2), c + Vector3(0, 0.175, 0), "concrete", Color(0.32, 0.34, 0.37))

	var tiers := 1
	if detail == 1:
		if height > 260.0:
			tiers = 4
		elif height > 120.0:
			tiers = 3
		elif height > 55.0:
			tiers = 2
	var top := Vector3(c.x, podium_h, c.z)
	var fp_cur := fp * 0.96
	var rem := height - podium_h
	var weights: Array[float] = []
	var wsum := 0.0
	for i in tiers:
		var w := rng.randf_range(0.75, 1.25)
		weights.append(w)
		wsum += w
	for i in tiers:
		var th := rem * weights[i] / wsum
		if th < 2.0:
			continue
		var shrink := 1.0 if i == 0 else rng.randf_range(0.82, 0.96)
		var tier_fp := Vector2(fp_cur.x * shrink, fp_cur.y * shrink)
		var y0 := top.y
		_b(geos, Vector3(tier_fp.x, th, tier_fp.y), Vector3(top.x, y0 + th * 0.5, top.z), facade)
		if detail == 1 and i < tiers - 1:
			_b(geos, Vector3(tier_fp.x + 0.7, 0.55, tier_fp.y + 0.7), Vector3(top.x, y0 + th, top.z), "concrete")
		if detail == 1 and (facade == "facade_glass" or style == 1):
			var nx := maxi(2, int(tier_fp.x / 5.5))
			for k in nx:
				var x := top.x - tier_fp.x * 0.5 + (float(k) + 0.5) * tier_fp.x / float(nx)
				_b(geos, Vector3(0.28, th, 0.34), Vector3(x, y0 + th * 0.5, top.z + tier_fp.y * 0.5 + 0.08), "metal")
				_b(geos, Vector3(0.28, th, 0.34), Vector3(x, y0 + th * 0.5, top.z - tier_fp.y * 0.5 - 0.08), "metal")
		top = Vector3(top.x, y0 + th, top.z)
		fp_cur = tier_fp
	var roof_y := top.y
	var roof_fp := Vector2(fp_cur.x, fp_cur.y)
	_b(geos, Vector3(roof_fp.x + 0.8, 0.45, roof_fp.y + 0.8), Vector3(c.x, roof_y + 0.22, c.z), "roof")
	if detail == 1:
		var pt := 0.45
		var ph := 0.9
		for side in 4:
			var sx := roof_fp.x + 0.7 if side < 2 else pt
			var sz := roof_fp.y + 0.7 if side >= 2 else pt
			var off := Vector3(0, roof_y + 0.65, (roof_fp.y * 0.5 + 0.35) * (1 if side == 2 else -1)) if side < 2 else Vector3((roof_fp.x * 0.5 + 0.35) * (1 if side == 3 else -1), roof_y + 0.65, 0)
			_b(geos, Vector3(sx, ph, sz), Vector3(c.x, 0, c.z) + off, "concrete")
		_roof_clutter(geos, rng, Vector3(c.x, roof_y, c.z), roof_fp, style, zone, warm)
		_facade_detail(geos, rng, c, fp, podium_h, height, facade, style, warm)
		_street_shop(geos, rng, c, fp, podium_h, warm)
	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if g.is_empty():
			continue
		parts.append({"mesh": g.build(), "xf": IDENTITY, "mat": mat})
	return {"parts": parts, "platforms": [], "lights": []}


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]


static func _b(geos: Dictionary, size: Vector3, pos: Vector3, mat: String,
		tint := Color.WHITE, yaw := 0.0) -> void:
	_geo(geos, mat).add_box(size, pos, yaw, tint)


static func _massing_extra(geos: Dictionary, rng: RandomNumberGenerator, lot: Dictionary,
		facade: String, podium_h: float, roof_y: float, warm: Color) -> void:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var style := int(lot["style"])
	var fg: Geo = _geo(geos, facade)
	match style:
		2:
			# chamfered / columned corners
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					_geo(geos, "metal").add_box(Vector3(0.55, h - 3.0, 0.55),
						c + Vector3(sx * fp.x * 0.5, (h - 3.0) * 0.5 + 1.5, sz * fp.y * 0.5),
						0.0, Color(0.32, 0.35, 0.39))
		3:
			# L-shaped wing
			var wing := Vector3(fp.x * 0.42, h * 0.72, fp.y * 0.52)
			fg.add_box(wing, c + Vector3(fp.x * 0.30, h * 0.36 + podium_h * 0.3, -fp.y * 0.22))
			_geo(geos, "roof").add_box(Vector3(wing.x, 0.5, wing.z),
				c + Vector3(fp.x * 0.30, h * 0.72 + podium_h * 0.3, -fp.y * 0.22))
		4:
			# twin tower
			var tw := Vector3(fp.x * 0.30, h * 0.88, fp.y * 0.40)
			fg.add_box(tw, c + Vector3(fp.x * 0.27, h * 0.44, fp.y * 0.16))
			_geo(geos, "roof").add_box(Vector3(tw.x, 0.6, tw.z), c + Vector3(fp.x * 0.27, h * 0.88, fp.y * 0.16))
			# bridge between twins
			_geo(geos, "metal").add_box(Vector3(fp.x * 0.34, 1.0, 3.2),
				c + Vector3(fp.x * 0.27, h * 0.55, fp.y * 0.16))
		5:
			# slab + vertical core
			fg.add_box(Vector3(fp.x * 0.52, h * 0.92, fp.y * 0.28),
				c + Vector3(-fp.x * 0.18, h * 0.46, -fp.y * 0.28))
			_geo(geos, "roof").add_box(Vector3(fp.x * 0.52, 0.5, fp.y * 0.28),
				c + Vector3(-fp.x * 0.18, h * 0.92, -fp.y * 0.28))
		6:
			# round tower
			var rr := minf(fp.x, fp.y) * 0.30
			fg.add_cylinder(rr, h * 0.94, 18, c + Vector3(fp.x * 0.16, podium_h * 0.3, fp.y * 0.14))
			_geo(geos, "roof").add_cylinder(rr * 1.06, 1.0, 18, c + Vector3(fp.x * 0.16, podium_h * 0.3 + h * 0.94, fp.y * 0.14))
			_geo(geos, "metal").add_cylinder(rr * 0.18, 10.0, 6, c + Vector3(fp.x * 0.16, podium_h * 0.3 + h * 0.94, fp.y * 0.14))
		7:
			# tapered crown + spire
			var pm := Kit.prism(Vector3(fp.x * 0.66, h * 0.10, fp.y * 0.66), Vector2(0.55, 0.55),
				Transform3D(Basis(), c + Vector3(0, roof_y + h * 0.05, 0)))
			fg.add_mesh(pm)
			_geo(geos, "metal").add_box(Vector3(0.4, h * 0.16, 0.4), c + Vector3(0, roof_y + h * 0.14, 0))
			_geo(geos, "neon").add_box(Vector3(0.6, 0.6, 0.6), c + Vector3(0, roof_y + h * 0.22, 0), 0.0, warm)
		_:
			# vertical fins / horizontal band family
			if rng.randf() < 0.5:
				var n := maxi(3, int(fp.x / 4.0))
				for i in n:
					var x := c.x - fp.x * 0.5 + (float(i) + 0.5) * fp.x / float(n)
					_geo(geos, "metal").add_box(Vector3(0.22, h - 4.0, 0.30),
						Vector3(x, (h - 4.0) * 0.5 + 2.0, c.z + fp.y * 0.5 + 0.08))
			else:
				var yy := 12.0
				while yy < h - 6.0:
					_geo(geos, "concrete").add_box(Vector3(fp.x + 0.7, 0.28, 0.55),
						Vector3(c.x, yy, c.z + fp.y * 0.5 + 0.25))
					yy += rng.randf_range(5.0, 9.0)


static func _facade_key(style: int) -> String:
	if style == 1 or style == 7:
		return "facade_glass"
	if style == 3 or style == 4 or style == 6:
		return "facade_b"
	return "facade_a"


static func _roof_clutter(geos: Dictionary, rng: RandomNumberGenerator, c: Vector3,
		fp: Vector2, style: int, zone: String, warm: Color) -> void:
	var n := rng.randi_range(2, 6)
	for i in n:
		var sz := Vector3(rng.randf_range(1.4, 4.2), rng.randf_range(1.0, 2.8), rng.randf_range(1.4, 4.2))
		var p := c + Vector3(
			rng.randf_range(-fp.x * 0.36, fp.x * 0.36),
			0.5 + sz.y * 0.5,
			rng.randf_range(-fp.y * 0.36, fp.y * 0.36))
		_b(geos, sz, p, "metal" if rng.randf() < 0.7 else "concrete")
	for i in rng.randi_range(1, 3):
		var p := c + Vector3(rng.randf_range(-fp.x * 0.38, fp.x * 0.38), 0.9,
			rng.randf_range(-fp.y * 0.38, fp.y * 0.38))
		_geo(geos, "metal").add_cylinder(0.35, 1.8, 10, p)
	if rng.randf() < 0.65:
		var ah := rng.randf_range(7.0, 26.0)
		var p := c + Vector3(rng.randf_range(-fp.x * 0.25, fp.x * 0.25), 0.6,
			rng.randf_range(-fp.y * 0.25, fp.y * 0.25))
		_geo(geos, "metal").add_cylinder(0.11, ah, 6, p)
		_b(geos, Vector3(0.32, 0.32, 0.32), p + Vector3(0, ah, 0), "neon", Color(0.88, 0.28, 0.16))
	if style == 6 and zone == "lower" and rng.randf() < 0.55:
		var p := c + Vector3(rng.randf_range(-fp.x * 0.25, fp.x * 0.25), 4.0,
			rng.randf_range(-fp.y * 0.25, fp.y * 0.25))
		_geo(geos, "metal").add_cylinder(2.6, 5.0, 12, p)
		for k in 4:
			var a := TAU * float(k) / 4.0
			var lp := p + Vector3(cos(a) * 2.0, -2.0, sin(a) * 2.0)
			_b(geos, Vector3(0.28, 4.0, 0.28), lp, "metal")
	# roof billboard
	if zone == "upper" and rng.randf() < 0.24:
		var bw := rng.randf_range(9.0, 17.0)
		var bh := rng.randf_range(4.0, 7.5)
		var by := rng.randf_range(4.0, 9.0)
		var face := rng.randi() % 4
		var yaw := 0.0
		var off := Vector3(0, 0, fp.y * 0.5)
		if face == 1: yaw = PI; off = Vector3(0, 0, -fp.y * 0.5)
		elif face == 2: yaw = PI * 0.5; off = Vector3(fp.x * 0.5, 0, 0)
		elif face == 3: yaw = -PI * 0.5; off = Vector3(-fp.x * 0.5, 0, 0)
		var base := c + off
		var b := Basis(Vector3.UP, yaw)
		_b(geos, Vector3(bw + 1.0, bh + 1.0, 0.7), base + Vector3(0, by, 0), "billboard_frame", Color.WHITE, yaw)
		_geo(geos, "billboard_frame").add_billboard(Vector2(bw, bh), base + b * Vector3(0, by, 0.42), yaw, warm)
		for side in 2:
			_b(geos, Vector3(bw + 0.4, 0.12, 0.12),
				base + b * Vector3(0, by + (bh * 0.5 + 0.35) * (1 if side == 0 else -1), 0.48),
				"neon", warm, yaw)
	if rng.randf() < 0.5:
		_b(geos, Vector3(fp.x + 0.4, 0.10, 0.10), c + Vector3(0, 1.6, fp.y * 0.5), "metal")
		_b(geos, Vector3(fp.x + 0.4, 0.10, 0.10), c + Vector3(0, 1.6, -fp.y * 0.5), "metal")


static func _facade_detail(geos: Dictionary, rng: RandomNumberGenerator, c: Vector3,
		fp: Vector2, podium_h: float, height: float, facade: String, style: int,
		warm: Color) -> void:
	if rng.randf() < 0.55 and height > 45.0:
		var face := rng.randi() % 4
		var count := rng.randi_range(3, 8)
		for i in count:
			var y := rng.randf_range(podium_h + 8.0, height - 10.0)
			if y < 8.0:
				continue
			var off := Vector3(0, y, fp.y * 0.5) if face == 0 else (Vector3(0, y, -fp.y * 0.5) if face == 1 else (Vector3(fp.x * 0.5, y, 0) if face == 2 else Vector3(-fp.x * 0.5, y, 0)))
			var along := fp.x if face < 2 else fp.y
			var bw := minf(along * 0.32, 5.0)
			var yaw := 0.0 if face < 2 else PI * 0.5
			var base := c + off
			_b(geos, Vector3(bw, 0.22, 1.25), base, "concrete", Color.WHITE, yaw)
			_b(geos, Vector3(bw, 1.0, 0.10), base + Vector3(0, 0.5, 0.60), "metal", Color.WHITE, yaw)
			_b(geos, Vector3(0.10, 1.0, 1.25), base + Vector3(-bw * 0.5, 0.5, 0), "metal", Color.WHITE, yaw)
			_b(geos, Vector3(0.10, 1.0, 1.25), base + Vector3(bw * 0.5, 0.5, 0), "metal", Color.WHITE, yaw)
	var pipes := rng.randi_range(1, 3)
	for i in pipes:
		var off := Vector3(fp.x * 0.5 + 0.4, 0, rng.randf_range(-fp.y * 0.35, fp.y * 0.35))
		_geo(geos, "metal").add_cylinder(rng.randf_range(0.10, 0.20), height - 2.0, 8,
			c + off + Vector3(0, 1.0, 0))
	_geo(geos, "metal").add_mesh(Kit.cylinder_between(
		c + Vector3(-fp.x * 0.5 - 0.2, podium_h + 2.0, fp.y * 0.5 + 0.5),
		c + Vector3(fp.x * 0.5 + 0.2, podium_h + 2.0, fp.y * 0.5 + 0.5),
		0.13, 8))
	if rng.randf() < 0.35 and height > 80.0:
		var z := c.z - fp.y * 0.5 - 0.9
		for k in rng.randi_range(4, 8):
			var y := rng.randf_range(12.0, height * 0.7)
			_b(geos, Vector3(2.4, 0.12, 1.8), Vector3(c.x + rng.randf_range(-fp.x * 0.3, fp.x * 0.3), y, z), "metal")
	# Mid-height signage: this is what reads as "cyberpunk" from roof level.
	if style != 6 and rng.randf() < 0.55:
		var face := rng.randi() % 4
		var faces := [face, (face + 1) % 4]
		for fi in faces.size():
			var fc: int = faces[fi]
			if fi == 1 and rng.randf() < 0.45:
				continue
			var off := Vector3(0, 0, fp.y * 0.5 + 0.30) if fc == 0 else (Vector3(0, 0, -fp.y * 0.5 - 0.30) if fc == 1 else (Vector3(fp.x * 0.5 + 0.30, 0, 0) if fc == 2 else Vector3(-fp.x * 0.5 - 0.30, 0, 0)))
			var yaw := 0.0 if fc == 0 else (PI if fc == 1 else (PI * 0.5 if fc == 2 else -PI * 0.5))
			var w := minf((fp.x if fc < 2 else fp.y) * rng.randf_range(0.45, 0.75), 16.0)
			var h := rng.randf_range(2.4, 5.0)
			var p := c + off
			var yy := clampf(rng.randf_range(12.0, height * 0.55), 12.0, height - 8.0)
			_b(geos, Vector3(w + 0.6, h + 0.6, 0.35), p + Vector3(0, yy, 0), "metal", Color(0.32, 0.35, 0.39), yaw)
			_geo(geos, "billboard_frame").add_billboard(Vector2(w, h), p + Basis(Vector3.UP, yaw) * Vector3(0, yy, 0.20), yaw, warm)
			for side in 2:
				_b(geos, Vector3(w + 0.4, 0.12, 0.12),
					p + Basis(Vector3.UP, yaw) * Vector3(0, yy + (h * 0.5 + 0.36) * (1 if side == 0 else -1), 0.24),
					"neon", warm, yaw)
	# Vertical neon spine / edge light on some towers
	if rng.randf() < 0.32:
		var sh := height * rng.randf_range(0.40, 0.72)
		for cxx in [-1.0, 1.0]:
			var p := c + Vector3(fp.x * 0.5 + 0.10, 0, cxx * fp.y * 0.5)
			_geo(geos, "neon").add_box(Vector3(0.16, sh, 0.16), p + Vector3(0, height * 0.28, 0), 0.0, warm)


static func _street_shop(geos: Dictionary, rng: RandomNumberGenerator, c: Vector3,
		fp: Vector2, podium_h: float, warm: Color) -> void:
	for face in 2:
		var y := rng.randf_range(3.2, 4.4)
		var w := minf(fp.x * rng.randf_range(0.55, 0.85), 18.0)
		var p := c + Vector3(0, y, fp.y * 0.5 + 0.22) if face == 0 else c + Vector3(fp.x * 0.5 + 0.22, y, 0)
		var yaw := 0.0 if face == 0 else PI * 0.5
		var b := Basis(Vector3.UP, yaw)
		# bright shop window / sign panel (0..1 UV billboard family)
		_geo(geos, "billboard_frame").add_billboard(Vector2(w, 3.4), p + b * Vector3(0, 0, 0.02), yaw, warm)
		# neon tube above and a dark awning
		_b(geos, Vector3(w + 0.4, 0.30, 0.22), p + Vector3(0, 2.05, 0), "neon", warm, yaw)
		_b(geos, Vector3(w + 0.8, 0.16, 1.6), p + Vector3(0, 1.95, 0), "metal", Color(0.4, 0.43, 0.47), yaw)
	# continuous podium light band on all four faces (reads from roofs + street)
	var by := rng.randf_range(5.6, 8.6)
	_b(geos, Vector3(fp.x + 0.5, 0.14, 0.14), c + Vector3(0, by, fp.y * 0.5 + 0.26), "neon", warm)
	_b(geos, Vector3(fp.x + 0.5, 0.14, 0.14), c + Vector3(0, by, -fp.y * 0.5 - 0.26), "neon", warm)
	_b(geos, Vector3(0.14, 0.14, fp.y + 0.5), c + Vector3(fp.x * 0.5 + 0.26, by, 0), "neon", warm)
	_b(geos, Vector3(0.14, 0.14, fp.y + 0.5), c + Vector3(-fp.x * 0.5 - 0.26, by, 0), "neon", warm)
	_b(geos, Vector3(3.0, 4.0, 0.35), c + Vector3(-fp.x * 0.2, 2.0, fp.y * 0.5 + 0.05), "metal", Color(0.3, 0.33, 0.36))
