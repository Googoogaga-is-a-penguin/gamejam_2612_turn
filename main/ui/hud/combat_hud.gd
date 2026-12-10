extends CanvasLayer

const Style = preload("res://ui/turn_style.gd")
const Catalog = preload("res://core/level_catalog.gd")
const CommVisor = preload("res://ui/comm_visor.gd")
const RETICLE_COLOR := Color(0.88, 0.96, 1.0, 0.56)
const TRACK := Color(0.14, 0.20, 0.30, 0.32)
const ARC_TRACK := Color(0.68, 0.84, 1.0, 0.11)
const OBJECTIVE_TOP_GAP := 34.0
const OBJECTIVE_BOSS_GAP := 16.0
const OBJECTIVE_STACK_GAP := 8.0

var _canvas: Control
var _font: Font
var _state := ""
var _hint := ""
var _room_key := ""
var _level_name := ""
var _level_idx := 0
var _level_left := 0.0
var _alive := 0
var _total := 0
var _first_person := false
var _toast := ""
var _toast_color := Style.TEXT
var _toast_left := 0.0
var _tutorial := ""
var _tutorial_left := 0.0
var _guard_taught := false
var _shot_taught := false
var _boss := ""
var _boss_hp := 0.0
var _boss_max := 0.0
var _phase := ""
var _phase_fill := 0.0
var _phase_active := false
var _death: Control
var _death_restart_hint: Label
var _visor: CommVisor
var _visor_left := 0.0
var _objective := ""
var _objective_detail := ""
var _objective_reveal := 0.0
var _objective_target := 0.0
var _objective_text_t := 9.0
var _checkpoint_title := ""
var _checkpoint_detail := ""
var _checkpoint_left := 0.0
var _checkpoint_reveal := 0.0
var _checkpoint_target := 0.0
var _threats := PackedVector2Array()
var _guard_fill := 1.0
var _dash_fill := 1.0
var _last_hud_sig := 0


func _ready() -> void:
	layer = 40
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_hud)
	add_child(_canvas)
	_font = Style.theme().default_font
	visibility_changed.connect(_update_death_restart_hint)

	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	frame.offset_top = -250
	frame.offset_bottom = -70
	frame.add_theme_constant_override("margin_left", 37)
	frame.add_theme_constant_override("margin_right", 37)
	frame.theme = Style.theme()
	add_child(frame)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	frame.add_child(column)

	_visor = CommVisor.new()
	_fit_visor()
	get_viewport().size_changed.connect(_fit_visor)
	column.add_child(_visor)


func _fit_visor() -> void:
	if _visor != null and is_instance_valid(_visor):
		_visor.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func _process(delta: float) -> void:
	_level_left = maxf(0.0, _level_left - delta)
	_toast_left = maxf(0.0, _toast_left - delta)
	_tutorial_left = maxf(0.0, _tutorial_left - delta)
	_objective_text_t += delta
	_objective_reveal = move_toward(_objective_reveal, _objective_target, delta * 5.0)
	if _checkpoint_target > 0.5 and _checkpoint_left > 0.0:
		_checkpoint_left = maxf(0.0, _checkpoint_left - delta)
		if _checkpoint_left <= 0.0:
			_checkpoint_target = 0.0
	_checkpoint_reveal = move_toward(_checkpoint_reveal, _checkpoint_target, delta * 4.5)
	if _visor_left > 0.0:
		_visor_left = maxf(0.0, _visor_left - delta)
		if _visor_left <= 0.0 and _visor != null and is_instance_valid(_visor):
			_visor.hide_animated()
	var sig := hash([
		int(_level_left * 30.0), int(_toast_left * 30.0), int(_tutorial_left * 20.0),
		int(_objective_reveal * 60.0), int(minf(_objective_text_t, 0.3) * 60.0),
		int(_checkpoint_reveal * 60.0), int(_guard_fill * 64.0), int(_dash_fill * 64.0),
		_alive, _total, _first_person, _state, _hint, _boss, int(_boss_hp * 100.0),
		int(_boss_max * 100.0), _phase, _phase_active, int(_phase_fill * 64.0), _threats.size()
	])
	if sig != _last_hud_sig or _threats.size() > 0:
		_last_hud_sig = sig
		_canvas.queue_redraw()


func set_level(index: int) -> void:
	_level_idx = index
	_level_name = Catalog.get_entry(index)[0]
	_level_left = 2.0
	_toast_left = 0.0
	_tutorial_left = 0.0
	_visor_left = 0.0
	_objective = ""
	_objective_detail = ""
	_objective_reveal = 0.0
	_objective_target = 0.0
	_objective_text_t = 0.0
	_checkpoint_title = ""
	_checkpoint_detail = ""
	_checkpoint_left = 0.0
	_checkpoint_reveal = 0.0
	_checkpoint_target = 0.0
	_boss = ""
	_boss_hp = 0.0
	_boss_max = 0.0
	_phase = ""
	_phase_fill = 0.0
	_phase_active = false
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_immediate()
	_threats.clear()


func set_enemy_count(alive: int, total: int) -> void:
	_alive = alive
	_total = total


func set_state(value: String) -> void:
	_state = value


func set_hint(value: String) -> void:
	_hint = value


func set_room_key(value: String) -> void:
	_room_key = value


func set_first_person(enabled: bool) -> void:
	_first_person = enabled


func set_fp_mask(_enabled: bool) -> void:
	pass


func set_hud_visible(enabled: bool) -> void:
	visible = enabled


func show_cinematic_dialogue_only(enabled: bool) -> void:
	_canvas.visible = not enabled


func set_boss_health(title: String, amount: float, maximum: float) -> void:
	_boss = title
	_boss_hp = amount
	_boss_max = maximum


func set_boss_phase(title: String, value: String, progress: float, active: bool) -> void:
	_phase = "虚化中" if active and title != "转入虚化" else title
	if title == "虚化持续":
		_phase += "   " + value
	_phase_fill = progress
	_phase_active = active


func show_message(speaker: String, text: String, emergency := false, seconds := 6.0, cue := "ui_ping") -> void:
	if _visor == null or not is_instance_valid(_visor):
		return
	if text.strip_edges().is_empty():
		clear_message()
		return
	_visor.show_message(speaker if not speaker.strip_edges().is_empty() else "NOVA", text, emergency, cue)
	_visor_left = maxf(seconds, 0.6)


func clear_message() -> void:
	_visor_left = 0.0
	if _visor != null and is_instance_valid(_visor):
		_visor.hide_animated()


func set_objective(main_text: String, detail_text := "") -> void:
	var main := main_text.strip_edges()
	var detail := detail_text.strip_edges()
	if main.is_empty():
		clear_objective()
		return
	if main == _objective and detail == _objective_detail:
		return
	var main_changed := main != _objective
	_objective = main
	_objective_detail = detail
	if main_changed:
		# 只有主目标变化才重新播放淡入；距离等副行刷新不得引起整栏抖动
		_objective_text_t = 0.0
	_objective_target = 1.0


func clear_objective() -> void:
	if _objective.is_empty():
		return
	_objective = ""
	_objective_detail = ""
	_objective_target = 0.0


func show_checkpoint(title: String, detail_text := "", seconds := 3.0) -> void:
	var main := title.strip_edges()
	if main.is_empty():
		return
	_checkpoint_title = main
	_checkpoint_detail = detail_text.strip_edges()
	_checkpoint_left = maxf(seconds, 0.6)
	_checkpoint_reveal = 0.0
	_checkpoint_target = 1.0


func show_banner(title: String, subtitle: String, seconds: float) -> void:
	if (title.is_empty() and subtitle.is_empty()) or seconds <= 0.05:
		clear_message()
		return
	var speaker := title if (not title.is_empty() and not subtitle.is_empty()) else "NOVA"
	var body := subtitle if not subtitle.is_empty() else title
	var emergency := ("坠落" in title) or ("警报" in title) or ("危险" in title) or ("中断" in title)
	show_message(speaker, body, emergency, seconds)


func flash_block() -> void:
	_feedback("被格挡", Style.BLOCKED)
	if not _guard_taught:
		_guard_taught = true
		_tutorial = "移开视线，再出刀"
		_tutorial_left = 2.3


func flash_parry() -> void:
	_feedback("架住", Style.BATTLE_CUE)


func flash_reflect() -> void:
	_feedback("弹反", Style.BATTLE_CUE)


func flash_immune() -> void:
	_feedback("虚化免伤", Style.PHASE)


func _feedback(title: String, color: Color) -> void:
	_toast = title
	_toast_color = color
	_toast_left = 0.78


func flash_death(cause: String) -> void:
	if is_instance_valid(_death):
		return
	get_parent().call("_release_mouse")
	_death = Control.new()
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.mouse_filter = Control.MOUSE_FILTER_STOP
	_death.theme = Style.theme()
	add_child(_death)
	var tint := ColorRect.new()
	tint.color = Color(0.024, 0.036, 0.072, 0.60)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.add_child(tint)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_death.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Style.surface(Color(0.045, 0.068, 0.125, 0.34), Color(Style.DANGER, 0.56), Style.DANGER))
	center.add_child(card)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 480
	column.add_theme_constant_override("separation", 13)
	card.add_child(column)
	column.add_child(Style.label("行动中断", 58, Style.DANGER))
	if cause in ["你死了", "你被击中", ""]:
		cause = "阵亡"
	var prefix := "在又一条时间线上 Sivi" if cause.begins_with("死于") else "在又一条时间线上 Sivi "
	column.add_child(Style.label(prefix + cause, 23, Style.MUTED))
	_death_restart_hint = Style.label("", 20, Style.TEXT)
	column.add_child(_death_restart_hint)
	_update_death_restart_hint()


func _update_death_restart_hint() -> void:
	if not is_instance_valid(_death_restart_hint):
		return
	var key := TurnSession.binding_label("restart")
	_death_restart_hint.text = "在设置中绑定「重新开始本关」" if key == "—" else "按 %s 重生到新的时间线" % key


func clear_death() -> void:
	if is_instance_valid(_death):
		_death.hide()
		_death.queue_free()
		_death = null
		_death_restart_hint = null


func update_threats(enemies: Array, shots: Array, camera: Camera3D, player: Node) -> void:
	_guard_fill = player.guard_fill() if player != null and player.has_method("guard_fill") else 1.0
	_dash_fill = player.dash_fill() if player != null and player.has_method("dash_fill") else 1.0
	_threats.clear()
	if player == null or not player.alive or camera == null:
		return
	var capsule: Dictionary = player.capsule()
	var a: Vector3 = capsule["a"]
	var b: Vector3 = capsule["b"]
	for shot: Dictionary in shots:
		if not shot["alive"] or shot["spent"] or shot["owner"] != "enemy":
			continue
		var source: Vector3 = shot["pos"]
		var travel: Vector3 = shot["vel"] * 0.42
		if travel.dot((a + b) * 0.5 - source) <= 0.0 or travel.length_squared() < 0.0001:
			continue
		var nearest := Geometry3D.get_closest_points_between_segments(source, source + travel, a, b)
		if nearest[0].distance_squared_to(nearest[1]) > pow(float(capsule["r"]) + float(shot["radius"]), 2):
			continue
		_add_edge_threat(camera, source)
		if not _shot_taught and shot["kind"] == "arrow":
			_shot_taught = true
			var key := TurnSession.binding_label("parry")
			if key != "—":
				_tutorial = "%s  ·  弹反" % key
				_tutorial_left = 2.0
	for enemy: Node in enemies:
		if not is_instance_valid(enemy) or not enemy.alive or not enemy.has_method("hud_alert"):
			continue
		var at: Vector3 = enemy.center()
		if not _outside(camera, at) or not enemy.hud_alert(player):
			continue
		_add_edge_threat(camera, at)


func _outside(camera: Camera3D, at: Vector3) -> bool:
	return camera.is_position_behind(at) or not get_viewport().get_visible_rect().has_point(camera.unproject_position(at))


func _add_edge_threat(camera: Camera3D, at: Vector3) -> void:
	if not _outside(camera, at):
		return
	var direction: Vector2
	if camera.is_position_behind(at):
		var local := camera.to_local(at)
		direction = Vector2(signf(local.x), 0.0) if absf(local.x) > 0.1 else Vector2.DOWN
	else:
		direction = get_viewport().get_visible_rect().get_center().direction_to(camera.unproject_position(at))
	for other in _threats:
		if direction.dot(other) > 0.968:
			return
	_threats.append(direction)


func _draw_hud() -> void:
	if is_instance_valid(_death):
		return
	var size := _canvas.size
	if size.x < 10.0:
		return
	if _level_left > 0.0:
		var fade := clampf(_level_left / 0.52, 0.0, 1.0)
		var origin := Vector2(52, 72)
		var label_width := _font.get_string_size(_level_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
		var rect := Rect2(origin + Vector2(-24, -36), Vector2(label_width + 52, 50))
		_draw_chamfer_plate(rect, Color(Style.INK, 0.24 * fade), Color(Style.FOCUS, 0.34 * fade))
		_canvas.draw_rect(Rect2(rect.position.x, rect.position.y, 2.5, rect.size.y), Color(Style.FOCUS, 0.78 * fade))
		_text(_level_name, origin, 34, Color(Style.TEXT, 0.88 * fade))
	elif _total > 0 and (_boss_max <= 0.0 or _total > 1) and _alive > 0:
		var count_rect := Rect2(36, 34, 126, 42)
		_draw_chamfer_plate(count_rect, Color(Style.INK, 0.22), Color(Style.FOCUS, 0.28))
		_text("剩余 %d" % _alive, Vector2(52, 62), 22, Color(Style.MUTED, 0.86))
	if _boss_max > 0.0 and _boss != "":
		_draw_boss(size)
	_draw_objective(size)
	_draw_checkpoint(size)
	if _first_person:
		var c := size * 0.5
		_canvas.draw_circle(c, 1.6, RETICLE_COLOR)
		_canvas.draw_arc(c, 5.5, -0.42, 0.42, 6, Color(Style.ACCENT_ALT, 0.52), 1.1, true)
		_canvas.draw_arc(c, 5.5, PI - 0.42, PI + 0.42, 6, Color(Style.FOCUS, 0.52), 1.1, true)
		# 准星两侧分段半透明发光玻璃能量弧：左=格挡(天蓝)、右=冲刺(浅紫)
		var arc_center := c + Vector2(0, -26)
		_meter_arc(arc_center, PI, _guard_fill, Style.FOCUS)
		_meter_arc(arc_center, 0.0, _dash_fill, Style.ACCENT_ALT)
	for direction in _threats:
		_draw_edge(size, direction)
	if _toast_left > 0.0:
		# 下移战斗反馈提示（被格挡 / 弹反 / 虚化免伤），避免与准星能量弧重叠
		var y := size.y * 0.5 + 178.0
		_chip(_toast, Vector2(size.x * 0.5, y), 26, Color(_toast_color, minf(_toast_left * 4.5, 0.86)))
	var prompt := _hint
	if prompt.is_empty() and _tutorial_left > 0.0:
		prompt = _tutorial
	if not prompt.is_empty():
		var prompt_y := size.y - 54.0
		if _visor != null and is_instance_valid(_visor) and _visor.visible and _visor.modulate.a > 0.08:
			# 底部消息框展开时，操作提示整体抬到消息框上方，绝不重叠
			var visor_rect := _visor.get_global_rect()
			if visor_rect.position.y > size.y * 0.45:
				prompt_y = minf(prompt_y, visor_rect.position.y - 20.0)
		_chip(prompt, Vector2(size.x * 0.5, prompt_y), 23, Color(Style.TEXT, 0.86))
	if not _state.is_empty():
		_text(_state, Vector2(32, size.y - 24), 13, Color(Style.MUTED, 0.72))


func _draw_boss(size: Vector2) -> void:
	var width := minf(size.x * 0.48, 780.0)
	var center := size.x * 0.5
	var edge := center - width * 0.5
	var panel_rect := Rect2(edge - 24.0, 22.0, width + 48.0, 122.0 if not _phase.is_empty() else 84.0)
	_draw_chamfer_plate(panel_rect, Color(Style.INK, 0.22), Color(Style.ACCENT_ALT, 0.28))
	_text(_boss, Vector2(edge, 58.0), 28, Color(Style.TEXT, 0.88))
	_meter(Rect2(edge, 74.0, width, 9.0), _boss_hp / _boss_max, Color(Style.DANGER, 0.82))
	if not _phase.is_empty():
		var tint := Style.PHASE if _phase_active else Style.BATTLE_CUE
		_meter(Rect2(edge, 94.0, width, 5.0), _phase_fill, Color(tint, 0.82))
		_text(_phase, Vector2(edge, 126.0), 19, Color(tint, 0.84))


## 顶部区域起点：有 Boss 血条时让到血条下方，否则贴屏幕顶部（1080p / 720p 通用）。
func _top_stack_start() -> float:
	if _boss_max > 0.0 and not _boss.is_empty():
		var boss_bottom := 22.0 + (122.0 if not _phase.is_empty() else 84.0)
		return boss_bottom + OBJECTIVE_BOSS_GAP
	return OBJECTIVE_TOP_GAP


func _objective_top() -> float:
	return _top_stack_start()


func _objective_height() -> float:
	return 88.0 if not _objective_detail.is_empty() else 70.0


func _checkpoint_top() -> float:
	var top := _objective_top()
	if not _objective.is_empty() or _objective_reveal > 0.01:
		top += _objective_height() + OBJECTIVE_STACK_GAP
	return top


## 开放式悬浮目标栏：极淡羽化暗雾 + 宽字距标签 + 对称渐隐细线 +
## 亮白主目标 / 青色副行 + 青→紫渐隐光轨与两端开放式斜切短翼。无 Hz、无波形、无闭合边框。
func _draw_objective(size: Vector2) -> void:
	if _objective.is_empty() or _objective_reveal <= 0.003:
		return
	var eased := _objective_reveal * _objective_reveal * (3.0 - 2.0 * _objective_reveal)
	var fresh := smoothstep(0.0, 0.22, _objective_text_t)
	var alpha := eased * fresh
	if alpha <= 0.003:
		return
	var cx := size.x * 0.5
	var width := clampf(size.x * 0.52, 440.0, 900.0)
	var detail_on := not _objective_detail.is_empty()
	var y := _objective_top() + (1.0 - fresh) * -6.0
	_draw_feathered_fog(cx, width, y - 6.0, y + (74.0 if detail_on else 56.0), alpha)

	var label_y := y + 13.0
	var label_width := _draw_tracked_text(cx, label_y, "◈ 目标", 13, Color(Style.FOCUS, 0.90 * alpha), 5.0)
	var side_span := minf(width * 0.30, 220.0)
	_draw_fade_line(Vector2(cx - label_width * 0.5 - 14.0, label_y - 4.0),
		Vector2(cx - label_width * 0.5 - 14.0 - side_span, label_y - 4.0),
		Color(Style.FOCUS, 0.52 * alpha), 1.0)
	_draw_fade_line(Vector2(cx + label_width * 0.5 + 14.0, label_y - 4.0),
		Vector2(cx + label_width * 0.5 + 14.0 + side_span, label_y - 4.0),
		Color(Style.ACCENT_ALT, 0.52 * alpha), 1.0)

	_text_centered(_objective, cx, y + 44.0, 22, Color(Style.TEXT, 0.96 * alpha))
	if detail_on:
		_text_centered(_objective_detail, cx, y + 66.0, 15, Color(Style.FOCUS, 0.82 * alpha))
	_draw_signal_rail(cx, y + (80.0 if detail_on else 62.0), width * 0.42, alpha)


## 开放式悬浮存档点：中心切角菱形徽记 + CHECKPOINT 微标签 + 主/副标题 +
## 紫→青渐隐光轨，横向展开淡入、收拢淡出。无 Hz、无波形、无闭合边框。
func _draw_checkpoint(size: Vector2) -> void:
	if _checkpoint_title.is_empty() or _checkpoint_reveal <= 0.003:
		return
	var reveal := smoothstep(0.0, 1.0, _checkpoint_reveal)
	var alpha := reveal
	var cx := size.x * 0.5
	var top := _checkpoint_top()
	var detail_on := not _checkpoint_detail.is_empty()
	_draw_feathered_fog(cx, clampf(size.x * 0.42, 380.0, 720.0), top - 2.0,
		top + (100.0 if detail_on else 82.0), alpha * 0.86)

	_draw_checkpoint_emblem(Vector2(cx, top + 13.0), lerpf(0.45, 1.0, reveal), alpha)
	_draw_tracked_text(cx, top + 46.0, "CHECKPOINT · 同步", 13,
		Color(Style.ACCENT_ALT, 0.88 * alpha), 3.0)
	_text_centered(_checkpoint_title, cx, top + 72.0, 20, Color(Style.TEXT, 0.95 * alpha))
	if detail_on:
		_text_centered(_checkpoint_detail, cx, top + 92.0, 15, Color(Style.FOCUS, 0.82 * alpha))
	_draw_signal_rail(cx, top + (101.0 if detail_on else 83.0),
		clampf(size.x * 0.24, 210.0, 420.0) * reveal, alpha, true)


func _draw_checkpoint_emblem(at: Vector2, emblem_scale: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		at + Vector2(0.0, -11.0) * emblem_scale,
		at + Vector2(7.0, -4.0) * emblem_scale,
		at + Vector2(11.0, 0.0) * emblem_scale,
		at + Vector2(7.0, 4.0) * emblem_scale,
		at + Vector2(0.0, 11.0) * emblem_scale,
		at + Vector2(-7.0, 4.0) * emblem_scale,
		at + Vector2(-11.0, 0.0) * emblem_scale,
		at + Vector2(-7.0, -4.0) * emblem_scale,
	])
	_canvas.draw_colored_polygon(pts, Color(Style.INK, 0.52 * alpha))
	var loop := PackedVector2Array(pts)
	loop.append(pts[0])
	_canvas.draw_polyline(loop, Color(Style.FOCUS, 0.62 * alpha), 1.2, true)
	var inner := PackedVector2Array([
		at + Vector2(0.0, -4.6) * emblem_scale,
		at + Vector2(4.6, 0.0) * emblem_scale,
		at + Vector2(0.0, 4.6) * emblem_scale,
		at + Vector2(-4.6, 0.0) * emblem_scale,
	])
	_canvas.draw_colored_polygon(inner, Color(Style.ACCENT_ALT, 0.82 * alpha))
	_canvas.draw_circle(at, 1.5 * emblem_scale, Color(0.95, 0.98, 1.0, 0.92 * alpha))


## 两端完全透明的羽化暗雾：用带顶点色的多边形实现横向渐隐，没有任何边框。
func _draw_feathered_fog(cx: float, width: float, top: float, bottom: float, alpha: float) -> void:
	var half := width * 0.5
	for layer in 2:
		var grow := float(layer) * 18.0
		var strength := (0.15 if layer == 0 else 0.07) * alpha
		var y0 := top - grow
		var y1 := bottom + grow
		# 拆成左右两段矩形，避免共线顶点导致多边形三角化失败；两端 alpha 严格为 0
		_draw_fog_band(cx - half - grow, cx, y0, y1, 0.0, strength)
		_draw_fog_band(cx, cx + half + grow, y0, y1, strength, 0.0)


func _draw_fog_band(x0: float, x1: float, y0: float, y1: float,
		left_alpha: float, right_alpha: float) -> void:
	if x1 - x0 <= 0.5 or y1 - y0 <= 0.5:
		return
	var points := PackedVector2Array([
		Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1),
	])
	var colors := PackedColorArray([
		Color(Style.INK, left_alpha), Color(Style.INK, right_alpha),
		Color(Style.INK, right_alpha), Color(Style.INK, left_alpha),
	])
	_canvas.draw_polygon(points, colors)


func _draw_tracked_text(cx: float, baseline: float, value: String, font_size: int,
		color: Color, tracking: float) -> float:
	var widths: Array[float] = []
	var total := 0.0
	for i in value.length():
		var glyph := value.substr(i, 1)
		var glyph_width := _font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		widths.append(glyph_width)
		total += glyph_width
	total += tracking * float(maxi(0, value.length() - 1))
	var x := cx - total * 0.5
	for i in value.length():
		_canvas.draw_string(_font, Vector2(x, baseline), value.substr(i, 1),
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
		x += widths[i] + tracking
	return total


func _draw_fade_line(from: Vector2, to: Vector2, color: Color, line_width: float) -> void:
	const STEPS := 8
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	pts.resize(STEPS * 2)
	cols.resize(STEPS)
	for i in STEPS:
		var t0 := float(i) / float(STEPS)
		var t1 := float(i + 1) / float(STEPS)
		var fade := 1.0 - (t0 + t1) * 0.5
		pts[i * 2 + 0] = from.lerp(to, t0)
		pts[i * 2 + 1] = from.lerp(to, t1)
		cols[i] = Color(color, color.a * fade)
	_canvas.draw_multiline_colors(pts, cols, line_width, false)


## 青→紫渐变信号光轨（多层辉光 + 两端渐隐），两端各接一对开放式斜切短翼。
func _draw_signal_rail(cx: float, y: float, half_length: float, alpha: float,
		reverse := false) -> void:
	if half_length <= 0.5:
		return
	var left := cx - half_length
	var right := cx + half_length
	const STEPS := 14
	var layers := [[6.0, 0.12], [1.4, 0.90]]
	for layer: Array in layers:
		var line_width := float(layer[0])
		var layer_alpha := float(layer[1]) * alpha
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		pts.resize(STEPS * 2)
		cols.resize(STEPS)
		for i in STEPS:
			var t0 := float(i) / float(STEPS)
			var t1 := float(i + 1) / float(STEPS)
			var edge := smoothstep(0.0, 0.18, t0) * smoothstep(0.0, 0.18, 1.0 - t0)
			var from_t := 1.0 - t0 if reverse else t0
			var to_t := 1.0 - t1 if reverse else t1
			var color := Style.FOCUS.lerp(Style.ACCENT_ALT, (from_t + to_t) * 0.5)
			pts[i * 2 + 0] = Vector2(lerpf(left, right, t0), y)
			pts[i * 2 + 1] = Vector2(lerpf(left, right, t1), y)
			cols[i] = Color(color, layer_alpha * edge)
		_canvas.draw_multiline_colors(pts, cols, line_width, false)
	var left_color := Color(Style.ACCENT_ALT if reverse else Style.FOCUS, 0.85 * alpha)
	var right_color := Color(Style.FOCUS if reverse else Style.ACCENT_ALT, 0.85 * alpha)
	_canvas.draw_line(Vector2(left, y), Vector2(left - 12.0, y + 8.0), left_color, 1.4, true)
	_canvas.draw_line(Vector2(left, y), Vector2(left - 6.0, y - 3.0),
		Color(left_color, left_color.a * 0.36), 1.0, true)
	_canvas.draw_line(Vector2(right, y), Vector2(right + 12.0, y + 8.0), right_color, 1.4, true)
	_canvas.draw_line(Vector2(right, y), Vector2(right + 6.0, y - 3.0),
		Color(right_color, right_color.a * 0.36), 1.0, true)


func _text_centered(value: String, cx: float, baseline: float, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var origin := Vector2(cx - width * 0.5, baseline)
	_canvas.draw_string(_font, origin + Vector2(1.0, 1.4), value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(Style.INK, 0.48 * color.a))
	_canvas.draw_string(_font, origin, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _meter_arc(center: Vector2, side: float, fill: float, color: Color) -> void:
	const SEGS := 16
	const SEG_SPAN := 0.150
	const SEG_GAP := 0.055
	const RADIUS := 112.0
	const WIDTH := 6.4
	var dir := 1.0 if side < 0.1 else -1.0
	var start := side - dir * PI * 0.5
	var lit := clampf(fill, 0.0, 1.0) * float(SEGS)
	var total := float(SEGS) * (SEG_SPAN + SEG_GAP)
	_canvas.draw_arc(center, RADIUS + WIDTH * 0.5 + 4.2,
		start - dir * 0.05, start + dir * total + dir * 0.05,
		56, Color(color, 0.13), 1.0, true)
	for q in 3:
		var a := start + dir * total * float(q) * 0.5
		var u := Vector2(cos(a), sin(a))
		_canvas.draw_line(center + u * (RADIUS + WIDTH * 0.5 + 6.5),
			center + u * (RADIUS + WIDTH * 0.5 + (11.5 if q != 1 else 9.0)),
			Color(color, 0.28), 1.2, true)
	for i in SEGS:
		var a0 := start + dir * float(i) * (SEG_SPAN + SEG_GAP)
		var a1 := a0 + dir * SEG_SPAN
		var lo := minf(a0, a1)
		var hi := maxf(a0, a1)
		var on := float(i) + 0.001 < lit
		if on:
			_canvas.draw_arc(center, RADIUS, lo, hi, 4, Color(color, 0.46), WIDTH, false)
			_canvas.draw_arc(center, RADIUS, lo, hi, 4, Color(0.92, 0.96, 1.0, 0.46), 1.1, false)
		else:
			_canvas.draw_arc(center, RADIUS, lo, hi, 4, ARC_TRACK, WIDTH - 1.8, false)
	var end_a := start + dir * lit * (SEG_SPAN + SEG_GAP)
	if lit > 0.05:
		var cap := center + Vector2(cos(end_a), sin(end_a)) * RADIUS
		_canvas.draw_circle(cap, WIDTH * 1.05, Color(color, 0.16))
		_canvas.draw_circle(cap, WIDTH * 0.52, Color(color, 0.40))
		_canvas.draw_circle(cap, WIDTH * 0.22, Color(0.92, 0.97, 1.0, 0.55))


func _meter(track: Rect2, fraction: float, color: Color) -> void:
	_canvas.draw_rect(track, TRACK)
	var fill := Rect2(track.position, Vector2(track.size.x * clampf(fraction, 0.0, 1.0), track.size.y))
	_canvas.draw_rect(fill, color)


func _draw_edge(size: Vector2, direction: Vector2) -> void:
	var bounds := size * 0.5 - Vector2(32, 112)
	var distance := minf(bounds.x / maxf(absf(direction.x), 0.001), bounds.y / maxf(absf(direction.y), 0.001))
	var pos := size * 0.5 + direction * distance
	var wing := direction.orthogonal() * 7.0
	var tail := pos - direction * 9.0
	var path := PackedVector2Array([tail - wing, pos, tail + wing])
	_canvas.draw_polyline(path, Color(Style.INK, 0.45), 4.5, true)
	_canvas.draw_polyline(path, Color(Style.DANGER, 0.86), 2.0, true)


func _draw_chamfer_plate(rect: Rect2, fill: Color, rim: Color) -> void:
	var slant := minf(9.0, rect.size.x * 0.12)
	var pts := PackedVector2Array([
		rect.position + Vector2(slant, 0.0),
		Vector2(rect.end.x, rect.position.y),
		rect.end - Vector2(slant, 0.0),
		Vector2(rect.position.x, rect.end.y),
	])
	_canvas.draw_colored_polygon(pts, fill)
	if rim.a > 0.0:
		var loop := PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]])
		_canvas.draw_polyline(loop, rim, 1.0, true)


func _chip(value: String, center: Vector2, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var origin := Vector2(center.x - width * 0.5, center.y)
	var rect := Rect2(origin + Vector2(-16, -font_size - 2), Vector2(width + 32, font_size + 12))
	_draw_chamfer_plate(rect, Color(Style.INK, 0.24 * color.a), Color(color, 0.34 * color.a))
	_canvas.draw_line(
		Vector2(rect.position.x + 8.0, rect.position.y + 3.0),
		Vector2(rect.position.x + 1.0, rect.end.y - 3.0),
		Color(color, 0.75 * color.a), 2.0, true)
	_canvas.draw_line(
		Vector2(rect.end.x - 1.0, rect.position.y + 3.0),
		Vector2(rect.end.x - 8.0, rect.end.y - 3.0),
		Color(Style.ACCENT_ALT, 0.65 * color.a), 2.0, true)
	_text(value, origin, font_size, color)


func _text(value: String, origin: Vector2, font_size: int, color: Color) -> void:
	_canvas.draw_string(_font, origin, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
