extends Node3D

const MAX_SPARKS := 120
const LAYER_SAMPLES := 16

var _streaks := ImmediateMesh.new()
var _sparks := MeshInstance3D.new()
var _spark_material := StandardMaterial3D.new()
var _heat_light := OmniLight3D.new()
var _arc := MeshInstance3D.new()
var _arc_material := StandardMaterial3D.new()
var _metal: Array[MeshInstance3D] = []
var _print_meshes: Array[MeshInstance3D] = []
var _std_parts: Array[Dictionary] = []
var _layer_rings: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _particles: Array[Dictionary] = []
var _spark_count := 0.0
var _was_cutting := false
var _hot_point := Vector3.ZERO
var _heat := 0.0
var _origin := Vector3.ZERO


func _ready() -> void:
	_spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_spark_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_spark_material.vertex_color_use_as_albedo = true
	_sparks.mesh = _streaks
	_sparks.material_override = _spark_material
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The baked scene may already contain the restored effects.
	if _sparks.get_parent() == null:
		add_child(_sparks)

	var plasma := CylinderMesh.new()
	plasma.top_radius = 0.008
	plasma.bottom_radius = 0.020
	plasma.height = 1.0
	plasma.radial_segments = 9
	_arc.mesh = plasma
	_arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_material.albedo_color = Color("ffd9aa")
	_arc_material.emission_enabled = true
	_arc_material.emission = Color("ffaf62")
	_arc.material_override = _arc_material
	_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _arc.get_parent() == null:
		add_child(_arc)
	_heat_light.light_color = Color("ffb478")
	_heat_light.omni_range = 2.60
	_heat_light.light_specular = 1.15
	if _heat_light.get_parent() == null:
		add_child(_heat_light)


func begin(rig: Node3D) -> void:
	_rng.seed = 61514
	_origin = rig.global_position
	_metal.clear()
	_print_meshes.clear()
	_std_parts.clear()
	var body: Node3D = rig.body
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		var mat := mesh.get_active_material(0)
		if mat == null:
			continue
		if mesh.name in ["BladeGlow1", "BladeAura", "flame_core", "flame", "flame_outer"] or mesh.get_aabb().size.y > 0.8:
			continue
		if mat is ShaderMaterial and mat.shader != null:
			var sname: String = mat.shader.resource_path.get_file()
			if sname in ["vesper_metal.gdshader", "vesper_visor.gdshader", "vesper_lens.gdshader",
					"vesper_hair.gdshader", "vesper_engine_petal.gdshader", "vesper_decal.gdshader"]:
				_print_meshes.append(mesh)
				if sname == "vesper_metal.gdshader":
					_metal.append(mesh)
		elif mat is StandardMaterial3D:
			var wb := mesh.global_transform * mesh.get_aabb()
			_std_parts.append({"mesh": mesh, "min_y": wb.position.y + minf(wb.size.y * 0.25, 0.08)})
	if _layer_rings.is_empty():
		_bake_layer_rings()
	set_print_height(_origin.y - 0.05, true)


func _bake_layer_rings() -> void:
	var surfaces: Array[Dictionary] = []
	for mesh in _metal:
		var bounds := mesh.global_transform * mesh.get_aabb()
		surfaces.append({
			"bounds": bounds,
			"local": mesh.global_transform.affine_inverse(),
			"faces": mesh.mesh.get_faces(),
		})
	for layer in 18:
		var y := _origin.y + 0.14 + float(layer) * 0.22
		var pts := PackedVector3Array()
		for i in LAYER_SAMPLES:
			var ang := TAU * float(i) / float(LAYER_SAMPLES)
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var from := Vector3(_origin.x, y, _origin.z) + dir * 1.85
			var hit := _horizontal_hit(from, -dir, surfaces)
			if hit.is_finite():
				pts.append(hit)
		if pts.is_empty():
			pts.append(Vector3(_origin.x, y, _origin.z))
		_layer_rings.append({"y": y, "pts": pts})


func _horizontal_hit(ray: Vector3, dir: Vector3, surfaces: Array[Dictionary]) -> Vector3:
	var best_d := INF
	for surface in surfaces:
		var aabb: AABB = surface["bounds"]
		if ray.y < aabb.position.y - 0.02 or ray.y > aabb.end.y + 0.02:
			continue
		var inverse: Transform3D = surface["local"]
		var local_ray := inverse * ray
		var local_dir := inverse.basis * dir
		var faces: PackedVector3Array = surface["faces"]
		for v in range(0, faces.size(), 3):
			var point = Geometry3D.ray_intersects_triangle(local_ray, local_dir, faces[v], faces[v + 1], faces[v + 2])
			if point != null:
				var d: float = (Vector3(point) - local_ray).dot(local_dir) / maxf(local_dir.length_squared(), 1e-6)
				if d > 0.05 and d < 3.4 and d < best_d:
					best_d = d
	return ray + dir * best_d if best_d < INF else Vector3.INF


func sample_layer(print_y: float, orbit_phase: float) -> Vector3:
	if _layer_rings.is_empty():
		return Vector3(_origin.x, print_y, _origin.z)
	var best_ring := _layer_rings[0]
	var best_dy := INF
	for ring in _layer_rings:
		var dy := absf(float(ring["y"]) - print_y)
		if dy < best_dy:
			best_dy = dy
			best_ring = ring
	var pts: PackedVector3Array = best_ring["pts"]
	var cursor := fposmod(orbit_phase, 1.0) * float(pts.size())
	var i0 := posmod(floori(cursor), pts.size())
	var i1 := (i0 + 1) % pts.size()
	var p := pts[i0].lerp(pts[i1], cursor - floorf(cursor))
	p.y = print_y
	return p


func set_print_height(print_y: float, active: bool) -> void:
	var clip := Vector4(print_y, 1.0 if active else 0.0, 0.09, 0.24)
	for mesh in _print_meshes:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(&"cargo_print_clip", clip)
	for entry in _std_parts:
		var mesh: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mesh):
			mesh.visible = (not active) or (print_y >= float(entry["min_y"]))


func machine(dt: float, nozzle: Vector3, contact: Vector3, power: float) -> void:
	var cutting := power > 0.04 and contact.is_finite()
	if cutting:
		_hot_point = contact
		_heat = clampf(power, 0.0, 1.0)
		_spark_count += dt * (46.0 + 110.0 * power)
		if not _was_cutting:
			_spark_count += 14.0
		while _spark_count >= 1.0 and _particles.size() < MAX_SPARKS:
			_spark_count -= 1.0
			_scatter(contact, power)
	else:
		_heat = move_toward(_heat, 0.0, dt * 3.4)
		_spark_count = 0.0
	_was_cutting = cutting
	for metal in _metal:
		if is_instance_valid(metal):
			metal.set_instance_shader_parameter(&"cargo_fabrication", Vector4(_hot_point.x, _hot_point.y, _hot_point.z, _heat))

	_arc.visible = cutting
	if cutting:
		var delta := nozzle - contact
		var len := maxf(delta.length(), 0.05)
		var axis := delta / len
		var ref := Vector3.FORWARD if absf(axis.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
		var side := ref.cross(axis).normalized()
		_arc.global_transform = Transform3D(Basis(side, delta, side.cross(axis)), contact + delta * 0.5)
		_arc_material.emission_energy_multiplier = 0.75 + power * 2.45
	_heat_light.global_position = _hot_point + Vector3.UP * 0.14
	_heat_light.light_energy = _heat * (0.62 + 0.88 * pow(_rng.randf(), 3.0))
	_draw_sparks(dt)


func _scatter(contact: Vector3, power: float) -> void:
	var phi := _rng.randf_range(0.0, TAU)
	var speed := _rng.randf_range(1.75, 4.4) * (0.72 + power * 0.28)
	var velocity := Vector3(cos(phi) * speed - 0.35,
		_rng.randf_range(0.38, 1.62), sin(phi) * speed - 0.48)
	var duration := _rng.randf_range(0.13, 0.38)
	_particles.append({"p": to_local(contact) + Vector3.UP * 0.03, "v": velocity, "age": 0.0, "life": duration})


func _draw_sparks(dt: float) -> void:
	_streaks.clear_surfaces()
	var drew := false
	for i in range(_particles.size() - 1, -1, -1):
		var spark := _particles[i]
		var age: float = spark["age"] + dt
		var life: float = spark["life"]
		if age >= life:
			_particles.remove_at(i)
			continue
		var velocity: Vector3 = spark["v"]
		var at: Vector3 = spark["p"]
		spark["age"] = age
		velocity.y -= 7.2 * dt
		at += velocity * dt
		spark["p"] = at
		spark["v"] = velocity
		if not drew:
			_streaks.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			drew = true
		var width := Vector3(-velocity.z, 0, velocity.x).normalized() * 0.018
		var color := Color(2.5, 1.14, 0.41, 0.97 * (1.0 - age / life))
		_streaks.surface_set_color(color)
		_streaks.surface_add_vertex(at - width)
		_streaks.surface_add_vertex(at + width)
		_streaks.surface_set_color(Color(1.0, 0.32, 0.10, 0.0))
		_streaks.surface_add_vertex(at - velocity * 0.063)
	if drew:
		_streaks.surface_end()
	_sparks.visible = drew


func finish_print() -> void:
	_arc.hide()
	_sparks.hide()
	_heat_light.light_energy = 0.0
	_heat = 0.0
	_spark_count = 0.0
	_was_cutting = false
	_particles.clear()
	for metal in _metal:
		if is_instance_valid(metal):
			metal.set_instance_shader_parameter(&"cargo_fabrication", Vector4.ZERO)
	for mesh in _print_meshes:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(&"cargo_print_clip", Vector4(1e5, 0.0, 0.08, 0.24))
	for entry in _std_parts:
		var mesh: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mesh):
			mesh.visible = true
	_metal.clear()
	_print_meshes.clear()
	_std_parts.clear()
