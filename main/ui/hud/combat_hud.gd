extends CanvasLayer

const Style = preload("res://ui/turn_style.gd")
const Catalog = preload("res://core/level_catalog.gd")
const RETICLE_COLOR := Color(0.88, 0.96, 1.0, 0.56)
const TRACK := Color(0.14, 0.20, 0.30, 0.32)
const ARC_TRACK := Color(0.68, 0.84, 1.0, 0.11)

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
var _mask := false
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
var _threats := PackedVector2Array()
var _guard_fill := 1.0
var _dash_fill := 1.0


func _ready() -> void:
	layer = 40
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_hud)
	add_child(_canvas)
	_font = Style.theme().default_font


func _process(delta: float) -> void:
	_level_left = maxf(0.0, _level_left - delta)
	_toast_left = maxf(0.0, _toast_left - delta)
	_tutorial_left = maxf(0.0, _tutorial_left - delta)
	_canvas.queue_redraw()


func set_level(index: int) -> void:
	_level_idx = index
	_level_name = Catalog.get_entry(index)[0]
	_level_left = 2.0
	_toast_left = 0.0
	_tutorial_left = 0.0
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


func set_fp_mask(enabled: bool) -> void:
	_mask = enabled


func set_hud_visible(enabled: bool) -> void:
	visible = enabled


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


func show_banner(title: String, subtitle: String, seconds: float) -> void:
	_toast = title if not title.is_empty() else subtitle
	_toast_color = Style.TEXT
	_toast_left = seconds if not _toast.is_empty() else 0.0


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
	column.add_child(Style.label("在又一条时间线上, Sivi " + cause, 23, Style.MUTED))
	var retry := Style.button("重试", _restart)
	retry.add_theme_stylebox_override("normal", Style.active_surface())
	column.add_child(retry)
	column.add_child(Style.button("返回关卡选择", TurnSession.return_to_menu))
	retry.grab_focus()


func _restart() -> void:
	get_parent().call_deferred("restart_level")


func clear_death() -> void:
	if is_instance_valid(_death):
		_death.hide()
		_death.queue_free()
		_death = null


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
	elif _total > 0 and _boss_max <= 0.0 and _alive > 0:
		var count_rect := Rect2(36, 34, 126, 42)
		_draw_chamfer_plate(count_rect, Color(Style.INK, 0.22), Color(Style.FOCUS, 0.28))
		_text("剩余 %d" % _alive, Vector2(52, 62), 22, Color(Style.MUTED, 0.86))
	if _boss_max > 0.0 and _boss != "":
		_draw_boss(size)
	if _first_person:
		var c := size * 0.5
		_canvas.draw_circle(c, 1.6, RETICLE_COLOR)
		_canvas.draw_arc(c, 5.5, -0.42, 0.42, 6, Color(Style.ACCENT_ALT, 0.52), 1.1, true)
		_canvas.draw_arc(c, 5.5, PI - 0.42, PI + 0.42, 6, Color(Style.FOCUS, 0.52), 1.1, true)
		# 准星两侧分段半透明发光玻璃能量弧：左=格挡(天蓝)、右=冲刺(浅紫)
		var arc_center := c + Vector2(0, -26)
		_meter_arc(arc_center, PI, _guard_fill, Style.FOCUS)
		_meter_arc(arc_center, 0.0, _dash_fill, Style.ACCENT_ALT)
	if _mask:
		var key := TurnSession.binding_label("fp_mask")
		var caption := "视野遮罩" if key == "—" else "视野遮罩  ·  " + key
		var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_text(caption, Vector2(size.x - 32 - width, 45), 14, Color(Style.MUTED, 0.78))
	for direction in _threats:
		_draw_edge(size, direction)
	if _toast_left > 0.0:
		# 下移战斗反馈提示（被格挡 / 弹反 / 虚化免伤），避免与准星能量弧重叠
		var y := size.y * 0.5 + 178.0
		_chip(_toast, Vector2(size.x * 0.5, y), 26, Color(_toast_color, minf(_toast_left * 4.5, 0.86)))
	var prompt := _hint
	if prompt.is_empty() and _tutorial_left > 0.0:
		prompt = _tutorial
	if prompt.is_empty() and _total == 0 and _room_key not in ["", "—"]:
		var next_action := "返回关卡选择" if _level_idx == Catalog.level_count() - 1 else "下一关"
		prompt = "%s  ·  %s" % [_room_key, next_action]
	if not prompt.is_empty():
		_chip(prompt, Vector2(size.x * 0.5, size.y - 54.0), 23, Color(Style.TEXT, 0.86))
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
			_canvas.draw_arc(center, RADIUS, lo, hi, 6, Color(color, 0.065), WIDTH + 9.0, true)
			_canvas.draw_arc(center, RADIUS, lo, hi, 6, Color(color, 0.18), WIDTH + 2.8, true)
			_canvas.draw_arc(center, RADIUS, lo, hi, 6, Color(color, 0.42), WIDTH, true)
			_canvas.draw_arc(center, RADIUS, lo, hi, 6, Color(0.92, 0.96, 1.0, 0.46), 1.1, true)
		else:
			_canvas.draw_arc(center, RADIUS, lo, hi, 6, ARC_TRACK, WIDTH - 1.8, true)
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
