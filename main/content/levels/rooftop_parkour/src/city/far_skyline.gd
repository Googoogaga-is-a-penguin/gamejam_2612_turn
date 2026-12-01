extends RefCounted
## One-shot distant skyline: ~500 silhouette towers, spires and river bridges
## in a 2–7 km ring around the playable city.  Geometry is accumulated in Geo
## buckets (one mesh per material) and merged into a single draw call; no
## collision, no shadows, never moves with the camera.
##
## Window lights and atmospheric haze live in gfx/city_far.gdshader.

const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const SHADER := preload("res://rooftop_parkour/src/city/gfx/city_far.gdshader")
const IDENTITY := Transform3D.IDENTITY
const CYAN := Color(0.20, 0.68, 0.64)
const PINK := Color(0.62, 0.20, 0.38)
const AMBER := Color(0.95, 0.68, 0.34)


static func make_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("haze_color", Color(0.055, 0.070, 0.095))
	m.set_shader_parameter("haze_top", Color(0.10, 0.10, 0.16))
	m.set_shader_parameter("haze_start", 1500.0)
	m.set_shader_parameter("haze_end", 6800.0)
	m.set_shader_parameter("lit_ratio", 0.26)
	m.set_shader_parameter("emissive_boost", 1.15)
	return m


static func build() -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5f375a86
	var geos := {}
	_band(geos, rng, Vector2(2150, -900), Vector2(3600, 7000), 110, 1.15)
	_band(geos, rng, Vector2(-3600, -900), Vector2(-2150, 7000), 110, 1.15)
	_band(geos, rng, Vector2(-4200, 6200), Vector2(4200, 7900), 96, 1.45)
	_band(geos, rng, Vector2(-4200, -1500), Vector2(4200, -320), 74, 1.2)
	_band(geos, rng, Vector2(-5600, -2000), Vector2(5600, 8600), 104, 1.05)
	_spires(geos, rng)
	_bridges(geos)
	var parts: Array = []
	for mat in geos:
		var g: Geo = geos[mat]
		if not g.is_empty():
			parts.append({"mesh": g.build(), "xf": IDENTITY, "mat": mat})
	var merged := Merge.merge(parts, Vector3.ZERO, make_material(), 0, 0.5)
	var mi := MeshInstance3D.new()
	mi.name = "FarSkyline"
	mi.mesh = merged["mesh"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.set_meta("tris", merged["tris"])
	return mi


static func _geo(geos: Dictionary, mat: String) -> Geo:
	if not geos.has(mat):
		geos[mat] = Geo.new()
	return geos[mat]


static func _box(geos: Dictionary, mat: String, size: Vector3, pos: Vector3,
		yaw := 0.0, tint := Color.WHITE, uv_off := Vector2.ZERO) -> void:
	_geo(geos, mat).add_box(size, pos, yaw, tint, 1.0, uv_off)


static func _band(geos: Dictionary, rng: RandomNumberGenerator, a: Vector2, b: Vector2,
		count: int, scale_h: float) -> void:
	var towers: Array = []
	for i in count:
		var x := rng.randf_range(a.x, b.x)
		var z := rng.randf_range(a.y, b.y)
		if z > 1900.0 and z < 3100.0:
			continue
		if absf(absf(x) - 2620.0) < 110.0 and z > 1600.0 and z < 3400.0:
			continue
		var w := rng.randf_range(30.0, 95.0)
		var d := rng.randf_range(30.0, 95.0)
		var h := rng.randf_range(150.0, 430.0) * scale_h
		if rng.randf() < 0.13:
			h *= rng.randf_range(1.5, 2.2)
		var seed := rng.randf()
		var uv_off := Vector2(seed * 173.0, seed * 97.0)
		var mat := "facade_a"
		var r := rng.randf()
		if r < 0.34:
			mat = "facade_glass"
		elif r < 0.62:
			mat = "facade_b"
		var y0 := 0.0
		var style := rng.randi() % 8
		if style == 2 or style == 6:
			# cylindrical shaft + roof crown
			_geo(geos, mat).add_cylinder(minf(w, d) * 0.46, h * 0.94, 16,
				Vector3(x, 0, z), Color.WHITE)
			_box(geos, "roof", Vector3(minf(w, d) * 0.5, 3.0, minf(w, d) * 0.5),
				Vector3(x, h * 0.94, z))
			y0 = h * 0.94
		elif style == 3:
			# twin towers
			var tw := Vector3(w * 0.42, h * 0.90, d * 0.42)
			_box(geos, mat, tw, Vector3(x - w * 0.24, h * 0.45, z), 0.0, Color.WHITE, uv_off)
			_box(geos, mat, tw, Vector3(x + w * 0.24, h * 0.45, z), 0.0, Color.WHITE, uv_off)
			_box(geos, "concrete", Vector3(w * 0.52, 5.0, 7.0), Vector3(x, h * 0.56, z))
			y0 = h * 0.90
		elif style == 4:
			# L-plan wing
			_box(geos, mat, Vector3(w, h * 0.72, d), Vector3(x, h * 0.36, z), 0.0, Color.WHITE, uv_off)
			_box(geos, mat, Vector3(w * 0.55, h * 0.88, d * 0.48),
				Vector3(x + w * 0.24, h * 0.44, z - d * 0.24), 0.0, Color.WHITE, uv_off)
			y0 = h * 0.88
		elif style == 5:
			# slab + crown
			_box(geos, mat, Vector3(w * 1.25, h * 0.82, d * 0.45), Vector3(x, h * 0.41, z), 0.0, Color.WHITE, uv_off)
			_box(geos, mat, Vector3(w * 0.72, h * 0.16, d * 0.8), Vector3(x, h * 0.90, z), 0.0, Color.WHITE, uv_off)
			y0 = h * 0.98
		elif style == 7:
			# chamfered (45°-rotated) shaft
			var s45 := 0.78
			_box(geos, mat, Vector3(w * s45, h, d * s45), Vector3(x, h * 0.5, z), PI * 0.25, Color.WHITE, uv_off)
			y0 = h
		else:
			var tiers := 2 + (1 if rng.randf() < 0.5 else 0) + (1 if h > 480.0 and rng.randf() < 0.5 else 0)
			var fw := w
			var fd := d
			var rem := h
			for t in tiers:
				var th := rem * (0.58 if t == tiers - 1 else rng.randf_range(0.28, 0.46))
				rem -= th
				if th < 12.0:
					break
				_box(geos, mat, Vector3(fw, th, fd), Vector3(x, y0 + th * 0.5, z), 0.0, Color.WHITE, uv_off)
				y0 += th
				fw *= rng.randf_range(0.74, 0.92)
				fd *= rng.randf_range(0.74, 0.92)
		if style == 6:
			_geo(geos, "metal").add_box(Vector3(2.2, 34.0, 2.2), Vector3(x, y0 + 17.0, z))
			y0 += 34.0
		if h > 300.0 or rng.randf() < 0.22:
			var spit := rng.randf_range(16.0, 70.0)
			_box(geos, "metal", Vector3(2.6, spit, 2.6), Vector3(x, y0 + spit * 0.5, z), 0.0, Color.WHITE, uv_off)
			_box(geos, "neon", Vector3(2.4, 2.4, 2.4), Vector3(x, y0 + spit, z), 0.0, Color(1.0, 0.12, 0.06))
		if h > 260.0 and rng.randf() < 0.38:
			var cc: Color = [CYAN, PINK, AMBER][rng.randi() % 3]
			# thin roof-edge outline, not a solid floating slab
			_box(geos, "neon", Vector3(w + 2.0, 0.35, 0.55), Vector3(x, y0 - 2.6, z + d * 0.5 + 0.5), 0.0, cc)
			_box(geos, "neon", Vector3(w + 2.0, 0.35, 0.55), Vector3(x, y0 - 2.6, z - d * 0.5 - 0.5), 0.0, cc)
			_box(geos, "neon", Vector3(0.55, 0.35, d + 2.0), Vector3(x + w * 0.5 + 0.5, y0 - 2.6, z), 0.0, cc)
			_box(geos, "neon", Vector3(2.4, h * 0.35, 2.4), Vector3(x + w * 0.5, h * 0.35, z + d * 0.5), 0.0, cc)
		towers.append({"x": x, "z": z, "h": h, "seed": seed})
	var pairs := 0
	for i in towers.size():
		if pairs >= int(count * 0.35):
			break
		var ta: Dictionary = towers[i]
		var best := -1
		var bd := 170.0
		for j in range(i + 1, towers.size()):
			var tb: Dictionary = towers[j]
			var dd := Vector2(ta["x"] - tb["x"], ta["z"] - tb["z"]).length()
			if dd < bd:
				bd = dd
				best = j
		if best < 0 or bd > 165.0:
			continue
		var tb2: Dictionary = towers[best]
		var y := minf(minf(float(ta["h"]), float(tb2["h"])) * 0.55, 210.0)
		if y < 55.0:
			continue
		var sx: float = ta["x"]
		var sz: float = ta["z"]
		var ex: float = tb2["x"]
		var ez: float = tb2["z"]
		var midx := (sx + ex) * 0.5
		var midz := (sz + ez) * 0.5
		var length := Vector2(ex - sx, ez - sz).length()
		var yaw := atan2(-(ez - sz), ex - sx)
		_box(geos, "concrete", Vector3(length, 5.0, 7.0), Vector3(midx, y, midz), yaw)
		_box(geos, "neon", Vector3(length, 0.7, 0.7), Vector3(midx, y - 3.2, midz), yaw, CYAN)
		pairs += 1


static func _spires(geos: Dictionary, rng: RandomNumberGenerator) -> void:
	var spots := [
		Vector2(-3100, 5200), Vector2(3200, 4700), Vector2(-2500, 6900),
		Vector2(2700, 7200), Vector2(3900, 2100), Vector2(-3900, 3300),
	]
	for s in spots:
		var h := rng.randf_range(520.0, 780.0)
		var w := rng.randf_range(34.0, 52.0)
		var uv_off := Vector2(rng.randf() * 100.0, rng.randf() * 100.0)
		_box(geos, "facade_glass", Vector3(w, h * 0.72, w), Vector3(s.x, h * 0.36, s.y), 0.0, Color.WHITE, uv_off)
		_box(geos, "facade_b", Vector3(w * 0.62, h * 0.28, w * 0.62), Vector3(s.x, h * 0.86, s.y), 0.0, Color.WHITE, uv_off)
		_box(geos, "metal", Vector3(3.2, 32.0, 3.2), Vector3(s.x, h + 16.0, s.y))
		_box(geos, "neon", Vector3(2.0, 2.0, 2.0), Vector3(s.x, h + 34.0, s.y), 0.0, Color(1.0, 0.12, 0.06))


static func _bridges(geos: Dictionary) -> void:
	for side in [-1.0, 1.0]:
		var x: float = 2620.0 * side
		var seed: float = 0.31 if side < 0.0 else 0.77
		var uvo := Vector2(seed * 70.0, seed * 40.0)
		_box(geos, "concrete", Vector3(20.0, 7.0, 1050.0), Vector3(x, 72.0, 2500.0), 0.0, Color.WHITE, uvo)
		_box(geos, "neon", Vector3(1.0, 1.0, 1000.0), Vector3(x - 10.6, 74.0, 2500.0), 0.0, CYAN)
		for pz in [2180.0, 2820.0]:
			_box(geos, "concrete", Vector3(32.0, 168.0, 26.0), Vector3(x, 84.0, pz), 0.0, Color.WHITE, uvo)
			_box(geos, "metal", Vector3(36.0, 6.0, 30.0), Vector3(x, 170.0, pz))
			for dz in [-330.0, -190.0, -60.0, 60.0, 190.0, 330.0]:
				var a := Vector3(x, 164.0, pz)
				var b := Vector3(x, 76.0, pz + dz)
				var mid := (a + b) * 0.5
				var d := b - a
				var length := d.length()
				var yaw := atan2(-d.z, d.x)
				_box(geos, "metal", Vector3(length, 2.2, 2.2), mid, yaw)
		for dz in [-1.0, 1.0]:
			_box(geos, "concrete", Vector3(20.0, 7.0, 420.0), Vector3(x, 72.0, 2500.0 + dz * 720.0), 0.0, Color.WHITE, uvo)
