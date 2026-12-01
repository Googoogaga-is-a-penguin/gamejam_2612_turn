class_name RooftopVehicleFactory
extends RefCounted
## High-detail procedural hover vehicle factory for rooftop_parkour.
##
## World scale convention:
##   1 m = 1.82815356 u  (M_PER_UNIT = 0.547, U_PER_M = 1.0 / 0.547)
##   Hero nominal height: 2.5 m = 4.570 u
##
## Coordinate convention:
##   Forward = -Z, Rear = +Z, Up = +Y, Right = +X, Left = -X.
##   Hull bottom rests at Y = 0.0 (downward thruster plumes extend below Y = 0),
##   and the walkable top roof / combat deck lies at Y = deck_y_u.
##
## Supported vehicle types:
##   - "sedan_normal" : 4.8m x 2.1m x 1.5m streamlined capsule hover sedan (4 corner orange-red pods)
##   - "sedan_luxury" : 5.4m x 2.3m x 1.35m sharp flattened-tetrahedron wedge supercar (triangular ring plume)
##   - "cargo_truck"  : 11.5m x 3.8m x 3.6m heavy industrial freighter (detached giant side cylinder thrusters)
##   - "police_car"   : 7.2m x 4.4m x 2.2m wide flat combat-deck cruiser (red/blue strobe + bottom ring + rear jet)

const M_PER_UNIT: float = 0.547
const U_PER_M: float = 1.0 / M_PER_UNIT

const _Textures := preload("vehicle_textures.gd")
const _BODY_SHADER: Shader = preload("../../gfx/vehicle_body.gdshader")
const _THRUSTER_SHADER: Shader = preload("../../gfx/vehicle_thruster.gdshader")
const _SIREN_SHADER: Shader = preload("../../gfx/vehicle_siren.gdshader")

const _VEHICLE_SPECS: Dictionary = {
	"sedan_normal": {
		"length_m": 4.80,
		"width_m": 2.10,
		"height_m": 1.50,
		"deck_half_x_m": 0.82,
		"deck_half_z_m": 1.55,
		"deck_y_m": 1.50,
	},
	"sedan_luxury": {
		"length_m": 5.40,
		"width_m": 2.30,
		"height_m": 1.35,
		"deck_half_x_m": 0.88,
		"deck_half_z_m": 1.65,
		"deck_y_m": 1.35,
	},
	"cargo_truck": {
		"length_m": 11.50,
		"width_m": 3.80,
		"height_m": 3.60,
		"deck_half_x_m": 1.85,
		"deck_half_z_m": 5.35,
		"deck_y_m": 3.60,
	},
	"police_car": {
		"length_m": 7.20,
		"width_m": 4.40,
		"height_m": 2.20,
		"deck_half_x_m": 2.08,
		"deck_half_z_m": 3.38,
		"deck_y_m": 2.20,
	},
}

static var _mat_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}


static func _m(meters: float) -> float:
	return meters * U_PER_M


static func _mv(x_m: float, y_m: float, z_m: float) -> Vector3:
	return Vector3(x_m * U_PER_M, y_m * U_PER_M, z_m * U_PER_M)


## Returns walkable top-platform dimensions and envelope dimensions in world units (u) and meters (m).
static func get_deck_info(type: String) -> Dictionary:
	var key: String = type if _VEHICLE_SPECS.has(type) else "sedan_normal"
	var spec: Dictionary = _VEHICLE_SPECS[key]
	var length_m: float = float(spec["length_m"])
	var width_m: float = float(spec["width_m"])
	var height_m: float = float(spec["height_m"])
	var half_x_m: float = float(spec["deck_half_x_m"])
	var half_z_m: float = float(spec["deck_half_z_m"])
	var deck_y_m: float = float(spec["deck_y_m"])
	return {
		"type": key,
		"half_x_u": _m(half_x_m),
		"half_z_u": _m(half_z_m),
		"deck_y_u": _m(deck_y_m),
		"half_x_m": half_x_m,
		"half_z_m": half_z_m,
		"deck_y_m": deck_y_m,
		"length_u": _m(length_m),
		"width_u": _m(width_m),
		"height_u": _m(height_m),
		"length_m": length_m,
		"width_m": width_m,
		"height_m": height_m,
	}


## Creates a high-detail hover vehicle Node3D with procedural PBR shaders, normal maps,
## animated thruster plumes, and LOD support (0 = Near High, 1 = Mid, 2 = Far).
static func create_vehicle(type: String, lod_level: int = 0, is_target_blue: bool = false) -> Node3D:
	var key: String = type if _VEHICLE_SPECS.has(type) else "sedan_normal"
	var lod: int = clampi(lod_level, 0, 2)

	var root := Node3D.new()
	root.name = "Vehicle_%s_LOD%d" % [key, lod]

	var info: Dictionary = get_deck_info(key)
	root.set_meta("vehicle_type", key)
	root.set_meta("lod_level", lod)
	root.set_meta("is_target_blue", is_target_blue)
	root.set_meta("deck_y_u", float(info["deck_y_u"]))
	root.set_meta("deck_half_x_u", float(info["half_x_u"]))
	root.set_meta("deck_half_z_u", float(info["half_z_u"]))
	root.set_meta("length_m", float(info["length_m"]))
	root.set_meta("width_m", float(info["width_m"]))
	root.set_meta("height_m", float(info["height_m"]))

	match key:
		"sedan_normal":
			_build_sedan_normal(root, lod)
		"sedan_luxury":
			_build_sedan_luxury(root, lod)
		"cargo_truck":
			_build_cargo_truck(root, lod)
		"police_car":
			_build_police_car(root, lod, is_target_blue)

	return root


## Runtime helper to switch a police_car between standard Red mode and Target Blue mode.
static func set_police_target_blue(vehicle: Node3D, is_blue: bool) -> void:
	if vehicle == null:
		return
	vehicle.set_meta("is_target_blue", is_blue)
	var blue_f: float = 1.0 if is_blue else 0.0
	for child in vehicle.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi.material_override is ShaderMaterial:
			var sm: ShaderMaterial = mi.material_override as ShaderMaterial
			if sm.shader == _SIREN_SHADER:
				sm.set_shader_parameter("is_blue_mode", blue_f)
	for l_node in vehicle.find_children("SirenGlowLight", "OmniLight3D", true, false):
		var omni: OmniLight3D = l_node as OmniLight3D
		omni.light_color = Color(0.16, 0.56, 1.0) if is_blue else Color(1.0, 0.14, 0.10)


static func clear_caches() -> void:
	_mat_cache.clear()
	_mesh_cache.clear()
	_Textures.clear_cache()


# =============================================================================
# SHADER & MATERIAL MANAGEMENT
# =============================================================================

static func _get_body_mat(mat_key: String, tex_kind: String, tint: Color,
		metallic: float, roughness: float, uv_scale: Vector2,
		seam_strength: float = 0.40, panel_grid: Vector2 = Vector2(2.0, 2.0),
		wetness: float = 0.68, clearcoat: float = 0.55,
		glass_mode: float = 0.0, emission_col: Color = Color.BLACK,
		emission_energy: float = 0.0, normal_depth: float = 1.0) -> ShaderMaterial:
	if _mat_cache.has(mat_key):
		return _mat_cache[mat_key]
	var tex_set: Dictionary = _Textures.get_texture_set(tex_kind)
	var sm := ShaderMaterial.new()
	sm.shader = _BODY_SHADER
	sm.set_shader_parameter("albedo_tex", tex_set["albedo"])
	sm.set_shader_parameter("normal_tex", tex_set["normal"])
	sm.set_shader_parameter("roughness_tex", tex_set["roughness"])
	sm.set_shader_parameter("tint_color", tint)
	sm.set_shader_parameter("uv_scale", uv_scale)
	sm.set_shader_parameter("metallic_val", metallic)
	sm.set_shader_parameter("roughness_val", roughness)
	sm.set_shader_parameter("normal_depth", normal_depth)
	sm.set_shader_parameter("panel_seam_strength", seam_strength)
	sm.set_shader_parameter("panel_grid", panel_grid)
	sm.set_shader_parameter("wetness", wetness)
	sm.set_shader_parameter("clearcoat_val", clearcoat)
	sm.set_shader_parameter("glass_mode", glass_mode)
	sm.set_shader_parameter("emission_color", emission_col)
	sm.set_shader_parameter("emission_energy", emission_energy)
	_mat_cache[mat_key] = sm
	return sm


static func _get_thruster_mat(mat_key: String, outer_col: Color, mid_col: Color, core_col: Color,
		plume_mode: int, energy: float, flicker_speed: float, seed_val: float,
		length_power: float = 1.55, boost: float = 0.25,
		ring_wave_freq: float = 6.0, shock_freq: float = 18.0) -> ShaderMaterial:
	if _mat_cache.has(mat_key):
		return _mat_cache[mat_key]
	var sm := ShaderMaterial.new()
	sm.shader = _THRUSTER_SHADER
	sm.set_shader_parameter("outer_color", outer_col)
	sm.set_shader_parameter("mid_color", mid_col)
	sm.set_shader_parameter("core_color", core_col)
	sm.set_shader_parameter("plume_mode", plume_mode)
	sm.set_shader_parameter("energy", energy)
	sm.set_shader_parameter("intensity", 1.0)
	sm.set_shader_parameter("flicker_speed", flicker_speed)
	sm.set_shader_parameter("seed", seed_val)
	sm.set_shader_parameter("length_power", length_power)
	sm.set_shader_parameter("boost", boost)
	sm.set_shader_parameter("ring_wave_freq", ring_wave_freq)
	sm.set_shader_parameter("shock_freq", shock_freq)
	_mat_cache[mat_key] = sm
	return sm


static func _make_siren_mat(is_blue: bool, phase_offset: float, halo_mode: bool, energy: float) -> ShaderMaterial:
	# Per-instance material for police sirens so runtime set_police_target_blue() works independently.
	var sm := ShaderMaterial.new()
	sm.shader = _SIREN_SHADER
	sm.set_shader_parameter("is_blue_mode", 1.0 if is_blue else 0.0)
	sm.set_shader_parameter("phase_offset", phase_offset)
	sm.set_shader_parameter("halo_mode", 1.0 if halo_mode else 0.0)
	sm.set_shader_parameter("energy", energy)
	sm.set_shader_parameter("strobe_hz", 2.8)
	return sm


static func _add_headlight_beams(parent: Node3D, lod: int, positions_m: Array,
		r_near_m: float, r_far_m: float, length_m: float, warm: bool) -> void:
	var segs: int = 12 if lod == 0 else (8 if lod == 1 else 6)
	var beam_len_m: float = length_m if lod <= 1 else length_m * 0.80
	var cache_key: String = "head_cone_%d_%.2f_%.2f_%.1f" % [segs, r_near_m, r_far_m, beam_len_m]
	var cone_mesh: ArrayMesh = _cached_plume_cone(cache_key, _m(r_near_m), _m(r_far_m), _m(beam_len_m), segs)
	var mat_key: String = "headlight_beam_warm" if warm else "headlight_beam_cool"
	var outer_c: Color = Color(0.58, 0.44, 0.16) if warm else Color(0.24, 0.48, 0.78)
	var mid_c: Color = Color(1.00, 0.88, 0.58) if warm else Color(0.78, 0.92, 1.00)
	var core_c: Color = Color(1.00, 0.98, 0.88) if warm else Color(0.96, 0.99, 1.00)
	var beam_mat: ShaderMaterial = _get_thruster_mat(
		mat_key, outer_c, mid_c, core_c,
		0, 0.72, 1.2, 0.3, 2.25, 0.0, 4.0, 6.0
	)
	for i in positions_m.size():
		var pos_m: Vector3 = positions_m[i]
		# Rotate +90 deg on X so cone -Y axis projects straight forward (-Z)
		var mi: MeshInstance3D = _add_mesh(parent, "HeadlightBeam_%d" % i,
			cone_mesh, beam_mat, _mv(pos_m.x, pos_m.y, pos_m.z), Vector3(90.0, 0.0, 0.0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# =============================================================================
# VEHICLE 1: NORMAL HOVER SEDAN ("sedan_normal") — 4.8m x 2.1m x 1.5m
# Streamlined capsule body, reflective windshield, air intake grille, roof flow
# channels, front/rear LEDs, and 4 independent corner hover thruster pods with
# orange-red coaxial 3-layer flames.
# =============================================================================

static func _build_sedan_normal(root: Node3D, lod: int) -> void:
	var mat_body := _get_body_mat("sedan_body", "metal_armor", Color(0.24, 0.30, 0.38),
		0.78, 0.28, Vector2(2.5, 2.5), 0.45, Vector2(3.0, 2.0), 0.75, 0.72)
	var mat_trim := _get_body_mat("sedan_trim", "brushed_metal", Color(0.14, 0.16, 0.20),
		0.84, 0.36, Vector2(3.0, 2.0), 0.32, Vector2(2.0, 2.0), 0.58, 0.35)
	var mat_glass := _get_body_mat("sedan_glass", "metal_armor", Color(0.10, 0.18, 0.28),
		0.88, 0.08, Vector2(1.5, 1.5), 0.0, Vector2(1.0, 1.0), 0.85, 0.90, 1.0)
	var mat_headlight := _get_body_mat("sedan_head_led", "brushed_metal", Color(0.96, 0.98, 1.0),
		0.3, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.5, 0.0,
		Color(0.92, 0.97, 1.0), 6.5)
	var mat_taillight := _get_body_mat("sedan_tail_led", "brushed_metal", Color(1.0, 0.10, 0.05),
		0.3, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.5, 0.0,
		Color(1.0, 0.08, 0.04), 6.5)
	var mat_nozzle := _get_body_mat("sedan_nozzle", "brushed_metal", Color(0.12, 0.11, 0.13),
		0.90, 0.42, Vector2(2.0, 2.0), 0.25, Vector2(2.0, 2.0), 0.40, 0.20)
	var mat_emitter := _get_body_mat("sedan_emitter_hot", "brushed_metal", Color(1.0, 0.52, 0.14),
		0.3, 0.2, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.1, 0.2, 0.0,
		Color(1.0, 0.46, 0.10), 4.8)

	var r_seg: int = 24 if lod == 0 else (14 if lod == 1 else 8)

	# 1. Streamlined capsule main hull (4.8m L x 2.1m W x 1.5m H, bottom Y=0, roof Y=1.5m)
	# Station format: [z_m, rx_m, ry_top_m, ry_bot_m, y_center_m, superellipse_exp]
	var hull_stations: Array = [
		[-2.40, 0.32, 0.18, 0.16, 0.46, 2.2],
		[-2.15, 0.78, 0.36, 0.28, 0.52, 2.4],
		[-1.60, 0.98, 0.54, 0.38, 0.58, 2.6],
		[-0.95, 1.04, 0.84, 0.46, 0.62, 2.8],
		[-0.35, 1.05, 0.88, 0.48, 0.62, 3.0],
		[ 0.65, 1.05, 0.88, 0.48, 0.62, 3.0],
		[ 1.45, 1.00, 0.78, 0.44, 0.60, 2.8],
		[ 2.05, 0.84, 0.48, 0.34, 0.54, 2.5],
		[ 2.40, 0.38, 0.20, 0.18, 0.48, 2.2],
	]
	var hull_mesh: ArrayMesh = _cached_loft_z("sedan_hull_%d" % lod, hull_stations, r_seg, true)
	_add_mesh(root, "CapsuleHull", hull_mesh, mat_body, Vector3.ZERO)

	# 2. Segmented armor skirt & underbelly keel
	var skirt_mesh: ArrayMesh = _cached_beveled_box("sedan_skirt_%d" % lod, _mv(1.88, 0.24, 3.85), _m(0.06))
	_add_mesh(root, "UnderbellyKeel", skirt_mesh, mat_trim, _mv(0.0, 0.20, 0.05))

	# 3. Reflective curved front windshield + rear glass + side greenhouse
	var ws_stations: Array = [
		[-1.52, 0.74, 0.12, 0.04, 0.98, 2.4],
		[-1.12, 0.86, 0.24, 0.06, 1.18, 2.6],
		[-0.58, 0.88, 0.24, 0.08, 1.24, 2.8],
		[ 0.72, 0.86, 0.24, 0.08, 1.24, 2.8],
		[ 1.38, 0.78, 0.16, 0.06, 1.12, 2.6],
		[ 1.74, 0.62, 0.08, 0.04, 0.94, 2.4],
	]
	var glass_mesh: ArrayMesh = _cached_loft_z("sedan_glass_%d" % lod, ws_stations, maxi(8, r_seg - 4), true)
	_add_mesh(root, "CanopyGlass", glass_mesh, mat_glass, Vector3.ZERO)

	# 4. Flat-ish armored roof cap with twin aerodynamic flow channels
	var roof_cap: ArrayMesh = _cached_beveled_box("sedan_roof_cap_%d" % lod, _mv(1.56, 0.10, 2.35), _m(0.04))
	_add_mesh(root, "RoofArmorCap", roof_cap, mat_body, _mv(0.0, 1.45, 0.10))
	if lod <= 1:
		var chan_mesh: ArrayMesh = _cached_beveled_box("sedan_roof_chan", _mv(0.14, 0.06, 2.15), _m(0.02))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "RoofFlowChannel_%s" % ("R" if sx > 0 else "L"), chan_mesh, mat_trim, _mv(0.46 * sx, 1.48, 0.12))

	# 5. Front air intake grille + horizontal slats (LOD 0/1)
	var grille_mesh: ArrayMesh = _cached_beveled_box("sedan_grille", _mv(1.18, 0.24, 0.14), _m(0.03))
	_add_mesh(root, "FrontIntakeGrille", grille_mesh, mat_trim, _mv(0.0, 0.42, -2.32))
	if lod == 0:
		var slat_mesh: ArrayMesh = _cached_beveled_box("sedan_slat", _mv(1.06, 0.03, 0.06), _m(0.008))
		for i in 3:
			_add_mesh(root, "GrilleSlat_%d" % i, slat_mesh, mat_body, _mv(0.0, 0.35 + float(i) * 0.07, -2.38))

	# 6. Front & Rear LED headlights / taillights
	var head_mesh: ArrayMesh = _cached_beveled_box("sedan_head_led", _mv(0.52, 0.11, 0.12), _m(0.02))
	var tail_mesh: ArrayMesh = _cached_beveled_box("sedan_tail_led", _mv(1.64, 0.13, 0.12), _m(0.02))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "Headlight_%s" % ("R" if sx > 0 else "L"), head_mesh, mat_headlight,
			_mv(0.64 * sx, 0.62, -2.24), Vector3(0.0, -14.0 * sx, 0.0))
	_add_mesh(root, "RearTaillightBar", tail_mesh, mat_taillight, _mv(0.0, 0.68, 2.35))
	_add_headlight_beams(root, lod, [Vector3(-0.64, 0.62, -2.30), Vector3(0.64, 0.62, -2.30)], 0.14, 1.30, 9.5, false)

	# 7. Four independent corner hover thruster pods with downward orange-red flames
	var pod_seg: int = 20 if lod == 0 else (12 if lod == 1 else 6)
	var pod_prof: Array = [
		[ 0.22, 0.10],
		[ 0.16, 0.24],
		[ 0.06, 0.30],
		[-0.08, 0.29],
		[-0.18, 0.25],
		[-0.22, 0.21],
	]
	var pod_mesh: ArrayMesh = _cached_lathe_y("sedan_pod_%d" % lod, pod_prof, pod_seg, false)
	var ring_mesh: ArrayMesh = _cached_lathe_y("sedan_pod_ring_%d" % lod, [[-0.18, 0.23], [-0.25, 0.19]], pod_seg, true)
	var arm_mesh: ArrayMesh = _cached_beveled_box("sedan_pod_arm", _mv(0.36, 0.14, 0.32), _m(0.03))
	var core_disk: ArrayMesh = _cached_lathe_y("sedan_pod_emit_%d" % lod, [[-0.19, 0.18], [-0.20, 0.01]], maxi(6, pod_seg / 2), false)

	var corner_offsets: Array = [
		Vector3(-0.98, 0.34, -1.48),
		Vector3( 0.98, 0.34, -1.48),
		Vector3(-0.98, 0.34,  1.52),
		Vector3( 0.98, 0.34,  1.52),
	]
	for idx in corner_offsets.size():
		if lod == 2 and (idx == 1 or idx == 2):
			continue
		var off: Vector3 = corner_offsets[idx]
		var pod := Node3D.new()
		pod.name = "CornerThrusterPod_%d" % idx
		pod.position = _mv(off.x, off.y, off.z)
		root.add_child(pod)

		_add_mesh(pod, "Nacelle", pod_mesh, mat_body, Vector3.ZERO)
		if lod <= 1:
			_add_mesh(pod, "NozzleRing", ring_mesh, mat_nozzle, Vector3.ZERO)
			_add_mesh(pod, "EmitterCore", core_disk, mat_emitter, Vector3.ZERO)
			var sx: float = -1.0 if off.x < 0.0 else 1.0
			_add_mesh(pod, "MountArm", arm_mesh, mat_trim, _mv(-0.20 * sx, 0.04, 0.0))

		# Coaxial 3-layer orange-red flame (LOD0: 3 layers, LOD1: 2 layers, LOD2: 1 layer)
		var flame_layers: Array = [
			["Core",  0.10, 0.02, 0.72, 1.55, 0.35],
			["Mid",   0.16, 0.05, 0.98, 1.30, 0.20],
			["Outer", 0.22, 0.09, 1.18, 0.95, 0.10],
		]
		var max_layers: int = 3 if lod == 0 else (2 if lod == 1 else 1)
		for li in max_layers:
			var sp: Array = flame_layers[li]
			var f_mesh: ArrayMesh = _cached_plume_cone("sedan_flame_%d_%d" % [lod, li],
				_m(float(sp[1])), _m(float(sp[2])), _m(float(sp[3])), maxi(6, pod_seg / 2))
			var f_mat: ShaderMaterial = _get_thruster_mat(
				"sedan_orange_flame_%d_%d" % [idx, li],
				Color(0.84, 0.12, 0.01), # deep crimson-orange halo
				Color(1.00, 0.38, 0.04), # blazing orange-red sheath
				Color(1.00, 0.92, 0.68), # white-gold hot core
				0, float(sp[4]), 21.0 + float(idx) * 1.7, float(idx) * 3.1 + float(li) * 0.9,
				1.60, float(sp[5]), 6.0, 20.0
			)
			var f_mi: MeshInstance3D = _add_mesh(pod, "OrangeFlame_%s" % String(sp[0]),
				f_mesh, f_mat, _mv(0.0, -0.22, 0.0))
			f_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# =============================================================================
# VEHICLE 2: LUXURY HOVER SUPERCAR ("sedan_luxury") — 5.4m x 2.3m x 1.35m
# Sharp-edged flattened tetrahedron / wedge silhouette, carbon fiber + brushed
# black-gold/chrome two-tone armor, razor neon light strips, and recessed
# underbody triangular annular plasma thruster ring.
# =============================================================================

static func _build_sedan_luxury(root: Node3D, lod: int) -> void:
	var mat_carbon := _get_body_mat("lux_carbon", "carbon_fiber", Color(0.88, 0.90, 0.96),
		0.42, 0.24, Vector2(4.0, 4.0), 0.48, Vector2(3.0, 2.0), 0.78, 0.85, 0.0, Color.BLACK, 0.0, 1.35)
	var mat_gold := _get_body_mat("lux_blackgold", "brushed_metal", Color(0.76, 0.62, 0.36),
		0.94, 0.22, Vector2(3.0, 3.0), 0.30, Vector2(2.0, 2.0), 0.70, 0.65)
	var mat_chrome := _get_body_mat("lux_chrome", "brushed_metal", Color(0.82, 0.86, 0.92),
		0.96, 0.16, Vector2(3.0, 3.0), 0.22, Vector2(2.0, 2.0), 0.72, 0.70)
	var mat_glass := _get_body_mat("lux_glass", "metal_armor", Color(0.06, 0.09, 0.16),
		0.92, 0.05, Vector2(2.0, 2.0), 0.0, Vector2(1.0, 1.0), 0.90, 0.95, 1.0)
	var mat_neon_cyan := _get_body_mat("lux_neon_cyan", "brushed_metal", Color(0.75, 0.95, 1.0),
		0.2, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.5, 0.0,
		Color(0.28, 0.84, 1.0), 5.2)
	var mat_neon_rear := _get_body_mat("lux_neon_rear", "brushed_metal", Color(1.0, 0.10, 0.08),
		0.2, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.5, 0.0,
		Color(1.0, 0.08, 0.05), 6.8)

	# 1. Faceted flattened-tetrahedron / sharp wedge hull (5.4m L x 2.3m W x 1.35m H)
	var wedge_stations: Array = [
		[-2.70, _sym_poly(0.18, 0.18, 0.26, 0.26, 0.20, 0.34, 0.08, 0.36)],
		[-2.15, _sym_poly(0.68, 0.14, 0.92, 0.26, 0.86, 0.48, 0.36, 0.56)],
		[-1.30, _sym_poly(0.88, 0.10, 1.12, 0.30, 1.04, 0.68, 0.62, 0.94)],
		[-0.40, _sym_poly(0.94, 0.08, 1.15, 0.34, 1.06, 0.84, 0.78, 1.32)],
		[ 0.75, _sym_poly(0.96, 0.08, 1.15, 0.38, 1.08, 0.92, 0.84, 1.35)],
		[ 1.85, _sym_poly(0.92, 0.12, 1.12, 0.44, 1.04, 0.96, 0.76, 1.24)],
		[ 2.55, _sym_poly(0.76, 0.20, 0.98, 0.48, 0.90, 0.88, 0.56, 1.02)],
		[ 2.70, _sym_poly(0.56, 0.28, 0.78, 0.48, 0.72, 0.76, 0.44, 0.84)],
	]
	var hull_mesh: ArrayMesh = _cached_poly_loft("lux_wedge_hull", wedge_stations, false)
	_add_mesh(root, "WedgeCarbonHull", hull_mesh, mat_carbon, Vector3.ZERO)

	# 2. Faceted stealth diamond canopy (reflective dark glass)
	var canopy_stations: Array = [
		[-1.42, _sym_poly(0.42, 0.86, 0.48, 0.90, 0.44, 0.92, 0.22, 0.96)],
		[-0.62, _sym_poly(0.74, 0.92, 0.78, 1.02, 0.70, 1.24, 0.48, 1.34)],
		[ 0.72, _sym_poly(0.76, 0.94, 0.80, 1.04, 0.72, 1.28, 0.52, 1.35)],
		[ 1.66, _sym_poly(0.62, 0.96, 0.66, 1.02, 0.58, 1.14, 0.36, 1.18)],
	]
	var canopy_mesh: ArrayMesh = _cached_poly_loft("lux_canopy", canopy_stations, false)
	_add_mesh(root, "DiamondCanopy", canopy_mesh, mat_glass, Vector3.ZERO)

	# 3. Brushed black-gold side aero blades & silver-chrome dorsal spine + rear diffuser fins
	if lod <= 1:
		var blade_mesh: ArrayMesh = _cached_beveled_box("lux_side_blade", _mv(0.14, 0.22, 3.85), _m(0.03))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "GoldAeroBlade_%s" % ("R" if sx > 0 else "L"), blade_mesh, mat_gold,
				_mv(1.08 * sx, 0.42, 0.15), Vector3(0.0, 0.0, -14.0 * sx))

	# Conformal dorsal chrome spine: hugs the sloped windshield (-0.78m) across roof crown to rear deck (+1.84m)
	var spine_stations: Array = [
		[-0.78, _sym_poly(0.05, 1.22, 0.07, 1.24, 0.06, 1.27, 0.02, 1.28)],
		[-0.56, _sym_poly(0.11, 1.31, 0.14, 1.33, 0.12, 1.36, 0.05, 1.37)],
		[ 0.05, _sym_poly(0.12, 1.32, 0.15, 1.34, 0.13, 1.37, 0.06, 1.38)],
		[ 0.72, _sym_poly(0.12, 1.32, 0.15, 1.34, 0.13, 1.37, 0.06, 1.38)],
		[ 1.38, _sym_poly(0.10, 1.20, 0.13, 1.22, 0.11, 1.25, 0.04, 1.26)],
		[ 1.84, _sym_poly(0.06, 1.13, 0.08, 1.15, 0.07, 1.17, 0.02, 1.18)],
	]
	var spine_mesh: ArrayMesh = _cached_poly_loft("lux_chrome_spine_conformal", spine_stations, false)
	_add_mesh(root, "ChromeDorsalTrim", spine_mesh, mat_chrome, Vector3.ZERO)

	if lod <= 1:
		var fin_mesh: ArrayMesh = _cached_beveled_box("lux_diffuser_fin", _mv(0.06, 0.28, 0.62), _m(0.015))
		for fi in [-2, -1, 1, 2]:
			_add_mesh(root, "DiffuserFin_%d" % fi, fin_mesh, mat_gold, _mv(float(fi) * 0.34, 0.34, 2.38))

	# 4. Sharp wrap-around neon light strips (front DRL V-blade, side strips, rear full-width laser bar)
	if lod <= 1:
		var drl_mesh: ArrayMesh = _cached_beveled_box("lux_drl", _mv(0.86, 0.045, 0.06), _m(0.01))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "FrontNeonBlade_%s" % ("R" if sx > 0 else "L"), drl_mesh, mat_neon_cyan,
				_mv(0.54 * sx, 0.42, -2.38), Vector3(0.0, -24.0 * sx, 0.0))
		var side_strip: ArrayMesh = _cached_beveled_box("lux_side_neon", _mv(0.04, 0.045, 3.60), _m(0.008))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "SideNeonStrip_%s" % ("R" if sx > 0 else "L"), side_strip, mat_neon_cyan,
				_mv(1.13 * sx, 0.36, 0.12))
	var mat_lux_head := _get_body_mat("lux_head_led", "brushed_metal", Color(0.95, 0.98, 1.0),
		0.2, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.5, 0.0, Color(0.90, 0.96, 1.0), 6.5)
	var lux_head_mesh: ArrayMesh = _cached_beveled_box("lux_head_mesh", _mv(0.54, 0.08, 0.10), _m(0.015))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "LuxuryHeadlight_%s" % ("R" if sx > 0 else "L"), lux_head_mesh, mat_lux_head,
			_mv(0.62 * sx, 0.42, -2.42), Vector3(0.0, -24.0 * sx, 0.0))
	var rear_strip: ArrayMesh = _cached_beveled_box("lux_rear_neon", _mv(1.98, 0.12, 0.09), _m(0.015))
	_add_mesh(root, "RearLaserBar", rear_strip, mat_neon_rear, _mv(0.0, 0.78, 2.67))
	_add_headlight_beams(root, lod, [Vector3(-0.62, 0.42, -2.46), Vector3(0.62, 0.42, -2.46)], 0.13, 1.40, 11.5, false)

	# 5. Recessed underbody TRIANGULAR ANNULAR THRUSTER RING (apex -Z, wide base +Z)
	var tri_subdiv: int = 8 if lod == 0 else (4 if lod == 1 else 2)
	var tri_pts: Array = _build_rounded_triangle_xz(_m(0.95), _m(-1.75), _m(1.55), tri_subdiv)
	if lod <= 1:
		var tri_frame_outer: ArrayMesh = _cached_ring_curtain("lux_tri_frame_%d" % lod,
			tri_pts, _m(0.14), _m(0.01), 0.94)
		_add_mesh(root, "TriangularNozzleFrame", tri_frame_outer, mat_chrome, Vector3.ZERO)

	# Dual-layer (LOD0/1) or single-layer (LOD2) triangular annular plasma curtain
	var ring_layers: Array = [
		["InnerPlasma", 0.02, -0.58, 0.90, 1.65, 0.45],
		["OuterPlasma", 0.01, -0.82, 1.06, 1.15, 0.20],
	]
	var max_rl: int = 2 if lod <= 1 else 1
	for li in max_rl:
		var sp: Array = ring_layers[li]
		var r_mesh: ArrayMesh = _cached_ring_curtain("lux_tri_plume_%d_%d" % [lod, li],
			tri_pts, _m(float(sp[1])), _m(float(sp[2])), float(sp[3]))
		var r_mat: ShaderMaterial = _get_thruster_mat(
			"lux_tri_plasma_mat_%d" % li,
			Color(0.28, 0.14, 1.00), # deep electric violet-blue halo
			Color(0.22, 0.78, 1.00), # pulsing cyan-blue plasma sheath
			Color(0.94, 0.90, 1.00), # white-violet core
			1, float(sp[4]), 16.0, 7.3 + float(li) * 2.1,
			1.45, float(sp[5]), 9.0, 16.0
		)
		var r_mi: MeshInstance3D = _add_mesh(root, "TriangularRingPlume_%s" % String(sp[0]),
			r_mesh, r_mat, Vector3.ZERO)
		r_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# =============================================================================
# VEHICLE 3: HEAVY CARGO TRUCK ("cargo_truck") — 11.5m x 3.8m x 3.6m
# Broad flat parkour-ready roof deck, corrugated industrial cargo box, warning
# stripe bumpers, multi-pane armored cab, and TWO DETACHED GIANT OUTBOARD
# CYLINDRICAL THRUSTERS mounted on heavy mechanical cantilever arms.
# =============================================================================

static func _build_cargo_truck(root: Node3D, lod: int) -> void:
	var mat_cargo := _get_body_mat("truck_cargo", "corrugated_cargo", Color(0.52, 0.56, 0.60),
		0.62, 0.48, Vector2(5.0, 2.0), 0.35, Vector2(4.0, 2.0), 0.62, 0.25, 0.0, Color.BLACK, 0.0, 1.45)
	var mat_cab := _get_body_mat("truck_cab", "metal_armor", Color(0.26, 0.32, 0.38),
		0.72, 0.38, Vector2(2.5, 2.5), 0.48, Vector2(2.0, 2.0), 0.66, 0.45)
	var mat_deck := _get_body_mat("truck_deck", "antislip_deck", Color(0.66, 0.70, 0.74),
		0.58, 0.54, Vector2(6.0, 12.0), 0.30, Vector2(3.0, 6.0), 0.55, 0.15, 0.0, Color.BLACK, 0.0, 1.4)
	var mat_warn := _get_body_mat("truck_warn", "warning_stripe", Color(1.0, 1.0, 1.0),
		0.35, 0.52, Vector2(4.0, 1.0), 0.18, Vector2(2.0, 1.0), 0.45, 0.20)
	var mat_steel := _get_body_mat("truck_steel", "brushed_metal", Color(0.18, 0.20, 0.23),
		0.86, 0.42, Vector2(3.0, 3.0), 0.36, Vector2(2.0, 2.0), 0.52, 0.25)
	var mat_glass := _get_body_mat("truck_glass", "metal_armor", Color(0.08, 0.16, 0.22),
		0.86, 0.08, Vector2(1.5, 1.5), 0.0, Vector2(1.0, 1.0), 0.80, 0.85, 1.0)
	var mat_flood := _get_body_mat("truck_flood", "brushed_metal", Color(1.0, 0.94, 0.76),
		0.2, 0.12, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.4, 0.0,
		Color(1.0, 0.90, 0.60), 6.6)
	var mat_tail := _get_body_mat("truck_tail", "brushed_metal", Color(1.0, 0.10, 0.05),
		0.2, 0.12, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.4, 0.0,
		Color(1.0, 0.08, 0.04), 6.5)

	# 1. Heavy corrugated main cargo container (8.6m L x 3.8m W x 3.35m H, z from -2.85m to +5.75m)
	var box_mesh: ArrayMesh = _cached_beveled_box("truck_cargo_box", _mv(3.76, 3.25, 8.60), _m(0.12))
	_add_mesh(root, "CargoContainer", box_mesh, mat_cargo, _mv(0.0, 1.80, 1.45))

	# 2. Forward armored cab (2.8m L x 3.55m W x 3.25m H, z from -5.75m to -2.95m)
	var cab_mesh: ArrayMesh = _cached_beveled_box("truck_cab_hull", _mv(3.54, 3.15, 2.80), _m(0.16))
	_add_mesh(root, "ArmoredCab", cab_mesh, mat_cab, _mv(0.0, 1.75, -4.35))

	# 3. Broad, flat, continuous parkour-ready anti-slip top deck at Y = 3.60m
	var deck_mesh: ArrayMesh = _cached_beveled_box("truck_top_deck", _mv(3.74, 0.16, 11.10), _m(0.04))
	_add_mesh(root, "ParkourRoofDeck", deck_mesh, mat_deck, _mv(0.0, 3.52, 0.05))

	# Low perimeter tie-down rails & roof reinforcement ribs (kept low <= 0.12m so parkour never snags)
	if lod <= 1:
		var rail_mesh: ArrayMesh = _cached_beveled_box("truck_roof_rail", _mv(0.10, 0.12, 10.60), _m(0.02))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "RoofGuardRail_%s" % ("R" if sx > 0 else "L"), rail_mesh, mat_steel,
				_mv(1.80 * sx, 3.64, 0.05))
		var rib_mesh: ArrayMesh = _cached_beveled_box("truck_side_rib", _mv(3.86, 0.14, 0.20), _m(0.03))
		for zi in [-2.2, 0.0, 2.2, 4.4]:
			_add_mesh(root, "ContainerFrameRib_%.1f" % zi, rib_mesh, mat_steel, _mv(0.0, 3.42, zi))

	# 4. Warning-stripe lower bumper skirts (front, rear)
	var front_bumper: ArrayMesh = _cached_beveled_box("truck_front_bump", _mv(3.64, 0.44, 0.34), _m(0.05))
	_add_mesh(root, "FrontWarningBumper", front_bumper, mat_warn, _mv(0.0, 0.36, -5.66))
	var rear_bumper: ArrayMesh = _cached_beveled_box("truck_rear_bump", _mv(3.78, 0.44, 0.28), _m(0.05))
	_add_mesh(root, "RearWarningBumper", rear_bumper, mat_warn, _mv(0.0, 0.36, 5.68))

	# 5. Multi-pane armored bulletproof cab windshields (front split + angled side panes)
	var ws_center: ArrayMesh = _cached_beveled_box("truck_ws_center", _mv(1.26, 0.88, 0.10), _m(0.02))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "CabWindshield_%s" % ("R" if sx > 0 else "L"), ws_center, mat_glass,
			_mv(0.76 * sx, 2.48, -5.73), Vector3(-10.0, -6.0 * sx, 0.0))
	if lod <= 1:
		var ws_side: ArrayMesh = _cached_beveled_box("truck_ws_side", _mv(0.10, 0.82, 1.15), _m(0.02))
		for sx in [-1.0, 1.0]:
			_add_mesh(root, "CabSideGlass_%s" % ("R" if sx > 0 else "L"), ws_side, mat_glass,
				_mv(1.76 * sx, 2.46, -4.85))

	# Heavy front headlights & rear taillights
	var flood_mesh: ArrayMesh = _cached_beveled_box("truck_flood_mesh", _mv(0.68, 0.24, 0.12), _m(0.02))
	var tail_mesh: ArrayMesh = _cached_beveled_box("truck_tail_mesh", _mv(0.62, 0.26, 0.12), _m(0.02))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "FrontFloodlight_%s" % ("R" if sx > 0 else "L"), flood_mesh, mat_flood,
			_mv(1.24 * sx, 0.96, -5.77))
		_add_mesh(root, "RearTaillight_%s" % ("R" if sx > 0 else "L"), tail_mesh, mat_tail,
			_mv(1.38 * sx, 0.96, 5.77))
	var truck_tail_bar: ArrayMesh = _cached_beveled_box("truck_tail_bar", _mv(3.30, 0.16, 0.10), _m(0.02))
	_add_mesh(root, "RearTaillightBar", truck_tail_bar, mat_tail, _mv(0.0, 3.22, 5.77))
	_add_headlight_beams(root, lod, [Vector3(-1.24, 0.96, -5.82), Vector3(1.24, 0.96, -5.82)], 0.26, 2.15, 14.0, true)

	# 6. TWO DETACHED GIANT OUTBOARD CYLINDRICAL THRUSTERS on heavy mechanical cantilever arms
	var cyl_seg: int = 24 if lod == 0 else (14 if lod == 1 else 8)
	var cyl_prof: Array = [
		[ 1.35, 0.35],
		[ 1.25, 0.78],
		[ 0.95, 0.92],
		[-0.55, 0.92],
		[-0.85, 0.84],
		[-1.05, 0.72],
	]
	var cyl_mesh: ArrayMesh = _cached_lathe_y("truck_giant_cyl_%d" % lod, cyl_prof, cyl_seg, false)
	var vec_ring: ArrayMesh = _cached_lathe_y("truck_vec_ring_%d" % lod,
		[[-0.88, 0.80], [-1.18, 0.68]], cyl_seg, true)
	var louver_ring: ArrayMesh = _cached_lathe_y("truck_louver_%d" % lod,
		[[0.08, 0.98], [-0.08, 0.98]], cyl_seg, true)
	var arm_upper: ArrayMesh = _cached_beveled_box("truck_cantilever_up", _mv(1.35, 0.36, 1.10), _m(0.05))
	var arm_brace: ArrayMesh = _cached_beveled_box("truck_cantilever_brace", _mv(1.42, 0.24, 0.72), _m(0.04))

	for idx in 2:
		var sx: float = -1.0 if idx == 0 else 1.0
		var side_tag: String = "L" if idx == 0 else "R"

		# Heavy mechanical cantilever arms connecting hull flank (x = +/-1.88m) to detached pod (x = +/-3.05m)
		if lod <= 1:
			_add_mesh(root, "CantileverArmTop_%s" % side_tag, arm_upper, mat_steel,
				_mv(2.32 * sx, 2.25, 0.45))
		if lod <= 1:
			_add_mesh(root, "CantileverArmBrace_%s" % side_tag, arm_brace, mat_warn,
				_mv(2.30 * sx, 1.38, 0.45), Vector3(0.0, 0.0, 24.0 * sx))

		var thruster := Node3D.new()
		thruster.name = "OutboardGiantThruster_%s" % side_tag
		thruster.position = _mv(3.05 * sx, 1.55, 0.45)
		root.add_child(thruster)

		_add_mesh(thruster, "CylinderCasing", cyl_mesh, mat_cab, Vector3.ZERO)
		if lod <= 1:
			_add_mesh(thruster, "VectoringNozzleRing", vec_ring, mat_steel, Vector3.ZERO)

		# Radial cooling louvers
		if lod <= 1:
			for li in 3:
				_add_mesh(thruster, "CoolingLouver_%d" % li, louver_ring, mat_steel,
					_mv(0.0, 0.65 - float(li) * 0.34, 0.0))

		# High-energy downward giant cylindrical thruster plume
		var truck_plumes: Array = [
			["Core",  0.46, 0.12, 2.35, 1.65, 0.55],
			["Mid",   0.64, 0.26, 3.05, 1.35, 0.35],
			["Outer", 0.78, 0.42, 3.55, 0.95, 0.20],
		]
		var max_tp: int = 3 if lod == 0 else (2 if lod == 1 else 1)
		for li in max_tp:
			var sp: Array = truck_plumes[li]
			var p_mesh: ArrayMesh = _cached_plume_cone("truck_plume_%d_%d" % [lod, li],
				_m(float(sp[1])), _m(float(sp[2])), _m(float(sp[3])), maxi(8, cyl_seg / 2))
			var p_mat: ShaderMaterial = _get_thruster_mat(
				"truck_heavy_plume_%d_%d" % [idx, li],
				Color(0.82, 0.24, 0.02), # deep industrial thermal amber-red halo
				Color(1.00, 0.54, 0.10), # heavy gold-orange roar sheath
				Color(1.00, 0.95, 0.78), # incandescent core
				0, float(sp[4]), 14.5 + float(idx) * 1.9, 11.2 + float(idx) * 4.7 + float(li),
				1.38, float(sp[5]), 6.0, 14.0
			)
			var p_mi: MeshInstance3D = _add_mesh(thruster, "HeavyPlume_%s" % String(sp[0]),
				p_mesh, p_mat, _mv(0.0, -1.10, 0.0))
			p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# =============================================================================
# VEHICLE 4: TACTICAL POLICE CRUISER ("police_car") — 7.2m x 4.4m x 2.2m
# Wide, flat rectangular combat platform on top (anti-slip metal grating + low
# corner guardrail posts, sized for 1 Blade + 1 Wheel + 2 Sentinels + Player).
# Prominent flashing RED sirens (or flashing BLUE when is_target_blue = true),
# plus bottom annular hover thruster + large rear afterburner thruster.
# =============================================================================

static func _build_police_car(root: Node3D, lod: int, is_target_blue: bool) -> void:
	var mat_armor := _get_body_mat("pol_armor", "police_armor", Color(0.16, 0.20, 0.28),
		0.74, 0.34, Vector2(3.5, 3.5), 0.50, Vector2(3.0, 3.0), 0.72, 0.50, 0.0, Color.BLACK, 0.0, 1.3)
	var mat_deck := _get_body_mat("pol_deck", "antislip_deck", Color(0.56, 0.62, 0.70),
		0.62, 0.50, Vector2(6.0, 9.0), 0.34, Vector2(4.0, 6.0), 0.60, 0.20, 0.0, Color.BLACK, 0.0, 1.45)
	var mat_trim := _get_body_mat("pol_trim", "brushed_metal", Color(0.76, 0.80, 0.86),
		0.88, 0.26, Vector2(2.5, 2.5), 0.28, Vector2(2.0, 2.0), 0.65, 0.45)
	var mat_glass := _get_body_mat("pol_glass", "metal_armor", Color(0.06, 0.14, 0.24),
		0.90, 0.06, Vector2(1.5, 1.5), 0.0, Vector2(1.0, 1.0), 0.85, 0.90, 1.0)
	var mat_nozzle := _get_body_mat("pol_nozzle", "brushed_metal", Color(0.11, 0.13, 0.17),
		0.92, 0.38, Vector2(2.0, 2.0), 0.30, Vector2(2.0, 2.0), 0.45, 0.25)

	var accent_col: Color = Color(0.14, 0.62, 1.0) if is_target_blue else Color(1.0, 0.14, 0.10)
	var accent_key: String = "pol_accent_blue" if is_target_blue else "pol_accent_red"
	var mat_accent := _get_body_mat(accent_key, "brushed_metal", accent_col,
		0.3, 0.15, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.4, 0.0, accent_col, 2.6)

	# 1. Sloped armored lower hull (tapers upward into the broad 7.2m x 4.4m combat deck)
	var hull_stations: Array = [
		[-3.60, _sym_poly(1.35, 0.36, 1.65, 0.85, 1.95, 1.72, 1.90, 2.04)],
		[-2.85, _sym_poly(1.65, 0.18, 2.10, 0.72, 2.20, 1.78, 2.15, 2.06)],
		[-1.60, _sym_poly(1.80, 0.12, 2.20, 0.72, 2.20, 1.84, 2.18, 2.08)],
		[ 1.60, _sym_poly(1.80, 0.12, 2.20, 0.72, 2.20, 1.84, 2.18, 2.08)],
		[ 2.95, _sym_poly(1.68, 0.20, 2.12, 0.78, 2.18, 1.82, 2.14, 2.06)],
		[ 3.60, _sym_poly(1.42, 0.34, 1.78, 0.88, 1.96, 1.74, 1.92, 2.04)],
	]
	var hull_mesh: ArrayMesh = _cached_poly_loft("pol_hull", hull_stations, false)
	_add_mesh(root, "TacticalLowerHull", hull_mesh, mat_armor, Vector3.ZERO)

	# 2. WIDE FLAT RECTANGULAR COMBAT PLATFORM at Y = 2.20m (6.76m x 4.16m clear grated arena)
	var deck_mesh: ArrayMesh = _cached_beveled_box("pol_combat_deck", _mv(4.36, 0.20, 7.06), _m(0.06))
	_add_mesh(root, "CombatDeckPlatform", deck_mesh, mat_deck, _mv(0.0, 2.10, 0.0))

	# Tactical illuminated perimeter deck trim strips
	var side_trim: ArrayMesh = _cached_beveled_box("pol_side_trim", _mv(0.08, 0.09, 6.80), _m(0.015))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "DeckRimStrip_%s" % ("R" if sx > 0 else "L"), side_trim, mat_accent,
			_mv(2.19 * sx, 2.12, 0.0))

	# Detailed corner crash guardrail posts + deck tie-down rings (merged into 1 draw call)
	if lod <= 1:
		var guard_ring_mesh: ArrayMesh = _cached_police_deck_hardware(lod)
		_add_mesh(root, "CombatDeckGuardrailsAndRings", guard_ring_mesh, mat_trim, Vector3.ZERO)

	# 3. Armored forward cockpit visor & reinforced prow bumper
	var visor_mesh: ArrayMesh = _cached_beveled_box("pol_visor", _mv(2.65, 0.56, 0.16), _m(0.03))
	_add_mesh(root, "ArmoredCockpitVisor", visor_mesh, mat_glass, _mv(0.0, 1.28, -3.48), Vector3(-18.0, 0.0, 0.0))
	var prow_mesh: ArrayMesh = _cached_beveled_box("pol_prow", _mv(3.40, 0.38, 0.30), _m(0.06))
	_add_mesh(root, "RammingProw", prow_mesh, mat_trim, _mv(0.0, 0.62, -3.56))
	var mat_pol_head := _get_body_mat("pol_head_led", "brushed_metal", Color(0.95, 0.98, 1.0),
		0.2, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.4, 0.0, Color(0.90, 0.96, 1.0), 6.6)
	var mat_pol_tail := _get_body_mat("pol_tail_led", "brushed_metal", Color(1.0, 0.10, 0.05),
		0.2, 0.10, Vector2(1.0, 1.0), 0.0, Vector2(1.0, 1.0), 0.2, 0.4, 0.0, Color(1.0, 0.08, 0.04), 6.4)
	var pol_head_mesh: ArrayMesh = _cached_beveled_box("pol_head_mesh", _mv(0.76, 0.20, 0.12), _m(0.02))
	for sx in [-1.0, 1.0]:
		_add_mesh(root, "PoliceHeadlight_%s" % ("R" if sx > 0 else "L"), pol_head_mesh, mat_pol_head, _mv(1.24 * sx, 0.92, -3.58))
	var pol_tail_mesh: ArrayMesh = _cached_beveled_box("pol_tail_mesh", _mv(3.40, 0.15, 0.12), _m(0.02))
	_add_mesh(root, "PoliceRearTaillightBar", pol_tail_mesh, mat_pol_tail, _mv(0.0, 1.56, 3.60))
	_add_headlight_beams(root, lod, [Vector3(-1.24, 0.92, -3.64), Vector3(1.24, 0.92, -3.64)], 0.22, 1.85, 12.5, false)

	# 4. FLASHING RED / BLUE SIRENS (underbody strobe bars + flank bars + corner beacons + lightweight halos)
	var siren_mat_a: ShaderMaterial = _make_siren_mat(is_target_blue, 0.0, false, 3.6)
	var siren_mat_b: ShaderMaterial = _make_siren_mat(is_target_blue, 0.5, false, 3.6)
	var halo_mat_a: ShaderMaterial = _make_siren_mat(is_target_blue, 0.0, true, 2.2)
	var halo_mat_b: ShaderMaterial = _make_siren_mat(is_target_blue, 0.5, true, 2.2)

	# Underbody & flank prominent strobe lightbars (smooth segmented capsules for halo & underbody bars)
	var cap_rseg: int = 16 if lod == 0 else 10
	var cap_rings: int = 5 if lod == 0 else 3
	var under_bar: ArrayMesh = _cached_capsule_z("pol_siren_under_cap_%d" % lod, _m(0.11), _m(4.35), cap_rseg, cap_rings)
	var front_bar: ArrayMesh = _cached_beveled_box("pol_siren_front", _mv(2.40, 0.16, 0.16), _m(0.03))
	var halo_bar: ArrayMesh = _cached_capsule_z("pol_siren_halo_cap_%d" % lod, _m(0.36), _m(4.85), cap_rseg, cap_rings)
	for sx in [-1.0, 1.0]:
		var sm_bar: ShaderMaterial = siren_mat_a if sx < 0.0 else siren_mat_b
		var hm_bar: ShaderMaterial = halo_mat_a if sx < 0.0 else halo_mat_b
		var m_bar: MeshInstance3D = _add_mesh(root, "UnderbodySirenBar_%s" % ("L" if sx < 0 else "R"),
			under_bar, sm_bar, _mv(2.04 * sx, 0.34, 0.0))
		m_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if lod <= 1:
			var m_halo: MeshInstance3D = _add_mesh(root, "UnderbodySirenHalo_%s" % ("L" if sx < 0 else "R"),
				halo_bar, hm_bar, _mv(2.14 * sx, 0.34, 0.0))
			m_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var m_front: MeshInstance3D = _add_mesh(root, "FrontSirenBar", front_bar, siren_mat_a, _mv(0.0, 1.88, -3.52))
	m_front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m_rear: MeshInstance3D = _add_mesh(root, "RearSirenBar", front_bar, siren_mat_b, _mv(0.0, 1.88, 3.52))
	m_rear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Four corner beacon lenses mounted right on the corner posts
	var beacon_mesh: ArrayMesh = _cached_beveled_box("pol_corner_beacon", _mv(0.22, 0.16, 0.22), _m(0.04))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var use_a: bool = ((sx * sz) > 0.0)
			var b_mi: MeshInstance3D = _add_mesh(root, "CornerBeacon_%d_%d" % [int(sx), int(sz)],
				beacon_mesh, siren_mat_a if use_a else siren_mat_b,
				_mv(2.06 * sx, 2.52, 3.36 * sz))
			b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Single lightweight non-shadow-casting OmniLight3D for wet-surface siren bounce (LOD 0/1 only)
	if lod <= 1:
		var glow_light := OmniLight3D.new()
		glow_light.name = "SirenGlowLight"
		glow_light.position = _mv(0.0, 0.15, 0.0)
		glow_light.light_color = Color(0.16, 0.56, 1.0) if is_target_blue else Color(1.0, 0.14, 0.10)
		glow_light.light_energy = 2.2
		glow_light.omni_range = _m(7.5)
		glow_light.shadow_enabled = false
		root.add_child(glow_light)

	# 5. BOTTOM ANNULAR HOVER THRUSTER RING
	var ring_seg: int = 24 if lod == 0 else (14 if lod == 1 else 8)
	var circle_pts: Array = _build_circle_xz(_m(1.48), ring_seg)
	var ring_frame: ArrayMesh = _cached_ring_curtain("pol_bot_ring_frame_%d" % lod,
		circle_pts, _m(0.18), _m(0.0), 0.94)
	_add_mesh(root, "BottomHoverRingFrame", ring_frame, mat_nozzle, Vector3.ZERO)

	var bot_plume_mesh: ArrayMesh = _cached_ring_curtain("pol_bot_ring_plume_%d" % lod,
		circle_pts, _m(0.02), _m(-0.95), 0.92)
	var bot_plume_mat: ShaderMaterial = _get_thruster_mat(
		"pol_bot_ring_mat",
		Color(0.06, 0.24, 0.98),
		Color(0.24, 0.72, 1.00),
		Color(0.86, 0.96, 1.00),
		1, 1.45, 18.0, 19.4, 1.50, 0.35, 8.0, 18.0
	)
	var bot_mi: MeshInstance3D = _add_mesh(root, "BottomRingPlume", bot_plume_mesh, bot_plume_mat, Vector3.ZERO)
	bot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 6. LARGE REAR-FACING AFTERBURNER THRUSTER (pointing +Z for high-speed pursuit thrust)
	var rear_prof: Array = [
		[ 0.55, 0.52],
		[ 0.35, 0.86],
		[-0.25, 0.86],
		[-0.55, 0.76],
		[-0.75, 0.64],
	]
	var rear_seg: int = 22 if lod == 0 else (12 if lod == 1 else 8)
	var rear_cowling: ArrayMesh = _cached_lathe_y("pol_rear_cowl_%d" % lod, rear_prof, rear_seg, false)
	var rear_nozzle: ArrayMesh = _cached_lathe_y("pol_rear_noz_%d" % lod,
		[[-0.58, 0.70], [-0.88, 0.58]], rear_seg, true)

	var rear_pod := Node3D.new()
	rear_pod.name = "RearAfterburnerThruster"
	rear_pod.position = _mv(0.0, 1.02, 3.62)
	# Rotate -Y lathe axis to point along +Z (rearward)
	rear_pod.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	root.add_child(rear_pod)

	_add_mesh(rear_pod, "AfterburnerCowl", rear_cowling, mat_armor, Vector3.ZERO)
	_add_mesh(rear_pod, "AfterburnerPetals", rear_nozzle, mat_nozzle, Vector3.ZERO)

	var rear_plumes: Array = [
		["Core",  0.34, 0.06, 2.45, 1.85, 0.85],
		["Mid",   0.50, 0.16, 3.25, 1.45, 0.60],
		["Outer", 0.62, 0.28, 3.80, 1.00, 0.40],
	]
	var max_rp: int = 3 if lod == 0 else (2 if lod == 1 else 1)
	for li in max_rp:
		var sp: Array = rear_plumes[li]
		var rp_mesh: ArrayMesh = _cached_plume_cone("pol_rear_plume_%d_%d" % [lod, li],
			_m(float(sp[1])), _m(float(sp[2])), _m(float(sp[3])), maxi(8, rear_seg / 2))
		var rp_mat: ShaderMaterial = _get_thruster_mat(
			"pol_rear_afterburner_%d" % li,
			Color(0.08, 0.30, 1.00),
			Color(0.26, 0.78, 1.00),
			Color(0.92, 0.98, 1.00),
			0, float(sp[4]), 24.0, 27.3 + float(li) * 1.4,
			1.35, float(sp[5]), 6.0, 22.0
		)
		var rp_mi: MeshInstance3D = _add_mesh(rear_pod, "AfterburnerPlume_%s" % String(sp[0]),
			rp_mesh, rp_mat, _mv(0.0, -0.78, 0.0))
		rp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# =============================================================================
# PROCEDURAL GEOMETRY HELPERS (WITH SMOOTH/HARD NORMALS, UVs & TANGENTS)
# =============================================================================

static func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, mat: Material,
		pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


## Helper to build a symmetric 8-point cross section polygon (in meters) around X=0.
static func _sym_poly(x0: float, y0: float, x1: float, y1: float,
		x2: float, y2: float, x3: float, y3: float) -> Array:
	return [
		Vector2( x0, y0), Vector2( x1, y1), Vector2( x2, y2), Vector2( x3, y3),
		Vector2(-x3, y3), Vector2(-x2, y2), Vector2(-x1, y1), Vector2(-x0, y0),
	]


static func _build_rounded_triangle_xz(half_w: float, z_front: float, z_rear: float, subdiv: int) -> Array:
	var corners: Array = [
		Vector2(0.0, z_front),
		Vector2(half_w, z_rear),
		Vector2(-half_w, z_rear),
	]
	var pts: Array = []
	for ci in 3:
		var a: Vector2 = corners[ci]
		var b: Vector2 = corners[(ci + 1) % 3]
		var prev_c: Vector2 = corners[(ci + 2) % 3]
		var corner_in: Vector2 = a.lerp(prev_c, 0.12)
		var corner_out: Vector2 = a.lerp(b, 0.12)
		pts.append(corner_in)
		pts.append(a.lerp(corner_in.lerp(corner_out, 0.5), 0.45))
		pts.append(corner_out)
		for s in range(1, subdiv):
			var t: float = float(s) / float(subdiv)
			pts.append(corner_out.lerp(b.lerp(a, 0.12), t))
	return pts


static func _build_circle_xz(radius: float, segs: int) -> Array:
	var pts: Array = []
	for i in segs:
		var ang: float = TAU * float(i) / float(segs)
		pts.append(Vector2(cos(ang) * radius, sin(ang) * radius))
	return pts


static func _emit_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, flat_normal: bool = false) -> void:
	var cross: Vector3 = (b - a).cross(c - a)
	if cross.length_squared() < 1e-12:
		return
	if flat_normal:
		var n: Vector3 = (-cross).normalized()
		st.set_normal(n)
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_normal(n)
		st.set_uv(ub)
		st.add_vertex(b)
		st.set_normal(n)
		st.set_uv(uc)
		st.add_vertex(c)
	else:
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_uv(ub)
		st.add_vertex(b)
		st.set_uv(uc)
		st.add_vertex(c)


static func _emit_quad_outward(st: SurfaceTool, p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3,
		u00: Vector2, u10: Vector2, u11: Vector2, u01: Vector2,
		guide_out: Vector3, flat_normal: bool) -> void:
	var g: Vector3 = (p10 - p00).cross(p11 - p00)
	if g.dot(guide_out) > 0.0:
		_emit_tri(st, p00, p11, p10, u00, u11, u10, flat_normal)
		_emit_tri(st, p00, p01, p11, u00, u01, u11, flat_normal)
	else:
		_emit_tri(st, p00, p10, p11, u00, u10, u11, flat_normal)
		_emit_tri(st, p00, p11, p01, u00, u11, u01, flat_normal)


static func _cached_loft_z(cache_key: String, stations_m: Array, radial_seg: int, smooth: bool) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0 if smooth else -1)

	var rings: Array = []
	var centers: Array = []
	for s_idx in stations_m.size():
		var s: Array = stations_m[s_idx]
		var z: float = _m(float(s[0]))
		var rx: float = _m(float(s[1]))
		var ry_t: float = _m(float(s[2]))
		var ry_b: float = _m(float(s[3]))
		var yc: float = _m(float(s[4]))
		var p_exp: float = float(s[5])
		var ring: Array = []
		for r in radial_seg:
			var ang: float = TAU * float(r) / float(radial_seg)
			var ca: float = cos(ang)
			var sa: float = sin(ang)
			var sx_v: float = signf(ca) * pow(absf(ca), 2.0 / p_exp)
			var sy_v: float = signf(sa) * pow(absf(sa), 2.0 / p_exp)
			var ry: float = ry_t if sa >= 0.0 else ry_b
			ring.append(Vector3(sx_v * rx, yc + sy_v * ry, z))
		rings.append(ring)
		centers.append(Vector3(0.0, yc, z))

	var n_st: int = rings.size()
	for i in range(n_st - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var c_mid: Vector3 = (centers[i] + centers[i + 1]) * 0.5
		var v0: float = float(i) / float(n_st - 1)
		var v1: float = float(i + 1) / float(n_st - 1)
		for j in radial_seg:
			var jn: int = (j + 1) % radial_seg
			var u0: float = float(j) / float(radial_seg)
			var u1: float = float(j + 1) / float(radial_seg)
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[jn]
			var p11: Vector3 = r1[jn]
			var p01: Vector3 = r1[j]
			var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
			_emit_quad_outward(st, p00, p10, p11, p01,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1),
				mid - c_mid, not smooth)

	var c_front: Vector3 = centers[0]
	var r_front: Array = rings[0]
	for j in radial_seg:
		var jn: int = (j + 1) % radial_seg
		_emit_quad_outward(st, c_front, r_front[j], r_front[jn], c_front,
			Vector2(0.5, 0.5), Vector2(float(j) / float(radial_seg), 0.0),
			Vector2(float(j + 1) / float(radial_seg), 0.0), Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, -1.0), not smooth)
	var c_rear: Vector3 = centers[n_st - 1]
	var r_rear: Array = rings[n_st - 1]
	for j in radial_seg:
		var jn: int = (j + 1) % radial_seg
		_emit_quad_outward(st, c_rear, r_rear[jn], r_rear[j], c_rear,
			Vector2(0.5, 0.5), Vector2(float(j + 1) / float(radial_seg), 1.0),
			Vector2(float(j) / float(radial_seg), 1.0), Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, 1.0), not smooth)

	if smooth:
		st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


static func _cached_poly_loft(cache_key: String, stations_m: Array, smooth: bool) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0 if smooth else -1)

	var rings: Array = []
	var centers: Array = []
	for s in stations_m:
		var z: float = _m(float(s[0]))
		var poly: Array = s[1]
		var ring: Array = []
		var avg_y: float = 0.0
		for pt in poly:
			var v2: Vector2 = pt as Vector2
			var vx: float = _m(v2.x)
			var vy: float = _m(v2.y)
			ring.append(Vector3(vx, vy, z))
			avg_y += vy
		rings.append(ring)
		centers.append(Vector3(0.0, avg_y / float(poly.size()), z))

	var n_st: int = rings.size()
	var n_pts: int = (rings[0] as Array).size()
	for i in range(n_st - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var c_mid: Vector3 = (centers[i] + centers[i + 1]) * 0.5
		var v0: float = float(i) / float(n_st - 1)
		var v1: float = float(i + 1) / float(n_st - 1)
		for j in n_pts:
			var jn: int = (j + 1) % n_pts
			var u0: float = float(j) / float(n_pts)
			var u1: float = float(j + 1) / float(n_pts)
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[jn]
			var p11: Vector3 = r1[jn]
			var p01: Vector3 = r1[j]
			var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
			_emit_quad_outward(st, p00, p10, p11, p01,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1),
				mid - c_mid, not smooth)

	var cf: Vector3 = centers[0]
	var rf: Array = rings[0]
	for j in n_pts:
		var jn: int = (j + 1) % n_pts
		_emit_quad_outward(st, cf, rf[j], rf[jn], cf,
			Vector2(0.5, 0.5), Vector2(float(j) / float(n_pts), 0.0),
			Vector2(float(j + 1) / float(n_pts), 0.0), Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, -1.0), not smooth)
	var cr: Vector3 = centers[n_st - 1]
	var rr: Array = rings[n_st - 1]
	for j in n_pts:
		var jn: int = (j + 1) % n_pts
		_emit_quad_outward(st, cr, rr[jn], rr[j], cr,
			Vector2(0.5, 0.5), Vector2(float(j + 1) / float(n_pts), 1.0),
			Vector2(float(j) / float(n_pts), 1.0), Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, 1.0), not smooth)

	if smooth:
		st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


static func _cached_lathe_y(cache_key: String, profile_m: Array, radial_seg: int, open_ends: bool) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)

	var rings: Array = []
	for pt in profile_m:
		var y: float = _m(float(pt[0]))
		var rad: float = maxf(_m(float(pt[1])), 0.002)
		var ring: Array = []
		for j in radial_seg:
			var ang: float = TAU * float(j) / float(radial_seg)
			ring.append(Vector3(cos(ang) * rad, y, sin(ang) * rad))
		rings.append(ring)

	var n_st: int = rings.size()
	for i in range(n_st - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var v0: float = float(i) / float(n_st - 1)
		var v1: float = float(i + 1) / float(n_st - 1)
		for j in radial_seg:
			var jn: int = (j + 1) % radial_seg
			var u0: float = float(j) / float(radial_seg)
			var u1: float = float(j + 1) / float(radial_seg)
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[jn]
			var p11: Vector3 = r1[jn]
			var p01: Vector3 = r1[j]
			var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
			_emit_quad_outward(st, p00, p10, p11, p01,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1),
				Vector3(mid.x, 0.0, mid.z), false)

	if not open_ends and n_st >= 2:
		var y_top: float = _m(float(profile_m[0][0]))
		var y_bot: float = _m(float(profile_m[n_st - 1][0]))
		var c_top := Vector3(0.0, y_top, 0.0)
		var c_bot := Vector3(0.0, y_bot, 0.0)
		var r_top: Array = rings[0]
		var r_bot: Array = rings[n_st - 1]
		for j in radial_seg:
			var jn: int = (j + 1) % radial_seg
			_emit_quad_outward(st, c_top, r_top[j], r_top[jn], c_top,
				Vector2(0.5, 0.5), Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.5, 0.5),
				Vector3(0.0, 1.0, 0.0), false)
			_emit_quad_outward(st, c_bot, r_bot[jn], r_bot[j], c_bot,
				Vector2(0.5, 0.5), Vector2(1.0, 1.0), Vector2(0.0, 1.0), Vector2(0.5, 0.5),
				Vector3(0.0, -1.0, 0.0), false)

	st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


static func _cached_ring_curtain(cache_key: String, pts_xz: Array,
		y_top: float, y_bot: float, scale_bot: float) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)

	var n: int = pts_xz.size()
	var cx: float = 0.0
	var cz: float = 0.0
	for p in pts_xz:
		var v2: Vector2 = p as Vector2
		cx += v2.x
		cz += v2.y
	cx /= float(n)
	cz /= float(n)

	for i in n:
		var inx: int = (i + 1) % n
		var a2: Vector2 = pts_xz[i]
		var b2: Vector2 = pts_xz[inx]
		var p00 := Vector3(a2.x, y_top, a2.y)
		var p10 := Vector3(b2.x, y_top, b2.y)
		var p11 := Vector3(cx + (b2.x - cx) * scale_bot, y_bot, cz + (b2.y - cz) * scale_bot)
		var p01 := Vector3(cx + (a2.x - cx) * scale_bot, y_bot, cz + (a2.y - cz) * scale_bot)
		var u0: float = float(i) / float(n)
		var u1: float = float(i + 1) / float(n)
		var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
		_emit_quad_outward(st, p00, p10, p11, p01,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0),
			Vector3(mid.x - cx, 0.0, mid.z - cz), false)

	st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


## Open tapered thruster plume cone: nozzle at Y = 0 (UV.y = 0), tail at Y = -length (UV.y = 1).
static func _cached_plume_cone(cache_key: String, r_top: float, r_bot: float,
		length: float, segs: int) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)

	var rb: float = maxf(r_bot, 0.004)
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var p00 := Vector3(cos(a0) * r_top, 0.0, sin(a0) * r_top)
		var p10 := Vector3(cos(a1) * r_top, 0.0, sin(a1) * r_top)
		var p11 := Vector3(cos(a1) * rb, -length, sin(a1) * rb)
		var p01 := Vector3(cos(a0) * rb, -length, sin(a0) * rb)
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
		_emit_quad_outward(st, p00, p10, p11, p01,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0),
			Vector3(mid.x, 0.0, mid.z), false)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


## Beveled/chamfered 3D box with clean planar UVs & tangents for crisp normal mapping.
static func _cached_beveled_box(cache_key: String, size: Vector3, bevel: float) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var b: float = minf(bevel, minf(size.x, minf(size.y, size.z)) * 0.24)
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var ix: float = hx - b
	var iy: float = hy - b
	var iz: float = hz - b

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)

	var z_vals: Array = [-hz, -iz, iz, hz]
	var scales: Array = [
		Vector2(ix / hx, iy / hy),
		Vector2(1.0, 1.0),
		Vector2(1.0, 1.0),
		Vector2(ix / hx, iy / hy),
	]
	var base_oct: Array = [
		Vector2( ix, -hy), Vector2( hx, -iy), Vector2( hx,  iy), Vector2( ix,  hy),
		Vector2(-ix,  hy), Vector2(-hx,  iy), Vector2(-hx, -iy), Vector2(-ix, -hy),
	]

	var rings: Array = []
	for si in 4:
		var z: float = z_vals[si]
		var sc: Vector2 = scales[si]
		var ring: Array = []
		for pt in base_oct:
			var v2: Vector2 = pt as Vector2
			ring.append(Vector3(v2.x * sc.x, v2.y * sc.y, z))
		rings.append(ring)

	for i in 3:
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var v0: float = (z_vals[i] + hz) / maxf(size.z, 0.001)
		var v1: float = (z_vals[i + 1] + hz) / maxf(size.z, 0.001)
		for j in 8:
			var jn: int = (j + 1) % 8
			var u0: float = float(j) / 8.0
			var u1: float = float(j + 1) / 8.0
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[jn]
			var p11: Vector3 = r1[jn]
			var p01: Vector3 = r1[j]
			var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
			_emit_quad_outward(st, p00, p10, p11, p01,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1),
				mid, true)

	var cf := Vector3(0.0, 0.0, -hz)
	var cr := Vector3(0.0, 0.0, hz)
	var rf: Array = rings[0]
	var rr: Array = rings[3]
	for j in 8:
		var jn: int = (j + 1) % 8
		var a_f: Vector3 = rf[j]
		var b_f: Vector3 = rf[jn]
		_emit_quad_outward(st, cf, a_f, b_f, cf,
			Vector2(0.5, 0.5),
			Vector2(a_f.x / maxf(size.x, 0.001) + 0.5, a_f.y / maxf(size.y, 0.001) + 0.5),
			Vector2(b_f.x / maxf(size.x, 0.001) + 0.5, b_f.y / maxf(size.y, 0.001) + 0.5),
			Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, -1.0), true)
		var a_r: Vector3 = rr[jn]
		var b_r: Vector3 = rr[j]
		_emit_quad_outward(st, cr, a_r, b_r, cr,
			Vector2(0.5, 0.5),
			Vector2(a_r.x / maxf(size.x, 0.001) + 0.5, a_r.y / maxf(size.y, 0.001) + 0.5),
			Vector2(b_r.x / maxf(size.x, 0.001) + 0.5, b_r.y / maxf(size.y, 0.001) + 0.5),
			Vector2(0.5, 0.5),
			Vector3(0.0, 0.0, 1.0), true)

	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


## Smooth Z-aligned capsule with hemispherical end caps (continuous normals for volumetric halos).
static func _cached_capsule_z(cache_key: String, radius: float, total_length: float,
		radial_seg: int, cap_rings: int) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)

	var half_cyl: float = maxf(total_length * 0.5 - radius, 0.01)
	var rings: Array = []

	# Front hemisphere (-Z pole -> -half_cyl)
	for c in range(cap_rings + 1):
		var phi: float = (PI * 0.5) * float(c) / float(cap_rings)
		var r_ring: float = maxf(sin(phi) * radius, 0.001)
		var z_val: float = -half_cyl - cos(phi) * radius
		var ring: Array = []
		for j in radial_seg:
			var ang: float = TAU * float(j) / float(radial_seg)
			ring.append(Vector3(cos(ang) * r_ring, sin(ang) * r_ring, z_val))
		rings.append(ring)

	# Rear hemisphere (+half_cyl -> +Z pole)
	for c in range(cap_rings + 1):
		var phi: float = (PI * 0.5) * float(c) / float(cap_rings)
		var r_ring: float = maxf(cos(phi) * radius, 0.001)
		var z_val: float = half_cyl + sin(phi) * radius
		var ring: Array = []
		for j in radial_seg:
			var ang: float = TAU * float(j) / float(radial_seg)
			ring.append(Vector3(cos(ang) * r_ring, sin(ang) * r_ring, z_val))
		rings.append(ring)

	var n_rings: int = rings.size()
	for i in range(n_rings - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var v0: float = float(i) / float(n_rings - 1)
		var v1: float = float(i + 1) / float(n_rings - 1)
		for j in radial_seg:
			var jn: int = (j + 1) % radial_seg
			var u0: float = float(j) / float(radial_seg)
			var u1: float = float(j + 1) / float(radial_seg)
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[jn]
			var p11: Vector3 = r1[jn]
			var p01: Vector3 = r1[j]
			var mid: Vector3 = (p00 + p10 + p11 + p01) * 0.25
			_emit_quad_outward(st, p00, p10, p11, p01,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1),
				Vector3(mid.x, mid.y, mid.z * 0.15), false)

	st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


## Merged high-detail corner crash guardrails + deck tie-down D-rings for police_car (1 draw call).
static func _cached_police_deck_hardware(lod: int) -> ArrayMesh:
	var cache_key: String = "pol_deck_hw_%d" % lod
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)

	# 1. Four detailed corner crash guardrail assemblies (base flange, main stanchion, upper bumper cap, dual X/Z rails, diagonal gusset)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var cx: float = 2.06 * sx
			var cz: float = 3.36 * sz
			# Base mounting flange plate
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.22, cz)), _mv(0.28, 0.05, 0.28))
			# Primary chamfered vertical stanchion
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.36, cz)), _mv(0.16, 0.30, 0.16))
			# Top crash-pad cap
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.50, cz)), _mv(0.20, 0.05, 0.20))
			# Upper & lower horizontal crash rails along X and Z
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx - 0.38 * sx, 2.44, cz)), _mv(0.76, 0.065, 0.075))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx - 0.34 * sx, 2.31, cz)), _mv(0.68, 0.045, 0.060))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.44, cz - 0.38 * sz)), _mv(0.075, 0.065, 0.76))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.31, cz - 0.34 * sz)), _mv(0.060, 0.045, 0.68))
			# End-post stanchions at rail tips
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx - 0.72 * sx, 2.34, cz)), _mv(0.10, 0.24, 0.10))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(cx, 2.34, cz - 0.72 * sz)), _mv(0.10, 0.24, 0.10))
			if lod == 0:
				# Diagonal corner gusset strut tying X and Z rails
				var p_a: Vector3 = _mv(cx - 0.45 * sx, 2.37, cz)
				var p_b: Vector3 = _mv(cx, 2.37, cz - 0.45 * sz)
				var diff: Vector3 = p_b - p_a
				var dlen: float = diff.length()
				if dlen > 0.001:
					var dir: Vector3 = diff / dlen
					var x_ax: Vector3 = Vector3.UP.cross(dir).normalized()
					var y_ax: Vector3 = dir.cross(x_ax).normalized()
					_append_box_xform(st, Transform3D(Basis(x_ax, y_ax, dir), (p_a + p_b) * 0.5), Vector3(_m(0.055), _m(0.055), dlen))

	# 2. Eight low-profile deck tie-down D-ring anchors along combat platform edges (<= 0.05m high, zero parkour snag)
	var ring_z_list: Array[float] = [-2.25, -0.75, 0.75, 2.25]
	for sx in [-1.0, 1.0]:
		for rz in ring_z_list:
			var rx: float = 1.98 * sx
			# Recessed anchor pad
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx, 2.21, rz)), _mv(0.22, 0.025, 0.26))
			# Twin clevis lugs
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx, 2.228, rz - 0.075)), _mv(0.07, 0.032, 0.045))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx, 2.228, rz + 0.075)), _mv(0.07, 0.032, 0.045))
			# D-ring shackle loop (3-bar U-shackle lying nearly flush on deck)
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx - 0.045 * sx, 2.226, rz)), _mv(0.032, 0.026, 0.16))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx - 0.015 * sx, 2.226, rz - 0.068)), _mv(0.075, 0.024, 0.028))
			_append_box_xform(st, Transform3D(Basis.IDENTITY, _mv(rx - 0.015 * sx, 2.226, rz + 0.068)), _mv(0.075, 0.024, 0.028))

	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


static func _append_box_xform(st: SurfaceTool, xf: Transform3D, size: Vector3) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var corners: Array[Vector3] = [
		xf * Vector3(-hx, -hy, -hz),
		xf * Vector3( hx, -hy, -hz),
		xf * Vector3( hx,  hy, -hz),
		xf * Vector3(-hx,  hy, -hz),
		xf * Vector3(-hx, -hy,  hz),
		xf * Vector3( hx, -hy,  hz),
		xf * Vector3( hx,  hy,  hz),
		xf * Vector3(-hx,  hy,  hz),
	]
	var faces: Array[Array] = [
		[4, 5, 6, 7],
		[1, 0, 3, 2],
		[5, 1, 2, 6],
		[0, 4, 7, 3],
		[7, 6, 2, 3],
		[0, 1, 5, 4],
	]
	for f in faces:
		var a: Vector3 = corners[f[0]]
		var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]
		var d: Vector3 = corners[f[3]]
		var n: Vector3 = (c - a).cross(b - a).normalized()
		st.set_normal(n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(a)
		st.set_normal(n); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b)
		st.set_normal(n); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(c)
		st.set_normal(n); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(a)
		st.set_normal(n); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(c)
		st.set_normal(n); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(d)
