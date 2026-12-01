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
const Style := preload("res://ui/turn_style.gd")
const U := 1.0 / 0.547

const INTRO_LINES := [
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "Sivi，这艘飞船真的要爆炸了。", "dur": 2.6},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "拜你所赐，明年人类的单休取消了，额外的 52 天工作日会补偿我们损失的资产。", "dur": 4.0},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "你会死在这里，在爆炸的飞船上，而我们安全撤离，在下个月登上新飞船。", "dur": 3.8},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "而在此之前，你可以和你的心上人告别——或者更准确地说，Nova-05 型战斗机器人。", "dur": 4.2},
]

var _boss
var _cg: HangarCG
var _phase2_dark := false
var _alarm_t := 0.0
var _drone_t := 0.0
var _broadcast_idx := -1
var _broadcast_t := 0.0

var _sub_layer: CanvasLayer
var _sub_panel: PanelContainer
var _sub_speaker: Label
var _sub_text: Label


func start_level() -> void:
	super.start_level()
	_ensure_ui()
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
	_apply_phase_lighting(false)
	_reset_scene_rigs()
	_hide_sub()

	# 开场播外太空飞入插剑刹车 CG（可通过 --skip-cg 跳过以便快速调参）
	if "--skip-cg" not in TurnSession.level_arguments():
		var hud = get_parent().get("hud") if get_parent() != null else null
		_cg.start_intro(self, player, _boss, cam.camera if cam != null else null, hud, arena)
	else:
		on_intro_cg_finished()


func _spawn_enemies() -> void:
	_boss = LeviathanEncounter.new()
	_boss.name = "Leviathan"
	_boss.level = self
	add_child(_boss)
	_boss.global_position = Vector3.ZERO
	_boss.spawn_xf = _boss.global_transform
	enemies.append(_boss)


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


func step_cinematic(real_dt: float) -> bool:
	_animate_drones(real_dt)
	if _cg != null and _cg.running:
		if _boss != null and is_instance_valid(_boss) and _boss.boss != null:
			# 结局 CG 中仅在前 2.8s 播放 Boss 爆炸粒子，之后彻底冻结避免已死 Boss 发射激光
			if _cg.mode == HangarCG.Mode.INTRO or (_cg.mode == HangarCG.Mode.FINALE and _cg.t < 2.85):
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
	_broadcast_idx = 0
	_broadcast_t = 0.0
	_show_line(INTRO_LINES[0]["speaker"], INTRO_LINES[0]["text"])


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
		state = "finale_cg"
		state_t = 0.0
		_hide_sub()
		var hud = get_parent().get("hud") if get_parent() != null else null
		_cg.start_finale(self, player, _boss, cam.camera if cam != null else null, hud, arena)


func on_finale_cg_finished() -> void:
	state = "clear"
	state_t = 0.0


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
			_hide_sub()
			_broadcast_idx = -1
		else:
			_broadcast_t += dt
			if _broadcast_t >= float(INTRO_LINES[_broadcast_idx]["dur"]):
				_broadcast_t = 0.0
				_broadcast_idx += 1
				if _broadcast_idx < INTRO_LINES.size():
					_show_line(INTRO_LINES[_broadcast_idx]["speaker"], INTRO_LINES[_broadcast_idx]["text"])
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


func _ensure_ui() -> void:
	if _sub_layer != null and is_instance_valid(_sub_layer):
		return
	_sub_layer = CanvasLayer.new()
	_sub_layer.name = "HangarBroadcastLayer"
	_sub_layer.layer = 44
	add_child(_sub_layer)

	_sub_panel = PanelContainer.new()
	_sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_panel.anchor_left = 0.18
	_sub_panel.anchor_right = 0.82
	_sub_panel.anchor_top = 0.82
	_sub_panel.anchor_bottom = 0.94
	_sub_panel.theme = Style.theme()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.035, 0.055, 0.76)
	sb.border_color = Color(0.88, 0.56, 0.22, 0.65)
	sb.border_width_left = 3
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_sub_panel.add_theme_stylebox_override("panel", sb)
	_sub_panel.visible = false
	_sub_layer.add_child(_sub_panel)

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 4)
	_sub_panel.add_child(vb)
	_sub_speaker = Style.label("", 14, Color(0.96, 0.68, 0.28))
	vb.add_child(_sub_speaker)
	_sub_text = Style.label("", 20, Color(0.94, 0.96, 0.99))
	_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_sub_text)


func _show_line(speaker: String, txt: String) -> void:
	if _sub_panel != null:
		_sub_speaker.text = speaker
		_sub_text.text = txt
		_sub_panel.visible = true


func _hide_sub() -> void:
	if _sub_panel != null:
		_sub_panel.visible = false
