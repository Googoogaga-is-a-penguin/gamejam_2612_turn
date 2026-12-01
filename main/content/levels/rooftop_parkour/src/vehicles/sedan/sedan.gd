extends Node3D
## 普通悬浮轿车 / rooftop traffic sedan.
##
## INTERFACE (see design/vehicle_interface.md):
##   root origin = centre of the standable deck top, deck plane is local y = 0,
##   body lives at y < 0, local -Z is forward.  Root scale stays 1.0 and all
##   dimensions are METRES; the traffic module multiplies by Units.U.
##
##   vehicle_kind, length_m, width_m, height_m, deck_size_m, cruise_speed_mps
##   set_engine(power: float)  0..1 flame length / brightness / flicker
##   set_lod(level: int)       0 = near (all detail), 1 = far (small parts off)
##   children: Deck (Marker3D at deck centre), Flames (all plumes + lights)
##
## The car is generated procedurally: a lofted capsule hull with continuous
## curvature, raised glass canopy, four corner thruster nacelles with rings,
## grilles and nozzles, working lights and a hover underglow.  Everything is
## drawn with ShaderMaterials (see gfx/).

const Kit = preload("res://rooftop_parkour/src/vehicles/sedan/sedan_mesh_kit.gd")
const Mats = preload("res://rooftop_parkour/src/vehicles/sedan/sedan_materials.gd")

@export var vehicle_kind: String = "sedan"
@export var length_m: float = 6.2
@export var width_m: float = 3.0
@export var height_m: float = 2.2
@export var deck_size_m: Vector2 = Vector2(3.0, 2.2)
@export var cruise_speed_mps: float = 18.0
@export var engine_start: float = 0.55
@export var enable_lights: bool = true

# capsule hull stations: x = z, y = half width, z = top shoulder, w = bottom
const HULL := [
	Vector4(-3.08, 0.62, -0.28, -0.90),
	Vector4(-3.02, 0.74, -0.25, -0.98),
	Vector4(-2.90, 0.87, -0.20, -1.08),
	Vector4(-2.72, 0.97, -0.16, -1.20),
	Vector4(-2.40, 1.14, -0.13, -1.30),
	Vector4(-1.95, 1.24, -0.11, -1.38),
	Vector4(-1.35, 1.30, -0.10, -1.43),
	Vector4(-0.65, 1.32, -0.10, -1.46),
	Vector4(0.00, 1.33, -0.10, -1.47),
	Vector4(0.65, 1.32, -0.10, -1.46),
	Vector4(1.35, 1.29, -0.10, -1.43),
	Vector4(1.95, 1.24, -0.11, -1.38),
	Vector4(2.40, 1.16, -0.12, -1.28),
	Vector4(2.72, 1.02, -0.14, -1.16),
	Vector4(2.90, 0.80, -0.18, -1.05),
	Vector4(3.02, 0.70, -0.22, -0.95),
	Vector4(3.08, 0.58, -0.28, -0.86),
]

const THRUSTERS := [
	Vector2(-1.12, -1.98),
	Vector2(1.12, -1.98),
	Vector2(-1.12, 1.98),
	Vector2(1.12, 1.98),
]

const HULL_SEGS := 36
const HULL_RINGS := 38
const DOWN := Vector3(0.0, -1.0, 0.0)

var _kit
var _body: Node3D
var _detail: Node3D
var _power := 0.55
var _target_power := 0.55
var _engine_set := false
var _lod := 0
var _time := 0.0
var _tri_count := 0
var _built := false
var _flames: Array = []
var _flame_lights: Array = []
var _hover_light: OmniLight3D
var _glow_mats: Array = []
var _flame_mats: Dictionary = {}

@onready var deck: Marker3D = $Deck
@onready var flames_root: Node3D = $Flames


func _ready() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_detail = Node3D.new()
	_detail.name = "Detail"
	add_child(_detail)
	_build()
	if not _engine_set:
		_power = engine_start
		_target_power = engine_start
	set_lod(_lod)
	if deck != null:
		deck.position = Vector3.ZERO
	_built = true
	print("[sedan] built: %.2f x %.2f x %.2f m, deck %s, %d triangles" % [
		length_m, width_m, height_m, str(deck_size_m), _tri_count])
	_update_flames(0.0)


func _process(dt: float) -> void:
	if not _built:
		return
	_time += dt
	_power = lerpf(_power, _target_power, 1.0 - exp(-4.5 * dt))
	_update_flames(dt)
	if _hover_light != null:
		_hover_light.light_energy = (0.55 + 0.55 * _power) * (0.92 + 0.08 * sin(_time * 6.3))


# ---------------------------------------------------------------- public API

func set_engine(power: float) -> void:
	_target_power = clampf(power, 0.0, 1.0)
	_engine_set = true
	if not _built:
		_power = _target_power


func get_engine() -> float:
	return _target_power


func set_lod(level: int) -> void:
	_lod = clampi(level, 0, 1)
	if _detail != null:
		_detail.visible = _lod == 0
	for l in _flame_lights:
		if is_instance_valid(l):
			l.visible = enable_lights and _lod == 0 and _power > 0.025
	if _hover_light != null:
		_hover_light.visible = enable_lights and _lod == 0
		var hs = _hover_light.get_meta("spot", null)
		if hs != null and is_instance_valid(hs):
			hs.visible = enable_lights and _lod == 0
	if _body != null:
		for c in _body.get_children():
			if c is MeshInstance3D:
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _lod == 0 \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_update_flames(0.0)


func get_triangle_count() -> int:
	return _tri_count


func get_far_mesh() -> Mesh:
	if _body == null:
		return null
	for c in _body.get_children():
		if c is MeshInstance3D and String(c.name) == "Mesh_paint":
			return (c as MeshInstance3D).mesh
	return null


# ---------------------------------------------------------------- build

func _build() -> void:
	_kit = Kit.new()
	var mats: Dictionary = Mats.car_materials()
	for key in mats:
		_kit.material(String(key), mats[key])
	_glow_mats = [mats["glow_cyan"], mats["glow_throat"]]
	_flame_mats = Mats.flame_materials()

	_build_hull()
	_build_canopy()
	_build_deck_plate()
	_build_trim()
	_build_lights()
	_build_thrusters()
	_build_details()
	_build_undercarriage()
	_build_underglow()

	_tri_count = _kit.commit(_body, _detail, ["paint", "detail_paint", "metal", "detail_metal",
		"chrome", "deck", "glass", "detail_glass"])
	_build_flames()
	_build_lights_nodes()


func _catmull(a: float, b: float, c: float, d: float, t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * b) + (-a + c) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2
		+ (-a + 3.0 * b - 3.0 * c + d) * t3)


func _station_at(z: float) -> Vector4:
	var n := HULL.size()
	if z <= HULL[0].x:
		return HULL[0]
	if z >= HULL[n - 1].x:
		return HULL[n - 1]
	var i := 0
	while i < n - 2 and z > HULL[i + 1].x:
		i += 1
	var p0: Vector4 = HULL[maxi(i - 1, 0)]
	var p1: Vector4 = HULL[i]
	var p2: Vector4 = HULL[i + 1]
	var p3: Vector4 = HULL[mini(i + 2, n - 1)]
	var u := (z - p1.x) / maxf(p2.x - p1.x, 0.0001)
	var w := _catmull(p0.y, p1.y, p2.y, p3.y, u)
	var top := _catmull(p0.z, p1.z, p2.z, p3.z, u)
	var bot := _catmull(p0.w, p1.w, p2.w, p3.w, u)
	return Vector4(z, maxf(w, 0.02), top, bot)


func _spow(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), e)


func _section_point(st: Vector4, t: float, off: float) -> Vector3:
	var w := st.y
	var yt := st.z
	var yb := st.w
	var yc := (yt + yb) * 0.5
	var ry := maxf((yt - yb) * 0.5, 0.001)
	var c := cos(t)
	var s := sin(t)
	var x := w * _spow(c, 0.78)
	var y := yc + ry * _spow(s, 0.70)
	var gx := 0.0
	var gy := 0.0
	if w > 0.001:
		gx = signf(x) * (1.0 / 0.78) * pow(absf(x) / w, (1.0 / 0.78) - 1.0) / w
	if ry > 0.001:
		gy = signf(y - yc) * (1.0 / 0.70) * pow(absf(y - yc) / ry, (1.0 / 0.70) - 1.0) / ry
	var n := Vector2(gx, gy)
	if n.length() < 0.0001:
		n = Vector2(0.0, 1.0)
	n = n.normalized()
	return Vector3(x + n.x * off, y + n.y * off, st.x)


func _section_center(st: Vector4) -> Vector3:
	return Vector3(0.0, (st.z + st.w) * 0.5, st.x)


func _build_hull() -> void:
	var rings: Array = []
	var centers: Array = []
	for ri in HULL_RINGS:
		var z := lerpf(-3.08, 3.08, float(ri) / float(HULL_RINGS - 1))
		var st := _station_at(z)
		var ring := PackedVector3Array()
		for i in HULL_SEGS:
			ring.append(_section_point(st, TAU * float(i) / float(HULL_SEGS), 0.0))
		rings.append(ring)
		centers.append(_section_center(st))
	_kit.loft("paint", rings, centers, 7.0, 0.85, true, true)


func _canopy_band(z0: float, z1: float, t0: float, t1: float, nz: int, nt: int,
		off: float, key: String) -> void:
	var rows: Array = []
	var refs: Array = []
	for iz in nz + 1:
		var z := lerpf(z0, z1, float(iz) / float(nz))
		var st := _station_at(z)
		var row := PackedVector3Array()
		for it in nt + 1:
			var t := lerpf(t0, t1, float(it) / float(nt))
			row.append(_section_point(st, t, off))
		rows.append(row)
		var line: Array = []
		for it in nt:
			line.append(_section_center(st))
		refs.append(line)
	_kit.grid(key, rows, refs)


func _canopy_edge(z0: float, z1: float, t: float, off: float, n := 16) -> Array:
	var pts: Array = []
	for i in n + 1:
		var z := lerpf(z0, z1, float(i) / float(n))
		pts.append(_section_point(_station_at(z), t, off))
	return pts


func _canopy_cross(z: float, t0: float, t1: float, off: float, n := 14) -> Array:
	var pts: Array = []
	var st := _station_at(z)
	for i in n + 1:
		pts.append(_section_point(st, lerpf(t0, t1, float(i) / float(n)), off))
	return pts


func _build_canopy() -> void:
	# a raised, continuous glass canopy: recessed dark seal + glass + metal rim
	var sets := [
		[-2.72, -1.22, 0.30, PI - 0.30, 12, 20],          # windshield
		[-1.22, 1.18, 0.26, 0.92, 10, 6],                  # right side
		[-1.22, 1.18, PI - 0.92, PI - 0.26, 10, 6],        # left side
		[1.18, 2.62, 0.32, PI - 0.32, 10, 18],             # rear glass
	]
	for s in sets:
		_canopy_band(s[0], s[1], s[2], s[3], s[4], s[5], 0.022, "dark")
		_canopy_band(s[0], s[1], s[2], s[3], s[4], s[5], 0.060, "glass")

	# rims
	var rim_off := 0.066
	for s in sets:
		var z0: float = s[0]
		var z1: float = s[1]
		var t0: float = s[2]
		var t1: float = s[3]
		_kit.tube("metal", _canopy_edge(z0, z1, t0, rim_off, 13), 0.017, 4)
		_kit.tube("metal", _canopy_edge(z0, z1, t1, rim_off, 13), 0.017, 4)
		_kit.tube("metal", _canopy_cross(z0, t0, t1, rim_off, 15), 0.017, 4)
		_kit.tube("metal", _canopy_cross(z1, t0, t1, rim_off, 15), 0.017, 4)

	# A / B / C pillars
	for side in [0.0, 1.0]:
		var sgn := 1.0 if side < 0.5 else -1.0
		var t_in := 0.26 if sgn > 0.0 else PI - 0.26
		var t_out := 0.92 if sgn > 0.0 else PI - 0.92
		_kit.tube("metal", _canopy_cross(-1.22, t_in, t_out, rim_off, 8), 0.019, 4)
		_kit.tube("metal", _canopy_cross(1.18, t_in, t_out, rim_off, 8), 0.019, 4)
		_kit.tube("metal", _canopy_cross(0.08, t_in, t_out, rim_off, 8), 0.014, 4)
	# dashboard light bleeding through the glass
	_canopy_band(-2.46, -2.24, 0.78, PI - 0.78, 2, 10, 0.041, "detail_light_cyan")
	# wiper + roof aerial pads
	_kit.tube("dark", _canopy_cross(-2.28, 0.55, 1.25, 0.075, 10), 0.010, 5)


# ---------------------------------------------------------------- deck

func _rounded_rect(hx: float, hz: float, r: float, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var corners := [
		[Vector2(hx - r, hz - r), 0.0],
		[Vector2(-(hx - r), hz - r), PI * 0.5],
		[Vector2(-(hx - r), -(hz - r)), PI],
		[Vector2(hx - r, -(hz - r)), PI * 1.5],
	]
	for c in corners:
		for i in steps + 1:
			var a: float = float(c[1]) + PI * 0.5 * float(i) / float(steps)
			out.append(c[0] + Vector2(cos(a), sin(a)) * r)
	return out


func _build_deck_plate() -> void:
	var outline := _rounded_rect(deck_size_m.x * 0.5, deck_size_m.y * 0.5, 0.14, 9)
	var n := outline.size()
	# top face: exactly y = 0
	for i in n:
		var a := outline[i]
		var b := outline[(i + 1) % n]
		_kit.tri("deck", Vector3(0.0, 0.0, 0.0), Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y),
			Vector3(0.0, -0.4, 0.0),
			Vector2(0.5, 0.5), Vector2(a.x, a.y) * 0.5 + Vector2(0.5, 0.5),
			Vector2(b.x, b.y) * 0.5 + Vector2(0.5, 0.5))
	# skirt down over the hull shoulders
	var centre := Vector3(0.0, -0.05, 0.0)
	for i in n:
		var a := outline[i]
		var b := outline[(i + 1) % n]
		var ai := a * 0.985
		var bi := b * 0.985
		_kit.quad("metal", Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y),
			Vector3(bi.x, -0.095, bi.y), Vector3(ai.x, -0.095, ai.y), centre, 2.0)
	# rim tube + grip strips
	var rim: Array = []
	for i in n + 1:
		var p := outline[i % n]
		rim.append(Vector3(p.x, 0.006, p.y))
	_kit.tube("chrome", rim, 0.011, 5)
	for x in [-0.82, 0.82]:
		_kit.box("detail_metal", Vector3(x, 0.003, 0.0), Vector3(0.085, 0.006, 1.72))
	# corner latch plates
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_kit.box("detail_metal", Vector3(sx * 1.36, 0.004, sz * 0.96), Vector3(0.16, 0.008, 0.10))
	# tie-down loops
	for sx in [-0.62, 0.62]:
		for sz in [-0.72, 0.72]:
			_kit.torus("detail_metal", Vector3(sx, 0.016, sz), 0.042, 0.009, 10, 4, Vector3.RIGHT)
	# tiny corner markers
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_kit.box("detail_light_amber", Vector3(sx * 1.405, 0.006, sz * 0.99), Vector3(0.045, 0.006, 0.045))
	# diagonal braces from deck edge to the hull shoulder
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_kit.tube("detail_metal", [Vector3(sx * 1.40, -0.02, sz * 0.98),
				Vector3(sx * 1.27, -0.32, sz * 0.82)], 0.018, 5)
	# bolts along the deck edge
	for i in 6:
		var z := -0.95 + 1.9 * float(i) / 5.0
		for sx in [-1.445, 1.445]:
			_kit.lathe("detail_metal", [Vector2(0.018, 0.0), Vector2(0.018, 0.008), Vector2(0.012, 0.012)],
				Vector3(sx, 0.0, z), 6, 2.0, 1.0, false, true)


# ---------------------------------------------------------------- trim & lamps

func _build_trim() -> void:
	# beltline + rocker lines follow the hull
	for sgn in [1.0, -1.0]:
		var t_belt := 0.03 if sgn > 0.0 else PI - 0.03
		var t_rocker := -0.30 if sgn > 0.0 else PI + 0.30
		_kit.tube("chrome", _canopy_edge(-2.68, 2.88, t_belt, 0.028, 28), 0.016, 6)
		_kit.tube("dark", _canopy_edge(-2.70, 2.90, t_rocker, 0.024, 26), 0.020, 6)
		# side pinstripe just above the beltline, on the doors only
		_kit.tube("detail_light_cyan", _canopy_edge(-1.05, 1.05, t_belt + 0.055, 0.034, 16), 0.009, 5)
	# nose + tail bumpers
	_kit.tube("chrome", _canopy_cross(-2.995, 0.22, PI - 0.22, 0.030, 26), 0.019, 6)
	_kit.tube("dark", _canopy_cross(3.005, 0.26, PI - 0.26, 0.028, 24), 0.022, 6)
	for sx in [-1.0, 1.0]:
		_kit.box("dark", Vector3(sx * 0.56, -0.92, 3.01), Vector3(0.09, 0.22, 0.08))

	# hood louvres (raised tray + chrome slats)
	_kit.box("dark", Vector3(0.0, -0.100, -1.82), Vector3(0.86, 0.020, 0.46))
	for i in 5:
		_kit.box("detail_metal", Vector3(0.0, -0.086, -2.00 + 0.09 * float(i)),
			Vector3(0.80, 0.014, 0.035))
	# rear engine louvres
	_kit.box("dark", Vector3(0.0, -0.098, 1.86), Vector3(0.94, 0.020, 0.50))
	for i in 6:
		_kit.box("detail_metal", Vector3(0.0, -0.084, 1.65 + 0.075 * float(i)),
			Vector3(0.86, 0.014, 0.032))
	# side intakes ahead of the rear wheels
	for sgn in [1.0, -1.0]:
		var x: float = sgn * 1.285
		_kit.box("dark", Vector3(x, -1.03, 1.80), Vector3(0.055, 0.230, 0.52))
		for i in 4:
			var b := Basis(Vector3.RIGHT, 0.35 * sgn)
			_kit.box("chrome", Vector3(x + sgn * 0.026, -1.03, 1.61 + 0.12 * float(i)),
				Vector3(0.018, 0.024, 0.085), b)
	# door handles
	for sgn in [1.0, -1.0]:
		for z in [-0.16, 0.72]:
			var x: float = sgn * 1.328
			_kit.box("detail_metal", Vector3(x, -0.68, z), Vector3(0.016, 0.034, 0.20))
	# mirrors
	for sgn in [1.0, -1.0]:
		var p0 := Vector3(sgn * 1.26, -0.53, -1.06)
		var p1 := Vector3(sgn * 1.40, -0.47, -1.14)
		_kit.tube("detail_metal", [p0, p1], 0.017, 6)
		_kit.ellipsoid("detail_paint", p1 + Vector3(sgn * 0.015, 0.0, 0.0),
			Vector3(0.070, 0.052, 0.125))
		_kit.ellipsoid("detail_glass", p1 + Vector3(sgn * 0.060, 0.0, 0.0),
			Vector3(0.020, 0.040, 0.100))
	# antenna
	var a0 := Vector3(-1.03, -0.09, 2.35)
	var a1 := Vector3(-1.08, 0.48, 2.47)
	_kit.lathe("detail_metal", [Vector2(0.035, 0.0), Vector2(0.026, 0.03), Vector2(0.018, 0.045)],
		a0, 8, 2.0, 1.0, true, true)
	_kit.tube("detail_metal", [a0 + Vector3(0, 0.04, 0), a1], 0.010, 5)
	_kit.ellipsoid("detail_light_red", a1, Vector3(0.020, 0.028, 0.020), 8, 6)
	# panel emblem on the nose
	_kit.ellipsoid("detail_metal", Vector3(0.0, -0.735, -3.108), Vector3(0.085, 0.030, 0.018), 12, 6)


func _build_lights() -> void:
	# full-width nose light blade over a recessed dark brow
	_kit.box("dark", Vector3(0.0, -0.492, -3.070), Vector3(1.26, 0.092, 0.060))
	_kit.box("light_head", Vector3(0.0, -0.492, -3.105), Vector3(1.06, 0.030, 0.012))
	_kit.box("chrome", Vector3(0.0, -0.444, -3.075), Vector3(1.10, 0.012, 0.030))
	for sx in [-1.0, 1.0]:
		var x: float = sx * 0.40
		_kit.box("dark", Vector3(x, -0.602, -3.052), Vector3(0.32, 0.120, 0.080))
		_kit.ellipsoid("chrome", Vector3(x, -0.602, -3.080), Vector3(0.155, 0.052, 0.032), 14, 8)
		_kit.ellipsoid("light_head", Vector3(x, -0.602, -3.098), Vector3(0.132, 0.040, 0.022), 14, 8)
		_kit.box("light_head", Vector3(x, -0.664, -3.078), Vector3(0.24, 0.014, 0.020))
	# nose grille
	for i in 4:
		_kit.box("dark", Vector3(0.0, -0.78 - 0.042 * float(i), -3.098),
			Vector3(0.44, 0.020, 0.028))
	# tail bar + end caps
	_kit.box("light_tail", Vector3(0.0, -0.53, 3.092), Vector3(1.02, 0.055, 0.035))
	_kit.box("light_tail", Vector3(-0.52, -0.55, 3.082), Vector3(0.06, 0.10, 0.050))
	_kit.box("light_tail", Vector3(0.52, -0.55, 3.082), Vector3(0.06, 0.10, 0.050))
	_kit.box("light_tail", Vector3(0.0, -0.63, 3.094), Vector3(0.64, 0.020, 0.024))
	# rear registration plate
	_kit.box("dark", Vector3(0.0, -0.79, 3.098), Vector3(0.50, 0.20, 0.018))
	# side markers on the fenders
	for sgn in [1.0, -1.0]:
		for z in [-2.28, 2.28]:
			var st := _station_at(z)
			var t := 0.10 if sgn > 0.0 else PI - 0.10
			var p := _section_point(st, t, 0.026)
			var key := "detail_light_amber" if z < 0.0 else "detail_light_red"
			_kit.box(key, p + Vector3(0.0, 0.0, 0.0), Vector3(0.016, 0.034, 0.19))
	# rear centre badge
	_kit.ellipsoid("detail_light_red", Vector3(0.0, -0.44, 3.096), Vector3(0.035, 0.035, 0.015), 10, 6)
	# tail light under-glow wash
	_kit.box("glow_throat", Vector3(0.0, -0.70, 3.104), Vector3(0.70, 0.02, 0.01))


func _build_thrusters() -> void:
	var profile := [
		Vector2(0.160, -0.86), Vector2(0.270, -0.94), Vector2(0.325, -1.02),
		Vector2(0.345, -1.20), Vector2(0.345, -1.42), Vector2(0.325, -1.56),
		Vector2(0.295, -1.68), Vector2(0.285, -1.82), Vector2(0.300, -1.92),
		Vector2(0.335, -2.02), Vector2(0.370, -2.14),
	]
	for th in THRUSTERS:
		var c := Vector3(th.x, 0.0, th.y)
		_kit.lathe("metal", profile, c, 24, 8.0, 0.8, true, false)
		# nozzle rings
		_kit.torus("chrome", c + Vector3(0.0, -2.14, 0.0), 0.374, 0.026, 24, 6)
		_kit.torus("chrome", c + Vector3(0.0, -1.02, 0.0), 0.315, 0.024, 20, 5)
		_kit.torus("chrome", c + Vector3(0.0, -1.33, 0.0), 0.352, 0.020, 20, 5)
		_kit.torus("dark", c + Vector3(0.0, -1.62, 0.0), 0.318, 0.016, 20, 4)
		# radial cooling fins
		for i in 8:
			var a := TAU * float(i) / 8.0
			var b := Basis(Vector3.UP, a)
			var p := c + Vector3(cos(a) * 0.348, -1.48, sin(a) * 0.348)
			_kit.box("dark", p, Vector3(0.026, 0.24, 0.085), b)
		# intake grille vanes across the throat
		for i in 3:
			var ang := PI * float(i) / 3.0
			var b := Basis(Vector3.UP, ang)
			_kit.box("chrome", c + Vector3(0.0, -2.158, 0.0), Vector3(0.72, 0.020, 0.028), b)
		# throat plate + hub
		_kit.disc("dark", c + Vector3(0.0, -2.04, 0.0), 0.268, DOWN, 24, 1.0)
		_kit.lathe("detail_metal", [Vector2(0.085, -2.055), Vector2(0.060, -1.985)],
			c, 12, 2.0, 1.0, true, true)
		# outer nacelle pylon fairing
		_kit.ellipsoid("paint", Vector3(c.x * 0.80, -1.00, c.z), Vector3(0.255, 0.170, 0.50), 12, 8)
		# small amber side marker on each pod
		_kit.box("detail_light_amber", c + Vector3(signf(c.x) * 0.352, -1.22, 0.0),
			Vector3(0.018, 0.026, 0.13))


func _build_details() -> void:
	# deck hex bolts are in _build_deck_plate; a few hull fasteners here
	for sgn in [1.0, -1.0]:
		for z in [-2.62, -1.92, 1.92, 2.62]:
			var st := _station_at(z)
			var t := 0.34 if sgn > 0.0 else PI - 0.34
			var p := _section_point(st, t, 0.026)
			_kit.lathe("detail_metal", [Vector2(0.022, 0.0), Vector2(0.022, 0.010), Vector2(0.014, 0.014)],
				p, 6, 2.0, 1.0, false, true)
	# wiper arm on the windscreen
	_kit.tube("detail_metal", [Vector3(-0.55, -0.14, -2.30), Vector3(0.30, -0.24, -2.52)], 0.012, 5)
	# rear cargo rails on the deck edge
	for sgn in [1.0, -1.0]:
		_kit.tube("detail_metal", [Vector3(sgn * 1.30, 0.022, -0.78), Vector3(sgn * 1.30, 0.022, 0.78)],
			0.020, 6)


func _build_undercarriage() -> void:
	# flat under tray and structural ribs
	_kit.box("dark", Vector3(0.0, -1.435, 0.0), Vector3(2.22, 0.045, 4.30))
	for i in 6:
		var z := -1.9 + 0.76 * float(i)
		_kit.box("metal", Vector3(0.0, -1.415, z), Vector3(2.05, 0.032, 0.070))
	# battery block
	_kit.box("metal", Vector3(0.0, -1.47, 0.35), Vector3(1.18, 0.085, 2.10))
	# front splitter + tucked rear diffuser fins
	_kit.box("dark", Vector3(0.0, -1.34, -2.72), Vector3(1.92, 0.035, 0.42))
	_kit.box("metal", Vector3(0.0, -1.315, -2.86), Vector3(1.60, 0.018, 0.10))
	for i in 4:
		var x := -0.66 + 0.44 * float(i)
		_kit.box("dark", Vector3(x, -1.375, 2.66), Vector3(0.032, 0.085, 0.26))
	# twin struts tying each nacelle back into the hull belly
	for th in THRUSTERS:
		_kit.tube("metal", [Vector3(th.x * 0.55, -1.16, th.y - 0.20),
			Vector3(th.x * 0.98, -1.42, th.y - 0.06)], 0.042, 6)
		_kit.tube("metal", [Vector3(th.x * 0.55, -1.16, th.y + 0.20),
			Vector3(th.x * 0.98, -1.42, th.y + 0.06)], 0.042, 6)


func _build_underglow() -> void:
	# two hard strips + a soft additive pool under the chassis
	for sx in [-0.55, 0.55]:
		_kit.box("detail_light_cyan", Vector3(sx, -1.465, 0.0), Vector3(0.055, 0.010, 3.70))
	_kit.tri("glow_cyan", Vector3(-1.28, -1.505, -2.55), Vector3(1.28, -1.505, -2.55),
		Vector3(1.28, -1.505, 2.55), Vector3(0.0, -1.2, 0.0))
	_kit.tri("glow_cyan", Vector3(-1.28, -1.505, -2.55), Vector3(1.28, -1.505, 2.55),
		Vector3(-1.28, -1.505, 2.55), Vector3(0.0, -1.2, 0.0))


# ---------------------------------------------------------------- flames

func _unit_flame_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [
		[0.0, 1.0], [-0.34, 0.80], [-0.68, 0.46], [-1.0, 0.015],
	]
	var base: Array = []
	var seg := 24
	for r in rings:
		var line: Array[int] = []
		for i in seg:
			var a := TAU * float(i) / float(seg)
			st.set_uv(Vector2(float(i) / float(seg), -float(r[0])))
			st.add_vertex(Vector3(cos(a) * float(r[1]), float(r[0]), sin(a) * float(r[1])))
			line.append(i)
		base.append(line)
	for ri in rings.size() - 1:
		var off0: int = ri * seg
		var off1: int = (ri + 1) * seg
		for i in seg:
			var j := (i + 1) % seg
			st.add_index(off0 + i)
			st.add_index(off0 + j)
			st.add_index(off1 + j)
			st.add_index(off0 + i)
			st.add_index(off1 + j)
			st.add_index(off1 + i)
	return st.commit()


func _disc_mesh(radius: float, seg := 20) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2(0.5, 0.5))
	st.add_vertex(Vector3.ZERO)
	for i in seg + 1:
		var a := TAU * float(i) / float(seg)
		st.set_uv(Vector2(0.5 + cos(a) * 0.5, 0.5 + sin(a) * 0.5))
		st.add_vertex(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
	for i in seg:
		st.add_index(0)
		st.add_index(i + 1)
		st.add_index(i + 2)
	return st.commit()


func _build_flames() -> void:
	var cone := _unit_flame_mesh()
	var glow_mesh := _disc_mesh(1.0, 20)
	var layer_spec := {
		"core": [0.095, 0.86, 0.012],
		"mid": [0.185, 1.16, 0.011],
		"outer": [0.285, 1.46, 0.010],
	}
	var idx := 0
	for th in THRUSTERS:
		var base := Vector3(th.x, -2.190, th.y)
		for layer in ["outer", "mid", "core"]:
			var mat := ((_flame_mats[layer] as ShaderMaterial).duplicate() as ShaderMaterial)
			mat.set_shader_parameter("seed", 0.17 + float(idx) * 0.131)
			var mi := MeshInstance3D.new()
			mi.name = "Flame_%s_%d" % [layer, idx]
			mi.mesh = cone
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = base
			var spec: Array = layer_spec[layer]
			mi.set_meta("radius", spec[0])
			mi.set_meta("length", spec[1])
			mi.set_meta("phase", spec[2] * float(idx + 1) * 9.0)
			mi.set_meta("layer", layer)
			flames_root.add_child(mi)
			_flames.append(mi)
			idx += 1
		# throat glow disc facing down
		var gm := MeshInstance3D.new()
		gm.name = "ThroatGlow_%d" % idx
		gm.mesh = glow_mesh
		gm.material_override = _glow_mats[1].duplicate()
		var gm2 := gm.material_override as ShaderMaterial
		gm2.set_shader_parameter("seed", float(idx) * 0.7)
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gm.position = base + Vector3(0.0, 0.11, 0.0)
		gm.scale = Vector3(0.235, 1.0, 0.235)
		flames_root.add_child(gm)
		# engine light
		var light := OmniLight3D.new()
		light.name = "ThrusterLight_%d" % idx
		light.light_color = Color(1.0, 0.42, 0.12)
		light.light_energy = 1.2
		light.omni_range = 4.2
		light.omni_attenuation = 1.7
		light.shadow_enabled = false
		light.position = base + Vector3(0.0, -0.35, 0.0)
		flames_root.add_child(light)
		_flame_lights.append(light)


func _build_lights_nodes() -> void:
	_hover_light = OmniLight3D.new()
	_hover_light.name = "HoverLight"
	_hover_light.light_color = Color(0.28, 0.72, 1.0)
	_hover_light.light_energy = 0.85
	_hover_light.omni_range = 5.2
	_hover_light.omni_attenuation = 1.6
	_hover_light.shadow_enabled = false
	_hover_light.position = Vector3(0.0, -1.62, 0.0)
	_hover_light.visible = enable_lights
	add_child(_hover_light)
	var spot := SpotLight3D.new()
	spot.name = "HoverPoolLight"
	spot.position = Vector3(0.0, -1.55, 0.0)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot.light_color = Color(0.20, 0.62, 1.0)
	spot.light_energy = 12.0
	spot.spot_range = 9.0
	spot.spot_angle = 78.0
	spot.spot_attenuation = 1.4
	spot.shadow_enabled = false
	spot.visible = enable_lights
	add_child(spot)
	_hover_light.set_meta("spot", spot)


func _update_flames(dt: float) -> void:
	var p := _power
	var on := p > 0.025
	for mi in _flames:
		if not is_instance_valid(mi):
			continue
		var layer := String(mi.get_meta("layer", "mid"))
		var vis := on and (_lod == 0 or layer == "core")
		mi.visible = vis
		if not vis:
			continue
		var ph := float(mi.get_meta("phase", 0.0))
		var flick := 0.88 + 0.09 * sin(_time * 19.0 + ph) + 0.05 * sin(_time * 7.3 + ph * 2.1)
		var rad := float(mi.get_meta("radius", 0.15)) * (0.86 + 0.18 * p * flick)
		var len := float(mi.get_meta("length", 0.8)) * (0.10 + 0.98 * p) * flick
		mi.scale = Vector3(rad, len, rad)
		var mat := mi.material_override as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("power", p)
			mat.set_shader_parameter("intensity", 1.55 + 1.15 * p)
	for l in _flame_lights:
		if is_instance_valid(l):
			l.visible = enable_lights and _lod == 0 and on
			var ph2 := float(l.get_instance_id() % 17) * 0.3
			l.light_energy = (0.30 + 1.55 * p) * (0.90 + 0.10 * sin(_time * 17.0 + ph2))
	if _hover_light != null:
		_hover_light.visible = enable_lights and _lod == 0
		var hs = _hover_light.get_meta("spot", null)
		if hs != null and is_instance_valid(hs):
			hs.visible = enable_lights and _lod == 0
