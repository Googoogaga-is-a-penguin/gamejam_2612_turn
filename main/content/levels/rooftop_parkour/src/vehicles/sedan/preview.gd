extends Node3D
## Standalone review stage for the hover sedan.
##
## Point Godot at this scene directly and it will
##   * build a dark rain-night stage (wet floor + neon rim lights),
##   * frame the car from 3/4 front, side, rear and below the nozzles,
##   * write 1600x900 PNGs to /tmp/opencode/rooftop/renders/vehicles/sedan/,
##   * print dimensions / triangle count for the report.
## Pass `--sedan-hold` after `--` to keep the window open for manual orbit.

const Mats = preload("res://rooftop_parkour/src/vehicles/sedan/sedan_materials.gd")
const OUT_DIR := "/tmp/opencode/rooftop/renders/vehicles/sedan"
const SIZE := Vector2i(1600, 900)

@onready var car: Node3D = $Sedan
@onready var cam: Camera3D = $Camera3D

var _hold := false


func _ready() -> void:
	_hold = OS.get_environment("SEDAN_PREVIEW_HOLD") == "1"
	_force_window()
	_build_stage()
	car.set_engine(0.62)
	if _hold:
		_apply_shot(0)
		return
	_capture.call_deferred()


func _enforce_window() -> void:
	# The host project may boot fullscreen at 1920x1080; re-apply over several
	# frames so the review PNGs are exactly 1600x900.
	var win := get_window()
	win.mode = Window.MODE_WINDOWED
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.content_scale_size = SIZE
	for i in 6:
		await get_tree().process_frame
		DisplayServer.window_set_size(SIZE)
		win.size = SIZE
	print("[sedan-preview] window=%s viewport=%s" % [
		str(win.size), str(get_viewport().get_visible_rect().size)])


func _force_window() -> void:
	var win := get_window()
	win.mode = Window.MODE_WINDOWED
	win.size = SIZE
	win.position = Vector2i(60, 40)
	_enforce_window.call_deferred()


func _build_stage() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var skym := ProceduralSkyMaterial.new()
	skym.sky_top_color = Color(0.010, 0.016, 0.034)
	skym.sky_horizon_color = Color(0.070, 0.090, 0.130)
	skym.ground_bottom_color = Color(0.006, 0.008, 0.012)
	skym.ground_horizon_color = Color(0.035, 0.046, 0.066)
	skym.sky_energy_multiplier = 1.0
	skym.sun_angle_max = 30.0
	sky.sky_material = skym
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.18
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssr_enabled = true
	env.ssr_max_steps = 56
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssao_enabled = true
	env.ssao_intensity = 1.8
	env.ssao_radius = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.028, 0.045, 0.070)
	env.fog_light_energy = 0.65
	env.fog_density = 0.010
	env.fog_sky_affect = 0.5
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05
	we.environment = env
	add_child(we)

	# wet asphalt stage
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "WetFloor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	floor_mi.mesh = plane
	floor_mi.material_override = Mats.make("stage", {
		"asphalt_color": Color("05070b"),
		"puddle_color": Color("010203"),
		"neon_tint": Color("4a6f9a"),
		"roughness_base": 0.44,
		"wetness": 0.92,
	})
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)

	# key / rim / neon rig
	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	key.light_color = Color(0.60, 0.72, 0.95)
	key.light_energy = 2.1
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 40.0
	add_child(key)

	var warm := SpotLight3D.new()
	warm.name = "WarmSpot"
	warm.position = Vector3(4.2, 9.5, 5.2)
	add_child(warm)
	warm.look_at(Vector3(0.0, 2.2, 0.0))
	warm.light_color = Color(1.0, 0.80, 0.58)
	warm.light_energy = 15.0
	warm.spot_range = 22.0
	warm.spot_angle = 38.0
	warm.spot_attenuation = 1.3
	warm.shadow_enabled = false

	_add_omni("NeonMagenta", Vector3(-5.6, 3.0, -4.2), Color(1.0, 0.12, 0.55), 6.5, 16.0)
	_add_omni("NeonCyan", Vector3(5.8, 2.4, 2.6), Color(0.10, 0.72, 1.0), 7.0, 16.0)
	_add_omni("NeonBlue", Vector3(-3.2, 1.2, 5.4), Color(0.18, 0.30, 1.0), 5.0, 12.0)
	_add_omni("CoolFill", Vector3(-6.2, 3.6, -1.8), Color(0.55, 0.75, 1.0), 5.5, 14.0)

	# neon tubes for reflections / background interest
	_add_bar(Vector3(-6.4, 1.15, 5.8), Vector3(0.09, 0.09, 5.2), Color(1.0, 0.12, 0.50), 7.0)
	_add_bar(Vector3(7.0, 2.35, -3.8), Vector3(0.09, 0.09, 4.4), Color(0.15, 0.75, 1.0), 6.0)
	_add_bar(Vector3(-2.0, 4.4, 8.6), Vector3(3.6, 0.08, 0.08), Color(0.55, 0.30, 1.0), 4.0)

	# far silhouettes to give the reflections something to bite into
	for i in 7:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var h := 6.0 + 5.5 * float(i % 3)
		bm.size = Vector3(3.2, h, 2.6)
		b.mesh = bm
		b.position = Vector3(-18.0 + 6.2 * float(i), h * 0.5, 14.0 + 3.0 * float(i % 2))
		var mm := Mats.make("metal", {
			"tint": Color("10141a"),
			"tint_alt": Color("070a0e"),
			"roughness_base": 0.55,
			"brushed_strength": 0.15,
			"grime_strength": 0.3,
		})
		b.material_override = mm
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(b)


func _add_rain() -> void:
	var rain := CPUParticles3D.new()
	rain.name = "Rain"
	rain.amount = 520
	rain.lifetime = 1.5
	rain.preprocess = 1.2
	rain.local_coords = false
	rain.position = Vector3(0.0, 10.0, 0.0)
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(11.0, 3.0, 11.0)
	rain.direction = Vector3(0.0, -1.0, 0.0)
	rain.spread = 4.0
	rain.gravity = Vector3(0.0, -4.0, 0.0)
	rain.initial_velocity_min = 8.0
	rain.initial_velocity_max = 11.0
	rain.scale_amount_min = 0.7
	rain.scale_amount_max = 1.5
	var qm := QuadMesh.new()
	qm.size = Vector2(0.018, 0.55)
	qm.material = ShaderMaterial.new()
	var sm := qm.material as ShaderMaterial
	sm.shader = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_rain.gdshader")
	rain.mesh = qm
	rain.particle_flag_align_y = true
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rain)


func _add_omni(n: String, p: Vector3, c: Color, energy: float, rng: float) -> void:
	var l := OmniLight3D.new()
	l.name = n
	l.position = p
	l.light_color = c
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	add_child(l)


func _add_bar(p: Vector3, size: Vector3, c: Color, energy: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = p
	mi.material_override = Mats.make("light", {
		"tint": c,
		"core_tint": c.lerp(Color.WHITE, 0.55),
		"energy": energy,
		"segments": 1.0,
		"stripe_mix": 0.0,
		"hot_spot": 0.0,
		"lens_vignette": 0.0,
	})
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _shots() -> Array:
	var c := car.position
	return [
		{"name": "front34", "pos": c + Vector3(-7.4, 2.2, -8.6), "target": c + Vector3(0.0, -0.95, -0.10), "fov": 38.0},
		{"name": "side", "pos": c + Vector3(9.8, 0.45, 0.35), "target": c + Vector3(0.0, -0.80, 0.0), "fov": 36.0},
		{"name": "rear34", "pos": c + Vector3(6.4, 2.1, 7.6), "target": c + Vector3(0.0, -0.80, 0.30), "fov": 38.0},
		{"name": "bottom", "pos": c + Vector3(0.4, -2.55, -8.7), "target": c + Vector3(0.0, -1.10, 0.25), "fov": 50.0},
		{"name": "thruster_detail", "pos": c + Vector3(4.2, -0.10, -3.6), "target": c + Vector3(1.12, -1.80, -1.95), "fov": 40.0},
	]


func _apply_shot(i: int) -> void:
	var s: Dictionary = _shots()[i]
	cam.global_position = s["pos"]
	cam.fov = float(s["fov"])
	cam.look_at(s["target"], Vector3.UP)
	cam.current = true


func _capture() -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.9).timeout
	var dir := OUT_DIR
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK and err != ERR_ALREADY_EXISTS:
		push_error("cannot create %s: %s" % [dir, error_string(err)])
		get_tree().quit.call(1)
		return
	await RenderingServer.frame_post_draw
	var shots := _shots()
	var report := []
	for i in shots.size():
		var s: Dictionary = shots[i]
		_apply_shot(i)
		await get_tree().create_timer(0.22).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img == null or img.is_empty():
			push_error("empty viewport for shot " + String(s["name"]))
			get_tree().quit.call(1)
			return
		if img.get_width() != SIZE.x or img.get_height() != SIZE.y:
			print("[sedan-preview] WARN capture %s, resampling to %s" % [
				str(img.get_size()), str(SIZE)])
			img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		var path := dir.path_join(String(s["name"]) + ".png")
		img.save_png(path)
		report.append("%s %dx%d" % [path, img.get_width(), img.get_height()])
		print("[sedan-preview] wrote %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	# interface check shots: full burn, then far LOD
	car.set_engine(1.0)
	await get_tree().create_timer(0.35).timeout
	_apply_shot(0)
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join("engine_full.png"))
	car.set_lod(1)
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join("lod1.png"))
	car.set_lod(0)
	car.set_engine(0.62)
	report.append(dir.path_join("engine_full.png"))
	report.append(dir.path_join("lod1.png"))
	print("[sedan-preview] body_triangles=%d" % car.get_triangle_count())
	var drawn := _drawn_triangles()
	print("[sedan-preview] drawn_triangles=%d" % drawn)
	var bounds := _local_bounds()
	print("[sedan-preview] local bounds min=%s max=%s size=%s" % [
		str(bounds.position), str(bounds.position + bounds.size), str(bounds.size)])
	_write_report(report, bounds)
	print("[sedan-preview] done")
	get_tree().quit.call(0)


func _drawn_triangles() -> int:
	var total := 0
	for n in car.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.visible:
			continue
		for si in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(si)
			var idx = arrays[Mesh.ARRAY_INDEX]
			if idx is PackedInt32Array and idx.size() > 0:
				total += idx.size() / 3
			else:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


func _local_bounds() -> AABB:
	var out := AABB()
	var first := true
	_add_rain()
	for n in car.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if mi.name.begins_with("Flame_") or mi.name.begins_with("ThroatGlow_"):
			continue
		if mi.get_parent() != null and String(mi.get_parent().name) == "Detail":
			continue
		var xf: Transform3D = car.global_transform.affine_inverse() * mi.global_transform
		var box: AABB = xf * mi.get_aabb()
		if first:
			out = box
			first = false
		else:
			out = out.merge(box)
	return out


func _write_report(files: Array, bounds: AABB) -> void:
	var f := FileAccess.open(OUT_DIR.path_join("preview_measure.txt"), FileAccess.WRITE)
	if f == null:
		return
	f.store_line("vehicle_kind=%s" % car.get("vehicle_kind"))
	f.store_line("length_m=%.3f width_m=%.3f height_m=%.3f" % [
		bounds.size.z, bounds.size.x, -bounds.position.y])
	f.store_line("deck_size_m=%s" % str(car.get("deck_size_m")))
	f.store_line("cruise_speed_mps=%.2f" % float(car.get("cruise_speed_mps")))
	f.store_line("triangles_body=%d" % car.get_triangle_count())
	f.store_line("triangles_drawn=%d" % _drawn_triangles())
	f.store_line("bounds_min=%s bounds_max=%s" % [str(bounds.position), str(bounds.position + bounds.size)])
	for p in files:
		f.store_line("png=%s" % p)
	f.close()
