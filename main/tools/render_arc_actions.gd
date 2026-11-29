extends Node3D

## Action stills renderer: empty scene, one ARC SENTINEL, clip-API driven.
## Runs against the vendored runtime design inside the TURN project:
##   DISPLAY=:10 godot --path . tools/render_arc_actions.tscn
## For each action the clip is parked on a readable beat (hit / mid-sweep /
## mid-run / guard hold), then three views (front / side / back) are saved.

const ARC := preload("res://runtime/enemies/mobs/arc_sentinel/design/scripts/ch/arc_sentinel.gd")

var character: Node3D
var cam: Camera3D
var out_dir: String

# ARC SENTINEL faces +Z (track travel direction), so "front" looks from +Z.
const VIEWS := [
	["front", Vector3(0.0, 0.45, 4.4)],
	["side", Vector3(4.3, 0.40, -0.2)],
	["back", Vector3(0.0, 0.60, -4.4)],
]
const FOCUS_H := 1.05

# action name -> beat; times resolved against the live anim tables in _go()
const ACTIONS := [
	["attack1", "a1/hit"],
	["attack2", "a2/sweep2"],
	["run", 0.35],        # fraction of the loop: mid-track drive pose
	["block", "guard"],
	["idle", 0.60],       # seconds into the idle sway loop
]


func _ready() -> void:
	get_window().size = Vector2i(1600, 900)
	_build_environment()
	_build_floor()
	_build_lights()
	character = ARC.new()
	character.name = "Character"
	add_child(character)
	cam = Camera3D.new()
	cam.fov = 33.0
	cam.near = 0.03
	cam.far = 150.0
	add_child(cam)
	cam.current = true
	out_dir = ProjectSettings.globalize_path("res://renders/actions")
	DirAccess.make_dir_recursive_absolute(out_dir)

	await get_tree().process_frame
	await get_tree().process_frame

	for action in ACTIONS:
		var label: String = action[0]
		for view in VIEWS:
			_pose_action(label, action[1])
			_aim_camera(character.global_position + view[1],
				character.global_position + Vector3(0, FOCUS_H, 0))
			await _capture("arc_%s_%s.png" % [label, view[0]])
	print("DONE -> ", out_dir)
	get_tree().quit()


func _pose_action(label: String, beat) -> void:
	character.clear_track_control()
	match label:
		"idle":
			character.play_anim("idle")
			character.set_playing(false)
			character.set_anim_time(float(beat))
		"run":
			character.play_anim("run")
			character.set_playing(false)
			var d: float = character.anim_duration()
			character.set_anim_time(d * float(beat))
			# drive the belts to a travelled mid-cycle state
			character.set_track_speed(2.0, 2.0)
			character.step_tracks(0.55)
			character.clear_track_control()
		"attack1", "attack2":
			character.play_anim(label)
			character.set_playing(false)
			var keys: Array = character.anim.attack1_keys if label == "attack1" \
				else character.anim.attack2_keys
			var t_hit: float = character.anim._label_time(keys, String(beat))
			character.set_anim_time(t_hit + 0.02)
			character.rig.marker_tip.force_update_transform()
			# park an impact flash on the blade tip for the hit frame
			character._spawn_impact(character.rig.marker_tip.global_position)
		"block":
			character.set_block_threat(30.0, 0.0)
			character.play_anim("block")
			character.set_playing(false)
			var t_guard: float = float(character.anim.block_stats.get("t_guard", 0.30))
			character.set_anim_time(t_guard)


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
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.030, 0.036, 0.056)
	sky_mat.sky_horizon_color = Color(0.105, 0.100, 0.135)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.008, 0.008, 0.011)
	sky_mat.ground_horizon_color = Color(0.055, 0.051, 0.070)
	sky_mat.ground_curve = 0.08
	sky_mat.sun_angle_max = 6.0
	sky_mat.sun_curve = 0.08
	sky_mat.sky_energy_multiplier = 1.45
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.25
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.55
	env.glow_hdr_scale = 2.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.030, 0.034, 0.052)
	env.fog_light_energy = 0.55
	env.fog_density = 0.010
	env.fog_sky_affect = 0.35
	we.environment = env
	add_child(we)


func _build_floor() -> void:
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(54.0, 54.0)
	floor_mi.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.035, 0.038, 0.050)
	fm.roughness = 0.76
	fm.metallic = 0.16
	floor_mi.material_override = fm
	floor_mi.name = "Ground"
	add_child(floor_mi)
	var disc := CylinderMesh.new()
	disc.top_radius = 4.35
	disc.bottom_radius = 4.35
	disc.height = 0.09
	disc.radial_segments = 96
	var di := MeshInstance3D.new()
	di.mesh = disc
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.05, 0.05, 0.07)
	dm.roughness = 0.55
	di.material_override = dm
	di.position = Vector3(0, -0.045, 0)
	di.name = "StagePlate"
	add_child(di)


func _build_lights() -> void:
	var key := SpotLight3D.new()
	key.position = Vector3(2.6, 5.4, 5.2)
	key.look_at_from_position(key.position, Vector3(0, 1.35, 0), Vector3.UP)
	key.light_color = Color(1.0, 0.94, 0.88)
	key.light_energy = 62.0
	key.spot_range = 22.0
	key.spot_angle = 38.0
	key.spot_angle_attenuation = 1.1
	key.shadow_enabled = true
	key.shadow_bias = 0.02
	key.shadow_blur = 1.2
	add_child(key)

	var fill := SpotLight3D.new()
	fill.position = Vector3(-4.9, 3.0, 2.6)
	fill.look_at_from_position(fill.position, Vector3(0, 1.2, 0), Vector3.UP)
	fill.light_color = Color(0.72, 0.79, 0.95)
	fill.light_energy = 34.0
	fill.spot_range = 16.0
	fill.spot_angle = 30.0
	add_child(fill)

	var rim := SpotLight3D.new()
	rim.position = Vector3(-3.0, 3.2, -4.6)
	rim.look_at_from_position(rim.position, Vector3(0, 1.35, 0), Vector3.UP)
	rim.light_color = Color(0.78, 0.44, 0.95)
	rim.light_energy = 14.0
	rim.spot_range = 18.0
	rim.spot_angle = 24.0
	rim.spot_angle_attenuation = 1.3
	add_child(rim)

	var back := SpotLight3D.new()
	back.position = Vector3(1.4, 3.0, -5.2)
	back.look_at_from_position(back.position, Vector3(0, 1.30, 0), Vector3.UP)
	back.light_color = Color(0.52, 0.68, 0.92)
	back.light_energy = 13.0
	back.spot_range = 18.0
	back.spot_angle = 20.0
	back.spot_angle_attenuation = 1.4
	add_child(back)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 28, 0)
	sun.light_color = Color(0.62, 0.70, 0.95)
	sun.light_energy = 0.55
	sun.shadow_enabled = false
	add_child(sun)
