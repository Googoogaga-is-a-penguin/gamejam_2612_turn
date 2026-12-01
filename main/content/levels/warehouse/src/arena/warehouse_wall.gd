extends RefCounted

const Kit := preload("res://src/arena/kit.gd")
const Freight := preload("res://warehouse/src/arena/warehouse_freight.gd")
const Components := preload("res://warehouse/src/arena/warehouse_components.gd")
const U := Freight.U


static func build(root: Node3D, arena: Dictionary, m: Dictionary) -> void:
	arena["wall_devices"] = []
	_inspection(_station(root, "InspectionBench", Vector3(-21.82, 0, -3.13), PI * 0.5), arena, m)
	_vent(_station(root, "VentilationManifold", Vector3(21.83, 0, 3.40), -PI * 0.5), arena, m)
	_service_light(_station(root, "BackroomWorkLights", Vector3(-6.42, 0, 17.83), PI), arena, m)
	for side: float in [-1.0, 1.0]:
		var wall := _station(root, "SideWallInfrastructure", Vector3(side * 21.91, 0, 0), -side * PI * 0.5)
		_services(wall, m, side)
	for at: Vector3 in [Vector3(12.8, 0, 17.86), Vector3(-14.4, 0, -15.61), Vector3(16.7, 0, -15.61)]:
		_distribution_panel(_station(root, "BranchCircuit", at, PI if at.z > 0 else 0.0), m)


static func _inspection(node: Node3D, arena: Dictionary, m: Dictionary) -> void:
	_box(node, Vector3(3.50, 2.57, 0.19), Vector3(0, 1.91, 0.04), m.alloy)
	for x: float in [-1.37, 1.37]:
		_solid(node, arena, Vector3(0.32, 0.81, 0.70), Vector3(x, 0.405, 0.31), m.alloy)
		_box(node, Vector3(0.21, 0.36, 0.045), Vector3(x, 0.43, 0.674), m.rack)
	_solid(node, arena, Vector3(3.78, 0.16, 0.96), Vector3(0, 0.88, 0.41), m.metal)
	_box(node, Vector3(2.78, 0.07, 0.63), Vector3(-0.17, 0.987, 0.40), m.rubber)
	for x: float in [-1.66, 1.66]:
		_box(node, Vector3(0.16, 1.67, 0.59), Vector3(x, 1.82, 0.25), m.rack)
		_box(node, Vector3(0.045, 0.57, 0.025), Vector3(x, 2.07, 0.56), m.violet)
	var samples: Array = []
	var reject_origin := Vector3(-0.14, 1.07, 0.39)
	var reject_carriage := _station(node, "RejectCarriage_anim", reject_origin, 0.0)
	for x: float in [-0.49, 0.21]:
		_box(node, Vector3(0.052, 0.031, 0.66), Vector3(x, 1.025, 0.63), m.steel)
	var reject_light := _lamp(reject_carriage, Vector3(0, 0.23, 0.38), Color("#ffb077"), 1.45, 2.4)
	for i in 3:
		var sample := reject_carriage if i == 1 else _station(node, "SampleTray",
			Vector3(-1.02 + 0.88 * i, 1.07, 0.39), 0)
		Components.cradle(sample, m)
		var part := _station(sample, "Sample", Vector3(0, 0.14 if i == 1 else 0.26, 0), 0.15 * i)
		Components.mesh(part, [2, 3, 4][i], m)
		if i == 1:
			part.scale *= 1.38
		_box(sample, Vector3(0.34, 0.044, 0.074), Vector3(0, -0.006, 0.356), m.dark)
		var sample_led := _box(sample, Vector3(0.28, 0.025, 0.033), Vector3(0, 0.018, 0.373),
			m.amber if i == 1 else m.cyan)
		samples.append(sample_led)
	_box(node, Vector3(2.97, 0.28, 0.48), Vector3(0, 2.62, 0.33), m.dark)
	_box(node, Vector3(2.76, 0.056, 0.10), Vector3(0, 2.61, 0.58), m.metal)
	var scanner := _station(node, "ScanHead_anim", Vector3(-1.16, 2.32, 0.39), 0)
	_box(scanner, Vector3(0.42, 0.42, 0.44), Vector3.ZERO, m.alloy)
	_box(scanner, Vector3(0.20, 0.058, 0.24), Vector3(0, -0.216, 0), m.violet)
	var scan_light := _lamp(scanner, Vector3(0, -0.31, 0.15), Color("#cda3ff"), 1.65, 1.9)
	var trace := _box(node, Vector3(0.062, 0.008, 0.65), Vector3(-1.16, 1.032, 0.39), m.violet)
	_box(node, Vector3(1.93, 0.49, 0.062), Vector3(0.21, 1.87, 0.177), m.screen)
	var bars: Array = []
	for i in 15:
		var height := 0.055 + 0.23 * absf(sin(1.45 * i + 0.5) * cos(i * 0.33))
		bars.append(_box(node, Vector3(0.068, height, 0.018),
			Vector3(-0.57 + i * 0.109, 1.72 + height * 0.5, 0.22), m.violet))
	var device := _control(node, m, Vector3(1.42, 1.095, 0.69), false)
	device.merge({"kind": "scan", "head": scanner, "trace": trace, "light": scan_light,
		"bars": bars, "samples": samples, "reject": reject_carriage, "reject_origin": reject_origin * U,
		"reject_light": reject_light})
	arena["wall_devices"].append(device)
	update(device, 0.0)


static func _vent(node: Node3D, arena: Dictionary, m: Dictionary) -> void:
	_box(node, Vector3(3.20, 1.89, 0.32), Vector3(0, 1.39, 0.14), m.rack)
	_box(node, Vector3(2.92, 1.67, 0.057), Vector3(0, 1.39, 0.327), m.rubber)
	var fans: Array = []
	for x: float in [-0.74, 0.74]:
		var at := Vector3(x, 1.36, 0.39)
		_ring(node, at, 0.63, 0.066, m.metal)
		_ring(node, at + Vector3(0, 0, 0.021), 0.55, 0.018, m.cyan)
		var fan := _station(node, "Impeller_anim", at, 0)
		_axle(fan, Vector3(0, 0, 0.14), 0.113, 0.13, m.metal)
		for i in 7:
			var blade := _station(fan, "ImpellerBlade", Vector3.ZERO, 0)
			blade.rotation.z = TAU * i / 7.0
			var vane := _box(blade, Vector3(0.175, 0.39, 0.063), Vector3(0.04, 0.30, 0.062), m.rack)
			vane.rotation.z = -0.36
		fans.append(fan)
	var flaps: Array = []
	for i in 6:
		var flap := _station(node, "VentLouver_anim", Vector3(0, 0.79 + i * 0.231, 0.69), 0)
		_box(flap, Vector3(2.91, 0.225, 0.053), Vector3.ZERO, m.alloy)
		_box(flap, Vector3(2.83, 0.024, 0.040), Vector3(0, -0.095, 0.035), m.metal)
		flaps.append(flap)
	for x: float in [-1.53, 0.0, 1.53]:
		_solid(node, arena, Vector3(0.089, 1.53, 0.12), Vector3(x, 1.37, 0.76), m.dark)
	for y: float in [0.62, 2.12]:
		_solid(node, arena, Vector3(3.23, 0.11, 0.13), Vector3(0, y, 0.76), m.metal)
	for x: float in [-0.77, 0.77]:
		_box(node, Vector3(0.56, 0.29, 0.36), Vector3(x, 2.45, 0.16), m.dark)
		_pipe(node, Vector3(x, 2.53, 0.21), Vector3(x, 3.72, 0.21), 0.135, m.alloy)
		_box(node, Vector3(0.76, 0.35, 0.39), Vector3(x, 3.81, 0.16), m.rack)
	var streamers: Array = []
	for x: float in [-0.92, 0.70, 1.07]:
		var strip := _station(node, "AirflowRibbon_anim", Vector3(x, 0.63, 0.79), 0)
		_box(strip, Vector3(0.067, 0.24, 0.018), Vector3(0, -0.12, 0.014), m.gold)
		streamers.append(strip)
	var device := _control(node, m, Vector3(1.78, 1.12, 0.48), true)
	device.merge({"kind": "vent", "fans": fans, "flaps": flaps, "streamers": streamers, "airflow": 0.0,
		"haze": _vent_haze(node), "draw": 0.0,
		"light": _lamp(node, Vector3(0, 1.42, 0.79), Color("#65e3e9"), 0.63, 2.15)})
	arena["wall_devices"].append(device)
	update(device, 0.0)


static func _vent_haze(node: Node3D) -> Array[MeshInstance3D]:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	gradient.colors = PackedColorArray([Color(0.64, 0.75, 0.76, 0.35),
		Color(0.53, 0.65, 0.67, 0.13), Color(0.45, 0.56, 0.61, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var mist := StandardMaterial3D.new()
	mist.albedo_texture = texture
	mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mist.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1.34, 0.78) * U
	var clouds: Array[MeshInstance3D] = []
	for i in 10:
		var cloud := MeshInstance3D.new()
		cloud.name = "VentMist%d_anim" % i
		cloud.mesh = quad
		cloud.material_override = mist
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(cloud)
		clouds.append(cloud)
	return clouds


static func _service_light(node: Node3D, arena: Dictionary, m: Dictionary) -> void:
	_box(node, Vector3(6.76, 3.38, 0.10), Vector3(0, 1.74, 0.014), m.rack)
	_box(node, Vector3(6.47, 3.10, 0.064), Vector3(0, 1.74, 0.093), m.dark)
	for side: float in [-1.0, 1.0]:
		var x := side * 2.58
		_box(node, Vector3(0.81, 2.83, 0.055), Vector3(x, 1.70, 0.134), m.alloy)
		_box(node, Vector3(0.13, 2.66, 0.09), Vector3(side * 3.15, 1.70, 0.159), m.metal)
		for i in 9:
			_box(node, Vector3(0.50, 0.057, 0.032), Vector3(x, 0.72 + 0.190 * i, 0.167), m.rubber)
		for y: float in [0.45, 2.79]:
			_axle(node, Vector3(x, y, 0.171), 0.054, 0.040, m.steel)
		_box(node, Vector3(0.80, 0.19, 0.15), Vector3(x, 3.40, 0.091), m.alloy)
		_pipe(node, Vector3(x, 3.51, 0.105), Vector3(x, 4.37, 0.105), 0.066, m.rack)
		_box(node, Vector3(0.93, 0.23, 0.21), Vector3(x, 4.42, 0.10), m.alloy)
	var light := _lamp(node, Vector3(0, 2.80, 0.97), Color("#ffd09c"), 0.68, 4.0)
	var emitters: Array = []
	var spots: Array = []
	for x: float in [-1.53, 1.53]:
		_box(node, Vector3(1.11, 0.79, 0.13), Vector3(x, 3.20, 0.07), m.rack)
		var housing := _station(node, "WorkLightHousing", Vector3(x, 3.19, 0.26), 0)
		housing.rotation.x = 0.30
		_box(housing, Vector3(0.86, 0.44, 0.36), Vector3.ZERO, m.dark)
		_box(housing, Vector3(0.62, 0.26, 0.035), Vector3(0, 0, 0.19), m.gold)
		emitters.append(_box(housing, Vector3(0.60, 0.23, 0.026), Vector3(0, 0, 0.214), m.amber))
		var spot := SpotLight3D.new()
		spot.position = Vector3(x, 3.04, 0.56) * U
		spot.rotation.x = -2.52
		spot.light_energy = 4.6
		spot.light_color = Color("#ffd4a6")
		spot.spot_range = 6.6 * U
		spot.spot_angle = 33.0
		spot.spot_attenuation = 0.85
		node.add_child(spot)
		spots.append(spot)
		for bar: float in [-0.24, 0.0, 0.24]:
			_box(housing, Vector3(0.023, 0.31, 0.038), Vector3(bar, 0, 0.24), m.rack)
		_pipe(node, Vector3(x, 3.18, 0.112), Vector3(0, 3.18, 0.112), 0.036, m.copper)
	_box(node, Vector3(0.42, 0.32, 0.24), Vector3(0, 3.18, 0.14), m.dark)
	_pipe(node, Vector3(0, 1.38, 0.123), Vector3(0, 3.03, 0.123), 0.039, m.copper)
	for y: float in [1.73, 2.3, 2.77]:
		_box(node, Vector3(0.14, 0.074, 0.22), Vector3(0, y, 0.09), m.alloy)
	_box(node, Vector3(2.88, 1.02, 0.115), Vector3(0, 0.67, 0.075), m.alloy)
	for i in 8:
		var slat := _box(node, Vector3(0.12, 0.48, 0.032), Vector3(-1.17 + 0.333 * i, 0.54, 0.145), m.rack)
		slat.rotation.z = -0.35
	var device := _control(node, m, Vector3(0, 1.22, 0.19), true)
	device.merge({"kind": "lights", "light": light, "emitters": emitters, "spots": spots,
		"ceiling": arena["service_ceiling"]})
	arena["wall_devices"].append(device)
	update(device, 0.0)


static func _services(node: Node3D, m: Dictionary, side: float) -> void:
	for x: float in [-12.9, 1.6, 9.0]:
		for y: float in [0.48, 1.84]:
			_box(node, Vector3(2.42, 0.66, 0.11), Vector3(x, y, 0.045), m.alloy)
			_box(node, Vector3(2.20, 0.035, 0.044), Vector3(x, y - 0.20, 0.12), m.metal)
			for bolt: float in [-0.96, 0.96]:
				_axle(node, Vector3(x + bolt, y + 0.19, 0.113), 0.035, 0.033, m.steel)
		for i in 7:
			_box(node, Vector3(0.065, 0.29, 0.024), Vector3(x - 0.42 + 0.14 * i, 1.84, 0.11), m.dark)
	for x: float in [-13.7, -6.4, 8.6, 14.13]:
		_box(node, Vector3(0.46, 0.33, 0.24), Vector3(x, 6.23, 0.14), m.dark)
		_box(node, Vector3(0.13, 0.043, 0.02), Vector3(x, 6.23, 0.273), m.cyan if side < 0 else m.violet)
		for offset: float in [-0.115, 0.115]:
			_pipe(node, Vector3(x, 6.23 + offset, 0.15), Vector3(x + 1.08, 6.23 + offset, 0.15), 0.029, m.copper)
			_pipe(node, Vector3(x + 1.08, 6.23 + offset, 0.15),
				Vector3(x + 1.43 + offset, 5.90 + 2.0 * offset, 0.15), 0.029, m.copper)
		_box(node, Vector3(0.31, 0.69, 0.23), Vector3(x + 1.43, 5.77, 0.13), m.rack)


static func _distribution_panel(node: Node3D, m: Dictionary) -> void:
	_box(node, Vector3(3.08, 2.38, 0.15), Vector3(0, 1.66, 0.05), m.alloy)
	_box(node, Vector3(2.82, 1.34, 0.055), Vector3(0, 1.90, 0.135), m.rubber)
	for i in 8:
		var x := -1.12 + i * 0.32
		_box(node, Vector3(0.26, 1.17, 0.10), Vector3(x, 1.89, 0.19), m.rack)
		for y: float in [1.63, 2.17]:
			_axle(node, Vector3(x, y, 0.253), 0.062, 0.034, m.steel)
		_box(node, Vector3(0.093, 0.31, 0.032), Vector3(x, 1.89, 0.255), m.amber if i in [0, 4, 6] else m.dark)
	for x: float in [-1.09, 1.09]:
		_box(node, Vector3(0.31, 0.25, 0.25), Vector3(x, 2.79, 0.15), m.metal)
		_pipe(node, Vector3(x, 2.83, 0.15), Vector3(x, 4.26, 0.15), 0.060, m.copper)
		_box(node, Vector3(0.34, 0.17, 0.22), Vector3(x, 4.29, 0.13), m.dark)


static func _control(node: Node3D, m: Dictionary, at: Vector3, lever: bool) -> Dictionary:
	_box(node, Vector3(0.36, 0.42, 0.16), at, m.dark)
	var mechanism := _station(node, "SwitchMechanism_anim", at + Vector3(0, -0.046, 0.12), 0)
	if lever:
		_axle(mechanism, Vector3.ZERO, 0.068, 0.058, m.metal)
		_box(mechanism, Vector3(0.058, 0.16, 0.055), Vector3(0, 0.072, 0.032), m.steel)
		_box(mechanism, Vector3(0.113, 0.061, 0.075), Vector3(0, 0.138, 0.037), m.gold)
	else:
		_axle(mechanism, Vector3.ZERO, 0.083, 0.059, m.steel)
		_axle(mechanism, Vector3(0, 0, 0.027), 0.058, 0.041, m.violet)
	var status := _box(node, Vector3(0.117, 0.031, 0.025), at + Vector3(0, 0.141, 0.094), m.cyan)
	var grip := Marker3D.new()
	grip.position = (at + Vector3(0, 0.02, 0.273)) * U
	node.add_child(grip)
	return {"control": grip, "switch": mechanism, "status": status, "lever": lever, "target": false, "travel": 0.0}


static func update(device: Dictionary, dt: float) -> void:
	var speed := 0.76 if device["kind"] == "scan" else 1.8
	var travel: float = move_toward(device["travel"], 1.0 if device["target"] else 0.0, dt * speed)
	device["travel"] = travel
	var active: bool = device["target"]
	var mechanism: Node3D = device["switch"]
	if device["lever"]:
		mechanism.rotation.z = lerpf(-0.64, 0.64, travel)
	else:
		mechanism.scale.z = 1.0 - 0.50 * sin(PI * travel)
	device["status"].visible = active
	var light: OmniLight3D = device["light"]
	match device["kind"]:
		"scan":
			var head: Node3D = device["head"]
			var trace: Node3D = device["trace"]
			var scanning := active and travel < 1.0
			head.position.x = lerpf(-1.16, 1.13, smoothstep(0.08, 0.94, travel)) * U
			trace.position.x = head.position.x
			trace.visible = scanning
			light.visible = scanning
			var bars: Array = device["bars"]
			for i in bars.size():
				bars[i].visible = travel >= (i + 1.0) / bars.size() * 0.95
			var samples: Array = device["samples"]
			for i in samples.size():
				samples[i].visible = active and travel >= [0.29, 0.54, 0.80][i]
			var reject: Node3D = device["reject"]
			var presented := smoothstep(0.73, 1.0, travel)
			reject.position = device["reject_origin"] + Vector3.FORWARD * (-0.54 * U * presented)
			device["reject_light"].visible = presented > 0.38
		"vent":
			for flap: Node3D in device["flaps"]:
				flap.rotation.x = -1.21 * travel
			for fan: Node3D in device["fans"]:
				if dt == 0.0:
					fan.rotation.z = 0.0
				else:
					fan.rotate_z(-dt * 11.7 * travel)
			light.visible = travel > 0.16
			device["airflow"] = fposmod(float(device["airflow"]) + dt * 1.6, TAU) if dt > 0.0 else 0.0
			var streamers: Array = device["streamers"]
			for i in streamers.size():
				streamers[i].rotation.x = (0.82 + 0.15 * sin(device["airflow"] * 8.0 + i * 1.4)) * travel
			var draw: float = 0.0 if dt == 0.0 else move_toward(device["draw"], 1.0 if active else 0.0,
				dt * (0.60 if active else 0.42))
			device["draw"] = draw
			var clouds: Array = device["haze"]
			for i in clouds.size():
				var phase: float = device["airflow"] + i * 2.39
				var drift := Vector3(-1.65 + 0.37 * i + 0.24 * sin(phase),
					0.76 + 0.23 * float(i % 4) + 0.12 * cos(phase), 1.16 + 0.34 * (i % 6))
				var fan := Vector3(-0.74 if i < 5 else 0.74, 1.36, 0.72)
				var pull := smoothstep(0.14 + float(i % 4) * 0.06, 0.91, draw)
				clouds[i].position = drift.lerp(fan, pull) * U
				clouds[i].scale = Vector3.ONE * (0.95 + 0.10 * cos(phase)) * lerpf(1.0, 0.18, pull)
				clouds[i].transparency = smoothstep(0.56, 0.95, pull)
				clouds[i].visible = pull < 0.95
		"lights":
			light.visible = travel > 0.3
			for emitter: Node3D in device["emitters"]:
				emitter.visible = light.visible
			for spot: SpotLight3D in device["spots"]:
				spot.visible = light.visible
				spot.light_energy = 4.6 * smoothstep(0.15, 0.80, travel)
			var ceiling: Array = device["ceiling"]
			for i in ceiling.size():
				var power := smoothstep(0.10 + 0.19 * i, 0.38 + 0.19 * i, travel)
				ceiling[i]["light"].light_energy = lerpf(0.45, 2.80, power)
				for strip: MeshInstance3D in ceiling[i]["strips"]:
					strip.visible = power > 0.10


static func _solid(node: Node3D, arena: Dictionary, size: Vector3, at: Vector3,
		mat: Material) -> void:
	_box(node, size, at, mat)
	arena["solids"].append(node.transform * AABB((at - size * 0.5) * U, size * U))


static func _station(parent: Node3D, label: String, at: Vector3, yaw: float) -> Node3D:
	var station := Node3D.new()
	station.name = label
	station.position = at * U
	station.rotation.y = yaw
	parent.add_child(station)
	return station


static func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	return Kit.box(parent, size * U, at * U, mat)


static func _axle(node: Node3D, at: Vector3, radius: float, length: float, mat: Material) -> void:
	Kit.cylinder(node, radius * U, length * U, at * U, mat, Vector3(PI * 0.5, 0, 0))


static func _ring(node: Node3D, at: Vector3, radius: float, tube: float, mat: Material) -> void:
	Kit.torus(node, radius * U, tube * U, at * U, mat, 24).rotation.x = PI * 0.5


static func _pipe(node: Node3D, a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	Kit.tube(node, a * U, b * U, radius * U, mat)


static func _lamp(node: Node3D, at: Vector3, tint: Color, energy: float, reach: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.position = at * U
	lamp.light_color = tint
	lamp.light_energy = energy
	lamp.omni_range = reach * U
	node.add_child(lamp)
	return lamp
