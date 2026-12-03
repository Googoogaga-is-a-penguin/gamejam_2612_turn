extends SceneTree

func _init() -> void:
	var A = load("res://content/levels/rooftop_parkour/src/city/lower/lower_archetypes.gd")
	var specs := [
		[Vector2(44, 18), 78.0, 0],
		[Vector2(15, 26), 168.0, 1],
		[Vector2(38, 34), 46.0, 2],
		[Vector2(58, 46), 96.0, 3],
		[Vector2(26, 30), 132.0, 4],
		[Vector2(34, 26), 62.0, 5],
		[Vector2(15, 26), 220.0, 1],
		[Vector2(38, 34), 220.0, 2],
		[Vector2(26, 30), 220.0, 4],
		[Vector2(44, 18), 40.0, 0],
		[Vector2(58, 46), 40.0, 3],
		[Vector2(34, 26), 40.0, 5],
	]
	for i in specs.size():
		var sp = specs[i]
		var lot := {"center": Vector3(i * 100.0, 0, 1800), "footprint": sp[0],
			"height": sp[1], "seed": 1000 + i, "zone": "lower", "style": sp[2]}
		var t0 := Time.get_ticks_msec()
		var res = A.build_lot(lot, 1, {})
		var ms := Time.get_ticks_msec() - t0
		var tris: int = res.get("tris", 0)
		print("h=%.0f style %d %s: tris=%d parts=%d platforms=%d lights=%d %dms" % [
			sp[1], sp[2], res.get("archetype", "?"), tris, res.get("parts", []).size(),
			res.get("platforms", []).size(), res.get("lights", []).size(), ms])
		var far = A.build_lot(lot, 0, {})
		print("   far tris=", far.get("tris", 0))
	quit()
