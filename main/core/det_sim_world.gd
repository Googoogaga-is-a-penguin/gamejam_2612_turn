class_name DetSimWorld
extends RefCounted

## True deterministic 2.0 s forward combat rollout (120 ticks at 60 Hz).
## Runs completely off-thread on pure POD snapshots (zero Node, zero GPU, zero SceneTree).

const SimKin = preload("res://core/sim_kinematics.gd")
const SimRngScript = preload("res://core/sim_rng.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const TurnNativeBridgeScript = preload("res://core/turn_native_bridge.gd")
const BladeProxyClass = preload("res://core/blade_proxy.gd")
const SnapScript = preload("res://core/world_snapshot.gd")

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


func _init() -> void:
	_native = TurnNativeBridgeScript.new_instance()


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

	var static_refs: Dictionary = snapshot.static_refs
	var level_kind := SimKin._s(meta.get("level_kind"), SimKin._s(static_refs.get("level_kind"), ""))
	var walls_f32: PackedFloat32Array = static_refs.get("walls_f32", PackedFloat32Array())
	var solids: Array = static_refs.get("solids", [])
	var solids_f32: PackedFloat32Array = static_refs.get("solids_f32", PackedFloat32Array())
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
	var sim_rng_state := SimKin._i(meta.get("rng_state"), 0)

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
	var p_yaw := float(p["yaw"])
	var p_actor_xf := _player_actor_xf(p, zero_g)
	var p_weapon_prev := SimKin.eval_vesper_weapon_xf(rig_desc, p_actor_xf, p["rig_state"])
	var p_weapon_curr := p_weapon_prev
	var cur_cam_pos := cam_pos
	var cur_cam_inv_xf := cam_inv_xf
	var cur_cam_frustum := cam_frustum.duplicate() if not cam_frustum.is_empty() else cam_frustum

	var e_weapon_prevs: Array = []
	for e in enemies:
		var ed_idx := int((e as Dictionary).get("desc_idx", 0))
		var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
		var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
		e_weapon_prevs.append(SimKin.eval_enemy_weapon_xf(edesc, exf, e))

	var kill_info := {
		"causal_action_id": trigger_action_id,
		"kill_cause": "projectile_parry" if action_kind == &"parry" else "melee_slash",
		"kill_pos": Vector3.ZERO,
		"kill_normal": Vector3.UP,
		"kill_force": Vector3.ZERO,
		"projectile_id": 0,
		"deflect_tick": -1,
	}

	for step_i in range(1, MAX_TICKS + 1):
		var tick_idx := start_tick + step_i
		sim_time += SIM_DT

		# 1. Step nearby dynamic traffic platforms
		_step_platforms(plats, traffic_paths, route_paths, SIM_DT)

		# 2. Step Player (post-trigger inputs locked: move_vec=ZERO, dash=false, jump=false, attack=false, parry=false)
		p_weapon_prev = p_weapon_curr
		_step_player(p, plats, projs, rig_desc, zero_g, gravity, solids, solids_f32, arena_bounds, has_bounds, building_boxes, active_params, SIM_DT)
		p_pos = p["pos"]
		p_yaw = float(p["yaw"])
		var cam_dp := p_pos - init_p_pos
		var cam_dp_sq := cam_dp.length_squared()
		if cam_dp_sq > 0.0001:
			cur_cam_pos = cam_pos + cam_dp
			cur_cam_inv_xf = cam_inv_xf * Transform3D(Basis.IDENTITY, -cam_dp)
			for p_i in range(cam_frustum.size() >> 2):
				var o := p_i << 2
				cur_cam_frustum[o + 3] = cam_frustum[o + 3] + cam_frustum[o] * cam_dp.x + cam_frustum[o + 1] * cam_dp.y + cam_frustum[o + 2] * cam_dp.z
		else:
			cur_cam_pos = cam_pos
			cur_cam_inv_xf = cam_inv_xf
			for p_i in range(cam_frustum.size() >> 2):
				var o := p_i << 2
				cur_cam_frustum[o + 3] = cam_frustum[o + 3]
		p_actor_xf = _player_actor_xf(p, zero_g)
		p_weapon_curr = SimKin.eval_vesper_weapon_xf(rig_desc, p_actor_xf, p["rig_state"])
		var p_parts_ready := false

		# 3. Step Enemies (AI, beams, melee attacks, movement)
		for ei in enemies.size():
			var e: Dictionary = enemies[ei]
			if not bool(e["alive"]):
				continue
			var ed_idx := int(e.get("desc_idx", 0))
			var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
			var ew_prev: Transform3D = e_weapon_prevs[ei]
			_step_enemy(e, edesc, ei, p, p_actor_xf, plats, projs, cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj, walls_f32, solids, solids_f32, level_geometry, level_kind, arena_bounds, has_bounds, active_params, tick_idx, SIM_DT)
			var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
			var ew_curr := SimKin.eval_enemy_weapon_xf(edesc, exf, e)
			e_weapon_prevs[ei] = ew_curr

			# Resolve enemy melee / beam hit against player (broadphase distance guard)
			if bool(p["alive"]):
				var d_ep_sq := (e["pos"] as Vector3).distance_squared_to(p_pos)
				if d_ep_sq <= 64.0 or ((edesc.kind == "archer" or edesc.enemy_id == "wheel_sentry") and int(e.get("phase", 0)) == 4):
					if not p_parts_ready:
						SimKin.eval_vesper_hit_parts(rig_desc, p_actor_xf, p["rig_state"], _player_parts)
						p_parts_ready = true
					_resolve_enemy_attack(e, edesc, p, rig_desc, ew_prev, ew_curr, p_weapon_prev, p_weapon_curr, level_geometry, active_params, SIM_DT)

			# Separation between player and enemy
			if bool(p["alive"]) and bool(e["alive"]):
				_separate_player_enemy(p, e, edesc, zero_g)

		# 4. Resolve Player Melee Swing vs Enemies
		var rs_p: Dictionary = p["rig_state"]
		if SimKin._b(p.get("alive"), false) and (SimKin._f(p.get("attack_timer"), 0.0) > 0.0 or SimKin._b(rs_p.get("is_attacking"), false)):
			var at_p := SimKin._f(rs_p.get("attack_time"), 0.0)
			var hf_p := SimKin._f(rs_p.get("attack_hit_from"), 0.0)
			var ht_p := SimKin._f(rs_p.get("attack_hit_to"), 99.0)
			if ht_p <= hf_p or (at_p >= hf_p and at_p <= ht_p):
				_resolve_player_swing(p, rig_desc, p_weapon_prev, p_weapon_curr, enemies, enemy_descs, cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj, walls_f32, level_geometry, active_params, kill_info, cam_dp_sq <= 0.04)

		# 5. Step Projectiles (homing interceptors, parry reflection, body hits, wall hits)
		if not projs.is_empty() and not p_parts_ready:
			var p_up_chk := p_actor_xf.basis.y.normalized()
			var p_mid_chk := p_pos + p_up_chk * 1.85
			for it_chk in projs:
				if SimKin._s((it_chk as Dictionary).get("owner"), "enemy") == "enemy":
					var ipos: Vector3 = (it_chk as Dictionary).get("pos", Vector3.ZERO)
					if ipos.distance_squared_to(p_mid_chk) <= 100.0:
						SimKin.eval_vesper_hit_parts(rig_desc, p_actor_xf, p["rig_state"], _player_parts)
						p_parts_ready = true
						break
		_step_projectiles(projs, p, p_actor_xf, rig_desc, p_weapon_prev, p_weapon_curr, enemies, enemy_descs, plats,
			cur_cam_pos, cur_cam_frustum, cur_cam_inv_xf, cam_proj, walls_f32, solids, arena_bounds, has_bounds, level_geometry, level_kind, active_params, tick_idx, trigger_action_id, kill_info, cam_dp_sq <= 0.04, SIM_DT)

		# Record compact checkpoint for parity & M4 reconciliation
		var target_alive := true
		var e0_pos := Vector3.ZERO
		var e0_vel := Vector3.ZERO
		var e0_hp := 0.0
		if not enemies.is_empty():
			var e0: Dictionary = enemies[0]
			target_alive = bool(e0["alive"])
			e0_pos = e0["pos"]
			e0_vel = e0["vel"]
			e0_hp = float(e0["hp"])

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
			"enemy_alive": target_alive,
			"projectiles_alive": projs.size(),
			"rng_state": sim_rng_state,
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
				"rng_state": sim_rng_state,
				"tick_states": _tick_states.duplicate(),
			}

		# Early exit: target enemy killed while player lives
		if not enemies.is_empty() and not bool((enemies[0] as Dictionary)["alive"]) and bool(p["alive"]):
			var e_dead: Dictionary = enemies[0]
			var c_aid := SimKin._i(e_dead.get("last_causal_action_id"), 0)
			if c_aid == 0:
				c_aid = SimKin._i(kill_info.get("causal_action_id"), 0)
			if c_aid == 0:
				c_aid = trigger_action_id
			var c_kind: StringName = SimKin._sn(e_dead.get("last_causal_kind"), &"")
			var kcause := "projectile_parry" if (c_kind == &"parry" or SimKin._s(kill_info.get("kill_cause"), "") == "projectile_parry") else "melee_slash"
			return {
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
				"rng_state": sim_rng_state,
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
# Player Step (Locked post-trigger inputs)
# ============================================================================

func _step_player(p: Dictionary, plats: Array, projs: Array, rig_desc: SimKin.RigKinematicsDesc,
		zero_g: bool, gravity: float, _solids: Array, solids_f32: PackedFloat32Array,
		bounds: AABB, has_bounds: bool, building_boxes: Array, params: Dictionary, dt: float) -> void:
	var pos: Vector3 = p["pos"]
	var vel: Vector3 = p["vel"]
	var yaw := float(p["yaw"])

	# 1. Galilean carry if standing on a moving platform
	var sc_idx := int(p.get("stand_car_idx", -1))
	if sc_idx >= 0 and sc_idx < plats.size():
		var car: Dictionary = plats[sc_idx]
		var prev_xf: Transform3D = car["prev_xf"]
		var curr_xf: Transform3D = car["curr_xf"]
		if not prev_xf.is_equal_approx(curr_xf):
			var local_p := prev_xf.affine_inverse() * pos
			pos = curr_xf * local_p
			yaw = wrapf(yaw + float(car.get("yaw_delta", 0.0)), -PI, PI)

	# 2. Timers decay
	var dash_t := maxf(0.0, float(p.get("dash_timer", 0.0)) - dt)
	var dash_cd := maxf(0.0, float(p.get("dash_cooldown", 0.0)) - dt)
	var atk_t := maxf(0.0, float(p.get("attack_timer", 0.0)) - dt)
	var atk_cd := maxf(0.0, float(p.get("attack_cd", 0.0)) - dt)
	var parry_t := maxf(0.0, float(p.get("parry_timer", 0.0)) - dt)
	var parry_cd := maxf(0.0, float(p.get("parry_cd", 0.0)) - dt)
	p["dash_timer"] = dash_t
	p["dash_cooldown"] = dash_cd
	p["attack_timer"] = atk_t
	p["attack_cd"] = atk_cd
	p["parry_timer"] = parry_t
	p["parry_cd"] = parry_cd

	# 3. Velocity integration (inputs locked -> horizontal damping / zero-G inertia)
	var bpush: Vector3 = SimKin._v3(p.get("block_push"), Vector3.ZERO)
	if zero_g or bool(p.get("zero_g_mode", false)):
		var zgv: Vector3 = p.get("zero_g_vel", vel)
		pos += zgv * dt
		if bpush.length_squared() > 0.0001:
			pos += bpush * dt
			bpush *= exp(-7.0 * dt)
			if bpush.length() < 0.05:
				bpush = Vector3.ZERO
			p["block_push"] = bpush
		p["zero_g_vel"] = zgv
		p["vel"] = zgv
	else:
		if dash_t > 0.0:
			var ddir: Vector3 = p.get("dash_dir", Vector3.FORWARD)
			var move_spd := float(params.get("move.speed", 14.0))
			var ddur := maxf(float(params.get("dash.duration", 0.28)), 0.01)
			var ddist := float(params.get("dash.distance", 5.484))
			var dt_norm := 1.0 - clampf(dash_t / ddur, 0.0, 1.0)
			var dspeed := move_spd + maxf(ddist / ddur - move_spd, 0.0) * 3.0 * pow(1.0 - dt_norm, 2.0)
			vel.x = ddir.x * dspeed
			vel.z = ddir.z * dspeed
		else:
			var decel := float(params.get("move.decel", 46.07)) if bool(p.get("grounded", true)) else float(params.get("move.air_decel", 3.66))
			vel.x = move_toward(vel.x, 0.0, decel * dt)
			vel.z = move_toward(vel.z, 0.0, decel * dt)

		if not bool(p.get("grounded", true)):
			vel.y -= gravity * dt

		var delta := vel * dt
		if solids_f32.size() > 0 and _native != null and _native.has_method("solve_move_aabb"):
			var next_pos: Vector3 = _native.call("solve_move_aabb", pos, pos + delta, solids_f32, PLAYER_RADIUS, PLAYER_HEIGHT, 0.45)
			pos = next_pos
		else:
			pos += delta

		# Floor / Car Deck landing check
		var landed_car := -1
		for ci in plats.size():
			var car: Dictionary = plats[ci]
			var cxf: Transform3D = car["curr_xf"]
			var dh: Vector2 = car.get("deck_half", Vector2(2.2, 5.0))
			var dy := float(car.get("deck_local_y", car.get("deck_height", 1.4)))
			var lp := cxf.affine_inverse() * pos
			if absf(lp.x) <= dh.x + 0.35 and absf(lp.z) <= dh.y + 0.35 and lp.y >= dy - 0.65 and lp.y <= dy + 0.45 and vel.y <= 0.1:
				lp.y = dy
				pos = cxf * lp
				vel.y = 0.0
				landed_car = ci
				p["grounded"] = true
				break
		if landed_car >= 0:
			p["stand_car_idx"] = landed_car
		else:
			if has_bounds and pos.y <= bounds.position.y + 0.01 and vel.y <= 0.0:
				pos.y = bounds.position.y
				vel.y = 0.0
				p["grounded"] = true
			elif sc_idx >= 0:
				# Check if still on same car
				var car2: Dictionary = plats[sc_idx]
				var lp2 := (car2["curr_xf"] as Transform3D).affine_inverse() * pos
				var dh2: Vector2 = car2.get("deck_half", Vector2(2.2, 5.0))
				var dy2 := float(car2.get("deck_local_y", car2.get("deck_height", 1.4)))
				if absf(lp2.x) <= dh2.x + 0.35 and absf(lp2.z) <= dh2.y + 0.35 and absf(lp2.y - dy2) <= 0.45:
					lp2.y = dy2
					pos = (car2["curr_xf"] as Transform3D) * lp2
					vel.y = 0.0
					p["grounded"] = true
				else:
					p["stand_car_idx"] = -1
					p["grounded"] = false

		# Building box separation (rooftop_parkour: supports both AABB and Dictionary)
		for bb_v in building_boxes:
			var bb := AABB()
			var has_bb := false
			if bb_v is AABB:
				bb = bb_v as AABB
				has_bb = true
			elif bb_v is Dictionary:
				var bd := bb_v as Dictionary
				if bd.get("aabb") is AABB:
					bb = bd["aabb"] as AABB
					has_bb = true
				elif bd.has("cx") and bd.has("cz") and bd.has("hx") and bd.has("hz"):
					var cx_b := SimKin._f(bd.get("cx"), 0.0)
					var cz_b := SimKin._f(bd.get("cz"), 0.0)
					var hx_b := SimKin._f(bd.get("hx"), 0.0)
					var hz_b := SimKin._f(bd.get("hz"), 0.0)
					var y0_b := SimKin._f(bd.get("y0"), -50.0)
					var y1_b := SimKin._f(bd.get("y1"), 200.0)
					bb = AABB(Vector3(cx_b - hx_b, y0_b, cz_b - hz_b), Vector3(hx_b * 2.0, maxf(y1_b - y0_b, 1.0), hz_b * 2.0))
					has_bb = true
			if has_bb and pos.y < bb.end.y - 0.1 and pos.y + PLAYER_HEIGHT > bb.position.y:
				var cx := clampf(pos.x, bb.position.x, bb.end.x)
				var cz := clampf(pos.z, bb.position.z, bb.end.z)
				var dx := pos.x - cx
				var dz := pos.z - cz
				var d2 := dx * dx + dz * dz
				if d2 < PLAYER_RADIUS * PLAYER_RADIUS and d2 > 1e-8:
					var dist := sqrt(d2)
					var push := (PLAYER_RADIUS - dist) / dist
					pos.x += dx * push
					pos.z += dz * push

	if has_bounds:
		pos.x = clampf(pos.x, bounds.position.x + PLAYER_RADIUS, bounds.end.x - PLAYER_RADIUS)
		pos.z = clampf(pos.z, bounds.position.z + PLAYER_RADIUS, bounds.end.z - PLAYER_RADIUS)
	p["pos"] = pos
	p["vel"] = vel
	p["yaw"] = yaw

	# 4. Advance Vesper rig POD timers & attack lunge
	var rs: Dictionary = p["rig_state"]
	if SimKin._b(rs.get("has_swing"), false):
		rs["swing_t"] = SimKin._f(rs.get("swing_t"), 0.0) + dt
	if SimKin._b(rs.get("has_blade_path"), false):
		rs["blade_t"] = SimKin._f(rs.get("blade_t"), 0.0) + dt
	var aname := SimKin._s(rs.get("attack_name"), "")
	if not aname.is_empty() or SimKin._b(rs.get("is_attacking"), false):
		var at0 := SimKin._f(rs.get("attack_time"), 0.0)
		var at := at0 + dt
		var adur := maxf(SimKin._f(rs.get("attack_dur"), 0.36), 0.05)
		var hf := SimKin._f(rs.get("attack_hit_from"), 0.0)
		var ht := maxf(SimKin._f(rs.get("attack_hit_to"), adur), hf + 0.02)
		var lunge_d := SimKin._f(rs.get("lunge_distance"), 0.0)
		if lunge_d > 0.01 and not zero_g and not SimKin._b(p.get("zero_g_mode"), false):
			var l0 := SimKin.eval_vesper_lunge_at(rig_desc, rs, at0)
			var l1 := SimKin.eval_vesper_lunge_at(rig_desc, rs, at)
			var l_step := l1 - l0
			if absf(l_step) > 1e-6:
				var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
				if zero_g and p.get("zero_g_rot") is Basis:
					fwd = -(p["zero_g_rot"] as Basis).orthonormalized().z.normalized()
				pos += fwd * l_step
				if has_bounds:
					pos.x = clampf(pos.x, bounds.position.x + PLAYER_RADIUS, bounds.end.x - PLAYER_RADIUS)
					pos.z = clampf(pos.z, bounds.position.z + PLAYER_RADIUS, bounds.end.z - PLAYER_RADIUS)
				p["pos"] = pos
		if at >= adur:
			rs["attack_name"] = ""
			rs["attack_time"] = 0.0
			rs["is_attacking"] = false
		else:
			rs["attack_time"] = at
			rs["is_attacking"] = true
	# 5. Parry / committed-intercept state machine (mirrors player.gd lines 340-381 & 2200-2241)
	var parry_auto := SimKin._b(params.get("parry.auto_aim"), true)
	var parry_committed := SimKin._b(p.get("parry_committed"), false)
	var inter_on := SimKin._b(p.get("intercept_on"), false)
	var parry_hold := SimKin._f(p.get("parry_hold"), 0.0)
	if parry_committed:
		var still_running := false
		if SimKin._b(rs.get("has_swing"), false):
			var sp_d: Dictionary = rs.get("swing_path", {}) as Dictionary if rs.get("swing_path") is Dictionary else {}
			var sp_dur := SimKin._f(sp_d.get("t_approach"), 0.05) + SimKin._f(sp_d.get("t_strike"), 0.04) + SimKin._f(sp_d.get("t_recover"), 0.14)
			still_running = SimKin._f(rs.get("swing_t"), 0.0) < sp_dur
		elif SimKin._b(rs.get("has_blade_path"), false):
			var bp_d: Dictionary = rs.get("blade_path", {}) as Dictionary if rs.get("blade_path") is Dictionary else {}
			var bp_dur := SimKin._f(bp_d.get("duration"), 0.10)
			if SimKin._f(rs.get("blade_t"), 0.0) < bp_dur:
				still_running = true
			else:
				if parry_hold > 0.0:
					parry_hold = maxf(0.0, parry_hold - dt)
				still_running = parry_hold > 0.0
		else:
			if parry_hold > 0.0:
				parry_hold = maxf(0.0, parry_hold - dt)
			still_running = parry_hold > 0.0
		if not still_running:
			inter_on = false
			parry_committed = false
			parry_hold = 0.0
			parry_t = 0.0
			p["parry_timer"] = 0.0
			p["shot_target_id"] = 0
	elif parry_t > 0.0 and parry_auto and not projs.is_empty():
		var shot_lead := maxf(SimKin._f(params.get("parry.plan_lead"), 0.55), 1.05)
		var reach := SimKin._f(params.get("parry.radius"), 7.0)
		var min_closing := cos(deg_to_rad(clampf(SimKin._f(params.get("parry.arc_deg"), 160.0), 30.0, 360.0)) * 0.5)
		var p_xf_now := _player_actor_xf(p, zero_g)
		var body_up := p_xf_now.basis.y.normalized()
		var chest := pos + body_up * 2.15
		var p_v_now: Vector3 = p.get("vel", Vector3.ZERO)
		var best_eta := INF
		var best_shot_id := 0
		for it_v in projs:
			var it := it_v as Dictionary
			if not SimKin._b(it.get("alive"), true) or SimKin._s(it.get("owner"), "enemy") != "enemy" or SimKin._b(it.get("spent"), false):
				continue
			var v_rel: Vector3 = (it["vel"] as Vector3) - p_v_now
			var sp_rel := v_rel.length()
			if sp_rel < 0.2:
				continue
			var r0: Vector3 = (it["pos"] as Vector3) - chest
			var dist_s := r0.length()
			if dist_s < 0.2 or dist_s > maxf(reach, sp_rel * maxf(shot_lead + 0.10, 0.95)):
				continue
			var vdir := v_rel / sp_rel
			var closing := -vdir.dot(r0 / dist_s)
			if closing <= 0.0 or (dist_s > 3.5 and closing < min_closing):
				continue
			var t_cpa := clampf(-r0.dot(v_rel) / (sp_rel * sp_rel), 0.0, 2.0)
			if (r0 + v_rel * t_cpa).length() > 3.2:
				continue
			var d_tgt := clampf(dist_s - 0.5, 1.15, minf(reach, 1.55))
			var bq := r0.dot(vdir)
			var cq := dist_s * dist_s - d_tgt * d_tgt
			var disc := bq * bq - cq
			var s_len := t_cpa * sp_rel if dist_s <= d_tgt else (maxf(-bq - sqrt(disc), 0.0) if disc >= 0.0 else maxf(-bq, 0.0))
			var eta_s := s_len / sp_rel
			if eta_s <= shot_lead and eta_s < best_eta:
				best_eta = eta_s
				best_shot_id = int(it.get("id", 0))
		if best_shot_id != 0:
			inter_on = true
			parry_committed = true
			parry_hold = clampf(best_eta + 0.26, 0.24, 1.05)
			parry_t = 0.0
			p["parry_timer"] = 0.0
			p["parry_kind"] = &"shot"
			p["shot_target_id"] = best_shot_id

	p["parry_committed"] = parry_committed
	p["intercept_on"] = inter_on
	p["parry_hold"] = parry_hold
	var guard_on := inter_on or (parry_t > 0.0 and not parry_auto)
	rs["guard_up"] = guard_on
	p["parry_guard_on"] = guard_on
	p["parry_active"] = guard_on or parry_t > 0.0


# ============================================================================
# Enemy AI Step (POD mirrors of ArcSentinel, WheelSentry, MechDuelist, ShardPhantom, PhaseBoss)
# ============================================================================

func _step_enemy(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, ei: int, p: Dictionary,
		p_actor_xf: Transform3D, plats: Array, projs: Array, cam_pos: Vector3, cam_frustum: PackedFloat32Array,
		cam_inv_xf: Transform3D, cam_proj: Vector4, _walls_f32: PackedFloat32Array, solids: Array,
		_solids_f32: PackedFloat32Array, level_geometry: RefCounted, level_kind: String, bounds: AABB, has_bounds: bool,
		params: Dictionary, _tick_idx: int, dt: float) -> void:
	# Carry if riding a car
	var sc_idx := int(e.get("stand_car_idx", -1))
	if sc_idx >= 0 and sc_idx < plats.size():
		var car: Dictionary = plats[sc_idx]
		var prev_xf: Transform3D = car["prev_xf"]
		var curr_xf: Transform3D = car["curr_xf"]
		if not prev_xf.is_equal_approx(curr_xf):
			e["pos"] = curr_xf * (prev_xf.affine_inverse() * (e["pos"] as Vector3))
			e["yaw"] = wrapf(float(e["yaw"]) + float(car.get("yaw_delta", 0.0)), -PI, PI)

	var kind := SimKin._s(e.get("kind"), edesc.kind)
	var eid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)
	var p_pos: Vector3 = p["pos"]
	var p_vel: Vector3 = p["vel"]
	var p_up := p_actor_xf.basis.y.normalized()

	if kind == "archer" or eid == "wheel_sentry":
		_step_wheel_sentry(e, edesc, ei, p_pos, p_vel, p_up, projs, bounds, has_bounds, params, dt)
	elif kind == "phase" or eid == "shard_phantom":
		_step_shard_phantom(e, edesc, ei, p_pos, p_vel, projs, cam_pos, cam_frustum, cam_inv_xf, cam_proj, solids, level_geometry, level_kind, params, dt)
	elif kind == "duelist" or eid == "mech_duelist":
		_step_mech_duelist(e, edesc, p_pos, p_vel, plats, bounds, has_bounds, dt)
	elif kind == "boss" or eid == "phase_boss":
		_step_phase_boss(e, p_pos, bounds, has_bounds, dt)
	else:
		_step_arc_sentinel(e, edesc, p_pos, p_vel, bounds, has_bounds, params, dt)


func _step_wheel_sentry(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, ei: int,
		p_pos: Vector3, p_vel: Vector3, p_up: Vector3, projs: Array, bounds: AABB, has_bounds: bool, params: Dictionary, dt: float) -> void:
	# Phases: 0=PATROL, 1=BRAKE, 2=LIGHT, 3=CHARGE, 4=FIRING, 5=RECOVERY
	e["guard_broken"] = maxf(0.0, float(e.get("guard_broken", 0.0)) - dt)
	var phase := int(e.get("phase", 0))
	var page := float(e.get("phase_age", 0.0)) + dt
	e["phase_age"] = page
	var e_pos: Vector3 = e["pos"]
	var e_vel: Vector3 = e["vel"]
	var to_p := p_pos - e_pos
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var aim_yaw := atan2(-flat.x, -flat.z) if dist > 1e-4 else float(e["yaw"])

	var zg := SimKin._b(e.get("zero_g_mode"), false)
	if zg:
		var zg_vel: Vector3 = e.get("zero_g_vel", e_vel)
		var target_pt := p_pos + p_up * 2.15
		var to_3d := target_pt - e_pos
		var d3 := to_3d.length()
		var dir3 := to_3d / maxf(d3, 0.001)
		var cd_zg := maxf(0.0, float(e.get("fire_cd", 0.95)) - dt)
		e["fire_cd"] = cd_zg
		if phase == 0 or phase == 2:
			# Live wheel_sentry_enemy.gd: both PATROL (0) and LIGHT (2) call _navigate_zero_g(dt)
			var keep := float(params.get("archer.keep_dist", 19.9)) * 1.45
			var tang := dir3.cross(Vector3.UP)
			if tang.length_squared() < 0.01:
				tang = dir3.cross(Vector3.RIGHT)
			var orbit_dir := SimKin._f(e.get("zg_orbit_dir"), float(e.get("strafe", 1.0)))
			tang = tang.normalized() * orbit_dir
			var radial := 0.0
			if d3 > keep * 1.18:
				radial = 1.0
			elif d3 < keep * 0.82:
				radial = -1.15
			var bob_t := SimKin._f(e.get("zero_g_bob_t"), 0.0) + dt
			e["zero_g_bob_t"] = bob_t
			var slot_ph := float(maxi(SimKin._i(e.get("slot_idx"), 0), 0) % 17)
			var vert_bob := sin(bob_t * 1.8 + slot_ph) * 0.35
			var desired_dir := (dir3 * radial + tang * 0.85 + Vector3.UP * vert_bob).normalized()
			var max_spd := 10.0 if d3 > keep * 1.4 else 7.0
			var desired_zg := desired_dir * max_spd
			var accel := (desired_zg - zg_vel).limit_length(14.0)
			zg_vel += accel * dt
			var prev_c := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			e_pos += zg_vel * dt
			var cur_c := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			var p_c := p_pos + Vector3.UP * 1.85
			var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c, ActorSep.PLAYER_RADIUS + edesc.body_radius + 0.1)
			if not safe_c.is_equal_approx(cur_c):
				e_pos += safe_c - cur_c
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c, p_c)
			if dist > 1e-4:
				e["yaw"] = rotate_toward(float(e["yaw"]), atan2(-dir3.x, -dir3.z), 6.5 * dt)
			var rs_w := SimRngScript.step_state(SimKin._i(e.get("rng_state"), 0x24E15E77))
			e["rng_state"] = rs_w
			if SimRngScript.randf_from_state(rs_w) < dt * 0.32:
				e["zg_orbit_dir"] = -orbit_dir
			if phase == 0 and d3 < 320.0:
				var lc := int(e.get("light_count", 0))
				var wants_beam := d3 >= 6.95 and lc >= 12 and cd_zg <= 0.0
				var wants_light := lc < 12 and cd_zg <= 0.0
				if wants_beam:
					e["phase"] = 3
					e["phase_age"] = 0.0
					e["beam_hit"] = false
					e["has_beam"] = true
					var exf_b := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e_pos)
					e["beam_start"] = exf_b * edesc.muzzle_local
					e["beam_dir"] = (target_pt - (e["beam_start"] as Vector3)).normalized()
				elif wants_light:
					e["light_duration"] = 0.14
					e["phase"] = 2
					e["phase_age"] = 0.0
			elif phase == 2:
				var ldur := maxf(SimKin._f(e.get("light_duration"), 0.14), 0.05)
				if page >= ldur:
					var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e_pos)
					var muzzle := exf * edesc.muzzle_local
					var spd := maxf(float(params.get("archer.arrow_speed", 30.0)), 76.0)
					var dmg := float(params.get("archer.arrow_damage", 1.0))
					var dir := _predict_intercept_dir(muzzle, spd, target_pt, p_vel)
					var sh_it := _spawn_sim_proj(projs, muzzle, dir * spd, 0.16, dmg, "arrow", "enemy", ei, false)
					sh_it["beam_bolt"] = true
					e["light_count"] = int(e.get("light_count", 0)) + 1
					e["fire_cd"] = 0.193
					e["phase"] = 0
					e["phase_age"] = 0.0
		elif phase == 3: # CHARGE in zero-G
			zg_vel += (-zg_vel * 8.0) * dt
			var step_d := zg_vel * dt
			e_pos += step_d
			if SimKin._b(e.get("has_beam"), false):
				e["beam_start"] = (e.get("beam_start", e_pos) as Vector3) + step_d
			if page >= 0.925:
				e["light_count"] = 0
				e["phase"] = 4
				e["phase_age"] = 0.0
				e["beam_hit"] = false
		elif phase == 4: # FIRING in zero-G (1.65s slow-tracking beam)
			if SimKin._b(e.get("has_beam"), false):
				var bstart: Vector3 = e.get("beam_start", e_pos)
				var want_d := (target_pt - bstart).normalized()
				var cur_d := (e.get("beam_dir", want_d) as Vector3).normalized()
				var ang := cur_d.angle_to(want_d)
				if ang > 0.0005:
					var frac := clampf((0.24 * dt) / ang, 0.0, 1.0)
					var ax := cur_d.cross(want_d)
					e["beam_dir"] = cur_d.rotated(ax.normalized(), ang * frac).normalized() if ax.length_squared() > 1e-6 else want_d
			if page >= 1.65:
				e["phase"] = 5
				e["phase_age"] = 0.0
				e["fire_cd"] = 2.65
		elif phase == 5: # RECOVERY
			if page >= 0.34:
				e["phase"] = 0
				e["phase_age"] = 0.0
		elif phase == 1: # BRAKE fallback
			zg_vel += (-zg_vel * 8.0) * dt
			e_pos += zg_vel * dt
			if page >= 0.37:
				e["phase"] = 3
				e["phase_age"] = 0.0
		e["zero_g_vel"] = zg_vel
		e["vel"] = zg_vel
		e["pos"] = e_pos
		return

	if phase == 0: # PATROL
		var cd := maxf(0.0, float(e.get("fire_cd", 0.95)) - dt)
		e["fire_cd"] = cd
		var strafe := float(e.get("strafe", 1.0))
		var desired_speed := float(params.get("archer.speed", 4.4))
		if dist < 8.5:
			var away := -flat.normalized() if dist > 0.1 else Vector3.BACK
			e_vel = e_vel.move_toward(away * desired_speed, 24.0 * dt)
		elif dist > 18.0:
			e_vel = e_vel.move_toward(flat.normalized() * desired_speed, 24.0 * dt)
		else:
			var tan := Vector3(-flat.z, 0.0, flat.x).normalized() * strafe
			e_vel = e_vel.move_toward(tan * desired_speed * 0.65, 20.0 * dt)
		e_pos += e_vel * dt
		e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 5.0 * dt))
		if cd <= 0.0 and dist > 2.2:
			var lc0 := int(e.get("light_count", 0))
			if lc0 >= 2:
				e["phase"] = 1 # BRAKE -> CHARGE
			else:
				e["light_duration"] = maxf(0.05, float(params.get("archer.telegraph", 0.55)))
				e["phase"] = 2 # LIGHT
			e["phase_age"] = 0.0
	elif phase == 1: # BRAKE
		e_vel = e_vel.move_toward(Vector3.ZERO, 68.0 * dt)
		e_pos += e_vel * dt
		e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 7.0 * dt))
		if page >= 0.37:
			e["phase"] = 3 # CHARGE
			e["phase_age"] = 0.0
	elif phase == 2: # LIGHT
		e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 8.0 * dt))
		var ldur_g := maxf(SimKin._f(e.get("light_duration"), float(params.get("archer.telegraph", 0.55))), 0.05)
		if page >= ldur_g:
			var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e_pos)
			var muzzle := exf * edesc.muzzle_local
			var spd := float(params.get("archer.arrow_speed", 30.0))
			var dmg := float(params.get("archer.arrow_damage", 1.0))
			var aim_pt := p_pos + Vector3.UP * 2.15
			var dir := _predict_intercept_dir(muzzle, spd, aim_pt, p_vel - e_vel)
			var sh_g := _spawn_sim_proj(projs, muzzle, dir * spd, 0.16, dmg, "arrow", "enemy", ei, false)
			sh_g["beam_bolt"] = true
			e["light_count"] = int(e.get("light_count", 0)) + 1
			e["phase"] = 0
			e["phase_age"] = 0.0
			e["fire_cd"] = float(params.get("archer.fire_interval", 2.4))
	elif phase == 3: # CHARGE
		e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 4.0 * dt))
		if page >= 0.925:
			e["light_count"] = 0
			e["phase"] = 4 # FIRING
			e["phase_age"] = 0.0
			e["beam_hit"] = false
	elif phase == 4: # FIRING
		if page >= 0.76:
			e["phase"] = 5 # RECOVERY
			e["phase_age"] = 0.0
			e["fire_cd"] = 2.65
	elif phase == 5: # RECOVERY
		if page >= 0.34:
			e["phase"] = 0
			e["phase_age"] = 0.0

	if has_bounds:
		e_pos.x = clampf(e_pos.x, bounds.position.x + edesc.body_radius, bounds.end.x - edesc.body_radius)
		e_pos.z = clampf(e_pos.z, bounds.position.z + edesc.body_radius, bounds.end.z - edesc.body_radius)
	e["pos"] = e_pos
	e["vel"] = e_vel


func _step_arc_sentinel(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, p_pos: Vector3,
		p_vel: Vector3, bounds: AABB, has_bounds: bool, params: Dictionary, dt: float) -> void:
	e["guard_broken"] = maxf(0.0, float(e.get("guard_broken", 0.0)) - dt)
	var atk_cd := maxf(0.0, float(e.get("attack_cd", 0.0)) - dt)
	e["attack_cd"] = atk_cd
	var e_pos: Vector3 = e["pos"]
	var to_p := p_pos - e_pos

	if SimKin._b(e.get("zero_g_mode"), false):
		var zg_vel: Vector3 = e.get("zero_g_vel", Vector3.ZERO)
		var d3 := to_p.length()
		var dir3 := to_p / maxf(d3, 0.001)
		var desired_yaw := atan2(dir3.x, dir3.z)
		e["yaw"] = rotate_toward(float(e["yaw"]), desired_yaw, dt * 8.5)
		var clip_zg := SimKin._s(e.get("clip"), "idle")
		var is_idle_run := (clip_zg == "idle" or clip_zg == "run" or clip_zg.is_empty())
		if is_idle_run:
			var rel_close := maxf(0.0, (zg_vel - p_vel).dot(dir3))
			var windup_lead := clampf(rel_close * 0.28, 0.0, 8.5)
			var swing_trigger_dist := 3.6 + windup_lead
			if d3 <= swing_trigger_dist and atk_cd <= 0.0:
				var atk_serial := SimKin._i(e.get("atk_serial"), 0) + 1
				e["atk_serial"] = atk_serial
				var next_clip := "attack2" if (atk_serial % 2 == 0) else "attack1"
				e["clip"] = next_clip
				e["clip_time"] = 0.0
				e["attack_hit_swing"] = false
				var c_dur := 0.90
				if edesc.contact_windows.has(next_clip):
					var cw_n: Dictionary = edesc.contact_windows[next_clip] as Dictionary
					c_dur = SimKin._f(cw_n.get("duration"), 0.90)
					e["attack_hit_from"] = SimKin._f(cw_n.get("hit_from"), c_dur * 0.30)
					e["attack_hit_to"] = SimKin._f(cw_n.get("hit_to"), c_dur * 0.87)
				e["attack_cd"] = c_dur + 0.36
				clip_zg = next_clip
				is_idle_run = false
			else:
				var lead_t := clampf(d3 / 78.0, 0.0, 0.55)
				var intercept := (p_pos + p_vel * lead_t) - e_pos
				var idir := intercept.normalized() if intercept.length_squared() > 0.001 else dir3
				var max_spd := 70.0 if d3 > 16.0 else 36.0
				var desired_vel := idir * max_spd
				zg_vel += (desired_vel - zg_vel).limit_length(155.0) * dt
				if clip_zg != "run":
					e["clip"] = "run"
		if not is_idle_run:
			var ct_zg := float(e.get("clip_time", 0.0)) + dt
			e["clip_time"] = ct_zg
			var is_atk_zg := (clip_zg == "attack1" or clip_zg == "attack2")
			var cw := edesc.contact_windows.get(clip_zg, {}) as Dictionary if edesc.contact_windows.get(clip_zg) is Dictionary else {}
			var dur_zg := SimKin._f(cw.get("duration"), 0.90 if is_atk_zg else 0.55)
			var hf_zg := SimKin._f(cw.get("hit_from"), SimKin._f(e.get("attack_hit_from"), dur_zg * 0.30))
			var rem_windup := hf_zg - ct_zg
			var want_vel := p_vel
			if is_atk_zg and rem_windup > 0.02:
				var strike_spot := p_pos + p_vel * rem_windup - dir3 * 2.25
				var rel_want := ((strike_spot - e_pos) / rem_windup - p_vel).limit_length(36.0)
				want_vel = p_vel + rel_want
			else:
				want_vel = p_vel + dir3 * clampf((d3 - 2.15) * 6.0, -8.0, 8.0)
			zg_vel += (want_vel - zg_vel).limit_length(320.0) * dt
			if d3 < 2.2:
				var close_v := (zg_vel - p_vel).dot(dir3)
				if close_v > 0.0:
					zg_vel -= dir3 * close_v
			if ct_zg >= dur_zg:
				e["clip"] = "idle"
				e["clip_time"] = 0.0
				e["attack_hit_swing"] = false
		var prev_c_a := e_pos + Vector3.UP * (edesc.body_height * 0.5)
		e_pos += zg_vel * dt
		var cur_c_a := e_pos + Vector3.UP * (edesc.body_height * 0.5)
		var p_c_a := p_pos + Vector3.UP * 1.85
		var safe_c_a := ActorSep.slide_around_3d(prev_c_a, cur_c_a, p_c_a, ActorSep.PLAYER_RADIUS + edesc.body_radius + 0.1)
		if not safe_c_a.is_equal_approx(cur_c_a):
			e_pos += safe_c_a - cur_c_a
			zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c_a, p_c_a)
		e["zero_g_vel"] = zg_vel
		e["vel"] = zg_vel
		e["pos"] = e_pos
		return

	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var aim_yaw := atan2(flat.x, flat.z) if dist > 1e-4 else float(e["yaw"])
	e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 6.0 * dt))

	var clip := SimKin._s(e.get("clip"), "")
	if clip == "attack1" or clip == "attack2":
		var ct := float(e.get("clip_time", 0.0)) + dt
		e["clip_time"] = ct
		var cw_g := edesc.contact_windows.get(clip, {}) as Dictionary if edesc.contact_windows.get(clip) is Dictionary else {}
		var dur_g := SimKin._f(cw_g.get("duration"), 0.90)
		if ct >= dur_g:
			e["clip"] = "idle"
			e["clip_time"] = 0.0
			e["attack_hit_swing"] = false
			e["attack_cd"] = dur_g + 0.43
	elif clip == "block":
		var ct_b := float(e.get("clip_time", 0.0)) + dt
		e["clip_time"] = ct_b
		if ct_b >= 0.55:
			e["clip"] = "idle"
			e["clip_time"] = 0.0
	else:
		var move_spd := minf(float(params.get("mob.speed", 8.8)), 8.0)
		var e_fwd := Vector3(sin(float(e["yaw"])), 0.0, cos(float(e["yaw"])))
		if dist > 2.65 and (dist < 1e-4 or (flat / dist).dot(e_fwd) >= 0.25):
			var vel := flat.normalized() * move_spd
			e_pos += vel * dt
			e["vel"] = vel
		else:
			e["vel"] = Vector3.ZERO
		if dist <= 3.25 and atk_cd <= 0.0:
			e["clip"] = "attack1"
			e["clip_time"] = 0.0
			e["attack_hit_swing"] = false
			if edesc.contact_windows.has("attack1"):
				var cw1: Dictionary = edesc.contact_windows["attack1"] as Dictionary
				e["attack_hit_from"] = SimKin._f(cw1.get("hit_from"), 0.27)
				e["attack_hit_to"] = SimKin._f(cw1.get("hit_to"), 0.78)

	if has_bounds:
		e_pos.x = clampf(e_pos.x, bounds.position.x + edesc.body_radius, bounds.end.x - edesc.body_radius)
		e_pos.z = clampf(e_pos.z, bounds.position.z + edesc.body_radius, bounds.end.z - edesc.body_radius)
	e["pos"] = e_pos


func _step_mech_duelist(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, p_pos: Vector3,
		p_vel: Vector3, _plats: Array, bounds: AABB, has_bounds: bool, dt: float) -> void:
	e["guard_broken"] = maxf(0.0, float(e.get("guard_broken", 0.0)) - dt)
	e["sequence_t"] = float(e.get("sequence_t", 0.0)) + dt
	e["blink_cd"] = maxf(0.0, float(e.get("blink_cd", 0.0)) - dt)
	var atk_cd := maxf(0.0, float(e.get("attack_cd", 0.0)) - dt)
	e["attack_cd"] = atk_cd
	var phase := int(e.get("phase", 0))
	var page := float(e.get("phase_age", 0.0)) + dt
	e["phase_age"] = page
	if phase == 1 and page >= 0.35:
		e["phase"] = 2
		e["phase_age"] = 0.0
	elif phase == 2 and page >= 0.90:
		e["phase"] = 3
		e["phase_age"] = 0.0

	var e_pos: Vector3 = e["pos"]
	var to_p := p_pos - e_pos

	if SimKin._b(e.get("zero_g_mode"), false):
		var zg_vel: Vector3 = e.get("zero_g_vel", Vector3.ZERO)
		var d3 := to_p.length()
		var dir3 := to_p / maxf(d3, 0.001)
		var p_c_d := p_pos + Vector3.UP * 1.85
		var min_sep_d := ActorSep.PLAYER_RADIUS + edesc.body_radius + 0.1
		if not SimKin._b(e.get("zg_opening_done"), false):
			if d3 <= 135.0:
				var ot := SimKin._f(e.get("zg_opening_t"), 0.0) + dt
				e["zg_opening_t"] = ot
				var lead_v := (p_pos + p_vel * clampf(d3 / 98.0, 0.0, 0.45)) - e_pos
				var lead_dir := lead_v.normalized() if lead_v.length_squared() > 1e-6 else dir3
				zg_vel += (lead_dir * 98.0 - zg_vel).limit_length(250.0) * dt
				var prev_c := e_pos + Vector3.UP * (edesc.body_height * 0.5)
				e_pos += zg_vel * dt
				var cur_c := e_pos + Vector3.UP * (edesc.body_height * 0.5)
				var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c_d, min_sep_d)
				if not safe_c.is_equal_approx(cur_c):
					e_pos += safe_c - cur_c
					zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c, p_c_d)
				e["yaw"] = rotate_toward(float(e["yaw"]), atan2(-dir3.x, -dir3.z), 12.0 * dt)
				var open_close := maxf(0.0, (zg_vel - p_vel).dot(dir3))
				if d3 <= 4.4 + clampf(open_close * 0.30, 0.0, 15.0) or ot >= 1.15:
					e["zg_opening_done"] = true
					e["phase"] = 3
					e["duel_normal_active"] = true
					e["duel_normal_time"] = 0.0
					e["clip"] = "slash"
					e["clip_time"] = 0.0
					e["attack_hit_swing"] = false
			else:
				zg_vel += (-zg_vel * 2.0) * dt
				var prev_ci := e_pos + Vector3.UP * (edesc.body_height * 0.5)
				e_pos += zg_vel * dt
				var cur_ci := e_pos + Vector3.UP * (edesc.body_height * 0.5)
				var safe_ci := ActorSep.slide_around_3d(prev_ci, cur_ci, p_c_d, min_sep_d)
				if not safe_ci.is_equal_approx(cur_ci):
					e_pos += safe_ci - cur_ci
					zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_ci, p_c_d)
		elif SimKin._b(e.get("duel_normal_active"), false) or SimKin._s(e.get("clip"), "") == "slash":
			var nt := SimKin._f(e.get("duel_normal_time"), SimKin._f(e.get("clip_time"), 0.0)) + dt * 2.0
			e["duel_normal_time"] = nt
			e["clip_time"] = nt
			var w_end := SimKin._f(e.get("duel_normal_windup"), 0.30)
			var rem_w := w_end - nt
			var want_v := p_vel
			if rem_w > 0.02:
				var strike_spot := p_pos + p_vel * rem_w - dir3 * 3.1
				want_v = ((strike_spot - e_pos) / rem_w).limit_length(82.0)
			else:
				want_v = p_vel + dir3 * clampf((d3 - 2.9) * 4.5, -6.0, 10.0)
			zg_vel += (want_v - zg_vel).limit_length(210.0) * dt
			var prev_c2 := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			e_pos += zg_vel * dt
			var cur_c2 := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			var safe_c2 := ActorSep.slide_around_3d(prev_c2, cur_c2, p_c_d, min_sep_d)
			if not safe_c2.is_equal_approx(cur_c2):
				e_pos += safe_c2 - cur_c2
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c2, p_c_d)
			e["yaw"] = rotate_toward(float(e["yaw"]), atan2(-dir3.x, -dir3.z), 10.0 * dt)
			if nt >= 0.72:
				e["duel_normal_active"] = false
				e["clip"] = ""
				e["clip_time"] = 0.0
		else:
			var lead_v2 := (p_pos + p_vel * clampf(d3 / 84.0, 0.0, 0.50)) - e_pos
			var lead_dir2 := lead_v2.normalized() if lead_v2.length_squared() > 1e-6 else dir3
			var max_spd := 84.0 if d3 > 14.0 else 64.0
			zg_vel += (lead_dir2 * max_spd - zg_vel).limit_length(175.0) * dt
			var prev_c3 := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			e_pos += zg_vel * dt
			var cur_c3 := e_pos + Vector3.UP * (edesc.body_height * 0.5)
			var safe_c3 := ActorSep.slide_around_3d(prev_c3, cur_c3, p_c_d, min_sep_d)
			if not safe_c3.is_equal_approx(cur_c3):
				e_pos += safe_c3 - cur_c3
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c3, p_c_d)
			e["yaw"] = rotate_toward(float(e["yaw"]), atan2(-dir3.x, -dir3.z), 10.0 * dt)
			var rel_close2 := maxf(0.0, (zg_vel - p_vel).dot(dir3))
			if d3 <= 4.4 + clampf(rel_close2 * 0.30, 0.0, 14.0):
				e["duel_normal_active"] = true
				e["duel_normal_time"] = 0.0
				e["clip"] = "slash"
				e["clip_time"] = 0.0
				e["attack_hit_swing"] = false
		e["zero_g_vel"] = zg_vel
		e["vel"] = zg_vel
		e["pos"] = e_pos
		return

	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var aim_yaw := atan2(-flat.x, -flat.z) if dist > 1e-4 else float(e["yaw"])
	e["yaw"] = lerp_angle(float(e["yaw"]), aim_yaw, minf(1.0, 6.5 * dt))

	if dist > 3.1:
		var vel := flat.normalized() * 10.2
		e_pos += vel * dt
		e["vel"] = vel
	else:
		e["vel"] = Vector3.ZERO
		if atk_cd <= 0.0:
			e["clip"] = "slash"
			e["clip_time"] = 0.0
			e["attack_hit_swing"] = false
			e["attack_cd"] = 1.15
	if SimKin._s(e.get("clip"), "") == "slash":
		e["clip_time"] = float(e.get("clip_time", 0.0)) + dt * 2.0
		if float(e["clip_time"]) >= 0.72:
			e["clip"] = ""
			e["clip_time"] = 0.0
	if has_bounds:
		e_pos.x = clampf(e_pos.x, bounds.position.x + edesc.body_radius, bounds.end.x - edesc.body_radius)
		e_pos.z = clampf(e_pos.z, bounds.position.z + edesc.body_radius, bounds.end.z - edesc.body_radius)
	e["pos"] = e_pos


func _step_shard_phantom(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, ei: int,
		p_pos: Vector3, _p_vel: Vector3, projs: Array, cam_pos: Vector3, cam_frustum: PackedFloat32Array,
		cam_inv_xf: Transform3D, cam_proj: Vector4, solids: Array, level_geometry: RefCounted,
		level_kind: String, params: Dictionary, dt: float) -> void:
	e["guard_broken"] = maxf(0.0, float(e.get("guard_broken", 0.0)) - dt)
	var ped := maxf(0.0, float(e.get("phase_evade_cd", 0.0)) - dt)
	e["phase_evade_cd"] = ped
	var cd := maxf(0.0, float(e.get("fire_cd", 1.1)) - dt)
	e["fire_cd"] = cd
	var zg := SimKin._b(e.get("zero_g_mode"), false)

	# 1. Dispersed / flying to target_pos (_has_target == true)
	if SimKin._b(e.get("has_target"), false):
		var pt := float(e.get("phase_age", 0.0)) - dt
		e["phase_age"] = pt
		e["phase_visible"] = false
		if pt <= 0.0:
			e["has_target"] = false
			e["phase_age"] = 0.0
			var tpos: Vector3 = SimKin._v3(e.get("target_pos"), e["pos"] as Vector3)
			var min_sep := PLAYER_RADIUS + edesc.body_radius
			var off := tpos - p_pos
			if zg:
				if off.length() < min_sep:
					tpos = p_pos + (off.normalized() if off.length_squared() > 1e-6 else Vector3.BACK) * (min_sep + 0.25)
			else:
				var flat_o := Vector2(off.x, off.z)
				if flat_o.length() < min_sep and absf(off.y) < edesc.body_height:
					var bdir := Vector3(flat_o.x, 0.0, flat_o.y).normalized() if flat_o.length_squared() > 1e-6 else Vector3.BACK
					tpos = Vector3(p_pos.x + bdir.x * (min_sep + 0.25), tpos.y, p_pos.z + bdir.z * (min_sep + 0.25))
			e["pos"] = tpos
			# Reform takes reform_time*1.1 + 0.08 (~0.795s) before rig.is_assembled() becomes true
			e["reform_rem"] = 0.795
			e["phase_evade_cd"] = 7.6 if zg else 2.6
		return

	# 2. Reforming (not _has_target, but not yet assembled -> untargetable & cannot attack)
	var ref_rem := SimKin._f(e.get("reform_rem"), 0.0)
	if not SimKin._b(e.get("phase_visible"), true):
		if ref_rem > 0.0:
			ref_rem = maxf(0.0, ref_rem - dt)
			e["reform_rem"] = ref_rem
			if ref_rem <= 0.0:
				e["phase_visible"] = true
			return
		var pt_legacy := float(e.get("phase_age", 0.0)) - dt
		e["phase_age"] = pt_legacy
		if pt_legacy <= 0.0:
			e["phase_visible"] = true
			e["phase_age"] = 0.0
		return

	# 3. Assembled state (mirrors shard_encounter.gd:200-236)
	var e_pos: Vector3 = e["pos"]
	var to_p := p_pos - e_pos
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	if flat.length_squared() > 0.01:
		e["yaw"] = rotate_toward(float(e["yaw"]), atan2(flat.x, flat.z), 5.5 * dt)

	var clip := SimKin._s(e.get("clip"), "idle")
	if clip == "attack":
		var ct := SimKin._f(e.get("clip_time"), 0.0) + dt
		e["clip_time"] = ct
		if SimKin._b(e.get("shot_pending"), false) and ct >= 0.46:
			e["shot_pending"] = false
			var origin := e_pos + Vector3.UP * 2.4
			var aim := p_pos + Vector3.UP * 1.8
			var sdir := (aim - origin).normalized() if aim.distance_squared_to(origin) > 1e-6 else Vector3.FORWARD
			var spd := float(params.get("archer.arrow_speed", 30.0)) * 0.7
			var dmg := float(params.get("archer.arrow_damage", 1.0))
			_spawn_sim_proj(projs, origin, sdir * spd, 0.32, dmg, "qi", "enemy", ei, false)
		elif not SimKin._b(e.get("shot_pending"), false) and ct >= 1.019:
			e["clip"] = "idle"
			e["clip_time"] = 0.0
	else:
		var dist_p := to_p.length()
		var too_far := dist_p > (110.0 if zg else 26.0)
		var on_deck := SimKin._b(e.get("on_deck"), false)
		if ped <= 0.0:
			var pvis := too_far or SimKin.is_phase_visible_pod(edesc, e_pos, float(e["yaw"]), level_kind, cam_pos, cam_frustum, cam_inv_xf, cam_proj, solids, level_geometry, on_deck)
			if pvis:
				# Begin disperse (mirrors _begin_disperse: _disp_dur = 1.58, _phase_t = 1.58 * (1.72 if zg else 0.86))
				e["has_target"] = true
				e["phase_visible"] = false
				e["shot_pending"] = false
				e["phase_age"] = 2.718 if zg else 1.359
				var cam_fwd := -(cam_inv_xf.basis.transposed().z).normalized() if cam_inv_xf != Transform3D.IDENTITY else Vector3.FORWARD
				if not zg:
					cam_fwd = Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized() if Vector2(cam_fwd.x, cam_fwd.z).length_squared() > 1e-5 else Vector3.FORWARD
				e["target_pos"] = p_pos - cam_fwd * (24.0 * 1.828 if zg else 9.0 * 1.828)
				return
		if cd <= 0.0 and dist_p < (180.0 if zg else 24.0):
			e["clip"] = "attack"
			e["clip_time"] = 0.0
			e["fire_cd"] = 2.0
			e["shot_pending"] = true


const BOSS_DURATIONS := {
	"sweep": 1.30, "stomp": 1.25, "tail": 1.20, "tail_left": 1.20,
	"pounce": 1.50, "high_pounce": 2.05, "run_pounce": 2.65,
	"back_cannon": 1.85, "phase": 2.60, "sprint": 2.20,
	"turn": 0.60, "rush_turn": 0.70, "reposition": 0.65, "flank_leap": 0.65,
	"phase_enter": 0.85, "phase_roar": 1.10, "phase_exit": 0.75, "wake_intro": 1.40,
}


func _step_phase_boss(e: Dictionary, p_pos: Vector3, bounds: AABB, has_bounds: bool, dt: float) -> void:
	var act := SimKin._s(e.get("action"), "idle")
	var act_t := float(e.get("action_time", 0.0)) + dt
	e["action_time"] = act_t
	var e_pos: Vector3 = e["pos"]
	var to_p := p_pos - e_pos
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var turn_rate := 1.8 if act == "sprint" else 3.5
	if dist > 1e-2:
		e["yaw"] = lerp_angle(float(e["yaw"]), atan2(-flat.x, -flat.z), minf(1.0, turn_rate * dt))

	if act == "sprint":
		var yaw := float(e["yaw"])
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var vel := fwd * 17.0
		e_pos += vel * dt
		e["vel"] = vel
	elif act == "walk":
		var vel_w := (flat / maxf(dist, 0.01)) * 4.0 if dist > 5.0 else Vector3.ZERO
		e_pos += vel_w * dt
		e["vel"] = vel_w
	else:
		e["vel"] = Vector3.ZERO

	if has_bounds:
		e_pos.x = clampf(e_pos.x, bounds.position.x + 2.0, bounds.end.x - 2.0)
		e_pos.z = clampf(e_pos.z, bounds.position.z + 2.0, bounds.end.z - 2.0)
	e["pos"] = e_pos

	if act == "idle" or act == "walk":
		var cd := maxf(0.0, float(e.get("attack_cd", 0.35)) - dt)
		e["attack_cd"] = cd
		if cd <= 0.0:
			e["action"] = "sweep" if dist <= 15.0 else "walk"
			e["action_time"] = 0.0
			e["attack_hit_swing"] = false
	else:
		var dur := float(BOSS_DURATIONS.get(act, 1.35))
		if act_t >= dur:
			e["action"] = "walk" if dist > 11.5 else "idle"
			e["action_time"] = 0.0
			e["attack_hit_swing"] = false
			e["attack_cd"] = 0.40


func _separate_player_enemy(p: Dictionary, e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, zero_g: bool) -> void:
	var p_pos: Vector3 = p["pos"]
	var p_vel: Vector3 = p["vel"]
	var e_pos: Vector3 = e["pos"]
	var ekind := SimKin._s(e.get("kind"), edesc.kind)
	var eeid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)
	if (ekind == "phase" or eeid == "shard_phantom") and not SimKin._b(e.get("phase_visible"), true):
		return
	var min_sep := PLAYER_RADIUS + edesc.body_radius
	if zero_g or bool(p.get("zero_g_mode", false)):
		var up_off := Vector3.UP * 1.85
		var e_ctr := e_pos + Vector3.UP * (edesc.body_height * 0.5)
		var cur_pc := p_pos + up_off
		var safe_pc := ActorSep.slide_around_3d(cur_pc, cur_pc, e_ctr, min_sep)
		if not safe_pc.is_equal_approx(cur_pc):
			p["pos"] = safe_pc - up_off
			var ev: Vector3 = e.get("zero_g_vel", e.get("vel", Vector3.ZERO))
			var nv := ActorSep.cancel_closing_velocity_3d(p_vel, ev, safe_pc, e_ctr)
			p["vel"] = nv
			p["zero_g_vel"] = nv
	else:
		var diff := Vector3(p_pos.x - e_pos.x, 0.0, p_pos.z - e_pos.z)
		var d2 := diff.length_squared()
		if d2 < min_sep * min_sep and d2 > 1e-8:
			var d := sqrt(d2)
			var push := diff / d * (min_sep - d) * 0.5
			p["pos"] = p_pos + push
			e["pos"] = e_pos - push


# ============================================================================
# Combat Hit & Parry Resolution
# ============================================================================

func _apply_player_damage(p: Dictionary, amount: float, params: Dictionary) -> void:
	if amount <= 0.0 or not bool(p.get("alive", true)):
		return
	if SimKin._b(params.get("rules.god_mode"), false) or SimKin._f(p.get("invuln"), 0.0) > 0.0:
		return
	if not SimKin._b(params.get("rules.one_hit_kill"), true):
		var max_hp := maxf(1.0, maxf(SimKin._f(p.get("max_hp"), 1.0), SimKin._f(params.get("rules.player_hp"), 1.0)))
		var dmg := SimKin._f(params.get("rules.hit_damage_scale"), 0.34) * max_hp
		p["hp"] = maxf(0.0, float(p.get("hp", max_hp)) - dmg)
		p["invuln"] = SimKin._f(params.get("rules.invuln_time"), 0.5)
		if float(p["hp"]) > 0.0:
			return
	else:
		p["hp"] = 0.0
	p["alive"] = false


func _resolve_enemy_attack(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, p: Dictionary,
		rig_desc: SimKin.RigKinematicsDesc, ew_prev: Transform3D, ew_curr: Transform3D,
		p_weapon_prev: Transform3D, p_weapon_curr: Transform3D,
		level_geometry: RefCounted, params: Dictionary, _dt: float) -> void:
	if SimKin._b(params.get("rules.god_mode"), false) or SimKin._f(p.get("invuln"), 0.0) > 0.0:
		return
	var kind := SimKin._s(e.get("kind"), edesc.kind)
	var eid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)

	# Wheel sentry heavy beam during Phase.FIRING (4)
	if (kind == "archer" or eid == "wheel_sentry") and int(e.get("phase", 0)) == 4:
		if bool(e.get("beam_hit", false)):
			return
		var muzzle: Vector3
		var dir: Vector3
		if SimKin._b(e.get("has_beam"), false):
			muzzle = e.get("beam_start", e["pos"])
			dir = (e.get("beam_dir", Vector3.FORWARD) as Vector3).normalized()
		else:
			var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
			muzzle = exf * edesc.muzzle_local
			dir = -exf.basis.z.normalized()
		var beam_end := muzzle + dir * (220.0 if SimKin._b(e.get("zero_g_mode"), false) else 48.0)
		var bhit := _sweep_sphere_parts_pod(muzzle, beam_end, 0.84, _player_parts)
		if bool(bhit.get("hit", false)):
			e["beam_hit"] = true
			_apply_player_damage(p, float(params.get("archer.arrow_damage", 1.0)), params)
		return

	# PhaseBoss melee contact_windows check
	if kind == "boss" or eid == "phase_boss":
		var act := SimKin._s(e.get("action"), "")
		var act_t := SimKin._f(e.get("action_time"), 0.0)
		if act.is_empty() or bool(e.get("attack_hit_swing", false)):
			return
		var in_boss_win := false
		var boss_reach := 4.8
		var cw: Array = edesc.contact_windows.get(act, []) as Array if edesc.contact_windows.get(act) is Array else []
		for win_v in cw:
			if win_v is Array and (win_v as Array).size() >= 3:
				var wa := win_v as Array
				if act_t >= SimKin._f(wa[1], 0.0) and act_t <= SimKin._f(wa[2], 0.0):
					in_boss_win = true
					break
		if act == "sprint" and act_t >= 0.1:
			in_boss_win = true
			boss_reach = 5.4
		if not in_boss_win:
			return
		var e_center := (e["pos"] as Vector3) + Vector3.UP * 2.2
		var bhit2 := _sweep_sphere_parts_pod(e_center, p["pos"] as Vector3 + Vector3.UP * 1.5, boss_reach * 0.45, _player_parts)
		if bool(bhit2.get("hit", false)):
			e["attack_hit_swing"] = true
			_apply_player_damage(p, float(params.get("mob.damage", 1.0)), params)
		return

	# Melee blade check (ArcSentinel / MechDuelist)
	var clip := SimKin._s(e.get("clip"), "")
	var ct := float(e.get("clip_time", 0.0))
	var in_window := false
	if eid == "arc_sentinel":
		var ah0 := SimKin._f(e.get("attack_hit_from"), 0.27)
		var ah1 := maxf(SimKin._f(e.get("attack_hit_to"), 0.78), ah0 + 0.05)
		in_window = (clip == "attack1" or clip == "attack2") and ct >= ah0 and ct <= ah1
	elif eid == "mech_duelist":
		var h0 := SimKin._f(e.get("attack_hit_from"), 0.14)
		var h1 := maxf(SimKin._f(e.get("attack_hit_to"), 0.56), h0 + 0.05)
		in_window = clip == "slash" and ct >= h0 and ct <= h1
	if not in_window or bool(e.get("attack_hit_swing", false)):
		return

	if SimKin.blade_blocked_by_terrain_pod(level_geometry, ew_prev, ew_curr, edesc.blade_span, edesc.blade_proxy):
		return

	var e_seg0: Array = SimKin.blade_segment(ew_prev, edesc.blade_span)
	var e_seg1: Array = SimKin.blade_segment(ew_curr, edesc.blade_span)

	# Guard block check (parry.melee_block)
	if SimKin._b(params.get("parry.melee_block"), true) and bool(p.get("parry_guard_on", false)):
		var is_zg_e := SimKin._b(e.get("zero_g_mode"), false)
		var cl_slack := 0.55 if (is_zg_e and eid == "arc_sentinel") else 0.18
		var cl_hit := false
		if rig_desc.blade_proxy is BladeProxyClass and edesc.blade_proxy is BladeProxyClass \
				and not (rig_desc.blade_proxy as BladeProxyClass).pieces.is_empty() \
				and not (edesc.blade_proxy as BladeProxyClass).pieces.is_empty():
			var cl_res := BladeProxyClass.blade_vs_blade_swept(
				p_weapon_prev, p_weapon_curr, rig_desc.blade_proxy as BladeProxyClass,
				ew_prev, ew_curr, edesc.blade_proxy as BladeProxyClass, cl_slack,
				rig_desc.blade_span, edesc.blade_span, 3, 4, -1)
			cl_hit = bool(cl_res.get("hit", false))
		else:
			var p_seg0: Array = SimKin.blade_segment(p_weapon_prev, rig_desc.blade_span)
			var p_seg1: Array = SimKin.blade_segment(p_weapon_curr, rig_desc.blade_span)
			var block_rad := (0.75 if is_zg_e else 0.50) + SimKin._f(params.get("parry.intercept_margin"), 0.60) * 0.30
			cl_hit = _blades_near_swept_pod(p_seg0[0], p_seg0[1], p_seg1[0], p_seg1[1], e_seg0[0], e_seg0[1], e_seg1[0], e_seg1[1], block_rad)
		if cl_hit:
			e["attack_hit_swing"] = true
			if is_zg_e and eid == "arc_sentinel":
				var rpush: Vector3 = (p["pos"] as Vector3) - (e["pos"] as Vector3)
				var pdir := rpush.normalized() if rpush.length_squared() > 1e-4 else Vector3.FORWARD
				e["zero_g_vel"] = -pdir * 18.0
				e["vel"] = e["zero_g_vel"]
			_finish_player_parry_pod(p)
			return

	var e_hit := {}
	if edesc.blade_proxy is BladeProxyClass and not (edesc.blade_proxy as BladeProxyClass).pieces.is_empty():
		e_hit = BladeProxyClass.sweep_capsule_parts(ew_prev, ew_curr, edesc.blade_proxy as BladeProxyClass, _player_parts)
	else:
		e_hit = _sweep_blade_parts_pod(e_seg0[0], e_seg0[1], e_seg1[0], e_seg1[1], 0.32, _player_parts)
	if bool(e_hit.get("hit", false)):
		e["attack_hit_swing"] = true
		_apply_player_damage(p, float(params.get("mob.damage", 1.0)), params)


func _resolve_player_swing(p: Dictionary, rig_desc: SimKin.RigKinematicsDesc,
		pw_prev: Transform3D, pw_curr: Transform3D, enemies: Array, enemy_descs: Array,
		cam_pos: Vector3, cam_frustum: PackedFloat32Array, cam_inv_xf: Transform3D, cam_proj: Vector4,
		walls_f32: PackedFloat32Array, level_geometry: RefCounted, params: Dictionary, kill_info: Dictionary,
		cam_stationary: bool = true) -> void:
	var p_seg0: Array = SimKin.blade_segment(pw_prev, rig_desc.blade_span)
	var p_seg1: Array = SimKin.blade_segment(pw_curr, rig_desc.blade_span)
	var hit_ids: PackedInt64Array = p["swing_hit_ids"]
	var base_dmg := SimKin._f(params.get("attack_damage"), 1.0)
	var blade_r := 0.38
	if rig_desc.blade_proxy != null and rig_desc.blade_proxy.get("radius") != null:
		blade_r = maxf(float(rig_desc.blade_proxy.get("radius")), 0.12)
	var block_vis := SimKin._b(params.get("mob.block_when_visible"), true)
	var vis_occ := SimKin._b(params.get("rules.vision_occlusion"), false)
	# Note: live PlayerBladeTerrain.allows_hit() always returns true (terrain only emits sparks),
	# so terrain proximity never cancels a player swing hit.

	for ei in enemies.size():
		var e: Dictionary = enemies[ei]
		if not bool(e["alive"]):
			continue
		var ekind := SimKin._s(e.get("kind"), "")
		var eeid := SimKin._s(e.get("enemy_id"), "")
		if (ekind == "phase" or eeid == "shard_phantom") and not SimKin._b(e.get("phase_visible"), true):
			continue
		var eid_num := int(e.get("id", ei + 1))
		if hit_ids.has(eid_num):
			continue
		var ed_idx := int(e.get("desc_idx", 0))
		var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
		var e_center := (e["pos"] as Vector3) + Vector3.UP * (edesc.body_height * 0.5)
		var broad_r := edesc.body_height * 0.65 + edesc.body_radius + blade_r + 1.0
		if not _seg_near_sphere(p_seg0[0], p_seg1[1], e_center, broad_r) and not _seg_near_sphere(p_seg1[0], p_seg1[1], e_center, broad_r):
			continue
		var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
		SimKin.eval_enemy_hit_parts(edesc, exf, _enemy_parts)

		var hres := {}
		if rig_desc.blade_proxy is BladeProxyClass and not (rig_desc.blade_proxy as BladeProxyClass).pieces.is_empty():
			hres = BladeProxyClass.sweep_capsule_parts(pw_prev, pw_curr, rig_desc.blade_proxy as BladeProxyClass, _enemy_parts)
		else:
			hres = _sweep_blade_parts_pod(p_seg0[0], p_seg0[1], p_seg1[0], p_seg1[1], blade_r, _enemy_parts)
		if bool(hres.get("hit", false)):
			hit_ids.append(eid_num)
			p["swing_hit_ids"] = hit_ids
			# Live blocks_when_seen(): ArcSentinel, WheelSentry, MechDuelist, and ShardPhantom block when seen & guard intact
			var has_blocks_when_seen := SimKin._b(e.get("blocks_vis_type"), false) \
				or eeid == "arc_sentinel" or ekind == "melee" or ekind == "mob" \
				or eeid == "wheel_sentry" or ekind == "archer" \
				or eeid == "mech_duelist" or ekind == "duelist" \
				or eeid == "shard_phantom" or ekind == "phase"
			if block_vis and has_blocks_when_seen and SimKin._f(e.get("guard_broken"), 0.0) <= 0.0:
				var seen := false
				if cam_stationary and SimKin._b(e.get("has_seen_capture"), false) and (e["pos"] as Vector3).distance_squared_to(e.get("capture_pos", e["pos"]) as Vector3) <= 0.16:
					seen = SimKin._b(e.get("seen_at_capture"), false)
					if seen and vis_occ and SimKin.los_blocked_2d_pod(cam_pos.x, cam_pos.z, (e["pos"] as Vector3).x, (e["pos"] as Vector3).z, walls_f32, _native):
						seen = false
				else:
					seen = SimKin.is_enemy_seen_pod(edesc, e["pos"], float(e["yaw"]), cam_pos, cam_frustum, walls_f32, _native, vis_occ, cam_inv_xf, cam_proj)
				if seen:
					if eeid == "arc_sentinel":
						e["attack_hit_swing"] = true
						e["clip"] = "block"
						e["clip_time"] = 0.0
					continue
			var dmg := base_dmg
			# MechDuelist opening phase damage clamp: SETTLING (1) or OPENING (2) cannot kill when max_hp > 1.0
			var e_max_hp := SimKin._f(e.get("max_hp"), 1.0)
			var e_phase := SimKin._i(e.get("phase"), 0)
			if (eeid == "mech_duelist" or ekind == "duelist") and e_max_hp > 1.0 and (e_phase == 1 or e_phase == 2):
				dmg = minf(dmg, maxf(0.0, float(e["hp"]) - 1.0))
			var act_id := int(p.get("active_action_id", 0))
			e["last_causal_action_id"] = act_id
			e["last_causal_kind"] = &"slash"
			e["hp"] = maxf(0.0, float(e["hp"]) - dmg)
			if float(e["hp"]) <= 0.0:
				e["alive"] = false
				var tip_delta: Vector3 = (p_seg1[1] as Vector3) - (p_seg0[1] as Vector3)
				var force_dir := tip_delta.normalized() if tip_delta.length_squared() > 1e-6 else ((e["pos"] as Vector3) - (p["pos"] as Vector3)).normalized()
				kill_info["causal_action_id"] = act_id
				kill_info["kill_cause"] = "melee_slash"
				kill_info["kill_pos"] = hres.get("point", e["pos"])
				kill_info["kill_normal"] = hres.get("normal", Vector3.UP)
				kill_info["kill_force"] = force_dir * 22.0
				kill_info["projectile_id"] = 0
				kill_info["deflect_tick"] = -1


# ============================================================================
# Projectiles Step & Deflection
# ============================================================================

func _finish_player_parry_pod(p: Dictionary) -> void:
	p["intercept_on"] = false
	p["parry_committed"] = false
	p["parry_hold"] = 0.0
	p["parry_timer"] = 0.0
	p["parry_guard_on"] = false
	p["parry_active"] = false
	p["shot_target_id"] = 0
	var rs_v: Variant = p.get("rig_state")
	if rs_v is Dictionary:
		(rs_v as Dictionary)["guard_up"] = false


func _step_projectiles(projs: Array, p: Dictionary, p_actor_xf: Transform3D, rig_desc: SimKin.RigKinematicsDesc,
		pw_prev: Transform3D, pw_curr: Transform3D, enemies: Array, enemy_descs: Array, plats: Array,
		cam_pos: Vector3, cam_frustum: PackedFloat32Array, cam_inv_xf: Transform3D, cam_proj: Vector4,
		walls_f32: PackedFloat32Array, solids: Array, bounds: AABB, has_bounds: bool, level_geometry: RefCounted,
		level_kind: String, params: Dictionary, tick_idx: int,
		trigger_action_id: int, kill_info: Dictionary, cam_stationary: bool, dt: float) -> void:
	if projs.is_empty():
		return
	var guard_up := bool(p.get("parry_guard_on", false)) or SimKin._b(p.get("intercept_on"), false)
	var p_up := p_actor_xf.basis.y.normalized()
	var p_vel_now: Vector3 = p.get("vel", Vector3.ZERO)
	var p_seg0: Array = SimKin.blade_segment(pw_prev, rig_desc.blade_span)
	var p_seg1: Array = SimKin.blade_segment(pw_curr, rig_desc.blade_span)
	var pending_counters: Array = []

	for it_v in projs:
		var it := it_v as Dictionary
		if not bool(it.get("alive", true)):
			continue

		# Reflected projectile target homing (matches shared projectiles.gd lines 225-248)
		var ridx := int(it.get("refl_target_idx", -1))
		if ridx >= 0 and ridx < enemies.size():
			var rt: Dictionary = enemies[ridx]
			if bool(rt["alive"]):
				var cur_p: Vector3 = it["pos"]
				var rpos: Vector3 = (rt["pos"] as Vector3) + Vector3.UP * 1.75
				var rvel: Vector3 = rt.get("vel", Vector3.ZERO)
				var sc_i := int(rt.get("stand_car_idx", -1))
				var p_carried := cur_p + rvel * dt
				var carried_xf := false
				if sc_i >= 0 and sc_i < plats.size():
					var rcar: Dictionary = plats[sc_i]
					var pxf: Transform3D = rcar["prev_xf"]
					var cxf: Transform3D = rcar["curr_xf"]
					if not pxf.is_equal_approx(cxf):
						p_carried = (cxf * pxf.affine_inverse()) * cur_p
					carried_xf = true
				var to_r := rpos - p_carried
				var rdist := to_r.length()
				var rsp_r := maxf(float(it.get("refl_rel_speed", float(it.get("rel_speed0", 60.0)))), 30.0)
				if carried_xf and dt > 1e-5:
					var step_p := p_carried + ((to_r / rdist) * rsp_r * dt if rdist > 0.01 else Vector3.ZERO)
					it["vel"] = (step_p - cur_p) / dt
				elif rdist > 0.01:
					it["vel"] = rvel + (to_r / rdist) * rsp_r
				else:
					it["vel"] = rvel

		# Interceptor homing
		if bool(it.get("interceptor", false)):
			var tid := int(it.get("target_proj_id", 0))
			var tgt: Dictionary = _find_proj_by_id(projs, tid)
			if tgt.is_empty() or not bool(tgt.get("alive", false)):
				it["alive"] = false
				continue
			var rspd := maxf(float(it.get("rel_speed", 40.0)), 1.0)
			var hvel: Vector3 = it.get("host_vel", Vector3.ZERO)
			var dir := _predict_intercept_dir(it["pos"], rspd, tgt["pos"], (tgt["vel"] as Vector3) - hvel)
			it["vel"] = hvel + dir * rspd

		var prev: Vector3 = it["pos"]
		var pos: Vector3 = prev + (it["vel"] as Vector3) * dt
		it["prev"] = prev
		it["pos"] = pos
		it["life"] = float(it.get("life", 4.5)) - dt
		if float(it["life"]) <= 0.0:
			it["alive"] = false
			continue

		# Terrain raycast (matches projectiles.gd:270; 2D wall/floor check happens after hit checks)
		if level_geometry != null and level_geometry.has_method("raycast"):
			var thit: Variant = level_geometry.call("raycast", prev, pos)
			if thit is Dictionary and not (thit as Dictionary).is_empty():
				it["alive"] = false
				continue

		var bolt_r := SimKin._f(it.get("radius"), 0.16)
		var p_owner := SimKin._s(it.get("owner"), "enemy")
		var spent := SimKin._b(it.get("spent"), false)

		# Enemy projectile vs Player Guard Blade -> Parry Deflection
		var parry_auto := SimKin._b(params.get("parry.auto_aim"), true)
		var vis_occ := SimKin._b(params.get("rules.vision_occlusion"), false)
		var god_or_invuln := SimKin._b(params.get("rules.god_mode"), false) or SimKin._f(p.get("invuln"), 0.0) > 0.0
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
					# Active parry / intercept positions blade at ~1.15..1.85u from 6-DOF chest along incoming ray
					var parry_r := minf(SimKin._f(params.get("parry.radius"), 7.0), 2.15)
					var chest := (p["pos"] as Vector3) + p_up * 2.15
					var pair_c := _seg_seg_closest(prev, pos, chest, chest)
					if (pair_c[0] as Vector3).distance_squared_to(chest) <= parry_r * parry_r:
						parried_by_blade = true
			if parried_by_blade:
				var s_idx := int(it.get("shooter_idx", -1))
				if s_idx < 0 and not enemies.is_empty():
					s_idx = 0
				# Keep parry provenance distinct from subsequent slashes
				var act_id := SimKin._i(p.get("parry_action_id"), 0)
				if act_id == 0 and SimKin._sn(p.get("active_action_kind"), &"") == &"parry":
					act_id = SimKin._i(p.get("active_action_id"), 0)
				if act_id == 0:
					act_id = trigger_action_id
				var v_in: Vector3 = it["vel"]
				var v_rel_in := v_in - p_vel_now
				var rel_base := maxf(v_rel_in.length(), float(it.get("rel_speed0", 0.0)))
				if rel_base < 0.1:
					rel_base = maxf(v_in.length(), 20.0)
				var refl_mult := SimKin._f(params.get("parry.reflect_speed"), 1.5)
				var rel_refl_speed := rel_base * refl_mult
				it["owner"] = "player"
				it["causal_action_id"] = act_id
				it["causal_kind"] = &"parry"
				it["deflect_tick"] = tick_idx
				it["life"] = maxf(float(it.get("life", 4.0)), 4.0)
				it["rel_speed0"] = rel_refl_speed
				it["refl_rel_speed"] = rel_refl_speed
				_finish_player_parry_pod(p)
				guard_up = false
				if s_idx >= 0 and s_idx < enemies.size():
					var rt_e: Dictionary = enemies[s_idx]
					var rt_ed_idx := int(rt_e.get("desc_idx", 0))
					var rt_edesc: SimKin.EnemyKinematicsDesc = enemy_descs[rt_ed_idx] if rt_ed_idx >= 0 and rt_ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
					var rt_exf := Transform3D(Basis(Vector3.UP, SimKin._f(rt_e.get("yaw"), 0.0)), rt_e["pos"] as Vector3)
					var aim_pt := rt_exf * rt_edesc.vision_center_local
					var tvel: Vector3 = rt_e.get("vel", Vector3.ZERO)
					var to_e := aim_pt - pos
					var refl_dir := to_e.normalized() if to_e.length_squared() > 1e-6 else (-v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v_in.normalized())
					it["vel"] = tvel + refl_dir * rel_refl_speed
					it["speed0"] = (it["vel"] as Vector3).length()
					if SimKin._i(rt_e.get("stand_car_idx"), -1) >= 0 or SimKin._b(rt_e.get("zero_g_mode"), false) or tvel.length_squared() > 1.0:
						it["refl_target_idx"] = s_idx
					var rt_kind := SimKin._s(rt_e.get("kind"), "")
					var rt_eid := SimKin._s(rt_e.get("enemy_id"), "")
					# ShardPhantom phase_evade at deflect instant (live phase_evade does NOT check _phase_cd; uses exact level.phase_visible)
					if (rt_kind == "phase" or rt_eid == "shard_phantom") \
							and SimKin._b(rt_e.get("alive"), false) \
							and not SimKin._b(rt_e.get("has_target"), false):
						var rt_on_deck := SimKin._b(rt_e.get("on_deck"), false)
						var pvis_def := SimKin.is_phase_visible_pod(rt_edesc, rt_e["pos"], SimKin._f(rt_e.get("yaw"), 0.0), level_kind, cam_pos, cam_frustum, cam_inv_xf, cam_proj, solids, level_geometry, rt_on_deck)
						if pvis_def:
							var rt_zg := SimKin._b(rt_e.get("zero_g_mode"), false)
							rt_e["has_target"] = true
							rt_e["phase_visible"] = false
							rt_e["shot_pending"] = false
							rt_e["phase_age"] = 2.718 if rt_zg else 1.359
							rt_e["phase_evade_cd"] = 7.6 if rt_zg else 2.6
							it["alive"] = false
							continue
					# Wheel sentry counter-shot check (live projectiles.gd:758: archer.parry_counter + counter_in_view, applies to beam_bolt too!)
					if (rt_kind == "archer" or rt_eid == "wheel_sentry") \
							and SimKin._b(rt_e.get("alive"), false) \
							and SimKin._b(params.get("archer.parry_counter"), true):
						var rt_seen := false
						if cam_stationary and SimKin._b(rt_e.get("has_seen_capture"), false) and (rt_e["pos"] as Vector3).distance_squared_to(rt_e.get("capture_pos", rt_e["pos"]) as Vector3) <= 0.16:
							rt_seen = SimKin._b(rt_e.get("seen_at_capture"), false)
						else:
							rt_seen = SimKin.is_enemy_seen_pod(rt_edesc, rt_e["pos"], SimKin._f(rt_e.get("yaw"), 0.0), cam_pos, cam_frustum, walls_f32, _native, vis_occ, cam_inv_xf, cam_proj)
						if rt_seen:
							pending_counters.append({"shooter_idx": s_idx, "target": it})
				else:
					var fb_dir := -v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v_in.normalized()
					it["vel"] = p_vel_now + fb_dir * rel_refl_speed
					it["speed0"] = (it["vel"] as Vector3).length()
				continue

		# Enemy projectile vs Player Body (broadphase sphere guard using 6-DOF up axis)
		if p_owner == "enemy" and not spent and bool(p["alive"]) and not god_or_invuln:
			var p_ctr := (p["pos"] as Vector3) + p_up * 1.85
			if _seg_near_sphere(prev, pos, p_ctr, 2.8 + bolt_r):
				var phit := _sweep_sphere_parts_pod(prev, pos, bolt_r, _player_parts)
				if bool(phit.get("hit", false)):
					it["alive"] = false
					_apply_player_damage(p, float(it.get("damage", 1.0)), params)
					continue

		# Reflected Player projectile vs Enemies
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
				var e_ctr := (e["pos"] as Vector3) + Vector3.UP * (edesc.body_height * 0.5)
				if not _seg_near_sphere(prev, pos, e_ctr, edesc.body_height * 0.65 + edesc.body_radius + bolt_r + 0.5):
					continue
				var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
				SimKin.eval_enemy_hit_parts(edesc, exf, _enemy_parts)
				var ehit := _sweep_sphere_parts_pod(prev, pos, bolt_r, _enemy_parts)
				if bool(ehit.get("hit", false)):
					var c_aid := SimKin._i(it.get("causal_action_id"), 0)
					var c_kind := SimKin._sn(it.get("causal_kind"), &"parry")
					e["last_causal_action_id"] = c_aid
					e["last_causal_kind"] = c_kind
					e["hp"] = maxf(0.0, float(e["hp"]) - float(it.get("damage", 1.0)))
					if float(e["hp"]) <= 0.0:
						e["alive"] = false
						var vnorm := (it["vel"] as Vector3).normalized() if (it["vel"] as Vector3).length_squared() > 1e-6 else Vector3.FORWARD
						kill_info["causal_action_id"] = c_aid
						kill_info["kill_cause"] = "projectile_parry" if c_kind == &"parry" else "melee_slash"
						kill_info["kill_pos"] = pos
						kill_info["kill_normal"] = ehit.get("normal", -vnorm)
						kill_info["kill_force"] = vnorm * 24.0
						kill_info["projectile_id"] = int(it.get("id", 0))
						kill_info["deflect_tick"] = int(it.get("deflect_tick", -1))
					hit_any = true
					break
			if hit_any:
				it["alive"] = false
				continue

		# Ground / wall segment kill check after combat hits (matches projectiles.gd:348-349)
		if (has_bounds and pos.y < bounds.position.y + 0.04) or SimKin.los_blocked_2d_pod(prev.x, prev.z, pos.x, pos.z, walls_f32, _native):
			it["alive"] = false
			continue

	# Spawn pending counters (interceptors)
	for req_v in pending_counters:
		var req := req_v as Dictionary
		var sidx := int(req["shooter_idx"])
		var tgt: Dictionary = req["target"]
		if sidx >= 0 and sidx < enemies.size() and bool(tgt.get("alive", false)):
			var arch: Dictionary = enemies[sidx]
			if bool(arch["alive"]):
				var ed_idx := int(arch.get("desc_idx", 0))
				var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else SimKin.EnemyKinematicsDesc.new()
				var exf := Transform3D(Basis(Vector3.UP, float(arch["yaw"])), arch["pos"])
				var muzzle := exf * edesc.muzzle_local
				var cspd := float(params.get("archer.counter_speed", 46.0))
				var hvel: Vector3 = arch.get("vel", Vector3.ZERO)
				var rdir := _predict_intercept_dir(muzzle, cspd, tgt["pos"], (tgt["vel"] as Vector3) - hvel)
				var inter := _spawn_sim_proj(projs, muzzle, hvel + rdir * cspd, 0.16, 0.0, "arrow", "enemy", sidx, true)
				inter["target_proj_id"] = int(tgt.get("id", 0))
				inter["rel_speed"] = cspd
				inter["host_vel"] = hvel

	# Pairwise interceptor collision
	for i in projs.size():
		var a: Dictionary = projs[i]
		if not bool(a.get("alive", false)) or not bool(a.get("interceptor", false)):
			continue
		var tid := int(a.get("target_proj_id", 0))
		for j in projs.size():
			if i == j:
				continue
			var b: Dictionary = projs[j]
			if not bool(b.get("alive", false)) or int(b.get("id", 0)) != tid:
				continue
			if (a["pos"] as Vector3).distance_squared_to(b["pos"] as Vector3) <= 1.25 * 1.25:
				a["alive"] = false
				b["alive"] = false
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
		"spent": is_interceptor,
		"life": 4.5,
		"speed0": spd,
		"rel_speed0": spd,
		"refl_rel_speed": spd,
		"refl_target_idx": -1,
		"beam_bolt": false,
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


# ============================================================================
# Pure-POD Geometry Helpers (Zero Node / Thread-Safe)
# ============================================================================

static func _predict_intercept_dir(from: Vector3, speed: float, target_pos: Vector3, target_vel: Vector3) -> Vector3:
	var rel := target_pos - from
	var s := maxf(speed, 1.0)
	var a := target_vel.length_squared() - s * s
	var b := 2.0 * rel.dot(target_vel)
	var c := rel.length_squared()
	var t := 0.0
	if absf(a) < 1e-4:
		if absf(b) > 1e-4:
			t = maxf(-c / b, 0.0)
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a)
			var t2 := (-b + sq) / (2.0 * a)
			if t1 > 0.0 and t2 > 0.0:
				t = minf(t1, t2)
			else:
				t = maxf(t1, t2)
			t = maxf(t, 0.0)
	var aim := rel + target_vel * minf(t, 1.8)
	if aim.length_squared() < 1e-6:
		return Vector3.FORWARD
	return aim.normalized()


static func _seg_near_sphere(a: Vector3, b: Vector3, center: Vector3, r: float) -> bool:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 1e-8:
		return a.distance_squared_to(center) <= r * r
	var t := clampf((center - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_squared_to(center) <= r * r


static func _seg_seg_closest(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> Array:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-8 and e <= 1e-8:
		return [p1, p2]
	if a <= 1e-8:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-8:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom != 0.0:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return [p1 + d1 * s, p2 + d2 * t]


static func _sweep_sphere_parts_pod(a: Vector3, b: Vector3, radius: float, parts: Array) -> Dictionary:
	var best_d2 := INF
	var best_pt := Vector3.ZERO
	var best_n := Vector3.UP
	var hit := false
	for p_v in parts:
		var pd := p_v as Dictionary
		var pa: Vector3 = pd["a"]
		var pb: Vector3 = pd["b"]
		var pr := float(pd["r"]) + radius
		var pair := _seg_seg_closest(a, b, pa, pb)
		var c0: Vector3 = pair[0]
		var c1: Vector3 = pair[1]
		var diff := c0 - c1
		var d2 := diff.length_squared()
		if d2 <= pr * pr and d2 < best_d2:
			best_d2 = d2
			best_pt = c1
			best_n = diff.normalized() if d2 > 1e-8 else Vector3.UP
			hit = true
	return {"hit": hit, "point": best_pt, "normal": best_n}


static func _sweep_blade_parts_pod(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, rad: float, parts: Array) -> Dictionary:
	var best_d2 := INF
	var best_pt := Vector3.ZERO
	var best_n := Vector3.UP
	var hit := false
	# Sample 3 interpolation slices across the blade sweep [0, 0.5, 1.0]
	for k in 3:
		var u := float(k) * 0.5
		var sa := a0.lerp(a1, u)
		var sb := b0.lerp(b1, u)
		for p_v in parts:
			var pd := p_v as Dictionary
			var pr := float(pd["r"]) + rad
			var pair := _seg_seg_closest(sa, sb, pd["a"], pd["b"])
			var c0: Vector3 = pair[0]
			var c1: Vector3 = pair[1]
			var diff := c0 - c1
			var d2 := diff.length_squared()
			if d2 <= pr * pr and d2 < best_d2:
				best_d2 = d2
				best_pt = c1
				best_n = diff.normalized() if d2 > 1e-8 else Vector3.UP
				hit = true
	return {"hit": hit, "point": best_pt, "normal": best_n}


static func _segment_hits_blade_swept(p0: Vector3, p1: Vector3, rad: float,
		a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3) -> bool:
	for k in 3:
		var u := float(k) * 0.5
		var sa := a0.lerp(a1, u)
		var sb := b0.lerp(b1, u)
		var pair := _seg_seg_closest(p0, p1, sa, sb)
		if (pair[0] as Vector3).distance_squared_to(pair[1] as Vector3) <= rad * rad:
			return true
	return false


static func _blades_near_swept_pod(pa0: Vector3, pb0: Vector3, pa1: Vector3, pb1: Vector3,
		ea0: Vector3, eb0: Vector3, ea1: Vector3, eb1: Vector3, rad: float) -> bool:
	var r2 := rad * rad
	for k in 3:
		var u := float(k) * 0.5
		var pair := _seg_seg_closest(pa0.lerp(pa1, u), pb0.lerp(pb1, u), ea0.lerp(ea1, u), eb0.lerp(eb1, u))
		if (pair[0] as Vector3).distance_squared_to(pair[1] as Vector3) <= r2:
			return true
	return false


func cleanup() -> void:
	_native = null
	_player_parts.clear()
	_enemy_parts.clear()
	_tick_states.clear()


static func _player_actor_xf(p: Dictionary, zero_g: bool) -> Transform3D:
	if zero_g:
		var zgr: Variant = p.get("zero_g_rot")
		if zgr is Basis:
			return Transform3D((zgr as Basis).orthonormalized(), p["pos"] as Vector3)
	return Transform3D(Basis(Vector3.UP, float(p["yaw"])), p["pos"] as Vector3)
