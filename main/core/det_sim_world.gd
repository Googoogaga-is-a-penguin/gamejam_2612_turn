class_name DetSimWorld
extends RefCounted

## True deterministic 2.0 s forward combat lookahead (120 ticks at 60 Hz).
## Runs completely off-thread on pure POD snapshots (zero Node, zero GPU, zero SceneTree).
## Single-source-of-truth runner: delegates ALL per-tick simulation math to the shared
## core modules executed by live gameplay:
##   - SimPlayerCore     (player zero-G/ground kinematics, parry window, 3D separation)
##   - SimEnemyCore      (ArcSentinel, WheelSentry, ShardPhantom, MechDuelist, PhaseBoss AI)
##   - SimCombatCore     (melee swing, blade-vs-blade clash, heavy beam, seen-block verdict)
##   - SimProjectileCore (projectile motion, terrain/hull raycast, reflection, exact mesh hit)
##   - SimVisionCore     (exact BodyVision triangle frustum visibility via SimKinematics)

const SimKin = preload("res://core/sim_kinematics.gd")
const SimRngScript = preload("res://core/sim_rng.gd")
const TurnNativeBridgeScript = preload("res://core/turn_native_bridge.gd")
const BladeProxyClass = preload("res://core/blade_proxy.gd")
const SnapScript = preload("res://core/world_snapshot.gd")
const SimPlayerCore = preload("res://core/sim_player_core.gd")
const SimEnemyCore = preload("res://core/sim_enemy_core.gd")
const SimCombatCore = preload("res://core/sim_combat_core.gd")
const SimProjectileCore = preload("res://core/sim_projectile_core.gd")
const ActorSep = preload("res://core/actor_separation.gd")

const SIM_DT := 1.0 / 60.0
const MAX_TICKS := 120
const PLAYER_RADIUS := 0.78
const PLAYER_HEIGHT := 3.74
const DEFAULT_PARRY_MARGIN := 0.55

# Pre-allocated per-instance scratch buffers (worker-thread owned, zero contention).
var _native: RefCounted = null
var _player_parts: Array = []
var _enemy_parts: Array = []
var _tick_states: Array = []
var _next_proj_id: int = 900000
var _cancel_cb: Callable = Callable()


func _init() -> void:
	_native = TurnNativeBridgeScript.new_instance()


func set_cancel_callback(cb: Callable) -> void:
	_cancel_cb = cb


## Run deterministic 2.0 s rollout starting from snapshot with post-trigger player
## movement & combat triggers locked.
func simulate_2s(snapshot: SnapScript) -> Dictionary:
	return step_2s(snapshot)


func step_2s(snapshot: SnapScript) -> Dictionary:
	_tick_states.clear()
	if snapshot == null:
		return _empty_result(0, 0)

	var meta: Dictionary = snapshot.meta
	var start_tick := SimKin._i(meta.get("sim_tick"), 0)
	var sim_time := SimKin._f(meta.get("sim_time_s"), 0.0)
	var start_time_s := sim_time
	var trigger_action_id := SimKin._i(meta.get("action_id"), 0)
	var action_kind: StringName = SimKin._sn(meta.get("action_kind"), &"")
	var zero_g := SimKin._b(meta.get("zero_g"), false)
	var gravity := SimKin._f(meta.get("gravity"), 24.0)
	var cam_pos: Vector3 = meta.get("cam_pos", Vector3.ZERO)
	var cam_frustum: PackedFloat32Array = meta.get("cam_frustum", PackedFloat32Array())
	var cam_inv_xf: Transform3D = meta.get("cam_inv_xf", Transform3D.IDENTITY)
	var cam_proj: Vector4 = meta.get("cam_proj", Vector4.ZERO)
	var cam_fwd := -cam_inv_xf.basis.transposed().z.normalized() if not cam_inv_xf.basis.is_equal_approx(Basis.IDENTITY) else Vector3.FORWARD

	var static_refs: Dictionary = snapshot.static_refs
	var level_kind := SimKin._s(meta.get("level_kind"), SimKin._s(static_refs.get("level_kind"), ""))
	var level_state := SimKin._s(meta.get("level_state"), "fight")
	if level_state.is_empty():
		level_state = "fight"
	var walls_f32: PackedFloat32Array = static_refs.get("walls_f32", PackedFloat32Array())
	var solids: Array = static_refs.get("solids", [])
	var solids_f32: PackedFloat32Array = static_refs.get("solids_f32", PackedFloat32Array())
	var cover: Array = static_refs.get("cover", [])
	var arena_bounds: AABB = static_refs.get("arena_bounds", AABB())
	var has_bounds: bool = SimKin._b(static_refs.get("has_bounds"), arena_bounds.size.x > 0.01 and arena_bounds.size.z > 0.01)
	if zero_g:
		has_bounds = false
	elif has_bounds:
		var p_chk: Vector3 = snapshot.player.get("pos", Vector3.ZERO) as Vector3
		if int(snapshot.player.get("stand_car_idx", -1)) >= 0 \
				or p_chk.x < arena_bounds.position.x or p_chk.x > arena_bounds.end.x \
				or p_chk.z < arena_bounds.position.z or p_chk.z > arena_bounds.end.z:
			has_bounds = false
		elif not snapshot.target_enemy.is_empty():
			var e_chk: Vector3 = snapshot.target_enemy.get("pos", Vector3.ZERO) as Vector3
			if int(snapshot.target_enemy.get("stand_car_idx", -1)) >= 0 \
					or e_chk.x < arena_bounds.position.x or e_chk.x > arena_bounds.end.x \
					or e_chk.z < arena_bounds.position.z or e_chk.z > arena_bounds.end.z:
				has_bounds = false
	var building_boxes: Array = meta.get("building_boxes", static_refs.get("building_boxes", []))
	var level_geometry: RefCounted = static_refs.get("level_geometry", null)
	var traffic_paths: Array = static_refs.get("traffic_paths", [])
	var route_paths: Dictionary = static_refs.get("route_paths", {})
	var active_params: Dictionary = meta.get("active_params", static_refs.get("active_params", {}))
	var rng_box := [SimKin._i(meta.get("rng_state"), 0)]
	var all_wave_captured := SimKin._b(meta.get("all_wave_enemies_captured"), true)

	var arena_pod := {
		"solids": solids,
		"cover": cover,
		"bounds": arena_bounds,
		"floor_y": -10000.0 if zero_g else (arena_bounds.position.y if has_bounds else 0.0),
		"building_boxes": building_boxes,
	}
	if level_geometry != null and bool(level_geometry.get("_has_hull")):
		arena_pod["hull_boxes"] = level_geometry.get("hull_boxes")
		arena_pod["hull_tris"] = level_geometry.get("hull_tris")
		arena_pod["hull_aabb"] = level_geometry.get("hull_aabb")

	var rig_desc: SimKin.RigKinematicsDesc = snapshot.rig_desc
	if rig_desc == null:
		rig_desc = SimKin.extract_rig_desc(null)
	var enemy_descs: Array = snapshot.enemy_descs

	# Clone mutable POD simulation states for player, enemies, projectiles, platforms
	var p := _clone_player(snapshot.player)
	if int(p.get("active_action_id", 0)) == 0 and trigger_action_id != 0:
		p["active_action_id"] = trigger_action_id
		p["active_action_kind"] = action_kind

	var enemies: Array = []
	if not snapshot.target_enemy.is_empty():
		enemies.append(_clone_enemy(snapshot.target_enemy))
	for be in snapshot.backup_enemies:
		enemies.append(_clone_enemy(be as Dictionary))

	var projs: Array = []
	for pr in snapshot.projectiles:
		projs.append((pr as Dictionary).duplicate(true))

	var plats: Array = []
	for pl in snapshot.dynamic_platforms:
		var pld := (pl as Dictionary).duplicate(true)
		pld["prev_xf"] = Transform3D(Basis(Vector3.UP, float(pld.get("yaw", 0.0))), pld.get("pos", Vector3.ZERO))
		pld["curr_xf"] = pld["prev_xf"]
		plats.append(pld)

	var p_pos: Vector3 = p["pos"]
	var init_p_pos := p_pos
	var p_actor_xf := SimPlayerCore.compute_actor_xf(p, zero_g)
	var p_weapon_prev := SimKin.eval_vesper_weapon_xf(rig_desc, p_actor_xf, p["rig_state"])
	var p_weapon_curr := p_weapon_prev
	var cur_cam_pos := cam_pos
	var cur_cam_inv_xf := cam_inv_xf
	var cur_cam_frustum := cam_frustum.duplicate() if not cam_frustum.is_empty() else cam_frustum

	var e_weapon_prevs: Array = []
	var e_has_melee: Array = []
	for e in enemies:
		var ed_idx := int((e as Dictionary).get("desc_idx", 0))
		var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
		var ek0 := SimKin._s((e as Dictionary).get("kind"), edesc.kind)
		var ee0 := SimKin._s((e as Dictionary).get("enemy_id"), edesc.enemy_id)
		var is_melee := not (ek0 == "archer" or ee0 == "wheel_sentry" or ek0 == "phase" or ee0 == "shard_phantom")
		e_has_melee.append(is_melee)
		if is_melee:
			var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
			e_weapon_prevs.append(SimKin.eval_enemy_weapon_xf(edesc, exf, e))
		else:
			e_weapon_prevs.append(Transform3D.IDENTITY)

	var kill_info := {
		"causal_action_id": trigger_action_id,
		"kill_cause": "projectile_parry" if action_kind == &"parry" else "melee_slash",
		"kill_pos": Vector3.ZERO,
		"kill_normal": Vector3.UP,
		"kill_force": Vector3.ZERO,
		"projectile_id": 0,
		"deflect_tick": -1,
		"last_killed_idx": 0,
	}

	var enemy_env: Dictionary = {
		"level_state": level_state,
		"level_kind": level_kind,
		"params": active_params,
		"arena": arena_pod,
		"bounds": arena_bounds,
		"has_bounds": has_bounds,
		"gravity": gravity,
		"level_geometry": level_geometry,
		"other_enemies": enemies,
		"cam_forward": cam_fwd,
		"advance_clip": true,
	}

	for step_i in range(1, MAX_TICKS + 1):
		if (step_i & 3) == 0 and _cancel_cb.is_valid() and bool(_cancel_cb.call()):
			return {"outcome": "cancelled"}
		var tick_idx := start_tick + step_i
		sim_time += SIM_DT

		# 1. Step nearby dynamic traffic platforms
		_step_platforms(plats, traffic_paths, route_paths, SIM_DT)

		# 2. Step Player via unified SimPlayerCore (post-trigger inputs locked; includes zero-G enemy separation)
		p_weapon_prev = p_weapon_curr
		SimPlayerCore.step_player_pod(p, plats, projs, rig_desc, enemies, enemy_descs,
			zero_g, gravity, solids_f32, arena_bounds, has_bounds, building_boxes, active_params, SIM_DT, _native)
		p_pos = p["pos"]
		var cam_dp := p_pos - init_p_pos
		var cam_dp_sq := cam_dp.length_squared()
		_update_cam_translation(cam_pos, cam_inv_xf, cam_frustum, cam_dp, cam_dp_sq, cur_cam_frustum)
		cur_cam_pos = cam_pos + cam_dp if cam_dp_sq > 0.0001 else cam_pos
		cur_cam_inv_xf = cam_inv_xf * Transform3D(Basis.IDENTITY, -cam_dp) if cam_dp_sq > 0.0001 else cam_inv_xf
		p_actor_xf = SimPlayerCore.compute_actor_xf(p, zero_g)
		p_weapon_curr = SimKin.eval_vesper_weapon_xf(rig_desc, p_actor_xf, p["rig_state"])
		var p_parts_ready := false

		# Prepare shared per-tick env fields for SimEnemyCore
		var p_vel_now: Vector3 = p["vel"]
		var p_up_now := p_actor_xf.basis.y.normalized()
		enemy_env["player_alive"] = bool(p["alive"])
		enemy_env["player_pos"] = p_pos
		enemy_env["player_vel"] = p_vel_now
		enemy_env["player_horiz_vel"] = Vector3(p_vel_now.x, 0.0, p_vel_now.z)
		enemy_env["player_up"] = p_up_now
		enemy_env["player_airborne"] = not bool(p.get("grounded", true))
		enemy_env["player_car_id"] = int(p.get("stand_car_id", 0))
		enemy_env["sim_tick"] = tick_idx

		# 3. Step Enemies via unified SimEnemyCore + SimCombatCore
		var sep_moved_player := false
		for ei in enemies.size():
			var e: Dictionary = enemies[ei]
			if not bool(e["alive"]):
				continue
			var ed_idx := int(e.get("desc_idx", 0))
			var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
			var ew_prev: Transform3D = e_weapon_prevs[ei]

			# Galilean deck carry before enemy step
			var sc_idx := int(e.get("stand_car_idx", -1))
			var on_deck := SimKin._b(e.get("on_deck"), false) or sc_idx >= 0
			var deck_vel := Vector3.ZERO
			if sc_idx >= 0 and sc_idx < plats.size():
				var car: Dictionary = plats[sc_idx]
				e["pos"] = (e["pos"] as Vector3) + (car.get("step_delta", Vector3.ZERO) as Vector3)
				var yd := float(car.get("yaw_delta", 0.0))
				if absf(yd) > 1e-6:
					e["yaw"] = wrapf(float(e["yaw"]) + yd, -PI, PI)
				deck_vel = car.get("vel", Vector3.ZERO) as Vector3
			enemy_env["on_deck"] = on_deck
			enemy_env["same_car"] = on_deck and int(e.get("stand_car_id", 0)) == int(p.get("stand_car_id", 0))
			enemy_env["deck_vel"] = deck_vel
			enemy_env["body_radius"] = edesc.body_radius
			enemy_env["body_height"] = edesc.body_height
			enemy_env["scale_factor"] = edesc.scale_factor
			enemy_env["center_offset"] = edesc.vision_center_local
			enemy_env["center_world"] = (e["pos"] as Vector3) + edesc.vision_center_local
			enemy_env["contact_windows"] = edesc.contact_windows

			var ek := SimKin._s(e.get("kind"), edesc.kind)
			var eeid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)
			if ek == "phase" or eeid == "shard_phantom":
				if bool(p["alive"]) and level_state == "fight" \
						and not SimKin._b(e.get("has_target"), false) \
						and SimKin._b(e.get("phase_visible"), true) \
						and SimKin._s(e.get("clip"), "idle") != "attack" \
						and SimKin._f(e.get("phase_evade_cd"), 0.65) <= SIM_DT:
					enemy_env["phase_visible"] = SimKin.is_phase_visible_pod(edesc, e["pos"] as Vector3, float(e["yaw"]),
						level_kind, cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj, solids, level_geometry, on_deck)
				else:
					enemy_env["phase_visible"] = false
			else:
				enemy_env["phase_visible"] = true

			var evs: Dictionary = SimEnemyCore.step_enemy(e, enemy_env, SIM_DT)
			_apply_enemy_events(evs, ei, projs)

			var d_ep_sq := (e["pos"] as Vector3).distance_squared_to(p_pos)
			var ew_curr := ew_prev
			if bool(e_has_melee[ei]) and d_ep_sq <= 100.0:
				var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"] as Vector3)
				ew_curr = SimKin.eval_enemy_weapon_xf(edesc, exf, e)
				e_weapon_prevs[ei] = ew_curr

			# Resolve enemy melee / beam hit against player via SimCombatCore
			if bool(p["alive"]):
				if (bool(e_has_melee[ei]) and d_ep_sq <= 64.0) or ((ek == "archer" or eeid == "wheel_sentry") and int(e.get("phase", 0)) == 4):
					if not p_parts_ready:
						SimKin.eval_vesper_hit_parts(rig_desc, p_actor_xf, p["rig_state"], _player_parts)
						p_parts_ready = true
					SimCombatCore.resolve_enemy_attack_pod(e, edesc, p, rig_desc, ew_prev, ew_curr,
						p_weapon_prev, p_weapon_curr, _player_parts, level_geometry, active_params, _native, SIM_DT)

			# Ground separation (zero-G already separated in step_player_pod + step_enemy)
			if not zero_g and bool(p["alive"]) and bool(e["alive"]):
				if SimPlayerCore.separate_player_enemy_pod(p, e, edesc, false):
					sep_moved_player = true

		# Multi-body enemy-vs-enemy separation (same-species + cross-species parity with live levels)
		ActorSep.resolve_pod_enemies(enemies, enemy_descs, zero_g, arena_bounds, has_bounds)

		# Refresh player weapon & camera transform if ground separation shifted player position
		if sep_moved_player:
			p_pos = p["pos"]
			cam_dp = p_pos - init_p_pos
			cam_dp_sq = cam_dp.length_squared()
			_update_cam_translation(cam_pos, cam_inv_xf, cam_frustum, cam_dp, cam_dp_sq, cur_cam_frustum)
			cur_cam_pos = cam_pos + cam_dp if cam_dp_sq > 0.0001 else cam_pos
			cur_cam_inv_xf = cam_inv_xf * Transform3D(Basis.IDENTITY, -cam_dp) if cam_dp_sq > 0.0001 else cam_inv_xf
			p_actor_xf = SimPlayerCore.compute_actor_xf(p, zero_g)
			p_weapon_curr = SimKin.eval_vesper_weapon_xf(rig_desc, p_actor_xf, p["rig_state"])

		# 4. Resolve Player Melee Swing vs Enemies via unified SimCombatCore (+ exact SimVisionCore)
		var rs_p: Dictionary = p["rig_state"]
		if SimKin._b(p.get("alive"), false) and (SimKin._f(p.get("attack_timer"), 0.0) > 0.0 or SimKin._b(rs_p.get("is_attacking"), false)):
			var at_p := SimKin._f(rs_p.get("attack_time"), 0.0)
			var hf_p := SimKin._f(rs_p.get("attack_hit_from"), 0.0)
			var ht_p := SimKin._f(rs_p.get("attack_hit_to"), 99.0)
			if ht_p <= hf_p or (at_p >= hf_p and at_p <= ht_p):
				SimCombatCore.resolve_player_swing_pod(p, rig_desc, p_weapon_prev, p_weapon_curr,
					enemies, enemy_descs, cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj,
					walls_f32, level_geometry, active_params, kill_info, _enemy_parts, _native, cam_dp_sq <= 0.04)

		# 5. Step Projectiles via unified SimProjectileCore (unconditional AABB -> exact mesh fine hit!)
		if not projs.is_empty() and not p_parts_ready and rig_desc.exact_mesh_parts.is_empty():
			var p_mid_chk := p_pos + p_up_now * 1.85
			for it_chk in projs:
				if SimKin._s((it_chk as Dictionary).get("owner"), "enemy") == "enemy":
					if ((it_chk as Dictionary).get("pos", Vector3.ZERO) as Vector3).distance_squared_to(p_mid_chk) <= 100.0:
						SimKin.eval_vesper_hit_parts(rig_desc, p_actor_xf, p["rig_state"], _player_parts)
						p_parts_ready = true
						break
		_step_projectiles(projs, p, p_actor_xf, rig_desc, p_weapon_prev, p_weapon_curr, enemies, enemy_descs, plats,
			cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj, walls_f32, solids, arena_bounds, has_bounds,
			level_geometry, level_kind, active_params, tick_idx, trigger_action_id, kill_info, cam_dp_sq <= 0.04, rng_box, enemy_env, SIM_DT)

		# Record compact checkpoint for parity & M4 reconciliation
		var target_alive := false
		var e0_pos := Vector3.ZERO
		var e0_vel := Vector3.ZERO
		var e0_hp := 0.0
		var e0_id := 0
		var rep_idx := clampi(int(kill_info.get("last_killed_idx", 0)), 0, maxi(enemies.size() - 1, 0))
		if not enemies.is_empty():
			for ei_c in enemies.size():
				if bool((enemies[ei_c] as Dictionary)["alive"]):
					target_alive = true
					rep_idx = ei_c
					break
			var e_rep: Dictionary = enemies[rep_idx]
			e0_pos = e_rep["pos"]
			e0_vel = e_rep["vel"]
			e0_hp = float(e_rep["hp"])
			e0_id = int(e_rep.get("id", 0))

		_tick_states.append({
			"tick": tick_idx,
			"time": sim_time,
			"player_pos": p["pos"],
			"player_vel": p["vel"],
			"player_yaw": p["yaw"],
			"player_hp": p["hp"],
			"player_alive": p["alive"],
			"player_parry_timer": p.get("parry_timer", 0.0),
			"player_attack_time": rs_p.get("attack_time", 0.0),
			"enemy_pos": e0_pos,
			"enemy_vel": e0_vel,
			"enemy_hp": e0_hp,
			"enemy_id": e0_id,
			"enemy_alive": target_alive,
			"projectiles_alive": projs.size(),
			"rng_state": int(rng_box[0]),
		})

		# Early exit: player died
		if not bool(p["alive"]):
			return {
				"outcome": "player_died",
				"trigger_action_id": trigger_action_id,
				"causal_action_id": SimKin._i(kill_info.get("causal_action_id"), 0),
				"kill_cause": SimKin._s(kill_info.get("kill_cause"), ""),
				"start_tick": start_tick,
				"start_time_s": start_time_s,
				"kill_tick": tick_idx,
				"kill_pos": p["pos"],
				"kill_normal": Vector3.UP,
				"kill_force": Vector3.ZERO,
				"projectile_id": int(kill_info["projectile_id"]),
				"deflect_tick": int(kill_info["deflect_tick"]),
				"target_enemy_id": int((enemies[0] as Dictionary).get("id", 0)) if not enemies.is_empty() else 0,
				"target_slot_idx": int((enemies[0] as Dictionary).get("slot_idx", 0)) if not enemies.is_empty() else 0,
				"rng_state": int(rng_box[0]),
				"tick_states": _tick_states.duplicate(),
			}

		# Early exit: ALL countable wave enemies killed while player lives (1->0, 2->0, N->0 wave clear!)
		if all_wave_captured and not enemies.is_empty() and not target_alive and bool(p["alive"]):
			var dead_idx := clampi(int(kill_info.get("last_killed_idx", 0)), 0, enemies.size() - 1)
			var e_dead: Dictionary = enemies[dead_idx]
			var c_aid := SimKin._i(e_dead.get("last_causal_action_id"), 0)
			if c_aid == 0:
				c_aid = SimKin._i(kill_info.get("causal_action_id"), 0)
			if c_aid == 0:
				c_aid = trigger_action_id
			var c_kind: StringName = SimKin._sn(e_dead.get("last_causal_kind"), &"")
			var kcause := "projectile_parry" if (c_kind == &"parry" or SimKin._s(kill_info.get("kill_cause"), "") == "projectile_parry") else "melee_slash"
			var killed_ids := PackedInt64Array()
			for ek_i in enemies.size():
				var k_eid := int((enemies[ek_i] as Dictionary).get("id", 0))
				if k_eid != 0:
					killed_ids.append(k_eid)
			return {
				"killed_enemy_ids": killed_ids,
				"outcome": "target_killed",
				"trigger_action_id": trigger_action_id,
				"causal_action_id": c_aid,
				"kill_cause": kcause,
				"start_tick": start_tick,
				"start_time_s": start_time_s,
				"kill_tick": tick_idx,
				"kill_pos": kill_info["kill_pos"] if (kill_info["kill_pos"] as Vector3) != Vector3.ZERO else e_dead["pos"],
				"kill_normal": kill_info["kill_normal"],
				"kill_force": kill_info["kill_force"],
				"projectile_id": int(kill_info["projectile_id"]),
				"deflect_tick": int(kill_info["deflect_tick"]),
				"target_enemy_id": int(e_dead.get("id", 0)),
				"target_slot_idx": int(e_dead.get("slot_idx", 0)),
				"rng_state": int(rng_box[0]),
				"tick_states": _tick_states.duplicate(),
			}

	return _empty_result(trigger_action_id, start_tick, start_time_s)


func _empty_result(trigger_action_id: int, start_tick: int, start_time_s: float = 0.0) -> Dictionary:
	return {
		"outcome": "none",
		"trigger_action_id": trigger_action_id,
		"causal_action_id": trigger_action_id,
		"kill_cause": "",
		"start_tick": start_tick,
		"start_time_s": start_time_s,
		"kill_tick": -1,
		"kill_pos": Vector3.ZERO,
		"kill_normal": Vector3.UP,
		"kill_force": Vector3.ZERO,
		"projectile_id": 0,
		"deflect_tick": -1,
		"tick_states": _tick_states.duplicate(),
	}


static func _update_cam_translation(cam_pos: Vector3, _cam_inv_xf: Transform3D, cam_frustum: PackedFloat32Array,
		cam_dp: Vector3, cam_dp_sq: float, out_frustum: PackedFloat32Array) -> void:
	var planes_n := cam_frustum.size() >> 2
	if cam_dp_sq > 0.0001:
		for p_i in range(planes_n):
			var o := p_i << 2
			out_frustum[o + 3] = cam_frustum[o + 3] + cam_frustum[o] * cam_dp.x + cam_frustum[o + 1] * cam_dp.y + cam_frustum[o + 2] * cam_dp.z
	else:
		for p_i in range(planes_n):
			var o := p_i << 2
			out_frustum[o + 3] = cam_frustum[o + 3]


func _apply_enemy_events(evs: Dictionary, enemy_idx: int, projs: Array) -> void:
	if evs.is_empty():
		return
	var bolts: Variant = evs.get("spawn_bolts")
	if bolts is Array:
		for b_v in (bolts as Array):
			if not (b_v is Dictionary):
				continue
			var b := b_v as Dictionary
			var origin: Vector3 = b.get("origin", Vector3.ZERO)
			var dir: Vector3 = (b.get("dir", Vector3.FORWARD) as Vector3).normalized()
			var spd := float(b.get("speed", 40.0))
			var cvel: Vector3 = b.get("car_vel", Vector3.ZERO)
			var sh := _spawn_sim_proj(projs, origin, dir * spd + cvel, 0.16, float(b.get("damage", 1.0)), "arrow", "enemy", enemy_idx, false)
			sh["beam_bolt"] = bool(b.get("beam_bolt", true))
			sh["rel_speed0"] = float(b.get("rel_speed0", spd))
			sh["defer_step"] = bool(b.get("defer_step", false))
	var shurs: Variant = evs.get("spawn_shurikens")
	if shurs is Array:
		for s_v in (shurs as Array):
			if not (s_v is Dictionary):
				continue
			var s := s_v as Dictionary
			var origin: Vector3 = s.get("origin", Vector3.ZERO)
			var dir: Vector3 = (s.get("dir", Vector3.FORWARD) as Vector3).normalized()
			var spd := float(s.get("speed", 40.0))
			var sh2 := _spawn_sim_proj(projs, origin, dir * spd, float(s.get("radius", 0.34)), float(s.get("damage", 1.0)), "qi", "enemy", enemy_idx, false)
			sh2["shuriken"] = true


func _clone_player(src: Dictionary) -> Dictionary:
	var c := src.duplicate(true)
	if not (c.get("rig_state") is Dictionary):
		c["rig_state"] = {}
	if not (c.get("swing_hit_ids") is PackedInt64Array):
		c["swing_hit_ids"] = PackedInt64Array()
	return c


func _clone_enemy(src: Dictionary) -> Dictionary:
	return src.duplicate(true)


# ============================================================================
# Dynamic Platforms / Traffic Step
# ============================================================================

func _step_platforms(plats: Array, traffic_paths: Array, route_paths: Dictionary, dt: float) -> void:
	for pl_v in plats:
		var pl := pl_v as Dictionary
		var prev_pos: Vector3 = pl["pos"]
		var prev_yaw := float(pl["yaw"])
		pl["prev_xf"] = Transform3D(Basis(Vector3.UP, prev_yaw), prev_pos)

		var pdesc: SimKin.TrafficPathDesc = null
		var rk := SimKin._s(pl.get("route_kind"), "")
		if not rk.is_empty() and route_paths.get(rk) is SimKin.TrafficPathDesc:
			pdesc = route_paths[rk] as SimKin.TrafficPathDesc
		else:
			var pidx := int(pl.get("path_idx", -1))
			if pidx >= 0 and pidx < traffic_paths.size():
				pdesc = traffic_paths[pidx] as SimKin.TrafficPathDesc

		var speed := float(pl.get("speed", 0.0))
		var dsign := float(pl.get("dir_sign", 1.0))
		if pdesc != null and pdesc.total_len > 0.1 and SimKin._b(pl.get("is_flow"), false):
			var s_scale := float(pl.get("s_scale", -1.0))
			if s_scale < 0.0:
				var s_raw := float(pl.get("s", 0.0))
				var test_u: Vector3 = pdesc.sample_at(s_raw * 1.8281535648994516)["pos"]
				if Vector2(test_u.x - prev_pos.x, test_u.z - prev_pos.z).length_squared() <= 1225.0:
					s_scale = 1.8281535648994516
				else:
					var test_1: Vector3 = pdesc.sample_at(s_raw)["pos"]
					if Vector2(test_1.x - prev_pos.x, test_1.z - prev_pos.z).length_squared() <= 1225.0:
						s_scale = 1.0
					else:
						s_scale = 0.0
				pl["s_scale"] = s_scale
			if s_scale > 0.0:
				var vel_spd := (pl.get("vel", Vector3.ZERO) as Vector3).length()
				var world_spd := vel_spd if vel_spd > 0.1 else (speed * 1.8281535648994516)
				var prev_s_w := float(pl.get("s", 0.0)) * s_scale
				var s_w_new := prev_s_w + world_spd * dsign * dt
				pl["s"] = s_w_new / s_scale
				var samp: Dictionary = pdesc.sample_at(s_w_new)
				var next_pos: Vector3 = samp["pos"]
				var prev_samp: Dictionary = pdesc.sample_at(prev_s_w)
				var lat := prev_pos - (prev_samp["pos"] as Vector3)
				next_pos += lat
				var tan: Vector3 = samp["tangent"] * dsign
				var next_yaw := atan2(-tan.x, -tan.z) if Vector2(tan.x, tan.z).length_squared() > 1e-6 else prev_yaw
				pl["pos"] = next_pos
				pl["yaw"] = next_yaw
				pl["step_delta"] = next_pos - prev_pos
				pl["yaw_delta"] = wrapf(next_yaw - prev_yaw, -PI, PI)
				pl["vel"] = (next_pos - prev_pos) / dt
				pl["curr_xf"] = Transform3D(Basis(Vector3.UP, next_yaw), next_pos)
				continue

		var vel: Vector3 = pl.get("vel", Vector3.ZERO)
		var step_d: Vector3 = pl.get("step_delta", Vector3.ZERO) if vel.length_squared() < 1e-4 else (vel * dt)
		var npos := prev_pos + step_d
		var yd := float(pl.get("yaw_delta", 0.0))
		var nyaw := wrapf(prev_yaw + yd, -PI, PI)
		pl["pos"] = npos
		pl["yaw"] = nyaw
		pl["step_delta"] = step_d
		pl["curr_xf"] = Transform3D(Basis(Vector3.UP, nyaw), npos)


# ============================================================================
# Projectiles Step & Deflection (delegates 100% to SimProjectileCore)
# ============================================================================

func _step_projectiles(projs: Array, p: Dictionary, p_actor_xf: Transform3D, rig_desc: SimKin.RigKinematicsDesc,
		pw_prev: Transform3D, pw_curr: Transform3D, enemies: Array, enemy_descs: Array, plats: Array,
		cam_pos: Vector3, cam_frustum: PackedFloat32Array, cam_inv_xf: Transform3D, cam_proj: Vector4,
		walls_f32: PackedFloat32Array, solids: Array, bounds: AABB, has_bounds: bool, level_geometry: RefCounted,
		level_kind: String, params: Dictionary, tick_idx: int, trigger_action_id: int, kill_info: Dictionary,
		cam_stationary: bool, rng_box: Array, enemy_env: Dictionary, dt: float) -> void:
	if projs.is_empty():
		return
	var p_seg0: Array = SimKin.blade_segment(pw_prev, rig_desc.blade_span)
	var p_seg1: Array = SimKin.blade_segment(pw_curr, rig_desc.blade_span)
	var guard_up := SimKin._b(p.get("parry_guard_on"), false) or SimKin._b(p.get("intercept_on"), false) \
		or (SimKin._f(p.get("parry_timer"), 0.0) > 0.0 and not SimKin._b(params.get("parry.auto_aim"), true))
	var p_up := p_actor_xf.basis.y.normalized()
	var p_vel_now: Vector3 = p.get("vel", Vector3.ZERO)
	var p_scaled_xf := Transform3D(p_actor_xf.basis.orthonormalized().scaled(rig_desc.rig_scale), p_actor_xf.origin)
	var p_broad_ready := false
	var p_broad_aabb := AABB()
	var pending_counters: Array = []
	var floor_y := bounds.position.y if has_bounds else -10000.0

	for it_v in projs:
		var it := it_v as Dictionary
		if not bool(it.get("alive", true)):
			continue
		if SimKin._b(it.get("defer_step"), false):
			it["defer_step"] = false
			continue

		# 1. Interceptor homing toward reflected projectile via SimProjectileCore
		if SimKin._b(it.get("interceptor"), false) and not SimKin._b(it.get("spent"), false):
			var tid := int(it.get("target_proj_id", 0))
			var tgt := _find_proj_by_id(projs, tid)
			if not tgt.is_empty() and bool(tgt.get("alive", false)) and not SimKin._b(tgt.get("spent"), false):
				var ires := SimProjectileCore.update_interceptor_vel(it, tgt["pos"] as Vector3, tgt["vel"] as Vector3, true)
				if bool(ires.get("clash", false)):
					SimProjectileCore.apply_clash_scatter(it, tgt, ires.get("normal", Vector3.RIGHT) as Vector3, rng_box)
					continue

		# 2. Reflected projectile Galilean homing via SimProjectileCore
		var ridx := int(it.get("refl_target_idx", -1))
		if ridx >= 0 and ridx < enemies.size() and SimKin._s(it.get("owner"), "") == "player" and not SimKin._b(it.get("spent"), false):
			var te: Dictionary = enemies[ridx]
			if bool(te["alive"]):
				var ed_r := int(te.get("desc_idx", 0))
				var edesc_r: SimKin.EnemyKinematicsDesc = enemy_descs[ed_r] if ed_r >= 0 and ed_r < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
				var texf := Transform3D(Basis(Vector3.UP, float(te["yaw"])), te["pos"] as Vector3)
				var aim_r := texf * edesc_r.vision_center_local
				var tvel_r: Vector3 = te.get("vel", Vector3.ZERO)
				var sc_r := int(te.get("stand_car_idx", -1))
				if sc_r >= 0 and sc_r < plats.size():
					var pcar: Dictionary = plats[sc_r]
					SimProjectileCore.update_refl_homing_vel(it, aim_r, tvel_r, dt, true, pcar["prev_xf"] as Transform3D, pcar["curr_xf"] as Transform3D)
				else:
					SimProjectileCore.update_refl_homing_vel(it, aim_r, tvel_r, dt, false)

		# 3. Advance motion & lifetime via SimProjectileCore
		if not SimProjectileCore.advance_projectile_motion(it, dt):
			it["alive"] = false
			continue
		var prev: Vector3 = it["prev"]
		var pos: Vector3 = it["pos"]

		# 4. Terrain / hull raycast via SimProjectileCore (includes #55 space_hull!)
		var thit := SimProjectileCore.check_terrain_geometry(level_geometry, prev, pos)
		if bool(thit["hit"]):
			it["alive"] = false
			continue

		var bolt_r := SimKin._f(it.get("radius"), 0.16)
		var is_shuriken := SimKin._b(it.get("shuriken"), false) or SimKin._s(it.get("kind"), "") == "qi"
		var p_owner := SimKin._s(it.get("owner"), "enemy")
		var spent := SimKin._b(it.get("spent"), false)
		var parry_auto := SimKin._b(params.get("parry.auto_aim"), true)
		var vis_occ := SimKin._b(params.get("rules.vision_occlusion"), false)
		var god_or_invuln := SimKin._b(params.get("rules.god_mode"), false) or SimKin._f(p.get("invuln"), 0.0) > 0.0

		# 5. Enemy projectile vs Player Guard Blade -> Parry Deflection via SimProjectileCore
		if p_owner == "enemy" and not spent and bool(p["alive"]) and guard_up:
			var parried_by_blade := false
			if rig_desc.blade_proxy is BladeProxyClass and not (rig_desc.blade_proxy as BladeProxyClass).pieces.is_empty():
				var sres := BladeProxyClass.segment_vs_proxy_swept(prev, pos, pw_prev, pw_curr, rig_desc.blade_proxy as BladeProxyClass, bolt_r)
				parried_by_blade = bool(sres.get("hit", false))
			else:
				parried_by_blade = _segment_hits_blade_swept(prev, pos, bolt_r + DEFAULT_PARRY_MARGIN, p_seg0[0], p_seg0[1], p_seg1[0], p_seg1[1])
			if not parried_by_blade and (SimKin._b(p.get("intercept_on"), false) or (parry_auto and SimKin._f(p.get("parry_timer"), 0.0) > 0.0)):
				var shot_tid := SimKin._i(p.get("shot_target_id"), 0)
				if shot_tid == 0 or shot_tid == int(it.get("id", 0)):
					var parry_r := minf(SimKin._f(params.get("parry.radius"), 7.0), 2.15)
					var chest := (p["pos"] as Vector3) + p_up * 2.15
					var pair_c := SimCombatCore.seg_seg_closest(prev, pos, chest, chest)
					if (pair_c[0] as Vector3).distance_squared_to(chest) <= parry_r * parry_r:
						parried_by_blade = true
			if parried_by_blade:
				var s_idx := int(it.get("shooter_idx", -1))
				if s_idx < 0 and not enemies.is_empty():
					s_idx = 0
				var act_id := SimKin._i(p.get("parry_action_id"), 0)
				if act_id == 0 and SimKin._sn(p.get("active_action_kind"), &"") == &"parry":
					act_id = SimKin._i(p.get("active_action_id"), 0)
				if act_id == 0:
					act_id = trigger_action_id
				var refl_mult := SimKin._f(params.get("parry.reflect_speed"), 1.5)
				SimPlayerCore.finish_player_parry_pod(p)
				guard_up = false
				if s_idx >= 0 and s_idx < enemies.size():
					var rt_e: Dictionary = enemies[s_idx]
					var rt_ed_idx := int(rt_e.get("desc_idx", 0))
					var rt_edesc: SimKin.EnemyKinematicsDesc = enemy_descs[rt_ed_idx] if rt_ed_idx >= 0 and rt_ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
					var rt_exf := Transform3D(Basis(Vector3.UP, SimKin._f(rt_e.get("yaw"), 0.0)), rt_e["pos"] as Vector3)
					var aim_pt := rt_exf * rt_edesc.vision_center_local
					var tvel: Vector3 = rt_e.get("vel", Vector3.ZERO)
					var track_t := SimKin._i(rt_e.get("stand_car_idx"), -1) >= 0 or SimKin._b(rt_e.get("zero_g_mode"), false) or tvel.length_squared() > 1.0
					SimProjectileCore.compute_reflection(it, p_vel_now, refl_mult, true, aim_pt, tvel, track_t, act_id, tick_idx)
					if track_t:
						it["refl_target_idx"] = s_idx
					var rt_kind := SimKin._s(rt_e.get("kind"), "")
					var rt_eid := SimKin._s(rt_e.get("enemy_id"), "")
					if (rt_kind == "phase" or rt_eid == "shard_phantom") and SimKin._b(rt_e.get("alive"), false) and not SimKin._b(rt_e.get("has_target"), false):
						var rt_on_deck := SimKin._b(rt_e.get("on_deck"), false)
						var pvis_def := SimKin.is_phase_visible_pod(rt_edesc, rt_e["pos"] as Vector3, SimKin._f(rt_e.get("yaw"), 0.0),
							level_kind, cam_pos, cam_frustum, cam_inv_xf, cam_proj, solids, level_geometry, rt_on_deck)
						enemy_env["phase_visible"] = pvis_def
						enemy_env["body_radius"] = rt_edesc.body_radius
						enemy_env["body_height"] = rt_edesc.body_height
						var ev_res: Dictionary = SimEnemyCore.shard_phase_evade(rt_e, enemy_env)
						if SimKin._b(ev_res.get("evaded"), false):
							it["alive"] = false
							continue
					if (rt_kind == "archer" or rt_eid == "wheel_sentry") and SimKin._b(rt_e.get("alive"), false) and SimKin._b(params.get("archer.parry_counter"), true):
						var rt_seen := false
						if cam_stationary and SimKin._b(rt_e.get("has_seen_capture"), false) and (rt_e["pos"] as Vector3).distance_squared_to(rt_e.get("capture_pos", rt_e["pos"]) as Vector3) <= 0.16:
							rt_seen = SimKin._b(rt_e.get("seen_at_capture"), false)
						else:
							rt_seen = SimKin.is_enemy_seen_pod(rt_edesc, rt_e["pos"] as Vector3, SimKin._f(rt_e.get("yaw"), 0.0),
								cam_pos, cam_frustum, walls_f32, _native, vis_occ, cam_inv_xf, cam_proj)
						if rt_seen:
							pending_counters.append({"shooter_idx": s_idx, "target": it})
				else:
					SimProjectileCore.compute_reflection(it, p_vel_now, refl_mult, false, Vector3.ZERO, Vector3.ZERO, false, act_id, tick_idx)
				continue

		# 6. Enemy projectile vs Player Body — unconditional AABB broadphase -> exact mesh fine hit!
		if p_owner == "enemy" and not spent and bool(p["alive"]) and not god_or_invuln:
			if not p_broad_ready:
				p_broad_aabb = SimProjectileCore.compute_world_aabb_pod(p_scaled_xf, rig_desc.exact_mesh_parts)
				p_broad_ready = true
			var phit := SimProjectileCore.check_ranged_hit_exact_pod(
				prev, pos, bolt_r, is_shuriken, p_broad_aabb, p_scaled_xf, rig_desc.exact_mesh_parts, _player_parts)
			if bool(phit.get("hit", false)):
				it["alive"] = false
				SimPlayerCore.apply_player_damage(p, float(it.get("damage", 1.0)), params)
				continue

		# 7. Reflected Player projectile vs Enemies — unconditional AABB broadphase -> exact mesh fine hit!
		if p_owner == "player" and not spent:
			var hit_any := false
			for ei in enemies.size():
				var e: Dictionary = enemies[ei]
				if not bool(e["alive"]):
					continue
				var ek_p := SimKin._s(e.get("kind"), "")
				var ee_p := SimKin._s(e.get("enemy_id"), "")
				if (ek_p == "phase" or ee_p == "shard_phantom") and not SimKin._b(e.get("phase_visible"), true):
					continue
				var ed_idx := int(e.get("desc_idx", 0))
				var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
				var e_scaled_xf := Transform3D(Basis(Vector3.UP, float(e["yaw"])).scaled(edesc.rig_scale), e["pos"] as Vector3)
				var e_broad := SimProjectileCore.compute_world_aabb_pod(e_scaled_xf, edesc.exact_mesh_parts)
				if edesc.exact_mesh_parts.is_empty():
					var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"] as Vector3)
					SimKin.eval_enemy_hit_parts(edesc, exf, _enemy_parts)
				var ehit := SimProjectileCore.check_ranged_hit_exact_pod(
					prev, pos, bolt_r, is_shuriken, e_broad, e_scaled_xf, edesc.exact_mesh_parts, _enemy_parts)
				if bool(ehit.get("hit", false)):
					var c_aid := SimKin._i(it.get("causal_action_id"), 0)
					var c_kind := SimKin._sn(it.get("causal_kind"), &"parry")
					e["last_causal_action_id"] = c_aid
					e["last_causal_kind"] = c_kind
					var verdict := SimCombatCore.evaluate_player_hit_on_target(
						false, false, float(it.get("damage", 1.0)), ee_p, ek_p,
						float(e["hp"]), SimKin._f(e.get("max_hp"), 1.0), SimKin._i(e.get("phase"), 0))
					e["hp"] = float(verdict["new_hp"])
					if bool(verdict["killed"]):
						e["alive"] = false
						var vnorm := (it["vel"] as Vector3).normalized() if (it["vel"] as Vector3).length_squared() > 1e-6 else Vector3.FORWARD
						kill_info["causal_action_id"] = c_aid
						kill_info["kill_cause"] = "projectile_parry" if c_kind == &"parry" else "melee_slash"
						kill_info["kill_pos"] = ehit.get("point", pos)
						kill_info["kill_normal"] = ehit.get("normal", -vnorm)
						kill_info["kill_force"] = vnorm * 24.0
						kill_info["projectile_id"] = int(it.get("id", 0))
						kill_info["deflect_tick"] = int(it.get("deflect_tick", -1))
						kill_info["last_killed_idx"] = ei
					hit_any = true
					break
			if hit_any:
				it["alive"] = false
				continue

		# 8. Ground / 2D wall segment kill check after combat hits via SimProjectileCore
		if SimProjectileCore.check_floor_and_walls_2d(prev, pos, floor_y, [], walls_f32, has_bounds):
			it["alive"] = false
			continue

	# Spawn pending counter-interceptors via SimProjectileCore.predict_intercept_dir
	for req_v in pending_counters:
		var req := req_v as Dictionary
		var sidx := int(req["shooter_idx"])
		var tgt: Dictionary = req["target"]
		if sidx >= 0 and sidx < enemies.size() and bool(tgt.get("alive", false)):
			var arch: Dictionary = enemies[sidx]
			if bool(arch["alive"]):
				var ed_idx := int(arch.get("desc_idx", 0))
				var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
				var exf := Transform3D(Basis(Vector3.UP, float(arch["yaw"])), arch["pos"] as Vector3)
				var muzzle := exf * edesc.muzzle_local
				var cspd := float(params.get("archer.counter_speed", 46.0))
				var hvel: Vector3 = arch.get("vel", Vector3.ZERO)
				var rdir := SimProjectileCore.predict_intercept_dir(muzzle, cspd, tgt["pos"] as Vector3, (tgt["vel"] as Vector3) - hvel)
				var inter := _spawn_sim_proj(projs, muzzle, hvel + rdir * cspd, 0.16, 0.0, "arrow", "enemy", sidx, true)
				inter["target_proj_id"] = int(tgt.get("id", 0))
				inter["rel_speed"] = cspd
				inter["host_vel"] = hvel

	# Pairwise interceptor collision via SimProjectileCore
	for i in projs.size():
		var a: Dictionary = projs[i]
		if not bool(a.get("alive", false)) or not bool(a.get("interceptor", false)) or SimKin._b(a.get("spent"), false):
			continue
		var tid := int(a.get("target_proj_id", 0))
		for j in projs.size():
			if i == j:
				continue
			var b: Dictionary = projs[j]
			if not bool(b.get("alive", false)) or int(b.get("id", 0)) != tid or SimKin._b(b.get("spent"), false):
				continue
			var pair_hit := SimProjectileCore.check_sphere_pair(
				a.get("prev", a["pos"]) as Vector3, a["pos"] as Vector3, maxf(SimKin._f(a.get("radius"), 0.16), 0.45),
				b.get("prev", b["pos"]) as Vector3, b["pos"] as Vector3, maxf(SimKin._f(b.get("radius"), 0.16), 0.45))
			if bool(pair_hit["hit"]):
				SimProjectileCore.apply_clash_scatter(a, b, pair_hit.get("normal", Vector3.RIGHT) as Vector3, rng_box)
				break

	# Compact dead projectiles
	var kept: Array = []
	for it_v in projs:
		if bool((it_v as Dictionary).get("alive", false)):
			kept.append(it_v)
	projs.clear()
	projs.append_array(kept)


func _spawn_sim_proj(projs: Array, pos: Vector3, vel: Vector3, radius: float, damage: float,
		kind: String, owner_tag: String, shooter_idx: int, is_interceptor: bool) -> Dictionary:
	_next_proj_id += 1
	var spd := vel.length()
	var it := {
		"id": _next_proj_id,
		"pos": pos,
		"prev": pos,
		"vel": vel,
		"radius": radius,
		"damage": damage,
		"kind": kind,
		"owner": owner_tag,
		"alive": true,
		"spent": false,
		"life": 4.5,
		"speed0": spd,
		"rel_speed0": spd,
		"refl_rel_speed": spd,
		"refl_target_idx": -1,
		"beam_bolt": false,
		"shuriken": false,
		"interceptor": is_interceptor,
		"target_proj_id": 0,
		"host_vel": Vector3.ZERO,
		"rel_speed": spd,
		"shooter_idx": shooter_idx,
		"causal_action_id": 0,
		"causal_kind": &"",
		"deflect_tick": -1,
	}
	projs.append(it)
	return it


func _find_proj_by_id(projs: Array, pid: int) -> Dictionary:
	for p_v in projs:
		var pd := p_v as Dictionary
		if int(pd.get("id", 0)) == pid:
			return pd
	return {}


static func _segment_hits_blade_swept(p0: Vector3, p1: Vector3, rad: float,
		a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3) -> bool:
	for k in 3:
		var u := float(k) * 0.5
		var sa := a0.lerp(a1, u)
		var sb := b0.lerp(b1, u)
		var pair := SimCombatCore.seg_seg_closest(p0, p1, sa, sb)
		if (pair[0] as Vector3).distance_squared_to(pair[1] as Vector3) <= rad * rad:
			return true
	return false


func cleanup() -> void:
	_native = null
	_player_parts.clear()
	_enemy_parts.clear()
	_tick_states.clear()
