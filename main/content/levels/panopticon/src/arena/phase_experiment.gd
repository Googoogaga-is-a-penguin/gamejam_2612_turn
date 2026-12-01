extends Node3D
## The shutter controls the observation beam and the core response on both scopes.

const Kit = preload("res://src/arena/kit.gd")
const TECH_MONITOR := preload("res://gfx/tech_monitor.gdshader")
const SHUTTER_X := 1.55
const SHUTTER_HALF_HEIGHT := 1.96
const SHUTTER_DEPTH := 4.55
const SHUTTER_WIDTH := 0.42
const SHUTTER_TRAVEL := 4.25
const SHUTTER_SECONDS := 0.88
const SAMPLE_STEP := 0.05
const SAMPLE_COUNT := 83

var palette: Dictionary
var energy_eye: Node3D
var scope_mesh := ImmediateMesh.new()
var _requested_open := false
var _open_fraction := 0.0
var _spread := 0.0
var _lever: Node3D
var _open_lamp: MeshInstance3D
var _closed_lamp: MeshInstance3D
var _clock := 0.0
var _sample_elapsed := 0.0
var _write_index := 0
var _observation := PackedFloat32Array()
var _response := PackedFloat32Array()
var _optic := Vector3.ZERO
var _source := Vector3.ZERO
var _shutter: Node3D
var _beam: MeshInstance3D
var _stop_hit: MeshInstance3D
var _cyan: StandardMaterial3D
var _scope_red: StandardMaterial3D
var _contact := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 205605
	_cyan = _trace_material(Color("9af8ff"))
	_scope_red = _trace_material(Color("ffc27e"))
	_optic = to_local(energy_eye.observation_surface())
	_build_observer()
	_build_shutter()
	_build_monitor()
	_observation.resize(SAMPLE_COUNT)
	_response.resize(SAMPLE_COUNT)
	reset_experiment()


func _process(dt: float) -> void:
	_clock += dt
	var target := 1.0 if _requested_open else 0.0
	_open_fraction = move_toward(_open_fraction, target, dt / SHUTTER_SECONDS)
	_update_optics()
	var before := _spread
	var response_target := 1.0 if _contact else 0.0
	_spread = move_toward(_spread, response_target, dt / (0.50 if _contact else 0.64))
	if before != _spread:
		energy_eye.set_observation(_spread)
	_update_controls()
	_sample_elapsed += dt
	if _sample_elapsed < SAMPLE_STEP:
		return
	_sample_elapsed = fmod(_sample_elapsed, SAMPLE_STEP)
	var power := 1.0 if _contact else 0.0
	var obs_noise := _rng.randfn(0.0, 0.018 + 0.024 * power)
	var spike := _rng.randf_range(-0.08, 0.08) if _rng.randf() > 0.94 else 0.0
	_observation[_write_index] = clampf(power + obs_noise, -0.08, 1.12)
	var resp_noise := _rng.randfn(0.0, 0.022 + 0.045 * _spread)
	var base_mod := 0.40 + 0.25 * sin(_clock * 23.0) + 0.14 * cos(_clock * 53.0)
	_response[_write_index] = clampf(0.11 + _spread * base_mod + resp_noise + spike * _spread, -0.10, 1.15)
	_write_index = (_write_index + 1) % SAMPLE_COUNT
	_update_scope()


func connect_console(lever: Node3D, open_lamp: MeshInstance3D, closed_lamp: MeshInstance3D) -> void:
	_lever = lever
	_open_lamp = open_lamp
	_closed_lamp = closed_lamp


func toggle_shutter() -> Vector3:
	_requested_open = not _requested_open
	return _shutter.global_position


func reset_experiment() -> void:
	_requested_open = false
	_open_fraction = 0.0
	_spread = 0.0
	_clock = 0.0
	_write_index = 0
	_sample_elapsed = 0.0
	_observation.fill(0.0)
	_response.fill(0.11)
	_update_optics()
	energy_eye.set_observation(0.0)
	_update_controls()
	_update_scope()


func _update_controls() -> void:
	if _lever == null:
		return
	_lever.rotation.x = lerpf(deg_to_rad(-29.0), deg_to_rad(34.0), smoothstep(0.0, 1.0, _open_fraction))
	_open_lamp.material_override = palette["cyan"] if _contact else palette["teal"]
	_closed_lamp.material_override = palette["amber_paint"] if _contact else palette["amber"]


func _build_observer() -> void:
	_source = Vector3(8.25, _optic.y, _optic.z)
	var pedestal := Vector3(10.05, 0, _optic.z)
	_box("dark", Vector3(4.46, 0.48, 4.18), pedestal + Vector3.UP * 0.24)
	_box("frame", Vector3(3.93, 0.42, 3.75), pedestal + Vector3.UP * 0.64)
	for side in [-1.0, 1.0]:
		var leg: Vector3 = pedestal + Vector3(0, _optic.y * 0.5, side * 1.08)
		_box("frame", Vector3(0.87, _optic.y, 0.90), leg)
		_box("metal", Vector3(0.17, _optic.y - 1.18, 0.43), leg + Vector3(0.47, 0.42, 0))
		Kit.tube(self, leg + Vector3(0.48, -2.53, side * 0.59),
			pedestal + Vector3(0.48, _optic.y - 0.7, side * 0.48), 0.15, palette["metal"])
	_box("frame", Vector3(2.30, 1.72, 2.87), _source + Vector3(1.79, 0.00, 0.0))
	_box("metal", Vector3(1.97, 1.29, 2.94), _source + Vector3(1.84, 0.17, 0))
	_box("cyan", Vector3(0.64, 0.118, 0.056), _source + Vector3(2.14, 0.29, 1.50))
	_cylinder("dark", 0.73, 0.97, _source + Vector3(0.42, 0, 0), Vector3(0, 0, PI / 2.0))
	_cylinder("metal", 0.63, 0.19, _source + Vector3(0.03, 0, 0), Vector3(0, 0, PI / 2.0))
	_cylinder("dark", 0.52, 0.18, _source + Vector3(-0.08, 0, 0), Vector3(0, 0, PI / 2.0))
	_cylinder("cyan", 0.38, 0.13, _source + Vector3(-0.15, 0, 0), Vector3(0, 0, PI / 2.0))
	_source.x -= 0.23
	_beam = _cylinder("cyan", 0.075, 1.0, _source)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stop_hit = _cylinder("cyan", 0.20, 0.025, _source, Vector3(0, 0, PI / 2.0))
	_stop_hit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_shutter() -> void:
	var base := Vector3(SHUTTER_X, 0, _optic.z)
	var top := _optic.y + SHUTTER_TRAVEL + SHUTTER_HALF_HEIGHT + 0.46
	for side in [-1.0, 1.0]:
		var pillar: Vector3 = base + Vector3(0, 0, side * (SHUTTER_DEPTH * 0.5 + 0.15))
		_box("dark", Vector3(1.49, 0.39, 1.20), pillar + Vector3.UP * 0.20)
		_box("frame", Vector3(0.63, top, 0.49), pillar + Vector3.UP * (top * 0.5))
		_box("metal", Vector3(0.23, top - 1.03, 0.15), pillar + Vector3(0.27, top * 0.52, 0))
		for fraction in [0.16, 0.56, 0.91]:
			_box("dark", Vector3(0.84, 0.44, 0.67), pillar + Vector3.UP * (top * float(fraction)))
	_box("frame", Vector3(1.64, 0.66, SHUTTER_DEPTH + 1.15), base + Vector3.UP * top)
	_box("metal", Vector3(0.74, 0.23, SHUTTER_DEPTH + 0.78), base + Vector3.UP * (top - 0.40))
	_shutter = Node3D.new()
	_shutter.name = "OpticalShutter"
	_shutter.position = base
	add_child(_shutter)
	_box("dark", Vector3(SHUTTER_WIDTH, SHUTTER_HALF_HEIGHT * 2.0, SHUTTER_DEPTH), Vector3.ZERO, _shutter)
	for side in [-1.0, 1.0]:
		_box("metal", Vector3(0.10, 3.39, 3.50), Vector3(side * 0.224, 0, 0), _shutter)
		_box("frame", Vector3(0.10, 3.03, 3.16), Vector3(side * 0.278, 0, 0), _shutter)
		for y in [-1.34, 1.34]:
			_box("metal", Vector3(0.083, 0.076, 2.98), Vector3(side * 0.328, y, 0), _shutter)
		for y in [-0.69, 0.69]:
			_box("dark", Vector3(0.055, 0.095, 2.90), Vector3(side * 0.328, y, 0), _shutter)
		for z in [-1.27, 1.27]:
			_box("amber_paint", Vector3(0.056, 0.24, 0.37), Vector3(side * 0.332, -1.22, z), _shutter)
		for i in 4:
			var strip := _box("amber_paint", Vector3(0.057, 0.13, 0.62),
				Vector3(side * 0.334, 0.0, -1.16 + i * 0.77), _shutter)
			strip.rotation.x = deg_to_rad(38.0)
	_box("amber", Vector3(0.13, 0.076, 3.54), Vector3(0, -1.74, 0.00), _shutter)
	_box("amber_paint", Vector3(0.50, 0.10, 0.09), Vector3(0.0, 1.80, 1.96), _shutter)


func _build_monitor() -> void:
	var first_part := get_child_count()
	var at := Vector3(3.96, 2.16, 14.10)
	for side in [-1.0, 1.0]:
		var foot: Vector3 = Vector3(at.x + side * 3.83, 0, at.z - 0.42)
		_box("dark", Vector3(1.46, 0.25, 1.45), foot + Vector3.UP * 0.13)
		_box("frame", Vector3(0.73, 1.51, 0.74), foot + Vector3.UP * 0.86)
	_box("frame", Vector3(10.05, 3.61, 0.66), at)
	_box("metal", Vector3(9.65, 3.22, 0.16), at + Vector3(0, 0, 0.40))
	_box("dark", Vector3(9.31, 3.02, 0.079), at + Vector3(0, 0, 0.51))
	var chart_at := at + Vector3(0.49, 0.02, 0.568)
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = TECH_MONITOR
	bg_mat.set_shader_parameter("mode", 1)
	bg_mat.set_shader_parameter("draw_trace", 0.0)
	bg_mat.set_shader_parameter("seed", 4.2)
	var bg_quad := Kit.quad(self, Vector2(8.65, 2.86), at + Vector3(0.32, 0.01, 0.560), bg_mat)
	bg_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var title_lbl := Label3D.new()
	title_lbl.text = "OPTICS-SCOPE // CH1:OBS  CH2:RESP   BW 4.8GHz   SNR +31.2dB"
	title_lbl.font_size = 48
	title_lbl.pixel_size = 0.0036
	title_lbl.modulate = Color("a2e6ec")
	title_lbl.position = at + Vector3(-0.35, 1.24, 0.578)
	add_child(title_lbl)
	var scale_lbl := Label3D.new()
	scale_lbl.text = "+5V\n 0V\n-5V"
	scale_lbl.font_size = 42
	scale_lbl.pixel_size = 0.0032
	scale_lbl.modulate = Color("76bcc8")
	scale_lbl.position = at + Vector3(-3.65, 0.02, 0.578)
	add_child(scale_lbl)
	var chart := MeshInstance3D.new()
	chart.position = chart_at + Vector3(0, 0, 0.025)
	chart.mesh = scope_mesh
	chart.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(chart)
	# Keep the monitor below the optical axis and let the specimen stay visible from the walkway.
	var base := Vector3(at.x, 0, at.z)
	var fitted := Basis.from_scale(Vector3(0.80, 0.62, 0.82))
	var move := Transform3D(fitted, Vector3(5.08, 0, 10.25) - fitted * base)
	for i in range(first_part, get_child_count()):
		var part: Node3D = get_child(i)
		part.transform = move * part.transform


func _update_optics() -> void:
	_shutter.position.y = _optic.y + SHUTTER_TRAVEL * smoothstep(0.0, 1.0, _open_fraction)
	var blocked := absf(_optic.y - _shutter.position.y) <= SHUTTER_HALF_HEIGHT
	_contact = not blocked
	var target := _optic if _contact else Vector3(SHUTTER_X + 0.372, _optic.y, _optic.z)
	var delta := target - _source
	var core := Basis(Quaternion(Vector3.UP, delta.normalized()))
	_beam.transform = Transform3D(core, (_source + target) * 0.5)
	_beam.scale.y = delta.length()
	_stop_hit.position = target
	_stop_hit.visible = blocked


func _update_scope() -> void:
	scope_mesh.clear_surfaces()
	_channel(_observation, 0.12, 0.91, _cyan)
	_channel(_response, -1.19, 0.92, _scope_red)


func _channel(values: PackedFloat32Array, baseline: float, gain: float, ink: Material) -> void:
	scope_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, ink)
	var dx := 7.66 / float(SAMPLE_COUNT - 1)
	for i in SAMPLE_COUNT - 1:
		var left := Vector3(-3.83 + dx * i, baseline + gain * values[(_write_index + i) % SAMPLE_COUNT], 0)
		var right := Vector3(left.x + dx, baseline + gain * values[(_write_index + i + 1) % SAMPLE_COUNT], 0)
		var edge := Vector3(-(right.y - left.y), dx, 0).normalized() * 0.036
		for point in [left - edge, left + edge, right + edge, left - edge, right + edge, right - edge]:
			scope_mesh.surface_add_vertex(point)
	scope_mesh.surface_end()


func _box(key: String, size: Vector3, at: Vector3, parent: Node3D = null) -> MeshInstance3D:
	return Kit.box(self if parent == null else parent, size, at, palette[key])


func _cylinder(key: String, radius: float, height: float, at: Vector3,
		rotation := Vector3.ZERO) -> MeshInstance3D:
	return Kit.cylinder(self, radius, height, at, palette[key], rotation)


func _trace_material(color: Color) -> StandardMaterial3D:
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	ink.albedo_color = color
	return ink
