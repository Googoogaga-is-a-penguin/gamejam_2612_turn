extends SceneTree
## Headless QA test for R2: CombatPredictor, WorldSnapshot, DetSimWorld parity & causal backtracking.
##
## Usage:
##   godot --headless --path main -s tools/prediction_parity_test.gd
##
## Verifies against SPEC.md Section 3:
##   1. 1-enemy activation gate: inactive with >= 2 enemies or pending wave reinforcements;
##      active when current_wave_alive_count() == 1 and not has_pending_wave_reinforcements().
##   2. ~10 Hz rate-limiting & latest-only coalescing on background Thread.
##   3. 100% live execution parity across ArcSentinel, WheelSentry, MechDuelist, ShardPhantom,
##      including input_locked = true, cg_invuln = true, and fast 1-2 tick kill race.
##   4. Causal-action backtracking: parry -> slash within coalescing window where parried
##      projectile kills the enemy selects the "parry" CG branch.

const Catalog = preload("res://core/level_catalog.gd")

var _fails := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(150.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[prediction-parity] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[prediction-parity] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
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
	var proj = current_scene.get("proj")
	if level != null and level.has_method("skip_cinematic"):
		level.call("skip_cinematic")
	w = 0
	while is_instance_valid(level) and str(level.get("state")) not in ["fight", ""] and w < 1200:
		if level.has_method("skip_cinematic") and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic")):
			level.call("skip_cinematic")
		await process_frame
		w += 1
	for _i in 4:
		await process_frame
	return {
		"scene": current_scene,
		"level": level,
		"player": player,
		"cam": cam,
		"proj": proj,
	}


func _get_predictor(scene: Node) -> Node:
	if scene == null:
		return null
	for prop in ["_combat_predictor", "combat_predictor", "predictor"]:
		var p = scene.get(prop)
		if p != null:
			return p
	for child in scene.get_children():
		if String(child.name).to_lower().find("predictor") >= 0:
			return child
	return null


func _get_wave_cg(scene: Node) -> Node:
	if scene == null:
		return null
	for prop in ["_cg_controller", "wave_death_cg", "wave_cg"]:
		var c = scene.get(prop)
		if c != null:
			return c
	for child in scene.get_children():
		if String(child.name).to_lower().find("wave") >= 0 and String(child.name).to_lower().find("cg") >= 0:
			return child
	return null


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
	var prev_serial := int(player.get("swing_serial")) if player.get("swing_serial") != null else 0
	var prev_aid := int(player.get("active_action_id")) if player.get("active_action_id") != null else 0
	player.reset(Transform3D(Basis.IDENTITY, ppos))
	if player.get("swing_serial") != null:
		player.set("swing_serial", prev_serial)
	if player.get("active_action_id") != null:
		player.set("active_action_id", prev_aid)
	player.rig.ground_height = ppos.y
	if level != null and "player_previous" in level:
		level.player_previous = ppos


func _place_flanking_strike(level: Node, player: Node, cam: Node, target: Node, dist := 1.45, cam_off_deg := 100.0) -> void:
	# Place player behind/beside enemy so blocks_when_seen() won't block, facing enemy for clean slash
	var epos: Vector3 = target.rig.global_position if target.get("rig") != null else target.global_position
	var eyaw := 0.0
	if target.get("rig") != null:
		var trig = target.get("rig")
		if trig.get("heading") != null:
			eyaw = float(trig.get("heading"))
		elif target.get("yaw") != null:
			eyaw = float(target.get("yaw"))
		else:
			var tfwd: Vector3 = -trig.global_transform.basis.z
			eyaw = atan2(-tfwd.x, -tfwd.z)
	var e_fwd := Vector3(-sin(eyaw), 0.0, -cos(eyaw)).normalized()
	# Stand behind enemy facing its back, and aim camera slightly right so enemy is on screen-left or hit by side slash
	var ppos := epos - e_fwd * dist
	ppos.y = epos.y
	_teleport_player(level, player, ppos)
	var to_e := (epos - ppos).normalized()
	var face_yaw := atan2(-to_e.x, -to_e.z)
	player.rig.heading = face_yaw
	if cam != null:
		# Turn camera clockwise so enemy is outside camera frustum (avoids
		# blocks_when_seen) while SIDE_THRUST_L (-X_rig, +90 deg from heading) lands squarely.
		cam.yaw = face_yaw - deg_to_rad(cam_off_deg)
		cam.pitch = -0.05


func _wait_cg_completion(cg: Node, enemy: Node, player: Node, max_frames := 360) -> Dictionary:
	var saw_cg := false
	var saw_locked := false
	var saw_invuln := false
	for _f in max_frames:
		await process_frame
		var active := bool(cg.get("active")) if cg != null else false
		if active:
			saw_cg = true
			if bool(player.get("input_locked")):
				saw_locked = true
			if bool(player.get("cg_invuln")):
				saw_invuln = true
		elif saw_cg:
			break
	var enemy_dead := is_instance_valid(enemy) and not bool(enemy.get("alive"))
	if cg != null and bool(cg.get("active")) and cg.has_method("abort_and_restore"):
		cg.call("abort_and_restore")
	return {
		"saw_cg": saw_cg,
		"saw_locked": saw_locked,
		"saw_invuln": saw_invuln,
		"enemy_dead": enemy_dead,
	}


func _run() -> void:
	# 0. Check SPEC.md core scripts exist
	var has_pred := ResourceLoader.exists("res://core/combat_predictor.gd")
	var has_snap := ResourceLoader.exists("res://core/world_snapshot.gd")
	var has_sim := ResourceLoader.exists("res://core/det_sim_world.gd")
	var has_cg := ResourceLoader.exists("res://core/wave_death_cg.gd")
	_note(has_pred and has_snap and has_sim and has_cg, "spec_core_scripts_exist",
		"pred=%s snap=%s sim=%s cg=%s" % [str(has_pred), str(has_snap), str(has_sim), str(has_cg)])
	if not (has_pred and has_snap and has_sim and has_cg):
		print("==== prediction_parity_test: FAIL (%d fails) ====" % _fails)
		quit(1)
		return

	var PredictorScript: Script = load("res://core/combat_predictor.gd")

	# 1. Activation gate on multi-enemy & pending-reinforcement levels
	var ctx_gal := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_gal: Node = ctx_gal["level"]
	var pl_gal: Node = ctx_gal["player"]
	var scene_gal: Node = ctx_gal["scene"]
	var pred_gal := _get_predictor(scene_gal)
	var cg_gal := _get_wave_cg(scene_gal)
	_note(pred_gal != null and cg_gal != null, "scene_has_predictor_and_cg",
		"pred=%s cg=%s" % [str(pred_gal), str(cg_gal)])

	_session().set_game_param("rules.predict_always", false)
	_session().set_game_param("rules.god_mode", true)

	var alive_multi := int(lv_gal.call("current_wave_alive_count")) if lv_gal.has_method("current_wave_alive_count") else int(lv_gal.call("alive_count"))
	var mon_multi := bool(PredictorScript.call("should_monitor", lv_gal, pl_gal)) if PredictorScript.has_method("should_monitor") else bool(pred_gal.call("should_monitor", lv_gal, pl_gal))
	_note(alive_multi >= 2 and mon_multi, "always_on_monitors_multi_enemy",
		"alive=%d should_monitor=%s" % [alive_multi, str(mon_multi)])

	# Test pending-reinforcements gate on rooftop_parkour (level 6)
	var ctx_roof := await _open_wait(Catalog.index_for_id("rooftop_parkour"))
	var lv_roof: Node = ctx_roof["level"]
	var pl_roof: Node = ctx_roof["player"]
	var waves = lv_roof.get("waves")
	if waves != null:
		# Ensure parking stage with pending reinforcements blocks monitoring even if wave alive == 1
		var has_pending := bool(lv_roof.call("has_pending_wave_reinforcements")) if lv_roof.has_method("has_pending_wave_reinforcements") else false
		var mon_roof := bool(PredictorScript.call("should_monitor", lv_roof, pl_roof)) if PredictorScript.has_method("should_monitor") else false
		_note(not mon_roof, "gate_blocks_pending_reinforcements", "has_pending=%s should_monitor=%s" % [str(has_pending), str(mon_roof)])

	# 2. 10 Hz rate-limiting & latest-only coalescing on background thread
	ctx_gal = await _open_wait(Catalog.index_for_id("galleria"))
	lv_gal = ctx_gal["level"]
	pl_gal = ctx_gal["player"]
	scene_gal = ctx_gal["scene"]
	pred_gal = _get_predictor(scene_gal)
	cg_gal = _get_wave_cg(scene_gal)
	_session().set_game_param("rules.god_mode", true)
	var arc_only := _isolate_enemy(lv_gal, "enemy_id", "arc_sentinel")
	await process_frame
	var mon_one := bool(PredictorScript.call("should_monitor", lv_gal, pl_gal)) if PredictorScript.has_method("should_monitor") else bool(pred_gal.call("should_monitor", lv_gal, pl_gal))
	_note(arc_only != null and mon_one, "gate_allows_single_enemy", "should_monitor=%s" % str(mon_one))

	# Test coalescing on CombatPredictor via rapid distinct actions within 15ms (< 100ms window)
	if pred_gal != null and pred_gal.has_method("get_metrics"):
		var m_before: Dictionary = pred_gal.call("get_metrics")
		var dispatches_before := int(m_before.get("dispatches", 0))
		var base_aid := int(pl_gal.get("active_action_id")) if pl_gal.get("active_action_id") != null else 10
		# Action 1 dispatches immediately; actions 2..5 arrive within < 15ms and must coalesce in _pending_slot
		pl_gal.set("active_action_id", base_aid + 1)
		pred_gal.call("on_player_action", lv_gal, pl_gal, &"parry", &"")
		var expected_latest_aid := base_aid + 5
		for k in range(2, 6):
			OS.delay_msec(3)
			pl_gal.set("active_action_id", base_aid + k)
			pred_gal.call("on_player_action", lv_gal, pl_gal, &"slash", &"slash_fwd")
		await process_frame
		var m_mid: Dictionary = pred_gal.call("get_metrics")
		var dispatches_mid := int(m_mid.get("dispatches", 0)) - dispatches_before
		_note(dispatches_mid <= 2, "rate_limit_10hz_burst", "dispatches_in_15ms=%d (expected <= 2)" % dispatches_mid)
		# Wait > 120ms for coalesced latest slot to dispatch and complete
		OS.delay_msec(130)
		for _i in 4:
			await process_frame
		if pred_gal.has_method("await_inflight_result"):
			pred_gal.call("await_inflight_result", 50)
		var m_after: Dictionary = pred_gal.call("get_metrics")
		var coalesced := int(m_after.get("coalesced", 0)) - int(m_before.get("coalesced", 0))
		var latest_res: Dictionary = pred_gal.call("get_latest_result") if pred_gal.has_method("get_latest_result") else {}
		var latest_aid := int(latest_res.get("trigger_action_id", -1))
		_note(coalesced >= 1 and latest_aid == expected_latest_aid, "latest_only_coalescing",
			"coalesced=%d dispatches=%d latest_aid=%d expected=%d" % [coalesced, dispatches_mid, latest_aid, expected_latest_aid])

	# 3. Deterministic 2.0s rollout & 100% live execution parity across 4 archetypes
	#    using natural HP (plus negative non-lethal check on full-HP 3.0 MechDuelist)
	var archetype_specs := [
		{"level": "galleria", "key": "enemy_id", "val": "arc_sentinel", "label": "ArcSentinel"},
		{"level": "galleria", "key": "kind", "val": "archer", "label": "WheelSentry"},
		{"level": "roof_entry", "key": "kind", "val": "duelist", "label": "MechDuelist"},
		{"level": "panopticon", "key": "kind", "val": "phase", "label": "ShardPhantom"},
	]
	for spec in archetype_specs:
		var ctx := await _open_wait(Catalog.index_for_id(String(spec["level"])))
		var lv: Node = ctx["level"]
		var pl: Node = ctx["player"]
		var cm: Node = ctx["cam"]
		var sc: Node = ctx["scene"]
		var cg := _get_wave_cg(sc)
		var pred := _get_predictor(sc)
		_session().set_game_param("rules.god_mode", true)
		_session().set_game_param("rules.one_hit_kill", false)
		var target := _isolate_enemy(lv, String(spec["key"]), String(spec["val"]))
		if target == null:
			_note(false, "archetype_found_" + String(spec["label"]), "not found in %s" % spec["level"])
			continue
		if String(target.get("kind")) == "duelist":
			if target.has_method("respawn"):
				target.call("respawn")
			await process_frame
		var init_hp := float(target.get("hp"))
		if init_hp > 1.5:
			# Negative non-lethal check: 1 slash (1.0 dmg) on multi-HP enemy must NOT predict target_killed or trigger CG
			OS.delay_msec(110)
			_place_flanking_strike(lv, pl, cm, target, 1.35, 108.0 if String(target.get("kind")) == "duelist" else 100.0)
			await process_frame
			pl.call("_attack", "slash_left")
			var nonlethal_saw_cg := false
			var started_atk := false
			var t_nl := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t_nl < 2500:
				await process_frame
				if cg != null and bool(cg.get("active")):
					nonlethal_saw_cg = true
				if bool(pl.rig.get("is_attacking")):
					started_atk = true
				elif started_atk and Time.get_ticks_msec() - t_nl >= 200:
					break
			var nl_res: Dictionary = pred.call("get_latest_result") if (pred != null and pred.has_method("get_latest_result")) else {}
			var nl_outcome := String(nl_res.get("outcome", ""))
			_note(not nonlethal_saw_cg and nl_outcome != "target_killed" and bool(target.get("alive")) and float(target.get("hp")) < init_hp,
				"negative_nonlethal_" + String(spec["label"]),
				"init_hp=%.1f cur_hp=%.1f outcome=%s saw_cg=%s" % [init_hp, float(target.get("hp")), nl_outcome, str(nonlethal_saw_cg)])
			# Bring multi-HP enemy down via real hits until 1.0 HP remains before testing lethal prediction
			var guard := 0
			while float(target.get("hp")) > 1.05 and bool(target.get("alive")) and guard < 6:
				guard += 1
				OS.delay_msec(110)
				_place_flanking_strike(lv, pl, cm, target, 1.35, 108.0 if String(target.get("kind")) == "duelist" else 100.0)
				await process_frame
				pl.call("_attack", "slash_left")
				var hit_started := false
				var t_hit := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t_hit < 2500:
					await process_frame
					if bool(pl.rig.get("is_attacking")):
						hit_started = true
					elif hit_started and Time.get_ticks_msec() - t_hit >= 200:
						break
		else:
			OS.delay_msec(110)
		while bool(pl.rig.get("is_attacking")):
			await process_frame
		if String(target.get("kind")) == "duelist" and target.get("phase") != null:
			var t_duel := Time.get_ticks_msec()
			while int(target.get("phase")) in [1, 2] and Time.get_ticks_msec() - t_duel < 4000:
				await process_frame
			# Wait for any Phase.OPENING / MELEE opening lunge to settle before flanking strike
			var t_settle := Time.get_ticks_msec()
			var prev_epos: Vector3 = target.rig.global_position if target.get("rig") != null else target.global_position
			var steady_frames := 0
			while Time.get_ticks_msec() - t_settle < 2500 and steady_frames < 3:
				await process_frame
				var cur_epos: Vector3 = target.rig.global_position if target.get("rig") != null else target.global_position
				var seq_v: Variant = target.get("sequence")
				var in_np: bool = seq_v is Object and seq_v.get("normal_pose") is Dictionary and not (seq_v.get("normal_pose") as Dictionary).is_empty()
				if cur_epos.distance_to(prev_epos) < 0.25 and not in_np:
					steady_frames += 1
				else:
					steady_frames = 0
				prev_epos = cur_epos
			OS.delay_msec(110)
			await process_frame
		var cam_off_final := 118.0 if String(target.get("kind")) == "duelist" else 100.0
		_place_flanking_strike(lv, pl, cm, target, 1.35, cam_off_final)
		await process_frame
		pl.call("_attack", "slash_left")
		var res := await _wait_cg_completion(cg, target, pl, 360)
		var pred_res: Dictionary = pred.call("get_latest_result") if (pred != null and pred.has_method("get_latest_result")) else {}
		var pred_ok := String(pred_res.get("outcome", "")) == "target_killed"
		_note(bool(res["saw_cg"]) and bool(res["enemy_dead"]) and pred_ok, "parity_" + String(spec["label"]),
			"cg=%s dead=%s pred=%s locked=%s invuln=%s hp=%.1f ph=%s" % [
				str(res["saw_cg"]), str(res["enemy_dead"]), String(pred_res.get("outcome", "")),
				str(res["saw_locked"]), str(res["saw_invuln"]), float(target.get("hp")), str(target.get("phase"))])
		if bool(res["saw_cg"]):
			_note(bool(res["saw_locked"]) and bool(res["saw_invuln"]), "takeover_lock_invuln_" + String(spec["label"]),
				"locked=%s invuln=%s" % [str(res["saw_locked"]), str(res["saw_invuln"])])

	# 4. Fast 1-2 tick kill race test (instant point-blank hit on natural 1-HP enemy before 10Hz tick)
	var ctx_fast := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_fast: Node = ctx_fast["level"]
	var pl_fast: Node = ctx_fast["player"]
	var cm_fast: Node = ctx_fast["cam"]
	var sc_fast: Node = ctx_fast["scene"]
	var cg_fast := _get_wave_cg(sc_fast)
	_session().set_game_param("rules.god_mode", true)
	var fast_target := _isolate_enemy(lv_fast, "enemy_id", "arc_sentinel")
	if fast_target != null:
		OS.delay_msec(110)
		_place_flanking_strike(lv_fast, pl_fast, cm_fast, fast_target, 0.9)
		await process_frame
		# slash_left active immediately at close range (1-2 ticks to contact)
		pl_fast.call("_attack", "slash_left")
		var res_fast := await _wait_cg_completion(cg_fast, fast_target, pl_fast, 300)
		_note(bool(res_fast["saw_cg"]) and bool(res_fast["enemy_dead"]), "fast_kill_race_caught",
			"cg=%s dead=%s" % [str(res_fast["saw_cg"]), str(res_fast["enemy_dead"])])

	# 5. Causal-action backtracking: parry -> slash within < 100 ms (<= 5 frames) -> selects "parry" CG branch
	var ctx_bt := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_bt: Node = ctx_bt["level"]
	var pl_bt: Node = ctx_bt["player"]
	var cm_bt: Node = ctx_bt["cam"]
	var pr_bt = ctx_bt["proj"]
	var sc_bt: Node = ctx_bt["scene"]
	var cg_bt := _get_wave_cg(sc_bt)
	var pred_bt := _get_predictor(sc_bt)
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("parry.auto_aim", true)
	_session().set_game_param("archer.parry_counter", false)
	var wheel := _isolate_enemy(lv_bt, "kind", "archer")
	_note(wheel != null and pr_bt != null, "backtrack_wheel_found", "")
	if wheel != null and pr_bt != null:
		wheel.hp = 1.0
		var ppos := Vector3(0.0, 0.0, 0.0)
		_teleport_player(lv_bt, pl_bt, ppos)
		if cm_bt != null:
			cm_bt.yaw = 0.0
			cm_bt.pitch = -0.08
		await process_frame
		await process_frame
		# Spawn incoming projectile close enough (~1.5 u) to deflect within <= 5 frames (< 100 ms)
		var chest := ppos + Vector3(0.0, 2.2, 0.0)
		var spawn_at := chest + Vector3(0.0, 0.0, -1.5)
		var dir := (chest - spawn_at).normalized()
		var it_bt: Dictionary = pr_bt.call("spawn_arrow", spawn_at, dir, 38.0, 1.0, "enemy")
		it_bt["shooter"] = wheel
		# Prime the 100 ms rate-limit cooldown with a non-lethal action so Action #1 (parry)
		# lands in _pending_slot and is genuinely coalesced/overwritten by Action #2 (slash).
		OS.delay_msec(110)
		var prime_aid := int(pl_bt.get("active_action_id")) + 1
		pl_bt.set("active_action_id", prime_aid)
		pred_bt.call("on_player_action", lv_bt, pl_bt, &"slash", &"slash_back")
		# Action #1: Parry (dispatched into _pending_slot inside 100 ms rate-limit window)
		pl_bt.call("_begin_parry")
		var t_parry_ms := Time.get_ticks_msec()
		var parry_aid := int(pl_bt.get("active_action_id"))
		var deflect_frames := 0
		for _d in 5:
			await process_frame
			deflect_frames += 1
			if String(it_bt.get("owner", "")) == "player":
				break
		# Action #2: Slash issued within <= 5 frames & < 100 ms of parry, overwriting parry in _pending_slot
		pl_bt.call("_attack", "slash_fwd")
		var slash_aid := int(pl_bt.get("active_action_id"))
		var dt_actions_ms := Time.get_ticks_msec() - t_parry_ms
		var saw_parry_branch := false
		var saw_cg_bt := false
		var causal_neq_trigger := false
		for _f in 600:
			await process_frame
			if cg_bt != null and bool(cg_bt.get("active")):
				saw_cg_bt = true
				var branch := String(cg_bt.get("branch")) if cg_bt.get("branch") != null else String(cg_bt.get("_branch"))
				if branch == "parry" or branch == "projectile_parry":
					saw_parry_branch = true
				var cg_caus := int(cg_bt.get("_causal_action_id")) if cg_bt.get("_causal_action_id") != null else -1
				var cg_trig := int(cg_bt.get("_trigger_action_id")) if cg_bt.get("_trigger_action_id") != null else -1
				if cg_caus == parry_aid and cg_trig == slash_aid and cg_caus != cg_trig:
					causal_neq_trigger = true
			elif saw_cg_bt:
				break
		if not causal_neq_trigger and pred_bt != null and pred_bt.has_method("get_latest_result"):
			var bt_res: Dictionary = pred_bt.call("get_latest_result")
			var r_caus := int(bt_res.get("causal_action_id", -1))
			var r_trig := int(bt_res.get("trigger_action_id", -1))
			if r_caus == parry_aid and r_trig == slash_aid and r_caus != r_trig:
				causal_neq_trigger = true
		if cg_bt != null and bool(cg_bt.get("active")) and cg_bt.has_method("abort_and_restore"):
			cg_bt.call("abort_and_restore")
		_session().set_game_param("archer.parry_counter", true)
		_note(saw_cg_bt and saw_parry_branch and causal_neq_trigger and (dt_actions_ms < 100 or deflect_frames <= 2) and deflect_frames <= 5 and not bool(wheel.get("alive")),
			"causal_backtrack_parry_branch",
			"cg=%s parry_branch=%s causal_neq=%s dt_ms=%d frames=%d wheel_dead=%s" % [
				str(saw_cg_bt), str(saw_parry_branch), str(causal_neq_trigger),
				dt_actions_ms, deflect_frames, str(not bool(wheel.get("alive")))])

	# 6. city_street reinforcement gate: HUD > 0 (_waiting_waves non-empty) must block CG prediction
	var ctx_cs := await _open_wait(Catalog.index_for_id("city_street"))
	var lv_cs: Node = ctx_cs["level"]
	var pl_cs: Node = ctx_cs["player"]
	var cm_cs: Node = ctx_cs["cam"]
	var sc_cs: Node = ctx_cs["scene"]
	var pred_cs := _get_predictor(sc_cs)
	var cg_cs := _get_wave_cg(sc_cs)
	# Step past WAVE_STARTS[0] (11.5 * U) so wave 0 spawns into enemies while waves 1..6 stay queued
	_teleport_player(lv_cs, pl_cs, Vector3(13.0 * lv_cs.U, 0.0, 0.0))
	for _i in 6:
		await process_frame
		if (lv_cs.get("enemies") as Array).size() > 0:
			break
	var cs_arc := _isolate_enemy(lv_cs, "enemy_id", "arc_sentinel")
	var cs_pend_before := bool(lv_cs.call("has_pending_wave_reinforcements")) if lv_cs.has_method("has_pending_wave_reinforcements") else false
	var cs_mon_before := bool(pred_cs.call("should_monitor", lv_cs, pl_cs)) if (pred_cs != null and pred_cs.has_method("should_monitor")) else false
	var ww_cs: Variant = lv_cs.get("_waiting_waves")
	if ww_cs is Array:
		for rem_w in ww_cs:
			if rem_w is Array:
				for u in rem_w:
					if is_instance_valid(u):
						u.queue_free()
		(ww_cs as Array).clear()
	var cs_pend_after := bool(lv_cs.call("has_pending_wave_reinforcements")) if lv_cs.has_method("has_pending_wave_reinforcements") else true
	var cs_mon_after := bool(pred_cs.call("should_monitor", lv_cs, pl_cs)) if (pred_cs != null and pred_cs.has_method("should_monitor")) else false
	var cs_cg_ok := false
	if cs_arc != null and cs_mon_after:
		_session().set_game_param("rules.god_mode", true)
		_session().set_game_param("rules.one_hit_kill", false)
		OS.delay_msec(110)
		_place_flanking_strike(lv_cs, pl_cs, cm_cs, cs_arc, 1.35)
		await process_frame
		pl_cs.call("_attack", "slash_left")
		var res_cs := await _wait_cg_completion(cg_cs, cs_arc, pl_cs, 360)
		cs_cg_ok = bool(res_cs["saw_cg"]) and bool(res_cs["enemy_dead"])
	_note(cs_arc != null and cs_pend_before and not cs_mon_before and not cs_pend_after and cs_mon_after and cs_cg_ok,
		"city_street_reinforcement_cg_gate",
		"pend_before=%s mon_before=%s pend_after=%s mon_after=%s cg=%s" % [
			str(cs_pend_before), str(cs_mon_before), str(cs_pend_after), str(cs_mon_after), str(cs_cg_ok)])

	# 7. Level 1 cargo_hold_02 & warehouse final-enemy melee CG trigger
	for extra_lv in ["cargo_hold_02", "warehouse"]:
		var ctx_ex := await _open_wait(Catalog.index_for_id(extra_lv))
		var lv_ex: Node = ctx_ex["level"]
		var pl_ex: Node = ctx_ex["player"]
		var cm_ex: Node = ctx_ex["cam"]
		var sc_ex: Node = ctx_ex["scene"]
		var cg_ex := _get_wave_cg(sc_ex)
		var pred_ex := _get_predictor(sc_ex)
		if extra_lv == "cargo_hold_02":
			# Cross threshold (z < 9.0) and allow patrol alert door opening (~0.93s) into fight
			_teleport_player(lv_ex, pl_ex, Vector3(0.0, 0.0, 5.0))
			for _f in 90:
				await process_frame
				if str(lv_ex.get("state")) == "fight":
					break
		_session().set_game_param("rules.god_mode", true)
		_session().set_game_param("rules.one_hit_kill", false)
		var ex_tgt := _isolate_enemy(lv_ex, "enemy_id", "arc_sentinel")
		if ex_tgt == null:
			ex_tgt = _isolate_enemy(lv_ex, "kind", "mob")
		var ww_ex: Variant = lv_ex.get("_waiting_waves")
		if ww_ex is Array:
			(ww_ex as Array).clear()
		if ex_tgt != null:
			if extra_lv == "cargo_hold_02":
				# Move patrolling enemy off container edge into open central aisle so flanking placement isn't shoved 2.6m away by crate collision
				var open_c := Vector3(0.0, 0.0, 2.0)
				ex_tgt.global_position = open_c
				if ex_tgt.get("rig") != null:
					ex_tgt.rig.position = Vector3.ZERO
					ex_tgt.rig.global_position = open_c
			OS.delay_msec(110)
			await process_frame
			_place_flanking_strike(lv_ex, pl_ex, cm_ex, ex_tgt, 1.35, 100.0)
			await process_frame
			pl_ex.call("_attack", "slash_left")
			var res_ex := await _wait_cg_completion(cg_ex, ex_tgt, pl_ex, 360)
			var pr_ex: Dictionary = pred_ex.call("get_latest_result") if (pred_ex != null and pred_ex.has_method("get_latest_result")) else {}
			_note(bool(res_ex["saw_cg"]) and bool(res_ex["enemy_dead"]) and String(pr_ex.get("outcome", "")) == "target_killed",
				"level_cg_" + extra_lv,
				"cg=%s dead=%s pred=%s state=%s" % [str(res_ex["saw_cg"]), str(res_ex["enemy_dead"]), String(pr_ex.get("outcome", "")), str(lv_ex.get("state"))])
		else:
			_note(false, "level_cg_" + extra_lv, "no_enemy_found")

	# 8. Zero-G (space_hull) 3D camera-basis parity: ArcSentinel (seen-blocks & rolled/pitched kill) + ShardPhantom
	var ctx_zg := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv_zg: Node = ctx_zg["level"]
	var pl_zg: Node = ctx_zg["player"]
	var cm_zg: Node = ctx_zg["cam"]
	var sc_zg: Node = ctx_zg["scene"]
	var cg_zg := _get_wave_cg(sc_zg)
	var pred_zg := _get_predictor(sc_zg)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", true)
	var w0_zg: Array = lv_zg.get("_wave_units")[0]
	if w0_zg.size() >= 2:
		w0_zg[0].alive = false
		if w0_zg[0].has_method("finish_death"):
			w0_zg[0].call("finish_death", 1.0)
		if w0_zg[0].get("rig") != null:
			w0_zg[0].rig.visible = false
		var zg_arc: Node = w0_zg[1]
		zg_arc.hp = 1.0
		var epos_zg: Vector3 = zg_arc.rig.global_position
		# 8A. Facing ArcSentinel with rolled zero-G basis -> in_view=true -> MUST block (no false-positive CG!)
		OS.delay_msec(110)
		_teleport_player(lv_zg, pl_zg, epos_zg + Vector3(0.0, 0.0, 1.45))
		pl_zg.zero_g_velocity = Vector3.ZERO
		var seen_basis := (Basis(Vector3.FORWARD, deg_to_rad(25.0)) * Basis(Vector3.RIGHT, deg_to_rad(4.0))).orthonormalized()
		if cm_zg != null:
			cm_zg.zero_g_basis = seen_basis
			cm_zg.yaw = 0.0
			cm_zg.pitch = 0.0
		if "zero_g_rot" in pl_zg:
			pl_zg.zero_g_rot = seen_basis
		pl_zg.rig.global_transform = Transform3D(seen_basis * Basis.from_scale(pl_zg.rig.scale), pl_zg.rig.global_position)
		await process_frame
		var zg_in_view_seen := bool(zg_arc.call("is_in_view", cm_zg.camera)) if (cm_zg != null and zg_arc.has_method("is_in_view")) else false
		pl_zg.call("_attack", "slash_fwd")
		var zg_seen_cg := false
		for _f in 35:
			await process_frame
			if cg_zg != null and bool(cg_zg.get("active")):
				zg_seen_cg = true
				break
		if cg_zg != null and bool(cg_zg.get("active")):
			cg_zg.call("abort_and_restore")
		var zg_seen_res: Dictionary = pred_zg.call("get_latest_result") if pred_zg != null else {}
		_note(zg_in_view_seen and not zg_seen_cg and bool(zg_arc.get("alive")) and String(zg_seen_res.get("outcome", "")) != "target_killed",
			"zero_g_seen_blocks_parity_ArcSentinel",
			"in_view=%s cg=%s alive=%s pred=%s" % [str(zg_in_view_seen), str(zg_seen_cg), str(zg_arc.get("alive")), String(zg_seen_res.get("outcome", ""))])

		# 8B. Rolled + pitched zero-G basis turned ~105 deg away -> out of frustum -> slash_left predicts target_killed & triggers CG
		while bool(pl_zg.rig.get("is_attacking")):
			await process_frame
		OS.delay_msec(110)
		epos_zg = zg_arc.rig.global_position
		_teleport_player(lv_zg, pl_zg, epos_zg + Vector3(0.0, 0.0, 1.35))
		pl_zg.zero_g_velocity = Vector3.ZERO
		var flank_basis := (Basis(Vector3.UP, -deg_to_rad(105.0)) * Basis(Vector3.RIGHT, deg_to_rad(8.0)) * Basis(Vector3.FORWARD, deg_to_rad(18.0))).orthonormalized()
		if cm_zg != null:
			cm_zg.zero_g_basis = flank_basis
			cm_zg.yaw = -deg_to_rad(105.0)
			cm_zg.pitch = 0.0
		if "zero_g_rot" in pl_zg:
			pl_zg.zero_g_rot = flank_basis
		pl_zg.rig.global_transform = Transform3D(flank_basis * Basis.from_scale(pl_zg.rig.scale), pl_zg.rig.global_position)
		pl_zg.rig.heading = -deg_to_rad(105.0)
		await process_frame
		pl_zg.call("_attack", "slash_left")
		var res_zg_arc := await _wait_cg_completion(cg_zg, zg_arc, pl_zg, 360)
		var pr_zg_arc: Dictionary = pred_zg.call("get_latest_result") if pred_zg != null else {}
		_note(bool(res_zg_arc["saw_cg"]) and bool(res_zg_arc["enemy_dead"]) and String(pr_zg_arc.get("outcome", "")) == "target_killed",
			"zero_g_parity_ArcSentinel_3d_basis",
			"cg=%s dead=%s pred=%s" % [str(res_zg_arc["saw_cg"]), str(res_zg_arc["enemy_dead"]), String(pr_zg_arc.get("outcome", ""))])

		# 8C. Zero-G ShardPhantom parity (seen-blocks + flanking kill in space_hull)
		if lv_zg.has_method("_spawn_phantom"):
			var ph_pos := epos_zg + Vector3(0.0, 22.0, 0.0)
			var zg_ph: Node = lv_zg.call("_spawn_phantom", ph_pos)
			w0_zg.append(zg_ph)
			zg_ph.hp = 1.0
			# Teleport player nearby and wait until ShardPhantom finishes assembling
			_teleport_player(lv_zg, pl_zg, ph_pos + Vector3(0.0, 0.0, 6.0))
			pl_zg.zero_g_velocity = Vector3.ZERO
			for _f in 120:
				await process_frame
				var prig_ph: Variant = zg_ph.get("rig")
				if prig_ph != null and prig_ph.has_method("is_assembled") and bool(prig_ph.call("is_assembled")):
					break
			OS.delay_msec(110)
			var ph_cur: Vector3 = zg_ph.rig.global_position
			_teleport_player(lv_zg, pl_zg, ph_cur + Vector3(0.0, 0.0, 1.35))
			pl_zg.zero_g_velocity = Vector3.ZERO
			var ph_flank := (Basis(Vector3.UP, -deg_to_rad(105.0)) * Basis(Vector3.FORWARD, deg_to_rad(12.0))).orthonormalized()
			if cm_zg != null:
				cm_zg.zero_g_basis = ph_flank
				cm_zg.yaw = -deg_to_rad(105.0)
				cm_zg.pitch = 0.0
			if "zero_g_rot" in pl_zg:
				pl_zg.zero_g_rot = ph_flank
			pl_zg.rig.global_transform = Transform3D(ph_flank * Basis.from_scale(pl_zg.rig.scale), pl_zg.rig.global_position)
			pl_zg.rig.heading = -deg_to_rad(105.0)
			await process_frame
			pl_zg.call("_attack", "slash_left")
			var res_zg_ph := await _wait_cg_completion(cg_zg, zg_ph, pl_zg, 360)
			var pr_zg_ph: Dictionary = pred_zg.call("get_latest_result") if pred_zg != null else {}
			_note(bool(res_zg_ph["saw_cg"]) and bool(res_zg_ph["enemy_dead"]) and String(pr_zg_ph.get("outcome", "")) == "target_killed",
				"zero_g_parity_ShardPhantom",
				"cg=%s dead=%s pred=%s" % [str(res_zg_ph["saw_cg"]), str(res_zg_ph["enemy_dead"]), String(pr_zg_ph.get("outcome", ""))])

	# 9. Next-frame camera-turn vision-unblock prediction + rewind to original action start (t, not t+k)
	# 9A. Slash started at frame t while ArcSentinel IS in view -> camera turns away at t+2 -> predicts target_killed, triggers CG, rewinds to t
	var ctx_nt := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_nt: Node = ctx_nt["level"]
	var pl_nt: Node = ctx_nt["player"]
	var cm_nt: Node = ctx_nt["cam"]
	var sc_nt: Node = ctx_nt["scene"]
	var cg_nt := _get_wave_cg(sc_nt)
	var pred_nt := _get_predictor(sc_nt)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", true)
	var arc_nt := _isolate_enemy(lv_nt, "enemy_id", "arc_sentinel")
	if arc_nt != null:
		arc_nt.hp = 1.0
		OS.delay_msec(110)
		# Place player near ArcSentinel with enemy in view at action start t (0.05s windup on slash_left)!
		_place_flanking_strike(lv_nt, pl_nt, cm_nt, arc_nt, 1.35, 15.0)
		var to_nt: Vector3 = (arc_nt.rig.global_position - pl_nt.rig.global_position).normalized()
		var face_nt := atan2(-to_nt.x, -to_nt.z)
		await process_frame
		await process_frame
		var seen_at_t := bool(arc_nt.call("is_in_view", cm_nt.camera)) if (cm_nt != null and arc_nt.has_method("is_in_view")) else false
		var tick_at_t := int(sc_nt.get("sim_tick"))
		pl_nt.call("_attack", "slash_left")
		# Wait 1 frame (t+1) while enemy is still in view (frame-t prediction must NOT trigger CG!)
		await process_frame
		var cg_before_turn := bool(cg_nt.get("active")) if cg_nt != null else false
		# Now turn camera 100 deg away at t+1 so enemy leaves view while slash_left (0.05s windup) lands squarely!
		cm_nt.yaw = face_nt - deg_to_rad(100.0)
		cm_nt.pitch = -0.05
		var saw_cg_nt := false
		var cg_pb_tick := -1
		var cg_trig_tick := -1
		var cg_rew_ticks := 0
		var cg_caus_tick := -1
		for _f in 360:
			await process_frame
			if cg_nt != null and bool(cg_nt.get("active")):
				if not saw_cg_nt:
					saw_cg_nt = true
					cg_pb_tick = int(cg_nt.get("playback_start_tick"))
					cg_trig_tick = int(cg_nt.get("trigger_tick"))
					cg_rew_ticks = int(cg_nt.get("rewind_ticks"))
					cg_caus_tick = int(cg_nt.get("causal_start_tick"))
			elif saw_cg_nt:
				break
		if cg_nt != null and bool(cg_nt.get("active")):
			cg_nt.call("abort_and_restore")
		var nt_res: Dictionary = pred_nt.call("get_latest_result") if pred_nt != null else {}
		var nt_ok := seen_at_t and not cg_before_turn and saw_cg_nt and not bool(arc_nt.get("alive")) \
			and String(nt_res.get("outcome", "")) == "target_killed" \
			and cg_caus_tick <= tick_at_t + 1 and cg_pb_tick == cg_caus_tick \
			and cg_trig_tick > cg_caus_tick and cg_rew_ticks > 0
		_note(nt_ok, "next_frame_cam_turn_slash_rewind_to_t",
			"seen_t=%s cg_pre=%s cg=%s dead=%s pred=%s t0=%d caus=%d pb=%d trig=%d rew=%d" % [
				str(seen_at_t), str(cg_before_turn), str(saw_cg_nt), str(not bool(arc_nt.get("alive"))),
				String(nt_res.get("outcome", "")), tick_at_t, cg_caus_tick, cg_pb_tick, cg_trig_tick, cg_rew_ticks])

	# 9B. Parry started at frame t while WheelSentry IS in view (archer.parry_counter=true) -> camera turns away -> predicts target_killed & rewinds to t
	var ctx_np := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_np: Node = ctx_np["level"]
	var pl_np: Node = ctx_np["player"]
	var cm_np: Node = ctx_np["cam"]
	var pr_np = ctx_np["proj"]
	var sc_np: Node = ctx_np["scene"]
	var cg_np := _get_wave_cg(sc_np)
	var pred_np := _get_predictor(sc_np)
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("parry.auto_aim", true)
	_session().set_game_param("archer.parry_counter", true)
	var wheel_np := _isolate_enemy(lv_np, "kind", "archer")
	if wheel_np != null and pr_np != null:
		wheel_np.hp = 1.0
		var wpos_np := Vector3(0.0, 0.0, -18.0)
		var ppos_np := Vector3(0.0, 0.0, 0.0)
		wheel_np.global_position = wpos_np
		if wheel_np.get("rig") != null:
			wheel_np.rig.position = Vector3.ZERO
			wheel_np.rig.global_position = wpos_np
		_teleport_player(lv_np, pl_np, ppos_np)
		cm_np.yaw = 0.0
		cm_np.pitch = -0.05
		await process_frame
		await process_frame
		var seen_np_t := bool(wheel_np.call("is_in_view", cm_np.camera)) if wheel_np.has_method("is_in_view") else false
		OS.delay_msec(110)
		await process_frame
		var chest_np := ppos_np + Vector3(0.0, 2.2, 0.0)
		var spawn_np := chest_np + Vector3(0.0, 0.0, -5.2)
		var it_np: Dictionary = pr_np.call("spawn_arrow", spawn_np, (chest_np - spawn_np).normalized(), 26.0, 1.0, "enemy")
		it_np["shooter"] = wheel_np
		var tick_np_t := int(sc_np.get("sim_tick"))
		pl_np.call("_begin_parry")
		await process_frame
		var cg_np_pre := bool(cg_np.get("active")) if cg_np != null else false
		# Turn camera 135 deg away so WheelSentry leaves view and stops countering reflected bolt!
		cm_np.yaw = -deg_to_rad(135.0)
		cm_np.pitch = -0.05
		var saw_cg_np := false
		var np_branch := ""
		var np_pb_tick := -1
		var np_trig_tick := -1
		var np_rew_ticks := 0
		var np_caus_tick := -1
		for _f in 600:
			await process_frame
			if cg_np != null and bool(cg_np.get("active")):
				if not saw_cg_np:
					saw_cg_np = true
					np_branch = String(cg_np.get("branch"))
					np_pb_tick = int(cg_np.get("playback_start_tick"))
					np_trig_tick = int(cg_np.get("trigger_tick"))
					np_rew_ticks = int(cg_np.get("rewind_ticks"))
					np_caus_tick = int(cg_np.get("causal_start_tick"))
			elif saw_cg_np:
				break
		if cg_np != null and bool(cg_np.get("active")):
			cg_np.call("abort_and_restore")
		var np_res: Dictionary = pred_np.call("get_latest_result") if pred_np != null else {}
		var np_ok := seen_np_t and not cg_np_pre and saw_cg_np and np_branch == "parry" \
			and not bool(wheel_np.get("alive")) and String(np_res.get("outcome", "")) == "target_killed" \
			and np_caus_tick <= tick_np_t + 1 and np_pb_tick == np_caus_tick \
			and np_trig_tick > np_caus_tick and np_rew_ticks > 0
		_note(np_ok, "next_frame_cam_turn_parry_rewind_to_t",
			"seen_t=%s cg_pre=%s cg=%s br=%s dead=%s pred=%s t0=%d caus=%d pb=%d trig=%d rew=%d" % [
				str(seen_np_t), str(cg_np_pre), str(saw_cg_np), np_branch, str(not bool(wheel_np.get("alive"))),
				String(np_res.get("outcome", "")), tick_np_t, np_caus_tick, np_pb_tick, np_trig_tick, np_rew_ticks])

	# 10. Single-source unification regressions:
	# 10A. space_hull Wave 0 68-deg edge angle (old 64-75 deg hurtbox-bloat blind zone) -> SimVisionCore exact parity & CG
	var ctx_w0e := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv_w0e: Node = ctx_w0e["level"]
	var pl_w0e: Node = ctx_w0e["player"]
	var cm_w0e: Node = ctx_w0e["cam"]
	var sc_w0e: Node = ctx_w0e["scene"]
	var cg_w0e := _get_wave_cg(sc_w0e)
	var pred_w0e := _get_predictor(sc_w0e)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", true)
	var w0_units: Array = lv_w0e.get("_wave_units")[0] if (lv_w0e != null and lv_w0e.get("_wave_units") is Array and not (lv_w0e.get("_wave_units") as Array).is_empty()) else []
	if w0_units.size() >= 2:
		# Kill 1st Wave-0 ArcSentinel; test 2nd at 68 deg off camera forward (outside visual mesh, inside old inflated capsule)
		var arc0: Node = w0_units[0]
		var arc1: Node = w0_units[1]
		arc0.alive = false
		if arc0.has_method("finish_death"):
			arc0.call("finish_death", 1.0)
		arc1.hp = 1.0
		# Stay near Wave 0's bow spawn so Wave 1's Z trigger does not fire!
		var epos_e: Vector3 = arc1.rig.global_position if arc1.get("rig") != null else arc1.global_position
		epos_e.y = maxf(epos_e.y, 120.0)
		arc1.global_position = epos_e
		if arc1.get("rig") != null:
			arc1.rig.global_position = epos_e
		if "zero_g_vel" in arc1:
			arc1.zero_g_vel = Vector3.ZERO
		# Place player at -X so enemy is at +X; camera faces +22 deg from +Z (68 deg off +X) so slash_right (+X_rig) lands squarely!
		var ppos_e := epos_e + Vector3(-1.85, 0.0, 0.0)
		_teleport_player(lv_w0e, pl_w0e, ppos_e)
		pl_w0e.zero_g_velocity = Vector3.ZERO
		var edge_yaw := deg_to_rad(-22.0) # -Z rotated -22 deg around Y -> 68 deg away from +X
		var edge_b := Basis(Vector3.UP, edge_yaw).orthonormalized()
		if cm_w0e != null:
			cm_w0e.zero_g_basis = edge_b
			cm_w0e.yaw = edge_yaw
			cm_w0e.pitch = 0.0
		if "zero_g_rot" in pl_w0e:
			pl_w0e.zero_g_rot = edge_b
		pl_w0e.rig.global_transform = Transform3D(edge_b * Basis.from_scale(pl_w0e.rig.scale), pl_w0e.rig.global_position)
		pl_w0e.rig.heading = edge_yaw
		await process_frame
		await process_frame
		var live_seen_e := bool(arc1.call("is_in_view", cm_w0e.camera)) if (cm_w0e != null and arc1.has_method("is_in_view")) else true
		OS.delay_msec(110)
		pl_w0e.call("_attack", "slash_right")
		var res_w0e := await _wait_cg_completion(cg_w0e, arc1, pl_w0e, 360)
		var pr_w0e: Dictionary = pred_w0e.call("get_latest_result") if pred_w0e != null else {}
		_note(not live_seen_e and bool(res_w0e["saw_cg"]) and bool(res_w0e["enemy_dead"]) and String(pr_w0e.get("outcome", "")) == "target_killed",
			"space_hull_wave0_edge_angle_exact_vision_cg",
			"live_seen=%s cg=%s dead=%s pred=%s" % [str(live_seen_e), str(res_w0e["saw_cg"]), str(res_w0e["enemy_dead"]), String(pr_w0e.get("outcome", ""))])

	# 10B. space_hull Wave 0 single-swing double-kill (2 -> 0 in one spin) triggers CG via always-on lookahead
	var ctx_dk := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv_dk: Node = ctx_dk["level"]
	var pl_dk: Node = ctx_dk["player"]
	var cm_dk: Node = ctx_dk["cam"]
	var sc_dk: Node = ctx_dk["scene"]
	var cg_dk := _get_wave_cg(sc_dk)
	var pred_dk := _get_predictor(sc_dk)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", true)
	var w0_dk: Array = lv_dk.get("_wave_units")[0] if (lv_dk != null and lv_dk.get("_wave_units") is Array and not (lv_dk.get("_wave_units") as Array).is_empty()) else []
	if w0_dk.size() >= 2:
		var a0: Node = w0_dk[0]
		var a1: Node = w0_dk[1]
		a0.hp = 1.0
		a1.hp = 1.0
		# Stay near Wave 0's bow spawn so Wave 1's Z trigger does not fire!
		var p_dk: Vector3 = a0.rig.global_position if a0.get("rig") != null else a0.global_position
		p_dk.y = maxf(p_dk.y, 120.0)
		# Place BOTH Wave-0 enemies behind the player (+Z) within spin reach, camera looking -Z (both unseen)
		var p_a0 := p_dk + Vector3(-0.6, 0.0, 1.8)
		var p_a1 := p_dk + Vector3(0.6, 0.0, 2.2)
		a0.global_position = p_a0
		if a0.get("rig") != null:
			a0.rig.global_position = p_a0
		if "zero_g_vel" in a0:
			a0.zero_g_vel = Vector3.ZERO
		a1.global_position = p_a1
		if a1.get("rig") != null:
			a1.rig.global_position = p_a1
		if "zero_g_vel" in a1:
			a1.zero_g_vel = Vector3.ZERO
		_teleport_player(lv_dk, pl_dk, p_dk)
		pl_dk.zero_g_velocity = Vector3.ZERO
		if cm_dk != null:
			cm_dk.zero_g_basis = Basis.IDENTITY
			cm_dk.yaw = 0.0
			cm_dk.pitch = 0.0
		if "zero_g_rot" in pl_dk:
			pl_dk.zero_g_rot = Basis.IDENTITY
		pl_dk.rig.global_transform = Transform3D(Basis.from_scale(pl_dk.rig.scale), pl_dk.rig.global_position)
		pl_dk.rig.heading = 0.0
		await process_frame
		await process_frame
		var alive_before_dk := int(lv_dk.call("current_wave_alive_count"))
		OS.delay_msec(110)
		pl_dk.call("_attack", "spin")
		var res_dk := await _wait_cg_completion(cg_dk, a1, pl_dk, 360)
		var alive_after_dk := int(lv_dk.call("current_wave_alive_count"))
		var pr_dk: Dictionary = pred_dk.call("get_latest_result") if pred_dk != null else {}
		_note(alive_before_dk == 2 and alive_after_dk == 0 and bool(res_dk["saw_cg"]) and String(pr_dk.get("outcome", "")) == "target_killed",
			"space_hull_wave0_double_kill_same_swing_cg",
			"before=%d after=%d cg=%s pred=%s" % [alive_before_dk, alive_after_dk, str(res_dk["saw_cg"]), String(pr_dk.get("outcome", ""))])

	# 10D. Staggered multi-kill: second enemy is reached several ticks after the first while the
	# player drifts through the spin. Both must die (no seen-block on the 2nd, CG targets the LAST kill).
	var ctx_sk := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv_sk: Node = ctx_sk["level"]
	var pl_sk: Node = ctx_sk["player"]
	var cm_sk: Node = ctx_sk["cam"]
	var sc_sk: Node = ctx_sk["scene"]
	var cg_sk := _get_wave_cg(sc_sk)
	var pred_sk := _get_predictor(sc_sk)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", true)
	var w0_sk: Array = lv_sk.get("_wave_units")[0] if (lv_sk != null and lv_sk.get("_wave_units") is Array and not (lv_sk.get("_wave_units") as Array).is_empty()) else []
	if w0_sk.size() >= 2:
		var s0: Node = w0_sk[0]
		var s1: Node = w0_sk[1]
		s0.hp = 1.0
		s1.hp = 1.0
		var p_sk: Vector3 = s0.rig.global_position if s0.get("rig") != null else s0.global_position
		p_sk.y = maxf(p_sk.y, 120.0)
		var q0 := p_sk + Vector3(-0.6, 0.0, 1.6)
		var q1 := p_sk + Vector3(0.7, 0.0, 2.9)
		for pair in [[s0, q0], [s1, q1]]:
			var sn: Node = pair[0]
			sn.global_position = pair[1]
			if sn.get("rig") != null:
				sn.rig.global_position = pair[1]
			if "zero_g_vel" in sn:
				sn.zero_g_vel = Vector3.ZERO
		_teleport_player(lv_sk, pl_sk, p_sk)
		pl_sk.zero_g_velocity = Vector3(0.0, 0.0, 5.0)
		if cm_sk != null:
			cm_sk.zero_g_basis = Basis.IDENTITY
			cm_sk.yaw = 0.0
			cm_sk.pitch = 0.0
		if "zero_g_rot" in pl_sk:
			pl_sk.zero_g_rot = Basis.IDENTITY
		pl_sk.rig.global_transform = Transform3D(Basis.from_scale(pl_sk.rig.scale), pl_sk.rig.global_position)
		pl_sk.rig.heading = 0.0
		await process_frame
		await process_frame
		var alive_before_sk := int(lv_sk.call("current_wave_alive_count"))
		OS.delay_msec(110)
		pl_sk.call("_attack", "spin")
		var res_sk := await _wait_cg_completion(cg_sk, s1, pl_sk, 360)
		var alive_after_sk := int(lv_sk.call("current_wave_alive_count"))
		var pr_sk: Dictionary = pred_sk.call("get_latest_result") if pred_sk != null else {}
		_note(alive_before_sk == 2 and alive_after_sk == 0 and not bool(s0.get("alive")) and not bool(s1.get("alive")) and bool(res_sk["saw_cg"]) and not bool(cg_sk.get("active")),
			"space_hull_staggered_multi_kill_all_die_cg",
			"before=%d after=%d s0=%s s1=%s cg=%s pred=%s" % [alive_before_sk, alive_after_sk, str(s0.get("alive")), str(s1.get("alive")), str(res_sk["saw_cg"]), String(pr_sk.get("outcome", ""))])

	# 10C. Unconditional AABB broadphase -> exact mesh fine ranged hit parity (normal non-CG gameplay)
	var DeathFracScript: Script = load("res://core/death_fracture.gd")
	var SimProjScript: Script = load("res://core/sim_projectile_core.gd")
	var ctx_em := await _open_wait(Catalog.index_for_id("galleria"))
	var lv_em: Node = ctx_em["level"]
	var pl_em: Node = ctx_em["player"]
	var ws_em := _isolate_enemy(lv_em, "kind", "archer")
	if ws_em != null and DeathFracScript != null and SimProjScript != null:
		var pod_parts: Array = DeathFracScript.call("extract_pod_mesh_parts", ws_em, ws_em.rig, false)
		var rig_xf: Transform3D = ws_em.rig.global_transform
		var world_aabb: AABB = SimProjScript.call("compute_world_aabb_pod", rig_xf, pod_parts)
		var c_ws: Vector3 = world_aabb.get_center()
		# Centerline ray MUST hit both live sweep_exact_mesh & POD check_ranged_hit_exact_pod
		var r_a := c_ws + Vector3(0.0, 0.0, 4.0)
		var r_b := c_ws + Vector3(0.0, 0.0, -4.0)
		var live_hit: Dictionary = DeathFracScript.call("sweep_exact_mesh", ws_em, r_a, r_b, 0.06, false)
		var pod_hit: Dictionary = SimProjScript.call("check_ranged_hit_exact_pod", r_a, r_b, 0.06, false, world_aabb, rig_xf, pod_parts, [])
		# Corner ray inside AABB but missing actual WheelSentry mesh MUST miss in both live & POD!
		var corner_off := Vector3(world_aabb.size.x * 0.47, world_aabb.size.y * 0.47, 0.0)
		var m_a := c_ws + corner_off + Vector3(0.0, 0.0, 4.0)
		var m_b := c_ws + corner_off + Vector3(0.0, 0.0, -4.0)
		var live_miss: Dictionary = DeathFracScript.call("sweep_exact_mesh", ws_em, m_a, m_b, 0.06, false)
		var pod_miss: Dictionary = SimProjScript.call("check_ranged_hit_exact_pod", m_a, m_b, 0.06, false, world_aabb, rig_xf, pod_parts, [])
		# Player (Vesper) FP-hidden body meshes MUST also be extracted with ignore_visibility=true
		var pl_parts: Array = DeathFracScript.call("extract_pod_mesh_parts", pl_em, pl_em.rig, true)
		var em_ok := not pod_parts.is_empty() and not pl_parts.is_empty() \
			and bool(live_hit.get("has_mesh", false)) and bool(live_hit.get("hit", false)) and bool(pod_hit.get("hit", false)) \
			and (not bool(live_miss.get("hit", true))) and (not bool(pod_miss.get("hit", true)))
		_note(em_ok, "exact_mesh_ranged_hit_live_pod_parity",
			"ws_parts=%d pl_parts=%d hit=%s/%s miss=%s/%s" % [
				pod_parts.size(), pl_parts.size(),
				str(live_hit.get("hit")), str(pod_hit.get("hit")),
				str(live_miss.get("hit")), str(pod_miss.get("hit"))])

	print("==== prediction_parity_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
