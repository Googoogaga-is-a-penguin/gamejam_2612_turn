extends SceneTree
## Headless QA test for R1: space_hull EnergyHub exclusion & wave counting.
##
## Usage:
##   godot --headless --path main -s tools/space_hull_count_test.gd
##
## Verifies:
##   1. Wave 0 initial counts: alive_count() == 2, current_wave_alive_count() == 2,
##      total_enemies == 2, HUD _alive == 2, HUD _total == 2 (excludes 3 EnergyHubs).
##   2. Destroying EnergyHub via melee slash & player projectile still works and
##      disables the corresponding AA zone, without changing enemy counts.
##   3. Killing the 2 Wave-0 combat enemies drops alive_count() 2 -> 1 -> 0 even
##      while EnergyHubs remain alive, without prematurely ending the level.
##   4. Wave 1 (+5) and Wave 2 (+6) counts and total_enemies exclude EnergyHubs.

const Catalog = preload("res://core/level_catalog.gd")
const SnapScript = preload("res://core/world_snapshot.gd")
const DetSimScript = preload("res://core/det_sim_world.gd")
const U := 1.0 / 0.547

var _fails := 0


func _session() -> Node:
	return root.get_node("TurnSession")


func _init() -> void:
	var wd := create_timer(90.0, true, false, true)
	wd.timeout.connect(func() -> void:
		print("[space-hull-count] FAIL watchdog_timeout")
		quit(1)
	)
	_run.call_deferred()


func _note(ok: bool, name: String, detail := "") -> void:
	print("[space-hull-count] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		_fails += 1


func _open_space_hull() -> Dictionary:
	var idx := Catalog.index_for_id("space_hull")
	if idx < 0:
		idx = 8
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
	while is_instance_valid(level) and str(level.get("state")) != "fight" and w < 600:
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
		"hud": hud,
		"proj": proj,
	}


func _run() -> void:
	var ctx := await _open_space_hull()
	var level: Node = ctx["level"]
	var player: Node = ctx["player"]
	var cam: Node = ctx["cam"]
	var hud: Node = ctx["hud"]
	var proj = ctx["proj"]

	_note(is_instance_valid(level) and str(level.get("state")) == "fight", "level_ready", "state=%s" % str(level.get("state") if level != null else "null"))
	if not is_instance_valid(level) or not is_instance_valid(player) or not is_instance_valid(hud):
		quit(1)
		return

	_session().set_game_param("rules.god_mode", true)

	# 1. Wave 0 counts exclude the 3 EnergyHubs
	var hubs: Array = level.get("_hubs")
	var alive0 := int(level.call("alive_count"))
	var wave_alive0 := int(level.call("current_wave_alive_count")) if level.has_method("current_wave_alive_count") else -1
	var total0 := int(level.get("total_enemies"))
	var hud_alive0 := int(hud.get("_alive"))
	var hud_total0 := int(hud.get("_total"))
	var targets0: Array = level.call("combat_targets") if level.has_method("combat_targets") else []

	_note(hubs.size() == 3, "hubs_spawned", "hubs=%d" % hubs.size())
	_note(alive0 == 2, "wave0_alive_count", "got=%d expected=2" % alive0)
	_note(wave_alive0 == 2, "wave0_current_wave_alive", "got=%d expected=2" % wave_alive0)
	_note(total0 == 2, "wave0_total_enemies", "got=%d expected=2" % total0)
	_note(hud_alive0 == 2 and hud_total0 == 2, "wave0_hud_counts", "hud=(%d/%d)" % [hud_alive0, hud_total0])
	_note(targets0.size() == 5, "combat_targets_includes_hubs", "got=%d expected=5" % targets0.size())

	# 2. Damaging & destroying Hub 0 via melee slash + player projectile works and disables AA zone 0
	var hub0: Node3D = hubs[0]
	var hp_initial := float(hub0.get("hp"))
	var to_hub_offset := Vector3(0.0, 0.0, 3.2 * U)
	player.rig.global_position = hub0.global_position + to_hub_offset
	if cam != null:
		cam.yaw = 0.0
		cam.pitch = 0.0
	player.rig.heading = 0.0
	await process_frame
	if player.has_method("_attack"):
		player.call("_attack", "slash_fwd")
	for _i in 24:
		player.rig.global_position = hub0.global_position + to_hub_offset
		await process_frame
	var hp_after_slash := float(hub0.get("hp"))
	_note(hp_after_slash < hp_initial, "hub_damaged_by_slash", "hp %.1f -> %.1f" % [hp_initial, hp_after_slash])

	if proj != null and proj.has_method("spawn_arrow"):
		var shot_start := hub0.global_position + Vector3(0.0, 0.0, 4.2 * U)
		proj.call("spawn_arrow", shot_start, Vector3(0.0, 0.0, -1.0), 32.0, 1.0, "player")
		for _i in 60:
			await process_frame
			if float(hub0.get("hp")) < hp_after_slash:
				break
	var hp_after_proj := float(hub0.get("hp"))
	_note(hp_after_proj < hp_after_slash, "hub_damaged_by_projectile", "hp %.1f -> %.1f" % [hp_after_slash, hp_after_proj])

	var safety := 0
	while bool(hub0.get("alive")) and safety < 10 and proj != null:
		safety += 1
		proj.call("spawn_arrow", hub0.global_position + Vector3(0.0, 0.0, 5.0 * U), Vector3(0.0, 0.0, -1.0), 32.0, 1.0, "player")
		for _i in 15:
			await process_frame
	var zones: Array = level.arena.get("aa_zones", [])
	var aa0_active := bool(zones[0].get("active", true)) if zones.size() > 0 else true
	_note(not bool(hub0.get("alive")) and not aa0_active, "hub0_destroyed_disables_aa0", "alive=%s aa0_active=%s" % [str(hub0.get("alive")), str(aa0_active)])
	_note(int(level.call("alive_count")) == 2, "hub_destroy_keeps_enemy_count", "alive=%d" % int(level.call("alive_count")))

	# Keep Hubs 1 & 2 alive while clearing Wave 0 enemies
	var hub1_alive := bool(hubs[1].get("alive"))
	var hub2_alive := bool(hubs[2].get("alive"))
	_note(hub1_alive and hub2_alive, "other_hubs_still_alive", "hub1=%s hub2=%s" % [str(hub1_alive), str(hub2_alive)])

	# 3. Kill Wave 0 combat enemies: alive_count drops 2 -> 1 -> 0 with hubs alive
	var wave0: Array = level.get("_wave_units")[0]
	_note(wave0.size() == 2, "wave0_unit_count", "got=%d" % wave0.size())
	wave0[0].call("hurt", 999.0, Vector3.FORWARD, 0.0)
	for _i in 3:
		await process_frame
	_note(int(level.call("alive_count")) == 1 and int(hud.get("_alive")) == 1, "wave0_drop_2_to_1",
		"level=%d hud=%d" % [int(level.call("alive_count")), int(hud.get("_alive"))])

	wave0[1].call("hurt", 999.0, Vector3.FORWARD, 0.0)
	for _i in 3:
		await process_frame
	_note(int(level.call("alive_count")) == 0 and int(level.call("current_wave_alive_count")) == 0 and int(hud.get("_alive")) == 0,
		"wave0_drop_1_to_0_with_hubs_alive",
		"alive=%d wave_alive=%d hud=%d" % [int(level.call("alive_count")), int(level.call("current_wave_alive_count")), int(hud.get("_alive"))])
	_note(str(level.get("state")) == "fight", "level_not_cleared_early", "state=%s" % str(level.get("state")))

	# 4. Trigger Wave 1 (+5 combat enemies) and Wave 2 (+6 combat enemies), verifying hubs excluded
	var wave_z_m: Array = level.arena.get("wave_z_m", [])
	_note(wave_z_m.size() >= 3, "wave_z_m_present", "size=%d" % wave_z_m.size())
	if wave_z_m.size() >= 3:
		player.rig.global_position = Vector3(0.0, 120.0 * U, float(wave_z_m[1]) * U + 100.0 * U)
		for _i in 6:
			await process_frame
		var alive1 := int(level.call("alive_count"))
		var total1 := int(level.get("total_enemies"))
		var hud_alive1 := int(hud.get("_alive"))
		var hud_total1 := int(hud.get("_total"))
		_note(alive1 == 5 and hud_alive1 == 5, "wave1_alive_excludes_hubs", "level=%d hud=%d" % [alive1, hud_alive1])
		_note(total1 >= 5 and total1 <= 7 and hud_total1 == total1, "wave1_total_excludes_hubs", "total=%d hud_total=%d" % [total1, hud_total1])

		player.rig.global_position = Vector3(0.0, 120.0 * U, float(wave_z_m[2]) * U + 100.0 * U)
		for _i in 6:
			await process_frame
		var alive2 := int(level.call("alive_count"))
		var total2 := int(level.get("total_enemies"))
		var hud_alive2 := int(hud.get("_alive"))
		var hud_total2 := int(hud.get("_total"))
		_note(alive2 == 11 and hud_alive2 == 11, "wave2_alive_excludes_hubs", "level=%d hud=%d" % [alive2, hud_alive2])
		_note(total2 >= 11 and total2 <= 13 and hud_total2 == total2, "wave2_total_excludes_hubs", "total=%d hud_total=%d" % [total2, hud_total2])

	# 5. WheelSentry hull-cover regression: bullets, charged laser beam & DetSimWorld parity
	var ctx_cov := await _open_space_hull()
	var sc_cov: Node = ctx_cov["scene"]
	var lv_cov: Node = ctx_cov["level"]
	var pl_cov: Node = ctx_cov["player"]
	var pr_cov = ctx_cov["proj"]
	_session().set_game_param("rules.god_mode", false)
	_session().set_game_param("rules.one_hit_kill", false)
	var geom_cov: Variant = lv_cov.get("geometry")
	var ctx_dict: Dictionary = lv_cov.call("context")
	var has_hull_geom: bool = geom_cov != null and bool(geom_cov.get("_has_hull")) and ctx_dict.get("projectile_geometry") == geom_cov
	_note(has_hull_geom, "hull_cover_geometry_wired", "has_hull=%s ctx_geom=%s" % [
		str(bool(geom_cov.get("_has_hull")) if geom_cov != null else false),
		str(ctx_dict.get("projectile_geometry") == geom_cov)])

	# 5A. Obstructed through 3km wedge hull: WheelSentry bolt stops on hull (0 dmg) & beam clips to hull (0 dmg)
	var hull_from := Vector3(-130.0, -25.0, 1100.0) * U
	var hull_to := Vector3(130.0, -25.0, 1100.0) * U
	var hull_dir := (hull_to - hull_from).normalized()
	var hull_dist := hull_from.distance_to(hull_to)
	var ray_wedge: Dictionary = geom_cov.call("raycast", hull_from, hull_to) if geom_cov != null else {}
	_note(not ray_wedge.is_empty() and float(ray_wedge.get("t", 1.0)) > 0.05 and float(ray_wedge.get("t", 1.0)) < 0.95,
		"hull_cover_wedge_raycast", "t=%.3f" % float(ray_wedge.get("t", -1.0)))

	# Spawn a WheelSentry on one side of the wedge hull, player on the opposite side
	var ws_cov: Node = null
	if lv_cov.has_method("_spawn_wheel"):
		ws_cov = lv_cov.call("_spawn_wheel", hull_from)
	# Kill Wave 0 arcs so only our test WheelSentry is active
	for w0e in lv_cov.get("_wave_units")[0]:
		if is_instance_valid(w0e):
			w0e.alive = false
			if w0e.has_method("finish_death"):
				w0e.call("finish_death", 1.0)
	if ws_cov != null and pr_cov != null:
		ws_cov.set("player", pl_cov)
		ws_cov.set("arena", lv_cov.arena)
		ws_cov.set("projectiles", pr_cov)
		pl_cov.reset(Transform3D(Basis.IDENTITY, hull_to))
		pl_cov.zero_g_velocity = Vector3.ZERO
		pl_cov.invuln = 0.0
		var hp_before_bolt := float(pl_cov.get("hp"))
		var bolt_obs: Dictionary = pr_cov.call("spawn_arrow", hull_from, hull_dir, 95.0, 1.0, "enemy")
		bolt_obs["shooter"] = ws_cov
		for _f in 120:
			await process_frame
			if not bool(bolt_obs.get("alive", false)):
				break
		var bolt_stopped_on_hull := not bool(bolt_obs.get("alive", false)) and bool(pl_cov.get("alive")) and is_equal_approx(float(pl_cov.get("hp")), hp_before_bolt)
		_note(bolt_stopped_on_hull, "hull_cover_wedge_bolt_blocked",
			"bolt_alive=%s pl_alive=%s hp=%.1f/%.1f" % [str(bolt_obs.get("alive")), str(pl_cov.get("alive")), float(pl_cov.get("hp")), hp_before_bolt])

		# Command bridge AABB obstruction check
		var br_from := Vector3(0.0, 270.0, -1060.0) * U
		var br_to := Vector3(0.0, 270.0, -1280.0) * U
		var ray_br: Dictionary = geom_cov.call("raycast", br_from, br_to) if geom_cov != null else {}
		_note(not ray_br.is_empty() and float(ray_br.get("t", 1.0)) < 0.95,
			"hull_cover_bridge_raycast", "t=%.3f" % float(ray_br.get("t", -1.0)))

		# Charged laser beam obstructed by wedge hull: visual tube clips to obstruction_distance & deals 0 dmg
		ws_cov.global_position = hull_from
		if ws_cov.get("rig") != null:
			ws_cov.rig.global_position = hull_from
		pl_cov.reset(Transform3D(Basis.IDENTITY, hull_to))
		pl_cov.zero_g_velocity = Vector3.ZERO
		pl_cov.invuln = 0.0
		ws_cov.call("_begin_beam")
		var bm_obs: Node = ws_cov.get("beam")
		if bm_obs != null and is_instance_valid(bm_obs):
			var obs_d := float(bm_obs.get("obstruction_distance"))
			var core_m: MeshInstance3D = bm_obs.get("_core") as MeshInstance3D
			var clipped_ok := is_finite(obs_d) and obs_d > 1.0 and obs_d < hull_dist - 10.0 \
				and core_m != null and absf(core_m.scale.y - obs_d) < 0.25
			ws_cov.set("phase", 4) # Phase.FIRING
			ws_cov.set("phase_age", 0.0)
			ws_cov.set("_beam_hit", false)
			ws_cov.call("_fire_beam", 0.016)
			var impact_ball: Node3D = bm_obs.get("_impact_ball") as Node3D
			var obs_no_dmg := bool(pl_cov.get("alive")) and not bool(ws_cov.get("_beam_hit"))
			var ball_vis := impact_ball != null and impact_ball.visible
			# Predictor parity: obstructed beam must NOT predict player_died
			var snap_obs := SnapScript.capture(sc_cov, pl_cov, &"", &"", 0, {}, false)
			var sim_obs := DetSimScript.new()
			var res_obs: Dictionary = sim_obs.simulate_2s(snap_obs)
			sim_obs.cleanup()
			_note(clipped_ok and obs_no_dmg and ball_vis and String(res_obs.get("outcome", "")) != "player_died",
				"hull_cover_wedge_beam_clipped_zero_dmg",
				"obs_d=%.1f hull_d=%.1f core_y=%.1f hit=%s ball=%s pred=%s" % [
					obs_d, hull_dist, core_m.scale.y if core_m != null else -1.0,
					str(ws_cov.get("_beam_hit")), str(ball_vis), String(res_obs.get("outcome", ""))])

			# Dynamic re-clip check: open space (INF) -> aim into hull (finite & core rescaled)
			var open_orig := Vector3(-30.0, 140.0, 500.0) * U
			bm_obs.call("update_aim", open_orig, Vector3.RIGHT, lv_cov.arena)
			var open_obs := float(bm_obs.get("obstruction_distance"))
			var open_core := core_m.scale.y if core_m != null else 0.0
			bm_obs.call("update_aim", open_orig, Vector3(0.0, -1.0, 0.0), lv_cov.arena)
			var down_obs := float(bm_obs.get("obstruction_distance"))
			var down_core := core_m.scale.y if core_m != null else 0.0
			_note(not is_finite(open_obs) and open_core > 1000.0 and is_finite(down_obs) and down_obs < 400.0 and absf(down_core - down_obs) < 0.25,
				"hull_cover_beam_dynamic_reclip",
				"open_obs=%s open_core=%.1f down_obs=%.1f down_core=%.1f" % [str(open_obs), open_core, down_obs, down_core])

			# 5B. Unobstructed open space: bullet & beam MUST still hit player (no false hull hits!)
			ws_cov.call("_clear_beam")
			var free_from := Vector3(-10.0, 200.0, 500.0) * U
			var free_to := Vector3(10.0, 200.0, 500.0) * U
			pl_cov.reset(Transform3D(Basis.IDENTITY, free_to))
			pl_cov.zero_g_velocity = Vector3.ZERO
			pl_cov.invuln = 0.0
			ws_cov.global_position = free_from
			if ws_cov.get("rig") != null:
				ws_cov.rig.global_position = free_from
			ws_cov.call("_begin_beam")
			var bm_free: Node = ws_cov.get("beam")
			var free_obs_d := float(bm_free.get("obstruction_distance")) if bm_free != null and is_instance_valid(bm_free) else 0.0
			ws_cov.set("phase", 4)
			ws_cov.set("phase_age", 0.0)
			ws_cov.set("_beam_hit", false)
			ws_cov.call("_fire_beam", 0.016)
			var free_beam_hit := bool(ws_cov.get("_beam_hit"))
			_note(not is_finite(free_obs_d) and free_beam_hit, "hull_cover_open_space_beam_hits",
				"obs_d=%s beam_hit=%s" % [str(free_obs_d), str(free_beam_hit)])

			# Unobstructed bullet hits player
			ws_cov.call("_clear_beam")
			pl_cov.reset(Transform3D(Basis.IDENTITY, free_to))
			pl_cov.zero_g_velocity = Vector3.ZERO
			pl_cov.invuln = 0.0
			var hp_free0 := float(pl_cov.get("hp"))
			var free_chest := free_to + Vector3(0.0, 2.2, 0.0)
			var bolt_free: Dictionary = pr_cov.call("spawn_arrow", free_from + Vector3(0.0, 2.2, 0.0), (free_chest - (free_from + Vector3(0.0, 2.2, 0.0))).normalized(), 95.0, 1.0, "enemy")
			bolt_free["shooter"] = ws_cov
			for _f in 60:
				await process_frame
				if not bool(pl_cov.get("alive")) or float(pl_cov.get("hp")) < hp_free0:
					break
			var free_bolt_hit := (not bool(pl_cov.get("alive"))) or (float(pl_cov.get("hp")) < hp_free0)
			_note(free_bolt_hit, "hull_cover_open_space_bolt_hits",
				"pl_alive=%s hp=%.1f/%.1f" % [str(pl_cov.get("alive")), float(pl_cov.get("hp")), hp_free0])

	print("==== space_hull_count_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
