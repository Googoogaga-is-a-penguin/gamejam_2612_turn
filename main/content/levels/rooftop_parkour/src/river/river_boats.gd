extends RefCounted
## Procedural river craft. Each boat is a Node3D with merged uber-surface geometry
## plus a transparent wake. Local -Z is forward, origin is at the waterline, so
## river.gd only has to set position + yaw.

const U := 1.0 / 0.547
const MB := preload("res://rooftop_parkour/src/river/river_mesh.gd")

static func build(spec: Dictionary, surface_mat: Material, glow_mat: Material,
		wake_mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = String(spec.get("name", "Boat"))
	var bob := Node3D.new()
	bob.name = "Bob"
	root.add_child(bob)

	var mb = MB.new()
	var kind := String(spec.get("kind", "skiff"))
	var L: float = spec.get("length", 9.0)
	var B: float = spec.get("beam", 3.0)
	var draft: float = spec.get("draft", 0.9)
	var free: float = spec.get("freeboard", 1.0)
	var tint: Color = spec.get("color", Color(0.3, 0.35, 0.4))
	var accent: Color = spec.get("accent", Color(0.2, 0.9, 1.0))
	var seedv: float = spec.get("seed", 0.5)
	var hover: bool = spec.get("hover", false)

	mb.reset_xf()
	_hull(mb, L, B, draft, free, tint, accent, seedv, hover, kind)
	_deck(mb, L, B, free, tint, seedv)
	_superstructure(mb, kind, L, B, free, tint, accent, seedv, hover)
	_details(mb, kind, L, B, free, tint, accent, seedv)
	var mesh := mb.commit(surface_mat, false)
	mesh.name = "Hull"
	mesh.layers = 1
	bob.add_child(mesh)

	# wake (transparent, animated by shader)
	var wake = MB.new()
	wake.reset_xf()
	wake.tint = Color(1, 1, 1, 1)
	wake.setm(MB.MAT_RUBBER, Color(1, 1, 1), 0.5)
	_wake(wake, L, B, free)
	var wake_mi: MeshInstance3D = wake.commit(wake_mat, false)
	wake_mi.name = "Wake"
	wake_mi.visible = not bool(spec.get("static", false))
	wake_mi.layers = 1 << 1
	wake_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bob.add_child(wake_mi)

	# billboard halos for the strongest lamps
	for hl in spec.get("halos", []):
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(hl[1], hl[1])
		q.mesh = qm
		q.material_override = glow_mat
		q.layers = 1
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position = Vector3(hl[0], hl[2], hl[3])
		q.set_instance_shader_parameter("glow_color", hl[4])
		q.set_instance_shader_parameter("glow_energy", 0.8)
		bob.add_child(q)

	# moored craft get a soft waterline foam ring so they sit in the water
	if bool(spec.get("static", false)):
		var ring = MB.new()
		ring.reset_xf()
		ring.tint = Color(1, 1, 1, 0.13)
		ring.setm(MB.MAT_RUBBER, Color(1, 1, 1), 0.5)
		ring.disc_y(Vector3(0, 0.03, 0), L * 0.525, 28, L * 0.49)
		var ring_mi: MeshInstance3D = ring.commit(wake_mat, false)
		ring_mi.name = "ContactFoam"
		ring_mi.layers = 1 << 1
		ring_mi.scale = Vector3(B / L * 1.25, 1.0, 0.92)
		ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bob.add_child(ring_mi)

	root.set_meta("length", L)
	root.set_meta("beam", B)
	return root


static func _hull(mb, L: float, B: float, draft: float, free: float, tint: Color,
		accent: Color, seedv: float, hover: bool, kind: String) -> void:
	var hb := B * 0.5
	var stations: Array = []
	var n := 9
	var bow_z := -L * 0.5
	var stern_z := L * 0.5
	for i in n + 1:
		var t := float(i) / float(n)
		var z := lerpf(bow_z, stern_z, t)
		var b := hb * sin(pow(t, 0.72) * PI * 0.5)
		b = maxf(b, 0.22)
		var bow_lift := (1.0 - smoothstep(0.0, 0.22, t)) * 0.55
		var stern_lift := smoothstep(0.78, 1.0, t) * 0.18
		var k := -draft * (0.45 + 0.55 * sin(pow(t, 0.6) * PI * 0.55)) - bow_lift * 0.4
		var d := free * (0.78 + 0.32 * sin(t * PI * 0.9)) + bow_lift + stern_lift
		if hover:
			k = -draft * 0.28
			d = free * 0.9
		var c := 0.52 - 0.16 * smoothstep(0.55, 0.95, t)
		stations.append({"z": z, "b": b, "k": k, "d": d, "c": c})
	mb.setm(MB.MAT_PAINT, tint, seedv, 0.0, 0.12)
	mb.loft(stations)
	# transom
	var s: Dictionary = stations[stations.size() - 1]
	var zz: float = s["z"]
	var bb: float = s["b"]
	mb.setm(MB.MAT_PAINT, tint * 0.86, seedv)
	mb.quad(Vector3(-bb, s["k"], zz), Vector3(bb, s["k"], zz), Vector3(bb, s["d"], zz), Vector3(-bb, s["d"], zz))
	# rub rail + waterline stripe
	mb.setm(MB.MAT_STEEL, Color(0.18, 0.19, 0.2), 0.4)
	for side in [-1.0, 1.0]:
		var pts: Array = []
		for i in stations.size():
			var st: Dictionary = stations[i]
			pts.append(Vector3(side * (st["b"] + 0.04), st["d"] - 0.18, st["z"]))
		for i in pts.size() - 1:
			mb.cyl(pts[i], pts[i + 1], 0.055, 5, false)
	mb.setm(MB.MAT_NEON, accent, seedv, 0.42)
	for side in [-1.0, 1.0]:
		var pts2: Array = []
		for i in stations.size():
			var st: Dictionary = stations[i]
			pts2.append(Vector3(side * (st["b"] + 0.06), st["k"] * 0.55 + 0.1, st["z"]))
		for i in pts2.size() - 1:
			mb.cyl(pts2[i], pts2[i + 1], 0.035, 4, false)
	# keel strake
	mb.setm(MB.MAT_STEEL, Color(0.14, 0.15, 0.16), 0.5)
	for i in stations.size() - 1:
		var a: Dictionary = stations[i]
		var b2: Dictionary = stations[i + 1]
		mb.beam(Vector3(0, a["k"] + 0.02, a["z"]), Vector3(0, b2["k"] + 0.02, b2["z"]), 0.16, 0.10)


static func _deck(mb, L: float, B: float, free: float, tint: Color, seedv: float) -> void:
	mb.setm(MB.MAT_WOOD, Color(0.33, 0.25, 0.17), seedv)
	var w := B * 0.62
	var z0 := -L * 0.42
	var z1 := L * 0.46
	mb.quad(Vector3(-w, free + 0.01, z0), Vector3(w, free + 0.01, z0),
		Vector3(w, free + 0.01, z1), Vector3(-w, free + 0.01, z1))
	# gunwale cap
	mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), seedv)
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * (B * 0.47), free + 0.05, 0.0), Vector3(0.12, 0.1, L * 0.82))


static func _superstructure(mb, kind: String, L: float, B: float, free: float,
		tint: Color, accent: Color, seedv: float, hover: bool) -> void:
	var cabin_z := L * 0.14
	var cw := B * 0.62
	var ch := 1.9
	var cl := L * 0.30
	if kind == "barge":
		cabin_z = L * 0.36
		cw = B * 0.55
		ch = 2.4
		cl = L * 0.16
	elif kind == "sampan":
		cabin_z = 0.0
		cw = B * 0.55
		ch = 1.2
		cl = L * 0.45
	elif kind == "junk":
		ch = 2.1
		cl = L * 0.34
	elif kind == "speedboat":
		ch = 0.75
		cl = L * 0.26
		cabin_z = L * 0.08
	elif kind == "tug":
		cabin_z = L * 0.2
		ch = 2.7
		cl = L * 0.26

	# hull house
	mb.setm(MB.MAT_PAINT, tint * 0.82, seedv, 0.0, 0.2)
	mb.box(Vector3(0, free + ch * 0.5, cabin_z), Vector3(cw, ch, cl))
	# window band (river-facing sides + front)
	mb.setm(MB.MAT_GLASS, Color(0.2, 0.3, 0.32), seedv + 0.3, 0.55)
	var wy := free + ch * 0.62
	for side in [-1.0, 1.0]:
		mb.quad(Vector3(side * (cw * 0.5 + 0.015), wy - 0.35, cabin_z - cl * 0.44),
			Vector3(side * (cw * 0.5 + 0.015), wy - 0.35, cabin_z + cl * 0.44),
			Vector3(side * (cw * 0.5 + 0.015), wy + 0.35, cabin_z + cl * 0.44),
			Vector3(side * (cw * 0.5 + 0.015), wy + 0.35, cabin_z - cl * 0.44))
	mb.quad(Vector3(-cw * 0.34, wy - 0.32, cabin_z - cl * 0.5 - 0.015),
		Vector3(cw * 0.34, wy - 0.32, cabin_z - cl * 0.5 - 0.015),
		Vector3(cw * 0.34, wy + 0.32, cabin_z - cl * 0.5 - 0.015),
		Vector3(-cw * 0.34, wy + 0.32, cabin_z - cl * 0.5 - 0.015))
	# warm cabin light: emissive panels just inside the glass band
	mb.setm(MB.MAT_NEON, Color(1.0, 0.68, 0.36), seedv, 0.30)
	for side in [-1.0, 1.0]:
		mb.quad(Vector3(side * (cw * 0.5 + 0.03), wy - 0.28, cabin_z - cl * 0.40),
			Vector3(side * (cw * 0.5 + 0.03), wy - 0.28, cabin_z + cl * 0.34),
			Vector3(side * (cw * 0.5 + 0.03), wy + 0.28, cabin_z + cl * 0.34),
			Vector3(side * (cw * 0.5 + 0.03), wy + 0.28, cabin_z - cl * 0.40))
	# window mullions
	mb.setm(MB.MAT_STEEL, Color(0.14, 0.15, 0.16), seedv)
	for side in [-1.0, 1.0]:
		for i in 3:
			var wz := cabin_z - cl * 0.36 + i * cl * 0.24
			mb.box(Vector3(side * (cw * 0.5 + 0.05), wy, wz), Vector3(0.05, 0.72, 0.07))
	# roof + lip
	mb.setm(MB.MAT_PAINT, tint * 0.7, seedv)
	mb.box(Vector3(0, free + ch + 0.06, cabin_z), Vector3(cw + 0.24, 0.12, cl + 0.24))
	mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), seedv)
	mb.box(Vector3(0, free + ch + 0.24, cabin_z), Vector3(cw * 0.5, 0.06, 0.06))
	# roof rail
	for side in [-1.0, 1.0]:
		mb.cyl(Vector3(side * cw * 0.42, free + ch + 0.5, cabin_z - cl * 0.42),
			Vector3(side * cw * 0.42, free + ch + 0.5, cabin_z + cl * 0.42), 0.03, 4, false)
	# mast + antenna
	mb.setm(MB.MAT_STEEL, Color(0.22, 0.23, 0.24), seedv)
	var mast_h := 4.2 if kind != "sampan" else 2.2
	mb.cyl(Vector3(0, free + ch + 0.1, cabin_z + cl * 0.3),
		Vector3(0, free + ch + mast_h, cabin_z + cl * 0.3), 0.06, 5, false)
	mb.cyl(Vector3(-0.5, free + ch + 0.1, cabin_z + cl * 0.22),
		Vector3(-0.5, free + ch + 2.0, cabin_z + cl * 0.5), 0.03, 4, false)
	# lit cabin interior + deck strip (visible from across the river)
	mb.setm(MB.MAT_NEON, Color(1.0, 0.72, 0.42), seedv, 0.35)
	mb.box(Vector3(0, free + ch - 0.08, cabin_z + cl * 0.5 + 0.02), Vector3(cw * 0.7, 0.07, 0.08))
	mb.setm(MB.MAT_NEON, accent, seedv, 0.55)
	mb.box(Vector3(0, free + 0.24, cabin_z - cl * 0.5 - 0.05), Vector3(cw * 0.95, 0.07, 0.09))
	# masthead white light
	mb.setm(MB.MAT_NEON, Color(0.95, 0.97, 1.0), seedv, 0.45)
	mb.sphere(Vector3(0, free + ch + mast_h + 0.12, cabin_z + cl * 0.3), 0.09, 6, 4)
	# navigation lights: port red / starboard green
	mb.setm(MB.MAT_NEON, Color(1.0, 0.12, 0.08), seedv, 0.5)
	mb.sphere(Vector3(-B * 0.44, free + 1.15, -L * 0.28), 0.10, 6, 4)
	mb.setm(MB.MAT_NEON, Color(0.1, 1.0, 0.35), seedv, 0.5)
	mb.sphere(Vector3(B * 0.44, free + 1.15, -L * 0.28), 0.10, 6, 4)
	if kind == "speedboat" or kind == "patrol":
		mb.setm(MB.MAT_NEON, Color(0.1, 0.5, 1.0) if kind == "patrol" else Color(1.0, 0.15, 0.5), seedv, 0.85)
		mb.box(Vector3(0, free + 0.55, cabin_z - cl * 0.5 - 0.05), Vector3(cw * 0.9, 0.08, 0.12))


static func _details(mb, kind: String, L: float, B: float, free: float,
		tint: Color, accent: Color, seedv: float) -> void:
	# cleats + fenders
	mb.setm(MB.MAT_STEEL, Color(0.22, 0.23, 0.24), seedv)
	for zz in [-L * 0.32, L * 0.36]:
		for side in [-1.0, 1.0]:
			mb.box(Vector3(side * B * 0.44, free + 0.12, zz), Vector3(0.16, 0.12, 0.4))
	# rubber fenders along the hull
	mb.setm(MB.MAT_RUBBER, Color(0.09, 0.1, 0.11), seedv)
	for i in 4:
		var zz := lerpf(-L * 0.25, L * 0.4, float(i) / 3.0)
		for side in [-1.0, 1.0]:
			mb.cyl(Vector3(side * B * 0.48, free * 0.35, zz),
				Vector3(side * B * 0.52, free * 0.35, zz), 0.22, 6, true)
	# deck cargo
	if kind == "barge" or kind == "hoverferry":
		for i in 3:
			var c: Color = [Color(0.36, 0.12, 0.09), Color(0.1, 0.22, 0.3), Color(0.2, 0.3, 0.18)][i % 3]
			mb.setm(MB.MAT_PAINT, c, seedv + i * 0.1, 0.0, 0.2)
			mb.box(Vector3(0, free + 1.35, -L * 0.24 + i * 3.0), Vector3(B * 0.66, 2.6, 2.7))
	elif kind == "junk":
		# lanterns
		for i in 3:
			mb.setm(MB.MAT_NEON, Color(1.0, 0.45, 0.18), seedv, 0.55)
			mb.sphere(Vector3(-B * 0.3 + i * B * 0.3, free + 2.5, -L * 0.28), 0.16, 6, 4)
			mb.setm(MB.MAT_STEEL, Color(0.2, 0.2, 0.2), seedv)
			mb.cyl(Vector3(-B * 0.3 + i * B * 0.3, free + 2.6, -L * 0.28),
				Vector3(-B * 0.3 + i * B * 0.3, free + 2.85, -L * 0.28), 0.02, 3, false)
		# sign board
		mb.setm(MB.MAT_SCREEN, accent, seedv, 0.8)
		mb.quad(Vector3(-B * 0.3, free + 3.1, -L * 0.25), Vector3(B * 0.3, free + 3.1, -L * 0.25),
			Vector3(B * 0.3, free + 4.2, -L * 0.25), Vector3(-B * 0.3, free + 4.2, -L * 0.25))
	# hover thruster pods
	if kind == "hoverferry" or kind == "hover":
		mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), seedv)
		for i in 2:
			for side in [-1.0, 1.0]:
				var px: float = float(side) * B * 0.36
				var pz: float = -L * 0.22 + float(i) * L * 0.44
				mb.cyl(Vector3(px, -0.2, pz), Vector3(px, -0.2, pz + 0.0), 0.001, 3, false)
				mb.cyl(Vector3(px, -1.0, pz), Vector3(px, -0.45, pz), 0.45, 10, true)
				mb.setm(MB.MAT_NEON, accent, seedv, 1.0)
				mb.disc_y(Vector3(px, -1.02, pz), 0.38, 12)
				mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), seedv)
	# speedboat exhausts
	if kind == "speedboat":
		for side in [-1.0, 1.0]:
			mb.setm(MB.MAT_RUST, Color(0.35, 0.25, 0.18), seedv)
			mb.cyl(Vector3(side * B * 0.22, free * 0.4, L * 0.44),
				Vector3(side * B * 0.22, free * 0.4, L * 0.56), 0.2, 8, true)
			mb.setm(MB.MAT_NEON, Color(1.0, 0.25, 0.8), seedv, 0.9)
			mb.disc_y(Vector3(side * B * 0.22, free * 0.4, L * 0.57), 0.16, 8)
	# cargo winch / crane for barge and tug
	if kind == "barge" or kind == "tug":
		mb.setm(MB.MAT_PAINT, Color(0.55, 0.36, 0.12), seedv)
		mb.cyl(Vector3(0, free + 0.1, L * 0.3), Vector3(0, free + 2.6, L * 0.3), 0.12, 6, false)
		mb.beam(Vector3(0, free + 2.5, L * 0.3), Vector3(0, free + 3.6, L * 0.1), 0.14)
	# railings on barge
	if kind == "barge":
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.2, 0.21), seedv)
		for side in [-1.0, 1.0]:
			for i in 5:
				var zz := lerpf(-L * 0.4, L * 0.4, float(i) / 4.0)
				mb.cyl(Vector3(side * B * 0.46, free, zz), Vector3(side * B * 0.46, free + 0.9, zz), 0.035, 4, false)


static func _wake(mb, L: float, B: float, free: float) -> void:
	# two spreading foam arms + a churned centre strip, alpha fades aft
	var n := 9
	for i in n:
		var t0 := float(i) / float(n)
		var t1 := float(i + 1) / float(n)
		var z0 := L * 0.4 + t0 * L * 1.4
		var z1 := L * 0.4 + t1 * L * 1.4
		var w0 := B * 0.45 + t0 * L * 0.34
		var w1 := B * 0.45 + t1 * L * 0.34
		var a0 := (1.0 - t0) * 0.20
		var a1 := (1.0 - t1) * 0.20
		mb.tint = Color(1, 1, 1, a0)
		mb.quad(Vector3(-w0, 0.02, z0), Vector3(-w0 * 0.45, 0.02, z0),
			Vector3(-w1 * 0.45, 0.02, z1), Vector3(-w1, 0.02, z1))
		mb.tint = Color(1, 1, 1, a1)
		mb.quad(Vector3(w0 * 0.45, 0.02, z0), Vector3(w0, 0.02, z0),
			Vector3(w1, 0.02, z1), Vector3(w1 * 0.45, 0.02, z1))
		mb.tint = Color(1, 1, 1, a0 * 0.9)
		mb.quad(Vector3(-w0 * 0.42, 0.021, z0), Vector3(w0 * 0.42, 0.021, z0),
			Vector3(w1 * 0.42, 0.021, z1), Vector3(-w1 * 0.42, 0.021, z1))
	# propeller churn right behind the transom
	mb.tint = Color(1, 1, 1, 0.45)
	mb.quad(Vector3(-B * 0.34, 0.03, L * 0.46), Vector3(B * 0.34, 0.03, L * 0.46),
		Vector3(B * 0.22, 0.03, L * 0.72), Vector3(-B * 0.22, 0.03, L * 0.72))
