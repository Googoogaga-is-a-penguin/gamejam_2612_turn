extends "res://src/game/encounter_unit.gd"
## LEVIATHAN (Nova-05) 船坞最终 Boss 接入层。
##
## 一阶段（live > 3）：
##   - 直视 Boss 本体无惩罚（不触发麦克斯韦之瞳格挡，也不充能激光）；
##   - 8 条机械触手的刺击/砸击/横扫均可用玩家格挡（右键架刀）防御；
##   - 格挡成功后该触手在当前位置停滞硬直（~1.35 s），玩家可立刻反击斩断。
## 二阶段（live <= 3，外壳完全开启、核心点火）：
##   - 实时计时玩家直视 Boss 本体的累计时长（仅判定球形核心本体，触手/腿不计入）；
##   - 直视时持续播放高频警报音效（gaze_alert）并推进核心充能；
##   - 直视达到 0.5 s 时立刻发射不可格挡的麦克斯韦受激激光直接摧毁玩家。

const BOSS_SCRIPT_PATH := "res://team/leviathan/scripts/boss/boss.gd"
const U := 1.0 / 0.547
const PHASE2_GAZE_LIMIT := 0.50
const PHASE2_GAZE_DECAY := 1.45
const STAGGER_DURATION := 1.35
const TENTACLE_MAX_HP := 2.0

var boss: Node3D
var _tent_hp: Array[float] = []
var _tent_resolved_serial: Array[int] = []
var _gaze_timer := 0.0
var _gaze_alert_cd := 0.0
var _pending_laser_kill := false
var _laser_fired_this_gaze := false
var _prev_phase := 1
var _death_fx_t := 0.0
var _sweep_block_cd: Array[float] = []


func _ready() -> void:
	kind = "boss"
	enemy_id = "leviathan"
	display_name = "Leviathan (Nova-05)"
	weapon_name = "机械触手"
	damage = 999.0
	scale_factor = 3.6
	set_health(8.0)

	var boss_script: Script = load(BOSS_SCRIPT_PATH)
	boss = boss_script.new()
	boss.name = "LeviathanCore"
	boss.scale = Vector3.ONE * U
	boss.auto_laser = false
	boss.external_laser_control = true
	boss.manual = true
	add_child(boss)
	rig = boss

	_init_limb_state()


func _init_limb_state() -> void:
	_tent_hp.clear()
	_tent_resolved_serial.clear()
	_sweep_block_cd.clear()
	for _i in 8:
		_tent_hp.append(TENTACLE_MAX_HP)
		_tent_resolved_serial.append(-1)
		_sweep_block_cd.append(0.0)
	_gaze_timer = 0.0
	_gaze_alert_cd = 0.0
	_pending_laser_kill = false
	_laser_fired_this_gaze = false
	_prev_phase = 1
	_death_fx_t = 0.0


func _on_respawn() -> void:
	set_health(8.0)
	_init_limb_state()
	if boss != null:
		boss.auto_laser = false
		boss.external_laser_control = true
		boss.reset_boss()


func blocks_when_seen() -> bool:
	return false


func hit_reach() -> float:
	return 48.0


func ground_position() -> Vector3:
	if boss == null:
		return global_position
	var bc: Vector3 = boss.to_global(boss.body_center)
	return Vector3(bc.x, global_position.y, bc.z)


func center() -> Vector3:
	if boss == null:
		return global_position + Vector3.UP * (6.0 * U)
	return boss.to_global(boss.body_center)


func mark_radius() -> float:
	return 2.0 * U


## 仅判定 Boss 本体球壳是否在屏幕内（严格排除 8 条触手/腿）。
func is_body_on_screen(cam: Camera3D, wall_segs: Array = []) -> bool:
	if cam == null or boss == null or not alive:
		return false
	var body_world: Vector3 = boss.to_global(boss.body_center)
	var body_r: float = float(boss.BODY_R) * U
	if not Vision.is_visible(cam, body_world, body_r):
		return false
	if P.getb("rules.vision_occlusion") and not wall_segs.is_empty():
		var ca := Vector2(cam.global_position.x, cam.global_position.z)
		if Vision.los_blocked_2d(ca, Vector2(body_world.x, body_world.z), wall_segs):
			return false
	return true


func is_in_view(cam: Camera3D) -> bool:
	return is_body_on_screen(cam)


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	if boss == null:
		return
	var cam: GameCam = ctx.get("cam")
	var hud = _get_hud()
	if not alive:
		_death_fx_t += dt
		boss.sim_step(dt)
		if hud != null:
			hud.set_boss_health("", 0.0, 0.0)
			hud.set_boss_phase("", "", 0.0, false)
		return

	if player != null and player.rig != null:
		var p_world: Vector3 = player.rig.global_position
		var local_ground: Vector3 = boss.to_local(p_world)
		var local_chest: Vector3 = boss.to_local(p_world + Vector3.UP * (1.15 * U))
		boss.set_target(local_chest, local_ground)

	# 仅在战斗阶段允许自动攻击，intro 期间保持待机威慑
	boss.auto_roles = (level != null and level.state == "fight" and player != null and player.alive)
	boss.sim_step(dt)

	for i in _sweep_block_cd.size():
		if _sweep_block_cd[i] > 0.0:
			_sweep_block_cd[i] = maxf(0.0, _sweep_block_cd[i] - dt)

	# 二阶段切换演出
	if boss.phase == 2 and _prev_phase != 2:
		_prev_phase = 2
		_gaze_timer = 0.0
		_gaze_alert_cd = 0.0
		_laser_fired_this_gaze = false
		Snd.play_at("slam", center(), {"gain": 1.35, "prio": 4})
		if Fx != null:
			Fx.shake(1.1)
			Fx.screen_flash(0.28, Color(1.0, 0.25, 0.08))
		if hud != null:
			hud.show_banner("LEVIATHAN · 二阶段", "核心已展开 —— 移开视线，直视 0.5 秒将触发致死激光", 2.6)

	# 二阶段注视计时与不可格挡致死激光（腿部不计入）
	if boss.phase == 2 and level != null and level.state == "fight" and player != null and player.alive:
		var wall_segs: Array = arena.get("walls", [])
		var body_seen := is_body_on_screen(cam.camera if cam != null else null, wall_segs)
		if body_seen and boss.laser_state != "fire":
			_gaze_timer += dt
			_gaze_alert_cd -= dt
			var frac := clampf(_gaze_timer / PHASE2_GAZE_LIMIT, 0.0, 1.0)
			boss.laser_charge = frac
			if _gaze_alert_cd <= 0.0:
				_gaze_alert_cd = lerpf(0.16, 0.08, frac)
				Snd.play_at("gaze_alert", center(), {"gain": 1.15 + 0.35 * frac, "prio": 4})
			if _gaze_timer >= PHASE2_GAZE_LIMIT and not _laser_fired_this_gaze:
				_laser_fired_this_gaze = true
				_pending_laser_kill = true
				boss.fire_laser_instant()
				Snd.play_at("laser", center(), {"gain": 1.65, "prio": 4})
				if Fx != null:
					Fx.screen_flash(0.50, Color(1.0, 0.22, 0.06))
					Fx.shake(1.4)
		elif not body_seen:
			_gaze_timer = maxf(0.0, _gaze_timer - dt * PHASE2_GAZE_DECAY)
			_gaze_alert_cd = 0.0
			if boss.laser_state == "idle":
				boss.laser_charge = clampf(_gaze_timer / PHASE2_GAZE_LIMIT, 0.0, 1.0)
			if _gaze_timer <= 0.01:
				_laser_fired_this_gaze = false
	else:
		_gaze_timer = 0.0
		_gaze_alert_cd = 0.0
		_laser_fired_this_gaze = false
		if boss.laser_state == "idle":
			boss.laser_charge = 0.0

	hp = float(boss.live)
	if hud != null:
		hud.set_boss_health("LEVIATHAN · NOVA-05", float(boss.live), 8.0)
		if boss.phase == 2:
			var frac2 := clampf(_gaze_timer / PHASE2_GAZE_LIMIT, 0.0, 1.0)
			var rem := maxf(0.0, PHASE2_GAZE_LIMIT - _gaze_timer)
			if _gaze_timer > 0.01:
				hud.set_boss_phase("直视警报 · 移开视线!", "%.2fs" % rem, frac2, true)
			else:
				hud.set_boss_phase("二阶段 · 勿直视核心", "0.50s", 0.0, false)
		else:
			hud.set_boss_phase("一阶段 · 格挡触手后反击", "%d / 8 触手" % boss.live,
				float(boss.live) / 8.0, false)


## 提供所有存活触手的分段圆柱碰撞体给玩家挥刀判定。
func hit_parts() -> Array:
	var parts: Array = []
	if boss == null or not alive:
		return parts
	for i in boss.tents.size():
		var tn = boss.tents[i]
		if not tn.alive or tn.role == "explode" or tn.role == "dead":
			continue
		var pts: PackedVector3Array = tn.pts
		var n := pts.size()
		if n < 4:
			continue
		# 硬直中的触手稍微加宽受击半径，确保格挡后反击手感干脆
		var r_bonus := 0.34 if tn.role == "stagger" else 0.16
		var r_world: float = (float(tn.BALL_R) + r_bonus) * U
		# 从中段到末端按 3 点步长采样圆柱（覆盖地面可及区域与末端尖刺）
		var step_i := 3
		var k := 4
		while k < n - 1:
			var k2 := mini(k + step_i, n - 1)
			var a: Vector3 = boss.to_global(pts[k])
			var b: Vector3 = boss.to_global(pts[k2])
			parts.append({"a": a, "b": b, "r": r_world, "tentacle_idx": i})
			k = k2
	# 若本体降落到低位，也允许直接斩击本体
	var bc: Vector3 = center()
	if bc.y <= 4.5 * U:
		parts.append({"a": bc - Vector3.UP * (1.2 * U), "b": bc + Vector3.UP * (1.2 * U),
			"r": 2.0 * U, "tentacle_idx": -1})
	return parts


func hurt_by_blade(amount: float, normal: Vector3, knock: float,
		travel: Vector3, contact: Dictionary) -> void:
	_blade_contact = contact.get("point", contact.get("blade_point", center()))
	_blade_travel = travel
	_blade_normal = normal
	_apply_blade_hit(amount, _blade_contact)


func hurt(amount: float, _normal := Vector3.UP, _knock := 0.0) -> void:
	_apply_blade_hit(amount, center())


func _apply_blade_hit(amount: float, hit_point: Vector3) -> void:
	if not alive or amount <= 0.0 or boss == null:
		return
	var best_idx := _find_hit_tentacle(hit_point)
	if best_idx < 0:
		return
	var tn = boss.tents[best_idx]
	# 硬直窗口内反击一刀直接斩断；普通状态需 2 刀斩断
	if tn.role == "stagger":
		_tent_hp[best_idx] = 0.0
	else:
		_tent_hp[best_idx] -= 1.0
	boss._spawn_impact(boss.to_local(hit_point), 1.15)
	if _tent_hp[best_idx] <= 0.0:
		boss.cut_tentacle(best_idx)
		Snd.play_at("slam", hit_point, {"gain": 1.15, "prio": 4})
		if Fx != null:
			Fx.shake(0.85)
			Fx.impact_ring(hit_point, 4.0, 1.5)
	hp = float(boss.live)
	if boss.live <= 0:
		_die_leviathan()


func _find_hit_tentacle(world_pt: Vector3) -> int:
	var local_pt: Vector3 = boss.to_local(world_pt)
	var best_idx := -1
	var best_d := 1e9
	for i in boss.tents.size():
		var tn = boss.tents[i]
		if not tn.alive or tn.role == "explode" or tn.role == "dead":
			continue
		var pts: PackedVector3Array = tn.pts
		for k in range(2, pts.size()):
			var d := pts[k].distance_to(local_pt)
			# 硬直中的触手优先匹配
			var score := d - (0.65 if tn.role == "stagger" else 0.0)
			if score < best_d:
				best_d = score
				best_idx = i
	return best_idx


func _die_leviathan() -> void:
	if not alive:
		return
	alive = false
	_dead_t = 3.0
	_gaze_timer = 0.0
	_pending_laser_kill = false
	boss.auto_roles = false
	boss.laser_state = "idle"
	boss._hide_beam()
	var c := center()
	boss._spawn_impact(boss.body_center, 2.8)
	boss.spawn_burst(boss.body_center, 2.4, 2.6)
	boss.spawn_burst(boss.body_center + Vector3(1.1, 0.6, -0.8), 1.8, 2.2)
	boss.spawn_burst(boss.body_center + Vector3(-1.0, -0.4, 0.9), 1.9, 2.4)
	Snd.play_at("death", c, {"gain": 1.5, "prio": 4})
	if Fx != null:
		Fx.death_burst(c)
		Fx.shake(1.6)
		Fx.screen_flash(0.45, Color(1.0, 0.55, 0.20))
	var hud = _get_hud()
	if hud != null:
		hud.set_boss_health("", 0.0, 0.0)
		hud.set_boss_phase("", "", 0.0, false)
	if level != null:
		level.on_enemy_died(self)


## 每帧由 Combat.enemy_swing() 调用：
##   1) 若二阶段注视满 0.5 s 触发了激光，直接不可格挡致死；
##   2) 检查所有处于攻击判定段的触手与玩家胶囊碰撞：
##      - 玩家处于格挡姿态（is_guard_up）→ 格挡成功，该触手原地硬直 1.35 s 供反击；
##      - 未格挡 → 命中玩家。
func resolve_attack(target_player: PlayerUnit) -> Dictionary:
	if boss == null or not alive or target_player == null or not target_player.alive:
		return {"hit": false}

	# 1) 二阶段不可格挡激光：无视 is_guard_up()，直接摧毁玩家
	if _pending_laser_kill:
		_pending_laser_kill = false
		var p_pos: Vector3 = target_player.rig.global_position
		var push := (p_pos - ground_position()).slide(Vector3.UP).normalized()
		if push.length_squared() < 0.01:
			push = Vector3.FORWARD
		if not P.getb("rules.god_mode"):
			target_player.invuln = 0.0
			target_player.hp = 0.0
		target_player.hurt(9999.0, push, "死于 Leviathan (Nova-05) 的麦克斯韦受激激光")
		return {"hit": true, "unblockable": true, "pos": p_pos + Vector3.UP * (1.1 * U), "normal": push}

	# 2) 触手攻击判定（可被玩家格挡，格挡后触手硬直停滞）
	var cap: Dictionary = target_player.capsule()
	var cap_a: Vector3 = cap["a"]
	var cap_b: Vector3 = cap["b"]
	var cap_r: float = float(cap["r"])
	var guard_up: bool = P.getb("parry.melee_block") and target_player.is_guard_up()

	for i in boss.tents.size():
		var tn = boss.tents[i]
		if not tn.alive or tn.role != "attack" or not tn.is_attack_strike_active():
			continue
		if tn.attack_kind != 3 and _tent_resolved_serial[i] == tn.attack_serial:
			continue
		if tn.attack_kind == 3 and _sweep_block_cd[i] > 0.0:
			continue

		var pts: PackedVector3Array = tn.pts
		var n := pts.size()
		if n < 4:
			continue
		var start_seg := 8 if tn.attack_kind == 3 else maxi(2, n - 8)
		var min_d := 1e9
		var contact_world := Vector3.ZERO
		for k in range(start_seg, n - 1):
			var sa: Vector3 = boss.to_global(pts[k])
			var sb: Vector3 = boss.to_global(pts[k + 1])
			var pair := Geometry3D.get_closest_points_between_segments(sa, sb, cap_a, cap_b)
			var d: float = pair[0].distance_to(pair[1])
			if d < min_d:
				min_d = d
				contact_world = pair[0]

		var tent_r: float = float(tn.BALL_R) * U
		var block_thresh := cap_r + tent_r + 0.65
		var hit_thresh := cap_r + tent_r + 0.12

		if guard_up and min_d <= block_thresh:
			_tent_resolved_serial[i] = tn.attack_serial
			_sweep_block_cd[i] = 1.6
			tn.set_stagger(STAGGER_DURATION)
			boss._spawn_impact(boss.to_local(contact_world), 1.25)
			var p_pos_b: Vector3 = target_player.rig.global_position
			var push: Vector3 = (p_pos_b - contact_world).slide(Vector3.UP).normalized()
			if push.length_squared() < 0.01:
				push = (p_pos_b - ground_position()).slide(Vector3.UP).normalized()
			target_player.on_block(push, P.getf("parry.block_knockback") * 0.62)
			return {
				"hit": false, "parried": true, "melee": true,
				"pos": contact_world, "normal": push, "push": push,
			}

		if min_d <= hit_thresh:
			_tent_resolved_serial[i] = tn.attack_serial
			_sweep_block_cd[i] = 0.75
			var p_pos_h: Vector3 = target_player.rig.global_position
			var push2: Vector3 = (p_pos_h - contact_world).slide(Vector3.UP).normalized()
			if push2.length_squared() < 0.01:
				push2 = Vector3.FORWARD
			target_player.hurt(damage, push2, "死于 Leviathan (Nova-05) 的机械触手")
			return {"hit": true, "pos": contact_world, "normal": push2}

	return {"hit": false}


func _get_hud():
	if level == null:
		return null
	var host: Node = level.get_parent()
	if host == null:
		return null
	return host.get("hud")
