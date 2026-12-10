extends "res://src/game/level.gd"
## 三号船坞（最终关）关卡流程控制器：
##   - 开场自动播放外太空飞入 + 插剑滑行刹车 CG（hangar_cg.gd）；
##   - 战斗开始播企业董事局广播，迎战 1.5x Leviathan (Nova-05)；
##   - 一阶段亮度适中；进入二阶段后所有常规灯熄灭，只留单向聚光灯 + 红色警报灯 +
##     Boss 中央强烈红光，并开启 WallShadow 将 Boss 与主角的清晰影子投射到对侧巨墙；
##   - 击败 Boss 后能量屏障解除，播蓄力（头灯变暗 + 剑刃变长变粗）→ 旋转扔剑 + 巨型剑气 →
##     100m 逃生飞船爆炸 → Nova0 对话 → 整船引爆完整 CG。

const LeviathanEncounter := preload("res://src/game/leviathan_encounter.gd")
const HangarCG := preload("res://hangar/src/arena/hangar_cg.gd")
const U := 1.0 / 0.547

const INTRO_LINES := [
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "Sivi，这艘飞船真的要爆炸了。", "dur": 2.6, "voice": "04_dock/executive_01"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "拜你所赐，明年人类的单休取消了，额外的 52 天工作日会补偿我们损失的资产。", "dur": 4.0, "voice": "04_dock/executive_02"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "你会死在这里，在爆炸的飞船上，而我们安全撤离，在下个月登上新飞船。", "dur": 3.8, "voice": "04_dock/executive_03"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "而在此之前，你可以和你的心上人告别——或者更准确地说，Nova-05 型战斗机器人。", "dur": 4.2, "voice": "04_dock/executive_04"},
]

var _boss
var _cg: HangarCG
var _phase2_dark := false
var _alarm_t := 0.0
var _drone_t := 0.0
var _broadcast_idx := -1
var _broadcast_t := 0.0
var _broadcast_dur := 0.0


func start_level() -> void:
	super.start_level()
	_reset_hangar_state()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	await super.start_level_async(loading)
	var tree := get_tree()
	if tree != null:
		await tree.process_frame
	_reset_hangar_state(true)
	if tree != null:
		await tree.process_frame
	if "--skip-cg" not in TurnSession.level_arguments():
		var hud = get_parent().get("hud") if get_parent() != null else null
		_cg.start_intro(self, player, _boss, cam.camera if cam != null else null, hud, arena)
	else:
		on_intro_cg_finished()
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func _reset_hangar_state(defer_cg := false) -> void:
	TurnEnemyAudio.stop_voice()
	if _cg == null or not is_instance_valid(_cg):
		_cg = HangarCG.new()
		_cg.name = "HangarCG"
		add_child(_cg)
	_cg.reset()

	# 安装 WallShadow（参考灯墙之厅），一阶段关闭，二阶段熄灯后开启清晰投射 Boss + 主角影子
	_setup_shadows()
	if shadow != null and is_instance_valid(shadow):
		shadow.set_enabled(false)
		shadow.set_intensity(0.92)
		shadow.set_softness(0.35)

	_phase2_dark = false
	_alarm_t = 0.0
	_drone_t = 0.0
	_broadcast_idx = -1
	_broadcast_t = 0.0
	_broadcast_dur = 0.0
	_apply_phase_lighting(false)
	_reset_scene_rigs()
	_hide_sub()

	# 开场播外太空飞入插剑刹车 CG（可通过 --skip-cg 跳过以便快速调参）
	if not defer_cg:
		if "--skip-cg" not in TurnSession.level_arguments():
			var hud = get_parent().get("hud") if get_parent() != null else null
			_cg.start_intro(self, player, _boss, cam.camera if cam != null else null, hud, arena)
		else:
			on_intro_cg_finished()
		if MonsterAudit.is_enabled():
			setup_random_monster_collision_test.call_deferred()


func _spawn_enemies() -> void:
	_boss = LeviathanEncounter.new()
	_boss.name = "Leviathan"
	_boss.level = self
	add_child(_boss)
	_boss.global_position = Vector3.ZERO
	_boss.spawn_xf = _boss.global_transform
	enemies.append(_boss)


func _spawn_enemies_async(_loading: Node = null) -> void:
	_spawn_enemies()
	var tree := get_tree()
	if tree != null:
		await tree.process_frame


func _clamp_enemy(_enemy) -> void:
	pass


func _setup_shadows() -> void:
	var slots: Array = arena.get("wall_slots", [])
	var lamps: Array = arena.get("lamps", [])
	if slots.size() < 1:
		return
	shadow = WallShadow.new()
	shadow.name = "BossShadow"
	add_child(shadow)
	shadow.setup(slots, {
		"intensity": 0.98,
		"softness": 0.22,
		"screen_dist": 340.0 * U,
		"mask_width": 1024,
		"mask_hz": 1,
	})
	shadow.set_caster_scale(1.65)
	shadow.set_lamps(lamps)
	if player != null and player.rig != null:
		shadow.add_caster(player.rig)
	for e in enemies:
		if is_instance_valid(e) and e.rig != null:
			shadow.add_caster(e.rig)


func is_in_cinematic() -> bool:
	return _cg != null and _cg.running


func skip_cinematic() -> void:
	if _cg != null and _cg.running and _cg.has_method("skip"):
		_cg.call("skip")


func step_cinematic(real_dt: float) -> bool:
	_animate_drones(real_dt)
	if _cg != null and _cg.running:
		if _boss != null and is_instance_valid(_boss) and _boss.boss != null:
			# 结局 CG 中仅在前 2.8s 播放 Boss 爆炸粒子，之后彻底冻结避免已死 Boss 发射激光
			if _cg.mode == HangarCG.Mode.INTRO or (_cg.mode == HangarCG.Mode.FINALE and _cg.t < 2.85):
				if _cg.mode == HangarCG.Mode.INTRO:
					_boss.boss.auto_roles = false
					if player != null and player.rig != null:
						var p_world: Vector3 = player.rig.global_position
						var local_ground: Vector3 = _boss.boss.to_local(p_world)
						var local_chest: Vector3 = _boss.boss.to_local(p_world + Vector3.UP * (1.15 * U))
						_boss.boss.set_target(local_chest, local_ground)
				_boss.boss.sim_step(minf(real_dt, 0.04))
		return _cg.step(real_dt)
	return false


func on_intro_cg_finished() -> void:
	P.set_value("cam.mode", "first")
	if cam != null:
		cam.set_first_person(true)
		if cam.camera != null:
			cam.camera.make_current()
		cam.snap(arena)
	state = "fight"
	state_t = 0.0
	_broadcast_idx = -1
	_broadcast_t = 0.0
	_hide_sub()


func _play_broadcast_line(idx: int) -> void:
	var line: Dictionary = INTRO_LINES[idx]
	var voice_cue := String(line.get("voice", ""))
	var vlen := TurnEnemyAudio.play_voice(voice_cue) if not voice_cue.is_empty() else 0.0
	_broadcast_dur = maxf(float(line["dur"]), vlen + 0.30)
	_show_line(String(line["speaker"]), String(line["text"]), _broadcast_dur)


func on_boss_phase2() -> void:
	if _phase2_dark:
		return
	_phase2_dark = true
	_apply_phase_lighting(true)
	if shadow != null and is_instance_valid(shadow):
		shadow.set_enabled(true)
		shadow.set_intensity(0.94)
		shadow.set_softness(0.32)


func on_enemy_died(_e) -> void:
	if alive_count() == 0 and state in ["intro", "fight"]:
		TurnEnemyAudio.stop_voice()
		_broadcast_idx = -1
		state = "finale_cg"
		state_t = 0.0
		_hide_sub()
		var hud = get_parent().get("hud") if get_parent() != null else null
		_cg.start_finale(self, player, _boss, cam.camera if cam != null else null, hud, arena)


func on_finale_cg_finished() -> void:
	state = "clear"
	state_t = 0.0


func supports_wave_death_cg() -> bool:
	return false


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	_animate_drones(dt)

	# 保持二阶段投影巨墙的高对比度与完整尺度（防止基类覆盖）
	if shadow != null and is_instance_valid(shadow) and _phase2_dark:
		if absf(shadow.intensity - 0.98) > 0.01:
			shadow.set_intensity(0.98)
		if absf(shadow.softness - 0.22) > 0.01:
			shadow.set_softness(0.22)
		if absf(shadow.caster_scale - 1.65) > 0.01:
			shadow.set_caster_scale(1.65)

	# 掉出悬空战斗平台坠入深渊致死
	if state == "fight" and player != null and player.alive and player.rig != null:
		if player.rig.global_position.y < -16.0 * U:
			player.invuln = 0.0
			player.hp = 0.0
			player.hurt(9999.0, Vector3.UP, "坠入三号船坞深渊")

	# 二阶段红色警报灯微弱局部脉冲闪烁（保持全局深暗以突出聚光灯剪影）
	if _phase2_dark:
		_alarm_t += dt
		var p2 := _find_rig("Phase2LightsRig")
		if p2 != null:
			var pulse := 0.25 + 0.75 * pow(0.5 + 0.5 * sin(_alarm_t * 6.5), 2.0)
			for c in p2.get_children():
				if c is OmniLight3D and c.light_color.g < 0.15:
					(c as OmniLight3D).light_energy = 14.0 * pulse

	# 开场广播字幕（不阻塞战斗）
	if _broadcast_idx >= 0 and _broadcast_idx < INTRO_LINES.size():
		if not player.alive:
			TurnEnemyAudio.stop_voice()
			_hide_sub()
			_broadcast_idx = -1
		else:
			_broadcast_t += dt
			if _broadcast_t >= _broadcast_dur:
				_broadcast_t = 0.0
				_broadcast_idx += 1
				if _broadcast_idx < INTRO_LINES.size():
					_play_broadcast_line(_broadcast_idx)
				else:
					_hide_sub()
					_broadcast_idx = -1


func _apply_phase_lighting(is_phase2: bool) -> void:
	var p1 := _find_rig("Phase1LightsRig")
	var p2 := _find_rig("Phase2LightsRig")
	if p1 != null:
		p1.visible = not is_phase2
	if p2 != null:
		p2.visible = is_phase2
	var we := _find_rig("HangarEnvRig")
	if we is WorldEnvironment and (we as WorldEnvironment).environment != null:
		var env: Environment = (we as WorldEnvironment).environment
		if is_phase2:
			env.ambient_light_color = Color(0.08, 0.012, 0.012)
			env.ambient_light_energy = 0.025
			env.tonemap_exposure = 0.80
		else:
			env.ambient_light_color = Color(0.15, 0.20, 0.26)
			env.ambient_light_energy = 0.18
			env.tonemap_exposure = 0.92


func _reset_scene_rigs() -> void:
	var bn := _find_rig("EnergyBarrierRig")
	if bn != null:
		bn.visible = true
		for c in bn.get_children():
			if c is MeshInstance3D and c.material_override is ShaderMaterial:
				(c.material_override as ShaderMaterial).set_shader_parameter("dissolve", 0.0)
	var sn := _find_rig("EscapeShipRig")
	if sn != null:
		sn.visible = true
	var cn := _find_rig("ShipClampsRig")
	if cn != null:
		cn.visible = true


func _animate_drones(dt: float) -> void:
	_drone_t += dt
	var drones: Array = arena.get("drones", [])
	for d in drones:
		var n = d.get("node")
		if n is Node3D and is_instance_valid(n):
			var c: Vector3 = d["center"]
			var r: float = float(d["r"])
			var a: float = _drone_t * float(d["sp"]) + float(d["ph"])
			(n as Node3D).position = c + Vector3(cos(a) * r, sin(a * 1.7) * 1.6 * U, sin(a) * r * 0.5)
			(n as Node3D).rotation.y = -a


func _find_rig(node_name: String) -> Node:
	if arena_node == null or not is_instance_valid(arena_node):
		return null
	return arena_node.find_child(node_name, true, false)


func _show_line(speaker: String, txt: String, duration := 6.0) -> void:
	var hud = get_parent().get("hud") if get_parent() != null else null
	if hud != null and hud.has_method("show_message"):
		# 船坞广播用自己的广播提示音，避免和通用弹窗 ui_ping 重叠
		hud.show_message(speaker, txt, false, duration, "broadcast_ping")


func _hide_sub() -> void:
	var hud = get_parent().get("hud") if get_parent() != null else null
	if hud != null and hud.has_method("clear_message"):
		hud.clear_message()


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	return cam.camera.is_position_in_frustum(enemy.center()) and melee_clear(cam.camera.global_position, enemy.center())


func setup_random_monster_collision_test(seed_override := -1) -> void:
	if is_in_cinematic():
		skip_cinematic()
	on_intro_cg_finished()
	for idx_e in range(enemies.size() - 1, -1, -1):
		if enemies[idx_e] != _boss:
			if is_instance_valid(enemies[idx_e]):
				enemies[idx_e].queue_free()
			enemies.remove_at(idx_e)
	archers.clear()
	var p_xf: Transform3D = arena.get("player_spawn", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 26.0 * U)))
	player.reset(p_xf)
	player.rig.ground_height = p_xf.origin.y
	P.set_value("rules.god_mode", true)
	var center_p := Vector3(0.0, p_xf.origin.y, p_xf.origin.z * 0.56)
	center_p.y = sentinel_support_floor(center_p)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(9)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("hangar", 9, s_val, false)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var rad := arng.randf_range(0.20, 0.70) if i < 2 else arng.randf_range(1.5, 5.2)
		var ang := arng.randf_range(0.0, TAU)
		var sp := MonsterAudit.snap_to_walkable(nav, center_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		_spawn_audit_ground_mob(roster[i], sp, i + 1, 0.0)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies, Callable(self, "_clamp_enemy"))
