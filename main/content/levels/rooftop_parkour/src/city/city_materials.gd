extends RefCounted
## Procedural PBR material library for the rooftop_parkour city.
##
## Textures are generated once at startup from tileable FastNoiseLite domain
## noise (sampled on a torus so the edges wrap exactly) plus analytic panel /
## seam / pore / tie-rod patterns.  Every visible city surface uses a
## ShaderMaterial from this library.
##
## Material keys are frozen by the architecture contract:
##   facade_a, facade_b, facade_glass, concrete, metal, roof, neon,
##   billboard_frame, ground_wet

const SHADER := preload("res://rooftop_parkour/src/city/gfx/city_surface.gdshader")
const FAR_SHADER := preload("res://rooftop_parkour/src/city/gfx/city_far.gdshader")

const KEYS := [
	"facade_a", "facade_b", "facade_glass", "concrete", "metal",
	"roof", "neon", "billboard_frame", "ground_wet",
]
const MAT_IDS := {
	"facade_a": 0, "facade_b": 1, "facade_glass": 2, "concrete": 3,
	"metal": 4, "roof": 5, "neon": 6, "billboard_frame": 7, "ground_wet": 8,
}

const TEX_SIZE := 192

static var _built := false
static var _mats := {}
static var _shared: ShaderMaterial
static var _shared_far: ShaderMaterial
static var _textures := {}
static var _build_ms := 0.0
static var _wetness := 0.85
static var _rain := 0.0


static func build() -> Dictionary:
	if _built:
		return _mats
	var t0 := Time.get_ticks_usec()
	_gen_concrete()
	_gen_metal()
	_gen_roof()
	_gen_glass()
	_shared = _new_material(-1)
	_shared_far = _new_material(-1, true)
	for key in KEYS:
		var m := _new_material(int(MAT_IDS[key]))
		_mats[key] = m
	_mats["_shared"] = _shared
	_built = true
	_build_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	print("[city] procedural textures + materials: %.1f ms, %d families" % [_build_ms, 4])
	return _mats


static func materials() -> Dictionary:
	if not _built:
		build()
	return _mats


static func shared_material(far := false) -> ShaderMaterial:
	if not _built:
		build()
	return _shared_far if far else _shared


## V5 Upper-city variant: deep-sea sapphire coated curtain walls + champagne-titanium
## anodized mullions/louvers + diverse flowing neon & 3D parallax interiors.
static func upper_material(far := false) -> ShaderMaterial:
	if far:
		var mf := far_chunk_material()
		mf.set_shader_parameter("upper_mode", 1.0)
		mf.set_shader_parameter("haze_color", Color(0.016, 0.024, 0.068))
		mf.set_shader_parameter("haze_top", Color(0.036, 0.048, 0.125))
		mf.set_shader_parameter("lit_ratio", 0.30)
		mf.set_shader_parameter("emissive_boost", 1.18)
		return mf
	var m := _new_material(-1, false)
	m.set_shader_parameter("upper_mode", 1.0)
	m.set_shader_parameter("emissive_boost", 1.16)
	m.set_shader_parameter("ground_pool_gain", 1.65)
	m.set_shader_parameter("neon_a", Color(0.16, 0.84, 1.00))
	m.set_shader_parameter("neon_b", Color(1.00, 0.24, 0.66))
	m.set_shader_parameter("neon_c", Color(1.00, 0.76, 0.36))
	return m


## Static upper-city backdrop material.
static func backdrop_material() -> ShaderMaterial:
	var m := _new_material(-1, true)
	m.set_shader_parameter("upper_mode", 1.0)
	m.set_shader_parameter("emissive_boost", 1.18)
	m.set_shader_parameter("ground_pool_gain", 1.65)
	m.set_shader_parameter("neon_a", Color(0.16, 0.84, 1.00))
	m.set_shader_parameter("neon_b", Color(1.00, 0.24, 0.66))
	m.set_shader_parameter("neon_c", Color(1.00, 0.76, 0.36))
	return m


static func far_chunk_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FAR_SHADER
	m.set_shader_parameter("upper_mode", 0.0)
	m.set_shader_parameter("haze_color", Color(0.014, 0.018, 0.042))
	m.set_shader_parameter("haze_top", Color(0.028, 0.036, 0.082))
	m.set_shader_parameter("haze_start", 1850.0)
	m.set_shader_parameter("haze_end", 9200.0)
	m.set_shader_parameter("lit_ratio", 0.24)
	m.set_shader_parameter("emissive_boost", 1.05)
	return m


static func mat_id(key: String) -> int:
	return int(MAT_IDS.get(key, 3))


static func build_ms() -> float:
	return _build_ms


static func set_weather(wetness: float, rain := 0.0) -> void:
	_wetness = clampf(wetness, 0.0, 1.0)
	_rain = clampf(rain, 0.0, 1.0)
	for m in _mats.values():
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("wetness", _wetness)
			(m as ShaderMaterial).set_shader_parameter("rain_amount", _rain)


# ------------------------------------------------------------------ materials

static func _new_material(force_id: int, far := false) -> ShaderMaterial:
	if not _textures.has("concrete_a"):
		_gen_concrete()
		_gen_metal()
		_gen_roof()
		_gen_glass()
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("tex_concrete_a", _textures["concrete_a"])
	m.set_shader_parameter("tex_concrete_n", _textures["concrete_n"])
	m.set_shader_parameter("tex_concrete_r", _textures["concrete_r"])
	m.set_shader_parameter("tex_metal_a", _textures["metal_a"])
	m.set_shader_parameter("tex_metal_n", _textures["metal_n"])
	m.set_shader_parameter("tex_metal_r", _textures["metal_r"])
	m.set_shader_parameter("tex_roof_a", _textures["roof_a"])
	m.set_shader_parameter("tex_roof_n", _textures["roof_n"])
	m.set_shader_parameter("tex_roof_r", _textures["roof_r"])
	m.set_shader_parameter("tex_glass_a", _textures["glass_a"])
	m.set_shader_parameter("tex_glass_n", _textures["glass_n"])
	m.set_shader_parameter("tex_glass_r", _textures["glass_r"])
	m.set_shader_parameter("wetness", _wetness)
	m.set_shader_parameter("rain_amount", _rain)
	m.set_shader_parameter("emissive_boost", 1.05)
	m.set_shader_parameter("ground_pool_gain", 0.55)
	# V4 Lower City default neon triad: furnace molten orange, imperial crimson, industrial cyan
	m.set_shader_parameter("neon_a", Color(1.00, 0.54, 0.18))
	m.set_shader_parameter("neon_b", Color(1.00, 0.18, 0.26))
	m.set_shader_parameter("neon_c", Color(0.24, 0.78, 0.96))
	m.set_shader_parameter("force_mat", force_id)
	m.set_shader_parameter("far_lod", 1.0 if far else 0.0)
	return m


# --------------------------------------------------------------- generation

static func _noise(seed: int, freq := 1.0, octaves := 5, gain := 0.5) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.fractal_gain = gain
	n.fractal_lacunarity = 2.03
	return n


static func _toroid(u: float, v: float, major := 1.0, minor := 0.62) -> Vector3:
	var cv := cos(v)
	return Vector3((major + minor * cv) * cos(u),
		(major + minor * cv) * sin(u), minor * sin(v)) * 1.45


static func _gen_family(name: String, tile_m: float, kind: int) -> void:
	var w := TEX_SIZE
	var h := TEX_SIZE
	var n_big := _noise(hash(name) & 0x7fffffff, 1.0, 5, 0.52)
	var n_mid := _noise((hash(name) ^ 0x5f3759df) & 0x7fffffff, 2.4, 3, 0.55)
	var n_fine := _noise((hash(name) + 911) & 0x7fffffff, 7.5, 2, 0.5)
	var albedo := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var normal := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rough := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var height := PackedFloat32Array()
	height.resize(w * h)
	var base := Color(0.45, 0.46, 0.48)
	var rgh := PackedFloat32Array()
	rgh.resize(w * h)
	for y in h:
		var v := TAU * (float(y) + 0.5) / float(h)
		var zm := (float(y) + 0.5) / float(h) * tile_m
		for x in w:
			var u := TAU * (float(x) + 0.5) / float(w)
			var xm := (float(x) + 0.5) / float(w) * tile_m
			var p := _toroid(u, v)
			var a := n_big.get_noise_3d(p.x, p.y, p.z)
			var b := n_mid.get_noise_3d(p.x * 2.3, p.y * 2.3, p.z * 2.3)
			var c := n_fine.get_noise_3d(p.x * 6.0, p.y * 6.0, p.z * 6.0)
			var i := y * w + x
			var hgt := a * 0.55 + b * 0.3 + c * 0.15
			var col := base
			var r := 0.7
			match kind:
				0:  # Raw architectural concrete: formwork panel seams, tie-rod cones & rain grime
					var sx := _line(xm, 2.0)
					var sy := _line(zm, 1.333)
					var seam := maxf(sx, sy * 0.88)
					var tie_hole := _rivets(xm, zm, 1.0, 1.333, 0.055)
					var pore := smoothstep(0.60, 0.90, c) * 0.55 + smoothstep(0.68, 0.95, b) * 0.32
					hgt = hgt * 0.42 - seam * 0.065 - tie_hole * 0.055 - pore * 0.020
					col = Color(0.46, 0.46, 0.48).lerp(Color(0.58, 0.57, 0.59), a * 0.5 + 0.5)
					col = col.darkened(seam * 0.38 + tie_hole * 0.48 + pore * 0.18)
					col = col.lerp(Color(0.28, 0.27, 0.29), smoothstep(0.2, 0.8, b) * 0.22)
					r = 0.82 + b * 0.10 + pore * 0.06
				1:  # Anodized titanium / armored steel panels, crisp seams & rivets
					var sx := _line(xm, 1.0)
					var sy := _line(zm, 1.0)
					var seam := maxf(sx, sy)
					var rivet := _rivets(xm, zm, 0.5, 1.0, 0.042)
					var brush := sin(zm * 48.0 + c * 2.5) * 0.015
					hgt = hgt * 0.24 - seam * 0.055 + rivet * 0.032 + brush
					col = Color(0.48, 0.50, 0.55).lerp(Color(0.62, 0.64, 0.68), a * 0.5 + 0.5)
					col = col.darkened(seam * 0.40)
					r = 0.24 + b * 0.12 + seam * 0.14
				2:  # Roof membrane, gravel & reflective rain puddles
					var puddle := smoothstep(0.26, 0.60, -b * 0.8 + a * 0.4 + 0.16)
					var gravel := smoothstep(0.45, 0.90, c)
					hgt = hgt * 0.75 + gravel * 0.045 - puddle * 0.055
					col = Color(0.22, 0.23, 0.26).lerp(Color(0.32, 0.33, 0.36), a * 0.5 + 0.5)
					col = col.lerp(Color(0.11, 0.14, 0.18), puddle * 0.78)
					col = col.lightened(gravel * 0.06)
					r = 0.84 + b * 0.08 - puddle * 0.76
				3:  # Coated curtain-wall glazing: sleek optical glass with subtle rain streaks
					var streak := smoothstep(0.045, 0.0, absf(sin(xm * 2.4 + a * 2.0))) * smoothstep(0.15, 0.75, b)
					var smudge := smoothstep(0.35, 0.85, b) * smoothstep(0.7, 0.2, c)
					hgt = hgt * 0.10 - streak * 0.010 - smudge * 0.008
					col = Color(0.24, 0.32, 0.46).lerp(Color(0.34, 0.44, 0.58), a * 0.4 + 0.5)
					col = col.darkened(streak * 0.10 + smudge * 0.06)
					r = 0.08 + b * 0.05 + streak * 0.14 + smudge * 0.10
			height[i] = hgt
			rgh[i] = clampf(r, 0.04, 0.98)
			albedo.set_pixel(x, y, Color(col.r, col.g, col.b, 1.0))
			rough.set_pixel(x, y, Color(rgh[i], rgh[i], rgh[i], 1.0))
	var strength := 2.6
	match kind:
		0: strength = 2.6
		1: strength = 2.0
		2: strength = 3.0
		3: strength = 0.45
	for y in h:
		for x in w:
			var hl := height[y * w + (x - 1 + w) % w]
			var hr := height[y * w + (x + 1) % w]
			var hd := height[((y - 1 + h) % h) * w + x]
			var hu := height[((y + 1) % h) * w + x]
			var nx := (hl - hr) * strength
			var ny := (hd - hu) * strength
			var n := Vector3(nx, ny, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))
	albedo.generate_mipmaps()
	normal.generate_mipmaps()
	rough.generate_mipmaps()
	_textures[name + "_a"] = ImageTexture.create_from_image(albedo)
	_textures[name + "_n"] = ImageTexture.create_from_image(normal)
	_textures[name + "_r"] = ImageTexture.create_from_image(rough)


static func _line(x: float, period: float) -> float:
	var f := fposmod(x, period)
	var d := minf(f, period - f)
	return 1.0 - smoothstep(0.0, 0.024, d)


static func _rivets(x: float, y: float, px: float, py: float, r: float) -> float:
	var fx := fposmod(x - px * 0.5, px)
	var fy := fposmod(y - py * 0.5, py)
	var d := sqrt(fx * fx + fy * fy)
	return 1.0 - smoothstep(r * 0.35, r, d)


static func _gen_concrete() -> void:
	_gen_family("concrete", 4.0, 0)


static func _gen_metal() -> void:
	_gen_family("metal", 2.0, 1)


static func _gen_roof() -> void:
	_gen_family("roof", 6.0, 2)


static func _gen_glass() -> void:
	_gen_family("glass", 4.0, 3)
