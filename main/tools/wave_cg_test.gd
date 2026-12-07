extends SceneTree
## Headless QA test for R3: WaveDeathCG & DeathField wave-clear death cinematics.
##
## Usage:
##   godot --headless --path main -s tools/wave_cg_test.gd
##
## Verifies against SPEC.md Section 4:
##   1. Melee CG: 3-phase timescale (>1.0 swing -> slow-mo shatter -> 1.0x settle -> FP restored).
##   2. Parry CG: 3-phase timescale (frontal slow-mo parry -> >1.0 projectile chase ->
##      pre-impact slow-mo -> shatter -> 1.0x settle -> FP restored).
##   3. Anti-clipping camera solver near wall/cover (no wall obstruction between pivot and eye).
##   4. Zero-G space_hull debris settling (gravity_scale=0.0, <= 1.2s settle) & wave-clear CG
##      triggering with EnergyHubs still alive.
##   5. rooftop_parkour multi-wave / hovercar relative-velocity debris settling.
##   6. hangar boss exclusion (supports_wave_death_cg() == false).
##   7. abort_and_restore() cleanup (time_scale, AudioServer, input_locked, cg_invuln, FP view).

const Catalog = preload("res://core/level_catalog.gd")

var _fails := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(150.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[wave-cg] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[wave-cg] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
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


func _get_death_field(level: Node) -> Node:
	if level == null:
		return null
	var df := level.get_node_or_null("DeathField")
	if df != null:
		return df
	if level.get("death_field") != null:
		return level.get("death_field")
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
	player.reset(Transform3D(Basis.IDENTITY, ppos))
	player.rig.ground_height = ppos.y
	if level != null and "player_previous" in level:
		level.player_previous = ppos


func _place_flanking_strike(level: Node, player: Node, cam: Node, target: Node, dist := 1.45) -> void:
	var epos: Vector3 = target.rig.global_position if target.get("rig") != null else target.global_position
	var eyaw := 0.0
	if target.get("rig") != null and target.rig.get("heading") != null:
		eyaw = float(target.rig.get("heading"))
	var e_fwd := Vector3(-sin(eyaw), 0.0, -cos(eyaw)).normalized()
	var ppos := epos - e_fwd * dist
	ppos.y = epos.y
	_teleport_player(level, player, ppos)
	var to_e := (epos - ppos).normalized()
	var face_yaw := atan2(-to_e.x, -to_e.z)
	player.rig.heading = face_yaw
	if cam != null:
		cam.yaw = face_yaw - deg_to_rad(80.0)
		cam.pitch = -0.05


class MockHoverCar:
	extends Node3D
	var world_velocity := Vector3(0.0, 0.0, -32.0)


func _run() -> void:
	var has_cg := ResourceLoader.exists("res://core/wave_death_cg.gd")
	_note(has_cg, "wave_death_cg_script_exists", "")
	if not has_cg:
		print("==== wave_cg_test: FAIL (%d fails) ====" % _fails)
		quit(1)
		return

	# 1. Melee CG 3-phase timescale + FP restore
	var ctx1 := await _open_wait(Catalog.index_for_id("galleria"))
	var lv1: Node = ctx1["level"]
	var pl1: Node = ctx1["player"]
	var cm1: Node = ctx1["cam"]
	var sc1: Node = ctx1["scene"]
	var cg1 := _get_wave_cg(sc1)
	_note(cg1 != null, "galleria_has_wave_cg", "")
	if cg1 == null:
		print("==== wave_cg_test: FAIL (%d fails) ====" % _fails)
		quit(1)
		return

	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", false)
	var arc := _isolate_enemy(lv1, "enemy_id", "arc_sentinel")
	arc.hp = 1.0
	_place_flanking_strike(lv1, pl1, cm1, arc, 1.4)
	if cm1 != null:
		var to_arc: Vector3 = (arc.get("rig").global_position - pl1.get("rig").global_position).normalized()
		var yaw_arc := atan2(-to_arc.x, -to_arc.z)
		cm1.yaw = yaw_arc
		pl1.rig.heading = yaw_arc
	await process_frame
	# Use "heavy" (0.46s windup) so Phase 1 (>1.0x) is distinctly observable before shatter
	pl1.call("_attack", "heavy")
	var saw_cg1 := false
	var saw_pre_075 := false
	var saw_slow1 := false
	var saw_settle1 := false
	var saw_third_person1 := false
	var min_ts1 := 99.0
	var max_pre_ts1 := 0.0
	var melee_arc_dist := {"PRE_IMPACT": 0.0, "IMPACT_SHATTER": 0.0, "SETTLE_RECOVERY": 0.0}
	var melee_phase_frames := {"PRE_IMPACT": 0, "IMPACT_SHATTER": 0, "SETTLE_RECOVERY": 0}
	var prev_cam1 := Vector3.ZERO
	var has_prev_cam1 := false
	var t_cg1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_cg1 < 15000:
		await process_frame
		var active := bool(cg1.get("active"))
		if active:
			saw_cg1 = true
			var ph1 := String(cg1.get("phase"))
			var ts := Engine.time_scale
			min_ts1 = minf(min_ts1, ts)
			if ph1 == "PRE_IMPACT":
				max_pre_ts1 = maxf(max_pre_ts1, ts)
				if ts >= 0.65 and ts <= 0.95:
					saw_pre_075 = true
			if ts <= 0.15:
				saw_slow1 = true
			if saw_slow1 and ts >= 0.95:
				saw_settle1 = true
			if cm1 != null and not bool(cm1.get("first_person")):
				saw_third_person1 = true
			var c1 := root.get_camera_3d()
			if c1 != null and melee_arc_dist.has(ph1):
				melee_phase_frames[ph1] = int(melee_phase_frames[ph1]) + 1
				if has_prev_cam1:
					melee_arc_dist[ph1] = float(melee_arc_dist[ph1]) + c1.global_position.distance_to(prev_cam1)
				prev_cam1 = c1.global_position
				has_prev_cam1 = true
		elif saw_cg1:
			break
	_note(saw_cg1 and saw_pre_075 and max_pre_ts1 <= 0.95 and saw_slow1 and saw_settle1, "melee_cg_3phase_timescale",
		"cg=%s pre_075=%s max_pre=%.2f slow(<=0.15)=%s settle(~1)=%s min=%.3f" % [
			str(saw_cg1), str(saw_pre_075), max_pre_ts1, str(saw_slow1), str(saw_settle1), min_ts1])
	var melee_non_static := float(melee_arc_dist["PRE_IMPACT"]) > 0.3 \
		and float(melee_arc_dist["IMPACT_SHATTER"]) > 0.8 \
		and float(melee_arc_dist["SETTLE_RECOVERY"]) > 0.4
	_note(melee_non_static, "melee_cg_continuous_arc_all_phases",
		"pre=%.2f(f=%d) shatter=%.2f(f=%d) settle=%.2f(f=%d)" % [
			float(melee_arc_dist["PRE_IMPACT"]), int(melee_phase_frames["PRE_IMPACT"]),
			float(melee_arc_dist["IMPACT_SHATTER"]), int(melee_phase_frames["IMPACT_SHATTER"]),
			float(melee_arc_dist["SETTLE_RECOVERY"]), int(melee_phase_frames["SETTLE_RECOVERY"])])
	_note(saw_third_person1 and bool(cm1.get("first_person")), "melee_cg_3p_then_fp_restored",
		"saw_3p=%s fp_after=%s" % [str(saw_third_person1), str(cm1.get("first_person"))])
	_note(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0)
		and not bool(pl1.get("input_locked")) and not bool(pl1.get("cg_invuln")),
		"melee_cg_clean_exit_restore",
		"ts=%.2f audio=%.2f locked=%s invuln=%s" % [
			Engine.time_scale, AudioServer.playback_speed_scale,
			str(pl1.get("input_locked")), str(pl1.get("cg_invuln"))])
	_session().set_game_param("mob.block_when_visible", true)

	# 2. Parry CG 3-phase timescale (frontal slow-mo -> >1.0x chase -> pre-impact slow-mo -> settle -> FP)
	var ctx2 := await _open_wait(Catalog.index_for_id("galleria"))
	var lv2: Node = ctx2["level"]
	var pl2: Node = ctx2["player"]
	var cm2: Node = ctx2["cam"]
	var pr2 = ctx2["proj"]
	var sc2: Node = ctx2["scene"]
	var cg2 := _get_wave_cg(sc2)
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("parry.auto_aim", true)
	_session().set_game_param("archer.parry_counter", false)
	var wheel := _isolate_enemy(lv2, "kind", "archer")
	_note(wheel != null and pr2 != null, "parry_cg_wheel_found", "")
	if wheel != null and pr2 != null:
		wheel.hp = 1.0
		var wpos := Vector3(0.0, 0.0, -24.0)
		var ppos := Vector3(0.0, 0.0, 0.0)
		wheel.global_position = wpos
		if wheel.get("rig") != null:
			wheel.rig.position = Vector3.ZERO
			wheel.rig.global_position = wpos
		_teleport_player(lv2, pl2, ppos)
		if cm2 != null:
			cm2.yaw = 0.0
			cm2.pitch = -0.08
		await process_frame
		var chest := ppos + Vector3(0.0, 2.2, 0.0)
		var spawn_at := chest + Vector3(0.0, 0.0, -5.0)
		var it_proj: Dictionary = pr2.call("spawn_arrow", spawn_at, (chest - spawn_at).normalized(), 26.0, 1.0, "enemy")
		it_proj["shooter"] = wheel
		pl2.call("_begin_parry")
		var saw_cg2 := false
		var saw_front_slow := false
		var saw_chase_phase := false
		var saw_real_proj_vis := false
		var saw_any_beacon := false
		var saw_impact_slow := false
		var saw_settle2 := false
		var flight_fwd := (wpos - ppos).normalized()
		var s1_arc := 0.0
		var s2a_arc := 0.0
		var s2b_arc := 0.0
		var s3_shatter_arc := 0.0
		var s3_settle_arc := 0.0
		var s2a_enemy_side_ok := false
		var s2a_facing_player_ok := false
		var s2b_saw_broadside := false
		var s2b_player_side_ok := false
		var s2b_facing_enemy_ok := false
		var s2b_ang_min := 99.0
		var s2b_ang_max := -99.0
		var s3_player_side_impact_ok := false
		var s3_facing_enemy_impact_ok := false
		var max_2a_wall := 0.0
		var max_2b_wall := 0.0
		var max_chase_wall := 0.0
		var prev_c2 := Vector3.ZERO
		var has_prev_c2 := false
		var t_cg2 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_cg2 < 18000:
			await process_frame
			if bool(cg2.get("active")):
				saw_cg2 = true
				var ph2 := String(cg2.get("phase"))
				var ts := Engine.time_scale
				var c2 := root.get_camera_3d()
				var step_d := 0.0
				if c2 != null:
					if has_prev_c2:
						step_d = c2.global_position.distance_to(prev_c2)
					prev_c2 = c2.global_position
					has_prev_c2 = true
				if ph2 == "PARRY_FRONT":
					s1_arc += step_d
					if ts <= 0.30:
						saw_front_slow = true
				elif ph2 == "PROJ_CHASE":
					saw_chase_phase = true
					max_chase_wall = maxf(max_chase_wall, float(cg2.get("proj_chase_wall_time")))
					max_2a_wall = maxf(max_2a_wall, float(cg2.get("proj_chase_retreat_time")))
					max_2b_wall = maxf(max_2b_wall, float(cg2.get("proj_chase_orbit_time")))
					if cg2.get_node_or_null("CGProjBeacon") != null or cg2.get("_proj_beacon") != null:
						saw_any_beacon = true
					var pnode: Node3D = cg2.call("get_tracked_projectile_node") as Node3D if cg2.has_method("get_tracked_projectile_node") else null
					var bpos: Vector3 = pnode.global_position if (pnode != null and is_instance_valid(pnode)) else (cg2.get("_last_proj_pos") as Vector3)
					if pnode != null and is_instance_valid(pnode) and pnode.visible:
						saw_real_proj_vis = true
					if c2 != null:
						var sub2 := int(cg2.get("proj_chase_substage"))
						var rel_b := (c2.global_position - bpos)
						rel_b.y = 0.0
						var rel_b_n := rel_b.normalized() if rel_b.length_squared() > 1e-4 else flight_fwd
						var cam_fwd2 := -c2.global_basis.z
						cam_fwd2.y = 0.0
						cam_fwd2 = cam_fwd2.normalized() if cam_fwd2.length_squared() > 1e-4 else flight_fwd
						var dot_side := rel_b_n.dot(flight_fwd)
						if sub2 == 0:
							s2a_arc += step_d
							if dot_side > 0.25:
								s2a_enemy_side_ok = true
							if cam_fwd2.dot(-flight_fwd) > 0.25:
								s2a_facing_player_ok = true
						else:
							s2b_arc += step_d
							var ang_b := atan2(rel_b_n.cross(flight_fwd).y, dot_side)
							s2b_ang_min = minf(s2b_ang_min, absf(ang_b))
							s2b_ang_max = maxf(s2b_ang_max, absf(ang_b))
							if absf(dot_side) < 0.35:
								s2b_saw_broadside = true
							if dot_side < -0.35:
								s2b_player_side_ok = true
							if cam_fwd2.dot(flight_fwd) > 0.35:
								s2b_facing_enemy_ok = true
				elif ph2 == "PRE_IMPACT_SHATTER_SETTLE":
					var sh_sub := int(cg2.get("_shatter_substage"))
					if sh_sub <= 1:
						s3_shatter_arc += step_d
					else:
						s3_settle_arc += step_d
					if sh_sub <= 1 and c2 != null:
						var epos2: Vector3 = wheel.call("center") if wheel.has_method("center") else wpos + Vector3(0.0, 1.8, 0.0)
						var rel_e := c2.global_position - epos2
						rel_e.y = 0.0
						var rel_e_n := rel_e.normalized() if rel_e.length_squared() > 1e-4 else -flight_fwd
						var cam_fwd3 := -c2.global_basis.z
						cam_fwd3.y = 0.0
						cam_fwd3 = cam_fwd3.normalized() if cam_fwd3.length_squared() > 1e-4 else flight_fwd
						if rel_e_n.dot(flight_fwd) < -0.20:
							s3_player_side_impact_ok = true
						if cam_fwd3.dot(flight_fwd) > 0.20:
							s3_facing_enemy_impact_ok = true
					if saw_chase_phase and ts <= 0.15:
						saw_impact_slow = true
					if saw_impact_slow and ts >= 0.95:
						saw_settle2 = true
			elif saw_cg2:
				break
		_note(saw_cg2 and saw_real_proj_vis and not saw_any_beacon, "parry_cg_real_projectile_visible_no_beacon",
			"cg=%s proj_vis=%s beacon=%s" % [str(saw_cg2), str(saw_real_proj_vis), str(saw_any_beacon)])
		_note(saw_cg2 and saw_front_slow and saw_chase_phase and saw_impact_slow and saw_settle2,
			"parry_cg_3phase_timescale",
			"cg=%s front_slow=%s chase=%s impact_slow=%s settle=%s" % [
				str(saw_cg2), str(saw_front_slow), str(saw_chase_phase), str(saw_impact_slow), str(saw_settle2)])
		var s2b_sweep_deg := rad_to_deg(maxf(0.0, s2b_ang_max - s2b_ang_min))
		_note(max_2a_wall >= 0.45 and max_2b_wall >= 0.55 and max_chase_wall >= 1.05,
			"parry_cg_proj_chase_full_duration",
			"total=%.2fs s2a=%.2fs s2b=%.2fs" % [max_chase_wall, max_2a_wall, max_2b_wall])
		_note(s2a_enemy_side_ok and s2a_facing_player_ok and s2b_saw_broadside and s2b_player_side_ok and s2b_facing_enemy_ok and s2b_sweep_deg >= 80.0 and s3_player_side_impact_ok and s3_facing_enemy_impact_ok,
			"parry_cg_full_stage_2a_2b_3_trajectory",
			"2a_eside=%s 2a_face_p=%s 2b_broad=%s 2b_pside=%s 2b_face_e=%s 2b_sweep=%.1fdeg 3_pside=%s 3_face_e=%s" % [
				str(s2a_enemy_side_ok), str(s2a_facing_player_ok), str(s2b_saw_broadside),
				str(s2b_player_side_ok), str(s2b_facing_enemy_ok), s2b_sweep_deg,
				str(s3_player_side_impact_ok), str(s3_facing_enemy_impact_ok)])
		_note(s1_arc > 0.35 and s2a_arc > 0.40 and s2b_arc > 1.50 and s3_shatter_arc > 0.80 and s3_settle_arc > 0.40,
			"parry_cg_continuous_arc_all_stages",
			"s1=%.2f s2a=%.2f s2b=%.2f s3_shat=%.2f s3_set=%.2f" % [s1_arc, s2a_arc, s2b_arc, s3_shatter_arc, s3_settle_arc])
		_note(not bool(wheel.get("alive")) and bool(cm2.get("first_person")) and is_equal_approx(Engine.time_scale, 1.0),
			"parry_cg_restore", "wheel_dead=%s fp=%s ts=%.2f" % [str(not bool(wheel.get("alive"))), str(cm2.get("first_person")), Engine.time_scale])

	# 2B. Close-range Parry CG (8u): bullet-time MUST still preserve full Stage 2A + 2B without jumping straight to enemy!
	var ctx2b := await _open_wait(Catalog.index_for_id("galleria"))
	var lv2b: Node = ctx2b["level"]
	var pl2b: Node = ctx2b["player"]
	var cm2b: Node = ctx2b["cam"]
	var pr2b = ctx2b["proj"]
	var sc2b: Node = ctx2b["scene"]
	var cg2b := _get_wave_cg(sc2b)
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("parry.auto_aim", true)
	_session().set_game_param("archer.parry_counter", false)
	var wheel2b := _isolate_enemy(lv2b, "kind", "archer")
	if wheel2b != null and pr2b != null:
		wheel2b.hp = 1.0
		var wpos2b := Vector3(0.0, 0.0, -8.0)
		var ppos2b := Vector3(0.0, 0.0, 0.0)
		wheel2b.global_position = wpos2b
		if wheel2b.get("rig") != null:
			wheel2b.rig.position = Vector3.ZERO
			wheel2b.rig.global_position = wpos2b
		_teleport_player(lv2b, pl2b, ppos2b)
		cm2b.yaw = 0.0
		cm2b.pitch = -0.05
		await process_frame
		var chest2b := ppos2b + Vector3(0.0, 2.2, 0.0)
		var sp2b := chest2b + Vector3(0.0, 0.0, -3.5)
		var it2b: Dictionary = pr2b.call("spawn_arrow", sp2b, (chest2b - sp2b).normalized(), 26.0, 1.0, "enemy")
		it2b["shooter"] = wheel2b
		pl2b.call("_begin_parry")
		var saw_cg2b := false
		var cr_2a := 0.0
		var cr_2b := 0.0
		var cr_tot := 0.0
		var t_cg2b := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_cg2b < 18000:
			await process_frame
			if bool(cg2b.get("active")):
				saw_cg2b = true
				if String(cg2b.get("phase")) == "PROJ_CHASE":
					cr_tot = maxf(cr_tot, float(cg2b.get("proj_chase_wall_time")))
					cr_2a = maxf(cr_2a, float(cg2b.get("proj_chase_retreat_time")))
					cr_2b = maxf(cr_2b, float(cg2b.get("proj_chase_orbit_time")))
			elif saw_cg2b:
				break
		if bool(cg2b.get("active")) and cg2b.has_method("abort_and_restore"):
			cg2b.call("abort_and_restore")
		_note(saw_cg2b and cr_2a >= 0.45 and cr_2b >= 0.55 and cr_tot >= 1.05 and not bool(wheel2b.get("alive")),
			"parry_cg_close_range_no_skip",
			"cg=%s total=%.2fs s2a=%.2fs s2b=%.2fs dead=%s" % [
				str(saw_cg2b), cr_tot, cr_2a, cr_2b, str(not bool(wheel2b.get("alive")))])
	_session().set_game_param("archer.parry_counter", true)

	# 3. Anti-clipping camera near wall/cover
	var ctx3 := await _open_wait(Catalog.index_for_id("galleria"))
	var lv3: Node = ctx3["level"]
	var pl3: Node = ctx3["player"]
	var cm3: Node = ctx3["cam"]
	var sc3: Node = ctx3["scene"]
	var cg3 := _get_wave_cg(sc3)
	_session().set_game_param("rules.god_mode", true)
	var arc3 := _isolate_enemy(lv3, "enemy_id", "arc_sentinel")
	var walls: Array = lv3.arena.get("walls", [])
	var solids: Array = lv3.arena.get("solids", [])
	if arc3 != null and (walls.size() > 0 or solids.size() > 0):
		# Place enemy right next to an arena wall (supports both Dictionary wall segments and AABB)
		var near_wall := Vector3.ZERO
		var found_wall_pos := false
		for w_entry in walls:
			if w_entry is AABB:
				var wb: AABB = w_entry
				var cand := Vector3(wb.end.x + 1.2, 0.0, wb.get_center().z)
				if not lv3.has_method("position_clear") or bool(lv3.call("position_clear", cand, 1.2)):
					near_wall = cand
					found_wall_pos = true
					break
			elif w_entry is Dictionary:
				var wd: Dictionary = w_entry
				if wd.has("a") and wd.has("b") and wd.has("n"):
					var base_y := float(wd.get("base_y", 0.0))
					var h := float(wd.get("h", 0.0))
					if base_y <= 0.5 and h >= 3.0:
						var a2: Vector2 = wd["a"]
						var b2: Vector2 = wd["b"]
						var n2: Vector2 = (wd["n"] as Vector2).normalized()
						var mid2 := (a2 + b2) * 0.5
						var cand := Vector3(mid2.x + n2.x * 1.4, 0.0, mid2.y + n2.y * 1.4)
						if not lv3.has_method("position_clear") or bool(lv3.call("position_clear", cand, 1.2)):
							near_wall = cand
							found_wall_pos = true
							break
				elif wd.has("aabb") and wd["aabb"] is AABB:
					var wb: AABB = wd["aabb"]
					var cand := Vector3(wb.end.x + 1.2, 0.0, wb.get_center().z)
					if not lv3.has_method("position_clear") or bool(lv3.call("position_clear", cand, 1.2)):
						near_wall = cand
						found_wall_pos = true
						break
		if not found_wall_pos and solids.size() > 0:
			for s_entry in solids:
				if s_entry is AABB:
					var sb: AABB = s_entry
					if sb.position.y <= 0.5 and sb.end.y >= 3.0:
						var cand := Vector3(sb.end.x + 1.4, 0.0, sb.get_center().z)
						if not lv3.has_method("position_clear") or bool(lv3.call("position_clear", cand, 1.2)):
							near_wall = cand
							found_wall_pos = true
							break
		if not found_wall_pos:
			near_wall = arc3.rig.global_position if arc3.get("rig") != null else arc3.global_position
		if arc3.get("rig") != null:
			arc3.rig.global_position = near_wall
		arc3.global_position = near_wall
		arc3.hp = 1.0
		_place_flanking_strike(lv3, pl3, cm3, arc3, 1.3)
		if lv3.has_method("position_clear") and not bool(lv3.call("position_clear", pl3.rig.global_position, 1.1)):
			# Keep player in clear space beside enemy along wall tangent
			_teleport_player(lv3, pl3, near_wall + Vector3(0.0, 0.0, 1.3))
			if cm3 != null:
				cm3.yaw = -deg_to_rad(80.0)
				cm3.pitch = -0.05
		await process_frame
		pl3.call("_attack", "slash_left")
		var saw_cg3 := false
		var clipped_count := 0
		var below_floor_count := 0
		var t_cg3 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_cg3 < 10000:
			await process_frame
			if bool(cg3.get("active")):
				saw_cg3 = true
				var cur_cam := root.get_camera_3d()
				if cur_cam != null:
					var pivot: Vector3 = arc3.call("center") if arc3.has_method("center") else near_wall + Vector3(0.0, 1.8, 0.0)
					if lv3.has_method("melee_clear") and not bool(lv3.call("melee_clear", pivot, cur_cam.global_position)):
						clipped_count += 1
					if cur_cam.global_position.y < 0.45:
						below_floor_count += 1
			elif saw_cg3:
				break
		if bool(cg3.get("active")) and cg3.has_method("abort_and_restore"):
			cg3.call("abort_and_restore")
		_note(saw_cg3 and clipped_count == 0 and below_floor_count == 0, "anti_clipping_near_wall",
			"cg=%s clipped=%d below_floor=%d" % [str(saw_cg3), clipped_count, below_floor_count])

	# 4. Zero-G space_hull debris settling & camera freedom (with EnergyHubs still alive!)
	var ctx4 := await _open_wait(Catalog.index_for_id("space_hull"))
	var lv4: Node = ctx4["level"]
	var pl4: Node = ctx4["player"]
	var cm4: Node = ctx4["cam"]
	var sc4: Node = ctx4["scene"]
	var cg4 := _get_wave_cg(sc4)
	_session().set_game_param("rules.god_mode", true)
	var df4 := _get_death_field(lv4)
	var w0_units: Array = lv4.get("_wave_units")[0]
	w0_units[0].alive = false
	if w0_units[0].has_method("finish_death"):
		w0_units[0].call("finish_death", 1.0)
	var space_arc: Node = w0_units[1]
	space_arc.hp = 1.0
	var epos4: Vector3 = space_arc.rig.global_position
	_teleport_player(lv4, pl4, epos4 + Vector3(0.0, 0.0, 1.35))
	pl4.zero_g_velocity = Vector3.ZERO
	if cm4 != null:
		cm4.yaw = -deg_to_rad(100.0)
		cm4.pitch = 0.0
		if "zero_g_basis" in cm4:
			cm4.zero_g_basis = Basis(Vector3.UP, -deg_to_rad(100.0))
	pl4.rig.heading = -deg_to_rad(100.0)
	if "zero_g_rot" in pl4:
		pl4.zero_g_rot = Basis(Vector3.UP, -deg_to_rad(100.0))
	await process_frame
	pl4.call("_attack", "slash_left")
	var saw_cg4 := false
	var zero_g_settled_ok := false
	var t_cg4 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_cg4 < 10000:
		await process_frame
		if bool(cg4.get("active")):
			saw_cg4 = true
		elif saw_cg4:
			zero_g_settled_ok = true
			break
	if bool(cg4.get("active")) and cg4.has_method("abort_and_restore"):
		cg4.call("abort_and_restore")
	var hubs4: Array = lv4.get("_hubs")
	var hubs_alive := hubs4.size() == 3 and bool(hubs4[0].get("alive"))
	_note(saw_cg4 and zero_g_settled_ok and hubs_alive, "space_hull_zero_g_cg_with_hubs_alive",
		"cg=%s settled=%s hubs_alive=%s" % [str(saw_cg4), str(zero_g_settled_ok), str(hubs_alive)])
	if df4 != null and df4.has_method("are_debris_settled"):
		var rb_zg := RigidBody3D.new()
		lv4.add_child(rb_zg)
		rb_zg.global_position = epos4
		rb_zg.gravity_scale = 1.0
		rb_zg.linear_velocity = Vector3(2.0, 0.0, 0.0)
		var tok_zg: int = int(df4.call("register_finale_kill", space_arc, {"zero_g_mode": true, "bodies": [rb_zg]}))
		var zg_grav_zero := is_equal_approx(rb_zg.gravity_scale, 0.0) and rb_zg.linear_damp >= 0.6
		var settled_early := bool(df4.call("are_debris_settled", tok_zg, 0.10))
		var settled_moving := bool(df4.call("are_debris_settled", tok_zg, 0.50))
		rb_zg.linear_velocity = Vector3(0.2, 0.0, 0.0)
		var settled_slow := bool(df4.call("are_debris_settled", tok_zg, 0.60))
		var rb_zg2 := RigidBody3D.new()
		lv4.add_child(rb_zg2)
		rb_zg2.global_position = epos4
		rb_zg2.linear_velocity = Vector3(3.0, 0.0, 0.0)
		var tok_zg2: int = int(df4.call("register_finale_kill", space_arc, {"zero_g_mode": true, "bodies": [rb_zg2]}))
		var settled_ceiling := bool(df4.call("are_debris_settled", tok_zg2, 1.25))
		_note(zg_grav_zero and not settled_early and not settled_moving and settled_slow and settled_ceiling,
			"death_field_zero_g_settle_contract",
			"grav0=%s early=%s moving=%s slow=%s ceiling=%s" % [
				str(zg_grav_zero), str(settled_early), str(settled_moving), str(settled_slow), str(settled_ceiling)])
		rb_zg.queue_free()
		rb_zg2.queue_free()

	# 5. rooftop_parkour multi-wave & hovercar relative-velocity debris settling
	var ctx5 := await _open_wait(Catalog.index_for_id("rooftop_parkour"))
	var lv5: Node = ctx5["level"]
	var df5 := _get_death_field(lv5)
	_note(bool(lv5.call("supports_wave_death_cg")), "rooftop_supports_wave_cg", "")
	if df5 != null and df5.has_method("register_finale_kill") and df5.has_method("are_debris_settled"):
		var car := MockHoverCar.new()
		lv5.add_child(car)
		car.global_position = Vector3(0.0, 50.0, -100.0)
		var dummy_enemy := Node3D.new()
		lv5.add_child(dummy_enemy)
		dummy_enemy.global_position = car.global_position + Vector3(0.0, 1.0, 0.0)
		var rb_deck := RigidBody3D.new()
		lv5.add_child(rb_deck)
		rb_deck.freeze = true
		rb_deck.global_position = car.global_position + Vector3(0.0, 0.5, 0.0)
		rb_deck.freeze = false
		rb_deck.linear_velocity = Vector3(0.0, 0.0, -30.0) # rel_vel = 2.0 m/s (>= 0.35 -> NOT settled)
		var rb_off := RigidBody3D.new()
		lv5.add_child(rb_off)
		rb_off.freeze = true
		rb_off.global_position = car.global_position + Vector3(0.0, -4.0, 0.0) # < settle_floor_y - 3.0 -> ignored
		rb_off.freeze = false
		rb_off.linear_velocity = Vector3(0.0, -18.0, 0.0)
		var tok_car: int = int(df5.call("register_finale_kill", dummy_enemy, {
			"target_car": car,
			"settle_floor_y": car.global_position.y,
			"bodies": [rb_deck, rb_off],
		}))
		var car_settled_t0 := bool(df5.call("are_debris_settled", tok_car, 0.10))
		var car_reject_fast_rel := bool(df5.call("are_debris_settled", tok_car, 0.50))
		rb_deck.linear_velocity = Vector3(0.0, 0.0, -31.8) # rel_vel = 0.2 m/s (< 0.35 -> settled at 32 m/s!)
		var car_settled_rel := bool(df5.call("are_debris_settled", tok_car, 0.50))
		_note(not car_settled_t0 and not car_reject_fast_rel and car_settled_rel, "rooftop_hovercar_debris_settle",
			"t0.1=%s reject_fast_rel=%s settled_rel=%s" % [str(car_settled_t0), str(not car_reject_fast_rel), str(car_settled_rel)])
		rb_deck.queue_free()
		rb_off.queue_free()
		dummy_enemy.queue_free()
		car.queue_free()

	# 6. hangar boss exclusion (supports_wave_death_cg() == false)
	var ctx6 := await _open_wait(Catalog.index_for_id("hangar"))
	var lv6: Node = ctx6["level"]
	var hangar_supports := bool(lv6.call("supports_wave_death_cg")) if lv6.has_method("supports_wave_death_cg") else true
	_note(not hangar_supports, "hangar_boss_excluded_from_wave_cg", "supports=%s" % str(hangar_supports))

	# 7. abort_and_restore() cleanup mid-CG
	var ctx7 := await _open_wait(Catalog.index_for_id("galleria"))
	var lv7: Node = ctx7["level"]
	var pl7: Node = ctx7["player"]
	var cm7: Node = ctx7["cam"]
	var sc7: Node = ctx7["scene"]
	var cg7 := _get_wave_cg(sc7)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("mob.block_when_visible", false)
	var arc7 := _isolate_enemy(lv7, "enemy_id", "arc_sentinel")
	arc7.hp = 1.0
	_place_flanking_strike(lv7, pl7, cm7, arc7, 1.4)
	if cm7 != null:
		var to_arc7: Vector3 = (arc7.get("rig").global_position - pl7.get("rig").global_position).normalized()
		var yaw_arc7 := atan2(-to_arc7.x, -to_arc7.z)
		cm7.yaw = yaw_arc7
		pl7.rig.heading = yaw_arc7
	await process_frame
	pl7.call("_attack", "heavy")
	var entered_cg7 := false
	for _f in 120:
		await process_frame
		if bool(cg7.get("active")):
			entered_cg7 = true
			break
	if entered_cg7 and cg7.has_method("abort_and_restore"):
		cg7.call("abort_and_restore")
	await process_frame
	var aborted_clean := entered_cg7 \
		and not bool(cg7.get("active")) \
		and is_equal_approx(Engine.time_scale, 1.0) \
		and is_equal_approx(AudioServer.playback_speed_scale, 1.0) \
		and not bool(pl7.get("input_locked")) \
		and not bool(pl7.get("cg_invuln")) \
		and bool(cm7.get("first_person"))
	_note(aborted_clean, "abort_and_restore_cleanup",
		"entered=%s active=%s ts=%.2f audio=%.2f locked=%s invuln=%s fp=%s" % [
			str(entered_cg7), str(cg7.get("active")), Engine.time_scale,
			AudioServer.playback_speed_scale, str(pl7.get("input_locked")),
			str(pl7.get("cg_invuln")), str(cm7.get("first_person"))])
	_session().set_game_param("mob.block_when_visible", true)

	# 8. ShardPhantom death fracture: no stretched armor plates / monolith cut planks, real limbs + mods preserved
	var ctx8 := await _open_wait(Catalog.index_for_id("panopticon"))
	var lv8: Node = ctx8["level"]
	var pl8: Node = ctx8["player"]
	var cm8: Node = ctx8["cam"]
	var sc8: Node = ctx8["scene"]
	var cg8 := _get_wave_cg(sc8)
	_session().set_game_param("rules.god_mode", true)
	_session().set_game_param("rules.one_hit_kill", false)
	_session().set_game_param("mob.block_when_visible", false)
	var ph8 := _isolate_enemy(lv8, "kind", "phase")
	var df8 := _get_death_field(lv8)
	if ph8 != null and df8 != null:
		ph8.hp = 1.0
		_place_flanking_strike(lv8, pl8, cm8, ph8, 1.35)
		await process_frame
		var ph_pos8: Vector3 = ph8.call("center") if ph8.has_method("center") else ph8.global_position + Vector3(0.0, 2.0, 0.0)
		if ph8.has_method("hurt_by_blade"):
			ph8.call("hurt_by_blade", 999.0, Vector3.FORWARD, 0.0, Vector3.RIGHT, {"point": ph_pos8, "blade_point": ph_pos8})
		elif ph8.has_method("hurt"):
			ph8.call("hurt", 999.0, Vector3.FORWARD, 0.0)
		await process_frame
		await process_frame
		if cg8 != null and bool(cg8.get("active")) and cg8.has_method("abort_and_restore"):
			cg8.call("abort_and_restore")
		var bodies_v: Variant = df8.get("_live")
		var chunk_n := 0
		var mod_n := 0
		var max_chunk_edge := 0.0
		var max_mod_edge := 0.0
		if bodies_v is Array:
			for b_v in (bodies_v as Array):
				if not (b_v is Node3D) or not is_instance_valid(b_v):
					continue
				var bn := b_v as Node3D
				var is_mod := String(bn.name).begins_with("D_M")
				var local_max := 0.0
				for ch in bn.get_children():
					if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
						var mi := ch as MeshInstance3D
						var sz := mi.mesh.get_aabb().size
						var sc := (bn.global_basis * mi.basis).get_scale()
						var wsz := Vector3(absf(sz.x * sc.x), absf(sz.y * sc.y), absf(sz.z * sc.z))
						local_max = maxf(local_max, maxf(wsz.x, maxf(wsz.y, wsz.z)))
				if is_mod:
					mod_n += 1
					max_mod_edge = maxf(max_mod_edge, local_max)
				elif local_max > 0.001:
					chunk_n += 1
					max_chunk_edge = maxf(max_chunk_edge, local_max)
		_note(not bool(ph8.get("alive")) and chunk_n >= 8 and mod_n >= 60 and max_chunk_edge <= 1.35 and max_mod_edge <= 0.35,
			"shard_phantom_death_no_stretched_plates",
			"dead=%s chunks=%d mods=%d max_chunk=%.3fu max_mod=%.3fu" % [
				str(not bool(ph8.get("alive"))), chunk_n, mod_n, max_chunk_edge, max_mod_edge])
	else:
		_note(false, "shard_phantom_death_no_stretched_plates", "missing ph8 or df8")
	_session().set_game_param("mob.block_when_visible", true)

	print("==== wave_cg_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
