## High-poly procedural rooftop cyberpunk billboard factory for rooftop_parkour.
## Builds realistic structural mega-billboards with:
## - LED display panel (billboard_screen.gdshader + high-res Chinese texture + emission + LED normal map)
## - Weathered industrial steel casing, rear truss frame, X-bracing diagonal struts, A-frame supports
## - Maintenance catwalk with deck planks, safety railings, and access ladder (LOD 0)
## - Top & bottom angled rain hoods with downward floodlight housings
## - Corner glowing indicator strips & top aviation warning beacons
## - Automatic LOD 0 (high detail) / LOD 1 (distant simplified) geometry generation
class_name RooftopBillboardFactory
extends RefCounted

const ASSET_DIR := "res://content/levels/rooftop_parkour/assets/billboards/"
const SCREEN_SHADER_PATH := "res://content/levels/rooftop_parkour/gfx/billboard_screen.gdshader"
const METAL_SHADER_PATH := "res://content/levels/rooftop_parkour/gfx/billboard_metal.gdshader"

## 6 curated cyberpunk rooftop billboard styles.
const STYLES: Array[Dictionary] = [
	{
		"id": "wanted_sivi_vertical",
		"albedo": "wanted_sivi_vertical.png",
		"emission": "wanted_sivi_vertical_emission.png",
		"accent": Color(1.0, 0.14, 0.24),
		"default_size": Vector2(8.0, 14.0),
		"glitch": 0.26,
		"energy": 2.6,
	},
	{
		"id": "wanted_sivi_wide",
		"albedo": "wanted_sivi_wide.png",
		"emission": "wanted_sivi_wide_emission.png",
		"accent": Color(1.0, 0.16, 0.26),
		"default_size": Vector2(16.0, 8.0),
		"glitch": 0.24,
		"energy": 2.6,
	},
	{
		"id": "aethel_corp",
		"albedo": "aethel_corp.png",
		"emission": "aethel_corp_emission.png",
		"accent": Color(0.58, 0.84, 1.0),
		"default_size": Vector2(18.0, 9.0),
		"glitch": 0.08,
		"energy": 2.2,
	},
	{
		"id": "maxwell_eye_ad",
		"albedo": "maxwell_eye_ad.png",
		"emission": "maxwell_eye_ad_emission.png",
		"accent": Color(1.0, 0.12, 0.18),
		"default_size": Vector2(16.0, 8.0),
		"glitch": 0.18,
		"energy": 2.5,
	},
	{
		"id": "neuro_luxury",
		"albedo": "neuro_luxury.png",
		"emission": "neuro_luxury_emission.png",
		"accent": Color(1.0, 0.16, 0.62),
		"default_size": Vector2(8.0, 12.0),
		"glitch": 0.14,
		"energy": 2.5,
	},
	{
		"id": "sky_drive_ad",
		"albedo": "sky_drive_ad.png",
		"emission": "sky_drive_ad_emission.png",
		"accent": Color(1.0, 0.66, 0.14),
		"default_size": Vector2(16.0, 8.0),
		"glitch": 0.10,
		"energy": 2.35,
	},
]

static var _tex_cache: Dictionary = {}
static var _screen_shader: Shader = null
static var _metal_shader: Shader = null
const CityMat := preload("../gfx/city_materials.gd")

static var _metal_mat: ShaderMaterial = null
static var _dark_metal_mat: ShaderMaterial = null
static var _beacon_mat: ShaderMaterial = null
static var _flood_mat: ShaderMaterial = null


## Creates a complete 3D rooftop billboard Node3D centered horizontally (X),
## with its screen bottom at Y = 0 and facing +Z.
## - style_idx: 0..5 (wraps modulo STYLES.size())
## - width_m: screen width in meters (if <= 0, uses style default)
## - height_m: screen height in meters (if <= 0, uses style default)
## - lod_level: 0 = full high-poly truss/catwalk/rain-hood detail, 1 = distant simplified mesh
static func create_billboard(
	style_idx: int = 0,
	width_m: float = 12.0,
	height_m: float = 6.0,
	lod_level: int = 0
) -> Node3D:
	var idx: int = posmod(style_idx, STYLES.size())
	var spec: Dictionary = STYLES[idx]
	var w: float = width_m if width_m > 0.5 else (spec["default_size"] as Vector2).x
	var h: float = height_m if height_m > 0.5 else (spec["default_size"] as Vector2).y
	var lod: int = clampi(lod_level, 0, 1)

	var root := Node3D.new()
	root.name = "Billboard_%s_LOD%d" % [spec["id"], lod]

	# Structural dimensions scaled sensibly with billboard size
	var frame_t: float = clampf(minf(w, h) * 0.042, 0.22, 0.52)
	var housing_depth: float = clampf(minf(w, h) * 0.085, 0.45, 1.10)
	var truss_depth: float = clampf(minf(w, h) * 0.18, 0.95, 2.20)
	var beam_t: float = clampf(minf(w, h) * 0.022, 0.12, 0.26)
	var accent_col: Color = spec["accent"]

	# 1. LED Screen Mesh (facing +Z, slightly recessed inside outer bezel)
	var screen_mi := MeshInstance3D.new()
	screen_mi.name = "LEDScreen"
	var quad := QuadMesh.new()
	quad.size = Vector2(w, h)
	screen_mi.mesh = quad
	screen_mi.position = Vector3(0.0, h * 0.5, 0.04)
	screen_mi.material_override = _build_screen_material(spec, w, h, float(idx) * 3.7)
	screen_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(screen_mi)

	# 2. Structural Metal Assembly (merged into 1-2 ArrayMeshes for low draw calls)
	var st_main := SurfaceTool.new()
	st_main.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_accent_metal := SurfaceTool.new()
	st_accent_metal.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Outer 4-sided heavy steel bezel + rear enclosure plate
	_add_bezel_and_housing(st_main, w, h, frame_t, housing_depth)

	# Top & bottom angled rain hoods / weather visors
	_add_rain_hoods(st_accent_metal, w, h, frame_t, housing_depth, lod)

	if lod == 0:
		# Full high-poly rear truss grid, X-bracing diagonal steel struts, A-frame supports
		_add_rear_truss_high(st_main, w, h, frame_t, housing_depth, truss_depth, beam_t)
		# Maintenance catwalk, handrails, stanchions, and side access ladder
		_add_catwalk_and_ladder(st_accent_metal, w, h, frame_t, housing_depth, truss_depth)
	else:
		# Distant LOD 1: simplified rear spine & twin vertical supports
		_add_rear_truss_lod1(st_main, w, h, frame_t, housing_depth, truss_depth, beam_t)

	var metal_mi := MeshInstance3D.new()
	metal_mi.name = "TrussStructure"
	st_main.generate_normals()
	st_main.generate_tangents()
	metal_mi.mesh = st_main.commit()
	metal_mi.material_override = _get_metal_material(false)
	root.add_child(metal_mi)

	var detail_metal_mi := MeshInstance3D.new()
	detail_metal_mi.name = "HoodAndCatwalk"
	st_accent_metal.generate_normals()
	st_accent_metal.generate_tangents()
	detail_metal_mi.mesh = st_accent_metal.commit()
	detail_metal_mi.material_override = _get_metal_material(true)
	root.add_child(detail_metal_mi)

	# 3. Corner Glowing Indicator Light Strips (L-shaped neon edge bars)
	var st_strips := SurfaceTool.new()
	st_strips.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_corner_indicator_strips(st_strips, w, h, frame_t)
	var strip_mi := MeshInstance3D.new()
	strip_mi.name = "CornerIndicatorStrips"
	st_strips.generate_normals()
	strip_mi.mesh = st_strips.commit()
	strip_mi.material_override = _make_emissive_material(accent_col, 3.8)
	strip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(strip_mi)

	# 4. High-detail LOD 0 extras: top floodlight bulbs & red aviation warning beacons
	if lod == 0:
		var st_flood := SurfaceTool.new()
		st_flood.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_hood_floodlights(st_flood, w, h, frame_t)
		var flood_mi := MeshInstance3D.new()
		flood_mi.name = "HoodFloodlights"
		st_flood.generate_normals()
		flood_mi.mesh = st_flood.commit()
		flood_mi.material_override = _get_floodlight_material()
		flood_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(flood_mi)

		var st_beacon := SurfaceTool.new()
		st_beacon.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_aviation_beacons(st_beacon, w, h, frame_t, housing_depth)
		var beacon_mi := MeshInstance3D.new()
		beacon_mi.name = "AviationBeacons"
		st_beacon.generate_normals()
		beacon_mi.mesh = st_beacon.commit()
		beacon_mi.material_override = _get_beacon_material()
		beacon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(beacon_mi)

	# 5. Structural Collision Box (for rooftop parkour traversal & weapon hits)
	var body := StaticBody3D.new()
	body.name = "BillboardCollision"
	var col_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var total_depth: float = housing_depth + (truss_depth if lod == 0 else truss_depth * 0.6)
	box.size = Vector3(w + frame_t * 2.0, h + frame_t * 2.0, total_depth)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, h * 0.5, -total_depth * 0.5 + 0.12)
	body.add_child(col_shape)
	root.add_child(body)

	return root


## Convenience helper: returns default recommended physical dimensions (width, height) for a style.
static func get_style_default_size(style_idx: int) -> Vector2:
	var idx: int = posmod(style_idx, STYLES.size())
	return STYLES[idx]["default_size"] as Vector2


# ==============================================================================
# GEOMETRY BUILDERS (SurfaceTool Box & Strut Primitives)
# ==============================================================================

static func _add_bezel_and_housing(st: SurfaceTool, w: float, h: float, ft: float, depth: float) -> void:
	var half_w: float = w * 0.5
	var z_mid: float = -depth * 0.5 + 0.08
	# Top & bottom heavy perimeter beams
	_add_box(st, Vector3(0.0, h + ft * 0.5, z_mid), Vector3(w + ft * 2.0, ft, depth + 0.16))
	_add_box(st, Vector3(0.0, -ft * 0.5, z_mid), Vector3(w + ft * 2.0, ft, depth + 0.16))
	# Left & right heavy perimeter beams
	_add_box(st, Vector3(-half_w - ft * 0.5, h * 0.5, z_mid), Vector3(ft, h, depth + 0.16))
	_add_box(st, Vector3(half_w + ft * 0.5, h * 0.5, z_mid), Vector3(ft, h, depth + 0.16))
	# Recessed inner shadow lip protruding slightly past screen (+Z)
	var lip_t: float = ft * 0.34
	_add_box(st, Vector3(0.0, h + lip_t * 0.4, 0.16), Vector3(w + lip_t * 2.0, lip_t, 0.20))
	_add_box(st, Vector3(0.0, -lip_t * 0.4, 0.16), Vector3(w + lip_t * 2.0, lip_t, 0.20))
	_add_box(st, Vector3(-half_w - lip_t * 0.4, h * 0.5, 0.16), Vector3(lip_t, h, 0.20))
	_add_box(st, Vector3(half_w + lip_t * 0.4, h * 0.5, 0.16), Vector3(lip_t, h, 0.20))
	# Rear sealed steel backing plate
	_add_box(st, Vector3(0.0, h * 0.5, -depth * 0.52), Vector3(w + ft * 1.4, h + ft * 1.4, depth * 0.42))


static func _add_rain_hoods(st: SurfaceTool, w: float, h: float, ft: float, depth: float, lod: int) -> void:
	var hood_proj: float = clampf(minf(w, h) * 0.11, 0.55, 1.35)
	var hood_thick: float = 0.10
	var hood_w: float = w + ft * 2.35

	# Top overhanging angled weather rain hood (tilted slightly forward/down for rain runoff)
	var top_basis := Basis(Vector3.RIGHT, deg_to_rad(14.0))
	_add_box_xform(
		st,
		Transform3D(top_basis, Vector3(0.0, h + ft + 0.12, hood_proj * 0.45)),
		Vector3(hood_w, hood_thick, hood_proj + depth * 0.45)
	)
	# Top front fascia drip-edge
	_add_box(st, Vector3(0.0, h + ft - 0.04, hood_proj * 0.96), Vector3(hood_w, 0.18, 0.08))

	# Bottom angled drainage hood / drip trough
	var bot_basis := Basis(Vector3.RIGHT, deg_to_rad(-18.0))
	_add_box_xform(
		st,
		Transform3D(bot_basis, Vector3(0.0, -ft - 0.08, hood_proj * 0.30)),
		Vector3(hood_w * 0.98, hood_thick, hood_proj * 0.72)
	)

	if lod == 0:
		# Side gusset brackets supporting the top rain hood
		var num_brackets: int = maxi(3, int(round(w / 3.2)) + 1)
		for i in range(num_brackets):
			var frac: float = float(i) / float(num_brackets - 1)
			var bx: float = lerpf(-w * 0.48, w * 0.48, frac)
			_add_strut(
				st,
				Vector3(bx, h + ft * 0.55, 0.15),
				Vector3(bx, h + ft + 0.06, hood_proj * 0.88),
				0.09
			)


static func _add_rear_truss_high(
	st: SurfaceTool,
	w: float,
	h: float,
	ft: float,
	housing_depth: float,
	truss_depth: float,
	beam_t: float
) -> void:
	var z_front: float = -housing_depth * 0.74
	var z_back: float = -housing_depth - truss_depth

	var cols: int = maxi(3, int(round(w / 3.2)) + 1)
	var rows: int = maxi(2, int(round(h / 3.0)) + 1)

	var xs: Array[float] = []
	for c in range(cols):
		xs.append(lerpf(-w * 0.48, w * 0.48, float(c) / float(cols - 1)))

	var ys: Array[float] = []
	for r in range(rows):
		ys.append(lerpf(0.0, h, float(r) / float(rows - 1)))

	# Vertical rear truss columns (back plane + front-to-back tie rungs)
	for x in xs:
		_add_box(st, Vector3(x, h * 0.5, z_back), Vector3(beam_t, h + ft * 1.6, beam_t))
		# Base footplate extending below bottom frame for rooftop anchoring
		_add_box(st, Vector3(x, -ft - 0.18, z_back), Vector3(beam_t * 2.4, 0.18, beam_t * 2.4))
		# Horizontal depth ties at each row
		for y in ys:
			_add_strut(st, Vector3(x, y, z_front), Vector3(x, y, z_back), beam_t * 0.72)
		# Side-view diagonal depth braces between rows
		for r in range(rows - 1):
			var y0: float = ys[r]
			var y1: float = ys[r + 1]
			_add_strut(st, Vector3(x, y0, z_front), Vector3(x, y1, z_back), beam_t * 0.52)
			_add_strut(st, Vector3(x, y1, z_front), Vector3(x, y0, z_back), beam_t * 0.52)

	# Horizontal rear cross-girders
	for y in ys:
		_add_box(st, Vector3(0.0, y, z_back), Vector3(w * 0.98, beam_t * 0.9, beam_t * 0.9))

	# Full X-bracing diagonal steel struts across every rear truss bay
	for c in range(cols - 1):
		var x0: float = xs[c]
		var x1: float = xs[c + 1]
		for r in range(rows - 1):
			var y0: float = ys[r]
			var y1: float = ys[r + 1]
			_add_strut(st, Vector3(x0, y0, z_back), Vector3(x1, y1, z_back), beam_t * 0.55)
			_add_strut(st, Vector3(x1, y0, z_back), Vector3(x0, y1, z_back), beam_t * 0.55)

	# Rear angled A-frame rooftop support struts on outer & center columns
	var support_indices: Array[int] = [0, cols - 1]
	if cols >= 4:
		support_indices.append(cols / 2)
	var a_back_z: float = z_back - clampf(h * 0.24, 1.4, 3.6)
	for ci in support_indices:
		var sx: float = xs[ci]
		_add_strut(st, Vector3(sx, h * 0.68, z_back), Vector3(sx, -ft - 0.12, a_back_z), beam_t * 0.85)
		_add_strut(st, Vector3(sx, -ft - 0.08, z_back), Vector3(sx, -ft - 0.08, a_back_z), beam_t * 0.80)
		_add_box(st, Vector3(sx, -ft - 0.18, a_back_z), Vector3(beam_t * 2.6, 0.20, beam_t * 2.6))


static func _add_rear_truss_lod1(
	st: SurfaceTool,
	w: float,
	h: float,
	ft: float,
	housing_depth: float,
	truss_depth: float,
	beam_t: float
) -> void:
	var z_back: float = -housing_depth - truss_depth * 0.55
	var t: float = beam_t * 1.15
	# Twin outer vertical spines + center spine + top/bottom horizontal girders
	_add_box(st, Vector3(-w * 0.42, h * 0.5, z_back), Vector3(t, h + ft * 1.2, t))
	_add_box(st, Vector3(w * 0.42, h * 0.5, z_back), Vector3(t, h + ft * 1.2, t))
	_add_box(st, Vector3(0.0, h * 0.78, z_back), Vector3(w * 0.88, t, t))
	_add_box(st, Vector3(0.0, h * 0.22, z_back), Vector3(w * 0.88, t, t))
	# Single large X-brace silhouette
	_add_strut(st, Vector3(-w * 0.42, h * 0.22, z_back), Vector3(w * 0.42, h * 0.78, z_back), t * 0.7)
	_add_strut(st, Vector3(w * 0.42, h * 0.22, z_back), Vector3(-w * 0.42, h * 0.78, z_back), t * 0.7)


static func _add_catwalk_and_ladder(
	st: SurfaceTool,
	w: float,
	h: float,
	ft: float,
	housing_depth: float,
	truss_depth: float
) -> void:
	# Cantilevered front/bottom maintenance catwalk with deck, brackets, and safety railings
	var cat_w: float = w + ft * 1.2
	var cat_d: float = 0.92
	var cat_y: float = -ft - 0.14
	var cat_z: float = cat_d * 0.5 + 0.16

	# Grated walkway deck plate + toe-board
	_add_box(st, Vector3(0.0, cat_y, cat_z), Vector3(cat_w, 0.08, cat_d))
	_add_box(st, Vector3(0.0, cat_y + 0.12, cat_z + cat_d * 0.48), Vector3(cat_w, 0.16, 0.04))

	# Under-deck cantilever support brackets
	var num_posts: int = maxi(4, int(round(w / 2.2)) + 1)
	var rail_h: float = 1.05
	for i in range(num_posts):
		var px: float = lerpf(-cat_w * 0.48, cat_w * 0.48, float(i) / float(num_posts - 1))
		# Vertical handrail stanchion
		_add_box(st, Vector3(px, cat_y + rail_h * 0.5, cat_z + cat_d * 0.46), Vector3(0.055, rail_h, 0.055))
		# Diagonal cantilever bracket beneath catwalk
		_add_strut(
			st,
			Vector3(px, cat_y - 0.55, -0.10),
			Vector3(px, cat_y - 0.02, cat_z + cat_d * 0.42),
			0.075
		)

	# Top & mid horizontal safety rails
	_add_box(st, Vector3(0.0, cat_y + rail_h, cat_z + cat_d * 0.46), Vector3(cat_w, 0.055, 0.055))
	_add_box(st, Vector3(0.0, cat_y + rail_h * 0.52, cat_z + cat_d * 0.46), Vector3(cat_w, 0.045, 0.045))
	# Side end-cap rails
	for side in [-1.0, 1.0]:
		var ex: float = side * cat_w * 0.48
		_add_box(st, Vector3(ex, cat_y + rail_h, cat_z), Vector3(0.055, 0.055, cat_d))
		_add_box(st, Vector3(ex, cat_y + rail_h * 0.52, cat_z), Vector3(0.045, 0.045, cat_d))

	# Rear mid-height service catwalk for tall billboards (h >= 8.0m)
	if h >= 8.0:
		var mid_y: float = h * 0.48
		var mid_z: float = -housing_depth - truss_depth - 0.48
		_add_box(st, Vector3(0.0, mid_y, mid_z), Vector3(w * 0.92, 0.08, 0.78))
		_add_box(st, Vector3(0.0, mid_y + 0.95, mid_z - 0.36), Vector3(w * 0.92, 0.05, 0.05))
		_add_box(st, Vector3(0.0, mid_y + 0.48, mid_z - 0.36), Vector3(w * 0.92, 0.04, 0.04))
		for i in range(num_posts):
			var px: float = lerpf(-w * 0.44, w * 0.44, float(i) / float(num_posts - 1))
			_add_box(st, Vector3(px, mid_y + 0.48, mid_z - 0.36), Vector3(0.05, 0.96, 0.05))

	# Vertical maintenance access ladder mounted along right rear truss side
	var lad_x: float = w * 0.5 + ft * 0.35
	var lad_z: float = -housing_depth - truss_depth * 0.5
	var lad_w: float = 0.46
	_add_box(st, Vector3(lad_x, h * 0.5, lad_z - lad_w * 0.5), Vector3(0.055, h + ft, 0.055))
	_add_box(st, Vector3(lad_x, h * 0.5, lad_z + lad_w * 0.5), Vector3(0.055, h + ft, 0.055))
	var rungs: int = maxi(6, int(floor(h / 0.42)))
	for r in range(rungs):
		var ry: float = lerpf(0.2, h - 0.2, float(r) / float(maxi(1, rungs - 1)))
		_add_box(st, Vector3(lad_x, ry, lad_z), Vector3(0.04, 0.04, lad_w))


static func _add_corner_indicator_strips(st: SurfaceTool, w: float, h: float, ft: float) -> void:
	var arm_len: float = clampf(minf(w, h) * 0.14, 0.65, 1.85)
	var strip_t: float = clampf(ft * 0.24, 0.06, 0.12)
	var z_pos: float = 0.22
	var ox: float = w * 0.5 + ft * 0.56
	var oy_top: float = h + ft * 0.56
	var oy_bot: float = -ft * 0.56

	# 4 L-shaped glowing corner indicator light bars
	# Top-Left
	_add_box(st, Vector3(-ox + arm_len * 0.5, oy_top, z_pos), Vector3(arm_len, strip_t, strip_t))
	_add_box(st, Vector3(-ox, oy_top - arm_len * 0.5, z_pos), Vector3(strip_t, arm_len, strip_t))
	# Top-Right
	_add_box(st, Vector3(ox - arm_len * 0.5, oy_top, z_pos), Vector3(arm_len, strip_t, strip_t))
	_add_box(st, Vector3(ox, oy_top - arm_len * 0.5, z_pos), Vector3(strip_t, arm_len, strip_t))
	# Bottom-Left
	_add_box(st, Vector3(-ox + arm_len * 0.5, oy_bot, z_pos), Vector3(arm_len, strip_t, strip_t))
	_add_box(st, Vector3(-ox, oy_bot + arm_len * 0.5, z_pos), Vector3(strip_t, arm_len, strip_t))
	# Bottom-Right
	_add_box(st, Vector3(ox - arm_len * 0.5, oy_bot, z_pos), Vector3(arm_len, strip_t, strip_t))
	_add_box(st, Vector3(ox, oy_bot + arm_len * 0.5, z_pos), Vector3(strip_t, arm_len, strip_t))


static func _add_hood_floodlights(st: SurfaceTool, w: float, h: float, ft: float) -> void:
	var hood_proj: float = clampf(minf(w, h) * 0.11, 0.55, 1.35)
	var count: int = maxi(2, int(round(w / 3.8)))
	for i in range(count):
		var fx: float = lerpf(-w * 0.38, w * 0.38, float(i) / float(maxi(1, count - 1)))
		_add_box(st, Vector3(fx, h + ft - 0.04, hood_proj * 0.72), Vector3(0.46, 0.07, 0.14))


static func _add_aviation_beacons(st: SurfaceTool, w: float, h: float, ft: float, depth: float) -> void:
	var bx: float = w * 0.5 + ft * 0.65
	var by: float = h + ft + 0.42
	var bz: float = -depth * 0.35
	_add_box(st, Vector3(-bx, by, bz), Vector3(0.18, 0.24, 0.18))
	_add_box(st, Vector3(bx, by, bz), Vector3(0.18, 0.24, 0.18))


static func _add_strut(st: SurfaceTool, a: Vector3, b: Vector3, thickness: float) -> void:
	var diff: Vector3 = b - a
	var length: float = diff.length()
	if length < 0.001:
		return
	var dir: Vector3 = diff / length
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var y_axis: Vector3 = dir.cross(x_axis).normalized()
	var basis := Basis(x_axis, y_axis, dir)
	var mid: Vector3 = (a + b) * 0.5
	_add_box_xform(st, Transform3D(basis, mid), Vector3(thickness, thickness, length))


static func _add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	_add_box_xform(st, Transform3D(Basis.IDENTITY, center), size)


static func _add_box_xform(st: SurfaceTool, xf: Transform3D, size: Vector3) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5

	var corners: Array[Vector3] = [
		xf * Vector3(-hx, -hy, -hz), # 0
		xf * Vector3( hx, -hy, -hz), # 1
		xf * Vector3( hx,  hy, -hz), # 2
		xf * Vector3(-hx,  hy, -hz), # 3
		xf * Vector3(-hx, -hy,  hz), # 4
		xf * Vector3( hx, -hy,  hz), # 5
		xf * Vector3( hx,  hy,  hz), # 6
		xf * Vector3(-hx,  hy,  hz), # 7
	]

	# 6 faces (counter-clockwise outward winding)
	var faces: Array = [
		[4, 5, 6, 7], # +Z
		[1, 0, 3, 2], # -Z
		[5, 1, 2, 6], # +X
		[0, 4, 7, 3], # -X
		[7, 6, 2, 3], # +Y
		[0, 1, 5, 4], # -Y
	]
	var uvs: Array[Vector2] = [
		Vector2(0.0, 1.0),
		Vector2(1.0, 1.0),
		Vector2(1.0, 0.0),
		Vector2(0.0, 0.0),
	]

	for f in faces:
		var v0: Vector3 = corners[f[0]]
		var v1: Vector3 = corners[f[1]]
		var v2: Vector3 = corners[f[2]]
		var v3: Vector3 = corners[f[3]]
		# Triangle 1: 0, 1, 2
		st.set_uv(uvs[0]); st.add_vertex(v0)
		st.set_uv(uvs[1]); st.add_vertex(v1)
		st.set_uv(uvs[2]); st.add_vertex(v2)
		# Triangle 2: 0, 2, 3
		st.set_uv(uvs[0]); st.add_vertex(v0)
		st.set_uv(uvs[2]); st.add_vertex(v2)
		st.set_uv(uvs[3]); st.add_vertex(v3)


# ==============================================================================
# MATERIALS & TEXTURE LOADING
# ==============================================================================

static func _load_texture(filename: String) -> Texture2D:
	if _tex_cache.has(filename):
		return _tex_cache[filename] as Texture2D

	var res_path: String = ASSET_DIR + filename
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded: Resource = ResourceLoader.load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D

	# Fallback to direct PNG load if .import cache has not been generated yet
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.new()
			if img.load(abs_path) == OK:
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_tex_cache[filename] = tex
	return tex


static func _build_screen_material(spec: Dictionary, w: float, h: float, time_offset: float) -> ShaderMaterial:
	if _screen_shader == null:
		_screen_shader = load(SCREEN_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _screen_shader
	var alb_tex: Texture2D = _load_texture(spec["albedo"])
	var em_tex: Texture2D = _load_texture(spec["emission"])
	var nrm_tex: Texture2D = _load_texture("led_panel_normal.png")
	if alb_tex != null:
		mat.set_shader_parameter("albedo_tex", alb_tex)
	if em_tex != null:
		mat.set_shader_parameter("emission_tex", em_tex)
	if nrm_tex != null:
		mat.set_shader_parameter("led_normal_tex", nrm_tex)
	mat.set_shader_parameter("screen_size_m", Vector2(w, h))
	mat.set_shader_parameter("glitch_intensity", spec["glitch"])
	mat.set_shader_parameter("emission_energy", spec["energy"])
	mat.set_shader_parameter("time_offset", time_offset)
	return mat


static func _get_metal_material(dark_variant: bool) -> ShaderMaterial:
	if _metal_shader == null:
		_metal_shader = load(METAL_SHADER_PATH) as Shader

	if not dark_variant and _metal_mat != null:
		return _metal_mat
	if dark_variant and _dark_metal_mat != null:
		return _dark_metal_mat

	var mat := ShaderMaterial.new()
	mat.shader = _metal_shader
	var alb: Texture2D = _load_texture("truss_metal_albedo.png")
	var nrm: Texture2D = _load_texture("truss_metal_normal.png")
	if alb != null:
		mat.set_shader_parameter("metal_albedo_tex", alb)
	if nrm != null:
		mat.set_shader_parameter("metal_normal_tex", nrm)

	if dark_variant:
		mat.set_shader_parameter("base_tint", Color(0.56, 0.60, 0.68))
		mat.set_shader_parameter("roughness_base", 0.48)
		mat.set_shader_parameter("uv_scale", 0.85)
		_dark_metal_mat = mat
	else:
		mat.set_shader_parameter("base_tint", Color(0.78, 0.82, 0.88))
		mat.set_shader_parameter("roughness_base", 0.38)
		mat.set_shader_parameter("uv_scale", 0.60)
		_metal_mat = mat
	return mat


static func _make_emissive_material(col: Color, energy: float) -> ShaderMaterial:
	return CityMat.get_neon_strip(col, energy, "flow")


static func _get_floodlight_material() -> ShaderMaterial:
	if _flood_mat == null:
		_flood_mat = CityMat.get_neon_strip(Color(0.85, 0.94, 1.0), 4.2, "static", "bb_floodlight")
	return _flood_mat


static func _get_beacon_material() -> ShaderMaterial:
	if _beacon_mat == null:
		_beacon_mat = CityMat.get_neon_strip(Color(1.0, 0.12, 0.10), 5.5, "glitch", "bb_beacon")
	return _beacon_mat
