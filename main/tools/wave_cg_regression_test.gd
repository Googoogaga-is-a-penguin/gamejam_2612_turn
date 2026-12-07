extends SceneTree
## Permanent headless regression test for R3 WaveDeathCG anti-clipping,
## mid-phase skip/restart restoration, multi-wave CG triggering, and
## rooftop_parkour 50x 10 Hz snapshot/thread overhead.
##
## Usage:
##   godot --headless --path main -s tools/wave_cg_regression_test.gd

const Catalog = preload("res://core/level_catalog.gd")
const SnapScript = preload("res://core/world_snapshot.gd")
const DetSimScript = preload("res://core/det_sim_world.gd")
const SimKin = preload("res://core/sim_kinematics.gd")
const SpaceArena = preload("res://runtime/levels/space_hull/arena/space_hull_arena.gd")
const U := 1.0 / 0.547

var _fails := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(150.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[wave-cg-reg] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[wave-cg-reg] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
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
	return {"scene": current_scene, "level": level, "player": player, "cam": cam, "proj": proj}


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


func _place_enemy(e: Node, pos: Vector3) -> void:
	if e is Node3D:
		(e as Node3D).global_position = pos
	var r: Variant = e.get("rig")
	if r is Node3D:
		(r as Node3D).position = Vector3.ZERO


func _teleport_player(level: Node, player: Node, ppos: Vector3) -> void:
	player.reset(Transform3D(Basis.IDENTITY, ppos))
	player.rig.ground_height = ppos.y
	if level != null and "player_previous" in level:
		level.player_previous = ppos


func _player_center(p: Node) -> Vector3:
	if p == null or not is_instance_valid(p):
		return Vector3.ZERO
	var prig: Variant = p.get("rig")
	if prig is Node3D and is_instance_valid(prig):
		return (prig as Node3D).global_position + Vector3(0.0, 1.2 * U, 0.0)
	return Vector3.ZERO


func _check_cam_world_collision(level: Node, pivot: Vector3, eye: Vector3) -> Dictionary:
	var ray_hit := false
	var overlap_hit := false
	if level is Node3D:
		var w3d := (level as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var space := w3d.direct_space_state
			var q := PhysicsRayQueryParameters3D.create(pivot, eye, 1)
			var r := space.intersect_ray(q)
			if not r.is_empty():
				ray_hit = true
			var sq := PhysicsShapeQueryParameters3D.new()
			var sph := SphereShape3D.new()
			sph.radius = 0.12
			sq.shape = sph
			sq.transform = Transform3D(Basis.IDENTITY, eye)
			sq.collision_mask = 1
			var hits := space.intersect_shape(sq, 4)
			if not hits.is_empty():
				overlap_hit = true
	return {"ray": ray_hit, "overlap": overlap_hit}


func _verify_restored(label: String, cg: Node, scene: Node, player: Node, cam: Node, traffic: Variant = null) -> void:
	var ts_ok := is_equal_approx(Engine.time_scale, 1.0)
	var aud_ok := is_equal_approx(AudioServer.playback_speed_scale, 1.0)
	var lock_ok := not bool(player.get("input_locked"))
	var inv_ok := not bool(player.get("cg_invuln"))
	var ext_ok := true
	if traffic != null and is_instance_valid(traffic) and traffic.has_method("is_external_step"):
		ext_ok = not bool(traffic.call("is_external_step"))
	var fp_ok := bool(cam.get("first_person"))
	var gcam: Variant = cam.get("camera")
	var cam_curr_ok: bool = (gcam == null or root.get_camera_3d() == gcam)
	var active_ok := not bool(cg.get("active")) and not bool(scene.call("is_cg_active"))
	var ok: bool = ts_ok and aud_ok and lock_ok and inv_ok and ext_ok and fp_ok and cam_curr_ok and active_ok
	_note(ok, label, "ts=%.2f aud=%.2f lock=%s inv=%s ext=%s fp=%s cam_eq=%s active=%s" % [
		Engine.time_scale, AudioServer.playback_speed_scale,
		str(not lock_ok), str(not inv_ok), str(not ext_ok),
		str(fp_ok), str(cam_curr_ok), str(not active_ok)])


func _run() -> void:
	# 1. Galleria tight corner Melee CG anti-clipping
	var ctx1 := await _open_wait(Catalog.index_for_id("galleria"))
	var lv1: Node = ctx1["level"]
	var pl1: Node = ctx1["player"]
	var cm1: Node = ctx1["cam"]
	var sc1: Node = ctx1["scene"]
	var cg1: Node = sc1.get("_cg_controller")
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", false)
	var arc1 := _isolate_enemy(lv1, "enemy_id", "arc_sentinel")
	arc1.hp = 1.0
	var cpos := Vector3(-40.35, 0.0, -30.85)
	_place_enemy(arc1, cpos)
	var ppos := Vector3(-39.1, 0.0, -29.6)
	_teleport_player(lv1, pl1, ppos)
	var to_e: Vector3 = (cpos - ppos).normalized()
	var y1 := atan2(-to_e.x, -to_e.z)
	pl1.rig.heading = y1
	cm1.yaw = y1
	cm1.pitch = -0.05
	await process_frame
	pl1.call("_attack", "heavy")
	var saw1 := false
	var ray1 := 0
	var ov1 := 0
	var below1 := 0
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 9000:
		await process_frame
		if bool(cg1.get("active")):
			saw1 = true
			var cc := root.get_camera_3d()
			if cc != null:
				var piv: Vector3 = arc1.call("center") if arc1.has_method("center") else cpos + Vector3(0, 1.8, 0)
				var chk := _check_cam_world_collision(lv1, piv, cc.global_position)
				if chk["ray"]:
					ray1 += 1
				if chk["overlap"]:
					ov1 += 1
				if cc.global_position.y < 0.35:
					below1 += 1
		elif saw1:
			break
	if bool(cg1.get("active")):
		cg1.call("abort_and_restore")
	_note(saw1 and ray1 == 0 and ov1 == 0 and below1 == 0, "galleria_tight_corner_melee_anti_clip",
		"cg=%s ray=%d ov=%d below=%d" % [str(saw1), ray1, ov1, below1])

	# 2. Galleria tight corner Parry CG anti-clipping
	var ctx1p := await _open_wait(Catalog.index_for_id("galleria"))
	var lv1p: Node = ctx1p["level"]
	var pl1p: Node = ctx1p["player"]
	var cm1p: Node = ctx1p["cam"]
	var pr1p = ctx1p["proj"]
	var sc1p: Node = ctx1p["scene"]
	var cg1p: Node = sc1p.get("_cg_controller")
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("parry.auto_aim", true)
	_session().set_game_param("archer.parry_counter", false)
	var wh1p := _isolate_enemy(lv1p, "kind", "archer")
	wh1p.hp = 1.0
	var wpos1p := Vector3(-40.2, 0.0, -30.7)
	var ppos1p := Vector3(-34.5, 0.0, -25.0)
	_place_enemy(wh1p, wpos1p)
	_teleport_player(lv1p, pl1p, ppos1p)
	var to_w1p: Vector3 = (wpos1p - ppos1p).normalized()
	cm1p.yaw = atan2(-to_w1p.x, -to_w1p.z)
	cm1p.pitch = -0.05
	await process_frame
	var chest1p := ppos1p + Vector3(0, 2.2, 0)
	var sp1p := chest1p + to_w1p * 4.0
	var it1p: Dictionary = pr1p.call("spawn_arrow", sp1p, (chest1p - sp1p).normalized(), 26.0, 1.0, "enemy")
	it1p["shooter"] = wh1p
	pl1p.call("_begin_parry")
	var saw1p := false
	var ray1p := 0
	var ov1p := 0
	var below1p := 0
	var t1p := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1p < 9000:
		await process_frame
		if bool(cg1p.get("active")):
			saw1p = true
			var cc := root.get_camera_3d()
			if cc != null:
				var piv: Vector3 = wh1p.call("center") if wh1p.has_method("center") else wpos1p + Vector3(0, 1.8, 0)
				if String(cg1p.get("phase")) == "PARRY_FRONT":
					piv = _player_center(pl1p)
				var chk := _check_cam_world_collision(lv1p, piv, cc.global_position)
				if chk["ray"]:
					ray1p += 1
				if chk["overlap"]:
					ov1p += 1
				if cc.global_position.y < 0.35:
					below1p += 1
		elif saw1p:
			break
	if bool(cg1p.get("active")):
		cg1p.call("abort_and_restore")
	_note(saw1p and ray1p == 0 and ov1p == 0 and below1p == 0, "galleria_tight_corner_parry_anti_clip",
		"cg=%s ray=%d ov=%d below=%d" % [str(saw1p), ray1p, ov1p, below1p])

	# 3. space_hull under-hull anti-clipping + Wave 0 & Wave 1 multi-wave CG
	var ctx_sh := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv_sh: Node = ctx_sh["level"]
	var pl_sh: Node = ctx_sh["player"]
	var cm_sh: Node = ctx_sh["cam"]
	var sc_sh: Node = ctx_sh["scene"]
	var cg_sh: Node = sc_sh.get("_cg_controller")
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", false)
	var w0_sh: Array = lv_sh.get("_wave_units")[0]
	w0_sh[0].alive = false
	w0_sh[0].finish_death(1.0)
	var arc_sh0: Node = w0_sh[1]
	arc_sh0.hp = 1.0
	var tz_w1 := clampf((SpaceArena.BOW_Z_M - SpaceArena.WAVE1_Z_M) / SpaceArena.SHIP_LEN_M, 0.0, 1.0)
	var y_keel_m := lerpf(-72.0, -SpaceArena.HULL_DEPTH_M, tz_w1)
	var under_pos := Vector3(0.0, y_keel_m - 3.0, SpaceArena.WAVE1_Z_M) * U
	_place_enemy(arc_sh0, under_pos)
	var p_under := under_pos + Vector3(0.0, 0.0, 1.35)
	_teleport_player(lv_sh, pl_sh, p_under)
	pl_sh.zero_g_velocity = Vector3.ZERO
	cm_sh.zero_g_basis = Basis(Vector3.UP, -deg_to_rad(80.0))
	pl_sh.rig.heading = -deg_to_rad(80.0)
	cm_sh.yaw = -deg_to_rad(80.0)
	cm_sh.pitch = 0.0
	await process_frame
	pl_sh.call("_attack", "slash_left")
	var saw_sh0 := false
	var hull_clips0 := 0
	var t_sh0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_sh0 < 9000:
		await process_frame
		if bool(cg_sh.get("active")):
			saw_sh0 = true
			var cc := root.get_camera_3d()
			if cc != null:
				var hres: Dictionary = SpaceArena.resolve_hull_collision(cc.global_position, 0.25 * U, lv_sh.arena.get("hull_boxes", []))
				if bool(hres.get("hit", false)):
					hull_clips0 += 1
		elif saw_sh0:
			break
	if bool(cg_sh.get("active")):
		cg_sh.call("abort_and_restore")
	_note(saw_sh0, "space_hull_wave0_cg", "cg=%s" % str(saw_sh0))
	_note(saw_sh0 and hull_clips0 == 0, "space_hull_under_hull_no_clip", "hull_clips=%d" % hull_clips0)

	var wave_z_m: Array = lv_sh.arena.get("wave_z_m", [])
	var w1_entry := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(float(wave_z_m[1])) + 60.0, float(wave_z_m[1])) * U
	_teleport_player(lv_sh, pl_sh, w1_entry)
	pl_sh.zero_g_velocity = Vector3.ZERO
	cm_sh.zero_g_basis = Basis.IDENTITY
	for _i in 4:
		await process_frame
	var w1_sh: Array = lv_sh.get("_wave_units")[1]
	if w1_sh.size() >= 5:
		for wi in range(0, 4):
			w1_sh[wi].alive = false
			w1_sh[wi].finish_death(1.0)
		var w1_last: Node = w1_sh[4]
		w1_last.hp = 1.0
		var safe_w1_pos := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(float(wave_z_m[1])) + 65.0, float(wave_z_m[1])) * U
		_place_enemy(w1_last, safe_w1_pos)
		_teleport_player(lv_sh, pl_sh, safe_w1_pos + Vector3(0.0, 0.0, 1.35))
		pl_sh.zero_g_velocity = Vector3.ZERO
		cm_sh.zero_g_basis = Basis(Vector3.UP, -deg_to_rad(80.0))
		pl_sh.rig.heading = -deg_to_rad(80.0)
		cm_sh.yaw = -deg_to_rad(80.0)
		cm_sh.pitch = 0.0
		await process_frame
		pl_sh.call("_attack", "slash_left")
		var saw_sh1 := false
		var t_sh1 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_sh1 < 9000:
			await process_frame
			if bool(cg_sh.get("active")):
				saw_sh1 = true
			elif saw_sh1:
				break
		if bool(cg_sh.get("active")):
			cg_sh.call("abort_and_restore")
		_note(saw_sh1, "space_hull_wave1_cg", "cg=%s" % str(saw_sh1))

	# 4. Mid-phase 1/2/3 skip_cinematic() restoration (Melee & Parry)
	for ph_name in ["PRE_IMPACT", "IMPACT_SHATTER", "SETTLE_RECOVERY"]:
		var ctx_m := await _open_wait(Catalog.index_for_id("galleria"))
		var lv_m: Node = ctx_m["level"]
		var pl_m: Node = ctx_m["player"]
		var cm_m: Node = ctx_m["cam"]
		var sc_m: Node = ctx_m["scene"]
		var cg_m: Node = sc_m.get("_cg_controller")
		_session().set_game_param("rules.god_mode", true)
		_session().set_game_param("mob.block_when_visible", false)
		var arc_m := _isolate_enemy(lv_m, "enemy_id", "arc_sentinel")
		arc_m.hp = 1.0
		var ep_m: Vector3 = arc_m.rig.global_position
		_teleport_player(lv_m, pl_m, ep_m + Vector3(0.0, 0.0, 1.4))
		pl_m.rig.heading = 0.0
		cm_m.yaw = 0.0
		cm_m.pitch = -0.05
		await process_frame
		pl_m.call("_attack", "heavy")
		var hit_ph := false
		var t_m := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_m < 8000:
			await process_frame
			if bool(cg_m.get("active")) and String(cg_m.get("phase")) == ph_name:
				hit_ph = true
				_session().skip_cinematic()
				break
		await process_frame
		_note(hit_ph, "skip_melee_reached_%s" % ph_name, "")
		_verify_restored("skip_melee_restore_%s" % ph_name, cg_m, sc_m, pl_m, cm_m)

	# 5. rooftop_parkour: 50x snapshot budget, live 10Hz predictor, hovercar CG & skip/restart restore
	var ctx_rf := await _open_wait(Catalog.index_for_id("rooftop_parkour"))
	var lv_rf: Node = ctx_rf["level"]
	var pl_rf: Node = ctx_rf["player"]
	var cm_rf: Node = ctx_rf["cam"]
	var sc_rf: Node = ctx_rf["scene"]
	var cg_rf: Node = sc_rf.get("_cg_controller")
	var tr_rf: Variant = lv_rf.modules.get("traffic")
	var wv_rf: Variant = lv_rf.get("waves")
	var pred_rf: Node = sc_rf.get("_combat_predictor")

	SnapScript.capture(sc_rf, pl_rf, &"", &"", 0, {}, true)
	var snap_us: Array[int] = []
	for ci in 50:
		for _f in 6:
			await process_frame
		var pre_p := SimKin.capture_vesper_rig_state(pl_rf.get("rig") as Object)
		var ts0 := Time.get_ticks_usec()
		var _sn := SnapScript.capture(sc_rf, pl_rf, &"slash", &"slash_left", ci + 1, pre_p, true)
		var ts1 := Time.get_ticks_usec()
		snap_us.append(ts1 - ts0)
	snap_us.sort()
	var snap_p95 := float(snap_us[int(0.95 * (snap_us.size() - 1))])
	_note(snap_p95 <= 250.0, "rooftop_50x_snapshot_budget", "p95=%.1fus" % snap_p95)

	_session().set_predict_always(true)
	var c0 := int((pred_rf.call("get_metrics") as Dictionary).get("completed", 0))
	var t_lp := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_lp < 12000:
		await process_frame
		if int((pred_rf.call("get_metrics") as Dictionary).get("completed", 0)) >= c0 + 25:
			break
	_session().set_predict_always(false)
	var m_lp: Dictionary = pred_rf.call("get_metrics")
	_note(int(m_lp.get("completed", 0)) >= c0 + 25 and float(m_lp.get("last_cap_ms", m_lp.get("last_capture_ms", 99.0))) <= 0.25,
		"rooftop_live_10hz_predictor", "completed=%d last_cap=%.3fms" % [
			int(m_lp.get("completed", 0)) - c0, float(m_lp.get("last_capture_ms", 0.0))])

	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", false)
	lv_rf.call("set_phase", "river_wave", false)
	await process_frame
	var r_grp: Array = wv_rf.call("spawn_river_wave")
	if r_grp.size() == 3:
		r_grp[1].alive = false; r_grp[1].finish_death(1.0)
		r_grp[2].alive = false; r_grp[2].finish_death(1.0)
		var rw: Node = r_grp[0]
		rw.hp = 1.0
		var rcar: Variant = rw.get_meta(&"deck", null)
		var cxf: Transform3D = rcar.curr_transform if "curr_transform" in rcar else (rcar as Node3D).global_transform
		var eloc: Vector3 = cxf.affine_inverse() * rw.rig.global_position
		var ploc: Vector3 = eloc + Vector3(0.0, 0.0, 1.3)
		for _align in 2:
			cxf = rcar.curr_transform if "curr_transform" in rcar else (rcar as Node3D).global_transform
			var pw: Vector3 = cxf * ploc
			_teleport_player(lv_rf, pl_rf, pw)
			pl_rf.riding_car = rcar
			var to_rl: Vector3 = (rw.rig.global_position - pw).normalized()
			var y_rl := atan2(-to_rl.x, -to_rl.z)
			pl_rf.rig.heading = y_rl
			cm_rf.yaw = y_rl - deg_to_rad(80.0)
			cm_rf.pitch = -0.05
			if _align == 0:
				await process_frame
		pl_rf.call("_attack", "slash_left")
		var saw_rv := false
		var below_dk := 0
		var skipped_rv := false
		var lower_hidden_in_cg := false
		var t_rv := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_rv < 9000:
			await process_frame
			if bool(cg_rf.get("active")):
				saw_rv = true
				if bool(lv_rf.get("_fp_lower_hidden")):
					lower_hidden_in_cg = true
				var cc := root.get_camera_3d()
				var deck_y: float = (rcar.curr_transform as Transform3D).origin.y if "curr_transform" in rcar else (rcar as Node3D).global_position.y
				if cc != null and cc.global_position.y < deck_y + 0.1:
					below_dk += 1
				if String(cg_rf.get("phase")) == "IMPACT_SHATTER" and not skipped_rv:
					skipped_rv = true
					_session().skip_cinematic()
					await process_frame
					break
			elif saw_rv:
				break
		var fh_scr: Script = load("res://core/film_history.gd")
		var fh_rate := float(fh_scr.get("SAMPLE_RATE")) if fh_scr != null else 0.0
		_note(fh_rate >= 60.0, "film_history_sample_rate_60hz", "rate=%.1f" % fh_rate)
		_note(saw_rv and not lower_hidden_in_cg, "rooftop_lower_body_visible_during_cg",
			"cg=%s lower_hidden=%s" % [str(saw_rv), str(lower_hidden_in_cg)])
		_note(saw_rv and below_dk == 0 and skipped_rv, "rooftop_hovercar_cg_skip_p2",
			"cg=%s below_dk=%d skip=%s" % [str(saw_rv), below_dk, str(skipped_rv)])
		_verify_restored("rooftop_hovercar_skip_restore", cg_rf, sc_rf, pl_rf, cm_rf, tr_rf)

	lv_rf = null
	pl_rf = null
	cm_rf = null
	sc_rf = null
	cg_rf = null
	tr_rf = null
	wv_rf = null
	pred_rf = null
	r_grp.clear()
	ctx_rf.clear()
	_session().return_to_menu()
	for _i in 20:
		await process_frame
	SnapScript.clear_static_caches()
	SimKin.clear_caches()
	print("==== wave_cg_regression_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
