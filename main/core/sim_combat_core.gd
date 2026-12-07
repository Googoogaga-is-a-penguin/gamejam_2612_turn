extends RefCounted
## Single-source-of-truth melee combat resolution & seen-block evaluation shared by BOTH
## live combat.gd and lookahead DetSimWorld.
## Pure & thread-safe: NO class_name, NO SceneTree/Node/autoload access.

const BladeProxyClass = preload("res://core/blade_proxy.gd")
const SimKin = preload("res://core/sim_kinematics.gd")
const SimPlayerCore = preload("res://core/sim_player_core.gd")


## Exact segment-segment squared distance (pure math, used for blade-vs-blade broadphase & sweeps).
static func seg_seg_dist_sq(p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3) -> float:
	var d1 := p1 - p0
	var d2 := q1 - q0
	var r := p0 - q0
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and e <= 1e-9:
		return r.length_squared()
	if a <= 1e-9:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-9:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom > 1e-9:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var c0 := p0 + d1 * s
	var c1 := q0 + d2 * t
	return c0.distance_squared_to(c1)


static func seg_seg_closest(p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3) -> Array:
	var d1 := p1 - p0
	var d2 := q1 - q0
	var r := p0 - q0
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and e <= 1e-9:
		return [p0, q0]
	if a <= 1e-9:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-9:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom > 1e-9:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return [p0 + d1 * s, q0 + d2 * t]


static func seg_near_sphere(a: Vector3, b: Vector3, c: Vector3, r: float) -> bool:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8:
		return a.distance_squared_to(c) <= r * r
	var t := clampf((c - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_squared_to(c) <= r * r


## Single-source swept blade-vs-blade broadphase (shared by live combat.gd & DetSimWorld).
static func blades_near_swept(prev_a: Transform3D, cur_a: Transform3D, span_a: Vector2,
		prev_b: Transform3D, cur_b: Transform3D, span_b: Vector2, max_d: float,
		native_inst: RefCounted = null) -> bool:
	var a00 := prev_a * Vector3(0.0, span_a.x, 0.0)
	var a01 := prev_a * Vector3(0.0, span_a.y, 0.0)
	var a10 := cur_a * Vector3(0.0, span_a.x, 0.0)
	var a11 := cur_a * Vector3(0.0, span_a.y, 0.0)
	var b00 := prev_b * Vector3(0.0, span_b.x, 0.0)
	var b01 := prev_b * Vector3(0.0, span_b.y, 0.0)
	var b10 := cur_b * Vector3(0.0, span_b.x, 0.0)
	var b11 := cur_b * Vector3(0.0, span_b.y, 0.0)
	if native_inst != null and native_inst.has_method("blades_near_swept"):
		return bool(native_inst.call("blades_near_swept", a00, a01, a10, a11, b00, b01, b10, b11, max_d))
	var max_d2 := max_d * max_d
	if seg_seg_dist_sq(a10, a11, b10, b11) <= max_d2:
		return true
	if seg_seg_dist_sq(a00, a01, b00, b01) <= max_d2:
		return true
	if seg_seg_dist_sq(a00, a01, b10, b11) <= max_d2:
		return true
	if seg_seg_dist_sq(a10, a11, b00, b01) <= max_d2:
		return true
	return false


static func sweep_blade_parts_fallback(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3,
		blade_r: float, parts: Array) -> Dictionary:
	var best_d2 := INF
	var best_pt := Vector3.ZERO
	var best_n := Vector3.UP
	var hit := false
	for k in 3:
		var u := float(k) * 0.5
		var sa := a0.lerp(a1, u)
		var sb := b0.lerp(b1, u)
		for part_v in parts:
			var part := part_v as Dictionary
			var pa: Vector3 = part["a"]
			var pb: Vector3 = part["b"]
			var rad := float(part["r"]) + blade_r
			var pair := seg_seg_closest(sa, sb, pa, pb)
			var c0: Vector3 = pair[0]
			var c1: Vector3 = pair[1]
			var d2 := c0.distance_squared_to(c1)
			if d2 <= rad * rad and d2 < best_d2:
				best_d2 = d2
				best_pt = c1
				var n := c0 - c1
				best_n = n.normalized() if n.length_squared() > 1e-6 else Vector3.UP
				hit = true
	return {"hit": hit, "point": best_pt, "normal": best_n}


static func sweep_sphere_parts(a: Vector3, b: Vector3, radius: float, parts: Array) -> Dictionary:
	var best_d2 := INF
	var best_pt := Vector3.ZERO
	var best_n := Vector3.UP
	var hit := false
	for part_v in parts:
		var part := part_v as Dictionary
		var pa: Vector3 = part["a"]
		var pb: Vector3 = part["b"]
		var rad := float(part["r"]) + radius
		var pair := seg_seg_closest(a, b, pa, pb)
		var c0: Vector3 = pair[0]
		var c1: Vector3 = pair[1]
		var d2 := c0.distance_squared_to(c1)
		if d2 <= rad * rad and d2 < best_d2:
			best_d2 = d2
			best_pt = c1
			var n := c0 - c1
			best_n = n.normalized() if n.length_squared() > 1e-6 else Vector3.UP
			hit = true
	return {"hit": hit, "point": best_pt, "normal": best_n}


## Single-source swept blade-vs-parts hit test (shared by live combat.gd & DetSimWorld).
static func sweep_blade_vs_parts(prev_xf: Transform3D, cur_xf: Transform3D, blade_proxy: Variant,
		blade_span: Vector2, fallback_r: float, parts: Array) -> Dictionary:
	if blade_proxy is BladeProxyClass and not (blade_proxy as BladeProxyClass).pieces.is_empty():
		return BladeProxyClass.sweep_capsule_parts(prev_xf, cur_xf, blade_proxy as BladeProxyClass, parts)
	var seg0 := SimKin.blade_segment(prev_xf, blade_span)
	var seg1 := SimKin.blade_segment(cur_xf, blade_span)
	return sweep_blade_parts_fallback(seg0[0], seg0[1], seg1[0], seg1[1], fallback_r, parts)


## Single-source hit vs seen-block & damage/opening-clamp decision (shared by live combat.gd & DetSimWorld).
static func evaluate_player_hit_on_target(blocks_when_seen: bool, seen: bool, base_dmg: float,
		enemy_id: String, enemy_kind: String, enemy_hp: float, enemy_max_hp: float, enemy_phase: int) -> Dictionary:
	if blocks_when_seen and seen:
		return {"kind": "block", "damage": 0.0, "new_hp": enemy_hp, "killed": false}
	var dmg := base_dmg
	# MechDuelist opening phase damage clamp: SETTLING (1) or OPENING (2) cannot kill when max_hp > 1.0
	if (enemy_id == "mech_duelist" or enemy_kind == "duelist") and enemy_max_hp > 1.0 and (enemy_phase == 1 or enemy_phase == 2):
		dmg = minf(dmg, maxf(0.0, enemy_hp - 1.0))
	var new_hp := maxf(0.0, enemy_hp - dmg)
	var killed := new_hp <= 0.0
	return {
		"kind": "kill" if killed else "hit",
		"damage": dmg,
		"new_hp": new_hp,
		"killed": killed,
	}


## Single-source POD enemy melee & heavy-beam attack resolution (DetSimWorld).
static func resolve_enemy_attack_pod(e: Dictionary, edesc: SimKin.EnemyKinematicsDesc, p: Dictionary,
		rig_desc: SimKin.RigKinematicsDesc, ew_prev: Transform3D, ew_curr: Transform3D,
		pw_prev: Transform3D, pw_curr: Transform3D, player_parts: Array,
		level_geometry: RefCounted, params: Dictionary, native_inst: RefCounted, _dt: float) -> void:
	if SimKin._b(params.get("rules.god_mode"), false) or SimKin._f(p.get("invuln"), 0.0) > 0.0:
		return
	var kind := SimKin._s(e.get("kind"), edesc.kind)
	var eid := SimKin._s(e.get("enemy_id"), edesc.enemy_id)

	# Wheel sentry heavy beam during Phase.FIRING (4) — includes #55 space_hull occlusion clip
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
		var max_reach := 340.0 if SimKin._b(e.get("zero_g_mode"), false) else 48.0
		var limit := max_reach
		var beam_end := muzzle + dir * max_reach
		if level_geometry != null and level_geometry.has_method("raycast"):
			var occ: Variant = level_geometry.call("raycast", muzzle, beam_end)
			if occ is Dictionary and not (occ as Dictionary).is_empty():
				var hit_pt: Vector3 = (occ as Dictionary).get("point", beam_end)
				limit = maxf(0.0, (hit_pt - muzzle).dot(dir))
				beam_end = hit_pt
		if limit <= 0.0:
			return
		var bhit := sweep_sphere_parts(muzzle, beam_end, 0.84, player_parts)
		if bool(bhit.get("hit", false)):
			var contact: Vector3 = bhit.get("point", beam_end)
			var bdist := (contact - muzzle).dot(dir)
			if bdist >= 0.0 and bdist <= limit:
				e["beam_hit"] = true
				SimPlayerCore.apply_player_damage(p, float(params.get("archer.arrow_damage", 1.0)), params)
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
		var bhit2 := sweep_sphere_parts(e_center, p["pos"] as Vector3 + Vector3.UP * 1.5, boss_reach * 0.45, player_parts)
		if bool(bhit2.get("hit", false)):
			e["attack_hit_swing"] = true
			SimPlayerCore.apply_player_damage(p, float(params.get("mob.damage", 1.0)), params)
		return

	# ArcSentinel / MechDuelist melee swing hit window
	var clip := SimKin._s(e.get("clip"), "")
	var in_win := false
	if (kind == "duelist" or eid == "mech_duelist") and SimKin._b(e.get("duel_normal_active"), false):
		var dnt := SimKin._f(e.get("duel_normal_time"), 0.0)
		var dnw := SimKin._f(e.get("duel_normal_windup"), 0.30)
		in_win = dnt >= dnw and dnt <= dnw + 0.38
	elif clip == "attack1" or clip == "attack2" or clip == "slash":
		var ct := float(e.get("clip_time", 0.0))
		in_win = ct >= float(e.get("attack_hit_from", 0.14)) and ct <= float(e.get("attack_hit_to", 0.56))
	if not in_win or bool(e.get("attack_hit_swing", false)):
		return

	if SimKin.blade_blocked_by_terrain_pod(level_geometry, ew_prev, ew_curr, edesc.blade_span, edesc.blade_proxy):
		return

	var e_seg0: Array = SimKin.blade_segment(ew_prev, edesc.blade_span)
	var e_seg1: Array = SimKin.blade_segment(ew_curr, edesc.blade_span)
	var p_seg0: Array = SimKin.blade_segment(pw_prev, rig_desc.blade_span)
	var p_seg1: Array = SimKin.blade_segment(pw_curr, rig_desc.blade_span)

	# Melee parry clash check (blade vs blade when player is guarding)
	var melee_blk := SimKin._b(params.get("parry.melee_block"), true)
	var guard_up := SimKin._b(p.get("parry_guard_on"), false) or SimKin._b(p.get("intercept_on"), false) \
		or (SimKin._f(p.get("parry_timer"), 0.0) > 0.0 and not SimKin._b(params.get("parry.auto_aim"), true))
	if melee_blk and guard_up:
		var parried := false
		if blades_near_swept(pw_prev, pw_curr, rig_desc.blade_span, ew_prev, ew_curr, edesc.blade_span, 1.85, native_inst):
			if rig_desc.blade_proxy is BladeProxyClass and edesc.blade_proxy is BladeProxyClass \
					and not (rig_desc.blade_proxy as BladeProxyClass).pieces.is_empty() \
					and not (edesc.blade_proxy as BladeProxyClass).pieces.is_empty():
				var clash: Dictionary = BladeProxyClass.blade_vs_blade_swept(
					pw_prev, pw_curr, rig_desc.blade_proxy as BladeProxyClass,
					ew_prev, ew_curr, edesc.blade_proxy as BladeProxyClass,
					0.18, rig_desc.blade_span, edesc.blade_span, 3, 4, -1)
				parried = bool(clash.get("hit", false))
			else:
				parried = _blades_near_swept_pod(p_seg0[0], p_seg0[1], p_seg1[0], p_seg1[1],
					e_seg0[0], e_seg0[1], e_seg1[0], e_seg1[1], 0.55)
		if parried:
			var is_zg_e := SimKin._b(e.get("zero_g_mode"), false)
			if SimKin._b(p.get("zero_g_mode"), false):
				var push3: Vector3 = (p["pos"] as Vector3) - (e["pos"] as Vector3)
				var pdir3 := push3.normalized() if push3.length_squared() > 1e-4 else Vector3.BACK
				p["block_push"] = pdir3 * SimKin._f(params.get("parry.block_knockback"), 14.0)
			else:
				var push2: Vector3 = (p["pos"] as Vector3) - (e["pos"] as Vector3)
				push2.y = 0.0
				var pdir2 := push2.normalized() if push2.length_squared() > 1e-4 else Vector3.BACK
				p["vel"] = (p["vel"] as Vector3) + pdir2 * SimKin._f(params.get("parry.block_knockback"), 14.0)
			e["attack_hit_swing"] = true
			if is_zg_e and eid == "arc_sentinel":
				var rpush: Vector3 = (p["pos"] as Vector3) - (e["pos"] as Vector3)
				var pdir := rpush.normalized() if rpush.length_squared() > 1e-4 else Vector3.FORWARD
				e["zero_g_vel"] = -pdir * 18.0
				e["vel"] = e["zero_g_vel"]
			SimPlayerCore.finish_player_parry_pod(p)
			return

	var e_hit := sweep_blade_vs_parts(ew_prev, ew_curr, edesc.blade_proxy, edesc.blade_span, 0.32, player_parts)
	if bool(e_hit.get("hit", false)):
		e["attack_hit_swing"] = true
		SimPlayerCore.apply_player_damage(p, float(params.get("mob.damage", 1.0)), params)


## Single-source POD player melee swing resolution against all active wave enemies.
static func resolve_player_swing_pod(p: Dictionary, rig_desc: SimKin.RigKinematicsDesc,
		pw_prev: Transform3D, pw_curr: Transform3D, enemies: Array, enemy_descs: Array,
		cam_pos: Vector3, cam_frustum: PackedFloat32Array, cam_inv_xf: Transform3D, cam_proj: Vector4,
		walls_f32: PackedFloat32Array, _level_geometry: RefCounted, params: Dictionary,
		kill_info: Dictionary, enemy_parts_scratch: Array, native_inst: RefCounted,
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
		if not seg_near_sphere(p_seg0[0], p_seg1[1], e_center, broad_r) and not seg_near_sphere(p_seg1[0], p_seg1[1], e_center, broad_r):
			continue
		var exf := Transform3D(Basis(Vector3.UP, float(e["yaw"])), e["pos"])
		SimKin.eval_enemy_hit_parts(edesc, exf, enemy_parts_scratch)

		var hres := sweep_blade_vs_parts(pw_prev, pw_curr, rig_desc.blade_proxy, rig_desc.blade_span, blade_r, enemy_parts_scratch)
		if bool(hres.get("hit", false)):
			hit_ids.append(eid_num)
			p["swing_hit_ids"] = hit_ids
			var has_blocks_when_seen := SimKin._b(e.get("blocks_vis_type"), false) \
				or eeid == "arc_sentinel" or ekind == "melee" or ekind == "mob" \
				or eeid == "wheel_sentry" or ekind == "archer" \
				or eeid == "mech_duelist" or ekind == "duelist" \
				or eeid == "shard_phantom" or ekind == "phase"
			var can_block := block_vis and has_blocks_when_seen and SimKin._f(e.get("guard_broken"), 0.0) <= 0.0
			var seen := false
			if can_block:
				if cam_stationary and SimKin._b(e.get("has_seen_capture"), false) and (e["pos"] as Vector3).distance_squared_to(e.get("capture_pos", e["pos"]) as Vector3) <= 0.16:
					seen = SimKin._b(e.get("seen_at_capture"), false)
					if seen and vis_occ and SimKin.los_blocked_2d_pod(cam_pos.x, cam_pos.z, (e["pos"] as Vector3).x, (e["pos"] as Vector3).z, walls_f32, native_inst):
						seen = false
				else:
					seen = SimKin.is_enemy_seen_pod(edesc, e["pos"], float(e["yaw"]), cam_pos, cam_frustum, walls_f32, native_inst, vis_occ, cam_inv_xf, cam_proj)
			var verdict := evaluate_player_hit_on_target(
				can_block, seen, base_dmg, eeid, ekind,
				float(e["hp"]), SimKin._f(e.get("max_hp"), 1.0), SimKin._i(e.get("phase"), 0)
			)
			if String(verdict["kind"]) == "block":
				if eeid == "arc_sentinel":
					e["attack_hit_swing"] = true
					e["clip"] = "block"
					e["clip_time"] = 0.0
				continue
			var act_id := int(p.get("active_action_id", 0))
			e["last_causal_action_id"] = act_id
			e["last_causal_kind"] = &"slash"
			e["hp"] = float(verdict["new_hp"])
			if bool(verdict["killed"]):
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
				kill_info["last_killed_idx"] = ei


static func _blades_near_swept_pod(pa0: Vector3, pb0: Vector3, pa1: Vector3, pb1: Vector3,
		ea0: Vector3, eb0: Vector3, ea1: Vector3, eb1: Vector3, rad: float) -> bool:
	var r2 := rad * rad
	for k in 3:
		var u := float(k) * 0.5
		var pair := seg_seg_closest(pa0.lerp(pa1, u), pb0.lerp(pb1, u), ea0.lerp(ea1, u), eb0.lerp(eb1, u))
		if (pair[0] as Vector3).distance_squared_to(pair[1] as Vector3) <= r2:
			return true
	return false
