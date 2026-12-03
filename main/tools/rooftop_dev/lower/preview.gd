extends Node3D
## Dev-only preview of the lower-city archetypes.
## Build first, then:
##   LOWER_STYLE=1 DISPLAY=:10 godot --path main -- --rooftop-preview=res://tools/rooftop_dev/lower/preview.tscn ...
## LOWER_STYLE=-1 shows all six in a compact grid.

func _ready() -> void:
	var A = load("res://runtime/levels/rooftop_parkour/city/lower/lower_archetypes.gd")
	var Materials = load("res://runtime/levels/rooftop_parkour/city/city_materials.gd")
	var mats: Dictionary = Materials.materials()
	var specs := [
		[Vector2(44, 18), 78.0, 0, 1001],
		[Vector2(15, 26), 168.0, 1, 1002],
		[Vector2(38, 34), 52.0, 2, 1003],
		[Vector2(58, 46), 96.0, 3, 1004],
		[Vector2(26, 30), 132.0, 4, 1005],
		[Vector2(34, 26), 62.0, 5, 1006],
	]
	var only := int(OS.get_environment("LOWER_STYLE")) if OS.get_environment("LOWER_STYLE") != "" else -1
	var h_override := float(OS.get_environment("LOWER_H")) if OS.get_environment("LOWER_H") != "" else 0.0
	var grid := [Vector3(-95, 0, -62), Vector3(0, 0, -62), Vector3(95, 0, -62),
		Vector3(-95, 0, 58), Vector3(0, 0, 58), Vector3(95, 0, 58)]
	for i in specs.size():
		if only >= 0 and only != i:
			continue
		var sp = specs[i]
		var center: Vector3 = Vector3.ZERO if only >= 0 else grid[i]
		var lot := {"center": center, "footprint": sp[0],
			"height": h_override if h_override > 0.0 else sp[1],
			"seed": sp[3], "zone": "lower", "style": sp[2]}
		var res = A.build_lot(lot, 1, mats)
		print("[preview] ", res.get("archetype"), " tris=", res.get("tris"),
			" parts=", res.get("parts", []).size())
		for p in res.get("parts", []):
			var mi := MeshInstance3D.new()
			mi.mesh = p["mesh"]
			mi.transform = p["xf"]
			var key: String = p["mat"]
			mi.material_override = mats.get(key, mats["concrete"])
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)
