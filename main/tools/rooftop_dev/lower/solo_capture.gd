extends SceneTree
## Standalone stills for lower-city archetypes, independent of the capture
## harness.  Run with DISPLAY=:10 (NOT headless).
##
##   STYLE=1 HEIGHT=62 CAM=34,14,34 TARGET=0,12,0 FOV=55 OUT=/tmp/x.png \
##   DISPLAY=:10 godot --path main --script res://tools/rooftop_dev/lower/solo_capture.gd

const U := 1.0 / 0.547


func _initialize() -> void:
	var style := int(_env("STYLE", "0"))
	var height := float(_env("HEIGHT", "62"))
	var w := float(_env("W", "0"))
	var d := float(_env("D", "0"))
	var specs := [[44.0, 18.0], [15.0, 26.0], [38.0, 34.0], [58.0, 46.0], [26.0, 30.0], [34.0, 26.0]]
	var fp: Array = specs[style % 6]
	if w <= 0.0:
		w = float(fp[0])
	if d <= 0.0:
		d = float(fp[1])
	var win_size := Vector2i(int(_env("WIDTH", "1600")), int(_env("HEIGHT_PX", "900")))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(win_size)
	get_root().size = win_size
	var root := Node3D.new()
	root.name = "SoloRoot"
	get_root().add_child(root)

	var A = load("res://runtime/levels/rooftop_parkour/city/lower/lower_archetypes.gd")
	var Materials = load("res://runtime/levels/rooftop_parkour/city/city_materials.gd")
	var mats: Dictionary = Materials.materials()
	var lot := {"center": Vector3.ZERO, "footprint": Vector2(w, d), "height": height,
		"seed": int(_env("SEED", "1001")), "zone": "lower", "style": style}
	var res = A.build_lot(lot, 1, mats)
	print("[solo] ", res.get("archetype"), " tris=", res.get("tris"))
	for p in res.get("parts", []):
		var mi := MeshInstance3D.new()
		mi.mesh = p["mesh"]
		mi.transform = p["xf"]
		mi.material_override = mats.get(p["mat"], mats["concrete"])
		root.add_child(mi)

	# ground
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = mats["ground_wet"]
	ground.position = Vector3(0, -0.03, 0)
	root.add_child(ground)

	# camera
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 8000.0
	cam.fov = float(_env("FOV", "55"))
	cam.position = _vec(_env("CAM", "0,22,46"))
	root.add_child(cam)
	cam.current = true
	_target = _vec(_env("TARGET", "0,12,0"))
	var box := AABB()
	for c in root.get_children():
		if c is MeshInstance3D and c.mesh != null and c != ground:
			box = box.merge(c.transform * c.mesh.get_aabb())
	print("[solo] aabb=", box, " size=", box.size)

	# environment (same recipe as the harness preview path)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.030, 0.040, 0.070)
	sky_mat.sky_horizon_color = Color(0.105, 0.115, 0.150)
	sky_mat.sky_curve = 0.14
	sky_mat.ground_bottom_color = Color(0.012, 0.014, 0.020)
	sky_mat.ground_horizon_color = Color(0.045, 0.048, 0.062)
	sky_mat.ground_curve = 0.12
	sky_mat.sun_angle_max = 8.0
	sky_mat.sun_curve = 0.10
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
	env.fog_density = 0.35
	env.fog_depth_begin = 80.0
	env.fog_depth_end = 600.0
	env.fog_sky_affect = 0.0
	we.environment = env
	root.add_child(we)

	# key / rim / fill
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
	var radius := maxf(height, maxf(w, d)) * 0.7
	fill.position = Vector3(0.2, 0.35, 0.9) * radius * 2.2
	fill.light_color = Color(1.0, 0.62, 0.42)
	fill.light_energy = 3.0
	fill.omni_range = radius * 12.0
	root.add_child(fill)

	_shoot.call_deferred(root, cam)


var _target := Vector3.ZERO


func _shoot(root: Node3D, cam: Camera3D) -> void:
	for i in 3:
		await process_frame
	cam.look_at(_target, Vector3.UP)
	print("[solo] cam=", cam.global_position, " fwd=", -cam.global_transform.basis.z)
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	var path := _env("OUT", "/tmp/opencode/rooftop/renders/city_lower/solo.png")
	img.save_png(path)
	print("[solo] saved ", path, " ", img.get_size())
	quit()


func _env(k: String, def: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else def


func _vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
