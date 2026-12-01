extends Node3D
## Standalone hero preview for the hauler.
##
## Renders four 1600x900 stills (3/4 front, side, rear, underside thrusters)
## into /tmp/opencode/rooftop/renders/vehicles/truck and writes manifest.json.
## Run with:
##   DISPLAY=:10 godot --path main \
##     <built rooftop_parkour>/vehicles/truck/preview.tscn -- --no-mouse-capture

const TRUCK = preload("res://rooftop_parkour/src/vehicles/truck/truck.tscn")
const Kit = preload("res://rooftop_parkour/src/vehicles/truck/mesh_kit.gd")
const SurfaceNormal = preload("res://rooftop_parkour/src/vehicles/truck/surface_normal.gd")
const PAINT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
const EMISSIVE = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
const RAIN = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_rain.gdshader")

const DEFAULT_OUT := "/tmp/opencode/rooftop/renders/vehicles/truck"

var _cam: Camera3D
var _viewport: SubViewport
var _truck: Node3D
var _out_dir := DEFAULT_OUT
var _size := Vector2i(1600, 900)
var _quit := true
var _shots: Array = [
	{"name": "01_three_quarter", "pos": Vector3(19.5, 4.2, -14.5),
		"target": Vector3(0, -2.2, 1.4), "fov": 44.0},
	{"name": "02_side", "pos": Vector3(25.0, 0.8, 1.0),
		"target": Vector3(0, -2.7, 0.8), "fov": 38.0},
	{"name": "03_rear", "pos": Vector3(-13.0, 6.4, 23.0),
		"target": Vector3(0, -2.6, 3.0), "fov": 46.0},
	{"name": "04_thrusters", "pos": Vector3(11.0, -12.5, 16.5),
		"target": Vector3(0, -4.3, 7.0), "fov": 50.0},
	{"name": "05_engine_full", "pos": Vector3(19.5, 4.2, -14.5),
		"target": Vector3(0, -2.2, 1.4), "fov": 44.0, "engine": 1.0},
	{"name": "06_lod1", "pos": Vector3(25.0, 0.8, 1.0),
		"target": Vector3(0, -2.7, 0.8), "fov": 38.0, "lod": 1},
	{"name": "07_nozzle_detail", "pos": Vector3(8.6, -7.6, 13.8),
		"target": Vector3(2.9, -5.25, 8.0), "fov": 30.0},
]


func _ready() -> void:
	_parse_args()
	_viewport = SubViewport.new()
	_viewport.name = "HeroViewport"
	_viewport.size = _size
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.use_debanding = true
	add_child(_viewport)
	_build_environment()
	_truck = TRUCK.instantiate()
	_viewport.add_child(_truck)
	_truck.set_engine(0.78)
	var deck = _truck.get_node_or_null("Deck")
	var flames = _truck.get_node_or_null("Flames")
	print("[truck preview] deck=%s size=%s flames=%d kind=%s cruise=%.1f tris=%d" % [
		str(deck.position) if deck != null else "MISSING",
		str(_truck.get("deck_size_m")), flames.get_child_count() if flames != null else -1,
		str(_truck.get("vehicle_kind")), float(_truck.get("cruise_speed_mps")),
		int(_truck.get_tri_count())])
	_truck.set_engine(0.15)
	_truck.set_lod(1)
	var hidden := 0
	for mi in _truck.get("_detail_meshes"):
		if not mi.visible:
			hidden += 1
	print("[truck preview] lod1 hidden detail meshes=%d, main meshes=%d, engine=%.2f" % [
		hidden, _truck.get("_main_meshes").size(), float(_truck.get_engine())])
	_truck.set_lod(0)
	_truck.set_engine(0.78)
	var bb := AABB()
	var first := true
	for mi in _truck.find_children("*", "MeshInstance3D", true, false):
		if flames != null and flames.is_ancestor_of(mi):
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		bb = b if first else bb.merge(b)
		first = false
	print("[truck preview] body_aabb=%s size=%s" % [str(bb), str(bb.size)])
	var lows: Array = []
	for mi in _truck.find_children("*", "MeshInstance3D", true, false):
		if flames != null and flames.is_ancestor_of(mi):
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		lows.append([b.position.y, str(mi.get_path())])
	lows.sort()
	for i in mini(5, lows.size()):
		print("[truck preview] low[%d]=%.3f %s" % [i, lows[i][0], lows[i][1]])
	var wide: Array = []
	for mi in _truck.find_children("*", "MeshInstance3D", true, false):
		if flames != null and flames.is_ancestor_of(mi):
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		wide.append([maxf(absf(b.position.x), absf(b.end.x)), str(mi.get_path())])
	wide.sort()
	wide.reverse()
	for i in mini(4, wide.size()):
		print("[truck preview] wide[%d]=%.3f %s" % [i, wide[i][0], wide[i][1]])
	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.near = 0.05
	_cam.far = 600.0
	_cam.fov = 44.0
	_viewport.add_child(_cam)
	_cam.current = true
	_capture.call_deferred()


func _parse_args() -> void:
	for a in OS.get_cmdline_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		var key := kv[0]
		var val := kv[1] if kv.size() > 1 else ""
		if key == "preview-out" and val != "":
			_out_dir = val
		elif key == "preview-hold":
			_quit = false
		elif key == "preview-size" and val.contains("x"):
			var p := val.split("x")
			if p.size() == 2 and p[0].is_valid_int() and p[1].is_valid_int():
				_size = Vector2i(int(p[0]), int(p[1]))
	DirAccess.make_dir_recursive_absolute(_out_dir)


func _build_environment() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("05080f")
	sky_mat.sky_horizon_color = Color("17202c")
	sky_mat.ground_horizon_color = Color("0b0e13")
	sky_mat.ground_bottom_color = Color("040507")
	sky_mat.sky_energy_multiplier = 0.8
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.15
	env.glow_enabled = true
	env.glow_intensity = 0.75
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.4
	env.ssr_enabled = true
	env.ssr_max_steps = 40
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 1.6
	env.ssr_depth_tolerance = 0.4
	env.fog_enabled = true
	env.fog_light_color = Color("141c26")
	env.fog_density = 0.0075
	env.fog_aerial_perspective = 0.5
	world.environment = env
	_viewport.add_child(world)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.rotation_degrees = Vector3(-42.0, -34.0, 0.0)
	moon.light_color = Color("93a9c9")
	moon.light_energy = 0.45
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 90.0
	_viewport.add_child(moon)

	var key := SpotLight3D.new()
	key.name = "WarmKey"
	key.position = Vector3(11.0, 15.0, -12.0)
	key.light_color = Color("ffe4cd")
	key.light_energy = 10.0
	key.spot_range = 70.0
	key.spot_angle = 48.0
	key.spot_attenuation = 1.3
	key.light_size = 1.2
	key.shadow_enabled = true
	_viewport.add_child(key)
	key.look_at(Vector3(0, -2.0, 0), Vector3.UP)

	var cyan := OmniLight3D.new()
	cyan.name = "CyanRim"
	cyan.position = Vector3(-15.0, 3.0, 9.0)
	cyan.light_color = Color("3fd2ff")
	cyan.light_energy = 9.0
	cyan.omni_range = 32.0
	cyan.omni_attenuation = 1.4
	_viewport.add_child(cyan)

	var magenta := OmniLight3D.new()
	magenta.name = "MagentaRim"
	magenta.position = Vector3(14.0, 1.0, 13.0)
	magenta.light_color = Color("ff3f95")
	magenta.light_energy = 7.0
	magenta.omni_range = 30.0
	magenta.omni_attenuation = 1.4
	_viewport.add_child(magenta)

	var under := OmniLight3D.new()
	under.name = "UnderFill"
	under.position = Vector3(0.0, -10.5, 9.0)
	under.light_color = Color("bcd8ff")
	under.light_energy = 3.0
	under.omni_range = 20.0
	_viewport.add_child(under)

	var side_warm := OmniLight3D.new()
	side_warm.name = "SideWarm"
	side_warm.position = Vector3(19.0, 1.2, 2.0)
	side_warm.light_color = Color("ffe7d6")
	side_warm.light_energy = 7.0
	side_warm.omni_range = 36.0
	side_warm.omni_attenuation = 1.3
	_viewport.add_child(side_warm)

	var side_cool := OmniLight3D.new()
	side_cool.name = "SideCool"
	side_cool.position = Vector3(-19.0, 3.0, -1.0)
	side_cool.light_color = Color("a8d6ff")
	side_cool.light_energy = 10.5
	side_cool.omni_range = 36.0
	side_cool.omni_attenuation = 1.3
	_viewport.add_child(side_cool)

	var rear_fill := OmniLight3D.new()
	rear_fill.name = "RearFill"
	rear_fill.position = Vector3(0.0, 6.0, 21.0)
	rear_fill.light_color = Color("dbe8ff")
	rear_fill.light_energy = 6.0
	rear_fill.omni_range = 34.0
	rear_fill.omni_attenuation = 1.4
	_viewport.add_child(rear_fill)

	var front_fill := OmniLight3D.new()
	front_fill.name = "FrontFill"
	front_fill.position = Vector3(0.0, -1.0, -15.0)
	front_fill.light_color = Color("b9d7ff")
	front_fill.light_energy = 8.0
	front_fill.omni_range = 24.0
	front_fill.omni_attenuation = 1.4
	_viewport.add_child(front_fill)

	var pod_rim := OmniLight3D.new()
	pod_rim.name = "PodRim"
	pod_rim.position = Vector3(0.0, -3.6, 17.5)
	pod_rim.light_color = Color("ffc49a")
	pod_rim.light_energy = 8.0
	pod_rim.omni_range = 19.0
	pod_rim.omni_attenuation = 1.4
	_viewport.add_child(pod_rim)

	var pod_key := OmniLight3D.new()
	pod_key.name = "PodKey"
	pod_key.position = Vector3(4.0, -1.2, 7.5)
	pod_key.light_color = Color("ffd9c2")
	pod_key.light_energy = 6.0
	pod_key.omni_range = 13.0
	pod_key.omni_attenuation = 1.5
	_viewport.add_child(pod_key)

	var underlight := OmniLight3D.new()
	underlight.name = "UnderCool"
	underlight.position = Vector3(0.0, -9.5, 10.0)
	underlight.light_color = Color("a8ccff")
	underlight.light_energy = 5.0
	underlight.omni_range = 20.0
	underlight.omni_attenuation = 1.4
	_viewport.add_child(underlight)

	_build_floor()
	_build_neon()
	_build_skyline()


func _build_floor() -> void:
	var normal := SurfaceNormal.texture()
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = PAINT
	floor_mat.set_shader_parameter("style", 3)
	floor_mat.set_shader_parameter("use_vertex_color", false)
	floor_mat.set_shader_parameter("normal_tex", normal)
	floor_mat.set_shader_parameter("paint_col", Color("0a0e13"))
	floor_mat.set_shader_parameter("wear", 0.35)
	floor_mat.set_shader_parameter("rust_amount", 0.15)
	floor_mat.set_shader_parameter("oil_grime", 0.7)
	floor_mat.set_shader_parameter("rough_base", 0.32)
	floor_mat.set_shader_parameter("metal_base", 0.42)
	floor_mat.set_shader_parameter("scale", 1.0)
	floor_mat.set_shader_parameter("seed", 0.31)
	floor_mat.set_shader_parameter("normal_scale", 0.03)
	floor_mat.set_shader_parameter("normal_depth", 0.0)
	floor_mat.set_shader_parameter("pattern", 0)
	var kit = Kit.new(99)
	kit.material("floor", floor_mat)
	kit.begin(0.4, 1.0, false)
	kit.box("floor", Vector3(220.0, 0.3, 220.0), Vector3(0, -12.6, 0))
	kit.commit(_viewport, "Floor")



func _build_skyline() -> void:
	var dark := ShaderMaterial.new()
	dark.shader = PAINT
	dark.set_shader_parameter("style", 3)
	dark.set_shader_parameter("use_vertex_color", false)
	dark.set_shader_parameter("normal_tex", SurfaceNormal.texture())
	dark.set_shader_parameter("paint_col", Color("0e141b"))
	dark.set_shader_parameter("wear", 0.25)
	dark.set_shader_parameter("rust_amount", 0.2)
	dark.set_shader_parameter("oil_grime", 0.5)
	dark.set_shader_parameter("rough_base", 0.55)
	dark.set_shader_parameter("metal_base", 0.3)
	dark.set_shader_parameter("scale", 1.6)
	var towers := [
		[Vector3(-64, 0, -78), Vector3(20, 48, 16)],
		[Vector3(-30, 0, -96), Vector3(16, 64, 14)],
		[Vector3(12, 0, -104), Vector3(22, 42, 18)],
		[Vector3(54, 0, -82), Vector3(18, 56, 18)],
		[Vector3(-70, 0, 42), Vector3(22, 38, 16)],
		[Vector3(62, 0, 54), Vector3(20, 50, 18)],
		[Vector3(10, 0, 88), Vector3(26, 34, 16)],
	]
	var idx := 0
	for t in towers:
		idx += 1
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = t[1]
		mi.mesh = box
		mi.position = t[0] + Vector3(0, -12.6 + t[1].y * 0.5, 0)
		mi.material_override = dark
		_viewport.add_child(mi)
		var sign_mat := ShaderMaterial.new()
		sign_mat.shader = EMISSIVE
		sign_mat.set_shader_parameter("style", 3)
		sign_mat.set_shader_parameter("tint", Color("37d6ff") if idx % 2 == 0 else Color("ff3d96"))
		sign_mat.set_shader_parameter("energy", 0.7)
		sign_mat.set_shader_parameter("lens_rings", 2.0)
		for k in 3:
			var strip := MeshInstance3D.new()
			var sbox := BoxMesh.new()
			sbox.size = Vector3(0.35, t[1].y * (0.2 + 0.06 * k), 0.35)
			strip.mesh = sbox
			strip.position = t[0] + Vector3(
				(-0.5 + k) * t[1].x * 0.55, -12.6 + t[1].y * 0.55, t[1].z * 0.5 + 0.2)
			strip.material_override = sign_mat
			_viewport.add_child(strip)


func _build_neon() -> void:
	var rows := [
		[Vector3(-24, 12, -22), Color("37d6ff"), 2.2, 26.0],
		[Vector3(26, 10, -18), Color("ff3d96"), 1.8, 22.0],
		[Vector3(-30, 8, 18), Color("ffb15a"), 1.4, 18.0],
		[Vector3(32, 14, 24), Color("8b5cff"), 1.6, 24.0],
	]
	for row in rows:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.5, row[3], 0.5)
		mi.mesh = box
		mi.position = row[0]
		var mat := ShaderMaterial.new()
		mat.shader = EMISSIVE
		mat.set_shader_parameter("style", 3)
		mat.set_shader_parameter("tint", row[1])
		mat.set_shader_parameter("energy", 4.0)
		mat.set_shader_parameter("lens_rings", 2.0)
		mi.material_override = mat
		_viewport.add_child(mi)


# ------------------------------------------------------------------- capture
func _capture() -> void:
	await _settle(6)
	print("[truck preview] viewport=%s out=%s" % [str(_viewport.size), _out_dir])
	var manifest := {
		"tool": "truck_preview",
		"vehicle": "truck",
		"engine": Engine.get_version_info(),
		"viewport": [_viewport.size.x, _viewport.size.y],
		"tris": int(_truck.get_tri_count()),
		"shots": [],
	}
	_build_rain()
	var cam_index := 0
	for shot in _shots:
		cam_index += 1
		if shot.has("engine"):
			_truck.set_engine(float(shot["engine"]))
		if shot.has("lod"):
			_truck.set_lod(int(shot["lod"]))
		_apply_shot(shot)
		await _settle(3)
		await RenderingServer.frame_post_draw
		var img := _viewport.get_texture().get_image()
		if img == null or img.is_empty():
			push_error("truck preview: empty viewport image")
			break
		var path := _out_dir.path_join(String(shot["name"]) + ".png")
		var err := img.save_png(path)
		if err != OK:
			push_error("truck preview: cannot save %s (%s)" % [path, error_string(err)])
			break
		var entry := {
			"name": shot["name"],
			"file": path,
			"position": [shot["pos"].x, shot["pos"].y, shot["pos"].z],
			"target": [shot["target"].x, shot["target"].y, shot["target"].z],
			"fov": shot["fov"],
			"pixels": [img.get_size().x, img.get_size().y],
		}
		manifest["shots"].append(entry)
		print("[truck preview] %d/%d %s -> %s (%dx%d)" % [
			cam_index, _shots.size(), shot["name"], path, img.get_size().x, img.get_size().y])
		if shot.has("engine") or shot.has("lod"):
			_truck.set_engine(0.78)
			_truck.set_lod(0)
	var mf := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(manifest, "  ") + "\n")
		mf.close()
	print("[truck preview] done, tris=%d" % int(_truck.get_tri_count()))
	if _quit:
		get_tree().quit(0)


func _build_rain() -> void:
	var rain := GPUParticles3D.new()
	rain.name = "Rain"
	rain.amount = 260
	rain.lifetime = 1.1
	rain.preprocess = 1.0
	rain.explosiveness = 0.0
	rain.randomness = 0.65
	rain.visibility_aabb = AABB(Vector3(-34.0, -22.0, -34.0), Vector3(68.0, 44.0, 68.0))
	rain.position = Vector3(0.0, 12.0, 0.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(26.0, 2.0, 26.0)
	pm.direction = Vector3(0.0, -1.0, 0.0)
	pm.spread = 2.5
	pm.initial_velocity_min = 13.0
	pm.initial_velocity_max = 19.0
	pm.gravity = Vector3(0.0, -4.0, 0.0)
	pm.scale_min = 0.6
	pm.scale_max = 1.1
	rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.012, 0.55)
	var mat := ShaderMaterial.new()
	mat.shader = RAIN
	mat.set_shader_parameter("tint", Color(0.55, 0.68, 0.90))
	mat.set_shader_parameter("energy", 0.12)
	quad.material = mat
	rain.draw_pass_1 = quad
	_viewport.add_child(rain)


func _apply_shot(shot: Dictionary) -> void:
	_cam.fov = float(shot["fov"])
	_cam.global_position = shot["pos"]
	_cam.look_at(shot["target"], Vector3.UP)
	_cam.current = true


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
