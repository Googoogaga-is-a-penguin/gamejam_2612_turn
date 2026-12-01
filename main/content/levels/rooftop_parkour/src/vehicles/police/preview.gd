extends Node3D
## Standalone preview / still-capture scene for the police interceptor.
##
## Run directly from the built project (no harness required):
##   DISPLAY=:10 godot --path main <built level>/vehicles/police/preview.tscn \
##       --resolution 1600x900 -- --no-mouse-capture
## (prepare_game prints the final res:// path; all source references are
##  relocated together with the rest of the vehicle folder)
##
## It builds a rainy rooftop set (wet slab, parapet neon, rain particles),
## instantiates police.tscn, renders five stills plus one blue-alert still into
## /tmp/opencode/rooftop/renders/vehicles/police and quits.
## If the capture harness grows a --rooftop-preview mode it can simply load this
## scene; the same code path runs.

const POLICE_SCENE = preload("res://rooftop_parkour/src/vehicles/police/police.tscn")
const SH_GROUND = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_stage.gdshader")
const SH_RAIN = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_rain.gdshader")
const SH_LAMP = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
const SH_METAL = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_metal.gdshader")
const TEXGEN = preload("res://rooftop_parkour/src/vehicles/police/gfx/texgen.gd")

const OUT_DIR := "/tmp/opencode/rooftop/renders/vehicles/police"
const SIZE := Vector2i(1600, 900)
const GROUND_Y := -7.0

## name, camera position, look-at target, vertical fov, alert tint, alert phase.
const SHOTS := [
	{"name": "01_front_three_quarter", "pos": Vector3(-8.6, 4.2, -10.8),
		"target": Vector3(0.0, -0.9, 0.2), "fov": 38.0, "alert": "red", "phase": 0.030},
	{"name": "02_side", "pos": Vector3(15.2, 0.4, 0.6),
		"target": Vector3(0.0, -1.35, 0.2), "fov": 36.0, "alert": "red", "phase": 0.035},
	{"name": "03_rear_three_quarter", "pos": Vector3(8.6, 2.0, 11.6),
		"target": Vector3(0.0, -1.25, 0.9), "fov": 38.0, "alert": "red", "phase": 0.030},
	{"name": "04_underbody_thrusters", "pos": Vector3(6.2, -5.7, 11.8),
		"target": Vector3(0.0, -2.1, 0.4), "fov": 46.0, "alert": "red", "phase": 0.030},
	{"name": "05_deck_platform", "pos": Vector3(3.2, 7.4, 6.4),
		"target": Vector3(0.0, -0.1, 0.0), "fov": 44.0, "alert": "red", "phase": 0.680},
	{"name": "06_alert_blue_target", "pos": Vector3(-11.0, -0.2, -6.5),
		"target": Vector3(0.0, -1.35, -0.4), "fov": 38.0, "alert": "blue", "phase": 0.030},
]

var _car: Node3D
var _cam: Camera3D
var _rain: GPUParticles3D
var _viewport: SubViewport


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Render the whole set into a fixed 1600x900 SubViewport. The game project
	# stretches its 1920x1080 canvas, which would otherwise change the still size.
	_viewport = SubViewport.new()
	_viewport.name = "PreviewViewport"
	_viewport.size = SIZE
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	_setup_window()
	_build_environment()
	_build_roof_set()
	_build_rain()
	_build_lights()

	_car = POLICE_SCENE.instantiate()
	_viewport.add_child(_car)
	_car.set_engine(0.92)

	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.near = 0.05
	_cam.far = 600.0
	_cam.fov = 40.0
	_viewport.add_child(_cam)
	_cam.current = true

	await get_tree().process_frame
	await get_tree().process_frame
	await _capture_all()
	get_tree().quit()


func _setup_window() -> void:
	var win := get_window()
	if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# The game project stretches a 1920x1080 canvas; disable that here so the
	# saved PNG is exactly 1600x900.
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.content_scale_size = Vector2i(0, 0)
	win.size = SIZE
	win.position = Vector2i(90, 70)
	for i in 8:
		await get_tree().process_frame
		if win.size == SIZE:
			break
		win.size = SIZE
	print("[police-preview] window %s" % str(get_window().size))


func _build_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "PreviewEnvironment"
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.018, 0.026, 0.045)
	sky_mat.sky_horizon_color = Color(0.075, 0.095, 0.125)
	sky_mat.sky_curve = 0.14
	sky_mat.ground_bottom_color = Color(0.006, 0.008, 0.012)
	sky_mat.ground_horizon_color = Color(0.030, 0.036, 0.048)
	sky_mat.sun_angle_max = 18.0
	sky_mat.sky_energy_multiplier = 0.65
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.26
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.60
	env.glow_strength = 1.10
	env.glow_bloom = 0.07
	env.glow_hdr_threshold = 0.95
	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.25
	env.ssr_enabled = true
	env.ssr_max_steps = 64
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.30
	env.fog_enabled = true
	env.fog_light_color = Color(0.075, 0.095, 0.130)
	env.fog_light_energy = 0.6
	env.fog_density = 0.0055
	env.fog_aerial_perspective = 0.35
	world.environment = env
	_viewport.add_child(world)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	moon.light_color = Color(0.62, 0.72, 0.88)
	moon.light_energy = 0.22
	moon.shadow_enabled = false
	_viewport.add_child(moon)


func _metal(tint: Color, rough: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SH_METAL
	m.set_shader_parameter("style", 0)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("rust_amount", 0.10)
	m.set_shader_parameter("oil_grime", 0.20)
	m.set_shader_parameter("brushed_strength", 0.6)
	m.set_shader_parameter("normal_tex", TEXGEN.grain_normal())
	return m


func _neon(color: Color, strength := 3.5) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SH_LAMP
	m.set_shader_parameter("style", 2)
	m.set_shader_parameter("tint", color)
	m.set_shader_parameter("strength", strength)
	return m


func _build_roof_set() -> void:
	var ground := MeshInstance3D.new()
	ground.name = "WetRoofSlab"
	var plane := PlaneMesh.new()
	plane.size = Vector2(110.0, 110.0)
	ground.mesh = plane
	ground.position = Vector3(0.0, GROUND_Y, 0.0)
	var gm := ShaderMaterial.new()
	gm.shader = SH_GROUND
	gm.set_shader_parameter("style", 0)
	gm.set_shader_parameter("normal_tex", TEXGEN.grain_normal())
	gm.set_shader_parameter("base_color", Color(0.045, 0.052, 0.062))
	gm.set_shader_parameter("wetness", 0.92)
	ground.material_override = gm
	_viewport.add_child(ground)

	var slab_mat := _metal(Color(0.09, 0.10, 0.115), 0.55)
	var parapet := [
		[Vector3(48.0, 1.15, 0.55), Vector3(0.0, GROUND_Y + 0.58, -24.0)],
		[Vector3(48.0, 1.15, 0.55), Vector3(0.0, GROUND_Y + 0.58, 24.0)],
		[Vector3(0.55, 1.15, 48.0), Vector3(-24.0, GROUND_Y + 0.58, 0.0)],
		[Vector3(0.55, 1.15, 48.0), Vector3(24.0, GROUND_Y + 0.58, 0.0)],
	]
	for item in parapet:
		var wall := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = item[0]
		wall.mesh = box
		wall.position = item[1]
		wall.material_override = slab_mat
		_viewport.add_child(wall)

	# Neon rails on the inside of the parapet, plus corner pylons.
	var neon_cyan := _neon(Color(0.18, 0.82, 1.0), 4.0)
	var neon_magenta := _neon(Color(1.0, 0.18, 0.52), 3.6)
	var neon_amber := _neon(Color(1.0, 0.52, 0.12), 3.0)
	for item in [
		[Vector3(47.0, 0.055, 0.05), Vector3(0.0, GROUND_Y + 1.18, -23.70), neon_cyan],
		[Vector3(47.0, 0.055, 0.05), Vector3(0.0, GROUND_Y + 1.18, 23.70), neon_magenta],
		[Vector3(0.05, 0.055, 47.0), Vector3(-23.70, GROUND_Y + 1.18, 0.0), neon_magenta],
		[Vector3(0.05, 0.055, 47.0), Vector3(23.70, GROUND_Y + 1.18, 0.0), neon_cyan],
	]:
		var strip := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = item[0]
		strip.mesh = sb
		strip.position = item[1]
		strip.material_override = item[2]
		_viewport.add_child(strip)
	for corner in [Vector3(-23.8, GROUND_Y + 1.6, -23.8), Vector3(23.8, GROUND_Y + 1.6, 23.8)]:
		var pylon := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.16, 2.6, 0.16)
		pylon.mesh = pb
		pylon.position = corner
		pylon.material_override = neon_amber
		_viewport.add_child(pylon)

	# Roof plant for silhouette/reflection context.
	for item in [
		[Vector3(5.0, 1.7, 3.4), Vector3(-17.0, GROUND_Y + 0.85, -15.0)],
		[Vector3(3.2, 1.1, 2.4), Vector3(17.5, GROUND_Y + 0.55, 13.0)],
		[Vector3(2.2, 2.2, 2.2), Vector3(-14.5, GROUND_Y + 1.1, 16.0)],
	]:
		var unit := MeshInstance3D.new()
		var ub := BoxMesh.new()
		ub.size = item[0]
		unit.mesh = ub
		unit.position = item[1]
		unit.material_override = slab_mat
		_viewport.add_child(unit)
		var vent := MeshInstance3D.new()
		var vb := BoxMesh.new()
		vb.size = Vector3(item[0].x * 0.55, 0.08, item[0].z * 0.55)
		vent.mesh = vb
		vent.position = item[1] + Vector3(0.0, item[0].y * 0.5 + 0.05, 0.0)
		vent.material_override = slab_mat
		_viewport.add_child(vent)


func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 2600
	_rain.lifetime = 1.5
	_rain.preprocess = 1.2
	_rain.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD
	_rain.visibility_aabb = AABB(Vector3(-22.0, -12.0, -22.0), Vector3(44.0, 26.0, 44.0))
	_rain.position = Vector3(0.0, -1.0, 0.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(19.0, 9.0, 19.0)
	pm.direction = Vector3(0.16, -1.0, -0.08)
	pm.spread = 3.0
	pm.initial_velocity_min = 15.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3(0.0, -8.0, 0.0)
	pm.scale_min = 0.9
	pm.scale_max = 1.35
	_rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.58)
	var rain_mat := ShaderMaterial.new()
	rain_mat.shader = SH_RAIN
	rain_mat.set_shader_parameter("tint", Color(0.55, 0.68, 0.90))
	rain_mat.set_shader_parameter("energy", 0.28)
	_rain.draw_pass_1 = quad
	_rain.material_override = rain_mat
	_viewport.add_child(_rain)


func _build_lights() -> void:
	var key := SpotLight3D.new()
	key.name = "KeySpot"
	key.look_at_from_position(Vector3(6.5, 8.5, -8.5), Vector3(0.0, -1.2, 0.0), Vector3.UP)
	key.light_color = Color(0.80, 0.88, 1.0)
	key.light_energy = 12.0
	key.spot_range = 46.0
	key.spot_angle = 33.0
	key.spot_attenuation = 1.3
	key.shadow_enabled = true
	_viewport.add_child(key)

	var rim_a := OmniLight3D.new()
	rim_a.position = Vector3(-9.5, 2.6, 5.5)
	rim_a.light_color = Color(1.0, 0.20, 0.52)
	rim_a.light_energy = 19.0
	rim_a.omni_range = 21.0
	rim_a.omni_attenuation = 1.5
	_viewport.add_child(rim_a)

	var rim_b := OmniLight3D.new()
	rim_b.position = Vector3(10.0, 1.8, -6.5)
	rim_b.light_color = Color(0.16, 0.78, 1.0)
	rim_b.light_energy = 21.0
	rim_b.omni_range = 23.0
	rim_b.omni_attenuation = 1.5
	_viewport.add_child(rim_b)

	var warm := OmniLight3D.new()
	warm.position = Vector3(0.5, 4.0, 11.0)
	warm.light_color = Color(1.0, 0.58, 0.24)
	warm.light_energy = 8.0
	warm.omni_range = 18.0
	warm.omni_attenuation = 1.6
	_viewport.add_child(warm)

	var fill := SpotLight3D.new()
	fill.name = "Fill"
	fill.look_at_from_position(Vector3(13.0, 1.6, 10.0), Vector3(0.0, -1.4, 0.0), Vector3.UP)
	fill.light_color = Color(0.86, 0.90, 1.0)
	fill.light_energy = 5.0
	fill.spot_range = 42.0
	fill.spot_angle = 34.0
	fill.spot_attenuation = 1.2
	fill.shadow_enabled = false
	_viewport.add_child(fill)

	var sidefill := SpotLight3D.new()
	sidefill.name = "SideFill"
	sidefill.look_at_from_position(Vector3(11.0, -0.8, 4.0), Vector3(0.0, -1.7, 0.0), Vector3.UP)
	sidefill.light_color = Color(0.92, 0.94, 1.0)
	sidefill.light_energy = 4.5
	sidefill.spot_range = 22.0
	sidefill.spot_angle = 42.0
	sidefill.spot_attenuation = 1.2
	sidefill.shadow_enabled = false
	_viewport.add_child(sidefill)

	var lift := OmniLight3D.new()
	lift.position = Vector3(0.0, -4.6, 1.0)
	lift.light_color = Color(0.20, 0.36, 0.72)
	lift.light_energy = 1.1
	lift.omni_range = 11.0
	lift.omni_attenuation = 1.4
	_viewport.add_child(lift)


func _capture_all() -> void:
	var mk := DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		push_error("[police-preview] cannot create %s" % OUT_DIR)
	print("[police-preview] rendering %d shots to %s" % [SHOTS.size(), OUT_DIR])
	var saved := []
	for shot in SHOTS:
		if String(shot["alert"]) == "blue":
			_car.set_alert_color(Color(0.10, 0.42, 1.0))
		else:
			_car.set_alert_color(Color(1.0, 0.06, 0.03))
		_car.freeze_alert(float(shot["phase"]))
		_cam.fov = float(shot["fov"])
		_cam.global_position = shot["pos"]
		_cam.look_at(shot["target"], Vector3.UP)
		for i in 8:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := _viewport.get_texture().get_image()
		var path := "%s/%s.png" % [OUT_DIR, String(shot["name"])]
		var err := image.save_png(path)
		var info := {
			"name": String(shot["name"]),
			"path": path,
			"size": [image.get_width(), image.get_height()],
			"camera": [shot["pos"].x, shot["pos"].y, shot["pos"].z],
			"target": [shot["target"].x, shot["target"].y, shot["target"].z],
			"alert": String(shot["alert"]),
			"save_error": err,
		}
		saved.append(info)
		print("[police-preview] %s %dx%d -> %s (err=%d)" % [
			info["name"], image.get_width(), image.get_height(), path, err])
	var manifest := {
		"vehicle": "police",
		"triangle_count": _car.get_triangle_count(),
		"size_m": [10.0, 5.0, 3.0],
		"deck_m": [7.0, 4.0],
		"shots": saved,
	}
	var f := FileAccess.open(OUT_DIR + "/manifest.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(manifest, "  "))
		f.close()
