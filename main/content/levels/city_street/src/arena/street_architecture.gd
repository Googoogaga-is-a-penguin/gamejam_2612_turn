extends RefCounted
## Street-facing V4 Furnace Undercity construction.
## Structural shells preserve exact gameplay collision (`solid = true`), while high-detail
## Neo-Brutalist buttresses, refractory brick, flanged steam risers, and 3D windows stay `solid = false`.

const Set := preload("res://city_street/src/arena/street_set.gd")
const WORKSHOP := 0
const OFFICES := 1
const UTILITIES := 2


static func building(a: Set, at: Vector2, size: Vector3, side: float, style: int, seed: int) -> void:
	var x := at.x
	var face := at.y
	var width := size.x
	var height := size.y
	var depth := size.z
	var podium := 4.6 if style == WORKSHOP else (5.85 if style == OFFICES else 6.2)
	var floor_height := 3.2 if style == OFFICES else 2.85
	var setback := 1.05 + 0.36 * (seed % 3)
	var corner := -1.0 if seed % 2 == 0 else 1.0
	var skin := "brick" if style == WORKSHOP else ("concrete" if style == OFFICES else "concrete_dark")

	# --- Exact Gameplay Collision Shells (100% preserved) ---
	a.box("concrete", Vector3(width, podium, depth), Vector3(x, podium * 0.5, face + side * depth * 0.5), true)
	a.box("iron_armor", Vector3(width + 0.22, 0.38, 0.78), Vector3(x, podium - 0.20, face - side * 0.20), true)
	a.box("steel", Vector3(width - 0.18, 0.22, 0.36), Vector3(x, 0.16, face - side * 0.17), true)

	var upper_width := width - 1.4 - float(seed % 3) * 0.65
	var upper_x := x + corner * (width - upper_width) * 0.35
	var upper_face := face + side * setback
	a.box(skin, Vector3(upper_width, height - podium, depth - setback),
		Vector3(upper_x, (height + podium) * 0.5, upper_face + side * (depth - setback) * 0.5), true)

	# --- Visual Neo-Brutalist Podium Buttresses & Cornice Trim (`solid = false`) ---
	a.box("edge", Vector3(width + 0.28, 0.08, 0.84), Vector3(x, podium + 0.02, face - side * 0.21))
	for end_s: float in [-1.0, 1.0]:
		var bx := x + end_s * (width * 0.5 - 0.34)
		# Battered poured-concrete pier with black-iron tie-rod straps
		a.tapered_pier("concrete_dark", Vector2(0.72, 0.52), Vector2(0.46, 0.28), podium - 0.35,
			Vector3(bx, 0.18, face - side * 0.12), Vector2(0.0, side * 0.10))
		for band_y: float in [1.35, 2.75, 4.05]:
			if band_y < podium - 0.35:
				a.box("iron_armor", Vector3(0.78, 0.12, 0.42), Vector3(bx, band_y, face - side * 0.14))

	# Sloped concrete buttresses anchoring the upper setback tower
	for end_s: float in [-1.0, 1.0]:
		var up_bx := upper_x + end_s * (upper_width * 0.5 - 0.42)
		a.tapered_pier("concrete", Vector2(0.95, setback + 0.35), Vector2(0.54, 0.42),
			minf(height - podium - 0.4, 9.5),
			Vector3(up_bx, podium, face + side * (setback * 0.42)),
			Vector2(0.0, side * (setback * 0.36)))

	# --- Upper Facade 3D Recessed Industrial Windows, Louvers & External Hardware ---
	var rows := floori((height - podium - 0.8) / floor_height)
	var cols := maxi(3, floori(upper_width / 2.7))
	var bay := upper_width / cols
	for row in rows:
		var y := podium + 0.65 + (row + 0.5) * floor_height
		var recess := upper_face - side * 0.06
		a.box("iron_armor", Vector3(upper_width - 0.30, floor_height * 0.78, 0.12), Vector3(upper_x, y, recess))
		for col in cols:
			var px := upper_x - upper_width * 0.5 + (col + 0.5) * bay
			var pattern := (row * 9 + col * 13 + seed * 7) % 15
			var blank := (col == 0 and style == UTILITIES) or pattern == 14
			var width_in := bay - (0.62 if style == WORKSHOP else 0.34)
			var frame := recess - side * 0.13
			a.box("brick" if (blank and style != OFFICES) else "steel",
				Vector3(width_in + 0.16, floor_height * 0.72, 0.20), Vector3(px, y, frame))
			if blank:
				# Industrial vent louver on blank bay
				for lv in 4:
					a.box("edge", Vector3(width_in * 0.76, 0.055, 0.08),
						Vector3(px, y - 0.32 + lv * 0.22, frame - side * 0.11))
				continue

			var lit_mode := 0 # 0 = dark reflective glass, 1 = warm workshop/furnace, 2 = cool telemetry, 3 = dim amber
			if pattern < 3:
				lit_mode = 1 if (style != OFFICES or pattern == 0) else 2
			elif pattern == 3 or pattern == 8:
				lit_mode = 3

			# Outer dark reflective window pane + 3D interior room glow & silhouette bar
			a.box("glass", Vector3(width_in, floor_height * 0.60, 0.045), Vector3(px, y, frame - side * 0.08))
			if lit_mode > 0:
				var glow_key := "furnace_amber" if lit_mode == 1 else ("office_cool" if lit_mode == 2 else "office_warm")
				# Recessed glowing room backplane + ceiling fixture + dark workbench/machinery silhouette in front
				a.box(glow_key, Vector3(width_in * 0.90, floor_height * 0.52, 0.032), Vector3(px, y + 0.02, frame - side * 0.045))
				a.box("iron_armor", Vector3(width_in * 0.68, floor_height * 0.18, 0.055),
					Vector3(px - width_in * 0.08, y - floor_height * 0.19, frame - side * 0.09))

			# Heavy steel casement mullions, sill drip ledge & security bars
			a.box("edge", Vector3(0.068, floor_height * 0.62, 0.088), Vector3(px + width_in * 0.18, y, frame - side * 0.13))
			a.box("iron_armor", Vector3(width_in + 0.20, 0.11, 0.24), Vector3(px, y - floor_height * 0.34, frame - side * 0.14))
			if style != OFFICES or pattern % 3 == 0:
				a.box("steel", Vector3(width_in, 0.065, 0.095), Vector3(px, y + 0.18, frame - side * 0.14))

			# Exterior wall-mounted heat-exchanger / AC condenser unit on selected bays
			if (row + col + seed) % 7 == 0 and row > 0:
				var ac_z := frame - side * 0.34
				a.box("cladding", Vector3(0.86, 0.62, 0.46), Vector3(px - width_in * 0.15, y - 0.52, ac_z))
				a.box("iron_armor", Vector3(0.52, 0.48, 0.06), Vector3(px - width_in * 0.25, y - 0.52, ac_z - side * 0.24))
				a.line("steel", Vector3(px - width_in * 0.15, y - 0.83, ac_z), Vector3(px - width_in * 0.15, y - 1.08, recess), 0.045)

		for end: float in [-1.0, 1.0]:
			var return_x := upper_x + end * (upper_width * 0.5 + 0.025)
			var return_z := upper_face + side * (depth - setback) * 0.5
			var return_width := maxf(depth - setback - 1.80, 0.8)
			a.box("steel", Vector3(0.12, 0.20, return_width + 1.0), Vector3(return_x, y - 1.14, return_z))
			for bay_end: float in [-0.24, 0.24]:
				var at_z := return_z + return_width * bay_end
				var finish := "glass" if style != UTILITIES else "brick"
				a.box("iron_armor", Vector3(0.13, floor_height * 0.67, return_width * 0.37), Vector3(return_x, y, at_z))
				a.box(finish, Vector3(0.048, floor_height * 0.57, return_width * 0.30), Vector3(return_x + end * 0.078, y, at_z))
		if style == WORKSHOP or row % 2 == 0:
			a.box("concrete_dark", Vector3(upper_width + 0.24, 0.24, 0.58), Vector3(upper_x, y - 1.18, upper_face - side * 0.18))

	# Corner vertical armor pilasters + flanged high-rise steam riser + rooftop industrial crown
	for end: float in [-1.0, 1.0]:
		var px := upper_x + end * (upper_width * 0.5 - 0.20)
		a.box("iron_armor", Vector3(0.46, height - podium + 0.20, 0.38), Vector3(px, (height + podium) * 0.5, upper_face - side * 0.18))
		a.box("edge", Vector3(0.11, height - podium - 0.3, 0.42), Vector3(px - end * 0.19, (height + podium) * 0.5, upper_face - side * 0.19))

	var riser_x := upper_x - corner * (upper_width * 0.5 - 0.55)
	a.flanged_pipe("iron_armor", "edge",
		Vector3(riser_x, podium + 0.2, upper_face - side * 0.36),
		Vector3(riser_x, height + 0.8, upper_face - side * 0.36), 0.16, 3.6)

	# Heavy parapet cornice + rooftop boiler house + exhaust flue stack
	a.box("iron_armor", Vector3(upper_width + 0.48, 0.56, depth - setback + 0.48),
		Vector3(upper_x, height + 0.20, upper_face + side * (depth - setback) * 0.5))
	var pent_pos := Vector3(upper_x + corner * upper_width * 0.17, height + 0.95, upper_face + side * 3.85)
	a.box("cladding", Vector3(upper_width * 0.48, 1.45 + (seed % 3) * 0.35, 3.2), pent_pos)
	var flue_base := Vector3(upper_x - corner * upper_width * 0.24, height + 0.45, upper_face + side * 2.6)
	a.cyl_base("iron_armor", 0.44, 0.36, 3.2, flue_base, 12)
	a.ring("edge", 0.44, 0.06, flue_base + Vector3(0.0, 2.1, 0.0), Vector3.ZERO, 14)
	a.cyl_base("furnace_amber", 0.30, 0.30, 0.22, flue_base + Vector3(0.0, 3.05, 0.0), 10)
	if seed % 2 == 0:
		a.steam(flue_base + Vector3(0.0, 3.3, 0.0), Vector2(2.4, 3.8), Color(0.95, 0.58, 0.28), 0.22, float(seed) * 1.7)

	# Projecting vertical industrial / cyber sign bracket on upper facade (`y >= 7.8m`, well clear of street!)
	if seed % 2 == 1 and height >= 14.0:
		var sign_x := upper_x + corner * (upper_width * 0.36)
		var sign_y := minf(podium + 4.4, height - 2.6)
		var sign_z := upper_face - side * 0.95
		a.line("iron_armor", Vector3(sign_x, sign_y + 1.4, upper_face), Vector3(sign_x, sign_y + 1.4, sign_z - side * 0.35), 0.055)
		a.line("iron_armor", Vector3(sign_x, sign_y - 1.4, upper_face), Vector3(sign_x, sign_y - 1.4, sign_z - side * 0.35), 0.055)
		a.box("iron_armor", Vector3(0.18, 3.4, 0.78), Vector3(sign_x, sign_y, sign_z))
		var neon_k := "crimson" if (seed % 3 == 0) else ("furnace_amber" if style == WORKSHOP else "cool")
		a.box(neon_k, Vector3(0.22, 2.95, 0.58), Vector3(sign_x, sign_y, sign_z))

	match style:
		WORKSHOP: _workshop(a, x, face, side, width, podium, corner, seed % 2 == 0)
		OFFICES: _offices(a, x, face, side, width, podium, corner, seed % 2 == 0)
		UTILITIES: _utilities(a, x, face, side, width, podium, corner, seed % 2 == 0)


static func _workshop(a: Set, x: float, face: float, side: float, width: float, podium: float, corner: float, add_lamp := true) -> void:
	var front := face - side * 0.23
	var door := x + corner * width * 0.27
	var shutter := x - corner * width * 0.18
	var bay := width * 0.50

	# Refractory brick inlay panels on podium face
	a.box("brick", Vector3(width - 1.1, podium - 0.75, 0.08), Vector3(x, podium * 0.5, face - side * 0.03))

	# Riveted black-iron blast roller shutter (`solid = true` preserved!)
	a.box("iron_armor", Vector3(bay, 3.06, 0.26), Vector3(shutter, 1.64, front), true)
	for bar in 13:
		var bar_mat := "yellow" if bar == 1 else ("edge" if bar % 3 == 0 else "steel")
		a.box(bar_mat, Vector3(bay - 0.22, 0.062, 0.11), Vector3(shutter, 0.36 + 0.215 * bar, front - side * 0.165))
	for end: float in [-1.0, 1.0]:
		a.box("iron_armor", Vector3(0.26, 3.28, 0.30), Vector3(shutter + end * bay * 0.5, 1.72, front - side * 0.03))
		a.box("edge", Vector3(0.08, 2.95, 0.34), Vector3(shutter + end * (bay * 0.5 - 0.06), 1.68, front - side * 0.05))

	# 3D Workshop Observation Window & Armored Personnel Door (`solid = true` preserved!)
	a.box("graphite", Vector3(1.85, 3.2, 0.32), Vector3(door, 1.68, front), true)
	a.box("furnace_amber", Vector3(1.22, 1.78, 0.035), Vector3(door, 1.98, front - side * 0.165))
	a.box("iron_armor", Vector3(0.95, 0.52, 0.055), Vector3(door - 0.10, 1.32, front - side * 0.18))
	a.box("glass", Vector3(1.34, 1.98, 0.045), Vector3(door, 1.97, front - side * 0.205))
	for g_bar in 3:
		a.box("steel", Vector3(1.32, 0.042, 0.06), Vector3(door, 1.38 + g_bar * 0.56, front - side * 0.23))
	a.box("furnace_core", Vector3(1.05, 0.14, 0.04), Vector3(door, 2.82, front - side * 0.23))
	a.box("edge", Vector3(0.085, 0.38, 0.13), Vector3(door + corner * 0.44, 1.42, front - side * 0.24))

	# Heavy cantilevered blast hood over roller shutter (`solid = true` preserved!)
	a.box("iron_armor", Vector3(bay + 0.74, 0.24, 1.07), Vector3(shutter, 3.36, front - side * 0.29), true)
	a.box("yellow", Vector3(bay + 0.76, 0.075, 0.08), Vector3(shutter, 3.39, front - side * 0.83))
	a.box("warm", Vector3(bay - 1.0, 0.045, 0.085), Vector3(shutter, 3.215, front - side * 0.66))
	for dx: float in [-0.43, 0.43]:
		a.line("edge", Vector3(shutter + bay * dx, 3.39, front - side * 0.73), Vector3(shutter + bay * dx, 4.28, face), 0.075)

	# Wall-mounted Flanged Steam Riser + Pressure Gauge Box
	var pipe_x := x + corner * (width * 0.44)
	var pipe_z := front - side * 0.22
	a.flanged_pipe("zinc", "edge", Vector3(pipe_x, 0.35, pipe_z), Vector3(pipe_x, podium + 0.35, pipe_z), 0.12, 1.55)
	_pressure_gauge_box(a, Vector3(pipe_x - corner * 0.48, 1.68, front - side * 0.12), side)

	if add_lamp:
		a.light(Vector3(door, 3.38, front - side * 0.96), Color("ff9448"), 2.05, 10.5)


static func _offices(a: Set, x: float, face: float, side: float, width: float, podium: float, corner: float, add_lamp := true) -> void:
	var front := face - side * 0.25
	var portal := x + corner * width * 0.19

	# Exact solid shells preserved
	a.box("iron_armor", Vector3(width - 1.2, 3.8, 0.27), Vector3(x, 2.27, front), true)
	for i in 6:
		var px := x + (i - 2.5) * (width - 2.0) / 6.0
		var w_bay := (width - 2.0) / 6.0 - 0.18
		var is_lit := (i % 3 != 1)
		if is_lit:
			var int_key := "office_cool" if (i % 2 == 0) else "office_warm"
			a.box(int_key, Vector3(w_bay * 0.90, 2.42, 0.032), Vector3(px, 2.62, front - side * 0.145))
			a.box("iron_armor", Vector3(w_bay * 0.72, 0.48, 0.048), Vector3(px, 1.72, front - side * 0.165))
		a.box("glass", Vector3(w_bay, 2.60, 0.045), Vector3(px, 2.62, front - side * 0.185))
		a.box("alloy", Vector3(0.11, 3.52, 0.28), Vector3(px - (width - 2.0) / 12.0, 2.32, front - side * 0.15))

	a.box("graphite", Vector3(3.02, 3.72, 0.34), Vector3(portal, 1.86, front - side * 0.32), true)
	a.box("office_cool", Vector3(2.26, 2.38, 0.032), Vector3(portal, 1.60, front - side * 0.48))
	a.box("glass", Vector3(2.45, 2.57, 0.045), Vector3(portal, 1.60, front - side * 0.515))
	a.box("edge", Vector3(0.15, 2.75, 0.17), Vector3(portal, 1.63, front - side * 0.54))

	a.box("iron_armor", Vector3(6.4, 0.30, 2.12), Vector3(portal, 4.05, front - side * 0.69), true)
	a.box("edge", Vector3(6.46, 0.08, 2.16), Vector3(portal, 4.19, front - side * 0.69))
	a.box("cool", Vector3(5.86, 0.052, 0.095), Vector3(portal, 3.88, front - side * 1.60))
	a.box("concrete_dark", Vector3(width - 0.65, 0.86, 0.24), Vector3(x, podium - 0.76, front - side * 0.04))

	# Flanged utility riser & telemetry box on opposite flank
	var pipe_x := x - corner * (width * 0.44)
	a.flanged_pipe("steel", "edge", Vector3(pipe_x, 0.35, front - side * 0.20), Vector3(pipe_x, podium + 0.35, front - side * 0.20), 0.11, 1.7)
	_pressure_gauge_box(a, Vector3(pipe_x + corner * 0.42, 1.72, front - side * 0.14), side)

	if add_lamp:
		a.light(Vector3(portal, 3.70, front - side * 1.34), Color("88cdfc"), 1.85, 11.5)


static func _utilities(a: Set, x: float, face: float, side: float, width: float, podium: float, corner: float, add_lamp := true) -> void:
	var front := face - side * 0.26
	a.box("brick", Vector3(width - 0.9, podium - 0.7, 0.08), Vector3(x, podium * 0.5, face - side * 0.03))

	for i in 3:
		var bay := (width - 1.5) / 3.0
		var px := x + (i - 1.0) * bay
		# Exact solid bay shell preserved
		a.box("iron_armor", Vector3(bay - 0.2, podium - 1.56, 0.35), Vector3(px, (podium - 1.18) * 0.5, front), true)
		a.box("graphite", Vector3(bay - 0.52, 2.18, 0.09), Vector3(px, 3.00, front - side * 0.20))
		# Glowing subterranean furnace core visible behind heavy armored louver slats
		if i != 1:
			a.box("furnace_core" if i == 0 else "furnace_amber",
				Vector3(bay - 0.74, 1.62, 0.04), Vector3(px, 2.98, front - side * 0.245))
		for v in 8:
			a.box("edge", Vector3(bay - 0.64, 0.095, 0.18), Vector3(px, 2.18 + v * 0.215, front - side * 0.32))
		a.box("crimson" if i == 0 else "warning", Vector3(0.24, 0.075, 0.10), Vector3(px + bay * 0.35, 1.68, front - side * 0.27))

	# Heavy triple flanged geothermal steam risers + valve wheels + pressure gauge manifold
	for i in 3:
		var px := x + corner * (width * 0.40 - i * 0.50)
		var pipe := front - side * 0.65
		a.flanged_pipe("zinc" if i == 1 else "iron_armor", "edge",
			Vector3(px, 0.45, pipe), Vector3(px, 6.46 + i * 0.34, pipe), 0.145, 1.65)
		a.line("iron_armor", Vector3(px, 6.46 + i * 0.34, pipe), Vector3(px, 6.46 + i * 0.34, face + side * 1.55), 0.145)
		for y: float in [1.30, 3.52, 5.42]:
			a.box("steel", Vector3(0.34, 0.17, 0.68), Vector3(px, y, front - side * 0.44))
		if i == 1:
			a.ring("crimson", 0.22, 0.035, Vector3(px, 1.82, pipe - side * 0.18), Vector3(PI * 0.5, 0.0, 0.0), 16)

	_pressure_gauge_box(a, Vector3(x - corner * (width * 0.38), 1.65, front - side * 0.22), side)

	var lamp_x := x - corner * width * 0.23
	a.box("iron_armor", Vector3(0.82, 0.26, 0.80), Vector3(lamp_x, 4.82, front - side * 0.30))
	a.box("furnace_amber", Vector3(0.62, 0.055, 0.56), Vector3(lamp_x, 4.67, front - side * 0.33))
	if add_lamp:
		a.light(Vector3(lamp_x, 4.50, front - side * 0.86), Color("ff8b42"), 2.05, 11.0)


static func _pressure_gauge_box(a: Set, at: Vector3, side: float) -> void:
	var out := -side
	a.box("iron_armor", Vector3(0.54, 0.68, 0.22), at)
	a.box("edge", Vector3(0.58, 0.05, 0.25), at + Vector3(0.0, 0.33, 0.0))
	# Twin pressure gauge dials + indicator LEDs + handwheel valve
	for gx: float in [-0.13, 0.13]:
		a.cyl_base("alloy", 0.095, 0.095, 0.05, at + Vector3(gx, 0.12, out * 0.11), 12, Vector3(PI * 0.5, 0.0, 0.0))
		a.box("warm", Vector3(0.09, 0.09, 0.02), at + Vector3(gx, 0.12, out * 0.145))
	a.box("crimson", Vector3(0.07, 0.045, 0.03), at + Vector3(-0.14, -0.14, out * 0.12))
	a.box("cool", Vector3(0.14, 0.045, 0.03), at + Vector3(0.10, -0.14, out * 0.12))
