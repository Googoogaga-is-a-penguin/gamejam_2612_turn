extends CanvasLayer
## Translucent stylized operation-guide HUD for Level 1 (Cargo Hold 02).
##
## Act 1: W/A/S/D movement cluster, Spacebar jump, Shift dash, Mouse look.
##        Each symbol illuminates individually on player input.
## Act 2: Shown 1.0s after all Act 1 symbols have illuminated:
##        LMB / W+LMB Forward Slash, A+LMB Left Slash, S+LMB Back Slash,
##        D+LMB Right Slash, RMB Block/Parry, E Spin Slash (no Q heavy slash).
##        Emits `act2_completed` 1.0s after all Act 2 symbols illuminate to open the door.

signal act1_completed
signal act2_completed

const Style = preload("res://ui/turn_style.gd")

const ACT_TRANSITION_DELAY := 1.0
const MOUSE_LOOK_THRESHOLD_PX := 8.0
const CAMERA_LOOK_THRESHOLD_RAD := 0.015

const C_IDLE_FILL := Color(0.04, 0.07, 0.13, 0.34)
const C_IDLE_SKIRT := Color(0.02, 0.04, 0.08, 0.48)
const C_IDLE_RIM := Color(0.68, 0.84, 1.0, 0.48)
const C_IDLE_INK := Color(0.82, 0.91, 1.0, 0.86)

const C_LIT_FILL := Color(0.10, 0.46, 0.56, 0.48)
const C_LIT_SKIRT := Color(0.06, 0.28, 0.38, 0.58)
const C_LIT_RIM := Color(0.38, 0.98, 0.86, 0.94)
const C_LIT_INK := Color(0.92, 1.0, 0.98, 0.98)
const C_LIT_GLOW := Color(0.36, 0.96, 0.84, 0.24)

const C_HELD_FILL := Color(0.18, 0.62, 0.72, 0.62)
const C_LMB_PROMPT := Color(0.45, 0.82, 1.0, 0.42)
const C_RMB_PROMPT := Color(0.77, 0.64, 1.0, 0.42)

enum Phase { HIDDEN, ACT1, ACT1_WAIT, ACT2, ACT2_WAIT, FADING_OUT, COMPLETED }

var _canvas: Control
var _font: Font
var _phase: int = Phase.HIDDEN
var _fade := 0.0
var _wait_timer := 0.0
var _pulse_t := 0.0
var _gameplay_active := false
var _cam: Variant = null
var _has_prev_cam := false
var _prev_yaw := 0.0
var _prev_pitch := 0.0
var _mouse_accum := 0.0

var _act1 := {
	"w": false,
	"a": false,
	"s": false,
	"d": false,
	"space": false,
	"shift": false,
	"look": false,
}
var _act2 := {
	"lmb": false,
	"slash_left": false,
	"slash_right": false,
	"slash_back": false,
	"rmb": false,
	"e": false,
}
var _held := {
	"w": false,
	"a": false,
	"s": false,
	"d": false,
	"space": false,
	"shift": false,
	"look": false,
	"lmb": false,
	"slash_left": false,
	"slash_right": false,
	"slash_back": false,
	"rmb": false,
	"e": false,
}
var _look_hold_t := 0.0
var _last_sig := 0
var _prev_attack_down := false
var _attack_edge_handled := false
var _active_attack_slot := ""


func _ready() -> void:
	layer = 41
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_guide)
	add_child(_canvas)
	_font = Style.theme().default_font
	if _font == null:
		_font = ThemeDB.fallback_font
	hide()


func reset() -> void:
	_phase = Phase.HIDDEN
	_fade = 0.0
	_wait_timer = 0.0
	_mouse_accum = 0.0
	_look_hold_t = 0.0
	_has_prev_cam = false
	_prev_attack_down = false
	_attack_edge_handled = false
	_active_attack_slot = ""
	for k in _act1:
		_act1[k] = false
	for k in _act2:
		_act2[k] = false
	for k in _held:
		_held[k] = false
	hide()
	if _canvas != null:
		_canvas.queue_redraw()


func start_act1() -> void:
	reset()
	_phase = Phase.ACT1
	_fade = 0.0
	_sync_cam_baseline()
	show()
	if _canvas != null:
		_canvas.queue_redraw()


func skip_and_complete() -> void:
	for k in _act1:
		_act1[k] = true
	for k in _act2:
		_act2[k] = true
	for k in _held:
		_held[k] = false
	_wait_timer = 0.0
	_fade = 0.0
	_prev_attack_down = false
	_attack_edge_handled = false
	_active_attack_slot = ""
	_phase = Phase.COMPLETED
	hide()
	if _canvas != null:
		_canvas.queue_redraw()


func set_gameplay_context(camera: Variant, active: bool) -> void:
	_cam = camera
	if active and not _gameplay_active:
		_sync_cam_baseline()
	_gameplay_active = active
	var should_show := _phase != Phase.HIDDEN and _phase != Phase.COMPLETED and active
	visible = should_show


func get_phase_name() -> String:
	match _phase:
		Phase.ACT1: return "act1"
		Phase.ACT1_WAIT: return "act1_wait"
		Phase.ACT2: return "act2"
		Phase.ACT2_WAIT: return "act2_wait"
		Phase.FADING_OUT: return "fading_out"
		Phase.COMPLETED: return "completed"
		_: return "hidden"


func get_act1_state() -> Dictionary:
	return _act1.duplicate()


func get_act2_state() -> Dictionary:
	return _act2.duplicate()


func _sync_cam_baseline() -> void:
	if _cam != null and is_instance_valid(_cam):
		_prev_yaw = float(_cam.get("yaw"))
		_prev_pitch = float(_cam.get("pitch"))
		_has_prev_cam = true
	else:
		_has_prev_cam = false


func _input(event: InputEvent) -> void:
	if not _gameplay_active or get_tree().paused:
		return
	if _phase == Phase.ACT1 or _phase == Phase.ACT1_WAIT:
		if event is InputEventMouseMotion:
			var rel := (event as InputEventMouseMotion).relative
			if rel.length_squared() > 0.0:
				_mouse_accum += rel.length()
				_look_hold_t = 0.22
				if _mouse_accum >= MOUSE_LOOK_THRESHOLD_PX:
					_act1["look"] = true
	elif _phase == Phase.ACT2 or _phase == Phase.ACT2_WAIT:
		if _event_just_pressed(event, "attack_light", 0, MOUSE_BUTTON_LEFT):
			_classify_act2_attack()
			_prev_attack_down = true
			_attack_edge_handled = true
		if _event_just_pressed(event, "parry", 0, MOUSE_BUTTON_RIGHT):
			_act2["rmb"] = true
		if _event_just_pressed(event, "attack_spin", KEY_E, 0):
			_act2["e"] = true


func _process(delta: float) -> void:
	if _phase == Phase.HIDDEN or _phase == Phase.COMPLETED:
		return
	if not _gameplay_active or get_tree().paused:
		return

	_pulse_t += delta
	_look_hold_t = maxf(0.0, _look_hold_t - delta)
	_held["look"] = _look_hold_t > 0.0

	match _phase:
		Phase.ACT1:
			_fade = move_toward(_fade, 1.0, delta * 3.2)
			_poll_act1()
			if _all_true(_act1):
				_phase = Phase.ACT1_WAIT
				_wait_timer = ACT_TRANSITION_DELAY
		Phase.ACT1_WAIT:
			_fade = move_toward(_fade, 1.0, delta * 3.2)
			_poll_act1()
			_wait_timer -= delta
			if _wait_timer <= 0.0:
				_phase = Phase.ACT2
				_fade = 0.0
				_play_cue("ui_ping", 0.35)
				act1_completed.emit()
		Phase.ACT2:
			_fade = move_toward(_fade, 1.0, delta * 3.2)
			_poll_act2()
			if _all_true(_act2):
				_phase = Phase.ACT2_WAIT
				_wait_timer = ACT_TRANSITION_DELAY
		Phase.ACT2_WAIT:
			_fade = move_toward(_fade, 1.0, delta * 3.2)
			_poll_act2()
			_wait_timer -= delta
			if _wait_timer <= 0.0:
				_phase = Phase.FADING_OUT
				act2_completed.emit()
		Phase.FADING_OUT:
			_fade = move_toward(_fade, 0.0, delta * 2.4)
			if _fade <= 0.005:
				_phase = Phase.COMPLETED
				hide()
				return

	var sig := hash([_phase, int(_fade * 100.0), _act1.values(), _act2.values(), _held.values()])
	if sig != _last_sig or _phase in [Phase.ACT1, Phase.ACT1_WAIT, Phase.ACT2, Phase.ACT2_WAIT]:
		_last_sig = sig
		_canvas.queue_redraw()


func _poll_act1() -> void:
	_held["w"] = _action_held("move_forward", KEY_W)
	_held["a"] = _action_held("move_left", KEY_A)
	_held["s"] = _action_held("move_back", KEY_S)
	_held["d"] = _action_held("move_right", KEY_D)
	_held["space"] = _action_held("jump", KEY_SPACE)
	_held["shift"] = _action_held("dash", KEY_SHIFT)
	for k in ["w", "a", "s", "d", "space", "shift"]:
		if _held[k]:
			_act1[k] = true
	if _cam != null and is_instance_valid(_cam):
		var y := float(_cam.get("yaw"))
		var p := float(_cam.get("pitch"))
		if _has_prev_cam and (absf(y - _prev_yaw) > CAMERA_LOOK_THRESHOLD_RAD or absf(p - _prev_pitch) > CAMERA_LOOK_THRESHOLD_RAD):
			_act1["look"] = true
			_look_hold_t = 0.22
		_prev_yaw = y
		_prev_pitch = p
		_has_prev_cam = true
	if _action_held("cam_left", KEY_LEFT) or _action_held("cam_right", KEY_RIGHT):
		_act1["look"] = true
		_look_hold_t = 0.22


func _poll_act2() -> void:
	var attack_down := _action_held("attack_light", 0, MOUSE_BUTTON_LEFT)
	if attack_down and not _prev_attack_down and not _attack_edge_handled:
		_classify_act2_attack()
	_prev_attack_down = attack_down
	if not attack_down:
		_attack_edge_handled = false
		_active_attack_slot = ""
	for k in ["lmb", "slash_left", "slash_right", "slash_back"]:
		_held[k] = attack_down and _active_attack_slot == k

	_held["rmb"] = _action_held("parry", 0, MOUSE_BUTTON_RIGHT)
	_held["e"] = _action_held("attack_spin", KEY_E)
	if _held["rmb"]:
		_act2["rmb"] = true
	if _held["e"]:
		_act2["e"] = true


func _classify_act2_attack() -> void:
	var left_held := _action_pressed("move_left", KEY_A)
	var right_held := _action_pressed("move_right", KEY_D)
	var fwd_held := _action_pressed("move_forward", KEY_W)
	var back_held := _action_pressed("move_back", KEY_S)
	var mv_x := (1.0 if right_held else 0.0) - (1.0 if left_held else 0.0)
	var mv_y := (1.0 if back_held else 0.0) - (1.0 if fwd_held else 0.0)
	var slot := "lmb"
	if absf(mv_x) > 0.5 and absf(mv_x) >= absf(mv_y):
		slot = "slash_left" if mv_x < 0.0 else "slash_right"
	elif mv_y > 0.5:
		slot = "slash_back"
	_act2[slot] = true
	_active_attack_slot = slot
	_held[slot] = true


func _action_pressed(action: String, fallback_key: int = 0, fallback_mouse: int = 0) -> bool:
	if InputMap.has_action(action):
		if Input.is_action_pressed(action):
			return true
		if not InputMap.action_get_events(action).is_empty():
			return false
	if fallback_key != 0 and Input.is_key_pressed(fallback_key):
		return true
	if fallback_mouse != 0 and Input.is_mouse_button_pressed(fallback_mouse):
		return true
	return false


func _event_just_pressed(event: InputEvent, action: String, fallback_key: int = 0, fallback_mouse: int = 0) -> bool:
	if event == null:
		return false
	if InputMap.has_action(action):
		if event.is_action_pressed(action):
			return true
		if not InputMap.action_get_events(action).is_empty():
			return false
	if fallback_mouse != 0 and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		return mb.pressed and mb.button_index == fallback_mouse
	if fallback_key != 0 and event is InputEventKey:
		var kb := event as InputEventKey
		return kb.pressed and not kb.echo and (kb.keycode == fallback_key or kb.physical_keycode == fallback_key)
	return false


func _action_held(action: String, fallback_key: int = 0, fallback_mouse: int = 0) -> bool:
	if InputMap.has_action(action):
		if Input.is_action_pressed(action) or Input.is_action_just_pressed(action):
			return true
		if not InputMap.action_get_events(action).is_empty():
			return false
	if fallback_key != 0 and Input.is_key_pressed(fallback_key):
		return true
	if fallback_mouse != 0 and Input.is_mouse_button_pressed(fallback_mouse):
		return true
	return false


func _all_true(dict: Dictionary) -> bool:
	for v in dict.values():
		if not bool(v):
			return false
	return true


func _play_cue(cue: String, gain: float) -> void:
	var sess := get_node_or_null("/root/TurnSession")
	var snd: Node = sess.call("sound_service") if sess != null and sess.has_method("sound_service") else null
	if snd == null:
		snd = get_node_or_null("/root/Snd")
	if snd != null and snd.has_method("play_2d"):
		snd.call("play_2d", cue, {"gain": gain})


func _binding_caption(action: String, fallback: String) -> String:
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null and sess.has_method("binding_label"):
		var label := String(sess.call("binding_label", action))
		if not label.is_empty() and label != "—":
			return label
	return fallback


# ------------------------------------------------------------------ Drawing

func _draw_guide() -> void:
	var vp := _canvas.size
	if vp.x < 320.0 or vp.y < 240.0 or _fade <= 0.005:
		return
	var alpha := clampf(_fade, 0.0, 1.0) * 0.94
	var ui_scale := clampf(minf(vp.x / 1600.0, vp.y / 900.0), 0.72, 1.15)
	if _phase == Phase.ACT1 or _phase == Phase.ACT1_WAIT:
		_draw_act1(vp, ui_scale, alpha)
	else:
		_draw_act2(vp, ui_scale, alpha)


func _draw_act1(vp: Vector2, s: float, alpha: float) -> void:
	var panel_w := 680.0 * s
	var panel_h := 162.0 * s
	var cx := vp.x * 0.5
	var bottom_y := vp.y - 40.0 * s
	var panel := Rect2(cx - panel_w * 0.5, bottom_y - panel_h, panel_w, panel_h)
	_draw_backdrop(panel, "◈ 训练协议 · 01 // 义体适应", alpha, s)

	var content_y := panel.position.y + 38.0 * s
	var col_x := [
		cx - 228.0 * s,
		cx - 48.0 * s,
		cx + 106.0 * s,
		cx + 242.0 * s,
	]

	# 1) WASD cluster
	var kw := 38.0 * s
	var kh := 32.0 * s
	var gap := 5.0 * s
	var wasd_cx: float = col_x[0]
	var w_rect := Rect2(wasd_cx - kw * 0.5, content_y, kw, kh)
	var a_rect := Rect2(wasd_cx - kw * 1.5 - gap, content_y + kh + gap, kw, kh)
	var s_rect := Rect2(wasd_cx - kw * 0.5, content_y + kh + gap, kw, kh)
	var d_rect := Rect2(wasd_cx + kw * 0.5 + gap, content_y + kh + gap, kw, kh)
	_draw_keycap(w_rect, _short_key("move_forward", "W"), bool(_act1["w"]), bool(_held["w"]), "", alpha, s)
	_draw_keycap(a_rect, _short_key("move_left", "A"), bool(_act1["a"]), bool(_held["a"]), "", alpha, s)
	_draw_keycap(s_rect, _short_key("move_back", "S"), bool(_act1["s"]), bool(_held["s"]), "", alpha, s)
	_draw_keycap(d_rect, _short_key("move_right", "D"), bool(_act1["d"]), bool(_held["d"]), "", alpha, s)
	var wasd_done := bool(_act1["w"]) and bool(_act1["a"]) and bool(_act1["s"]) and bool(_act1["d"])
	_draw_caption(wasd_cx, panel.end.y - 16.0 * s, "移动", wasd_done, alpha, s)

	# 2) Spacebar (Jump)
	var space_w := 124.0 * s
	var space_h := 40.0 * s
	var space_rect := Rect2(col_x[1] - space_w * 0.5, content_y + 18.0 * s, space_w, space_h)
	_draw_keycap(space_rect, "SPACE", bool(_act1["space"]), bool(_held["space"]), "space", alpha, s)
	_draw_caption(col_x[1], panel.end.y - 16.0 * s, "跳跃", bool(_act1["space"]), alpha, s)

	# 3) Shift (Dash)
	var shift_w := 104.0 * s
	var shift_h := 40.0 * s
	var shift_rect := Rect2(col_x[2] - shift_w * 0.5, content_y + 18.0 * s, shift_w, shift_h)
	_draw_keycap(shift_rect, "SHIFT", bool(_act1["shift"]), bool(_held["shift"]), "shift", alpha, s)
	_draw_caption(col_x[2], panel.end.y - 16.0 * s, "冲刺", bool(_act1["shift"]), alpha, s)

	# 4) Mouse Look
	var mouse_center := Vector2(col_x[3], content_y + 36.0 * s)
	_draw_mouse_icon(mouse_center, s, "look", bool(_act1["look"]), bool(_held["look"]), alpha)
	_draw_caption(col_x[3], panel.end.y - 16.0 * s, "视角", bool(_act1["look"]), alpha, s)


func _draw_act2(vp: Vector2, s: float, alpha: float) -> void:
	var panel_w := 920.0 * s
	var panel_h := 172.0 * s
	var cx := vp.x * 0.5
	var bottom_y := vp.y - 40.0 * s
	var panel := Rect2(cx - panel_w * 0.5, bottom_y - panel_h, panel_w, panel_h)
	_draw_backdrop(panel, "◈ 训练协议 · 02 // 武器与弹反", alpha, s)

	var content_y := panel.position.y + 40.0 * s
	var icon_y := content_y + 38.0 * s
	var caption_y := panel.end.y - 18.0 * s
	var step_x := 146.0 * s
	var col_x := [
		cx - 2.5 * step_x,
		cx - 1.5 * step_x,
		cx - 0.5 * step_x,
		cx + 0.5 * step_x,
		cx + 1.5 * step_x,
		cx + 2.5 * step_x,
	]

	var lmb_key := _short_key("attack_light", "左键")
	var left_key := _short_key("move_left", "A")
	var back_key := _short_key("move_back", "S")
	var right_key := _short_key("move_right", "D")
	var rmb_key := _short_key("parry", "右键")
	var spin_key := _short_key("attack_spin", "E")
	var cap_fs := maxi(11, roundi(13.0 * s))

	# 1) LMB / W+LMB Forward Slash
	_draw_mouse_icon(Vector2(col_x[0], icon_y), s, "lmb", bool(_act2["lmb"]), bool(_held["lmb"]), alpha)
	_draw_caption(col_x[0], caption_y, "%s · 前斩" % lmb_key, bool(_act2["lmb"]), alpha, s, cap_fs)

	# 2) A + LMB Left Slash
	_draw_slash_combo_icon(Vector2(col_x[1], icon_y), s, left_key, bool(_act2["slash_left"]), bool(_held["slash_left"]), alpha)
	_draw_caption(col_x[1], caption_y, "%s+%s · 向左斩" % [left_key, lmb_key], bool(_act2["slash_left"]), alpha, s, cap_fs)

	# 3) S + LMB Back Slash
	_draw_slash_combo_icon(Vector2(col_x[2], icon_y), s, back_key, bool(_act2["slash_back"]), bool(_held["slash_back"]), alpha)
	_draw_caption(col_x[2], caption_y, "%s+%s · 向后斩" % [back_key, lmb_key], bool(_act2["slash_back"]), alpha, s, cap_fs)

	# 4) D + LMB Right Slash
	_draw_slash_combo_icon(Vector2(col_x[3], icon_y), s, right_key, bool(_act2["slash_right"]), bool(_held["slash_right"]), alpha)
	_draw_caption(col_x[3], caption_y, "%s+%s · 向右斩" % [right_key, lmb_key], bool(_act2["slash_right"]), alpha, s, cap_fs)

	# 5) RMB Block/Parry
	_draw_mouse_icon(Vector2(col_x[4], icon_y), s, "rmb", bool(_act2["rmb"]), bool(_held["rmb"]), alpha)
	_draw_caption(col_x[4], caption_y, "%s · 格挡 / 弹反" % rmb_key, bool(_act2["rmb"]), alpha, s, cap_fs)

	# 6) E Spin Slash
	var e_size := Vector2(54.0, 48.0) * s
	var e_rect := Rect2(Vector2(col_x[5], icon_y) - e_size * 0.5, e_size)
	_draw_keycap(e_rect, spin_key, bool(_act2["e"]), bool(_held["e"]), "", alpha, s)
	_draw_caption(col_x[5], caption_y, "%s · 回旋斩" % spin_key, bool(_act2["e"]), alpha, s, cap_fs)


func _short_key(action: String, fallback: String) -> String:
	var text := _binding_caption(action, fallback)
	match text:
		"鼠标左键":
			return "左键"
		"鼠标右键":
			return "右键"
		"鼠标中键":
			return "中键"
	return text if text.length() <= 6 else fallback


func _draw_slash_combo_icon(center: Vector2, s: float, key_text: String, lit: bool, held: bool, alpha: float) -> void:
	var key_size := Vector2(38.0, 38.0) * s
	var gap := 16.0 * s
	var mouse_scale := 0.78
	var mouse_w := 42.0 * s * mouse_scale
	var total_w := key_size.x + gap + mouse_w
	var left_x := center.x - total_w * 0.5

	var key_rect := Rect2(Vector2(left_x, center.y - key_size.y * 0.5 - 1.5 * s), key_size)
	_draw_keycap(key_rect, key_text, lit, held, "", alpha, s)

	var plus_x := left_x + key_size.x + gap * 0.5
	var plus_col := Color(C_LIT_INK if lit else C_IDLE_INK, (0.94 if lit else 0.78) * alpha)
	_draw_centered_str("+", Vector2(plus_x, center.y + 4.5 * s), maxi(11, roundi(14.0 * s)), plus_col)

	var mouse_center := Vector2(left_x + key_size.x + gap + mouse_w * 0.5, center.y)
	_draw_mouse_icon(mouse_center, s, "lmb", lit, held, alpha, mouse_scale)


func _draw_backdrop(rect: Rect2, title: String, alpha: float, s: float) -> void:
	var slant := 14.0 * s
	var pts := PackedVector2Array([
		rect.position + Vector2(slant, 0.0),
		Vector2(rect.end.x - 2.0, rect.position.y),
		rect.end - Vector2(slant, 0.0),
		Vector2(rect.position.x + 2.0, rect.end.y),
	])
	var upper := Color(Style.INK.r * 1.15, Style.INK.g * 1.22, Style.INK.b * 1.35, 0.34 * alpha)
	var lower := Color(Style.INK.r, Style.INK.g, Style.INK.b + 0.03, 0.44 * alpha)
	_canvas.draw_polygon(pts, PackedColorArray([upper, upper, lower, lower]))

	# Rim + top glass glint
	var rim_c := Color(Style.FOCUS, 0.36 * alpha)
	var rim_v := Color(Style.ACCENT_ALT, 0.30 * alpha)
	_canvas.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), rim_c, 1.2, true)
	_canvas.draw_line(pts[0] + Vector2(4.0, 1.5), pts[1] + Vector2(-4.0, 1.5),
		Color(0.90, 0.97, 1.0, 0.22 * alpha), 1.0, true)

	# Bottom signal rail (matching NeonPanel / CombatHud)
	var rail_a := pts[3] + Vector2(6.0, -1.5)
	var rail_b := pts[2] + Vector2(-8.0, -1.5)
	_canvas.draw_line(rail_a, rail_b, Color(Style.FOCUS, 0.22 * alpha), 5.0, true)
	_canvas.draw_line(rail_a, rail_a.lerp(rail_b, 0.55), Color(Style.FOCUS, 0.72 * alpha), 2.0, true)
	_canvas.draw_line(rail_a.lerp(rail_b, 0.55), rail_b, rim_v, 2.0, true)

	# Header label + side fade lines
	var cx := rect.get_center().x
	var label_y := rect.position.y + 22.0 * s
	var fs := maxi(11, roundi(13.0 * s))
	var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_canvas.draw_string(_font, Vector2(cx - tw * 0.5, label_y), title,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Style.FOCUS, 0.90 * alpha))
	var line_y := label_y - 4.0 * s
	_canvas.draw_line(Vector2(rect.position.x + 28.0 * s, line_y),
		Vector2(cx - tw * 0.5 - 12.0 * s, line_y), Color(Style.FOCUS, 0.30 * alpha), 1.0, true)
	_canvas.draw_line(Vector2(cx + tw * 0.5 + 12.0 * s, line_y),
		Vector2(rect.end.x - 28.0 * s, line_y), Color(Style.ACCENT_ALT, 0.30 * alpha), 1.0, true)


func _draw_keycap(rect: Rect2, text: String, lit: bool, held: bool, glyph: String, alpha: float, s: float) -> void:
	var c := clampf(6.0 * s, 3.0, 8.0)
	var skirt := 4.5 * s
	var outer := _chamfer_rect(rect, c)
	var skirt_rect := Rect2(rect.position + Vector2(0.0, skirt), rect.size)
	var skirt_pts := _chamfer_rect(skirt_rect, c)

	var fill := (C_HELD_FILL if held else C_LIT_FILL) if lit else C_IDLE_FILL
	var rim := C_LIT_RIM if lit else C_IDLE_RIM
	var ink := C_LIT_INK if lit else C_IDLE_INK
	var skirt_col := C_LIT_SKIRT if lit else C_IDLE_SKIRT
	fill.a *= alpha
	rim.a *= alpha
	ink.a *= alpha
	skirt_col.a *= alpha

	if lit:
		var glow_pts := _chamfer_rect(rect.grow(3.5 * s), c + 2.0 * s)
		_canvas.draw_colored_polygon(glow_pts, Color(C_LIT_GLOW, C_LIT_GLOW.a * alpha))

	# 3D tactile keycap skirt + top face
	_canvas.draw_colored_polygon(skirt_pts, skirt_col)
	_canvas.draw_colored_polygon(outer, fill)
	var inner := _chamfer_rect(rect.grow(-2.5 * s), maxf(2.0, c - 1.5))
	_canvas.draw_polyline(inner + PackedVector2Array([inner[0]]), Color(ink, 0.16 * alpha), 1.0, true)
	_canvas.draw_polyline(outer + PackedVector2Array([outer[0]]), rim, 1.5 if lit else 1.1, true)

	# Status corner dot
	_canvas.draw_circle(Vector2(rect.end.x - 6.5 * s, rect.position.y + 6.5 * s),
		2.0 * s, rim if lit else Color(rim, 0.25 * alpha))

	# Keycap symbol / text
	var center := rect.get_center()
	var fs := maxi(11, roundi(14.0 * s))
	if glyph == "space":
		# Classic spacebar bracket symbol + label
		var bw := 32.0 * s
		var by := center.y + 6.0 * s
		var bracket := PackedVector2Array([
			Vector2(center.x - bw * 0.5, by - 4.0 * s),
			Vector2(center.x - bw * 0.5, by),
			Vector2(center.x + bw * 0.5, by),
			Vector2(center.x + bw * 0.5, by - 4.0 * s),
		])
		_canvas.draw_polyline(bracket, ink, 1.8 * s, true)
		_draw_centered_str(text, Vector2(center.x, center.y - 1.0 * s), maxi(10, roundi(11.0 * s)), ink)
	elif glyph == "shift":
		# Classic Shift up-arrow glyph + label
		var ax := rect.position.x + 18.0 * s
		var ay := center.y
		var arrow := PackedVector2Array([
			Vector2(ax, ay - 7.0 * s),
			Vector2(ax + 6.5 * s, ay + 0.5 * s),
			Vector2(ax + 2.6 * s, ay + 0.5 * s),
			Vector2(ax + 2.6 * s, ay + 6.5 * s),
			Vector2(ax - 2.6 * s, ay + 6.5 * s),
			Vector2(ax - 2.6 * s, ay + 0.5 * s),
			Vector2(ax - 6.5 * s, ay + 0.5 * s),
		])
		_canvas.draw_polyline(arrow + PackedVector2Array([arrow[0]]), ink, 1.5 * s, true)
		_draw_centered_str(text, Vector2(center.x + 10.0 * s, center.y + 4.5 * s), maxi(10, roundi(12.0 * s)), ink)
	else:
		_draw_centered_str(text, Vector2(center.x, center.y + 5.0 * s), fs, ink)


func _draw_mouse_icon(center: Vector2, s: float, mode: String, lit: bool, held: bool, alpha: float, icon_scale: float = 1.0) -> void:
	var ms := s * icon_scale
	var w := 42.0 * ms
	var h := 62.0 * ms
	var hw := w * 0.5
	var hh := h * 0.5
	var body := PackedVector2Array([
		center + Vector2(-hw * 0.62, -hh),
		center + Vector2(hw * 0.62, -hh),
		center + Vector2(hw, -hh * 0.55),
		center + Vector2(hw, hh * 0.58),
		center + Vector2(hw * 0.62, hh),
		center + Vector2(-hw * 0.62, hh),
		center + Vector2(-hw, hh * 0.58),
		center + Vector2(-hw, -hh * 0.55),
	])

	var fill := (C_HELD_FILL if held else C_LIT_FILL) if lit else C_IDLE_FILL
	var rim := C_LIT_RIM if lit else C_IDLE_RIM
	var ink := C_LIT_INK if lit else C_IDLE_INK
	fill.a *= alpha
	rim.a *= alpha
	ink.a *= alpha

	if lit:
		_canvas.draw_circle(center, 34.0 * ms, Color(C_LIT_GLOW, C_LIT_GLOW.a * alpha))

	_canvas.draw_colored_polygon(body, fill)

	# Left / Right button zones
	var split_dy := -hh * 0.12
	var lmb_poly := PackedVector2Array([
		center + Vector2(-hw * 0.62, -hh),
		center + Vector2(-1.5 * ms, -hh),
		center + Vector2(-1.5 * ms, split_dy),
		center + Vector2(-hw, split_dy),
		center + Vector2(-hw, -hh * 0.55),
	])
	var rmb_poly := PackedVector2Array([
		center + Vector2(1.5 * ms, -hh),
		center + Vector2(hw * 0.62, -hh),
		center + Vector2(hw, -hh * 0.55),
		center + Vector2(hw, split_dy),
		center + Vector2(1.5 * ms, split_dy),
	])

	if mode == "lmb":
		var btn_col := Color(rim, (0.82 if lit else 0.45) * alpha)
		_canvas.draw_colored_polygon(lmb_poly, btn_col)
		# Click ripple arc at top-left
		var arc_r := (11.0 + sin(_pulse_t * 5.0) * 1.5) * ms
		_canvas.draw_arc(center + Vector2(-hw * 0.68, -hh * 0.78), arc_r, PI * 0.85, PI * 1.55, 8, Color(rim, 0.85 * alpha), 1.5 * ms, true)
	elif mode == "rmb":
		var btn_col := Color(rim if lit else Style.ACCENT_ALT, (0.82 if lit else 0.45) * alpha)
		_canvas.draw_colored_polygon(rmb_poly, btn_col)
		# Click ripple arc at top-right
		var arc_r := (11.0 + sin(_pulse_t * 5.0) * 1.5) * ms
		_canvas.draw_arc(center + Vector2(hw * 0.68, -hh * 0.78), arc_r, -PI * 0.55, PI * 0.15, 8, Color(rim if lit else Style.ACCENT_ALT, 0.85 * alpha), 1.5 * ms, true)
	elif mode == "look":
		# 4-way movement chevrons around mouse
		var chev_col := Color(rim if lit else ink, (0.95 if lit else 0.62) * alpha)
		var off_x := hw + 9.0 * ms
		var off_y := hh + 7.0 * ms
		_draw_chevron(center + Vector2(-off_x, 0.0), Vector2.LEFT, 4.5 * ms, chev_col)
		_draw_chevron(center + Vector2(off_x, 0.0), Vector2.RIGHT, 4.5 * ms, chev_col)
		_draw_chevron(center + Vector2(0.0, -off_y), Vector2.UP, 4.0 * ms, chev_col)
		_draw_chevron(center + Vector2(0.0, off_y), Vector2.DOWN, 4.0 * ms, chev_col)
		# Optical sensor glow inside palm area
		_canvas.draw_circle(center + Vector2(0.0, hh * 0.36), 4.0 * ms, Color(rim if lit else Style.FOCUS, (0.85 if lit else 0.35) * alpha))

	# Outer outline + button dividers + scroll wheel
	_canvas.draw_polyline(body + PackedVector2Array([body[0]]), rim, 1.6 if lit else 1.2, true)
	_canvas.draw_line(center + Vector2(-hw, split_dy), center + Vector2(hw, split_dy), Color(rim, 0.65 * alpha), 1.1 * ms, true)
	_canvas.draw_line(center + Vector2(0.0, -hh), center + Vector2(0.0, split_dy), Color(rim, 0.65 * alpha), 1.1 * ms, true)
	var wheel := Rect2(center + Vector2(-3.0 * ms, -hh * 0.75), Vector2(6.0 * ms, 14.0 * ms))
	_canvas.draw_rect(wheel, Color(Style.INK, 0.65 * alpha))
	_canvas.draw_rect(wheel, rim, false, 1.1 * ms)


func _draw_chevron(tip: Vector2, dir: Vector2, sz: float, col: Color) -> void:
	var perp := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array([
		tip - dir * sz + perp * sz,
		tip,
		tip - dir * sz - perp * sz,
	])
	_canvas.draw_polyline(pts, col, 1.6, true)


func _draw_caption(cx: float, baseline: float, text: String, lit: bool, alpha: float, s: float, fs_override: int = 0) -> void:
	var col := Color(C_LIT_INK if lit else Style.MUTED, (0.95 if lit else 0.80) * alpha)
	var fs := fs_override if fs_override > 0 else maxi(12, roundi(14.0 * s))
	_draw_centered_str(text, Vector2(cx, baseline), fs, col)


func _draw_centered_str(text: String, center_baseline: Vector2, fs: int, col: Color) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var origin := Vector2(center_baseline.x - w * 0.5, center_baseline.y)
	_canvas.draw_string(_font, origin + Vector2(1.0, 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Style.INK, 0.45 * col.a))
	_canvas.draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _chamfer_rect(rect: Rect2, c: float) -> PackedVector2Array:
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	return PackedVector2Array([
		Vector2(x0 + c, y0),
		Vector2(x1 - c, y0),
		Vector2(x1, y0 + c),
		Vector2(x1, y1 - c),
		Vector2(x1 - c, y1),
		Vector2(x0 + c, y1),
		Vector2(x0, y1 - c),
		Vector2(x0, y0 + c),
	])
