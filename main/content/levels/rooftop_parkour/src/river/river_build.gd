extends RefCounted
## River waterfront geometry: quays, riverwalk props, docks, far-bank piers and
## cranes, the peninsula, the west bridge and the waterfront light wall.
##
## All coordinates in METRES. Everything is merged into one uber-surface mesh
## (one draw per bank half) so 4 km of shoreline stays cheap.

const U := 1.0 / 0.547
const MB := preload("res://rooftop_parkour/src/river/river_mesh.gd")

const WATER_Y := -8.0
const QUAY_BOTTOM := -9.5
const NEAR_TOP := 0.35
const FAR_TOP := 0.8

# ---------------------------------------------------------------- shoreline

static func near_z(x: float) -> float:
	var z := 2000.0
	# west headland pushes 250 m into the river so the west view is closed
	z += 255.0 * _ramp(-1000.0, -1880.0, x)
	# small scallops keep the quay line from reading as a ruler
	z += 7.0 * sin(x * 0.011) + 3.0 * sin(x * 0.037 + 1.7)
	# shallow dock basin in front of C (never reaches C's footprint)
	z += 9.0 * _bump(-160.0, 140.0, x)
	return z


static func far_z(x: float) -> float:
	var z := 3000.0
	# east headland: far bank juts 330 m toward the camera, closing the east view
	z -= 330.0 * _ramp(1050.0, 1880.0, x)
	# west far bank also bulges slightly, narrowing the river at the bridge
	z -= 165.0 * _ramp(-1050.0, -1820.0, x)
	# a shallow bay left of centre: the far shoreline visibly curves in the
	# forward view instead of reading as a ruler line
	z -= 105.0 * _bump(-520.0, 420.0, x)
	z += 6.0 * sin(x * 0.009 + 0.8) + 2.5 * sin(x * 0.029)
	return z


static func _ramp(a: float, b: float, x: float) -> float:
	return smoothstep(0.0, 1.0, clampf((x - a) / (b - a), 0.0, 1.0))


static func _bump(cx: float, half: float, x: float) -> float:
	var t := clampf(absf(x - cx) / half, 0.0, 1.0)
	return cos(t * PI * 0.5)


static func peninsula_poly() -> PackedVector2Array:
	# a broad headland attached to the far bank: it closes the right-hand view
	# along the river and makes the water bend visibly from the C roof.
	return PackedVector2Array([
		Vector2(150.0, 3022.0), Vector2(150.0, 2912.0), Vector2(196.0, 2848.0),
		Vector2(286.0, 2778.0), Vector2(402.0, 2728.0), Vector2(520.0, 2704.0),
		Vector2(636.0, 2718.0), Vector2(736.0, 2774.0), Vector2(810.0, 2850.0),
		Vector2(852.0, 2918.0), Vector2(852.0, 3022.0),
	])


## Segment list used for the shore distance field and the foam ribbon.
static func shore_segments() -> Array:
	var segs: Array = []
	var prev_n := Vector2(-2000.0, near_z(-2000.0))
	var prev_f := Vector2(-2000.0, far_z(-2000.0))
	for i in range(1, 161):
		var x := -2000.0 + 4000.0 * float(i) / 160.0
		var pn := Vector2(x, near_z(x))
		var pf := Vector2(x, far_z(x))
		segs.append([prev_n, pn])
		segs.append([prev_f, pf])
		prev_n = pn
		prev_f = pf
	var poly := peninsula_poly()
	for i in poly.size():
		segs.append([poly[i], poly[(i + 1) % poly.size()]])
	return segs


# ---------------------------------------------------------------- helpers

static func _glow(parent: Node3D, mat: Material, pos_m: Vector3, color: Color,
		size_m: float, energy := 1.0, fade_m := 900.0) -> void:
	if parent != null and parent.has_meta(&"glow_batch"):
		var batch: Array = parent.get_meta(&"glow_batch")
		batch.append([pos_m, color, size_m, energy, fade_m])
		return
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(size_m, size_m) * U
	q.mesh = qm
	q.material_override = mat
	q.layers = 1
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.position = pos_m * U
	q.set_instance_shader_parameter("glow_color", color)
	q.set_instance_shader_parameter("glow_energy", energy)
	q.visibility_range_end = fade_m * U
	q.visibility_range_end_margin = 60.0 * U
	parent.add_child(q)


static func commit_glow_batch(parent: Node3D, batch_mat: Material) -> int:
	if parent == null or not parent.has_meta(&"glow_batch"):
		return 0
	var batch: Array = parent.get_meta(&"glow_batch")
	parent.remove_meta(&"glow_batch")
	var count := batch.size()
	if count == 0:
		return 0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	mm.mesh = qm
	mm.instance_count = count
	for i in count:
		var item: Array = batch[i]
		var pos_m: Vector3 = item[0]
		var col: Color = item[1]
		var size_u := float(item[2]) * U
		var energy := float(item[3])
		var fade_u := float(item[4]) * U
		var xf := Transform3D(Basis.from_scale(Vector3(size_u, size_u, size_u)), pos_m * U)
		mm.set_instance_transform(i, xf)
		var lin := col.srgb_to_linear()
		mm.set_instance_color(i, Color(lin.r, lin.g, lin.b, energy))
		mm.set_instance_custom_data(i, Color(fade_u, 60.0 * U, 0.0, 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "StaticGlowBatch"
	mmi.multimesh = mm
	mmi.material_override = batch_mat
	mmi.layers = 1
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(mmi)
	return count


static func _omni(parent: Node3D, pos_m: Vector3, color: Color, energy: float,
		range_m: float, fade_begin_m := 300.0) -> void:
	var l := OmniLight3D.new()
	l.position = pos_m * U
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m * U
	l.omni_attenuation = 1.15
	l.shadow_enabled = false
	l.light_specular = 0.4
	l.distance_fade_enabled = true
	l.distance_fade_begin = fade_begin_m * U
	l.distance_fade_length = 120.0 * U
	l.distance_fade_shadow = 60.0 * U
	parent.add_child(l)


# ================================================================== near bank

static func build_near(mb, glow_parent: Node3D, lights_parent: Node3D, glow_mat: Material) -> void:
	var detail_x0 := -460.0
	var detail_x1 := 460.0

	# ---- quay wall + coping + promenade, whole 4 km
	var x := -2000.0
	while x < 2000.0 - 0.01:
		var step := 8.0 if (x >= detail_x0 - 8.0 and x < detail_x1) else 40.0
		var x1 := minf(x + step, 2000.0)
		var z0 := near_z(x)
		var z1 := near_z(x1)
		mb.setm(MB.MAT_CONCRETE, Color(0.32, 0.33, 0.33), 0.21 + fmod(absf(x) * 0.013, 0.6))
		# vertical quay face
		mb.quad(Vector3(x, QUAY_BOTTOM, z0), Vector3(x, NEAR_TOP, z0),
			Vector3(x1, NEAR_TOP, z1), Vector3(x1, QUAY_BOTTOM, z1))
		# coping band (slightly proud)
		mb.setm(MB.MAT_CONCRETE, Color(0.42, 0.42, 0.40), 0.5)
		mb.quad(Vector3(x, NEAR_TOP, z0), Vector3(x1, NEAR_TOP, z1),
			Vector3(x1, NEAR_TOP - 0.02, z1 - 0.9), Vector3(x, NEAR_TOP - 0.02, z0 - 0.9))
		# riverwalk paving 8 m
		mb.setm(MB.MAT_CONCRETE, Color(0.30, 0.31, 0.31), 0.37)
		var pz0 := z0 - 9.0
		var pz1 := z1 - 9.0
		mb.quad(Vector3(x, NEAR_TOP, z0 - 0.9), Vector3(x1, NEAR_TOP, z1 - 0.9),
			Vector3(x1, NEAR_TOP, pz1), Vector3(x, NEAR_TOP, pz0))
		# curb + land behind at y=0
		mb.setm(MB.MAT_CONCRETE, Color(0.26, 0.26, 0.25), 0.62)
		mb.quad(Vector3(x, NEAR_TOP, pz0), Vector3(x1, NEAR_TOP, pz1),
			Vector3(x1, 0.0, pz1 - 1.0), Vector3(x, 0.0, pz0 - 1.0))
		mb.setm(MB.MAT_ASPHALT, Color(0.16, 0.17, 0.18), 0.44)
		mb.quad(Vector3(x, 0.01, pz0 - 1.0), Vector3(x1, 0.01, pz1 - 1.0),
			Vector3(x1, 0.0, z1 - 62.0), Vector3(x, 0.0, z0 - 62.0))
		x = x1

	# ---- long service pipes on the wall face (whole length)
	mb.setm(MB.MAT_RUST, Color(0.55, 0.36, 0.24), 0.7)
	var px := -1980.0
	while px < 1980.0:
		var a := Vector3(px, -1.7, near_z(px) + 0.45)
		var b := Vector3(px + 40.0, -1.7, near_z(px + 40.0) + 0.45)
		mb.cyl(a, b, 0.34, 8, false)
		var a2 := Vector3(px, -2.9, near_z(px) + 0.35)
		var b2 := Vector3(px + 40.0, -2.9, near_z(px + 40.0) + 0.35)
		mb.cyl(a2, b2, 0.19, 7, false)
		# brackets
		var bx := px
		while bx < px + 40.0:
			var bz := near_z(bx) + 0.18
			mb.setm(MB.MAT_STEEL, Color(0.20, 0.20, 0.21), 0.5)
			mb.box(Vector3(bx, -1.7, bz), Vector3(0.16, 0.75, 0.6))
			mb.box(Vector3(bx, -2.9, bz + 0.05), Vector3(0.14, 0.6, 0.5))
			bx += 11.0
		mb.setm(MB.MAT_RUST, Color(0.55, 0.36, 0.24), 0.7)
		px += 40.0

	# ---- waterline neon strip: the long reflected line
	mb.setm(MB.MAT_NEON, Color(0.16, 0.85, 0.95), 0.4, 0.8)
	px = -1990.0
	while px < 1990.0:
		var z0 := near_z(px) + 0.03
		var z1 := near_z(px + 20.0) + 0.03
		mb.quad(Vector3(px, -6.35, z0), Vector3(px, -6.13, z0),
			Vector3(px + 20.0, -6.13, z1), Vector3(px + 20.0, -6.35, z1))
		px += 20.0

	# ---- fenders
	px = -1980.0
	while px < 1980.0:
		var z := near_z(px) + 0.2
		mb.setm(MB.MAT_RUBBER, Color(0.10, 0.10, 0.11), 0.35 + h11(px))
		mb.cyl(Vector3(px, -4.6, z), Vector3(px, -4.6, z + 0.45), 0.62, 8, true)
		mb.setm(MB.MAT_STEEL, Color(0.18, 0.18, 0.19), 0.3)
		mb.cyl(Vector3(px, -4.6, z + 0.44), Vector3(px, -4.6, z + 0.52), 0.16, 6, false)
		px += 14.0

	# ---- drainage outlets + stains + ladders (detail section)
	px = detail_x0 + 30.0
	while px < detail_x1:
		var z := near_z(px)
		mb.setm(MB.MAT_RUST, Color(0.48, 0.31, 0.2), 0.8)
		var p0 := Vector3(px, -3.4, z + 0.1)
		var p1 := Vector3(px, -3.4, z + 0.9)
		var p2 := Vector3(px, -4.6, z + 0.9)
		mb.cyl(p0, p1, 0.30, 8, false)
		mb.cyl(p1, p2, 0.30, 8, false)
		mb.setm(MB.MAT_NEON, Color(0.25, 0.78, 0.42), 0.9, 0.25)
		mb.quad(Vector3(px - 0.22, -4.65, z + 0.92), Vector3(px + 0.22, -4.65, z + 0.92),
			Vector3(px + 0.22, -7.9, z + 0.92), Vector3(px - 0.22, -7.9, z + 0.92))
		mb.setm(MB.MAT_CONCRETE, Color(0.18, 0.22, 0.16), 0.66)
		mb.quad(Vector3(px - 0.5, -2.0, z + 0.02), Vector3(px + 0.5, -2.0, z + 0.02),
			Vector3(px + 0.5, -7.9, z + 0.02), Vector3(px - 0.5, -7.9, z + 0.02))
		# ladder
		mb.setm(MB.MAT_STEEL, Color(0.24, 0.25, 0.26), 0.4)
		var lx := px + 22.0
		var lz := near_z(lx) + 0.16
		mb.beam(Vector3(lx - 0.35, -6.2, lz), Vector3(lx - 0.35, 0.1, lz), 0.07)
		mb.beam(Vector3(lx + 0.35, -6.2, lz), Vector3(lx + 0.35, 0.1, lz), 0.07)
		for r in 11:
			mb.beam(Vector3(lx - 0.35, -5.9 + r * 0.55, lz), Vector3(lx + 0.35, -5.9 + r * 0.55, lz), 0.05)
		px += 90.0

	# ---- railing along detail section + simplified posts elsewhere
	_build_railing(mb, detail_x0, detail_x1, 4.0, true)
	_build_railing(mb, -2000.0, detail_x0, 14.0, false)
	_build_railing(mb, detail_x1, 2000.0, 14.0, false)

	# ---- bollards / benches / bins / planters (detail)
	px = detail_x0 + 8.0
	while px < detail_x1:
		var z := near_z(px) - 1.5
		mb.setm(MB.MAT_RUST, Color(0.32, 0.30, 0.28), 0.55)
		mb.cyl(Vector3(px, NEAR_TOP, z), Vector3(px, NEAR_TOP + 0.72, z), 0.22, 8, true)
		mb.setm(MB.MAT_NEON, Color(1.0, 0.62, 0.25), 0.2, 0.25)
		mb.cyl(Vector3(px, NEAR_TOP + 0.55, z), Vector3(px, NEAR_TOP + 0.62, z), 0.225, 8, false)
		px += 19.0
	px = detail_x0 + 26.0
	while px < detail_x1:
		# bench
		var z := near_z(px) - 3.4
		mb.setm(MB.MAT_WOOD, Color(0.30, 0.21, 0.13), 0.4)
		mb.box(Vector3(px, NEAR_TOP + 0.45, z), Vector3(2.4, 0.09, 0.62))
		mb.box(Vector3(px, NEAR_TOP + 0.82, z - 0.34), Vector3(2.4, 0.5, 0.08))
		mb.setm(MB.MAT_STEEL, Color(0.18, 0.18, 0.19), 0.3)
		mb.box(Vector3(px - 0.95, NEAR_TOP + 0.22, z), Vector3(0.08, 0.44, 0.55))
		mb.box(Vector3(px + 0.95, NEAR_TOP + 0.22, z), Vector3(0.08, 0.44, 0.55))
		# planter
		var z2 := near_z(px + 12.0) - 3.0
		mb.setm(MB.MAT_CONCRETE, Color(0.28, 0.29, 0.27), 0.5)
		mb.box(Vector3(px + 12.0, NEAR_TOP + 0.35, z2), Vector3(2.2, 0.7, 1.1))
		mb.setm(MB.MAT_RUBBER, Color(0.06, 0.09, 0.05), 0.8)
		mb.sphere(Vector3(px + 11.6, NEAR_TOP + 1.2, z2), 0.7, 7, 4, 0.8)
		mb.sphere(Vector3(px + 12.5, NEAR_TOP + 1.05, z2 + 0.2), 0.5, 7, 4, 0.8)
		px += 48.0

	# ---- neon edge strip under the top rail
	mb.setm(MB.MAT_NEON, Color(0.9, 0.2, 0.55), 0.5, 0.55)
	px = detail_x0
	while px < detail_x1:
		var z0 := near_z(px) - 0.38
		var z1 := near_z(px + 12.0) - 0.38
		mb.quad(Vector3(px, 0.62, z0), Vector3(px, 0.70, z0),
			Vector3(px + 12.0, 0.70, z1), Vector3(px + 12.0, 0.62, z1))
		px += 12.0

	# ---- floating pontoons + gangways
	for dock_x in [-340.0, 205.0]:
		_build_pontoon(mb, dock_x, near_z(dock_x), glow_parent, glow_mat)

	# ---- riverside kiosks / utility boxes
	px = detail_x0 + 60.0
	while px < detail_x1:
		var z := near_z(px) - 7.0
		mb.setm(MB.MAT_PAINT, Color(0.07, 0.16, 0.14), 0.35)
		mb.box(Vector3(px, NEAR_TOP + 1.15, z), Vector3(3.6, 2.3, 2.2))
		mb.setm(MB.MAT_GLASS, Color(0.1, 0.2, 0.2), 0.5, 0.35)
		mb.quad(Vector3(px - 1.7, NEAR_TOP + 0.9, z + 1.11), Vector3(px + 1.7, NEAR_TOP + 0.9, z + 1.11),
			Vector3(px + 1.7, NEAR_TOP + 1.95, z + 1.11), Vector3(px - 1.7, NEAR_TOP + 1.95, z + 1.11))
		mb.setm(MB.MAT_NEON, Color(0.25, 0.95, 0.8), 0.2, 0.5)
		mb.box(Vector3(px, NEAR_TOP + 2.36, z + 1.1), Vector3(3.7, 0.14, 0.1))
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.2, 0.21), 0.4)
		mb.box(Vector3(px + 2.6, NEAR_TOP + 0.8, z - 0.2), Vector3(1.1, 1.6, 0.9))
		px += 82.0

	# ---- light posts along the riverwalk
	px = detail_x0 + 14.0
	while px < detail_x1:
		var z := near_z(px) - 1.1
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), 0.4)
		mb.cyl(Vector3(px, NEAR_TOP, z), Vector3(px, NEAR_TOP + 5.2, z), 0.09, 7, false)
		mb.beam(Vector3(px, NEAR_TOP + 5.2, z), Vector3(px, NEAR_TOP + 5.2, z + 1.4), 0.08)
		mb.setm(MB.MAT_NEON, Color(1.0, 0.78, 0.42), 0.3, 0.6)
		mb.box(Vector3(px, NEAR_TOP + 5.15, z + 1.75), Vector3(0.34, 0.1, 0.9))
		px += 27.0

	# ---- big vertical signs facing the river
	for sx in [-380.0, -230.0, 150.0, 320.0]:
		var sz := near_z(sx) - 5.0
		mb.setm(MB.MAT_STEEL, Color(0.14, 0.14, 0.16), 0.2)
		mb.box(Vector3(sx, NEAR_TOP + 3.0, sz), Vector3(0.5, 6.0, 0.5))
		mb.setm(MB.MAT_SCREEN, Color(0.9, 0.16, 0.4), 0.62, 0.7)
		mb.quad(Vector3(sx - 2.4, NEAR_TOP + 3.4, sz + 0.28), Vector3(sx + 2.4, NEAR_TOP + 3.4, sz + 0.28),
			Vector3(sx + 2.4, NEAR_TOP + 8.2, sz + 0.28), Vector3(sx - 2.4, NEAR_TOP + 8.2, sz + 0.28))
		mb.setm(MB.MAT_NEON, Color(0.95, 0.3, 0.6), 0.4, 0.6)
		mb.box(Vector3(sx, NEAR_TOP + 8.35, sz + 0.3), Vector3(5.0, 0.1, 0.12))
		_glow(glow_parent, glow_mat, Vector3(sx, NEAR_TOP + 5.8, sz + 1.2),
			Color(1.0, 0.25, 0.5), 13.0, 0.55, 750.0)

	# ---- power station on the west headland
	_build_power_station(mb, glow_parent, glow_mat, -1750.0)

	# ---- a few river lights
	for lp in [[-300.0, 0.42], [-60.0, 0.55], [120.0, 0.65], [300.0, 0.5]]:
		var lx: float = lp[0]
		_omni(lights_parent, Vector3(lx, 4.2, near_z(lx) - 2.0),
			Color(1.0, 0.62, 0.32), 1.6, 26.0, 500.0)
	_omni(lights_parent, Vector3(0, -2.0, 1994), Color(0.3, 0.75, 1.0), 1.2, 18.0, 300.0)


static func _build_railing(mb, x0: float, x1: float, spacing: float, detailed: bool) -> void:
	var x := x0
	while x < x1:
		var z := near_z(x) - 0.45
		mb.setm(MB.MAT_STEEL, Color(0.17, 0.18, 0.19), 0.3)
		mb.box(Vector3(x, NEAR_TOP + 0.55, z), Vector3(0.07, 1.1, 0.07))
		if detailed:
			mb.box(Vector3(x, NEAR_TOP + 0.28, z), Vector3(0.22, 0.03, 0.03))
		x += spacing
	# rails
	x = x0
	while x < x1:
		var x2 := minf(x + spacing, x1)
		var z := near_z(x) - 0.45
		var z2 := near_z(x2) - 0.45
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), 0.4)
		mb.cyl(Vector3(x, NEAR_TOP + 1.08, z), Vector3(x2, NEAR_TOP + 1.08, z2), 0.035, 6, false)
		mb.cyl(Vector3(x, NEAR_TOP + 0.62, z), Vector3(x2, NEAR_TOP + 0.62, z2), 0.025, 6, false)
		x = x2


static func _build_pontoon(mb, x: float, z: float, glow_parent: Node3D, glow_mat: Material) -> void:
	var z0 := z + 1.0
	var z1 := z + 21.0
	mb.setm(MB.MAT_WOOD, Color(0.30, 0.24, 0.17), 0.42)
	mb.quad(Vector3(x - 2.0, -6.15, z0), Vector3(x + 2.0, -6.15, z0),
		Vector3(x + 2.0, -6.15, z1), Vector3(x - 2.0, -6.15, z1))
	mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), 0.3)
	mb.box(Vector3(x, -6.4, z1), Vector3(4.2, 0.42, 0.3))
	mb.box(Vector3(x, -6.4, z0), Vector3(4.2, 0.42, 0.3))
	mb.box(Vector3(x - 2.05, -6.6, (z0 + z1) * 0.5), Vector3(0.14, 0.7, z1 - z0))
	mb.box(Vector3(x + 2.05, -6.6, (z0 + z1) * 0.5), Vector3(0.14, 0.7, z1 - z0))
	for fz in [z0 + 3.0, z0 + 10.0, z1 - 3.0]:
		for fx in [x - 1.5, x + 1.5]:
			mb.setm(MB.MAT_RUBBER, Color(0.16, 0.2, 0.22), 0.5)
			mb.cyl(Vector3(fx, -6.7, fz - 1.2), Vector3(fx, -6.7, fz + 1.2), 0.38, 10, true)
	# gangway down from the promenade
	var gy0 := NEAR_TOP
	var gz0 := z - 1.0
	var gy1 := -6.15
	var gz1 := z + 2.2
	var steps := 14
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := lerpf(gy0, gy1, t0)
		var y1 := lerpf(gy0, gy1, t1)
		var zz0 := lerpf(gz0, gz1, t0)
		var zz1 := lerpf(gz0, gz1, t1)
		mb.setm(MB.MAT_STEEL, Color(0.19, 0.2, 0.21), 0.35)
		mb.quad(Vector3(x - 0.9, y0, zz0), Vector3(x + 0.9, y0, zz0),
			Vector3(x + 0.9, y1, zz1), Vector3(x - 0.9, y1, zz1))
	mb.setm(MB.MAT_NEON, Color(0.9, 0.3, 0.15), 0.3, 0.45)
	mb.box(Vector3(x - 2.02, -6.0, (z0 + z1) * 0.5), Vector3(0.06, 0.08, z1 - z0 - 1.0))
	mb.box(Vector3(x + 2.02, -6.0, (z0 + z1) * 0.5), Vector3(0.06, 0.08, z1 - z0 - 1.0))
	_glow(glow_parent, glow_mat, Vector3(x, -5.6, z1 + 1.0), Color(1.0, 0.4, 0.18), 8.0, 0.5, 600.0)


static func _build_power_station(mb, glow_parent: Node3D, glow_mat: Material, x: float) -> void:
	var z := near_z(x) - 26.0
	mb.setm(MB.MAT_CONCRETE, Color(0.26, 0.27, 0.28), 0.72)
	mb.box(Vector3(x, 12.0, z), Vector3(74.0, 24.0, 42.0))
	# chimney stacks
	for dx in [-16.0, 10.0]:
		mb.setm(MB.MAT_CONCRETE, Color(0.30, 0.30, 0.29), 0.4)
		mb.cyl(Vector3(x + dx, 24.0, z - 6.0), Vector3(x + dx, 64.0, z - 6.0), 3.6, 12, false, 3.0)
		mb.setm(MB.MAT_NEON, Color(1.0, 0.18, 0.12), 0.6, 0.5)
		mb.cyl(Vector3(x + dx, 63.4, z - 6.0), Vector3(x + dx, 64.4, z - 6.0), 3.1, 12, false)
		_glow(glow_parent, glow_mat, Vector3(x + dx, 64.5, z - 6.0), Color(1.0, 0.2, 0.12), 9.0, 0.8, 1400.0)
	# lit window bands
	mb.setm(MB.MAT_GLASS, Color(0.2, 0.35, 0.4), 0.3, 0.5)
	for yy in [5.0, 9.5, 14.0, 18.5]:
		mb.quad(Vector3(x - 34.0, yy, z + 21.05), Vector3(x + 34.0, yy, z + 21.05),
			Vector3(x + 34.0, yy + 1.6, z + 21.05), Vector3(x - 34.0, yy + 1.6, z + 21.05))
	# cooling pipes running to the river
	mb.setm(MB.MAT_RUST, Color(0.5, 0.34, 0.24), 0.6)
	mb.cyl(Vector3(x - 24.0, 4.0, z + 21.0), Vector3(x - 24.0, -1.5, z + 52.0), 0.9, 10, false)
	mb.cyl(Vector3(x - 14.0, 4.0, z + 21.0), Vector3(x - 14.0, -1.5, z + 48.0), 0.7, 10, false)
	# floodlight masts
	for dx in [-30.0, 30.0]:
		mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), 0.3)
		mb.cyl(Vector3(x + dx, 0.0, z + 20.0), Vector3(x + dx, 30.0, z + 20.0), 0.3, 6, false)
		mb.setm(MB.MAT_NEON, Color(0.85, 0.95, 1.0), 0.4, 0.7)
		mb.box(Vector3(x + dx, 30.3, z + 20.0), Vector3(1.8, 0.55, 0.7))
		_glow(glow_parent, glow_mat, Vector3(x + dx, 30.6, z + 20.4), Color(0.75, 0.9, 1.0), 12.0, 0.8, 1400.0)


# ================================================================== far bank

static func build_far(mb, glow_parent: Node3D, lights_parent: Node3D, glow_mat: Material) -> void:
	var x := -2000.0
	while x < 2000.0 - 0.01:
		var x1 := minf(x + 40.0, 2000.0)
		var z0 := far_z(x)
		var z1 := far_z(x1)
		mb.setm(MB.MAT_CONCRETE, Color(0.30, 0.31, 0.32), 0.33 + fmod(absf(x) * 0.007, 0.5))
		# face toward -Z (river)
		mb.quad(Vector3(x1, FAR_TOP, z1), Vector3(x1, QUAY_BOTTOM, z1),
			Vector3(x, QUAY_BOTTOM, z0), Vector3(x, FAR_TOP, z0))
		mb.setm(MB.MAT_CONCRETE, Color(0.4, 0.4, 0.39), 0.5)
		mb.quad(Vector3(x1, FAR_TOP, z1 - 2.4), Vector3(x1, FAR_TOP, z1),
			Vector3(x, FAR_TOP, z0), Vector3(x, FAR_TOP, z0 - 2.4))
		# promenade 26 m, then a low retaining step to city level
		mb.setm(MB.MAT_CONCRETE, Color(0.28, 0.29, 0.30), 0.44)
		mb.quad(Vector3(x, FAR_TOP, z0 - 2.4), Vector3(x1, FAR_TOP, z1 - 2.4),
			Vector3(x1, FAR_TOP, z1 - 26.0), Vector3(x, FAR_TOP, z0 - 26.0))
		mb.setm(MB.MAT_ASPHALT, Color(0.15, 0.16, 0.17), 0.3)
		mb.quad(Vector3(x, FAR_TOP - 0.7, z0 - 26.0), Vector3(x1, FAR_TOP - 0.7, z1 - 26.0),
			Vector3(x1, 0.0, z1 - 80.0), Vector3(x, 0.0, z0 - 80.0))
		x = x1

	# long amber neon at the waterline (upper-city side reads warmer)
	mb.setm(MB.MAT_NEON, Color(1.0, 0.62, 0.28), 0.7, 0.85)
	x = -1990.0
	while x < 1990.0:
		var z0 := far_z(x) + 0.02
		var z1 := far_z(x + 20.0) + 0.02
		mb.quad(Vector3(x + 20.0, -4.4, z1), Vector3(x + 20.0, -4.18, z1),
			Vector3(x, -4.18, z0), Vector3(x, -4.4, z0))
		x += 20.0

	# fenders on far wall
	x = -1980.0
	while x < 1980.0:
		var z := far_z(x) - 0.2
		mb.setm(MB.MAT_RUBBER, Color(0.09, 0.09, 0.1), 0.4)
		mb.cyl(Vector3(x, -4.0, z), Vector3(x, -4.0, z - 0.45), 0.7, 8, true)
		x += 16.0

	# railing / balustrade along far promenade
	x = -1990.0
	while x < 1990.0:
		var z := far_z(x) - 2.0
		mb.setm(MB.MAT_STEEL, Color(0.17, 0.18, 0.2), 0.4)
		mb.box(Vector3(x, FAR_TOP + 0.55, z), Vector3(0.08, 1.1, 0.08))
		mb.setm(MB.MAT_STEEL, Color(0.22, 0.23, 0.25), 0.5)
		mb.cyl(Vector3(x, FAR_TOP + 1.1, z), Vector3(x + 10.0, FAR_TOP + 1.1, far_z(x + 10.0) - 2.0), 0.03, 5, false)
		x += 10.0

	# piers
	for px in [-790.0, -430.0, 90.0, 830.0, 1420.0]:
		_build_pier(mb, glow_parent, glow_mat, px, far_z(px))

	# waterfront sheds
	for cfg in [[-1250.0, 46.0, 12.0], [-640.0, 58.0, 15.0], [-120.0, 64.0, 13.0],
			[430.0, 52.0, 11.0], [1080.0, 70.0, 16.0], [1600.0, 44.0, 12.0]]:
		_build_shed(mb, glow_parent, glow_mat, cfg[0], far_z(cfg[0]), cfg[1], cfg[2])

	# container yards
	for cx in [-960.0, -510.0, 190.0, 700.0, 1290.0]:
		_build_containers(mb, cx, far_z(cx) - 14.0, 7, 3, 2)

	# big screen towers / billboards
	for cfg in [[-700.0, 30.0, 13.0, Color(0.2, 0.7, 1.0)], [-260.0, 42.0, 16.0, Color(1.0, 0.2, 0.5)],
			[330.0, 36.0, 14.0, Color(0.9, 0.25, 0.15)], [1010.0, 46.0, 18.0, Color(0.3, 1.0, 0.7)]]:
		_build_billboard_tower(mb, glow_parent, glow_mat, cfg[0], far_z(cfg[0]) - 6.0, cfg[1], cfg[2], cfg[3])

	# waterfront arcade / podium wall so the far bank reads as "upper city" even
	# before the city module streams in (city towers rise behind it).
	_build_light_wall(mb, glow_parent, glow_mat, -620.0, 1240.0, far_z(0.0) + 2.0)

	# tall vertical neon pylons: the main source of long reflected light bands
	for cfg in [[-1520.0, 40.0, Color(0.25, 0.8, 1.0)], [-1180.0, 52.0, Color(1.0, 0.3, 0.6)],
			[-840.0, 34.0, Color(1.0, 0.62, 0.22)], [-520.0, 46.0, Color(0.35, 1.0, 0.7)],
			[-160.0, 38.0, Color(0.3, 0.7, 1.0)], [430.0, 44.0, Color(1.0, 0.25, 0.35)],
			[820.0, 36.0, Color(0.4, 0.95, 0.85)], [1180.0, 48.0, Color(1.0, 0.45, 0.2)],
			[1620.0, 32.0, Color(0.5, 0.6, 1.0)]]:
		_build_neon_pylon(mb, glow_parent, glow_mat, cfg[0], far_z(cfg[0]) - 3.0, cfg[1], cfg[2])

	# quay lamps
	for lx in [-1200.0, -800.0, -380.0, 40.0, 460.0, 900.0, 1340.0, 1760.0]:
		var lz := far_z(lx) - 3.5
		mb.setm(MB.MAT_STEEL, Color(0.17, 0.18, 0.2), 0.3)
		mb.cyl(Vector3(lx, FAR_TOP, lz), Vector3(lx, FAR_TOP + 8.0, lz), 0.12, 6, false)
		mb.setm(MB.MAT_NEON, Color(0.8, 0.9, 1.0), 0.5, 0.5)
		mb.box(Vector3(lx, FAR_TOP + 8.1, lz), Vector3(0.5, 0.16, 1.4))
		if absf(lx) < 1000.0:
			_omni(lights_parent, Vector3(lx, 8.0, lz - 3.0), Color(0.7, 0.82, 1.0), 2.0, 34.0, 700.0)
		if absf(lx) < 1300.0:
			_glow(glow_parent, glow_mat, Vector3(lx, 8.3, lz - 0.5), Color(0.7, 0.8, 1.0), 9.0, 0.55, 1200.0)


static func _build_pier(mb, glow_parent: Node3D, glow_mat: Material, cx: float, z_quay: float) -> void:
	var z0 := z_quay + 2.0
	var z1 := z_quay - 88.0
	mb.setm(MB.MAT_CONCRETE, Color(0.3, 0.31, 0.31), 0.45)
	mb.box(Vector3(cx, 0.4, (z0 + z1) * 0.5), Vector3(15.0, 1.2, absf(z1 - z0)))
	mb.setm(MB.MAT_ASPHALT, Color(0.16, 0.17, 0.18), 0.35)
	mb.quad(Vector3(cx - 7.2, 1.01, z0), Vector3(cx + 7.2, 1.01, z0),
		Vector3(cx + 7.2, 1.01, z1), Vector3(cx - 7.2, 1.01, z1))
	# piles
	for i in 6:
		var pz := lerpf(z0, z1, float(i) / 5.0)
		for dx in [-6.2, 6.2]:
			mb.setm(MB.MAT_CONCRETE, Color(0.24, 0.25, 0.25), 0.6)
			mb.cyl(Vector3(cx + dx, QUAY_BOTTOM, pz), Vector3(cx + dx, 0.4, pz), 1.0, 8, false)
	mb.setm(MB.MAT_NEON, Color(1.0, 0.55, 0.22), 0.35, 0.6)
	mb.box(Vector3(cx - 7.55, 1.1, (z0 + z1) * 0.5), Vector3(0.1, 0.1, absf(z1 - z0) - 1.0))
	mb.box(Vector3(cx + 7.55, 1.1, (z0 + z1) * 0.5), Vector3(0.1, 0.1, absf(z1 - z0) - 1.0))
	# gantry crane
	var cz := z1 + 22.0
	mb.setm(MB.MAT_PAINT, Color(0.55, 0.18, 0.10), 0.4)
	for dx in [-8.0, 8.0]:
		mb.box(Vector3(cx + dx, 12.0, cz), Vector3(1.1, 24.0, 1.1))
		mb.box(Vector3(cx + dx, 12.0, cz + 20.0), Vector3(1.1, 24.0, 1.1))
	mb.box(Vector3(cx, 24.2, cz + 10.0), Vector3(20.0, 1.8, 24.0))
	mb.setm(MB.MAT_STEEL, Color(0.18, 0.19, 0.2), 0.4)
	mb.box(Vector3(cx + 2.0, 21.0, cz + 10.0), Vector3(2.2, 4.0, 2.2))
	mb.cyl(Vector3(cx + 2.0, 19.0, cz + 10.0), Vector3(cx + 2.0, 10.0, cz + 10.0), 0.08, 5, false)
	mb.setm(MB.MAT_NEON, Color(1.0, 0.2, 0.12), 0.6, 0.55)
	mb.box(Vector3(cx, 25.4, cz + 10.0), Vector3(0.5, 0.5, 0.5))
	_glow(glow_parent, glow_mat, Vector3(cx, 25.6, cz + 10.0), Color(1.0, 0.18, 0.1), 8.0, 0.6, 1200.0)
	# bollards along pier edge
	for i in 9:
		var bz := lerpf(z0 - 3.0, z1 + 6.0, float(i) / 8.0)
		mb.setm(MB.MAT_RUST, Color(0.3, 0.27, 0.24), 0.4)
		mb.cyl(Vector3(cx - 7.0, 1.0, bz), Vector3(cx - 7.0, 1.75, bz), 0.22, 6, true)


static func _build_shed(mb, glow_parent: Node3D, glow_mat: Material, cx: float, z_quay: float, w: float, h: float) -> void:
	var cz := z_quay + 34.0
	mb.setm(MB.MAT_CONCRETE, Color(0.25, 0.26, 0.27), 0.55 + h11(cx) * 0.3)
	mb.box(Vector3(cx, h * 0.5, cz), Vector3(w, h, 26.0))
	# sawtooth roof
	var teeth := int(w / 8.0)
	for i in teeth:
		var tx := cx - w * 0.5 + 4.0 + i * 8.0
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.22, 0.24), 0.4)
		mb.obox(Vector3(tx, h + 1.2, cz), Vector3(8.0, 0.3, 26.0), Basis(Vector3.RIGHT, deg_to_rad(-18)))
		mb.setm(MB.MAT_GLASS, Color(0.15, 0.3, 0.35), 0.4, 0.4)
		mb.quad(Vector3(tx - 4.0, h, cz + 13.0), Vector3(tx + 0.2, h + 2.6, cz + 13.0),
			Vector3(tx + 0.2, h + 2.6, cz - 13.0), Vector3(tx - 4.0, h, cz - 13.0))
	# roller doors + neon sign
	var doors := maxi(2, int(w / 14.0))
	for i in doors:
		var dx := cx - w * 0.5 + (i + 0.5) * w / doors
		mb.setm(MB.MAT_STEEL, Color(0.18, 0.2, 0.2), 0.6)
		mb.box(Vector3(dx, 3.4, cz - 13.1), Vector3(7.0, 6.4, 0.15))
		mb.setm(MB.MAT_NEON, Color(0.9, 0.85, 0.72), 0.4, 0.28)
		mb.box(Vector3(dx, 7.0, cz - 13.2), Vector3(7.2, 0.12, 0.1))
	mb.setm(MB.MAT_SCREEN, Color(0.2, 0.5, 0.9), 0.7, 0.55)
	mb.quad(Vector3(cx - w * 0.42, h - 1.6, cz - 13.2), Vector3(cx + w * 0.42, h - 1.6, cz - 13.2),
		Vector3(cx + w * 0.42, h - 0.4, cz - 13.2), Vector3(cx - w * 0.42, h - 0.4, cz - 13.2))
	_glow(glow_parent, glow_mat, Vector3(cx, h * 0.5, cz - 15.0), Color(0.35, 0.6, 1.0), 16.0, 0.35, 1100.0)
	# roof vents
	for i in 3:
		mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), 0.4)
		mb.cyl(Vector3(cx - w * 0.3 + i * w * 0.3, h + 1.0, cz + 6.0),
			Vector3(cx - w * 0.3 + i * w * 0.3, h + 3.0, cz + 6.0), 0.8, 8, true)


static func _build_containers(mb, cx: float, cz: float, nx: int, ny: int, nz: int) -> void:
	var palette := [Color(0.42, 0.12, 0.10), Color(0.10, 0.24, 0.34), Color(0.20, 0.29, 0.18),
		Color(0.44, 0.31, 0.10), Color(0.16, 0.16, 0.18)]
	for ix in nx:
		for iy in ny:
			for iz in nz:
				var px := cx + ix * 13.0
				var pz := cz + iz * 3.4
				if h12(Vector2(ix * 7 + iz, iy * 3)) > 0.72:
					continue
				var c: Color = palette[int(h12(Vector2(ix, iz + iy)) * palette.size()) % palette.size()]
				mb.setm(MB.MAT_PAINT, c, h12(Vector2(ix, iz)), 0.0, 0.2)
				mb.box(Vector3(px, 1.35 + iy * 2.65, pz), Vector3(12.2, 2.6, 2.9))
				mb.setm(MB.MAT_STEEL, Color(0.14, 0.14, 0.15), 0.5)
				mb.box(Vector3(px, 1.35 + iy * 2.65, pz - 1.46), Vector3(12.0, 2.4, 0.05))


static func _build_billboard_tower(mb, glow_parent: Node3D, glow_mat: Material, cx: float, cz: float,
		h: float, w: float, col: Color) -> void:
	# truss tower
	mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), 0.35)
	for dx in [-2.4, 2.4]:
		mb.box(Vector3(cx + dx, h * 0.5, cz), Vector3(0.35, h, 0.35))
	for i in int(h / 6.0):
		mb.beam(Vector3(cx - 2.4, 6.0 + i * 6.0, cz), Vector3(cx + 2.4, 6.0 + i * 6.0, cz), 0.16)
	# frame + screen face toward -Z (river)
	mb.setm(MB.MAT_STEEL, Color(0.12, 0.13, 0.14), 0.3)
	mb.box(Vector3(cx, h + 1.0, cz), Vector3(w + 1.0, 2.0, 0.5))
	mb.box(Vector3(cx, h - 2.0, cz), Vector3(w + 1.0, 2.0, 0.5))
	mb.box(Vector3(cx - w * 0.5, h - 0.5, cz), Vector3(1.0, 7.0, 0.5))
	mb.box(Vector3(cx + w * 0.5, h - 0.5, cz), Vector3(1.0, 7.0, 0.5))
	mb.setm(MB.MAT_SCREEN, col, 0.2 + h12(Vector2(cx, cz)) * 0.7, 0.9, 1.0)
	mb.quad(Vector3(cx - w * 0.48, h - 5.0, cz - 0.28), Vector3(cx + w * 0.48, h - 5.0, cz - 0.28),
		Vector3(cx + w * 0.48, h + 0.2, cz - 0.28), Vector3(cx - w * 0.48, h + 0.2, cz - 0.28))
	_glow(glow_parent, glow_mat, Vector3(cx, h - 2.4, cz - 3.0), col, maxf(18.0, w * 1.6), 1.0, 1800.0)


## Long lit arcade at the back of the far promenade. It is deliberately low
## (26 m) so the upper-city towers behind it dominate the skyline.
static func _build_light_wall(mb, glow_parent: Node3D, glow_mat: Material, x0: float, x1: float, z: float) -> void:
	var x := x0
	var idx := 0
	while x < x1:
		var w := 46.0
		var h := 22.0 + h12(Vector2(idx, 3.0)) * 10.0
		mb.setm(MB.MAT_CONCRETE, Color(0.22, 0.24, 0.27), 0.4 + h12(Vector2(idx, 7.0)) * 0.4)
		mb.box(Vector3(x + w * 0.5, h * 0.5, z + 12.0), Vector3(w, h, 24.0))
		# glass band facing the river
		mb.setm(MB.MAT_GLASS, Color(0.2, 0.35, 0.45), 0.2 + h12(Vector2(idx, 1.0)) * 0.7, 0.45)
		mb.quad(Vector3(x + 2.0, 2.0, z - 0.06), Vector3(x + w - 2.0, 2.0, z - 0.06),
			Vector3(x + w - 2.0, h - 3.0, z - 0.06), Vector3(x + 2.0, h - 3.0, z - 0.06))
		# horizontal neon floor bands
		mb.setm(MB.MAT_NEON, Color(0.3, 0.8, 1.0) if idx % 3 != 1 else Color(1.0, 0.35, 0.55),
			0.4 + h12(Vector2(idx, 2.0)) * 0.5, 0.65)
		for fy in range(1, int(h / 6.0) + 1):
			mb.box(Vector3(x + w * 0.5, fy * 6.0, z - 0.12), Vector3(w - 2.0, 0.12, 0.08))
		# crown sign
		mb.setm(MB.MAT_SCREEN, Color(0.95, 0.25, 0.5), 0.5, 0.75)
		mb.quad(Vector3(x + 4.0, h - 2.4, z - 0.14), Vector3(x + w - 4.0, h - 2.4, z - 0.14),
			Vector3(x + w - 4.0, h - 0.4, z - 0.14), Vector3(x + 4.0, h - 0.4, z - 0.14))
		if idx % 2 == 0:
			_glow(glow_parent, glow_mat, Vector3(x + w * 0.5, h + 1.0, z - 4.0),
				Color(0.5, 0.8, 1.0), 22.0, 0.7, 2200.0)
		x += w
		idx += 1




static func _build_neon_pylon(mb, glow_parent: Node3D, glow_mat: Material, cx: float, cz: float,
		h: float, col: Color) -> void:
	mb.setm(MB.MAT_CONCRETE, Color(0.22, 0.23, 0.24), 0.4)
	mb.box(Vector3(cx, 0.8, cz), Vector3(3.4, 1.6, 3.4))
	mb.setm(MB.MAT_STEEL, Color(0.15, 0.16, 0.17), 0.3)
	mb.box(Vector3(cx, h * 0.5 + 1.2, cz), Vector3(1.5, h, 1.5))
	# vertical emissive face toward the river (-Z)
	mb.setm(MB.MAT_NEON, col, 0.6, 0.95)
	mb.box(Vector3(cx, h * 0.5 + 1.2, cz - 0.82), Vector3(0.9, h - 2.0, 0.12))
	# horizontal bands
	mb.setm(MB.MAT_NEON, col * 1.1, 0.3, 0.8)
	var yy := 4.0
	while yy < h + 1.0:
		mb.box(Vector3(cx, yy, cz - 0.86), Vector3(1.9, 0.16, 0.1))
		yy += 5.0
	# crown screen + glow
	mb.setm(MB.MAT_SCREEN, col, 0.4, 0.9)
	mb.box(Vector3(cx, h + 2.2, cz), Vector3(4.2, 3.2, 0.5))
	_glow(glow_parent, glow_mat, Vector3(cx, h + 2.2, cz - 2.0), col, maxf(16.0, h * 0.55), 0.9, 2600.0)

# ================================================================== peninsula

static func build_peninsula(mb, glow_parent: Node3D, glow_mat: Material) -> void:
	var poly := peninsula_poly()
	mb.setm(MB.MAT_CONCRETE, Color(0.3, 0.31, 0.31), 0.5)
	mb.extrude(poly, QUAY_BOTTOM, 0.4, true, false)
	# asphalt cap inset
	var top := PackedVector2Array()
	var c := Vector2(515.0, 2850.0)
	for p in poly:
		top.append(c + (p - c) * 0.94)
	mb.setm(MB.MAT_ASPHALT, Color(0.15, 0.16, 0.17), 0.4)
	mb.extrude(top, 0.41, 0.44, true, false)
	# bright top-edge neon: makes the headland legible from the C roof
	mb.setm(MB.MAT_NEON, Color(0.2, 0.95, 0.85), 0.5, 0.85)
	for i in poly.size():
		var a0 := poly[i]
		var b0 := poly[(i + 1) % poly.size()]
		var d0 := b0 - a0
		var l0 := d0.length()
		if l0 < 0.5:
			continue
		var n0 := Vector2(d0.y, -d0.x) / l0
		mb.quad(Vector3(a0.x - n0.x * 0.4, 0.55, a0.y - n0.y * 0.4),
			Vector3(a0.x - n0.x * 0.4, 0.72, a0.y - n0.y * 0.4),
			Vector3(b0.x - n0.x * 0.4, 0.72, b0.y - n0.y * 0.4),
			Vector3(b0.x - n0.x * 0.4, 0.55, b0.y - n0.y * 0.4))
	# edge neon
	mb.setm(MB.MAT_NEON, Color(0.2, 0.95, 0.85), 0.5, 0.6)
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var d := b - a
		var l := d.length()
		if l < 0.5:
			continue
		var n := Vector2(d.y, -d.x) / l
		mb.quad(Vector3(a.x + n.x * 0.0, -4.2, a.y + n.y * 0.0),
			Vector3(a.x + n.x * 0.0, -3.95, a.y + n.y * 0.0),
			Vector3(b.x + n.x * 0.0, -3.95, b.y + n.y * 0.0),
			Vector3(b.x + n.x * 0.0, -4.2, b.y + n.y * 0.0))
	# warehouses + containers + tanks
	mb.setm(MB.MAT_PAINT, Color(0.16, 0.21, 0.24), 0.4)
	mb.box(Vector3(420.0, 6.0, 2895.0), Vector3(52.0, 12.0, 34.0))
	mb.setm(MB.MAT_STEEL, Color(0.18, 0.2, 0.22), 0.4)
	mb.box(Vector3(420.0, 12.6, 2895.0), Vector3(54.0, 1.2, 36.0))
	mb.setm(MB.MAT_NEON, Color(1.0, 0.5, 0.2), 0.4, 0.9)
	mb.box(Vector3(420.0, 11.7, 2877.8), Vector3(48.0, 0.14, 0.1))
	# lit warehouse windows + big roof sign
	mb.setm(MB.MAT_GLASS, Color(0.2, 0.3, 0.3), 0.3, 0.55)
	for yy in [3.5, 7.5]:
		mb.quad(Vector3(395.0, yy, 2877.9), Vector3(445.0, yy, 2877.9),
			Vector3(445.0, yy + 1.8, 2877.9), Vector3(395.0, yy + 1.8, 2877.9))
	mb.setm(MB.MAT_SCREEN, Color(1.0, 0.35, 0.2), 0.5, 0.9)
	mb.quad(Vector3(390.0, 12.9, 2877.9), Vector3(450.0, 12.9, 2877.9),
		Vector3(450.0, 14.9, 2877.9), Vector3(390.0, 14.9, 2877.9))
	_glow(glow_parent, glow_mat, Vector3(420.0, 13.9, 2874.0), Color(1.0, 0.3, 0.15), 26.0, 0.8, 2200.0)
	# light masts around the yard
	for mx in [260.0, 500.0, 740.0]:
		mb.setm(MB.MAT_STEEL, Color(0.18, 0.19, 0.2), 0.3)
		mb.cyl(Vector3(mx, 0.4, 2815.0), Vector3(mx, 18.0, 2815.0), 0.22, 6, false)
		mb.setm(MB.MAT_NEON, Color(0.85, 0.95, 1.0), 0.4, 0.8)
		mb.box(Vector3(mx, 18.2, 2815.0), Vector3(1.4, 0.5, 0.7))
		_glow(glow_parent, glow_mat, Vector3(mx, 18.5, 2814.0), Color(0.75, 0.9, 1.0), 14.0, 0.7, 2000.0)
	_build_containers(mb, 560.0, 2800.0, 4, 3, 3)
	# storage tanks
	for i in 3:
		mb.setm(MB.MAT_STEEL, Color(0.3, 0.33, 0.34), 0.5)
		mb.cyl(Vector3(690.0 + i * 15.0, 3.5, 2915.0), Vector3(690.0 + i * 15.0, 7.5, 2915.0), 5.0, 14, true)
		mb.setm(MB.MAT_NEON, Color(1.0, 0.3, 0.2), 0.3, 0.4)
		mb.cyl(Vector3(690.0 + i * 15.0, 7.5, 2915.0), Vector3(690.0 + i * 15.0, 7.9, 2915.0), 5.05, 14, true)
	# beacon tower at the tip
	mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), 0.3)
	mb.cyl(Vector3(520.0, 0.4, 2720.0), Vector3(520.0, 26.0, 2720.0), 0.8, 8, false)
	mb.setm(MB.MAT_NEON, Color(0.2, 1.0, 0.9), 0.3, 1.0)
	mb.sphere(Vector3(520.0, 26.6, 2720.0), 1.0, 8, 6)
	_glow(glow_parent, glow_mat, Vector3(520.0, 27.0, 2720.0), Color(0.2, 1.0, 0.9), 18.0, 1.0, 2600.0)
	# crane on peninsula
	mb.setm(MB.MAT_PAINT, Color(0.55, 0.18, 0.1), 0.35)
	for dx in [-5.0, 5.0]:
		mb.box(Vector3(640.0 + dx, 10.0, 2830.0), Vector3(0.9, 20.0, 0.9))
		mb.box(Vector3(640.0 + dx, 10.0, 2854.0), Vector3(0.9, 20.0, 0.9))
	mb.box(Vector3(640.0, 20.2, 2842.0), Vector3(14.0, 1.4, 28.0))


# ================================================================== bridge

static func build_bridge(mb, glow_parent: Node3D, glow_mat: Material) -> void:
	var bx := -980.0
	var z_near := near_z(bx) + 4.0
	var z_far := far_z(bx) - 4.0
	# deck follows a shallow arc
	var segs := 18
	var prev := Vector3.ZERO
	for i in segs + 1:
		var t := float(i) / float(segs)
		var z := lerpf(z_near, z_far, t)
		var arc := sin(t * PI) * 5.0
		var y := 17.0 + arc
		var p := Vector3(bx, y, z)
		if i > 0:
			mb.setm(MB.MAT_CONCRETE, Color(0.24, 0.25, 0.26), 0.5)
			mb.beam(prev, p, 15.0, 1.8)
			mb.setm(MB.MAT_ASPHALT, Color(0.14, 0.15, 0.16), 0.4)
			mb.beam(prev + Vector3(0, 0.95, 0), p + Vector3(0, 0.95, 0), 13.0, 0.12)
			# neon edge
			mb.setm(MB.MAT_NEON, Color(0.95, 0.25, 0.2), 0.4, 0.5)
			var a0 := prev + Vector3(-7.7, 0.9, 0)
			var a1 := p + Vector3(-7.7, 0.9, 0)
			mb.beam(a0, a1, 0.14, 0.1)
			mb.beam(prev + Vector3(7.7, 0.9, 0), p + Vector3(7.7, 0.9, 0), 0.14, 0.1)
			# hangers + cables
			if i % 2 == 0:
				var cable_y := 17.0 + arc + 9.0 - absf(t - 0.5) * 0.0
				mb.setm(MB.MAT_STEEL, Color(0.16, 0.17, 0.18), 0.3)
				for side in [-7.0, 7.0]:
					var cable := Vector3(bx + side, 44.0 - absf(t - 0.5) * 58.0 + sin(t * PI) * 12.0, z)
					mb.cyl(Vector3(bx + side, y + 1.0, z), cable, 0.05, 4, false)
		prev = p
	# towers + pier legs
	for zt in [z_near + 45.0, z_far - 45.0]:
		for side in [-9.0, 9.0]:
			mb.setm(MB.MAT_CONCRETE, Color(0.22, 0.23, 0.24), 0.5)
			mb.box(Vector3(bx + side, 23.0, zt), Vector3(3.0, 46.0, 3.0))
			mb.setm(MB.MAT_NEON, Color(1.0, 0.2, 0.15), 0.6, 0.6)
			mb.box(Vector3(bx + side, 44.0, zt), Vector3(3.4, 0.3, 3.4))
			_glow(glow_parent, glow_mat, Vector3(bx + side, 45.0, zt), Color(1.0, 0.15, 0.1), 7.0, 0.7, 2400.0)
	# main cables: two catenaries from tower tops
	for side in [-9.0, 9.0]:
		var pts: Array = []
		for i in segs + 1:
			var t := float(i) / float(segs)
			var z := lerpf(z_near + 45.0, z_far - 45.0, t)
			var y := 44.0 - sin(t * PI) * 20.0
			pts.append(Vector3(bx + side, y, z))
		for i in pts.size() - 1:
			mb.setm(MB.MAT_STEEL, Color(0.2, 0.21, 0.22), 0.4)
			mb.cyl(pts[i], pts[i + 1], 0.16, 5, false)
	# piers in the water
	for i in 3:
		var pz := lerpf(z_near + 110.0, z_far - 110.0, float(i) / 2.0)
		mb.setm(MB.MAT_CONCRETE, Color(0.23, 0.24, 0.25), 0.6)
		mb.box(Vector3(bx, 8.0, pz), Vector3(10.0, 16.0, 4.0))
		for side in [-5.0, 5.0]:
			mb.cyl(Vector3(bx + side, QUAY_BOTTOM, pz), Vector3(bx + side, 2.0, pz), 1.6, 8, false)
		mb.setm(MB.MAT_NEON, Color(0.2, 0.8, 1.0), 0.3, 0.4)
		mb.box(Vector3(bx, 12.0, pz - 2.1), Vector3(10.0, 0.12, 0.1))


# ---------------------------------------------------------------- noise helper
static func h12(p: Vector2) -> float:
	var p3 := Vector3(fmod(p.x * 0.1031, 1.0), fmod(p.y * 0.1031, 1.0), fmod(p.x * 0.1031, 1.0))
	p3 += Vector3(p3.x + p3.y + 33.33, p3.y + p3.z + 33.33, p3.z + p3.x + 33.33)
	return fmod((p3.x + p3.y) * p3.z, 1.0)


static func h11(p: float) -> float:
	var x := fmod(p * 0.1031, 1.0)
	x *= x + 33.33
	x *= x + x
	return fmod(x, 1.0)
