extends "res://src/game/encounter_unit.gd"

const Model = preload("res://team/arc/scripts/ch/arc_sentinel.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const SimRng = preload("res://core/sim_rng.gd")
const SimEnemyCore = preload("res://core/sim_enemy_core.gd")
const SCALE := 1.0 / 0.547
const EDGE_RADIUS := 0.24
const HIT_FROM := 0.30
const HIT_TO := 0.87
const ATTACK_CLIPS := ["attack1", "attack2"]
const STRIKE_HEIGHT := 0.87

var _cooldown := 0.0
var _attack := 0
var _blade_prev: Transform3D
var _blade_now: Transform3D
var _consumed := true
var _ground_move: Callable
var _support_floor: Callable
var _waypoint: Callable
var _ground_pose: Callable
var _ground_lift := 0.0
var _fall_speed := 0.0
var zero_g_mode := false
var zero_g_vel := Vector3.ZERO
var space_thruster: Node3D = null
## 寻路点缓存：路径规划对每只 sentinel 每帧要跑多次碰撞采样，按 0.12s /
## 位移 0.6m 复用即可，肉眼与命中判定都察觉不到差别。
var _wp_next := Vector3.ZERO
var _wp_from := Vector3.ZERO
var _wp_goal := Vector3.ZERO
var _wp_age := 0.0
var _wp_valid := false
## 同帧规划预算：一帧最多 1 只哨兵重算路径，其余延后一帧（见 step）。
const WP_PLAN_PER_FRAME := 1
static var _wp_plan_frame := -1
static var _wp_plan_used := 0
var _gp_cache_pos := Vector3.INF
var _gp_cache_yaw := INF
var _gp_cache_pose := Vector2.ZERO
var slot_idx: int = -1
var rng_state: int = 0x4A4C5E17
var last_causal_action_id: int = 0
var last_causal_kind: StringName = &""


static func _wp_budget_take(sim_tick: int = -1) -> bool:
	var frame: int = sim_tick if sim_tick >= 0 else Engine.get_process_frames()
	if frame != _wp_plan_frame:
		_wp_plan_frame = frame
		_wp_plan_used = 0
	if _wp_plan_used >= WP_PLAN_PER_FRAME:
		return false
	_wp_plan_used += 1
	return true


func set_causal_hit(action_id: int, ckind: StringName) -> void:
	last_causal_action_id = action_id
	last_causal_kind = ckind


func _on_respawn() -> void:
	_fall_speed = 0.0
	_ground_lift = 0.0
	zero_g_vel = Vector3.ZERO
	_cooldown = 0.0
	_attack = 0
	_consumed = true
	_guard_broken = 0.0
	_wp_valid = false
	_wp_age = 0.0
	rng_state = SimRng.seed_for(0x4A4C5E17, maxi(slot_idx, 0))
	last_causal_action_id = 0
	last_causal_kind = &""
	if rig != null:
		rig.play_anim("idle", true)
		rig.rotation = Vector3(0.0, rig.rotation.y, 0.0)
		_blade_now = _blade()
		_blade_prev = _blade_now

# Intercept and damage checks share the blade proxy in world units.
# blade_discs 仅作调试剖面；命中判定走 blade_proxy（16 棱柱包等离子刃缘）。
var blade_discs: Array = []
var blade_proxy: BladeProxy
var weapon_scale := 1.0
var last_dt := 0.0
var is_attacking: bool:
	get:
		return _fall_speed <= 0.0 and not _consumed and rig.current_anim in ATTACK_CLIPS
var attack_elapsed: float:
	get:
		return rig.anim_time()
var attack_hit_from: float:
	get:
		return rig.anim_duration() * HIT_FROM
var attack_hit_to: float:
	get:
		return rig.anim_duration() * HIT_TO

var _blade_length := 0.0
var _sim_state: Dictionary = {}
var _sim_env: Dictionary = {}
var _sim_peers: Array = []
var _sim_params: Dictionary = {}
var _sim_cw: Dictionary = {}


func _ready() -> void:
	enemy_id = "arc_sentinel"
	kind = "mob"
	display_name = "MX-01"
	weapon_name = "电弧约束剑"
	set_health(P.getf("mob.hp"))
	rig = Model.new()
	rig.scale = Vector3.ONE * SCALE
	add_child(rig)
	rig.set_process(false)
	_blade_now = _blade()
	_blade_prev = _blade_now
	_blade_length = rig.rig.marker_tip.global_position.distance_to(_blade_now.origin)
	for i in 7:
		blade_discs.append({"y": _blade_length * float(i) / 6.0, "r": EDGE_RADIUS})
	# 等离子弧刃没有网格：用外切 24 棱柱包住圆柱刃缘
	# （r/cos(π/24) 外接半径 → 圆柱全包含，体胀仅 +0.9%）
	blade_proxy = BladeProxy.from_prism(
		BladeProxy.regular_ring(24, EDGE_RADIUS / cos(PI / 24.0)),
		0.0, _blade_length)
	for clip in ATTACK_CLIPS:
		_ensure_blade_cache(clip)
	if rig.anim != null:
		for cname in ["attack1", "attack2", "block"]:
			var d_c: float = rig.anim.duration(cname)
			_sim_cw[cname] = {"duration": d_c, "hit_from": d_c * HIT_FROM, "hit_to": d_c * HIT_TO}


func use_ground_routes(move: Callable, support: Callable, waypoint: Callable) -> void:
	_ground_move = move
	_support_floor = support
	_waypoint = waypoint


func use_ground_pose(solve: Callable) -> void:
	_ground_pose = solve


func _restore_ground_base() -> void:
	if not _ground_pose.is_valid():
		return
	rig.global_position -= Vector3.UP * _ground_lift
	rig.rotation.x = 0.0
	_ground_lift = 0.0


func _fit_ground_pose() -> void:
	if not _ground_pose.is_valid():
		return
	var cur_p: Vector3 = rig.global_position
	var cur_y: float = rig.rotation.y
	if _gp_cache_pos.distance_squared_to(cur_p) > 1e-4 or absf(cur_y - _gp_cache_yaw) > 0.01:
		_gp_cache_pose = _ground_pose.call(cur_p, cur_y)
		_gp_cache_pos = cur_p
		_gp_cache_yaw = cur_y
	rig.rotation.x = _gp_cache_pose.x
	_ground_lift = _gp_cache_pose.y
	rig.global_position += Vector3.UP * _ground_lift


func hurt(amount: float, normal := Vector3.UP, knock := 0.0) -> void:
	if last_causal_action_id == 0 and player != null and player.rig != null and player.rig.in_hit_window():
		var aid := int(player.get("active_action_id"))
		if aid > 0:
			set_causal_hit(aid, &"slash")
			set_meta(&"causal_action_id", aid)
			set_meta(&"causal_kind", &"slash")
	if _ground_move.is_valid() and alive and amount > 0.0 and knock > 0.0:
		_restore_ground_base()
		var from: Vector3 = rig.global_position
		var push := normal.slide(Vector3.UP).normalized() * knock
		rig.global_position = _ground_move.call(from, from + push)
		_fit_ground_pose()
		_blade_now = _blade()
		_blade_prev = _blade_now
		knock = 0.0
	super.hurt(amount, normal, knock)


func center() -> Vector3:
	if rig != null and rig.rig != null:
		var bs: Dictionary = rig.rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return bs["center"]
	return super.center()


func mark_radius() -> float:
	if rig != null and rig.rig != null:
		var bs: Dictionary = rig.rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			return float(bs["radius"])
	return super.mark_radius()


func is_in_view(camera: Camera3D) -> bool:
	return rig != null and rig.rig != null and rig.rig.body_in_view(camera)


func ground_position() -> Vector3:
	if rig == null:
		return global_position
	return rig.global_position if zero_g_mode else (rig.global_position - Vector3.UP * _ground_lift)


func body_radius() -> float:
	return 0.96


func body_height() -> float:
	return 3.21


func apply_separation_pos(desired_gp: Vector3) -> Vector3:
	if not alive or zero_g_mode or rig == null:
		return ground_position()
	_restore_ground_base()
	var from: Vector3 = rig.global_position
	var goal := Vector3(desired_gp.x, from.y, desired_gp.z)
	var my_car: Variant = get_meta(&"deck") if has_meta(&"deck") else (get_meta(&"host_car") if has_meta(&"host_car") else null)
	if _ground_move.is_valid():
		var moved: Variant = _ground_move.call(from, goal)
		if moved is Vector3 and (moved as Vector3).is_finite():
			goal = moved as Vector3
	elif my_car is Node3D and is_instance_valid(my_car):
		var c3 := my_car as Node3D
		var half: Vector2 = c3.get("deck_half") if (c3.get("deck_half") is Vector2) else Vector2(3.5, 2.0)
		var margin := float(get_meta(&"deck_margin", 0.85))
		var lim_x := maxf(half.x - minf(margin, half.x * 0.35), 0.0)
		var lim_z := maxf(half.y - minf(margin, half.y * 0.25), 0.0)
		var lp: Vector3 = c3.global_transform.affine_inverse() * goal
		lp.x = clampf(lp.x, -lim_x, lim_x)
		lp.z = clampf(lp.z, -lim_z, lim_z)
		lp.y = 0.0
		goal = c3.global_transform * lp
	elif level != null and level.has_method("clamp_enemy_position"):
		var clamped: Vector3 = level.clamp_enemy_position(goal, scale_factor)
		goal = clamped if clamped.is_finite() else from
	if player != null and player.alive and player.rig != null:
		goal = ActorSep.constrain_enemy_from_player_xz(from, goal, body_height(),
			player.rig.global_position, ActorSep.PLAYER_RADIUS + body_radius(), _ground_move)
	if _support_floor.is_valid() and _fall_speed <= 0.0:
		var fy := float(_support_floor.call(goal))
		if my_car != null or absf(fy - goal.y) <= 0.55:
			goal.y = fy
	rig.global_position = goal
	if _fall_speed <= 0.0:
		_fit_ground_pose()
	_blade_now = _blade()
	return ground_position()


func push_aside(delta_xz: Vector3) -> Vector3:
	if not alive or zero_g_mode or rig == null or _fall_speed > 0.0:
		return Vector3.ZERO
	var flat := Vector3(delta_xz.x, 0.0, delta_xz.z)
	if flat.length_squared() < 1e-8:
		return Vector3.ZERO
	_restore_ground_base()
	var from: Vector3 = rig.global_position
	var goal := from + flat * 0.65
	if _ground_move.is_valid():
		goal = _ground_move.call(from, goal)
	elif level != null and level.has_method("clamp_enemy_position"):
		goal = level.clamp_enemy_position(goal, scale_factor)
	rig.global_position = goal
	_fit_ground_pose()
	return (goal - from).slide(Vector3.UP)


func blocks_when_seen() -> bool:
	return _guard_broken <= 0.0


func on_seen_block(source: Vector3) -> void:
	var interrupting_attack: bool = rig.current_anim in ATTACK_CLIPS
	# Face the incoming attack and reuse the pre-baked block clip so blocking
	# never triggers a 15-40ms runtime IK/audit replan spike mid-combat.
	var to_src: Vector3 = (source - rig.global_position).slide(Vector3.UP)
	if to_src.length_squared() > 0.001:
		var local_f: Vector3 = (global_transform.basis.orthonormalized().inverse() * to_src).slide(Vector3.UP)
		if local_f.length_squared() > 0.0001:
			rig.rotation.y = atan2(local_f.x, local_f.z)
	if interrupting_attack:
		_consumed = true
		rig.play_anim("block", true)
		_blade_now = _blade()
		_blade_prev = _blade_now
	elif rig.current_anim != "block":
		rig.play_anim("block")


## Q 键打断自己挥剑时强行破防：把 block 播完 + 标记短时间不可再架。
var _guard_broken := 0.0
func break_guard(_source: Vector3) -> void:
	_guard_broken = 1.2
	if rig.current_anim == "block":
		# 快放完这一小段 block，让它自然回到 idle
		rig.set_anim_time(rig.anim_duration() * 0.92)


func hit_parts() -> Array:
	# Cápsulas por articulación (chasis/torreta/brazo/orugas) ajustadas por
	# BodyColliders — la unión contiene todos los vértices del cuerpo.
	return rig.rig.body_colliders() if rig != null and rig.rig != null else []


var _melee_clear_t := 0.0
var _melee_clear_cached := true
var _melee_clear_from := Vector3.INF
var _melee_clear_to := Vector3.INF


func _check_melee_clear(from_p: Vector3, to_p: Vector3, dt: float) -> bool:
	if not level.has_method("melee_clear"):
		return true
	_melee_clear_t -= dt
	if _melee_clear_t > 0.0 and from_p.distance_squared_to(_melee_clear_from) < 0.16 \
			and to_p.distance_squared_to(_melee_clear_to) < 0.16:
		return _melee_clear_cached
	_melee_clear_cached = level.melee_clear(from_p, to_p)
	_melee_clear_from = from_p
	_melee_clear_to = to_p
	_melee_clear_t = 0.08
	return _melee_clear_cached


func _choose_attack_cur() -> String:
	return _choose_attack(player)


func _pack_arc_peers() -> void:
	_sim_peers.clear()
	if level == null or not (level.get("enemies") is Array):
		return
	for other in level.get("enemies"):
		if other == self or not (other is Object):
			continue
		var pd := ActorSep.pack_live_enemy_peer_dict(other as Object)
		if not pd.is_empty():
			_sim_peers.append(pd)


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	last_dt = dt
	var sim_tick: int = int(ctx.get("sim_tick", -1))
	if not alive:
		finish_death(dt)
		return
	if zero_g_mode:
		_step_zero_g(dt)
		return
	_restore_ground_base()
	_pack_arc_peers()
	var my_car: Variant = get_meta(&"deck") if has_meta(&"deck") else (get_meta(&"host_car") if has_meta(&"host_car") else null)
	var on_deck: bool = my_car != null and is_instance_valid(my_car)
	var p_car: Variant = player.get("riding_car") if (player != null and "riding_car" in player) else null
	var same_car: bool = on_deck and p_car != null and is_instance_valid(p_car) and p_car == my_car
	var home_w: Vector3 = rig.global_position
	if on_deck and not same_car:
		var home_local: Vector3 = get_meta(&"spawn_local") if has_meta(&"spawn_local") else Vector3.ZERO
		home_w = (my_car as Node3D).to_global(home_local)
	_sim_params["mob.speed"] = P.getf("mob.speed")
	_sim_params["jump.gravity"] = P.getf("jump.gravity")
	var my_car_id := (my_car as Object).get_instance_id() if on_deck else 0
	_sim_state["id"] = get_instance_id()
	_sim_state["stand_car_id"] = my_car_id
	_sim_state["slot_idx"] = slot_idx
	_sim_state["pos"] = rig.global_position
	_sim_state["vel"] = Vector3.ZERO
	_sim_state["yaw"] = rig.rotation.y
	_sim_state["zero_g_mode"] = false
	_sim_state["guard_broken"] = _guard_broken
	_sim_state["attack_cd"] = _cooldown
	_sim_state["attack_count"] = _attack
	_sim_state["swung_serial"] = swung_serial
	_sim_state["attack_hit_swing"] = _consumed
	_sim_state["clip"] = rig.current_anim
	_sim_state["clip_time"] = rig.anim_time()
	_sim_state["attack_hit_from"] = attack_hit_from
	_sim_state["attack_hit_to"] = attack_hit_to
	_sim_state["fall_speed"] = _fall_speed
	_sim_state["wp_next"] = _wp_next
	_sim_state["wp_from"] = _wp_from
	_sim_state["wp_goal"] = _wp_goal
	_sim_state["wp_age"] = _wp_age
	_sim_state["wp_valid"] = _wp_valid

	_sim_env["player_alive"] = player != null and player.alive
	_sim_env["player_pos"] = player.rig.global_position if (player != null and player.rig != null) else Vector3.ZERO
	_sim_env["player_vel"] = Vector3.ZERO
	_sim_env["level_state"] = String(level.state) if level != null else "fight"
	_sim_env["params"] = _sim_params
	_sim_env["other_enemies"] = _sim_peers
	_sim_env["contact_windows"] = _sim_cw
	_sim_env["body_radius"] = body_radius()
	_sim_env["body_height"] = body_height()
	_sim_env["center_offset"] = center() - rig.global_position
	_sim_env["stand_car_id"] = my_car_id
	_sim_env["on_deck"] = on_deck
	_sim_env["same_car"] = same_car
	_sim_env["deck_home_world"] = home_w
	_sim_env["parent_basis"] = global_transform.basis
	_sim_env["ground_move"] = _ground_move
	_sim_env["support_floor"] = _support_floor
	_sim_env["waypoint"] = _waypoint
	_sim_env["wp_budget_cb"] = _wp_budget_take.bind(sim_tick)
	_sim_env["melee_clear"] = Callable(self, "_check_melee_clear")
	_sim_env["choose_attack_cb"] = Callable(self, "_choose_attack_cur")
	_sim_env["advance_clip"] = false
	_sim_env["has_bounds"] = false

	var ev := SimEnemyCore.step_arc_sentinel(_sim_state, _sim_env, dt)

	_guard_broken = float(_sim_state["guard_broken"])
	_cooldown = float(_sim_state["attack_cd"])
	_attack = int(_sim_state["attack_count"])
	swung_serial = int(_sim_state["swung_serial"])
	_consumed = bool(_sim_state["attack_hit_swing"])
	_fall_speed = float(_sim_state["fall_speed"])
	_wp_next = _sim_state["wp_next"] as Vector3
	_wp_from = _sim_state["wp_from"] as Vector3
	_wp_goal = _sim_state["wp_goal"] as Vector3
	_wp_age = float(_sim_state["wp_age"])
	_wp_valid = bool(_sim_state["wp_valid"])
	rig.global_position = _sim_state["pos"] as Vector3
	rig.rotation.y = float(_sim_state["yaw"])

	if ev.has("play_anim"):
		rig.play_anim(String(ev["play_anim"]), bool(ev.get("play_anim_force", false)))
	if ev.has("sfx"):
		for s_it in ev["sfx"]:
			Snd.play_at(String(s_it["cue"]), s_it["pos"] as Vector3, {"gain": float(s_it.get("gain", 1.0))})

	var pace: float = float(ev.get("pace", 0.0))
	var grounded: bool = bool(ev.get("grounded", true))
	rig.set_track_speed(pace / SCALE, pace / SCALE)
	_blade_prev = _blade_now
	if has_meta(&"deck") or has_meta(&"host_car"):
		var deck_car: Variant = get_meta(&"deck") if has_meta(&"deck") else get_meta(&"host_car")
		if deck_car != null and is_instance_valid(deck_car) and "curr_transform" in deck_car and "prev_transform" in deck_car:
			var cxf: Transform3D = deck_car.curr_transform
			var pxf: Transform3D = deck_car.prev_transform
			if not pxf.is_equal_approx(cxf):
				_blade_prev = (cxf * pxf.affine_inverse()) * _blade_prev
	if grounded:
		_fit_ground_pose()
	rig._process(dt)
	_blade_now = _blade()


func _settle_on_ground(dt: float) -> bool:
	if not _support_floor.is_valid():
		return true
	var at: Vector3 = rig.global_position
	var floor_y: float = _support_floor.call(at)
	if has_meta(&"deck") or has_meta(&"host_car"):
		at.y = floor_y
		rig.global_position = at
		_fall_speed = 0.0
		return true
	if at.y <= floor_y + 0.04:
		if at.y < floor_y:
			at.y = floor_y
			rig.global_position = at
		_fall_speed = 0.0
		return true
	# A displaced unit must land before it can chase or swing.
	_fall_speed += P.getf("jump.gravity") * dt
	at.y = maxf(floor_y, at.y - _fall_speed * dt)
	rig.global_position = at
	if at.y > floor_y:
		_consumed = true
		if rig.current_anim != "idle":
			rig.play_anim("idle")
		return false
	_fall_speed = 0.0
	return true


func _move_toward(from: Vector3, target: Vector3, heading: Vector3, dt: float) -> float:
	var pace := minf(P.getf("mob.speed"), 8.0)
	var forward: Vector3 = rig.global_basis.z.normalized()
	var min_sep := ActorSep.PLAYER_RADIUS + body_radius()
	if _ground_move.is_valid():
		var min_dot := 0.05 if (has_meta(&"deck") or has_meta(&"host_car")) else 0.25
		if heading.normalized().dot(forward) < min_dot:
			return 0.0
		var desired := from + heading.limit_length(pace * dt)
		var at: Vector3 = _ground_move.call(from, desired)
		at = ActorSep.constrain_enemy_from_player_xz(from, at, body_height(), target, min_sep, _ground_move)
		rig.global_position = at
		return (at - from).slide(Vector3.UP).length() / dt
	# 没接 use_ground_routes 的哨兵保持直行（旧 AStarGrid2D 回退已删除）。
	var free_goal := from + forward * pace * dt
	rig.global_position = ActorSep.constrain_enemy_from_player_xz(from, free_goal, body_height(), target, min_sep)
	return (rig.global_position - from).slide(Vector3.UP).length() / maxf(dt, 1e-4)


const BLADE_CACHE_SAMPLES := 32
static var _blade_pose_cache := {}   # clip -> {dur: float, samples: Array[{tool, tip}]}


func _ensure_blade_cache(clip: String) -> Dictionary:
	if _blade_pose_cache.has(clip):
		return _blade_pose_cache[clip]
	var dur: float = rig.anim.duration(clip)
	var samples: Array = []
	for i in BLADE_CACHE_SAMPLES + 1:
		var t: float = dur * float(i) / float(BLADE_CACHE_SAMPLES)
		var joints: Dictionary = rig.predict_blade_pose_for(clip, t) if rig.has_method("predict_blade_pose_for") else rig.predict_blade_pose(t)
		samples.append({"tool": joints["tool"], "tip": joints["tip"]})
	var entry := {"dur": dur, "samples": samples}
	_blade_pose_cache[clip] = entry
	return entry


func predict_weapon_xf(time: float) -> Transform3D:
	var clip: String = rig.current_anim
	if clip in ATTACK_CLIPS and rig != null and rig.anim != null:
		var entry := _ensure_blade_cache(clip)
		var dur: float = maxf(float(entry["dur"]), 1e-4)
		var samples: Array = entry["samples"]
		var u := clampf(time / dur, 0.0, 1.0) * float(BLADE_CACHE_SAMPLES)
		var i0 := mini(int(floor(u)), BLADE_CACHE_SAMPLES - 1)
		var frac := u - float(i0)
		var s0: Dictionary = samples[i0]
		var s1: Dictionary = samples[i0 + 1]
		var tool_l: Vector3 = (s0["tool"] as Vector3).lerp(s1["tool"] as Vector3, frac)
		var tip_l: Vector3 = (s0["tip"] as Vector3).lerp(s1["tip"] as Vector3, frac)
		return _blade_transform(rig.to_global(tool_l), rig.to_global(tip_l))
	var joints: Dictionary = rig.predict_blade_pose(time)
	return _blade_transform(rig.to_global(joints["tool"]), rig.to_global(joints["tip"]))


func resolve_attack(target) -> Dictionary:
	if not is_attacking or not target.alive or attack_elapsed < attack_hit_from or attack_elapsed > attack_hit_to:
		return {"hit": false}
	if target.rig == null or rig.global_position.distance_squared_to(target.rig.global_position) > 9.0 * 9.0:
		return {"hit": false}
	var raw_push: Vector3 = target.rig.global_position - rig.global_position
	var push: Vector3 = raw_push.normalized() if zero_g_mode else raw_push.slide(Vector3.UP).normalized()
	if push.length_squared() < 1e-4:
		push = Vector3.FORWARD
	# 只有格挡姿态才判剑挡剑：挥砍/收刀途中碰到刀不能再白嫖挡刀。
	if P.getb("parry.melee_block") and (not target.has_method("is_guard_up") or target.is_guard_up()):
		var clash_slack := 0.55 if zero_g_mode else 0.18
		var guard: Dictionary = Hit.blade_vs_blade_swept(
			target.rig.weapon_prev_xf, target.rig.weapon_xf, target.rig.blade_proxy,
			_blade_prev, _blade_now, blade_proxy, clash_slack,
			target.rig.blade_span(), Vector2(0.0, _blade_length),
			3, 4, -1)
		if guard.get("hit", false):
			var contact: Vector3 = guard["point"]
			if not level.has_method("melee_clear") or level.melee_clear(center(), contact):
				_consumed = true
				if zero_g_mode:
					zero_g_vel = -push * 18.0
				target.on_block(push, P.getf("parry.block_knockback"))
				return {"hit": false, "parried": true, "melee": true, "pos": contact, "normal": guard["normal"], "push": push}
	var parts: Array = target.rig.hit_parts() if target.rig != null and target.rig.has_method("hit_parts") \
		else []
	var hit: Dictionary = Hit.sweep_blade_parts(_blade_prev, _blade_now, blade_proxy, parts) \
		if not parts.is_empty() \
		else Hit.sweep_blade(_blade_prev, _blade_now, blade_proxy,
			target.capsule()["a"], target.capsule()["b"], target.capsule()["r"])
	if not hit.get("hit", false):
		return {"hit": false}
	var location: Vector3 = hit.get("point", center())
	if level.has_method("melee_clear") and not level.melee_clear(center(), location):
		return {"hit": false}
	_consumed = true
	var previous: float = target.hp
	target.hurt(damage, push, "死于 MX-01 的电弧约束剑")
	return {"hit": not target.alive or target.hp < previous, "pos": location}


## 按「现在的姿势能不能打中、会不会撞上你的刀」在两个挥击 clip 之间做选择。
## attack1 是上段劈、attack2 是侧扫：先对每个 clip 的判定窗取样几个刀位，
## 看扫掠体是贴近身体（hit_parts）还是贴近玩家刀身（blade 段）；
## 能命中且不送格挡的最好，打不中的不选，全一样就照旧交替保变化。
func _choose_attack(target) -> String:
	var parts: Array = target.rig.hit_parts() if target.rig != null and target.rig.has_method("hit_parts") \
		else []
	if parts.is_empty() or not rig.has_method("predict_blade_pose_for"):
		return "attack1" if _attack % 2 else "attack2"
	# 玩家当前刀段：起手这一瞬的静止刀身就是「他现在怎么架」。
	var pspan: Vector2 = target.rig.blade_span()
	var pb0: Vector3 = target.rig.weapon_xf * Vector3(0, pspan.x, 0)
	var pb1: Vector3 = target.rig.weapon_xf * Vector3(0, pspan.y, 0)
	# 选择器用解析线-线近似做便宜估计（与 active_parry 的扫描同款）：
	# 只需要「碰到/没碰到」决策语义，不用逐位姿 GJK —— 旧实现一次选刀
	# ~20 组凸体扫描、实测单帧 100ms+，是周期性大尖峰的主因。
	# 命中的真实判定仍走 Combat/Hit 的精确路径，这里只影响 attack1/2 的选择。
	var reach := EDGE_RADIUS + 0.18        # 刃厚 + 命中余量（近似）
	var blade_reach := EDGE_RADIUS + 0.30  # 刀-刀近距离近似（含对方刃厚）
	var prev_e0 := Vector3.INF
	var prev_e1 := Vector3.INF
	var have_prev := false
	var scores: Array = []
	for clip in ATTACK_CLIPS:
		var entry := _ensure_blade_cache(clip)
		var dur: float = maxf(float(entry["dur"]), 1e-4)
		var samples: Array = entry["samples"]
		var t0: float = dur * HIT_FROM
		var t1: float = dur * HIT_TO
		var touch_body := false
		var touch_blade := false
		prev_e0 = Vector3.INF
		prev_e1 = Vector3.INF
		have_prev = false
		for i in 6:
			var e: float = lerpf(t0, t1, float(i) / 5.0)
			var u := clampf(e / dur, 0.0, 1.0) * float(BLADE_CACHE_SAMPLES)
			var i0 := mini(int(floor(u)), BLADE_CACHE_SAMPLES - 1)
			var frac := u - float(i0)
			var s0: Dictionary = samples[i0]
			var s1: Dictionary = samples[i0 + 1]
			var edge0: Vector3 = rig.to_global((s0["tool"] as Vector3).lerp(s1["tool"] as Vector3, frac))
			var edge1: Vector3 = rig.to_global((s0["tip"] as Vector3).lerp(s1["tip"] as Vector3, frac))
			if have_prev:
				# 扫掠四边形近似：当前刀段、上一位姿刀段、柄端轨迹、尖
				# 端轨迹四条边到目标的最近距 —— 包住两步采样间的扫掠面。
				for part: Dictionary in parts:
					var cap_a: Vector3 = part["a"]
					var cap_b: Vector3 = part["b"]
					var d := _seg_seg_d(edge0, edge1, cap_a, cap_b)
					d = minf(d, _seg_seg_d(prev_e0, prev_e1, cap_a, cap_b))
					d = minf(d, _seg_seg_d(prev_e0, edge0, cap_a, cap_b))
					d = minf(d, _seg_seg_d(prev_e1, edge1, cap_a, cap_b))
					if d - float(part["r"]) <= reach:
						touch_body = true
						break
				var db := _seg_seg_d(edge0, edge1, pb0, pb1)
				db = minf(db, _seg_seg_d(prev_e0, prev_e1, pb0, pb1))
				db = minf(db, _seg_seg_d(prev_e0, edge0, pb0, pb1))
				db = minf(db, _seg_seg_d(prev_e1, edge1, pb0, pb1))
				if db <= blade_reach:
					touch_blade = true
			prev_e0 = edge0
			prev_e1 = edge1
			have_prev = true
		var score := 0
		if touch_body:
			score += 2
		if touch_blade:
			score -= 3
		scores.append(score)
	var pick_idx := _attack % 2 if scores[0] == scores[1] else (0 if scores[0] > scores[1] else 1)
	return ATTACK_CLIPS[pick_idx]


## 两线段轴心距（_choose_attack 的解析近似用；与 active_parry._seg_seg 同式）。
static func _seg_seg_d(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 0.000001 and e <= 0.000001:
		return r.length()
	if a <= 0.000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 0.000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 0.000001 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var c0 := p1 + d1 * s
	var c1 := p2 + d2 * t
	return c0.distance_to(c1)


func _blade() -> Transform3D:
	var base: Vector3 = rig.rig.marker_base.global_position
	var tip: Vector3 = rig.rig.marker_tip.global_position
	return _blade_transform(base, tip)


func _blade_transform(base: Vector3, tip: Vector3) -> Transform3D:
	var axis := (tip - base).normalized()
	var reference := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.97 else Vector3.UP
	var right := axis.cross(reference).normalized()
	return Transform3D(Basis(right, axis, right.cross(axis)), base)


func hud_alert(target: PlayerUnit) -> bool:
	return is_attacking and attack_elapsed >= attack_hit_from - 0.26 and attack_elapsed <= attack_hit_to \
		and ground_position().distance_squared_to(target.rig.global_position) < 4.25 * 4.25


func _step_zero_g(dt: float) -> void:
	_pack_arc_peers()
	var pvel: Vector3 = player.zero_g_velocity if (player != null and player.get("zero_g_velocity") != null) else Vector3.ZERO
	_sim_state["id"] = get_instance_id()
	_sim_state["slot_idx"] = slot_idx
	_sim_state["pos"] = rig.global_position
	_sim_state["vel"] = zero_g_vel
	_sim_state["yaw"] = rig.rotation.y
	_sim_state["zero_g_mode"] = true
	_sim_state["zero_g_vel"] = zero_g_vel
	_sim_state["guard_broken"] = _guard_broken
	_sim_state["attack_cd"] = _cooldown
	_sim_state["attack_count"] = _attack
	_sim_state["swung_serial"] = swung_serial
	_sim_state["attack_hit_swing"] = _consumed
	_sim_state["clip"] = rig.current_anim
	_sim_state["clip_time"] = rig.anim_time()
	_sim_state["attack_hit_from"] = attack_hit_from
	_sim_state["attack_hit_to"] = attack_hit_to

	_sim_env["player_alive"] = player != null and player.alive
	_sim_env["player_pos"] = player.rig.global_position if (player != null and player.rig != null) else Vector3.ZERO
	_sim_env["player_vel"] = pvel
	_sim_env["level_state"] = String(level.state) if level != null else "fight"
	_sim_env["other_enemies"] = _sim_peers
	_sim_env["contact_windows"] = _sim_cw
	_sim_env["body_radius"] = body_radius()
	_sim_env["body_height"] = body_height()
	_sim_env["center_offset"] = center() - rig.global_position
	_sim_env["choose_attack_cb"] = Callable(self, "_choose_attack_cur")
	_sim_env["advance_clip"] = false

	var ev := SimEnemyCore.step_arc_sentinel(_sim_state, _sim_env, dt)

	_guard_broken = float(_sim_state["guard_broken"])
	_cooldown = float(_sim_state["attack_cd"])
	_attack = int(_sim_state["attack_count"])
	swung_serial = int(_sim_state["swung_serial"])
	_consumed = bool(_sim_state["attack_hit_swing"])
	zero_g_vel = _sim_state["zero_g_vel"] as Vector3
	rig.global_position = _sim_state["pos"] as Vector3
	rig.rotation.y = float(_sim_state["yaw"])

	if ev.has("play_anim"):
		rig.play_anim(String(ev["play_anim"]), bool(ev.get("play_anim_force", false)))
	if ev.has("sfx"):
		for s_it in ev["sfx"]:
			Snd.play_at(String(s_it["cue"]), s_it["pos"] as Vector3, {"gain": float(s_it.get("gain", 1.0))})
	var accel: Vector3 = ev.get("zero_g_accel", Vector3.ZERO) as Vector3
	if space_thruster != null and is_instance_valid(space_thruster):
		space_thruster.update_thrust(accel, dt)
	rig.set_track_speed(0.0, 0.0)
	_blade_prev = _blade_now
	rig._process(dt)
	_blade_now = _blade()
