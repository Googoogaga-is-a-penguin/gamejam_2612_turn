extends Node3D
## Open containment controls. Positive local Z is the operator's side.

const Kit = preload("res://src/arena/kit.gd")
const HOLOGRAM = preload("res://panopticon/gfx/control_hologram.gdshader")

var _palette: Dictionary
var _solids: Array[AABB]
var _screens: Array[ShaderMaterial] = []


func build(palette: Dictionary, solids: Array[AABB]) -> Dictionary:
	_palette = palette
	_solids = solids
	var stand := Vector3(-0.30, 0.0, 3.38)
	var switch_at := Vector3(-0.34, 2.21, 0.82)
	_build_desk()
	var guard := Node3D.new()
	guard.position = switch_at + Vector3(0, 0.15, -0.20)
	add_child(guard)
	_box("frame", Vector3(0.67, 0.11, 0.13), Vector3.ZERO, guard)
	for x in [-0.32, 0.32]:
		_box("metal", Vector3(0.065, 0.059, 0.43), Vector3(x, 0, 0.19), guard)
	_box("glass", Vector3(0.60, 0.027, 0.35), Vector3(0, 0.007, 0.18), guard)
	var key := _box("amber", Vector3(0.250, 0.066, 0.218), switch_at + Vector3.UP * 0.094)
	key.name = "SelfDestructKey"
	_box("dark", Vector3(0.86, 0.082, 0.59), switch_at)
	_box("amber_paint", Vector3(0.74, 0.05, 0.49), switch_at + Vector3.UP * 0.043)
	var archive_at := Vector3(1.00, 2.28, 0.67)
	_box("frame", Vector3(0.67, 0.078, 0.43), archive_at)
	_box("glass", Vector3(0.47, 0.020, 0.29), archive_at + Vector3.UP * 0.05)
	var archive_prompt := _label(self, "F", archive_at + Vector3(0.14, 0.16, 0.43), 0.0052, Color("d1e7e9"))
	archive_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	archive_prompt.hide()
	var display := _build_displays()
	display.merge({
		"stand": transform * stand, "archive_prompt": archive_prompt,
		"indicator": key, "guard": guard,
		"ready_material": _palette["amber"], "active_material": _palette["red"],
		"station_basis": basis, "facing_yaw": rotation.y,
		"switch_aim": transform * (switch_at + Vector3.UP * 0.127),
		"film_camera": transform * Vector3(1.72, 4.64, 8.7),
		"film_target": transform * Vector3(-0.30, 4.95, -1.35),
		"screen_aim": transform * Vector3(0.0, 5.98, -1.36),
	})
	return display


func _build_desk() -> void:
	_chassis("dark", Vector3(5.64, 0.43, 2.17), Vector3(0, 1.94, 0), true)
	_chassis("metal", Vector3(5.42, 0.124, 2.04), Vector3(0, 2.159, 0))
	_chassis("frame", Vector3(5.15, 0.033, 1.80), Vector3(0, 2.228, -0.01))
	_chassis("dark", Vector3(2.61, 0.33, 1.44), Vector3(0, 0.18, -0.11), true)
	_chassis("frame", Vector3(1.93, 1.42, 0.83), Vector3(0, 0.97, -0.31), true)
	_box("teal", Vector3(1.60, 0.86, 0.085), Vector3(0, 0.99, 0.14))
	_box("cyan", Vector3(1.22, 0.035, 0.029), Vector3(0, 0.81, 0.199))
	for side in [-1.0, 1.0]:
		var at := Vector3(side * 4.23, 0, 0.22)
		_chassis("dark", Vector3(2.76, 0.38, 1.84), at + Vector3.UP * 1.94, true)
		_chassis("metal", Vector3(2.58, 0.095, 1.70), at + Vector3.UP * 2.158)
		_chassis("frame", Vector3(2.34, 0.035, 1.49), at + Vector3.UP * 2.217)
		_chassis("frame", Vector3(1.38, 1.74, 1.02), at + Vector3(0.38 * side, 0.87, -0.12), true)
		_box("dark", Vector3(1.11, 0.79, 0.078), at + Vector3(0.38 * side, 0.93, 0.404))
		for i in 6:
			_box("metal", Vector3(0.93, 0.036, 0.041), at + Vector3(0.38 * side, 0.70 + 0.092 * i, 0.452))
		for x in [2.34, 4.30]:
			_projector(Vector3(side * x, 2.28, -0.63 if x < 3.0 else -0.36))
		_bank(at)
		for i in 5:
			_box("cyan" if i < 3 else "amber", Vector3(0.070, 0.024, 0.13),
				at + Vector3(side * (0.20 + i * 0.145), 2.253, -0.16))
		_box("cyan", Vector3(0.91, 0.029, 0.027), at + Vector3(0, 1.955, 0.929))
		Kit.tube(self, at + Vector3(side * 0.36, 0.55, -0.58),
			at + Vector3(side * 0.36, 0.095, -1.23), 0.08, _palette["metal"])
		_chassis("frame", Vector3(0.70, 0.13, 1.35), at + Vector3(side * 0.36, 0.071, -1.70))
		_box("metal", Vector3(0.54, 0.026, 1.15), at + Vector3(side * 0.36, 0.15, -1.70))
		_dial(Vector3(side * 1.93, 2.277, 0.61))
		_box("dark", Vector3(1.26, 0.028, 0.45), Vector3(side * 1.20, 2.255, 0.60))
		for i in 6:
			_box("teal" if i > 3 else "cyan", Vector3(0.092, 0.024, 0.13),
				Vector3(side * 1.20 - 0.39 + i * 0.158, 2.273, 0.61))
	_box("dark", Vector3(2.95, 0.04, 0.75), Vector3(0, 2.261, -0.36))
	for j in 2:
		for i in 15:
			_box("cyan" if i % 4 == j else "teal", Vector3(0.095, 0.021, 0.077),
				Vector3(-1.19 + i * 0.17, 2.286, -0.52 + j * 0.24))


func _bank(at: Vector3) -> void:
	var center := at + Vector3(0, 2.246, 0.35)
	_box("dark", Vector3(1.85, 0.036, 0.73), center)
	for row in 3:
		for column in 8:
			_box("metal" if (row + column) % 5 == 0 else "frame", Vector3(0.142, 0.039, 0.126),
				center + Vector3(-0.731 + column * 0.207, 0.037, -0.22 + row * 0.196))
	_box("cyan", Vector3(0.48, 0.020, 0.022), center + Vector3(-0.55, 0.048, 0.302))


func _dial(at: Vector3) -> void:
	Kit.cylinder(self, 0.217, 0.07, at, _palette["dark"])
	Kit.cylinder(self, 0.153, 0.09, at + Vector3.UP * 0.071, _palette["metal"])
	_box("cyan", Vector3(0.022, 0.022, 0.137), at + Vector3(0, 0.124, 0.028))


func _projector(at: Vector3) -> void:
	_chassis("frame", Vector3(0.73, 0.19, 0.45), at + Vector3.UP * 0.091)
	_box("dark", Vector3(0.59, 0.070, 0.31), at + Vector3.UP * 0.202)
	for i in 5:
		_box("cyan", Vector3(0.065, 0.026, 0.140), at + Vector3(-0.18 + i * 0.09, 0.247, 0.015))


func _build_displays() -> Dictionary:
	var center := _project_panel(Vector3(0.0, 5.98, -1.36), 0.0, Vector2(6.0, 4.05), 0)
	var meters := _project_panel(Vector3(-5.08, 5.02, -0.71), 0.25, Vector2(4.12, 2.90), 1)
	var scope := _project_panel(Vector3(5.08, 5.02, -0.71), -0.25, Vector2(4.12, 2.90), 2)
	_panel_text(center, "MAXWELL'S EYE  //  SYS.MXW-04", Vector2(0, -1.68), 0.0044, Color("c9f8ff"))
	_panel_text(center, "000°   AZIMUTH   360°", Vector2(-1.68, 1.56), 0.0024, Color("7cc6d6"))
	_panel_text(center, "R=1.00  LOCK: ACTIVE", Vector2(1.56, 1.56), 0.0024, Color("7cc6d6"))
	_panel_text(meters, "CONTAINMENT FIELD  //  BUS-A", Vector2(-0.52, 1.15), 0.0029, Color("ace4ec"))
	_panel_text(meters, "0%       25%       50%       75%      100%", Vector2(0.0, -0.66), 0.0020, Color("77becb"))
	_panel_text(meters, "FLUX 4.82T   TEMP 4.2K   CRC OK", Vector2(-0.35, -1.16), 0.0022, Color("84c6d4"))
	_panel_text(scope, "SENSOR WAVEFORM  //  CH1-CH2", Vector2(-0.48, 1.15), 0.0029, Color("ace4ec"))
	_panel_text(scope, "+5V\n 0V\n-5V", Vector2(-1.82, 0.05), 0.0020, Color("77becb"))
	_panel_text(scope, "0ms      10ms      20ms      30ms      40ms", Vector2(0.04, -0.82), 0.0019, Color("77becb"))
	_panel_text(scope, "BW 4.8GHz   SNR +29.6dB", Vector2(-0.55, -1.16), 0.0022, Color("84c6d4"))
	var arming := _panel_text(meters, "SELF-DESTRUCT STANDBY", Vector2(0, -0.94), 0.0033, Color("ebba8a"))
	var trace := _panel_text(scope, "OPTICAL RESPONSE", Vector2(0, -0.94), 0.0033, Color("a4e8ed"))
	var alarm := _box("red", Vector3(0.30, 0.022, 0.025), Vector3(1.49, 1.15, 0.033), meters)
	alarm.hide()
	var projection := ShaderMaterial.new()
	projection.shader = HOLOGRAM
	projection.set_shader_parameter("channel", 3)
	for side in [-1.0, 1.0]:
		_project_light(Vector3(side * 2.34, 2.55, -0.62), Vector3(side * 1.63, 3.98, -1.36), 0.76, projection)
		_project_light(Vector3(side * 4.30, 2.55, -0.35), Vector3(side * 4.95, 3.58, -0.68), 1.03, projection)
	var readouts: Array[Label3D] = []
	for panel: Node3D in [meters, center, scope]:
		for child in panel.get_children():
			if child is Label3D:
				readouts.append(child)
	var warnings: Array[Label3D] = []
	warnings.append_array(_warning_text(meters, "CONTAINMENT ALERT", "CORE OVERLOAD", 0.0050))
	warnings.append_array(_warning_text(center, "CRITICAL EVENT", "SELF-DESTRUCT\nINITIATED", 0.0066))
	warnings.append_array(_warning_text(scope, "EMERGENCY PROTOCOL", "EVACUATE\nIMMEDIATELY", 0.0050))
	return {"arming": arming, "memory_label": trace, "alarm": alarm, "holograms": _screens,
		"readouts": readouts, "warnings": warnings, "projector_material": projection}


func _warning_text(panel: Node3D, header: String, message: String, pixels: float) -> Array[Label3D]:
	var labels := _panel_text(panel, header, Vector2(0.0, 0.64), 0.0029, Color("ff8d7d"))
	labels.append_array(_panel_text(panel, message, Vector2(0.0, -0.03), pixels, Color("fff0e9")))
	for label in labels:
		label.hide()
	return labels


func _panel_text(parent: Node3D, caption: String, at: Vector2, pixels: float, ink: Color) -> Array[Label3D]:
	var front := _label(parent, caption, Vector3(at.x, at.y, 0.033), pixels, ink)
	var back := _label(parent, caption, Vector3(-at.x, at.y, -0.033), pixels, ink)
	back.rotation.y = PI
	return [front, back]


func _project_panel(at: Vector3, yaw: float, size: Vector2, channel: int) -> Node3D:
	var mount := Node3D.new()
	mount.position = at
	mount.rotation.y = yaw
	add_child(mount)
	var ink := ShaderMaterial.new()
	ink.shader = HOLOGRAM
	ink.set_shader_parameter("channel", channel)
	_screens.append(ink)
	var screen := Kit.quad(mount, size, Vector3.ZERO, ink)
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mount


func _project_light(origin: Vector3, end: Vector3, half_width: float, ink: ShaderMaterial) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vertices := [origin - Vector3.RIGHT * 0.15, origin + Vector3.RIGHT * 0.15,
		end + Vector3.RIGHT * half_width, end - Vector3.RIGHT * half_width]
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for index in [0, 2, 1, 0, 3, 2]:
		st.set_uv(uv[index])
		st.add_vertex(vertices[index])
	var fan := MeshInstance3D.new()
	fan.mesh = st.commit()
	fan.material_override = ink
	fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fan)


func _chassis(key: String, size: Vector3, at: Vector3, solid := false) -> void:
	if solid:
		_solids.append(transform * AABB(at - size * 0.5, size))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var x := size.x * 0.5
	var z := size.z * 0.5
	var y := size.y * 0.5
	var cut := minf(x, z) * 0.28
	var edge := minf(y * 0.55, 0.083)
	var outline := PackedVector2Array([
		Vector2(-x + cut, -z), Vector2(x - cut, -z), Vector2(x, -z + cut), Vector2(x, z - cut),
		Vector2(x - cut, z), Vector2(-x + cut, z), Vector2(-x, z - cut), Vector2(-x, -z + cut)])
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	var inset := PackedVector3Array()
	for point in outline:
		lower.append(Vector3(point.x, -y, point.y))
		upper.append(Vector3(point.x, y - edge, point.y))
		inset.append(Vector3(point.x * (1.0 - edge / x), y, point.y * (1.0 - edge / z)))
	for i in outline.size():
		var j := (i + 1) % outline.size()
		for point in [lower[i], lower[j], upper[j], lower[i], upper[j], upper[i],
				upper[i], upper[j], inset[j], upper[i], inset[j], inset[i],
				Vector3.UP * y, inset[i], inset[j], Vector3.DOWN * y, lower[j], lower[i]]:
			st.add_vertex(point)
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = _palette[key]
	mesh.position = at
	add_child(mesh)


func _box(key: String, size: Vector3, at: Vector3, parent: Node3D = null) -> MeshInstance3D:
	return Kit.box(self if parent == null else parent, size, at, _palette[key])


func _label(parent: Node3D, caption: String, at: Vector3, pixels: float, ink: Color) -> Label3D:
	var label := Label3D.new()
	label.text = caption
	label.position = at
	label.font_size = 65
	label.double_sided = false
	label.pixel_size = pixels
	label.outline_size = 1
	label.modulate = ink
	parent.add_child(label)
	return label
