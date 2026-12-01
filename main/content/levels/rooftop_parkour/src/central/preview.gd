extends Node3D
## Standalone preview / capture scene for the central tower module.
##
## Run from the built game project:
##   DISPLAY=:10 godot --path main res://runtime/levels/rooftop_parkour/central/preview.tscn \
##       -- --central-capture --central-out=/tmp/opencode/rooftop/renders/central
##
## Without --central-capture it simply shows the far view so the module can be
## inspected interactively.

const U := 1.0 / 0.547
const TOWER := Vector3(0.0, 0.0, 5450.0)

@export var central_scene: PackedScene

var _args := {}
var _cam: Camera3D
var _central: Node
var _size := Vector2i(1600, 900)
var _out_dir := "/tmp/opencode/rooftop/renders/central"
var _manifest := {"tool": "central_preview", "shots": []}
var _last_ms := 0.0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""


func _ready() -> void:
	var shader_base := String(get_script().resource_path).get_base_dir()
	_setup_environment(shader_base)
	if central_scene == null:
		central_scene = load(shader_base.path_join("central_root.tscn"))
	_central = central_scene.instantiate()
	add_child(_central)
	_central.setup({})
	if _args.has("central-hide-clouds"):
		for n in _central.find_children("Cloud*", "", true, false):
			if n is Node3D:
				(n as Node3D).visible = false
	if _args.has("central-hide-layer"):
		var hide := String(_args["central-hide-layer"]).split(",", false)
		for hs in hide:
			var ln := _central.find_child("CloudLayer%d" % int(hs), true, false)
			if ln is Node3D:
				(ln as Node3D).visible = false
	if _args.has("central-hide-puffs"):
		var pn := _central.find_child("CloudPuffs", true, false)
		if pn is Node3D:
			(pn as Node3D).visible = false
	if _args.has("central-hide-tower"):
		for n in _central.find_children("Tower*", "", true, false):
			if n is Node3D:
				(n as Node3D).visible = false
	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.near = 0.2
	_cam.far = 40000.0
	_cam.fov = 40.0
	add_child(_cam)
	_cam.current = true
	_apply_shot(_shots()[0])
	_manifest["started_at"] = Time.get_datetime_string_from_system(true)
	if _args.has("central-out"):
		_out_dir = String(_args["central-out"])
	if _args.has("central-size"):
		var parts := String(_args["central-size"]).to_lower().split("x", false, 1)
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			_size = Vector2i(int(parts[0]), int(parts[1]))
	if _args.has("central-capture"):
		_capture.call_deferred()


func _setup_environment(shader_base: String) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(shader_base.path_join("sky_preview.gdshader"))
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.030, 0.042, 0.064)
	env.fog_light_energy = 0.55
	env.fog_density = 0.00017
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.15
	env.glow_enabled = true
	env.glow_intensity = 0.85
	env.glow_strength = 1.0
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.glow_hdr_scale = 1.4
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.07
	env.adjustment_saturation = 1.10
	env.adjustment_brightness = 1.0
	env.ssao_enabled = false
	env.ssr_enabled = false
	env.sdfgi_enabled = false
	env.volumetric_fog_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.62, 0.72, 0.95)
	moon.light_energy = 2.2
	moon.light_specular = 0.45
	moon.shadow_enabled = false
	add_child(moon)
	# light travel direction: down + toward +Z (lights the south facade)
	moon.global_transform = Transform3D(
		Basis.looking_at(Vector3(0.22, -0.66, 0.72).normalized(), Vector3.UP), Vector3.ZERO)

	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.light_color = Color(0.50, 0.66, 0.95)
	fill.light_energy = 0.55
	fill.light_specular = 0.2
	fill.shadow_enabled = false
	add_child(fill)
	fill.global_transform = Transform3D(
		Basis.looking_at(Vector3(-0.62, -0.45, 0.48).normalized(), Vector3.UP), Vector3.ZERO)

	var bounce := DirectionalLight3D.new()
	bounce.name = "CityBounce"
	bounce.light_color = Color(1.0, 0.56, 0.32)
	bounce.light_energy = 0.38
	bounce.light_specular = 0.2
	bounce.shadow_enabled = false
	add_child(bounce)
	bounce.global_transform = Transform3D(
		Basis.looking_at(Vector3(-0.25, 0.86, -0.35).normalized(), Vector3.FORWARD), Vector3.ZERO)


func _shots() -> Array:
	return [
		{"name": "01_far_1km", "position": TOWER + Vector3(620.0, 445.0, -780.0),
			"target": TOWER + Vector3(0.0, 390.0, 0.0), "fov": 40.0},
		{"name": "02_tower_300m", "position": TOWER + Vector3(165.0, 428.0, -286.0),
			"target": TOWER + Vector3(0.0, 520.0, 0.0), "fov": 55.0},
		{"name": "03_cloud_in", "position": TOWER + Vector3(95.0, 330.0, -235.0),
			"target": TOWER + Vector3(0.0, 412.0, 0.0), "fov": 64.0},
		{"name": "04_cloud_out", "position": TOWER + Vector3(180.0, 404.0, -300.0),
			"target": TOWER + Vector3(0.0, 520.0, 0.0), "fov": 70.0},
		{"name": "05_platform_close", "position": TOWER + Vector3(16.0, 662.1, -18.0),
			"target": TOWER + Vector3(-4.0, 660.8, 10.0), "fov": 62.0},
		{"name": "06_platform_wide", "position": TOWER + Vector3(72.0, 700.0, -84.0),
			"target": TOWER + Vector3(0.0, 656.0, 0.0), "fov": 50.0},
		{"name": "07_platform_top", "position": TOWER + Vector3(0.0, 738.0, -42.0),
			"target": TOWER + Vector3(0.0, 660.0, 4.0), "fov": 55.0},
	]


func _apply_shot(s: Dictionary) -> void:
	_cam.fov = float(s["fov"])
	_cam.global_position = (s["position"] as Vector3) * U
	_cam.look_at((s["target"] as Vector3) * U, Vector3.UP)


func _capture() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("[central] headless cannot capture")
		get_tree().quit(2)
		return
	var win := get_window()
	if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	win.size = _size
	win.position = Vector2i(80, 60)
	for i in 16:
		await get_tree().process_frame
		if win.size == _size:
			break
		win.size = _size
	get_viewport().msaa_3d = Viewport.MSAA_2X
	DirAccess.make_dir_recursive_absolute(_out_dir)
	# let shaders compile / textures upload
	for i in 12:
		await get_tree().process_frame
	var shots := _shots()
	if _args.has("central-only"):
		var only := String(_args["central-only"])
		var filtered: Array = []
		for s in shots:
			if String(s["name"]) == only or String(s["name"]).begins_with(only):
				filtered.append(s)
		if not filtered.is_empty():
			shots = filtered
	for s in shots:
		_apply_shot(s)
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var ms := await _sample_ms(12)
		_apply_shot(s)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := _out_dir.path_join(String(s["name"]) + ".png")
		var err := img.save_png(path)
		var entry := {
			"name": String(s["name"]),
			"file": path,
			"position": _v3(s["position"] as Vector3),
			"target": _v3(s["target"] as Vector3),
			"fov": float(s["fov"]),
			"pixels": [img.get_width(), img.get_height()],
			"frame_ms": snappedf(ms, 0.01),
			"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
			"ts": Time.get_datetime_string_from_system(true),
		}
		_manifest["shots"].append(entry)
		print("[central] %s -> %s (%dx%d, %.1f ms, dc=%d, prim=%d) err=%d" % [
			s["name"], path, img.get_width(), img.get_height(), ms,
			entry["draw_calls"], entry["primitives"], err])
	_manifest["finished_at"] = Time.get_datetime_string_from_system(true)
	var f := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_manifest, "  ") + "\n")
		f.close()
	get_tree().quit(0)


func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _sample_ms(frames: int) -> float:
	var dts: Array = []
	var last := Time.get_ticks_usec()
	for i in frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000.0
		last = now
		if dt > 0.01:
			dts.append(dt)
	if dts.is_empty():
		return 0.0
	dts.sort()
	return float(dts[dts.size() / 2])
