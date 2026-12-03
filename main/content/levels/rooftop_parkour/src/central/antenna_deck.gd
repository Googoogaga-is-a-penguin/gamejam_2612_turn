extends RefCounted
## Shared model of the central tower's landing deck and uplink, in local metres.

const Set := preload("res://content/levels/city_street/src/arena/street_set.gd")
const DeckShader := preload("res://rooftop_parkour/src/central/antenna_deck.gdshader")
const U := Set.U
const DECK_HALF := 52.0
const FOLD_START := Vector3(0, 0, 27.0)
const MAST_BASE := Vector3(-44.0, -11.5, 63.6)
const REFLECTOR := Vector3(-44.0, 29.2, 63.6)
const DISH_RADIUS := 8.4
const DISH_DEPTH := 2.85
const DISH_SECTORS := 12
const DISH_SLICE := TAU / float(DISH_SECTORS)

var a := Set.new()
var feed_lights: Array[MeshInstance3D] = []


static func build() -> Dictionary:
	return new()._build()


func _build() -> Dictionary:
	a.root.name = "CentralTowerLandingDeck"
	_build_flat_deck()
	var feed := _build_uplink()
	a.light(Vector3(0, 10.5, 7.0), Color("b8d9ef"), 17.0, 58.0)
	a.light(Vector3(-19.0, 9.5, 23.0), Color("93bde7"), 20.0, 53.0)
	a.light(Vector3(25.0, 8.5, 18.0), Color("dda582"), 13.0, 52.0)
	return {"node": a.root, "solids": a.solids, "feed_lights": feed_lights, "feed_point": feed * U}


func _build_flat_deck() -> void:
	var width := DECK_HALF * 2.0
	a.box("concrete", Vector3(width, 5.8, width), Vector3(0, -2.90, 0), true)
	a.box("graphite", Vector3(93.5, 11.2, 93.5), Vector3(0, -11.4, 0))
	var skin := PlaneMesh.new()
	skin.size = Vector2.ONE * width
	var finish := ShaderMaterial.new()
	finish.shader = DeckShader
	finish.set_shader_parameter("deck_half", DECK_HALF)
	var surface := MeshInstance3D.new()
	surface.name = "FlushLandingDeck"
	surface.mesh = skin
	surface.material_override = finish
	surface.position.y = 0.012 * U
	surface.scale = Vector3.ONE * U
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.root.add_child(surface)
	# The cladding and aviation lighting are on the vertical fascia under the walking surface.
	for side: float in [-1.0, 1.0]:
		for offset: float in [-39.0, -26.0, -13.0, 0.0, 13.0, 26.0, 39.0]:
			var edge := side * (DECK_HALF + 0.012)
			a.box("steel", Vector3(12.58, 4.2, 0.13), Vector3(offset, -2.52, edge))
			a.box("steel", Vector3(0.13, 4.2, 12.58), Vector3(edge, -2.52, offset))
			a.box("cool", Vector3(1.44, 0.08, 0.12), Vector3(offset, -0.30, edge + side * 0.09))
			a.box("cool", Vector3(0.12, 0.08, 1.44), Vector3(edge + side * 0.09, -0.30, offset))


func _build_uplink() -> Vector3:
	# The support saddle grows out of the shaft below the playable roof.
	for x: float in [-48.0, -40.0]:
		var flange := Vector3(x, -4.1, 51.7)
		a.box("steel", Vector3(2.35, 3.0, 0.84), flange, true)
		a.line("cladding", flange, MAST_BASE + Vector3(x - MAST_BASE.x, 0.2, -1.9), 0.64)
		a.line("alloy", flange - Vector3.UP * 1.40, MAST_BASE + Vector3(0, -7.7, 1.0), 0.49)
	var corner_seat := Vector3(-51.9, -5.8, 47.0)
	a.box("steel", Vector3(0.82, 2.2, 3.2), corner_seat, true)
	a.line("cladding", corner_seat, MAST_BASE + Vector3(-3.4, 0.5, 4.8), 0.57)
	a.box("graphite", Vector3(10.2, 1.35, 10.2), MAST_BASE, true)
	a.box("alloy", Vector3(9.9, 0.22, 9.90), MAST_BASE + Vector3.UP * 0.78)
	_build_mast()
	var bore := Vector3(0.52, 0.58, -0.62).normalized()
	var horizontal := Vector3.UP.cross(bore).normalized()
	var orientation := Basis(horizontal, bore.cross(horizontal), bore)
	var feed := REFLECTOR + bore * 5.75
	_build_reflector(orientation, feed)
	var flood := MAST_BASE + Vector3(3.2, 36.5, -3.1)
	a.box("steel", Vector3(0.62, 0.38, 0.55), flood)
	var lamp := SpotLight3D.new()
	lamp.name = "ReflectorServiceLight"
	a.root.add_child(lamp)
	lamp.position = flood * U
	lamp.transform = lamp.transform.looking_at((REFLECTOR + bore * 1.6) * U)
	lamp.light_color = Color("b0d6ff")
	lamp.light_energy = 31.0
	lamp.spot_range = 22.0 * U
	lamp.spot_angle = 58.0
	lamp.spot_attenuation = 1.25
	return feed


func _build_mast() -> void:
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for bay in 6:
		var lower_y := float(bay) * 6.0 + 0.6
		var upper_y := lower_y + 6.0
		var bottom := lerpf(4.44, 1.44, float(bay) / 6.0)
		var top := lerpf(4.44, 1.44, float(bay + 1) / 6.0)
		for i in corners.size():
			var c: Vector2 = corners[i]
			var n: Vector2 = corners[(i + 1) % corners.size()]
			var from := MAST_BASE + Vector3(c.x * bottom, lower_y, c.y * bottom)
			var to := MAST_BASE + Vector3(c.x * top, upper_y, c.y * top)
			var next := MAST_BASE + Vector3(n.x * top, upper_y, n.y * top)
			a.line("alloy", from, to, 0.235)
			a.line("steel", to, next, 0.19)
			a.line("edge", from, next if (bay + i) % 2 == 0 else to.lerp(next, 0.5), 0.121)
		if bay in [0, 2, 4]:
			var at := MAST_BASE + Vector3(0, upper_y, -top)
			a.box("cladding", Vector3(top * 1.55, 0.85, 0.50), at)
			_add_feed_light(at - Vector3(0, 0, 0.29), Vector3(top * 1.31, 0.14, 0.11))
	var top_deck := MAST_BASE + Vector3.UP * 36.8
	a.box("graphite", Vector3(5.35, 1.32, 5.35), top_deck)
	a.box("edge", Vector3(5.62, 0.16, 5.62), top_deck + Vector3.UP * 0.65)
	a.box("alloy", Vector3(2.54, 3.95, 2.54), REFLECTOR - Vector3.UP * 1.45)
	for side: float in [-1.0, 1.0]:
		var at := top_deck + Vector3(2.53 * side, 1.19, -2.53)
		a.line("steel", at - Vector3.UP * 0.52, at, 0.12)
		a.box("warning", Vector3(0.30, 0.18, 0.30), at)


func _build_reflector(orientation: Basis, feed: Vector3) -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("536b7e")
	steel.metallic = 0.54
	steel.roughness = 0.50
	steel.emission_enabled = true
	steel.emission = Color("567b99")
	steel.emission_energy_multiplier = 0.10
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	steel.vertex_color_use_as_albedo = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sector in DISH_SECTORS:
		var start := float(sector) * DISH_SLICE
		var tint := Color("d8e4ef") if sector % 3 == 0 else Color("adbaca")
		st.set_color(tint)
		for arc in 6:
			var first := start + lerpf(0.012, DISH_SLICE - 0.012, float(arc) / 6.0)
			var last := start + lerpf(0.012, DISH_SLICE - 0.012, float(arc + 1) / 6.0)
			for band in 5:
				var near := lerpf(0.045, 1.0, float(band) / 5.0)
				var far := lerpf(0.045, 1.0, float(band + 1) / 5.0)
				var p0 := _dish_point(orientation, first, near)
				var p1 := _dish_point(orientation, last, near)
				var p2 := _dish_point(orientation, first, far)
				var p3 := _dish_point(orientation, last, far)
				for vertex: Vector3 in [p0, p2, p1, p1, p2, p3]:
					st.add_vertex(vertex * U)
		for rib in 5:
			a.line("edge", _dish_point(orientation, start, float(rib) / 5.0),
				_dish_point(orientation, start, float(rib + 1) / 5.0), 0.083)
		if sector % 4 == 1:
			a.line("alloy", _dish_point(orientation, start, 0.69), feed, 0.12)
	st.generate_normals()
	var dish := MeshInstance3D.new()
	dish.name = "ParabolicUplinkReflector"
	dish.mesh = st.commit()
	dish.material_override = steel
	a.root.add_child(dish)
	for i in 60:
		var p0 := _dish_point(orientation, float(i) * TAU / 60.0, 1.0)
		var p1 := _dish_point(orientation, float(i + 1) * TAU / 60.0, 1.0)
		a.line("alloy", p0, p1, 0.13)
		if i % 15 < 5:
			a.line("cool", p0 + orientation.z * 0.07, p1 + orientation.z * 0.07, 0.042)
	a.line("steel", feed - orientation.z * 0.98, feed + orientation.z * 0.62, 0.45)
	_add_feed_light(feed + orientation.z * 0.62, Vector3(0.65, 0.58, 0.65))


func _dish_point(orientation: Basis, angle: float, radius: float) -> Vector3:
	return REFLECTOR + orientation * Vector3(cos(angle) * radius * DISH_RADIUS,
		sin(angle) * radius * DISH_RADIUS, DISH_DEPTH * radius * radius)


func _add_feed_light(at: Vector3, size: Vector3) -> void:
	var strip := a.box("cool", size, at)
	strip.material_override = strip.material_override.duplicate()
	feed_lights.append(strip)
