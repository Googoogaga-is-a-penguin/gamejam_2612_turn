extends RefCounted

const Set := preload("res://city_street/src/arena/street_set.gd")
const Lift := preload("res://city_street/src/arena/street_lift.gd")
const Route := preload("res://rooftop_parkour/src/route/route_builder.gd")
const City := preload("res://rooftop_parkour/src/city/city_backdrop.gd")
const Weather := preload("res://rooftop_parkour/src/fx/fx.gd")
const U := Set.U
const ARRIVAL := Lift.ROOF + Lift.ROOF_STOP
const PARKOUR_YAW := Route.SPAWN_YAW
const DECK_MIN_Z := Route.A_ROOF_Z0 - Route.SPAWN.z
const DECK_MAX_Z := Route.A_ROOF_Z1 - Route.SPAWN.z

var a := Set.new()


static func build(_origin := Vector3.ZERO) -> Dictionary:
	return new()._build()


static func nav_spec(_arena: Dictionary) -> Dictionary:
	return {"floor_polys": [Set.rect(-Route.A_TOP_HX, Route.A_TOP_HX, DECK_MIN_Z, DECK_MAX_Z)],
		"walls_obstacles": false, "cover_obstacles": false, "platforms": false}


func _build() -> Dictionary:
	a.root.name = "Arena_A01_equipment_roof"
	Weather.mount_rooftop_environment(a.root)
	var route := Route.build(-Route.SPAWN)
	var route_view: Node3D = route["node"]
	var city_view := City.rooftop_view(Route.SPAWN, true)
	a.root.add_child(route_view)
	a.root.add_child(city_view)
	var bounds := AABB(Vector3(-Route.A_TOP_HX, 0, DECK_MIN_Z) * U,
		Vector3(Route.A_TOP_HX * 2.0, 22.0, DECK_MAX_Z - DECK_MIN_Z) * U)
	# The other buildings are scenery until the parkour level begins.
	var collision_area := bounds.grow(0.3 * U)
	for box: AABB in route["solids"]:
		if not box.intersects(collision_area):
			continue
		a.solids.append(box)
		a.add_shape(a._body, box.get_center(), box.size)
	var roof_lamps: Array[OmniLight3D] = []
	for child in route_view.get_children():
		if child is OmniLight3D and child.position.z <= DECK_MAX_Z * U:
			child.set_meta(&"roof_base_energy", child.light_energy)
			roof_lamps.append(child)
	a.rain(Vector3(0, 12, 7), Vector3(24, 2, 28), 2300)
	var lift := Lift.build(a, Lift.ROOF, 1.0)
	var fixtures := [_controls(Vector3(10.5, 1.25, -1.8)), _controls(Vector3(8.8, 1.25, 15.55))]
	return {"node": a.root, "name_cn": "楼顶", "hint": "", "floor_y": 0.0,
		"bounds": bounds, "walls": [], "cover": [], "solids": a.solids, "lamps": roof_lamps,
		# These source meshes already batch by material and keep their own LODs.
		"presentation_nodes": [route_view, city_view],
		"fixtures": fixtures, "relay_lamp": a.light(Vector3(8.8, 1.7, 16.0), Color("7acaff"), 1.2, 8), "lift": lift,
		"player_spawn": Transform3D(Basis(Vector3.UP, -1.84), ARRIVAL * U),
	}


func _controls(at: Vector3) -> Dictionary:
	a.box("cladding", Vector3(0.75, 1.58, 0.44), at + Vector3(0, -0.46, 0), true)
	a.box("steel", Vector3(0.53, 0.40, 0.08), at + Vector3(0.0, 0.16, 0.22))
	var view := a.box("cool", Vector3(0.27, 0.065, 0.026), at + Vector3(0.02, 0.12, 0.272))
	view.material_override = view.material_override.duplicate()
	var hint := Label3D.new()
	hint.font_size = 58
	hint.pixel_size = 0.004 * U
	hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hint.position = (at + Vector3(0, 0.04, 0.40)) * U
	a.root.add_child(hint)
	hint.hide()
	return {"screen": view, "hint": hint, "on": false}
