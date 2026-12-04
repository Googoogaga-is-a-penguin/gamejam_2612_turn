extends RefCounted
## V5 "Twin-Star Bay Helical Skyport" Upper-City Building Archetypes (8 Sculptural Styles).
##
## Public entry point (frozen contract):
##     UpperArchetypes.build_lot(lot, detail, mats) -> Dictionary
##
## Styles 0..7:
##   0: helical_twist         — 分段旋转扭转双螺旋摩天塔 (+ 外骨骼螺旋斜梁 & 追光灯轨)
##   1: parabolic_sail        — 抛物线帆形流线摩天塔 (+ 香槟银弧形脊梁 & 悬挑观景台)
##   2: setback_terrace       — 阶梯退台香槟金生态露台塔 (+ 遮阳百叶肋条 & 空中花园退台)
##   3: twin_skybridge        — 双子星悬空俱乐部连廊塔 (+ 双层玻璃连廊 & 悬索太空舱圆厅)
##   4: crystal_diagrid       — 斜切晶钻外骨骼尖塔 (+ 全高菱形斜交网格 & 晶簇尖冠)
##   5: bio_garden_cylinder   — 圆柱形空中花园生态巨塔 (+ 多层内凹翡翠青/冰蓝生态环廊)
##   6: galleria_podium_tower — 拱顶商业画廊裙房 + 偏心蓝宝石摩天塔
##   7: supertall_portal      — 摩天门户地标巨塔 (+ 竖向深凹光谷 + 同心流光塔冠环 + 高耸尖针)

const G := preload("res://rooftop_parkour/src/city/upper/upper_geom.gd")
const Lots := preload("res://rooftop_parkour/src/city/city_lots.gd")

const U := 1.0 / 0.547
const CENTRAL_Z := 5450.0
const CENTRAL_RADIUS := 252.0

const ARCHETYPES := [
	"helical_twist",
	"parabolic_sail",
	"setback_terrace",
	"twin_skybridge",
	"crystal_diagrid",
	"bio_garden_cylinder",
	"galleria_podium_tower",
	"supertall_portal",
]

static var _result_cache: Dictionary = {}
static var _warm_done: bool = _warm_up()

const ROUTE_REACH := 265.0


static func _seg_dist2(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


static func _route_near(p: Vector2) -> bool:
	if p.y >= 3000.0 and p.y <= 3380.0 and absf(p.x) < 920.0:
		return true
	var r2 := ROUTE_REACH * ROUTE_REACH
	for cor in Lots.CORRIDORS:
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			if _seg_dist2(p, pts[i], pts[i + 1]) < r2:
				return true
	return false


static func _route_dir(p: Vector2) -> Vector2:
	if p.y < 3280.0:
		return Vector2(0.0, -1.0)
	var best := Vector2.ZERO
	var best_d := INF
	for cor in Lots.CORRIDORS:
		var pts: Array = cor["pts"]
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var ab := b - a
			var l2 := ab.length_squared()
			var t := 0.0 if l2 < 1e-6 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var q := a + ab * t
			var dd := p.distance_squared_to(q)
			if dd < best_d:
				best_d = dd
				best = q - p
	if best.length_squared() < 1e-6:
		return Vector2(0.0, -1.0)
	return best.normalized()


static func _warm_up() -> bool:
	var cal := {
		"center": Vector3(180.0, 0.0, 3600.0),
		"footprint": Vector2(40.0, 40.0),
		"height": 210.0,
		"seed": 919191,
		"zone": "upper",
		"style": 1,
	}
	build_lot(cal, 1, {})
	build_lot(cal, 0, {})
	var ride := {
		"center": Vector3(380.0, 0.0, 3400.0),
		"footprint": Vector2(54.0, 52.0),
		"height": 250.0,
		"seed": 424242,
		"zone": "upper",
		"style": 0,
	}
	build_lot(ride, 1, {})
	return true


# =================================================================== entry

static func build_lot(lot: Dictionary, detail: int, mats = null) -> Dictionary:
	var out := {
		"parts": [],
		"platforms": [],
		"lights": [],
		"billboards": [],
		"zone": "upper",
		"archetype": "none",
		"height": 0.0,
		"tris": 0,
	}

	var center := Vector3.ZERO
	if lot.get("center") is Vector3:
		center = lot["center"]
	elif lot.has("cx"):
		center = Vector3(float(lot.get("cx", 0.0)), float(lot.get("cy", 0.0)), float(lot.get("cz", 0.0)))

	if center.z > 5990.0:
		return out
	if Vector2(center.x, center.z - CENTRAL_Z).length() < CENTRAL_RADIUS:
		return out

	var fp := Vector2(48.0, 48.0)
	if lot.get("footprint") is Vector2:
		fp = lot["footprint"]
	elif lot.get("size") is Vector2:
		fp = lot["size"]
	elif lot.has("w") or lot.has("d"):
		fp = Vector2(float(lot.get("w", 48.0)), float(lot.get("d", 48.0)))
	var w := clampf(absf(fp.x), 10.0, 118.0)
	var d := clampf(absf(fp.y), 10.0, 118.0)

	var h := clampf(float(lot.get("height", 210.0)), 18.0, 480.0)
	var seed_v := int(lot.get("seed", 1))
	var raw_style := absi(int(lot.get("style", seed_v % 8))) % 8
	# Diversify tall towers (which city_lots biases toward 7/1/4) across helical (0),
	# sail (1), twin (3), crystal_diagrid (4), bio_cylinder (5), and supertall_portal (7)!
	var style := raw_style
	if raw_style == 7:
		var tall_pool := [0, 1, 3, 4, 5, 7, 0, 7]
		style = tall_pool[posmod(seed_v, tall_pool.size())]
	elif raw_style == 1 and (seed_v % 3 == 0):
		style = 0

	var near := int(detail) >= 1
	var hero := int(detail) >= 2
	var mid := false
	var force_near := mats is Dictionary and bool((mats as Dictionary).get("force_near", false))
	if near and not hero and not force_near and not _route_near(Vector2(center.x, center.z)):
		mid = true
		near = false

	var cache_key := "%d:%d:%.1f:%.1f:%.1f:%.1f:%.1f:%d" % [
		int(detail), style, center.x, center.z, w, d, h, seed_v]
	if _result_cache.has(cache_key):
		return (_result_cache[cache_key] as Dictionary).duplicate()

	var g = G.new(seed_v * 7919 + style * 131 + 17)
	g.set_grime(0.06)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 104729 + style * 31 + 7
	var pal := _palette(rng, style)
	var lot_xz := Vector2(center.x, center.z)
	pal["media_dir"] = _route_dir(lot_xz)

	var platforms: Array = []
	var lights: Array = []
	var slots: Array = []

	if not near:
		_far(g, style, w, d, h, rng, pal, platforms, lights, slots, mid)
	else:
		match style:
			0:
				_helical_twist_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			1:
				_parabolic_sail_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			2:
				_setback_terrace_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			3:
				_twin_skybridge_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			4:
				_crystal_diagrid_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			5:
				_bio_garden_cylinder_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			6:
				_galleria_podium_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)
			_:
				_supertall_portal_tower(g, w, d, h, rng, pal, hero, platforms, lights, slots)

	var origin := Vector3(center.x, center.y, center.z)
	for p in platforms:
		p["c"] = (origin + (p["c"] as Vector3)) * U
		p["hx"] = float(p["hx"]) * U
		p["hz"] = float(p["hz"]) * U
		p["h"] = float(p["h"]) * U
	for l in lights:
		l["pos"] = (origin + (l["pos"] as Vector3)) * U
		l["range"] = float(l["range"]) * U
	for s in slots:
		s["center"] = (origin + (s["center"] as Vector3)) * U
		s["position"] = s["center"]
		var n: Vector3 = (s.get("normal", Vector3.BACK) as Vector3).normalized()
		s["normal"] = n
		s["yaw"] = atan2(n.x, n.z)
		s["detail"] = 1 if near else 0

	out["parts"] = g.commit(origin)
	out["platforms"] = platforms
	out["lights"] = lights
	out["billboards"] = slots
	out["archetype"] = ARCHETYPES[style]
	out["height"] = h
	out["tris"] = g.count()
	if _result_cache.size() < 112:
		_result_cache[cache_key] = out
	return out


static func archetype_name(style: int) -> String:
	return ARCHETYPES[absi(style) % ARCHETYPES.size()]


# =================================================================== V5 Palette

static func _palette(rng: RandomNumberGenerator, style: int) -> Dictionary:
	var glasses := [
		Color(0.24, 0.42, 0.68), # Deep-sea sapphire
		Color(0.20, 0.48, 0.66), # Glacier cyan-sapphire
		Color(0.28, 0.38, 0.70), # Royal cobalt glass
		Color(0.22, 0.45, 0.60), # Marine teal sapphire
	]
	var neon_pairs := [
		[Color(0.14, 0.86, 1.00), Color(1.00, 0.24, 0.66)], # Ice cyan + cyber magenta
		[Color(1.00, 0.78, 0.36), Color(0.18, 0.80, 1.00)], # Champagne gold + ice cyan
		[Color(1.00, 0.26, 0.68), Color(1.00, 0.76, 0.38)], # Rose magenta + warm gold
		[Color(0.16, 0.94, 0.76), Color(0.26, 0.62, 1.00)], # Bio emerald + sapphire blue
		[Color(0.68, 0.36, 1.00), Color(0.16, 0.88, 1.00)], # Violet + electric cyan
	]
	var pair: Array = neon_pairs[rng.randi() % neon_pairs.size()]
	var glass: Color = glasses[(rng.randi() + style) % glasses.size()]
	# Champagne-titanium silver anodized structural metal
	var champagne_metal := Color(0.76, 0.73, 0.68).lerp(Color(0.66, 0.72, 0.82), rng.randf_range(0.0, 0.55))
	var pal := {
		"glass": glass,
		"glass2": Color(minf(glass.r * 1.55, 0.82), minf(glass.g * 1.55, 0.90), minf(glass.b * 1.45, 1.0)),
		"facade": Color(0.58, 0.60, 0.66) * rng.randf_range(0.92, 1.08),
		"facade_dark": Color(0.36, 0.40, 0.48) * rng.randf_range(0.92, 1.08),
		"metal": champagne_metal,
		"metal_dark": Color(0.28, 0.31, 0.38),
		"concrete": Color(0.62, 0.64, 0.70),
		"roof": Color(0.18, 0.20, 0.25),
		"neon_a": pair[0],
		"neon_b": pair[1],
		"neon_w": Color(1.00, 0.84, 0.52), # Warm champagne gold accent
		"bio_glow": Color(0.14, 0.95, 0.78), # Emerald-cyan sky-garden bioluminescence
		"logo": Color(0.88, 0.95, 1.00),
		"neon_gain": rng.randf_range(0.95, 1.25),
	}
	if style == 5:
		pal["neon_a"] = Color(0.14, 0.95, 0.78)
		pal["neon_b"] = Color(0.18, 0.82, 1.00)
	return pal


# =================================================================== Polygon & Shared Helpers

static func _poly_scale(poly: PackedVector2Array, f: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		out.append(p * f)
	return out


static func _poly_rot(poly: PackedVector2Array, rad: float, offset := Vector2.ZERO) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cs := cos(rad)
	var sn := sin(rad)
	for p in poly:
		out.append(Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs) + offset)
	return out


static func _rect(w: float, d: float, ch: float) -> PackedVector2Array:
	var hw := w * 0.5
	var hd := d * 0.5
	var c := clampf(ch, 0.0, minf(hw, hd) * 0.46)
	if c < 0.02:
		return PackedVector2Array([
			Vector2(-hw, -hd), Vector2(hw, -hd), Vector2(hw, hd), Vector2(-hw, hd),
		])
	return PackedVector2Array([
		Vector2(-hw + c, -hd), Vector2(hw - c, -hd),
		Vector2(hw, -hd + c), Vector2(hw, hd - c),
		Vector2(hw - c, hd), Vector2(-hw + c, hd),
		Vector2(-hw, hd - c), Vector2(-hw, -hd + c),
	])


static func _ellipse(w: float, d: float, sides := 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	var hw := w * 0.5
	var hd := d * 0.5
	for i in sides:
		var a := TAU * float(i) / float(sides)
		out.append(Vector2(cos(a) * hw, sin(a) * hd))
	return out


## Asymmetric streamlined wind-sail cross-section (CCW in XZ), strictly bounded inside (w, d).
static func _sail_poly(w: float, d: float, bow_dir: float) -> PackedVector2Array:
	var hx := w * 0.5
	var hz := d * 0.5
	# Tapered prow toward bow_dir * X, fuller curved stern on -bow_dir * X
	var pts := PackedVector2Array([
		Vector2(-hx * 0.86, -hz * 0.68),
		Vector2(0.0, -hz * 0.96),
		Vector2(hx * 0.72, -hz * 0.52),
		Vector2(hx * 0.98, 0.0),
		Vector2(hx * 0.72, hz * 0.52),
		Vector2(0.0, hz * 0.96),
		Vector2(-hx * 0.86, hz * 0.68),
		Vector2(-hx * 0.96, 0.0),
	])
	if bow_dir < 0.0:
		return _poly_rot(pts, PI)
	return pts


static func _out(poly: PackedVector2Array, i: int) -> Vector3:
	var n := poly.size()
	var a := poly[i]
	var b := poly[(i + 1) % n]
	var e := b - a
	if e.length_squared() < 1e-9:
		return Vector3.RIGHT
	return Vector3(e.y, 0.0, -e.x).normalized()


static func _fin(g, base: Vector3, out: Vector3, tan: Vector3, height: float,
		depth: float, halfw: float) -> void:
	var b0 := base
	var b1 := base + Vector3(0, height, 0)
	var f0 := base + out * depth - tan * halfw
	var f1 := base + out * depth + tan * halfw
	var f2 := f1 + Vector3(0, height, 0)
	var f3 := f0 + Vector3(0, height, 0)
	g.quad_n(f0, f1, f2, f3, out)
	g.quad_n(b0 - tan * halfw, f0, f3, b1 - tan * halfw, -tan)
	g.quad_n(b0 + tan * halfw, b1 + tan * halfw, f2, f1, tan)


static func _bands(g, poly: PackedVector2Array, y0: float, y1: float,
		spacing: float, col: Color) -> void:
	var n := poly.size()
	g.use(G.M_METAL, col, 1.0)
	var y := y0 + spacing
	while y < y1 - 0.6:
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			var o := _out(poly, i)
			var off := o * 0.08
			g.quad_n(
				Vector3(a.x + off.x, y, a.y + off.z),
				Vector3(b.x + off.x, y, b.y + off.z),
				Vector3(b.x + off.x, y + 0.34, b.y + off.z),
				Vector3(a.x + off.x, y + 0.34, a.y + off.z), o)
		y += spacing


static func _ribs(g, poly: PackedVector2Array, y0: float, y1: float,
		spacing: float, depth: float, col: Color, thick := 0.24) -> void:
	var n := poly.size()
	g.use(G.M_METAL, col, 1.0)
	var total := 0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var l := a.distance_to(b)
		if l < 2.2:
			continue
		var o := _out(poly, i)
		var tan := Vector3(b.x - a.x, 0.0, b.y - a.y).normalized()
		var cnt := clampi(int(l / maxf(spacing, 1.5)), 1, 14)
		for k in cnt:
			var p := a.lerp(b, (float(k) + 0.5) / float(cnt))
			_fin(g, Vector3(p.x, y0, p.y), o, tan, y1 - y0, depth, thick)
			total += 1
			if total > 96:
				return


static func _neon_ring(g, poly: PackedVector2Array, y: float, col: Color,
		glow := 1.4, depth := 0.36, thick := 0.28) -> void:
	var n := poly.size()
	g.use(G.M_NEON, col, glow)
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var o := _out(poly, i)
		var off := o * depth
		g.beam(Vector3(a.x + off.x, y, a.y + off.z),
			Vector3(b.x + off.x, y, b.y + off.z), 0.45, thick)


static func _podium_base(g, w: float, d: float, ph: float, pal: Dictionary) -> PackedVector2Array:
	var base := _rect(w * 0.98, d * 0.98, minf(w, d) * 0.06)
	var lobby_h := minf(7.2, ph * 0.60)
	# Double-height illuminated sapphire-champagne lobby + stone/titanium podium
	g.use(G.M_GLASS, pal["glass2"], 1.8)
	g.prism(_poly_scale(base, 0.98), 0.0, lobby_h, false, false)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, lobby_h, ph, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(base, 1.02), maxf(0.2, lobby_h - 0.4), lobby_h + 0.3, true, false)
	g.prism(_poly_scale(base, 1.01), ph, ph + 0.65, true, false)
	_neon_ring(g, base, lobby_h - 0.05, pal["neon_w"], 2.2, 0.30, 0.20)
	_neon_ring(g, base, ph + 0.35, pal["neon_a"], 2.0, 0.26, 0.18)
	return base


static func _spire_needle(g, center_xz: Vector2, base_y: float, spire_h: float, pal: Dictionary,
		lot_h := 200.0) -> void:
	# CityLots only grants +22m crown clearance above h when h >= 170m; low-rise
	# lots under traffic corridors must never sprout spires above their planned h.
	if lot_h < 170.0:
		return
	var max_sh := maxf(0.0, lot_h + 20.5 - base_y)
	var sh := minf(spire_h, minf(20.5, max_sh))
	if sh < 4.0:
		return
	var p := Vector3(center_xz.x, base_y, center_xz.y)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.cyl(p, 1.15, sh * 0.45, 8, true, false, 0.55)
	g.cyl(p + Vector3(0, sh * 0.45, 0), 0.52, sh * 0.55, 6, true, false, 0.12)
	g.use(G.M_NEON, pal["neon_a"], 2.8)
	g.cyl(p + Vector3(0, sh * 0.25, 0), 0.72, sh * 0.38, 6, false, false, 0.38)
	g.use(G.M_NEON, Color(1.0, 0.18, 0.26), 3.6)
	g.box(p + Vector3(0, sh + 0.4, 0), Vector3(0.75, 0.75, 0.75))


# =================================================================== 0: HELICAL TWIST TOWER
## 分段旋转扭转的双螺旋摩天塔：12 层退台旋转玻璃体块 + 外骨骼螺旋斜梁 + 螺旋追光灯轨

static func _helical_twist_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.08, 4.0, 22.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	# Keep circumscribed diagonal strictly <= min(w, d) * 0.94 so rotation NEVER leaves lot!
	var span := minf(w, d) * 0.68
	var segs := 14 if hero else 11
	var twist_dir := 1.0 if (rng.randf() < 0.5) else -1.0
	var total_twist := deg_to_rad(rng.randf_range(66.0, 92.0)) * twist_dir
	var crown_h := clampf(h * 0.14, 4.0, 14.0)
	var shaft_h := maxf(2.0, h - ph - crown_h)
	var seg_h := shaft_h / float(segs)

	var prev_corners: PackedVector2Array = PackedVector2Array()
	for s in segs:
		var t0 := float(s) / float(segs)
		var y0 := ph + 0.65 + float(s) * seg_h
		var y1 := y0 + seg_h - 0.38
		var sc := lerpf(1.0, 0.74, t0)
		var ang := t0 * total_twist
		var sw := span * sc
		var sd := span * sc * 0.88
		var base_rect := _rect(sw, sd, sw * 0.10)
		var poly := _poly_rot(base_rect, ang)

		# Sapphire glass segment + champagne-titanium floor terrace plate
		g.use(G.M_GLASS, pal["glass"] if (s % 4 != 2) else pal["glass2"], 1.0)
		g.prism(poly, y0, y1, false, false)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.prism(_poly_scale(poly, 1.03), y1, y1 + 0.42, true, true)

		# Vertical sun-shading champagne mullions on every second tier
		if hero or s % 2 == 0:
			_ribs(g, poly, y0, y1, 4.6, 0.28, pal["metal"], 0.20)

		# Glowing horizontal wave ring on every 3rd twisted terrace
		if s % 3 == 1:
			_neon_ring(g, poly, y1 + 0.22, pal["neon_a"] if (s % 2 == 0) else pal["neon_b"], 2.2, 0.24, 0.20)

		# Diagonal exoskeleton helical spine beams & spiraling neon comet rails connecting corners!
		var corners := _poly_rot(PackedVector2Array([
			Vector2(-sw * 0.5, -sd * 0.5), Vector2(sw * 0.5, -sd * 0.5),
			Vector2(sw * 0.5, sd * 0.5), Vector2(-sw * 0.5, sd * 0.5),
		]), ang)
		if prev_corners.size() == 4:
			var prev_y := y0 - seg_h
			g.use(G.M_METAL, pal["metal"], 1.0)
			for ci in 4:
				var c0 := prev_corners[ci]
				var c1 := corners[ci]
				g.beam(Vector3(c0.x * 1.03, prev_y, c0.y * 1.03),
					Vector3(c1.x * 1.03, y1 + 0.4, c1.y * 1.03), 0.55, 0.55)
			# Twin spiraling double-helix neon rails on opposite corners!
			for ni in [0, 2]:
				var nc0 := prev_corners[ni]
				var nc1 := corners[ni]
				g.use(G.M_NEON, pal["neon_a"] if ni == 0 else pal["neon_b"], 2.6)
				g.beam(Vector3(nc0.x * 1.06, prev_y, nc0.y * 1.06),
					Vector3(nc1.x * 1.06, y1 + 0.4, nc1.y * 1.06), 0.32, 0.32)
		prev_corners = corners

	# Helical crown lantern + tall spire needle
	var top_ang := total_twist
	var crown_poly := _poly_rot(_rect(span * 0.64, span * 0.56, span * 0.08), top_ang)
	g.use(G.M_GLASS, pal["glass2"], 2.2)
	g.prism(crown_poly, h - crown_h + 0.5, h - 1.5, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(crown_poly, 1.05), h - 1.5, h, true, false)
	_neon_ring(g, crown_poly, h - 1.0, pal["neon_w"], 2.8, 0.30, 0.24)
	_spire_needle(g, Vector2.ZERO, h, 34.0, pal, h)

	platforms.append({"c": Vector3(0, h + 0.1, 0), "hx": span * 0.26, "hz": span * 0.26, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, h * 0.52, span * 0.5), "color": pal["neon_a"], "energy": 2.8, "range": 48.0})


# =================================================================== 1: PARABOLIC SAIL TOWER
## 抛物线帆形摩天塔：迪拜帆船式流线收分体块 + 香槟银弧形外骨骼脊梁 + 悬挑空中观景台 + 桅杆尖针

static func _parabolic_sail_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.075, 4.0, 20.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var bow_dir := 1.0 if (rng.randf() < 0.5) else -1.0
	var tiers := 12 if hero else 9
	var shaft_h := maxf(2.0, h - ph - minf(8.0, h * 0.14))
	var th := shaft_h / float(tiers)
	var prev_poly := _sail_poly(w * 0.84, d * 0.84, bow_dir)
	var prev_y := ph + 0.65

	for s in tiers:
		var t1 := float(s + 1) / float(tiers)
		var y1 := ph + 0.65 + float(s + 1) * th
		# Parabolic wind-sail belly swelling gently at 35% height then tapering cleanly to 38% at crown
		var swell := sin(t1 * PI * 0.82) * 0.12
		var sc_x := clampf(lerpf(0.84, 0.38, pow(t1, 1.15)) + swell, 0.34, 0.92)
		var sc_z := clampf(lerpf(0.84, 0.42, t1) + swell * 0.5, 0.36, 0.90)
		var shift_x := -bow_dir * w * 0.10 * t1
		var cur_poly := _poly_rot(_sail_poly(w * sc_x, d * sc_z, bow_dir), 0.0, Vector2(shift_x, 0.0))

		# Smooth tapered curtain-wall frustum via g.slab
		g.use(G.M_GLASS, pal["glass"], 1.0)
		g.slab(cur_poly, prev_poly, y1, prev_y, s == tiers - 1)

		# Champagne-titanium horizontal aerofoil rib ring
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.prism(_poly_scale(cur_poly, 1.025), y1 - 0.32, y1 + 0.18, s == tiers - 1, false)

		if s % 3 == 2:
			_neon_ring(g, cur_poly, y1, pal["neon_a"] if (s % 2 == 0) else pal["neon_b"], 2.3, 0.25, 0.20)

		# Cantilevered Sky-Observatory Deck at ~66% height (strictly within lot half-width!)
		if s == int(tiers * 2 / 3):
			var deck_poly := _poly_rot(_ellipse(w * 0.78, d * 0.58, 14), 0.0, Vector2(shift_x + bow_dir * w * 0.06, 0.0))
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(deck_poly, y1 - 1.2, y1 + 0.5, true, true)
			g.use(G.M_GLASS, pal["glass2"], 2.2)
			g.prism(_poly_scale(deck_poly, 0.96), y1 + 0.5, y1 + 4.2, true, false)
			_neon_ring(g, deck_poly, y1 - 0.4, pal["neon_w"], 2.6, 0.20, 0.22)

		prev_poly = cur_poly
		prev_y = y1

	# Sweeping parabolic champagne-silver exoskeleton arch spine + neon sail edge!
	var spine_segs := 12
	var spine_extra := 18.0 if h >= 170.0 else 0.0
	for s in spine_segs:
		var t0 := float(s) / float(spine_segs)
		var t1 := float(s + 1) / float(spine_segs)
		var sy0 := ph + t0 * (h - ph + spine_extra)
		var sy1 := ph + t1 * (h - ph + spine_extra)
		var bx0 := bow_dir * (lerpf(w * 0.43, w * 0.06, pow(t0, 1.1)) + sin(t0 * PI * 0.85) * w * 0.06)
		var bx1 := bow_dir * (lerpf(w * 0.43, w * 0.06, pow(t1, 1.1)) + sin(t1 * PI * 0.85) * w * 0.06)
		var p0 := Vector3(bx0, sy0, 0.0)
		var p1 := Vector3(bx1, sy1, 0.0)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.beam(p0, p1, 0.85, 0.95)
		g.use(G.M_NEON, pal["neon_a"], 2.6)
		g.beam(p0 + Vector3(bow_dir * 0.45, 0, 0), p1 + Vector3(bow_dir * 0.45, 0, 0), 0.26, 0.26)
		# Stern twin diagonal A-frame mast legs
		if s < 10:
			for sz in [-1.0, 1.0]:
				var st0 := Vector3(-bow_dir * lerpf(w * 0.42, w * 0.22, t0), sy0, sz * lerpf(d * 0.34, d * 0.06, t0))
				var st1 := Vector3(-bow_dir * lerpf(w * 0.42, w * 0.22, t1), sy1, sz * lerpf(d * 0.34, d * 0.06, t1))
				g.use(G.M_METAL, pal["metal"], 1.0)
				g.beam(st0, st1, 0.55, 0.55)

	_spire_needle(g, Vector2(-bow_dir * w * 0.08, 0.0), prev_y, 38.0, pal, h)
	platforms.append({"c": Vector3(0, prev_y + 0.2, 0), "hx": w * 0.16, "hz": d * 0.16, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(bow_dir * w * 0.3, h * 0.65, 0), "color": pal["neon_w"], "energy": 3.0, "range": 52.0})


# =================================================================== 2: SETBACK TERRACE TOWER
## 阶梯退台香槟金生态摩天楼：4 级退台玻璃体块 + 阳极氧化竖向遮阳肋 + 发光屋顶花园

static func _setback_terrace_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.09, 4.0, 22.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var fracs: Array[float] = [0.32, 0.58, 0.82, 1.0]
	var scales: Array[float] = [0.90, 0.75, 0.60, 0.46]
	var crown_h := minf(12.0, h * 0.22)
	var prev_y := ph + 0.65
	for i in 4:
		var y1 := ph + (h - ph - crown_h) * fracs[i]
		var tw := w * scales[i]
		var td := d * scales[i]
		var poly := _rect(tw, td, minf(tw, td) * 0.08)
		g.use(G.M_GLASS, pal["glass"] if i % 2 == 0 else pal["glass2"], 1.0)
		g.prism(poly, prev_y, y1, false, false)
		_bands(g, poly, prev_y, y1, 7.6, pal["metal"])
		if i < 2 or hero:
			_ribs(g, poly, prev_y, y1, 4.4, 0.34, pal["metal"], 0.22)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.prism(_poly_scale(poly, 1.03), y1, y1 + 0.65, true, false)
		_neon_ring(g, poly, y1 + 0.35, pal["neon_a"] if i % 2 == 0 else pal["neon_w"], 2.4, 0.28, 0.20)
		# Sky-garden glass balustrade & bioluminescent planter strips on setbacks
		if i < 3:
			g.use(G.M_GLASS, pal["glass2"], 1.4)
			g.prism(_poly_scale(poly, 0.98), y1 + 0.65, y1 + 1.85, false, false)
			g.use(G.M_NEON, pal["bio_glow"], 1.8)
			for sx in [-1.0, 1.0]:
				g.box(Vector3(sx * tw * 0.38, y1 + 0.95, td * 0.42), Vector3(tw * 0.16, 0.35, 1.1))
		prev_y = y1 + 0.65

	# Crown lantern + helipad
	var top_poly := _rect(w * 0.40, d * 0.40, minf(w, d) * 0.04)
	g.use(G.M_GLASS, pal["glass2"], 2.2)
	g.prism(top_poly, prev_y, h - 1.5, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(top_poly, 1.06), h - 1.5, h, true, false)
	_neon_ring(g, top_poly, h - 0.8, pal["neon_b"], 2.6, 0.28, 0.22)
	_spire_needle(g, Vector2(w * 0.10, 0.0), h, 26.0, pal, h)

	platforms.append({"c": Vector3(0, h + 0.1, 0), "hx": w * 0.18, "hz": d * 0.18, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, h * 0.45, d * 0.42), "color": pal["neon_w"], "energy": 2.6, "range": 46.0})


# =================================================================== 3: TWIN SKYBRIDGE & SUSPENDED SKY-CLUB
## 双子星天际连廊塔：双蓝宝石塔身 + 双层连廊 + 中央悬索太空俱乐部圆厅穹顶

static func _twin_skybridge_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.10, 4.0, 26.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var along_x := w >= d
	var span_main := w if along_x else d
	var span_cross := d if along_x else w
	var sw := span_main * 0.34
	var sd := span_cross * 0.72
	var off := span_main * 0.28
	var h_a := h
	var h_b := h * 0.88
	var crown_cap := minf(10.0, h * 0.22)

	for idx in 2:
		var sign_s := -1.0 if idx == 0 else 1.0
		var hh := h_a if idx == 0 else h_b
		var pos := Vector3(sign_s * off, 0, 0) if along_x else Vector3(0, 0, sign_s * off)
		var p_dims := Vector2(sw, sd) if along_x else Vector2(sd, sw)
		var poly := _rect(p_dims.x, p_dims.y, minf(p_dims.x, p_dims.y) * 0.10)

		g.push(Transform3D(Basis.IDENTITY, pos))
		g.use(G.M_GLASS, pal["glass"] if idx == 0 else pal["glass2"], 1.0)
		g.prism(poly, ph + 0.65, hh - crown_cap, false, false)
		_bands(g, poly, ph + 0.65, hh - crown_cap, 8.2, pal["metal"])
		_ribs(g, poly, ph + 0.65, hh - crown_cap, 4.8, 0.28, pal["metal"], 0.20)
		# Crown cap
		var cpoly := _poly_scale(poly, 0.88)
		g.use(G.M_GLASS, pal["glass2"], 2.1)
		g.prism(cpoly, hh - crown_cap, hh - 1.5, false, false)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.prism(_poly_scale(cpoly, 1.05), hh - 1.5, hh, true, false)
		_neon_ring(g, cpoly, hh - crown_cap + 0.6, pal["neon_a"] if idx == 0 else pal["neon_b"], 2.6, 0.28, 0.22)
		if idx == 0:
			_spire_needle(g, Vector2.ZERO, hh, 32.0, pal, h)
		g.pop()

	# Lower Glazed Skybridge (at 38% height) + Upper Suspended Sky-Club Observatory (at 66% height)!
	var gap_span := (off - sw * 0.45) * 2.0
	if gap_span > 2.0:
		var y_low := ph + (h_b - ph) * 0.36
		var y_high := ph + (h_b - ph) * 0.68
		var br_size_low := Vector3(gap_span + 2.0, 5.2, sd * 0.38) if along_x else Vector3(sd * 0.38, 5.2, gap_span + 2.0)
		g.use(G.M_GLASS, pal["glass2"], 2.0)
		g.box(Vector3(0, y_low, 0), br_size_low)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.box(Vector3(0, y_low - 2.7, 0), br_size_low * Vector3(1.02, 0.12, 1.08))
		g.box(Vector3(0, y_low + 2.7, 0), br_size_low * Vector3(1.02, 0.12, 1.08))
		g.use(G.M_NEON, pal["neon_a"], 2.6)
		g.box(Vector3(0, y_low - 2.95, 0), br_size_low * Vector3(0.98, 0.06, 1.10))

		# Upper Skybridge + Floating Circular Sky-Club Observatory Pod!
		var br_size_hi := Vector3(gap_span + 2.0, 4.6, sd * 0.34) if along_x else Vector3(sd * 0.34, 4.6, gap_span + 2.0)
		g.use(G.M_GLASS, pal["glass2"], 2.2)
		g.box(Vector3(0, y_high, 0), br_size_hi)
		var pod_r := clampf(minf(gap_span * 0.46, sd * 0.36), 4.2, 11.5)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.cyl(Vector3(0, y_high - 3.4, 0), pod_r * 0.85, 1.4, 16, true, true, pod_r * 1.04)
		g.use(G.M_GLASS, pal["glass2"], 2.4)
		g.cyl(Vector3(0, y_high - 2.0, 0), pod_r, 5.2, 16, true, false, pod_r * 0.95)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.cyl(Vector3(0, y_high + 3.2, 0), pod_r * 0.96, 2.2, 16, true, false, pod_r * 0.35)
		g.use(G.M_NEON, pal["neon_b"], 2.8)
		g.ring(Vector3(0, y_high - 1.9, 0), Vector3.UP, pod_r * 0.98, pod_r * 1.06, 20)
		g.use(G.M_NEON, pal["neon_w"], 2.6)
		g.ring(Vector3(0, y_high + 3.2, 0), Vector3.UP, pod_r * 0.92, pod_r * 1.00, 20)
		# Diagonal suspension cables up to both twin shafts
		g.use(G.M_METAL, pal["metal"], 1.0)
		for s_dir in [-1.0, 1.0]:
			var anchor_y := minf(y_high + 18.0, h_b - 1.5)
			var anchor := Vector3(s_dir * (off - sw * 0.46), anchor_y, 0.0) if along_x \
				else Vector3(0.0, anchor_y, s_dir * (off - sw * 0.46))
			var pod_pt := Vector3(s_dir * pod_r * 0.7, y_high + 3.4, 0.0) if along_x \
				else Vector3(0.0, y_high + 3.4, s_dir * pod_r * 0.7)
			g.beam(anchor, pod_pt, 0.24, 0.24)

	var p_a := Vector3(-off, h_a + 0.1, 0) if along_x else Vector3(0, h_a + 0.1, -off)
	platforms.append({"c": p_a, "hx": sw * 0.36, "hz": sw * 0.36, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, h * 0.68, 0), "color": pal["neon_b"], "energy": 3.2, "range": 54.0})


# =================================================================== 4: CRYSTAL DIAGRID SHARD TOWER
## 斜切晶钻外骨骼尖塔：八角收分蓝宝石塔身 + 全高香槟银菱形斜交网格 (Diagrid) + 晶簇斜切尖冠

static func _crystal_diagrid_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.075, 4.0, 20.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var tiers := 8 if hero else 6
	var crown_h := minf(clampf(h * 0.14, 4.0, 36.0), (h - ph) * 0.35)
	var shaft_top := h - crown_h
	var seg_h := (shaft_top - ph - 0.65) / float(tiers)

	var prev_poly := _rect(w * 0.86, d * 0.86, minf(w, d) * 0.22) # Chamfered octagon
	var prev_y := ph + 0.65

	for s in tiers:
		var t1 := float(s + 1) / float(tiers)
		var y1 := ph + 0.65 + float(s + 1) * seg_h
		var sc := lerpf(0.86, 0.48, t1)
		var cur_poly := _rect(w * sc, d * sc, minf(w, d) * sc * 0.22)

		g.use(G.M_GLASS, pal["glass"], 1.0)
		g.slab(cur_poly, prev_poly, y1, prev_y, false)

		# Exterior Champagne-Titanium X-Diagrid Exoskeleton!
		var n := prev_poly.size()
		g.use(G.M_METAL, pal["metal"], 1.0)
		for i in n:
			var a0 := prev_poly[i]
			var b0 := prev_poly[(i + 1) % n]
			var a1 := cur_poly[i]
			var b1 := cur_poly[(i + 1) % n]
			if a0.distance_to(b0) < 3.5:
				continue
			var o := _out(prev_poly, i) * 0.26
			var m0 := (a0 + b0) * 0.5
			var m1 := (a1 + b1) * 0.5
			# Diamond X-braces across each main face
			g.beam(Vector3(a0.x + o.x, prev_y, a0.y + o.z), Vector3(m1.x + o.x, y1, m1.y + o.z), 0.36, 0.36)
			g.beam(Vector3(m0.x + o.x, prev_y, m0.y + o.z), Vector3(b1.x + o.x, y1, b1.y + o.z), 0.36, 0.36)
			g.beam(Vector3(b0.x + o.x, prev_y, b0.y + o.z), Vector3(m1.x + o.x, y1, m1.y + o.z), 0.36, 0.36)
			g.beam(Vector3(m0.x + o.x, prev_y, m0.y + o.z), Vector3(a1.x + o.x, y1, a1.y + o.z), 0.36, 0.36)
			g.beam(Vector3(a1.x + o.x, y1, a1.y + o.z), Vector3(b1.x + o.x, y1, b1.y + o.z), 0.42, 0.32)

		if s % 2 == 1:
			_neon_ring(g, cur_poly, y1, pal["neon_a"] if (s % 4 == 1) else pal["neon_b"], 2.3, 0.30, 0.20)

		prev_poly = cur_poly
		prev_y = y1

	# Open Shard / Crystal-Faceted Crown + Glowing Core Lantern!
	var tip_poly := _poly_scale(prev_poly, 0.24)
	g.use(G.M_GLASS, pal["glass2"], 2.4)
	g.slab(tip_poly, _poly_scale(prev_poly, 0.88), h, shaft_top, true)
	# 4 asymmetrical crystal crown shard fins rising to uneven peaks around the lantern
	var shard_heights := [1.0, 0.82, 0.92, 0.76]
	for q in 4:
		var idx0 := q * 2
		var p_bot_a := prev_poly[idx0]
		var p_bot_b := prev_poly[(idx0 + 1) % prev_poly.size()]
		var peak_y := shaft_top + crown_h * float(shard_heights[q])
		var p_top := (p_bot_a + p_bot_b) * 0.14
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.beam(Vector3(p_bot_a.x, shaft_top, p_bot_a.y), Vector3(p_top.x, peak_y, p_top.y), 0.55, 0.55)
		g.beam(Vector3(p_bot_b.x, shaft_top, p_bot_b.y), Vector3(p_top.x, peak_y, p_top.y), 0.55, 0.55)
		g.use(G.M_NEON, pal["neon_a"] if q % 2 == 0 else pal["neon_w"], 2.8)
		g.beam(Vector3(p_bot_a.x * 1.02, shaft_top, p_bot_a.y * 1.02), Vector3(p_top.x, peak_y, p_top.y), 0.24, 0.24)

	_spire_needle(g, Vector2.ZERO, h, 36.0, pal, h)
	platforms.append({"c": Vector3(0, shaft_top, 0), "hx": w * 0.18, "hz": d * 0.18, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, shaft_top + crown_h * 0.5, 0), "color": pal["neon_a"], "energy": 3.4, "range": 56.0})


# =================================================================== 5: BIO-GARDEN CYLINDER TOWER
## 圆柱形空中花园生态巨塔：圆润蓝宝石圆柱体 + 每隔数层深凹翡翠青/冰蓝发光生态中庭环廊 + 弧形观景露台

static func _bio_garden_cylinder_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.08, 4.0, 20.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var rx := w * 0.43
	var rz := d * 0.43
	var sides := 20 if hero else 16
	var drum_poly := _ellipse(rx * 2.0, rz * 2.0, sides)
	var recess_poly := _ellipse(rx * 1.46, rz * 1.46, sides)
	var balcony_poly := _ellipse(rx * 2.08, rz * 2.08, sides)

	# 3 or 4 Drum Segments separated by Recessed Bioluminescent Sky-Garden Atriums!
	var garden_count := 3 if h > 165.0 else (2 if h > 70.0 else 1)
	var crown_h := minf(16.0, (h - ph) * 0.25)
	var usable_h := maxf(4.0, h - ph - crown_h)
	var atrium_h := minf(9.5, usable_h * 0.22)
	var seg_h := (usable_h - float(garden_count) * atrium_h) / float(garden_count + 1)
	var cur_y := ph + 0.65

	for idx in (garden_count + 1):
		var top_y := cur_y + seg_h
		g.use(G.M_GLASS, pal["glass"], 1.0)
		g.prism(drum_poly, cur_y, top_y, false, false)
		_bands(g, drum_poly, cur_y, top_y, 7.6, pal["metal"])

		# 6 full-height exterior champagne-silver structural columns framing the drum
		if idx == 0:
			g.use(G.M_METAL, pal["metal"], 1.0)
			for ci in 6:
				var ang := TAU * float(ci) / 6.0
				var cx := cos(ang) * (rx + 0.35)
				var cz := sin(ang) * (rz + 0.35)
				g.beam(Vector3(cx, ph + 0.65, cz), Vector3(cx, h - 14.0, cz), 0.62, 0.62)

		if idx < garden_count:
			var ay0 := top_y
			var ay1 := top_y + atrium_h
			# Floor & ceiling cantilevered curved observation plates
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(balcony_poly, ay0 - 0.5, ay0 + 0.4, true, true)
			g.prism(balcony_poly, ay1 - 0.4, ay1 + 0.5, true, true)
			# Curved glass sky-walk balustrade
			g.use(G.M_GLASS, pal["glass2"], 1.5)
			g.prism(_poly_scale(balcony_poly, 0.99), ay0 + 0.4, ay0 + 1.65, false, false)
			# Deeply recessed glowing Emerald-Cyan / Ice-Blue Bio-Atrium Core!
			g.use(G.M_GLASS, pal["bio_glow"], 2.6)
			g.prism(recess_poly, ay0 + 0.4, ay1 - 0.4, false, false)
			# Glowing bioluminescent garden ring & ceiling halo!
			_neon_ring(g, balcony_poly, ay0 + 0.1, pal["bio_glow"], 2.8, 0.18, 0.24)
			_neon_ring(g, recess_poly, ay0 + atrium_h * 0.5, pal["neon_w"], 2.4, 0.22, 0.22)
			_neon_ring(g, balcony_poly, ay1 + 0.1, pal["neon_b"], 2.4, 0.18, 0.20)
			cur_y = ay1 + 0.5
		else:
			cur_y = top_y

	# Stepped Botanical Dome Crown + Twin Wind-Turbine Ring Masts!
	var c1 := _ellipse(rx * 1.68, rz * 1.68, sides)
	var c2 := _ellipse(rx * 1.16, rz * 1.16, sides)
	var dome_mid_y := maxf(cur_y + 1.0, h - minf(7.0, crown_h * 0.45))
	g.use(G.M_GLASS, pal["bio_glow"], 2.4)
	g.slab(c1, drum_poly, dome_mid_y, cur_y, false)
	g.slab(c2, c1, h - 1.2, dome_mid_y, true)
	_neon_ring(g, c1, dome_mid_y + 0.2, pal["bio_glow"], 2.8, 0.24, 0.24)
	_neon_ring(g, c2, h - 1.2, pal["neon_w"], 2.6, 0.22, 0.22)
	_spire_needle(g, Vector2.ZERO, h - 1.2, 28.0, pal, h)

	platforms.append({"c": Vector3(0, h - 1.0, 0), "hx": rx * 0.5, "hz": rz * 0.5, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, h * 0.52, rz + 2.0), "color": pal["bio_glow"], "energy": 3.4, "range": 56.0})


# =================================================================== 6: GALLERIA PODIUM + OFFSET TOWER
## 拱顶外滩百货画廊裙房 + 偏心蓝宝石摩天塔

static func _galleria_podium_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.16, 4.0, 34.0), h * 0.28)
	_podium_base(g, w, d, ph, pal)

	# Champagne-silver arched atrium vault over one side of podium roof + offset slim tower on the other!
	var shift_x := w * 0.16
	var tw := w * 0.58
	var td := d * 0.72
	var poly := _rect(tw, td, minf(tw, td) * 0.10)

	# Galleria arched roof vault on the -X podium terrace
	var vx := -w * 0.26
	var vw := w * 0.34
	var vd := d * 0.76
	for k in 5:
		var z_rib := -vd * 0.45 + vd * 0.90 * float(k) / 4.0
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.beam(Vector3(vx - vw * 0.48, ph + 0.6, z_rib), Vector3(vx, ph + 7.2, z_rib), 0.42, 0.42)
		g.beam(Vector3(vx + vw * 0.48, ph + 0.6, z_rib), Vector3(vx, ph + 7.2, z_rib), 0.42, 0.42)
	g.use(G.M_GLASS, pal["glass2"], 2.0)
	g.box(Vector3(vx, ph + 3.4, 0), Vector3(vw * 0.92, 5.4, vd * 0.90))
	g.use(G.M_NEON, pal["neon_w"], 2.4)
	g.beam(Vector3(vx, ph + 7.3, -vd * 0.45), Vector3(vx, ph + 7.3, vd * 0.45), 0.35, 0.35)

	# Offset Sapphire Skyscraper Shaft
	var crown_h6 := minf(14.0, (h - ph) * 0.28)
	g.push(Transform3D(Basis.IDENTITY, Vector3(shift_x, 0, 0)))
	g.use(G.M_GLASS, pal["glass"], 1.0)
	g.prism(poly, ph + 0.65, h - crown_h6, false, false)
	_bands(g, poly, ph + 0.65, h - crown_h6, 7.2, pal["metal"])
	if hero:
		_ribs(g, poly, ph + 0.65, h - crown_h6, 4.2, 0.32, pal["metal"], 0.22)
	_neon_ring(g, poly, ph + (h - ph) * 0.54, pal["neon_a"], 2.4, 0.30, 0.22)

	var top_p := _poly_scale(poly, 0.86)
	g.use(G.M_GLASS, pal["glass2"], 2.2)
	g.prism(top_p, h - crown_h6, h - 1.5, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(top_p, 1.06), h - 1.5, h, true, false)
	_neon_ring(g, top_p, h - crown_h6 + 0.5, pal["neon_b"], 2.6, 0.30, 0.22)
	_spire_needle(g, Vector2.ZERO, h, 30.0, pal, h)
	g.pop()

	platforms.append({"c": Vector3(shift_x, h + 0.1, 0), "hx": tw * 0.36, "hz": td * 0.36, "h": 1.0, "kind": "roof"})
	platforms.append({"c": Vector3(vx, ph + 0.8, 0), "hx": vw * 0.4, "hz": vd * 0.4, "h": 0.8, "kind": "podium"})
	lights.append({"pos": Vector3(vx, ph + 8.0, 0), "color": pal["neon_w"], "energy": 3.0, "range": 50.0})


# =================================================================== 7: SUPERTALL PORTAL TOWER
## 摩天门户地标巨塔：四面深凹垂直流光峡谷 + 高空悬挑观景环廊 + 三重同心流光塔冠 + 46m 天线针

static func _supertall_portal_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := minf(clampf(h * 0.08, 4.0, 26.0), h * 0.22)
	_podium_base(g, w, d, ph, pal)

	var tw := w * 0.82
	var td := d * 0.82
	var poly_low := _rect(tw, td, minf(tw, td) * 0.14)
	var poly_mid := _rect(tw * 0.78, td * 0.78, minf(tw, td) * 0.12)
	var poly_top := _rect(tw * 0.62, td * 0.62, minf(tw, td) * 0.10)

	var crown_h7 := minf(24.0, (h - ph) * 0.26)
	var obs_y := ph + (h - ph - crown_h7) * 0.68
	var crown_y := h - crown_h7

	# Lower & Upper tapered shafts separated by protruding Sky-Observatory Collar!
	g.use(G.M_GLASS, pal["glass"], 1.0)
	g.slab(poly_mid, poly_low, obs_y, ph + 0.65, false)
	g.slab(poly_top, poly_mid, crown_y, obs_y + 10.0, false)
	_bands(g, poly_low, ph + 0.65, obs_y, 9.5, pal["metal"])
	if hero:
		_ribs(g, poly_low, ph + 0.65, obs_y, 5.2, 0.36, pal["metal"], 0.24)

	# Protruding Double-Height Sky-Observatory Ring at 68% height!
	var obs_ring := _poly_scale(poly_mid, 1.12)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(obs_ring, obs_y - 1.2, obs_y + 0.5, true, true)
	g.prism(obs_ring, obs_y + 9.5, obs_y + 11.0, true, true)
	g.use(G.M_GLASS, pal["glass2"], 2.4)
	g.prism(_poly_scale(obs_ring, 0.97), obs_y + 0.5, obs_y + 9.5, false, false)
	_neon_ring(g, obs_ring, obs_y - 0.5, pal["neon_w"], 2.8, 0.25, 0.26)
	_neon_ring(g, obs_ring, obs_y + 10.4, pal["neon_a"], 2.8, 0.25, 0.26)

	# 4 Center-Face Vertical Comet Light Chases framed by Champagne-Silver Mega-Fins!
	for dir_v in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
		var p_bot := Vector3(dir_v.x * tw * 0.50, ph + 2.0, dir_v.y * td * 0.50)
		var p_top := Vector3(dir_v.x * tw * 0.31, crown_y - 2.0, dir_v.y * td * 0.31)
		g.use(G.M_NEON, pal["neon_a"] if absf(dir_v.y) > 0.5 else pal["neon_b"], 2.8)
		g.beam(p_bot, p_top, 0.65, 0.45)

	# Concentric Stepped Crown Rings (Ice-Cyan + Cyber-Magenta + Champagne-Gold) + 46m Spire!
	var c_scales := [0.92, 0.72, 0.52]
	var c_cols := [pal["neon_a"], pal["neon_b"], pal["neon_w"]]
	var cy := crown_y
	var ch_step := crown_h7 / 3.0
	for ci in 3:
		var cp := _poly_scale(poly_top, float(c_scales[ci]))
		g.use(G.M_GLASS, pal["glass2"], 2.2)
		g.prism(cp, cy, cy + ch_step - 0.8, false, false)
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.prism(_poly_scale(cp, 1.06), cy + ch_step - 0.8, cy + ch_step, true, false)
		_neon_ring(g, cp, cy + ch_step - 0.4, c_cols[ci], 3.0, 0.30, 0.28)
		cy += ch_step

	_spire_needle(g, Vector2.ZERO, h, 46.0, pal, h)
	platforms.append({"c": Vector3(0, h + 0.1, 0), "hx": tw * 0.16, "hz": td * 0.16, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, obs_y + 5.0, td * 0.48), "color": pal["neon_w"], "energy": 3.6, "range": 62.0})


# =================================================================== FAR LOD (< 550 tris)
## Matching silhouettes for all 8 V5 styles so detail=0/mid chunks line up seamlessly!

static func _far(g, style: int, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary,
		platforms: Array, lights: Array, _slots: Array, mid := false) -> void:
	var ph := minf(clampf(h * 0.09, 4.0, 28.0), h * 0.22)
	var base := _rect(w * 0.96, d * 0.96, minf(w, d) * 0.05)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, 0.0, ph, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(base, ph, ph + 0.55, true, false)

	match style:
		0: # Helical Twist (5 rotated tiers)
			var span := minf(w, d) * 0.68
			var twist_dir := 1.0 if (rng.randf() < 0.5) else -1.0
			var segs := 6 if mid else 5
			var sh := (h - ph - 0.55) / float(segs)
			for s in segs:
				var t0 := float(s) / float(segs)
				var sc := lerpf(1.0, 0.74, t0)
				var poly := _poly_rot(_rect(span * sc, span * sc * 0.88, span * 0.08), t0 * deg_to_rad(78.0) * twist_dir)
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.prism(poly, ph + 0.55 + float(s) * sh, ph + 0.55 + float(s + 1) * sh, s == segs - 1, false)
				if s == segs - 1 or (mid and s == 2):
					_neon_ring(g, poly, ph + 0.55 + float(s + 1) * sh - 0.5, pal["neon_a"], 2.4, 0.25, 0.22)
			_spire_needle(g, Vector2.ZERO, h, 28.0, pal, h)
		1: # Parabolic Sail (4 tapered sail frustums + arch spine)
			var bow := 1.0 if (rng.randf() < 0.5) else -1.0
			var p_prev := _sail_poly(w * 0.84, d * 0.84, bow)
			var y_prev := ph + 0.55
			for s in 4:
				var t1 := float(s + 1) / 4.0
				var y1 := ph + 0.55 + (h - ph - 0.55) * t1
				var sc := lerpf(0.84, 0.38, t1)
				var p_cur := _poly_rot(_sail_poly(w * sc, d * sc, bow), 0.0, Vector2(-bow * w * 0.10 * t1, 0.0))
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.slab(p_cur, p_prev, y1, y_prev, s == 3)
				p_prev = p_cur
				y_prev = y1
			g.use(G.M_NEON, pal["neon_a"], 2.5)
			var sail_top := h + (14.0 if h >= 170.0 else 0.0)
			g.beam(Vector3(bow * w * 0.42, ph, 0), Vector3(bow * w * 0.05, sail_top, 0), 0.45, 0.45)
			_spire_needle(g, Vector2(-bow * w * 0.08, 0.0), h, 30.0, pal, h)
		2: # Setback Terrace (3 stepped volumes)
			var scs := [0.88, 0.68, 0.48]
			var lvls := [h * 0.40, h * 0.72, h]
			var py := ph + 0.55
			for i in 3:
				var sp := _rect(w * float(scs[i]), d * float(scs[i]), minf(w, d) * float(scs[i]) * 0.06)
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.prism(sp, py, float(lvls[i]), true, false)
				_neon_ring(g, sp, float(lvls[i]) - 0.5, pal["neon_a"] if i % 2 == 0 else pal["neon_w"], 2.3, 0.25, 0.20)
				py = float(lvls[i])
		3: # Twin Skybridge + Sky-Club Pod
			var along_x := w >= d
			var sm := w if along_x else d
			var sc := d if along_x else w
			var sw := sm * 0.34
			var sd := sc * 0.70
			var off := sm * 0.28
			for idx in 2:
				var ss := -1.0 if idx == 0 else 1.0
				var hh := h if idx == 0 else h * 0.88
				var pos := Vector3(ss * off, 0, 0) if along_x else Vector3(0, 0, ss * off)
				var pd := Vector2(sw, sd) if along_x else Vector2(sd, sw)
				var sp := _rect(pd.x, pd.y, minf(pd.x, pd.y) * 0.08)
				g.push(Transform3D(Basis.IDENTITY, pos))
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.prism(sp, ph + 0.55, hh, true, false)
				_neon_ring(g, sp, hh - 0.8, pal["neon_a"] if idx == 0 else pal["neon_b"], 2.4, 0.25, 0.20)
				g.pop()
			var by := ph + (h * 0.88 - ph) * 0.64
			var brs := Vector3((off - sw * 0.4) * 2.0 + 2.0, 5.2, sd * 0.38) if along_x else Vector3(sd * 0.38, 5.2, (off - sw * 0.4) * 2.0 + 2.0)
			g.use(G.M_GLASS, pal["glass2"], 2.2)
			g.box(Vector3(0, by, 0), brs)
			g.use(G.M_NEON, pal["neon_b"], 2.6)
			g.box(Vector3(0, by - 2.8, 0), brs * Vector3(1.0, 0.08, 1.05))
		4: # Crystal Diagrid Shard
			var p0 := _rect(w * 0.84, d * 0.84, minf(w, d) * 0.20)
			var p1 := _rect(w * 0.52, d * 0.52, minf(w, d) * 0.14)
			var p2 := _poly_scale(p1, 0.28)
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.slab(p1, p0, h * 0.86, ph + 0.55, false)
			g.use(G.M_GLASS, pal["glass2"], 2.3)
			g.slab(p2, p1, h, h * 0.86, true)
			_neon_ring(g, p1, h * 0.86, pal["neon_a"], 2.5, 0.25, 0.22)
			_spire_needle(g, Vector2.ZERO, h, 32.0, pal, h)
		5: # Bio-Garden Cylinder
			var rx := w * 0.42
			var rz := d * 0.42
			var dp := _ellipse(rx * 2.0, rz * 2.0, 12)
			var rp := _ellipse(rx * 1.5, rz * 1.5, 12)
			var half_gap := minf(4.5, (h - ph) * 0.12)
			var mid_y := ph + (h - ph) * 0.52
			var top_cap := h - minf(4.0, (h - ph) * 0.12)
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.prism(dp, ph + 0.55, mid_y - half_gap, true, false)
			g.prism(dp, mid_y + half_gap, top_cap, true, false)
			g.use(G.M_GLASS, pal["bio_glow"], 2.5)
			g.prism(rp, mid_y - half_gap, mid_y + half_gap, false, false)
			_neon_ring(g, dp, mid_y - half_gap, pal["bio_glow"], 2.8, 0.20, 0.24)
			_neon_ring(g, dp, top_cap - 0.2, pal["neon_w"], 2.5, 0.20, 0.22)
		6: # Galleria Podium + Offset Tower
			var tp := _rect(w * 0.56, d * 0.70, minf(w, d) * 0.08)
			g.push(Transform3D(Basis.IDENTITY, Vector3(w * 0.16, 0, 0)))
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.prism(tp, ph + 0.55, h, true, false)
			_neon_ring(g, tp, h - 1.0, pal["neon_b"], 2.5, 0.25, 0.20)
			g.pop()
		_: # Supertall Portal
			var tp0 := _rect(w * 0.80, d * 0.80, minf(w, d) * 0.12)
			var tp1 := _rect(w * 0.62, d * 0.62, minf(w, d) * 0.10)
			var cap_h7 := minf(16.0, (h - ph) * 0.25)
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.slab(tp1, tp0, h - cap_h7, ph + 0.55, false)
			g.use(G.M_GLASS, pal["glass2"], 2.2)
			g.prism(_poly_scale(tp1, 0.78), h - cap_h7, h, true, false)
			_neon_ring(g, tp1, h - cap_h7 + 0.5, pal["neon_a"], 2.8, 0.28, 0.24)
			_neon_ring(g, _poly_scale(tp1, 0.78), h - 1.0, pal["neon_w"], 2.8, 0.25, 0.24)
			_spire_needle(g, Vector2.ZERO, h, 40.0, pal, h)

	platforms.append({"c": Vector3(0, h + 0.1, 0), "hx": w * 0.24, "hz": d * 0.24, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, h * 0.55, 0), "color": pal["neon_a"], "energy": 2.0, "range": 40.0})
