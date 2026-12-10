extends "res://src/game/encounter_unit.gd"

const Model = preload("res://team/shard/scripts/character.gd")
const DeathFracture = preload("res://core/death_fracture.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const SimRng = preload("res://core/sim_rng.gd")
const SimEnemyCore = preload("res://core/sim_enemy_core.gd")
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
var _sim_state: Dictionary = {}
var _sim_env: Dictionary = {}
var _sim_peers: Array = []
var _sim_params: Dictionary = {}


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
	_death_warmed = has_meta(&"death_template")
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


func set_dormant_hidden(hide_it: bool) -> void:
	visible = not hide_it
	if rig != null and is_instance_valid(rig) and rig.has_method("set_dormant_hidden"):
		rig.set_dormant_hidden(hide_it)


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


func apply_separation_pos(desired_gp: Vector3) -> Vector3:
	if not alive or zero_g_mode or _has_target or rig == null or not rig.is_assembled():
		return ground_position()
	var from := ground_position()
	var goal := Vector3(desired_gp.x, from.y, desired_gp.z)
	var nav = level.get("nav") if level != null else null
	if nav != null and nav.has_method("can_stand") and nav.has_method("support_at"):
		var sy: float = nav.support_at(Vector3(goal.x, from.y + 1.4, goal.z), from.y + 1.4)
		if sy < -INF * 0.5 or absf(sy - from.y) > 0.85 or not nav.can_stand(Vector3(goal.x, sy, goal.z), 0.95):
			return from
		goal.y = sy
	elif level != null and level.has_method("sentinel_ground_move"):
		var moved: Variant = level.sentinel_ground_move(from, goal)
		if moved is Vector3 and (moved as Vector3).is_finite():
			goal = moved as Vector3
	elif level != null and level.has_method("clamp_enemy_position"):
		var clamped: Vector3 = level.clamp_enemy_position(goal, scale_factor)
		goal = clamped if clamped.is_finite() else from
	if player != null and player.alive and player.rig != null:
		goal = ActorSep.constrain_enemy_from_player_xz(from, goal, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + BODY_RADIUS)
	rig.global_position += (goal - from)
	return ground_position()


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


func _is_phase_visible_live() -> bool:
	return level != null and level.has_method("phase_visible") and bool(level.phase_visible(self))


func _compute_shard_muzzle(fire_t: float) -> Vector3:
	return rig._compute_muzzle(fire_t).origin


func _pack_shard_env() -> void:
	_sim_peers.clear()
	if level != null and level.get("enemies") is Array:
		for other in level.get("enemies"):
			if other == self or not (other is Object) or not is_instance_valid(other) or other.get("alive") != true:
				continue
			if ActorSep.is_live_enemy_dormant(other as Object):
				continue
			var okind := String(other.get("kind"))
			var oeid := String(other.get("enemy_id"))
			if (okind == "phase" or oeid == "shard_phantom") and other.get("_has_target") == true:
				_sim_peers.append({
					"id": other.get_instance_id(),
					"kind": okind,
					"enemy_id": oeid,
					"alive": true,
					"pos": other.ground_position(),
					"has_target": true,
					"target_pos": other.get("_target_pos") as Vector3 if other.get("_target_pos") is Vector3 else other.ground_position(),
				})
				continue
			var pd := ActorSep.pack_live_enemy_peer_dict(other as Object)
			if not pd.is_empty():
				_sim_peers.append(pd)
	var fwd := Vector3.FORWARD
	if player != null and player.rig != null:
		fwd = -player.rig.global_basis.z
	if level != null and level.get("cam") != null:
		var c = level.get("cam")
		fwd = c.forward() if zero_g_mode else c.flat_forward()
	var nav = level.get("nav") if level != null else null
	var has_nav: bool = nav != null and nav.has_method("support_at") and nav.has_method("can_stand")
	_sim_params["archer.arrow_speed"] = P.getf("archer.arrow_speed")
	_sim_params["archer.arrow_damage"] = P.getf("archer.arrow_damage")
	_sim_env["player_alive"] = player != null and player.alive
	_sim_env["player_pos"] = player.rig.global_position if (player != null and player.rig != null) else Vector3.ZERO
	_sim_env["level_state"] = String(level.state) if level != null else "fight"
	_sim_env["level_kind"] = String(level.get("kind")) if (level != null and level.get("kind") != null) else ""
	_sim_env["params"] = _sim_params
	_sim_env["arena"] = arena
	_sim_env["level_geometry"] = level.get("geometry") if level != null else null
	_sim_env["other_enemies"] = _sim_peers
	_sim_env["cam_forward"] = fwd
	_sim_env["body_radius"] = BODY_RADIUS
	_sim_env["body_height"] = body_height()
	_sim_env["center_world"] = center()
	_sim_env["support_at"] = Callable(nav, "support_at") if has_nav else Callable()
	_sim_env["can_stand"] = Callable(nav, "can_stand") if has_nav else Callable()
	_sim_env["melee_clear"] = Callable(level, "melee_clear") if (level != null and level.has_method("melee_clear")) else Callable()
	_sim_env["phase_visible_cb"] = Callable(self, "_is_phase_visible_live")
	_sim_env["shard_muzzle_cb"] = Callable(self, "_compute_shard_muzzle")
	_sim_env["advance_clip"] = false


func _pack_shard_state() -> void:
	var moments: Array = rig._attack_moments()
	var atk_fire_t := float(moments[2])
	var atk_dur: float = float(rig.anim_duration()) if rig.current_anim == "attack" else float(moments[4])
	_sim_state["id"] = get_instance_id()
	_sim_state["pos"] = ground_position()
	_sim_state["vel"] = Vector3.ZERO
	_sim_state["yaw"] = rig.rotation.y
	_sim_state["zero_g_mode"] = zero_g_mode
	_sim_state["guard_broken"] = _guard_broken
	_sim_state["phase_evade_cd"] = _phase_cd
	_sim_state["fire_cd"] = _attack_cd
	_sim_state["has_target"] = _has_target
	_sim_state["target_pos"] = _target_pos
	_sim_state["phase_age"] = _phase_t
	_sim_state["phase_visible"] = (not _has_target) and rig.is_assembled()
	_sim_state["clip"] = rig.current_anim
	_sim_state["clip_time"] = rig.anim_time()
	_sim_state["shot_pending"] = _shot_pending
	_sim_state["attack_fire_t"] = atk_fire_t
	_sim_state["attack_dur"] = atk_dur
	_sim_state["disp_dur"] = SimEnemyCore.SHARD_DISP_DUR
	_sim_state["reform_dur"] = SimEnemyCore.SHARD_REFORM_DUR


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	_poll_shard_impacts()
	if not alive:
		finish_death(dt)
		return
	var was_has_target := _has_target
	if not was_has_target:
		if _rebase_pending and rig.is_assembled():
			rig.rebase_encounter()
			_rebase_pending = false
		if not _death_warmed and rig != null and rig.is_assembled():
			_death_warmed = true
			DeathFracture.prepare(self, rig)
	_pack_shard_env()
	_pack_shard_state()
	var ev := SimEnemyCore.step_shard_phantom(_sim_state, _sim_env, dt)

	_guard_broken = float(_sim_state["guard_broken"])
	_phase_cd = float(_sim_state["phase_evade_cd"])
	_attack_cd = float(_sim_state["fire_cd"])
	_has_target = bool(_sim_state["has_target"])
	_target_pos = _sim_state["target_pos"] as Vector3
	_phase_t = float(_sim_state["phase_age"])
	_shot_pending = bool(_sim_state["shot_pending"])
	rig.rotation.y = float(_sim_state["yaw"])

	if bool(ev.get("avoid_adjusted", false)):
		rig.global_position.y = _target_pos.y
		var lp: Vector3 = rig.global_transform.affine_inverse() * _target_pos
		rig._home_xz = Vector2(lp.x, lp.z)
		rig._home_y = lp.y
	if bool(ev.get("reform", false)):
		_destination = -1
		rig.reform()
		_rebase_pending = true
	if ev.has("encounter_target"):
		rig.encounter_target = ev["encounter_target"] as Vector3
	if ev.has("play_anim"):
		rig.play_anim(String(ev["play_anim"]))
	if ev.has("disperse_to"):
		var dtgt := ev["disperse_to"] as Vector3
		_destination = 0
		rig.disperse_to(dtgt)
		_phase_t = rig.anim_duration() * (1.72 if zero_g_mode else 0.86)
	if ev.has("spawn_shurikens") and projectiles != null:
		for sh_v in ev["spawn_shurikens"]:
			var sh: Dictionary = sh_v as Dictionary
			var shot: Dictionary = projectiles.spawn_shard(sh["origin"] as Vector3, sh["dir"] as Vector3,
				float(sh["speed"]), float(sh["damage"]), self)
			var fly_snd := int(shot.get("snd", 0))
			if fly_snd != 0:
				Snd.set_gain(fly_snd, 1.15)
			_active_shards.append(shot)
	if ev.has("sfx"):
		for s_it in ev["sfx"]:
			var sd: Dictionary = s_it as Dictionary
			var opts := {"gain": float(sd.get("gain", 1.0))}
			if sd.has("rate"):
				opts["rate"] = float(sd["rate"])
			if sd.has("prio"):
				opts["prio"] = int(sd["prio"])
			Snd.play_at(String(sd["cue"]), sd["pos"] as Vector3, opts)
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
	_pack_shard_env()
	_pack_shard_state()
	var ev := SimEnemyCore.shard_phase_evade(_sim_state, _sim_env)
	if not bool(ev.get("evaded", false)):
		return false
	_begin_disperse(ev["disperse_to"] as Vector3)
	_phase_cd = float(_sim_state["phase_evade_cd"])
	return true


## 全关卡通用动态 3D 选点（不依赖预制锚点）：
##   1) 玩家视线后方 120° 扇形（零重力为 3D 120° 锥角）；
##   2) 距离玩家严格 > 5m，且在可攻击范围内，不要求必须在地面上（可悬浮）；
##   3) 严格门禁：与玩家连线无遮挡（确保到达后能直接打中玩家），且不嵌墙/不卡掩体/不越界/不重叠；
##   4) 在全部通过门禁的合法点中，取（距玩家距离 + 距最近其他存活 Shard Phantom 距离）最大值。
func choose_dynamic_phase_target() -> Dictionary:
	if player == null or player.rig == null or level == null or arena.is_empty():
		return {"ok": false}
	_pack_shard_env()
	_pack_shard_state()
	return SimEnemyCore.shard_choose_dynamic_phase_target(_sim_state, _sim_env)


func _point_is_free(pos: Vector3, _bounds: AABB, _has_bounds: bool) -> bool:
	_pack_shard_env()
	return SimEnemyCore.shard_point_is_free(pos, zero_g_mode, _sim_env)


func _has_clear_shot(a: Vector3, b: Vector3) -> bool:
	_pack_shard_env()
	return SimEnemyCore.shard_has_clear_shot(a, b, _sim_env)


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
