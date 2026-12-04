extends RefCounted

const Set := preload("res://content/levels/city_street/src/arena/street_set.gd")
const Central := preload("res://rooftop_parkour/src/central/central.gd")
const City := preload("res://rooftop_parkour/src/city/city_backdrop.gd")
const DockCar := preload("res://rooftop_parkour/src/traffic/traffic_car.gd")
const PoliceScene := preload("res://rooftop_parkour/src/vehicles/police/police.tscn")
const Deck := preload("res://rooftop_parkour/src/central/antenna_deck.gd")
const U := Set.U

var a := Set.new()


static func build() -> Dictionary:
	return new()._build()


func _build() -> Dictionary:
	var root_node := a.root
	root_node.name = "Arena_Aethel_antenna"
	var uargs := OS.get_cmdline_user_args()
	if "--rooftop-capture" in uargs or "--rooftop-skip-prewarm" in uargs:
		root_node.tree_entered.connect(func() -> void:
			var lvl := root_node.get_parent()
			var main_root := lvl.get_parent() if lvl != null else null
			if main_root != null:
				main_root.set_meta(&"skip_shader_warmup", true)
		, CONNECT_ONE_SHOT)
	var city_view := City.rooftop_view(Central.deck_center_m(), false)
	root_node.add_child(city_view)
	var under_vista := Central.build_antenna_undervista()
	root_node.add_child(under_vista)
	var deck := Deck.build()
	root_node.add_child(deck.node)
	var half := Deck.DECK_HALF
	return {
		"node": root_node, "kind": "antenna", "name_cn": "塔巅相见语皆非", "hint": "",
		"bounds": AABB(Vector3(-half, 0, -half) * U, Vector3(half * 2.0, 24, half * 2.0) * U),
		"shared_rooftop_weather": true, "stable_rooftop_surface": true, "floor_y": 0.0, "walls": [], "cover": [], "wall_slots": [], "lamps": [],
		"solids": deck.solids, "feed_lights": deck.feed_lights, "presentation_nodes": [city_view, under_vista],
		"feed_point": deck.feed_point,
		"player_spawn": Central.deck_arrival(),
		"spawns": [Transform3D(Basis.IDENTITY, Deck.FOLD_START * U)],
	}


static func mount_docked_car(arena: Dictionary, landing: Dictionary) -> Node3D:
	var root: Node3D = arena["node"]
	var car := DockCar.new()
	car.name = "DockedBluePolice"
	car.combat_scale = landing.get("car_scale", DockCar.TARGET_POLICE_SCALE)
	car.car_id = "target"
	car.group = "target"
	car.set_target(true)
	root.add_child(car)
	var kind: String = landing.get("car_kind", "police_car")
	car.configure(kind, PoliceScene if kind == "police" else null)
	car.set_headlight_beam_strength(0.0)
	car.set_alert_color(Color(0.05, 0.35, 1.0))
	car.set_engine(0.35)
	car.apply_marker_palette()
	var parked := Transform3D(Basis(Vector3.UP, PI), Vector3.UP * (car.deck_height + 0.60 * U))
	car.transform = landing.get("car", parked)
	return car
