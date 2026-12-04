extends RefCounted
## One-shot distant skyline: ~500 silhouette towers, helical/sail spires, bio-cylinders
## and suspension river bridges in a 2–7 km ring around the playable city.

const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const SHADER := preload("res://rooftop_parkour/src/city/gfx/city_far.gdshader")
const IDENTITY := Transform3D.IDENTITY
const CYAN := Color(0.14, 0.86, 1.00)
const PINK := Color(1.00, 0.24, 0.66)
const AMBER := Color(1.00, 0.76, 0.34)
const EMERALD := Color(0.14, 0.94, 0.78)


static func make_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("upper_mode", 1.0)
	m.set_shader_parameter("haze_color", Color(0.018, 0.032, 0.082))
	m.set_shader_parameter("haze_top", Color(0.045, 0.078, 0.185))
	m.set_shader_parameter("haze_start", 2400.0)
	m.set_shader_parameter("haze_end", 11500.0)
	m.set_shader_parameter("lit_ratio", 0.33)
	m.set_shader_parameter("emissive_boost", 1.25)
	return m


static func build() -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5f375a86
	var geos := {}
	_band(geos, rng, Vector2(2150, -900), Vector2(3600, 7000), 110, 1.18)
	_band(geos, rng, Vector2(-3600, -900), Vector2(-2150, 7000), 110, 1.18)
	_band(geos, rng, Vector2(-4200, -1500), Vector2(4200, -320), 74, 1.22)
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


static func _ws(c: Color, sa: float) -> Color:
	return Color(c.r, c.g, c.b, sa)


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
		var w := rng.randf_range(32.0, 96.0)
		var d := rng.randf_range(32.0, 96.0)
		var h := rng.randf_range(160.0, 450.0) * scale_h
		if rng.randf() < 0.15:
			h *= rng.randf_range(1.45, 2.15)
		var seed := rng.randf_range(0.03, 0.97)
		var bcol := _ws(Color(0.68, 0.84, 1.0), seed)
		var champ := _ws(Color(0.76, 0.74, 0.68), seed)
		var uv_off := Vector2(seed * 173.0, seed * 97.0)
		var mat := "facade_glass" if z > 2500.0 or rng.randf() < 0.45 else ("facade_b" if rng.randf() < 0.5 else "facade_a")
		var y0 := 0.0
		var style := rng.randi() % 8
		if style == 0:
			# Helical twisted tower
			var segs := 5
			var sh := h / float(segs)
			var span := minf(w, d) * 0.82
			for s in segs:
				var t0 := float(s) / float(segs)
				var sc := lerpf(1.0, 0.72, t0)
				_box(geos, mat, Vector3(span * sc, sh, span * sc * 0.88),
					Vector3(x, (float(s) + 0.5) * sh, z), t0 * 1.35, bcol, uv_off)
			y0 = h
		elif style == 2 or style == 6:
			# Cylindrical bio-drum tower with glowing emerald/cyan rings
			var rad := minf(w, d) * 0.46
			_geo(geos, mat).add_cylinder(rad, h * 0.94, 14, Vector3(x, 0, z), bcol)
			_geo(geos, "neon").add_cylinder(rad * 1.03, 1.8, 14, Vector3(x, h * 0.48, z), _ws(EMERALD, seed))
			_geo(geos, "neon").add_cylinder(rad * 1.03, 1.8, 14, Vector3(x, h * 0.78, z), _ws(CYAN, seed))
			_box(geos, "roof", Vector3(rad * 1.2, 3.0, rad * 1.2), Vector3(x, h * 0.94, z), 0.0, champ)
			y0 = h * 0.94
		elif style == 3:
			# Twin skybridge towers
			var tw := Vector3(w * 0.42, h * 0.92, d * 0.44)
			_box(geos, mat, tw, Vector3(x - w * 0.25, h * 0.46, z), 0.0, bcol, uv_off)
			_box(geos, mat, tw, Vector3(x + w * 0.25, h * 0.46, z), 0.0, bcol, uv_off)
			_box(geos, "metal", Vector3(w * 0.54, 6.0, 8.0), Vector3(x, h * 0.58, z), 0.0, champ)
			_box(geos, "neon", Vector3(w * 0.54, 1.2, 8.6), Vector3(x, h * 0.58 - 3.2, z), 0.0, _ws(CYAN, seed))
			y0 = h * 0.92
		elif style == 4:
			# Parabolic tapered sail spire
			for s in 4:
				var t1 := float(s + 1) / 4.0
				var sc2 := lerpf(0.95, 0.42, t1)
				_box(geos, mat, Vector3(w * sc2, h * 0.25, d * sc2 * 0.80),
					Vector3(x - w * 0.10 * t1, (float(s) + 0.5) * h * 0.25, z), 0.0, bcol, uv_off)
			_box(geos, "metal", Vector3(2.8, h + 28.0, 2.8), Vector3(x + w * 0.24, (h + 28.0) * 0.5, z), 0.0, champ)
			y0 = h
		elif style == 5:
			_box(geos, mat, Vector3(w * 1.22, h * 0.84, d * 0.46), Vector3(x, h * 0.42, z), 0.0, bcol, uv_off)
			_box(geos, mat, Vector3(w * 0.74, h * 0.14, d * 0.80), Vector3(x, h * 0.91, z), 0.0, bcol, uv_off)
			y0 = h * 0.98
		elif style == 7:
			var s45 := 0.78
			_box(geos, mat, Vector3(w * s45, h, d * s45), Vector3(x, h * 0.5, z), PI * 0.25, bcol, uv_off)
			y0 = h
		else:
			var tiers := 3 if h > 340.0 else 2
			var fw := w
			var fd := d
			var rem := h
			for t in tiers:
				var th := rem * (0.56 if t == tiers - 1 else rng.randf_range(0.32, 0.46))
				rem -= th
				if th < 12.0:
					break
				_box(geos, mat, Vector3(fw, th, fd), Vector3(x, y0 + th * 0.5, z), 0.0, bcol, uv_off)
				y0 += th
				fw *= rng.randf_range(0.74, 0.90)
				fd *= rng.randf_range(0.74, 0.90)
		if h > 290.0 or rng.randf() < 0.24:
			var spit := rng.randf_range(18.0, 74.0)
			_box(geos, "metal", Vector3(2.6, spit, 2.6), Vector3(x, y0 + spit * 0.5, z), 0.0, champ, uv_off)
			_box(geos, "neon", Vector3(2.4, 2.4, 2.4), Vector3(x, y0 + spit, z), 0.0, _ws(Color(1.0, 0.16, 0.12), seed))
		if h > 240.0 and rng.randf() < 0.48:
			var cc := _ws([CYAN, PINK, AMBER, EMERALD][rng.randi() % 4], seed)
			_box(geos, "neon", Vector3(w + 2.0, 1.2, d + 2.0), Vector3(x, y0 - 2.2, z), 0.0, cc)
			_box(geos, "neon", Vector3(2.4, h * 0.52, 2.4), Vector3(x + w * 0.46, h * 0.44, z - d * 0.46), 0.0, cc)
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
		var sa2 := float(ta["seed"])
		_box(geos, "metal", Vector3(length, 5.0, 7.0), Vector3(midx, y, midz), yaw, _ws(Color(0.76, 0.74, 0.68), sa2))
		_box(geos, "neon", Vector3(length, 0.9, 0.9), Vector3(midx, y - 3.0, midz), yaw, _ws(CYAN, sa2))
		pairs += 1


static func _spires(geos: Dictionary, rng: RandomNumberGenerator) -> void:
	var spots := [
		Vector2(-3100, 5200), Vector2(3200, 4700), Vector2(-2500, 6900),
		Vector2(2700, 7200), Vector2(3900, 2100), Vector2(-3900, 3300),
	]
	for idx_s in spots.size():
		var s: Vector2 = spots[idx_s]
		var h := rng.randf_range(540.0, 820.0)
		var w := rng.randf_range(38.0, 56.0)
		var sa := clampf(0.11 + 0.14 * float(idx_s), 0.05, 0.95)
		var bcol := _ws(Color(0.66, 0.84, 1.0), sa)
		var cc := _ws([CYAN, PINK, AMBER][idx_s % 3], sa)
		var uv_off := Vector2(rng.randf() * 100.0, rng.randf() * 100.0)
		for t in 4:
			var sc := lerpf(1.0, 0.56, float(t) / 4.0)
			_box(geos, "facade_glass", Vector3(w * sc, h * 0.25, w * sc),
				Vector3(s.x, (float(t) + 0.5) * h * 0.25, s.y), float(t) * 0.28, bcol, uv_off)
		_box(geos, "neon", Vector3(w * 0.68, 2.6, w * 0.68), Vector3(s.x, h * 0.76, s.y), 0.0, cc)
		_box(geos, "metal", Vector3(3.4, 42.0, 3.4), Vector3(s.x, h + 21.0, s.y))
		_box(geos, "neon", Vector3(2.4, 2.4, 2.4), Vector3(s.x, h + 43.0, s.y), 0.0, _ws(Color(1.0, 0.16, 0.12), sa))


static func _bridges(geos: Dictionary) -> void:
	for side in [-1.0, 1.0]:
		var x: float = 2620.0 * side
		var seed: float = 0.31 if side < 0.0 else 0.77
		var uvo := Vector2(seed * 70.0, seed * 40.0)
		_box(geos, "concrete", Vector3(22.0, 7.5, 1050.0), Vector3(x, 72.0, 2500.0), 0.0, _ws(Color.WHITE, seed), uvo)
		_box(geos, "neon", Vector3(1.4, 1.4, 1000.0), Vector3(x - 11.2 * side, 74.0, 2500.0), 0.0, _ws(CYAN, seed))
		for pz in [2180.0, 2820.0]:
			_box(geos, "concrete", Vector3(32.0, 174.0, 26.0), Vector3(x, 87.0, pz), 0.0, _ws(Color.WHITE, seed), uvo)
			_box(geos, "metal", Vector3(36.0, 6.0, 30.0), Vector3(x, 176.0, pz))
			for dz in [-330.0, -190.0, -60.0, 60.0, 190.0, 330.0]:
				var a := Vector3(x, 168.0, pz)
				var b := Vector3(x, 76.0, pz + float(dz))
				var mid := (a + b) * 0.5
				var d := b - a
				var length := d.length()
				var yaw := atan2(-d.z, d.x)
				_box(geos, "neon" if absf(float(dz)) > 100.0 else "metal", Vector3(length, 2.0, 2.0), mid, yaw, _ws(CYAN, seed))
		for dz in [-1.0, 1.0]:
			_box(geos, "concrete", Vector3(22.0, 7.5, 420.0), Vector3(x, 72.0, 2500.0 + float(dz) * 720.0), 0.0, _ws(Color.WHITE, seed), uvo)
