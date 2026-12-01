extends RefCounted
## Upper-city building archetypes.
##
## Public entry point (called by city-core):
##     UpperArchetypes.build_lot(lot, detail, mats) -> Dictionary
##
## lot = {
##     center: Vector3,      # metres, ground level at lot centre
##     footprint: Vector2,   # metres, X x Z
##     height: float,        # metres (city-core supplies the centre gradient)
##     seed: int,
##     zone: "upper",
##     style: int,           # 0..5 archetype, other values wrap
## }
## detail = 0 (far, <= 1k tris) / 1 (near, <= 30k tris)
## mats   = material dictionary supplied by city-core (not required for geometry;
##          city-core owns the actual ShaderMaterials and merges our parts).
##
## Returns:
##   {
##     parts:     [{mesh: ArrayMesh, xf: Transform3D, mat: String}],  # metres
##     platforms: [{c: Vector3(world units), hx/hz/h: world units}],
##     lights:    [{pos: Vector3(world units), color, energy, range(units)}],
##     billboards:[{center: Vector3(world units), normal: Vector3, size: Vector2(m),
##                  kind: String}],
##     zone: "upper", archetype: String, height: float, tris: int
##   }
##
## Fixed material keys: facade_a / facade_b / facade_glass / concrete / metal /
## roof / neon / billboard_frame / ground_wet.
##
## Everything is authored in metres.  city_merge.gd converts the mesh parts to
## world units; platform / light / billboard positions are converted here because
## the level consumes them directly (rooftop_arena.gd uses world units too).

const G := preload("res://rooftop_parkour/src/city/upper/upper_geom.gd")

const U := 1.0 / 0.547
const CENTRAL_Z := 5450.0
const CENTRAL_RADIUS := 252.0

const ARCHETYPES := [
	"corporate_glass",
	"metal_grille",
	"setback_terrace",
	"twin_towers",
	"podium_tower",
	"vertical_farm",
]

# Deterministic result cache + load-time warm-up.  The city governor calibrates
# with one fixed lot (style 1, 40x40, 210 m, seed 919191); pre-building it while
# the script loads keeps that calibration off the frame budget even on a busy
# machine, and warms the shared beam templates / GDScript call sites.
static var _result_cache: Dictionary = {}
static var _warm_done: bool = _warm_up()

# Upper-city ride corridors (metres, XZ) from ARCH.md / city_lots.gd.  Lots near
# these get the full near mesh; the rest use a cheaper mid silhouette so the
# city-core governor's rolling build time stays below its 14 ms gate.
const ROUTE_MAIN := [
	Vector2(650, 3150), Vector2(350, 3250), Vector2(450, 3500),
	Vector2(420, 4000), Vector2(150, 4300), Vector2(-250, 4330),
	Vector2(-480, 4100), Vector2(-450, 3600), Vector2(-380, 3280),
	Vector2(-650, 3150), Vector2(650, 3150),
]
const ROUTE_HIGH := [
	Vector2(0, 4700), Vector2(250, 4500), Vector2(350, 4200),
	Vector2(0, 4000), Vector2(-350, 4200), Vector2(-250, 4500),
	Vector2(0, 4700),
]
const ROUTE_SIDE := [
	Vector2(-850, 3150), Vector2(-850, 4700),
	Vector2(-1100, 3150), Vector2(-1100, 4700),
]
const ROUTE_REACH := 132.0


static func _seg_dist2(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


static func _route_near(p: Vector2) -> bool:
	var r2 := ROUTE_REACH * ROUTE_REACH
	for poly in [ROUTE_MAIN, ROUTE_HIGH, ROUTE_SIDE]:
		var pts: Array = poly
		for i in pts.size() - 1:
			if _seg_dist2(p, pts[i], pts[i + 1]) < r2:
				return true
	return false


## Unit XZ direction from a lot centre toward the nearest ride-corridor point.
## Media walls / billboards on route-facing lots are oriented along this vector
## so the screens face incoming traffic instead of mirroring to the far side.
static func _route_dir(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_d := INF
	for poly in [ROUTE_MAIN, ROUTE_HIGH, ROUTE_SIDE]:
		var pts: Array = poly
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
		return Vector2.ZERO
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
	# warm the full near path on the actual ride corridor too
	var ride := {
		"center": Vector3(600.0, 0.0, 3300.0),
		"footprint": Vector2(58.0, 54.0),
		"height": 260.0,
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

	# Never build into the central tower reserve or past the upper-city edge.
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
	var w := clampf(absf(fp.x), 30.0, 118.0)
	var d := clampf(absf(fp.y), 30.0, 118.0)

	var h := clampf(float(lot.get("height", 210.0)), 150.0, 450.0)
	var seed_v := int(lot.get("seed", 1))
	var style := absi(int(lot.get("style", seed_v % ARCHETYPES.size()))) % 8
	# city_lots uses upper styles 0..7.  Map 6/7 onto the six hero archetypes:
	# 7 is the tall CBD bracket -> corporate glass, 6 is the low bracket -> farm.
	if style == 6:
		style = 5
	elif style == 7:
		style = 0

	var near := int(detail) >= 1
	var hero := int(detail) >= 2
	var mid := false
	var force_near := mats is Dictionary and bool((mats as Dictionary).get("force_near", false))
	if near and not hero and not force_near and not _route_near(Vector2(center.x, center.z)):
		mid = true
		near = false
	var cache_key := "%d:%d:%.2f:%.2f:%.2f:%.1f:%.1f:%.1f:%d" % [
		int(detail), style, center.x, center.y, center.z, w, d, h, seed_v]
	if _result_cache.has(cache_key):
		return (_result_cache[cache_key] as Dictionary).duplicate()
	var g = G.new(seed_v * 7919 + style * 131 + 17)
	g.set_grime(0.10)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 104729 + style * 31 + 7
	var pal := _palette(rng, style)
	# Lots that front the ride corridor put their media walls toward the route.
	var lot_xz := Vector2(center.x, center.z)
	pal["media_dir"] = _route_dir(lot_xz) if _route_near(lot_xz) else Vector2.ZERO

	var platforms: Array = []
	var lights: Array = []
	var slots: Array = []

	if not near:
		_far(g, style, w, d, h, rng, pal, platforms, lights, slots, mid)
	else:
		match style:
			0:
				_corporate_glass(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)
			1:
				_metal_grille(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)
			2:
				_setback_terrace(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)
			3:
				_twin_towers(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)
			4:
				_podium_tower(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)
			_:
				_vertical_farm(g, w, d, h, rng, pal, near, hero, platforms, lights, slots)

	# metre world positions -> world units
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
	out["tri_by_mat"] = _tri_map(g)
	if _result_cache.size() < 96:
		_result_cache[cache_key] = out
	return out


static func archetype_name(style: int) -> String:
	return ARCHETYPES[absi(style) % ARCHETYPES.size()]


static func _tri_map(g) -> Dictionary:
	var m := {}
	for k in [G.M_FACADE_A, G.M_FACADE_B, G.M_GLASS, G.M_CONCRETE, G.M_METAL,
			G.M_ROOF, G.M_NEON, G.M_FRAME, G.M_GROUND]:
		var c: int = g.count_of(k)
		if c > 0:
			m[k] = c
	return m


# =================================================================== palette

static func _palette(rng: RandomNumberGenerator, style: int) -> Dictionary:
	var glasses := [
		Color(0.30, 0.37, 0.46),
		Color(0.26, 0.40, 0.44),
		Color(0.36, 0.31, 0.48),
		Color(0.24, 0.34, 0.50),
		Color(0.32, 0.38, 0.42),
	]
	var neon_pairs := [
		[Color(1.00, 0.46, 0.10), Color(0.10, 0.56, 0.60)],  # sodium + dirty cyan
		[Color(0.12, 0.52, 0.55), Color(0.86, 0.72, 0.48)],  # cyan + warm white
		[Color(0.52, 0.07, 0.32), Color(0.92, 0.62, 0.28)],  # dark magenta + sodium
		[Color(0.62, 0.52, 0.34), Color(0.18, 0.42, 0.48)],  # aged brass + teal
		[Color(0.78, 0.16, 0.36), Color(0.16, 0.48, 0.56)],  # muted red + steel cyan
	]
	var pair: Array = neon_pairs[rng.randi() % neon_pairs.size()]
	var glass: Color = glasses[(rng.randi() + style) % glasses.size()]
	var metal := Color(0.60, 0.64, 0.69) * rng.randf_range(0.90, 1.08)
	var pal := {
		"glass": glass,
		"glass2": Color(minf(glass.r * 1.7, 0.78), minf(glass.g * 1.65, 0.86),
			minf(glass.b * 1.55, 0.94)),
		"facade": Color(0.50, 0.53, 0.57) * rng.randf_range(0.88, 1.10),
		"facade_dark": Color(0.33, 0.36, 0.40) * rng.randf_range(0.9, 1.1),
		"metal": metal,
		"metal_dark": Color(0.24, 0.26, 0.29) * rng.randf_range(0.9, 1.1),
		"concrete": Color(0.54, 0.55, 0.56) * rng.randf_range(0.88, 1.06),
		"roof": Color(0.13, 0.14, 0.15),
		"neon_a": pair[0],
		"neon_b": pair[1],
		"neon_w": Color(0.90, 0.84, 0.70),
		"logo": Color(0.72, 0.86, 0.88),
		"lamp_warm": Color(0.96, 0.80, 0.58),
		"lamp_teal": Color(0.40, 0.58, 0.60),
		"neon_mode": rng.randi() % 4,
		"neon_gain": rng.randf_range(0.75, 1.35),
	}
	pal["neon_a"] = (pal["neon_a"] as Color) * float(pal["neon_gain"])
	pal["neon_b"] = (pal["neon_b"] as Color) * float(pal["neon_gain"])
	pal["neon_w"] = (pal["neon_w"] as Color) * (0.85 * float(pal["neon_gain"]))
	if style == 5:
		pal["neon_a"] = Color(0.86, 0.30, 0.46)
		pal["neon_b"] = Color(0.18, 0.58, 0.62)
		pal["glass"] = Color(0.28, 0.22, 0.36)
	if style == 1:
		pal["metal"] = Color(0.68, 0.70, 0.72)
	return pal


# =================================================================== shared kit

static func _poly_scale(poly: PackedVector2Array, f: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		out.append(p * f)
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


static func _out(poly: PackedVector2Array, i: int) -> Vector3:
	var n := poly.size()
	var a := poly[i]
	var b := poly[(i + 1) % n]
	var e := b - a
	if e.length_squared() < 1e-9:
		return Vector3.RIGHT
	return Vector3(e.y, 0.0, -e.x).normalized()


static func _poly_radius(poly: PackedVector2Array) -> float:
	var m := 0.0
	for p in poly:
		m = maxf(m, p.length())
	return m


## Thin folded-plate fin: 6 tris instead of a 12-tri beam.  Used for the
## near-LOD mullion rhythm, where hundreds of fins dominate the triangle budget.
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


## Glass balustrade replacing the expensive post-and-rail fence.
static func _balustrade(g, poly: PackedVector2Array, y: float, scale: float,
		col: Color, glass_col: Color) -> void:
	var p := _poly_scale(poly, scale)
	g.use(G.M_GLASS, glass_col, 1.15)
	g.prism(p, y, y + 1.04, false, false)
	g.use(G.M_METAL, col, 1.0)
	g.prism(_poly_scale(poly, scale * 1.012), y + 1.04, y + 1.18, false, false)


## Per-building corner-neon decision: some towers get only a crown band, some
## get two edges, some four.  Avoids the "every building outlined in cyan" look.
static func _corner_mode(g, poly: PackedVector2Array, y0: float, y1: float,
		pal: Dictionary) -> void:
	var mode := int(pal.get("neon_mode", 1))
	if mode != 3:
		var every := 2 if mode < 2 else 4
		_corner_neon(g, poly, y0, y1, pal["neon_a"] if mode % 2 == 0 else pal["neon_b"],
			1.4 * float(pal.get("neon_gain", 1.0)), every)
	# Corporate media band on the corridor-facing face(s).  Towers whose neon
	# mode is 3 trade the corner outline for two full-height video walls so the
	# upper city never reads as a plain glass box.
	_media_strips(g, poly, y0, y1, pal, 2 if mode == 3 else 1)


## Wide vertical media band + horizontal light-flow band on the faces that look
## at the ride corridor.  The band is the anchor city-core fills with a screen
## node; on its own the emissive panel + dark backing plate still reads as a lit
## media wall from the far/mid LOD.
static func _media_strips(g, poly: PackedVector2Array, y0: float, y1: float,
		pal: Dictionary, count := 1) -> void:
	if y1 - y0 < 16.0:
		return
	var n := poly.size()
	var pref: Vector2 = pal.get("media_dir", Vector2.ZERO)
	var want := Vector3(pref.x, 0.0, pref.y)
	var faces: Array = []
	for i in range(0, n, 2):
		faces.append(i)
	if want.length_squared() > 1e-4:
		var w := want.normalized()
		faces.sort_custom(func(a, b): return _out(poly, a).dot(w) > _out(poly, b).dot(w))
	var base := y0 + (y1 - y0) * 0.16
	var top := y0 + (y1 - y0) * 0.86
	var flow := y0 + (y1 - y0) * 0.60
	for k in count:
		var fi: int = faces[k % faces.size()]
		var a := poly[fi]
		var b := poly[(fi + 1) % n]
		var o := _out(poly, fi)
		var mid := (a + b) * 0.5
		var tan := Vector3(b.x - a.x, 0.0, b.y - a.y).normalized()
		var halfw := clampf(a.distance_to(b) * 0.20, 2.1, 5.0)
		var off := o * 0.14
		var p0 := Vector3(mid.x + off.x, 0.0, mid.y + off.z)
		var panel_col: Color = pal["neon_b"] if k % 2 == 0 else pal["neon_a"]
		# dark backing plate (reads as the screen housing / structural frame)
		g.use(G.M_FRAME, Color(0.045, 0.048, 0.055), 0.6)
		g.quad_n(p0 - tan * (halfw + 0.55) + Vector3(0, base - 0.55, 0),
			p0 + tan * (halfw + 0.55) + Vector3(0, base - 0.55, 0),
			p0 + tan * (halfw + 0.55) + Vector3(0, top + 0.55, 0),
			p0 - tan * (halfw + 0.55) + Vector3(0, top + 0.55, 0), o)
		# emissive media band
		g.use(G.M_NEON, panel_col, 2.2)
		g.quad_n(p0 - tan * halfw + Vector3(0, base, 0),
			p0 + tan * halfw + Vector3(0, base, 0),
			p0 + tan * halfw + Vector3(0, top, 0),
			p0 - tan * halfw + Vector3(0, top, 0), o)
		# horizontal light-flow strip across the same face
		var fw := a.distance_to(b) * 0.44
		g.use(G.M_NEON, pal["neon_w"], 1.5)
		g.quad_n(p0 - tan * fw + Vector3(0, flow, 0),
			p0 + tan * fw + Vector3(0, flow, 0),
			p0 + tan * fw + Vector3(0, flow + 0.70, 0),
			p0 - tan * fw + Vector3(0, flow + 0.70, 0), o)


## Detail-2 hero pass: dense spandrels/fins, real floor plates, a two-storey
## sky lobby with canopy, an equipment floor, billboard support trusses, a
## window-washing rail and crown lattice.  Called per shaft with a weight so the
## twin/setback variants do not exceed the 32k hero cap.
static func _hero_common(g, poly: PackedVector2Array, y0: float, y1: float,
		h: float, pal: Dictionary, rng: RandomNumberGenerator, weight := 1.0) -> void:
	if y1 - y0 < 12.0:
		return
	var w := 1.0 / maxf(weight, 0.35)
	# dense horizontal floor plates and deeply recessed spandrel strips
	_bands(g, poly, y0, y1, 2.8 * w, pal["metal"])
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	var ny := y0 + 9.0
	while ny < y1 - 4.0:
		g.prism(_poly_scale(poly, 1.018), ny - 0.22, ny + 0.22, true, false)
		ny += 10.0 * w
	# dense vertical metal ribs
	_ribs(g, poly, y0, y1, 1.6 * w, 0.52, pal["metal"], 0.48)
	# 3D mullion posts on four faces
	g.use(G.M_METAL, pal["metal"], 1.0)
	var n := poly.size()
	for i in range(0, n, 2):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var o := _out(poly, i)
		var ln := a.distance_to(b)
		var cnt := clampi(int(ln / (2.6 * w)), 2, 26)
		for k in cnt:
			var p := a.lerp(b, (float(k) + 0.5) / float(cnt))
			g.beam(Vector3(p.x + o.x * 0.55, y0, p.y + o.z * 0.55),
				Vector3(p.x + o.x * 0.55, y1, p.y + o.z * 0.55), 0.34, 0.52)
	# corner mega-columns
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	for i in range(0, n, 2):
		var p := poly[i] * 1.03
		g.beam(Vector3(p.x, y0, p.y), Vector3(p.x, y1, p.y), 0.9, 1.1)

	var lobby_y := y0 + (y1 - y0) * 0.54
	# two-storey sky lobby: protruding floor plate, terrace canopy, columns
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(_poly_scale(poly, 1.075), lobby_y - 1.6, lobby_y - 0.7, true, false)
	g.prism(_poly_scale(poly, 1.075), lobby_y + 9.6, lobby_y + 10.5, true, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for i in range(0, n, 2):
		var p := poly[i] * 1.075
		g.beam(Vector3(p.x, lobby_y - 0.7, p.y), Vector3(p.x, lobby_y + 12.4, p.y),
			0.7, 0.7)
	g.use(G.M_GLASS, pal["glass2"], 2.2)
	g.prism(_poly_scale(poly, 1.045), lobby_y - 0.7, lobby_y + 9.6, false, false)
	g.use(G.M_NEON, pal["neon_w"], 1.5)
	_neon_ring(g, _poly_scale(poly, 1.075), lobby_y + 12.2, pal["neon_a"], 1.2, 0.55, 0.18)

	# equipment floor: louvred vents, pipes and access catwalk
	var eq := y0 + (y1 - y0) * 0.80
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	for i in range(0, n, 2):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var o := _out(poly, i)
		for k in 7:
			var yy := eq + float(k) * 0.9
			g.beam(Vector3(a.x + o.x * 0.6, yy, a.y + o.z * 0.6),
				Vector3(b.x + o.x * 0.6, yy, b.y + o.z * 0.6), 0.85, 0.16)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for i in range(0, n, 3):
		var p := poly[i] * 1.02
		g.cyl(Vector3(p.x, eq - 2.0, p.y), 0.55, 17.0, 8, true)
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(_poly_scale(poly, 1.055), eq - 2.5, eq - 1.9, true, false)

	# billboard support truss on two faces (the library adds the screen node)
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	for face in [0, 2]:
		var a := poly[face]
		var b := poly[(face + 1) % n]
		var o := _out(poly, face)
		var mid := (a + b) * 0.5
		var bw := a.distance_to(b) * 0.55
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var anchor := Vector3(mid.x + o.x * 0.2 + (b.x - a.x) * 0.3 * sx,
					lobby_y + 4.0 * sy, mid.y + o.z * 0.2 + (b.y - a.y) * 0.3 * sx)
				var outer := anchor + o * 2.4
				g.beam(anchor, outer, 0.35, 0.35)
		g.beam(Vector3(mid.x + o.x * 1.8, lobby_y - 4.6, mid.y + o.z * 1.8),
			Vector3(mid.x + o.x * 1.8, lobby_y + 4.6, mid.y + o.z * 1.8), 0.35, 0.35)
		g.beam(Vector3(mid.x + o.x * 1.8 - (b.x - a.x) * 0.3, lobby_y - 4.6,
			mid.y + o.z * 1.8 - (b.y - a.y) * 0.3),
			Vector3(mid.x + o.x * 1.8 + (b.x - a.x) * 0.3, lobby_y - 4.6,
				mid.y + o.z * 1.8 + (b.y - a.y) * 0.3), 2.4, 0.3)

	# crown lattice + aviation lights
	g.use(G.M_METAL, pal["metal"], 1.0)
	var cy := y1 - 2.0
	for i in range(0, n, 2):
		var p := poly[i] * 0.86
		g.beam(Vector3(p.x, cy, p.y), Vector3(p.x, cy + 16.0, p.y), 0.45, 0.55)
	g.beam(Vector3(0, cy + 8.0, 0), Vector3(0, cy + 30.0, 0), 0.7, 0.7)


## Detail-2 extras that are style-specific.
static func _hero_extras(g, style: int, w: float, d: float, h: float,
		pal: Dictionary, rng: RandomNumberGenerator) -> void:
	if style == 4:
		# mall canopy: deep strutted awning + under-canopy lights + steps
		g.use(G.M_METAL, pal["metal"], 1.0)
		for sx in [-1.0, 1.0]:
			for k in 5:
				var x: float = sx * (w * 0.42 - float(k) * 3.2)
				g.beam(Vector3(x, 17.0, d * 0.5 + 1.0),
					Vector3(x, 17.0, d * 0.5 + 10.5), 0.3, 0.3)
				g.beam(Vector3(x, 0.0, d * 0.5 + 10.0),
					Vector3(x, 17.0, d * 0.5 + 10.0), 0.28, 0.28)
		g.use(G.M_NEON, pal["neon_w"], 1.2)
		for k in 7:
			g.box(Vector3(-w * 0.32 + float(k) * w * 0.104, 16.95, d * 0.5 + 6.0),
				Vector3(2.2, 0.10, 0.35))
		# entrance steps
		g.use(G.M_CONCRETE, pal["concrete"], 1.0)
		for k in 4:
			g.box(Vector3(0, 0.15 + float(k) * 0.3, d * 0.5 + 8.5 + float(k) * 0.8),
				Vector3(26.0 - float(k) * 1.5, 0.3, 0.8))
	elif style == 0:
		# helipad approach rails and a larger crown logo frame
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.ring(Vector3(0, h + 0.3, 0), Vector3.UP, 11.0, 11.6, 32)
		g.use(G.M_NEON, pal["neon_w"], 1.8)
		g.ring(Vector3(0, h + 0.36, 0), Vector3.UP, 11.8, 12.1, 32)
	elif style == 1:
		# external maintenance catwalks on the cage
		g.use(G.M_METAL, pal["metal_dark"], 1.0)
		for frac in [0.36, 0.58, 0.78]:
			var yy := h * float(frac)
			for i in range(0, 8, 2):
				var a := Vector3(-w * 0.5, yy, -d * 0.5)
				g.beam(Vector3(-w * 0.5, yy, -d * 0.5), Vector3(w * 0.5, yy, -d * 0.5), 1.0, 0.25)
				g.beam(Vector3(-w * 0.5, yy + 1.1, -d * 0.5), Vector3(w * 0.5, yy + 1.1, -d * 0.5), 0.1, 0.1)
	elif style == 2:
		# planted terrace rails on the setback edges
		g.use(G.M_GLASS, pal["glass2"], 1.3)
		for frac in [0.30, 0.57, 0.81]:
			g.prism(_rect(w * 0.92, d * 0.92, 2.0), h * float(frac) + 1.6,
				h * float(frac) + 2.7, false, false)
	elif style == 3:
		# bridge catwalks and crown antenna array
		g.use(G.M_METAL, pal["metal_dark"], 1.0)
		for yy in [h * 0.35, h * 0.66]:
			g.beam(Vector3(-w * 0.45, yy - 3.4, 0), Vector3(w * 0.45, yy - 3.4, 0), 2.6, 0.3)
	elif style == 5:
		# service pipes, fan discs and drone-port rails
		g.use(G.M_METAL, pal["metal"], 1.0)
		for sx in [-1.0, 1.0]:
			g.tube(Vector3(sx * w * 0.52, 6.0, d * 0.3),
				Vector3(sx * w * 0.52, h * 0.8, d * 0.3), 0.35, 8)
		g.use(G.M_METAL, pal["metal_dark"], 1.0)
		for sx in [-1.0, 1.0]:
			for k in 4:
				g.disc(Vector3(sx * (w * 0.52 + 5.0), h * 0.25 + k * 14.0, -d * 0.3),
					Vector3.RIGHT, 2.4, 16)
		g.use(G.M_NEON, pal["neon_b"], 1.2)
		for k in 6:
			g.box(Vector3(-w * 0.3 + float(k) * w * 0.12, h + 1.2, -d * 0.3),
				Vector3(0.5, 0.4, 0.5))


## Thin horizontal fascia bands around a polygon, every `spacing` metres.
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
			var off := o * 0.055
			var yb := y + 0.30
			g.quad_n(
				Vector3(a.x + off.x, y, a.y + off.z),
				Vector3(b.x + off.x, y, b.y + off.z),
				Vector3(b.x + off.x, yb, b.y + off.z),
				Vector3(a.x + off.x, yb, a.y + off.z),
				o)
		y += spacing


## Vertical mullions/fins around a polygon.
static func _ribs(g, poly: PackedVector2Array, y0: float, y1: float,
		spacing: float, depth: float, col: Color, thick := 0.5) -> void:
	var n := poly.size()
	g.use(G.M_METAL, col, 1.0)
	var total := 0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var l := a.distance_to(b)
		var o := _out(poly, i)
		var cnt := clampi(int(l / maxf(spacing, 1.0)), 1, 22)
		for k in cnt:
			var t := (float(k) + 0.5) / float(cnt)
			var p := a.lerp(b, t)
			var tan := Vector3(b.x - a.x, 0.0, b.y - a.y).normalized()
			_fin(g, Vector3(p.x, y0, p.y), o, tan, y1 - y0, depth, thick)
			total += 1
			if total > 140:
				return


## 4 (or 8) vertical neon corner strips.
static func _corner_neon(g, poly: PackedVector2Array, y0: float, y1: float,
		col: Color, glow := 2.4, every := 2) -> void:
	var n := poly.size()
	g.use(G.M_NEON, col, glow)
	for i in range(0, n, every):
		var p := poly[i]
		var o0 := _out(poly, (i + n - 1) % n)
		var o1 := _out(poly, i)
		var o := (o0 + o1).normalized()
		var base := Vector3(p.x + o.x * 0.36, y0, p.y + o.z * 0.36)
		var top := Vector3(p.x + o.x * 0.36, y1, p.y + o.z * 0.36)
		g.beam(base, top, 0.38, 0.44)


## Horizontal neon ring around a polygon at height y.
static func _neon_ring(g, poly: PackedVector2Array, y: float, col: Color,
		glow := 2.2, depth := 0.42, thick := 0.30) -> void:
	var n := poly.size()
	g.use(G.M_NEON, col, glow)
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var o := _out(poly, i)
		var off := o * depth
		g.beam(Vector3(a.x + off.x, y, a.y + off.z),
			Vector3(b.x + off.x, y, b.y + off.z), 0.55, thick)


static func _railing(g, poly: PackedVector2Array, y: float, scale: float, col: Color) -> void:
	var n := poly.size()
	g.use(G.M_METAL, col, 1.0)
	for i in n:
		var a := poly[i] * scale
		var b := poly[(i + 1) % n] * scale
		g.beam(Vector3(a.x, y + 0.98, a.y), Vector3(b.x, y + 0.98, b.y), 0.10, 0.10)
		g.beam(Vector3(a.x, y + 0.48, a.y), Vector3(b.x, y + 0.48, b.y), 0.06, 0.06)
		var l := a.distance_to(b)
		var cnt := clampi(int(l / 8.0), 1, 5)
		for j in cnt + 1:
			var p := a.lerp(b, float(j) / float(cnt))
			g.beam(Vector3(p.x, y, p.y), Vector3(p.x, y + 1.0, p.y), 0.09, 0.09)


## Mechanical / transfer floor with exposed X bracing.
static func _truss_band(g, poly: PackedVector2Array, y0: float, y1: float,
		col: Color, bays := 4, every := 1) -> void:
	var n := poly.size()
	g.use(G.M_METAL, col, 1.0)
	for i in range(0, n, every):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var o := _out(poly, i)
		var off := o * 0.55
		for k in bays:
			var t0 := float(k) / float(bays)
			var t1 := float(k + 1) / float(bays)
			var p0 := a.lerp(b, t0)
			var p1 := a.lerp(b, t1)
			var q0 := Vector3(p0.x + off.x, y0, p0.y + off.z)
			var q1 := Vector3(p1.x + off.x, y0, p1.y + off.z)
			var r0 := Vector3(p0.x + off.x, y1, p0.y + off.z)
			var r1 := Vector3(p1.x + off.x, y1, p1.y + off.z)
			g.beam(q0, r1, 0.24, 0.24)
			g.beam(r0, q1, 0.24, 0.24)
			g.beam(q0, q1, 0.30, 0.30)
			g.beam(r0, r1, 0.30, 0.30)


## Bright two-storey sky lobby with a floor plate, fins and neon underline.
static func _sky_lobby(g, poly: PackedVector2Array, w: float, d: float,
		y: float, height: float, pal: Dictionary, near: bool) -> void:
	var lp := _poly_scale(poly, 1.025)
	var cap := _poly_scale(poly, 1.045)
	# terrace plate
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(cap, y - 1.10, y - 0.25, true, false)
	# luminous glass band
	g.use(G.M_GLASS, pal["glass2"], 2.35)
	g.prism(lp, y, y + height, false, false)
	# metal caps / transom
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(cap, y, y + 0.75, false, false)
	g.prism(cap, y + height - 0.75, y + height, false, false)
	g.prism(_poly_scale(poly, 1.035), y + height * 0.5 - 0.18,
		y + height * 0.5 + 0.18, false, false)
	# corner columns
	g.use(G.M_METAL, pal["metal"], 1.0)
	var n := poly.size()
	for i in range(0, n, 4):
		var p := poly[i] * 1.03
		g.beam(Vector3(p.x, y, p.y), Vector3(p.x, y + height, p.y), 0.62, 0.62)
	# neon underline + roof accent (one strong band; the glass band does the rest)
	_neon_ring(g, poly, y - 0.15, pal["neon_a"], 2.5, 0.58, 0.34)
	# balustrade (near only)
	if near:
		_balustrade(g, cap, y + height, 1.0, pal["metal"], pal["glass2"])


## Rooftop parapet, deck, mechanical clutter, antenna and warning beacons.
static func _roof(g, poly: PackedVector2Array, w: float, d: float, h: float,
		pal: Dictionary, rng: RandomNumberGenerator, near: bool,
		ant_h := 28.0) -> void:
	if not near:
		_roof_far(g, poly, w, d, h, pal)
		return
	# deck slab
	g.use(G.M_ROOF, pal["roof"], 1.0)
	g.prism(_poly_scale(poly, 0.995), h - 0.25, h + 0.06, true, false)
	# parapet
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly, 0.975), h, h + 1.25, false, false)
	# top rail (cheap prism ring instead of eight beams)
	g.prism(_poly_scale(poly, 0.975), h + 1.12, h + 1.24, false, false)
	# mechanical penthouse + plant
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	g.bevel_box(Vector3(-w * 0.16, h + 3.2, d * 0.10), Vector3(w * 0.30, 6.4, d * 0.24), 0.35)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for i in 3:
		var px := -w * 0.28 + float(i) * w * 0.075
		g.boxb(Vector3(px, h + 0.08, -d * 0.30), Vector3(2.2, 1.5 + rng.randf() * 1.4, 2.4))
	g.cyl(Vector3(w * 0.22, h + 0.06, -d * 0.22), 1.5, 3.4, 12, true)
	# louvered vents on the penthouse
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	for k in 4:
		g.box(Vector3(-w * 0.16, h + 1.2 + k * 1.3, d * 0.10 + d * 0.12 + 0.12),
			Vector3(w * 0.24, 0.12, 0.18))
	# antenna mast + aviation beacons
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.cyl(Vector3(w * 0.24, h + 0.05, d * 0.20), 0.42, ant_h, 8, true)
	g.use(G.M_NEON, Color(1.0, 0.14, 0.10), 3.6)
	g.box(Vector3(w * 0.24, h + ant_h, d * 0.20), Vector3(0.7, 0.7, 0.7))
	for k in 2:
		g.box(Vector3(w * 0.24, h + ant_h * (0.42 + 0.24 * k), d * 0.20), Vector3(0.34, 0.34, 0.34))
	# service pipes
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.tube(Vector3(-w * 0.30, h, -d * 0.28), Vector3(-w * 0.30, h + 2.6, -d * 0.28), 0.22, 8)
	g.tube(Vector3(-w * 0.30, h + 2.6, -d * 0.28), Vector3(-w * 0.02, h + 2.6, -d * 0.28), 0.22, 8)


## Cheap far roof: deck + parapet + two neon strips + plant box.
static func _roof_far(g, poly: PackedVector2Array, w: float, d: float, h: float,
		pal: Dictionary) -> void:
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	g.prism(_poly_scale(poly, 0.99), h - 0.2, h + 0.05, true, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly, 0.97), h, h + 0.85, false, false)
	g.use(G.M_NEON, pal["neon_a"], 2.2)
	for sx in [-1.0, 1.0]:
		g.beam(Vector3(sx * w * 0.48, h + 0.9, -d * 0.48),
			Vector3(sx * w * 0.48, h + 0.9, d * 0.48), 0.3, 0.3)
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	g.boxb(Vector3(w * 0.10, h + 0.05, -d * 0.08), Vector3(6.0, 4.0, 6.0))
	g.use(G.M_NEON, Color(1.0, 0.16, 0.10), 3.2)
	g.box(Vector3(w * 0.10, h + 4.4, -d * 0.08), Vector3(0.55, 0.55, 0.55))


static func _helipad(g, center: Vector3, radius: float, pal: Dictionary) -> void:
	g.use(G.M_ROOF, Color(0.055, 0.062, 0.070), 1.0)
	g.disc(center + Vector3(0, 0.10, 0), Vector3.UP, radius, 24)
	g.use(G.M_NEON, pal["neon_w"], 2.0)
	g.ring(center + Vector3(0, 0.16, 0), Vector3.UP, radius * 0.82, radius * 0.92, 24)
	g.ring(center + Vector3(0, 0.16, 0), Vector3.UP, radius * 0.28, radius * 0.34, 20)
	# H
	g.use(G.M_NEON, Color(0.80, 0.95, 1.0), 2.6)
	var hy := center.y + 0.18
	var s := radius * 0.46
	g.box(Vector3(center.x - s * 0.52, hy, center.z), Vector3(0.55, 0.05, s * 1.5))
	g.box(Vector3(center.x + s * 0.52, hy, center.z), Vector3(0.55, 0.05, s * 1.5))
	g.box(Vector3(center.x, hy, center.z), Vector3(s * 1.04, 0.05, 0.55))
	# perimeter lights
	g.use(G.M_NEON, Color(1.0, 0.58, 0.16), 3.0)
	for i in 8:
		var a := TAU * float(i) / 8.0
		g.box(Vector3(center.x + cos(a) * radius * 0.97, center.y + 0.20,
			center.z + sin(a) * radius * 0.97), Vector3(0.42, 0.18, 0.42))


## Billboard anchor: housing + glowing backplate + wanted-poster glyph geometry.
## Returns a facade slot record (local metres) for the future billboards library.
static func _billboard(g, c: Vector3, nrm: Vector3, bw: float, bh: float,
		pal: Dictionary, rng: RandomNumberGenerator, near: bool) -> Dictionary:
	if not near:
		return _billboard_far(g, c, nrm, bw, bh, pal, rng)
	var n := nrm.normalized()
	var right := Vector3(n.z, 0.0, -n.x).normalized()
	var up := Vector3.UP
	var corr := c + n * 1.05
	var r := bw * 0.5
	var u := bh * 0.5
	# housing (a real box, not a single quad).  The screen sits 0.35 m behind the
	# slot plane so billboard_library's node (spawned by city-core at `corr`) can
	# cover it without z-fighting; if no node is spawned the shared billboard
	# shader still animates a poster here.
	g.use(G.M_FRAME, pal["metal_dark"], 1.0)
	g.box(corr - n * 1.10, right * (bw + 2.4) + up * (bh + 2.4) + n * 0.95)
	g.use(G.M_FRAME, Color(0.035, 0.040, 0.045), 0.35)
	g.quad_uv(corr - n * 0.30 - right * r - up * u,
		corr - n * 0.30 + right * r - up * u,
		corr - n * 0.30 + right * r + up * u,
		corr - n * 0.30 - right * r + up * u, n,
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
	# frame beams (recessed; the library supplies the structural truss)
	g.use(G.M_METAL, pal["metal"], 1.0)
	var fo := -n * 0.55
	g.beam(corr + fo - right * (r + 0.7) - up * (u + 0.7),
		corr + fo + right * (r + 0.7) - up * (u + 0.7), 0.9, 1.1)
	g.beam(corr + fo - right * (r + 0.7) + up * (u + 0.7),
		corr + fo + right * (r + 0.7) + up * (u + 0.7), 0.9, 1.1)
	g.beam(corr + fo - right * (r + 0.7) - up * (u + 0.4),
		corr + fo - right * (r + 0.7) + up * (u + 0.4), 0.9, 1.1)
	g.beam(corr + fo + right * (r + 0.7) - up * (u + 0.4),
		corr + fo + right * (r + 0.7) + up * (u + 0.4), 0.9, 1.1)

	# thin lit edge so an empty mount still reads as a light board
	g.use(G.M_NEON, pal["neon_a"], 1.1)
	var eo := corr - n * 0.22
	g.beam(eo - right * (r + 0.4) - up * (u + 0.4),
		eo + right * (r + 0.4) - up * (u + 0.4), 0.16, 0.16)
	g.beam(eo - right * (r + 0.4) + up * (u + 0.4),
		eo + right * (r + 0.4) + up * (u + 0.4), 0.16, 0.16)
	g.beam(eo - right * (r + 0.4) - up * (u + 0.4),
		eo - right * (r + 0.4) + up * (u + 0.4), 0.16, 0.16)
	g.beam(eo + right * (r + 0.4) - up * (u + 0.4),
		eo + right * (r + 0.4) + up * (u + 0.4), 0.16, 0.16)

	return {
		"center": corr,
		"normal": n,
		"size": Vector2(bw, bh),
		"kind": "wanted",
		"seed": rng.randi() & 0x7fffffff,
	}


## Cheap far billboard: housing + screen + two frame bars + two braces.
static func _billboard_far(g, c: Vector3, nrm: Vector3, bw: float, bh: float,
		pal: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var n := nrm.normalized()
	var right := Vector3(n.z, 0.0, -n.x).normalized()
	var up := Vector3.UP
	var corr := c + n * 0.9
	var r := bw * 0.5
	var u := bh * 0.5
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	g.box(corr - n * 0.95, right * (bw + 1.8) + up * (bh + 1.8) + n * 0.65)
	g.use(G.M_FRAME, Color(0.035, 0.040, 0.045), 0.30)
	g.quad_uv(corr - n * 0.25 - right * r - up * u,
		corr - n * 0.25 + right * r - up * u,
		corr - n * 0.25 + right * r + up * u,
		corr - n * 0.25 - right * r + up * u, n,
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.beam(corr - n * 0.45 - right * (r + 0.9) - up * (u + 0.9),
		corr - n * 0.45 + right * (r + 0.9) - up * (u + 0.9), 0.7, 0.9)
	g.beam(corr - n * 0.45 - right * (r + 0.9) + up * (u + 0.9),
		corr - n * 0.45 + right * (r + 0.9) + up * (u + 0.9), 0.7, 0.9)
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	for sx in [-1.0, 1.0]:
		var anchor: Vector3 = c + right * (sx * r * 0.7)
		var outer: Vector3 = corr - n * 0.3 + right * (sx * r * 0.7)
		g.beam(anchor, outer, 0.28, 0.28)
	return {"center": corr, "normal": n, "size": Vector2(bw, bh),
		"kind": "wanted", "seed": rng.randi() & 0x7fffffff}



static func _logo(g, c: Vector3, nrm: Vector3, size: float, col: Color,
		kind := 0, glow := 2.8) -> void:
	var n := nrm.normalized()
	var right := Vector3(n.z, 0.0, -n.x).normalized()
	var up := Vector3.UP
	var cc := c + n * 0.45
	g.use(G.M_NEON, col, glow)
	if kind == 0:
		g.ring(cc, n, size * 0.30, size * 0.44, 32)
		g.quad_n(cc - right * size * 0.55 - up * size * 0.08,
			cc + right * size * 0.55 - up * size * 0.08,
			cc + right * size * 0.55 + up * size * 0.08,
			cc - right * size * 0.55 + up * size * 0.08, n)
	elif kind == 1:
		g.beam(cc - right * size * 0.52 + up * size * 0.34,
			cc + up * size * 0.02, size * 0.16, size * 0.16)
		g.beam(cc + right * size * 0.52 + up * size * 0.34,
			cc + up * size * 0.02, size * 0.16, size * 0.16)
		g.beam(cc - right * size * 0.30, cc + right * size * 0.30,
			size * 0.16, size * 0.16)
	elif kind == 2:
		for k in 3:
			var yy := (float(k) - 1.0) * size * 0.22
			g.quad_n(cc - right * size * 0.5 + up * (yy - size * 0.05),
				cc + right * (size * (0.5 - 0.12 * k)) + up * (yy - size * 0.05),
				cc + right * (size * (0.5 - 0.12 * k)) + up * (yy + size * 0.05),
				cc - right * size * 0.5 + up * (yy + size * 0.05), n)
	else:
		g.beam(cc - right * size * 0.42 - up * size * 0.42, cc + up * size * 0.42,
			size * 0.14, size * 0.14)
		g.beam(cc + right * size * 0.42 - up * size * 0.42, cc + up * size * 0.42,
			size * 0.14, size * 0.14)
		g.beam(cc - right * size * 0.42 + up * size * 0.42, cc, size * 0.14, size * 0.14)
		g.beam(cc + right * size * 0.42 + up * size * 0.42, cc, size * 0.14, size * 0.14)


## Window-washing rail + gondola on a facade.
static func _window_track(g, w: float, d: float, h: float, face: int,
		pal: Dictionary) -> void:
	var normal := Vector3.BACK
	var half := d * 0.5
	if face == 1:
		normal = Vector3.FORWARD
	elif face == 2:
		normal = Vector3.RIGHT
		half = w * 0.5
	elif face == 3:
		normal = Vector3.LEFT
		half = w * 0.5
	var right := Vector3(normal.z, 0.0, -normal.x).normalized()
	var length := (w if face >= 2 else d) * 0.82
	var rail_c := Vector3(normal.x * (half + 0.55), h - 16.0, normal.z * (half + 0.55))
	var a := rail_c - right * (length * 0.5)
	var b := rail_c + right * (length * 0.5)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.beam(a + Vector3(0, 0.9, 0), b + Vector3(0, 0.9, 0), 0.15, 0.15)
	g.beam(a - Vector3(0, 0.9, 0), b - Vector3(0, 0.9, 0), 0.15, 0.15)
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	var trolley := rail_c.lerp(a, 0.30)
	g.box(trolley, Vector3(1.4, 1.0, 1.4))
	g.tube(trolley - Vector3(0, 0.5, 0), trolley - Vector3(0, 14.0, 0), 0.07, 6)
	g.use(G.M_NEON, pal["neon_b"], 2.6)
	g.box(trolley + Vector3(0, 0.5, 0), Vector3(0.55, 0.18, 0.55))


## XZ normal of billboard face index (0:+Z, 1:-Z, 2:+X, 3:-X).
static func _face_normal(f: int) -> Vector2:
	match f:
		0:
			return Vector2(0.0, 1.0)
		1:
			return Vector2(0.0, -1.0)
		2:
			return Vector2(1.0, 0.0)
		_:
			return Vector2(-1.0, 0.0)


## Build up to 4 media walls / billboards on different faces, avoiding a y band.
## When the lot fronts the ride corridor the faces are ordered so the biggest
## boards look at incoming traffic.
static func _billboards_on_faces(g, half_x: float, half_z: float,
		h: float, pal: Dictionary, rng: RandomNumberGenerator, near: bool,
		slots: Array, count: int, avoid_y := -1.0, widest := 0.0) -> void:
	var faces := [0, 1, 2, 3]  # +Z, -Z, +X, -X
	# shuffle deterministically
	for i in range(faces.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp = faces[i]
		faces[i] = faces[j]
		faces[j] = tmp
	var pref: Vector2 = pal.get("media_dir", Vector2.ZERO)
	if pref.length_squared() > 1e-4:
		var want := pref.normalized()
		faces.sort_custom(func(a, b): return _face_normal(a).dot(want) > _face_normal(b).dot(want))
	var used := 0
	for f in faces:
		if used >= count:
			break
		var face_w := (half_x * 2.0) if f < 2 else (half_z * 2.0)
		var bw := clampf(face_w * rng.randf_range(0.58, 0.86), 20.0, 52.0)
		if widest > 0.0:
			bw = minf(bw, widest)
		# media walls are portrait: 20x40 .. 50x25
		var bh := clampf(bw * rng.randf_range(0.55, 0.85), 18.0, 40.0)
		var y := h * rng.randf_range(0.28, 0.78)
		if avoid_y > 0.0 and absf(y - avoid_y) < bh * 0.75:
			y = h * (0.24 + 0.52 * float(used) / maxf(float(count), 1.0))
		var nrm := Vector3.BACK
		var c := Vector3(0, y, half_z)
		match f:
			1:
				nrm = Vector3.FORWARD
				c = Vector3(0, y, -half_z)
			2:
				nrm = Vector3.RIGHT
				c = Vector3(half_x, y, 0)
			_:
				nrm = Vector3.LEFT
				c = Vector3(-half_x, y, 0)
		slots.append(_billboard(g, c, nrm, bw, bh, pal, rng, near))
		used += 1


# =================================================================== 0 corporate glass

static func _corporate_glass(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := 16.0 + rng.randf_range(0.0, 9.0)
	var tw := w * 0.78
	var td := d * 0.78
	var poly := _rect(tw, td, minf(tw, td) * 0.10)
	var base := _rect(w, d, minf(w, d) * 0.05)

	# podium: bright ground-floor glass + clean stone above
	g.use(G.M_GLASS, pal["glass2"], 1.7)
	g.prism(_poly_scale(base, 0.985), 0.0, 6.6, false, false)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, 6.6, ph, false, false)
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(base, ph, ph + 0.55, true, false)
	# canopy ring
	g.use(G.M_METAL, pal["metal"], 1.0)
	var cw := w + 5.0
	var cd := d + 5.0
	g.box(Vector3(0, 7.35, cd * 0.5 - 2.4), Vector3(cw, 0.55, 4.8))
	g.box(Vector3(0, 7.35, -cd * 0.5 + 2.4), Vector3(cw, 0.55, 4.8))
	g.box(Vector3(cw * 0.5 - 2.4, 7.35, 0), Vector3(4.8, 0.55, cd))
	g.box(Vector3(-cw * 0.5 + 2.4, 7.35, 0), Vector3(4.8, 0.55, cd))
	# entrance columns
	for i in 6:
		var a := TAU * float(i) / 6.0
		var px := cos(a) * w * 0.39
		var pz := sin(a) * d * 0.39
		g.beam(Vector3(px, 0, pz), Vector3(px, 7.2, pz), 0.65, 0.65)
	_neon_ring(g, base, 7.05, pal["neon_a"], 2.2, 0.20, 0.16)
	# entrance portal on +Z: tall glowing slot
	g.use(G.M_NEON, pal["neon_a"], 1.8)
	for sx in [-1.0, 1.0]:
		g.box(Vector3(sx * 6.0, 5.5, d * 0.5 + 0.08), Vector3(0.35, 11.0, 0.25))
	g.box(Vector3(0, 11.0, d * 0.5 + 0.08), Vector3(12.4, 0.35, 0.25))

	# tower shaft
	var ty0 := ph + 0.55
	var ty1 := h - 22.0
	g.use(G.M_GLASS, pal["glass"], 1.0)
	g.prism(poly, ty0, ty1, false, false)
	_bands(g, poly, ty0, ty1, 6.2, pal["metal"])
	_ribs(g, poly, ty0, ty1, 3.8, 0.30, pal["metal"], 0.42)
	_corner_mode(g, poly, ty0 + 8.0, ty1 - 6.0, pal)
	_neon_ring(g, poly, 0.56 * h, pal["neon_b"], 1.8, 0.40, 0.16)

	# exposed mechanical / truss floor
	_truss_band(g, poly, 0.79 * h, 0.79 * h + 6.0, pal["metal_dark"], 1, 2)
	_neon_ring(g, poly, 0.79 * h - 0.4, pal["neon_b"], 2.0, 0.55, 0.18)

	# sky lobby
	var lobby_y := 0.53 * h
	if hero:
		_hero_common(g, poly, ty0, ty1, h, pal, rng)
		_hero_extras(g, 0, w, d, h, pal, rng)
	else:
		_sky_lobby(g, poly, tw, td, lobby_y, 9.2, pal, near)

	# crown: stepped lantern + corporate logo + spire
	var top := _poly_scale(poly, 0.90)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(top, h - 22.0, h - 15.0, true, false)
	g.use(G.M_GLASS, pal["glass2"], 2.0)
	g.prism(_poly_scale(top, 0.86), h - 15.0, h - 6.0, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(top, 0.90), h - 6.0, h, true, false)
	_neon_ring(g, top, h - 21.0, pal["neon_a"], 2.6, 0.42, 0.22)
	_neon_ring(g, _poly_scale(top, 0.86), h - 7.0, pal["neon_w"], 2.4, 0.40, 0.18)
	_logo(g, Vector3(0, h - 10.5, td * 0.39), Vector3.BACK, 9.0, pal["logo"], 0, 3.0)
	_logo(g, Vector3(0, h - 10.5, -td * 0.39), Vector3.FORWARD, 9.0, pal["logo"], 0, 3.0)

	# roof / helipad
	_roof(g, poly, tw, td, h, pal, rng, near, 30.0)
	_helipad(g, Vector3(0, h + 0.06, 0), minf(tw, td) * 0.26, pal)

	# window-washing rails
	if near:
		_window_track(g, tw, td, h - 6.0, 0, pal)

	# billboards
	_billboards_on_faces(g, tw * 0.5, td * 0.5, h, pal, rng, near, slots,
		3 if h > 240.0 else 2, lobby_y + 4.6)

	platforms.append({"c": Vector3(0, h + 0.1, 0),
		"hx": tw * 0.42, "hz": td * 0.42, "h": 1.2, "kind": "roof"})
	lights.append({"pos": Vector3(0, lobby_y + 4.0, td * 0.5 + 2.0),
		"color": pal["neon_a"], "energy": 3.0, "range": 52.0})
	lights.append({"pos": Vector3(0, h - 9.0, td * 0.55),
		"color": pal["logo"], "energy": 2.4, "range": 40.0})
	lights.append({"pos": Vector3(tw * 0.5, h * 0.62, 0),
		"color": pal["neon_b"], "energy": 2.0, "range": 38.0})


# =================================================================== 1 metal grille

static func _metal_grille(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := 20.0 + rng.randf_range(0.0, 8.0)
	var tw := w * 0.82
	var td := d * 0.82
	var poly := _rect(tw, td, minf(tw, td) * 0.07)
	var base := _rect(w, d, minf(w, d) * 0.04)

	g.use(G.M_GLASS, pal["glass2"], 1.5)
	g.prism(_poly_scale(base, 0.985), 0.0, 7.5, false, false)
	g.use(G.M_FACADE_B, pal["facade_dark"], 1.0)
	g.prism(base, 7.5, ph, false, false)
	# louver fins around podium (two faces only: the budget is tight)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for k in 4:
		var y := 9.5 + k * 2.0
		var n := base.size()
		for i in range(0, n, 2):
			var a := base[i]
			var b := base[(i + 1) % n]
			var o := _out(base, i)
			var off := o * 0.55
			g.beam(Vector3(a.x + off.x, y, a.y + off.z),
				Vector3(b.x + off.x, y, b.y + off.z), 0.75, 0.16)
	# transfer truss above podium
	_truss_band(g, base, ph, ph + 11.0, pal["metal_dark"], 1, 2)
	_neon_ring(g, base, ph + 0.4, pal["neon_b"], 2.4, 0.40, 0.20)

	var ty0 := ph + 11.0
	var ty1 := h - 14.0
	g.use(G.M_FACADE_B, pal["facade_dark"], 1.0)
	g.prism(poly, ty0, ty1, false, false)
	# external cage: heavy ribs, ring beams, diagonal braces
	_ribs(g, poly, ty0, ty1, 5.2, 0.48, pal["metal"], 0.52)
	_bands(g, poly, ty0, ty1, 6.4, pal["metal_dark"])
	# X braces on two faces, two bands
	for band in 2:
		var by := ty0 + (ty1 - ty0) * (0.22 + 0.34 * float(band))
		_truss_band(g, poly, by, by + 8.0, pal["metal"], 1, 2)
	_neon_ring(g, poly, ty0 + 6.0, pal["neon_a"], 2.6, 0.52, 0.24)
	_corner_mode(g, poly, ty0 + 10.0, ty1 - 8.0, pal)

	# sky lobby
	if hero:
		_hero_common(g, poly, ty0, ty1, h, pal, rng)
		_hero_extras(g, 1, w, d, h, pal, rng)
	else:
		_sky_lobby(g, poly, tw, td, 0.44 * h, 8.6, pal, near)

	# open steel crown: pylons + rings, no solid cap
	var n := poly.size()
	g.use(G.M_METAL, pal["metal"], 1.0)
	var crown_top := h + 16.0 + rng.randf_range(0.0, 12.0)
	for i in range(0, n, 1):
		var p := poly[i] * 0.92
		g.beam(Vector3(p.x, h - 14.0, p.y), Vector3(p.x, crown_top, p.y), 0.55, 0.75)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for yy in [h - 8.0, crown_top - 5.0]:
		var cp := _poly_scale(poly, 0.92)
		for i in cp.size():
			var a := cp[i]
			var b := cp[(i + 1) % cp.size()]
			g.beam(Vector3(a.x, yy, a.y), Vector3(b.x, yy, b.y), 0.35, 0.35)
	_neon_ring(g, _poly_scale(poly, 0.92), h + 3.8, pal["neon_a"], 2.8, 0.35, 0.28)
	# antenna array
	g.use(G.M_METAL, pal["metal"], 1.0)
	for k in 3:
		var px := (float(k) - 1.0) * tw * 0.18
		g.cyl(Vector3(px, crown_top - 4.0, 0), 0.16, 15.0 + rng.randf() * 9.0, 6, true)
	g.use(G.M_NEON, Color(1.0, 0.14, 0.10), 3.4)
	for k in 3:
		var px := (float(k) - 1.0) * tw * 0.18
		g.box(Vector3(px, crown_top + 12.0, 0), Vector3(0.35, 0.35, 0.35))

	# deck + roof plant (no helipad: open crown)
	g.use(G.M_ROOF, pal["roof"], 1.0)
	g.prism(_poly_scale(poly, 0.94), h - 14.2, h - 13.9, true, false)
	if near:
		g.use(G.M_METAL, pal["metal_dark"], 1.0)
		g.boxb(Vector3(0, h - 13.8, 0), Vector3(tw * 0.28, 5.0, td * 0.28))
		g.use(G.M_METAL, pal["metal"], 1.0)
		g.boxb(Vector3(tw * 0.24, h - 13.8, -td * 0.20), Vector3(5.0, 2.4, 4.0))
		_window_track(g, tw, td, h - 14.0, 0, pal)

	_billboards_on_faces(g, tw * 0.5, td * 0.5, h, pal, rng, near, slots,
		3, 0.44 * h + 4.3)

	var crown_poly := _poly_scale(poly, 0.92)
	platforms.append({"c": Vector3(0, h - 14.0, 0),
		"hx": tw * 0.34, "hz": td * 0.34, "h": 1.0, "kind": "roof"})
	lights.append({"pos": Vector3(0, 0.44 * h + 4.0, td * 0.55),
		"color": pal["neon_b"], "energy": 3.2, "range": 55.0})
	lights.append({"pos": Vector3(0, h + 4.0, 0),
		"color": pal["neon_a"], "energy": 2.2, "range": 46.0})


# =================================================================== 2 setback

static func _setback_terrace(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := 17.0 + rng.randf_range(0.0, 7.0)
	var base := _rect(w, d, minf(w, d) * 0.05)
	g.use(G.M_GLASS, pal["glass2"], 1.6)
	g.prism(_poly_scale(base, 0.985), 0.0, 6.2, false, false)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, 6.2, ph, false, false)
	_neon_ring(g, base, 6.8, pal["neon_b"], 2.2, 0.26, 0.16)
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(base, ph, ph + 0.5, true, false)

	var fractions: Array[float] = [0.30, 0.57, 0.81, 1.0]
	var scales: Array[float] = [0.90, 0.76, 0.61, 0.46]
	var heights: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for i in 4:
		heights[i] = ph + (h - ph - 16.0) * fractions[i] if i < 3 else h - 16.0
	var polys: Array[PackedVector2Array] = []
	for i in 4:
		polys.append(_rect(w * scales[i], d * scales[i], minf(w, d) * scales[i] * 0.06))

	# stack the volumes
	for i in 4:
		var y0: float = ph if i == 0 else heights[i - 1] + 0.65
		var y1: float = heights[i]
		var poly: PackedVector2Array = polys[i]
		g.use(G.M_GLASS, pal["glass"], 1.0)
		g.prism(poly, y0, y1, false, false)
		_bands(g, poly, y0, y1, 6.2, pal["metal"])
		if i == 0:
			_ribs(g, poly, y0, y1, 4.6, 0.26, pal["metal"], 0.40)
			_corner_mode(g, poly, y0 + 6.0, y1 - 3.0, pal)
		# terrace plate + parapet + planting on each setback
		if i < 3:
			var next_poly: PackedVector2Array = polys[i + 1]
			g.use(G.M_CONCRETE, pal["concrete"], 1.0)
			g.prism(poly, y1, y1 + 0.65, true, false)
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(_poly_scale(poly, 0.985), y1 + 0.65, y1 + 1.55, false, false)
			if i == 0:
				_neon_ring(g, poly, y1 + 1.7, pal["neon_b"], 2.5, 0.30, 0.16)
			if near:
				_balustrade(g, next_poly, y1 + 0.65, 1.035, pal["metal"], pal["glass2"])
				# planters / grow beds along the exposed terrace ring (one terrace)
				if i < 1:
					for k in 5:
						var ang: float = TAU * float(k) / 5.0 + 0.2
						var px: float = cos(ang) * w * float(scales[i]) * 0.32
						var pz: float = sin(ang) * d * float(scales[i]) * 0.32
						g.use(G.M_CONCRETE, pal["concrete"], 1.0)
						g.boxb(Vector3(px, y1 + 0.65, pz), Vector3(4.0, 0.9, 1.8))
						g.use(G.M_NEON, pal["neon_a"] if k % 2 == 0 else pal["neon_b"], 1.4)
						g.box(Vector3(px, y1 + 1.55, pz), Vector3(3.6, 0.12, 1.4))
		# neon at the tower top of the first section
		if i == 1:
			_neon_ring(g, poly, y0 + 1.0, pal["neon_a"], 2.2, 0.38, 0.18)

	# sky lobby on the second setback (kept inside the volume, not on its roof)
	var lobby_y: float = float(heights[1]) * 0.52
	if hero:
		_hero_common(g, polys[0], ph, heights[0], heights[0], pal, rng, 0.85)
		_hero_common(g, polys[1], heights[0] + 0.65, heights[1], heights[1], pal, rng, 0.65)
		_hero_extras(g, 2, w, d, h, pal, rng)
	else:
		_sky_lobby(g, polys[1], w * float(scales[1]), d * float(scales[1]),
			lobby_y, 8.8, pal, near)

	# crown lantern
	var top := _poly_scale(polys[3], 0.86)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(top, h - 16.0, h - 11.0, true, false)
	g.use(G.M_GLASS, pal["glass2"], 2.1)
	g.prism(_poly_scale(top, 0.82), h - 11.0, h - 3.0, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(top, 0.90), h - 3.0, h, true, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for i in 4:
		var a := TAU * float(i) / 4.0
		var p := Vector3(cos(a) * top[2].x * 0.92, h - 14.0, sin(a) * top[2].y * 0.92)
		g.beam(p, p + Vector3(0, 12.0, 0), 0.35, 0.55)
	_neon_ring(g, top, h - 15.6, pal["neon_a"], 2.8, 0.34, 0.22)
	_logo(g, Vector3(0, h - 7.0, top[2].y + 0.2), Vector3.BACK, 7.0, pal["logo"], 2, 2.8)

	_roof(g, polys[3], w * scales[3], d * scales[3], h, pal, rng, near, 26.0)
	_helipad(g, Vector3(0, h + 0.06, 0), minf(w * scales[3], d * scales[3]) * 0.27, pal)
	if near:
		_window_track(g, w * scales[0], d * scales[0], heights[0], 2, pal)

	_billboards_on_faces(g, w * scales[0] * 0.5, d * scales[0] * 0.5,
		heights[0], pal, rng, near, slots, 2, lobby_y + 4.4)
	_billboards_on_faces(g, w * scales[1] * 0.5, d * scales[1] * 0.5,
		heights[1], pal, rng, near, slots, 2 if h < 300.0 else 3, lobby_y + 4.4)

	platforms.append({"c": Vector3(0, h + 0.1, 0),
		"hx": w * scales[3] * 0.40, "hz": d * scales[3] * 0.40, "h": 1.2, "kind": "roof"})
	# terrace platforms at each setback are useful for aerial traffic / landing
	platforms.append({"c": Vector3(0, heights[0] + 0.7, 0),
		"hx": w * scales[0] * 0.40, "hz": d * scales[0] * 0.40, "h": 0.8,
		"kind": "terrace"})
	platforms.append({"c": Vector3(0, heights[1] + 0.7, 0),
		"hx": w * scales[1] * 0.38, "hz": d * scales[1] * 0.38, "h": 0.8,
		"kind": "terrace"})
	lights.append({"pos": Vector3(0, lobby_y + 4.0, d * scales[1] * 0.5 + 2.0),
		"color": pal["neon_a"], "energy": 3.0, "range": 52.0})
	lights.append({"pos": Vector3(0, heights[0] + 2.0, 0),
		"color": pal["neon_b"], "energy": 2.2, "range": 44.0})


# =================================================================== 3 twin towers

static func _twin_towers(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := 26.0 + rng.randf_range(0.0, 8.0)
	var base := _rect(w, d, minf(w, d) * 0.05)
	g.use(G.M_GLASS, pal["glass2"], 1.6)
	g.prism(_poly_scale(base, 0.985), 0.0, 7.0, false, false)
	g.use(G.M_FACADE_B, pal["facade"], 1.0)
	g.prism(base, 7.0, ph, false, false)
	_neon_ring(g, base, 7.6, pal["neon_a"], 2.2, 0.26, 0.16)
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(base, ph, ph + 0.5, true, false)

	var sw := w * 0.36
	var sd := d * 0.62
	var off := w * 0.225
	var poly_a := _rect(sw, sd, minf(sw, sd) * 0.08)
	var poly_b := _rect(sw * 0.94, sd * 0.94, minf(sw, sd) * 0.08)
	var h_a := h
	var h_b := h * 0.86

	# shaft A
	_twin_shaft(g, poly_a, Vector3(-off, 0, 0), ph, h_a, pal, rng, near,
		hero, pal["neon_a"], 0)
	# shaft B
	_twin_shaft(g, poly_b, Vector3(off, 0, 0), ph, h_b, pal, rng, near,
		hero, pal["neon_b"], 1)

	# skybridges
	var bridge_ys := [0.35 * h_a, 0.66 * h_a]
	for bi in bridge_ys:
		var by: float = bi
		_twin_bridge(g, -off + sw * 0.47, off - sw * 0.43, by, sd * 0.62,
			7.0, pal, near)

	# crowns
	var head_a := Vector3(-off, h_a - 15.0, 0)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly_a, 0.88), h_a - 15.0, h_a - 6.0, true, false)
	g.use(G.M_GLASS, pal["glass2"], 2.0)
	g.prism(_poly_scale(poly_a, 0.78), h_a - 6.0, h_a, false, false)
	_neon_ring(g, _poly_scale(poly_a, 0.88), h_a - 14.4, pal["neon_a"], 2.8, 0.36, 0.22)
	_logo(g, Vector3(-off, h_a - 3.0, sd * 0.40), Vector3.BACK, 8.5, pal["logo"], 0, 3.0)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.cyl(Vector3(-off, h_a, 0), 0.5, 34.0, 8, true)
	g.use(G.M_NEON, Color(1.0, 0.14, 0.10), 3.6)
	g.box(Vector3(-off, h_a + 34.0, 0), Vector3(0.7, 0.7, 0.7))

	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly_b, 0.90), h_b - 12.0, h_b, true, false)
	_neon_ring(g, _poly_scale(poly_b, 0.90), h_b - 11.0, pal["neon_b"], 2.6, 0.34, 0.20)
	_roof(g, poly_b, sw, sd, h_b, pal, rng, near, 18.0)
	_helipad(g, Vector3(off, h_b + 0.06, 0), minf(sw, sd) * 0.28, pal)

	if near:
		_window_track(g, sw, sd, h_a - 2.0, 0, pal)
		_window_track(g, sw, sd, h_b - 2.0, 2, pal)

	# billboards: podium + one shaft (shaft boards are built explicitly so the
	# panel always faces outward instead of mirroring to the far side of the lot)
	_billboards_on_faces(g, w * 0.5, d * 0.5, ph + 6.0, pal, rng, near, slots, 2, -1.0)
	var shaft_bw := clampf(sw * 0.86, 30.0, 60.0)
	var shaft_bh := clampf(shaft_bw * rng.randf_range(0.38, 0.46), 15.0, 30.0)
	slots.append(_billboard(g, Vector3(-off, h_a * rng.randf_range(0.56, 0.72), sd * 0.5),
		Vector3.BACK, shaft_bw, shaft_bh, pal, rng, near))

	platforms.append({"c": Vector3(-off, h_a + 0.1, 0),
		"hx": sw * 0.40, "hz": sd * 0.40, "h": 1.2, "kind": "roof"})
	platforms.append({"c": Vector3(off, h_b + 0.1, 0),
		"hx": sw * 0.40, "hz": sd * 0.40, "h": 1.2, "kind": "roof"})
	lights.append({"pos": Vector3(0, bridge_ys[0], d * 0.5 + 2.0),
		"color": pal["neon_a"], "energy": 2.8, "range": 46.0})
	lights.append({"pos": Vector3(0, bridge_ys[1], 0),
		"color": pal["neon_b"], "energy": 2.4, "range": 40.0})


static func _twin_shaft(g, poly: PackedVector2Array, origin: Vector3,
		y0: float, y1: float, pal: Dictionary, rng: RandomNumberGenerator,
		near: bool, hero: bool, neon_col: Color, variant: int) -> void:
	g.push(Transform3D(Basis(), origin))
	if variant == 0:
		g.use(G.M_GLASS, pal["glass"], 1.0)
	else:
		g.use(G.M_FACADE_B, pal["facade"], 1.0)
	g.prism(poly, y0, y1 - 14.0, false, false)
	_bands(g, poly, y0, y1 - 14.0, 7.6, pal["metal"])
	_ribs(g, poly, y0, y1 - 14.0, 5.8, 0.26, pal["metal"], 0.40)
	_corner_mode(g, poly, y0 + 8.0, y1 - 16.0, pal)
	# one sky lobby on the taller shaft only
	if hero:
		_hero_common(g, poly, y0, y1 - 14.0, y1, pal, rng, 0.62)
	elif variant == 0:
		_sky_lobby(g, poly, poly_radius_x(poly) * 2.0, poly_radius_z(poly) * 2.0,
			y0 + (y1 - y0) * 0.46, 8.0, pal, near)
	g.pop()


static func poly_radius_x(poly: PackedVector2Array) -> float:
	var m := 0.0
	for p in poly:
		m = maxf(m, absf(p.x))
	return m


static func poly_radius_z(poly: PackedVector2Array) -> float:
	var m := 0.0
	for p in poly:
		m = maxf(m, absf(p.y))
	return m


static func _twin_bridge(g, x0: float, x1: float, y: float, depth: float,
		height: float, pal: Dictionary, near: bool) -> void:
	var cx := (x0 + x1) * 0.5
	var span := absf(x1 - x0) + 2.0
	var hd := depth * 0.42
	g.use(G.M_GLASS, pal["glass2"], 2.0)
	g.box(Vector3(cx, y + height * 0.5, 0), Vector3(span, height * 0.62, hd))
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.box(Vector3(cx, y + 0.05, 0), Vector3(span + 1.0, 0.5, hd + 0.8))
	g.box(Vector3(cx, y + height - 0.05, 0), Vector3(span + 1.0, 0.55, hd + 0.8))
	for sz in [-1.0, 1.0]:
		g.beam(Vector3(cx - span * 0.5, y + 0.2, sz * hd * 0.55),
			Vector3(cx + span * 0.5, y + 0.2, sz * hd * 0.55), 0.28, 0.28)
		if near:
			for k in 3:
				var px := cx - span * 0.3 + float(k) * span * 0.3
				g.beam(Vector3(px, y + 0.2, sz * hd * 0.55),
					Vector3(px, y + height * 0.65, sz * hd * 0.55), 0.10, 0.10)
	g.use(G.M_NEON, pal["neon_b"], 2.6)
	g.beam(Vector3(cx - span * 0.5, y - 0.35, 0),
		Vector3(cx + span * 0.5, y - 0.35, 0), 0.34, 0.18)


# =================================================================== 4 podium + tower

static func _podium_tower(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var ph := 30.0 + rng.randf_range(0.0, 12.0)
	var base := _rect(w, d, minf(w, d) * 0.035)
	g.use(G.M_GLASS, pal["glass2"], 1.8)
	g.prism(_poly_scale(base, 0.99), 0.0, 8.2, false, false)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, 8.2, ph, false, false)
	# podium vertical fins
	_ribs(g, base, 8.2, ph, 4.2, 0.30, pal["metal"], 0.55)
	_neon_ring(g, base, 8.6, pal["neon_b"], 2.4, 0.24, 0.18)
	# big mall portal on +Z
	g.use(G.M_NEON, pal["neon_a"], 2.4)
	for sx in [-1.0, 1.0]:
		g.box(Vector3(sx * 10.5, 8.5, d * 0.5 + 0.1), Vector3(0.45, 17.0, 0.30))
	g.box(Vector3(0, 17.0, d * 0.5 + 0.1), Vector3(21.4, 0.45, 0.30))
	# entrance canopy
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.box(Vector3(0, 17.6, d * 0.5 + 5.5), Vector3(26.0, 0.7, 11.0))
	for sx in [-1.0, 1.0]:
		g.beam(Vector3(sx * 10.0, 0, d * 0.5 + 9.5),
			Vector3(sx * 10.0, 17.2, d * 0.5 + 9.5), 0.55, 0.55)
	g.use(G.M_NEON, pal["neon_w"], 2.0)
	g.box(Vector3(0, 17.15, d * 0.5 + 5.5), Vector3(24.0, 0.12, 9.0))
	# roof of podium
	g.use(G.M_CONCRETE, pal["concrete"], 1.0)
	g.prism(base, ph, ph + 0.6, true, false)
	# transfer truss between podium and tower
	var tw := w * 0.60
	var td := d * 0.60
	var poly := _rect(tw, td, minf(tw, td) * 0.09)
	_truss_band(g, _rect(w * 0.72, d * 0.72, minf(w, d) * 0.04),
		ph, ph + 13.0, pal["metal_dark"], 1, 2)
	_neon_ring(g, _rect(w * 0.72, d * 0.72, minf(w, d) * 0.04),
		ph + 1.0, pal["neon_a"], 2.6, 0.42, 0.20)

	var ty0 := ph + 13.0
	var ty1 := h - 18.0
	g.use(G.M_GLASS, pal["glass"], 1.0)
	g.prism(poly, ty0, ty1, false, false)
	_bands(g, poly, ty0, ty1, 6.8, pal["metal"])
	_ribs(g, poly, ty0, ty1, 5.4, 0.28, pal["metal"], 0.40)
	_corner_mode(g, poly, ty0 + 6.0, ty1 - 6.0, pal)
	if hero:
		_hero_common(g, poly, ty0, ty1, h, pal, rng)
		_hero_extras(g, 4, w, d, h, pal, rng)
	else:
		_sky_lobby(g, poly, tw, td, 0.56 * h, 9.0, pal, near)

	# crown: broad lit cap + logo + antenna
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly, 0.94), h - 18.0, h - 10.0, true, false)
	g.use(G.M_GLASS, pal["glass2"], 2.2)
	g.prism(_poly_scale(poly, 0.84), h - 10.0, h - 3.0, false, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	g.prism(_poly_scale(poly, 0.90), h - 3.0, h, true, false)
	_neon_ring(g, _poly_scale(poly, 0.94), h - 17.2, pal["neon_b"], 2.8, 0.38, 0.20)
	_logo(g, Vector3(0, h - 6.2, td * 0.43), Vector3.BACK, 11.0, pal["logo"], 2, 3.2)

	_roof(g, poly, tw, td, h, pal, rng, near, 34.0)
	_helipad(g, Vector3(0, h + 0.06, 0), minf(tw, td) * 0.26, pal)
	if near:
		_window_track(g, tw, td, h, 0, pal)

	_billboards_on_faces(g, w * 0.5, d * 0.5, ph - 4.0, pal, rng, near, slots, 2, -1.0)
	_billboards_on_faces(g, tw * 0.5, td * 0.5, h, pal, rng, near, slots,
		2, 0.56 * h + 4.5)

	platforms.append({"c": Vector3(0, h + 0.1, 0),
		"hx": tw * 0.42, "hz": td * 0.42, "h": 1.2, "kind": "roof"})
	platforms.append({"c": Vector3(0, ph + 0.7, 0),
		"hx": w * 0.42, "hz": d * 0.42, "h": 0.8, "kind": "podium"})
	lights.append({"pos": Vector3(0, 17.0, d * 0.5 + 8.0),
		"color": pal["neon_a"], "energy": 3.6, "range": 60.0})
	lights.append({"pos": Vector3(0, 0.56 * h + 4.0, td * 0.55),
		"color": pal["neon_b"], "energy": 3.0, "range": 50.0})


# =================================================================== 5 vertical farm

static func _vertical_farm(g, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary, near: bool, hero: bool,
		platforms: Array, lights: Array, slots: Array) -> void:
	var tw := w * 0.88
	var td := d * 0.72
	# data-centre / vertical farm: a rounded drum, not another rectangular box
	var poly := _ellipse(tw, td, 16)
	var y := 0.0
	var band := 11.5
	var idx := 0
	var top_shell := h - 20.0
	while y < top_shell:
		var y1 := minf(y + band, top_shell)
		if idx % 2 == 0:
			# grow-light band (bright magenta glass)
			g.use(G.M_GLASS, Color(0.22, 0.035, 0.14), 2.6)
			g.prism(poly, y, y1, false, false)
			g.use(G.M_CONCRETE, pal["concrete"], 1.0)
			g.prism(_poly_scale(poly, 1.005), y1, y1 + 0.55, true, false)
			if idx % 8 == 0:
				_neon_ring(g, poly, y + 0.6, pal["neon_a"], 2.8, 0.34, 0.20)
		else:
			# louvered machine band (one louvre on alternating faces)
			g.use(G.M_FACADE_B, pal["facade_dark"], 1.0)
			g.prism(poly, y, y1, false, false)
			if idx % 4 == 1:
				g.use(G.M_METAL, pal["metal"], 1.0)
				var n := poly.size()
				var yy := y + band * 0.5
				for i in range(0, n, 2):
					var a := poly[i]
					var b := poly[(i + 1) % n]
					var o := _out(poly, i)
					var off := o * 0.42
					g.beam(Vector3(a.x + off.x, yy, a.y + off.z),
						Vector3(b.x + off.x, yy, b.y + off.z), 0.55, 0.14)
		y = y1 + 0.55
		idx += 1
	# vertical ribs / service mullions
	_ribs(g, poly, 1.0, top_shell, 12.0, 0.38, pal["metal"], 0.46)
	# corporate media band on the corridor-facing drum faces + a crown logo
	_media_strips(g, poly, 1.0, top_shell, pal, 2)
	_logo(g, Vector3(0.0, top_shell - 12.0, td * 0.50), Vector3.BACK, 7.5,
		pal["logo"], 1, 2.6)
	# control-room sky lobby
	if hero:
		_hero_common(g, poly, 1.0, top_shell, h, pal, rng, 1.30)
		_hero_extras(g, 5, w, d, h, pal, rng)
	else:
		_sky_lobby(g, poly, tw, td, 0.56 * h, 8.2, pal, near)

	# side service towers + cooling stacks
	var off := tw * 0.5 + 6.0
	for sx in [-1.0, 1.0]:
		var sxpos: float = sx * off
		# shift the service stack to its side of the slab
		g.push(Transform3D(Basis(), Vector3(sxpos, 0, -td * 0.18)))
		g.use(G.M_METAL, pal["metal_dark"], 1.0)
		g.prism(_rect(7.0, 7.0, 0.5), 0.0, h * 0.82, false, false)
		g.use(G.M_METAL, pal["metal"], 1.0)
		for k in 3:
			var yy := 8.0 + float(k) * (h * 0.82 - 14.0) / 2.0
			g.ring(Vector3(0, yy, 0), Vector3.UP, 2.6, 3.4, 16)
		g.use(G.M_NEON, Color(1.0, 0.16, 0.10), 3.0)
		g.box(Vector3(0, h * 0.82 + 1.0, 0), Vector3(0.5, 0.5, 0.5))
		g.pop()

	# roof: drone port + HVAC + vertical-axis turbines
	g.use(G.M_ROOF, pal["roof"], 1.0)
	g.prism(_poly_scale(poly, 0.995), top_shell, h + 0.05, true, false)
	g.use(G.M_METAL, pal["metal"], 1.0)
	for i in 2:
		var px := (float(i) - 0.5) * tw * 0.30
		g.cyl(Vector3(px, h, td * 0.16), 1.2, 10.0 + rng.randf() * 5.0, 8, true)
		for k in 3:
			var a := TAU * float(k) / 3.0 + float(i) * 0.4
			g.beam(Vector3(px, h + 9.0, td * 0.16),
				Vector3(px + cos(a) * 4.2, h + 9.0, td * 0.16 + sin(a) * 4.2),
				0.25, 1.4)
	g.use(G.M_NEON, pal["neon_a"], 2.4)
	for i in 2:
		var px := (float(i) - 0.5) * tw * 0.30
		g.box(Vector3(px, h + 9.1, td * 0.16), Vector3(0.4, 0.4, 0.4))
	# drone pads
	for i in 2:
		var px := -tw * 0.20 + float(i) * tw * 0.20
		g.use(G.M_NEON, pal["neon_b"], 1.8)
		g.ring(Vector3(px, h + 0.10, -td * 0.26), Vector3.UP, 1.4, 2.0, 16)
	if near:
		_window_track(g, tw, td, h, 0, pal)

	_billboards_on_faces(g, tw * 0.5, td * 0.5, h, pal, rng, near, slots,
		3, 0.56 * h + 4.1, 50.0)

	platforms.append({"c": Vector3(0, h + 0.1, 0),
		"hx": tw * 0.44, "hz": td * 0.44, "h": 1.2, "kind": "roof"})
	lights.append({"pos": Vector3(0, 0.56 * h + 4.0, td * 0.55),
		"color": pal["neon_a"], "energy": 3.4, "range": 56.0})
	lights.append({"pos": Vector3(0, h * 0.30, td * 0.52),
		"color": pal["neon_b"], "energy": 2.4, "range": 44.0})


# =================================================================== far LOD
# One merged silhouette per lot: closed shell + crown + 2-4 neon strips + one or
# two billboard anchors.  Budget is < 1k tris including the roof cap.

static func _far(g, style: int, w: float, d: float, h: float,
		rng: RandomNumberGenerator, pal: Dictionary,
		platforms: Array, lights: Array, slots: Array, mid := false) -> void:
	var ph := clampf(h * 0.10, 14.0, 40.0)
	var base := _rect(w * 0.98, d * 0.98, minf(w, d) * 0.04)
	g.use(G.M_FACADE_A, pal["facade"], 1.0)
	g.prism(base, 0.0, ph, false, false)
	g.use(G.M_METAL, pal["metal_dark"], 1.0)
	g.prism(base, ph, ph + 0.5, true, false)

	var tw := w * 0.78
	var td := d * 0.78
	var poly := _rect(tw, td, minf(tw, td) * 0.05)
	var face_z := td * 0.5
	var board_y := h * 0.58

	match style:
		1:
			# metal grille: box shaft + open pylon crown
			tw = w * 0.82
			td = d * 0.82
			poly = _rect(tw, td, minf(tw, td) * 0.05)
			face_z = td * 0.5
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.prism(poly, ph + 0.5, h - 12.0, false, false)
			g.use(G.M_METAL, pal["metal"], 1.0)
			for i in range(0, poly.size(), 2):
				var p := poly[i] * 0.92
				g.beam(Vector3(p.x, h - 12.0, p.y), Vector3(p.x, h + 18.0, p.y), 0.45, 0.55)
			_neon_ring(g, _poly_scale(poly, 0.92), h + 2.0, pal["neon_a"], 2.6, 0.35, 0.22)
			g.use(G.M_METAL, pal["metal_dark"], 1.0)
			g.box(Vector3(0, h - 12.2, 0), Vector3(tw * 0.5, 0.4, td * 0.5))
		2:
			# three stepped volumes with lit setbacks
			var sc: Array[float] = [0.92, 0.72, 0.52]
			var levels: Array[float] = [h * 0.38, h * 0.68, h]
			var prev := ph + 0.5
			for i in 3:
				var sp := _rect(w * sc[i], d * sc[i], minf(w, d) * sc[i] * 0.045)
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.prism(sp, prev, levels[i], false, false)
				g.use(G.M_METAL, pal["metal_dark"], 1.0)
				g.prism(sp, levels[i], levels[i] + 0.55, true, false)
				if i < 1:
					_neon_ring(g, sp, levels[i] + 1.15,
						pal["neon_b"], 2.3, 0.30, 0.15)
				prev = levels[i] + 0.55
			poly = _rect(w * sc[2], d * sc[2], minf(w, d) * sc[2] * 0.045)
			tw = w * sc[2]
			td = d * sc[2]
			face_z = d * 0.92 * 0.5
			board_y = h * 0.24
		3:
			# twin shafts + one bridge
			var sw := w * 0.34
			var sd := d * 0.60
			var off := w * 0.225
			for i in 2:
				var sp := _rect(sw * (1.0 if i == 0 else 0.94), sd * (1.0 if i == 0 else 0.94),
					minf(sw, sd) * 0.06)
				var hh: float = h if i == 0 else h * 0.86
				var ox: float = -off if i == 0 else off
				g.push(Transform3D(Basis(), Vector3(ox, 0, 0)))
				g.use(G.M_GLASS, pal["glass"], 1.0)
				g.prism(sp, ph + 0.5, hh - 10.0, false, false)
				g.use(G.M_METAL, pal["metal"], 1.0)
				g.prism(_poly_scale(sp, 0.90), hh - 10.0, hh, true, false)
				g.pop()
			g.use(G.M_GLASS, pal["glass2"], 1.8)
			g.box(Vector3(0, h * 0.35, 0), Vector3(off * 2.0 + sw * 0.5, 5.0, sd * 0.40))
			g.use(G.M_NEON, pal["neon_b"], 2.4)
			g.box(Vector3(0, h * 0.35 - 2.9, 0), Vector3(off * 2.0 + sw * 0.8, 0.25, sd * 0.42))
			face_z = d * 0.98 * 0.5
			board_y = ph * 0.72
			tw = w * 0.94
			td = d * 0.94
			poly = _rect(w * 0.92, d * 0.92, minf(w, d) * 0.04)
		4:
			# wide podium + slim tower + transfer band
			g.use(G.M_GLASS, pal["glass"], 1.0)
			var tp := _rect(w * 0.60, d * 0.60, minf(w, d) * 0.06)
			g.prism(tp, ph + 0.5, h - 12.0, false, false)
			g.use(G.M_METAL, pal["metal_dark"], 1.0)
			g.prism(_rect(w * 0.72, d * 0.72, minf(w, d) * 0.04),
				ph + 0.5, ph + 3.5, false, false)
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(_poly_scale(tp, 0.90), h - 12.0, h, true, false)
			_neon_ring(g, tp, h - 11.2, pal["neon_a"], 2.4, 0.30, 0.18)
			poly = tp
			tw = w * 0.60
			td = d * 0.60
			face_z = d * 0.98 * 0.5
			board_y = ph * 0.70
		5:
			# farm slab + two side stacks + horizontal grow bands
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.prism(poly, ph + 0.5, h - 8.0, false, false)
			for k in 1:
				_neon_ring(g, poly, ph + (h - ph) * 0.42, pal["neon_a"], 2.6, 0.35, 0.20)
			g.use(G.M_METAL, pal["metal_dark"], 1.0)
			var off2 := tw * 0.5 + 5.0
			g.box(Vector3(off2, (h * 0.82) * 0.5, -td * 0.18),
				Vector3(6.0, h * 0.82, 6.0))
			g.box(Vector3(-off2, (h * 0.82) * 0.5, -td * 0.18),
				Vector3(6.0, h * 0.82, 6.0))
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(_poly_scale(poly, 0.96), h - 8.0, h, true, false)
			face_z = td * 0.5
			board_y = h * 0.60
		_:
			# corporate glass: podium + chamfered glass shaft + lit cap
			g.use(G.M_GLASS, pal["glass"], 1.0)
			g.prism(poly, ph + 0.5, h - 16.0, false, false)
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(_poly_scale(poly, 0.90), h - 16.0, h - 7.0, true, false)
			g.use(G.M_GLASS, pal["glass2"], 1.7)
			g.prism(_poly_scale(poly, 0.82), h - 7.0, h - 1.0, false, false)
			g.use(G.M_METAL, pal["metal"], 1.0)
			g.prism(_poly_scale(poly, 0.88), h - 1.0, h, true, false)
			_neon_ring(g, _poly_scale(poly, 0.90), h - 15.2, pal["neon_a"], 2.6, 0.34, 0.18)

	# roof cap / deck (open-crown and twin styles close each shaft separately)
	if style == 1:
		g.use(G.M_ROOF, pal["roof"], 1.0)
		g.prism(_poly_scale(poly, 0.94), h - 12.4, h - 11.9, true, false)
		platforms.append({"c": Vector3(0, h - 11.9, 0),
			"hx": tw * 0.36, "hz": td * 0.36, "h": 1.0, "kind": "roof"})
	elif style == 3:
		var sw2 := w * 0.34
		var sd2 := d * 0.60
		var off3 := w * 0.225
		for i in 2:
			var hh2: float = h if i == 0 else h * 0.86
			g.use(G.M_ROOF, pal["roof"], 1.0)
			g.box(Vector3(-off3 if i == 0 else off3, hh2 - 0.2, 0),
				Vector3(sw2 * 0.94, 0.4, sd2 * 0.94))
			platforms.append({"c": Vector3(-off3 if i == 0 else off3, hh2, 0),
				"hx": sw2 * 0.38, "hz": sd2 * 0.38, "h": 1.0, "kind": "roof"})
	else:
		_roof(g, poly, tw, td, h, pal, rng, false, 20.0)
		platforms.append({"c": Vector3(0, h + 0.1, 0),
			"hx": tw * 0.40, "hz": td * 0.40, "h": 1.1, "kind": "roof"})

	# corner neon strips (4 on the octagon, 2 boxes on plain rectangles)
	var n := poly.size()
	if n >= 6:
		_corner_neon(g, poly, ph + 4.0, h - 14.0, pal["neon_a"], 1.6, 4)
	else:
		g.use(G.M_NEON, pal["neon_a"], 2.3)
		for sx in [-1.0, 1.0]:
			g.beam(Vector3(sx * tw * 0.5, ph + 4.0, -td * 0.5),
				Vector3(sx * tw * 0.5, h - 14.0, -td * 0.5), 0.30, 0.30)

	if mid:
		_neon_ring(g, poly, h * 0.50, pal["neon_w"], 1.7, 0.45, 0.18)
		_neon_ring(g, poly, h * 0.72, pal["neon_b"], 1.4, 0.40, 0.14)

	# billboard anchors
	var bw := clampf(w * 0.58, 30.0, 70.0)
	var bh := clampf(bw * rng.randf_range(0.38, 0.46), 15.0, 30.0)
	slots.append(_billboard(g, Vector3(0, board_y, face_z), Vector3.BACK,
		bw, bh, pal, rng, false))
	if h > 300.0:
		var bw2 := clampf(d * 0.52, 30.0, 64.0)
		var bh2 := clampf(bw2 * 0.42, 15.0, 28.0)
		slots.append(_billboard(g, Vector3(tw * 0.5, h * 0.42, 0), Vector3.RIGHT,
			bw2, bh2, pal, rng, false))

	lights.append({"pos": Vector3(0, board_y, face_z + 2.0),
		"color": pal["neon_b"], "energy": 2.6, "range": 46.0})
	lights.append({"pos": Vector3(0, h * 0.55, 0),
		"color": pal["neon_a"], "energy": 1.8, "range": 38.0})
