extends SceneTree

func _init() -> void:
	var Geom = load("res://content/levels/rooftop_parkour/src/city/lower/lower_geom.gd")
	var g = Geom.new(7, 25000)
	g.use("facade_a", Color(0.6, 0.55, 0.48))
	g.bevel_box(Vector3(0, 10, 0), Vector3(20, 20, 12), 0.25)
	g.use("concrete", Color(0.42, 0.42, 0.4))
	g.box(Vector3(0, 0.2, 0), Vector3(24, 0.4, 16))
	g.use("metal", Color(0.4, 0.42, 0.45))
	g.cyl(Vector3(5, 20, 3), 0.8, 3.0, 12)
	g.tube(Vector3(-9, 0, -5), Vector3(-9, 22, -5), 0.12, 8)
	g.use("neon", Color(1, 0.4, 0.8))
	g.disc(Vector3(0, 24, 0), Vector3.UP, 1.5, 12)
	g.use("facade_glass", Color(0.5, 0.6, 0.7))
	var poly := PackedVector2Array([Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8)])
	g.prism(poly, 24, 30, true, false)
	print("tris=", g.count(), " parts=", g.commit(Vector3(100, 0, 200)).size())
	quit()
