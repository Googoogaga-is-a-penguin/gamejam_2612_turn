extends SceneTree
## Headless QA test for R4 / M6: Level 1 (cargo_hold2) Part 2 directional slash tutorial.
##
## Usage:
##   godot --headless --path main -s tools/cargo_tutorial_test.gd
##
## Verifies against SPEC.md Section 2b:
##   1. All 6 _act2 flags (lmb, slash_left, slash_right, slash_back, rmb, e) start false.
##   2. A+LMB marks ONLY slash_left (lmb == false).
##   3. D+LMB marks ONLY slash_right (lmb == false).
##   4. S+LMB marks ONLY slash_back (lmb == false).
##   5. Neutral LMB (and W+LMB on isolated HUD check) marks lmb.
##   6. RMB marks rmb, E marks e.
##   7. act2_completed does NOT emit until all 6 are true, and DOES emit after
##      ACT_TRANSITION_DELAY (1.0 s) once all 6 complete, opening cargo_hold2's threshold door.

var _fails := 0
var _act2_emitted := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(60.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[cargo-tutorial] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[cargo-tutorial] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		_fails += 1


func _release_all_inputs() -> void:
	for act in ["move_forward", "move_left", "move_back", "move_right",
			"jump", "dash", "attack_light", "parry", "attack_spin"]:
		if InputMap.has_action(act):
			Input.action_release(act)
	for kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE, KEY_SHIFT, KEY_E]:
		var ev := InputEventKey.new()
		ev.keycode = kc
		ev.physical_keycode = kc
		ev.pressed = false
		Input.parse_input_event(ev)
	for mb in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var mev := InputEventMouseButton.new()
		mev.button_index = mb
		mev.pressed = false
		Input.parse_input_event(mev)


func _press_action_and_key(action: String, keycode: int) -> void:
	if InputMap.has_action(action):
		Input.action_press(action)
	if keycode != 0:
		var ev := InputEventKey.new()
		ev.keycode = keycode
		ev.physical_keycode = keycode
		ev.pressed = true
		Input.parse_input_event(ev)


func _release_action_and_key(action: String, keycode: int) -> void:
	if InputMap.has_action(action):
		Input.action_release(action)
	if keycode != 0:
		var ev := InputEventKey.new()
		ev.keycode = keycode
		ev.physical_keycode = keycode
		ev.pressed = false
		Input.parse_input_event(ev)


func _click_mouse(action: String, button_idx: int) -> void:
	if InputMap.has_action(action):
		Input.action_press(action)
	var mev := InputEventMouseButton.new()
	mev.button_index = button_idx
	mev.pressed = true
	Input.parse_input_event(mev)
	await process_frame
	await process_frame
	if InputMap.has_action(action):
		Input.action_release(action)
	var mev_up := InputEventMouseButton.new()
	mev_up.button_index = button_idx
	mev_up.pressed = false
	Input.parse_input_event(mev_up)
	await process_frame


func _on_act2_completed() -> void:
	_act2_emitted += 1


func _run() -> void:
	# 1. Open cargo_hold2 (level 0)
	_session().open_level(0)
	var w := 0
	while (_session().active_level_index() != 0 or current_scene == null or not is_instance_valid(current_scene) or current_scene.get("level") == null) and w < 600:
		await process_frame
		w += 1
	var level: Node = current_scene.get("level")
	var player: Node = current_scene.get("player")
	var cam: Node = current_scene.get("cam")
	var hud: Node = current_scene.get("hud")
	var thud: Node = current_scene.get("tutorial_hud")
	_note(is_instance_valid(level) and is_instance_valid(thud), "cargo_level_and_tutorial_hud_loaded",
		"level=%s thud=%s" % [str(level), str(thud)])
	if not is_instance_valid(level) or not is_instance_valid(thud):
		quit(1)
		return

	_session().set_game_param("rules.god_mode", true)

	# Skip opening cutscene and finish opening dialogue so Act 1 starts cleanly
	if level.has_method("skip_cinematic"):
		level.call("skip_cinematic")
	if is_instance_valid(hud) and hud.has_method("show"):
		hud.call("show")
	for _i in 6:
		await process_frame
	if level.has_method("on_opening_dialogue_finished"):
		level.call("on_opening_dialogue_finished")
	var t_act1 := Time.get_ticks_msec()
	while (str(thud.call("get_phase_name")) != "act1" or not bool(level.get("_tutorial_started"))) and Time.get_ticks_msec() - t_act1 < 2500:
		await process_frame
	if str(thud.call("get_phase_name")) != "act1":
		thud.call("start_act1")
		thud.call("set_gameplay_context", cam, true)
		await process_frame

	_note(str(thud.call("get_phase_name")) == "act1", "act1_started",
		"phase=%s active=%s hud_vis=%s" % [str(thud.call("get_phase_name")), str(thud.get("_gameplay_active")), str(hud.visible if hud != null else null)])
	_note(not bool(level.get("_threshold_opening")), "threshold_door_starts_closed",
		"opening=%s" % str(level.get("_threshold_opening")))

	# 2. Verify all 6 _act2 flags start false
	var st_init: Dictionary = thud.call("get_act2_state")
	var expected_keys := ["lmb", "slash_left", "slash_right", "slash_back", "rmb", "e"]
	var has_all_6 := true
	var all_false := true
	for k in expected_keys:
		if not st_init.has(k):
			has_all_6 = false
		elif bool(st_init[k]):
			all_false = false
	_note(has_all_6 and all_false and st_init.size() == 6, "act2_6_flags_start_false", "state=%s" % str(st_init))

	# 3. Complete Act 1 inputs and wait ACT_TRANSITION_DELAY (1.0 s) for Act 2
	_release_all_inputs()
	for pair in [["move_forward", KEY_W], ["move_left", KEY_A], ["move_back", KEY_S],
			["move_right", KEY_D], ["jump", KEY_SPACE], ["dash", KEY_SHIFT]]:
		_press_action_and_key(pair[0], int(pair[1]))
		await process_frame
		await process_frame
		_release_action_and_key(pair[0], int(pair[1]))
		await process_frame
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(24.0, 0.0)
	Input.parse_input_event(mm)
	await process_frame

	var t_wait0 := Time.get_ticks_msec()
	while str(thud.call("get_phase_name")) != "act2" and Time.get_ticks_msec() - t_wait0 < 3500:
		await process_frame
		# Keep player safely behind alarm trigger line (z >= 14) while testing HUD
		if player != null and player.get("rig") != null and player.rig.global_position.z < 14.0:
			player.rig.global_position.z = 16.0
	_note(str(thud.call("get_phase_name")) == "act2", "act1_transitions_to_act2",
		"phase=%s act1=%s active=%s" % [str(thud.call("get_phase_name")), str(thud.call("get_act1_state")), str(thud.get("_gameplay_active"))])
	if str(thud.call("get_phase_name")) != "act2":
		print("==== cargo_tutorial_test: FAIL (%d fails) ====" % _fails)
		quit(1)
		return

	_act2_emitted = 0
	if not thud.is_connected("act2_completed", _on_act2_completed):
		thud.connect("act2_completed", _on_act2_completed)

	# 4a. A + LMB marks ONLY slash_left (lmb == false)
	_release_all_inputs()
	_press_action_and_key("move_left", KEY_A)
	await process_frame
	await _click_mouse("attack_light", MOUSE_BUTTON_LEFT)
	_release_action_and_key("move_left", KEY_A)
	await process_frame
	var st_a: Dictionary = thud.call("get_act2_state")
	_note(bool(st_a.get("slash_left", false)) and not bool(st_a.get("lmb", true))
		and not bool(st_a.get("slash_right", true)) and not bool(st_a.get("slash_back", true))
		and _act2_emitted == 0 and not bool(level.get("_threshold_opening")),
		"a_plus_lmb_marks_only_slash_left", "state=%s emitted=%d" % [str(st_a), _act2_emitted])

	# 4b. D + LMB marks ONLY slash_right (lmb == false)
	_press_action_and_key("move_right", KEY_D)
	await process_frame
	await _click_mouse("attack_light", MOUSE_BUTTON_LEFT)
	_release_action_and_key("move_right", KEY_D)
	await process_frame
	var st_d: Dictionary = thud.call("get_act2_state")
	_note(bool(st_d.get("slash_right", false)) and not bool(st_d.get("lmb", true))
		and not bool(st_d.get("slash_back", true)) and _act2_emitted == 0,
		"d_plus_lmb_marks_only_slash_right", "state=%s emitted=%d" % [str(st_d), _act2_emitted])

	# 4c. S + LMB marks ONLY slash_back (lmb == false)
	_press_action_and_key("move_back", KEY_S)
	await process_frame
	await _click_mouse("attack_light", MOUSE_BUTTON_LEFT)
	_release_action_and_key("move_back", KEY_S)
	await process_frame
	var st_s: Dictionary = thud.call("get_act2_state")
	_note(bool(st_s.get("slash_back", false)) and not bool(st_s.get("lmb", true))
		and _act2_emitted == 0,
		"s_plus_lmb_marks_only_slash_back", "state=%s emitted=%d" % [str(st_s), _act2_emitted])

	# 4d. Neutral LMB marks lmb (still 4/6 -> no emit)
	await _click_mouse("attack_light", MOUSE_BUTTON_LEFT)
	await process_frame
	var st_lmb: Dictionary = thud.call("get_act2_state")
	_note(bool(st_lmb.get("lmb", false)) and _act2_emitted == 0 and not bool(level.get("_threshold_opening")),
		"neutral_lmb_marks_lmb", "state=%s emitted=%d" % [str(st_lmb), _act2_emitted])

	# 4e. RMB marks rmb (5/6 -> door still closed, no emit)
	await _click_mouse("parry", MOUSE_BUTTON_RIGHT)
	await process_frame
	var st_rmb: Dictionary = thud.call("get_act2_state")
	_note(bool(st_rmb.get("rmb", false)) and _act2_emitted == 0 and not bool(level.get("_threshold_opening")),
		"rmb_marks_rmb_still_locked", "state=%s emitted=%d" % [str(st_rmb), _act2_emitted])

	# 4f. E marks e (6/6 -> enters act2_wait, does NOT emit before ACT_TRANSITION_DELAY=1.0s)
	_press_action_and_key("attack_spin", KEY_E)
	await process_frame
	await process_frame
	_release_action_and_key("attack_spin", KEY_E)
	await process_frame
	var st_e: Dictionary = thud.call("get_act2_state")
	var phase_after_6 := str(thud.call("get_phase_name"))
	_note(bool(st_e.get("e", false)) and phase_after_6 == "act2_wait" and _act2_emitted == 0,
		"e_completes_6_enters_act2_wait", "phase=%s state=%s emitted=%d" % [phase_after_6, str(st_e), _act2_emitted])

	# 5. Wait ACT_TRANSITION_DELAY (1.0 s) and verify act2_completed emits + threshold door opens
	var t_delay0 := Time.get_ticks_msec()
	while _act2_emitted == 0 and Time.get_ticks_msec() - t_delay0 < 2500:
		await process_frame
	var elapsed_s := float(Time.get_ticks_msec() - t_delay0) / 1000.0
	await process_frame
	_note(_act2_emitted == 1 and elapsed_s >= 0.85, "act2_completed_emits_after_delay",
		"emitted=%d elapsed=%.2fs" % [_act2_emitted, elapsed_s])
	_note(bool(level.get("_threshold_opening")), "threshold_door_opens_on_complete",
		"opening=%s" % str(level.get("_threshold_opening")))

	# 6. Isolated TutorialGuideHud check for W+LMB -> lmb and reset()
	var TutorialGuideHudScript: Script = load("res://ui/hud/tutorial_guide_hud.gd")
	var iso: CanvasLayer = TutorialGuideHudScript.new()
	root.add_child(iso)
	iso.start_act1()
	iso.set_gameplay_context(null, true)
	# Drive to ACT2 via reset/skip or setting act1 inputs
	_release_all_inputs()
	for pair in [["move_forward", KEY_W], ["move_left", KEY_A], ["move_back", KEY_S],
			["move_right", KEY_D], ["jump", KEY_SPACE], ["dash", KEY_SHIFT]]:
		_press_action_and_key(pair[0], int(pair[1]))
		await process_frame
		await process_frame
		_release_action_and_key(pair[0], int(pair[1]))
		await process_frame
	var mm2 := InputEventMouseMotion.new()
	mm2.relative = Vector2(24.0, 0.0)
	Input.parse_input_event(mm2)
	var t_iso0 := Time.get_ticks_msec()
	while str(iso.call("get_phase_name")) != "act2" and Time.get_ticks_msec() - t_iso0 < 2500:
		await process_frame
	_press_action_and_key("move_forward", KEY_W)
	await process_frame
	await _click_mouse("attack_light", MOUSE_BUTTON_LEFT)
	_release_action_and_key("move_forward", KEY_W)
	await process_frame
	var st_w: Dictionary = iso.call("get_act2_state")
	_note(bool(st_w.get("lmb", false)) and not bool(st_w.get("slash_left", true))
		and not bool(st_w.get("slash_right", true)) and not bool(st_w.get("slash_back", true)),
		"w_plus_lmb_marks_only_lmb", "state=%s" % str(st_w))
	iso.call("reset")
	var st_rst: Dictionary = iso.call("get_act2_state")
	_note(not bool(st_rst.get("lmb", true)) and st_rst.size() == 6, "reset_clears_all_6_flags", "state=%s" % str(st_rst))
	iso.queue_free()
	_release_all_inputs()

	print("==== cargo_tutorial_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
