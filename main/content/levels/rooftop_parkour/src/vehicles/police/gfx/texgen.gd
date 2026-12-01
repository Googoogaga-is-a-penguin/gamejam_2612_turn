extends RefCounted
## Runtime-generated, tileable normal maps for the police interceptor.
##
## Everything is produced in memory so the vehicle stays self-contained and
## prepare_game only has to relocate scripts/shaders. Both maps are cached for
## the whole process: three police cars share two textures.

const RES := 256

static var _grain: ImageTexture
static var _tread: ImageTexture

## Fine painted-metal grain + shallow tool marks. Derivatives of a sum of
## integer-frequency sine waves keep the texture perfectly tileable.
static func grain_normal() -> ImageTexture:
	if _grain != null:
		return _grain
	# [fx, fy, amplitude, phase]
	var terms := [
		[7.0, 11.0, 0.32, 0.0], [13.0, 5.0, 0.26, 1.7], [19.0, 23.0, 0.18, 3.1],
		[31.0, 17.0, 0.12, 0.6], [41.0, 37.0, 0.09, 2.2], [53.0, 47.0, 0.07, 4.4],
		[9.0, 61.0, 0.10, 5.1], [67.0, 13.0, 0.05, 1.1], [29.0, 71.0, 0.04, 3.8],
	]
	var pixels := PackedByteArray()
	pixels.resize(RES * RES * 3)
	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var hx := 0.0
			var hy := 0.0
			for term in terms:
				var fx: float = term[0]
				var fy: float = term[1]
				var amp: float = term[2]
				var ph: float = term[3]
				var c := cos(TAU * (fx * u + fy * v) + ph) * amp * TAU
				hx += c * fx
				hy += c * fy
			var n := Vector3(-hx * 0.006, -hy * 0.006, 1.0).normalized()
			var i := (y * RES + x) * 3
			pixels[i] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
	_grain = _texture(pixels)
	return _grain

## Anti-slip tread plate: staggered diamond pyramids with a machined bevel.
static func tread_normal() -> ImageTexture:
	if _tread != null:
		return _tread
	var pixels := PackedByteArray()
	pixels.resize(RES * RES * 3)
	var e := 1.0 / float(RES)
	for y in RES:
		var v := float(y) / float(RES)
		for x in RES:
			var u := float(x) / float(RES)
			var h := _tread_height(u, v)
			var dx := _tread_height(u + e, v) - _tread_height(u - e, v)
			var dy := _tread_height(u, v + e) - _tread_height(u, v - e)
			var n := Vector3(-dx * 2.2, -dy * 2.2, 1.0).normalized()
			var i := (y * RES + x) * 3
			pixels[i] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
	_tread = _texture(pixels)
	return _tread

static func _tread_height(u: float, v: float) -> float:
	# Rotate the plate 45 degrees, stagger alternate rows, then emboss a
	# truncated diamond (flat top, chamfered sides).
	var ru := (u + v) * 7.0
	var rv := (u - v) * 7.0
	var row := floorf(rv)
	ru += 0.5 * fmod(row, 2.0)
	var a := absf(fposmod(ru, 1.0) - 0.5)
	var b := absf(fposmod(rv, 1.0) - 0.5)
	var d := maxf(a, b)
	var h := 1.0 - smoothstep(0.20, 0.30, d)
	# shallow cross groove between stamps
	h -= 0.16 * smoothstep(0.44, 0.49, maxf(a, b))
	return h

static func _texture(pixels: PackedByteArray) -> ImageTexture:
	var img := Image.create_from_data(RES, RES, false, Image.FORMAT_RGB8, pixels)
	img.generate_mipmaps(true)
	return ImageTexture.create_from_image(img)
