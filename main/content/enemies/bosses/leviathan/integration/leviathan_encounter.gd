extends "res://src/game/encounter_unit.gd"
## LEVIATHAN (Nova-05) 船坞最终 Boss 接入层（1.5x 尺度 + 主动架刀格挡 + 一/二阶段 AI）。
##
## 一阶段（live > 3）：
##   - 直视 Boss 本体无惩罚（不触发麦克斯韦之瞳格挡，也不充能激光）；
##   - 玩家靠近 Boss 8 m 内时提高攻击触手上限与调度频率；
##   - 触手横扫（attack 3）始终以玩家所在方位为中心覆盖扇面；
##   - idle 摆动触手严格保持在玩家周围 3 m 之外；
##   - Boss 始终面朝玩家（通过抬起支撑腿换位实现转向）；
##   - 提供 melee_threat() 接入 Vesper 主动迎击架刀：玩家右键格挡时会真实举剑迎击触手，
##     格挡成功后触手在当前位置原地硬直小幅摆动（长度不变、玩家伸手可及），挥剑即可斩断。
## 二阶段（live <= 3，外壳完全开启、核心强烈红光）：
##   - Boss 直接转动球体并同步转动触手，始终面朝玩家；
##   - 实时计时玩家直视 Boss 球形本体的累计时长（8 条触手不计入）；
##   - 直视时播放高频警报音效 gaze_alert，满 0.5 s 立刻发射不可格挡的致死激光。

const BOSS_SCRIPT_PATH := "res://team/leviathan/scripts/boss/boss.gd"
const U := 1.0 / 0.547
const BOSS_SCALE_MUL := 1.5
const METERS_PER_UNIT := 0.547
const PHASE2_GAZE_LIMIT := 1.00
const PHASE2_GAZE_DECAY := 1.45
const STAGGER_DURATION := 1.65
const TENTACLE_MAX_HP := 2.0
const PROXIMITY_RADIUS_M := 8.0
const IDLE_KEEPOUT_M := 3.0

var boss: Node3D
var _tent_hp: Array[float] = []
var _tent_resolved_serial: Array[int] = []
var _sweep_block_cd: Array[float] = []
var _gaze_timer := 0.0
var _gaze_alert_cd := 0.0
var _pending_laser_kill := false
var _laser_fired_this_gaze := false
var _prev_phase := 1
var _death_fx_t := 0.0


func _ready() -> void:
	kind = "boss"
	enemy_id = "leviathan"
	display_name = "Leviathan (Nova-05)"
	weapon_name = "机械触手"
	damage = 999.0
	scale_factor = 3.6 * BOSS_SCALE_MUL
	set_health(8.0)

	var boss_script: Script = load(BOSS_SCRIPT_PATH)
	boss = boss_script.new()
	boss.name = "LeviathanCore"
	boss.scale = Vector3.ONE * (U * BOSS_SCALE_MUL)
	boss.auto_laser = false
	boss.external_laser_control = true
	boss.idle_keepout_r = IDLE_KEEPOUT_M / BOSS_SCALE_MUL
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
	visible = true
	set_health(8.0)
	_init_limb_state()
	if boss != null:
		boss.visible = true
		boss.manual = true
		boss.auto_laser = false
		boss.external_laser_control = true
		boss.idle_keepout_r = IDLE_KEEPOUT_M / BOSS_SCALE_MUL
		boss.reset_boss()
		boss.sim_step(0.016)


func blocks_when_seen() -> bool:
	return false


func hit_reach() -> float:
	return 72.0


func ground_position() -> Vector3:
	if boss == null:
		return global_position
	var bc: Vector3 = boss.to_global(boss.body_center)
	return Vector3(bc.x, global_position.y, bc.z)


func body_radius() -> float:
	if not alive:
		return 0.0
	if boss != null and boss.get("BODY_R") != null:
		return float(boss.BODY_R) * U * BOSS_SCALE_MUL
	return 1.5 * U * BOSS_SCALE_MUL


func body_height() -> float:
	return 7.5 * U * BOSS_SCALE_MUL


func center() -> Vector3:
	if boss == null:
		return global_position + Vector3.UP * (6.0 * U * BOSS_SCALE_MUL)
	return boss.to_global(boss.body_center)


func mark_radius() -> float:
	return 2.0 * U * BOSS_SCALE_MUL


## 仅判定 Boss 本体球壳是否在屏幕内（严格排除 8 条触手/腿）。
func is_body_on_screen(cam: Camera3D, wall_segs: Array = []) -> bool:
	if cam == null or boss == null or not alive:
		return false
	var body_world: Vector3 = boss.to_global(boss.body_center)
	var body_r: float = float(boss.BODY_R) * U * BOSS_SCALE_MUL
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

		# 一阶段靠近 8m 内时提高攻击触手数量与调度频率
		var horiz_m := Vector2(p_world.x - global_position.x, p_world.z - global_position.z).length() * METERS_PER_UNIT
		if boss.phase == 1 and horiz_m <= PROXIMITY_RADIUS_M:
			boss.set_param("attack_max", 4.0)
		else:
			boss.set_param("attack_max", 2.0)

	boss.auto_roles = (level != null and level.state == "fight" and player != null and player.alive)
	boss.sim_step(dt)

	for i in _sweep_block_cd.size():
		if _sweep_block_cd[i] > 0.0:
			_sweep_block_cd[i] = maxf(0.0, _sweep_block_cd[i] - dt)

	# 二阶段切换：通知关卡熄灯/警报灯/墙面投影，同时强化红核
	if boss.phase == 2 and _prev_phase != 2:
		_prev_phase = 2
		_gaze_timer = 0.0
		_gaze_alert_cd = 0.0
		_laser_fired_this_gaze = false
		Snd.play_at("slam", center(), {"gain": 1.45, "prio": 4})
		if Fx != null:
			Fx.shake(1.2)
			Fx.screen_flash(0.32, Color(1.0, 0.18, 0.06))
		if level != null and level.has_method("on_boss_phase2"):
			level.call("on_boss_phase2")
		if hud != null:
			hud.show_banner("LEVIATHAN · 二阶段", "主灯熄灭 —— 勿直视红核，观察墙面影子与听声格挡！", 2.8)

	# 二阶段注视计时与不可格挡致死激光（仅本体球，触手不计入）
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
				Snd.play_at("gaze_alert", center(), {"gain": 1.2 + 0.35 * frac, "prio": 4})
			if _gaze_timer >= PHASE2_GAZE_LIMIT and not _laser_fired_this_gaze:
				_laser_fired_this_gaze = true
				_pending_laser_kill = true
				boss.fire_laser_instant()
				Snd.play_at("laser", center(), {"gain": 1.7, "prio": 4})
				if Fx != null:
					Fx.screen_flash(0.55, Color(1.0, 0.18, 0.05))
					Fx.shake(1.5)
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

	hp = maxf(1.0, float(boss.live))
	# 无血量条、无虚化进度条（斩中红眼即胜利）
	if hud != null:
		hud.set_boss_health("", 0.0, 0.0)
		hud.set_boss_phase("", "", 0.0, false)


## 接入 Vesper 主动格挡拦截系统（Intercept.melee_threat）：
## 当任意触手即将击中玩家时返回精确的拦截点/法向/刀轴/ETA，使玩家按下右键时真实举剑迎击。
func melee_threat(target_player: PlayerUnit, _margin: float) -> Dictionary:
	if boss == null or not alive or target_player == null or not target_player.alive:
		return {"ok": false}
	var p_pos: Vector3 = target_player.rig.global_position
	var p_chest := p_pos + Vector3.UP * (1.15 * U)
	var lead: float = maxf(P.getf("parry.plan_lead"), 0.55)
	var best := {"ok": false}
	var best_eta := 1e9

	for i in boss.tents.size():
		var tn = boss.tents[i]
		if not tn.alive or tn.role != "attack" or tn.attack_t < 0.0:
			continue
		if tn.attack_kind != 3 and _tent_resolved_serial[i] == tn.attack_serial:
			continue
		if tn.attack_kind == 3 and _sweep_block_cd[i] > 0.0:
			continue
		var pts: PackedVector3Array = tn.pts
		if pts.size() < 4:
			continue

		var eta := 999.0
		var threat_src: Vector3 = boss.to_global(tn.tip)
		var motion_dir := Vector3.ZERO
		match tn.attack_kind:
			1, 2:
				var hit_t: float = tn.attack_hit_t
				if tn.attack_t > tn.attack_rec_t:
					continue
				eta = maxf(0.02, hit_t - tn.attack_t)
				var tgt_w: Vector3 = boss.to_global(tn.attack_target)
				if tgt_w.distance_to(p_chest) > 7.5 * U and threat_src.distance_to(p_chest) > 8.5 * U:
					continue
				motion_dir = (p_chest - threat_src).normalized()
			3:
				if tn.attack_t < 1.15 or tn.attack_t > 5.35:
					continue
				# 找到横扫触手离玩家最近的一段
				var min_d := 1e9
				var closest_pt := threat_src
				for k in range(6, pts.size() - 1):
					var wp: Vector3 = boss.to_global(pts[k])
					var d := wp.distance_to(p_chest)
					if d < min_d:
						min_d = d
						closest_pt = wp
				if min_d > 11.0 * U:
					continue
				threat_src = closest_pt
				eta = clampf(min_d / (16.0 * U), 0.03, lead)
				motion_dir = (p_chest - threat_src).normalized()
			_:
				continue

		if eta <= lead and eta < best_eta:
			best_eta = eta
			var normal := (threat_src - p_chest).normalized()
			if normal.length_squared() < 0.01:
				normal = (ground_position() - p_pos).slide(Vector3.UP).normalized()
			var axis := normal.cross(Vector3.UP)
			if axis.length_squared() < 0.01:
				axis = Vector3.RIGHT
			else:
				axis = axis.normalized()
			# 拦截点放在玩家胸前迎向触手来路的位置（机械臂可达域内）
			var point := p_chest + normal * 1.12
			swung_serial = tn.attack_serial * 10 + i
			best = {
				"ok": true,
				"kind": "melee",
				"point": point,
				"axis": axis,
				"normal": normal,
				"eta": eta,
				"enemy": self,
				"tentacle_idx": i,
			}
	return best


func hud_alert(target_player: PlayerUnit) -> bool:
	var th := melee_threat(target_player, 0.25)
	return bool(th.get("ok", false)) and float(th.get("eta", 99.0)) <= 0.45


## 提供存活触手的分段圆柱碰撞体（idle 触手离玩家 ≥3m 不会被误砍；硬直触手放宽受击半径方便反击斩断）。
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
		var r_bonus := 0.42 if tn.role == "stagger" else 0.16
		var r_world: float = (float(tn.BALL_R) + r_bonus) * U * BOSS_SCALE_MUL
		var step_i := 3
		var k := 4
		while k < n - 1:
			var k2 := mini(k + step_i, n - 1)
			var a: Vector3 = boss.to_global(pts[k])
			var b: Vector3 = boss.to_global(pts[k2])
			parts.append({"a": a, "b": b, "r": r_world, "tentacle_idx": i})
			k = k2
	# 始终暴露红眼/核心受击体（二阶段开启或落地后触手可及，斩中红眼即直接胜利）
	var bc: Vector3 = center()
	var eye_p: Vector3 = _red_eye_world_pos()
	parts.append({"a": bc - Vector3.UP * (1.25 * U * BOSS_SCALE_MUL),
		"b": bc + Vector3.UP * (1.25 * U * BOSS_SCALE_MUL),
		"r": 2.15 * U * BOSS_SCALE_MUL, "tentacle_idx": -1, "is_eye": true})
	if eye_p.distance_to(bc) > 0.25 * U:
		parts.append({"a": eye_p - Vector3.UP * (0.75 * U * BOSS_SCALE_MUL),
			"b": eye_p + Vector3.UP * (0.75 * U * BOSS_SCALE_MUL),
			"r": 1.45 * U * BOSS_SCALE_MUL, "tentacle_idx": -1, "is_eye": true})
	return parts


func _red_eye_world_pos() -> Vector3:
	if boss != null and boss.rig != null and boss.rig.get("eye_slide") != null and is_instance_valid(boss.rig.eye_slide):
		return boss.rig.eye_slide.global_position
	return center()


func _is_red_eye_hit(hit_point: Vector3) -> bool:
	if boss == null:
		return false
	var bc := center()
	var eye_p := _red_eye_world_pos()
	var eye_r := (float(boss.BODY_R) + 0.75) * U * BOSS_SCALE_MUL
	var d_eye := minf(hit_point.distance_to(eye_p), hit_point.distance_to(bc))
	if d_eye > eye_r:
		return false
	# 若无存活触手，或命中点离红眼/球核比任何存活触手更近，则判定为斩中红眼
	var best_tent_d := 1e9
	var local_pt: Vector3 = boss.to_local(hit_point)
	for i in boss.tents.size():
		var tn = boss.tents[i]
		if not tn.alive or tn.role == "explode" or tn.role == "dead":
			continue
		var pts: PackedVector3Array = tn.pts
		for k in range(3, pts.size()):
			var d := pts[k].distance_to(local_pt) * U * BOSS_SCALE_MUL
			if d < best_tent_d:
				best_tent_d = d
	return boss.live <= 0 or d_eye <= best_tent_d + 0.65 * U


func hurt_by_blade(amount: float, normal: Vector3, _knock: float,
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
	# 斩中红眼/核心 -> 立刻胜利（进入结局 CG）！
	if _is_red_eye_hit(hit_point):
		boss._spawn_impact(boss.to_local(hit_point), 2.4)
		_die_leviathan()
		return
	var best_idx := _find_hit_tentacle(hit_point)
	if best_idx < 0:
		return
	var tn = boss.tents[best_idx]
	if tn.role == "stagger":
		_tent_hp[best_idx] = 0.0
	else:
		_tent_hp[best_idx] -= 1.0
	boss._spawn_impact(boss.to_local(hit_point), 1.25)
	if _tent_hp[best_idx] <= 0.0:
		boss.cut_tentacle(best_idx)
		Snd.play_at("slam", hit_point, {"gain": 1.25, "prio": 4})
		if Fx != null:
			Fx.shake(0.9)
			Fx.impact_ring(hit_point, 4.5, 1.6)
	elif tn.role == "support":
		boss.on_support_hit(best_idx)
	# 砍断所有触手不会直接判胜，需斩中暴露的红眼才胜利
	hp = maxf(1.0, float(boss.live))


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
			var score := d - (0.85 if tn.role == "stagger" else 0.0)
			if score < best_d:
				best_d = score
				best_idx = i
	return best_idx


func _die_leviathan() -> void:
	if not alive:
		return
	alive = false
	_dead_t = 3.5
	_gaze_timer = 0.0
	_pending_laser_kill = false
	boss.auto_roles = false
	boss.laser_state = "idle"
	boss._hide_beam()
	var c := center()
	boss._spawn_impact(boss.body_center, 3.2)
	boss.spawn_burst(boss.body_center, 2.8, 2.8)
	boss.spawn_burst(boss.body_center + Vector3(1.2, 0.7, -0.9), 2.2, 2.4)
	boss.spawn_burst(boss.body_center + Vector3(-1.1, -0.5, 1.0), 2.3, 2.5)
	Snd.play_at("death", c, {"gain": 1.6, "prio": 4})
	if Fx != null:
		Fx.death_burst(c)
		Fx.shake(1.8)
		Fx.screen_flash(0.48, Color(1.0, 0.55, 0.20))
	var hud = _get_hud()
	if hud != null:
		hud.set_boss_health("", 0.0, 0.0)
		hud.set_boss_phase("", "", 0.0, false)
	if level != null:
		level.on_enemy_died(self)


## 每帧由 Combat.enemy_swing() 调用：
##   1) 二阶段注视满 0.5s 的激光绝对不可格挡，直接摧毁玩家；
##   2) 触手攻击可被玩家格挡（is_guard_up / is_parrying），格挡成功后触手原地硬直小幅摆动供挥剑斩断。
func resolve_attack(target_player: PlayerUnit) -> Dictionary:
	if boss == null or not alive or target_player == null or not target_player.alive:
		return {"hit": false}

	if _pending_laser_kill:
		_pending_laser_kill = false
		var p_pos: Vector3 = target_player.rig.global_position
		var push: Vector3 = (p_pos - ground_position()).slide(Vector3.UP).normalized()
		if push.length_squared() < 0.01:
			push = Vector3.FORWARD
		if not P.getb("rules.god_mode"):
			target_player.invuln = 0.0
			target_player.hp = 0.0
		target_player.hurt(9999.0, push, "死于 Leviathan (Nova-05) 的麦克斯韦受激激光")
		return {"hit": true, "unblockable": true, "pos": p_pos + Vector3.UP * (1.1 * U), "normal": push}

	var cap: Dictionary = target_player.capsule()
	var cap_a: Vector3 = cap["a"]
	var cap_b: Vector3 = cap["b"]
	var cap_r: float = float(cap["r"])
	var guard_up: bool = P.getb("parry.melee_block") and (target_player.is_guard_up() or target_player.is_parrying())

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
		var start_seg := 6 if tn.attack_kind == 3 else maxi(2, n - 10)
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

		var tent_r: float = float(tn.BALL_R) * U * BOSS_SCALE_MUL
		var block_thresh := cap_r + tent_r + 1.05
		var hit_thresh := cap_r + tent_r + 0.16

		if guard_up and min_d <= block_thresh:
			_tent_resolved_serial[i] = tn.attack_serial
			_sweep_block_cd[i] = 1.8
			tn.set_stagger(STAGGER_DURATION)
			boss._spawn_impact(boss.to_local(contact_world), 1.35)
			var p_pos_b: Vector3 = target_player.rig.global_position
			var push: Vector3 = (p_pos_b - contact_world).slide(Vector3.UP).normalized()
			if push.length_squared() < 0.01:
				push = (p_pos_b - ground_position()).slide(Vector3.UP).normalized()
			# 轻微后推，确保硬直触手仍在玩家挥剑可及范围内
			target_player.on_block(push, P.getf("parry.block_knockback") * 0.35)
			return {
				"hit": false, "parried": true, "melee": true,
				"pos": contact_world, "normal": push, "push": push,
			}

		if min_d <= hit_thresh:
			_tent_resolved_serial[i] = tn.attack_serial
			_sweep_block_cd[i] = 0.85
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
