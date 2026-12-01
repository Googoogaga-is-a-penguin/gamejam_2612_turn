## Procedural 4km x 2km 3D cyberpunk downtown background & skybridge cluster generator.
##
## Features:
## - Covers X in [-2000m, +2000m] (4km), Z in [-1000m, +1000m] (2km) with no traditional roads.
## - World scale U := 1.0 / 0.547 (1m = ~1.82815356 Godot units).
## - Preserves central parkour corridor (X in [-45m, +55m], Z in [-1000m, +40m]) and
##   river/uptown sightline corridor (X in [-130m, +130m], Z in [-1000m, -180m]) completely clear.
## - Dark wet-concrete abyssal floor at Y = -80m with low-rise under-city silhouettes
##   (strictly outside Z < -220m river bend; zero sci-fi wireframe grid).
## - Towering skyscrapers (majority 90m ~ 170m, taller than Building 3's 76.5m) with
##   realistic rooftop parapets/HVAC crowns + hollow perimeter rim strips, multi-tier skybridges,
##   cantilevered overhanging parking decks/helipads, animated facade flow neon strips,
##   and cantilevered streetlamps extending from tower sides.
## - Zero OmniLight3D: all lighting/detail via RooftopCityMaterials shaders & normal maps.
## - High-performance MultiMeshInstance3D batching (total instances <= 2800, <= 4096 per MultiMesh)
##   with near/far geometry LOD, visibility_range_end culling, and runtime update_lod(player_pos).
class_name RooftopDowntownFarBuilder
extends Node3D

const CityMaterials := preload("res://content/levels/rooftop_parkour/src/gfx/city_materials.gd")


# ==============================================================================
# Spatial & Design Constants
# ==============================================================================

## World scale: 1 meter = 1.0 / 0.547 (~1.82815356) Godot units.
const U: float = 1.0 / 0.547

const BOUNDS_MIN_X: float = -2000.0 * U
const BOUNDS_MAX_X: float = 2000.0 * U
const BOUNDS_MIN_Z: float = -1000.0 * U
const BOUNDS_MAX_Z: float = 1000.0 * U
const ABYSS_Y: float = -80.0 * U

## Keepout Corridor A: Central parkour & gameplay corridor.
const PARKOUR_MIN_X: float = -45.0 * U
const PARKOUR_MAX_X: float = 55.0 * U
const PARKOUR_MIN_Z: float = -1000.0 * U
const PARKOUR_MAX_Z: float = 40.0 * U

## Keepout Corridor B: Forward river & uptown reflection sightline.
const SIGHT_MIN_X: float = -130.0 * U
const SIGHT_MAX_X: float = 130.0 * U
const SIGHT_MIN_Z: float = -1000.0 * U
const SIGHT_MAX_Z: float = -180.0 * U

## River bend clean cutoff: keep abyss silhouettes out of Z < -220m.
const RIVER_CLEAN_MIN_Z: float = -220.0 * U

const NEAR_RADIUS: float = 480.0 * U
const NEAR_DETAIL_CULL_DIST: float = 600.0 * U
const FAR_VIS_RANGE: float = 1400.0 * U
const MAX_MULTIMESH_INSTANCES: int = 4096
const DEFAULT_SEED: int = 20261201

# ==============================================================================
# Internal Data Structures
# ==============================================================================

class TowerRecord:
	var center: Vector2
	var width: float
	var depth: float
	var top_y: float
	var archetype: int
	var variant: int
	var is_near: bool
	var side: int ## 0 = Left (X < 0), 1 = Right (X >= 0)


var _is_built: bool = false
var _lod_groups: Array[Dictionary] = []
var _stats: Dictionary = {}
var _mesh_cache: Dictionary = {}


func _ready() -> void:
	if not _is_built:
		build()


## Builds the entire 4km x 2km downtown background, abyssal base, skybridges,
## cantilevered parking decks, facade flow strips, and streetlamps under this Node3D.
func build(seed_value: int = DEFAULT_SEED) -> Node3D:
	if _is_built:
		return self

	name = "DowntownFarCity"
	_lod_groups.clear()
	_mesh_cache.clear()
	_stats = {
		"total_nodes": 0,
		"multimesh_nodes": 0,
		"mesh_nodes": 0,
		"total_instances": 0,
		"max_instances_in_single_mm": 0,
		"near_towers": 0,
		"far_towers": 0,
		"abyss_silhouettes": 0,
		"skybridges": 0,
		"parking_decks": 0,
		"facade_flow_strips": 0,
		"cantilever_lamps": 0,
	}

	CityMaterials.prewarm_all()

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# 1. Dark Wet Abyssal Floor & Low-Rise Under-City Silhouettes (Zero Grid)
	_build_abyss_floor(rng)

	# 2. Generate Tower Layout (Near Dense R <= 480m & Far Horizon R > 480m)
	var near_towers: Array[TowerRecord] = []
	var far_towers: Array[TowerRecord] = []
	_generate_tower_layout(rng, near_towers, far_towers)

	# 3. Build Near & Far Tower MultiMeshes (split Left / Right for spatial LOD)
	_build_tower_batches(near_towers, true)
	_build_tower_batches(far_towers, false)

	# 4. Build Realistic Rooftop Crowns (Parapets/HVAC + Hollow Thin Rim Strips)
	_build_near_crowns(near_towers, rng)
	_build_far_roof_rims(far_towers, rng)

	# 5. Build Cantilevered Overhanging Parking Decks / Helipads
	_build_parking_decks(near_towers, rng)

	# 6. Build Multi-Tier Skybridges (Near Detailed & Far Sparse)
	_build_skybridges(near_towers, true, rng)
	_build_skybridges(far_towers, false, rng)

	# 7. Build Animated Facade Flow Neon Strips & Cantilevered Streetlamps
	_build_facade_flow_and_lamps(near_towers, rng)

	_count_tree_nodes()
	_is_built = true
	return self


## Runtime LOD update: toggles detail groups and fine-precision layers based on
## distance from player_pos to each sector's bounding box.
func update_lod(player_pos: Vector3) -> void:
	for entry: Dictionary in _lod_groups:
		var node: Node3D = entry["node"] as Node3D
		if not is_instance_valid(node):
			continue
		var aabb_min: Vector2 = entry["min_xz"]
		var aabb_max: Vector2 = entry["max_xz"]
		var max_dist: float = entry["max_dist"]
		var min_dist: float = entry.get("min_dist", 0.0)

		var dx: float = maxf(0.0, maxf(aabb_min.x - player_pos.x, player_pos.x - aabb_max.x))
		var dz: float = maxf(0.0, maxf(aabb_min.y - player_pos.z, player_pos.z - aabb_max.y))
		var dist_xz: float = sqrt(dx * dx + dz * dz)

		node.visible = (dist_xz <= max_dist) and (dist_xz >= min_dist)


## Returns generation statistics (node counts, MultiMesh counts, instance totals).
func get_stats() -> Dictionary:
	return _stats.duplicate(true)


## Returns current visibility state of all managed LOD groups.
func get_lod_state() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _lod_groups:
		var node: Node3D = entry["node"] as Node3D
		out.append({
			"name": node.name if is_instance_valid(node) else "",
			"visible": node.visible if is_instance_valid(node) else false,
			"max_dist": entry["max_dist"],
		})
	return out


# ==============================================================================
# 1. Abyssal Ground (Y = -80m) & Under-City Silhouettes (No Wireframe Grid)
# ==============================================================================

func _build_abyss_floor(rng: RandomNumberGenerator) -> void:
	var abyss_root := Node3D.new()
	abyss_root.name = "AbyssFloor"
	add_child(abyss_root)

	# Dark rainy-night wet concrete abyssal base (clean, no wireframe grid)
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "AbyssBaseSlab"
	var plane := PlaneMesh.new()
	plane.size = Vector2(BOUNDS_MAX_X - BOUNDS_MIN_X, BOUNDS_MAX_Z - BOUNDS_MIN_Z)
	floor_mi.mesh = plane
	floor_mi.position = Vector3(0.0, ABYSS_Y, 0.0)
	floor_mi.material_override = CityMaterials.get_wet_concrete("downtown_abyss_dark", {
		"base_tint": Color(0.16, 0.20, 0.26),
		"world_uv_scale": 0.035,
		"puddle_amount": 0.65,
		"puddle_scale": 0.045,
		"neon_reflect_color_a": Color(0.08, 0.65, 0.85),
		"neon_reflect_color_b": Color(0.75, 0.14, 0.48),
		"neon_reflect_intensity": 0.52,
	})
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_mi.visibility_range_end = FAR_VIS_RANGE
	abyss_root.add_child(floor_mi)
	_stats["mesh_nodes"] += 1

	# Low-rise under-city industrial silhouettes (strictly Z >= -220m, never under river bend)
	var sil_xforms: Array[Transform3D] = []
	var sil_colors: Array[Color] = []
	var step_x: float = 95.0 * U
	var step_z: float = 95.0 * U
	var sx: float = -760.0 * U
	while sx <= 760.0 * U:
		var sz: float = RIVER_CLEAN_MIN_Z + 30.0 * U
		while sz <= 620.0 * U:
			var cx: float = sx + rng.randf_range(-16.0 * U, 16.0 * U)
			var cz: float = sz + rng.randf_range(-16.0 * U, 16.0 * U)
			var w: float = rng.randf_range(26.0 * U, 48.0 * U)
			var d: float = rng.randf_range(26.0 * U, 48.0 * U)
			var h: float = rng.randf_range(22.0 * U, 52.0 * U)
			if not _intersects_keepout(cx - w * 0.5, cx + w * 0.5, cz - d * 0.5, cz + d * 0.5):
				if rng.randf() < 0.58:
					var basis := Basis.from_scale(Vector3(w, h, d))
					sil_xforms.append(Transform3D(basis, Vector3(cx, ABYSS_Y, cz)))
					sil_colors.append(Color(0.55, 0.60, 0.68))
			sz += step_z
		sx += step_x

	var sil_mat := CityMaterials.get_downtown_facade("far_abyss_sil", {
		"downtown_tint": Color(0.14, 0.17, 0.22),
		"window_lit_ratio": 0.18,
		"emission_strength": 1.2,
		"neon_band_strength": 0.15,
	})
	_add_multimesh_batch(abyss_root, "AbyssSilhouettes", _get_far_tower_mesh(), sil_mat, sil_xforms, sil_colors, FAR_VIS_RANGE)
	_stats["abyss_silhouettes"] = sil_xforms.size()


# ==============================================================================
# 2. Tower Layout Generation (Keepout-Safe, 90m ~ 170m Majority)
# ==============================================================================

func _generate_tower_layout(
	rng: RandomNumberGenerator,
	near_towers: Array[TowerRecord],
	far_towers: Array[TowerRecord]
) -> void:
	# Near dense grid: R <= 480m
	var near_step: float = 62.0 * U
	var gx: float = -500.0 * U
	while gx <= 500.0 * U:
		var gz: float = -500.0 * U
		while gz <= 500.0 * U:
			var cx: float = gx + rng.randf_range(-9.5 * U, 9.5 * U)
			var cz: float = gz + rng.randf_range(-9.5 * U, 9.5 * U)
			var dist_center: float = Vector2(cx, cz).length()
			if dist_center > NEAR_RADIUS:
				gz += near_step
				continue

			if rng.randf() < 0.12:
				gz += near_step
				continue

			var w: float = rng.randf_range(24.0 * U, 42.0 * U)
			var d: float = rng.randf_range(24.0 * U, 42.0 * U)
			var margin: float = 14.0 * U
			if _intersects_keepout(
				cx - w * 0.5 - margin, cx + w * 0.5 + margin,
				cz - d * 0.5 - margin, cz + d * 0.5 + margin
			):
				gz += near_step
				continue

			var rec := TowerRecord.new()
			rec.center = Vector2(cx, cz)
			rec.width = w
			rec.depth = d
			if rng.randf() < 0.86:
				rec.top_y = rng.randf_range(90.0 * U, 168.0 * U)
			else:
				rec.top_y = rng.randf_range(80.0 * U, 90.0 * U)
			rec.archetype = rng.randi_range(0, 2)
			rec.variant = rng.randi_range(0, 2)
			rec.is_near = true
			rec.side = 0 if cx < 0.0 else 1
			near_towers.append(rec)

			gz += near_step
		gx += near_step

	# Far horizon grid: wider spacing for R > 480m up to 4km x 2km bounds
	var far_step: float = 148.0 * U
	var fx: float = BOUNDS_MIN_X + 70.0 * U
	while fx <= BOUNDS_MAX_X - 70.0 * U:
		var fz: float = BOUNDS_MIN_Z + 70.0 * U
		while fz <= BOUNDS_MAX_Z - 70.0 * U:
			var cx: float = fx + rng.randf_range(-20.0 * U, 20.0 * U)
			var cz: float = fz + rng.randf_range(-20.0 * U, 20.0 * U)
			if Vector2(cx, cz).length() <= NEAR_RADIUS:
				fz += far_step
				continue

			if rng.randf() < 0.10:
				fz += far_step
				continue

			var w: float = rng.randf_range(54.0 * U, 92.0 * U)
			var d: float = rng.randf_range(54.0 * U, 92.0 * U)
			var margin: float = 8.0 * U
			if _intersects_keepout(
				cx - w * 0.5 - margin, cx + w * 0.5 + margin,
				cz - d * 0.5 - margin, cz + d * 0.5 + margin
			):
				fz += far_step
				continue

			var rec := TowerRecord.new()
			rec.center = Vector2(cx, cz)
			rec.width = w
			rec.depth = d
			rec.top_y = rng.randf_range(95.0 * U, 175.0 * U)
			rec.archetype = rng.randi_range(0, 1)
			rec.variant = rng.randi_range(0, 2)
			rec.is_near = false
			rec.side = 0 if cx < 0.0 else 1
			far_towers.append(rec)

			fz += far_step
		fx += far_step

	_stats["near_towers"] = near_towers.size()
	_stats["far_towers"] = far_towers.size()


func _intersects_keepout(min_x: float, max_x: float, min_z: float, max_z: float) -> bool:
	if max_x >= PARKOUR_MIN_X and min_x <= PARKOUR_MAX_X and max_z >= PARKOUR_MIN_Z and min_z <= PARKOUR_MAX_Z:
		return true
	if max_x >= SIGHT_MIN_X and min_x <= SIGHT_MAX_X and max_z >= SIGHT_MIN_Z and min_z <= SIGHT_MAX_Z:
		return true
	return false


func _segment_intersects_keepout(a: Vector2, b: Vector2, half_width: float) -> bool:
	for i in range(9):
		var t: float = float(i) / 8.0
		var p: Vector2 = a.lerp(b, t)
		if _intersects_keepout(p.x - half_width, p.x + half_width, p.y - half_width, p.y + half_width):
			return true
	return false


# ==============================================================================
# 3. Tower MultiMesh Batches (Near Detailed Chamfered vs. Far Simplified)
# ==============================================================================

func _build_tower_batches(towers: Array[TowerRecord], is_near: bool) -> void:
	var tier_name: String = "NearTowers" if is_near else "FarTowers"
	var tier_root := Node3D.new()
	tier_root.name = tier_name
	add_child(tier_root)

	var facade_mats: Array[ShaderMaterial] = [
		CityMaterials.get_downtown_facade("far_a", {
			"downtown_tint": Color(0.28, 0.34, 0.42),
			"neon_band_color": Color(0.14, 0.84, 1.0),
			"neon_band_strength": 0.85,
		}),
		CityMaterials.get_downtown_facade("far_b", {
			"downtown_tint": Color(0.32, 0.30, 0.38),
			"neon_band_color": Color(1.0, 0.24, 0.62),
			"neon_band_strength": 0.78,
		}),
		CityMaterials.get_downtown_facade("far_c", {
			"downtown_tint": Color(0.26, 0.33, 0.37),
			"neon_band_color": Color(1.0, 0.68, 0.22),
			"neon_band_strength": 0.72,
		}),
	]

	var tower_mesh: ArrayMesh = _get_near_tower_mesh() if is_near else _get_far_tower_mesh()
	var vis_end: float = FAR_VIS_RANGE

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var side_root := Node3D.new()
		side_root.name = "%s_%s" % [tier_name, side_name]
		tier_root.add_child(side_root)

		var min_xz := Vector2(BOUNDS_MIN_X if side_idx == 0 else 45.0 * U, BOUNDS_MIN_Z)
		var max_xz := Vector2(-45.0 * U if side_idx == 0 else BOUNDS_MAX_X, BOUNDS_MAX_Z)
		_register_lod_group(side_root, min_xz, max_xz, FAR_VIS_RANGE)

		for v_idx in range(3):
			var xforms: Array[Transform3D] = []
			var colors: Array[Color] = []
			for rec: TowerRecord in towers:
				if rec.side != side_idx or rec.variant != v_idx:
					continue
				var total_h: float = rec.top_y - ABYSS_Y
				var basis := Basis.from_scale(Vector3(rec.width, total_h, rec.depth))
				if rec.archetype == 1:
					basis = Basis(Vector3.UP, PI * 0.5) * basis
				xforms.append(Transform3D(basis, Vector3(rec.center.x, ABYSS_Y, rec.center.y)))
				var shade: float = 0.85 + 0.15 * float((rec.archetype + v_idx) % 2)
				colors.append(Color(shade, shade, shade))

			_add_multimesh_batch(
				side_root,
				"TowerBatch_%s_V%d" % [side_name, v_idx],
				tower_mesh,
				facade_mats[v_idx],
				xforms,
				colors,
				vis_end
			)


# ==============================================================================
# 4. Realistic Rooftop Parapets/HVAC Crowns + Hollow Thin Perimeter Neon Rims
# ==============================================================================

func _build_near_crowns(near_towers: Array[TowerRecord], rng: RandomNumberGenerator) -> void:
	var crown_mesh := _get_crown_mesh()
	var rim_mesh := _get_hollow_roof_rim_mesh()
	var metal_mat := CityMaterials.get_skybridge_metal("far_crown")
	var rim_mat := CityMaterials.get_neon_strip(Color(0.14, 0.88, 1.0), 3.6, "flow", "far_roof_rim")

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var group := Node3D.new()
		group.name = "NearCrowns_%s" % side_name
		add_child(group)

		var min_xz := Vector2((-520.0 if side_idx == 0 else 45.0) * U, -520.0 * U)
		var max_xz := Vector2((-45.0 if side_idx == 0 else 520.0) * U, 520.0 * U)
		_register_lod_group(group, min_xz, max_xz, NEAR_DETAIL_CULL_DIST)

		var crown_xforms: Array[Transform3D] = []
		var crown_colors: Array[Color] = []
		var rim_xforms: Array[Transform3D] = []
		var rim_colors: Array[Color] = []

		for rec: TowerRecord in near_towers:
			if rec.side != side_idx:
				continue
			var cw: float = rec.width * rng.randf_range(0.55, 0.72)
			var cd: float = rec.depth * rng.randf_range(0.55, 0.72)
			var ch: float = rng.randf_range(9.0 * U, 18.0 * U)
			var yaw: float = float(rng.randi_range(0, 3)) * (PI * 0.5)
			var c_basis := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(cw, ch, cd))
			crown_xforms.append(Transform3D(c_basis, Vector3(rec.center.x, rec.top_y, rec.center.y)))
			crown_colors.append(Color(0.82, 0.88, 0.94))

			# Ultra-thin hollow perimeter parapet neon trim (no glowing flat roof slab)
			var r_basis := Basis.from_scale(Vector3(rec.width * 0.78, 0.32 * U, rec.depth * 0.78))
			rim_xforms.append(Transform3D(r_basis, Vector3(rec.center.x, rec.top_y + 0.25 * U, rec.center.y)))
			rim_colors.append(Color(0.14, 0.90, 1.0) if rec.variant == 0 else Color(1.0, 0.24, 0.62))

		_add_multimesh_batch(group, "CrownStructures_%s" % side_name, crown_mesh, metal_mat, crown_xforms, crown_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "CrownRimTrim_%s" % side_name, rim_mesh, rim_mat, rim_xforms, rim_colors, NEAR_DETAIL_CULL_DIST)


func _build_far_roof_rims(far_towers: Array[TowerRecord], rng: RandomNumberGenerator) -> void:
	var rim_mat := CityMaterials.get_neon_strip(Color(0.14, 0.88, 1.0), 3.4, "flow", "far_horizon_rim")
	var rim_mesh := _get_hollow_roof_rim_mesh()

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var xforms: Array[Transform3D] = []
		var colors: Array[Color] = []
		for rec: TowerRecord in far_towers:
			if rec.side != side_idx or rng.randf() > 0.35:
				continue
			# Hollow perimeter rim around upper setback edge (never a solid flat plate)
			var basis := Basis.from_scale(Vector3(rec.width * 0.83, 0.45 * U, rec.depth * 0.83))
			xforms.append(Transform3D(basis, Vector3(rec.center.x, rec.top_y - 0.5 * U, rec.center.y)))
			if rec.variant == 0:
				colors.append(Color(0.14, 0.90, 1.0))
			elif rec.variant == 1:
				colors.append(Color(1.0, 0.22, 0.64))
			else:
				colors.append(Color(1.0, 0.66, 0.18))

		_add_multimesh_batch(self, "FarCrownRim_%s" % side_name, rim_mesh, rim_mat, xforms, colors, FAR_VIS_RANGE)


# ==============================================================================
# 5. Cantilevered Overhanging Parking Decks / Helipads
# ==============================================================================

func _build_parking_decks(near_towers: Array[TowerRecord], rng: RandomNumberGenerator) -> void:
	var deck_mat := CityMaterials.get_parking_deck("far_parking")
	var truss_mat := CityMaterials.get_skybridge_metal("far_parking_truss")
	var neon_mat := CityMaterials.get_neon_strip(Color(0.14, 0.90, 1.0), 3.8, "flow", "far_parking_edge")

	var unit_box := _get_unit_box_mesh()
	var truss_mesh := _get_parking_bracket_mesh()

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var group := Node3D.new()
		group.name = "ParkingDecks_%s" % side_name
		add_child(group)

		var min_xz := Vector2((-520.0 if side_idx == 0 else 45.0) * U, -520.0 * U)
		var max_xz := Vector2((-45.0 if side_idx == 0 else 520.0) * U, 520.0 * U)
		_register_lod_group(group, min_xz, max_xz, NEAR_DETAIL_CULL_DIST)

		var deck_xforms: Array[Transform3D] = []
		var deck_colors: Array[Color] = []
		var truss_xforms: Array[Transform3D] = []
		var truss_colors: Array[Color] = []
		var edge_xforms: Array[Transform3D] = []
		var edge_colors: Array[Color] = []

		for rec: TowerRecord in near_towers:
			if rec.side != side_idx:
				continue

			var deck_y: float = (-10.0 + rng.randf_range(0.0, 22.0)) * U
			while deck_y < rec.top_y - 20.0 * U:
				var face: int = rng.randi_range(0, 3)
				var dir := Vector2.ZERO
				var deck_w: float = 0.0
				var deck_d: float = 0.0
				var yaw: float = 0.0
				var protrude: float = rng.randf_range(9.0 * U, 14.0 * U)

				match face:
					0:
						dir = Vector2(1.0, 0.0)
						deck_w = protrude
						deck_d = rec.depth * rng.randf_range(0.55, 0.78)
						yaw = 0.0
					1:
						dir = Vector2(-1.0, 0.0)
						deck_w = protrude
						deck_d = rec.depth * rng.randf_range(0.55, 0.78)
						yaw = PI
					2:
						dir = Vector2(0.0, 1.0)
						deck_w = protrude
						deck_d = rec.width * rng.randf_range(0.55, 0.78)
						yaw = -PI * 0.5
					_:
						dir = Vector2(0.0, -1.0)
						deck_w = protrude
						deck_d = rec.width * rng.randf_range(0.55, 0.78)
						yaw = PI * 0.5

				var wall_offset: float = (rec.width * 0.5) if (face < 2) else (rec.depth * 0.5)
				var deck_center := rec.center + dir * (wall_offset + protrude * 0.45)

				if not _intersects_keepout(
					deck_center.x - protrude * 0.6, deck_center.x + protrude * 0.6,
					deck_center.y - protrude * 0.6, deck_center.y + protrude * 0.6
				):
					var rot_basis := Basis(Vector3.UP, yaw)
					var d_basis := rot_basis * Basis.from_scale(Vector3(deck_w, 1.15 * U, deck_d))
					deck_xforms.append(Transform3D(d_basis, Vector3(deck_center.x, deck_y, deck_center.y)))
					deck_colors.append(Color(0.92, 0.94, 0.98))

					var t_basis := rot_basis * Basis.from_scale(Vector3(deck_w * 0.92, 4.5 * U, deck_d * 0.85))
					truss_xforms.append(Transform3D(t_basis, Vector3(deck_center.x, deck_y - 2.6 * U, deck_center.y)))
					truss_colors.append(Color(0.78, 0.84, 0.90))

					var edge_pos := rec.center + dir * (wall_offset + protrude * 0.92)
					var e_basis := rot_basis * Basis.from_scale(Vector3(0.45 * U, 0.48 * U, deck_d * 0.98))
					edge_xforms.append(Transform3D(e_basis, Vector3(edge_pos.x, deck_y + 0.35 * U, edge_pos.y)))
					edge_colors.append(Color(0.14, 0.92, 1.0) if int(deck_y) % 2 == 0 else Color(1.0, 0.58, 0.14))
					_stats["parking_decks"] += 1

				deck_y += rng.randf_range(72.0 * U, 92.0 * U)

		_add_multimesh_batch(group, "ParkingDeckSlabs_%s" % side_name, unit_box, deck_mat, deck_xforms, deck_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "ParkingDeckTrusses_%s" % side_name, truss_mesh, truss_mat, truss_xforms, truss_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "ParkingDeckNeon_%s" % side_name, unit_box, neon_mat, edge_xforms, edge_colors, NEAR_DETAIL_CULL_DIST)


# ==============================================================================
# 6. Multi-Tier Skybridges (Near Detailed & Far Sparse)
# ==============================================================================

func _build_skybridges(towers: Array[TowerRecord], is_near: bool, rng: RandomNumberGenerator) -> void:
	var metal_mat := CityMaterials.get_skybridge_metal("far_skybridge_%s" % ("near" if is_near else "far"))
	var neon_mat := CityMaterials.get_neon_strip(Color(0.12, 0.90, 1.0), 3.6, "flow", "far_skybridge_neon")
	var bridge_mesh := _get_skybridge_mesh() if is_near else _get_unit_box_mesh()
	var unit_box := _get_unit_box_mesh()

	var max_link_dist: float = (104.0 if is_near else 180.0) * U
	var min_link_dist: float = (36.0 if is_near else 80.0) * U
	var vis_end: float = NEAR_DETAIL_CULL_DIST if is_near else FAR_VIS_RANGE

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var group := Node3D.new()
		group.name = "%sSkybridges_%s" % ["Near" if is_near else "Far", side_name]
		add_child(group)

		var min_xz := Vector2((-520.0 if is_near else -2000.0) * U if side_idx == 0 else 45.0 * U, (-520.0 if is_near else -1000.0) * U)
		var max_xz := Vector2(-45.0 * U if side_idx == 0 else (520.0 if is_near else 2000.0) * U, (520.0 if is_near else 1000.0) * U)
		_register_lod_group(group, min_xz, max_xz, NEAR_DETAIL_CULL_DIST if is_near else FAR_VIS_RANGE)

		var side_towers: Array[TowerRecord] = []
		for t: TowerRecord in towers:
			if t.side == side_idx:
				side_towers.append(t)

		var bridge_xforms: Array[Transform3D] = []
		var bridge_colors: Array[Color] = []
		var neon_xforms: Array[Transform3D] = []
		var neon_colors: Array[Color] = []

		for i in range(side_towers.size()):
			var a: TowerRecord = side_towers[i]
			var links_for_a: int = 0
			for j in range(i + 1, side_towers.size()):
				if links_for_a >= (2 if is_near else 1):
					break
				var b: TowerRecord = side_towers[j]
				var delta: Vector2 = b.center - a.center
				var dist: float = delta.length()
				if dist < min_link_dist or dist > max_link_dist:
					continue
				if _segment_intersects_keepout(a.center, b.center, 4.5 * U):
					continue

				var lower_top: float = minf(a.top_y, b.top_y) - 12.0 * U
				var yaw: float = atan2(delta.x, delta.y)
				var rot_basis := Basis(Vector3.UP, yaw)
				var bridge_w: float = rng.randf_range(4.2 * U, 6.4 * U) if is_near else rng.randf_range(5.5 * U, 8.0 * U)
				var bridge_h: float = (3.4 if is_near else 4.2) * U
				var mid: Vector2 = (a.center + b.center) * 0.5

				var tier_heights: Array = [-22.0 * U, 18.0 * U, 56.0 * U, 94.0 * U] if is_near else [42.0 * U]
				for ty_base: float in tier_heights:
					var ty: float = ty_base + rng.randf_range(-5.0 * U, 5.0 * U)
					if ty > lower_top:
						continue
					if rng.randf() > (0.35 if is_near else 0.20):
						continue

					var b_basis := rot_basis * Basis.from_scale(Vector3(bridge_w, bridge_h, dist))
					bridge_xforms.append(Transform3D(b_basis, Vector3(mid.x, ty, mid.y)))
					bridge_colors.append(Color(0.84, 0.88, 0.94))
					_stats["skybridges"] += 1

					if is_near:
						var n_basis := rot_basis * Basis.from_scale(Vector3(bridge_w + 0.35 * U, 0.32 * U, dist * 0.92))
						neon_xforms.append(Transform3D(n_basis, Vector3(mid.x, ty - bridge_h * 0.42, mid.y)))
						neon_colors.append(Color(0.12, 0.90, 1.0) if int(ty) % 2 == 0 else Color(1.0, 0.24, 0.65))

				links_for_a += 1

		_add_multimesh_batch(
			group,
			"%sSkybridgeBodies_%s" % ["Near" if is_near else "Far", side_name],
			bridge_mesh,
			metal_mat,
			bridge_xforms,
			bridge_colors,
			vis_end
		)
		if is_near:
			_add_multimesh_batch(
				group,
				"NearSkybridgeNeon_%s" % side_name,
				unit_box,
				neon_mat,
				neon_xforms,
				neon_colors,
				NEAR_DETAIL_CULL_DIST
			)


# ==============================================================================
# 7. Animated Facade Flow Neon Strips & Cantilevered Streetlamps
# ==============================================================================

func _build_facade_flow_and_lamps(near_towers: Array[TowerRecord], rng: RandomNumberGenerator) -> void:
	var flow_h_mat := CityMaterials.get_neon_strip(Color(0.12, 0.90, 1.0), 4.2, "flow", "far_facade_flow_h", {
		"flow_axis": 0,
		"flow_speed": 1.85,
		"flow_scale": 3.0,
	})
	var flow_v_mat := CityMaterials.get_neon_strip(Color(1.0, 0.20, 0.64), 4.2, "flow", "far_facade_flow_v", {
		"flow_axis": 1,
		"flow_speed": 1.55,
		"flow_scale": 3.5,
	})
	var lamp_arm_mat := CityMaterials.get_skybridge_metal("far_lamp_arm")
	var lamp_glow_mat := CityMaterials.get_neon_strip(Color(1.0, 0.78, 0.40), 5.2, "static", "far_lamp_emitter")

	var unit_box := _get_unit_box_mesh()
	var lamp_arm_mesh := _get_cantilever_lamp_arm_mesh()

	for side_idx in range(2):
		var side_name: String = "Left" if side_idx == 0 else "Right"
		var group := Node3D.new()
		group.name = "FacadeFlowAndLamps_%s" % side_name
		add_child(group)

		var min_xz := Vector2((-520.0 if side_idx == 0 else 45.0) * U, -520.0 * U)
		var max_xz := Vector2((-45.0 if side_idx == 0 else 520.0) * U, 520.0 * U)
		_register_lod_group(group, min_xz, max_xz, NEAR_DETAIL_CULL_DIST)

		var h_xforms: Array[Transform3D] = []
		var h_colors: Array[Color] = []
		var v_xforms: Array[Transform3D] = []
		var v_colors: Array[Color] = []
		var arm_xforms: Array[Transform3D] = []
		var arm_colors: Array[Color] = []
		var glow_xforms: Array[Transform3D] = []
		var glow_colors: Array[Color] = []

		for rec: TowerRecord in near_towers:
			if rec.side != side_idx:
				continue

			# Horizontal scanning flow strip around waist/upper shaft
			var band_y: float = rng.randf_range(28.0 * U, rec.top_y - 14.0 * U)
			var h_basis := Basis.from_scale(Vector3(rec.width * 0.98, 0.36 * U, rec.depth * 0.98))
			h_xforms.append(Transform3D(h_basis, Vector3(rec.center.x, band_y, rec.center.y)))
			h_colors.append(Color(0.14, 0.92, 1.0) if rec.variant != 1 else Color(1.0, 0.24, 0.64))
			_stats["facade_flow_strips"] += 1

			# Vertical scanning flow strip on a side face
			var v_face: int = rng.randi_range(0, 3)
			var v_dir := Vector2(1.0, 0.0) if v_face == 0 else (Vector2(-1.0, 0.0) if v_face == 1 else (Vector2(0.0, 1.0) if v_face == 2 else Vector2(0.0, -1.0)))
			var wall_off: float = (rec.width * 0.49) if (v_face < 2) else (rec.depth * 0.49)
			var strip_h: float = (rec.top_y - ABYSS_Y) * 0.72
			var strip_y: float = ABYSS_Y + strip_h * 0.55
			var v_pos := rec.center + v_dir * (wall_off + 0.22 * U)
			var v_rot := Basis(Vector3.UP, 0.0 if v_face < 2 else PI * 0.5)
			var v_basis := v_rot * Basis.from_scale(Vector3(0.32 * U, strip_h, 0.42 * U))
			v_xforms.append(Transform3D(v_basis, Vector3(v_pos.x, strip_y, v_pos.y)))
			v_colors.append(Color(1.0, 0.22, 0.64) if rec.variant != 2 else Color(1.0, 0.68, 0.18))
			_stats["facade_flow_strips"] += 1

			# Cantilevered streetlamps extending outward from tower sides
			var lamp_tiers: Array = [12.0 * U, 62.0 * U]
			for ly_base: float in lamp_tiers:
				if ly_base > rec.top_y - 16.0 * U or rng.randf() > 0.54:
					continue
				var l_face: int = rng.randi_range(0, 3)
				var l_dir := Vector2.ZERO
				var l_yaw: float = 0.0
				match l_face:
					0:
						l_dir = Vector2(1.0, 0.0)
						l_yaw = 0.0
					1:
						l_dir = Vector2(-1.0, 0.0)
						l_yaw = PI
					2:
						l_dir = Vector2(0.0, 1.0)
						l_yaw = -PI * 0.5
					_:
						l_dir = Vector2(0.0, -1.0)
						l_yaw = PI * 0.5

				var l_wall: float = (rec.width * 0.48) if (l_face < 2) else (rec.depth * 0.48)
				var reach: float = rng.randf_range(4.8 * U, 6.8 * U)
				var l_anchor := rec.center + l_dir * (l_wall + reach * 0.5)
				if _intersects_keepout(l_anchor.x - reach * 0.5, l_anchor.x + reach * 0.5, l_anchor.y - reach * 0.5, l_anchor.y + reach * 0.5):
					continue

				var l_rot := Basis(Vector3.UP, l_yaw)
				var arm_basis := l_rot * Basis.from_scale(Vector3(reach, 1.4 * U, 0.55 * U))
				arm_xforms.append(Transform3D(arm_basis, Vector3(l_anchor.x, ly_base, l_anchor.y)))
				arm_colors.append(Color(0.75, 0.82, 0.88))

				var head_pos := rec.center + l_dir * (l_wall + reach * 0.90)
				var glow_basis := l_rot * Basis.from_scale(Vector3(1.1 * U, 0.24 * U, 0.48 * U))
				glow_xforms.append(Transform3D(glow_basis, Vector3(head_pos.x, ly_base - 0.18 * U, head_pos.y)))
				glow_colors.append(Color(1.0, 0.80, 0.42) if int(ly_base) % 2 == 0 else Color(0.24, 0.92, 1.0))
				_stats["cantilever_lamps"] += 1

		_add_multimesh_batch(group, "FacadeFlowH_%s" % side_name, unit_box, flow_h_mat, h_xforms, h_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "FacadeFlowV_%s" % side_name, unit_box, flow_v_mat, v_xforms, v_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "CantileverLampArms_%s" % side_name, lamp_arm_mesh, lamp_arm_mat, arm_xforms, arm_colors, NEAR_DETAIL_CULL_DIST)
		_add_multimesh_batch(group, "CantileverLampGlows_%s" % side_name, unit_box, lamp_glow_mat, glow_xforms, glow_colors, NEAR_DETAIL_CULL_DIST)


# ==============================================================================
# MultiMesh & Procedural Mesh Builders (SurfaceTool with UVs, Normals, Tangents)
# ==============================================================================

func _add_multimesh_batch(
	parent: Node3D,
	batch_name: String,
	mesh: Mesh,
	material: Material,
	xforms: Array[Transform3D],
	colors: Array[Color],
	vis_end: float
) -> void:
	if xforms.is_empty():
		return

	var total: int = xforms.size()
	var offset: int = 0
	var chunk_idx: int = 0
	while offset < total:
		var count: int = mini(MAX_MULTIMESH_INSTANCES, total - offset)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = count

		for i in range(count):
			mm.set_instance_transform(i, xforms[offset + i])
			mm.set_instance_color(i, colors[offset + i])

		var mmi := MultiMeshInstance3D.new()
		mmi.name = batch_name if chunk_idx == 0 else "%s_%d" % [batch_name, chunk_idx]
		mmi.multimesh = mm
		mmi.material_override = material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = vis_end
		parent.add_child(mmi)

		_stats["multimesh_nodes"] += 1
		_stats["total_instances"] += count
		_stats["max_instances_in_single_mm"] = maxi(_stats["max_instances_in_single_mm"], count)

		offset += count
		chunk_idx += 1


func _register_lod_group(node: Node3D, min_xz: Vector2, max_xz: Vector2, max_dist: float) -> void:
	_lod_groups.append({
		"node": node,
		"min_xz": min_xz,
		"max_xz": max_xz,
		"max_dist": max_dist,
	})


func _count_tree_nodes() -> void:
	_stats["total_nodes"] = _count_recursive(self)


func _count_recursive(node: Node) -> int:
	var c: int = 1
	for child in node.get_children():
		c += _count_recursive(child)
	return c


## Unit box [-0.5..+0.5] in XYZ.
func _get_unit_box_mesh() -> ArrayMesh:
	if _mesh_cache.has("unit_box"):
		return _mesh_cache["unit_box"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(st, Vector3.ZERO, Vector3.ONE)
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["unit_box"] = m
	return m


## Near high-detail stepped/chamfered tower mesh: Y in [0..1], XZ in [-0.5..+0.5].
func _get_near_tower_mesh() -> ArrayMesh:
	if _mesh_cache.has("near_tower"):
		return _mesh_cache["near_tower"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(st, Vector3(0.0, 0.11, 0.0), Vector3(1.04, 0.22, 1.04))
	_st_add_box(st, Vector3(0.0, 0.39, 0.0), Vector3(0.96, 0.34, 0.96))
	_st_add_box(st, Vector3(0.0, 0.585, 0.0), Vector3(0.84, 0.05, 0.84))
	_st_add_box(st, Vector3(0.0, 0.785, 0.0), Vector3(0.90, 0.35, 0.90))
	_st_add_box(st, Vector3(0.47, 0.48, 0.0), Vector3(0.08, 0.88, 0.36))
	_st_add_box(st, Vector3(-0.47, 0.48, 0.0), Vector3(0.08, 0.88, 0.36))
	_st_add_box(st, Vector3(0.0, 0.98, 0.0), Vector3(0.76, 0.04, 0.76))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["near_tower"] = m
	return m


## Far simplified stepped monolith mesh: Y in [0..1], XZ in [-0.5..+0.5].
func _get_far_tower_mesh() -> ArrayMesh:
	if _mesh_cache.has("far_tower"):
		return _mesh_cache["far_tower"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(st, Vector3(0.0, 0.36, 0.0), Vector3(1.0, 0.72, 1.0))
	_st_add_box(st, Vector3(0.0, 0.86, 0.0), Vector3(0.82, 0.28, 0.82))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["far_tower"] = m
	return m


## Realistic rooftop parapet frame + HVAC penthouse + twin spires (no solid glowing block).
func _get_crown_mesh() -> ArrayMesh:
	if _mesh_cache.has("crown"):
		return _mesh_cache["crown"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Hollow parapet walls
	_st_add_box(st, Vector3(0.0, 0.08, 0.45), Vector3(0.96, 0.16, 0.06))
	_st_add_box(st, Vector3(0.0, 0.08, -0.45), Vector3(0.96, 0.16, 0.06))
	_st_add_box(st, Vector3(0.45, 0.08, 0.0), Vector3(0.06, 0.16, 0.84))
	_st_add_box(st, Vector3(-0.45, 0.08, 0.0), Vector3(0.06, 0.16, 0.84))
	# Offset HVAC / mechanical penthouse boxes
	_st_add_box(st, Vector3(0.16, 0.18, -0.14), Vector3(0.40, 0.24, 0.38))
	_st_add_box(st, Vector3(-0.18, 0.12, 0.18), Vector3(0.28, 0.14, 0.26))
	# Twin radio spires
	_st_add_box(st, Vector3(0.0, 0.56, 0.0), Vector3(0.06, 0.76, 0.06))
	_st_add_box(st, Vector3(-0.22, 0.42, 0.16), Vector3(0.04, 0.48, 0.04))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["crown"] = m
	return m


## Hollow thin perimeter roof rim (4 edge bars, open center) so roofs never look like glowing slabs.
func _get_hollow_roof_rim_mesh() -> ArrayMesh:
	if _mesh_cache.has("hollow_rim"):
		return _mesh_cache["hollow_rim"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var t: float = 0.022
	_st_add_box(st, Vector3(0.0, 0.0, 0.5 - t * 0.5), Vector3(1.0, 1.0, t))
	_st_add_box(st, Vector3(0.0, 0.0, -0.5 + t * 0.5), Vector3(1.0, 1.0, t))
	_st_add_box(st, Vector3(0.5 - t * 0.5, 0.0, 0.0), Vector3(t, 1.0, 1.0 - t * 2.0))
	_st_add_box(st, Vector3(-0.5 + t * 0.5, 0.0, 0.0), Vector3(t, 1.0, 1.0 - t * 2.0))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["hollow_rim"] = m
	return m


## Cantilevered under-deck truss bracket mesh.
func _get_parking_bracket_mesh() -> ArrayMesh:
	if _mesh_cache.has("parking_bracket"):
		return _mesh_cache["parking_bracket"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(st, Vector3(-0.15, 0.20, -0.36), Vector3(0.70, 0.32, 0.16))
	_st_add_box(st, Vector3(-0.15, 0.20, 0.36), Vector3(0.70, 0.32, 0.16))
	_st_add_box(st, Vector3(-0.32, -0.18, -0.36), Vector3(0.36, 0.44, 0.14))
	_st_add_box(st, Vector3(-0.32, -0.18, 0.36), Vector3(0.36, 0.44, 0.14))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["parking_bracket"] = m
	return m


## Cantilevered streetlamp boom arm + angled support strut + housing: local +X is outward.
func _get_cantilever_lamp_arm_mesh() -> ArrayMesh:
	if _mesh_cache.has("lamp_arm"):
		return _mesh_cache["lamp_arm"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Wall mount plate
	_st_add_box(st, Vector3(-0.46, 0.0, 0.0), Vector3(0.08, 0.72, 0.65))
	# Horizontal boom arm extending outward to +X
	_st_add_box(st, Vector3(0.0, 0.08, 0.0), Vector3(0.92, 0.14, 0.26))
	# Lower support brace
	_st_add_box(st, Vector3(-0.22, -0.18, 0.0), Vector3(0.48, 0.12, 0.22))
	# Lamp head hood at tip
	_st_add_box(st, Vector3(0.38, -0.02, 0.0), Vector3(0.24, 0.16, 0.78))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["lamp_arm"] = m
	return m


## Detailed skybridge truss + deck + side rails: [-0.5..+0.5] in XYZ.
func _get_skybridge_mesh() -> ArrayMesh:
	if _mesh_cache.has("skybridge"):
		return _mesh_cache["skybridge"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box(st, Vector3(0.0, -0.35, 0.0), Vector3(1.0, 0.28, 1.0))
	_st_add_box(st, Vector3(0.0, 0.38, 0.0), Vector3(0.92, 0.22, 1.0))
	_st_add_box(st, Vector3(-0.44, 0.02, 0.0), Vector3(0.12, 0.56, 1.0))
	_st_add_box(st, Vector3(0.44, 0.02, 0.0), Vector3(0.12, 0.56, 1.0))
	st.generate_normals()
	st.generate_tangents()
	var m: ArrayMesh = st.commit()
	_mesh_cache["skybridge"] = m
	return m


static func _st_add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var h: Vector3 = size * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p100 := center + Vector3(h.x, -h.y, -h.z)
	var p110 := center + Vector3(h.x, h.y, -h.z)
	var p010 := center + Vector3(-h.x, h.y, -h.z)
	var p001 := center + Vector3(-h.x, -h.y, h.z)
	var p101 := center + Vector3(h.x, -h.y, h.z)
	var p111 := center + Vector3(h.x, h.y, h.z)
	var p011 := center + Vector3(-h.x, h.y, h.z)

	_st_add_quad(st, p001, p101, p111, p011, Vector3.BACK)
	_st_add_quad(st, p100, p000, p010, p110, Vector3.FORWARD)
	_st_add_quad(st, p101, p100, p110, p111, Vector3.RIGHT)
	_st_add_quad(st, p000, p001, p011, p010, Vector3.LEFT)
	_st_add_quad(st, p011, p111, p110, p010, Vector3.UP)
	_st_add_quad(st, p000, p100, p101, p001, Vector3.DOWN)


static func _st_add_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	normal: Vector3
) -> void:
	st.set_normal(normal)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(a)
	st.set_normal(normal)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(b)
	st.set_normal(normal)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(c)

	st.set_normal(normal)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(a)
	st.set_normal(normal)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(c)
	st.set_normal(normal)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(d)
