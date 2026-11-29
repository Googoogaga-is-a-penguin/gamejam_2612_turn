extends Node3D

## Action stills renderer: empty scene, one mech, fixed 60 Hz stepping.
## For each action it advances the rig to a readable beat, then captures
## three orthographic-ish views (front / side / back) as PNGs.
##   godot --path . scenes/render_actions.tscn     (real GPU, DISPLAY :10)

const Rig = preload("res://scripts/mech/mech_rig.gd")
const MAT = preload("res://scripts/mech/materials.gd")

var rig
var cam: Camera3D
var out_dir: String

# view name -> camera offset from rig feet centre (metres)
const VIEWS := [
	["front", Vector3(0.0, 0.55, -4.6)],
	["side", Vector3(4.5, 0.45, -0.3)],
	["back", Vector3(0.0, 0.75, 4.6)],
]
const FOCUS_H := 1.15

# action name -> [label, setup ticks] — times are sim seconds the rig is
# advanced AFTER the request so authored clip times (attack_time) land on
# readable beats (clips run at ATTACK_RATE = 1.5).
const ACTIONS := [
	["attack_front_r", 0.24],   # clip t≈0.36: mid-slash inside trail window
	["attack_heavy",   0.48],   # clip t≈0.72: just past ground hit
	["dash",           0.15],   # dash t≈0.54: full boost, iris open, flame out
	["walk",           1.30],   # settled mid-stride at ~2.0 m/s
]


func _ready() -> void:
	get_window().size = Vector2i(1600, 900)
	_build_environment()
	_build_floor()
	_build_lights()
	rig = Rig.new()
	rig.auto_step = false
	add_child(rig)
	rig.set_process(false)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.05
	cam.far = 150.0
	add_child(cam)
	cam.current = true
	out_dir = ProjectSettings.globalize_path("res://renders/actions")
	DirAccess.make_dir_recursive_absolute(out_dir)

	await get_tree().process_frame
	await get_tree().process_frame
	# settle the pose blend + hair sim for a few beats
	for i in 10:
		rig.advance(1.0 / 60.0)

	for action in ACTIONS:
		var label: String = action[0]
		for view in VIEWS:
			_play_action(label, float(action[1]))
			_aim_camera(Vector3(rig.global_position) + view[1],
				Vector3(rig.global_position) + Vector3(0, FOCUS_H, 0))
			await _capture("vesper_%s_%s.png" % [label, view[0]])
	print("DONE -> ", out_dir)
	get_tree().quit()


func _play_action(label: String, sim_time: float) -> void:
	rig.reset_demo(Vector3.ZERO, 0.0)
	match label:
		"attack_front_r":
			rig.request_front_attack(1)
		"attack_heavy":
			rig.request_heavy_attack()
		"dash":
			rig.request_dash(Vector3(0, 0, -1))
		"walk":
			rig.move_command = Vector3(0, 0, -2.0)
	var steps := int(round(sim_time * 60.0))
	for i in steps:
		rig.advance(1.0 / 60.0)


func _aim_camera(pos: Vector3, focus: Vector3) -> void:
	cam.global_position = pos
	cam.look_at(focus, Vector3.UP)


func _capture(file_name: String) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(file_name))
	print("SHOT ", file_name)


func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.008, 0.012, 0.024)
	sky_mat.sky_horizon_color = Color(0.10, 0.125, 0.17)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_horizon_color = Color(0.065, 0.075, 0.095)
	sky_mat.ground_bottom_color = Color(0.004, 0.005, 0.008)
	sky_mat.sun_angle_max = 8.0
	sky_mat.sun_curve = 0.05
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.26, 0.30, 0.40)
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.18
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.34
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 2.10
	env.glow_strength = 0.90
	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.13, 0.18)
	env.fog_light_energy = 0.7
	env.fog_density = 0.013
	env.fog_sky_affect = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_floor() -> void:
	var mat: ShaderMaterial = MAT.floor()
	mat.set_shader_parameter("base_color", Color(0.011, 0.014, 0.020))
	mat.set_shader_parameter("line_color", Color(0.30, 0.58, 1.0))
	mat.set_shader_parameter("cool_color", Color(0.15, 0.38, 1.0))
	mat.set_shader_parameter("grid_glow", 0.18)
	mat.set_shader_parameter("arena_radius", 18.0)
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.position.y = -0.12
	add_child(mi)


func _build_lights() -> void:
	var front_fill := DirectionalLight3D.new()
	front_fill.light_color = Color(0.68, 0.76, 1.0)
	front_fill.light_energy = 0.35
	add_child(front_fill)
	front_fill.look_at_from_position(Vector3(3, 3.2, -10), Vector3(0, 1.8, 0), Vector3.UP)

	var key := DirectionalLight3D.new()
	key.light_color = Color(0.86, 0.92, 1.0)
	key.light_energy = 2.4
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 16.0
	key.shadow_bias = 0.035
	key.shadow_blur = 2.0
	add_child(key)
	key.look_at_from_position(Vector3(-7, 10, -9), Vector3(0, 2.0, 0), Vector3.UP)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.30, 0.52, 1.0)
	fill.light_energy = 0.45
	add_child(fill)
	fill.look_at_from_position(Vector3(9, 5, -3), Vector3(0, 1.8, 0), Vector3.UP)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.42, 0.68, 1.0)
	rim.light_energy = 1.1
	add_child(rim)
	rim.look_at_from_position(Vector3(2, 6, 10), Vector3(0, 2.2, 0), Vector3.UP)
