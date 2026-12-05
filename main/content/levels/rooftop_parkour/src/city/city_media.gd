extends RefCounted
## Media curtain walls, curved panoramic screens, wrap-around corner mega-screens,
## rooftop holographic billboards, shop signs and TIME-driven flowing neon strips
## (V5 Upper City + V4 Lower City).
##
## One shared ShaderMaterial + one ArrayMesh per chunk (<= 1 extra draw call).
## For Upper-City towers near the target car's high loop, stadium oval, and
## z = 4700..5450 ascent canyon (including Ascent Canyon Gateway Megastructures),
## lifts the y <= 0.50 * h ceiling up to 85..480 m with tapered-shaft tracking!

const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const Kit = preload("res://rooftop_parkour/src/city/city_kit.gd")
const Atlas = preload("res://rooftop_parkour/src/billboards/poster_atlas.gd")
const CorridorDetail = preload("res://rooftop_parkour/src/city/upper/upper_corridor_detail.gd")
const SHADER := preload("res://rooftop_parkour/src/city/gfx/city_media.gdshader")
const U := 1.0 / 0.547

const SCREEN_PATHS := [
	"res://rooftop_parkour/assets/screens/screen_ad_wide_01.png",     # 16
	"res://rooftop_parkour/assets/screens/screen_ad_wide_02.png",     # 17
	"res://rooftop_parkour/assets/screens/screen_corp_riverfront.png",# 18
	"res://rooftop_parkour/assets/screens/screen_corp_datacenter.png",# 19
	"res://rooftop_parkour/assets/screens/screen_portrait_01.png",    # 20
	"res://rooftop_parkour/assets/screens/screen_portrait_02.png",    # 21
	"res://rooftop_parkour/assets/screens/screen_portrait_03.png",    # 22
	"res://rooftop_parkour/assets/screens/screen_wanted_01.png",      # 23
]

const UPPER_NEON := [
	Color(0.14, 0.86, 1.00),  # Ice Cyan
	Color(1.00, 0.24, 0.66),  # Cyber Magenta
	Color(1.00, 0.76, 0.34),  # Champagne Gold
	Color(0.24, 0.56, 1.00),  # Electric Sapphire
	Color(0.16, 0.94, 0.76),  # Emerald Bio-Cyan
	Color(0.72, 0.36, 1.00),  # Royal Violet
]

const LOWER_NEON := [
	Color(1.00, 0.52, 0.16),  # Molten Furnace Orange
	Color(1.00, 0.20, 0.26),  # Imperial Crimson Alert
	Color(1.00, 0.72, 0.30),  # Industrial Sodium Gold
	Color(0.26, 0.80, 0.92),  # Cold Steel Cyan
]

static var _mat: ShaderMaterial
static var _atlas_bound := false


static func material() -> ShaderMaterial:
	if _mat != null:
		return _mat
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("intensity", 1.32)

	var sa_tex := _build_screen_atlas()
	if sa_tex != null:
		_mat.set_shader_parameter("screen_atlas_tex", sa_tex)
		_mat.set_shader_parameter("screens_ready", 1.0)
	else:
		_mat.set_shader_parameter("screens_ready", 0.0)

	var tex := Atlas.get_atlas_texture()
	if tex != null:
		_mat.set_shader_parameter("poster_tex", tex)
		_mat.set_shader_parameter("atlas_ready", 1.0)
	else:
		_mat.set_shader_parameter("atlas_ready", 0.0)
		if not _atlas_bound:
			_atlas_bound = true
			Atlas.when_ready(func(t: Texture2D) -> void:
				if _mat != null:
					_mat.set_shader_parameter("poster_tex", t)
					_mat.set_shader_parameter("atlas_ready", 1.0))
	return _mat


static var _screen_atlas_cache: Texture2D = null

static func _build_screen_atlas() -> Texture2D:
	if _screen_atlas_cache != null:
		return _screen_atlas_cache
	var cw := 256
	var ch := 256
	var atlas := Image.create(cw * 4, ch * 2, false, Image.FORMAT_RGBA8)
	var any_ok := false
	for i in SCREEN_PATHS.size():
		var img: Image = null
		var res = ResourceLoader.load(SCREEN_PATHS[i])
		if res is Texture2D:
			img = (res as Texture2D).get_image()
		if img == null or img.is_empty():
			img = Image.load_from_file(SCREEN_PATHS[i])
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			img.resize(cw, ch, Image.INTERPOLATE_BILINEAR)
			atlas.blit_rect(img, Rect2i(0, 0, cw, ch), Vector2i((i % 4) * cw, int(i / 4) * ch))
			any_ok = true
	if not any_ok:
		return null
	atlas.generate_mipmaps()
	_screen_atlas_cache = ImageTexture.create_from_image(atlas)
	return _screen_atlas_cache


static func build_chunk(plan: Dictionary, lots: Array, detail: int, _focus_m: Vector3,
		bridges: Array = [], arrays_only := false, extra_context: Dictionary = {}) -> Dictionary:
	var cx := int(plan.get("cx", -1))
	var cz := int(plan.get("cz", -1))
	var is_upper_chunk := cz >= 12 or float((plan.get("origin", Vector3.ZERO) as Vector3).z) >= Lots.RIVER_Z1
	var gw_lots := CorridorDetail.get_chunk_gateway_media_lots(cx, cz)
	if lots.is_empty() and gw_lots.is_empty() and bridges.is_empty():
		return {
			"mesh": null, "giant_mesh": null, "mid_mesh": null, "small_mesh": null,
			"panels": 0, "giant_panels": 0, "upper_lots": 0, "tris": 0,
		}

	if is_upper_chunk and extra_context.has("cdet_parts") and not gw_lots.is_empty():
		Kit.merge_parts_into_profiles(gw_lots, extra_context["cdet_parts"])

	var all_lots: Array = []
	all_lots.append_array(lots)
	all_lots.append_array(gw_lots)

	var origin: Vector3 = plan["origin"]
	var panels := 0
	var giant_panels := 0
	var upper_lots := 0
	var placed_aabbs: Array = []

	if is_upper_chunk:
		for cbb in extra_context.get("cdet_billboards", []):
			if typeof(cbb) != TYPE_DICTIONARY:
				continue
			var cbm: Vector3 = (cbb.get("center", cbb.get("position", Vector3.ZERO)) as Vector3) / U
			var szm: Vector2 = (cbb.get("size", Vector2(18.0, 12.0)) as Vector2) / U
			var ncb: Vector3 = (cbb.get("normal", Vector3.BACK) as Vector3).normalized()
			var rcb := Vector3(ncb.z, 0.0, -ncb.x)
			placed_aabbs.append({"aabb": _panel_aabb(cbm, rcb, szm.x + 1.5, szm.y + 1.5, ncb), "n": ncb})

	var lot_boxes: Array[AABB] = []
	var bridge_boxes: Array[AABB] = []
	if is_upper_chunk:
		lot_boxes.resize(all_lots.size())
		for li in all_lots.size():
			var lt: Dictionary = all_lots[li]
			var prof: Dictionary = lt.get("_profile", {})
			if bool(prof.get("valid", false)):
				lot_boxes[li] = prof["outer_aabb"]
			else:
				var lc: Vector3 = lt["center"]
				var lfp: Vector2 = lt["footprint"]
				var lh: float = float(lt["height"])
				lot_boxes[li] = AABB(lc - Vector3(lfp.x * 0.5, 0.0, lfp.y * 0.5), Vector3(lfp.x, lh, lfp.y))
		for br in bridges:
			if typeof(br) != TYPE_DICTIONARY:
				continue
			var bs: Vector3 = br.get("start", Vector3.ZERO)
			var be: Vector3 = br.get("end", Vector3.ZERO)
			var by: float = float(br.get("y", 40.0))
			var bw: float = float(br.get("width", 5.0))
			var bmin := Vector3(minf(bs.x, be.x) - bw * 0.5 - 1.0, by - 4.5, minf(bs.z, be.z) - bw * 0.5 - 1.0)
			var bmax := Vector3(maxf(bs.x, be.x) + bw * 0.5 + 1.0, by + 6.5, maxf(bs.z, be.z) + bw * 0.5 + 1.0)
			bridge_boxes.append(AABB(bmin, bmax - bmin))

	if not is_upper_chunk and detail == 0:
		var b_far := _Geo.new()
		var rng_far := RandomNumberGenerator.new()
		rng_far.seed = int(plan.get("seed", 1)) ^ 0x51ed270b
		for lot in all_lots:
			var zone0 := String(lot.get("zone", "lower"))
			var h0: float = lot["height"]
			if zone0 == "lower" and h0 > 75.0 and _near_lower_anchor(lot["center"]):
				panels += _lower_far_media(b_far, rng_far, lot, placed_aabbs)
		if b_far.is_empty():
			return {"mesh": null, "giant_mesh": null, "mid_mesh": null, "small_mesh": null, "panels": panels, "giant_panels": 0, "upper_lots": 0, "tris": 0}
		return {"mesh": b_far.build(origin), "giant_mesh": null, "mid_mesh": null, "small_mesh": null, "panels": panels, "giant_panels": 0, "upper_lots": 0, "tris": b_far.tris}

	var b_giant := _Geo.new()
	var b_mid := _Geo.new()
	var b_small := _Geo.new()
	for lot_idx in all_lots.size():
		var lot: Dictionary = all_lots[lot_idx]
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var zone := String(lot.get("zone", "lower"))
		var style := int(lot.get("style", 0))
		var lot_rng := RandomNumberGenerator.new()
		lot_rng.seed = int(lot.get("seed", 1)) ^ 0x51ed270b
		if zone == "upper":
			upper_lots += 1
			var dist_upper := _dist_to_upper_routes(Vector2(c.x, c.z))
			var ures := _upper_media(b_giant, b_mid, b_small, lot_rng, lot, c, fp, h, style, dist_upper,
				placed_aabbs, lot_idx, all_lots, lot_boxes, bridge_boxes)
			panels += int(ures["panels"])
			giant_panels += int(ures["giant"])
		else:
			panels += _lower_media(b_mid, lot_rng, lot, c, fp, h, style, placed_aabbs)
	for br in bridges:
		_bridge_box(b_small if is_upper_chunk else b_mid, br)

	if not is_upper_chunk:
		if b_mid.is_empty():
			return {"mesh": null, "giant_mesh": null, "mid_mesh": null, "small_mesh": null, "panels": panels, "giant_panels": 0, "upper_lots": 0, "tris": 0}
		return {"mesh": b_mid.build(origin), "giant_mesh": null, "mid_mesh": null, "small_mesh": null, "panels": panels, "giant_panels": 0, "upper_lots": 0, "tris": b_mid.tris}

	var total_tris := b_giant.tris + b_mid.tris + b_small.tris
	if arrays_only:
		return {
			"mesh": null,
			"giant_mesh": null,
			"mid_mesh": null,
			"small_mesh": null,
			"giant_arrays": b_giant.build_arrays(origin),
			"mid_arrays": b_mid.build_arrays(origin),
			"small_arrays": b_small.build_arrays(origin),
			"panels": panels,
			"giant_panels": giant_panels,
			"upper_lots": upper_lots,
			"tris": total_tris,
		}
	var giant_mesh: ArrayMesh = null if b_giant.is_empty() else b_giant.build(origin)
	var mid_mesh: ArrayMesh = null if b_mid.is_empty() else b_mid.build(origin)
	var small_mesh: ArrayMesh = null if b_small.is_empty() else b_small.build(origin)
	return {
		"mesh": null,
		"giant_mesh": giant_mesh,
		"mid_mesh": mid_mesh,
		"small_mesh": small_mesh,
		"panels": panels,
		"giant_panels": giant_panels,
		"upper_lots": upper_lots,
		"tris": total_tris,
	}


# ----------------------------------------------------------------- Upper City Near Media

static func _upper_shaft_scale_at_y(style: int, y: float, h: float, is_gateway := false) -> float:
	var t := clampf(y / maxf(h, 1.0), 0.0, 1.0)
	if is_gateway:
		if t < 0.34: return 0.92
		if t < 0.62: return 0.78
		if t < 0.84: return 0.64
		return 0.50
	match style % 8:
		0: return lerpf(0.66, 0.50, t)
		1: return lerpf(0.78, 0.42, t)
		2:
			if t < 0.32: return 0.88
			if t < 0.56: return 0.74
			if t < 0.78: return 0.58
			return 0.45
		3: return 0.72
		4: return lerpf(0.84, 0.50, t)
		5: return 0.84
		6: return 0.66
		_: return lerpf(0.80, 0.62, t)


static func _slice_face_metrics(sl: Dictionary, nf: Vector3) -> Array[float]:
	if nf.z > 0.5:
		return [float(sl["max_z"]), float(sl["min_x"]), float(sl["max_x"])]
	if nf.z < -0.5:
		return [-float(sl["min_z"]), -float(sl["max_x"]), -float(sl["min_x"])]
	if nf.x > 0.5:
		return [float(sl["max_x"]), -float(sl["max_z"]), -float(sl["min_z"])]
	return [-float(sl["min_x"]), float(sl["min_z"]), float(sl["max_z"])]


static func _query_face_envelope(lot: Dictionary, nf: Vector3, y0: float, y1: float, max_step := 2.2) -> Dictionary:
	var prof: Dictionary = lot.get("_profile", {})
	if not bool(prof.get("valid", false)):
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var lh: float = float(lot["height"])
		if y0 < 0.0 or y1 > lh + 0.25:
			return {"ok": false}
		var sl_fb := {
			"min_x": c.x - fp.x * 0.5, "max_x": c.x + fp.x * 0.5,
			"min_z": c.z - fp.y * 0.5, "max_z": c.z + fp.y * 0.5,
		}
		var m_fb := _slice_face_metrics(sl_fb, nf)
		return {"ok": true, "face_out": m_fb[0], "face_min": m_fb[0], "lat_min": m_fb[1], "lat_max": m_fb[2]}

	var h: float = float(prof["height"])
	if y0 < 0.0 or y1 > h + 0.25:
		return {"ok": false}
	var slice_h: float = float(prof["slice_h"])
	var slices: Array = prof["slices"]
	var s0 := clampi(int(floor(maxf(y0, 0.0) / slice_h)), 0, slices.size() - 1)
	var s1 := clampi(int(floor(minf(y1, h - 0.001) / slice_h)), 0, slices.size() - 1)
	var face_out := -1e20
	var face_min := 1e20
	var lat_min := -1e20
	var lat_max := 1e20
	for s in range(s0, s1 + 1):
		var sl: Dictionary = slices[s]
		if not bool(sl["valid"]):
			return {"ok": false}
		var m := _slice_face_metrics(sl, nf)
		face_out = maxf(face_out, m[0])
		face_min = minf(face_min, m[0])
		lat_min = maxf(lat_min, m[1])
		lat_max = minf(lat_max, m[2])
	if face_out - face_min > max_step or lat_max - lat_min < 8.0:
		return {"ok": false}
	return {"ok": true, "face_out": face_out, "face_min": face_min, "lat_min": lat_min, "lat_max": lat_max}


static func _aabb_from_panel(back_out: float, front_out: float, lat_c: float, w: float,
		yc: float, ph: float, nf: Vector3, right: Vector3) -> AABB:
	var c_out := 0.5 * (back_out + front_out)
	var h_out := 0.5 * maxf(front_out - back_out, 0.2)
	var h_lat := w * 0.5
	var center := nf * c_out + right * lat_c + Vector3(0.0, yc, 0.0)
	var half := Vector3(
		absf(nf.x) * h_out + absf(right.x) * h_lat,
		ph * 0.5,
		absf(nf.z) * h_out + absf(right.z) * h_lat
	)
	return AABB(center - half, half * 2.0)


static func _is_panel_corridor_safe(center: Vector3, right: Vector3, w: float, ph: float) -> bool:
	var hh := ph * 0.5
	if not _is_point_corridor_safe(Vector2(center.x, center.z), center.y, hh):
		return false
	if w > 8.0:
		var edge := right * (w * 0.44)
		var p_l := center - edge
		var p_r := center + edge
		if not _is_point_corridor_safe(Vector2(p_l.x, p_l.z), center.y, hh):
			return false
		if not _is_point_corridor_safe(Vector2(p_r.x, p_r.z), center.y, hh):
			return false
	return true


static func _is_clear_of_obstacles(cand_aabb: AABB, own_idx: int, all_lots: Array,
		lot_boxes: Array[AABB], bridge_boxes: Array[AABB]) -> bool:
	var g := cand_aabb.grow(0.45)
	for bb in bridge_boxes:
		if g.intersects(bb):
			return false
	var gx0 := g.position.x
	var gy0 := g.position.y
	var gz0 := g.position.z
	var gx1 := g.end.x
	var gy1 := g.end.y
	var gz1 := g.end.z
	for i in all_lots.size():
		if i == own_idx:
			continue
		if not g.intersects(lot_boxes[i]):
			continue
		var other: Dictionary = all_lots[i]
		var prof: Dictionary = other.get("_profile", {})
		if not bool(prof.get("valid", false)):
			return false
		var oh: float = float(prof["height"])
		if gy1 > oh + 0.5 and bool(prof.get("has_above_h", false)):
			var ah_box: AABB = prof["above_h_aabb"]
			if g.intersects(ah_box):
				return false
		if gy0 < oh:
			var osh: float = float(prof["slice_h"])
			var osls: Array = prof["slices"]
			var s0 := clampi(int(floor(maxf(gy0, 0.0) / osh)), 0, osls.size() - 1)
			var s1 := clampi(int(floor(minf(gy1, oh - 0.001) / osh)), 0, osls.size() - 1)
			for s in range(s0, s1 + 1):
				var sl: Dictionary = osls[s]
				if bool(sl["valid"]) and gx1 > float(sl["min_x"]) and gx0 < float(sl["max_x"]) \
						and gz1 > float(sl["min_z"]) and gz0 < float(sl["max_z"]):
					return false
	return true


static func _try_place_flat_panel(b: _Geo, lot: Dictionary, own_idx: int, all_lots: Array,
		lot_boxes: Array[AABB], bridge_boxes: Array[AABB], placed_aabbs: Array,
		nf: Vector3, yc: float, w_req: float, ph: float, lat_shift_frac: float,
		poster: int, mode: int, tint: Color, frame_col: Color, rng: RandomNumberGenerator,
		with_frame: bool, min_w := 10.0) -> bool:
	var env := _query_face_envelope(lot, nf, yc - ph * 0.5 - 0.65, yc + ph * 0.5 + 0.65, 2.2)
	if not bool(env["ok"]):
		return false
	var style := int(lot.get("style", 0)) % 8
	var span := float(env["lat_max"]) - float(env["lat_min"])
	var max_w := (span * 0.56 if (style in [0, 5]) else span) - 1.2
	var w := minf(w_req, max_w)
	if w < min_w:
		return false
	var right := Vector3(nf.z, 0.0, -nf.x)
	var lat_mid := 0.5 * (float(env["lat_min"]) + float(env["lat_max"]))
	var max_shift := maxf(0.0, 0.5 * (span - w - 1.2))
	var lat_c := lat_mid + clampf(lat_shift_frac * max_shift, -max_shift, max_shift)
	var face_out := float(env["face_out"])
	var scr_c := nf * (face_out + 0.90) + right * lat_c + Vector3(0.0, yc, 0.0)
	if not _is_panel_corridor_safe(scr_c, right, w, ph):
		return false
	var cand_aabb := _aabb_from_panel(face_out + 0.14, face_out + 0.96, lat_c, w + 1.2, yc, ph + 1.2, nf, right)
	if not _is_clear_of_obstacles(cand_aabb, own_idx, all_lots, lot_boxes, bridge_boxes):
		return false
	if not _aabb_list_clear(placed_aabbs, cand_aabb, nf):
		return false
	placed_aabbs.append({"aabb": cand_aabb, "n": nf})
	if with_frame:
		var yaw := atan2(nf.x, nf.z)
		b.add_box(Vector3(w + 1.2, ph + 1.2, 0.70), nf * (face_out + 0.49) + right * lat_c + Vector3(0.0, yc, 0.0),
			yaw, 5, frame_col, rng.randf())
	_emit_screen_quad(b, scr_c, right, w, ph, nf, mode, poster, tint, rng.randf())
	return true


static func _try_place_curved_panel(b: _Geo, b_trim: _Geo, lot: Dictionary, own_idx: int,
		all_lots: Array, lot_boxes: Array[AABB], bridge_boxes: Array[AABB], placed_aabbs: Array,
		nf: Vector3, cy: float, cw_req: float, ch_req: float, poster: int,
		tint: Color, frame_col: Color, rng: RandomNumberGenerator, min_w := 16.0) -> bool:
	var ch := minf(ch_req, float(lot["height"]) * 0.44)
	var env := _query_face_envelope(lot, nf, cy - ch * 0.5 - 0.65, cy + ch * 0.5 + 0.65, 2.2)
	if not bool(env["ok"]):
		return false
	var style := int(lot.get("style", 0)) % 8
	var span := float(env["lat_max"]) - float(env["lat_min"])
	var max_w := (span * 0.56 if (style in [0, 5]) else span) - 1.6
	var cw := minf(cw_req, max_w)
	if cw < min_w:
		return false
	ch = minf(ch, cw * 0.68)
	if ch < 10.0:
		return false
	var bow_d := clampf(cw * 0.11, 1.4, 3.6)
	var right := Vector3(nf.z, 0.0, -nf.x)
	var lat_c := 0.5 * (float(env["lat_min"]) + float(env["lat_max"]))
	var face_out := float(env["face_out"])
	var wall_c := nf * (face_out + 0.55) + right * lat_c + Vector3(0.0, cy, 0.0)
	var apex_c := nf * (face_out + 0.90 + bow_d) + right * lat_c + Vector3(0.0, cy, 0.0)
	if not _is_panel_corridor_safe(apex_c, right, cw, ch):
		return false
	var cand_aabb := _aabb_from_panel(face_out + 0.08, face_out + 0.95 + bow_d, lat_c, cw + 1.6, cy, ch + 1.6, nf, right)
	if not _is_clear_of_obstacles(cand_aabb, own_idx, all_lots, lot_boxes, bridge_boxes):
		return false
	if not _aabb_list_clear(placed_aabbs, cand_aabb, nf):
		return false
	placed_aabbs.append({"aabb": cand_aabb, "n": nf})
	_add_curved_mega_screen(b, b_trim, wall_c, nf, right, cw, ch, bow_d, poster, tint, frame_col, rng.randf())
	return true


static func _try_place_wrap_corner(b: _Geo, lot: Dictionary, own_idx: int,
		all_lots: Array, lot_boxes: Array[AABB], bridge_boxes: Array[AABB], placed_aabbs: Array,
		sx: float, sz: float, wy: float, wing_x_req: float, wing_z_req: float, ph: float,
		poster: int, tint: Color, frame_col: Color, rng: RandomNumberGenerator, min_wing := 10.0) -> Dictionary:
	var nx := Vector3(sx, 0.0, 0.0)
	var nz := Vector3(0.0, 0.0, sz)
	var env_x := _query_face_envelope(lot, nx, wy - ph * 0.5 - 0.65, wy + ph * 0.5 + 0.65, 1.8)
	var env_z := _query_face_envelope(lot, nz, wy - ph * 0.5 - 0.65, wy + ph * 0.5 + 0.65, 1.8)
	if not bool(env_x["ok"]) or not bool(env_z["ok"]):
		return {"ok": false}
	var span_x := float(env_z["lat_max"]) - float(env_z["lat_min"])
	var span_z := float(env_x["lat_max"]) - float(env_x["lat_min"])
	var wing_x := minf(wing_x_req, span_x * 0.54)
	var wing_z := minf(wing_z_req, span_z * 0.54)
	if wing_x < min_wing or wing_z < min_wing:
		return {"ok": false}
	var fo_x := float(env_x["face_out"])
	var fo_z := float(env_z["face_out"])
	# Verify corner edge on each face actually meets the neighboring perpendicular edge (no chamfer/recess).
	var corner_x := sx * (fo_x + 0.72)
	var corner_z := sz * (fo_z + 0.72)
	var corner := Vector3(corner_x, wy, corner_z)
	var end_x_pt := corner - Vector3(sx * wing_x, 0.0, 0.0)
	var end_z_pt := corner - Vector3(0.0, 0.0, sz * wing_z)
	if not _is_point_corridor_safe(Vector2(corner.x, corner.z), wy, ph * 0.5):
		return {"ok": false}
	if not _is_point_corridor_safe(Vector2(end_x_pt.x, end_x_pt.z), wy, ph * 0.5):
		return {"ok": false}
	if not _is_point_corridor_safe(Vector2(end_z_pt.x, end_z_pt.z), wy, ph * 0.5):
		return {"ok": false}

	var x_wing_lo := minf(corner_x, end_x_pt.x) - 0.35
	var x_wing_hi := maxf(corner_x, end_x_pt.x) + 0.35
	var z_band_lo := sz * (fo_z + 0.08) if sz > 0.0 else sz * (fo_z + 0.85)
	var z_band_hi := sz * (fo_z + 0.85) if sz > 0.0 else sz * (fo_z + 0.08)
	var aabb_z := AABB(Vector3(x_wing_lo, wy - ph * 0.5 - 0.6, z_band_lo),
		Vector3(x_wing_hi - x_wing_lo, ph + 1.2, z_band_hi - z_band_lo))

	var z_wing_lo := minf(corner_z, end_z_pt.z) - 0.35
	var z_wing_hi := maxf(corner_z, end_z_pt.z) + 0.35
	var x_band_lo := sx * (fo_x + 0.08) if sx > 0.0 else sx * (fo_x + 0.85)
	var x_band_hi := sx * (fo_x + 0.85) if sx > 0.0 else sx * (fo_x + 0.08)
	var aabb_x := AABB(Vector3(x_band_lo, wy - ph * 0.5 - 0.6, z_wing_lo),
		Vector3(x_band_hi - x_band_lo, ph + 1.2, z_wing_hi - z_wing_lo))

	if not _is_clear_of_obstacles(aabb_z, own_idx, all_lots, lot_boxes, bridge_boxes):
		return {"ok": false}
	if not _is_clear_of_obstacles(aabb_x, own_idx, all_lots, lot_boxes, bridge_boxes):
		return {"ok": false}
	if not (_aabb_list_clear(placed_aabbs, aabb_z, nz) and _aabb_list_clear(placed_aabbs, aabb_x, nx)):
		return {"ok": false}
	placed_aabbs.append({"aabb": aabb_z, "n": nz})
	placed_aabbs.append({"aabb": aabb_x, "n": nx})
	_add_wrap_corner_screen_at(b, corner, sx, sz, wing_x, wing_z, ph, poster, tint, frame_col, rng.randf())
	return {"ok": true, "giant": ph >= 20.0 and (wing_x >= 14.0 or wing_z >= 14.0)}


static func _upper_media(b_giant: _Geo, b_mid: _Geo, b_small: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		c: Vector3, fp: Vector2, h: float, style: int, dist_route: float,
		placed_aabbs: Array, own_idx := -1, all_lots: Array = [],
		lot_boxes: Array[AABB] = [], bridge_boxes: Array[AABB] = []) -> Dictionary:
	var made := 0
	var giant_made := 0
	var seed_i := int(lot["seed"])
	var is_gateway := bool(lot.get("is_gateway", false))
	var lot_xz := Vector2(c.x, c.z)
	var dist_traj := CorridorDetail.dist_to_target_trajectory(lot_xz)
	var near_target := is_gateway or dist_traj < 280.0
	if near_target:
		dist_route = minf(dist_route, dist_traj)

	var pri_tint: Color = UPPER_NEON[seed_i % UPPER_NEON.size()]
	var sec_tint: Color = UPPER_NEON[(seed_i + 2) % UPPER_NEON.size()]
	var frame_col := Color(0.52, 0.50, 0.48)

	# Determine primary corridor/trajectory-facing or river-facing normal
	var near_pt := CorridorDetail.nearest_trajectory_point_xz(lot_xz) if near_target \
		else _nearest_on_upper_routes(lot_xz)
	var dx := near_pt.x - c.x
	var dz := near_pt.y - c.z
	if c.z < 3300.0 and not is_gateway:
		dz = -maxf(absf(dz), 120.0)
	var n_pri: Vector3
	var n_sec: Vector3
	if absf(dx) >= absf(dz):
		n_pri = Vector3(signf(dx) if absf(dx) > 0.1 else 1.0, 0.0, 0.0)
		var sz_s := -1.0 if c.z < 4200.0 else (signf(dz) if absf(dz) > 0.1 else -1.0)
		n_sec = Vector3(0.0, 0.0, sz_s)
	else:
		n_pri = Vector3(0.0, 0.0, signf(dz) if absf(dz) > 0.1 else -1.0)
		var sx_s := signf(dx) if absf(dx) > 0.1 else (1.0 if c.x < 0.0 else -1.0)
		n_sec = Vector3(sx_s, 0.0, 0.0)

	var tier_rich := near_target or dist_route < 240.0
	var tier_mid := near_target or dist_route < 460.0
	var max_fp := maxf(fp.x, fp.y)
	var is_giant_hero := is_gateway or (h >= 68.0 and max_fp >= 13.0 and (posmod(seed_i, 3) == 0 or posmod(seed_i, 5) == 0))
	var placed_wrap := false
	var placed_curved := false
	var axis_corner_ok := is_gateway or (style in [2, 4, 7])

	# 0. Guaranteed Giant Billboard Hero Slot (>= 1 per 5 buildings across Upper City!)
	if is_giant_hero:
		var giant_roll := rng.randf()
		if axis_corner_ok and fp.x >= 20.0 and fp.y >= 20.0 and h >= 95.0 and giant_roll < 0.28:
			var sx_pref := n_sec.x if absf(n_sec.x) > 0.5 else n_pri.x
			var sz_pref := n_pri.z if absf(n_pri.z) > 0.5 else n_sec.z
			if absf(sx_pref) < 0.5: sx_pref = 1.0 if c.x < 0.0 else -1.0
			if absf(sz_pref) < 0.5: sz_pref = -1.0
			var wrap_h := clampf(h * rng.randf_range(0.22, 0.34), 22.0, minf(44.0, h * 0.40))
			var wy_lo := (82.0 if (near_target and h > 155.0) else 18.0) + wrap_h * 0.5
			var wy_hi := maxf(wy_lo + 4.0, h * 0.72 - wrap_h * 0.5)
			var wrap_y_pref := clampf(
				(CorridorDetail.target_altitude_at_z(c.z) + rng.randf_range(-20.0, 30.0)) if near_target
				else (h * 0.46), wy_lo, wy_hi)
			for cc_dir: Vector2 in [Vector2(sx_pref, sz_pref), Vector2(-sx_pref, sz_pref), Vector2(sx_pref, -sz_pref), Vector2(-sx_pref, -sz_pref)]:
				if placed_wrap:
					break
				for wy: float in [wrap_y_pref, lerpf(wy_lo, wy_hi, 0.5), wy_lo, wy_hi]:
					var wrap_poster := 16 + (seed_i % 4)
					var wr := _try_place_wrap_corner(b_giant, lot, own_idx, all_lots, lot_boxes, bridge_boxes,
						placed_aabbs, cc_dir.x, cc_dir.y, wy,
						clampf(fp.x * 0.50, 12.0, 26.0), clampf(fp.y * 0.50, 12.0, 26.0), wrap_h,
						wrap_poster, pri_tint, frame_col, rng, 11.0)
					if bool(wr["ok"]):
						made += 2
						giant_made += 1
						placed_wrap = true
						break
		elif h >= 115.0 and max_fp >= 22.0 and giant_roll < 0.62:
			var curve_cands: Array[float] = [
				clampf(CorridorDetail.target_altitude_at_z(c.z) if near_target else h * 0.50, 28.0, minf(472.0, h * 0.78)),
				clampf(h * 0.38, 28.0, h * 0.72),
				clampf(h * 0.64, 28.0, h * 0.80),
			]
			for nf_c: Vector3 in [n_pri, n_sec, -n_pri, -n_sec]:
				if placed_curved:
					break
				var fw_raw := fp.x if absf(nf_c.z) > 0.5 else fp.y
				if fw_raw < 20.0:
					continue
				for cy_cand: float in curve_cands:
					var cw := clampf(fw_raw * 0.82, 22.0, 50.0)
					var ch := clampf(cw * 0.62, 16.0, minf(34.0, h * 0.44))
					var c_poster := 16 + posmod(seed_i + int(cy_cand), 4)
					if _try_place_curved_panel(b_giant, b_small, lot, own_idx, all_lots, lot_boxes, bridge_boxes,
							placed_aabbs, nf_c, cy_cand, cw, ch, c_poster, sec_tint, frame_col, rng, 18.0):
						made += 1
						giant_made += 1
						placed_curved = true
						break
		if giant_made == 0:
			var g_faces: Array[Vector3] = [n_pri, n_sec, -n_pri, -n_sec]
			if (fp.y if absf(n_sec.z) > 0.5 else fp.x) < (fp.x if absf(n_pri.z) > 0.5 else fp.y) and maxf(fp.x, fp.y) >= 14.0:
				var wide_n := Vector3(0.0, 0.0, n_pri.z if absf(n_pri.z) > 0.5 else -1.0) if fp.x >= fp.y else Vector3(n_pri.x if absf(n_pri.x) > 0.5 else 1.0, 0.0, 0.0)
				g_faces = [n_pri, wide_n, n_sec, -n_pri, -n_sec]
			var placed_flat_giant := false
			for nf_g: Vector3 in g_faces:
				if placed_flat_giant:
					break
				var face_w_g := fp.x if absf(nf_g.z) > 0.5 else fp.y
				if face_w_g < 12.0:
					continue
				var y_g_lo := 16.0
				var y_g_hi := minf(480.0, h * 0.84)
				var g_yc_cands: Array[float] = [
					clampf(CorridorDetail.target_altitude_at_z(c.z) if near_target else h * 0.50, y_g_lo + 15.0, maxf(y_g_lo + 16.0, y_g_hi - 15.0)),
					clampf(h * 0.36, y_g_lo + 15.0, maxf(y_g_lo + 16.0, y_g_hi - 15.0)),
					clampf(h * 0.64, y_g_lo + 15.0, maxf(y_g_lo + 16.0, y_g_hi - 15.0)),
					clampf(h * 0.24, y_g_lo + 13.0, maxf(y_g_lo + 14.0, y_g_hi - 13.0)),
					clampf(h * 0.72, y_g_lo + 13.0, maxf(y_g_lo + 14.0, y_g_hi - 13.0)),
				]
				var wide_g := face_w_g >= 28.0 and rng.randf() < 0.35
				var wg_req := clampf(face_w_g * 0.78, 22.0, 50.0) if wide_g else clampf(face_w_g * 0.76, 12.2, 30.0)
				var phg_req := clampf(wg_req * rng.randf_range(0.54, 0.72), 16.0, minf(38.0, h * 0.44)) if wide_g \
					else clampf(h * rng.randf_range(0.28, 0.42), 26.0, minf(72.0, h * 0.56))
				var poster_g := _pick_poster(wg_req / maxf(phg_req, 1.0), seed_i + 13, rng)
				var mode_g := 0 if rng.randf() < 0.86 else 4
				for yc_g: float in g_yc_cands:
					var yc_c := clampf(yc_g, 14.0 + phg_req * 0.5, maxf(14.0 + phg_req * 0.5, h - phg_req * 0.5 - 4.0))
					if _try_place_flat_panel(b_giant, lot, own_idx, all_lots, lot_boxes, bridge_boxes, placed_aabbs,
							nf_g, yc_c, wg_req, phg_req, 0.0, poster_g, mode_g, pri_tint, frame_col, rng, true, 11.5):
						made += 1
						giant_made += 1
						placed_flat_giant = true
						break

	# 1. Giant & Secondary Multi-Storey LED / Holographic Ad Curtains
	var ad_faces := [n_pri, n_sec]
	if tier_rich and h > 165.0:
		ad_faces.append(-n_pri)
	for fi in ad_faces.size():
		if not tier_mid and fi > 0:
			break
		var nf: Vector3 = ad_faces[fi]
		var face_w := fp.x if absf(nf.z) > 0.5 else fp.y
		if face_w < 14.0 or h < 65.0:
			continue
		var count_on_face := 1 if (giant_made > 0 and not is_gateway) else ((3 if (is_gateway and fi == 0) else 2) if (tier_rich and fi == 0 and h > 145.0) else 1)
		for m_i in count_on_face:
			var high_slot := near_target and (m_i >= 1 or is_gateway) and h > 130.0
			var is_tall_banner := (m_i == 1 and not high_slot) or (rng.randf() < 0.42 and h > 120.0)
			var y_lo := 16.0
			var y_hi := maxf(36.0, h * 0.56)
			if near_target and h > 115.0:
				y_hi = minf(480.0, h * 0.85)
				if high_slot:
					var traj_y := CorridorDetail.target_altitude_at_z(c.z)
					y_lo = clampf(maxf(85.0, traj_y - 65.0), 85.0, maxf(86.0, y_hi - 24.0))

			var y_pref := lerpf(y_lo + 12.0, maxf(y_lo + 16.0, y_hi - 12.0),
				clampf(0.20 + 0.32 * float(m_i) + rng.randf_range(-0.12, 0.18), 0.08, 0.92))
			var w: float
			var ph: float
			if is_tall_banner:
				w = clampf(face_w * rng.randf_range(0.50, 0.72), 10.5, 28.0)
				ph = clampf(h * rng.randf_range(0.20, 0.34), 24.0, minf(62.0, h * 0.44))
			else:
				w = clampf(face_w * rng.randf_range(0.60, 0.78), 11.5, 48.0)
				ph = clampf(w * rng.randf_range(0.56, 0.90), 14.0, minf(38.0, h * 0.36))

			var shift_pref := rng.randf_range(-0.6, 0.6)
			var yc_lo := maxf(16.0 + ph * 0.5, y_lo + ph * 0.4)
			var yc_hi := maxf(yc_lo + 2.0, minf(h - ph * 0.5 - 3.0, y_hi - ph * 0.4))
			var y_cands: Array[float] = [clampf(y_pref, yc_lo, yc_hi), lerpf(yc_lo, yc_hi, 0.5), yc_hi, yc_lo]
			var shift_cands: Array[float] = [shift_pref, -0.75, 0.75]
			var is_giant_panel := maxf(w, ph) >= 22.0 and minf(w, ph) >= 12.0
			var target_b := b_giant if is_giant_panel else (b_mid if minf(w, ph) >= 6.0 else b_small)
			var aspect := w / maxf(ph, 1.0)
			var mode := 0
			var roll_m := rng.randf()
			if roll_m > 0.84:
				mode = 4
			elif roll_m > 0.72 and aspect > 1.35:
				mode = 3
			var poster := _pick_poster(aspect, seed_i + fi * 11 + m_i * 7, rng)
			var tint := pri_tint if (m_i % 2 == 0) else sec_tint
			var placed_m := false
			for yc: float in y_cands:
				if placed_m:
					break
				for sf: float in shift_cands:
					if _try_place_flat_panel(target_b, lot, own_idx, all_lots, lot_boxes, bridge_boxes, placed_aabbs,
							nf, yc, w, ph, sf, poster, mode, tint, frame_col, rng, tier_rich or is_giant_panel, 10.0):
						made += 1
						if is_giant_panel:
							giant_made += 1
						placed_m = true
						break

	# 2. Trajectory-Facing Giant Panoramic Curved Mega-Screen (`巨型曲面屏`, y = 85..480 m!)
	if near_target and h >= 120.0 and not placed_curved:
		var traj_eye_y := CorridorDetail.target_altitude_at_z(c.z)
		var curve_ys: Array[float] = [clampf(traj_eye_y + rng.randf_range(-14.0, 26.0), 88.0, minf(472.0, h * 0.83))]
		if is_gateway and h >= 340.0:
			curve_ys.append(clampf(h * 0.44, 145.0, 260.0))
		var fw_pri := fp.x if absf(n_pri.z) > 0.5 else fp.y
		if fw_pri >= 16.0:
			for cy_cand in curve_ys:
				var cw := clampf(fw_pri * 0.82, 16.0, 48.0)
				var ch := clampf(cw * 0.58, 12.0, 28.0)
				var c_poster := 16 + posmod(seed_i + int(cy_cand), 4)
				var is_giant_c := cw >= 22.0 and ch >= 12.0
				if _try_place_curved_panel(b_giant if is_giant_c else b_mid, b_small, lot, own_idx,
						all_lots, lot_boxes, bridge_boxes, placed_aabbs, n_pri, cy_cand, cw, ch,
						c_poster, sec_tint, frame_col, rng, 14.0):
					made += 1
					if is_giant_c:
						giant_made += 1

	# 3. L-Shaped 90-Degree Wrap-Around Corner Mega-Screen (strictly on axis-aligned corner styles!)
	var allow_wrap := not placed_wrap and axis_corner_ok and tier_mid and h > 95.0 and fp.x > 22.0 and fp.y > 22.0 \
		and rng.randf() < (0.72 if near_target else (0.58 if tier_rich else 0.34))
	if allow_wrap:
		var sx_pref := n_sec.x if absf(n_sec.x) > 0.5 else n_pri.x
		var sz_pref := n_pri.z if absf(n_pri.z) > 0.5 else n_sec.z
		if absf(sx_pref) < 0.5: sx_pref = 1.0 if c.x < 0.0 else -1.0
		if absf(sz_pref) < 0.5: sz_pref = -1.0
		var wrap_h := clampf(rng.randf_range(16.0, 28.0), 14.0, h * 0.24)
		var wy_lo := (85.0 if (near_target and h > 155.0) else 18.0) + wrap_h * 0.5
		var wy_hi := maxf(wy_lo + 4.0, (minf(455.0, h * 0.80) if near_target else h * 0.46))
		var wrap_y_pref := clampf(
			(CorridorDetail.target_altitude_at_z(c.z) + rng.randf_range(-25.0, 35.0)) if near_target
			else (h * rng.randf_range(0.18, 0.38)), wy_lo, wy_hi)
		var corner_cands := [
			Vector2(sx_pref, sz_pref),
			Vector2(-sx_pref, sz_pref),
			Vector2(sx_pref, -sz_pref),
			Vector2(-sx_pref, -sz_pref),
		]
		var wy_cands: Array[float] = [wrap_y_pref, lerpf(wy_lo, wy_hi, 0.5), wy_lo, wy_hi]
		var wrap_placed := false
		for cc_dir: Vector2 in corner_cands:
			if wrap_placed:
				break
			for wy: float in wy_cands:
				var wrap_poster := 16 + (seed_i % 4)
				var is_giant_w := wrap_h >= 20.0
				var wr2 := _try_place_wrap_corner(b_giant if is_giant_w else b_mid, lot, own_idx,
					all_lots, lot_boxes, bridge_boxes, placed_aabbs, cc_dir.x, cc_dir.y, wy,
					clampf(fp.x * 0.44, 10.0, 24.0), clampf(fp.y * 0.44, 10.0, 24.0), wrap_h,
					wrap_poster, pri_tint, frame_col, rng, 10.0)
				if bool(wr2["ok"]):
					made += 2
					if bool(wr2.get("giant", false)):
						giant_made += 1
					wrap_placed = true
					break

	# 4. Podium & High-Altitude Flowing Neon Spines & Setback Wave Ribbons
	var pod_h := minf(44.0, h * 0.34)
	if not (style in [1, 2, 6, 7]) or is_gateway:
		var env_pod := _query_face_envelope(lot, n_pri, 6.0, 6.0 + pod_h, 1.5)
		if bool(env_pod["ok"]):
			var r_pod := Vector3(n_pri.z, 0.0, -n_pri.x)
			var lmid_pod := 0.5 * (float(env_pod["lat_min"]) + float(env_pod["lat_max"]))
			var lhw_pod := 0.5 * (float(env_pod["lat_max"]) - float(env_pod["lat_min"]))
			var fo_pod := float(env_pod["face_out"])
			var spine_cnt := 2 if tier_rich else 1
			for si in spine_cnt:
				var cs := -1.0 if (si % 2 == 0) else 1.0
				var sp := n_pri * (fo_pod + 0.30) + r_pod * (lmid_pod + cs * maxf(lhw_pod - 0.8, 1.0)) + Vector3(0.0, 6.0 + pod_h * 0.5, 0.0)
				var sp_box := AABB(sp - Vector3(0.35, pod_h * 0.5, 0.35), Vector3(0.7, pod_h, 0.7))
				if _is_point_corridor_safe(Vector2(sp.x, sp.z), sp.y, pod_h * 0.5) \
						and _is_clear_of_obstacles(sp_box, own_idx, all_lots, lot_boxes, bridge_boxes) \
						and _aabb_list_clear(placed_aabbs, sp_box, n_pri):
					var scol: Color = UPPER_NEON[(seed_i + si) % UPPER_NEON.size()]
					b_small.add_vstrip(Vector3(0.45, pod_h, 0.45), sp, 1, scol, rng.randf())
					made += 1
		var belt_y := 12.5
		var prof_b: Dictionary = lot.get("_profile", {})
		if bool(prof_b.get("valid", false)):
			var b_sl := _slice_at_y(prof_b, belt_y)
			if not b_sl.is_empty():
				var bw_box := AABB(Vector3(float(b_sl["min_x"]) - 0.35, belt_y - 0.4, float(b_sl["min_z"]) - 0.35),
					Vector3(float(b_sl["max_x"]) - float(b_sl["min_x"]) + 0.7, 0.8, float(b_sl["max_z"]) - float(b_sl["min_z"]) + 0.7))
				if _is_clear_of_obstacles(bw_box, own_idx, all_lots, lot_boxes, bridge_boxes):
					_add_perimeter_wave_belt_bounds(b_small, b_sl, belt_y, 0.48, 2, pri_tint, rng.randf())
					made += 1

	# High-altitude vertical neon comet light-spines (85..475 m) & setback waist wave belts on trajectory towers!
	if near_target and h >= 135.0:
		var sp_y0 := 85.0
		var sp_y1 := minf(475.0, h * 0.84)
		if sp_y1 - sp_y0 > 28.0:
			var sp_mid_y := (sp_y0 + sp_y1) * 0.5
			var env_sp := _query_face_envelope(lot, n_pri, sp_y0, sp_y1, 1.8)
			if bool(env_sp["ok"]):
				var right_sp := Vector3(n_pri.z, 0.0, -n_pri.x)
				var span_sp := float(env_sp["lat_max"]) - float(env_sp["lat_min"])
				var lmid_sp := 0.5 * (float(env_sp["lat_min"]) + float(env_sp["lat_max"]))
				var fo_sp := float(env_sp["face_out"])
				for s_flank: float in [-1.0, 1.0]:
					var sp_pos := n_pri * (fo_sp + 0.32) + right_sp * (lmid_sp + s_flank * span_sp * 0.36) + Vector3(0.0, sp_mid_y, 0.0)
					var sp_box2 := AABB(sp_pos - Vector3(0.4, (sp_y1 - sp_y0) * 0.5, 0.4), Vector3(0.8, sp_y1 - sp_y0, 0.8))
					if _is_point_corridor_safe(Vector2(sp_pos.x, sp_pos.z), sp_mid_y, (sp_y1 - sp_y0) * 0.5) \
							and _is_clear_of_obstacles(sp_box2, own_idx, all_lots, lot_boxes, bridge_boxes) \
							and _aabb_list_clear(placed_aabbs, sp_box2, n_pri):
						var sp_col: Color = UPPER_NEON[(seed_i + (1 if s_flank > 0.0 else 3)) % UPPER_NEON.size()]
						b_small.add_vstrip(Vector3(0.58, sp_y1 - sp_y0, 0.58), sp_pos, 1, sp_col, rng.randf())
						made += 1
			var waist_y := clampf(CorridorDetail.target_altitude_at_z(c.z) + 12.0, 96.0, sp_y1)
			var prof_w: Dictionary = lot.get("_profile", {})
			if bool(prof_w.get("valid", false)) and _is_point_corridor_safe(lot_xz, waist_y, 2.0):
				var w_sl := _slice_at_y(prof_w, waist_y)
				if not w_sl.is_empty():
					var wb_box := AABB(Vector3(float(w_sl["min_x"]) - 0.35, waist_y - 0.5, float(w_sl["min_z"]) - 0.35),
						Vector3(float(w_sl["max_x"]) - float(w_sl["min_x"]) + 0.7, 1.0, float(w_sl["max_z"]) - float(w_sl["min_z"]) + 0.7))
					if _is_clear_of_obstacles(wb_box, own_idx, all_lots, lot_boxes, bridge_boxes):
						_add_perimeter_wave_belt_bounds(b_small, w_sl, waist_y, 0.62, 2, sec_tint, rng.randf())
						made += 1
	elif h > 130.0 and rng.randf() < 0.72:
		var rail_h := h * 0.44
		var env_mid := _query_face_envelope(lot, n_pri, 10.0, 10.0 + rail_h, 1.8)
		if bool(env_mid["ok"]):
			var r_mid := Vector3(n_pri.z, 0.0, -n_pri.x)
			var lc_mid := 0.5 * (float(env_mid["lat_min"]) + float(env_mid["lat_max"]))
			var mid_sp := n_pri * (float(env_mid["face_out"]) + 0.28) + r_mid * lc_mid + Vector3(0.0, 10.0 + rail_h * 0.5, 0.0)
			var mb_box := AABB(mid_sp - Vector3(0.35, rail_h * 0.5, 0.35), Vector3(0.7, rail_h, 0.7))
			if _is_point_corridor_safe(Vector2(mid_sp.x, mid_sp.z), mid_sp.y, rail_h * 0.5) \
					and _is_clear_of_obstacles(mb_box, own_idx, all_lots, lot_boxes, bridge_boxes) \
					and _aabb_list_clear(placed_aabbs, mb_box, n_pri):
				b_small.add_vstrip(Vector3(0.55, rail_h, 0.55), mid_sp, 1, sec_tint, rng.randf())
				made += 1

	# 5. Rooftop Holographic Billboard Crest (`楼顶全息广告牌`) — only on roofs with valid flat top deck & spire clearance!
	if near_target and not is_gateway and not (style in [3, 4, 5]) and h >= 92.0 and h <= 485.0 and rng.randf() < 0.68:
		var env_roof := _query_face_envelope(lot, n_pri, h - maxf(h / 16.0, 6.0), h - 0.5, 3.0)
		var env_perp := _query_face_envelope(lot, Vector3(n_pri.z, 0.0, -n_pri.x), h - maxf(h / 16.0, 6.0), h - 0.5, 3.0)
		if bool(env_roof["ok"]) and bool(env_perp["ok"]):
			var top_w := float(env_roof["lat_max"]) - float(env_roof["lat_min"])
			var top_d := float(env_perp["lat_max"]) - float(env_perp["lat_min"])
			if top_w >= 14.0 and top_d >= 12.0:
				var rw := clampf(top_w * 0.72, 11.0, 28.0)
				var rh := clampf(rw * 0.52, 7.5, 14.5)
				var right_r := Vector3(n_pri.z, 0.0, -n_pri.x)
				var prof_r: Dictionary = lot.get("_profile", {})
				var sl_top: Array = prof_r.get("slices", [])
				var rc := c + Vector3(0.0, h, 0.0)
				if sl_top.size() > 0 and bool((sl_top[sl_top.size() - 1] as Dictionary).get("valid", false)):
					var tsl: Dictionary = sl_top[sl_top.size() - 1]
					rc = Vector3(0.5 * (float(tsl["min_x"]) + float(tsl["max_x"])), h, 0.5 * (float(tsl["min_z"]) + float(tsl["max_z"])))
				var half_r_vec := Vector3(
					absf(right_r.x) * (rw * 0.5 + 0.6) + absf(n_pri.x) * 0.7,
					(2.8 + rh + 1.0) * 0.5,
					absf(right_r.z) * (rw * 0.5 + 0.6) + absf(n_pri.z) * 0.7
				)
				var test_offsets: Array[float] = [0.0, maxf(0.0, top_d * 0.5 - 2.2), -maxf(0.0, top_d * 0.5 - 2.2)]
				var has_above := bool(prof_r.get("has_above_h", false))
				var above_box: AABB = prof_r.get("above_h_aabb", AABB())
				var roof_front := float(env_roof["face_min"])
				for off_f: float in test_offsets:
					var r_cand := rc + n_pri * off_f
					# Keep pylon center inside [roof_front - top_d + 1.2, roof_front - 1.2]
					var out_dot := r_cand.x * n_pri.x + r_cand.z * n_pri.z
					if out_dot > roof_front - 1.2 or out_dot < roof_front - top_d + 1.2:
						continue
					var r_aabb := AABB(r_cand + Vector3(0.0, half_r_vec.y + 0.2, 0.0) - Vector3(half_r_vec.x, half_r_vec.y, half_r_vec.z), half_r_vec * 2.0)
					if has_above and above_box.grow(1.1).intersects(r_aabb):
						continue
					if not _is_clear_of_obstacles(r_aabb, own_idx, all_lots, lot_boxes, bridge_boxes):
						continue
					if CorridorDetail.is_box_clear_of_all_corridors(r_cand.x, r_cand.z, rw * 0.5 + 1.0, rw * 0.5 + 1.0, h, h + 3.2 + rh + 1.5, 8.0):
						var r_poster := 16 + posmod(seed_i + 3, 4)
						var is_giant_r := rw >= 22.0 and rh >= 12.0
						_add_rooftop_holo_billboard(b_giant if is_giant_r else b_mid, b_small, r_cand, n_pri, rw, rh, r_poster, pri_tint, sec_tint, frame_col, rng.randf())
						made += 2
						if is_giant_r:
							giant_made += 1
						break

	return {"panels": made, "giant": giant_made}


# ----------------------------------------------------------------- Lower City Media

static func _lower_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		c: Vector3, fp: Vector2, h: float, _style: int, placed_aabbs: Array) -> int:
	var made := 0
	var seed_i := int(lot["seed"])
	var faces := [Vector3(0, 0, 1), Vector3(1, 0, 0)]
	for face in faces:
		var n: Vector3 = face
		var yaw := atan2(n.x, n.z)
		var half := (fp.y if absf(n.z) > 0.5 else fp.x) * 0.5
		var face_len := fp.x if absf(n.z) > 0.5 else fp.y
		var count := rng.randi_range(1, 2)
		for i in count:
			var w := minf(rng.randf_range(3.5, 9.5), maxf(2.0, face_len - 1.0))
			var ph := rng.randf_range(2.4, 5.6)
			var y := rng.randf_range(4.5, minf(26.0, maxf(6.0, h - 8.0)))
			var along := rng.randf_range(-face_len * 0.30, face_len * 0.30)
			var right := Vector3(n.z, 0, -n.x)
			var center := c + n * (half + 0.52) + right * along + Vector3(0, y, 0)
			var cand_aabb := _panel_aabb(center + n * 0.08, right, w + 0.5, ph + 0.5, n)
			if not _aabb_list_clear(placed_aabbs, cand_aabb, n):
				continue
			placed_aabbs.append({"aabb": cand_aabb, "n": n})
			b.add_box(Vector3(w + 0.5, ph + 0.5, 0.55), center - n * 0.30, yaw, 5,
				Color(0.24, 0.25, 0.28), rng.randf())
			var mode := 0 if rng.randf() < 0.68 else 3
			var poster := (seed_i + i * 5 + int(face.x) * 3) % 16
			var tint: Color = LOWER_NEON[(seed_i + i) % LOWER_NEON.size()]
			_emit_screen_quad(b, center + n * 0.08, right, w, ph, n, mode, poster, tint, rng.randf())
			made += 1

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
			var bw := clampf(rng.randf_range(14.0, 26.0), 12.0, maxf(12.0, fb_len - 2.0))
			var bh := clampf(rng.randf_range(22.0, 38.0), 18.0, maxf(18.0, h - 18.0))
			var by := clampf(rng.randf_range(26.0, 68.0), bh * 0.5 + 4.0, maxf(bh * 0.5 + 4.0, h - bh * 0.5 - 5.0))
			var rightb := Vector3(n.z, 0, -n.x)
			var cb := c + n * (halfb + 0.85) + rightb * rng.randf_range(-fb_len * 0.16, fb_len * 0.16) + Vector3(0, by, 0)
			if not _is_point_corridor_safe(Vector2(cb.x, cb.z), by, bh * 0.5):
				continue
			var cand_b := _panel_aabb(cb + n * 0.12, rightb, bw + 1.4, bh + 1.4, n)
			if not _aabb_list_clear(placed_aabbs, cand_b, n):
				continue
			placed_aabbs.append({"aabb": cand_b, "n": n})
			b.add_box(Vector3(bw + 1.4, bh + 1.4, 0.9), cb - n * 0.45, yawb, 5, Color(0.22, 0.23, 0.26), rng.randf())
			var tintb: Color = LOWER_NEON[(seed_i + bi) % LOWER_NEON.size()]
			var poster_b := 23 if (bi == 0 and rng.randf() < 0.55) else (19 if rng.randf() < 0.45 else ((seed_i + bi * 9) % 16))
			_emit_screen_quad(b, cb + n * 0.12, rightb, bw, bh, n, 0, poster_b, tintb, rng.randf())
			made += 1
	return made


static func _lower_far_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		placed_aabbs: Array) -> int:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	if fp.x < 18.0 or rng.randf() > 0.45:
		return 0
	var n := Vector3(0.0, 0.0, -1.0 if c.z > 1800.0 else 1.0)
	var right := Vector3(n.z, 0.0, -n.x)
	var w := clampf(fp.x * 0.56, 14.0, 26.0)
	var ph := clampf(h * 0.28, 18.0, 34.0)
	var y := clampf(h * 0.52, ph * 0.5 + 12.0, h - ph * 0.5 - 6.0)
	var pos := c + n * (fp.y * 0.5 + 0.55) + Vector3(0.0, y, 0.0)
	var cand := _panel_aabb(pos, right, w, ph, n)
	if not _aabb_list_clear(placed_aabbs, cand, n):
		return 0
	placed_aabbs.append({"aabb": cand, "n": n})
	var poster := 23 if (int(lot["seed"]) % 2 == 0) else 19
	_emit_screen_quad(b, pos, right, w, ph, n, 0, poster, LOWER_NEON[0], rng.randf())
	return 1


static func _panel_aabb(center: Vector3, right: Vector3, w: float, ph: float, n: Vector3) -> AABB:
	var half_vec := Vector3(
		absf(right.x) * (w * 0.5) + absf(n.x) * 0.65,
		ph * 0.5,
		absf(right.z) * (w * 0.5) + absf(n.z) * 0.65
	)
	var box_c := center - n * 0.30
	return AABB(box_c - half_vec, half_vec * 2.0)


static func _aabb_list_clear(placed: Array, cand: AABB, cand_n: Vector3) -> bool:
	var gc := cand.grow(1.65)
	for item in placed:
		var prev_aabb: AABB = item["aabb"]
		var prev_n: Vector3 = item["n"]
		var gp := prev_aabb.grow(1.65)
		if not gc.intersects(gp):
			continue
		var inter := gc.intersection(gp)
		if absf(cand_n.dot(prev_n)) < 0.2:
			if inter.size.x > 0.6 and inter.size.y > 0.6 and inter.size.z > 0.6:
				return false
		else:
			if inter.size.y > 1.4 and (inter.size.x > 1.4 or inter.size.z > 1.4):
				return false
	return true


# ----------------------------------------------------------------- Geometry Helpers

static func _pick_poster(aspect: float, seed_val: int, rng: RandomNumberGenerator) -> int:
	if rng.randf() < 0.74:
		if aspect >= 1.18:
			return 16 + posmod(seed_val, 4)
		return 20 + posmod(seed_val, 4)
	return posmod(seed_val, 16)


static func _emit_screen_quad(b: _Geo, center: Vector3, right: Vector3, w: float, ph: float,
		n: Vector3, mode: int, poster: int, tint: Color, seed: float) -> void:
	var hr := right * (w * 0.5)
	var hu := Vector3(0.0, ph * 0.5, 0.0)
	b.add_quad(
		center - hr - hu,
		center + hr - hu,
		center + hr + hu,
		center - hr + hu,
		n,
		Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0),
		mode, poster, tint, seed)


## 5-Panel Panoramic Cylindrical-Arc Curved Mega-Screen (`面向轨迹的巨型曲面屏`)
static func _add_curved_mega_screen(b: _Geo, b_trim: _Geo, wall_center: Vector3, n_front: Vector3,
		right: Vector3, w: float, ph: float, bow_depth: float, poster: int,
		tint: Color, frame_col: Color, seed: float) -> void:
	var segs := 5
	var hu := Vector3(0.0, ph * 0.5, 0.0)
	var yaw := atan2(n_front.x, n_front.z)
	# Backing titanium housing sits cleanly behind the curved screen edges (wall_center + 0.25 < +0.35).
	b.add_box(Vector3(w * 0.94, ph + 1.0, 0.70),
		wall_center - n_front * 0.10, yaw, 5, frame_col, seed)
	for i in segs:
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var x0 := (u0 - 0.5) * w
		var x1 := (u1 - 0.5) * w
		var z0 := cos((u0 - 0.5) * PI) * bow_depth + 0.35
		var z1 := cos((u1 - 0.5) * PI) * bow_depth + 0.35
		var p0 := wall_center + right * x0 + n_front * z0
		var p1 := wall_center + right * x1 + n_front * z1
		var edge := (p1 - p0).normalized()
		var seg_n := Vector3(-edge.z, 0.0, edge.x).normalized()
		if seg_n.dot(n_front) < 0.0:
			seg_n = -seg_n
		b.add_quad(
			p0 - hu, p1 - hu, p1 + hu, p0 + hu, seg_n,
			Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.0), Vector2(u0, 0.0),
			0, poster, tint, seed)
		# Top & bottom flowing neon bezel trim along the curved arc
		b_trim.add_ribbon_beam(p0 + hu + Vector3(0, 0.32, 0), p1 + hu + Vector3(0, 0.32, 0), seg_n, 0.32, 2, tint, seed)
		b_trim.add_ribbon_beam(p0 - hu - Vector3(0, 0.32, 0), p1 - hu - Vector3(0, 0.32, 0), seg_n, 0.32, 2, tint, seed)


## Double-Sided Rooftop Holographic Billboard (`楼顶全息广告牌`) with Twin Titanium Truss Pylons
static func _add_rooftop_holo_billboard(b: _Geo, b_trim: _Geo, roof_center: Vector3, n_front: Vector3,
		w: float, ph: float, poster: int, pri_tint: Color, sec_tint: Color,
		frame_col: Color, seed: float) -> void:
	var right := Vector3(n_front.z, 0.0, -n_front.x)
	var yaw := atan2(n_front.x, n_front.z)
	var leg_h := 2.8 + ph
	for s_leg: float in [-1.0, 1.0]:
		var lp := roof_center + right * (s_leg * w * 0.38) + Vector3(0.0, leg_h * 0.5, 0.0)
		b.add_box(Vector3(0.75, leg_h, 0.95), lp, yaw, 5, frame_col, seed)
	var scr_c := roof_center + Vector3(0.0, 2.8 + ph * 0.5, 0.0)
	b.add_box(Vector3(w + 1.0, 0.65, 1.05), scr_c + Vector3(0.0, ph * 0.5 + 0.35, 0.0), yaw, 5, frame_col, seed)
	b.add_box(Vector3(w + 1.0, 0.55, 1.05), scr_c - Vector3(0.0, ph * 0.5 + 0.30, 0.0), yaw, 5, frame_col, seed)
	_emit_screen_quad(b, scr_c + n_front * 0.56, right, w, ph, n_front, 0, poster, pri_tint, seed)
	_emit_screen_quad(b, scr_c - n_front * 0.56, -right, w, ph, -n_front, 4, poster, sec_tint, seed)
	b_trim.add_ribbon_beam(
		scr_c - right * (w * 0.5) + Vector3(0.0, ph * 0.5 + 0.85, 0.0) + n_front * 0.58,
		scr_c + right * (w * 0.5) + Vector3(0.0, ph * 0.5 + 0.85, 0.0) + n_front * 0.58,
		n_front, 0.42, 2, sec_tint, seed)


static func _add_wrap_corner_screen_at(b: _Geo, corner: Vector3, sx: float, sz: float,
		wing_x: float, wing_z: float, ph: float, poster: int,
		tint: Color, frame_col: Color, seed: float) -> void:
	var end_x := corner - Vector3(sx * wing_x, 0.0, 0.0)
	var end_z := corner - Vector3(0.0, 0.0, sz * wing_z)
	var hu := Vector3(0.0, ph * 0.5, 0.0)
	var nz := Vector3(0.0, 0.0, sz)
	var nx := Vector3(sx, 0.0, 0.0)

	b.add_box(Vector3(wing_x + 0.6, 0.55, 0.75), (corner + end_x) * 0.5 + hu + Vector3(0, 0.28, -sz * 0.25), 0.0, 5, frame_col, seed)
	b.add_box(Vector3(wing_x + 0.6, 0.55, 0.75), (corner + end_x) * 0.5 - hu - Vector3(0, 0.28, sz * 0.25), 0.0, 5, frame_col, seed)
	b.add_box(Vector3(0.75, 0.55, wing_z + 0.6), (corner + end_z) * 0.5 + hu + Vector3(-sx * 0.25, 0.28, 0), 0.0, 5, frame_col, seed)
	b.add_box(Vector3(0.75, 0.55, wing_z + 0.6), (corner + end_z) * 0.5 - hu - Vector3(sx * 0.25, 0.28, 0), 0.0, 5, frame_col, seed)

	if sx * sz > 0.0:
		b.add_quad(end_x - hu, corner - hu, corner + hu, end_x + hu, nz,
			Vector2(0.0, 1.0), Vector2(0.5, 1.0), Vector2(0.5, 0.0), Vector2(0.0, 0.0),
			0, poster, tint, seed)
		b.add_quad(corner - hu, end_z - hu, end_z + hu, corner + hu, nx,
			Vector2(0.5, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.5, 0.0),
			0, poster, tint, seed)
	else:
		b.add_quad(end_z - hu, corner - hu, corner + hu, end_z + hu, nx,
			Vector2(0.0, 1.0), Vector2(0.5, 1.0), Vector2(0.5, 0.0), Vector2(0.0, 0.0),
			0, poster, tint, seed)
		b.add_quad(corner - hu, end_x - hu, end_x + hu, corner + hu, nz,
			Vector2(0.5, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.5, 0.0),
			0, poster, tint, seed)


static func _slice_at_y(prof: Dictionary, y: float) -> Dictionary:
	var h: float = float(prof.get("height", 1.0))
	var slice_h: float = float(prof.get("slice_h", 1.0))
	var slices: Array = prof.get("slices", [])
	if slices.is_empty() or y < 0.0 or y > h:
		return {}
	var s := clampi(int(floor(y / maxf(slice_h, 0.1))), 0, slices.size() - 1)
	var sl: Dictionary = slices[s]
	return sl if bool(sl.get("valid", false)) else {}


static func _add_perimeter_wave_belt_bounds(b: _Geo, sl: Dictionary, y: float,
		band_h: float, mode: int, tint: Color, seed: float) -> void:
	var x0 := float(sl["min_x"]) - 0.28
	var x1 := float(sl["max_x"]) + 0.28
	var z0 := float(sl["min_z"]) - 0.28
	var z1 := float(sl["max_z"]) + 0.28
	var hu := Vector3(0.0, band_h * 0.5, 0.0)
	var p00 := Vector3(x0, y, z0)
	var p10 := Vector3(x1, y, z0)
	var p11 := Vector3(x1, y, z1)
	var p01 := Vector3(x0, y, z1)
	b.add_quad(p10 - hu, p00 - hu, p00 + hu, p10 + hu, Vector3.FORWARD,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), mode, 0, tint, seed)
	b.add_quad(p01 - hu, p11 - hu, p11 + hu, p01 + hu, Vector3.BACK,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), mode, 0, tint, seed)
	b.add_quad(p11 - hu, p10 - hu, p10 + hu, p11 + hu, Vector3.RIGHT,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), mode, 0, tint, seed)
	b.add_quad(p00 - hu, p01 - hu, p01 + hu, p00 + hu, Vector3.LEFT,
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), mode, 0, tint, seed)


static func _bridge_box(b: _Geo, br: Dictionary) -> void:
	var start: Vector3 = br.get("start", Vector3.ZERO)
	var end: Vector3 = br.get("end", Vector3.ZERO)
	var y: float = br.get("y", 40.0)
	var width: float = br.get("width", 5.0)
	var mid := (start + end) * 0.5
	var dir := end - start
	dir.y = 0.0
	var length := dir.length()
	if length < 5.0:
		return
	dir /= length
	var n := Vector3(dir.z, 0.0, -dir.x)
	var is_upper := mid.z >= 2950.0
	var palette := UPPER_NEON if is_upper else LOWER_NEON
	var tint: Color = palette[absi(int(mid.x + mid.z)) % palette.size()]
	var seed := fposmod(absf(mid.x * 0.13 + mid.z * 0.07), 1.0)
	for side_v: float in [-1.0, 1.0]:
		var side_s := float(side_v)
		var off := n * (side_s * (width * 0.5 + 0.14))
		var pa := start + off + Vector3(0.0, y - 0.35, 0.0)
		var pb := end + off + Vector3(0.0, y - 0.35, 0.0)
		b.add_ribbon_beam(pa, pb, n * side_s, 0.36, 2, tint, seed)


# ----------------------------------------------------------------- Corridor Queries

static func _near_lower_anchor(c: Vector3) -> bool:
	if c.z > 1420.0 and c.z < 2120.0 and absf(c.x) < 620.0:
		return true
	var p := Vector2(c.x, c.z)
	return _dist_to_polyline(p, Lots.CORRIDORS[0]["pts"]) < 320.0


static func _nearest_on_upper_routes(p: Vector2) -> Vector2:
	var best := Vector2(p.x, 3105.0)
	var bd := 1e20
	for idx in [0, 1, 2, 3, 4, 5, 6, 8]:
		if idx >= Lots.CORRIDORS.size():
			continue
		var q := _nearest_on_polyline(p, Lots.CORRIDORS[idx]["pts"])
		var d := p.distance_to(q)
		if d < bd:
			bd = d
			best = q
	return best


static func _dist_to_upper_routes(p: Vector2) -> float:
	var d := minf(p.distance_to(_nearest_on_upper_routes(p)), CorridorDetail.dist_to_target_trajectory(p))
	if p.y >= 3000.0 and p.y <= 3340.0:
		d = minf(d, (p.y - 3000.0) * 0.55)
	return d


static func _is_point_corridor_safe(p: Vector2, y: float, half_h: float) -> bool:
	for cor in Lots.CORRIDORS:
		if absf(y - float(cor["y"])) > half_h + 15.0:
			continue
		var reach: float = float(cor["half"]) + 3.0
		if _dist_to_polyline(p, cor["pts"]) < reach:
			return false
	if p.y >= 3150.0:
		if not CorridorDetail.is_box_clear_of_all_corridors(p.x, p.y, 1.5, 1.5, y - half_h, y + half_h, 3.0, 15.0):
			return false
	return true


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


# ----------------------------------------------------------------- Geometry Accumulator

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

	func add_vstrip(size: Vector3, pos: Vector3, mode: int, tint: Color, seed: float) -> void:
		var h := size * 0.5
		var p := [
			pos + Vector3(-h.x, -h.y, -h.z), pos + Vector3(h.x, -h.y, -h.z),
			pos + Vector3(h.x, h.y, -h.z), pos + Vector3(-h.x, h.y, -h.z),
			pos + Vector3(-h.x, -h.y, h.z), pos + Vector3(h.x, -h.y, h.z),
			pos + Vector3(h.x, h.y, h.z), pos + Vector3(-h.x, h.y, h.z),
		]
		var faces := [
			[p[1], p[5], p[6], p[2], Vector3.RIGHT],
			[p[4], p[0], p[3], p[7], Vector3.LEFT],
			[p[4], p[5], p[6], p[7], Vector3.BACK],
			[p[1], p[0], p[3], p[2], Vector3.FORWARD],
		]
		for f in faces:
			add_quad(f[0], f[1], f[2], f[3], f[4],
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
				mode, 0, tint, seed)

	func add_ribbon_beam(a: Vector3, b_pt: Vector3, face_n: Vector3, width: float,
			mode: int, tint: Color, seed: float) -> void:
		var axis := b_pt - a
		var l := axis.length()
		if l < 0.2:
			return
		axis /= l
		var side := axis.cross(face_n).normalized() * (width * 0.5)
		add_quad(a - side, a + side, b_pt + side, b_pt - side, face_n.normalized(),
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			mode, 0, tint, seed)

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

	func build_arrays(origin: Vector3) -> Array:
		if verts.is_empty():
			return []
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
		return arr

	func build(origin: Vector3) -> ArrayMesh:
		var arr := build_arrays(origin)
		if arr.is_empty():
			return null
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m
