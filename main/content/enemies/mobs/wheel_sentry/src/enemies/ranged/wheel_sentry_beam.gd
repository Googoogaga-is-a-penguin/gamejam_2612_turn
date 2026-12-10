extends Node3D
## The warning, beam and contact test all use the same snapshots of the firing lane.

const BeamShader = preload("res://gfx/wheel_sentry_beam.gdshader")
const LaneShader = preload("res://gfx/wheel_sentry_lane.gdshader")
const ArenaKit = preload("res://src/arena/arena.gd")

var start := Vector3.ZERO
var end := Vector3.ZERO
var direction := Vector3.FORWARD
var obstruction_distance := INF
var radius := 0.55

var _glow: MeshInstance3D
var _sheath: MeshInstance3D
var _core: MeshInstance3D
var _aim_line: MeshInstance3D
var _lane: MeshInstance3D
var _muzzle: MeshInstance3D
var _muzzle_light: OmniLight3D
var _impact_ball: MeshInstance3D
var _impact_light: OmniLight3D
var _rings: Array[MeshInstance3D] = []
var _core_material: ShaderMaterial
var _sheath_material: ShaderMaterial
var _glow_material: ShaderMaterial
var _lane_material: ShaderMaterial
var _ring_material: StandardMaterial3D
var _preallocated := false
static var _warmup_lane_mesh: ArrayMesh = null


static func _get_warmup_lane_mesh() -> ArrayMesh:
	if _warmup_lane_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, 0.0, 0.0))
		st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(0.01, 0.0, 0.0))
		st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(Vector3(0.0, 0.0, 0.01))
		_warmup_lane_mesh = st.commit()
	return _warmup_lane_mesh


func preallocate(width := 0.55) -> void:
	if _preallocated:
		return
	_preallocated = true
	radius = width
	_core_material = _tube_material(Color("fff5cb"), 0.0)
	_sheath_material = _tube_material(Color("ffae3e"), 0.58)
	_glow_material = _tube_material(Color("ff611e"), 1.0)
	_aim_line = _tube(radius * 0.09, 1.0, _tube_material(Color("ff6931"), 0.0))
	_core = _tube(radius * 0.43, 1.0, _core_material)
	_sheath = _tube(radius * 0.69, 1.0, _sheath_material)
	_glow = _tube(radius, 1.0, _glow_material)

	_lane_material = ShaderMaterial.new()
	_lane_material.shader = LaneShader
	_lane_material.set_shader_parameter("length_world", 1.0)
	_lane = _mesh(_get_warmup_lane_mesh(), _lane_material)
	_lane.top_level = true
	_lane.global_transform = Transform3D.IDENTITY

	var core_ball := SphereMesh.new()
	core_ball.radius = 0.22
	core_ball.height = 0.44
	_muzzle = _mesh(core_ball, _emission(Color("ff922b"), 4.2))
	_muzzle.position.z = -0.13
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color("ff6432")
	_muzzle_light.omni_range = 10.0
	add_child(_muzzle_light)
	_muzzle_light.position.z = -0.30

	var hit_ball := SphereMesh.new()
	hit_ball.radius = maxf(radius * 0.65, 0.28)
	hit_ball.height = hit_ball.radius * 2.0
	_impact_ball = _mesh(hit_ball, _emission(Color("ffb85c"), 5.5))
	_impact_light = OmniLight3D.new()
	_impact_light.light_color = Color("ff7834")
	_impact_light.omni_range = 14.0
	add_child(_impact_light)

	var ring := TorusMesh.new()
	ring.inner_radius = radius * 0.84
	ring.outer_radius = radius * 0.90
	ring.rings = 32
	ring.ring_segments = 6
	_ring_material = _emission(Color("ff973d"), 2.8)
	_rings.clear()
	for i in 5:
		var rim := _mesh(ring, _ring_material)
		rim.rotation.x = PI * 0.5
		_rings.append(rim)
	deactivate()


func deactivate() -> void:
	visible = false
	if _lane != null:
		_lane.visible = false
	if _muzzle != null:
		_muzzle.visible = false
	if _muzzle_light != null:
		_muzzle_light.visible = false
		_muzzle_light.light_energy = 0.0
	if _impact_ball != null:
		_impact_ball.visible = false
	if _impact_light != null:
		_impact_light.visible = false
		_impact_light.light_energy = 0.0
	for n: MeshInstance3D in [_aim_line, _core, _sheath, _glow]:
		if n != null:
			n.visible = false
	for rim: MeshInstance3D in _rings:
		if rim != null:
			rim.visible = false


func configure(origin: Vector3, forward: Vector3, width: float, arena: Dictionary) -> void:
	if not _preallocated:
		preallocate(width)
	start = origin
	direction = forward.normalized()
	radius = width
	obstruction_distance = trace_obstruction(start, direction, arena)
	var camera := get_viewport().get_camera_3d()
	var camera_far := camera.far if camera != null else 500.0
	var bounds: AABB = arena.get("bounds", AABB())
	var visible_distance := camera_far * 2.0 + bounds.size.length()
	end = start + direction * (obstruction_distance if is_finite(obstruction_distance) else visible_distance)
	var distance := maxf(start.distance_to(end), 0.01)
	visible = true
	global_position = start
	var up := Vector3.FORWARD if absf(direction.y) > 0.999 else Vector3.UP
	look_at(start + direction, up)

	var flat := Vector2(end.x - start.x, end.z - start.z)
	_lane.mesh = _warning_mesh(arena, flat)
	_lane.global_transform = Transform3D.IDENTITY
	_lane_material.set_shader_parameter("length_world", flat.length())
	_muzzle.visible = true
	_muzzle_light.visible = true
	_impact_ball.hide()
	_impact_light.visible = false
	_apply_beam_length(distance)
	for rim: MeshInstance3D in _rings:
		rim.visible = true
	show_warning(0.0)


func _warning_mesh(arena: Dictionary, flat: Vector2) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if flat.length_squared() < 0.0001:
		return mesh
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bounds: AABB = arena.get("bounds", AABB())
	var base := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
	if not base.has_area():
		var first := Vector2(start.x, start.z)
		base = Rect2(first, Vector2.ZERO).expand(first + flat).grow(radius * 2.0)
	var count := _add_warning_surface(builder, base, float(arena.get("floor_y", 0.0)), flat)
	for surface: AABB in arena.get("walkables", []):
		var region := Rect2(surface.position.x, surface.position.z, surface.size.x, surface.size.z)
		count += _add_warning_surface(builder, region, surface.end.y, flat)
	if count > 0:
		builder.commit(mesh)
	return mesh


func _add_warning_surface(builder: SurfaceTool, region: Rect2, height: float, flat: Vector2) -> int:
	# Put the warning on surfaces within the beam's reachable height, such as individual stair treads.
	var first := 0.0
	var last := 1.0
	var rise := end.y - start.y
	var lowest := height - radius
	var highest := height + 3.45 + radius
	if absf(rise) < 0.001:
		if start.y < lowest or start.y > highest:
			return 0
	else:
		var lower := (lowest - start.y) / rise
		var upper := (highest - start.y) / rise
		first = maxf(first, minf(lower, upper))
		last = minf(last, maxf(lower, upper))
		if first >= last:
			return 0
	var origin := Vector2(start.x, start.z)
	var along := flat.normalized()
	var across := Vector2(-along.y, along.x)
	var edge := across * radius
	var a := origin + flat * first
	var b := origin + flat * last
	var lane := PackedVector2Array([a - edge, b - edge, b + edge, a + edge])
	var floor_outline := PackedVector2Array([region.position, Vector2(region.end.x, region.position.y),
		region.end, Vector2(region.position.x, region.end.y)])
	var count := 0
	for polygon: PackedVector2Array in Geometry2D.intersect_polygons(lane, floor_outline):
		var indices := Geometry2D.triangulate_polygon(polygon)
		for index in indices:
			var point := polygon[index]
			var relative := point - origin
			builder.set_uv(Vector2(0.5 + relative.dot(across) / (radius * 2.0), relative.dot(along) / flat.length()))
			builder.add_vertex(Vector3(point.x, height + 0.05, point.y))
		count += indices.size()
	return count


func update_aim(origin: Vector3, forward: Vector3, arena: Dictionary) -> void:
	start = origin
	direction = forward.normalized()
	obstruction_distance = trace_obstruction(start, direction, arena)
	var camera := get_viewport().get_camera_3d()
	var camera_far := camera.far if camera != null else 500.0
	var bounds: AABB = arena.get("bounds", AABB())
	var visible_distance := camera_far * 2.0 + bounds.size.length()
	var distance := maxf(obstruction_distance if is_finite(obstruction_distance) else visible_distance, 0.01)
	end = start + direction * distance
	global_position = start
	var up := Vector3.FORWARD if absf(direction.y) > 0.999 else Vector3.UP
	look_at(start + direction, up)
	_apply_beam_length(distance)


func _apply_beam_length(distance: float) -> void:
	var length := maxf(distance, 0.01)
	var half := length * 0.5
	for tube_node: MeshInstance3D in [_aim_line, _core, _sheath, _glow]:
		if tube_node != null:
			tube_node.scale = Vector3(1.0, length, 1.0)
			tube_node.position.z = -half
	if _impact_ball != null:
		_impact_ball.position.z = -length
	if _impact_light != null:
		_impact_light.position.z = -maxf(length - 0.35, 0.0)


func show_warning(progress: float) -> void:
	_core.hide()
	_sheath.hide()
	_glow.show()
	if _impact_ball != null:
		_impact_ball.hide()
	if _impact_light != null:
		_impact_light.visible = false
	_glow_material.set_shader_parameter("strength", lerpf(0.035, 0.11, progress))
	_aim_line.show()
	_lane.show()
	_lane_material.set_shader_parameter("phase", progress)
	_lane_material.set_shader_parameter("strength", lerpf(0.66, 1.5, progress))
	_muzzle.scale = Vector3.ONE * lerpf(0.22, 1.12, progress)
	_muzzle_light.light_energy = 0.2 + progress * progress * 3.2
	for i in _rings.size():
		var ring := _rings[i]
		var turn := fposmod(progress * 1.35 + float(i) / _rings.size(), 1.0)
		ring.position.z = -0.24 - turn * 0.60
		ring.scale = Vector3.ONE * lerpf(1.15, 0.30, turn) * lerpf(0.56, 0.98, progress)


func show_fire(age: float, duration: float) -> void:
	_aim_line.hide()
	_core.show()
	_sheath.show()
	_glow.show()
	var active := 1.0 - smoothstep(duration * 0.58, duration, age)
	var initial_pulse := 1.0 - smoothstep(0.0, 0.14, age)
	_core_material.set_shader_parameter("strength", lerpf(0.50, 1.18, active))
	_sheath_material.set_shader_parameter("strength", (0.26 + 0.48 * active) * (1.0 + initial_pulse * 0.75))
	_glow_material.set_shader_parameter("strength", lerpf(0.25, 0.78, active) + 0.26 * initial_pulse)
	_lane_material.set_shader_parameter("strength", 0.52 * active)
	_muzzle.scale = Vector3.ONE * (lerpf(0.85, 2.15, active) + 0.68 * initial_pulse)
	_muzzle_light.light_energy = lerpf(2.0, 10.0, active) + 4.3 * initial_pulse
	var obstructed := is_finite(obstruction_distance) and obstruction_distance > 0.05
	if _impact_ball != null:
		_impact_ball.visible = obstructed and active > 0.05
		if _impact_ball.visible:
			_impact_ball.scale = Vector3.ONE * (lerpf(0.75, 1.85, active) + 0.55 * initial_pulse)
	if _impact_light != null:
		_impact_light.visible = obstructed and active > 0.05
		_impact_light.light_energy = (lerpf(1.8, 7.5, active) + 3.0 * initial_pulse) if _impact_light.visible else 0.0
	_ring_material.albedo_color = Color("ff973d") * lerpf(0.6, 3.6, active)
	var length := start.distance_to(end)
	var travel_speed := maxf(28.0, length / maxf(0.1, duration * 0.62))
	var spacing := maxf(1.25, length * 0.09)
	for i in _rings.size():
		var ring := _rings[i]
		var travel := age * travel_speed - i * spacing
		ring.visible = travel >= 0.0 and travel < length and active > 0.06
		ring.position.z = -clampf(travel, 0.0, length)
		ring.scale = Vector3.ONE * lerpf(0.93, 1.10, clampf(travel / maxf(length, 0.01), 0.0, 1.0))


func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


func _tube(width: float, length: float, mat: Material) -> MeshInstance3D:
	var tube := CylinderMesh.new()
	tube.top_radius = width
	tube.bottom_radius = width
	tube.height = 1.0
	tube.radial_segments = 24
	tube.rings = 1
	tube.cap_top = false
	tube.cap_bottom = false
	var body := _mesh(tube, mat)
	var clamped_len := maxf(length, 0.01)
	body.rotation.x = -PI * 0.5
	body.scale = Vector3(1.0, clamped_len, 1.0)
	body.position.z = -clamped_len * 0.5
	return body


func _emission(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color * energy
	return mat


func _tube_material(color: Color, detail: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BeamShader
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("detail", detail)
	mat.set_shader_parameter("strength", 0.9)
	return mat


## Distance to the first arena surface along a normalized ray. An open ray returns INF.
static func trace_obstruction(origin: Vector3, forward: Vector3, arena: Dictionary) -> float:
	var closest := INF
	for solid: AABB in arena.get("solids", []):
		if solid.has_point(origin):
			return 0.0
		var point: Variant = solid.intersects_ray(origin, forward)
		if point != null:
			var distance := ((point as Vector3) - origin).dot(forward)
			if distance >= 0.0:
				closest = minf(closest, distance)

	var floor_y := float(arena.get("floor_y", 0.0))
	if arena.has("floor_y") and floor_y > -9000.0 and forward.y < 0.0 and origin.y >= floor_y:
		var distance := (floor_y - origin.y) / forward.y
		var landing := origin + forward * distance
		var bounds: AABB = arena.get("bounds", AABB())
		if not bounds.has_surface() or (landing.x >= bounds.position.x and landing.x <= bounds.end.x
			and landing.z >= bounds.position.z and landing.z <= bounds.end.z):
			closest = minf(closest, distance)

	var origin_xz := Vector2(origin.x, origin.z)
	var forward_xz := Vector2(forward.x, forward.z)
	for wall: Dictionary in arena.get("walls", []):
		var edge: Vector2 = wall["b"] - wall["a"]
		var determinant := forward_xz.cross(edge)
		if absf(determinant) < 0.000001:
			continue
		var offset: Vector2 = wall["a"] - origin_xz
		var distance := offset.cross(edge) / determinant
		var along_wall := offset.cross(forward_xz) / determinant
		var height := origin.y + forward.y * distance
		var bottom := float(wall.get("base_y", floor_y))
		# Encounter box edges store an absolute top; older walls store height above the floor.
		var top := float(wall["h"]) if wall.has("base_y") else bottom + float(wall["h"])
		if distance >= 0.0 and along_wall >= 0.0 and along_wall <= 1.0 \
				and height >= bottom and height <= top:
			closest = minf(closest, distance)

	for object: Dictionary in arena.get("cover", []):
		var bottom: Vector3 = object["c"]
		var size := maxf(0.01, float(object["r"]) - ArenaKit.BALL)
		var distance := _cylinder_entry(origin - bottom, forward, size, float(object["h"]))
		closest = minf(closest, distance)

	# Ship hull boxes (space_hull command bridge, sub-bridges, stern dock plates).
	for hbox_v in arena.get("hull_boxes", []):
		if not (hbox_v is AABB):
			continue
		var hbox := hbox_v as AABB
		if hbox.has_point(origin):
			return 0.0
		var hpt: Variant = hbox.intersects_ray(origin, forward)
		if hpt != null:
			var hdist := ((hpt as Vector3) - origin).dot(forward)
			if hdist >= 0.0:
				closest = minf(closest, hdist)

	# Ship hull analytic triangle manifold (space_hull 3km wedge + armor terraces).
	var htris_v: Variant = arena.get("hull_tris")
	if htris_v is PackedVector3Array and (htris_v as PackedVector3Array).size() >= 3:
		var htris := htris_v as PackedVector3Array
		var haabb_v: Variant = arena.get("hull_aabb")
		var test_tris := true
		if haabb_v is AABB and (haabb_v as AABB).has_volume():
			var haabb := haabb_v as AABB
			if not haabb.has_point(origin) and haabb.intersects_ray(origin, forward) == null:
				test_tris = false
		if test_tris:
			var tri_best := INF
			var tri_exit_hit := false
			var i := 0
			var count := htris.size()
			while i + 2 < count:
				var v0 := htris[i]
				var v1 := htris[i + 1]
				var v2 := htris[i + 2]
				i += 3
				var hit_pt: Variant = Geometry3D.ray_intersects_triangle(origin, forward, v0, v1, v2)
				if hit_pt != null:
					var dist := ((hit_pt as Vector3) - origin).dot(forward)
					if dist >= 0.0 and dist < tri_best:
						tri_best = dist
						var out_n := (v2 - v0).cross(v1 - v0)
						tri_exit_hit = out_n.dot(forward) > 1e-4
			if tri_best < INF:
				closest = minf(closest, 0.0 if tri_exit_hit else tri_best)
	return closest


static func _cylinder_entry(offset: Vector3, forward: Vector3, width: float, height: float) -> float:
	# Intersect the horizontal disk and the vertical interval, including the caps.
	var radial := Vector2(offset.x, offset.z)
	var horizontal := Vector2(forward.x, forward.z)
	var speed_squared := horizontal.length_squared()
	var outside := radial.length_squared() - width * width
	var entry := 0.0
	var leave := INF
	if speed_squared > 0.0:
		var approach := radial.dot(horizontal)
		var discriminant := approach * approach - speed_squared * outside
		if discriminant < 0.0:
			return INF
		var half_span := sqrt(discriminant)
		entry = maxf(entry, (-approach - half_span) / speed_squared)
		leave = (-approach + half_span) / speed_squared
	elif outside > 0.0:
		return INF

	if forward.y != 0.0:
		var lower := -offset.y / forward.y
		var upper := (height - offset.y) / forward.y
		entry = maxf(entry, minf(lower, upper))
		leave = minf(leave, maxf(lower, upper))
	elif offset.y < 0.0 or offset.y > height:
		return INF
	return entry if entry <= leave else INF
