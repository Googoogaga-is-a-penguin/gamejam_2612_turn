extends SceneTree

func _init() -> void:
	var Geom = load("res://content/levels/rooftop_parkour/src/city/lower/lower_geom.gd")
	var g = Geom.new(1, 100000)
	var t0 := Time.get_ticks_usec()
	for i in 3000:
		g.use("facade_a", Color(0.5, 0.5, 0.5))
		g.box(Vector3(i * 0.1, 5, 0), Vector3(4, 10, 3))
	var dt := Time.get_ticks_usec() - t0
	print("boxes=", 3000, " tris=", g.count(), " us=", dt, " us/tri=", float(dt) / g.count())
	var g2 = Geom.new(2, 100000)
	t0 = Time.get_ticks_usec()
	for i in 3000:
		g2.use("metal", Color(0.5, 0.5, 0.5))
		g2.cyl(Vector3(i * 0.1, 5, 0), 0.1, 3.0, 8, true, true)
	dt = Time.get_ticks_usec() - t0
	print("cyls=3000 tris=", g2.count(), " us=", dt, " us/tri=", float(dt) / g2.count())
	quit()
