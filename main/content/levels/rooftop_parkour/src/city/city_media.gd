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
		bridges: Array = []) -> Dictionary:
	var cx := int(plan.get("cx", -1))
	var cz := int(plan.get("cz", -1))
	var gw_lots := CorridorDetail.get_chunk_gateway_media_lots(cx, cz)
	if lots.is_empty() and gw_lots.is_empty() and bridges.is_empty():
		return {"mesh": null, "panels": 0, "tris": 0}

	var all_lots: Array = []
	all_lots.append_array(lots)
	all_lots.append_array(gw_lots)

	var origin: Vector3 = plan["origin"]
	var b := _Geo.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan.get("seed", 1)) ^ 0x51ed270b
	var panels := 0
	var placed_aabbs: Array = []

	if detail == 0:
		for lot in all_lots:
			var zone0 := String(lot.get("zone", "lower"))
			var h0: float = lot["height"]
			if zone0 == "upper" and h0 > 95.0:
				panels += _upper_far_media(b, rng, lot, placed_aabbs)
			elif zone0 == "lower" and h0 > 75.0 and _near_lower_anchor(lot["center"]):
				panels += _lower_far_media(b, rng, lot, placed_aabbs)
		if b.is_empty():
			return {"mesh": null, "panels": panels, "tris": 0}
		return {"mesh": b.build(origin), "panels": panels, "tris": b.tris}

	for lot in all_lots:
		var c: Vector3 = lot["center"]
		var fp: Vector2 = lot["footprint"]
		var h: float = lot["height"]
		var zone := String(lot.get("zone", "lower"))
		var style := int(lot.get("style", 0))
		if zone == "upper":
			var dist_upper := _dist_to_upper_routes(Vector2(c.x, c.z))
			panels += _upper_media(b, rng, lot, c, fp, h, style, dist_upper, placed_aabbs)
		else:
			panels += _lower_media(b, rng, lot, c, fp, h, style, placed_aabbs)
	for br in bridges:
		_bridge_box(b, br)
	if b.is_empty():
		return {"mesh": null, "panels": panels, "tris": 0}
	var mesh := b.build(origin)
	return {"mesh": mesh, "panels": panels, "tris": b.tris}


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


static func _upper_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		c: Vector3, fp: Vector2, h: float, style: int, dist_route: float,
		placed_aabbs: Array) -> int:
	var made := 0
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

	# 1. Giant Multi-Storey LED / Holographic Ad Curtains (lifting y <= 0.50*h up to 85..480 m near trajectory!)
	var ad_faces := [n_pri, n_sec]
	if tier_rich and h > 165.0:
		ad_faces.append(-n_pri)
	for fi in ad_faces.size():
		if not tier_mid and fi > 0:
			break
		var nf: Vector3 = ad_faces[fi]
		var face_w := fp.x if absf(nf.z) > 0.5 else fp.y
		var half_d := (fp.y if absf(nf.z) > 0.5 else fp.x) * 0.5
		if face_w < 16.0 or h < 65.0:
			continue
		var count_on_face := (3 if (is_gateway and fi == 0) else 2) if (tier_rich and fi == 0 and h > 145.0) else 1
		for m_i in count_on_face:
			var high_slot := near_target and (m_i >= 1 or is_gateway) and h > 130.0
			var is_tall_banner := (m_i == 1 and not high_slot) or (rng.randf() < 0.36 and h > 130.0)
			var y_lo := 16.0
			var y_hi := maxf(36.0, h * 0.50)
			if near_target and h > 115.0:
				# Lift height restriction to 85..480 m on trajectory-adjacent towers & gateway megastructures!
				y_hi = minf(480.0, h * 0.85)
				if high_slot:
					var traj_y := CorridorDetail.target_altitude_at_z(c.z)
					y_lo = clampf(maxf(85.0, traj_y - 65.0), 85.0, maxf(86.0, y_hi - 24.0))

			var y_pref := lerpf(y_lo + 12.0, maxf(y_lo + 16.0, y_hi - 12.0),
				clampf(0.20 + 0.32 * float(m_i) + rng.randf_range(-0.12, 0.18), 0.08, 0.92))
			var inset_k := _upper_shaft_scale_at_y(style, y_pref, h, is_gateway) if y_pref > h * 0.48 \
				else (0.78 if (style in [0, 1, 2, 6, 7] and not is_gateway) else 0.94)
			var eff_w_lim := face_w * inset_k - 1.2
			if eff_w_lim < 12.0:
				continue

			var w: float
			var ph: float
			if is_tall_banner:
				w = clampf(face_w * inset_k * rng.randf_range(0.42, 0.66), 12.0, minf(32.0, eff_w_lim))
				ph = clampf(h * rng.randf_range(0.18, 0.34), 24.0, minf(64.0, h * 0.42))
			else:
				w = clampf(face_w * inset_k * rng.randf_range(0.64, 0.90), 14.0, minf(56.0, eff_w_lim))
				ph = clampf(w * rng.randf_range(0.52, 0.84), 16.0, minf(44.0, h * 0.34))

			var right := Vector3(nf.z, 0.0, -nf.x)
			var max_shift := maxf(0.0, (eff_w_lim - w) * 0.30)
			var along_pref := rng.randf_range(-max_shift, max_shift)
			var yc_lo := maxf(16.0 + ph * 0.5, y_lo + ph * 0.4)
			var yc_hi := maxf(yc_lo + 2.0, y_hi - ph * 0.4)
			var y_cands: Array[float] = [
				clampf(y_pref, yc_lo, yc_hi),
				lerpf(yc_lo, yc_hi, 0.5),
				yc_hi,
				yc_lo,
			]
			var along_cands: Array[float] = [along_pref]
			if max_shift >= 4.0:
				along_cands.append(-max_shift)
				along_cands.append(max_shift)

			var chosen_mount := Vector3.ZERO
			var chosen_aabb := AABB()
			var placed_ok := false
			for yc: float in y_cands:
				var sc_y := _upper_shaft_scale_at_y(style, yc, h, is_gateway) if yc > h * 0.48 else inset_k
				var eff_hd := half_d * sc_y
				if w > face_w * sc_y - 0.8:
					continue
				for ac: float in along_cands:
					var cand_c: Vector3 = c + nf * (eff_hd + 0.48) + right * ac + Vector3(0.0, yc, 0.0)
					if not _is_point_corridor_safe(Vector2(cand_c.x, cand_c.z), yc, ph * 0.5):
						continue
					var cand_aabb: AABB = _panel_aabb(cand_c + nf * 0.12, right, w + 1.2, ph + 1.2, nf)
					if _aabb_list_clear(placed_aabbs, cand_aabb, nf):
						chosen_mount = cand_c
						chosen_aabb = cand_aabb
						placed_ok = true
						break
				if placed_ok:
					break
			if not placed_ok:
				continue

			placed_aabbs.append({"aabb": chosen_aabb, "n": nf})
			var yaw := atan2(nf.x, nf.z)
			if tier_rich:
				b.add_box(Vector3(w + 1.2, ph + 1.2, 2.8), chosen_mount - nf * 1.35, yaw, 5, frame_col, rng.randf())

			var aspect := w / maxf(ph, 1.0)
			var mode := 0
			var roll_m := rng.randf()
			if roll_m > 0.84:
				mode = 4
			elif roll_m > 0.72 and aspect > 1.35:
				mode = 3
			var poster := _pick_poster(aspect, seed_i + fi * 11 + m_i * 7, rng)
			var tint := pri_tint if (m_i % 2 == 0) else sec_tint
			_emit_screen_quad(b, chosen_mount + nf * 0.12, right, w, ph, nf, mode, poster, tint, rng.randf())
			made += 1

	# 2. Trajectory-Facing Giant Panoramic Curved Mega-Screen (`巨型曲面屏`, y = 85..480 m!)
	if near_target and h >= 120.0:
		var traj_eye_y := CorridorDetail.target_altitude_at_z(c.z)
		var curve_ys: Array[float] = [clampf(traj_eye_y + rng.randf_range(-14.0, 26.0), 88.0, minf(472.0, h * 0.83))]
		if is_gateway and h >= 340.0:
			curve_ys.append(clampf(h * 0.44, 145.0, 260.0))
		for cy_cand in curve_ys:
			var sc_c := _upper_shaft_scale_at_y(style, cy_cand, h, is_gateway)
			var c_fw := (fp.x if absf(n_pri.z) > 0.5 else fp.y) * sc_c
			var c_hd := (fp.y if absf(n_pri.z) > 0.5 else fp.x) * 0.5 * sc_c
			if c_fw < 14.0:
				continue
			var cw := clampf(c_fw * 0.84, 13.0, 44.0)
			var ch := clampf(cw * 0.56, 12.0, 26.0)
			var bow_d := clampf(cw * 0.11, 1.4, 3.6)
			var right_c := Vector3(n_pri.z, 0.0, -n_pri.x)
			var apex_p := c + n_pri * (c_hd + bow_d + 0.35) + Vector3(0.0, cy_cand, 0.0)
			if not _is_point_corridor_safe(Vector2(apex_p.x, apex_p.z), cy_cand, ch * 0.5):
				continue
			var c_aabb := _panel_aabb(c + n_pri * (c_hd + bow_d * 0.5), right_c, cw + 1.6, ch + 1.6, n_pri)
			c_aabb = c_aabb.grow(bow_d * 0.5)
			if _aabb_list_clear(placed_aabbs, c_aabb, n_pri):
				placed_aabbs.append({"aabb": c_aabb, "n": n_pri})
				var c_poster := 16 + posmod(seed_i + int(cy_cand), 4)
				_add_curved_mega_screen(b, c + n_pri * c_hd + Vector3(0.0, cy_cand, 0.0),
					n_pri, right_c, cw, ch, bow_d, c_poster, sec_tint, frame_col, rng.randf())
				made += 1

	# 3. L-Shaped 90-Degree Wrap-Around Corner Mega-Screen (lifted to 85..450 m on trajectory-side towers!)
	var allow_wrap := tier_mid and h > 95.0 and fp.x > 22.0 and fp.y > 22.0 \
		and (near_target or not (style in [1, 2, 6, 7])) \
		and not (style in [0, 5]) \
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
			var sx := cc_dir.x
			var sz := cc_dir.y
			for wy: float in wy_cands:
				var sc_w := _upper_shaft_scale_at_y(style, wy, h, is_gateway) if wy > h * 0.42 else 0.94
				var wrap_fp := fp * sc_w
				if wrap_fp.x < 16.0 or wrap_fp.y < 16.0:
					continue
				var wing_x := clampf(wrap_fp.x * 0.42, 8.0, 22.0)
				var wing_z := clampf(wrap_fp.y * 0.42, 8.0, 22.0)
				var corner_p := c + Vector3(sx * (wrap_fp.x * 0.5 + 0.52), wy, sz * (wrap_fp.y * 0.5 + 0.52))
				if not _is_point_corridor_safe(Vector2(corner_p.x, corner_p.z), wy, wrap_h * 0.5):
					continue
				var w_boxes := _wrap_corner_aabbs(c, wrap_fp, sx, sz, wy, wing_x, wing_z, wrap_h)
				var aabb_z: AABB = w_boxes[0]["aabb"]
				var nz_w: Vector3 = w_boxes[0]["n"]
				var aabb_x: AABB = w_boxes[1]["aabb"]
				var nx_w: Vector3 = w_boxes[1]["n"]
				if _aabb_list_clear(placed_aabbs, aabb_z, nz_w) and _aabb_list_clear(placed_aabbs, aabb_x, nx_w):
					placed_aabbs.append({"aabb": aabb_z, "n": nz_w})
					placed_aabbs.append({"aabb": aabb_x, "n": nx_w})
					var wrap_poster := 16 + (seed_i % 4)
					_add_wrap_corner_screen(b, c, wrap_fp, sx, sz, wy, wing_x, wing_z, wrap_h,
						wrap_poster, pri_tint, frame_col, rng.randf())
					made += 2
					wrap_placed = true
					break
			if wrap_placed:
				break

	# 4. Podium & High-Altitude Flowing Neon Spines & Setback Wave Ribbons (up to 480 m near trajectory!)
	var pod_h := minf(44.0, h * 0.34)
	if not (style in [1, 2, 6, 7]) or is_gateway:
		var spine_cnt := 2 if tier_rich else 1
		for si in spine_cnt:
			var csx := -1.0 if (si % 2 == 0) else 1.0
			var csz := n_pri.z if absf(n_pri.z) > 0.5 else -1.0
			var sp := c + Vector3(csx * (fp.x * 0.47), 6.0 + pod_h * 0.5, csz * (fp.y * 0.47))
			var scol: Color = UPPER_NEON[(seed_i + si) % UPPER_NEON.size()]
			b.add_vstrip(Vector3(0.45, pod_h, 0.45), sp, 1, scol, rng.randf())
			made += 1
		_add_perimeter_wave_belt(b, c, fp * 0.96, 12.5, 0.48, 2, pri_tint, rng.randf())
		made += 1

	# High-altitude vertical neon comet light-spines (85..475 m) & setback waist wave belts on trajectory towers!
	if near_target and h >= 135.0:
		var sp_y0 := 85.0
		var sp_y1 := minf(475.0, h * 0.84)
		if sp_y1 - sp_y0 > 28.0:
			var sp_mid_y := (sp_y0 + sp_y1) * 0.5
			var sc_sp := _upper_shaft_scale_at_y(style, sp_y1, h, is_gateway)
			var half_sp := (fp.y if absf(n_pri.z) > 0.5 else fp.x) * 0.5 * sc_sp
			var face_sp := (fp.x if absf(n_pri.z) > 0.5 else fp.y) * sc_sp
			var right_sp := Vector3(n_pri.z, 0.0, -n_pri.x)
			for s_flank: float in [-1.0, 1.0]:
				var sp_pos := c + n_pri * (half_sp + 0.22) + right_sp * (s_flank * face_sp * 0.38) + Vector3(0.0, sp_mid_y, 0.0)
				if _is_point_corridor_safe(Vector2(sp_pos.x, sp_pos.z), sp_mid_y, (sp_y1 - sp_y0) * 0.5):
					var sp_col: Color = UPPER_NEON[(seed_i + (1 if s_flank > 0.0 else 3)) % UPPER_NEON.size()]
					b.add_vstrip(Vector3(0.58, sp_y1 - sp_y0, 0.58), sp_pos, 1, sp_col, rng.randf())
					made += 1
			var waist_y := clampf(CorridorDetail.target_altitude_at_z(c.z) + 12.0, 96.0, sp_y1)
			var sc_wb := _upper_shaft_scale_at_y(style, waist_y, h, is_gateway)
			if _is_point_corridor_safe(lot_xz, waist_y, 2.0):
				_add_perimeter_wave_belt(b, c, fp * sc_wb, waist_y, 0.62, 2, sec_tint, rng.randf())
				made += 1
	elif h > 130.0 and rng.randf() < 0.72:
		var inset_c := 0.76 if (style in [0, 1, 2, 6, 7]) else 0.95
		var half_p := (fp.y if absf(n_pri.z) > 0.5 else fp.x) * 0.5 * inset_c
		var rail_h := h * 0.44
		var mid_sp := c + n_pri * (half_p + 0.18) + Vector3(0.0, 10.0 + rail_h * 0.5, 0.0)
		b.add_vstrip(Vector3(0.55, rail_h, 0.55), mid_sp, 1, sec_tint, rng.randf())
		made += 1

	# 5. Rooftop Holographic Billboard Crest (`楼顶全息广告牌`) facing the high loop / ascent trajectory!
	if near_target and not is_gateway and h >= 92.0 and h <= 485.0 and rng.randf() < 0.68:
		var roof_sc := _upper_shaft_scale_at_y(style, h * 0.95, h, false)
		var rw := clampf((fp.x if absf(n_pri.z) > 0.5 else fp.y) * roof_sc * 0.76, 11.0, 28.0)
		var rh := clampf(rw * 0.52, 7.5, 14.5)
		var ry := h + 3.2 + rh * 0.5
		if CorridorDetail.is_box_clear_of_all_corridors(c.x, c.z, rw * 0.5 + 1.0, rw * 0.5 + 1.0, h, ry + rh * 0.5 + 2.0, 8.0):
			var r_poster := 16 + posmod(seed_i + 3, 4)
			_add_rooftop_holo_billboard(b, c + Vector3(0.0, h, 0.0), n_pri, rw, rh, r_poster, pri_tint, sec_tint, frame_col, rng.randf())
			made += 2

	return made


static func _upper_far_media(b: _Geo, rng: RandomNumberGenerator, lot: Dictionary,
		placed_aabbs: Array) -> int:
	var c: Vector3 = lot["center"]
	var fp: Vector2 = lot["footprint"]
	var h: float = lot["height"]
	var style := int(lot.get("style", 0))
	var seed_i := int(lot["seed"])
	var is_gateway := bool(lot.get("is_gateway", false))
	var lot_xz := Vector2(c.x, c.z)
	var near_target := is_gateway or CorridorDetail.is_near_target_trajectory(lot_xz)
	var tint: Color = UPPER_NEON[seed_i % UPPER_NEON.size()]
	var made := 0

	var nf := Vector3(0.0, 0.0, -1.0) if c.z > 2900.0 else Vector3(0.0, 0.0, 1.0)
	if near_target and c.z >= 3320.0:
		var q := CorridorDetail.nearest_trajectory_point_xz(lot_xz)
		var d := q - lot_xz
		if absf(d.x) >= absf(d.y):
			nf = Vector3(1.0 if d.x >= 0.0 else -1.0, 0.0, 0.0)
		else:
			nf = Vector3(0.0, 0.0, 1.0 if d.y >= 0.0 else -1.0)
	elif absf(c.x) > 550.0 and rng.randf() < 0.45:
		nf = Vector3(-signf(c.x), 0.0, 0.0)
	var right := Vector3(nf.z, 0.0, -nf.x)

	var slots := 2 if (near_target and h >= 180.0) else 1
	for si in slots:
		var y_max := minf(475.0, h * 0.82) if (near_target and si == 1) else maxf(36.0, h * 0.50)
		var y_min := 95.0 if (near_target and si == 1) else 24.0
		var y := clampf(lerpf(y_min, y_max, rng.randf_range(0.28, 0.86)), 22.0, maxf(24.0, y_max))
		var inset_f := _upper_shaft_scale_at_y(style, y, h, is_gateway) if y > h * 0.48 \
			else (0.76 if (style in [0, 1, 2, 6, 7] and not is_gateway) else 0.92)
		var face_w := (fp.x if absf(nf.z) > 0.5 else fp.y) * inset_f
		var half_d := (fp.y if absf(nf.z) > 0.5 else fp.x) * 0.5 * inset_f
		if face_w >= 13.0 and (near_target or rng.randf() < 0.82):
			var is_tall := rng.randf() < 0.45
			var w := clampf(face_w * (0.56 if is_tall else 0.82), 12.0, 48.0)
			var ph := clampf(w * (1.60 if is_tall else 0.62), 15.0, minf(52.0, h * 0.36))
			var pos := c + nf * (half_d + 0.35) + Vector3(0.0, y, 0.0)
			var aabb := _panel_aabb(pos, right, w, ph, nf)
			if _aabb_list_clear(placed_aabbs, aabb, nf):
				placed_aabbs.append({"aabb": aabb, "n": nf})
				var poster := _pick_poster(w / ph, seed_i + si * 5, rng)
				_emit_screen_quad(b, pos, right, w, ph, nf, 0, poster, tint, rng.randf())
				made += 1
	return made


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
		absf(right.x) * (w * 0.5) + absf(n.x) * 0.35,
		ph * 0.5,
		absf(right.z) * (w * 0.5) + absf(n.z) * 0.35
	)
	return AABB(center - half_vec, half_vec * 2.0)


static func _wrap_corner_aabbs(c: Vector3, fp: Vector2, sx: float, sz: float, y: float,
		wing_x: float, wing_z: float, ph: float) -> Array:
	var hx := fp.x * 0.5 + 0.65
	var hz := fp.y * 0.5 + 0.65
	var corner := c + Vector3(sx * hx, y, sz * hz)
	var nz := Vector3(0.0, 0.0, sz)
	var nx := Vector3(sx, 0.0, 0.0)
	var mid_x := corner - Vector3(sx * wing_x * 0.5, 0.0, 0.0)
	var mid_z := corner - Vector3(0.0, 0.0, sz * wing_z * 0.5)
	var aabb_z := _panel_aabb(mid_x, Vector3.RIGHT, wing_x + 0.8, ph + 1.2, nz)
	var aabb_x := _panel_aabb(mid_z, Vector3.BACK, wing_z + 0.8, ph + 1.2, nx)
	return [{"aabb": aabb_z, "n": nz}, {"aabb": aabb_x, "n": nx}]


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
			if inter.size.x > 1.5 and inter.size.y > 1.5 and inter.size.z > 1.5:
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
static func _add_curved_mega_screen(b: _Geo, wall_center: Vector3, n_front: Vector3,
		right: Vector3, w: float, ph: float, bow_depth: float, poster: int,
		tint: Color, frame_col: Color, seed: float) -> void:
	var segs := 5
	var hu := Vector3(0.0, ph * 0.5, 0.0)
	var yaw := atan2(n_front.x, n_front.z)
	# Backing titanium housing tying curved arc cleanly back into the tower facade
	b.add_box(Vector3(w * 0.96, ph + 1.1, bow_depth + 1.8),
		wall_center + n_front * (bow_depth * 0.35 - 0.55), yaw, 5, frame_col, seed)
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
		b.add_ribbon_beam(p0 + hu + Vector3(0, 0.32, 0), p1 + hu + Vector3(0, 0.32, 0), seg_n, 0.32, 2, tint, seed)
		b.add_ribbon_beam(p0 - hu - Vector3(0, 0.32, 0), p1 - hu - Vector3(0, 0.32, 0), seg_n, 0.32, 2, tint, seed)


## Double-Sided Rooftop Holographic Billboard (`楼顶全息广告牌`) with Twin Titanium Truss Pylons
static func _add_rooftop_holo_billboard(b: _Geo, roof_center: Vector3, n_front: Vector3,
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
	b.add_ribbon_beam(
		scr_c - right * (w * 0.5) + Vector3(0.0, ph * 0.5 + 0.85, 0.0) + n_front * 0.58,
		scr_c + right * (w * 0.5) + Vector3(0.0, ph * 0.5 + 0.85, 0.0) + n_front * 0.58,
		n_front, 0.42, 2, sec_tint, seed)


static func _add_wrap_corner_screen(b: _Geo, c: Vector3, fp: Vector2, sx: float, sz: float,
		y: float, wing_x: float, wing_z: float, ph: float, poster: int,
		tint: Color, frame_col: Color, seed: float) -> void:
	var hx := fp.x * 0.5 + 0.65
	var hz := fp.y * 0.5 + 0.65
	var corner := c + Vector3(sx * hx, y, sz * hz)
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


static func _add_perimeter_wave_belt(b: _Geo, c: Vector3, fp: Vector2, y: float,
		band_h: float, mode: int, tint: Color, seed: float) -> void:
	var hx := fp.x * 0.5 + 0.28
	var hz := fp.y * 0.5 + 0.28
	var hu := Vector3(0.0, band_h * 0.5, 0.0)
	var p00 := c + Vector3(-hx, y, -hz)
	var p10 := c + Vector3( hx, y, -hz)
	var p11 := c + Vector3( hx, y,  hz)
	var p01 := c + Vector3(-hx, y,  hz)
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
