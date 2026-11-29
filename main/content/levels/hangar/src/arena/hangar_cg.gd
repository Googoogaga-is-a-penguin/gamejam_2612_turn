extends Node
## 三号船坞完整电影过场演出（Intro 太空高速入场插剑刹车 + Finale 慢节奏蓄力真剑旋转投掷 + 大船扩散爆炸）。
##
## 修复要点：
##   1. Intro CG 强制开启第三人称全身（set_body_hidden(false)）并每帧同步头发/骨骼（杜绝双头发/头发离体）；
##   2. 开头高速→急停减速曲线（115m→22m→16.5m），插入地面剑姿 + 下蹲四足冲击姿态 + 背包反推喷口向前猛喷 + 地面灼痕与密集火花；
##   3. Finale CG 放慢至 32.5s：Boss 实体连环引爆解体（无巨型白光球）→ 屏障瓦解 → 真实 head_green_dot 变暗 + 真实 weapon_root 剑刃变长变粗 →
##      隐藏手中剑并扔出真实复制的旋转巨剑与月牙剑气 → 145m 逃生飞船从撞击点向全舰逐段扩散爆炸 → Nova0 对话 → 整船白光引爆。

const Style := preload("res://ui/turn_style.gd")
const Geo := preload("res://hangar/src/arena/hangar_geo.gd")
const THRUSTER_SHADER_PATH := "res://hangar/gfx/hangar_thruster.gdshader"
const U := 1.0 / 0.547

enum Mode { NONE, INTRO, FINALE }

const INTRO_DUR := 5.4
const FINALE_DUR := 32.5

const FINALE_DIALOGUE := [
	{"t": 12.6, "dur": 2.2, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "飞船怎么还没启动？！"},
	{"t": 15.2, "dur": 2.4, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "护盾被劈穿了——来不及了！！"},
	{"t": 20.8, "dur": 2.4, "speaker": "自由号 · 舰载警报", "text": "警报：反应堆临界，飞船即将爆炸。", "alarm": true},
	{"t": 23.2, "dur": 1.4, "speaker": "系统广播", "text": "（警报骤停）"},
	{"t": 24.6, "dur": 2.0, "speaker": "电子音", "text": "其实我不想你来的。"},
	{"t": 26.6, "dur": 1.3, "speaker": "Sivi", "text": "你是谁？"},
	{"t": 27.9, "dur": 2.0, "speaker": "Nova0", "text": "我是 Nova0，也许你在实验室里看到过。"},
	{"t": 29.9, "dur": 1.1, "speaker": "Sivi", "text": "你会死吗？"},
	{"t": 31.0, "dur": 1.8, "speaker": "Nova0", "text": "会，但和你一起。"},
]

# 145m 逃生飞船逐段扩散爆炸时间表（从右舷中弹点向舰首/舰尾/主反应堆缓慢蔓延）
const SHIP_BOOM_STAGES := [
	{"t": 12.85, "off": Vector3(20.0, 4.0, 24.0),  "r": 18.0, "snd": "slam"},
	{"t": 14.05, "off": Vector3(4.0, 7.0, 26.0),   "r": 22.0, "snd": "slam"},
	{"t": 15.20, "off": Vector3(-16.0, 2.0, 24.0), "r": 24.0, "snd": "slam"},
	{"t": 16.35, "off": Vector3(36.0, -3.0, 20.0), "r": 26.0, "snd": "death"},
	{"t": 17.40, "off": Vector3(-38.0, 5.0, 20.0), "r": 28.0, "snd": "death"},
	{"t": 18.30, "off": Vector3(0.0, 10.0, 22.0),  "r": 34.0, "snd": "death"},
	{"t": 19.35, "off": Vector3(0.0, 2.0, 14.0),   "r": 42.0, "snd": "death"},
]

var mode := Mode.NONE
var running := false
var t := 0.0

var _level: Node
var _player: Node
var _boss: Node
var _play_cam: Camera3D
var _hud: CanvasLayer
var _arena: Dictionary = {}
var _shot_cam: Camera3D
var _sub_layer: CanvasLayer
var _sub_panel: PanelContainer
var _sub_speaker: Label
var _sub_text: Label
var _fade_rect: ColorRect

var _fx_root: Node3D
var _retro_plumes: Node3D
var _scorch_groove: MeshInstance3D
var _thrown_sword_rig: Node3D
var _sword_qi: MeshInstance3D
var _ship_flash_light: OmniLight3D
var _spark_cd := 0.0
var _alarm_cd := 0.0
var _boss_boom_idx := 0
var _ship_boom_idx := 0
var _ship_hidden := false
var _mothership_blown := false
var _saved_weapon_scale := Vector3.ONE
var _saved_weapon_parent: Node = null
var _weapon_thrown := false
var _ship_bursts: Array = []
var _saved_lower_y := 0.0
var _saved_head_mats: Array = []


func _ensure_nodes() -> void:
	if _shot_cam == null or not is_instance_valid(_shot_cam):
		_shot_cam = Camera3D.new()
		_shot_cam.name = "HangarCGCamera"
		_shot_cam.far = 1400.0
		_shot_cam.near = 0.08
		_shot_cam.set_cull_mask_value(2, false)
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
		sb.bg_color = Color(0.025, 0.035, 0.055, 0.82)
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
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 6)
		_sub_panel.add_child(vb)
		_sub_speaker = Style.label("", 15, Color(0.96, 0.68, 0.28))
		vb.add_child(_sub_speaker)
		_sub_text = Style.label("", 22, Color(0.95, 0.97, 1.0))
		_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(_sub_text)


func _build_cg_props() -> void:
	# 1. 反推减速喷口向前喷射尾焰（紧贴背包双喷口、细长聚焦青白火焰）
	_retro_plumes = Node3D.new()
	_retro_plumes.visible = false
	_fx_root.add_child(_retro_plumes)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.55, 0.92, 1.0, 0.78)
	pmat.emission_enabled = true
	pmat.emission = Color(0.32, 0.85, 1.0)
	pmat.emission_energy_multiplier = 4.5
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for sx: float in [-0.36, 0.36]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.02 * U
		cone.bottom_radius = 0.14 * U
		cone.height = 1.65 * U
		cone.radial_segments = 16
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = pmat
		mi.position = Vector3(sx, 1.38, -1.05) * U
		mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_retro_plumes.add_child(mi)

	# 2. 插剑滑行地面炽热熔融灼痕（高亮度橙红长条沟槽）
	var sm := BoxMesh.new()
	sm.size = Vector3(0.22, 0.05, 6.2) * U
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

	# 3. 旋转飞出的真实光剑容器（运行时克隆主角真实 weapon_root 放进来）
	_thrown_sword_rig = Node3D.new()
	_thrown_sword_rig.visible = false
	_fx_root.add_child(_thrown_sword_rig)
	var tl := OmniLight3D.new()
	tl.light_color = Color(0.38, 0.88, 1.0)
	tl.light_energy = 18.0
	tl.omni_range = 42.0 * U
	_thrown_sword_rig.add_child(tl)

	# 4. 锐利弯曲的巨型月牙剑气波（宽 42m，紧随旋转巨剑斩向 145m 逃生飞船）
	var qi_mat := StandardMaterial3D.new()
	qi_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qi_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qi_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qi_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	qi_mat.albedo_color = Color(0.36, 0.88, 1.0, 0.82)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 32
	var r_out := 22.0 * U
	var r_in := 17.5 * U
	for i in segs:
		var f0 := float(i) / float(segs)
		var f1 := float(i + 1) / float(segs)
		var a0 := lerpf(-0.95, 0.95, f0)
		var a1 := lerpf(-0.95, 0.95, f1)
		var w0 := sin(PI * f0)
		var w1 := sin(PI * f1)
		var ro0 := r_out
		var ri0 := lerpf(r_out, r_in, w0)
		var ro1 := r_out
		var ri1 := lerpf(r_out, r_in, w1)
		var o0 := Vector3(sin(a0) * ro0, 0.0, -cos(a0) * ro0 + r_out * 0.72)
		var o1 := Vector3(sin(a1) * ro1, 0.0, -cos(a1) * ro1 + r_out * 0.72)
		var i0 := Vector3(sin(a0) * ri0, 0.0, -cos(a0) * ri0 + r_out * 0.72)
		var i1 := Vector3(sin(a1) * ri1, 0.0, -cos(a1) * ri1 + r_out * 0.72)
		st.add_vertex(i0); st.add_vertex(o0); st.add_vertex(o1)
		st.add_vertex(i0); st.add_vertex(o1); st.add_vertex(i1)
	st.generate_normals()
	_sword_qi = MeshInstance3D.new()
	_sword_qi.mesh = st.commit()
	_sword_qi.material_override = qi_mat
	_sword_qi.visible = false
	_fx_root.add_child(_sword_qi)

	# 5. 大船爆炸闪光点光源
	_ship_flash_light = OmniLight3D.new()
	_ship_flash_light.light_color = Color(1.0, 0.56, 0.18)
	_ship_flash_light.light_energy = 0.0
	_ship_flash_light.omni_range = 180.0 * U
	_fx_root.add_child(_ship_flash_light)


func reset() -> void:
	mode = Mode.NONE
	running = false
	t = 0.0
	_boss_boom_idx = 0
	_ship_boom_idx = 0
	_ship_hidden = false
	_mothership_blown = false
	_clear_ship_bursts()
	_restore_player_rig()
	if _retro_plumes != null:
		_retro_plumes.visible = false
	if _scorch_groove != null:
		_scorch_groove.visible = false
	if _thrown_sword_rig != null:
		_thrown_sword_rig.visible = false
	if _sword_qi != null:
		_sword_qi.visible = false
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = 0.0
	if _sub_panel != null:
		_sub_panel.visible = false
	if _fade_rect != null:
		_fade_rect.color = Color(1.0, 0.95, 0.88, 0.0)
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
	_prepare_third_person_rig(Vector3(0.0, 26.0, 115.0) * U)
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
	_clear_ship_bursts()
	_weapon_thrown = false
	_alarm_cd = 0.0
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
	_prepare_third_person_rig(Vector3(0.0, 0.0, 12.0) * U)
	_shot_cam.make_current()
	_step_finale(0.001)


## 确保第三人称 CG 中主角全身可见、无重复头发且头发紧贴头部。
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
	if prig.weapon_root != null:
		_saved_weapon_scale = prig.weapon_root.scale
		if _saved_weapon_parent == null:
			_saved_weapon_parent = prig.weapon_root.get_parent()
		prig.weapon_root.visible = true
	if prig.get("lower_body") != null:
		_saved_lower_y = prig.lower_body.position.y
	# 清理烘焙可能残留的多余 Hair 节点，确保仅保留一个且立刻重置到头部位置
	_dedupe_and_snap_hair(prig)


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
	if prig.weapon_root != null:
		if _weapon_thrown and _saved_weapon_parent != null and is_instance_valid(_saved_weapon_parent):
			if prig.weapon_root.get_parent() != _saved_weapon_parent:
				prig.weapon_root.reparent(_saved_weapon_parent, false)
		_weapon_thrown = false
		prig.weapon_root.visible = true
		prig.weapon_root.scale = _saved_weapon_scale
	if prig.get("lower_body") != null:
		prig.lower_body.position.y = _saved_lower_y
	for entry in _saved_head_mats:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"])
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"])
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
## 镜头 1 (0.0..1.5s): 外太空高速俯冲切入船坞（115m -> 22.5m，真实高初速）
## 镜头 2 (1.5..3.8s): 剑尖猛插钢甲板 + 四足下蹲冲击刹停姿态 + 背包反推喷口向前猛喷 + 灼痕火星
## 镜头 3 (3.8..5.4s): 拔剑起身过肩广角揭示 162m 巨型船坞、1.5x Boss、若隐若现能量屏障与 145m 逃生飞船
func _step_intro(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	if prig == null:
		_finish_intro()
		return

	prig.set_first_person_view(false)
	if prig.has_method("set_body_hidden"):
		prig.set_body_hidden(false)

	if t < 1.5:
		var u := clampf(t / 1.5, 0.0, 1.0)
		# 高初速俯冲（115m -> 22.5m，紧贴跟拍清楚展现机甲全身高速飞入船坞）
		var e := 1.0 - pow(1.0 - u, 1.85)
		var p_from := Vector3(0.0, 22.0, 115.0) * U
		var p_land := Vector3(0.0, 0.0, 22.5) * U
		prig.global_position = p_from.lerp(p_land, e)
		prig.heading = 0.0
		prig.rotation.y = 0.0
		prig.move_command = Vector3(0.0, 0.0, -1.0)
		prig.dash_time = 0.35
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)
		_retro_plumes.visible = false
		_scorch_groove.visible = false
		_shot_cam.fov = 62.0
		var cam_p: Vector3 = prig.global_position + Vector3(lerpf(-4.2, -3.2, u), lerpf(1.6, 1.2, u), lerpf(-4.8, -3.6, u)) * U
		_shot_cam.look_at_from_position(cam_p, prig.global_position + Vector3(0.0, 1.05, 0.0) * U, Vector3.UP)

	elif t < 3.8:
		var u2 := clampf((t - 1.5) / 2.3, 0.0, 1.0)
		# 急减速曲线：前段高速冲滑，后段骤停（22.5m -> 16.5m）
		var e2 := 1.0 - pow(1.0 - u2, 3.6)
		var p_start := Vector3(0.0, 0.0, 22.5) * U
		var p_stop := Vector3(0.0, 0.0, 16.5) * U
		prig.global_position = p_start.lerp(p_stop, e2)
		prig.heading = 0.0
		prig.rotation.y = 0.0

		# 触发 Vesper 真实向后冲刺反推（喷口向前 -Z 猛喷减速）
		prig.move_command = Vector3(0.0, 0.0, 1.0)
		prig.dash_time = 0.28 * (1.0 - u2)
		prig._update_thrusters(dt)
		if prig.get("hair") != null:
			prig.hair.update(dt, prig)

		# 压低底盘做冲击缓冲下蹲 + 真实巨剑斜插入甲板 + 双手实握剑柄
		if prig.get("lower_body") != null:
			var crouch := sin(PI * clampf(u2 * 1.05, 0.0, 1.0)) * 0.28
			prig.lower_body.position.y = _saved_lower_y - crouch
		if prig.weapon_root != null:
			prig.weapon_root.visible = true
			prig.weapon_root.position = Vector3(0.24, 0.34, -0.44)
			prig.weapon_root.rotation = Vector3(-2.55, 0.0, 0.14)
			if prig.has_method("_update_arms"):
				prig._update_arms({})

		# 向前喷射的强力反推尾焰
		_retro_plumes.visible = u2 < 0.86
		_retro_plumes.global_position = prig.global_position
		_retro_plumes.scale = Vector3.ONE * lerpf(1.35, 0.25, u2)

		# 剑尖在甲板上犁出的炽热灼痕 + 密集火星
		_scorch_groove.visible = true
		var slide_len: float = maxf(0.15, (22.5 - float(prig.global_position.z) / U))
		_scorch_groove.scale = Vector3(1.0, 1.0, slide_len / 6.2)
		_scorch_groove.global_position = Vector3(0.32, 0.04, 22.5 - slide_len * 0.5) * U

		_spark_cd -= dt
		if _spark_cd <= 0.0 and u2 < 0.85:
			_spark_cd = 0.045
			var sp_pos: Vector3 = prig.global_position + Vector3(0.32, 0.10, -0.75) * U
			if Fx != null:
				Fx.spark(sp_pos, Vector3(0.25, 0.85, 0.5).normalized(), 1.8)
			if u2 < 0.08:
				Snd.play_at("clang", sp_pos, {"gain": 1.45, "prio": 4})
				if Fx != null:
					Fx.shake(0.75)

		_shot_cam.fov = 50.0
		var cam_side: Vector3 = prig.global_position + Vector3(3.4, 1.15, -2.6) * U
		_shot_cam.look_at_from_position(cam_side, prig.global_position + Vector3(0.0, 0.95, -0.3) * U, Vector3.UP)

	else:
		var u3 := clampf((t - 3.8) / 1.6, 0.0, 1.0)
		_retro_plumes.visible = false
		prig.global_position = Vector3(0.0, 0.0, 16.5) * U
		if prig.get("lower_body") != null:
			prig.lower_body.position.y = lerpf(prig.lower_body.position.y, _saved_lower_y, clampf(dt * 8.0, 0.0, 1.0))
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


# ================================================================== FINALE CG (32.5s，从容紧张的慢节奏)
## 镜头 1 (0.0..3.8s): Boss 实体连环引爆解体（无巨型白球）+ 能量屏障瓦解
## 镜头 2 (3.8..8.2s): 主角后撤蓄力特写 —— 真实头部灯光变暗，真实 weapon_root 剑刃变长变粗
## 镜头 3 (8.2..12.8s): 隐藏手中剑，扔出真实旋转巨剑 + 42m 弯曲月牙剑气划破百米深渊
## 镜头 4 (12.8..20.8s): 145m 逃生飞船从撞击点逐段缓慢扩散爆炸、船体倾斜解体
## 镜头 5 (20.8..32.5s): 警报骤停 + Nova0 终章对话 + 整艘自由号白光引爆
func _step_finale(dt: float) -> void:
	var prig = _player.rig if _player != null else null
	var ship_pos := Vector3(0.0, 18.0, -128.0) * U
	_update_finale_dialogue(dt)
	_step_ship_bursts(dt)
	if _ship_flash_light != null:
		_ship_flash_light.light_energy = maxf(0.0, _ship_flash_light.light_energy - dt * 28.0)

	if t < 3.8:
		# 镜头 1: Boss 实体连环引爆解体 + 能量屏障溶解
		var u := clampf(t / 3.8, 0.0, 1.0)
		var bcore = _boss.get("boss") if _boss != null else null
		if bcore != null:
			var boss_burst_times := [0.2, 0.85, 1.45, 2.05, 2.65]
			var boss_offs := [Vector3(1.6, 0.8, 1.2), Vector3(-1.8, -0.5, 0.9), Vector3(0.4, 1.5, -1.4), Vector3(-0.9, 0.2, 1.6), Vector3.ZERO]
			while _boss_boom_idx < boss_burst_times.size() and t >= float(boss_burst_times[_boss_boom_idx]):
				bcore.spawn_burst(bcore.body_center + boss_offs[_boss_boom_idx], 2.4 + float(_boss_boom_idx) * 0.35, 2.4)
				Snd.play_at("slam", bcore.to_global(bcore.body_center), {"gain": 1.35, "prio": 4})
				_boss_boom_idx += 1
			if t >= 2.75:
				bcore.visible = false
		var bar_mat := _get_barrier_mat()
		if bar_mat != null:
			bar_mat.set_shader_parameter("dissolve", smoothstep(0.30, 0.98, u))
		if u > 0.96:
			var bar_n := _get_barrier_node()
			if bar_n != null:
				bar_n.visible = false
		_shot_cam.fov = 60.0
		var cam_p := Vector3(14.5, 6.2, 20.0) * U
		_shot_cam.look_at_from_position(cam_p, Vector3(0.0, 10.0, -8.0) * U, Vector3.UP)

	elif t < 8.2:
		# 镜头 2: 主角后撤蓄力特写 —— 真实头灯变暗，真实手中剑变长变粗
		var u2 := clampf((t - 3.8) / 4.4, 0.0, 1.0)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.has_method("set_body_hidden"):
				prig.set_body_hidden(false)
			var z_m := lerpf(11.5, 16.8, smoothstep(0.0, 0.38, u2))
			prig.global_position = Vector3(0.0, 0.0, z_m) * U
			prig.heading = 0.0
			prig.rotation.y = 0.0
			if prig.get("hair") != null:
				prig.hair.update(dt, prig)
			_dim_head_lights(smoothstep(0.15, 0.85, u2))
			if prig.weapon_root != null:
				prig.weapon_root.visible = true
				var grow := smoothstep(0.12, 0.95, u2)
				prig.weapon_root.scale = Vector3(
					_saved_weapon_scale.x * lerpf(1.0, 2.4, grow),
					_saved_weapon_scale.y * lerpf(1.0, 2.75, grow),
					_saved_weapon_scale.z * lerpf(1.0, 2.4, grow))
				prig.weapon_root.position = Vector3(0.32, 0.56, -0.44)
				prig.weapon_root.rotation = Vector3(-0.32, 0.14, -0.16)
				if prig.has_method("_update_arms"):
					prig._update_arms({})
		_shot_cam.fov = lerpf(46.0, 38.0, u2)
		var p_at: Vector3 = prig.global_position if prig != null else Vector3(0, 0, 16.8 * U)
		var cam_c: Vector3 = p_at + Vector3(2.4, 1.55, -2.9) * U
		_shot_cam.look_at_from_position(cam_c, p_at + Vector3(0.22, 1.15, -0.25) * U, Vector3.UP)

	elif t < 12.8:
		# 镜头 3: 直接将主角真实巨剑脱手挂载到飞行节点旋转飞向 145m 逃生飞船（手部真正空手，零重复实例）
		var u3 := clampf((t - 8.2) / 4.6, 0.0, 1.0)
		if prig != null:
			prig.set_first_person_view(false)
			if prig.weapon_root != null and not _weapon_thrown:
				_weapon_thrown = true
				prig.weapon_root.reparent(_thrown_sword_rig, false)
				prig.weapon_root.position = Vector3.ZERO
				prig.weapon_root.rotation = Vector3.ZERO
				prig.weapon_root.visible = true
				Snd.play_at("swing_heavy", prig.global_position, {"gain": 1.6, "prio": 4})
				Snd.play_at("qi", prig.global_position, {"gain": 1.5, "prio": 4})
		var start_p := Vector3(0.0, 2.4, 15.0) * U
		var target_p := ship_pos + Vector3(20.0, 4.0, 24.0) * U
		var cur_p := start_p.lerp(target_p, pow(u3, 1.15))
		_thrown_sword_rig.visible = true
		_thrown_sword_rig.global_position = cur_p
		_thrown_sword_rig.scale = Vector3.ONE * lerpf(1.25, 2.6, u3)
		# 真实沿投掷轴高速翻滚旋转（20 rad/s）
		_thrown_sword_rig.rotation = Vector3(t * 20.0, 0.0, 0.24)
		_sword_qi.visible = true
		_sword_qi.global_position = cur_p + Vector3(0.0, 0.0, -2.2) * U
		var qi_s := lerpf(0.35, 1.75, u3)
		_sword_qi.scale = Vector3(qi_s, qi_s * 0.72, qi_s)

		_shot_cam.fov = 58.0
		if u3 < 0.30:
			# 投出瞬间过肩特写（清楚看到主角空手脱剑 + 巨剑旋转飞出）
			_shot_cam.look_at_from_position(Vector3(-3.8, 2.6, 19.8) * U, cur_p, Vector3.UP)
		else:
			# 贴近侧方高速跟拍旋转巨剑与月牙剑气划破百米深渊
			_shot_cam.look_at_from_position(cur_p + Vector3(11.0, 4.5, 11.5) * U, cur_p + Vector3(0.0, 0.0, -4.0) * U, Vector3.UP)

	elif t < 20.8:
		# 镜头 4: 145m 逃生飞船缓慢扩散式连环爆炸解体（历时 8 秒）
		_thrown_sword_rig.visible = false
		_sword_qi.visible = false
		var ship_n := _get_ship_node()
		while _ship_boom_idx < SHIP_BOOM_STAGES.size() and t >= float(SHIP_BOOM_STAGES[_ship_boom_idx]["t"]):
			var stg: Dictionary = SHIP_BOOM_STAGES[_ship_boom_idx]
			var bpos := ship_pos + (stg["off"] as Vector3) * U
			var brad: float = float(stg["r"])
			_spawn_ship_burst(bpos, brad)
			Snd.play_at(String(stg["snd"]), bpos, {"gain": 1.8, "prio": 4})
			if _ship_flash_light != null:
				_ship_flash_light.global_position = bpos
				_ship_flash_light.light_energy = 48.0
			if Fx != null:
				Fx.shake(1.1 + float(_ship_boom_idx) * 0.15)
			_ship_boom_idx += 1

		# 船体在中弹后缓慢倾斜解体，主核引爆后彻底湮灭
		if ship_n != null and is_instance_valid(ship_n):
			if t >= 18.6 and not _ship_hidden:
				_ship_hidden = true
				ship_n.visible = false
				var cl := _get_clamps_node()
				if cl != null:
					cl.visible = false
			elif not _ship_hidden:
				var tilt := smoothstep(13.2, 18.5, t)
				ship_n.rotation = Vector3(0.04 + tilt * 0.22, 0.08, -tilt * 0.26)
				ship_n.position = ship_pos + Vector3(0.0, -tilt * 10.0 * U, 0.0)

		_shot_cam.fov = 58.0
		var shake := Vector3(sin(t * 37.0), cos(t * 43.0), 0.0) * (maxf(0.0, 1.0 - (t - 12.8) * 0.12) * 0.55 * U)
		_shot_cam.look_at_from_position(Vector3(28.0, 22.0, -18.0) * U + shake, ship_pos, Vector3.UP)

	else:
		# 镜头 5: 静谧的 Nova0 终章对话 + 整艘自由号白光引爆
		var u5 := clampf((t - 20.8) / (FINALE_DUR - 20.8), 0.0, 1.0)
		_shot_cam.fov = 52.0
		var p_at2: Vector3 = prig.global_position if prig != null else Vector3(0, 0, 16.8 * U)
		var orbit_cam: Vector3 = p_at2 + Vector3(lerpf(-5.2, 4.8, u5), 2.3, -4.6) * U
		_shot_cam.look_at_from_position(orbit_cam, p_at2 + Vector3(0.0, 1.4, 2.0) * U, Vector3.UP)
		if t >= FINALE_DUR - 1.8:
			var wf := smoothstep(FINALE_DUR - 1.8, FINALE_DUR, t)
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


func _spawn_real_thrown_sword(src_weapon: Node3D) -> void:
	for c in _thrown_sword_rig.get_children():
		if not (c is OmniLight3D):
			c.queue_free()
	var dup := src_weapon.duplicate() as Node3D
	if dup != null:
		dup.position = Vector3.ZERO
		dup.rotation = Vector3.ZERO
		dup.scale = Vector3.ONE * 3.8
		dup.visible = true
		_thrown_sword_rig.add_child(dup)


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
		"rad": radius_m * U * 0.55,
		"age": 0.0,
		"life": 3.4,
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

func _update_finale_dialogue(dt: float) -> void:
	var shown := false
	for item in FINALE_DIALOGUE:
		var t0 := float(item["t"])
		var d := float(item["dur"])
		if t >= t0 and t < t0 + d:
			_sub_speaker.text = String(item["speaker"])
			_sub_text.text = String(item["text"])
			_sub_panel.visible = true
			shown = true
			if bool(item.get("alarm", false)):
				_alarm_cd -= dt
				if _alarm_cd <= 0.0:
					_alarm_cd = 0.52
					Snd.play_at("gaze_alert", Vector3.ZERO, {"gain": 1.0, "prio": 4})
			break
	if not shown and _sub_panel != null:
		_sub_panel.visible = false


func _dim_head_lights(amount: float) -> void:
	if _player == null or _player.rig == null:
		return
	var prig = _player.rig
	if _saved_head_mats.is_empty():
		var dot = prig.get("head_green_dot")
		if dot is MeshInstance3D and (dot as MeshInstance3D).material_override is StandardMaterial3D:
			var m := (dot as MeshInstance3D).material_override as StandardMaterial3D
			_saved_head_mats.append({"obj": m, "base": m.emission_energy_multiplier})
		if prig.get("head") is Node:
			_collect_head_emitters(prig.head, _saved_head_mats)
	for entry in _saved_head_mats:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"]) * lerpf(1.0, 0.08, amount)
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"]) * lerpf(1.0, 0.08, amount)


func _collect_head_emitters(n: Node, out: Array) -> void:
	if n is Light3D:
		out.append({"obj": n, "base": (n as Light3D).light_energy})
	elif n is MeshInstance3D:
		var mat := (n as MeshInstance3D).material_override
		if mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled:
			out.append({"obj": mat, "base": (mat as StandardMaterial3D).emission_energy_multiplier})
	for c in n.get_children():
		_collect_head_emitters(c, out)


func _get_barrier_node() -> Node3D:
	var b: Dictionary = _arena.get("barrier", {})
	if b.get("node") is Node3D and is_instance_valid(b["node"]):
		return b["node"]
	if _level != null and _level.get("arena_node") != null:
		return _level.get("arena_node").find_child("EnergyBarrierRig", true, false)
	return null


func _get_barrier_mat() -> ShaderMaterial:
	var b: Dictionary = _arena.get("barrier", {})
	if b.get("mat") is ShaderMaterial:
		return b["mat"]
	var bn := _get_barrier_node()
	if bn != null:
		for c in bn.get_children():
			if c is MeshInstance3D and c.material_override is ShaderMaterial:
				return c.material_override
	return null


func _get_ship_node() -> Node3D:
	var es: Dictionary = _arena.get("escape_ship", {})
	if es.get("node") is Node3D and is_instance_valid(es["node"]):
		return es["node"]
	if _level != null and _level.get("arena_node") != null:
		return _level.get("arena_node").find_child("EscapeShipRig", true, false)
	return null


func _get_clamps_node() -> Node3D:
	var es: Dictionary = _arena.get("escape_ship", {})
	if es.get("clamps") is Node3D and is_instance_valid(es["clamps"]):
		return es["clamps"]
	if _level != null and _level.get("arena_node") != null:
		return _level.get("arena_node").find_child("ShipClampsRig", true, false)
	return null
