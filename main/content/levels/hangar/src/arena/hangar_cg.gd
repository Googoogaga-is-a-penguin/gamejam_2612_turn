extends Node
## 三号船坞完整过场演出（Intro 太空入场刹车 + Victory 蓄力扔剑炸飞船 + Nova0 终章对话）。
##
## 通过独立电影镜头（Camera3D）实现快节奏分镜与特写，无缝衔接第一人称战斗。

const Style := preload("res://ui/turn_style.gd")
const Geo := preload("res://hangar/src/arena/hangar_geo.gd")
const U := 1.0 / 0.547

enum Mode { NONE, INTRO, FINALE }

const INTRO_DUR := 4.4
const FINALE_DUR := 22.8

const FINALE_DIALOGUE := [
	{"t": 5.0, "dur": 1.6, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "飞船怎么还没启动？！"},
	{"t": 6.6, "dur": 1.5, "speaker": "AETHEL 董事局 · 逃生舰桥", "text": "来不及了——！"},
	{"t": 10.6, "dur": 2.3, "speaker": "自由号 · 舰载警报", "text": "警报：反应堆临界，飞船即将爆炸。", "alarm": true},
	{"t": 12.9, "dur": 1.4, "speaker": "系统广播", "text": "（警报骤停）"},
	{"t": 14.3, "dur": 2.2, "speaker": "电子音", "text": "其实我不想你来的。"},
	{"t": 16.5, "dur": 1.6, "speaker": "Sivi", "text": "你是谁？"},
	{"t": 18.1, "dur": 2.2, "speaker": "Nova0", "text": "我是 Nova0，也许你在实验室里看到过。"},
	{"t": 20.3, "dur": 1.1, "speaker": "Sivi", "text": "你会死吗？"},
	{"t": 21.4, "dur": 2.0, "speaker": "Nova0", "text": "会，但和你一起。"},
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
var _charge_blade: MeshInstance3D
var _thrown_sword: Node3D
var _sword_qi: MeshInstance3D
var _spark_cd := 0.0
var _alarm_cd := 0.0
var _ship_blown := false
var _mothership_blown := false
var _head_lights_dimmed := false
var _saved_head_energies: Array = []


func _ensure_nodes() -> void:
	if _shot_cam == null or not is_instance_valid(_shot_cam):
		_shot_cam = Camera3D.new()
		_shot_cam.name = "HangarCGCamera"
		_shot_cam.far = 900.0
		_shot_cam.near = 0.08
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
	# 1. 蓄力变长变粗的能量剑刃包络（套在主角刀身上）
	var cb_mat := StandardMaterial3D.new()
	cb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cb_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cb_mat.albedo_color = Color(0.42, 0.88, 1.0, 0.92)
	cb_mat.emission_enabled = true
	cb_mat.emission = Color(0.55, 0.94, 1.0)
	cb_mat.emission_energy_multiplier = 4.5
	var cb_mesh := BoxMesh.new()
	cb_mesh.size = Vector3(0.24 * U, 0.14 * U, 4.4 * U)
	_charge_blade = MeshInstance3D.new()
	_charge_blade.mesh = cb_mesh
	_charge_blade.material_override = cb_mat
	_charge_blade.visible = false
	_fx_root.add_child(_charge_blade)

	# 2. 旋转飞向逃生飞船的巨型过载光剑
	_thrown_sword = Node3D.new()
	_thrown_sword.visible = false
	_fx_root.add_child(_thrown_sword)
	var blade_m := BoxMesh.new()
	blade_m.size = Vector3(0.45 * U, 0.18 * U, 9.5 * U)
	var blade_mi := MeshInstance3D.new()
	blade_mi.mesh = blade_m
	blade_mi.material_override = cb_mat
	_thrown_sword.add_child(blade_mi)
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.albedo_color = Color(0.92, 0.98, 1.0)
	var core_mi := MeshInstance3D.new()
	var core_m := BoxMesh.new()
	core_m.size = Vector3(0.20 * U, 0.10 * U, 9.2 * U)
	core_mi.mesh = core_m
	core_mi.material_override = core_mat
	_thrown_sword.add_child(core_mi)
	var tl := OmniLight3D.new()
	tl.light_color = Color(0.35, 0.85, 1.0)
	tl.light_energy = 16.0
	tl.omni_range = 32.0 * U
	_thrown_sword.add_child(tl)

	# 3. 巨型月牙剑气波（宽 32m × 高 7m，撕裂百米深渊直斩逃生飞船）
	var qi_mat := StandardMaterial3D.new()
	qi_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qi_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qi_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qi_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	qi_mat.albedo_color = Color(0.32, 0.86, 1.0, 0.88)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 28
	var r_out := 18.0 * U
	var r_in := 12.0 * U
	for i in segs:
		var a0 := lerpf(-1.05, 1.05, float(i) / float(segs))
		var a1 := lerpf(-1.05, 1.05, float(i + 1) / float(segs))
		var o0 := Vector3(sin(a0) * r_out, 0.0, -cos(a0) * r_out + r_out * 0.65)
		var o1 := Vector3(sin(a1) * r_out, 0.0, -cos(a1) * r_out + r_out * 0.65)
		var i0 := Vector3(sin(a0) * r_in, 0.0, -cos(a0) * r_in + r_out * 0.65)
		var i1 := Vector3(sin(a1) * r_in, 0.0, -cos(a1) * r_in + r_out * 0.65)
		st.add_vertex(i0); st.add_vertex(o0); st.add_vertex(o1)
		st.add_vertex(i0); st.add_vertex(o1); st.add_vertex(i1)
		# 加厚立面让侧视同样极具冲击力
		var h := Vector3(0.0, 2.8 * U, 0.0)
		st.add_vertex(o0 - h); st.add_vertex(o0 + h); st.add_vertex(o1 + h)
		st.add_vertex(o0 - h); st.add_vertex(o1 + h); st.add_vertex(o1 - h)
	st.generate_normals()
	_sword_qi = MeshInstance3D.new()
	_sword_qi.mesh = st.commit()
	_sword_qi.material_override = qi_mat
	_sword_qi.visible = false
	_fx_root.add_child(_sword_qi)


func reset() -> void:
	mode = Mode.NONE
	running = false
	if _boss != null and is_instance_valid(_boss) and _boss.get("boss") != null:
		_boss.get("boss").visible = true
		if _boss.get("boss").get("rig") != null:
			_boss.get("boss").rig.visible = true
	t = 0.0
	_ship_blown = false
	_mothership_blown = false
	_restore_head_lights()
	if _charge_blade != null:
		_charge_blade.visible = false
	if _thrown_sword != null:
		_thrown_sword.visible = false
	if _sword_qi != null:
		_sword_qi.visible = false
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
	if _player != null and _player.rig != null:
		_player.rig.set_first_person_view(false)
		_player.rig.move_command = Vector3.ZERO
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
	_ship_blown = false
	_mothership_blown = false
	_alarm_cd = 0.0
	if is_instance_valid(_hud):
		_hud.visible = false
	if _player != null and _player.rig != null:
		_player.rig.set_first_person_view(false)
		_player.rig.move_command = Vector3.ZERO
	_shot_cam.make_current()
	_step_finale(0.001)


func step(dt: float) -> bool:
	if not running:
		return false
	t += dt
	if mode == Mode.INTRO:
		_step_intro(dt)
	elif mode == Mode.FINALE:
		_step_finale(dt)
	return running


# ================================================================== INTRO CG
## 镜头 1 (0.0..1.4s): 广角 —— 主角从外太空高速掠入三号船坞平台
## 镜头 2 (1.4..3.0s): 低机位跟拍特写 —— 插剑入地滑行刹车，火花四溅
## 镜头 3 (3.0..4.4s): 过肩仰拍揭示 —— 前方 1.5x Leviathan + 能量屏障 + 100m 逃生飞船
func _step_intro(dt: float) -> void:
	var prig: Node3D = _player.rig if _player != null else null
	if prig == null:
		_finish_intro()
		return

	if t < 1.4:
		var u := clampf(t / 1.4, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - u, 2.2)
		var p_from := Vector3(0.0, 12.5, 50.0) * U
		var p_land := Vector3(0.0, 0.0, 22.8) * U
		prig.global_position = p_from.lerp(p_land, e)
		prig.heading = 0.0
		_shot_cam.fov = 66.0
		_shot_cam.look_at_from_position(Vector3(-9.5, 4.2, 16.5) * U,
			prig.global_position + Vector3(0.0, 1.4, 0.0) * U, Vector3.UP)
	elif t < 3.0:
		var u2 := clampf((t - 1.4) / 1.6, 0.0, 1.0)
		var e2 := 1.0 - pow(1.0 - u2, 2.6)
		var p_start := Vector3(0.0, 0.0, 22.8) * U
		var p_stop := Vector3(0.0, 0.0, 18.2) * U
		prig.global_position = p_start.lerp(p_stop, e2)
		prig.heading = 0.0
		# 插剑刹车低机位特写 + 火花与金属摩擦音
		_spark_cd -= dt
		if _spark_cd <= 0.0 and u2 < 0.88:
			_spark_cd = 0.06
			var sp_pos := prig.global_position + Vector3(0.45, 0.15, -0.8) * U
			if Fx != null:
				Fx.spark(sp_pos, Vector3(0.2, 0.9, 0.4).normalized(), 1.5)
			if u2 < 0.12:
				Snd.play_at("clang", sp_pos, {"gain": 1.35, "prio": 4})
				if Fx != null:
					Fx.shake(0.6)
		_shot_cam.fov = 52.0
		var cam_p := prig.global_position + Vector3(2.8, 0.95, -2.4) * U
		_shot_cam.look_at_from_position(cam_p, prig.global_position + Vector3(0.0, 0.75, 0.0) * U, Vector3.UP)
	else:
		var u3 := clampf((t - 3.0) / 1.4, 0.0, 1.0)
		prig.global_position = Vector3(0.0, 0.0, 18.2) * U
		prig.heading = 0.0
		_shot_cam.fov = lerpf(58.0, 74.0, u3)
		var cam_from := Vector3(-3.6, 2.2, 21.8) * U
		var cam_to := Vector3(0.0, 2.3, 18.8) * U
		_shot_cam.look_at_from_position(cam_from.lerp(cam_to, smoothstep(0.0, 1.0, u3)),
			Vector3(0.0, 9.0, -18.0) * U, Vector3.UP)

	if t >= INTRO_DUR:
		_finish_intro()


func _finish_intro() -> void:
	running = false
	mode = Mode.NONE
	if _player != null and _player.rig != null:
		_player.rig.global_position = Vector3(0.0, 0.0, 18.2) * U
		_player.rig.set_first_person_view(true)
	if is_instance_valid(_play_cam):
		_play_cam.make_current()
	if is_instance_valid(_hud):
		_hud.visible = true
	if _level != null and _level.has_method("on_intro_cg_finished"):
		_level.call("on_intro_cg_finished")


# ================================================================== FINALE CG
## 镜头 1 (0.0..2.4s): Boss 爆炸 + 波动能量屏障瓦解
## 镜头 2 (2.4..4.8s): 主角后撤蓄力特写 —— 头部灯光变暗，剑刃肉眼可见变长变粗
## 镜头 3 (4.8..7.2s): 过肩高速甩镜 —— 旋转投掷过载光剑 + 32m 巨型剑气撕裂深渊
## 镜头 4 (7.2..10.4s): 100m 逃生飞船被斩爆，连环火球解体
## 镜头 5 (10.4..22.8s): 警报骤停 + Nova0 最终对话 + 整艘自由号白光引爆
func _step_finale(dt: float) -> void:
	var prig: Node3D = _player.rig if _player != null else null
	var ship_pos := Vector3(0.0, 14.0, -118.0) * U

	# 字幕与警报调度
	_update_finale_dialogue(dt)

	if t < 2.4:
		# 镜头 1: Boss 爆炸 + 能量屏障溶解
		var u := clampf(t / 2.4, 0.0, 1.0)
		var bar_mat = _get_barrier_mat()
		if bar_mat != null:
			bar_mat.set_shader_parameter("dissolve", smoothstep(0.25, 1.0, u))
		if u > 0.96:
			var bar_n = _get_barrier_node()
			if bar_n != null:
				bar_n.visible = false
		_shot_cam.fov = 62.0
		var cam_p := Vector3(12.0, 5.5, 19.0) * U
		_shot_cam.look_at_from_position(cam_p, Vector3(0.0, 9.0, -6.0) * U, Vector3.UP)

	elif t < 4.8:
		# 镜头 2: 主角后撤蓄力特写，头部灯光变暗，剑刃变长变粗
		var u2 := clampf((t - 2.4) / 2.4, 0.0, 1.0)
		if prig != null:
			prig.global_position = Vector3(0.0, 0.0, lerpf(10.0, 16.5, smoothstep(0.0, 0.45, u2))) * U
			prig.heading = 0.0
			_dim_head_lights(smoothstep(0.15, 0.85, u2))
			_charge_blade.visible = true
			var grow := smoothstep(0.10, 0.95, u2)
			_charge_blade.global_position = prig.global_position + Vector3(0.65, 1.55, -1.8 - grow * 1.4) * U
			_charge_blade.scale = Vector3(lerpf(0.8, 2.3, grow), lerpf(0.8, 2.2, grow), lerpf(0.55, 2.4, grow))
			_charge_blade.rotation = Vector3(0.12, 0.0, sin(t * 28.0) * 0.04)
		if _boss != null and is_instance_valid(_boss) and _boss.get("boss") != null:
			_boss.get("boss").visible = false
		_shot_cam.fov = lerpf(46.0, 36.0, u2)
		var p_at := prig.global_position if prig != null else Vector3(0, 0, 16.5 * U)
		var cam_c := p_at + Vector3(3.2, 2.0, -3.6) * U
		_shot_cam.look_at_from_position(cam_c, p_at + Vector3(0.20, 1.55, -0.6) * U, Vector3.UP)

	elif t < 7.2:
		# 镜头 3: 旋转投掷光剑 + 巨型剑气飞向 100m 逃生飞船
		var u3 := clampf((t - 4.8) / 2.4, 0.0, 1.0)
		_charge_blade.visible = false
		var start_p := Vector3(0.0, 2.4, 14.0) * U
		var cur_p := start_p.lerp(ship_pos, smoothstep(0.0, 1.0, u3))
		_thrown_sword.visible = true
		_thrown_sword.global_position = cur_p
		_thrown_sword.rotation = Vector3(0.0, t * 24.0, 0.18)
		_sword_qi.visible = true
		_sword_qi.global_position = cur_p + Vector3(0.0, 0.0, -3.5) * U
		var qi_s := lerpf(0.45, 2.1, u3)
		_sword_qi.scale = Vector3(qi_s, qi_s * 0.75, qi_s)
		_shot_cam.fov = 66.0
		# 前半段过肩追拍，后半段切至深渊侧方高速跟拍剑气
		if u3 < 0.45:
			_shot_cam.look_at_from_position(Vector3(-3.8, 3.0, 18.5) * U, cur_p, Vector3.UP)
		else:
			_shot_cam.look_at_from_position(Vector3(22.0, 12.0, cur_p.z + 24.0 * U), cur_p, Vector3.UP)

	elif t < 10.4:
		# 镜头 4: 逃生飞船被巨型剑气劈爆解体
		_thrown_sword.visible = false
		_sword_qi.visible = false
		if not _ship_blown:
			_ship_blown = true
			_detonate_escape_ship(ship_pos)
		_shot_cam.fov = 60.0
		var shake_off := Vector3(sin(t * 43.0), cos(t * 51.0), 0.0) * (maxf(0.0, 1.0 - (t - 7.2) * 0.45) * 0.85 * U)
		_shot_cam.look_at_from_position(Vector3(16.0, 18.0, -28.0) * U + shake_off, ship_pos, Vector3.UP)

	else:
		# 镜头 5: Nova0 终章对话 + 整艘自由号白光引爆
		var u5 := clampf((t - 10.4) / (FINALE_DUR - 10.4), 0.0, 1.0)
		_shot_cam.fov = 54.0
		var p_at2 := prig.global_position if prig != null else Vector3(0, 0, 16.5 * U)
		var orbit_cam := p_at2 + Vector3(lerpf(-5.0, 4.5, u5), 2.4, -4.5) * U
		_shot_cam.look_at_from_position(orbit_cam, p_at2 + Vector3(0.0, 1.4, 2.0) * U, Vector3.UP)
		if t >= FINALE_DUR - 1.6:
			var wf := smoothstep(FINALE_DUR - 1.6, FINALE_DUR, t)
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


func _detonate_escape_ship(ship_pos: Vector3) -> void:
	var es: Dictionary = _arena.get("escape_ship", {})
	var ship_n: Node3D = es.get("node") if es.get("node") is Node3D else null
	if ship_n == null and _level != null and _level.get("arena_node") != null:
		ship_n = _level.get("arena_node").find_child("EscapeShipRig", true, false)
	if ship_n != null and is_instance_valid(ship_n):
		ship_n.visible = false
	var clamp_n: Node3D = es.get("clamps") if es.get("clamps") is Node3D else null
	if clamp_n == null and _level != null and _level.get("arena_node") != null:
		clamp_n = _level.get("arena_node").find_child("ShipClampsRig", true, false)
	if clamp_n != null and is_instance_valid(clamp_n):
		clamp_n.visible = false

	Snd.play_at("death", ship_pos, {"gain": 2.0, "prio": 4})
	Snd.play_at("slam", ship_pos, {"gain": 1.8, "prio": 4})
	if Fx != null:
		Fx.death_burst(ship_pos)
		Fx.impact_ring(ship_pos, 32.0, 3.0)
		Fx.screen_flash(0.70, Color(1.0, 0.56, 0.18))
		Fx.shake(2.0)
	if _boss != null and _boss.get("boss") != null:
		var bcore = _boss.get("boss")
		bcore.visible = true
		if bcore.get("rig") != null:
			bcore.rig.visible = false
		var local_s: Vector3 = bcore.to_local(ship_pos)
		for off: Vector3 in [Vector3.ZERO, Vector3(16, 5, 6), Vector3(-18, -4, -6), Vector3(8, 10, -8), Vector3(-12, 7, 8), Vector3(24, 2, -4), Vector3(-24, 3, 4)]:
			bcore.spawn_burst(local_s + off, 18.0, 3.6)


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
	if not _head_lights_dimmed:
		_head_lights_dimmed = true
		_saved_head_energies.clear()
		_collect_head_emitters(_player.rig, _saved_head_energies)
	for entry in _saved_head_energies:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"]) * lerpf(1.0, 0.12, amount)
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"]) * lerpf(1.0, 0.15, amount)


func _restore_head_lights() -> void:
	for entry in _saved_head_energies:
		var obj = entry["obj"]
		if not is_instance_valid(obj):
			continue
		if obj is Light3D:
			(obj as Light3D).light_energy = float(entry["base"])
		elif obj is StandardMaterial3D:
			(obj as StandardMaterial3D).emission_energy_multiplier = float(entry["base"])
	_saved_head_energies.clear()
	_head_lights_dimmed = false


func _collect_head_emitters(n: Node, out: Array) -> void:
	var lname := String(n.name).to_lower()
	if n is Light3D and (lname.find("head") >= 0 or lname.find("visor") >= 0 or lname.find("eye") >= 0):
		out.append({"obj": n, "base": (n as Light3D).light_energy})
	elif n is MeshInstance3D and (lname.find("head") >= 0 or lname.find("visor") >= 0 or lname.find("eye") >= 0):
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
