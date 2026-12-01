extends Node3D
## Self-contained showroom preview for the luxury hover sedan.
##
## Renders the required four inspection angles (plus one hero frame) at
## 1600x900 into /tmp/opencode/rooftop/renders/vehicles/luxury/ and writes a
## manifest with the vehicle dimensions and triangle count.
##
## Run from the built game project:
##   DISPLAY=:10 godot --path main res://<relocated>/preview.tscn
## Optional user args: --preview-out=<dir> --preview-engine=0.8

const OUT_DIR_DEFAULT := "/tmp/opencode/rooftop/renders/vehicles/luxury"
const VIEW_SIZE := Vector2i(1600, 900)

const SHOTS := [
	{
		"name": "3q_front",
		"pos": Vector3(5.40, 1.40, -7.30),
		"target": Vector3(0.0, -0.90, 0.15),
		"fov": 40.0,
	},
	{
		"name": "side",
		"pos": Vector3(10.90, 0.35, 0.20),
		"target": Vector3(0.0, -0.95, 0.15),
		"fov": 30.0,
	},
	{
		"name": "3q_rear",
		"pos": Vector3(-5.00, 1.75, 7.30),
		"target": Vector3(0.0, -0.85, 0.10),
		"fov": 40.0,
	},
	{
		"name": "underside_ring",
		"pos": Vector3(2.80, -3.26, 2.40),
		"target": Vector3(0.0, -1.55, 0.15),
		"fov": 72.0,
	},
	{
		"name": "hero",
		"pos": Vector3(7.40, 2.90, -9.00),
		"target": Vector3(0.0, -0.70, 0.20),
		"fov": 33.0,
	},
]

var _out_dir := OUT_DIR_DEFAULT
var _engine := 0.78
var _cam: Camera3D
var _sub: SubViewport
var _side_key: SpotLight3D
var _car: Node3D
var _shots: Array = []
var _clay := false
var _no_flames := false
var _no_lamps := false
var _flame_debug := false
var _only := ""


func _ready() -> void:
	_parse_args()
	_setup_window()
	_build_environment()
	_build_stage()
	_build_lights()
	_build_rain()
	_build_car()
	_build_camera()
	await get_tree().process_frame
	_render_all()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		match kv[0]:
			"preview-out":
				if kv.size() > 1 and not kv[1].is_empty():
					_out_dir = kv[1]
			"preview-engine":
				if kv.size() > 1:
					_engine = clampf(float(kv[1]), 0.0, 1.0)
			"preview-clay":
				_clay = true
			"preview-no-flames":
				_no_flames = true
			"preview-no-lamps":
				_no_lamps = true
			"preview-flame-debug":
				_flame_debug = true
			"preview-only":
				if kv.size() > 1:
					_only = kv[1]
	DirAccess.make_dir_recursive_absolute(_out_dir)


func _setup_window() -> void:
	var win := get_window()
	win.mode = Window.MODE_WINDOWED
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.content_scale_size = Vector2i.ZERO
	win.size = VIEW_SIZE
	win.position = Vector2i(120, 80)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _build_environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(_dir().path_join("gfx/luxury_sky.gdshader"))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.25
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.95
	env.glow_strength = 1.05
	env.glow_bloom = 0.12
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 1.05
	env.set("glow_levels/2", 1.0)
	env.set("glow_levels/3", 0.9)
	env.set("glow_levels/4", 0.65)
	env.set("glow_levels/5", 0.35)
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssil_enabled = false
	env.ssr_enabled = true
	env.ssr_max_steps = 64
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.2
	env.ssr_depth_tolerance = 0.25
	env.fog_enabled = true
	env.fog_light_color = Color(0.055, 0.085, 0.13)
	env.fog_light_energy = 0.65
	env.fog_density = 0.010
	env.fog_sky_affect = 0.35
	env.fog_aerial_perspective = 0.35
	env.fog_height = -2.0
	env.fog_height_density = 0.06

	var world := WorldEnvironment.new()
	world.name = "PreviewWorld"
	world.environment = env
	add_child(world)


func _build_stage() -> void:
	# Wet rooftop plate far enough below the car to leave room for the plume.
	var plane := PlaneMesh.new()
	plane.size = Vector2(110.0, 110.0)
	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = load(_dir().path_join("gfx/luxury_ground.gdshader"))
	var ground := MeshInstance3D.new()
	ground.name = "WetRoof"
	ground.mesh = plane
	ground.material_override = ground_mat
	ground.position = Vector3(0.0, -3.60, 0.0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	# Large soft neon panels: reflection sources for the black coachwork.
	_add_softbox(Vector3(0.0, 2.2, 15.0), Vector2(14.0, 6.5), 180.0,
		Color(0.04, 0.26, 0.50), Color(0.45, 0.08, 0.32), 0.85)
	_add_softbox(Vector3(-12.5, 2.0, 2.0), Vector2(6.0, 4.5), 90.0,
		Color(0.12, 0.46, 0.78), Color(0.06, 0.20, 0.42), 1.0)
	_add_softbox(Vector3(12.5, 2.0, -2.0), Vector2(6.0, 4.5), -90.0,
		Color(0.62, 0.72, 0.85), Color(0.18, 0.28, 0.44), 0.9)
	_add_softbox(Vector3(0.0, 7.2, 0.5), Vector2(8.0, 6.0), 90.0,
		Color(0.42, 0.58, 0.78), Color(0.16, 0.24, 0.36), 0.55, true)

	# Distant skyline: only behind the car so nothing can occlude a shot.
	var slab_mat := ShaderMaterial.new()
	slab_mat.shader = load(_dir().path_join("gfx/luxury_ground.gdshader"))
	slab_mat.set_shader_parameter("puddle_amount", 0.0)
	slab_mat.set_shader_parameter("asphalt_dark", Color(0.008, 0.010, 0.014))
	slab_mat.set_shader_parameter("asphalt_light", Color(0.020, 0.024, 0.032))
	for i in 12:
		var x := -26.0 + float(i) * 4.8 + sin(float(i) * 1.7) * 1.8
		var z := 32.0 + float(i % 5) * 5.0
		var h := 6.0 + float((i * 5) % 7) * 2.2
		var box := BoxMesh.new()
		box.size = Vector3(2.4 + float(i % 4) * 0.8, h, 2.8)
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = slab_mat
		mi.position = Vector3(x, -3.6 + h * 0.5, z)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		# A couple of lit windows for depth.
		if i % 2 == 0:
			var win := MeshInstance3D.new()
			var wq := BoxMesh.new()
			wq.size = Vector3(0.06, h * 0.5, 0.35)
			win.mesh = wq
			var wm := ShaderMaterial.new()
			wm.shader = load(_dir().path_join("gfx/luxury_neon.gdshader"))
			wm.set_shader_parameter("neon_color", Color(0.35, 0.55, 0.85) if i % 4 == 0 else Color(0.85, 0.46, 0.32))
			wm.set_shader_parameter("intensity", 1.1)
			win.material_override = wm
			win.position = Vector3(x - 0.4, -0.6, z - 2.2)
			win.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(win)

	# Neon practicals; their emissive tubes also paint the chrome.
	_add_neon(Vector3(-7.9, 0.60, 7.60), Vector3(0.15, 7.0, 0.15), Color(0.12, 0.66, 1.0), 1.7)
	_add_neon(Vector3(7.1, 4.10, 8.50), Vector3(0.12, 0.12, 9.0), Color(1.0, 0.14, 0.56), 1.5)
	_add_neon(Vector3(-2.9, 2.20, 13.5), Vector3(0.16, 8.0, 0.16), Color(0.95, 0.84, 0.66), 1.1)
	_add_neon(Vector3(4.9, 1.80, 12.5), Vector3(0.14, 6.0, 0.14), Color(0.14, 0.46, 1.0), 1.2)


func _add_softbox(pos: Vector3, size: Vector2, yaw_deg: float, ca: Color, cb: Color,
		energy: float, face_down := false) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	var mat := ShaderMaterial.new()
	mat.shader = load(_dir().path_join("gfx/luxury_softbox.gdshader"))
	mat.set_shader_parameter("color_a", ca)
	mat.set_shader_parameter("color_b", cb)
	mat.set_shader_parameter("intensity", energy)
	mat.set_shader_parameter("edge_start", 0.25)
	mat.set_shader_parameter("edge_end", 0.95)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = Vector3(90.0 if face_down else 0.0, yaw_deg, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_neon(pos: Vector3, size: Vector3, color: Color, energy: float) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mat := ShaderMaterial.new()
	mat.shader = load(_dir().path_join("gfx/luxury_neon.gdshader"))
	mat.set_shader_parameter("neon_color", color)
	mat.set_shader_parameter("intensity", energy)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	var lamp := OmniLight3D.new()
	lamp.position = pos
	lamp.light_color = color
	lamp.light_energy = 1.5
	lamp.omni_range = 9.0
	lamp.omni_attenuation = 1.4
	lamp.shadow_enabled = false
	add_child(lamp)


func _build_lights() -> void:
	# Key: cool studio spot from the front-left, wide enough to graze the hull.
	_add_spot(Vector3(5.2, 6.6, -6.2), Vector3(0.0, -0.8, 0.2),
		Color(0.92, 0.96, 1.0), 10.0, 28.0, 58.0, true)
	# Side blade: rakes the flank so the faceted coachwork separates.
	_add_spot(Vector3(7.4, 3.2, -4.2), Vector3(0.0, -0.9, 0.3),
		Color(0.72, 0.88, 1.0), 11.0, 22.0, 64.0, false)
	# Front fill from the camera side.
	_add_spot(Vector3(1.0, 2.8, -10.0), Vector3(0.0, -1.0, 0.0),
		Color(0.66, 0.82, 1.0), 8.0, 22.0, 62.0, false)
	# Flank fills so the faceted hips read from the side cameras.
	_add_spot(Vector3(-8.2, 2.6, -2.0), Vector3(0.0, -1.0, 0.1),
		Color(0.60, 0.78, 1.0), 10.0, 20.0, 62.0, false)
	_add_spot(Vector3(9.0, 2.8, 1.6), Vector3(0.0, -1.0, 0.1),
		Color(0.70, 0.84, 1.0), 9.0, 18.0, 62.0, false)
	_add_spot(Vector3(7.6, 1.1, -1.2), Vector3(0.0, -1.0, 0.0),
		Color(0.82, 0.90, 1.0), 30.0, 18.0, 40.0, false)
	_add_spot(Vector3(8.4, 1.4, 2.8), Vector3(0.0, -0.8, 0.4),
		Color(0.72, 0.84, 1.0), 18.0, 16.0, 46.0, false)
	# Rim: cyan from behind-right, sculpts the shoulder.
	_add_spot(Vector3(-6.6, 3.4, 6.8), Vector3(0.0, -0.9, 0.4),
		Color(0.32, 0.74, 1.0), 8.5, 22.0, 44.0, false)
	# Warm magenta kicker from the right-rear.
	_add_spot(Vector3(7.8, 1.6, 5.8), Vector3(0.0, -0.7, 0.2),
		Color(1.0, 0.26, 0.52), 4.5, 16.0, 46.0, false)
	# Low warm rim: lights the lower hull edge without flattening the paint.
	_add_spot(Vector3(-7.6, 0.6, 7.2), Vector3(0.0, -1.3, 0.2),
		Color(0.90, 0.72, 0.52), 5.0, 20.0, 50.0, false)
	# Rear-left warm rim: a second edge highlight on the hip.
	_add_spot(Vector3(4.2, 3.2, 7.6), Vector3(0.0, -1.0, 0.2),
		Color(0.92, 0.82, 0.68), 7.0, 18.0, 46.0, false)
	# Per-shot beauty key for the flank views; switched in _render_all so the
	# side still reveals the faceted hull without flattening the other angles.
	_side_key = SpotLight3D.new()
	_side_key.position = Vector3(7.8, 0.7, -1.2)
	_side_key.look_at_from_position(_side_key.position, Vector3(0.0, -1.0, 0.2), Vector3.UP)
	_side_key.light_color = Color(0.72, 0.84, 1.0)
	_side_key.light_energy = 0.0
	_side_key.spot_range = 22.0
	_side_key.spot_angle = 52.0
	_side_key.spot_attenuation = 1.0
	_side_key.shadow_enabled = false
	add_child(_side_key)
	# Broad top wash: reveals the roof, shoulders and the wide hip.
	_add_spot(Vector3(0.0, 8.0, 1.0), Vector3(0.0, -0.8, 0.2),
		Color(0.78, 0.88, 1.0), 5.0, 24.0, 78.0, false)
	# Camera-side ambient fills for the beauty stills (no visible source mesh).
	var side_fill := OmniLight3D.new()
	side_fill.position = Vector3(12.0, 0.8, 0.5)
	side_fill.light_color = Color(0.62, 0.76, 1.0)
	side_fill.light_energy = 3.2
	side_fill.omni_range = 20.0
	side_fill.omni_attenuation = 0.9
	side_fill.shadow_enabled = false
	add_child(side_fill)
	var front_fill := OmniLight3D.new()
	front_fill.position = Vector3(5.2, 1.2, -7.4)
	front_fill.light_color = Color(0.70, 0.82, 1.0)
	front_fill.light_energy = 2.4
	front_fill.omni_range = 14.0
	front_fill.shadow_enabled = false
	add_child(front_fill)
	# Soft cool fill from camera-left so the black paint never goes to zero.
	var fill := OmniLight3D.new()
	fill.position = Vector3(-6.0, 1.6, -2.0)
	fill.light_color = Color(0.46, 0.66, 1.0)
	fill.light_energy = 2.6
	fill.omni_range = 16.0
	fill.shadow_enabled = false
	add_child(fill)
	# Under-car bounce: makes the triangular ring read from every angle.
	var bounce := OmniLight3D.new()
	bounce.name = "RingBounce"
	bounce.position = Vector3(0.0, -1.85, 0.4)
	bounce.light_color = Color(0.35, 0.82, 1.0)
	bounce.light_energy = 1.1
	bounce.omni_range = 8.0
	bounce.omni_attenuation = 1.6
	bounce.shadow_enabled = false
	add_child(bounce)


func _add_spot(pos: Vector3, target: Vector3, color: Color, energy: float,
		range_m: float, angle_deg: float, shadow: bool) -> void:
	var s := SpotLight3D.new()
	s.position = pos
	s.look_at_from_position(pos, target, Vector3.UP)
	s.light_color = color
	s.light_energy = energy
	s.spot_range = range_m
	s.spot_angle = angle_deg
	s.spot_angle_attenuation = 0.9
	s.spot_attenuation = 1.1
	s.shadow_enabled = shadow
	s.shadow_bias = 0.04
	s.shadow_normal_bias = 1.4
	add_child(s)


func _build_rain() -> void:
	var p := GPUParticles3D.new()
	p.name = "Drizzle"
	p.amount = 2200
	p.lifetime = 1.7
	p.preprocess = 1.2
	p.fixed_fps = 0
	p.position = Vector3(0.0, 5.2, 0.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(9.0, 2.4, 9.0)
	pm.direction = Vector3(0.12, -1.0, 0.06)
	pm.spread = 3.0
	pm.gravity = Vector3(0.0, -12.0, 0.0)
	pm.initial_velocity_min = 6.0
	pm.initial_velocity_max = 9.5
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.014, 0.42)
	var mat := ShaderMaterial.new()
	mat.shader = load(_dir().path_join("gfx/luxury_rain.gdshader"))
	mat.render_priority = 8
	p.material_override = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


func _build_car() -> void:
	var scene: PackedScene = load(_dir().path_join("luxury.tscn"))
	_car = scene.instantiate()
	_car.name = "Luxury"
	add_child(_car)
	_car.set_engine(_engine)
	var cabin := OmniLight3D.new()
	cabin.name = "CabinGlow"
	cabin.position = Vector3(0.0, -0.32, 0.45)
	cabin.light_color = Color(0.30, 0.66, 1.0)
	cabin.light_energy = 1.4
	cabin.omni_range = 2.6
	cabin.shadow_enabled = false
	_car.add_child(cabin)
	if _no_flames:
		_car.get_node("Flames").visible = false
	if _flame_debug:
		for mi in _car.find_children("MI_flame*", "MeshInstance3D", true, false):
			var fm: ShaderMaterial = mi.material_override
			fm.set_shader_parameter("debug_noise", 1.0)
	if _no_lamps:
		for mi in _car.find_children("MI_*", "MeshInstance3D", true, false):
			var nm := String(mi.name)
			if nm.contains("sidelight") or nm.contains("headlight") or nm.contains("taillight") or nm.contains("cabin_light") or nm.contains("screen"):
				mi.visible = false
	if _clay:
		_car.get_node("Flames").visible = false
		var clay := StandardMaterial3D.new()
		clay.albedo_color = Color(0.62, 0.64, 0.67)
		clay.roughness = 0.42
		clay.metallic = 0.05
		for mi in _car.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = clay
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _build_camera() -> void:
	# Render through a fixed-size SubViewport so the PNGs are exactly
	# 1600x900 even when the host project forces a fullscreen window.
	_sub = SubViewport.new()
	_sub.name = "PreviewViewport"
	_sub.size = VIEW_SIZE
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub.own_world_3d = false
	_sub.transparent_bg = false
	add_child(_sub)
	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.near = 0.05
	_cam.far = 220.0
	_cam.fov = 38.0
	_cam.current = true
	_sub.add_child(_cam)


func _render_all() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	for shot in SHOTS:
		if _only != "" and String(shot["name"]) != _only:
			continue
		var shot_name := String(shot["name"])
		_side_key.light_energy = 40.0 if shot_name in ["side", "3q_front"] else 0.0
		_cam.fov = float(shot["fov"])
		_cam.global_position = shot["pos"]
		_cam.look_at(shot["target"], Vector3.UP)
		# Give temporal glows and the drizzle time to settle.
		await get_tree().create_timer(0.35).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := _sub.get_texture().get_image()
		if img == null or img.is_empty():
			push_error("[luxury-preview] empty viewport for " + String(shot["name"]))
			get_tree().quit(1)
			return
		var suffix := "_clay" if _clay else ("_noflame" if _no_flames else ("_nolamp" if _no_lamps else ""))
		var file := _out_dir.path_join(String(shot["name"]) + suffix + ".png")
		var err := img.save_png(file)
		if err != OK:
			push_error("[luxury-preview] save_png failed: " + error_string(err))
			get_tree().quit(1)
			return
		_shots.append({
			"name": String(shot["name"]),
			"file": file,
			"position": _v3(shot["pos"]),
			"target": _v3(shot["target"]),
			"fov": float(shot["fov"]),
			"pixels": [img.get_width(), img.get_height()],
		})
		print("[luxury-preview] shot '%s' -> %s (%dx%d)" % [
			shot["name"], file, img.get_width(), img.get_height()])
	_write_manifest()
	print("[luxury-preview] done, %d shots in %s" % [_shots.size(), _out_dir])
	get_tree().quit(0)


func _write_manifest() -> void:
	var data := {
		"tool": "luxury_preview",
		"engine": Engine.get_version_info(),
		"vehicle_kind": _car.get("vehicle_kind"),
		"length_m": _car.get("length_m"),
		"width_m": _car.get("width_m"),
		"height_m": _car.get("height_m"),
		"deck_size_m": _v2(_car.get("deck_size_m")),
		"cruise_speed_mps": _car.get("cruise_speed_mps"),
		"engine_power": _engine,
		"triangles": _car.get_triangle_count(),
		"environment": "rainy neon night, LOD0",
		"shots": _shots,
		"timestamp": Time.get_datetime_string_from_system(true),
	}
	var f := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  ") + "\n")
		f.close()


func _dir() -> String:
	return get_script().resource_path.get_base_dir()


func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _v2(v: Vector2) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001)]
