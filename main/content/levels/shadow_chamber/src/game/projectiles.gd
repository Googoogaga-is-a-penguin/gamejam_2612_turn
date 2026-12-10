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
const DeathFracture = preload("res://core/death_fracture.gd")
const SimProjectileCore = preload("res://core/sim_projectile_core.gd")

var items: Array = []
var _seq := 0
var _ctx: Dictionary = {}
var _fallback_rng_state: int = 0x5EED123456789ABC

## 同时存在的飞行物硬上限：任何连锁异常都不许把节点/材质 RID 吃光
const MAX_ITEMS := 192


func _ready() -> void:
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	for col: Color in [Color(1.0, 0.35, 0.85), Color(0.55, 0.85, 1.0)]:
		var k := "arrow:%d" % col.to_rgba32()
		if not cache.has(k):
			var mat := StandardMaterial3D.new()
			mat.albedo_color = col.darkened(0.3)
			mat.emission_enabled = true
			mat.emission = col
			mat.emission_energy_multiplier = 2.4
			cache[k] = mat
	if not cache.has("qi_default"):
		var qm := StandardMaterial3D.new()
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		qm.albedo_color = Color(1.0, 0.18, 0.10, 0.95)
		qm.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache["qi_default"] = qm
	set_meta(&"_proj_materials", cache)


func get_warmup_materials() -> Array:
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	return cache.values()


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
		owner_tag := "enemy", color := Color(1.0, 0.35, 0.85)) -> Dictionary:
	var node := MeshInstance3D.new()
	node.mesh = Fx.arrow_mesh()
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	var k := "arrow:%d" % color.to_rgba32()
	var mat: StandardMaterial3D = cache.get(k)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color.darkened(0.3)
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.4
		cache[k] = mat
		set_meta(&"_proj_materials", cache)
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var it := _add(node, pos, dir.normalized() * speed, 0.16, damage, "arrow", owner_tag)
	it["cause"] = "死于 MX-02 的哨卫光束"
	it["snd"] = Snd.loop_on("arrow_whistle", node, {"gain": 0.85, "prio": 3})
	return it


func spawn_qi(pos: Vector3, dir: Vector3, speed: float, damage: float, radius: float) -> Dictionary:
	var node := MeshInstance3D.new()
	node.mesh = Fx.qi_mesh()
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	var mat: StandardMaterial3D = cache.get("qi_default")
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1.0, 0.18, 0.10, 0.95)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache["qi_default"] = mat
		set_meta(&"_proj_materials", cache)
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
func spawn_interceptor(from: Vector3, target_it: Dictionary, speed: float) -> Dictionary:
	var tpos: Vector3 = target_it["pos"]
	var tvel: Vector3 = target_it["vel"]
	var d := tpos - from
	var tof := d.length() / maxf(speed, 1.0)
	var aim := tpos + tvel * tof * 0.85
	var dir: Vector3 = (aim - from).normalized()
	var it := spawn_arrow(from, dir, speed, 0.0, "enemy", Color(0.55, 0.85, 1.0))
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

	for it in items:
		if not bool(it["alive"]):
			continue
		# ---------------- 拦截箭：只干一件事 —— 撞掉弹反回来的那把剑
		if bool(it.get("interceptor", false)):
			var tgt = it.get("target")
			if tgt == null or not bool(tgt["alive"]) or bool(tgt["spent"]):
				_kill(it)        # 目标已经没了 → 拦截箭也失去意义，别飞向玩家
				continue
			var ires := SimProjectileCore.update_interceptor_vel(it, tgt["pos"] as Vector3, tgt["vel"] as Vector3, false)
			if bool(ires.get("clash", false)):
				_clash(it, tgt, ires)
				events.append({"kind": "clash", "pos": it["pos"]})
				continue
		var node: Node3D = it["node"]
		if not SimProjectileCore.advance_projectile_motion(it, dt):
			_kill(it)
			continue
		var prev: Vector3 = it["prev"]
		var pos: Vector3 = it["pos"]
		if is_instance_valid(node):
			node.global_position = pos
			var v: Vector3 = it["vel"]
			if v.length() > 0.05:
				if String(it["kind"]) == "qi":
					if bool(it.get("shuriken", false)):
						node.rotate_object_local(Vector3.BACK, dt * 14.0 * float(it.get("spin_dir", 1.0)))
					else:
						node.rotate_y(dt * 9.0)
				else:
					var look_up := Vector3.UP if absf(v.normalized().dot(Vector3.UP)) < 0.985 else Vector3.RIGHT
					node.look_at(pos + v, look_up)

		# ---------------- 与玩家的刀相交 → 弹反
		# 刀的位置由弹反的「拦截规划」决定（player._plan_intercept 会把刀送到
		# 飞行物的必经之路上），所以这里只认真实刀身几何：刀真的在，才弹得回去。
		var bolt_r := float(it["radius"])
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			if player.is_guard_up() and Combat.blade_blocks(player.rig, prev, pos, bolt_r):  # 格挡姿态下刀才弹反
				_reflect(it, player, events)
				continue

		# ---------------- 命中玩家（全场景统一：AABB 粗筛 -> 精确网格细判）
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			var pbox := SimProjectileCore.broad_aabb_live(player.rig)
			if SimProjectileCore.segment_aabb_overlaps(prev, pos, bolt_r, pbox):
				var is_shur := bool(it.get("shuriken", false))
				var exact_r_p := clampf(bolt_r, 0.24, 0.36) if is_shur else clampf(bolt_r * 0.5, 0.04, 0.08)
				var res: Dictionary = DeathFracture.sweep_exact_mesh(player, prev, pos, exact_r_p, true)
				if not bool(res.get("has_mesh", false)) or (is_shur and not bool(res.get("hit", false))):
					res = Hit.sweep_sphere_parts(prev, pos, bolt_r,
						player.rig.hit_parts() if player.rig != null and player.rig.has_method("hit_parts") else [])
				if bool(res.get("hit", false)):
					var hit_p: Vector3 = res.get("point", pos)
					player.hurt(float(it["damage"]), res.get("normal", Vector3.UP),
						String(it.get("cause", "死于敌方单位")))
					events.append({"kind": "player_hit", "pos": hit_p, "it": it})
					_kill(it)
					continue

		# ---------------- 弹回后命中敌人（全场景统一：AABB 粗筛 -> 精确网格细判）
		if String(it["owner"]) == "player" and not bool(it["spent"]):
			var hit_any := false
			for e in enemies:
				if e == null or not e.alive:
					continue
				var ebox := SimProjectileCore.broad_aabb_live(e.get("rig") if e.get("rig") != null else e)
				if not SimProjectileCore.segment_aabb_overlaps(prev, pos, bolt_r, ebox):
					continue
				var is_shur_e := bool(it.get("shuriken", false))
				var is_phase := String(e.get("kind")) == "phase" or String(e.get("enemy_id")) == "shard_phantom"
				if is_phase and e.has_method("hit_parts") and (e.hit_parts() as Array).is_empty():
					continue
				var exact_r := clampf(bolt_r, 0.24, 0.36) if is_shur_e else clampf(bolt_r * 0.5, 0.04, 0.08)
				var r2: Dictionary = DeathFracture.sweep_exact_mesh(e, prev, pos, exact_r, false)
				if not bool(r2.get("has_mesh", false)) or ((is_shur_e or is_phase) and not bool(r2.get("hit", false))):
					r2 = Hit.sweep_sphere_parts(prev, pos, bolt_r, e.hit_parts())
				if bool(r2.get("hit", false)):
					var hit_pos: Vector3 = r2.get("point", pos)
					it["pos"] = hit_pos
					if is_instance_valid(node):
						node.global_position = hit_pos
					if e.has_method("set_causal_hit"):
						e.set_causal_hit(int(it.get("causal_action_id", 0)), StringName(it.get("causal_kind", &"")))
					e.set_meta(&"causal_action_id", int(it.get("causal_action_id", 0)))
					e.set_meta(&"causal_kind", StringName(it.get("causal_kind", &"")))
					e.hurt(float(it["damage"]), r2.get("normal", Vector3.UP))
					events.append({
						"kind": "enemy_hit", "pos": hit_pos, "it": it, "enemy": e,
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
		if SimProjectileCore.check_floor_and_walls_2d(prev, pos, 0.0, wall_segs):
			events.append({"kind": "wall", "pos": pos, "it": it})
			_kill(it)
			continue

	# ---------------- 飞行物互撞（弹回的箭 vs 拦截箭）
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
	SimProjectileCore.apply_clash_scatter(a, b, n, rng_box)
	if Fx != null:
		Fx.spark(a["pos"], n, 0.7)
		Fx.spark(b["pos"], n, 0.7)
	if not use_ctx_rng:
		_fallback_rng_state = int(local_box[0])


func _reflect(it: Dictionary, player: PlayerUnit, events: Array) -> void:
	var v: Vector3 = it["vel"]
	var mult := P.getf("parry.reflect_speed")
	it["vel"] = -v.normalized() * v.length() * mult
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
	if is_instance_valid(node) and node is MeshInstance3D:
		var mat: StandardMaterial3D = (node as MeshInstance3D).material_override
		if mat != null:
			mat.emission = Color(1.0, 0.75, 0.2)
			mat.albedo_color = Color(1.0, 0.6, 0.15, 1.0)
	events.append({"kind": "parry", "pos": it["pos"], "it": it})
	if player != null and player.has_method("on_projectile_parried"):
		player.on_projectile_parried(it)
	if Fx != null:
		Fx.clang(it["pos"], -v.normalized())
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
	# 远程怪补射拦截箭：只要弹反瞬间它在你画面里
	var ctx_archers: Array = _ctx.get("archers", [])
	var cam: GameCam = _ctx.get("cam")
	for a in ctx_archers:
		if a != null and a.alive and a.can_counter() and cam != null \
				and (a.counter_in_view(cam.camera) if a.has_method("counter_in_view") else (a.is_in_view(cam.camera) if a.has_method("is_in_view") else Vision.is_visible(cam.camera, a.center(), a.mark_radius()))):
			var arrow := spawn_interceptor(a.fire_origin(), it, P.getf("archer.counter_speed"))
			events.append({"kind": "counter", "pos": a.fire_origin(), "it": arrow})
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
