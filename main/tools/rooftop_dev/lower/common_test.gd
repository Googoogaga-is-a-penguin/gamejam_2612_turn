extends SceneTree

func _init() -> void:
	var Common = load("res://content/levels/rooftop_parkour/src/city/lower/lower_common.gd")
	var Geom = load("res://content/levels/rooftop_parkour/src/city/lower/lower_geom.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var g = Geom.new(42, 25000)
	var pal = Common.facade_palette(rng, 0)
	Common.ground_floor(g, 40, 18, pal["a"], pal["trim"], rng, true)
	Common.tier_box(g, 0, 0, 4.6, 60, 40, 18, pal["a"])
	Common.floor_bands(g, 0, 0, 40, 18, 4.6, 60, 3.2, pal["trim"], 1)
	Common.pilasters(g, 0, 0, 40, 18, 4.6, 60, 4.2, pal["trim"])
	Common.corner_trim(g, 0, 0, 40, 18, 4.6, 60, pal["trim"])
	for i in 4:
		Common.balcony(g, 40, 18, 0, -12.0 + i * 8.0, 12.0 + i * 3.5, 4.2, 1.5, i % 2 == 0, i == 0, rng, Color(0.3, 0.4, 0.5))
	Common.ac_field(g, 40, 18, 10, 3.2, 4, [0, 2], rng, Color(0.3, 0.4, 0.5))
	var p = Common.parking_pods(g, 40, 18, 60, 2, 3.2, 1, rng, 4)
	Common.bridge_hooks(g, 40, 18, 60, 1, 1)
	Common.rain_streaks(g, 40, 18, 60, 0, rng, 8)
	Common.neon_dressing(g, 40, 18, 60, [0, 2], rng, Color(0.9, 0.3, 0.6), 1)
	Common.pipes(g, 40, 18, 60, rng)
	Common.roof_deck(g, 40, 18, 60, pal["trim"], rng, 1, 0)
	print("tris=", g.count(), " platforms=", p["platforms"].size(), " lights=", p["lights"].size())
	var parts = g.commit(Vector3(0, 0, 1800))
	print("parts=", parts.size())
	for pr in parts:
		var tri: int = pr["mesh"].surface_get_array_index_len(0) / 3
		print("  ", pr["mat"], " tris=", tri)
	quit()
