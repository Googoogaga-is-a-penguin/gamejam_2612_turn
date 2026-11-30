extends Node
## 三号船坞电影过场演出（v3 深度重构）：
##   - Intro CG (5.4s): 统一驱动 body + torso + 4腿IK（彻底消除身体分离）、太空俯冲自然姿态入坞（+108m->+22.5m）、
##     插剑滑行急停（22.5m->16.5m，后仰下蹲缓冲、双手实握剑柄、前喷反推与炽热灼痕）；
##   - Finale CG (42.0s 慢动作节奏):
##     1. Boss 连环解体 + 屏障瓦解 + 145m 逃生飞船点燃 4 联主推进器强行起飞逃跑；
##     2. 慢动作蓄力：脸部/头灯能量暗淡特写 → 仅剑刃大幅变长变粗（5.2x长/3.6x粗，剑柄 1.0x 不变）；
##     3. 慢动作角色过顶甩臂投掷动画 → 剑脱手且旋转方向与挥臂完全一致（前翻纵转），零剑气，伴随半透明线状尾迹；
##     4. 旋转巨剑沿高抛弧线精准斩中飞船推进器前方的发动机舱；
##     5. 光线步进体积火焰从发动机舱缓慢向全舰扩散爆炸，推进器熄灭、舰体倾斜解体；
##     6. 警报骤停 + Nova0 终章对话 + 母舰白光引爆。

const Style := preload("res://ui/turn_style.gd")
const U := 1.0 / 0.547

enum Mode { NONE, INTRO, FINALE }

const INTRO_DUR := 5.4
const FINALE_DUR := 42.0

const FINALE_DIALOGUE := [
	{"t": 2.6,  "dur": 2.4, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "Nova-05 失效了！主引擎紧急点火——强行起飞！"},
	{"t": 17.5, "dur": 2.4, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "那是什么飞过来了？！规避——来不及了！！"},
	{"t": 22.0, "dur": 2.6, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "发动机舱被劈穿了！推进器失控！！"},
	{"t": 30.5, "dur": 2.1, "speaker": "自由号 · 舰载警报", "text": "警报：反应堆临界，飞船即将爆炸。", "alarm": true},
	{"t": 32.6, "dur": 1.3, "speaker": "系统广播", "text": "（警报骤停）"},
	{"t": 33.9, "dur": 1.9, "speaker": "电子音", "text": "其实我不想你来的。"},
	{"t": 35.8, "dur": 1.2, "speaker": "Sivi", "text": "你是谁？"},
	{"t": 37.0, "dur": 1.9, "speaker": "Nova0", "text": "我是 Nova0，也许你在实验室里看到过。"},
	{"t": 38.9, "dur": 1.1, "speaker": "Sivi", "text": "你会死吗？"},
	{"t": 40.0, "dur": 2.0, "speaker": "Nova0", "text": "会，但和你一起。"},
]

# 145m 逃生飞船自推进器前方发动机舱(+38m)向舰首缓慢扩散的 7 段体积火焰爆炸
const SHIP_BOOM_STAGES := [
	{"t": 21.55, "off": Vector3(38.0, 2.0, 18.0),  "r": 20.0, "snd": "slam"},
	{"t": 22.65, "off": Vector3(46.0, 4.0, 16.0),  "r": 22.0, "snd": "slam"},
	{"t": 23.80, "off": Vector3(22.0, 5.0, 20.0),  "r": 24.0, "snd": "slam"},
	{"t": 25.00, "off": Vector3(2.0, 8.0, 20.0),   "r": 26.0, "snd": "death"},
	{"t": 26.20, "off": Vector3(-20.0, 4.0, 18.0), "r": 28.0, "snd": "death"},
	{"t": 27.35, "off": Vector3(-42.0, 2.0, 16.0), "r": 30.0, "snd": "death"},
	{"t": 28.45, "off": Vector3(0.0, 6.0, 14.0),   "r": 40.0, "snd": "death"},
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
var _retro_plumes: Node3D
var _dive_plumes: Node3D
var _scorch_groove: MeshInstance3D
var _thrown_sword_rig: Node3D
var _sword_trail_mi: MeshInstance3D
var _sword_trail_mesh: ImmediateMesh
var _trail_pts: Array = [] # Array of [tip_world, base_world]

var _ship_flash_light: OmniLight3D
var _sub_layer: CanvasLayer
var _sub_panel: PanelContainer
var _sub_speaker: Label
var _sub_text: Label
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
var _blade_entries: Array = [] # [{node, base_scale}]
var _saved_head_mats: Array = []
var _ship_bursts: Array = []


func _ensure_nodes() -> void:
	if _shot_cam == null or not is_instance_valid(_shot_cam):
		_shot_cam = Camera3D.new()
		_shot_cam.name = "HangarCGCamera"
		_shot_cam.far = 1600.0
		_shot_cam.near = 0.06
		_shot_cam.set_cull_mask_value(2, false) # 绝不渲染 WallShadow 的 Layer 2 白色投影代理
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

		_sub_panel = PanelContainer.new()
		_sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sub_panel.anchor_left = 0.16
		_sub_panel.anchor_right = 0.84
		_sub_panel.anchor_top = 0.80
		_sub_panel.anchor_bottom = 0.93
		_sub_panel.theme = Style.theme()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.025, 0.035, 0.055, 0.84)
		sb.border_color = Color(0.95, 0.62, 0.22, 0.72)
		sb.border_width_left = 3
		sb.border_width_top = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		sb.content_margin_left = 22
		sb.content_margin_right = 22
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
		_sub_panel.add_theme_stylebox_override("panel", sb)
		_sub_panel.visible = false
		_sub_layer.add_child(_sub_panel)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		_sub_panel.add_child(vb)

		_sub_speaker = Label.new()
		_sub_speaker.add_theme_font_size_override("font_size", 13)
		_sub_speaker.add_theme_color_override("font_color", Color(0.96, 0.72, 0.34))
		vb.add_child(_sub_speaker)

		_sub_text = Label.new()
		_sub_text.add_theme_font_size_override("font_size", 19)
		_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sub_text.add_theme_color_override("font_color", Color(0.94, 0.96, 0.99))
		vb.add_child(_sub_text)


func _build_cg_props() -> void:
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.55, 0.92, 1.0, 0.78)
	pmat.emission_enabled = true
	pmat.emission = Color(0.32, 0.85, 1.0)
	pmat.emission_energy_multiplier = 4.8
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# 1a. 太空高速俯冲向后喷射尾焰（Intro 镜头 1）
	_dive_plumes = Node3D.new()
	_dive_plumes.visible = false
	_fx_root.add_child(_dive_plumes)
	for sx: float in [-0.30, 0.30]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.02 * U
		cone.bottom_radius = 0.13 * U
		cone.height = 2.4 * U
		cone.radial_segments = 14
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = pmat
		mi.position = Vector3(sx, 1.25, 1.45) * U
		mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dive_plumes.add_child(mi)

	# 1b. 反推减速向前喷射尾焰（Intro 镜头 2 刹车）
	_retro_plumes = Node3D.new()
	_retro_plumes.visible = false
	_fx_root.add_child(_retro_plumes)
	for sx: float in [-0.34, 0.34]:
		var cone2 := CylinderMesh.new()
		cone2.top_radius = 0.02 * U
		cone2.bottom_radius = 0.13 * U
		cone2.height = 1.65 * U
		cone2.radial_segments = 14
		var mi2 := MeshInstance3D.new()
		mi2.mesh = cone2
		mi2.material_override = pmat
		mi2.position = Vector3(sx, 1.28, -1.05) * U
		mi2.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_retro_plumes.add_child(mi2)

	# 2. 插剑滑行地面炽热熔融灼痕
	var sm := BoxMesh.new()
	sm.size = Vector3(0.20, 0.05, 6.2) * U
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(1.0, 0.55, 0.15)
	smat.emission_enabled = true
	smat.emission = Color(1.0, 0.36, 0.04)
	smat.emission_energy_multiplier = 6.5
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_scorch_groove = MeshInstance3D.new()
	_scorch_groove.mesh = sm
	_scorch_groove.material_override = smat
	_scorch_groove.visible = false
	_scorch_groove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_scorch_groove)

	# 3. 脱手旋转巨剑容器（直接挂载主角真实 weapon_root）
	_thrown_sword_rig = Node3D.new()
	_thrown_sword_rig.visible = false
	_fx_root.add_child(_thrown_sword_rig)
	var tl := OmniLight3D.new()
	tl.light_color = Color(0.38, 0.88, 1.0)
	tl.light_energy = 24.0
	tl.omni_range = 32.0 * U
	tl.shadow_enabled = false
	_thrown_sword_rig.add_child(tl)

	# 4. 旋转飞剑空中半透明线状/丝带尾迹（ImmediateMesh 动态生成，无剑气）
	_sword_trail_mesh = ImmediateMesh.new()
	var tr_mat := StandardMaterial3D.new()
	tr_mat.albedo_color = Color(0.42, 0.90, 1.0, 0.52)
	tr_mat.emission_enabled = true
	tr_mat.emission = Color(0.30, 0.85, 1.0)
	tr_mat.emission_energy_multiplier = 4.2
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
	_ship_flash_light.light_color = Color(1.0, 0.65, 0.25)
	_ship_flash_light.light_energy = 0.0
	_ship_flash_light.omni_range = 160.0 * U
	_ship_flash_light.shadow_enabled = false
	_fx_root.add_child(_ship_flash_light)


func reset() -> void:
	running = false
	mode = Mode.NONE
	t = 0.0
	_boss_boom_idx = 0
	_ship_boom_idx = 0
	_ship_hidden = false
	_mothership_blown = false
	_ship_escape_x = 0.0
	_clear_ship_bursts()
	_trail_pts.clear()
	if _sword_trail_mesh != null:
		_sword_trail_mesh.clear_surfaces()
	_restore_player_rig()
	if _retro_plumes != null:
		_retro_plumes.visible = false
	if _dive_plumes != null:
		_dive_plumes.visible = false
	if _scorch_groove != null:
		_scorch_groove.visible = false
	if _thrown_sword_rig != null:
		_thrown_sword_rig.visible = false
	if _sword_trail_mi != null:
		_sword_trail_mi.visible = false
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = 0.0
	if _sub_panel != null:
		_sub_panel.visible = false
	if _fade_rect != null:
		_fade_rect.color = Color(1.0, 0.95, 0.88, 0.0)
	var plumes := _get_ship_plumes_node()
	if plumes != null:
		plumes.visible = false
	if is_instance_valid(_play_cam):
		_play_cam.make_current()
	if is_instance_valid(_hud):
		_hud.visible = true


func start_intro(level: Node, player: Node, boss: Node, play_cam: Camera3D, hud: CanvasLayer, arena: Dictionary) -> void:
	_ensure_nodes()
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
	if is_instance_valid(_hud):
		_hud.visible = false
	_prepare_third_person_rig(Vector3(0.0, 18.0, 108.0) * U)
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
	running = true
	t = 0.0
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


## 精确识别 weapon_spin 下属于剑刃的网格（y >= 0.238），保持剑柄/护手 1.0x 严格不变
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
			(obj as ShaderMaterial).set_shader_parameter("glow", float(entry["base"]))
	_saved_head_mats.clear()


func step(dt: float) -> bool:
	if not running:
		return false
	t += dt
	if mode == Mode.INTRO:
		_step_intro(dt)
	elif mode == Mode.FINALE:
		_step_finale(dt)
	return running


# ================================================================== INTRO CG (5.4s)
func _step_intro(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	if prig == null:
		_finish_intro()
		return
	prig.set_first_person_view(false)
	if prig.has_method("set_body_hidden"):
		prig.set_body_hidden(false)

	if t < 1.55:
		# 镜头 1: 外太空飞入 +115m 延伸船坞发射通道（统一 body 俯冲前倾姿态，无身体分离）
		var u := clampf(t / 1.55, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - u, 1.85)
		var p_from := Vector3(0.0, 18.0, 108.0) * U
		var p_land := Vector3(0.0, 0.0, 22.5) * U
		prig.global_position = p_from.lerp(p_land, e)
		prig.heading = 0.0
		prig.rotation.y = 0.0
		prig.move_command = Vector3(0.0, 0.0, -1.0)
		prig.dash_time = 0.35
		if prig.get("body") != null:
			prig.body.position.y = _saved_body_y
			# 俯冲流线前倾姿态（随接近地面逐渐抬头拉平）
			prig.body.rotation = Vector3(lerpf(-0.54, -0.18, u), 0.0, 0.0)
		if prig.get("torso") != null:
			prig.torso.rotation = Vector3(lerpf(-0.18, 0.0, u), 0.0, 0.0)
		if prig.weapon_root != null:
			prig.weapon_root.visible = true
			prig.weapon_root.position = Vector3(0.32, 0.24, -0.22)
			prig.weapon_root.rotation = Vector3(-1.85, 0.25, -0.42)
			if prig.has_method("_update_arms"):
				prig._update_arms({})
		if prig.has_method("_update_legs"):
			prig._update_legs(dt, 0.85)
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)

		_dive_plumes.visible = true
		_dive_plumes.global_position = prig.global_position
		_dive_plumes.rotation = Vector3(lerpf(-0.54, -0.18, u), 0.0, 0.0)
		_retro_plumes.visible = false
		_scorch_groove.visible = false

		_shot_cam.fov = 62.0
		var cam_p: Vector3 = prig.global_position + Vector3(lerpf(-4.2, -3.4, u), lerpf(1.4, 1.15, u), lerpf(-4.4, -3.8, u)) * U
		_shot_cam.look_at_from_position(cam_p, prig.global_position + Vector3(0.0, 1.0, 0.0) * U, Vector3.UP)

	elif t < 3.85:
		# 镜头 2: 高速→急停滑行刹车（统一 body 下蹲后仰 + 四足 IK 抓地 + 双手握真剑斜插甲板 + 前喷反推）
		var u2 := clampf((t - 1.55) / 2.30, 0.0, 1.0)
		var e2 := 1.0 - pow(1.0 - u2, 3.6)
		var p_start := Vector3(0.0, 0.0, 22.5) * U
		var p_stop := Vector3(0.0, 0.0, 16.5) * U
		prig.global_position = p_start.lerp(p_stop, e2)
		prig.heading = 0.0
		prig.rotation.y = 0.0
		prig.move_command = Vector3(0.0, 0.0, 1.0)
		prig.dash_time = 0.28 * (1.0 - u2)

		var brace := sin(PI * clampf(u2 * 1.08, 0.0, 1.0))
		if prig.get("body") != null:
			# 移动统一根 body.position.y（躯干与下盘整体下沉，绝不分离！）
			prig.body.position.y = _saved_body_y - brace * 0.24
			prig.body.rotation = Vector3(0.18 * brace, 0.0, 0.0)
		if prig.get("torso") != null:
			prig.torso.rotation = Vector3(0.16 * brace, -0.22 * brace, 0.0)
		if prig.weapon_root != null:
			prig.weapon_root.visible = true
			# 双手将剑柄压低前伸、剑尖斜插入钢甲板制动
			prig.weapon_root.position = Vector3(0.22, 0.16, -0.44)
			prig.weapon_root.rotation = Vector3(-2.38, 0.18, 0.12)
			if prig.has_method("_update_arms"):
				prig._update_arms({})
		if prig.has_method("_update_legs"):
			prig._update_legs(dt, 0.0)
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)

		_dive_plumes.visible = false
		_retro_plumes.visible = u2 < 0.85
		_retro_plumes.global_position = prig.global_position
		_retro_plumes.scale = Vector3.ONE * lerpf(1.25, 0.22, u2)

		_scorch_groove.visible = true
		var slide_len: float = maxf(0.20, (22.5 - float(prig.global_position.z) / U))
		_scorch_groove.scale = Vector3(1.0, 1.0, slide_len / 6.2)
		_scorch_groove.global_position = Vector3(0.26, 0.04, 22.5 - slide_len * 0.5) * U

		_spark_cd -= dt
		if _spark_cd <= 0.0 and u2 < 0.85:
			_spark_cd = 0.045
			var sp_pos: Vector3 = prig.global_position + Vector3(0.26, 0.10, -0.70) * U
			if Fx != null:
				Fx.spark(sp_pos, Vector3(0.25, 0.85, 0.5).normalized(), 1.8)
			if u2 < 0.08:
				Snd.play_at("clang", sp_pos, {"gain": 1.45, "prio": 4})
				if Fx != null:
					Fx.shake(0.75)

		_shot_cam.fov = 50.0
		var cam_side: Vector3 = prig.global_position + Vector3(3.2, 1.15, -2.5) * U
		_shot_cam.look_at_from_position(cam_side, prig.global_position + Vector3(0.0, 0.90, -0.25) * U, Vector3.UP)

	else:
		# 镜头 3: 拔剑起身，过肩广角揭示 162m 船坞、Boss、若隐若现屏障与 145m 逃生飞船
		var u3 := clampf((t - 3.85) / (INTRO_DUR - 3.85), 0.0, 1.0)
		_dive_plumes.visible = false
		_retro_plumes.visible = false
		prig.global_position = Vector3(0.0, 0.0, 16.5) * U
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
		_shot_cam.fov = lerpf(56.0, 74.0, u3)
		var cam_from := Vector3(-3.8, 2.2, 20.5) * U
		var cam_to := Vector3(0.0, 2.3, 17.6) * U
		_shot_cam.look_at_from_position(cam_from.lerp(cam_to, smoothstep(0.0, 1.0, u3)),
			Vector3(0.0, 10.5, -24.0) * U, Vector3.UP)

	if t >= INTRO_DUR:
		_finish_intro()


func _finish_intro() -> void:
	running = false
	mode = Mode.NONE
	_dive_plumes.visible = false
	_retro_plumes.visible = false
	_scorch_groove.visible = false
	_restore_player_rig()
	if _player != null and _player.rig != null:
		_player.rig.global_position = Vector3(0.0, 0.0, 17.5) * U
		_player.rig.set_first_person_view(true)
	if is_instance_valid(_play_cam):
		_play_cam.make_current()
	if is_instance_valid(_hud):
		_hud.visible = true
	if _level != null and _level.has_method("on_intro_cg_finished"):
		_level.call("on_intro_cg_finished")


# ================================================================== FINALE CG (42.0s 慢动作电影级演出)
func _step_finale(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	var base_ship_pos := Vector3(0.0, 19.0, -126.0) * U
	_update_finale_dialogue(dt)
	_step_ship_bursts(dt)
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = maxf(0.0, _ship_flash_light.light_energy - dt * 24.0)

	# Boss 死后飞船点燃 4 联主推进器并开始缓慢加速向 -X 方向强行起飞逃跑（直至发动机被斩中）
	var ship_n := _get_ship_node()
	var plumes_n := _get_ship_plumes_node()
	if t >= 2.4 and not _ship_hidden:
		if plumes_n != null:
			plumes_n.visible = (t < 23.0)
			if plumes_n.visible:
				var fl := 0.92 + 0.14 * sin(t * 42.0)
				plumes_n.scale = Vector3(fl, 1.0, 1.0)
		var cl := _get_clamps_node()
		if cl != null and t >= 3.2:
			cl.visible = false
		if t < 21.6:
			_ship_escape_x -= dt * 1.15 * U # 缓缓启动加速逃离泊位
		if ship_n != null and is_instance_valid(ship_n):
			ship_n.position = base_ship_pos + Vector3(_ship_escape_x, 0.0, 0.0)

	var cur_ship_pos := base_ship_pos + Vector3(_ship_escape_x, 0.0, 0.0)
	# 飞船推进器前方的发动机舱世界坐标（飞剑弧线精确斩击点）
	var engine_hit_pos := cur_ship_pos + Vector3(38.0, 2.0, 14.0) * U

	if t < 4.5:
		# 镜头 1 (0.0..4.5s): Boss 实体 5 段连环解体 + 屏障溶解 + 145m 逃生飞船推进器猛烈点火逃跑
		var u := clampf(t / 4.5, 0.0, 1.0)
		var bcore = _boss.get("boss") if _boss != null else null
		if bcore != null:
			var boss_burst_times := [0.2, 0.85, 1.45, 2.05, 2.60]
			var boss_offs := [Vector3(1.6, 0.8, 1.2), Vector3(-1.8, -0.5, 0.9), Vector3(0.4, 1.5, -1.4), Vector3(-0.9, 0.2, 1.6), Vector3.ZERO]
			while _boss_boom_idx < boss_burst_times.size() and t >= float(boss_burst_times[_boss_boom_idx]):
				bcore.spawn_burst(bcore.body_center + boss_offs[_boss_boom_idx], 2.4 + float(_boss_boom_idx) * 0.35, 2.4)
				Snd.play_at("slam", bcore.to_global(bcore.body_center), {"gain": 1.35, "prio": 4})
				_boss_boom_idx += 1
			if t >= 2.75:
				bcore.visible = false
		var bar_mat := _get_barrier_mat()
		if bar_mat != null:
			bar_mat.set_shader_parameter("dissolve", smoothstep(0.25, 0.92, u))
		if u > 0.94:
			var bar_n := _get_barrier_node()
			if bar_n != null:
				bar_n.visible = false
		_shot_cam.fov = 60.0
		var cam_p := Vector3(16.0, 7.0, 22.0) * U
		var look_p := Vector3(0.0, 10.0, -8.0).lerp(Vector3(18.0, 18.0, -110.0), smoothstep(0.45, 1.0, u)) * U
		_shot_cam.look_at_from_position(cam_p, look_p, Vector3.UP)

	elif t < 11.5:
		# 镜头 2 (4.5..11.5s, 7s 慢动作蓄力):
		#   4.5..7.8s 脸部/头部特写 —— 清晰展现头灯与面罩能量缓缓暗淡下去；
		#   7.8..11.5s 缓拉全景 —— 仅剑刃大幅变长变粗（5.2x长 / 3.6x粗，剑柄 1.0x 不变）！
		var u2 := clampf((t - 4.5) / 7.0, 0.0, 1.0)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			var z_m := lerpf(11.5, 16.5, smoothstep(0.0, 0.22, u2))
			prig.global_position = Vector3(0.0, 0.0, z_m) * U
			prig.heading = 0.0
			prig.rotation.y = 0.0
			if prig.get("body") != null:
				prig.body.position.y = _saved_body_y
				prig.body.rotation = Vector3.ZERO
			if prig.get("torso") != null:
				prig.torso.rotation = Vector3(-0.08 * u2, 0.0, 0.0)
			if prig.has_method("_update_legs"):
				prig._update_legs(dt, 0.0)
			if prig.get("hair") != null:
				prig.hair.update(dt, prig)
			# 头部能量缓慢暗淡（前 3.3s 脸部特写中全程清晰可见）
			_dim_head_lights(smoothstep(0.06, 0.52, u2))
			if prig.weapon_root != null:
				prig.weapon_root.visible = true
				# 仅放大剑刃（5.2倍长、3.6倍粗），剑柄与护手严格保持 1.0x！
				var grow := smoothstep(0.28, 0.96, u2)
				_set_blade_only_scale(lerpf(1.0, 3.6, grow), lerpf(1.0, 5.2, grow))
				var raise_w := smoothstep(7.4, 8.6, t)
				prig.weapon_root.position = Vector3(lerpf(0.46, 0.26, raise_w), lerpf(0.24, 0.48, raise_w), -0.42)
				prig.weapon_root.rotation = Vector3(lerpf(-0.55, -0.22, raise_w), 0.12, lerpf(-0.26, -0.10, raise_w))
				if prig.has_method("_update_arms"):
					prig._update_arms({})
		var p_at: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		if t < 7.8:
			# 紧贴脸部/头部的慢动作能量暗淡特写（剑身移至侧下方，完全不遮挡面部与头灯）
			var uf := clampf((t - 4.5) / 3.3, 0.0, 1.0)
			_shot_cam.fov = lerpf(30.0, 26.0, uf)
			var cam_face: Vector3 = p_at + Vector3(lerpf(-0.55, -0.35, uf), 1.98, -1.28) * U
			_shot_cam.look_at_from_position(cam_face, p_at + Vector3(0.0, 1.88, -0.06) * U, Vector3.UP)
		else:
			# 缓缓拉远仰拍：清晰展示不变的剑柄与暴涨至 5.2x 的巨型光剑剑刃！
			var ub := clampf((t - 7.8) / 3.7, 0.0, 1.0)
			_shot_cam.fov = lerpf(42.0, 58.0, ub)
			var cam_b: Vector3 = p_at + Vector3(lerpf(2.2, 4.8, ub), lerpf(1.6, 2.2, ub), lerpf(-2.6, -5.8, ub)) * U
			_shot_cam.look_at_from_position(cam_b, p_at + Vector3(0.2, 2.4 * lerpf(0.7, 1.25, ub), -0.3) * U, Vector3.UP)

	elif t < 14.5:
		# 镜头 3 (11.5..14.5s, 3s 慢动作投掷剑动画):
		#   11.5..13.1s 转身后拉蓄势举剑 -> 13.1..13.9s 过顶全力前甩挥臂 -> 13.55s 脱手前翻飞出！
		var u_th := clampf((t - 11.5) / 3.0, 0.0, 1.0)
		var wind := smoothstep(0.0, 0.52, u_th)
		var whip := smoothstep(0.52, 0.80, u_th)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			if prig.get("body") != null:
				prig.body.position.y = _saved_body_y - 0.14 * whip
				prig.body.rotation = Vector3(lerpf(0.14 * wind, -0.26, whip), 0.0, 0.0)
			if prig.get("torso") != null:
				# 蓄势右转后仰 -> 爆发性左转前压甩臂投掷
				prig.torso.rotation = Vector3(
					lerpf(-0.32 * wind, 0.42, whip),
					lerpf(-0.85 * wind, 0.65, whip),
					lerpf(-0.18 * wind, 0.16, whip))
			if prig.weapon_root != null and not _weapon_thrown:
				# 剑随蓄势举高后拉 -> 过顶猛甩至正前方脱手点
				var w_pos := Vector3(0.26, 0.48, -0.44).lerp(Vector3(0.42, 0.82, 0.18), wind).lerp(Vector3(0.10, 0.72, -0.68), whip)
				var w_rot := Vector3(-0.22, 0.10, -0.10).lerp(Vector3(0.68, -0.20, -0.30), wind).lerp(Vector3(-1.45, 0.15, 0.08), whip)
				prig.weapon_root.position = w_pos
				prig.weapon_root.rotation = w_rot
				if prig.has_method("_update_arms"):
					prig._update_arms({})
				# t >= 13.55s：挥臂至最高前甩瞬间，真实剑脱手进入高抛弧线！
				if t >= 13.55:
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
			# 脱手后 13.55..14.5s 慢动作起飞初段（与镜头 4 弧线无缝衔接）
			var uf0 := clampf((t - 13.55) / (21.5 - 13.55), 0.0, 1.0)
			_update_thrown_sword_arc(uf0, Vector3(0.0, 2.8, 15.2) * U, engine_hit_pos)

		var p_at_t: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		_shot_cam.fov = 54.0
		var cam_th: Vector3 = p_at_t + Vector3(lerpf(4.6, -4.4, whip), lerpf(2.2, 2.8, whip), lerpf(-2.8, 4.6, whip)) * U
		var look_th: Vector3 = _thrown_sword_rig.global_position if _weapon_thrown else (p_at_t + Vector3(0.2, 1.7, -0.3) * U)
		_shot_cam.look_at_from_position(cam_th, look_th, Vector3.UP)

	elif t < 21.5:
		# 镜头 4 (14.5..21.5s, 7s 慢动作弧线旋转飞行 + 半透明线状尾迹 -> 精准斩中推进器前方发动机舱！)
		var uf := clampf((t - 13.55) / (21.5 - 13.55), 0.0, 1.0)
		var cur_p := _update_thrown_sword_arc(uf, Vector3(0.0, 2.8, 15.2) * U, engine_hit_pos)
		_shot_cam.fov = 56.0
		# 慢动作侧上方跟拍：清晰展现高抛弧线、前翻旋转方向与拖曳的半透明线状尾迹，以及前方喷火逃跑的 145m 飞船
		var cam_side_off := Vector3(lerpf(14.0, 26.0, uf), lerpf(6.5, 10.0, uf), lerpf(12.0, 24.0, uf)) * U
		_shot_cam.look_at_from_position(cur_p + cam_side_off, cur_p.lerp(engine_hit_pos, 0.35), Vector3.UP)

	elif t < 30.5:
		# 镜头 5 (21.5..30.5s, 9s 缓慢扩散体积火焰爆炸): 从发动机舱向整艘 145m 飞船逐段引爆解体
		_thrown_sword_rig.visible = false
		_sword_trail_mi.visible = false
		while _ship_boom_idx < SHIP_BOOM_STAGES.size() and t >= float(SHIP_BOOM_STAGES[_ship_boom_idx]["t"]):
			var stg: Dictionary = SHIP_BOOM_STAGES[_ship_boom_idx]
			var bpos := cur_ship_pos + (stg["off"] as Vector3) * U
			var brad: float = float(stg["r"])
			_spawn_ship_burst(bpos, brad)
			Snd.play_at(String(stg["snd"]), bpos, {"gain": 1.8, "prio": 4})
			if _ship_flash_light != null:
				_ship_flash_light.global_position = bpos
				_ship_flash_light.light_energy = 52.0
			if Fx != null:
				Fx.shake(1.1 + float(_ship_boom_idx) * 0.14)
			_ship_boom_idx += 1

		if ship_n != null and is_instance_valid(ship_n):
			if t >= 28.6 and not _ship_hidden:
				_ship_hidden = true
				ship_n.visible = false
			elif not _ship_hidden:
				var tilt := smoothstep(22.2, 28.5, t)
				ship_n.rotation = Vector3(0.02 + tilt * 0.24, 0.05, -tilt * 0.28)
				ship_n.position = cur_ship_pos + Vector3(0.0, -tilt * 11.0 * U, 0.0)

		_shot_cam.fov = 58.0
		var shake := Vector3(sin(t * 37.0), cos(t * 43.0), 0.0) * (maxf(0.0, 1.0 - (t - 21.5) * 0.11) * 0.55 * U)
		_shot_cam.look_at_from_position(Vector3(34.0, 24.0, -18.0) * U + shake, cur_ship_pos + Vector3(12.0, 4.0, 0.0) * U, Vector3.UP)

	else:
		# 镜头 6 (30.5..42.0s): 警报骤停 + Nova0 终章对话 + 母舰白光引爆
		var u6 := clampf((t - 30.5) / (FINALE_DUR - 30.5), 0.0, 1.0)
		_shot_cam.fov = 52.0
		var p_at2: Vector3 = prig.global_position if prig != null else Vector3(0.0, 0.0, 16.5 * U)
		var orbit_cam: Vector3 = p_at2 + Vector3(lerpf(-5.0, 4.6, u6), 2.3, -4.5) * U
		_shot_cam.look_at_from_position(orbit_cam, p_at2 + Vector3(0.0, 1.4, 2.0) * U, Vector3.UP)
		if t >= FINALE_DUR - 1.9:
			var wf := smoothstep(FINALE_DUR - 1.9, FINALE_DUR, t)
			_fade_rect.color = Color(1.0, 0.94, 0.86, wf)
			if not _mothership_blown and wf > 0.35:
				_mothership_blown = true
				Snd.play_at("death", p_at2, {"gain": 1.8, "prio": 4})
				if Fx != null:
					Fx.shake(2.0)

	if t >= FINALE_DUR:
		running = false
		mode = Mode.NONE
		if _sub_panel != null:
			_sub_panel.visible = false
		if _level != null and _level.has_method("on_finale_cg_finished"):
			_level.call("on_finale_cg_finished")


## 慢动作高抛弧线 + 与过顶甩臂方向一致的前翻旋转 + 半透明线状尾迹
func _update_thrown_sword_arc(u: float, start_p: Vector3, target_p: Vector3) -> Vector3:
	var base_p := start_p.lerp(target_p, u)
	# 清晰高抛弧线（最高抬升 34m，越过深渊后下切斩入发动机舱）
	var arc_y := sin(PI * u) * 34.0 * U
	var cur_p := base_p + Vector3(0.0, arc_y, 0.0)
	_thrown_sword_rig.visible = true
	_thrown_sword_rig.global_position = cur_p
	_thrown_sword_rig.scale = Vector3.ONE * lerpf(1.45, 2.35, u)

	# 使旋转平面严格对齐飞行方向（yaw 对齐目标），并沿过顶前甩方向缓慢前翻（pitch = -u * TAU * 4.5）
	var flat_dir := Vector3(target_p.x - start_p.x, 0.0, target_p.z - start_p.z).normalized()
	var flight_yaw := atan2(-flat_dir.x, -flat_dir.z)
	var spin_pitch := -u * TAU * 4.5
	_thrown_sword_rig.rotation = Vector3(spin_pitch, flight_yaw, 0.0)

	# 记录大剑剑尖与剑身中段世界坐标，生成空中半透明线状/丝带尾迹
	var b_up: Vector3 = _thrown_sword_rig.global_transform.basis.y.normalized()
	var tip_w: Vector3 = cur_p + b_up * (6.2 * U * lerpf(1.0, 1.35, u))
	var mid_w: Vector3 = cur_p + b_up * (2.6 * U * lerpf(1.0, 1.35, u))
	_trail_pts.append([tip_w, mid_w])
	if _trail_pts.size() > 34:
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


func _spawn_ship_burst(world_pos: Vector3, radius_m: float) -> void:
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
		"life": 3.6,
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
		var k: float = 0.58 + 0.48 * smoothstep(0.0, 0.38, u)
		mi.scale = Vector3.ONE * (float(b["rad"]) * 2.42 * k)
		keep.append(b)
	_ship_bursts = keep


func _dim_head_lights(amount: float) -> void:
	if _player == null or _player.rig == null:
		return
	var prig = _player.rig
	if _saved_head_mats.is_empty():
		if prig.get("lens_light") != null and is_instance_valid(prig.lens_light):
			_saved_head_mats.append({"obj": prig.lens_light, "base": float(prig.lens_light.light_energy)})
		if prig.get("chest_light") != null and is_instance_valid(prig.chest_light):
			_saved_head_mats.append({"obj": prig.chest_light, "base": float(prig.chest_light.light_energy)})
		if prig.get("head_green_dot") != null and is_instance_valid(prig.head_green_dot):
			var gm = prig.head_green_dot.get_active_material(0)
			if gm is StandardMaterial3D:
				_saved_head_mats.append({"obj": gm, "base": float((gm as StandardMaterial3D).emission_energy_multiplier)})
		if prig.get("lens_material") != null and prig.lens_material is ShaderMaterial:
			var lm: ShaderMaterial = prig.lens_material
			var g0 = lm.get_shader_parameter("glow")
			if g0 != null:
				_saved_head_mats.append({"obj": lm, "base": float(g0)})
	var k := lerpf(1.0, 0.02, clampf(amount, 0.0, 1.0))
	for entry in _saved_head_mats:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"]) * k
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"]) * k
		elif obj is ShaderMaterial:
			(obj as ShaderMaterial).set_shader_parameter("glow", float(entry["base"]) * k)


func _update_finale_dialogue(dt: float) -> void:
	var active: Dictionary = {}
	for line in FINALE_DIALOGUE:
		var t0: float = float(line["t"])
		var dur: float = float(line["dur"])
		if t >= t0 and t < t0 + dur:
			active = line
			break
	if active.is_empty():
		_sub_panel.visible = false
	else:
		_sub_panel.visible = true
		_sub_speaker.text = String(active["speaker"])
		_sub_text.text = String(active["text"])
		if bool(active.get("alarm", false)):
			_alarm_cd -= dt
			if _alarm_cd <= 0.0:
				_alarm_cd = 0.72
				Snd.play_at("gaze_alert", _shot_cam.global_position, {"gain": 1.35, "prio": 4})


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
