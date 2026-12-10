extends RefCounted
## 双向防重叠工具：玩家与敌人在地面/跳台/零重力下均按身体半径与高度互不穿模，
## 且所有存活激活态敌人（同种与异种、地面/斜坡/移动车甲板/零重力）之间统一多体防穿模分离。

const PLAYER_RADIUS := 0.78
const PLAYER_HEIGHT := 3.74


static func vertical_overlaps(pos_a: Vector3, h_a: float, pos_b: Vector3, h_b: float, slack := 0.05) -> bool:
	return pos_a.y < pos_b.y + h_b - slack and pos_b.y < pos_a.y + h_a - slack


## 检查实机敌人是否处于预生成隐藏/池化休眠/跨车闪烁虚化状态（兼容问题 8 进关前预生成隐藏失活机制）。
static func is_live_enemy_dormant(e: Object) -> bool:
	if e == null or not is_instance_valid(e):
		return true
	if e is Node and (e as Node).process_mode == Node.PROCESS_MODE_DISABLED:
		return true
	if e.get("_dormant") == true or e.get("_prespawn_dormant") == true:
		return true
	if e.has_meta(&"prespawn_dormant") and bool(e.get_meta(&"prespawn_dormant")):
		return true
	if e.has_meta(&"dormant") and bool(e.get_meta(&"dormant")):
		return true
	if e.has_method("is_dormant") and bool(e.call("is_dormant")):
		return true
	var bstate: Variant = e.get("_blink_state")
	if bstate != null and String(bstate) != "idle":
		return true
	if e is Node3D and not (e as Node3D).visible:
		# rooftop_level.gd 对视野外但仍在追击的激活敌人做渲染视锥剔除时会设 _frustum_culled=true；
		# 除该渲染剔除外，一切 visible==false 的敌人均为隐藏/预生成休眠态，必须跳过碰撞！
		if not bool((e as Node3D).get_meta(&"_frustum_culled", false)):
			return true
	return false


static func _default_radius_for(kind: String, enemy_id: String) -> float:
	if enemy_id == "wheel_sentry" or kind == "archer":
		return 1.10
	if enemy_id == "arc_sentinel" or kind == "mob":
		return 0.96
	if enemy_id == "mech_duelist" or kind == "duelist":
		return 0.78 * 1.36
	if enemy_id == "shard_phantom" or kind == "phase":
		return 0.72
	if enemy_id == "phase_boss":
		return 2.35
	if enemy_id == "leviathan":
		return 4.113
	return 0.0


## 提取实机激活敌人的统一碰撞体描述；死亡、休眠、能量枢纽或虚化态返回 active=false。
static func live_enemy_collision_shape(e: Object) -> Dictionary:
	if is_live_enemy_dormant(e):
		return {"active": false}
	if not bool(e.get("alive")):
		return {"active": false}
	var kind := String(e.get("kind")) if e.get("kind") != null else ""
	var eid := String(e.get("enemy_id")) if e.get("enemy_id") != null else ""
	if kind == "hub" or eid == "energy_hub":
		return {"active": false}
	var r := float(e.call("body_radius")) if e.has_method("body_radius") else _default_radius_for(kind, eid)
	if r <= 0.001 or not is_finite(r):
		return {"active": false}
	var h := float(e.call("body_height")) if e.has_method("body_height") else 3.2
	if h <= 0.001 or not is_finite(h):
		h = 3.2
	var pos := Vector3.ZERO
	if e.has_method("ground_position"):
		pos = e.call("ground_position") as Vector3
	else:
		var rig_v: Variant = e.get("rig")
		if rig_v is Node3D and is_instance_valid(rig_v):
			pos = (rig_v as Node3D).global_position
		elif e is Node3D:
			pos = (e as Node3D).global_position
	var ctr := (e.call("center") as Vector3) if e.has_method("center") else (pos + Vector3.UP * (h * 0.5))
	var immovable := (kind == "boss" or eid in ["leviathan", "phase_boss"])
	if not immovable and (kind == "archer" or eid == "wheel_sentry"):
		var ph_v: Variant = e.get("phase")
		if ph_v != null and (int(ph_v) == 3 or int(ph_v) == 4):
			immovable = true
	var car: Object = null
	if e.has_meta(&"deck"):
		var dc: Variant = e.get_meta(&"deck")
		if dc is Object and is_instance_valid(dc):
			car = dc
	elif e.has_meta(&"host_car"):
		var hc: Variant = e.get_meta(&"host_car")
		if hc is Object and is_instance_valid(hc):
			car = hc
	var slot_v: Variant = e.get("slot_idx")
	return {
		"active": true,
		"unit": e,
		"id": e.get_instance_id(),
		"slot_idx": int(slot_v) if slot_v != null else -1,
		"kind": kind,
		"enemy_id": eid if not eid.is_empty() else kind,
		"pos": pos,
		"center": ctr,
		"r": r,
		"h": h,
		"immovable": immovable,
		"car": car,
	}


## 提取 POD 仿真敌人的统一碰撞体描述（供 SimEnemyCore 与 DetSimWorld 使用）。
static func pod_enemy_collision_shape(o: Dictionary, edesc: Object = null) -> Dictionary:
	if not bool(o.get("alive", false)):
		return {"active": false}
	if bool(o.get("dormant", false)) or bool(o.get("prespawn_dormant", false)):
		return {"active": false}
	var kind := String(o.get("kind", edesc.get("kind") if edesc != null and edesc.get("kind") != null else ""))
	var eid := String(o.get("enemy_id", edesc.get("enemy_id") if edesc != null and edesc.get("enemy_id") != null else ""))
	if kind == "hub" or eid == "energy_hub":
		return {"active": false}
	if kind == "phase" or eid == "shard_phantom":
		if bool(o.get("has_target", false)) or not bool(o.get("phase_visible", true)):
			return {"active": false}
	if eid == "phase_boss" and int(o.get("phase_stage", 0)) == 2:
		return {"active": false}
	var def_r := float(edesc.get("body_radius")) if (edesc != null and edesc.get("body_radius") != null and float(edesc.get("body_radius")) > 0.0) else _default_radius_for(kind, eid)
	var r := float(o.get("body_radius", def_r))
	if r <= 0.001 or not is_finite(r):
		return {"active": false}
	var def_h := float(edesc.get("body_height")) if (edesc != null and edesc.get("body_height") != null and float(edesc.get("body_height")) > 0.0) else 3.4
	var h := float(o.get("body_height", def_h))
	var pos: Vector3 = o.get("pos", Vector3.ZERO) as Vector3
	var def_coff: Vector3 = (edesc.get("vision_center_local") as Vector3) if (edesc != null and edesc.get("vision_center_local") is Vector3) else (Vector3.UP * (h * 0.5))
	var coff: Vector3 = (o.get("center_offset") as Vector3) if (o.get("center_offset") is Vector3) else def_coff
	var immovable := (kind == "boss" or eid in ["leviathan", "phase_boss"])
	if not immovable and (kind == "archer" or eid == "wheel_sentry"):
		var ph := int(o.get("phase", 0))
		if ph == 3 or ph == 4:
			immovable = true
	return {
		"active": true,
		"id": int(o.get("id", 0)),
		"slot_idx": int(o.get("slot_idx", -1)),
		"kind": kind,
		"enemy_id": eid if not eid.is_empty() else kind,
		"pos": pos,
		"center": pos + coff,
		"center_off": coff,
		"r": r,
		"h": h,
		"immovable": immovable,
		"stand_car_id": int(o.get("stand_car_id", 0)),
	}


static func pack_live_enemy_peer_dict(other: Object) -> Dictionary:
	var sh := live_enemy_collision_shape(other)
	if not bool(sh.get("active", false)):
		return {}
	var car_obj: Object = sh.get("car")
	return {
		"id": int(sh["id"]),
		"slot_idx": int(sh["slot_idx"]),
		"kind": String(sh["kind"]),
		"enemy_id": String(sh["enemy_id"]),
		"alive": true,
		"dormant": false,
		"pos": sh["pos"] as Vector3,
		"center_offset": (sh["center"] as Vector3) - (sh["pos"] as Vector3),
		"vel": (other.call("current_velocity") as Vector3) if other.has_method("current_velocity") else Vector3.ZERO,
		"body_radius": float(sh["r"]),
		"body_height": float(sh["h"]),
		"immovable": bool(sh["immovable"]),
		"stand_car_id": car_obj.get_instance_id() if car_obj != null else 0,
		"has_target": other.get("_has_target") == true,
		"phase_visible": true,
		"target_pos": (other.get("_target_pos") as Vector3) if (other.get("_target_pos") is Vector3) else (sh["pos"] as Vector3),
	}


static func _tie_break_dir_xz(id_a: int, slot_a: int, id_b: int, slot_b: int) -> Vector3:
	var key_a := slot_a if (slot_a >= 0 and slot_b >= 0 and slot_a != slot_b) else id_a
	var key_b := slot_b if (slot_a >= 0 and slot_b >= 0 and slot_a != slot_b) else id_b
	var sign_v := 1.0 if key_a >= key_b else -1.0
	var h := int(abs(key_a * 1103515245 + key_b * 12345)) & 0x7fffffff
	var ang := float(h % 360) * (TAU / 360.0)
	var d := Vector3(cos(ang), 0.0, sin(ang)) * sign_v
	return d.normalized() if d.length_squared() > 1e-6 else Vector3(sign_v, 0.0, 0.0)


static func _tie_break_dir_3d(id_a: int, slot_a: int, id_b: int, slot_b: int) -> Vector3:
	var xz := _tie_break_dir_xz(id_a, slot_a, id_b, slot_b)
	return Vector3(xz.x, 0.18, xz.z).normalized()


## 地面敌人在单步位移中对所有其他存活激活敌人的连续滑移与退让约束。
static func constrain_enemy_from_peers_xz(self_id: int, self_slot: int, start: Vector3, goal: Vector3,
		self_r: float, self_h: float, peers: Array, ground_move := Callable(),
		self_car_id: int = 0, max_push := 0.48) -> Vector3:
	if self_r <= 0.0 or peers.is_empty():
		return goal
	var safe := goal
	for o_v in peers:
		if not (o_v is Dictionary):
			continue
		var o := o_v as Dictionary
		var sh := pod_enemy_collision_shape(o)
		if not bool(sh.get("active", false)):
			continue
		var oid := int(sh["id"])
		var oslot := int(sh["slot_idx"])
		if (self_id != 0 and oid == self_id) or (self_id == 0 and self_slot >= 0 and oslot == self_slot):
			continue
		var o_car_id := int(sh.get("stand_car_id", 0))
		if (self_car_id != 0 or o_car_id != 0) and self_car_id != o_car_id:
			continue
		var op: Vector3 = sh["pos"]
		var oh := float(sh["h"])
		if not vertical_overlaps(safe, self_h, op, oh) and not vertical_overlaps(start, self_h, op, oh):
			continue
		var min_d := self_r + float(sh["r"])
		var start_off := Vector3(start.x - op.x, 0.0, start.z - op.z)
		var next_safe := safe
		if start_off.length() < min_d - 0.03:
			var cur_off := Vector3(safe.x - op.x, 0.0, safe.z - op.z)
			var cur_d := cur_off.length()
			if cur_d < min_d:
				var dir := cur_off / cur_d if cur_d > 1e-4 else _tie_break_dir_xz(self_id, self_slot, oid, oslot)
				var push := minf(min_d - cur_d, max_push)
				next_safe = Vector3(safe.x + dir.x * push, safe.y, safe.z + dir.z * push)
		else:
			next_safe = slide_around_xz(start, safe, op, min_d)
		if not next_safe.is_equal_approx(safe):
			if ground_move.is_valid():
				var moved_v: Variant = ground_move.call(start, next_safe)
				if moved_v is Vector3 and (moved_v as Vector3).is_finite():
					safe = moved_v as Vector3
				else:
					safe = next_safe
			else:
				safe = next_safe
	return safe


## 零重力敌人在单步位移中对所有其他存活激活敌人的三维球面滑移与法向速度消除。
static func constrain_enemy_from_peers_3d(self_id: int, self_slot: int, prev_center: Vector3,
		goal_center: Vector3, vel: Vector3, self_r: float, peers: Array) -> Dictionary:
	if self_r <= 0.0 or peers.is_empty():
		return {"center": goal_center, "vel": vel}
	var safe_c := goal_center
	var out_vel := vel
	for o_v in peers:
		if not (o_v is Dictionary):
			continue
		var o := o_v as Dictionary
		var sh := pod_enemy_collision_shape(o)
		if not bool(sh.get("active", false)):
			continue
		var oid := int(sh["id"])
		var oslot := int(sh["slot_idx"])
		if (self_id != 0 and oid == self_id) or (self_id == 0 and self_slot >= 0 and oslot == self_slot):
			continue
		var oc: Vector3 = sh["center"]
		var min_d := self_r + float(sh["r"])
		var start_off := prev_center - oc
		var next_c := safe_c
		if start_off.length() < min_d - 0.03:
			var cur_off := safe_c - oc
			var cur_d := cur_off.length()
			if cur_d < min_d:
				var dir := cur_off / cur_d if cur_d > 1e-4 else _tie_break_dir_3d(self_id, self_slot, oid, oslot)
				next_c = oc + dir * min_d
		else:
			next_c = slide_around_3d(prev_center, safe_c, oc, min_d)
		if not next_c.is_equal_approx(safe_c):
			safe_c = next_c
			var ovel: Vector3 = (o.get("vel") as Vector3) if (o.get("vel") is Vector3) else Vector3.ZERO
			out_vel = cancel_closing_velocity_3d(out_vel, ovel, safe_c, oc)
	return {"center": safe_c, "vel": out_vel}


static func _apply_live_enemy_shift_xz(e: Object, from_gp: Vector3, desired_gp: Vector3, clamp_cb: Callable) -> Vector3:
	if desired_gp.is_equal_approx(from_gp):
		return from_gp
	var out_gp := from_gp
	if e.has_method("apply_separation_pos"):
		var res_v: Variant = e.call("apply_separation_pos", desired_gp)
		if res_v is Vector3 and (res_v as Vector3).is_finite():
			out_gp = res_v as Vector3
	else:
		var delta := Vector3(desired_gp.x - from_gp.x, 0.0, desired_gp.z - from_gp.z)
		var rig_v: Variant = e.get("rig")
		if rig_v is Node3D and is_instance_valid(rig_v):
			(rig_v as Node3D).global_position += delta
		elif e is Node3D:
			(e as Node3D).global_position += delta
		if clamp_cb.is_valid():
			clamp_cb.call(e)
		out_gp = (e.call("ground_position") as Vector3) if e.has_method("ground_position") else (from_gp + delta)
	if clamp_cb.is_valid() and not e.has_meta(&"deck") and not e.has_meta(&"host_car"):
		clamp_cb.call(e)
		if e.has_method("ground_position"):
			var after_clamp: Vector3 = e.call("ground_position") as Vector3
			if after_clamp.is_finite():
				out_gp = after_clamp
	return out_gp


## 关卡级步后多体硬分离（地面/斜坡/高台/车流甲板通用）：
## 任意同种或异种存活激活怪物均满足水平中心距 >= r_i + r_j，且严格遵守导航边界、悬崖与墙壁约束。
static func resolve_live_enemies_xz(enemies: Array, clamp_cb := Callable(), iterations := 14) -> void:
	if enemies.size() < 2:
		return
	var active: Array[Dictionary] = []
	for e in enemies:
		if not (e is Object):
			continue
		var sh := live_enemy_collision_shape(e as Object)
		if bool(sh.get("active", false)):
			active.append(sh)
	var n := active.size()
	if n < 2:
		return
	for _it in iterations:
		var any_overlap := false
		for i in range(n - 1):
			var si := active[i]
			var ei: Object = si["unit"]
			var pi: Vector3 = si["pos"]
			var ri := float(si["r"])
			var hi := float(si["h"])
			var immi := bool(si["immovable"])
			var cari: Object = si["car"]
			for j in range(i + 1, n):
				var sj := active[j]
				var ej: Object = sj["unit"]
				var carj: Object = sj["car"]
				if (cari != null or carj != null) and cari != carj:
					continue
				var pj: Vector3 = sj["pos"]
				var hj := float(sj["h"])
				if not vertical_overlaps(pi, hi, pj, hj):
					continue
				var rj := float(sj["r"])
				var min_d := ri + rj
				var dx := pi.x - pj.x
				var dz := pi.z - pj.z
				var d2 := dx * dx + dz * dz
				if d2 >= (min_d - 0.0005) * (min_d - 0.0005):
					continue
				any_overlap = true
				var dist := sqrt(maxf(d2, 0.0))
				var dir := Vector3(dx / dist, 0.0, dz / dist) if dist > 1e-4 else _tie_break_dir_xz(
					int(si["id"]), int(si["slot_idx"]), int(sj["id"]), int(sj["slot_idx"]))
				var pen := min_d - dist + 0.002
				var immj := bool(sj["immovable"])
				var wi := 0.5
				var wj := 0.5
				if immi and not immj:
					wi = 0.0
					wj = 1.0
				elif immj and not immi:
					wi = 1.0
					wj = 0.0
				var new_pi := pi
				var new_pj := pj
				if wi > 0.0:
					new_pi = _apply_live_enemy_shift_xz(ei, pi, pi + dir * (pen * wi), clamp_cb)
				if wj > 0.0:
					new_pj = _apply_live_enemy_shift_xz(ej, pj, pj - dir * (pen * wj), clamp_cb)
				# 若一侧贴墙/贴悬崖无法继续外退，则将剩余分离量转交给另一侧可动怪物，确保绝不挤穿墙壁也不重叠
				var rem_dx := new_pi.x - new_pj.x
				var rem_dz := new_pi.z - new_pj.z
				var rem_d := sqrt(rem_dx * rem_dx + rem_dz * rem_dz)
				if rem_d < min_d - 0.001:
					var rem_dir := Vector3(rem_dx / rem_d, 0.0, rem_dz / rem_d) if rem_d > 1e-4 else dir
					var rem_pen := min_d - rem_d + 0.002
					var moved_i := Vector2(new_pi.x - pi.x, new_pi.z - pi.z).length()
					var moved_j := Vector2(new_pj.x - pj.x, new_pj.z - pj.z).length()
					if not immj and moved_i < pen * wi * 0.98:
						new_pj = _apply_live_enemy_shift_xz(ej, new_pj, new_pj - rem_dir * rem_pen, clamp_cb)
					elif not immi and moved_j < pen * wj * 0.98:
						new_pi = _apply_live_enemy_shift_xz(ei, new_pi, new_pi + rem_dir * rem_pen, clamp_cb)
				pi = new_pi
				si["pos"] = new_pi
				sj["pos"] = new_pj
		if not any_overlap:
			break


static func _apply_live_enemy_shift_3d(e: Object, delta: Vector3, clamp_cb: Callable) -> void:
	if delta.length_squared() < 1e-10:
		return
	var rig_v: Variant = e.get("rig")
	if rig_v is Node3D and is_instance_valid(rig_v):
		(rig_v as Node3D).global_position += delta
	elif e is Node3D:
		(e as Node3D).global_position += delta
	var seq_v: Variant = e.get("sequence")
	if seq_v is Object and is_instance_valid(seq_v) and (seq_v as Object).has_method("shift_world_frame"):
		(seq_v as Object).call("shift_world_frame", delta)
	if String(e.get("kind")) == "archer":
		var ph_v: Variant = e.get("phase")
		if ph_v != null and (int(ph_v) == 3 or int(ph_v) == 4):
			if e.get("_locked_position") is Vector3:
				e.set("_locked_position", (e.get("_locked_position") as Vector3) + delta)
			if e.get("_locked_turret") is Transform3D:
				var ltf: Transform3D = e.get("_locked_turret")
				ltf.origin += delta
				e.set("_locked_turret", ltf)
	if clamp_cb.is_valid():
		clamp_cb.call(e)


## 关卡级步后多体硬分离（零重力外层空间 3D 球体碰撞 + 舰体碰撞约束）。
static func resolve_live_enemies_3d(enemies: Array, clamp_cb := Callable(), iterations := 14) -> void:
	if enemies.size() < 2:
		return
	var active: Array[Dictionary] = []
	for e in enemies:
		if not (e is Object):
			continue
		var sh := live_enemy_collision_shape(e as Object)
		if bool(sh.get("active", false)):
			active.append(sh)
	var n := active.size()
	if n < 2:
		return
	for _it in iterations:
		var any_overlap := false
		for i in range(n - 1):
			var si := active[i]
			var ei: Object = si["unit"]
			var ci: Vector3 = si["center"]
			var ri := float(si["r"])
			var immi := bool(si["immovable"])
			for j in range(i + 1, n):
				var sj := active[j]
				var ej: Object = sj["unit"]
				var cj: Vector3 = sj["center"]
				var rj := float(sj["r"])
				var min_d := ri + rj
				var diff := ci - cj
				var d2 := diff.length_squared()
				if d2 >= (min_d - 0.0005) * (min_d - 0.0005):
					continue
				any_overlap = true
				var dist := sqrt(maxf(d2, 0.0))
				var dir := diff / dist if dist > 1e-4 else _tie_break_dir_3d(
					int(si["id"]), int(si["slot_idx"]), int(sj["id"]), int(sj["slot_idx"]))
				var pen := min_d - dist + 0.002
				var immj := bool(sj["immovable"])
				var wi := 0.5
				var wj := 0.5
				if immi and not immj:
					wi = 0.0
					wj = 1.0
				elif immj and not immi:
					wi = 1.0
					wj = 0.0
				if wi > 0.0:
					_apply_live_enemy_shift_3d(ei, dir * (pen * wi), clamp_cb)
					ci = (ei.call("center") as Vector3) if ei.has_method("center") else (ci + dir * (pen * wi))
					si["center"] = ci
				if wj > 0.0:
					_apply_live_enemy_shift_3d(ej, -dir * (pen * wj), clamp_cb)
					cj = (ej.call("center") as Vector3) if ej.has_method("center") else (cj - dir * (pen * wj))
					sj["center"] = cj
				var vi: Vector3 = (ei.get("zero_g_vel") as Vector3) if (ei.get("zero_g_vel") is Vector3) else Vector3.ZERO
				var vj: Vector3 = (ej.get("zero_g_vel") as Vector3) if (ej.get("zero_g_vel") is Vector3) else Vector3.ZERO
				var rel_close := (vj - vi).dot(dir)
				if rel_close > 0.0:
					if wi > 0.0 and ei.get("zero_g_vel") is Vector3:
						ei.set("zero_g_vel", vi + dir * (rel_close * wi))
					if wj > 0.0 and ej.get("zero_g_vel") is Vector3:
						ej.set("zero_g_vel", vj - dir * (rel_close * wj))
		if not any_overlap:
			break


## DetSimWorld 确定性 POD 步后多体分离（保持预测仿真与实机一致）。
static func resolve_pod_enemies(enemies: Array, enemy_descs: Array, zero_g: bool,
		arena_bounds: AABB, has_bounds: bool, iterations := 4) -> void:
	var n_all := enemies.size()
	if n_all < 2:
		return
	var indices: Array[int] = []
	var shapes: Array[Dictionary] = []
	for idx in n_all:
		var e: Dictionary = enemies[idx]
		var ed_idx := int(e.get("desc_idx", 0))
		var edesc: Object = enemy_descs[ed_idx] if (ed_idx >= 0 and ed_idx < enemy_descs.size()) else null
		var sh := pod_enemy_collision_shape(e, edesc)
		if bool(sh.get("active", false)):
			indices.append(idx)
			shapes.append(sh)
	var m := shapes.size()
	if m < 2:
		return
	for _it in iterations:
		var any_overlap := false
		for i in range(m - 1):
			var si := shapes[i]
			var ei: Dictionary = enemies[indices[i]]
			var ri := float(si["r"])
			var hi := float(si["h"])
			var immi := bool(si["immovable"])
			var car_i := int(si["stand_car_id"])
			for j in range(i + 1, m):
				var sj := shapes[j]
				var car_j := int(sj["stand_car_id"])
				if (car_i != 0 or car_j != 0) and car_i != car_j:
					continue
				var ej: Dictionary = enemies[indices[j]]
				var rj := float(sj["r"])
				var min_d := ri + rj
				var immj := bool(sj["immovable"])
				var wi := 0.5
				var wj := 0.5
				if immi and not immj:
					wi = 0.0
					wj = 1.0
				elif immj and not immi:
					wi = 1.0
					wj = 0.0
				if zero_g:
					var ci: Vector3 = si["center"]
					var cj: Vector3 = sj["center"]
					var diff := ci - cj
					var d2 := diff.length_squared()
					if d2 >= (min_d - 0.0005) * (min_d - 0.0005):
						continue
					any_overlap = true
					var dist := sqrt(maxf(d2, 0.0))
					var dir := diff / dist if dist > 1e-4 else _tie_break_dir_3d(
						int(si["id"]), int(si["slot_idx"]), int(sj["id"]), int(sj["slot_idx"]))
					var pen := min_d - dist + 0.002
					var di := dir * (pen * wi)
					var dj := -dir * (pen * wj)
					ei["pos"] = (ei["pos"] as Vector3) + di
					ej["pos"] = (ej["pos"] as Vector3) + dj
					si["pos"] = ei["pos"]
					sj["pos"] = ej["pos"]
					si["center"] = (ei["pos"] as Vector3) + (si["center_off"] as Vector3)
					sj["center"] = (ej["pos"] as Vector3) + (sj["center_off"] as Vector3)
				else:
					var pi: Vector3 = si["pos"]
					var pj: Vector3 = sj["pos"]
					var hj := float(sj["h"])
					if not vertical_overlaps(pi, hi, pj, hj):
						continue
					var dx := pi.x - pj.x
					var dz := pi.z - pj.z
					var d2_xz := dx * dx + dz * dz
					if d2_xz >= (min_d - 0.0005) * (min_d - 0.0005):
						continue
					any_overlap = true
					var dist_xz := sqrt(maxf(d2_xz, 0.0))
					var dir_xz := Vector3(dx / dist_xz, 0.0, dz / dist_xz) if dist_xz > 1e-4 else _tie_break_dir_xz(
						int(si["id"]), int(si["slot_idx"]), int(sj["id"]), int(sj["slot_idx"]))
					var pen_xz := min_d - dist_xz + 0.002
					var pi_new := pi + dir_xz * (pen_xz * wi)
					var pj_new := pj - dir_xz * (pen_xz * wj)
					if has_bounds:
						pi_new.x = clampf(pi_new.x, arena_bounds.position.x + ri, arena_bounds.end.x - ri)
						pi_new.z = clampf(pi_new.z, arena_bounds.position.z + ri, arena_bounds.end.z - ri)
						pj_new.x = clampf(pj_new.x, arena_bounds.position.x + rj, arena_bounds.end.x - rj)
						pj_new.z = clampf(pj_new.z, arena_bounds.position.z + rj, arena_bounds.end.z - rj)
					ei["pos"] = pi_new
					ej["pos"] = pj_new
					si["pos"] = pi_new
					sj["pos"] = pj_new
		if not any_overlap:
			break


## 水平面扫掠滑移避让：不穿透 (obstacle.xz, min_dist)，保留 y=goal.y 与切向滑行分量。
static func slide_around_xz(start: Vector3, goal: Vector3, obstacle: Vector3, min_dist: float) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var offset := Vector3(start.x - obstacle.x, 0.0, start.z - obstacle.z)
	var move := Vector3(goal.x - start.x, 0.0, goal.z - start.z)
	var r2 := min_dist * min_dist
	if offset.length_squared() < r2:
		var outward := offset.normalized()
		if outward.is_zero_approx():
			outward = -move.normalized() if not move.is_zero_approx() else Vector3.FORWARD
		offset = outward * min_dist
	var along := offset.dot(move)
	if along < 0.0:
		var len2 := move.length_squared()
		var gap := maxf(0.0, offset.length_squared() - r2)
		var disc := along * along - len2 * gap
		if disc > 0.0:
			var t := gap / (-along + sqrt(disc))
			if t < 1.0:
				offset += move * t
				move = (move * (1.0 - t)).slide(offset.normalized())
	var end_off := offset + move
	if end_off.length_squared() < r2:
		var dir := end_off.normalized()
		if dir.is_zero_approx():
			dir = Vector3.FORWARD
		end_off = dir * min_dist
	return Vector3(obstacle.x + end_off.x, goal.y, obstacle.z + end_off.z)


## 三维球体扫掠滑移避让（零重力用）：不穿透 (obstacle, min_dist)，保留切向滑行。
static func slide_around_3d(start: Vector3, goal: Vector3, obstacle: Vector3, min_dist: float) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var offset := start - obstacle
	var move := goal - start
	var r2 := min_dist * min_dist
	if offset.length_squared() < r2:
		var outward := offset.normalized()
		if outward.is_zero_approx():
			outward = -move.normalized() if not move.is_zero_approx() else Vector3.FORWARD
		offset = outward * min_dist
	var along := offset.dot(move)
	if along < 0.0:
		var len2 := move.length_squared()
		var gap := maxf(0.0, offset.length_squared() - r2)
		var disc := along * along - len2 * gap
		if disc > 0.0:
			var t := gap / (-along + sqrt(disc))
			if t < 1.0:
				offset += move * t
				move = (move * (1.0 - t)).slide(offset.normalized())
	var end_off := offset + move
	if end_off.length_squared() < r2:
		var dir := end_off.normalized()
		if dir.is_zero_approx():
			dir = Vector3.FORWARD
		end_off = dir * min_dist
	return obstacle + end_off


## 消除相对接近法向速度（防止零重力贴身后持续对撞穿模或弹飞）。
static func cancel_closing_velocity_3d(vel: Vector3, other_vel: Vector3, from_pos: Vector3, other_pos: Vector3) -> Vector3:
	var to_other := other_pos - from_pos
	if to_other.length_squared() < 1e-6:
		return vel
	var n := to_other.normalized()
	var closing := (vel - other_vel).dot(n)
	if closing > 0.0:
		return vel - n * closing
	return vel


static func _dome_height(enemy_h: float, min_dist: float) -> float:
	return clampf(min_dist * 0.72, 0.55, enemy_h * 0.42)


## 某高度处圆顶圆柱的有效水平分离半径（肩部以上向头顶平滑收窄，避免头顶空气平台）。
static func effective_separation_xz(player_pos: Vector3, enemy_gp: Vector3, enemy_h: float, min_dist: float) -> float:
	if min_dist <= 0.0 or enemy_h <= 0.0:
		return 0.0
	if player_pos.y >= enemy_gp.y + enemy_h - 0.02 or player_pos.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05:
		return 0.0
	var dome_h := _dome_height(enemy_h, min_dist)
	var dome_base_y := enemy_gp.y + enemy_h - dome_h
	if player_pos.y > dome_base_y:
		var v := clampf((player_pos.y - dome_base_y) / dome_h, 0.0, 1.0)
		return min_dist * sqrt(maxf(0.0, 1.0 - v * v))
	return min_dist


## 地面/台面敌人避让玩家：按圆顶轮廓检查垂直重叠并平滑避让，深重叠时渐进推开而不瞬移。
static func constrain_enemy_from_player_xz(start: Vector3, goal: Vector3, enemy_h: float,
		player_pos: Vector3, min_dist: float, ground_move := Callable(), max_push := 0.16) -> Vector3:
	if min_dist <= 0.0:
		return goal
	var eff_goal := effective_separation_xz(player_pos, goal, enemy_h, min_dist)
	var eff_start := effective_separation_xz(player_pos, start, enemy_h, min_dist)
	var eff_dist := maxf(eff_goal, eff_start)
	if eff_dist <= 0.0:
		return goal
	var start_off := Vector3(start.x - player_pos.x, 0.0, start.z - player_pos.z)
	var safe := goal
	if start_off.length() < eff_dist - 0.04:
		var goal_off := Vector3(goal.x - player_pos.x, 0.0, goal.z - player_pos.z)
		var cur_d := goal_off.length()
		if cur_d >= eff_dist:
			return goal
		var dir := goal_off.normalized() if cur_d > 0.02 else (start_off.normalized() if start_off.length() > 0.02 else Vector3.FORWARD)
		var push := minf(eff_dist - cur_d, max_push)
		safe = Vector3(goal.x + dir.x * push, goal.y, goal.z + dir.z * push)
	else:
		safe = slide_around_xz(start, goal, player_pos, eff_dist)
	if ground_move.is_valid() and not safe.is_equal_approx(goal):
		safe = ground_move.call(start, safe)
	return safe


## 玩家与敌人 3D 分离与物理滑落/偏转：
## - 空中踩中/砸到敌人肩头时，沿圆顶曲面平滑滑落并偏转速度（带速度衰减）同时返回推开敌人的微推量，不水平瞬移。
## - 地面或侧面接触时做水平扫掠滑行（深重叠时平滑推离），不瞬移。
static func resolve_player_enemy_3d(start: Vector3, goal: Vector3, vel: Vector3,
		enemy_gp: Vector3, enemy_r: float, enemy_h: float, player_r: float,
		airborne: bool, dt: float, fallback_dir_xz := Vector3.FORWARD) -> Dictionary:
	var min_dist := player_r + enemy_r
	if enemy_r <= 0.0 or min_dist <= 0.0 or enemy_h <= 0.0:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	var top_y := enemy_gp.y + enemy_h
	if goal.y >= top_y - 0.02 and start.y >= top_y - 0.02:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	if goal.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05 and start.y + PLAYER_HEIGHT <= enemy_gp.y + 0.05:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

	var fb := Vector3(fallback_dir_xz.x, 0.0, fallback_dir_xz.z)
	fb = fb.normalized() if fb.length_squared() > 1e-6 else Vector3.FORWARD

	# 从下方跳起顶到高处敌人脚底：压住上升速度，不水平瞬移
	if start.y + PLAYER_HEIGHT <= enemy_gp.y + 0.12 and goal.y + PLAYER_HEIGHT > enemy_gp.y + 0.12:
		var under_r := Vector2(goal.x - enemy_gp.x, goal.z - enemy_gp.z).length()
		if under_r < min_dist * 0.92:
			var clamped_pos := Vector3(goal.x, enemy_gp.y - PLAYER_HEIGHT, goal.z)
			var out_v := vel
			out_v.y = minf(out_v.y, 0.0)
			return {"hit": true, "pos": clamped_pos, "vel": out_v, "nudge": Vector3.ZERO}
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

	var dome_h := _dome_height(enemy_h, min_dist)
	var dome_base_y := top_y - dome_h
	var dxz := Vector3(goal.x - enemy_gp.x, 0.0, goal.z - enemy_gp.z)
	var r_xz := dxz.length()
	var probe_pos := goal

	# 连续穿透保护：高速下落单帧从圆顶上方穿过 dome_base_y 时，先卡回圆顶表面做斜坡滑落
	if airborne and start.y >= dome_base_y - 0.05 and goal.y < dome_base_y and r_xz < min_dist:
		var u_g := clampf(r_xz / min_dist, 0.0, 1.0)
		var surf_y := dome_base_y + dome_h * sqrt(maxf(0.0, 1.0 - u_g * u_g))
		if start.y >= surf_y - 0.25:
			probe_pos.y = maxf(goal.y, surf_y - 0.04)

	if airborne and (probe_pos.y >= dome_base_y or (start.y >= dome_base_y - 0.05 and r_xz < min_dist)):
		var u := r_xz / min_dist
		var v := maxf(0.0, probe_pos.y - dome_base_y) / dome_h
		var s2 := u * u + v * v
		if s2 >= 1.0:
			return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}

		var vel_xz := Vector3(vel.x, 0.0, vel.z)
		var start_xz := Vector3(start.x - enemy_gp.x, 0.0, start.z - enemy_gp.z)
		var dir_xz: Vector3
		if r_xz > 0.12:
			dir_xz = dxz / r_xz
		elif vel_xz.length_squared() > 0.04:
			dir_xz = vel_xz.normalized()
		elif start_xz.length_squared() > 0.0025:
			dir_xz = start_xz.normalized()
		else:
			dir_xz = fb

		var u_out: float
		var v_out: float
		if s2 > 1e-5:
			var inv_s := 1.0 / sqrt(s2)
			u_out = u * inv_s
			v_out = v * inv_s
		else:
			u_out = 0.14
			v_out = sqrt(1.0 - u_out * u_out)
		if u_out < 0.14:
			u_out = 0.14
			v_out = sqrt(1.0 - u_out * u_out)

		var new_r := u_out * min_dist
		var new_y := dome_base_y + v_out * dome_h
		var new_pos := Vector3(enemy_gp.x + dir_xz.x * new_r, new_y, enemy_gp.z + dir_xz.z * new_r)
		var h_shift := Vector3(new_pos.x - goal.x, 0.0, new_pos.z - goal.z)
		var max_h_shift := maxf(0.24, vel_xz.length() * maxf(dt, 0.016) + 6.0 * maxf(dt, 0.016))
		if h_shift.length() > max_h_shift:
			h_shift = h_shift.normalized() * max_h_shift
			new_pos.x = goal.x + h_shift.x
			new_pos.z = goal.z + h_shift.z

		var n := Vector3(dir_xz.x * (u_out / min_dist), v_out / dome_h, dir_xz.z * (u_out / min_dist)).normalized()
		var vn := vel.dot(n)
		var out_vel := vel
		if vn < 0.0:
			out_vel -= n * vn
		out_vel.x *= 0.82
		out_vel.z *= 0.82
		if out_vel.y < 0.0:
			out_vel.y *= 0.65
		var slide_speed := out_vel.x * dir_xz.x + out_vel.z * dir_xz.z
		var min_slide := lerpf(3.4, 5.2, clampf(u_out, 0.0, 1.0))
		if slide_speed < min_slide:
			var boost := min_slide - slide_speed
			out_vel.x += dir_xz.x * boost
			out_vel.z += dir_xz.z * boost
		var safe_dt := maxf(dt, 0.008)
		var nudge_mag := clampf(safe_dt * 4.0 + maxf(0.0, -vn) * safe_dt * 0.28, 0.02, 0.14)
		return {
			"hit": true,
			"pos": new_pos,
			"vel": _clamp_velocity(out_vel),
			"nudge": -dir_xz * nudge_mag,
		}

	# 地面或侧面柱体碰撞
	var start_off := Vector3(start.x - enemy_gp.x, 0.0, start.z - enemy_gp.z)
	if start_off.length() >= min_dist - 0.05:
		var slid := slide_around_xz(start, goal, enemy_gp, min_dist)
		if slid.is_equal_approx(goal):
			return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
		var n_xz := Vector3(slid.x - enemy_gp.x, 0.0, slid.z - enemy_gp.z)
		n_xz = n_xz.normalized() if n_xz.length_squared() > 1e-6 else fb
		var out_vel2 := vel
		var vn_xz := out_vel2.x * n_xz.x + out_vel2.z * n_xz.z
		var nudge := Vector3.ZERO
		if vn_xz < 0.0:
			out_vel2.x -= n_xz.x * vn_xz
			out_vel2.z -= n_xz.z * vn_xz
			out_vel2.x *= 0.92
			out_vel2.z *= 0.92
			var safe_dt2 := maxf(dt, 0.008)
			nudge = -n_xz * clampf(-vn_xz * safe_dt2 * 0.35, 0.01, 0.10)
		return {"hit": true, "pos": slid, "vel": out_vel2, "nudge": nudge}

	if r_xz >= min_dist:
		return {"hit": false, "pos": goal, "vel": vel, "nudge": Vector3.ZERO}
	var dir2: Vector3
	if start_off.length_squared() > 0.0025:
		dir2 = start_off.normalized()
	elif r_xz > 0.05:
		dir2 = dxz / r_xz
	elif Vector2(vel.x, vel.z).length_squared() > 0.04:
		dir2 = Vector3(vel.x, 0.0, vel.z).normalized()
	else:
		dir2 = fb
	var safe_dt3 := maxf(dt, 0.008)
	var step_out := minf(min_dist - r_xz, maxf(0.18, 6.5 * safe_dt3))
	var pos_out := Vector3(goal.x + dir2.x * step_out, goal.y, goal.z + dir2.z * step_out)
	var out_vel3 := vel
	var vn3 := out_vel3.x * dir2.x + out_vel3.z * dir2.z
	if vn3 < 0.0:
		out_vel3.x -= dir2.x * vn3
		out_vel3.z -= dir2.z * vn3
	var nudge3 := -dir2 * clampf(safe_dt3 * 4.5 + maxf(0.0, -vn3) * safe_dt3 * 0.25, 0.02, 0.12)
	return {"hit": true, "pos": pos_out, "vel": out_vel3, "nudge": nudge3}


static func _clamp_velocity(v: Vector3) -> Vector3:
	return Vector3(clampf(v.x, -45.0, 45.0), clampf(v.y, -50.0, 35.0), clampf(v.z, -45.0, 45.0))
