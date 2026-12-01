extends Node3D
## Heavy hauler for the rooftop traffic.
##
## Root origin = centre of the walkable deck top (local y = 0, body below).
## Local -Z is forward. Dimensions are metres; the traffic module owns the
## world-unit conversion (do not scale this node from inside the vehicle).

const Builder = preload("res://rooftop_parkour/src/vehicles/truck/truck_build.gd")

@export var vehicle_kind := "truck"
@export var length_m := 19.2
@export var width_m := 8.9
@export var height_m := 5.8
@export var deck_size_m := Vector2(16.0, 7.0)
@export var cruise_speed_mps := 14.0
@export var engine_power := 0.7

var _deck: Marker3D
var _flames: Node3D
var _built := false
var _detail_meshes: Array = []
var _main_meshes: Array = []
var _flame_roots: Array = []
var _flame_mats: Array = []
var _pod_lights: Array = []
var _headlights: Array = []
var _power := 0.7
var _flame_scale := 1.0
var _time := 0.0
var _tri_count := 0
var _lod := 0


func _ready() -> void:
	_ensure_markers()
	var builder = Builder.new()
	var info: Dictionary = builder.build(self, _deck, _flames)
	_detail_meshes = info.get("detail_meshes", [])
	_main_meshes = info.get("main_meshes", [])
	_flame_roots = info.get("flame_roots", [])
	_pod_lights = info.get("pod_lights", [])
	_headlights = info.get("headlights", [])
	var fmats: Dictionary = info.get("flame_mats", {})
	for key in fmats:
		_flame_mats.append(fmats[key])
	_tri_count = int(info.get("tris_main", 0)) + int(info.get("tris_detail", 0)) \
		+ int(info.get("tris_flames", 0))
	_built = true
	set_engine(engine_power)
	set_lod(0)
	print("[truck] %d tris (%d detail, %d flame), deck %.1f x %.1f m, %.1f x %.1f x %.1f m" % [
		_tri_count, int(info.get("tris_detail", 0)), int(info.get("tris_flames", 0)),
		deck_size_m.x, deck_size_m.y, length_m, width_m, height_m])


func _ensure_markers() -> void:
	_deck = get_node_or_null("Deck") as Marker3D
	if _deck == null:
		_deck = Marker3D.new()
		_deck.name = "Deck"
		add_child(_deck)
	_deck.position = Vector3.ZERO
	_flames = get_node_or_null("Flames") as Node3D
	if _flames == null:
		_flames = Node3D.new()
		_flames.name = "Flames"
		add_child(_flames)
	_flames.position = Vector3.ZERO


func _process(delta: float) -> void:
	if not _built:
		return
	_time += delta
	var pulse := 1.0 + 0.035 * sin(_time * 11.0) + 0.02 * sin(_time * 23.7 + 1.3)
	for root in _flame_roots:
		var target: float = _flame_scale * pulse
		root.scale = Vector3(1.0, lerpf(root.scale.y, target, 1.0 - exp(-delta * 9.0)), 1.0)
	var flicker := 0.9 + 0.1 * sin(_time * 17.0) + 0.06 * sin(_time * 31.0 + 2.0)
	for lamp in _pod_lights:
		lamp.light_energy = (1.7 + _power * 2.4) * flicker


## 0..1: flame length / brightness / light output.
func set_engine(power: float) -> void:
	_power = clampf(power, 0.0, 1.0)
	engine_power = _power
	_flame_scale = 0.55 + 0.90 * _power
	for m in _flame_mats:
		m.set_shader_parameter("power", _power)
	for root in _flame_roots:
		root.scale.y = _flame_scale
	for lamp in _pod_lights:
		lamp.light_energy = 1.7 + _power * 2.4


## 0 = near hero mesh, 1 = distant: drop small greebles and headlight cones.
func set_lod(level: int) -> void:
	_lod = clampi(level, 0, 1)
	if not _built:
		return
	var near := _lod == 0
	for mi in _detail_meshes:
		mi.visible = near
	for light in _headlights:
		light.visible = near


func get_lod() -> int:
	return _lod


func get_tri_count() -> int:
	return _tri_count


func get_triangle_count() -> int:
	return _tri_count


func get_engine() -> float:
	return _power


func get_deck() -> Marker3D:
	return _deck


func get_flames() -> Node3D:
	return _flames
