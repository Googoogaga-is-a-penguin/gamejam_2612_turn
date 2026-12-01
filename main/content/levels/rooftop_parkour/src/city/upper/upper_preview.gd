extends Node3D
## Standalone upper-city preview.
##
## Builds a two-sided street canyon of near-LOD towers plus a far-LOD skyline so
## the archetypes can be inspected without city-core / the level scene.  Run it
## through the capture harness:
##
##   DISPLAY=:10 godot --path main -- --rooftop-capture \
##     --rooftop-preview=res://runtime/levels/rooftop_parkour/city/upper/upper_preview.tscn ...

const A := preload("res://rooftop_parkour/src/city/upper/upper_archetypes.gd")
const M := preload("res://rooftop_parkour/src/city/upper/upper_materials.gd")
const U := 1.0 / 0.547


func _ready() -> void:
	var mats := M.build()
	for k in mats.keys():
		print("[upper-preview] mat ", k, " kind=", mats[k].get_shader_parameter("kind"))
	_environment()
	_ground(mats)

	var defs := [
		{"x": -95.0, "z": 0.0, "w": 64.0, "d": 58.0, "h": 220.0, "style": 0},
		{"x": 95.0, "z": 20.0, "w": 58.0, "d": 62.0, "h": 260.0, "style": 3},
		{"x": -90.0, "z": 120.0, "w": 72.0, "d": 55.0, "h": 300.0, "style": 4},
		{"x": 92.0, "z": 140.0, "w": 52.0, "d": 60.0, "h": 190.0, "style": 1},
		{"x": -88.0, "z": 240.0, "w": 60.0, "d": 64.0, "h": 340.0, "style": 2},
		{"x": 90.0, "z": 250.0, "w": 68.0, "d": 58.0, "h": 390.0, "style": 0},
		{"x": -95.0, "z": 370.0, "w": 55.0, "d": 55.0, "h": 280.0, "style": 1},
		{"x": 94.0, "z": 380.0, "w": 70.0, "d": 62.0, "h": 430.0, "style": 4},
		{"x": -90.0, "z": 500.0, "w": 66.0, "d": 60.0, "h": 450.0, "style": 3},
		{"x": 88.0, "z": 510.0, "w": 54.0, "d": 56.0, "h": 360.0, "style": 2},
		{"x": -92.0, "z": 620.0, "w": 62.0, "d": 64.0, "h": 400.0, "style": 0},
		{"x": 92.0, "z": 630.0, "w": 72.0, "d": 60.0, "h": 440.0, "style": 5},
	]
	var lights_left := 16
	var all_slots := []
	for i in defs.size():
		var d: Dictionary = defs[i]
		var lot := {
			"center": Vector3(d["x"], 0.0, d["z"]),
			"footprint": Vector2(d["w"], d["d"]),
			"height": d["h"],
			"seed": 3000 + i * 97,
			"zone": "upper",
			"style": d["style"],
		}
		var r: Dictionary = A.build_lot(lot, 1, {"force_near": true})
		_instance_parts(r.get("parts", []), mats)
		for l in r.get("lights", []):
			if lights_left > 0:
				_add_light(l)
				lights_left -= 1
		for s in r.get("billboards", []):
			all_slots.append(s)
		if i < 3:
			for s in r.get("billboards", []):
				print("[upper-preview] lot%d board c=%s n=%s size=%s" % [
					i, str(s.get("center")), str(s.get("normal")), str(s.get("size"))])

	# far skyline: two staggered rows behind the street
	for i in 14:
		var x := -520.0 + float(i) * 78.0
		var z := 820.0 + float(i % 4) * 52.0
		var h := 260.0 + float((i * 53) % 190)
		var lot := {
			"center": Vector3(x, 0.0, z),
			"footprint": Vector2(48.0 + float((i * 7) % 26), 46.0 + float((i * 11) % 24)),
			"height": h,
			"seed": 9000 + i * 41,
			"zone": "upper",
			"style": i % 6,
		}
		var r: Dictionary = A.build_lot(lot, 0, {})
		_instance_parts(r.get("parts", []), mats)
	for i in 10:
		var x := -430.0 + float(i) * 96.0
		var lot := {
			"center": Vector3(x, 0.0, 1120.0 + float((i % 3) * 70)),
			"footprint": Vector2(56.0 + float((i * 9) % 34), 54.0 + float((i * 13) % 28)),
			"height": 330.0 + float((i * 61) % 120),
			"seed": 12000 + i * 23,
			"zone": "upper",
			"style": (i + 2) % 6,
		}
		var r: Dictionary = A.build_lot(lot, 0, {})
		_instance_parts(r.get("parts", []), mats)

	print("[upper-preview] lots=%d near+far, billboards=%d, meshes=%d" % [
		defs.size() + 24, all_slots.size(), get_child_count()])


func _instance_parts(parts: Array, mats: Dictionary) -> void:
	for p in parts:
		var mesh: Mesh = p.get("mesh")
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var key := String(p.get("mat", "concrete"))
		mi.material_override = mats.get(key, mats["concrete"])
		var xf: Transform3D = p.get("xf", Transform3D.IDENTITY)
		mi.transform = Transform3D(xf.basis.scaled(Vector3(U, U, U)), xf.origin * U)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mi)


func _add_light(l: Dictionary) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = l.get("pos", Vector3.ZERO)
	lamp.light_color = l.get("color", Color.WHITE)
	lamp.light_energy = float(l.get("energy", 2.0)) * 0.55
	lamp.omni_range = float(l.get("range", 40.0))
	lamp.omni_attenuation = 1.7
	lamp.light_size = 0.4
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = lamp.omni_range * 2.2
	lamp.distance_fade_length = lamp.omni_range
	add_child(lamp)


func _ground(mats: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4200.0, 3600.0)
	mi.mesh = plane
	mi.material_override = mats["ground_wet"]
	mi.position = Vector3(0.0, -0.02 * U, 620.0 * U)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.006, 0.010, 0.024)
	sm.sky_horizon_color = Color(0.052, 0.043, 0.070)
	sm.ground_bottom_color = Color(0.006, 0.008, 0.014)
	sm.ground_horizon_color = Color(0.050, 0.044, 0.062)
	sm.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.19, 0.28)
	env.ambient_light_energy = 0.16
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.92
	env.glow_enabled = true
	env.glow_intensity = 0.62
	env.glow_strength = 0.85
	env.glow_bloom = 0.10
	env.glow_hdr_threshold = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.055, 0.065, 0.10)
	env.fog_density = 0.0015
	env.fog_sky_affect = 0.45
	env.ssr_enabled = false
	env.ssao_enabled = false
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -32.0, 0.0)
	sun.light_color = Color(0.56, 0.66, 0.88)
	sun.light_energy = 0.10
	sun.shadow_enabled = false
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-68.0, 150.0, 0.0)
	fill.light_color = Color(0.95, 0.52, 0.70)
	fill.light_energy = 0.04
	add_child(fill)
