extends RefCounted

const Set := preload("res://content/levels/city_street/src/arena/street_set.gd")
const Central := preload("res://rooftop_parkour/src/central/central.gd")
const City := preload("res://rooftop_parkour/src/city/city_backdrop.gd")
const Weather := preload("res://rooftop_parkour/src/fx/fx.gd")
const U := Set.U
const TELEMETRY_BEACON := Vector3(-22, 10.1, 22)
const FOLD_START := Vector3(-7.5, 0, 17.8)

var a := Set.new()
var fixtures: Array[Dictionary] = []
var feed_lights: Array[MeshInstance3D] = []


static func build() -> Dictionary:
	return new()._build()


func _build() -> Dictionary:
	a.root.name = "Arena_Aethel_antenna"
	Weather.mount_rooftop_environment(a.root)
	var landing_view := Central.build_landing_view()
	var city_view := City.rooftop_view(Central.deck_center_m(), false)
	a.root.add_child(landing_view)
	a.root.add_child(city_view)
	for box: AABB in Central.deck_solids():
		a.solids.append(box)
		a.add_shape(a._body, box.get_center(), box.size)
	_station(Vector3(-8.0, 1.18, 25.34))
	_station(Vector3(17.0, 1.25, 14.02))
	_telemetry_lights()
	a.rain(Vector3(0, 14, 0), Vector3(30, 3, 30), 2600)
	return {
		"node": a.root, "kind": "antenna", "name_cn": "天线广场", "hint": "",
		"bounds": AABB(Vector3(-29.5, 0, -29.5) * U, Vector3(59, 20, 59) * U),
		"floor_y": 0.0, "walls": [], "cover": [], "wall_slots": [], "lamps": [],
		"solids": a.solids, "fixtures": fixtures, "feed_lights": feed_lights,
		# The deck shaders read local metre coordinates.
		"presentation_nodes": [landing_view, city_view],
		"feed_point": TELEMETRY_BEACON * U,
		"player_spawn": Central.deck_arrival(),
		"spawns": [Transform3D(Basis.looking_at(
			(Central.deck_arrival().origin - FOLD_START * U).slide(Vector3.UP), Vector3.UP), FOLD_START * U)],
	}


func _station(at: Vector3) -> void:
	a.box("steel", Vector3(0.77, 0.40, 0.16), at)
	var screen := a.box("cool", Vector3(0.47, 0.10, 0.029), at + Vector3(0, 0.06, -0.09))
	screen.material_override = screen.material_override.duplicate()
	var marker := Label3D.new()
	marker.font_size = 58
	marker.pixel_size = 0.004 * U
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position = (at + Vector3(0, 0.26, -0.28)) * U
	a.root.add_child(marker)
	marker.hide()
	var lamp := a.light(at + Vector3(0, 0.95, -0.7), Color("8ee4ff"), 3.40, 12)
	lamp.hide()
	fixtures.append({"marker": marker, "screen": screen, "lamp": lamp})


func _telemetry_lights() -> void:
	for height in [5.13, 6.65, 8.18, 9.70]:
		var at := Vector3(TELEMETRY_BEACON.x, height, TELEMETRY_BEACON.z - 0.53)
		feed_lights.append(a.box("cool", Vector3(0.92, 0.085, 0.09), at))
