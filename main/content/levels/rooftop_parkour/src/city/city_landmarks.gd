extends RefCounted
## V5 Upper-city riverfront landmarks — Twin-Star Bay Bund Commercial & Cultural Row.
##
## Five monumental riverfront complexes at z = 3006 m (Atrium Vault Galleria,
## Bio-Terraced Promenade Mall, Bridged Aethel Global HQ & Opera-Shell Wings,
## Champagne-Ribbed Dome Department Store, Helical Canal Galleria) connected by
## multi-level sapphire skybridges, quay colonnades, L-corner wrap screens, and
## monumental high-res corporate/luxury media curtains.

const U := 1.0 / 0.547
const IDENTITY := Transform3D.IDENTITY
const Merge = preload("res://rooftop_parkour/src/city/city_merge.gd")
const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")
const ScreenBatch = preload("res://rooftop_parkour/src/city/screen_batch.gd")

const BANK_Z := 3006.0
const QUAY_Z := 3001.0
const XS := [-640.0, -320.0, 0.0, 320.0, 640.0]
const V_SCALE := 1.4

# Physical PBR colors (no dark albedo crushing; unlit surfaces have EMISSION = 0!)
const C_STONE := Color(0.74, 0.76, 0.84)
const C_STONE_WARM := Color(0.84, 0.80, 0.73)
const C_STEEL := Color(0.82, 0.78, 0.69) # Champagne-titanium anodized silver
const C_GLASS := Color(0.58, 0.82, 1.00) # Deep-sea sapphire coated glass

const NEON_WARM := Color(1.00, 0.76, 0.34)   # Champagne Gold
const NEON_COOL := Color(0.14, 0.86, 1.00)   # Ice Cyan
const NEON_PINK := Color(1.00, 0.24, 0.66)   # Cyber Magenta
const NEON_VIOLET := Color(0.36, 0.54, 1.00) # Electric Sapphire
const NEON_TEAL := Color(0.12, 0.95, 0.78)   # Bioluminescent Emerald-Teal


static func _sc(c: Color, sa: float) -> Color:
	return Color(c.r, c.g, c.b, sa)


static func build(material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "UpperRiverLandmarks"
	var geos := {}
	var extra_parts: Array = []

	_atrium_mall(geos, extra_parts, XS[0], 0.17)
	_terraced_mall(geos, extra_parts, XS[1], 0.34)
	_twin_mall(geos, extra_parts, XS[2], 0.52)
	_dome_store(geos, extra_parts, XS[3], 0.71)
	_curved_mall(geos, extra_parts, XS[4], 0.88)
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


static func _dome(parts: Array, radius: float, height: float, pos_m: Vector3, mat: String, seed := 0.71) -> void:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = height
	sm.radial_segments = 32
	sm.rings = 16
	sm.is_hemisphere = true
	parts.append({"mesh": sm, "xf": Transform3D(Basis.IDENTITY, pos_m), "mat": mat, "_seed": seed})


static func _barrel(parts: Array, radius: float, length: float, pos_m: Vector3, mat: String, seed := 0.17) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 28
	cm.rings = 1
	parts.append({"mesh": cm, "xf": Transform3D(Basis(Vector3.BACK, PI * 0.5), pos_m), "mat": mat, "_seed": seed})


# ------------------------------------------------------------------ 1 atrium vault galleria
static func _atrium_mall(geos: Dictionary, parts: Array, cx: float, sa: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_a")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var cs := _sc(C_STONE, sa)
	var csw := _sc(C_STONE_WARM, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)

	con.add_box(Vector3(198.0, 6.0, 44.0), Vector3(cx, 3.0, z + 22.0), 0.0, cs, 1.0)
	stone.add_box(Vector3(194.0, 8.0, 40.0), Vector3(cx, 7.0, z + 22.0), 0.0, csw, 1.0)
	for sx in [-1.0, 1.0]:
		var ax: float = cx + float(sx) * 78.0
		stone.add_box(Vector3(34.0, 34.0, 40.0), Vector3(ax, 25.0, z + 22.0), 0.0, cs, 1.0)
		glass.add_box(Vector3(30.0, 31.0, 40.8), Vector3(ax, 27.0, z + 22.0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(36.0, 2.2, 42.0), Vector3(ax, 43.0, z + 22.0), 0.0, cst)
		neon.add_box(Vector3(36.0, 1.8, 1.4), Vector3(ax, 42.0, z - 0.8), 0.0, _sc(NEON_COOL, sa))
		neon.add_box(Vector3(1.6, 34.0, 1.6), Vector3(ax - 18.0, 25.0, z - 1.0), 0.0, _sc(NEON_WARM, sa))
		neon.add_box(Vector3(1.6, 34.0, 1.6), Vector3(ax + 18.0, 25.0, z - 1.0), 0.0, _sc(NEON_COOL, sa))
	glass.add_box(Vector3(128.0, 32.0, 40.0), Vector3(cx, 29.0, z + 22.0), 0.0, cgl, 1.0)
	neon.add_box(Vector3(128.0, 1.4, 1.2), Vector3(cx, 24.0, z + 1.4), 0.0, _sc(NEON_WARM, sa))
	neon.add_box(Vector3(128.0, 1.4, 1.2), Vector3(cx, 34.0, z + 1.4), 0.0, _sc(NEON_COOL, sa))

	# Grand sapphire barrel-vault atrium hall + 7 champagne-silver structural arch ribs!
	glass.add_box(Vector3(54.0, 40.0, 40.8), Vector3(cx, 28.0, z + 22.0), 0.0, cgl, 1.0)
	_barrel(parts, 21.5, 54.0, Vector3(cx, 48.0, z + 22.0), "facade_glass", sa)
	for ri in 7:
		var rx := cx - 25.5 + float(ri) * 8.5
		for seg in 7:
			var a0 := PI * float(seg) / 7.0
			var a1 := PI * float(seg + 1) / 7.0
			var am := (a0 + a1) * 0.5
			var rad_r := 22.2
			var rz := z + 22.0 - cos(am) * rad_r
			var ry := 48.0 + sin(am) * rad_r * 0.85
			metal.add_box(Vector3(1.1, 1.2, 6.8), Vector3(rx, ry, rz), 0.0, cst)
		if ri % 2 == 0:
			neon.add_box(Vector3(0.55, 0.7, 16.0), Vector3(rx, 67.2, z + 22.0), 0.0, _sc(NEON_TEAL if ri == 3 else NEON_COOL, sa))
	metal.add_box(Vector3(56.0, 1.4, 1.4), Vector3(cx, 47.0, z + 1.2), 0.0, cst)
	metal.add_box(Vector3(56.0, 1.4, 1.4), Vector3(cx, 47.0, z + 42.8), 0.0, cst)
	neon.add_box(Vector3(56.0, 1.1, 1.0), Vector3(cx, 48.4, z + 1.0), 0.0, _sc(NEON_PINK, sa))
	neon.add_box(Vector3(56.0, 1.1, 1.0), Vector3(cx, 48.4, z + 43.0), 0.0, _sc(NEON_COOL, sa))

	for sx in [-1.0, 1.0]:
		var ex: float = cx + float(sx) * 48.0
		metal.add_box(Vector3(34.0, 1.0, 8.0), Vector3(ex, 12.0, z - 2.0), 0.0, cst)
		neon.add_box(Vector3(34.0, 0.55, 0.8), Vector3(ex, 12.6, z - 5.9), 0.0, _sc(NEON_WARM, sa))
		glass.add_box(Vector3(20.0, 10.0, 1.0), Vector3(ex, 6.3, z - 0.4), 0.0, cgl, 1.0)

	# Twin chamfered/stepped sapphire anchor towers rising from the galleria
	for sx in [-1.0, 1.0]:
		var tx: float = cx + float(sx) * 78.0
		glass.add_box(Vector3(28.0, 92.0, 28.0), Vector3(tx, 89.0, z + 22.0), 0.0, cgl, 1.0)
		glass.add_box(Vector3(23.0, 56.0, 23.0), Vector3(tx, 163.0, z + 22.0), PI * 0.25, cgl, 1.0)
		metal.add_box(Vector3(30.0, 2.2, 30.0), Vector3(tx, 135.0, z + 22.0), 0.0, cst)
		neon.add_box(Vector3(30.5, 1.4, 30.5), Vector3(tx, 136.5, z + 22.0), 0.0, _sc(NEON_WARM, sa))
		neon.add_box(Vector3(24.5, 1.6, 24.5), Vector3(tx, 191.0, z + 22.0), PI * 0.25, _sc(NEON_COOL, sa))
		metal.add_cylinder(0.8, 28.0, 8, Vector3(tx, 192.0, z + 22.0), cst)
		neon.add_box(Vector3(1.5, 138.0, 1.5), Vector3(tx - 14.2, 112.0, z + 8.2), 0.0, _sc(NEON_WARM, sa))
		neon.add_box(Vector3(1.5, 138.0, 1.5), Vector3(tx + 14.2, 112.0, z + 8.2), 0.0, _sc(NEON_COOL, sa))

	roof.add_box(Vector3(120.0, 1.0, 34.0), Vector3(cx, 46.2, z + 22.0), 0.0, cst)
	neon.add_box(Vector3(190.0, 1.0, 0.9), Vector3(cx, 9.5, z - 0.6), 0.0, _sc(NEON_COOL, sa))
	neon.add_box(Vector3(150.0, 1.5, 1.2), Vector3(cx, 47.2, z + 2.0), 0.0, _sc(NEON_COOL, sa))


# ------------------------------------------------------------------ 2 bio-terraced promenade mall
static func _terraced_mall(geos: Dictionary, _parts: Array, cx: float, sa: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_b")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var cs := _sc(C_STONE, sa)
	var csw := _sc(C_STONE_WARM, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)

	con.add_box(Vector3(174.0, 5.0, 44.0), Vector3(cx, 2.5, z + 21.0), 0.0, cs, 1.0)
	for i in 4:
		var w := 168.0 - float(i) * 24.0
		var d := 40.0 - float(i) * 3.0
		var h := 11.5
		var y := 5.0 + float(i) * h
		stone.add_box(Vector3(w, h, d), Vector3(cx, y + h * 0.5, z + 20.0), 0.0,
			csw if i % 2 == 0 else cs, 1.0)
		glass.add_box(Vector3(w - 6.0, h * 0.80, d + 0.6), Vector3(cx, y + h * 0.5, z + 20.0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(w + 2.4, 1.1, d + 2.4), Vector3(cx, y + h, z + 20.0), 0.0, cst)
		neon.add_box(Vector3(w + 1.4, 1.5, 1.4), Vector3(cx, y + h - 0.6, z + 20.0 - d * 0.5 - 0.6), 0.0,
			_sc(NEON_TEAL if i % 2 == 1 else NEON_WARM, sa))
		# Bioluminescent sky-garden planter ribbon along each terrace deck!
		for k in 7:
			var px := cx - w * 0.42 + float(k) * (w * 0.84 / 6.0)
			metal.add_box(Vector3(4.6, 1.4, 2.6), Vector3(px, y + h + 0.8, z + 20.0 - d * 0.5 + 2.2), 0.0, cst)
			neon.add_box(Vector3(3.8, 0.55, 1.8), Vector3(px, y + h + 1.6, z + 20.0 - d * 0.5 + 2.2), 0.0, _sc(NEON_TEAL, sa))

	# Cylindrical bio-garden eco-tower rising on the east flank!
	var tx := cx + 68.0
	var tz := z + 19.0
	for s in 3:
		var y0 := 50.0 + float(s) * 42.0
		glass.add_cylinder(15.5 - float(s) * 0.8, 35.5, 16, Vector3(tx, y0, tz), cgl)
		if s < 2:
			neon.add_cylinder(13.2, 6.2, 14, Vector3(tx, y0 + 35.5, tz), _sc(NEON_TEAL, sa))
			metal.add_cylinder(16.2, 1.0, 16, Vector3(tx, y0 + 35.5, tz), cst)
	metal.add_cylinder(14.5, 2.2, 16, Vector3(tx, 170.0, tz), cst)
	neon.add_cylinder(14.8, 1.1, 16, Vector3(tx, 171.2, tz), _sc(NEON_COOL, sa))
	metal.add_cylinder(0.7, 26.0, 8, Vector3(tx, 172.0, tz), cst)

	roof.add_box(Vector3(104.0, 0.8, 34.0), Vector3(cx, 51.0, z + 20.0), 0.0, cst)
	neon.add_box(Vector3(100.0, 1.4, 1.0), Vector3(cx, 51.8, z + 3.5), 0.0, _sc(NEON_WARM, sa))
	neon.add_box(Vector3(174.0, 1.0, 0.9), Vector3(cx, 6.2, z - 0.6), 0.0, _sc(NEON_COOL, sa))


# ------------------------------------------------------------------ 3 bridged Aethel HQ + opera-shell wings
static func _twin_mall(geos: Dictionary, _parts: Array, cx: float, sa: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_a")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var cs := _sc(C_STONE, sa)
	var csw := _sc(C_STONE_WARM, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)

	con.add_box(Vector3(168.0, 5.0, 46.0), Vector3(cx, 2.5, z + 22.0), 0.0, cs, 1.0)
	for sx in [-1.0, 1.0]:
		var bx: float = cx + float(sx) * 56.0
		stone.add_box(Vector3(76.0, 44.0, 42.0), Vector3(bx, 27.0, z + 22.0), 0.0, csw, 1.0)
		glass.add_box(Vector3(70.0, 42.0, 42.6), Vector3(bx, 26.0, z + 22.0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(78.0, 1.6, 44.0), Vector3(bx, 49.0, z + 22.0), 0.0, cst)
		neon.add_box(Vector3(78.0, 2.0, 1.6), Vector3(bx, 47.0, z - 0.8), 0.0, _sc(NEON_COOL if float(sx) < 0.0 else NEON_PINK, sa))
		# Sculptural Opera-Shell sweeping sail ribs rising from podium corners!
		for sh_i in 4:
			var sy_s := 52.0 + float(sh_i) * 5.2
			var sw_s := 26.0 - float(sh_i) * 4.2
			var yaw_s := float(sx) * (0.14 + float(sh_i) * 0.08)
			glass.add_box(Vector3(sw_s, 5.8, 18.0 - float(sh_i) * 2.2), Vector3(bx + float(sx) * 22.0, sy_s, z + 8.0), yaw_s, cgl, 1.0)
			metal.add_box(Vector3(sw_s + 1.2, 0.7, 1.2), Vector3(bx + float(sx) * 22.0, sy_s + 2.8, z - 0.5), yaw_s, cst)
		# Twin flanking towers with champagne diagrid collars
		glass.add_box(Vector3(44.0, 134.0, 34.0), Vector3(bx, 116.0, z + 22.0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(46.0, 3.0, 36.0), Vector3(bx, 184.0, z + 22.0), 0.0, cst)
		neon.add_box(Vector3(46.8, 1.8, 36.8), Vector3(bx, 181.5, z + 22.0), 0.0, _sc(NEON_COOL if float(sx) < 0.0 else NEON_PINK, sa))
		for k in 2:
			neon.add_box(Vector3(1.6, 134.0, 1.6), Vector3(bx - 21.5 + float(k) * 43.0, 116.0, z + 4.8), 0.0,
				_sc(NEON_WARM if k == 0 else NEON_TEAL, sa))

	# Central Aethel Global HQ Focal Portal Spire
	glass.add_box(Vector3(122.0, 74.0, 34.0), Vector3(cx, 78.0, z + 20.0), 0.0, cgl, 1.0)
	metal.add_box(Vector3(124.0, 48.0, 2.0), Vector3(cx, 76.0, z + 1.8), 0.0, cst)
	neon.add_box(Vector3(124.0, 1.8, 1.4), Vector3(cx, 102.0, z + 1.0), 0.0, _sc(NEON_COOL, sa))
	neon.add_box(Vector3(124.0, 1.8, 1.4), Vector3(cx, 50.0, z + 1.0), 0.0, _sc(NEON_WARM, sa))
	# Portal-framed upper spire above the corporate bridge!
	for lx in [-1.0, 1.0]:
		glass.add_box(Vector3(20.0, 96.0, 28.0), Vector3(cx + float(lx) * 21.0, 162.0, z + 22.0), 0.0, cgl, 1.0)
		neon.add_box(Vector3(1.2, 92.0, 28.6), Vector3(cx + float(lx) * 10.6, 162.0, z + 22.0), 0.0, _sc(NEON_COOL, sa))
	glass.add_box(Vector3(64.0, 24.0, 30.0), Vector3(cx, 220.0, z + 22.0), 0.0, cgl, 1.0)
	metal.add_box(Vector3(66.0, 2.4, 32.0), Vector3(cx, 232.5, z + 22.0), 0.0, cst)
	neon.add_box(Vector3(66.8, 1.6, 32.8), Vector3(cx, 230.5, z + 22.0), 0.0, _sc(NEON_WARM, sa))
	metal.add_box(Vector3(3.6, 52.0, 3.6), Vector3(cx, 258.0, z + 22.0), 0.0, cst)
	neon.add_box(Vector3(1.8, 50.0, 1.8), Vector3(cx, 258.0, z + 19.8), 0.0, _sc(NEON_COOL, sa))

	glass.add_box(Vector3(34.0, 30.0, 36.0), Vector3(cx, 20.0, z + 22.0), 0.0, cgl, 1.0)
	roof.add_box(Vector3(36.0, 1.0, 38.0), Vector3(cx, 36.0, z + 22.0), 0.0, cst)
	for i in 3:
		var by := 10.0 + float(i) * 12.0
		glass.add_box(Vector3(34.0, 5.0, 9.0), Vector3(cx, by, z + 22.0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(36.0, 0.8, 10.0), Vector3(cx, by + 3.0, z + 22.0), 0.0, cst)
		neon.add_box(Vector3(34.0, 0.7, 0.7), Vector3(cx, by - 2.8, z + 17.2), 0.0,
			_sc(NEON_WARM if i == 0 else (NEON_COOL if i == 1 else NEON_PINK), sa))


# ------------------------------------------------------------------ 4 champagne-ribbed dome department store
static func _dome_store(geos: Dictionary, parts: Array, cx: float, sa: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_a")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var cs := _sc(C_STONE, sa)
	var csw := _sc(C_STONE_WARM, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)

	con.add_box(Vector3(138.0, 6.0, 44.0), Vector3(cx, 3.0, z + 21.0), 0.0, cs, 1.0)
	stone.add_box(Vector3(126.0, 32.0, 38.0), Vector3(cx, 22.0, z + 20.0), 0.0, csw, 1.0)
	stone.add_box(Vector3(20.0, 26.0, 36.0), Vector3(cx - 69.0, 19.0, z + 20.0), 0.0, cs, 1.0)
	stone.add_box(Vector3(20.0, 26.0, 36.0), Vector3(cx + 69.0, 19.0, z + 20.0), 0.0, cs, 1.0)
	for i in 8:
		var x := cx - 49.0 + float(i) * 14.0
		metal.add_cylinder(1.4, 15.0, 10, Vector3(x, 6.0, z + 1.4), cst)
		neon.add_cylinder(1.55, 0.5, 10, Vector3(x, 20.2, z + 1.4), _sc(NEON_WARM, sa))
	glass.add_box(Vector3(104.0, 10.0, 39.0), Vector3(cx, 30.0, z + 20.0), 0.0, cgl, 1.0)
	for yy in [12.0, 22.0, 32.0, 38.5]:
		neon.add_box(Vector3(126.0, 1.4, 1.2), Vector3(cx, float(yy), z + 0.6), 0.0, _sc(NEON_WARM, sa))

	# Grand Sapphire-Glass Dome with Champagne-Silver Meridian Ribs & Equatorial Halo!
	metal.add_cylinder(25.5, 14.0, 24, Vector3(cx, 38.0, z + 20.0), cst)
	glass.add_cylinder(24.8, 12.0, 24, Vector3(cx, 39.0, z + 20.0), cgl)
	neon.add_cylinder(26.0, 1.2, 24, Vector3(cx, 51.5, z + 20.0), _sc(NEON_WARM, sa))
	_dome(parts, 24.2, 24.2, Vector3(cx, 52.0, z + 20.0), "facade_glass", sa)
	for mi_r in 8:
		var yaw_m := float(mi_r) * PI / 8.0
		for seg_m in 5:
			var el := (float(seg_m) + 0.5) * (PI * 0.5 / 5.0)
			var rr_m := 24.6 * cos(el)
			var yy_m := 52.0 + 24.6 * sin(el) * 0.5
			metal.add_box(Vector3(rr_m * 2.0, 1.1, 1.0), Vector3(cx, yy_m, z + 20.0), yaw_m, cst)
	metal.add_cylinder(5.2, 8.5, 16, Vector3(cx, 64.0, z + 20.0), cst)
	neon.add_cylinder(5.5, 1.0, 16, Vector3(cx, 72.0, z + 20.0), _sc(NEON_COOL, sa))
	metal.add_box(Vector3(1.2, 16.0, 1.2), Vector3(cx, 80.5, z + 20.0), 0.0, cst)
	neon.add_box(Vector3(1.6, 1.6, 1.6), Vector3(cx, 89.0, z + 20.0), 0.0, _sc(NEON_COOL, sa))

	roof.add_box(Vector3(128.0, 1.0, 40.0), Vector3(cx, 39.0, z + 20.0), 0.0, cst)

	# Parabolic Sail Spire rising behind the Dome Store!
	for s in 4:
		var t1 := float(s + 1) / 4.0
		var sc_w := lerpf(42.0, 22.0, t1)
		glass.add_box(Vector3(sc_w, 34.0, 24.0 * lerpf(1.0, 0.72, t1)),
			Vector3(cx - 4.0 * t1, 56.0 + float(s) * 34.0, z + 35.0), 0.0, cgl, 1.0)
	metal.add_box(Vector3(2.2, 162.0, 2.4), Vector3(cx + 20.0, 120.0, z + 35.0), 0.0, cst)
	neon.add_box(Vector3(1.2, 158.0, 1.2), Vector3(cx + 21.2, 120.0, z + 23.5), 0.0, _sc(NEON_WARM, sa))
	neon.add_box(Vector3(1.2, 132.0, 1.2), Vector3(cx - 21.0, 106.0, z + 23.5), 0.0, _sc(NEON_COOL, sa))


# ------------------------------------------------------------------ 5 helical canal galleria
static func _curved_mall(geos: Dictionary, _parts: Array, cx: float, sa: float) -> void:
	var z := BANK_Z
	var con := _geo(geos, "concrete")
	var stone := _geo(geos, "facade_b")
	var glass := _geo(geos, "facade_glass")
	var roof := _geo(geos, "roof")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var cs := _sc(C_STONE, sa)
	var csw := _sc(C_STONE_WARM, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)

	con.add_box(Vector3(178.0, 5.0, 46.0), Vector3(cx, 2.5, z + 23.0), 0.0, cs, 1.0)
	for i in 7:
		var t := (float(i) - 3.0) / 3.0
		var sx: float = cx + t * 24.0
		var sz: float = z + 22.0 + (1.0 - t * t) * 9.0
		var yaw := -t * 0.16
		stone.add_box(Vector3(27.0, 35.0, 38.0), Vector3(sx, 20.5, sz), yaw, csw, 1.0)
		glass.add_box(Vector3(26.0, 33.0, 38.6), Vector3(sx, 19.5, sz), yaw, cgl, 1.0)
		metal.add_box(Vector3(28.4, 1.4, 40.4), Vector3(sx, 38.0, sz), yaw, cst)
		roof.add_box(Vector3(27.0, 0.8, 39.0), Vector3(sx, 38.6, sz), yaw, cst)
		var nc := _sc([NEON_COOL, NEON_WARM, NEON_TEAL, NEON_PINK][i % 4], sa)
		neon.add_box(Vector3(26.4, 1.8, 1.4), Vector3(sx, 35.5, sz - 19.5 * cos(yaw)), yaw, nc)
		metal.add_box(Vector3(1.1, 34.0, 1.2), Vector3(sx - 12.8, 20.0, sz - 19.4 * cos(yaw)), yaw, cst)

	# 10-segment Double-Helix Twisted Skyscraper anchoring the east canal bend!
	for i in 10:
		var ty := 44.0 + float(i) * 14.0
		var yaw2 := float(i) * 0.135
		var tw := 32.0 - float(i) * 0.65
		glass.add_box(Vector3(tw, 14.2, tw * 0.90), Vector3(cx + 68.0, ty, z + 21.0), yaw2, cgl, 1.0)
		metal.add_box(Vector3(tw + 1.0, 0.85, tw * 0.90 + 1.0), Vector3(cx + 68.0, ty + 7.1, z + 21.0), yaw2, cst)
		if i % 2 == 0:
			neon.add_box(Vector3(tw + 1.5, 0.95, tw * 0.90 + 1.5), Vector3(cx + 68.0, ty + 7.1, z + 21.0), yaw2,
				_sc(NEON_PINK if i % 4 == 0 else NEON_COOL, sa))
	metal.add_cylinder(0.8, 28.0, 8, Vector3(cx + 68.0, 184.0, z + 21.0), cst)
	neon.add_box(Vector3(1.5, 1.5, 1.5), Vector3(cx + 68.0, 212.0, z + 21.0), 0.0, _sc(NEON_PINK, sa))

	glass.add_box(Vector3(150.0, 9.0, 1.0), Vector3(cx, 8.0, z - 0.2), 0.0, cgl, 1.0)
	for i in 9:
		neon.add_box(Vector3(1.0, 9.0, 1.0), Vector3(cx - 70.0 + float(i) * 17.5, 8.0, z - 0.8), 0.0,
			_sc(NEON_WARM if i % 2 == 0 else NEON_COOL, sa))
	neon.add_box(Vector3(160.0, 0.8, 0.9), Vector3(cx, 5.5, z - 1.0), 0.0, _sc(NEON_COOL, sa))


# ------------------------------------------------------------------ waterfront quay
static func _quay(geos: Dictionary) -> void:
	var con := _geo(geos, "concrete")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var stone := _geo(geos, "facade_a")
	var sa := 0.25
	con.add_box(Vector3(1700.0, 9.0, 7.0), Vector3(0.0, 1.5, QUAY_Z + 3.0), 0.0, _sc(C_STONE, sa), 1.0)
	stone.add_box(Vector3(1700.0, 1.1, 10.0), Vector3(0.0, 6.6, QUAY_Z + 3.0), 0.0, _sc(C_STONE_WARM, sa), 1.0)
	neon.add_box(Vector3(1690.0, 1.8, 1.2), Vector3(0.0, 5.6, QUAY_Z - 0.55), 0.0, _sc(NEON_COOL, sa))
	neon.add_box(Vector3(1690.0, 0.6, 1.4), Vector3(0.0, 9.2, QUAY_Z - 0.55), 0.0, _sc(NEON_WARM, sa))
	for i in 23:
		var x := -800.0 + float(i) * 72.0
		metal.add_box(Vector3(0.45, 7.5, 0.45), Vector3(x, 10.5, QUAY_Z + 2.2), 0.0, _sc(C_STEEL, sa))
		neon.add_box(Vector3(1.4, 0.55, 1.4), Vector3(x, 14.5, QUAY_Z + 2.2), 0.0,
			_sc(NEON_WARM if i % 2 == 0 else NEON_COOL, sa))
	for gx in [-780.0, 738.0]:
		stone.add_box(Vector3(16.0, 64.0, 16.0), Vector3(float(gx), 32.0, BANK_Z + 10.0), 0.0, _sc(C_STONE, sa), 1.0)
		neon.add_box(Vector3(1.0, 58.0, 1.0), Vector3(float(gx) - 8.5, 31.0, BANK_Z + 1.5), 0.0, _sc(NEON_VIOLET, sa))
		neon.add_box(Vector3(1.0, 58.0, 1.0), Vector3(float(gx) + 8.5, 31.0, BANK_Z + 1.5), 0.0, _sc(NEON_COOL, sa))
		neon.add_box(Vector3(18.0, 1.1, 1.1), Vector3(float(gx), 63.0, BANK_Z + 1.5), 0.0, _sc(NEON_PINK, sa))


# ------------------------------------------------------------------ plaza fronts
static func _plaza_fronts(geos: Dictionary) -> void:
	var glass := _geo(geos, "facade_glass")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var sa := 0.45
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
		var fc := _sc(f["c"], sa)
		glass.add_box(Vector3(fw * 0.62, 7.0, 1.0), Vector3(fx, 6.0, fz + 0.6), 0.0, _sc(C_GLASS, sa), 1.0)
		metal.add_box(Vector3(fw * 0.62 + 2.0, 1.0, 2.2), Vector3(fx, 10.0, fz + 1.4), 0.0, _sc(C_STEEL, sa))
		neon.add_box(Vector3(fw * 0.62, 0.8, 0.8), Vector3(fx, 10.6, fz + 2.2), 0.0, fc)
		neon.add_box(Vector3(fw, 1.6, 1.0), Vector3(fx, 12.5, fz + 0.4), 0.0, fc)
		for sx in [-1.0, 1.0]:
			neon.add_box(Vector3(1.5, 30.0, 1.5), Vector3(fx + float(sx) * fw * 0.48, 15.0, fz + 0.4), 0.0, fc)


# ------------------------------------------------------------------ bund skybridges
static func _bund_bridges(geos: Dictionary) -> void:
	var con := _geo(geos, "concrete")
	var glass := _geo(geos, "facade_glass")
	var neon := _geo(geos, "neon")
	var metal := _geo(geos, "metal")
	var sa := 0.62
	var cs := _sc(C_STONE, sa)
	var cst := _sc(C_STEEL, sa)
	var cgl := _sc(C_GLASS, sa)
	var links := [
		{"x0": -541.0, "x1": -407.0, "y": 18.0, "w": 8.0, "c": NEON_COOL},
		{"x0": -233.0, "x1": -80.0, "y": 24.0, "w": 7.5, "c": NEON_WARM},
		{"x0": 80.0, "x1": 251.0, "y": 20.0, "w": 9.0, "c": NEON_TEAL},
		{"x0": 389.0, "x1": 551.0, "y": 26.0, "w": 8.0, "c": NEON_PINK},
	]
	for l in links:
		var x0: float = l["x0"]
		var x1: float = l["x1"]
		var y: float = l["y"]
		var w: float = l["w"]
		var c := _sc(l["c"], sa)
		var length := x1 - x0
		var mid := Vector3((x0 + x1) * 0.5, y, BANK_Z + 22.0)
		metal.add_box(Vector3(length, 1.6, w), mid, 0.0, cst)
		glass.add_box(Vector3(length, 3.6, w - 1.0), mid + Vector3(0, 2.2, 0), 0.0, cgl, 1.0)
		metal.add_box(Vector3(length + 2.0, 0.8, 1.0), mid + Vector3(0, 4.2, w * 0.5), 0.0, cst)
		metal.add_box(Vector3(length + 2.0, 0.8, 1.0), mid + Vector3(0, 4.2, -w * 0.5), 0.0, cst)
		neon.add_box(Vector3(length, 0.85, 0.7), mid + Vector3(0, 0.8, w * 0.5 + 0.3), 0.0, c)
		neon.add_box(Vector3(length, 0.85, 0.7), mid + Vector3(0, 0.8, -w * 0.5 - 0.3), 0.0, c)
		var n := maxi(2, int(length / 55.0))
		for k in range(1, n):
			var px := x0 + length * float(k) / float(n)
			con.add_box(Vector3(4.0, y + 1.0, 4.0), Vector3(px, (y + 1.0) * 0.5, BANK_Z + 22.0), 0.0, cs, 1.0)
			neon.add_box(Vector3(0.7, y + 0.6, 0.7), Vector3(px + 2.1, (y + 1.0) * 0.5, BANK_Z + 22.0), 0.0, _sc(NEON_COOL, sa))

	var ground := _geo(geos, "ground_wet")
	ground.add_box(Vector3(1640.0, 0.35, 92.0), Vector3(0.0, 0.18, BANK_Z + 88.0), 0.0, _sc(Color(0.62, 0.66, 0.72), sa), 1.0)
	for i in 11:
		var gx := -780.0 + float(i) * 156.0
		neon.add_box(Vector3(140.0, 0.35, 0.45), Vector3(gx, 0.55, BANK_Z + 44.0), 0.0, _sc(NEON_COOL, sa))
		neon.add_box(Vector3(140.0, 0.35, 0.45), Vector3(gx, 0.55, BANK_Z + 126.0), 0.0, _sc(NEON_WARM, sa))
		for k in 4:
			var km := Vector3(gx - 60.0 + float(k) * 40.0, 0.0, BANK_Z + 48.0 + float((i + k) % 3) * 28.0)
			metal.add_box(Vector3(6.0, 4.0, 5.0), km + Vector3(0, 2.0, 0), 0.0, cst)
			neon.add_box(Vector3(6.4, 1.2, 0.5), km + Vector3(0, 4.3, 2.6), 0.0, _sc(NEON_WARM if k % 2 == 0 else NEON_COOL, sa))

	# Promenade walkways below hovercar loop (y = 26..36 m, well clear of y = 64 m traffic!)
	for k in 7:
		var px0: float = -780.0 + float(k) * 222.0
		var px1: float = px0 + 210.0
		var py: float = 28.0 + float(k % 3) * 4.5
		var pw: float = 7.0 + float(k % 2) * 2.0
		var pc := _sc([NEON_COOL, NEON_WARM, NEON_TEAL, NEON_PINK][k % 4], sa)
		var pmid := Vector3((px0 + px1) * 0.5, py, BANK_Z + 84.0)
		metal.add_box(Vector3(px1 - px0, 1.8, pw), pmid, 0.0, cst)
		glass.add_box(Vector3(px1 - px0, 3.2, pw - 1.2), pmid + Vector3(0, 2.0, 0), 0.0, cgl, 1.0)
		neon.add_box(Vector3(px1 - px0, 1.0, 0.6), pmid + Vector3(0, 1.0, pw * 0.5 + 0.2), 0.0, pc)
		neon.add_box(Vector3(px1 - px0, 1.0, 0.6), pmid + Vector3(0, 1.0, -pw * 0.5 - 0.2), 0.0, pc)
		for sx in [px0 + 30.0, px1 - 30.0]:
			con.add_box(Vector3(4.0, py + 1.0, 4.0), Vector3(float(sx), (py + 1.0) * 0.5, BANK_Z + 84.0), 0.0, cs, 1.0)

	# High skybridges safely ABOVE hovercar corridor (y = 82..92 m; scaled * 1.4 = 114..128 m >> y = 64 m!)
	var high_defs := [
		{"x": XS[0] + 40.0, "y": 82.0, "w": 6.5, "c": NEON_COOL, "pier": true},
		{"x": XS[1] + 10.0, "y": 88.0, "w": 7.0, "c": NEON_WARM, "pier": true},
		{"x": XS[2], "y": 84.0, "w": 9.0, "c": NEON_TEAL, "pier": true},
		{"x": XS[3] - 20.0, "y": 90.0, "w": 6.5, "c": NEON_PINK, "pier": true},
		{"x": XS[4] + 30.0, "y": 83.0, "w": 7.0, "c": NEON_COOL, "pier": false},
	]
	for hd in high_defs:
		var hx: float = hd["x"]
		var hy: float = hd["y"]
		var hw: float = hd["w"]
		var hc := _sc(hd["c"], sa)
		var hz0 := BANK_Z + 34.0
		var hz1 := 3144.0
		var hlen := hz1 - hz0
		var hmid := Vector3(hx, hy, (hz0 + hz1) * 0.5)
		metal.add_box(Vector3(hw, 1.6, hlen), hmid, 0.0, cst)
		glass.add_box(Vector3(hw - 1.2, 3.4, hlen), hmid + Vector3(0, 2.2, 0), 0.0, cgl, 1.0)
		neon.add_box(Vector3(0.8, 0.9, hlen), hmid + Vector3(hw * 0.5, 1.0, 0), 0.0, hc)
		neon.add_box(Vector3(0.8, 0.9, hlen), hmid + Vector3(-hw * 0.5, 1.0, 0), 0.0, hc)
		if bool(hd.get("pier", true)):
			con.add_box(Vector3(8.0, hy, 8.0), Vector3(hx, hy * 0.5, 3140.0), 0.0, cs, 1.0)
		else:
			# Cantilevered overhead stay truss above traffic (x=670 sits in feeder/loop merge)
			var stay_a := Vector3(hx, hy + 2.6, 3138.0)
			var stay_b := Vector3(hx, hy + 28.0, hz0 + 4.0)
			for sx_s in [-1.0, 1.0]:
				var off_x := float(sx_s) * (hw * 0.42)
				# Diagonal stay beam via short stepped steel segments above y >= hy
				var segs := 6
				for si in segs:
					var pa := stay_a.lerp(stay_b, float(si) / float(segs)) + Vector3(off_x, 0.0, 0.0)
					var pb := stay_a.lerp(stay_b, float(si + 1) / float(segs)) + Vector3(off_x, 0.0, 0.0)
					var pm := (pa + pb) * 0.5
					var seg_l := pa.distance_to(pb)
					metal.add_box(Vector3(0.9, 1.2, seg_l), pm, 0.0, cst)
					neon.add_box(Vector3(0.45, 0.45, seg_l), pm + Vector3(0.0, 0.7, 0.0), 0.0, hc)

	# Low pedestrian branches safely BELOW hovercar corridor (y = 22..29 m; scaled * 1.4 = 30..40 m << y = 64 - 16 m!)
	var branch_defs := [
		{"x": XS[0] + 20.0, "y": 22.0, "w": 7.0},
		{"x": XS[1] + 40.0, "y": 26.0, "w": 6.0},
		{"x": XS[2] - 30.0, "y": 24.0, "w": 9.0},
		{"x": XS[3] + 30.0, "y": 28.0, "w": 7.0},
		{"x": XS[4] - 20.0, "y": 25.0, "w": 6.0},
	]
	for bd in branch_defs:
		var bx: float = bd["x"]
		var by: float = bd["y"]
		var bw: float = bd["w"]
		var bz0 := BANK_Z + 40.0
		var bz1 := 3148.0
		var blen := bz1 - bz0
		var bmid := Vector3(bx, by, (bz0 + bz1) * 0.5)
		metal.add_box(Vector3(bw, 1.6, blen), bmid, 0.0, cst)
		glass.add_box(Vector3(bw - 1.4, 3.0, blen), bmid + Vector3(0, 2.0, 0), 0.0, cgl, 1.0)
		neon.add_box(Vector3(0.7, 0.8, blen), bmid + Vector3(bw * 0.5, 1.0, 0), 0.0, _sc(NEON_WARM, sa))
		neon.add_box(Vector3(0.7, 0.8, blen), bmid + Vector3(-bw * 0.5, 1.0, 0), 0.0, _sc(NEON_COOL, sa))
		con.add_box(Vector3(8.5, by + 2.0, 8.5), Vector3(bx, (by + 2.0) * 0.5, bz1 - 3.0), 0.0, cs, 1.0)


# ------------------------------------------------------------------ monumental screens & L-corner wraps
static func _signs(root: Node3D) -> void:
	var batch := ScreenBatch.new()
	# Hero landmark #1: Aethel Global Headquarters riverfront corporate curtain (XS[2] = 0.0)
	batch.add_panel(
		"corp_riverfront",
		Vector3(XS[2], 76.0 * V_SCALE, BANK_Z - 0.5) * U,
		Vector2(120.0, 46.0 * V_SCALE) * U,
		Vector3(0, 0, -1),
		3.05,
		false
	)
	var screens := [
		# Tower & spire vertical mega-curtains
		{"x": XS[0] - 78.0, "y": 106.0, "z": BANK_Z + 7.2, "size": Vector2(26.0, 64.0), "key": "portrait_01"},
		{"x": XS[0] + 78.0, "y": 106.0, "z": BANK_Z + 7.2, "size": Vector2(26.0, 64.0), "key": "wanted_01"},
		{"x": XS[1] + 68.0, "y": 108.0, "z": BANK_Z + 2.5, "size": Vector2(26.0, 58.0), "key": "portrait_02"},
		{"x": XS[2] - 56.0, "y": 124.0, "z": BANK_Z + 4.2, "size": Vector2(36.0, 68.0), "key": "portrait_03"},
		{"x": XS[2] + 56.0, "y": 124.0, "z": BANK_Z + 4.2, "size": Vector2(36.0, 68.0), "key": "wanted_01"},
		{"x": XS[3], "y": 112.0, "z": BANK_Z + 22.0, "size": Vector2(36.0, 58.0), "key": "portrait_01"},
		{"x": XS[4] + 68.0, "y": 110.0, "z": BANK_Z + 3.8, "size": Vector2(28.0, 64.0), "key": "portrait_02"},
		# Wide retail promenade & corporate datacenter banners
		{"x": XS[0], "y": 29.0, "z": BANK_Z - 0.4, "size": Vector2(98.0, 25.0), "key": "ad_wide_01"},
		{"x": XS[1], "y": 42.0, "z": BANK_Z - 0.8, "size": Vector2(108.0, 24.0), "key": "corp_datacenter"},
		{"x": XS[2] - 56.0, "y": 28.0, "z": BANK_Z - 0.4, "size": Vector2(62.0, 24.0), "key": "ad_wide_02"},
		{"x": XS[2] + 56.0, "y": 28.0, "z": BANK_Z - 0.4, "size": Vector2(62.0, 24.0), "key": "ad_wide_01"},
		{"x": XS[3], "y": 24.0, "z": BANK_Z - 0.6, "size": Vector2(76.0, 22.0), "key": "ad_wide_02"},
		{"x": XS[3] - 62.0, "y": 32.0, "z": BANK_Z - 0.4, "size": Vector2(18.0, 32.0), "key": "wanted_01"},
		{"x": XS[4], "y": 26.0, "z": BANK_Z - 1.2, "size": Vector2(96.0, 24.0), "key": "ad_wide_01"},
	]
	for sc in screens:
		var sz: Vector2 = sc["size"]
		batch.add_panel(
			String(sc["key"]),
			Vector3(float(sc["x"]), float(sc["y"]) * V_SCALE, float(sc["z"])) * U,
			Vector2(sz.x, sz.y * V_SCALE) * U,
			Vector3(0, 0, -1),
			2.70,
			false
		)

	# L-shaped 90-degree wrap-around corner mega-screens on prominent Bund podium corners!
	batch.add_corner_wrap(
		"ad_wide_02",
		Vector3(XS[0] + 95.5, 25.0 * V_SCALE, BANK_Z + 1.5) * U,
		Vector3(-1, 0, 0), 28.0 * U, Vector3(0, 0, -1),
		Vector3(0, 0, 1), 26.0 * U, Vector3(1, 0, 0),
		(22.0 * V_SCALE) * U,
		2.65
	)
	batch.add_corner_wrap(
		"corp_datacenter",
		Vector3(XS[4] - 89.5, 23.0 * V_SCALE, BANK_Z + 2.5) * U,
		Vector3(1, 0, 0), 30.0 * U, Vector3(0, 0, -1),
		Vector3(0, 0, 1), 26.0 * U, Vector3(-1, 0, 0),
		(20.0 * V_SCALE) * U,
		2.65
	)
	batch.commit(root, "LandmarkMegaScreens")
