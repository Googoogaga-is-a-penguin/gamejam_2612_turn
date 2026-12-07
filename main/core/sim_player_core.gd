extends RefCounted
## Single-source-of-truth player kinematics, zero-G/ground integration, parry-window state machine,
## and 3D actor separation shared by BOTH live player.gd and lookahead DetSimWorld.
## Pure & thread-safe: NO class_name, NO SceneTree/Node/autoload access.

const ActorSep = preload("res://core/actor_separation.gd")
const SimKin = preload("res://core/sim_kinematics.gd")

const PLAYER_RADIUS := 0.78
const PLAYER_HEIGHT := 3.74


static func compute_actor_xf(p: Dictionary, zero_g: bool) -> Transform3D:
	if zero_g or SimKin._b(p.get("zero_g_mode"), false):
		var zgr: Variant = p.get("zero_g_rot")
		if zgr is Basis:
			return Transform3D((zgr as Basis).orthonormalized(), p["pos"] as Vector3)
	return Transform3D(Basis(Vector3.UP, SimKin._f(p.get("yaw"), 0.0)), p["pos"] as Vector3)


## Single-source zero-G thrust impulse (used by live player._step_zero_g).
static func step_zero_g_thrust(zg_vel: Vector3, basis: Basis, mv: Vector2,
		want_dash: bool, want_jump: bool, dash_pressed: bool, jump_pressed: bool,
		boost_speed: float, max_speed: float) -> Vector3:
	if not want_dash and not want_jump:
		return zg_vel
	var b := basis.orthonormalized()
	var fwd := -b.z
	var right := b.x
	var up := b.y
	var thrust_dir := Vector3.ZERO
	if want_jump and not dash_pressed:
		thrust_dir = up
		if mv.length() > 0.15:
			thrust_dir += (right * mv.x + fwd * (-mv.y)) * 0.45
	else:
		thrust_dir = right * mv.x + fwd * (-mv.y)
		if jump_pressed:
			thrust_dir += up
		if thrust_dir.length_squared() < 0.01:
			thrust_dir = fwd
	thrust_dir = thrust_dir.normalized()
	var next_vel := zg_vel * 0.35 + thrust_dir * boost_speed
	if next_vel.length() > max_speed:
		next_vel = next_vel.normalized() * max_speed
	return next_vel


## Single-source zero-G inertial integration + block_push decay (shared by live player._step_zero_g & DetSimWorld).
static func step_zero_g_motion(pos: Vector3, zg_vel: Vector3, block_push: Vector3, dt: float) -> Dictionary:
	var new_pos := pos + zg_vel * dt
	var bpush := block_push
	if bpush.length_squared() > 0.0001:
		new_pos += bpush * dt
		bpush *= exp(-7.0 * dt)
		if bpush.length() < 0.05:
			bpush = Vector3.ZERO
	return {
		"pos": new_pos,
		"vel": zg_vel,
		"block_push": bpush,
	}


## Single-source committed-parry active window check (shared by live player.gd & DetSimWorld).
static func step_parry_committed_window(strike_active: bool, swing_done: bool,
		blade_active: bool, blade_done: bool, parry_hold: float, dt: float) -> Dictionary:
	var still_running := false
	var next_hold := parry_hold
	if strike_active:
		still_running = not swing_done
	elif blade_active:
		if not blade_done:
			still_running = true
		else:
			if next_hold > 0.0:
				next_hold = maxf(0.0, next_hold - dt)
			still_running = next_hold > 0.0
	else:
		if next_hold > 0.0:
			next_hold = maxf(0.0, next_hold - dt)
		still_running = next_hold > 0.0
	return {
		"still_running": still_running,
		"parry_hold": next_hold,
	}


## Single-source 2-pass 3D zero-G player-vs-enemies separation (mirrors live player._resolve_enemy_bodies).
static func resolve_zero_g_player_vs_enemies(start_pos: Vector3, goal_pos: Vector3, zg_vel: Vector3,
		enemies: Array, enemy_descs: Array) -> Dictionary:
	if enemies.is_empty():
		return {"hit": false, "pos": goal_pos, "vel": zg_vel}
	var resolved := goal_pos
	var hit_idx := -1
	var hit_ctr := Vector3.ZERO
	var hit_ev := Vector3.ZERO
	for _pass in 2:
		for ei in enemies.size():
			var e: Dictionary = enemies[ei]
			if not bool(e.get("alive", false)):
				continue
			var eeid := SimKin._s(e.get("enemy_id"), "")
			var ekind := SimKin._s(e.get("kind"), "")
			if eeid == "phase_boss" or ekind == "boss":
				continue
			if (ekind == "phase" or eeid == "shard_phantom") and not SimKin._b(e.get("phase_visible"), true):
				continue
			var ed_idx := int(e.get("desc_idx", 0))
			var edesc: SimKin.EnemyKinematicsDesc = enemy_descs[ed_idx] if ed_idx >= 0 and ed_idx < enemy_descs.size() else null
			var er := edesc.body_radius if edesc != null else 0.96
			var eh := edesc.body_height if edesc != null else 3.21
			if er <= 0.0:
				continue
			var e_pos: Vector3 = e["pos"]
			var e_ctr := e_pos + Vector3.UP * (eh * 0.5)
			var up_off := Vector3.UP * 1.85
			var safe_pc := ActorSep.slide_around_3d(start_pos + up_off, resolved + up_off, e_ctr, PLAYER_RADIUS + er)
			var next := safe_pc - up_off
			if not next.is_equal_approx(resolved):
				resolved = next
				hit_idx = ei
				hit_ctr = e_ctr
				hit_ev = e.get("zero_g_vel", e.get("vel", Vector3.ZERO))
	if hit_idx < 0 or resolved.is_equal_approx(goal_pos):
		return {"hit": false, "pos": goal_pos, "vel": zg_vel}
	var next_vel := ActorSep.cancel_closing_velocity_3d(zg_vel, hit_ev, resolved + Vector3.UP * 1.85, hit_ctr)
	return {"hit": true, "pos": resolved, "vel": next_vel}


## Ground / carrier player-vs-enemy horizontal separation (POD mirror).
static func separate_player_enemy_pod(p: Dictionary, e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, zero_g: bool) -> bool:
	var p_pos: Vector3 = p["pos"]
	var p_vel: Vector3 = p["vel"]
	var e_pos: Vector3 = e["pos"]
	var ekind := SimKin._s(e.get("kind"), edesc.kind)
	var eeid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)
	if (ekind == "phase" or eeid == "shard_phantom") and not SimKin._b(e.get("phase_visible"), true):
		return false
	if eeid == "phase_boss" or ekind == "boss":
		return false
	var min_sep := PLAYER_RADIUS + edesc.body_radius
	if zero_g or SimKin._b(p.get("zero_g_mode"), false):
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
			return true
		return false
	var diff := Vector3(p_pos.x - e_pos.x, 0.0, p_pos.z - e_pos.z)
	var d2 := diff.length_squared()
	if d2 < min_sep * min_sep and d2 > 1e-8:
		var d := sqrt(d2)
		var push := diff / d * (min_sep - d) * 0.5
		p["pos"] = p_pos + push
		e["pos"] = e_pos - push
		return true
	return false


## Unified POD player tick for lookahead simulation (post-trigger inputs locked).
static func step_player_pod(p: Dictionary, plats: Array, projs: Array, rig_desc: SimKin.RigKinematicsDesc,
		enemies: Array, enemy_descs: Array, zero_g: bool, gravity: float, solids_f32: PackedFloat32Array,
		bounds: AABB, has_bounds: bool, building_boxes: Array, params: Dictionary, dt: float,
		native_inst: RefCounted = null) -> void:
	if not bool(p["alive"]):
		return
	p["invuln"] = maxf(0.0, float(p.get("invuln", 0.0)) - dt)

	var pos: Vector3 = p["pos"]
	var saved_pos := pos
	var vel: Vector3 = p["vel"]
	var yaw := float(p["yaw"])
	var is_zg := zero_g or SimKin._b(p.get("zero_g_mode"), false)

	# 1. Galilean carry if standing on moving car deck
	var sc_idx := int(p.get("stand_car_idx", -1))
	if sc_idx >= 0 and sc_idx < plats.size():
		var car: Dictionary = plats[sc_idx]
		pos += car.get("step_delta", Vector3.ZERO) as Vector3
		var yd := float(car.get("yaw_delta", 0.0))
		if absf(yd) > 1e-6:
			yaw = wrapf(yaw + yd, -PI, PI)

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
	if is_zg:
		var zgv: Vector3 = p.get("zero_g_vel", vel)
		var zg_res := step_zero_g_motion(pos, zgv, bpush, dt)
		pos = zg_res["pos"]
		zgv = zg_res["vel"]
		p["block_push"] = zg_res["block_push"]
		# Match live player._step_zero_g: resolve enemy bodies immediately after motion
		var sep_res := resolve_zero_g_player_vs_enemies(saved_pos, pos, zgv, enemies, enemy_descs)
		if bool(sep_res["hit"]):
			pos = sep_res["pos"]
			zgv = sep_res["vel"]
		vel = zgv
		p["zero_g_vel"] = zgv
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
		if solids_f32.size() > 0 and native_inst != null and native_inst.has_method("solve_move_aabb"):
			var next_pos: Vector3 = native_inst.call("solve_move_aabb", pos, pos + delta, solids_f32, PLAYER_RADIUS, PLAYER_HEIGHT, 0.45)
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
			elif sc_idx >= 0 and sc_idx < plats.size():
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
		var lunge_d := SimKin._f(rs.get("lunge_distance"), 0.0)
		if lunge_d > 0.01 and not is_zg:
			var l0 := SimKin.eval_vesper_lunge_at(rig_desc, rs, at0)
			var l1 := SimKin.eval_vesper_lunge_at(rig_desc, rs, at)
			var l_step := l1 - l0
			if absf(l_step) > 1e-6:
				var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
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

	# 5. Parry / committed-intercept state machine (shared with live player.gd)
	var parry_auto := SimKin._b(params.get("parry.auto_aim"), true)
	var parry_committed := SimKin._b(p.get("parry_committed"), false)
	var inter_on := SimKin._b(p.get("intercept_on"), false)
	var parry_hold := SimKin._f(p.get("parry_hold"), 0.0)
	if parry_committed:
		var has_sw := SimKin._b(rs.get("has_swing"), false)
		var sw_done := true
		if has_sw:
			var sp_d: Dictionary = rs.get("swing_path", {}) as Dictionary if rs.get("swing_path") is Dictionary else {}
			var sp_dur := SimKin._f(sp_d.get("t_approach"), 0.05) + SimKin._f(sp_d.get("t_strike"), 0.04) + SimKin._f(sp_d.get("t_recover"), 0.14)
			sw_done = SimKin._f(rs.get("swing_t"), 0.0) >= sp_dur
		var has_bp := SimKin._b(rs.get("has_blade_path"), false)
		var bp_done := true
		if has_bp:
			var bp_d: Dictionary = rs.get("blade_path", {}) as Dictionary if rs.get("blade_path") is Dictionary else {}
			var bp_dur := SimKin._f(bp_d.get("duration"), 0.10)
			bp_done = SimKin._f(rs.get("blade_t"), 0.0) >= bp_dur
		var pwin := step_parry_committed_window(has_sw, sw_done, has_bp, bp_done, parry_hold, dt)
		parry_hold = float(pwin["parry_hold"])
		if not bool(pwin["still_running"]):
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
		var p_xf_now := compute_actor_xf(p, is_zg)
		var p_up_now := p_xf_now.basis.y.normalized()
		var p_fwd_now := -p_xf_now.basis.z.normalized()
		var chest_now := pos + p_up_now * 2.15
		var best_eta := INF
		var best_tid := 0
		for it_v in projs:
			var it := it_v as Dictionary
			if not bool(it.get("alive", false)) or SimKin._s(it.get("owner"), "enemy") != "enemy" or SimKin._b(it.get("spent"), false):
				continue
			var ipos: Vector3 = it["pos"]
			var ivel: Vector3 = it["vel"]
			var spd := ivel.length()
			if spd < 1.0:
				continue
			var to_c := chest_now - ipos
			var dist := to_c.length()
			var dir_in := ivel / spd
			var closing := dir_in.dot(to_c / maxf(dist, 0.001))
			if closing < 0.25:
				continue
			if not is_zg:
				var flat_to := Vector3(ipos.x - pos.x, 0.0, ipos.z - pos.z)
				if flat_to.length_squared() > 0.01 and flat_to.normalized().dot(Vector3(p_fwd_now.x, 0.0, p_fwd_now.z).normalized()) < min_closing:
					continue
			var eta := maxf(0.0, (dist - 1.55) / spd)
			if eta <= shot_lead and (dist <= reach * 2.5 or eta <= 0.35) and eta < best_eta:
				best_eta = eta
				best_tid = int(it.get("id", 0))
		if best_tid != 0:
			inter_on = true
			parry_committed = true
			parry_hold = maxf(best_eta + 0.14, 0.16)
			p["shot_target_id"] = best_tid
			p["parry_kind"] = &"shot"
	p["parry_committed"] = parry_committed
	p["parry_hold"] = parry_hold
	p["intercept_on"] = inter_on
	p["parry_guard_on"] = inter_on or (parry_t > 0.0 and not parry_auto)
	p["parry_active"] = parry_t > 0.0 or parry_committed or inter_on


## Single-source player damage / one-hit-kill / god-mode rule (mirrors live player.hurt).
static func apply_player_damage(p: Dictionary, amount: float, params: Dictionary) -> void:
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
	p["hp"] = 0.0
	p["alive"] = false


static func finish_player_parry_pod(p: Dictionary) -> void:
	p["parry_committed"] = false
	p["intercept_on"] = false
	p["parry_hold"] = 0.0
	p["parry_timer"] = 0.0
	p["parry_active"] = false
	p["parry_guard_on"] = false
	p["shot_target_id"] = 0
