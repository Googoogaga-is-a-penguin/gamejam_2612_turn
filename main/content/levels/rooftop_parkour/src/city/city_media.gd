extends RefCounted
## Media curtain walls, shop signs and light-flow strips.
##
## One shared ShaderMaterial + one ArrayMesh per detail chunk (<=1 extra draw).
## Upper lots within 150 m of the main traffic loop get 2–4 large media panels
## facing oncoming traffic; lower lots get dense 2–5 shop signs / vertical
## signs / rooftop boards.  Bridges get an underside lightbox.
##
## Panel data is baked per vertex: UV2.x = mode, UV2.y = poster index,
## COLOR.rgb = low-saturation tint, COLOR.a = seed.  Poster mode samples the
## shared billboard_library atlas (4x4).

const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Atlas = preload("res://rooftop_parkour/src/billboards/poster_atlas.gd")
const SHADER := preload("res://rooftop_parkour/src/city/gfx/city_media.gdshader")
const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY

const LOW_SAT := [
	Color(0.92, 0.70, 0.38), Color(0.30, 0.68, 0.64), Color(0.62, 0.26, 0.40),
	Color(0.88, 0.82, 0.70), Color(0.42, 0.52, 0.80),
]

static var _mat: ShaderMaterial
static var _atlas_bound := false


static func material() -> ShaderMaterial:
	if _mat != null:
		return _mat
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("intensity", 1.15)
	var tex := Atlas.get_atlas_texture()
	if tex != null:
		_mat.set_shader_parameter("poster_tex", tex)
		_mat.set_shader_parameter("atlas_ready", 1.0)
	else:
		_mat.set_shader_parameter("atlas_ready", 0.0)
		if not _atlas_bound:
			_atlas_bound = true
			Atlas.when_ready(func(t: Texture2D) -> void:
				_mat.set_shader_parameter("poster_tex", t)
				_mat.set_shader_parameter("atlas_ready", 1.0))
	return _mat


static func build_chunk(plan: Dictionary, lots: Array, detail: int, focus_m: Vector3,
		bridges: Array = []) -> Dictionary:
	if detail < 1 or lots.is_empty():
		return {"mesh": null, "panels": 0, "tris": 0}
	var origin: Vector3 = plan["origin"]
	var b := _Geo.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan.get("seed", 1)) ^ 0x51ed270b
	var panels := 0
	for lot in lots:
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var zone := String(lot.get("zone", "lower"))
		var style := int(lot.get("style", 0))
		var dist_upper := _dist_to_polyline(Vector2(c.x, c.z), Lots.CORRIDORS[1]["pts"])
		if zone == "upper" and dist_upper < 150.0:
			panels += _upper_media(b, rng, lot, c, fp, h, style, dist_upper)
		elif zone == "lower":
			panels += _lower_media(b, rng, lot, c, fp, h, style)
		# every tall building gets 1–2 light-flow spines
		if h > 55.0 and rng.randf() < 0.45:
			_spine(b, rng, c, fp, h, rng.randi() % 3)
	for br in bridges:
		_bridge_box(b, br)
	if b.is_empty():
		return {"mesh": null, "panels": panels, "tris": 0}
	var mesh := b.build(origin)
	return {"mesh": mesh, "panels": panels, "tris": b.tris}


# ----------------------------------------------------------------- placement

static func _upper_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		c: Vector3, fp: Vector2, h: float, style: int, _dist: float) -> int:
	var near_pt := _nearest_on_polyline(Vector2(c.x, c.z), Lots.CORRIDORS[1]["pts"])
	var dx := near_pt.x - c.x
	var dz := near_pt.y - c.z
	var n: Vector3
	var face_len: float
	if absf(dx) >= absf(dz):
		n = Vector3(signf(dx), 0, 0)
		face_len = fp.y
	else:
		n = Vector3(0, 0, signf(dz))
		face_len = fp.x
	var yaw := atan2(n.x, n.z)
	var half := (fp.x if absf(n.x) > 0.5 else fp.y) * 0.5
	var count := rng.randi_range(2, 4)
	var made := 0
	var used_y: Array = []
	for i in count:
		var w := minf(rng.randf_range(20.0, 50.0), maxf(8.0, face_len - 2.0))
		var ph := rng.randf_range(14.0, minf(40.0, h * 0.34))
		var y := clampf(rng.randf_range(16.0, maxf(18.0, h - ph - 8.0)), 16.0, maxf(16.0, h - ph - 6.0))
		var ok := true
		for yy in used_y:
			if absf(y - float(yy)) < ph * 0.85:
				ok = false
		if not ok:
			continue
		used_y.append(y)
		var along := rng.randf_range(-face_len * 0.28, face_len * 0.28)
		var right := Vector3(n.z, 0, -n.x)
		var center := c + n * (half + 1.15) + right * along + Vector3(0, y, 0)
		# dark housing / frame, touching the facade
		b.add_box(Vector3(w + 1.6, ph + 1.6, 1.2), center - n * 0.65, yaw, 5,
			Color(0.32, 0.34, 0.38), rng.randf())
		# two support arms
		for sy in [-1.0, 1.0]:
			b.add_box(Vector3(0.6, 0.6, 2.2), center + Vector3(0, sy * ph * 0.38, 0) - n * 0.1, yaw, 5,
				Color(0.28, 0.30, 0.34), rng.randf())
		# media screen
		var mode := 0 if i == 0 else (1 + rng.randi() % 3)
		var poster := (int(lot["seed"]) + i * 7) % 16
		var tint: Color = _tint_for(poster, rng)
		var corners := [
			center - right * (w * 0.5) - Vector3(0, ph * 0.5, 0) + n * 0.55,
			center + right * (w * 0.5) - Vector3(0, ph * 0.5, 0) + n * 0.55,
			center + right * (w * 0.5) + Vector3(0, ph * 0.5, 0) + n * 0.55,
			center - right * (w * 0.5) + Vector3(0, ph * 0.5, 0) + n * 0.55,
		]
		b.add_quad(corners[0], corners[1], corners[2], corners[3], n,
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			mode, poster, tint, rng.randf())
		made += 1
	# light-flow edge around the tallest panel / crown
	if rng.randf() < 0.7:
		var tint2: Color = _tint_for(rng.randi() % 16, rng)
		var yy := minf(h - 5.0, rng.randf_range(30.0, 110.0))
		b.add_box(Vector3(face_len + 1.0, 0.35, 0.35), c + n * (half + 0.35) + Vector3(0, yy, 0), yaw, 2, tint2, rng.randf())
	# roof crown light ring (visible from rooftops / oncoming traffic)
	var cy := minf(h - 3.0, rng.randf_range(36.0, 160.0))
	var crown_tint: Color = LOW_SAT[rng.randi() % LOW_SAT.size()]
	for side in 2:
		b.add_box(Vector3(fp.x + 1.4, 0.30, 0.30), c + Vector3(0, cy, (fp.y * 0.5 + 0.25) * (1 if side == 0 else -1)), 0.0, 2, crown_tint, rng.randf())
		b.add_box(Vector3(0.30, 0.30, fp.y + 1.4), c + Vector3((fp.x * 0.5 + 0.25) * (1 if side == 0 else -1), cy, 0), 0.0, 1, crown_tint, rng.randf())
	return made


static func _lower_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		c: Vector3, fp: Vector2, h: float, style: int) -> int:
	var made := 0
	var faces := [Vector3(0, 0, 1), Vector3(1, 0, 0)]
	for face in faces:
		var n: Vector3 = face
		var yaw := atan2(n.x, n.z)
		var half := (fp.y if absf(n.z) > 0.5 else fp.x) * 0.5
		var face_len := fp.x if absf(n.z) > 0.5 else fp.y
		var count := rng.randi_range(1, 3)
		for i in count:
			var w := minf(rng.randf_range(3.0, 9.0), maxf(2.0, face_len - 1.0))
			var ph := rng.randf_range(2.2, 5.5)
			var y := rng.randf_range(4.0, minf(26.0, maxf(5.0, h - 8.0)))
			var along := rng.randf_range(-face_len * 0.32, face_len * 0.32)
			var right := Vector3(n.z, 0, -n.x)
			var center := c + n * (half + 0.55) + right * along + Vector3(0, y, 0)
			b.add_box(Vector3(w + 0.5, ph + 0.5, 0.6), center - n * 0.32, yaw, 5,
				Color(0.30, 0.32, 0.35), rng.randf())
			var mode := 0 if rng.randf() < 0.55 else (1 + rng.randi() % 3)
			var poster := (int(lot["seed"]) + i * 5 + int(face.x) * 3) % 16
			var tint := _tint_for(poster, rng)
			var corners := [
				center - right * (w * 0.5) - Vector3(0, ph * 0.5, 0) + n * 0.25,
				center + right * (w * 0.5) - Vector3(0, ph * 0.5, 0) + n * 0.25,
				center + right * (w * 0.5) + Vector3(0, ph * 0.5, 0) + n * 0.25,
				center - right * (w * 0.5) + Vector3(0, ph * 0.5, 0) + n * 0.25,
			]
			b.add_quad(corners[0], corners[1], corners[2], corners[3], n,
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				mode, poster, tint, rng.randf())
			made += 1
	# Lower-city commercial anchors: 1–2 big media faces near A/B/C and the
	# lower traffic line, so the start area reads as a shopping/CBD district.
	if _near_lower_anchor(c):
		var big_faces := [Vector3(0, 0, -1), Vector3(0, 0, 1)]
		for bi in 2:
			var n: Vector3 = big_faces[bi]
			var yawb := atan2(n.x, n.z)
			var fb_len := fp.x
			if fb_len < 16.0:
				n = Vector3(1 if bi == 0 else -1, 0, 0)
				yawb = atan2(n.x, n.z)
				fb_len = fp.y
			var halfb := (fp.y if absf(n.z) > 0.5 else fp.x) * 0.5
			var bw := clampf(rng.randf_range(15.0, 30.0), 12.0, maxf(12.0, fb_len - 2.0))
			var bh := clampf(rng.randf_range(30.0, 45.0), 24.0, maxf(24.0, h - 18.0))
			var by := clampf(rng.randf_range(28.0, 78.0), bh * 0.5 + 2.0, maxf(bh * 0.5 + 2.0, h - bh * 0.5 - 5.0))
			var rightb := Vector3(n.z, 0, -n.x)
			var cb := c + n * (halfb + 1.1) + rightb * rng.randf_range(-fb_len * 0.18, fb_len * 0.18) + Vector3(0, by, 0)
			b.add_box(Vector3(bw + 1.8, bh + 1.8, 1.3), cb - n * 0.65, yawb, 5, Color(0.30, 0.32, 0.36), rng.randf())
			for sy in [-1.0, 1.0]:
				b.add_box(Vector3(0.7, 0.7, 2.4), cb + Vector3(0, sy * bh * 0.38, 0) - n * 0.1, yawb, 5, Color(0.27, 0.29, 0.33), rng.randf())
			var tintb := _tint_for(rng.randi() % 16, rng)
			var cornersb := [
				cb - rightb * (bw * 0.5) - Vector3(0, bh * 0.5, 0) + n * 0.55,
				cb + rightb * (bw * 0.5) - Vector3(0, bh * 0.5, 0) + n * 0.55,
				cb + rightb * (bw * 0.5) + Vector3(0, bh * 0.5, 0) + n * 0.55,
				cb - rightb * (bw * 0.5) + Vector3(0, bh * 0.5, 0) + n * 0.55,
			]
			var bmode := 0 if bi == 0 else (1 + rng.randi() % 2)
			b.add_quad(cornersb[0], cornersb[1], cornersb[2], cornersb[3], n,
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				bmode, (int(lot["seed"]) + bi * 9) % 16, tintb, rng.randf())
			made += 1
		_spine(b, rng, c, fp, h, 1 if rng.randf() < 0.5 else 2)
	# vertical blade sign at one corner
	if rng.randf() < 0.65:
		var n2 := Vector3(0, 0, 1) if rng.randf() < 0.5 else Vector3(1, 0, 0)
		var yaw2 := atan2(n2.x, n2.z)
		var hh := rng.randf_range(6.0, minf(16.0, h * 0.35))
		var center2 := c + n2 * ((fp.y if absf(n2.z) > 0.5 else fp.x) * 0.5 + 0.5) \
			+ Vector3(0, rng.randf_range(7.0, 24.0), 0)
		var tint3 := _tint_for(rng.randi() % 16, rng)
		b.add_box(Vector3(0.35, hh, 0.35), center2 - n2 * 0.2, yaw2, 5, Color(0.30, 0.32, 0.35), rng.randf())
		var c3 := [
			center2 + Vector3(-0.9, -hh * 0.5, 0) + n2 * 0.22,
			center2 + Vector3(0.9, -hh * 0.5, 0) + n2 * 0.22,
			center2 + Vector3(0.9, hh * 0.5, 0) + n2 * 0.22,
			center2 + Vector3(-0.9, hh * 0.5, 0) + n2 * 0.22,
		]
		b.add_quad(c3[0], c3[1], c3[2], c3[3], n2,
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			1, 0, tint3, rng.randf())
		made += 1
	# rooftop board
	if h > 35.0 and rng.randf() < 0.5:
		var n3 := Vector3(0, 0, 1) if rng.randf() < 0.5 else Vector3(1, 0, 0)
		var yaw3 := atan2(n3.x, n3.z)
		var w3 := minf(rng.randf_range(8.0, 16.0), (fp.x if absf(n3.z) > 0.5 else fp.y) - 1.0)
		var h3 := rng.randf_range(3.0, 6.0)
		var center3 := c + n3 * ((fp.y if absf(n3.z) > 0.5 else fp.x) * 0.5 + 0.4) + Vector3(0, h + 3.0, 0)
		b.add_box(Vector3(w3 + 0.5, h3 + 0.5, 0.6), center3 - n3 * 0.3, yaw3, 5, Color(0.28, 0.30, 0.34), rng.randf())
		var corners3 := [
			center3 + Vector3(-w3 * 0.5, -h3 * 0.5, 0) + n3 * 0.22,
			center3 + Vector3(w3 * 0.5, -h3 * 0.5, 0) + n3 * 0.22,
			center3 + Vector3(w3 * 0.5, h3 * 0.5, 0) + n3 * 0.22,
			center3 + Vector3(-w3 * 0.5, h3 * 0.5, 0) + n3 * 0.22,
		]
		b.add_quad(corners3[0], corners3[1], corners3[2], corners3[3], n3,
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			0, rng.randi() % 16, _tint_for(rng.randi() % 16, rng), rng.randf())
		made += 1
	return made


static func _near_lower_anchor(c: Vector3) -> bool:
	if c.z > 1450.0 and c.z < 2150.0 and absf(c.x) < 520.0:
		return true
	var p := Vector2(c.x, c.z)
	var pts: Array = Lots.CORRIDORS[0]["pts"]
	return _dist_to_polyline(p, pts) < 300.0


static func _spine(b: _Geo, rng: RandomNumberGenerator, c: Vector3, fp: Vector2,
		h: float, mode: int) -> void:
	var sx := 1.0 if rng.randf() < 0.5 else -1.0
	var sz := 1.0 if rng.randf() < 0.5 else -1.0
	var p := c + Vector3(sx * (fp.x * 0.5 + 0.15), 0, sz * (fp.y * 0.5 + 0.15))
	var hh := minf(h - 8.0, rng.randf_range(30.0, 120.0))
	var tint: Color = LOW_SAT[rng.randi() % LOW_SAT.size()]
	b.add_box(Vector3(0.35, hh, 0.35), p + Vector3(0, 8.0 + hh * 0.5, 0), 0.0, mode, tint, rng.randf())


static func _bridge_box(b: _Geo, br: Dictionary) -> void:
	var start: Vector3 = br.get("start", Vector3.ZERO)
	var end: Vector3 = br.get("end", Vector3.ZERO)
	var y: float = br.get("y", 40.0)
	var width: float = br.get("width", 5.0)
	var mid := (start + end) * 0.5
	var dir := end - start
	dir.y = 0
	var length := dir.length()
	if length < 4.0:
		return
	dir = dir / length
	var yaw := atan2(-dir.z, dir.x)
	var n := Vector3(dir.z, 0, -dir.x)
	var tint: Color = LOW_SAT[int(absi(int(mid.x + mid.z))) % LOW_SAT.size()]
	# lightbox under the deck, facing along the street
	var center := mid + Vector3(0, y - 1.8, 0)
	b.add_box(Vector3(length * 0.26, 1.0, 0.35), center, yaw, 5, Color(0.28, 0.30, 0.34), 0.3)
	var corners := [
		center + Vector3(-length * 0.13, -0.40, 0) + n * 0.22,
		center + Vector3(length * 0.13, -0.40, 0) + n * 0.22,
		center + Vector3(length * 0.13, 0.40, 0) + n * 0.22,
		center + Vector3(-length * 0.13, 0.40, 0) + n * 0.22,
	]
	b.add_quad(corners[0], corners[1], corners[2], corners[3], n,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
		2, 0, tint, 0.4)
	b.add_box(Vector3(length, 0.12, 0.12), mid + Vector3(0, y - 1.1, 0), yaw, 2, tint, 0.6)


# ----------------------------------------------------------------- utilities

static func _tint_for(poster: int, rng: RandomNumberGenerator) -> Color:
	var c: Color = Atlas.get_accent(poster)
	c = c.lerp(LOW_SAT[rng.randi() % LOW_SAT.size()], 0.45)
	return Color(c.r * 0.85, c.g * 0.85, c.b * 0.85)


static func _nearest_on_polyline(p: Vector2, pts: Array) -> Vector2:
	var best := p
	var bd := 1e20
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab := b - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 < 1e-8 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * t
		var d := p.distance_to(q)
		if d < bd:
			bd = d
			best = q
	return best


static func _dist_to_polyline(p: Vector2, pts: Array) -> float:
	return p.distance_to(_nearest_on_polyline(p, pts))


# ----------------------------------------------------------------- geometry

class _Geo:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var tris := 0

	func is_empty() -> bool:
		return verts.is_empty()

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2,
			mode: int, poster: int, tint: Color, seed: float) -> void:
		var base := verts.size()
		verts.append(a); verts.append(b); verts.append(c); verts.append(d)
		norms.append(n); norms.append(n); norms.append(n); norms.append(n)
		uvs.append(ua); uvs.append(ub); uvs.append(uc); uvs.append(ud)
		var code := Vector2(float(mode), float(poster))
		uv2s.append(code); uv2s.append(code); uv2s.append(code); uv2s.append(code)
		var col := Color(tint.r, tint.g, tint.b, seed)
		cols.append(col); cols.append(col); cols.append(col); cols.append(col)
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
		idx.append(base); idx.append(base + 3); idx.append(base + 2)
		tris += 2

	func add_box(size: Vector3, pos: Vector3, yaw: float, mode: int, tint: Color, seed: float) -> void:
		var h := size * 0.5
		var bs := Basis(Vector3.UP, yaw)
		var p := [
			pos + bs * Vector3(-h.x, -h.y, -h.z), pos + bs * Vector3(h.x, -h.y, -h.z),
			pos + bs * Vector3(h.x, h.y, -h.z), pos + bs * Vector3(-h.x, h.y, -h.z),
			pos + bs * Vector3(-h.x, -h.y, h.z), pos + bs * Vector3(h.x, -h.y, h.z),
			pos + bs * Vector3(h.x, h.y, h.z), pos + bs * Vector3(-h.x, h.y, h.z),
		]
		var faces := [
			[p[1], p[2], p[6], p[5], bs * Vector3.RIGHT],
			[p[0], p[4], p[7], p[3], bs * Vector3.LEFT],
			[p[3], p[7], p[6], p[2], bs * Vector3.UP],
			[p[0], p[1], p[5], p[4], bs * Vector3.DOWN],
			[p[4], p[5], p[6], p[7], bs * Vector3.BACK],
			[p[0], p[3], p[2], p[1], bs * Vector3.FORWARD],
		]
		for f in faces:
			add_quad(f[0], f[1], f[2], f[3], f[4],
				Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
				mode, 0, tint, seed)

	func build(origin: Vector3) -> ArrayMesh:
		if verts.is_empty():
			return null
		var vv := PackedVector3Array(); vv.resize(verts.size())
		for i in verts.size():
			vv[i] = (verts[i] - origin) * U
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vv
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
		arr[Mesh.ARRAY_COLOR] = cols
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m
