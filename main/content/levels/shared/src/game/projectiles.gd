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

var items: Array = []
var _seq := 0
var _ctx: Dictionary = {}
var _fallback_rng_state: int = 0x5EED123456789ABC
## room_shared 的 step 会在遍历结束后统一生成拦截弹；其它关卡沿用旧的即时生成。
var defer_counters := true

## 同时存在的飞行物硬上限：任何连锁异常都不许把节点/材质 RID 吃光
const MAX_ITEMS := 192
## 刀身扫掠粗筛的外扩裕度（世界单位≈0.88m）：覆盖刀尖弧线、数值边界与高角速度插值，
## 同时避免远处 2–3m 弹丸误入 blade_blocks。
const BLADE_BROAD_MARGIN := 1.6


func _ready() -> void:
	# 预热弹回材质缓存，避免首次弹反触发 ShaderMaterial.duplicate() 冷开销
	var cache: Dictionary = get_meta(&"_proj_materials", {})
	if not cache.has("refl_beam") and Fx != null and Fx.has_method("laser_mesh"):
		var lm: Mesh = Fx.laser_mesh()
		if lm != null and lm.get_surface_count() > 0:
			var base: Material = lm.surface_get_material(0)
			if base is ShaderMaterial:
				var rm := (base as ShaderMaterial).duplicate() as ShaderMaterial
				rm.set_shader_parameter("color", Color(1.0, 0.67, 0.24))
				rm.set_shader_parameter("energy", 2.4)
				cache["refl_beam"] = rm
	if not cache.has("refl_arrow"):
		var am := StandardMaterial3D.new()
		am.albedo_color = Color(1.0, 0.6, 0.15, 1.0)
		am.emission_enabled = true
		am.emission = Color(1.0, 0.75, 0.2)
		am.emission_energy_multiplier = 2.6
		cache["refl_arrow"] = am
	set_meta(&"_proj_materials", cache)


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
	var geometry: RefCounted = ctx.get("projectile_geometry")
	var host := get_parent()
	var in_cg := bool(ctx.get("cg_active", false)) \
		or (host != null and host.has_method("is_cg_active") and bool(host.call("is_cg_active")))
	_ctx = ctx

	# ---------------- 每帧粗筛缓存（全部是当帧局部变量，帧末自动释放）
	# 1) 玩家机体 AABB：懒加载，只有真有敌弹靠近时才取一次
	var player_box := AABB()
	var player_box_ready := false
	var player_parts: Array = []
	var player_parts_ready := false
	# 2) 刀身扫掠粗筛：整帧只算一次，覆盖上一帧→当前帧刀身扫过的空间
	var blade_broad: Dictionary = {}
	var guard_up: bool = player != null and player.alive and player.is_guard_up()
	if guard_up and player.rig != null:
		blade_broad = _build_blade_broadphase(player.rig)
	var p_blade_xf := Transform3D.IDENTITY
	var has_p_blade_xf := false
	var p_body_xf := Transform3D.IDENTITY
	var has_p_body_xf := false
	if player != null and player.alive:
		var bxf: Variant = player.get("step_blade_frame_xf")
		if bxf is Transform3D and not (bxf as Transform3D).is_equal_approx(Transform3D.IDENTITY):
			p_blade_xf = bxf as Transform3D
			has_p_blade_xf = true
		var pxf: Variant = player.get("step_body_frame_xf")
		if pxf is Transform3D and not (pxf as Transform3D).is_equal_approx(Transform3D.IDENTITY):
			p_body_xf = pxf as Transform3D
			has_p_body_xf = true
	# 3) 敌人粗筛 AABB：懒加载，只有存在己方/弹回子弹时才构建一次
	var enemy_broad: Array = []
	var enemy_broad_ready := false
	# 4) 敌人 hit_parts：本帧第一次真正打到该敌人时才取，之后本帧复用
	var enemy_parts: Dictionary = {}
	# 5) 拦截弹生成请求：遍历 items 期间不修改 items
	var pending_counters: Array = []

	for it in items:
		if not bool(it["alive"]):
			continue
		# 本帧刚由车顶/移动单位射出的弹丸先在炮口定位，下一帧与车体/玩家同步推进，
		# 避免出生帧立刻多走一帧 car_vel*dt 造成匀速直线横移必偏。
		if bool(it.get("defer_step", false)):
			it["defer_step"] = false
			var n0: Node3D = it["node"]
			if is_instance_valid(n0):
				var p0_cur: Vector3 = it["pos"]
				n0.global_position = p0_cur
				var v0_cur: Vector3 = it["vel"]
				if v0_cur.length() > 0.05 and String(it["kind"]) != "qi":
					n0.look_at(p0_cur + v0_cur, Vector3.UP)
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
		# ---------------- 弹回移动载具/零重力目标的光束：每帧跟踪目标瞬时载具参考系，
		# 消除车流过弯、爬坡、停靠制动、加减速造成的弹道漂移，保证弹反必中。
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
					if bool(it.get("shuriken", false)):
						node.rotate_object_local(Vector3.BACK, dt * 14.0)
					else:
						node.rotate_y(dt * 9.0)
				else:
					node.look_at(pos + v, Vector3.UP)

		if geometry != null:
			var terrain: Dictionary = geometry.raycast(prev, pos)
			if not terrain.is_empty():
				events.append({"kind": "wall", "pos": terrain["point"], "it": it})
				_kill(it)
				continue

		var bolt_r := float(it["radius"])
		# ---------------- 与玩家的刀相交 → 弹反
		# 刀的位置由弹反的「拦截规划」决定（player._plan_intercept 会把刀送到
		# 飞行物的必经之路上），所以这里只认真实刀身几何：刀真的在，才弹得回去。
		# 先做刀身扫掠粗筛：远离刀身的子弹不再进入毫秒级的 blade_blocks。
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			if guard_up and player.is_guard_up() and not blade_broad.is_empty():
				var prev_b: Vector3 = p_blade_xf * prev if has_p_blade_xf else prev
				if _segment_hits_blade(prev_b, pos, bolt_r, blade_broad) \
						and Combat.blade_blocks(player.rig, prev_b, pos, bolt_r):  # 格挡姿态下刀才弹反
					_reflect(it, player, events, pending_counters)
					guard_up = player.is_guard_up()
					continue

		# ---------------- 命中玩家
		if String(it["owner"]) == "enemy" and not bool(it["spent"]) and player != null and player.alive:
			var prev_p: Vector3 = p_body_xf * prev if has_p_body_xf else prev
			if not player_box_ready:
				player_box = _broad_aabb(player.rig)
				player_box_ready = true
			if _segment_aabb_overlaps(prev_p, pos, bolt_r, player_box):
				if not player_parts_ready:
					player_parts = player.rig.hit_parts() \
						if player.rig != null and player.rig.has_method("hit_parts") else []
					player_parts_ready = true
				var res: Dictionary = Hit.sweep_sphere_parts(prev_p, pos, bolt_r, player_parts)
				if bool(res.get("hit", false)):
					player.hurt(float(it["damage"]), res.get("normal", Vector3.UP),
						String(it.get("cause", "死于敌方单位")))
					events.append({"kind": "player_hit", "pos": pos, "it": it})
					_kill(it)
					continue

		# ---------------- 弹回后命中敌人
		if String(it["owner"]) == "player" and not bool(it["spent"]):
			if not enemy_broad_ready:
				enemy_broad = _build_enemy_broad(enemies, dt)
				enemy_broad_ready = true
			var hit_any := false
			for rec in enemy_broad:
				var e = rec[0]
				if e == null or not e.alive:
					continue
				var prev_e: Vector3 = (rec[4] as Transform3D) * prev if bool(rec[3]) else prev
				if not _segment_aabb_overlaps(prev_e, pos, bolt_r, rec[1]):
					continue
				var eid := int(rec[2])
				var parts = enemy_parts.get(eid)
				if parts == null:
					parts = e.hit_parts()
					enemy_parts[eid] = parts
				var r2: Dictionary = Hit.sweep_sphere_parts(prev_e, pos, bolt_r, parts)
				if bool(r2.get("hit", false)):
					var hit_pos := pos
					if in_cg:
						var exact_r := 0.08 if bool(it.get("shuriken", false)) else 0.04
						var em: Dictionary = DeathFracture.sweep_exact_mesh(e, prev_e, pos, exact_r)
						if bool(em.get("hit", false)):
							r2 = em
							hit_pos = em["point"] as Vector3
							it["pos"] = hit_pos
							if is_instance_valid(node):
								node.global_position = hit_pos
						else:
							var ec: Vector3 = e.center() if e.has_method("center") else ((e.rig as Node3D).global_position if e.get("rig") is Node3D else (e as Node3D).global_position)
							var vv: Vector3 = it["vel"]
							var vlen := vv.length()
							if not (vlen > 0.05 and (pos - ec).dot(vv) > 0.15 * vlen):
								continue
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
		var floor_y: float = float(arena.get("floor_y", 0.0))
		if pos.y < floor_y + 0.04 or _hits_wall(prev, pos, wall_segs):
			events.append({"kind": "wall", "pos": pos, "it": it})
			_kill(it)
			continue

	# ---------------- 拦截弹统一生成（遍历期间不改 items）
	for req in pending_counters:
		var archer = req["archer"]
		var tgt_it: Dictionary = req["target"]
		if archer == null or not is_instance_valid(archer) or archer.get("alive") != true:
			continue
		if not bool(tgt_it.get("alive", false)):
			continue
		var muzzle: Vector3 = req["muzzle"]
		var hvel: Vector3 = archer.current_velocity() if archer.has_method("current_velocity") else Vector3.ZERO
		var arrow := spawn_interceptor(muzzle, tgt_it, P.getf("archer.counter_speed"), hvel)
		events.append({"kind": "counter", "pos": muzzle, "it": arrow})

	# ---------------- 飞行物互撞（弹回的箭 vs 拦截箭）
	_pairwise(events)

	# 清理
	var kept: Array = []
	for it in items:
		if bool(it["alive"]):
			kept.append(it)
	items = kept
	return events


## 机体粗筛 AABB：优先用 rig 的真实判定件 broadphase；
## 没有该接口时退化为「位置 + 安全半径」的包围盒（只会更大，不会漏判）。
func _broad_aabb(rig) -> AABB:
	if rig == null:
		return AABB()
	if rig.has_method("hit_broadphase"):
		var bb: AABB = rig.hit_broadphase()
		if bb.size.length_squared() > 0.0:
			return bb
	if rig.has_method("combat_capsule"):
		var cap: Dictionary = rig.combat_capsule()
		var a: Vector3 = cap.get("a", Vector3.ZERO)
		var b: Vector3 = cap.get("b", a)
		var r: float = float(cap.get("r", 1.1)) + 0.2
		return AABB(a.min(b) - Vector3(r, r, r), (a.max(b) - a.min(b)) + Vector3(r, r, r) * 2.0)
	if rig.has_method("hit_parts"):
		var hp_list: Array = rig.hit_parts()
		if not hp_list.is_empty():
			var first_p: Dictionary = hp_list[0]
			var fa: Vector3 = first_p.get("a", Vector3.ZERO)
			var fb: Vector3 = first_p.get("b", fa)
			var fr: float = float(first_p.get("r", 1.0)) + 0.2
			var box := AABB(fa.min(fb) - Vector3(fr, fr, fr), (fa.max(fb) - fa.min(fb)) + Vector3(fr, fr, fr) * 2.0)
			for i in range(1, hp_list.size()):
				var p: Dictionary = hp_list[i]
				var pa: Vector3 = p.get("a", Vector3.ZERO)
				var pb: Vector3 = p.get("b", pa)
				var pr: float = float(p.get("r", 1.0)) + 0.2
				box = box.merge(AABB(pa.min(pb) - Vector3(pr, pr, pr), (pa.max(pb) - pa.min(pb)) + Vector3(pr, pr, pr) * 2.0))
			return box
	var c: Vector3 = (rig as Node3D).global_position + Vector3.UP * 1.8
	var rr := Vector3(2.8, 2.4, 2.8)
	return AABB(c - rr, rr * 2.0)


## 敌人粗筛 AABB 列表：[enemy, AABB, instance_id, has_frame_xf, frame_xf]。每帧只构建一次。
func _build_enemy_broad(enemies: Array, dt: float = 0.0) -> Array:
	var out: Array = []
	for e in enemies:
		if e == null or not e.alive:
			continue
		var bb: AABB = _broad_aabb(e.rig if e.get("rig") != null else null)
		if bb.size.length_squared() <= 0.0:
			continue
		var has_xf := false
		var frame_xf := Transform3D.IDENTITY
		if e.has_meta(&"deck"):
			var car = e.get_meta(&"deck")
			if car != null and is_instance_valid(car):
				if "curr_transform" in car and "prev_transform" in car:
					var cxf: Transform3D = car.curr_transform
					var pxf: Transform3D = car.prev_transform
					if not pxf.is_equal_approx(cxf):
						frame_xf = cxf * pxf.affine_inverse()
						has_xf = true
				elif "step_delta" in car:
					var sd: Vector3 = car.step_delta
					if sd.length_squared() > 1e-8:
						frame_xf = Transform3D(Basis.IDENTITY, sd)
						has_xf = true
		elif e.get("zero_g_mode") == true and e.get("zero_g_vel") is Vector3 and dt > 0.0:
			var zv: Vector3 = (e.get("zero_g_vel") as Vector3) * dt
			if zv.length_squared() > 1e-8:
				frame_xf = Transform3D(Basis.IDENTITY, zv)
				has_xf = true
		out.append([e, bb, e.get_instance_id(), has_xf, frame_xf])
	return out


## 刀身扫掠粗筛：用「刀轴胶囊」代替凸体组，**严格复刻** segment_vs_proxy_swept
## 的 3 个采样阶段（prev 相对段 / prev→mid / mid→cur），因此粗筛通过 ⇔ 深测
## 可能命中；粗筛不通过 ⇔ 深测必然不命中（胶囊完全包含所有 piece）。
## 相比「前后帧 AABB 的并集」，快刀扫掠时粗筛体积小一个量级。
func _build_blade_broadphase(rig) -> Dictionary:
	var proxy = rig.get("blade_proxy")
	if proxy == null or not (proxy is BladeProxy):
		return {}
	var pieces: Array = (proxy as BladeProxy).pieces
	if pieces.is_empty():
		return {}
	var span: Vector2 = (proxy as BladeProxy).span
	if span.y <= span.x:
		return {}
	# 刀身各 piece 距刀轴（本地 +Y）的最大径向距离：胶囊半径的保守上界。
	var r_loc := 0.0
	for piece in pieces:
		var ab: AABB = piece["aabb"]
		var mx := maxf(absf(ab.position.x), absf(ab.position.x + ab.size.x))
		var mz := maxf(absf(ab.position.z), absf(ab.position.z + ab.size.z))
		r_loc = maxf(r_loc, sqrt(mx * mx + mz * mz))
	var cur: Transform3D = rig.weapon_xf
	var prev: Transform3D = rig.weapon_prev_xf
	var has_prev := not prev.is_equal_approx(Transform3D.IDENTITY)
	if not has_prev:
		prev = cur
	# 原点跳变 > 8 时深测只认当前姿态（同 segment_vs_proxy_swept）
	var far: bool = prev.origin.distance_squared_to(cur.origin) > 64.0
	var mid: Transform3D = cur if (not has_prev or far) else BladeProxy._lerp_xf(prev, cur, 0.5)
	var scale := maxf(cur.basis.x.length(), maxf(cur.basis.y.length(), cur.basis.z.length()))
	var lo := Vector3(0.0, span.x, 0.0)
	var hi := Vector3(0.0, span.y, 0.0)
	return {
		"r": r_loc * scale,
		"two_stage": has_prev and not far,
		"m1": prev * cur.affine_inverse(),
		"pa": prev * lo, "pb": prev * hi,
		"ma": mid * lo, "mb": mid * hi,
		"ca": cur * lo, "cb": cur * hi,
	}


## 线段到线段最近距离的平方（纯标量，零 Dictionary 分配）。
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


## 子弹线段是否可能碰到刀身（按深测的采样阶段逐段做线-胶囊距离）。
## 半径留 1.0 世界单位的宽裕量：胶囊本身已含刀身宽度，再留 ~0.55m，
## 保证刀尖擦过、数值边界、扫掠插值误差都不会被粗筛误杀。
static func _segment_hits_blade(a: Vector3, b: Vector3, r: float, broad: Dictionary) -> bool:
	var rr: float = float(broad["r"]) + r + BLADE_BROAD_MARGIN
	var rr2 := rr * rr
	if not bool(broad["two_stage"]):
		return _seg_seg_dist_sq(a, b, broad["ca"], broad["cb"]) <= rr2
	if _seg_seg_dist_sq(a, (broad["m1"] as Transform3D) * b, broad["pa"], broad["pb"]) <= rr2:
		return true
	var midp := (a + b) * 0.5
	if _seg_seg_dist_sq(a, midp, broad["ma"], broad["mb"]) <= rr2:
		return true
	return _seg_seg_dist_sq(midp, b, broad["ca"], broad["cb"]) <= rr2


## 线段 AABB（按球半径外扩）与盒子是否相交。纯标量比较，零分配。
static func _segment_aabb_overlaps(a: Vector3, b: Vector3, r: float, box: AABB) -> bool:
	var pad := r + 0.02
	var lo := a.min(b) - Vector3(pad, pad, pad)
	var hi := a.max(b) + Vector3(pad, pad, pad)
	return not (lo.x > box.end.x or hi.x < box.position.x
		or lo.y > box.end.y or hi.y < box.position.y
		or lo.z > box.end.z or hi.z < box.position.z)


func _pairwise(events: Array) -> void:
	var n := items.size()
	if n < 2:
		return
	# 预计算每颗活跃弹的包围盒（含 r*1.8 碰撞裕度），内层先做纯标量 AABB 快筛，
	# 不重叠直接 continue —— 不再为 110 颗弹构造 5995 个中间 Dictionary。
	var bounds := PackedFloat32Array()
	bounds.resize(n * 6)
	for i in n:
		var it: Dictionary = items[i]
		if not bool(it["alive"]):
			continue
		var pad := float(it["radius"]) * 1.8
		var p0: Vector3 = it["prev"]
		var p1: Vector3 = it["pos"]
		var k := i * 6
		bounds[k] = minf(p0.x, p1.x) - pad
		bounds[k + 1] = maxf(p0.x, p1.x) + pad
		bounds[k + 2] = minf(p0.y, p1.y) - pad
		bounds[k + 3] = maxf(p0.y, p1.y) + pad
		bounds[k + 4] = minf(p0.z, p1.z) - pad
		bounds[k + 5] = maxf(p0.z, p1.z) + pad
	for i in n:
		var a: Dictionary = items[i]
		if not bool(a["alive"]):
			continue
		var ka := i * 6
		var a_minx := bounds[ka]
		var a_maxx := bounds[ka + 1]
		var a_miny := bounds[ka + 2]
		var a_maxy := bounds[ka + 3]
		var a_minz := bounds[ka + 4]
		var a_maxz := bounds[ka + 5]
		for j in range(i + 1, n):
			var b: Dictionary = items[j]
			if not bool(b["alive"]):
				continue
			if bool(a["spent"]) and bool(b["spent"]):
				continue
			var a_int := bool(a.get("interceptor", false))
			var b_int := bool(b.get("interceptor", false))
			# 同阵营普通飞行物不互撞；弹回敌人的光束只会被真正的拦截弹拦截，不会被同车另一台哨卫的普通齐射弹意外撞掉。
			if not a_int and not b_int:
				if String(a["owner"]) == String(b["owner"]):
					continue
				if a.has("refl_target") or b.has("refl_target"):
					continue
			var kb := j * 6
			if a_maxx < bounds[kb] or bounds[kb + 1] < a_minx \
					or a_maxy < bounds[kb + 2] or bounds[kb + 3] < a_miny \
					or a_maxz < bounds[kb + 4] or bounds[kb + 5] < a_minz:
				continue
			var res: Dictionary = Hit.sphere_pair(a["prev"], a["pos"], float(a["radius"]) * 1.8,
				b["prev"], b["pos"], float(b["radius"]) * 1.8)
			if bool(res.get("hit", false)):
				_clash(a, b, res)
				events.append({"kind": "clash", "pos": res.get("point", a["pos"])})


## 双箭相撞：失去力量、乱飞、不再能造成伤害
## 火花只在 main.gd 的 "clash" 事件里播一次（这里再播会和上层重复）。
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
				rm.set_shader_parameter("energy", 2.4)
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
	# 只登记请求，由 step() 在遍历结束后统一生成，绝不在遍历中改 items。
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
