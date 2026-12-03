extends SceneTree
## Dev-only: build a real 250 m-chunk block from city_lots + lower_archetypes
## and render one still.  This bypasses the streaming governor and the capture
## harness, so it is useful while those are being edited.
##
##   DISPLAY=:10 godot --path main --script res://tools/rooftop_dev/lower/block_capture.gd

const U := 1.0 / 0.547


func _initialize() -> void:
	var win := Vector2i(1600, 900)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(win)
	get_root().size = win
	var root := Node3D.new()
	get_root().add_child(root)
	var Lots = load("res://runtime/levels/rooftop_parkour/city/city_lots.gd")
	var Merge = load("res://runtime/levels/rooftop_parkour/city/city_merge.gd")
	var Materials = load("res://runtime/levels/rooftop_parkour/city/city_materials.gd")
	var Lower = load("res://runtime/levels/rooftop_parkour/city/lower/lower_archetypes.gd")
	var mats: Dictionary = Materials.materials()
	var shared: Material = Materials.shared_material()

	var total_lots := 0
	var total_tris := 0
	for cz in [6, 7]:
		for cx in [6, 7]:
			var plan = Lots.plan_chunk(cx, cz, 1)
			if not plan.get("keep", false):
				continue
			var parts: Array = []
			for lot in plan["lots"]:
				var res = Lower.build_lot(lot, 1, mats)
				parts.append_array(res.get("parts", []))
				total_lots += 1
			var merged = Merge.merge(parts, Lots.chunk_origin(cx, cz), shared, 0, 0.37)
			if merged.get("mesh") != null:
				var mi := MeshInstance3D.new()
				mi.mesh = merged["mesh"]
				mi.position = Lots.chunk_origin(cx, cz) * U
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(mi)
				total_tris += int(merged["tris"])
	print("[block] lots=", total_lots, " tris=", total_tris)

	# wet ground slab
	var plane := PlaneMesh.new()
	plane.size = Vector2(1400, 1400)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.030, 0.036, 0.045)
	gm.roughness = 0.22
	gm.metallic = 0.55
	ground.material_override = gm
	ground.position = Vector3(-200, -0.04, 1800)
	root.add_child(ground)

	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 12000.0
	cam.fov = float(_env("FOV", "70"))
	cam.position = _vec(_env("CAM", "-640,110,2925"))
	root.add_child(cam)
	cam.current = true
	_target = _vec(_env("TARGET", "-457,73,3382"))

	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.030, 0.040, 0.070)
	sky_mat.sky_horizon_color = Color(0.105, 0.115, 0.150)
	sky_mat.sky_curve = 0.14
	sky_mat.ground_bottom_color = Color(0.012, 0.014, 0.020)
	sky_mat.ground_horizon_color = Color(0.045, 0.048, 0.062)
	sky_mat.ground_curve = 0.12
	sky_mat.sky_energy_multiplier = 1.25
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.35
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.030, 0.038, 0.055)
	env.fog_light_energy = 0.55
	env.fog_density = 0.25
	env.fog_depth_begin = 180.0
	env.fog_depth_end = 1200.0
	env.fog_sky_affect = 0.0
	we.environment = env
	root.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_color = Color(0.86, 0.91, 1.0)
	key.light_energy = 1.6
	key.rotation_degrees = Vector3(-48, -35, 0)
	key.shadow_enabled = true
	key.shadow_bias = 0.02
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.62, 0.40, 0.92)
	rim.light_energy = 0.85
	rim.rotation_degrees = Vector3(-18, 158, 0)
	root.add_child(rim)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-400, 90, 3200)
	fill.light_color = Color(1.0, 0.62, 0.42)
	fill.light_energy = 3.0
	fill.omni_range = 900.0
	root.add_child(fill)

	_shoot.call_deferred(cam)


var _target := Vector3.ZERO


func _shoot(cam: Camera3D) -> void:
	for i in 3:
		await process_frame
	cam.look_at(_target, Vector3.UP)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	var path := _env("OUT", "/tmp/opencode/rooftop/renders/city_lower/block.png")
	img.save_png(path)
	print("[block] saved ", path, " ", img.get_size())
	quit()


func _env(k: String, def: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else def


func _vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
