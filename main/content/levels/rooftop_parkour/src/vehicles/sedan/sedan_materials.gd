extends RefCounted
## Material + procedural texture factory for the hover sedan.
##
## Two runtime-generated 128x128 textures are shared by every material:
##   * a tileable tangent-space NORMAL map (fbm height -> gradient normals)
##   * a tileable DETAIL map (paint flake / micro roughness / grime variation)
## No StandardMaterial3D is used for any visible car surface.

const TEX_SIZE := 128

static var _normal_cache: ImageTexture
static var _detail_cache: ImageTexture


# ---------------------------------------------------------------- textures

static func _hash(ix: int, iy: int, seed: int) -> float:
	var h: int = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0x7fffffffffffffff
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


static func _pnoise(x: float, y: float, period: int, seed: int) -> float:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var fx := x - float(x0)
	var fy := y - float(y0)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0p := posmod(x0, period)
	var x1p := posmod(x0 + 1, period)
	var y0p := posmod(y0, period)
	var y1p := posmod(y0 + 1, period)
	var h00 := _hash(x0p, y0p, seed)
	var h10 := _hash(x1p, y0p, seed)
	var h01 := _hash(x0p, y1p, seed)
	var h11 := _hash(x1p, y1p, seed)
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)


static func normal_texture() -> Texture2D:
	if _normal_cache != null:
		return _normal_cache
	var n := TEX_SIZE
	var height := PackedFloat32Array()
	height.resize(n * n)
	for y in n:
		var fy := float(y) / float(n)
		for x in n:
			var fx := float(x) / float(n)
			var h := _pnoise(fx * 4.0, fy * 4.0, 4, 17) * 0.55
			h += _pnoise(fx * 9.0, fy * 9.0, 9, 29) * 0.30
			h += _pnoise(fx * 19.0, fy * 19.0, 19, 43) * 0.15
			height[y * n + x] = h
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var xm := posmod(x - 1, n)
			var xp := posmod(x + 1, n)
			var ym := posmod(y - 1, n)
			var yp := posmod(y + 1, n)
			var dx := height[y * n + xp] - height[y * n + xm]
			var dy := height[yp * n + x] - height[ym * n + x]
			var nx := -dx * 3.2
			var ny := -dy * 3.2
			var inv := 1.0 / sqrt(nx * nx + ny * ny + 1.0)
			img.set_pixel(x, y, Color(nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, inv * 0.5 + 0.5))
	img.generate_mipmaps()
	_normal_cache = ImageTexture.create_from_image(img)
	return _normal_cache


static func detail_texture() -> Texture2D:
	if _detail_cache != null:
		return _detail_cache
	var n := TEX_SIZE
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		var fy := float(y) / float(n)
		for x in n:
			var fx := float(x) / float(n)
			var v := _pnoise(fx * 12.0, fy * 12.0, 12, 71) * 0.45
			v += _pnoise(fx * 31.0, fy * 31.0, 31, 83) * 0.35
			v += _pnoise(fx * 67.0, fy * 67.0, 67, 97) * 0.20
			# a few brighter flecks for metallic flake
			var fleck := 0.0
			if _hash(int(fx * 128.0), int(fy * 128.0), 5) > 0.955:
				fleck = 0.35
			var c := clampf(v * 0.85 + fleck, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, c, c))
	img.generate_mipmaps()
	_detail_cache = ImageTexture.create_from_image(img)
	return _detail_cache


# ---------------------------------------------------------------- materials

static func _shader(kind: String) -> Shader:
	match kind:
		"paint":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
		"metal":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_metal.gdshader")
		"deck":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_deck.gdshader")
		"glass":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_glass.gdshader")
		"light":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
		"flame":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")
		"stage":
			return preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_stage.gdshader")
	return null


static func make(kind: String, params: Dictionary = {}) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _shader(kind)
	if kind in ["paint", "metal", "deck", "glass", "stage"]:
		mat.set_shader_parameter("normal_tex", normal_texture())
	if kind in ["paint", "metal", "deck"]:
		mat.set_shader_parameter("detail_tex", detail_texture())
	for key in params:
		mat.set_shader_parameter(key, params[key])
	return mat


static func car_materials() -> Dictionary:
	var out := {}
	out["paint"] = make("paint", {
		"style": 0,
		"paint_color": Color("3d6a74"),
		"paint_deep": Color("122029"),
		"accent_color": Color("82c4cc"),
		"primer_color": Color("9a9e9f"),
		"grime_color": Color("05070a"),
		"metallic_base": 0.58,
		"roughness_base": 0.26,
		"clearcoat_amount": 1.0,
		"wetness": 0.72,
		"normal_strength": 0.32,
		"seam_strength": 0.9,
	})
	out["detail_paint"] = make("paint", {
		"style": 0,
		"paint_color": Color("345c66"),
		"paint_deep": Color("101d25"),
		"accent_color": Color("82c4cc"),
		"metallic_base": 0.55,
		"roughness_base": 0.30,
		"wetness": 0.6,
		"normal_strength": 0.30,
	})
	out["metal"] = make("metal", {
		"style": 0,
		"tint": Color("4d565f"),
		"tint_alt": Color("232930"),
		"edge_color": Color("a8b0b8"),
		"roughness_base": 0.34,
		"brushed_strength": 0.36,
		"scratch_strength": 0.26,
		"grime_strength": 0.38,
		"seam_scale": 2.4,
		"normal_strength": 0.5,
		"wetness": 0.55,
	})
	out["detail_metal"] = make("metal", {
		"style": 0,
		"tint": Color("3c434b"),
		"tint_alt": Color("1a1f24"),
		"roughness_base": 0.38,
		"brushed_strength": 0.26,
		"grime_strength": 0.30,
		"normal_strength": 0.45,
	})
	out["chrome"] = make("metal", {
		"style": 0,
		"tint": Color("9aa4ae"),
		"tint_alt": Color("59636d"),
		"edge_color": Color("d6dee5"),
		"metallic_base": 1.0,
		"roughness_base": 0.12,
		"brushed_strength": 0.10,
		"scratch_strength": 0.16,
		"grime_strength": 0.18,
		"seam_scale": 1.1,
		"wetness": 0.75,
	})
	out["dark"] = make("metal", {
		"style": 0,
		"tint": Color("1e232a"),
		"tint_alt": Color("0c0f13"),
		"metallic_base": 0.25,
		"roughness_base": 0.58,
		"brushed_strength": 0.08,
		"scratch_strength": 0.10,
		"grime_strength": 0.50,
		"normal_strength": 0.5,
	})
	out["deck"] = make("deck", {
		"style": 0,
		"base_color": Color("242b33"),
		"plate_color": Color("353d46"),
		"scuff_color": Color("8a929b"),
		"wetness": 0.34,
	})
	out["glass"] = make("glass", {
		"style": 0,
		"tint_color": Color("0c1e28"),
		"rim_color": Color("9ad8e8"),
		"base_alpha": 0.50,
		"rain_amount": 0.75,
		"normal_strength": 0.75,
	})
	out["detail_glass"] = make("glass", {
		"style": 0,
		"tint_color": Color("081318"),
		"rim_color": Color("5fa2b4"),
		"base_alpha": 0.55,
		"rain_amount": 0.5,
	})
	out["light_head"] = make("light", {
		"style": 0,
		"tint": Color("cfe6ff"),
		"core_tint": Color("ffffff"),
		"energy": 4.2,
		"segments": 9.0,
		"stripe_mix": 0.35,
		"hot_spot": 0.9,
	})
	out["light_tail"] = make("light", {
		"style": 0,
		"tint": Color("ff1508"),
		"core_tint": Color("ff4a26"),
		"energy": 3.2,
		"segments": 26.0,
		"stripe_mix": 0.75,
		"hot_spot": 0.55,
	})
	out["detail_light_amber"] = make("light", {
		"style": 0,
		"tint": Color("ff8c1e"),
		"core_tint": Color("ffd9a0"),
		"energy": 2.4,
		"segments": 3.0,
		"stripe_mix": 0.2,
		"hot_spot": 0.6,
	})
	out["detail_light_cyan"] = make("light", {
		"style": 0,
		"tint": Color("45d8ff"),
		"core_tint": Color("d8fbff"),
		"energy": 1.9,
		"segments": 18.0,
		"stripe_mix": 0.5,
		"hot_spot": 0.5,
	})
	out["detail_light_red"] = make("light", {
		"style": 0,
		"tint": Color("ff2a20"),
		"core_tint": Color("ffb08a"),
		"energy": 2.2,
		"segments": 6.0,
		"stripe_mix": 0.3,
		"hot_spot": 0.8,
	})
	out["glow_cyan"] = make("flame", {
		"style": 4,
		"glow_color": Color("2f9fd8"),
		"hot_color": Color("8fdfff"),
		"strength": 4.2,
		"radial_power": 2.8,
		"noise_scale": 6.0,
		"flow_speed": 0.35,
		"seed": 2.0,
	})
	out["glow_throat"] = make("flame", {
		"style": 4,
		"glow_color": Color("ff6a1a"),
		"hot_color": Color("ffd0a0"),
		"strength": 2.8,
		"radial_power": 1.7,
		"noise_scale": 9.0,
		"flow_speed": 1.1,
		"seed": 5.0,
	})
	return out


static func flame_materials() -> Dictionary:
	return {
		"core": make("flame", {
			"style": 0,
			"core_color": Color("fff2cc"),
			"sheath_color": Color("ffb46a"),
			"outer_color": Color("ff7a28"),
			"energy": 2.2,
			"intensity": 1.45,
			"seed": 0.31,
			"length_power": 1.2,
			"layer": 1.0,
			"speed": 18.0,
		}),
		"mid": make("flame", {
			"style": 0,
			"core_color": Color("ffd28a"),
			"sheath_color": Color("ff6a1c"),
			"outer_color": Color("e83a08"),
			"energy": 1.5,
			"intensity": 1.0,
			"seed": 0.67,
			"length_power": 1.5,
			"layer": 0.55,
			"speed": 14.0,
		}),
		"outer": make("flame", {
			"style": 0,
			"core_color": Color("ffb066"),
			"sheath_color": Color("ff4a10"),
			"outer_color": Color("9e1a04"),
			"energy": 0.9,
			"intensity": 0.65,
			"seed": 0.94,
			"length_power": 2.1,
			"layer": 0.0,
			"speed": 10.0,
		}),
	}
