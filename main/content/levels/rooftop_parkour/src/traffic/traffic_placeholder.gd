extends Node3D
## Procedural stand-in vehicle used until src/vehicles/<kind>/<kind>.tscn exists.
##
## Root origin = deck-top centre, local -Z = forward, dimensions in METRES.
## The traffic wrapper scales this node by 1/0.547 so it lines up with the world.
## Visible surfaces all use ShaderMaterial (procedural noise / panel seams /
## normal perturbation) - never a plain StandardMaterial.

const U := 1.0 / 0.547

var vehicle_kind := "truck"
var length_m := 15.0
var width_m := 8.6
var height_m := 4.6
var deck_size_m := Vector2(8.6, 15.0)
var cruise_speed_mps := 16.0

var _engine := 0.55
var _alert := Color(1.0, 0.10, 0.06, 1.0)
var _emissive: ShaderMaterial
var _alert_mat: ShaderMaterial
var _mesh_instance: MeshInstance3D

static var _prim_cache := {}
static var _body_mats := {}


# ------------------------------------------------------------------ shaders
const SH_PAINT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
const SH_GLASS = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_glass.gdshader")
const SH_FLAME = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")
const SH_LIGHT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")


static func _prim(kind: String, key: String, make: Callable) -> Mesh:
	var bucket: Dictionary = _prim_cache.get(kind, {})
	if not bucket.has(key):
		bucket[key] = make.call()
		_prim_cache[kind] = bucket
	return bucket[key]


static func _box(size: Vector3) -> BoxMesh:
	return _prim("box", str(size), func() -> BoxMesh:
		var m := BoxMesh.new()
		m.size = size
		return m) as BoxMesh


static func _cyl(top: float, bottom: float, h: float, seg := 16) -> CylinderMesh:
	return _prim("cyl", "%f_%f_%f_%d" % [top, bottom, h, seg], func() -> CylinderMesh:
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		return m) as CylinderMesh


static func _sphere(r: float, seg := 12, rings := 6) -> SphereMesh:
	return _prim("sph", "%f_%d_%d" % [r, seg, rings], func() -> SphereMesh:
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = seg
		m.rings = rings
		return m) as SphereMesh


static func _torus(inner: float, outer: float, seg := 24, ring_seg := 8) -> TorusMesh:
	return _prim("tor", "%f_%f_%d_%d" % [inner, outer, seg, ring_seg], func() -> TorusMesh:
		var m := TorusMesh.new()
		m.inner_radius = inner
		m.outer_radius = outer
		m.rings = seg
		m.ring_segments = ring_seg
		return m) as TorusMesh


static func _body_material(kind: String) -> ShaderMaterial:
	if _body_mats.has(kind):
		return _body_mats[kind] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = SH_PAINT
	mat.set_shader_parameter("style", 5)
	var tint := Color(0.36, 0.39, 0.44)
	var metallic := 0.78
	var rough := 0.44
	var grime := 0.55
	match kind:
		"truck":
			tint = Color(0.30, 0.34, 0.40)
			metallic = 0.72
			rough = 0.50
			grime = 0.72
		"police":
			tint = Color(0.61, 0.65, 0.71)
			metallic = 0.56
			rough = 0.36
			grime = 0.38
		"sedan":
			tint = Color(0.23, 0.31, 0.35)
			metallic = 0.80
			rough = 0.30
			grime = 0.42
		"luxury":
			tint = Color(0.075, 0.085, 0.105)
			metallic = 0.88
			rough = 0.20
			grime = 0.24
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("metallic", metallic)
	mat.set_shader_parameter("roughness", rough)
	mat.set_shader_parameter("grime", grime)
	_body_mats[kind] = mat
	return mat


static func _glass_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SH_GLASS
	mat.set_shader_parameter("style", 0)
	mat.set_shader_parameter("has_normal", false)
	mat.set_shader_parameter("base_alpha", 0.62)
	mat.set_shader_parameter("rain_amount", 0.4)
	mat.set_shader_parameter("tint_color", Color(0.020, 0.045, 0.062))
	mat.set_shader_parameter("rim_color", Color(0.35, 0.60, 0.75))
	return mat


# ------------------------------------------------------------------ public API
func build(kind: String) -> void:
	vehicle_kind = kind
	match kind:
		"truck":
			length_m = 15.0
			width_m = 8.6
			height_m = 4.6
			deck_size_m = Vector2(8.6, 15.0)
			cruise_speed_mps = 16.0
		"police":
			length_m = 13.0
			width_m = 8.2
			height_m = 3.4
			deck_size_m = Vector2(8.2, 13.0)
			cruise_speed_mps = 18.0
		"sedan":
			length_m = 6.2
			width_m = 3.2
			height_m = 1.9
			deck_size_m = Vector2(3.2, 6.2)
			cruise_speed_mps = 18.0
		"luxury":
			length_m = 6.0
			width_m = 3.2
			height_m = 1.7
			deck_size_m = Vector2(3.2, 6.0)
			cruise_speed_mps = 20.0

	var mesh := _build_near_mesh(kind)
	_emissive = _zone_material(2.3)
	_alert_mat = ShaderMaterial.new()
	_alert_mat.shader = SH_FLAME
	_alert_mat.set_shader_parameter("style", 2)
	_alert_mat.set_shader_parameter("energy", 3.4)
	_alert_mat.set_shader_parameter("intensity", 1.0)
	_alert_mat.set_shader_parameter("dual", 1.0 if kind == "police" else 0.0)

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "Hull"
	_mesh_instance.mesh = mesh
	_mesh_instance.set_surface_override_material(2, _emissive)
	add_child(_mesh_instance)

	if kind == "police":
		var alert := _build_alert_mesh()
		if alert != null:
			var ai := MeshInstance3D.new()
			ai.name = "AlertLights"
			ai.mesh = alert
			ai.set_surface_override_material(0, _alert_mat)
			add_child(ai)


func set_engine(power: float) -> void:
	_engine = clampf(power, 0.0, 1.0)
	if _emissive != null:
		_emissive.set_shader_parameter("engine", _engine)


func set_lod(level: int) -> void:
	if _mesh_instance != null:
		_mesh_instance.visible = level <= 1


func set_alert_color(c: Color) -> void:
	_alert = c
	if _alert_mat != null:
		_alert_mat.set_shader_parameter("color_a", c)
		_alert_mat.set_shader_parameter("color_b", c)
		_alert_mat.set_shader_parameter("dual", 0.0)


# ------------------------------------------------------------------ builder
func _new_tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _put(st: SurfaceTool, mesh: Mesh, pos: Vector3, rot := Vector3.ZERO, scale := Vector3.ONE) -> void:
	var xf := Transform3D(Basis.from_euler(rot).scaled(scale), pos)
	st.append_from(mesh, 0, xf)


func _finish(tools: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var order := ["body", "glass", "emissive"]
	var mats := {
		"body": _body_material(vehicle_kind),
		"glass": _glass_material(),
		"emissive": _zone_material(2.3),
	}
	for key in order:
		if not tools.has(key):
			continue
		var arrays: Array = tools[key].commit_to_arrays()
		if arrays.is_empty() or not (arrays[0] is PackedVector3Array) or arrays[0].is_empty():
			continue
		var idx := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(idx, mats[key])
	return mesh


func _zone_material(power: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SH_FLAME
	mat.set_shader_parameter("style", 3)
	mat.set_shader_parameter("energy", power)
	mat.set_shader_parameter("engine", _engine)
	return mat


func _build_near_mesh(kind: String) -> ArrayMesh:
	var tools := {
		"body": _new_tool(),
		"glass": _new_tool(),
		"emissive": _new_tool(),
	}
	match kind:
		"truck":
			_build_truck(tools)
		"police":
			_build_police(tools)
		"luxury":
			_build_luxury(tools)
		_:
			_build_sedan(tools)
	return _finish(tools)


func _build_truck(tools: Dictionary) -> void:
	var b: SurfaceTool = tools["body"]
	var g: SurfaceTool = tools["glass"]
	var e: SurfaceTool = tools["emissive"]

	# Flat cargo deck, body hangs below y=0.
	_put(b, _box(Vector3(8.6, 0.50, 15.0)), Vector3(0, -0.25, 0))
	_put(b, _box(Vector3(8.9, 0.14, 15.3)), Vector3(0, -0.55, 0))
	for sx in [-1.0, 1.0]:
		_put(b, _box(Vector3(0.18, 0.20, 14.4)), Vector3(sx * 4.30, 0.10, 0.1))
		_put(b, _box(Vector3(0.12, 0.10, 14.0)), Vector3(sx * 4.18, 0.02, 0.1))
	# Main hull, side cargo pods, nose + cab.
	_put(b, _box(Vector3(7.7, 1.90, 13.6)), Vector3(0, -1.55, 0.2))
	for sx in [-1.0, 1.0]:
		_put(b, _box(Vector3(1.05, 1.45, 4.4)), Vector3(sx * 4.12, -1.55, 2.6))
		_put(b, _box(Vector3(0.35, 0.95, 2.2)), Vector3(sx * 4.55, -1.55, 0.4))
		_put(b, _box(Vector3(0.12, 0.62, 2.8)), Vector3(sx * 3.90, -1.48, -5.5))
		_put(b, _box(Vector3(0.22, 0.22, 3.8)), Vector3(sx * 4.48, -0.70, 4.6))
	_put(b, _box(Vector3(6.5, 2.00, 3.4)), Vector3(0, -1.48, -6.3))
	_put(b, _box(Vector3(6.2, 1.15, 1.7)), Vector3(0, -1.15, -7.45), Vector3(-0.34, 0, 0))
	_put(b, _box(Vector3(6.0, 0.55, 0.60)), Vector3(0, -2.35, -7.62))
	_put(b, _box(Vector3(2.3, 0.50, 0.14)), Vector3(0, -1.62, -8.18))
	# Cab glass.
	_put(g, _box(Vector3(5.5, 1.10, 0.15)), Vector3(0, -1.02, -8.03), Vector3(-0.22, 0, 0))
	for sx in [-1.0, 1.0]:
		_put(g, _box(Vector3(0.14, 0.86, 2.0)), Vector3(sx * 3.35, -1.00, -6.05))
		_put(g, _box(Vector3(0.14, 0.55, 1.2)), Vector3(sx * 3.86, -1.20, -4.15))
	# Two big down-thrusters with rings and flame discs.
	for sx in [-1.0, 1.0]:
		var x: float = sx * 2.72
		_put(b, _cyl(1.62, 1.40, 2.35, 20), Vector3(x, -3.22, 3.9))
		_put(b, _cyl(1.90, 1.90, 0.30, 20), Vector3(x, -2.10, 3.9))
		_put(b, _torus(1.62, 1.94, 28, 8), Vector3(x, -4.28, 3.9))
		_put(b, _box(Vector3(0.34, 2.0, 0.34)), Vector3(x, -2.9, 3.9))
		_put(e, _cyl(1.40, 1.40, 0.10, 20), Vector3(x, -4.36, 3.9))
		# Support struts out to the pods.
		_put(b, _box(Vector3(2.0, 0.28, 0.42)), Vector3(x * 0.55, -2.15, 6.2))
	# Rear main engine.
	_put(b, _cyl(1.35, 1.75, 1.55, 20), Vector3(0, -1.75, 7.55), Vector3(PI * 0.5, 0, 0))
	_put(b, _torus(1.25, 1.62, 28, 8), Vector3(0, -1.75, 8.35), Vector3(PI * 0.5, 0, 0))
	_put(e, _cyl(1.22, 1.22, 0.10, 20), Vector3(0, -1.75, 8.42), Vector3(PI * 0.5, 0, 0))
	# Lights.
	for sx in [-1.0, 1.0]:
		_put(e, _box(Vector3(1.75, 0.15, 0.12)), Vector3(sx * 2.20, -0.94, -8.26))
		_put(e, _box(Vector3(1.80, 0.13, 0.12)), Vector3(sx * 2.45, -0.88, 8.12))
		_put(e, _box(Vector3(0.075, 0.075, 5.4)), Vector3(sx * 4.47, -0.62, 0.6))
	# Antenna + rear sensor.
	_put(b, _cyl(0.045, 0.045, 1.6, 6), Vector3(3.7, 0.85, 6.9))
	_put(e, _sphere(0.075, 8, 4), Vector3(3.7, 1.72, 6.9))
	_put(b, _cyl(0.18, 0.24, 0.34, 10), Vector3(-3.5, 0.05, 6.6))


func _build_police(tools: Dictionary) -> void:
	var b: SurfaceTool = tools["body"]
	var g: SurfaceTool = tools["glass"]
	var e: SurfaceTool = tools["emissive"]

	_put(b, _box(Vector3(8.2, 0.46, 13.0)), Vector3(0, -0.23, 0))
	_put(b, _box(Vector3(8.4, 0.12, 13.2)), Vector3(0, -0.49, 0))
	_put(b, _box(Vector3(7.5, 1.55, 11.2)), Vector3(0, -1.32, 0.1))
	_put(b, _box(Vector3(7.0, 0.95, 2.9)), Vector3(0, -0.95, -6.1), Vector3(-0.16, 0, 0))
	_put(b, _box(Vector3(4.2, 0.42, 0.6)), Vector3(0, -0.52, -7.62))
	for sx in [-1.0, 1.0]:
		_put(b, _box(Vector3(0.30, 0.62, 3.2)), Vector3(sx * 3.72, -1.28, 3.6))
		_put(b, _box(Vector3(0.18, 0.18, 4.6)), Vector3(sx * 3.95, -0.72, 0.4))
		_put(g, _box(Vector3(0.13, 0.52, 4.6)), Vector3(sx * 3.82, -0.55, -2.0))
		_put(g, _box(Vector3(0.13, 0.42, 2.2)), Vector3(sx * 3.82, -0.62, 2.6))
	_put(g, _box(Vector3(6.0, 0.72, 0.14)), Vector3(0, -0.58, -7.40), Vector3(-0.30, 0, 0))
	# Low light bar at the very front of the deck (does not block standing).
	_put(b, _box(Vector3(5.2, 0.10, 0.42)), Vector3(0, 0.03, -5.35))
	# Rear mast and sensor globe.
	_put(b, _cyl(0.10, 0.14, 2.0, 8), Vector3(0, 0.95, 5.55))
	_put(b, _cyl(0.26, 0.30, 0.18, 10), Vector3(0, 0.02, 5.55))
	# Four corner ring thrusters + rear main engine.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := Vector3(sx * 3.25, -1.55, sz * 4.05)
			_put(b, _cyl(0.92, 0.80, 1.25, 16), p)
			_put(b, _torus(0.90, 1.14, 20, 6), p + Vector3(0, -0.62, 0))
			_put(e, _cyl(0.76, 0.76, 0.08, 16), p + Vector3(0, -0.66, 0))
	_put(b, _cyl(1.15, 1.45, 1.35, 18), Vector3(0, -1.42, 6.85), Vector3(PI * 0.5, 0, 0))
	_put(b, _torus(1.10, 1.38, 24, 6), Vector3(0, -1.42, 7.55), Vector3(PI * 0.5, 0, 0))
	_put(e, _cyl(1.05, 1.05, 0.08, 18), Vector3(0, -1.42, 7.62), Vector3(PI * 0.5, 0, 0))
	# Lights.
	for sx in [-1.0, 1.0]:
		_put(e, _box(Vector3(1.55, 0.14, 0.11)), Vector3(sx * 2.20, -0.72, -7.60))
		_put(e, _box(Vector3(1.60, 0.12, 0.11)), Vector3(sx * 2.35, -0.70, 5.72))
	_put(e, _box(Vector3(2.0, 0.07, 0.07)), Vector3(0, -0.20, 6.70))


func _build_sedan(tools: Dictionary) -> void:
	var b: SurfaceTool = tools["body"]
	var g: SurfaceTool = tools["glass"]
	var e: SurfaceTool = tools["emissive"]

	_put(b, _box(Vector3(2.9, 0.55, 5.8)), Vector3(0, -0.72, 0))
	_put(b, _box(Vector3(2.55, 0.55, 1.3)), Vector3(0, -0.95, -3.05), Vector3(0.20, 0, 0))
	_put(b, _box(Vector3(2.45, 0.42, 1.1)), Vector3(0, -0.95, 3.0), Vector3(-0.22, 0, 0))
	_put(b, _box(Vector3(2.30, 0.10, 2.5)), Vector3(0, 0.01, 0.15))
	_put(g, _box(Vector3(2.36, 0.62, 2.45)), Vector3(0, -0.30, 0.15))
	_put(g, _box(Vector3(2.10, 0.62, 0.12)), Vector3(0, -0.60, -1.10), Vector3(0.30, 0, 0))
	_put(g, _box(Vector3(2.10, 0.52, 0.12)), Vector3(0, -0.64, 1.42), Vector3(-0.28, 0, 0))
	for sx in [-1.0, 1.0]:
		_put(b, _box(Vector3(0.16, 0.12, 3.9)), Vector3(sx * 1.45, -0.50, 0))
		for sz in [-1.0, 1.0]:
			var p := Vector3(sx * 1.05, -1.02, sz * 1.95)
			_put(b, _cyl(0.34, 0.28, 0.52, 12), p)
			_put(b, _torus(0.32, 0.42, 14, 5), p + Vector3(0, -0.27, 0))
			_put(e, _cyl(0.27, 0.27, 0.06, 12), p + Vector3(0, -0.30, 0))
		_put(e, _box(Vector3(0.62, 0.10, 0.09)), Vector3(sx * 0.85, -0.82, -3.02))
		_put(e, _box(Vector3(0.66, 0.09, 0.09)), Vector3(sx * 0.90, -0.80, 3.02))
		_put(e, _box(Vector3(0.05, 0.05, 2.4)), Vector3(sx * 1.47, -0.62, 0.1))


func _build_luxury(tools: Dictionary) -> void:
	var b: SurfaceTool = tools["body"]
	var g: SurfaceTool = tools["glass"]
	var e: SurfaceTool = tools["emissive"]

	_put(b, _box(Vector3(2.5, 0.42, 5.5)), Vector3(0, -0.55, 0), Vector3(0.02, 0, 0))
	_put(b, _box(Vector3(2.1, 0.44, 1.7)), Vector3(0, -0.54, -2.95), Vector3(0.16, 0, 0))
	_put(b, _box(Vector3(1.9, 0.30, 1.4)), Vector3(0, -0.60, 2.85), Vector3(-0.14, 0, 0))
	_put(b, _box(Vector3(1.6, 0.10, 2.4)), Vector3(0, -0.10, 0.35), Vector3(-0.02, 0, 0))
	_put(g, _box(Vector3(1.85, 0.34, 2.1)), Vector3(0, -0.30, 0.30), Vector3(-0.05, 0, 0))
	for sx in [-1.0, 1.0]:
		_put(b, _box(Vector3(0.16, 0.30, 3.9)), Vector3(sx * 1.20, -0.62, 0), Vector3(0, 0, sx * 0.20))
		_put(e, _box(Vector3(0.55, 0.07, 0.08)), Vector3(sx * 0.72, -0.76, -2.72))
		_put(e, _box(Vector3(0.55, 0.06, 0.08)), Vector3(sx * 0.78, -0.75, 2.66))
		_put(e, _box(Vector3(0.04, 0.04, 3.2)), Vector3(sx * 1.24, -0.68, 0.0))
	for i in 6:
		var a := float(i) / 6.0 * TAU
		var p := Vector3(cos(a) * 0.92, -0.90, sin(a) * 2.15)
		_put(e, _cyl(0.20, 0.20, 0.05, 10), p)


func _build_alert_mesh() -> ArrayMesh:
	var st := _new_tool()
	_put(st, _box(Vector3(5.15, 0.095, 0.38)), Vector3(0, 0.075, -5.35))
	_put(st, _sphere(0.17, 10, 5), Vector3(0, 1.98, 5.55))
	for sx in [-1.0, 1.0]:
		_put(st, _box(Vector3(0.05, 0.05, 5.2)), Vector3(sx * 3.99, -0.78, 0.4))
	var arrays: Array = st.commit_to_arrays()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _alert_mat)
	return mesh


# ------------------------------------------------------------------ far meshes
static func far_mesh(kind: String) -> ArrayMesh:
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"truck":
			_far_box(body, Vector3(8.4, 2.8, 14.6), Vector3(0, -1.55, 0))
			_far_box(body, Vector3(6.6, 1.5, 3.2), Vector3(0, -0.9, -6.5))
			for sx in [-1.0, 1.0]:
				_far_box(body, Vector3(2.4, 2.6, 2.4), Vector3(sx * 2.7, -3.0, 3.9))
				_far_disc(glow, 1.30, Vector3(sx * 2.7, -4.35, 3.9))
				_far_box(glow, Vector3(1.8, 0.22, 0.14), Vector3(sx * 2.2, -0.9, -8.25))
				_far_box(glow, Vector3(0.14, 0.14, 11.2), Vector3(sx * 4.24, -0.70, 0.2))
				_far_box(glow, Vector3(1.9, 0.22, 0.14), Vector3(sx * 2.2, -0.9, 8.15))
		"police":
			_far_box(body, Vector3(8.0, 2.1, 13.0), Vector3(0, -1.18, 0))
			_far_box(body, Vector3(6.8, 0.95, 3.0), Vector3(0, -0.7, -6.2))
			_far_box(glow, Vector3(4.8, 0.14, 0.34), Vector3(0, 0.04, -5.3))
			_far_disc(glow, 1.05, Vector3(0, -1.35, 6.95))
			for sx in [-1.0, 1.0]:
				_far_box(glow, Vector3(0.14, 0.14, 9.6), Vector3(sx * 4.02, -0.8, 0.3))
				for sz in [-1.0, 1.0]:
					_far_disc(glow, 0.72, Vector3(sx * 3.2, -2.2, sz * 4.0))
		"luxury":
			_far_box(body, Vector3(2.5, 0.55, 5.5), Vector3(0, -0.6, 0))
			_far_box(body, Vector3(2.0, 0.4, 2.0), Vector3(0, -0.2, -1.9), Vector3(0, 0, 0.22))
			_far_box(body, Vector3(1.8, 0.3, 1.8), Vector3(0, -0.35, 2.3))
			for sx in [-1.0, 1.0]:
				_far_box(glow, Vector3(0.55, 0.12, 0.12), Vector3(sx * 0.75, -0.72, -2.78))
				_far_box(glow, Vector3(0.65, 0.12, 0.12), Vector3(sx * 0.78, -0.72, 2.75))
				_far_box(glow, Vector3(0.06, 0.06, 3.6), Vector3(sx * 1.24, -0.68, 0.0))
			for i in 4:
				var a := float(i) / 4.0 * TAU + 0.4
				_far_disc(glow, 0.24, Vector3(cos(a) * 0.9, -0.92, sin(a) * 2.0))
		_:
			_far_box(body, Vector3(2.9, 0.85, 5.8), Vector3(0, -0.7, 0))
			_far_box(body, Vector3(2.3, 0.55, 2.5), Vector3(0, -0.3, 0.2))
			for sx in [-1.0, 1.0]:
				_far_box(glow, Vector3(0.10, 0.10, 4.4), Vector3(sx * 1.46, -0.62, 0.0))
				for sz in [-1.0, 1.0]:
					_far_disc(glow, 0.25, Vector3(sx * 1.05, -1.08, sz * 1.95))
				_far_box(glow, Vector3(0.9, 0.16, 0.12), Vector3(sx * 0.9, -0.8, -2.96))
				_far_box(glow, Vector3(0.9, 0.16, 0.12), Vector3(sx * 0.9, -0.8, 2.96))

	var mesh := ArrayMesh.new()
	var body_arrays: Array = body.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, body_arrays)
	var mat := ShaderMaterial.new()
	mat.shader = SH_PAINT
	mat.set_shader_parameter("style", 5)
	mat.set_shader_parameter("tint", _far_tint(kind))
	mat.set_shader_parameter("metallic", 0.68)
	mat.set_shader_parameter("roughness", 0.28)
	mat.set_shader_parameter("grime", 0.25)
	mat.set_shader_parameter("clearcoat_amount", 0.60)
	mat.set_shader_parameter("use_instance_color", true)
	mat.set_shader_parameter("instance_variation", 0.35)
	mesh.surface_set_material(0, mat)
	var glow_arrays: Array = glow.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, glow_arrays)
	var gmat := ShaderMaterial.new()
	gmat.shader = SH_FLAME
	gmat.set_shader_parameter("style", 4)
	gmat.set_shader_parameter("glow_color", _far_glow(kind))
	gmat.set_shader_parameter("hot_color", _far_glow(kind))
	gmat.set_shader_parameter("strength", 3.2)
	gmat.set_shader_parameter("radial_power", 1.6)
	gmat.set_shader_parameter("noise_scale", 6.0)
	mesh.surface_set_material(1, gmat)
	return mesh


static func _far_tint(kind: String) -> Color:
	match kind:
		"truck":
			return Color(0.30, 0.34, 0.40)
		"police":
			return Color(0.60, 0.64, 0.70)
		"luxury":
			return Color(0.08, 0.09, 0.11)
		_:
			return Color(0.23, 0.31, 0.35)


static func _far_glow(kind: String) -> Color:
	match kind:
		"police":
			return Color(0.15, 0.40, 1.0)
		"luxury":
			return Color(0.55, 0.75, 1.0)
		_:
			return Color(1.0, 0.42, 0.12)


static func _far_box(st: SurfaceTool, size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> void:
	st.append_from(_box(size), 0, Transform3D(Basis.from_euler(rot), pos))


static func _far_disc(st: SurfaceTool, r: float, pos: Vector3) -> void:
	st.append_from(_cyl(r, r, 0.06, 10), 0, Transform3D(Basis.IDENTITY, pos))
