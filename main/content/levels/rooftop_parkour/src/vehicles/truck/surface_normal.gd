extends RefCounted
## Procedural, seamlessly tiling normal map shared by all truck materials.
## Rolled-steel grain + dents + a grid of rivet heads, generated once in memory.

static var cached: ImageTexture


static func texture() -> ImageTexture:
	if cached != null:
		return cached
	const RES := 256
	var height := PackedFloat32Array()
	height.resize(RES * RES)
	for y in RES:
		for x in RES:
			var u := float(x) / RES
			var v := float(y) / RES
			height[y * RES + x] = _height(u, v)
	# Normals from central differences (wrapped for seamless tiling).
	var pixels := PackedByteArray()
	pixels.resize(RES * RES * 3)
	for y in RES:
		for x in RES:
			var hl := height[y * RES + (x + RES - 1) % RES]
			var hr := height[y * RES + (x + 1) % RES]
			var hd := height[((y + RES - 1) % RES) * RES + x]
			var hu := height[((y + 1) % RES) * RES + x]
			var n := Vector3((hl - hr) * 7.0, (hd - hu) * 7.0, 1.0).normalized()
			var i := (y * RES + x) * 3
			pixels[i] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			pixels[i + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
	var img := Image.create_from_data(RES, RES, false, Image.FORMAT_RGB8, pixels)
	img.generate_mipmaps(true)
	cached = ImageTexture.create_from_image(img)
	return cached


static func _height(u: float, v: float) -> float:
	var h := 0.5
	# Rolled steel: long shallow waves plus brushed micro grain.
	h += 0.040 * sin(TAU * (u * 7.0 + v * 2.0) + 0.8)
	h += 0.016 * sin(TAU * (u * 19.0 - v * 13.0) + 2.1)
	# Dents / hammer marks scattered over the tile.
	for d in [Vector3(0.17, 0.62, 0.030), Vector3(0.72, 0.21, 0.022),
			Vector3(0.46, 0.88, 0.018), Vector3(0.88, 0.55, 0.026)]:
		var du := absf(u - d.x)
		var dv := absf(v - d.y)
		du = minf(du, 1.0 - du)
		dv = minf(dv, 1.0 - dv)
		h -= d.z * exp(-(du * du + dv * dv) / 0.0009)
	# Rivet grid: four rows of domed heads.
	for ry in 4:
		for rx in 4:
			var cu := (float(rx) + 0.5 + (0.18 if ry % 2 == 1 else 0.0)) / 4.0
			var cv := (float(ry) + 0.5) / 4.0
			var ru := absf(u - cu)
			ru = minf(ru, 1.0 - ru)
			var rv := absf(v - cv)
			rv = minf(rv, 1.0 - rv)
			var d2 := ru * ru + rv * rv
			h += 0.045 * exp(-d2 / 0.00028)
	# Panel seam grooves around the tile border.
	var su := minf(u, 1.0 - u)
	var sv := minf(v, 1.0 - v)
	h -= 0.06 * exp(-(su * su) / 0.00002)
	h -= 0.06 * exp(-(sv * sv) / 0.00002)
	return h
