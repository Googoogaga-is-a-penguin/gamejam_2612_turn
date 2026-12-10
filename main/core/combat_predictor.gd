class_name CombatPredictor
extends Node

## Async true deterministic 2.0 s combat predictor & causal action backtracker.
## Runs DetSimWorld off-thread via a persistent Thread + Mutex + Semaphore.
## Enforces MIN_INTERVAL_USEC = 100_000 (~10 Hz) with latest-only slot coalescing.

const SimKin = preload("res://core/sim_kinematics.gd")
const SnapScript = preload("res://core/world_snapshot.gd")
const DetSimScript = preload("res://core/det_sim_world.gd")

const MIN_INTERVAL_USEC := 100_000

var _predict_always: bool = false
var _history: SnapScript.ActionHistory = SnapScript.ActionHistory.new()
var _sim_world: DetSimScript = DetSimScript.new()

# Worker synchronization
var _thread: Thread = null
var _mutex: Mutex = Mutex.new()
var _sem: Semaphore = Semaphore.new()
var _running: bool = false
var _stop: bool = false
var _worker_busy: bool = false
var _cancel_inflight: bool = false
var _pending_priority: bool = false

# Latest-only coalescing slot + inflight/output buffers
var _pending_slot: SnapScript = null
var _inflight_slot: SnapScript = null
var _latest_result: Dictionary = {}
var _consumed_result_seq: int = 0
var _result_seq: int = 0

# Rate limit & telemetry
var _last_dispatch_usec: int = 0
var _dispatches: int = 0
var _coalesced: int = 0
var _completed: int = 0
var _last_capture_ms: float = 0.0
var _last_rollout_ms: float = 0.0
var _next_local_action_id: int = 1
var _warmed_level_id: int = 0
var _active_parry_action_id: int = 0
var _active_parry_until_usec: int = 0
var _cached_ts: Object = null
var _cached_p: Object = null
var _last_pred_cam_basis: Basis = Basis.IDENTITY
var _has_last_pred_cam: bool = false
var _last_pred_atk_serial: int = -1
var _last_mid_repredict_frame: int = -1
var _ts_checked: bool = false
var _p_checked: bool = false


func _init() -> void:
	_sync_predict_always_param()
	ensure_started()


func _ready() -> void:
	_sync_predict_always_param()
	ensure_started()


func _exit_tree() -> void:
	shutdown()


func ensure_started() -> void:
	_mutex.lock()
	var already := _running
	if not already:
		_stop = false
		_running = true
	_mutex.unlock()
	if not already:
		_sim_world.set_cancel_callback(_is_inflight_cancelled)
		_thread = Thread.new()
		_thread.start(_worker_loop)


func _is_inflight_cancelled() -> bool:
	_mutex.lock()
	var c := _cancel_inflight or _stop
	_mutex.unlock()
	return c


func shutdown() -> void:
	_mutex.lock()
	var was_running := _running
	_stop = true
	_cancel_inflight = true
	_pending_priority = false
	_pending_slot = null
	_inflight_slot = null
	_mutex.unlock()
	if was_running:
		_sem.post()
		if _thread != null and _thread.is_started():
			_thread.wait_to_finish()
		_thread = null
		_mutex.lock()
		_running = false
		_worker_busy = false
		_mutex.unlock()
	if _sim_world != null:
		_sim_world.cleanup()
	_mutex.lock()
	_latest_result.clear()
	_pending_slot = null
	_inflight_slot = null
	_mutex.unlock()
	_history.clear()
	_cached_ts = null
	_cached_p = null
	_active_parry_action_id = 0
	_active_parry_until_usec = 0
	_last_pred_cam_basis = Basis.IDENTITY
	_has_last_pred_cam = false
	_last_pred_atk_serial = -1
	_last_mid_repredict_frame = -1
	SnapScript.clear_static_caches()
	SimKin.clear_caches()


func set_predict_always(enabled: bool) -> void:
	_predict_always = enabled


func is_predict_always() -> bool:
	return _predict_always


func _sync_predict_always_param() -> void:
	var pn := _get_params_node()
	if pn != null and pn.has_method("getb"):
		var bv: Variant = pn.call("getb", "rules.predict_always")
		if bv != null and bool(bv):
			_predict_always = true
			return
	var ts: Object = _get_turn_session()
	if ts != null and ts.has_method("get_game_param"):
		var pv: Variant = ts.call("get_game_param", "rules.predict_always", _predict_always)
		if pv != null:
			_predict_always = bool(pv)


func _get_turn_session() -> Object:
	if _cached_ts != null and is_instance_valid(_cached_ts):
		return _cached_ts
	if _ts_checked:
		return null
	_ts_checked = true
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var root := (ml as SceneTree).root
		if root != null:
			_cached_ts = root.get_node_or_null("TurnSession")
	return _cached_ts


func _get_params_node() -> Object:
	if _cached_p != null and is_instance_valid(_cached_p):
		return _cached_p
	if _p_checked:
		return null
	_p_checked = true
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var root := (ml as SceneTree).root
		if root != null:
			var p_direct := root.get_node_or_null("P")
			if p_direct != null and p_direct.has_method("getb"):
				_cached_p = p_direct
				return _cached_p
			for c in root.get_children():
				if c.has_method("getf") and c.has_method("set_value") and c.has_method("gets"):
					_cached_p = c
					break
	return _cached_p


## Exact M3/M4 wave-death CG & always-on lookahead eligibility gate.
## Runs throughout active combat (current_wave_alive_count >= 1) whenever no pending
## wave reinforcements exist, triggering CG on any predicted wave clear (1->0, 2->0, N->0).
static func should_monitor(level: Object, player: Object) -> bool:
	if player == null or level == null:
		return false
	if player.get("alive") != true:
		return false
	if SimKin._b(player.get("cg_invuln"), false):
		return false
	if level.has_method("supports_wave_death_cg"):
		if not SimKin._b(level.call("supports_wave_death_cg"), false):
			return false
	else:
		return false
	var st := SimKin._s(level.get("state"), "")
	if st != "fight" and st != "fight_wait" and st != "street_exit" and st != "alert":
		return false
	if level.has_method("current_wave_alive_count"):
		if SimKin._i(level.call("current_wave_alive_count"), -1) < 1:
			return false
	else:
		return false
	if level.has_method("has_pending_wave_reinforcements") and SimKin._b(level.call("has_pending_wave_reinforcements"), false):
		return false
	# Check replay / active CG flags on parent main scene if present
	var main_obj: Object = level.get("main")
	if main_obj == null and level is Node:
		main_obj = (level as Node).get_parent()
	if main_obj != null:
		if SimKin._b(main_obj.get("cg_active"), false):
			return false
		if main_obj.has_method("is_cg_active") and SimKin._b(main_obj.call("is_cg_active"), false):
			return false
	return true


## Hook target for player.on_combat_action(action_kind, move_id).
func on_player_action(level: Object, player: Object, action_kind: StringName,
		move_id: StringName = &"") -> void:
	if action_kind != &"parry" and action_kind != &"slash":
		return
	var monitored := should_monitor(level, player)
	if not monitored and not _predict_always:
		return

	if not _running:
		ensure_started()
	var t0 := Time.get_ticks_usec()
	var action_id := SimKin._i(player.get("active_action_id"), 0) if player != null else 0
	if action_id == 0:
		action_id = _next_local_action_id
		_next_local_action_id += 1

	if action_kind == &"parry":
		_active_parry_action_id = action_id
		_active_parry_until_usec = t0 + 2_200_000

	var capture_meta := _build_capture_meta(player, action_kind, action_id, t0)

	var snap := SnapScript.capture(level, player, action_kind, move_id, action_id, capture_meta, true)
	var t1 := Time.get_ticks_usec()
	_last_capture_ms = float(t1 - t0) * 0.001
	_record_pred_cam_pose(level, player)

	# Archive into ActionHistory (cap=16, 2.2 s); reset if level restarted (sim_tick went backward)
	var snap_tick := SimKin._i(snap.meta.get("sim_tick"), 0)
	if _history.size() > 0:
		var latest_rec := _history.latest()
		if latest_rec != null and latest_rec.sim_tick > snap_tick:
			_history.clear()
			_active_parry_action_id = action_id if action_kind == &"parry" else 0
			_active_parry_until_usec = (t0 + 2_200_000) if action_kind == &"parry" else 0

	var rec := SnapScript.ActionRecord.new()
	rec.action_id = action_id
	rec.sim_tick = snap_tick
	rec.sim_time_s = SimKin._f(snap.meta.get("sim_time_s"), 0.0)
	rec.action_kind = action_kind
	rec.move_id = move_id
	var rs_v: Variant = snap.player.get("rig_state")
	rec.pose_state = (rs_v as Dictionary).duplicate() if rs_v is Dictionary else {}
	rec.snapshot = snap
	_history.push(rec)

	_submit_snapshot(snap, t1)


func _build_capture_meta(player: Object, action_kind: StringName, action_id: int, now_usec: int) -> Dictionary:
	var capture_meta := {}
	var parry_t := SimKin._f(player.get("parry_timer"), 0.0) if player != null else 0.0
	var is_parry := player != null and player.has_method("is_parrying") and bool(player.call("is_parrying"))
	if action_kind == &"parry" and action_id > 0:
		capture_meta["_parry_action_id"] = action_id
	elif _active_parry_action_id != 0 and (parry_t > 0.0 or is_parry or now_usec <= _active_parry_until_usec):
		capture_meta["_parry_action_id"] = _active_parry_action_id
	return capture_meta


func _get_cam_obj(main_or_level: Object, player: Object) -> Object:
	if main_or_level != null:
		var cv: Variant = main_or_level.get("cam")
		if cv is Object:
			return cv as Object
		var m_v: Variant = main_or_level.get("main")
		if m_v is Object:
			var mcv: Variant = (m_v as Object).get("cam")
			if mcv is Object:
				return mcv as Object
		if main_or_level is Node:
			var par := (main_or_level as Node).get_parent()
			if par != null:
				var pcv: Variant = par.get("cam")
				if pcv is Object:
					return pcv as Object
	if player != null:
		var cv2: Variant = player.get("_cam")
		if cv2 is Object:
			return cv2 as Object
	return null


func _get_proj_mgr(main_or_level: Object) -> Object:
	if main_or_level == null:
		return null
	var pv: Variant = main_or_level.get("proj")
	if pv is Object:
		return pv as Object
	var m_v: Variant = main_or_level.get("main")
	if m_v is Object:
		var mpv: Variant = (m_v as Object).get("proj")
		if mpv is Object:
			return mpv as Object
	if main_or_level is Node:
		var par := (main_or_level as Node).get_parent()
		if par != null:
			var ppv: Variant = par.get("proj")
			if ppv is Object:
				return ppv as Object
	return null


func _find_active_player_proj_action_id(main_or_level: Object) -> int:
	var pm := _get_proj_mgr(main_or_level)
	if pm == null:
		return 0
	var items_v: Variant = pm.get("items")
	if not (items_v is Array):
		return 0
	for it_v in (items_v as Array):
		if it_v is Dictionary:
			var it := it_v as Dictionary
			if it.get("alive", false) == true and str(it.get("owner", "")) == "player" and it.get("spent", false) != true:
				var cid := SimKin._i(it.get("causal_action_id"), 0)
				if cid > 0:
					return cid
				return _active_parry_action_id if _active_parry_action_id > 0 else -1
	return 0


func _resolve_active_action_id(player: Object, is_atk: bool, proj_aid: int) -> int:
	var p_aid := SimKin._i(player.get("active_action_id"), 0) if player != null else 0
	if is_atk and p_aid > 0:
		return p_aid
	if proj_aid > 0:
		return proj_aid
	if _active_parry_action_id > 0:
		return _active_parry_action_id
	return p_aid


func _read_cam_basis(main_or_level: Object, player: Object) -> Variant:
	var c_obj := _get_cam_obj(main_or_level, player)
	if c_obj == null:
		return null
	var is_zg := player != null and SimKin._b(player.get("zero_g_mode"), false)
	if is_zg:
		var zb_v: Variant = c_obj.get("zero_g_basis")
		if zb_v is Basis:
			return (zb_v as Basis).orthonormalized()
	var yv: Variant = c_obj.get("yaw")
	var pv: Variant = c_obj.get("pitch")
	if yv != null or pv != null:
		var y := float(yv) if yv != null else 0.0
		var p := float(pv) if pv != null else 0.0
		return (Basis(Vector3.UP, y) * Basis(Vector3.RIGHT, p)).orthonormalized()
	if c_obj is Camera3D:
		return (c_obj as Camera3D).global_basis.orthonormalized()
	var c3d_v: Variant = c_obj.get("camera")
	if c3d_v is Camera3D:
		return (c3d_v as Camera3D).global_basis.orthonormalized()
	return null


func _record_pred_cam_pose(main_or_level: Object, player: Object) -> void:
	var b_v: Variant = _read_cam_basis(main_or_level, player)
	if b_v is Basis:
		_last_pred_cam_basis = (b_v as Basis).orthonormalized()
		_has_last_pred_cam = true
	if player != null:
		var ss: Variant = player.get("swing_serial")
		_last_pred_atk_serial = int(ss) if ss != null else -1


func _did_cam_move_during_action(main_or_level: Object, player: Object) -> bool:
	if not _has_last_pred_cam:
		return false
	var b_v: Variant = _read_cam_basis(main_or_level, player)
	if not (b_v is Basis):
		return false
	var cur_b := (b_v as Basis).orthonormalized()
	var q_prev := _last_pred_cam_basis.get_rotation_quaternion()
	var q_cur := cur_b.get_rotation_quaternion()
	return q_prev.angle_to(q_cur) >= 0.012


func _is_result_stale(main_scene: Object, res: Dictionary) -> bool:
	if res.is_empty():
		return true
	if main_scene == null:
		return false
	var st_v: Variant = main_scene.get("sim_tick")
	if st_v == null:
		return false
	var cur_tick := int(st_v)
	var start_tick := SimKin._i(res.get("start_tick"), 0)
	if start_tick > cur_tick + 2:
		return true
	if cur_tick - start_tick > 150:
		return true
	return false


func _enrich_causal_metadata(res: Dictionary) -> Dictionary:
	if res.is_empty():
		return res
	var out := res.duplicate()
	var start_tick := SimKin._i(out.get("start_tick"), 0)
	var start_time_s := SimKin._f(out.get("start_time_s"), 0.0)
	var trig_id := SimKin._i(out.get("trigger_action_id"), 0)
	var causal_id := SimKin._i(out.get("causal_action_id"), 0)
	if causal_id <= 0:
		causal_id = trig_id
	out["trigger_action_id"] = trig_id
	out["causal_action_id"] = causal_id
	out["start_tick"] = start_tick
	out["start_time_s"] = start_time_s

	var causal_rec: SnapScript.ActionRecord = _history.find_action_record(causal_id) if causal_id > 0 else null
	if causal_rec != null and start_tick > 0 and causal_rec.sim_tick > start_tick:
		causal_rec = null
	var trig_rec: SnapScript.ActionRecord = _history.find_action_record(trig_id) if trig_id > 0 else null
	if trig_rec != null and start_tick > 0 and trig_rec.sim_tick > start_tick:
		trig_rec = null
	if causal_rec == null and trig_rec != null:
		causal_rec = trig_rec

	var causal_start_tick := causal_rec.sim_tick if causal_rec != null else start_tick
	var causal_start_time_s := causal_rec.sim_time_s if causal_rec != null else start_time_s
	var action_start_tick := trig_rec.sim_tick if trig_rec != null else causal_start_tick
	var action_start_time_s := trig_rec.sim_time_s if trig_rec != null else causal_start_time_s

	out["causal_start_tick"] = causal_start_tick
	out["causal_start_time_s"] = causal_start_time_s
	out["action_start_tick"] = action_start_tick
	out["action_start_time_s"] = action_start_time_s
	out["action_start_late_ticks"] = maxi(0, start_tick - causal_start_tick)
	if causal_rec != null:
		out["causal_record"] = causal_rec
	return out


func _sync_live_cam_and_rig_before_cg(main_scene: Object, player: Object) -> void:
	var cam_obj := _get_cam_obj(main_scene, player)
	if cam_obj == null:
		return
	if SimKin._b(cam_obj.get("first_person"), false) and cam_obj.has_method("fp_transform"):
		var cam3d_v: Variant = cam_obj.get("camera")
		if cam3d_v is Camera3D:
			var fp_v: Variant = cam_obj.call("fp_transform")
			if fp_v is Transform3D:
				(cam3d_v as Camera3D).global_transform = fp_v as Transform3D
	if player == null or not is_instance_valid(player):
		return
	var rig_v: Variant = player.get("rig")
	if not (rig_v is Node3D):
		return
	var rig := rig_v as Node3D
	if SimKin._b(player.get("zero_g_mode"), false):
		var zb_v: Variant = cam_obj.get("zero_g_basis")
		if zb_v is Basis:
			var b := (zb_v as Basis).orthonormalized()
			rig.global_transform = Transform3D(b * Basis.from_scale(rig.scale), rig.global_position)
	else:
		var pn := _get_params_node()
		var facing_cam := true
		if pn != null and pn.has_method("gets"):
			facing_cam = SimKin._s(pn.call("gets", "move.facing_mode"), "camera") == "camera"
		if facing_cam and not SimKin._b(rig.get("lock_heading"), false):
			var cy_v: Variant = cam_obj.get("yaw")
			if cy_v is float or cy_v is int:
				rig.set("facing_override", true)
				rig.set("facing_heading", float(cy_v))


func has_pending_or_inflight() -> bool:
	_mutex.lock()
	var busy := _worker_busy or _inflight_slot != null or _pending_slot != null
	_mutex.unlock()
	return busy


func _submit_snapshot_priority(snap: SnapScript, now_usec: int) -> void:
	var should_wake := false
	_mutex.lock()
	if not _worker_busy:
		_inflight_slot = snap
		_pending_slot = null
		_pending_priority = false
		_worker_busy = true
		_last_dispatch_usec = now_usec
		_dispatches += 1
		should_wake = true
	else:
		if _pending_slot != null:
			_coalesced += 1
		_pending_slot = snap
		_pending_priority = true
		_cancel_inflight = true
	_mutex.unlock()
	if should_wake:
		_sem.post()


func notify_action(level: Object, player: Object, action_kind: StringName,
		move_id: StringName = &"") -> void:
	on_player_action(level, player, action_kind, move_id)


func _submit_snapshot(snap: SnapScript, now_usec: int) -> void:
	var should_wake := false
	_mutex.lock()
	var can_dispatch := (not _worker_busy) and (now_usec - _last_dispatch_usec >= MIN_INTERVAL_USEC or _last_dispatch_usec == 0)
	if can_dispatch:
		_inflight_slot = snap
		_pending_slot = null
		_worker_busy = true
		_last_dispatch_usec = now_usec
		_dispatches += 1
		should_wake = true
	else:
		if _pending_slot != null:
			_coalesced += 1
		_pending_slot = snap
	_mutex.unlock()
	if should_wake:
		_sem.post()


## Called once per frame from main.gd. Dispatches coalesced / predict-always slots
## and delivers completed prediction results to CG controller when eligible.
func warm_level(main_scene: Object) -> void:
	if not _running:
		ensure_started()
	var level: Object = main_scene.get("level") if main_scene != null else null
	var player: Object = main_scene.get("player") if main_scene != null else null
	if level == null and main_scene != null and main_scene.has_method("combat_targets"):
		level = main_scene
	if level == null or player == null:
		return
	var prig: Variant = player.get("rig")
	if prig is Object and (prig as Object).has_method("hit_parts"):
		(prig as Object).call("hit_parts")
	_warmed_level_id = level.get_instance_id()
	SnapScript.capture(main_scene if main_scene != null else level, player, &"parry", &"", 0, {}, true)
	var all_enemies: Array = []
	if level.get("enemies") is Array:
		all_enemies.append_array(level.get("enemies") as Array)
	if level.has_method("get_prespawned_enemies"):
		var pe: Variant = level.call("get_prespawned_enemies")
		if pe is Array:
			all_enemies.append_array(pe as Array)
	if not all_enemies.is_empty():
		SnapScript.warm_prespawned_enemies(level, all_enemies)


func tick(main_scene: Object, _dt: float) -> void:
	if not _running:
		ensure_started()
	var now_usec := Time.get_ticks_usec()
	if (Engine.get_process_frames() & 15) == 0:
		_sync_predict_always_param()

	var level: Object = main_scene.get("level") if main_scene != null else null
	var player: Object = main_scene.get("player") if main_scene != null else null
	if level == null and main_scene != null and main_scene.has_method("combat_targets"):
		level = main_scene
	if level != null and player != null:
		var lid := level.get_instance_id()
		if lid != _warmed_level_id:
			_warmed_level_id = lid
			SnapScript.capture(main_scene if main_scene != null else level, player, &"", &"", 0, {}, false)

	# 1. Deliver completed prediction result if fresh
	var new_res: Dictionary = {}
	_mutex.lock()
	if _result_seq > _consumed_result_seq and not _latest_result.is_empty():
		_consumed_result_seq = _result_seq
		new_res = _latest_result
	_mutex.unlock()

	if not new_res.is_empty() and main_scene != null and not _is_result_stale(main_scene, new_res):
		var cg_ctrl: Variant = main_scene.get("_cg_controller")
		if cg_ctrl != null and cg_ctrl is Object and (cg_ctrl as Object).has_method("on_prediction_ready"):
			if SimKin._s(new_res.get("outcome"), "none") == "target_killed" \
					and SimKin._i(new_res.get("trigger_action_id"), 0) != 0 \
					and should_monitor(level, player):
				var enriched := _enrich_causal_metadata(new_res)
				_sync_live_cam_and_rig_before_cg(main_scene, player)
				(cg_ctrl as Object).call("on_prediction_ready", enriched, self, main_scene)

	# 2. Mid-action / mid-parry / reflected-projectile camera turn re-prediction
	# Checked BEFORE promoting stale _pending_slot so a rotated camera immediately supersedes old frame-t snapshots!
	var cur_frame := Engine.get_process_frames()
	if level != null and player != null and should_monitor(level, player) and _last_mid_repredict_frame != cur_frame:
		var prig: Variant = player.get("rig")
		var is_atk := prig is Object and SimKin._b((prig as Object).get("is_attacking"), false)
		var is_grd := player.has_method("is_guard_up") and bool(player.call("is_guard_up"))
		var is_parry := player.has_method("is_parrying") and bool(player.call("is_parrying"))
		var proj_aid := _find_active_player_proj_action_id(main_scene if main_scene != null else level)
		var has_player_proj := proj_aid != 0
		if (is_atk or is_grd or is_parry or has_player_proj) and _did_cam_move_during_action(main_scene, player):
			_last_mid_repredict_frame = cur_frame
			var ak := &"slash" if is_atk else &"parry"
			var mk := StringName(SimKin._s(player.get("last_attack"), "")) if is_atk else &""
			var aid := _resolve_active_action_id(player, is_atk, proj_aid)
			var capture_meta := _build_capture_meta(player, ak, aid, now_usec)
			var mid_snap := SnapScript.capture(main_scene if main_scene != null else level, player, ak, mk, aid, capture_meta, true)
			_record_pred_cam_pose(main_scene, player)
			_submit_snapshot_priority(mid_snap, Time.get_ticks_usec())
			return

	# 3. Promote coalesced pending slot OR run 10 Hz predict-always background capture
	var wake_pending := false
	_mutex.lock()
	var ready_slot := (not _worker_busy) and (now_usec - _last_dispatch_usec >= MIN_INTERVAL_USEC or _last_dispatch_usec == 0)
	if ready_slot and _pending_slot != null:
		_inflight_slot = _pending_slot
		_pending_slot = null
		_worker_busy = true
		_last_dispatch_usec = now_usec
		_dispatches += 1
		wake_pending = true
	_mutex.unlock()

	if wake_pending:
		_sem.post()
	elif ready_slot and _predict_always and level != null and player != null:
		var t0 := Time.get_ticks_usec()
		var bg_snap := SnapScript.capture(main_scene if main_scene != null else level, player, &"", &"", 0, {}, true)
		var t1 := Time.get_ticks_usec()
		_last_capture_ms = float(t1 - t0) * 0.001
		_record_pred_cam_pose(main_scene, player)
		_submit_snapshot(bg_snap, t1)


func try_pre_step_trigger(main_scene: Object, cg_ctrl: Variant, level: Object, player: Object, imminent: bool) -> bool:
	if cg_ctrl == null or not (cg_ctrl is Object) or not (cg_ctrl as Object).has_method("on_prediction_ready"):
		return false
	if not should_monitor(level, player):
		return false
	var prig: Variant = player.get("rig")
	var is_atk := prig is Object and SimKin._b((prig as Object).get("is_attacking"), false)
	var is_grd := player.has_method("is_guard_up") and bool(player.call("is_guard_up"))
	var is_parry := player.has_method("is_parrying") and bool(player.call("is_parrying"))
	var proj_aid := _find_active_player_proj_action_id(main_scene if main_scene != null else level)
	var has_player_proj := proj_aid != 0
	var in_active_window := is_atk or is_grd or is_parry or has_player_proj
	var cur_swing_serial := SimKin._i(player.get("swing_serial"), -1) if player != null else -1
	var unpredicted_atk := is_atk and cur_swing_serial >= 0 and cur_swing_serial != _last_pred_atk_serial
	var cam_turned := in_active_window and _did_cam_move_during_action(main_scene, player)
	var needs_priority_pred := cam_turned or unpredicted_atk

	var effective_imminent := imminent
	if not effective_imminent and needs_priority_pred and is_atk and prig is Object:
		var ae := SimKin._f((prig as Object).get("attack_elapsed"), -1.0)
		var hf_v: Variant = (prig as Object).get("attack_hit_from")
		if hf_v == null:
			hf_v = (prig as Object).get("hit_from")
		var hf := SimKin._f(hf_v, -1.0)
		if ae >= 0.0 and hf >= 0.0 and ae + 0.02 >= hf:
			effective_imminent = true

	if needs_priority_pred:
		var now_usec := Time.get_ticks_usec()
		var ak := &"slash" if is_atk else &"parry"
		var mk := StringName(SimKin._s(player.get("last_attack"), "")) if is_atk else &""
		var aid := _resolve_active_action_id(player, is_atk, proj_aid)
		var capture_meta := _build_capture_meta(player, ak, aid, now_usec)
		var turn_snap := SnapScript.capture(main_scene if main_scene != null else level, player, ak, mk, aid, capture_meta, true)
		_last_mid_repredict_frame = Engine.get_process_frames()
		_record_pred_cam_pose(main_scene, player)
		_submit_snapshot_priority(turn_snap, Time.get_ticks_usec())

	if effective_imminent and (has_pending_or_inflight() or needs_priority_pred):
		var fast_res: Dictionary = await_inflight_result(55 if needs_priority_pred else 28)
		if not _is_result_stale(main_scene, fast_res) \
				and SimKin._s(fast_res.get("outcome"), "") == "target_killed" \
				and SimKin._i(fast_res.get("trigger_action_id"), 0) != 0:
			var enriched := _enrich_causal_metadata(fast_res)
			_sync_live_cam_and_rig_before_cg(main_scene, player)
			if (cg_ctrl as Object).call("on_prediction_ready", enriched, self, main_scene) == true:
				_mutex.lock()
				_consumed_result_seq = _result_seq
				_mutex.unlock()
				return true
	elif not needs_priority_pred and not has_pending_or_inflight():
		var ready_res: Dictionary = {}
		var ready_seq := 0
		_mutex.lock()
		if _result_seq > _consumed_result_seq and not _latest_result.is_empty():
			ready_res = _latest_result
			ready_seq = _result_seq
		_mutex.unlock()
		if not ready_res.is_empty() and not _is_result_stale(main_scene, ready_res) \
				and SimKin._s(ready_res.get("outcome"), "") == "target_killed" \
				and SimKin._i(ready_res.get("trigger_action_id"), 0) != 0:
			var enriched_ready := _enrich_causal_metadata(ready_res)
			_sync_live_cam_and_rig_before_cg(main_scene, player)
			if (cg_ctrl as Object).call("on_prediction_ready", enriched_ready, self, main_scene) == true:
				_mutex.lock()
				_consumed_result_seq = maxi(_consumed_result_seq, ready_seq)
				_mutex.unlock()
				return true
	return false


func handle_fast_kill_race(main_scene: Object, cg_ctrl: Variant, target_enemy: Node) -> void:
	if cg_ctrl == null or not (cg_ctrl is Object) or not (cg_ctrl as Object).has_method("on_prediction_ready"):
		return
	var res: Dictionary = await_inflight_result(90)
	if not _is_result_stale(main_scene, res) \
			and SimKin._s(res.get("outcome"), "") == "target_killed" \
			and SimKin._i(res.get("trigger_action_id"), 0) != 0:
		var enriched := _enrich_causal_metadata(res)
		enriched["target_enemy"] = target_enemy
		if (cg_ctrl as Object).call("on_prediction_ready", enriched, self, main_scene) == true:
			_mutex.lock()
			_consumed_result_seq = _result_seq
			_mutex.unlock()


func _worker_loop() -> void:
	while true:
		_sem.wait()
		while true:
			_mutex.lock()
			if _stop:
				_worker_busy = false
				_mutex.unlock()
				return
			var snap := _inflight_slot
			_inflight_slot = null
			if snap == null and _pending_slot != null:
				snap = _pending_slot
				_pending_slot = null
				_pending_priority = false
				_worker_busy = true
				_dispatches += 1
			if snap == null:
				_worker_busy = false
				_mutex.unlock()
				break
			_cancel_inflight = false
			_mutex.unlock()

			var t0 := Time.get_ticks_usec()
			var res: Dictionary = _sim_world.simulate_2s(snap)
			var t1 := Time.get_ticks_usec()
			var rollout_ms := float(t1 - t0) * 0.001
			var was_cancelled := SimKin._s(res.get("outcome"), "") == "cancelled"

			_mutex.lock()
			if not was_cancelled:
				_latest_result = res
				_result_seq += 1
				_completed += 1
				_last_rollout_ms = rollout_ms
			if _pending_slot != null and not _stop and (_pending_priority or (t1 - _last_dispatch_usec) >= MIN_INTERVAL_USEC):
				_inflight_slot = _pending_slot
				_pending_slot = null
				_pending_priority = false
				_last_dispatch_usec = t1
				_dispatches += 1
				_mutex.unlock()
				continue
			_worker_busy = false
			_mutex.unlock()
			break


## Find recorded pre-action snapshot/pose for a given player combat action_id.
func find_action_record(action_id: int) -> SnapScript.ActionRecord:
	return _history.find_action_record(action_id)


func get_latest_result() -> Dictionary:
	_mutex.lock()
	var copy := _latest_result
	_mutex.unlock()
	return _enrich_causal_metadata(copy) if not copy.is_empty() else copy


## Wait boundedly up to max_wait_ms for an in-flight or coalesced pending rollout.
func await_inflight_result(max_wait_ms: int = 6) -> Dictionary:
	var deadline_usec := Time.get_ticks_usec() + maxi(max_wait_ms, 0) * 1000
	while true:
		var busy := false
		var wake_pending := false
		var res: Dictionary = {}
		_mutex.lock()
		if not _worker_busy and _inflight_slot == null and _pending_slot != null:
			_inflight_slot = _pending_slot
			_pending_slot = null
			_worker_busy = true
			_dispatches += 1
			wake_pending = true
		busy = _worker_busy or _inflight_slot != null or _pending_slot != null
		res = _latest_result
		_mutex.unlock()
		if wake_pending:
			_sem.post()
		if not busy:
			return res
		if Time.get_ticks_usec() >= deadline_usec:
			return res
		OS.delay_usec(200)
	return {}


## Align live entities deterministically to a predicted DetSimWorld checkpoint.
func apply_reconciliation(level: Object, player: Object, result: Dictionary, target_tick: int) -> bool:
	if result.is_empty():
		return false
	var states_v: Variant = result.get("tick_states")
	if not (states_v is Array) or (states_v as Array).is_empty():
		return false
	var states := states_v as Array
	var best: Dictionary = {}
	var best_err := 999999
	for st_v in states:
		var st := st_v as Dictionary
		var err := absi(SimKin._i(st.get("tick"), -1) - target_tick)
		if err < best_err:
			best_err = err
			best = st
		if err == 0:
			break
	if best.is_empty():
		return false

	var best_tick := SimKin._i(best.get("tick"), target_tick)
	if player != null and is_instance_valid(player):
		var p_pos: Vector3 = SimKin._v3(best.get("player_pos"), Vector3.ZERO)
		var p_vel: Vector3 = SimKin._v3(best.get("player_vel"), Vector3.ZERO)
		var p_yaw := SimKin._f(best.get("player_yaw"), 0.0)
		var p_rig: Variant = player.get("rig")
		var p_node: Node3D = p_rig as Node3D if p_rig is Node3D else (player as Node3D if player is Node3D else null)
		if p_node != null:
			var cur_p := p_node.global_position if p_node.is_inside_tree() else p_node.position
			if cur_p.distance_squared_to(p_pos) > 0.0001:
				if p_node.is_inside_tree():
					p_node.global_position = p_pos
				else:
					p_node.position = p_pos
		elif player.get("pos") is Vector3:
			player.set("pos", p_pos)
		var is_zg := SimKin._b(player.get("zero_g_mode"), false)
		if player.get("vel") is Vector3:
			player.set("vel", p_vel)
		if is_zg and player.get("zero_g_velocity") is Vector3:
			player.set("zero_g_velocity", p_vel)
		if not is_zg and best.has("player_yaw") and player.get("yaw") != null:
			player.set("yaw", p_yaw)
		if p_rig is Object:
			var ro := p_rig as Object
			if not is_zg and ro.get("_vel_h") is Vector3:
				ro.set("_vel_h", Vector3(p_vel.x, 0.0, p_vel.z))
			if not is_zg and ro.get("vertical_velocity") != null:
				ro.set("vertical_velocity", p_vel.y)
			if not is_zg and best.has("player_yaw") and ro.get("heading") != null:
				ro.set("heading", p_yaw)
			if not is_zg and p_rig is Node3D and best.has("player_yaw"):
				(p_rig as Node3D).rotation.y = p_yaw
			if best.has("player_attack_time") and ro.get("attack_elapsed") != null:
				ro.set("attack_elapsed", SimKin._f(best.get("player_attack_time"), 0.0))
		if best.has("player_parry_timer") and player.get("parry_timer") != null:
			player.set("parry_timer", SimKin._f(best.get("player_parry_timer"), 0.0))
		if player.get("sim_tick") != null:
			player.set("sim_tick", best_tick)

	if level != null:
		var main_obj: Object = level.get("main")
		if main_obj == null and level is Node:
			main_obj = (level as Node).get_parent()
		if main_obj != null and best.has("rng_state") and main_obj.get("sim_rng_state") != null:
			main_obj.set("sim_rng_state", SimKin._i(best.get("rng_state"), 0))

		var targets: Array = []
		if level.has_method("combat_targets"):
			var ct: Variant = level.call("combat_targets")
			if ct is Array:
				targets = ct as Array
		elif level.get("enemies") is Array:
			targets = level.get("enemies") as Array

		var tgt_id := SimKin._i(result.get("target_enemy_id"), 0)
		var tgt_slot := SimKin._i(result.get("target_slot_idx"), -1)
		var chosen: Object = null
		for e in targets:
			if e == null or not is_instance_valid(e) or not (e is Object):
				continue
			var eo := e as Object
			if tgt_id != 0 and eo.get_instance_id() == tgt_id:
				chosen = eo
				break
			if tgt_slot >= 0 and SimKin._i(eo.get("slot_idx"), -1) == tgt_slot:
				chosen = eo
		if chosen == null:
			for e in targets:
				if e != null and is_instance_valid(e) and e is Object and (e as Object).get("alive") == true:
					chosen = e as Object
					break
		if chosen != null:
			var e_pos: Vector3 = SimKin._v3(best.get("enemy_pos"), Vector3.ZERO)
			if e_pos != Vector3.ZERO:
				var e_rig: Variant = chosen.get("rig")
				var e_node: Node3D = e_rig as Node3D if e_rig is Node3D else (chosen as Node3D if chosen is Node3D else null)
				if e_node != null:
					if e_node.is_inside_tree():
						e_node.global_position = e_pos
					else:
						e_node.position = e_pos
				if chosen.get("vel") is Vector3:
					chosen.set("vel", SimKin._v3(best.get("enemy_vel"), Vector3.ZERO))
				if chosen.get("zero_g_vel") is Vector3:
					chosen.set("zero_g_vel", SimKin._v3(best.get("enemy_vel"), Vector3.ZERO))
			if best.has("enemy_hp") and chosen.get("hp") != null:
				chosen.set("hp", SimKin._f(best.get("enemy_hp"), 1.0))
	return true


func get_metrics() -> Dictionary:
	_mutex.lock()
	var m := {
		"dispatches": _dispatches,
		"coalesced": _coalesced,
		"completed": _completed,
		"last_capture_ms": _last_capture_ms,
		"last_rollout_ms": _last_rollout_ms,
		"predict_always": _predict_always,
		"history_size": _history.size(),
		"worker_busy": _worker_busy,
		"has_pending": _inflight_slot != null or _pending_slot != null,
	}
	_mutex.unlock()
	return m
