extends Node
## 三号船坞电影过场演出（v4 导演运镜与写实视觉升级）：
##   - Intro CG (5.4s):
##     * 彻底删除角色两侧神秘淡蓝几何体，改为动态半透明风速空气线条（ImmediateMesh）；
##     * 彻底删除离谱黄色地面划痕，改为写实深炭黑金属刮痕 + 极细暗红余烬芯线 + 金属火花；
##     * 修正双手插剑下蹲制动姿态（躯干前压、双手稳握剑柄、剑尖斜刺钢甲板，统一 body+4腿IK 零分离）。
##   - Finale CG (42.0s 变速慢动作 + 多机位运镜):
##     1. (0.0..4.2s) Boss 5 段解体 + 屏障溶解 + 145m 参数化逃生飞船 4 联推进器点火强行起飞；
##     2. (4.2..8.0s) 先双手举剑给剑充能（仅剑刃变长变粗，剑柄 1.0x 不变）；
##     3. (8.0..11.2s) 再切无遮挡脸部/头灯特写 —— 清晰交代能量注入剑身导致头灯与面罩光芒暗淡；
##     4. (11.2..14.8s) 巨刃全貌仰拍 + 变速慢动作过顶甩臂投掷动画；
##     5. (14.8..22.5s) 变速时间缩放（快起手 → 抛物线顶点子弹时间慢镜 → 下切加速冲刺）+ 三机位切换 + 半透明线状尾迹，精准斩中推进器前方发动机舱；
##     6. (22.5..31.5s) 推进器熄灭，光线步进体积火焰自发动机舱向全舰缓慢扩散引爆；
##     7. (31.5..42.0s) 警报骤停 + Nova0 终章对话 + 母舰白光引爆。

const CommVisor := preload("res://ui/comm_visor.gd")
const Style := preload("res://ui/turn_style.gd")
const U := 1.0 / 0.547

enum Mode { NONE, INTRO, FINALE }

const INTRO_DUR := 5.4
const FINALE_DUR := 64.8

const INTRO_DIALOGUE := [
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "Sivi，这艘飞船真的要爆炸了。", "dur": 2.6, "voice": "04_dock/executive_01"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "拜你所赐，明年人类的单休取消了，额外的 52 天工作日会补偿我们损失的资产。", "dur": 4.0, "voice": "04_dock/executive_02"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "你会死在这里，在爆炸的飞船上，而我们安全撤离，在下个月登上新飞船。", "dur": 3.8, "voice": "04_dock/executive_03"},
	{"speaker": "AETHEL 董事局 · 逃生舰广播", "text": "而在此之前，你可以和你的心上人告别——或者更准确地说，Nova-05 型战斗机器人。", "dur": 4.2, "voice": "04_dock/executive_04"},
]

const FINALE_DIALOGUE := [
	{"t": 2.4,  "dur": 6.9, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "飞船怎么还没启动？！主引擎紧急点火——强行起飞！", "voice": "04_dock/executive_05"},
	{"t": 17.5, "dur": 5.3, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "那是什么飞过来了？！规避——来不及了！！", "voice": "04_dock/executive_06"},
	{"t": 22.8, "dur": 2.6, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "发动机舱被劈穿了！推进器失控！！", "voice": ""},
	{"t": 31.5, "dur": 4.5, "speaker": "自由号 · 舰载警报", "text": "警报：反应堆临界，飞船即将爆炸。", "alarm": true, "voice": "05_ending/system_01"},
	{"t": 36.1, "dur": 1.2, "speaker": "系统广播", "text": "（警报骤停）", "voice": ""},
	{"t": 37.4, "dur": 4.2, "speaker": "电子音", "text": "其实我不想你来的。", "voice": "05_ending/nova_01"},
	{"t": 41.7, "dur": 2.9, "speaker": "Sivi", "text": "你是谁？", "voice": "05_ending/sivi_01"},
	{"t": 44.7, "dur": 6.8, "speaker": "Nova0", "text": "我是 Nova0，也许你在实验室里看到过。", "voice": "05_ending/nova_02"},
	{"t": 51.6, "dur": 8.1, "speaker": "Sivi", "text": "你会死吗？", "voice": "05_ending/sivi_02"},
	{"t": 59.8, "dur": 3.4, "speaker": "Nova0", "text": "会，但和你一起。", "voice": "05_ending/nova_03"},
]

# 270m 逃生飞船自斩断口(+28m)起爆 -> 向前后两半截双向扩散 -> 巨型连环火球完全吞没遮蔽整艘飞船！
const SHIP_BOOM_STAGES := [
	{"t": 22.55, "off": Vector3( 28.0,  2.0, 20.0), "r": 20.0, "snd": "slam"},
	{"t": 23.35, "off": Vector3( 14.0,  1.0, 22.0), "r": 24.0, "snd": "slam"},
	{"t": 23.85, "off": Vector3( 46.0, -2.0, 20.0), "r": 26.0, "snd": "slam"},
	{"t": 24.55, "off": Vector3( -6.0,  3.0, 22.0), "r": 32.0, "snd": "slam"},
	{"t": 25.10, "off": Vector3( 64.0, -6.0, 20.0), "r": 34.0, "snd": "death"},
	{"t": 25.75, "off": Vector3(-30.0,  2.0, 22.0), "r": 40.0, "snd": "death"},
	{"t": 26.35, "off": Vector3( 30.0, -4.0, 24.0), "r": 48.0, "snd": "death"},
	{"t": 26.95, "off": Vector3(-52.0, -2.0, 22.0), "r": 50.0, "snd": "death"},
	{"t": 27.55, "off": Vector3(  2.0,  0.0, 26.0), "r": 64.0, "snd": "death"},
	{"t": 28.10, "off": Vector3( 42.0, -6.0, 26.0), "r": 68.0, "snd": "death"},
	{"t": 28.55, "off": Vector3(-24.0, -2.0, 28.0), "r": 74.0, "snd": "death"},
]

var mode: int = Mode.NONE
var running := false
var t := 0.0

var _level: Node
var _player: Node
var _boss: Node
var _play_cam: Camera3D
var _hud: CanvasLayer
var _arena: Dictionary = {}

var _shot_cam: Camera3D
var _fx_root: Node3D
var _wind_mi: MeshInstance3D
var _wind_mesh: ImmediateMesh
var _spark_mi: MeshInstance3D
var _spark_mesh: ImmediateMesh
var _scorch_groove: Node3D
var _thrown_sword_rig: Node3D
var _sword_trail_mi: MeshInstance3D
var _sword_trail_mesh: ImmediateMesh
var _trail_pts: Array = []

var _ship_flash_light: OmniLight3D
var _sub_layer: CanvasLayer
var _sub_visor: CommVisor
var _sub_line_key := ""
var _fade_rect: ColorRect

var _boss_boom_idx := 0
var _ship_boom_idx := 0
var _ship_hidden := false
var _mothership_blown := false
var _spark_cd := 0.0
var _alarm_cd := 0.0
var _ship_escape_x := 0.0

var _saved_body_y := 0.0
var _saved_weapon_parent: Node = null
var _weapon_thrown := false
var _blade_entries: Array = []
var _saved_head_mats: Array = []
var _ship_bursts: Array = []

# 过场音效声部（全部 global：导演镜头离玩家很远，仍要听得见）
var _cg_env_voice := 0          # 入场风切/插剑刮擦
var _cg_env_kind := ""
var _cg_charge_voice := 0       # 剑刃充能
var _cg_low_energy_voice := 0   # 抽干核心的低能量警报
var _cg_whistle_voice := 0      # 巨刃飞行的剑啸
var _cg_reactor_voice := 0      # 反应堆临界警报
var _ship_ignite_played := false
var _intro_timeline: Array = []
var _intro_dur := INTRO_DUR


func _ensure_nodes() -> void:
	if _shot_cam == null or not is_instance_valid(_shot_cam):
		_shot_cam = Camera3D.new()
		_shot_cam.name = "HangarCGCamera"
		_shot_cam.far = 1600.0
		_shot_cam.near = 0.06
		_shot_cam.set_cull_mask_value(2, false) # 绝不渲染 Layer 2 影子代理网格
		add_child(_shot_cam)
	if _fx_root == null or not is_instance_valid(_fx_root):
		_fx_root = Node3D.new()
		_fx_root.name = "HangarCGFXRig"
		add_child(_fx_root)
		_build_cg_props()
	if _sub_layer == null or not is_instance_valid(_sub_layer):
		_sub_layer = CanvasLayer.new()
		_sub_layer.name = "HangarCGUI"
		_sub_layer.layer = 48
		add_child(_sub_layer)

		_fade_rect = ColorRect.new()
		_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_rect.color = Color(1.0, 0.95, 0.88, 0.0)
		_sub_layer.add_child(_fade_rect)

		var frame := MarginContainer.new()
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		frame.offset_top = -250
		frame.offset_bottom = -70
		frame.add_theme_constant_override("margin_left", 37)
		frame.add_theme_constant_override("margin_right", 37)
		frame.theme = Style.theme()
		_sub_layer.add_child(frame)

		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_END
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 10)
		frame.add_child(column)

		_sub_visor = CommVisor.new()
		_fit_sub_visor()
		get_viewport().size_changed.connect(_fit_sub_visor)
		column.add_child(_sub_visor)


func _fit_sub_visor() -> void:
	if _sub_visor != null and is_instance_valid(_sub_visor):
		_sub_visor.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x * 0.56, 480.0, 1020.0)


func _build_cg_props() -> void:
	# 1. 高速飞行与急停空气风速线条（彻底替代此前角色两旁奇怪的淡蓝几何体！）
	_wind_mesh = ImmediateMesh.new()
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.78, 0.88, 0.96, 0.34)
	wmat.emission_enabled = true
	wmat.emission = Color(0.68, 0.82, 0.95)
	wmat.emission_energy_multiplier = 1.4
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.vertex_color_use_as_albedo = true
	_wind_mi = MeshInstance3D.new()
	_wind_mi.mesh = _wind_mesh
	_wind_mi.material_override = wmat
	_wind_mi.visible = false
	_wind_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_wind_mi)

	# 1b. 垂直插剑刮擦钢甲板的高亮金属火花飞溅（ImmediateMesh 保证每帧清晰可见）
	_spark_mesh = ImmediateMesh.new()
	var spmat := StandardMaterial3D.new()
	spmat.albedo_color = Color(1.0, 0.88, 0.55, 0.95)
	spmat.emission_enabled = true
	spmat.emission = Color(1.0, 0.62, 0.14)
	spmat.emission_energy_multiplier = 4.2
	spmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spmat.vertex_color_use_as_albedo = true
	_spark_mi = MeshInstance3D.new()
	_spark_mi.mesh = _spark_mesh
	_spark_mi.material_override = spmat
	_spark_mi.visible = false
	_spark_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_spark_mi)

	# 2. 写实钢甲板划痕：深炭黑拉丝金属槽 + 极细暗红冷却余烬芯线（绝非刺眼亮黄条！）
	_scorch_groove = Node3D.new()
	_scorch_groove.visible = false
	_fx_root.add_child(_scorch_groove)
	var dark_m := BoxMesh.new()
	dark_m.size = Vector3(0.11, 0.018, 6.2) * U
	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.02, 0.022, 0.026)
	dark_mat.metallic = 0.65
	dark_mat.roughness = 0.28
	var dmi := MeshInstance3D.new()
	dmi.mesh = dark_m
	dmi.material_override = dark_mat
	dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scorch_groove.add_child(dmi)

	var ember_m := BoxMesh.new()
	ember_m.size = Vector3(0.024, 0.022, 6.1) * U
	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(0.45, 0.10, 0.03)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(0.75, 0.18, 0.04)
	ember_mat.emission_energy_multiplier = 1.6
	var emi := MeshInstance3D.new()
	emi.mesh = ember_m
	emi.material_override = ember_mat
	emi.position = Vector3(0.0, 0.006 * U, 0.0)
	emi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scorch_groove.add_child(emi)

	# 3. 脱手旋转巨剑容器（直接挂载主角真实 weapon_root）
	_thrown_sword_rig = Node3D.new()
	_thrown_sword_rig.visible = false
	_fx_root.add_child(_thrown_sword_rig)
	var tl := OmniLight3D.new()
	tl.light_color = Color(0.42, 0.86, 1.0)
	tl.light_energy = 24.0
	tl.omni_range = 32.0 * U
	tl.shadow_enabled = false
	_thrown_sword_rig.add_child(tl)

	# 4. 旋转飞剑空中半透明线状/丝带尾迹
	_sword_trail_mesh = ImmediateMesh.new()
	var tr_mat := StandardMaterial3D.new()
	tr_mat.albedo_color = Color(0.42, 0.90, 1.0, 0.52)
	tr_mat.emission_enabled = true
	tr_mat.emission = Color(0.32, 0.86, 1.0)
	tr_mat.emission_energy_multiplier = 4.0
	tr_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tr_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tr_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tr_mat.vertex_color_use_as_albedo = true
	_sword_trail_mi = MeshInstance3D.new()
	_sword_trail_mi.mesh = _sword_trail_mesh
	_sword_trail_mi.material_override = tr_mat
	_sword_trail_mi.visible = false
	_sword_trail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_sword_trail_mi)

	# 5. 飞船爆炸照明脉冲灯
	_ship_flash_light = OmniLight3D.new()
	_ship_flash_light.light_color = Color(1.0, 0.62, 0.24)
	_ship_flash_light.light_energy = 0.0
	_ship_flash_light.omni_range = 160.0 * U
	_ship_flash_light.shadow_enabled = false
	_fx_root.add_child(_ship_flash_light)


func skip() -> void:
	if not running:
		return
	TurnEnemyAudio.stop_voice()
	if mode == Mode.INTRO:
		_finish_intro()
	elif mode == Mode.FINALE:
		TurnSession.play_music("")
		running = false
		mode = Mode.NONE
		_stop_cg_audio()
		_sub_line_key = ""
		if _sub_visor != null and is_instance_valid(_sub_visor):
			_sub_visor.hide_immediate()
		if _fade_rect != null:
			_fade_rect.color = Color(1.0, 0.94, 0.86, 0.0)
		_restore_player_rig()
		if is_instance_valid(_play_cam):
			_play_cam.make_current()
		if is_instance_valid(_hud):
			_hud.visible = true
		if _level != null:
			_level.set("state", "finished")
			_level.set("state_t", 0.0)


func reset() -> void:
	TurnEnemyAudio.stop_voice()
	running = false
	mode = Mode.NONE
	t = 0.0
	_stop_cg_audio()
	_ship_ignite_played = false
	_boss_boom_idx = 0
	_ship_boom_idx = 0
	_ship_hidden = false
	_mothership_blown = false
	_ship_escape_x = 0.0
	_clear_ship_bursts()
	_trail_pts.clear()
	if _sword_trail_mesh != null:
		_sword_trail_mesh.clear_surfaces()
	if _wind_mesh != null:
		_wind_mesh.clear_surfaces()
	_restore_player_rig()
	if _boss != null and is_instance_valid(_boss):
		_boss.visible = true
		var bc_r = _boss.get("boss")
		if bc_r != null and is_instance_valid(bc_r):
			bc_r.visible = true
	if _wind_mi != null:
		_wind_mi.visible = false
	if _spark_mesh != null:
		_spark_mesh.clear_surfaces()
	if _spark_mi != null:
		_spark_mi.visible = false
	if _scorch_groove != null:
		_scorch_groove.visible = false
	if _thrown_sword_rig != null:
		_thrown_sword_rig.visible = false
	if _sword_trail_mi != null:
		_sword_trail_mi.visible = false
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = 0.0
	_sub_line_key = ""
	if _sub_visor != null and is_instance_valid(_sub_visor):
		_sub_visor.hide_immediate()
	if _fade_rect != null:
		_fade_rect.color = Color(1.0, 0.95, 0.88, 0.0)
	var plumes := _get_ship_plumes_node()
	if plumes != null:
		plumes.visible = false
	var sn_r := _get_ship_node()
	if sn_r != null:
		sn_r.visible = true
		var fh_r := sn_r.get_node_or_null("ShipFrontHalf") as Node3D
		var rh_r := sn_r.get_node_or_null("ShipRearHalf") as Node3D
		if fh_r != null:
			fh_r.position = Vector3.ZERO
			fh_r.rotation = Vector3.ZERO
		if rh_r != null:
			rh_r.position = Vector3.ZERO
			rh_r.rotation = Vector3.ZERO
	if is_instance_valid(_play_cam):
		_play_cam.make_current()
	if is_instance_valid(_hud):
		_hud.visible = true


func start_intro(level: Node, player: Node, boss: Node, play_cam: Camera3D, hud: CanvasLayer, arena: Dictionary) -> void:
	_ensure_nodes()
	_stop_cg_audio()
	_ship_ignite_played = false
	_level = level
	_player = player
	_boss = boss
	_play_cam = play_cam
	_hud = hud
	_arena = arena
	mode = Mode.INTRO
	running = true
	t = 0.0
	_spark_cd = 0.0
	_sub_line_key = ""
	if _sub_visor != null and is_instance_valid(_sub_visor):
		_sub_visor.hide_immediate()
	_intro_timeline.clear()
	var t_cursor := INTRO_DUR + 0.05
	for line in INTRO_DIALOGUE:
		var voice_cue := String(line.get("voice", ""))
		var vlen := TurnEnemyAudio.voice_duration(voice_cue) if not voice_cue.is_empty() else 0.0
		var dur := maxf(float(line["dur"]), vlen + 0.35)
		_intro_timeline.append({
			"t": t_cursor,
			"dur": dur,
			"speaker": String(line["speaker"]),
			"text": String(line["text"]),
			"voice": voice_cue,
		})
		t_cursor += dur + 0.25
	_intro_dur = t_cursor + 0.45
	var bcore = _boss.get("boss") if _boss != null else null
	if bcore != null and bcore.has_method("set_cinematic_pose"):
		bcore.set_cinematic_pose(true)
	if is_instance_valid(_hud):
		_hud.visible = false
	_prepare_third_person_rig(Vector3(0.0, 26.0, 218.0) * U)
	_shot_cam.make_current()
	_step_intro(0.001)


func start_finale(level: Node, player: Node, boss: Node, play_cam: Camera3D, hud: CanvasLayer, arena: Dictionary) -> void:
	_ensure_nodes()
	_level = level
	_player = player
	_boss = boss
	_play_cam = play_cam
	_hud = hud
	_arena = arena
	mode = Mode.FINALE
	TurnSession.play_music("")
	running = true
	t = 0.0
	_stop_cg_audio()
	_ship_ignite_played = false
	_boss_boom_idx = 0
	_ship_boom_idx = 0
	_ship_hidden = false
	_mothership_blown = false
	_weapon_thrown = false
	_ship_escape_x = 0.0
	_alarm_cd = 0.0
	_trail_pts.clear()
	if _sword_trail_mesh != null:
		_sword_trail_mesh.clear_surfaces()
	_clear_ship_bursts()
	if _level != null and _level.get("shadow") != null and is_instance_valid(_level.shadow):
		_level.shadow.set_enabled(false)
	var bcore = _boss.get("boss") if _boss != null else null
	if bcore != null:
		bcore.manual = true
		bcore.laser_state = "idle"
		if bcore.get("_beam_core") != null:
			bcore._beam_core.visible = false
		if bcore.get("_beam_glow") != null:
			bcore._beam_glow.visible = false
		if bcore.get("_muzzle") != null:
			bcore._muzzle.visible = false
	if is_instance_valid(_hud):
		_hud.visible = false
	_prepare_third_person_rig(Vector3(0.0, 0.0, 11.5) * U)
	_shot_cam.make_current()
	_step_finale(0.001)


func _prepare_third_person_rig(start_pos: Vector3) -> void:
	if _player == null or _player.rig == null:
		return
	var prig = _player.rig
	prig.set_first_person_view(false)
	if prig.has_method("set_body_hidden"):
		prig.set_body_hidden(false)
	prig.global_position = start_pos
	prig.heading = 0.0
	prig.rotation.y = 0.0
	prig.move_command = Vector3.ZERO
	if prig.get("body") != null:
		_saved_body_y = float(prig.body.position.y)
		prig.body.rotation = Vector3.ZERO
	if prig.get("torso") != null:
		prig.torso.rotation = Vector3.ZERO
	if prig.weapon_root != null:
		if _saved_weapon_parent == null:
			_saved_weapon_parent = prig.weapon_root.get_parent()
		prig.weapon_root.visible = true
	_cache_blade_meshes(prig)
	_dedupe_and_snap_hair(prig)


func _cache_blade_meshes(prig: Node) -> void:
	_blade_entries.clear()
	if prig == null or prig.get("weapon_spin") == null:
		return
	var spin: Node3D = prig.weapon_spin
	for c in spin.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if mi.position.y >= 0.238 or mi.name == "BladeGlow1" or mi.name == "BladeAura":
				_blade_entries.append({"node": mi, "base_scale": mi.scale})


func _set_blade_only_scale(thick_mul: float, len_mul: float) -> void:
	for entry in _blade_entries:
		var mi: MeshInstance3D = entry["node"]
		if not is_instance_valid(mi):
			continue
		var bs: Vector3 = entry["base_scale"]
		mi.scale = Vector3(bs.x * thick_mul, bs.y * len_mul, bs.z * thick_mul)


func _dedupe_and_snap_hair(prig: Node) -> void:
	var hairs: Array = []
	_find_hairs(prig, hairs)
	for i in range(1, hairs.size()):
		if is_instance_valid(hairs[i]):
			(hairs[i] as Node).visible = false
	if prig.get("hair") != null and is_instance_valid(prig.hair):
		for _k in 8:
			prig.hair.update(0.02, prig)


func _find_hairs(n: Node, out: Array) -> void:
	if String(n.name) == "Hair" or String(n.name).begins_with("Hair@"):
		out.append(n)
	for c in n.get_children():
		_find_hairs(c, out)


func _restore_player_rig() -> void:
	if _player == null or _player.rig == null:
		return
	var prig = _player.rig
	_set_blade_only_scale(1.0, 1.0)
	if prig.weapon_root != null:
		if _weapon_thrown and _saved_weapon_parent != null and is_instance_valid(_saved_weapon_parent):
			if prig.weapon_root.get_parent() != _saved_weapon_parent:
				prig.weapon_root.reparent(_saved_weapon_parent, false)
		_weapon_thrown = false
		prig.weapon_root.visible = true
	if prig.get("body") != null and _saved_body_y > 0.01:
		prig.body.position.y = _saved_body_y
		prig.body.rotation = Vector3.ZERO
	if prig.get("torso") != null:
		prig.torso.rotation = Vector3.ZERO
	for entry in _saved_head_mats:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"])
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"])
		elif obj is ShaderMaterial:
			(obj as ShaderMaterial).set_shader_parameter(String(entry.get("param", "intensity")), float(entry["base"]))
	_saved_head_mats.clear()


func step(dt: float) -> bool:
	if not running:
		return false
	t += dt
	if mode == Mode.INTRO:
		_step_audio_intro()
		_step_intro(dt)
	elif mode == Mode.FINALE:
		_step_audio_finale()
		_step_finale(dt)
	return running


# ================================================================== CG 音频
func _audio_anchor() -> Node3D:
	if _fx_root != null and is_instance_valid(_fx_root):
		return _fx_root
	if _shot_cam != null and is_instance_valid(_shot_cam):
		return _shot_cam
	return null


func _stop_voice(id: int) -> int:
	if id != 0:
		Snd.stop(id)
	return 0


## 循环音：同一声部还在就调参，被抢占/结束后重新挂载
func _cg_loop(kind: String, id: int, gain: float, rate := 1.0) -> int:
	if id != 0 and Snd.is_playing(id):
		Snd.set_gain(id, gain)
		Snd.set_rate(id, rate)
		return id
	var anchor := _audio_anchor()
	if anchor == null:
		return 0
	return Snd.loop_on(kind, anchor, {"global": true, "gain": gain, "prio": 3, "rate": rate})


## 入场环境音换轨（wind_shear -> sword_scrape -> 静音）
func _set_env_loop(kind: String, gain: float) -> void:
	if _cg_env_kind == kind and kind != "" and _cg_env_voice != 0 and Snd.is_playing(_cg_env_voice):
		Snd.set_gain(_cg_env_voice, gain)
		return
	_cg_env_voice = _stop_voice(_cg_env_voice)
	_cg_env_kind = kind
	if kind == "":
		return
	var anchor := _audio_anchor()
	if anchor != null:
		_cg_env_voice = Snd.loop_on(kind, anchor, {"global": true, "gain": gain, "prio": 3})


func _stop_cg_audio() -> void:
	_cg_env_kind = ""
	_cg_env_voice = _stop_voice(_cg_env_voice)
	_cg_charge_voice = _stop_voice(_cg_charge_voice)
	_cg_low_energy_voice = _stop_voice(_cg_low_energy_voice)
	_cg_whistle_voice = _stop_voice(_cg_whistle_voice)
	_cg_reactor_voice = _stop_voice(_cg_reactor_voice)


func _step_audio_intro() -> void:
	if t < 1.35:
		_set_env_loop("wind_shear", 0.9)
	elif t < 3.85:
		_set_env_loop("sword_scrape", 0.85)
	else:
		_set_env_loop("", 0.0)


func _step_audio_finale() -> void:
	# 21 推进器点火（2.2s 尾焰亮起 / 飞船开始前冲）
	if not _ship_ignite_played and t >= 2.2:
		_ship_ignite_played = true
		Snd.play_2d("ship_ignite", {"gain": 1.0, "prio": 4})
	# 22 剑刃充能（举剑到满充能）
	if t >= 4.2 and t < 8.0:
		var g := clampf((t - 4.2) / 3.8, 0.0, 1.0)
		_cg_charge_voice = _cg_loop("blade_charge", _cg_charge_voice, 0.55 + 0.45 * g, 0.94 + 0.12 * g)
	elif _cg_charge_voice != 0:
		_cg_charge_voice = _stop_voice(_cg_charge_voice)
	# 23 核心被抽干时的低能量警报
	if t >= 8.0 and t < 11.2:
		_cg_low_energy_voice = _cg_loop("low_energy_alarm", _cg_low_energy_voice, 0.8)
	elif _cg_low_energy_voice != 0:
		_cg_low_energy_voice = _stop_voice(_cg_low_energy_voice)
	# 24 巨刃飞行剑啸：慢动作段音高随变速曲线下沉
	if t >= 13.75 and t < 22.5:
		var s := clampf((t - 13.75) / (22.5 - 13.75), 0.0, 1.0)
		var warp := _flight_time_warp(s)
		_cg_whistle_voice = _cg_loop("sword_whistle", _cg_whistle_voice, 0.95, lerpf(0.62, 1.10, warp))
	elif _cg_whistle_voice != 0:
		_cg_whistle_voice = _stop_voice(_cg_whistle_voice)
	# 26 反应堆临界警报（31.5..36.0，36.0 干净收尾）
	if t >= 31.5 and t < 36.0:
		_cg_reactor_voice = _cg_loop("reactor_alarm", _cg_reactor_voice, 0.85)
	elif _cg_reactor_voice != 0:
		_cg_reactor_voice = _stop_voice(_cg_reactor_voice)


## 生成高速飞行/制动时掠过角色周身的纤细半透明风速线条（无实体锥体几何）
func _update_wind_streaks(center: Vector3, intensity: float) -> void:
	if _wind_mesh == null or intensity <= 0.04:
		_wind_mi.visible = false
		return
	_wind_mi.visible = true
	_wind_mesh.clear_surfaces()
	_wind_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(18):
		var fi := float(i)
		var ang := fi * 2.39996 + 0.4
		var rad := (0.9 + fmod(fi * 0.73, 2.2)) * U
		var phase := fmod(t * (3.8 + fmod(fi * 0.61, 1.8)) + fi * 0.37, 1.0)
		var z_off := lerpf(-4.5, 4.5, phase) * U
		var seg_len := lerpf(1.4, 3.6, intensity) * U
		var p0 := center + Vector3(cos(ang) * rad, (0.35 + sin(ang) * 0.65 + 0.8) * U, z_off)
		var p1 := p0 + Vector3(0.0, 0.0, seg_len)
		var a := intensity * (1.0 - absf(phase - 0.5) * 1.8) * 0.48
		_wind_mesh.surface_set_color(Color(0.82, 0.90, 0.98, maxf(0.0, a)))
		_wind_mesh.surface_add_vertex(p0)
		_wind_mesh.surface_set_color(Color(0.65, 0.80, 0.95, 0.0))
		_wind_mesh.surface_add_vertex(p1)
	_wind_mesh.surface_end()


## 渲染剑刃垂直插入钢甲板摩擦产生的炽热金属火花飞溅
func _update_blade_sparks(contact: Vector3, intensity: float) -> void:
	if _spark_mesh == null or intensity <= 0.05:
		if _spark_mi != null:
			_spark_mi.visible = false
		return
	_spark_mi.visible = true
	_spark_mesh.clear_surfaces()
	_spark_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(28):
		var fi := float(i)
		var life := fmod(t * (7.5 + fmod(fi * 1.37, 4.5)) + fi * 0.29, 1.0)
		var spread_x := sin(fi * 3.71 + t * 5.0) * (0.45 + life * 1.45)
		var vy := (1.35 + fmod(fi * 0.83, 1.85)) * life - 1.6 * life * life
		var vz := (1.8 + fmod(fi * 1.13, 3.2)) * life
		var p0 := contact + Vector3(spread_x, maxf(0.02, vy), vz) * U
		var seg := Vector3(spread_x * 0.25, maxf(-0.15, (0.6 - 1.2 * life) * 0.35), 0.55 + 0.45 * intensity) * U
		var p1 := p0 + seg
		var a := (1.0 - life) * intensity
		_spark_mesh.surface_set_color(Color(1.0, 0.96, 0.78, a))
		_spark_mesh.surface_add_vertex(p0)
		_spark_mesh.surface_set_color(Color(1.0, 0.35, 0.05, 0.0))
		_spark_mesh.surface_add_vertex(p1)
	_spark_mesh.surface_end()


# ================================================================== INTRO CG (5.4s)
func _step_intro(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	if prig == null:
		_finish_intro()
		return
	prig.set_first_person_view(false)
	if prig.has_method("set_body_hidden"):
		prig.set_body_hidden(false)

	if t < 1.35:
		# 镜头 1: 外太空超高速切入船坞通道（218m -> 19.2m 仅 1.35s，高速俯冲直抵平台实体甲板！）
		var u := clampf(t / 1.35, 0.0, 1.0)
		var e := pow(u, 0.88)
		var p_from := Vector3(0.0, 26.0, 218.0) * U
		var p_land := Vector3(0.0, 0.0, 19.2) * U
		prig.global_position = p_from.lerp(p_land, e)
		prig.heading = 0.0
		prig.rotation.y = 0.0
		prig.move_command = Vector3(0.0, 0.0, -1.0)
		prig.dash_time = 0.42
		if prig.get("body") != null:
			prig.body.position.y = _saved_body_y
			prig.body.rotation = Vector3(lerpf(-0.56, -0.18, u), 0.0, 0.0)
		if prig.get("torso") != null:
			prig.torso.rotation = Vector3(lerpf(-0.18, 0.05, u), 0.0, 0.0)
		if prig.weapon_root != null:
			prig.weapon_root.visible = true
			prig.weapon_root.position = Vector3(0.30, 0.28, -0.26)
			prig.weapon_root.rotation = Vector3(-1.75, 0.16, -0.32)
			if prig.has_method("_update_arms"):
				prig._update_arms({})
		if prig.has_method("_update_legs"):
			prig._update_legs(dt, 0.85)
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)

		_update_wind_streaks(prig.global_position, 1.0)
		_update_blade_sparks(Vector3.ZERO, 0.0)
		_scorch_groove.visible = false
		_shot_cam.fov = lerpf(72.0, 62.0, u)
		var cam_p: Vector3 = prig.global_position + Vector3(lerpf(-4.2, -3.2, u), lerpf(1.45, 1.15, u), lerpf(-4.4, -3.5, u)) * U
		_shot_cam.look_at_from_position(cam_p, prig.global_position + Vector3(0.0, 1.0, 0.0) * U, Vector3.UP)

	elif t < 3.85:
		# 镜头 2: 实体甲板内（z=19.2m < 21.5m）落地，双手将剑【严格垂直向下】深插入钢甲板减速，炽热火花四溅！
		var u2 := clampf((t - 1.35) / 2.50, 0.0, 1.0)
		var e2 := 1.0 - pow(1.0 - u2, 3.8)
		var p_start := Vector3(0.0, 0.0, 19.2) * U
		var p_stop := Vector3(0.0, 0.0, 10.2) * U
		prig.global_position = p_start.lerp(p_stop, e2)
		prig.heading = 0.0
		prig.rotation.y = 0.0
		prig.move_command = Vector3(0.0, 0.0, 1.0)
		prig.dash_time = 0.34 * (1.0 - u2)

		var brace := sin(PI * clampf(u2 * 1.06, 0.0, 1.0))
		if prig.get("body") != null:
			prig.body.position.y = _saved_body_y - brace * 0.28
			prig.body.rotation = Vector3(0.12 * brace, 0.0, 0.0)
		if prig.get("torso") != null:
			prig.torso.rotation = Vector3(0.32 * brace, 0.0, 0.0)

		# 严格保证剑刃沿世界 -Y 垂直向下刺入钢甲板（hilt_world 在 y=+0.62m，剑刃深插 y=0.0m 以下！）
		var blade_off_m := Vector3(0.08, 0.0, -0.44)
		if prig.weapon_root != null and prig.get("weapon_spin") != null:
			prig.weapon_root.visible = true
			var blade_basis := Basis(Vector3.RIGHT, Vector3.DOWN, Vector3.FORWARD)
			var hilt_world: Vector3 = prig.global_position + Vector3(blade_off_m.x, 0.62 - 0.08 * brace, blade_off_m.z) * U
			prig.weapon_root.global_transform = Transform3D(blade_basis, hilt_world) * prig.weapon_spin.transform.affine_inverse()
			if prig.has_method("_update_arms"):
				prig._update_arms({})
		if prig.has_method("_update_legs"):
			prig._update_legs(dt, 0.0)
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)

		_update_wind_streaks(prig.global_position, pow(1.0 - u2, 1.8) * 0.90)
		# 划痕与冷却余烬严格从实体平台内的插剑点（z=18.76m < 21.5m）开始，绝不出现在空无一物的深渊上方！
		var start_z_m := 19.2 + blade_off_m.z
		var cur_blade_z_m := float(prig.global_position.z) / U + blade_off_m.z
		var slide_len: float = maxf(0.08, start_z_m - cur_blade_z_m)
		_scorch_groove.visible = true
		_scorch_groove.scale = Vector3(1.0, 1.0, slide_len / 6.2)
		_scorch_groove.global_position = Vector3(blade_off_m.x, 0.02, start_z_m - slide_len * 0.5) * U

		var spark_origin: Vector3 = Vector3(blade_off_m.x, 0.05, cur_blade_z_m) * U
		_update_blade_sparks(spark_origin, clampf(1.0 - u2 * 1.15, 0.0, 1.0))

		_spark_cd -= dt
		if _spark_cd <= 0.0 and u2 < 0.85:
			_spark_cd = 0.035
			if Fx != null:
				Fx.spark(spark_origin, Vector3(0.18, 0.82, 0.55).normalized(), 2.0)
			if u2 < 0.08:
				Snd.play_at("clang", spark_origin, {"gain": 1.55, "prio": 4})
				if Fx != null:
					Fx.shake(0.85)

		_shot_cam.fov = 48.0
		var cam_side: Vector3 = prig.global_position + Vector3(3.1, 1.05, -2.3) * U
		_shot_cam.look_at_from_position(cam_side, prig.global_position + Vector3(0.05, 0.68, -0.35) * U, Vector3.UP)

	else:
		_wind_mi.visible = false
		_update_blade_sparks(Vector3.ZERO, 0.0)
		prig.global_position = Vector3(0.0, 0.0, 10.2) * U
		if prig.get("body") != null:
			prig.body.position.y = lerpf(float(prig.body.position.y), _saved_body_y, clampf(dt * 8.0, 0.0, 1.0))
			prig.body.rotation = prig.body.rotation.lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))
		if prig.get("torso") != null:
			prig.torso.rotation = prig.torso.rotation.lerp(Vector3.ZERO, clampf(dt * 8.0, 0.0, 1.0))
		if prig.weapon_root != null:
			prig.weapon_root.position = Vector3(0.28, 0.36, -0.37)
			prig.weapon_root.rotation = Vector3(-1.22, 0.0, 0.08)
			if prig.has_method("_update_arms"):
				prig._update_arms({})
		if prig.has_method("_update_legs"):
			prig._update_legs(dt, 0.0)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)
		if t < INTRO_DUR:
			var u3 := clampf((t - 3.85) / (INTRO_DUR - 3.85), 0.0, 1.0)
			_shot_cam.fov = lerpf(56.0, 72.0, u3)
			var cam_from := Vector3(-3.8, 2.2, 14.5) * U
			var cam_to := Vector3(4.5, 2.6, 17.5) * U
			_shot_cam.look_at_from_position(cam_from.lerp(cam_to, smoothstep(0.0, 1.0, u3)),
				Vector3(0.0, 10.5, -24.0) * U, Vector3.UP)
		else:
			_update_intro_dialogue()
			var u_dlg := clampf((t - INTRO_DUR) / maxf(_intro_dur - INTRO_DUR, 1.0), 0.0, 1.0)
			if u_dlg < 0.68:
				var s_arc := smoothstep(0.0, 0.68, u_dlg)
				var cam_p := (Vector3(4.5, 2.6, 17.5).lerp(Vector3(-5.2, 4.2, 19.0), s_arc)) * U
				var look_p := (Vector3(0.0, 10.5, -24.0).lerp(Vector3(0.0, 12.0, -40.0), s_arc)) * U
				_shot_cam.fov = lerpf(72.0, 62.0, s_arc)
				_shot_cam.look_at_from_position(cam_p, look_p, Vector3.UP)
			else:
				var s_end := smoothstep(0.68, 1.0, u_dlg)
				var cam_p2 := (Vector3(-5.2, 4.2, 19.0).lerp(Vector3(0.0, 2.2, 16.5), s_end)) * U
				var look_p2 := (Vector3(0.0, 12.0, -40.0).lerp(Vector3(0.0, 10.0, -4.0), s_end)) * U
				_shot_cam.fov = lerpf(62.0, 74.0, s_end)
				_shot_cam.look_at_from_position(cam_p2, look_p2, Vector3.UP)

	if t >= _intro_dur:
		_finish_intro()


func _finish_intro() -> void:
	TurnEnemyAudio.stop_voice()
	running = false
	mode = Mode.NONE
	_set_env_loop("", 0.0)
	_stop_cg_audio()
	_sub_line_key = ""
	if _sub_visor != null and is_instance_valid(_sub_visor):
		_sub_visor.hide_immediate()
	var bcore = _boss.get("boss") if _boss != null else null
	if bcore != null and bcore.has_method("set_cinematic_pose"):
		bcore.set_cinematic_pose(false)
	_wind_mi.visible = false
	if _spark_mi != null:
		_spark_mi.visible = false
	_scorch_groove.visible = false
	_restore_player_rig()
	if _player != null and _player.rig != null:
		_player.rig.global_position = Vector3(0.0, 0.0, 16.5) * U
		_player.rig.set_first_person_view(true)
	if is_instance_valid(_play_cam):
		_play_cam.make_current()
	if is_instance_valid(_hud):
		_hud.visible = true
	if _level != null and _level.has_method("on_intro_cg_finished"):
		_level.call("on_intro_cg_finished")


func _update_intro_dialogue() -> void:
	var active: Dictionary = {}
	for line in _intro_timeline:
		var t0: float = float(line["t"])
		var dur: float = float(line["dur"])
		if t >= t0 and t < t0 + dur:
			active = line
			break
	var line_key := "" if active.is_empty() else String(active["speaker"]) + "\u0001" + String(active["text"])
	if line_key != _sub_line_key:
		_sub_line_key = line_key
		if active.is_empty():
			if _sub_visor != null and is_instance_valid(_sub_visor):
				_sub_visor.hide_animated()
		else:
			Snd.play_2d("broadcast_ping", {"gain": 0.65, "prio": 3})
			var voice_cue := String(active.get("voice", ""))
			if not voice_cue.is_empty():
				TurnEnemyAudio.play_voice(voice_cue)
			if _sub_visor != null and is_instance_valid(_sub_visor):
				_sub_visor.show_message(String(active["speaker"]), String(active["text"]), false)


# ================================================================== FINALE CG (42.0s 变速运镜 + 正确因果叙事)
## 变速时间曲线：快起手(0..0.22)->顶点子弹时间慢镜(0.22..0.72)->下切加速斩击(0.72..1.0)
func _flight_time_warp(s: float) -> float:
	s = clampf(s, 0.0, 1.0)
	if s < 0.22:
		return lerpf(0.0, 0.34, s / 0.22)
	elif s < 0.72:
		return lerpf(0.34, 0.68, (s - 0.22) / 0.50)
	else:
		var r := (s - 0.72) / 0.28
		return lerpf(0.68, 1.0, r * r)


func _step_finale(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	var base_ship_pos := Vector3(-26.0, 34.0, -242.0) * U
	_update_finale_dialogue(dt)
	var last_line: Dictionary = FINALE_DIALOGUE.back()
	var line_duration := TurnEnemyAudio.voice_duration(String(last_line["voice"]))
	var ending_start := float(last_line["t"]) + (line_duration if line_duration > 0.0 else float(last_line["dur"]))
	if t >= ending_start:
		TurnSession.play_music("ending")
	_step_ship_bursts(dt)
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = maxf(0.0, _ship_flash_light.light_energy - dt * 24.0)

	var ship_n := _get_ship_node()
	var plumes_n := _get_ship_plumes_node()
	if t >= 2.2 and not _ship_hidden:
		if plumes_n != null:
			plumes_n.visible = (t < 23.4)
			plumes_n.scale = Vector3.ONE
			if plumes_n.visible:
				var flick := 0.96 + 0.05 * sin(t * 21.0) + 0.025 * cos(t * 37.0)
				for pc in plumes_n.get_children():
					if String(pc.name).begins_with("PlumePivot"):
						(pc as Node3D).scale = Vector3(flick, 1.0, 1.0)
		var cl := _get_clamps_node()
		if cl != null and t >= 3.0:
			cl.visible = false
		if t < 22.6:
			_ship_escape_x -= dt * 1.10 * U
		if ship_n != null and is_instance_valid(ship_n):
			ship_n.position = base_ship_pos + Vector3(_ship_escape_x, 0.0, 0.0)

	var cur_ship_pos := base_ship_pos + Vector3(_ship_escape_x, 0.0, 0.0)
	var engine_hit_pos := cur_ship_pos + Vector3(38.0, 2.0, 14.0) * 1.68 * U

	if t < 4.2:
		# 镜头 1 (0.0..4.2s): Boss 5 段实体解体 + 屏障溶解 + 145m 参数化飞船推进器点火起飞
		var u := clampf(t / 4.2, 0.0, 1.0)
		var bcore = _boss.get("boss") if _boss != null else null
		if bcore != null:
			var boss_burst_times := [0.2, 0.80, 1.40, 1.95, 2.50]
			var boss_offs := [Vector3(1.6, 0.8, 1.2), Vector3(-1.8, -0.5, 0.9), Vector3(0.4, 1.5, -1.4), Vector3(-0.9, 0.2, 1.6), Vector3.ZERO]
			while _boss_boom_idx < boss_burst_times.size() and t >= float(boss_burst_times[_boss_boom_idx]):
				bcore.spawn_burst(bcore.body_center + boss_offs[_boss_boom_idx], 2.4 + float(_boss_boom_idx) * 0.35, 2.4)
				Snd.play_at("slam", bcore.to_global(bcore.body_center), {"gain": 1.35, "prio": 4})
				_boss_boom_idx += 1
			if t >= 2.65:
				bcore.visible = false
		var bar_mat := _get_barrier_mat()
		if bar_mat != null:
			bar_mat.set_shader_parameter("dissolve", smoothstep(0.22, 0.90, u))
		if u > 0.92:
			var bar_n := _get_barrier_node()
			if bar_n != null:
				bar_n.visible = false
		_shot_cam.fov = 58.0
		var cam_p := Vector3(16.0, 7.0, 22.0) * U
		var look_p := Vector3(0.0, 10.0, -8.0).lerp(Vector3(24.0, 34.0, -242.0), smoothstep(0.42, 1.0, u)) * U
		_shot_cam.look_at_from_position(cam_p, look_p, Vector3.UP)

	elif t < 8.0:
		# 镜头 2 (4.2..8.0s): 【先双手举剑给剑充能！】清晰展现角色举起大剑、仅剑刃开始暴涨充能
		var u2 := clampf((t - 4.2) / 3.8, 0.0, 1.0)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			var z_m := lerpf(11.5, 16.5, smoothstep(0.0, 0.32, u2))
			prig.global_position = Vector3(0.0, 0.0, z_m) * U
			prig.heading = 0.0
			prig.rotation.y = 0.0
			if prig.get("body") != null:
				prig.body.position.y = _saved_body_y
				prig.body.rotation = Vector3.ZERO
			if prig.get("torso") != null:
				prig.torso.rotation = Vector3(-0.10 * u2, 0.0, 0.0)
			if prig.has_method("_update_legs"):
				prig._update_legs(dt, 0.0)
			if prig.get("hair") != null:
				prig.hair.update(dt, prig)
			if prig.weapon_root != null:
				prig.weapon_root.visible = true
				# 双手高举大剑，剑刃率先开始变长变粗（1.0x -> 3.4x长 / 2.4x粗），剑柄严格保持 1.0x
				var g1 := smoothstep(0.15, 1.0, u2)
				_set_blade_only_scale(lerpf(1.0, 2.4, g1), lerpf(1.0, 3.4, g1))
				prig.weapon_root.position = Vector3(0.24, 0.48, -0.44)
				prig.weapon_root.rotation = Vector3(-0.22, 0.10, -0.10)
				if prig.has_method("_update_arms"):
					prig._update_arms({})
		var p_at: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		_shot_cam.fov = lerpf(48.0, 42.0, u2)
		var cam_c: Vector3 = p_at + Vector3(lerpf(3.4, 2.6, u2), lerpf(1.4, 1.85, u2), lerpf(-4.2, -3.4, u2)) * U
		_shot_cam.look_at_from_position(cam_c, p_at + Vector3(0.2, 1.9, -0.3) * U, Vector3.UP)

	elif t < 11.2:
		# 镜头 3 (8.0..11.2s): 【再切无遮挡脸部/头灯特写！】交代角色将自身核心能量抽干灌入剑中，头灯与光学镜头明显暗淡下去
		var u3 := clampf((t - 8.0) / 3.2, 0.0, 1.0)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			_dim_head_lights(smoothstep(0.05, 0.85, u3), true)
			# 同步继续拉长剑刃至满充能 5.2x
			var g2 := smoothstep(0.0, 1.0, u3)
			_set_blade_only_scale(lerpf(2.4, 3.6, g2), lerpf(3.4, 5.2, g2))
			if prig.weapon_root != null:
				# 特写镜头中剑柄略微偏右，完全不遮挡面部与头灯
				prig.weapon_root.position = Vector3(0.46, 0.28, -0.42)
				prig.weapon_root.rotation = Vector3(-0.48, 0.14, -0.24)
				if prig.has_method("_update_arms"):
					prig._update_arms({})
			if prig.get("hair") != null:
				prig.hair.update(dt, prig)
		var p_at_f: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		_shot_cam.fov = lerpf(30.0, 26.0, u3)
		var cam_face: Vector3 = p_at_f + Vector3(lerpf(-0.55, -0.32, u3), 1.98, -1.26) * U
		_shot_cam.look_at_from_position(cam_face, p_at_f + Vector3(0.0, 1.88, -0.06) * U, Vector3.UP)

	elif t < 14.8:
		# 镜头 4 (11.2..14.8s): 满充能巨刃仰拍 -> 变速过顶甩臂投掷动画（慢蓄势 -> 爆发快甩脱手）
		var u_th := clampf((t - 11.2) / 3.6, 0.0, 1.0)
		var wind := smoothstep(0.18, 0.62, u_th)
		var whip := smoothstep(0.62, 0.80, u_th) # 爆发式快速前甩！
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			_dim_head_lights(1.0, true)
			if prig.get("body") != null:
				prig.body.position.y = _saved_body_y - 0.16 * whip
				prig.body.rotation = Vector3(lerpf(0.14 * wind, -0.28, whip), 0.0, 0.0)
			if prig.get("torso") != null:
				prig.torso.rotation = Vector3(
					lerpf(-0.34 * wind, 0.44, whip),
					lerpf(-0.88 * wind, 0.68, whip),
					lerpf(-0.18 * wind, 0.16, whip))
			if prig.weapon_root != null and not _weapon_thrown:
				var w_pos := Vector3(0.24, 0.48, -0.44).lerp(Vector3(0.42, 0.84, 0.18), wind).lerp(Vector3(0.08, 0.72, -0.70), whip)
				var w_rot := Vector3(-0.22, 0.10, -0.10).lerp(Vector3(0.70, -0.20, -0.30), wind).lerp(Vector3(-1.48, 0.15, 0.08), whip)
				prig.weapon_root.position = w_pos
				prig.weapon_root.rotation = w_rot
				if prig.has_method("_update_arms"):
					prig._update_arms({})
				if t >= 13.75:
					_weapon_thrown = true
					prig.weapon_root.reparent(_thrown_sword_rig, false)
					prig.weapon_root.position = Vector3.ZERO
					prig.weapon_root.rotation = Vector3.ZERO
					prig.weapon_root.visible = true
					_thrown_sword_rig.visible = true
					_thrown_sword_rig.scale = Vector3.ONE * 1.45
					Snd.play_at("swing_heavy", prig.global_position, {"gain": 1.65, "prio": 4})
					Snd.play_at("qi", prig.global_position, {"gain": 1.45, "prio": 4})
			if prig.has_method("_update_legs"):
				prig._update_legs(dt, 0.0)
			if prig.get("hair") != null:
				prig.hair.update(dt, prig)

		if _weapon_thrown:
			var s0 := clampf((t - 13.75) / (22.5 - 13.75), 0.0, 1.0)
			_update_thrown_sword_arc(_flight_time_warp(s0), Vector3(0.0, 2.8, 15.2) * U, engine_hit_pos)

		var p_at_t: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		_shot_cam.fov = lerpf(56.0, 48.0, whip)
		var cam_th: Vector3 = p_at_t + Vector3(lerpf(4.8, -4.2, whip), lerpf(2.1, 2.7, whip), lerpf(-4.6, 4.4, whip)) * U
		var look_th: Vector3 = _thrown_sword_rig.global_position if _weapon_thrown else (p_at_t + Vector3(0.2, 2.2, -0.3) * U)
		_shot_cam.look_at_from_position(cam_th, look_th, Vector3.UP)

	elif t < 22.5:
		# 镜头 5 (14.8..22.5s): 变速时间缩放（子弹时间慢镜 + 三机位动态切换！）+ 高抛弧线 + 半透明线状尾迹
		var s := clampf((t - 13.75) / (22.5 - 13.75), 0.0, 1.0)
		var u_arc := _flight_time_warp(s)
		var cur_p := _update_thrown_sword_arc(u_arc, Vector3(0.0, 2.8, 15.2) * U, engine_hit_pos)

		if t < 17.0:
			# 机位 A (快起手追拍): 贴近脱手巨剑后侧仰拍，展现巨剑腾空拉出弧线尾迹
			var ua := clampf((t - 14.8) / 2.2, 0.0, 1.0)
			_shot_cam.fov = 58.0
			var cam_a := cur_p + Vector3(lerpf(-9.0, -14.0, ua), lerpf(-2.0, 3.0, ua), lerpf(11.0, 15.0, ua)) * U
			_shot_cam.look_at_from_position(cam_a, cur_p.lerp(engine_hit_pos, 0.25), Vector3.UP)
		elif t < 19.8:
			# 机位 B (顶点子弹时间慢镜环绕): 宽银幕侧翼慢镜扫掠，完整构图高抛弧线、尾迹与前方喷火逃跑的 145m 飞船
			var ub := clampf((t - 17.0) / 2.8, 0.0, 1.0)
			_shot_cam.fov = 52.0
			var cam_b := cur_p + Vector3(lerpf(22.0, 28.0, ub), lerpf(8.0, 4.0, ub), lerpf(16.0, -8.0, ub)) * U
			_shot_cam.look_at_from_position(cam_b, cur_p.lerp(engine_hit_pos, 0.42), Vector3.UP)
		else:
			# 机位 C (下切加速撞击反打): 贴近飞船发动机舱侧前方反拍巨剑加速俯冲劈入推进器前方发动机！
			var uc := clampf((t - 19.8) / 2.7, 0.0, 1.0)
			_shot_cam.fov = lerpf(50.0, 62.0, uc)
			var cam_c := engine_hit_pos + Vector3(lerpf(26.0, 34.0, uc), lerpf(12.0, 16.0, uc), lerpf(28.0, 36.0, uc)) * U
			_shot_cam.look_at_from_position(cam_c, cur_p.lerp(engine_hit_pos, 0.65), Vector3.UP)

	elif t < 31.5:
		# 镜头 6 (22.5..31.5s, 9s): 先更新前后两半截分离沉降，再在沉降中的船体局部坐标上生成并跟随爆炸！
		_thrown_sword_rig.visible = false
		_sword_trail_mi.visible = false
		var sep := smoothstep(22.55, 28.8, t)
		var fh: Node3D = null
		var rh: Node3D = null
		if ship_n != null and is_instance_valid(ship_n):
			fh = ship_n.get_node_or_null("ShipFrontHalf") as Node3D
			rh = ship_n.get_node_or_null("ShipRearHalf") as Node3D
			if t >= 28.9 and not _ship_hidden:
				_ship_hidden = true
				ship_n.visible = false
			elif not _ship_hidden:
				if fh != null:
					fh.position = Vector3(-sep * 14.0, -sep * sep * 22.0, 0.0) * U
					fh.rotation = Vector3(0.06 * sep, -0.04 * sep, 0.32 * sep)
				if rh != null:
					rh.position = Vector3(sep * 16.0, -sep * sep * 28.0, 0.0) * U
					rh.rotation = Vector3(-0.08 * sep, 0.05 * sep, -0.42 * sep)

		while _ship_boom_idx < SHIP_BOOM_STAGES.size() and t >= float(SHIP_BOOM_STAGES[_ship_boom_idx]["t"]):
			var stg: Dictionary = SHIP_BOOM_STAGES[_ship_boom_idx]
			var loff: Vector3 = (stg["off"] as Vector3) * U
			var host_half: Node3D = fh if (stg["off"] as Vector3).x < 26.0 else rh
			var bpos: Vector3 = host_half.to_global(loff) if (host_half != null and is_instance_valid(host_half)) else (cur_ship_pos + loff * 1.68)
			var brad: float = float(stg["r"]) * 1.75
			_spawn_ship_burst(bpos, brad, host_half, loff)
			# 真实飞船爆炸采样只在大节点引爆（每 3 段一次），避免 11 段 12s 长采样叠成一团糊
			if _ship_boom_idx % 3 == 0:
				Snd.play_2d("ship_boom", {"gain": 1.5, "prio": 4, "rate": 1.0 + 0.05 * float(_ship_boom_idx)})
			else:
				Snd.play_2d("slam", {"gain": 0.55, "prio": 3, "rate": 0.9 + 0.04 * float(_ship_boom_idx)})
			if _ship_flash_light != null:
				_ship_flash_light.global_position = bpos
				_ship_flash_light.light_energy = 52.0
			if Fx != null:
				Fx.shake(1.1 + float(_ship_boom_idx) * 0.14)
			_ship_boom_idx += 1

		_shot_cam.fov = 58.0
		var shake := Vector3(sin(t * 37.0), cos(t * 43.0), 0.0) * (maxf(0.0, 1.0 - (t - 22.5) * 0.11) * 0.55 * U)
		var sink_track_y := -sep * sep * 34.0 * U
		_shot_cam.look_at_from_position(Vector3(68.0, 46.0, -52.0) * U + shake, cur_ship_pos + Vector3(18.0, 4.0 * U + sink_track_y, 0.0), Vector3.UP)

	else:
		# 镜头 7 (31.5..42.0s): 警报骤停 + Nova0 终章对话 + 母舰白光引爆
		var u7 := clampf((t - 31.5) / (FINALE_DUR - 31.5), 0.0, 1.0)
		_shot_cam.fov = 52.0
		_dim_head_lights(1.0, true)
		var p_at2: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		var orbit_cam: Vector3 = p_at2 + Vector3(lerpf(-5.0, 4.6, u7), 2.3, -4.5) * U
		_shot_cam.look_at_from_position(orbit_cam, p_at2 + Vector3(0.0, 1.4, 2.0) * U, Vector3.UP)
		if t >= FINALE_DUR - 1.8:
			var wf := smoothstep(FINALE_DUR - 1.8, FINALE_DUR, t)
			_fade_rect.color = Color(1.0, 0.94, 0.86, wf)
			if not _mothership_blown and wf > 0.35:
				_mothership_blown = true
				Snd.play_2d("whiteout_boom", {"gain": 1.25, "prio": 5})
				if Fx != null:
					Fx.shake(2.0)

	if t >= FINALE_DUR:
		running = false
		mode = Mode.NONE
		_stop_cg_audio()
		_sub_line_key = ""
		if _sub_visor != null and is_instance_valid(_sub_visor):
			_sub_visor.hide_animated()
		if _level != null and _level.has_method("on_finale_cg_finished"):
			_level.call("on_finale_cg_finished")


func _update_thrown_sword_arc(u: float, start_p: Vector3, target_p: Vector3) -> Vector3:
	var base_p := start_p.lerp(target_p, u)
	var arc_y := sin(PI * u) * 34.0 * U
	var cur_p := base_p + Vector3(0.0, arc_y, 0.0)
	_thrown_sword_rig.visible = true
	_thrown_sword_rig.global_position = cur_p
	_thrown_sword_rig.scale = Vector3.ONE * lerpf(1.45, 2.35, u)

	var flat_dir := Vector3(target_p.x - start_p.x, 0.0, target_p.z - start_p.z).normalized()
	var flight_yaw := atan2(-flat_dir.x, -flat_dir.z)
	var spin_pitch := -u * TAU * 4.5
	_thrown_sword_rig.rotation = Vector3(spin_pitch, flight_yaw, 0.0)

	var b_up: Vector3 = _thrown_sword_rig.global_transform.basis.y.normalized()
	var tip_w: Vector3 = cur_p + b_up * (6.2 * U * lerpf(1.0, 1.35, u))
	var mid_w: Vector3 = cur_p + b_up * (2.6 * U * lerpf(1.0, 1.35, u))
	_trail_pts.append([tip_w, mid_w])
	if _trail_pts.size() > 36:
		_trail_pts.pop_front()
	_rebuild_sword_trail()
	return cur_p


func _rebuild_sword_trail() -> void:
	if _sword_trail_mesh == null or _trail_pts.size() < 2:
		return
	_sword_trail_mi.visible = true
	_sword_trail_mesh.clear_surfaces()
	_sword_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := _trail_pts.size()
	for i in range(n):
		var a := float(i) / float(n - 1)
		var col := Color(0.45, 0.92, 1.0, a * a * 0.62)
		var pair: Array = _trail_pts[i]
		_sword_trail_mesh.surface_set_color(col)
		_sword_trail_mesh.surface_add_vertex(pair[0] as Vector3)
		_sword_trail_mesh.surface_set_color(Color(0.28, 0.78, 1.0, a * a * 0.22))
		_sword_trail_mesh.surface_add_vertex(pair[1] as Vector3)
	_sword_trail_mesh.surface_end()


func _clear_ship_bursts() -> void:
	for b in _ship_bursts:
		var n = b.get("root")
		if n != null and is_instance_valid(n):
			n.queue_free()
	_ship_bursts.clear()


func _spawn_ship_burst(world_pos: Vector3, radius_m: float, attach_node: Node3D = null, local_off: Vector3 = Vector3.ZERO) -> void:
	if _fx_root == null:
		return
	var bcore = _boss.get("boss") if _boss != null else null
	if bcore == null or bcore.get("_bursts") == null or (bcore._bursts as Array).is_empty():
		return
	var template_mat: ShaderMaterial = bcore._bursts[0]["mat"]
	var mat: ShaderMaterial = template_mat.duplicate()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(mi)
	mi.global_position = world_pos
	var sd := randf() * TAU
	var ts := 2.4 + randf() * 1.1
	mat.set_shader_parameter("seed", sd)
	mat.set_shader_parameter("ts", ts)
	mat.set_shader_parameter("lt", 0.0)
	mat.set_shader_parameter("fade", 0.0)
	_ship_bursts.append({
		"root": mi,
		"mat": mat,
		"rad": radius_m * U * 0.58,
		"age": 0.0,
		"life": 4.6,
		"attach": attach_node,
		"local_off": local_off,
	})


func _step_ship_bursts(dt: float) -> void:
	var keep: Array = []
	for b in _ship_bursts:
		b["age"] = float(b["age"]) + dt
		var u: float = float(b["age"]) / float(b["life"])
		var mi: MeshInstance3D = b["root"]
		if not is_instance_valid(mi):
			continue
		if u >= 1.0:
			mi.queue_free()
			continue
		var f := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.72, 1.0, u))
		var mat: ShaderMaterial = b["mat"]
		mat.set_shader_parameter("lt", float(b["age"]))
		mat.set_shader_parameter("fade", f)
		var att = b.get("attach")
		if att is Node3D and is_instance_valid(att) and not _ship_hidden:
			mi.global_position = (att as Node3D).to_global(b["local_off"] as Vector3)
		var k: float = 0.58 + 0.48 * smoothstep(0.0, 0.38, u)
		mi.scale = Vector3.ONE * (float(b["rad"]) * 2.42 * k)
		keep.append(b)
	_ship_bursts = keep


func _dim_head_lights(amount: float, flicker := false) -> void:
	if _player == null or _player.rig == null:
		return
	var prig = _player.rig
	if _saved_head_mats.is_empty():
		if prig.get("lens_light") != null and is_instance_valid(prig.lens_light):
			_saved_head_mats.append({"obj": prig.lens_light, "base": maxf(0.9, float(prig.lens_light.light_energy)), "param": ""})
		if prig.get("chest_light") != null and is_instance_valid(prig.chest_light):
			_saved_head_mats.append({"obj": prig.chest_light, "base": maxf(0.8, float(prig.chest_light.light_energy)), "param": ""})
		if prig.get("head_green_dot") != null and is_instance_valid(prig.head_green_dot):
			var gm = prig.head_green_dot.get_active_material(0)
			if gm is StandardMaterial3D:
				_saved_head_mats.append({"obj": gm, "base": maxf(1.5, float((gm as StandardMaterial3D).emission_energy_multiplier)), "param": ""})
		if prig.get("lens_material") != null and prig.lens_material is ShaderMaterial:
			var lm: ShaderMaterial = prig.lens_material
			var i0 = lm.get_shader_parameter("intensity")
			_saved_head_mats.append({"obj": lm, "base": float(i0) if i0 != null else 1.75, "param": "intensity"})
		# 同时扫描头部其余带自发光的眼罩/灯珠网格
		if prig.get("head") != null and is_instance_valid(prig.head):
			for c in (prig.head as Node).get_children():
				if c is MeshInstance3D:
					var m = (c as MeshInstance3D).get_active_material(0)
					if m is StandardMaterial3D and (m as StandardMaterial3D).emission_enabled:
						_saved_head_mats.append({"obj": m, "base": maxf(1.0, float((m as StandardMaterial3D).emission_energy_multiplier)), "param": ""})
	var a := clampf(amount, 0.0, 1.0)
	# 衰减至极微弱且忽明忽暗的濒熄闪烁（最低仅剩 0.8%，脉冲最高 13%）
	var k := lerpf(1.0, 0.04, a)
	if flicker and a > 0.25:
		var wave1 := 0.5 + 0.5 * sin(t * 21.0 + sin(t * 7.3) * 2.2)
		var wave2 := 0.5 + 0.5 * sin(t * 37.0 + 1.4)
		var dropout := 0.15 if fmod(t * 2.9 + sin(t * 1.7) * 0.2, 1.0) < 0.34 else 1.0
		var sputter := (0.008 + 0.125 * pow(wave1 * 0.65 + wave2 * 0.35, 2.4)) * dropout
		k = lerpf(k, sputter, smoothstep(0.25, 0.85, a))
	for entry in _saved_head_mats:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"]) * k
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"]) * k
		elif obj is ShaderMaterial:
			var pname: String = String(entry.get("param", "intensity"))
			(obj as ShaderMaterial).set_shader_parameter(pname, float(entry["base"]) * k)


func _update_finale_dialogue(_dt: float) -> void:
	var active: Dictionary = {}
	for line in FINALE_DIALOGUE:
		var t0: float = float(line["t"])
		var dur: float = float(line["dur"])
		if t >= t0 and t < t0 + dur:
			active = line
			break
	var line_key := "" if active.is_empty() else String(active["speaker"]) + "\u0001" + String(active["text"])
	if line_key != _sub_line_key:
		_sub_line_key = line_key
		if active.is_empty():
			if _sub_visor != null and is_instance_valid(_sub_visor):
				_sub_visor.hide_animated()
		else:
			var voice_cue := String(active.get("voice", ""))
			if not voice_cue.is_empty():
				TurnEnemyAudio.play_voice(voice_cue)
			if _sub_visor != null and is_instance_valid(_sub_visor):
				_sub_visor.show_message(String(active["speaker"]), String(active["text"]),
					bool(active.get("alarm", false)))
	# 反应堆警报由 _step_audio_finale 的 reactor_alarm 循环负责（31.5..33.5），
	# 这里不再逐 0.72s 叠加 gaze_alert。
	_alarm_cd = 0.0


func _get_barrier_node() -> Node3D:
	var b: Dictionary = _arena.get("barrier", {})
	var n = b.get("node")
	if n != null and is_instance_valid(n):
		return n as Node3D
	var root_n = _arena.get("node")
	if root_n != null and is_instance_valid(root_n):
		return (root_n as Node).find_child("EnergyBarrierRig", true, false) as Node3D
	return null


func _get_barrier_mat() -> ShaderMaterial:
	var b: Dictionary = _arena.get("barrier", {})
	var m = b.get("material")
	if m is ShaderMaterial:
		return m as ShaderMaterial
	var n := _get_barrier_node()
	if n != null:
		for c in n.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).material_override is ShaderMaterial:
				return (c as MeshInstance3D).material_override as ShaderMaterial
	return null


func _get_ship_node() -> Node3D:
	var s: Dictionary = _arena.get("escape_ship", {})
	var n = s.get("ship")
	if n != null and is_instance_valid(n):
		return n as Node3D
	var root_n = _arena.get("node")
	if root_n != null and is_instance_valid(root_n):
		return (root_n as Node).find_child("EscapeShipRig", true, false) as Node3D
	return null


func _get_ship_plumes_node() -> Node3D:
	var s: Dictionary = _arena.get("escape_ship", {})
	var n = s.get("plumes")
	if n != null and is_instance_valid(n):
		return n as Node3D
	var root_n = _arena.get("node")
	if root_n != null and is_instance_valid(root_n):
		return (root_n as Node).find_child("ShipThrusterPlumesRig", true, false) as Node3D
	return null


func _get_clamps_node() -> Node3D:
	var s: Dictionary = _arena.get("escape_ship", {})
	var n = s.get("clamps")
	if n != null and is_instance_valid(n):
		return n as Node3D
	var root_n = _arena.get("node")
	if root_n != null and is_instance_valid(root_n):
		return (root_n as Node).find_child("ShipClampsRig", true, false) as Node3D
	return null
