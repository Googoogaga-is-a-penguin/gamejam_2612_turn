extends Node3D
## FX preview / acceptance harness (developer tool, not loaded by the level).
##
## Builds a stand-in rooftop + river + traffic city in real metres (converted to
## world units) so the fx module can be judged before city/route/river are done.
## Captures 1600x900 PNGs into /tmp/opencode/rooftop/renders/fx/.
##
## Run (after prepare_game build):
##   DISPLAY=:10 godot --path main res://runtime/vfx/rooftop_parkour/preview.tscn
## Optional user args:
##   --fx-out=<dir>  --fx-mood=storm|neon|deep|monsoon  --fx-rain=0.85
##   --fx-lens=0.55  --fx-freeze=1  --fx-shot=<substring>

const U := 1.0 / 0.547
const FX_SCENE := preload("res://rooftop_parkour/src/fx/fx_root.tscn")
const FACADE := preload("res://rooftop_parkour/src/fx/preview_gfx/test_facade.gdshader")
const WATER := preload("res://rooftop_parkour/src/fx/preview_gfx/test_water.gdshader")
const EMISSIVE := preload("res://rooftop_parkour/src/fx/preview_gfx/test_emissive.gdshader")

const A_TOP := Vector3(0.0, 80.0, 1800.0)
const B_TOP := Vector3(0.0, 75.0, 1876.0)
const C_TOP := Vector3(0.0, 77.0, 1968.0)
const RIVER_Y := -8.0
const RIVER_Z0 := 2000.0
const RIVER_Z1 := 3000.0

var _args := {}
var _out := "/tmp/opencode/rooftop/renders/fx"
var _level_root: Node3D
var _fx: Node3D
var _cam: Camera3D
var _player: Node3D
var _emissive_mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()

var _shots: Array = []


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", false, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""


func _ready() -> void:
	_rng.seed = 20261130
	_out = String(_args.get("fx-out", _out))
	DirAccess.make_dir_recursive_absolute(_out)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var win := get_window()
	win.size = Vector2i(1600, 900)
	win.position = Vector2i(60, 40)

	_cam = Camera3D.new()
	_cam.name = "PreviewCam"
	_cam.near = 0.1
	_cam.far = 22000.0
	_cam.fov = 65.0
	_cam.current = true
	add_child(_cam)

	_level_root = Node3D.new()
	_level_root.name = "PreviewLevel"
	add_child(_level_root)

	_build_mock_world()
	_build_lights()

	_player = Node3D.new()
	_player.name = "PlayerAnchor"
	_player.position = A_TOP * U + Vector3(0.0, 0.02, 0.0)
	_level_root.add_child(_player)

	_fx = FX_SCENE.instantiate()
	_level_root.add_child(_fx)
	_fx.setup({"player": _player, "cam": null})
	if _args.has("fx-mood"):
		_fx.set_night_mood(String(_args["fx-mood"]))
	if _args.has("fx-rain"):
		_fx.set_rain(float(_args["fx-rain"]))
	if _args.has("fx-lens"):
		_fx.set_lens_drops(float(_args["fx-lens"]))
	_fx.add_light_glow(Vector3(-30.0, 84.0, 1988.0) * U, Color(1.0, 0.16, 0.45), 9.0 * U, 0.45, 0.15)
	_fx.add_light_glow(Vector3(31.0, 85.0, 1986.0) * U, Color(0.20, 0.75, 1.0), 8.0 * U, 0.40, 0.10)
	_fx.add_light_glow(Vector3(120.0, 90.0, 4500.0) * U, Color(1.0, 0.22, 0.55), 11.0 * U, 0.40, 0.20)
	_fx.add_light_glow(Vector3(-120.0, 82.0, 4200.0) * U, Color(0.20, 0.80, 1.0), 10.0 * U, 0.38, 0.20)

	_shots = _make_shots()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	# Simulate the capture harness: freeze the level subtree (fx must stay alive
	# via PROCESS_MODE_ALWAYS and follow the capture camera).
	var freeze := String(_args.get("fx-freeze", "1")) not in ["0", "false", "no", ""]
	if freeze:
		_level_root.process_mode = Node.PROCESS_MODE_DISABLED
		print("[fx-preview] level subtree frozen")

	var filter := String(_args.get("fx-shot", ""))
	for shot in _shots:
		if filter != "" and not String(shot["name"]).contains(filter):
			continue
		await _capture(shot)
	print("[fx-preview] done -> ", _out)
	get_tree().quit(0)


# ------------------------------------------------------------------ mock city

func _build_mock_world() -> void:
	var facade := ShaderMaterial.new()
	facade.shader = FACADE
	_emissive_mat = ShaderMaterial.new()
	_emissive_mat.shader = EMISSIVE
	_emissive_mat.set_shader_parameter("gain", 1.0)

	var box := BoxMesh.new()
	box.size = Vector3.ONE

	var transforms: Array = []
	var colors: Array = []
	_add_tower_run(transforms, colors, 260, -2000.0, 2000.0, 0.0, 1990.0,
		22.0, 62.0, 30.0, 170.0, 0.45, 0.10)
	_add_tower_run(transforms, colors, 360, -2000.0, 2000.0, 3000.0, 6000.0,
		26.0, 74.0, 55.0, 360.0, 0.22, 0.55)
	_add_tower_run(transforms, colors, 190, -2000.0, 2000.0, 6000.0, 7950.0,
		30.0, 80.0, 70.0, 330.0, 0.12, 0.30)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MockTowers"
	mmi.multimesh = mm
	mmi.material_override = facade
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_level_root.add_child(mmi)

	# central tower
	var central := MeshInstance3D.new()
	central.name = "CentralTower"
	var cb := BoxMesh.new()
	cb.size = Vector3(60.0, 660.0, 60.0) * U
	central.mesh = cb
	central.position = Vector3(0.0, 330.0, 5450.0) * U
	central.material_override = facade
	_level_root.add_child(central)
	var beacon := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(8.0, 8.0, 8.0) * U
	beacon.mesh = bb
	beacon.position = Vector3(0.0, 668.0, 5450.0) * U
	beacon.material_override = _emissive_mat
	_level_root.add_child(beacon)

	# route rooftops
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.085, 0.090, 0.105)
	roof_mat.roughness = 0.22
	roof_mat.metallic = 0.10
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.045, 0.047, 0.052)
	concrete.roughness = 0.62

	_roof(_level_root, "RoofA", Vector3(60.0, 80.0, 60.0), Vector3(0.0, 40.0, 1800.0), roof_mat)
	_roof(_level_root, "PenthouseA", Vector3(12.0, 5.0, 10.0), Vector3(8.0, 82.5, 1806.0), concrete)
	_roof(_level_root, "DeckB", Vector3(15.0, 2.0, 80.0), Vector3(0.0, 74.0, 1876.0), roof_mat)
	_roof(_level_root, "TowerB", Vector3(15.0, 232.0, 80.0), Vector3(0.0, 203.0, 1876.0), facade)
	_roof(_level_root, "Bridge", Vector3(8.0, 1.2, 8.0), Vector3(0.0, 75.4, 1932.0), roof_mat)
	_roof(_level_root, "RoofC", Vector3(40.0, 77.0, 40.0), Vector3(0.0, 38.5, 1968.0), roof_mat)
	_roof(_level_root, "MastC", Vector3(0.6, 18.0, 0.6), Vector3(-16.0, 86.0, 1982.0), concrete)

	# ground + river
	var ground := MeshInstance3D.new()
	var gp := PlaneMesh.new()
	gp.size = Vector2(9000.0, 18000.0) * U
	ground.mesh = gp
	ground.position = Vector3(0.0, 0.0, 4000.0) * U
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.020, 0.022, 0.026)
	gm.roughness = 0.55
	ground.material_override = gm
	_level_root.add_child(ground)

	var river := MeshInstance3D.new()
	var rp := PlaneMesh.new()
	rp.size = Vector2(4000.0, 1000.0) * U
	river.mesh = rp
	river.position = Vector3(0.0, RIVER_Y, (RIVER_Z0 + RIVER_Z1) * 0.5) * U
	var wm := ShaderMaterial.new()
	wm.shader = WATER
	river.material_override = wm
	_level_root.add_child(river)

	# neon slabs against the upper-city facades
	var neon_xf: Array = []
	var neon_col: Array = []
	var palette := [Color(1.0, 0.16, 0.42), Color(0.15, 0.85, 1.0),
		Color(1.0, 0.52, 0.12), Color(0.75, 0.20, 1.0), Color(0.25, 1.0, 0.65)]
	for i in 46:
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var x := side * _rng.randf_range(55.0, 190.0)
		var z := _rng.randf_range(3020.0, 5950.0)
		var y := _rng.randf_range(25.0, 190.0)
		var sz := Vector3(_rng.randf_range(1.2, 3.5), _rng.randf_range(5.0, 20.0), 0.8)
		neon_xf.append(Transform3D(Basis.IDENTITY.scaled(sz * U), Vector3(x, y, z) * U))
		neon_col.append(palette[i % palette.size()] * _rng.randf_range(0.7, 1.5))
	var neon_mm := _multimesh(box, neon_xf, neon_col, _emissive_mat)
	neon_mm.name = "MockNeon"
	_level_root.add_child(neon_mm)

	# street lamps + car lights
	var lamp_xf: Array = []
	var lamp_col: Array = []
	for i in 1400:
		var z := _rng.randf_range(20.0, 1980.0) if _rng.randf() < 0.45 else _rng.randf_range(3060.0, 5960.0)
		var x := _rng.randf_range(-1950.0, 1950.0)
		var y := _rng.randf_range(3.0, 9.0)
		lamp_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.5 * U), Vector3(x, y, z) * U))
		lamp_col.append(Color(1.0, 0.60, 0.25) if _rng.randf() < 0.6 else Color(0.35, 0.65, 1.0))
	var lamp_mm := _multimesh(box, lamp_xf, lamp_col, _emissive_mat)
	lamp_mm.name = "MockLamps"
	_level_root.add_child(lamp_mm)

	var car_xf: Array = []
	var car_col: Array = []
	for i in 130:
		var x := _rng.randf_range(-1700.0, 620.0)
		var z := 1995.0 + _rng.randf_range(-4.0, 4.0)
		var y := 62.0 + _rng.randf_range(-0.5, 0.5)
		car_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.0, 1.4, 7.0) * U), Vector3(x, y, z) * U))
		car_col.append(Color(1.0, 0.35, 0.10))
	for i in 110:
		var x := _rng.randf_range(-180.0, 180.0)
		var z := _rng.randf_range(3200.0, 5900.0)
		var y := _rng.randf_range(58.0, 130.0)
		car_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.0, 1.4, 7.0) * U), Vector3(x, y, z) * U))
		car_col.append(Color(1.0, 0.55, 0.18) if _rng.randf() < 0.7 else Color(0.45, 0.70, 1.0))
	var car_mm := _multimesh(box, car_xf, car_col, _emissive_mat)
	car_mm.name = "MockTraffic"
	_level_root.add_child(car_mm)


func _add_tower_run(xf: Array, cols: Array, count: int, x0: float, x1: float,
		z0: float, z1: float, wmin: float, wmax: float,
		hmin: float, hmax: float, warm: float, cool: float) -> void:
	for i in count:
		var w := _rng.randf_range(wmin, wmax)
		var d := _rng.randf_range(wmin, wmax)
		var x := _rng.randf_range(x0 + w, x1 - w)
		var z := _rng.randf_range(z0 + d, z1 - d)
		var h := _rng.randf_range(hmin, hmax)
		# keep A/B/C and the C->river sightline clear
		if z > 1680.0 and z < 2050.0 and absf(x) < 190.0:
			continue
		# keep the upper-city traffic corridor open
		if z > 3300.0 and z < 5000.0 and absf(x) < 95.0:
			continue
		# central tower footprint
		if Vector2(x, z).distance_to(Vector2(0.0, 5450.0)) < 90.0:
			continue
		xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(w, h, d) * U),
			Vector3(x, h * 0.5, z) * U))
		cols.append(Color(warm, cool, _rng.randf()))


func _roof(parent: Node3D, name: String, size_m: Vector3, center_m: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = name
	var bm := BoxMesh.new()
	bm.size = size_m * U
	mi.mesh = bm
	mi.position = center_m * U
	mi.material_override = mat
	parent.add_child(mi)


func _multimesh(mesh: Mesh, xf: Array, cols: Array, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


func _build_lights() -> void:
	var spots := [
		[Vector3(-120.0, 70.0, 4200.0), Color(0.25, 0.85, 1.0), 40.0, 2.0],
		[Vector3(120.0, 75.0, 4500.0), Color(1.0, 0.25, 0.55), 40.0, 2.0],
		[Vector3(0.0, 90.0, 2600.0), Color(1.0, 0.35, 0.18), 50.0, 1.0],
	]
	for s in spots:
		var l := OmniLight3D.new()
		l.position = (s[0] as Vector3) * U
		l.light_color = s[1]
		l.omni_range = float(s[2]) * U
		l.light_energy = float(s[3])
		l.shadow_enabled = false
		l.light_bake_mode = Light3D.BAKE_DISABLED
		_level_root.add_child(l)


# ------------------------------------------------------------------ shots

func _make_shots() -> Array:
	return [
		{"name": "a_roof_forward", "player": A_TOP,
			"pos": Vector3(0.0, 82.5, 1794.0), "look": Vector3(0.0, 68.0, 1955.0), "fov": 64.0},
		{"name": "a_roof_wide", "player": A_TOP,
			"pos": Vector3(16.0, 84.0, 1772.0), "look": Vector3(-10.0, 66.0, 1975.0), "fov": 74.0},
		{"name": "c_roof_river_1", "player": C_TOP,
			"pos": Vector3(0.0, 80.0, 1984.0), "look": Vector3(0.0, 2.0, 2440.0), "fov": 62.0},
		{"name": "c_roof_river_2", "player": C_TOP,
			"pos": Vector3(-15.0, 79.0, 1982.0), "look": Vector3(110.0, 12.0, 2700.0), "fov": 68.0},
		{"name": "upper_traffic_1", "player": Vector3(150.0, 60.0, 4200.0),
			"pos": Vector3(0.0, 64.0, 4050.0), "look": Vector3(0.0, 66.0, 4520.0), "fov": 68.0},
		{"name": "upper_traffic_2", "player": Vector3(150.0, 60.0, 4300.0),
			"pos": Vector3(38.0, 66.0, 4280.0), "look": Vector3(-30.0, 58.0, 4720.0), "fov": 72.0},
	]


func _capture(shot: Dictionary) -> void:
	var p: Vector3 = shot["player"]
	_player.global_position = p * U + Vector3(0.0, 0.03, 0.0)
	_cam.global_position = (shot["pos"] as Vector3) * U
	_cam.look_at((shot["look"] as Vector3) * U, Vector3.UP)
	_cam.fov = float(shot["fov"])
	_cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	# let the rain volume refill after the camera jump
	var wait := float(_args.get("fx-wait", "1.4"))
	if wait > 0.01:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var file := _out.path_join(String(shot["name"]) + ".png")
	var err := img.save_png(file)
	print("[fx-preview] %s %s %s" % [shot["name"], str(img.get_size()), error_string(err)])
