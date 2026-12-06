extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## Far traffic driven by MultiMesh.  ~220 cars over 4 loops, 60 Hz updates.
## One MultiMesh per vehicle type (2 surfaces each) keeps draw calls tiny.
## Instances are scaled by 1/U so the metre-authored meshes match world units.

const U := 1.0 / 0.547
const PlaceholderScript := preload("res://rooftop_parkour/src/traffic/traffic_placeholder.gd")

const KINDS := ["sedan", "luxury", "truck", "police"]
const KIND_PATTERN := [
	"sedan", "sedan", "luxury", "sedan", "police", "truck",
	"luxury", "sedan", "police", "luxury",
]

var _groups: Array = []
var _entries := {}          # kind -> Array[Dictionary]
var _mm := {}               # kind -> MultiMesh
var _mmi := {}              # kind -> MultiMeshInstance3D
var _mm_arr: Array = []
var _mm_rid: Array = []
var _k_buf: Array = []      # kind_idx -> PackedFloat32Array (16 floats/instance: 12 xf + 4 custom_data)
var _k_lut_idx: Array = []  # kind_idx -> PackedInt32Array (route LUT index per car)
var _lut_px: Array = []     # route_idx -> PackedFloat32Array
var _lut_py: Array = []
var _lut_pz: Array = []
var _lut_rx: Array = []
var _lut_rz: Array = []
var _lut_max_i := PackedInt32Array()
const _LUT_STEP_M := 4.0
const _LUT_INV_STEP := 0.25
var _k_len: Array = []      # kind_idx -> PackedFloat32Array
var _k_s: Array = []        # kind_idx -> PackedFloat32Array
var _k_spd: Array = []      # kind_idx -> PackedFloat32Array
var _k_lane: Array = []     # kind_idx -> PackedFloat32Array
var _k_y: Array = []        # kind_idx -> PackedFloat32Array
var _k_phase: Array = []    # kind_idx -> PackedFloat32Array
var _k_bob: Array = []      # kind_idx -> PackedFloat32Array
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _built := false
var _native_amb: RefCounted = null


func setup(route_defs: Array, seed_value := 7123) -> void:
	if _built:
		return
	_built = true
	_rng.seed = seed_value
	var meshes := {}
	for kind in KINDS:
		# Distant ambient traffic is a light layer (1-3km away); crisp crossed neon quads
		# preserve 100% of all 197 distant cars while cutting 51k cylinder/box tris to 3.1k.
		meshes[kind] = _build_ambient_streak_mesh(kind)
		_entries[kind] = []

	_groups = route_defs
	var kind_counts := {}
	for kind in KINDS:
		kind_counts[kind] = 0

	var all := []
	var serial := 0
	for gi in range(route_defs.size()):
		var def: Dictionary = route_defs[gi]
		var path = def["path"]
		var count := int(def.get("count", 0))
		var lanes: Array = def.get("lanes", [0.0])
		var base_y := float(def.get("y", 0.0))
		var base_speed := float(def.get("speed", 18.0))
		for i in range(count):
			var kind: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
			serial += 1
			var lane := float(lanes[(serial + gi) % lanes.size()])
			var spd := base_speed * _rng.randf_range(0.80, 1.22)
			var entry := {
				"kind": kind,
				"path": path,
				"length": path.total_length,
				"s": _rng.randf_range(0.0, path.total_length),
				"speed": spd,
				"lane": lane + _rng.randf_range(-1.6, 1.6),
				"y": base_y + _rng.randf_range(-1.2, 1.2),
				"phase": _rng.randf_range(0.0, TAU),
				"bob": _rng.randf_range(0.4, 1.5),
			}
			all.append(entry)
			kind_counts[kind] += 1

	# Create one MultiMesh per type.
	for kind in KINDS:
		if kind_counts[kind] <= 0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.instance_count = kind_counts[kind]
		mm.mesh = meshes[kind]
		mm.custom_aabb = AABB(Vector3(-2600, 0, 1600) * U, Vector3(5400, 900, 3800) * U)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Ambient_" + kind
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_mm[kind] = mm
		_mmi[kind] = mmi

	# Pre-bake 4m spline LUTs per route so _advance_kind_soa does zero spline sampling or sqrt.
	var route_lut_map := {}
	_lut_px.clear(); _lut_py.clear(); _lut_pz.clear(); _lut_rx.clear(); _lut_rz.clear()
	var lut_max_list: Array[int] = []
	for gi in range(route_defs.size()):
		var path = route_defs[gi]["path"]
		var pid: int = path.get_instance_id()
		if route_lut_map.has(pid):
			continue
		var ridx := _lut_px.size()
		route_lut_map[pid] = ridx
		var plen := float(path.total_length)
		var samples := maxi(int(ceil(plen * _LUT_INV_STEP)) + 1, 2)
		var lpx := PackedFloat32Array(); lpx.resize(samples)
		var lpy := PackedFloat32Array(); lpy.resize(samples)
		var lpz := PackedFloat32Array(); lpz.resize(samples)
		var lrx := PackedFloat32Array(); lrx.resize(samples)
		var lrz := PackedFloat32Array(); lrz.resize(samples)
		for si in samples:
			var sm := minf(float(si) * _LUT_STEP_M, plen)
			path.sample_fast(sm)
			var pos: Vector3 = path.samp_pos
			var tan: Vector3 = path.samp_tan
			var rx := -tan.z
			var rz := tan.x
			var rl2 := rx * rx + rz * rz
			if rl2 < 1e-6:
				rx = 1.0; rz = 0.0
			else:
				var rinv := 1.0 / sqrt(rl2)
				rx *= rinv; rz *= rinv
			lpx[si] = pos.x * U
			lpy[si] = pos.y * U
			lpz[si] = pos.z * U
			lrx[si] = rx
			lrz[si] = rz
		_lut_px.append(lpx); _lut_py.append(lpy); _lut_pz.append(lpz)
		_lut_rx.append(lrx); _lut_rz.append(lrz)
		lut_max_list.append(samples - 2)
	_lut_max_i = PackedInt32Array(lut_max_list)

	# Assign instances & build flat SoA arrays + MultiMesh buffer for smooth 60 Hz updates.
	var cursor := {}
	for kind in KINDS:
		cursor[kind] = 0
	for entry in all:
		var kind: String = entry["kind"]
		if not _mm.has(kind):
			continue
		var i: int = cursor[kind]
		cursor[kind] = i + 1
		entry["idx"] = i
		entry["rand_a"] = _rng.randf()
		_entries[kind].append(entry)
	_mm_arr.resize(KINDS.size())
	_mm_rid.resize(KINDS.size())
	_k_buf.resize(KINDS.size())
	_k_lut_idx.resize(KINDS.size())
	_k_len.resize(KINDS.size())
	_k_s.resize(KINDS.size())
	_k_spd.resize(KINDS.size())
	_k_lane.resize(KINDS.size())
	_k_y.resize(KINDS.size())
	_k_phase.resize(KINDS.size())
	_k_bob.resize(KINDS.size())
	for ki in KINDS.size():
		var kind: String = KINDS[ki]
		var mm_k: MultiMesh = _mm.get(kind, null)
		_mm_arr[ki] = mm_k
		_mm_rid[ki] = mm_k.get_rid() if mm_k != null else RID()
		var arr: Array = _entries.get(kind, [])
		var cnt := arr.size()
		var buf := PackedFloat32Array(); buf.resize(cnt * 16)
		var lidx_arr := PackedInt32Array(); lidx_arr.resize(cnt)
		var l_arr := PackedFloat32Array(); l_arr.resize(cnt)
		var s_arr := PackedFloat32Array(); s_arr.resize(cnt)
		var sp_arr := PackedFloat32Array(); sp_arr.resize(cnt)
		var la_arr := PackedFloat32Array(); la_arr.resize(cnt)
		var y_arr := PackedFloat32Array(); y_arr.resize(cnt)
		var ph_arr := PackedFloat32Array(); ph_arr.resize(cnt)
		var bo_arr := PackedFloat32Array(); bo_arr.resize(cnt)
		for i in cnt:
			var e: Dictionary = arr[i]
			lidx_arr[i] = int(route_lut_map[e["path"].get_instance_id()])
			l_arr[i] = float(e["length"])
			s_arr[i] = float(e["s"])
			sp_arr[i] = float(e["speed"])
			la_arr[i] = float(e["lane"]) * U
			y_arr[i] = float(e["y"]) * U
			ph_arr[i] = float(e["phase"])
			bo_arr[i] = float(e["bob"]) * U
			var b := i * 16
			buf[b + 4] = 0.0; buf[b + 5] = U; buf[b + 6] = 0.0
			buf[b + 12] = 1.0; buf[b + 13] = 1.0; buf[b + 14] = 1.0; buf[b + 15] = float(e["rand_a"])
		_k_buf[ki] = buf
		_k_lut_idx[ki] = lidx_arr
		_k_len[ki] = l_arr
		_k_s[ki] = s_arr
		_k_spd[ki] = sp_arr
		_k_lane[ki] = la_arr
		_k_y[ki] = y_arr
		_k_phase[ki] = ph_arr
		_k_bob[ki] = bo_arr
	_init_native_ambient()
	_advance(0.0, true)


func _init_native_ambient() -> void:
	_native_amb = TurnNativeBridge.new_instance()
	if _native_amb == null:
		return
	var n_luts := _lut_px.size()
	var lut_sizes := PackedInt32Array()
	lut_sizes.resize(n_luts)
	var total_pts := 0
	for r in n_luts:
		var sz: int = (_lut_px[r] as PackedFloat32Array).size()
		lut_sizes[r] = sz
		total_pts += sz
	var lut_flat := PackedFloat32Array()
	lut_flat.resize(total_pts * 5)
	var loff := 0
	for r in n_luts:
		var pxa: PackedFloat32Array = _lut_px[r]
		var pya: PackedFloat32Array = _lut_py[r]
		var pza: PackedFloat32Array = _lut_pz[r]
		var rxa: PackedFloat32Array = _lut_rx[r]
		var rza: PackedFloat32Array = _lut_rz[r]
		for i in pxa.size():
			lut_flat[loff + 0] = pxa[i]
			lut_flat[loff + 1] = pya[i]
			lut_flat[loff + 2] = pza[i]
			lut_flat[loff + 3] = rxa[i]
			lut_flat[loff + 4] = rza[i]
			loff += 5
	var kind_counts := PackedInt32Array()
	kind_counts.resize(KINDS.size())
	var total_cars := 0
	for ki in KINDS.size():
		var cnt: int = (_k_lut_idx[ki] as PackedInt32Array).size()
		kind_counts[ki] = cnt
		total_cars += cnt
	var car_flat := PackedFloat32Array()
	car_flat.resize(total_cars * 9)
	var coff := 0
	for ki in KINDS.size():
		var arr: Array = _entries.get(KINDS[ki], [])
		var lidx_a: PackedInt32Array = _k_lut_idx[ki]
		var la: PackedFloat32Array = _k_len[ki]
		var sa: PackedFloat32Array = _k_s[ki]
		var spa: PackedFloat32Array = _k_spd[ki]
		var lna: PackedFloat32Array = _k_lane[ki]
		var ya: PackedFloat32Array = _k_y[ki]
		var pha: PackedFloat32Array = _k_phase[ki]
		var boa: PackedFloat32Array = _k_bob[ki]
		for i in lidx_a.size():
			var e: Dictionary = arr[i]
			car_flat[coff + 0] = float(lidx_a[i])
			car_flat[coff + 1] = la[i]
			car_flat[coff + 2] = sa[i]
			car_flat[coff + 3] = spa[i]
			car_flat[coff + 4] = lna[i]
			car_flat[coff + 5] = ya[i]
			car_flat[coff + 6] = pha[i]
			car_flat[coff + 7] = boa[i]
			car_flat[coff + 8] = float(e.get("rand_a", 0.5))
			coff += 9
	_native_amb.ambient_init(lut_sizes, lut_flat, kind_counts, car_flat)


func _process(dt: float) -> void:
	if not _built or not visible:
		return
	_time += dt
	if _native_amb != null:
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp != null else null
		var planes := TurnNativeBridge.get_frustum_planes(cam) if cam != null else PackedFloat32Array()
		var vis_counts: PackedInt32Array = _native_amb.ambient_step(dt, _time, _LUT_INV_STEP, planes.size() == 24, planes)
		for ki in vis_counts.size():
			var mm: MultiMesh = _mm_arr[ki]
			if mm == null:
				continue
			var vc := vis_counts[ki]
			mm.visible_instance_count = vc
			if vc > 0:
				RenderingServer.multimesh_set_buffer(_mm_rid[ki], _native_amb.ambient_get_buf(ki))
		return
	for ki in KINDS.size():
		_advance_kind_soa(ki, dt)


func _advance(step: float, _initial: bool) -> void:
	for ki in KINDS.size():
		_advance_kind_soa(ki, step)


func _advance_kind_soa(ki: int, step: float) -> void:
	var mm: MultiMesh = _mm_arr[ki]
	if mm == null:
		return
	var buf: PackedFloat32Array = _k_buf[ki]
	var lidx_arr: PackedInt32Array = _k_lut_idx[ki]
	var lens: PackedFloat32Array = _k_len[ki]
	var s_arr: PackedFloat32Array = _k_s[ki]
	var spds: PackedFloat32Array = _k_spd[ki]
	var lanes: PackedFloat32Array = _k_lane[ki]
	var ys: PackedFloat32Array = _k_y[ki]
	var phases: PackedFloat32Array = _k_phase[ki]
	var bobs: PackedFloat32Array = _k_bob[ki]
	var lut_px := _lut_px
	var lut_py := _lut_py
	var lut_pz := _lut_pz
	var lut_rx := _lut_rx
	var lut_rz := _lut_rz
	var lut_max := _lut_max_i
	var t_bob := _time * 1.3
	var n := lidx_arr.size()
	for i in n:
		var length := lens[i]
		if length <= 0.01:
			continue
		var s := fposmod(s_arr[i] + spds[i] * step, length)
		s_arr[i] = s
		var ridx := lidx_arr[i]
		var d := s * _LUT_INV_STEP
		var i0 := mini(int(d), lut_max[ridx])
		var f := d - float(i0)
		var lpx: PackedFloat32Array = lut_px[ridx]
		var lpy: PackedFloat32Array = lut_py[ridx]
		var lpz: PackedFloat32Array = lut_pz[ridx]
		var lrx: PackedFloat32Array = lut_rx[ridx]
		var lrz: PackedFloat32Array = lut_rz[ridx]
		var rx := lrx[i0] + (lrx[i0 + 1] - lrx[i0]) * f
		var rz := lrz[i0] + (lrz[i0 + 1] - lrz[i0]) * f
		var lane_u := lanes[i]
		var ox := lpx[i0] + (lpx[i0 + 1] - lpx[i0]) * f + rx * lane_u
		var oy := lpy[i0] + (lpy[i0 + 1] - lpy[i0]) * f + ys[i] + sin(t_bob + phases[i]) * bobs[i]
		var oz := lpz[i0] + (lpz[i0 + 1] - lpz[i0]) * f + rz * lane_u
		var rxu := rx * U
		var rzu := rz * U
		var b := i * 16
		buf[b + 0] = rxu; buf[b + 1] = 0.0; buf[b + 2] = -rzu; buf[b + 3] = ox
		buf[b + 7] = oy
		buf[b + 8] = rzu; buf[b + 9] = 0.0; buf[b + 10] = rxu; buf[b + 11] = oz
	RenderingServer.multimesh_set_buffer(_mm_rid[ki], buf)


const AMBIENT_GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;
uniform vec3 glow_color : source_color = vec3(1.0, 0.42, 0.12);
varying float v_var;
void vertex() { v_var = 0.78 + 0.44 * INSTANCE_CUSTOM.a; }
void fragment() { ALBEDO = glow_color * (COLOR.rgb * v_var); }
"""
static var _amb_glow_sh: Shader = null

static func _add_quad(st: SurfaceTool, c: Vector3, u_ax: Vector3, v_ax: Vector3, col: Color) -> void:
	st.set_color(col)
	var p0 := c - u_ax - v_ax
	var p1 := c + u_ax - v_ax
	var p2 := c + u_ax + v_ax
	var p3 := c - u_ax + v_ax
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)

static func _build_ambient_streak_mesh(kind: String) -> ArrayMesh:
	if _amb_glow_sh == null:
		_amb_glow_sh = Shader.new()
		_amb_glow_sh.code = AMBIENT_GLOW_SHADER
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side_len := 3.8
	var half_w := 1.45
	var hz := 2.95
	var y_bar := -0.72
	if kind == "truck":
		side_len = 5.8; half_w = 4.1; hz = 7.9; y_bar = -0.95
	elif kind == "police":
		side_len = 4.9; half_w = 3.9; hz = 6.4; y_bar = -0.82
		_add_quad(st, Vector3(0.0, 0.06, -5.2), Vector3(2.4, 0.0, 0.0), Vector3(0.0, 0.22, 0.18), Color(1.6, 1.6, 1.9, 1.0))
	elif kind == "luxury":
		side_len = 2.4; half_w = 1.25; hz = 2.75; y_bar = -0.68
	for sx in [-1.0, 1.0]:
		_add_quad(st, Vector3(sx * half_w, y_bar, 0.0), Vector3(0.0, 0.16, 0.0), Vector3(0.0, 0.0, side_len), Color(1.35, 1.35, 1.35, 1.0))
		_add_quad(st, Vector3(sx * half_w, y_bar, 0.0), Vector3(0.16, 0.0, 0.0), Vector3(0.0, 0.0, side_len), Color(1.15, 1.15, 1.15, 1.0))
	_add_quad(st, Vector3(0.0, y_bar, -hz), Vector3(half_w * 0.85, 0.0, 0.0), Vector3(0.0, 0.20, 0.0), Color(1.6, 1.5, 1.3, 1.0))
	_add_quad(st, Vector3(0.0, y_bar, hz), Vector3(half_w * 0.85, 0.0, 0.0), Vector3(0.0, 0.20, 0.0), Color(1.5, 0.55, 0.45, 1.0))
	_add_quad(st, Vector3(0.0, y_bar - 0.45, 0.0), Vector3(half_w * 0.72, 0.0, 0.0), Vector3(0.0, 0.0, side_len * 0.65), Color(0.95, 0.95, 1.0, 1.0))
	var out := st.commit()
	var gmat := ShaderMaterial.new()
	gmat.shader = _amb_glow_sh
	var gc := Color(1.0, 0.42, 0.12)
	if kind == "police":
		gc = Color(0.18, 0.48, 1.0)
	elif kind == "luxury":
		gc = Color(0.55, 0.78, 1.0)
	gmat.set_shader_parameter("glow_color", gc)
	out.surface_set_material(0, gmat)
	return out


func get_instance_count() -> int:
	var n := 0
	for kind in _mm:
		n += _mm[kind].instance_count
	return n
