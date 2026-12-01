extends Node3D
## Police interceptor / armoured patrol carrier for the rooftop traffic.
##
## Root contract (see design/vehicle_interface.md):
##   * root origin sits on the centre of the walkable roof deck, deck top = y 0
##   * -Z is forward, body lives below y = 0
##   * deck is a 7 x 4 m flat platform with a low guard rail and anti-slip plate
##   * four annular hover thrusters plus one oversized rear main thruster
##   * underbody strobes and roof light bar follow set_alert_color()/set_alert()
##
## Everything is procedural ShaderMaterial work (paint, armour, deck, glass,
## alert lens, plume, plasma) with runtime-generated normal maps. No flat
## StandardMaterial surfaces; no global class registration.

const Kit = preload("res://rooftop_parkour/src/vehicles/police/mesh_kit.gd")
const TexGen = preload("res://rooftop_parkour/src/vehicles/police/gfx/texgen.gd")
const SH_PAINT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
const SH_METAL = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_metal.gdshader")
const SH_DECK = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_deck.gdshader")
const SH_GLASS = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_glass.gdshader")
const SH_ALERT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")
const SH_LAMP = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
const SH_FLAME = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")
const SH_PLASMA = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")

# Interface fields (metres; traffic applies the world unit scale itself).
@export var vehicle_kind := "police"
@export var length_m := 10.0
@export var width_m := 5.0
@export var height_m := 3.0
@export var deck_size_m := Vector2(7.0, 4.0)
@export var cruise_speed_mps := 20.0

# Emergency lighting. Default is a red patrol strobe; the target car calls
# set_alert_color(Color(0.15, 0.45, 1.0)) for the blue pursuit signal.
@export var alert_color := Color(1.0, 0.06, 0.03)
@export var alert_on := true
@export var alert_rate := 1.0
@export_range(0.0, 1.0) var engine_power := 0.72

const DECK_HX := 3.5
const DECK_HZ := 2.0
const RING_X := 1.72
const RING_Z := 2.45
const RING_Y := -2.70
const BOTTOM_Y := -3.0

var _mats: Dictionary = {}
var _alert_mats: Array = []
var _under_mats: Array = []
var _flame_mats: Array = []
var _alert_lights: Array = []
var _under_lights: Array = []
var _spots: Array = []
var _body: Node3D
var _detail: Node3D
var _flames: Node3D
var _lights: Node3D
var _tail_light: OmniLight3D
var _tail_glow_mat: ShaderMaterial

var _k
var _d
var _built := false
var _engine := -1.0
var _lod := 0
var _alert_t := 0.0
var _alert_frozen := false
var _time := 0.0
var _tri_total := 0


func _ready() -> void:
	_flames = get_node_or_null("Flames")
	if _flames == null:
		_flames = Node3D.new()
		_flames.name = "Flames"
		add_child(_flames)
	_lights = Node3D.new()
	_lights.name = "Lights"
	add_child(_lights)

	_build_materials()
	_k = Kit.new(20261201)
	_d = Kit.new(20261202)
	_bind_materials(_k)
	_bind_materials(_d)
	_build_body()
	_build_detail()
	_build_thruster_flames()
	_build_lights()

	if _engine < 0.0:
		_engine = engine_power
	_body = _k.commit(self, "Shell", true)
	_detail = _d.commit(self, "Detail", false)
	_detail.name = "Detail"
	_tri_total = _k.triangle_total() + _d.triangle_total()
	_built = true

	set_lod(_lod)
	set_engine(_engine)
	set_alert_color(alert_color)
	set_alert(alert_on)
	print("[police] built: %d tris, %d materials" % [_tri_total, _mats.size()])


# ------------------------------------------------------------------ materials

func _mat(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	for key in params:
		m.set_shader_parameter(key, params[key])
	return m


func _build_materials() -> void:
	var grain := TexGen.grain_normal()
	var tread := TexGen.tread_normal()
	_mats["paint"] = _mat(SH_PAINT, {
		"style": 2,
		"col_upper": Color(0.62, 0.65, 0.68),
		"col_lower": Color(0.035, 0.042, 0.052),
		"col_stripe": Color(0.72, 0.55, 0.14),
		"livery_split": -1.62,
		"stripe_y": -1.47,
		"wear": 0.34,
		"grime": 0.62,
		"normal_tex": grain,
		"normal_strength": 1.0,
	})
	_mats["armor"] = _mat(SH_METAL, {
		"style": 0, "normal_scale": 2.2,
		"tint": Color(0.145, 0.160, 0.180),
		"roughness_base": 0.42, "rust_amount": 0.18, "oil_grime": 0.30,
		"brushed_strength": 1.0,
		"normal_tex": grain, "normal_strength": 1.0,
	})
	_mats["steel"] = _mat(SH_METAL, {
		"style": 0, "normal_scale": 2.2,
		"tint": Color(0.55, 0.57, 0.60),
		"roughness_base": 0.30, "rust_amount": 0.04, "oil_grime": 0.10,
		"brushed_strength": 1.0,
		"normal_tex": grain, "normal_strength": 0.85,
	})
	_mats["rubber"] = _mat(SH_METAL, {
		"style": 0, "normal_scale": 2.2,
		"tint": Color(0.020, 0.022, 0.026),
		"roughness_base": 0.80, "rust_amount": 0.0, "oil_grime": 0.0,
		"brushed_strength": 0.15,
		"metallic_base": 0.10, "normal_tex": grain, "normal_strength": 1.3,
	})
	_mats["deck"] = _mat(SH_DECK, {
		"style": 1, "normal_strength": 1.0,
		"plate_col": Color(0.105, 0.113, 0.125),
		"hazard_col": Color(0.72, 0.55, 0.10),
		"mark_col": Color(0.58, 0.60, 0.58),
		"deck_hx": DECK_HX, "deck_hz": DECK_HZ,
		"wetness": 0.55,
		"tread_normal": tread, "grain_normal": grain,
	})
	_mats["glass"] = _mat(SH_GLASS, {
		"style": 2, "base_alpha": 0.95, "rain_amount": 0.25,
		"tint": Color(0.028, 0.042, 0.058),
		"dirt": 0.55,
		"normal_tex": grain,
	})
	_mats["alert_a"] = _mat(SH_ALERT, {
		"style": 2, "energy": 1.0,
		"alert_color": alert_color, "alert_on": 1.0, "intensity": 2.2,
		"pattern": 0.0, "phase": 0.0, "led_density": 20.0,
	})
	_mats["alert_b"] = _mat(SH_ALERT, {
		"style": 2, "energy": 1.0,
		"alert_color": alert_color, "alert_on": 1.0, "intensity": 2.2,
		"pattern": 0.0, "phase": 0.5, "led_density": 20.0,
	})
	_alert_mats = [_mats["alert_a"], _mats["alert_b"]]
	# Underbody hazard strobes stay red on every patrol unit, including the
	# blue-light target car.
	_mats["under_a"] = _mat(SH_ALERT, {
		"style": 2, "energy": 1.0,
		"alert_color": Color(1.0, 0.045, 0.020), "alert_on": 1.0,
		"intensity": 4.6, "pattern": 0.0, "phase": 0.0, "led_density": 26.0,
	})
	_mats["under_b"] = _mat(SH_ALERT, {
		"style": 2, "energy": 1.0,
		"alert_color": Color(1.0, 0.045, 0.020), "alert_on": 1.0,
		"intensity": 4.6, "pattern": 0.0, "phase": 0.5, "led_density": 26.0,
	})
	_under_mats = [_mats["under_a"], _mats["under_b"]]
	# White door skin so the black-and-white patrol livery reads from the side.
	_mats["livery"] = _mat(SH_PAINT, {
		"style": 2,
		"col_upper": Color(0.70, 0.71, 0.70),
		"col_lower": Color(0.70, 0.71, 0.70),
		"col_stripe": Color(0.72, 0.55, 0.14),
		"livery_split": 9.0,
		"stripe_y": 9.0,
		"wear": 0.22,
		"grime": 0.42,
		"normal_tex": grain,
		"normal_strength": 0.85,
	})
	_mats["lamp_w"] = _mat(SH_LAMP, {
		"style": 2,
		"tint": Color(0.82, 0.90, 1.0), "strength": 3.2, "ring_pattern": 0.0,
	})
	_mats["lamp_r"] = _mat(SH_LAMP, {
		"style": 2,
		"tint": Color(1.0, 0.075, 0.045), "strength": 2.2,
	})
	_mats["lamp_a"] = _mat(SH_LAMP, {
		"style": 2,
		"tint": Color(1.0, 0.42, 0.07), "strength": 2.0,
	})
	_mats["flame_outer"] = _mat(SH_FLAME, {
		"style": 0, "energy": 1.0, "layer": 0.0,
		"core_color": Color(1.0, 0.58, 0.18),
		"sheath_color": Color(1.0, 0.32, 0.05),
		"outer_color": Color(0.95, 0.12, 0.02),
		"col_core": Color(1.0, 0.44, 0.10), "col_tip": Color(0.62, 0.055, 0.010),
		"intensity": 0.95, "speed": 9.0, "erosion": 0.72, "alpha_gain": 0.46,
		"seed": 1.3,
	})
	_mats["flame_inner"] = _mat(SH_FLAME, {
		"style": 0, "energy": 1.0, "layer": 0.62,
		"core_color": Color(0.58, 0.80, 1.0),
		"sheath_color": Color(0.28, 0.55, 1.0),
		"outer_color": Color(0.10, 0.30, 1.0),
		"col_core": Color(0.58, 0.80, 1.0), "col_tip": Color(0.10, 0.30, 1.0),
		"intensity": 1.55, "speed": 12.0, "erosion": 0.75, "alpha_gain": 0.62,
		"seed": 4.7,
	})
	_mats["flame_ring"] = _mat(SH_PLASMA, {
		"style": 1,
		"core_col": Color(0.45, 0.70, 1.0), "edge_col": Color(0.06, 0.22, 0.95),
		"intensity": 1.3, "speed": 3.5, "bands": 5.0,
	})
	_tail_glow_mat = _mat(SH_LAMP, {
		"style": 2,
		"tint": Color(0.40, 0.62, 1.0), "strength": 2.4,
		"flicker": 0.16, "ring_pattern": 1.0,
	})
	_mats["glow"] = _tail_glow_mat
	_flame_mats = [_mats["flame_outer"], _mats["flame_inner"]]


func _bind_materials(kit) -> void:
	for key in _mats:
		kit.material(key, _mats[key])


# ------------------------------------------------------------------- geometry

func _b(key: String, size: Vector3, pos: Vector3, bevel := 0.035, detail := false) -> void:
	var kit = _d if detail else _k
	if bevel <= 0.0:
		kit.box(key, size, pos)
	else:
		kit.box_bevel(key, size, pos, bevel)


func _cyl(key: String, r0: float, r1: float, h: float, pos: Vector3,
		segs := 16, axis := Vector3.UP, detail := false, caps := true) -> void:
	var basis := Basis.IDENTITY
	if axis == Vector3.RIGHT:
		basis = Basis(Vector3.BACK, -PI * 0.5)
	elif axis == Vector3.BACK:
		basis = Basis(Vector3.RIGHT, PI * 0.5)
	elif axis == Vector3.DOWN:
		basis = Basis(Vector3.RIGHT, PI)
	var kit = _d if detail else _k
	kit.push_xf(Transform3D(basis, pos))
	kit.cyl(key, r0, r1, h, segs, Vector3.ZERO, caps)
	kit.pop_xf()


func _tube(key: String, a: Vector3, b: Vector3, r := 0.045, segs := 8, detail := false) -> void:
	var kit = _d if detail else _k
	kit.tube(key, [a, b], r, segs)


func _bolt(pos: Vector3, axis := Vector3.RIGHT, r := 0.042) -> void:
	var basis := Basis.IDENTITY
	if axis == Vector3.RIGHT:
		basis = Basis(Vector3.BACK, -PI * 0.5)
	elif axis == Vector3.BACK:
		basis = Basis(Vector3.RIGHT, PI * 0.5)
	elif axis == Vector3.DOWN:
		basis = Basis(Vector3.RIGHT, PI)
	_d.push_xf(Transform3D(basis, pos))
	_d.cyl("steel", r, r * 0.88, 0.034, 6, Vector3.ZERO)
	_d.pop_xf()


func _build_body() -> void:
	_hull()
	_front()
	_cabin()
	_sides()
	_rear()
	_deck()
	_underbody()
	_roof_lights_geometry()


func _hull() -> void:
	# Main armoured tub, rub belt and flared platform shoulder.
	_b("paint", Vector3(4.60, 1.32, 9.30), Vector3(0, -1.96, 0.03), 0.10)
	_b("armor", Vector3(5.00, 0.52, 9.00), Vector3(0, -1.04, 0.04), 0.055)
	_b("paint", Vector3(4.70, 0.36, 6.50), Vector3(0, -0.725, 1.10), 0.045)
	# Deck support fairing: 4.64 m at the belt flares out to the 7 m platform.
	_k.prism("paint", [
		Vector2(-2.35, -0.58), Vector2(2.35, -0.58),
		Vector2(3.44, -0.235), Vector2(-3.44, -0.235),
	], 4.30, Vector3.ZERO)
	# Under-deck truss and outriggers.
	for z in [-1.55, 1.55]:
		_b("armor", Vector3(6.30, 0.13, 0.16), Vector3(0, -0.305, z), 0.02)
	for x in [-3.18, 3.18]:
		_b("armor", Vector3(0.15, 0.12, 3.55), Vector3(x, -0.305, 0), 0.02)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_tube("steel", Vector3(sx * 3.12, -0.30, sz * 1.42),
				Vector3(sx * 2.36, -1.02, sz * 1.10), 0.048, 8)
	# Skid rails under the keel.
	for x in [-0.80, 0.80]:
		_b("steel", Vector3(0.18, 0.11, 4.30), Vector3(x, -2.975, 0.15), 0.03)
		for z in [-1.7, 0.0, 1.7]:
			_b("armor", Vector3(0.30, 0.16, 0.18), Vector3(x, -2.88, z), 0.02)


func _front() -> void:
	# Nose block and hood.
	_b("paint", Vector3(4.50, 1.00, 0.65), Vector3(0, -1.72, -4.675), 0.06)
	_b("paint", Vector3(4.20, 0.14, 0.80), Vector3(0, -1.255, -4.62), 0.03)
	# Radiator intake with slats.
	_b("armor", Vector3(3.24, 0.54, 0.08), Vector3(0, -1.66, -4.99), 0.01)
	for i in 7:
		_b("steel", Vector3(3.02, 0.030, 0.05), Vector3(0, -1.90 + i * 0.075, -5.035), 0.006)
	# Bumper, push bar and tow points.
	_b("armor", Vector3(4.94, 0.42, 0.44), Vector3(0, -2.40, -4.90), 0.05)
	for x in [-1.72, -0.58, 0.58, 1.72]:
		_tube("steel", Vector3(x, -2.60, -5.08), Vector3(x, -1.28, -5.02), 0.045, 8)
	_tube("steel", Vector3(-2.18, -1.32, -5.02), Vector3(2.18, -1.32, -5.02), 0.05, 8)
	for x in [-1.35, 1.35]:
		_b("steel", Vector3(0.26, 0.14, 0.18), Vector3(x, -2.24, -5.10), 0.03)
	# Headlight pods with protection bars.
	for sx in [-1.0, 1.0]:
		_b("armor", Vector3(0.86, 0.36, 0.20), Vector3(sx * 1.80, -1.58, -5.00), 0.03)
		_k.box("lamp_w", Vector3(0.62, 0.20, 0.045), Vector3(sx * 1.80, -1.56, -5.105))
		_k.box("lamp_a", Vector3(0.14, 0.08, 0.045), Vector3(sx * 2.15, -1.56, -5.10))
		for dx in [-0.26, 0.0, 0.26]:
			_b("steel", Vector3(0.035, 0.24, 0.05), Vector3(sx * 1.80 + dx, -1.58, -5.12), 0.006)
		# Front corner marker.
		_k.box("lamp_a", Vector3(0.07, 0.12, 0.30), Vector3(sx * 2.48, -1.85, -4.55))
	# Two-tone siren horn stack on the right fender.
	for i in 2:
		_cyl("steel", 0.11, 0.17, 0.20, Vector3(1.02, -1.10 + i * 0.19, -4.32), 14, Vector3.BACK)
		_cyl("rubber", 0.17, 0.17, 0.02, Vector3(1.02, -1.10 + i * 0.19, -4.32 + 0.10), 14, Vector3.BACK)


func _cabin() -> void:
	# Cab box and sloped armoured windshield.
	_b("paint", Vector3(4.56, 1.35, 1.35), Vector3(0, -1.025, -2.875), 0.06)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(47.0))
	_k.push_xf(Transform3D(tilt, Vector3(0, -0.775, -3.95)))
	_k.box_bevel("glass", Vector3(4.26, 0.10, 1.18), Vector3.ZERO, 0.02)
	_k.pop_xf()
	# Windshield frame / A-pillars.
	for sx in [-1.0, 1.0]:
		_tube("steel", Vector3(sx * 2.15, -1.20, -4.36), Vector3(sx * 2.15, -0.35, -3.54), 0.055, 8)
		_tube("steel", Vector3(sx * 2.16, -0.33, -3.52), Vector3(sx * 2.16, -0.33, -2.24), 0.045, 8)
	_tube("steel", Vector3(-2.16, -1.225, -4.37), Vector3(2.16, -1.225, -4.37), 0.05, 8)
	_tube("steel", Vector3(-2.16, -0.345, -3.53), Vector3(2.16, -0.345, -3.53), 0.045, 8)
	# Wipers.
	for sx in [-0.75, 0.65]:
		var a := Vector3(sx - 0.28, -1.225, -4.40)
		var b := Vector3(sx + 0.22, -1.05, -4.28)
		_tube("rubber", a, b, 0.018, 5, true)
	# Side glazing + B-pillar.
	for sx in [-1.0, 1.0]:
		_k.box("glass", Vector3(0.035, 0.34, 1.05), Vector3(sx * 2.285, -0.60, -2.82))
		_tube("steel", Vector3(sx * 2.30, -0.86, -3.40), Vector3(sx * 2.30, -0.86, -2.24), 0.032, 6)
		_tube("steel", Vector3(sx * 2.30, -0.36, -3.40), Vector3(sx * 2.30, -0.36, -2.24), 0.032, 6)
		_b("steel", Vector3(0.05, 0.52, 0.06), Vector3(sx * 2.31, -0.60, -3.41), 0.01)
		# Mirror pod on a short arm.
		_tube("steel", Vector3(sx * 2.30, -0.55, -3.32), Vector3(sx * 2.46, -0.45, -3.38), 0.028, 6, true)
		_b("armor", Vector3(0.10, 0.16, 0.26), Vector3(sx * 2.49, -0.45, -3.40), 0.025, true)
		_k.box("glass", Vector3(0.02, 0.11, 0.20), Vector3(sx * 2.545, -0.45, -3.42))


func _sides() -> void:
	for sx in [-1.0, 1.0]:
		# Two doors per side with frames, handles and hinges.
		_door(sx, -3.02, 1.36)
		_door(sx, -0.72, 1.30, false)
		# Armour skirt plates with bolt rows.
		for z in [-3.95, -2.55, -1.15, 0.25, 1.65, 2.85]:
			_b("armor", Vector3(0.11, 0.56, 1.22), Vector3(sx * 2.33, -2.34, z), 0.022)
			for dz in [-0.40, 0.40]:
				_bolt(Vector3(sx * 2.395, -2.50, z + dz), Vector3(sx, 0, 0), 0.038)
		# Brush rail and mounts.
		_tube("steel", Vector3(sx * 2.46, -2.06, -4.10), Vector3(sx * 2.46, -2.06, 4.10), 0.043, 8, true)
		for z in [-3.5, -1.2, 1.1, 3.4]:
			_tube("armor", Vector3(sx * 2.33, -2.06, z), Vector3(sx * 2.46, -2.06, z), 0.032, 6, true)
		# Alternating side strobes on the belt line.
		var key := "alert_a" if sx < 0.0 else "alert_b"
		_k.box(key, Vector3(0.045, 0.075, 0.92), Vector3(sx * 2.505, -0.86, -0.55))
		_k.box(key, Vector3(0.045, 0.06, 0.34), Vector3(sx * 2.505, -0.86, 2.55))
		# Side step under the front door.
		_b("steel", Vector3(0.55, 0.08, 1.30), Vector3(sx * 2.28, -2.58, -2.55), 0.02)
		# Small equipment box on the rear flank.
		_b("armor", Vector3(0.16, 0.34, 0.62), Vector3(sx * 2.38, -1.55, 1.95), 0.03, true)
		_k.box("lamp_a", Vector3(0.03, 0.07, 0.07), Vector3(sx * 2.47, -1.45, 2.18))


func _door(sx: float, zc: float, w: float, emblem := true) -> void:
	var x := sx * 2.315
	_b("livery", Vector3(0.075, 1.00, w), Vector3(x, -1.78, zc), 0.022)
	# Frame strips.
	for dz in [-w * 0.5, w * 0.5]:
		_b("steel", Vector3(0.045, 1.02, 0.045), Vector3(x + sx * 0.02, -1.78, zc + dz), 0.008, true)
	for dy in [-0.51, 0.51]:
		_b("steel", Vector3(0.045, 0.045, w), Vector3(x + sx * 0.02, -1.78 + dy, zc), 0.008, true)
	# Window in the upper door panel.
	_k.box("glass", Vector3(0.03, 0.27, w * 0.62), Vector3(x + sx * 0.048, -1.335, zc))
	_k.box("rubber", Vector3(0.035, 0.035, w * 0.64), Vector3(x + sx * 0.05, -1.20, zc))
	# Handle + hinges.
	_b("steel", Vector3(0.055, 0.065, 0.22), Vector3(x + sx * 0.065, -1.80, zc + w * 0.30), 0.012, true)
	for dz in [-w * 0.42, w * 0.42]:
		_cyl("steel", 0.030, 0.030, 0.16, Vector3(x + sx * 0.05, -1.92, zc + dz), 8, Vector3.UP, true)
	# Door emblem: a steel ring with a gold pin.
	if emblem:
		var angle := -sx * PI * 0.5
		_d.push_xf(Transform3D(Basis(Vector3.BACK, angle), Vector3(x + sx * 0.06, -1.70, zc - w * 0.18)))
		_d.torus("steel", 0.115, 0.017, 18, 6, Vector3.ZERO)
		_d.pop_xf()
		_k.box("lamp_a", Vector3(0.015, 0.045, 0.045), Vector3(x + sx * 0.065, -1.70, zc - w * 0.18))


func _rear() -> void:
	# Engine deck, radiator grille and side intakes.
	_b("paint", Vector3(4.70, 0.78, 2.55), Vector3(0, -0.60, 3.32), 0.06)
	_b("armor", Vector3(3.34, 0.07, 1.26), Vector3(0, -0.205, 3.24), 0.012)
	for i in 10:
		_b("steel", Vector3(3.12, 0.022, 0.055), Vector3(0, -0.19, 2.78 + i * 0.108), 0.005)
	for sx in [-1.0, 1.0]:
		_b("armor", Vector3(0.12, 0.52, 1.95), Vector3(sx * 2.36, -0.62, 3.32), 0.02)
		for i in 5:
			_b("steel", Vector3(0.05, 0.34, 0.055), Vector3(sx * 2.43, -0.62, 2.58 + i * 0.36), 0.006)
		# Vertical tail lamp cluster.
		_b("armor", Vector3(0.30, 0.66, 0.10), Vector3(sx * 2.02, -1.30, 4.62), 0.02)
		_k.box("lamp_r", Vector3(0.19, 0.50, 0.045), Vector3(sx * 2.02, -1.30, 4.685))
		_k.box("alert_a", Vector3(0.16, 0.10, 0.045), Vector3(sx * 2.02, -0.92, 4.685))
		# Rear tie-down / bumperette.
		_b("steel", Vector3(0.34, 0.20, 0.24), Vector3(sx * 1.55, -2.42, 4.78), 0.02, true)
	# Rear face armour and step.
	_b("armor", Vector3(4.60, 1.28, 0.18), Vector3(0, -1.56, 4.60), 0.03)
	_b("steel", Vector3(2.40, 0.10, 0.42), Vector3(0, -2.55, 4.72), 0.02)
	# Licence / unit plate.
	_b("armor", Vector3(0.72, 0.24, 0.05), Vector3(0, -2.08, 4.72), 0.012)
	_k.box("lamp_a", Vector3(0.54, 0.06, 0.03), Vector3(0, -2.14, 4.755))
	# Rear main thruster: oversized bell, gimbal ring, glow throat.
	var tz := 4.55
	_k.push_xf(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -1.55, tz)))
	_k.lathe("armor", [
		Vector2(0.60, -0.52), Vector2(0.86, -0.30), Vector2(0.94, 0.06),
		Vector2(0.90, 0.34), Vector2(0.78, 0.46),
	], 32, Vector3.ZERO)
	_k.lathe("steel", [
		Vector2(0.74, 0.44), Vector2(0.83, 0.50), Vector2(0.86, 0.54),
	], 32, Vector3.ZERO, TAU, 0.0, false)
	_k.lathe("rubber", [
		Vector2(0.70, 0.45), Vector2(0.70, 0.50),
	], 32, Vector3.ZERO, TAU, 0.0, false)
	_k.pop_xf()
	_k.push_xf(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -1.55, 5.015)))
	_k.cyl("glow", 0.62, 0.62, 0.02, 32, Vector3.ZERO)
	_k.pop_xf()
	# Gimbal ring around the nozzle.
	_k.push_xf(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -1.55, 4.86)))
	_k.torus("steel", 0.88, 0.055, 32, 8, Vector3.ZERO)
	_k.torus("flame_ring", 0.74, 0.028, 32, 6, Vector3.ZERO)
	_k.pop_xf()
	# Gimbal actuators.
	for sx in [-1.0, 1.0]:
		_tube("steel", Vector3(sx * 1.02, -1.20, 4.34), Vector3(sx * 0.78, -1.55, 4.76), 0.05, 8)
		_tube("steel", Vector3(sx * 1.02, -1.90, 4.34), Vector3(sx * 0.78, -1.55, 4.76), 0.05, 8)


func _deck() -> void:
	# The walkable platform. Top face is exactly y = 0.
	_b("deck", Vector3(DECK_HX * 2.0, 0.22, DECK_HZ * 2.0), Vector3(0, -0.11, 0), 0.045)
	# Edge trim and kick plate.
	for sx in [-1.0, 1.0]:
		_b("steel", Vector3(0.06, 0.10, 4.04), Vector3(sx * 3.49, -0.20, 0), 0.012)
		_b("armor", Vector3(0.05, 0.085, 3.96), Vector3(sx * 3.465, 0.038, 0), 0.010)
	for sz in [-1.0, 1.0]:
		_b("steel", Vector3(7.04, 0.10, 0.06), Vector3(0, -0.20, sz * 2.01), 0.012)
		_b("armor", Vector3(6.94, 0.085, 0.05), Vector3(0, 0.038, sz * 1.965), 0.010)
	# Amber perimeter strip under the rim (visibility from below).
	for sx in [-1.0, 1.0]:
		_k.box("lamp_a", Vector3(0.035, 0.045, 3.70), Vector3(sx * 3.515, -0.245, 0))
	for sz in [-1.0, 1.0]:
		_k.box("lamp_a", Vector3(6.60, 0.045, 0.035), Vector3(0, -0.245, sz * 2.025))
	# Low guard rail: perimeter posts + side rails, with open front/rear centres.
	for sx in [-1.0, 1.0]:
		for z in [-1.90, -0.63, 0.63, 1.90]:
			_cyl("steel", 0.030, 0.030, 0.40, Vector3(sx * 3.455, 0.0, z), 8, Vector3.UP, true)
			_cyl("steel", 0.052, 0.045, 0.035, Vector3(sx * 3.455, 0.0, z), 8, Vector3.UP, true)
		_d.tube("steel", [Vector3(sx * 3.455, 0.36, -1.90), Vector3(sx * 3.455, 0.36, 1.90)], 0.028, 6)
		_d.tube("steel", [Vector3(sx * 3.455, 0.20, -1.90), Vector3(sx * 3.455, 0.20, 1.90)], 0.020, 6)
		for z in [-1.82, 1.82]:
			_d.tube("steel", [Vector3(sx * 3.455, 0.0, z), Vector3(sx * 3.395, 0.40, z)], 0.026, 6)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			_cyl("steel", 0.030, 0.030, 0.36, Vector3(sx * 3.42, 0.0, sz * 1.955), 8, Vector3.UP, true)
		# Corner returns, leaving the centre open for boarding.
		for sx in [-1.0, 1.0]:
			_d.tube("steel", [Vector3(sx * 3.395, 0.36, sz * 1.82), Vector3(sx * 2.60, 0.36, sz * 1.93)], 0.026, 6)
	# Flush tie-down rings and corner strobes.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_k.push_xf(Transform3D(Basis.IDENTITY, Vector3(sx * 2.98, 0.012, sz * 1.58)))
			_k.torus("steel", 0.085, 0.016, 14, 5, Vector3.ZERO)
			_k.pop_xf()
			_k.box("alert_a" if sx * sz < 0.0 else "alert_b", Vector3(0.15, 0.030, 0.10),
				Vector3(sx * 3.34, 0.020, sz * 1.83))
	# Central service hatch (flush, no trip hazard).
	_b("armor", Vector3(1.10, 0.020, 1.10), Vector3(0, 0.004, 0), 0.006)
	_b("steel", Vector3(0.94, 0.018, 0.94), Vector3(0, 0.016, 0), 0.006)
	_b("steel", Vector3(0.26, 0.018, 0.06), Vector3(0, 0.026, 0.30), 0.005, true)


func _underbody() -> void:
	# Keel, tanks and cable runs.
	_b("armor", Vector3(2.60, 0.34, 7.40), Vector3(0, -2.77, 0.10), 0.06)
	for sx in [-1.0, 1.0]:
		_cyl("armor", 0.20, 0.20, 2.20, Vector3(sx * 0.78, -2.90, -0.90), 14, Vector3.BACK)
		_tube("rubber", Vector3(sx * 1.12, -2.72, -3.10), Vector3(sx * 1.12, -2.72, 2.80), 0.035, 6, true)
	# Annular hover pods: duct, hub, plasma ring, three struts.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c := Vector3(sx * RING_X, RING_Y, sz * RING_Z)
			_k.torus("armor", 0.62, 0.125, 26, 8, c)
			_cyl("armor", 0.50, 0.50, 0.17, c + Vector3(0, 0.06, 0), 20, Vector3.UP)
			_cyl("armor", 0.50, 0.50, 0.17, c + Vector3(0, -0.10, 0), 20, Vector3.DOWN)
			_k.push_xf(Transform3D(Basis.IDENTITY, c + Vector3(0, -0.20, 0)))
			_k.torus("flame_ring", 0.50, 0.030, 24, 6, Vector3.ZERO)
			_k.pop_xf()
			_cyl("steel", 0.15, 0.10, 0.30, c + Vector3(0, 0.06, 0), 12, Vector3.UP)
			for a in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
				var p := c + Vector3(cos(a) * 0.58, 0.16, sin(a) * 0.58)
				_tube("steel", p, p + Vector3(0, 0.26, 0), 0.035, 6, true)
	# Underbody strobes: long flank bars, belly cross bars and a central beacon.
	for sx in [-1.0, 1.0]:
		_b("armor", Vector3(0.26, 0.10, 4.55), Vector3(sx * 2.10, -2.665, 0.05), 0.02)
		_k.box("under_a" if sx < 0.0 else "under_b", Vector3(0.22, 0.040, 4.34),
			Vector3(sx * 2.10, -2.726, 0.05))
		for z in [-1.85, 1.95]:
			_b("armor", Vector3(0.20, 0.22, 0.20), Vector3(sx * 2.10, -2.60, z), 0.02, true)
	for sz in [-1.0, 1.0]:
		_b("armor", Vector3(2.70, 0.09, 0.22), Vector3(0, -2.935, sz * 1.30), 0.02)
		_k.box("under_b" if sz < 0.0 else "under_a", Vector3(2.58, 0.038, 0.17),
			Vector3(0, -2.981, sz * 1.30))
	_b("armor", Vector3(0.52, 0.16, 0.52), Vector3(0, -2.92, 0.05), 0.03)
	_k.box("under_a", Vector3(0.42, 0.036, 0.42), Vector3(0, -3.000, 0.05))
	# Downward flood lens behind the front axle.
	_b("armor", Vector3(0.70, 0.16, 0.34), Vector3(0, -2.95, -3.30), 0.03)
	_k.box("under_b", Vector3(0.62, 0.036, 0.28), Vector3(0, -3.029, -3.30))


func _roof_lights_geometry() -> void:
	# Front light bar on the cab roof, ahead of the deck (deck starts at z=-2).
	_b("armor", Vector3(3.44, 0.15, 0.30), Vector3(0, -0.275, -3.02), 0.03)
	for i in 6:
		var x := -1.42 + i * 0.568
		_k.box("alert_a" if i % 2 == 0 else "alert_b", Vector3(0.46, 0.095, 0.235),
			Vector3(x, -0.180, -3.02))
	for sx in [-1.0, 1.0]:
		_k.box("lamp_w", Vector3(0.11, 0.085, 0.235), Vector3(sx * 1.615, -0.180, -3.02))
		_b("steel", Vector3(0.16, 0.12, 0.32), Vector3(sx * 1.73, -0.30, -3.02), 0.02)
		# Low feet lift the bar off the roof for a visible silhouette.
		for dz in [-0.11, 0.11]:
			_b("steel", Vector3(0.09, 0.055, 0.06), Vector3(sx * 1.30, -0.33, -3.02 + dz), 0.01, true)
	# Searchlight pods flanking the bar on the cab roof.
	for sx in [-1.0, 1.0]:
		_b("armor", Vector3(0.26, 0.26, 0.24), Vector3(sx * 2.06, -0.21, -3.30), 0.03)
		_cyl("steel", 0.175, 0.175, 0.16, Vector3(sx * 2.06, -0.21, -3.40), 18, Vector3.BACK)
		_cyl("lamp_w", 0.155, 0.155, 0.02, Vector3(sx * 2.06, -0.21, -3.485), 18, Vector3.BACK)
		_tube("steel", Vector3(sx * 2.06, -0.34, -3.30), Vector3(sx * 2.06, -0.28, -3.30), 0.035, 6, true)
	# Rear rotating beacons on the engine cover, behind the walkable deck.
	for sx in [-1.0, 1.0]:
		_cyl("armor", 0.17, 0.14, 0.10, Vector3(sx * 1.88, -0.20, 3.16), 16)
		_cyl("steel", 0.055, 0.055, 0.22, Vector3(sx * 1.88, -0.10, 3.16), 8)
		_cyl("alert_a" if sx < 0.0 else "alert_b", 0.145, 0.135, 0.22,
			Vector3(sx * 1.88, 0.12, 3.16), 16)
		_cyl("armor", 0.15, 0.09, 0.055, Vector3(sx * 1.88, 0.34, 3.16), 16)
	# Twin whip antennas on the rear corners.
	for sx in [-1.0, 1.0]:
		_cyl("armor", 0.075, 0.065, 0.10, Vector3(sx * 2.14, -0.21, 4.12), 10)
		_tube("steel", Vector3(sx * 2.14, -0.12, 4.12), Vector3(sx * 2.24, 1.42, 4.36), 0.017, 4, true)
		_tube("steel", Vector3(sx * 2.24, 1.42, 4.36), Vector3(sx * 2.28, 1.90, 4.42), 0.012, 4, true)
	# Blade antenna on the cab roof.
	_b("steel", Vector3(0.05, 0.34, 0.16), Vector3(-1.55, -0.18, -2.90), 0.012, true)


const BLOCK_GLYPHS := {
	"P": ["###", "#.#", "###", "#..", "#.."],
	"O": ["###", "#.#", "#.#", "#.#", "###"],
	"L": ["#..", "#..", "#..", "#..", "###"],
	"I": ["###", ".#.", ".#.", ".#.", "###"],
	"C": ["###", "#..", "#..", "#..", "###"],
	"E": ["###", "#..", "##.", "#..", "###"],
}


## 3x5 block lettering for the doors and the roof deck. Cells are merged into
## the shared detail kit, so all letters cost a single draw call.
func _block_text(text: String, basis: Basis, origin: Vector3, cell: float,
		depth: float, key: String) -> void:
	var cursor := 0.0
	var gap := cell * 1.15
	for i in text.length():
		var glyph: Array = BLOCK_GLYPHS.get(text[i], [])
		for row in glyph.size():
			var row_str: String = glyph[row]
			for col in row_str.length():
				if row_str[col] != "#":
					continue
				var p := origin + basis * Vector3(
					cursor + (col + 0.5) * cell,
					-(row + 0.5) * cell,
					0.0)
				_d.push_xf(Transform3D(basis, p))
				_d.box(key, Vector3(cell, cell, depth), Vector3.ZERO)
				_d.pop_xf()
		cursor += cell * 3.0 + gap


func _build_detail() -> void:
	# "POLICE" on the white rear door, reading left-to-right on both flanks.
	for sx in [-1.0, 1.0]:
		var dir: float = -sx
		var total: float = 3.0 * 0.045 * 6.0 + 1.15 * 0.045 * 5.0
		var start: float = -0.72 + sx * total * 0.5
		var basis := Basis(Vector3(0.0, 0.0, dir), Vector3.UP, Vector3(-dir, 0.0, 0.0))
		_block_text("POLICE", basis, Vector3(sx * 2.353, -1.62, start), 0.045, 0.014, "armor")
	# Flush white "POLICE" on the walkable deck (6 mm proud, no trip hazard).
	_block_text("POLICE", Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP),
		Vector3(-0.715, 0.004, -1.48), 0.060, 0.008, "livery")

	# Wipers, hinges, bolts and small greebles live in the LOD1-hidden kit.
	# Extra deck greebles that should disappear at distance.
	for sx in [-1.0, 1.0]:
		for z in [-1.20, 0.0, 1.20]:
			_cyl("steel", 0.045, 0.038, 0.028, Vector3(sx * 3.10, 0.014, z), 8, Vector3.UP, true)
	# Rear equipment rack under the engine deck.
	for i in 4:
		_tube("steel", Vector3(-1.9 + i * 1.27, -2.62, 4.20),
			Vector3(-1.9 + i * 1.27, -2.30, 4.20), 0.028, 6, true)
	# Fuel caps and service ports on the flanks.
	for sx in [-1.0, 1.0]:
		_cyl("steel", 0.13, 0.13, 0.035, Vector3(sx * 2.50, -1.10, 2.55), 14, Vector3.RIGHT, true)
		_cyl("rubber", 0.09, 0.09, 0.045, Vector3(sx * 2.51, -1.10, 2.55), 12, Vector3.RIGHT, true)
	# Small red/amber marker lamps along the belt.
	for sx in [-1.0, 1.0]:
		for z in [-3.4, -1.5, 0.5, 2.4]:
			_k.box("lamp_a", Vector3(0.025, 0.05, 0.10), Vector3(sx * 2.512, -1.20, z))


func _build_thruster_flames() -> void:
	# Ring jets: four cones baked into two meshes. The node is rotated so the
	# local +Z axis points down; vertex() in flame.gdshader throttles length.
	var ring_kit = Kit.new(20261203)
	ring_kit.material("flame_outer", _mats["flame_outer"])
	ring_kit.material("flame_inner", _mats["flame_inner"])
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var origin := Vector3(sx * RING_X, sz * RING_Z, 0.0)
			ring_kit.flame_cone("flame_outer", 0.30, 0.86, 20, 4, origin)
			ring_kit.flame_cone("flame_inner", 0.15, 0.60, 16, 3, origin)
	var ring_node: Node3D = ring_kit.commit(_flames, "RingJets", false)
	ring_node.position = Vector3(0, RING_Y - 0.20, 0)
	ring_node.rotation_degrees = Vector3(90, 0, 0)

	# Tail main jet: longer and fatter than the ring jets.
	var tail_kit = Kit.new(20261204)
	tail_kit.material("flame_outer", _mats["flame_outer"])
	tail_kit.material("flame_inner", _mats["flame_inner"])
	tail_kit.flame_cone("flame_outer", 0.54, 3.30, 24, 5, Vector3.ZERO)
	tail_kit.flame_cone("flame_inner", 0.23, 2.55, 20, 4, Vector3.ZERO)
	var tail_node: Node3D = tail_kit.commit(_flames, "TailJet", false)
	tail_node.position = Vector3(0, -1.55, 5.03)


func _build_lights() -> void:
	# Two forward spotlights (the actual light sources for the searchlight pods).
	for sx in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.name = "Searchlight_%s" % ("L" if sx < 0.0 else "R")
		spot.position = Vector3(sx * 2.06, -0.21, -3.49)
		spot.rotation_degrees = Vector3(-7.0, -sx * 5.0, 0.0)
		spot.light_color = Color(0.78, 0.88, 1.0)
		spot.light_energy = 4.0
		spot.spot_range = 30.0
		spot.spot_angle = 26.0
		spot.spot_attenuation = 1.4
		spot.shadow_enabled = false
		spot.distance_fade_enabled = true
		spot.distance_fade_begin = 55.0
		spot.distance_fade_length = 25.0
		_lights.add_child(spot)
		_spots.append(spot)

	# Underbody hazard wash: fixed red omnis that pulse with the strobe.
	for sx in [-1.0, 1.0]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(sx * 1.9, -2.42, 0.1)
		lamp.light_color = Color(1.0, 0.06, 0.03)
		lamp.omni_range = 6.4
		lamp.omni_attenuation = 1.5
		lamp.light_energy = 0.0
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 40.0
		lamp.distance_fade_length = 20.0
		_lights.add_child(lamp)
		_under_lights.append([lamp, 7.0])

	# Rear beacon wash.
	var beacon := OmniLight3D.new()
	beacon.position = Vector3(0, 0.20, 3.16)
	beacon.light_color = alert_color
	beacon.omni_range = 6.0
	beacon.omni_attenuation = 1.5
	beacon.light_energy = 0.0
	beacon.shadow_enabled = false
	beacon.distance_fade_enabled = true
	beacon.distance_fade_begin = 45.0
	beacon.distance_fade_length = 20.0
	_lights.add_child(beacon)
	_alert_lights.append([beacon, 1.6])

	# Tail thruster bounce.
	_tail_light = OmniLight3D.new()
	_tail_light.position = Vector3(0, -1.55, 5.65)
	_tail_light.light_color = Color(0.48, 0.72, 1.0)
	_tail_light.omni_range = 5.5
	_tail_light.omni_attenuation = 1.7
	_tail_light.light_energy = 1.2
	_tail_light.shadow_enabled = false
	_tail_light.distance_fade_enabled = true
	_tail_light.distance_fade_begin = 50.0
	_tail_light.distance_fade_length = 20.0
	_lights.add_child(_tail_light)


# ---------------------------------------------------------------- public API

func set_engine(power: float) -> void:
	_engine = clampf(power, 0.0, 1.0)
	if not _built:
		return
	var p := _engine
	_mats["flame_outer"].set_shader_parameter("power", p)
	_mats["flame_outer"].set_shader_parameter("flow_len", lerpf(0.10, 1.0, p))
	_mats["flame_outer"].set_shader_parameter("intensity", lerpf(0.35, 1.20, p))
	_mats["flame_inner"].set_shader_parameter("power", p)
	_mats["flame_inner"].set_shader_parameter("flow_len", lerpf(0.10, 1.0, p))
	_mats["flame_inner"].set_shader_parameter("intensity", lerpf(0.55, 1.85, p))
	_mats["flame_ring"].set_shader_parameter("power", p)
	_tail_glow_mat.set_shader_parameter("strength", lerpf(0.20, 1.25, p))
	if _tail_light != null:
		_tail_light.light_energy = 0.15 + p * 1.9


func set_lod(level: int) -> void:
	_lod = clampi(level, 0, 1)
	if not _built:
		return
	if _detail != null:
		_detail.visible = _lod == 0
	for spot in _spots:
		spot.visible = _lod == 0
	if _body != null:
		for child in _body.get_children():
			if child is MeshInstance3D:
				child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _lod == 0 \
						else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_alert_color(color: Color) -> void:
	alert_color = color
	for m in _alert_mats:
		m.set_shader_parameter("alert_color", color)
	for entry in _alert_lights:
		var lamp: OmniLight3D = entry[0]
		lamp.light_color = color
	if _tail_light != null:
		pass


func set_alert(on: bool) -> void:
	alert_on = on
	for m in _alert_mats:
		m.set_shader_parameter("alert_on", 1.0 if on else 0.0)
	for m in _under_mats:
		m.set_shader_parameter("alert_on", 1.0 if on else 0.0)
	if not on:
		for entry in _alert_lights:
			var lamp: OmniLight3D = entry[0]
			lamp.light_energy = 0.0
		for entry in _under_lights:
			var lamp: OmniLight3D = entry[0]
			lamp.light_energy = 0.0


func get_alert_pulse() -> float:
	var c := fmod(_alert_t, 1.0)
	var p1 := smoothstep(0.0, 0.028, c) * (1.0 - smoothstep(0.075, 0.135, c))
	var p2 := smoothstep(0.190, 0.218, c) * (1.0 - smoothstep(0.275, 0.335, c))
	return maxf(p1, p2)


## Freeze the strobe on a given cycle time. Preview/still capture helper: the
## shader and the wash lights stay in sync, so a screenshot can guarantee the
## pulse is visible without changing the runtime behaviour.
func freeze_alert(t: float) -> void:
	_alert_frozen = true
	_alert_t = t
	_apply_alert_frame()


func resume_alert() -> void:
	_alert_frozen = false


func _apply_alert_frame() -> void:
	for m in _alert_mats:
		m.set_shader_parameter("alert_time", _alert_t)
	for m in _under_mats:
		m.set_shader_parameter("alert_time", _alert_t)
	var pulse := get_alert_pulse()
	for entry in _alert_lights:
		var lamp: OmniLight3D = entry[0]
		var base: float = entry[1]
		lamp.light_energy = base * pulse if alert_on else 0.0
	for entry in _under_lights:
		var lamp: OmniLight3D = entry[0]
		var base: float = entry[1]
		lamp.light_energy = base * pulse if alert_on else 0.0


func get_triangle_count() -> int:
	return _tri_total


func get_far_mesh() -> Mesh:
	return null


func _process(delta: float) -> void:
	_time += delta
	if not _alert_frozen:
		_alert_t += delta * alert_rate
	_apply_alert_frame()
	if _tail_light != null:
		_tail_light.light_energy = (0.15 + _engine * 1.9) * (0.88 + 0.12 * sin(_time * 41.0))
