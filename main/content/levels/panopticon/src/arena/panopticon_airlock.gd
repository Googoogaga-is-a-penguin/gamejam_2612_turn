extends Node3D
## Two sliding pressure doors share the player, sword and navigation geometry.

const Kit = preload("res://src/arena/kit.gd")
const SKY_SHADER := preload("res://panopticon/gfx/exterior_sky.gdshader")
const STROKE := 3.26
const INNER_Z := -0.98
const OUTER_Z := -12.35
const HALF_OPENING := 3.05
const PASSABLE := 0.43

const EJECT_CORRIDOR_START := Vector3(0.0, 1.65, 27.0)
const EJECT_CORRIDOR_EXIT := Vector3(0.0, 2.25, -15.5)
const EJECT_CORRIDOR_DURATION := 1.55
const EJECT_HANDOFF := 1.24
const SIGN_CLEARANCE := 4.34
const EXIT_BEACON_POSITION := Vector3(0.0, 3.4, -14.5)
const EXIT_BEACON_ENERGY := 16.0


static func make_exit_beacon() -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.32, 0.12)
	light.light_energy = EXIT_BEACON_ENERGY
	light.omni_range = 55.0 / 0.547
	light.position = EXIT_BEACON_POSITION
	return light


static func ejection_corridor_pose(elapsed: float, start: Vector3, exit: Vector3) -> Transform3D:
	var fraction := clampf(elapsed / EJECT_CORRIDOR_DURATION, 0.0, 1.0)
	var pitch := lerpf(-0.02, 0.04, smoothstep(0.35, 1.0, fraction))
	var roll := sin(fraction * PI) * 0.05
	var aim := Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, roll)
	return Transform3D(aim.orthonormalized(), start.lerp(exit, pow(fraction, 1.55)))


static func ejection_pressure(elapsed: float) -> float:
	return clampf(elapsed / 2.25, 0.0, 1.0)

var inner_fraction := 0.0
var outer_fraction := 0.0
var _palette: Dictionary
var _solids: Array[AABB]
var _inner: Array[Dictionary] = []
var _outer: Array[Dictionary] = []
var _status: Label3D
var _exterior: Node3D
var _lamps: Array[MeshInstance3D] = []
var _debris: Array[MeshInstance3D] = []
var _debris_start: Array[Vector3] = []


func build(palette: Dictionary, solids: Array[AABB]) -> void:
	_palette = palette
	_solids = solids
	_box("floor", Vector3(7.29, 0.54, 13.60), Vector3(0, -0.278, -6.80), true)
	_box("frame", Vector3(8.10, 0.52, 14.4), Vector3(0, 6.37, -6.03), true)
	for side in [-1.0, 1.0]:
		_box("teal", Vector3(0.61, 6.30, 14.14), Vector3(side * 3.49, 3.15, -6.09), true)
		_box("dark", Vector3(0.19, 0.58, 12.18), Vector3(side * 3.083, 0.33, -6.76))
		for z in [-2.55, -5.05, -7.55, -10.05]:
			_box("frame", Vector3(0.34, 5.17, 0.32), Vector3(side * 3.20, 3.02, z))
			_box("metal", Vector3(0.09, 1.17, 0.28), Vector3(side * 2.99, 2.88, z))
			_lamps.append(_box("cyan", Vector3(0.04, 0.70, 0.082), Vector3(side * 2.93, 2.90, z)))
		Kit.tube(self, Vector3(side * 3.03, 5.32, -1.69), Vector3(side * 3.03, 5.32, -11.71), 0.102, _palette["metal"])
	for z in [-2.32, -5.18, -8.17, -11.12]:
		_box("frame", Vector3(5.36, 0.34, 0.61), Vector3(0, 6.03, z))
		_box("cyan", Vector3(3.83, 0.055, 0.26), Vector3(0, 5.83, z))
		_box("dark", Vector3(6.02, 0.026, 0.51), Vector3(0, 0.025, z))
		for i in 12:
			_box("metal", Vector3(0.032, 0.025, 0.35), Vector3(-2.66 + i * 0.483, 0.043, z))
	_inner = _door(INNER_Z, true)
	_outer = _door(OUTER_Z, false)
	_box("dark", Vector3(2.37, 1.21, 0.23), Vector3(0.0, 5.16, -0.28))
	_label("舷外气闸", Vector3(0.0, 5.38, -0.145), 0.0070, Color("e0eeee"))
	_status = _label("联锁锁定", Vector3(0.0, 4.94, -0.144), 0.0044, Color("a9d5dc"))
	_box("frame", Vector3(0.65, 1.02, 0.32), Vector3(2.58, 3.04, -0.31))
	_box("dark", Vector3(0.50, 0.83, 0.092), Vector3(2.58, 3.04, -0.12))
	for i in 5:
		_box("amber" if i == 4 else "cyan", Vector3(0.24, 0.049, 0.037), Vector3(2.58, 2.76 + i * 0.129, -0.057))
	var light := OmniLight3D.new()
	light.light_color = Color("a9dce9")
	light.light_energy = 2.5
	light.omni_range = 11.0
	light.position = Vector3(0.0, 5.25, -5.40)
	add_child(light)
	_build_exterior()
	_build_debris()


func _door(z: float, inner: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for side in [-1.0, 1.0]:
		_box("frame", Vector3(0.45, 5.90, 0.76), Vector3(side * 3.27, 2.96, z), true)
		_box("metal", Vector3(0.11, 5.43, 0.21), Vector3(side * 3.04, 2.79, z + 0.43))
		for y in [1.21, 2.58, 4.04]:
			_box("amber_paint", Vector3(0.15, 0.20, 0.06), Vector3(side * 3.02, y, z + 0.558))
		var leaf := StaticBody3D.new()
		leaf.name = "InnerPressureLeaf" if inner else "OuterPressureLeaf"
		leaf.position = Vector3(side * HALF_OPENING * 0.5, 2.83, z)
		add_child(leaf, true)
		var size := Vector3(HALF_OPENING, 5.65, 0.43)
		var shape := CollisionShape3D.new()
		var volume := BoxShape3D.new()
		volume.size = size
		shape.shape = volume
		leaf.add_child(shape)
		_box("frame", size, Vector3.ZERO, false, leaf)
		_box("teal", Vector3(2.69, 5.20, 0.13), Vector3(0, 0, 0.24), false, leaf)
		_box("dark", Vector3(0.11, 5.33, 0.17), Vector3(-side * 1.45, 0, 0.242), false, leaf)
		for y in [-1.83, 1.76]:
			_box("metal", Vector3(2.54, 0.13, 0.14), Vector3(0, y, 0.32), false, leaf)
		var port := Vector3(side * 0.80, 0.39, 0.329)
		_box("frame", Vector3(0.73, 0.98, 0.13), port, false, leaf)
		_box("cyan" if inner else "glass", Vector3(0.35, 0.58, 0.06), port + Vector3.BACK * 0.07, false, leaf)
		var lmat := StandardMaterial3D.new()
		lmat.albedo_texture = preload("res://assets/logos/aethel_global_mark.svg")
		lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lmat.metallic = 0.72
		lmat.roughness = 0.28
		lmat.emission_enabled = true
		lmat.emission = Color(0.24, 0.42, 0.52)
		lmat.emission_energy_multiplier = 0.18
		Kit.quad(leaf, Vector2(1.25, 1.25), Vector3(-side * 0.38, 0.10, 0.315), lmat).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rest := leaf.position
		result.append({"leaf": leaf, "rest": rest, "side": side, "index": _solids.size()})
		_solids.append(AABB(position + rest - size * 0.5, size))
	_box("frame", Vector3(7.15, 0.73, 1.06), Vector3(0, 6.02, z), true)
	_box("dark", Vector3(6.30, 0.09, 0.77), Vector3(0, 0.042, z), true)
	return result


func set_doors(inner: float, outer: float, geometry: RefCounted) -> Vector2i:
	var previous_passable := Vector2i(int(inner_fraction >= PASSABLE), int(outer_fraction >= PASSABLE))
	var previous_endpoints := Vector4i(
		int(is_zero_approx(inner_fraction)), int(is_equal_approx(inner_fraction, 1.0)),
		int(is_zero_approx(outer_fraction)), int(is_equal_approx(outer_fraction, 1.0))
	)
	var rebuild_geometry := _move_door(_inner, inner_fraction, inner, geometry)
	rebuild_geometry = _move_door(_outer, outer_fraction, outer, geometry) or rebuild_geometry
	inner_fraction = inner
	outer_fraction = outer
	_exterior.visible = outer > 0.0
	var passable := Vector2i(int(inner >= PASSABLE), int(outer >= PASSABLE))
	var endpoints := Vector4i(
		int(is_zero_approx(inner)), int(is_equal_approx(inner, 1.0)),
		int(is_zero_approx(outer)), int(is_equal_approx(outer, 1.0))
	)
	var endpoint_reached := (
		(endpoints.x == 1 and previous_endpoints.x == 0)
		or (endpoints.y == 1 and previous_endpoints.y == 0)
		or (endpoints.z == 1 and previous_endpoints.z == 0)
		or (endpoints.w == 1 and previous_endpoints.w == 0)
	)
	return Vector2i(int(rebuild_geometry), int(passable != previous_passable or endpoint_reached))


func _move_door(leaves: Array[Dictionary], before: float, after: float, geometry: RefCounted) -> bool:
	if is_equal_approx(before, after):
		return false
	var rebuild := false
	for part in leaves:
		var leaf: Node3D = part["leaf"]
		var rest: Vector3 = part["rest"]
		var motion := Vector3.RIGHT * float(part["side"]) * STROKE
		var delta := motion * (after - before)
		var index: int = part["index"]
		var old := _solids[index]
		_solids[index] = AABB(old.position + delta, old.size)
		leaf.position = rest + motion * after
		if geometry != null and not geometry.translate_box(old, delta):
			rebuild = true
	return rebuild


func set_override(active: bool) -> void:
	_status.text = "远程解除联锁" if active else "联锁锁定"
	_status.modulate = Color("ff9c79") if active else Color("a9d5dc")
	for lamp in _lamps:
		lamp.material_override = _palette["red"] if active else _palette["cyan"]


func pressure_stream(progress: float) -> void:
	for i in _debris.size():
		var delay := float(i % 6) * 0.036
		var flight := clampf((progress - delay) / (1.0 - delay), 0.0, 1.0)
		var part := _debris[i]
		part.visible = flight < 0.995
		var from := _debris_start[i]
		var path := flight * flight
		part.position = Vector3(lerpf(from.x, from.x * 0.29, path), from.y + 2.15 * path,
			lerpf(from.z, -24.0 - float(i % 5), path))
		part.rotation = Vector3(float(i % 3), float(i % 7), float(i % 6)) * (flight * 1.52)


func _build_debris() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 904112
	for i in 24:
		var at := Vector3(rng.randf_range(-2.75, 2.75), 0.10 + rng.randf_range(0, 0.25), rng.randf_range(-10.0, 3.25))
		var part := _box("metal" if i % 5 == 0 else "dark",
			Vector3(rng.randf_range(0.062, 0.24), 0.038, rng.randf_range(0.09, 0.33)), at)
		_debris_start.append(at)
		_debris.append(part)


func _build_exterior() -> void:
	_exterior = Node3D.new()
	_exterior.name = "ExteriorAnimation"
	add_child(_exterior)
	var sky := MeshInstance3D.new()
	var globe := SphereMesh.new()
	globe.radius = 142.0
	globe.height = 284.0
	globe.radial_segments = 64
	globe.rings = 32
	var space := ShaderMaterial.new()
	space.shader = SKY_SHADER
	sky.mesh = globe
	sky.material_override = space
	sky.position = Vector3(0, 0, -20)
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exterior.add_child(sky)
	_box("frame", Vector3(38, 1.23, 15.9), Vector3(-2.4, -1.08, -19.5), false, _exterior)
	_box("dark", Vector3(39.4, 0.48, 1.35), Vector3(-2.4, -1.90, -26.5), false, _exterior)
	for x in [-18.0, -11.5, -5.1, 5.1, 11.5]:
		_box("teal", Vector3(5.55, 0.10, 14.4), Vector3(x, -0.437, -19.2), false, _exterior)
		_box("metal", Vector3(0.16, 0.14, 13.5), Vector3(x + 2.83, -0.37, -19.3), false, _exterior)
	for x in [-14.5, -7.6, 7.6, 14.5]:
		_box("frame", Vector3(6.0, 10.2, 0.52), Vector3(x, 3.54, -12.04), false, _exterior)
		_box("metal", Vector3(5.59, 8.36, 0.15), Vector3(x, 3.35, -12.38), false, _exterior)
	for x in [-2.67, 2.67]:
		_box("cyan", Vector3(0.071, 0.080, 9.38), Vector3(x, -0.36, -17.45), false, _exterior)
		for z in [-17.0, -22.0, -25.0]:
			_box("metal", Vector3(0.22, 1.05, 0.23), Vector3(x + signf(x) * 0.56, 0.125, z), false, _exterior)
	_box("frame", Vector3(27.5, 1.1, 3.1), Vector3(0, 7.78, -12.9), false, _exterior)
	_exterior.hide()


func _label(value: String, at: Vector3, size: float, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.pixel_size = size
	label.font_size = 56
	label.outline_size = 0
	label.modulate = color
	label.position = at
	add_child(label)
	return label


func _box(key: String, size: Vector3, at: Vector3, solid := false, parent: Node3D = null) -> MeshInstance3D:
	if solid:
		_solids.append(AABB(position + at - size * 0.5, size))
	return Kit.box(self if parent == null else parent, size, at, _palette[key])
