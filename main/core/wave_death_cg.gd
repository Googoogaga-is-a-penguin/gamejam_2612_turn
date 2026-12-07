extends Node
class_name WaveDeathCG
## WaveDeathCG — 3rd-person variable-speed wave-clear death CG controller.
##
## Consumes M3 CombatPredictor `target_killed` results (and optional `causal_record`
## from ActionHistory) with overall 0.75x pacing and action-start rewind (`t` vs `t+k`):
##   1. Melee Kill CG (`&"melee"`): PRE_IMPACT (0.84x -> 0.068x continuous arc zoom-in) ->
##      IMPACT_SHATTER (0.024x hitstop -> 0.08x shatter arc pull-back) -> SETTLE_RECOVERY (ramp -> 1.0x continuous arc).
##   2. Parry Kill CG (`&"parry"`):
##      Stage 1 PARRY_FRONT (parry arc close-up) ->
##      Stage 2A PROJ_CHASE retreat (enemy-side facing player retreating with bullet along arc) ->
##      Stage 2B PROJ_CHASE orbit (orbit ~130-150° around live bullet pivot to player-side facing enemy) ->
##      Stage 3 PRE_IMPACT_SHATTER_SETTLE (player-side impact close-up -> shatter -> continuous arc settle).
##
## Note: core scripts must NOT reference module autoloads (P/Fx/Snd/B) directly
## because prepare_game.py renames them per episode; lookup goes through root.

signal cg_started(branch_name: StringName)
signal cg_finished(aborted: bool)

const SIM_DT := 1.0 / 60.0
const U := 1.0 / 0.547
const WORLD_LAYER := 1

# Overall CG pacing slowed to 0.75x (wall-clock phase durations scaled by 1 / 0.75)
const CG_SPEED_SCALE := 0.75
const CG_DUR_SCALE := 1.0 / CG_SPEED_SCALE
const MAX_REWIND_TICKS := 132 # 2.2 s at 60 Hz (matches ActionHistory.MAX_AGE_S)

const CAM_CLEAR_RADIUS := 0.28 * U
const CAM_PULL_MARGIN := 0.35 * U
const CAM_FLOOR_CLEAR := 0.55 * U
const CAM_MIN_DIST := 1.85 * U
const CAM_PERSONAL_MIN := 0.28

const MELEE_RADIUS_MIN := 3.8 * U
const MELEE_RADIUS_MAX := 5.5 * U
const MELEE_PRE_TS_START := 1.12 * CG_SPEED_SCALE
const MELEE_PRE_TS_END := 0.09 * CG_SPEED_SCALE
const MELEE_HITSTOP_DUR := 0.24 * CG_DUR_SCALE
const MELEE_SHATTER_TOTAL := 1.25 * CG_DUR_SCALE
const MELEE_ORBIT_RAD := deg_to_rad(215.0)

const PARRY_FRONT_DUR := 0.54 * CG_DUR_SCALE
const PARRY_FRONT_BACKTRACK_DUR := 0.45 * CG_DUR_SCALE
const PARRY_CHASE_2A_MIN_DUR := 0.56
const PARRY_CHASE_2A_MAX_DUR := 0.78
const PARRY_CHASE_2B_MIN_DUR := 0.66
const PARRY_CHASE_2B_MAX_DUR := 0.88
const PARRY_PRE_IMPACT_DUR := 0.22 * CG_DUR_SCALE
const PARRY_PRE_IMPACT_ETA := 0.10
const PARRY_SHATTER_HITSTOP_DUR := 0.22 * CG_DUR_SCALE
const PARRY_SHATTER_TOTAL := 1.15 * CG_DUR_SCALE
const SETTLE_RAMP_DUR := 0.80 * CG_DUR_SCALE

var active: bool = false
var branch: StringName = &""
var phase: StringName = &""
var cg_time_scale: float = 1.0
var zero_g_mode: bool = false
var camera: Camera3D = null

# Public telemetry / test-inspectable rewind & parry-stage fields
var causal_start_tick: int = 0
var causal_start_time_s: float = 0.0
var playback_start_tick: int = 0
var trigger_tick: int = 0
var rewind_ticks: int = 0
var rewind_active: bool = false
var rewind_used_film: bool = false
var proj_chase_substage: int = 0   # 0 = Stage 2A (enemy-side retreat facing player), 1 = Stage 2B (bullet-pivot orbit to enemy front)
var proj_chase_wall_time: float = 0.0
var proj_chase_retreat_time: float = 0.0
var proj_chase_orbit_time: float = 0.0

var _main: Node = null
var _level: Node = null
var _player: Node = null
var _game_cam: Variant = null
var _hud: Variant = null
var _proj: Variant = null
var _traffic: Variant = null
var _death_field: Variant = null
var _target_enemy: Node = null
var _target_car: Variant = null

var _pred: Dictionary = {}
var _causal_record: Variant = null
var _trigger_action_id: int = 0
var _causal_action_id: int = 0
var _kill_tick: int = 0
var _deflect_tick: int = -1
var _projectile_id: int = 0
var _kill_pos: Vector3 = Vector3.ZERO
var _kill_normal: Vector3 = Vector3.UP
var _kill_force: Vector3 = Vector3.ZERO
var _settle_floor_y: float = 0.0

var _phase_t: float = 0.0
var _total_t: float = 0.0
var _sim_accum: float = 0.0
var _elapsed_1x_s: float = 0.0
var _shatter_substage: int = 0   # Parry Phase 3: 0=pre_impact, 1=shatter_hold, 2=ramp, 3=settle
var _melee_ramping: bool = false
var _shatter_triggered: bool = false
var _debris_token: int = 0
var _causal_parry_pose_active: bool = false
var _parry_front_dur: float = PARRY_FRONT_DUR
var _kill_car_local: Vector3 = Vector3.ZERO
var _has_kill_car_local: bool = false
var _start_tick: int = 0
var _melee_swing_dur_ticks: float = 6.0
var _proj_chase_eta0: float = 0.5
var _proj_pre_impact_eta: float = 0.06
var _chase_dur_2a: float = PARRY_CHASE_2A_MIN_DUR
var _chase_dur_2b: float = PARRY_CHASE_2B_MIN_DUR
var _proj_chase_wall_dur: float = PARRY_CHASE_2A_MIN_DUR + PARRY_CHASE_2B_MIN_DUR
var _proj_chase_dir: Vector3 = Vector3.FORWARD
var _last_proj_pos: Vector3 = Vector3.ZERO
var _has_last_proj_pos: bool = false
var _last_alpha: float = 0.0
var _cam_fov_smooth: float = 62.0

# Continuous phase-handoff & arc state (prevents pops and static holds)
var _settle_arc_t: float = 0.0
var _parry_cur_th: float = -deg_to_rad(32.0)
var _parry_cur_dist: float = 2.95 * U
var _parry_cur_fov: float = 64.0
var _parry_cur_height: float = 0.34 * U
var _stage2_entry_th: float = deg_to_rad(14.0)
var _stage2_entry_dist: float = 2.05 * U
var _stage2_entry_fov: float = 52.0
var _stage2_entry_height: float = 0.34 * U
var _stage3_entry_th: float = deg_to_rad(168.0)
var _stage3_entry_dist: float = 2.30 * U
var _stage3_entry_fov: float = 49.0
var _stage3_entry_height: float = 0.78 * U
var _stage3_impact_th: float = deg_to_rad(196.0)
var _stage3_impact_dist: float = 2.30 * U
var _stage3_impact_fov: float = 44.0
var _stage3_impact_height: float = 0.96 * U
var _stage3_frame_fwd: Vector3 = Vector3.FORWARD
var _stage3_frame_side: Vector3 = Vector3.RIGHT
var _stage3_frame_up: Vector3 = Vector3.UP
var _has_stage3_frame: bool = false
var _melee_cur_ang_off: float = 0.0
var _melee_cur_rad_mul: float = 1.24
var _melee_cur_fov: float = 66.0
var _melee_cur_height: float = 1.55 * U
var _melee_impact_ang_off: float = deg_to_rad(75.0)
var _melee_impact_rad_mul: float = 0.54
var _melee_impact_fov: float = 46.0
var _melee_impact_height: float = 0.94 * U

# Action-start rewind state ([causal_start_tick .. trigger_tick])
var _rewind_tick_f: float = 0.0
var _rewind_end_tick: int = 0
var _rewind_film_history: Variant = null
var _rewind_film_start_t: float = 0.0
var _rewind_film_end_t: float = 0.0
var _rewind_start_ppos: Vector3 = Vector3.ZERO
var _rewind_end_ppos: Vector3 = Vector3.ZERO
var _rewind_has_ppos: bool = false
var _rewind_start_epos: Vector3 = Vector3.ZERO
var _rewind_end_epos: Vector3 = Vector3.ZERO
var _rewind_has_epos: bool = false
var _rewind_start_pose: Dictionary = {}

# Camera state
var _prev_cam: Camera3D = null
var _orbit_ang0: float = 0.0
var _orbit_dir: float = 1.0
var _orbit_radius: float = 4.6 * U
var _cam_dist_smooth: float = 4.6 * U
var _cam_eye_smooth: Vector3 = Vector3.ZERO
var _cam_pivot_smooth: Vector3 = Vector3.ZERO
var _cam_initialized: bool = false
var _az_bias: float = 0.0
var _az_bias_sign: int = 1
var _el_bias: float = 0.0
var _clear_sphere: SphereShape3D = null
var _overlap_sphere: SphereShape3D = null
var _space_arena_script: Script = null
var _space_arena_checked: bool = false

# Saved baselines for guaranteed abort/restore
var _has_saved_state: bool = false
var _saved_audio_speed: float = 1.0
var _saved_banner_time: float = 2.2
var _saved_hud_visible: bool = true
var _saved_cam_first_person: bool = true
var _traffic_external_set: bool = false

# Visual slow-mo pose snapshots: slot 0 = prev tick, slot 1 = curr tick
var _pose_valid := [false, false]
var _player_pose_xfs := [[], []]   # Array of [Node3D, Transform3D]
var _enemy_pose_xfs := [{}, {}]    # Dictionary: enemy instance id -> Array of [Node3D, Transform3D]

# Multi-kill wave clear: every countable enemy of this wave + simulated vision camera
var _wave_enemies: Array = []
var _extra_debris_tokens: Array = []
var _sim_cam_init_ppos: Vector3 = Vector3.ZERO
var _sim_cam_init_xf: Transform3D = Transform3D.IDENTITY
var _sim_cam_init_fov: float = 70.0
var _has_sim_cam_init: bool = false
var _car_pose_xfs := [[], []]      # Array of [Node3D, Transform3D]
var _proj_pose_xfs := [{}, {}]     # Dictionary: proj_key -> [Node3D, Transform3D]

# Cached root service lookups (no hardcoded episode autoload names)
var _params_node: Node = null
var _fx_node: Node = null
var _snd_node: Node = null


func _exit_tree() -> void:
	abort_and_restore()


func get_time_scale() -> float:
	return cg_time_scale


func get_camera() -> Camera3D:
	return camera


func setup(main_node: Node) -> void:
	_main = main_node


func on_prediction_ready(result: Dictionary, predictor: Object = null, main_node: Node = null) -> bool:
	if active:
		return false
	var out_v: Variant = result.get("outcome", "")
	if result.is_empty() or (str(out_v) if out_v != null else "") != "target_killed":
		return false
	var m := main_node if main_node != null else (_main if is_instance_valid(_main) else get_parent())
	if m == null or not is_instance_valid(m):
		return false
	var lvl: Variant = m.get("level")
	var pl: Variant = m.get("player")
	if not (lvl is Node) or not (pl is Node):
		return false
	var level_node := lvl as Node
	var player_node := pl as Node
	if player_node.get("alive") != true:
		return false
	if level_node.has_method("supports_wave_death_cg") and level_node.call("supports_wave_death_cg") != true:
		return false

	var target_enemy: Node = _resolve_target_from_prediction(level_node, result)
	if target_enemy == null or not is_instance_valid(target_enemy):
		return false

	# Pre-impact reconciliation when now_tick < kill_tick
	var now_tick := 0
	var st_m: Variant = m.get("sim_tick")
	var st_p: Variant = player_node.get("sim_tick")
	if st_m != null:
		now_tick = int(st_m)
	elif st_p != null:
		now_tick = int(st_p)
	var kt_v: Variant = result.get("kill_tick", now_tick + 1)
	var k_tick := int(kt_v) if kt_v != null else now_tick + 1
	if predictor != null and now_tick < k_tick:
		var t_rec := mini(now_tick, k_tick - 1)
		_reconcile_live_safely(predictor, level_node, player_node, target_enemy, result, t_rec)

	# Causal-action backtracking lookup (ALWAYS resolve causal_record for action_id > 0,
	# including when causal_action_id == trigger_action_id after a late camera-turn re-prediction!)
	var trig_v: Variant = result.get("trigger_action_id", 0)
	var trig_id := int(trig_v) if trig_v != null else 0
	var caus_v: Variant = result.get("causal_action_id", trig_id)
	var caus_id := int(caus_v) if caus_v != null else trig_id
	var causal_rec: Variant = result.get("causal_record", null)
	if causal_rec == null and predictor != null and predictor.has_method("find_action_record"):
		if caus_id > 0:
			causal_rec = predictor.call("find_action_record", caus_id)
		if causal_rec == null and trig_id > 0 and trig_id != caus_id:
			causal_rec = predictor.call("find_action_record", trig_id)

	return start(m, target_enemy, result, causal_rec)


func _is_hub_node(en: Node) -> bool:
	var k: Variant = en.get("kind")
	var eid: Variant = en.get("enemy_id")
	return (k != null and str(k) == "hub") or (eid != null and str(eid) == "energy_hub")


## All countable (non-hub) enemies of the level, de-duplicated, from combat_targets() and enemies.
func _collect_countable_enemies(level_node: Node) -> Array:
	var out: Array = []
	var seen := {}
	var lists: Array = []
	if level_node != null and is_instance_valid(level_node):
		if level_node.has_method("combat_targets"):
			var ct: Variant = level_node.call("combat_targets")
			if ct is Array:
				lists.append(ct)
		var en_v: Variant = level_node.get("enemies")
		if en_v is Array:
			lists.append(en_v)
	for lst in lists:
		for e in (lst as Array):
			if not (e is Node) or not is_instance_valid(e):
				continue
			var en := e as Node
			if _is_hub_node(en):
				continue
			var iid := en.get_instance_id()
			if seen.has(iid):
				continue
			seen[iid] = true
			out.append(en)
	return out


func _resolve_target_from_prediction(level_node: Node, result: Dictionary) -> Node:
	var explicit: Variant = result.get("target_enemy", null)
	if explicit is Node and is_instance_valid(explicit):
		return explicit as Node
	var list: Array = _collect_countable_enemies(level_node)
	var tgt_id_v: Variant = result.get("target_enemy_id", 0)
	var tgt_id := int(tgt_id_v) if tgt_id_v != null else 0
	var tgt_slot_v: Variant = result.get("target_slot_idx", -1)
	var tgt_slot := int(tgt_slot_v) if tgt_slot_v != null else -1
	if tgt_id != 0:
		for e in list:
			if (e as Node).get_instance_id() == tgt_id:
				return e as Node
	if tgt_slot >= 0:
		for e in list:
			var sv: Variant = (e as Node).get("slot_idx")
			if sv != null and int(sv) == tgt_slot:
				return e as Node
	var dead_fallback: Node = null
	for e in list:
		var en := e as Node
		if en.get("alive") == true:
			return en
		dead_fallback = en
	return dead_fallback


## Enemies that take part in this wave-clear: every predicted-killed enemy plus all still-alive ones.
func _resolve_wave_enemies(level_node: Node, result: Dictionary) -> Array:
	var out: Array = []
	var seen := {}
	var ids_v: Variant = result.get("killed_enemy_ids", null)
	var ids: Array = []
	if ids_v is PackedInt64Array:
		for i in (ids_v as PackedInt64Array):
			ids.append(int(i))
	elif ids_v is Array:
		for i in (ids_v as Array):
			ids.append(int(i))
	for e in _collect_countable_enemies(level_node):
		var en := e as Node
		var iid := en.get_instance_id()
		if seen.has(iid):
			continue
		if ids.has(iid) or en.get("alive") == true:
			seen[iid] = true
			out.append(en)
	if _target_enemy != null and is_instance_valid(_target_enemy) and not seen.has(_target_enemy.get_instance_id()):
		out.append(_target_enemy)
	return out


func _any_wave_enemy_alive() -> bool:
	if _wave_enemies.is_empty():
		return is_instance_valid(_target_enemy) and _target_enemy.get("alive") == true
	for e in _wave_enemies:
		if is_instance_valid(e) and (e as Node).get("alive") == true:
			return true
	return false


## If the tracked target died first, follow whichever wave enemy is still alive (the real last kill).
func _refresh_active_target() -> void:
	if is_instance_valid(_target_enemy) and _target_enemy.get("alive") == true:
		return
	for i in range(_wave_enemies.size() - 1, -1, -1):
		var e: Variant = _wave_enemies[i]
		if is_instance_valid(e) and (e as Node).get("alive") == true:
			_target_enemy = e as Node
			return


func _is_melee_swing_still_hitting() -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	var prig: Variant = _player.get("rig")
	return prig != null and is_instance_valid(prig) and prig.has_method("in_hit_window") and bool(prig.call("in_hit_window"))


## Keep the live gameplay camera (used by Combat.player_swing seen-block checks) on the same
## first-person eye pose the lookahead simulation assumes: initial pose translated with the player.
func sync_sim_vision_camera() -> void:
	if not _has_sim_cam_init or _game_cam == null or not is_instance_valid(_game_cam):
		return
	var gcam: Variant = _game_cam.get("camera")
	if not (gcam is Camera3D) or not is_instance_valid(gcam):
		return
	var dp := Vector3.ZERO
	if _player != null and is_instance_valid(_player):
		var prig: Variant = _player.get("rig")
		if prig is Node3D and is_instance_valid(prig):
			dp = (prig as Node3D).global_position - _sim_cam_init_ppos
	var xf := _sim_cam_init_xf
	xf.origin += dp
	(gcam as Camera3D).global_transform = xf
	(gcam as Camera3D).fov = _sim_cam_init_fov


func _reconcile_live_safely(predictor: Object, level_node: Node, player_node: Node, target_enemy: Node, result: Dictionary, target_tick: int) -> void:
	# Mock/POD players without a child .rig node use CombatPredictor.apply_reconciliation directly.
	if player_node.get("rig") == null:
		if predictor.has_method("apply_reconciliation"):
			predictor.call("apply_reconciliation", level_node, player_node, result, target_tick)
		return
	var states_v: Variant = result.get("tick_states")
	if not (states_v is Array) or (states_v as Array).is_empty():
		return
	var best: Dictionary = {}
	var best_err := 999999
	for st_v in (states_v as Array):
		if not (st_v is Dictionary):
			continue
		var st := st_v as Dictionary
		var st_t: Variant = st.get("tick", -1)
		var err := absi((int(st_t) if st_t != null else -1) - target_tick)
		if err < best_err:
			best_err = err
			best = st
		if err == 0:
			break
	if best.is_empty():
		return
	var prig: Variant = player_node.get("rig")
	if prig is Node3D and is_instance_valid(prig):
		var p_pos: Vector3 = best.get("player_pos", Vector3.ZERO)
		var pn := prig as Node3D
		if p_pos != Vector3.ZERO and pn.global_position.distance_squared_to(p_pos) <= 4.0:
			pn.global_position = p_pos
	var rec_eid_v: Variant = best.get("enemy_id", 0)
	var rec_eid := int(rec_eid_v) if rec_eid_v != null else 0
	var eid_ok := rec_eid == 0 or (is_instance_valid(target_enemy) and rec_eid == target_enemy.get_instance_id())
	if eid_ok and is_instance_valid(target_enemy) and target_enemy.get("alive") == true:
		var erig: Variant = target_enemy.get("rig")
		var e_pos: Vector3 = best.get("enemy_pos", Vector3.ZERO)
		if erig is Node3D and is_instance_valid(erig) and e_pos != Vector3.ZERO:
			var en := erig as Node3D
			if en.global_position.distance_squared_to(e_pos) <= 4.0:
				en.global_position = e_pos


func start(main_node: Node, target_enemy: Node, pred_result: Dictionary, causal_record: Variant = null) -> bool:
	if active:
		abort_and_restore()
	if main_node == null or not is_instance_valid(main_node):
		return false
	_main = main_node
	_level = main_node.get("level")
	_player = main_node.get("player")
	_game_cam = main_node.get("cam")
	_hud = main_node.get("hud")
	_proj = main_node.get("proj")
	if _player == null or not is_instance_valid(_player):
		return false

	_target_enemy = target_enemy
	if _target_enemy == null or not is_instance_valid(_target_enemy):
		_target_enemy = _find_fallback_target()
	if _target_enemy == null or not is_instance_valid(_target_enemy):
		return false

	_pred = pred_result.duplicate(false)
	_wave_enemies = _resolve_wave_enemies(_level, pred_result)
	_extra_debris_tokens.clear()
	_enemy_pose_xfs[0].clear()
	_enemy_pose_xfs[1].clear()
	_causal_record = causal_record
	var trig_v: Variant = _pred.get("trigger_action_id", 0)
	_trigger_action_id = int(trig_v) if trig_v != null else 0
	var caus_v: Variant = _pred.get("causal_action_id", _trigger_action_id)
	_causal_action_id = int(caus_v) if caus_v != null else _trigger_action_id
	var ktick_v: Variant = _pred.get("kill_tick", _get_sim_tick() + 1)
	_kill_tick = int(ktick_v) if ktick_v != null else _get_sim_tick() + 1
	var dtick_v: Variant = _pred.get("deflect_tick", -1)
	_deflect_tick = int(dtick_v) if dtick_v != null else -1
	var pid_v: Variant = _pred.get("projectile_id", 0)
	_projectile_id = int(pid_v) if pid_v != null else 0
	var kp_v: Variant = _pred.get("kill_pos", null)
	_kill_pos = kp_v as Vector3 if kp_v is Vector3 else _enemy_center(_target_enemy)
	var kn_v: Variant = _pred.get("kill_normal", null)
	_kill_normal = kn_v as Vector3 if kn_v is Vector3 else Vector3.UP
	if _kill_normal.length_squared() < 1e-6:
		_kill_normal = Vector3.UP
	else:
		_kill_normal = _kill_normal.normalized()
	var kf_v: Variant = _pred.get("kill_force", null)
	_kill_force = kf_v as Vector3 if kf_v is Vector3 else Vector3.ZERO

	var cause_v: Variant = _pred.get("kill_cause", "melee_slash")
	var cause := str(cause_v) if cause_v != null else "melee_slash"
	branch = &"parry" if cause == "projectile_parry" else &"melee"

	zero_g_mode = (_pred.get("zero_g_mode", false) == true) \
		or (_player.get("zero_g_mode") == true) \
		or (_game_cam != null and _game_cam.get("zero_g_mode") == true) \
		or (_target_enemy.get("zero_g_mode") == true)

	_traffic = _resolve_traffic()
	_target_car = _resolve_target_car(_pred.get("target_car", null))
	_death_field = _resolve_death_field()
	_settle_floor_y = _resolve_settle_floor_y()

	# Save baselines before mutating global/player state
	_saved_audio_speed = AudioServer.playback_speed_scale
	var params := _params()
	if params != null:
		var bt_v: Variant = params.call("getm", "rules.banner_time") if params.has_method("getm") else params.call("getf", "rules.banner_time")
		_saved_banner_time = float(bt_v) if bt_v != null else 3.0
		params.call("set_value", "rules.banner_time", maxf(_saved_banner_time, 12.0))
	if _hud != null and is_instance_valid(_hud):
		var hv: Variant = _hud.get("_visible_hud")
		_saved_hud_visible = (hv == true) if hv != null else (_hud.get("visible") == true)
		if _hud.has_method("set_hud_visible"):
			_hud.call("set_hud_visible", false)
		elif _hud is CanvasLayer:
			(_hud as CanvasLayer).visible = false
	_saved_cam_first_person = (_game_cam.get("first_person") == true) if _game_cam != null and is_instance_valid(_game_cam) else true
	_has_saved_state = true

	# Lock player inputs, enable CG invuln & 3rd person rig view
	_player.set("input_locked", true)
	_player.set("cg_invuln", true)
	_player.set("det_mode", true)
	if main_node.has_method("set_cg_controller"):
		main_node.call("set_cg_controller", self)
	if main_node.has_method("set_cg_active"):
		main_node.call("set_cg_active", true)
	var prig: Variant = _player.get("rig")
	if prig != null and is_instance_valid(prig) and prig.has_method("set_first_person_view"):
		prig.call("set_first_person_view", false)
	if _level != null and is_instance_valid(_level) and _level.has_method("force_show_lower_body"):
		_level.call("force_show_lower_body")
	if _game_cam != null and is_instance_valid(_game_cam):
		_capture_sim_vision_camera()
		_game_cam.set("first_person", false)
		sync_sim_vision_camera()
	if _player.has_method("_sync_fp_shadows"):
		_player.call("_sync_fp_shadows")

	if _traffic != null and is_instance_valid(_traffic) and _traffic.has_method("set_external_step"):
		_traffic.call("set_external_step", true)
		_traffic_external_set = true

	var sess := _session()
	if sess != null and sess.has_method("register_wave_cg"):
		sess.call("register_wave_cg", self)

	# Create and activate WaveCGCam
	var vp: Viewport = get_viewport() if is_inside_tree() else null
	_prev_cam = vp.get_camera_3d() if vp != null else null
	if (_prev_cam == null or not is_instance_valid(_prev_cam)) and _game_cam != null and is_instance_valid(_game_cam):
		var gc: Variant = _game_cam.get("camera")
		if gc is Camera3D:
			_prev_cam = gc as Camera3D
	_setup_cg_camera()

	# Reset per-CG timers & pose cache
	active = true
	_phase_t = 0.0
	_total_t = 0.0
	_sim_accum = 0.0
	_elapsed_1x_s = 0.0
	_shatter_substage = 0
	_melee_ramping = false
	_shatter_triggered = false
	_debris_token = 0
	_causal_parry_pose_active = false
	_parry_front_dur = PARRY_FRONT_DUR
	_kill_car_local = Vector3.ZERO
	_has_kill_car_local = false
	_pose_valid = [false, false]
	_az_bias = 0.0
	_az_bias_sign = 1
	_el_bias = 0.0
	_cam_initialized = false
	_settle_arc_t = 0.0
	_last_alpha = 0.0
	proj_chase_substage = 0
	proj_chase_wall_time = 0.0
	proj_chase_retreat_time = 0.0
	proj_chase_orbit_time = 0.0
	_proj_chase_eta0 = 0.5
	_proj_pre_impact_eta = 0.06
	_chase_dur_2a = PARRY_CHASE_2A_MIN_DUR
	_chase_dur_2b = PARRY_CHASE_2B_MIN_DUR
	_proj_chase_wall_dur = _chase_dur_2a + _chase_dur_2b
	_has_stage3_frame = false
	_has_last_proj_pos = false
	_last_proj_pos = _player_center()
	_proj_chase_dir = (_enemy_center(_target_enemy) - _player_center()).normalized()
	if _proj_chase_dir.length_squared() < 0.01:
		_proj_chase_dir = Vector3.FORWARD
	_cam_fov_smooth = camera.fov if camera != null and is_instance_valid(camera) else 64.0

	# Capture live t+k poses before potentially rewinding visuals to original action start t
	_capture_visual_pose(0)
	_capture_visual_pose(1)

	# Resolve action-start rewind window [causal_start_tick .. now_tick]
	var now_tick := _get_sim_tick()
	_setup_action_rewind(now_tick)
	_start_tick = playback_start_tick
	_melee_swing_dur_ticks = maxf(float(_kill_tick - _start_tick), 3.0)

	# Enter branch initial phase
	if branch == &"parry":
		_enter_parry_initial(now_tick)
	else:
		_enter_melee_initial(now_tick)

	_apply_time_scales()
	if not rewind_active:
		_capture_visual_pose(0)
		_capture_visual_pose(1)
	_update_camera(0.0, 0.0)
	cg_started.emit(branch)
	return true


func _capture_sim_vision_camera() -> void:
	_has_sim_cam_init = false
	if _game_cam == null or not is_instance_valid(_game_cam):
		return
	var gcam: Variant = _game_cam.get("camera")
	if not (gcam is Camera3D) or not is_instance_valid(gcam):
		return
	var cam3d := gcam as Camera3D
	var prig: Variant = _player.get("rig") if _player != null and is_instance_valid(_player) else null
	_sim_cam_init_ppos = (prig as Node3D).global_position if (prig is Node3D and is_instance_valid(prig)) else Vector3.ZERO
	if _saved_cam_first_person and _game_cam.has_method("fp_transform"):
		var fp_v: Variant = _game_cam.call("fp_transform")
		_sim_cam_init_xf = fp_v as Transform3D if fp_v is Transform3D else cam3d.global_transform
		_sim_cam_init_fov = cam3d.fov
		var params := _params()
		if params != null:
			var ff_v: Variant = params.call("getf", "cam.first_fov")
			if ff_v != null and float(ff_v) > 1.0:
				_sim_cam_init_fov = float(ff_v)
	else:
		_sim_cam_init_xf = cam3d.global_transform
		_sim_cam_init_fov = cam3d.fov
	_has_sim_cam_init = true


func _enter_melee_initial(now_tick: int) -> void:
	_setup_melee_orbit()
	_melee_cur_ang_off = 0.0
	_melee_cur_rad_mul = 1.24
	_melee_cur_fov = 66.0
	_melee_cur_height = 1.55 * U
	_melee_impact_ang_off = deg_to_rad(75.0)
	_melee_impact_rad_mul = 0.54
	_melee_impact_fov = 46.0
	_melee_impact_height = 0.94 * U
	var enemy_alive: bool = _any_wave_enemy_alive()
	if rewind_active and playback_start_tick < _kill_tick:
		# Late prediction (t+k): rewind from original slash start t in PRE_IMPACT!
		phase = &"PRE_IMPACT"
		cg_time_scale = MELEE_PRE_TS_START
	elif not enemy_alive or (now_tick >= _kill_tick and not _is_melee_swing_still_hitting()):
		_begin_melee_impact_shatter()
	else:
		phase = &"PRE_IMPACT"
		cg_time_scale = MELEE_PRE_TS_START


func _enter_parry_initial(now_tick: int) -> void:
	phase = &"PARRY_FRONT"
	cg_time_scale = 0.065
	_parry_cur_th = -deg_to_rad(32.0)
	_parry_cur_dist = 2.95 * U
	_parry_cur_fov = 64.0
	_parry_cur_height = 0.34 * U
	_setup_parry_orbit()
	var is_backtracked := (_causal_action_id != _trigger_action_id) and (_causal_record != null)
	if is_backtracked:
		var prig: Variant = _player.get("rig")
		if prig != null and is_instance_valid(prig):
			if prig.get("is_attacking") == true and prig.has_method("cancel_attack"):
				prig.call("cancel_attack")
			if prig.has_method("clear_blade_path"):
				prig.call("clear_blade_path")
		var tracked0: Variant = _find_tracked_projectile()
		var deflected_already := (_deflect_tick >= 0 and now_tick >= _deflect_tick) \
			or _is_tracked_projectile_reflected(tracked0)
		if deflected_already and not rewind_used_film:
			_causal_parry_pose_active = true
			_parry_front_dur = PARRY_FRONT_BACKTRACK_DUR
			_player.set("active_action_id", _causal_action_id)
			_player.set("active_action_kind", &"parry")
			_apply_causal_parry_visual_pose()
		else:
			_parry_front_dur = PARRY_FRONT_DUR
			if not rewind_used_film:
				_restore_parry_from_causal_record()
	else:
		_parry_front_dur = PARRY_FRONT_DUR


func _setup_action_rewind(now_tick: int) -> void:
	trigger_tick = now_tick
	rewind_ticks = 0
	rewind_active = false
	rewind_used_film = false
	_rewind_film_history = null
	_rewind_film_start_t = 0.0
	_rewind_film_end_t = 0.0
	_rewind_has_ppos = false
	_rewind_has_epos = false
	_rewind_start_pose = {}

	var c_tick := -1
	var cst_v: Variant = _pred.get("causal_start_tick", null)
	if cst_v != null and int(cst_v) >= 0:
		c_tick = int(cst_v)
	elif _causal_record != null:
		var rt_v: Variant = _causal_record.get("sim_tick") if _causal_record is Object else (_causal_record as Dictionary).get("sim_tick", null) if _causal_record is Dictionary else null
		if rt_v != null and int(rt_v) >= 0:
			c_tick = int(rt_v)
	if c_tick < 0:
		var ast_v: Variant = _pred.get("action_start_tick", null)
		if ast_v != null and int(ast_v) >= 0:
			c_tick = int(ast_v)
	if c_tick < 0:
		c_tick = now_tick

	var c_time := -1.0
	var ctm_v: Variant = _pred.get("causal_start_time_s", null)
	if ctm_v != null and float(ctm_v) >= 0.0:
		c_time = float(ctm_v)
	elif _causal_record != null:
		var rtm_v: Variant = _causal_record.get("sim_time_s") if _causal_record is Object else (_causal_record as Dictionary).get("sim_time_s", null) if _causal_record is Dictionary else null
		if rtm_v != null and float(rtm_v) >= 0.0:
			c_time = float(rtm_v)
	if c_time < 0.0:
		var atm_v: Variant = _pred.get("action_start_time_s", null)
		if atm_v != null and float(atm_v) >= 0.0:
			c_time = float(atm_v)
	if c_time < 0.0:
		c_time = _get_sim_time_s()

	causal_start_tick = c_tick
	causal_start_time_s = c_time
	var late := now_tick - c_tick
	if late <= 0 or late > MAX_REWIND_TICKS:
		playback_start_tick = now_tick
		_rewind_tick_f = float(now_tick)
		_rewind_end_tick = now_tick
		return

	playback_start_tick = c_tick
	rewind_ticks = late
	rewind_active = true
	_rewind_tick_f = float(c_tick)
	_rewind_end_tick = now_tick

	# 1. Preferred path: 60 Hz FilmHistory rewind playback (exact scene + skeleton + projectile recording)
	var sess := _session()
	if sess != null and is_instance_valid(sess):
		var film_v: Variant = sess.get("_film")
		if film_v != null and is_instance_valid(film_v) and film_v.get("active") != true:
			var fh_v: Variant = film_v.get("_history")
			if fh_v != null and fh_v.has_method("has_range") and fh_v.has_method("begin_playback"):
				var film_now_v: Variant = film_v.get("_time")
				var film_now := float(film_now_v) if film_now_v != null else float(fh_v.call("get_duration"))
				if fh_v.has_method("flush_sample"):
					fh_v.call("flush_sample", film_now)
				var f_end := float(fh_v.call("get_duration"))
				var rew_dur_s := maxf(float(rewind_ticks) * SIM_DT, maxf(_get_sim_time_s() - causal_start_time_s, 0.0))
				var f_start := maxf(0.0, f_end - rew_dur_s)
				var fh_playing := bool(fh_v.call("is_playing")) if fh_v.has_method("is_playing") else false
				if not fh_playing and bool(fh_v.call("has_range", f_start, f_end)):
					fh_v.call("begin_playback", self)
					_rewind_film_history = fh_v
					_rewind_film_start_t = f_start
					_rewind_film_end_t = f_end
					rewind_used_film = true
					fh_v.call("apply", f_start, false)
					if _level != null and is_instance_valid(_level) and _level.has_method("force_show_lower_body"):
						_level.call("force_show_lower_body")
					return

	# 2. Fallback path (headless / no active FilmHistory): interpolate from ActionRecord snapshot at t -> live pose at t+k
	var extracted := _extract_causal_data()
	var p_data: Dictionary = extracted["player"]
	var e_data: Dictionary = extracted["enemy"]
	_rewind_start_pose = extracted["pose_state"]
	var prig: Variant = _player.get("rig")
	if prig is Node3D and is_instance_valid(prig):
		_rewind_end_ppos = (prig as Node3D).global_position
		var sp_v: Variant = p_data.get("pos", null)
		if sp_v is Vector3:
			_rewind_start_ppos = sp_v as Vector3
			_rewind_has_ppos = true
	if is_instance_valid(_target_enemy):
		var erig: Variant = _target_enemy.get("rig")
		if erig is Node3D and is_instance_valid(erig):
			_rewind_end_epos = (erig as Node3D).global_position
			var se_v: Variant = e_data.get("pos", null)
			if se_v is Vector3:
				_rewind_start_epos = se_v as Vector3
				_rewind_has_epos = true
	_apply_rewind_visual(0.0)


func _apply_rewind_visual(u_rew: float) -> void:
	var u := clampf(u_rew, 0.0, 1.0)
	if rewind_used_film and _rewind_film_history != null:
		var ft := lerpf(_rewind_film_start_t, _rewind_film_end_t, u)
		_rewind_film_history.call("apply", ft, false)
		if camera != null and is_instance_valid(camera) and _rewind_film_history.has_method("apply_traffic_at_time"):
			_rewind_film_history.call("apply_traffic_at_time", ft, camera)
		if _level != null and is_instance_valid(_level) and _level.has_method("force_show_lower_body"):
			_level.call("force_show_lower_body")
		return

	_restore_curr_pose()
	if _rewind_has_ppos and _player != null and is_instance_valid(_player):
		var prig: Variant = _player.get("rig")
		if prig is Node3D and is_instance_valid(prig):
			(prig as Node3D).global_position = _rewind_start_ppos.lerp(_rewind_end_ppos, u)
			if branch == &"parry" and u < 0.8 and not _rewind_start_pose.is_empty():
				_apply_pose_state_to_rig(prig, _rewind_start_pose)
			if prig.has_method("sync_replay_pose"):
				prig.call("sync_replay_pose")
	if _rewind_has_epos and is_instance_valid(_target_enemy) and _target_enemy.get("alive") == true:
		var erig: Variant = _target_enemy.get("rig")
		if erig is Node3D and is_instance_valid(erig):
			(erig as Node3D).global_position = _rewind_start_epos.lerp(_rewind_end_epos, u)


func _finish_rewind(aborting: bool) -> void:
	if not rewind_active and _rewind_film_history == null:
		return
	rewind_active = false
	if _rewind_film_history != null:
		if _rewind_film_history.has_method("show_traffic_frame") and camera != null and is_instance_valid(camera):
			_rewind_film_history.call("show_traffic_frame", -1, camera)
		if _rewind_film_history.has_method("end_playback"):
			_rewind_film_history.call("end_playback")
		_rewind_film_history = null
	else:
		_restore_curr_pose()
	if not aborting:
		if _player != null and is_instance_valid(_player):
			var prig: Variant = _player.get("rig")
			if prig != null and is_instance_valid(prig) and prig.has_method("set_first_person_view"):
				prig.call("set_first_person_view", false)
			if _player.has_method("_sync_fp_shadows"):
				_player.call("_sync_fp_shadows")
		if _level != null and is_instance_valid(_level) and _level.has_method("force_show_lower_body"):
			_level.call("force_show_lower_body")
		_capture_visual_pose(0)
		_capture_visual_pose(1)


func _effective_playback_tick() -> float:
	if rewind_active:
		return _rewind_tick_f
	return float(_get_sim_tick()) + _last_alpha


func _get_sim_time_s() -> float:
	if _main != null and is_instance_valid(_main):
		var mst: Variant = _main.get("sim_time_s")
		if mst != null:
			return float(mst)
	return float(_get_sim_tick()) * SIM_DT


func _extract_causal_data() -> Dictionary:
	var p_data: Dictionary = {}
	var e_data: Dictionary = {}
	var pose_data: Dictionary = {}
	if _causal_record == null:
		return {"player": p_data, "enemy": e_data, "pose_state": pose_data}
	if _causal_record is Dictionary:
		var cr_d := _causal_record as Dictionary
		var snap_v: Variant = cr_d.get("snapshot", null)
		if snap_v is Dictionary:
			var pl_v: Variant = (snap_v as Dictionary).get("player", null)
			if pl_v is Dictionary:
				p_data = pl_v as Dictionary
			var te_v: Variant = (snap_v as Dictionary).get("target_enemy", null)
			if te_v is Dictionary:
				e_data = te_v as Dictionary
		elif snap_v is Object:
			var pl_v2: Variant = (snap_v as Object).get("player")
			if pl_v2 is Dictionary:
				p_data = pl_v2 as Dictionary
			var te_v2: Variant = (snap_v as Object).get("target_enemy")
			if te_v2 is Dictionary:
				e_data = te_v2 as Dictionary
		if p_data.is_empty():
			var pd: Variant = cr_d.get("player", cr_d)
			if pd is Dictionary:
				p_data = pd as Dictionary
		var ps_v: Variant = cr_d.get("pose_state", null)
		if ps_v is Dictionary:
			pose_data = ps_v as Dictionary
	elif _causal_record is Object:
		var cr_o := _causal_record as Object
		var snap_o: Variant = cr_o.get("snapshot")
		if snap_o is Object:
			var pl_o: Variant = (snap_o as Object).get("player")
			if pl_o is Dictionary:
				p_data = pl_o as Dictionary
			var te_o: Variant = (snap_o as Object).get("target_enemy")
			if te_o is Dictionary:
				e_data = te_o as Dictionary
		elif snap_o is Dictionary:
			var pl_o2: Variant = (snap_o as Dictionary).get("player", null)
			if pl_o2 is Dictionary:
				p_data = pl_o2 as Dictionary
			var te_o2: Variant = (snap_o as Dictionary).get("target_enemy", null)
			if te_o2 is Dictionary:
				e_data = te_o2 as Dictionary
		if p_data.is_empty():
			var pd2: Variant = cr_o.get("player")
			if pd2 is Dictionary:
				p_data = pd2 as Dictionary
		var ps_o: Variant = cr_o.get("pose_state")
		if ps_o is Dictionary:
			pose_data = ps_o as Dictionary
	return {"player": p_data, "enemy": e_data, "pose_state": pose_data}


func _restore_parry_from_causal_record() -> void:
	if _causal_record == null:
		return
	var extracted := _extract_causal_data()
	var p_data: Dictionary = extracted["player"]
	var pose_data: Dictionary = extracted["pose_state"]
	if p_data.is_empty() and pose_data.is_empty():
		return
	var w := 0.24
	var params := _params()
	if params != null and params.has_method("getf"):
		w = maxf(float(params.call("getf", "parry.window")), 0.08)
	var pt_v: Variant = p_data.get("parry_timer", w)
	var ptimer := maxf(float(pt_v) if pt_v != null else w, 0.08)
	_player.set("parry_timer", ptimer)
	_player.set("active_action_id", _causal_action_id)
	_player.set("active_action_kind", &"parry")
	var prig: Variant = _player.get("rig")
	if prig != null and is_instance_valid(prig):
		var want_guard := 1.0 if (pose_data.is_empty() or pose_data.get("guard_up", true) == true) else 0.85
		prig.set("guard", want_guard)
		if prig.has_method("advance"):
			prig.call("advance", 0.0)
		_apply_pose_state_to_rig(prig, pose_data)


func abort_and_restore() -> void:
	_restore_internal(true)


func _complete_cg() -> void:
	_restore_internal(false)


func _restore_internal(aborted: bool) -> void:
	var was_active := active or _has_saved_state
	_finish_rewind(true)
	active = false
	phase = &""
	branch = &""
	cg_time_scale = 1.0
	_causal_parry_pose_active = false
	_shatter_triggered = false
	_has_kill_car_local = false
	rewind_active = false
	rewind_used_film = false

	# Always restore Engine & AudioServer timescales cleanly
	Engine.time_scale = 1.0
	if not was_active:
		return
	if _has_saved_state:
		AudioServer.playback_speed_scale = _saved_audio_speed
	else:
		AudioServer.playback_speed_scale = 1.0

	var params := _params()
	if _has_saved_state and params != null and is_instance_valid(params):
		params.call("set_value", "rules.banner_time", _saved_banner_time)

	if _traffic_external_set and _traffic != null and is_instance_valid(_traffic) and _traffic.has_method("set_external_step"):
		_traffic.call("set_external_step", false)
	_traffic_external_set = false

	if camera != null and is_instance_valid(camera):
		camera.queue_free()
	camera = null

	if _prev_cam != null and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	_prev_cam = null

	var want_fp := true
	if params != null and is_instance_valid(params) and params.has_method("gets"):
		var cm_v: Variant = params.call("gets", "cam.mode")
		want_fp = (str(cm_v) if cm_v != null else "first") == "first"
	elif _has_saved_state:
		want_fp = _saved_cam_first_person

	if _player != null and is_instance_valid(_player):
		_player.set("input_locked", false)
		_player.set("cg_invuln", false)
		_player.set("det_mode", false)
		var prig: Variant = _player.get("rig")
		if prig != null and is_instance_valid(prig):
			if _player.get("parry_timer") == null or float(_player.get("parry_timer")) <= 0.0:
				prig.set("guard", 0.0)
			if prig.has_method("set_first_person_view"):
				prig.call("set_first_person_view", want_fp)
		if _player.has_method("_sync_fp_shadows"):
			_player.call("_sync_fp_shadows")

	if _game_cam != null and is_instance_valid(_game_cam):
		if _game_cam.has_method("set_first_person"):
			_game_cam.call("set_first_person", want_fp)
		var gcam: Variant = _game_cam.get("camera")
		if gcam is Camera3D and is_instance_valid(gcam):
			(gcam as Camera3D).make_current()
		if _game_cam.has_method("snap") and _level != null and is_instance_valid(_level):
			var ar: Variant = _level.get("arena")
			if ar is Dictionary:
				_game_cam.call("snap", ar)

	if _hud != null and is_instance_valid(_hud):
		var show_hud := _saved_hud_visible if _has_saved_state else true
		if _hud.has_method("set_hud_visible"):
			_hud.call("set_hud_visible", show_hud)
		elif _hud is CanvasLayer:
			(_hud as CanvasLayer).visible = show_hud

	if _main != null and is_instance_valid(_main):
		if _main.get("_cg_controller") == self and _main.has_method("set_cg_active"):
			_main.call("set_cg_active", false)

	var sess := _session()
	if sess != null and sess.has_method("unregister_wave_cg"):
		sess.call("unregister_wave_cg", self)

	_pose_valid = [false, false]
	_player_pose_xfs[0].clear()
	_player_pose_xfs[1].clear()
	_enemy_pose_xfs[0].clear()
	_enemy_pose_xfs[1].clear()
	_car_pose_xfs[0].clear()
	_car_pose_xfs[1].clear()
	_proj_pose_xfs[0].clear()
	_proj_pose_xfs[1].clear()
	_wave_enemies.clear()
	_extra_debris_tokens.clear()
	_has_sim_cam_init = false
	_has_saved_state = false
	if was_active:
		cg_finished.emit(aborted)


func step_and_render(delta: float, main_node: Node = null) -> void:
	if not active:
		return
	var m := main_node if main_node != null else _main
	var real_dt := clampf(delta / maxf(Engine.time_scale, 0.0001), 0.0, 0.05)
	_step_internal(real_dt, m)


func advance_frame(main_node: Node, real_dt: float) -> void:
	if not active:
		return
	var m := main_node if main_node != null else _main
	_step_internal(clampf(real_dt, 0.0, 0.05), m)


func _step_internal(real_dt: float, main_node: Node) -> void:
	if not active:
		return
	_main = main_node if main_node != null else _main
	_phase_t += real_dt
	_total_t += real_dt

	if branch == &"parry" and phase == &"PROJ_CHASE":
		proj_chase_wall_time += real_dt
		proj_chase_substage = 0 if _phase_t < _chase_dur_2a else 1
		if proj_chase_substage == 0:
			proj_chase_retreat_time += real_dt
		else:
			proj_chase_orbit_time += real_dt
	elif (branch == &"melee" and phase == &"SETTLE_RECOVERY") \
			or (branch == &"parry" and phase == &"PRE_IMPACT_SHATTER_SETTLE" and _shatter_substage >= 2):
		_settle_arc_t += real_dt

	_update_phase_timescale(real_dt)
	_apply_time_scales()

	# Rewind playback window [causal_start_tick .. trigger_tick]:
	# Play recorded FilmHistory (or ActionRecord pose interpolation) from action start t
	# BEFORE resuming live deterministic substeps at t+k.
	if rewind_active:
		var rew_rate := _rewind_playback_rate()
		_rewind_tick_f += real_dt * rew_rate * 60.0
		var span := maxf(float(_rewind_end_tick - playback_start_tick), 1.0)
		var u_rew := clampf((_rewind_tick_f - float(playback_start_tick)) / span, 0.0, 1.0)
		if _rewind_tick_f >= float(_rewind_end_tick):
			_finish_rewind(false)
			_last_alpha = 0.0
		else:
			_apply_rewind_visual(u_rew)
			_evaluate_realtime_transitions(real_dt)
			if not active:
				return
			if _level != null and is_instance_valid(_level) and _level.get("state") == "clear":
				_level.set("state_t", 0.0)
			_last_alpha = 0.0
			_update_camera(real_dt, 0.0)
			return

	# Restore true sim transforms before stepping deterministic substeps
	_restore_curr_pose()

	_sim_accum += real_dt * cg_time_scale
	var substeps := 0
	while _sim_accum >= SIM_DT and substeps < 6:
		# Protect PARRY_FRONT (post-deflection) and Stage 2A/2B of PROJ_CHASE from premature bullet impact
		# on close-range or late-rewound shots: hold final 2 ticks in bullet-time until orbit completes.
		var hold_parry_kill := branch == &"parry" and (
			(phase == &"PARRY_FRONT" and (_is_tracked_projectile_reflected(_find_tracked_projectile()) or (_deflect_tick >= 0 and _get_sim_tick() >= _deflect_tick)))
			or (phase == &"PROJ_CHASE" and _phase_t < _proj_chase_wall_dur * 0.94)
		)
		if hold_parry_kill:
			var near_kill := (_kill_tick > 0 and _get_sim_tick() >= _kill_tick - 5) \
				or (_estimate_projectile_eta() <= maxf(_proj_pre_impact_eta * 1.15, SIM_DT * 5.0))
			if near_kill:
				_sim_accum = minf(_sim_accum, SIM_DT * 0.92)
				break
		_capture_visual_pose(0)
		_sim_accum -= SIM_DT
		sync_sim_vision_camera()
		if _main != null and is_instance_valid(_main) and _main.has_method("step_cg_substep"):
			_main.call("step_cg_substep", SIM_DT)
		_capture_visual_pose(1)
		substeps += 1
		_evaluate_sim_transitions()
		if not active:
			return

	_evaluate_realtime_transitions(real_dt)
	if not active:
		return

	if _level != null and is_instance_valid(_level) and _level.get("state") == "clear":
		_level.set("state_t", 0.0)

	var alpha := clampf(_sim_accum / SIM_DT, 0.0, 1.0)
	_last_alpha = alpha
	_apply_visual_interp(alpha)
	_update_camera(real_dt, alpha)


func _rewind_playback_rate() -> float:
	if branch == &"parry":
		# Fit the [t .. t+k] rewind cleanly into the first ~65% of Stage 1 parry buildup
		var sim_span := float(maxi(rewind_ticks, 1)) * SIM_DT
		var target_wall := maxf(_parry_front_dur * 0.65, 0.24)
		return clampf(sim_span / target_wall, 0.16, 1.10)
	# Melee: follow 0.75x PRE_IMPACT timescale with a gentle floor so rewind never stalls
	return maxf(cg_time_scale, 0.35)


func _apply_time_scales() -> void:
	Engine.time_scale = maxf(cg_time_scale, 0.01)
	AudioServer.playback_speed_scale = clampf(lerpf(_saved_audio_speed, cg_time_scale, 0.35), 0.65, 1.2)


static func _quintic(u: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


static func _arc_ease(u: float) -> float:
	# Smooth curve with non-zero velocity at endpoints (0.5..1.44..0.5) so orbital motion NEVER stalls static
	var x := clampf(u, 0.0, 1.0)
	return lerpf(x, _quintic(x), 0.50)


func _melee_swing_progress() -> float:
	var cur_tick_f := _effective_playback_tick()
	var tick_u := clampf((cur_tick_f - float(_start_tick)) / maxf(_melee_swing_dur_ticks, 1.0), 0.0, 1.0)
	var expected_dur := maxf(_melee_swing_dur_ticks * SIM_DT / maxf(0.42 * CG_SPEED_SCALE, 0.20), 0.48)
	var time_u := clampf(_phase_t / expected_dur, 0.0, 1.0)
	return clampf(maxf(tick_u, time_u * 0.78), 0.0, 1.0)


func _update_phase_timescale(_real_dt: float) -> void:
	if branch == &"melee":
		match phase:
			&"PRE_IMPACT":
				# Overall 0.75x pacing: smooth C2 quintic deceleration through full swing right into hit point
				var u_sw := _quintic(_melee_swing_progress())
				cg_time_scale = lerpf(MELEE_PRE_TS_START, MELEE_PRE_TS_END, u_sw)
			&"IMPACT_SHATTER":
				if _phase_t < MELEE_HITSTOP_DUR:
					var u_h := _quintic(_phase_t / maxf(MELEE_HITSTOP_DUR, 0.01))
					cg_time_scale = lerpf(0.032 * CG_SPEED_SCALE, 0.048 * CG_SPEED_SCALE, u_h)
				else:
					var u_s := _quintic((_phase_t - MELEE_HITSTOP_DUR) / maxf(MELEE_SHATTER_TOTAL - MELEE_HITSTOP_DUR, 0.01))
					cg_time_scale = lerpf(0.048 * CG_SPEED_SCALE, 0.105 * CG_SPEED_SCALE, u_s)
			&"SETTLE_RECOVERY":
				if not _melee_ramping and _phase_t < SETTLE_RAMP_DUR:
					var u := _quintic(_phase_t / SETTLE_RAMP_DUR)
					cg_time_scale = lerpf(0.105 * CG_SPEED_SCALE, 1.0, u)
				else:
					_melee_ramping = true
					cg_time_scale = 1.0
	else:
		match phase:
			&"PARRY_FRONT":
				var u_f := clampf(_phase_t / maxf(_parry_front_dur, 0.01), 0.0, 1.0)
				var tracked_p: Variant = _find_tracked_projectile()
				var deflected := _is_tracked_projectile_reflected(tracked_p) or (_deflect_tick >= 0 and _get_sim_tick() >= _deflect_tick)
				if not deflected and not rewind_active:
					# Smoothly bring the incoming projectile onto Vesper's blade right around close-up peak (~u=0.50)
					var ticks_to_deflect := maxf(float(_deflect_tick - _get_sim_tick()), 1.0) if _deflect_tick > _get_sim_tick() else 3.0
					var sim_need := ticks_to_deflect * SIM_DT
					if u_f < 0.50:
						var wall_to_peak := maxf(_parry_front_dur * 0.50 - _phase_t, 0.06)
						cg_time_scale = clampf((sim_need / wall_to_peak) * 1.15, 0.045, 0.55)
					else:
						cg_time_scale = clampf(sim_need / 0.14, 0.12, 0.48)
				elif u_f < 0.52:
					cg_time_scale = lerpf(0.085 * CG_SPEED_SCALE, 0.038 * CG_SPEED_SCALE, _quintic(u_f / 0.52))
				else:
					cg_time_scale = lerpf(0.038 * CG_SPEED_SCALE, 0.12 * CG_SPEED_SCALE, _quintic((u_f - 0.52) / 0.48))
			&"PROJ_CHASE":
				# Distance-adaptive dynamic time scaling across Stage 2A (retreat) & Stage 2B (bullet-pivot orbit):
				# guarantees full wall-clock duration for both stages at close range (bullet-time) and smoothly
				# accelerates on long shots, decelerating smoothly via quintic before impact.
				var eta := _estimate_projectile_eta()
				var rem_sim := maxf(eta - _proj_pre_impact_eta, 0.0)
				var u_chase := clampf(_phase_t / maxf(_proj_chase_wall_dur, 0.20), 0.0, 1.0)
				var rem_wall := maxf(_proj_chase_wall_dur - _phase_t, 0.08)
				if _phase_t >= _proj_chase_wall_dur and rem_sim > 0.02:
					# Ultra-long shot still closing after planned orbit: cruise smoothly until arrival
					cg_time_scale = clampf(rem_sim / 0.35, 0.28, 1.60)
				else:
					var avg_need := rem_sim / rem_wall
					var cruise_ts := clampf(avg_need * 1.28, 0.035, 1.55)
					var entry_ts := 0.12 * CG_SPEED_SCALE # 0.09 (matches PARRY_FRONT exit)
					var exit_ts := 0.14 * CG_SPEED_SCALE  # 0.105 (matches Stage 3 pre-impact entry)
					var desired_ts := cruise_ts
					if u_chase < 0.22:
						desired_ts = lerpf(entry_ts, cruise_ts, _quintic(u_chase / 0.22))
					elif u_chase > 0.68:
						desired_ts = lerpf(cruise_ts, exit_ts, _quintic((u_chase - 0.68) / 0.32))
					# Bullet-time protection if projectile is already near hurtbox while still mid-orbit
					if (rem_sim <= SIM_DT * 4.5 or (_kill_tick > 0 and _get_sim_tick() >= _kill_tick - 5)) and u_chase < 0.94:
						desired_ts = minf(desired_ts, 0.022)
					cg_time_scale = clampf(desired_ts, 0.022, 1.60)
			&"PRE_IMPACT_SHATTER_SETTLE":
				match _shatter_substage:
					0:
						var u_pre := _quintic(clampf(_phase_t / maxf(PARRY_PRE_IMPACT_DUR, 0.05), 0.0, 1.0))
						var eta_pre := _estimate_projectile_eta()
						var base_pre := lerpf(0.14 * CG_SPEED_SCALE, 0.048 * CG_SPEED_SCALE, u_pre)
						if _is_parry_exact_contact_pending() and _get_sim_tick() >= _kill_tick - 1:
							# Exact-mesh contact in CG lands 1-4 ticks after outer-capsule _kill_tick;
							# keep a smooth readable slow-mo glide onto the true armor surface.
							cg_time_scale = lerpf(maxf(base_pre, 0.11), 0.16, _quintic(clampf((_phase_t - PARRY_PRE_IMPACT_DUR) / 0.35, 0.0, 1.0)))
						elif eta_pre < INF and eta_pre > SIM_DT * 1.5:
							var need_pre := clampf(eta_pre / maxf(PARRY_PRE_IMPACT_DUR - _phase_t, 0.08), 0.04, 0.28)
							cg_time_scale = lerpf(base_pre, need_pre, 0.45)
						else:
							cg_time_scale = base_pre
					1:
						if _phase_t < PARRY_SHATTER_HITSTOP_DUR:
							cg_time_scale = lerpf(0.032 * CG_SPEED_SCALE, 0.046 * CG_SPEED_SCALE, _quintic(_phase_t / maxf(PARRY_SHATTER_HITSTOP_DUR, 0.01)))
						else:
							var u_ps := _quintic((_phase_t - PARRY_SHATTER_HITSTOP_DUR) / maxf(PARRY_SHATTER_TOTAL - PARRY_SHATTER_HITSTOP_DUR, 0.01))
							cg_time_scale = lerpf(0.046 * CG_SPEED_SCALE, 0.105 * CG_SPEED_SCALE, u_ps)
					2:
						var u2 := _quintic(_phase_t / SETTLE_RAMP_DUR)
						cg_time_scale = lerpf(0.105 * CG_SPEED_SCALE, 1.0, u2)
					_:
						cg_time_scale = 1.0


func _parry_pre_impact_eta() -> float:
	return _proj_pre_impact_eta


func _evaluate_sim_transitions() -> void:
	var now_tick := _get_sim_tick()
	_refresh_active_target()
	var enemy_alive: bool = _any_wave_enemy_alive()
	if branch == &"melee":
		if phase == &"PRE_IMPACT":
			var melee_past_kill := now_tick >= _kill_tick and (not _is_melee_swing_still_hitting() or now_tick >= _kill_tick + 6)
			if not enemy_alive or melee_past_kill:
				_begin_melee_impact_shatter()
	else:
		if phase == &"PROJ_CHASE":
			var eta := _estimate_projectile_eta()
			var chase_done := _phase_t >= _proj_chase_wall_dur
			if not enemy_alive or (chase_done and (now_tick >= _kill_tick or eta <= _proj_pre_impact_eta * 1.35)):
				_begin_parry_pre_impact_shatter()
		elif phase == &"PRE_IMPACT_SHATTER_SETTLE" and _shatter_substage == 0:
			if not enemy_alive or (now_tick >= _kill_tick and not _is_parry_exact_contact_pending()):
				_enter_parry_shatter_substage_1()


func _evaluate_realtime_transitions(real_dt: float) -> void:
	_refresh_active_target()
	var enemy_alive: bool = _any_wave_enemy_alive()
	if branch == &"melee":
		match phase:
			&"PRE_IMPACT":
				if rewind_active:
					if _phase_t >= 2.8:
						_finish_rewind(false)
						_begin_melee_impact_shatter()
				else:
					var now_t := _get_sim_tick()
					var melee_past_kill := now_t >= _kill_tick and (not _is_melee_swing_still_hitting() or now_t >= _kill_tick + 6)
					if not enemy_alive or melee_past_kill or _phase_t >= 2.8:
						_begin_melee_impact_shatter()
			&"IMPACT_SHATTER":
				if _phase_t >= MELEE_SHATTER_TOTAL:
					phase = &"SETTLE_RECOVERY"
					_phase_t = 0.0
					_settle_arc_t = 0.0
					_elapsed_1x_s = 0.0
					_melee_ramping = false
			&"SETTLE_RECOVERY":
				if _phase_t >= SETTLE_RAMP_DUR:
					_elapsed_1x_s += real_dt
					if _check_debris_settled(_elapsed_1x_s):
						_complete_cg()
	else:
		match phase:
			&"PARRY_FRONT":
				var tracked: Variant = _find_tracked_projectile()
				var deflected := _is_tracked_projectile_reflected(tracked) or (_deflect_tick >= 0 and _get_sim_tick() >= _deflect_tick)
				var ready_for_chase := (_phase_t >= _parry_front_dur and not rewind_active and deflected) \
					or (_phase_t >= _parry_front_dur + 0.65)
				if ready_for_chase:
					if rewind_active:
						_finish_rewind(false)
					if _causal_parry_pose_active and _player != null and is_instance_valid(_player):
						var prig_p: Variant = _player.get("rig")
						if prig_p != null and is_instance_valid(prig_p) and (_player.get("parry_timer") == null or float(_player.get("parry_timer")) <= 0.0):
							prig_p.set("guard", 0.0)
					_causal_parry_pose_active = false
					_begin_parry_proj_chase(enemy_alive)
			&"PROJ_CHASE":
				var eta := _estimate_projectile_eta()
				var chase_done := _phase_t >= _proj_chase_wall_dur
				if not enemy_alive \
						or (chase_done and (_get_sim_tick() >= _kill_tick or eta <= _proj_pre_impact_eta * 1.35 or _phase_t >= _proj_chase_wall_dur + 0.25)) \
						or _phase_t >= 3.2:
					_begin_parry_pre_impact_shatter()
			&"PRE_IMPACT_SHATTER_SETTLE":
				match _shatter_substage:
					0:
						if not enemy_alive or (_get_sim_tick() >= _kill_tick and not _is_parry_exact_contact_pending()) or _phase_t >= 1.45:
							_enter_parry_shatter_substage_1()
					1:
						if _phase_t >= PARRY_SHATTER_TOTAL:
							_shatter_substage = 2
							_phase_t = 0.0
							_settle_arc_t = 0.0
							_elapsed_1x_s = 0.0
					2:
						if _phase_t >= SETTLE_RAMP_DUR:
							_shatter_substage = 3
							_phase_t = 0.0
					3:
						_elapsed_1x_s += real_dt
						if _check_debris_settled(_elapsed_1x_s):
							_complete_cg()


func _begin_parry_proj_chase(enemy_alive: bool) -> void:
	_stage2_entry_th = clampf(_parry_cur_th, deg_to_rad(8.0), deg_to_rad(26.0))
	_stage2_entry_dist = _parry_cur_dist
	_stage2_entry_fov = _parry_cur_fov
	_stage2_entry_height = _parry_cur_height
	phase = &"PROJ_CHASE"
	_phase_t = 0.0
	proj_chase_substage = 0
	proj_chase_wall_time = 0.0
	proj_chase_retreat_time = 0.0
	proj_chase_orbit_time = 0.0
	var tracked: Variant = _find_tracked_projectile()
	if _is_tracked_projectile_reflected(tracked):
		var it_d := tracked as Dictionary
		var pv: Vector3 = it_d.get("vel", Vector3.ZERO)
		if pv.length_squared() > 0.01:
			_proj_chase_dir = pv.normalized()
		var n3: Variant = it_d.get("node")
		_last_proj_pos = (n3 as Node3D).global_position if (n3 is Node3D and is_instance_valid(n3)) else it_d.get("pos", _player_center())
		_has_last_proj_pos = true
	else:
		var to_e := _enemy_center(_target_enemy) - _player_center()
		if to_e.length_squared() > 0.01:
			_proj_chase_dir = to_e.normalized()

	var raw_eta := _estimate_projectile_eta()
	_proj_chase_eta0 = clampf(raw_eta if raw_eta < INF else 0.45, 0.04, 3.0)
	_proj_pre_impact_eta = clampf(_proj_chase_eta0 * 0.14, 0.025, PARRY_PRE_IMPACT_ETA)
	_chase_dur_2a = clampf(PARRY_CHASE_2A_MIN_DUR + _proj_chase_eta0 * 0.22, PARRY_CHASE_2A_MIN_DUR, PARRY_CHASE_2A_MAX_DUR)
	_chase_dur_2b = clampf(PARRY_CHASE_2B_MIN_DUR + _proj_chase_eta0 * 0.22, PARRY_CHASE_2B_MIN_DUR, PARRY_CHASE_2B_MAX_DUR)
	_proj_chase_wall_dur = _chase_dur_2a + _chase_dur_2b

	# Only skip PROJ_CHASE if target is already dead; NEVER skip just because ETA is small!
	if not enemy_alive:
		_begin_parry_pre_impact_shatter()


func _begin_melee_impact_shatter() -> void:
	_melee_impact_ang_off = _melee_cur_ang_off
	_melee_impact_rad_mul = _melee_cur_rad_mul
	_melee_impact_fov = _melee_cur_fov
	_melee_impact_height = _melee_cur_height
	phase = &"IMPACT_SHATTER"
	_phase_t = 0.0
	cg_time_scale = 0.032 * CG_SPEED_SCALE
	_trigger_impact_shatter()


func _begin_parry_pre_impact_shatter() -> void:
	_stage3_entry_th = _parry_cur_th
	_stage3_entry_dist = _parry_cur_dist
	_stage3_entry_fov = _parry_cur_fov
	_stage3_entry_height = _parry_cur_height
	var up_ref := Vector3.UP
	if zero_g_mode and _game_cam != null and is_instance_valid(_game_cam):
		var zb: Variant = _game_cam.get("zero_g_basis")
		if zb is Basis:
			up_ref = (zb as Basis).y.normalized()
	var basis3 := _parry_flight_basis(_proj_chase_dir, up_ref)
	_stage3_frame_fwd = basis3["fwd"]
	_stage3_frame_side = basis3["side"]
	_stage3_frame_up = basis3["up"]
	_has_stage3_frame = true

	phase = &"PRE_IMPACT_SHATTER_SETTLE"
	_phase_t = 0.0
	var enemy_alive: bool = _any_wave_enemy_alive()
	if not enemy_alive or (_get_sim_tick() >= _kill_tick and not _is_parry_exact_contact_pending()):
		_enter_parry_shatter_substage_1()
	else:
		_shatter_substage = 0


func _is_parry_exact_contact_pending() -> bool:
	# During CG, projectiles.gd uses exact enemy mesh triangles rather than outer gameplay
	# capsules, so true surface impact can land 1-4 ticks after predicted outer-capsule _kill_tick.
	# Keep Stage 3 substage 0 open while the reflected projectile is still alive and closing!
	if not (is_instance_valid(_target_enemy) and _target_enemy.get("alive") == true):
		return false
	var it: Variant = _find_tracked_projectile()
	if not _is_tracked_projectile_reflected(it):
		return false
	var it_d := it as Dictionary
	var ppos: Vector3 = it_d.get("pos", Vector3.ZERO)
	var pvel: Vector3 = it_d.get("vel", Vector3.ZERO)
	var epos := _enemy_center(_target_enemy)
	var evel: Vector3 = _target_enemy.call("current_velocity") if _target_enemy.has_method("current_velocity") else Vector3.ZERO
	var rel_v := pvel - evel
	var to_e := epos - ppos
	return to_e.dot(rel_v) > 0.0 or to_e.length() < 2.2


func _enter_parry_shatter_substage_1() -> void:
	_stage3_impact_th = _parry_cur_th
	_stage3_impact_dist = _parry_cur_dist
	_stage3_impact_fov = _parry_cur_fov
	_stage3_impact_height = _parry_cur_height
	_trigger_impact_shatter()
	_shatter_substage = 1
	_phase_t = 0.0


func _trigger_impact_shatter() -> void:
	if _shatter_triggered:
		return
	_shatter_triggered = true
	_refresh_active_target()
	if is_instance_valid(_target_enemy):
		_kill_pos = _enemy_center(_target_enemy)
	if _target_car != null and is_instance_valid(_target_car) and _target_car is Node3D:
		var cxf: Transform3D = _target_car.curr_transform if "curr_transform" in _target_car else (_target_car as Node3D).global_transform
		_kill_car_local = cxf.affine_inverse() * _kill_pos
		_has_kill_car_local = true
	_settle_floor_y = _resolve_settle_floor_y()

	# Every enemy of this wave clear takes part: primary target + all other wave enemies.
	var finale_targets: Array = []
	if is_instance_valid(_target_enemy):
		finale_targets.append(_target_enemy)
	for we in _wave_enemies:
		if is_instance_valid(we) and not finale_targets.has(we):
			finale_targets.append(we)

	if _death_field != null and is_instance_valid(_death_field) and _death_field.has_method("register_finale_kill"):
		_extra_debris_tokens.clear()
		for ti in finale_targets.size():
			var tok := int(_death_field.call("register_finale_kill", finale_targets[ti], {
				"zero_g_mode": zero_g_mode,
				"target_car": _target_car,
				"settle_floor_y": _settle_floor_y,
				"splash_boost": 1.35,
			}))
			if ti == 0:
				_debris_token = tok
			else:
				_extra_debris_tokens.append(tok)

	for fe in finale_targets:
		if not is_instance_valid(fe) or fe.get("alive") != true:
			continue
		var fe_pos := _enemy_center(fe)
		if branch == &"melee" and fe.has_method("hurt_by_blade"):
			var travel := _kill_force if _kill_force.length_squared() > 0.001 else -_kill_normal
			fe.call("hurt_by_blade", 9999.0, _kill_normal, 0.0, travel, {
				"point": fe_pos,
				"blade_point": fe_pos,
			})
		elif fe.has_method("hurt"):
			fe.call("hurt", 9999.0, _kill_normal, 0.0)
		if is_instance_valid(fe) and fe.get("alive") == true and fe.has_method("die"):
			fe.call("die")

	var fx := _fx()
	if fx != null:
		if fx.has_method("spark"):
			fx.call("spark", _kill_pos, _kill_normal, 1.8)
		if fx.has_method("impact_ring"):
			fx.call("impact_ring", _kill_pos, 4.0, 1.8)
		if fx.has_method("screen_flash"):
			fx.call("screen_flash", 0.16, Color(0.75, 0.96, 1.0))
		if fx.has_method("shake"):
			fx.call("shake", 0.85)


func _check_debris_settled(elapsed_1x_s: float) -> bool:
	if _death_field != null and is_instance_valid(_death_field) and _death_field.has_method("are_debris_settled") and _debris_token > 0:
		var all_ok := bool(_death_field.call("are_debris_settled", _debris_token, elapsed_1x_s))
		for xt in _extra_debris_tokens:
			if not bool(_death_field.call("are_debris_settled", int(xt), elapsed_1x_s)):
				all_ok = false
		return all_ok
	if zero_g_mode:
		return elapsed_1x_s >= 1.2
	if _target_car != null and is_instance_valid(_target_car):
		return elapsed_1x_s >= 2.2
	return elapsed_1x_s >= 2.5


# =====================================================================
# Camera Solver (3rd-person framing + Anti-Clipping + Zero-G mode)
# =====================================================================

func _setup_cg_camera() -> void:
	if camera != null and is_instance_valid(camera):
		camera.queue_free()
	camera = Camera3D.new()
	camera.name = "WaveCGCam"
	camera.top_level = true
	var start_fov := 68.0
	if _prev_cam != null and is_instance_valid(_prev_cam):
		start_fov = _prev_cam.fov
		camera.near = _prev_cam.near
		camera.far = 28000.0 if zero_g_mode else maxf(_prev_cam.far, 500.0)
		camera.cull_mask = _prev_cam.cull_mask
		camera.environment = _prev_cam.environment
	else:
		camera.near = 0.06
		camera.far = 28000.0 if zero_g_mode else 500.0
		camera.cull_mask = 0xFFFFF & ~(1 << 1)
	camera.fov = clampf(start_fov - 6.0, 48.0, 72.0)
	add_child(camera)
	camera.current = true


func _setup_melee_orbit() -> void:
	var ppos := _player_center()
	var epos := _enemy_center(_target_enemy)
	var dist_pe := ppos.distance_to(epos)
	_orbit_radius = clampf(dist_pe * 0.72 + 2.4 * U, MELEE_RADIUS_MIN, MELEE_RADIUS_MAX)
	_cam_dist_smooth = _orbit_radius
	var flat_pe := Vector3(epos.x - ppos.x, 0.0, epos.z - ppos.z)
	var combat_ang := atan2(flat_pe.z, flat_pe.x) if flat_pe.length_squared() > 0.01 else 0.0
	# Choose orbit direction maximizing obstacle clearance along the close-up swing arc
	var clr_pos := _combined_clearance(epos, epos + Vector3(cos(combat_ang + PI - deg_to_rad(55.0)), 0.35, sin(combat_ang + PI - deg_to_rad(55.0))) * _orbit_radius)
	var clr_neg := _combined_clearance(epos, epos + Vector3(cos(combat_ang + PI + deg_to_rad(55.0)), 0.35, sin(combat_ang + PI + deg_to_rad(55.0))) * _orbit_radius)
	if clr_neg > clr_pos + 0.08:
		_orbit_dir = -1.0
	else:
		_orbit_dir = 1.0
	# Start on the REVERSE side of the orbit direction (side-rear flank, NEVER straight frontal)
	# so the full pre-swing windup and blade sweep play as the camera orbits in toward impact.
	_orbit_ang0 = combat_ang + PI - _orbit_dir * deg_to_rad(95.0)


func _setup_parry_orbit() -> void:
	var ppos := _player_center()
	var epos := _enemy_center(_target_enemy)
	var to_e := Vector3(epos.x - ppos.x, 0.0, epos.z - ppos.z)
	var dist_pe := ppos.distance_to(epos)
	_orbit_radius = clampf(dist_pe * 0.55 + 2.2 * U, MELEE_RADIUS_MIN, MELEE_RADIUS_MAX)
	_cam_dist_smooth = _orbit_radius
	var prig: Node3D = _player.get("rig") as Node3D
	var p_fwd := -prig.global_basis.z if (prig != null and is_instance_valid(prig)) else to_e
	var p_fwd_flat := Vector3(p_fwd.x, 0.0, p_fwd.z)
	if p_fwd_flat.length_squared() < 0.01:
		p_fwd_flat = to_e if to_e.length_squared() > 0.01 else Vector3.FORWARD
	p_fwd_flat = p_fwd_flat.normalized()
	var p_right := p_fwd_flat.cross(Vector3.UP).normalized()
	var clr_pos := _combined_clearance(ppos, ppos + (p_fwd_flat * 0.5 + p_right * 0.86) * (2.6 * U))
	var clr_neg := _combined_clearance(ppos, ppos + (p_fwd_flat * 0.5 - p_right * 0.86) * (2.6 * U))
	_orbit_dir = -1.0 if clr_neg > clr_pos + 0.08 else 1.0
	_orbit_ang0 = atan2(to_e.z, to_e.x) if to_e.length_squared() > 0.01 else 0.0


func _update_camera(real_dt: float, _alpha: float) -> void:
	if camera == null or not is_instance_valid(camera):
		return
	var desired := _desired_camera_pose()
	var pivot: Vector3 = desired["pivot"]
	var raw_eye: Vector3 = desired["eye"]
	var up_vec: Vector3 = desired["up"]
	var target_fov: float = float(desired.get("fov", 62.0))

	if not _cam_initialized:
		_cam_pivot_smooth = pivot
		_cam_dist_smooth = pivot.distance_to(raw_eye)
		var init_safe := _solve_anti_clip_eye(_cam_pivot_smooth, raw_eye, 0.0)
		_cam_eye_smooth = init_safe
		_cam_dist_smooth = _cam_pivot_smooth.distance_to(init_safe)
		_cam_fov_smooth = target_fov
		_cam_initialized = true
	else:
		# Lock pivot tightly during PROJ_CHASE so reflected projectile remains cleanly centered
		var pivot_rate := 55.0 if (branch == &"parry" and phase == &"PROJ_CHASE") else 18.0
		var eye_rate := 28.0 if (branch == &"parry" and phase == &"PROJ_CHASE") else 18.0
		var pk := 1.0 - exp(-pivot_rate * maxf(real_dt, 0.001))
		_cam_pivot_smooth = _cam_pivot_smooth.lerp(pivot, pk)
		var fk := 1.0 - exp(-10.0 * maxf(real_dt, 0.001))
		_cam_fov_smooth = lerpf(_cam_fov_smooth, target_fov, fk)

		var safe_eye := _solve_anti_clip_eye(_cam_pivot_smooth, raw_eye, real_dt)
		if real_dt > 0.0:
			var ek := 1.0 - exp(-eye_rate * real_dt)
			_cam_eye_smooth = _cam_eye_smooth.lerp(safe_eye, ek)
			_cam_eye_smooth = _enforce_hard_clearance(_cam_pivot_smooth, _cam_eye_smooth, safe_eye)
		else:
			_cam_eye_smooth = safe_eye

	if not _cam_initialized:
		camera.fov = target_fov
	else:
		camera.fov = _cam_fov_smooth
	camera.global_position = _cam_eye_smooth
	if _cam_eye_smooth.distance_squared_to(_cam_pivot_smooth) > 0.0025:
		var look_up := up_vec
		var dir := (_cam_pivot_smooth - _cam_eye_smooth).normalized()
		if absf(dir.dot(look_up)) > 0.985:
			look_up = Vector3.FORWARD if absf(dir.z) < 0.9 else Vector3.RIGHT
		camera.look_at(_cam_pivot_smooth, look_up)


func _parry_flight_basis(flight_dir: Vector3, up_ref: Vector3) -> Dictionary:
	var f_fwd := flight_dir.normalized() if flight_dir.length_squared() > 1e-6 else Vector3.FORWARD
	var f_side := f_fwd.cross(up_ref)
	if f_side.length_squared() < 1e-4:
		f_side = f_fwd.cross(Vector3.RIGHT)
	if f_side.length_squared() < 1e-4:
		f_side = f_fwd.cross(Vector3.FORWARD)
	f_side = f_side.normalized()
	var f_up := f_side.cross(f_fwd).normalized()
	return {"fwd": f_fwd, "side": f_side, "up": f_up}


func _desired_camera_pose() -> Dictionary:
	var p_center := _player_center()
	var e_center := _enemy_center(_target_enemy)
	if is_instance_valid(_target_enemy) and _target_enemy.get("alive") == true:
		_kill_pos = e_center
	elif _target_car != null and is_instance_valid(_target_car) and _target_car is Node3D and _has_kill_car_local:
		var cxf: Transform3D = _target_car.curr_transform if "curr_transform" in _target_car else (_target_car as Node3D).global_transform
		e_center = cxf * _kill_car_local
		_kill_pos = e_center
	else:
		e_center = _kill_pos

	var up_ref := Vector3.UP
	if zero_g_mode and _game_cam != null and is_instance_valid(_game_cam):
		var zb: Variant = _game_cam.get("zero_g_basis")
		if zb is Basis:
			up_ref = (zb as Basis).y.normalized()

	if branch == &"melee":
		# Continuous arc-orbit + time-driven zoom progression (NEVER static in any phase):
		# 1. PRE_IMPACT (full swing from t): start reverse-side flank (-95°), continuously arc & zoom IN to tightest close-up at hit.
		# 2. IMPACT_SHATTER: continue arc-orbit from exact handoff angle while pulling BACK to reveal shattering fragments.
		# 3. SETTLE_RECOVERY: ease wide while continuing gentle orbital arc until debris lands.
		var ang_off := 0.0
		var rad_mul := 1.0
		var fov := 62.0
		var pivot := e_center
		var height := 1.35 * U
		if phase == &"PRE_IMPACT":
			var u_lin := _melee_swing_progress()
			var u_arc := _arc_ease(u_lin)
			var u_zm := _quintic(u_lin)
			ang_off = lerpf(0.0, deg_to_rad(75.0), u_arc)
			rad_mul = lerpf(1.24, 0.54, u_zm)
			fov = lerpf(66.0, 46.0, u_zm)
			pivot = p_center.lerp(e_center, lerpf(0.45, 0.94, u_zm))
			height = lerpf(1.55, 0.94, u_zm) * U
		elif phase == &"IMPACT_SHATTER":
			var u_lin_sh := clampf(_phase_t / maxf(MELEE_SHATTER_TOTAL, 0.01), 0.0, 1.0)
			var u_arc_sh := _arc_ease(u_lin_sh)
			var u_zm_sh := _quintic(u_lin_sh)
			ang_off = lerpf(_melee_impact_ang_off, deg_to_rad(190.0), u_arc_sh)
			rad_mul = lerpf(_melee_impact_rad_mul, 1.32, u_zm_sh)
			fov = lerpf(_melee_impact_fov, 63.0, u_zm_sh)
			pivot = e_center
			height = lerpf(_melee_impact_height, 1.65 * U, u_zm_sh)
		else:
			var u_st := _quintic(clampf(_settle_arc_t / maxf(SETTLE_RAMP_DUR, 0.01), 0.0, 1.0))
			ang_off = deg_to_rad(190.0) + deg_to_rad(26.0) * u_st + deg_to_rad(15.0) * _settle_arc_t
			rad_mul = lerpf(1.32, 1.44, u_st)
			fov = lerpf(63.0, 65.0, u_st)
			pivot = e_center
			height = lerpf(1.65, 1.75, u_st) * U
		_melee_cur_ang_off = ang_off
		_melee_cur_rad_mul = rad_mul
		_melee_cur_fov = fov
		_melee_cur_height = height
		var ang := _orbit_ang0 + _orbit_dir * ang_off
		var radius := _orbit_radius * rad_mul
		var off := Vector3(cos(ang) * radius, height, sin(ang) * radius)
		if zero_g_mode:
			var zb2 := Basis(up_ref.cross(Vector3.FORWARD).normalized() if absf(up_ref.y) < 0.9 else Vector3.RIGHT, up_ref, Vector3.FORWARD).orthonormalized()
			if _game_cam != null and is_instance_valid(_game_cam) and _game_cam.get("zero_g_basis") is Basis:
				zb2 = (_game_cam.get("zero_g_basis") as Basis).orthonormalized()
			off = zb2.x * (cos(ang) * radius) + zb2.z * (sin(ang) * radius) + zb2.y * height
		return {"pivot": pivot, "eye": pivot + off, "up": up_ref, "fov": fov}

	# Branch 2: Complete Multi-Stage Parry / Reflected-Projectile Choreography
	# Single continuous angular parameter `th` in flight frame (f_fwd = Player->Enemy, f_side, f_up):
	#   th =   0° -> camera on ENEMY side looking back toward PLAYER
	#   th = +90° -> camera broadside perpendicular to bullet
	#   th = +180° -> camera on PLAYER side looking forward toward ENEMY
	# Every stage moves monotonically in +_orbit_dir with continuous arc & smooth zoom (zero static shots!).
	var prig: Node3D = _player.get("rig") as Node3D
	var p_fwd := -prig.global_basis.z.normalized() if prig != null and is_instance_valid(prig) else Vector3.FORWARD
	var p_up := prig.global_basis.y.normalized() if prig != null and is_instance_valid(prig) else Vector3.UP

	var tracked_it: Variant = _find_tracked_projectile()
	var is_refl := _is_tracked_projectile_reflected(tracked_it)
	var proj_dir := (e_center - p_center).normalized()
	if proj_dir.length_squared() < 0.01:
		proj_dir = p_fwd
	var proj_pos := _last_proj_pos if _has_last_proj_pos else (p_center + proj_dir * (0.6 * U))
	if tracked_it is Dictionary:
		var it_d: Dictionary = tracked_it as Dictionary
		var n3: Variant = it_d.get("node")
		var live_p: Vector3
		if n3 is Node3D and is_instance_valid(n3):
			live_p = (n3 as Node3D).global_position
		else:
			var p0_it: Vector3 = it_d.get("prev", it_d.get("pos", proj_pos))
			var p1_it: Vector3 = it_d.get("pos", p0_it)
			live_p = p0_it.lerp(p1_it, _last_alpha)
		if is_refl:
			proj_pos = live_p
			_last_proj_pos = live_p
			_has_last_proj_pos = true
			var pv: Vector3 = it_d.get("vel", Vector3.ZERO)
			if pv.length_squared() > 0.01:
				proj_dir = pv.normalized()
				_proj_chase_dir = proj_dir
		elif not _has_last_proj_pos:
			# Incoming bullet before deflection: keep proj_dir pointing Player->Enemy (NEVER reversed!)
			proj_pos = live_p
	elif _proj_chase_dir.length_squared() > 0.01:
		proj_dir = _proj_chase_dir
		if phase == &"PRE_IMPACT_SHATTER_SETTLE" and not _has_last_proj_pos:
			proj_pos = e_center

	var fb := _parry_flight_basis(proj_dir, up_ref)
	var f_fwd: Vector3 = fb["fwd"]
	var f_side: Vector3 = fb["side"]
	var f_up: Vector3 = fb["up"]
	var cam_up := f_up if zero_g_mode else Vector3.UP

	# Stage 1: PARRY_FRONT — Start ~32° opposite _orbit_dir on enemy side facing player,
	# continuously arc-orbit while zooming in to deflection close-up, then align onto outgoing bullet!
	if phase == &"PARRY_FRONT":
		var u_lin := clampf(_phase_t / maxf(_parry_front_dur, 0.01), 0.0, 1.0)
		var extra_f := maxf(_phase_t - _parry_front_dur, 0.0)
		var th := lerpf(-deg_to_rad(32.0), deg_to_rad(14.0), _arc_ease(u_lin)) + minf(extra_f * deg_to_rad(14.0), deg_to_rad(10.0))
		var dist := lerpf(2.95 * U, 1.48 * U, _quintic(minf(u_lin / 0.52, 1.0))) if u_lin < 0.52 \
			else lerpf(1.48 * U, 2.05 * U, _quintic((u_lin - 0.52) / 0.48))
		var fov := lerpf(64.0, 45.0, _quintic(minf(u_lin / 0.52, 1.0))) if u_lin < 0.52 \
			else lerpf(45.0, 52.0, _quintic((u_lin - 0.52) / 0.48))
		var height := lerpf(0.32 * U, 0.34 * U, u_lin)
		var u_piv := _quintic(clampf((u_lin - 0.55) / 0.45, 0.0, 1.0)) if is_refl else 0.0
		var pivot := (p_center + (p_up if zero_g_mode else Vector3.UP) * (0.22 * U)).lerp(proj_pos, u_piv)
		var orbit_vec := (f_fwd * cos(th) + f_side * (_orbit_dir * sin(th))).normalized()
		_parry_cur_th = th
		_parry_cur_dist = dist
		_parry_cur_fov = fov
		_parry_cur_height = height
		return {"pivot": pivot, "eye": pivot + orbit_vec * dist + cam_up * height, "up": cam_up, "fov": fov}

	# Stage 2: PROJ_CHASE — Stage 2A (Enemy-side retreat facing player + bullet) ->
	# Stage 2B (Orbit around LIVE BULLET PIVOT ~130-150° to player-side facing enemy!)
	if phase == &"PROJ_CHASE":
		var dist_pe := p_center.distance_to(e_center)
		var retreat_max := clampf(minf(2.95 * U, maxf(1.85 * U, dist_pe * 0.68)), 1.85 * U, 2.95 * U)
		var th := deg_to_rad(14.0)
		var dist := 2.05 * U
		var fov := 52.0
		var height := 0.34 * U
		var pivot := proj_pos
		if _phase_t < _chase_dur_2a:
			# Stage 2A: Ahead of bullet on ENEMY SIDE looking back toward PLAYER + bullet,
			# retreating backward along a continuous arc while widening FOV slightly.
			var u_2a := clampf(_phase_t / maxf(_chase_dur_2a, 0.01), 0.0, 1.0)
			th = lerpf(_stage2_entry_th, deg_to_rad(38.0), _arc_ease(u_2a))
			dist = lerpf(_stage2_entry_dist, retreat_max, _quintic(u_2a))
			fov = lerpf(_stage2_entry_fov, 60.0, _quintic(u_2a))
			height = lerpf(_stage2_entry_height, 0.50 * U, _quintic(u_2a))
			pivot = proj_pos
		else:
			# Stage 2B: Using the LIVE BULLET as orbit pivot center, sweep smoothly around the bullet
			# from enemy-side (+38°) through broadside (+90°) to player-side (+168°) facing the enemy!
			var t_2b := _phase_t - _chase_dur_2a
			var u_2b := clampf(t_2b / maxf(_chase_dur_2b, 0.01), 0.0, 1.0)
			var extra_2b := maxf(t_2b - _chase_dur_2b, 0.0)
			th = lerpf(deg_to_rad(38.0), deg_to_rad(168.0), _arc_ease(u_2b)) + minf(extra_2b * deg_to_rad(16.0), deg_to_rad(12.0))
			dist = lerpf(retreat_max, 2.30 * U, _quintic(u_2b))
			fov = lerpf(60.0, 49.0, _quintic(u_2b))
			height = lerpf(0.50 * U, 0.78 * U, _quintic(u_2b))
			if u_2b <= 0.78:
				pivot = proj_pos
			else:
				var u_pblend := _quintic((u_2b - 0.78) / 0.22)
				pivot = proj_pos.lerp(e_center, u_pblend * 0.75)
		var orbit_vec2 := (f_fwd * cos(th) + f_side * (_orbit_dir * sin(th))).normalized()
		_parry_cur_th = th
		_parry_cur_dist = dist
		_parry_cur_fov = fov
		_parry_cur_height = height
		return {"pivot": pivot, "eye": pivot + orbit_vec2 * dist + cam_up * height, "up": cam_up, "fov": fov}

	# Stage 3: PRE_IMPACT_SHATTER_SETTLE — Player-side enemy impact close-up -> shatter pull-back -> continuous arc settle!
	var s_fwd := _stage3_frame_fwd if _has_stage3_frame else f_fwd
	var s_side := _stage3_frame_side if _has_stage3_frame else f_side
	var s_up := _stage3_frame_up if _has_stage3_frame else f_up
	var s_cam_up := s_up if zero_g_mode else Vector3.UP
	var impact_rad := clampf(_orbit_radius * 0.54, 1.95 * U, 2.95 * U)
	var wide_rad := clampf(_orbit_radius * 1.28, MELEE_RADIUS_MIN, MELEE_RADIUS_MAX)
	var th_s := _stage3_entry_th
	var rad_s := _stage3_entry_dist
	var fov_s := _stage3_entry_fov
	var h_s := _stage3_entry_height
	var piv_s := e_center
	if _shatter_substage == 0:
		var u0_lin := clampf(_phase_t / maxf(PARRY_PRE_IMPACT_DUR, 0.05), 0.0, 1.0)
		var extra0 := maxf(_phase_t - PARRY_PRE_IMPACT_DUR, 0.0)
		th_s = lerpf(_stage3_entry_th, deg_to_rad(196.0), _arc_ease(u0_lin)) + minf(extra0 * deg_to_rad(18.0), deg_to_rad(14.0))
		rad_s = lerpf(_stage3_entry_dist, impact_rad, _quintic(u0_lin))
		fov_s = lerpf(_stage3_entry_fov, 44.0, _quintic(u0_lin))
		h_s = lerpf(_stage3_entry_height, 0.96 * U, _quintic(u0_lin))
		piv_s = proj_pos.lerp(e_center, lerpf(0.75, 1.0, _quintic(u0_lin))) if _has_last_proj_pos else e_center
	elif _shatter_substage == 1:
		var u1_lin := clampf(_phase_t / maxf(PARRY_SHATTER_TOTAL, 0.05), 0.0, 1.0)
		th_s = lerpf(_stage3_impact_th, _stage3_impact_th + deg_to_rad(100.0), _arc_ease(u1_lin))
		rad_s = lerpf(_stage3_impact_dist, wide_rad, _quintic(u1_lin))
		fov_s = lerpf(_stage3_impact_fov, 62.0, _quintic(u1_lin))
		h_s = lerpf(_stage3_impact_height, 1.62 * U, _quintic(u1_lin))
		piv_s = e_center
	else:
		# Continuous non-static settle arc across Substage 2 (ramp) and Substage 3 (debris settle)
		var u2_zm := _quintic(clampf(_settle_arc_t / maxf(SETTLE_RAMP_DUR, 0.05), 0.0, 1.0))
		var sh_end_th := _stage3_impact_th + deg_to_rad(100.0)
		th_s = sh_end_th + deg_to_rad(24.0) * u2_zm + deg_to_rad(14.0) * _settle_arc_t
		rad_s = clampf(lerpf(wide_rad, _orbit_radius * 1.40, u2_zm), MELEE_RADIUS_MIN, MELEE_RADIUS_MAX + 0.8 * U)
		fov_s = lerpf(62.0, 65.0, u2_zm)
		h_s = lerpf(1.62 * U, 1.72 * U, u2_zm)
		piv_s = e_center
	_parry_cur_th = th_s
	_parry_cur_dist = rad_s
	_parry_cur_fov = fov_s
	_parry_cur_height = h_s
	var orbit_s := (s_fwd * cos(th_s) + s_side * (_orbit_dir * sin(th_s))).normalized()
	return {"pivot": piv_s, "eye": piv_s + orbit_s * rad_s + s_cam_up * h_s, "up": s_cam_up, "fov": fov_s}


func _solve_anti_clip_eye(pivot: Vector3, desired_eye: Vector3, real_dt: float) -> Vector3:
	var vec := desired_eye - pivot
	var raw_dist := vec.length()
	if raw_dist < 0.05:
		return _enforce_hard_clearance(pivot, desired_eye, desired_eye)
	var dir := vec / raw_dist
	var f := _combined_clearance(pivot, desired_eye)
	var enemy_piv := _enemy_center(_target_enemy)
	var check_enemy_piv := is_instance_valid(_target_enemy) and enemy_piv.distance_squared_to(pivot) > 0.04 and phase != &"PARRY_FRONT"

	# When obstructed or compressed, search nearby clear azimuths/elevations smoothly
	var compressed := (f < 0.95) or ((raw_dist * f - CAM_PULL_MARGIN) < minf(CAM_MIN_DIST, raw_dist) * 0.78)
	if compressed:
		var up_ax := Vector3.UP
		var right_ax := dir.cross(up_ax)
		if right_ax.length_squared() < 1e-4:
			right_ax = dir.cross(Vector3.FORWARD)
		right_ax = right_ax.normalized()

		var sgn := float(_az_bias_sign)
		var az_cands: Array = [
			0.0, 0.44 * sgn, -0.44 * sgn, 0.88 * sgn, -0.88 * sgn,
			1.38 * sgn, -1.38 * sgn, 1.92 * sgn, -1.92 * sgn, 2.48 * sgn, -2.48 * sgn, PI
		]
		var el_cands: Array = [0.0, -0.38, -0.76, 0.36, 0.72] if zero_g_mode else [0.0, 0.30, 0.60, -0.18]

		var best_az := 0.0
		var best_el := 0.0
		var best_score := -1e9
		var best_clr := f
		for el_v in el_cands:
			var el := float(el_v)
			for az_v in az_cands:
				var az := float(az_v)
				var c_dir := dir.rotated(up_ax, az)
				if absf(el) > 0.01:
					var c_right := c_dir.cross(up_ax)
					if c_right.length_squared() < 1e-4:
						c_right = right_ax
					else:
						c_right = c_right.normalized()
					c_dir = c_dir.rotated(c_right, el)
				c_dir = c_dir.normalized()
				var c_eye := pivot + c_dir * raw_dist
				if not zero_g_mode:
					var fl_y := _local_floor_y_at(c_eye)
					if c_eye.y < fl_y + CAM_FLOOR_CLEAR:
						continue
				var c_clr := _combined_clearance(pivot, c_eye)
				var ep_clr := 1.0
				if check_enemy_piv and c_clr > 0.5:
					ep_clr = _probe_ray_clearance(enemy_piv, pivot + c_dir * (raw_dist * c_clr * 0.92))
				var total_clr := minf(c_clr, ep_clr)
				var ang_pen := 0.09 * absf(az) + 0.14 * absf(el)
				var cont_pen := 0.04 * absf(wrapf(az - _az_bias, -PI, PI))
				var sc := total_clr * 2.2 - ang_pen - cont_pen
				if sc > best_score:
					best_score = sc
					best_az = az
					best_el = el
					best_clr = total_clr

		if best_az > 0.05:
			_az_bias_sign = 1
		elif best_az < -0.05:
			_az_bias_sign = -1

		if real_dt > 0.0:
			var rate := 16.0 if f < 0.45 and best_clr >= 0.85 else 7.5
			var k := 1.0 - exp(-rate * real_dt)
			_az_bias = lerpf(_az_bias, best_az, k)
			_el_bias = lerpf(_el_bias, best_el, k)
		else:
			_az_bias = best_az
			_el_bias = best_el
	else:
		if real_dt > 0.0:
			var k_rel := 1.0 - exp(-3.2 * real_dt)
			_az_bias = lerpf(_az_bias, 0.0, k_rel)
			_el_bias = lerpf(_el_bias, 0.0, k_rel)
		else:
			_az_bias = 0.0
			_el_bias = 0.0

	if absf(_az_bias) > 0.005 or absf(_el_bias) > 0.005:
		var b_dir := dir.rotated(Vector3.UP, _az_bias)
		if absf(_el_bias) > 0.005:
			var b_right := b_dir.cross(Vector3.UP)
			if b_right.length_squared() >= 1e-4:
				b_dir = b_dir.rotated(b_right.normalized(), _el_bias)
		b_dir = b_dir.normalized()
		var b_eye := pivot + b_dir * raw_dist
		var f_biased := _combined_clearance(pivot, b_eye)
		if f_biased >= f - 0.02 or f < 0.92:
			dir = b_dir
			desired_eye = b_eye
			f = f_biased

	# Obstacle clearance STRICTLY takes precedence over CAM_MIN_DIST
	var target_dist := raw_dist
	if f < 0.999:
		var clear_dist := raw_dist * f - CAM_PULL_MARGIN
		if clear_dist < CAM_PERSONAL_MIN:
			clear_dist = maxf(0.04, raw_dist * f * 0.72)
		target_dist = clampf(clear_dist, 0.04, maxf(0.04, raw_dist * f - 0.06))
		if real_dt > 0.0:
			_cam_dist_smooth = lerpf(_cam_dist_smooth, target_dist, 1.0 - exp(-24.0 * real_dt))
			_cam_dist_smooth = minf(_cam_dist_smooth, maxf(0.04, raw_dist * f - minf(0.14 * U, raw_dist * f * 0.25)))
		else:
			_cam_dist_smooth = target_dist
	else:
		if real_dt > 0.0:
			_cam_dist_smooth = lerpf(_cam_dist_smooth, raw_dist, 1.0 - exp(-7.0 * real_dt))
		else:
			_cam_dist_smooth = raw_dist

	var eye := pivot + dir * _cam_dist_smooth

	# Floor/deck clamp (ONLY when zero_g_mode == false; skipped completely in space_hull zero-G!)
	if not zero_g_mode:
		var floor_y := _local_floor_y_at(eye)
		eye.y = maxf(eye.y, floor_y + CAM_FLOOR_CLEAR)

	return _enforce_hard_clearance(pivot, eye, pivot + dir * minf(_cam_dist_smooth, maxf(0.04, raw_dist * f * 0.85)))


func _enforce_hard_clearance(pivot: Vector3, eye: Vector3, fallback_eye: Vector3) -> Vector3:
	var out := eye
	# 1. Re-check combined segment clearance (handles post-floor-clamp or lerp overshoot)
	var f_post := _combined_clearance(pivot, out)
	if f_post < 0.995:
		out = pivot.lerp(out, maxf(0.02, f_post - 0.06))

	# 2. Ensure eye does not intersect WORLD_LAYER collider shape
	if _level != null and is_instance_valid(_level) and _level is Node3D:
		var w3d := (_level as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var space := w3d.direct_space_state
			if _overlap_sphere == null:
				_overlap_sphere = SphereShape3D.new()
				_overlap_sphere.radius = 0.20
			var sq := PhysicsShapeQueryParameters3D.new()
			sq.shape = _overlap_sphere
			sq.collision_mask = WORLD_LAYER
			sq.transform = Transform3D(Basis.IDENTITY, out)
			if not space.intersect_shape(sq, 2).is_empty():
				var resolved := false
				for step in [0.85, 0.70, 0.55, 0.40, 0.25, 0.12]:
					var cand := pivot.lerp(out, step)
					sq.transform = Transform3D(Basis.IDENTITY, cand)
					if space.intersect_shape(sq, 2).is_empty() and _probe_ray_clearance(pivot, cand) >= 0.99:
						out = cand
						resolved = true
						break
				if not resolved:
					var rest := space.get_rest_info(sq)
					if not rest.is_empty() and rest.get("normal") is Vector3:
						var push_cand := out + (rest["normal"] as Vector3) * 0.28
						sq.transform = Transform3D(Basis.IDENTITY, push_cand)
						if space.intersect_shape(sq, 2).is_empty():
							out = push_cand
							resolved = true
				if not resolved:
					sq.transform = Transform3D(Basis.IDENTITY, fallback_eye)
					if space.intersect_shape(sq, 2).is_empty():
						out = fallback_eye

	# 3. Ensure eye does not clip inside space_hull double-wedge hull / hull_boxes
	if _level != null and is_instance_valid(_level):
		var arena_v: Variant = _level.get("arena")
		if arena_v is Dictionary:
			var arena := arena_v as Dictionary
			if arena.has("hull_boxes") or zero_g_mode:
				var sa := _get_space_arena()
				if sa != null and sa.has_method("resolve_hull_collision"):
					var hull_boxes: Array = arena.get("hull_boxes", []) if arena.get("hull_boxes") is Array else []
					var hull_r := maxf(CAM_CLEAR_RADIUS, 0.27 * U)
					var hres_v: Variant = sa.call("resolve_hull_collision", out, hull_r, hull_boxes)
					if hres_v is Dictionary and (hres_v as Dictionary).get("hit", false) == true:
						var pulled := false
						for step in [0.85, 0.70, 0.55, 0.40, 0.25]:
							var cand2 := pivot.lerp(out, step)
							var hr2: Variant = sa.call("resolve_hull_collision", cand2, hull_r, hull_boxes)
							if hr2 is Dictionary and (hr2 as Dictionary).get("hit", false) != true:
								out = cand2
								pulled = true
								break
						if not pulled and (hres_v as Dictionary).get("pos") is Vector3:
							out = (hres_v as Dictionary)["pos"] as Vector3

	# 4. Also verify ray from enemy center (post-front) or player center (PARRY_FRONT) isn't blocked by wall
	if phase == &"PARRY_FRONT":
		var pc := _player_center()
		if pc.distance_squared_to(out) > 0.04:
			var r_p := _probe_ray_clearance(pc, out)
			if r_p < 0.995:
				out = pc.lerp(out, maxf(0.05, r_p - 0.06))
	elif is_instance_valid(_target_enemy):
		var ec := _enemy_center(_target_enemy)
		if ec.distance_squared_to(out) > 0.04:
			var r_e := _probe_ray_clearance(ec, out)
			if r_e < 0.995:
				out = ec.lerp(out, maxf(0.05, r_e - 0.06))

	return out


func _get_space_arena() -> Script:
	if _space_arena_checked:
		return _space_arena_script
	_space_arena_checked = true
	for p in [
		"res://runtime/levels/space_hull/arena/space_hull_arena.gd",
		"res://content/levels/space_hull/src/arena/space_hull_arena.gd",
	]:
		if ResourceLoader.exists(p):
			var res := ResourceLoader.load(p)
			if res is Script:
				_space_arena_script = res as Script
				break
	return _space_arena_script


func _hull_clearance(from: Vector3, to: Vector3, arena: Dictionary) -> float:
	if not arena.has("hull_boxes") and not zero_g_mode:
		return 1.0
	var sa := _get_space_arena()
	if sa == null or not sa.has_method("resolve_hull_collision"):
		return 1.0
	var hull_boxes: Array = arena.get("hull_boxes", []) if arena.get("hull_boxes") is Array else []
	var hull_r := maxf(CAM_CLEAR_RADIUS, 0.27 * U)
	var r0_v: Variant = sa.call("resolve_hull_collision", from, hull_r, hull_boxes)
	if r0_v is Dictionary and (r0_v as Dictionary).get("hit", false) == true:
		return 0.0

	var last_clear := 0.0
	var first_hit := 2.0
	for box_v in hull_boxes:
		if box_v is AABB:
			var eb := (box_v as AABB).grow(hull_r)
			var isec: Variant = eb.intersects_segment(from, to)
			if isec is Vector3:
				var seg_len := from.distance_to(to)
				if seg_len > 1e-4:
					first_hit = minf(first_hit, clampf(from.distance_to(isec as Vector3) / seg_len, 0.0, 1.0))

	const STEPS := 12
	for i in range(1, STEPS + 1):
		var u := float(i) / float(STEPS)
		if u >= first_hit:
			break
		var pt := from.lerp(to, u)
		var res_v: Variant = sa.call("resolve_hull_collision", pt, hull_r, hull_boxes)
		if res_v is Dictionary and (res_v as Dictionary).get("hit", false) == true:
			first_hit = u
			break
		last_clear = u

	if first_hit > 1.0:
		return 1.0
	var lo := last_clear
	var hi := first_hit
	for _i in 7:
		var mid := (lo + hi) * 0.5
		var res_m: Variant = sa.call("resolve_hull_collision", from.lerp(to, mid), hull_r, hull_boxes)
		if res_m is Dictionary and (res_m as Dictionary).get("hit", false) == true:
			hi = mid
		else:
			lo = mid
	return clampf(lo, 0.0, 1.0)


func _combined_clearance(pivot: Vector3, desired_eye: Vector3) -> float:
	var f := _probe_ray_clearance(pivot, desired_eye)
	# 4-point perimeter + sphere check (radius = 0.28 m)
	var vec := desired_eye - pivot
	var dist := vec.length()
	if dist > 0.05:
		var fwd := vec / dist
		var right := fwd.cross(Vector3.UP)
		if right.length_squared() < 1e-4:
			right = fwd.cross(Vector3.RIGHT)
		right = right.normalized()
		var up := right.cross(fwd).normalized()
		for off_v in [right * CAM_CLEAR_RADIUS, -right * CAM_CLEAR_RADIUS, up * CAM_CLEAR_RADIUS, -up * CAM_CLEAR_RADIUS]:
			f = minf(f, _probe_ray_clearance(pivot + off_v * 0.35, desired_eye + off_v))
		f = minf(f, _probe_sphere_clearance(pivot, desired_eye))

	# level.melee_clear check (covers analytical nav/arena obstacles without PhysicsBody3D)
	if _level != null and is_instance_valid(_level) and _level.has_method("melee_clear"):
		var test_end := pivot.lerp(desired_eye, f)
		if _level.call("melee_clear", pivot, test_end) != true:
			var lo := 0.0
			var hi := f
			for _i in 6:
				var mid := (lo + hi) * 0.5
				if _level.call("melee_clear", pivot, pivot.lerp(desired_eye, mid)) == true:
					lo = mid
				else:
					hi = mid
			f = minf(f, lo)

	# Analytical arena walls/cover & space_hull double-wedge + hull_boxes fallback
	if _level != null and is_instance_valid(_level):
		var arena_v: Variant = _level.get("arena")
		if arena_v is Dictionary:
			var ar := arena_v as Dictionary
			f = minf(f, _arena_analytical_clearance(pivot, desired_eye, ar))
			f = minf(f, _hull_clearance(pivot, desired_eye, ar))

	return clampf(f, 0.0, 1.0)


func _probe_ray_clearance(from: Vector3, to: Vector3) -> float:
	if _level == null or not is_instance_valid(_level) or not (_level is Node3D):
		return 1.0
	var w3d := (_level as Node3D).get_world_3d()
	if w3d == null:
		return 1.0
	var space := w3d.direct_space_state
	if space == null:
		return 1.0
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_LAYER)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return 1.0
	var hp: Vector3 = hit.get("position", to)
	var total := from.distance_to(to)
	if total <= 1e-4:
		return 1.0
	return clampf(from.distance_to(hp) / total, 0.0, 1.0)


func _probe_sphere_clearance(from: Vector3, to: Vector3) -> float:
	if _level == null or not is_instance_valid(_level) or not (_level is Node3D):
		return 1.0
	var w3d := (_level as Node3D).get_world_3d()
	if w3d == null:
		return 1.0
	var space := w3d.direct_space_state
	if space == null:
		return 1.0
	if _clear_sphere == null:
		_clear_sphere = SphereShape3D.new()
		_clear_sphere.radius = CAM_CLEAR_RADIUS
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = _clear_sphere
	sq.transform = Transform3D(Basis.IDENTITY, from)
	sq.motion = to - from
	sq.collision_mask = WORLD_LAYER
	var res := space.cast_motion(sq)
	if res.size() >= 1:
		return clampf(float(res[0]), 0.0, 1.0)
	return 1.0


func _arena_analytical_clearance(focus: Vector3, want: Vector3, arena: Dictionary) -> float:
	if arena.is_empty():
		return 1.0
	var dir := want - focus
	var seg_len := dir.length()
	if seg_len < 0.01:
		return 1.0
	var f2 := Vector2(focus.x, focus.z)
	var w2 := Vector2(want.x, want.z)
	var max_u := 1.0
	if arena.get("camera_open", false) != true:
		for w in arena.get("walls", []):
			if w is Dictionary and w.has("a") and w.has("b"):
				var t := _seg_hit_2d(f2, w2, w["a"], w["b"])
				if t >= 0.0 and t < max_u:
					max_u = t
	for c in arena.get("cover", []):
		if c is Dictionary and c.get("cam", true) == true:
			var cc_v: Variant = c.get("c", Vector3.ZERO)
			var cc: Vector3 = cc_v as Vector3 if cc_v is Vector3 else Vector3.ZERO
			var cr_v: Variant = c.get("r", 0.0)
			var cr := float(cr_v) if cr_v != null else 0.0
			var t2 := _circle_hit_2d(f2, w2, Vector2(cc.x, cc.z), cr + CAM_CLEAR_RADIUS)
			if t2 >= 0.0 and t2 < max_u:
				max_u = t2
	var geom: Variant = arena.get("camera_geometry")
	if geom != null and geom.has_method("raycast"):
		var hit: Dictionary = geom.call("raycast", focus, want, CAM_CLEAR_RADIUS)
		if not hit.is_empty():
			max_u = minf(max_u, focus.distance_to(hit["point"]) / seg_len)
	return clampf(max_u, 0.0, 1.0)


func _seg_hit_2d(a: Vector2, b: Vector2, p0: Vector2, p1: Vector2) -> float:
	var r := b - a
	var s := p1 - p0
	var den := r.x * s.y - r.y * s.x
	if absf(den) < 1e-6:
		return -1.0
	var t := ((p0 - a).x * s.y - (p0 - a).y * s.x) / den
	var u := ((p0 - a).x * r.y - (p0 - a).y * r.x) / den
	if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
		return t
	return -1.0


func _circle_hit_2d(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	var d := b - a
	var f := a - c
	var A := d.dot(d)
	if A < 1e-6:
		return -1.0
	var B := 2.0 * f.dot(d)
	var C := f.dot(f) - r * r
	var disc := B * B - 4.0 * A * C
	if disc < 0.0:
		return -1.0
	var t1 := (-B - sqrt(disc)) / (2.0 * A)
	var t2 := (-B + sqrt(disc)) / (2.0 * A)
	if t1 >= 0.0 and t1 <= 1.0:
		return t1
	if t2 >= 0.0 and t2 <= 1.0:
		return t2
	return -1.0


func _local_floor_y_at(eye: Vector3) -> float:
	if _target_car != null and is_instance_valid(_target_car):
		if "curr_transform" in _target_car:
			return (_target_car.curr_transform as Transform3D).origin.y
		if _target_car is Node3D:
			return (_target_car as Node3D).global_position.y
	var floor_y := _settle_floor_y
	if _level != null and is_instance_valid(_level):
		var ar: Variant = _level.get("arena")
		if ar is Dictionary:
			floor_y = minf(floor_y, float((ar as Dictionary).get("floor_y", floor_y)))
		if _level.get("nav") != null and _level.has_method("sentinel_support_floor"):
			var sup := float(_level.call("sentinel_support_floor", eye))
			if sup > -1e8:
				floor_y = maxf(floor_y, sup)
	return floor_y


# =====================================================================
# Slow-Mo Visual Interpolation & Causal Parry Pose
# =====================================================================

func _capture_visual_pose(slot: int) -> void:
	_pose_valid[slot] = true
	var p_arr: Array = _player_pose_xfs[slot]
	p_arr.clear()
	if _player != null and is_instance_valid(_player):
		var prig: Variant = _player.get("rig")
		if prig is Node3D and is_instance_valid(prig):
			var nodes := _collect_pose_nodes(prig as Node3D)
			for nd in nodes:
				p_arr.append([nd, (nd as Node3D).global_transform])

	var e_arr: Dictionary = _enemy_pose_xfs[slot]
	e_arr.clear()
	var pose_enemies: Array = _wave_enemies if not _wave_enemies.is_empty() else [_target_enemy]
	for pe in pose_enemies:
		if not is_instance_valid(pe) or (pe as Node).get("alive") != true:
			continue
		var erig: Variant = (pe as Node).get("rig")
		if erig is Node3D and is_instance_valid(erig):
			var enodes := _collect_pose_nodes(erig as Node3D)
			var pairs: Array = []
			for nd2 in enodes:
				pairs.append([nd2, (nd2 as Node3D).global_transform])
			e_arr[(pe as Node).get_instance_id()] = pairs

	var c_arr: Array = _car_pose_xfs[slot]
	c_arr.clear()
	if _target_car != null and is_instance_valid(_target_car) and _target_car is Node3D:
		var cxf: Transform3D = _target_car.curr_transform if "curr_transform" in _target_car else (_target_car as Node3D).global_transform
		c_arr.append([_target_car, cxf])

	var pr_map: Dictionary = _proj_pose_xfs[slot]
	pr_map.clear()
	if _proj != null and is_instance_valid(_proj):
		var items: Variant = _proj.get("items")
		if items is Array:
			for it in items:
				if it is Dictionary and it.get("alive", false) == true:
					var pnd: Variant = it.get("node")
					if pnd is Node3D and is_instance_valid(pnd):
						var pid_k := int(it.get("id", (pnd as Object).get_instance_id()))
						pr_map[pid_k] = [pnd, (pnd as Node3D).global_transform]


func _collect_pose_nodes(rig: Node3D) -> Array:
	if rig.has_method("replay_nodes"):
		var rn: Variant = rig.call("replay_nodes")
		if rn is Array and not (rn as Array).is_empty():
			return rn as Array
	return [rig]


func _restore_curr_pose() -> void:
	if not _pose_valid[1]:
		return
	for pair in _player_pose_xfs[1]:
		var nd: Variant = pair[0]
		if is_instance_valid(nd):
			(nd as Node3D).global_transform = pair[1] as Transform3D
	if _player != null and is_instance_valid(_player):
		var prig: Variant = _player.get("rig")
		if prig != null and is_instance_valid(prig) and prig.has_method("sync_replay_pose"):
			prig.call("sync_replay_pose")
	var pe_curr: Dictionary = _enemy_pose_xfs[1]
	for ek in pe_curr.keys():
		var en_v: Variant = instance_from_id(int(ek))
		if en_v == null or not is_instance_valid(en_v) or (en_v as Node).get("alive") != true:
			continue
		for pair2 in pe_curr[ek]:
			var nd2: Variant = pair2[0]
			if is_instance_valid(nd2):
				(nd2 as Node3D).global_transform = pair2[1] as Transform3D
	for pair3 in _car_pose_xfs[1]:
		var nd3: Variant = pair3[0]
		if is_instance_valid(nd3):
			(nd3 as Node3D).global_transform = pair3[1] as Transform3D
	var pr_curr: Dictionary = _proj_pose_xfs[1]
	for pk in pr_curr:
		var pair_p: Array = pr_curr[pk]
		var nd_p: Variant = pair_p[0]
		if is_instance_valid(nd_p):
			(nd_p as Node3D).global_transform = pair_p[1] as Transform3D


func _apply_visual_interp(alpha: float) -> void:
	# Interpolate visuals at ALL time scales (slow-mo AND fast chase) whenever valid substep poses exist
	var interp_on: bool = bool(_pose_valid[0]) and bool(_pose_valid[1])
	if interp_on:
		_interp_node_list(_player_pose_xfs[0], _player_pose_xfs[1], alpha)
		var pe_prev: Dictionary = _enemy_pose_xfs[0]
		var pe_cur: Dictionary = _enemy_pose_xfs[1]
		for ek in pe_cur.keys():
			if not pe_prev.has(ek):
				continue
			var en_v: Variant = instance_from_id(int(ek))
			if en_v == null or not is_instance_valid(en_v) or (en_v as Node).get("alive") != true:
				continue
			_interp_node_list(pe_prev[ek], pe_cur[ek], alpha)
		_interp_node_list(_car_pose_xfs[0], _car_pose_xfs[1], alpha)

	_sync_real_projectiles_visual(alpha, interp_on)

	if _causal_parry_pose_active and branch == &"parry" and phase == &"PARRY_FRONT":
		_apply_causal_parry_visual_pose()

	if _player != null and is_instance_valid(_player):
		var prig: Variant = _player.get("rig")
		if prig != null and is_instance_valid(prig) and prig.has_method("sync_replay_pose"):
			prig.call("sync_replay_pose")


func _sync_real_projectiles_visual(alpha: float, interp_on: bool) -> void:
	if _proj == null or not is_instance_valid(_proj):
		return
	var items: Variant = _proj.get("items")
	if not (items is Array):
		return
	var pr_prev: Dictionary = _proj_pose_xfs[0]
	var pr_curr: Dictionary = _proj_pose_xfs[1]
	for it in items:
		if not (it is Dictionary) or it.get("alive", false) != true:
			continue
		var nd: Variant = it.get("node")
		if not (nd is Node3D) or not is_instance_valid(nd):
			continue
		var nd3 := nd as Node3D
		nd3.visible = true
		var kind_s := str(it.get("kind", ""))
		var is_spin_proj := kind_s == "qi" or bool(it.get("shuriken", false))
		var pid_k := int(it.get("id", nd3.get_instance_id()))
		if is_spin_proj and interp_on and pr_prev.has(pid_k) and pr_curr.has(pid_k):
			var rec0: Array = pr_prev[pid_k]
			var rec1: Array = pr_curr[pid_k]
			if rec0[0] == nd3 and rec1[0] == nd3:
				# Smoothly interpolate both position AND local-Z shuriken spin rotation in slow-mo
				nd3.global_transform = (rec0[1] as Transform3D).interpolate_with(rec1[1] as Transform3D, alpha)
				continue
		var p1: Vector3 = it.get("pos", nd3.global_position)
		if interp_on:
			var p0: Vector3 = it.get("prev", p1)
			nd3.global_position = p0.lerp(p1, alpha)
		else:
			nd3.global_position = p1
		if not is_spin_proj:
			var vel: Vector3 = it.get("vel", Vector3.ZERO)
			if vel.length_squared() > 0.0025:
				var v_dir := vel.normalized()
				var look_up := Vector3.UP if absf(v_dir.dot(Vector3.UP)) < 0.985 else Vector3.RIGHT
				nd3.look_at(nd3.global_position + v_dir, look_up)


func get_tracked_projectile_node() -> Node3D:
	var it: Variant = _find_tracked_projectile()
	if it is Dictionary:
		var nd: Variant = (it as Dictionary).get("node")
		if nd is Node3D and is_instance_valid(nd):
			return nd as Node3D
	return null


func _interp_node_list(arr0: Array, arr1: Array, alpha: float) -> void:
	var n := mini(arr0.size(), arr1.size())
	for i in n:
		var nd: Variant = arr1[i][0]
		if is_instance_valid(nd) and arr0[i][0] == nd:
			var xf0: Transform3D = arr0[i][1]
			var xf1: Transform3D = arr1[i][1]
			(nd as Node3D).global_transform = xf0.interpolate_with(xf1, alpha)


func _apply_causal_parry_visual_pose() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var prig: Variant = _player.get("rig")
	if prig == null or not is_instance_valid(prig):
		return
	if prig.get("is_attacking") == true and prig.has_method("cancel_attack"):
		prig.call("cancel_attack")
	if prig.has_method("clear_blade_path"):
		prig.call("clear_blade_path")
	prig.set("guard", 1.0)
	if prig.has_method("advance"):
		prig.call("advance", 0.0)
	var extracted := _extract_causal_data()
	var pose_data: Dictionary = extracted["pose_state"]
	_apply_pose_state_to_rig(prig, pose_data)


func _apply_pose_state_to_rig(prig: Variant, pose_data: Dictionary) -> void:
	if prig == null or not is_instance_valid(prig):
		return
	var wroot: Variant = prig.get("weapon_root")
	var wspin: Variant = prig.get("weapon_spin")
	var torso: Variant = prig.get("torso")
	var body_n: Variant = prig.get("body")
	if not pose_data.is_empty():
		var body_xf_v: Variant = pose_data.get("body_local_xf", null)
		if body_n is Node3D and is_instance_valid(body_n) and body_xf_v is Transform3D and (body_xf_v as Transform3D) != Transform3D.IDENTITY:
			(body_n as Node3D).transform = body_xf_v as Transform3D
		var torso_eul_v: Variant = pose_data.get("torso_euler", null)
		if torso is Node3D and is_instance_valid(torso) and torso_eul_v is Vector3:
			(torso as Node3D).rotation = torso_eul_v as Vector3
		var wlocal_v: Variant = pose_data.get("weapon_local_xf", null)
		if wroot is Node3D and is_instance_valid(wroot) and prig is Node3D and wlocal_v is Transform3D and (wlocal_v as Transform3D) != Transform3D.IDENTITY:
			var spin_inv := (wspin as Node3D).transform.affine_inverse() if (wspin is Node3D and is_instance_valid(wspin)) else Transform3D.IDENTITY
			(wroot as Node3D).global_transform = (prig as Node3D).global_transform * (wlocal_v as Transform3D) * spin_inv
		elif wroot is Node3D and is_instance_valid(wroot):
			var wr := wroot as Node3D
			var sc := wr.scale
			wr.position = Vector3(0.28, 0.54, -0.78)
			wr.basis = Basis.from_euler(Vector3(-0.32, 0.42, -0.74)).scaled(sc)
	else:
		if torso is Node3D and is_instance_valid(torso):
			(torso as Node3D).rotation.y = 0.22
		if wroot is Node3D and is_instance_valid(wroot):
			var wr2 := wroot as Node3D
			var sc2 := wr2.scale
			wr2.position = Vector3(0.28, 0.54, -0.78)
			wr2.basis = Basis.from_euler(Vector3(-0.32, 0.42, -0.74)).scaled(sc2)
	var sp_v: Variant = prig.get("_smooth_pose")
	if prig.has_method("_update_arms") and sp_v is Dictionary and not (sp_v as Dictionary).is_empty():
		prig.call("_update_arms", sp_v)
	if prig.has_method("_record_blade"):
		prig.call("_record_blade")


# =====================================================================
# Helpers & Root Service Lookups
# =====================================================================

func _get_sim_tick() -> int:
	if _main != null and is_instance_valid(_main):
		var mst: Variant = _main.get("sim_tick")
		if mst != null:
			return int(mst)
	if _player != null and is_instance_valid(_player):
		var pst: Variant = _player.get("sim_tick")
		if pst != null:
			return int(pst)
	return 0


func _find_tracked_projectile() -> Variant:
	if _proj == null or not is_instance_valid(_proj):
		return null
	var items: Variant = _proj.get("items")
	if not (items is Array):
		return null
	var fallback: Variant = null
	for it in items:
		if not (it is Dictionary) or it.get("alive", false) != true:
			continue
		var it_id_v: Variant = it.get("id", 0)
		if _projectile_id > 0 and it_id_v != null and int(it_id_v) == _projectile_id:
			return it
		if it.get("owner", "") == "player" and it.get("spent", false) != true:
			var caid_v: Variant = it.get("causal_action_id", 0)
			if caid_v != null and int(caid_v) == _causal_action_id and _causal_action_id > 0:
				return it
			if fallback == null:
				fallback = it
	return fallback


func _is_tracked_projectile_reflected(it: Variant) -> bool:
	if not (it is Dictionary):
		return false
	var it_d := it as Dictionary
	return it_d.get("alive", false) == true and str(it_d.get("owner", "")) == "player" and it_d.get("spent", false) != true


func _estimate_projectile_eta() -> float:
	var now_tick := _get_sim_tick()
	var eta := INF
	if _kill_tick > now_tick:
		eta = float(_kill_tick - now_tick) * SIM_DT
	var it: Variant = _find_tracked_projectile()
	if _is_tracked_projectile_reflected(it):
		var it_d := it as Dictionary
		var ppos: Vector3 = it_d.get("pos", Vector3.ZERO)
		var pvel: Vector3 = it_d.get("vel", Vector3.ZERO)
		var epos := _enemy_center(_target_enemy)
		var evel: Vector3 = _target_enemy.call("current_velocity") if (is_instance_valid(_target_enemy) and _target_enemy.has_method("current_velocity")) else Vector3.ZERO
		var rel_v := pvel - evel
		var to_e := epos - ppos
		var dist_e := to_e.length()
		if dist_e > 0.001:
			var closing := (to_e / dist_e).dot(rel_v)
			if closing > 0.5:
				# Subtract enemy hurtbox/capsule radius + projectile sweep margin (~1.85u) so ETA reflects
				# actual outer-surface hit time rather than enemy center (prevents premature close-range hits).
				var eff_dist := maxf(dist_e - 1.85, 0.0)
				var geom_eta := eff_dist / closing
				eta = minf(eta, geom_eta)
	return eta


func _player_center() -> Vector3:
	if _player == null or not is_instance_valid(_player):
		return Vector3.ZERO
	if _player.has_method("center"):
		return _player.call("center")
	var prig: Variant = _player.get("rig")
	if prig is Node3D and is_instance_valid(prig):
		return (prig as Node3D).global_position + Vector3(0.0, 1.2 * U, 0.0)
	return Vector3.ZERO


func _enemy_center(enemy: Node) -> Vector3:
	if enemy == null or not is_instance_valid(enemy):
		return _kill_pos
	if enemy.has_method("center"):
		return enemy.call("center")
	var erig: Variant = enemy.get("rig")
	if erig is Node3D and is_instance_valid(erig):
		return (erig as Node3D).global_position + Vector3(0.0, 1.2 * U, 0.0)
	if enemy is Node3D:
		return (enemy as Node3D).global_position + Vector3(0.0, 1.2 * U, 0.0)
	return _kill_pos


func _find_fallback_target() -> Node:
	if _level == null or not is_instance_valid(_level):
		return null
	var enemies: Variant = _level.get("enemies")
	if not (enemies is Array):
		return null
	for e in enemies:
		if e != null and is_instance_valid(e) and e.get("alive") == true:
			var k: Variant = e.get("kind")
			var eid: Variant = e.get("enemy_id")
			if (k == null or str(k) != "hub") and (eid == null or str(eid) != "energy_hub"):
				return e as Node
	return null


func _resolve_traffic() -> Variant:
	if _level == null or not is_instance_valid(_level):
		return null
	var mods: Variant = _level.get("modules")
	if mods is Dictionary:
		var tr: Variant = (mods as Dictionary).get("traffic")
		if tr != null and is_instance_valid(tr):
			return tr
	return null


func _resolve_target_car(hint_car: Variant) -> Variant:
	if hint_car != null and is_instance_valid(hint_car):
		return hint_car
	if is_instance_valid(_target_enemy) and _target_enemy.has_meta(&"deck"):
		var d: Variant = _target_enemy.get_meta(&"deck", null)
		if d != null and is_instance_valid(d):
			return d
	if _player != null and is_instance_valid(_player):
		var rc: Variant = _player.get("riding_car")
		if rc != null and is_instance_valid(rc):
			return rc
	return null


func _resolve_death_field() -> Variant:
	if _level != null and is_instance_valid(_level):
		var df: Variant = _level.get_meta(&"death_field", null)
		if df != null and is_instance_valid(df):
			return df
	return null


func _resolve_settle_floor_y() -> float:
	if _target_car != null and is_instance_valid(_target_car):
		if "curr_transform" in _target_car:
			return (_target_car.curr_transform as Transform3D).origin.y
		if _target_car is Node3D:
			return (_target_car as Node3D).global_position.y
	if is_instance_valid(_target_enemy):
		if _target_enemy.has_method("ground_position"):
			return (_target_enemy.call("ground_position") as Vector3).y
		var erig: Variant = _target_enemy.get("rig")
		if erig is Node3D and is_instance_valid(erig):
			return (erig as Node3D).global_position.y
	if _level != null and is_instance_valid(_level):
		var ar: Variant = _level.get("arena")
		if ar is Dictionary:
			return float((ar as Dictionary).get("floor_y", 0.0))
	return 0.0


func _root_node() -> Window:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root
	return null


func _session() -> Node:
	var r := _root_node()
	return r.get_node_or_null("TurnSession") if r != null else null


func _params() -> Node:
	if _params_node != null and is_instance_valid(_params_node) and _params_node.is_inside_tree():
		return _params_node
	_params_node = null
	var r := _root_node()
	if r == null:
		return null
	for c in r.get_children():
		if c.has_method("getf") and c.has_method("set_value") and c.has_method("gets"):
			_params_node = c
			break
	return _params_node


func _fx() -> Node:
	if _fx_node != null and is_instance_valid(_fx_node) and _fx_node.is_inside_tree():
		return _fx_node
	_fx_node = null
	var r := _root_node()
	if r == null:
		return null
	for c in r.get_children():
		if c.has_method("screen_flash") and c.has_method("spark"):
			_fx_node = c
			break
	return _fx_node
