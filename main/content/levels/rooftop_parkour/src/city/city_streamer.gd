extends Node3D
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
const SHADOW_R := 145.0
const MEDIA_VIS_END_M := 540.0
const QUEUE_INTERVAL := 0.28
const MAX_CHUNKS_PER_FRAME := 2
const FRAME_BUDGET_US := 1800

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
var _inflight_task_id := -1
var _inflight_job := {}
var _inflight_out := [{}]
var _inflight_start_us := 0
var _lots_prewarmed := false
var _focus_speed_mps := 0.0
var _pump_cooldown := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if "--rooftop-capture" in OS.get_cmdline_user_args() and get_tree() != null and get_tree().current_scene != null:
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
	if _inflight_task_id == -1:
		return
	WorkerThreadPool.wait_for_task_completion(_inflight_task_id)
	_inflight_task_id = -1
	if commit_result and not _inflight_job.is_empty():
		var res_d: Dictionary = _inflight_out[0] if (_inflight_out.size() > 0 and _inflight_out[0] is Dictionary) else {}
		var elapsed_us := Time.get_ticks_usec() - _inflight_start_us
		_commit_chunk_result(_inflight_job, res_d, elapsed_us)
	_inflight_job = {}
	_inflight_out = [{}]


func _exit_tree() -> void:
	_drain_inflight(false)
	if _frame_hooked and get_tree() != null:
		var cb := Callable(self, "_on_frame")
		if get_tree().process_frame.is_connected(cb):
			get_tree().process_frame.disconnect(cb)
		_frame_hooked = false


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
	var task_id := WorkerThreadPool.add_task(func() -> void:
		bg_out[0] = Materials.build()
		bg_out[1] = Materials.shared_material(false)
		bg_out[2] = Materials.far_chunk_material()
		bg_out[3] = Materials.upper_material(false)
		bg_out[4] = Materials.upper_material(true)
		bg_out[5] = Builder.archetype_status()
		if not no_lm:
			bg_out[6] = Landmarks.build(Backdrop.make_material(true))
		if not no_sky:
			bg_out[7] = FarSkyline.build()
		if not no_bd:
			bg_out[8] = Backdrop.build(Backdrop.make_material(true), Backdrop.make_material(false), false, stream_mask)
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		if tree != null:
			await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	_mats = bg_out[0]
	_mat = bg_out[1]
	_mat_far = bg_out[2]
	_mat_upper = bg_out[3]
	_mat_far_upper = bg_out[4]
	_world = Node3D.new()
	_world.name = "CityChunks"
	add_child(_world)
	# Pre-build the shared media atlas once on the main thread so async chunk commits never stall.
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
	if bg_out[6] != null:
		add_child(bg_out[6])
	if bg_out[7] != null:
		_far = bg_out[7]
		add_child(_far)
	if no_bd:
		var empty_upper := Node3D.new()
		empty_upper.name = "UpperBackdrop"
		var empty_lower := Node3D.new()
		empty_lower.name = "LowerBackdrop"
		_bd_upper = empty_upper
		_bd_lower = empty_lower
		_bd_upper_bands = []
		_bd_lower_bands = []
	else:
		var bd: Dictionary = bg_out[8]
		_bd_upper = bd["upper_root"]
		_bd_lower = bd["lower_root"]
		_bd_upper_bands = bd["upper_bands"]
		_bd_lower_bands = bd["lower_bands"]
	add_child(_bd_upper)
	add_child(_bd_lower)
	set_process(false)
	_last_tick_ms = Time.get_ticks_msec()
	_focus = _resolve_focus()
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
		await _generate_async({"cx": far_best.x, "cz": far_best.y, "detail": 0, "dist": far_d})
		built += 1
		if tree != null:
			await tree.process_frame
	return {"built": built, "ms": Time.get_ticks_msec() - t0, "chunks": _chunks.size()}


func _generate_async(e: Dictionary) -> void:
	var tree := get_tree()
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := int(e["detail"])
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
	if _chunks.has(key) or _rect_dist(cx, cz, _focus) > FAR_R:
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
	if "--city-no-backdrop" in OS.get_cmdline_user_args():
		var empty_upper := Node3D.new()
		empty_upper.name = "UpperBackdrop"
		var empty_lower := Node3D.new()
		empty_lower.name = "LowerBackdrop"
		_bd_upper = empty_upper
		_bd_lower = empty_lower
		_bd_upper_bands = []
		_bd_lower_bands = []
	else:
		var bd := Backdrop.build(Backdrop.make_material(true), Backdrop.make_material(false), false, _make_backdrop_mask())
		_bd_upper = bd["upper_root"]
		_bd_lower = bd["lower_root"]
		_bd_upper_bands = bd["upper_bands"]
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
		_refresh_queue()
	_pump_queue()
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


func _update_chunk_lod_tiers() -> void:
	for key in _chunks.keys():
		var st: Dictionary = _chunks[key]
		var node = st.get("node")
		if not is_instance_valid(node) or not (node is MeshInstance3D):
			continue
		var mi := node as MeshInstance3D
		var d_now := _rect_dist(key.x, key.y, _focus)
		var det := int(st.get("detail", 0))
		# Restrict directional shadow-map rendering strictly to immediate near chunks (<= SHADOW_R).
		var want_sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (det == 1 and d_now <= SHADOW_R) 			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.cast_shadow != want_sh:
			mi.cast_shadow = want_sh
		# Switch mid vs far material smoothly on detail==0 chunks to cut distant fragment shader cost.
		if det == 0 and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var is_up := Lots.chunk_origin(key.x, key.y).z >= 3000.0
			var want_mat: Material = (_mat_far_upper if d_now > 350.0 else _mat_upper) if is_up 				else (_mat_far if d_now > 350.0 else _mat)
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
	var min_fx := minf(_focus.x, _lookahead_focus.x)
	var max_fx := maxf(_focus.x, _lookahead_focus.x)
	var min_fz := minf(_focus.z, _lookahead_focus.z)
	var max_fz := maxf(_focus.z, _lookahead_focus.z)
	var cx0 := int(floor((min_fx - FAR_R - Lots.CITY_X0) / CHUNK)) - 1
	var cx1 := int(floor((max_fx + FAR_R - Lots.CITY_X0) / CHUNK)) + 1
	var cz0 := int(floor((min_fz - FAR_R - Lots.CITY_Z0) / CHUNK)) - 1
	var cz1 := int(floor((max_fz + FAR_R - Lots.CITY_Z0) / CHUNK)) + 1
	cx0 = maxi(0, cx0); cx1 = mini(Lots.CX_COUNT - 1, cx1)
	cz0 = maxi(0, cz0); cz1 = mini(Lots.CZ_COUNT - 1, cz1)
	var wanted := {}
	var skip_detail := _skip_detail_streaming()
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			if not Lots.is_active(cx, cz):
				continue
			var key := Vector2i(cx, cz)
			var d := _effective_dist(cx, cz)
			var st = _chunks.get(key, null)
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
					wanted[key] = {"cx": cx, "cz": cz, "detail": 0, "dist": d}
	for key in _chunks.keys():
		var st: Dictionary = _chunks[key]
		var d := _effective_dist(key.x, key.y)
		if d > FAR_KEEP:
			_remove_chunk(key)
		elif int(st.get("detail", 0)) == 1 and d > DETAIL_KEEP:
			wanted[key] = {"cx": key.x, "cz": key.y, "detail": 0, "dist": d, "replace": true}
	for key in wanted:
		var e: Dictionary = wanted[key]
		if int(e["detail"]) == 1:
			_todo_detail.append(e)
		else:
			_todo_far.append(e)
	_todo_detail.sort_custom(func(a, b): return a["dist"] < b["dist"])
	_todo_far.sort_custom(func(a, b): return a["dist"] < b["dist"])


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


func _pump_queue() -> void:
	# 1. Harvest completed off-thread WorkerThreadPool chunk build (<0.2ms main-thread attach!).
	if _inflight_task_id != -1:
		if not WorkerThreadPool.is_task_completed(_inflight_task_id):
			return
		WorkerThreadPool.wait_for_task_completion(_inflight_task_id)
		_inflight_task_id = -1
		var done_job := _inflight_job
		var done_res: Dictionary = _inflight_out[0] if (_inflight_out.size() > 0 and _inflight_out[0] is Dictionary) else {}
		var elapsed_us := Time.get_ticks_usec() - _inflight_start_us
		_inflight_job = {}
		_inflight_out = [{}]
		if not done_job.is_empty():
			var d_chk := _effective_dist(int(done_job["cx"]), int(done_job["cz"]))
			var keep_radius := FAR_KEEP if bool(done_job.get("replace", false)) else FAR_R + 40.0
			if d_chk <= keep_radius:
				_commit_chunk(done_job, done_res, elapsed_us, true)
		_pump_cooldown = 1 if _focus_speed_mps > 45.0 else 0
		return
	if _pump_cooldown > 0:
		_pump_cooldown -= 1
		return
	# 2. Dispatch next queued chunk onto WorkerThreadPool so main thread never stalls on mesh generation!
	if _inflight_task_id == -1:
		var e := _pop_next()
		if not e.is_empty():
			var cx := int(e["cx"])
			var cz := int(e["cz"])
			var detail := int(e["detail"])
			var dist_now := _rect_dist(cx, cz, _focus)
			var mat_use := _chunk_material_for(cx, cz, detail)
			var mats_ref := _mats
			var focus_ref := _lookahead_focus if (_lookahead_focus != Vector3.ZERO and _rect_dist(cx, cz, _lookahead_focus) < dist_now) else _focus
			_inflight_job = e
			_inflight_out = [{}]
			_inflight_start_us = Time.get_ticks_usec()
			var out_box := _inflight_out
			_inflight_task_id = WorkerThreadPool.add_task(func() -> void:
				out_box[0] = Builder.build(cx, cz, detail, mats_ref, mat_use, focus_ref)
			)


func _pop_next() -> Dictionary:
	var skip_detail := _skip_detail_streaming()
	if not skip_detail:
		while not _todo_detail.is_empty():
			var e: Dictionary = _todo_detail.pop_front()
			var key := Vector2i(int(e["cx"]), int(e["cz"]))
			var d := _effective_dist(key.x, key.y)
			var st = _chunks.get(key, null)
			if st != null and int(st.get("detail", 0)) == 1:
				continue
			if d > DETAIL_KEEP:
				continue
			e["detail"] = 1
			return e
	while not _todo_far.is_empty():
		var e: Dictionary = _todo_far.pop_front()
		var key := Vector2i(int(e["cx"]), int(e["cz"]))
		var d := _effective_dist(key.x, key.y)
		var replace := bool(e.get("replace", false))
		if d > (FAR_KEEP if replace else FAR_R):
			continue
		var st = _chunks.get(key, null)
		if st != null and not replace:
			continue
		e["detail"] = 0 if (skip_detail or d > DETAIL_R) else 1
		return e
	return {}


func _chunk_material_for(cx: int, cz: int, detail: int) -> ShaderMaterial:
	var dist_now := _rect_dist(cx, cz, _focus)
	var is_upper := Lots.chunk_origin(cx, cz).z >= 3000.0
	if is_upper:
		return _mat_far_upper if (detail == 0 and dist_now > 350.0) else _mat_upper
	if detail == 0 and dist_now > 350.0:
		return _mat_far
	return _mat


func _commit_chunk_result(e: Dictionary, res: Dictionary, elapsed_us: int) -> void:
	_commit_chunk(e, res, elapsed_us, true)


func _commit_chunk(e: Dictionary, res: Dictionary, elapsed_us: int, cast_detail_shadows: bool) -> void:
	var cx := int(e["cx"])
	var cz := int(e["cz"])
	var detail := int(e["detail"])
	var key := Vector2i(cx, cz)
	var ms := float(elapsed_us) / 1000.0
	_gen_count += 1
	_gen_total_us += elapsed_us
	_gen_last_ms = ms
	_gen_max_ms = maxf(_gen_max_ms, ms)
	if res.is_empty() or res.get("mesh") == null:
		_empty_marks[key] = true
		return
	var dist_now := _rect_dist(cx, cz, _focus)
	var mi := MeshInstance3D.new()
	mi.name = "Chunk_%d_%d_%s" % [cx, cz, "D" if detail == 1 else "F"]
	mi.mesh = res["mesh"]
	if cast_detail_shadows:
		_remove_chunk(key)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (cast_detail_shadows and detail == 1 and dist_now <= SHADOW_R) \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var origin := Lots.chunk_origin(cx, cz)
	mi.position = origin * U
	_world.add_child(mi)
	var media_mesh = res.get("media_mesh", null)
	if media_mesh != null:
		var mm := MeshInstance3D.new()
		mm.name = "Media"
		mm.mesh = media_mesh
		mm.material_override = CityMedia.material()
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mm.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mm.visibility_range_end = MEDIA_VIS_END_M * U
		mm.visibility_range_end_margin = 55.0 * U
		mi.add_child(mm)
		_media_panels += int(res.get("media_panels", 0))
	_chunks[key] = {
		"node": mi, "detail": detail, "tris": int(res["tris"]),
		"lots": int(res.get("lots", 0)), "bridges": int(res.get("bridge_count", 0)),
		"media_panels": int(res.get("media_panels", 0)),
		"boxes_m": Lots.chunk_boxes_m(cx, cz, detail),
		"ms": ms, "t_plan": float(res.get("t_plan_ms", 0.0)),
		"t_parts": float(res.get("t_parts_ms", 0.0)),
		"t_conn": float(res.get("t_conn_ms", 0.0)),
		"t_merge": float(res.get("t_merge_ms", 0.0)),
	}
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
		_generate({"cx": far_best.x, "cz": far_best.y, "detail": 0, "dist": far_d})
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
				var d := _rect_dist(cx, cz, _focus)
				if d > radius_m:
					continue
				var want_d := 1 if d <= DETAIL_R else 0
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
	if far_n < 8:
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
				ring.append({"cx": cx, "cz": cz, "detail": 0, "dist": d})
		ring.sort_custom(func(a, b): return a["dist"] < b["dist"])
		for e in ring:
			if far_n >= 8:
				break
			_generate(e)
			far_n += 1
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
			if _rect_dist(cx, cz, pos_m) <= DETAIL_R and int(st.get("detail", 0)) != 1:
				return false
	return any


func pending_chunks() -> int:
	return _todo_detail.size() + _todo_far.size() + (1 if _inflight_task_id != -1 else 0)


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
