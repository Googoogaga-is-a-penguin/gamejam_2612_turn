extends Control

const Catalog = preload("res://core/level_catalog.gd")
const Style = preload("res://ui/turn_style.gd")
const Wordmark = preload("res://ui/menu/wordmark.gd")
const IntroSplash = preload("res://ui/menu/intro_splash.gd")
const COVER = preload("res://assets/ui/level_previews/city_street.webp")
const HOME_REEL_PATH := "res://assets/ui/menu/level_highlights.ogv"
const PICTURE_OVERSCAN := Vector2(24.0, 18.0)
# Cue points in level_highlights.ogv, at 30 fps.
const FOLD_REEL_FIRE := 638.0 / 30.0
const FOLD_REEL_RELEASE := 674.0 / 30.0
const ORBIT_IDS := ["cargo_hold_02", "galleria", "panopticon", "space_hull", "hangar"]

var _page: Control
var _status: Label
var _back: Button
var _picture: TextureRect
var _home_reel: VideoStreamPlayer
var _home_footage: TextureRect
var _title: Label
var _index_label: Label
var _timeline_pill: PanelContainer
var _timeline_label: Label
var _cleared_badge: PanelContainer
var _description: Label
var _enter: Button
var _sector_cards: Array[_SectorCard] = []
var _carousel: _CarouselRail
var _bg_shards: _BackdropShardTransition
var _selected := 0

# Home single-slot shard command deck state
var _commands: Array[Dictionary] = []
var _cmd_index := 0
var _cmd_button: Button
var _cmd_title_label: Label
var _cmd_sub_label: Label
var _cmd_ticks: Array[ColorRect] = []
var _shard_fx: _ShardEffect
var _cmd_transitioning := false
var _wheel_cooldown := 0.0


class _SectorCard extends Control:
	signal selected(idx: int)
	signal activated(idx: int)

	var index := 0
	var level_name := ""
	var cleared := false
	var active := false
	var _hovered := false
	var _lift := 0.0

	func _init(p_index: int, p_name: String, p_cleared: bool) -> void:
		index = p_index
		level_name = p_name
		cleared = p_cleared
		custom_minimum_size = Vector2(226, 118)
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void: _hovered = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hovered = false; queue_redraw())
		focus_entered.connect(func() -> void: selected.emit(index))

	func set_active(val: bool) -> void:
		active = val
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
			selected.emit(index)
			accept_event()

	func _process(delta: float) -> void:
		var target := -8.0 if active else (-3.0 if _hovered else 0.0)
		if absf(_lift - target) > 0.1:
			_lift = lerpf(_lift, target, minf(1.0, delta * 14.0))
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2(0.0, 10.0 + _lift), Vector2(size.x, size.y - 12.0))
		var slant := 14.0
		var a := r.position + Vector2(slant, 0.0)
		var b := Vector2(r.end.x, r.position.y)
		var c := r.end - Vector2(slant, 0.0)
		var d := Vector2(r.position.x, r.end.y)
		var poly := PackedVector2Array([a, b, c, d])
		var fill_top := Color(0.08, 0.145, 0.25, 0.44) if active else (Color(0.06, 0.10, 0.18, 0.34) if _hovered else Color(0.045, 0.075, 0.135, 0.24))
		var fill_bot := Color(0.14, 0.11, 0.24, 0.42) if active else Color(0.055, 0.068, 0.125, 0.24)
		draw_polygon(poly, PackedColorArray([fill_top, fill_top, fill_bot, fill_bot]))

		var rim_a := Color(Style.FOCUS, 0.90 if active else (0.58 if _hovered else 0.28))
		var rim_b := Color(Style.ACCENT_ALT, 0.85 if active else (0.48 if _hovered else 0.22))
		draw_polyline_colors(PackedVector2Array([a, b, c, d, a]), PackedColorArray([rim_a, rim_a, rim_b, rim_b, rim_a]), 1.4 if active else 1.0, true)

		var font := get_theme_default_font()
		var idx_text := "%02d" % (index + 1)
		draw_string(font, r.position + Vector2(20.0, 30.0), idx_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(Style.FOCUS, 0.95 if active else 0.72))
		if cleared:
			var dot_pos := Vector2(r.end.x - 20.0, r.position.y + 24.0)
			draw_circle(dot_pos, 6.0, Color(Style.FOCUS, 0.24))
			draw_circle(dot_pos, 3.6, Style.FOCUS)

		var name_col := Style.TEXT if active else Color(Style.TEXT, 0.80)
		draw_string(font, r.position + Vector2(18.0, r.size.y - 26.0), level_name, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 36.0, 21, name_col)

		# Bottom glowing progress accent bar
		var bar_y := r.end.y - 8.0
		var bar_l := Vector2(r.position.x + 12.0, bar_y)
		var bar_r := Vector2(r.end.x - 20.0, bar_y)
		if active:
			draw_line(bar_l, bar_r, Color(Style.FOCUS, 0.25), 6.0, true)
			draw_polyline_colors(PackedVector2Array([bar_l, bar_r]), PackedColorArray([Style.FOCUS, Style.ACCENT_ALT]), 2.5, true)
		else:
			draw_line(bar_l, bar_r, Color(0.85, 0.92, 1.0, 0.14), 2.0, true)



class _BackdropShardTransition extends Control:
	var _old_tex: Texture2D
	var _new_tex: Texture2D
	var _shards: Array[Dictionary] = []
	var _active := false
	var _elapsed := 0.0
	var _duration := 0.56
	var _on_done: Callable

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		clip_contents = true

	func play(old_tex: Texture2D, new_tex: Texture2D, direction: int, on_done: Callable) -> void:
		_old_tex = old_tex
		_new_tex = new_tex
		_on_done = on_done
		_elapsed = 0.0
		_active = true
		_shards.clear()
		if size.x < 10.0 or size.y < 10.0:
			_finish()
			return
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var cols := 8
		var rows := 5
		var dir_f := float(direction if direction != 0 else 1)
		for gy in rows:
			for gx in cols:
				var lo := Vector2(float(gx) / cols, float(gy) / rows)
				var hi := Vector2(float(gx + 1) / cols, float(gy + 1) / rows)
				var top_right := Vector2(hi.x, lo.y)
				var bottom_left := Vector2(lo.x, hi.y)
				var tris := [
					PackedVector2Array([lo, top_right, hi]),
					PackedVector2Array([lo, hi, bottom_left]),
				]
				for tri: PackedVector2Array in tris:
					var delay := rng.randf_range(0.0, 0.14)
					var out_vel := Vector2(
						-dir_f * rng.randf_range(120.0, 320.0) + rng.randf_range(-90.0, 90.0),
						rng.randf_range(-160.0, 140.0)
					)
					var in_offset := Vector2(
						dir_f * rng.randf_range(140.0, 340.0) + rng.randf_range(-80.0, 80.0),
						rng.randf_range(-130.0, 130.0)
					)
					_shards.append({
						"uvs": tri,
						"delay": delay,
						"out_vel": out_vel,
						"out_rot": rng.randf_range(-1.4, 1.4),
						"in_offset": in_offset,
						"in_rot": rng.randf_range(-1.2, 1.2),
						"edge_col": Style.FOCUS if (gx + gy) % 2 == 0 else Style.ACCENT_ALT,
					})
		queue_redraw()

	func _finish() -> void:
		_active = false
		_shards.clear()
		if _on_done.is_valid():
			_on_done.call()
		queue_redraw()

	func _process(delta: float) -> void:
		if not _active:
			return
		_elapsed += minf(delta, 0.05)
		if _elapsed >= _duration:
			_finish()
			return
		queue_redraw()

	func _cover_uv_scale(texture: Texture2D) -> Vector2:
		if texture == null or texture.get_size().x == 0.0 or texture.get_size().y == 0.0:
			return Vector2.ONE
		var image_size := texture.get_size()
		var cover := maxf(size.x / image_size.x, size.y / image_size.y)
		return size / (image_size * cover)

	func _crop_uvs(vertices: PackedVector2Array, uv_scale: Vector2) -> PackedVector2Array:
		var center := Vector2(0.5, 0.5)
		var cropped := PackedVector2Array()
		for uv: Vector2 in vertices:
			cropped.append(center + (uv - center) * uv_scale)
		return cropped

	func _transform_tri(pts: PackedVector2Array, center: Vector2, offset: Vector2, rot: float, sc: float) -> PackedVector2Array:
		var c := cos(rot)
		var sn := sin(rot)
		var out := PackedVector2Array()
		out.resize(3)
		for i in 3:
			var d := (pts[i] - center) * sc
			out[i] = center + offset + Vector2(d.x * c - d.y * sn, d.x * sn + d.y * c)
		return out

	func _draw() -> void:
		if not _active:
			return
		# Dark veil behind fracturing shards so shatter gaps glow cleanly
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.040, 0.085, 0.88))
		var old_uv_scale := _cover_uv_scale(_old_tex)
		var new_uv_scale := _cover_uv_scale(_new_tex)
		for s in _shards:
			var t := clampf((_elapsed - float(s["delay"])) / (_duration - 0.14), 0.0, 1.0)
			var uvs: PackedVector2Array = s["uvs"]
			var pts := PackedVector2Array([uvs[0] * size, uvs[1] * size, uvs[2] * size])
			var center := (pts[0] + pts[1] + pts[2]) / 3.0
			var edge_col: Color = s["edge_col"]
			# Outgoing old image shards shatter and dissolve (0.0 -> 0.58)
			if _old_tex != null and t < 0.62:
				var ot := clampf(t / 0.62, 0.0, 1.0)
				var ease_out := ot * ot
				var t_pts := _transform_tri(pts, center, s["out_vel"] * ease_out, float(s["out_rot"]) * ease_out, 1.0 - ease_out * 0.25)
				var alpha := 1.0 - ot
				var cropped := _crop_uvs(uvs, old_uv_scale)
				draw_polygon(t_pts, PackedColorArray([Color(1, 1, 1, alpha), Color(1, 1, 1, alpha), Color(1, 1, 1, alpha)]), cropped, _old_tex)
				draw_polyline(PackedVector2Array([t_pts[0], t_pts[1], t_pts[2], t_pts[0]]), Color(edge_col, alpha * 0.65), 1.4, true)
			# Incoming new image shards fly in and assemble (0.18 -> 1.0)
			if _new_tex != null and t > 0.16:
				var it := clampf((t - 0.16) / 0.84, 0.0, 1.0)
				var ease_in := 1.0 - pow(1.0 - it, 3.0)
				var inv := 1.0 - ease_in
				var t_pts := _transform_tri(pts, center, s["in_offset"] * inv, float(s["in_rot"]) * inv, 0.78 + ease_in * 0.22)
				var alpha := clampf(it * 1.4, 0.0, 1.0)
				var cropped := _crop_uvs(uvs, new_uv_scale)
				draw_polygon(t_pts, PackedColorArray([Color(1, 1, 1, alpha), Color(1, 1, 1, alpha), Color(1, 1, 1, alpha)]), cropped, _new_tex)
				if inv > 0.03:
					draw_polyline(PackedVector2Array([t_pts[0], t_pts[1], t_pts[2], t_pts[0]]), Color(edge_col, inv * 0.85), 1.6, true)
		# Luminous horizontal optical scan sweep near completion
		if _elapsed > _duration * 0.55:
			var st := clampf((_elapsed - _duration * 0.55) / (_duration * 0.45), 0.0, 1.0)
			var sx := lerpf(0.0, size.x, st)
			var glow := 1.0 - absf(st * 2.0 - 1.0)
			draw_rect(Rect2(sx - 44.0, 0.0, 88.0, size.y), Color(Style.FOCUS, 0.14 * glow))
			draw_line(Vector2(sx, 0.0), Vector2(sx, size.y), Color(Style.TEXT, 0.48 * glow), 2.0, true)


class _CarouselRail extends Control:
	var cards: Array[_SectorCard] = []
	var target_index := 0
	var scroll_pos := 0.0
	const CARD_W := 232.0
	const CARD_H := 120.0
	const SPACING := 252.0

	func _init() -> void:
		custom_minimum_size.y = 148.0
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_PASS

	func add_card(card: _SectorCard) -> void:
		cards.append(card)
		add_child(card)
		card.size = Vector2(CARD_W, CARD_H)

	func set_target(idx: int, instant := false) -> void:
		target_index = clampi(idx, 0, maxi(cards.size() - 1, 0))
		if instant:
			scroll_pos = float(target_index)
		_layout_cards()

	func _process(delta: float) -> void:
		if cards.is_empty():
			return
		var diff := float(target_index) - scroll_pos
		if absf(diff) > 0.001:
			scroll_pos += diff * (1.0 - exp(-minf(delta, 0.05) * 10.5))
		else:
			scroll_pos = float(target_index)
		_layout_cards()

	func _layout_cards() -> void:
		if size.x < 10.0:
			return
		var cx := size.x * 0.5
		var cy := size.y * 0.5 + 4.0
		for i in cards.size():
			var card := cards[i]
			var offset := float(i) - scroll_pos
			var dist := absf(offset)
			var sc := clampf(1.05 - dist * 0.065, 0.80, 1.05)
			var alpha := clampf(1.0 - dist * 0.27, 0.0, 1.0)
			card.visible = alpha > 0.03
			card.pivot_offset = Vector2(CARD_W * 0.5, CARD_H * 0.5)
			card.scale = Vector2(sc, sc)
			card.position = Vector2(cx + offset * SPACING - CARD_W * 0.5, cy - CARD_H * 0.5)
			card.modulate.a = alpha
			card.z_index = 20 - int(round(dist * 3.0))

class _ShardEffect extends Control:
	var _shards: Array[Dictionary] = []
	var _active := false
	var _swapped := false
	var _on_swap: Callable
	var _scan_t := -1.0
	var _box := Rect2()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func trigger(target_rect: Rect2, direction: int, on_swap: Callable) -> void:
		_box = target_rect
		_on_swap = on_swap
		_swapped = false
		_active = true
		_scan_t = -1.0
		_shards.clear()
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var center := target_rect.get_center()
		for i in 44:
			var px := target_rect.position.x + rng.randf() * target_rect.size.x
			var py := target_rect.position.y + rng.randf() * target_rect.size.y
			var ang := atan2(py - center.y, px - center.x) + rng.randf_range(-0.45, 0.45)
			var spd := rng.randf_range(210.0, 440.0)
			var col := Style.FOCUS if i % 3 == 0 else (Style.ACCENT_ALT if i % 3 == 1 else Color("#dceeff"))
			_shards.append({
				"phase": 0,
				"pos": Vector2(px, py),
				"vel": Vector2(cos(ang) * spd, sin(ang) * spd - float(direction) * rng.randf_range(140.0, 260.0)),
				"rot": rng.randf() * TAU,
				"vrot": rng.randf_range(-10.0, 10.0),
				"size": rng.randf_range(7.0, 16.0),
				"col": col,
				"life": 1.0,
				"decay": rng.randf_range(2.2, 3.4),
			})
		for i in 48:
			var tx := target_rect.position.x + rng.randf() * target_rect.size.x
			var ty := target_rect.position.y + rng.randf() * target_rect.size.y
			var sx := tx + rng.randf_range(-210.0, 210.0)
			var sy := ty + float(direction) * rng.randf_range(90.0, 195.0) + rng.randf_range(-42.0, 42.0)
			var col := Style.FOCUS if i % 2 == 0 else Style.ACCENT_ALT
			_shards.append({
				"phase": 1,
				"start": Vector2(sx, sy),
				"target": Vector2(tx, ty),
				"t": -rng.randf_range(0.06, 0.22),
				"rot": rng.randf_range(-3.2, 3.2),
				"size": rng.randf_range(6.5, 14.0),
				"col": col,
			})
		queue_redraw()

	func _process(delta: float) -> void:
		if not _active and _scan_t < 0.0:
			return
		var dt := minf(delta, 0.05)
		var any_alive := false
		var max_in := 0.0
		for s in _shards:
			if s["phase"] == 0:
				if s["life"] <= 0.0:
					continue
				any_alive = true
				s["pos"] = s["pos"] + s["vel"] * dt
				s["vel"] = s["vel"] * pow(0.18, dt)
				s["rot"] += s["vrot"] * dt
				s["life"] -= s["decay"] * dt
			else:
				s["t"] += dt * 3.1
				if s["t"] < 1.0:
					any_alive = true
					if s["t"] > 0.0:
						max_in = maxf(max_in, s["t"])
		if not _swapped and max_in > 0.72:
			_swapped = true
			_scan_t = 0.0
			if _on_swap.is_valid():
				_on_swap.call()
		if _scan_t >= 0.0:
			_scan_t += dt * 3.2
			if _scan_t >= 1.0:
				_scan_t = -1.0
		if not any_alive:
			_active = false
			_shards.clear()
		queue_redraw()

	func _draw() -> void:
		for s in _shards:
			var pos: Vector2
			var rot: float
			var sz: float
			var alpha: float
			if s["phase"] == 0:
				if s["life"] <= 0.0:
					continue
				pos = s["pos"]
				rot = s["rot"]
				sz = s["size"]
				alpha = clampf(s["life"], 0.0, 1.0)
			else:
				var t: float = s["t"]
				if t <= 0.0 or t >= 1.0:
					continue
				var ease_t := 1.0 - pow(1.0 - t, 3.0)
				pos = s["start"].lerp(s["target"], ease_t)
				rot = s["rot"] * (1.0 - ease_t)
				sz = s["size"] * (1.15 - ease_t * 0.35)
				alpha = minf(1.0, t * 2.4) * (1.0 - maxf(0.0, (t - 0.82) / 0.18))
			var c := cos(rot)
			var sn := sin(rot)
			var pts := PackedVector2Array([
				pos + Vector2(-sz * c - (-sz * 0.35) * sn, -sz * sn + (-sz * 0.35) * c),
				pos + Vector2(sz * 0.85 * c - (-sz * 0.55) * sn, sz * 0.85 * sn + (-sz * 0.55) * c),
				pos + Vector2(sz * 0.45 * c - (sz * 0.5) * sn, sz * 0.45 * sn + (sz * 0.5) * c),
			])
			draw_colored_polygon(pts, Color(s["col"], alpha))
		if _scan_t >= 0.0 and _box.size.x > 4.0:
			var sx := lerpf(_box.position.x, _box.end.x, _scan_t)
			var glow := 1.0 - absf(_scan_t * 2.0 - 1.0)
			draw_rect(Rect2(sx - 24.0, _box.position.y, 48.0, _box.size.y), Color(Style.FOCUS, 0.24 * glow))
			draw_line(Vector2(sx, _box.position.y), Vector2(sx, _box.end.y), Color(Style.TEXT, 0.70 * glow), 2.5, true)


func _ready() -> void:
	if "--load-bench" in OS.get_cmdline_user_args() and get_tree().root.get_node_or_null("LoadBenchDriver") == null:
		var lb = load("res://tools/load_bench.gd").new()
		lb.name = "LoadBenchDriver"
		get_tree().root.add_child.call_deferred(lb)
	if "--bench" in OS.get_cmdline_user_args():
		var bench := preload("res://tools/bench.gd").new()
		bench.name = "BenchDriver"
		get_tree().root.add_child.call_deferred(bench)
	if "--play-bench" in OS.get_cmdline_user_args():
		var play_bench := preload("res://tools/play_bench.gd").new()
		play_bench.name = "PlayBenchDriver"
		get_tree().root.add_child.call_deferred(play_bench)
	if "--hud-smoke" in OS.get_cmdline_user_args():
		var smoke := preload("res://tools/hud_smoke.gd").new()
		smoke.name = "HudSmokeDriver"
		get_tree().root.add_child.call_deferred(smoke)
	if "--blade-terrain-check" in OS.get_cmdline_user_args():
		var btc := preload("res://tools/blade_terrain_check.gd").new()
		btc.name = "BladeTerrainCheckDriver"
		get_tree().root.add_child.call_deferred(btc)
	if "--repro" in OS.get_cmdline_user_args():
		var repro = load("res://tools/repro.gd").new()
		repro.name = "ReproDriver"
		get_tree().root.add_child.call_deferred(repro)
	if "--repro-stab" in OS.get_cmdline_user_args():
		var repro_stab = load("res://tools/repro_stab.gd").new()
		repro_stab.name = "ReproStab"
		get_tree().root.add_child.call_deferred(repro_stab)
	if "--repro3" in OS.get_cmdline_user_args():
		var repro3 = load("res://tools/repro3.gd").new()
		repro3.name = "Repro3"
		get_tree().root.add_child.call_deferred(repro3)
	if "--repro2" in OS.get_cmdline_user_args():
		var repro2 = load("res://tools/repro2.gd").new()
		repro2.name = "Repro2"
		get_tree().root.add_child.call_deferred(repro2)
	if "--verify-body" in OS.get_cmdline_user_args():
		var verifier = load("res://tools/verify_body_parts.gd").new()
		verifier.name = "VerifyBodyDriver"
		get_tree().root.add_child.call_deferred(verifier)
	var user_args := OS.get_cmdline_user_args()
	var want_capture := "--rooftop-capture" in user_args
	if not want_capture:
		for a in user_args:
			if a.begins_with("--rooftop-preview="):
				want_capture = true
				break
	if want_capture and get_tree().root.get_node_or_null("RooftopCaptureDriver") == null:
		var cap = load("res://tools/rooftop_capture.gd").new()
		cap.name = "RooftopCaptureDriver"
		get_tree().root.add_child.call_deferred(cap)
	if "--rooftop-autotest" in OS.get_cmdline_user_args() \
			and "--rooftop-capture" not in OS.get_cmdline_user_args():
		var at_index := Catalog.index_for_id("rooftop_parkour")
		if at_index >= 0:
			TurnSession.open_level.call_deferred(at_index)
	var direct_test := false
	for flag in ["--rooftop-c-jump-test", "--rooftop-respawn-test", "--rooftop-city-audit", "--rooftop-collision-check"]:
		if flag in OS.get_cmdline_user_args():
			direct_test = true
	if direct_test and "--rooftop-capture" not in OS.get_cmdline_user_args():
		var dt_index := Catalog.index_for_id("rooftop_parkour")
		if dt_index >= 0:
			TurnSession.open_level.call_deferred(dt_index)
	if "--rooftop-jump-probe" in user_args \
			and get_tree().root.get_node_or_null("RooftopJumpProbeDriver") == null:
		var jp = load("res://tools/rooftop_jump_probe.gd").new()
		jp.name = "RooftopJumpProbeDriver"
		get_tree().root.add_child.call_deferred(jp)
	theme = Style.theme()
	ThemeDB.fallback_font = theme.default_font
	_selected = TurnSession.selected_level_index
	_show_page()
	_signal_startup_ready()
	if TurnSession.shader_prewarmer != null:
		if not TurnSession.shader_prewarmer.progress_changed.is_connected(_on_shader_progress):
			TurnSession.shader_prewarmer.progress_changed.connect(_on_shader_progress)
		_update_shader_status()


func _process(delta: float) -> void:
	_wheel_cooldown = maxf(0.0, _wheel_cooldown - delta)
	if _home_footage != null:
		_update_home_reel_shake()


func _signal_startup_ready() -> void:
	var ready_file := OS.get_environment("TURN_STARTUP_READY_FILE")
	if ready_file.is_empty():
		return
	OS.unset_environment("TURN_STARTUP_READY_FILE")
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
	var file := FileAccess.open(ready_file, FileAccess.WRITE)
	if file != null:
		file.store_8(1)


func _unhandled_input(event: InputEvent) -> void:
	if TurnSession.menu_page == TurnSession.MenuPage.HOME:
		if event.is_action_pressed("ui_up"):
			get_viewport().set_input_as_handled()
			_step_home_command(-1)
			return
		if event.is_action_pressed("ui_down"):
			get_viewport().set_input_as_handled()
			_step_home_command(1)
			return
		if event is InputEventMouseButton and event.pressed and _wheel_cooldown <= 0.0:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_wheel_cooldown = 0.22
				get_viewport().set_input_as_handled()
				_step_home_command(-1)
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_wheel_cooldown = 0.22
				get_viewport().set_input_as_handled()
				_step_home_command(1)
				return
	else:
		if _back != null and event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_back.pressed.emit()
			return
		if event.is_action_pressed("ui_left"):
			get_viewport().set_input_as_handled()
			_step_level(-1)
			return
		if event.is_action_pressed("ui_right"):
			get_viewport().set_input_as_handled()
			_step_level(1)
			return
		if event is InputEventMouseButton and event.pressed and _wheel_cooldown <= 0.0:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_wheel_cooldown = 0.14
				get_viewport().set_input_as_handled()
				_step_level(-1)
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_wheel_cooldown = 0.14
				get_viewport().set_input_as_handled()
				_step_level(1)
				return
		if event.is_action_pressed("ui_accept") and _enter != null and not _back.has_focus():
			get_viewport().set_input_as_handled()
			_enter_level()
			return


func _show_page() -> void:
	if is_instance_valid(_page):
		remove_child(_page)
		_page.queue_free()
	_page = Control.new()
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_page)
	_back = null
	_status = null
	_picture = null
	_home_reel = null
	_home_footage = null
	_carousel = null
	_bg_shards = null
	_sector_cards.clear()
	_cmd_ticks.clear()
	_cmd_transitioning = false
	if TurnSession.menu_page == TurnSession.MenuPage.HOME:
		_show_home()
	else:
		_show_catalog()


func _show_home() -> void:
	var play_reel := _add_home_backdrop()
	Style.add_metal_light(_page, false, 0.38, true)

	_commands.clear()
	var progress := TurnSession.progress
	var checkpoint := progress.resume_index()
	if checkpoint < 0 and progress.cleared_count() == Catalog.level_count():
		_commands.append({"label": "关卡选择", "sub": "全部关卡已通关", "action": _go.bind(TurnSession.MenuPage.LEVELS)})
	else:
		var caption := "继续游戏" if checkpoint >= 0 else "开始游戏"
		var sub: String = String(Catalog.get_entry(checkpoint)[0]) if checkpoint >= 0 else ""
		_commands.append({"label": caption, "sub": sub, "action": TurnSession.open_level.bind(maxi(checkpoint, 0))})
		_commands.append({"label": "关卡选择", "sub": "", "action": _go.bind(TurnSession.MenuPage.LEVELS)})
	_commands.append({"label": "设置", "sub": "", "action": TurnSession.open_home_settings})
	_commands.append({"label": "最小化", "sub": "", "action": TurnSession.minimize_window})
	_commands.append({"label": "退出游戏", "sub": "", "action": get_tree().quit})
	_cmd_index = clampi(_cmd_index, 0, _commands.size() - 1)

	var column := _inset(64, 52, 64, 62)

	var top_space := Control.new()
	top_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_space.size_flags_stretch_ratio = 0.65
	top_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top_space)

	var title_center := CenterContainer.new()
	title_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_center.add_child(Wordmark.new())
	column.add_child(title_center)

	var mid_space := Control.new()
	mid_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_space.size_flags_stretch_ratio = 1.0
	mid_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(mid_space)

	# Bottom single-slot shard command deck (1080p scale)
	var deck_center := CenterContainer.new()
	deck_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(deck_center)

	var deck_row := HBoxContainer.new()
	deck_row.alignment = BoxContainer.ALIGNMENT_CENTER
	deck_row.add_theme_constant_override("separation", 22)
	deck_center.add_child(deck_row)

	var nav_col := VBoxContainer.new()
	nav_col.alignment = BoxContainer.ALIGNMENT_CENTER
	nav_col.add_theme_constant_override("separation", 8)
	deck_row.add_child(nav_col)

	var up_btn := Style.button("▲", _step_home_command.bind(-1))
	up_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	up_btn.custom_minimum_size = Vector2(54, 44)
	up_btn.add_theme_font_size_override("font_size", 18)
	up_btn.add_theme_color_override("font_color", Style.FOCUS)
	nav_col.add_child(up_btn)

	var down_btn := Style.button("▼", _step_home_command.bind(1))
	down_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	down_btn.custom_minimum_size = Vector2(54, 44)
	down_btn.add_theme_font_size_override("font_size", 18)
	down_btn.add_theme_color_override("font_color", Style.FOCUS)
	nav_col.add_child(down_btn)

	_cmd_button = Style.button("", _execute_home_command)
	_cmd_button.custom_minimum_size = Vector2(520, 106)
	_cmd_button.add_theme_stylebox_override("normal", Style.primary_surface())
	deck_row.add_child(_cmd_button)

	var btn_content := VBoxContainer.new()
	btn_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn_content.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_content.add_theme_constant_override("separation", 4)
	_cmd_button.add_child(btn_content)

	_cmd_title_label = Style.label("", 36, Style.TEXT)
	_cmd_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn_content.add_child(_cmd_title_label)

	_cmd_sub_label = Style.label("", 19, Style.FOCUS)
	_cmd_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn_content.add_child(_cmd_sub_label)

	var tick_col := VBoxContainer.new()
	tick_col.alignment = BoxContainer.ALIGNMENT_CENTER
	tick_col.add_theme_constant_override("separation", 8)
	deck_row.add_child(tick_col)
	for i in _commands.size():
		var tick := ColorRect.new()
		tick.custom_minimum_size = Vector2(5, 16)
		tick.color = Color(0.82, 0.90, 1.0, 0.26)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick_col.add_child(tick)
		_cmd_ticks.append(tick)

	_shard_fx = _ShardEffect.new()
	_page.add_child(_shard_fx)

	_add_status(column)
	_refresh_home_command()
	_cmd_button.grab_focus()
	if not TurnSession.intro_played and IntroSplash.can_play():
		TurnSession.intro_played = true
		var splash := IntroSplash.new()
		splash.completed.connect(func() -> void:
			if is_instance_valid(_cmd_button):
				_cmd_button.grab_focus()
			if play_reel.is_valid():
				play_reel.call()
		)
		_page.add_child(splash)
	elif play_reel.is_valid():
		play_reel.call()


func _refresh_home_command() -> void:
	if _commands.is_empty():
		return
	var item := _commands[_cmd_index]
	_cmd_title_label.text = String(item["label"])
	var sub := String(item["sub"])
	_cmd_sub_label.text = sub
	_cmd_sub_label.visible = not sub.is_empty()
	for i in _cmd_ticks.size():
		var active := i == _cmd_index
		_cmd_ticks[i].custom_minimum_size = Vector2(5, 34 if active else 16)
		_cmd_ticks[i].color = Style.FOCUS if active else Color(0.82, 0.90, 1.0, 0.26)


func _step_home_command(direction: int) -> void:
	if _cmd_transitioning or _commands.size() <= 1:
		return
	var next_idx := posmod(_cmd_index + direction, _commands.size())
	_cmd_transitioning = true
	var rect := _cmd_button.get_global_rect()
	var tw := create_tween()
	tw.tween_property(_cmd_button, "modulate:a", 0.0, 0.09)
	_shard_fx.trigger(rect, direction, func() -> void:
		_cmd_index = next_idx
		_refresh_home_command()
		var tw_in := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw_in.tween_property(_cmd_button, "modulate:a", 1.0, 0.16)
		tw_in.tween_callback(func() -> void: _cmd_transitioning = false)
	)


func _execute_home_command() -> void:
	if _commands.is_empty():
		return
	var action: Callable = _commands[_cmd_index]["action"]
	if action.is_valid():
		action.call()


func _show_catalog() -> void:
	_picture = _make_picture(COVER, Vector2.ZERO)
	_page.add_child(_picture)
	_bg_shards = _BackdropShardTransition.new()
	_page.add_child(_bg_shards)

	var left_scrim := Style.shade(
		PackedColorArray([Color(0.024, 0.039, 0.086, 0.72), Color(0.024, 0.039, 0.086, 0.24), Color(0.024, 0.039, 0.086, 0.44)]),
		PackedFloat32Array([0.0, 0.52, 1.0]))
	left_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(left_scrim)

	var bottom_scrim := Style.shade(
		PackedColorArray([Color(0.024, 0.039, 0.086, 0.36), Color(0.024, 0.039, 0.086, 0.0), Color(0.024, 0.039, 0.086, 0.88)]),
		PackedFloat32Array([0.0, 0.34, 1.0]), Vector2.DOWN)
	bottom_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(bottom_scrim)

	Style.add_metal_light(_page, false, 0.34, true)

	var column := _inset(60, 48, 60, 44)

	# Top floating HUD bar matching HTML preview
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 24)
	column.add_child(top_bar)

	var left_info := VBoxContainer.new()
	left_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_info.add_theme_constant_override("separation", 14)
	top_bar.add_child(left_info)

	# Styled timeline pill
	_timeline_pill = PanelContainer.new()
	_timeline_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timeline_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_timeline_pill.add_theme_stylebox_override("panel", Style.surface(Color(0.047, 0.078, 0.145, 0.26), Color(Style.FOCUS, 0.42), Style.FOCUS))
	left_info.add_child(_timeline_pill)
	_timeline_label = Style.label("", 17, Style.FOCUS)
	_timeline_pill.add_child(_timeline_label)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 20)
	left_info.add_child(title_row)

	_index_label = Style.label("01", 68, Style.FOCUS)
	title_row.add_child(_index_label)

	_title = Style.label("", 68, Style.TEXT)
	title_row.add_child(_title)

	# Frosted hint box with left lavender accent stripe
	var hint_panel := PanelContainer.new()
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hint_panel.custom_minimum_size.x = 720
	hint_panel.add_theme_stylebox_override("panel", Style.surface(Color(0.04, 0.065, 0.125, 0.24), Color(Style.ACCENT_ALT, 0.36), Style.ACCENT_ALT))
	left_info.add_child(hint_panel)

	_description = Style.label("", 22, Color(0.92, 0.96, 1.0, 0.92))
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_panel.add_child(_description)

	var top_actions := HBoxContainer.new()
	top_actions.alignment = BoxContainer.ALIGNMENT_END
	top_actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_actions.add_theme_constant_override("separation", 14)
	top_bar.add_child(top_actions)

	_cleared_badge = PanelContainer.new()
	_cleared_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cleared_badge.add_theme_stylebox_override("panel", Style.surface(Color(0.07, 0.15, 0.25, 0.28), Color(Style.FOCUS, 0.55)))
	_cleared_badge.add_child(Style.label("已通关", 18, Style.FOCUS))
	_cleared_badge.visible = false
	top_actions.add_child(_cleared_badge)

	top_actions.add_child(Style.minimize_button(TurnSession.minimize_window))
	_back = Style.button("返回主菜单", _go.bind(TurnSession.MenuPage.HOME))
	_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back.custom_minimum_size = Vector2(188, 56)
	top_actions.add_child(_back)

	var middle_spacer := Control.new()
	middle_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(middle_spacer)

	# Bottom cinematic sector dock
	var dock := VBoxContainer.new()
	dock.add_theme_constant_override("separation", 16)
	column.add_child(dock)

	var controls_row := HBoxContainer.new()
	controls_row.add_theme_constant_override("separation", 12)
	dock.add_child(controls_row)

	var prev_btn := Style.button("◀", _step_level.bind(-1))
	prev_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	prev_btn.custom_minimum_size = Vector2(60, 56)
	prev_btn.add_theme_font_size_override("font_size", 20)
	prev_btn.add_theme_color_override("font_color", Style.FOCUS)
	controls_row.add_child(prev_btn)

	var next_btn := Style.button("▶", _step_level.bind(1))
	next_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	next_btn.custom_minimum_size = Vector2(60, 56)
	next_btn.add_theme_font_size_override("font_size", 20)
	next_btn.add_theme_color_override("font_color", Style.FOCUS)
	controls_row.add_child(next_btn)

	var ctrl_spacer := Control.new()
	ctrl_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls_row.add_child(ctrl_spacer)

	_enter = Style.button("进入关卡", _enter_level)
	_enter.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_enter.custom_minimum_size = Vector2(260, 68)
	_enter.add_theme_font_size_override("font_size", 26)
	_enter.add_theme_stylebox_override("normal", Style.active_surface())
	controls_row.add_child(_enter)

	# Centered sliding carousel rail (active card always centered, sides smoothly faded)
	_carousel = _CarouselRail.new()
	dock.add_child(_carousel)

	for index in Catalog.level_count():
		var card := _SectorCard.new(index, String(Catalog.get_entry(index)[0]), TurnSession.progress.is_cleared(index))
		card.selected.connect(func(idx: int) -> void: _select(idx, true))
		_carousel.add_card(card)
		_sector_cards.append(card)

	_add_status(column)
	_select(_selected, false)
	_carousel.set_target(_selected, true)
	_sector_cards[_selected].grab_focus()


func _step_level(direction: int) -> void:
	var next := posmod(_selected + direction, Catalog.level_count())
	_select(next, true, direction)
	if next >= 0 and next < _sector_cards.size():
		_sector_cards[next].grab_focus()


func _select(index: int, animate := true, direction := 0) -> void:
	if animate and index == _selected:
		return
	var prev_index := _selected
	var entry := Catalog.get_entry(index)
	_selected = index
	TurnSession.selected_level_index = index
	var lvl_id := Catalog.level_id(index)
	var orbit := lvl_id in ORBIT_IDS
	_index_label.text = "%02d" % (index + 1)
	_title.text = String(entry[0])
	_timeline_label.text = "ORBIT // 自由号轨道线" if orbit else "EARTH // 地面下城区"
	var pill_col := Style.ACCENT_ALT if orbit else Style.FOCUS
	_timeline_label.add_theme_color_override("font_color", pill_col)
	_timeline_pill.add_theme_stylebox_override("panel", Style.surface(Color(0.047, 0.078, 0.145, 0.26), Color(pill_col, 0.56), pill_col))
	_description.text = Catalog.play_hint(index)
	_cleared_badge.visible = TurnSession.progress.is_cleared(index)
	var next_tex := load("res://assets/ui/level_previews/%s.webp" % Catalog.preview_id(index)) as Texture2D
	if animate and _bg_shards != null and _picture.texture != null:
		var dir := direction if direction != 0 else (1 if index > prev_index else -1)
		_bg_shards.play(_picture.texture, next_tex, dir, func() -> void:
			_picture.texture = next_tex
		)
	else:
		_picture.texture = next_tex
	for i in _sector_cards.size():
		_sector_cards[i].set_active(i == index)
	if _carousel != null:
		_carousel.set_target(index, not animate)


func _enter_level() -> void:
	TurnSession.open_level(_selected)


func _add_home_backdrop() -> Callable:
	_page.add_child(_make_picture(COVER))

	var play_reel := Callable()
	if DisplayServer.get_name() != "headless" and ResourceLoader.exists(HOME_REEL_PATH, "VideoStream"):
		var stream := load(HOME_REEL_PATH) as VideoStream
		if stream != null:
			var reel := VideoStreamPlayer.new()
			reel.name = "LevelHighlights"
			reel.stream = stream
			reel.loop = true
			reel.volume_db = -80.0
			reel.hide()
			_page.add_child(reel)

			var footage := _make_picture(reel.get_video_texture())
			footage.name = "LevelHighlightsPicture"
			footage.modulate.a = 0.0
			_page.add_child(footage)
			_home_reel = reel
			_home_footage = footage
			play_reel = _play_home_reel.bind(reel, footage)

	var colors := PackedColorArray([
		Color(0.031, 0.047, 0.094, 0.44),
		Color(0.031, 0.047, 0.094, 0.18),
		Color(0.027, 0.039, 0.078, 0.78),
	])
	var overlay := Style.shade(colors, PackedFloat32Array([0.0, 0.44, 1.0]), Vector2.DOWN)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(overlay)
	return play_reel


func _play_home_reel(reel: VideoStreamPlayer, footage: TextureRect) -> void:
	reel.play()
	# Give the decoder render frames even if shader warmup delays the first ones.
	for _frame in 90:
		if not is_instance_valid(reel) or not reel.is_inside_tree() or not reel.is_playing():
			return
		if reel.stream_position > 0.08:
			footage.create_tween().tween_property(footage, "modulate:a", 1.0, 0.38)
			return
		await get_tree().process_frame
	if is_instance_valid(reel):
		reel.stop()


func _update_home_reel_shake() -> void:
	var position_s := _home_reel.stream_position
	var t := position_s - FOLD_REEL_FIRE
	var offset := Vector2.ZERO
	if _home_reel.is_playing() and t >= 0.0 and position_s < FOLD_REEL_RELEASE:
		var recoil := exp(-t * 7.8)
		var rumble := 1.0 - smoothstep(FOLD_REEL_RELEASE - FOLD_REEL_FIRE - 0.32,
			FOLD_REEL_RELEASE - FOLD_REEL_FIRE, t)
		offset.x = (15.5 * recoil + 3.1 * rumble) * cos(TAU * 8.1 * t)
		offset.y = (10.0 * recoil + 2.0 * rumble) * cos(TAU * 10.7 * t + 0.6)
	if _home_footage.offset_left == offset.x - PICTURE_OVERSCAN.x \
			and _home_footage.offset_top == offset.y - PICTURE_OVERSCAN.y:
		return
	_home_footage.offset_left = offset.x - PICTURE_OVERSCAN.x
	_home_footage.offset_top = offset.y - PICTURE_OVERSCAN.y
	_home_footage.offset_right = offset.x + PICTURE_OVERSCAN.x
	_home_footage.offset_bottom = offset.y + PICTURE_OVERSCAN.y


func _make_picture(texture: Texture2D, overscan := PICTURE_OVERSCAN) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picture.offset_left = -overscan.x
	picture.offset_top = -overscan.y
	picture.offset_right = overscan.x
	picture.offset_bottom = overscan.y
	return picture


func _inset(left: int, top: int, right: int, bottom: int) -> VBoxContainer:
	var inset := MarginContainer.new()
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inset.add_theme_constant_override("margin_left", left)
	inset.add_theme_constant_override("margin_top", top)
	inset.add_theme_constant_override("margin_right", right)
	inset.add_theme_constant_override("margin_bottom", bottom)
	_page.add_child(inset)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	inset.add_child(column)
	return column


func _go(page: int) -> void:
	TurnSession.menu_page = page
	_show_page()


func _add_status(parent: Container) -> void:
	_status = Style.label("", 18, Style.BLOCKED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = TurnSession.progress_save_failed
	if _status.visible:
		_status.text = "关卡进度暂未保存，请检查存储空间后重试。"
	parent.add_child(_status)


func show_load_error() -> void:
	_status.text = "载入失败，请重试。"
	_status.show()


func _on_shader_progress(_done: int, _total: int) -> void:
	_update_shader_status()


func _update_shader_status() -> void:
	if not is_instance_valid(_status) or TurnSession.shader_prewarmer == null:
		return
	if TurnSession.shader_prewarmer.is_running():
		var done := TurnSession.shader_prewarmer.compiled_count()
		var total := TurnSession.shader_prewarmer.total_count()
		var pct := int(round(TurnSession.shader_prewarmer.progress_ratio() * 100.0))
		_status.text = "正在后台预编译着色器 %d/%d (%d%%) · 可直接进入关卡" % [done, total, pct]
		_status.visible = true
	elif _status.text.begins_with("正在后台预编译着色器"):
		_status.text = ""
		_status.visible = false
