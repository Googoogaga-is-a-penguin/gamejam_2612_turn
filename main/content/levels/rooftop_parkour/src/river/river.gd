extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## River / boats / reflections module for the rooftop level.
##
## Fixed runtime path: res://levels/rooftop_parkour/river/river_root.tscn
## Public API: setup(ctx: Dictionary) -> void, on_phase(phase: String) -> void
##
## Content, all in METRES (baked to world units by river_mesh.gd):
##   · water plane 4 km x 1 km at y=-8, split into 8x2 chunks with hi/lo LOD
##   · near quay (C building side) with riverwalk, rails, pipes, drains, pontoons
##   · far quay (upper-city side) with piers, cranes, sheds, billboards, lit arcade
##   · peninsula + west headland + suspension bridge closing the long view
##   · 8 procedural boats with wakes, lamps and slow drift
##   · planar reflection via a mirrored low-res SubViewport camera
##
## No WorldEnvironment is created here: sky/rain/fog belong to the fx module.

const U := 1.0 / 0.547
const MB := preload("res://rooftop_parkour/src/river/river_mesh.gd")
const Build := preload("res://rooftop_parkour/src/river/river_build.gd")
const Boats := preload("res://rooftop_parkour/src/river/river_boats.gd")
const Mirror := preload("res://rooftop_parkour/src/river/river_mirror.gd")
const Ticker := preload("res://rooftop_parkour/src/river/river_ticker.gd")

const WATER_SHADER := preload("res://rooftop_parkour/src/river/gfx/water.gdshader")
const SURFACE_SHADER := preload("res://rooftop_parkour/src/river/gfx/surface.gdshader")
const FOAM_SHADER := preload("res://rooftop_parkour/src/river/gfx/foam.gdshader")
const WAKE_SHADER := preload("res://rooftop_parkour/src/river/gfx/wake.gdshader")
const GLOW_SHADER := preload("res://rooftop_parkour/src/river/gfx/glow.gdshader")
const GLOW_BATCH_SHADER := preload("res://rooftop_parkour/src/river/gfx/glow_batch.gdshader")
const MIRROR_SHADER := preload("res://rooftop_parkour/src/river/gfx/mirror.gdshader")
const BED_SHADER := preload("res://rooftop_parkour/src/river/gfx/bed.gdshader")

const RIVER_X0 := -2000.0
const RIVER_X1 := 2000.0
const RIVER_Z0 := 2000.0
const RIVER_Z1 := 3000.0
const WATER_Y := -8.0
const CHUNK := 500.0
const REFLECT_LAYER := 1  # bit 2: water/foam, excluded from the reflection camera
const RIVER_AABB_MIN := Vector3((RIVER_X0 - 40.0) * U, (WATER_Y - 10.0) * U, (RIVER_Z0 - 40.0) * U)
const RIVER_AABB_MAX := Vector3((RIVER_X1 + 40.0) * U, (WATER_Y + 10.0) * U, (RIVER_Z1 + 40.0) * U)

@export var reflection_enabled := true
@export var reflection_scale := 0.42
@export var reflection_every_n_frames := 1
@export var wave_scale := 1.0
@export var rain_amount := 0.85
@export var flow_speed := 0.6

var _built := false
var _ctx: Dictionary = {}
var _static_root: Node3D
var _lights_root: Node3D
var _water_root: Node3D
var _boats_root: Node3D
var _boat_light_root: Node3D

var _mat_water: ShaderMaterial
var _mat_surface: ShaderMaterial
var _mat_foam: ShaderMaterial
var _mat_wake: ShaderMaterial
var _mat_glow: ShaderMaterial
var _mat_glow_batch: ShaderMaterial
var _mat_mirror: ShaderMaterial
var _mat_bed: ShaderMaterial

var _shore_tex: ImageTexture
var _water_chunks: Array = []
var _boats: Array = []

var _sv: SubViewport
var _refl_cam: Camera3D
var _refl_frame := 0
var _last_cam_xf := Transform3D()
var _cam_valid := false
var _refl_warmup_ticks := 2
var _river_hidden := false
var _lod_timer := 0.0
var _time := 0.0
var _stats := {}
var _debug_log := false
var _debug_t := 0.0
var _ticker: Node = null
var _debug_save := false
var _debug_save_t := 0.0
var _debug_save_n := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# standalone/preview convenience: build after a frame if the level never calls setup
	if not has_meta(&"async_managed"):
		_auto_setup.call_deferred()


func _auto_setup() -> void:
	await get_tree().process_frame
	if not _built:
		setup({})


# ================================================================== public

func setup(ctx: Dictionary) -> void:
	_ctx = ctx if ctx != null else {}
	if _built:
		return
	_built = true
	_hide_arena_river_placeholders()
	_build_materials()
	_build_shore_field()
	_build_water()
	_build_shore_geometry()
	_build_mirror_mass()
	_build_boats()
	_build_reflection()
	_finalize_setup()


func setup_async(ctx: Dictionary, _loading: Node = null) -> void:
	_ctx = ctx if ctx != null else {}
	if _built:
		return
	_built = true
	var tree := get_tree()
	_hide_arena_river_placeholders()
	_build_materials()
	if tree != null:
		await tree.process_frame
	_build_shore_field()
	if tree != null:
		await tree.process_frame
	_build_water()
	if tree != null:
		await tree.process_frame
	_build_shore_geometry()
	if tree != null:
		await tree.process_frame
	_build_mirror_mass()
	if tree != null:
		await tree.process_frame
	_build_boats()
	if tree != null:
		await tree.process_frame
	_build_reflection()
	_finalize_setup()


func _finalize_setup() -> void:
	_apply_weather()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--river-debug="):
			set_water_debug(float(a.trim_prefix("--river-debug=")))
		if a == "--river-debug-log":
			_debug_log = true
		if a == "--river-debug-save":
			_debug_save = true
		if a == "--river-mirror-debug":
			_mat_mirror.set_shader_parameter("debug_flat", 1.0)
	_dump_water_debug()
	_make_ticker()
	print("[river] built: %d water chunks, %d boats, debug=%s, %s" % [
		_water_chunks.size(), _boats.size(), str(_debug_log), str(_stats)])


func on_phase(_phase: String) -> void:
	pass


## The arena ships a flat PlaceholderRiver plane (and two quay walls) so the level
## can boot before this module exists. They are explicitly meant to be replaced.
func _hide_arena_river_placeholders() -> void:
	var arena = _ctx.get("arena")
	var root: Node = null
	if arena is Dictionary:
		root = arena.get("node")
	if root == null:
		return
	var hidden := 0
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var aabb: AABB = mi.global_transform * mi.mesh.get_aabb()
		if aabb.position.z < 3006.0 * U and aabb.end.z > 1994.0 * U:
			mi.visible = false
			hidden += 1
	for n in get_tree().get_nodes_in_group("rooftop_placeholder"):
		var mi2 := n as MeshInstance3D
		if mi2 != null and String(mi2.name).contains("River"):
			mi2.visible = false
			hidden += 1
	print("[river] hid %d arena river placeholder meshes" % hidden)


func _make_ticker() -> void:
	if _ticker != null or not is_inside_tree():
		return
	_ticker = Ticker.new()
	_ticker.name = "RiverTicker%d" % get_instance_id()
	_ticker.set("target", self)
	get_tree().root.add_child.call_deferred(_ticker)


func _exit_tree() -> void:
	if is_instance_valid(_ticker):
		_ticker.queue_free()
		_ticker = null


func _dump_water_debug() -> void:
	if not _debug_save:
		return
	print("[river-debug] water debug=", str(_mat_water.get_shader_parameter("debug_mode")),
		" shader=", _mat_water.shader.resource_path)
	for c in _water_chunks:
		if String(c["node"].name) != "Water_4_1":
			continue
		var mi: MeshInstance3D = c["hi"]
		var ab: AABB = mi.global_transform * mi.mesh.get_aabb()
		print("[river-debug] water4_1 aabb=%s vis=%s layer=%d mat=%s" % [
			str(ab), str(mi.is_visible_in_tree()), mi.layers,
			String(mi.material_override.resource_path) if mi.material_override is Material else "?"])
	print("[river-debug] huge meshes (x>1500m, z>300m):")
	var n := 0
	for mi in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree():
			continue
		var aabb: AABB = m.global_transform * m.mesh.get_aabb()
		var sx := (aabb.end.x - aabb.position.x) / U
		var sz := (aabb.end.z - aabb.position.z) / U
		if sx < 1500.0 or sz < 300.0:
			continue
		n += 1
		var sh := "none"
		var mm: Material = m.material_override
		if mm == null:
			mm = m.get_surface_override_material(0)
		if mm is ShaderMaterial:
			sh = String((mm as ShaderMaterial).shader.resource_path).get_file()
		elif mm != null:
			sh = mm.get_class()
		print("  %s X=%.0f..%.0f Y=%.1f..%.1f Z=%.0f..%.0f sh=%s" % [
			String(m.get_path()).substr(0, 72), aabb.position.x / U, aabb.end.x / U,
			aabb.position.y / U, aabb.end.y / U,
			aabb.position.z / U, aabb.end.z / U, sh])
	print("[river-debug] huge=", n)


func set_water_debug(v: float) -> void:
	if _mat_water != null:
		_mat_water.set_shader_parameter("debug_mode", v)


# ================================================================== materials

func _build_materials() -> void:
	_mat_surface = ShaderMaterial.new()
	_mat_surface.shader = SURFACE_SHADER
	_mat_surface.set_shader_parameter("night", 1.0)
	_mat_surface.set_shader_parameter("wetness", 0.92)
	_mat_surface.set_shader_parameter("rain", rain_amount)
	_mat_surface.set_shader_parameter("metres_per_unit", 0.547)
	_mat_surface.set_shader_parameter("water_y_m", WATER_Y)
	_mat_surface.set_shader_parameter("horizon_col", Color(0.05, 0.065, 0.095))

	_mat_water = ShaderMaterial.new()
	_mat_water.shader = WATER_SHADER
	_mat_water.render_priority = 0
	_mat_water.set_shader_parameter("wave_scale", wave_scale)
	_mat_water.set_shader_parameter("rain_amount", rain_amount)
	_mat_water.set_shader_parameter("flow_speed", flow_speed)
	_mat_water.set_shader_parameter("metres_per_unit", 0.547)
	_mat_water.set_shader_parameter("reflection_strength", 1.15)
	_mat_water.set_shader_parameter("reflection_blur", 0.75)
	_mat_water.set_shader_parameter("planar_mix", 1.0 if reflection_enabled else 0.0)

	_mat_foam = ShaderMaterial.new()
	_mat_foam.shader = FOAM_SHADER
	_mat_foam.render_priority = -4
	_mat_foam.set_shader_parameter("metres_per_unit", 0.547)
	_mat_foam.set_shader_parameter("foam_energy", 0.62)

	_mat_wake = ShaderMaterial.new()
	_mat_wake.shader = WAKE_SHADER
	_mat_wake.render_priority = -3

	_mat_glow = ShaderMaterial.new()
	_mat_glow.shader = GLOW_SHADER
	_mat_glow.render_priority = -2

	_mat_glow_batch = ShaderMaterial.new()
	_mat_glow_batch.shader = GLOW_BATCH_SHADER
	_mat_glow_batch.render_priority = -2

	_mat_mirror = ShaderMaterial.new()
	_mat_mirror.shader = MIRROR_SHADER
	_mat_mirror.set_shader_parameter("energy", 0.95)
	_mat_mirror.set_shader_parameter("metres_per_unit", 0.547)
	_mat_mirror.render_priority = 0

	_mat_bed = ShaderMaterial.new()
	_mat_bed.shader = BED_SHADER

	_static_root = Node3D.new()
	_static_root.name = "Static"
	add_child(_static_root)
	_water_root = Node3D.new()
	_water_root.name = "Water"
	add_child(_water_root)
	_boats_root = Node3D.new()
	_boats_root.name = "Boats"
	add_child(_boats_root)


func _apply_weather() -> void:
	# allow a global weather driver to dim the river without owning the environment
	_mat_surface.set_shader_parameter("wetness", 0.92)
	_mat_surface.set_shader_parameter("rain", rain_amount)


# ================================================================== shore field

func _build_shore_field() -> void:
	var w := 512
	var h := 128
	var n_px := w * h
	var dist2 := PackedFloat32Array()
	dist2.resize(n_px)
	dist2.fill(64.0 * 64.0)
	var segs := Build.shore_segments()
	var px_per_m := float(w) / (RIVER_X1 - RIVER_X0)
	var py_per_m := float(h) / (RIVER_Z1 - RIVER_Z0)
	var inv_px := 1.0 / px_per_m
	var inv_py := 1.0 / py_per_m
	for seg in segs:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var ax := a.x
		var ay := a.y
		var abx := b.x - ax
		var aby := b.y - ay
		var l2 := abx * abx + aby * aby
		var inv_l2 := (1.0 / l2) if l2 >= 1e-6 else 0.0
		var x0 := maxi(int(floor((minf(ax, b.x) - RIVER_X0) * px_per_m)) - 6, 0)
		var x1 := mini(int(ceil((maxf(ax, b.x) - RIVER_X0) * px_per_m)) + 6, w - 1)
		var y0 := maxi(int(floor((minf(ay, b.y) - RIVER_Z0) * py_per_m)) - 6, 0)
		var y1 := mini(int(ceil((maxf(ay, b.y) - RIVER_Z0) * py_per_m)) + 6, h - 1)
		for py in range(y0, y1 + 1):
			var wz := RIVER_Z0 + (float(py) + 0.5) * inv_py
			var dy0 := wz - ay
			var row := py * w
			for px in range(x0, x1 + 1):
				var wx := RIVER_X0 + (float(px) + 0.5) * inv_px
				var dx0 := wx - ax
				var t := clampf((dx0 * abx + dy0 * aby) * inv_l2, 0.0, 1.0)
				var ex := dx0 - abx * t
				var ey := dy0 - aby * t
				var d2 := ex * ex + ey * ey
				var idx := row + px
				if d2 < dist2[idx]:
					dist2[idx] = d2
	var bytes := PackedByteArray()
	bytes.resize(n_px)
	var scale_b := 255.0 / 64.0
	for i in n_px:
		var d2 := dist2[i]
		bytes[i] = 255 if d2 >= 4096.0 else mini(255, int(round(sqrt(d2) * scale_b)))
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	img.generate_mipmaps()
	_shore_tex = ImageTexture.create_from_image(img)
	_mat_water.set_shader_parameter("shore_tex", _shore_tex)
	_mat_foam.set_shader_parameter("shore_tex", _shore_tex)
	_stats["shore_texture"] = "%dx%d" % [w, h]


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ================================================================== water

func _build_water() -> void:
	var nx := int(round((RIVER_X1 - RIVER_X0) / CHUNK))
	var nz := int(round((RIVER_Z1 - RIVER_Z0) / CHUNK))
	for iz in nz:
		for ix in nx:
			var x0 := RIVER_X0 + ix * CHUNK
			var z0 := RIVER_Z0 + iz * CHUNK
			var holder := Node3D.new()
			holder.position = Vector3(x0, WATER_Y, z0) * U
			holder.name = "Water_%d_%d" % [ix, iz]
			_water_root.add_child(holder)
			var hi := _grid_mesh(CHUNK, CHUNK, 10)
			var lo := _grid_mesh(CHUNK, CHUNK, 2)
			var mi_hi := MeshInstance3D.new()
			mi_hi.mesh = hi
			mi_hi.material_override = _mat_water
			mi_hi.layers = 1 << REFLECT_LAYER
			mi_hi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi_hi.name = "Hi"
			holder.add_child(mi_hi)
			var mi_lo := MeshInstance3D.new()
			mi_lo.mesh = lo
			mi_lo.material_override = _mat_water
			mi_lo.layers = 1 << REFLECT_LAYER
			mi_lo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi_lo.name = "Lo"
			mi_lo.visible = false
			holder.add_child(mi_lo)
			_water_chunks.append({"node": holder, "hi": mi_hi, "lo": mi_lo,
				"center": Vector3(x0 + CHUNK * 0.5, WATER_Y, z0 + CHUNK * 0.5)})
	_stats["water_chunks"] = _water_chunks.size()


func _grid_mesh(w_m: float, h_m: float, cells: int) -> ArrayMesh:
	var mb = MB.new()
	mb.reset_xf()
	mb.setm(MB.MAT_CONCRETE, Color(1, 1, 1), 0.5)
	for j in cells:
		for i in cells:
			var x0 := w_m * float(i) / cells
			var x1 := w_m * float(i + 1) / cells
			var z0 := h_m * float(j) / cells
			var z1 := h_m * float(j + 1) / cells
			mb.quad(Vector3(x0, 0, z0), Vector3(x0, 0, z1),
				Vector3(x1, 0, z1), Vector3(x1, 0, z0))
	return mb.commit(_mat_water, false).mesh


# ================================================================== shore

func _build_shore_geometry() -> void:
	var glow_parent := Node3D.new()
	glow_parent.name = "Glows"
	glow_parent.set_meta(&"glow_batch", [])
	_static_root.add_child(glow_parent)
	var lights := Node3D.new()
	lights.name = "Lights"
	_static_root.add_child(lights)
	_lights_root = lights

	var near_mb = MB.new()
	var far_mb = MB.new()
	var shore_mb = MB.new()
	near_mb.reset_xf()
	far_mb.reset_xf()
	shore_mb.reset_xf()

	Build.build_near(near_mb, glow_parent, lights, _mat_glow)
	Build.build_far(far_mb, glow_parent, lights, _mat_glow)
	Build.build_peninsula(near_mb, glow_parent, _mat_glow)
	Build.build_bridge(far_mb, glow_parent, _mat_glow)
	_stats["static_glows"] = Build.commit_glow_batch(glow_parent, _mat_glow_batch)

	var near_mi: MeshInstance3D = near_mb.commit(_mat_surface, false)
	near_mi.name = "NearBank"
	near_mi.layers = 1
	if TurnNativeBridge.is_llvmpipe():
		TurnStaticBatch.split_band_xz(near_mi, 800.0 * U, 0.45)
	_static_root.add_child(near_mi)
	var far_mi: MeshInstance3D = far_mb.commit(_mat_surface, false)
	far_mi.name = "FarBank"
	far_mi.layers = 1
	if TurnNativeBridge.is_llvmpipe():
		TurnStaticBatch.split_band_xz(far_mi, 800.0 * U, 0.85)
	_static_root.add_child(far_mi)

	_build_foam_ribbon(shore_mb)
	var foam_mi: MeshInstance3D = shore_mb.commit(_mat_foam, false)
	foam_mi.name = "ShoreFoam"
	foam_mi.layers = 1 << REFLECT_LAYER
	foam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_static_root.add_child(foam_mi)

	_stats["near_bank_tris"] = near_mb.tri_count()
	_stats["far_bank_tris"] = far_mb.tri_count()
	_stats["foam_tris"] = shore_mb.tri_count()


func _build_foam_ribbon(mb) -> void:
	var segs := Build.shore_segments()
	mb.setm(MB.MAT_RUBBER, Color(1, 1, 1), 0.5)
	for seg in segs:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var d := b - a
		if d.length() < 0.5:
			continue
		var n := Vector2(d.y, -d.x).normalized()
		# pick the side that is water
		var mid := (a + b) * 0.5
		var test := mid + n * 6.0
		if not _is_water(test.x, test.y):
			n = -n
		var inner := 1.2
		var outer := 8.0
		var ay := WATER_Y + 0.03
		mb.quad(Vector3(a.x - n.x * inner, ay, a.y - n.y * inner),
			Vector3(a.x + n.x * outer, ay, a.y + n.y * outer),
			Vector3(b.x + n.x * outer, ay, b.y + n.y * outer),
			Vector3(b.x - n.x * inner, ay, b.y - n.y * inner))


func _is_water(x: float, z: float) -> bool:
	if z <= Build.near_z(x) or z >= Build.far_z(x):
		return false
	var poly := Build.peninsula_poly()
	if Geometry2D.is_point_in_polygon(Vector2(x, z), poly):
		return false
	return true


# ================================================================== mirror lights

func _build_mirror_mass() -> void:
	var proxies := Mirror.build_proxies(_mat_mirror)
	proxies.visible = not reflection_enabled
	_static_root.add_child(proxies)
	var bed := Mirror.build_bed(_mat_bed)
	bed.layers = 1 << REFLECT_LAYER
	_static_root.add_child(bed)
	_stats["mirror_tris"] = int(proxies.get_meta("tris", 0))
	var ab: AABB = proxies.global_transform * proxies.mesh.get_aabb()
	print("[river] mirror proxies vis=%s layer=%d aabb=%s mat=%s" % [
		str(proxies.is_visible_in_tree()), proxies.layers, str(ab), str(_mat_mirror)])


# ================================================================== boats

func _build_boats() -> void:
	var specs := [
		{"name": "Patrol_01", "kind": "patrol", "length": 11.5, "beam": 3.6, "draft": 1.0,
			"freeboard": 1.05, "color": Color(0.26, 0.32, 0.38), "accent": Color(0.2, 0.75, 1.0),
			"seed": 0.21, "x": -180.0, "z": 2152.0, "speed": 3.4, "dir": 1, "phase": 0.2,
			"halos": [[0.0, 9.0, 2.4, -5.4, Color(0.25, 0.75, 1.0)]]},
		{"name": "Cargo_02", "kind": "barge", "length": 24.0, "beam": 6.2, "draft": 1.4,
			"freeboard": 1.3, "color": Color(0.40, 0.30, 0.18), "accent": Color(1.0, 0.55, 0.2),
			"seed": 0.57, "x": 620.0, "z": 2330.0, "speed": 1.15, "dir": -1, "phase": 1.7,
			"halos": [[0.0, 10.0, 3.2, 4.0, Color(1.0, 0.55, 0.2)]]},
		{"name": "Junk_03", "kind": "junk", "length": 14.0, "beam": 4.2, "draft": 1.1,
			"freeboard": 1.15, "color": Color(0.46, 0.32, 0.20), "accent": Color(1.0, 0.3, 0.55),
			"seed": 0.83, "x": -720.0, "z": 2280.0, "speed": 1.7, "dir": 1, "phase": 3.1,
			"halos": [[0.0, 12.0, 3.4, -3.4, Color(1.0, 0.35, 0.22)]]},
		{"name": "Speed_04", "kind": "speedboat", "length": 7.6, "beam": 2.6, "draft": 0.65,
			"freeboard": 0.9, "color": Color(0.42, 0.46, 0.52), "accent": Color(1.0, 0.2, 0.7),
			"seed": 0.11, "x": 300.0, "z": 2210.0, "speed": 5.2, "dir": -1, "phase": 4.5,
			"halos": [[0.0, 8.0, 1.6, 3.4, Color(1.0, 0.25, 0.8)]]},
		{"name": "Tug_05", "kind": "tug", "length": 12.0, "beam": 4.4, "draft": 1.2,
			"freeboard": 1.2, "color": Color(0.34, 0.36, 0.30), "accent": Color(1.0, 0.6, 0.18),
			"seed": 0.42, "x": -1150.0, "z": 2470.0, "speed": 2.1, "dir": 1, "phase": 5.6,
			"halos": [[0.0, 10.0, 3.6, 2.4, Color(1.0, 0.65, 0.25)]]},
		{"name": "Sampan_06", "kind": "sampan", "length": 5.4, "beam": 1.9, "draft": 0.5,
			"freeboard": 0.7, "color": Color(0.38, 0.28, 0.18), "accent": Color(1.0, 0.55, 0.2),
			"seed": 0.68, "x": 120.0, "z": 2180.0, "speed": 0.85, "dir": -1, "phase": 2.2,
			"halos": [[0.0, 7.0, 1.5, -1.6, Color(1.0, 0.55, 0.2)]]},
		{"name": "Patrol_07", "kind": "patrol", "length": 10.2, "beam": 3.3, "draft": 0.9,
			"freeboard": 1.0, "color": Color(0.28, 0.33, 0.40), "accent": Color(1.0, 0.25, 0.3),
			"seed": 0.92, "x": 1300.0, "z": 2560.0, "speed": 3.8, "dir": -1, "phase": 6.4,
			"halos": [[0.0, 9.0, 2.4, -5.0, Color(1.0, 0.22, 0.25)]]},
		{"name": "Hover_08", "kind": "hoverferry", "length": 18.0, "beam": 5.4, "draft": 0.4,
			"freeboard": 1.5, "color": Color(0.28, 0.34, 0.40), "accent": Color(0.2, 1.0, 0.85),
			"seed": 0.33, "x": -1550.0, "z": 2380.0, "speed": 4.4, "dir": 1, "phase": 7.2,
			"hover": true, "halos": [[0.0, 14.0, 2.8, -6.0, Color(0.2, 1.0, 0.9)]]},
		# moored craft right below the C waterfront: readable foreground scale
		{"name": "Moored_Junk", "kind": "junk", "length": 11.0, "beam": 3.6, "draft": 0.9,
			"freeboard": 1.0, "color": Color(0.19, 0.13, 0.10), "accent": Color(1.0, 0.32, 0.5),
			"seed": 0.47, "x": -118.0, "z": 2034.0, "speed": 0.0, "dir": 1, "phase": 1.3,
			"static": true, "yaw": 1.45,
			"halos": [[0.0, 9.0, 3.0, -2.8, Color(1.0, 0.35, 0.2)]]},
		{"name": "Moored_Skiff", "kind": "skiff", "length": 8.4, "beam": 2.8, "draft": 0.7,
			"freeboard": 0.9, "color": Color(0.40, 0.46, 0.50), "accent": Color(0.2, 0.85, 1.0),
			"seed": 0.74, "x": 152.0, "z": 2038.0, "speed": 0.0, "dir": 1, "phase": 4.1,
			"static": true, "yaw": -1.38,
			"halos": [[0.0, 7.0, 2.0, -3.8, Color(0.3, 0.8, 1.0)]]},
	]
	for spec in specs:
		var node := Boats.build(spec, _mat_surface, _mat_glow, _mat_wake)
		_boats_root.add_child(node)
		var hull: MeshInstance3D = node.get_node_or_null("Bob/Hull")
		if hull != null and hull.mesh != null:
			_stats["boat_tris"] = int(_stats.get("boat_tris", 0)) + _mesh_tris(hull.mesh)
		_boats.append({"node": node, "bob": node.get_node_or_null("Bob"), "spec": spec, "x": float(spec["x"]),
			"z": float(spec["z"]), "speed": float(spec["speed"]),
			"dir": float(spec["dir"]), "phase": float(spec["phase"])})
	_stats["boats"] = _boats.size()
	_stats["boat_tris_estimate"] = 0


func _mesh_tris(mesh: Mesh) -> int:
	var t := 0
	for si in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(si)
		if arr.is_empty():
			continue
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null:
			t += (idx as PackedInt32Array).size() / 3
		elif arr[Mesh.ARRAY_VERTEX] != null:
			t += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t


# ================================================================== reflection

func _build_reflection() -> void:
	if not reflection_enabled or TurnNativeBridge.is_llvmpipe():
		if _mat_water != null:
			_mat_water.set_shader_parameter("planar_mix", 0.0)
		return
	var init_size := Vector2i(640, 360)
	var root_vp := get_viewport()
	if root_vp != null:
		var vp_sz := root_vp.get_visible_rect().size
		if vp_sz.x >= 8.0 and vp_sz.y >= 8.0:
			init_size = Vector2i(maxi(320, int(vp_sz.x * reflection_scale)),
				maxi(180, int(vp_sz.y * reflection_scale)))
	_sv = SubViewport.new()
	_sv.name = "ReflectionViewport"
	_sv.size = init_size
	_sv.transparent_bg = false
	_sv.use_hdr_2d = false
	_sv.scaling_3d_scale = 1.0
	_sv.msaa_3d = Viewport.MSAA_DISABLED
	_sv.positional_shadow_atlas_size = 0
	_sv.use_occlusion_culling = false
	# Trigger one warmup render during loading so Vulkan allocates the exact-size framebuffer
	# and compiles 1x-MSAA reflection pipelines behind the loading screen (no cold river_wave stall).
	_sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_sv)
	_refl_cam = Camera3D.new()
	_refl_cam.name = "ReflectionCamera"
	_refl_cam.fov = 70.0
	_refl_cam.near = 0.5
	_refl_cam.far = 12000.0
	_refl_cam.cull_mask = 0xFFFFF & ~(1 << REFLECT_LAYER)
	_refl_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_sv.add_child(_refl_cam)
	_refl_cam.look_at_from_position(Vector3(0.0, -140.0, 3600.0), Vector3(0.0, 100.0, 6500.0), Vector3.UP)
	_refl_cam.current = true
	_mat_water.set_shader_parameter("reflection_tex", _sv.get_texture())
	_mat_water.set_shader_parameter("planar_mix", 1.0)
	_stats["reflection"] = "planar subviewport %s" % str(_sv.size)


func _active_camera() -> Camera3D:
	var vp := get_viewport()
	if vp != null:
		var c := vp.get_camera_3d()
		if c != null:
			return c
	var ctx_cam = _ctx.get("cam")
	if ctx_cam != null:
		var inner = ctx_cam.get("camera")
		if inner is Camera3D:
			return inner
	return null


func _is_river_in_frustum(cam: Camera3D) -> bool:
	if not cam.is_inside_tree():
		return true
	var planes := cam.get_frustum()
	for pl in planes:
		var n := pl.normal
		var n_vert := Vector3(
			RIVER_AABB_MIN.x if n.x >= 0.0 else RIVER_AABB_MAX.x,
			RIVER_AABB_MIN.y if n.y >= 0.0 else RIVER_AABB_MAX.y,
			RIVER_AABB_MIN.z if n.z >= 0.0 else RIVER_AABB_MAX.z)
		if pl.distance_to(n_vert) > 0.0:
			return false
	return true


func _update_reflection(_delta: float) -> void:
	if _sv == null or _refl_cam == null:
		return
	if _refl_warmup_ticks > 0:
		_refl_warmup_ticks -= 1
		return
	var cam := _active_camera()
	if cam == null:
		return
	var xf := cam.global_transform
	var cp_m := xf.origin / U
	var fwd := -xf.basis.z
	if cp_m.z < 1925.0 or cp_m.z > 3095.0 or cp_m.y > 165.0 \
			or (cp_m.z > 3045.0 and fwd.z > -0.25) \
			or not _is_river_in_frustum(cam):
		_cam_valid = false
		if _sv.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			_sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x < 8.0 or vp_size.y < 8.0:
		return
	var moved := not _cam_valid or _last_cam_xf.origin.distance_to(xf.origin) > 0.05 \
		or _last_cam_xf.basis.z.dot(xf.basis.z) < 0.99995
	var interval := maxi(2, reflection_every_n_frames)
	var still_interval := maxi(6, interval * 3)
	_refl_frame += 1
	var due := ((_refl_frame % interval) == 0) if moved else ((_refl_frame % still_interval) == 0)
	if _cam_valid and not due:
		return
	var target := Vector2i(maxi(320, int(vp_size.x * reflection_scale)),
		maxi(180, int(vp_size.y * reflection_scale)))
	if _sv.size != target:
		_sv.size = target
	_last_cam_xf = xf
	_cam_valid = true
	var wy := WATER_Y * U
	var origin := xf.origin
	origin.y = 2.0 * wy - origin.y
	var bx := Vector3(xf.basis.x.x, -xf.basis.x.y, xf.basis.x.z).normalized()
	var bz := Vector3(xf.basis.z.x, -xf.basis.z.y, xf.basis.z.z).normalized()
	var by := bz.cross(bx).normalized()
	bx = by.cross(bz).normalized()
	_refl_cam.global_transform = Transform3D(Basis(bx, by, bz), origin)
	_refl_cam.fov = cam.fov
	_refl_cam.near = maxf(cam.near, 0.5)
	_refl_cam.far = minf(cam.far, 12000.0)
	_refl_cam.keep_aspect = cam.keep_aspect
	_sv.render_target_update_mode = SubViewport.UPDATE_ONCE


# ================================================================== per-frame

func tick(delta: float) -> void:
	if not _built:
		return
	_time += delta
	var acam := _active_camera()
	if acam != null and (acam.cull_mask & (1 << REFLECT_LAYER)) == 0:
		acam.cull_mask = acam.cull_mask | (1 << REFLECT_LAYER)
	var cam_z_m := (acam.global_position.z / U) if acam != null else 0.0
	if not _river_hidden and cam_z_m > 3100.0:
		_river_hidden = true
		if _water_root != null:
			_water_root.visible = false
		if _boats_root != null:
			_boats_root.visible = false
		if _static_root != null:
			_static_root.visible = false
		if _sv != null and _sv.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			_sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_cam_valid = false
	elif _river_hidden and cam_z_m < 3060.0:
		_river_hidden = false
		if _water_root != null:
			_water_root.visible = true
		if _boats_root != null:
			_boats_root.visible = true
		if _static_root != null:
			_static_root.visible = true
	if _river_hidden:
		return
	var before_roof_c := acam != null and cam_z_m < 1925.0
	if TurnNativeBridge.is_llvmpipe():
		var show_riv := not (acam != null and cam_z_m < 1916.0)
		if _water_root != null and _water_root.visible != show_riv:
			_water_root.visible = show_riv
		if _boats_root != null and _boats_root.visible != show_riv:
			_boats_root.visible = show_riv
		if _static_root != null and _static_root.visible != show_riv:
			_static_root.visible = show_riv
		if not show_riv:
			return
	if _lights_root != null:
		var want_lights := (not before_roof_c) and (not TurnNativeBridge.is_llvmpipe())
		if _lights_root.visible != want_lights:
			_lights_root.visible = want_lights
	if not before_roof_c:
		_animate_boats(_time)
	_update_reflection(delta)
	if _debug_log:
		_debug_t += delta
		if _debug_t > 2.0 and _refl_frame < 400:
			_debug_t = 0.0
			var ac := _active_camera()
			print("[river] t=%.1f active=%s reflpos=%s frames=%d tex=%s" % [
				_time, str(ac.global_position) if ac != null else "null",
				str(_refl_cam.global_position) if _refl_cam != null else "null",
				_refl_frame, str(_sv.size) if _sv != null else "null"])
	if _debug_save and _sv != null:
		_debug_save_t += delta
		if _debug_save_t > 3.0 and _debug_save_n < 6:
			_debug_save_t = 0.0
			_debug_save_n += 1
			var img := _sv.get_texture().get_image()
			if img != null:
				img.save_png("/tmp/opencode/rooftop/renders/river/_integ_refl_%d.png" % _debug_save_n)
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_lod_timer = 0.25
		_update_lod()


func _animate_boats(t: float) -> void:
	for b in _boats:
		var spec: Dictionary = b["spec"]
		var is_static: bool = bool(spec.get("static", false))
		var x: float = float(b["x"]) + (0.0 if is_static else float(b["speed"]) * float(b["dir"]) * t)
		if not is_static:
			x = fposmod(x - (-1950.0), 3900.0) - 1950.0
		var z: float = float(b["z"]) + sin(t * 0.055 + b["phase"]) * (0.7 if is_static else 9.0)
		var bob := sin(t * 0.85 + b["phase"]) * (0.07 if is_static else 0.14)
		var node: Node3D = b["node"]
		node.position = Vector3(x, WATER_Y + 0.06 + bob, z) * U
		var yaw: float = float(spec.get("yaw", -PI * 0.5 * float(b["dir"])))
		if not is_static:
			yaw += sin(t * 0.07 + b["phase"]) * 0.04
		node.rotation.y = yaw
		var child: Node3D = b["bob"]
		if child != null:
			child.rotation.z = sin(t * 0.7 + b["phase"]) * 0.018
			child.rotation.x = sin(t * 0.52 + b["phase"] * 1.3) * 0.012


func _update_lod() -> void:
	var cam := _active_camera()
	if cam == null:
		return
	var cp := cam.global_position / U
	for c in _water_chunks:
		var center: Vector3 = c["center"]
		var d := Vector2(cp.x - center.x, cp.z - center.z).length()
		var hi: bool = d < 900.0
		(c["hi"] as MeshInstance3D).visible = hi
		(c["lo"] as MeshInstance3D).visible = not hi
