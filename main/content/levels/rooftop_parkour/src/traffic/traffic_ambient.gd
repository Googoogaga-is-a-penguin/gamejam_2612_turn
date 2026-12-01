extends Node3D
## Far traffic driven by MultiMesh.  ~220 cars over 4 loops, 15 Hz updates.
## One MultiMesh per vehicle type (2 surfaces each) keeps draw calls tiny.
## Instances are scaled by 1/U so the metre-authored meshes match world units.

const U := 1.0 / 0.547
const PlaceholderScript := preload("res://rooftop_parkour/src/traffic/traffic_placeholder.gd")

const KINDS := ["sedan", "luxury", "truck", "police"]
const KIND_PATTERN := [
	"sedan", "sedan", "luxury", "sedan", "police", "truck",
	"luxury", "sedan", "police", "luxury",
]

var update_hz := 10.0
var _groups: Array = []
var _entries := {}          # kind -> Array[Dictionary]
var _mm := {}               # kind -> MultiMesh
var _mmi := {}              # kind -> MultiMeshInstance3D
var _accum := 0.0
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _built := false


func setup(route_defs: Array, seed_value := 7123) -> void:
	if _built:
		return
	_built = true
	_rng.seed = seed_value
	var meshes := {}
	for kind in KINDS:
		# Distant ambient traffic is a light layer, not a mass of dark bodies:
		# rendering only the glow surface keeps the skyline readable from C and
		# turns the far streams into neon streaks instead of a black band.
		meshes[kind] = _glow_only(PlaceholderScript.far_mesh(kind))
		_entries[kind] = []

	_groups = route_defs
	var kind_counts := {}
	for kind in KINDS:
		kind_counts[kind] = 0

	var all := []
	var serial := 0
	for gi in range(route_defs.size()):
		var def: Dictionary = route_defs[gi]
		var path = def["path"]
		var count := int(def.get("count", 0))
		var lanes: Array = def.get("lanes", [0.0])
		var base_y := float(def.get("y", 0.0))
		var base_speed := float(def.get("speed", 18.0))
		for i in range(count):
			var kind: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
			serial += 1
			var lane := float(lanes[(serial + gi) % lanes.size()])
			var spd := base_speed * _rng.randf_range(0.80, 1.22)
			var entry := {
				"kind": kind,
				"path": path,
				"length": path.total_length,
				"s": _rng.randf_range(0.0, path.total_length),
				"speed": spd,
				"lane": lane + _rng.randf_range(-1.6, 1.6),
				"y": base_y + _rng.randf_range(-1.2, 1.2),
				"phase": _rng.randf_range(0.0, TAU),
				"bob": _rng.randf_range(0.4, 1.5),
			}
			all.append(entry)
			kind_counts[kind] += 1

	# Create one MultiMesh per type.
	for kind in KINDS:
		if kind_counts[kind] <= 0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.instance_count = kind_counts[kind]
		mm.mesh = meshes[kind]
		mm.custom_aabb = AABB(Vector3(-2600, 0, 1600) * U, Vector3(5400, 900, 3800) * U)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Ambient_" + kind
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_mm[kind] = mm
		_mmi[kind] = mmi

	# Assign instances.
	var cursor := {}
	for kind in KINDS:
		cursor[kind] = 0
	for entry in all:
		var kind: String = entry["kind"]
		if not _mm.has(kind):
			continue
		var i: int = cursor[kind]
		cursor[kind] = i + 1
		entry["idx"] = i
		_entries[kind].append(entry)
		_mm[kind].set_instance_custom_data(i, Color(1, 1, 1, _rng.randf()))
	_advance(0.0, true)


func _process(dt: float) -> void:
	if not _built:
		return
	_time += dt
	_accum += dt
	var interval := 1.0 / maxf(2.0, update_hz)
	if _accum < interval:
		return
	var step := _accum
	_accum = 0.0
	_advance(step, false)


func _advance(step: float, initial: bool) -> void:
	if not initial:
		_time += 0.0
	for kind in KINDS:
		if not _mm.has(kind):
			continue
		var mm: MultiMesh = _mm[kind]
		var entries: Array = _entries[kind]
		for i in range(entries.size()):
			var e: Dictionary = entries[i]
			var path = e["path"]
			var length: float = e["length"]
			if length <= 0.01:
				continue
			var s: float = float(e["s"]) + float(e["speed"]) * step
			s = fposmod(s, length)
			e["s"] = s
			var sm: Dictionary = path.sample_at(s)
			var tan: Vector3 = sm["tangent"]
			var right := Vector3(-tan.z, 0.0, tan.x)
			if right.length_squared() < 1e-6:
				right = Vector3.RIGHT
			right = right.normalized()
			var bob := sin(_time * 1.3 + float(e["phase"])) * float(e["bob"])
			var pos: Vector3 = sm["pos"] + right * float(e["lane"])
			pos.y += float(e["y"]) + bob
			var basis := Basis.looking_at(tan, Vector3.UP)
			var bank := clampf(-float(sm["curvature"]) * float(e["speed"]) * float(e["speed"]) * 0.008, -0.05, 0.05)
			basis = basis * Basis(Vector3(0, 0, 1), bank)
			var xf := Transform3D(basis.scaled(Vector3.ONE * U), pos * U)
			mm.set_instance_transform(i, xf)


static func _glow_only(mesh: ArrayMesh) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() < 2:
		return mesh
	var arr: Array = mesh.surface_get_arrays(1)
	if arr.is_empty():
		return mesh
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, mesh.surface_get_material(1))
	return out


func set_update_hz(hz: float) -> void:
	update_hz = clampf(hz, 2.0, 30.0)


func get_instance_count() -> int:
	var n := 0
	for kind in _mm:
		n += _mm[kind].instance_count
	return n
