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
	if "--rooftop-capture" in OS.get_cmdline_user_args() or "--rooftop-skip-prewarm" in OS.get_cmdline_user_args():
		a.root.tree_entered.connect(func() -> void:
			var cs := a.root.get_tree().current_scene
			if cs != null:
				cs.set_meta(&"skip_shader_warmup", true), CONNECT_ONE_SHOT)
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
	_dress_lift_and_apron(Lift.ROOF)
	return {"node": a.root, "name_cn": "高顶侧迎霜锷", "hint": "", "floor_y": 0.0,
		"bounds": bounds, "walls": [], "cover": [], "solids": a.solids, "lamps": roof_lamps,
		"route_geometry_revision": Route.ROUTE_GEOMETRY_REVISION,
		# These source meshes already batch by material and keep their own LODs.
		"presentation_nodes": [route_view, city_view], "stable_rooftop_lights": true,
		"fixtures": fixtures, "fixture_buttons": true, "relay_lamp": a.light(Vector3(8.8, 1.7, 16.0), Color("7acaff"), 1.2, 8), "lift": lift,
		"player_spawn": Transform3D(Basis(Vector3.UP, -1.84), ARRIVAL * U),
	}


func _controls(at: Vector3) -> Dictionary:
	a.box("cladding", Vector3(0.75, 1.58, 0.44), at + Vector3(0, -0.46, 0), true)
	# V4 non-colliding armored industrial relay pedestal trim (solid = false)
	a.box("graphite", Vector3(0.86, 0.18, 0.54), at + Vector3(0.0, -1.16, 0.0))
	for sx: float in [-0.38, 0.38]:
		a.box("graphite", Vector3(0.06, 1.52, 0.48), at + Vector3(sx, -0.44, 0.01))
	a.box("edge", Vector3(0.80, 0.07, 0.52), at + Vector3(0.0, 0.35, 0.04))
	a.box("yellow", Vector3(0.68, 0.045, 0.02), at + Vector3(0.0, -0.22, 0.23))
	a.box("steel", Vector3(0.53, 0.40, 0.08), at + Vector3(0.0, 0.16, 0.22))
	var view := a.box("cool", Vector3(0.27, 0.065, 0.026), at + Vector3(0.02, 0.12, 0.272))
	view.material_override = view.material_override.duplicate()
	var control := at + Vector3(0.17, 0.015, 0.28)
	a.box("graphite", Vector3(0.145, 0.13, 0.078), control)
	a.box("steel", Vector3(0.108, 0.090, 0.035), control + Vector3.BACK * 0.052)
	var hint := Label3D.new()
	hint.position = (control + Vector3(0, 0.19, 0.14)) * U
	a.root.add_child(hint)
	hint.hide()
	return {"screen": view, "hint": hint, "on": false}


## Purely visual V4 heavy-industrial freight lift hoist superstructure & exit apron
## (called AFTER Lift.build & _controls, with solid = false so a.solids indices are 100% untouched).
func _dress_lift_and_apron(at: Vector3) -> void:
	# Overhead steel hoist gantry frame above the lift roof (y = 3.58..4.95)
	for side: float in [-1.0, 1.0]:
		a.box("graphite", Vector3(0.34, 1.45, 0.34), at + Vector3(-1.55, 4.25, side * 2.42))
		a.box("graphite", Vector3(0.34, 1.45, 0.34), at + Vector3(1.55, 4.25, side * 2.42))
		a.line("steel", at + Vector3(-1.55, 3.60, side * 2.42), at + Vector3(1.55, 4.85, side * 2.42), 0.045)
	a.box("steel", Vector3(4.35, 0.32, 0.36), at + Vector3(0.0, 4.88, -2.42))
	a.box("steel", Vector3(4.35, 0.32, 0.36), at + Vector3(0.0, 4.88, 2.42))
	a.box("graphite", Vector3(1.35, 0.48, 5.25), at + Vector3(-0.25, 4.92, 0.0))
	a.box("zinc", Vector3(0.95, 0.62, 1.65), at + Vector3(-0.25, 4.15, 0.0))
	for cz: float in [-0.55, 0.55]:
		a.line("edge", at + Vector3(-0.25, 4.65, cz), at + Vector3(-1.85, 3.58, cz), 0.035)
	# Rear counterweight guide columns on the outer (-X) shaft side (clear of east exit!)
	for cz: float in [-1.65, 1.65]:
		a.line("graphite", at + Vector3(-2.28, 0.05, cz), at + Vector3(-2.28, 4.75, cz), 0.09)
	a.box("warning", Vector3(0.12, 0.14, 0.42), at + Vector3(2.18, 3.36, 0.0))
	# Flush hazard threshold markings outside the east lift doors
	a.box("yellow", Vector3(0.16, 0.008, 3.20), at + Vector3(2.38, 0.006, 0.0))
	for sz: float in [-1.52, 1.52]:
		a.box("yellow", Vector3(0.85, 0.008, 0.12), at + Vector3(2.75, 0.006, sz))
	# Warm tungsten industrial arrival wash outside lift doors
	a.light(at + Vector3(2.85, 3.45, 0.0), Color("ffb469"), 3.8, 11.5)
