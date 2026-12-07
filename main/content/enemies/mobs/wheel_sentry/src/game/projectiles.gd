extends Node3D
class_name Projectiles
## 飞行物：箭矢 / 刀气。全部走真实体积碰撞。
##
## - 玩家在弹反判定区间内用刀碰到 → 原路返回（速度倍率可调）
## - 返回途中如果远程怪「正对着你」（= 它在你画面里）→ 它补射一支拦截箭；
##   拦截箭只追那把剑，必然在空中把它撞掉（两边一起报废），本身不能被弹反、也伤不到人
## - 两条飞行物也可以互撞
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

const SimRng = preload("res://core/sim_rng.gd")

var items: Array = []
var _seq := 0
var _ctx: Dictionary = {}
var _fallback_rng_state: int = 0x5EED123456789ABC

## 同时存在的飞行物硬上限：任何连锁异常都不许把节点/材质 RID 吃光
const MAX_ITEMS := 192


func clear_all() -> void:
	for it in items:
		if is_instance_valid(it["node"]):
			it["node"].queue_free()
	items.clear()


func _add(node: Node3D, pos: Vector3, vel: Vector3, radius: float, damage: float,
		kind: String, owner_tag: String) -> Dictionary:
	if items.size() >= MAX_ITEMS:
		var oldest: Dictionary = items[0]
		items.remove_at(0)
		_kill(oldest)
	add_child(node)
	node.global_position = pos
	_seq += 1
	var it := {
		"id": _seq, "node": node, "pos": pos, "prev": pos, "vel": vel, "radius": radius,
		"damage": damage, "kind": kind, "owner": owner_tag, "life": 5.0, "alive": true,
		"spent": false, "speed0": vel.length(),
		"causal_action_id": 0, "causal_kind": &"", "deflect_tick": -1,
	}
	items.append(it)
	return it


func spawn_arrow(pos: Vector3, dir: Vector3, speed: float, damage: float,
		owner_tag := "enemy", color := Color(1.0, 0.35, 0.85), beam_bolt := false) -> Dictionary:
	var node := MeshInstance3D.new()
	# 材质按「类型 + 颜色」缓存共享：110 颗弹不再各自 duplicate 一份 ShaderMaterial
	# / StandardMaterial3D（少 110 个材质 RID、少一批渲染状态切换）。
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	if beam_bolt:
		node.mesh = Fx.laser_mesh()
		var key := "beam:%d" % color.to_rgba32()
		var glass: ShaderMaterial = cache.get(key)
		if glass == null:
			glass = node.mesh.surface_get_material(0).duplicate() as ShaderMaterial
			glass.set_shader_parameter("color", color)
			glass.set_shader_parameter("energy", 1.15)
			cache[key] = glass
			set_meta(&"_proj_materials", cache)
		node.material_override = glass
		node.scale = Vector3(0.35, 0.35, 1.55)
	else:
		node.mesh = Fx.arrow_mesh()
		var key2 := "arrow:%d" % color.to_rgba32()
		var mat: StandardMaterial3D = cache.get(key2)
		if mat == null:
			mat = StandardMaterial3D.new()
			mat.albedo_color = color.darkened(0.3)
			mat.emission_enabled = true
			mat.emission = color
			mat.emission_energy_multiplier = 2.4
			cache[key2] = mat
			set_meta(&"_proj_materials", cache)
		node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var it := _add(node, pos, dir.normalized() * speed, 0.16, damage, "arrow", owner_tag)
	it["cause"] = "死于 MX-02 的哨卫光束"
	it["beam_bolt"] = beam_bolt
	# 循环哨音限流：数一下当前还活着的 arrow_whistle 声部，最多 6 颗（14 声部混音器）。
	var voices = Snd.get("_voices")
	var whistles := 0
	if voices is Array:
		for v in voices:
			if v != null and v.get("alive") == true and String(v.get("kind")) == "arrow_whistle":
				whistles += 1
	if whistles < 6:
		it["snd"] = Snd.loop_on("arrow_whistle", node, {"gain": 0.85, "prio": 3})
	return it


func spawn_qi(pos: Vector3, dir: Vector3, speed: float, damage: float, radius: float) -> Dictionary:
	var node := MeshInstance3D.new()
	node.mesh = Fx.qi_mesh()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.18, 0.10, 0.95)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var it := _add(node, pos, dir.normalized() * speed, radius, damage, "qi", "enemy")
	it["snd"] = Snd.loop_on("qi_loop", node, {"gain": 0.9, "prio": 2})
	Snd.play_at("qi", pos, {"gain": 1.0})
	return it


## 远程怪补射的拦截箭：瞄准「弹回箭」的预测位置。
##
## 它只有一个使命：在空中撞掉弹回来的那把剑，两边一起报废。
## 所以一出生就是 `spent` —— 伤不到人、不能被弹反、也不会触发下一次补射；
## 之后每帧朝目标当前位置修正航向，保证必然撞上；目标没了就当场消失。
func spawn_interceptor(from: Vector3, target_it: Dictionary, speed: float,
		host_vel := Vector3.ZERO) -> Dictionary:
	var tpos: Vector3 = target_it["pos"]
	var tvel: Vector3 = target_it["vel"]
	var rel_tvel := tvel - host_vel
	var rel_dir := _predict_intercept_dir(from, maxf(speed, 1.0), tpos, rel_tvel)
	var it := spawn_arrow(from, rel_dir, speed, 0.0, "enemy", Color(0.55, 0.85, 1.0),
		bool(target_it.get("beam_bolt", false)))
	if host_vel.length_squared() > 1e-4:
		it["vel"] = host_vel + rel_dir * speed
		it["speed0"] = (it["vel"] as Vector3).length()
	it["host_vel"] = host_vel
	it["rel_speed"] = maxf(speed, 1.0)
	it["interceptor"] = true
	it["spent"] = true
	it["target"] = target_it
	return it


func step(dt: float, ctx: Dictionary) -> Array:
	var events: Array = []
	var player: PlayerUnit = ctx.get("player")
	var enemies: Array = ctx.get("combat_targets", ctx.get("enemies", []))
	var cam: GameCam = ctx.get("cam")
	var arena: Dictionary = ctx.get("arena", {})
	var wall_segs: Array = arena.get("walls", [])
	_ctx = ctx
	var pending_counters: Array = []

	for it in items:
		if not bool(it["alive"]):
			continue
		# ---------------- 拦截箭：只干一件事 —— 撞掉弹反回来的那把剑
		if bool(it.get("interceptor", false)):
			var tgt = it.get("target")
			if tgt == null or not bool(tgt["alive"]) or bool(tgt["spent"]):
				_kill(it)        # 目标已经没了 → 拦截箭也失去意义，别飞向玩家
				continue
			var to_t: Vector3 = (tgt["pos"] as Vector3) - (it["pos"] as Vector3)
			var gap := to_t.length()
			if gap < maxf(float(it["radius"]) * 3.0, 0.9):
				_clash(it, tgt, {"normal": to_t.normalized(), "point": it["pos"]})
				events.append({"kind": "clash", "pos": it["pos"]})
				continue
			if gap > 0.0001:
				var hvel: Vector3 = it.get("host_vel", Vector3.ZERO)
				var rsp: float = maxf(float(it.get("rel_speed", float(it["speed0"]))), 1.0)
				it["vel"] = hvel + (to_t / gap) * rsp
		elif String(it["owner"]) == "player" and not bool(it.get("spent", false)) and it.has("refl_target"):
			var rt = it.get("refl_target")
			if rt != null and is_instance_valid(rt) and rt.get("alive") == true:
				var rpos: Vector3 = rt.center() if rt.has_method("center") else (rt as Node3D).global_position
				var cur_p: Vector3 = it["pos"]
				var p_carried: Vector3 = cur_p
				var carried_by_xf := false
				if rt.has_meta(&"deck"):
					var rcar = rt.get_meta(&"deck")
					if rcar != null and is_instance_valid(rcar) and "curr_transform" in rcar and "prev_transform" in rcar:
						var cxf: Transform3D = rcar.curr_transform
						var pxf: Transform3D = rcar.prev_transform
						if not pxf.is_equal_approx(cxf):
							p_carried = (cxf * pxf.affine_inverse()) * cur_p
						carried_by_xf = true
				var rvel: Vector3 = rt.current_velocity() if rt.has_method("current_velocity") else Vector3.ZERO
				if not carried_by_xf:
					p_carried = cur_p + rvel * dt
				var to_r := rpos - p_carried
				var rdist := to_r.length()
				var rsp_r: float = maxf(float(it.get("refl_rel_speed", float(it.get("rel_speed0", 60.0)))), 30.0)
				if carried_by_xf and dt > 1e-5:
					var step_p: Vector3 = p_carried + ((to_r / rdist) * rsp_r * dt if rdist > 0.01 else Vector3.ZERO)
					it["vel"] = (step_p - cur_p) / dt
				elif rdist > 0.01:
					it["vel"] = rvel + (to_r / rdist) * rsp_r
				else:
					it["vel"] = rvel
			else:
				it.erase("refl_target")
		var node: Node3D = it["node"]
		it["prev"] = it["pos"]
		var prev: Vector3 = it["pos"]
		var pos: Vector3 = prev + (it["vel"] as Vector3) * dt
		it["pos"] = pos
		it["life"] = float(it["life"]) - dt
		if float(it["life"]) <= 0.0:
			_kill(it)
			continue
		if is_instance_valid(node):
			node.global_position = pos
			var v: Vector3 = it["vel"]
			if v.length() > 0.05:
				if String(it["kind"]) == "qi":
					node.rotate_y(dt * 9.0)
				else:
					node.look_at(pos + v, Vector3.UP)

		# ---------------- 与玩家的刀相交 → 弹反
		# 刀的位置由弹反的「拦截规划」决定（player._plan_intercept 会把刀送到
		# 飞行物的必经之路上），所以这里只认真实刀身几何：刀真的在，才弹得回去。
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			if Combat.blade_blocks(player.rig, prev, pos, float(it["radius"])):  # 碰到刀即格挡
				_reflect(it, player, events, pending_counters)
				continue

		# ---------------- 命中玩家
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			var res: Dictionary = Hit.sweep_sphere_parts(prev, pos, float(it["radius"]),
				player.rig.hit_parts() if player.rig != null and player.rig.has_method("hit_parts") else [])
			if bool(res.get("hit", false)):
				var cause := String(it.get("cause", "死于敌方单位"))
				player.hurt(float(it["damage"]), res.get("normal", Vector3.UP), cause)
				events.append({"kind": "player_hit", "pos": pos, "it": it})
				_kill(it)
				continue

		# ---------------- 弹回后命中敌人
		if String(it["owner"]) == "player" and not bool(it["spent"]):
			var hit_any := false
			for e in enemies:
				if e == null or not e.alive:
					continue
				var r2: Dictionary = Hit.sweep_sphere_parts(prev, pos, float(it["radius"]),
					e.hit_parts())
				if bool(r2.get("hit", false)):
					if e.has_method("set_causal_hit"):
						e.set_causal_hit(int(it.get("causal_action_id", 0)), StringName(it.get("causal_kind", &"")))
					e.set_meta(&"causal_action_id", int(it.get("causal_action_id", 0)))
					e.set_meta(&"causal_kind", StringName(it.get("causal_kind", &"")))
					e.hurt(float(it["damage"]), r2.get("normal", Vector3.UP))
					events.append({
						"kind": "enemy_hit", "pos": pos, "it": it, "enemy": e,
						"causal_action_id": int(it.get("causal_action_id", 0)),
						"causal_kind": StringName(it.get("causal_kind", &"")),
						"projectile_id": int(it.get("id", 0)),
						"deflect_tick": int(it.get("deflect_tick", -1)),
					})
					hit_any = true
					break
			if hit_any:
				_kill(it)
				continue

		# ---------------- 撞墙 / 落地
		if pos.y < 0.04 or _hits_wall(prev, pos, wall_segs):
			events.append({"kind": "wall", "pos": pos, "it": it})
			_kill(it)
			continue

	# ---------------- 飞行物互撞（弹回的箭 vs 拦截箭）
	for req in pending_counters:
		var archer = req["archer"]
		var tgt_it: Dictionary = req["target"]
		if archer == null or not is_instance_valid(archer) or archer.get("alive") != true:
			continue
		if not bool(tgt_it.get("alive", false)):
			continue
		var muzzle: Vector3 = req["muzzle"]
		var arrow := spawn_interceptor(muzzle, tgt_it, P.getf("archer.counter_speed"))
		events.append({"kind": "counter", "pos": muzzle, "it": arrow})
	_pairwise(events)

	# 清理
	var kept: Array = []
	for it in items:
		if bool(it["alive"]):
			kept.append(it)
	items = kept
	return events


func _pairwise(events: Array) -> void:
	for i in items.size():
		var a: Dictionary = items[i]
		if not bool(a["alive"]):
			continue
		for j in range(i + 1, items.size()):
			var b: Dictionary = items[j]
			if not bool(b["alive"]):
				continue
			if bool(a["spent"]) and bool(b["spent"]):
				continue
			var a_int := bool(a.get("interceptor", false))
			var b_int := bool(b.get("interceptor", false))
			if not a_int and not b_int:
				if String(a["owner"]) == String(b["owner"]):
					continue
				if a.has("refl_target") or b.has("refl_target"):
					continue
			var res: Dictionary = Hit.sphere_pair(a["prev"], a["pos"], float(a["radius"]) * 1.8,
				b["prev"], b["pos"], float(b["radius"]) * 1.8)
			if bool(res.get("hit", false)):
				_clash(a, b, res)
				events.append({"kind": "clash", "pos": res.get("point", a["pos"])})


## 双箭相撞：失去力量、乱飞、不再能造成伤害
func _clash(a: Dictionary, b: Dictionary, res: Dictionary) -> void:
	var n: Vector3 = res.get("normal", Vector3.RIGHT)
	var use_ctx_rng := _ctx.has("rng_state")
	var local_box := [_fallback_rng_state]
	var rng_box: Variant = _ctx if use_ctx_rng else local_box
	for it in [a, b]:
		it["spent"] = true
		var v: Vector3 = it["vel"]
		var side := v.cross(Vector3.UP).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var r_n := SimRng.randf_range_step(rng_box, 2.0, 5.0)
		var r_s := SimRng.randf_range_step(rng_box, -4.0, 4.0)
		var r_x := SimRng.randf_range_step(rng_box, -2.0, 2.0)
		var r_y := SimRng.randf_range_step(rng_box, 1.0, 4.0)
		var r_z := SimRng.randf_range_step(rng_box, -2.0, 2.0)
		it["vel"] = n * r_n + side * r_s + Vector3(r_x, r_y, r_z)
		it["life"] = minf(float(it["life"]), 0.9)
		if Fx != null:
			Fx.spark(it["pos"], n, 0.7)
	if not use_ctx_rng:
		_fallback_rng_state = int(local_box[0])


func _predict_intercept_dir(origin: Vector3, speed: float, target_pos: Vector3, target_vel: Vector3) -> Vector3:
	var d := target_pos - origin
	var a := target_vel.dot(target_vel) - speed * speed
	var b := 2.0 * d.dot(target_vel)
	var c := d.dot(d)
	var t := -1.0
	if absf(a) < 1e-4:
		if absf(b) > 1e-4:
			t = -c / b
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a)
			var t2 := (-b + sq) / (2.0 * a)
			if t1 > 0.001 and t2 > 0.001:
				t = minf(t1, t2)
			elif t1 > 0.001:
				t = t1
			elif t2 > 0.001:
				t = t2
	if t > 0.001 and t < 6.0:
		return (d + target_vel * t).normalized()
	return d.normalized() if d.length_squared() > 1e-5 else Vector3.FORWARD


func _reflect(it: Dictionary, player: PlayerUnit, events: Array, pending_counters: Array = []) -> void:
	var v: Vector3 = it["vel"]
	var mult := P.getf("parry.reflect_speed")
	var pvel: Vector3 = player.current_velocity() if (player != null and player.has_method("current_velocity")) else Vector3.ZERO
	var v_rel_in := v - pvel
	var rel_base := maxf(v_rel_in.length(), float(it.get("rel_speed0", 0.0)))
	if rel_base < 0.1:
		rel_base = maxf(v.length(), 20.0)
	var rel_refl_speed := rel_base * mult
	# 在对手伽利略参考系中以相对弹回速率直指对手中心，保证高速车流中弹回光束必追上移动中的哨卫
	var target_enemy = it.get("source") if it.get("source") != null else it.get("shooter")
	if target_enemy != null and is_instance_valid(target_enemy) and target_enemy.get("alive") == true:
		var tpos: Vector3 = target_enemy.center() if target_enemy.has_method("center") else target_enemy.global_position
		var tvel: Vector3 = target_enemy.current_velocity() if target_enemy.has_method("current_velocity") else Vector3.ZERO
		var to_t := tpos - (it["pos"] as Vector3)
		var refl_dir := to_t.normalized() if to_t.length_squared() > 1e-5 else (-v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v.normalized())
		it["vel"] = tvel + refl_dir * rel_refl_speed
		if target_enemy.has_meta(&"deck") or target_enemy.get("zero_g_mode") == true or tvel.length_squared() > 1.0:
			it["refl_target"] = target_enemy
			it["refl_rel_speed"] = rel_refl_speed
	else:
		var fallback_dir := -v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v.normalized()
		it["vel"] = pvel + fallback_dir * rel_refl_speed
	it["speed0"] = (it["vel"] as Vector3).length()
	it["rel_speed0"] = rel_refl_speed
	it["owner"] = "player"
	it["life"] = maxf(float(it["life"]), 4.0)
	var act_id := 0
	var d_tick := int(_ctx.get("sim_tick", -1))
	if player != null:
		var aid_v: Variant = player.get("active_action_id")
		if aid_v != null:
			act_id = int(aid_v)
		if d_tick < 0:
			var st_v: Variant = player.get("sim_tick")
			if st_v != null:
				d_tick = int(st_v)
	it["causal_action_id"] = act_id
	it["causal_kind"] = &"parry"
	it["deflect_tick"] = d_tick
	var node: Node3D = it["node"]
	# 弹回后换「己方」材质：基础材质是共享缓存的，绝不能直接改它的 shader 参数；
	# 这里换成另一份共享的橙色弹回材质（每关只创建一次）。
	if is_instance_valid(node) and node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var cache: Dictionary = get_meta(&"_proj_materials", {})
		if bool(it.get("beam_bolt", false)):
			var rm: ShaderMaterial = cache.get("refl_beam")
			if rm == null:
				var base: Material = mi.material_override
				if base is ShaderMaterial:
					rm = (base as ShaderMaterial).duplicate() as ShaderMaterial
				else:
					rm = mi.mesh.surface_get_material(0).duplicate() as ShaderMaterial
				rm.set_shader_parameter("color", Color(1.0, 0.67, 0.24))
				cache["refl_beam"] = rm
				set_meta(&"_proj_materials", cache)
			mi.material_override = rm
		else:
			var am: StandardMaterial3D = cache.get("refl_arrow")
			if am == null:
				am = StandardMaterial3D.new()
				am.albedo_color = Color(1.0, 0.6, 0.15, 1.0)
				am.emission_enabled = true
				am.emission = Color(1.0, 0.75, 0.2)
				am.emission_energy_multiplier = 2.6
				cache["refl_arrow"] = am
				set_meta(&"_proj_materials", cache)
			mi.material_override = am
	events.append({"kind": "parry", "pos": it["pos"], "it": it})
	if player != null and player.has_method("on_projectile_parried"):
		player.on_projectile_parried(it)
	if Fx != null:
		Fx.clang(it["pos"], -v.normalized())
		# 同一帧/极短时间内连续弹反时，全屏闪白只保留第一次，避免叠加尖峰。
		if float(Fx.get("_flash_a")) < 0.06:
			Fx.screen_flash(0.10, Color(0.6, 0.95, 1.0))
	# 位移怪：弹反出手瞬间若它仍在视野内 → 直接散开瞬移，弹丸消毁；
	# 视野内它不吃远程伤害，想打中它必须等它脱离画面。
	var shooter = it.get("shooter")
	if shooter != null and is_instance_valid(shooter) and shooter.has_method("phase_evade") \
			and shooter.phase_evade():
		if Fx != null:
			Fx.spark(it["pos"], v.normalized(), 0.8)
		events.append({"kind": "phase_evade", "pos": it["pos"], "enemy": shooter})
		_kill(it)
		return
	# 拦截箭自己不能被弹反，也不该再引发补射（否则就是「箭生箭」的死循环）
	if bool(it.get("interceptor", false)) or bool(it["spent"]):
		return
	# 远程怪补射拦截箭：只要弹反瞬间它在你画面里。
	# 注意：这里只登记请求，由 step() 在遍历结束后统一生成，绝不在遍历中改 items。
	var ctx_archers: Array = _ctx.get("archers", [])
	var cam: GameCam = _ctx.get("cam")
	var src = it.get("source")
	if src != null and is_instance_valid(src):
		if src.get("alive") == true and src.has_method("can_counter") and src.can_counter() \
				and cam != null and src.counter_in_view(cam.camera):
			if get("defer_counters") == true:
				pending_counters.append({"archer": src, "target": it, "muzzle": src.counter_origin()})
			else:
				var src_vel: Vector3 = src.current_velocity() if src.has_method("current_velocity") else Vector3.ZERO
				var arrow := spawn_interceptor(src.counter_origin(), it, P.getf("archer.counter_speed"), src_vel)
				events.append({"kind": "counter", "pos": src.counter_origin(), "it": arrow})
		return
	for a in ctx_archers:
		if a != null and a.alive and a.can_counter() and cam != null \
				and a.counter_in_view(cam.camera):
			if get("defer_counters") == true:
				pending_counters.append({"archer": a, "target": it, "muzzle": a.counter_origin()})
			else:
				var a_vel: Vector3 = a.current_velocity() if a.has_method("current_velocity") else Vector3.ZERO
				var arrow := spawn_interceptor(a.counter_origin(), it, P.getf("archer.counter_speed"), a_vel)
				events.append({"kind": "counter", "pos": a.counter_origin(), "it": arrow})
			break


func _hits_wall(a: Vector3, b: Vector3, segs: Array) -> bool:
	var pa := Vector2(a.x, a.z)
	var pb := Vector2(b.x, b.z)
	for w in segs:
		if Vision._segments_cross(pa, pb, w["a"], w["b"]):
			return true
	return false


func _kill(it: Dictionary) -> void:
	it["alive"] = false
	if it.has("snd"):
		Snd.stop(int(it["snd"]))
	if String(it["kind"]) == "arrow" and not bool(it["spent"]):
		Snd.play_at("arrow_hit", it["pos"], {"gain": 0.7})
	if is_instance_valid(it["node"]):
		it["node"].queue_free()
