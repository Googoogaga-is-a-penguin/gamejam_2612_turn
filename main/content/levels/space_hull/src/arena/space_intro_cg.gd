extends Node3D
## 自由号外壳开场 CG 演出（无缝衔接第三关回廊实验舱结尾失压吹出）：
##   1. 从黑屏淡入：复用第三关同款舷外气闸，强失压气流（真实风声 + 白色气流风丝）伴随实验室零散物件
##      （数据板、样本管、金属箱板、青色校准芯、断裂线缆）从气闸垂直喷涌而出。
##   2. 失控翻滚抛射：主角带着三轴角速度从气闸旋转着被扔入太空，脚下 3km 星舰与远景地球在视野中翻滚远去。
##   3. 姿态推进器减速稳姿：在距船体约 62 m 的安全空域内，角速度与抛射速度逐步衰减归零、平滑稳定朝向船尾战斗区，
##      电影黑边淡出、风声随真空渐隐，无缝切入零重力实机控制。

const U := 1.0 / 0.547
const DURATION := 4.6
const DARK := Color(0.015, 0.022, 0.032, 1.0)

var running := false
var _time := 0.0
var _mouth := Vector3.ZERO
var _airlock: Node3D = null
var _player = null
var _cam = null
var _hud: CanvasLayer = null
var _hud_was_visible := true

var _wind: AudioStreamPlayer
var _overlay: CanvasLayer
var _fade: ColorRect
var _top_bar: ColorRect
var _bot_bar: ColorRect
var _debris_root: Node3D
var _debris: Array[Dictionary] = []
var _streaks: Array[Dictionary] = []
var _spin_q := Quaternion.IDENTITY
var _ang_vel := Vector3.ZERO
var _stabilize_sfx_played := false
var _blast_sfx_played := false


func start(mouth: Vector3, airlock: Node3D, player, cam, hud: CanvasLayer) -> void:
	_mouth = mouth
	_airlock = airlock
	_player = player
	_cam = cam
	_hud = hud
	_time = 0.0
	running = true
	_blast_sfx_played = false
	_stabilize_sfx_played = false
	_spin_q = Basis(Vector3.RIGHT, 0.65).get_rotation_quaternion()
	# 初始三轴翻滚角速度（rad/s：滚转 + 俯仰 + 轻微偏航，体现被气流甩出气闸的失控旋转）
	_ang_vel = Vector3(2.35, 0.85, 3.45)

	if _hud != null:
		_hud_was_visible = _hud.visible
		_hud.visible = false

	_ensure_ui()
	_ensure_wind()
	_spawn_lab_debris_and_wind()

	_overlay.visible = true
	_fade.color = DARK
	_top_bar.anchor_bottom = 0.075
	_bot_bar.anchor_top = 0.925
	if _wind != null:
		_wind.volume_db = -6.0
		_wind.play()


func stop_and_cleanup() -> void:
	running = false
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.visible = false
	if _wind != null and is_instance_valid(_wind):
		_wind.stop()
	if _hud != null and is_instance_valid(_hud):
		_hud.visible = _hud_was_visible


func step(dt: float, arena: Dictionary) -> bool:
	if not running or _player == null or _player.rig == null or _cam == null:
		return false

	_time += dt
	var u := clampf(_time / DURATION, 0.0, 1.0)

	# 1. 开场爆风音效与稳姿推进器音效
	if not _blast_sfx_played and _time >= 0.05:
		_blast_sfx_played = true
		Snd.play_at("slam", _mouth, {"gain": 1.05, "rate": 0.54})
	if not _stabilize_sfx_played and _time >= 2.85:
		_stabilize_sfx_played = true
		Snd.play_at("swing_light", _player.rig.global_position, {"gain": 0.72, "rate": 0.58})

	# 2. 复用第三关气闸内部碎片气流动画
	if _airlock != null and is_instance_valid(_airlock) and _airlock.has_method("pressure_stream"):
		_airlock.pressure_stream(clampf(0.35 + _time * 0.42, 0.0, 1.0))

	# 3. 失压风声：前段强风呼啸，进入真空后逐渐消散归于寂静
	if _wind != null and is_instance_valid(_wind):
		var wind_env := (1.0 - smoothstep(1.35, 3.40, _time))
		var master := clampf(P.getf("audio.master"), 0.0, 1.5)
		_wind.volume_db = linear_to_db(maxf(0.0001, wind_env * 0.85 * master))

	# 4. 玩家抛射位移：初速猛烈垂直向外 (+Y) 弹出，随后受稳姿推进器减速，最终稳定在距船体约 62m 处
	#    使用平滑减速曲线：前段高速冲出，后段减速接近静止
	var climb_u := 1.0 - pow(1.0 - clampf(_time / 3.85, 0.0, 1.0), 2.6)
	var drift_z := smoothstep(0.4, DURATION, _time) * -22.0
	var lateral_x := sin(_time * 1.6) * (1.0 - smoothstep(2.2, 4.1, _time)) * 2.8
	var pos := _mouth + Vector3(lateral_x, lerpf(1.5, 62.0, climb_u), drift_z) * U

	# 5. 三轴角速度积分 -> 后半段姿态推进器阻尼减速并平滑对齐目标战斗朝向 (Basis.IDENTITY: 面向船尾 -Z)
	var damp := lerpf(0.28, 4.8, smoothstep(1.85, 3.35, _time))
	_ang_vel *= exp(-damp * dt)
	var step_rot := Quaternion.from_euler(_ang_vel * dt)
	_spin_q = (step_rot * _spin_q).normalized()

	var target_q := Basis(Vector3.RIGHT, -0.05).orthonormalized().get_rotation_quaternion()
	var align_w := smoothstep(2.45, 4.35, _time)
	var cur_q := _spin_q.slerp(target_q, align_w * (1.0 - exp(-5.5 * dt)) if align_w < 0.99 else 1.0)
	_spin_q = cur_q
	var final_b := Basis(cur_q.slerp(target_q, pow(align_w, 2.2))).orthonormalized()

	_cam.zero_g_basis = final_b
	_player.rig.global_transform = Transform3D(final_b * Basis.from_scale(_player.rig.scale), pos)
	_cam.step(dt, arena)
	# 气浪微震
	if Fx != null and _time < 2.2:
		Fx.shake(0.32 * (1.0 - _time / 2.2))

	# 6. 更新伴随飞出的实验室零散物件与失压气流风丝
	_step_debris_and_wind(dt, u)

	# 7. 黑屏淡入 & 电影上下黑边收起
	_fade.color = Color(DARK, 1.0 - smoothstep(0.0, 0.55, _time))
	var bar_open := smoothstep(3.85, DURATION, _time)
	_top_bar.anchor_bottom = lerpf(0.075, 0.0, bar_open)
	_bot_bar.anchor_top = lerpf(0.925, 1.0, bar_open)

	if _time >= DURATION:
		stop_and_cleanup()
		# 稳定后保留极轻的向前漂浮初速（已减速稳定下来，玩家可从容开始操作）
		_player.zero_g_velocity = Vector3(0.0, 0.5, -6.5)
		return false
	return true


func _ensure_ui() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	_overlay = CanvasLayer.new()
	_overlay.name = "SpaceIntroOverlay"
	_overlay.layer = 58
	add_child(_overlay)

	var root_ctl := Control.new()
	root_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(root_ctl)

	_top_bar = ColorRect.new()
	_top_bar.color = Color.BLACK
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.anchor_left = 0.0; _top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0; _top_bar.anchor_bottom = 0.075
	root_ctl.add_child(_top_bar)

	_bot_bar = ColorRect.new()
	_bot_bar.color = Color.BLACK
	_bot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bot_bar.anchor_left = 0.0; _bot_bar.anchor_right = 1.0
	_bot_bar.anchor_top = 0.925; _bot_bar.anchor_bottom = 1.0
	root_ctl.add_child(_bot_bar)

	_fade = ColorRect.new()
	_fade.color = DARK
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctl.add_child(_fade)


func _ensure_wind() -> void:
	if _wind != null and is_instance_valid(_wind):
		return
	_wind = AudioStreamPlayer.new()
	_wind.name = "DecompressionWind"
	var recordings := get_node_or_null("/root/TurnEnemyAudio")
	var stream: AudioStream = recordings.level_stream("airlock_wind", true) if recordings != null else null
	_wind.stream = _synth_wind_loop() if stream == null else stream
	add_child(_wind)


func _synth_wind_loop() -> AudioStreamWAV:
	var rate := 22050
	var count := rate * 3
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 205704
	var low := 0.0
	var mid := 0.0
	for i in count:
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.025)
		mid = lerpf(mid, white - low, 0.14)
		var gust := 0.72 + 0.28 * sin(float(i) / float(rate) * 5.2)
		var sample := clampf((low * 1.9 + mid * 0.85) * gust, -1.0, 1.0)
		var pcm := int(round(sample * 28000.0))
		bytes[i * 2] = pcm & 0xFF
		bytes[i * 2 + 1] = (pcm >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	wav.data = bytes
	return wav


func _spawn_lab_debris_and_wind() -> void:
	if _debris_root != null and is_instance_valid(_debris_root):
		_debris_root.queue_free()
	_debris.clear()
	_streaks.clear()
	_debris_root = Node3D.new()
	_debris_root.name = "EjectionDebrisAndWind"
	add_child(_debris_root)

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.30, 0.34, 0.40)
	metal_mat.metallic = 0.85
	metal_mat.roughness = 0.32

	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = Color(0.16, 0.24, 0.28)
	crate_mat.metallic = 0.62
	crate_mat.roughness = 0.44

	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.09, 0.12, 0.16)
	pad_mat.emission_enabled = true
	pad_mat.emission = Color(0.28, 0.82, 1.0)
	pad_mat.emission_energy_multiplier = 2.2

	var sample_mat := StandardMaterial3D.new()
	sample_mat.albedo_color = Color(0.95, 0.60, 0.18)
	sample_mat.emission_enabled = true
	sample_mat.emission = Color(1.0, 0.52, 0.14)
	sample_mat.emission_energy_multiplier = 3.0

	var streak_mat := StandardMaterial3D.new()
	streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	streak_mat.albedo_color = Color(0.80, 0.92, 1.0, 0.38)
	streak_mat.emission_enabled = true
	streak_mat.emission = Color(0.75, 0.90, 1.0)
	streak_mat.emission_energy_multiplier = 1.6

	var rng := RandomNumberGenerator.new()
	rng.seed = 20571201

	# 1. 42 件从实验室气闸一同吹出的零散物品（数据板、样本管、金属维修箱、支架板、发光校准芯）
	for i in 42:
		var mi := MeshInstance3D.new()
		var kind := i % 5
		if kind == 0:
			# 实验室数据板（发光青屏）
			var bm := BoxMesh.new()
			bm.size = Vector3(0.42, 0.04, 0.58) * U
			mi.mesh = bm
			mi.material_override = pad_mat
		elif kind == 1:
			# 琥珀能量样本管
			var cm := CylinderMesh.new()
			cm.top_radius = 0.14 * U
			cm.bottom_radius = 0.14 * U
			cm.height = 0.65 * U
			cm.radial_segments = 10
			mi.mesh = cm
			mi.material_override = sample_mat
		elif kind == 2:
			# 实验室收纳小箱
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(0.75, 0.52, 0.68) * U
			mi.mesh = bm2
			mi.material_override = crate_mat
		elif kind == 3:
			# 金属盖板/碎支架
			var bm3 := BoxMesh.new()
			bm3.size = Vector3(rng.randf_range(0.35, 1.15), 0.08, rng.randf_range(0.28, 0.95)) * U
			mi.mesh = bm3
			mi.material_override = metal_mat
		else:
			# 断裂导管/线缆段
			var cm2 := CylinderMesh.new()
			cm2.top_radius = 0.06 * U
			cm2.bottom_radius = 0.06 * U
			cm2.height = rng.randf_range(0.9, 2.2) * U
			cm2.radial_segments = 8
			mi.mesh = cm2
			mi.material_override = metal_mat

		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_debris_root.add_child(mi)
		mi.global_position = _mouth + Vector3(
			rng.randf_range(-2.6, 2.6),
			rng.randf_range(-3.0, 5.0),
			rng.randf_range(-2.6, 2.6)
		) * U
		mi.rotation = Vector3(rng.randf_range(0, TAU), rng.randf_range(0, TAU), rng.randf_range(0, TAU))
		_debris.append({
			"node": mi,
			"vel": Vector3(rng.randf_range(-6.5, 6.5), rng.randf_range(16.0, 38.0), rng.randf_range(-9.0, 4.0)) * U,
			"spin": Vector3(rng.randf_range(-5.5, 5.5), rng.randf_range(-5.5, 5.5), rng.randf_range(-5.5, 5.5)),
		})

	# 2. 36 道从气闸垂直向上喷涌的失压白雾气流风丝
	for i in 36:
		var si := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.03 * U
		sm.bottom_radius = 0.10 * U
		sm.height = rng.randf_range(4.5, 11.5) * U
		sm.radial_segments = 6
		si.mesh = sm
		si.material_override = streak_mat
		si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_debris_root.add_child(si)
		var base_off := Vector3(rng.randf_range(-3.2, 3.2), rng.randf_range(0.0, 12.0), rng.randf_range(-3.2, 3.2)) * U
		si.global_position = _mouth + base_off
		_streaks.append({
			"node": si,
			"base": base_off,
			"speed": rng.randf_range(38.0, 68.0) * U,
			"spread": Vector3(rng.randf_range(-4.5, 4.5), 0.0, rng.randf_range(-4.5, 4.5)) * U,
		})


func _step_debris_and_wind(dt: float, _u: float) -> void:
	for d in _debris:
		var n: Node3D = d["node"]
		if is_instance_valid(n):
			n.global_position += d["vel"] * dt
			n.rotation += d["spin"] * dt

	# 失压风丝前 3.2 秒强烈喷涌，之后随舱内空气排空而逐渐消散
	var wind_vis := 1.0 - smoothstep(1.8, 3.4, _time)
	for s in _streaks:
		var n: Node3D = s["node"]
		if not is_instance_valid(n):
			continue
		if wind_vis <= 0.01:
			n.visible = false
			continue
		n.visible = true
		var cycle := fmod(_time * float(s["speed"]) + float(s["base"].y), 68.0 * U)
		n.global_position = _mouth + s["base"] + Vector3(0.0, cycle, 0.0) + s["spread"] * (cycle / (68.0 * U))
		n.scale = Vector3(1.0, wind_vis, 1.0)
