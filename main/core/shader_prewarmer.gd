extends Node
class_name TurnShaderPrewarmer
## Non-blocking startup GLSL / Vulkan / D3D12 shader pipeline precompiler.
##
## Compiles all unique materials collected offline into
## res://runtime/cooked/shaders/all_materials.res in small per-frame batches
## inside a tiny 16x16 SubViewport when the game first starts, so:
##   1. The main menu stays smooth and responsive while shaders compile.
##   2. Entering any level afterwards has 0 ms shader compilation stall.
##   3. Any remaining uncompiled materials can also be warmed in tiny per-frame
##      slices during level loading without freezing the loading UI.

const Cooked = preload("res://core/cooked_assets.gd")
const Bundle = preload("res://core/cooked_bundle.gd")
const RuntimeCache = preload("res://core/runtime_cache.gd")
const SHADERS_PATH := "res://runtime/cooked/shaders/all_materials.res"
const BATCH_PER_FRAME := 6
const BATCH_PER_FRAME_D3D12 := 2
const CHECKPOINT_INTERVAL := 24

signal progress_changed(done: int, total: int)
signal finished

var _queue: Array[Material] = []
var _warmed_keys: Dictionary = {}
var _cursor := 0
var _running := false
var _done := false
var _viewport: SubViewport
var _holder: Node3D
var _quad: QuadMesh
var _active_meshes: Array[MeshInstance3D] = []
var _wait_frames := 0
var _started_usec := 0
var _batch_size := BATCH_PER_FRAME
var _last_step_usec := 0
var _last_checkpoint := 0


static func material_key(mat: Material) -> String:
	if mat == null:
		return ""
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var sp := sm.shader.resource_path if sm.shader != null else ""
		if sp.is_empty() and sm.shader != null:
			sp = "code:%d" % sm.shader.code.hash()
		return "sh:" + sp
	if mat is StandardMaterial3D:
		var m := mat as StandardMaterial3D
		return "std:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d" % [
			int(m.transparency), int(m.blend_mode), int(m.cull_mode),
			int(m.shading_mode), int(m.emission_enabled), int(m.clearcoat_enabled),
			int(m.rim_enabled), int(m.vertex_color_use_as_albedo), int(m.albedo_texture != null),
			int(m.normal_enabled), int(m.roughness_texture != null), int(m.metallic_texture != null),
			int(m.ao_enabled), int(m.billboard_mode), int(m.no_depth_test),
		]
	return mat.get_class()


static func _current_driver_lower() -> String:
	if RenderingServer.has_method("get_current_rendering_driver_name"):
		return String(RenderingServer.call("get_current_rendering_driver_name")).to_lower()
	return ""


static func is_adreno_vulkan_crash_prone() -> bool:
	if OS.get_name() != "Windows":
		return false
	var drv := _current_driver_lower()
	if drv != "vulkan":
		return false
	var adapter := RenderingServer.get_video_adapter_name().to_lower()
	var vendor := RenderingServer.get_video_adapter_vendor().to_lower()
	return "adreno" in adapter or "qualcomm" in vendor


func start_startup_precompile() -> void:
	var user_args := OS.get_cmdline_user_args()
	if _running or _done or DisplayServer.get_name() == "headless" or "--no-shader-prewarm" in user_args:
		_done = true
		return
	if is_adreno_vulkan_crash_prone():
		push_warning(
			"[shader_prewarm] Detected Qualcomm Adreno GPU with Vulkan on Windows; " +
			"skipping startup shader precompile because Qualcomm's Windows Vulkan SPIR-V compiler " +
			"(qcgpuarm64xcompilercore.dll) aborts with 'UNREACHABLE executed!' (Godot GH-116722). " +
			"Launch with Direct3D 12 (--rendering-driver d3d12) instead."
		)
		_done = true
		finished.emit()
		return
	RuntimeCache.init_and_validate()
	for wk in RuntimeCache.warmed_keys().keys():
		_warmed_keys[String(wk)] = true
	var bundle := Cooked.load_cached(SHADERS_PATH) as Bundle
	if bundle == null or not bundle.data.has("materials"):
		_done = true
		return
	var mats: Array = bundle.data["materials"]
	_queue.clear()
	for m in mats:
		if m is Material:
			var k := material_key(m)
			if not k.is_empty() and not _warmed_keys.has(k):
				_queue.append(m)
	if _queue.is_empty():
		_done = true
		if not RuntimeCache.is_startup_complete():
			RuntimeCache.mark_startup_complete(mats.size())
		print("[shader_prewarm] Tier 2 runtime cache HIT — skipped %d compiled pipelines (0 ms)" % mats.size())
		progress_changed.emit(mats.size(), mats.size())
		finished.emit()
		return
	var drv := _current_driver_lower()
	_batch_size = BATCH_PER_FRAME_D3D12 if "d3d12" in drv else BATCH_PER_FRAME
	_cursor = 0
	_last_checkpoint = 0
	_last_step_usec = 0
	_running = true
	_started_usec = Time.get_ticks_usec()
	_setup_viewport()
	set_process(true)
	progress_changed.emit(0, _queue.size())


func is_running() -> bool:
	return _running


func is_done() -> bool:
	return _done


func compiled_count() -> int:
	return _cursor


func total_count() -> int:
	return _queue.size()


func progress_ratio() -> float:
	if _done or _queue.is_empty():
		return 1.0
	return clampf(float(_cursor) / float(_queue.size()), 0.0, 1.0)


func is_material_warm(mat: Material) -> bool:
	if mat == null:
		return true
	var k := material_key(mat)
	if _warmed_keys.has(k):
		return true
	if RuntimeCache.is_material_warm(k):
		_warmed_keys[k] = true
		return true
	return false


func mark_material_warm(mat: Material, persist_key := true) -> void:
	if mat != null:
		var k := material_key(mat)
		_warmed_keys[k] = true
		if persist_key and "--rooftop-skip-prewarm" not in OS.get_cmdline_user_args():
			RuntimeCache.record_warmed_key(k)


func pause_startup() -> void:
	set_process(false)
	if RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe"):
		_teardown_viewport()
	elif _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _cursor > 0:
		RuntimeCache.save()


func resume_startup() -> void:
	if _running and not _done:
		if _viewport != null and is_instance_valid(_viewport):
			_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_last_step_usec = 0
		set_process(true)


func _setup_viewport() -> void:
	if _viewport != null and is_instance_valid(_viewport):
		return
	_viewport = SubViewport.new()
	_viewport.name = "ShaderPrecompileViewport"
	_viewport.size = Vector2i(16, 16)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.transparent_bg = false
	_viewport.own_world_3d = true
	add_child(_viewport)

	var cam := Camera3D.new()
	cam.position = Vector3.ZERO
	_viewport.add_child(cam)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	_viewport.add_child(light)

	var omni := OmniLight3D.new()
	omni.position = Vector3(1.0, 1.0, -1.0)
	_viewport.add_child(omni)

	var spot := SpotLight3D.new()
	spot.position = Vector3(-1.0, 1.0, -1.0)
	_viewport.add_child(spot)

	var wenv := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.glow_enabled = true
	wenv.environment = env
	_viewport.add_child(wenv)

	_holder = Node3D.new()
	_holder.position = Vector3(0.0, 0.0, -2.0)
	cam.add_child(_holder)

	_quad = QuadMesh.new()
	_quad.size = Vector2(0.5, 0.5)


func _teardown_viewport() -> void:
	_clear_active_meshes()
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.queue_free()
	_viewport = null
	_holder = null


func _clear_active_meshes() -> void:
	for mi in _active_meshes:
		if is_instance_valid(mi):
			mi.queue_free()
	_active_meshes.clear()


func _process(_delta: float) -> void:
	if not _running:
		set_process(false)
		return
	var now_usec := Time.get_ticks_usec()
	var frame_span_usec := (now_usec - _last_step_usec) if _last_step_usec > 0 else 0
	_last_step_usec = now_usec
	if _wait_frames > 0:
		_wait_frames -= 1
		return
	_clear_active_meshes()
	if _cursor >= _queue.size():
		_running = false
		_done = true
		set_process(false)
		_teardown_viewport()
		var ms := (Time.get_ticks_usec() - _started_usec) / 1000.0
		RuntimeCache.mark_startup_complete(_warmed_keys.size())
		print("[shader_prewarm] startup precompile complete: %d pipelines in %.0f ms (saved to Tier 2 cache)" % [_queue.size(), ms])
		progress_changed.emit(_queue.size(), _queue.size())
		finished.emit()
		return

	# Adaptive pacing: D3D12 SPIR-V -> NIR -> DXIL transpilation on cold boot can take
	# tens of ms on big shaders; throttle to 1 shader with an extra breather frame if needed.
	var step := 1 if frame_span_usec > 24000 else _batch_size
	var end := mini(_cursor + step, _queue.size())
	for i in range(_cursor, end):
		var mat: Material = _queue[i]
		var mi := MeshInstance3D.new()
		mi.mesh = _quad
		mi.material_override = mat
		mi.position = Vector3(float(i - _cursor) * 0.02, 0.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_holder.add_child(mi)
		_active_meshes.append(mi)
		var mk := material_key(mat)
		_warmed_keys[mk] = true
		RuntimeCache.record_warmed_key(mk)
	_cursor = end
	if _cursor - _last_checkpoint >= CHECKPOINT_INTERVAL:
		_last_checkpoint = _cursor
		RuntimeCache.save()
	_wait_frames = 2 if frame_span_usec > 24000 else 1
	progress_changed.emit(_cursor, _queue.size())
