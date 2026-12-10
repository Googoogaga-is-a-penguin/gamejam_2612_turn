class_name WorldSnapshot
extends RefCounted

## Pure-POD deterministic world snapshot, pre-action pose archive, and ActionHistory.
## Designed for <= 0.25 ms main-thread capture (zero SceneTree walks, zero Node allocations).

const SimKin = preload("res://core/sim_kinematics.gd")
const TurnNativeBridgeScript = preload("res://core/turn_native_bridge.gd")

const MAX_PROJECTILES := 16
const MAX_PLATFORMS := 28
const PLATFORM_RADIUS_SQ := 6400.0 # 80 m
const U := 1.0 / 0.547
const INV_U := 0.547


class ActionRecord extends RefCounted:
	var action_id: int = 0
	var sim_tick: int = 0
	var sim_time_s: float = 0.0
	var action_kind: StringName = &""
	var move_id: StringName = &""
	var pose_state: Dictionary = {}
	var snapshot: RefCounted = null


class ActionHistory extends RefCounted:
	const CAP := 16
	const MAX_AGE_S := 2.2

	var _records: Array[ActionRecord] = []

	func push(rec: ActionRecord) -> void:
		if rec == null:
			return
		_records.append(rec)
		while _records.size() > CAP:
			_records.pop_front()
		prune_old(rec.sim_time_s)

	func prune_old(now_sim_time_s: float) -> void:
		while _records.size() > 1:
			var front := _records[0]
			if now_sim_time_s - front.sim_time_s > MAX_AGE_S:
				_records.pop_front()
			else:
				break

	func find_action_record(action_id: int) -> ActionRecord:
		for i in range(_records.size()):
			var rec := _records[i]
			if rec != null and rec.action_id == action_id:
				return rec
		return null

	func latest() -> ActionRecord:
		if _records.is_empty():
			return null
		return _records[_records.size() - 1]

	func size() -> int:
		return _records.size()

	func clear() -> void:
		_records.clear()


var meta: Dictionary = {}
var player: Dictionary = {}
var target_enemy: Dictionary = {}
var backup_enemies: Array = []
var projectiles: Array = []
var dynamic_platforms: Array = []
var static_refs: Dictionary = {}
var enemy_descs: Array = []
var rig_desc: SimKin.RigKinematicsDesc = null

# Static level bundle cache keyed by level instance_id (main-thread only).
static var _static_cache: Dictionary = {}
static var _prop_map_cache: Dictionary = {}
static var _traffic_node_cache: Dictionary = {}
static var _cam_proj_cache: Dictionary = {}
static var _cam_xf_frame: int = -1
static var _cam_xf_id: int = 0
static var _cam_xf_cached: Transform3D = Transform3D.IDENTITY
static var _cam_proj_cached: Vector4 = Vector4.ZERO
static var _cam_xf_pos: Vector3 = Vector3.ZERO
static var _cam_xf_inv: Transform3D = Transform3D.IDENTITY
static var _cam_xf_frustum: PackedFloat32Array = PackedFloat32Array()
static var _cached_params_node: Node = null
static var _cached_params_dirty: bool = true
static var _cached_params_atk: String = ""
static var _cached_params_dict: Dictionary = {}
static var _flow_skip_id: int = 0
static var _flow_skip_usec: int = 0
static var _flow_skip_cm: Vector3 = Vector3.ZERO
static var _flow_skip_mind: float = 0.0


static func warm_prespawned_enemies(level_obj: Object, extra_enemies: Array) -> void:
	if level_obj == null:
		return
	_get_or_build_static_refs(level_obj)
	var dyn_plats: Array = _capture_platforms(level_obj, Vector3.ZERO, null)
	for e in extra_enemies:
		if e != null and (not (e is Object) or is_instance_valid(e)):
			var eo := e as Object
			SimKin.extract_enemy_desc(eo)
			_capture_enemy(eo, 0, dyn_plats, level_obj, null)


static func clear_static_caches() -> void:
	_static_cache.clear()
	_prop_map_cache.clear()
	_traffic_node_cache.clear()
	_cam_proj_cache.clear()
	_cam_xf_frame = -1
	_cam_xf_id = 0
	_cam_xf_cached = Transform3D.IDENTITY
	_cam_proj_cached = Vector4.ZERO
	_cam_xf_frustum = PackedFloat32Array()
	_cached_params_node = null
	_cached_params_dirty = true
	_cached_params_atk = ""
	_cached_params_dict = {}
	_flow_skip_id = 0
	_flow_skip_usec = 0
	_flow_skip_cm = Vector3.ZERO
	_flow_skip_mind = 0.0


static func _on_params_changed(_a = null, _b = null) -> void:
	_cached_params_dirty = true


static func _find_params_node() -> Node:
	if _cached_params_node != null and is_instance_valid(_cached_params_node) and _cached_params_node.is_inside_tree():
		return _cached_params_node
	_cached_params_node = null
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var r := (ml as SceneTree).root
	if r == null:
		return null
	var p_direct := r.get_node_or_null("P")
	if p_direct != null and p_direct.has_method("getf"):
		_cached_params_node = p_direct
		_connect_params_signals(p_direct)
		return _cached_params_node
	for c in r.get_children():
		if c.has_method("getf") and c.has_method("set_value") and c.has_method("gets"):
			_cached_params_node = c
			_connect_params_signals(c)
			break
	return _cached_params_node


static func _connect_params_signals(pn: Node) -> void:
	_cached_params_dirty = true
	var cb := Callable(WorldSnapshot, "_on_params_changed")
	if pn.has_signal(&"changed") and not pn.is_connected(&"changed", cb):
		pn.connect(&"changed", cb)
	if pn.has_signal(&"bulk_changed") and not pn.is_connected(&"bulk_changed", cb):
		pn.connect(&"bulk_changed", cb)


static func _capture_active_params(last_attack: String) -> Dictionary:
	var pn := _find_params_node()
	if pn == null:
		return {}
	var atk_key := last_attack if not last_attack.is_empty() else "slash_fwd"
	if not _cached_params_dirty and _cached_params_atk == atk_key and not _cached_params_dict.is_empty():
		return _cached_params_dict
	var atk_dmg := 1.0
	var dmg_path := "attack.%s.damage" % atk_key
	var vals_v: Variant = pn.get("_vals")
	if not (vals_v is Dictionary) or (vals_v as Dictionary).has(dmg_path):
		var ad_v: Variant = pn.call("getf", dmg_path)
		if (ad_v is float or ad_v is int) and float(ad_v) > 0.0:
			atk_dmg = float(ad_v)
	var dash_dist := SimKin._f(pn.call("getf", "dash.distance"), 3.00 * U)
	var dash_dur := maxf(SimKin._f(pn.call("getf", "dash.duration"), 0.28), 0.01)
	_cached_params_dict = {
		"attack_damage": atk_dmg,
		"move.decel": SimKin._f(pn.call("getf", "move.decel"), 36.9 * U),
		"move.air_decel": SimKin._f(pn.call("getf", "move.air_decel"), 2.0 * U),
		"move.facing_camera": SimKin._s(pn.call("gets", "move.facing_mode"), "camera") == "camera",
		"dash.distance": dash_dist,
		"dash.duration": dash_dur,
		"dash_speed": dash_dist / dash_dur,
		"rules.one_hit_kill": SimKin._b(pn.call("getb", "rules.one_hit_kill"), true),
		"rules.player_hp": SimKin._f(pn.call("getf", "rules.player_hp"), 1.0),
		"rules.hit_damage_scale": SimKin._f(pn.call("getf", "rules.hit_damage_scale"), 0.34),
		"rules.invuln_time": SimKin._f(pn.call("getf", "rules.invuln_time"), 0.5),
		"rules.god_mode": SimKin._b(pn.call("getb", "rules.god_mode"), false),
		"rules.vision_occlusion": SimKin._b(pn.call("getb", "rules.vision_occlusion"), false),
		"rules.predict_always": SimKin._b(pn.call("getb", "rules.predict_always"), false),
		"mob.block_when_visible": SimKin._b(pn.call("getb", "mob.block_when_visible"), true),
		"mob.damage": SimKin._f(pn.call("getf", "mob.damage"), 1.0),
		"mob.speed": SimKin._f(pn.call("getf", "mob.speed"), 2.84 * U),
		"mob.aggro_range": SimKin._f(pn.call("getf", "mob.aggro_range"), 32.8 * U),
		"mob.attack_range": SimKin._f(pn.call("getf", "mob.attack_range"), 3.39 * U),
		"mob.windup": SimKin._f(pn.call("getf", "mob.windup"), 0.52),
		"mob.active": SimKin._f(pn.call("getf", "mob.active"), 0.16),
		"mob.recovery": SimKin._f(pn.call("getf", "mob.recovery"), 0.55),
		"archer.speed": SimKin._f(pn.call("getf", "archer.speed"), 2.41 * U),
		"archer.keep_dist": SimKin._f(pn.call("getf", "archer.keep_dist"), 10.9 * U),
		"archer.aggro_range": SimKin._f(pn.call("getf", "archer.aggro_range"), 32.8 * U),
		"archer.fire_interval": SimKin._f(pn.call("getf", "archer.fire_interval"), 2.4),
		"archer.telegraph": SimKin._f(pn.call("getf", "archer.telegraph"), 0.55),
		"archer.arrow_speed": SimKin._f(pn.call("getf", "archer.arrow_speed"), 16.4 * U),
		"archer.arrow_damage": SimKin._f(pn.call("getf", "archer.arrow_damage"), 1.0),
		"archer.parry_counter": SimKin._b(pn.call("getb", "archer.parry_counter"), true),
		"archer.counter_speed": SimKin._f(pn.call("getf", "archer.counter_speed"), 18.6 * U),
		"sentry.speed": SimKin._f(pn.call("getf", "sentry.speed"), 7.0 * U),
		"sentry.retreat_speed": SimKin._f(pn.call("getf", "sentry.retreat_speed"), 6.0 * U),
		"jump.gravity": SimKin._f(pn.call("getf", "jump.gravity"), 24.0),
		"parry.auto_aim": SimKin._b(pn.call("getb", "parry.auto_aim"), true),
		"parry.melee_block": SimKin._b(pn.call("getb", "parry.melee_block"), true),
		"parry.reflect_speed": SimKin._f(pn.call("getf", "parry.reflect_speed"), 1.5),
		"parry.radius": SimKin._f(pn.call("getf", "parry.radius"), 3.83 * U),
		"parry.intercept_margin": SimKin._f(pn.call("getf", "parry.intercept_margin"), 0.33 * U),
		"parry.plan_lead": SimKin._f(pn.call("getf", "parry.plan_lead"), 0.55),
		"parry.arc_deg": SimKin._f(pn.call("getf", "parry.arc_deg"), 160.0),
	}
	_cached_params_atk = atk_key
	_cached_params_dirty = false
	return _cached_params_dict


static func capture(scene_or_level: Object, player_obj: Object, action_kind: StringName = &"",
		move_id: StringName = &"", action_id: int = 0, pre_action_pose: Dictionary = {},
		include_nearby_traffic: bool = true) -> RefCounted:
	var snap := new()

	var main_scene: Object = null
	var level_obj: Object = null
	if scene_or_level != null:
		if scene_or_level.get("level") != null:
			main_scene = scene_or_level
			level_obj = scene_or_level.get("level")
		else:
			level_obj = scene_or_level
			main_scene = scene_or_level.get("main")
			if main_scene == null and scene_or_level is Node:
				main_scene = (scene_or_level as Node).get_parent()

	var sim_tick := 0
	var sim_time_s := 0.0
	var rng_state := 0x70422612
	var cam_obj: Object = null
	var proj_mgr: Object = null
	if main_scene != null:
		var mid := main_scene.get_instance_id()
		var mpm: Variant = _prop_map_cache.get(mid)
		if not (mpm is Dictionary):
			mpm = {
				"st": &"sim_tick" in main_scene,
				"ts": &"sim_time_s" in main_scene,
				"rng": &"sim_rng_state" in main_scene,
				"cam": main_scene.get("cam"),
				"proj": main_scene.get("proj") if main_scene.get("proj") != null else main_scene.get("projectiles"),
			}
			_prop_map_cache[mid] = mpm
		var mmap := mpm as Dictionary
		if mmap["st"]:
			var m_st: Variant = main_scene.get("sim_tick")
			if m_st is int or m_st is float:
				sim_tick = int(m_st)
		if mmap["ts"]:
			var m_ts: Variant = main_scene.get("sim_time_s")
			if m_ts is float or m_ts is int:
				sim_time_s = float(m_ts)
		if mmap["rng"]:
			var m_rng: Variant = main_scene.get("sim_rng_state")
			if m_rng is int or m_rng is float:
				rng_state = int(m_rng)
		var mc: Variant = mmap["cam"]
		if mc is Object and is_instance_valid(mc):
			cam_obj = mc as Object
		var mp: Variant = mmap["proj"]
		if mp is Object and is_instance_valid(mp):
			proj_mgr = mp as Object
	if proj_mgr == null and level_obj != null:
		proj_mgr = level_obj.get("proj")
		if proj_mgr == null:
			proj_mgr = level_obj.get("projectiles")
	if proj_mgr == null and player_obj != null:
		proj_mgr = player_obj.get("projectiles")
	if cam_obj == null and level_obj != null:
		cam_obj = level_obj.get("cam")

	if sim_tick == 0 and player_obj != null:
		var p_st: Variant = player_obj.get("sim_tick")
		if p_st is int or p_st is float:
			sim_tick = int(p_st)
	if sim_time_s == 0.0 and player_obj != null:
		var p_ts: Variant = player_obj.get("sim_time_s")
		if p_ts is float or p_ts is int:
			sim_time_s = float(p_ts)

	# Immutable cached level geometry/nav/walls/params/traffic paths
	snap.static_refs = _get_or_build_static_refs(level_obj)

	var cam_pos := Vector3.ZERO
	var cam_yaw := 0.0
	var cam_pitch := 0.0
	var cam_frustum := PackedFloat32Array()
	var cam_inv_xf := Transform3D.IDENTITY
	var cam_proj := Vector4.ZERO
	var cam3d: Camera3D = null
	if cam_obj != null:
		cam3d = cam_obj as Camera3D if cam_obj is Camera3D else (
			cam_obj.get("camera") as Camera3D if (cam_obj.get("camera") is Camera3D) else null
		)
		if cam3d == null and cam_obj is Node3D:
			var cn := cam_obj as Node3D
			cam_pos = cn.global_position if cn.is_inside_tree() else cn.position
		elif cam3d == null and cam_obj.get("pos") is Vector3:
			cam_pos = cam_obj.get("pos")
		var cy_v: Variant = cam_obj.get("yaw")
		if cy_v is float or cy_v is int:
			cam_yaw = float(cy_v)
		var cp_v: Variant = cam_obj.get("pitch")
		if cp_v is float or cp_v is int:
			cam_pitch = float(cp_v)

	var zero_g := false
	var gravity := 24.0
	var dyn_bboxes: Array = []
	var lkind := ""
	var lstate := ""
	if level_obj != null:
		var lid_pm := level_obj.get_instance_id()
		var lpm: Variant = _prop_map_cache.get(lid_pm)
		if not (lpm is Dictionary):
			lpm = {
				"zero_g": &"zero_g" in level_obj,
				"gravity": &"gravity" in level_obj,
				"building_boxes": &"building_boxes" in level_obj,
				"kind": &"kind" in level_obj,
				"state": &"state" in level_obj,
			}
			_prop_map_cache[lid_pm] = lpm
		var lmap := lpm as Dictionary
		if lmap["zero_g"]:
			zero_g = bool(level_obj.get("zero_g"))
		if lmap["gravity"]:
			var gv: Variant = level_obj.get("gravity")
			if gv is float or gv is int:
				gravity = float(gv)
		if lmap["building_boxes"]:
			var lbb: Variant = level_obj.get("building_boxes")
			if lbb is Array and not (lbb as Array).is_empty():
				dyn_bboxes = lbb as Array
		if lmap["kind"]:
			var kv: Variant = level_obj.get("kind")
			if kv != null:
				lkind = str(kv)
		if lmap["state"]:
			var sv: Variant = level_obj.get("state")
			if sv != null:
				lstate = str(sv)
	if lkind.is_empty():
		lkind = SimKin._s(snap.static_refs.get("level_kind"), "")
	if not zero_g and player_obj != null:
		zero_g = bool(player_obj.get("zero_g_mode"))

	var last_atk := ""
	if player_obj != null:
		var la_v: Variant = player_obj.get("last_attack")
		if la_v != null:
			last_atk = str(la_v)
	var active_params := _capture_active_params(last_atk)

	snap.meta = {
		"action_id": action_id,
		"sim_tick": sim_tick,
		"sim_time_s": sim_time_s,
		"action_kind": action_kind,
		"move_id": move_id,
		"rng_state": rng_state,
		"zero_g": zero_g,
		"gravity": gravity,
		"cam_pos": cam_pos,
		"cam_yaw": cam_yaw,
		"cam_pitch": cam_pitch,
		"cam_frustum": cam_frustum,
		"cam_inv_xf": cam_inv_xf,
		"cam_proj": cam_proj,
		"active_params": active_params,
		"building_boxes": dyn_bboxes,
		"level_kind": lkind,
		"level_state": lstate,
	}

	# Capture Player POD
	var ppos := Vector3.ZERO
	var rig_obj: Variant = player_obj.get("rig") if player_obj != null else null
	var facing_cam := SimKin._b(active_params.get("move.facing_camera"), true)
	if player_obj != null:
		snap.player = _capture_player(player_obj, pre_action_pose, rig_obj, zero_g, last_atk, cam_obj, facing_cam)
		ppos = snap.player.get("pos", Vector3.ZERO) as Vector3
		snap.rig_desc = SimKin.extract_rig_desc(rig_obj as Object if rig_obj is Object else null)
	else:
		snap.rig_desc = SimKin.extract_rig_desc(null)

	# Capture nearby dynamic traffic platforms (capped at MAX_PLATFORMS, <= 80 m)
	var stand_car_ref: Object = null
	if player_obj != null:
		var sc: Variant = player_obj.get("riding_car")
		if not (sc is Object):
			sc = player_obj.get("stand_car")
		if sc is Object:
			stand_car_ref = sc as Object
	if include_nearby_traffic and level_obj != null:
		snap.dynamic_platforms = _capture_platforms(level_obj, ppos, stand_car_ref)
	if stand_car_ref != null:
		var sc_id := stand_car_ref.get_instance_id()
		var sc_idx := _find_platform_idx(snap.dynamic_platforms, sc_id)
		snap.player["stand_car_id"] = sc_id
		snap.player["stand_car_idx"] = sc_idx
		if sc_idx >= 0 and sc_idx < snap.dynamic_platforms.size():
			var car_vel: Vector3 = (snap.dynamic_platforms[sc_idx] as Dictionary).get("vel", Vector3.ZERO)
			var p_vel: Vector3 = snap.player.get("vel", Vector3.ZERO)
			# Avoid double-counting carrier velocity with Galilean step_delta carry
			if car_vel.length_squared() > 1e-4:
				snap.player["vel"] = p_vel - car_vel

	# Capture Enemies (prefer combat_targets, exclude EnergyHub, sorted by distance to player)
	var raw_enemies: Array = []
	if level_obj != null:
		if level_obj.has_method("combat_targets"):
			var ct: Variant = level_obj.call("combat_targets")
			if ct is Array:
				raw_enemies = ct as Array
		elif level_obj.get("enemies") is Array:
			raw_enemies = level_obj.get("enemies") as Array

	var alive_list: Array = []
	for e in raw_enemies:
		if e == null or not is_instance_valid(e):
			continue
		if e is Object:
			var eo := e as Object
			if eo.get("alive") == false:
				continue
			var eid_chk := eo.get_instance_id()
			var epm: Variant = _prop_map_cache.get(eid_chk)
			var ek := ""
			var eeid := ""
			var has_gp := false
			if epm is Dictionary:
				var em_d := epm as Dictionary
				ek = String(em_d.get("kind_s", ""))
				eeid = String(em_d.get("eid_s", ""))
				has_gp = bool(em_d.get("has_gp", false))
			else:
				ek = SimKin._s(eo.get("kind"), "")
				eeid = SimKin._s(eo.get("enemy_id"), "")
				has_gp = eo.has_method("ground_position")
			if ek == "hub" or eeid == "energy_hub":
				continue
			var epos := Vector3.ZERO
			if has_gp:
				var gp_v: Variant = eo.call("ground_position")
				if gp_v is Vector3:
					epos = gp_v as Vector3
			elif e is Node3D:
				var en := e as Node3D
				epos = en.global_position if en.is_inside_tree() else en.position
			alive_list.append({"obj": e, "dist_sq": epos.distance_squared_to(ppos)})

	if alive_list.size() > 1:
		alive_list.sort_custom(func(a, b): return float(a["dist_sq"]) < float(b["dist_sq"]))

	var cam_matches_live := false
	if not alive_list.is_empty() and cam3d != null:
		var cid := cam3d.get_instance_id()
		var live_cxf := cam3d.global_transform if cam3d.is_inside_tree() else cam3d.transform
		var cxf := live_cxf
		if cam_obj != null and cam_obj != cam3d and cam_obj.get("first_person") == true and cam_obj.has_method("fp_transform"):
			var fp_v: Variant = cam_obj.call("fp_transform")
			if fp_v is Transform3D:
				cxf = fp_v as Transform3D
		cam_matches_live = cxf.is_equal_approx(live_cxf)
		var cur_fov := cam3d.fov
		var cur_near := cam3d.near
		var cur_far := cam3d.far
		var cp_cached: Variant = _cam_proj_cache.get(cid)
		if cp_cached is Array and (cp_cached as Array).size() == 4 \
				and absf(float((cp_cached as Array)[0]) - cur_fov) < 1e-4 \
				and absf(float((cp_cached as Array)[1]) - cur_near) < 1e-5 \
				and absf(float((cp_cached as Array)[2]) - cur_far) < 1e-3:
			cam_proj = (cp_cached as Array)[3] as Vector4
		elif cam3d.projection == Camera3D.PROJECTION_PERSPECTIVE:
			var cproj := cam3d.get_camera_projection()
			cam_proj = Vector4(
				1.0 / maxf(absf(cproj.x.x), 1e-6),
				1.0 / maxf(absf(cproj.y.y), 1e-6),
				cur_near,
				cur_far
			)
			_cam_proj_cache[cid] = [cur_fov, cur_near, cur_far, cam_proj]
		if cid == _cam_xf_id and cxf == _cam_xf_cached and cam_proj == _cam_proj_cached and _cam_xf_frustum.size() == 24:
			cam_pos = _cam_xf_pos
			cam_inv_xf = _cam_xf_inv
			cam_frustum = _cam_xf_frustum
		else:
			cam_pos = cxf.origin
			cam_inv_xf = cxf.affine_inverse()
			if cam_proj.x > 0.0 and cam_proj.y > 0.0 and cam_proj.w > cam_proj.z:
				cam_frustum = SimKin.build_frustum_planes(cxf, cam_proj)
			else:
				cam_frustum = TurnNativeBridgeScript.get_frustum_planes(cam3d)
			_cam_xf_id = cid
			_cam_xf_cached = cxf
			_cam_proj_cached = cam_proj
			_cam_xf_pos = cam_pos
			_cam_xf_inv = cam_inv_xf
			_cam_xf_frustum = cam_frustum
		snap.meta["cam_pos"] = cam_pos
		snap.meta["cam_frustum"] = cam_frustum
		snap.meta["cam_inv_xf"] = cam_inv_xf
		snap.meta["cam_proj"] = cam_proj

	var p_swing_serial := int(snap.player.get("swing_id", -1))
	var p_is_atk := SimKin._b((snap.player.get("rig_state", {}) as Dictionary).get("is_attacking"), false)
	var max_cap_enemies := 8
	var cap_n := mini(alive_list.size(), max_cap_enemies)
	var wave_alive_cnt := alive_list.size()
	if level_obj != null and level_obj.has_method("current_wave_alive_count"):
		var cw_v := SimKin._i(level_obj.call("current_wave_alive_count"), -1)
		if cw_v >= 0:
			wave_alive_cnt = cw_v
	snap.meta["wave_alive_count"] = wave_alive_cnt
	snap.meta["all_wave_enemies_captured"] = (cap_n >= wave_alive_cnt and cap_n > 0)
	var capture_live_seen := action_kind != &"" and cap_n <= 2 and cam_matches_live and cam3d != null
	var enemy_id_to_idx: Dictionary = {}
	for i in cap_n:
		var eobj: Object = alive_list[i]["obj"]
		var edesc := SimKin.extract_enemy_desc(eobj)
		var desc_idx := snap.enemy_descs.size()
		snap.enemy_descs.append(edesc)
		var edata := _capture_enemy(eobj, desc_idx, snap.dynamic_platforms, level_obj, cam3d if capture_live_seen else null)
		if p_is_atk and p_swing_serial > 0 and int(edata.get("last_hit_serial", -1)) == p_swing_serial:
			var sh_ids: PackedInt64Array = snap.player.get("swing_hit_ids", PackedInt64Array())
			var eid_i := eobj.get_instance_id()
			if not sh_ids.has(eid_i):
				sh_ids.append(eid_i)
				snap.player["swing_hit_ids"] = sh_ids
		enemy_id_to_idx[eobj.get_instance_id()] = i
		if i == 0:
			snap.target_enemy = edata
		else:
			snap.backup_enemies.append(edata)

	# Capture Active Projectiles (capped at MAX_PROJECTILES)
	if proj_mgr != null:
		var p_items_chk: Variant = proj_mgr.get("items")
		if p_items_chk is Array and not (p_items_chk as Array).is_empty():
			snap.projectiles = _capture_projectiles(proj_mgr, ppos, enemy_id_to_idx)

	return snap


static func _get_or_build_static_refs(level_obj: Object) -> Dictionary:
	if level_obj == null:
		return {
			"walls_f32": PackedFloat32Array(),
			"solids": [],
			"solids_f32": PackedFloat32Array(),
			"arena_bounds": AABB(Vector3(-60, -20, -60), Vector3(120, 80, 120)),
			"cover": [],
			"building_boxes": [],
			"level_geometry": null,
			"active_params": {},
			"traffic_paths": [],
		}
	var lid := level_obj.get_instance_id()
	var src_geom_v: Variant = level_obj.get("geometry")
	var src_geom_id := (src_geom_v as Object).get_instance_id() if src_geom_v is Object else 0
	var src_obs_cnt := -1
	if src_geom_v is Object:
		var obs_chk: Variant = (src_geom_v as Object).get("obstacles")
		if obs_chk is Array:
			src_obs_cnt = (obs_chk as Array).size()

	var cached: Variant = _static_cache.get(lid)
	if cached is Dictionary:
		var cd := cached as Dictionary
		if int(cd.get("_src_geom_id", -1)) == src_geom_id and int(cd.get("_src_obs_count", -1)) == src_obs_cnt:
			return cd

	var arena: Dictionary = {}
	if level_obj.get("arena") is Dictionary:
		arena = level_obj.get("arena") as Dictionary
	var walls_f32 := PackedFloat32Array()
	if arena.get("walls") is Array:
		walls_f32 = TurnNativeBridgeScript.get_walls_f32(arena.get("walls") as Array)
	var solids: Array = []
	if arena.get("solids") is Array:
		solids = (arena.get("solids") as Array).duplicate()
	var solids_f32 := PackedFloat32Array()
	if not solids.is_empty():
		solids_f32 = TurnNativeBridgeScript.get_solids_f32(solids)
	var bounds := AABB()
	var has_bounds := false
	if arena.get("bounds") is AABB:
		var ab := arena.get("bounds") as AABB
		if ab.size.x > 0.01 and ab.size.z > 0.01:
			bounds = ab
			has_bounds = true
	if not has_bounds and level_obj.get("arena_bounds") is AABB:
		var lb := level_obj.get("arena_bounds") as AABB
		if lb.size.x > 0.01 and lb.size.z > 0.01:
			bounds = lb
			has_bounds = true

	var cover: Array = []
	if arena.get("cover") is Array:
		cover = (arena.get("cover") as Array).duplicate()

	var bboxes: Array = []
	if level_obj.get("building_boxes") is Array:
		bboxes = (level_obj.get("building_boxes") as Array).duplicate()
	elif arena.get("building_boxes") is Array:
		bboxes = (arena.get("building_boxes") as Array).duplicate()

	var lgeom: RefCounted = null
	if src_geom_v is RefCounted:
		lgeom = _clone_level_geometry(src_geom_v as RefCounted)

	var traffic_paths: Array = []
	var route_paths: Dictionary = {}
	var traffic_node: Variant = _find_traffic_node(level_obj)
	if traffic_node is Object:
		var t_obj := traffic_node as Object
		if t_obj.has_method("get_route_paths"):
			var rp_v: Variant = t_obj.call("get_route_paths")
			if rp_v is Dictionary:
				for rname in (rp_v as Dictionary).keys():
					var robj: Variant = (rp_v as Dictionary)[rname]
					if robj is Object:
						var rk := SimKin._s(rname, "")
						route_paths[rk] = SimKin.extract_traffic_path_desc(robj as Object, rk == "loop")
		var paths_v: Variant = t_obj.get("_paths")
		if paths_v is Array:
			for p in paths_v:
				if p is Object:
					traffic_paths.append(SimKin.extract_traffic_path_desc(p as Object, false))
		var flow_v: Variant = t_obj.get("_flow")
		if flow_v is Object:
			var fpaths: Variant = (flow_v as Object).get("_paths")
			if fpaths is Array:
				for fp in fpaths:
					if fp is Object:
						traffic_paths.append(SimKin.extract_traffic_path_desc(fp as Object, true))

	var refs := {
		"_src_geom_id": src_geom_id,
		"_src_obs_count": src_obs_cnt,
		"level_kind": SimKin._s(arena.get("kind"), ""),
		"walls_f32": walls_f32,
		"solids": solids,
		"solids_f32": solids_f32,
		"arena_bounds": bounds,
		"has_bounds": has_bounds,
		"cover": cover,
		"building_boxes": bboxes,
		"level_geometry": lgeom,
		"traffic_paths": traffic_paths,
		"route_paths": route_paths,
	}
	_static_cache[lid] = refs
	return refs


static func _find_traffic_node(level_obj: Object) -> Variant:
	if level_obj == null:
		return null
	var lid := level_obj.get_instance_id()
	if _traffic_node_cache.has(lid):
		var c: Variant = _traffic_node_cache[lid]
		if c == null or (c is Object and is_instance_valid(c)):
			return c
	var t: Variant = level_obj.get("traffic")
	if t is Object:
		_traffic_node_cache[lid] = t
		return t
	var mods: Variant = level_obj.get("modules")
	if mods is Dictionary:
		var mt: Variant = (mods as Dictionary).get("traffic")
		if mt is Object:
			_traffic_node_cache[lid] = mt
			return mt
	_traffic_node_cache[lid] = null
	return null


static func _clone_level_geometry(src: RefCounted) -> RefCounted:
	if src == null or src.get_script() == null:
		return null
	var obs_v: Variant = src.get("obstacles")
	if not (obs_v is Array):
		return null
	var src_obs := obs_v as Array
	var dst: RefCounted = (src.get_script() as Script).new()
	var obs_arr: Array = []
	obs_arr.resize(src_obs.size())
	for i in range(src_obs.size()):
		var item: Variant = src_obs[i]
		if item is Dictionary:
			var od: Dictionary = (item as Dictionary).duplicate()
			var planes_v: Variant = od.get("planes")
			if planes_v is Array:
				od["planes"] = (planes_v as Array).duplicate()
			obs_arr[i] = od
		else:
			obs_arr[i] = item
	dst.set("obstacles", obs_arr)
	var grid_v: Variant = src.get("_grid")
	if grid_v is Dictionary:
		var src_grid := grid_v as Dictionary
		var dst_grid: Dictionary = {}
		for cell in src_grid.keys():
			var cell_v: Variant = src_grid[cell]
			if cell_v is Array:
				dst_grid[cell] = (cell_v as Array).duplicate()
			else:
				dst_grid[cell] = cell_v
		dst.set("_grid", dst_grid)
	var seen := PackedInt32Array()
	seen.resize(obs_arr.size())
	dst.set("_seen", seen)
	dst.set("_stamp", 0)
	var oi_v: Variant = src.get("_oriented_indices")
	if oi_v is Dictionary:
		dst.set("_oriented_indices", (oi_v as Dictionary).duplicate())
	var ht_v: Variant = src.get("hull_tris")
	if ht_v is PackedVector3Array and not (ht_v as PackedVector3Array).is_empty():
		dst.set("hull_tris", (ht_v as PackedVector3Array).duplicate())
	var hb_v: Variant = src.get("hull_boxes")
	if hb_v is Array and not (hb_v as Array).is_empty():
		dst.set("hull_boxes", (hb_v as Array).duplicate())
	var ha_v: Variant = src.get("hull_aabb")
	if ha_v is AABB:
		dst.set("hull_aabb", ha_v)
	dst.set("_has_hull", bool(src.get("_has_hull")))
	return dst


static func _capture_player(p: Object, pre_action_pose: Dictionary, rig_in: Variant = null, zg_in: bool = false, last_atk_in: String = "", cam_obj: Object = null, facing_cam: bool = true) -> Dictionary:
	var pid_pm := p.get_instance_id()
	var pmap: Dictionary = _prop_map_cache.get(pid_pm, {})
	if pmap.is_empty():
		pmap = {
			"parry_t": _find_prop_key(p, [&"parry_timer", &"_parry_t", &"parry_t"]),
			"parry_cd": _find_prop_key(p, [&"parry_cd", &"_parry_cd", &"parry_cooldown"]),
			"parry_hold": _find_prop_key(p, [&"_parry_hold", &"parry_hold"]),
			"atk_t": _find_prop_key(p, [&"_atk_t", &"atk_t", &"attack_timer"]),
			"atk_cd": _find_prop_key(p, [&"_atk_cd", &"atk_cd", &"attack_cd"]),
			"dash_t": _find_prop_key(p, [&"_dash_t", &"dash_t", &"dash_timer"]),
			"dash_cd": _find_prop_key(p, [&"_dash_cd", &"dash_cd", &"dash_cooldown"]),
			"dash_dir": _find_prop_key(p, [&"_dash_dir", &"dash_dir"]),
			"jump_buf": _find_prop_key(p, [&"_jump_buf", &"jump_buffer"]),
			"coyote": _find_prop_key(p, [&"_coyote", &"coyote"]),
			"swing_id": _find_prop_key(p, [&"swing_serial", &"_swing_id"]),
			"parry_kind": _find_prop_key(p, [&"_intercept_kind", &"_parry_kind"]),
			"zg_vel": _find_prop_key(p, [&"zero_g_velocity", &"zero_g_vel"]),
			"zg_rot": &"zero_g_rot" in p,
			"has_cur_vel": p.has_method("current_velocity"),
			"has_guard_up": p.has_method("is_guard_up"),
			"has_grounded": &"grounded" in p,
			"has_hp": &"hp" in p,
			"has_max_hp": &"max_hp" in p,
			"has_alive": &"alive" in p,
			"has_aaid": &"active_action_id" in p,
			"has_aak": &"active_action_kind" in p,
			"has_invuln": &"invuln" in p,
			"has_inter_on": &"_intercept_on" in p,
			"has_pcomm": &"_parry_committed" in p,
			"has_stgt": &"_shot_target_id" in p,
			"has_bpush": &"block_push" in p,
			"has_inlock": &"input_locked" in p,
		}
		_prop_map_cache[pid_pm] = pmap

	var rig_obj: Variant = rig_in if rig_in != null else p.get("rig")
	var pos := Vector3.ZERO
	if rig_obj is Node3D:
		var rn := rig_obj as Node3D
		pos = rn.global_position if rn.is_inside_tree() else rn.position
	elif p is Node3D:
		var pn := p as Node3D
		pos = pn.global_position if pn.is_inside_tree() else pn.position
	elif p.get("pos") is Vector3:
		pos = p.get("pos")

	var vel := Vector3.ZERO
	if pmap["has_cur_vel"]:
		var cv: Variant = p.call("current_velocity")
		if cv is Vector3:
			vel = cv as Vector3
	elif rig_obj is Object and (rig_obj as Object).get("_vel_h") is Vector3:
		vel = (rig_obj as Object).get("_vel_h") as Vector3
	elif p.get("vel") is Vector3:
		vel = p.get("vel")

	var in_locked := bool(p.get("input_locked")) if pmap["has_inlock"] else false
	var yaw := 0.0
	if rig_obj is Object:
		var hv: Variant = (rig_obj as Object).get("heading")
		if hv is float or hv is int:
			yaw = float(hv)
		elif rig_obj is Node3D:
			yaw = (rig_obj as Node3D).rotation.y
		if not zg_in and facing_cam and not in_locked and cam_obj != null and not SimKin._b((rig_obj as Object).get("lock_heading"), false):
			var cy_sync: Variant = cam_obj.get("yaw")
			if cy_sync is float or cy_sync is int:
				yaw = float(cy_sync)
	else:
		var yv: Variant = p.get("yaw")
		if yv is float or yv is int:
			yaw = float(yv)

	var hp := float(p.get("hp")) if pmap["has_hp"] else 100.0
	var max_hp := float(p.get("max_hp")) if pmap["has_max_hp"] else 100.0
	var alive := bool(p.get("alive")) if pmap["has_alive"] else true
	var grounded := bool(p.get("grounded")) if pmap["has_grounded"] else true
	if rig_obj is Object:
		var js: Variant = (rig_obj as Object).get("jump_state")
		if js != null:
			grounded = str(js) == "GROUND"

	var rig_state: Dictionary
	if pre_action_pose.has("guard_up") and pre_action_pose.has("is_attacking"):
		rig_state = pre_action_pose.duplicate()
	else:
		rig_state = SimKin.capture_vesper_rig_state(rig_obj as Object if rig_obj is Object else null)
		if not pre_action_pose.is_empty():
			for k in pre_action_pose.keys():
				rig_state[k] = pre_action_pose[k]

	var guard_up := bool(rig_state.get("guard_up", false))
	if pmap["has_guard_up"]:
		guard_up = bool(p.call("is_guard_up"))

	var k_pt: StringName = pmap["parry_t"]
	var parry_t := float(p.get(k_pt)) if k_pt != &"" else 0.0
	var k_pcd: StringName = pmap["parry_cd"]
	var parry_cd := float(p.get(k_pcd)) if k_pcd != &"" else 0.0
	var k_ph: StringName = pmap["parry_hold"]
	var parry_hold_f := SimKin._f(p.get(k_ph), 0.0) if k_ph != &"" else 0.0
	var parry_committed := bool(p.get("_parry_committed")) if pmap["has_pcomm"] else false
	var inter_on := bool(p.get("_intercept_on")) if pmap["has_inter_on"] else false
	var shot_tgt_id := SimKin._i(p.get("_shot_target_id"), 0) if pmap["has_stgt"] else 0
	var block_push := SimKin._v3(p.get("block_push"), Vector3.ZERO) if pmap["has_bpush"] else Vector3.ZERO

	var is_atk := bool(rig_state.get("is_attacking", false))
	var k_at: StringName = pmap["atk_t"]
	var atk_t := float(p.get(k_at)) if k_at != &"" else 0.0
	if atk_t <= 0.0 and is_atk:
		atk_t = maxf(float(rig_state.get("attack_dur", 0.36)) - float(rig_state.get("attack_time", 0.0)), 0.05)
	var k_acd: StringName = pmap["atk_cd"]
	var atk_cd := float(p.get(k_acd)) if k_acd != &"" else 0.0

	var k_dt: StringName = pmap["dash_t"]
	var dash_t := float(p.get(k_dt)) if k_dt != &"" else 0.0
	var k_dcd: StringName = pmap["dash_cd"]
	var dash_cd := float(p.get(k_dcd)) if k_dcd != &"" else 0.0
	if dash_t <= 0.0 and rig_obj is Object:
		var rdt: Variant = (rig_obj as Object).get("dash_time")
		if rdt is float or rdt is int:
			dash_t = float(rdt)
		var rdc: Variant = (rig_obj as Object).get("_dash_cooldown")
		if rdc is float or rdc is int:
			dash_cd = float(rdc)
	var dash_dir := Vector3.FORWARD
	if dash_t > 0.0:
		var k_dd: StringName = pmap["dash_dir"]
		if k_dd != &"":
			var ddv: Variant = p.get(k_dd)
			if ddv is Vector3:
				dash_dir = ddv as Vector3
		if rig_obj is Object:
			var rdd: Variant = (rig_obj as Object).get("_dash_dir")
			if rdd is Vector3:
				dash_dir = rdd as Vector3

	var p_target_pos := Vector3.ZERO
	var p_target_vel := Vector3.ZERO
	var p_has_target := false
	if parry_t > 0.0 or guard_up:
		var pt_var: Variant = p.get("_parry_target")
		if pt_var is Node3D and is_instance_valid(pt_var):
			var ptn := pt_var as Node3D
			p_has_target = true
			p_target_pos = ptn.global_position if ptn.is_inside_tree() else ptn.position
			if (pt_var as Object).get("vel") is Vector3:
				p_target_vel = (pt_var as Object).get("vel")

	var hit_ids := PackedInt64Array()
	if is_atk:
		var sh_var: Variant = p.get("_swing_hit_targets")
		if sh_var is Array and not (sh_var as Array).is_empty():
			for t in (sh_var as Array):
				if t is Object and is_instance_valid(t):
					hit_ids.append((t as Object).get_instance_id())
		elif sh_var is Dictionary and not (sh_var as Dictionary).is_empty():
			for k in (sh_var as Dictionary).keys():
				if k is Object and is_instance_valid(k):
					hit_ids.append((k as Object).get_instance_id())

	var k_jb: StringName = pmap["jump_buf"]
	var jb_v: Variant = p.get(k_jb) if k_jb != &"" else null
	var k_cy: StringName = pmap["coyote"]
	var cy_v: Variant = p.get(k_cy) if k_cy != &"" else null
	var k_sid: StringName = pmap["swing_id"]
	var sid_v: Variant = p.get(k_sid) if k_sid != &"" else null
	var k_pk: StringName = pmap["parry_kind"]
	var pk_v: Variant = p.get(k_pk) if ((parry_t > 0.0 or guard_up or parry_committed or inter_on) and k_pk != &"") else null
	var k_zgv: StringName = pmap["zg_vel"]
	var zgv_v: Variant = p.get(k_zgv) if (zg_in and k_zgv != &"") else null
	var zgr_v: Variant = null
	if zg_in:
		if not in_locked and cam_obj != null and cam_obj.get("zero_g_basis") is Basis:
			zgr_v = (cam_obj.get("zero_g_basis") as Basis).orthonormalized()
		elif rig_obj is Node3D:
			var r_n := rig_obj as Node3D
			zgr_v = (r_n.global_basis if r_n.is_inside_tree() else r_n.basis).orthonormalized()
		elif pmap["zg_rot"]:
			zgr_v = p.get("zero_g_rot")
	var aaid_v: Variant = p.get("active_action_id") if pmap["has_aaid"] else null
	var aak_v: Variant = p.get("active_action_kind") if pmap["has_aak"] else null
	var paid_v: Variant = pre_action_pose.get("_parry_action_id")
	var inv_v: Variant = p.get("invuln") if pmap["has_invuln"] else null
	var t_blade_on := bool((rig_obj as Object).get("terrain_blade_enabled")) if (is_atk and rig_obj is Object and (rig_obj as Object).get("terrain_blade_enabled") != null) else false

	return {
		"pos": pos,
		"vel": vel,
		"yaw": yaw,
		"hp": hp,
		"max_hp": max_hp,
		"alive": alive,
		"grounded": grounded,
		"dash_timer": dash_t,
		"dash_cooldown": dash_cd,
		"dash_dir": dash_dir,
		"jump_buffer": float(jb_v) if (jb_v is float or jb_v is int) else 0.0,
		"coyote": float(cy_v) if (cy_v is float or cy_v is int) else 0.0,
		"attack_timer": atk_t,
		"attack_cd": atk_cd,
		"swing_id": int(sid_v) if (sid_v is int or sid_v is float) else 0,
		"swing_hit_ids": hit_ids,
		"parry_timer": parry_t,
		"parry_cd": parry_cd,
		"parry_active": parry_t > 0.0 or guard_up or parry_committed or inter_on,
		"parry_committed": parry_committed,
		"parry_hold": parry_hold_f,
		"parry_guard_on": guard_up or inter_on,
		"parry_kind": StringName(str(pk_v)) if pk_v != null else &"",
		"shot_target_id": shot_tgt_id,
		"block_push": block_push,
		"parry_has_target": p_has_target,
		"parry_target_pos": p_target_pos,
		"parry_target_vel": p_target_vel,
		"zero_g_mode": zg_in,
		"zero_g_vel": zgv_v as Vector3 if zgv_v is Vector3 else Vector3.ZERO,
		"zero_g_rot": zgr_v as Basis if zgr_v is Basis else Basis.IDENTITY,
		"stand_car_id": 0,
		"stand_car_idx": -1,
		"active_action_id": int(aaid_v) if (aaid_v is int or aaid_v is float) else 0,
		"active_action_kind": StringName(str(aak_v)) if aak_v != null else &"",
		"parry_action_id": int(paid_v) if (paid_v is int or paid_v is float) else 0,
		"last_attack": last_atk_in,
		"invuln": float(inv_v) if (inv_v is float or inv_v is int) else 0.0,
		"intercept_on": inter_on,
		"terrain_blade_enabled": t_blade_on,
		"rig_state": rig_state,
	}


static func _capture_enemy(e: Object, desc_idx: int, platforms: Array, level_obj: Object = null, live_cam3d: Camera3D = null) -> Dictionary:
	var eid := e.get_instance_id()
	var emap: Dictionary = _prop_map_cache.get(eid, {})
	if emap.is_empty():
		var rig_k := _find_prop_key(e, [&"rig", &"combat_rig", &"model"])
		var r_obj: Variant = e.get(rig_k) if rig_k != &"" else null
		var eid_s := SimKin._s(e.get("enemy_id"), "")
		var kind_s := SimKin._s(e.get("kind"), "")
		var sc_k := _find_prop_key(e, [&"riding_car", &"stand_car", &"_deck_synced_car"])
		var sc_meta := &"deck" if e.has_meta(&"deck") else (&"host_car" if e.has_meta(&"host_car") else &"")
		var has_gb := &"_guard_broken" in e
		var blocks_vis_type := false
		if e.has_method("blocks_when_seen"):
			blocks_vis_type = bool(e.call("blocks_when_seen")) or (has_gb and SimKin._f(e.get("_guard_broken"), 0.0) > 0.0)
		emap = {
			"rig_k": rig_k,
			"has_gp": e.has_method("ground_position"),
			"has_cv": e.has_method("current_velocity"),
			"has_vel": &"vel" in e,
			"has_yaw": &"yaw" in e,
			"has_slot": &"slot_idx" in e,
			"has_rng": &"rng_state" in e,
			"has_phase": &"phase" in e,
			"has_page": &"phase_age" in e,
			"has_pt": &"_phase_t" in e,
			"has_zg": &"zero_g_mode" in e,
			"has_zgv": &"zero_g_vel" in e,
			"has_zgb": &"zero_g_bob_t" in e,
			"has_zgod": &"_zg_orbit_dir" in e,
			"has_ldur": &"_light_duration" in e,
			"has_beam": &"beam" in e,
			"has_zgo": &"_zg_opening_done" in e,
			"has_zgot": &"_zg_opening_t" in e,
			"has_lhs": &"last_hit_serial" in e,
			"has_inview": e.has_method("is_in_view"),
			"blocks_vis_type": blocks_vis_type,
			"has_lca": &"last_causal_action_id" in e,
			"has_lck": &"last_causal_kind" in e,
			"sc_k": sc_k,
			"sc_meta": sc_meta,
			"has_fcd": &"_fire_cd" in e,
			"has_acd": &"_attack_cd" in e,
			"has_cd": &"_cooldown" in e,
			"has_cons": &"_consumed" in e,
			"has_ahs": &"_attack_hit_swing" in e,
			"has_lc": &"_light_count" in e,
			"has_str": &"_strafe" in e,
			"has_og": &"_orbit_gear" in e,
			"has_ret": &"_retreating" in e,
			"has_bh": &"_beam_hit" in e,
			"has_gb": has_gb,
			"has_bs": &"_blink_state" in e,
			"has_bt": &"_blink_t" in e,
			"has_bcd": &"_blink_cd" in e,
			"has_ped": &"_phase_evade_cd" in e,
			"has_pcd": &"_phase_cd" in e,
			"has_htgt": &"_has_target" in e,
			"has_tpos": &"_target_pos" in e,
			"has_spend": &"_shot_pending" in e,
			"has_ahf": &"attack_hit_from" in e,
			"has_aht": &"attack_hit_to" in e,
			"has_ae": &"attack_elapsed" in e,
			"has_seq": &"sequence" in e or &"_sequence" in e,
			"has_cmb": &"combat" in e or &"_combat" in e,
			"has_asm": r_obj is Object and (r_obj as Object).has_method("is_assembled"),
			"has_rfield": r_obj is Object and &"field" in (r_obj as Object),
			"eid_s": eid_s,
			"kind_s": kind_s,
			"is_arc": eid_s == "arc_sentinel",
			"is_phase": kind_s == "phase" or eid_s == "shard_phantom",
			"is_wheel": kind_s == "archer" or eid_s == "wheel_sentry",
			"is_duelist": kind_s == "duelist" or eid_s == "mech_duelist",
			"has_atk_cnt": &"_attack" in e,
			"has_sw_ser": &"swung_serial" in e,
			"has_fspd": &"_fall_speed" in e,
			"has_wspd": &"_wheel_speed" in e,
			"has_brace": &"_brace_amount" in e,
			"has_stdel": &"_steer_delay" in e,
			"has_escy": &"_escape_yaw" in e,
			"has_lpos": &"_locked_position" in e,
			"has_lwy": &"_locked_wheel_yaw" in e,
			"has_zgsa": &"_zg_strafe_axis" in e,
			"has_bhsc": &"_beam_hull_spark_cd" in e,
			"r_has_turret": r_obj is Object and &"turret" in (r_obj as Object),
			"r_has_dep": r_obj is Object and &"_deployment" in (r_obj as Object),
		}
		if r_obj is Object:
			var ro := r_obj as Object
			emap["r_clip_k"] = _find_prop_key(ro, [&"current_anim", &"_clip", &"clip"])
			emap["r_ct_k"] = _find_prop_key(ro, [&"_clip_t", &"clip_time", &"_t"])
			emap["r_has_at"] = ro.has_method("anim_time")
			emap["r_has_atk"] = &"is_attacking" in ro
			emap["r_has_hf"] = &"attack_hit_from" in ro
			emap["r_has_ht"] = &"attack_hit_to" in ro
			emap["r_has_wx"] = &"weapon_xf" in ro
		else:
			emap["r_clip_k"] = &""
			emap["r_ct_k"] = &""
			emap["r_has_at"] = false
			emap["r_has_atk"] = false
			emap["r_has_hf"] = false
			emap["r_has_ht"] = false
			emap["r_has_wx"] = false
		_prop_map_cache[eid] = emap

	var rig_k2: StringName = emap["rig_k"]
	var rig: Variant = e.get(rig_k2) if rig_k2 != &"" else null

	var pos := Vector3.ZERO
	if emap["has_gp"]:
		pos = SimKin._v3(e.call("ground_position"), Vector3.ZERO)
	elif rig is Node3D:
		var rn := rig as Node3D
		pos = rn.global_position if rn.is_inside_tree() else rn.position
	elif e is Node3D:
		var en := e as Node3D
		pos = en.global_position if en.is_inside_tree() else en.position
	elif e.get("pos") is Vector3:
		pos = e.get("pos")

	var vel := Vector3.ZERO
	if emap["has_cv"]:
		vel = SimKin._v3(e.call("current_velocity"), Vector3.ZERO)
	elif emap["has_vel"]:
		vel = SimKin._v3(e.get("vel"), Vector3.ZERO)

	var yaw := 0.0
	if rig is Node3D:
		var rn := rig as Node3D
		yaw = rn.rotation.y
		if rn.is_inside_tree() and e is Node3D and not (e as Node3D).transform.basis.is_equal_approx(Basis.IDENTITY):
			var b := rn.global_basis.orthonormalized()
			yaw = atan2(b.z.x, b.z.z)
	elif emap["has_yaw"]:
		yaw = SimKin._f(e.get("yaw"), 0.0)
	elif e is Node3D:
		yaw = (e as Node3D).rotation.y

	var hp := SimKin._f(e.get("hp"), 1.0)
	var max_hp := SimKin._f(e.get("max_hp"), hp)
	var alive := SimKin._b(e.get("alive"), true)
	var enemy_id: String = emap["eid_s"]
	var kind: String = emap["kind_s"]

	var clip := ""
	var clip_t := 0.0
	var hit_from := 0.14
	var hit_to := 0.56
	var wlocal := Transform3D.IDENTITY
	if rig is Object:
		var r := rig as Object
		var rck: StringName = emap["r_clip_k"]
		if rck != &"":
			clip = SimKin._s(r.get(rck), "")
		var rctk: StringName = emap["r_ct_k"]
		if rctk != &"":
			var ctv: Variant = r.get(rctk)
			if ctv != null:
				clip_t = float(ctv)
		elif emap["is_arc"]:
			if emap["has_ae"]:
				var ae_v: Variant = e.get("attack_elapsed")
				if ae_v != null:
					clip_t = float(ae_v)
			elif emap["r_has_at"]:
				clip_t = float(r.call("anim_time"))
		if clip.is_empty() and emap["r_has_atk"] and SimKin._b(r.get("is_attacking"), false):
			clip = "slash"
		if emap["r_has_hf"]:
			var rhf: Variant = r.get("attack_hit_from")
			if rhf != null:
				hit_from = float(rhf)
		elif emap["is_arc"] and emap["has_ahf"]:
			var ehf: Variant = e.get("attack_hit_from")
			if ehf != null:
				hit_from = float(ehf)
		if emap["r_has_ht"]:
			var rht: Variant = r.get("attack_hit_to")
			if rht != null:
				hit_to = float(rht)
		elif emap["is_arc"] and emap["has_aht"]:
			var eht: Variant = e.get("attack_hit_to")
			if eht != null:
				hit_to = float(eht)
		if emap["r_has_wx"]:
			var wxv: Variant = r.get("weapon_xf")
			if wxv is Transform3D:
				var base_node: Node3D = rig as Node3D if rig is Node3D else (e as Node3D if e is Node3D else null)
				if base_node != null:
					var exf := base_node.global_transform if base_node.is_inside_tree() else base_node.transform
					wlocal = exf.affine_inverse() * (wxv as Transform3D)

	var stand_car_id := 0
	var stand_car_idx := -1
	var sc_k2: StringName = emap["sc_k"]
	var sc: Variant = e.get(sc_k2) if sc_k2 != &"" else null
	if not (sc is Object):
		var sc_mk: StringName = emap["sc_meta"]
		if sc_mk != &"" and e.has_meta(sc_mk):
			sc = e.get_meta(sc_mk)
	if sc is Object:
		stand_car_id = (sc as Object).get_instance_id()
		stand_car_idx = _find_platform_idx(platforms, stand_car_id)
		if stand_car_idx >= 0 and stand_car_idx < platforms.size():
			var car_vel: Vector3 = (platforms[stand_car_idx] as Dictionary).get("vel", Vector3.ZERO)
			if car_vel.length_squared() > 1e-4:
				vel -= car_vel

	var phase_v := SimKin._i(e.get("phase"), 0) if emap["has_phase"] else 0
	var phase_age_v := SimKin._f(e.get("phase_age"), 0.0) if emap["has_page"] else 0.0
	var atk_cd_v := SimKin._f(e.get("_attack_cd"), 0.0) if emap["has_acd"] else 0.0
	var atk_consumed_v := SimKin._b(e.get("_attack_hit_swing"), false) if emap["has_ahs"] else false
	var phase_evade_cd_v := 0.0
	var has_target_v := false
	var target_pos_v := pos
	var reform_rem_v := 0.0
	var shot_pending_v := false
	var on_deck_v := e.has_meta(&"deck")
	if emap["is_arc"] and emap["has_cd"]:
		atk_cd_v = SimKin._f(e.get("_cooldown"), atk_cd_v)
	if emap["is_arc"] and emap["has_cons"]:
		atk_consumed_v = SimKin._b(e.get("_consumed"), atk_consumed_v)
	elif emap["is_phase"]:
		has_target_v = SimKin._b(e.get("_has_target"), false) if emap["has_htgt"] else false
		if emap["has_tpos"]:
			target_pos_v = SimKin._v3(e.get("_target_pos"), pos)
		if has_target_v and emap["has_pt"]:
			phase_age_v = SimKin._f(e.get("_phase_t"), phase_age_v)
		if emap["has_ped"]:
			phase_evade_cd_v = SimKin._f(e.get("_phase_evade_cd"), 0.0)
		elif emap["has_pcd"]:
			phase_evade_cd_v = SimKin._f(e.get("_phase_cd"), 0.0)
		if emap["has_spend"]:
			shot_pending_v = SimKin._b(e.get("_shot_pending"), false)

	var phase_vis := true
	if emap["is_phase"]:
		if has_target_v:
			phase_vis = false
		elif emap["has_asm"]:
			phase_vis = bool((rig as Object).call("is_assembled"))
			if not phase_vis and emap["has_rfield"]:
				var fld: Variant = (rig as Object).get("field")
				if fld is Object:
					var rt_f := SimKin._f((fld as Object).get("reform_time"), 0.65)
					var st_f := SimKin._f((fld as Object).get("sim_t"), 0.0)
					reform_rem_v = maxf(0.02, rt_f * 1.1 + 0.08 - st_f)
				else:
					reform_rem_v = 0.45

	var fire_cd_v := SimKin._f(e.get("_fire_cd"), atk_cd_v) if emap["has_fcd"] else atk_cd_v
	var zg_mode_v := SimKin._b(e.get("zero_g_mode"), false) if emap["has_zg"] else false
	var beam_dir_v := Vector3.FORWARD
	var beam_start_v := pos
	var beam_obs_v := INF
	var has_beam_v := false
	var turret_yaw_v := yaw
	var turret_pitch_v := 0.0
	var deployment_v := 0.0
	if emap["is_wheel"]:
		if emap["r_has_turret"] and rig is Object:
			var tur_v: Variant = (rig as Object).get("turret")
			if tur_v is Node3D:
				turret_yaw_v = (tur_v as Node3D).rotation.y
				turret_pitch_v = (tur_v as Node3D).rotation.x
		if emap["r_has_dep"] and rig is Object:
			deployment_v = SimKin._f((rig as Object).get("_deployment"), 0.0)
		if (phase_v == 3 or phase_v == 4) and emap["has_beam"]:
			var bm: Variant = e.get("beam")
			if bm is Object and is_instance_valid(bm):
				has_beam_v = true
				beam_start_v = SimKin._v3((bm as Object).get("start"), pos)
				beam_dir_v = SimKin._v3((bm as Object).get("direction"), Vector3.FORWARD)
				beam_obs_v = SimKin._f((bm as Object).get("obstruction_distance"), INF)
	var duel_normal_active := false
	var duel_normal_time := 0.0
	var duel_normal_windup := 0.30
	var duel_normal_move := ""
	var duel_normal_rate := 2.0
	var duel_normal_ext := 0.30
	var duel_normal_strike := 0
	if emap["is_duelist"] and emap["has_seq"]:
		var seq_o: Variant = e.get("sequence")
		if seq_o is Object:
			var np_v: Variant = (seq_o as Object).get("normal_pose")
			if np_v is Dictionary and not (np_v as Dictionary).is_empty():
				duel_normal_active = true
				duel_normal_time = SimKin._f((seq_o as Object).get("normal_time"), 0.0)
				duel_normal_strike = SimKin._i((seq_o as Object).get("_normal_strike"), 0)
				var nm_v: Variant = (seq_o as Object).get("normal_move")
				if nm_v != null and nm_v is Object:
					duel_normal_windup = SimKin._f(SimKin._read_const_or_prop(nm_v as Object, &"WINDUP_END"), 0.30)
					duel_normal_move = SimKin._s(SimKin._read_const_or_prop(nm_v as Object, &"MOVE_NAME"), "")
					duel_normal_rate = SimKin._f(SimKin._read_const_or_prop(nm_v as Object, &"RATE"), 2.0)
					duel_normal_ext = SimKin._f(SimKin._read_const_or_prop(nm_v as Object, &"EXTENSION"), 0.30)
	var has_seen_cap := false
	var seen_cap := false
	if live_cam3d != null and emap["has_inview"] and emap["blocks_vis_type"]:
		has_seen_cap = true
		seen_cap = bool(e.call("is_in_view", live_cam3d))

	return {
		"id": eid,
		"desc_idx": desc_idx,
		"enemy_id": enemy_id,
		"kind": kind,
		"slot_idx": SimKin._i(e.get("slot_idx"), -1) if emap["has_slot"] else -1,
		"pos": pos,
		"capture_pos": pos,
		"vel": vel,
		"yaw": yaw,
		"hp": hp,
		"max_hp": max_hp,
		"alive": alive,
		"rng_state": SimKin._i(e.get("rng_state"), 0x12345678) if emap["has_rng"] else 0x12345678,
		"phase": phase_v,
		"phase_age": phase_age_v,
		"zero_g_mode": zg_mode_v,
		"zero_g_vel": SimKin._v3(e.get("zero_g_vel"), Vector3.ZERO) if emap["has_zgv"] else Vector3.ZERO,
		"zero_g_bob_t": SimKin._f(e.get("zero_g_bob_t"), 0.0) if emap["has_zgb"] else 0.0,
		"zg_orbit_dir": SimKin._f(e.get("_zg_orbit_dir"), 1.0) if emap["has_zgod"] else 1.0,
		"light_duration": SimKin._f(e.get("_light_duration"), 0.14 if zg_mode_v else 0.55) if emap["has_ldur"] else (0.14 if zg_mode_v else 0.55),
		"has_beam": has_beam_v,
		"beam_start": beam_start_v,
		"beam_dir": beam_dir_v,
		"beam_obstruction": beam_obs_v,
		"turret_yaw": turret_yaw_v,
		"turret_pitch": turret_pitch_v,
		"deployment": deployment_v,
		"wheel_speed": SimKin._f(e.get("_wheel_speed"), 0.0) if emap["has_wspd"] else 0.0,
		"brace_amount": SimKin._f(e.get("_brace_amount"), 0.0) if emap["has_brace"] else 0.0,
		"steer_delay": SimKin._f(e.get("_steer_delay"), 0.0) if emap["has_stdel"] else 0.0,
		"escape_yaw": SimKin._f(e.get("_escape_yaw"), yaw) if emap["has_escy"] else yaw,
		"locked_pos": SimKin._v3(e.get("_locked_position"), pos) if emap["has_lpos"] else pos,
		"locked_wheel_yaw": SimKin._f(e.get("_locked_wheel_yaw"), yaw) if emap["has_lwy"] else yaw,
		"locked_turret_yaw": turret_yaw_v,
		"locked_turret_pitch": turret_pitch_v,
		"zg_strafe_axis": SimKin._v3(e.get("_zg_strafe_axis"), Vector3.UP) if emap["has_zgsa"] else Vector3.UP,
		"beam_hull_spark_cd": SimKin._f(e.get("_beam_hull_spark_cd"), 0.0) if emap["has_bhsc"] else 0.0,
		"attack_count": SimKin._i(e.get("_attack"), 0) if emap["has_atk_cnt"] else 0,
		"swung_serial": SimKin._i(e.get("swung_serial"), 0) if emap["has_sw_ser"] else 0,
		"fall_speed": SimKin._f(e.get("_fall_speed"), 0.0) if emap["has_fspd"] else 0.0,
		"zg_opening_done": SimKin._b(e.get("_zg_opening_done"), false) if emap["has_zgo"] else false,
		"zg_opening_t": SimKin._f(e.get("_zg_opening_t"), 0.0) if emap["has_zgot"] else 0.0,
		"duel_normal_active": duel_normal_active,
		"duel_normal_time": duel_normal_time,
		"duel_normal_windup": duel_normal_windup,
		"duel_normal_move": duel_normal_move,
		"duel_normal_rate": duel_normal_rate,
		"duel_normal_ext": duel_normal_ext,
		"normal_strike": duel_normal_strike,
		"last_hit_serial": SimKin._i(e.get("last_hit_serial"), -1) if emap["has_lhs"] else -1,
		"blocks_vis_type": bool(emap["blocks_vis_type"]),
		"has_seen_capture": has_seen_cap,
		"seen_at_capture": seen_cap,
		"last_causal_action_id": SimKin._i(e.get("last_causal_action_id"), 0) if emap["has_lca"] else 0,
		"last_causal_kind": SimKin._sn(e.get("last_causal_kind"), &"") if emap["has_lck"] else &"",
		"stand_car_id": stand_car_id,
		"stand_car_idx": stand_car_idx,
		"on_deck": on_deck_v,
		"clip": clip,
		"clip_time": clip_t,
		"attack_hit_from": hit_from,
		"attack_hit_to": hit_to,
		"weapon_local_xf": wlocal,
		# Variant AI scalars
		"fire_cd": fire_cd_v,
		"light_count": SimKin._i(e.get("_light_count"), 0) if emap["has_lc"] else 0,
		"strafe": SimKin._f(e.get("_strafe"), 1.0) if emap["has_str"] else 1.0,
		"orbit_gear": SimKin._f(e.get("_orbit_gear"), 1.0) if emap["has_og"] else 1.0,
		"retreating": SimKin._b(e.get("_retreating"), false) if emap["has_ret"] else false,
		"beam_hit": SimKin._b(e.get("_beam_hit"), false) if emap["has_bh"] else false,
		"guard_broken": SimKin._f(e.get("_guard_broken"), 0.0) if emap["has_gb"] else 0.0,
		"attack_cd": atk_cd_v,
		"attack_hit_swing": atk_consumed_v,
		"blink_state": SimKin._s(e.get("_blink_state"), "idle") if emap["has_bs"] else "idle",
		"blink_t": SimKin._f(e.get("_blink_t"), 0.0) if emap["has_bt"] else 0.0,
		"blink_cd": SimKin._f(e.get("_blink_cd"), 0.0) if emap["has_bcd"] else 0.0,
		"phase_evade_cd": phase_evade_cd_v,
		"phase_visible": phase_vis,
		"has_target": has_target_v,
		"target_pos": target_pos_v,
		"reform_rem": reform_rem_v,
		"shot_pending": shot_pending_v,
		"sequence_t": _read_duelist_seq_t(e) if emap["has_seq"] else 0.0,
		"action": _read_boss_action(e) if emap["has_cmb"] else "",
		"action_time": _read_boss_action_time(e) if emap["has_cmb"] else 0.0,
	}


static func _read_phantom_assembled(e: Object) -> bool:
	if SimKin._b(e.get("_has_target"), false):
		return false
	var r: Variant = e.get("rig")
	if r is Object and (r as Object).has_method("is_assembled"):
		return SimKin._b((r as Object).call("is_assembled"), true)
	return true


static func _read_duelist_seq_t(e: Object) -> float:
	var seq: Variant = e.get("sequence")
	if seq is Object:
		var tv: Variant = (seq as Object).get("time")
		if tv != null:
			return float(tv)
	return 0.0


static func _read_boss_action(e: Object) -> String:
	var c: Variant = e.get("combat")
	if c == null:
		c = e.get("_combat")
	if c is Object and (c as Object).get("action") != null:
		return String((c as Object).get("action"))
	return ""


static func _read_boss_action_time(e: Object) -> float:
	var c: Variant = e.get("combat")
	if c == null:
		c = e.get("_combat")
	if c is Object and (c as Object).get("action_time") != null:
		return float((c as Object).get("action_time"))
	return 0.0


static func _capture_projectiles(proj_mgr: Object, player_pos: Vector3, enemy_id_to_idx: Dictionary) -> Array:
	var out: Array = []
	var items: Variant = proj_mgr.get("items")
	if not (items is Array):
		return out
	var arr := items as Array
	var n := arr.size()
	if n == 0:
		return out
	# Copy up to MAX_PROJECTILES active items (fast linear pass if small, distance filter if larger)
	for i in n:
		var it_v: Variant = arr[i]
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		if not SimKin._b(it.get("alive"), true):
			continue
		var shooter_v: Variant = it.get("source") if it.get("source") != null else it.get("shooter")
		var shooter_idx := -1
		if shooter_v is Object and is_instance_valid(shooter_v):
			shooter_idx = SimKin._i(enemy_id_to_idx.get((shooter_v as Object).get_instance_id()), -1)
		var target_v: Variant = it.get("target")
		var target_proj_id := 0
		if target_v is Dictionary:
			target_proj_id = SimKin._i((target_v as Dictionary).get("id"), 0)
		var refl_v: Variant = it.get("refl_target")
		var refl_idx := -1
		if refl_v is Object and is_instance_valid(refl_v):
			refl_idx = SimKin._i(enemy_id_to_idx.get((refl_v as Object).get_instance_id()), -1)
		var age_val := SimKin._f(it.get("age"), 0.0)
		var life_val := SimKin._f(it.get("life"), 4.5 - age_val)
		var ppos_it := SimKin._v3(it.get("pos"), Vector3.ZERO)
		var pvel_it := SimKin._v3(it.get("vel"), Vector3.ZERO)
		var pprev_it := SimKin._v3(it.get("prev"), SimKin._v3(it.get("prev_pos"), ppos_it))
		var spd0 := SimKin._f(it.get("speed0"), pvel_it.length())
		var rspd0 := SimKin._f(it.get("rel_speed0"), spd0 if spd0 > 0.0 else 60.0)
		out.append({
			"id": SimKin._i(it.get("id"), i + 1),
			"pos": ppos_it,
			"prev": pprev_it,
			"vel": pvel_it,
			"radius": SimKin._f(it.get("radius"), 0.16),
			"damage": SimKin._f(it.get("damage"), 20.0),
			"kind": SimKin._s(it.get("kind"), "arrow"),
			"owner": SimKin._s(it.get("owner"), "enemy"),
			"alive": true,
			"spent": SimKin._b(it.get("spent"), false),
			"life": life_val,
			"age": age_val,
			"max_age": SimKin._f(it.get("max_age"), 4.5),
			"speed0": spd0,
			"rel_speed0": rspd0,
			"refl_rel_speed": SimKin._f(it.get("refl_rel_speed"), rspd0),
			"refl_target_idx": refl_idx,
			"beam_bolt": SimKin._b(it.get("beam_bolt"), false),
			"shuriken": SimKin._b(it.get("shuriken"), false),
			"defer_step": SimKin._b(it.get("defer_step"), false),
			"interceptor": SimKin._b(it.get("interceptor"), false),
			"target_proj_id": target_proj_id,
			"host_vel": SimKin._v3(it.get("host_vel"), Vector3.ZERO),
			"rel_speed": SimKin._f(it.get("rel_speed"), 0.0),
			"shooter_idx": shooter_idx,
			"causal_action_id": SimKin._i(it.get("causal_action_id"), 0),
			"causal_kind": SimKin._sn(it.get("causal_kind"), &""),
			"deflect_tick": SimKin._i(it.get("deflect_tick"), -1),
		})
		if out.size() >= MAX_PROJECTILES:
			break
	return out


static func _capture_platforms(level_obj: Object, player_pos: Vector3, stand_car: Object) -> Array:
	var out: Array = []
	var traffic_v: Variant = _find_traffic_node(level_obj)
	if not (traffic_v is Object):
		return out
	var traffic := traffic_v as Object
	var flow_v: Variant = traffic.get("_flow")
	if flow_v is Object and (flow_v as Object).has_method("get_nearby_flow_cars"):
		var t_target: Variant = traffic.get("_target_car")
		for arr_k in [&"_non_flow_cars", &"_escorts", &"_target_wave"]:
			var av: Variant = traffic.get(arr_k)
			if av is Array:
				for c in (av as Array):
					if c is Node3D and is_instance_valid(c):
						var cn := c as Node3D
						if not cn.visible:
							continue
						if cn != stand_car and cn.global_position.distance_squared_to(player_pos) > 4900.0:
							continue
						var cs_v: Variant = cn.get_script()
						var cpid := (cs_v as Script).get_instance_id() if cs_v is Script else cn.get_instance_id()
						var cpm: Dictionary = _prop_map_cache.get(cpid, {})
						if cpm.is_empty():
							cpm = {
								"cxf": &"curr_transform" in cn,
								"dhm": &"deck_half_m" in cn,
								"dym": &"deck_height_m" in cn,
								"wvel": &"world_velocity" in cn,
								"sdel": &"step_delta" in cn,
								"ydel": &"yaw_delta" in cn,
								"spd": &"cruise_speed_mps" in cn,
							}
							_prop_map_cache[cpid] = cpm
						var cxf: Transform3D = cn.get("curr_transform") as Transform3D if cpm["cxf"] else cn.global_transform
						var dh_m: Vector2 = cn.get("deck_half_m") as Vector2 if cpm["dhm"] else Vector2(4.3, 7.5)
						var dy_mv: Variant = cn.get("deck_height_m") if cpm["dym"] else null
						var dy_m := float(dy_mv) if (dy_mv is float or dy_mv is int) else 4.6
						var wvel_v: Variant = cn.get("world_velocity") if cpm["wvel"] else null
						var sd_v: Variant = cn.get("step_delta") if cpm["sdel"] else null
						var yd_v: Variant = cn.get("yaw_delta") if cpm["ydel"] else null
						var spd_v: Variant = cn.get("cruise_speed_mps") if cpm["spd"] else null
						out.append({
							"id": cn.get_instance_id(),
							"is_flow": false,
							"pos": cxf.origin,
							"yaw": cxf.basis.get_euler().y,
							"vel": wvel_v as Vector3 if wvel_v is Vector3 else Vector3.ZERO,
							"step_delta": sd_v as Vector3 if sd_v is Vector3 else Vector3.ZERO,
							"yaw_delta": float(yd_v) if (yd_v is float or yd_v is int) else 0.0,
							"deck_half": dh_m * U,
							"deck_height": dy_m * U,
							"deck_local_y": 0.0,
							"s": 0.0,
							"speed": float(spd_v) if (spd_v is float or spd_v is int) else 0.0,
							"route_kind": "target" if cn == t_target else "convoy",
							"path_idx": -1,
							"dir_sign": 1.0,
						})
						if out.size() >= MAX_PLATFORMS:
							return out
		if t_target is Node3D and is_instance_valid(t_target):
			var tn := t_target as Node3D
			if tn.visible and (tn == stand_car or tn.global_position.distance_squared_to(player_pos) <= 4900.0):
				var tid := tn.get_instance_id()
				if _find_platform_idx(out, tid) < 0:
					var cxf_t: Transform3D = tn.get("curr_transform") as Transform3D if &"curr_transform" in tn else tn.global_transform
					var dh_mt: Vector2 = tn.get("deck_half_m") as Vector2 if &"deck_half_m" in tn else Vector2(4.3, 7.5)
					var dy_mtv: Variant = tn.get("deck_height_m") if &"deck_height_m" in tn else null
					var dy_mt := float(dy_mtv) if (dy_mtv is float or dy_mtv is int) else 4.6
					var wvel_tv: Variant = tn.get("world_velocity") if &"world_velocity" in tn else null
					var sd_tv: Variant = tn.get("step_delta") if &"step_delta" in tn else null
					var yd_tv: Variant = tn.get("yaw_delta") if &"yaw_delta" in tn else null
					var spd_tv: Variant = tn.get("cruise_speed_mps") if &"cruise_speed_mps" in tn else null
					out.append({
						"id": tid,
						"is_flow": false,
						"pos": cxf_t.origin,
						"yaw": cxf_t.basis.get_euler().y,
						"vel": wvel_tv as Vector3 if wvel_tv is Vector3 else Vector3.ZERO,
						"step_delta": sd_tv as Vector3 if sd_tv is Vector3 else Vector3.ZERO,
						"yaw_delta": float(yd_tv) if (yd_tv is float or yd_tv is int) else 0.0,
						"deck_half": dh_mt * U,
						"deck_height": dy_mt * U,
						"deck_local_y": 0.0,
						"s": 0.0,
						"speed": float(spd_tv) if (spd_tv is float or spd_tv is int) else 0.0,
						"route_kind": "target",
						"path_idx": -1,
						"dir_sign": 1.0,
					})
					if out.size() >= MAX_PLATFORMS:
						return out
		var flow_obj := flow_v as Object
		var fid := flow_obj.get_instance_id()
		var cm := player_pos * INV_U
		var now_u := Time.get_ticks_usec()
		if stand_car == null and fid == _flow_skip_id and now_u >= _flow_skip_usec:
			var dt_s := float(now_u - _flow_skip_usec) * 1e-6
			if cm.distance_to(_flow_skip_cm) + 42.0 * dt_s < _flow_skip_mind - 14.5:
				return out
		var fpx_v: Variant = flow_obj.get("_car_px")
		var fpy_v: Variant = flow_obj.get("_car_py")
		var fpz_v: Variant = flow_obj.get("_car_pz")
		var fcars_v: Variant = flow_obj.get("_cars_t")
		if fpx_v is PackedFloat32Array and fpy_v is PackedFloat32Array and fpz_v is PackedFloat32Array and fcars_v is Array:
			var px_arr := fpx_v as PackedFloat32Array
			var py_arr := fpy_v as PackedFloat32Array
			var pz_arr := fpz_v as PackedFloat32Array
			var cars_arr := fcars_v as Array
			var r2_m := 14.0 * 14.0
			var nc := mini(cars_arr.size(), mini(px_arr.size(), mini(py_arr.size(), pz_arr.size())))
			var frzx: PackedFloat32Array
			var frzz: PackedFloat32Array
			var fspd: PackedFloat32Array
			var fdir: PackedFloat32Array
			var fs: PackedFloat32Array
			var floop: PackedByteArray
			var tables_loaded := false
			var cmx := cm.x
			var cmy := cm.y
			var cmz := cm.z
			var min_d := 1e6
			var min_d2 := 1e12
			for ci in nc:
				var dz := pz_arr[ci] - cmz
				var adz := dz if dz >= 0.0 else -dz
				if adz > 14.0:
					if adz < min_d:
						var py_f := py_arr[ci]
						if py_f > -1e8:
							var dx_f := px_arr[ci] - cmx
							var dy_f := py_f - cmy
							var d2_f := dx_f * dx_f + dy_f * dy_f + dz * dz
							if d2_f < min_d2:
								min_d2 = d2_f
								min_d = sqrt(d2_f)
					continue
				var py := py_arr[ci]
				if py < -1e8:
					continue
				var dy := py - cmy
				var dx := px_arr[ci] - cmx
				var d2 := dx * dx + dy * dy + dz * dz
				if d2 < min_d2:
					min_d2 = d2
					min_d = sqrt(d2)
				if d2 <= r2_m:
					if not tables_loaded:
						tables_loaded = true
						frzx = flow_obj.get("_car_rzx") as PackedFloat32Array
						frzz = flow_obj.get("_car_rzz") as PackedFloat32Array
						fspd = flow_obj.get("_car_spd") as PackedFloat32Array
						fdir = flow_obj.get("_car_dir") as PackedFloat32Array
						fs = flow_obj.get("_car_s") as PackedFloat32Array
						floop = flow_obj.get("_car_is_loop") as PackedByteArray
					var car_obj: Variant = cars_arr[ci]
					if not (car_obj is Object):
						continue
					var co := car_obj as Object
					var is_lp := floop[ci] != 0 if ci < floop.size() else false
					var fx2 := frzx[ci] if ci < frzx.size() else 0.0
					var fz2 := frzz[ci] if ci < frzz.size() else -1.0
					var spd := fspd[ci] if ci < fspd.size() else 0.0
					var dir_v := fdir[ci] if ci < fdir.size() else 1.0
					var cxf_raw: Variant = co.get("curr_transform")
					var cxf2: Transform3D
					if cxf_raw is Transform3D and not (cxf_raw as Transform3D).is_equal_approx(Transform3D.IDENTITY):
						cxf2 = cxf_raw as Transform3D
					else:
						var b_xf := Basis(Vector3(-fz2, 0.0, fx2), Vector3(0.0, 1.0, 0.0), Vector3(-fx2, 0.0, -fz2))
						cxf2 = Transform3D(b_xf, Vector3(px_arr[ci] * U, py * U, pz_arr[ci] * U))
					var wvel_raw: Variant = co.get("world_velocity")
					var vel_w: Vector3 = wvel_raw as Vector3 if (wvel_raw is Vector3 and (wvel_raw as Vector3).length_squared() > 1e-4) else (Vector3(fx2, 0.0, fz2) * (spd * dir_v * U))
					var dh_m2: Vector2 = co.get("deck_half_m") as Vector2 if co.get("deck_half_m") is Vector2 else Vector2(2.2, 5.0)
					var dy_mv2: Variant = co.get("deck_height_m")
					var dy_m2 := float(dy_mv2) if (dy_mv2 is float or dy_mv2 is int) else 1.4
					out.append({
						"id": co.get_instance_id(),
						"is_flow": true,
						"is_loop": is_lp,
						"route_kind": "loop" if is_lp else "feeder",
						"pos": cxf2.origin,
						"yaw": cxf2.basis.get_euler().y,
						"vel": vel_w,
						"step_delta": Vector3.ZERO,
						"yaw_delta": 0.0,
						"deck_half": dh_m2 * U,
						"deck_height": dy_m2 * U,
						"deck_local_y": 0.0,
						"s": fs[ci] if ci < fs.size() else 0.0,
						"speed": spd,
						"path_idx": -1,
						"dir_sign": dir_v,
					})
					if out.size() >= MAX_PLATFORMS:
						return out
			if out.is_empty():
				_flow_skip_id = fid
				_flow_skip_usec = now_u
				_flow_skip_cm = cm
				_flow_skip_mind = min_d if min_d2 < 1e11 else 1e5
			return out
		var f_cars_v: Variant = flow_obj.call("get_nearby_flow_cars", player_pos, 18.0)
		if f_cars_v is Array:
			for fc_v in (f_cars_v as Array):
				if not (fc_v is Dictionary):
					continue
				var fc := fc_v as Dictionary
				var cxf2: Transform3D = fc.get("curr_transform", Transform3D.IDENTITY) as Transform3D
				var dh_m2: Vector2 = fc.get("deck_half_m", Vector2(2.2, 5.0)) as Vector2
				var dy_m2 := float(fc.get("deck_height_m", 1.4))
				var is_lp := bool(fc.get("is_loop", false))
				out.append({
					"id": int(fc.get("instance_id", 0)),
					"is_flow": true,
					"is_loop": is_lp,
					"route_kind": "loop" if is_lp else "feeder",
					"pos": cxf2.origin,
					"yaw": cxf2.basis.get_euler().y,
					"vel": fc.get("world_velocity", Vector3.ZERO) as Vector3,
					"step_delta": Vector3.ZERO,
					"yaw_delta": 0.0,
					"deck_half": dh_m2 * U,
					"deck_height": dy_m2 * U,
					"deck_local_y": 0.0,
					"s": float(fc.get("s", 0.0)),
					"speed": float(fc.get("speed", 0.0)),
					"path_idx": -1,
					"dir_sign": float(fc.get("dir", 1.0)),
				})
				if out.size() >= MAX_PLATFORMS:
					return out
		return out
	if traffic.has_method("get_snapshot_cars"):
		var snap_dict_v: Variant = traffic.call("get_snapshot_cars", player_pos, 26.0)
		if snap_dict_v is Dictionary:
			var sd := snap_dict_v as Dictionary
			var t_cars: Array = sd.get("traffic_cars", []) as Array if sd.get("traffic_cars") is Array else []
			var f_cars: Array = sd.get("flow_cars", []) as Array if sd.get("flow_cars") is Array else []
			for tc_v in t_cars:
				if not (tc_v is Dictionary):
					continue
				var tc := tc_v as Dictionary
				var cxf: Transform3D = tc.get("curr_transform", Transform3D.IDENTITY) as Transform3D
				var dh_m: Vector2 = tc.get("deck_half_m", Vector2(4.3, 7.5)) as Vector2
				var dy_m := SimKin._f(tc.get("deck_height_m"), 4.6)
				out.append({
					"id": SimKin._i(tc.get("instance_id"), 0),
					"is_flow": false,
					"pos": cxf.origin,
					"yaw": cxf.basis.get_euler().y,
					"vel": SimKin._v3(tc.get("world_velocity"), Vector3.ZERO),
					"step_delta": SimKin._v3(tc.get("step_delta"), Vector3.ZERO),
					"yaw_delta": SimKin._f(tc.get("yaw_delta"), 0.0),
					"deck_half": dh_m * U,
					"deck_height": dy_m * U,
					"deck_local_y": 0.0,
					"s": 0.0,
					"speed": SimKin._f(tc.get("speed"), 0.0),
					"route_kind": SimKin._s(tc.get("route_kind"), "convoy"),
					"path_idx": -1,
					"dir_sign": 1.0,
				})
				if out.size() >= MAX_PLATFORMS:
					return out
			for fc_v in f_cars:
				if not (fc_v is Dictionary):
					continue
				var fc := fc_v as Dictionary
				var cxf2: Transform3D = fc.get("curr_transform", Transform3D.IDENTITY) as Transform3D
				var dh_m2: Vector2 = fc.get("deck_half_m", Vector2(2.2, 5.0)) as Vector2
				var dy_m2 := SimKin._f(fc.get("deck_height_m"), 1.4)
				var is_lp := SimKin._b(fc.get("is_loop"), false)
				out.append({
					"id": SimKin._i(fc.get("instance_id"), 0),
					"is_flow": true,
					"is_loop": is_lp,
					"route_kind": "loop" if is_lp else "feeder",
					"pos": cxf2.origin,
					"yaw": cxf2.basis.get_euler().y,
					"vel": SimKin._v3(fc.get("world_velocity"), Vector3.ZERO),
					"step_delta": Vector3.ZERO,
					"yaw_delta": 0.0,
					"deck_half": dh_m2 * U,
					"deck_height": dy_m2 * U,
					"deck_local_y": 0.0,
					"s": SimKin._f(fc.get("s"), 0.0),
					"speed": SimKin._f(fc.get("speed"), 0.0),
					"path_idx": -1,
					"dir_sign": SimKin._f(fc.get("dir"), 1.0),
				})
				if out.size() >= MAX_PLATFORMS:
					return out
			return out

	var cands: Array = []
	var stand_id := stand_car.get_instance_id() if stand_car != null else 0

	# Fallback Convoy / scripted traffic cars
	for list_key in ["cars", "_cars", "platforms"]:
		var cv: Variant = traffic.get(list_key)
		if cv is Array:
			for c in (cv as Array):
				if c is Node3D and is_instance_valid(c):
					var cn := c as Node3D
					var d2 := (cn.global_position if cn.is_inside_tree() else cn.position).distance_squared_to(player_pos)
					if d2 <= PLATFORM_RADIUS_SQ or cn.get_instance_id() == stand_id:
						cands.append({"obj": cn, "d2": d2, "is_flow": false})

	if cands.size() > MAX_PLATFORMS:
		cands.sort_custom(func(a, b): return float(a["d2"]) < float(b["d2"]))
		cands.resize(MAX_PLATFORMS)

	for item in cands:
		var obj: Node3D = item["obj"]
		var is_flow: bool = item["is_flow"]
		var pos := obj.global_position if obj.is_inside_tree() else obj.position
		var yaw := obj.rotation.y
		var vel := SimKin._v3(obj.get("world_velocity"), Vector3.ZERO)
		var dh := obj.get("deck_half") as Vector2 if obj.get("deck_half") is Vector2 else Vector2(2.2, 5.0)
		var deck_y := SimKin._f(obj.get("deck_height"), 1.4)
		out.append({
			"id": obj.get_instance_id(),
			"is_flow": is_flow,
			"pos": pos,
			"yaw": yaw,
			"vel": vel,
			"step_delta": SimKin._v3(obj.get("step_delta"), Vector3.ZERO),
			"yaw_delta": SimKin._f(obj.get("yaw_delta"), 0.0),
			"deck_half": dh,
			"deck_height": deck_y,
			"s": SimKin._f(obj.get("s"), 0.0),
			"speed": SimKin._f(obj.get("speed"), vel.length()),
			"path_idx": SimKin._i(obj.get("path_idx"), 0),
			"dir_sign": SimKin._f(obj.get("dir_sign"), 1.0),
		})
	return out


static func _find_platform_idx(platforms: Array, id: int) -> int:
	for i in platforms.size():
		if int((platforms[i] as Dictionary).get("id", 0)) == id:
			return i
	return -1


static func _find_prop_key(obj: Object, keys: Array[StringName]) -> StringName:
	for k in keys:
		if k in obj:
			return k
	return &""


static func _first_float(obj: Object, keys: Array[StringName], fallback: float) -> float:
	for k in keys:
		var v: Variant = obj.get(k)
		if v != null:
			return float(v)
	return fallback


static func _first_bool(obj: Object, keys: Array[StringName], fallback: bool) -> bool:
	for k in keys:
		var v: Variant = obj.get(k)
		if v != null:
			return bool(v)
	return fallback


static func _first_vec3(obj: Object, keys: Array[StringName], fallback: Vector3) -> Vector3:
	for k in keys:
		var v: Variant = obj.get(k)
		if v is Vector3:
			return v as Vector3
	return fallback
