class_name RooftopDowntownNearBuilder
extends RefCounted
## High-detail near-field downtown parkour geometry builder for `rooftop_parkour`.
##
## World scale: 1 m = 1.82815356 u (U = 1.0 / 0.547).
## All coordinates and dimensions in spec comments are in real meters (m) and
## converted to world units (u) via `* U`.
##
## Strictly uses RooftopCityMaterials procedural textures + normal maps + custom
## shaders (zero flat/solid materials) and batches static sub-parts via SurfaceTool
## to keep draw calls compact.

const U := 1.0 / 0.547
const COVER_BALL := 1.2

const CityMat := preload("../gfx/city_materials.gd")
const VehicleFac := preload("../vehicles/vehicle_factory.gd")
const _CONE_SHADER: Shader = preload("../../gfx/vehicle_thruster.gdshader")
static var _light_cone_mat_cyan: ShaderMaterial = null
static var _light_cone_mat_amber: ShaderMaterial = null


## Lightweight SurfaceTool batcher: accumulates BoxMesh/CylinderMesh/PrismMesh
## primitives per Material and commits one combined ArrayMesh per material bucket.
class _StaticBatcher extends RefCounted:
	var _buckets: Dictionary = {}
	var _box_cache: Dictionary = {}
	var _cyl_cache: Dictionary = {}

	func add_box(pos_m: Vector3, size_m: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> void:
		var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
		add_box_xform(Transform3D(basis, pos_m * U), size_m, mat)

	func add_box_xform(xform: Transform3D, size_m: Vector3, mat: Material) -> void:
		var key := "%.3f_%.3f_%.3f" % [size_m.x, size_m.y, size_m.z]
		var mesh: BoxMesh
		if _box_cache.has(key):
			mesh = _box_cache[key]
		else:
			mesh = BoxMesh.new()
			mesh.size = size_m * U
			_box_cache[key] = mesh
		_append(mesh, xform, mat)

	func add_cyl(pos_m: Vector3, top_r_m: float, bot_r_m: float, h_m: float, mat: Material, rot_deg: Vector3 = Vector3.ZERO, segs: int = 14) -> void:
		var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
		add_cyl_xform(Transform3D(basis, pos_m * U), top_r_m, bot_r_m, h_m, mat, segs)

	func add_cyl_xform(xform: Transform3D, top_r_m: float, bot_r_m: float, h_m: float, mat: Material, segs: int = 14) -> void:
		var key := "%.3f_%.3f_%.3f_%d" % [top_r_m, bot_r_m, h_m, segs]
		var mesh: CylinderMesh
		if _cyl_cache.has(key):
			mesh = _cyl_cache[key]
		else:
			mesh = CylinderMesh.new()
			mesh.top_radius = top_r_m * U
			mesh.bottom_radius = bot_r_m * U
			mesh.height = h_m * U
			mesh.radial_segments = segs
			_cyl_cache[key] = mesh
		_append(mesh, xform, mat)

	func add_angled_beam(a_m: Vector3, b_m: Vector3, thickness_m: float, mat: Material, width_m: float = -1.0) -> void:
		var dir := b_m - a_m
		var len_m := dir.length()
		if len_m < 0.01:
			return
		var w := thickness_m if width_m < 0.0 else width_m
		var ndir := dir.normalized()
		var up_ref := Vector3.UP if absf(ndir.y) < 0.98 else Vector3.RIGHT
		var xform := Transform3D(Basis.looking_at(ndir, up_ref), ((a_m + b_m) * 0.5) * U)
		add_box_xform(xform, Vector3(w, thickness_m, len_m), mat)

	func _append(mesh: Mesh, xform: Transform3D, mat: Material) -> void:
		var st: SurfaceTool
		if _buckets.has(mat):
			st = _buckets[mat]
		else:
			st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_buckets[mat] = st
		st.append_from(mesh, 0, xform)

	func commit_to(parent: Node3D, prefix: String) -> void:
		var idx := 0
		for mat in _buckets:
			var st: SurfaceTool = _buckets[mat]
			var mi := MeshInstance3D.new()
			mi.name = "%s_Batch_%d" % [prefix, idx]
			mi.mesh = st.commit()
			mi.material_override = mat
			parent.add_child(mi)
			idx += 1
		_buckets.clear()


## Builds the downtown near-field parkour buildings, skybridge, parking deck,
## interior lobby, and S-curve rooftop obstacles under `parent`.
static func build(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "DowntownNear"
	if parent != null:
		parent.add_child(root)

	var platforms: Array[Dictionary] = []
	var cover: Array = []
	var walls: Array = []
	var solid_boxes: Array[AABB] = []

	_build_building_1(root, platforms, cover)
	_build_building_2_and_parking(root, platforms, cover)
	_build_skybridge(root, platforms)
	var s_turn_points: Array[Vector3] = _build_building_3(root, platforms, cover)
	_build_near_colliders(root, walls, solid_boxes)

	var player_spawn := Transform3D(Basis.IDENTITY, Vector3(0.0, 80.0 * U, 10.0 * U))
	var parking_center := Vector3(0.0, 75.0 * U, -39.0 * U)
	var third_edge_pos := Vector3(19.5 * U, 76.5 * U, -180.4 * U)

	return {
		"root": root,
		"platforms": platforms,
		"cover": cover,
		"walls": walls,
		"solid_boxes": solid_boxes,
		"player_spawn": player_spawn,
		"parking_center": parking_center,
		"s_turn_points": s_turn_points,
		"third_edge_pos": third_edge_pos,
	}


# ============================================================================
# 1. First Building (Start Office Building: 40m x 40m, Top Y = 80.0m)
# ============================================================================

static func _build_building_1(root: Node3D, platforms: Array[Dictionary], cover: Array) -> void:
	var b1 := Node3D.new()
	b1.name = "Building1_StartOffice"
	root.add_child(b1)

	var mat_facade := CityMat.get_downtown_facade("b1_shaft")
	var mat_concrete := CityMat.get_wet_concrete("b1_roof")
	var mat_metal := CityMat.get_skybridge_metal("b1_metal")
	var mat_neon_cyan := CityMat.get_neon_strip(Color(0.12, 0.90, 1.0), 4.4, "flow", "b1_cyan")
	var mat_neon_amber := CityMat.get_neon_strip(Color(1.0, 0.52, 0.14), 3.8, "static", "b1_amber")
	var mat_beacon := CityMat.get_neon_strip(Color(1.0, 0.10, 0.14), 5.5, "static", "b1_beacon")

	# Walkable platform: X in [-20, +20], Z in [-20, +20], Y = 80.0 m
	platforms.append({
		"c": Vector3(0.0, 0.0, 0.0),
		"hx": 20.0 * U,
		"hz": 20.0 * U,
		"h": 80.0 * U,
		"strict": false,
	})

	var batch := _StaticBatcher.new()

	# Main building shaft: Y from -80.0 m to 79.4 m (height 159.4 m)
	batch.add_box(Vector3(0.0, -0.3, 0.0), Vector3(39.6, 159.4, 39.6), mat_facade)

	# Structural corner pilasters & horizontal spandrel bands
	for sx in [-19.75, 19.75]:
		for sz in [-19.75, 19.75]:
			batch.add_box(Vector3(sx, 0.0, sz), Vector3(1.1, 160.2, 1.1), mat_metal)
	for band_y in [-40.0, 0.0, 40.0, 76.0]:
		batch.add_box(Vector3(0.0, band_y, 0.0), Vector3(40.2, 0.75, 40.2), mat_metal)

	# Vertical neon accent strips on north corners
	for sx in [-19.9, 19.9]:
		batch.add_box(Vector3(sx, 20.0, -19.9), Vector3(0.22, 118.0, 0.22), mat_neon_cyan)

	# Wet concrete rooftop slab: top at Y = 80.0 m
	batch.add_box(Vector3(0.0, 79.7, 0.0), Vector3(40.0, 0.6, 40.0), mat_concrete)

	# Parapet walls (North takeoff edge Z = -20.0 open!)
	batch.add_box(Vector3(-19.65, 80.55, 0.0), Vector3(0.7, 1.1, 40.0), mat_concrete)
	batch.add_box(Vector3(19.65, 80.55, 0.0), Vector3(0.7, 1.1, 40.0), mat_concrete)
	batch.add_box(Vector3(0.0, 80.55, 19.65), Vector3(38.6, 1.1, 0.7), mat_concrete)
	batch.add_box(Vector3(-19.28, 80.95, 0.0), Vector3(0.08, 0.08, 39.2), mat_neon_amber)
	batch.add_box(Vector3(19.28, 80.95, 0.0), Vector3(0.08, 0.08, 39.2), mat_neon_amber)
	batch.add_box(Vector3(0.0, 80.95, 19.28), Vector3(38.5, 0.08, 0.08), mat_neon_amber)

	# Industrial fall-protection metal guardrails & corner posts atop E/W/S parapets
	_add_batched_guardrail(batch, Vector3(-19.65, 81.1, -19.5), Vector3(-19.65, 81.1, 19.65), 0.72, mat_metal)
	_add_batched_guardrail(batch, Vector3(19.65, 81.1, -19.5), Vector3(19.65, 81.1, 19.65), 0.72, mat_metal)
	_add_batched_guardrail(batch, Vector3(-19.65, 81.1, 19.65), Vector3(19.65, 81.1, 19.65), 0.72, mat_metal)

	# North takeoff edge (Z = -20.0 m): cyber launch-pad edge light bar + directional ground arrows
	batch.add_box(Vector3(0.0, 80.02, -19.82), Vector3(38.6, 0.07, 0.36), mat_neon_cyan)
	for lx in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		batch.add_box(Vector3(lx, 80.04, -19.82), Vector3(1.6, 0.09, 0.44), mat_metal)
	# Flush directional arrow chevrons pointing -Z toward Parking Deck
	for az in [-14.0, -16.2, -18.4]:
		for gx in [-4.5, 0.0, 4.5]:
			batch.add_box(Vector3(gx - 0.55, 80.02, az), Vector3(0.24, 0.03, 1.35), mat_neon_cyan, Vector3(0.0, -35.0, 0.0))
			batch.add_box(Vector3(gx + 0.55, 80.02, az), Vector3(0.24, 0.03, 1.35), mat_neon_cyan, Vector3(0.0, 35.0, 0.0))
			# Recessed metal arrow frame border
			batch.add_box(Vector3(gx, 80.01, az + 0.45), Vector3(1.8, 0.02, 0.16), mat_metal)

	# Rooftop stairwell bulkhead + electrical distribution cabinets (SW side)
	batch.add_box(Vector3(-13.5, 81.8, 15.0), Vector3(6.5, 3.6, 5.2), mat_concrete)
	batch.add_box(Vector3(-13.5, 83.7, 15.0), Vector3(6.9, 0.3, 5.6), mat_metal)
	batch.add_box(Vector3(-10.22, 81.15, 15.0), Vector3(0.12, 2.3, 1.4), mat_metal)
	_add_cover(cover, Vector3(-13.5, 0.0, 15.0), 3.4, 3.8, 80.0)

	# Distribution cabinets near bulkhead & East flank
	for ex in [-9.2, -7.8]:
		batch.add_box(Vector3(ex, 80.95, 16.5), Vector3(1.1, 1.9, 0.8), mat_metal)
		batch.add_box(Vector3(ex, 81.45, 16.08), Vector3(0.35, 0.12, 0.04), mat_neon_amber)
	batch.add_box(Vector3(17.8, 80.95, 11.2), Vector3(1.2, 1.9, 1.4), mat_metal)
	batch.add_box(Vector3(17.18, 81.45, 11.2), Vector3(0.04, 0.14, 0.42), mat_neon_cyan)

	# Cable trays connecting HVAC units & distribution cabinets
	_add_batched_cable_tray(batch, Vector3(-15.5, 80.18, 1.5), Vector3(-15.5, 80.18, 14.5), 0.55, mat_metal)
	_add_batched_cable_tray(batch, Vector3(-15.5, 80.18, 14.5), Vector3(-8.5, 80.18, 16.2), 0.55, mat_metal)
	_add_batched_cable_tray(batch, Vector3(15.2, 80.18, -10.5), Vector3(15.2, 80.18, 11.2), 0.55, mat_metal)
	_add_batched_cable_tray(batch, Vector3(15.2, 80.18, 11.2), Vector3(17.6, 80.18, 11.2), 0.55, mat_metal)

	# HVAC units on East and West flanks
	for hz in [-10.5, -2.5, 6.0]:
		_add_batched_hvac_unit(batch, Vector3(15.2, 80.0, hz), mat_metal, mat_concrete)
		_add_cover(cover, Vector3(15.2, 0.0, hz), 1.9, 2.0, 80.0)
	for hz in [-11.0, 1.5]:
		_add_batched_hvac_unit(batch, Vector3(-15.5, 80.0, hz), mat_metal, mat_concrete)
		_add_cover(cover, Vector3(-15.5, 0.0, hz), 1.9, 2.0, 80.0)

	# Industrial exhaust duct run along East edge with bolted flanges, pressure valves & clamp brackets
	batch.add_box(Vector3(17.8, 80.72, -2.0), Vector3(0.75, 0.75, 22.0), mat_metal)
	for fz in [-12.0, -8.5, -5.0, -1.5, 2.0, 5.5, 8.5]:
		# Flange collar + clamp bracket to roof
		batch.add_box(Vector3(17.8, 80.72, fz), Vector3(0.94, 0.94, 0.14), mat_metal)
		batch.add_box(Vector3(17.8, 80.32, fz), Vector3(1.06, 0.64, 0.18), mat_metal)
	for dz in [-10.5, -2.5, 6.0]:
		batch.add_box(Vector3(16.6, 80.72, dz), Vector3(2.2, 0.65, 0.65), mat_metal)
		# Elbow flange rings & pressure valve handwheel
		batch.add_box(Vector3(17.3, 80.72, dz), Vector3(0.14, 0.84, 0.84), mat_metal)
		batch.add_cyl(Vector3(16.6, 81.18, dz), 0.06, 0.06, 0.28, mat_metal)
		batch.add_cyl(Vector3(16.6, 81.32, dz), 0.24, 0.24, 0.05, mat_neon_amber)

	# Rooftop Antenna Tower (SE corner: X = 15.8, Z = 15.8)
	_add_batched_antenna_tower(batch, Vector3(15.8, 80.0, 15.8), 11.5, mat_metal, mat_beacon)
	_add_cover(cover, Vector3(15.8, 0.0, 15.8), 1.6, 11.5, 80.0)

	# Cantilevered cyber streetlights projecting outward from Building 1 sides & north corners
	var mat_cone_c := _get_light_cone_mat(false)
	var mat_cone_a := _get_light_cone_mat(true)
	_add_batched_cantilever_streetlight(batch, Vector3(-20.0, 81.4, -12.0), Vector3(-1, 0, 0), 3.2, mat_metal, mat_neon_amber, mat_cone_a)
	_add_batched_cantilever_streetlight(batch, Vector3(20.0, 81.4, -12.0), Vector3(1, 0, 0), 3.2, mat_metal, mat_neon_amber, mat_cone_a)
	_add_batched_cantilever_streetlight(batch, Vector3(-17.5, 79.2, -20.0), Vector3(0, 0, -1), 3.0, mat_metal, mat_neon_cyan, mat_cone_c)
	_add_batched_cantilever_streetlight(batch, Vector3(17.5, 79.2, -20.0), Vector3(0, 0, -1), 3.0, mat_metal, mat_neon_cyan, mat_cone_c)

	# Floating hover streetlights flanking the Building 1 -> Parking Deck gap (outside jump corridor)
	_add_batched_floating_hover_light(batch, Vector3(-10.5, 79.6, -26.5), mat_metal, mat_neon_cyan, mat_neon_amber, mat_cone_c)
	_add_batched_floating_hover_light(batch, Vector3(10.5, 79.6, -26.5), mat_metal, mat_neon_cyan, mat_neon_amber, mat_cone_c)

	batch.commit_to(b1, "B1")


# ============================================================================
# 2. Second Building (180m Tower) + Mid-Air Parking Deck (Y = 75.0m) + Lobby
# ============================================================================

static func _build_building_2_and_parking(root: Node3D, platforms: Array[Dictionary], cover: Array) -> void:
	var b2 := Node3D.new()
	b2.name = "Building2_TowerAndParking"
	root.add_child(b2)

	var mat_facade := CityMat.get_downtown_facade("b2_tower")
	var mat_metal := CityMat.get_skybridge_metal("b2_metal")
	var mat_parking := CityMat.get_parking_deck("b2_parking")
	var mat_glass := CityMat.get_rain_glass("b2_lobby_glass")
	var mat_int_wall := CityMat.get_interior_wall("b2_lobby_wall")
	var mat_int_floor := CityMat.get_interior_floor("b2_lobby_floor")
	var mat_neon_cyan := CityMat.get_neon_strip(Color(0.12, 0.90, 1.0), 4.0, "flow", "b2_cyan")
	var mat_neon_amber := CityMat.get_neon_strip(Color(1.0, 0.56, 0.14), 3.6, "static", "b2_amber")
	var mat_lock_red := CityMat.get_neon_strip(Color(1.0, 0.10, 0.14), 5.2, "static", "b2_lock_red")
	var mat_ceil_light := CityMat.get_neon_strip(Color(0.76, 0.92, 1.0), 3.8, "static", "b2_ceil")

	# Parking Deck Platform: X in [-7, +7], Z in [-45, -33], top Y = 75.0 m
	platforms.append({
		"c": Vector3(0.0, 0.0, -39.0 * U),
		"hx": 7.0 * U,
		"hz": 6.0 * U,
		"h": 75.0 * U,
		"strict": false,
	})

	var batch := _StaticBatcher.new()

	# Main tower (180m tall: Y in [-60, +120]) split cleanly around lobby cavity
	batch.add_box(Vector3(-1.0, 7.5, -65.0), Vector3(22.0, 135.0, 40.0), mat_facade)
	batch.add_box(Vector3(-1.0, 99.75, -65.0), Vector3(22.0, 40.5, 40.0), mat_facade)
	batch.add_box(Vector3(-1.0, 77.25, -69.5), Vector3(22.0, 4.5, 31.0), mat_facade)
	batch.add_box(Vector3(-9.0, 77.25, -49.5), Vector3(6.0, 4.5, 9.0), mat_facade)
	batch.add_box(Vector3(8.0, 77.25, -49.5), Vector3(4.0, 4.5, 9.0), mat_facade)

	for sx in [-12.0, 10.0]:
		for sz in [-85.0, -45.0]:
			batch.add_box(Vector3(sx, 30.0, sz), Vector3(0.9, 180.0, 0.9), mat_metal)
	batch.add_box(Vector3(-12.15, 45.0, -45.0), Vector3(0.24, 150.0, 0.24), mat_neon_cyan)
	batch.add_box(Vector3(10.15, 45.0, -45.0), Vector3(0.24, 150.0, 0.24), mat_neon_cyan)

	# Parking deck slab (top at Y = 75.0 m)
	batch.add_box(Vector3(0.0, 74.65, -39.0), Vector3(14.0, 0.7, 12.0), mat_parking)

	# Heavy I-beam cantilevered diagonal bracing truss under parking deck (batched into metal mesh)
	for tx in [-5.8, -2.0, 2.0, 5.8]:
		# Main longitudinal I-beam (top flange + web + bottom flange)
		batch.add_box(Vector3(tx, 74.22, -39.2), Vector3(0.46, 0.10, 11.4), mat_metal)
		batch.add_box(Vector3(tx, 73.92, -39.2), Vector3(0.16, 0.50, 11.4), mat_metal)
		batch.add_box(Vector3(tx, 73.62, -39.2), Vector3(0.46, 0.10, 11.4), mat_metal)
		# Heavy diagonal I-beam strut anchored to Z = -45.0 wall at Y = 66.8 m
		batch.add_angled_beam(Vector3(tx, 66.8, -45.0), Vector3(tx, 73.7, -34.2), 0.36, mat_metal, 0.32)
		# Secondary mid-span K-brace
		batch.add_angled_beam(Vector3(tx, 70.2, -39.6), Vector3(tx, 73.7, -43.8), 0.20, mat_metal, 0.20)
		# Gusset anchor plate at wall
		batch.add_box(Vector3(tx, 66.9, -44.88), Vector3(0.72, 1.1, 0.24), mat_metal)
	for cz in [-44.2, -39.0, -33.6]:
		batch.add_box(Vector3(0.0, 73.85, cz), Vector3(13.8, 0.48, 0.42), mat_metal)

	# Guardrails on West edge & South corners
	_add_batched_guardrail(batch, Vector3(-6.85, 75.0, -44.5), Vector3(-6.85, 75.0, -33.5), 0.78, mat_metal)
	_add_batched_guardrail(batch, Vector3(-6.85, 75.0, -33.15), Vector3(-4.8, 75.0, -33.15), 0.78, mat_metal)
	_add_batched_guardrail(batch, Vector3(4.8, 75.0, -33.15), Vector3(6.85, 75.0, -33.15), 0.78, mat_metal)

	# Recessed edge guide light channels on parking deck
	batch.add_box(Vector3(0.0, 75.005, -33.18), Vector3(9.6, 0.03, 0.44), mat_metal)
	batch.add_box(Vector3(0.0, 75.025, -33.18), Vector3(9.4, 0.04, 0.24), mat_neon_amber)
	batch.add_box(Vector3(6.82, 75.005, -39.0), Vector3(0.44, 0.03, 11.4), mat_metal)
	batch.add_box(Vector3(6.82, 75.025, -39.0), Vector3(0.24, 0.04, 11.2), mat_neon_cyan)

	# Wireless hover-vehicle charging pad + charging pylon on West parking bay
	batch.add_box(Vector3(-4.5, 75.02, -38.8), Vector3(2.4, 0.04, 3.2), mat_metal)
	batch.add_box(Vector3(-4.5, 75.04, -38.8), Vector3(1.6, 0.02, 2.2), mat_neon_cyan)
	batch.add_box(Vector3(-6.15, 75.65, -36.5), Vector3(0.38, 1.30, 0.46), mat_metal)
	batch.add_box(Vector3(-5.94, 75.95, -36.5), Vector3(0.04, 0.32, 0.28), mat_neon_cyan)

	# Parked hover sedan on West bay
	var parked_car := VehicleFac.create_vehicle("sedan_normal", 0, false)
	parked_car.name = "ParkedHoverSedan"
	parked_car.position = Vector3(-4.5 * U, 75.18 * U, -38.8 * U)
	parked_car.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	b2.add_child(parked_car)
	_add_cover(cover, Vector3(-4.5, 0.0, -38.8), 1.4, 1.7, 75.0)

	# Locked Glass Door & Visible Interior Lobby
	_add_batched_locked_lobby(batch, b2, mat_metal, mat_glass, mat_int_wall, mat_int_floor, mat_lock_red, mat_ceil_light, mat_neon_cyan, mat_neon_amber)

	# Cantilevered cyber streetlights on Building 2 outer south & east facades
	var mat_cone_c := _get_light_cone_mat(false)
	var mat_cone_a := _get_light_cone_mat(true)
	_add_batched_cantilever_streetlight(batch, Vector3(-10.5, 80.6, -45.0), Vector3(0, 0, 1), 3.2, mat_metal, mat_neon_amber, mat_cone_a)
	_add_batched_cantilever_streetlight(batch, Vector3(9.2, 80.6, -45.0), Vector3(0, 0, 1), 3.2, mat_metal, mat_neon_amber, mat_cone_a)
	_add_batched_cantilever_streetlight(batch, Vector3(10.0, 79.2, -48.5), Vector3(1, 0, 0), 3.4, mat_metal, mat_neon_cyan, mat_cone_c)
	_add_batched_cantilever_streetlight(batch, Vector3(10.0, 79.2, -62.0), Vector3(1, 0, 0), 3.4, mat_metal, mat_neon_cyan, mat_cone_c)

	# Floating hover streetlights flanking the Parking Deck -> Skybridge gap (outside jump corridor)
	_add_batched_floating_hover_light(batch, Vector3(12.0, 79.2, -33.5), mat_metal, mat_neon_cyan, mat_neon_amber, mat_cone_c)
	_add_batched_floating_hover_light(batch, Vector3(12.0, 79.2, -49.5), mat_metal, mat_neon_cyan, mat_neon_amber, mat_cone_c)

	batch.commit_to(b2, "B2")


static func _add_batched_locked_lobby(
	batch: _StaticBatcher,
	parent: Node3D,
	mat_metal: Material,
	mat_glass: Material,
	mat_wall: Material,
	mat_floor: Material,
	mat_lock_red: Material,
	mat_ceil_light: Material,
	mat_cyan: Material,
	mat_amber: Material
) -> void:
	# Interior shell: X in [-6, +6], Y in [75.0, 79.5], Z in [-54, -45]
	batch.add_box(Vector3(0.0, 74.92, -49.5), Vector3(12.0, 0.16, 9.0), mat_floor)
	batch.add_box(Vector3(0.0, 79.42, -49.5), Vector3(12.0, 0.16, 9.0), mat_wall)
	batch.add_box(Vector3(0.0, 77.25, -53.92), Vector3(12.0, 4.5, 0.16), mat_wall)
	batch.add_box(Vector3(-5.92, 77.25, -49.5), Vector3(0.16, 4.5, 9.0), mat_wall)
	batch.add_box(Vector3(5.92, 77.25, -49.5), Vector3(0.16, 4.5, 9.0), mat_wall)

	# Ceiling light strips + suspended industrial ceiling baffle grid
	for lz in [-47.0, -49.5, -52.0]:
		batch.add_box(Vector3(0.0, 79.30, lz), Vector3(9.6, 0.08, 0.35), mat_ceil_light)
	for gx in [-4.2, -2.1, 0.0, 2.1, 4.2]:
		batch.add_box(Vector3(gx, 79.14, -49.5), Vector3(0.08, 0.24, 8.4), mat_metal)
	for gz in [-46.4, -48.4, -50.4, -52.4]:
		batch.add_box(Vector3(0.0, 79.14, gz), Vector3(11.2, 0.20, 0.08), mat_metal)

	var lobby_light := OmniLight3D.new()
	lobby_light.name = "LobbyInteriorLight"
	lobby_light.position = Vector3(0.0, 78.7 * U, -49.2 * U)
	lobby_light.light_color = Color(0.72, 0.90, 1.0)
	lobby_light.light_energy = 5.8
	lobby_light.omni_range = 16.0 * U
	parent.add_child(lobby_light)

	# Reception desk + 3 glowing terminal monitors
	batch.add_box(Vector3(0.0, 75.55, -49.2), Vector3(4.2, 1.1, 1.0), mat_metal)
	batch.add_box(Vector3(0.0, 76.14, -49.2), Vector3(4.4, 0.10, 1.15), mat_wall)
	batch.add_box(Vector3(0.0, 75.95, -48.68), Vector3(4.0, 0.08, 0.06), mat_cyan)
	for mx in [-1.2, 0.0, 1.2]:
		batch.add_box(Vector3(mx, 76.34, -49.25), Vector3(0.10, 0.30, 0.10), mat_metal)
		batch.add_box(Vector3(mx, 76.54, -49.20), Vector3(0.66, 0.42, 0.05), mat_metal)
		batch.add_box(Vector3(mx, 76.54, -49.17), Vector3(0.60, 0.36, 0.02), mat_cyan if absf(mx) > 0.1 else mat_amber)

	# Office workstation partitions & side desk terminals
	for wx in [-3.9, 3.9]:
		batch.add_box(Vector3(wx, 75.75, -50.2), Vector3(2.8, 1.5, 0.12), mat_wall)
		batch.add_box(Vector3(wx, 76.52, -50.2), Vector3(2.86, 0.08, 0.16), mat_metal)
		batch.add_box(Vector3(wx, 75.45, -50.9), Vector3(2.4, 0.9, 0.9), mat_metal)
		batch.add_box(Vector3(wx, 76.22, -50.8), Vector3(0.75, 0.46, 0.05), mat_cyan)

	# Holographic pillar & server racks
	batch.add_box(Vector3(0.0, 75.45, -52.2), Vector3(1.1, 0.9, 1.1), mat_metal)
	batch.add_box(Vector3(0.0, 77.1, -52.2), Vector3(0.36, 2.2, 0.36), mat_cyan)
	for rx in [-4.5, -3.2, 3.2, 4.5]:
		batch.add_box(Vector3(rx, 76.4, -52.8), Vector3(0.95, 2.8, 0.9), mat_metal)
		batch.add_box(Vector3(rx, 76.6, -52.33), Vector3(0.7, 0.08, 0.04), mat_cyan)

	# Waiting benches
	for bx in [-3.8, 3.8]:
		batch.add_box(Vector3(bx, 75.28, -47.2), Vector3(2.2, 0.16, 0.7), mat_wall)
		batch.add_box(Vector3(bx - 0.85, 75.1, -47.2), Vector3(0.12, 0.2, 0.6), mat_metal)
		batch.add_box(Vector3(bx + 0.85, 75.1, -47.2), Vector3(0.12, 0.2, 0.6), mat_metal)

	# Glass Door Portal Frame at Z = -45.0 m
	batch.add_box(Vector3(0.0, 79.05, -45.0), Vector3(12.0, 0.9, 0.35), mat_metal)
	batch.add_box(Vector3(-5.7, 77.25, -45.0), Vector3(0.6, 4.5, 0.35), mat_metal)
	batch.add_box(Vector3(5.7, 77.25, -45.0), Vector3(0.6, 4.5, 0.35), mat_metal)
	batch.add_box(Vector3(-2.4, 76.8, -45.0), Vector3(0.24, 3.6, 0.30), mat_metal)
	batch.add_box(Vector3(2.4, 76.8, -45.0), Vector3(0.24, 3.6, 0.30), mat_metal)

	# Rain-glass sidelights & double sliding doors
	batch.add_box(Vector3(-3.95, 76.8, -45.0), Vector3(2.85, 3.55, 0.06), mat_glass)
	batch.add_box(Vector3(3.95, 76.8, -45.0), Vector3(2.85, 3.55, 0.06), mat_glass)
	batch.add_box(Vector3(-1.14, 76.75, -45.02), Vector3(2.24, 3.45, 0.07), mat_glass)
	batch.add_box(Vector3(1.14, 76.75, -45.02), Vector3(2.24, 3.45, 0.07), mat_glass)
	batch.add_box(Vector3(0.0, 76.75, -45.02), Vector3(0.08, 3.45, 0.12), mat_metal)
	batch.add_box(Vector3(-0.22, 76.15, -44.92), Vector3(0.06, 0.75, 0.10), mat_metal)
	batch.add_box(Vector3(0.22, 76.15, -44.92), Vector3(0.06, 0.75, 0.10), mat_metal)

	# Overhead hydraulic door closers above both door leaves
	for cx in [-1.55, 1.55]:
		batch.add_box(Vector3(cx, 78.52, -44.84), Vector3(0.56, 0.14, 0.14), mat_metal)
		batch.add_angled_beam(Vector3(cx + 0.18, 78.52, -44.82), Vector3(cx - 0.25, 78.38, -44.96), 0.05, mat_metal)

	# Biometric / keycard access control terminal & red locked indicator bar
	batch.add_box(Vector3(2.58, 76.35, -44.82), Vector3(0.26, 0.44, 0.14), mat_metal)
	batch.add_box(Vector3(2.58, 76.44, -44.73), Vector3(0.16, 0.14, 0.03), mat_lock_red)
	batch.add_box(Vector3(2.58, 76.24, -44.73), Vector3(0.14, 0.06, 0.03), mat_amber)
	batch.add_box(Vector3(0.0, 76.25, -44.90), Vector3(1.8, 0.06, 0.05), mat_lock_red)


# ============================================================================
# 3. Skybridge (X in [+17, +22], Z in [-90, -43], Y = 76.0m)
# ============================================================================

static func _build_skybridge(root: Node3D, platforms: Array[Dictionary]) -> void:
	var sb := Node3D.new()
	sb.name = "Skybridge"
	root.add_child(sb)

	var mat_metal := CityMat.get_skybridge_metal("sb_metal")
	var mat_glass := CityMat.get_rain_glass("sb_glass")
	var mat_neon_cyan := CityMat.get_neon_strip(Color(0.12, 0.90, 1.0), 4.2, "flow", "sb_cyan")

	# Walkable platform: X in [+17.0, +22.0], Z in [-90.0, -43.0], Y = 76.0 m
	platforms.append({
		"c": Vector3(19.5 * U, 0.0, -66.5 * U),
		"hx": 2.5 * U,
		"hz": 23.5 * U,
		"h": 76.0 * U,
		"strict": false,
	})

	var batch := _StaticBatcher.new()

	# Main metal deck (top at Y = 76.0 m)
	batch.add_box(Vector3(19.5, 75.78, -66.5), Vector3(5.0, 0.44, 47.0), mat_metal)

	# Under-deck longitudinal girders & cross-braced steel keel truss
	for gx in [17.35, 21.65]:
		batch.add_box(Vector3(gx, 75.25, -66.5), Vector3(0.32, 0.65, 46.8), mat_metal)
		batch.add_box(Vector3(gx, 74.60, -66.5), Vector3(0.24, 0.24, 46.8), mat_metal)
	for i in 12:
		var rz := -44.5 - float(i) * 4.0
		batch.add_box(Vector3(19.5, 75.25, rz), Vector3(4.6, 0.45, 0.24), mat_metal)
		batch.add_box(Vector3(19.5, 74.60, rz), Vector3(4.4, 0.22, 0.22), mat_metal)
		if i < 11:
			var rz_next := rz - 4.0
			# X-bracing diagonals on keel truss bottom & sides
			batch.add_angled_beam(Vector3(17.35, 74.60, rz), Vector3(21.65, 74.60, rz_next), 0.14, mat_metal)
			batch.add_angled_beam(Vector3(21.65, 74.60, rz), Vector3(17.35, 74.60, rz_next), 0.14, mat_metal)
			batch.add_angled_beam(Vector3(17.35, 75.25, rz), Vector3(17.35, 74.60, rz_next), 0.12, mat_metal)
			batch.add_angled_beam(Vector3(21.65, 75.25, rz), Vector3(21.65, 74.60, rz_next), 0.12, mat_metal)

	# Glowing neon guide strips along deck edges
	batch.add_box(Vector3(17.16, 76.02, -66.5), Vector3(0.12, 0.05, 46.6), mat_neon_cyan)
	batch.add_box(Vector3(21.84, 76.02, -66.5), Vector3(0.12, 0.05, 46.6), mat_neon_cyan)

	# Side steel trusses, glass clamps & rain glass railings (leaving West entry Z in [-52, -43] open)
	_add_batched_skybridge_railing(batch, 21.92, -90.0, -43.0, mat_metal, mat_glass)
	_add_batched_skybridge_railing(batch, 17.08, -90.0, -52.0, mat_metal, mat_glass)

	# Overhead canopy ribs (4.3m clearance above deck)
	for rz in [-45.0, -52.0, -59.0, -66.0, -73.0, -80.0, -87.0]:
		batch.add_box(Vector3(17.12, 78.15, rz), Vector3(0.22, 4.3, 0.22), mat_metal)
		batch.add_box(Vector3(21.88, 78.15, rz), Vector3(0.22, 4.3, 0.22), mat_metal)
		batch.add_box(Vector3(19.5, 80.3, rz), Vector3(5.0, 0.22, 0.24), mat_metal)
	batch.add_box(Vector3(19.5, 80.42, -66.0), Vector3(0.32, 0.18, 43.0), mat_metal)
	batch.add_box(Vector3(19.5, 80.16, -66.0), Vector3(0.16, 0.08, 42.6), mat_neon_cyan)
	batch.add_box(Vector3(19.5, 80.38, -66.0), Vector3(4.5, 0.05, 42.4), mat_glass)

	# Cantilevered cyber streetlights projecting outward along both sides of Skybridge
	var mat_cone_c := _get_light_cone_mat(false)
	for sz in [-52.0, -66.0, -80.0]:
		_add_batched_cantilever_streetlight(batch, Vector3(22.0, 79.6, sz), Vector3(1, 0, 0), 2.8, mat_metal, mat_neon_cyan, mat_cone_c)
	for sz in [-59.0, -73.0, -87.0]:
		_add_batched_cantilever_streetlight(batch, Vector3(17.0, 79.6, sz), Vector3(-1, 0, 0), 2.8, mat_metal, mat_neon_cyan, mat_cone_c)

	batch.commit_to(sb, "Skybridge")


static func _add_batched_skybridge_railing(
	batch: _StaticBatcher,
	x_m: float,
	z_min: float,
	z_max: float,
	mat_metal: Material,
	mat_glass: Material
) -> void:
	var length := z_max - z_min
	var cz := (z_min + z_max) * 0.5
	batch.add_box(Vector3(x_m, 77.12, cz), Vector3(0.14, 0.10, length), mat_metal)
	batch.add_box(Vector3(x_m, 76.55, cz), Vector3(0.05, 1.05, length - 0.1), mat_glass)
	var steps := maxi(2, int(round(length / 3.5)))
	for i in steps + 1:
		var pz := z_min + length * float(i) / float(steps)
		batch.add_box(Vector3(x_m, 76.58, pz), Vector3(0.12, 1.15, 0.12), mat_metal)
		# Upper & lower stainless glass clamps at each post
		batch.add_box(Vector3(x_m, 76.92, pz), Vector3(0.18, 0.12, 0.22), mat_metal)
		batch.add_box(Vector3(x_m, 76.22, pz), Vector3(0.18, 0.12, 0.22), mat_metal)


# ============================================================================
# 4. Third Building (15m x 80m, Y = 76.5m) + S-Curve Obstacles
# ============================================================================

static func _build_building_3(root: Node3D, platforms: Array[Dictionary], cover: Array) -> Array[Vector3]:
	var b3 := Node3D.new()
	b3.name = "Building3_SCurveRooftop"
	root.add_child(b3)

	var mat_facade := CityMat.get_downtown_facade("b3_tower")
	var mat_concrete := CityMat.get_wet_concrete("b3_roof")
	var mat_metal := CityMat.get_skybridge_metal("b3_metal")
	var mat_solar := CityMat.get_solar_panel("b3_solar")
	var mat_neon_cyan := CityMat.get_neon_strip(Color(0.12, 0.90, 1.0), 4.2, "flow", "b3_cyan")
	var mat_neon_amber := CityMat.get_neon_strip(Color(1.0, 0.54, 0.14), 3.8, "static", "b3_amber")
	var mat_beacon := CityMat.get_neon_strip(Color(1.0, 0.10, 0.14), 5.5, "static", "b3_beacon")

	# Walkable platform: X in [+12.0, +27.0], Z in [-180.4, -100.4], Y = 76.5 m
	platforms.append({
		"c": Vector3(19.5 * U, 0.0, -140.4 * U),
		"hx": 7.5 * U,
		"hz": 40.0 * U,
		"h": 76.5 * U,
		"strict": false,
	})

	var batch := _StaticBatcher.new()

	# Building 3 shaft & pilasters
	batch.add_box(Vector3(19.5, 7.95, -140.4), Vector3(14.8, 135.9, 79.8), mat_facade)
	for sx in [12.1, 26.9]:
		for sz in [-180.3, -140.4, -100.5]:
			batch.add_box(Vector3(sx, 8.0, sz), Vector3(0.6, 136.5, 0.6), mat_metal)
		batch.add_box(Vector3(sx, 36.0, -180.45), Vector3(0.2, 80.0, 0.2), mat_neon_cyan)

	# Wet concrete rooftop slab: top at Y = 76.5 m
	batch.add_box(Vector3(19.5, 76.2, -140.4), Vector3(15.0, 0.6, 80.0), mat_concrete)
	batch.add_box(Vector3(12.15, 76.64, -140.4), Vector3(0.3, 0.28, 79.6), mat_metal)
	batch.add_box(Vector3(26.85, 76.64, -140.4), Vector3(0.3, 0.28, 79.6), mat_metal)

	# North edge flush neon takeoff strip (completely open sightline overlooking river & traffic)
	batch.add_box(Vector3(19.5, 76.51, -180.24), Vector3(14.2, 0.04, 0.24), mat_neon_cyan)

	# ---- S-Curve Obstacles (min 5.4 m channel clearance at every turn) ----
	# Cluster 1 (Z = -118.0, East passage 5.4m+ wide)
	_add_batched_solar_array(batch, Vector3(15.2, 76.5, -118.0), 3.4, 4.2, 24.0, mat_metal, mat_solar, mat_neon_amber)
	_add_cover(cover, Vector3(15.2, 0.0, -118.0), 2.0, 2.2, 76.5)
	_add_batched_hvac_unit(batch, Vector3(19.2, 76.5, -118.0), mat_metal, mat_concrete)
	_add_cover(cover, Vector3(19.2, 0.0, -118.0), 1.8, 2.0, 76.5)

	# Cluster 2 (Z = -137.5, West passage 5.4m+ wide)
	_add_batched_solar_array(batch, Vector3(19.8, 76.5, -137.5), 3.4, 4.2, -24.0, mat_metal, mat_solar, mat_neon_amber)
	_add_cover(cover, Vector3(19.8, 0.0, -137.5), 1.8, 2.2, 76.5)
	_add_batched_antenna_tower(batch, Vector3(23.8, 76.5, -137.5), 10.5, mat_metal, mat_beacon)
	_add_cover(cover, Vector3(23.8, 0.0, -137.5), 2.0, 10.5, 76.5)

	# Cluster 3 (Z = -156.5, East passage 5.4m+ wide)
	_add_batched_hvac_unit(batch, Vector3(15.2, 76.5, -156.5), mat_metal, mat_concrete)
	_add_cover(cover, Vector3(15.2, 0.0, -156.5), 2.0, 2.0, 76.5)
	_add_batched_solar_array(batch, Vector3(19.2, 76.5, -156.5), 3.4, 4.2, 24.0, mat_metal, mat_solar, mat_neon_amber)
	_add_cover(cover, Vector3(19.2, 0.0, -156.5), 1.8, 2.2, 76.5)

	# Cluster 4 (Z = -170.0, West passage 7.7m wide + 10.4m sprint to north edge)
	_add_batched_solar_array(batch, Vector3(22.5, 76.5, -170.0), 3.6, 4.0, -22.0, mat_metal, mat_solar, mat_neon_amber)
	_add_cover(cover, Vector3(22.5, 0.0, -170.0), 2.2, 2.2, 76.5)

	batch.commit_to(b3, "B3")

	var s_turn_points: Array[Vector3] = [
		Vector3(24.25 * U, 76.5 * U, -118.0 * U),
		Vector3(14.75 * U, 76.5 * U, -137.5 * U),
		Vector3(24.25 * U, 76.5 * U, -156.5 * U),
		Vector3(15.25 * U, 76.5 * U, -170.0 * U),
	]
	return s_turn_points


# ============================================================================
# Batched High-Detail Modular Prop Builders (All dimensions in meters)
# ============================================================================

static func _add_batched_guardrail(batch: _StaticBatcher, a_m: Vector3, b_m: Vector3, height_m: float, mat: Material) -> void:
	var dir := b_m - a_m
	var len_m := dir.length()
	if len_m < 0.05:
		return
	var mid := (a_m + b_m) * 0.5
	var hdir := Vector3(dir.x, 0.0, dir.z).normalized()
	var hbasis := Basis.looking_at(hdir, Vector3.UP)
	batch.add_box_xform(Transform3D(hbasis, Vector3(mid.x, mid.y + height_m, mid.z) * U), Vector3(0.10, 0.08, len_m), mat)
	batch.add_box_xform(Transform3D(hbasis, Vector3(mid.x, mid.y + height_m * 0.5, mid.z) * U), Vector3(0.07, 0.06, len_m), mat)
	var steps := maxi(2, int(ceil(len_m / 2.2)))
	for i in steps + 1:
		var p := a_m.lerp(b_m, float(i) / float(steps))
		batch.add_box(Vector3(p.x, p.y + height_m * 0.5, p.z), Vector3(0.12, height_m, 0.12), mat)


static func _add_batched_cable_tray(batch: _StaticBatcher, a_m: Vector3, b_m: Vector3, width_m: float, mat: Material) -> void:
	var dir := b_m - a_m
	var len_m := dir.length()
	if len_m < 0.1:
		return
	var ndir := Vector3(dir.x, 0.0, dir.z).normalized()
	var side := Vector3(-ndir.z, 0.0, ndir.x)
	var hbasis := Basis.looking_at(ndir, Vector3.UP)
	var mid := (a_m + b_m) * 0.5
	# Side channel rails
	for s: float in [-1.0, 1.0]:
		var rail_pos: Vector3 = mid + side * (width_m * 0.5 * s)
		batch.add_box_xform(Transform3D(hbasis, rail_pos * U), Vector3(0.06, 0.12, len_m), mat)
	# Cross rungs + floor support pedestals every 1.5m
	var steps := maxi(2, int(round(len_m / 1.5)))
	for i in steps + 1:
		var p := a_m.lerp(b_m, float(i) / float(steps))
		batch.add_box_xform(Transform3D(hbasis, p * U), Vector3(width_m, 0.04, 0.08), mat)
		if i % 2 == 0:
			batch.add_box(Vector3(p.x, p.y - 0.10, p.z), Vector3(width_m * 0.85, 0.18, 0.14), mat)


static func _add_batched_hvac_unit(batch: _StaticBatcher, base_pos_m: Vector3, mat_metal: Material, mat_concrete: Material) -> void:
	batch.add_box(base_pos_m + Vector3(0.0, 0.12, 0.0), Vector3(2.8, 0.24, 2.2), mat_concrete)
	batch.add_box(base_pos_m + Vector3(0.0, 0.94, 0.0), Vector3(2.5, 1.40, 1.9), mat_metal)
	batch.add_box(base_pos_m + Vector3(0.0, 1.69, 0.0), Vector3(2.62, 0.10, 2.02), mat_metal)
	for fx in [-0.62, 0.62]:
		batch.add_cyl(base_pos_m + Vector3(fx, 1.82, 0.0), 0.44, 0.48, 0.22, mat_metal, Vector3.ZERO, 16)


static func _add_batched_solar_array(
	batch: _StaticBatcher,
	base_pos_m: Vector3,
	width_m: float,
	depth_m: float,
	tilt_deg: float,
	mat_metal: Material,
	mat_solar: Material,
	mat_amber: Material
) -> void:
	# Twin support legs, hinge axle & combiner junction box
	for lx in [-width_m * 0.34, width_m * 0.34]:
		batch.add_box(base_pos_m + Vector3(lx, 0.72, 0.0), Vector3(0.22, 1.44, 0.28), mat_metal)
		batch.add_box(base_pos_m + Vector3(lx, 0.06, 0.0), Vector3(0.46, 0.12, 0.56), mat_metal)
	batch.add_box(base_pos_m + Vector3(0.0, 1.42, 0.0), Vector3(width_m * 0.9, 0.18, 0.18), mat_metal)
	# Junction combiner box mounted on side leg
	batch.add_box(base_pos_m + Vector3(width_m * 0.34, 0.65, 0.24), Vector3(0.38, 0.44, 0.22), mat_metal)
	batch.add_box(base_pos_m + Vector3(width_m * 0.34, 0.72, 0.36), Vector3(0.14, 0.08, 0.03), mat_amber)

	# Tilted solar wing + rear stiffener rib frame
	var wing_basis := Basis.from_euler(Vector3(deg_to_rad(tilt_deg), 0.0, 0.0))
	var wing_origin := (base_pos_m + Vector3(0.0, 1.48, 0.0)) * U
	var wing_xform := Transform3D(wing_basis, wing_origin)
	batch.add_box_xform(wing_xform, Vector3(width_m, 0.08, depth_m), mat_metal)
	batch.add_box_xform(Transform3D(wing_basis, wing_origin + wing_basis * Vector3(0.0, 0.05 * U, 0.0)), Vector3(width_m - 0.18, 0.03, depth_m - 0.18), mat_solar)
	# Rear stiffener ribs on underside of panel
	for rz in [-depth_m * 0.32, 0.0, depth_m * 0.32]:
		var rib_pos := wing_origin + wing_basis * Vector3(0.0, -0.09 * U, rz * U)
		batch.add_box_xform(Transform3D(wing_basis, rib_pos), Vector3(width_m * 0.92, 0.10, 0.14), mat_metal)
	# Hydraulic actuator struts from base legs to rear of tilted wing
	var back_offset := wing_basis * Vector3(0.0, -0.08 * U, (-depth_m * 0.28) * U) / U
	for lx in [-width_m * 0.26, width_m * 0.26]:
		batch.add_angled_beam(base_pos_m + Vector3(lx, 0.42, -0.35), base_pos_m + Vector3(lx, 1.48, 0.0) + back_offset, 0.10, mat_metal)


static func _add_batched_antenna_tower(
	batch: _StaticBatcher,
	base_pos_m: Vector3,
	height_m: float,
	mat_metal: Material,
	mat_beacon: Material
) -> void:
	var base_half := 0.95
	var top_half := 0.28
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for c in corners:
		var a := base_pos_m + Vector3(c.x * base_half, 0.0, c.y * base_half)
		var b := base_pos_m + Vector3(c.x * top_half, height_m * 0.78, c.y * top_half)
		batch.add_angled_beam(a, b, 0.14, mat_metal)

	var tiers := 4
	for t in tiers:
		var f0 := float(t) / float(tiers)
		var f1 := float(t + 1) / float(tiers)
		var h0 := lerpf(base_half, top_half, f0)
		var h1 := lerpf(base_half, top_half, f1)
		var y0 := f0 * height_m * 0.78
		var y1 := f1 * height_m * 0.78
		batch.add_box(base_pos_m + Vector3(0.0, y1, 0.0), Vector3(h1 * 2.05, 0.10, h1 * 2.05), mat_metal)
		batch.add_angled_beam(base_pos_m + Vector3(-h0, y0, h0), base_pos_m + Vector3(h1, y1, h1), 0.07, mat_metal)
		batch.add_angled_beam(base_pos_m + Vector3(h0, y0, -h0), base_pos_m + Vector3(-h1, y1, -h1), 0.07, mat_metal)

	# Upper mast + multi-directional dipole array elements
	batch.add_box(base_pos_m + Vector3(0.0, height_m * 0.88, 0.0), Vector3(0.16, height_m * 0.24, 0.16), mat_metal)
	for dy in [height_m * 0.84, height_m * 0.91]:
		batch.add_box(base_pos_m + Vector3(0.0, dy, 0.0), Vector3(1.65, 0.06, 0.06), mat_metal)
		batch.add_box(base_pos_m + Vector3(0.0, dy, 0.0), Vector3(0.06, 0.06, 1.65), mat_metal)
		for sx in [-0.75, 0.75]:
			batch.add_box(base_pos_m + Vector3(sx, dy, 0.0), Vector3(0.05, 0.42, 0.05), mat_metal)
		for sz in [-0.75, 0.75]:
			batch.add_box(base_pos_m + Vector3(0.0, dy, sz), Vector3(0.05, 0.42, 0.05), mat_metal)

	# Stepped parabolic microwave radar dish + feed horn
	var dish_pos := base_pos_m + Vector3(0.0, height_m * 0.72, 0.55)
	batch.add_cyl(dish_pos, 0.92, 0.52, 0.24, mat_metal, Vector3(72.0, 0.0, 0.0), 16)
	batch.add_cyl(dish_pos + Vector3(0.0, -0.05, -0.14), 0.52, 0.18, 0.18, mat_metal, Vector3(72.0, 0.0, 0.0), 16)
	batch.add_cyl(dish_pos + Vector3(0.0, 0.14, 0.42), 0.07, 0.11, 0.52, mat_metal, Vector3(72.0, 0.0, 0.0), 10)

	batch.add_box(base_pos_m + Vector3(0.0, height_m + 0.15, 0.0), Vector3(0.24, 0.28, 0.24), mat_beacon)


static func _add_cover(cover: Array, c_m: Vector3, phys_r_m: float, h_m: float, base_y_m: float = 0.0) -> void:
	cover.append({
		"c": Vector3(c_m.x * U, base_y_m * U, c_m.z * U),
		"r": phys_r_m * U + COVER_BALL,
		"h": h_m * U,
		"cam": true,
	})


static func _get_light_cone_mat(is_amber: bool) -> ShaderMaterial:
	if is_amber and _light_cone_mat_amber != null:
		return _light_cone_mat_amber
	if (not is_amber) and _light_cone_mat_cyan != null:
		return _light_cone_mat_cyan
	var mat := ShaderMaterial.new()
	mat.shader = _CONE_SHADER
	if is_amber:
		mat.set_shader_parameter("outer_color", Color(0.95, 0.44, 0.08, 0.25))
		mat.set_shader_parameter("mid_color", Color(1.0, 0.64, 0.20, 0.40))
		mat.set_shader_parameter("core_color", Color(1.0, 0.90, 0.65, 0.55))
	else:
		mat.set_shader_parameter("outer_color", Color(0.08, 0.66, 0.96, 0.25))
		mat.set_shader_parameter("mid_color", Color(0.24, 0.86, 1.0, 0.40))
		mat.set_shader_parameter("core_color", Color(0.75, 0.96, 1.0, 0.55))
	mat.set_shader_parameter("plume_mode", 0)
	mat.set_shader_parameter("energy", 0.22)
	mat.set_shader_parameter("intensity", 0.36)
	mat.set_shader_parameter("flicker_speed", 1.2)
	mat.set_shader_parameter("length_power", 1.8)
	mat.set_shader_parameter("boost", 0.0)
	if is_amber:
		_light_cone_mat_amber = mat
	else:
		_light_cone_mat_cyan = mat
	return mat


static func _add_batched_cantilever_streetlight(
	batch: _StaticBatcher,
	mount_pos_m: Vector3,
	dir_m: Vector3,
	arm_len_m: float,
	mat_metal: Material,
	mat_lamp: Material,
	mat_cone: Material
) -> void:
	var ndir := Vector3(dir_m.x, 0.0, dir_m.z).normalized()
	var hbasis := Basis.looking_at(ndir, Vector3.UP)
	# Wall mounting plate
	batch.add_box_xform(Transform3D(hbasis, mount_pos_m * U), Vector3(0.52, 0.95, 0.16), mat_metal)
	# Horizontal cantilever arm & lower diagonal brace
	var arm_mid := mount_pos_m + ndir * (arm_len_m * 0.5) + Vector3(0.0, 0.32, 0.0)
	batch.add_box_xform(Transform3D(hbasis, arm_mid * U), Vector3(0.16, 0.16, arm_len_m), mat_metal)
	batch.add_angled_beam(mount_pos_m + Vector3(0.0, -0.35, 0.0), mount_pos_m + ndir * (arm_len_m * 0.72) + Vector3(0.0, 0.28, 0.0), 0.10, mat_metal)
	# Hooded lamp head & glowing diffuser lens
	var head_pos := mount_pos_m + ndir * arm_len_m + Vector3(0.0, 0.28, 0.0)
	batch.add_box_xform(Transform3D(hbasis, head_pos * U), Vector3(0.62, 0.22, 0.92), mat_metal)
	batch.add_box_xform(Transform3D(hbasis, (head_pos + Vector3(0.0, -0.11, 0.0)) * U), Vector3(0.48, 0.05, 0.76), mat_lamp)
	# Downward soft volumetric light cone
	batch.add_cyl(head_pos + Vector3(0.0, -2.85, 0.0), 0.30, 2.35, 5.4, mat_cone, Vector3.ZERO, 14)


static func _add_batched_floating_hover_light(
	batch: _StaticBatcher,
	pos_m: Vector3,
	mat_metal: Material,
	mat_cyan: Material,
	mat_amber: Material,
	mat_cone: Material
) -> void:
	# Anti-gravity ring chassis + 3 radial stabilizer fins + top warning beacon + bottom light cone
	batch.add_cyl(pos_m, 0.78, 0.62, 0.36, mat_metal, Vector3.ZERO, 8)
	batch.add_cyl(pos_m + Vector3(0.0, 0.22, 0.0), 0.50, 0.76, 0.14, mat_metal, Vector3.ZERO, 8)
	batch.add_cyl(pos_m + Vector3(0.0, -0.18, 0.0), 0.60, 0.42, 0.10, mat_cyan, Vector3.ZERO, 12)
	for i in 3:
		var ang := float(i) * TAU / 3.0
		var fin_dir := Vector3(cos(ang), 0.0, sin(ang))
		var fin_basis := Basis.looking_at(fin_dir, Vector3.UP)
		batch.add_box_xform(Transform3D(fin_basis, (pos_m + fin_dir * 0.78) * U), Vector3(0.08, 0.28, 0.44), mat_metal)
	# Top warning beacon mast
	batch.add_cyl(pos_m + Vector3(0.0, 0.44, 0.0), 0.05, 0.08, 0.36, mat_metal, Vector3.ZERO, 8)
	batch.add_box(pos_m + Vector3(0.0, 0.66, 0.0), Vector3(0.18, 0.18, 0.18), mat_amber)
	# Downward volumetric light cone
	batch.add_cyl(pos_m + Vector3(0.0, -3.15, 0.0), 0.34, 2.65, 5.8, mat_cone, Vector3.ZERO, 14)


# ============================================================================
# Static Physics Colliders (StaticBody3D) + Analytical Walls / Solid Boxes
# ============================================================================

static func _build_near_colliders(root: Node3D, walls: Array, solid_boxes: Array[AABB]) -> void:
	var col_root := Node3D.new()
	col_root.name = "NearColliders"
	root.add_child(col_root)

	# 1. Walkable roof / deck slabs (StaticBody3D for raycasts, camera & blade terrain)
	_add_static_box(col_root, "B1RoofCol", Vector3(0.0, 79.7, 0.0), Vector3(40.0, 0.6, 40.0))
	_add_static_box(col_root, "ParkingDeckCol", Vector3(0.0, 74.65, -39.0), Vector3(14.0, 0.7, 12.0))
	_add_static_box(col_root, "SkybridgeDeckCol", Vector3(19.5, 75.78, -66.5), Vector3(5.0, 0.44, 47.0))
	_add_static_box(col_root, "B3RoofCol", Vector3(19.5, 76.2, -140.4), Vector3(15.0, 0.6, 80.0))

	# 2. Building 1 West / East / South parapets (North takeoff edge Z = -20.0 stays open)
	_add_solid_wall_box(col_root, walls, solid_boxes, "B1ParapetW", Vector3(-19.65, 80.55, 0.0), Vector3(0.7, 1.1, 40.0))
	_add_solid_wall_box(col_root, walls, solid_boxes, "B1ParapetE", Vector3(19.65, 80.55, 0.0), Vector3(0.7, 1.1, 40.0))
	_add_solid_wall_box(col_root, walls, solid_boxes, "B1ParapetS", Vector3(0.0, 80.55, 19.65), Vector3(38.6, 1.1, 0.7))

	# 3. Building 2 Main Tower + Locked Glass Door at Z = -45.0 m (blocks entry into interior lobby)
	_add_solid_wall_box(col_root, walls, solid_boxes, "B2TowerAndLockedDoor", Vector3(-1.0, 30.0, -65.0), Vector3(22.0, 180.0, 40.0))

	# 4. Parking Deck guardrails (West & South corners; South center landing & East jump-off stay open)
	_add_solid_wall_box(col_root, walls, solid_boxes, "ParkingRailW", Vector3(-6.85, 75.45, -39.0), Vector3(0.3, 0.9, 11.4))
	_add_solid_wall_box(col_root, walls, solid_boxes, "ParkingRailSW", Vector3(-5.85, 75.45, -33.15), Vector3(2.1, 0.9, 0.3))
	_add_solid_wall_box(col_root, walls, solid_boxes, "ParkingRailSE", Vector3(5.85, 75.45, -33.15), Vector3(2.1, 0.9, 0.3))

	# 5. Skybridge glass railings (West entry Z in [-52, -43] stays open)
	_add_solid_wall_box(col_root, walls, solid_boxes, "SkybridgeRailE", Vector3(21.92, 76.65, -66.5), Vector3(0.25, 1.3, 47.0))
	_add_solid_wall_box(col_root, walls, solid_boxes, "SkybridgeRailW", Vector3(17.08, 76.65, -71.0), Vector3(0.25, 1.3, 38.0))


static func _add_static_box(parent: Node3D, node_name: String, center_m: Vector3, size_m: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = center_m * U
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size_m * U
	cs.shape = sh
	body.add_child(cs)
	parent.add_child(body)


static func _add_solid_wall_box(parent: Node3D, walls: Array, solid_boxes: Array[AABB],
		node_name: String, center_m: Vector3, size_m: Vector3) -> void:
	_add_static_box(parent, node_name, center_m, size_m)
	var center_u := center_m * U
	var size_u := size_m * U
	var box := AABB(center_u - size_u * 0.5, size_u)
	solid_boxes.append(box)
	var a := Vector2(box.position.x, box.position.z)
	var b := Vector2(box.end.x, box.end.z)
	for edge in [[a, Vector2(b.x, a.y)], [Vector2(b.x, a.y), b], [b, Vector2(a.x, b.y)], [Vector2(a.x, b.y), a]]:
		var d: Vector2 = edge[1] - edge[0]
		if d.length_squared() > 1e-6:
			walls.append({
				"a": edge[0],
				"b": edge[1],
				"h": box.end.y,
				"base_y": box.position.y,
				"n": Vector2(-d.y, d.x).normalized(),
			})
