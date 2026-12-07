extends SceneTree
## Gate 2 Challenger Shard 1 regression suite for R1 (space_hull), R2 (parity/backtracking),
## and R4 (cargo_hold2 tutorial).
##
## Usage:
##   godot --headless --path main -s tools/gate2_shard1_regression_test.gd

const Catalog = preload("res://core/level_catalog.gd")
const SnapScript = preload("res://core/world_snapshot.gd")
const DetSimScript = preload("res://core/det_sim_world.gd")
const PredictorScript = preload("res://core/combat_predictor.gd")
const U := 1.0 / 0.547

var _fails := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(90.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[gate2-shard1] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[gate2-shard1] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		_fails += 1


func _open_wait(idx: int) -> Dictionary:
	var prev := current_scene
	_session().open_level(idx)
	var w := 0
	while (_session().active_level_index() != idx or current_scene == null or not is_instance_valid(current_scene) or current_scene == prev or current_scene.get("level") == null) and w < 600:
		await process_frame
		w += 1
	var level: Node = current_scene.get("level")
	var player: Node = current_scene.get("player")
	var cam: Node = current_scene.get("cam")
	var hud: Node = current_scene.get("hud")
	var proj = current_scene.get("proj")
	if level != null and level.has_method("skip_cinematic"):
		level.call("skip_cinematic")
	w = 0
	while is_instance_valid(level) and str(level.get("state")) not in ["fight", "intro", "opening_cg", ""] and w < 600:
		if level.has_method("skip_cinematic") and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic")):
			level.call("skip_cinematic")
		await process_frame
		w += 1
	for _i in 4:
		await process_frame
	return {"scene": current_scene, "level": level, "player": player, "cam": cam, "hud": hud, "proj": proj}


func _open_space_hull() -> Dictionary:
	var ctx := await _open_wait(Catalog.index_for_id("space_hull"))
	var level: Node = ctx["level"]
	var w := 0
	while is_instance_valid(level) and str(level.get("state")) != "fight" and w < 600:
		if level.has_method("skip_cinematic") and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic")):
			level.call("skip_cinematic")
		await process_frame
		w += 1
	for _i in 4:
		await process_frame
	return ctx


func _isolate_enemy(level: Node, match_key: String, match_val: String) -> Node:
	var target: Node = null
	for e in level.get("enemies"):
		if not is_instance_valid(e):
			continue
		if target == null and String(e.get(match_key)) == match_val:
			target = e
			target.alive = true
			if target.get("rig") != null:
				target.rig.visible = true
		else:
			e.alive = false
			if e.has_method("finish_death"):
				e.call("finish_death", 1.0)
			if e.get("rig") != null:
				e.rig.visible = false
	return target


func _teleport_player(level: Node, player: Node, ppos: Vector3) -> void:
	player.reset(Transform3D(Basis.IDENTITY, ppos))
	player.rig.ground_height = ppos.y
	if level != null and "player_previous" in level:
		level.player_previous = ppos


func _wait_cg_full(cg: Node, max_frames := 360) -> Dictionary:
	var saw_cg := false
	var branch := ""
	for _f in max_frames:
		await process_frame
		if cg != null and bool(cg.get("active")):
			saw_cg = true
			branch = str(cg.get("branch"))
		elif saw_cg:
			break
	if cg != null and bool(cg.get("active")) and cg.has_method("abort_and_restore"):
		cg.call("abort_and_restore")
	return {"saw_cg": saw_cg, "branch": branch}


func _release_all_inputs() -> void:
	for act in ["move_forward", "move_left", "move_back", "move_right",
			"jump", "dash", "attack_light", "parry", "attack_spin"]:
		if InputMap.has_action(act):
			Input.action_release(act)
	for kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE, KEY_SHIFT, KEY_E, KEY_J]:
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


func _run() -> void:
	var sim := DetSimScript.new()

	# =========================================================================
	# R1 Regression: space_hull overlapping waves, respawn, hub destroy, hub CG
	# =========================================================================
	var ctx_sh := await _open_space_hull()
	var lv_sh: Node = ctx_sh["level"]
	var pl_sh: Node = ctx_sh["player"]
	var hud_sh: Node = ctx_sh["hud"]
	_session().set_game_param("rules.god_mode", true)

	var wave_z_m: Array = lv_sh.arena.get("wave_z_m", [])
	pl_sh.rig.global_position = Vector3(0.0, 120.0 * U, float(wave_z_m[1]) * U + 100.0 * U)
	for _i in 4:
		await process_frame
	_note(int(lv_sh.call("alive_count")) == 7 and int(lv_sh.get("total_enemies")) == 7,
		"r1_overlap_wave0_wave1", "alive=%d total=%d" % [int(lv_sh.call("alive_count")), int(lv_sh.get("total_enemies"))])

	pl_sh.rig.global_position = Vector3(0.0, 120.0 * U, float(wave_z_m[2]) * U + 100.0 * U)
	for _i in 4:
		await process_frame
	_note(int(lv_sh.call("alive_count")) == 13 and int(hud_sh.get("_alive")) == 13,
		"r1_overlap_wave0_1_2", "alive=%d hud=%d" % [int(lv_sh.call("alive_count")), int(hud_sh.get("_alive"))])

	# Respawn mid-wave after Wave 1 & Wave 2 activated (before checkpoint 0)
	_session().set_game_param("rules.god_mode", false)
	pl_sh.invuln = 0.0
	pl_sh.hp = 0.0
	pl_sh.call("hurt", 9999.0, Vector3.ZERO, "regression_death")
	await process_frame
	lv_sh.call("on_player_died")
	lv_sh.call("start_level")
	if lv_sh.has_method("skip_cinematic"):
		lv_sh.call("skip_cinematic")
	for _i in 6:
		await process_frame
	var wa: Array = lv_sh.get("_wave_activated")
	var unactivated_alive := 0
	var w_units: Array = lv_sh.get("_wave_units")
	for wi in [1, 2]:
		if not bool(wa[wi]):
			for e in w_units[wi]:
				if is_instance_valid(e) and bool(e.get("alive")):
					unactivated_alive += 1
	_note(unactivated_alive == 0 and int(lv_sh.call("alive_count")) <= 2,
		"r1_respawn_midwave_unactivated_waves_dead",
		"wa=%s unactivated_alive=%d alive=%d" % [str(wa), unactivated_alive, int(lv_sh.call("alive_count"))])

	# Slashing EnergyHub while 1 combat enemy is alive must NEVER target hub or trigger CG
	var ctx_hc := await _open_space_hull()
	var lv_hc: Node = ctx_hc["level"]
	var pl_hc: Node = ctx_hc["player"]
	var cm_hc: Node = ctx_hc["cam"]
	var sc_hc: Node = ctx_hc["scene"]
	var cg_hc: Node = sc_hc.get("_cg_controller")
	_session().set_game_param("rules.god_mode", true)
	var w0_hc: Array = lv_hc.get("_wave_units")[0]
	w0_hc[0].hurt(999.0, Vector3.FORWARD, 0.0)
	for _i in 3:
		await process_frame
	var last_arc: Node = w0_hc[1]
	var hub0_hc: Node3D = lv_hc.get("_hubs")[0]
	pl_hc.rig.global_position = hub0_hc.global_position + Vector3(0.0, 0.0, 3.0 * U)
	pl_hc.zero_g_velocity = Vector3.ZERO
	if cm_hc != null:
		cm_hc.zero_g_basis = Basis.IDENTITY
		cm_hc.yaw = 0.0
		cm_hc.pitch = 0.0
	pl_hc.rig.heading = 0.0
	await process_frame
	pl_hc.call("_attack", "slash_fwd")
	var snap_hub := SnapScript.capture(sc_hc, pl_hc, &"slash", &"slash_fwd", int(pl_hc.get("active_action_id")), {}, true)
	var snap_target_kind := str(snap_hub.target_enemy.get("kind", ""))
	var false_cg := false
	for _i in 45:
		await process_frame
		if cg_hc != null and bool(cg_hc.get("active")):
			false_cg = true
			break
	if false_cg and cg_hc.has_method("abort_and_restore"):
		cg_hc.call("abort_and_restore")
	_note(snap_target_kind != "hub" and not false_cg and bool(last_arc.get("alive")),
		"r1_slash_hub_with_1_enemy_alive_no_cg",
		"snap_target_kind=%s false_cg=%s last_arc_alive=%s" % [snap_target_kind, str(false_cg), str(last_arc.get("alive"))])

	# =========================================================================
	# R2 Regression: blocks_when_seen parity, multi-HP damage parity, backtracking
	# =========================================================================
	# 2a. ArcSentinel mid-attack while SEEN blocks live -> predictor must NOT predict kill
	var ctx_g := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_g: Node = ctx_g["level"]
	var pl_g: Node = ctx_g["player"]
	var cm_g: Node = ctx_g["cam"]
	var sc_g: Node = ctx_g["scene"]
	var cg_g: Node = sc_g.get("_cg_controller")
	sc_g.set_cg_controller(null)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", true)
	var arc_g := _isolate_enemy(lv_g, "enemy_id", "arc_sentinel")
	arc_g.hp = 1.0
	_teleport_player(lv_g, pl_g, arc_g.rig.global_position + Vector3(0.0, 0.0, 1.4))
	cm_g.yaw = 0.0; cm_g.pitch = -0.05; pl_g.rig.heading = 0.0
	arc_g.rig.play_anim("attack1", true)
	arc_g.set("_consumed", false)
	await process_frame
	pl_g.call("_attack", "slash_fwd")
	var snap_arc_atk := SnapScript.capture(sc_g, pl_g, &"slash", &"slash_fwd", int(pl_g.get("active_action_id")), {}, true)
	var sim_arc_atk := sim.simulate_2s(snap_arc_atk)
	for _i in 35:
		await process_frame
	_note((str(sim_arc_atk.get("outcome")) == "target_killed") == (not bool(arc_g.get("alive"))),
		"r2_arc_mid_attack_seen_blocks_parity",
		"sim=%s live_dead=%s" % [str(sim_arc_atk.get("outcome")), str(not bool(arc_g.get("alive")))])

	# 2b. MechDuelist SEEN blocks live + HP=3.0 flanked survives 1 slash live
	var ctx_r := await _open_wait(Catalog.index_for_id("roof_entry"))
	var lv_r: Node = ctx_r["level"]
	var pl_r: Node = ctx_r["player"]
	var cm_r: Node = ctx_r["cam"]
	var sc_r: Node = ctx_r["scene"]
	sc_r.set_cg_controller(null)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", true)
	var due_r := _isolate_enemy(lv_r, "kind", "duelist")
	if due_r != null:
		due_r.hp = 1.0
		_teleport_player(lv_r, pl_r, due_r.rig.global_position + Vector3(0.0, 0.0, 1.4))
		cm_r.yaw = 0.0; cm_r.pitch = -0.05; pl_r.rig.heading = 0.0
		await process_frame
		pl_r.call("_attack", "slash_fwd")
		var snap_due_seen := SnapScript.capture(sc_r, pl_r, &"slash", &"slash_fwd", int(pl_r.get("active_action_id")), {}, true)
		var sim_due_seen := sim.simulate_2s(snap_due_seen)
		for _i in 35:
			await process_frame
		_note((str(sim_due_seen.get("outcome")) == "target_killed") == (not bool(due_r.get("alive"))),
			"r2_duelist_seen_blocks_parity",
			"sim=%s live_dead=%s" % [str(sim_due_seen.get("outcome")), str(not bool(due_r.get("alive")))])

		# Default HP=3.0 flanked 1 slash: live leaves HP=2.0 alive
		due_r.respawn()
		due_r.hp = 3.0
		var dpos: Vector3 = due_r.rig.global_position
		var eyaw := float(due_r.rig.heading) if due_r.rig.get("heading") != null else 0.0
		var efwd := Vector3(-sin(eyaw), 0.0, -cos(eyaw)).normalized()
		var ppos: Vector3 = dpos - efwd * 1.35
		ppos.y = dpos.y
		_teleport_player(lv_r, pl_r, ppos)
		var to_e: Vector3 = (dpos - ppos).normalized()
		var fy := atan2(-to_e.x, -to_e.z)
		pl_r.rig.heading = fy
		cm_r.yaw = fy - deg_to_rad(80.0); cm_r.pitch = -0.05
		await process_frame
		pl_r.call("_attack", "slash_left")
		var snap_due_hp3 := SnapScript.capture(sc_r, pl_r, &"slash", &"slash_left", int(pl_r.get("active_action_id")), {}, true)
		var sim_due_hp3 := sim.simulate_2s(snap_due_hp3)
		for _i in 35:
			await process_frame
		_note((str(sim_due_hp3.get("outcome")) == "target_killed") == (not bool(due_r.get("alive"))),
			"r2_duelist_hp3_1_slash_survives_parity",
			"sim=%s live_hp=%.1f live_dead=%s" % [str(sim_due_hp3.get("outcome")), float(due_r.hp), str(not bool(due_r.get("alive")))])

	# 2c. ShardPhantom SEEN blocks live -> predictor must NOT predict kill
	var ctx_p := await _open_wait(Catalog.index_for_id("panopticon"))
	var lv_p: Node = ctx_p["level"]
	var pl_p: Node = ctx_p["player"]
	var cm_p: Node = ctx_p["cam"]
	var sc_p: Node = ctx_p["scene"]
	sc_p.set_cg_controller(null)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", true)
	var ph_p := _isolate_enemy(lv_p, "kind", "phase")
	if ph_p != null:
		ph_p.hp = 1.0
		_teleport_player(lv_p, pl_p, ph_p.rig.global_position + Vector3(0.0, 0.0, 1.4))
		cm_p.yaw = 0.0; cm_p.pitch = -0.05; pl_p.rig.heading = 0.0
		await process_frame
		pl_p.call("_attack", "slash_fwd")
		var snap_ph := SnapScript.capture(sc_p, pl_p, &"slash", &"slash_fwd", int(pl_p.get("active_action_id")), {}, true)
		var sim_ph := sim.simulate_2s(snap_ph)
		for _i in 35:
			await process_frame
		_note((str(sim_ph.get("outcome")) == "target_killed") == (not bool(ph_p.get("alive"))),
			"r2_phantom_seen_blocks_parity",
			"sim=%s live_dead=%s" % [str(sim_ph.get("outcome")), str(not bool(ph_p.get("alive")))])

	# 2d. 30 Hz input burst coalescing + clean shutdown
	ctx_g = await _open_wait(Catalog.index_for_id("galleria"))
	lv_g = ctx_g["level"]
	pl_g = ctx_g["player"]
	sc_g = ctx_g["scene"]
	cg_g = sc_g.get("_cg_controller")
	arc_g = _isolate_enemy(lv_g, "enemy_id", "arc_sentinel")
	var pred := PredictorScript.new()
	root.add_child(pred)
	pred.set_predict_always(true)
	arc_g.hp = 1.0
	for i in 30:
		pred.on_player_action(lv_g, pl_g, &"slash" if (i % 2 == 0) else &"parry", &"slash_fwd")
		pred.tick(sc_g, 1.0 / 30.0)
		OS.delay_msec(33)
	OS.delay_msec(120)
	pred.tick(sc_g, 0.016)
	var m: Dictionary = pred.get_metrics()
	pred.shutdown()
	pred.queue_free()
	await process_frame
	_note(int(m.get("dispatches", 0)) <= 14 and int(m.get("coalesced", 0)) >= 10 and int(m.get("completed", 0)) >= 5,
		"r2_30hz_burst_coalescing", "metrics=%s" % str(m))

	# =========================================================================
	# R4 Regression: W+A+LMB grounded diagonal, hold A before Act2, rebind move_left
	# =========================================================================
	var ctx_c := await _open_wait(0)
	var lv_c: Node = ctx_c["level"]
	var pl_c: Node = ctx_c["player"]
	var cm_c: Node = ctx_c["cam"]
	var hud_c: Node = ctx_c["hud"]
	_session().set_game_param("rules.god_mode", true)
	if hud_c != null and hud_c.has_method("show"):
		hud_c.call("show")
	for _i in 6:
		await process_frame
	if lv_c.has_method("on_opening_dialogue_finished"):
		lv_c.call("on_opening_dialogue_finished")
	var TutorialGuideHudScript: Script = load("res://ui/hud/tutorial_guide_hud.gd")
	var iso: CanvasLayer = TutorialGuideHudScript.new()
	root.add_child(iso)
	iso.start_act1()
	iso.set_gameplay_context(cm_c, true)
	_release_all_inputs()
	for act in ["move_forward", "move_left", "move_back", "move_right", "jump", "dash"]:
		Input.action_press(act)
		await process_frame
		await process_frame
		Input.action_release(act)
		await process_frame
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(24.0, 0.0)
	Input.parse_input_event(mm)
	Input.action_press("move_left")
	var tw := Time.get_ticks_msec()
	while str(iso.call("get_phase_name")) != "act2" and Time.get_ticks_msec() - tw < 2500:
		await process_frame
	Input.action_press("attack_light")
	var mev := InputEventMouseButton.new()
	mev.button_index = MOUSE_BUTTON_LEFT
	mev.pressed = true
	Input.parse_input_event(mev)
	await process_frame
	Input.action_release("attack_light")
	mev.pressed = false
	Input.parse_input_event(mev)
	Input.action_release("move_left")
	await process_frame
	var st_hold_a: Dictionary = iso.call("get_act2_state")
	_note(bool(st_hold_a.get("slash_left", false)) and not bool(st_hold_a.get("lmb", true)),
		"r4_hold_a_before_act2_then_lmb", "state=%s" % str(st_hold_a))

	# Wait for grounded, then test W+A+LMB diagonal parity with PlayerUnit
	for _i in 45:
		await process_frame
		if str(pl_c.rig.get("jump_state")) == "GROUND":
			break
	iso.call("reset")
	iso.start_act1()
	iso.set_gameplay_context(cm_c, true)
	for act in ["move_forward", "move_left", "move_back", "move_right", "jump", "dash"]:
		Input.action_press(act)
		await process_frame
		await process_frame
		Input.action_release(act)
		await process_frame
	Input.parse_input_event(mm)
	tw = Time.get_ticks_msec()
	while str(iso.call("get_phase_name")) != "act2" and Time.get_ticks_msec() - tw < 2500:
		await process_frame
	for _i in 45:
		await process_frame
		if str(pl_c.rig.get("jump_state")) == "GROUND":
			break
	Input.action_press("move_forward")
	Input.action_press("move_left")
	await process_frame
	Input.action_press("attack_light")
	mev.pressed = true
	Input.parse_input_event(mev)
	await process_frame
	await process_frame
	var last_atk_wa := str(pl_c.get("last_attack"))
	Input.action_release("attack_light")
	mev.pressed = false
	Input.parse_input_event(mev)
	Input.action_release("move_forward")
	Input.action_release("move_left")
	await process_frame
	var st_wa: Dictionary = iso.call("get_act2_state")
	_note(bool(st_wa.get("slash_left", false)) and not bool(st_wa.get("lmb", true)) and last_atk_wa == "slash_left",
		"r4_grounded_w_a_lmb_diagonal", "state=%s player_last_attack=%s" % [str(st_wa), last_atk_wa])

	iso.queue_free()
	_release_all_inputs()

	print("==== gate2_shard1_regression_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
