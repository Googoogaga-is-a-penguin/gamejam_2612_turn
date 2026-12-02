extends "res://src/game/encounter_unit.gd"

const Model = preload("res://team/shard/scripts/character.gd")
const DeathFracture = preload("res://core/death_fracture.gd")
const SCALE := 1.5 / 0.547

var anchor_index := 0
var _destination := -1
var _phase_t := 0.0
var _phase_cd := 0.65
var _attack_cd := 1.1
var _shot_pending := false
var _rebase_pending := false
var _death_warmed := false
var zero_g_mode := false


func _on_respawn() -> void:
	_destination = -1
	_phase_t = 0.0
	_phase_cd = 1.0e9 if has_meta(&"deck") else 0.65
	_attack_cd = 1.1
	_shot_pending = false
	_rebase_pending = false
	_death_warmed = false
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
	Snd.play_at("ping", origin, {"gain": 0.65, "rate": 1.4})


func hurt(amount: float, normal := Vector3.UP, _knock := 0.0) -> void:
	if _destination < 0 and rig.is_assembled():
		super.hurt(amount, normal, 0.0)


func ground_position() -> Vector3:
	if zero_g_mode:
		return rig.global_position
	var body: Vector3 = rig.rig.global_position
	return Vector3(body.x, rig.global_position.y, body.z)


func center() -> Vector3:
	return ground_position() + Vector3.UP * 2.4


func hit_parts() -> Array:
	# Multi-cilindro real del phantom (esqueleto + módulos por articulación).
	if _destination < 0 and rig.is_assembled():
		return rig.body_colliders()
	return []


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	if not alive:
		finish_death(dt)
		return
	_guard_broken = maxf(0.0, _guard_broken - dt)
	_phase_cd = maxf(0.0, _phase_cd - dt)
	_attack_cd = maxf(0.0, _attack_cd - dt)
	if _destination >= 0:
		_phase_t -= dt
		if _phase_t <= 0.0:
			anchor_index = _destination
			_destination = -1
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
		var local_dir: Vector3 = (global_transform.basis.inverse() * (at - ground_position())).slide(Vector3.UP)
		if local_dir.length_squared() > 0.01:
			rig.rotation.y = rotate_toward(rig.rotation.y, atan2(local_dir.x, local_dir.z), dt * 7.5)
		if rig.current_anim != "attack":
			var next := -1
			var dist_p := (at - ground_position()).length()
			var same_zone := zero_g_mode or absf(at.y - ground_position().y) <= 18.0
			var too_far := same_zone and dist_p > (110.0 if zero_g_mode else 38.0)
			if _phase_cd <= 0.0 and (level.phase_visible(self) or too_far):
				next = level.choose_phase_point(self)
			if next >= 0:
				_destination = next
				_shot_pending = false
				rig.disperse_to(arena["anchors"][next])
				_phase_t = rig.anim_duration() * (1.72 if zero_g_mode else 0.86)
				Snd.play_at("ping", center(), {"gain": 0.45})
			else:
				var max_range := 180.0 if zero_g_mode else (72.0 if has_meta(&"deck") else 24.0)
				var gap_dist := (at - ground_position()).length() if zero_g_mode else direction.length()
				if _attack_cd <= 0.0 and gap_dist < max_range and level.melee_clear(center(), at + Vector3.UP * 1.8):
					rig.play_anim("attack")
					_attack_cd = 2.0
					_shot_pending = true
		elif _shot_pending and rig.anim_time() >= float(rig._attack_moments()[2]):
			_shot_pending = false
			var muzzle: Transform3D = rig._compute_muzzle(float(rig._attack_moments()[2]))
			var origin: Vector3 = muzzle.origin
			var aim := at + Vector3.UP * 1.8
			var car_vel := Vector3.ZERO
			if has_meta(&"deck"):
				var deck_car = get_meta(&"deck")
				if deck_car != null and is_instance_valid(deck_car) and "world_velocity" in deck_car:
					car_vel = deck_car.world_velocity
			var pvel: Vector3 = player.measured_velocity if player.get("measured_velocity") is Vector3 else Vector3.ZERO
			var rel_vel := pvel - car_vel
			var shuriken_speed := P.getf("archer.arrow_speed") * 0.7
			var tof := clampf(origin.distance_to(aim) / maxf(shuriken_speed, 1.0), 0.0, 1.8)
			var lead_aim := aim + rel_vel * tof
			if level.melee_clear(origin, aim):
				var shot: Dictionary = projectiles.spawn_shard(origin, (lead_aim - origin).normalized(),
					shuriken_speed, P.getf("archer.arrow_damage"), self)
				if car_vel.length_squared() > 0.01:
					shot["vel"] = (shot["vel"] as Vector3) + car_vel
					shot["speed0"] = (shot["vel"] as Vector3).length()
				Snd.play_at("swing_light", origin, {"gain": 0.44})
	rig._process(dt)


func hud_alert(target: PlayerUnit) -> bool:
	if not _shot_pending or rig.current_anim != "attack":
		return false
	var aim: Vector3 = target.rig.global_position + Vector3.UP * 1.8
	return float(rig._attack_moments()[2]) - rig.anim_time() <= 0.28 and level.melee_clear(center(), aim)


## 视野内不可被远程命中：玩家弹反它的手里剑出手瞬间，若它仍在画面里，
## 立刻散开瞬移到另一个相位锚点（弹丸由 projectiles._reflect 消毁）。
## 返回 true = 已触发瞬移；false = 不在视野 / 无可用锚点 / 已在位移中。
func phase_evade() -> bool:
	if not alive or _destination >= 0 or level == null or arena.is_empty():
		return false
	if not level.phase_visible(self):
		return false
	var next: int = level.choose_phase_point(self)
	if next < 0:
		return false
	_destination = next
	_shot_pending = false
	rig.disperse_to(arena["anchors"][next])
	_phase_t = rig.anim_duration() * (1.72 if zero_g_mode else 0.86)
	_phase_cd = 7.6 if zero_g_mode else 2.6
	Snd.play_at("ping", center(), {"gain": 0.45})
	return true


## 全关卡通用瞬移选点：
##   1) 自动排除已被其他存活 Shard Phantom 占据或作为目标的锚点，杜绝多怪重叠；
##   2) 优先在玩家视线后方 120° 锥角内、且处于合理交战距离上限内的候选点中，
##      选取（距玩家距离 + 距最近其他 Shard Phantom 距离）最大的锚点；
##   3) 若玩家背靠墙体/楼顶边缘导致后方 120° 无合法点，优先选交战距离内最偏向后方且远离同伴的点，
##      避免因距离过远引发反复瞬移。
func pick_behind_anchor(choices: Array[int]) -> int:
	if choices.is_empty():
		return -1
	if player == null or player.rig == null or arena.is_empty():
		return choices[0]
	var anchors: Array = arena.get("anchors", [])
	var ppos: Vector3 = player.rig.global_position
	var fwd: Vector3 = -player.rig.global_basis.z
	if level != null and level.get("cam") != null:
		var c = level.get("cam")
		fwd = c.forward() if zero_g_mode else c.flat_forward()
	if not zero_g_mode:
		fwd = fwd.slide(Vector3.UP)
	if fwd.length_squared() < 1e-5:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var back: Vector3 = -fwd

	# 收集其余存活 Shard Phantom 的当前/目标位置与已占用锚点索引
	var other_positions: Array[Vector3] = []
	var occupied_indices: Dictionary = {}
	if level != null and level.get("enemies") is Array:
		for other in level.get("enemies"):
			if other == self or other == null or not is_instance_valid(other) or not bool(other.get("alive")):
				continue
			if String(other.get("kind")) != "phase" and String(other.get("enemy_id")) != "shard_phantom":
				continue
			var oidx: int = int(other.get("anchor_index")) if other.get("anchor_index") != null else -1
			var odest: int = int(other.get("_destination")) if other.get("_destination") != null else -1
			if oidx >= 0:
				occupied_indices[oidx] = true
			if odest >= 0 and odest < anchors.size():
				occupied_indices[odest] = true
				other_positions.append(anchors[odest])
			else:
				other_positions.append(other.ground_position())

	var max_combat_dist: float = 95.0 if zero_g_mode else 36.0
	var cos_half_cone: float = 0.5  # cos(60°) -> 玩家后方 120° 锥角

	var best_behind_in := -1
	var best_behind_in_score := -INF
	var best_behind_any := -1
	var best_behind_any_score := -INF
	var best_fallback_in := -1
	var best_fallback_in_score := -INF
	var best_closest := -1
	var best_closest_dist := INF

	for idx in choices:
		if idx < 0 or idx >= anchors.size():
			continue
		if occupied_indices.has(idx):
			continue
		var pos: Vector3 = anchors[idx]
		var to_c: Vector3 = pos - ppos
		var d_player: float = to_c.length()
		var dir_check: Vector3 = to_c if zero_g_mode else to_c.slide(Vector3.UP)
		var align: float = dir_check.normalized().dot(back) if dir_check.length_squared() > 1e-5 else -1.0

		var d_others: float = 0.0
		if not other_positions.is_empty():
			var min_other: float = INF
			for op in other_positions:
				min_other = minf(min_other, pos.distance_to(op))
			d_others = min_other

		var score: float = d_player + d_others
		var in_range := d_player <= max_combat_dist

		if align >= cos_half_cone:
			if in_range and score > best_behind_in_score:
				best_behind_in_score = score
				best_behind_in = idx
			if score > best_behind_any_score:
				best_behind_any_score = score
				best_behind_any = idx
		if in_range:
			var fb_score: float = align * 12.0 + d_others * 0.5 + d_player * 0.25
			if fb_score > best_fallback_in_score:
				best_fallback_in_score = fb_score
				best_fallback_in = idx
		if d_player < best_closest_dist:
			best_closest_dist = d_player
			best_closest = idx

	if best_behind_in >= 0:
		return best_behind_in
	if best_fallback_in >= 0:
		return best_fallback_in
	if best_behind_any >= 0:
		return best_behind_any
	return best_closest
