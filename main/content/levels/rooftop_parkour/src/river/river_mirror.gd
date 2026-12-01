extends RefCounted
## Mirrored upper-city light mass (the reliable "lights in the river" layer).
##
## Builds simplified lit towers along the far bank, the central tower and the
## waterfront light bands, then reflects every vertex through the water plane:
##     y' = -24 - 2 * y      (water y = -8 m, 2x vertical stretch)
## The water shader is transparent, so these additive columns are what the player
## actually sees as the river reflection from the C roof.
##
## One merged mesh = one draw call. Only lit silhouettes are built, never the city.

const U := 1.0 / 0.547
const MB := preload("res://rooftop_parkour/src/river/river_mesh.gd")

const WATER_Y_M := -8.0
const MIRROR_ORIGIN := -24.0  # 2*WATER_Y - water_y_offset for 2x stretch
const STRETCH := 2.0

const PALETTE := [
	Color(0.20, 0.84, 1.00),  # electric cyan
	Color(0.95, 0.26, 0.72),  # magenta
	Color(1.00, 0.68, 0.26),  # amber-gold
	Color(0.24, 0.56, 1.00),  # sapphire blue
	Color(0.72, 0.90, 1.00),  # cool ice
]


static func _mirror_mb() -> RefCounted:
	return MB.new()


static func build_proxies(material: Material) -> MeshInstance3D:
	var mb = MB.new()
	mb.reset_xf()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261201
	var mirror := Transform3D(Basis.from_scale(Vector3(1.0, -STRETCH, 1.0)),
		Vector3(0.0, MIRROR_ORIGIN, 0.0))

	# --- far-bank light towers (two staggered rows for depth)
	for i in 38:
		var x := -1850.0 + 3700.0 * (float(i) + 0.5) / 38.0 + rng.randf_range(-26.0, 26.0)
		var row := i % 2
		var z := 3042.0 + float(row) * 95.0 + rng.randf_range(0.0, 70.0)
		var w := rng.randf_range(26.0, 66.0)
		var d := rng.randf_range(22.0, 48.0)
		var h := rng.randf_range(80.0, 235.0) * (1.0 if row == 0 else 1.25)
		var col: Color = PALETTE[int(rng.randf_range(0.0, float(PALETTE.size()))) % PALETTE.size()]
		col = col * rng.randf_range(0.75, 1.15)
		mb.push(mirror)
		var tint := col
		tint.a = clampf(h / 1000.0, 0.0, 1.0)
		mb.setm(MB.MAT_NEON, tint, rng.randf(), 1.0)
		mb.box(Vector3(x, h * 0.5, z), Vector3(w, h, d), true, false, true, true, true, true)
		# crown band / rooftop neon
		var tint2 := col * 1.35
		tint2.a = tint.a
		mb.setm(MB.MAT_NEON, tint2, rng.randf(), 1.0)
		mb.box(Vector3(x, h + 1.5, z), Vector3(w * 0.92, 3.0, d * 0.92))
		# a vertical sign strip on the river face
		mb.box(Vector3(x, h * 0.55, z - d * 0.5 - 0.4), Vector3(w * 0.18, h * 0.55, 0.4))
		mb.pop()

	# --- central tower + beacon (the long cold column in the middle of the river)
	mb.push(mirror)
	var ctc := Color(0.62, 0.86, 1.0)
	ctc.a = 0.66
	mb.setm(MB.MAT_NEON, ctc, 0.3, 1.0)
	mb.box(Vector3(0.0, 330.0, 5450.0), Vector3(64.0, 660.0, 64.0))
	var ctb := Color(0.80, 0.95, 1.0)
	ctb.a = 0.66
	mb.setm(MB.MAT_NEON, ctb, 0.6, 1.0)
	mb.box(Vector3(0.0, 665.0, 5450.0), Vector3(40.0, 10.0, 40.0))
	mb.box(Vector3(0.0, 330.0, 5416.0), Vector3(4.0, 640.0, 2.0))
	# side beacons at mid-upper-city
	for bx in [-620.0, 620.0]:
		mb.setm(MB.MAT_NEON, Color(1.0, 0.35, 0.55), 0.5, 1.0)
		mb.box(Vector3(bx, 150.0, 4700.0), Vector3(18.0, 300.0, 18.0))
	mb.pop()

	# --- waterfront light bands: a continuous bright line just under the far quay
	mb.push(mirror)
	mb.setm(MB.MAT_NEON, Color(0.35, 0.90, 1.0), 0.4, 1.0)
	mb.box(Vector3(0.0, 3.0, 3004.0), Vector3(3980.0, 6.0, 4.0), true, false, false, false, true, true)
	mb.setm(MB.MAT_NEON, Color(1.0, 0.55, 0.22), 0.7, 1.0)
	mb.box(Vector3(0.0, 12.0, 3007.0), Vector3(3980.0, 2.0, 3.0), true, false, false, false, true, true)
	# near-bank continuous neon: short bright edge under the C waterfront
	mb.setm(MB.MAT_NEON, Color(0.25, 0.85, 1.0), 0.2, 1.0)
	mb.box(Vector3(0.0, -6.25, 2002.0), Vector3(3980.0, 0.35, 0.35))
	mb.setm(MB.MAT_NEON, Color(1.0, 0.3, 0.6), 0.5, 1.0)
	mb.box(Vector3(0.0, -5.9, 1999.0), Vector3(3980.0, 0.25, 0.25))
	mb.pop()

	var mi: MeshInstance3D = mb.commit(material, false)
	mi.name = "MirrorLights"
	mi.layers = 2  # excluded from the planar reflection camera; visible to main
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 4000.0
	mi.set_meta("tris", mb.tri_count())
	return mi


## Dark backdrop below the mirrored columns: blocks the sky from showing through
## the transparent water, so the water reads as deep water, not a window.
static func build_bed(material: Material) -> MeshInstance3D:
	var mb = MB.new()
	mb.reset_xf()
	mb.setm(MB.MAT_ASPHALT, Color(0.005, 0.008, 0.014), 0.3)
	mb.quad(Vector3(-2100.0, -1500.0, 1900.0), Vector3(-2100.0, -1500.0, 3100.0),
		Vector3(2100.0, -1500.0, 3100.0), Vector3(2100.0, -1500.0, 1900.0))
	var mi: MeshInstance3D = mb.commit(material, false)
	mi.name = "MirrorBed"
	mi.layers = 1
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
