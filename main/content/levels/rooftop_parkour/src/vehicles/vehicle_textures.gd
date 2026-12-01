class_name RooftopVehicleTextures
extends RefCounted
## Procedural PBR texture synthesizer & cache for rooftop_parkour hover vehicles.
## Generates Albedo + Tangent-Space Normal + Roughness ImageTextures for:
##   - "metal_armor"     : brushed painted armor plating with micro-grain & rivets
##   - "carbon_fiber"    : 2x2 twill carbon-fiber weave
##   - "brushed_metal"   : directional brushed black-gold / titanium / chrome
##   - "antislip_deck"   : diamond-plate / perforated anti-slip combat deck grating
##   - "warning_stripe"  : diagonal industrial hazard chevrons with weathered edges
##   - "corrugated_cargo": ribbed industrial container panels with seam grime
##   - "police_armor"    : tactical dark composite plating with subtle micro-hex

const TEX_SIZE: int = 256

static var _cache: Dictionary = {}


static func get_texture_set(kind: String) -> Dictionary:
	if _cache.has(kind):
		return _cache[kind]
	var tex_set: Dictionary
	match kind:
		"metal_armor":
			tex_set = _build_metal_armor()
		"carbon_fiber":
			tex_set = _build_carbon_fiber()
		"brushed_metal":
			tex_set = _build_brushed_metal()
		"antislip_deck":
			tex_set = _build_antislip_deck()
		"warning_stripe":
			tex_set = _build_warning_stripe()
		"corrugated_cargo":
			tex_set = _build_corrugated_cargo()
		"police_armor":
			tex_set = _build_police_armor()
		_:
			tex_set = _build_metal_armor()
	_cache[kind] = tex_set
	return tex_set


static func clear_cache() -> void:
	_cache.clear()


static func _hash(x: int, y: int, seed_val: int) -> float:
	var n: int = (x * 374761393 + y * 668265263 + seed_val * 1442695041) & 0x7fffffff
	n = (n ^ (n >> 13)) * 1274126177
	n = (n ^ (n >> 16)) & 0x7fffffff
	return float(n & 0xffff) / 65535.0


static func _pack_textures(albedo_bytes: PackedByteArray, height_buf: PackedFloat32Array,
		rough_bytes: PackedByteArray, normal_strength: float) -> Dictionary:
	var s: int = TEX_SIZE
	var normal_bytes := PackedByteArray()
	normal_bytes.resize(s * s * 3)

	for y in s:
		var ym: int = (y - 1 + s) % s
		var yp: int = (y + 1) % s
		for x in s:
			var xm: int = (x - 1 + s) % s
			var xp: int = (x + 1) % s
			var h_l: float = height_buf[y * s + xm]
			var h_r: float = height_buf[y * s + xp]
			var h_u: float = height_buf[ym * s + x]
			var h_d: float = height_buf[yp * s + x]
			var dx: float = (h_l - h_r) * normal_strength
			var dy: float = (h_u - h_d) * normal_strength
			var inv_len: float = 1.0 / sqrt(dx * dx + dy * dy + 1.0)
			var nx: float = dx * inv_len
			var ny: float = dy * inv_len
			var nz: float = inv_len
			var idx: int = (y * s + x) * 3
			normal_bytes[idx] = clampi(int((nx * 0.5 + 0.5) * 255.0), 0, 255)
			normal_bytes[idx + 1] = clampi(int((ny * 0.5 + 0.5) * 255.0), 0, 255)
			normal_bytes[idx + 2] = clampi(int((nz * 0.5 + 0.5) * 255.0), 0, 255)

	var img_albedo := Image.create_from_data(s, s, false, Image.FORMAT_RGB8, albedo_bytes)
	img_albedo.generate_mipmaps()
	var img_normal := Image.create_from_data(s, s, false, Image.FORMAT_RGB8, normal_bytes)
	img_normal.generate_mipmaps()
	var img_rough := Image.create_from_data(s, s, false, Image.FORMAT_L8, rough_bytes)
	img_rough.generate_mipmaps()

	return {
		"albedo": ImageTexture.create_from_image(img_albedo),
		"normal": ImageTexture.create_from_image(img_normal),
		"roughness": ImageTexture.create_from_image(img_rough),
	}


static func _build_metal_armor() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		var streak: float = (_hash(0, y, 11) - 0.5) * 0.05
		for x in s:
			var grain: float = (_hash(x, y, 17) - 0.5) * 0.045
			var px: int = x % 128
			var py: int = y % 128
			var seam: bool = (px < 2 or py < 2)
			var rivet: bool = ((px == 8 or px == 120) and (py == 8 or py == 120))
			var base: float = 0.86 + streak + grain
			var hv: float = 0.5 + streak * 0.6 + grain * 0.5
			var rv: float = 0.48 + grain * 1.4
			if seam:
				base *= 0.58
				hv = 0.12
				rv = 0.85
			elif rivet:
				base *= 1.08
				hv = 0.88
				rv = 0.30
			var c: int = clampi(int(base * 255.0), 0, 255)
			var idx: int = (y * s + x) * 3
			albedo[idx] = c
			albedo[idx + 1] = c
			albedo[idx + 2] = clampi(c + 4, 0, 255)
			h[y * s + x] = hv
			rough[y * s + x] = clampi(int(rv * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 2.4)


static func _build_carbon_fiber() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		for x in s:
			# 2x2 twill carbon fiber weave (8px cell pitch)
			var cell_x: int = x / 4
			var cell_y: int = y / 4
			var lx: float = float(x % 4) / 4.0
			var ly: float = float(y % 4) / 4.0
			var twill: int = (cell_x + cell_y) & 3
			var warp: bool = (twill < 2)
			var arch: float
			var sheen: float
			if warp:
				arch = sin(lx * PI) * 0.75 + sin(ly * PI) * 0.25
				sheen = 0.28 + 0.14 * arch
			else:
				arch = sin(ly * PI) * 0.75 + sin(lx * PI) * 0.25
				sheen = 0.16 + 0.10 * arch
			var micro: float = (_hash(x, y, 43) - 0.5) * 0.025
			var v: float = clampf(sheen + micro, 0.06, 0.52)
			var idx: int = (y * s + x) * 3
			albedo[idx] = clampi(int(v * 255.0), 0, 255)
			albedo[idx + 1] = clampi(int((v * 1.02) * 255.0), 0, 255)
			albedo[idx + 2] = clampi(int((v * 1.08) * 255.0), 0, 255)
			h[y * s + x] = 0.25 + arch * 0.65
			rough[y * s + x] = clampi(int((0.24 + (1.0 - arch) * 0.34) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 3.2)


static func _build_brushed_metal() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		var row_noise: float = (_hash(3, y, 71) - 0.5) * 0.12
		var row_fine: float = (_hash(9, y / 2, 73) - 0.5) * 0.06
		for x in s:
			var x_mod: float = (_hash(x / 8, y, 79) - 0.5) * 0.04
			var base: float = clampf(0.84 + row_noise + row_fine + x_mod, 0.62, 0.98)
			var c: int = clampi(int(base * 255.0), 0, 255)
			var idx: int = (y * s + x) * 3
			albedo[idx] = c
			albedo[idx + 1] = c
			albedo[idx + 2] = c
			h[y * s + x] = 0.5 + row_noise * 0.9 + x_mod * 0.5
			rough[y * s + x] = clampi(int((0.28 + absf(row_noise) * 1.6) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 2.2)


static func _build_antislip_deck() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		for x in s:
			# Industrial diamond tread + subtle modular deck panel border
			var gx: int = x % 32
			var gy: int = y % 32
			var fx: float = (float(gx) / 32.0) * 2.0 - 1.0
			var fy: float = (float(gy) / 32.0) * 2.0 - 1.0
			var parity: bool = (((x / 32) + (y / 32)) & 1) == 0
			var u: float = fx if parity else fy
			var v: float = fy if parity else fx
			var lug: float = 1.0 - maxf(absf(u) * 1.45, absf(v) * 4.2)
			var raised: float = clampf(lug * 2.4, 0.0, 1.0)
			var panel_border: bool = (x % 128 < 2 or y % 128 < 2)
			var grit: float = (_hash(x, y, 101) - 0.5) * 0.06

			var base: float = 0.34 + raised * 0.18 + grit
			var hv: float = 0.32 + raised * 0.62 + grit * 0.3
			var rv: float = 0.72 - raised * 0.28 + grit * 0.5
			if panel_border:
				base *= 0.55
				hv = 0.08
				rv = 0.90
			var c: int = clampi(int(base * 255.0), 0, 255)
			var idx: int = (y * s + x) * 3
			albedo[idx] = c
			albedo[idx + 1] = clampi(c + 3, 0, 255)
			albedo[idx + 2] = clampi(c + 7, 0, 255)
			h[y * s + x] = hv
			rough[y * s + x] = clampi(int(clampf(rv, 0.1, 0.98) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 4.2)


static func _build_warning_stripe() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		for x in s:
			var diag: int = (x + y) % 64
			var is_yellow: bool = (diag < 32)
			var wear: float = _hash(x / 2, y / 2, 131)
			var scuff: bool = (wear > 0.91)
			var edge: bool = (diag == 0 or diag == 32)
			var r_col: float
			var g_col: float
			var b_col: float
			if scuff:
				r_col = 0.38
				g_col = 0.40
				b_col = 0.42
			elif is_yellow:
				r_col = 0.94
				g_col = 0.72
				b_col = 0.08
			else:
				r_col = 0.11
				g_col = 0.12
				b_col = 0.14
			var grain: float = (_hash(x, y, 137) - 0.5) * 0.05
			var idx: int = (y * s + x) * 3
			albedo[idx] = clampi(int((r_col + grain) * 255.0), 0, 255)
			albedo[idx + 1] = clampi(int((g_col + grain) * 255.0), 0, 255)
			albedo[idx + 2] = clampi(int((b_col + grain) * 255.0), 0, 255)
			h[y * s + x] = 0.35 if scuff else (0.52 if edge else 0.58)
			rough[y * s + x] = clampi(int((0.36 if scuff else 0.62) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 2.0)


static func _build_corrugated_cargo() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		var grime: float = clampf(float(y) / float(s), 0.0, 1.0)
		var horiz_rib: bool = (y % 128 < 5)
		for x in s:
			var rib_phase: float = float(x % 32) / 32.0
			var rib_h: float = 0.0
			if rib_phase < 0.25:
				rib_h = rib_phase / 0.25
			elif rib_phase < 0.55:
				rib_h = 1.0
			elif rib_phase < 0.80:
				rib_h = 1.0 - (rib_phase - 0.55) / 0.25
			else:
				rib_h = 0.0
			var noise: float = (_hash(x, y, 163) - 0.5) * 0.06
			var base: float = 0.72 + rib_h * 0.14 - grime * 0.12 + noise
			var hv: float = 0.20 + rib_h * 0.68
			var rv: float = 0.58 + (1.0 - rib_h) * 0.18 + grime * 0.12
			if horiz_rib:
				base *= 0.82
				hv = 0.92
				rv = 0.45
			var c: int = clampi(int(base * 255.0), 0, 255)
			var idx: int = (y * s + x) * 3
			albedo[idx] = c
			albedo[idx + 1] = c
			albedo[idx + 2] = clampi(c + 3, 0, 255)
			h[y * s + x] = hv
			rough[y * s + x] = clampi(int(clampf(rv, 0.1, 0.98) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 4.5)


static func _build_police_armor() -> Dictionary:
	var s: int = TEX_SIZE
	var albedo := PackedByteArray()
	albedo.resize(s * s * 3)
	var rough := PackedByteArray()
	rough.resize(s * s)
	var h := PackedFloat32Array()
	h.resize(s * s)

	for y in s:
		for x in s:
			var hx: float = float(x % 16) / 16.0 - 0.5
			var hy: float = float(y % 16) / 16.0 - 0.5
			var d: float = absf(hx) + absf(hy) * 0.866
			var hex_line: float = 1.0 if d > 0.66 else 0.0
			var seam: bool = (x % 128 < 2 or y % 128 < 2)
			var grain: float = (_hash(x, y, 199) - 0.5) * 0.04
			var base: float = 0.68 - hex_line * 0.09 + grain
			var hv: float = 0.56 - hex_line * 0.24
			var rv: float = 0.46 + hex_line * 0.22 + grain
			if seam:
				base *= 0.52
				hv = 0.10
				rv = 0.85
			var c: int = clampi(int(base * 255.0), 0, 255)
			var idx: int = (y * s + x) * 3
			albedo[idx] = c
			albedo[idx + 1] = clampi(c + 4, 0, 255)
			albedo[idx + 2] = clampi(c + 10, 0, 255)
			h[y * s + x] = hv
			rough[y * s + x] = clampi(int(clampf(rv, 0.1, 0.98) * 255.0), 0, 255)
	return _pack_textures(albedo, h, rough, 2.8)
