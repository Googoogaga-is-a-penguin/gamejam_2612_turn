extends Node
## Measure level loading times across all levels in LevelCatalog,
## plus loading UI frame responsiveness (animation ticks during load).
## Usage: godot --path main -- --load-bench [--levels=0,1,2] [--wait-startup-shaders] [--out=/path/to/json]

const Catalog = preload("res://core/level_catalog.gd")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _parse_arg(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var levels_arg := _parse_arg("--levels=", "")
	var out_path := _parse_arg("--out=", "")
	var wait_shaders := "--wait-startup-shaders" in OS.get_cmdline_user_args()

	var startup_shader_ms := 0.0
	var startup_shader_frames := 0
	if wait_shaders and TurnSession.shader_prewarmer != null:
		var ts0 := Time.get_ticks_usec()
		while not TurnSession.shader_prewarmer.is_done():
			startup_shader_frames += 1
			await get_tree().process_frame
		startup_shader_ms = (Time.get_ticks_usec() - ts0) / 1000.0
		print("[load_bench] startup shader precompile: %.1f ms across %d smooth frames (%d pipelines)" % [
			startup_shader_ms, startup_shader_frames, TurnSession.shader_prewarmer.total_count()])

	var indices: Array[int] = []
	if levels_arg.is_empty():
		for i in Catalog.level_count():
			indices.append(i)
	else:
		for tok in levels_arg.split(",", false):
			indices.append(int(tok))

	var results: Array = []
	var total_ms := 0.0
	print("[load_bench] driver=%s headless=%s levels=%s wait_startup_shaders=%s" % [
		DisplayServer.get_name(), DisplayServer.get_name() == "headless", str(indices), str(wait_shaders)])

	for idx in indices:
		var entry := Catalog.get_entry(idx)
		var lid := Catalog.level_id(idx)
		var t0 := Time.get_ticks_usec()
		var last_tick := t0
		var max_gap_ms := 0.0
		var ui_frames := 0
		TurnSession.open_level(idx)
		while TurnSession._changing:
			var now := Time.get_ticks_usec()
			max_gap_ms = maxf(max_gap_ms, float(now - last_tick) / 1000.0)
			last_tick = now
			ui_frames += 1
			await get_tree().process_frame
		var end_tick := Time.get_ticks_usec()
		max_gap_ms = maxf(max_gap_ms, float(end_tick - last_tick) / 1000.0)
		await get_tree().process_frame
		var elapsed_ms := (Time.get_ticks_usec() - t0) / 1000.0
		total_ms += elapsed_ms
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var row := {
			"index": idx,
			"id": lid,
			"title": String(entry[0]),
			"episode": String(entry[2]),
			"load_ms": snappedf(elapsed_ms, 0.1),
			"ui_frames": ui_frames,
			"max_gap_ms": snappedf(max_gap_ms, 0.1),
			"nodes": nodes,
		}
		results.append(row)
		print("[load_bench] #%02d %-22s (%-14s)  %8.1f ms  ui_frames=%d  max_gap=%.1f ms  nodes=%d" % [
			idx, lid, String(entry[2]), elapsed_ms, ui_frames, max_gap_ms, nodes])

		TurnSession.return_to_menu()
		while TurnSession._changing:
			await get_tree().process_frame
		await get_tree().process_frame

	print("[load_bench] TOTAL across %d levels: %.1f ms (avg %.1f ms)" % [
		results.size(), total_ms, total_ms / maxf(1.0, float(results.size()))])
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({
				"driver": DisplayServer.get_name(),
				"startup_shader_ms": snappedf(startup_shader_ms, 0.1),
				"startup_shader_frames": startup_shader_frames,
				"total_ms": snappedf(total_ms, 0.1),
				"levels": results,
			}, "  "))
	get_tree().quit(0)
