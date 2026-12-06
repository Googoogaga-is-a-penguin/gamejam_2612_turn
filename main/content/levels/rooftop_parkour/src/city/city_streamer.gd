extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## Streaming cyberpunk city for the rooftop_parkour level.
##
## Public API (called by the level root after instantiation):
##   setup(ctx: Dictionary) -> void
##   on_phase(phase: String) -> void
##   on_checkpoint(phase: String) -> void
##   set_wetness(wetness: float, rain := 0.0) -> void
##   get_stats() -> Dictionary
##   get_platforms() -> Array

const Materials = preload("res://rooftop_parkour/src/city/city_materials.gd")
const Builder = preload("res://rooftop_parkour/src/city/city_chunk_builder.gd")
const Lots = preload("res://rooftop_parkour/src/city/city_lots.gd")
const FarSkyline = preload("res://rooftop_parkour/src/city/far_skyline.gd")
const Backdrop = preload("res://rooftop_parkour/src/city/city_backdrop.gd")
const Billboards = preload("res://rooftop_parkour/src/billboards/billboard_library.gd")
const CityMedia = preload("res://rooftop_parkour/src/city/city_media.gd")
const Landmarks = preload("res://rooftop_parkour/src/city/city_landmarks.gd")

const U := 1.0 / 0.547
const CHUNK := Lots.CHUNK
const DETAIL_R := 215.0
const FAR_R := 640.0
const FAR_KEEP := 695.0
const DETAIL_KEEP := 265.0
const SHADOW_R := 85.0
const MEDIA_VIS_END_M := 540.0
const UPPER_FWD_R := 4200.0
const UPPER_SIDE_R := 2800.0
const UPPER_BACK_R := 900.0
const UPPER_KEEP_FWD_R := 4400.0
const UPPER_KEEP_BACK_R := 1200.0
const MICRO_DETAIL_VIS_END_M := 480.0
const GROUND_DETAIL_VIS_END_M := 340.0
const MID_MEDIA_VIS_END_M := 760.0
const SMALL_MEDIA_VIS_END_M := 380.0
const MICRO_ATTACH_R := MICRO_DETAIL_VIS_END_M + 160.0
const GROUND_ATTACH_R := GROUND_DETAIL_VIS_END_M + 140.0
const MID_MEDIA_ATTACH_R := MID_MEDIA_VIS_END_M + 180.0
const SMALL_MEDIA_ATTACH_R := SMALL_MEDIA_VIS_END_M + 150.0
const OCC_ENABLE_R := 1600.0
const OCC_DISABLE_R := 1750.0
const MAX_UPPER_INFLIGHT := 4
const MAX_LOWER_INFLIGHT := 1
const MAX_INFLIGHT_TASKS := 5
const QUEUE_INTERVAL := 0.28
const MAX_CHUNKS_PER_FRAME := 2
const FRAME_BUDGET_US := 1600

var _started := false
var _ctx := {}
var _mats := {}
var _mat: ShaderMaterial
var _mat_far: ShaderMaterial
var _mat_upper: ShaderMaterial
var _mat_far_upper: ShaderMaterial
var _world: Node3D
var _far: MeshInstance3D
var _bd_upper: Node3D
var _bd_lower: Node3D
var _backdrop_coverage: Image
var _backdrop_mask: ImageTexture
var _backdrop_dirty := false
var _bd_upper_bands: Array = []
var _bd_lower_bands: Array = []
var _player: Node3D
var _cam: Node3D
var _focus := Vector3.ZERO
var _chunks := {}
var _todo_detail: Array = []
var _todo_far: Array = []
var _queue_t := 0.0
var _stats_t := 0.0
var _last_focus := Vector3(1e20, 0, 0)
var _gen_count := 0
var _gen_total_us := 0
var _gen_max_ms := 0.0
var _gen_last_ms := 0.0
var _loaded_tris := 0
var _loaded_lots := 0
var _loaded_bridges := 0
var _platforms: Array = []
var _billboard_count := 0
var _media_panels := 0
var _verbose := false
var _empty_marks := {}
var _last_tick_ms := 0
var _frame_hooked := false
var _prev_focus_raw := Vector3.INF
var _focus_vel := Vector3.ZERO
var _lookahead_focus := Vector3.ZERO
var _inflight_tasks: Array = []
var _inflight_keys := {}
var _staging_commits: Array = []
var _staging_keys := {}
var _chunks_with_pending := {}
var _upper_chunk_keys := {}
var _last_vis_focus := Vector3(1e20, 0, 0)
var _last_vis_fwd := Vector2.ZERO
var _upper_vis_dirty := true
var _capture_mode := false
var _lots_prewarmed := false
var _focus_speed_mps := 0.0
var _pump_cooldown := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_capture_mode = "--rooftop-capture" in OS.get_cmdline_user_args()
	if _capture_mode and get_tree() != null and get_tree().current_scene != null:
		get_tree().current_scene.set_meta(&"skip_shader_warmup", true)
	_verbose = "--city-stats" in OS.get_cmdline_user_args()
	if not _started and not has_meta(&"async_managed"):
		_start.call_deferred()


func _prewarm_lots_caches() -> void:
	if _lots_prewarmed:
		return
	_lots_prewarmed = true
	Lots.get_landmark_boxes_m()
	for cz in range(0, Lots.CZ_COUNT):
		for cx in range(0, Lots.CX_COUNT):
			if Lots.is_active(cx, cz):
				Lots.chunk_boxes_m(cx, cz, 1)
				Lots.chunk_boxes_m(cx, cz, 0)


func _drain_inflight(commit_result := false) -> void:
	if _inflight_tasks.is_empty():
		return
	for i in range(_inflight_tasks.size() - 1, -1, -1):
		var t: Dictionary = _inflight_tasks[i]
		var tid := int(t["id"])
		if not WorkerThreadPool.is_task_completed(tid):
			continue
		WorkerThreadPool.wait_for_task_completion(tid)
		_inflight_tasks.remove_at(i)
		var done_job_d: Dictionary = t["job"]
		if not done_job_d.is_empty():
			_inflight_keys.erase(Vector2i(int(done_job_d["cx"]), int(done_job_d["cz"])))
		if commit_result:
			var job: Dictionary = done_job_d
			var out_arr: Array = t["out"]
			if not job.is_empty():
				var res_d: Dictionary = out_arr[0] if (out_arr.size() > 0 and out_arr[0] is Dictionary) else {}
				var elapsed_us := Time.get_ticks_usec() - int(t["start_us"])
				_commit_chunk_result(job, res_d, elapsed_us)


func _is_inflight(key: Vector2i) -> bool:
	return _inflight_keys.has(key) or _staging_keys.has(key)


func _flush_staging_commits() -> void:
	while not _staging_commits.is_empty():
		var rec: Dictionary = _staging_commits.pop_front()
		var key: Vector2i = rec["key"]
		_staging_keys.erase(key)
		_finalize_staged_commit(rec, true)


func _flush_pending_details_in_range() -> void:
	var done_keys: Array[Vector2i] = []
	for key in _chunks_with_pending.keys():
		var st = _chunks.get(key, null)
		if st == null or not is_instance_valid(st.get("node")):
			done_keys.append(key)
			continue
		var plist: Array = st.get("pending_details", [])
		if plist.is_empty():
			done_keys.append(key)
			continue
		var d_now := _rect_dist(key.x, key.y, _focus)
		var mi: MeshInstance3D = st["node"]
		for pi in range(plist.size() - 1, -1, -1):
			var item: Dictionary = plist[pi]
			if d_now <= float(item["attach_r"]):
				plist.remove_at(pi)
				_attach_detail_item(mi, st, item, d_now)
		if plist.is_empty():
			done_keys.append(key)
	for dk in done_keys:
		_chunks_with_pending.erase(dk)


func _exit_tree() -> void:
	if _frame_hooked and get_tree() != null:
		var cb := Callable(self, "_on_frame")
		if get_tree().process_frame.is_connected(cb):
			get_tree().process_frame.disconnect(cb)
		_frame_hooked = false
	_drain_inflight(false)
	_inflight_tasks.clear()
	_inflight_keys.clear()
	_staging_commits.clear()
	_staging_keys.clear()
	_chunks_with_pending.clear()


func setup(ctx: Dictionary) -> void:
	_ctx = ctx
	_player = ctx.get("player", null)
	_cam = ctx.get("cam", null)
	if not _started:
		_start()
	else:
		_refresh_queue()


func setup_async(ctx: Dictionary, loading: Node = null) -> void:
	_ctx = ctx
	_player = ctx.get("player", null)
	_cam = ctx.get("cam", null)
	if _started:
		_refresh_queue()
		return
	_started = true
	var tree := get_tree()
	var t_setup := Time.get_ticks_usec()
	if is_instance_valid(loading):
		loading.call("set_stage", "正在后台生成城市材质与地平线", 0.78)
	_prewarm_lots_caches()
	var bg_out := [{}, null, null, null, null, null, null, {}, null, null, {}]
	var no_lm := "--city-no-landmarks" in OS.get_cmdline_user_args()
	var no_sky := "--city-no-farskyline" in OS.get_cmdline_user_args()
	var no_bd := "--city-no-backdrop" in OS.get_cmdline_user_args()
	var stream_mask := _make_backdrop_mask() if not no_bd else null
	var task_ids: Array[int] = []
	task_ids.append(WorkerThreadPool.add_task(func() -> void:
		bg_out[0] = Materials.build()
		bg_out[1] = Materials.shared_material(false)
		bg_out[2] = Materials.far_chunk_material()
		bg_out[3] = Materials.upper_material(false)
		bg_out[4] = Materials.upper_material(true)
	))
	task_ids.append(WorkerThreadPool.add_task(func() -> void:
		bg_out[5] = Builder.archetype_status()
	))
	if not no_lm or not no_sky:
		task_ids.append(WorkerThreadPool.add_task(func() -> void:
			if not no_lm:
				bg_out[6] = Landmarks.build(Backdrop.make_material(true))
			if not no_sky:
				bg_out[7] = FarSkyline.build()
		))
	var use_sw_upper_bd := TurnNativeBridge.is_llvmpipe()
	if not no_bd:
		task_ids.append(WorkerThreadPool.add_task(func() -> void:
			bg_out[8] = Backdrop.build(Backdrop.make_material(true) if use_sw_upper_bd else null, Backdrop.make_material(false), false, stream_mask, use_sw_upper_bd)
		))
	# Build the shared media atlas on the main thread concurrently with background startup workers.
	CityMedia.material()
	while true:
		var all_done := true
		for tid in task_ids:
			if not WorkerThreadPool.is_task_completed(tid):
				all_done = false
				break
		if all_done:
			break
		if tree != null:
			await tree.process_frame
	for tid in task_ids:
		WorkerThreadPool.wait_for_task_completion(tid)
	_mats = bg_out[0]
	_mat = bg_out[1]
	_mat_far = bg_out[2]
	_mat_upper = bg_out[3]
	_mat_far_upper = bg_out[4]
	_world = Node3D.new()
	_world.name = "CityChunks"
	add_child(_world)
	var abyss := MeshInstance3D.new()
	abyss.name = "CityHorizonAbyss"
	var apm := PlaneMesh.new()
	apm.size = Vector2(64000.0 * U, 64000.0 * U)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.010, 0.014, 0.028)
	if TurnNativeBridge.is_llvmpipe():
		amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.albedo_color = Color(0.008, 0.012, 0.026)
	amat.roughness = 0.18
	amat.metallic = 0.32
	abyss.mesh = apm
	abyss.material_override = amat
	abyss.position = Vector3(0.0, -2.2 * U, 3000.0 * U)
	abyss.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(abyss)
	if bg_out[6] != null:
		add_child(bg_out[6])
	if bg_out[7] != null:
		_far = bg_out[7]
		add_child(_far)
	if no_bd:
		var empty_upper := Node3D.new()
		empty_upper.name = "UpperBackdrop"
		empty_upper.visible = false
		_bd_upper = empty_upper
		_bd_upper_bands = []
		var empty_lower := Node3D.new()
		empty_lower.name = "LowerBackdrop"
		_bd_lower = empty_lower
		_bd_lower_bands = []
	else:
		var bd: Dictionary = bg_out[8]
		if use_sw_upper_bd and is_instance_valid(bd.get("upper_root")):
			_bd_upper = bd["upper_root"]
			_bd_upper_bands = bd["upper_bands"]
		else:
			if is_instance_valid(bd.get("upper_root")):
				(bd["upper_root"] as Node).free()
			var empty_upper2 := Node3D.new()
			empty_upper2.name = "UpperBackdrop"
			empty_upper2.visible = false
			_bd_upper = empty_upper2
			_bd_upper_bands = []
		_bd_lower = bd["lower_root"]
		_bd_lower_bands = bd["lower_bands"]
	add_child(_bd_upper)
	add_child(_bd_lower)
	set_process(false)
	_last_tick_ms = Time.get_ticks_msec()
	_focus = _resolve_focus()
	Backdrop.update_visibility(_bd_upper_bands, _bd_lower_bands, _focus.z, _cam_fwd_xz().y)
	_refresh_queue()
	_stats_t = -2.0
	if tree != null:
		await tree.process_frame
	await _initial_two_async()
	_last_tick_ms = Time.get_ticks_msec()
	if not _frame_hooked and tree != null:
		tree.process_frame.connect(Callable(self, "_on_frame"))
		_frame_hooked = true
	print("[city] async setup total %.0f ms" % [float(Time.get_ticks_usec() - t_setup) / 1000.0])
	_print_stats("startup")


func _initial_two_async() -> Dictionary:
	var tree := get_tree()
	var t0 := Time.get_ticks_msec()
	var near_best := Vector2i(-999, -999)
	var near_d := 1e20
	var far_best := Vector2i(-999, -999)
	var far_d := 1e20
	for cz in range(0, Lots.CZ_COUNT):
		for cx in range(0, Lots.CX_COUNT):
			if not Lots.is_active(cx, cz):
				continue
			var d := _rect_dist(cx, cz, _focus)
			if d <= DETAIL_R and d < near_d:
				near_d = d
				near_best = Vector2i(cx, cz)
			elif d > DETAIL_R and d <= FAR_R and d < far_d:
				far_d = d
				far_best = Vector2i(cx, cz)
	var built := 0
	if near_best.x >= 0 and not _chunks.has(near_best):
		await _generate_async({"cx": near_best.x, "cz": near_best.y, "detail": 1, "dist": near_d})
		built += 1
		if tree != null:
			await tree.process_frame
	if far_best.x >= 0 and not _chunks.has(far_best):
		var f_det := 1 if _is_upper_chunk(far_best.x, far_best.y) else 0
		await _generate_async({"cx": far_best.x, "cz": far_best.y, "detail": f_det, "dist": far_d})
		built += 1
		if tree != null:
			await tree.process_frame
	return {"built": built, "ms": Time.get_ticks_msec() - t0, "chunks": _chunks.size()}


func _generate_async(e: Dictionary) -> void:
	var tree := get_tree()
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := 1 if _is_upper_chunk(cx, cz) else int(e["detail"])
	e["detail"] = detail
	var key := Vector2i(cx, cz)
	var t0 := Time.get_ticks_usec()
	var mat_use := _chunk_material_for(cx, cz, detail)
	var mats_ref := _mats
	var focus_ref := _focus
	var out_res := [{}]
	var task_id := WorkerThreadPool.add_task(func() -> void:
		out_res[0] = Builder.build(cx, cz, detail, mats_ref, mat_use, focus_ref)
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		if tree != null:
			await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	# The frame queue can finish this same chunk while the startup worker yields.
	var max_r := _upper_keep_radius(_upper_chunk_dot(cx, cz, _cam_fwd_xz())) if _is_upper_chunk(cx, cz) else FAR_R
	if _chunks.has(key) or _rect_dist(cx, cz, _focus) > max_r:
		return
	_commit_chunk(e, out_res[0], Time.get_ticks_usec() - t0, false)


func _start() -> void:
	if _started:
		return
	_started = true
	var t_setup := Time.get_ticks_usec()
	_prewarm_lots_caches()
	_mats = Materials.build()
	var t_tex := Time.get_ticks_usec()
	_mat = Materials.shared_material(false)
	_mat_far = Materials.far_chunk_material()
	_mat_upper = Materials.upper_material(false)
	_mat_far_upper = Materials.upper_material(true)
	var _arch_info := Builder.archetype_status()
	var t_arch := Time.get_ticks_usec()
	_world = Node3D.new()
	_world.name = "CityChunks"
	add_child(_world)
	CityMedia.material()
	var abyss := MeshInstance3D.new()
	abyss.name = "CityHorizonAbyss"
	var apm := PlaneMesh.new()
	apm.size = Vector2(64000.0 * U, 64000.0 * U)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.010, 0.014, 0.028)
	amat.roughness = 0.18
	amat.metallic = 0.32
	abyss.mesh = apm
	abyss.material_override = amat
	abyss.position = Vector3(0.0, -2.2 * U, 3000.0 * U)
	abyss.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(abyss)
	var t_lm := Time.get_ticks_usec()
	if "--city-no-landmarks" not in OS.get_cmdline_user_args():
		var landmarks := Landmarks.build(Backdrop.make_material(true))
		add_child(landmarks)
		print("[city] riverfront landmarks: %.0f ms" % [float(Time.get_ticks_usec() - t_lm) / 1000.0])
	var tsky := Time.get_ticks_usec()
	if "--city-no-farskyline" not in OS.get_cmdline_user_args():
		_far = FarSkyline.build()
		add_child(_far)
	var t_sky_done := Time.get_ticks_usec()
	var tbd := Time.get_ticks_usec()
	var empty_upper := Node3D.new()
	empty_upper.name = "UpperBackdrop"
	empty_upper.visible = false
	_bd_upper = empty_upper
	_bd_upper_bands = []
	if "--city-no-backdrop" in OS.get_cmdline_user_args():
		var empty_lower := Node3D.new()
		empty_lower.name = "LowerBackdrop"
		_bd_lower = empty_lower
		_bd_lower_bands = []
	else:
		var use_sw_bd_sync := TurnNativeBridge.is_llvmpipe()
		var bd := Backdrop.build(Backdrop.make_material(true) if use_sw_bd_sync else null, Backdrop.make_material(false), false, _make_backdrop_mask(), use_sw_bd_sync)
		if use_sw_bd_sync and is_instance_valid(bd.get("upper_root")):
			_bd_upper.free()
			_bd_upper = bd["upper_root"]
			_bd_upper_bands = bd["upper_bands"]
		elif is_instance_valid(bd.get("upper_root")):
			(bd["upper_root"] as Node).free()
		_bd_lower = bd["lower_root"]
		_bd_lower_bands = bd["lower_bands"]
	add_child(_bd_upper)
	add_child(_bd_lower)
	var bd_ms := float(Time.get_ticks_usec() - tbd) / 1000.0
	var t_bd_done := Time.get_ticks_usec()
	var sky_ms := float(Time.get_ticks_usec() - tsky) / 1000.0
	print("[city] district backdrops: %.1f ms" % bd_ms)
	set_process(false)
	if not _frame_hooked and get_tree() != null:
		get_tree().process_frame.connect(Callable(self, "_on_frame"))
		_frame_hooked = true
	_last_tick_ms = Time.get_ticks_msec()
	_focus = _resolve_focus()
	_refresh_queue()
	print("[city] streamer ready: textures %.0f ms, skyline %.1f ms / %d tris, grid %dx%d chunks" % [
		Materials.build_ms(), sky_ms, int(_far.get_meta("tris", 0)) if _far != null else 0,
		Lots.CX_COUNT, Lots.CZ_COUNT])
	print("[city] archetypes: %s" % str(Builder.archetype_status()))
	_stats_t = -2.0
	var t_force := Time.get_ticks_usec()
	var forced := _initial_two()
	var t_force_done := Time.get_ticks_usec()
	print("[city] setup breakdown: textures %.0f ms, archetype %.0f ms, skyline %.0f ms, backdrop %.0f ms, first chunks %.0f ms (%d built), total %.0f ms" % [
		float(t_tex - t_setup) / 1000.0,
		float(t_arch - t_tex) / 1000.0,
		float(t_sky_done - tsky) / 1000.0,
		float(t_bd_done - tbd) / 1000.0,
		float(t_force_done - t_force) / 1000.0,
		int(forced.get("built", 0)),
		float(Time.get_ticks_usec() - t_setup) / 1000.0])
	_print_stats("startup")


func _on_frame() -> void:
	if not _started:
		return
	# SceneTree.process_frame can emit even while this node is paused.
	if not can_process():
		_last_tick_ms = Time.get_ticks_msec()
		return
	var frame_t0 := Time.get_ticks_usec()
	var now := Time.get_ticks_msec()
	var dt := clampf(float(now - _last_tick_ms) / 1000.0, 0.001, 0.25)
	_last_tick_ms = now
	_queue_t += dt
	_stats_t += dt
	var f := _resolve_focus()
	if _prev_focus_raw != Vector3.INF and dt > 0.001:
		var inst_v := (f - _prev_focus_raw) / dt
		var inst_spd := inst_v.length()
		if inst_spd < 450.0:
			_focus_vel = _focus_vel.lerp(inst_v, clampf(dt * 5.0, 0.08, 0.45))
			_focus_speed_mps = lerpf(_focus_speed_mps, inst_spd, 0.35)
		else:
			_focus_vel = Vector3.ZERO
			_focus_speed_mps = 0.0
	_prev_focus_raw = f
	var vel_xz := Vector3(_focus_vel.x, 0.0, _focus_vel.z)
	_lookahead_focus = f + vel_xz.limit_length(220.0)
	if f.distance_to(_last_focus) > 34.0:
		_queue_t = QUEUE_INTERVAL
	if _queue_t >= QUEUE_INTERVAL:
		_queue_t = 0.0
		Backdrop.update_visibility(_bd_upper_bands, _bd_lower_bands, _focus.z, _cam_fwd_xz().y)
		_refresh_queue()
	else:
		_update_upper_visibility()
	_pump_queue(frame_t0)
	if _stats_t >= 10.0:
		_stats_t = 0.0
		_print_stats("run")


func _resolve_focus() -> Vector3:
	var vp := get_viewport()
	if vp != null:
		var ac := vp.get_camera_3d()
		if ac != null:
			var ap := ac.global_position
			if ap.length_squared() > 1.0:
				return ap / U
	if is_instance_valid(_cam):
		var cc := _camera_of(_cam)
		if cc != null and cc.global_position.length_squared() > 1.0:
			return cc.global_position / U
	if is_instance_valid(_player):
		var p := (_player as Node3D).global_position
		if p.length_squared() > 1.0:
			return p / U
	if is_instance_valid(_cam):
		var c := _camera_of(_cam)
		if c != null:
			return c.global_position / U
		return (_cam as Node3D).global_position / U
	if vp != null:
		var vc := vp.get_camera_3d()
		if vc != null:
			return vc.global_position / U
	return _focus


func _camera_of(node: Node) -> Camera3D:
	if node is Camera3D:
		return node as Camera3D
	var c = node.get("camera")
	if c is Camera3D:
		return c as Camera3D
	for child in node.get_children():
		if child is Camera3D:
			return child as Camera3D
	return null


func _effective_dist(cx: int, cz: int) -> float:
	var d0 := _rect_dist(cx, cz, _focus)
	if _lookahead_focus != Vector3.ZERO and _lookahead_focus.distance_squared_to(_focus) > 25.0:
		var dl := _rect_dist(cx, cz, _lookahead_focus)
		return minf(d0, dl * 1.05)
	return d0


func _is_upper_chunk(cx: int, cz: int) -> bool:
	return Lots.chunk_origin(cx, cz).z >= Lots.RIVER_Z1 - 0.1


func _cam_fwd_xz() -> Vector2:
	var vp := get_viewport()
	var ac := vp.get_camera_3d() if vp != null else null
	if ac == null and is_instance_valid(_cam):
		ac = _camera_of(_cam)
	if ac != null:
		var f := -ac.global_transform.basis.z
		var v := Vector2(f.x, f.z)
		if v.length_squared() > 1e-4:
			return v.normalized()
	return Vector2(0.0, 1.0)


func _upper_chunk_dot(cx: int, cz: int, fwd: Vector2) -> float:
	var org := Lots.chunk_origin(cx, cz)
	var ctr := Vector2(org.x + CHUNK * 0.5, org.z + CHUNK * 0.5)
	var delta := ctr - Vector2(_focus.x, _focus.z)
	if delta.length_squared() <= 1.0:
		return 1.0
	return delta.normalized().dot(fwd)


func _upper_want_radius(dot: float) -> float:
	if TurnNativeBridge.is_llvmpipe():
		return 640.0 if dot >= -0.15 else 300.0
	if dot >= 0.10:
		return UPPER_FWD_R
	if dot >= -0.25:
		return UPPER_SIDE_R
	return UPPER_BACK_R


func _upper_keep_radius(dot: float) -> float:
	if TurnNativeBridge.is_llvmpipe():
		return 720.0 if dot >= -0.25 else 380.0
	if dot >= -0.35:
		return UPPER_KEEP_FWD_R
	return UPPER_KEEP_BACK_R


func _update_upper_visibility(force := false) -> void:
	if _upper_chunk_keys.is_empty():
		return
	var fwd := _cam_fwd_xz()
	if not force and not _upper_vis_dirty \
			and _focus.distance_squared_to(_last_vis_focus) < 36.0 \
			and fwd.dot(_last_vis_fwd) > 0.9992:
		return
	_last_vis_focus = _focus
	_last_vis_fwd = fwd
	_upper_vis_dirty = false
	var fx := _focus.x
	var fz := _focus.z
	for key in _upper_chunk_keys:
		var st = _chunks.get(key, null)
		if st == null:
			continue
		var node = st.get("node")
		if not is_instance_valid(node) or not (node is MeshInstance3D):
			continue
		var mi := node as MeshInstance3D
		var d_now := _rect_dist(key.x, key.y, _focus)
		var ctr: Vector2 = st["center_xz"]
		var dx := ctr.x - fx
		var dz := ctr.y - fz
		var l2 := dx * dx + dz * dz
		var dot := 1.0 if l2 <= 1.0 else (dx * fwd.x + dz * fwd.y) / sqrt(l2)
		var want_vis := not ((d_now > 320.0 and dot < -0.25) or (d_now > 450.0 and dot < 0.05))
		if mi.visible != want_vis:
			mi.visible = want_vis


func _update_chunk_lod_tiers() -> void:
	_update_upper_visibility(true)
	var live_cap := not _capture_mode and (get_tree() == null or not get_tree().paused)
	var occ_toggles := 0
	for key in _chunks:
		var st: Dictionary = _chunks[key]
		var node = st.get("node")
		if not is_instance_valid(node) or not (node is MeshInstance3D):
			continue
		var mi := node as MeshInstance3D
		var d_now := _rect_dist(key.x, key.y, _focus)
		var det := int(st.get("detail", 0))
		# Restrict directional shadow-map rendering strictly to immediate near chunks (<= SHADOW_R).
		var want_sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (det == 1 and d_now <= SHADOW_R) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.cast_shadow != want_sh:
			mi.cast_shadow = want_sh
		for cmi in st.get("core_q_nodes", []):
			if is_instance_valid(cmi) and (cmi as MeshInstance3D).cast_shadow != want_sh:
				(cmi as MeshInstance3D).cast_shadow = want_sh
		var coi = st.get("occluder_node", null)
		if is_instance_valid(coi) and TurnNativeBridge.is_llvmpipe():
			(coi as OccluderInstance3D).visible = false
		elif is_instance_valid(coi) and (not live_cap or occ_toggles < 2):
			var oc_inst := coi as OccluderInstance3D
			if oc_inst.visible and d_now > OCC_DISABLE_R:
				oc_inst.visible = false
				occ_toggles += 1
			elif not oc_inst.visible and d_now <= OCC_ENABLE_R:
				oc_inst.visible = true
				occ_toggles += 1
		# Only switch Lower City detail==0 chunks between near/far shader; Upper City stays unified on _mat_upper.
		var is_up: bool = bool(st.get("is_upper", false))
		if not is_up and det == 0 and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var want_mat: Material = _mat_far if d_now > 350.0 else _mat
			if mi.mesh.surface_get_material(0) != want_mat:
				mi.mesh.surface_set_material(0, want_mat)


func _refresh_queue(preserve_focus := false) -> void:
	if not preserve_focus:
		_focus = _resolve_focus()
	if preserve_focus or _lookahead_focus == Vector3.ZERO:
		_lookahead_focus = _focus
	_last_focus = _focus
	_update_chunk_lod_tiers()
	_todo_detail.clear()
	_todo_far.clear()
	var scan_r := FAR_R if TurnNativeBridge.is_llvmpipe() else maxf(FAR_R, UPPER_FWD_R)
	var min_fx := minf(_focus.x, _lookahead_focus.x)
	var max_fx := maxf(_focus.x, _lookahead_focus.x)
	var min_fz := minf(_focus.z, _lookahead_focus.z)
	var max_fz := maxf(_focus.z, _lookahead_focus.z)
	var cx0 := int(floor((min_fx - scan_r - Lots.CITY_X0) / CHUNK)) - 1
	var cx1 := int(floor((max_fx + scan_r - Lots.CITY_X0) / CHUNK)) + 1
	var cz0 := int(floor((min_fz - scan_r - Lots.CITY_Z0) / CHUNK)) - 1
	var cz1 := int(floor((max_fz + scan_r - Lots.CITY_Z0) / CHUNK)) + 1
	cx0 = maxi(0, cx0); cx1 = mini(Lots.CX_COUNT - 1, cx1)
	cz0 = maxi(0, cz0); cz1 = mini(Lots.CZ_COUNT - 1, cz1)
	var wanted := {}
	var skip_detail := _skip_detail_streaming()
	var fwd := _cam_fwd_xz()
	var lower_cz0 := maxi(cz0, int(floor((min_fz - FAR_R - Lots.CITY_Z0) / CHUNK)) - 1)
	var lower_cz1 := mini(cz1, int(floor((max_fz + FAR_R - Lots.CITY_Z0) / CHUNK)) + 1)
	var lower_cx0 := maxi(cx0, int(floor((min_fx - FAR_R - Lots.CITY_X0) / CHUNK)) - 1)
	var lower_cx1 := mini(cx1, int(floor((max_fx + FAR_R - Lots.CITY_X0) / CHUNK)) + 1)
	for cz in range(cz0, cz1 + 1):
		var row_is_upper := Lots.chunk_origin(0, cz).z >= Lots.RIVER_Z1 - 0.1
		if not row_is_upper and (cz < lower_cz0 or cz > lower_cz1):
			continue
		var row_cx0 := cx0 if row_is_upper else lower_cx0
		var row_cx1 := cx1 if row_is_upper else lower_cx1
		for cx in range(row_cx0, row_cx1 + 1):
			if not Lots.is_active(cx, cz):
				continue
			var key := Vector2i(cx, cz)
			if _is_inflight(key):
				continue
			var d := _effective_dist(cx, cz)
			var st = _chunks.get(key, null)
			if row_is_upper:
				var dot := _upper_chunk_dot(cx, cz, fwd)
				var want_r := _upper_want_radius(dot)
				if d <= want_r and st == null:
					var score := d if d <= DETAIL_R else (240.0 + d * 0.15 + (1.0 - dot) * 140.0)
					wanted[key] = {"cx": cx, "cz": cz, "detail": 1, "dist": d, "score": score}
				continue
			if skip_detail:
				if d <= FAR_R:
					if st == null:
						wanted[key] = {"cx": cx, "cz": cz, "detail": 0, "dist": d}
				continue
			if d <= DETAIL_R:
				if st == null:
					wanted[key] = {"cx": cx, "cz": cz, "detail": 1, "dist": d}
				elif int(st.get("detail", 0)) == 0:
					wanted[key] = {"cx": cx, "cz": cz, "detail": 1, "dist": d, "replace": true}
			elif d <= FAR_R:
				if st == null:
					wanted[key] = {"cx": cx, "cz": cz, "detail": 0, "dist": d, "score": 600.0 + d}
	var live_evict_cap := 4 if (not _capture_mode and not preserve_focus) else 9999
	var evicted := 0
	for key in _chunks.keys():
		var st: Dictionary = _chunks[key]
		var d := _effective_dist(key.x, key.y)
		if _is_upper_chunk(key.x, key.y):
			var dot := _upper_chunk_dot(key.x, key.y, fwd)
			if d > _upper_keep_radius(dot):
				if evicted < live_evict_cap:
					_remove_chunk(key)
					evicted += 1
			continue
		if d > FAR_KEEP:
			if evicted < live_evict_cap:
				_remove_chunk(key)
				evicted += 1
		elif int(st.get("detail", 0)) == 1 and d > DETAIL_KEEP:
			wanted[key] = {"cx": key.x, "cz": key.y, "detail": 0, "dist": d, "replace": true}
	for key in wanted:
		var e: Dictionary = wanted[key]
		if int(e["detail"]) == 1:
			_todo_detail.append(e)
		else:
			_todo_far.append(e)
	_todo_detail.sort_custom(func(a, b): return float(a.get("score", a["dist"])) < float(b.get("score", b["dist"])))
	_todo_far.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))


func _make_backdrop_mask() -> ImageTexture:
	_backdrop_coverage = Image.create_empty(Lots.CX_COUNT, Lots.CZ_COUNT, false, Image.FORMAT_R8)
	_backdrop_mask = ImageTexture.create_from_image(_backdrop_coverage)
	return _backdrop_mask


func _set_backdrop_coverage(key: Vector2i, visible_chunk: bool) -> void:
	if _backdrop_coverage == null:
		return
	_backdrop_coverage.set_pixelv(key, Color.RED if visible_chunk else Color.BLACK)
	if not _backdrop_dirty:
		_backdrop_dirty = true
		_flush_backdrop_coverage.call_deferred()


func _flush_backdrop_coverage() -> void:
	_backdrop_mask.update(_backdrop_coverage)
	_backdrop_dirty = false


func _rect_dist(cx: int, cz: int, p: Vector3) -> float:
	var x0 := Lots.CITY_X0 + float(cx) * CHUNK
	var z0 := Lots.CITY_Z0 + float(cz) * CHUNK
	var dx := maxf(maxf(x0 - p.x, p.x - (x0 + CHUNK)), 0.0)
	var dz := maxf(maxf(z0 - p.z, p.z - (z0 + CHUNK)), 0.0)
	return sqrt(dx * dx + dz * dz)


func _skip_detail_streaming() -> bool:
	return _focus.y > 545.0


func _pump_queue(frame_t0_us := 0) -> void:
	var fwd := _cam_fwd_xz()
	var is_paused := get_tree() != null and get_tree().paused
	var live_staged := not _capture_mode and not is_paused
	var pump_t0 := frame_t0_us if frame_t0_us > 0 else Time.get_ticks_usec()
	# 1. Harvest completed WorkerThreadPool tasks. In live gameplay, enqueue them into
	#    _staging_commits so ArrayMesh creation is amortized within FRAME_BUDGET_US.
	var immediate_commits := 0
	var i := 0
	while i < _inflight_tasks.size():
		var t: Dictionary = _inflight_tasks[i]
		var tid := int(t["id"])
		if not WorkerThreadPool.is_task_completed(tid):
			i += 1
			continue
		WorkerThreadPool.wait_for_task_completion(tid)
		_inflight_tasks.remove_at(i)
		var done_job: Dictionary = t["job"]
		if not done_job.is_empty():
			_inflight_keys.erase(Vector2i(int(done_job["cx"]), int(done_job["cz"])))
		var done_out: Array = t["out"]
		var done_res: Dictionary = done_out[0] if (done_out.size() > 0 and done_out[0] is Dictionary) else {}
		var elapsed_us := Time.get_ticks_usec() - int(t["start_us"])
		if not done_job.is_empty():
			var dcx := int(done_job["cx"])
			var dcz := int(done_job["cz"])
			var d_chk := _effective_dist(dcx, dcz)
			var keep_radius := _upper_keep_radius(_upper_chunk_dot(dcx, dcz, fwd)) if _is_upper_chunk(dcx, dcz) \
				else (FAR_KEEP if bool(done_job.get("replace", false)) else FAR_R + 40.0)
			if d_chk <= keep_radius:
				if live_staged:
					_enqueue_staged_commit(done_job, done_res, elapsed_us)
				else:
					_commit_chunk(done_job, done_res, elapsed_us, true)
					immediate_commits += 1
					if immediate_commits >= MAX_CHUNKS_PER_FRAME or (Time.get_ticks_usec() - pump_t0) >= FRAME_BUDGET_US:
						break
	# 2. If _refresh_queue() already consumed this frame's budget during live gameplay, defer
	#    GPU mesh staging/detail uploads to the next frame so work never stacks.
	var did_gpu_work := immediate_commits > 0
	if live_staged and (Time.get_ticks_usec() - pump_t0) >= FRAME_BUDGET_US:
		return
	if live_staged and not _staging_commits.is_empty():
		did_gpu_work = _step_staging_commit(pump_t0) or did_gpu_work
	if not did_gpu_work and not _chunks_with_pending.is_empty():
		did_gpu_work = _pump_pending_details(pump_t0)
	if did_gpu_work:
		_pump_cooldown = 1 if _focus_speed_mps > 45.0 else 0
		return
	if _pump_cooldown > 0:
		_pump_cooldown -= 1
		return
	# 3. Dispatch queued chunks: strictly 1 concurrent worker during live gameplay so we never
	#    starve the main/render/physics/audio threads on 4-core CPUs; keep full fan-out for capture/paused load.
	if _staging_commits.size() >= (2 if live_staged else 3):
		return
	var max_tasks := 1 if live_staged else MAX_INFLIGHT_TASKS
	if _inflight_tasks.size() >= max_tasks:
		return
	var up_inflight := 0
	var low_inflight := 0
	for t in _inflight_tasks:
		var job: Dictionary = t["job"]
		if _is_upper_chunk(int(job.get("cx", 0)), int(job.get("cz", 0))):
			up_inflight += 1
		else:
			low_inflight += 1
	while _inflight_tasks.size() < max_tasks:
		var allow_up := up_inflight < (1 if live_staged else MAX_UPPER_INFLIGHT)
		var allow_low := low_inflight < MAX_LOWER_INFLIGHT
		if not allow_up and not allow_low:
			break
		var e := _pop_next(allow_up, allow_low)
		if e.is_empty():
			break
		var cx := int(e["cx"])
		var cz := int(e["cz"])
		var is_up := _is_upper_chunk(cx, cz)
		var detail := 1 if is_up else int(e["detail"])
		e["detail"] = detail
		var dist_now := _rect_dist(cx, cz, _focus)
		if TurnNativeBridge.is_llvmpipe():
			var sw_lim := 640.0 if is_up else 340.0
			if dist_now > sw_lim:
				continue
			_pump_cooldown = 8
		var mat_use := _chunk_material_for(cx, cz, detail)
		var mats_ref := _mats
		var focus_ref := _lookahead_focus if (_lookahead_focus != Vector3.ZERO and _rect_dist(cx, cz, _lookahead_focus) < dist_now) else _focus
		var out_box := [{}]
		var start_us := Time.get_ticks_usec()
		var tid := WorkerThreadPool.add_task(func() -> void:
			out_box[0] = Builder.build(cx, cz, detail, mats_ref, mat_use, focus_ref)
		)
		_inflight_keys[Vector2i(cx, cz)] = true
		_inflight_tasks.append({"id": tid, "job": e, "out": out_box, "start_us": start_us})
		if is_up:
			up_inflight += 1
		else:
			low_inflight += 1


func _enqueue_staged_commit(e: Dictionary, res: Dictionary, elapsed_us: int) -> void:
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := int(e["detail"])
	var key := Vector2i(cx, cz)
	var chunk_mat := _chunk_material_for(cx, cz, detail)
	var core_meshes: Array[Mesh] = []
	var main_mesh: Mesh = res.get("mesh", null)
	var raw_quads: Array = []
	if main_mesh != null:
		core_meshes.append(main_mesh)
	else:
		var quads_raw = res.get("core_quads", [])
		if quads_raw is Array and not (quads_raw as Array).is_empty():
			raw_quads = quads_raw
		else:
			var fallback_s = res.get("core_surfaces", [])
			if fallback_s is Array and not (fallback_s as Array).is_empty():
				raw_quads = [fallback_s]
	if res.is_empty() or (core_meshes.is_empty() and raw_quads.is_empty()):
		_empty_marks[key] = true
		return
	var rec := {
		"key": key,
		"job": e,
		"res": res,
		"elapsed_us": elapsed_us,
		"chunk_mat": chunk_mat,
		"core_meshes": core_meshes,
		"raw_quads": raw_quads,
		"quad_idx": 0,
		"giant_done": false,
		"giant_mesh": res.get("giant_media_mesh", null),
	}
	_staging_keys[key] = true
	_staging_commits.append(rec)


func _step_staging_commit(t0_us: int) -> bool:
	if _staging_commits.is_empty():
		return false
	var rec: Dictionary = _staging_commits[0]
	var raw_quads: Array = rec["raw_quads"]
	var core_meshes: Array[Mesh] = rec["core_meshes"]
	var chunk_mat: Material = rec["chunk_mat"]
	var did_any := false
	while int(rec["quad_idx"]) < raw_quads.size():
		var qi := int(rec["quad_idx"])
		rec["quad_idx"] = qi + 1
		var qm := _mesh_from_surfaces(raw_quads[qi], chunk_mat)
		if qm != null:
			core_meshes.append(qm)
		did_any = true
		if (Time.get_ticks_usec() - t0_us) >= FRAME_BUDGET_US:
			return true
	if not bool(rec["giant_done"]):
		rec["giant_done"] = true
		if rec["giant_mesh"] == null:
			var res: Dictionary = rec["res"]
			var g_arr = res.get("giant_media_arrays", [])
			if g_arr is Array and not (g_arr as Array).is_empty():
				rec["giant_mesh"] = _mesh_from_single_array(g_arr)
				did_any = true
				if (Time.get_ticks_usec() - t0_us) >= FRAME_BUDGET_US:
					return true
	if did_any and (Time.get_ticks_usec() - t0_us) >= 900:
		return true
	# All core skyline meshes + GiantMedia are ready: attach complete chunk atomically.
	_staging_commits.pop_front()
	var key: Vector2i = rec["key"]
	_staging_keys.erase(key)
	_finalize_staged_commit(rec, false)
	return true


func _finalize_staged_commit(rec: Dictionary, build_remaining: bool) -> void:
	var e: Dictionary = rec["job"]
	var res: Dictionary = rec["res"]
	var elapsed_us := int(rec["elapsed_us"])
	var chunk_mat: Material = rec["chunk_mat"]
	var core_meshes: Array[Mesh] = rec["core_meshes"]
	if build_remaining:
		var raw_quads: Array = rec["raw_quads"]
		while int(rec["quad_idx"]) < raw_quads.size():
			var qi := int(rec["quad_idx"])
			rec["quad_idx"] = qi + 1
			var qm := _mesh_from_surfaces(raw_quads[qi], chunk_mat)
			if qm != null:
				core_meshes.append(qm)
		if not bool(rec["giant_done"]):
			rec["giant_done"] = true
			if rec["giant_mesh"] == null:
				var g_arr = res.get("giant_media_arrays", [])
				if g_arr is Array and not (g_arr as Array).is_empty():
					rec["giant_mesh"] = _mesh_from_single_array(g_arr)
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var d_chk := _effective_dist(cx, cz)
	var fwd := _cam_fwd_xz()
	var keep_radius := _upper_keep_radius(_upper_chunk_dot(cx, cz, fwd)) if _is_upper_chunk(cx, cz) \
		else (FAR_KEEP if bool(e.get("replace", false)) else FAR_R + 40.0)
	if d_chk > keep_radius:
		return
	_commit_chunk_built(e, res, elapsed_us, true, core_meshes, rec["giant_mesh"], true)


func _pump_pending_details(t0_us: int) -> bool:
	var best_key := Vector2i(-999, -999)
	var best_dist := 1e20
	var best_idx := -1
	var stale: Array[Vector2i] = []
	for key in _chunks_with_pending:
		var st = _chunks.get(key, null)
		if st == null or not is_instance_valid(st.get("node")):
			stale.append(key)
			continue
		var plist: Array = st.get("pending_details", [])
		if plist.is_empty():
			stale.append(key)
			continue
		var d_now := _rect_dist(key.x, key.y, _focus)
		if d_now >= best_dist:
			continue
		for pi in plist.size():
			var item: Dictionary = plist[pi]
			if d_now <= float(item["attach_r"]):
				best_dist = d_now
				best_key = key
				best_idx = pi
				break
	for sk in stale:
		_chunks_with_pending.erase(sk)
	if best_idx < 0:
		return false
	var st_best: Dictionary = _chunks[best_key]
	var plist_best: Array = st_best["pending_details"]
	var item_best: Dictionary = plist_best[best_idx]
	plist_best.remove_at(best_idx)
	if plist_best.is_empty():
		_chunks_with_pending.erase(best_key)
	var mi: MeshInstance3D = st_best["node"]
	_attach_detail_item(mi, st_best, item_best, best_dist)
	var _used := Time.get_ticks_usec() - t0_us
	return true


func _attach_detail_item(mi: MeshInstance3D, st: Dictionary, item: Dictionary, dist_now: float) -> void:
	var kind := String(item["kind"])
	if kind == "occluder":
		var occ := ArrayOccluder3D.new()
		occ.set_arrays(item["verts"], item["indices"])
		var oi := OccluderInstance3D.new()
		oi.name = "Occluder"
		oi.occluder = occ
		oi.visible = dist_now <= OCC_DISABLE_R
		mi.add_child(oi)
		st["occluder_node"] = oi
		return
	var mesh: Mesh = item.get("mesh", null)
	if mesh == null:
		if kind == "surface":
			mesh = _mesh_from_surfaces(item["surfaces"], item["mat"])
		elif kind == "media":
			mesh = _mesh_from_single_array(item["arrays"])
	if mesh == null:
		return
	var node := MeshInstance3D.new()
	node.name = String(item["name"])
	node.mesh = mesh
	if kind == "media":
		node.material_override = CityMedia.material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var vis_end := float(item.get("vis_end", 0.0))
	if vis_end > 0.0:
		node.visibility_range_end = vis_end
		node.visibility_range_end_margin = float(item.get("vis_margin", 45.0 * U))
	mi.add_child(node)


func _pop_next(allow_upper := true, allow_lower := true) -> Dictionary:
	var skip_detail := _skip_detail_streaming()
	var fwd := _cam_fwd_xz()
	var di := 0
	while di < _todo_detail.size():
		var e: Dictionary = _todo_detail[di]
		var key := Vector2i(int(e["cx"]), int(e["cz"]))
		var is_up := _is_upper_chunk(key.x, key.y)
		if (is_up and not allow_upper) or (not is_up and not allow_lower):
			di += 1
			continue
		_todo_detail.remove_at(di)
		if _is_inflight(key):
			continue
		if skip_detail and not is_up:
			continue
		var d := _effective_dist(key.x, key.y)
		var st = _chunks.get(key, null)
		if st != null and int(st.get("detail", 0)) == 1:
			continue
		var max_r := _upper_keep_radius(_upper_chunk_dot(key.x, key.y, fwd)) if is_up else DETAIL_KEEP
		if d > max_r:
			continue
		e["detail"] = 1
		return e
	if allow_lower or allow_upper:
		var fi := 0
		while fi < _todo_far.size():
			var e: Dictionary = _todo_far[fi]
			var key := Vector2i(int(e["cx"]), int(e["cz"]))
			var is_up := _is_upper_chunk(key.x, key.y)
			if (is_up and not allow_upper) or (not is_up and not allow_lower):
				fi += 1
				continue
			_todo_far.remove_at(fi)
			if _is_inflight(key):
				continue
			var d := _effective_dist(key.x, key.y)
			var replace := bool(e.get("replace", false))
			var max_r := _upper_keep_radius(_upper_chunk_dot(key.x, key.y, fwd)) if is_up else (FAR_KEEP if replace else FAR_R)
			if d > max_r:
				continue
			var st = _chunks.get(key, null)
			if st != null and not replace:
				continue
			e["detail"] = 1 if is_up else (0 if (skip_detail or d > DETAIL_R) else 1)
			return e
	return {}


func _chunk_material_for(cx: int, cz: int, detail: int) -> ShaderMaterial:
	if _is_upper_chunk(cx, cz):
		return _mat_upper
	var dist_now := _rect_dist(cx, cz, _focus)
	if detail == 0 and dist_now > 350.0:
		return _mat_far
	return _mat


func _commit_chunk_result(e: Dictionary, res: Dictionary, elapsed_us: int) -> void:
	_commit_chunk(e, res, elapsed_us, true)


func _mesh_from_surfaces(surfaces: Array, mat: Material) -> ArrayMesh:
	if surfaces.is_empty():
		return null
	var out := ArrayMesh.new()
	for s_arr in surfaces:
		if not (s_arr is Array) or (s_arr as Array).is_empty():
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s_arr)
		out.surface_set_material(out.get_surface_count() - 1, mat)
	return out if out.get_surface_count() > 0 else null


func _mesh_from_single_array(arr: Array) -> ArrayMesh:
	if arr.is_empty():
		return null
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


func _commit_chunk(e: Dictionary, res: Dictionary, elapsed_us: int, cast_detail_shadows: bool) -> void:
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := int(e["detail"])
	var key := Vector2i(cx, cz)
	var chunk_mat := _chunk_material_for(cx, cz, detail)
	var core_meshes: Array[Mesh] = []
	var main_mesh: Mesh = res.get("mesh", null)
	if main_mesh != null:
		core_meshes.append(main_mesh)
	else:
		var quads_raw = res.get("core_quads", [])
		if quads_raw is Array and not (quads_raw as Array).is_empty():
			for q_surfs in quads_raw:
				var qm := _mesh_from_surfaces(q_surfs, chunk_mat)
				if qm != null:
					core_meshes.append(qm)
		else:
			var fallback_m := _mesh_from_surfaces(res.get("core_surfaces", []), chunk_mat)
			if fallback_m != null:
				core_meshes.append(fallback_m)
	if res.is_empty() or core_meshes.is_empty():
		_empty_marks[key] = true
		return
	var giant_mesh = res.get("giant_media_mesh", null)
	if giant_mesh == null:
		var raw_ga = res.get("giant_media_arrays", [])
		if raw_ga is Array and not (raw_ga as Array).is_empty():
			giant_mesh = _mesh_from_single_array(raw_ga)
	_commit_chunk_built(e, res, elapsed_us, cast_detail_shadows, core_meshes, giant_mesh, false)


func _commit_chunk_built(e: Dictionary, res: Dictionary, elapsed_us: int, cast_detail_shadows: bool,
		core_meshes: Array[Mesh], giant_mesh: Variant, defer_near_details: bool) -> void:
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := int(e["detail"])
	var key := Vector2i(cx, cz)
	var ms := float(elapsed_us) / 1000.0
	_gen_count += 1
	_gen_total_us += elapsed_us
	_gen_last_ms = ms
	_gen_max_ms = maxf(_gen_max_ms, ms)
	if res.is_empty() or core_meshes.is_empty():
		_empty_marks[key] = true
		return
	var chunk_mat := _chunk_material_for(cx, cz, detail)
	var is_up := _is_upper_chunk(cx, cz)
	var dist_now := _rect_dist(cx, cz, _focus)
	var want_sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (cast_detail_shadows and detail == 1 and dist_now <= SHADOW_R) \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mi := MeshInstance3D.new()
	mi.name = "Chunk_%d_%d_%s" % [cx, cz, "D" if detail == 1 else "F"]
	mi.mesh = core_meshes[0]
	if cast_detail_shadows:
		_remove_chunk(key)
	mi.cast_shadow = want_sh
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var origin := Lots.chunk_origin(cx, cz)
	mi.position = origin * U
	_world.add_child(mi)
	var core_q_nodes: Array = []
	for qi in range(1, core_meshes.size()):
		var qmi := MeshInstance3D.new()
		qmi.name = "CoreQ%d" % qi
		qmi.mesh = core_meshes[qi]
		qmi.cast_shadow = want_sh
		qmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.add_child(qmi)
		core_q_nodes.append(qmi)
	var pending_details: Array = []
	var occ_node: OccluderInstance3D = null
	var occ_verts = res.get("occluder_verts", PackedVector3Array())
	var occ_indices = res.get("occluder_indices", PackedInt32Array())
	if occ_verts is PackedVector3Array and not (occ_verts as PackedVector3Array).is_empty() \
			and occ_indices is PackedInt32Array and not (occ_indices as PackedInt32Array).is_empty():
		if defer_near_details or dist_now > OCC_ENABLE_R:
			pending_details.append({
				"kind": "occluder", "verts": occ_verts, "indices": occ_indices,
				"attach_r": OCC_ENABLE_R,
			})
		else:
			var occ := ArrayOccluder3D.new()
			occ.set_arrays(occ_verts, occ_indices)
			var oi := OccluderInstance3D.new()
			oi.name = "Occluder"
			oi.occluder = occ
			oi.visible = dist_now <= OCC_DISABLE_R
			mi.add_child(oi)
			occ_node = oi
	var micro_surfs = res.get("micro_surfaces", [])
	if micro_surfs is Array and not (micro_surfs as Array).is_empty():
		if defer_near_details or dist_now > MICRO_ATTACH_R:
			pending_details.append({
				"kind": "surface", "name": "MicroDetail", "surfaces": micro_surfs, "mat": chunk_mat,
				"vis_end": MICRO_DETAIL_VIS_END_M * U, "vis_margin": 65.0 * U, "attach_r": MICRO_ATTACH_R,
			})
		else:
			var micro_mesh := _mesh_from_surfaces(micro_surfs, chunk_mat)
			if micro_mesh != null:
				var mmic := MeshInstance3D.new()
				mmic.name = "MicroDetail"
				mmic.mesh = micro_mesh
				mmic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmic.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				mmic.visibility_range_end = MICRO_DETAIL_VIS_END_M * U
				mmic.visibility_range_end_margin = 65.0 * U
				mi.add_child(mmic)
	var gd_mesh = res.get("ground_detail_mesh", null)
	var gd_surfs = res.get("ground_detail_surfaces", [])
	if gd_mesh != null or (gd_surfs is Array and not (gd_surfs as Array).is_empty()):
		if gd_mesh == null and (defer_near_details or dist_now > GROUND_ATTACH_R):
			pending_details.append({
				"kind": "surface", "name": "GroundDetail", "surfaces": gd_surfs, "mat": chunk_mat,
				"vis_end": GROUND_DETAIL_VIS_END_M * U, "vis_margin": 45.0 * U, "attach_r": GROUND_ATTACH_R,
			})
		else:
			if gd_mesh == null:
				gd_mesh = _mesh_from_surfaces(gd_surfs, chunk_mat)
			if gd_mesh != null:
				var gm := MeshInstance3D.new()
				gm.name = "GroundDetail"
				gm.mesh = gd_mesh
				gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				gm.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				gm.visibility_range_end = GROUND_DETAIL_VIS_END_M * U
				gm.visibility_range_end_margin = 45.0 * U
				mi.add_child(gm)
	var has_media := false
	if giant_mesh != null:
		var gmm := MeshInstance3D.new()
		gmm.name = "GiantMedia"
		gmm.mesh = giant_mesh
		gmm.material_override = CityMedia.material()
		gmm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gmm.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.add_child(gmm)
		has_media = true
	for tier in [
		["mid_media_mesh", "mid_media_arrays", "MidMedia", MID_MEDIA_VIS_END_M * U, 80.0 * U, MID_MEDIA_ATTACH_R],
		["small_media_mesh", "small_media_arrays", "SmallMedia", SMALL_MEDIA_VIS_END_M * U, 55.0 * U, SMALL_MEDIA_ATTACH_R],
		["media_mesh", "", "Media", MEDIA_VIS_END_M * U, 55.0 * U, MEDIA_VIS_END_M + 150.0],
	]:
		var m_mesh = res.get(tier[0], null)
		var raw_a = res.get(tier[1], []) if String(tier[1]) != "" else []
		var has_raw := raw_a is Array and not (raw_a as Array).is_empty()
		if m_mesh == null and not has_raw:
			continue
		if m_mesh == null and (defer_near_details or dist_now > float(tier[5])):
			pending_details.append({
				"kind": "media", "name": String(tier[2]), "arrays": raw_a,
				"vis_end": float(tier[3]), "vis_margin": float(tier[4]), "attach_r": float(tier[5]),
			})
			has_media = true
			continue
		if m_mesh == null:
			m_mesh = _mesh_from_single_array(raw_a)
		if m_mesh == null:
			continue
		var mm := MeshInstance3D.new()
		mm.name = String(tier[2])
		mm.mesh = m_mesh
		mm.material_override = CityMedia.material()
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mm.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if float(tier[3]) > 0.0:
			mm.visibility_range_end = float(tier[3])
			mm.visibility_range_end_margin = float(tier[4])
		mi.add_child(mm)
		has_media = true
	if has_media:
		_media_panels += int(res.get("media_panels", 0))
	if is_up:
		var fwd := _cam_fwd_xz()
		var dot := _upper_chunk_dot(cx, cz, fwd)
		mi.visible = not ((dist_now > 320.0 and dot < -0.25) or (dist_now > 450.0 and dot < 0.05))
		_upper_chunk_keys[key] = true
		_upper_vis_dirty = true
	_chunks[key] = {
		"node": mi, "detail": detail, "tris": int(res["tris"]),
		"is_upper": is_up,
		"center_xz": Vector2(origin.x + CHUNK * 0.5, origin.z + CHUNK * 0.5),
		"core_q_nodes": core_q_nodes,
		"occluder_node": occ_node,
		"pending_details": pending_details,
		"lots": int(res.get("lots", 0)), "bridges": int(res.get("bridge_count", 0)),
		"media_panels": int(res.get("media_panels", 0)),
		"boxes_m": Lots.chunk_boxes_m(cx, cz, detail),
		"ms": ms, "t_plan": float(res.get("t_plan_ms", 0.0)),
		"t_parts": float(res.get("t_parts_ms", 0.0)),
		"t_conn": float(res.get("t_conn_ms", 0.0)),
		"t_merge": float(res.get("t_merge_ms", 0.0)),
	}
	if not pending_details.is_empty():
		_chunks_with_pending[key] = true
	_set_backdrop_coverage(key, true)
	_loaded_tris += int(res["tris"])
	_loaded_lots += int(res.get("lots", 0))
	_loaded_bridges += int(res.get("bridge_count", 0))
	for p in res.get("platforms", []):
		_platforms.append(p)
	if cast_detail_shadows and _verbose:
		print("[city] chunk %d,%d detail=%d lots=%d bridges=%d parts=%d tris=%d media=%d %.1f ms" % [
			cx, cz, detail, int(res.get("lots", 0)), int(res.get("bridge_count", 0)),
			int(res.get("parts", 0)), int(res["tris"]), int(res.get("media_panels", 0)), ms])


func _generate(e: Dictionary) -> void:
	_drain_inflight(true)
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	if _is_inflight(Vector2i(cx, cz)):
		return
	var detail := int(e["detail"])
	var t0 := Time.get_ticks_usec()
	var mat_use := _chunk_material_for(cx, cz, detail)
	var res := Builder.build(cx, cz, detail, _mats, mat_use, _focus)
	_commit_chunk(e, res, Time.get_ticks_usec() - t0, true)


func _remove_chunk(key: Vector2i) -> void:
	if not _chunks.has(key):
		return
	var st: Dictionary = _chunks[key]
	var node = st.get("node")
	if is_instance_valid(node):
		node.hide()
		node.queue_free()
	_loaded_tris -= int(st.get("tris", 0))
	_loaded_lots -= int(st.get("lots", 0))
	_loaded_bridges -= int(st.get("bridges", 0))
	_media_panels -= int(st.get("media_panels", 0))
	_chunks.erase(key)
	_upper_chunk_keys.erase(key)
	_chunks_with_pending.erase(key)
	_set_backdrop_coverage(key, false)


func _print_stats(tag: String) -> void:
	var s := get_stats()
	print("[city] %s chunks=%d (detail %d / far %d) draw_calls=%d tris=%d lots=%d bridges=%d media=%d queue=%d gen=%.1f/%.1f/%.1f ms" % [
		tag, s["chunks"], s["detail_chunks"], s["far_chunks"], s["draw_calls"],
		s["triangles"], s["lots"], s["bridges"], s.get("media_panels", 0), s["queued"],
		s["gen_last_ms"], s["gen_avg_ms"], s["gen_max_ms"]])


func force_build_around(pos_units: Vector3, radius_m := 380.0, time_budget_ms := 1800.0) -> Dictionary:
	return _force_build_around_m(pos_units / U, radius_m, time_budget_ms)


func set_focus(pos_units: Vector3) -> void:
	_focus = pos_units / U
	_lookahead_focus = _focus
	_last_focus = _focus
	_queue_t = 0.0
	_refresh_queue(true)


func get_focus() -> Vector3:
	return _focus * U


func _initial_two() -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var near_best := Vector2i(-999, -999)
	var near_d := 1e20
	var far_best := Vector2i(-999, -999)
	var far_d := 1e20
	for cz in range(0, Lots.CZ_COUNT):
		for cx in range(0, Lots.CX_COUNT):
			if not Lots.is_active(cx, cz):
				continue
			var d := _rect_dist(cx, cz, _focus)
			if d <= DETAIL_R and d < near_d:
				near_d = d
				near_best = Vector2i(cx, cz)
			elif d > DETAIL_R and d <= FAR_R and d < far_d:
				far_d = d
				far_best = Vector2i(cx, cz)
	var built := 0
	if near_best.x >= 0 and not _chunks.has(near_best):
		_generate({"cx": near_best.x, "cz": near_best.y, "detail": 1, "dist": near_d})
		built += 1
	if far_best.x >= 0 and not _chunks.has(far_best):
		var f_det := 1 if _is_upper_chunk(far_best.x, far_best.y) else 0
		_generate({"cx": far_best.x, "cz": far_best.y, "detail": f_det, "dist": far_d})
		built += 1
	print("[city] initial_two: %d chunks (near %s, far %s) in %.0f ms" % [
		built, str(near_best), str(near_best), float(Time.get_ticks_msec() - t0)])
	return {"built": built, "ms": Time.get_ticks_msec() - t0, "chunks": _chunks.size()}


func _force_build_around_m(pos_m: Vector3, radius_m := 380.0, time_budget_ms := 1800.0) -> Dictionary:
	if not _started:
		_start()
	_focus = pos_m
	_lookahead_focus = pos_m
	_last_focus = pos_m
	_queue_t = 0.0
	var t0 := Time.get_ticks_msec()
	_refresh_queue(true)
	var near_best := Vector2i(-999, -999)
	var near_d := 1e20
	for cz in range(0, Lots.CZ_COUNT):
		for cx in range(0, Lots.CX_COUNT):
			if not Lots.is_active(cx, cz):
				continue
			var dd := _rect_dist(cx, cz, _focus)
			if dd <= DETAIL_R and dd < near_d:
				near_d = dd
				near_best = Vector2i(cx, cz)
	if near_best.x >= 0:
		var ex = _chunks.get(near_best, null)
		if ex == null or int(ex.get("detail", 0)) < 1:
			_generate({"cx": near_best.x, "cz": near_best.y, "detail": 1, "dist": near_d, "replace": true})
	var built := 0
	for _pass_i in 2:
		var keys: Array = []
		var cx0 := maxi(0, int(floor((_focus.x - radius_m - Lots.CITY_X0) / CHUNK)))
		var cx1 := mini(Lots.CX_COUNT - 1, int(floor((_focus.x + radius_m - Lots.CITY_X0) / CHUNK)))
		var cz0 := maxi(0, int(floor((_focus.z - radius_m - Lots.CITY_Z0) / CHUNK)))
		var cz1 := mini(Lots.CZ_COUNT - 1, int(floor((_focus.z + radius_m - Lots.CITY_Z0) / CHUNK)))
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				if not Lots.is_active(cx, cz):
					continue
				var key := Vector2i(cx, cz)
				if _is_inflight(key):
					continue
				var d := _rect_dist(cx, cz, _focus)
				if d > radius_m:
					continue
				var want_d := 1 if (_is_upper_chunk(cx, cz) or d <= DETAIL_R) else 0
				var st = _chunks.get(key, null)
				if st != null and int(st.get("detail", 0)) >= want_d:
					continue
				keys.append({"cx": cx, "cz": cz, "detail": want_d, "dist": d, "replace": st != null})
		keys.sort_custom(func(a, b): return a["dist"] < b["dist"])
		for e in keys:
			if built >= 48:
				break
			if Time.get_ticks_msec() - t0 > int(time_budget_ms):
				break
			_generate(e)
			built += 1
		if built > 0 or Time.get_ticks_msec() - t0 > int(time_budget_ms):
			break
	var far_n := 0
	for st in _chunks.values():
		if int(st.get("detail", 0)) == 0:
			far_n += 1
	if far_n < 8 and _chunks.size() < 8:
		var ring: Array = []
		var cx0 := maxi(0, int(floor((_focus.x - 640.0 - Lots.CITY_X0) / CHUNK)))
		var cx1 := mini(Lots.CX_COUNT - 1, int(floor((_focus.x + 640.0 - Lots.CITY_X0) / CHUNK)))
		var cz0 := maxi(0, int(floor((_focus.z - 640.0 - Lots.CITY_Z0) / CHUNK)))
		var cz1 := mini(Lots.CZ_COUNT - 1, int(floor((_focus.z + 640.0 - Lots.CITY_Z0) / CHUNK)))
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				if not Lots.is_active(cx, cz):
					continue
				var key := Vector2i(cx, cz)
				if _chunks.has(key):
					continue
				var d := _rect_dist(cx, cz, _focus)
				if d <= DETAIL_R or d > 640.0:
					continue
				var r_det := 1 if _is_upper_chunk(cx, cz) else 0
				ring.append({"cx": cx, "cz": cz, "detail": r_det, "dist": d})
		ring.sort_custom(func(a, b): return a["dist"] < b["dist"])
		for e in ring:
			if _chunks.size() >= 8 or Time.get_ticks_msec() - t0 > int(time_budget_ms):
				break
			_generate(e)
			far_n += 1
	_flush_staging_commits()
	_flush_pending_details_in_range()
	_update_upper_visibility(true)
	var total_ms := Time.get_ticks_msec() - t0
	print("[city] force_build_around %.0f ms: %d built, %d chunks total" % [total_ms, built + mini(8, far_n), _chunks.size()])
	return {"built": built + mini(8, far_n) + (1 if near_best.x >= 0 else 0), "ms": total_ms, "chunks": _chunks.size()}


func is_ready_around(pos_units: Vector3, radius_m := 340.0) -> bool:
	return _is_ready_around_m(pos_units / U, radius_m)


func _is_ready_around_m(pos_m: Vector3, radius_m := 340.0) -> bool:
	if not _started:
		return false
	var any := false
	var cx0 := maxi(0, int(floor((pos_m.x - radius_m - Lots.CITY_X0) / CHUNK)))
	var cx1 := mini(Lots.CX_COUNT - 1, int(floor((pos_m.x + radius_m - Lots.CITY_X0) / CHUNK)))
	var cz0 := maxi(0, int(floor((pos_m.z - radius_m - Lots.CITY_Z0) / CHUNK)))
	var cz1 := mini(Lots.CZ_COUNT - 1, int(floor((pos_m.z + radius_m - Lots.CITY_Z0) / CHUNK)))
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			if not Lots.is_active(cx, cz):
				continue
			if _rect_dist(cx, cz, pos_m) > radius_m:
				continue
			any = true
			var st = _chunks.get(Vector2i(cx, cz), null)
			if st == null:
				return false
			if (_is_upper_chunk(cx, cz) or _rect_dist(cx, cz, pos_m) <= DETAIL_R) and int(st.get("detail", 0)) != 1:
				return false
	return any


func pending_chunks() -> int:
	return _todo_detail.size() + _todo_far.size() + _inflight_tasks.size() + _staging_commits.size()


func get_focus_m() -> Vector3:
	return _focus


func _visible_backdrop_count() -> int:
	var n := 0
	for b in _bd_upper_bands:
		if (b["node"] as Node3D).visible:
			n += 1
	for b in _bd_lower_bands:
		if (b["node"] as Node3D).visible:
			n += 1
	return n


func get_stats() -> Dictionary:
	var detail_n := 0
	for st in _chunks.values():
		if int(st.get("detail", 0)) == 1:
			detail_n += 1
	var far_n := _chunks.size() - detail_n
	var avg := 0.0
	if _gen_count > 0:
		avg = float(_gen_total_us) / float(_gen_count) / 1000.0
	return {
		"chunks": _chunks.size(),
		"detail_chunks": detail_n,
		"far_chunks": far_n,
		"draw_calls": _chunks.size() + (1 if is_instance_valid(_far) else 0) + _visible_backdrop_count(),
		"triangles": _loaded_tris,
		"lots": _loaded_lots,
		"billboards": _billboard_count,
		"media_panels": _media_panels,
		"bridges": _loaded_bridges,
		"queued": _todo_detail.size() + _todo_far.size(),
		"ready": _is_ready_around_m(_focus, 340.0),
		"gen_last_ms": _gen_last_ms,
		"gen_avg_ms": avg,
		"gen_max_ms": _gen_max_ms,
		"gen_count": _gen_count,
		"textures_ms": Materials.build_ms(),
		"focus_m": _focus,
		"archetypes": Builder.archetype_status(),
		"arch_perf": Builder.perf_report(),
	}


func get_platforms() -> Array:
	return _platforms


func get_building_boxes_near_m(pos_m: Vector3, radius_m := 95.0) -> Array:
	var out: Array = []
	var cx0 := maxi(0, int(floor((pos_m.x - radius_m - Lots.CITY_X0) / CHUNK)))
	var cx1 := mini(Lots.CX_COUNT - 1, int(floor((pos_m.x + radius_m - Lots.CITY_X0) / CHUNK)))
	var cz0 := maxi(0, int(floor((pos_m.z - radius_m - Lots.CITY_Z0) / CHUNK)))
	var cz1 := mini(Lots.CZ_COUNT - 1, int(floor((pos_m.z + radius_m - Lots.CITY_Z0) / CHUNK)))
	var r2 := radius_m * radius_m
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			var key := Vector2i(cx, cz)
			var st = _chunks.get(key, null)
			var boxes: Array = st.get("boxes_m", []) if st is Dictionary else Lots.chunk_boxes_m(cx, cz, 1)
			for b in boxes:
				var dx: float = maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
				var dz: float = maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
				if dx * dx + dz * dz <= r2:
					out.append(b)
	for b in Lots.get_landmark_boxes_m():
		var dx2: float = maxf(absf(pos_m.x - float(b["cx"])) - float(b["hx"]), 0.0)
		var dz2: float = maxf(absf(pos_m.z - float(b["cz"])) - float(b["hz"]), 0.0)
		if dx2 * dx2 + dz2 * dz2 <= r2:
			out.append(b)
	return out


func get_building_boxes_near(pos_u: Vector3, radius_m := 95.0) -> Array:
	var boxes_m := get_building_boxes_near_m(pos_u / U, radius_m)
	var out: Array = []
	for b in boxes_m:
		out.append({
			"cx": float(b["cx"]) * U, "cz": float(b["cz"]) * U,
			"hx": float(b["hx"]) * U, "hz": float(b["hz"]) * U,
			"y0": float(b["y0"]) * U, "y1": float(b["y1"]) * U,
		})
	return out


func set_wetness(wetness: float, rain := 0.0) -> void:
	Materials.set_weather(wetness, rain)


func on_phase(_phase: String) -> void:
	pass


func on_checkpoint(_phase: String) -> void:
	pass


func _sw_split_backdrop_bands(bd_root: Node3D) -> void:
	var StaticBatchRef = preload("res://core/static_batch.gd")
	var bands: Array[MeshInstance3D] = []
	for ch in bd_root.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
			bands.append(ch as MeshInstance3D)
	for b in bands:
		var holder := Node3D.new()
		holder.name = b.name + "_Sectors"
		bd_root.add_child(holder)
		b.reparent(holder, false)
		for binfo in _bd_lower_bands:
			if binfo.get("node") == b:
				binfo["node"] = holder
		StaticBatchRef._split_instance(b, holder, true, false)
