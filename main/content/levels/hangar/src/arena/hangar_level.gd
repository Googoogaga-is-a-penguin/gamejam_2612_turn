extends "res://src/game/level.gd"
## 三号船坞（最终关）关卡流程：
##   1. 开场企业高层广播（《gamejam故事剧情设定》飞船-船坞）；
##   2. 中央转盘 Leviathan (Nova-05) 最终 Boss 战（一阶段格挡触手反击 / 二阶段 0.5s 直视警报 + 致死激光）；
##   3. 击败 Leviathan 后，东侧发射架上的企业高层逃生飞行器紧急点火试图升空，玩家斩爆或过载引爆；
##   4. 警报响起并骤停，与 Nova0 最终对话，随后与飞船一同引爆收束。

const LeviathanEncounter := preload("res://src/game/leviathan_encounter.gd")
const Style := preload("res://ui/turn_style.gd")
const U := 1.0 / 0.547

const INTRO_LINES := [
	{"speaker": "AETHEL 董事局 · 逃生艇广播", "text": "Sivi，这艘飞船真的要爆炸了。", "dur": 2.8},
	{"speaker": "AETHEL 董事局 · 逃生艇广播", "text": "拜你所赐，明年人类的单休取消了，额外的 52 天工作日会补偿我们损失的资产。", "dur": 4.2},
	{"speaker": "AETHEL 董事局 · 逃生艇广播", "text": "你会死在这里，在爆炸的飞船上，而我们安全撤离，在下个月登上新飞船。", "dur": 4.0},
	{"speaker": "AETHEL 董事局 · 逃生艇广播", "text": "而在此之前，你可以和你的心上人告别，或者更准确地说——Nova-05 型战斗机器人。", "dur": 4.4},
]

const ESCAPE_LINES := [
	{"speaker": "AETHEL 董事局 · 逃生艇频道", "text": "飞船怎么还没启动？！", "dur": 2.0},
	{"speaker": "AETHEL 董事局 · 逃生艇频道", "text": "来不及了——！", "dur": 1.6},
]

const FINALE_LINES := [
	{"speaker": "自由号 · 舰载警报", "text": "警报：反应堆失控，飞船即将爆炸。", "dur": 2.4, "alarm": true},
	{"speaker": "系统广播", "text": "（警报停止）", "dur": 1.5, "alarm": false},
	{"speaker": "电子音", "text": "其实我不想你来的。", "dur": 2.8, "alarm": false},
	{"speaker": "Sivi", "text": "你是谁？", "dur": 2.0, "alarm": false},
	{"speaker": "Nova0", "text": "我是 Nova0，也许你在实验室里看到过。", "dur": 3.2, "alarm": false},
	{"speaker": "Sivi", "text": "你会死吗？", "dur": 2.2, "alarm": false},
	{"speaker": "Nova0", "text": "会，但和你一起。", "dur": 3.4, "alarm": false},
]

var _boss
var _seq := "intro_broadcast"   # intro_broadcast / fight / escape_launch / escape_destroyed / finale / done
var _seq_t := 0.0
var _line_idx := 0
var _line_t := 0.0
var _escape_destroyed := false
var _escape_lift := 0.0
var _alarm_cd := 0.0

var _sub_layer: CanvasLayer
var _sub_panel: PanelContainer
var _sub_speaker: Label
var _sub_text: Label
var _fade_rect: ColorRect


func start_level() -> void:
	super.start_level()
	_ensure_ui()
	_seq = "intro_broadcast"
	_seq_t = 0.0
	_line_idx = 0
	_line_t = 0.0
	_escape_destroyed = false
	_escape_lift = 0.0
	_alarm_cd = 0.0
	_reset_escape_craft()
	_fade_rect.color = Color(1.0, 0.96, 0.90, 0.0)
	_show_line(INTRO_LINES[0]["speaker"], INTRO_LINES[0]["text"])


func _spawn_enemies() -> void:
	_boss = LeviathanEncounter.new()
	_boss.name = "Leviathan"
	_boss.level = self
	add_child(_boss)
	_boss.global_position = Vector3.ZERO
	_boss.spawn_xf = _boss.global_transform
	enemies.append(_boss)


func _clamp_enemy(_enemy) -> void:
	# Leviathan 锚定于中央转盘，不做地面圆阻挡推移
	pass


func on_enemy_died(_e) -> void:
	if alive_count() == 0 and state in ["intro", "fight"]:
		state = "escape_climax"
		state_t = 0.0
		_seq = "escape_launch"
		_seq_t = 0.0
		_line_idx = 0
		_line_t = 0.0
		_show_line(ESCAPE_LINES[0]["speaker"], ESCAPE_LINES[0]["text"])
		Snd.play_at("gaze_alert", _escape_pos(), {"gain": 1.2, "prio": 4})


func step(dt: float, ctx: Dictionary) -> void:
	super.step(dt, ctx)
	_tick_escape_idle(dt)

	match _seq:
		"intro_broadcast":
			if not player.alive:
				_hide_sub()
				return
			_line_t += dt
			var cur: Dictionary = INTRO_LINES[_line_idx]
			if _line_t >= float(cur["dur"]):
				_line_t = 0.0
				_line_idx += 1
				if _line_idx < INTRO_LINES.size():
					_show_line(INTRO_LINES[_line_idx]["speaker"], INTRO_LINES[_line_idx]["text"])
				else:
					_hide_sub()
					_seq = "fight"
		"fight":
			if not player.alive:
				_hide_sub()
		"escape_launch":
			_step_escape_launch(dt)
		"finale":
			_step_finale(dt)
		"done":
			pass


func _tick_escape_idle(dt: float) -> void:
	var ec := _resolve_escape_craft()
	if ec.is_empty() or _escape_destroyed:
		return
	var mats: Array = ec.get("thruster_mats", [])
	var target_thr := 0.35 if _seq in ["intro_broadcast", "fight"] else 1.65
	for m in mats:
		if m is ShaderMaterial:
			var cur_t := float(m.get_shader_parameter("throttle"))
			m.set_shader_parameter("throttle", lerpf(cur_t, target_thr, clampf(dt * 3.0, 0.0, 1.0)))


func _step_escape_launch(dt: float) -> void:
	_seq_t += dt
	_line_t += dt
	var ec := _resolve_escape_craft()
	var root_n: Node3D = ec.get("node")
	if root_n != null and is_instance_valid(root_n) and not _escape_destroyed:
		# 引擎剧烈抖动、微微离地挣扎但推进器故障卡滞
		_escape_lift = minf(1.8 * U, _escape_lift + dt * 0.45 * U)
		var jitter := Vector3(sin(_seq_t * 39.0) * 0.08, cos(_seq_t * 47.0) * 0.06, sin(_seq_t * 31.0) * 0.08) * U
		var base_pos: Vector3 = ec.get("base_pos", Vector3.ZERO)
		root_n.position = base_pos + Vector3(0.0, _escape_lift, 0.0) + jitter
		var light: OmniLight3D = ec.get("thruster_light")
		if light != null and is_instance_valid(light):
			light.light_energy = 12.0 + 5.0 * absf(sin(_seq_t * 28.0))

	if _line_idx < ESCAPE_LINES.size() - 1 and _line_t >= float(ESCAPE_LINES[_line_idx]["dur"]):
		_line_t = 0.0
		_line_idx += 1
		_show_line(ESCAPE_LINES[_line_idx]["speaker"], ESCAPE_LINES[_line_idx]["text"])

	# 玩家挥刀斩中逃生艇附近，或 3.8s 后推进器临界过载引爆逃生艇
	var hit_by_player := false
	if player != null and player.rig != null and player.rig.in_hit_window():
		if player.rig.global_position.distance_to(_escape_pos()) <= 9.0 * U:
			hit_by_player = true
	if hit_by_player or _seq_t >= 3.8:
		_detonate_escape_craft()


func _detonate_escape_craft() -> void:
	if _escape_destroyed:
		return
	_escape_destroyed = true
	var ec := _resolve_escape_craft()
	var root_n: Node3D = ec.get("node")
	var pos := _escape_pos()
	if root_n != null and is_instance_valid(root_n):
		root_n.visible = false
	Snd.play_at("death", pos, {"gain": 1.8, "prio": 4})
	Snd.play_at("slam", pos, {"gain": 1.6, "prio": 4})
	if Fx != null:
		Fx.death_burst(pos)
		Fx.impact_ring(pos, 12.0, 2.5)
		Fx.shake(1.8)
		Fx.screen_flash(0.65, Color(1.0, 0.52, 0.16))
	if _boss != null and _boss.boss != null:
		var local_e: Vector3 = _boss.boss.to_local(pos)
		_boss.boss.spawn_burst(local_e, 3.6, 3.0)
		_boss.boss.spawn_burst(local_e + Vector3(2.2, 0.8, 1.5), 2.8, 2.6)
		_boss.boss.spawn_burst(local_e + Vector3(-2.0, 1.2, -1.4), 2.6, 2.8)
	_seq = "finale"
	_seq_t = 0.0
	_line_idx = 0
	_line_t = 0.0
	_alarm_cd = 0.0
	_show_line(FINALE_LINES[0]["speaker"], FINALE_LINES[0]["text"])


func _step_finale(dt: float) -> void:
	_seq_t += dt
	_line_t += dt
	var cur: Dictionary = FINALE_LINES[_line_idx]
	if bool(cur.get("alarm", false)):
		_alarm_cd -= dt
		if _alarm_cd <= 0.0:
			_alarm_cd = 0.55
			Snd.play_at("gaze_alert", player.rig.global_position if player != null else Vector3.ZERO,
				{"gain": 0.95, "prio": 4})
	if _line_t >= float(cur["dur"]):
		_line_t = 0.0
		_line_idx += 1
		if _line_idx < FINALE_LINES.size():
			_show_line(FINALE_LINES[_line_idx]["speaker"], FINALE_LINES[_line_idx]["text"])
		else:
			# 飞船最终引爆白屏淡出
			_hide_sub()
			Snd.play_at("death", Vector3.ZERO, {"gain": 1.8, "prio": 4})
			if Fx != null:
				Fx.shake(2.0)
			_seq = "done"
			state = "clear"
			state_t = 0.0
	# 最后一句期间画面逐渐泛白，呼应“和飞船全爆了”
	if _line_idx == FINALE_LINES.size() - 1:
		var u := clampf(_line_t / float(cur["dur"]), 0.0, 1.0)
		_fade_rect.color = Color(1.0, 0.92, 0.82, smoothstep(0.45, 1.0, u) * 0.88)


func _reset_escape_craft() -> void:
	var ec := _resolve_escape_craft()
	var root_n: Node3D = ec.get("node")
	if root_n != null and is_instance_valid(root_n):
		root_n.visible = true
		root_n.position = ec.get("base_pos", Vector3.ZERO)



func _resolve_escape_craft() -> Dictionary:
	var ec := _resolve_escape_craft()
	var root_n: Node3D = ec.get("node") if ec.get("node") is Node3D else null
	if (root_n == null or not is_instance_valid(root_n)) and arena_node != null:
		var found := arena_node.find_child("ExecutiveEscapeRig", true, false)
		if found is Node3D:
			root_n = found
			var mats: Array = []
			var tlight: OmniLight3D = null
			for c in root_n.get_children():
				if c is MeshInstance3D and c.material_override is ShaderMaterial:
					var sm := c.material_override as ShaderMaterial
					if sm.shader != null and sm.shader.resource_path.ends_with("hangar_thruster.gdshader"):
						mats.append(sm)
				elif c is OmniLight3D:
					tlight = c
			ec = {
				"node": root_n,
				"base_pos": root_n.position,
				"thruster_mats": mats,
				"thruster_light": tlight,
			}
			arena["escape_craft"] = ec
	return ec

func _escape_pos() -> Vector3:
	var ec := _resolve_escape_craft()
	return ec.get("base_pos", Vector3(28.5, 2.2, 0.0) * U)


func _ensure_ui() -> void:
	if _sub_layer != null and is_instance_valid(_sub_layer):
		return
	_sub_layer = CanvasLayer.new()
	_sub_layer.name = "HangarSubtitleLayer"
	_sub_layer.layer = 45
	add_child(_sub_layer)

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.color = Color(1.0, 0.96, 0.90, 0.0)
	_sub_layer.add_child(_fade_rect)

	_sub_panel = PanelContainer.new()
	_sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_panel.anchor_left = 0.18
	_sub_panel.anchor_right = 0.82
	_sub_panel.anchor_top = 0.80
	_sub_panel.anchor_bottom = 0.93
	_sub_panel.theme = Style.theme()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.78)
	sb.border_color = Color(0.88, 0.56, 0.22, 0.68)
	sb.border_width_left = 3
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_sub_panel.add_theme_stylebox_override("panel", sb)
	_sub_layer.add_child(_sub_panel)

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 6)
	_sub_panel.add_child(vb)

	_sub_speaker = Style.label("", 15, Color(0.96, 0.68, 0.28))
	_sub_speaker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_sub_speaker)

	_sub_text = Style.label("", 22, Color(0.94, 0.96, 0.99))
	_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_sub_text)


func _show_line(speaker: String, txt: String) -> void:
	if _sub_panel == null:
		return
	_sub_speaker.text = speaker
	_sub_text.text = txt
	_sub_panel.visible = true


func _hide_sub() -> void:
	if _sub_panel != null:
		_sub_panel.visible = false
