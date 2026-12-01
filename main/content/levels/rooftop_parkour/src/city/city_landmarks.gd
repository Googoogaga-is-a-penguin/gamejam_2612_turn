extends RefCounted
## Upper-city riverfront landmarks - a Bund-style retail row.
##
## The five buildings are not towers: they are large commercial blocks whose
## forms differ (barrel-vault atrium mall, terraced mall, twin mall with sky
## bridges, domed department store, curved canal mall) but share one material
## grammar (city_surface facade + thin neon edge lines + framed media screens).
## Heights stay in the 35-65 m band of the waterfront so the row reads as one
## continuous district; the towers rise behind them toward the central spire.

const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY
const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const ScreenBatch = preload("res://rooftop_parkour/src/city/screen_batch.gd")

const BANK_Z := 3006.0
const QUAY_Z := 3001.0
const XS := [-640.0, -320.0, 0.0, 320.0, 640.0]
const V_SCALE := 1.4

const C_STONE := Color(0.032, 0.036, 0.048)
const C_STONE_WARM := Color(0.038, 0.042, 0.056)
const C_STEEL := Color(0.028, 0.032, 0.044)
const C_GLASS := Color(0.024, 0.034, 0.056)
const NEON_WARM := Color(0.50, 0.20, 1.00)
const NEON_COOL := Color(0.16, 0.48, 1.00)
const NEON_PINK := Color(0.56, 0.26, 1.00)
const NEON_VIOLET := Color(0.46, 0.22, 1.00)
const NEON_TEAL := Color(0.34, 0.48, 1.00)


static func build(material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "UpperRiverLandmarks"
	var geos := {}
	var extra_parts: Array = []

	_atrium_mall(geos, extra_parts, XS[0])
	_terraced_mall(geos, extra_parts, XS[1])
	_twin_mall(geos, extra_parts, XS[2])
	_dome_store(geos, extra_parts, XS[3])
	_curved_mall(geos, extra_parts, XS[4])
	_quay(geos)
	_plaza_fronts(geos)
	_bund_bridges(geos)

	var parts: Array = []
	for key in geos:
		var g: Geo = geos[key]
		if not g.is_empty():
			parts.append({"mesh": g.build(), "xf": IDENTITY, "mat": key})
	parts.append_array(extra_parts)
	var merged := Merge.merge(parts, Vector3.ZERO, material, 0, 0.37)
	var mi := MeshInstance3D.new()
	mi.name = "LandmarkMesh"
	mi.mesh = merged["mesh"]
	mi.scale = Vector3(1.0, V_SCALE, 1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(mi)

	_signs(root)
	return root


static func _geo(geos: Dictionary, key: String) -> Geo:
	if not geos.has(key):
		geos[key] = Geo.new()
	return geos[key]


static func _disc_part(parts: Array, radius: float, thickness: float, pos_m: Vector3,
		mat: String, facing := Vector3(0, 0, -1)) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = thickness
	cm.radial_segments = 32
	cm.rings = 1
	var n := facing.normalized()
	var basis := Basis(Vector3.UP.cross(n).normalized(), PI * 0.5) if absf(n.y) < 0.9 \
		else Basis(Vector3.RIGHT, PI * 0.5)
	parts.append({"mesh": cm, "xf": Transform3D(basis, pos_m), "mat": mat})


static func _dome(parts: Array, radius: float, height: float, pos_m: Vector3, mat: String) -> void:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = height
	sm.radial_segments = 28
	sm.rings = 14
	sm.is_hemisphere = true
	parts.append({"mesh": sm, "xf": Transform3D(Basis.IDENTITY, pos_m), "mat": mat})


static func _barrel(parts: Array, radius: float, length: float, pos_m: Vector3, mat: String) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 24
	cm.rings = 1
	# Cylinder axis is Y; rotate it onto X so the barrel runs along the mall.
	parts.append({"mesh": cm, "xf": Transform3D(Basis(Vector3.BACK, PI * 0.5), pos_m), "mat": mat})


# ------------------------------------------------------------------ 1 atrium mall
static func _atrium_mall(geos: Dictionary, parts: Array, cx: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_a")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")

	con.add_box(Vector3(198.0, 6.0, 44.0), Vector3(cx, 3.0, z + 22.0), 0.0, C_STONE, 1.0)
	stone.add_box(Vector3(194.0, 8.0, 40.0), Vector3(cx, 7.0, z + 22.0), 0.0, C_STONE_WARM, 1.0)
	# Two anchors + a long glass retail hall with a barrel-vault roof.
	for sx in [-1.0, 1.0]:
		var ax: float = cx + sx * 78.0
		stone.add_box(Vector3(34.0, 34.0, 40.0), Vector3(ax, 25.0, z + 22.0), 0.0, C_STONE, 1.0)
		glass.add_box(Vector3(30.0, 31.0, 40.8), Vector3(ax, 27.0, z + 22.0), 0.0, C_GLASS, 1.0)
		metal.add_box(Vector3(36.0, 2.2, 42.0), Vector3(ax, 43.0, z + 22.0), 0.0, C_STEEL)
		neon.add_box(Vector3(36.0, 2.6, 2.0), Vector3(ax, 42.0, z - 1.0), 0.0, NEON_COOL)
		neon.add_box(Vector3(2.0, 34.0, 2.0), Vector3(ax - 18.0, 25.0, z - 1.2), 0.0, NEON_WARM)
		neon.add_box(Vector3(2.0, 34.0, 2.0), Vector3(ax + 18.0, 25.0, z - 1.2), 0.0, NEON_COOL)
	glass.add_box(Vector3(128.0, 32.0, 40.0), Vector3(cx, 29.0, z + 22.0), 0.0, C_GLASS, 1.0)
	neon.add_box(Vector3(128.0, 1.6, 1.4), Vector3(cx, 24.0, z + 1.4), 0.0, NEON_WARM)
	neon.add_box(Vector3(128.0, 1.6, 1.4), Vector3(cx, 34.0, z + 1.4), 0.0, NEON_COOL)
	# Atrium box + half-buried barrel roof (visible curved roof above the hall).
	glass.add_box(Vector3(48.0, 40.0, 40.8), Vector3(cx, 28.0, z + 22.0), 0.0, C_GLASS, 1.0)
	_barrel(parts, 21.0, 48.0, Vector3(cx, 48.0, z + 22.0), "glass")
	metal.add_box(Vector3(50.0, 1.2, 1.2), Vector3(cx, 47.0, z + 1.2), 0.0, C_STEEL)
	metal.add_box(Vector3(50.0, 1.2, 1.2), Vector3(cx, 47.0, z + 42.8), 0.0, C_STEEL)
	neon.add_box(Vector3(50.0, 1.0, 1.0), Vector3(cx, 48.4, z + 1.0), 0.0, NEON_PINK)
	neon.add_box(Vector3(50.0, 1.0, 1.0), Vector3(cx, 48.4, z + 43.0), 0.0, NEON_COOL)
	# Entrance canopies and thin edge lights (no large flat colour panels).
	for sx in [-1.0, 1.0]:
		var ex: float = cx + sx * 48.0
		metal.add_box(Vector3(34.0, 1.0, 8.0), Vector3(ex, 12.0, z - 2.0), 0.0, C_STEEL)
		neon.add_box(Vector3(34.0, 0.5, 0.8), Vector3(ex, 12.6, z - 5.9), 0.0, NEON_WARM)
		glass.add_box(Vector3(20.0, 10.0, 1.0), Vector3(ex, 6.3, z - 0.4), 0.0, C_GLASS, 1.0)
	# Two office towers rise from the mall anchors: mixed-use, not a podium-only
	# row, and their mass fills the skyline behind the retail hall.
	for sx in [-1.0, 1.0]:
		var tx: float = cx + sx * 78.0
		glass.add_box(Vector3(26.0, 138.0, 26.0), Vector3(tx, 112.0, z + 22.0), 0.0, C_GLASS, 1.0)
		stone.add_box(Vector3(28.0, 6.0, 28.0), Vector3(tx, 45.0, z + 22.0), 0.0, C_STONE_WARM, 1.0)
		stone.add_box(Vector3(28.0, 6.0, 28.0), Vector3(tx, 181.0, z + 22.0), 0.0, C_STONE, 1.0)
		neon.add_box(Vector3(28.5, 2.2, 1.4), Vector3(tx, 178.0, z + 9.0), 0.0, NEON_COOL)
		neon.add_box(Vector3(1.6, 138.0, 1.6), Vector3(tx - 13.2, 112.0, z + 9.6), 0.0, NEON_WARM)
		neon.add_box(Vector3(1.6, 138.0, 1.6), Vector3(tx + 13.2, 112.0, z + 9.6), 0.0, NEON_COOL)
	# Roof plant and a rooftop sign frame.
	roof.add_box(Vector3(120.0, 1.0, 34.0), Vector3(cx, 46.2, z + 22.0), 0.0, C_STEEL)
	for i in 5:
		metal.add_box(Vector3(8.0, 4.0, 8.0), Vector3(cx - 40.0 + float(i) * 20.0, 49.0, z + 30.0), 0.0, C_STEEL)
	neon.add_box(Vector3(190.0, 1.0, 0.9), Vector3(cx, 9.5, z - 0.6), 0.0, NEON_COOL)
	neon.add_box(Vector3(190.0, 1.0, 0.9), Vector3(cx, 9.5, z + 44.6), 0.0, NEON_COOL)
	neon.add_box(Vector3(150.0, 1.6, 1.2), Vector3(cx, 47.2, z + 2.0), 0.0, NEON_COOL)
	neon.add_box(Vector3(150.0, 1.6, 1.2), Vector3(cx, 47.2, z + 42.0), 0.0, NEON_WARM)
	neon.add_box(Vector3(80.0, 1.0, 16.0), Vector3(cx, 47.0, z + 22.0), 0.0, NEON_TEAL)


# ------------------------------------------------------------------ 2 terraced mall
static func _terraced_mall(geos: Dictionary, parts: Array, cx: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_b")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	con.add_box(Vector3(174.0, 5.0, 44.0), Vector3(cx, 2.5, z + 21.0), 0.0, C_STONE, 1.0)
	for i in 4:
		var w := 168.0 - float(i) * 24.0
		var d := 40.0 - float(i) * 3.0
		var h := 11.0
		var y := 5.0 + float(i) * h
		stone.add_box(Vector3(w, h, d), Vector3(cx, y + h * 0.5, z + 20.0), 0.0,
			C_STONE_WARM if i % 2 == 0 else C_STONE, 1.0)
		glass.add_box(Vector3(w - 8.0, h * 0.78, d + 0.6), Vector3(cx, y + h * 0.5, z + 20.0), 0.0, C_GLASS, 1.0)
		neon.add_box(Vector3(w + 1.0, 2.2, 1.8), Vector3(cx, y + h - 0.6, z + 20.0 - d * 0.5 - 0.6), 0.0,
			NEON_WARM if i % 2 == 0 else NEON_COOL)
		neon.add_box(Vector3(2.0, h + 1.0, 2.0), Vector3(cx - w * 0.5 + 2.0, y + h * 0.5, z + 20.0 - d * 0.5 - 0.4), 0.0, NEON_VIOLET)
		# Terrace planters and a rooftop pavilion.
		for k in 7:
			var px := cx - w * 0.42 + float(k) * (w * 0.84 / 6.0)
			metal.add_box(Vector3(3.2, 1.4, 2.2), Vector3(px, y + h + 0.7, z + 20.0 - d * 0.5 + 2.0), 0.0, C_STEEL)
	neon.add_box(Vector3(100.0, 0.9, 1.0), Vector3(cx, 49.6, z + 2.0), 0.0, NEON_VIOLET)
	# East tower: a stepped office/hotel shaft above the terraced retail base.
	glass.add_box(Vector3(28.0, 118.0, 28.0), Vector3(cx + 70.0, 100.0, z + 18.0), 0.0, C_GLASS, 1.0)
	stone.add_box(Vector3(30.0, 6.0, 30.0), Vector3(cx + 70.0, 158.0, z + 18.0), 0.0, C_STONE_WARM, 1.0)
	neon.add_box(Vector3(30.5, 2.0, 1.4), Vector3(cx + 70.0, 155.0, z + 4.0), 0.0, NEON_VIOLET)
	for sx in [-1.0, 1.0]:
		neon.add_box(Vector3(1.5, 118.0, 1.5), Vector3(cx + 70.0 + sx * 14.0, 100.0, z + 5.0), 0.0,
			NEON_WARM if sx < 0.0 else NEON_COOL)
	metal.add_box(Vector3(22.0, 1.0, 22.0), Vector3(cx + 70.0, 53.0, z + 12.0), 0.0, C_STEEL)
	roof.add_box(Vector3(104.0, 0.8, 34.0), Vector3(cx, 49.0, z + 20.0), 0.0, C_STEEL)
	neon.add_box(Vector3(100.0, 1.4, 1.0), Vector3(cx, 49.8, z + 3.5), 0.0, NEON_WARM)
	neon.add_box(Vector3(100.0, 1.4, 1.0), Vector3(cx, 49.8, z + 36.5), 0.0, NEON_COOL)
	neon.add_box(Vector3(56.0, 0.8, 10.0), Vector3(cx, 49.5, z + 20.0), 0.0, NEON_TEAL)
	neon.add_box(Vector3(174.0, 1.0, 0.9), Vector3(cx, 6.2, z - 0.6), 0.0, NEON_COOL)


# ------------------------------------------------------------------ 3 twin mall + bridges
static func _twin_mall(geos: Dictionary, parts: Array, cx: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_glass")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	con.add_box(Vector3(160.0, 5.0, 46.0), Vector3(cx, 2.5, z + 22.0), 0.0, C_STONE, 1.0)
	for sx in [-1.0, 1.0]:
		var bx: float = cx + sx * 55.0
		stone.add_box(Vector3(76.0, 44.0, 42.0), Vector3(bx, 27.0, z + 22.0), 0.0, C_STONE_WARM, 1.0)
		glass.add_box(Vector3(70.0, 42.0, 42.6), Vector3(bx, 26.0, z + 22.0), 0.0, C_GLASS, 1.0)
		metal.add_box(Vector3(78.0, 1.4, 44.0), Vector3(bx, 49.0, z + 22.0), 0.0, C_STEEL)
		neon.add_box(Vector3(78.0, 2.6, 1.8), Vector3(bx, 46.8, z - 0.8), 0.0, NEON_COOL if sx < 0.0 else NEON_PINK)
		glass.add_box(Vector3(46.0, 128.0, 34.0), Vector3(bx, 113.0, z + 22.0), 0.0, C_GLASS, 1.0)
		stone.add_box(Vector3(48.0, 6.0, 36.0), Vector3(bx, 180.0, z + 22.0), 0.0, C_STONE_WARM, 1.0)
		neon.add_box(Vector3(48.5, 2.2, 1.4), Vector3(bx, 177.0, z + 5.0), 0.0, NEON_COOL if sx < 0.0 else NEON_PINK)
		for k in 2:
			neon.add_box(Vector3(1.6, 128.0, 1.6), Vector3(bx - 22.0 + float(k) * 44.0, 113.0, z + 5.0), 0.0,
				NEON_WARM if k == 0 else NEON_TEAL)
		for k in 4:
			neon.add_box(Vector3(1.0, 38.0, 1.0), Vector3(bx - 34.0 + float(k) * 22.5, 25.0, z + 1.5), 0.0,
				NEON_COOL if k % 2 == 0 else NEON_WARM)
	# Central Aethel Global HQ focal tower: bridged sapphire glass spire holding the giant riverfront corporate logo.
	glass.add_box(Vector3(122.0, 74.0, 34.0), Vector3(cx, 78.0, z + 20.0), 0.0, C_GLASS, 1.0)
	metal.add_box(Vector3(124.0, 48.0, 2.0), Vector3(cx, 76.0, z + 1.8), 0.0, C_STEEL)
	neon.add_box(Vector3(124.0, 1.8, 1.4), Vector3(cx, 102.0, z + 1.0), 0.0, NEON_COOL)
	neon.add_box(Vector3(124.0, 1.8, 1.4), Vector3(cx, 50.0, z + 1.0), 0.0, NEON_COOL)
	glass.add_box(Vector3(64.0, 118.0, 30.0), Vector3(cx, 168.0, z + 22.0), 0.0, C_GLASS, 1.0)
	metal.add_box(Vector3(4.0, 46.0, 4.0), Vector3(cx, 250.0, z + 22.0), 0.0, C_STEEL)
	neon.add_box(Vector3(2.2, 46.0, 2.2), Vector3(cx, 250.0, z + 19.5), 0.0, NEON_COOL)
	# Central atrium glass box connecting both anchors.
	glass.add_box(Vector3(34.0, 30.0, 36.0), Vector3(cx, 20.0, z + 22.0), 0.0, C_GLASS, 1.0)
	roof.add_box(Vector3(36.0, 1.0, 38.0), Vector3(cx, 36.0, z + 22.0), 0.0, C_STEEL)
	# Three glazed skybridges at 10 / 22 / 34 m (the "楼间连廊").
	for i in 3:
		var by := 10.0 + float(i) * 12.0
		glass.add_box(Vector3(34.0, 5.0, 9.0), Vector3(cx, by, z + 22.0), 0.0, C_GLASS, 1.0)
		metal.add_box(Vector3(36.0, 0.8, 10.0), Vector3(cx, by + 3.0, z + 22.0), 0.0, C_STEEL)
		neon.add_box(Vector3(34.0, 0.6, 0.7), Vector3(cx, by - 2.9, z + 17.2), 0.0,
			NEON_WARM if i == 0 else (NEON_COOL if i == 1 else NEON_PINK))
		neon.add_box(Vector3(34.0, 0.6, 0.7), Vector3(cx, by - 2.9, z + 26.8), 0.0,
			NEON_COOL if i < 2 else NEON_VIOLET)
	# Roof terraces and entrance canopies.
	for sx in [-1.0, 1.0]:
		var bx2: float = cx + sx * 55.0
		metal.add_box(Vector3(30.0, 1.0, 7.0), Vector3(bx2, 9.0, z - 2.0), 0.0, C_STEEL)
		neon.add_box(Vector3(30.0, 0.5, 0.7), Vector3(bx2, 9.6, z - 5.5), 0.0, NEON_WARM)
		neon.add_box(Vector3(64.0, 1.4, 1.0), Vector3(bx2, 48.6, z + 2.0), 0.0, NEON_COOL)
		neon.add_box(Vector3(64.0, 1.4, 1.0), Vector3(bx2, 48.6, z + 42.0), 0.0, NEON_PINK)
		neon.add_box(Vector3(38.0, 0.8, 10.0), Vector3(bx2, 48.4, z + 22.0), 0.0, NEON_TEAL)


# ------------------------------------------------------------------ 4 dome department store
static func _dome_store(geos: Dictionary, parts: Array, cx: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_a")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	con.add_box(Vector3(138.0, 6.0, 44.0), Vector3(cx, 3.0, z + 21.0), 0.0, C_STONE, 1.0)
	stone.add_box(Vector3(126.0, 32.0, 38.0), Vector3(cx, 22.0, z + 20.0), 0.0, C_STONE_WARM, 1.0)
	stone.add_box(Vector3(20.0, 26.0, 36.0), Vector3(cx - 69.0, 19.0, z + 20.0), 0.0, C_STONE, 1.0)
	stone.add_box(Vector3(20.0, 26.0, 36.0), Vector3(cx + 69.0, 19.0, z + 20.0), 0.0, C_STONE, 1.0)
	# Colonnade along the river face.
	for i in 8:
		var x := cx - 49.0 + float(i) * 14.0
		stone.add_cylinder(1.5, 14.0, 10, Vector3(x, 6.0, z + 1.5), C_STONE)
		metal.add_box(Vector3(4.0, 1.0, 4.0), Vector3(x, 5.0, z + 1.5), 0.0, C_STONE, 1.0)
	glass.add_box(Vector3(104.0, 9.0, 39.0), Vector3(cx, 30.0, z + 20.0), 0.0, C_GLASS, 1.0)
	for yy in [12.0, 22.0, 32.0, 38.0]:
		neon.add_box(Vector3(126.0, 1.8, 1.4), Vector3(cx, yy, z + 0.6), 0.0, NEON_WARM)
	# Drum + copper-blue glass dome + lantern.
	stone.add_cylinder(25.0, 15.0, 24, Vector3(cx, 38.0, z + 20.0), C_STONE)
	_dome(parts, 24.0, 24.0, Vector3(cx, 52.0, z + 20.0), "roof")
	stone.add_cylinder(5.0, 8.0, 16, Vector3(cx, 71.0, z + 20.0), C_STONE)
	metal.add_box(Vector3(1.0, 12.0, 1.0), Vector3(cx, 84.0, z + 20.0))
	neon.add_box(Vector3(1.2, 1.2, 1.2), Vector3(cx, 90.5, z + 20.0), 0.0, NEON_COOL)
	# Warm vertical blade on the west corner.
	neon.add_box(Vector3(8.0, 52.0, 1.4), Vector3(cx - 62.0, 30.0, z - 0.8), 0.0, NEON_WARM)
	roof.add_box(Vector3(128.0, 1.0, 40.0), Vector3(cx, 39.0, z + 20.0), 0.0, C_STEEL)
	# Office tower behind the department store, set back so the dome reads.
	glass.add_box(Vector3(40.0, 126.0, 26.0), Vector3(cx, 95.0, z + 36.0), 0.0, C_GLASS, 1.0)
	stone.add_box(Vector3(42.0, 6.0, 28.0), Vector3(cx, 158.0, z + 36.0), 0.0, C_STONE_WARM, 1.0)
	neon.add_box(Vector3(42.5, 2.2, 1.4), Vector3(cx, 155.0, z + 23.0), 0.0, NEON_WARM)
	for sx in [-1.0, 1.0]:
		neon.add_box(Vector3(1.5, 126.0, 1.5), Vector3(cx + sx * 20.0, 95.0, z + 23.0), 0.0,
			NEON_WARM if sx < 0.0 else NEON_COOL)
	for i in 4:
		metal.add_box(Vector3(6.0, 3.0, 6.0), Vector3(cx - 40.0 + float(i) * 26.0, 41.0, z + 28.0), 0.0, C_STEEL)
	neon.add_box(Vector3(120.0, 1.4, 1.0), Vector3(cx, 39.6, z + 2.0), 0.0, NEON_WARM)
	neon.add_box(Vector3(120.0, 1.4, 1.0), Vector3(cx, 39.6, z + 40.0), 0.0, NEON_COOL)
	neon.add_box(Vector3(62.0, 0.8, 12.0), Vector3(cx, 39.4, z + 20.0), 0.0, NEON_TEAL)


# ------------------------------------------------------------------ 5 curved canal mall
static func _curved_mall(geos: Dictionary, parts: Array, cx: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_b")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	con.add_box(Vector3(178.0, 5.0, 46.0), Vector3(cx, 2.5, z + 23.0), 0.0, C_STONE, 1.0)
	# Seven segments bow the front toward the water while the back stays clear
	# of the traffic corridor.
	for i in 7:
		var t := (float(i) - 3.0) / 3.0
		var sx: float = cx + t * 24.0
		var sz: float = z + 22.0 + (1.0 - t * t) * 9.0
		var yaw := -t * 0.16
		stone.add_box(Vector3(27.0, 34.0, 38.0), Vector3(sx, 20.0, sz), yaw, C_STONE_WARM, 1.0)
		glass.add_box(Vector3(26.0, 32.0, 38.6), Vector3(sx, 19.0, sz), yaw, C_GLASS, 1.0)
		roof.add_box(Vector3(28.0, 1.0, 40.0), Vector3(sx, 37.0, sz), yaw, C_STEEL)
		var nc: Color = [NEON_COOL, NEON_WARM, NEON_VIOLET, NEON_TEAL][i % 4]
		neon.add_box(Vector3(26.0, 2.4, 1.8), Vector3(sx, 34.0, sz - 19.5 * cos(yaw)), yaw, nc)
		# Rooftop railing and a small light mast.
		metal.add_box(Vector3(26.0, 0.8, 0.5), Vector3(sx, 38.0, sz - 19.0 * cos(yaw)), yaw, C_STEEL)
		if i % 2 == 0:
			metal.add_box(Vector3(0.4, 7.0, 0.4), Vector3(sx, 41.5, sz - 17.0), yaw, C_STEEL)
			neon.add_box(Vector3(1.2, 0.8, 1.2), Vector3(sx, 45.0, sz - 17.0), yaw, NEON_COOL)
	# Twisted office tower anchors the curved mall and varies the skyline.
	for i in 9:
		var ty := 44.0 + float(i) * 13.0
		var yaw2 := float(i) * 0.11
		var tw := 30.0 - float(i) * 0.7
		glass.add_box(Vector3(tw, 14.0, tw * 0.92), Vector3(cx + 68.0, ty, z + 20.0), yaw2, C_GLASS, 1.0)
		if i % 2 == 0:
			neon.add_box(Vector3(tw + 1.0, 0.8, 1.0), Vector3(cx + 68.0, ty + 7.0, z + 20.0 - tw * 0.46), yaw2,
				NEON_PINK if i % 4 == 0 else NEON_COOL)
	stone.add_box(Vector3(28.0, 6.0, 26.0), Vector3(cx + 68.0, 162.0, z + 20.0), 0.4, C_STONE_WARM, 1.0)
	neon.add_box(Vector3(28.0, 2.0, 1.4), Vector3(cx + 68.0, 159.0, z + 6.0), 0.4, NEON_PINK)
	# Continuous glass entrance ribbon under the curve.
	glass.add_box(Vector3(150.0, 9.0, 1.0), Vector3(cx, 8.0, z - 0.2), 0.0, C_GLASS, 1.0)
	for i in 9:
		neon.add_box(Vector3(1.0, 9.0, 1.0), Vector3(cx - 70.0 + float(i) * 17.5, 8.0, z - 0.8), 0.0,
			NEON_WARM if i % 2 == 0 else NEON_COOL)
	neon.add_box(Vector3(160.0, 0.8, 0.9), Vector3(cx, 5.5, z - 1.0), 0.0, NEON_COOL)


# ------------------------------------------------------------------ waterfront
static func _quay(geos: Dictionary) -> void:
	var con := _geo(geos, "concrete")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var stone := _geo(geos, "facade_a")
	con.add_box(Vector3(1700.0, 9.0, 7.0), Vector3(0.0, 1.5, QUAY_Z + 3.0), 0.0, C_STONE, 1.0)
	stone.add_box(Vector3(1700.0, 1.1, 10.0), Vector3(0.0, 6.6, QUAY_Z + 3.0), 0.0, C_STONE_WARM, 1.0)
	neon.add_box(Vector3(1690.0, 2.2, 1.2), Vector3(0.0, 5.6, QUAY_Z - 0.55), 0.0, NEON_COOL)
	neon.add_box(Vector3(1690.0, 0.5, 1.4), Vector3(0.0, 9.2, QUAY_Z - 0.55), 0.0, NEON_VIOLET)
	for i in 23:
		var x := -800.0 + float(i) * 72.0
		metal.add_box(Vector3(0.35, 7.0, 0.35), Vector3(x, 10.5, QUAY_Z + 2.2), 0.0, C_STEEL)
		neon.add_box(Vector3(1.2, 0.5, 1.2), Vector3(x, 14.2, QUAY_Z + 2.2), 0.0,
			NEON_WARM if i % 2 == 0 else NEON_COOL)
	for gx in [-780.0, 780.0]:
		stone.add_box(Vector3(16.0, 62.0, 16.0), Vector3(gx, 31.0, BANK_Z + 10.0), 0.0, C_STONE, 1.0)
		neon.add_box(Vector3(0.9, 56.0, 0.9), Vector3(gx - 8.5, 30.0, BANK_Z + 1.5), 0.0, NEON_VIOLET)
		neon.add_box(Vector3(0.9, 56.0, 0.9), Vector3(gx + 8.5, 30.0, BANK_Z + 1.5), 0.0, NEON_COOL)
		neon.add_box(Vector3(18.0, 0.9, 0.9), Vector3(gx, 61.0, BANK_Z + 1.5), 0.0, NEON_PINK)


# ------------------------------------------------------------------ plaza fronts
static func _plaza_fronts(geos: Dictionary) -> void:
	# The promenade side of each mall needs its own entrances / light bands so
	# the row is connected to the plaza instead of showing five dark backs.
	var glass := _geo(geos, "facade_glass")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var faces := [
		{"x": XS[0], "w": 186.0, "z": BANK_Z + 44.0, "c": NEON_COOL},
		{"x": XS[1], "w": 160.0, "z": BANK_Z + 40.0, "c": NEON_WARM},
		{"x": XS[2], "w": 152.0, "z": BANK_Z + 42.0, "c": NEON_VIOLET},
		{"x": XS[3], "w": 130.0, "z": BANK_Z + 40.0, "c": NEON_WARM},
		{"x": XS[4], "w": 172.0, "z": BANK_Z + 44.0, "c": NEON_PINK},
	]
	for f in faces:
		var fx: float = f["x"]
		var fw: float = f["w"]
		var fz: float = f["z"]
		var fc: Color = f["c"]
		glass.add_box(Vector3(fw * 0.62, 7.0, 1.0), Vector3(fx, 6.0, fz + 0.6), 0.0, C_GLASS, 1.0)
		metal.add_box(Vector3(fw * 0.62 + 2.0, 1.0, 2.2), Vector3(fx, 10.0, fz + 1.4), 0.0, C_STEEL)
		neon.add_box(Vector3(fw * 0.62, 0.8, 0.8), Vector3(fx, 10.6, fz + 2.2), 0.0, fc)
		neon.add_box(Vector3(fw, 1.6, 1.0), Vector3(fx, 12.5, fz + 0.4), 0.0, fc)
		for sx in [-1.0, 1.0]:
			neon.add_box(Vector3(1.5, 30.0, 1.5), Vector3(fx + sx * fw * 0.48, 15.0, fz + 0.4), 0.0, fc)


# ------------------------------------------------------------------ bund skybridges
static func _bund_bridges(geos: Dictionary) -> void:
	# The upper city is a connected district, not five unrelated pods: a
	# continuous chain of glazed skybridges links the five malls along the
	# promenade, and two branches climb back into the tower blocks.
	var con := _geo(geos, "concrete")
	var glass := _geo(geos, "facade_glass")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var links := [
		{"x0": -541.0, "x1": -407.0, "y": 18.0, "w": 8.0, "c": NEON_COOL},
		{"x0": -233.0, "x1": -80.0, "y": 24.0, "w": 7.0, "c": NEON_WARM},
		{"x0": 80.0, "x1": 251.0, "y": 20.0, "w": 9.0, "c": NEON_VIOLET},
		{"x0": 389.0, "x1": 551.0, "y": 26.0, "w": 8.0, "c": NEON_PINK},
	]
	for l in links:
		var x0: float = l["x0"]
		var x1: float = l["x1"]
		var y: float = l["y"]
		var w: float = l["w"]
		var c: Color = l["c"]
		var length := x1 - x0
		var mid := Vector3((x0 + x1) * 0.5, y, BANK_Z + 22.0)
		con.add_box(Vector3(length, 1.6, w), mid, 0.0, C_STONE, 1.0)
		glass.add_box(Vector3(length, 3.4, w - 1.2), mid + Vector3(0, 2.0, 0), 0.0, C_GLASS, 1.0)
		metal.add_box(Vector3(length + 2.0, 0.8, 1.0), mid + Vector3(0, 4.0, w * 0.5), 0.0, C_STEEL)
		metal.add_box(Vector3(length + 2.0, 0.8, 1.0), mid + Vector3(0, 4.0, -w * 0.5), 0.0, C_STEEL)
		neon.add_box(Vector3(length, 0.8, 0.7), mid + Vector3(0, 1.0, w * 0.5 + 0.3), 0.0, c)
		neon.add_box(Vector3(length, 0.8, 0.7), mid + Vector3(0, 1.0, -w * 0.5 - 0.3), 0.0, c)
		# Support pylons, kept slim so the water/reflection stays visible.
		var n := maxi(2, int(length / 55.0))
		for k in range(1, n):
			var px := x0 + length * float(k) / float(n)
			con.add_box(Vector3(4.0, y + 1.0, 4.0), Vector3(px, (y + 1.0) * 0.5, BANK_Z + 22.0), 0.0, C_STONE, 1.0)
			neon.add_box(Vector3(0.6, y + 0.6, 0.6), Vector3(px + 2.1, (y + 1.0) * 0.5, BANK_Z + 22.0), 0.0, NEON_COOL)
	# Ground-level promenade between the malls and the tower line.  This is a
	# real plaza (lit paving, kiosks, lamps) so the view across the water never
	# hits an empty roof shelf.
	var ground := _geo(geos, "ground_wet")
	ground.add_box(Vector3(1640.0, 0.35, 92.0), Vector3(0.0, 0.18, BANK_Z + 88.0), 0.0, Color(0.55, 0.58, 0.62), 1.0)
	for i in 11:
		var gx := -780.0 + float(i) * 156.0
		neon.add_box(Vector3(140.0, 0.35, 0.45), Vector3(gx, 0.55, BANK_Z + 44.0), 0.0, NEON_COOL)
		neon.add_box(Vector3(140.0, 0.35, 0.45), Vector3(gx, 0.55, BANK_Z + 126.0), 0.0, NEON_WARM)
		for k in 4:
			var km := Vector3(gx - 60.0 + float(k) * 40.0, 0.0, BANK_Z + 48.0 + float((i + k) % 3) * 28.0)
			metal.add_box(Vector3(6.0, 4.0, 5.0), km + Vector3(0, 2.0, 0), 0.0, C_STEEL)
			neon.add_box(Vector3(6.4, 1.2, 0.5), km + Vector3(0, 4.3, 2.6), 0.0, NEON_WARM if k % 2 == 0 else NEON_COOL)
	# Continuous city-side promenade at the seam (z=3090): a chain of lit
	# walkways connects the mall row to the tower blocks and hides the height
	# step instead of leaving a dark band.
	for k in 7:
		var px0: float = -780.0 + float(k) * 222.0
		var px1: float = px0 + 210.0
		var py: float = 30.0 + float(k % 3) * 6.0
		var pw: float = 7.0 + float(k % 2) * 2.0
		var pc: Color = [NEON_COOL, NEON_WARM, NEON_VIOLET, NEON_PINK][k % 4]
		var pmid := Vector3((px0 + px1) * 0.5, py, BANK_Z + 84.0)
		con.add_box(Vector3(px1 - px0, 1.8, pw), pmid, 0.0, C_STONE, 1.0)
		glass.add_box(Vector3(px1 - px0, 3.2, pw - 1.2), pmid + Vector3(0, 2.0, 0), 0.0, C_GLASS, 1.0)
		neon.add_box(Vector3(px1 - px0, 1.0, 0.6), pmid + Vector3(0, 1.0, pw * 0.5 + 0.2), 0.0, pc)
		neon.add_box(Vector3(px1 - px0, 1.0, 0.6), pmid + Vector3(0, 1.0, -pw * 0.5 - 0.2), 0.0, pc)
		for sx in [px0 + 30.0, px1 - 30.0]:
			con.add_box(Vector3(4.0, py + 1.0, 4.0), Vector3(sx, (py + 1.0) * 0.5, BANK_Z + 84.0), 0.0, C_STONE, 1.0)
	# High skybridges above the traffic loop: these cross the vertical sky gap
	# between the mall rooflines and the towers behind, so the two scales are
	# tied together instead of reading as two separate cities.
	var high_defs := [
		{"x": XS[0] + 40.0, "y": 74.0, "w": 6.0, "c": NEON_COOL},
		{"x": XS[1] + 10.0, "y": 82.0, "w": 7.0, "c": NEON_WARM},
		{"x": XS[2], "y": 78.0, "w": 9.0, "c": NEON_VIOLET},
		{"x": XS[3] - 20.0, "y": 86.0, "w": 6.0, "c": NEON_PINK},
		{"x": XS[4] + 30.0, "y": 76.0, "w": 7.0, "c": NEON_TEAL},
	]
	for hd in high_defs:
		var hx: float = hd["x"]
		var hy: float = hd["y"]
		var hw: float = hd["w"]
		var hc: Color = hd["c"]
		var hz0 := BANK_Z + 34.0
		var hz1 := 3144.0
		var hlen := hz1 - hz0
		var hmid := Vector3(hx, hy, (hz0 + hz1) * 0.5)
		con.add_box(Vector3(hw, 1.6, hlen), hmid, 0.0, C_STONE, 1.0)
		glass.add_box(Vector3(hw - 1.2, 3.4, hlen), hmid + Vector3(0, 2.2, 0), 0.0, C_GLASS, 1.0)
		neon.add_box(Vector3(0.8, 0.9, hlen), hmid + Vector3(hw * 0.5, 1.0, 0), 0.0, hc)
		neon.add_box(Vector3(0.8, 0.9, hlen), hmid + Vector3(-hw * 0.5, 1.0, 0), 0.0, hc)
		con.add_box(Vector3(8.0, hy, 8.0), Vector3(hx, hy * 0.5, hz1 - 4.0), 0.0, C_STONE, 1.0)
	# Branches from the promenade into the tower wall behind (z=3144),
	# varied heights/widths so the connection reads as a real network.
	var branch_defs := [
		{"x": XS[0] + 20.0, "y": 26.0, "w": 7.0},
		{"x": XS[1] + 40.0, "y": 38.0, "w": 6.0},
		{"x": XS[2] - 30.0, "y": 30.0, "w": 9.0},
		{"x": XS[3] + 30.0, "y": 44.0, "w": 7.0},
		{"x": XS[4] - 20.0, "y": 34.0, "w": 6.0},
	]
	for bd in branch_defs:
		var bx: float = bd["x"]
		var by: float = bd["y"]
		var bw: float = bd["w"]
		var bz0 := BANK_Z + 40.0
		var bz1 := 3144.0
		var blen := bz1 - bz0
		var bmid := Vector3(bx, by, (bz0 + bz1) * 0.5)
		con.add_box(Vector3(bw, 1.6, blen), bmid, 0.0, C_STONE, 1.0)
		glass.add_box(Vector3(bw - 1.4, 3.0, blen), bmid + Vector3(0, 2.0, 0), 0.0, C_GLASS, 1.0)
		neon.add_box(Vector3(0.7, 0.8, blen), bmid + Vector3(bw * 0.5, 1.0, 0), 0.0, NEON_WARM)
		neon.add_box(Vector3(0.7, 0.8, blen), bmid + Vector3(-bw * 0.5, 1.0, 0), 0.0, NEON_COOL)
		con.add_box(Vector3(9.0, by + 2.0, 9.0), Vector3(bx, (by + 2.0) * 0.5, bz1 - 3.0), 0.0, C_STONE, 1.0)


# ------------------------------------------------------------------ signs
static func _signs(root: Node3D) -> void:
	# Batched glowing cyber-billboard screens + Riverfront Monumental Aethel Corporate Logo.
	var batch := ScreenBatch.new()
	# Hero landmark #1: Aethel Global Headquarters across the river (XS[2] = 0.0).
	batch.add_panel(
		"corp_riverfront",
		Vector3(XS[2], 76.0 * V_SCALE, BANK_Z - 0.5) * U,
		Vector2(118.0, 44.0 * V_SCALE) * U,
		Vector3(0, 0, -1),
		3.15,
		false
	)
	var screens := [
		# Hero waterfront crowns (vertical cyberpunk portraits & WANTED alerts)
		{"x": XS[0] - 78.0, "y": 112.0, "z": BANK_Z + 7.5, "size": Vector2(26.0, 62.0), "key": "portrait_01"},
		{"x": XS[0] + 78.0, "y": 112.0, "z": BANK_Z + 7.5, "size": Vector2(26.0, 62.0), "key": "wanted_01"},
		{"x": XS[1] + 58.0, "y": 106.0, "z": BANK_Z + 4.0, "size": Vector2(36.0, 56.0), "key": "portrait_02"},
		{"x": XS[2] - 55.0, "y": 130.0, "z": BANK_Z + 3.5, "size": Vector2(34.0, 62.0), "key": "portrait_03"},
		{"x": XS[2] + 55.0, "y": 130.0, "z": BANK_Z + 3.5, "size": Vector2(34.0, 62.0), "key": "wanted_01"},
		{"x": XS[3], "y": 108.0, "z": BANK_Z - 1.2, "size": Vector2(44.0, 58.0), "key": "portrait_01"},
		{"x": XS[4] + 68.0, "y": 108.0, "z": BANK_Z + 2.0, "size": Vector2(28.0, 64.0), "key": "portrait_02"},
		# Wide retail promenade media banners
		{"x": XS[0], "y": 29.0, "z": BANK_Z - 0.4, "size": Vector2(96.0, 26.0), "key": "ad_wide_01"},
		{"x": XS[1], "y": 46.0, "z": BANK_Z - 0.8, "size": Vector2(106.0, 26.0), "key": "ad_wide_02"},
		{"x": XS[2] - 55.0, "y": 28.0, "z": BANK_Z - 0.4, "size": Vector2(60.0, 24.0), "key": "ad_wide_02"},
		{"x": XS[2] + 55.0, "y": 28.0, "z": BANK_Z - 0.4, "size": Vector2(60.0, 24.0), "key": "ad_wide_01"},
		{"x": XS[3], "y": 24.0, "z": BANK_Z - 0.6, "size": Vector2(72.0, 24.0), "key": "ad_wide_01"},
		{"x": XS[3] - 62.0, "y": 38.0, "z": BANK_Z - 0.4, "size": Vector2(16.0, 34.0), "key": "wanted_01"},
		{"x": XS[4], "y": 28.0, "z": BANK_Z - 1.2, "size": Vector2(98.0, 26.0), "key": "ad_wide_02"},
	]
	for sc in screens:
		var sz: Vector2 = sc["size"]
		batch.add_panel(
			String(sc["key"]),
			Vector3(float(sc["x"]), float(sc["y"]) * V_SCALE, float(sc["z"])) * U,
			Vector2(sz.x, sz.y * V_SCALE) * U,
			Vector3(0, 0, -1),
			2.75,
			false
		)
	batch.commit(root, "LandmarkMegaScreens")
