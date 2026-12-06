extends Node3D
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## Continuous, always-jumpable traffic field over the lower-city river.
##
## Every car is a real platform (deck top / prev+curr transform / carry maths)
## and every vehicle family is represented.  Rendering is batched into one
## MultiMesh per kind plus one additive head/tail light MultiMesh.
##
## The field is packed by physical car length, not a uniform truck pitch, so
## varying types still keep >50% top-view density.  Speeds are per-car; a
## simple car-following rule keeps gaps valid while relative spacing changes.

const U := 1.0 / 0.547
const INV_U := 0.547
const TrafficPath := preload("res://rooftop_parkour/src/traffic/traffic_path.gd")
const FlowCar := preload("res://rooftop_parkour/src/traffic/traffic_flow_car.gd")
const VehicleFactory := preload("res://rooftop_parkour/src/vehicles/vehicle_factory.gd")
const CityLots := preload("res://rooftop_parkour/src/city/city_lots.gd")

const VEHICLE_SCENES := {
	"truck": "res://rooftop_parkour/src/vehicles/truck/truck.tscn",
	"sedan": "res://rooftop_parkour/src/vehicles/sedan/sedan.tscn",
	"luxury": "res://rooftop_parkour/src/vehicles/luxury/luxury.tscn",
}
const FACTORY_KINDS := ["cargo_truck", "sedan_normal", "sedan_luxury"]
const KINDS := ["truck", "sedan", "luxury", "cargo_truck", "sedan_normal", "sedan_luxury"]
const KIND_PATTERN := [
	"truck", "sedan", "luxury", "cargo_truck", "sedan_normal", "sedan_luxury",
	"cargo_truck", "sedan_normal", "truck", "sedan_luxury", "sedan", "luxury",
]

const FEEDER_POINTS := [
	Vector3(-820, 62, 2016), Vector3(-550, 62, 2016), Vector3(-300, 62, 2016),
	Vector3(-100, 62, 2016), Vector3(100, 62, 2016), Vector3(300, 62, 2016),
	Vector3(560, 62.6, 2025), Vector3(660, 63.4, 2100), Vector3(700, 64, 2250),
	Vector3(720, 64, 2500), Vector3(765, 64, 2750), Vector3(805, 64, 2960),
	Vector3(805, 64, 3075), Vector3(765, 64, 3140), Vector3(650, 64, 3150),
]

const LOOP_POINTS := [
	Vector3(650, 64, 3150), Vector3(560, 64, 3205), Vector3(470, 64, 3235),
	Vector3(382, 64, 3260), Vector3(378, 64, 3315), Vector3(412, 64, 3395),
	Vector3(450, 64, 3500), Vector3(440, 64, 3750), Vector3(420, 64, 4000),
	Vector3(300, 64, 4180), Vector3(150, 64, 4300), Vector3(-50, 64, 4325),
	Vector3(-250, 64, 4330), Vector3(-400, 64, 4230), Vector3(-480, 64, 4100),
	Vector3(-470, 64, 3850), Vector3(-450, 64, 3600), Vector3(-420, 64, 3420),
	Vector3(-388, 64, 3288), Vector3(-500, 64, 3240), Vector3(-600, 64, 3202),
	Vector3(-665, 64, 3168), Vector3(-694, 64, 3136), Vector3(-682, 64, 3108),
	Vector3(-635, 64, 3105), Vector3(-500, 64, 3105), Vector3(-300, 64, 3105),
	Vector3(0, 64, 3105), Vector3(300, 64, 3105), Vector3(500, 64, 3105),
	Vector3(645, 64, 3105), Vector3(692, 64, 3110), Vector3(716, 64, 3128),
	Vector3(696, 64, 3148),
]

const LANES := [
	{"lat": -20.0, "y_off": -2.6, "dir": 1.0, "speed": 30.0, "near": false, "feeder": 30, "loop": 46},
	{"lat": -10.0, "y_off":  2.4, "dir": 1.0, "speed": 32.0, "near": true,  "feeder": 34, "loop": 52},
	{"lat":   0.0, "y_off": -0.4, "dir": 1.0, "speed": 34.0, "near": true,  "feeder": 36, "loop": 56},
	{"lat":  10.0, "y_off":  2.8, "dir": 1.0, "speed": 32.0, "near": true,  "feeder": 34, "loop": 52},
	{"lat":  20.0, "y_off": -2.2, "dir": 1.0, "speed": 30.0, "near": false, "feeder": 30, "loop": 46},
]
const BASE_Y := 62.0
const MIN_GAP_M := 4.5
const CAR_PLAYER_HEADROOM_M := 4.0  # Strict +1 player height clearance above every car deck (matches traffic.gd & traffic_planner_3d.gd)

const LIGHT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
varying vec3 c;
void vertex() { c = INSTANCE_CUSTOM.rgb; }
void fragment() { ALBEDO = c * 3.2; }
"""

const FAR_BODY_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
varying vec3 paint_c;
varying float v_ny;
void vertex() { paint_c = INSTANCE_CUSTOM.rgb; v_ny = NORMAL.y; }
void fragment() {
	vec3 base = mix(paint_c * 0.72, COLOR.rgb * 0.65, COLOR.a);
	ALBEDO = base * (0.38 + 0.45 * max(v_ny, 0.0));
}
"""

var cars: Array = []
var _cars_t: Array[FlowCar] = []
var _feeder_lanes: Array = []
var _loop_lanes: Array = []
var _target_feeder_counts: Array = []
var _feeder_path: RefCounted = null
var _loop_path: RefCounted = null
var _loop_handoff_s := 0.0
const _DODGE_CANDS := [
	Vector2(4.2, 0.0), Vector2(-4.2, 0.0),
	Vector2(0.0, 9.6), Vector2(0.0, 11.4), Vector2(0.0, 13.4),
	Vector2(0.0, -9.6),
	Vector2(3.2, 9.6), Vector2(-3.2, 9.6),
	Vector2(3.6, 11.4), Vector2(-3.6, 11.4),
	Vector2(4.2, 13.4), Vector2(-4.2, 13.4),
	Vector2(3.2, -9.6), Vector2(-3.2, -9.6),
]
var _player_car = null
var _built := false
var _time := 0.0
var _mm := {}
var _mmi := {}
var _mm_near := {}
var _mm_far := {}
var _mm_near_arr: Array = []
var _mm_far_arr: Array = []
var _mm_near_cnt := PackedInt32Array()
var _mm_far_cnt := PackedInt32Array()
var _car_kind_idx := PackedInt32Array()
var _car_paint_custom: Array = []
var _car_light_cols: Array = []
var _far_body_mat: ShaderMaterial = null
var _cursor := {}
var _meshes_near := {}
var _meshes_far := {}
var _light_mm: MultiMesh
var _light_mmi: MultiMeshInstance3D
var _light_mat: ShaderMaterial
var _light_local_xfs: Array = [] # 4 precomputed local Transform3Ds per car
var _step_tick := 0
var _collision_count := 0
var _main_max_accel_mps2 := 0.0

# Pre-baked 1m path lookup tables + exact curve/hairpin pinch masks.
const _PATH_STEP_M := 1.0
var _f_pos := PackedVector3Array()
var _f_tan := PackedVector3Array()
var _f_curv := PackedFloat32Array()
var _f_min_c70 := PackedFloat32Array()
var _f_max_c70 := PackedFloat32Array()
var _f_pinch := PackedByteArray()
var _f_merge := PackedByteArray()
var _f_len := 0.0
var _f_count := 0
var _l_pos := PackedVector3Array()
var _l_tan := PackedVector3Array()
var _l_curv := PackedFloat32Array()
var _l_min_c70 := PackedFloat32Array()
var _l_max_c70 := PackedFloat32Array()
var _l_pinch := PackedByteArray()
var _l_merge := PackedByteArray()
var _l_len := 0.0
var _l_count := 0
var _samp_pt := Vector3.ZERO
var _samp_tan := Vector3(1, 0, 0)

# Static building / landmark / Building-C obstacle grid along corridors.
var _obs_cx := PackedFloat32Array()
var _obs_cz := PackedFloat32Array()
var _obs_hx := PackedFloat32Array()
var _obs_hz := PackedFloat32Array()
var _obs_y0 := PackedFloat32Array()
var _obs_y1 := PackedFloat32Array()
var _obs_grid := {}
const _OBS_CELL_M := 40.0

# Flat SoA car state & zero-allocation linked-list spatial hash (all 416 cars, 100% 60 Hz).
const _HASH_SIZE := 2048
const _HASH_MASK := 2047
var _car_px := PackedFloat32Array()
var _car_py := PackedFloat32Array()
var _car_pz := PackedFloat32Array()
var _car_rxx := PackedFloat32Array()
var _car_rxz := PackedFloat32Array()
var _car_rzx := PackedFloat32Array()
var _car_rzz := PackedFloat32Array()
var _car_hx := PackedFloat32Array()
var _car_hz := PackedFloat32Array()
var _car_hy := PackedFloat32Array()
var _car_rad := PackedFloat32Array()
var _car_h := PackedInt32Array()
var _car_cx := PackedInt32Array()
var _car_cz := PackedInt32Array()
var _car_is_loop := PackedByteArray()
var _car_lane := PackedInt32Array()
var _car_in_pinch := PackedByteArray()
var _car_in_merge := PackedByteArray()
var _car_is_dodging := PackedByteArray()
var _car_close_ahead := PackedByteArray()
var _car_special := PackedByteArray()
var _cell_has_special := PackedByteArray()
var _car_s := PackedFloat32Array()
var _car_spd := PackedFloat32Array()
var _car_des_spd := PackedFloat32Array()
var _car_lat := PackedFloat32Array()
var _car_yoff := PackedFloat32Array()
var _car_dir := PackedFloat32Array()
var _car_bob_ph := PackedFloat32Array()
var _car_lane_off := PackedFloat32Array()
var _car_lane_off_t := PackedFloat32Array()
var _car_teleported := PackedByteArray()
var _car_visible := PackedByteArray()
var _lane_ids_buf := PackedInt32Array()
var _pa_x := PackedFloat32Array()
var _pa_y := PackedFloat32Array()
var _pa_z := PackedFloat32Array()
var _pa_rxx := PackedFloat32Array()
var _pa_rxz := PackedFloat32Array()
var _pa_rzx := PackedFloat32Array()
var _pa_rzz := PackedFloat32Array()
var _pa_pinch := PackedByteArray()
# Precomputed base & neighbor future poses for zero-redundant-spline _DODGE_CANDS search.
var _ba_pt_x := PackedFloat32Array()
var _ba_pt_y := PackedFloat32Array()
var _ba_pt_z := PackedFloat32Array()
var _ba_rx_x := PackedFloat32Array()
var _ba_rx_z := PackedFloat32Array()
var _ba_rz_x := PackedFloat32Array()
var _ba_rz_z := PackedFloat32Array()
var _nb_t_x := PackedFloat32Array()
var _nb_t_y := PackedFloat32Array()
var _nb_t_z := PackedFloat32Array()
var _nb_t_rxx := PackedFloat32Array()
var _nb_t_rxz := PackedFloat32Array()
var _nb_t_rzx := PackedFloat32Array()
var _nb_t_rzz := PackedFloat32Array()
var _nb_hx := PackedFloat32Array()
var _nb_hz := PackedFloat32Array()
var _nb_hy := PackedFloat32Array()
# Per-frame lazy future-pose cache at [_FUT_T0, _FUT_T1, _FUT_T2] so neighbor splines are sampled at most ONCE/frame.
const _FUT_T0 := 0.45
const _FUT_T1 := 1.05
const _FUT_T2 := 1.80
var _fut_stamp := PackedInt32Array()
var _fut_px := PackedFloat32Array()
var _fut_py := PackedFloat32Array()
var _fut_pz := PackedFloat32Array()
var _fut_rxx := PackedFloat32Array()
var _fut_rxz := PackedFloat32Array()
var _fut_rzx := PackedFloat32Array()
var _fut_rzz := PackedFloat32Array()
var _hash_head := PackedInt32Array()
var _hash_next := PackedInt32Array()
var _nbr_buf := PackedInt32Array()
var _yield_buf := PackedInt32Array()
var _follow_scales := PackedFloat32Array()
var _follow_min_scales := PackedFloat32Array()
var _hash_valid := false
# External non-flow cars (_escorts, _target_car, _target_wave, etc.) injected each frame.
var _ext_n := 0
var _ext_px := PackedFloat32Array()
var _ext_py := PackedFloat32Array()
var _ext_pz := PackedFloat32Array()
var _ext_vx := PackedFloat32Array()
var _ext_vy := PackedFloat32Array()
var _ext_vz := PackedFloat32Array()
var _ext_rxx := PackedFloat32Array()
var _ext_rxz := PackedFloat32Array()
var _ext_rzx := PackedFloat32Array()
var _ext_rzz := PackedFloat32Array()
var _ext_hx := PackedFloat32Array()
var _ext_hz := PackedFloat32Array()
var _ext_hy := PackedFloat32Array()
# Precomputed light bar local geometry per car (eliminates 4x Transform3D*Transform3D/car).
var _light_f_sx := PackedFloat32Array()
var _light_r_sx := PackedFloat32Array()
var _light_s_sz := PackedFloat32Array()
var _light_f_lz := PackedFloat32Array()
var _light_r_lz := PackedFloat32Array()
var _light_s_lx := PackedFloat32Array()
var _car_scaled_xf: Array[Transform3D] = []
var _native_flow: RefCounted = null
var _ext_flat := PackedFloat32Array()
var _mm_near_rid: Array[RID] = []
var _mm_far_rid: Array[RID] = []
var _light_mm_rid: RID = RID()
const _SCALE_U_XF := Transform3D(Basis(Vector3(U, 0, 0), Vector3(0, U, 0), Vector3(0, 0, U)), Vector3.ZERO)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"film_traffic")


func build() -> void:
	if _built:
		return
	_built = true
	_build_paths_and_clear()
	_build_meshes()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var serial := 0
	for lane_i in LANES.size():
		serial = _build_lane(lane_i, serial, rng)
	_finalize_flow_build()


func build_async() -> void:
	if _built:
		return
	_built = true
	var tree := get_tree()
	_build_paths_and_clear()
	for kind in KINDS:
		_build_mesh_kind(kind)
		if tree != null:
			await tree.process_frame
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	var serial := 0
	for lane_i in LANES.size():
		serial = _build_lane(lane_i, serial, rng)
		if tree != null:
			await tree.process_frame
	_finalize_flow_build()


func _build_paths_and_clear() -> void:
	_feeder_path = TrafficPath.new()
	_feeder_path.setup(FEEDER_POINTS, false, 2.5)
	_loop_path = TrafficPath.new()
	_loop_path.setup(LOOP_POINTS, true, 2.5)
	_loop_handoff_s = float(_loop_path.closest_s(FEEDER_POINTS[FEEDER_POINTS.size() - 1]))
	_feeder_lanes.clear()
	_loop_lanes.clear()
	_target_feeder_counts.clear()
	_bake_path_tables()
	_build_static_obstacle_grid()


func _bake_path_tables() -> void:
	for is_loop in [false, true]:
		var path: RefCounted = _loop_path if is_loop else _feeder_path
		var total_len: float = float(path.total_length)
		var count: int = maxi(2, int(ceil(total_len / _PATH_STEP_M)) + 1)
		var pos_arr := PackedVector3Array()
		var tan_arr := PackedVector3Array()
		var curv_arr := PackedFloat32Array()
		var min_c_arr := PackedFloat32Array()
		var max_c_arr := PackedFloat32Array()
		pos_arr.resize(count)
		tan_arr.resize(count)
		curv_arr.resize(count)
		min_c_arr.resize(count)
		max_c_arr.resize(count)
		for k in count:
			var s_m := minf(float(k) * _PATH_STEP_M, total_len)
			var sm: Dictionary = path.sample_at(s_m)
			pos_arr[k] = sm["pos"]
			tan_arr[k] = sm["tangent"]
			curv_arr[k] = float(sm["curvature"])
		if is_loop:
			pos_arr[count - 1] = pos_arr[0]
			tan_arr[count - 1] = tan_arr[0]
			curv_arr[count - 1] = curv_arr[0]
		var look_steps := int(ceil(70.0 / _PATH_STEP_M))
		var wrap_n := count - 1
		for k in count:
			var mn := curv_arr[k]
			var mx := mn
			for d in range(1, look_steps + 1):
				var idx := posmod(k + d, wrap_n) if is_loop else mini(k + d, count - 1)
				var cv := curv_arr[idx]
				mn = minf(mn, cv)
				mx = maxf(mx, cv)
			min_c_arr[k] = mn
			max_c_arr[k] = mx
		var pinch_arr := PackedByteArray()
		pinch_arr.resize(count)
		pinch_arr.fill(0)
		# Mark tight curves AND self-approaching hairpin zones (exact 64m 2D grid, < 1ms).
		var pgrid := {}
		const PGRID_CELL := 64.0
		var coarse_step := 4
		var k_g := 0
		while k_g < count:
			var pg := pos_arr[k_g]
			var gx := int(floor(pg.x / PGRID_CELL))
			var gz := int(floor(pg.z / PGRID_CELL))
			var gkey := ((gx + 1024) << 12) | (gz + 1024)
			if not pgrid.has(gkey):
				pgrid[gkey] = PackedInt32Array([k_g])
			else:
				var ga: PackedInt32Array = pgrid[gkey]
				ga.append(k_g)
				pgrid[gkey] = ga
			k_g += coarse_step
		for k in count:
			var pbits := 0
			if absf(curv_arr[k]) > 0.012:
				pbits |= 1
			var pk := pos_arr[k]
			var gx0 := int(floor(pk.x / PGRID_CELL))
			var gz0 := int(floor(pk.z / PGRID_CELL))
			var found_p := false
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var gkey2 := ((gx0 + dx + 1024) << 12) | (gz0 + dz + 1024)
					if not pgrid.has(gkey2):
						continue
					var ga2: PackedInt32Array = pgrid[gkey2]
					for gi in ga2.size():
						var m := ga2[gi]
						var arc_d := absi(m - k)
						if is_loop:
							arc_d = mini(arc_d, wrap_n - arc_d)
						# Arc distance >= 75m can only have chord < 56m on an actual U-turn/parallel-opposite pinch!
						if arc_d < 75:
							continue
						var pm := pos_arr[m]
						var ddx := pk.x - pm.x
						var ddz := pk.z - pm.z
						if ddx * ddx + ddz * ddz < 56.0 * 56.0:
							found_p = true
							break
					if found_p:
						break
				if found_p:
					break
			if found_p:
				pbits |= 2
			pinch_arr[k] = pbits
		# Dilate pinch bits by +-14m so cars approaching a curve/hairpin check early.
		var pinch_dil := PackedByteArray()
		pinch_dil.resize(count)
		pinch_dil.fill(0)
		for k in count:
			var pb := pinch_arr[k]
			if pb != 0:
				for d in range(-14, 15):
					var idx_d := posmod(k + d, wrap_n) if is_loop else clampi(k + d, 0, count - 1)
					pinch_dil[idx_d] = pinch_dil[idx_d] | pb
		if is_loop:
			_l_pos = pos_arr
			_l_tan = tan_arr
			_l_curv = curv_arr
			_l_min_c70 = min_c_arr
			_l_max_c70 = max_c_arr
			_l_pinch = pinch_dil
			_l_len = total_len
			_l_count = count
		else:
			_f_pos = pos_arr
			_f_tan = tan_arr
			_f_curv = curv_arr
			_f_min_c70 = min_c_arr
			_f_max_c70 = max_c_arr
			_f_pinch = pinch_dil
			_f_len = total_len
			_f_count = count
	# Exact cross-route proximity mask (_f_merge / _l_merge): any meter within 68m of the other route (+80m upstream).
	_f_merge.resize(_f_count)
	_f_merge.fill(0)
	_l_merge.resize(_l_count)
	_l_merge.fill(0)
	var lgrid := {}
	const MGRID_CELL := 64.0
	var lk := 0
	while lk < _l_count:
		var lp := _l_pos[lk]
		var key := ((int(floor(lp.x / MGRID_CELL)) + 1024) << 12) | (int(floor(lp.z / MGRID_CELL)) + 1024)
		if not lgrid.has(key):
			lgrid[key] = PackedInt32Array([lk])
		else:
			var arr_l: PackedInt32Array = lgrid[key]
			arr_l.append(lk)
			lgrid[key] = arr_l
		lk += 4
	for fk in _f_count:
		var fp := _f_pos[fk]
		var gx := int(floor(fp.x / MGRID_CELL))
		var gz := int(floor(fp.z / MGRID_CELL))
		var near_l := false
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var key2 := ((gx + dx + 1024) << 12) | (gz + dz + 1024)
				if not lgrid.has(key2):
					continue
				var arr_l2: PackedInt32Array = lgrid[key2]
				for gi in arr_l2.size():
					var m := arr_l2[gi]
					var lp2 := _l_pos[m]
					var ddx := fp.x - lp2.x
					var ddz := fp.z - lp2.z
					if ddx * ddx + ddz * ddz < 68.0 * 68.0:
						near_l = true
						# Also mark loop side around m (+80m upstream, +16m downstream).
						var lwrap := maxi(1, _l_count - 1)
						for dl in range(-80, 17, 4):
							_l_merge[posmod(m + dl, lwrap)] = 1
						break
				if near_l:
					break
			if near_l:
				break
		if near_l:
			for df in range(-80, 17):
				var fi_m := clampi(fk + df, 0, _f_count - 1)
				_f_merge[fi_m] = 1
	# Fill 4m stride gaps on _l_merge.
	var lwrap2 := maxi(1, _l_count - 1)
	var l_dil := _l_merge.duplicate()
	for lk2 in _l_count:
		if _l_merge[lk2] != 0:
			for dl2 in range(-4, 5):
				l_dil[posmod(lk2 + dl2, lwrap2)] = 1
	_l_merge = l_dil


func _build_static_obstacle_grid() -> void:
	_obs_grid.clear()
	var cands: Array = []
	for cz in range(0, 24):
		for cx in range(0, 16):
			for b in CityLots.chunk_boxes_m(cx, cz, 1):
				cands.append(b)
	for b in CityLots.get_landmark_boxes_m():
		cands.append(b)
	# Keep-out for Building C rooftop/facade south of feeder spawn (C_Z1 = 1988.0).
	cands.append({"cx": 0.0, "cz": 1956.0, "hx": 60.0, "hz": 32.0, "y0": 0.0, "y1": 76.0})

	var kept: Array = []
	for b in cands:
		var bx := float(b["cx"])
		var bz := float(b["cz"])
		var bhx := float(b["hx"])
		var bhz := float(b["hz"])
		var near_corridor := false
		for path_pts in [_f_pos, _l_pos]:
			var p_arr: PackedVector3Array = path_pts
			var p_cnt := p_arr.size()
			var step := 6
			var k := 0
			while k < p_cnt:
				var p := p_arr[k]
				var dx := maxf(absf(p.x - bx) - bhx, 0.0)
				var dz := maxf(absf(p.z - bz) - bhz, 0.0)
				if dx <= 64.0 and dz <= 64.0:
					near_corridor = true
					break
				k += step
			if near_corridor:
				break
		if near_corridor:
			kept.append(b)

	var kn := kept.size()
	_obs_cx.resize(kn)
	_obs_cz.resize(kn)
	_obs_hx.resize(kn)
	_obs_hz.resize(kn)
	_obs_y0.resize(kn)
	_obs_y1.resize(kn)
	for oi in kn:
		var b: Dictionary = kept[oi]
		var bx := float(b["cx"])
		var bz := float(b["cz"])
		var bhx := float(b["hx"])
		var bhz := float(b["hz"])
		_obs_cx[oi] = bx
		_obs_cz[oi] = bz
		_obs_hx[oi] = bhx
		_obs_hz[oi] = bhz
		_obs_y0[oi] = float(b["y0"])
		_obs_y1[oi] = float(b["y1"])
		var x0 := int(floor((bx - bhx - 16.0) / _OBS_CELL_M))
		var x1 := int(floor((bx + bhx + 16.0) / _OBS_CELL_M))
		var z0 := int(floor((bz - bhz - 16.0) / _OBS_CELL_M))
		var z1 := int(floor((bz + bhz + 16.0) / _OBS_CELL_M))
		for gz in range(z0, z1 + 1):
			for gx in range(x0, x1 + 1):
				var key := ((gx + 1024) << 12) | (gz + 1024)
				if not _obs_grid.has(key):
					_obs_grid[key] = PackedInt32Array([oi])
				else:
					var arr: PackedInt32Array = _obs_grid[key]
					arr.append(oi)
					_obs_grid[key] = arr


func _build_lane(lane_i: int, serial: int, rng: RandomNumberGenerator) -> int:
	var feeder_len: float = float(_feeder_path.total_length)
	var loop_len: float = float(_loop_path.total_length)
	var lane: Dictionary = LANES[lane_i]
	var lat := float(lane["lat"])
	var y_off := float(lane["y_off"])
	var dir := float(lane["dir"])
	var lane_speed := float(lane["speed"])
	var feeder_count := int(lane["feeder"])
	var loop_count := int(lane["loop"])
	_target_feeder_counts.append(feeder_count)

	var f_list: Array[FlowCar] = []
	var f_step := feeder_len / float(feeder_count)
	for i in feeder_count:
		var kind: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
		var s_m := clampf((float(i) + 0.5 + rng.randf_range(-0.08, 0.08)) * f_step, 10.0, feeder_len - 12.0)
		var car: FlowCar = FlowCar.new()
		car.auto_wrap = false
		car.route_kind = "feeder"
		car.just_teleported = true
		car.setup(kind, lane_i, lat + rng.randf_range(-0.10, 0.10), y_off + rng.randf_range(-0.20, 0.20), s_m, dir, serial, _feeder_path, lane_speed)
		car.flow_index = cars.size()
		add_child(car)
		cars.append(car)
		_cars_t.append(car)
		f_list.append(car)
		serial += 1
	_enforce_initial_lane_clearance(f_list, _feeder_path, feeder_len, false)
	_feeder_lanes.append(f_list)

	var l_list: Array[FlowCar] = []
	var l_step := loop_len / float(loop_count)
	for i in loop_count:
		var kind2: String = KIND_PATTERN[serial % KIND_PATTERN.size()]
		var s_m2 := fposmod((float(i) + 0.5 + rng.randf_range(-0.08, 0.08)) * l_step, loop_len)
		var car2: FlowCar = FlowCar.new()
		car2.auto_wrap = false
		car2.route_kind = "loop"
		car2.just_teleported = true
		car2.setup(kind2, lane_i, lat + rng.randf_range(-0.10, 0.10), y_off + rng.randf_range(-0.20, 0.20), s_m2, dir, serial, _loop_path, lane_speed)
		car2.flow_index = cars.size()
		add_child(car2)
		cars.append(car2)
		_cars_t.append(car2)
		l_list.append(car2)
		serial += 1
	_enforce_initial_lane_clearance(l_list, _loop_path, loop_len, true)
	_loop_lanes.append(l_list)
	return serial


func _enforce_initial_lane_clearance(arr: Array, path: RefCounted, span: float, closed: bool) -> void:
	var n := arr.size()
	if n < 2 or path == null or not path.is_ready():
		return
	_sort_lane(arr, span)
	var limit := n if closed else n - 1
	for _pass in 4:
		var changed := false
		for i in limit:
			var c1 = arr[i]
			var c2 = arr[(i + 1) % n]
			var ds: float = c2.flow_s - c1.flow_s
			if ds <= 0.0:
				ds += span
			var scale: float = minf(_lane_scale_at(path, c1.flow_s, c1.lateral_m, c1.direction),
				_lane_scale_at(path, c2.flow_s, c2.lateral_m, c2.direction))
			var req_ds: float = (float(c1.deck_size_m.y) * 0.5 + float(c2.deck_size_m.y) * 0.5 + MIN_GAP_M + 1.5) / maxf(scale, 0.25)
			if ds < req_ds:
				var shift: float = req_ds - ds
				c1.flow_s = fposmod(c1.flow_s - shift, span) if closed else maxf(8.0, c1.flow_s - shift)
				c1.just_teleported = true
				c1.refresh_position(0.0)
				c1.prev_transform = c1.curr_transform
				changed = true
		if not changed:
			break
		_sort_lane(arr, span)


func _init_car_soa() -> void:
	var n := cars.size()
	_car_px.resize(n)
	_car_py.resize(n)
	_car_pz.resize(n)
	_car_rxx.resize(n)
	_car_rxz.resize(n)
	_car_rzx.resize(n)
	_car_rzz.resize(n)
	_car_hx.resize(n)
	_car_hz.resize(n)
	_car_hy.resize(n)
	_car_rad.resize(n)
	_car_h.resize(n)
	_car_cx.resize(n)
	_car_cz.resize(n)
	_car_is_loop.resize(n)
	_car_lane.resize(n)
	_car_in_pinch.resize(n)
	_car_in_merge.resize(n)
	_car_is_dodging.resize(n)
	_car_close_ahead.resize(n)
	_car_close_ahead.fill(0)
	_car_special.resize(n)
	_car_special.fill(0)
	_cell_has_special.resize(_HASH_SIZE)
	_cell_has_special.fill(0)
	_car_s.resize(n)
	_car_spd.resize(n)
	_car_des_spd.resize(n)
	_car_lat.resize(n)
	_car_yoff.resize(n)
	_car_dir.resize(n)
	_car_bob_ph.resize(n)
	_car_lane_off.resize(n)
	_car_lane_off_t.resize(n)
	_car_teleported.resize(n)
	_car_visible.resize(n)
	_lane_ids_buf.resize(128)
	_pa_x.resize(16)
	_pa_y.resize(16)
	_pa_z.resize(16)
	_pa_rxx.resize(16)
	_pa_rxz.resize(16)
	_pa_rzx.resize(16)
	_pa_rzz.resize(16)
	_pa_pinch.resize(16)
	_ba_pt_x.resize(8)
	_ba_pt_y.resize(8)
	_ba_pt_z.resize(8)
	_ba_rx_x.resize(8)
	_ba_rx_z.resize(8)
	_ba_rz_x.resize(8)
	_ba_rz_z.resize(8)
	_nb_t_x.resize(576)
	_nb_t_y.resize(576)
	_nb_t_z.resize(576)
	_nb_t_rxx.resize(576)
	_nb_t_rxz.resize(576)
	_nb_t_rzx.resize(576)
	_nb_t_rzz.resize(576)
	_nb_hx.resize(144)
	_nb_hz.resize(144)
	_nb_hy.resize(144)
	_fut_stamp.resize(n)
	_fut_stamp.fill(-1)
	_fut_px.resize(n * 3)
	_fut_py.resize(n * 3)
	_fut_pz.resize(n * 3)
	_fut_rxx.resize(n * 3)
	_fut_rxz.resize(n * 3)
	_fut_rzx.resize(n * 3)
	_fut_rzz.resize(n * 3)
	_car_scaled_xf.resize(n)
	_hash_head.resize(_HASH_SIZE)
	_hash_head.fill(-1)
	_hash_next.resize(n)
	_hash_valid = false
	_nbr_buf.resize(128)
	_yield_buf.resize(128)
	for i in n:
		var c: FlowCar = _cars_t[i]
		c.flow_index = i
		var hx_f := float(c.deck_half_m.x)
		var hz_f := float(c.deck_half_m.y)
		_car_hx[i] = hx_f
		_car_hz[i] = hz_f
		_car_hy[i] = float(c.deck_height_m)
		_car_rad[i] = sqrt(hx_f * hx_f + hz_f * hz_f)
		_car_lane[i] = c.lane
		_car_is_loop[i] = 1 if c.is_loop else 0
		_car_in_pinch[i] = 0
		_car_in_merge[i] = 0
		_car_is_dodging[i] = 0
		_car_s[i] = c.flow_s
		_car_spd[i] = c.current_speed_mps
		_car_des_spd[i] = c.desired_speed_mps
		_car_lat[i] = c.lateral_m
		_car_yoff[i] = c.y_offset
		_car_dir[i] = c.direction
		_car_bob_ph[i] = c.bob_phase
		_car_lane_off[i] = c.lane_offset
		_car_lane_off_t[i] = c.lane_offset_target
		_car_teleported[i] = 1 if c.just_teleported else 0
		_car_visible[i] = 1 if c.visible else 0
	_sync_car_soa_from_transforms()


func _finalize_flow_build() -> void:
	_init_car_soa()
	for _init_pass in 6:
		if not _resolve_residual_overlaps(0.0, true):
			break
		_sync_car_soa_from_transforms()
	for ci in _cars_t.size():
		var c: FlowCar = _cars_t[ci]
		c.refresh_position(0.0, true)
		c.prev_transform = c.curr_transform
		c.just_teleported = true
		c.inst_accel_mps2 = 0.0
		_car_scaled_xf[ci] = Transform3D(c.curr_transform.basis * U, c.curr_transform.origin)
	_sync_car_soa_from_transforms()
	_build_multimeshes()
	_build_lights()
	_init_native_flow()
	var feeder_len: float = float(_feeder_path.total_length)
	var loop_len: float = float(_loop_path.total_length)
	var density := _density_percent()
	print("[traffic] uniform curved flow: %d feeder + %d uptown loop = %d cars over %d lanes (feeder=%.0fm loop=%.0fm, density %.0f%%)" % [
		_count_route("feeder"), _count_route("loop"), cars.size(), LANES.size(), feeder_len, loop_len, density])


func _build_meshes() -> void:
	for kind in KINDS:
		_build_mesh_kind(kind)


func _build_mesh_kind(kind: String) -> void:
	if _far_body_mat == null:
		_far_body_mat = ShaderMaterial.new()
		var fsh := Shader.new()
		fsh.code = FAR_BODY_SHADER
		_far_body_mat.shader = fsh
	if VEHICLE_SCENES.has(kind):
		var scene_path := String(VEHICLE_SCENES[kind])
		var mesh := _bake_scene_mesh(scene_path)
		if mesh == null or mesh.get_surface_count() == 0:
			push_error("[traffic_flow] failed to bake vehicle scene: %s" % scene_path)
		_prepare_flow_material(mesh)
		if TurnNativeBridge.is_llvmpipe():
			_sw_weld_flow_mesh(mesh, 18)
		_meshes_near[kind] = mesh
		_meshes_far[kind] = _build_far_silhouette_mesh(kind)
	elif kind in FACTORY_KINDS:
		var info: Dictionary = VehicleFactory.get_deck_info(kind)
		var deck_y_m: float = float(info.get("deck_y_m", 2.0))
		var to_meter := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE / U), Vector3(0.0, -deck_y_m, 0.0))
		var inst_near: Node3D = VehicleFactory.create_vehicle(kind, 1, false)
		var mesh_near := _bake_node_mesh(inst_near, to_meter)
		inst_near.free()
		if TurnNativeBridge.is_llvmpipe():
			_sw_weld_flow_mesh(mesh_near, 18)
		_meshes_near[kind] = mesh_near
		_meshes_far[kind] = _build_far_silhouette_mesh(kind)


func _build_far_silhouette_mesh(kind: String) -> ArrayMesh:
	var def: Dictionary = FlowCar.KINDS.get(kind, FlowCar.KINDS["truck"])
	var sz: Vector2 = def["size"]
	var h: float = float(def["height"])
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull_y0 := -h
	var hull_y1 := -h * 0.34
	_append_box_to_st(st, Vector3(0.0, (hull_y0 + hull_y1) * 0.5, 0.0), Vector3(hx, (hull_y1 - hull_y0) * 0.5, hz), Color(0.0, 0.0, 0.0, 0.0))
	var cab_y0 := hull_y1
	var cab_y1 := 0.0
	_append_box_to_st(st, Vector3(0.0, (cab_y0 + cab_y1) * 0.5, hz * 0.04), Vector3(hx * 0.86, (cab_y1 - cab_y0) * 0.5, hz * 0.76), Color(0.06, 0.09, 0.14, 0.72))
	st.generate_normals()
	st.set_material(_far_body_mat)
	var out := ArrayMesh.new()
	st.commit(out)
	return out


static func _append_box_to_st(st: SurfaceTool, center: Vector3, half: Vector3, col: Color) -> void:
	var x0 := center.x - half.x
	var x1 := center.x + half.x
	var y0 := center.y - half.y
	var y1 := center.y + half.y
	var z0 := center.z - half.z
	var z1 := center.z + half.z
	var c000 := Vector3(x0, y0, z0)
	var c100 := Vector3(x1, y0, z0)
	var c110 := Vector3(x1, y1, z0)
	var c010 := Vector3(x0, y1, z0)
	var c001 := Vector3(x0, y0, z1)
	var c101 := Vector3(x1, y0, z1)
	var c111 := Vector3(x1, y1, z1)
	var c011 := Vector3(x0, y1, z1)
	var faces := [
		[c001, c101, c111, c011], # +Z
		[c100, c000, c010, c110], # -Z
		[c101, c100, c110, c111], # +X
		[c000, c001, c011, c010], # -X
		[c011, c111, c110, c010], # +Y
		[c000, c100, c101, c001], # -Y
	]
	st.set_color(col)
	for f in faces:
		st.add_vertex(f[0])
		st.add_vertex(f[1])
		st.add_vertex(f[2])
		st.add_vertex(f[0])
		st.add_vertex(f[2])
		st.add_vertex(f[3])


func _bake_scene_mesh(scene_path: String) -> ArrayMesh:
	if not ResourceLoader.exists(scene_path):
		push_error("[traffic_flow] missing vehicle scene: %s" % scene_path)
		return ArrayMesh.new()
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return ArrayMesh.new()
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return ArrayMesh.new()
	add_child(inst)
	var mesh := _bake_node_mesh(inst, Transform3D.IDENTITY)
	remove_child(inst)
	inst.free()
	return mesh


func _bake_node_mesh(root: Node3D, base_xf: Transform3D) -> ArrayMesh:
	var buckets := {}
	var mat_order: Array = []
	_collect_baked_surfaces(root, base_xf, buckets, mat_order)
	var out := ArrayMesh.new()
	for mat in mat_order:
		var st: SurfaceTool = buckets[mat]
		if mat != null:
			st.set_material(mat)
		st.commit(out)
	return out


func _collect_baked_surfaces(node: Node, parent_xf: Transform3D, buckets: Dictionary, mat_order: Array) -> void:
	if node is Node3D and not (node as Node3D).visible:
		return
	var lname := node.name.to_lower()
	if "rain" in lname or "beam" in lname or "cone" in lname or "smoke" in lname or "particle" in lname:
		return
	var cur_xf := parent_xf
	if node is Node3D:
		cur_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var sc := mi.mesh.get_surface_count()
			for s in sc:
				if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var mat: Material = mi.get_active_material(s)
				if not buckets.has(mat):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					buckets[mat] = st
					mat_order.append(mat)
				(buckets[mat] as SurfaceTool).append_from(mi.mesh, s, cur_xf)
	for child in node.get_children():
		_collect_baked_surfaces(child, cur_xf, buckets, mat_order)


func _prepare_flow_material(mesh: ArrayMesh) -> void:
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var m = mesh.surface_get_material(s)
		if m is ShaderMaterial:
			var sm: ShaderMaterial = m
			var spath := sm.shader.resource_path if sm.shader != null else ""
			if spath.ends_with("vehicle_paint.gdshader"):
				sm.set_shader_parameter("metallic", 0.55)
				sm.set_shader_parameter("roughness", 0.36)
				sm.set_shader_parameter("clearcoat_amount", 0.28)
				sm.set_shader_parameter("use_instance_color", true)


func _build_multimeshes() -> void:
	var k_counts := PackedInt32Array()
	k_counts.resize(KINDS.size())
	k_counts.fill(0)
	_car_kind_idx.resize(cars.size())
	_car_paint_custom.resize(cars.size())
	for ci in cars.size():
		var car = cars[ci]
		var ki := KINDS.find(String(car.vehicle_kind))
		if ki < 0:
			ki = 0
		_car_kind_idx[ci] = ki
		k_counts[ki] += 1
		_car_paint_custom[ci] = Color(car.paint_color.r, car.paint_color.g, car.paint_color.b, 1.0)

	_mm_near_arr.resize(KINDS.size())
	_mm_far_arr.resize(KINDS.size())
	_mm_near_cnt.resize(KINDS.size())
	_mm_far_cnt.resize(KINDS.size())
	var aabb_world := AABB(Vector3(-900.0, 40.0, 1950.0) * U, Vector3(1800.0, 64.0, 2500.0) * U)
	for ki in KINDS.size():
		var kind: String = KINDS[ki]
		var n := k_counts[ki]
		if n <= 0:
			_mm_near_arr[ki] = null
			_mm_far_arr[ki] = null
			continue
		for near in [true, false]:
			var key: String = kind + ("_near" if near else "_far")
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.instance_count = n
			mm.visible_instance_count = 0
			mm.mesh = _meshes_near[kind] if near else _meshes_far[kind]
			mm.custom_aabb = aabb_world
			for j in n:
				mm.set_instance_color(j, Color(1, 1, 1, 1))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Flow_" + key
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			add_child(mmi)
			_mm[key] = mm
			_mmi[key] = mmi
			if near:
				_mm_near[kind] = mm
				_mm_near_arr[ki] = mm
			else:
				_mm_far[kind] = mm
				_mm_far_arr[ki] = mm
	_pack_multimeshes(false, Vector3.ZERO, 0.0, 1.0, false)


func _build_lights() -> void:
	_light_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = LIGHT_SHADER
	_light_mat.shader = sh
	var st_bar := SurfaceTool.new()
	st_bar.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hs := 0.5 * U
	st_bar.add_vertex(Vector3(-hs, 0.0, -hs)); st_bar.add_vertex(Vector3(hs, 0.0, -hs)); st_bar.add_vertex(Vector3(hs, 0.0, hs))
	st_bar.add_vertex(Vector3(-hs, 0.0, -hs)); st_bar.add_vertex(Vector3(hs, 0.0, hs)); st_bar.add_vertex(Vector3(-hs, 0.0, hs))
	st_bar.add_vertex(Vector3(-hs, -hs, 0.0)); st_bar.add_vertex(Vector3(hs, -hs, 0.0)); st_bar.add_vertex(Vector3(hs, hs, 0.0))
	st_bar.add_vertex(Vector3(-hs, -hs, 0.0)); st_bar.add_vertex(Vector3(hs, hs, 0.0)); st_bar.add_vertex(Vector3(-hs, hs, 0.0))
	var bar := st_bar.commit()
	_light_mm = MultiMesh.new()
	_light_mm.transform_format = MultiMesh.TRANSFORM_3D
	_light_mm.use_custom_data = true
	_light_mm.instance_count = cars.size() * 4
	_light_mm.mesh = bar
	_light_mm.custom_aabb = AABB(
		Vector3(-900.0, 40.0, 1950.0) * U,
		Vector3(1800.0, 64.0, 2500.0) * U)
	_light_mmi = MultiMeshInstance3D.new()
	_light_mmi.name = "FlowLights"
	_light_mmi.multimesh = _light_mm
	_light_mmi.material_override = _light_mat
	_light_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_light_mmi)
	var n := cars.size()
	_light_local_xfs.clear()
	_car_light_cols.clear()
	_car_light_cols.resize(n * 4)
	_light_f_sx.resize(n)
	_light_r_sx.resize(n)
	_light_s_sz.resize(n)
	_light_f_lz.resize(n)
	_light_r_lz.resize(n)
	_light_s_lx.resize(n)
	for i in n:
		var car: FlowCar = _cars_t[i]
		var half_x: float = car.deck_size_m.x * 0.5
		var half_z: float = car.deck_size_m.y * 0.5
		_light_f_sx[i] = maxf(1.2, car.deck_size_m.x * 0.74)
		_light_r_sx[i] = maxf(1.2, car.deck_size_m.x * 0.78)
		_light_s_sz[i] = maxf(1.8, car.deck_size_m.y * 0.64)
		_light_f_lz[i] = (-half_z + 0.12) * U
		_light_r_lz[i] = (half_z - 0.12) * U
		_light_s_lx[i] = (half_x + 0.05) * U
		var front := Color(1.0, 0.90, 0.72)
		var rear := Color(1.0, 0.10, 0.06)
		var side := Color(1.0, 0.56, 0.14)
		if car.vehicle_kind in ["police", "police_car"]:
			front = Color(0.65, 0.84, 1.0)
			rear = Color(1.0, 0.10, 0.08)
			side = Color(0.32, 0.72, 1.0)
		elif car.vehicle_kind in ["luxury", "sedan_luxury"]:
			front = Color(0.84, 0.94, 1.0)
			side = Color(0.38, 0.92, 1.0)
		elif car.vehicle_kind in ["sedan", "sedan_normal"]:
			front = Color(1.0, 0.80, 0.48)
			side = Color(0.95, 0.36, 0.65)
		var fc := Color(front.r, front.g, front.b, 1.0)
		var rc := Color(rear.r, rear.g, rear.b, 1.0)
		var sc := Color(side.r, side.g, side.b, 1.0)
		_car_light_cols[i * 4 + 0] = fc
		_car_light_cols[i * 4 + 1] = rc
		_car_light_cols[i * 4 + 2] = sc
		_car_light_cols[i * 4 + 3] = sc
	_pack_multimeshes(false, Vector3.ZERO, 0.0, 1.0, true)


func film_flow_snapshot() -> PackedFloat32Array:
	if _native_flow != null:
		var n_s := _car_rzx.size()
		if _car_rxx.size() != n_s:
			_car_rxx.resize(n_s)
			_car_rxz.resize(n_s)
		for si in n_s:
			_car_rxx[si] = -_car_rzz[si]
			_car_rxz[si] = _car_rzx[si]
	var frame := _car_px.duplicate()
	for component in [_car_py, _car_pz, _car_rxx, _car_rxz, _car_rzx, _car_rzz]:
		frame.append_array(component)
	return frame


func film_render_flow(camera: Camera3D, snapshot: PackedFloat32Array) -> void:
	if not _built or not is_instance_valid(camera):
		return
	var pose := camera.global_transform
	_pack_multimeshes(true, pose.origin / U, -pose.basis.z.x, -pose.basis.z.z, true, snapshot)


func _pack_multimeshes(has_cam: bool, cam_pos_m: Vector3, cam_fwd_x: float, cam_fwd_z: float, do_lights: bool, snapshot := PackedFloat32Array()) -> void:
	_mm_near_cnt.fill(0)
	_mm_far_cnt.fill(0)
	var NEAR_D2 := (44.0 * 44.0) if TurnNativeBridge.is_llvmpipe() else (96.0 * 96.0)
	const FAR_D2 := 1550.0 * 1550.0
	const LIGHT_D2 := 520.0 * 520.0
	const LY_FR := -0.34 * U
	const LY_SD := -0.44 * U
	var n_cars := _cars_t.size()
	if _car_scaled_xf.size() != n_cars:
		_car_scaled_xf.resize(n_cars)
		for ci0 in n_cars:
			var xf0: Transform3D = _cars_t[ci0].curr_transform
			_car_scaled_xf[ci0] = Transform3D(xf0.basis * U, xf0.origin)
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var crxx := _car_rxx
	var crxz := _car_rxz
	var crzx := _car_rzx
	var crzz := _car_rzz
	if snapshot.size() == n_cars * 7 and n_cars > 0:
		cpx = snapshot.slice(0, n_cars)
		cpy = snapshot.slice(n_cars, n_cars * 2)
		cpz = snapshot.slice(n_cars * 2, n_cars * 3)
		crxx = snapshot.slice(n_cars * 3, n_cars * 4)
		crxz = snapshot.slice(n_cars * 4, n_cars * 5)
		crzx = snapshot.slice(n_cars * 5, n_cars * 6)
		crzz = snapshot.slice(n_cars * 6)
	var cam_x := cam_pos_m.x
	var cam_y := cam_pos_m.y
	var cam_z := cam_pos_m.z
	var has_lmm := do_lights and _light_mm != null
	var light_cnt := 0
	var pcar_idx := int(_player_car.flow_index) if (_player_car != null and is_instance_valid(_player_car) and "flow_index" in _player_car) else -1
	for i in n_cars:
		var py := cpy[i]
		if py < -1e8:
			continue
		var use_near := true
		var draw_light := has_lmm
		if has_cam:
			var dx := cpx[i] - cam_x
			var dy := py - cam_y
			var dz := cpz[i] - cam_z
			var d2_xz := dx * dx + dz * dz
			var d2 := d2_xz + dy * dy
			if d2 > FAR_D2:
				continue
			if d2_xz > 2025.0 and absf(dy) < 120.0:
				var dot := dx * cam_fwd_x + dz * cam_fwd_z
				if dot < 0.0 and (dot * dot) > 0.12 * d2_xz:
					continue
			use_near = (d2 < NEAR_D2) or (i == pcar_idx)
			draw_light = has_lmm and (d2 < LIGHT_D2)
		var ki := _car_kind_idx[i]
		var rxx_s := crxx[i] * U
		var rxz_s := crxz[i] * U
		var rzx_s := crzx[i] * U
		var rzz_s := crzz[i] * U
		var ox := cpx[i] * U
		var oy := py * U
		var oz := cpz[i] * U
		var sxf := Transform3D(Basis(Vector3(rxx_s, 0.0, rxz_s), Vector3(0.0, U, 0.0), Vector3(-rzx_s, 0.0, -rzz_s)), Vector3(ox, oy, oz))
		if use_near:
			var mm: MultiMesh = _mm_near_arr[ki]
			if mm != null:
				var idx := _mm_near_cnt[ki]
				_mm_near_cnt[ki] = idx + 1
				mm.set_instance_transform(idx, sxf)
				mm.set_instance_custom_data(idx, _car_paint_custom[i])
		else:
			var mmf: MultiMesh = _mm_far_arr[ki]
			if mmf != null:
				var idx2 := _mm_far_cnt[ki]
				_mm_far_cnt[ki] = idx2 + 1
				mmf.set_instance_transform(idx2, sxf)
				mmf.set_instance_custom_data(idx2, _car_paint_custom[i])
		if draw_light:
			var rxx := crxx[i]
			var rxz := crxz[i]
			var rzx := crzx[i]
			var rzz := crzz[i]
			var fsx := _light_f_sx[i]
			var rsx := _light_r_sx[i]
			var ssz := _light_s_sz[i]
			var flz := _light_f_lz[i]
			var rlz := _light_r_lz[i]
			var slx := _light_s_lx[i]
			var cb := i * 4
			_light_mm.set_instance_transform(light_cnt, Transform3D(
				Basis(Vector3(rxx * fsx, 0.0, rxz * fsx), Vector3(0.0, 0.24, 0.0), Vector3(-rzx * 0.32, 0.0, -rzz * 0.32)),
				Vector3(ox - rzx * flz, oy + LY_FR, oz - rzz * flz)))
			_light_mm.set_instance_custom_data(light_cnt, _car_light_cols[cb + 0])
			_light_mm.set_instance_transform(light_cnt + 1, Transform3D(
				Basis(Vector3(rxx * rsx, 0.0, rxz * rsx), Vector3(0.0, 0.22, 0.0), Vector3(-rzx * 0.28, 0.0, -rzz * 0.28)),
				Vector3(ox - rzx * rlz, oy + LY_FR, oz - rzz * rlz)))
			_light_mm.set_instance_custom_data(light_cnt + 1, _car_light_cols[cb + 1])
			var sb_basis := Basis(Vector3(rxx * 0.18, 0.0, rxz * 0.18), Vector3(0.0, 0.20, 0.0), Vector3(-rzx * ssz, 0.0, -rzz * ssz))
			var sc: Color = _car_light_cols[cb + 2]
			_light_mm.set_instance_transform(light_cnt + 2, Transform3D(
				sb_basis, Vector3(ox - rxx * slx, oy + LY_SD, oz - rxz * slx)))
			_light_mm.set_instance_custom_data(light_cnt + 2, sc)
			_light_mm.set_instance_transform(light_cnt + 3, Transform3D(
				sb_basis, Vector3(ox + rxx * slx, oy + LY_SD, oz + rxz * slx)))
			_light_mm.set_instance_custom_data(light_cnt + 3, sc)
			light_cnt += 4
	for ki in KINDS.size():
		var mmn: MultiMesh = _mm_near_arr[ki]
		if mmn != null:
			mmn.visible_instance_count = _mm_near_cnt[ki]
		var mmf: MultiMesh = _mm_far_arr[ki]
		if mmf != null:
			mmf.visible_instance_count = _mm_far_cnt[ki]
	if has_lmm:
		_light_mm.visible_instance_count = light_cnt


func get_feeder_path() -> RefCounted:
	return _feeder_path


func get_loop_path() -> RefCounted:
	return _loop_path


func set_player_car(car) -> void:
	_player_car = car


func closest_car_to(pos_m: Vector3, max_dist_m := 120.0, route_filter := ""):
	if _native_flow != null and _car_px.size() == _cars_t.size():
		var best_i := -1
		var best_d2_m := max_dist_m * max_dist_m
		var want_lp := 1 if route_filter == "loop" else (0 if route_filter == "feeder" else -1)
		for ci in _cars_t.size():
			var py := _car_py[ci]
			if py < -1e8:
				continue
			if want_lp != -1 and int(_car_is_loop[ci]) != want_lp:
				continue
			var dx := _car_px[ci] - pos_m.x
			var dy := py - pos_m.y
			var dz := _car_pz[ci] - pos_m.z
			var d2m := dx * dx + dy * dy + dz * dz
			if d2m < best_d2_m:
				best_d2_m = d2m
				best_i = ci
		if best_i >= 0:
			_sync_one_car_from_native(best_i, _car_px[best_i], _car_py[best_i], _car_pz[best_i], _car_rzx[best_i], _car_rzz[best_i], _car_s[best_i], _car_spd[best_i], _car_is_loop[best_i], true, false, 60.0)
			return _cars_t[best_i]
		return null
	var best = null
	var best_d2 := max_dist_m * max_dist_m
	var p := pos_m * U
	for car in cars:
		if not is_instance_valid(car):
			continue
		if not route_filter.is_empty() and String(car.route_kind) != route_filter:
			continue
		var d2: float = car.curr_transform.origin.distance_squared_to(p)
		if d2 < best_d2:
			best_d2 = d2
			best = car
	return best


func car_at_s(s_m: float, route_filter := "loop"):
	var path: RefCounted = _loop_path if route_filter == "loop" else _feeder_path
	if path == null:
		return null
	var target_m: Vector3 = path.point_at(s_m)
	return closest_car_to(target_m, 400.0, route_filter)


func pick_random_car_near(route_kind: String, target_s_m: float, radius_m := 95.0, exclude_car = null) -> Node3D:
	var rk := "loop" if route_kind == "loop" else "feeder"
	var path: RefCounted = _loop_path if rk == "loop" else _feeder_path
	if path == null or not path.is_ready():
		return null
	var total_len := float(path.total_length)
	var mid_cands: Array = []
	var all_cands: Array = []
	for r_mult in [1.0, 2.2, 5.0]:
		var lim := radius_m * float(r_mult)
		mid_cands.clear()
		all_cands.clear()
		for car in cars:
			if not is_instance_valid(car) or not car.visible:
				continue
			if String(car.route_kind) != rk:
				continue
			var ds := absf(float(car.flow_s) - target_s_m)
			if rk == "loop" and total_len > 1.0:
				ds = minf(ds, total_len - ds)
			if ds > lim:
				continue
			all_cands.append(car)
			if int(car.lane) in [1, 2, 3]:
				mid_cands.append(car)
		if not mid_cands.is_empty() or not all_cands.is_empty():
			break
	var pool: Array = mid_cands if not mid_cands.is_empty() else all_cands
	if pool.size() > 1 and exclude_car != null:
		var filtered: Array = []
		for c in pool:
			if c != exclude_car:
				filtered.append(c)
		if not filtered.is_empty():
			pool = filtered
	if pool.is_empty():
		return closest_car_to(path.point_at(target_s_m), 600.0, rk)
	return pool[randi() % pool.size()]


func _count_route(route_kind: String) -> int:
	var n := 0
	for car in cars:
		if is_instance_valid(car) and String(car.route_kind) == route_kind:
			n += 1
	return n


func _density_percent() -> float:
	var solid := 0.0
	var lat0 := INF
	var lat1 := -INF
	for car in cars:
		solid += car.deck_size_m.x * car.deck_size_m.y
		lat0 = minf(lat0, car.lateral_m - car.deck_half_m.x - 0.4)
		lat1 = maxf(lat1, car.lateral_m + car.deck_half_m.x + 0.4)
	var feeder_len: float = float(_feeder_path.total_length) if _feeder_path != null else 2100.0
	var loop_len: float = float(_loop_path.total_length) if _loop_path != null else 4600.0
	var band: float = (feeder_len + loop_len) * maxf(lat1 - lat0, 1.0)
	return 100.0 * solid / maxf(band, 1.0)


func _process(_dt: float) -> void:
	# Advanced exactly once per traffic step by traffic.gd.
	pass


func set_external_cars(ext_cars: Array) -> void:
	var cap := ext_cars.size()
	if _ext_px.size() < cap:
		_ext_px.resize(cap)
		_ext_py.resize(cap)
		_ext_pz.resize(cap)
		_ext_vx.resize(cap)
		_ext_vy.resize(cap)
		_ext_vz.resize(cap)
		_ext_rxx.resize(cap)
		_ext_rxz.resize(cap)
		_ext_rzx.resize(cap)
		_ext_rzz.resize(cap)
		_ext_hx.resize(cap)
		_ext_hz.resize(cap)
		_ext_hy.resize(cap)
	var cnt := 0
	for c in ext_cars:
		if c == null or not is_instance_valid(c) or not c.visible:
			continue
		var xf: Transform3D = c.curr_transform if "curr_transform" in c else c.global_transform
		_ext_px[cnt] = xf.origin.x * INV_U
		_ext_py[cnt] = xf.origin.y * INV_U
		_ext_pz[cnt] = xf.origin.z * INV_U
		var wv: Vector3 = (c.world_velocity as Vector3) * INV_U if "world_velocity" in c else Vector3.ZERO
		_ext_vx[cnt] = wv.x
		_ext_vy[cnt] = wv.y
		_ext_vz[cnt] = wv.z
		var rxx := xf.basis.x.x
		var rxz := xf.basis.x.z
		var rx_inv := 1.0 / maxf(sqrt(rxx * rxx + rxz * rxz), 1e-6)
		_ext_rxx[cnt] = rxx * rx_inv
		_ext_rxz[cnt] = rxz * rx_inv
		var rzx := -xf.basis.z.x
		var rzz := -xf.basis.z.z
		var rz_inv := 1.0 / maxf(sqrt(rzx * rzx + rzz * rzz), 1e-6)
		_ext_rzx[cnt] = rzx * rz_inv
		_ext_rzz[cnt] = rzz * rz_inv
		var dh: Vector2 = c.deck_half_m if "deck_half_m" in c else Vector2(4.4, 8.0)
		_ext_hx[cnt] = dh.x
		_ext_hz[cnt] = dh.y
		_ext_hy[cnt] = float(c.deck_height_m) if "deck_height_m" in c else 4.6
		cnt += 1
	_ext_n = cnt


func advance(dt: float) -> void:
	if not _built:
		return
	_time += dt
	_step(dt)


func _sort_lane(arr: Array[FlowCar], span: float) -> void:
	var n := arr.size()
	if _car_s.size() >= _cars_t.size() and n > 1 and _cars_t.size() > 0 and arr[0].flow_index >= 0:
		var cs := _car_s
		var cdir := _car_dir
		for i in range(1, n):
			var cur: FlowCar = arr[i]
			var ci := cur.flow_index
			var pcur: float = cs[ci] if cdir[ci] > 0.0 else (span - cs[ci])
			var j := i - 1
			var aj: FlowCar = arr[j]
			var cj := aj.flow_index
			var paj: float = cs[cj] if cdir[cj] > 0.0 else (span - cs[cj])
			if paj <= pcur:
				continue
			while j >= 0:
				aj = arr[j]
				cj = aj.flow_index
				paj = cs[cj] if cdir[cj] > 0.0 else (span - cs[cj])
				if paj <= pcur:
					break
				arr[j + 1] = aj
				j -= 1
			arr[j + 1] = cur
		return
	for i in range(1, n):
		var cur: FlowCar = arr[i]
		var pcur: float = cur.flow_s if cur.direction > 0.0 else (span - cur.flow_s)
		var j := i - 1
		var aj: FlowCar = arr[j]
		var paj: float = aj.flow_s if aj.direction > 0.0 else (span - aj.flow_s)
		if paj <= pcur:
			continue
		while j >= 0:
			aj = arr[j]
			paj = aj.flow_s if aj.direction > 0.0 else (span - aj.flow_s)
			if paj <= pcur:
				break
			arr[j + 1] = aj
			j -= 1
		arr[j + 1] = cur


func _curv_at_fast(is_loop: bool, s_m: float) -> float:
	if is_loop:
		if _l_count < 2:
			return 0.0
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		return lerpf(_l_curv[i0], _l_curv[i0 + 1], d - float(i0))
	if _f_count < 2:
		return 0.0
	var d2 := clampf(s_m, 0.0, _f_len)
	var i2 := mini(int(d2), _f_count - 2)
	return lerpf(_f_curv[i2], _f_curv[i2 + 1], d2 - float(i2))


func _lane_scale_at(path: RefCounted, s_m: float, lat_m: float, dir: float) -> float:
	if path == _loop_path:
		return clampf(1.0 + lat_m * _curv_at_fast(true, s_m) * dir, 0.25, 1.55)
	if path == _feeder_path:
		return clampf(1.0 + lat_m * _curv_at_fast(false, s_m) * dir, 0.25, 1.55)
	if path == null or not path.is_ready():
		return 1.0
	var curv: float = float(path.curvature_at(s_m)) * dir
	return clampf(1.0 + lat_m * curv, 0.25, 1.55)


func _lookahead_min_scale_fast(is_loop: bool, s_m: float, lat_m: float, dir: float) -> float:
	var ld := lat_m * dir
	if is_loop:
		if _l_count < 2:
			return 1.0
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		var c := _l_min_c70[i0] if ld >= 0.0 else _l_max_c70[i0]
		return clampf(1.0 + ld * c, 0.25, 1.55)
	if _f_count < 2:
		return 1.0
	var d2 := clampf(s_m, 0.0, _f_len)
	var i2 := mini(int(d2), _f_count - 2)
	var c2 := _f_min_c70[i2] if ld >= 0.0 else _f_max_c70[i2]
	return clampf(1.0 + ld * c2, 0.25, 1.55)


func _fill_sample(is_loop: bool, s_m: float) -> void:
	if is_loop:
		var d := fposmod(s_m, _l_len)
		var i0 := mini(int(d), _l_count - 2)
		var t := d - float(i0)
		_samp_pt = _l_pos[i0].lerp(_l_pos[i0 + 1], t)
		_samp_tan = _l_tan[i0].lerp(_l_tan[i0 + 1], t)
	else:
		var d2 := clampf(s_m, 0.0, _f_len)
		var i2 := mini(int(d2), _f_count - 2)
		var t2 := d2 - float(i2)
		_samp_pt = _f_pos[i2].lerp(_f_pos[i2 + 1], t2)
		_samp_tan = _f_tan[i2].lerp(_f_tan[i2 + 1], t2)


func _is_pose_clear_of_obstacles(px: float, py: float, pz: float,
		rxx: float, rxz: float, rzx: float, rzz: float,
		hx: float, hz: float, hy: float, margin_xz := 1.2) -> bool:
	var ex := absf(rxx) * hx + absf(rzx) * hz
	var ez := absf(rxz) * hx + absf(rzz) * hz
	if absf(px) < 62.0 + ex and pz - ez < 1990.0 and py > 0.0 and (py - hy) < 76.0:
		return false
	if _obs_grid.is_empty():
		return true
	var gx0 := int(floor((px - ex - margin_xz) / _OBS_CELL_M))
	var gx1 := int(floor((px + ex + margin_xz) / _OBS_CELL_M))
	var gz0 := int(floor((pz - ez - margin_xz) / _OBS_CELL_M))
	var gz1 := int(floor((pz + ez + margin_xz) / _OBS_CELL_M))
	for gz in range(gz0, gz1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := ((gx + 1024) << 12) | (gz + 1024)
			if not _obs_grid.has(key):
				continue
			var arr: PackedInt32Array = _obs_grid[key]
			for idx in arr.size():
				var oi := arr[idx]
				if py <= _obs_y0[oi] + 0.1 or (py - hy - 0.5) >= _obs_y1[oi]:
					continue
				if absf(px - _obs_cx[oi]) < _obs_hx[oi] + ex + margin_xz and absf(pz - _obs_cz[oi]) < _obs_hz[oi] + ez + margin_xz:
					return false
	return true


func _cars_vertically_clear(car_a, pos_a_y: float, car_b, pos_b_y: float, extra_y := 0.0) -> bool:
	var clear_y := CAR_PLAYER_HEADROOM_M + extra_y
	var h_a := float(car_a.deck_height_m)
	var h_b := float(car_b.deck_height_m)
	return (pos_a_y - h_a - clear_y >= pos_b_y) or (pos_b_y - h_b - clear_y >= pos_a_y)


func _pinch_bits_at(is_loop: bool, s_m: float) -> int:
	if is_loop:
		if _l_pinch.is_empty():
			return 3
		return _l_pinch[mini(int(fposmod(s_m, _l_len)), _l_count - 1)]
	if _f_pinch.is_empty():
		return 3
	return _f_pinch[mini(int(clampf(s_m, 0.0, _f_len)), _f_count - 1)]


func _is_s_in_pinch(is_loop: bool, s_m: float) -> bool:
	return _pinch_bits_at(is_loop, s_m) != 0


static func _obb_overlaps_xz_fast(pax: float, paz: float, axx: float, axz: float, azx: float, azz: float,
		hax: float, haz: float, pbx: float, pbz: float, bxx: float, bxz: float, bzx: float, bzz: float,
		hbx: float, hbz: float, margin_m: float) -> bool:
	var dx := pax - pbx
	var dz := paz - pbz
	var half_m := margin_m * 0.5
	var ea_x := hax + half_m
	var ea_z := haz + half_m
	var eb_x := hbx + half_m
	var eb_z := hbz + half_m
	if absf(dx * axx + dz * axz) >= ea_x + absf(bxx * axx + bxz * axz) * eb_x + absf(bzx * axx + bzz * axz) * eb_z:
		return false
	if absf(dx * azx + dz * azz) >= ea_z + absf(bxx * azx + bxz * azz) * eb_x + absf(bzx * azx + bzz * azz) * eb_z:
		return false
	if absf(dx * bxx + dz * bxz) >= eb_x + absf(axx * bxx + axz * bxz) * ea_x + absf(azx * bxx + azz * bxz) * ea_z:
		return false
	if absf(dx * bzx + dz * bzz) >= eb_z + absf(axx * bzx + axz * bzz) * ea_x + absf(azx * bzx + azz * bzz) * ea_z:
		return false
	return true


func _sync_car_soa_from_transforms() -> void:
	var n := _cars_t.size()
	for i in n:
		var car: FlowCar = _cars_t[i]
		if not is_instance_valid(car) or not car.visible:
			_car_py[i] = -1e9
			continue
		_sync_one_car_soa(i, car)


func _is_s_in_merge(is_loop: bool, s_m: float) -> bool:
	if is_loop:
		if _l_merge.is_empty():
			return false
		var i0 := mini(int(fposmod(s_m, _l_len)), _l_count - 1)
		return _l_merge[i0] != 0
	if _f_merge.is_empty():
		return false
	var i2 := mini(int(clampf(s_m, 0.0, _f_len)), _f_count - 1)
	return _f_merge[i2] != 0


func _sync_one_car_soa(i: int, car: FlowCar) -> void:
	var xf: Transform3D = car.curr_transform
	_car_px[i] = xf.origin.x * INV_U
	_car_py[i] = xf.origin.y * INV_U
	_car_pz[i] = xf.origin.z * INV_U
	var rxx := xf.basis.x.x
	var rxz := xf.basis.x.z
	var rx_inv := 1.0 / maxf(sqrt(rxx * rxx + rxz * rxz), 1e-6)
	_car_rxx[i] = rxx * rx_inv
	_car_rxz[i] = rxz * rx_inv
	var rzx := -xf.basis.z.x
	var rzz := -xf.basis.z.z
	var rz_inv := 1.0 / maxf(sqrt(rzx * rzx + rzz * rzz), 1e-6)
	_car_rzx[i] = rzx * rz_inv
	_car_rzz[i] = rzz * rz_inv
	_car_s[i] = car.flow_s
	_car_spd[i] = car.current_speed_mps
	_car_is_loop[i] = 1 if car.is_loop else 0
	_car_lane[i] = car.lane
	var in_p := _pinch_bits_at(car.is_loop, car.flow_s)
	var in_m := 1 if _is_s_in_merge(car.is_loop, car.flow_s) else 0
	var is_d := 1 if (car.dodge_hold_t > 0.0 or absf(car.dodge_lat_m) > 0.04 or absf(car.dodge_y_m) > 0.04 or absf(car.dodge_lat_target) > 0.04 or absf(car.dodge_y_target) > 0.04 or car.avoid_active) else 0
	_car_in_pinch[i] = in_p
	_car_in_merge[i] = in_m
	_car_is_dodging[i] = is_d
	_car_special[i] = 1 if (in_p != 0 or in_m != 0 or is_d != 0 or _car_close_ahead[i] != 0) else 0
	if i < _car_scaled_xf.size():
		_car_scaled_xf[i] = Transform3D(xf.basis * U, xf.origin)


func _rebuild_flat_hash(cell_m: float) -> void:
	_hash_head.fill(-1)
	_cell_has_special.fill(0)
	var inv_c := 1.0 / cell_m
	var cpy := _car_py
	var cpx := _car_px
	var cpz := _car_pz
	var ccx := _car_cx
	var ccz := _car_cz
	var cspec := _car_special
	var cpinch := _car_in_pinch
	var cmerge := _car_in_merge
	var cdodge := _car_is_dodging
	var hhead := _hash_head
	var hnext := _hash_next
	var chash := _car_h
	var ccells := _cell_has_special
	var n := _cars_t.size()
	for i in n:
		if cpy[i] < -1e8:
			hnext[i] = -1
			chash[i] = 0
			continue
		var cx := int(floor(cpx[i] * inv_c)) + 4096
		var cz := int(floor(cpz[i] * inv_c)) + 4096
		ccx[i] = cx
		ccz[i] = cz
		var h := ((cx * 73856093) ^ (cz * 19349663)) & _HASH_MASK
		chash[i] = h
		hnext[i] = hhead[h]
		hhead[h] = i
		# Scatter 3x3 avoidance-active mask from ~45 special cars so ~370 non-special cars need only 1 lookup!
		if cpinch[i] != 0 or cmerge[i] != 0 or cdodge[i] != 0:
			for dzs in range(-1, 2):
				var nczs := cz + dzs
				for dxs in range(-1, 2):
					ccells[(((cx + dxs) * 73856093) ^ (nczs * 19349663)) & _HASH_MASK] = 1
	# Mark hash cells & nearby flow cars around injected non-flow cars so avoidance & overlap guard never skip them.
	for ei in _ext_n:
		var epx := _ext_px[ei]
		var epy := _ext_py[ei]
		var epz := _ext_pz[ei]
		# Skip high-altitude sky cars (>35m above river corridor) so upper/ascent phases don't wake river cars.
		if epy > 105.0 and _ext_vy[ei] >= -15.0:
			continue
		var ecx := int(floor(epx * inv_c)) + 4096
		var ecz := int(floor(epz * inv_c)) + 4096
		for dz in range(-2, 3):
			var ncz := ecz + dz
			for dx in range(-2, 3):
				var ncx := ecx + dx
				var h2 := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				ccells[h2] = 1
				var j := hhead[h2]
				while j != -1:
					if ccx[j] == ncx and ccz[j] == ncz:
						if absf(cpx[j] - epx) <= 56.0 and absf(cpz[j] - epz) <= 56.0 and absf(cpy[j] - epy) <= 32.0:
							cspec[j] = 1
					j = hnext[j]


func _collect_flat_nbrs(car_idx: int, px: float, pz: float, cell_m: float, cell_rad := 1) -> int:
	var inv_c := 1.0 / cell_m
	var cx := int(floor(px * inv_c)) + 4096
	var cz := int(floor(pz * inv_c)) + 4096
	var cnt := 0
	for dz in range(-cell_rad, cell_rad + 1):
		var ncz := cz + dz
		for dx in range(-cell_rad, cell_rad + 1):
			var ncx := cx + dx
			var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
			var j := _hash_head[h]
			while j != -1:
				if j != car_idx and _car_cx[j] == ncx and _car_cz[j] == ncz:
					if cnt < 128:
						_nbr_buf[cnt] = j
						cnt += 1
				j = _hash_next[j]
	return cnt


func _step_lane_follow(arr: Array[FlowCar], path: RefCounted, span: float, dt: float, is_feeder: bool, lane_i: int) -> void:
	var n: int = arr.size()
	if n == 0 or path == null:
		return
	if n >= 2:
		_sort_lane(arr, span)
	var is_loop := not is_feeder
	var loop_len: float = _l_len if _l_count >= 2 else 4700.0
	if _follow_scales.size() < n:
		_follow_scales.resize(n)
		_follow_min_scales.resize(n)
	var curv_arr: PackedFloat32Array = _l_curv if is_loop else _f_curv
	var min_c_arr: PackedFloat32Array = _l_min_c70 if is_loop else _f_min_c70
	var max_c_arr: PackedFloat32Array = _l_max_c70 if is_loop else _f_max_c70
	var p_len: float = _l_len if is_loop else _f_len
	var p_max_i: int = (_l_count - 2) if is_loop else (_f_count - 2)
	var has_tbl := p_max_i >= 0
	var cs := _car_s
	var cspd := _car_spd
	var cdspd := _car_des_spd
	var clat := _car_lat
	var cdir := _car_dir
	var chz := _car_hz
	var chy := _car_hy
	var cpy := _car_py
	var cdodge := _car_is_dodging
	var cclose := _car_close_ahead
	var fsc := _follow_scales
	var fmsc := _follow_min_scales
	if _lane_ids_buf.size() < n:
		_lane_ids_buf.resize(n)
	var lane_ids := _lane_ids_buf
	for i in n:
		var cid := arr[i].flow_index
		lane_ids[i] = cid
		var ld: float = clat[cid] * cdir[cid]
		if has_tbl:
			var s_v := cs[cid]
			var d: float = fposmod(s_v, p_len) if is_loop else clampf(s_v, 0.0, p_len)
			var i0: int = mini(int(d), p_max_i)
			fsc[i] = clampf(1.0 + ld * curv_arr[i0], 0.25, 1.55)
			var mc: float = min_c_arr[i0] if ld >= 0.0 else max_c_arr[i0]
			fmsc[i] = clampf(1.0 + ld * mc, 0.25, 1.55)
		else:
			fsc[i] = 1.0
			fmsc[i] = 1.0
	var loop_merge_ids := PackedInt32Array()
	var feeder_merge_ids := PackedInt32Array()
	if is_feeder and lane_i < _loop_lanes.size():
		if span - cs[lane_ids[n - 1]] < 220.0:
			var l_arr: Array[FlowCar] = _loop_lanes[lane_i]
			for li in l_arr.size():
				var lcid := l_arr[li].flow_index
				var ds0: float = fposmod(cs[lcid] - _loop_handoff_s + loop_len * 0.5, loop_len) - loop_len * 0.5
				if ds0 >= 0.0 and ds0 < 140.0:
					loop_merge_ids.append(lcid)
	elif not is_feeder and lane_i < _feeder_lanes.size():
		var f_len0: float = _f_len if _f_count >= 2 else 2696.0
		var f_arr: Array[FlowCar] = _feeder_lanes[lane_i]
		for fi in f_arr.size():
			var fcid := f_arr[fi].flow_index
			if f_len0 - cs[fcid] < 180.0:
				feeder_merge_ids.append(fcid)
	var has_loop_cands := not loop_merge_ids.is_empty()
	var has_feeder_cands := not feeder_merge_ids.is_empty()
	var dt_sep := 34.0 * maxf(dt, 0.0001)
	const HEAD_CLR := CAR_PLAYER_HEADROOM_M + 0.35
	for i in n:
		var cid := lane_ids[i]
		var scale_here := fsc[i]
		var min_scale := fmsc[i]
		var des_spd := cdspd[cid]
		var cur_spd := cspd[cid]
		var target_world := des_spd
		var car_half_l := chz[cid]
		var has_ahead := n >= 2 and (not is_feeder or i < n - 1)
		var acid := -1
		var ds := 0.0
		var a_scale := 1.0
		var vert_clear := false
		var is_close := 0
		if has_ahead:
			var ni := (i + 1) % n
			acid = lane_ids[ni]
			ds = cs[acid] - cs[cid]
			if ds <= 0.0:
				ds += span
			a_scale = fsc[ni]
			var eff_scale := minf(min_scale, minf(a_scale, fmsc[ni]))
			var world_gap: float = ds * eff_scale - (car_half_l + chz[acid])
			if world_gap < 10.0:
				is_close = 1
			if cdodge[cid] != 0 or cdodge[acid] != 0:
				var y_a := cpy[cid]
				var y_b := cpy[acid]
				vert_clear = (y_a - chy[cid] - HEAD_CLR >= y_b) or (y_b - chy[acid] - HEAD_CLR >= y_a)
			if not vert_clear and world_gap < 16.0:
				var ahead_world := cspd[acid] * a_scale
				if world_gap < MIN_GAP_M:
					target_world = minf(target_world, maxf(2.0, ahead_world - (MIN_GAP_M - world_gap) * 3.8))
				else:
					target_world = minf(target_world, ahead_world + maxf(0.0, (world_gap - MIN_GAP_M) * 1.4))
		cclose[cid] = is_close
		if is_feeder:
			if has_loop_cands:
				var rem := span - cs[cid]
				if rem < 220.0:
					for li2 in loop_merge_ids.size():
						var lcid := loop_merge_ids[li2]
						var ls := cs[lcid]
						var ds_off := fposmod(ls - _loop_handoff_s + loop_len * 0.5, loop_len) - loop_len * 0.5
						var m_gap := (rem + ds_off) * min_scale - (car_half_l + chz[lcid])
						if m_gap < 20.0:
							var lc_spd := cspd[lcid] * clampf(1.0 + clat[lcid] * _curv_at_fast(true, ls) * cdir[lcid], 0.25, 1.55)
							if m_gap < MIN_GAP_M + 1.0:
								target_world = minf(target_world, maxf(2.0, lc_spd - (MIN_GAP_M + 1.0 - m_gap) * 3.5))
							else:
								target_world = minf(target_world, lc_spd + maxf(0.0, (m_gap - (MIN_GAP_M + 1.0)) * 1.4))
		elif has_feeder_cands:
			var rem_l := fposmod(_loop_handoff_s - cs[cid], loop_len)
			if rem_l < 180.0:
				var f_len: float = _f_len if _f_count >= 2 else 2696.0
				for fi2 in feeder_merge_ids.size():
					var fcid := feeder_merge_ids[fi2]
					var rem_f := f_len - cs[fcid]
					var sep2 := rem_l - rem_f
					var req2 := car_half_l + chz[fcid] + MIN_GAP_M + 2.0
					if sep2 > 0.0 and sep2 < req2 + 12.0:
						var fc_spd := cspd[fcid] * clampf(1.0 + clat[fcid] * _curv_at_fast(false, cs[fcid]) * cdir[fcid], 0.25, 1.55)
						if sep2 < req2:
							target_world = minf(target_world, maxf(2.0, fc_spd - (req2 - sep2) * 2.4))
						else:
							target_world = minf(target_world, fc_spd + (sep2 - req2) * 1.2)
		var target_s := minf(target_world / maxf(scale_here, 0.55), des_spd * 1.08)
		var rate := 22.0 if target_s < cur_spd else 14.0
		var next_spd := move_toward(cur_spd, target_s, rate * dt)
		if has_ahead and not vert_clear:
			var edge_s := ds * minf(scale_here, a_scale) - (car_half_l + chz[acid])
			if edge_s < 2.4:
				var tspd_s := maxf(1.0, cspd[acid] * (0.68 if edge_s < 0.8 else 0.86))
				next_spd = move_toward(next_spd, tspd_s, dt_sep)
		cspd[cid] = next_spd
		if next_spd != cur_spd:
			arr[i].current_speed_mps = next_spd


func _verify_avoidance_obb_clear(car: FlowCar, is_loop: bool, lat_amp: float, y_amp: float, dur: float, nbr_cnt: int) -> bool:
	var span := _l_len if is_loop else _f_len
	if span < 1.0:
		return false
	var hax := car.deck_half_m.x
	var haz := car.deck_half_m.y
	var hay := car.deck_height_m
	var car_dir := car.direction
	var car_spd := car.current_speed_mps
	var car_base_lat := car.lateral_m + car.lane_offset + car.dodge_lat_m
	var car_base_y := car.y_offset + car.dodge_y_m
	for k in 7:
		var u := float(k) / 6.0
		var t_off := dur * u
		var bump := sin(PI * u) * sin(PI * u)
		var s_a: float = car.flow_s + car_dir * car_spd * t_off
		if is_loop:
			s_a = fposmod(s_a, span)
		elif s_a >= span:
			return false
		_fill_sample(is_loop, s_a)
		var ta := _samp_tan
		var rxa_x := -ta.z
		var rxa_z := ta.x
		var rxa_l2 := rxa_x * rxa_x + rxa_z * rxa_z
		var rza_x: float
		var rza_z: float
		if rxa_l2 < 1e-6:
			rxa_x = 1.0
			rxa_z = 0.0
			rza_x = car_dir
			rza_z = 0.0
		else:
			var rxa_inv := 1.0 / sqrt(rxa_l2)
			rxa_x *= rxa_inv
			rxa_z *= rxa_inv
			rza_x = rxa_z * car_dir
			rza_z = -rxa_x * car_dir
		var tot_lat_a := car_base_lat + lat_amp * bump
		var pax := _samp_pt.x + rxa_x * tot_lat_a
		var pay := _samp_pt.y + car_base_y + y_amp * bump
		var paz := _samp_pt.z + rxa_z * tot_lat_a
		var axx := -rza_z
		var axz := rza_x
		if not _is_pose_clear_of_obstacles(pax, pay, paz, axx, axz, rza_x, rza_z, hax, haz, hay, 1.2):
			return false
		for ni in nbr_cnt:
			var j := _nbr_buf[ni]
			var other: FlowCar = _cars_t[j]
			var o_is_loop := other.is_loop
			var ospan := _l_len if o_is_loop else _f_len
			var odir := other.direction
			var s_b: float = other.flow_s + odir * other.current_speed_mps * t_off
			if o_is_loop:
				s_b = fposmod(s_b, ospan)
			else:
				s_b = clampf(s_b, 0.0, ospan)
			var ob_lat := 0.0
			var ob_y := 0.0
			if other.avoid_active and (other.avoid_t + t_off) < other.avoid_dur:
				var ooff: Vector2 = other.avoid_offsets_at(other.avoid_t + t_off)
				ob_lat = ooff.x
				ob_y = ooff.y
			_fill_sample(o_is_loop, s_b)
			var tb := _samp_tan
			var rxb_x := -tb.z
			var rxb_z := tb.x
			var rxb_l2 := rxb_x * rxb_x + rxb_z * rxb_z
			var rzb_x: float
			var rzb_z: float
			if rxb_l2 < 1e-6:
				rxb_x = 1.0
				rxb_z = 0.0
				rzb_x = odir
				rzb_z = 0.0
			else:
				var rxb_inv := 1.0 / sqrt(rxb_l2)
				rxb_x *= rxb_inv
				rxb_z *= rxb_inv
				rzb_x = rxb_z * odir
				rzb_z = -rxb_x * odir
			var tot_lat_b := other.lateral_m + other.lane_offset + other.dodge_lat_m + ob_lat
			var pbx := _samp_pt.x + rxb_x * tot_lat_b
			var pby := _samp_pt.y + other.y_offset + other.dodge_y_m + ob_y
			var pbz := _samp_pt.z + rxb_z * tot_lat_b
			if absf(pax - pbx) > 28.0 or absf(paz - pbz) > 28.0:
				continue
			if (pay - hay - (CAR_PLAYER_HEADROOM_M + 0.5) >= pby) or (pby - _car_hy[j] - (CAR_PLAYER_HEADROOM_M + 0.5) >= pay):
				continue
			if _obb_overlaps_xz_fast(pax, paz, axx, axz, rza_x, rza_z, hax, haz,
					pbx, pbz, -rzb_z, rzb_x, rzb_x, rzb_z, _car_hx[j], _car_hz[j], 1.2):
				return false
		for ei in _ext_n:
			var epx := _ext_px[ei] + _ext_vx[ei] * t_off
			var epy := _ext_py[ei] + _ext_vy[ei] * t_off
			var epz := _ext_pz[ei] + _ext_vz[ei] * t_off
			if absf(pax - epx) > 28.0 or absf(paz - epz) > 28.0:
				continue
			if (pay - hay - (CAR_PLAYER_HEADROOM_M + 0.5) >= epy) or (epy - _ext_hy[ei] - (CAR_PLAYER_HEADROOM_M + 0.5) >= pay):
				continue
			if _obb_overlaps_xz_fast(pax, paz, axx, axz, rza_x, rza_z, hax, haz,
					epx, epz, _ext_rxx[ei], _ext_rxz[ei], _ext_rzx[ei], _ext_rzz[ei], _ext_hx[ei], _ext_hz[ei], 1.2):
				return false
	return true


func _maybe_trigger_avoidances() -> void:
	if _time < 1.5:
		return
	var feeder_len: float = _f_len if _f_count >= 2 else 2696.0
	var loop_len: float = _l_len if _l_count >= 2 else 4893.0
	# Only pure-lateral swerves: never trigger low vertical bumps over roofs.
	const AVOID_CANDS := [
		Vector2(3.0, 0.0), Vector2(-3.0, 0.0),
	]
	var cs := _car_s
	var cdspd := _car_des_spd
	var chz := _car_hz
	var cdodge := _car_is_dodging
	var cvis := _car_visible
	for lane_set in [[_feeder_lanes, false, feeder_len], [_loop_lanes, true, loop_len]]:
		var lanes_arr: Array = lane_set[0]
		var is_loop: bool = bool(lane_set[1])
		var span: float = float(lane_set[2])
		var s_hi := span - (90.0 if is_loop else 120.0)
		var s_lo := 90.0 if is_loop else 40.0
		for lane_i in lanes_arr.size():
			var arr: Array = lanes_arr[lane_i]
			var n := arr.size()
			if n < 2:
				continue
			var limit := n if is_loop else (n - 1)
			for i in limit:
				var car: FlowCar = arr[i]
				var ci := car.flow_index
				if cvis[ci] == 0 or cdodge[ci] != 0 or car == _player_car:
					continue
				if car.avoid_count >= FlowCar.MAX_AVOIDS_PER_CAR or car.avoid_cooldown > 0.0:
					continue
				var fs := cs[ci]
				if fs < s_lo or fs > s_hi:
					continue
				var ahead: FlowCar = arr[(i + 1) % n]
				var ai := ahead.flow_index
				if cdspd[ci] <= cdspd[ai] + 0.4:
					continue
				var ds: float = cs[ai] - fs
				if ds <= 0.0:
					ds += span
				if ds - (chz[ci] + chz[ai]) > 28.0:
					continue
				if absf(_curv_at_fast(is_loop, fs)) > 0.008:
					continue
				var nbr_cnt := _collect_flat_nbrs(ci, _car_px[ci], _car_pz[ci], 32.0, 2)
				for cand in AVOID_CANDS:
					var lat_a: float = (cand as Vector2).x
					var y_a: float = (cand as Vector2).y
					if lane_i == 0 and lat_a < 0.0:
						continue
					if lane_i == LANES.size() - 1 and lat_a > 0.0:
						continue
					if _verify_avoidance_obb_clear(car, is_loop, lat_a, y_a, 2.6, nbr_cnt):
						car.start_avoidance(lat_a, y_a, 2.6)
						cdodge[ci] = 1
						_car_special[ci] = 1
						break


func _car_holds_priority(car_a: FlowCar, car_b: FlowCar) -> bool:
	if car_a == _player_car:
		return true
	if car_b == _player_car:
		return false
	var ra := 0 if car_a.is_loop else 1
	var rb := 0 if car_b.is_loop else 1
	if ra != rb:
		return ra < rb
	if car_a.lane == car_b.lane:
		var span: float = _l_len if ra == 0 else _f_len
		var ds: float = car_b.flow_s - car_a.flow_s
		if ra == 0:
			ds = fposmod(ds + span * 0.5, span) - span * 0.5
		if absf(ds) > 0.5:
			return ds < 0.0
	if car_a.lane != car_b.lane:
		return car_a.lane < car_b.lane
	return car_a.get_instance_id() < car_b.get_instance_id()


func _ensure_fut_pose(j: int, feeder_len: float, loop_len: float) -> void:
	if _fut_stamp[j] == _step_tick:
		return
	_fut_stamp[j] = _step_tick
	var b_is_loop := _car_is_loop[j] != 0
	var b_dodging := _car_is_dodging[j] != 0
	var b_s0 := _car_s[j]
	var b_dir := _car_dir[j]
	var b_spd := _car_spd[j]
	var b_lat0 := _car_lat[j] + _car_lane_off[j]
	var b_y0 := _car_yoff[j]
	var b_dlat0 := 0.0
	var b_dy0 := 0.0
	var b_dlat_t := 0.0
	var b_dy_t := 0.0
	var b_ret := false
	if b_dodging:
		var other: FlowCar = _cars_t[j]
		b_dlat0 = other.dodge_lat_m
		b_dy0 = other.dodge_y_m
		b_dlat_t = other.dodge_lat_target
		b_dy_t = other.dodge_y_target
		b_ret = other.dodge_hold_t <= 0.0
	var l_pos := _l_pos
	var l_tan := _l_tan
	var l_len := _l_len
	var l_m2 := _l_count - 2
	var f_pos := _f_pos
	var f_tan := _f_tan
	var f_len := _f_len
	var f_m2 := _f_count - 2
	var base := j * 3
	for k in 3:
		var t_off := _FUT_T0 if k == 0 else (_FUT_T1 if k == 1 else _FUT_T2)
		var sb := b_s0 + b_dir * b_spd * t_off
		var pb_loop := b_is_loop
		if not b_is_loop:
			if sb >= feeder_len:
				pb_loop = true
				sb = fposmod(_loop_handoff_s + (sb - feeder_len), loop_len)
			else:
				sb = clampf(sb, 0.0, feeder_len)
		else:
			sb = fposmod(sb, loop_len)
		var pt_b: Vector3
		var tb: Vector3
		if pb_loop:
			var db := fposmod(sb, l_len)
			var ib := mini(int(db), l_m2)
			var fb := db - float(ib)
			pt_b = l_pos[ib].lerp(l_pos[ib + 1], fb)
			tb = l_tan[ib].lerp(l_tan[ib + 1], fb)
		else:
			var db2 := clampf(sb, 0.0, f_len)
			var ib2 := mini(int(db2), f_m2)
			var fb2 := db2 - float(ib2)
			pt_b = f_pos[ib2].lerp(f_pos[ib2 + 1], fb2)
			tb = f_tan[ib2].lerp(f_tan[ib2 + 1], fb2)
		var rxb_x := -tb.z
		var rxb_z := tb.x
		var rxb_l2 := rxb_x * rxb_x + rxb_z * rxb_z
		var bzx: float
		var bzz: float
		if rxb_l2 < 1e-6:
			rxb_x = 1.0
			rxb_z = 0.0
			bzx = b_dir
			bzz = 0.0
		else:
			var rxb_inv := 1.0 / sqrt(rxb_l2)
			rxb_x *= rxb_inv
			rxb_z *= rxb_inv
			bzx = rxb_z * b_dir
			bzz = -rxb_x * b_dir
		var d_lat_b := (move_toward(b_dlat0, 0.0, 4.0 * t_off) if b_ret else move_toward(b_dlat0, b_dlat_t, 5.2 * t_off)) if b_dodging else 0.0
		var d_y_b := (move_toward(b_dy0, 0.0, 4.0 * t_off) if b_ret else move_toward(b_dy0, b_dy_t, 8.6 * t_off)) if b_dodging else 0.0
		var b_lat := b_lat0 + d_lat_b
		var idx := base + k
		_fut_px[idx] = pt_b.x + rxb_x * b_lat
		_fut_py[idx] = pt_b.y + b_y0 + d_y_b
		_fut_pz[idx] = pt_b.z + rxb_z * b_lat
		_fut_rxx[idx] = -bzz
		_fut_rxz[idx] = bzx
		_fut_rzx[idx] = bzx
		_fut_rzz[idx] = bzz


func _is_dodge_trajectory_clear_fast(car_a: FlowCar, dlat: float, dy: float, buf: PackedInt32Array, nbr_cnt: int,
		t_samples: Array, feeder_len: float, loop_len: float, margin_xz: float, margin_y: float, is_return := false, use_fut_cache := false) -> bool:
	var ai := car_a.flow_index
	var hax := _car_hx[ai]
	var haz := _car_hz[ai]
	var hay := _car_hy[ai]
	var a_is_loop := _car_is_loop[ai] != 0
	var a_s0 := _car_s[ai]
	var a_dir := _car_dir[ai]
	var a_spd := _car_spd[ai]
	var a_lat_0 := _car_lat[ai] + _car_lane_off[ai]
	var a_y_0 := _car_yoff[ai]
	var a_cur_dlat := car_a.dodge_lat_m
	var a_cur_dy := car_a.dodge_y_m
	var a_plain := (absf(dlat) < 0.04 and absf(a_cur_dlat) < 0.04 and absf(dy) < 0.04 and absf(a_cur_dy) < 0.04)
	var a_lane := _car_lane[ai]
	var nt := t_samples.size()
	if _pa_x.size() < nt:
		_pa_x.resize(nt)
		_pa_y.resize(nt)
		_pa_z.resize(nt)
		_pa_rxx.resize(nt)
		_pa_rxz.resize(nt)
		_pa_rzx.resize(nt)
		_pa_rzz.resize(nt)
		_pa_pinch.resize(nt)
	var lat_rate := 4.0 if is_return else 5.2
	var y_rate := 4.0 if is_return else 8.6
	var pa_x := _pa_x
	var pa_y := _pa_y
	var pa_z := _pa_z
	var pa_rxx := _pa_rxx
	var pa_rxz := _pa_rxz
	var pa_rzx := _pa_rzx
	var pa_rzz := _pa_rzz
	var pa_pinch := _pa_pinch
	var l_pos := _l_pos
	var l_tan := _l_tan
	var l_pinch := _l_pinch
	var l_len := _l_len
	var l_m2 := _l_count - 2
	var l_m1 := _l_count - 1
	var f_pos := _f_pos
	var f_tan := _f_tan
	var f_pinch := _f_pinch
	var f_len := _f_len
	var f_m2 := _f_count - 2
	var f_m1 := _f_count - 1
	# Precompute car A's poses ONCE across t_samples (reuse _fut_* cache when a_plain & use_fut_cache!).
	if use_fut_cache and a_plain:
		if _fut_stamp[ai] != _step_tick:
			_ensure_fut_pose(ai, feeder_len, loop_len)
		pa_x[0] = _car_px[ai]; pa_y[0] = _car_py[ai]; pa_z[0] = _car_pz[ai]
		pa_rxx[0] = _car_rxx[ai]; pa_rxz[0] = _car_rxz[ai]; pa_rzx[0] = _car_rzx[ai]; pa_rzz[0] = _car_rzz[ai]
		pa_pinch[0] = _car_in_pinch[ai]
		var afb := ai * 3
		for ti in range(1, nt):
			var afk := afb + (ti - 1)
			pa_x[ti] = _fut_px[afk]; pa_y[ti] = _fut_py[afk]; pa_z[ti] = _fut_pz[afk]
			pa_rxx[ti] = _fut_rxx[afk]; pa_rxz[ti] = _fut_rxz[afk]; pa_rzx[ti] = _fut_rzx[afk]; pa_rzz[ti] = _fut_rzz[afk]
			pa_pinch[ti] = _car_in_pinch[ai]
	else:
		for ti in nt:
			var t_off: float = t_samples[ti]
			if t_off <= 0.0001 and a_plain:
				pa_x[ti] = _car_px[ai]
				pa_y[ti] = _car_py[ai]
				pa_z[ti] = _car_pz[ai]
				pa_rxx[ti] = _car_rxx[ai]
				pa_rxz[ti] = _car_rxz[ai]
				pa_rzx[ti] = _car_rzx[ai]
				pa_rzz[ti] = _car_rzz[ai]
				pa_pinch[ti] = _car_in_pinch[ai]
				continue
			var sa := a_s0 + a_dir * a_spd * t_off
			var pa_loop := a_is_loop
			if not a_is_loop:
				if sa >= feeder_len:
					pa_loop = true
					sa = fposmod(_loop_handoff_s + (sa - feeder_len), loop_len)
				else:
					sa = clampf(sa, 0.0, feeder_len)
			else:
				sa = fposmod(sa, loop_len)
			var pt_a: Vector3
			var ta: Vector3
			if pa_loop:
				var da := fposmod(sa, l_len)
				var ia := mini(int(da), l_m2)
				var fa := da - float(ia)
				pt_a = l_pos[ia].lerp(l_pos[ia + 1], fa)
				ta = l_tan[ia].lerp(l_tan[ia + 1], fa)
				pa_pinch[ti] = 1 if l_pinch[mini(ia, l_m1)] != 0 else 0
			else:
				var da2 := clampf(sa, 0.0, f_len)
				var ia2 := mini(int(da2), f_m2)
				var fa2 := da2 - float(ia2)
				pt_a = f_pos[ia2].lerp(f_pos[ia2 + 1], fa2)
				ta = f_tan[ia2].lerp(f_tan[ia2 + 1], fa2)
				pa_pinch[ti] = 1 if f_pinch[mini(ia2, f_m1)] != 0 else 0
			var rxa_x := -ta.z
			var rxa_z := ta.x
			var rxa_l2 := rxa_x * rxa_x + rxa_z * rxa_z
			var rza_x: float
			var rza_z: float
			if rxa_l2 < 1e-6:
				rxa_x = 1.0
				rxa_z = 0.0
				rza_x = a_dir
				rza_z = 0.0
			else:
				var rxa_inv := 1.0 / sqrt(rxa_l2)
				rxa_x *= rxa_inv
				rxa_z *= rxa_inv
				rza_x = rxa_z * a_dir
				rza_z = -rxa_x * a_dir
			var ramp_lat := move_toward(a_cur_dlat, dlat, lat_rate * t_off)
			var ramp_y := move_toward(a_cur_dy, dy, y_rate * t_off)
			var a_lat_t := a_lat_0 + ramp_lat
			var pax := pt_a.x + rxa_x * a_lat_t
			var pay := pt_a.y + a_y_0 + ramp_y
			var paz := pt_a.z + rxa_z * a_lat_t
			var axx := -rza_z
			var axz := rza_x
			if not a_plain:
				if not _is_pose_clear_of_obstacles(pax, pay, paz, axx, axz, rza_x, rza_z, hax, haz, hay, 1.2):
					return false
			pa_x[ti] = pax
			pa_y[ti] = pay
			pa_z[ti] = paz
			pa_rxx[ti] = axx
			pa_rxz[ti] = axz
			pa_rzx[ti] = rza_x
			pa_rzz[ti] = rza_z
	# Outer loop over neighbors, inner over t_samples: hoists neighbor reads & uses SoA directly at t=0.
	var cs := _car_s
	var cspd := _car_spd
	var clat := _car_lat
	var cloff := _car_lane_off
	var cyoff := _car_yoff
	var cdir_a := _car_dir
	var cis_loop := _car_is_loop
	var clane := _car_lane
	var cpinch := _car_in_pinch
	var cdodge := _car_is_dodging
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var crxx := _car_rxx
	var crxz := _car_rxz
	var crzx := _car_rzx
	var crzz := _car_rzz
	var chx := _car_hx
	var chz := _car_hz
	var chy := _car_hy
	var a_loop_b := 1 if a_is_loop else 0
	var t_max: float = float(t_samples[nt - 1]) if nt > 0 else 0.0
	var pa_x0 := pa_x[0]
	var pa_y0 := pa_y[0]
	var pa_z0 := pa_z[0]
	var pa_fx0 := pa_rzx[0]
	var pa_fz0 := pa_rzz[0]
	var a_y_lo := minf(pa_y0, pa_y[nt - 1])
	var a_y_hi := maxf(pa_y0, pa_y[nt - 1])
	var a_rad := _car_rad[ai]
	var crad := _car_rad
	var fut_px := _fut_px
	var fut_py := _fut_py
	var fut_pz := _fut_pz
	var fut_rxx := _fut_rxx
	var fut_rxz := _fut_rxz
	var fut_rzx := _fut_rzx
	var fut_rzz := _fut_rzz
	for ni in nbr_cnt:
		var j := buf[ni]
		var b_loop_b := cis_loop[j]
		var b_is_loop := b_loop_b != 0
		var b_dodging := cdodge[j] != 0
		var b_diff_lane := (b_loop_b == a_loop_b and clane[j] != a_lane)
		if a_plain and b_diff_lane and not b_dodging and cpinch[j] == 0 and pa_pinch[0] == 0 and pa_pinch[nt - 1] == 0:
			continue
		# Exact kinematic reach cull: skip neighbors that cannot close within bounding-radius sum over [0, t_max].
		var rx0 := cpx[j] - pa_x0
		var rz0 := cpz[j] - pa_z0
		var r_sum := a_rad + crad[j] + margin_xz
		var r_sum2 := r_sum * r_sum
		var same_dir := (pa_fx0 * crzx[j] + pa_fz0 * crzz[j]) > 0.5
		var max_reach := (r_sum + 12.0 * t_max) if same_dir else (r_sum + 72.0 * t_max)
		if absf(rx0) > max_reach or absf(rz0) > max_reach:
			continue
		# Exact vertical-range cull: non-dodging neighbors stay within ~1.5m of cpy[j] over [0, t_max].
		if not b_dodging:
			var by0 := cpy[j]
			if (a_y_lo - hay - margin_y - 2.0 >= by0) or (by0 - chy[j] - margin_y - 2.0 >= a_y_hi):
				continue
		var hbx := chx[j]
		var hbz := chz[j]
		var hby := chy[j]
		if use_fut_cache:
			if _fut_stamp[j] != _step_tick:
				_ensure_fut_pose(j, feeder_len, loop_len)
			var fbase := j * 3
			for ti in nt:
				var pax := pa_x[ti]
				var pay := pa_y[ti]
				var paz := pa_z[ti]
				var pbx: float
				var pby: float
				var pbz: float
				var bxx: float
				var bxz: float
				var bzx: float
				var bzz: float
				if ti == 0:
					pbx = cpx[j]
					pbz = cpz[j]
					var dx_t := pax - pbx
					var dz_t := paz - pbz
					if dx_t * dx_t + dz_t * dz_t >= r_sum2:
						continue
					pby = cpy[j]
					if (pay - hay - margin_y >= pby) or (pby - hby - margin_y >= pay):
						continue
					bxx = crxx[j]; bxz = crxz[j]; bzx = crzx[j]; bzz = crzz[j]
				else:
					if a_plain and b_diff_lane and not b_dodging and pa_pinch[ti] == 0 and cpinch[j] == 0:
						continue
					var fk := fbase + (ti - 1)
					pbx = fut_px[fk]
					pbz = fut_pz[fk]
					var dx_t2 := pax - pbx
					var dz_t2 := paz - pbz
					if dx_t2 * dx_t2 + dz_t2 * dz_t2 >= r_sum2:
						continue
					pby = fut_py[fk]
					if (pay - hay - margin_y >= pby) or (pby - hby - margin_y >= pay):
						continue
					bxx = fut_rxx[fk]; bxz = fut_rxz[fk]; bzx = fut_rzx[fk]; bzz = fut_rzz[fk]
				if _obb_overlaps_xz_fast(pax, paz, pa_rxx[ti], pa_rxz[ti], pa_rzx[ti], pa_rzz[ti], hax, haz,
						pbx, pbz, bxx, bxz, bzx, bzz, hbx, hbz, margin_xz):
					return false
			continue
		if _fut_stamp[j] != _step_tick:
			_ensure_fut_pose(j, feeder_len, loop_len)
		var fbase_r := j * 3
		var b_s0 := cs[j]
		var b_dir := cdir_a[j]
		var b_spd := cspd[j]
		var b_lat0 := clat[j] + cloff[j]
		var b_y0 := cyoff[j]
		var b_dlat0 := 0.0
		var b_dy0 := 0.0
		var b_dlat_t := 0.0
		var b_dy_t := 0.0
		var b_returning := false
		if b_dodging:
			var other: FlowCar = _cars_t[j]
			b_dlat0 = other.dodge_lat_m
			b_dy0 = other.dodge_y_m
			b_dlat_t = other.dodge_lat_target
			b_dy_t = other.dodge_y_target
			b_returning = other.dodge_hold_t <= 0.0
		for ti in nt:
			var t_off: float = t_samples[ti]
			var pax := pa_x[ti]
			var pay := pa_y[ti]
			var paz := pa_z[ti]
			var pbx: float
			var pby: float
			var pbz: float
			var bxx: float
			var bxz: float
			var bzx: float
			var bzz: float
			if t_off <= 0.0001:
				pbx = cpx[j]
				pbz = cpz[j]
				var dx_r0 := pax - pbx
				var dz_r0 := paz - pbz
				if dx_r0 * dx_r0 + dz_r0 * dz_r0 >= r_sum2:
					continue
				pby = cpy[j]
				if (pay - hay - margin_y >= pby) or (pby - hby - margin_y >= pay):
					continue
				bxx = crxx[j]
				bxz = crxz[j]
				bzx = crzx[j]
				bzz = crzz[j]
			elif ti <= 3:
				var fkr := fbase_r + (ti - 1)
				pbx = fut_px[fkr]
				pbz = fut_pz[fkr]
				var dx_r1 := pax - pbx
				var dz_r1 := paz - pbz
				if dx_r1 * dx_r1 + dz_r1 * dz_r1 >= r_sum2:
					continue
				pby = fut_py[fkr]
				if (pay - hay - margin_y >= pby) or (pby - hby - margin_y >= pay):
					continue
				bxx = fut_rxx[fkr]; bxz = fut_rxz[fkr]; bzx = fut_rzx[fkr]; bzz = fut_rzz[fkr]
			else:
				if a_plain and b_diff_lane and not b_dodging and pa_pinch[ti] == 0 and cpinch[j] == 0:
					continue
				var sb := b_s0 + b_dir * b_spd * t_off
				var pb_loop := b_is_loop
				if not b_is_loop:
					if sb >= feeder_len:
						pb_loop = true
						sb = fposmod(_loop_handoff_s + (sb - feeder_len), loop_len)
					else:
						sb = clampf(sb, 0.0, feeder_len)
				else:
					sb = fposmod(sb, loop_len)
				var pt_b: Vector3
				var tb: Vector3
				if pb_loop:
					var db := fposmod(sb, l_len)
					var ib := mini(int(db), l_m2)
					var fb := db - float(ib)
					pt_b = l_pos[ib].lerp(l_pos[ib + 1], fb)
					tb = l_tan[ib].lerp(l_tan[ib + 1], fb)
				else:
					var db2 := clampf(sb, 0.0, f_len)
					var ib2 := mini(int(db2), f_m2)
					var fb2 := db2 - float(ib2)
					pt_b = f_pos[ib2].lerp(f_pos[ib2 + 1], fb2)
					tb = f_tan[ib2].lerp(f_tan[ib2 + 1], fb2)
				var rxb_x := -tb.z
				var rxb_z := tb.x
				var rxb_l2 := rxb_x * rxb_x + rxb_z * rxb_z
				if rxb_l2 < 1e-6:
					rxb_x = 1.0
					rxb_z = 0.0
					bzx = b_dir
					bzz = 0.0
				else:
					var rxb_inv := 1.0 / sqrt(rxb_l2)
					rxb_x *= rxb_inv
					rxb_z *= rxb_inv
					bzx = rxb_z * b_dir
					bzz = -rxb_x * b_dir
				var d_lat_b := (move_toward(b_dlat0, 0.0, 4.0 * t_off) if b_returning else move_toward(b_dlat0, b_dlat_t, 5.2 * t_off)) if b_dodging else 0.0
				var d_y_b := (move_toward(b_dy0, 0.0, 4.0 * t_off) if b_returning else move_toward(b_dy0, b_dy_t, 8.6 * t_off)) if b_dodging else 0.0
				var b_lat := b_lat0 + d_lat_b
				pbx = pt_b.x + rxb_x * b_lat
				pby = pt_b.y + b_y0 + d_y_b
				pbz = pt_b.z + rxb_z * b_lat
				if absf(pax - pbx) > 26.0 or absf(paz - pbz) > 26.0:
					continue
				if (pay - hay - margin_y >= pby) or (pby - hby - margin_y >= pay):
					continue
				bxx = -bzz
				bxz = bzx
			if _obb_overlaps_xz_fast(pax, paz, pa_rxx[ti], pa_rxz[ti], pa_rzx[ti], pa_rzz[ti], hax, haz,
					pbx, pbz, bxx, bxz, bzx, bzz, hbx, hbz, margin_xz):
				return false
	# Check injected external non-flow cars (_escorts, _target_car, _target_wave, etc.) with full +4m headroom.
	for ei in _ext_n:
		var epy0 := _ext_py[ei]
		if epy0 > 105.0 and _ext_vy[ei] >= -15.0:
			continue
		var epx0 := _ext_px[ei]
		var epz0 := _ext_pz[ei]
		if absf(pa_x[0] - epx0) > 65.0 or absf(pa_z[0] - epz0) > 65.0 or absf(pa_y0 - epy0) > 36.0:
			continue
		var evx := _ext_vx[ei]
		var evy := _ext_vy[ei]
		var evz := _ext_vz[ei]
		var erxx := _ext_rxx[ei]
		var erxz := _ext_rxz[ei]
		var erzx := _ext_rzx[ei]
		var erzz := _ext_rzz[ei]
		var ehx := _ext_hx[ei]
		var ehz := _ext_hz[ei]
		var ehy := _ext_hy[ei]
		for ti in nt:
			var t_off: float = t_samples[ti]
			var epx := epx0 + evx * t_off
			var epy := epy0 + evy * t_off
			var epz := epz0 + evz * t_off
			var pax := pa_x[ti]
			var paz := pa_z[ti]
			if absf(pax - epx) > 26.0 or absf(paz - epz) > 26.0:
				continue
			var pay := pa_y[ti]
			if (pay - hay - margin_y >= epy) or (epy - ehy - margin_y >= pay):
				continue
			if _obb_overlaps_xz_fast(pax, paz, pa_rxx[ti], pa_rxz[ti], pa_rzx[ti], pa_rzz[ti], hax, haz,
					epx, epz, erxx, erxz, erzx, erzz, ehx, ehz, margin_xz):
				return false
	return true


func _pick_clear_dodge_cand_fast(car_a: FlowCar, buf: PackedInt32Array, nbr_cnt: int,
		t_samples: Array, feeder_len: float, loop_len: float, margin_xz: float, margin_y: float) -> Vector2:
	var ai := car_a.flow_index
	var hax := _car_hx[ai]
	var haz := _car_hz[ai]
	var hay := _car_hy[ai]
	var a_is_loop := _car_is_loop[ai] != 0
	var a_s0 := _car_s[ai]
	var a_dir := _car_dir[ai]
	var a_spd := _car_spd[ai]
	var a_lat_0 := _car_lat[ai] + _car_lane_off[ai]
	var a_y_0 := _car_yoff[ai]
	var a_cur_dlat := car_a.dodge_lat_m
	var a_cur_dy := car_a.dodge_y_m
	var a_base_lat := float(car_a.lateral_m)
	var nt := t_samples.size()
	var l_pos := _l_pos
	var l_tan := _l_tan
	var l_len := _l_len
	var l_m2 := _l_count - 2
	var f_pos := _f_pos
	var f_tan := _f_tan
	var f_len := _f_len
	var f_m2 := _f_count - 2
	var ba_pt_x := _ba_pt_x
	var ba_pt_y := _ba_pt_y
	var ba_pt_z := _ba_pt_z
	var ba_rx_x := _ba_rx_x
	var ba_rx_z := _ba_rx_z
	var ba_rz_x := _ba_rz_x
	var ba_rz_z := _ba_rz_z
	# 1) Precompute car A's base spline poses ONCE across all 14 candidates.
	for ti in nt:
		var t_off: float = t_samples[ti]
		var sa := a_s0 + a_dir * a_spd * t_off
		var pa_loop := a_is_loop
		if not a_is_loop:
			if sa >= feeder_len:
				pa_loop = true
				sa = fposmod(_loop_handoff_s + (sa - feeder_len), loop_len)
			else:
				sa = clampf(sa, 0.0, feeder_len)
		else:
			sa = fposmod(sa, loop_len)
		var pt_a: Vector3
		var ta: Vector3
		if pa_loop:
			var da := fposmod(sa, l_len)
			var ia := mini(int(da), l_m2)
			var fa := da - float(ia)
			pt_a = l_pos[ia].lerp(l_pos[ia + 1], fa)
			ta = l_tan[ia].lerp(l_tan[ia + 1], fa)
		else:
			var da2 := clampf(sa, 0.0, f_len)
			var ia2 := mini(int(da2), f_m2)
			var fa2 := da2 - float(ia2)
			pt_a = f_pos[ia2].lerp(f_pos[ia2 + 1], fa2)
			ta = f_tan[ia2].lerp(f_tan[ia2 + 1], fa2)
		var rxa_x := -ta.z
		var rxa_z := ta.x
		var rxa_l2 := rxa_x * rxa_x + rxa_z * rxa_z
		var rza_x: float
		var rza_z: float
		if rxa_l2 < 1e-6:
			rxa_x = 1.0; rxa_z = 0.0; rza_x = a_dir; rza_z = 0.0
		else:
			var rxa_inv := 1.0 / sqrt(rxa_l2)
			rxa_x *= rxa_inv; rxa_z *= rxa_inv
			rza_x = rxa_z * a_dir; rza_z = -rxa_x * a_dir
		ba_pt_x[ti] = pt_a.x
		ba_pt_y[ti] = pt_a.y
		ba_pt_z[ti] = pt_a.z
		ba_rx_x[ti] = rxa_x
		ba_rx_z[ti] = rxa_z
		ba_rz_x[ti] = rza_x
		ba_rz_z[ti] = rza_z
	# 2) Precompute all relevant flow + external neighbor poses ONCE across all 14 candidates.
	var nb_t_x := _nb_t_x
	var nb_t_y := _nb_t_y
	var nb_t_z := _nb_t_z
	var nb_t_rxx := _nb_t_rxx
	var nb_t_rxz := _nb_t_rxz
	var nb_t_rzx := _nb_t_rzx
	var nb_t_rzz := _nb_t_rzz
	var nb_hx := _nb_hx
	var nb_hz := _nb_hz
	var nb_hy := _nb_hy
	var cpx := _car_px; var cpy := _car_py; var cpz := _car_pz
	var crxx := _car_rxx; var crxz := _car_rxz; var crzx := _car_rzx; var crzz := _car_rzz
	var chx := _car_hx; var chz := _car_hz; var chy := _car_hy
	var cs := _car_s; var cspd := _car_spd; var clat := _car_lat; var cloff := _car_lane_off
	var cyoff := _car_yoff; var cdir_a := _car_dir; var cis_loop := _car_is_loop; var cdodge := _car_is_dodging
	var t_max: float = float(t_samples[nt - 1])
	var pa_x0 := _car_px[ai]
	var pa_z0 := _car_pz[ai]
	var pa_fx0 := ba_rz_x[0]
	var pa_fz0 := ba_rz_z[0]
	var nb_cnt := 0
	var fut_px := _fut_px; var fut_py := _fut_py; var fut_pz := _fut_pz
	var fut_rxx := _fut_rxx; var fut_rxz := _fut_rxz; var fut_rzx := _fut_rzx; var fut_rzz := _fut_rzz
	for ni in nbr_cnt:
		if nb_cnt >= 140:
			break
		var j := buf[ni]
		var same_dir := (pa_fx0 * crzx[j] + pa_fz0 * crzz[j]) > 0.5
		var max_reach := (32.0 + 12.0 * t_max) if same_dir else (32.0 + 72.0 * t_max)
		if absf(cpx[j] - pa_x0) > max_reach or absf(cpz[j] - pa_z0) > max_reach:
			continue
		if _fut_stamp[j] != _step_tick:
			_ensure_fut_pose(j, feeder_len, loop_len)
		nb_hx[nb_cnt] = chx[j]; nb_hz[nb_cnt] = chz[j]; nb_hy[nb_cnt] = chy[j]
		var base_idx := nb_cnt * nt
		var fbase := j * 3
		nb_t_x[base_idx] = cpx[j]; nb_t_y[base_idx] = cpy[j]; nb_t_z[base_idx] = cpz[j]
		nb_t_rxx[base_idx] = crxx[j]; nb_t_rxz[base_idx] = crxz[j]; nb_t_rzx[base_idx] = crzx[j]; nb_t_rzz[base_idx] = crzz[j]
		for ti in range(1, nt):
			var idx := base_idx + ti
			var fk := fbase + (ti - 1)
			nb_t_x[idx] = fut_px[fk]; nb_t_y[idx] = fut_py[fk]; nb_t_z[idx] = fut_pz[fk]
			nb_t_rxx[idx] = fut_rxx[fk]; nb_t_rxz[idx] = fut_rxz[fk]; nb_t_rzx[idx] = fut_rzx[fk]; nb_t_rzz[idx] = fut_rzz[fk]
		nb_cnt += 1
	for ei in _ext_n:
		if nb_cnt >= 144:
			break
		var epy0 := _ext_py[ei]
		if epy0 > 105.0 and _ext_vy[ei] >= -15.0:
			continue
		var epx0 := _ext_px[ei]; var epz0 := _ext_pz[ei]
		if absf(pa_x0 - epx0) > 65.0 or absf(pa_z0 - epz0) > 65.0:
			continue
		var evx := _ext_vx[ei]; var evy := _ext_vy[ei]; var evz := _ext_vz[ei]
		var erxx := _ext_rxx[ei]; var erxz := _ext_rxz[ei]; var erzx := _ext_rzx[ei]; var erzz := _ext_rzz[ei]
		nb_hx[nb_cnt] = _ext_hx[ei]; nb_hz[nb_cnt] = _ext_hz[ei]; nb_hy[nb_cnt] = _ext_hy[ei]
		var base_idx2 := nb_cnt * nt
		for ti in nt:
			var t_off: float = t_samples[ti]
			var idx2 := base_idx2 + ti
			nb_t_x[idx2] = epx0 + evx * t_off
			nb_t_y[idx2] = epy0 + evy * t_off
			nb_t_z[idx2] = epz0 + evz * t_off
			nb_t_rxx[idx2] = erxx; nb_t_rxz[idx2] = erxz; nb_t_rzx[idx2] = erzx; nb_t_rzz[idx2] = erzz
		nb_cnt += 1
	# 3) Test all 14 candidates with ZERO spline lookups and ZERO sqrts!
	# Check flat-array neighbor OBBs FIRST, and only query static _obs_grid Dictionary if all neighbors pass!
	for cand in _DODGE_CANDS:
		var dlat: float = (cand as Vector2).x
		var dy: float = (cand as Vector2).y
		if absf(a_base_lat + dlat) > 24.0:
			continue
		var ok := true
		for ti in nt:
			var t_off: float = t_samples[ti]
			var a_lat_t := a_lat_0 + move_toward(a_cur_dlat, dlat, 5.2 * t_off)
			var pax := ba_pt_x[ti] + ba_rx_x[ti] * a_lat_t
			var pay := ba_pt_y[ti] + a_y_0 + move_toward(a_cur_dy, dy, 8.6 * t_off)
			var paz := ba_pt_z[ti] + ba_rx_z[ti] * a_lat_t
			var rza_x := ba_rz_x[ti]
			var rza_z := ba_rz_z[ti]
			var axx := -rza_z
			var axz := rza_x
			for ni2 in nb_cnt:
				var idx3 := ni2 * nt + ti
				var pbx := nb_t_x[idx3]
				var pbz := nb_t_z[idx3]
				if absf(pax - pbx) > 26.0 or absf(paz - pbz) > 26.0:
					continue
				var pby := nb_t_y[idx3]
				if (pay - hay - margin_y >= pby) or (pby - nb_hy[ni2] - margin_y >= pay):
					continue
				if _obb_overlaps_xz_fast(pax, paz, axx, axz, rza_x, rza_z, hax, haz,
						pbx, pbz, nb_t_rxx[idx3], nb_t_rxz[idx3], nb_t_rzx[idx3], nb_t_rzz[idx3],
						nb_hx[ni2], nb_hz[ni2], margin_xz):
					ok = false
					break
			if not ok:
				break
		if ok:
			for ti2 in nt:
				var t_off2: float = t_samples[ti2]
				var a_lat_t2 := a_lat_0 + move_toward(a_cur_dlat, dlat, 5.2 * t_off2)
				var pax2 := ba_pt_x[ti2] + ba_rx_x[ti2] * a_lat_t2
				var pay2 := ba_pt_y[ti2] + a_y_0 + move_toward(a_cur_dy, dy, 8.6 * t_off2)
				var paz2 := ba_pt_z[ti2] + ba_rx_z[ti2] * a_lat_t2
				var rza_x2 := ba_rz_x[ti2]
				var rza_z2 := ba_rz_z[ti2]
				if not _is_pose_clear_of_obstacles(pax2, pay2, paz2, -rza_z2, rza_x2, rza_x2, rza_z2, hax, haz, hay, 1.2):
					ok = false
					break
		if ok:
			return Vector2(dlat, dy)
	return Vector2(INF, INF)


func _step_local_avoidance(feeder_len: float, loop_len: float) -> void:
	if not _hash_valid:
		_rebuild_flat_hash(32.0)
		_hash_valid = true
	const CHECK_TIMES := [0.0, _FUT_T0, _FUT_T1, _FUT_T2]
	const CAND_TIMES := [0.0, _FUT_T0, _FUT_T1, _FUT_T2]
	const RETURN_VERT_TIMES := [0.0, _FUT_T0, _FUT_T1, _FUT_T2, 2.50, 3.20]
	const PLAN_MARGIN_Y := CAR_PLAYER_HEADROOM_M + 0.5
	const CAND_MARGIN_Y := CAR_PLAYER_HEADROOM_M + 0.35
	var n_cars := _cars_t.size()
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var crzx := _car_rzx
	var crzz := _car_rzz
	var ccx := _car_cx
	var ccz := _car_cz
	var cis_loop := _car_is_loop
	var clane := _car_lane
	var cpinch := _car_in_pinch
	var cmerge := _car_in_merge
	var cdodge := _car_is_dodging
	var cspec := _car_special
	var cs := _car_s
	var ccells := _cell_has_special
	var chash := _car_h
	var hhead := _hash_head
	var hnext := _hash_next
	var pcar_idx := int(_player_car.flow_index) if (_player_car != null and is_instance_valid(_player_car) and "flow_index" in _player_car) else -1
	var l_len_half := _l_len * 0.5
	for i in n_cars:
		if cpy[i] < -1e8:
			continue
		var is_spec := cspec[i] != 0
		if not is_spec and ccells[chash[i]] == 0:
			continue
		var cx := ccx[i]
		var cz := ccz[i]
		var car_a: FlowCar = _cars_t[i]
		if car_a == _player_car:
			continue
		var a_dodging := cdodge[i] != 0
		var a_pbits := cpinch[i]
		var a_curve_pinch := (a_pbits & 1) != 0
		var a_opp_pinch := (a_pbits & 2) != 0
		var a_merge := cmerge[i] != 0
		var a_loop := cis_loop[i]
		var a_lane := clane[i]
		var a_close := _car_close_ahead[i] != 0
		var a_px := cpx[i]
		var a_pz := cpz[i]
		var a_fx := crzx[i]
		var a_fz := crzz[i]
		# Single O(1) hash scan collecting both full neighborhood and yield threats.
		# Merge / opposite-branch pinch cars scan 64m (5x5 cells) ONLY for cross-route or
		# opposite-direction approaching cars beyond 34m so they start smooth dodging >1.0s ahead.
		var wide_scan := a_merge or a_opp_pinch
		var scan_rad := 2 if wide_scan else 1
		var scan_max_d := 64.0 if wide_scan else 34.0
		var nbr_cnt := 0
		var yield_cnt := 0
		for dz in range(-scan_rad, scan_rad + 1):
			var ncz := cz + dz
			for dx in range(-scan_rad, scan_rad + 1):
				var ncx := cx + dx
				var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				var j := hhead[h]
				while j != -1:
					if j != i and ccx[j] == ncx and ccz[j] == ncz:
						var ddx := cpx[j] - a_px
						var ddz := cpz[j] - a_pz
						var in_near := absf(ddx) <= 34.0 and absf(ddz) <= 34.0
						if in_near or (wide_scan and absf(ddx) <= scan_max_d and absf(ddz) <= scan_max_d and (cis_loop[j] != a_loop or (a_fx * crzx[j] + a_fz * crzz[j]) < 0.3)):
							if nbr_cnt < 128:
								_nbr_buf[nbr_cnt] = j
								nbr_cnt += 1
							var b_dodging := cdodge[j] != 0
							var skip_threat := false
							if not a_dodging and not b_dodging and cis_loop[j] == a_loop:
								if clane[j] != a_lane:
									if not a_curve_pinch and (cpinch[j] & 1) == 0:
										# On straight/opposite-branch pinch (bit 2), same-direction adjacent lanes are still 10m apart!
										if (not a_opp_pinch and (cpinch[j] & 2) == 0) or (a_fx * crzx[j] + a_fz * crzz[j] > 0.7):
											skip_threat = true
								elif not a_curve_pinch and (cpinch[j] & 1) == 0 and (ddx * ddx + ddz * ddz) > 625.0:
									skip_threat = true
							if not skip_threat:
								# Inline _car_holds_priority using flat SoA arrays (zero GDScript call / node property overhead).
								var holds_prio: bool
								if j == pcar_idx:
									holds_prio = false
								else:
									var b_loop := cis_loop[j]
									if a_loop != b_loop:
										holds_prio = (a_loop > b_loop) # loop (1) has priority over feeder (0)
									elif clane[j] == a_lane:
										var ds_p := cs[j] - cs[i]
										if a_loop != 0:
											ds_p = fposmod(ds_p + l_len_half, _l_len) - l_len_half
										if absf(ds_p) > 0.5:
											holds_prio = ds_p < 0.0
										else:
											holds_prio = i < j
									else:
										holds_prio = a_lane < clane[j]
								if not holds_prio:
									if yield_cnt < 128:
										_yield_buf[yield_cnt] = j
										yield_cnt += 1
					j = hnext[j]
		var has_ext_near := false
		var a_py := cpy[i]
		for ei in _ext_n:
			if absf(_ext_px[ei] - a_px) <= 52.0 and absf(_ext_pz[ei] - a_pz) <= 52.0 and absf(_ext_py[ei] - a_py) <= 32.0:
				has_ext_near = true
				break
		if nbr_cnt == 0 and not has_ext_near:
			continue
		if a_dodging:
			# Verify the FULL vertical return duration (~3.15s) before letting dodge_y_target decay back to 0.
			var has_vert_dodge := absf(car_a.dodge_y_m) > 0.15 or absf(car_a.dodge_y_target) > 0.15
			var ret_t: Array = RETURN_VERT_TIMES if has_vert_dodge else CHECK_TIMES
			if car_a.dodge_hold_t <= 0.12:
				if _is_dodge_trajectory_clear_fast(car_a, 0.0, 0.0, _nbr_buf, nbr_cnt, ret_t, feeder_len, loop_len, 1.3, PLAN_MARGIN_Y, has_vert_dodge, not has_vert_dodge):
					continue
			if absf(car_a.dodge_lat_target) > 0.05 or absf(car_a.dodge_y_target) > 0.05:
				if _is_dodge_trajectory_clear_fast(car_a, car_a.dodge_lat_target, car_a.dodge_y_target, _nbr_buf, nbr_cnt, CAND_TIMES, feeder_len, loop_len, 0.9, CAND_MARGIN_Y, false, true):
					if car_a.dodge_hold_t <= 0.12:
						car_a.dodge_hold_t = 0.55
					continue
			var best_c := _pick_clear_dodge_cand_fast(car_a, _nbr_buf, nbr_cnt, CAND_TIMES, feeder_len, loop_len, 0.9, CAND_MARGIN_Y)
			if best_c.x < 1e9:
				car_a.dodge_lat_target = best_c.x
				car_a.dodge_y_target = best_c.y
				car_a.dodge_hold_t = 0.95
				car_a.dodge_used = true
				_fut_stamp[i] = -1
			continue
		if yield_cnt == 0 and not has_ext_near:
			continue
		if _is_dodge_trajectory_clear_fast(car_a, 0.0, 0.0, _yield_buf, yield_cnt, CHECK_TIMES, feeder_len, loop_len, 1.5, PLAN_MARGIN_Y, false, true):
			continue
		var best_c2 := _pick_clear_dodge_cand_fast(car_a, _nbr_buf, nbr_cnt, CAND_TIMES, feeder_len, loop_len, 0.9, CAND_MARGIN_Y)
		if best_c2.x < 1e9:
			car_a.dodge_lat_target = best_c2.x
			car_a.dodge_y_target = best_c2.y
			car_a.dodge_hold_t = 0.95
			car_a.dodge_used = true
			cdodge[i] = 1
			cspec[i] = 1
			_fut_stamp[i] = -1


func _is_current_pose_clear_flat(car_idx: int, px: float, py: float, pz: float,
		rxx: float, rxz: float, rzx: float, rzz: float, hax: float, haz: float, hay: float,
		nbr_cnt: int, margin_xz := 0.25, extra_y := 0.2) -> bool:
	if not _is_pose_clear_of_obstacles(px, py, pz, rxx, rxz, rzx, rzz, hax, haz, hay, 1.2):
		return false
	var clear_y := CAR_PLAYER_HEADROOM_M + extra_y
	for ni in nbr_cnt:
		var j := _nbr_buf[ni]
		if j == car_idx or _car_py[j] < -1e8:
			continue
		var pbx := _car_px[j]
		var pbz := _car_pz[j]
		if absf(pbx - px) > 26.0 or absf(pbz - pz) > 26.0:
			continue
		var pby := _car_py[j]
		if (py - hay - clear_y >= pby) or (pby - _car_hy[j] - clear_y >= py):
			continue
		if _obb_overlaps_xz_fast(px, pz, rxx, rxz, rzx, rzz, hax, haz,
				pbx, pbz, _car_rxx[j], _car_rxz[j], _car_rzx[j], _car_rzz[j],
				_car_hx[j], _car_hz[j], margin_xz):
			return false
	for ei in _ext_n:
		var epx := _ext_px[ei]
		var epz := _ext_pz[ei]
		if absf(epx - px) > 26.0 or absf(epz - pz) > 26.0:
			continue
		var epy := _ext_py[ei]
		if (py - hay - clear_y >= epy) or (epy - _ext_hy[ei] - clear_y >= py):
			continue
		if _obb_overlaps_xz_fast(px, pz, rxx, rxz, rzx, rzz, hax, haz,
				epx, epz, _ext_rxx[ei], _ext_rxz[ei], _ext_rzx[ei], _ext_rzz[ei],
				_ext_hx[ei], _ext_hz[ei], margin_xz):
			return false
	return true


func _resolve_residual_overlaps(dt: float, is_init := false) -> bool:
	_rebuild_flat_hash(32.0)
	_hash_valid = true
	var moved_any := false
	var n_cars := _cars_t.size()
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var ccx := _car_cx
	var ccz := _car_cz
	var crxx := _car_rxx
	var crxz := _car_rxz
	var crzx := _car_rzx
	var crzz := _car_rzz
	var chx := _car_hx
	var chz := _car_hz
	var chy := _car_hy
	var cis_loop := _car_is_loop
	var clane := _car_lane
	var cpinch := _car_in_pinch
	var cdodge := _car_is_dodging
	var cspec := _car_special
	var hhead := _hash_head
	var hnext := _hash_next
	var extra_y := 0.25 if is_init else 0.10
	var check_y := CAR_PLAYER_HEADROOM_M + (0.20 if is_init else 0.05)
	for i in n_cars:
		if not is_init and cspec[i] == 0:
			continue
		var pay := cpy[i]
		if pay < -1e8:
			continue
		var ca: FlowCar = _cars_t[i]
		var ca_loop := cis_loop[i]
		var ca_lane := clane[i]
		var ca_plain := (cdodge[i] == 0 and cpinch[i] == 0)
		var pax := cpx[i]
		var paz := cpz[i]
		var rxx := crxx[i]
		var rxz := crxz[i]
		var rzx := crzx[i]
		var rzz := crzz[i]
		var hax := chx[i]
		var haz := chz[i]
		var hay := chy[i]
		var cx := ccx[i]
		var cz := ccz[i]
		var conflict: FlowCar = null
		for dz in range(-1, 2):
			var ncz := cz + dz
			for dx in range(-1, 2):
				var ncx := cx + dx
				var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				var j := hhead[h]
				while j != -1:
					if j != i and ((is_init and j > i) or ((not is_init) and (j > i or cspec[j] == 0))) and ccx[j] == ncx and ccz[j] == ncz:
						var pby := cpy[j]
						if pby > -1e8 and not ((pay - hay - check_y >= pby) or (pby - chy[j] - check_y >= pay)):
							var pbx := cpx[j]
							var pbz := cpz[j]
							if absf(pax - pbx) <= 22.0 and absf(paz - pbz) <= 22.0:
								# Mathematically exact pruning: ONLY skip straight-parallel different-lane non-dodging pairs outside pinch zones.
								var skip_pair := ca_plain and (cis_loop[j] == ca_loop) and (clane[j] != ca_lane) and (cdodge[j] == 0) and (cpinch[j] == 0)
								if not skip_pair and _obb_overlaps_xz_fast(pax, paz, rxx, rxz, rzx, rzz, hax, haz,
										pbx, pbz, crxx[j], crxz[j], crzx[j], crzz[j],
										chx[j], chz[j], 0.08):
									conflict = _cars_t[j]
									break
					j = hnext[j]
			if conflict != null:
				break
		var ext_conflict := false
		if conflict == null and not is_init and _ext_n > 0 and ca != _player_car:
			for ei in _ext_n:
				var epx := _ext_px[ei]
				var epz := _ext_pz[ei]
				if absf(pax - epx) > 22.0 or absf(paz - epz) > 22.0:
					continue
				var epy := _ext_py[ei]
				if (pay - hay - check_y >= epy) or (epy - _ext_hy[ei] - check_y >= pay):
					continue
				if _obb_overlaps_xz_fast(pax, paz, rxx, rxz, rzx, rzz, hax, haz,
						epx, epz, _ext_rxx[ei], _ext_rxz[ei], _ext_rzx[ei], _ext_rzz[ei],
						_ext_hx[ei], _ext_hz[ei], 0.08):
					ext_conflict = true
					break
		if conflict == null and not ext_conflict:
			continue
		var mover: FlowCar
		if ext_conflict:
			mover = ca
		else:
			mover = conflict if _car_holds_priority(ca, conflict) else ca
			if mover == _player_car:
				mover = ca if conflict == _player_car else conflict
		if mover == _player_car:
			continue
		var m_idx := mover.flow_index
		var mp_x := cpx[m_idx]
		var mp_y := cpy[m_idx]
		var mp_z := cpz[m_idx]
		var m_nbr_cnt := _collect_flat_nbrs(m_idx, mp_x, mp_z, 32.0, 1)
		var m_rxx := crxx[m_idx]
		var m_rxz := crxz[m_idx]
		var m_rzx := crzx[m_idx]
		var m_rzz := crzz[m_idx]
		var m_hx := chx[m_idx]
		var m_hz := chz[m_idx]
		var m_hy := chy[m_idx]
		var resolved := false
		for cand in _DODGE_CANDS:
			var dlat: float = clampf((cand as Vector2).x, -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M)
			var dy: float = clampf((cand as Vector2).y, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
			if absf(float(mover.lateral_m) + dlat) > 24.0:
				continue
			var d_lat_delta := dlat - float(mover.dodge_lat_m)
			var cpx_c := mp_x + m_rxx * d_lat_delta
			var cpy_c := mp_y + (dy - float(mover.dodge_y_m))
			var cpz_c := mp_z + m_rxz * d_lat_delta
			if _is_current_pose_clear_flat(m_idx, cpx_c, cpy_c, cpz_c, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, m_nbr_cnt, 0.25, extra_y):
				if ext_conflict and not is_init:
					# Smoothly steer flow car toward clear dodge target (no 1-frame teleport);
					# non-flow car's _push_clear_of_cars_m guarantees exact +4m separation this frame.
					mover.dodge_lat_target = dlat
					mover.dodge_y_target = dy
					mover.dodge_hold_t = 0.95
					mover.dodge_used = true
					_car_is_dodging[m_idx] = 1
					_car_special[m_idx] = 1
					resolved = true
					break
				mover.dodge_lat_m = dlat
				mover.dodge_y_m = dy
				mover.dodge_lat_target = dlat
				mover.dodge_y_target = dy
				mover.dodge_lat_vel = 0.0
				mover.dodge_y_vel = 0.0
				mover.dodge_hold_t = 0.85
				mover.dodge_used = true
				mover.refresh_position(_time, not is_init)
				if is_init:
					mover.prev_transform = mover.curr_transform
				else:
					mover.recompute_motion(dt)
				_sync_one_car_soa(m_idx, mover)
				moved_any = true
				resolved = true
				break
		if not resolved:
			const ALT_YS := [10.0, 12.0, 14.0, -9.8, 16.0, 18.0, 20.0, 22.0, 24.0]
			const ALT_LATS := [0.0, 4.2, -4.2]
			for alt_y in ALT_YS:
				for alt_lat in ALT_LATS:
					var dlat_a: float = clampf(float(alt_lat), -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M)
					if absf(float(mover.lateral_m) + dlat_a) > 24.0:
						continue
					var d_lat_d := dlat_a - float(mover.dodge_lat_m)
					var cpx_a := mp_x + m_rxx * d_lat_d
					var cpy_a := mp_y + (float(alt_y) - float(mover.dodge_y_m))
					var cpz_a := mp_z + m_rxz * d_lat_d
					if _is_current_pose_clear_flat(m_idx, cpx_a, cpy_a, cpz_a, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, m_nbr_cnt, 0.2, extra_y):
						mover.dodge_lat_m = dlat_a
						mover.dodge_lat_target = dlat_a
						mover.dodge_lat_vel = 0.0
						mover.dodge_y_m = float(alt_y)
						mover.dodge_y_target = clampf(float(alt_y), FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
						mover.dodge_y_vel = 0.0
						mover.dodge_hold_t = 0.95
						mover.dodge_used = true
						mover.refresh_position(_time, not is_init)
						if is_init:
							mover.prev_transform = mover.curr_transform
						else:
							mover.recompute_motion(dt)
						_sync_one_car_soa(m_idx, mover)
						moved_any = true
						resolved = true
						break
				if resolved:
					break
		if not resolved and not is_init:
			# Never blindly teleport to MAX_DODGE_Y_M without checking elevated cars above:
			# compute the lowest height strictly above every XZ-overlapping neighbor (flow + external).
			var base_y_m := mp_y - float(mover.dodge_y_m)
			var req_y := mp_y
			var clear_top := CAR_PLAYER_HEADROOM_M + extra_y + 0.25
			for ni in m_nbr_cnt:
				var nj := _nbr_buf[ni]
				if nj == m_idx or cpy[nj] < -1e8:
					continue
				if absf(cpx[nj] - mp_x) > 26.0 or absf(cpz[nj] - mp_z) > 26.0:
					continue
				if _obb_overlaps_xz_fast(mp_x, mp_z, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz,
						cpx[nj], cpz[nj], crxx[nj], crxz[nj], crzx[nj], crzz[nj], chx[nj], chz[nj], 0.2):
					req_y = maxf(req_y, cpy[nj] + clear_top + m_hy)
			for ei in _ext_n:
				if absf(_ext_px[ei] - mp_x) > 26.0 or absf(_ext_pz[ei] - mp_z) > 26.0:
					continue
				if _obb_overlaps_xz_fast(mp_x, mp_z, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz,
						_ext_px[ei], _ext_pz[ei], _ext_rxx[ei], _ext_rxz[ei], _ext_rzx[ei], _ext_rzz[ei], _ext_hx[ei], _ext_hz[ei], 0.2):
					req_y = maxf(req_y, _ext_py[ei] + clear_top + m_hy)
			var safe_dy := clampf(req_y - base_y_m, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
			if _is_current_pose_clear_flat(m_idx, mp_x, base_y_m + safe_dy, mp_z, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, m_nbr_cnt, 0.15, extra_y):
				mover.dodge_y_m = safe_dy
				mover.dodge_y_target = safe_dy
				mover.dodge_y_vel = 0.0
				mover.dodge_hold_t = 0.95
				mover.dodge_used = true
				mover.refresh_position(_time, true)
				mover.recompute_motion(dt)
				_sync_one_car_soa(m_idx, mover)
				moved_any = true
	if moved_any and not is_init:
		_rebuild_flat_hash(32.0)
	return moved_any


func _audit_step_collisions_and_accel() -> void:
	# Reuses _car_px.._car_hy and _hash_head/_hash_next built right before this.
	var n := _cars_t.size()
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var chx := _car_hx
	var chz := _car_hz
	var chy := _car_hy
	var crxx := _car_rxx
	var crxz := _car_rxz
	var crzx := _car_rzx
	var crzz := _car_rzz
	var ccx := _car_cx
	var ccz := _car_cz
	var cis_loop := _car_is_loop
	var clane := _car_lane
	var cpinch := _car_in_pinch
	var cdodge := _car_is_dodging
	var cspec := _car_special
	var hhead := _hash_head
	var hnext := _hash_next
	for i in n:
		if cspec[i] == 0:
			continue
		var pay := cpy[i]
		if pay < -1e8:
			continue
		var car_a: FlowCar = _cars_t[i]
		if car_a.inst_accel_mps2 > _main_max_accel_mps2:
			_main_max_accel_mps2 = car_a.inst_accel_mps2
		var ca_plain := (cdodge[i] == 0 and cpinch[i] == 0)
		var ca_loop := cis_loop[i]
		var ca_lane := clane[i]
		var pax := cpx[i]
		var paz := cpz[i]
		var hax := chx[i]
		var haz := chz[i]
		var ha_y := chy[i]
		var rxxa := crxx[i]
		var rxza := crxz[i]
		var rzxa := crzx[i]
		var rzza := crzz[i]
		var cx := ccx[i]
		var cz := ccz[i]
		for dz in range(-1, 2):
			var ncz := cz + dz
			for dx in range(-1, 2):
				var ncx := cx + dx
				var h := ((ncx * 73856093) ^ (ncz * 19349663)) & _HASH_MASK
				var j := hhead[h]
				while j != -1:
					if j != i and (j > i or cspec[j] == 0) and ccx[j] == ncx and ccz[j] == ncz:
						if not (ca_plain and cis_loop[j] == ca_loop and clane[j] != ca_lane and cdodge[j] == 0 and cpinch[j] == 0):
							var pby := cpy[j]
							if pby > -1e8:
								var hb_y := chy[j]
								if not ((pay - ha_y - CAR_PLAYER_HEADROOM_M >= pby) or (pby - hb_y - CAR_PLAYER_HEADROOM_M >= pay)):
									var pbx := cpx[j]
									var pbz := cpz[j]
									if absf(pax - pbx) <= 22.0 and absf(paz - pbz) <= 22.0:
										if _obb_overlaps_xz_fast(pax, paz, rxxa, rxza, rzxa, rzza, hax, haz,
												pbx, pbz, crxx[j], crxz[j], crzx[j], crzz[j],
												chx[j], chz[j], 0.0):
											_collision_count += 1
					j = hnext[j]


func _init_native_flow() -> void:
	_native_flow = TurnNativeBridge.new_instance()
	if _native_flow == null:
		return
	_mm_near_rid.resize(KINDS.size())
	_mm_far_rid.resize(KINDS.size())
	for ki in KINDS.size():
		var mmn: MultiMesh = _mm_near_arr[ki]
		var mmf: MultiMesh = _mm_far_arr[ki]
		_mm_near_rid[ki] = mmn.get_rid() if mmn != null else RID()
		_mm_far_rid[ki] = mmf.get_rid() if mmf != null else RID()
	_light_mm_rid = _light_mm.get_rid() if _light_mm != null else RID()
	_native_flow.flow_init_paths(
		_f_pos.to_byte_array().to_float32_array(), _f_tan.to_byte_array().to_float32_array(),
		_f_curv, _f_min_c70, _f_max_c70, _f_pinch, _f_merge, _f_len,
		_l_pos.to_byte_array().to_float32_array(), _l_tan.to_byte_array().to_float32_array(),
		_l_curv, _l_min_c70, _l_max_c70, _l_pinch, _l_merge, _l_len, _loop_handoff_s)
	var m_obs := _obs_cx.size()
	var obs_f32 := PackedFloat32Array()
	obs_f32.resize(m_obs * 6)
	for oi in m_obs:
		var o := oi * 6
		obs_f32[o + 0] = _obs_cx[oi]
		obs_f32[o + 1] = _obs_cz[oi]
		obs_f32[o + 2] = _obs_hx[oi]
		obs_f32[o + 3] = _obs_hz[oi]
		obs_f32[o + 4] = _obs_y0[oi]
		obs_f32[o + 5] = _obs_y1[oi]
	_native_flow.flow_init_obstacles(obs_f32)
	var kc := PackedInt32Array()
	kc.resize(KINDS.size())
	for ki in KINDS.size():
		kc[ki] = _mm_near_arr[ki].instance_count if _mm_near_arr[ki] != null else 0
	var tf_cnt := PackedInt32Array()
	tf_cnt.resize(_target_feeder_counts.size())
	for li in _target_feeder_counts.size():
		tf_cnt[li] = int(_target_feeder_counts[li])
	var n := _cars_t.size()
	var cs := PackedFloat32Array()
	cs.resize(n * 31)
	for i in n:
		var o := i * 31
		cs[o + 0] = _car_hx[i]
		cs[o + 1] = _car_hz[i]
		cs[o + 2] = _car_hy[i]
		cs[o + 3] = _car_des_spd[i]
		cs[o + 4] = _car_lat[i]
		cs[o + 5] = _car_yoff[i]
		cs[o + 6] = _car_dir[i]
		cs[o + 7] = _car_bob_ph[i]
		cs[o + 8] = float(_car_kind_idx[i])
		cs[o + 9] = float(_car_lane[i])
		var pc: Color = _car_paint_custom[i] if _car_paint_custom[i] is Color else Color.WHITE
		cs[o + 10] = pc.r
		cs[o + 11] = pc.g
		cs[o + 12] = pc.b
		cs[o + 13] = _light_f_sx[i]
		cs[o + 14] = _light_r_sx[i]
		cs[o + 15] = _light_s_sz[i]
		cs[o + 16] = _light_f_lz[i]
		cs[o + 17] = _light_r_lz[i]
		cs[o + 18] = _light_s_lx[i]
		for lci in 4:
			var lc: Color = _car_light_cols[i * 4 + lci] if _car_light_cols[i * 4 + lci] is Color else Color.WHITE
			cs[o + 19 + lci * 3 + 0] = lc.r
			cs[o + 19 + lci * 3 + 1] = lc.g
			cs[o + 19 + lci * 3 + 2] = lc.b
	_native_flow.flow_init_cars(kc, tf_cnt, cs)
	if _native_flow.has_method("flow_set_lod_distances"):
		if TurnNativeBridge.is_llvmpipe():
			_native_flow.flow_set_lod_distances(34.0, 380.0)
		else:
			_native_flow.flow_set_lod_distances(88.0, 520.0)
	_sync_native_flow_state()


func _sync_native_flow_state() -> void:
	if _native_flow == null:
		return
	var n := _cars_t.size()
	var st := PackedFloat32Array()
	st.resize(n * 20)
	for i in n:
		var c: FlowCar = _cars_t[i]
		var o := i * 20
		st[o + 0] = _car_s[i]
		st[o + 1] = _car_spd[i]
		st[o + 2] = 1.0 if _car_is_loop[i] != 0 else 0.0
		st[o + 3] = _car_lane_off[i]
		st[o + 4] = _car_lane_off_t[i]
		st[o + 5] = c.dodge_lat_m
		st[o + 6] = c.dodge_lat_target
		st[o + 7] = c.dodge_lat_vel
		st[o + 8] = c.dodge_y_m
		st[o + 9] = c.dodge_y_target
		st[o + 10] = c.dodge_y_vel
		st[o + 11] = c.dodge_hold_t
		st[o + 12] = 1.0 if c.avoid_active else 0.0
		st[o + 13] = c.avoid_t
		st[o + 14] = c.avoid_dur
		st[o + 15] = c.avoid_lat_amp
		st[o + 16] = c.avoid_y_amp
		st[o + 17] = c.avoid_cooldown
		st[o + 18] = 1.0 if c.visible else 0.0
		st[o + 19] = 1.0 if c.just_teleported else 0.0
		_car_visible[i] = 1 if c.visible else 0
	_native_flow.flow_sync_state(st, _time)


func _sync_one_car_from_native(ci: int, px_m: float, py_m: float, pz_m: float, fx2: float, fz2: float, s_v: float, spd_v: float, is_lp: int, sync_global: bool, has_dt: bool, inv_dt: float) -> void:
	var car2: FlowCar = _cars_t[ci]
	car2.flow_s = s_v
	car2.current_speed_mps = spd_v
	var want_rk := "loop" if is_lp != 0 else "feeder"
	if car2.route_kind != want_rk:
		car2.route_kind = want_rk
		car2.is_loop = (is_lp != 0)
		car2._path = _loop_path if is_lp != 0 else _feeder_path
	if py_m < -1e8:
		return
	var prev_xf := car2.curr_transform
	car2.prev_transform = prev_xf
	var orig_w := Vector3(px_m * U, py_m * U, pz_m * U)
	var b_xf := Basis(Vector3(-fz2, 0.0, fx2), Vector3(0.0, 1.0, 0.0), Vector3(-fx2, 0.0, -fz2))
	var xfc := Transform3D(b_xf, orig_w)
	car2.curr_transform = xfc
	if sync_global:
		car2.global_transform = xfc
	if car2.just_teleported:
		car2.prev_transform = xfc
		car2.world_velocity = Vector3.ZERO
		car2.step_delta = Vector3.ZERO
		car2.yaw_delta = 0.0
		var y0 := atan2(fx2, fz2)
		car2._curr_yaw = y0
		car2._prev_yaw = y0
		car2.just_teleported = false
	else:
		var sd3 := Vector3(orig_w.x - prev_xf.origin.x, orig_w.y - prev_xf.origin.y, orig_w.z - prev_xf.origin.z)
		car2.step_delta = Vector3(sd3.x, 0.0, sd3.z)
		if has_dt:
			car2.world_velocity = sd3 * inv_dt
			var pyaw := car2._curr_yaw
			var cyaw := atan2(fx2, fz2)
			car2._prev_yaw = pyaw
			car2._curr_yaw = cyaw
			car2.yaw_delta = wrapf(cyaw - pyaw, -PI, PI)


func _step_native(dt: float) -> void:
	_step_tick += 1
	var n_cars := _cars_t.size()
	var dirty := false
	for ci in n_cars:
		var c: FlowCar = _cars_t[ci]
		var vis_b := 1 if c.visible else 0
		if vis_b != _car_visible[ci] or c.just_teleported:
			dirty = true
			break
	if dirty:
		_sync_native_flow_state()
	var pcar_idx := int(_player_car.flow_index) if (_player_car != null and is_instance_valid(_player_car) and "flow_index" in _player_car) else -1
	var focus_pos_m := Vector3.ZERO
	var has_focus := false
	if pcar_idx >= 0 and pcar_idx < n_cars:
		focus_pos_m = Vector3(_car_px[pcar_idx], _car_py[pcar_idx], _car_pz[pcar_idx])
		has_focus = true
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	var has_cam := false
	var cam_pos_m := focus_pos_m
	var planes := PackedFloat32Array()
	if cam != null and is_instance_valid(cam):
		has_cam = true
		cam_pos_m = cam.global_position * INV_U
		planes = TurnNativeBridge.get_frustum_planes(cam)
		if not has_focus:
			focus_pos_m = cam_pos_m
			has_focus = true
	if _ext_flat.size() != _ext_n * 13:
		_ext_flat.resize(_ext_n * 13)
	for ei in _ext_n:
		var eo := ei * 13
		_ext_flat[eo + 0] = _ext_px[ei]
		_ext_flat[eo + 1] = _ext_py[ei]
		_ext_flat[eo + 2] = _ext_pz[ei]
		_ext_flat[eo + 3] = _ext_vx[ei]
		_ext_flat[eo + 4] = _ext_vy[ei]
		_ext_flat[eo + 5] = _ext_vz[ei]
		_ext_flat[eo + 6] = _ext_rxx[ei]
		_ext_flat[eo + 7] = _ext_rxz[ei]
		_ext_flat[eo + 8] = _ext_rzx[ei]
		_ext_flat[eo + 9] = _ext_rzz[ei]
		_ext_flat[eo + 10] = _ext_hx[ei]
		_ext_flat[eo + 11] = _ext_hz[ei]
		_ext_flat[eo + 12] = _ext_hy[ei]
	var counts: PackedInt32Array = _native_flow.flow_step(
		dt, _time, pcar_idx, has_focus, focus_pos_m.x, focus_pos_m.z,
		has_cam, cam_pos_m, planes, _ext_flat)
	_car_px = _native_flow.flow_get_px()
	_car_py = _native_flow.flow_get_py()
	_car_pz = _native_flow.flow_get_pz()
	_car_rzx = _native_flow.flow_get_fx()
	_car_rzz = _native_flow.flow_get_fz()
	_car_s = _native_flow.flow_get_s()
	_car_spd = _native_flow.flow_get_spd()
	_car_is_loop = _native_flow.flow_get_is_loop()
	var has_dt := dt > 0.0001
	var inv_dt := 1.0 / maxf(dt, 0.0001)
	if counts.size() >= 15:
		_collision_count = counts[14]
		if counts[13] != 0:
			var w_idx: PackedInt32Array = _native_flow.flow_get_wrapped_indices()
			for wi in w_idx:
				_cars_t[wi].just_teleported = true
				_sync_one_car_from_native(wi, _car_px[wi], _car_py[wi], _car_pz[wi], _car_rzx[wi], _car_rzz[wi], _car_s[wi], _car_spd[wi], _car_is_loop[wi], false, false, inv_dt)
	var near_idx: PackedInt32Array = _native_flow.flow_get_near_indices()
	var fx_f := focus_pos_m.x
	var fz_f := focus_pos_m.z
	for ni in near_idx:
		var px_n := _car_px[ni]
		var pz_n := _car_pz[ni]
		var d2_f := (px_n - fx_f) * (px_n - fx_f) + (pz_n - fz_f) * (pz_n - fz_f)
		var sync_g := has_focus and ((ni == pcar_idx) or (d2_f < 4225.0) or (_cars_t[ni].get_child_count() > 0))
		_sync_one_car_from_native(ni, px_n, _car_py[ni], pz_n, _car_rzx[ni], _car_rzz[ni], _car_s[ni], _car_spd[ni], _car_is_loop[ni], sync_g, has_dt, inv_dt)
	if counts.size() >= 13:
		for ki in KINDS.size():
			var mmn: MultiMesh = _mm_near_arr[ki]
			if mmn != null:
				var ncnt := counts[ki]
				mmn.visible_instance_count = ncnt
				if ncnt > 0:
					RenderingServer.multimesh_set_buffer(_mm_near_rid[ki], _native_flow.flow_get_near_buf(ki))
			var mmf: MultiMesh = _mm_far_arr[ki]
			if mmf != null:
				var fcnt := counts[KINDS.size() + ki]
				mmf.visible_instance_count = fcnt
				if fcnt > 0:
					RenderingServer.multimesh_set_buffer(_mm_far_rid[ki], _native_flow.flow_get_far_buf(ki))
		if _light_mm != null:
			var lcnt := counts[12]
			_light_mm.visible_instance_count = lcnt
			if lcnt > 0:
				RenderingServer.multimesh_set_buffer(_light_mm_rid, _native_flow.flow_get_light_buf())


func _step(dt: float) -> void:
	if _native_flow != null:
		_step_native(dt)
		return
	_step_tick += 1
	var feeder_len: float = _f_len if _f_count >= 2 else 2696.0
	var loop_len: float = _l_len if _l_count >= 2 else 4893.0
	var focus_pos_m := Vector3.ZERO
	var has_focus := false
	var cam_fwd_x := 0.0
	var cam_fwd_z := 1.0
	var ppos := Vector3(1e12, 0, 0)
	var has_player := false
	if _player_car != null and is_instance_valid(_player_car):
		ppos = _player_car.curr_transform.origin
		has_player = true
		focus_pos_m = ppos * INV_U
		has_focus = true
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	var has_cam := false
	var cam_pos_m := focus_pos_m
	if cam != null and is_instance_valid(cam):
		has_cam = true
		cam_pos_m = cam.global_position * INV_U
		var cfwd := -cam.global_transform.basis.z
		var fl2 := cfwd.x * cfwd.x + cfwd.z * cfwd.z
		if fl2 > 1e-6:
			var finv := 1.0 / sqrt(fl2)
			cam_fwd_x = cfwd.x * finv
			cam_fwd_z = cfwd.z * finv
		if not has_focus:
			focus_pos_m = cam_pos_m
			has_focus = true

	# 1) Exact O(N) 1D lane-follow on ALL 10 lanes every frame (60 Hz, zero staggering).
	for lane_i in _feeder_lanes.size():
		_step_lane_follow(_feeder_lanes[lane_i], _feeder_path, feeder_len, dt, true, lane_i)
	for lane_j in _loop_lanes.size():
		_step_lane_follow(_loop_lanes[lane_j], _loop_path, loop_len, dt, false, lane_j)

	# 2) Exact O(N) local avoidance on ALL cars every frame (60 Hz, +4m headroom + smooth ramp).
	_step_local_avoidance(feeder_len, loop_len)
	_maybe_trigger_avoidances()

	# 3) Advance ALL 416 cars smoothly every frame (100% 60 Hz, flat SoA + fused motion).
	var n_cars := _cars_t.size()
	var fx_focus := focus_pos_m.x
	var fz_focus := focus_pos_m.z
	var f_count_m2 := _f_count - 2
	var l_count_m2 := _l_count - 2
	var t_bob1 := _time * 1.35
	var t_bob2 := _time * 3.1
	if _car_scaled_xf.size() < n_cars:
		_car_scaled_xf.resize(n_cars)
	var cs := _car_s
	var cspd := _car_spd
	var clat := _car_lat
	var cyoff := _car_yoff
	var cdir_a := _car_dir
	var cbob := _car_bob_ph
	var cis_loop := _car_is_loop
	var cpinch := _car_in_pinch
	var cmerge := _car_in_merge
	var cdodge := _car_is_dodging
	var cclose := _car_close_ahead
	var cspec := _car_special
	var cloff := _car_lane_off
	var cloff_t := _car_lane_off_t
	var ctele := _car_teleported
	var cvis := _car_visible
	var any_wrap := false
	var dt_safe := maxf(dt, 0.0001)
	var inv_dt := 1.0 / dt_safe
	var lat_step_dt := 0.55 * dt
	var ret_step_dt := 4.0 * dt
	for ci in n_cars:
		var is_l := cis_loop[ci] != 0
		var fs := cs[ci] + cdir_a[ci] * cspd[ci] * dt
		cs[ci] = fs
		if (not is_l and fs >= feeder_len) or (is_l and fs >= loop_len):
			any_wrap = true
		var c_adv: FlowCar = _cars_t[ci]
		c_adv.flow_s = fs
		if cloff[ci] != cloff_t[ci]:
			var lo := move_toward(cloff[ci], cloff_t[ci], lat_step_dt)
			cloff[ci] = lo
			c_adv.lane_offset = lo
		if cdodge[ci] != 0:
			if c_adv.dodge_hold_t > 0.0:
				c_adv.dodge_hold_t = maxf(0.0, c_adv.dodge_hold_t - dt)
			elif c_adv.dodge_lat_target != 0.0 or c_adv.dodge_y_target != 0.0:
				if c_adv.dodge_lat_target != 0.0:
					c_adv.dodge_lat_target = move_toward(c_adv.dodge_lat_target, 0.0, ret_step_dt)
				if c_adv.dodge_y_target != 0.0:
					c_adv.dodge_y_target = move_toward(c_adv.dodge_y_target, 0.0, ret_step_dt)
			if c_adv.dodge_lat_m != 0.0 or c_adv.dodge_lat_target != 0.0 or c_adv.dodge_lat_vel != 0.0:
				var lat_st := FlowCar._step_dodge_axis(c_adv.dodge_lat_m, c_adv.dodge_lat_vel, clampf(c_adv.dodge_lat_target, -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M), 5.5, 24.0, dt)
				c_adv.dodge_lat_m = clampf(lat_st.x, -FlowCar.MAX_DODGE_LAT_M, FlowCar.MAX_DODGE_LAT_M)
				c_adv.dodge_lat_vel = lat_st.y
			if c_adv.dodge_y_m != 0.0 or c_adv.dodge_y_target != 0.0 or c_adv.dodge_y_vel != 0.0:
				var y_st := FlowCar._step_dodge_axis(c_adv.dodge_y_m, c_adv.dodge_y_vel, clampf(c_adv.dodge_y_target, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M), 11.5, 42.0, dt)
				c_adv.dodge_y_m = clampf(y_st.x, FlowCar.MIN_DODGE_Y_M, FlowCar.MAX_DODGE_Y_M)
				c_adv.dodge_y_vel = y_st.y
			if c_adv.avoid_active:
				c_adv.avoid_t += dt
				if c_adv.avoid_t >= c_adv.avoid_dur:
					c_adv.avoid_active = false
					c_adv.avoid_t = 0.0
					c_adv.avoid_lat_amp = 0.0
					c_adv.avoid_y_amp = 0.0
					c_adv.avoid_cooldown = 16.0
			if c_adv.dodge_hold_t <= 0.0 and absf(c_adv.dodge_lat_m) <= 0.04 and absf(c_adv.dodge_y_m) <= 0.04 and absf(c_adv.dodge_lat_target) <= 0.04 and absf(c_adv.dodge_y_target) <= 0.04 and not c_adv.avoid_active:
				cdodge[ci] = 0
		if c_adv.avoid_cooldown > 0.0:
			c_adv.avoid_cooldown = maxf(0.0, c_adv.avoid_cooldown - dt)

	# Seamless route handoff: only run lane scan on frames when a car crossed span.
	if any_wrap:
		for lane_i in LANES.size():
			var f_arr: Array[FlowCar] = _feeder_lanes[lane_i]
			var l_arr: Array[FlowCar] = _loop_lanes[lane_i]
			for fi in range(f_arr.size() - 1, -1, -1):
				var car: FlowCar = f_arr[fi]
				var fci := car.flow_index
				if cs[fci] >= feeder_len:
					var dst_s := fposmod(_loop_handoff_s + (cs[fci] - feeder_len), loop_len)
					car.switch_path(_loop_path, dst_s, "loop")
					cs[fci] = dst_s
					cis_loop[fci] = 1
					f_arr.remove_at(fi)
					l_arr.append(car)
			var target_fc: int = int(_target_feeder_counts[lane_i])
			for li in range(l_arr.size() - 1, -1, -1):
				var car: FlowCar = l_arr[li]
				var lci := car.flow_index
				if cs[lci] >= loop_len:
					var wrapped_s: float = fposmod(cs[lci], loop_len)
					var near_player: bool = (_player_car == car) or (has_player and car.curr_transform.origin.distance_squared_to(ppos) < (240.0 * U) * (240.0 * U))
					if f_arr.size() < target_fc and not near_player:
						var tail_s: float = feeder_len
						for fc_i in f_arr.size():
							tail_s = minf(tail_s, cs[f_arr[fc_i].flow_index])
						if tail_s > 20.0:
							car.switch_path(_feeder_path, wrapped_s, "feeder")
							cs[lci] = wrapped_s
							cis_loop[lci] = 0
							l_arr.remove_at(li)
							f_arr.append(car)
							car.just_teleported = true
							ctele[lci] = 1
							continue
					car.flow_s = wrapped_s
					cs[lci] = wrapped_s

	# 4) Fused spline sample + transform + motion + SoA update for ALL 416 cars every frame (60 Hz).
	var l_pos := _l_pos
	var l_tan := _l_tan
	var l_pinch := _l_pinch
	var l_merge := _l_merge
	var f_pos := _f_pos
	var f_tan := _f_tan
	var f_pinch := _f_pinch
	var f_merge := _f_merge
	var cpx := _car_px
	var cpy := _car_py
	var cpz := _car_pz
	var crxx := _car_rxx
	var crxz := _car_rxz
	var crzx := _car_rzx
	var crzz := _car_rzz
	var has_dt := dt > 0.0001
	var pcar_idx := int(_player_car.flow_index) if (_player_car != null and is_instance_valid(_player_car) and "flow_index" in _player_car) else -1
	for ci2 in n_cars:
		var car2: FlowCar = _cars_t[ci2]
		var pt2: Vector3
		var tan2: Vector3
		var in_p: int
		var in_m: int
		var fs2 := cs[ci2]
		if cis_loop[ci2] != 0:
			var d := fposmod(fs2, _l_len)
			var i0 := mini(int(d), l_count_m2)
			var t := d - float(i0)
			pt2 = l_pos[i0].lerp(l_pos[i0 + 1], t)
			tan2 = l_tan[i0].lerp(l_tan[i0 + 1], t)
			in_p = l_pinch[i0]
			in_m = l_merge[i0]
		else:
			var d2 := clampf(fs2, 0.0, _f_len)
			var i2 := mini(int(d2), f_count_m2)
			var t2 := d2 - float(i2)
			pt2 = f_pos[i2].lerp(f_pos[i2 + 1], t2)
			tan2 = f_tan[i2].lerp(f_tan[i2 + 1], t2)
			in_p = f_pinch[i2]
			in_m = f_merge[i2]
		cpinch[ci2] = in_p
		cmerge[ci2] = in_m
		var is_d := cdodge[ci2]
		cspec[ci2] = 1 if (in_p != 0 or in_m != 0 or is_d != 0 or cclose[ci2] != 0) else 0
		var fx_d := pt2.x - fx_focus
		var fz_d := pt2.z - fz_focus
		var d2_focus := fx_d * fx_d + fz_d * fz_d
		var need_motion: bool = (not has_focus) or (d2_focus < 78400.0) # 280m radius covers all platform/escort/player queries
		var sync_xf: bool = has_focus and need_motion and ((ci2 == pcar_idx) or (d2_focus < 4225.0) or (car2.get_child_count() > 0))
		var bob := sin(t_bob1 + cbob[ci2]) * 0.09
		var lat_tot := clat[ci2] + cloff[ci2]
		var y_add := cyoff[ci2] + bob
		if is_d != 0:
			lat_tot += car2.dodge_lat_m
			y_add += car2.dodge_y_m
			if car2.avoid_active and car2.avoid_dur > 0.001:
				var uu := clampf(car2.avoid_t / car2.avoid_dur, 0.0, 1.0)
				var ss := sin(PI * uu)
				var bump := ss * ss
				lat_tot += car2.avoid_lat_amp * bump
				y_add += car2.avoid_y_amp * bump
		var r_x := -tan2.z
		var r_z := tan2.x
		var r_l2 := r_x * r_x + r_z * r_z
		var fx2: float
		var fz2: float
		var cdir := cdir_a[ci2]
		if r_l2 < 1e-6:
			r_x = 1.0
			r_z = 0.0
			fx2 = cdir
			fz2 = 0.0
		else:
			if absf(r_l2 - 1.0) > 0.01:
				var r_inv := 1.0 / sqrt(r_l2)
				r_x *= r_inv
				r_z *= r_inv
			fx2 = r_z * cdir
			fz2 = -r_x * cdir
		var px_m := pt2.x + r_x * lat_tot
		var py_m := pt2.y + y_add
		var pz_m := pt2.z + r_z * lat_tot
		var prev_xf := car2.curr_transform
		car2.prev_transform = prev_xf
		var orig_w := Vector3(px_m * U, py_m * U, pz_m * U)
		var b_xf := Basis(Vector3(-fz2, 0.0, fx2), Vector3(0.0, 1.0, 0.0), Vector3(-fx2, 0.0, -fz2))
		var xfc := Transform3D(b_xf, orig_w)
		car2.curr_transform = xfc
		if sync_xf:
			car2.global_transform = xfc
		if ctele[ci2] != 0 or car2.just_teleported:
			car2.prev_transform = xfc
			car2.world_velocity = Vector3.ZERO
			car2.step_delta = Vector3.ZERO
			car2.yaw_delta = 0.0
			car2.inst_accel_mps2 = 0.0
			if need_motion:
				var y0 := atan2(fx2, fz2)
				car2._curr_yaw = y0
				car2._prev_yaw = y0
			car2.just_teleported = false
			ctele[ci2] = 0
		elif need_motion:
			var sd3 := Vector3(orig_w.x - prev_xf.origin.x, 0.0, orig_w.z - prev_xf.origin.z)
			car2.step_delta = sd3
			if has_dt:
				var prev_v3 := car2.world_velocity
				var wv3 := sd3 * inv_dt
				car2.world_velocity = wv3
				var pyaw := car2._curr_yaw
				var cyaw := atan2(fx2, fz2)
				car2._prev_yaw = pyaw
				car2._curr_yaw = cyaw
				car2.yaw_delta = wrapf(cyaw - pyaw, -PI, PI)
				if prev_v3.length_squared() > 0.01:
					var acc3 := (wv3 - prev_v3).length() * INV_U * inv_dt
					car2.inst_accel_mps2 = acc3
					if acc3 > _main_max_accel_mps2:
						_main_max_accel_mps2 = acc3
				else:
					car2.inst_accel_mps2 = 0.0
		if cvis[ci2] == 0 and not car2.visible:
			cpy[ci2] = -1e9
		else:
			cpx[ci2] = px_m
			cpy[ci2] = py_m
			cpz[ci2] = pz_m
			crxx[ci2] = -fz2
			crxz[ci2] = fx2
			crzx[ci2] = fx2
			crzz[ci2] = fz2

	# 5) Advance injected external cars by dt so residual overlap compares flow & non-flow at the same timestamp (t + dt).
	for ei_adv in _ext_n:
		_ext_px[ei_adv] += _ext_vx[ei_adv] * dt
		_ext_py[ei_adv] += _ext_vy[ei_adv] * dt
		_ext_pz[ei_adv] += _ext_vz[ei_adv] * dt
	# Exact every-frame residual overlap guard (ALL special cars vs ALL 416 cars + external cars, strict +4m headroom).
	_resolve_residual_overlaps(dt, false)
	_audit_step_collisions_and_accel()

	# 6) Pack ALL visible MultiMeshes (near + far + lights) EVERY frame at 100% 60 Hz.
	_pack_multimeshes(has_cam, cam_pos_m, cam_fwd_x, cam_fwd_z, true)


func reset_flow_telemetry() -> void:
	_collision_count = 0
	_main_max_accel_mps2 = 0.0
	if _native_flow != null:
		_native_flow.flow_reset_telemetry()
	for car in cars:
		if is_instance_valid(car) and "inst_accel_mps2" in car:
			car.inst_accel_mps2 = 0.0


func get_flow_stats() -> Dictionary:
	if _native_flow != null:
		var tel: Vector4 = _native_flow.flow_get_telemetry()
		return {
			"collisions": int(tel.x),
			"max_avoid_count": int(tel.z),
			"dodge_cars": int(tel.w),
			"main_max_accel_mps2": float(tel.y),
			"car_count": cars.size(),
		}
	var max_avoid := 0
	var dodge_cars := 0
	for car in cars:
		if is_instance_valid(car):
			if "avoid_count" in car:
				max_avoid = maxi(max_avoid, int(car.avoid_count))
			if "dodge_used" in car and bool(car.dodge_used):
				dodge_cars += 1
	return {
		"collisions": _collision_count,
		"max_avoid_count": max_avoid,
		"dodge_cars": dodge_cars,
		"main_max_accel_mps2": _main_max_accel_mps2,
		"car_count": cars.size(),
	}


func get_cars() -> Array:
	return cars


func set_active(on: bool) -> void:
	visible = on


func _sw_weld_flow_mesh(am: ArrayMesh, grid_res: int) -> void:
	var tn := TurnNativeBridge.inst()
	if am == null or tn == null:
		return
	var sc := am.get_surface_count()
	var new_surfs: Array = []
	var changed := false
	for s in sc:
		var mat := am.surface_get_material(s)
		var prim := am.surface_get_primitive_type(s)
		var arr := am.surface_get_arrays(s)
		if prim == Mesh.PRIMITIVE_TRIANGLES and not arr.is_empty() and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()
			var tri_n := (idx.size() if idx.size() >= 3 else verts.size()) / 3
			if tri_n > 60:
				var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] is PackedVector3Array else PackedVector3Array()
				var w: PackedInt32Array = tn.weld_mesh_indices(verts, norms, idx, grid_res, 0.12)
				if w.size() >= 3 and w.size() < tri_n * 3:
					arr[Mesh.ARRAY_INDEX] = w
					changed = true
		new_surfs.append({"prim": prim, "arr": arr, "mat": mat})
	if changed:
		am.clear_surfaces()
		for ns in new_surfs:
			am.add_surface_from_arrays(ns["prim"], ns["arr"])
			if ns["mat"] != null:
				am.surface_set_material(am.get_surface_count() - 1, ns["mat"])
