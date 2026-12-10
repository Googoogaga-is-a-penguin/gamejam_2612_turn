extends RefCounted
## Single-source-of-truth enemy AI & kinematics step core shared by BOTH live
## gameplay encounters and off-thread lookahead simulation (DetSimWorld).
##
## IMPORTANT: Must NOT declare `class_name` because `prepare_game.py` bundles
## `core/` scripts preloaded by `content/` into `runtime/`.
## Pure static functions only — zero Node, zero SceneTree, zero GPU/audio/autoload calls.

const ActorSep = preload("res://core/actor_separation.gd")
const SimRngScript = preload("res://core/sim_rng.gd")

const M_PER_UNIT := 0.547
const U := 1.0 / M_PER_UNIT

# ============================================================================
# Shared Constants
# ============================================================================

# ArcSentinel
const ARC_HIT_FROM := 0.30
const ARC_HIT_TO := 0.87
const ARC_STRIKE_HEIGHT := 0.87
const ARC_BODY_RADIUS := 0.96
const ARC_BODY_HEIGHT := 3.21

# WheelSentry
const WHEEL_PHASE_PATROL := 0
const WHEEL_PHASE_BRAKE := 1
const WHEEL_PHASE_LIGHT := 2
const WHEEL_PHASE_CHARGE := 3
const WHEEL_PHASE_FIRING := 4
const WHEEL_PHASE_RECOVERY := 5

const WHEEL_BEAM_CHARGE := 0.925
const WHEEL_BEAM_DURATION := 0.76
const WHEEL_BEAM_DURATION_ZG := 1.65
const WHEEL_BEAM_RADIUS := 0.84
const WHEEL_BEAM_COOLDOWN := 2.65
const WHEEL_LIGHTS_PER_BEAM := 2
const WHEEL_LIGHTS_PER_BEAM_ZG := 12
const WHEEL_BRAKE_DURATION := 0.37
const WHEEL_RECOVER_DURATION := 0.34
const WHEEL_DRIVE_ACCEL := 24.0
const WHEEL_RETREAT_ACCEL := 64.0
const WHEEL_BRAKE_DECEL := 68.0
const WHEEL_STEER_SPEED := 4.25
const WHEEL_RETREAT_STEER_SPEED := 7.4
const WHEEL_RETREAT_LOOKAHEAD := 6.0 / M_PER_UNIT
const WHEEL_EVASION_ANGLES := [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0, 180.0]
const WHEEL_APPROACH_SPEED := 1.4 / M_PER_UNIT
const WHEEL_OVERLAP_DIST := 1.6 / M_PER_UNIT
const WHEEL_MIN_FIRE_DIST := 3.8 / M_PER_UNIT
const WHEEL_PRESSURED_BEAM_DIST := 5.6 / M_PER_UNIT
const WHEEL_ORBIT_STEER := deg_to_rad(34.0)
const WHEEL_BRACE_DURATION := 0.18
const WHEEL_MAX_GUN_PITCH := deg_to_rad(36.0)
const WHEEL_MAX_GUN_PITCH_DECK := deg_to_rad(52.0)
const WHEEL_MAX_GUN_PITCH_ZG := deg_to_rad(82.0)
const WHEEL_RETREAT_REPLAN := 0.12
const WHEEL_BODY_RADIUS := 1.10
const WHEEL_BODY_HEIGHT := 3.66
const WHEEL_SHOT_ORIGIN_LOCAL := Vector3(0.0, -0.068, -1.47)

# ShardPhantom
const SHARD_BODY_RADIUS := 0.72
const SHARD_BODY_HEIGHT := 5.05
const SHARD_ATTACK_FIRE_T := 0.46
const SHARD_ATTACK_DUR := 1.02
const SHARD_DISP_DUR := 1.58
const SHARD_REFORM_DUR := 0.795

# MechDuelist
const DUELIST_PHASE_PACING := 0
const DUELIST_PHASE_SETTLING := 1
const DUELIST_PHASE_OPENING := 2
const DUELIST_PHASE_MELEE := 3

const DUELIST_BODY_RADIUS := 0.78 * 1.36
const DUELIST_BODY_HEIGHT := 4.4 * 1.36
const DUELIST_WAKE_RANGE := 20.0 / M_PER_UNIT
const DUELIST_PACE_DURATION := 9.30
const DUELIST_BRACE_CONTACT := 1.54
const DUELIST_CHARGE_DURATION := 2.0
const DUELIST_LUNGE_BURST_START := 0.064
const DUELIST_LUNGE_BURST_END := 0.168
const DUELIST_LUNGE_CUT_END := 0.398
const DUELIST_LUNGE_DURATION := 0.448
const DUELIST_RETURN_TRAIL_START := 0.220
const DUELIST_RETURN_HIT_START := 0.240
const DUELIST_RETURN_HIT_END := 0.442
const DUELIST_RETURN_DURATION := 0.55
const DUELIST_ATTACK_AT := DUELIST_PACE_DURATION + DUELIST_BRACE_CONTACT + DUELIST_CHARGE_DURATION
const DUELIST_RETURN_AT := DUELIST_ATTACK_AT + DUELIST_LUNGE_DURATION
const DUELIST_END := DUELIST_RETURN_AT + DUELIST_RETURN_DURATION
const DUELIST_ATTACK_RATE := 0.5
const DUELIST_ROUTED_ENTRY_RATE := 1.30
const DUELIST_SWING_RATE := 1.0
const DUELIST_LINK_RATE := 2.0
const DUELIST_LINK_START := DUELIST_LUNGE_CUT_END
const DUELIST_LINK_END := DUELIST_LUNGE_DURATION + DUELIST_RETURN_TRAIL_START
const DUELIST_DASH_END_SECONDS := DUELIST_LUNGE_BURST_END / DUELIST_ATTACK_RATE
const DUELIST_LINK_START_SECONDS := DUELIST_DASH_END_SECONDS + (DUELIST_LINK_START - DUELIST_LUNGE_BURST_END) / DUELIST_SWING_RATE
const DUELIST_LINK_END_SECONDS := DUELIST_LINK_START_SECONDS + (DUELIST_LINK_END - DUELIST_LINK_START) / DUELIST_LINK_RATE
const DUELIST_ROUTED_ENTRY_SECONDS := DUELIST_LUNGE_BURST_END / DUELIST_ROUTED_ENTRY_RATE
const DUELIST_ROUTED_ENTRY_SAVING := DUELIST_DASH_END_SECONDS - DUELIST_ROUTED_ENTRY_SECONDS
const DUELIST_NORMAL_RATE := 2.0
const DUELIST_NORMAL_EXT := 0.30
const DUELIST_NORMAL_BREATHER := 0.82

# PhaseBoss
const BOSS_DURATIONS := {
	"sweep": 1.30, "stomp": 1.25, "tail": 1.20, "tail_left": 1.20,
	"pounce": 1.50, "high_pounce": 2.05, "run_pounce": 2.65,
	"back_cannon": 1.85, "phase": 2.60, "sprint": 2.20,
	"turn": 0.60, "rush_turn": 0.70, "reposition": 0.65, "flank_leap": 0.65,
	"phase_enter": 0.85, "phase_roar": 1.10, "phase_exit": 0.75, "wake_intro": 1.40,
}


# ============================================================================
# Safe Coercion Helpers
# ============================================================================

static func _f(v: Variant, fallback: float = 0.0) -> float:
	return float(v) if (v is float or v is int) else fallback


static func _i(v: Variant, fallback: int = 0) -> int:
	return int(v) if (v is int or v is float) else fallback


static func _b(v: Variant, fallback: bool = false) -> bool:
	if v is bool:
		return v
	if v is int or v is float:
		return bool(v)
	return fallback


static func _s(v: Variant, fallback: String = "") -> String:
	return str(v) if v != null else fallback


static func _v3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	return v as Vector3 if v is Vector3 else fallback


static func _cb(env: Dictionary, key: String) -> Callable:
	var v: Variant = env.get(key)
	return v as Callable if (v is Callable and (v as Callable).is_valid()) else Callable()


static func _push_event(events: Dictionary, key: String, item: Variant) -> void:
	if not events.has(key):
		events[key] = [item]
	else:
		(events[key] as Array).append(item)


# ============================================================================
# Unified Dispatcher
# ============================================================================

static func step_enemy(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var kind := _s(state.get("kind"), "")
	var eid := _s(state.get("enemy_id"), "")
	if kind == "archer" or eid == "wheel_sentry":
		return step_wheel_sentry(state, env, dt)
	if kind == "phase" or eid == "shard_phantom":
		return step_shard_phantom(state, env, dt)
	if kind == "duelist" or eid == "mech_duelist":
		return step_mech_duelist(state, env, dt)
	if kind == "boss" or eid == "phase_boss":
		return step_phase_boss(state, env, dt)
	return step_arc_sentinel(state, env, dt)


# ============================================================================
# 1. ArcSentinel (Ground + Zero-G)
# ============================================================================

static func _arc_clip_info(clip: String, contact_windows: Dictionary) -> Dictionary:
	var dur := 0.90 if (clip == "attack1" or clip == "attack2") else 0.55
	var hf := dur * ARC_HIT_FROM
	var ht := dur * ARC_HIT_TO
	if contact_windows.has(clip) and contact_windows[clip] is Dictionary:
		var cw: Dictionary = contact_windows[clip] as Dictionary
		dur = _f(cw.get("duration"), dur)
		hf = _f(cw.get("hit_from"), dur * ARC_HIT_FROM)
		ht = _f(cw.get("hit_to"), dur * ARC_HIT_TO)
	return {"duration": dur, "hit_from": hf, "hit_to": ht}


static func step_arc_sentinel(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var events: Dictionary = {}
	state["guard_broken"] = maxf(0.0, _f(state.get("guard_broken"), 0.0) - dt)
	var atk_cd := maxf(0.0, _f(state.get("attack_cd"), 0.0) - dt)
	state["attack_cd"] = atk_cd

	var zg := _b(state.get("zero_g_mode"), false)
	var p_alive := _b(env.get("player_alive"), true)
	var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
	var p_vel := _v3(env.get("player_vel"), Vector3.ZERO)
	var level_state := _s(env.get("level_state"), "fight")
	var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
	var contact_windows: Dictionary = env.get("contact_windows", {}) as Dictionary if env.get("contact_windows") is Dictionary else {}
	var body_r := _f(env.get("body_radius"), ARC_BODY_RADIUS)
	var body_h := _f(env.get("body_height"), ARC_BODY_HEIGHT)
	var center_off := _v3(env.get("center_offset"), Vector3.UP * (body_h * 0.5))
	var advance_clip := _b(env.get("advance_clip"), true)
	var self_id := _i(state.get("id"), 0)
	var self_slot := _i(state.get("slot_idx"), -1)
	var other_enemies: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []

	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var yaw := _f(state.get("yaw"), 0.0)
	var clip := _s(state.get("clip"), "idle")
	var clip_t := _f(state.get("clip_time"), 0.0)

	if zg:
		var zg_vel := _v3(state.get("zero_g_vel"), _v3(state.get("vel"), Vector3.ZERO))
		var accel := Vector3.ZERO
		if p_alive and level_state == "fight":
			var to_p := p_pos - pos
			var dist := to_p.length()
			var dir3 := to_p / maxf(dist, 0.001)
			var desired_yaw := atan2(dir3.x, dir3.z)
			yaw = rotate_toward(yaw, desired_yaw, dt * 8.5)
			if clip == "idle" or clip == "run" or clip.is_empty():
				var sep := Vector3.ZERO
				for o_v in other_enemies:
					if not (o_v is Dictionary):
						continue
					var sh_o := ActorSep.pod_enemy_collision_shape(o_v as Dictionary)
					if not _b(sh_o.get("active"), false):
						continue
					var oid := _i(sh_o.get("id"), 0)
					if oid != 0 and oid == self_id:
						continue
					var steer_r := maxf(4.5, body_r + _f(sh_o.get("r"), 1.0) + 1.8)
					var away := (pos + center_off) - _v3(sh_o.get("center"), Vector3.ZERO)
					var d2 := away.length_squared()
					if d2 < steer_r * steer_r and d2 > 0.0001:
						var d := sqrt(d2)
						sep += (away / d) * ((steer_r - d) / steer_r)
				var rel_close := maxf(0.0, (zg_vel - p_vel).dot(dir3))
				var windup_lead := clampf(rel_close * 0.28, 0.0, 8.5)
				var swing_trigger_dist := 3.6 + windup_lead
				if dist <= swing_trigger_dist and atk_cd <= 0.0:
					var atk_cnt := _i(state.get("attack_count"), _i(state.get("atk_serial"), 0)) + 1
					state["attack_count"] = atk_cnt
					state["atk_serial"] = atk_cnt
					state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
					var choose_cb := _cb(env, "choose_attack_cb")
					var next_clip: String = String(choose_cb.call()) if choose_cb.is_valid() else ("attack1" if (atk_cnt % 2) != 0 else "attack2")
					var cinfo := _arc_clip_info(next_clip, contact_windows)
					var c_dur := float(cinfo["duration"])
					clip = next_clip
					clip_t = 0.0
					state["attack_hit_from"] = float(cinfo["hit_from"])
					state["attack_hit_to"] = float(cinfo["hit_to"])
					state["attack_cd"] = c_dur + 0.36
					state["attack_hit_swing"] = false
					events["play_anim"] = next_clip
					events["play_anim_force"] = false
					_push_event(events, "sfx", {"cue": "swing_light", "pos": pos + center_off, "gain": 0.44})
				else:
					var lead_t := clampf(dist / 78.0, 0.0, 0.55)
					var intercept := (p_pos + p_vel * lead_t) - pos
					var idir := intercept.normalized() if intercept.length_squared() > 0.001 else dir3
					var max_spd := 70.0 if dist > 16.0 else 36.0
					var desired_dir := (idir + sep * 0.65).normalized()
					var desired_vel := desired_dir * max_spd
					accel = (desired_vel - zg_vel).limit_length(155.0)
					zg_vel += accel * dt
					if clip != "run":
						clip = "run"
						clip_t = 0.0
						events["play_anim"] = "run"
						events["play_anim_force"] = false
			else:
				var cinfo_cur := _arc_clip_info(clip, contact_windows)
				var is_atk_zg := (clip == "attack1" or clip == "attack2")
				var hf_zg := _f(state.get("attack_hit_from"), float(cinfo_cur["hit_from"]))
				var rem_windup := hf_zg - clip_t
				var want_vel := p_vel
				if is_atk_zg and rem_windup > 0.02:
					var strike_spot := p_pos + p_vel * rem_windup - dir3 * 2.25
					var rel_want := ((strike_spot - pos) / rem_windup - p_vel).limit_length(36.0)
					want_vel = p_vel + rel_want
				else:
					want_vel = p_vel + dir3 * clampf((dist - 2.15) * 6.0, -8.0, 8.0)
				accel = (want_vel - zg_vel).limit_length(320.0)
				zg_vel += accel * dt
				if dist < 2.2:
					var close_v := (zg_vel - p_vel).dot(dir3)
					if close_v > 0.0:
						zg_vel -= dir3 * close_v
			var prev_c := pos + center_off
			pos += zg_vel * dt
			var cur_c := pos + center_off
			var p_c := p_pos + Vector3.UP * 1.85
			var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c, ActorSep.PLAYER_RADIUS + body_r + 0.1)
			if not safe_c.is_equal_approx(cur_c):
				pos += safe_c - cur_c
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c, p_c)
			var cur_c_peer := pos + center_off
			var peer_res := ActorSep.constrain_enemy_from_peers_3d(self_id, self_slot, prev_c, cur_c_peer, zg_vel, body_r, other_enemies)
			var safe_peer_c: Vector3 = peer_res["center"]
			if not safe_peer_c.is_equal_approx(cur_c_peer):
				pos += safe_peer_c - cur_c_peer
				zg_vel = peer_res["vel"]

		if advance_clip and (clip == "attack1" or clip == "attack2" or clip == "block"):
			clip_t += dt
			var dur_end := float(_arc_clip_info(clip, contact_windows)["duration"])
			if clip_t >= dur_end:
				clip = "idle"
				clip_t = 0.0
				state["attack_hit_swing"] = false

		state["pos"] = pos
		state["yaw"] = yaw
		state["zero_g_vel"] = zg_vel
		state["vel"] = zg_vel
		state["clip"] = clip
		state["clip_time"] = clip_t
		events["zero_g_accel"] = accel
		events["pace"] = 0.0
		return events

	# --- Ground ArcSentinel ---
	var on_deck := _b(env.get("on_deck"), _b(state.get("on_deck"), false))
	var same_car := _b(env.get("same_car"), false)
	var ground_move := _cb(env, "ground_move")
	var support_floor := _cb(env, "support_floor")
	var waypoint_cb := _cb(env, "waypoint")
	var wp_budget_cb := _cb(env, "wp_budget_cb")
	var melee_clear_cb := _cb(env, "melee_clear")
	var parent_basis: Basis = env.get("parent_basis", Basis.IDENTITY) as Basis if env.get("parent_basis") is Basis else Basis.IDENTITY
	var inv_parent := parent_basis.orthonormalized().inverse()
	var gravity := _f(params.get("jump.gravity"), _f(env.get("gravity"), 24.0))

	# 1. Settle on ground
	var fall_spd := _f(state.get("fall_speed"), 0.0)
	var grounded := true
	if support_floor.is_valid():
		var floor_y: float = float(support_floor.call(pos))
		if on_deck:
			pos.y = floor_y
			fall_spd = 0.0
			grounded = true
		elif pos.y <= floor_y + 0.04:
			if pos.y < floor_y:
				pos.y = floor_y
			fall_spd = 0.0
			grounded = true
		else:
			fall_spd += gravity * dt
			pos.y = maxf(floor_y, pos.y - fall_spd * dt)
			if pos.y > floor_y:
				state["attack_hit_swing"] = true
				if clip != "idle":
					clip = "idle"
					clip_t = 0.0
					events["play_anim"] = "idle"
					events["play_anim_force"] = false
				grounded = false
			else:
				fall_spd = 0.0
				grounded = true
	state["fall_speed"] = fall_spd

	var start_ground_pos := pos
	var self_car_id := _i(state.get("stand_car_id"), _i(env.get("stand_car_id"), 0))
	var pace := 0.0
	var vel := Vector3.ZERO
	if grounded and p_alive and level_state == "fight" and (clip == "idle" or clip == "run" or clip.is_empty()):
		var offset := (p_pos - pos).slide(Vector3.UP)
		var distance := offset.length()
		var same_level := (not ground_move.is_valid()) or absf(p_pos.y - pos.y) <= ARC_STRIKE_HEIGHT
		var clear := same_level
		if clear:
			if melee_clear_cb.is_valid():
				clear = bool(melee_clear_cb.call(pos + center_off, p_pos + Vector3.UP * 1.4, dt))
			else:
				var lgeom: RefCounted = env.get("level_geometry", null) as RefCounted if env.get("level_geometry") is RefCounted else null
				if lgeom != null and lgeom.has_method("segment_clear"):
					clear = bool(lgeom.call("segment_clear", pos + center_off, p_pos + Vector3.UP * 1.4))

		var chase := p_pos
		if on_deck:
			state["wp_valid"] = false
		elif waypoint_cb.is_valid() and (not clear or distance > 3.25):
			var wp_age := _f(state.get("wp_age"), 0.0) - dt
			var wp_valid := _b(state.get("wp_valid"), false)
			var wp_from := _v3(state.get("wp_from"), Vector3.ZERO)
			var wp_goal := _v3(state.get("wp_goal"), Vector3.ZERO)
			var wp_next := _v3(state.get("wp_next"), p_pos)
			if not wp_valid or wp_age <= 0.0 \
					or pos.distance_squared_to(wp_from) > 0.36 \
					or p_pos.distance_squared_to(wp_goal) > 0.36 \
					or pos.distance_squared_to(wp_next) < 0.16:
				var take_ok: bool = bool(wp_budget_cb.call()) if wp_budget_cb.is_valid() else true
				if take_ok:
					wp_next = waypoint_cb.call(pos, p_pos) as Vector3
					wp_from = pos
					wp_goal = p_pos
					wp_age = 0.22
					wp_valid = true
				else:
					wp_age = 0.0
			state["wp_age"] = wp_age
			state["wp_valid"] = wp_valid
			state["wp_from"] = wp_from
			state["wp_goal"] = wp_goal
			state["wp_next"] = wp_next
			if wp_valid:
				chase = wp_next
		else:
			state["wp_valid"] = false

		if on_deck and not same_car and distance > 4.5:
			var home_w := _v3(env.get("deck_home_world"), pos)
			var to_home := (home_w - pos).slide(Vector3.UP)
			var face_dir := to_home if to_home.length_squared() > 0.42 else offset
			var local_face := (inv_parent * face_dir).slide(Vector3.UP)
			var desired_idle := atan2(local_face.x, local_face.z) if local_face.length_squared() > 0.0001 else yaw
			yaw = rotate_toward(yaw, desired_idle, dt * 6.0)
			if to_home.length() > 0.65 and dt > 0.0:
				var mres := _arc_move_toward(pos, home_w, to_home, yaw, parent_basis, body_r, body_h, on_deck, ground_move, params, dt)
				pos = mres["pos"]
				pace = float(mres["pace"])
				vel = mres["vel"]
				var home_clip := "run" if pace > 0.04 else "idle"
				if clip != home_clip:
					clip = home_clip
					clip_t = 0.0
					events["play_anim"] = home_clip
					events["play_anim_force"] = false
			elif clip != "idle":
				clip = "idle"
				clip_t = 0.0
				events["play_anim"] = "idle"
				events["play_anim_force"] = false
		else:
			var heading := (chase - pos).slide(Vector3.UP)
			var sep := Vector3.ZERO
			for o_v in other_enemies:
				if not (o_v is Dictionary):
					continue
				var sh_g := ActorSep.pod_enemy_collision_shape(o_v as Dictionary)
				if not _b(sh_g.get("active"), false):
					continue
				var oid := _i(sh_g.get("id"), 0)
				if oid != 0 and oid == self_id:
					continue
				var op := _v3(sh_g.get("pos"), Vector3.ZERO)
				if not ActorSep.vertical_overlaps(pos, body_h, op, _f(sh_g.get("h"), 3.2)):
					continue
				var steer_rg := maxf(2.8, body_r + _f(sh_g.get("r"), 0.96) + 0.85)
				var away := (pos - op).slide(Vector3.UP)
				var d2 := away.length_squared()
				if d2 < steer_rg * steer_rg:
					if d2 < 0.001:
						var o_slot := _i(sh_g.get("slot_idx"), -1)
						away = ActorSep._tie_break_dir_xz(self_id, self_slot, oid, o_slot)
						d2 = 1.0
					var d := sqrt(d2)
					sep += (away / d) * ((steer_rg - d) / steer_rg)
			if sep.length_squared() > 0.001 and heading.length_squared() > 0.01:
				heading = (heading.normalized() + sep * 0.85).normalized() * heading.length()
			var local_h := (inv_parent * heading).slide(Vector3.UP)
			var desired := atan2(local_h.x, local_h.z) if local_h.length_squared() > 0.0001 else yaw
			yaw = rotate_toward(yaw, desired, dt * 6.0)
			if distance <= 3.25 and clear and atk_cd <= 0.0:
				var atk_cnt := _i(state.get("attack_count"), _i(state.get("atk_serial"), 0)) + 1
				state["attack_count"] = atk_cnt
				state["atk_serial"] = atk_cnt
				state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
				var choose_cb := _cb(env, "choose_attack_cb")
				var next_clip: String = String(choose_cb.call()) if choose_cb.is_valid() else ("attack1" if (atk_cnt % 2) != 0 else "attack2")
				var cinfo := _arc_clip_info(next_clip, contact_windows)
				var c_dur := float(cinfo["duration"])
				clip = next_clip
				clip_t = 0.0
				state["attack_hit_from"] = float(cinfo["hit_from"])
				state["attack_hit_to"] = float(cinfo["hit_to"])
				state["attack_cd"] = c_dur + 0.43
				state["attack_hit_swing"] = false
				events["play_anim"] = next_clip
				events["play_anim_force"] = false
				_push_event(events, "sfx", {"cue": "swing_light", "pos": pos + center_off, "gain": 0.44})
			elif (distance > 2.65 or not same_level) and dt > 0.0:
				var mres := _arc_move_toward(pos, p_pos, heading, yaw, parent_basis, body_r, body_h, on_deck, ground_move, params, dt)
				pos = mres["pos"]
				pace = float(mres["pace"])
				vel = mres["vel"]
				var movement_clip := "run" if pace > 0.04 else "idle"
				if clip != movement_clip:
					clip = movement_clip
					clip_t = 0.0
					events["play_anim"] = movement_clip
					events["play_anim_force"] = false
			elif clip != "idle":
				clip = "idle"
				clip_t = 0.0
				events["play_anim"] = "idle"
				events["play_anim_force"] = false

	if grounded and p_alive:
		var sep_gp := ActorSep.constrain_enemy_from_player_xz(pos, pos, body_h, p_pos, ActorSep.PLAYER_RADIUS + body_r, ground_move)
		if not sep_gp.is_equal_approx(pos):
			pos = sep_gp
	if grounded and not other_enemies.is_empty():
		pos = ActorSep.constrain_enemy_from_peers_xz(self_id, self_slot, start_ground_pos, pos, body_r, body_h, other_enemies, ground_move, self_car_id)

	var has_bounds := _b(env.get("has_bounds"), false)
	if has_bounds and not ground_move.is_valid():
		var bounds: AABB = env.get("bounds", AABB()) as AABB
		pos.x = clampf(pos.x, bounds.position.x + body_r, bounds.end.x - body_r)
		pos.z = clampf(pos.z, bounds.position.z + body_r, bounds.end.z - body_r)

	if advance_clip and (clip == "attack1" or clip == "attack2" or clip == "block"):
		clip_t += dt
		var dur_g := float(_arc_clip_info(clip, contact_windows)["duration"])
		if clip_t >= dur_g:
			clip = "idle"
			clip_t = 0.0
			state["attack_hit_swing"] = false

	state["pos"] = pos
	state["vel"] = vel
	state["yaw"] = yaw
	state["clip"] = clip
	state["clip_time"] = clip_t
	events["pace"] = pace
	events["grounded"] = grounded
	return events


static func _arc_move_toward(from: Vector3, target: Vector3, heading: Vector3, yaw: float,
		parent_basis: Basis, body_r: float, body_h: float, on_deck: bool,
		ground_move: Callable, params: Dictionary, dt: float) -> Dictionary:
	var speed := minf(_f(params.get("mob.speed"), 8.8), 8.0)
	var forward := (parent_basis * Vector3(sin(yaw), 0.0, cos(yaw))).normalized()
	var min_sep := ActorSep.PLAYER_RADIUS + body_r
	if ground_move.is_valid():
		var min_dot := 0.05 if on_deck else 0.25
		if heading.length_squared() < 1e-8 or heading.normalized().dot(forward) < min_dot:
			return {"pos": from, "pace": 0.0, "vel": Vector3.ZERO}
		var desired := from + heading.limit_length(speed * dt)
		var at: Vector3 = ground_move.call(from, desired) as Vector3
		at = ActorSep.constrain_enemy_from_player_xz(from, at, body_h, target, min_sep, ground_move)
		var dp := (at - from).slide(Vector3.UP)
		return {"pos": at, "pace": dp.length() / maxf(dt, 1e-4), "vel": dp / maxf(dt, 1e-4)}
	var free_goal := from + forward * speed * dt
	var res_pos := ActorSep.constrain_enemy_from_player_xz(from, free_goal, body_h, target, min_sep)
	var dp2 := (res_pos - from).slide(Vector3.UP)
	return {"pos": res_pos, "pace": dp2.length() / maxf(dt, 1e-4), "vel": dp2 / maxf(dt, 1e-4)}


# ============================================================================
# 2. WheelSentry (Ground + Zero-G + #55 Hull Cover)
# ============================================================================

static func wheel_gun_height(pitch: float, deployment: float) -> float:
	return 2.88 - 0.14 * deployment + absf(sin(pitch)) * 0.60


static func wheel_gun_angles(local_pt: Vector3, cur_turret_yaw: float, deployment: float,
		shot_origin_local := WHEEL_SHOT_ORIGIN_LOCAL) -> Vector2:
	var yaw := atan2(-local_pt.x, -local_pt.z) if Vector2(local_pt.x, local_pt.z).length_squared() >= 0.0001 else cur_turret_yaw
	var horizontal := Vector2(local_pt.x, local_pt.z).length()
	var muzzle_y := shot_origin_local.y
	var pitch := 0.0
	for _sample in 3:
		var dy := local_pt.y - wheel_gun_height(pitch, deployment)
		var dlen := maxf(0.08, Vector2(horizontal, dy).length())
		pitch = atan2(dy, horizontal) - asin(clampf(muzzle_y / dlen, -1.0, 1.0))
	return Vector2(pitch, yaw)


static func wheel_muzzle_world(pos: Vector3, rig_basis: Basis, turret_yaw: float, turret_pitch: float,
		deployment: float, shot_origin_local := WHEEL_SHOT_ORIGIN_LOCAL) -> Vector3:
	var local_axes := Basis.from_euler(Vector3(turret_pitch, turret_yaw, 0.0))
	var local_muzzle := Vector3.UP * wheel_gun_height(turret_pitch, deployment) + local_axes * shot_origin_local
	return pos + rig_basis * local_muzzle


static func _wheel_cylinder_entry(offset: Vector3, forward: Vector3, width: float, height: float) -> float:
	var radial := Vector2(offset.x, offset.z)
	var horizontal := Vector2(forward.x, forward.z)
	var speed_squared := horizontal.length_squared()
	var outside := radial.length_squared() - width * width
	var entry := 0.0
	var leave := INF
	if speed_squared > 0.0:
		var approach := radial.dot(horizontal)
		var discriminant := approach * approach - speed_squared * outside
		if discriminant < 0.0:
			return INF
		var half_span := sqrt(discriminant)
		entry = maxf(entry, (-approach - half_span) / speed_squared)
		leave = (-approach + half_span) / speed_squared
	elif outside > 0.0:
		return INF
	if forward.y != 0.0:
		var lower := -offset.y / forward.y
		var upper := (height - offset.y) / forward.y
		entry = maxf(entry, minf(lower, upper))
		leave = minf(leave, maxf(lower, upper))
	elif offset.y < 0.0 or offset.y > height:
		return INF
	return entry if entry <= leave else INF


## Exact mirror of WheelSentryBeam.trace_obstruction() (including #55 hull_boxes/hull_tris
## and sentinel floor_y <= -9000.0 skip), with optional LevelGeometry fallback for POD snapshots.
static func trace_beam_obstruction(origin: Vector3, forward: Vector3, arena: Dictionary,
		level_geometry: RefCounted = null) -> float:
	var closest := INF
	var has_arena_hull := false
	if not arena.is_empty():
		for solid_v in arena.get("solids", []):
			if not (solid_v is AABB):
				continue
			var solid := solid_v as AABB
			if solid.has_point(origin):
				return 0.0
			var point: Variant = solid.intersects_ray(origin, forward)
			if point != null:
				var dist_s := ((point as Vector3) - origin).dot(forward)
				if dist_s >= 0.0:
					closest = minf(closest, dist_s)

		var floor_y := _f(arena.get("floor_y"), 0.0)
		if arena.has("floor_y") and floor_y > -9000.0 and forward.y < 0.0 and origin.y >= floor_y:
			var dist_f := (floor_y - origin.y) / forward.y
			var landing := origin + forward * dist_f
			var bounds: AABB = arena.get("bounds", AABB()) as AABB if arena.get("bounds") is AABB else AABB()
			if not bounds.has_surface() or (landing.x >= bounds.position.x and landing.x <= bounds.end.x
					and landing.z >= bounds.position.z and landing.z <= bounds.end.z):
				closest = minf(closest, dist_f)

		var origin_xz := Vector2(origin.x, origin.z)
		var forward_xz := Vector2(forward.x, forward.z)
		for wall_v in arena.get("walls", []):
			if not (wall_v is Dictionary):
				continue
			var wall := wall_v as Dictionary
			var edge: Vector2 = (wall["b"] as Vector2) - (wall["a"] as Vector2)
			var determinant := forward_xz.cross(edge)
			if absf(determinant) < 0.000001:
				continue
			var offset: Vector2 = (wall["a"] as Vector2) - origin_xz
			var dist_w := offset.cross(edge) / determinant
			var along_wall := offset.cross(forward_xz) / determinant
			var height := origin.y + forward.y * dist_w
			var bottom := _f(wall.get("base_y"), floor_y)
			var top := _f(wall.get("h"), 0.0) if wall.has("base_y") else bottom + _f(wall.get("h"), 0.0)
			if dist_w >= 0.0 and along_wall >= 0.0 and along_wall <= 1.0 \
					and height >= bottom and height <= top:
				closest = minf(closest, dist_w)

		for obj_v in arena.get("cover", []):
			if not (obj_v is Dictionary):
				continue
			var obj := obj_v as Dictionary
			var bottom_c: Vector3 = obj["c"]
			var size := maxf(0.01, _f(obj.get("r"), 0.0) - 1.2)
			var dist_c := _wheel_cylinder_entry(origin - bottom_c, forward, size, _f(obj.get("h"), 4.0))
			closest = minf(closest, dist_c)

		var hboxes_v: Variant = arena.get("hull_boxes")
		if hboxes_v is Array and not (hboxes_v as Array).is_empty():
			has_arena_hull = true
			for hbox_v in (hboxes_v as Array):
				if not (hbox_v is AABB):
					continue
				var hbox := hbox_v as AABB
				if hbox.has_point(origin):
					return 0.0
				var hpt: Variant = hbox.intersects_ray(origin, forward)
				if hpt != null:
					var hdist := ((hpt as Vector3) - origin).dot(forward)
					if hdist >= 0.0:
						closest = minf(closest, hdist)

		var htris_v: Variant = arena.get("hull_tris")
		if htris_v is PackedVector3Array and (htris_v as PackedVector3Array).size() >= 3:
			has_arena_hull = true
			var htris := htris_v as PackedVector3Array
			var haabb_v: Variant = arena.get("hull_aabb")
			var test_tris := true
			if haabb_v is AABB and (haabb_v as AABB).has_volume():
				var haabb := haabb_v as AABB
				if not haabb.has_point(origin) and haabb.intersects_ray(origin, forward) == null:
					test_tris = false
			if test_tris:
				var tri_best := INF
				var tri_exit_hit := false
				var i := 0
				var count := htris.size()
				while i + 2 < count:
					var v0 := htris[i]
					var v1 := htris[i + 1]
					var v2 := htris[i + 2]
					i += 3
					var hit_pt: Variant = Geometry3D.ray_intersects_triangle(origin, forward, v0, v1, v2)
					if hit_pt != null:
						var dist_t := ((hit_pt as Vector3) - origin).dot(forward)
						if dist_t >= 0.0 and dist_t < tri_best:
							tri_best = dist_t
							var out_n := (v2 - v0).cross(v1 - v0)
							tri_exit_hit = out_n.dot(forward) > 1e-4
				if tri_best < INF:
					closest = minf(closest, 0.0 if tri_exit_hit else tri_best)

	# Fallback for POD snapshots when arena dict omits hull/solids but LevelGeometry is available
	if level_geometry != null and level_geometry.has_method("raycast"):
		var need_geom := arena.is_empty() or (not has_arena_hull and _b(level_geometry.get("_has_hull"), false))
		if need_geom:
			var occ: Variant = level_geometry.call("raycast", origin, origin + forward * 400.0)
			if occ is Dictionary and not (occ as Dictionary).is_empty():
				var hp: Vector3 = (occ as Dictionary).get("point", origin)
				var gd := (hp - origin).dot(forward)
				if gd >= 0.0:
					closest = minf(closest, gd)
	return closest


static func solve_intercept_time(origin: Vector3, target_pos: Vector3, rel_vel: Vector3,
		bullet_speed: float, max_t := 8.0) -> float:
	var d := target_pos - origin
	var a := rel_vel.dot(rel_vel) - bullet_speed * bullet_speed
	var b := 2.0 * d.dot(rel_vel)
	var c := d.dot(d)
	var best_t := -1.0
	if absf(a) < 1e-4:
		if absf(b) > 1e-4:
			var t0_lin := -c / b
			if t0_lin > 0.001 and t0_lin <= max_t:
				best_t = t0_lin
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a)
			var t2 := (-b + sq) / (2.0 * a)
			if t1 > 0.001 and t1 <= max_t:
				best_t = t1
			if t2 > 0.001 and t2 <= max_t and (best_t < 0.0 or t2 < best_t):
				best_t = t2
	return best_t


static func predict_wheel_intercept(pos: Vector3, rig_basis: Basis, cur_turret_yaw: float,
		deployment: float, max_pitch: float, origin: Vector3, target_pt: Vector3,
		rel_vel: Vector3, bullet_speed: float, shot_origin_local := WHEEL_SHOT_ORIGIN_LOCAL) -> Vector3:
	if bullet_speed <= 0.1 or rel_vel.length_squared() < 1e-5:
		return target_pt
	var inv_b := rig_basis.inverse()
	var muzzle := origin
	var t := clampf(muzzle.distance_to(target_pt) / bullet_speed, 0.0, 4.0)
	var predicted := target_pt
	for _iter in 4:
		var t_sol := solve_intercept_time(muzzle, target_pt, rel_vel, bullet_speed, 8.0)
		var t_next := t_sol if t_sol >= 0.0 else clampf(muzzle.distance_to(target_pt) / bullet_speed, 0.0, 2.0)
		predicted = target_pt + rel_vel * t_next
		var aim := wheel_gun_angles(inv_b * (predicted - pos), cur_turret_yaw, deployment, shot_origin_local)
		var pitch := clampf(aim.x, -max_pitch, max_pitch)
		muzzle = wheel_muzzle_world(pos, rig_basis, aim.y, pitch, deployment, shot_origin_local)
		if absf(t_next - t) < 0.0002:
			t = t_next
			break
		t = t_next
	return target_pt + rel_vel * t


static func _wheel_target_point(p_pos: Vector3, p_up: Vector3, zg: bool) -> Vector3:
	var up_axis := p_up.normalized() if (zg and p_up.length_squared() > 0.001) else Vector3.UP
	return p_pos + up_axis * 2.15


static func _wheel_max_pitch(zg: bool, on_deck: bool) -> float:
	if zg:
		return WHEEL_MAX_GUN_PITCH_ZG
	if on_deck:
		return WHEEL_MAX_GUN_PITCH_DECK
	return WHEEL_MAX_GUN_PITCH


static func _wheel_light_speed(zg: bool, params: Dictionary) -> float:
	var spd := _f(params.get("archer.arrow_speed"), 30.0)
	return maxf(spd, 76.0) if zg else spd


static func _wheel_aim_at(state: Dictionary, rig_basis: Basis, point: Vector3, weight: float,
		max_pitch: float, shot_origin_local: Vector3) -> void:
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var tyaw := _f(state.get("turret_yaw"), _f(state.get("yaw"), 0.0))
	var tpitch := _f(state.get("turret_pitch"), 0.0)
	var dep := _f(state.get("deployment"), 0.0)
	var aim := wheel_gun_angles(rig_basis.inverse() * (point - pos), tyaw, dep, shot_origin_local)
	state["turret_yaw"] = lerp_angle(tyaw, aim.y, weight)
	state["turret_pitch"] = lerpf(tpitch, clampf(aim.x, -max_pitch, max_pitch), weight)


static func _wheel_has_shot(state: Dictionary, rig_basis: Basis, point: Vector3, max_pitch: float,
		shot_origin_local: Vector3, arena: Dictionary, lgeom: RefCounted, obs_cb: Callable) -> bool:
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var tyaw := _f(state.get("turret_yaw"), _f(state.get("yaw"), 0.0))
	var dep := _f(state.get("deployment"), 0.0)
	var aim := wheel_gun_angles(rig_basis.inverse() * (point - pos), tyaw, dep, shot_origin_local)
	if absf(aim.x) > max_pitch:
		return false
	var local_axes := Basis.from_euler(Vector3(aim.x, aim.y, 0.0))
	var muzzle := pos + rig_basis * (Vector3.UP * wheel_gun_height(aim.x, dep) + local_axes * shot_origin_local)
	var world_fwd := (rig_basis * (-local_axes.z)).normalized()
	var offset := point - muzzle
	if offset.dot(world_fwd) <= 0.10:
		return false
	var obs_d: float = float(obs_cb.call(muzzle, world_fwd)) if obs_cb.is_valid() else trace_beam_obstruction(muzzle, world_fwd, arena, lgeom)
	return obs_d >= offset.length()


static func _wheel_clear_roll(pos: Vector3, travel: Vector3, ground_roll: Callable,
		clamp_pos: Callable, scale_factor: float, bounds: AABB, has_bounds: bool, body_r: float) -> float:
	if travel.is_zero_approx():
		return 1.0
	var goal := pos + travel
	if ground_roll.is_valid():
		var reachable: Vector3 = ground_roll.call(pos, goal) as Vector3
		return clampf((reachable - pos).dot(travel) / travel.length_squared(), 0.0, 1.0)
	if clamp_pos.is_valid():
		if (clamp_pos.call(goal, scale_factor) as Vector3).is_equal_approx(goal):
			return 1.0
		var safe := 0.0
		var blocked := 1.0
		for _i in 6:
			var share := (safe + blocked) * 0.5
			var pt := pos + travel * share
			if (clamp_pos.call(pt, scale_factor) as Vector3).is_equal_approx(pt):
				safe = share
			else:
				blocked = share
		return safe
	if has_bounds:
		var clamped := Vector3(
			clampf(goal.x, bounds.position.x + body_r, bounds.end.x - body_r),
			goal.y,
			clampf(goal.z, bounds.position.z + body_r, bounds.end.z - body_r)
		)
		if clamped.is_equal_approx(goal):
			return 1.0
		return clampf((clamped - pos).dot(travel) / travel.length_squared(), 0.0, 1.0)
	return 1.0


static func _wheel_target_yaw(offset: Vector3, rig_basis: Basis, cur_wheel_yaw: float) -> float:
	var loff := rig_basis.inverse() * offset
	if Vector2(loff.x, loff.z).length_squared() < 0.0001:
		return cur_wheel_yaw
	return atan2(-loff.x, -loff.z)


static func _wheel_wants_retreat(state: Dictionary, flat: Vector3, p_horiz_vel: Vector3, params: Dictionary) -> bool:
	var keep := _f(params.get("archer.keep_dist"), 10.9 * U)
	var dir_away := -flat.normalized() if flat.length_squared() > 1e-8 else Vector3.ZERO
	var pressing := p_horiz_vel.dot(dir_away) >= WHEEL_APPROACH_SPEED
	var factor := 0.94
	if pressing:
		factor = 1.28
	if _b(state.get("retreating"), false):
		factor += 0.10
	var ret := flat.length_squared() < pow(keep * factor, 2.0)
	state["retreating"] = ret
	return ret


static func _wheel_drive(state: Dictionary, facing: float, steer: float, desired_speed: float,
		dt: float, evading: bool, env: Dictionary, events: Dictionary) -> void:
	var wheel_speed := _f(state.get("wheel_speed"), 0.0)
	var cur_yaw := _f(state.get("yaw"), 0.0)
	var changing_gear := wheel_speed * desired_speed < 0.0
	var heading := facing if changing_gear else facing + steer
	var turn_speed := WHEEL_RETREAT_STEER_SPEED if evading else WHEEL_STEER_SPEED
	var yaw := rotate_toward(cur_yaw, heading, turn_speed * dt)
	state["yaw"] = yaw
	var deviation := absf(angle_difference(heading if evading else facing, yaw))
	var alignment := 1.0 - smoothstep(deg_to_rad(39.0), deg_to_rad(69.0), deviation)
	var speed := 0.0 if changing_gear else desired_speed * alignment
	var accel := WHEEL_RETREAT_ACCEL if evading else WHEEL_DRIVE_ACCEL
	if is_zero_approx(speed) or absf(speed) < absf(wheel_speed):
		accel = WHEEL_BRAKE_DECEL
	wheel_speed = move_toward(wheel_speed, speed, accel * dt)
	state["wheel_speed"] = wheel_speed

	var pos := _v3(state.get("pos"), Vector3.ZERO)
	if is_zero_approx(wheel_speed):
		state["vel"] = Vector3.ZERO
		events["wheel_roll_delta"] = 0.0
		return
	var rig_basis: Basis = env.get("rig_basis", Basis.IDENTITY) as Basis if env.get("rig_basis") is Basis else Basis.IDENTITY
	var local_fwd := -Vector3(sin(yaw), 0.0, cos(yaw))
	var forward := (rig_basis * local_fwd).slide(Vector3.UP)
	forward = forward.normalized() if forward.length_squared() > 1e-4 else local_fwd
	var travel := forward * wheel_speed * dt
	var ground_roll := _cb(env, "ground_move")
	var clamp_pos := _cb(env, "clamp_pos")
	var scale_factor := _f(env.get("scale_factor"), 1.0)
	var body_r := _f(env.get("body_radius"), WHEEL_BODY_RADIUS)
	var body_h := _f(env.get("body_height"), WHEEL_BODY_HEIGHT)
	var bounds: AABB = env.get("bounds", AABB()) as AABB if env.get("bounds") is AABB else AABB()
	var has_bounds := _b(env.get("has_bounds"), false)
	var goal: Vector3
	if ground_roll.is_valid():
		goal = ground_roll.call(pos, pos + travel) as Vector3
	else:
		var share := _wheel_clear_roll(pos, travel, ground_roll, clamp_pos, scale_factor, bounds, has_bounds, body_r)
		goal = pos + travel * share
	if _b(env.get("player_alive"), true):
		var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
		goal = ActorSep.constrain_enemy_from_player_xz(pos, goal, body_h, p_pos, ActorSep.PLAYER_RADIUS + body_r, ground_roll)
	var w_peers: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
	if not w_peers.is_empty():
		var w_self_id := _i(state.get("id"), 0)
		var w_self_slot := _i(state.get("slot_idx"), -1)
		var w_car_id := _i(state.get("stand_car_id"), _i(env.get("stand_car_id"), 0))
		goal = ActorSep.constrain_enemy_from_peers_xz(w_self_id, w_self_slot, pos, goal, body_r, body_h, w_peers, ground_roll, w_car_id)
	if has_bounds and not ground_roll.is_valid() and not clamp_pos.is_valid():
		goal.x = clampf(goal.x, bounds.position.x + body_r, bounds.end.x - body_r)
		goal.z = clampf(goal.z, bounds.position.z + body_r, bounds.end.z - body_r)
	var dist_moved := pos.distance_to(goal) * signf(wheel_speed)
	state["pos"] = goal
	state["vel"] = (goal - pos) / maxf(dt, 1e-4)
	events["wheel_roll_delta"] = dist_moved


static func _wheel_peer_clearance(pos: Vector3, travel: Vector3, body_r: float, body_h: float, self_id: int, peers: Array) -> float:
	if peers.is_empty() or travel.length_squared() < 1e-6:
		return 1.0
	var best_share := 1.0
	for o_v in peers:
		if not (o_v is Dictionary):
			continue
		var sh := ActorSep.pod_enemy_collision_shape(o_v as Dictionary)
		if not _b(sh.get("active"), false):
			continue
		var oid := _i(sh.get("id"), 0)
		if self_id != 0 and oid == self_id:
			continue
		var op := _v3(sh.get("pos"), Vector3.ZERO)
		if not ActorSep.vertical_overlaps(pos, body_h, op, _f(sh.get("h"), 3.2)):
			continue
		var min_d := body_r + _f(sh.get("r"), 1.0) + 0.15
		for frac in [0.35, 0.70, 1.0]:
			var pt := pos + travel * float(frac)
			if Vector2(pt.x - op.x, pt.z - op.z).length() < min_d:
				best_share = minf(best_share, float(frac) - 0.35)
				break
	return clampf(best_share, 0.0, 1.0)


static func _wheel_back_away(state: Dictionary, facing: float, dt: float, env: Dictionary, events: Dictionary) -> void:
	state["orbit_gear"] = -1.0
	var yaw := _f(state.get("yaw"), 0.0)
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
	var gap := (p_pos - pos).slide(Vector3.UP)
	if gap.length_squared() < WHEEL_OVERLAP_DIST * WHEEL_OVERLAP_DIST:
		facing = yaw
	var steer_delay := _f(state.get("steer_delay"), 0.0)
	var escape_yaw := _f(state.get("escape_yaw"), facing)
	var rig_basis: Basis = env.get("rig_basis", Basis.IDENTITY) as Basis if env.get("rig_basis") is Basis else Basis.IDENTITY
	var ground_roll := _cb(env, "ground_move")
	var clamp_pos := _cb(env, "clamp_pos")
	var scale_factor := _f(env.get("scale_factor"), 1.0)
	var body_r := _f(env.get("body_radius"), WHEEL_BODY_RADIUS)
	var bounds: AABB = env.get("bounds", AABB()) as AABB if env.get("bounds") is AABB else AABB()
	var has_bounds := _b(env.get("has_bounds"), false)
	var strafe := _f(state.get("strafe"), 1.0)
	if steer_delay <= 0.0:
		state["steer_delay"] = WHEEL_RETREAT_REPLAN
		escape_yaw = facing
		var w_peers_b: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
		var w_self_id_b := _i(state.get("id"), 0)
		var body_h_b := _f(env.get("body_height"), WHEEL_BODY_HEIGHT)
		var straight := (rig_basis * Vector3(sin(facing), 0.0, cos(facing))) * WHEEL_RETREAT_LOOKAHEAD
		var straight_peer_clear := _wheel_peer_clearance(pos, straight, body_r, body_h_b, w_self_id_b, w_peers_b)
		if minf(_wheel_clear_roll(pos, straight, ground_roll, clamp_pos, scale_factor, bounds, has_bounds, body_r), straight_peer_clear) < 0.98 \
				or absf(angle_difference(yaw, facing)) > deg_to_rad(50.0):
			var best := -INF
			for angle_v in WHEEL_EVASION_ANGLES:
				var angle := float(angle_v)
				var turn := deg_to_rad(angle * strafe)
				var heading := facing + turn
				var rear := (rig_basis * Vector3(sin(heading), 0.0, cos(heading))) * WHEEL_RETREAT_LOOKAHEAD
				var clearance := _wheel_clear_roll(pos, rear, ground_roll, clamp_pos, scale_factor, bounds, has_bounds, body_r)
				if not ground_roll.is_valid():
					clearance = minf(clearance, _wheel_clear_roll(pos, rear * 0.5, ground_roll, clamp_pos, scale_factor, bounds, has_bounds, body_r))
				clearance = minf(clearance, _wheel_peer_clearance(pos, rear, body_r, body_h_b, w_self_id_b, w_peers_b))
				var score := clearance * 2.1 + cos(angle_difference(yaw, heading)) * 0.60 + cos(turn) * 0.32
				if score > best:
					best = score
					escape_yaw = heading
		state["escape_yaw"] = escape_yaw
	var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
	var retreat_spd := _f(params.get("sentry.retreat_speed"), _f(params.get("archer.speed"), 2.41 * U) * 1.45)
	_wheel_drive(state, facing, angle_difference(facing, escape_yaw), -retreat_spd, dt, true, env, events)


static func _wheel_navigate_ground(state: Dictionary, target_pt: Vector3, dt: float,
		env: Dictionary, events: Dictionary) -> float:
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var flat := (target_pt - pos).slide(Vector3.UP)
	var distance := flat.length()
	var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
	var keep := _f(params.get("archer.keep_dist"), 10.9 * U)
	var approach := distance > keep * 1.35
	var rig_basis: Basis = env.get("rig_basis", Basis.IDENTITY) as Basis if env.get("rig_basis") is Basis else Basis.IDENTITY
	var facing := _wheel_target_yaw(flat, rig_basis, _f(state.get("yaw"), 0.0))
	var p_hvel := _v3(env.get("player_horiz_vel"), _v3(env.get("player_vel"), Vector3.ZERO))
	if _wheel_wants_retreat(state, flat, p_hvel, params):
		_wheel_back_away(state, facing, dt, env, events)
	else:
		var orbit_gear := _f(state.get("orbit_gear"), 1.0)
		if distance < keep * 0.90:
			orbit_gear = -1.0
		elif distance > keep * 1.10:
			orbit_gear = 1.0
		state["orbit_gear"] = orbit_gear
		var strafe := _f(state.get("strafe"), 1.0)
		var steer := deg_to_rad(14.0) if approach else WHEEL_ORBIT_STEER
		var sentry_spd := _f(params.get("sentry.speed"), _f(params.get("archer.speed"), 2.41 * U))
		var pace := sentry_spd * (1.0 if approach else 0.62)
		_wheel_drive(state, facing, -strafe * orbit_gear * steer, pace * orbit_gear, dt, false, env, events)
		var rs := SimRngScript.step_state(_i(state.get("rng_state"), 0x24E15E77))
		state["rng_state"] = rs
		if SimRngScript.randf_from_state(rs) < dt * 0.4:
			state["strafe"] = -strafe
	return distance


static func _wheel_navigate_zero_g(state: Dictionary, target_pt: Vector3, dt: float,
		env: Dictionary, events: Dictionary) -> float:
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var zg_vel := _v3(state.get("zero_g_vel"), _v3(state.get("vel"), Vector3.ZERO))
	var to_p := target_pt - pos
	var dist := to_p.length()
	var dir := to_p / maxf(dist, 0.001)
	var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
	var keep := _f(params.get("archer.keep_dist"), 10.9 * U) * 1.45
	var strafe_axis := _v3(state.get("zg_strafe_axis"), Vector3.UP)
	var tangent := dir.cross(strafe_axis)
	if tangent.length_squared() < 0.01:
		tangent = dir.cross(Vector3.RIGHT)
	var orbit_dir := _f(state.get("zg_orbit_dir"), _f(state.get("strafe"), 1.0))
	tangent = tangent.normalized() * orbit_dir
	var radial := 0.0
	if dist > keep * 1.18:
		radial = 1.0
	elif dist < keep * 0.82:
		radial = -1.15
	var bob_t := _f(state.get("zero_g_bob_t"), 0.0) + dt
	state["zero_g_bob_t"] = bob_t
	var slot_ph := float(maxi(_i(state.get("slot_idx"), 0), 0) % 17)
	var vert_bob := sin(bob_t * 1.8 + slot_ph) * 0.35
	var desired_dir := (dir * radial + tangent * 0.85 + Vector3.UP * vert_bob).normalized()
	var max_spd := 10.0 if dist > keep * 1.4 else 7.0
	var desired_vel := desired_dir * max_spd
	var accel := (desired_vel - zg_vel).limit_length(14.0)
	zg_vel += accel * dt
	var body_r := _f(env.get("body_radius"), WHEEL_BODY_RADIUS)
	var body_h := _f(env.get("body_height"), WHEEL_BODY_HEIGHT)
	var center_off := _v3(env.get("center_offset"), Vector3.UP * (body_h * 0.5))
	var prev_c := pos + center_off
	pos += zg_vel * dt
	if _b(env.get("player_alive"), true):
		var cur_c := pos + center_off
		var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
		var p_vel := _v3(env.get("player_vel"), Vector3.ZERO)
		var p_c := p_pos + Vector3.UP * 1.85
		var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c, ActorSep.PLAYER_RADIUS + body_r + 0.1)
		if not safe_c.is_equal_approx(cur_c):
			pos += safe_c - cur_c
			zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c, p_c)
	var w_zg_peers: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
	if not w_zg_peers.is_empty():
		var cur_wc := pos + center_off
		var pres_w := ActorSep.constrain_enemy_from_peers_3d(_i(state.get("id"), 0), _i(state.get("slot_idx"), -1), prev_c, cur_wc, zg_vel, body_r, w_zg_peers)
		var safe_wc: Vector3 = pres_w["center"]
		if not safe_wc.is_equal_approx(cur_wc):
			pos += safe_wc - cur_wc
			zg_vel = pres_w["vel"]
	state["pos"] = pos
	state["zero_g_vel"] = zg_vel
	state["vel"] = zg_vel
	state["yaw"] = rotate_toward(_f(state.get("yaw"), 0.0), atan2(-dir.x, -dir.z), dt * 6.5)
	var rs := SimRngScript.step_state(_i(state.get("rng_state"), 0x24E15E77))
	state["rng_state"] = rs
	if SimRngScript.randf_from_state(rs) < dt * 0.32:
		state["zg_orbit_dir"] = -orbit_dir
	events["zero_g_accel"] = accel
	return dist


static func _wheel_enter(state: Dictionary, next_phase: int) -> void:
	state["phase"] = next_phase
	state["phase_age"] = 0.0
	if next_phase == WHEEL_PHASE_BRAKE:
		state["brace_amount"] = 0.0


static func _wheel_recover(state: Dictionary, cooldown: float, events: Dictionary) -> void:
	events["attack_charge"] = 0.0
	events["attack_charge_heavy"] = true
	state["fire_cd"] = cooldown
	_wheel_enter(state, WHEEL_PHASE_RECOVERY)


static func _wheel_begin_beam(state: Dictionary, target_pt: Vector3, rig_basis: Basis,
		zg: bool, max_pitch: float, shot_origin_local: Vector3,
		arena: Dictionary, lgeom: RefCounted, obs_cb: Callable, events: Dictionary) -> void:
	if not zg:
		state["deployment"] = 1.0
		events["deployment"] = 1.0
	_wheel_aim_at(state, rig_basis, target_pt, 1.0, max_pitch, shot_origin_local)
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var tyaw := _f(state.get("turret_yaw"), _f(state.get("yaw"), 0.0))
	var tpitch := _f(state.get("turret_pitch"), 0.0)
	var dep := _f(state.get("deployment"), 0.0)
	state["locked_pos"] = pos
	state["locked_wheel_yaw"] = _f(state.get("yaw"), 0.0)
	state["locked_turret_yaw"] = tyaw
	state["locked_turret_pitch"] = tpitch
	var bstart := wheel_muzzle_world(pos, rig_basis, tyaw, tpitch, dep, shot_origin_local)
	var local_axes := Basis.from_euler(Vector3(tpitch, tyaw, 0.0))
	var bdir := (rig_basis * (-local_axes.z)).normalized()
	var obs_d: float = float(obs_cb.call(bstart, bdir)) if obs_cb.is_valid() else trace_beam_obstruction(bstart, bdir, arena, lgeom)
	state["has_beam"] = true
	state["beam_start"] = bstart
	state["beam_dir"] = bdir
	state["beam_obstruction"] = obs_d
	state["beam_hit"] = false
	state["beam_hull_spark_cd"] = 0.0
	_wheel_enter(state, WHEEL_PHASE_CHARGE)
	_push_event(events, "beam_events", {"type": "begin", "start": bstart, "dir": bdir, "radius": WHEEL_BEAM_RADIUS, "obstruction": obs_d})
	events["charge_sound"] = {"action": "update", "progress": 0.0, "heavy": true}


static func _wheel_fire_beam_step(state: Dictionary, dt: float, p_alive: bool, zg: bool, events: Dictionary) -> void:
	var beam_dur := WHEEL_BEAM_DURATION_ZG if zg else WHEEL_BEAM_DURATION
	var page := _f(state.get("phase_age"), 0.0)
	if page >= beam_dur:
		state["has_beam"] = false
		_push_event(events, "beam_events", {"type": "clear"})
		events["charge_sound"] = {"action": "stop"}
		_wheel_recover(state, WHEEL_BEAM_COOLDOWN, events)
		return
	var bstart := _v3(state.get("beam_start"), _v3(state.get("pos"), Vector3.ZERO))
	var bdir := _v3(state.get("beam_dir"), Vector3.FORWARD).normalized()
	var obs_d := _f(state.get("beam_obstruction"), INF)
	_push_event(events, "beam_events", {"type": "show_fire", "age": page, "dur": beam_dur})
	if zg and dt > 0.0 and _b(state.get("has_beam"), false) and is_finite(obs_d) and obs_d > 0.05:
		var sp_cd := _f(state.get("beam_hull_spark_cd"), 0.0) - dt
		if sp_cd <= 0.0:
			sp_cd = 0.085
			_push_event(events, "beam_events", {"type": "hull_spark", "pos": bstart + bdir * obs_d, "normal": -bdir})
		state["beam_hull_spark_cd"] = sp_cd
	events["attack_charge"] = 1.0 - page / beam_dur
	events["attack_charge_heavy"] = true
	if not _b(state.get("beam_hit"), false) and p_alive:
		events["beam_check_hit"] = true


static func step_wheel_sentry(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var events: Dictionary = {}
	if dt <= 0.0:
		return events
	state["guard_broken"] = maxf(0.0, _f(state.get("guard_broken"), 0.0) - dt)
	var fire_cd := maxf(0.0, _f(state.get("fire_cd"), 0.0) - dt)
	state["fire_cd"] = fire_cd
	state["steer_delay"] = maxf(0.0, _f(state.get("steer_delay"), 0.0) - dt)
	var page := _f(state.get("phase_age"), 0.0) + dt
	state["phase_age"] = page

	var zg := _b(state.get("zero_g_mode"), false)
	var on_deck := _b(env.get("on_deck"), _b(state.get("on_deck"), false))
	var p_alive := _b(env.get("player_alive"), true)
	var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
	var p_vel := _v3(env.get("player_vel"), Vector3.ZERO)
	var p_hvel := _v3(env.get("player_horiz_vel"), p_vel)
	var p_up := _v3(env.get("player_up"), Vector3.UP)
	var level_state := _s(env.get("level_state"), "fight")
	var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
	var arena: Dictionary = env.get("arena", {}) as Dictionary if env.get("arena") is Dictionary else {}
	var lgeom: RefCounted = env.get("level_geometry", null) as RefCounted if env.get("level_geometry") is RefCounted else null
	var obs_cb := _cb(env, "beam_obstruction_cb")
	var rig_basis: Basis = env.get("rig_basis", Basis.IDENTITY) as Basis if env.get("rig_basis") is Basis else Basis.IDENTITY
	var shot_origin_local := _v3(env.get("shot_origin_local"), WHEEL_SHOT_ORIGIN_LOCAL)
	var max_pitch := _wheel_max_pitch(zg, on_deck)
	var target_pt := _wheel_target_point(p_pos, p_up, zg)
	var phase := _i(state.get("phase"), WHEEL_PHASE_PATROL)

	if not state.has("turret_yaw"):
		state["turret_yaw"] = _f(state.get("yaw"), 0.0)
	if not state.has("turret_pitch"):
		state["turret_pitch"] = 0.0
	if not state.has("deployment"):
		state["deployment"] = 1.0 if (phase == WHEEL_PHASE_CHARGE or phase == WHEEL_PHASE_FIRING) else 0.0

	match phase:
		WHEEL_PHASE_PATROL:
			if not p_alive:
				return events
			_wheel_aim_at(state, rig_basis, target_pt, 1.0 - exp(-7.0 * dt), max_pitch, shot_origin_local)
			var dist := _wheel_navigate_zero_g(state, target_pt, dt, env, events) if zg else _wheel_navigate_ground(state, target_pt, dt, env, events)
			var aggro_range := 320.0 if zg else _f(params.get("archer.aggro_range"), 36.0 * U)
			if dist >= aggro_range or level_state != "fight":
				return events
			var lights_quota := WHEEL_LIGHTS_PER_BEAM_ZG if zg else WHEEL_LIGHTS_PER_BEAM
			var lc := _i(state.get("light_count"), 0)
			var beam_due := lc >= lights_quota and fire_cd <= 0.0
			var pressured := (not zg) and _b(state.get("retreating"), false) and lc > 0 and dist <= WHEEL_PRESSURED_BEAM_DIST
			var wants_beam := dist >= WHEEL_MIN_FIRE_DIST and (beam_due or pressured)
			var wants_light := lc < lights_quota and fire_cd <= 0.0
			if not (wants_beam or wants_light):
				return events
			if not _wheel_has_shot(state, rig_basis, target_pt, max_pitch, shot_origin_local, arena, lgeom, obs_cb):
				return events
			if wants_beam:
				if zg:
					_wheel_begin_beam(state, target_pt, rig_basis, zg, max_pitch, shot_origin_local, arena, lgeom, obs_cb, events)
				else:
					_wheel_enter(state, WHEEL_PHASE_BRAKE)
			else:
				state["light_duration"] = 0.14 if zg else maxf(0.05, _f(params.get("archer.telegraph"), 0.55))
				_wheel_enter(state, WHEEL_PHASE_LIGHT)

		WHEEL_PHASE_BRAKE:
			var pos_b := _v3(state.get("pos"), Vector3.ZERO)
			var offset_b := target_pt - pos_b
			var brace := _f(state.get("brace_amount"), 0.0)
			if brace < 0.63:
				_wheel_drive(state, _wheel_target_yaw(offset_b, rig_basis, _f(state.get("yaw"), 0.0)), 0.0, 0.0, dt, false, env, events)
			_wheel_aim_at(state, rig_basis, target_pt, 1.0 - exp(-10.0 * dt), max_pitch, shot_origin_local)
			if not is_zero_approx(_f(state.get("wheel_speed"), 0.0)):
				return events
			brace = move_toward(brace, 1.0, dt / WHEEL_BRACE_DURATION)
			state["brace_amount"] = brace
			var dep_b := smoothstep(0.0, 1.0, brace)
			state["deployment"] = dep_b
			events["deployment"] = dep_b
			events["attack_charge"] = 0.0
			events["attack_charge_heavy"] = true
			if page < WHEEL_BRAKE_DURATION or brace < 1.0:
				return events
			if not p_alive or not _wheel_has_shot(state, rig_basis, target_pt, max_pitch, shot_origin_local, arena, lgeom, obs_cb):
				_wheel_recover(state, 0.30, events)
			else:
				_wheel_begin_beam(state, target_pt, rig_basis, zg, max_pitch, shot_origin_local, arena, lgeom, obs_cb, events)

		WHEEL_PHASE_LIGHT:
			if p_alive:
				if zg:
					_wheel_navigate_zero_g(state, target_pt, dt, env, events)
				else:
					_wheel_navigate_ground(state, target_pt, dt, env, events)
			if not p_alive:
				events["charge_sound"] = {"action": "stop"}
				events["attack_charge"] = 0.0
				events["attack_charge_heavy"] = false
				_wheel_enter(state, WHEEL_PHASE_PATROL)
				return events
			var pos_l := _v3(state.get("pos"), Vector3.ZERO)
			var dep_l := _f(state.get("deployment"), 0.0)
			var origin_l := wheel_muzzle_world(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), _f(state.get("turret_pitch"), 0.0), dep_l, shot_origin_local)
			var speed_l := _wheel_light_speed(zg, params)
			var car_vel := _v3(env.get("deck_vel"), Vector3.ZERO)
			var rel_vel := p_vel - car_vel
			var aim_tgt := predict_wheel_intercept(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), dep_l, max_pitch, origin_l, target_pt, rel_vel, speed_l, shot_origin_local)
			_wheel_aim_at(state, rig_basis, aim_tgt, 1.0 - exp(-12.0 * dt), max_pitch, shot_origin_local)
			var ldur := maxf(_f(state.get("light_duration"), 0.14 if zg else _f(params.get("archer.telegraph"), 0.55)), 0.05)
			var prog_l := clampf(page / ldur, 0.0, 1.0)
			events["attack_charge"] = prog_l
			events["attack_charge_heavy"] = false
			if page < ldur:
				events["charge_sound"] = {"action": "update", "progress": prog_l, "heavy": false}
				return events
			events["charge_sound"] = {"action": "stop"}
			var do_fire := false
			var final_tgt := aim_tgt
			if zg:
				_wheel_aim_at(state, rig_basis, aim_tgt, 1.0, max_pitch, shot_origin_local)
				var orig2 := wheel_muzzle_world(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), _f(state.get("turret_pitch"), 0.0), dep_l, shot_origin_local)
				final_tgt = predict_wheel_intercept(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), dep_l, max_pitch, orig2, target_pt, rel_vel, speed_l, shot_origin_local)
				_wheel_aim_at(state, rig_basis, final_tgt, 1.0, max_pitch, shot_origin_local)
				do_fire = true
			else:
				if _wheel_has_shot(state, rig_basis, aim_tgt, max_pitch, shot_origin_local, arena, lgeom, obs_cb):
					_wheel_aim_at(state, rig_basis, aim_tgt, 1.0, max_pitch, shot_origin_local)
					var orig2g := wheel_muzzle_world(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), _f(state.get("turret_pitch"), 0.0), dep_l, shot_origin_local)
					var refined := predict_wheel_intercept(pos_l, rig_basis, _f(state.get("turret_yaw"), 0.0), dep_l, max_pitch, orig2g, target_pt, rel_vel, speed_l, shot_origin_local)
					if _wheel_has_shot(state, rig_basis, refined, max_pitch, shot_origin_local, arena, lgeom, obs_cb):
						final_tgt = refined
						_wheel_aim_at(state, rig_basis, final_tgt, 1.0, max_pitch, shot_origin_local)
					do_fire = true
				elif _wheel_has_shot(state, rig_basis, target_pt, max_pitch, shot_origin_local, arena, lgeom, obs_cb):
					final_tgt = target_pt
					_wheel_aim_at(state, rig_basis, final_tgt, 1.0, max_pitch, shot_origin_local)
					do_fire = true
			if do_fire:
				var f_tyaw := _f(state.get("turret_yaw"), 0.0)
				var f_tpitch := _f(state.get("turret_pitch"), 0.0)
				var f_origin := wheel_muzzle_world(pos_l, rig_basis, f_tyaw, f_tpitch, dep_l, shot_origin_local)
				var local_axes_f := Basis.from_euler(Vector3(f_tpitch, f_tyaw, 0.0))
				var f_dir := (rig_basis * (-local_axes_f.z)).normalized()
				if final_tgt.is_finite() and (final_tgt - f_origin).length_squared() > 0.01:
					f_dir = (final_tgt - f_origin).normalized()
				var dmg := _f(params.get("archer.arrow_damage"), 1.0)
				_push_event(events, "spawn_bolts", {
					"origin": f_origin,
					"dir": f_dir,
					"speed": speed_l,
					"damage": dmg,
					"rel_speed0": speed_l,
					"car_vel": car_vel,
					"beam_bolt": true,
					"defer_step": true,
					"aim_target": final_tgt,
				})
				state["light_count"] = _i(state.get("light_count"), 0) + 1
			events["attack_charge"] = 0.0
			events["attack_charge_heavy"] = false
			state["fire_cd"] = 0.193 if zg else _f(params.get("archer.fire_interval"), 2.4)
			_wheel_enter(state, WHEEL_PHASE_PATROL)

		WHEEL_PHASE_CHARGE:
			if zg:
				var zg_vel := _v3(state.get("zero_g_vel"), _v3(state.get("vel"), Vector3.ZERO))
				var brake_acc := -zg_vel * 8.0
				zg_vel += brake_acc * dt
				var step_d := zg_vel * dt
				var pos_c := _v3(state.get("pos"), Vector3.ZERO) + step_d
				state["pos"] = pos_c
				state["locked_pos"] = _v3(state.get("locked_pos"), pos_c) + step_d
				state["zero_g_vel"] = zg_vel
				state["vel"] = zg_vel
				events["zero_g_accel"] = brake_acc
				if _b(state.get("has_beam"), false):
					var bs := _v3(state.get("beam_start"), pos_c) + step_d
					var bd := _v3(state.get("beam_dir"), Vector3.FORWARD).normalized()
					var obs_c: float = float(obs_cb.call(bs, bd)) if obs_cb.is_valid() else trace_beam_obstruction(bs, bd, arena, lgeom)
					state["beam_start"] = bs
					state["beam_obstruction"] = obs_c
					_push_event(events, "beam_events", {"type": "update_aim", "start": bs, "dir": bd, "obstruction": obs_c})
			if not p_alive:
				state["has_beam"] = false
				_push_event(events, "beam_events", {"type": "clear"})
				events["charge_sound"] = {"action": "stop"}
				_wheel_recover(state, WHEEL_BEAM_COOLDOWN, events)
				return events
			var prog_c := clampf(page / WHEEL_BEAM_CHARGE, 0.0, 1.0)
			_push_event(events, "beam_events", {"type": "show_warning", "progress": prog_c})
			events["attack_charge"] = prog_c
			events["attack_charge_heavy"] = true
			if page >= WHEEL_BEAM_CHARGE * 0.78 and page - dt < WHEEL_BEAM_CHARGE * 0.78:
				_push_event(events, "sfx", {"cue": "laser_warning", "fallback": "ping", "pos": _v3(state.get("beam_start"), _v3(state.get("pos"), Vector3.ZERO)), "gain": 1.05, "rate": 1.32})
			if page < WHEEL_BEAM_CHARGE:
				events["charge_sound"] = {"action": "update", "progress": prog_c, "heavy": true}
				return events
			events["charge_sound"] = {"action": "stop"}
			state["light_count"] = 0
			_wheel_enter(state, WHEEL_PHASE_FIRING)
			state["beam_hit"] = false
			var bstart_f := _v3(state.get("beam_start"), _v3(state.get("pos"), Vector3.ZERO))
			var bdir_f := _v3(state.get("beam_dir"), Vector3.FORWARD).normalized()
			_push_event(events, "beam_events", {"type": "fire_start", "start": bstart_f, "dir": bdir_f})
			_push_event(events, "sfx", {"cue": "laser_heavy", "fallback": "laser", "pos": bstart_f, "gain": 1.45, "rate": 0.8, "prio": 4})
			_wheel_fire_beam_step(state, 0.0, p_alive, zg, events)

		WHEEL_PHASE_FIRING:
			_wheel_fire_beam_step(state, dt, p_alive, zg, events)

		WHEEL_PHASE_RECOVERY:
			var pose := 1.0 - smoothstep(0.0, WHEEL_RECOVER_DURATION, page)
			state["deployment"] = pose
			events["deployment"] = pose
			events["attack_charge"] = 0.0
			events["attack_charge_heavy"] = true
			if p_alive and pose <= 0.68:
				var pos_r := _v3(state.get("pos"), Vector3.ZERO)
				var flat_r := (target_pt - pos_r).slide(Vector3.UP)
				_wheel_aim_at(state, rig_basis, target_pt, 1.0 - exp(-7.0 * dt), max_pitch, shot_origin_local)
				if not zg:
					if _wheel_wants_retreat(state, flat_r, p_hvel, params):
						_wheel_back_away(state, _wheel_target_yaw(flat_r, rig_basis, _f(state.get("yaw"), 0.0)), dt, env, events)
					elif not is_zero_approx(_f(state.get("wheel_speed"), 0.0)):
						_wheel_drive(state, _wheel_target_yaw(flat_r, rig_basis, _f(state.get("yaw"), 0.0)), 0.0, 0.0, dt, false, env, events)
			if page >= WHEEL_RECOVER_DURATION:
				_wheel_enter(state, WHEEL_PHASE_PATROL)

	return events


# ============================================================================
# 3. ShardPhantom (Ground + Zero-G + Dynamic 3D Phase Targeting)
# ============================================================================

static func _segs_intersect_2d(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var r := b - a
	var s := d - c
	var den := r.x * s.y - r.y * s.x
	if absf(den) < 1e-6:
		return false
	var ca := c - a
	var t := (ca.x * s.y - ca.y * s.x) / den
	var u := (ca.x * r.y - ca.y * r.x) / den
	return t > 0.01 and t < 0.99 and u >= 0.0 and u <= 1.0


static func shard_point_is_free(pos: Vector3, zero_g: bool, env: Dictionary) -> bool:
	var arena: Dictionary = env.get("arena", {}) as Dictionary if env.get("arena") is Dictionary else {}
	var bounds: AABB = arena.get("bounds", env.get("bounds", AABB())) as AABB if (arena.get("bounds") is AABB or env.get("bounds") is AABB) else AABB()
	var has_bounds := bounds.size.length_squared() > 1.0
	var pad := 1.45
	if has_bounds:
		if pos.x < bounds.position.x + pad or pos.x > bounds.end.x - pad \
				or pos.z < bounds.position.z + pad or pos.z > bounds.end.z - pad \
				or pos.y < bounds.position.y - 0.1 or pos.y > bounds.end.y - 3.6:
			return false
	var body_lo := pos + Vector3.UP * 0.4
	var body_hi := pos + Vector3.UP * 3.2
	var body_mid := pos + Vector3.UP * 1.8

	for s_v in arena.get("solids", []):
		if s_v is AABB:
			var sa := s_v as AABB
			var b := AABB(sa.position - Vector3(1.2, 0.0, 1.2), sa.size + Vector3(2.4, 0.0, 2.4))
			if b.has_point(body_lo) or b.has_point(body_mid) or b.has_point(body_hi):
				return false
	for sb_v in arena.get("solid_boxes", []):
		if sb_v is AABB:
			var sb := sb_v as AABB
			var b2 := AABB(sb.position - Vector3(1.2, 0.0, 1.2), sb.size + Vector3(2.4, 0.0, 2.4))
			if b2.has_point(body_lo) or b2.has_point(body_mid) or b2.has_point(body_hi):
				return false
	for bb in arena.get("building_boxes", []):
		if bb is Dictionary:
			var bbd := bb as Dictionary
			var b3 := AABB(
				Vector3(_f(bbd.get("cx"), 0.0) - _f(bbd.get("hx"), 0.0) - 1.4, _f(bbd.get("y0"), -50.0), _f(bbd.get("cz"), 0.0) - _f(bbd.get("hz"), 0.0) - 1.4),
				Vector3(_f(bbd.get("hx"), 0.0) * 2.0 + 2.8, _f(bbd.get("y1"), 200.0) - _f(bbd.get("y0"), -50.0), _f(bbd.get("hz"), 0.0) * 2.0 + 2.8)
			)
			if b3.has_point(body_lo) or b3.has_point(body_mid) or b3.has_point(body_hi):
				return false
	for c_v in arena.get("cover", []):
		if not (c_v is Dictionary):
			continue
		var c := c_v as Dictionary
		var cy0 := _f(c.get("y0"), 0.0)
		var ch := _f(c.get("h"), 4.0)
		if body_hi.y < cy0 or body_lo.y > cy0 + ch:
			continue
		var cc := _v3(c.get("c"), Vector3.ZERO)
		var cr := _f(c.get("r"), 0.0) + 1.35
		if Vector2(pos.x - cc.x, pos.z - cc.z).length_squared() < cr * cr:
			return false
	var hboxes_v: Variant = arena.get("hull_boxes")
	if hboxes_v is Array:
		for hb_v in (hboxes_v as Array):
			if hb_v is AABB and (hb_v as AABB).grow(2.2).has_point(body_mid):
				return false
	if zero_g and (arena.has("hull_boxes") or _s(env.get("level_kind"), "") == "space_hull"):
		var z_m := pos.z * M_PER_UNIT
		if z_m >= -1510.0 and z_m <= 1510.0:
			var t_z := clampf((1500.0 - z_m) / 3000.0, 0.0, 1.0)
			var hw_m := lerpf(24.0, 680.0, t_z)
			if absf(pos.x * M_PER_UNIT) <= hw_m + 6.0 and pos.y * M_PER_UNIT <= lerpf(0.0, 42.0, t_z) + 10.0:
				return false
	var geom: RefCounted = env.get("level_geometry", null) as RefCounted if env.get("level_geometry") is RefCounted else null
	if geom != null and geom.has_method("segment_clear"):
		if not bool(geom.call("segment_clear", pos + Vector3.UP * 1.05, body_hi, 0.90)):
			return false
	return true


static func shard_has_clear_shot(a: Vector3, b: Vector3, env: Dictionary) -> bool:
	var melee_clear_cb := _cb(env, "melee_clear")
	if melee_clear_cb.is_valid():
		if not bool(melee_clear_cb.call(a, b)):
			return false
	var geom: RefCounted = env.get("level_geometry", null) as RefCounted if env.get("level_geometry") is RefCounted else null
	if geom != null and geom.has_method("segment_clear"):
		if not bool(geom.call("segment_clear", a, b, 0.22)):
			return false
	var arena: Dictionary = env.get("arena", {}) as Dictionary if env.get("arena") is Dictionary else {}
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	for w_v in arena.get("walls", []):
		if w_v is Dictionary:
			var w := w_v as Dictionary
			if _segs_intersect_2d(a2, b2, w["a"] as Vector2, w["b"] as Vector2):
				return false
	for sb_v in arena.get("solid_boxes", []):
		if sb_v is AABB and (sb_v as AABB).intersects_segment(a, b) != null:
			return false
	for bb in arena.get("building_boxes", []):
		if bb is Dictionary:
			var bbd := bb as Dictionary
			var b3 := AABB(
				Vector3(_f(bbd.get("cx"), 0.0) - _f(bbd.get("hx"), 0.0), _f(bbd.get("y0"), -50.0), _f(bbd.get("cz"), 0.0) - _f(bbd.get("hz"), 0.0)),
				Vector3(_f(bbd.get("hx"), 0.0) * 2.0, _f(bbd.get("y1"), 200.0) - _f(bbd.get("y0"), -50.0), _f(bbd.get("hz"), 0.0) * 2.0)
			)
			if b3.intersects_segment(a, b) != null:
				return false
	return true


static func shard_choose_dynamic_phase_target(state: Dictionary, env: Dictionary) -> Dictionary:
	var arena: Dictionary = env.get("arena", {}) as Dictionary if env.get("arena") is Dictionary else {}
	var zg := _b(state.get("zero_g_mode"), false)
	var ppos := _v3(env.get("player_pos"), Vector3.ZERO)
	var cur_pos := _v3(state.get("pos"), Vector3.ZERO)
	var player_aim := ppos + Vector3.UP * 1.8

	var fwd := _v3(env.get("cam_forward"), Vector3.FORWARD)
	if not zg:
		fwd = fwd.slide(Vector3.UP)
	if fwd.length_squared() < 1e-5:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var back := -fwd
	var right_vec := back.cross(Vector3.UP)
	if right_vec.length_squared() < 1e-5:
		right_vec = Vector3.RIGHT
	else:
		right_vec = right_vec.normalized()
	var up_vec := right_vec.cross(back).normalized()

	var self_id := _i(state.get("id"), 0)
	var self_body_r := _f(env.get("body_radius"), SHARD_BODY_RADIUS)
	var other_positions: Array[Vector3] = []
	var other_min_radii: Array[float] = []
	var other_enemies: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
	for o_v in other_enemies:
		if not (o_v is Dictionary):
			continue
		var o := o_v as Dictionary
		if not _b(o.get("alive"), true) or _b(o.get("dormant"), false) or _b(o.get("prespawn_dormant"), false):
			continue
		var oid := _i(o.get("id"), 0)
		if oid != 0 and oid == self_id:
			continue
		var okind := _s(o.get("kind"), "")
		var oeid := _s(o.get("enemy_id"), "")
		if (okind == "phase" or oeid == "shard_phantom") and _b(o.get("has_target"), false):
			other_positions.append(_v3(o.get("target_pos"), _v3(o.get("pos"), Vector3.ZERO)))
			other_min_radii.append(maxf(3.2, self_body_r + SHARD_BODY_RADIUS + 0.5))
			continue
		var sh_s := ActorSep.pod_enemy_collision_shape(o)
		if not _b(sh_s.get("active"), false):
			continue
		other_positions.append(_v3(sh_s.get("center" if zg else "pos"), Vector3.ZERO))
		other_min_radii.append(maxf(2.8, self_body_r + _f(sh_s.get("r"), 1.0) + 0.45))

	var bounds: AABB = arena.get("bounds", env.get("bounds", AABB())) as AABB if (arena.get("bounds") is AABB or env.get("bounds") is AABB) else AABB()
	var has_bounds := bounds.size.length_squared() > 1.0
	var floor_y := _f(arena.get("floor_y"), bounds.position.y if has_bounds else 0.0)
	var ceil_h := _f(arena.get("ceiling"), 0.0)
	var support_at_cb := _cb(env, "support_at")
	var can_stand_cb := _cb(env, "can_stand")
	var has_nav := support_at_cb.is_valid() and can_stand_cb.is_valid()
	var min_dist_u := 10.0 * U if zg else 5.0 * U

	var radii_m: Array = [14.0, 24.0, 36.0, 48.0] if zg else [5.4, 7.2, 9.6, 12.0]
	var yaw_degs: Array = [-56.0, -37.0, -18.0, 0.0, 18.0, 37.0, 56.0]
	var elevs: Array = [-32.0, 0.0, 32.0] if zg else [0.0]

	var best_pos := Vector3.ZERO
	var best_score := -INF
	var found := false

	for rm_v in radii_m:
		var r_u := float(rm_v) * U
		for ydeg_v in yaw_degs:
			var yrad := deg_to_rad(float(ydeg_v))
			for ev_v in elevs:
				var ev := float(ev_v)
				var cand: Vector3
				if zg:
					var prad := deg_to_rad(ev)
					var dir3 := (back * cos(yrad) * cos(prad) + right_vec * sin(yrad) * cos(prad) + up_vec * sin(prad)).normalized()
					if dir3.dot(back) < 0.5:
						continue
					cand = ppos + dir3 * r_u
				else:
					var hdir := (back * cos(yrad) + right_vec * sin(yrad)).normalized()
					var cx := ppos.x + hdir.x * r_u
					var cz := ppos.z + hdir.z * r_u
					var cy := floor_y
					if has_nav:
						var support_y := float(support_at_cb.call(Vector3(cx, ppos.y + 4.0, cz), ppos.y + 4.0))
						if support_y < -INF * 0.5:
							continue
						cy = support_y
					if ceil_h > 0.1 and cy > ceil_h - 4.2:
						continue
					cand = Vector3(cx, cy, cz)
					if has_bounds and cand.y > bounds.end.y - 4.2:
						continue
					if has_nav and not bool(can_stand_cb.call(cand, 1.1)):
						continue

				var d_player := cand.distance_to(ppos)
				if d_player <= min_dist_u:
					continue
				if cand.distance_to(cur_pos) < 3.0:
					continue

				var min_other := INF
				var too_close_other := false
				for oi_p in other_positions.size():
					var op: Vector3 = other_positions[oi_p]
					var req_o: float = other_min_radii[oi_p]
					var d_o := cand.distance_to(op) if zg else Vector2(cand.x - op.x, cand.z - op.z).length()
					if d_o < req_o:
						too_close_other = true
						break
					min_other = minf(min_other, d_o)
				if too_close_other:
					continue
				var d_others := 0.0 if other_positions.is_empty() else min_other

				if not shard_point_is_free(cand, zg, env):
					continue

				var shot_origin := cand + Vector3.UP * 2.4
				if not shard_has_clear_shot(shot_origin, player_aim, env):
					continue

				var score := d_player + d_others
				if score > best_score:
					best_score = score
					best_pos = cand
					found = true

	if found:
		return {"ok": true, "pos": best_pos}
	return {"ok": false}


static func shard_avoid_player_before_reform(target_pos: Vector3, state: Dictionary, env: Dictionary) -> Dictionary:
	if not _b(env.get("player_alive"), true):
		return {"adjusted": false, "pos": target_pos}
	var ppos := _v3(env.get("player_pos"), Vector3.ZERO)
	var zg := _b(state.get("zero_g_mode"), false)
	var body_r := _f(env.get("body_radius"), SHARD_BODY_RADIUS)
	var body_h := _f(env.get("body_height"), SHARD_BODY_HEIGHT)
	var min_sep := ActorSep.PLAYER_RADIUS + body_r
	var out_pos := target_pos
	var adjusted := false
	if zg:
		var offset := out_pos - ppos
		if offset.length() < min_sep:
			var dir3 := offset.normalized() if offset.length_squared() > 1e-6 else Vector3.BACK
			out_pos = ppos + dir3 * (min_sep + 0.25)
			adjusted = true
	else:
		var flat := Vector2(out_pos.x - ppos.x, out_pos.z - ppos.z)
		if ActorSep.vertical_overlaps(out_pos, body_h, ppos, ActorSep.PLAYER_HEIGHT) and flat.length() < min_sep:
			var base_dir := Vector3(flat.x, 0.0, flat.y).normalized() if flat.length_squared() > 1e-6 else Vector3.BACK
			var support_at_cb := _cb(env, "support_at")
			var can_stand_cb := _cb(env, "can_stand")
			var has_nav := support_at_cb.is_valid() and can_stand_cb.is_valid()
			var r_try := min_sep + 0.25
			for deg_v in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
				var dir := base_dir.rotated(Vector3.UP, deg_to_rad(float(deg_v)))
				var cand := Vector3(ppos.x + dir.x * r_try, out_pos.y, ppos.z + dir.z * r_try)
				if has_nav:
					var sy := float(support_at_cb.call(Vector3(cand.x, ppos.y + 4.0, cand.z), ppos.y + 4.0))
					if sy < -INF * 0.5:
						continue
					cand.y = sy
					if not bool(can_stand_cb.call(cand, 1.1)):
						continue
				out_pos = cand
				adjusted = true
				break
			if not adjusted:
				out_pos = Vector3(ppos.x + base_dir.x * r_try, out_pos.y, ppos.z + base_dir.z * r_try)
				adjusted = true
	var peers_ref: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
	var self_id_ref := _i(state.get("id"), 0)
	if not peers_ref.is_empty():
		var support_cb_r := _cb(env, "support_at")
		var stand_cb_r := _cb(env, "can_stand")
		var has_nav_r := (not zg) and support_cb_r.is_valid() and stand_cb_r.is_valid()
		for o_v in peers_ref:
			if not (o_v is Dictionary):
				continue
			var sh_r := ActorSep.pod_enemy_collision_shape(o_v as Dictionary)
			if not _b(sh_r.get("active"), false):
				continue
			var oid_r := _i(sh_r.get("id"), 0)
			if self_id_ref != 0 and oid_r == self_id_ref:
				continue
			var req_r := body_r + _f(sh_r.get("r"), 1.0) + 0.18
			if zg:
				var oc_r := _v3(sh_r.get("center"), Vector3.ZERO)
				var off_r := (out_pos + Vector3.UP * 2.4) - oc_r
				if off_r.length() < req_r:
					var d3_r := off_r.normalized() if off_r.length_squared() > 1e-6 else Vector3.RIGHT
					out_pos = oc_r + d3_r * req_r - Vector3.UP * 2.4
					adjusted = true
			else:
				var op_r := _v3(sh_r.get("pos"), Vector3.ZERO)
				if not ActorSep.vertical_overlaps(out_pos, body_h, op_r, _f(sh_r.get("h"), 3.2)):
					continue
				var flat_r := Vector2(out_pos.x - op_r.x, out_pos.z - op_r.z)
				if flat_r.length() < req_r:
					var bdir_r := Vector3(flat_r.x, 0.0, flat_r.y).normalized() if flat_r.length_squared() > 1e-6 else Vector3.RIGHT
					var placed_r := false
					for deg_r in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
						var dr := bdir_r.rotated(Vector3.UP, deg_to_rad(float(deg_r)))
						var cr := Vector3(op_r.x + dr.x * req_r, out_pos.y, op_r.z + dr.z * req_r)
						if has_nav_r:
							var sy_r := float(support_cb_r.call(Vector3(cr.x, out_pos.y + 4.0, cr.z), out_pos.y + 4.0))
							if sy_r < -INF * 0.5:
								continue
							cr.y = sy_r
							if not bool(stand_cb_r.call(cr, 1.05)):
								continue
						out_pos = cr
						adjusted = true
						placed_r = true
						break
					if not placed_r:
						out_pos = Vector3(op_r.x + bdir_r.x * req_r, out_pos.y, op_r.z + bdir_r.z * req_r)
						adjusted = true
	return {"adjusted": adjusted, "pos": out_pos}


static func shard_phase_evade(state: Dictionary, env: Dictionary) -> Dictionary:
	var events: Dictionary = {"evaded": false}
	if _b(state.get("has_target"), false):
		return events
	var pv_cb := _cb(env, "phase_visible_cb")
	var pvis: bool = bool(pv_cb.call()) if pv_cb.is_valid() else _b(env.get("phase_visible"), false)
	if not pvis:
		return events
	var res := shard_choose_dynamic_phase_target(state, env)
	if not _b(res.get("ok"), false):
		return events
	var zg := _b(state.get("zero_g_mode"), false)
	var disp_dur := _f(state.get("disp_dur"), SHARD_DISP_DUR)
	var tpos := res["pos"] as Vector3
	state["has_target"] = true
	state["target_pos"] = tpos
	state["shot_pending"] = false
	state["phase_visible"] = false
	state["phase_age"] = disp_dur * (1.72 if zg else 0.86)
	state["phase_evade_cd"] = 7.6 if zg else 2.6
	events["evaded"] = true
	events["disperse_to"] = tpos
	_push_event(events, "sfx", {"cue": "ping", "pos": _v3(state.get("pos"), Vector3.ZERO) + Vector3.UP * 2.4, "gain": 0.45})
	return events


static func step_shard_phantom(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var events: Dictionary = {}
	state["guard_broken"] = maxf(0.0, _f(state.get("guard_broken"), 0.0) - dt)
	var ped := maxf(0.0, _f(state.get("phase_evade_cd"), 0.65) - dt)
	state["phase_evade_cd"] = ped
	var cd := maxf(0.0, _f(state.get("fire_cd"), 1.1) - dt)
	state["fire_cd"] = cd

	var zg := _b(state.get("zero_g_mode"), false)
	var advance_clip := _b(env.get("advance_clip"), true)
	var reform_dur := _f(state.get("reform_dur"), SHARD_REFORM_DUR)
	var disp_dur := _f(state.get("disp_dur"), SHARD_DISP_DUR)
	var atk_fire_t := _f(state.get("attack_fire_t"), SHARD_ATTACK_FIRE_T)
	var atk_dur := _f(state.get("attack_dur"), SHARD_ATTACK_DUR)

	# 1. Dispersed / flying to target_pos
	if _b(state.get("has_target"), false):
		var pt := _f(state.get("phase_age"), 0.0) - dt
		state["phase_age"] = pt
		state["phase_visible"] = false
		if pt <= 0.0:
			state["has_target"] = false
			state["phase_age"] = 0.0
			var tpos := _v3(state.get("target_pos"), _v3(state.get("pos"), Vector3.ZERO))
			var avoid := shard_avoid_player_before_reform(tpos, state, env)
			tpos = avoid["pos"] as Vector3
			state["target_pos"] = tpos
			state["pos"] = tpos
			state["reform_rem"] = reform_dur
			state["phase_evade_cd"] = 7.6 if zg else 2.6
			events["reform"] = true
			if _b(avoid.get("adjusted"), false):
				events["avoid_adjusted"] = true
				events["avoid_pos"] = tpos
		return events

	# 2. Reforming (untouchable until assembled)
	if not _b(state.get("phase_visible"), true):
		if advance_clip:
			var ref_rem := _f(state.get("reform_rem"), 0.0)
			if ref_rem > 0.0:
				ref_rem = maxf(0.0, ref_rem - dt)
				state["reform_rem"] = ref_rem
				if ref_rem <= 0.0:
					state["phase_visible"] = true
				return events
			var pt_leg := _f(state.get("phase_age"), 0.0) - dt
			state["phase_age"] = pt_leg
			if pt_leg <= 0.0:
				state["phase_visible"] = true
				state["phase_age"] = 0.0
		return events

	# 3. Assembled
	var clip := _s(state.get("clip"), "idle")
	var ct := _f(state.get("clip_time"), 0.0)
	var shot_pending := _b(state.get("shot_pending"), false)
	if clip == "attack" and not shot_pending and ct >= atk_dur - 0.001:
		clip = "idle"
		ct = 0.0
		state["clip"] = "idle"
		state["clip_time"] = 0.0
		events["play_anim"] = "idle"

	var p_alive := _b(env.get("player_alive"), true)
	var level_state := _s(env.get("level_state"), "fight")
	if p_alive and level_state == "fight":
		var pos := _v3(state.get("pos"), Vector3.ZERO)
		var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
		var aim := p_pos + Vector3.UP * 1.8
		events["encounter_target"] = aim
		var to_p := p_pos - pos
		var flat := to_p.slide(Vector3.UP)
		if flat.length_squared() > 0.01:
			state["yaw"] = rotate_toward(_f(state.get("yaw"), 0.0), atan2(flat.x, flat.z), dt * 5.5)

		if clip != "attack":
			var dist_p := to_p.length()
			var too_far := dist_p > (110.0 if zg else 24.0)
			if ped <= 0.0:
				var pv_cb := _cb(env, "phase_visible_cb")
				var pvis: bool = too_far or (bool(pv_cb.call()) if pv_cb.is_valid() else _b(env.get("phase_visible"), false))
				if pvis:
					var res := shard_choose_dynamic_phase_target(state, env)
					if _b(res.get("ok"), false):
						var tpos := res["pos"] as Vector3
						state["has_target"] = true
						state["target_pos"] = tpos
						state["shot_pending"] = false
						state["phase_visible"] = false
						state["phase_age"] = disp_dur * (1.72 if zg else 0.86)
						events["disperse_to"] = tpos
						var ctr_pt := _v3(env.get("center_world"), pos + Vector3.UP * 2.4)
						_push_event(events, "sfx", {"cue": "ping", "pos": ctr_pt, "gain": 0.45})
					else:
						state["phase_evade_cd"] = 0.45
			if not _b(state.get("has_target"), false) and cd <= 0.0 and dist_p < (180.0 if zg else 26.0):
				var ctr_pt2 := _v3(env.get("center_world"), pos + Vector3.UP * 2.4)
				if shard_has_clear_shot(ctr_pt2, aim, env):
					clip = "attack"
					ct = 0.0
					state["clip"] = "attack"
					state["clip_time"] = 0.0
					state["fire_cd"] = 2.0
					state["shot_pending"] = true
					shot_pending = true
					events["play_anim"] = "attack"
					_push_event(events, "sfx", {"cue": "qi", "pos": ctr_pt2, "gain": 0.9, "rate": 1.35, "prio": 3})
		elif shot_pending and ct >= atk_fire_t:
			state["shot_pending"] = false
			var muzzle_cb := _cb(env, "shard_muzzle_cb")
			var origin: Vector3 = (muzzle_cb.call(atk_fire_t) as Vector3) if muzzle_cb.is_valid() else (pos + Vector3.UP * 2.4)
			if shard_has_clear_shot(origin, aim, env):
				var params: Dictionary = env.get("params", {}) as Dictionary if env.get("params") is Dictionary else {}
				var sdir := (aim - origin).normalized() if aim.distance_squared_to(origin) > 1e-6 else Vector3.FORWARD
				var spd := _f(params.get("archer.arrow_speed"), 30.0) * 0.7
				var dmg := _f(params.get("archer.arrow_damage"), 1.0)
				_push_event(events, "spawn_shurikens", {
					"origin": origin,
					"dir": sdir,
					"speed": spd,
					"damage": dmg,
					"radius": 0.32,
				})
				_push_event(events, "sfx", {"cue": "laser", "pos": origin, "gain": 1.15, "rate": 1.45, "prio": 3})
				_push_event(events, "sfx", {"cue": "swing_light", "pos": origin, "gain": 0.95, "rate": 1.25, "prio": 3})

	if advance_clip and clip == "attack" and not _b(state.get("has_target"), false):
		state["clip_time"] = ct + dt
	state["vel"] = Vector3.ZERO
	return events


# ============================================================================
# 4. MechDuelist (Ground + Zero-G + Exact Timing Helpers)
# ============================================================================

static func duelist_normal_seconds(clip_time: float, windup_end: float, rate: float,
		extension := DUELIST_NORMAL_EXT) -> float:
	var we := maxf(windup_end, 1e-4)
	var r := maxf(rate, 1e-4)
	return clip_time / r + extension * minf(clip_time / we, 1.0)


static func duelist_normal_clip_time(seconds: float, windup_end: float, rate: float,
		extension := DUELIST_NORMAL_EXT) -> float:
	var we := maxf(windup_end, 1e-4)
	var r := maxf(rate, 1e-4)
	var windup_seconds := duelist_normal_seconds(we, we, r, extension)
	if seconds < windup_seconds:
		return seconds * we / maxf(windup_seconds, 1e-5)
	return (seconds - extension) * r


static func duelist_attack_seconds(clip_time: float, routed := false) -> float:
	if clip_time <= DUELIST_LUNGE_BURST_END:
		return clip_time / (DUELIST_ROUTED_ENTRY_RATE if routed else DUELIST_ATTACK_RATE)
	var saving := DUELIST_ROUTED_ENTRY_SAVING if routed else 0.0
	if clip_time <= DUELIST_LINK_START:
		return DUELIST_DASH_END_SECONDS - saving + (clip_time - DUELIST_LUNGE_BURST_END) / DUELIST_SWING_RATE
	if clip_time <= DUELIST_LINK_END:
		return DUELIST_LINK_START_SECONDS - saving + (clip_time - DUELIST_LINK_START) / DUELIST_LINK_RATE
	return DUELIST_LINK_END_SECONDS - saving + (clip_time - DUELIST_LINK_END) / DUELIST_SWING_RATE


static func duelist_attack_clip_time(seconds: float, routed := false) -> float:
	if routed:
		if seconds <= DUELIST_ROUTED_ENTRY_SECONDS:
			return seconds * DUELIST_ROUTED_ENTRY_RATE
		seconds += DUELIST_ROUTED_ENTRY_SAVING
	if seconds <= DUELIST_DASH_END_SECONDS:
		return seconds * DUELIST_ATTACK_RATE
	if seconds <= DUELIST_LINK_START_SECONDS:
		return DUELIST_LUNGE_BURST_END + (seconds - DUELIST_DASH_END_SECONDS) * DUELIST_SWING_RATE
	if seconds <= DUELIST_LINK_END_SECONDS:
		return DUELIST_LINK_START + (seconds - DUELIST_LINK_START_SECONDS) * DUELIST_LINK_RATE
	return DUELIST_LINK_END + (seconds - DUELIST_LINK_END_SECONDS) * DUELIST_SWING_RATE


static func duelist_move_spec(move_name: String) -> Dictionary:
	if move_name == "pursuit_sweep":
		return {
			"windup_end": 0.39,
			"duration": 3.26,
			"strikes": [
				Vector4(0.0, 0.42, 0.46, 0.65),
				Vector4(0.94, 1.47, 1.51, 1.75),
			],
		}
	if move_name == "sprint_slash":
		return {
			"windup_end": 0.49,
			"duration": 3.34,
			"strikes": [
				Vector4(0.0, 0.62, 0.65, 0.87),
				Vector4(0.93, 1.035, 1.065, 1.35),
				Vector4(1.59, 2.42, 2.47, 2.69),
			],
		}
	return {
		"windup_end": 0.49,
		"duration": 2.64,
		"strikes": [
			Vector4(0.0, 0.62, 0.65, 0.87),
			Vector4(0.93, 1.035, 1.065, 1.35),
		],
	}


static func duelist_clamp_opening_damage(hp: float, max_hp: float, phase: int, amount: float) -> float:
	if max_hp > 1.0 and (phase == DUELIST_PHASE_SETTLING or phase == DUELIST_PHASE_OPENING):
		return minf(amount, maxf(0.0, hp - 1.0))
	return amount


static func duelist_active_hit_window(state: Dictionary) -> Dictionary:
	if _b(state.get("duel_normal_active"), false) or _s(state.get("clip"), "") == "slash":
		var move_name := _s(state.get("duel_normal_move"), "double_cut")
		var spec := duelist_move_spec(move_name)
		var nt := _f(state.get("duel_normal_time"), _f(state.get("clip_time"), 0.0))
		var strikes: Array = spec["strikes"]
		for si in strikes.size():
			var st: Vector4 = strikes[si]
			if nt >= st.z and nt <= st.w:
				return {"in_window": true, "hit_from": st.z, "hit_to": st.w, "strike_idx": si}
		var first_s: Vector4 = strikes[0]
		return {"in_window": false, "hit_from": first_s.z, "hit_to": first_s.w, "strike_idx": 0}
	var phase := _i(state.get("phase"), DUELIST_PHASE_PACING)
	if phase == DUELIST_PHASE_OPENING:
		var seq_t := _f(state.get("sequence_t"), 0.0)
		var atk_t := seq_t - DUELIST_ATTACK_AT
		if atk_t >= 0.147 and atk_t <= DUELIST_LUNGE_CUT_END:
			return {"in_window": true, "hit_from": 0.147, "hit_to": DUELIST_LUNGE_CUT_END, "strike_idx": 0}
		var ret_t := seq_t - DUELIST_RETURN_AT
		if ret_t >= DUELIST_RETURN_HIT_START and ret_t <= DUELIST_RETURN_HIT_END:
			return {"in_window": true, "hit_from": DUELIST_RETURN_HIT_START, "hit_to": DUELIST_RETURN_HIT_END, "strike_idx": 1}
	return {"in_window": false, "hit_from": 0.0, "hit_to": 0.0, "strike_idx": -1}


static func _duelist_advance_normal_clock(state: Dictionary, dt: float) -> void:
	var move_name := _s(state.get("duel_normal_move"), "double_cut")
	var spec := duelist_move_spec(move_name)
	var windup_end := _f(state.get("duel_normal_windup"), float(spec["windup_end"]))
	var rate := _f(state.get("duel_normal_rate"), DUELIST_NORMAL_RATE)
	var ext := _f(state.get("duel_normal_ext"), DUELIST_NORMAL_EXT)
	var dur := float(spec["duration"])
	var before := _f(state.get("duel_normal_time"), _f(state.get("clip_time"), 0.0))
	var elapsed := duelist_normal_seconds(before, windup_end, rate, ext) + dt
	var nt := minf(duelist_normal_clip_time(elapsed, windup_end, rate, ext), dur)
	state["duel_normal_time"] = nt
	state["clip_time"] = nt
	var strikes: Array = spec["strikes"]
	var cur_si := _i(state.get("normal_strike_sub"), 0)
	var next_si := cur_si + 1
	if next_si < strikes.size() and before >= (strikes[cur_si] as Vector4).w and nt >= (strikes[next_si] as Vector4).x:
		state["normal_strike_sub"] = next_si
		state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
		state["attack_hit_swing"] = false
	var active_si := clampi(cur_si, 0, strikes.size() - 1)
	var active_st: Vector4 = strikes[active_si]
	state["attack_hit_from"] = active_st.z
	state["attack_hit_to"] = active_st.w
	if nt >= dur:
		state["duel_normal_active"] = false
		state["clip"] = ""
		state["clip_time"] = 0.0
		state["duel_normal_time"] = 0.0
		state["normal_strike_sub"] = 0
		state["attack_cd"] = DUELIST_NORMAL_BREATHER


static func step_mech_duelist(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var events: Dictionary = {}
	state["guard_broken"] = maxf(0.0, _f(state.get("guard_broken"), 0.0) - dt)
	var p_alive := _b(env.get("player_alive"), true)
	if not p_alive:
		return events

	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var yaw := _f(state.get("yaw"), 0.0)
	var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
	var p_vel := _v3(env.get("player_vel"), Vector3.ZERO)
	var body_r := _f(env.get("body_radius"), DUELIST_BODY_RADIUS)
	var body_h := _f(env.get("body_height"), DUELIST_BODY_HEIGHT)
	var center_off := _v3(env.get("center_offset"), Vector3.UP * (body_h * 0.5))
	var duel_self_id := _i(state.get("id"), 0)
	var duel_self_slot := _i(state.get("slot_idx"), -1)
	var duel_peers: Array = env.get("other_enemies", []) as Array if env.get("other_enemies") is Array else []
	var duel_start_pos := pos

	if _b(state.get("zero_g_mode"), false):
		var zg_vel := _v3(state.get("zero_g_vel"), _v3(state.get("vel"), Vector3.ZERO))
		var to_p := p_pos - pos
		var dist := to_p.length()
		var dir3 := to_p / maxf(dist, 0.001)
		var p_c := p_pos + Vector3.UP * 1.85
		var min_sep_3d := ActorSep.PLAYER_RADIUS + body_r + 0.1
		var accel := Vector3.ZERO

		if not _b(state.get("zg_opening_done"), false):
			if dist <= 135.0:
				var ot := _f(state.get("zg_opening_t"), 0.0)
				if ot <= 0.0:
					state["zg_dash_dir"] = dir3
					_push_event(events, "sfx", {"cue": "swing_heavy", "pos": pos + center_off, "gain": 0.72, "rate": 0.78})
				ot += dt
				state["zg_opening_t"] = ot
				var lead_v := (p_pos + p_vel * clampf(dist / 98.0, 0.0, 0.45)) - pos
				var lead_dir := lead_v.normalized() if lead_v.length_squared() > 1e-6 else dir3
				accel = (lead_dir * 98.0 - zg_vel).limit_length(250.0)
				zg_vel += accel * dt
				var prev_c := pos + center_off
				pos += zg_vel * dt
				var cur_c := pos + center_off
				var safe_c := ActorSep.slide_around_3d(prev_c, cur_c, p_c, min_sep_3d)
				if not safe_c.is_equal_approx(cur_c):
					pos += safe_c - cur_c
					zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c, p_c)
				yaw = rotate_toward(yaw, atan2(-dir3.x, -dir3.z), 12.0 * dt)
				var open_close := maxf(0.0, (zg_vel - p_vel).dot(dir3))
				var open_trigger := 4.4 + clampf(open_close * 0.30, 0.0, 15.0)
				if dist <= open_trigger or ot >= 1.15:
					state["zg_opening_done"] = true
					state["phase"] = DUELIST_PHASE_MELEE
					state["normal_strike"] = 0
					state["normal_strike_sub"] = 0
					state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
					var spec0 := duelist_move_spec("double_cut")
					state["duel_normal_active"] = true
					state["duel_normal_move"] = "double_cut"
					state["duel_normal_time"] = 0.0
					state["duel_normal_windup"] = float(spec0["windup_end"])
					state["duel_normal_rate"] = DUELIST_NORMAL_RATE
					state["duel_normal_ext"] = DUELIST_NORMAL_EXT
					state["clip"] = "slash"
					state["clip_time"] = 0.0
					var st0: Vector4 = (spec0["strikes"] as Array)[0]
					state["attack_hit_from"] = st0.z
					state["attack_hit_to"] = st0.w
					state["attack_hit_swing"] = false
					events["begin_normal"] = {"strike_idx": 0, "move_name": "double_cut", "advance_strike": false}
			else:
				accel = -zg_vel * 2.0
				zg_vel += accel * dt
				var prev_ci := pos + center_off
				pos += zg_vel * dt
				var cur_ci := pos + center_off
				var safe_ci := ActorSep.slide_around_3d(prev_ci, cur_ci, p_c, min_sep_3d)
				if not safe_ci.is_equal_approx(cur_ci):
					pos += safe_ci - cur_ci
					zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_ci, p_c)
		elif _b(state.get("duel_normal_active"), false) or _s(state.get("clip"), "") == "slash":
			var saved_pos := pos
			var prev_c2 := pos + center_off
			if _b(env.get("advance_clip"), true):
				_duelist_advance_normal_clock(state, dt)
			events["step_normal"] = true
			var move_name := _s(state.get("duel_normal_move"), "double_cut")
			var spec_c := duelist_move_spec(move_name)
			var w_end := _f(state.get("duel_normal_windup"), float(spec_c["windup_end"]))
			var nt_now := _f(state.get("duel_normal_time"), _f(state.get("clip_time"), 0.0))
			var rem_w := w_end - nt_now
			var want_v := p_vel
			if rem_w > 0.02:
				var strike_spot := p_pos + p_vel * rem_w - dir3 * 3.1
				want_v = ((strike_spot - saved_pos) / rem_w).limit_length(82.0)
			else:
				want_v = p_vel + dir3 * clampf((dist - 2.9) * 4.5, -6.0, 10.0)
			accel = (want_v - zg_vel).limit_length(210.0)
			zg_vel += accel * dt
			pos = saved_pos + zg_vel * dt
			var cur_c2 := pos + center_off
			var safe_c2 := ActorSep.slide_around_3d(prev_c2, cur_c2, p_c, min_sep_3d)
			if not safe_c2.is_equal_approx(cur_c2):
				pos += safe_c2 - cur_c2
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c2, p_c)
			yaw = rotate_toward(yaw, atan2(-dir3.x, -dir3.z), 10.0 * dt)
		else:
			var lead_v2 := (p_pos + p_vel * clampf(dist / 84.0, 0.0, 0.50)) - pos
			var lead_dir2 := lead_v2.normalized() if lead_v2.length_squared() > 1e-6 else dir3
			var max_spd := 84.0 if dist > 14.0 else 64.0
			accel = (lead_dir2 * max_spd - zg_vel).limit_length(175.0)
			zg_vel += accel * dt
			var prev_c3 := pos + center_off
			pos += zg_vel * dt
			var cur_c3 := pos + center_off
			var safe_c3 := ActorSep.slide_around_3d(prev_c3, cur_c3, p_c, min_sep_3d)
			if not safe_c3.is_equal_approx(cur_c3):
				pos += safe_c3 - cur_c3
				zg_vel = ActorSep.cancel_closing_velocity_3d(zg_vel, p_vel, safe_c3, p_c)
			yaw = rotate_toward(yaw, atan2(-dir3.x, -dir3.z), 10.0 * dt)
			var rel_close2 := maxf(0.0, (zg_vel - p_vel).dot(dir3))
			var melee_trigger := 4.4 + clampf(rel_close2 * 0.30, 0.0, 14.0)
			if dist <= melee_trigger:
				var strike_idx := _i(state.get("normal_strike"), 0)
				var next_move := "pursuit_sweep" if (strike_idx % 2 == 1) else "double_cut"
				var spec_n := duelist_move_spec(next_move)
				var strikes_n: Array = spec_n["strikes"]
				state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
				state["duel_normal_active"] = true
				state["duel_normal_move"] = next_move
				state["duel_normal_time"] = 0.0
				state["duel_normal_windup"] = float(spec_n["windup_end"])
				state["duel_normal_rate"] = DUELIST_NORMAL_RATE
				state["duel_normal_ext"] = DUELIST_NORMAL_EXT
				state["normal_strike_sub"] = 0
				state["normal_strike"] = (strike_idx + 1) % maxi(1, strikes_n.size())
				state["clip"] = "slash"
				state["clip_time"] = 0.0
				var stn0: Vector4 = strikes_n[0]
				state["attack_hit_from"] = stn0.z
				state["attack_hit_to"] = stn0.w
				state["attack_hit_swing"] = false
				events["begin_normal"] = {"strike_idx": strike_idx, "move_name": next_move, "advance_strike": true}

		if not duel_peers.is_empty():
			var d_prev_c: Vector3 = duel_start_pos + center_off
			var d_cur_c: Vector3 = pos + center_off
			var d_pres := ActorSep.constrain_enemy_from_peers_3d(duel_self_id, duel_self_slot, d_prev_c, d_cur_c, zg_vel, body_r, duel_peers)
			var d_safe_c: Vector3 = d_pres["center"]
			if not d_safe_c.is_equal_approx(d_cur_c):
				pos += d_safe_c - d_cur_c
				zg_vel = d_pres["vel"]
		state["pos"] = pos
		state["yaw"] = yaw
		state["zero_g_vel"] = zg_vel
		state["vel"] = zg_vel
		events["zero_g_accel"] = accel
		return events

	# --- Ground MechDuelist (POD simulation matching enemy_duelist.gd phases & timings) ---
	state["blink_cd"] = maxf(0.0, _f(state.get("blink_cd"), 0.0) - dt)
	var atk_cd := maxf(0.0, _f(state.get("attack_cd"), 0.0) - dt)
	state["attack_cd"] = atk_cd
	var phase := _i(state.get("phase"), DUELIST_PHASE_PACING)
	var page := _f(state.get("phase_age"), 0.0) + dt
	state["phase_age"] = page
	var to_p_g := p_pos - pos
	var flat := Vector3(to_p_g.x, 0.0, to_p_g.z)
	var dist_g := flat.length()
	var aim_yaw := atan2(-flat.x, -flat.z) if dist_g > 1e-4 else yaw

	if phase == DUELIST_PHASE_PACING or phase == DUELIST_PHASE_SETTLING:
		if phase == DUELIST_PHASE_PACING and dist_g <= DUELIST_WAKE_RANGE:
			phase = DUELIST_PHASE_SETTLING
			state["phase"] = phase
			state["phase_age"] = 0.0
		var pe := _f(state.get("pace_elapsed"), 0.0) + dt
		if phase == DUELIST_PHASE_SETTLING:
			# Pace.brace_time settles at the next step beat (~0.35s)
			if page >= 0.35:
				phase = DUELIST_PHASE_OPENING
				state["phase"] = phase
				state["phase_age"] = 0.0
				state["sequence_t"] = DUELIST_PACE_DURATION
		else:
			if pe >= DUELIST_PACE_DURATION:
				pe -= DUELIST_PACE_DURATION
				state["pace_reverse"] = not _b(state.get("pace_reverse"), false)
		state["pace_elapsed"] = pe
		yaw = lerp_angle(yaw, aim_yaw, minf(1.0, 6.5 * dt))
		state["vel"] = Vector3.ZERO
	elif phase == DUELIST_PHASE_OPENING:
		var seq_t := _f(state.get("sequence_t"), DUELIST_PACE_DURATION)
		var lead_in := clampf(DUELIST_ATTACK_AT - seq_t, 0.0, dt)
		var atk_dt := dt - lead_in
		if atk_dt > 0.0:
			var before := maxf(seq_t - DUELIST_ATTACK_AT, 0.0)
			var secs := duelist_attack_seconds(before, false) + atk_dt
			seq_t = minf(DUELIST_ATTACK_AT + duelist_attack_clip_time(secs, false), DUELIST_END)
		else:
			seq_t += lead_in
		state["sequence_t"] = seq_t
		yaw = lerp_angle(yaw, aim_yaw, minf(1.0, 8.0 * dt))
		var atk_t := seq_t - DUELIST_ATTACK_AT
		if atk_t >= DUELIST_LUNGE_BURST_START and atk_t <= DUELIST_LUNGE_BURST_END and dist_g > 3.6:
			var lunge_v := flat.normalized() * minf((dist_g - 3.2) / maxf(dt, 0.016), 32.0)
			pos += lunge_v * dt
			state["vel"] = lunge_v
		else:
			state["vel"] = Vector3.ZERO
		if seq_t >= DUELIST_END:
			state["phase"] = DUELIST_PHASE_MELEE
			state["phase_age"] = 0.0
	else:
		# Phase.MELEE
		yaw = lerp_angle(yaw, aim_yaw, minf(1.0, 6.5 * dt))
		if _b(state.get("duel_normal_active"), false) or _s(state.get("clip"), "") == "slash":
			_duelist_advance_normal_clock(state, dt)
			state["vel"] = Vector3.ZERO
		else:
			if dist_g > 3.1:
				var move_v := flat.normalized() * 10.2
				pos += move_v * dt
				state["vel"] = move_v
			else:
				state["vel"] = Vector3.ZERO
				if atk_cd <= 0.0:
					var si := _i(state.get("normal_strike"), 0)
					var mname := "pursuit_sweep" if (si % 2 == 1) else "double_cut"
					var spec_m := duelist_move_spec(mname)
					var strikes_m: Array = spec_m["strikes"]
					state["swung_serial"] = _i(state.get("swung_serial"), 0) + 1
					state["duel_normal_active"] = true
					state["duel_normal_move"] = mname
					state["duel_normal_time"] = 0.0
					state["duel_normal_windup"] = float(spec_m["windup_end"])
					state["duel_normal_rate"] = DUELIST_NORMAL_RATE
					state["duel_normal_ext"] = DUELIST_NORMAL_EXT
					state["normal_strike_sub"] = 0
					state["normal_strike"] = (si + 1) % maxi(1, strikes_m.size())
					state["clip"] = "slash"
					state["clip_time"] = 0.0
					var stm0: Vector4 = strikes_m[0]
					state["attack_hit_from"] = stm0.z
					state["attack_hit_to"] = stm0.w
					state["attack_hit_swing"] = false

	var ground_move := _cb(env, "ground_move")
	pos = ActorSep.constrain_enemy_from_player_xz(pos, pos, body_h, p_pos, ActorSep.PLAYER_RADIUS + body_r, ground_move)
	if not duel_peers.is_empty():
		var duel_car_id := _i(state.get("stand_car_id"), _i(env.get("stand_car_id"), 0))
		pos = ActorSep.constrain_enemy_from_peers_xz(duel_self_id, duel_self_slot, duel_start_pos, pos, body_r, body_h, duel_peers, ground_move, duel_car_id)
	if _b(env.get("has_bounds"), false) and not ground_move.is_valid():
		var bounds: AABB = env.get("bounds", AABB()) as AABB
		pos.x = clampf(pos.x, bounds.position.x + body_r, bounds.end.x - body_r)
		pos.z = clampf(pos.z, bounds.position.z + body_r, bounds.end.z - body_r)
	state["pos"] = pos
	state["yaw"] = yaw
	return events


# ============================================================================
# 5. PhaseBoss (POD Step)
# ============================================================================

static func step_phase_boss(state: Dictionary, env: Dictionary, dt: float) -> Dictionary:
	var events: Dictionary = {}
	var act := _s(state.get("action"), "idle")
	var act_t := _f(state.get("action_time"), 0.0) + dt
	state["action_time"] = act_t
	var pos := _v3(state.get("pos"), Vector3.ZERO)
	var p_pos := _v3(env.get("player_pos"), Vector3.ZERO)
	var to_p := p_pos - pos
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var turn_rate := 1.8 if act == "sprint" else 3.5
	var yaw := _f(state.get("yaw"), 0.0)
	if dist > 1e-2:
		yaw = lerp_angle(yaw, atan2(-flat.x, -flat.z), minf(1.0, turn_rate * dt))
	state["yaw"] = yaw

	if act == "sprint":
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var vel := fwd * 17.0
		pos += vel * dt
		state["vel"] = vel
	elif act == "walk":
		var vel_w := (flat / maxf(dist, 0.01)) * 4.0 if dist > 5.0 else Vector3.ZERO
		pos += vel_w * dt
		state["vel"] = vel_w
	else:
		state["vel"] = Vector3.ZERO

	if _b(env.get("has_bounds"), false):
		var bounds: AABB = env.get("bounds", AABB()) as AABB
		pos.x = clampf(pos.x, bounds.position.x + 2.0, bounds.end.x - 2.0)
		pos.z = clampf(pos.z, bounds.position.z + 2.0, bounds.end.z - 2.0)
	state["pos"] = pos

	if act == "idle" or act == "walk":
		var cd := maxf(0.0, _f(state.get("attack_cd"), 0.35) - dt)
		state["attack_cd"] = cd
		if cd <= 0.0:
			state["action"] = "sweep" if dist <= 15.0 else "walk"
			state["action_time"] = 0.0
			state["attack_hit_swing"] = false
	else:
		var dur := _f(BOSS_DURATIONS.get(act), 1.35)
		if act_t >= dur:
			state["action"] = "walk" if dist > 11.5 else "idle"
			state["action_time"] = 0.0
			state["attack_hit_swing"] = false
			state["attack_cd"] = 0.40
	return events
