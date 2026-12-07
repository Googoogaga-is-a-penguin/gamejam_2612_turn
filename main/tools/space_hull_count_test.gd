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
	_session().open_level(idx)
	var w := 0
	while (_session().active_level_index() != idx or current_scene == null or not is_instance_valid(current_scene) or current_scene.get("level") == null) and w < 600:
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

	print("==== space_hull_count_test: %s (%d fails) ====" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
