extends Control

const Catalog = preload("res://core/level_catalog.gd")
const Style = preload("res://ui/turn_style.gd")
const Wordmark = preload("res://ui/menu/wordmark.gd")
const COVER = preload("res://assets/ui/level_previews/rain_plaza.webp")
const ORBIT_IDS := ["cargo_hold_02", "galleria", "panopticon", "galleria_height_test", "space_hull", "hangar"]

var _page: Control
var _status: Label
var _back: Button
var _picture: TextureRect
var _title: Label
var _index_label: Label
var _timeline_label: Label
var _cleared_badge: Label
var _description: Label
var _enter: Button
var _rows: Array[Button] = []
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
		# Outgoing shards dispersing
		for i in 36:
			var px := target_rect.position.x + rng.randf() * target_rect.size.x
			var py := target_rect.position.y + rng.randf() * target_rect.size.y
			var ang := atan2(py - center.y, px - center.x) + rng.randf_range(-0.45, 0.45)
			var spd := rng.randf_range(150.0, 320.0)
			var col := Style.FOCUS if i % 3 == 0 else (Style.ACCENT_ALT if i % 3 == 1 else Color("#dceeff"))
			_shards.append({
				"phase": 0,
				"pos": Vector2(px, py),
				"vel": Vector2(cos(ang) * spd, sin(ang) * spd - float(direction) * rng.randf_range(110.0, 190.0)),
				"rot": rng.randf() * TAU,
				"vrot": rng.randf_range(-10.0, 10.0),
				"size": rng.randf_range(5.0, 11.0),
				"col": col,
				"life": 1.0,
				"decay": rng.randf_range(2.2, 3.4),
			})
		# Incoming shards assembling
		for i in 40:
			var tx := target_rect.position.x + rng.randf() * target_rect.size.x
			var ty := target_rect.position.y + rng.randf() * target_rect.size.y
			var sx := tx + rng.randf_range(-150.0, 150.0)
			var sy := ty + float(direction) * rng.randf_range(65.0, 145.0) + rng.randf_range(-32.0, 32.0)
			var col := Style.FOCUS if i % 2 == 0 else Style.ACCENT_ALT
			_shards.append({
				"phase": 1,
				"start": Vector2(sx, sy),
				"target": Vector2(tx, ty),
				"t": -rng.randf_range(0.06, 0.22),
				"rot": rng.randf_range(-3.2, 3.2),
				"size": rng.randf_range(4.5, 10.0),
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
			draw_rect(Rect2(sx - 18.0, _box.position.y, 36.0, _box.size.y), Color(Style.FOCUS, 0.22 * glow))
			draw_line(Vector2(sx, _box.position.y), Vector2(sx, _box.end.y), Color(Style.TEXT, 0.65 * glow), 2.0, true)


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
	_rows.clear()
	_cmd_ticks.clear()
	_cmd_transitioning = false
	if TurnSession.menu_page == TurnSession.MenuPage.HOME:
		_show_home()
	else:
		_show_catalog()


func _show_home() -> void:
	_add_backdrop(true)
	Style.add_metal_light(_page, false, 0.20, true)

	_commands.clear()
	var progress := TurnSession.progress
	var checkpoint := progress.resume_index()
	if progress.cleared_count() == Catalog.level_count():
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

	var column := _inset(48, 36, 48, 42)

	var top_space := Control.new()
	top_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_space.size_flags_stretch_ratio = 0.65
	top_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top_space)

	# Centered TURN Wordmark
	var title_center := CenterContainer.new()
	title_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_center.add_child(Wordmark.new())
	column.add_child(title_center)

	var mid_space := Control.new()
	mid_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_space.size_flags_stretch_ratio = 1.0
	mid_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(mid_space)

	# Bottom single-slot shard command deck
	var deck_center := CenterContainer.new()
	deck_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(deck_center)

	var deck_row := HBoxContainer.new()
	deck_row.alignment = BoxContainer.ALIGNMENT_CENTER
	deck_row.add_theme_constant_override("separation", 16)
	deck_center.add_child(deck_row)

	var nav_col := VBoxContainer.new()
	nav_col.alignment = BoxContainer.ALIGNMENT_CENTER
	nav_col.add_theme_constant_override("separation", 6)
	deck_row.add_child(nav_col)

	var up_btn := Style.button("▲", _step_home_command.bind(-1))
	up_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	up_btn.custom_minimum_size = Vector2(38, 30)
	up_btn.add_theme_font_size_override("font_size", 12)
	up_btn.add_theme_color_override("font_color", Style.FOCUS)
	nav_col.add_child(up_btn)

	var down_btn := Style.button("▼", _step_home_command.bind(1))
	down_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	down_btn.custom_minimum_size = Vector2(38, 30)
	down_btn.add_theme_font_size_override("font_size", 12)
	down_btn.add_theme_color_override("font_color", Style.FOCUS)
	nav_col.add_child(down_btn)

	_cmd_button = Style.button("", _execute_home_command)
	_cmd_button.custom_minimum_size = Vector2(360, 74)
	_cmd_button.add_theme_stylebox_override("normal", Style.primary_surface())
	deck_row.add_child(_cmd_button)

	var btn_content := VBoxContainer.new()
	btn_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn_content.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_content.add_theme_constant_override("separation", 2)
	_cmd_button.add_child(btn_content)

	_cmd_title_label = Style.label("", 24, Style.TEXT)
	_cmd_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn_content.add_child(_cmd_title_label)

	_cmd_sub_label = Style.label("", 13, Style.FOCUS)
	_cmd_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn_content.add_child(_cmd_sub_label)

	var tick_col := VBoxContainer.new()
	tick_col.alignment = BoxContainer.ALIGNMENT_CENTER
	tick_col.add_theme_constant_override("separation", 6)
	deck_row.add_child(tick_col)
	for i in _commands.size():
		var tick := ColorRect.new()
		tick.custom_minimum_size = Vector2(3, 12)
		tick.color = Color(0.82, 0.90, 1.0, 0.24)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick_col.add_child(tick)
		_cmd_ticks.append(tick)

	_shard_fx = _ShardEffect.new()
	_page.add_child(_shard_fx)

	_add_status(column)
	_refresh_home_command()
	_cmd_button.grab_focus()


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
		_cmd_ticks[i].custom_minimum_size = Vector2(3, 22 if active else 11)
		_cmd_ticks[i].color = Style.FOCUS if active else Color(0.82, 0.90, 1.0, 0.24)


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
	# Full-viewport live level screenshot backdrop
	_picture = _make_picture(COVER)
	_page.add_child(_picture)

	var left_scrim := Style.shade(
		PackedColorArray([Color(0.024, 0.039, 0.086, 0.72), Color(0.024, 0.039, 0.086, 0.24), Color(0.024, 0.039, 0.086, 0.44)]),
		PackedFloat32Array([0.0, 0.52, 1.0]))
	left_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(left_scrim)

	var bottom_scrim := Style.shade(
		PackedColorArray([Color(0.024, 0.039, 0.086, 0.36), Color(0.024, 0.039, 0.086, 0.0), Color(0.024, 0.039, 0.086, 0.86)]),
		PackedFloat32Array([0.0, 0.34, 1.0]), Vector2.DOWN)
	bottom_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(bottom_scrim)

	Style.add_metal_light(_page, false, 0.18, true)

	var column := _inset(44, 34, 44, 32)

	# Top floating HUD bar: left timeline + title + hint; right cleared badge + back
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 18)
	column.add_child(top_bar)

	var left_info := VBoxContainer.new()
	left_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_info.add_theme_constant_override("separation", 10)
	top_bar.add_child(left_info)

	_timeline_label = Style.label("", 13, Style.FOCUS)
	left_info.add_child(_timeline_label)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	left_info.add_child(title_row)

	_index_label = Style.label("01", 46, Style.FOCUS)
	title_row.add_child(_index_label)

	_title = Style.label("", 46, Style.TEXT)
	title_row.add_child(_title)

	var hint_panel := PanelContainer.new()
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hint_panel.custom_minimum_size.x = 460
	hint_panel.add_theme_stylebox_override("panel", Style.surface(Color(0.04, 0.065, 0.12, 0.24), Color(Style.ACCENT_ALT, 0.34)))
	left_info.add_child(hint_panel)

	_description = Style.label("", 16, Color(0.90, 0.94, 1.0, 0.90))
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_panel.add_child(_description)

	var top_actions := HBoxContainer.new()
	top_actions.alignment = BoxContainer.ALIGNMENT_END
	top_actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_actions.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_actions)

	_cleared_badge = Style.label("已通关", 14, Style.FOCUS)
	_cleared_badge.visible = false
	top_actions.add_child(_cleared_badge)

	top_actions.add_child(Style.minimize_button(TurnSession.minimize_window))
	_back = Style.button("返回主菜单", _go.bind(TurnSession.MenuPage.HOME))
	_back.custom_minimum_size.x = 148
	top_actions.add_child(_back)

	var middle_spacer := Control.new()
	middle_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(middle_spacer)

	# Bottom cinematic sector dock
	var dock := VBoxContainer.new()
	dock.add_theme_constant_override("separation", 12)
	column.add_child(dock)

	var controls_row := HBoxContainer.new()
	controls_row.add_theme_constant_override("separation", 10)
	dock.add_child(controls_row)

	var prev_btn := Style.button("◀", _step_level.bind(-1))
	prev_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	prev_btn.custom_minimum_size = Vector2(44, 42)
	prev_btn.add_theme_color_override("font_color", Style.FOCUS)
	controls_row.add_child(prev_btn)

	var next_btn := Style.button("▶", _step_level.bind(1))
	next_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	next_btn.custom_minimum_size = Vector2(44, 42)
	next_btn.add_theme_color_override("font_color", Style.FOCUS)
	controls_row.add_child(next_btn)

	var ctrl_spacer := Control.new()
	ctrl_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls_row.add_child(ctrl_spacer)

	_enter = Style.button("进入扇区", _enter_level)
	_enter.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_enter.custom_minimum_size = Vector2(188, 48)
	_enter.add_theme_font_size_override("font_size", 19)
	_enter.add_theme_stylebox_override("normal", Style.active_surface())
	controls_row.add_child(_enter)

	# Horizontal sector timeline rail
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 94
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	dock.add_child(scroll)

	var track := HBoxContainer.new()
	track.add_theme_constant_override("separation", 10)
	scroll.add_child(track)

	for index in Catalog.level_count():
		var cleared := TurnSession.progress.is_cleared(index)
		var caption := "%02d\n%s" % [index + 1, Catalog.get_entry(index)[0]]
		if cleared:
			caption += " ·"
		var node_btn := Style.button(caption)
		node_btn.custom_minimum_size = Vector2(158, 78)
		node_btn.add_theme_font_size_override("font_size", 15)
		node_btn.pressed.connect(func() -> void:
			if _selected == index:
				_enter_level()
			else:
				_select(index)
				node_btn.grab_focus()
		)
		node_btn.focus_entered.connect(_select.bind(index))
		track.add_child(node_btn)
		_rows.append(node_btn)

	_add_status(column)
	_select(_selected)
	_rows[_selected].grab_focus()


func _step_level(direction: int) -> void:
	var next := posmod(_selected + direction, Catalog.level_count())
	_select(next)
	if next >= 0 and next < _rows.size():
		_rows[next].grab_focus()


func _select(index: int) -> void:
	var entry := Catalog.get_entry(index)
	_selected = index
	TurnSession.selected_level_index = index
	var lvl_id := Catalog.level_id(index)
	var orbit := lvl_id in ORBIT_IDS
	_index_label.text = "%02d" % (index + 1)
	_title.text = entry[0]
	_timeline_label.text = "ORBIT // 自由号轨道线" if orbit else "EARTH // 地面下城区"
	_timeline_label.add_theme_color_override("font_color", Style.ACCENT_ALT if orbit else Style.FOCUS)
	_description.text = Catalog.play_hint(index)
	_cleared_badge.visible = TurnSession.progress.is_cleared(index)
	_picture.texture = load("res://assets/ui/level_previews/%s.webp" % Catalog.preview_id(index))
	for i in _rows.size():
		var active := i == index
		_rows[i].add_theme_stylebox_override("normal", Style.active_surface() if active else Style.surface())
		_rows[i].modulate.a = 1.0 if active else 0.72


func _enter_level() -> void:
	TurnSession.open_level(_selected)


func _add_backdrop(home: bool) -> void:
	var picture := _make_picture(COVER)
	_page.add_child(picture)
	var colors := PackedColorArray([
		Color(0.031, 0.047, 0.094, 0.44) if home else Color(0.028, 0.042, 0.086, 0.62),
		Color(0.031, 0.047, 0.094, 0.18) if home else Color(0.028, 0.042, 0.086, 0.48),
		Color(0.027, 0.039, 0.078, 0.78) if home else Color(0.027, 0.039, 0.078, 0.80),
	])
	var overlay := Style.shade(colors, PackedFloat32Array([0.0, 0.44, 1.0]), Vector2.DOWN)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(overlay)


func _make_picture(texture: Texture2D) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	column.add_theme_constant_override("separation", 16)
	inset.add_child(column)
	return column


func _go(page: int) -> void:
	TurnSession.menu_page = page
	_show_page()


func _add_status(parent: Container) -> void:
	_status = Style.label("", 15, Style.BLOCKED)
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
