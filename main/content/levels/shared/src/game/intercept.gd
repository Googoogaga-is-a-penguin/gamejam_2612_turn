extends RefCounted
class_name Intercept
const TurnNativeBridge = preload("res://core/turn_native_bridge.gd")

const ActiveParry = preload("res://core/active_parry.gd")
const MAX_PLANB_STEPS := 32
## 兵器拦截规划：读威胁的轨迹 → 决定「刀该压住哪个点、刀轴朝哪」。
##
## 两类威胁共用一套输出（全部世界坐标）：
##   point  = 刀身要压住的落点（在机体胶囊之外，也就是敌人还没打到你身上）
##   axis   = 刀轴方向（横在威胁的来路上）
##   normal = 威胁来的方向（刀面朝它）
##   eta    = 还有多久到（秒）
##
## 近战：敌人这一刀的姿势是闭式动画，能直接解出未来任意时刻刀在哪
##       （mech_rig.predict_weapon_xf），所以是「读招」，不是猜。
## 远程：箭/刀气是直线飞行，用速度外推即可。
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

## 拦截落点尽量落在刀身的这个比例处（0 = 护手，1 = 刀尖），够不着时沿刀轴滑动
const COVER := 0.62


static func _player_velocity(player) -> Vector3:
	if player == null or not is_instance_valid(player):
		return Vector3.ZERO
	if player.has_method("current_velocity"):
		var cv: Variant = player.current_velocity()
		if cv is Vector3:
			return cv as Vector3
	var zg: Variant = player.get("zero_g_mode")
	if zg is bool and zg and player.get("zero_g_velocity") is Vector3:
		return player.get("zero_g_velocity") as Vector3
	var mv: Variant = player.get("measured_velocity")
	return mv as Vector3 if mv is Vector3 else Vector3.ZERO


static func _enemy_host_velocity(enemy) -> Vector3:
	if enemy == null or not is_instance_valid(enemy):
		return Vector3.ZERO
	if enemy.get("zero_g_mode") == true:
		var zv = enemy.get("zero_g_vel")
		if zv is Vector3:
			return zv as Vector3
	var bs: Variant = enemy.get("_blink_state")
	if bs is String and String(bs) == "slash":
		var hv = enemy.get("_blink_hover_vel")
		if hv is Vector3:
			return hv as Vector3
	var car: Variant = null
	if enemy.has_meta(&"deck"):
		car = enemy.get_meta(&"deck")
	elif enemy.has_meta(&"host_car"):
		car = enemy.get_meta(&"host_car")
	if car != null and is_instance_valid(car):
		var wv = car.get("world_velocity")
		if wv is Vector3:
			return wv as Vector3
		var v2 = car.get("vel")
		if v2 is Vector3:
			return v2 as Vector3
	return Vector3.ZERO


## 近战：这一刀什么时候会碰到我、碰到哪 → 拦截点/刀轴
static func melee_threat(player, enemy, margin: float) -> Dictionary:
	if player == null or enemy == null or not player.alive or not enemy.alive:
		return {"ok": false}
	if enemy.has_method("sync_deck_frame"):
		enemy.sync_deck_frame()
	if enemy.has_method("melee_threat"):
		return enemy.melee_threat(player, margin)
	# An encounter adapter can supply the weapon trajectory for a custom rig.
	var rig = enemy if enemy.has_method("predict_weapon_xf") else enemy.rig
	var prig = player.rig
	if rig == null or prig == null or not rig.has_method("predict_weapon_xf") or not rig.is_attacking:
		return {"ok": false}
	if rig.blade_proxy == null or rig.blade_proxy.pieces.is_empty():
		return {"ok": false}
	var t_now: float = rig.attack_elapsed
	var t_end: float = rig.attack_hit_to
	if t_now > t_end:
		return {"ok": false}
	# Multi-cilindro del jugador: el arco de amenaza se evalúa contra cada
	# pieza real (requirement #2), no contra una sola capsulota.
	var v_p_raw := _player_velocity(player)
	# 车顶/零重力战斗参考系：扣除敌方运动速度，得到玩家相对敌方预测系的真实相对速度
	var v_e: Vector3 = _enemy_host_velocity(enemy)
	var is_zg_enemy: bool = enemy.get("zero_g_mode") == true
	var v_p := v_p_raw - v_e
	var hp_entry: Dictionary = TurnNativeBridge.get_hit_parts_entry(player.rig) if player.rig != null else {"parts": [], "f32": PackedFloat32Array()}
	var parts: Array = hp_entry["parts"]
	# 在剩余判定窗口里往前扫：刀最早什么时候进到「身上 + margin」以内
	var e0: float = maxf(t_now, rig.attack_hit_from)
	var n := 16
	var lo := -1.0
	var hi := -1.0
	var prev := e0
	var det: bool = player.get("det_mode") == true
	var dl := 0 if det else (Time.get_ticks_usec() + 3000)
	var pr_hit := margin + 0.6
	for i in n + 1:
		if not det and Time.get_ticks_usec() > dl:
			break
		var e: float = lerpf(e0, t_end, float(i) / float(n))
		var dt_s := maxf(e - t_now, 0.0)
		var shift := (v_p_raw * dt_s - v_e * minf(dt_s, maxf(rig.attack_hit_from - t_now, 0.0))) if is_zg_enemy else (v_p * dt_s)
		var near: Dictionary = nearest_on_blade(rig.predict_weapon_xf(e), rig, parts, pr_hit, shift)
		if float(near["gap"]) <= margin:
			lo = prev
			hi = e
			break
		prev = e
	if lo < 0.0:
		return {"ok": false}          # 这一刀根本够不到我 → 不用架
	# 二分细化「第一次进入 margin」的时刻：落点才不会在帧间跳来跳去
	for i in 4:
		if not det and Time.get_ticks_usec() > dl:
			break
		var mid: float = (lo + hi) * 0.5
		var shift_m := v_p * maxf(mid - t_now, 0.0)
		var nm: Dictionary = nearest_on_blade(rig.predict_weapon_xf(mid), rig, parts, pr_hit, shift_m)
		if float(nm["gap"]) <= margin:
			hi = mid
		else:
			lo = mid
	var e_hit := hi
	var e_meet := e_hit
	var lead_gap: float = clampf(0.85 + 0.30 * rig.weapon_scale, margin + 0.12, 1.8)
	if lead_gap > margin + 0.02:
		var lo2 := e0
		var pr_lead := lead_gap + 0.6
		for i2 in n + 1:
			if not det and Time.get_ticks_usec() > dl:
				break
			var e2: float = lerpf(e0, e_hit, float(i2) / float(n))
			var shift2 := v_p * maxf(e2 - t_now, 0.0)
			var nm2: Dictionary = nearest_on_blade(rig.predict_weapon_xf(e2), rig, parts, pr_lead, shift2)
			if float(nm2["gap"]) <= lead_gap:
				var l2 := lo2
				var h2 := e2
				for k in 4:
					if not det and Time.get_ticks_usec() > dl:
						break
					var m2: float = (l2 + h2) * 0.5
					var shift_m2 := v_p * maxf(m2 - t_now, 0.0)
					var n3: Dictionary = nearest_on_blade(rig.predict_weapon_xf(m2), rig, parts, pr_lead, shift_m2)
					if float(n3["gap"]) <= lead_gap:
						h2 = m2
					else:
						l2 = m2
				e_meet = h2
				break
			lo2 = e2
	var shift_meet := v_p * maxf(e_meet - t_now, 0.0)
	var near: Dictionary = nearest_on_blade(rig.predict_weapon_xf(e_meet), rig, parts, 1e9, shift_meet)
	var blade_pt: Vector3 = (near["blade_pt"] as Vector3) - shift_meet
	var body_pt: Vector3 = (near["body_pt"] as Vector3) - shift_meet
	var y: float = near["y"]
	var out_dir: Vector3 = blade_pt - body_pt
	# 上段劈 / 下段扫的来向主要在竖直方向：压太多会把落点摊到侧面，
	# 刀架在头旁边、劈下来的刀从头顶过去 —— 看起来举刀了却没挡住。
	out_dir.y *= 0.85
	if out_dir.length_squared() < 0.0001:
		out_dir = blade_pt - (prig.global_position + Vector3(0, 2.2, 0))
	if out_dir.length_squared() < 0.0001:
		out_dir = -prig.global_transform.basis.z
	out_dir = out_dir.normalized()
	# 落点必须压住敌刀本身：从「敌刀接触点」往「离我方向」退一点，
	# 而不是从我方表面往外让 —— 后者在敌刀间隙(gap)>0 时把刀架在敌刀后面，
	# 会出现「刀举上去了、也在路径上，但没挡住」的漏判。
	var rr: float = 0.24 * rig.weapon_scale + 0.14
	var ip: Vector3 = blade_pt - out_dir * clampf(rr, 0.05, margin)
	# 那一刻敌人的刀轴与运动方向 → 刀轴尽量与敌刀轴垂直（b × out_dir）
	var step := maxf(rig.last_dt, 1.0 / 120.0)
	var e_xf: Transform3D = rig.predict_weapon_xf(e_meet)
	var b_axis: Vector3 = (e_xf.basis * Vector3(0, 1, 0)).normalized()
	var perp_axis: Vector3 = b_axis.cross(out_dir)
	if perp_axis.length_squared() >= 0.05:
		return {"ok": true, "point": ip, "axis": perp_axis.normalized(), "normal": out_dir,
			"eta": maxf(e_meet - t_now, 0.0), "kind": "melee", "enemy": enemy, "b_axis": b_axis}
	var p0: Vector3 = e_xf * Vector3(0.0, y, 0.0)
	var p1: Vector3 = rig.predict_weapon_xf(e_meet + step) * Vector3(0.0, y, 0.0)
	return _finish(ip, p1 - p0, out_dir, e_meet - t_now, "melee", enemy)


## 远程：飞行物下一步会飞到哪 → 拦截点/刀轴（计入玩家 3D 速度）
static func projectile_threat(player, it: Dictionary, reach: float, blade_speed: float,
		arc_deg := 160.0, max_lead := 0.95) -> Dictionary:
	if player == null or not player.alive:
		return {"ok": false}
	var pos: Vector3 = it["pos"]
	var pfx: Variant = player.get("step_blade_frame_xf")
	if pfx is Transform3D and not (pfx as Transform3D).is_equal_approx(Transform3D.IDENTITY):
		pos = (pfx as Transform3D) * pos
	var vel: Vector3 = it["vel"]
	var v_p := _player_velocity(player)
	var v_rel: Vector3 = vel - v_p
	var sp_rel := v_rel.length()
	if sp_rel < 0.2:
		return {"ok": false}
	var body_up := Vector3.UP
	if player.rig != null:
		var bu: Vector3 = player.rig.global_basis.y
		if bu.length_squared() > 0.001:
			body_up = bu.normalized()
	var chest: Vector3 = player.rig.global_position + body_up * 2.15
	var r0 := pos - chest
	var dist := r0.length()
	if dist < 0.2 or dist > maxf(reach, sp_rel * maxf(max_lead + 0.10, 0.95)):
		return {"ok": false}
	var vdir := v_rel / sp_rel
	var closing := -vdir.dot(r0.normalized())
	var min_closing := cos(deg_to_rad(clampf(arc_deg, 30.0, 360.0)) * 0.5)
	if closing <= 0.0 or (dist > 3.5 and closing < min_closing):
		return {"ok": false}
	var t_cpa := clampf(-r0.dot(v_rel) / (sp_rel * sp_rel), 0.0, 2.0)
	var miss_cpa := (r0 + v_rel * t_cpa).length()
	if miss_cpa > 3.2:
		return {"ok": false}
	var d_target := clampf(dist - 0.5, 1.15, minf(reach, 1.55))
	var bq := r0.dot(vdir)
	var cq := dist * dist - d_target * d_target
	var disc := bq * bq - cq
	var s := 0.0
	if dist <= d_target:
		s = t_cpa * sp_rel
	elif disc >= 0.0:
		s = maxf(-bq - sqrt(disc), 0.0)
	else:
		s = maxf(-bq, 0.0)
	var t_hit := s / sp_rel
	# 关键：plan_blade_intercept 立刻把 point 转成当前躯干局部坐标，而击中时玩家移动了 v_p * t_hit，
	# 所以传入的目标点必须是 chest + r0 + v_rel * t_hit（等价于 pos + v_rel * t_hit）。
	var ip := pos + v_rel * t_hit
	var od := ip - chest
	if od.length() > reach:
		od = od.normalized() * reach
		ip = chest + od
		t_hit = maxf((ip - pos).dot(vdir) / sp_rel, 0.0)
	var out_dir: Vector3 = od.normalized() if od.length_squared() > 0.0001 else r0.normalized()
	var res := _finish(ip, v_rel, out_dir, t_hit, "shot", null, body_up)
	res["shot_id"] = int(it.get("id", 0))
	res["ray_pos"] = pos
	res["ray_vel"] = v_rel
	res["chest"] = chest
	res["body_up"] = body_up
	return res


## 机体多段胶囊（parts: [{a,b,r,...}]）离敌人刀身最近的那一对点（凸体代理版）
## Blade geometry goes through BladeProxy; the defender body is the
## multi-cylinder set from hit_parts() — never a single fat capsule.
static func nearest_on_blade(xf: Transform3D, rig, parts: Array, prune := 1e9, shift := Vector3.ZERO) -> Dictionary:
	var best := {"gap": 1e9, "blade_pt": xf.origin, "body_pt": xf.origin, "y": 1.2}
	var proxy: BladeProxy = rig.blade_proxy
	if proxy == null or proxy.pieces.is_empty():
		return best
	var espan: Vector2 = rig.blade_span() if rig.has_method("blade_span") else proxy.span
	var y_lo: float = maxf(espan.x, 0.2)
	var y_hi: float = maxf(espan.y, y_lo + 0.1)
	var s0: Vector3 = xf * Vector3(0.0, y_lo, 0.0)
	var s1: Vector3 = xf * Vector3(0.0, y_hi, 0.0)
	var ws: Variant = rig.get("weapon_scale")
	var blade_r := 0.24 * (float(ws) if ws != null else 1.0)
	var tn := TurnNativeBridge.inst()
	if tn != null and prune < 1e8 and not parts.is_empty():
		var pf32 := TurnNativeBridge.pack_parts_f32(parts)
		var r4: Vector4 = tn.nearest_on_seg_parts(s0 - shift, s1 - shift, pf32)
		if r4.w - blade_r > prune:
			return {"gap": r4.w - blade_r, "blade_pt": Vector3(r4.x, r4.y, r4.z) + shift, "body_pt": xf.origin, "y": y_lo}
	var best_gap := 1e9
	var best_bp := xf.origin
	var best_q := xf.origin
	var best_pr := 0.0
	var s10 := s1 - s0
	var a := s10.dot(s10)
	var s10_len := maxf(sqrt(a), 1e-4)
	for part: Dictionary in parts:
		var pa: Vector3 = (part["a"] as Vector3) + shift
		var pb: Vector3 = (part["b"] as Vector3) + shift
		var pr: float = float(part["r"])
		var d2 := pb - pa
		var r := s0 - pa
		var e := d2.dot(d2)
		var f := d2.dot(r)
		var sv := 0.0
		var tv := 0.0
		if a <= 1e-6 and e <= 1e-6:
			pass
		elif a <= 1e-6:
			tv = clampf(f / e, 0.0, 1.0)
		else:
			var c := s10.dot(r)
			if e <= 1e-6:
				sv = clampf(-c / a, 0.0, 1.0)
			else:
				var b := s10.dot(d2)
				var denom := a * e - b * b
				if denom > 1e-6:
					sv = clampf((b * f - c * e) / denom, 0.0, 1.0)
				tv = (b * sv + f) / e
				if tv < 0.0:
					tv = 0.0
					sv = clampf(-c / a, 0.0, 1.0)
				elif tv > 1.0:
					tv = 1.0
					sv = clampf((b - c) / a, 0.0, 1.0)
		var bp := s0 + s10 * sv
		var q := pa + d2 * tv
		var gap := bp.distance_to(q) - pr - blade_r
		if gap < best_gap:
			best_gap = gap
			best_bp = bp
			best_q = q
			best_pr = pr
	if best_gap >= 1e8:
		return best
	var dir := best_bp - best_q
	var surf := best_q + (dir.normalized() * best_pr if dir.length_squared() > 0.0001 else Vector3.ZERO)
	var y_val := lerpf(y_lo, y_hi, clampf((best_bp - s0).length() / s10_len, 0.0, 1.0))
	return {"gap": best_gap, "blade_pt": best_bp, "body_pt": surf, "y": y_val}



## 收尾：由威胁的运动方向 + 来向决定刀轴与刀面
static func _finish(point: Vector3, motion: Vector3, out_dir: Vector3, eta: float,
		kind: String, enemy, up_ref := Vector3.UP) -> Dictionary:
	var axis: Vector3 = motion.cross(out_dir)
	if axis.length_squared() < 0.05:
		# 直刺/刀气正对着来：刀轴横向展开即可（垂直威胁来向）
		axis = out_dir.cross(up_ref)
		if axis.length_squared() < 0.05:
			axis = out_dir.cross(Vector3.RIGHT)
		if axis.length_squared() < 0.05:
			axis = Vector3.RIGHT
	return {"ok": true, "point": point, "axis": axis.normalized(), "normal": out_dir.normalized(),
		"eta": maxf(eta, 0.0), "kind": kind, "enemy": enemy}
