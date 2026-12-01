extends SceneTree
## Headless sanity check for the upper archetypes: builds every style at far and
## near detail, reports triangle/part/platform/light counts and the 30k budget.

const A := preload("res://rooftop_parkour/src/city/upper/upper_archetypes.gd")


func _init() -> void:
	var ok := true
	for detail in [0, 1]:
		var total := 0
		for style in 6:
			var lot := {
				"center": Vector3(float(style) * 140.0 - 350.0, 0.0, 4300.0),
				"footprint": Vector2(46.0 + float(style) * 9.0, 42.0 + float((style * 7) % 31)),
				"height": 170.0 + float(style) * 48.0,
				"seed": 1000 + style * 77,
				"zone": "upper",
				"style": style,
			}
			var t0 := Time.get_ticks_usec()
			var r: Dictionary = A.build_lot(lot, detail, {})
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			var tris := int(r.get("tris", 0))
			total += tris
			var parts: Array = r.get("parts", [])
			var plats: Array = r.get("platforms", [])
			var lights: Array = r.get("lights", [])
			var boards: Array = r.get("billboards", [])
			print("detail=%d style=%d %-16s h=%.0f tris=%5d parts=%2d plats=%d lights=%d boards=%d ms=%.2f" % [
				detail, style, String(r.get("archetype", "?")), float(r.get("height", 0.0)),
				tris, parts.size(), plats.size(), lights.size(), boards.size(), ms])
			if detail == 1:
				print("    by_mat=", r.get("tri_by_mat", {}))
			for p in parts:
				if p.get("mesh") == null:
					ok = false
					print("  BAD part with null mesh: ", p.get("mat", "?"))
			if detail == 1 and tris > 30000:
				ok = false
				print("  OVER 30k near budget")
			if detail == 0 and tris > 1000:
				ok = false
				print("  OVER 1k far budget")
			if plats.is_empty():
				ok = false
				print("  no roof platform")
		print("detail=%d TOTAL tris=%d" % [detail, total])
	# central tower reserve must be empty
	var guard := A.build_lot({
		"center": Vector3(0.0, 0.0, 5450.0), "footprint": Vector2(60, 60),
		"height": 300.0, "seed": 7, "zone": "upper", "style": 0,
	}, 1, {})
	if (guard.get("parts", []) as Array).size() != 0:
		ok = false
		print("central guard failed")
	print("UPPER SELFTEST: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
