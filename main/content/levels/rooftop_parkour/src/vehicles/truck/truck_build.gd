extends RefCounted
## Procedural builder for the heavy hauler.
##
## Layout (metres, root = deck top centre, local -Z = forward):
##   deck     z -8.0 .. +8.0, x +-3.5, top y = 0
##   cargo    z -8.0 .. +6.2, y -4.35 .. -0.32
##   cab      z -9.4 .. -8.0, y -5.1 .. -1.2 (cab-over nose under the deck lip)
##   pods     two vertical cylinders x +-2.15, z +8.0, r 1.42, y -1.05 .. -5.35
## The pods hang from the rear deck on visible booms, separated from the hull.

const Kit = preload("res://rooftop_parkour/src/vehicles/truck/mesh_kit.gd")
const SurfaceNormal = preload("res://rooftop_parkour/src/vehicles/truck/surface_normal.gd")

const SHADER_PAINT = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_paint.gdshader")
const SHADER_METAL = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_metal.gdshader")
const SHADER_GLASS = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_glass.gdshader")
const SHADER_EMISSIVE = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_light.gdshader")
const SHADER_FLAME = preload("res://rooftop_parkour/src/vehicles/common/gfx/vehicle_flame.gdshader")

const DECK_X := 3.5
const DECK_Z0 := -8.0
const DECK_Z1 := 8.0
const BODY_Z1 := 6.2
const BODY_BOTTOM := -4.35
const POD_X := 2.9
const POD_Z := 8.0
const POD_TOP := -1.05
const POD_R := 1.42
const NOZZLE_Y := -5.62

var kit
var mats: Dictionary = {}
var normal_tex: Texture2D
var flame_mats: Dictionary = {}
var flame_roots: Array = []
var pod_lights: Array = []
var headlights: Array = []
var main_meshes: Array = []
var detail_meshes: Array = []
var tri_main := 0
var tri_detail := 0
var tri_flames := 0


func build(root: Node3D, deck: Node3D, flames_parent: Node3D) -> Dictionary:
	normal_tex = SurfaceNormal.texture()
	_make_materials()
	kit = Kit.new(20261130)
	for key in mats:
		kit.material(key, mats[key])

	_build_deck()
	_build_cargo_body()
	_build_cab()
	_build_underbody()
	_build_rear_frame()
	_build_pods()

	var made: Array = kit.commit(root, "")
	for mi in made:
		if String(mi.name).ends_with("Detail"):
			detail_meshes.append(mi)
		else:
			main_meshes.append(mi)
	tri_main = kit.tris_main
	tri_detail = kit.tris_detail

	_build_flames(flames_parent)
	_build_lights(root)
	return {
		"detail_meshes": detail_meshes,
		"main_meshes": main_meshes,
		"flame_roots": flame_roots,
		"flame_mats": flame_mats,
		"pod_lights": pod_lights,
		"headlights": headlights,
		"tris_main": tri_main,
		"tris_detail": tri_detail,
		"tris_flames": tri_flames,
	}


# ------------------------------------------------------------------ materials
func _paint(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER_PAINT
	m.set_shader_parameter("style", 3)
	m.set_shader_parameter("normal_tex", normal_tex)
	m.set_shader_parameter("use_vertex_color", true)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _metal(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER_METAL
	m.set_shader_parameter("style", 0)
	m.set_shader_parameter("normal_tex", normal_tex)
	var alias := {"rough_base": "roughness_base", "metal_amount": "metallic_base",
		"brushed": "brushed_strength"}
	for k in params:
		m.set_shader_parameter(alias.get(k, k), params[k])
	return m


func _emissive(color: Color, energy: float, blink := 0.0, depth := 0.0,
		rings := 9.0, seed := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER_EMISSIVE
	m.set_shader_parameter("style", 3)
	m.set_shader_parameter("tint", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("blink_rate", blink)
	m.set_shader_parameter("blink_depth", depth)
	m.set_shader_parameter("lens_rings", rings)
	m.set_shader_parameter("seed", seed)
	return m


func _make_materials() -> void:
	mats["paint"] = _paint({
		"normal_scale": 0.3, "normal_depth": 0.24, "paint_col": Color("3d4850"), "wear": 0.62, "rust_amount": 0.7,
		"oil_grime": 0.6, "rough_base": 0.5, "metal_base": 0.12,
		"seed": 0.21, "scale": 1.0, "pattern": 0,
	})
	mats["paint_light"] = _paint({
		"normal_scale": 0.3, "normal_depth": 0.24, "paint_col": Color("4c5a62"), "wear": 0.5, "rust_amount": 0.4,
		"oil_grime": 0.42, "rough_base": 0.46, "metal_base": 0.16,
		"seed": 0.63, "scale": 1.0, "pattern": 0,
	})
	mats["paint_accent"] = _paint({
		"normal_scale": 0.4, "normal_depth": 0.4, "paint_col": Color("7a4526"), "wear": 0.8, "rust_amount": 0.65,
		"oil_grime": 0.6, "rough_base": 0.46, "metal_base": 0.28,
		"seed": 0.44, "scale": 1.0, "pattern": 0,
	})
	mats["paint_dark"] = _paint({
		"normal_scale": 0.4, "normal_depth": 0.4, "paint_col": Color("242a2e"), "wear": 0.45, "rust_amount": 0.4,
		"oil_grime": 0.5, "rough_base": 0.48, "metal_base": 0.4,
		"seed": 0.77, "scale": 1.0, "pattern": 0,
	})
	mats["deck"] = _paint({
		"normal_scale": 0.6, "normal_depth": 0.5, "paint_col": Color("3a4248"), "wear": 0.9, "rust_amount": 0.7,
		"oil_grime": 0.75, "rough_base": 0.5, "metal_base": 0.42,
		"seed": 0.12, "scale": 1.0, "pattern": 1,
	})
	mats["deck_dark"] = _paint({
		"normal_scale": 0.6, "normal_depth": 0.5, "paint_col": Color("2c3237"), "wear": 0.95, "rust_amount": 0.8,
		"oil_grime": 0.8, "rough_base": 0.55, "metal_base": 0.38,
		"seed": 0.35, "scale": 1.0, "pattern": 1,
	})
	mats["hazard"] = _paint({
		"normal_scale": 0.5, "normal_depth": 0.45, "paint_col": Color("7a4a1e"), "accent_col": Color("b06a2a"),
		"wear": 0.75, "rust_amount": 0.5, "oil_grime": 0.5,
		"rough_base": 0.5, "metal_base": 0.2, "seed": 0.58,
		"scale": 1.0, "pattern": 2,
	})
	mats["rubber"] = _paint({
		"normal_scale": 0.8, "normal_depth": 0.45, "paint_col": Color("121417"), "wear": 0.4, "rust_amount": 0.0,
		"oil_grime": 0.2, "rough_base": 0.86, "metal_base": 0.02,
		"seed": 0.9, "scale": 1.0, "pattern": 3,
	})
	mats["steel"] = _metal({
		"normal_scale": 0.5, "normal_depth": 0.55, "tint": Color("8b949b"), "rust_amount": 0.34, "oil_grime": 0.4,
		"rough_base": 0.36, "metal_amount": 0.92, "brushed": 0.7, "seed": 0.3,
	})
	mats["dark"] = _metal({
		"normal_scale": 0.5, "normal_depth": 0.55, "tint": Color("363c41"), "rust_amount": 0.42, "oil_grime": 0.55,
		"rough_base": 0.48, "metal_amount": 0.88, "brushed": 0.45, "seed": 0.52,
	})
	mats["gunmetal"] = _metal({
		"normal_scale": 0.5, "normal_depth": 0.55, "tint": Color("4d565e"), "rust_amount": 0.25, "oil_grime": 0.35,
		"rough_base": 0.32, "metal_amount": 0.95, "brushed": 0.55, "seed": 0.68,
	})
	mats["copper"] = _metal({
		"tint": Color("8f5633"), "rust_amount": 0.2, "oil_grime": 0.35,
		"rough_base": 0.3, "metal_amount": 0.9, "brushed": 0.3, "seed": 0.84,
	})
	mats["pod"] = _metal({
		"normal_scale": 0.42, "normal_depth": 0.24, "tint": Color("7d858c"), "rust_amount": 0.36, "oil_grime": 0.65,
		"rough_base": 0.52, "metal_amount": 0.74, "brushed": 0.28,
		"heat_amount": 0.75, "seed": 0.17,
	})
	mats["nozzle"] = _metal({
		"normal_scale": 0.55, "normal_depth": 0.4, "tint": Color("2a2e33"), "rust_amount": 0.3, "oil_grime": 0.7,
		"rough_base": 0.45, "metal_amount": 0.95, "brushed": 0.25,
		"heat_amount": 1.0, "seed": 0.41,
	})
	mats["chrome"] = _metal({
		"tint": Color("c2cbd1"), "rust_amount": 0.06, "oil_grime": 0.15,
		"rough_base": 0.12, "metal_amount": 1.0, "brushed": 0.25, "seed": 0.95,
	})
	var glass := ShaderMaterial.new()
	glass.shader = SHADER_GLASS
	glass.set_shader_parameter("style", 3)
	glass.set_shader_parameter("normal_tex", normal_tex)
	glass.set_shader_parameter("seed", 0.37)
	mats["glass"] = glass
	mats["lamp_white"] = _emissive(Color("dcefff"), 4.2, 0.0, 0.0, 5.0, 0.1)
	mats["lamp_amber"] = _emissive(Color("ff9d45"), 3.6, 1.4, 0.35, 7.0, 0.4)
	mats["lamp_red"] = _emissive(Color("ff2c1e"), 4.2, 2.2, 0.8, 8.0, 0.7)
	mats["lamp_blue"] = _emissive(Color("9fdcff"), 5.0, 0.0, 0.0, 12.0, 0.2)
	mats["nozzle_glow"] = _emissive(Color("ffe0b8"), 0.8, 0.0, 0.0, 10.0, 0.5)

	for layer in [0.0, 0.5, 1.0]:
		var fm := ShaderMaterial.new()
		fm.shader = SHADER_FLAME
		fm.set_shader_parameter("style", 0)
		fm.set_shader_parameter("layer", layer)
		fm.set_shader_parameter("seed", 0.3 + layer)
		fm.set_shader_parameter("power", 0.7)
		fm.set_shader_parameter("outer_col", Color("ff3c04"))
		fm.set_shader_parameter("mid_col", Color("ffa028"))
		fm.set_shader_parameter("energy", 3.2 if layer < 0.6 else 8.0)
		if layer >= 0.99:
			fm.set_shader_parameter("core_col", Color("fff0d8"))
			fm.set_shader_parameter("mid_col", Color("ffe0b0"))
		fm.set_shader_parameter("core_color", fm.get_shader_parameter("core_col"))
		fm.set_shader_parameter("sheath_color", fm.get_shader_parameter("mid_col"))
		fm.set_shader_parameter("outer_color", fm.get_shader_parameter("outer_col"))
		fm.set_shader_parameter("speed", 11.0 + layer * 4.0)
		flame_mats[layer] = fm


# -------------------------------------------------------------------- helpers
func _b(key: String, size: Vector3, pos: Vector3, bevel := 0.03,
		wear := 1.0, detail := false, seed_value := -1.0) -> void:
	kit.begin(seed_value, wear, detail)
	kit.box_bevel(key, size, pos, bevel)


func _cyl(key: String, r0: float, r1: float, h: float, segs: int, pos: Vector3,
		caps := true, wear := 1.0, detail := false) -> void:
	kit.begin(-1.0, wear, detail)
	kit.cyl(key, r0, r1, h, segs, pos, caps)


func _cyl_axis(key: String, a: Vector3, b: Vector3, r0: float, r1: float,
		segs: int, caps := true, detail := false) -> void:
	var len := a.distance_to(b)
	if len < 0.001:
		return
	kit.begin(-1.0, 1.0, detail)
	kit.push(Transform3D(kit._basis_y(b - a), a))
	kit.cyl(key, r0, r1, len, segs, Vector3.ZERO, caps)
	kit.pop()


func _tube(key: String, a: Vector3, b: Vector3, r: float, segs := 8,
		detail := false, caps := false) -> void:
	var len := a.distance_to(b)
	if len < 0.001:
		return
	kit.begin(-1.0, 1.0, detail)
	kit.push(Transform3D(kit._basis_y(b - a), a))
	kit.cyl(key, r, r, len, segs, Vector3.ZERO, caps)
	kit.pop()


func _pipe(key: String, pts: Array, r: float, detail := true) -> void:
	kit.begin(-1.0, 1.0, detail)
	kit.pipe(key, pts, r, 8, false, true)


func _bolt(key: String, pos: Vector3, normal: Vector3, r := 0.035, detail := true) -> void:
	kit.begin(-1.0, 1.0, detail)
	kit.push(Transform3D(kit._basis_y(normal), pos))
	kit.cyl(key, r, r, 0.03, 6, Vector3.ZERO, true)
	kit.pop()


func _bolt_row(key: String, a: Vector3, b: Vector3, count: int, normal: Vector3,
		r := 0.035) -> void:
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		_bolt(key, a.lerp(b, t), normal, r)


func _lamp(pos: Vector3, size: Vector3, mat: String, housing := true,
		detail := false, axis := Vector3.BACK) -> void:
	if housing:
		_b("dark", size + Vector3(0.06, 0.06, 0.06), pos - axis.normalized() * 0.045,
			0.012, 1.0, detail)
	_b(mat, size, pos, 0.008, 1.0, detail)


func _ring(key: String, major: float, minor: float, segs: int, sides: int,
		pos: Vector3, detail := false) -> void:
	kit.begin(-1.0, 1.0, detail)
	kit.torus(key, major, minor, segs, sides, pos)


# ----------------------------------------------------------------------- deck
func _build_deck() -> void:
	# Structural plate: the walkable surface is exactly y = 0.
	_b("deck", Vector3(7.0, 0.32, 16.0), Vector3(0, -0.16, 0), 0.04, 1.0)
	_b("deck_dark", Vector3(1.72, 0.022, 15.5), Vector3(0, 0.012, 0), 0.01, 1.0)
	# Perimeter rails / rub strips.
	for side in [-1.0, 1.0]:
		var sx: float = side
		_b("dark", Vector3(0.16, 0.36, 16.0), Vector3(sx * 3.56, -0.34, 0), 0.03)
		_b("rubber", Vector3(0.07, 0.14, 15.4), Vector3(sx * 3.66, -0.44, 0), 0.02)
		_b("paint_accent", Vector3(0.05, 0.09, 14.6), Vector3(sx * 3.63, -0.2, 0), 0.01)
	_b("dark", Vector3(7.26, 0.36, 0.16), Vector3(0, -0.34, DECK_Z1 - 0.08), 0.03)
	_b("dark", Vector3(7.26, 0.36, 0.16), Vector3(0, -0.34, DECK_Z0 + 0.08), 0.03)

	# Anti-slip transverse ribs.
	for i in 22:
		var z := -7.55 + i * 0.72
		_b("steel", Vector3(6.7, 0.028, 0.10), Vector3(0, 0.018, z), 0.008, 0.9)

	# Lashing straps + ratchets across the deck.
	for z in [-5.4, -2.1, 1.3, 4.7]:
		_b("rubber", Vector3(6.86, 0.035, 0.24), Vector3(0, 0.026, z), 0.01, 0.9)
		for side in [-1.0, 1.0]:
			_b("dark", Vector3(0.34, 0.11, 0.38), Vector3(side * 2.55, 0.05, z), 0.02)
			_b("chrome", Vector3(0.2, 0.04, 0.06), Vector3(side * 2.55, 0.11, z), 0.01, 1.0, true)
			_b("dark", Vector3(0.16, 0.16, 0.16), Vector3(side * 3.32, 0.05, z), 0.02)

	# Tie-down rails + stanchions + D-rings.
	for side in [-1.0, 1.0]:
		var sx: float = side
		_tube("steel", Vector3(sx * 3.36, 0.17, -7.5), Vector3(sx * 3.36, 0.17, 7.5), 0.045, 8)
		for i in 9:
			var z := -7.3 + i * 1.825
			_cyl("dark", 0.035, 0.035, 0.2, 6, Vector3(sx * 3.36, 0.05, z), true, 1.0)
			kit.begin(-1.0, 1.0, true)
			kit.push(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(sx * 3.36, 0.2, z)))
			kit.torus("chrome", 0.075, 0.014, 8, 4, Vector3.ZERO)
			kit.pop()

	# Corner castings + lifting eyes.
	for side in [-1.0, 1.0]:
		for zs in [-1.0, 1.0]:
			var pos := Vector3(side * 3.18, -0.18, zs * 7.62)
			_b("dark", Vector3(0.56, 0.44, 0.56), pos, 0.03)
			_cyl("nozzle", 0.17, 0.17, 0.1, 12, pos + Vector3(side * 0.26, 0, 0),
				true, 1.0, true)
			_b("steel", Vector3(0.18, 0.12, 0.18), pos + Vector3(side * 0.34, 0.02, 0), 0.02, 1.0, true)

	# Roof hatch and access panel.
	_b("dark", Vector3(1.16, 0.05, 1.04), Vector3(1.55, 0.03, -4.05), 0.015)
	_b("paint_light", Vector3(0.98, 0.09, 0.86), Vector3(1.55, 0.08, -4.05), 0.02)
	_b("steel", Vector3(0.3, 0.05, 0.07), Vector3(1.55, 0.14, -3.7), 0.01, 1.0, true)
	for dz in [-0.32, 0.32]:
		_b("dark", Vector3(0.16, 0.05, 0.1), Vector3(0.99, 0.12, -4.05 + dz), 0.01, 1.0, true)
	_b("dark", Vector3(0.94, 0.04, 0.72), Vector3(-1.85, 0.025, 2.1), 0.012)
	_b("steel", Vector3(0.3, 0.035, 0.05), Vector3(-1.85, 0.055, 2.4), 0.008, 1.0, true)

	# Vent stacks.
	for pos in [Vector3(-2.35, 0.0, 4.35), Vector3(2.4, 0.0, 5.0)]:
		_b("dark", Vector3(0.72, 0.2, 0.56), pos + Vector3(0, 0.1, 0), 0.03)
		for i in 5:
			_b("steel", Vector3(0.62, 0.035, 0.07), pos + Vector3(0, 0.16 + i * 0.035, -0.2 + i * 0.1),
				0.008, 0.9, true)
		_b("dark", Vector3(0.8, 0.05, 0.64), pos + Vector3(0, 0.24, 0), 0.012, 1.0, true)

	# Deck-edge marker lights: amber along the sides, white front, red rear.
	for side in [-1.0, 1.0]:
		var sx: float = side
		for i in 8:
			var z := -6.4 + i * 1.82
			_lamp(Vector3(sx * 3.69, -0.12, z), Vector3(0.05, 0.09, 0.2), "lamp_amber", true, false, Vector3(sx, 0, 0))
		_lamp(Vector3(sx * 3.69, -0.12, 7.35), Vector3(0.05, 0.1, 0.26), "lamp_red", true, false, Vector3(sx, 0, 0))
	for i in 5:
		_lamp(Vector3(-2.4 + i * 1.2, -0.13, -7.92), Vector3(0.22, 0.09, 0.05), "lamp_white", true, false, Vector3.FORWARD)
	# High rear brake bar.
	_b("dark", Vector3(1.5, 0.13, 0.12), Vector3(0, 0.02, 7.9), 0.02)
	_b("lamp_red", Vector3(1.32, 0.07, 0.06), Vector3(0, 0.02, 7.97), 0.01)

	# Hazard chevrons on the rear deck.
	for side in [-1.0, 1.0]:
		_b("hazard", Vector3(2.3, 0.022, 0.78), Vector3(side * 1.62, 0.013, 6.95), 0.01, 0.9)

	# Antenna mast (deck rear-left).
	_cyl("dark", 0.16, 0.13, 0.18, 12, Vector3(-2.92, 0.02, 7.05), true)
	_tube("steel", Vector3(-2.92, 0.16, 7.05), Vector3(-3.0, 2.45, 7.3), 0.032, 6, true)
	_tube("steel", Vector3(-2.96, 1.3, 7.17), Vector3(-2.55, 1.3, 7.2), 0.018, 5, true)
	_tube("steel", Vector3(-2.98, 1.85, 7.23), Vector3(-2.62, 1.85, 7.26), 0.015, 5, true)
	_lamp(Vector3(-3.0, 2.48, 7.3), Vector3(0.05, 0.05, 0.05), "lamp_red", false, true)
	kit.begin(-1.0, 1.0, true)
	kit.push(Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(-2.98, 2.0, 7.25)))
	kit.cyl("gunmetal", 0.18, 0.04, 0.1, 12, Vector3.ZERO, true)
	kit.pop()
	_pipe("copper", [Vector3(-2.86, 0.05, 7.0), Vector3(-2.86, 0.05, 6.4),
		Vector3(-3.2, 0.05, 6.4), Vector3(-3.2, -0.3, 6.4)], 0.028)


# ----------------------------------------------------------------- cargo body
func _build_cargo_body() -> void:
	# Inner shell and outer skin panels with real gaps between them.
	_b("paint_dark", Vector3(6.94, 4.03, 14.2), Vector3(0, -2.33, -0.9), 0.05, 1.0)
	for side in [-1.0, 1.0]:
		var sx: float = side
		for i in 8:
			var z := -7.08 + i * 1.77
			var mat := "paint" if i % 3 != 1 else "paint_light"
			_b(mat, Vector3(0.16, 3.7, 1.72), Vector3(sx * 3.54, -2.35, z), 0.03,
				1.0, false, 0.2 + i * 0.11)
		# Vertical stiffeners with bolt rows.
		for i in 9:
			var z := -7.9 + i * 1.78
			_b("dark", Vector3(0.2, 4.0, 0.22), Vector3(sx * 3.66, -2.35, z), 0.03)
			_b("paint_accent", Vector3(0.06, 0.34, 0.26), Vector3(sx * 3.76, -3.95, z), 0.01, 0.9)
			_bolt_row("steel", Vector3(sx * 3.78, -1.4, z - 0.02),
				Vector3(sx * 3.78, -3.4, z - 0.02), 2, Vector3(sx, 0, 0))
		# Top / bottom / mid rails.
		_b("dark", Vector3(0.26, 0.3, 14.28), Vector3(sx * 3.58, -0.5, -0.9), 0.04)
		_b("dark", Vector3(0.26, 0.26, 14.28), Vector3(sx * 3.58, -4.16, -0.9), 0.04)
		_b("steel", Vector3(0.08, 0.12, 14.2), Vector3(sx * 3.7, -2.5, -0.9), 0.015)
		# Accent stripe + hazard plate at the rear corner.
		_b("paint_accent", Vector3(0.045, 0.2, 11.6), Vector3(sx * 3.75, -3.55, -1.5), 0.01)
		_b("hazard", Vector3(0.035, 0.5, 1.1), Vector3(sx * 3.75, -3.9, 5.35), 0.01, 0.9)
		# Side hatch.
		_b("dark", Vector3(0.1, 1.12, 1.28), Vector3(sx * 3.7, -2.2, -4.4), 0.02)
		_b("paint_light", Vector3(0.06, 0.92, 1.08), Vector3(sx * 3.75, -2.2, -4.4), 0.02)
		_b("steel", Vector3(0.04, 0.06, 0.32), Vector3(sx * 3.79, -1.95, -4.15), 0.01, 1.0, true)
		for dz in [-0.42, 0.42]:
			_b("dark", Vector3(0.05, 0.14, 0.1), Vector3(sx * 3.79, -2.7, -4.4 + dz), 0.01, 1.0, true)
		# Louvre bank near the rear.
		_b("dark", Vector3(0.12, 0.92, 1.32), Vector3(sx * 3.71, -1.55, 3.5), 0.02)
		for i in 9:
			kit.begin(-1.0, 0.9, true)
			kit.push(Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(sx * 3.78, -1.15 + i * 0.1, 3.5)))
			kit.box("steel", Vector3(0.04, 0.05, 1.12), Vector3.ZERO)
			kit.pop()
		# Exposed pipes + clamps + valve wheel.
		_pipe("copper", [Vector3(sx * 3.82, -1.05, -7.6), Vector3(sx * 3.82, -1.05, 5.7),
			Vector3(sx * 3.72, -1.05, 5.9), Vector3(sx * 3.72, -0.7, 5.9)], 0.055)
		_pipe("steel", [Vector3(sx * 3.84, -3.82, -7.4), Vector3(sx * 3.84, -3.82, 5.6)], 0.075)
		for i in 7:
			var z := -6.8 + i * 1.85
			_cyl_axis("dark", Vector3(sx * 3.8, -1.05, z - 0.05),
				Vector3(sx * 3.8, -1.05, z + 0.05), 0.085, 0.085, 8, true, true)
			_cyl_axis("dark", Vector3(sx * 3.82, -3.82, z - 0.06),
				Vector3(sx * 3.82, -3.82, z + 0.06), 0.105, 0.105, 8, true, true)
		kit.begin(-1.0, 1.0, true)
		kit.push(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(sx * 3.95, -1.05, 2.6)))
		kit.torus("paint_accent", 0.16, 0.025, 16, 5, Vector3.ZERO)
		kit.pop()

	# Front wall + service door.
	_b("paint_dark", Vector3(6.94, 3.7, 0.16), Vector3(0, -2.35, -7.97), 0.03)
	for i in 5:
		_b("dark", Vector3(0.2, 4.0, 0.2), Vector3(-2.8 + i * 1.4, -2.35, -8.08), 0.03)
	_b("dark", Vector3(0.95, 2.1, 0.1), Vector3(1.9, -2.6, -8.12), 0.02)
	_b("steel", Vector3(0.06, 0.06, 0.12), Vector3(1.9, -2.1, -8.16), 0.01, 1.0, true)

	# Rear doors, locks, hinges, tail lights.
	_b("dark", Vector3(6.94, 3.9, 0.2), Vector3(0, -2.35, 6.28), 0.04)
	for side in [-1.0, 1.0]:
		var sx: float = side
		_b("paint", Vector3(3.28, 3.55, 0.12), Vector3(sx * 1.7, -2.35, 6.42), 0.03)
		for i in 3:
			_b("dark", Vector3(0.16, 0.3, 0.14), Vector3(sx * 3.18, -0.9 - i * 1.2, 6.52), 0.02, 1.0, true)
		_cyl_axis("steel", Vector3(sx * 1.05, -0.75, 6.53), Vector3(sx * 1.05, -3.95, 6.53),
			0.045, 0.045, 8, true, true)
		_cyl_axis("steel", Vector3(sx * 2.35, -0.75, 6.53), Vector3(sx * 2.35, -3.95, 6.53),
			0.045, 0.045, 8, true, true)
		for y in [-0.9, -2.35, -3.8]:
			_b("dark", Vector3(0.22, 0.1, 0.16), Vector3(sx * 1.05, y, 6.55), 0.015, 1.0, true)
		_lamp(Vector3(sx * 2.55, -4.0, 6.5), Vector3(0.5, 0.16, 0.06), "lamp_red", true, false, Vector3.BACK)
		_lamp(Vector3(sx * 3.0, -4.0, 6.5), Vector3(0.16, 0.16, 0.06), "lamp_amber", true, false, Vector3.BACK)
	_b("hazard", Vector3(5.6, 0.36, 0.04), Vector3(0, -4.05, 6.52), 0.01, 0.8)

	# Roof-edge rivet rows.
	for side in [-1.0, 1.0]:
		var sx: float = side
		_bolt_row("steel", Vector3(sx * 3.7, -0.64, -7.6),
			Vector3(sx * 3.7, -0.64, 5.9), 24, Vector3(sx, 0, 0), 0.028)

	# Side ladder (rear right) + guard hoop.
	for z in [5.55, 5.95]:
		_tube("steel", Vector3(3.86, -4.2, z), Vector3(3.86, -0.42, z), 0.04, 8, true)
	for i in 8:
		_tube("steel", Vector3(3.86, -3.95 + i * 0.47, 5.55), Vector3(3.86, -3.95 + i * 0.47, 5.95),
			0.028, 6, true)
	for y in [-1.0, -2.6, -4.1]:
		_tube("dark", Vector3(3.7, y, 5.75), Vector3(3.86, y, 5.75), 0.03, 6, true)
	kit.begin(-1.0, 1.0, true)
	kit.push(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(3.86, -0.42, 5.75)))
	kit.torus("steel", 0.28, 0.03, 14, 6, Vector3.ZERO)
	kit.pop()

	# Roof-edge cable bundle from cab to rear.
	_pipe("rubber", [Vector3(-3.6, -0.62, -7.9), Vector3(-3.68, -0.6, -5.0),
		Vector3(-3.68, -0.58, 2.0), Vector3(-3.6, -0.6, 5.9)], 0.035)
	for z in [-6.0, -2.0, 2.0, 5.0]:
		_cyl_axis("dark", Vector3(-3.72, -0.6, z - 0.04), Vector3(-3.72, -0.6, z + 0.04),
			0.055, 0.055, 8, true, true)


# ------------------------------------------------------------------------ cab
func _build_cab() -> void:
	var cab_z := -8.7
	_b("paint", Vector3(6.6, 3.9, 1.45), Vector3(0, -3.15, cab_z), 0.09)
	_b("paint_dark", Vector3(6.72, 0.32, 1.52), Vector3(0, -1.28, cab_z), 0.04)
	_b("paint_dark", Vector3(6.74, 0.4, 1.5), Vector3(0, -4.98, cab_z), 0.05)

	# Raked windshield with a real frame.
	var ws_center := Vector3(0, -1.95, -9.4)
	var ws_basis := Basis(Vector3.RIGHT, 0.16)
	kit.begin(-1.0, 0.6, false)
	kit.push(Transform3D(ws_basis, ws_center))
	kit.box_bevel("glass", Vector3(3.35, 1.0, 0.08), Vector3.ZERO, 0.02)
	kit.pop()
	kit.begin(-1.0, 1.0, false)
	kit.push(Transform3D(ws_basis, ws_center))
	for p in [Vector3(-1.8, 0, 0.02), Vector3(1.8, 0, 0.02),
			Vector3(0, 0.55, 0.02), Vector3(0, -0.55, 0.02)]:
		kit.box_bevel("dark", Vector3(3.6, 0.11, 0.14) if absf(p.y) < 0.01 else Vector3(0.1, 1.15, 0.14),
			p, 0.02)
	for x in [-1.1, 0.0, 1.1]:
		kit.box_bevel("dark", Vector3(0.06, 1.12, 0.12), Vector3(x, 0, 0.02), 0.012)
	kit.pop()
	# Wipers.
	for x in [-0.85, 0.85]:
		_tube("dark", Vector3(x, -2.42, -9.47), Vector3(x + 0.55, -1.92, -9.47), 0.018, 6, true)
		_cyl("steel", 0.05, 0.05, 0.05, 8, Vector3(x, -2.45, -9.46), true, 1.0, true)

	# Side glazing + doors.
	for side in [-1.0, 1.0]:
		var sx: float = side
		kit.begin(-1.0, 0.6, false)
		kit.push(Transform3D(Basis.IDENTITY, Vector3(sx * 3.315, -2.02, -8.55)))
		kit.box_bevel("glass", Vector3(0.06, 0.86, 1.02), Vector3.ZERO, 0.02)
		kit.pop()
		kit.begin(-1.0, 1.0, false)
		kit.push(Transform3D(Basis.IDENTITY, Vector3(sx * 3.33, -2.02, -8.55)))
		kit.box_bevel("dark", Vector3(0.08, 0.1, 1.18), Vector3(0, 0.5, 0), 0.02)
		kit.box_bevel("dark", Vector3(0.08, 0.1, 1.18), Vector3(0, -0.5, 0), 0.02)
		kit.box_bevel("dark", Vector3(0.08, 1.1, 0.09), Vector3(0, 0, 0.56), 0.02)
		kit.box_bevel("dark", Vector3(0.08, 1.1, 0.09), Vector3(0, 0, -0.56), 0.02)
		kit.pop()
		# Door seam, handle, lock.
		_b("dark", Vector3(0.03, 2.0, 0.035), Vector3(sx * 3.33, -3.25, -8.02), 0.008, 1.0, true)
		_b("dark", Vector3(0.03, 2.0, 0.035), Vector3(sx * 3.33, -3.25, -9.18), 0.008, 1.0, true)
		_b("steel", Vector3(0.05, 0.08, 0.24), Vector3(sx * 3.36, -2.75, -8.95), 0.012, 1.0, true)
		_b("dark", Vector3(0.05, 0.16, 0.08), Vector3(sx * 3.36, -2.75, -8.68), 0.01, 1.0, true)
		# Steps below the door.
		for y in [-4.35, -4.72]:
			_b("dark", Vector3(0.62, 0.07, 0.46), Vector3(sx * 3.5, y, -8.5), 0.015)
			_b("steel", Vector3(0.05, 0.16, 0.4), Vector3(sx * 3.2, y + 0.08, -8.5), 0.01, 1.0, true)
		# Mirrors on tubular stalks.
		_tube("dark", Vector3(sx * 3.28, -1.7, -9.05), Vector3(sx * 3.9, -1.8, -9.0), 0.03, 6)
		_tube("dark", Vector3(sx * 3.28, -2.5, -9.05), Vector3(sx * 3.88, -2.3, -9.0), 0.025, 6)
		_b("dark", Vector3(0.12, 0.52, 0.38), Vector3(sx * 3.95, -2.0, -9.0), 0.03)
		_b("glass", Vector3(0.02, 0.4, 0.28), Vector3(sx * 4.015, -2.0, -9.0), 0.01, 0.4)
		# Side marker + puddle light.
		_lamp(Vector3(sx * 3.36, -4.45, -8.05), Vector3(0.05, 0.08, 0.2), "lamp_amber", true, false, Vector3(sx, 0, 0))

	# Armour brow above the windshield.
	_b("paint_dark", Vector3(6.66, 0.38, 0.5), Vector3(0, -1.32, -9.36), 0.04)
	for x in [-2.4, -0.8, 0.8, 2.4]:
		_lamp(Vector3(x, -1.32, -9.63), Vector3(0.3, 0.08, 0.05), "lamp_amber")

	# Grille.
	_b("dark", Vector3(4.7, 1.12, 0.12), Vector3(0, -3.35, -9.45), 0.02)
	for i in 9:
		_b("gunmetal", Vector3(4.34, 0.055, 0.1), Vector3(0, -3.82 + i * 0.115, -9.52), 0.012)
	_b("dark", Vector3(0.12, 1.12, 0.14), Vector3(-1.1, -3.35, -9.53), 0.015)
	_b("dark", Vector3(0.12, 1.12, 0.14), Vector3(1.1, -3.35, -9.53), 0.015)
	_cyl("chrome", 0.1, 0.1, 0.08, 12, Vector3(-1.7, -3.35, -9.56), true)

	# Headlight housings / lenses / indicators.
	for side in [-1.0, 1.0]:
		var sx: float = side
		_b("dark", Vector3(1.18, 0.62, 0.2), Vector3(sx * 2.45, -2.95, -9.46), 0.04)
		_b("chrome", Vector3(1.02, 0.46, 0.06), Vector3(sx * 2.45, -2.95, -9.57), 0.02)
		_b("lamp_white", Vector3(0.86, 0.3, 0.05), Vector3(sx * 2.45, -2.95, -9.6), 0.015)
		_b("lamp_amber", Vector3(0.74, 0.09, 0.05), Vector3(sx * 2.45, -3.35, -9.58), 0.01)
		_bolt_row("steel", Vector3(sx * 2.45 - 0.5, -3.18, -9.58),
			Vector3(sx * 2.45 + 0.5, -3.18, -9.58), 4, Vector3(0, 0, -1), 0.025)

	# Bumper, tow hooks, skid lip.
	_b("dark", Vector3(7.0, 0.56, 0.5), Vector3(0, -5.02, -9.32), 0.05)
	_b("steel", Vector3(6.2, 0.16, 0.28), Vector3(0, -5.28, -9.42), 0.02)
	for x in [-2.2, 2.2]:
		_b("gunmetal", Vector3(0.26, 0.34, 0.26), Vector3(x, -5.05, -9.62), 0.03)
		_cyl_axis("steel", Vector3(x - 0.2, -5.05, -9.64), Vector3(x + 0.2, -5.05, -9.64),
			0.045, 0.045, 8, true, true)
	for x in [-2.9, -1.0, 1.0, 2.9]:
		_lamp(Vector3(x, -5.0, -9.6), Vector3(0.14, 0.08, 0.05), "lamp_amber", true, false, Vector3.FORWARD)

	# Cab-to-deck fairing + roof sensor pods.
	kit.begin(-1.0, 1.0, false)
	kit.beam("paint_dark", Vector3(0, -0.34, -8.04), Vector3(0, -1.3, -9.3), 6.5, 0.14, 0.03)
	for x in [-1.7, 1.7]:
		_b("dark", Vector3(0.42, 0.18, 0.36), Vector3(x, -0.55, -8.55), 0.03)
		_lamp(Vector3(x, -0.55, -8.75), Vector3(0.26, 0.07, 0.04), "lamp_white", false)

	# Front spotlights (actual lights are created later).
	for x in [-2.45, 2.45]:
		_b("dark", Vector3(0.34, 0.26, 0.3), Vector3(x, -2.35, -9.5), 0.03)
		_b("chrome", Vector3(0.26, 0.2, 0.05), Vector3(x, -2.35, -9.66), 0.01)
		_b("lamp_white", Vector3(0.2, 0.15, 0.03), Vector3(x, -2.35, -9.69), 0.008)


# ------------------------------------------------------------------ underbody
func _build_underbody() -> void:
	for side in [-1.0, 1.0]:
		var sx: float = side
		_b("dark", Vector3(0.34, 0.5, 13.6), Vector3(sx * 1.75, -4.58, -0.9), 0.03)
		_b("steel", Vector3(0.12, 0.12, 13.4), Vector3(sx * 1.75, -4.86, -0.9), 0.02, 1.0, true)
	for i in 7:
		_b("dark", Vector3(3.9, 0.26, 0.32), Vector3(0, -4.62, -7.2 + i * 2.15), 0.03)
	# Fuel tanks with straps.
	for side in [-1.0, 1.0]:
		var sx: float = side
		_cyl_axis("steel", Vector3(sx * 2.82, -4.02, -5.2), Vector3(sx * 2.82, -4.02, -2.2),
			0.44, 0.44, 16, true)
		for z in [-5.1, -3.7, -2.3]:
			_cyl_axis("dark", Vector3(sx * 2.82, -4.02, z - 0.07), Vector3(sx * 2.82, -4.02, z + 0.07),
				0.5, 0.5, 16, true, true)
		_b("dark", Vector3(0.16, 0.7, 0.6), Vector3(sx * 3.22, -3.9, -4.4), 0.02, 1.0, true)
	# Accumulators + lines.
	for x in [-1.0, 1.0]:
		kit.begin(-1.0, 1.0, false)
		kit.sphere("steel", 0.3, 12, Vector3(x, -4.3, -6.5))
		_pipe("copper", [Vector3(x, -4.3, -6.8), Vector3(x, -4.3, -6.95),
			Vector3(x * 1.4, -4.55, -6.95), Vector3(x * 1.4, -4.55, -4.0)], 0.035)
	# Skid plates.
	for side in [-1.0, 1.0]:
		_b("dark", Vector3(1.3, 0.1, 2.6), Vector3(side * 2.55, -5.0, -6.1), 0.02)
	# Hover underglow strips (emissive geometry only, no extra lights).
	for side in [-1.0, 1.0]:
		_b("lamp_blue", Vector3(0.055, 0.035, 9.2), Vector3(side * 3.16, -4.42, -1.4), 0.008)
	# Rear underside cross brace.
	_b("dark", Vector3(5.4, 0.3, 0.4), Vector3(0, -4.8, 5.9), 0.03)


# ---------------------------------------------------------------- rear gantry
func _build_rear_frame() -> void:
	# Deck rear support beams and cross member.
	for side in [-1.0, 1.0]:
		_b("dark", Vector3(0.44, 0.62, 2.1), Vector3(side * 2.9, -0.63, 6.95), 0.04)
		_b("paint_accent", Vector3(0.1, 0.5, 0.9), Vector3(side * 3.12, -0.75, 6.6), 0.02, 0.9)
	_b("dark", Vector3(5.9, 0.34, 0.44), Vector3(0, -0.68, 7.7), 0.03)
	_b("steel", Vector3(5.5, 0.1, 0.3), Vector3(0, -0.5, 7.7), 0.02)

	for side in [-1.0, 1.0]:
		var sx: float = side
		var px := sx * POD_X
		# Twin booms from the deck to the pod collar.
		for z in [7.25, 8.65]:
			kit.begin(-1.0, 1.0, false)
			kit.beam("dark", Vector3(px - sx * 0.9, -0.42, z), Vector3(px, -1.28, POD_Z + (z - POD_Z) * 0.45),
				0.36, 0.46, 0.03)
			_b("gunmetal", Vector3(0.52, 0.18, 0.58), Vector3(px - sx * 0.9, -0.46, z), 0.03)
			_b("gunmetal", Vector3(0.46, 0.2, 0.5), Vector3(px, -1.28, POD_Z + (z - POD_Z) * 0.45), 0.03)
			for dx in [-0.16, 0.16]:
				_bolt("steel", Vector3(px - sx * 0.9 + dx, -0.37, z), Vector3.UP, 0.035, true)
		# Outboard A-arm + long diagonal brace: these make the standoff obvious.
		kit.begin(-1.0, 1.0, false)
		kit.beam("dark", Vector3(sx * 3.46, -0.42, 7.55), Vector3(px + sx * 1.3, -1.3, 8.0), 0.24, 0.3, 0.025)
		_b("gunmetal", Vector3(0.4, 0.18, 0.44), Vector3(px + sx * 1.28, -1.3, 8.0), 0.03)
		_b("gunmetal", Vector3(0.44, 0.18, 0.48), Vector3(sx * 3.46, -0.46, 7.55), 0.03)
		kit.begin(-1.0, 1.0, false)
		kit.beam("dark", Vector3(sx * 3.5, -0.42, 7.55), Vector3(px + sx * 1.28, -3.35, 8.0), 0.14, 0.2, 0.02)
		_b("gunmetal", Vector3(0.24, 0.3, 0.3), Vector3(sx * 3.9, -1.95, 7.8), 0.02)
		_cyl_axis("steel", Vector3(sx * 3.88, -1.7, 7.77), Vector3(sx * 3.87, -2.2, 7.83),
			0.06, 0.06, 8, true, true)
		# Hydraulic ram.
		_cyl_axis("dark", Vector3(px + sx * 0.3, -0.5, 7.0), Vector3(px + sx * 0.3, -1.2, 7.4),
			0.11, 0.11, 10, true)
		_cyl_axis("chrome", Vector3(px + sx * 0.3, -1.15, 7.38), Vector3(px + sx * 0.3, -1.55, 7.55),
			0.055, 0.055, 8, true, true)
		# Rear tail light cluster on the deck edge.
		_b("dark", Vector3(0.62, 0.34, 0.16), Vector3(sx * 3.0, -0.55, 7.98), 0.02)
		_lamp(Vector3(sx * 3.12, -0.55, 8.08), Vector3(0.1, 0.22, 0.05), "lamp_red", false, false, Vector3.BACK)
		_lamp(Vector3(sx * 2.92, -0.55, 8.08), Vector3(0.1, 0.22, 0.05), "lamp_amber", false, false, Vector3.BACK)
		# Pod feed conduits.
		_pipe("rubber", [Vector3(sx * 3.45, -0.55, 6.4), Vector3(sx * 3.45, -0.55, 7.1),
			Vector3(px + sx * 1.05, -0.75, 7.5), Vector3(px + sx * 1.15, -1.2, 7.75)], 0.055)
		_pipe("copper", [Vector3(sx * 3.3, -1.2, 6.3), Vector3(sx * 3.3, -1.2, 7.2),
			Vector3(px + sx * 1.1, -1.1, 7.6)], 0.045)


# ----------------------------------------------------------------------- pods
func _build_pods() -> void:
	for side in [-1.0, 1.0]:
		var sx: float = side
		var base := Vector3(sx * POD_X, POD_TOP, POD_Z)

		# Outer shell: lathe profile (radius, y relative to pod top).
		var profile := [
			Vector2(0.62, 0.02), Vector2(1.10, -0.08), Vector2(1.34, -0.24),
			Vector2(1.42, -0.48), Vector2(1.42, -2.7), Vector2(1.34, -3.55),
			Vector2(1.2, -3.88), Vector2(1.12, -4.08), Vector2(1.16, -4.2),
		]
		kit.begin(-1.0, 1.0, false)
		kit.lathe("pod", profile, 36, base, false)
		# Inner dark shell to close the silhouette from grazing angles.
		kit.begin(-1.0, 1.0, false)
		kit.cyl("dark", 1.36, 1.36, 3.8, 40, Vector3(base.x, -5.15, base.z), false)

		# Heat-shield bands + longitudinal ribs.
		for y in [-1.75, -2.85, -3.55]:
			kit.begin(-1.0, 0.9, false)
			kit.cyl("gunmetal", 1.455, 1.455, 0.16, 36, Vector3(base.x, y, base.z), false)
		for i in 6:
			var a := TAU * float(i) / 6.0 + 0.2
			kit.begin(-1.0, 1.0, true)
			kit.push(Transform3D(Basis(Vector3.UP, a),
				Vector3(base.x + cos(a) * 1.44, -2.2, base.z + sin(a) * 1.44)))
			kit.box_bevel("dark", Vector3(0.1, 2.5, 0.14), Vector3.ZERO, 0.02)
			kit.pop()
		# Outboard service plate.
		kit.begin(-1.0, 1.0, true)
		kit.push(Transform3D(Basis(Vector3.UP, sx * PI * 0.5),
			Vector3(base.x + sx * 1.44, -2.3, base.z)))
		kit.box_bevel("paint_light", Vector3(1.0, 1.5, 0.08), Vector3.ZERO, 0.02)
		kit.pop()
		for dy in [-0.55, 0.55]:
			_bolt("steel", Vector3(base.x + sx * 1.5, -2.3 + dy, base.z - 0.38), Vector3(sx, 0, 0), 0.03, true)
			_bolt("steel", Vector3(base.x + sx * 1.5, -2.3 + dy, base.z + 0.38), Vector3(sx, 0, 0), 0.03, true)

		# Top intake: recessed disc, turbine blades, hub, grille rings.
		_cyl("dark", 0.98, 0.98, 0.06, 32, base + Vector3(0, -0.04, 0), true)
		for i in 14:
			var a := TAU * float(i) / 14.0
			kit.begin(-1.0, 1.0, false)
			kit.push(Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.62),
				Vector3(base.x + cos(a) * 0.46, base.y - 0.06, base.z + sin(a) * 0.46)))
			kit.box_bevel("chrome", Vector3(0.78, 0.035, 0.2), Vector3.ZERO, 0.012)
			kit.pop()
		_cyl("gunmetal", 0.3, 0.3, 0.16, 16, base + Vector3(0, -0.14, 0), true)
		_cyl("chrome", 0.3, 0.05, 0.28, 16, base + Vector3(0, -0.02, 0), true)
		for r in [0.5, 0.82]:
			_ring("gunmetal", r, 0.022, 24, 5, base + Vector3(0, -0.02, 0), true)

		# Collar / gimbal ring + lugs.
		_ring("gunmetal", 1.3, 0.12, 36, 8, Vector3(base.x, -1.3, base.z))
		for i in 4:
			var a := TAU * float(i) / 4.0 + PI * 0.25
			kit.begin(-1.0, 1.0, false)
			kit.push(Transform3D(Basis(Vector3.UP, a),
				Vector3(base.x + cos(a) * 1.26, -1.3, base.z + sin(a) * 1.26)))
			kit.box_bevel("dark", Vector3(0.34, 0.24, 0.3), Vector3.ZERO, 0.03)
			kit.pop()

		# Nozzle assembly.
		var noz := Vector3(base.x, 0, base.z)
		var nprofile := [
			Vector2(1.16, -4.14), Vector2(1.32, -4.3), Vector2(1.28, -4.48),
			Vector2(1.14, -4.58), Vector2(1.18, -4.68),
		]
		kit.begin(-1.0, 1.0, false)
		kit.lathe("nozzle", nprofile, 36, base, false)
		kit.begin(-1.0, 1.0, false)
		kit.cyl("nozzle", 1.08, 0.96, 0.45, 40, Vector3(base.x, -5.7, base.z), false)
		# Emissive throat disc + concentric grille + radial fins.
		_cyl("nozzle_glow", 0.52, 0.52, 0.03, 24, Vector3(base.x, -5.55, base.z), true)
		for r in [0.34, 0.62, 0.9]:
			_ring("nozzle", r, 0.03, 28, 4, Vector3(base.x, -5.6, base.z), true)
		for i in 12:
			var a := TAU * float(i) / 12.0
			kit.begin(-1.0, 1.0, true)
			kit.push(Transform3D(Basis(Vector3.UP, a),
				Vector3(base.x + cos(a) * 0.5, -5.66, base.z + sin(a) * 0.5)))
			kit.box_bevel("nozzle", Vector3(0.05, 0.06, 0.86), Vector3.ZERO, 0.01)
			kit.pop()
		_ring("nozzle", 1.24, 0.065, 36, 6, Vector3(base.x, -5.62, base.z))
		# Heat shroud fins around the nozzle.
		for i in 10:
			var a := TAU * float(i) / 10.0 + 0.13
			kit.begin(-1.0, 1.0, true)
			kit.push(Transform3D(Basis(Vector3.UP, a),
				Vector3(base.x + cos(a) * 1.33, -4.95, base.z + sin(a) * 1.33)))
			kit.box_bevel("nozzle", Vector3(0.06, 0.5, 0.28), Vector3.ZERO, 0.015)
			kit.pop()

		# Status lamps on the pod shoulder.
		_lamp(Vector3(base.x + sx * 1.47, -1.5, base.z + 0.55), Vector3(0.05, 0.08, 0.26), "lamp_amber", true, false, Vector3(sx, 0, 0))
		_lamp(Vector3(base.x + sx * 1.47, -1.5, base.z - 0.55), Vector3(0.05, 0.08, 0.26), "lamp_amber", true, false, Vector3(sx, 0, 0))


# --------------------------------------------------------------------- flames
func _build_flames(parent: Node3D) -> void:
	for side in [-1.0, 1.0]:
		var sx: float = side
		var root := Node3D.new()
		root.name = "Flame%s" % ("L" if sx < 0.0 else "R")
		root.position = Vector3(sx * POD_X, NOZZLE_Y - 0.02, POD_Z)
		parent.add_child(root)
		var fk = Kit.new(1701 + int(sx))
		fk.material("flame_outer", flame_mats[0.0])
		fk.material("flame_mid", flame_mats[0.5])
		fk.material("flame_core", flame_mats[1.0])
		fk.begin(0.2, 1.0, false)
		fk.funnel("flame_outer",
			[Vector2(1.16, 0.0), Vector2(1.3, 0.35), Vector2(1.18, 1.15),
			 Vector2(0.9, 2.15), Vector2(0.5, 3.1), Vector2(0.08, 3.9)], 28)
		fk.begin(0.5, 1.0, false)
		fk.funnel("flame_mid",
			[Vector2(0.9, 0.0), Vector2(1.0, 0.3), Vector2(0.9, 0.95),
			 Vector2(0.62, 1.8), Vector2(0.12, 2.7)], 24)
		fk.begin(0.8, 1.0, false)
		fk.funnel("flame_core",
			[Vector2(0.54, 0.0), Vector2(0.62, 0.24), Vector2(0.5, 0.8),
			 Vector2(0.28, 1.45), Vector2(0.05, 2.0)], 20)
		var fmesh: Array = fk.commit(root, "")
		for mi in fmesh:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tri_flames += fk.tris_main
		flame_roots.append(root)


# --------------------------------------------------------------------- lights
func _build_lights(root: Node3D) -> void:
	for x in [-2.45, 2.45]:
		var spot := SpotLight3D.new()
		spot.name = "Headlight%s" % ("L" if x < 0.0 else "R")
		spot.position = Vector3(x, -2.35, -9.72)
		spot.light_color = Color("d8ecff")
		spot.light_energy = 2.6
		spot.spot_range = 34.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 1.4
		spot.light_size = 0.25
		spot.shadow_enabled = false
		spot.distance_fade_enabled = true
		spot.distance_fade_begin = 60.0
		spot.distance_fade_length = 20.0
		root.add_child(spot)
		headlights.append(spot)

	for side in [-1.0, 1.0]:
		var sx: float = side
		var lamp := OmniLight3D.new()
		lamp.name = "PodGlow%s" % ("L" if sx < 0.0 else "R")
		lamp.position = Vector3(sx * POD_X, NOZZLE_Y - 1.0, POD_Z)
		lamp.light_color = Color("ff8a3c")
		lamp.light_energy = 2.4
		lamp.omni_range = 11.0
		lamp.omni_attenuation = 1.6
		lamp.light_size = 0.5
		lamp.light_specular = 0.2
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 22.0
		lamp.distance_fade_length = 10.0
		root.add_child(lamp)
		pod_lights.append(lamp)
