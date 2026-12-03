extends RefCounted
## Street-facing construction. Structural shells provide gameplay collision, while the pieces
## that dress the face stay behind the frontage line or follow existing solid ledges.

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
	var skin := "zinc" if style == WORKSHOP else ("alloy" if style == OFFICES else "graphite")
	a.box("concrete", Vector3(width, podium, depth), Vector3(x, podium * 0.5, face + side * depth * 0.5), true)
	a.box(skin, Vector3(width + 0.22, 0.38, 0.78), Vector3(x, podium - 0.20, face - side * 0.20), true)
	a.box("steel", Vector3(width - 0.18, 0.22, 0.36), Vector3(x, 0.16, face - side * 0.17), true)
	var upper_width := width - 1.4 - float(seed % 3) * 0.65
	var upper_x := x + corner * (width - upper_width) * 0.35
	var upper_face := face + side * setback
	a.box(skin, Vector3(upper_width, height - podium, depth - setback),
		Vector3(upper_x, (height + podium) * 0.5, upper_face + side * (depth - setback) * 0.5), true)
	var rows := floori((height - podium - 0.8) / floor_height)
	var cols := maxi(3, floori(upper_width / 2.7))
	var bay := upper_width / cols
	for row in rows:
		var y := podium + 0.65 + (row + 0.5) * floor_height
		var recess := upper_face - side * 0.06
		a.box("graphite", Vector3(upper_width - 0.33, floor_height * 0.76, 0.12), Vector3(upper_x, y, recess))
		for col in cols:
			var px := upper_x - upper_width * 0.5 + (col + 0.5) * bay
			var pattern := (row * 9 + col * 13 + seed * 7) % 15
			var blank := (col == 0 and style == UTILITIES) or pattern == 14
			var width_in := bay - (0.62 if style == WORKSHOP else 0.34)
			var frame := recess - side * 0.13
			a.box(skin if blank else "steel", Vector3(width_in + 0.14, floor_height * 0.71, 0.18), Vector3(px, y, frame))
			if blank:
				continue
			var tint := "glass"
			if pattern < 3:
				tint = "office_warm" if style == WORKSHOP or pattern == 0 else "office_cool"
			elif pattern == 3:
				tint = "office_violet"
			a.box(tint, Vector3(width_in, floor_height * 0.60, 0.052), Vector3(px, y, frame - side * 0.10))
			a.box("edge", Vector3(0.068, floor_height * 0.61, 0.076), Vector3(px + width_in * 0.19, y, frame - side * 0.14))
			if style != OFFICES or pattern % 3 == 0:
				a.box("steel", Vector3(width_in, 0.074, 0.082), Vector3(px, y - 0.41, frame - side * 0.14))
		for end: float in [-1.0, 1.0]:
			var return_x := upper_x + end * (upper_width * 0.5 + 0.025)
			var return_z := upper_face + side * (depth - setback) * 0.5
			var return_width := maxf(depth - setback - 1.80, 0.8)
			a.box("steel", Vector3(0.11, 0.19, return_width + 1.0), Vector3(return_x, y - 1.14, return_z))
			for bay_end: float in [-0.24, 0.24]:
				var at_z := return_z + return_width * bay_end
				var finish := "glass" if style != UTILITIES else "graphite"
				a.box("steel", Vector3(0.12, floor_height * 0.67, return_width * 0.37), Vector3(return_x, y, at_z))
				a.box(finish, Vector3(0.045, floor_height * 0.57, return_width * 0.30), Vector3(return_x + end * 0.078, y, at_z))
		if style == WORKSHOP or row % 2 == 0:
			a.box(skin, Vector3(upper_width + 0.08, 0.19, 0.52), Vector3(upper_x, y - 1.18, upper_face - side * 0.16))
	for end: float in [-1.0, 1.0]:
		var px := upper_x + end * (upper_width * 0.5 - 0.2)
		a.box("steel", Vector3(0.43, height - podium + 0.16, 0.35), Vector3(px, (height + podium) * 0.5, upper_face - side * 0.17))
		a.box("edge", Vector3(0.10, height - podium - 0.3, 0.39), Vector3(px - end * 0.19, (height + podium) * 0.5, upper_face - side * 0.18))
	a.box("steel", Vector3(upper_width + 0.38, 0.50, depth - setback + 0.38),
		Vector3(upper_x, height + 0.17, upper_face + side * (depth - setback) * 0.5))
	a.box(skin, Vector3(upper_width * 0.49, 1.21 + seed % 3 * 0.32, 3.1),
		Vector3(upper_x + corner * upper_width * 0.17, height + 0.87, upper_face + side * 4.25))
	match style:
		WORKSHOP: _workshop(a, x, face, side, width, corner)
		OFFICES: _offices(a, x, face, side, width, podium, corner)
		UTILITIES: _utilities(a, x, face, side, width, podium, corner)


static func _workshop(a: Set, x: float, face: float, side: float, width: float, corner: float) -> void:
	var front := face - side * 0.23
	var door := x + corner * width * 0.27
	var shutter := x - corner * width * 0.18
	var bay := width * 0.50
	a.box("steel", Vector3(bay, 3.06, 0.26), Vector3(shutter, 1.64, front), true)
	for bar in 12:
		a.box("edge", Vector3(bay - 0.21, 0.047, 0.11), Vector3(shutter, 0.42 + 0.227 * bar, front - side * 0.17))
	for end: float in [-1.0, 1.0]:
		a.box("zinc", Vector3(0.23, 3.27, 0.27), Vector3(shutter + end * bay * 0.5, 1.72, front))
	a.box("graphite", Vector3(1.85, 3.2, 0.32), Vector3(door, 1.68, front), true)
	a.box("glass", Vector3(1.34, 1.98, 0.08), Vector3(door, 1.97, front - side * 0.19))
	a.box("office_warm", Vector3(1.05, 0.23, 0.04), Vector3(door, 2.75, front - side * 0.24))
	a.box("edge", Vector3(0.081, 0.34, 0.12), Vector3(door + corner * 0.42, 1.42, front - side * 0.24))
	a.box("zinc", Vector3(bay + 0.74, 0.24, 1.07), Vector3(shutter, 3.36, front - side * 0.29), true)
	a.box("warm", Vector3(bay - 1.0, 0.042, 0.073), Vector3(shutter, 3.218, front - side * 0.66))
	for dx: float in [-0.43, 0.43]:
		a.line("edge", Vector3(shutter + bay * dx, 3.39, front - side * 0.73), Vector3(shutter + bay * dx, 4.28, face), 0.085)
	a.light(Vector3(door, 3.45, front - side * 0.94), Color("ffcf9c"), 1.82, 11.5)


static func _offices(a: Set, x: float, face: float, side: float, width: float, podium: float, corner: float) -> void:
	var front := face - side * 0.25
	var portal := x + corner * width * 0.19
	a.box("steel", Vector3(width - 1.2, 3.8, 0.27), Vector3(x, 2.27, front), true)
	for i in 6:
		var px := x + (i - 2.5) * (width - 2.0) / 6.0
		a.box("glass" if i % 4 == 0 else "office_cool", Vector3((width - 2.0) / 6.0 - 0.17, 2.60, 0.048), Vector3(px, 2.62, front - side * 0.16))
		a.box("alloy", Vector3(0.095, 3.49, 0.26), Vector3(px - (width - 2.0) / 12.0, 2.32, front - side * 0.14))
	a.box("graphite", Vector3(3.02, 3.72, 0.34), Vector3(portal, 1.86, front - side * 0.32), true)
	a.box("glass", Vector3(2.45, 2.57, 0.045), Vector3(portal, 1.60, front - side * 0.50))
	a.box("edge", Vector3(0.15, 2.75, 0.16), Vector3(portal, 1.63, front - side * 0.535))
	a.box("alloy", Vector3(6.4, 0.30, 2.12), Vector3(portal, 4.05, front - side * 0.69), true)
	a.box("cool", Vector3(5.86, 0.046, 0.09), Vector3(portal, 3.88, front - side * 1.60))
	a.box("graphite", Vector3(width - 0.7, 0.83, 0.20), Vector3(x, podium - 0.76, front - side * 0.03))
	a.light(Vector3(portal, 3.72, front - side * 1.32), Color("afdbfa"), 1.65, 13.5)


static func _utilities(a: Set, x: float, face: float, side: float, width: float, podium: float, corner: float) -> void:
	var front := face - side * 0.26
	for i in 3:
		var bay := (width - 1.5) / 3.0
		var px := x + (i - 1.0) * bay
		a.box("steel", Vector3(bay - 0.2, podium - 1.56, 0.35), Vector3(px, (podium - 1.18) * 0.5, front), true)
		a.box("graphite", Vector3(bay - 0.55, 2.08, 0.09), Vector3(px, 3.03, front - side * 0.21))
		for v in 8:
			a.box("edge", Vector3(bay - 0.67, 0.097, 0.17), Vector3(px, 2.23 + v * 0.212, front - side * 0.32))
		a.box("warning", Vector3(0.22, 0.067, 0.10), Vector3(px + bay * 0.36, 1.69, front - side * 0.27))
	for i in 3:
		var px := x + corner * (width * 0.40 - i * 0.47)
		var pipe := front - side * 0.67
		a.line("zinc", Vector3(px, 1.17, pipe), Vector3(px, 6.46 + i * 0.33, pipe), 0.16)
		a.line("zinc", Vector3(px, 6.46 + i * 0.33, pipe), Vector3(px, 6.46 + i * 0.33, face + side * 1.55), 0.16)
		for y: float in [1.30, 3.52, 5.42]:
			a.box("steel", Vector3(0.31, 0.16, 0.67), Vector3(px, y, front - side * 0.45))
	var lamp_x := x - corner * width * 0.23
	a.box("alloy", Vector3(0.74, 0.25, 0.75), Vector3(lamp_x, 4.82, front - side * 0.30))
	a.box("warm", Vector3(0.57, 0.047, 0.52), Vector3(lamp_x, 4.67, front - side * 0.33))
	a.light(Vector3(lamp_x, 4.57, front - side * 0.82), Color("eccc9f"), 1.65, 12.4)
