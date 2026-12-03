extends RefCounted
## Shared construction details for the Earth exterior stages. Dimensions are in metres.

const MoveSolver := preload("res://core/move_solver.gd")
const Kit := preload("res://src/arena/kit.gd")
const U := 1.0 / 0.547
const CORPORATE := preload("res://rooftop_parkour/assets/billboards/aethel_corp.png")
const WANTED := preload("res://rooftop_parkour/assets/billboards/wanted_sivi_vertical.png")
const RETAIL := preload("res://rooftop_parkour/assets/billboards/sky_drive_ad.png")
const NIGHT_SKY := preload("res://city_street/gfx/street_sky.gdshader")
const SCREEN_SHADER := preload("res://city_street/gfx/street_screen.gdshader")

var root := Node3D.new()
var solids: Array[AABB] = []
var mats: Dictionary
var _body := StaticBody3D.new()


func _init() -> void:
	_body.name = "StreetCollision"
	_body.collision_layer = 1
	_body.collision_mask = 0
	root.add_child(_body)
	mats = {
		"concrete": Kit.std(Color("3b4356"), 0.76, 0.10, {"streak": 0.23, "grime": 0.32}),
		"cladding": Kit.std(Color("45576a"), 0.51, 0.65, {"streak": 0.17}),
		"steel": Kit.std(Color("252e3d"), 0.46, 0.70, {"noise": 3.2}),
		"edge": Kit.std(Color("65758a"), 0.37, 0.66),
		"road": Kit.std(Color("2b303d"), 0.37, 0.15, {"noise": 5.4, "bump": 0.13}),
		"wet": Kit.std(Color("232c3a"), 0.15, 0.38, {"noise": 3.0, "bump": 0.06}),
		"walk": Kit.std(Color("444e5c"), 0.52, 0.09, {"noise": 5.0}),
		"line": Kit.std(Color("89919d"), 0.63, 0.08, {"grime": 0.48}),
		"yellow": Kit.std(Color("a88651"), 0.66, 0.08),
		"glass": Kit.std(Color("192a42"), 0.20, 0.46, {"streak": 0.15, "bump": 0.0}),
		"cool": Kit.emissive(Color("83c9ed"), 1.76, 0.64),
		"warm": Kit.emissive(Color("ffcc95"), 1.55, 0.58),
		"violet": Kit.emissive(Color("af7edf"), 1.45, 0.44),
		"dim_window": Kit.emissive(Color("765784"), 0.42, 0.30),
		"warning": Kit.emissive(Color("ff995f"), 1.86, 0.54),
		"graphite": Kit.std(Color("222633"), 0.59, 0.46, {"streak": 0.16}),
		"zinc": Kit.std(Color("77685c"), 0.56, 0.55, {"streak": 0.21, "grime": 0.27}),
		"alloy": Kit.std(Color("607780"), 0.42, 0.67, {"noise": 4.2, "grime": 0.19}),
		"office_cool": Kit.emissive(Color("6e9aa6"), 0.58, 0.39),
		"office_warm": Kit.emissive(Color("b98d6b"), 0.68, 0.39),
		"office_violet": Kit.emissive(Color("927d9d"), 0.50, 0.33),
	}


func box(key: String, size: Vector3, at: Vector3, solid := false, host: Node3D = null) -> MeshInstance3D:
	var parent := root if host == null else host
	var mesh := Kit.box(parent, size * U, at * U, mats[key])
	if solid:
		solids.append(AABB((at - size * 0.5) * U, size * U))
		add_shape(_body, at * U, size * U)
	return mesh


func add_shape(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	body.add_child(collision)


func line(key: String, a: Vector3, b: Vector3, width: float) -> void:
	Kit.tube(root, a * U, b * U, width * U, mats[key])


func light(at: Vector3, tint: Color, power: float, reach: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	root.add_child(lamp)
	lamp.position = at * U
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.omni_range = reach * U
	lamp.omni_attenuation = 1.35
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = reach * U * 1.55
	lamp.distance_fade_length = reach * U * 0.50
	return lamp


func screen(at: Vector3, size: Vector2, yaw: float, texture: Texture2D, power := 1.0) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = SCREEN_SHADER
	material.set_shader_parameter("media", texture)
	material.set_shader_parameter("power", power)
	var structure := Node3D.new()
	root.add_child(structure)
	structure.position = at * U
	structure.rotation.y = yaw
	box("steel", Vector3(size.x + 0.25, size.y + 0.28, 0.30), Vector3.ZERO, false, structure)
	box("edge", Vector3(size.x + 0.12, 0.055, 0.07), Vector3(0, size.y * 0.5 + 0.055, 0.176), false, structure)
	for x: float in [-1.0, 1.0]:
		box("cladding", Vector3(0.12, size.y * 0.68, 0.18), Vector3(x * size.x * 0.38, 0, -0.21), false, structure)
	return Kit.quad(structure, size * U, Vector3(0, 0, 0.157) * U, material)


func plaque(at: Vector3, yaw: float, caption: String, width: float) -> void:
	var frame := Node3D.new()
	root.add_child(frame)
	frame.position = at * U
	frame.rotation.y = yaw
	box("steel", Vector3(width, 0.46, 0.085), Vector3.ZERO, false, frame)
	box("cool", Vector3(0.085, 0.27, 0.012), Vector3(-width * 0.5 + 0.13, 0, 0.05), false, frame)
	var label := Label3D.new()
	label.text = caption
	label.font_size = 54
	label.pixel_size = 0.0034 * U
	label.outline_size = 0
	label.modulate = Color("cbdce8")
	label.position.z = 0.058 * U
	frame.add_child(label)


func tower(x: float, z: float, length: float, depth: float, height: float, seed: int, solid := true) -> void:
	box("concrete", Vector3(length, height, depth), Vector3(x, height * 0.5, z), solid)
	var side := signf(z)
	if is_zero_approx(side):
		side = 1.0
	var face := z - side * (depth * 0.5 + 0.055)
	var rows := floori((height - 4.0) / 3.3)
	var columns := maxi(2, floori(length / 3.8))
	for row in rows:
		var y := 4.85 + row * 3.3
		box("glass", Vector3(length - 0.62, 1.77, 0.085), Vector3(x, y, face))
		if row % 3 == 0:
			box("cladding", Vector3(length - 0.38, 0.20, 0.29), Vector3(x, y - 1.10, face - side * 0.07))
		for col in columns:
			var v := (row * 17 + col * 13 + seed * 7 + row * col * 3) % 29
			if v >= 11:
				continue
			var p := x + ((float(col) + 0.5) / columns - 0.5) * (length - 0.9)
			var key := "warm" if v < 4 else ("cool" if v < 7 else "dim_window")
			box(key, Vector3(1.04 + 0.16 * (v % 4), 0.78, 0.033), Vector3(p, y - 0.16, face - side * 0.055))
	for offset: float in [-0.46, -0.16, 0.16, 0.46]:
		box("cladding", Vector3(0.29, height - 0.4, 0.38), Vector3(x + offset * length, height * 0.5, face - side * 0.12))
	box("steel", Vector3(length + 0.42, 0.63, depth + 0.40), Vector3(x, height + 0.22, z))


func environment() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = NIGHT_SKY
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("bac3d4")
	env.ambient_light_energy = 0.69
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("42435c")
	env.fog_light_energy = 0.46
	env.fog_density = 0.00090
	env.glow_enabled = true
	env.glow_intensity = 0.32
	env.glow_bloom = 0.10
	env.glow_hdr_threshold = 1.05
	world.environment = env
	root.add_child(world)
	var sky_fill := DirectionalLight3D.new()
	sky_fill.rotation_degrees = Vector3(-36, 121, 0)
	sky_fill.light_color = Color("ccd3eb")
	sky_fill.light_energy = 0.67
	sky_fill.shadow_enabled = true
	sky_fill.directional_shadow_max_distance = 82.0 * U
	root.add_child(sky_fill)


func rain(at: Vector3, half: Vector3, count: int) -> void:
	var streaks := GPUParticles3D.new()
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = half * U
	motion.direction = Vector3(0.12, -1, 0.09).normalized()
	motion.spread = 1.6
	motion.initial_velocity_min = 13.0 * U
	motion.initial_velocity_max = 17.0 * U
	motion.gravity = Vector3(0, -2.7, 0)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.009, 0.26) * U
	var wet := StandardMaterial3D.new()
	wet.albedo_color = Color(0.65, 0.77, 0.96, 0.20)
	wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wet.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wet.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mesh.material = wet
	streaks.amount = count
	streaks.lifetime = 1.26
	streaks.preprocess = 1.0
	streaks.visibility_aabb = AABB(Vector3(-half.x - 6, -24, -half.z - 6) * U, Vector3(half.x * 2 + 12, 28, half.z * 2 + 12) * U)
	streaks.process_material = motion
	streaks.draw_pass_1 = mesh
	streaks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(streaks)
	streaks.position = at * U


static func rect(x0: float, x1: float, z0: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, z0) * U, Vector2(x1, z0) * U,
		Vector2(x1, z1) * U, Vector2(x0, z1) * U])


static func resolve_feet(rig: Node3D, previous: Vector3, solids: Array, sample_floor := Callable()) -> void:
	var wanted: Vector3 = rig.global_position
	var resolved := MoveSolver.solve(previous, wanted, {"solids": solids,
		"radius": 1.10, "height": 3.8, "step_up": 0.4, "clamp_y": Vector2(0, 35)})
	var floor_y := maxf(0.0, MoveSolver.floor_at(resolved, solids, 1.10, previous.y + 0.50))
	if sample_floor.is_valid():
		floor_y = maxf(floor_y, float(sample_floor.call(resolved)))
	if wanted.y > previous.y and resolved.y < wanted.y - 0.025:
		rig.vertical_velocity = 0.0
	if rig.jump_state in ["GROUND", "LANDING"] and resolved.y < floor_y + 0.23:
		resolved.y = floor_y
	elif rig.jump_state == "AIR" and rig.vertical_velocity <= 0.0 and resolved.y <= floor_y + 0.02:
		resolved.y = floor_y
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	elif rig.jump_state in ["GROUND", "LANDING"]:
		rig.jump_state = "AIR"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	rig.ground_height = floor_y
	rig.weapon_xf.origin += resolved - rig.global_position
	rig.global_position = resolved


static func has_left_deck(point: Vector3, deck: AABB) -> bool:
	const GRACE := 0.36 * U
	return point.x < deck.position.x - GRACE or point.x > deck.end.x + GRACE \
		or point.z < deck.position.z - GRACE or point.z > deck.end.z + GRACE
