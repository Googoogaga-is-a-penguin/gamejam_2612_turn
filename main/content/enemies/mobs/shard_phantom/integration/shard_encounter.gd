extends "res://src/game/encounter_unit.gd"

const Model = preload("res://team/shard/scripts/character.gd")
const DeathFracture = preload("res://core/death_fracture.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const SimRng = preload("res://core/sim_rng.gd")
const SCALE := 1.5 / 0.547
const U := 1.0 / 0.547
const BODY_RADIUS := 0.72

var anchor_index := 0
var _destination := -1
var _has_target := false
var _target_pos := Vector3.ZERO
var _phase_t := 0.0
var _phase_cd := 0.65
var _attack_cd := 1.1
var _shot_pending := false
var _rebase_pending := false
var _death_warmed := false
var zero_g_mode := false
var _active_shards: Array = []
var slot_idx: int = -1
var rng_state: int = 0x54A4D947
var last_causal_action_id: int = 0
var last_causal_kind: StringName = &""


func set_causal_hit(action_id: int, ckind: StringName) -> void:
	last_causal_action_id = action_id
	last_causal_kind = ckind


func _on_respawn() -> void:
	_destination = -1
	_has_target = false
	_target_pos = Vector3.ZERO
	_phase_t = 0.0
	_phase_cd = 0.65
	_attack_cd = 1.1
	_shot_pending = false
	_rebase_pending = false
	_death_warmed = false
	_active_shards.clear()
	rng_state = SimRng.seed_for(0x54A4D947, maxi(slot_idx, 0))
	last_causal_action_id = 0
	last_causal_kind = &""
	if rig != null and rig.has_method("reset_encounter"):
		rig.reset_encounter()


func _ready() -> void:
	enemy_id = "shard_phantom"
	kind = "phase"
	display_name = "MX-04"
	weapon_name = "能量手里剑"
	set_health(P.getf("mob.hp"))
	rig = Model.new()
	rig.scale = Vector3.ONE * SCALE
	rig.encounter_projectile = true
	add_child(rig)
	rig.set_process(false)


var _guard_broken := 0.0


func break_guard(_source: Vector3) -> void:
	_guard_broken = 1.2


func blocks_when_seen() -> bool:
	return _guard_broken <= 0.0


## 视野内近战格挡：发射格挡能量弹挡开玩家的刀
func on_seen_block(source: Vector3) -> void:
	var origin := center()
	var target := source + Vector3.UP * 1.4
	if Fx != null:
		Fx.beam(origin, target, 0.14, Color(1.0, 0.56, 0.18), 0.14)
		Fx.spark(target, (origin - target).normalized(), 1.15)
		Fx.clang(target, (origin - target).normalized())
	Snd.play_at("ping", origin, {"gain": 1.0, "rate": 1.4, "prio": 3})


func hurt(amount: float, normal := Vector3.UP, _knock := 0.0) -> void:
	if not _has_target and rig.is_assembled():
		if last_causal_action_id == 0 and player != null and player.rig != null and player.rig.in_hit_window():
			var aid_v: Variant = player.get("active_action_id")
			var aid := int(aid_v) if aid_v != null else 0
			if aid > 0:
				set_causal_hit(aid, &"slash")
				set_meta(&"causal_action_id", aid)
				set_meta(&"causal_kind", &"slash")
		super.hurt(amount, normal, 0.0)


func ground_position() -> Vector3:
	if zero_g_mode:
		return rig.global_position
	var body: Vector3 = rig.rig.global_position
	return Vector3(body.x, rig.global_position.y, body.z)


func center() -> Vector3:
	if not _has_target and rig != null and rig.is_assembled():
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return bs["center"]
	return ground_position() + Vector3.UP * 2.4


func mark_radius() -> float:
	if not _has_target and rig != null and rig.is_assembled():
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return float(bs["radius"])
	return super.mark_radius()


func is_in_view(camera: Camera3D) -> bool:
	return not _has_target and rig != null and rig.is_assembled() and rig.body_in_view(camera)


func body_radius() -> float:
	return BODY_RADIUS if (not _has_target and rig != null and rig.is_assembled()) else 0.0


func body_height() -> float:
	return 5.05


func push_aside(delta_xz: Vector3) -> Vector3:
	if not alive or zero_g_mode or _has_target or rig == null or not rig.is_assembled():
		return Vector3.ZERO
	var flat := Vector3(delta_xz.x, 0.0, delta_xz.z)
	if flat.length_squared() < 1e-8:
		return Vector3.ZERO
	var from: Vector3 = rig.global_position
	var goal := from + flat * 0.55
	var nav = level.get("nav") if level != null else null
	if nav != null and nav.has_method("can_stand") and nav.has_method("support_at"):
		var sy: float = nav.support_at(Vector3(goal.x, from.y + 4.0, goal.z), from.y + 4.0)
		if sy < -INF * 0.5:
			return Vector3.ZERO
		goal.y = sy
		if not nav.can_stand(goal, 1.1):
			return Vector3.ZERO
	elif level != null and level.has_method("clamp_enemy_position"):
		goal = level.clamp_enemy_position(goal, scale_factor)
	rig.global_position = goal
	return (goal - from).slide(Vector3.UP)


func hit_parts() -> Array:
	if not _has_target and rig.is_assembled():
		return rig.body_colliders()
	return []


func _poll_shard_impacts() -> void:
	if _active_shards.is_empty():
		return
	var kept: Array = []
	for s_it in _active_shards:
		if s_it is Dictionary and bool(s_it.get("alive", false)):
			kept.append(s_it)
		elif s_it is Dictionary:
			Snd.play_at("arrow_hit", s_it.get("pos", center()), {"gain": 0.95, "rate": 1.15, "prio": 3})
	_active_shards = kept


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	_poll_shard_impacts()
	if not alive:
		finish_death(dt)
		return
	_guard_broken = maxf(0.0, _guard_broken - dt)
	_phase_cd = maxf(0.0, _phase_cd - dt)
	_attack_cd = maxf(0.0, _attack_cd - dt)
	if _has_target:
		_phase_t -= dt
		if _phase_t <= 0.0:
			_has_target = false
			_destination = -1
			_avoid_player_before_reform()
			rig.reform()
			_rebase_pending = true
			_phase_cd = 7.6 if zero_g_mode else 2.6
		rig._process(dt)
		return
	if _rebase_pending and rig.is_assembled():
		rig.rebase_encounter()
		_rebase_pending = false
	if not _death_warmed and rig != null and rig.is_assembled():
		_death_warmed = true
		DeathFracture.prepare(self, rig)
	if rig.current_anim == "attack" and not _shot_pending and rig.anim_time() >= rig.anim_duration() - 0.001:
		rig.play_anim("idle")
	if player != null and player.alive and level.state == "fight" and rig.is_assembled():
		var at: Vector3 = player.rig.global_position
		rig.encounter_target = at + Vector3.UP * 1.8
		var direction: Vector3 = (at - ground_position()).slide(Vector3.UP)
		if direction.length_squared() > 0.01:
			rig.rotation.y = rotate_toward(rig.rotation.y, atan2(direction.x, direction.z), dt * 5.5)
		if rig.current_anim != "attack":
			var dist_p: float = (at - ground_position()).length()
			var too_far: bool = dist_p > (110.0 if zero_g_mode else 26.0)
			if _phase_cd <= 0.0 and (level.phase_visible(self) or too_far):
				var res: Dictionary = choose_dynamic_phase_target()
				if bool(res.get("ok", false)):
					_begin_disperse(res["pos"] as Vector3)
				else:
					_phase_cd = 0.45
			if not _has_target and _attack_cd <= 0.0 and (dist_p < (180.0 if zero_g_mode else 24.0)) and _has_clear_shot(center(), at + Vector3.UP * 1.8):
				rig.play_anim("attack")
				_attack_cd = 2.0
				_shot_pending = true
				Snd.play_at("qi", center(), {"gain": 0.9, "rate": 1.35, "prio": 3})
		elif _shot_pending and rig.anim_time() >= float(rig._attack_moments()[2]):
			_shot_pending = false
			var muzzle: Transform3D = rig._compute_muzzle(float(rig._attack_moments()[2]))
			var origin: Vector3 = muzzle.origin
			var aim := at + Vector3.UP * 1.8
			if _has_clear_shot(origin, aim):
				var shot: Dictionary = projectiles.spawn_shard(origin, (aim - origin).normalized(),
					P.getf("archer.arrow_speed") * 0.7, P.getf("archer.arrow_damage"), self)
				var fly_snd := int(shot.get("snd", 0))
				if fly_snd != 0:
					Snd.set_gain(fly_snd, 1.15)
				_active_shards.append(shot)
				Snd.play_at("laser", origin, {"gain": 1.15, "rate": 1.45, "prio": 3})
				Snd.play_at("swing_light", origin, {"gain": 0.95, "rate": 1.25, "prio": 3})
	rig._process(dt)


func _avoid_player_before_reform() -> void:
	if rig == null or player == null or not player.alive or player.rig == null:
		return
	var ppos: Vector3 = player.rig.global_position
	var min_sep := ActorSep.PLAYER_RADIUS + BODY_RADIUS
	var adjusted := false
	if zero_g_mode:
		var offset := _target_pos - ppos
		if offset.length() < min_sep:
			var dir3 := offset.normalized() if offset.length_squared() > 1e-6 else Vector3.BACK
			_target_pos = ppos + dir3 * (min_sep + 0.25)
			adjusted = true
	else:
		var flat := Vector2(_target_pos.x - ppos.x, _target_pos.z - ppos.z)
		if ActorSep.vertical_overlaps(_target_pos, body_height(), ppos, ActorSep.PLAYER_HEIGHT) and flat.length() < min_sep:
			var base_dir := Vector3(flat.x, 0.0, flat.y).normalized() if flat.length_squared() > 1e-6 else Vector3.BACK
			var nav = level.get("nav") if level != null else null
			var has_nav: bool = nav != null and nav.has_method("can_stand") and nav.has_method("support_at")
			var r_try := min_sep + 0.25
			for deg in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
				var dir := base_dir.rotated(Vector3.UP, deg_to_rad(float(deg)))
				var cand := Vector3(ppos.x + dir.x * r_try, _target_pos.y, ppos.z + dir.z * r_try)
				if has_nav:
					var sy: float = nav.support_at(Vector3(cand.x, ppos.y + 4.0, cand.z), ppos.y + 4.0)
					if sy < -INF * 0.5:
						continue
					cand.y = sy
					if not nav.can_stand(cand, 1.1):
						continue
				_target_pos = cand
				adjusted = true
				break
			if not adjusted:
				_target_pos = Vector3(ppos.x + base_dir.x * r_try, _target_pos.y, ppos.z + base_dir.z * r_try)
				adjusted = true
	if adjusted:
		rig.global_position.y = _target_pos.y
		var lp: Vector3 = rig.global_transform.affine_inverse() * _target_pos
		rig._home_xz = Vector2(lp.x, lp.z)
		rig._home_y = lp.y


func _begin_disperse(target_pos: Vector3) -> void:
	_has_target = true
	_target_pos = target_pos
	_destination = 0
	_shot_pending = false
	rig.disperse_to(target_pos)
	_phase_t = rig.anim_duration() * (1.72 if zero_g_mode else 0.86)
	Snd.play_at("ping", center(), {"gain": 0.45})


func hud_alert(target: PlayerUnit) -> bool:
	if not _shot_pending or rig.current_anim != "attack":
		return false
	var aim: Vector3 = target.rig.global_position + Vector3.UP * 1.8
	return float(rig._attack_moments()[2]) - rig.anim_time() <= 0.28 and _has_clear_shot(center(), aim)


## 视野内不可被远程命中：玩家弹反它的手里剑出手瞬间，若它仍在画面里，
## 立刻散开瞬移到玩家后方 120° 扇形内能无遮挡打中玩家的任意合法三维点。
func phase_evade() -> bool:
	if not alive or _has_target or level == null or arena.is_empty():
		return false
	if not level.phase_visible(self):
		return false
	var res: Dictionary = choose_dynamic_phase_target()
	if not bool(res.get("ok", false)):
		return false
	_begin_disperse(res["pos"] as Vector3)
	_phase_cd = 7.6 if zero_g_mode else 2.6
	return true


## 全关卡通用动态 3D 选点（不依赖预制锚点）：
##   1) 玩家视线后方 120° 扇形（零重力为 3D 120° 锥角）；
##   2) 距离玩家严格 > 5m，且在可攻击范围内，不要求必须在地面上（可悬浮）；
##   3) 严格门禁：与玩家连线无遮挡（确保到达后能直接打中玩家），且不嵌墙/不卡掩体/不越界/不重叠；
##   4) 在全部通过门禁的合法点中，取（距玩家距离 + 距最近其他存活 Shard Phantom 距离）最大值。
func choose_dynamic_phase_target() -> Dictionary:
	if player == null or player.rig == null or level == null or arena.is_empty():
		return {"ok": false}
	var ppos: Vector3 = player.rig.global_position
	var player_aim: Vector3 = ppos + Vector3.UP * 1.8

	var fwd: Vector3 = -player.rig.global_basis.z
	if level.get("cam") != null:
		var c = level.get("cam")
		fwd = c.forward() if zero_g_mode else c.flat_forward()
	if not zero_g_mode:
		fwd = fwd.slide(Vector3.UP)
	if fwd.length_squared() < 1e-5:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var back: Vector3 = -fwd
	var right_vec: Vector3 = back.cross(Vector3.UP)
	if right_vec.length_squared() < 1e-5:
		right_vec = Vector3.RIGHT
	else:
		right_vec = right_vec.normalized()
	var up_vec: Vector3 = right_vec.cross(back).normalized()

	# 收集其余存活 Shard Phantom 的当前位置或正在飞往的目标位置
	var other_positions: Array[Vector3] = []
	if level.get("enemies") is Array:
		for other in level.get("enemies"):
			if other == self or other == null or not is_instance_valid(other) or other.get("alive") != true:
				continue
			if String(other.get("kind")) != "phase" and String(other.get("enemy_id")) != "shard_phantom":
				continue
			if other.get("_has_target") == true:
				other_positions.append(other.get("_target_pos") as Vector3)
			else:
				other_positions.append(other.ground_position())

	var bounds: AABB = arena.get("bounds", AABB())
	var has_bounds: bool = bounds.size.length_squared() > 1.0
	var floor_y: float = float(arena.get("floor_y", 0.0))
	var ceil_h: float = float(arena.get("ceiling", 0.0))
	var nav = level.get("nav")
	var has_nav: bool = nav != null and nav.has_method("support_at") and nav.has_method("can_stand")
	var min_dist_u: float = 10.0 * U if zero_g_mode else 5.0 * U

	var radii_m: Array = [14.0, 24.0, 36.0, 48.0] if zero_g_mode else [5.4, 7.2, 9.6, 12.0]
	var yaw_degs: Array = [-56.0, -37.0, -18.0, 0.0, 18.0, 37.0, 56.0]
	var elevs: Array = [-32.0, 0.0, 32.0] if zero_g_mode else [0.0]

	var best_pos := Vector3.ZERO
	var best_score := -INF
	var found := false

	for rm_v in radii_m:
		var r_u: float = float(rm_v) * U
		for ydeg_v in yaw_degs:
			var yrad: float = deg_to_rad(float(ydeg_v))
			for ev_v in elevs:
				var ev: float = float(ev_v)
				var cand: Vector3
				if zero_g_mode:
					var prad: float = deg_to_rad(ev)
					var dir3: Vector3 = (back * cos(yrad) * cos(prad) + right_vec * sin(yrad) * cos(prad) + up_vec * sin(prad)).normalized()
					if dir3.dot(back) < 0.5:
						continue
					cand = ppos + dir3 * r_u
				else:
					var hdir: Vector3 = (back * cos(yrad) + right_vec * sin(yrad)).normalized()
					var cx: float = ppos.x + hdir.x * r_u
					var cz: float = ppos.z + hdir.z * r_u
					var cy: float = floor_y
					if has_nav:
						var support_y: float = nav.support_at(Vector3(cx, ppos.y + 4.0, cz), ppos.y + 4.0)
						if support_y < -INF * 0.5:
							continue
						cy = support_y
					if ceil_h > 0.1 and cy > ceil_h - 4.2:
						continue
					cand = Vector3(cx, cy, cz)
					if has_bounds and cand.y > bounds.end.y - 4.2:
						continue
					if has_nav and not nav.can_stand(cand, 1.1):
						continue

				# 门禁 1：距离玩家严格大于 5m，且不贴近当前位置
				var d_player: float = cand.distance_to(ppos)
				if d_player <= min_dist_u:
					continue
				if cand.distance_to(ground_position()) < 3.0:
					continue

				# 门禁 2：不与其他存活 Shard Phantom 重叠
				var min_other: float = INF
				var too_close_other := false
				for op in other_positions:
					var d_o: float = cand.distance_to(op)
					if d_o < 3.5:
						too_close_other = true
						break
					min_other = minf(min_other, d_o)
				if too_close_other:
					continue
				var d_others: float = 0.0 if other_positions.is_empty() else min_other

				# 门禁 3：不越界、不嵌入任何墙体/实体方块/掩体/星舰船壳
				if not _point_is_free(cand, bounds, has_bounds):
					continue

				# 门禁 4（硬性）：到达点与玩家连线必须完全无遮挡（确保可以打中玩家）
				var shot_origin: Vector3 = cand + Vector3.UP * 2.4
				if not _has_clear_shot(shot_origin, player_aim):
					continue

				var score: float = d_player + d_others
				if score > best_score:
					best_score = score
					best_pos = cand
					found = true

	if found:
		return {"ok": true, "pos": best_pos}
	return {"ok": false}


func _point_is_free(pos: Vector3, bounds: AABB, has_bounds: bool) -> bool:
	var pad := 1.45
	if has_bounds:
		if pos.x < bounds.position.x + pad or pos.x > bounds.end.x - pad 				or pos.z < bounds.position.z + pad or pos.z > bounds.end.z - pad 				or pos.y < bounds.position.y - 0.1 or pos.y > bounds.end.y - 3.6:
			return false
	var body_lo := pos + Vector3.UP * 0.4
	var body_hi := pos + Vector3.UP * 3.2
	var body_mid := pos + Vector3.UP * 1.8

	for s_v in arena.get("solids", []):
		if s_v is AABB:
			var sa: AABB = s_v as AABB
			var b := AABB(sa.position - Vector3(1.2, 0.0, 1.2), sa.size + Vector3(2.4, 0.0, 2.4))
			if b.has_point(body_lo) or b.has_point(body_mid) or b.has_point(body_hi):
				return false
	for sb_v in arena.get("solid_boxes", []):
		if sb_v is AABB:
			var sb: AABB = sb_v as AABB
			var b2 := AABB(sb.position - Vector3(1.2, 0.0, 1.2), sb.size + Vector3(2.4, 0.0, 2.4))
			if b2.has_point(body_lo) or b2.has_point(body_mid) or b2.has_point(body_hi):
				return false
	for bb in arena.get("building_boxes", []):
		if bb is Dictionary:
			var b3 := AABB(
				Vector3(float(bb["cx"]) - float(bb["hx"]) - 1.4, float(bb["y0"]), float(bb["cz"]) - float(bb["hz"]) - 1.4),
				Vector3(float(bb["hx"]) * 2.0 + 2.8, float(bb["y1"]) - float(bb["y0"]), float(bb["hz"]) * 2.0 + 2.8)
			)
			if b3.has_point(body_lo) or b3.has_point(body_mid) or b3.has_point(body_hi):
				return false
	for c in arena.get("cover", []):
		var cy0: float = float(c.get("y0", 0.0))
		var ch: float = float(c.get("h", 4.0))
		if body_hi.y < cy0 or body_lo.y > cy0 + ch:
			continue
		var cc: Vector3 = c["c"]
		var cr: float = float(c["r"]) + 1.35
		if Vector2(pos.x - cc.x, pos.z - cc.z).length_squared() < cr * cr:
			return false
	for hb_v in arena.get("hull_boxes", []):
		if (hb_v as AABB).grow(2.2).has_point(body_mid):
			return false
	if zero_g_mode and arena.has("hull_boxes"):
		# 太空关额外避开主船体楔形（y > dorsal_y + 12m）
		var z_m: float = pos.z * 0.547
		if z_m >= -1510.0 and z_m <= 1510.0:
			var t_z: float = clampf((1500.0 - z_m) / 3000.0, 0.0, 1.0)
			var hw_m: float = lerpf(24.0, 680.0, t_z)
			if absf(pos.x * 0.547) <= hw_m + 6.0 and pos.y * 0.547 <= lerpf(0.0, 42.0, t_z) + 10.0:
				return false
	var geom = level.get("geometry")
	if geom != null and geom.has_method("segment_clear"):
		# 扫掠球半径为 0.90，起点需高于脚底 >0.90 才不会向下穿进脚下地面/屋面
		if not geom.segment_clear(pos + Vector3.UP * 1.05, body_hi, 0.90):
			return false
	return true


func _has_clear_shot(a: Vector3, b: Vector3) -> bool:
	if level != null and level.has_method("melee_clear"):
		if not level.melee_clear(a, b):
			return false
	var geom = level.get("geometry") if level != null else null
	if geom != null and geom.has_method("segment_clear"):
		if not geom.segment_clear(a, b, 0.22):
			return false
	# 检验 arena["walls"] 2D 墙体线段
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	for w in arena.get("walls", []):
		if _segs_intersect_2d(a2, b2, w["a"], w["b"]):
			return false
	# 检验 arena["solid_boxes"] 与 arena["building_boxes"] 3D 实体挡墙
	for sb_v in arena.get("solid_boxes", []):
		if sb_v is AABB and (sb_v as AABB).intersects_segment(a, b) != null:
			return false
	for bb in arena.get("building_boxes", []):
		if bb is Dictionary:
			var b3 := AABB(
				Vector3(float(bb["cx"]) - float(bb["hx"]), float(bb["y0"]), float(bb["cz"]) - float(bb["hz"])),
				Vector3(float(bb["hx"]) * 2.0, float(bb["y1"]) - float(bb["y0"]), float(bb["hz"]) * 2.0)
			)
			if b3.intersects_segment(a, b) != null:
				return false
	return true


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


## 保留旧接口兼容（供关卡外部调试调用）
func pick_behind_anchor(choices: Array[int]) -> int:
	return choices[0] if not choices.is_empty() else -1
