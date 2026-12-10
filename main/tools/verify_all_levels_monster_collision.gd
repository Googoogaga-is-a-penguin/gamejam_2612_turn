extends SceneTree
## 全 10 关实机随机怪物防穿模压力测试 + Red 场景同构 Green 对照渲染验证器（真实 CPU Forward+ 渲染管线）。

const U := 1.0 / 0.547
const GREEN_PNG := "/working_dir/c_d7bde4fc8c6b040a/artifacts/verification/issue7_green_no_overlap.png"
const RAW_DIR := "/working_dir/c_d7bde4fc8c6b040a/artifacts/verification/raw_json"


func _init() -> void:
	_run.call_deferred()


func _session() -> Node:
	return root.get_node_or_null("TurnSession")


func _apply_fast_window_options(res: Vector2i) -> void:
	var s := _session()
	if s != null:
		if s.get("shader_prewarmer") != null:
			s.get("shader_prewarmer").call("pause_startup")
		if s.get("_film") != null and s.get("_film").has_method("clear_recording"):
			s.get("_film").call("clear_recording")
		var opts = s.get("_options")
		if opts is ConfigFile:
			opts.set_value("game", "display.fullscreen", false)
			opts.set_value("game", "display.quality", "performance")
			opts.set_value("game", "display.ssr", false)
			opts.set_value("game", "display.ssao", false)
			opts.set_value("game", "display.post_fx", false)
			opts.set_value("game", "display.msaa", 0)
		if s.has_method("_set_fullscreen"):
			s.call("_set_fullscreen", false)
		if s.has_method("_apply_render_options"):
			s.call("_apply_render_options")
	root.mode = Window.MODE_WINDOWED
	root.size = res
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)


func _disable_focus_pause() -> void:
	var s := _session()
	if s != null:
		if s.get("shader_prewarmer") != null:
			s.get("shader_prewarmer").call("pause_startup")
		if s.get("_film") != null and s.get("_film").has_method("clear_recording"):
			s.get("_film").call("clear_recording")
		var cb := Callable(s, "_pause_on_focus_loss")
		if root.focus_exited.is_connected(cb):
			root.focus_exited.disconnect(cb)
		if s.has_method("_close_pause") and s.get("_pause_menu") != null:
			s.call("_close_pause")
	paused = false
	var cur := current_scene
	if cur != null and is_instance_valid(cur):
		if cur.get("_mouse_capture_enabled") != null:
			cur.set("_mouse_capture_enabled", false)
		var cp = cur.get("_combat_predictor")
		if cp != null:
			if cp.has_method("shutdown"):
				cp.call("shutdown")
			cur.set("_combat_predictor", null)


func _open_wait(idx: int, timeout_ms := 160000) -> Dictionary:
	var s := _session()
	while bool(s.get("_changing")):
		_disable_focus_pause()
		await process_frame
	var prev := current_scene
	s.open_level(idx)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		_disable_focus_pause()
		await process_frame
		_disable_focus_pause()
		var loading = s.get("_loading")
		var cur := current_scene
		if int(s.call("active_level_index")) == idx and cur != null and cur != prev \
				and cur.process_mode != Node.PROCESS_MODE_DISABLED and loading == null:
			var level: Node = cur.get("level")
			var player: Node = cur.get("player")
			if level != null and player != null:
				if s.has_method("skip_cinematic"):
					s.skip_cinematic()
				if level.has_method("skip_cinematic") and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic")):
					level.call("skip_cinematic")
				var st := String(level.get("state"))
				if st == "intro":
					level.set("state", "fight")
					st = "fight"
				if st in ["fight", "alert", "opening_cg", "antenna_arrival", ""]:
					return {"level": level, "player": player}
	return {"level": null, "player": null}


func _unit_pos(e: Object) -> Vector3:
	if e.has_method("ground_position"):
		return e.call("ground_position")
	var r = e.get("rig")
	if r is Node3D and is_instance_valid(r):
		return (r as Node3D).global_position
	if e is Node3D:
		return (e as Node3D).global_position
	return Vector3.ZERO


func _unit_radius(e: Object) -> float:
	if e.has_method("body_radius"):
		return float(e.call("body_radius"))
	return 1.0


func _place_player(lv: Node, pl: Node, world_pos: Vector3) -> void:
	pl.reset(Transform3D(Basis.IDENTITY, world_pos))
	if pl.get("rig") != null:
		pl.rig.ground_height = world_pos.y
	if "player_previous" in lv:
		lv.set("player_previous", world_pos)
	if "_player_prev" in lv:
		lv.set("_player_prev", world_pos)


func _clear_active_enemies(lv: Node) -> void:
	for e_old in lv.get("enemies").duplicate():
		if is_instance_valid(e_old):
			e_old.set("alive", false)
			if e_old is Node:
				(e_old as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if e_old is Node3D:
				(e_old as Node3D).visible = false
	lv.get("enemies").clear()
	if lv.get("archers") is Array:
		lv.get("archers").clear()


func _run_green_repro_lv7(adapter: String, rmethod: String) -> int:
	var res := Vector2i(960, 540)
	_apply_fast_window_options(res)
	await process_frame
	_disable_focus_pause()
	var s := _session()
	var ctx7 := await _open_wait(6, 160000)
	var lv7: Node = ctx7["level"]
	var pl7: Node = ctx7["player"]
	if lv7 == null or pl7 == null:
		print("[GREEN_REPRO] ERROR: failed to open Level 7")
		return 1
	_apply_fast_window_options(res)
	_disable_focus_pause()
	s.set_game_param("rules.god_mode", true)

	var p_base_m := Vector3(0.0, 75.0, 1835.0)
	_place_player(lv7, pl7, p_base_m * U)
	lv7.call("set_phase", "parking", false)
	await process_frame
	_disable_focus_pause()
	await process_frame
	_disable_focus_pause()
	_clear_active_enemies(lv7)
	lv7.state = "fight"

	var waves7: Object = lv7.get("waves")
	var WheelCls: Script = waves7.get("WheelMob")
	var ArcCls: Script = waves7.get("ArcMob")

	var w1: Node3D = WheelCls.new()
	lv7.add_child(w1)
	w1.set("level", lv7)
	w1.setup_sentry(0.0, 0.95)
	w1.set("_strafe", 1.0)
	w1.set("_fire_cd", 12.0)
	w1.global_position = Vector3(-1.25, 75.0, 1846.3) * U
	w1._ground_roll = Callable(lv7, "sentinel_ground_move")
	w1.rig.support_ground = Callable(lv7, "sentinel_support_floor")
	lv7.enemies.append(w1)

	var w2: Node3D = WheelCls.new()
	lv7.add_child(w2)
	w2.set("level", lv7)
	w2.setup_sentry(0.0, 0.95)
	w2.set("_strafe", -1.0)
	w2.set("_fire_cd", 12.0)
	w2.global_position = Vector3(1.25, 75.0, 1846.3) * U
	w2._ground_roll = Callable(lv7, "sentinel_ground_move")
	w2.rig.support_ground = Callable(lv7, "sentinel_support_floor")
	lv7.enemies.append(w2)

	var a1: Node3D = ArcCls.new()
	lv7.add_child(a1)
	a1.set("level", lv7)
	a1.global_position = Vector3(0.0, 75.0, 1847.4) * U
	a1.rig.rotation.y = PI
	a1.use_ground_routes(Callable(lv7, "sentinel_ground_move"), Callable(lv7, "sentinel_support_floor"), Callable(lv7, "sentinel_waypoint"))
	lv7.enemies.append(a1)

	var cap_cam := Camera3D.new()
	cap_cam.near = 0.05
	cap_cam.far = 2500.0
	cap_cam.fov = 50.0
	cap_cam.cull_mask = 0xFFFFF & ~(1 << 1)
	current_scene.add_child(cap_cam)

	var key_light := OmniLight3D.new()
	key_light.omni_range = 28.0
	key_light.light_energy = 3.2
	key_light.light_color = Color(0.95, 0.97, 1.0)
	current_scene.add_child(key_light)

	for node in root.find_children("*", "CanvasLayer", true, false):
		if is_instance_valid(node):
			(node as CanvasLayer).visible = false

	var min_ww := INF
	var min_wa := INF
	var overlap_frames_ww := 0
	var overlap_frames_wa := 0
	var req_ww := _unit_radius(w1) + _unit_radius(w2)
	var req_wa := _unit_radius(w1) + _unit_radius(a1)
	var best_img: Image = null
	var snap_frame := -1
	var snap_d_ww := INF

	for f in range(42):
		_place_player(lv7, pl7, p_base_m * U)
		w1.set("_fire_cd", 12.0)
		w2.set("_fire_cd", 12.0)
		w1.set("_strafe", 1.0)
		w2.set("_strafe", -1.0)
		var mid := (_unit_pos(w1) + _unit_pos(w2)) * 0.5
		cap_cam.global_position = mid + Vector3(1.2, 4.0, -8.2)
		cap_cam.look_at(mid + Vector3(0.0, 2.2, 0.6), Vector3.UP)
		cap_cam.make_current()
		key_light.global_position = mid + Vector3(1.5, 5.2, -4.0)

		await process_frame
		_disable_focus_pause()

		var p_w1 := _unit_pos(w1)
		var p_w2 := _unit_pos(w2)
		var p_a1 := _unit_pos(a1)
		var d_ww := Vector2(p_w1.x - p_w2.x, p_w1.z - p_w2.z).length()
		var d_wa := minf(
			Vector2(p_w1.x - p_a1.x, p_w1.z - p_a1.z).length(),
			Vector2(p_w2.x - p_a1.x, p_w2.z - p_a1.z).length()
		)
		min_ww = minf(min_ww, d_ww)
		min_wa = minf(min_wa, d_wa)
		if d_ww < req_ww - 0.025:
			overlap_frames_ww += 1
		if d_wa < req_wa - 0.025:
			overlap_frames_wa += 1
		if f >= 16 and d_ww <= snap_d_ww + 0.02:
			snap_d_ww = d_ww
			snap_frame = f
			best_img = root.get_texture().get_image()

	if best_img == null:
		best_img = root.get_texture().get_image()
		snap_frame = 59
		snap_d_ww = min_ww
	best_img.save_png(GREEN_PNG)
	print("[GREEN_REPRO][Level 7] WheelxWheel: min_dist=%.4f u vs req=%.4f u (overlaps=%d/42)" % [min_ww, req_ww, overlap_frames_ww])
	print("[GREEN_REPRO][Level 7] WheelxArc:   min_dist=%.4f u vs req=%.4f u (overlaps=%d/42)" % [min_wa, req_wa, overlap_frames_wa])
	var f_out := FileAccess.open(RAW_DIR.path_join("issue7_green_repro_lv7.json"), FileAccess.WRITE)
	if f_out != null:
		f_out.store_string(JSON.stringify({
			"renderer": adapter, "rendering_method": rmethod,
			"snap_frame": snap_frame, "snap_d_ww": snap_d_ww,
			"wheel_x_wheel_min_dist": min_ww, "wheel_x_wheel_required": req_ww, "wheel_x_wheel_overlap_frames": overlap_frames_ww,
			"wheel_x_arc_min_dist": min_wa, "wheel_x_arc_required": req_wa, "wheel_x_arc_overlap_frames": overlap_frames_wa,
			"screenshot": GREEN_PNG,
		}, "\t"))
		f_out.close()
	return 0 if (overlap_frames_ww == 0 and overlap_frames_wa == 0) else 1


func _run_green_repro_lv4(adapter: String, rmethod: String) -> int:
	var res := Vector2i(640, 360)
	_apply_fast_window_options(res)
	await process_frame
	_disable_focus_pause()
	var s := _session()
	var ctx4 := await _open_wait(3, 80000)
	var lv4: Node = ctx4["level"]
	var pl4: Node = ctx4["player"]
	if lv4 == null or pl4 == null:
		print("[GREEN_REPRO] ERROR: failed to open Level 4")
		return 1
	_apply_fast_window_options(res)
	_disable_focus_pause()
	s.set_game_param("rules.god_mode", true)
	_clear_active_enemies(lv4)
	lv4.state = "fight"
	_place_player(lv4, pl4, Vector3.ZERO)
	var WheelRoom: Script = load("res://runtime/enemies/mobs/wheel_sentry/encounters/room_shared/wheel_encounter.gd")
	var DuelistRoom: Script = load("res://runtime/enemies/mobs/mech_duelist/encounters/room_shared/duelist_encounter.gd")

	var mw1: Node3D = WheelRoom.new()
	lv4.add_child(mw1)
	mw1.set("level", lv4)
	mw1.setup_sentry(PI, 0.95)
	mw1.set("_strafe", -1.0)
	mw1.set("_fire_cd", 12.0)
	mw1.global_position = Vector3(-1.25 * U, 0.0, -11.3 * U)
	mw1._ground_roll = Callable(lv4, "sentinel_ground_move")
	mw1.rig.support_ground = Callable(lv4, "sentinel_support_floor")
	lv4.enemies.append(mw1)

	var mw2: Node3D = WheelRoom.new()
	lv4.add_child(mw2)
	mw2.set("level", lv4)
	mw2.setup_sentry(PI, 0.95)
	mw2.set("_strafe", 1.0)
	mw2.set("_fire_cd", 12.0)
	mw2.global_position = Vector3(1.25 * U, 0.0, -11.3 * U)
	mw2._ground_roll = Callable(lv4, "sentinel_ground_move")
	mw2.rig.support_ground = Callable(lv4, "sentinel_support_floor")
	lv4.enemies.append(mw2)

	var md1: Node3D = DuelistRoom.new()
	lv4.add_child(md1)
	md1.set("level", lv4)
	md1.setup_duelist(pl4, [], lv4.arena.get("bounds", AABB()), Vector3(0.0, 0.0, -12.3 * U), 1.0)
	md1.terrain_blade_step = func(_r, _dt, _s) -> Dictionary: return {"impact": {}, "recovering": false, "was_recovering": false}
	md1.terrain_blade_reset = func() -> void: pass
	md1.rig.ground_sampler = Callable(lv4, "duelist_floor")
	md1.rig.attack_ground_move = Callable(lv4, "sentinel_ground_move")
	md1.sequence.patrol.ground_move = Callable(lv4, "sentinel_ground_move")
	md1.global_position = Vector3(0.0, 0.0, -12.3 * U)
	md1.phase = md1.Phase.MELEE
	md1.sequence.time = md1.Sequence.END
	md1.sequence.patrol.begin(md1.rig, 0.05)
	lv4.enemies.append(md1)

	var req_ww4 := _unit_radius(mw1) + _unit_radius(mw2)
	var req_wd4 := _unit_radius(mw1) + _unit_radius(md1)
	var min_ww4 := INF
	var min_wd4 := INF
	var overlap_frames_ww4 := 0
	var overlap_frames_wd4 := 0
	for _f4 in range(42):
		_place_player(lv4, pl4, Vector3.ZERO)
		mw1.set("_fire_cd", 12.0)
		mw2.set("_fire_cd", 12.0)
		mw1.set("_strafe", -1.0)
		mw2.set("_strafe", 1.0)
		await process_frame
		_disable_focus_pause()
		var pw1 := _unit_pos(mw1)
		var pw2 := _unit_pos(mw2)
		var pd1 := _unit_pos(md1)
		var d1 := Vector2(pw1.x - pw2.x, pw1.z - pw2.z).length()
		var d2 := minf(
			Vector2(pw1.x - pd1.x, pw1.z - pd1.z).length(),
			Vector2(pw2.x - pd1.x, pw2.z - pd1.z).length()
		)
		min_ww4 = minf(min_ww4, d1)
		min_wd4 = minf(min_wd4, d2)
		if d1 < req_ww4 - 0.025:
			overlap_frames_ww4 += 1
		if d2 < req_wd4 - 0.025:
			overlap_frames_wd4 += 1
	print("[GREEN_REPRO][Level 4] WheelxWheel:   min_dist=%.4f u vs req=%.4f u (overlaps=%d/42)" % [min_ww4, req_ww4, overlap_frames_ww4])
	print("[GREEN_REPRO][Level 4] WheelxDuelist: min_dist=%.4f u vs req=%.4f u (overlaps=%d/42)" % [min_wd4, req_wd4, overlap_frames_wd4])
	var f_out4 := FileAccess.open(RAW_DIR.path_join("issue7_green_repro_lv4.json"), FileAccess.WRITE)
	if f_out4 != null:
		f_out4.store_string(JSON.stringify({
			"renderer": adapter, "rendering_method": rmethod,
			"wheel_x_wheel_min_dist": min_ww4, "wheel_x_wheel_required": req_ww4, "wheel_x_wheel_overlap_frames": overlap_frames_ww4,
			"wheel_x_duelist_min_dist": min_wd4, "wheel_x_duelist_required": req_wd4, "wheel_x_duelist_overlap_frames": overlap_frames_wd4,
		}, "\t"))
		f_out4.close()
	return 0 if (overlap_frames_ww4 == 0 and overlap_frames_wd4 == 0) else 1


func _run_single_level_audit(idx: int, frames: int, adapter: String, rmethod: String) -> Dictionary:
	var ctx := await _open_wait(idx, 160000)
	var lv: Node = ctx["level"]
	var pl: Node = ctx["player"]
	if lv == null or pl == null:
		return {"level_index": idx, "ok": false, "error": "failed_to_open_level"}
	_apply_fast_window_options(Vector2i(640, 360))
	_disable_focus_pause()
	_session().set_game_param("rules.god_mode", true)

	# 若关卡尚未在 start_level deferred 中完成 setup_random_monster_collision_test，则显式触发一次确保激活
	await process_frame
	_disable_focus_pause()
	await process_frame
	_disable_focus_pause()
	var audit: Dictionary = lv.call("get_monster_collision_audit") if lv.has_method("get_monster_collision_audit") else {}
	if audit.is_empty() and lv.has_method("setup_random_monster_collision_test"):
		lv.call("setup_random_monster_collision_test")
		await process_frame
		_disable_focus_pause()

	for f in range(frames):
		await process_frame
		_disable_focus_pause()
		if lv.get("state") != "fight":
			lv.set("state", "fight")

	audit = (lv.call("get_monster_collision_audit") as Dictionary).duplicate(true)
	audit["renderer"] = adapter
	audit["rendering_method"] = rmethod
	audit["window_size"] = "%dx%d" % [root.size.x, root.size.y]
	var ok := int(audit.get("frames", 0)) >= frames \
		and int(audit.get("active_enemy_peak", 0)) >= 6 \
		and int(audit.get("pairs_checked", 0)) > 0 \
		and int(audit.get("same_kind_pairs_checked", 0)) > 0 \
		and int(audit.get("cross_kind_pairs_checked", 0)) > 0 \
		and int(audit.get("overlaps", 999)) == 0 \
		and int(audit.get("out_of_bounds", 999)) == 0 \
		and int(audit.get("nan_inf", 999)) == 0
	audit["ok"] = ok
	print("[AUDIT][Lv %02d %s] ok=%s frames=%d peak=%d pairs=%d (same=%d cross=%d) overlaps=%d oob=%d min_ratio=%.4f" % [
		idx + 1, String(audit.get("level_id", "")), str(ok),
		int(audit.get("frames", 0)), int(audit.get("active_enemy_peak", 0)),
		int(audit.get("pairs_checked", 0)), int(audit.get("same_kind_pairs_checked", 0)),
		int(audit.get("cross_kind_pairs_checked", 0)),
		int(audit.get("overlaps", -1)), int(audit.get("out_of_bounds", -1)),
		float(audit.get("min_clearance_ratio", 0.0)),
	])
	var out_p := RAW_DIR.path_join("issue7_green_lv%02d.json" % (idx + 1))
	var f_lv := FileAccess.open(out_p, FileAccess.WRITE)
	if f_lv != null:
		f_lv.store_string(JSON.stringify(audit, "\t"))
		f_lv.close()
	return audit


func _run() -> void:
	_disable_focus_pause()
	await process_frame
	_disable_focus_pause()
	DirAccess.make_dir_recursive_absolute(RAW_DIR)

	var only_lv := -1
	var frames := 160
	var green_shot_only := false
	var green_lv4_only := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only-level="):
			only_lv = int(a.trim_prefix("--only-level="))
		elif a.begins_with("--frames="):
			frames = maxi(30, int(a.trim_prefix("--frames=")))
		elif a == "--capture-green-shot-only":
			green_shot_only = true
		elif a == "--capture-green-lv4-repro":
			green_lv4_only = true

	var adapter := RenderingServer.get_video_adapter_name()
	var rmethod := RenderingServer.get_current_rendering_method()
	print("[VERIFY_ISSUE7] Renderer=", adapter, " method=", rmethod)
	if rmethod == "dummy" or adapter.is_empty():
		print("[VERIFY_ISSUE7] FATAL: headless/dummy renderer is forbidden! Must use real CPU Forward+ rendering.")
		quit(2)
		return

	if green_shot_only:
		var rc7 := await _run_green_repro_lv7(adapter, rmethod)
		quit(rc7)
		return
	if green_lv4_only:
		var rc4 := await _run_green_repro_lv4(adapter, rmethod)
		quit(rc4)
		return

	_apply_fast_window_options(Vector2i(640, 360))
	await process_frame
	_disable_focus_pause()

	var levels_to_run: Array[int] = []
	if only_lv >= 0:
		levels_to_run.append(only_lv)
	else:
		for i in 10:
			levels_to_run.append(i)

	var all_ok := true
	for idx in levels_to_run:
		var res := await _run_single_level_audit(idx, frames, adapter, rmethod)
		if not bool(res.get("ok", false)):
			all_ok = false

	quit(0 if all_ok else 1)
