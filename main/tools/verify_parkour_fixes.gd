extends SceneTree
## Black-box acceptance & regression suite for rooftop_parkour (Level #6) and
## shared R-key / death-screen fixes (R1-R6).
##
## Run on GPU (DISPLAY=:10) via:
##   sudo -u ithea env DISPLAY=:10 /home/ithea/.local/bin/godot \
##       --path /dat/projects/gamejam_2612_turn/main \
##       -s res://tools/verify_parkour_fixes.gd -- --no-mouse-capture
##
## Prints per-check [PASS] / [FAIL] lines and exits 0 iff all checks pass.

const Catalog = preload("res://core/level_catalog.gd")
const U := 1.0 / 0.547
const DT := 1.0 / 60.0

var _passes := 0
var _fails := 0
var _results: Array = []

var _session: Node
var _scene: Node
var _level: Node
var _player: Node
var _hud: Node
var _traffic: Node
var _waves: Object
var _city: Node
var _flow: Node
var _r2_true_cont_max_accel := 0.0


func _init() -> void:
	_run.call_deferred()


func _record(tag: String, ok: bool, detail := "") -> bool:
	var status := "PASS" if ok else "FAIL"
	var line := "[%s] %s%s" % [status, tag, (" — " + detail) if not detail.is_empty() else ""]
	print("[verify_parkour] " + line)
	_results.append({"tag": tag, "ok": ok, "detail": detail})
	if ok:
		_passes += 1
	else:
		_fails += 1
	return ok


func _abort(msg: String) -> void:
	_record("BOOT", false, msg)
	_finish()


func _finish() -> void:
	print("[verify_parkour] SUMMARY: %d passed, %d failed" % [_passes, _fails])
	quit(0 if _fails == 0 else 1)


func _get_session() -> Node:
	return root.get_node_or_null("TurnSession")


func _get_params() -> Node:
	if _session == null:
		return null
	var svc = _session.get("_services")
	if svc != null:
		return svc.get("p")
	return null


func _disable_focus_pause() -> void:
	if _session == null:
		return
	var cb := Callable(_session, "_pause_on_focus_loss")
	if root.focus_exited.is_connected(cb):
		root.focus_exited.disconnect(cb)
	if _session.has_method("_close_pause") and _session.get("_pause_menu") != null:
		_session.call("_close_pause")
	paused = false


func _set_god_mode(enabled: bool) -> void:
	if _session != null and _session.has_method("set_game_param"):
		_session.call("set_game_param", "rules.god_mode", enabled)


func _refresh_refs() -> bool:
	_scene = current_scene
	if _scene == null or not is_instance_valid(_scene):
		return false
	if _scene.get("_mouse_capture_enabled") != null:
		_scene.set("_mouse_capture_enabled", false)
	_level = _scene.get("level")
	_player = _scene.get("player")
	_hud = _scene.get("hud")
	if _level == null or _player == null or _hud == null:
		return false
	var mods = _level.get("modules")
	if mods is Dictionary:
		_traffic = mods.get("traffic")
		_city = mods.get("city")
	_waves = _level.get("waves")
	if _traffic != null and is_instance_valid(_traffic):
		_flow = _traffic.get("_flow")
	return _traffic != null and _waves != null and _city != null and _flow != null


func _open_rooftop() -> bool:
	_session = _get_session()
	if _session == null:
		return false
	_disable_focus_pause()
	var idx := Catalog.index_for_id("rooftop_parkour")
	if idx < 0:
		idx = 6
	var prev := current_scene
	_session.call("open_level", idx)

	var t0 := Time.get_ticks_msec()
	var deadline := t0 + 120000
	var last_log := 0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		_disable_focus_pause()
		var loading = _session.get("_loading")
		var cur := current_scene
		if int(_session.call("active_level_index")) == idx and cur != null and cur != prev \
				and cur.process_mode != Node.PROCESS_MODE_DISABLED \
				and loading == null and _refresh_refs():
			var st := String(_level.get("state"))
			if st == "fight":
				return true
		var elapsed := Time.get_ticks_msec() - t0
		if elapsed - last_log >= 5000:
			last_log = elapsed
			print("[verify_parkour] waiting for rooftop_parkour (%ds)..." % int(elapsed / 1000))
	return false


func _press_r_key() -> void:
	var ev_down := InputEventKey.new()
	ev_down.keycode = KEY_R
	ev_down.physical_keycode = KEY_R
	ev_down.pressed = true
	Input.parse_input_event(ev_down)
	Input.action_press("restart")


func _release_r_key() -> void:
	Input.action_release("restart")
	var ev_up := InputEventKey.new()
	ev_up.keycode = KEY_R
	ev_up.physical_keycode = KEY_R
	ev_up.pressed = false
	Input.parse_input_event(ev_up)


func _step_world_dt(dt: float) -> void:
	# Deterministic single-tick simulation matching main.gd + traffic.gd order.
	if _traffic != null and is_instance_valid(_traffic):
		_traffic.call("_step", dt)
	if _waves != null and is_instance_valid(_waves):
		if _waves.has_method("sync_platforms"):
			_waves.call("sync_platforms")
		if _waves.has_method("carry"):
			_waves.call("carry", dt)
	if _player != null and is_instance_valid(_player) and bool(_player.get("alive")):
		var rig: Node3D = _player.get("rig")
		var prev := rig.global_position if rig != null else Vector3.ZERO
		_player.call("step", dt, _level.get("arena"), _level.get("enemies"))
		_level.call("constrain_player", prev)
	if _level != null and is_instance_valid(_level):
		_level.call("step", dt, _level.call("context"))


func _set_manual_sim(manual: bool) -> void:
	if _scene != null and is_instance_valid(_scene):
		_scene.set_process(not manual)
	if _level != null and is_instance_valid(_level):
		_level.set_process(not manual)
	if _traffic != null and is_instance_valid(_traffic):
		_traffic.set("paused", manual)


# ===================================================================== RUNNER
func _run() -> void:
	print("[verify_parkour] starting verification on DISPLAY=%s (driver=%s)" % [
		OS.get_environment("DISPLAY"), DisplayServer.get_name()])
	if not await _open_rooftop():
		_abort("Failed to boot rooftop_parkour (level #6) within timeout")
		return

	print("[verify_parkour] rooftop_parkour ready: phase=%s cp=%s state=%s" % [
		String(_level.get("phase")), String(_level.get("checkpoint_phase")), String(_level.get("state"))])

	await _test_r6_building_b_no_checkpoint_prompt()
	await _test_r3_building_c_clearance_and_shader()
	await _test_r5_r_key_combat_death_and_ui()
	await _test_r4_river_wave_8s_spawn_timing()
	await _test_r2_main_traffic_180s_zero_collisions()
	await _test_r1_target_car_and_fall_death()

	_finish()


# ===================================================================== R6
func _test_r6_building_b_no_checkpoint_prompt() -> void:
	print("[verify_parkour] --- R6: Building B checkpoint prompt removal ---")
	_set_god_mode(true)
	_level.call("set_phase", "roof_a", false)
	_level.set("checkpoint_phase", "roof_a")
	await process_frame

	# Reset HUD checkpoint banner state before crossing onto Building B.
	_hud.set("_checkpoint_title", "")
	_hud.set("_checkpoint_detail", "")
	_hud.set("_checkpoint_left", 0.0)
	_hud.set("_checkpoint_reveal", 0.0)
	_hud.set("_checkpoint_target", 0.0)

	# Place player on Building B landing pad (parking trigger zone: z=1836.5..1916.5, y=73..77.2).
	_level.call("_place_at", Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 75.0, 1842.0) * U), true)
	for _i in 6:
		await physics_frame
		await process_frame

	var p_b := String(_level.get("phase"))
	var cp_b := String(_level.get("checkpoint_phase"))
	var title_b := String(_hud.get("_checkpoint_title"))
	var left_b := float(_hud.get("_checkpoint_left"))
	var target_b := float(_hud.get("_checkpoint_target"))
	var no_prompt := title_b.is_empty() and left_b <= 0.0 and target_b <= 0.0
	_record("R6.1 Building B phase=parking & checkpoint stays roof_a",
		p_b == "parking" and cp_b == "roof_a",
		"phase=%s checkpoint=%s" % [p_b, cp_b])
	_record("R6.2 Building B suppresses HUD checkpoint prompt",
		no_prompt,
		"title='%s' left=%.2f target=%.2f" % [title_b, left_b, target_b])

	# Verify Building C still updates checkpoint and shows HUD checkpoint prompt.
	_level.call("_place_at", Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 77.0, 1958.0) * U), true)
	for _i in 6:
		await physics_frame
		await process_frame

	var p_c := String(_level.get("phase"))
	var cp_c := String(_level.get("checkpoint_phase"))
	var title_c := String(_hud.get("_checkpoint_title"))
	var left_c := float(_hud.get("_checkpoint_left"))
	_record("R6.3 Building C announces checkpoint normally",
		p_c == "roof_c" and cp_c == "roof_c" and not title_c.is_empty() and left_c > 0.0,
		"phase=%s cp=%s title='%s' left=%.2f" % [p_c, cp_c, title_c, left_c])


# ===================================================================== R3
func _test_r3_building_c_clearance_and_shader() -> void:
	print("[verify_parkour] --- R3: Building C clearance & route_facade shader ---")
	# Ensure city chunks around jump-down feeder are built as MeshInstance3Ds too.
	if _city != null and _city.has_method("force_build_around"):
		_city.call("force_build_around", Vector3(0.0, 64.0, 2016.0) * U, 300.0, 1800.0)
	await process_frame

	var feeder_rt = _flow.call("get_feeder_path")
	var lanes: Array = _flow.get("LANES")
	var lane_samples: Array = [] # Array of {x, z, y, lat}
	if feeder_rt != null:
		var s := 0.0
		var total_len := float(feeder_rt.get("total_length"))
		while s <= total_len:
			var sm: Dictionary = feeder_rt.call("sample_at", s)
			var pt: Vector3 = sm["pos"]
			var tan: Vector3 = sm["tangent"]
			if pt.z >= 1940.0 and pt.z <= 2055.0 and pt.x >= -850.0 and pt.x <= 350.0:
				var right := Vector3(-tan.z, 0.0, tan.x).normalized()
				for lane in lanes:
					var lat := float(lane["lat"])
					var y_off := float(lane["y_off"])
					var cpos: Vector3 = pt + right * lat + Vector3(0.0, y_off, 0.0)
					lane_samples.append({"x": cpos.x, "z": cpos.z, "y": cpos.y, "lat": lat})
			s += 2.5

	var car_hx := 4.4 # largest vehicle half-width in FlowCar (truck 8.8m -> 4.4m)
	var min_req_clear := 3.0

	# 1) Check arena["solids"] near z=1940..2050
	var min_solid_clear := INF
	var solid_hits := 0
	var arena: Dictionary = _level.get("arena")
	var solids: Array = arena.get("solids", [])
	for sol in solids:
		var x0 := 0.0
		var x1 := 0.0
		var y0 := 0.0
		var y1 := 0.0
		var z0 := 0.0
		var z1 := 0.0
		if sol is AABB:
			var a: AABB = sol
			x0 = a.position.x / U
			x1 = (a.position.x + a.size.x) / U
			y0 = a.position.y / U
			y1 = (a.position.y + a.size.y) / U
			z0 = a.position.z / U
			z1 = (a.position.z + a.size.z) / U
		elif sol is Dictionary and sol.has("cx"):
			x0 = float(sol["cx"]) - float(sol["hx"])
			x1 = float(sol["cx"]) + float(sol["hx"])
			z0 = float(sol["cz"]) - float(sol["hz"])
			z1 = float(sol["cz"]) + float(sol["hz"])
			y0 = float(sol["y0"])
			y1 = float(sol["y1"])
		else:
			continue
		if z1 < 1935.0 or z0 > 2060.0 or y1 < 54.0 or y0 > 68.0:
			continue
		for ls in lane_samples:
			var lx := float(ls["x"])
			var lz := float(ls["z"])
			var dx := maxf(maxf(x0 - (lx + car_hx), (lx - car_hx) - x1), 0.0)
			var dz := maxf(maxf(z0 - (lz + car_hx), (lz - car_hx) - z1), 0.0)
			var clr := sqrt(dx * dx + dz * dz)
			min_solid_clear = minf(min_solid_clear, clr)
			if clr < min_req_clear:
				solid_hits += 1

	# 2) Check city building boxes near jump-down feeder
	var min_city_clear := INF
	var city_hits := 0
	if _city != null and _city.has_method("get_building_boxes_near_m"):
		for ls in lane_samples:
			var lx := float(ls["x"])
			var lz := float(ls["z"])
			var ly := float(ls["y"])
			var boxes: Array = _city.call("get_building_boxes_near_m", Vector3(lx, ly, lz), 24.0)
			for b in boxes:
				var by0 := float(b["y0"])
				var by1 := float(b["y1"])
				if by1 < 54.0 or by0 > 68.0:
					continue
				var bx0 := float(b["cx"]) - float(b["hx"])
				var bx1 := float(b["cx"]) + float(b["hx"])
				var bz0 := float(b["cz"]) - float(b["hz"])
				var bz1 := float(b["cz"]) + float(b["hz"])
				var dx := maxf(maxf(bx0 - (lx + car_hx), (lx - car_hx) - bx1), 0.0)
				var dz := maxf(maxf(bz0 - (lz + car_hx), (lz - car_hx) - bz1), 0.0)
				var clr := sqrt(dx * dx + dz * dz)
				min_city_clear = minf(min_city_clear, clr)
				if clr < min_req_clear:
					city_hits += 1

	# 3) Scan MeshInstance3D world-space triangles in route & city near z=1940..2050, y=54..68
	var min_mesh_clear := INF
	var mesh_hits := 0
	var scan_roots: Array = []
	var route_node = arena.get("node")
	if route_node is Node:
		scan_roots.append(route_node)
	if _city is Node:
		scan_roots.append(_city)
	for sroot in scan_roots:
		var mis: Array = (sroot as Node).find_children("*", "MeshInstance3D", true, false)
		for node_m in mis:
			var mi := node_m as MeshInstance3D
			if mi == null or mi.mesh == null or not mi.visible:
				continue
			var lname := String(mi.name).to_lower()
			if "water" in lname or "river" in lname or "rain" in lname or "sky" in lname:
				continue
			var xf := mi.global_transform
			var local_aabb := mi.mesh.get_aabb()
			var world_aabb := _transform_aabb(xf, local_aabb)
			if world_aabb.position.z + world_aabb.size.z < 1935.0 * U or world_aabb.position.z > 2060.0 * U:
				continue
			if world_aabb.position.y + world_aabb.size.y < 54.0 * U or world_aabb.position.y > 68.0 * U:
				continue
			for surf_i in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(surf_i)
				if arrays.is_empty():
					continue
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				var tri_count := int(idxs.size() / 3) if not idxs.is_empty() else int(verts.size() / 3)
				for t_i in tri_count:
					var i0 := idxs[t_i * 3] if not idxs.is_empty() else (t_i * 3)
					var i1 := idxs[t_i * 3 + 1] if not idxs.is_empty() else (t_i * 3 + 1)
					var i2 := idxs[t_i * 3 + 2] if not idxs.is_empty() else (t_i * 3 + 2)
					var v0: Vector3 = (xf * verts[i0]) / U
					var v1: Vector3 = (xf * verts[i1]) / U
					var v2: Vector3 = (xf * verts[i2]) / U
					var ty0 := minf(v0.y, minf(v1.y, v2.y))
					var ty1 := maxf(v0.y, maxf(v1.y, v2.y))
					if ty1 < 54.0 or ty0 > 68.0:
						continue
					var tz0 := minf(v0.z, minf(v1.z, v2.z))
					var tz1 := maxf(v0.z, maxf(v1.z, v2.z))
					if tz1 < 1935.0 or tz0 > 2060.0:
						continue
					var tx0 := minf(v0.x, minf(v1.x, v2.x))
					var tx1 := maxf(v0.x, maxf(v1.x, v2.x))
					if tx1 < -860.0 or tx0 > 360.0:
						continue
					for ls in lane_samples:
						var lx := float(ls["x"])
						var lz := float(ls["z"])
						var dx := maxf(maxf(tx0 - (lx + car_hx), (lx - car_hx) - tx1), 0.0)
						var dz := maxf(maxf(tz0 - (lz + car_hx), (lz - car_hx) - tz1), 0.0)
						var clr := sqrt(dx * dx + dz * dz)
						min_mesh_clear = minf(min_mesh_clear, clr)
						if clr < min_req_clear:
							mesh_hits += 1

	_record("R3.1 Zero Building C / solid / mesh intersections near feeder (>=3.0m clearance)",
		not lane_samples.is_empty() and solid_hits == 0 and city_hits == 0 and mesh_hits == 0,
		"samples=%d solid_hits=%d (min=%.2fm) city_hits=%d (min=%.2fm) mesh_hits=%d (min=%.2fm)" % [
			lane_samples.size(), solid_hits, min_solid_clear, city_hits, min_city_clear, mesh_hits, min_mesh_clear])

	# 4) Check route_facade.gdshader assigns EMISSION = em;
	var shader_ok := false
	var shader_source := ""
	if route_node is Node:
		for node_m in (route_node as Node).find_children("*", "MeshInstance3D", true, false):
			var mi := node_m as MeshInstance3D
			if mi == null:
				continue
			var mats_to_check: Array = []
			if mi.material_override != null:
				mats_to_check.append(mi.material_override)
			if mi.mesh != null:
				for si in mi.mesh.get_surface_count():
					mats_to_check.append(mi.mesh.surface_get_material(si))
			for mat in mats_to_check:
				if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
					var sh := (mat as ShaderMaterial).shader
					var sp := sh.resource_path
					if sp.ends_with("route_facade.gdshader") or "window_glow" in sh.code:
						shader_source = sh.code
						break
			if not shader_source.is_empty():
				break
	if shader_source.is_empty():
		for candidate in [
			"res://runtime/levels/rooftop_parkour/route/gfx/route_facade.gdshader",
			"res://rooftop_parkour/src/route/gfx/route_facade.gdshader",
		]:
			if FileAccess.file_exists(candidate):
				shader_source = FileAccess.get_file_as_string(candidate)
				break
	for raw_line in shader_source.split("\n"):
		var line := raw_line.strip_edges()
		if line.begins_with("//"):
			continue
		if "EMISSION" in line and "=" in line and "em" in line:
			shader_ok = true
			break
	_record("R3.2 route_facade.gdshader assigns EMISSION = em;",
		shader_ok,
		"found=%s code_len=%d" % [str(shader_ok), shader_source.length()])


# ===================================================================== R5
func _collect_hud_texts(node: Node, labels: Array, buttons: Array) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is CanvasItem and not (node as CanvasItem).visible:
		return
	if node is Label:
		labels.append((node as Label).text)
	elif node is Button:
		buttons.append((node as Button).text)
	for ch in node.get_children():
		_collect_hud_texts(ch, labels, buttons)


func _test_r5_r_key_combat_death_and_ui() -> void:
	print("[verify_parkour] --- R5: R-key combat death parity + death UI ---")
	_set_manual_sim(false)
	paused = false
	_level.call("set_phase", "roof_c", false)
	_level.set("checkpoint_phase", "roof_c")
	_level.call("_place_at", Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 77.0, 1962.0) * U), false)
	_level.set("state", "fight")
	_level.set("state_t", 0.0)
	await process_frame

	# 1) god_mode = true: pressing R must NOT kill player
	_set_god_mode(true)
	await process_frame
	_press_r_key()
	await process_frame
	await process_frame
	_release_r_key()
	await process_frame
	_record("R5.1 god_mode=true blocks R-key death",
		bool(_player.get("alive")) and String(_level.get("state")) != "dead",
		"alive=%s state=%s" % [str(_player.get("alive")), String(_level.get("state"))])

	# 2) god_mode = false: pressing R triggers combat death check (even during invuln)
	_set_god_mode(false)
	_player.set("invuln", 0.5)
	await process_frame
	_press_r_key()
	await process_frame
	await process_frame
	_release_r_key()
	await process_frame

	var alive_after_r := bool(_player.get("alive"))
	var state_after_r := String(_level.get("state"))
	var cause_after_r := String(_player.get("last_cause"))
	var death_node = _hud.get("_death")
	var labels: Array = []
	var buttons: Array = []
	if death_node is Node:
		_collect_hud_texts(death_node, labels, buttons)

	var expected_cause_line := "在又一条时间线上 Sivi死于高维力量介入失控混乱死"
	var expected_hint_line := "按R重生到新的时间线"
	var has_cause_line := expected_cause_line in labels
	var has_hint_line := expected_hint_line in labels
	var has_retry_btn := false
	for bt in buttons:
		if "重试" in String(bt):
			has_retry_btn = true

	_record("R5.2 R-key with god_mode=false kills player via combat death check",
		(not alive_after_r) and state_after_r == "dead" and cause_after_r == "死于高维力量介入失控混乱死",
		"alive=%s state=%s cause='%s'" % [str(alive_after_r), state_after_r, cause_after_r])
	_record("R5.3 Death screen exact cause & hint text, NO retry button",
		death_node != null and is_instance_valid(death_node) and has_cause_line and has_hint_line and (not has_retry_btn),
		"labels=%s buttons=%s" % [str(labels), str(buttons)])

	# 3) Death screen must persist > 2.5s without auto-closing (death_delay is 1.6s)
	var persisted := true
	var real_t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - real_t0 < 2700:
		await process_frame
		if String(_level.get("state")) != "dead" or bool(_player.get("alive")):
			persisted = false
			break
	var dn_still = _hud.get("_death")
	_record("R5.4 Death screen persists > 2.5s without auto-closing",
		persisted and dn_still != null and is_instance_valid(dn_still) and String(_level.get("state")) == "dead",
		"state=%s death_node_valid=%s" % [String(_level.get("state")), str(dn_still != null and is_instance_valid(dn_still))])

	# 4) Pressing R on death screen respawns player cleanly matching combat death reset
	_press_r_key()
	for _i in 4:
		await process_frame
	_release_r_key()
	for _i in 4:
		await process_frame

	var r_respawn_alive := bool(_player.get("alive"))
	var r_respawn_state := String(_level.get("state"))
	var r_respawn_cause := String(_player.get("last_cause"))
	var r_respawn_hp := float(_player.get("hp"))
	var r_death_cleared := _hud.get("_death") == null or not is_instance_valid(_hud.get("_death"))
	var r_respawn_swings := int(_player.get("swing_serial"))
	var r_respawn_hits := int((_player.get("parry_stats") as Dictionary).get("hits", -1))

	# Wait for intro -> fight, then compare against genuine combat death respawn
	var w := 0
	while String(_level.get("state")) == "intro" and w < 180:
		await process_frame
		w += 1
	_player.set("invuln", 0.0)
	_player.call("hurt", 9999.0, Vector3.FORWARD, "死于测试敌方单位")
	for _i in 4:
		await process_frame
	var combat_dead := (not bool(_player.get("alive"))) and String(_level.get("state")) == "dead"
	_press_r_key()
	for _i in 4:
		await process_frame
	_release_r_key()
	for _i in 4:
		await process_frame
	var c_respawn_alive := bool(_player.get("alive"))
	var c_respawn_cause := String(_player.get("last_cause"))
	var c_respawn_hp := float(_player.get("hp"))
	var c_respawn_swings := int(_player.get("swing_serial"))
	var c_respawn_hits := int((_player.get("parry_stats") as Dictionary).get("hits", -1))

	_record("R5.5 Pressing R on death screen respawns with full combat-parity state reset",
		r_respawn_alive and r_respawn_state != "dead" and r_death_cleared and r_respawn_cause == "" \
			and combat_dead and c_respawn_alive \
			and is_equal_approx(r_respawn_hp, c_respawn_hp) \
			and r_respawn_swings == c_respawn_swings and r_respawn_hits == c_respawn_hits,
		"R(alive=%s state=%s hp=%.1f hits=%d) combat(dead=%s alive=%s hp=%.1f hits=%d)" % [
			str(r_respawn_alive), r_respawn_state, r_respawn_hp, r_respawn_hits,
			str(combat_dead), str(c_respawn_alive), c_respawn_hp, c_respawn_hits])


# ===================================================================== R4
func _active_river_enemy_count() -> int:
	var n := 0
	var groups: Variant = _waves.get("_groups")
	if groups is Dictionary and groups.has("river"):
		var arr = groups["river"]
		if arr is Array:
			for e in arr:
				if e != null and is_instance_valid(e) and bool(e.get("alive")) and (not (e is Node3D) or (e as Node3D).visible):
					n += 1
	return n


func _test_r4_river_wave_8s_spawn_timing() -> void:
	print("[verify_parkour] --- R4: River first-wave monster spawn timing (8.0 +- 0.25s) ---")
	_set_god_mode(false)
	_set_manual_sim(true)

	# Ensure clean roof_c state before boarding river car
	_level.call("set_phase", "roof_c", false)
	_level.set("checkpoint_phase", "roof_c")
	_level.set("state", "fight")
	_level.set("state_t", 0.0)
	_waves.call("clear_previous_waves", [])
	var groups_dict: Variant = _waves.get("_groups")
	if groups_dict is Dictionary:
		groups_dict.erase("river")
	var cleared_dict: Variant = _waves.get("_cleared")
	if cleared_dict is Dictionary:
		cleared_dict.erase("river")

	# Pick a feeder car at the jump-down span near (0, 62, 2016)
	var fcar = _flow.call("closest_car_to", Vector3(0.0, 62.0, 2016.0), 150.0, "feeder")
	if fcar == null:
		fcar = _flow.call("closest_car_to", Vector3(0.0, 62.0, 2000.0), 250.0, "feeder")
	if fcar == null:
		_record("R4.0 Feeder car found for river boarding", false, "no feeder car")
		_set_manual_sim(false)
		return

	_level.call("_mount_player_on_car", fcar, false)
	_level.call("set_phase", "river_wave", true)

	# 1) Initial boarding timing check
	var early_spawned := false
	var early_count := 0
	var t_spawn := -1.0
	var sim_t := 0.0
	var ticks := 0
	while sim_t <= 9.5:
		_step_world_dt(DT)
		sim_t += DT
		ticks += 1
		var cnt := _active_river_enemy_count()
		if sim_t <= 7.70 and cnt > 0:
			early_spawned = true
			early_count = cnt
			break
		if t_spawn < 0.0 and cnt > 0:
			t_spawn = sim_t
		if t_spawn >= 0.0 and sim_t >= t_spawn + 0.3:
			break
		if (ticks % 20) == 0:
			await process_frame

	var init_ok := (not early_spawned) and t_spawn >= 7.75 and t_spawn <= 8.25 and _active_river_enemy_count() > 0
	_record("R4.1 Initial river boarding spawns monsters at 8.0 +- 0.25s (0 active in 0..7.7s)",
		init_ok,
		"t_spawn=%.3fs early=%s (cnt=%d) active_now=%d" % [t_spawn, str(early_spawned), early_count, _active_river_enemy_count()])

	# 2) Kill player at river_wave checkpoint and respawn via R, then verify 8.0s delay again
	_set_manual_sim(false)
	_player.set("invuln", 0.0)
	_level.set("state", "fight")
	_press_r_key()
	for _i in 4:
		await process_frame
	_release_r_key()
	for _i in 4:
		await process_frame
	var died_ok := (not bool(_player.get("alive"))) and String(_level.get("state")) == "dead"

	# Press R on death screen to respawn at river_wave checkpoint
	_press_r_key()
	for _i in 4:
		await process_frame
	_release_r_key()
	# Pause manual sim right at respawn t~0
	_set_manual_sim(true)

	var cp_after := String(_level.get("checkpoint_phase"))
	var phase_after := String(_level.get("phase"))
	var immediate_cnt := _active_river_enemy_count()
	var early_respawn := false
	var early_respawn_cnt := 0
	var t_spawn_respawn := -1.0
	var sim_t2 := 0.0
	var ticks2 := 0
	if immediate_cnt > 0:
		early_respawn = true
		early_respawn_cnt = immediate_cnt
	else:
		while sim_t2 <= 9.5:
			_step_world_dt(DT)
			sim_t2 += DT
			ticks2 += 1
			var cnt2 := _active_river_enemy_count()
			if sim_t2 <= 7.70 and cnt2 > 0:
				early_respawn = true
				early_respawn_cnt = cnt2
				break
			if t_spawn_respawn < 0.0 and cnt2 > 0:
				t_spawn_respawn = sim_t2
			if t_spawn_respawn >= 0.0 and sim_t2 >= t_spawn_respawn + 0.3:
				break
			if (ticks2 % 20) == 0:
				await process_frame

	_set_manual_sim(false)
	var respawn_ok := died_ok and cp_after == "river_wave" and phase_after == "river_wave" \
		and (not early_respawn) and t_spawn_respawn >= 7.75 and t_spawn_respawn <= 8.25 \
		and _active_river_enemy_count() > 0
	_record("R4.2 Post-respawn river_wave spawns monsters at 8.0 +- 0.25s (0 active in 0..7.7s)",
		respawn_ok,
		"died=%s phase=%s cp=%s t_spawn=%.3fs early=%s (cnt=%d) active_now=%d" % [
			str(died_ok), phase_after, cp_after, t_spawn_respawn, str(early_respawn), early_respawn_cnt, _active_river_enemy_count()])


# ===================================================================== R2 (OBB helpers)
static func _obb_overlap_3d(xf_a: Transform3D, half_a: Vector2, h_a: float,
		xf_b: Transform3D, half_b: Vector2, h_b: float) -> bool:
	# Car root origin is deck top centre; hull spans [origin.y - h*U, origin.y].
	var ya1 := xf_a.origin.y
	var ya0 := ya1 - h_a * U
	var yb1 := xf_b.origin.y
	var yb0 := yb1 - h_b * U
	if ya1 <= yb0 + 0.02 * U or yb1 <= ya0 + 0.02 * U:
		return false
	var pax := xf_a.origin.x
	var paz := xf_a.origin.z
	var pbx := xf_b.origin.x
	var pbz := xf_b.origin.z
	var dx := pax - pbx
	var dz := paz - pbz
	var ax := Vector2(xf_a.basis.x.x, xf_a.basis.x.z).normalized()
	var az := Vector2(xf_a.basis.z.x, xf_a.basis.z.z).normalized()
	var bx := Vector2(xf_b.basis.x.x, xf_b.basis.x.z).normalized()
	var bz := Vector2(xf_b.basis.z.x, xf_b.basis.z.z).normalized()
	var eax := half_a.x * U
	var eaz := half_a.y * U
	var ebx := half_b.x * U
	var ebz := half_b.y * U
	for axis in [ax, az, bx, bz]:
		var proj_a := absf(ax.dot(axis)) * eax + absf(az.dot(axis)) * eaz
		var proj_b := absf(bx.dot(axis)) * ebx + absf(bz.dot(axis)) * ebz
		var dist := absf(dx * axis.x + dz * axis.y)
		if dist >= proj_a + proj_b - 0.02 * U:
			return false
	return true


func _check_flow_obb_collisions(cars: Array, first_hit_out: Array) -> int:
	var n := cars.size()
	if n < 2:
		return 0
	var x_pairs: Array = []
	x_pairs.resize(n)
	for i in n:
		var c = cars[i]
		x_pairs[i] = [float(c.curr_transform.origin.x), i]
	x_pairs.sort_custom(func(a, b): return a[0] < b[0])
	var max_span_u := 24.0 * U
	var hits := 0
	for a_idx in n:
		var xa: float = x_pairs[a_idx][0]
		var ia: int = int(x_pairs[a_idx][1])
		var ca = cars[ia]
		var xfa: Transform3D = ca.curr_transform
		var ha: Vector2 = ca.deck_half_m
		var hya: float = float(ca.deck_height_m)
		for b_idx in range(a_idx + 1, n):
			var xb: float = x_pairs[b_idx][0]
			if xb - xa > max_span_u:
				break
			var ib: int = int(x_pairs[b_idx][1])
			var cb = cars[ib]
			var xfb: Transform3D = cb.curr_transform
			if absf(xfa.origin.z - xfb.origin.z) > max_span_u:
				continue
			if _obb_overlap_3d(xfa, ha, hya, xfb, cb.deck_half_m, float(cb.deck_height_m)):
				hits += 1
				if first_hit_out.size() < 5:
					first_hit_out.append("%s vs %s at %s" % [
						String(ca.car_id), String(cb.car_id), str(xfa.origin / U)])
	return hits


func _test_r2_main_traffic_180s_zero_collisions() -> void:
	print("[verify_parkour] --- R2: Main traffic >= 180s simulation (every-tick 3D OBB, avoid <= 3) ---")
	_set_manual_sim(true)
	_waves.call("clear_previous_waves", [])

	# Reset flow telemetry cleanly before the 180s audit window.
	if _traffic.has_method("reset_flow_stats"):
		_traffic.call("reset_flow_stats")
	elif _flow.has_method("reset_flow_stats"):
		_flow.call("reset_flow_stats")
	else:
		_flow.set("_collision_count", 0)
		_flow.set("_main_max_accel_mps2", 0.0)

	var cars: Array = _flow.get("cars")
	var car_count := cars.size()
	var total_ticks := 180 * 60 # 10,800 ticks = 180.0 s
	var obb_collisions := 0
	var first_hits: Array = []

	var prev_pos_m: Array = []
	var prev_vel_m: Array = []
	var has_vel: PackedByteArray = PackedByteArray()
	prev_pos_m.resize(car_count)
	prev_vel_m.resize(car_count)
	has_vel.resize(car_count)
	has_vel.fill(0)
	for i in car_count:
		prev_pos_m[i] = (cars[i].curr_transform as Transform3D).origin / U
		prev_vel_m[i] = Vector3.ZERO

	var true_cont_max_accel := 0.0
	for tick in total_ticks:
		_flow.call("advance", DT)
		obb_collisions += _check_flow_obb_collisions(cars, first_hits)
		for i in car_count:
			var c = cars[i]
			var p_m: Vector3 = (c.curr_transform as Transform3D).origin / U
			var step_m := p_m.distance_to(prev_pos_m[i])
			var jumped := bool(c.get("just_teleported")) if c.get("just_teleported") != null else false
			if jumped or step_m > 1.5:
				has_vel[i] = 0
			else:
				var v_m := (p_m - (prev_pos_m[i] as Vector3)) / DT
				if has_vel[i] == 1:
					var a_m := (v_m - (prev_vel_m[i] as Vector3)).length() / DT
					true_cont_max_accel = maxf(true_cont_max_accel, a_m)
				prev_vel_m[i] = v_m
				has_vel[i] = 1
			prev_pos_m[i] = p_m
		if (tick % 600) == 0:
			await process_frame

	var max_avoid_observed := 0
	for c in cars:
		if is_instance_valid(c) and c.get("avoid_count") != null:
			max_avoid_observed = maxi(max_avoid_observed, int(c.get("avoid_count")))

	var stats: Dictionary = {}
	if _traffic.has_method("get_flow_stats"):
		stats = _traffic.call("get_flow_stats")
	elif _flow.has_method("get_flow_stats"):
		stats = _flow.call("get_flow_stats")

	var has_keys := stats.has("collisions") and stats.has("max_avoid_count") \
		and stats.has("main_max_accel_mps2") and stats.has("car_count")
	var stats_col := int(stats.get("collisions", -1))
	var stats_avoid := int(stats.get("max_avoid_count", 999))
	var stats_cars := int(stats.get("car_count", 0))
	var main_max_acc := float(stats.get("main_max_accel_mps2", 0.0))

	_record("R2.1 TrafficFlow 180s zero OBB collisions (every tick) across all cars",
		car_count >= 400 and obb_collisions == 0 and has_keys and stats_col == 0 and stats_cars >= 400,
		"cars=%d stats_cars=%d obb_hits=%d stats_col=%d stats_max_acc=%.2f true_cont_acc=%.2f first=%s" % [
			car_count, stats_cars, obb_collisions, stats_col, main_max_acc, true_cont_max_accel, str(first_hits)])
	_record("R2.2 Per-car avoidance count <= 3 across 180s",
		has_keys and max_avoid_observed <= 3 and stats_avoid <= 3,
		"observed_max_avoid=%d stats_max_avoid=%d" % [max_avoid_observed, stats_avoid])
	_set_manual_sim(false)
	_r2_true_cont_max_accel = true_cont_max_accel


# ===================================================================== R1
func _car_hits_static_or_flow(car: Node3D, flow_cars: Array, allow_central_pad := false) -> String:
	var xf: Transform3D = car.get("curr_transform")
	var pos_m := xf.origin / U
	var half_m: Vector2 = car.get("deck_half_m")
	var h_m: float = float(car.get("deck_height_m"))
	var car_y0 := pos_m.y - h_m
	var car_y1 := pos_m.y
	var ex := absf(xf.basis.x.x) * half_m.x + absf(xf.basis.z.x) * half_m.y
	var ez := absf(xf.basis.x.z) * half_m.x + absf(xf.basis.z.z) * half_m.y

	# Near central landing pad at finish, touching the landing pad top is expected.
	if allow_central_pad and pos_m.z >= 5405.0 and pos_m.y >= 654.0:
		return ""

	if _city != null and _city.has_method("get_building_boxes_near_m"):
		var boxes: Array = _city.call("get_building_boxes_near_m", pos_m, 30.0)
		for b in boxes:
			var by0 := float(b["y0"])
			var by1 := float(b["y1"])
			if car_y1 <= by0 + 0.1 or car_y0 >= by1 - 0.1:
				continue
			var bx := float(b["cx"])
			var bz := float(b["cz"])
			var bhx := float(b["hx"])
			var bhz := float(b["hz"])
			if absf(pos_m.x - bx) < bhx + ex and absf(pos_m.z - bz) < bhz + ez:
				return "building(cx=%.1f,cz=%.1f,y=%.1f..%.1f) vs car(%.1f,%.1f,%.1f)" % [
					bx, bz, by0, by1, pos_m.x, pos_m.y, pos_m.z]

	var arena: Variant = _level.get("arena") if _level != null else null
	if arena is Dictionary:
		for sol in arena.get("solids", []):
			var x0 := 0.0
			var x1 := 0.0
			var y0 := 0.0
			var y1 := 0.0
			var z0 := 0.0
			var z1 := 0.0
			if sol is AABB:
				var a: AABB = sol
				x0 = a.position.x / U
				x1 = (a.position.x + a.size.x) / U
				y0 = a.position.y / U
				y1 = (a.position.y + a.size.y) / U
				z0 = a.position.z / U
				z1 = (a.position.z + a.size.z) / U
			elif sol is Dictionary and sol.has("cx"):
				x0 = float(sol["cx"]) - float(sol["hx"])
				x1 = float(sol["cx"]) + float(sol["hx"])
				z0 = float(sol["cz"]) - float(sol["hz"])
				z1 = float(sol["cz"]) + float(sol["hz"])
				y0 = float(sol["y0"])
				y1 = float(sol["y1"])
			else:
				continue
			if car_y1 <= y0 + 0.1 or car_y0 >= y1 - 0.1:
				continue
			if pos_m.x + ex > x0 and pos_m.x - ex < x1 and pos_m.z + ez > z0 and pos_m.z - ez < z1:
				return "solid(x=%.1f..%.1f,y=%.1f..%.1f,z=%.1f..%.1f) vs car(%.1f,%.1f,%.1f)" % [
					x0, x1, y0, y1, z0, z1, pos_m.x, pos_m.y, pos_m.z]

	for fc in flow_cars:
		if not is_instance_valid(fc):
			continue
		var fxf: Transform3D = fc.curr_transform
		if absf(fxf.origin.y - xf.origin.y) > 8.0 * U:
			continue
		if absf(fxf.origin.x - xf.origin.x) > 24.0 * U or absf(fxf.origin.z - xf.origin.z) > 24.0 * U:
			continue
		if _obb_overlap_3d(xf, half_m, h_m, fxf, fc.deck_half_m, float(fc.deck_height_m)):
			return "flow_car(%s) at %s" % [String(fc.car_id), str(fxf.origin / U)]
	return ""


func _run_target_point_probe(k: int, s_k: float, loop_rt: Object, full_ride: bool) -> Dictionary:
	_waves.call("clear_previous_waves", [])
	_waves.set("_final_active", false)
	_traffic.call("clear_final_wave_cars")
	_traffic.call("debug_set_convoy_s", s_k, "loop")
	var loop_len := float(loop_rt.get("total_length"))
	var ref_sm: Dictionary = loop_rt.call("sample_at", fposmod(s_k + 85.0, loop_len))
	_traffic.call("_reset_target_car_for_respawn", ref_sm["pos"])
	var tcar: Node3D = _traffic.call("get_target_car")
	if tcar == null or not is_instance_valid(tcar):
		return {"ok": false, "err": "no target car at k=%d" % k}

	_level.set("phase", "target_appears")
	_level.set("checkpoint_phase", "target_appears")
	_level.set("state", "fight")
	_level.set("_respawn_cd", 0.0)
	_level.call("_mount_player_on_car", tcar, false)
	_level.call("on_target_car_boarded")
	if not full_ride:
		# Keep waves from re-arming 5-enemy rigs on k=1..7 while still testing full trajectory.
		_waves.set("_final_active", true)
		_waves.set("_final_stage", 3)
	_traffic.call("begin_target_high_loop")

	var flow_cars: Array = _flow.get("cars")
	var y0_m: float = (tcar.get("curr_transform") as Transform3D).origin.y / U
	var sep_y_at_52 := 0.0
	var sep_t := -1.0
	var max_step_m := 0.0
	var max_meas_acc := 0.0
	var jitter_reversals := 0
	var target_clips: Array = []
	var escort_clips: Array = []
	var escort_min_y := INF
	var max_escort_seen := 0

	var prev_pos: Vector3 = (tcar.get("curr_transform") as Transform3D).origin / U
	var prev_vel := Vector3.ZERO
	var prev_ay := 0.0
	var last_ay_flip_t := -10.0

	var tel_pre: Dictionary = _traffic.call("get_target_telemetry")
	var trans_dur := float(tel_pre.get("transition_dur_s", 999.0))
	var high_target_t := maxf(trans_dur + (50.0 if full_ride else 22.0), 32.0)

	var high_sim_t := 0.0
	var tick := 0
	while high_sim_t < high_target_t:
		_step_world_dt(DT)
		high_sim_t += DT
		tick += 1

		var txf: Transform3D = tcar.get("curr_transform")
		var pos_m: Vector3 = txf.origin / U
		var step_m := pos_m.distance_to(prev_pos)
		var vel_m := (pos_m - prev_pos) / DT
		var acc_m := (vel_m - prev_vel) / DT
		if tick >= 2:
			max_step_m = maxf(max_step_m, step_m)
		if tick >= 3:
			max_meas_acc = maxf(max_meas_acc, acc_m.length())
			if (acc_m.y > 2.0 and prev_ay < -2.0) or (acc_m.y < -2.0 and prev_ay > 2.0):
				if high_sim_t - last_ay_flip_t <= 0.25 and absf(acc_m.y - prev_ay) > 4.0:
					jitter_reversals += 1
				last_ay_flip_t = high_sim_t
		prev_ay = acc_m.y
		prev_vel = vel_m
		prev_pos = pos_m

		if high_sim_t <= 5.25:
			sep_y_at_52 = maxf(sep_y_at_52, pos_m.y)
			if sep_t < 0.0 and bool(_traffic.call("is_target_separated")) and pos_m.y >= 92.0:
				sep_t = high_sim_t

		if high_sim_t >= 0.4:
			var hit := _car_hits_static_or_flow(tcar, flow_cars, false)
			if not hit.is_empty() and target_clips.size() < 5:
				target_clips.append("high@%.2fs: %s" % [high_sim_t, hit])

		if full_ride:
			var cur_fcars: Array = _traffic.call("get_final_wave_cars")
			max_escort_seen = maxi(max_escort_seen, cur_fcars.size())
			var t_half: Vector2 = tcar.get("deck_half_m")
			var t_hm := float(tcar.get("deck_height_m"))
			for ei in cur_fcars.size():
				var fc = cur_fcars[ei]
				if not is_instance_valid(fc):
					continue
				var fxf: Transform3D = fc.get("curr_transform")
				var fpos_m: Vector3 = fxf.origin / U
				escort_min_y = minf(escort_min_y, fpos_m.y)
				var f_half: Vector2 = fc.get("deck_half_m")
				var f_hm := float(fc.get("deck_height_m"))
				if _obb_overlap_3d(txf, t_half, t_hm, fxf, f_half, f_hm) and escort_clips.size() < 5:
					escort_clips.append("escort_vs_target@%.1fs(%s)" % [high_sim_t, String(fc.get("car_id"))])
				for ej in range(ei + 1, cur_fcars.size()):
					var fc2 = cur_fcars[ej]
					if is_instance_valid(fc2):
						if _obb_overlap_3d(fxf, f_half, f_hm, fc2.get("curr_transform"), fc2.get("deck_half_m"), float(fc2.get("deck_height_m"))) and escort_clips.size() < 5:
							escort_clips.append("escort_vs_escort@%.1fs" % high_sim_t)
				var ehit := _car_hits_static_or_flow(fc, flow_cars, false)
				if not ehit.is_empty() and escort_clips.size() < 5:
					escort_clips.append("escort@%.1fs: %s" % [high_sim_t, ehit])

		if (tick % 60) == 0:
			await process_frame

	_level.call("set_phase", "ascent", false)
	_traffic.call("begin_target_ascent")
	var ascent_t := 0.0
	var ascent_tick := 0
	var arrived := false
	while ascent_t < 92.0:
		_step_world_dt(DT)
		ascent_t += DT
		ascent_tick += 1

		var txf: Transform3D = tcar.get("curr_transform")
		var pos_m: Vector3 = txf.origin / U
		var step_m := pos_m.distance_to(prev_pos)
		var vel_m := (pos_m - prev_pos) / DT
		var acc_m := (vel_m - prev_vel) / DT
		# Check EVERY tick including the exact high->ascent handoff tick (ascent_tick == 1)
		max_step_m = maxf(max_step_m, step_m)
		max_meas_acc = maxf(max_meas_acc, acc_m.length())
		if (acc_m.y > 2.0 and prev_ay < -2.0) or (acc_m.y < -2.0 and prev_ay > 2.0):
			if ascent_t - last_ay_flip_t <= 0.25 and absf(acc_m.y - prev_ay) > 4.0:
				jitter_reversals += 1
			last_ay_flip_t = ascent_t
		prev_ay = acc_m.y
		prev_vel = vel_m
		prev_pos = pos_m

		var hit := _car_hits_static_or_flow(tcar, flow_cars, true)
		if not hit.is_empty() and target_clips.size() < 5:
			target_clips.append("ascent@%.2fs: %s" % [ascent_t, hit])

		if full_ride:
			var cur_fcars_a: Array = _traffic.call("get_final_wave_cars")
			max_escort_seen = maxi(max_escort_seen, cur_fcars_a.size())
			var t_half_a: Vector2 = tcar.get("deck_half_m")
			var t_hm_a := float(tcar.get("deck_height_m"))
			for ei in cur_fcars_a.size():
				var fc = cur_fcars_a[ei]
				if not is_instance_valid(fc):
					continue
				var fxf: Transform3D = fc.get("curr_transform")
				var fpos_m: Vector3 = fxf.origin / U
				escort_min_y = minf(escort_min_y, fpos_m.y)
				var f_half: Vector2 = fc.get("deck_half_m")
				var f_hm := float(fc.get("deck_height_m"))
				if _obb_overlap_3d(txf, t_half_a, t_hm_a, fxf, f_half, f_hm) and escort_clips.size() < 5:
					escort_clips.append("ascent_escort_vs_target@%.1fs(%s)" % [ascent_t, String(fc.get("car_id"))])
				var ehit := _car_hits_static_or_flow(fc, flow_cars, true)
				if not ehit.is_empty() and escort_clips.size() < 5:
					escort_clips.append("ascent_escort@%.1fs: %s" % [ascent_t, ehit])

		if bool(_traffic.call("is_target_arrived")) or String(_level.get("phase")) == "finish":
			arrived = true
			break
		if (ascent_tick % 60) == 0:
			await process_frame

	var tel: Dictionary = _traffic.call("get_target_telemetry")
	var player_pos_m: Vector3 = (_player.get("rig") as Node3D).global_position / U
	return {
		"ok": true,
		"k": k,
		"s_k": s_k,
		"y0_m": y0_m,
		"sep_t": sep_t,
		"sep_y": sep_y_at_52,
		"max_step_m": max_step_m,
		"max_meas_acc": max_meas_acc,
		"jitter": jitter_reversals,
		"target_clips": target_clips,
		"escort_clips": escort_clips,
		"escort_min_y": escort_min_y,
		"max_escort_seen": max_escort_seen,
		"arrived": arrived,
		"phase": String(_level.get("phase")),
		"player_y": player_pos_m.y,
		"player_alive": bool(_player.get("alive")),
		"ascent_sim_t": ascent_t,
		"tel": tel,
	}


func _test_r1_target_car_and_fall_death() -> void:
	print("[verify_parkour] --- R1: 8-point Target car sweep, stability, accel bounds & fall-to-stream death ---")
	_set_manual_sim(true)
	_set_god_mode(true)
	_waves.call("clear_previous_waves", [])

	_traffic.call("debug_set_convoy_s", 0.0, "loop")
	var tcar_boot: Node3D = _traffic.call("spawn_target_car", true)
	if tcar_boot == null or not is_instance_valid(tcar_boot):
		_record("R1.0 Spawn target car", false, "spawn_target_car returned null")
		_set_manual_sim(false)
		return

	var loop_rt = _flow.call("get_loop_path")
	var loop_len := float(loop_rt.get("total_length"))
	var fstats: Dictionary = _traffic.call("get_flow_stats")
	var true_main_max_acc := _r2_true_cont_max_accel if _r2_true_cont_max_accel > 0.1 else float(fstats.get("main_max_accel_mps2", 0.0))
	var stats_main_acc := float(fstats.get("main_max_accel_mps2", 0.0))

	var all_sep_ok := true
	var all_clear_ok := true
	var all_smooth_ok := true
	var all_tel_ok := true
	var sep_fails: Array = []
	var clip_fails: Array = []
	var smooth_fails: Array = []
	var tel_fails: Array = []
	var full_res: Dictionary = {}

	for k in 8:
		var s_k := loop_len * float(k) / 8.0
		var r := await _run_target_point_probe(k, s_k, loop_rt, k == 0)
		if not bool(r.get("ok", false)):
			all_sep_ok = false
			sep_fails.append(str(r))
			continue
		if k == 0:
			full_res = r
		var tel: Dictionary = r["tel"]
		var tel_keys_ok := tel.has("state") and tel.has("y_m") and tel.has("max_inst_accel_mps2") \
			and tel.has("loop_accel_periods") and tel.has("loop_accel_frac") \
			and tel.has("ascent_accel_periods") and tel.has("transition_dur_s") and tel.has("ascent_dur_s")
		var tel_acc := float(tel.get("max_inst_accel_mps2", 999.0))
		var loop_periods := int(tel.get("loop_accel_periods", 999))
		var loop_frac := float(tel.get("loop_accel_frac", 1.0))
		var ascent_periods := int(tel.get("ascent_accel_periods", 999))
		var trans_dur := float(tel.get("transition_dur_s", 999.0))
		var asc_dur := float(tel.get("ascent_dur_s", 999.0))

		if float(r["sep_t"]) <= 0.0 or float(r["sep_t"]) > 5.2 or float(r["sep_y"]) < 92.0:
			all_sep_ok = false
			sep_fails.append("k=%d(s=%.0f sep_t=%.2f sep_y=%.1f)" % [k, s_k, float(r["sep_t"]), float(r["sep_y"])])
		if not (r["target_clips"] as Array).is_empty():
			all_clear_ok = false
			clip_fails.append("k=%d:%s" % [k, str(r["target_clips"])])
		if float(r["max_step_m"]) > 1.05 or int(r["jitter"]) > 20 or float(r["max_meas_acc"]) > 30.0 or tel_acc > true_main_max_acc:
			all_smooth_ok = false
			smooth_fails.append("k=%d(step=%.2f jit=%d meas_a=%.2f tel_a=%.2f main=%.2f)" % [
				k, float(r["max_step_m"]), int(r["jitter"]), float(r["max_meas_acc"]), tel_acc, true_main_max_acc])
		if not (tel_keys_ok and bool(r["arrived"]) and String(r["phase"]) == "finish" \
				and float(r["player_y"]) >= 655.0 and bool(r["player_alive"]) \
				and loop_periods <= 10 and loop_frac <= 0.50 and ascent_periods <= 5 \
				and trans_dur <= 28.07 and asc_dur <= 90.0 and float(r["ascent_sim_t"]) <= 90.0):
			all_tel_ok = false
			tel_fails.append("k=%d(arr=%s lp=%d lf=%.3f ap=%d tr=%.2f as=%.2f sim=%.2f)" % [
				k, str(r["arrived"]), loop_periods, loop_frac, ascent_periods, trans_dur, asc_dur, float(r["ascent_sim_t"])])

	_record("R1.1 All 8 loop positions separate >=92m within <=5.2s",
		all_sep_ok,
		"fails=%s k0_sep_t=%.2fs k0_sep_y=%.1fm" % [str(sep_fails), float(full_res.get("sep_t", -1.0)), float(full_res.get("sep_y", 0.0))])

	_record("R1.2 All 8 loop positions unobstructed across transition/high/ascent",
		all_clear_ok,
		"clips=%s" % str(clip_fails))

	_record("R1.3 Smooth stable motion & accel <= true_main_max_accel across 8 positions",
		all_smooth_ok,
		"true_main=%.2f stats_main=%.2f fails=%s" % [true_main_max_acc, stats_main_acc, str(smooth_fails)])

	_record("R1.4 Telemetry accel periods, transition<=28.07s, ascent<=90s & finish across 8 positions",
		all_tel_ok,
		"fails=%s" % str(tel_fails))

	var esc_seen := int(full_res.get("max_escort_seen", 0))
	var esc_min_y := float(full_res.get("escort_min_y", 0.0))
	var esc_clips: Array = full_res.get("escort_clips", [])
	_record("R1.5 Dynamic final-wave police cars share separated trajectory (no target/main clips)",
		esc_seen == 3 and esc_min_y >= 80.0 and esc_min_y < INF and esc_clips.is_empty(),
		"escorts_seen=%d min_y=%.1fm clips=%s" % [esc_seen, esc_min_y, str(esc_clips)])

	# With god_mode = false, drop player from separated target car onto main stream car -> death
	_set_manual_sim(false)
	_set_god_mode(false)
	_waves.call("clear_previous_waves", [])
	_waves.set("_final_active", false)
	_traffic.call("clear_final_wave_cars")
	_traffic.call("_reset_target_car_for_respawn", Vector3(650.0, 64.0, 3150.0))
	_level.set("phase", "target_appears")
	_level.set("checkpoint_phase", "target_appears")
	_level.set("state", "fight")
	_level.set("_respawn_cd", 0.0)
	_player.set("alive", true)
	_player.set("hp", 1.0)
	_player.set("invuln", 0.0)
	_traffic.call("begin_target_high_loop")
	_set_manual_sim(true)
	for _i in 360:
		_step_world_dt(DT)
		if bool(_traffic.call("is_target_separated")):
			break
	var is_sep := bool(_traffic.call("is_target_separated"))
	_set_manual_sim(false)

	var main_car = _flow.call("car_at_s", 100.0, "loop")
	if main_car != null and is_instance_valid(main_car):
		_level.call("_mount_player_on_car", main_car, false)
		_player.set("invuln", 0.0)
	for _i in 10:
		await physics_frame
		await process_frame

	_record("R1.6 Falling from separated target car onto main stream kills player",
		is_sep and main_car != null and (not bool(_player.get("alive"))) and String(_level.get("state")) == "dead",
		"sep=%s alive=%s state=%s cause='%s'" % [
			str(is_sep), str(_player.get("alive")), String(_level.get("state")), String(_player.get("last_cause"))])


# ===================================================================== MATH
static func _transform_aabb(xf: Transform3D, aabb: AABB) -> AABB:
	var p0 := aabb.position
	var sz := aabb.size
	var out := AABB(xf * p0, Vector3.ZERO)
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := p0 + Vector3(sz.x * float(ix), sz.y * float(iy), sz.z * float(iz))
				out = out.expand(xf * corner)
	return out
