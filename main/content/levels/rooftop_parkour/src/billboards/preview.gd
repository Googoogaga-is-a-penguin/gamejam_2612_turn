extends Node3D
## preview.gd — billboard art preview / capture harness.
##
## Scene: three billboards of different sizes and angles mounted on a rain-soaked
## upper-city facade.  Run with:
##   DISPLAY=:10 godot --path main \
##     res://runtime/levels/rooftop_parkour/billboards/preview.tscn -- \
##     --rooftop-preview --preview-out=/tmp/opencode/rooftop/renders/billboards
##
## Writes 1600x900 PNGs + manifest.json.  The scene is still playable/inspectable
## when the flag is absent (no capture, no quit).

const Atlas = preload("res://rooftop_parkour/src/billboards/poster_atlas.gd")
const LIB = preload("res://rooftop_parkour/src/billboards/billboard_library.gd")
const SKY_SHADER = preload("res://rooftop_parkour/src/billboards/preview_sky.gdshader")
const FACADE_SHADER = preload("res://rooftop_parkour/src/billboards/preview_facade.gdshader")
const GROUND_SHADER = preload("res://rooftop_parkour/src/billboards/preview_ground.gdshader")

const U := 1.0 / 0.547  # metres -> world units

var _args := {}
var _capture := false
var _out_dir := "/tmp/opencode/rooftop/renders/billboards"
var _size := Vector2i(1600, 900)
var _cam: Camera3D
var _rain: GPUParticles3D
var _shots: Array = []
var _started := 0


func _ready() -> void:
	_started = Time.get_ticks_msec()
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	_capture = _args.has("rooftop-preview")
	_out_dir = String(_args.get("preview-out", _out_dir))
	_size = _parse_size(String(_args.get("preview-size", "1600x900")))

	_build_world()
	LIB.setup_atlas()

	if _capture:
		_capture_all.call_deferred()


func _parse_size(text: String) -> Vector2i:
	var parts := text.to_lower().split("x", false, 1)
	if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		return Vector2i(int(parts[0]), int(parts[1]))
	return Vector2i(1600, 900)


# ------------------------------------------------------------------- world

func _build_world() -> void:
	var we := WorldEnvironment.new()
	we.name = "PreviewEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.75
	env.glow_strength = 1.05
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color("#1a2433")
	env.fog_light_energy = 0.8
	env.fog_density = 0.0022
	env.fog_sky_affect = 0.55
	env.ssao_enabled = true
	env.ssao_radius = 2.4 * U
	env.ssao_intensity = 1.4
	env.ssr_enabled = true
	env.ssr_max_steps = 36
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.6
	we.environment = env
	add_child(we)

	# moonlight
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.rotation_degrees = Vector3(-38.0, 28.0, 0.0)
	moon.light_color = Color("#9fb6d8")
	moon.light_energy = 0.22
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 900.0
	add_child(moon)

	# city bounce: two wide coloured fills so the facade is not pitch black
	_fill(Vector3(-260.0, 60.0, 180.0) * U, Color("#2e6f9e"), 3.2, 340.0)
	_fill(Vector3(300.0, 40.0, 140.0) * U, Color("#8a2f5e"), 2.4, 300.0)
	_fill(Vector3(40.0, 120.0, 330.0) * U, Color("#c98a4a"), 1.2, 260.0)

	# maintenance work lights in the gap behind the billboards (reveal the truss)
	_fill(Vector3(-104.0, 42.0, -6.0), Color("#9ec4e4"), 14.0, 55.0)
	_fill(Vector3(-64.0, 58.0, -6.0), Color("#9ec4e4"), 10.0, 48.0)
	_fill(Vector3(96.0, 52.0, -6.0), Color("#9ec4e4"), 8.0, 38.0)

	# wet ground
	var ground := MeshInstance3D.new()
	ground.name = "WetGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(2400.0, 2400.0) * U
	ground.mesh = plane
	var gmat := ShaderMaterial.new()
	gmat.shader = GROUND_SHADER
	ground.material_override = gmat
	ground.position = Vector3(0.0, 0.0, 0.0)
	add_child(ground)

	# tower the billboards are mounted on (front face at z = -14 m)
	_wall(Vector3(0.0, 95.0, -34.0), Vector3(268.0, 190.0, 40.0), 0)
	# neighbouring towers at different depths give the canyon depth
	_wall(Vector3(-248.0, 128.0, -86.0), Vector3(122.0, 256.0, 64.0), 1)
	_wall(Vector3(256.0, 112.0, -72.0), Vector3(142.0, 224.0, 72.0), 2)
	_wall(Vector3(-398.0, 82.0, 24.0), Vector3(92.0, 164.0, 92.0), 3)
	_wall(Vector3(432.0, 72.0, 46.0), Vector3(104.0, 144.0, 84.0), 1)
	_wall(Vector3(128.0, 150.0, -168.0), Vector3(96.0, 300.0, 80.0), 2)
	# far skyline blocks
	var rng := RandomNumberGenerator.new()
	rng.seed = 20871130
	for i in 22:
		var bw := rng.randf_range(40.0, 110.0)
		var bh := rng.randf_range(80.0, 340.0)
		var bx := rng.randf_range(-900.0, 900.0)
		var bz := rng.randf_range(-420.0, -180.0)
		_wall(Vector3(bx, bh * 0.5, bz), Vector3(bw, bh, rng.randf_range(50.0, 110.0)), i % 4)

	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.near = 0.15 * U
	_cam.far = 4500.0 * U
	_cam.fov = 50.0
	add_child(_cam)
	_cam.current = true

	_build_rain()


func _fill(pos: Vector3, col: Color, energy: float, range_m: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = pos
	lamp.light_color = col
	lamp.light_energy = energy
	lamp.omni_range = range_m * U
	lamp.omni_attenuation = 1.2
	lamp.shadow_enabled = false
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = range_m * 2.4 * U
	lamp.distance_fade_length = range_m * 1.2 * U
	add_child(lamp)


func _wall(center_m: Vector3, size_m: Vector3, variant: int) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Facade"
	var box := BoxMesh.new()
	box.size = size_m * U
	mi.mesh = box
	var mat := ShaderMaterial.new()
	mat.shader = FACADE_SHADER
	mat.set_shader_parameter("variant", float(variant))
	mat.set_shader_parameter("seed", float(variant) * 3.7)
	mi.material_override = mat
	mi.position = center_m * U
	add_child(mi)


func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 3500
	_rain.lifetime = 1.6
	_rain.preprocess = 1.0
	_rain.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD
	_rain.visibility_aabb = AABB(Vector3(-160, -120, -160) * U, Vector3(320, 240, 320) * U)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.035, 1.05) * U
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.62, 0.74, 0.9, 0.20)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	mat.disable_receive_shadows = true
	mesh.material = mat
	_rain.draw_pass_1 = mesh
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.06, -1.0, 0.02)
	pm.spread = 4.0
	pm.initial_velocity_min = 26.0 * U
	pm.initial_velocity_max = 40.0 * U
	pm.gravity = Vector3(0.0, -12.0, 0.0) * U
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(110.0, 60.0, 110.0) * U
	pm.scale_min = 0.7
	pm.scale_max = 1.4
	_rain.process_material = pm
	_rain.emitting = true
	add_child(_rain)


# ------------------------------------------------------------------ capture

const SHOTS := [
	{"name": "01_front_wanted", "pos": Vector3(-70, 48.5, 108), "target": Vector3(-70, 48, 0), "fov": 34.0},
	{"name": "02_oblique_three", "pos": Vector3(26, 32, 128), "target": Vector3(-16, 44, 0), "fov": 64.0},
	{"name": "03_night_wide", "pos": Vector3(62, 8, 152), "target": Vector3(-26, 56, -2), "fov": 56.0},
	{"name": "04_poster_closeup", "pos": Vector3(98, 60.5, 42), "target": Vector3(98, 60, 0), "fov": 28.0},
	{"name": "05_frame_detail", "pos": Vector3(-26, 21, 33), "target": Vector3(-64, 34, -3.0), "fov": 54.0},
	{"name": "06_side_angle", "pos": Vector3(-158, 26, 26), "target": Vector3(-66, 45, -1.0), "fov": 52.0},
	{"name": "07_wanted_closeup", "pos": Vector3(-70, 47.5, 78), "target": Vector3(-70, 48, 0), "fov": 30.0},
]


func _capture_all() -> void:
	print("[billboards] preview capture -> %s (%dx%d)" % [_out_dir, _size.x, _size.y])
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var win := get_window()
	if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
	win.size = _size
	var dir_err := DirAccess.make_dir_recursive_absolute(_out_dir)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		push_error("cannot create %s" % _out_dir)
		get_tree().quit(1)
		return

	await Atlas.wait_atlas()
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var manifest := {"tool": "billboard_preview", "size": [_size.x, _size.y], "shots": []}
	for shot in SHOTS:
		var ok := await _shoot(shot, manifest)
		if not ok:
			get_tree().quit(1)
			return
	_rain.emitting = false
	var f := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(manifest, "  ") + "\n")
		f.close()
	print("[billboards] %d shots in %.2fs -> %s" % [
		SHOTS.size(), (Time.get_ticks_msec() - _started) / 1000.0, _out_dir])
	get_tree().quit(0)


func _shoot(shot: Dictionary, manifest: Dictionary) -> bool:
	var pos: Vector3 = (shot["pos"] as Vector3) * U
	var target: Vector3 = (shot["target"] as Vector3) * U
	_cam.fov = float(shot["fov"])
	_cam.global_position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.current = true
	_rain.global_position = pos
	for i in 3:
		await get_tree().process_frame
	# short frame-time sample so the manifest is not polluted by the readback hitch
	var dts: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 9:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dts.append(float(now - last) / 1000.0)
		last = now
	dts.sort()
	var frame_ms: float = dts[dts.size() / 2]
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("empty viewport image for %s" % shot["name"])
		return false
	if img.get_size() != _size:
		push_error("unexpected viewport size %s (expected %s)" % [img.get_size(), _size])
		return false
	var path := _out_dir.path_join(String(shot["name"]) + ".png")
	var err := img.save_png(path)
	if err != OK:
		push_error("save_png failed: %s" % error_string(err))
		return false
	manifest["shots"].append({
		"name": shot["name"], "file": path,
		"position_m": [shot["pos"].x, shot["pos"].y, shot["pos"].z],
		"target_m": [shot["target"].x, shot["target"].y, shot["target"].z],
		"fov": shot["fov"], "pixels": [img.get_width(), img.get_height()],
		"frame_ms_median": snappedf(frame_ms, 0.01),
		"fps_median": snappedf(1000.0 / maxf(frame_ms, 0.01), 0.1),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0, 0.1),
	})
	print("[billboards] shot %s -> %s" % [shot["name"], path])
	return true
