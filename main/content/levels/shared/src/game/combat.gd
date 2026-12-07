extends RefCounted
class_name Combat
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")
## 伤害结算：刀用「真实网格体积」做扫掠判定 ——
##   玩家这一刀 vs 敌人按关节拆出的多个判定件（hit_parts：躯干/头/四肢）；
##   敌人这一刀 vs 玩家机体胶囊。
##
## 事件格式（返回给 main 播特效/抖屏/顿帧）：
##   {kind:"hit"|"block"|"kill", pos, normal, enemy, damage}
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。


const BladeProxyS = preload("res://core/blade_proxy.gd")


static func _seg_hits_aabb_fast(a: Vector3, b: Vector3, pad: float, box: AABB) -> bool:
	var lo := box.position - Vector3(pad, pad, pad)
	var hi := box.end + Vector3(pad, pad, pad)
	var d := b - a
	var tmin := 0.0
	var tmax := 1.0
	for axis in 3:
		var av := a[axis]
		var dv := d[axis]
		if absf(dv) < 1e-8:
			if av < lo[axis] or av > hi[axis]:
				return false
		else:
			var inv := 1.0 / dv
			var t1 := (lo[axis] - av) * inv
			var t2 := (hi[axis] - av) * inv
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return false
	return true


static func _seg_seg_dist_sq(p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3) -> float:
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


static func _blades_near_swept(prev_a: Transform3D, cur_a: Transform3D, span_a: Vector2,
		prev_b: Transform3D, cur_b: Transform3D, span_b: Vector2, max_d: float) -> bool:
	var a00 := prev_a * Vector3(0.0, span_a.x, 0.0)
	var a01 := prev_a * Vector3(0.0, span_a.y, 0.0)
	var a10 := cur_a * Vector3(0.0, span_a.x, 0.0)
	var a11 := cur_a * Vector3(0.0, span_a.y, 0.0)
	var b00 := prev_b * Vector3(0.0, span_b.x, 0.0)
	var b01 := prev_b * Vector3(0.0, span_b.y, 0.0)
	var b10 := cur_b * Vector3(0.0, span_b.x, 0.0)
	var b11 := cur_b * Vector3(0.0, span_b.y, 0.0)
	var tn := TurnNativeBridge.inst()
	if tn != null:
		return bool(tn.blades_near_swept(a00, a01, a10, a11, b00, b01, b10, b11, max_d))
	var max_d2 := max_d * max_d
	if _seg_seg_dist_sq(a10, a11, b10, b11) <= max_d2:
		return true
	if _seg_seg_dist_sq(a00, a01, b00, b01) <= max_d2:
		return true
	if _seg_seg_dist_sq(a00, a01, b10, b11) <= max_d2:
		return true
	if _seg_seg_dist_sq(a10, a11, b00, b01) <= max_d2:
		return true
	return false


## 玩家一次挥砍的结算。每次攻击对同一敌人只生效一次（用 swing_serial 去重）。
static func player_swing(player: PlayerUnit, enemies: Array, cam: GameCam, wall_segs: Array,
		replay, dt: float, observer: Camera3D = null) -> Array:
	var events: Array = []
	var rig = player.rig
	if rig == null or not rig.in_hit_window():
		return events
	var serial: int = player.swing_serial
	var sight := observer if observer != null else (cam.camera if cam != null else null)
	for e in enemies:
		if e == null or not is_instance_valid(e) or not bool(e.get("alive")):
			continue
		var hit_serial: Variant = e.get("last_hit_serial")
		if hit_serial != null and int(hit_serial) == serial:
			continue
		var broad_r: float = e.hit_reach() if e.has_method("hit_reach") else (9.0 + (float(e.mark_radius()) if e.has_method("mark_radius") else 1.65))
		if rig.global_position.distance_squared_to(e.center()) > broad_r * broad_r:
			continue
		var res: Dictionary = Hit.sweep_blade_parts(rig.weapon_prev_xf, rig.weapon_xf, rig.blade_proxy,
			e.hit_parts())
		if not bool(res.get("hit", false)) or not player.blade_terrain.allows_hit(rig, res):
			continue
		e.set("last_hit_serial", serial)
		var point: Vector3 = res.get("point", rig.global_position)
		var normal: Vector3 = res.get("normal", Vector3.UP)
		# —— 视野格挡：只要它在你画面里，这一刀就 100% 被挡
		if e.has_method("blocks_when_seen") and e.blocks_when_seen():
			var seen: bool = sight != null and (e.is_in_view(sight) if e.has_method("is_in_view")
				else Vision.is_visible(sight, e.center(), float(e.mark_radius()) if e.has_method("mark_radius") else 1.65))
			if seen and P.getb("rules.vision_occlusion") and sight != null:
				var ca := Vector2(sight.global_position.x, sight.global_position.z)
				var ec: Vector3 = e.center()
				if Vision.los_blocked_2d(ca, Vector2(ec.x, ec.z), wall_segs):
					seen = false
			if seen:
				if e.has_method("on_seen_block"):
					e.on_seen_block(rig.global_position)
				elif e.has_method("on_attack_blocked"):
					e.on_attack_blocked()
				events.append({"kind": "block", "pos": point, "normal": normal, "enemy": e, "damage": 0.0})
				continue
		var dmg: float = P.getf("attack.%s.damage" % player.last_attack)
		var knock: float = P.getf("attack.%s.knockback" % player.last_attack)
		var travel: Vector3 = res.get("travel", Vector3.ZERO)
		var entry := {}
		if e.has_method("hurt_by_blade"):
			var ehp: Variant = e.get("hp")
			if ehp != null and dmg >= float(ehp):
				var lvl_ref: Variant = e.get("level")
				var use_death_field := lvl_ref is Node and (lvl_ref as Node).get_meta(&"death_field", null) != null
				# blade_samples 只有接入 frame_times 录像的 replay（galleria）才有；
				# 其余关走惯性推算的切入判定，不再白嫖刀帧采样。
				if not use_death_field and replay != null and replay.has_method("blade_samples"):
					entry = Hit.blade_entry(replay.blade_samples(rig, dt), res, rig.blade_proxy)
				if entry.is_empty():
					var cut := travel.normalized()
					var inward := -normal
					entry["force"] = inward if cut.dot(normal) >= 0.0 else cut.lerp(inward, 0.58).normalized()
				res.merge(entry, true)
			e.hurt_by_blade(dmg, normal, knock, travel, res)
		else:
			e.hurt(dmg, normal, knock)
		var event := {"kind": "kill" if not bool(e.get("alive")) else "hit", "pos": point, "normal": normal,
			"enemy": e, "damage": dmg, "contact": res.get("blade_point", point),
			"contact_fraction": res.get("t", 1.0), "travel": travel}
		event.merge(entry, true)
		events.append(event)
	return events


## 敌人一次挥击对玩家的结算
##
## 先判「剑挡剑」：只要两把刀的真几何真的交在一起（且玩家在弹反窗口里），
## 这一刀就被架掉 —— 免伤，但人会被推开。否则才走命中判定。
static func enemy_swing(enemy, player: PlayerUnit, terrain_clear := Callable()) -> Dictionary:
	if enemy == null or not enemy.alive or not player.alive:
		return {"hit": false}
	if enemy.has_method("resolve_attack"):
		return enemy.resolve_attack(player)
	var rig = enemy.rig
	if rig == null or not rig.has_method("in_hit_window") or not rig.in_hit_window():
		return {"hit": false}
	var eid: int = enemy.get_instance_id()
	var serials = player.get("hurt_serials")
	if serials is Dictionary and int(serials.get(eid, -1)) == enemy.swung_serial:
		return {"hit": false}
	elif not (serials is Dictionary) and enemy.swung_serial == player.hurt_serial:
		return {"hit": false}
	if rig.global_position.distance_squared_to(player.rig.global_position) > 10.0 * 10.0:
		return {"hit": false}
	# 只有格挡姿态才判剑挡剑：挥砍/收刀途中碰到刀不能再白嫖挡刀。
	var e_span: Vector2 = rig.blade_span() if rig.has_method("blade_span") else Vector2(0.0, 2.5)
	if P.getb("parry.melee_block") and player.is_guard_up():
		var p_span: Vector2 = player.rig.blade_span()
		if _blades_near_swept(player.rig.weapon_prev_xf, player.rig.weapon_xf, p_span,
				rig.weapon_prev_xf, rig.weapon_xf, e_span, 1.85):
			var _cl0 := Time.get_ticks_usec()
			var clash_slack := 0.18
			var clash: Dictionary = Hit.blade_vs_blade_swept(
				player.rig.weapon_prev_xf, player.rig.weapon_xf, player.rig.blade_proxy,
				rig.weapon_prev_xf, rig.weapon_xf, rig.blade_proxy, clash_slack,
				p_span, e_span, 3, 4, -1)
			if player.get("parry_stats") is Dictionary:
				player.parry_stats["ms_clash"] = maxf(
					float(player.parry_stats.get("ms_clash", 0.0)),
					(Time.get_ticks_usec() - _cl0) / 1000.0)
			if bool(clash.get("hit", false)) and _blade_path_is_clear(rig, clash, terrain_clear):
				if serials is Dictionary:
					serials[eid] = enemy.swung_serial
				player.hurt_serial = enemy.swung_serial
				var push: Vector3 = player.rig.global_position - rig.global_position
				push.y = 0.0
				if push.length_squared() < 0.01:
					push = -rig.global_transform.basis.z
				push = push.normalized()
				player.on_block(push, P.getf("parry.block_knockback"))
				if enemy.has_method("on_attack_parried"):
					enemy.on_attack_parried(clash.get("normal", Vector3.UP))
				return {"hit": false, "parried": true, "melee": true,
					"pos": clash.get("point", Vector3.ZERO),
					"normal": clash.get("normal", Vector3.UP),
					"push": push}
	# 受击判定粗筛：敌刀扫掠脊线远离玩家躯干包络时跳过全量 GJK。
	var p_base: Vector3 = player.rig.global_position
	var p_top: Vector3 = p_base + Vector3(0.0, 3.8, 0.0)
	var e_p0: Vector3 = (rig.weapon_prev_xf as Transform3D) * Vector3(0.0, e_span.x, 0.0)
	var e_p1: Vector3 = (rig.weapon_prev_xf as Transform3D) * Vector3(0.0, e_span.y, 0.0)
	var e_c0: Vector3 = (rig.weapon_xf as Transform3D) * Vector3(0.0, e_span.x, 0.0)
	var e_c1: Vector3 = (rig.weapon_xf as Transform3D) * Vector3(0.0, e_span.y, 0.0)
	if _seg_seg_dist_sq(e_c0, e_c1, p_base, p_top) > 2.6 * 2.6 \
			and _seg_seg_dist_sq(e_p0, e_p1, p_base, p_top) > 2.6 * 2.6:
		return {"hit": false}
	# 受击判定走机体原件分段（骨盆/胸/头/肩/四肢），不再用单颗大胶囊：
	# 高过头顶的横斩不会蹭到空气判定，贴腿扫过来的刀也打得到。
	var res: Dictionary = Hit.sweep_blade_parts(rig.weapon_prev_xf, rig.weapon_xf, rig.blade_proxy,
			TurnNativeBridge.get_hit_parts_entry(player.rig)["parts"])
	if not bool(res.get("hit", false)) or not _blade_path_is_clear(rig, res, terrain_clear):
		return {"hit": false}
	if serials is Dictionary:
		serials[eid] = enemy.swung_serial
	player.hurt_serial = enemy.swung_serial
	var dmg: float = float(enemy.damage)
	var unit_name: String = String(enemy.get("display_name")) if enemy.get("display_name") != null else "敌方单位"
	var unit_weapon: String = String(enemy.get("weapon_name")) if enemy.get("weapon_name") != null else ""
	var kill_text := "死于 " + unit_name if unit_weapon == "" else "死于 " + unit_name + " 的" + unit_weapon
	player.hurt(dmg, res.get("normal", Vector3.UP), kill_text)
	return {"hit": true, "pos": res.get("point", Vector3.ZERO),
		"normal": res.get("normal", Vector3.UP)}


static func _blade_path_is_clear(rig, contact: Dictionary, clear: Callable) -> bool:
	if not clear.is_valid():
		return true
	var at: float = contact.get("t", 1.0)
	var hilt: Vector3 = rig.weapon_prev_xf.origin.lerp(rig.weapon_xf.origin, at)
	return clear.call(hilt, contact.get("blade_point", contact["point"])) and clear.call(hilt, contact["point"])


static func _seg_hits_proxy_fast(prev: Vector3, pos: Vector3, xf: Transform3D,
		inv_xf: Transform3D, proxy: BladeProxy, radius: float, pad_local: float) -> bool:
	var la := inv_xf * prev
	var lb := inv_xf * pos
	for piece: Dictionary in proxy.pieces:
		if not _seg_hits_aabb_fast(la, lb, pad_local, piece["aabb"]):
			continue
		var res := BladeProxyS._dist_seg_piece(prev, pos, xf, piece)
		if float(res["d"]) < radius:
			return true
	return false


## 飞行物这一帧从 prev 走到 pos，是否被刀身挡住（线段 vs 真实凸体代理，带整体局部 AABB 粗筛与首命中早退）
static func blade_blocks(rig, prev: Vector3, pos: Vector3, radius: float) -> bool:
	if rig == null:
		return false
	var proxy: BladeProxy = rig.blade_proxy
	if proxy == null or proxy.pieces.is_empty():
		return false
	var cur_xf: Transform3D = rig.weapon_xf
	var union_box := proxy.union_aabb()
	var eff_r := radius + 0.06
	var inv_cur := cur_xf.affine_inverse()
	var sc_v := cur_xf.basis.get_scale()
	var sc := maxf(minf(sc_v.x, minf(sc_v.y, sc_v.z)), 0.001)
	var pad_local := maxf(eff_r + 0.06, (eff_r + 0.06) / sc) + 0.04
	var has_prev: bool = rig.get("weapon_prev_xf") is Transform3D \
		and not rig.weapon_prev_xf.is_equal_approx(Transform3D.IDENTITY)
	if not has_prev or rig.weapon_prev_xf.is_equal_approx(cur_xf) \
			or rig.weapon_prev_xf.origin.distance_squared_to(cur_xf.origin) > 64.0:
		var la0 := inv_cur * prev
		var lb0 := inv_cur * pos
		if not _seg_hits_aabb_fast(la0, lb0, pad_local, union_box):
			return false
		return _seg_hits_proxy_fast(prev, pos, cur_xf, inv_cur, proxy, radius, pad_local)
	var prev_xf: Transform3D = rig.weapon_prev_xf
	# 阶段 1：prev_xf → cur_xf 相对局部扫掠段先过整体 AABB；命中时逐段早退（首命中立即返回）
	var la := prev_xf.affine_inverse() * prev
	var lb := inv_cur * pos
	if _seg_hits_aabb_fast(la, lb, pad_local, union_box):
		var piece_pad := eff_r + 0.02
		for piece: Dictionary in proxy.pieces:
			if not _seg_hits_aabb_fast(la, lb, piece_pad, piece["aabb"]):
				continue
			var r1 := BladeProxyS._dist_seg_piece(la, lb, Transform3D.IDENTITY, piece)
			if eff_r - float(r1["d"]) > 0.0:
				return true
	# 阶段 2 & 3：高角速度旋转子采样兜底（先做整体局部 AABB 快筛，绝大多数近掠直接 O(1) 跳过）
	var mid_xf := BladeProxyS._lerp_xf(prev_xf, cur_xf, 0.5)
	var inv_mid := mid_xf.affine_inverse()
	var mid_p := (prev + pos) * 0.5
	if _seg_hits_aabb_fast(inv_mid * prev, inv_mid * mid_p, pad_local, union_box):
		if _seg_hits_proxy_fast(prev, mid_p, mid_xf, inv_mid, proxy, eff_r, pad_local):
			return true
	if _seg_hits_aabb_fast(inv_cur * mid_p, lb, pad_local, union_box):
		if _seg_hits_proxy_fast(mid_p, pos, cur_xf, inv_cur, proxy, eff_r, pad_local):
			return true
	return false


## 刀在「举刀姿态」下是否碰到某个点
static func blade_contacts_point(rig, p: Vector3, radius: float) -> bool:
	if rig == null:
		return false
	var res: Dictionary = Hit.blade_vs_sphere(rig.weapon_xf, rig.blade_proxy, p, radius)
	return bool(res.get("hit", false))
