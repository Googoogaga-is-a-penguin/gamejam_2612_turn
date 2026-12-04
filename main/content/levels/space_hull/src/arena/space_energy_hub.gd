extends Node3D
## 桁架外伸式太空能量枢纽：通过长桁架伸出至飞船表面外的空间中，为对应 y 轴（舰身纵轴）区间的防空激光阵供能。
## 需连续近战攻击约 10 秒（15 次挥砍）才可彻底摧毁，摧毁后对应防空区断电失效。

const U := 1.0 / 0.547

# 常态太阳级亮度：核心自发光 + 大范围点光源，真正照亮周围舰体与空间
const SUN_RANGE := 150.0 * U
const SUN_COLORS := [
	Color(1.00, 0.95, 0.82),  # 满血：暖白烈日
	Color(1.00, 0.82, 0.50),
	Color(1.00, 0.64, 0.26),
	Color(1.00, 0.44, 0.13),
	Color(1.00, 0.26, 0.08),  # 濒灭：暗红
	Color(0.12, 0.12, 0.14),  # 熄灭
]
# 每中一刀掉一档：hits_taken 0..5
const SUN_EMISSION := [16.0, 9.2, 4.2, 1.7, 0.7, 0.0]
const SUN_LIGHT := [30.0, 16.5, 7.6, 2.9, 1.0, 0.0]
const SUN_BAR_DIM := [1.0, 0.80, 0.62, 0.45, 0.30, 0.0]

var hub_index := 0
var kind := "hub"
var enemy_id := "energy_hub"
var display_name := "防空能量枢纽"
var weapon_name := ""
var max_hp := 5.0
var hp := 5.0
var alive := true
var damage := 0.0
var scale_factor := 1.0
var level = null
var last_hit_serial := -1
var swung_serial := 0
var rig: Node3D = null

var _core_mesh: MeshInstance3D
var _core_mat: StandardMaterial3D
var _ring_a: Node3D
var _ring_b: Node3D
var _bar_mats: Array[StandardMaterial3D] = []
var _light: OmniLight3D
var _t := 0.0
var _hit_flash := 0.0
var _jolt_t := 0.0
var _pillars: Array[MeshInstance3D] = []
var _shards: Array[Dictionary] = []
var _shard_mat: StandardMaterial3D
var _core_shard_mat: StandardMaterial3D
var _on_destroyed: Callable = Callable()
var _hum_voice := 0            # 核心嗡嗡声循环声部（随受损升高音高）
var _sun_emission := 16.0      # 当前档位核心自发光基准（闪烁前）
var _sun_light := 30.0         # 当前档位点光源基准（闪烁前）


func setup(p_index: int, hub_pos: Vector3, hull_anchor: Vector3, p_level, on_destroyed: Callable) -> void:
	hub_index = p_index
	display_name = "防空能量枢纽 #%d" % (p_index + 1)
	level = p_level
	_on_destroyed = on_destroyed
	global_position = hub_pos
	rig = self
	_build_geometry(hull_anchor - hub_pos)


func _build_geometry(anchor_local: Vector3) -> void:
	var truss_mat := StandardMaterial3D.new()
	truss_mat.albedo_color = Color(0.18, 0.20, 0.24)
	truss_mat.metallic = 0.84
	truss_mat.roughness = 0.42

	var armor_mat := StandardMaterial3D.new()
	armor_mat.albedo_color = Color(0.24, 0.27, 0.31)
	armor_mat.metallic = 0.88
	armor_mat.roughness = 0.32

	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = SUN_COLORS[0]
	_core_mat.emission_enabled = true
	_core_mat.emission = SUN_COLORS[0]
	_core_mat.emission_energy_multiplier = SUN_EMISSION[0]

	# 1. 长桁架臂（从飞船表面伸出到空间中）
	var truss_len := anchor_local.length()
	if truss_len > 1.0:
		var truss_root := Node3D.new()
		truss_root.name = "TrussArm"
		add_child(truss_root)
		var dir := anchor_local.normalized()
		var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.92 else Vector3.UP
		var basis_t := Basis.looking_at(dir, up_ref)
		# 4 根主桁架纵梁
		var r_off := 1.45 * U
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var beam := MeshInstance3D.new()
				var bmesh := BoxMesh.new()
				bmesh.size = Vector3(0.26 * U, 0.26 * U, truss_len)
				beam.mesh = bmesh
				beam.material_override = truss_mat
				var local_off := basis_t * Vector3(sx * r_off, sy * r_off, -truss_len * 0.5)
				beam.transform = Transform3D(basis_t, local_off)
				truss_root.add_child(beam)
		# 横向加强框与斜撑
		var segs := maxi(4, int(truss_len / (6.5 * U)))
		for i in range(1, segs):
			var frac := float(i) / float(segs)
			var mid := dir * (truss_len * frac)
			for rot_idx in 2:
				var ring := MeshInstance3D.new()
				var rmesh := BoxMesh.new()
				rmesh.size = Vector3(r_off * 2.15, 0.22 * U, 0.22 * U) if rot_idx == 0 else Vector3(0.22 * U, r_off * 2.15, 0.22 * U)
				ring.mesh = rmesh
				ring.material_override = truss_mat
				var off_v := Vector3(0.0, r_off if (i % 2 == 0) else -r_off, 0.0) if rot_idx == 0 else Vector3(r_off if (i % 2 == 0) else -r_off, 0.0, 0.0)
				ring.transform = Transform3D(basis_t, mid + basis_t * off_v)
				truss_root.add_child(ring)
		# 中央高压能量导管
		var conduit := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.28 * U
		cm.bottom_radius = 0.28 * U
		cm.height = truss_len
		cm.radial_segments = 10
		conduit.mesh = cm
		conduit.material_override = _core_mat
		var c_basis := basis_t * Basis(Vector3.RIGHT, PI * 0.5)
		conduit.transform = Transform3D(c_basis, dir * (truss_len * 0.5))
		truss_root.add_child(conduit)

	# 2. 枢纽外壳与装甲护笼
	for sy in [-1.0, 1.0]:
		var cap := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 2.6 * U
		cm.bottom_radius = 3.1 * U
		cm.height = 1.1 * U
		cm.radial_segments = 8
		cap.mesh = cm
		cap.position = Vector3(0.0, sy * 3.1 * U, 0.0)
		cap.material_override = armor_mat
		add_child(cap)

	for i in 4:
		var ang := float(i) * PI * 0.5 + PI * 0.25
		var pillar := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.65 * U, 6.2 * U, 0.65 * U)
		pillar.mesh = pm
		pillar.position = Vector3(cos(ang) * 2.65 * U, 0.0, sin(ang) * 2.65 * U)
		pillar.rotation.y = -ang
		pillar.material_override = armor_mat
		add_child(pillar)
		_pillars.append(pillar)

	# 3. 核心能量球与双旋转约束环
	_core_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.05 * U
	sm.height = 4.10 * U
	sm.radial_segments = 24
	sm.rings = 14
	_core_mesh.mesh = sm
	_core_mesh.material_override = _core_mat
	add_child(_core_mesh)

	_ring_a = Node3D.new()
	add_child(_ring_a)
	var ra_m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.55 * U
	tm.outer_radius = 2.88 * U
	ra_m.mesh = tm
	ra_m.material_override = armor_mat
	_ring_a.add_child(ra_m)

	_ring_b = Node3D.new()
	add_child(_ring_b)
	var rb_m := MeshInstance3D.new()
	var tm2 := TorusMesh.new()
	tm2.inner_radius = 3.05 * U
	tm2.outer_radius = 3.30 * U
	rb_m.mesh = tm2
	rb_m.rotation.x = PI * 0.5
	rb_m.material_override = armor_mat
	_ring_b.add_child(rb_m)

	# 4. 五格稳定度指示灯
	_bar_mats.clear()
	for i in 5:
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(1.0, 0.68, 0.16)
		bm.emission_enabled = true
		bm.emission = Color(1.0, 0.56, 0.10)
		bm.emission_energy_multiplier = 3.2
		_bar_mats.append(bm)
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.45 * U, 0.72 * U, 0.45 * U)
		bar.mesh = box
		bar.position = Vector3(0.0, (-1.8 + float(i) * 0.9) * U, 3.05 * U)
		bar.material_override = bm
		add_child(bar)

	_shard_mat = armor_mat.duplicate()
	_core_shard_mat = StandardMaterial3D.new()
	_core_shard_mat.albedo_color = Color(1.0, 0.72, 0.25)
	_core_shard_mat.emission_enabled = true
	_core_shard_mat.emission = Color(1.0, 0.48, 0.10)
	_core_shard_mat.emission_energy_multiplier = 6.0

	_light = OmniLight3D.new()
	_light.light_color = SUN_COLORS[0]
	_light.light_energy = SUN_LIGHT[0]
	_light.omni_range = SUN_RANGE
	_light.omni_attenuation = 1.15
	_light.shadow_enabled = false
	add_child(_light)


func blocks_when_seen() -> bool:
	return false


func ground_position() -> Vector3:
	return global_position


func center() -> Vector3:
	return global_position


func mark_radius() -> float:
	return 3.4 * U


func hit_parts() -> Array:
	if not alive:
		return []
	var c := global_position
	return [
		{"a": c - Vector3.UP * 3.2 * U, "b": c + Vector3.UP * 3.2 * U, "r": 3.4 * U},
	]


func hurt_by_blade(amount: float, normal: Vector3, _knock: float, _travel: Vector3, _contact: Dictionary) -> void:
	hurt(amount, normal, 0.0)


func hurt(amount: float, normal := Vector3.UP, _knock := 0.0) -> void:
	if not alive or amount <= 0.0:
		return
	# 每次有效挥砍固定扣除 1 格耐久，共 5 刀斩爆
	hp = maxf(0.0, hp - 1.0)
	_hit_flash = 0.36
	_jolt_t = 0.24
	var hit_dir := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var hit_pos := global_position + hit_dir * 2.0 * U
	# 明显破裂特效：金属与炽热碎片爆裂飞溅 + 冲击波环 + 强火花 + 镜头震动 + 碎裂音效
	_spawn_hit_shards(hit_pos, hit_dir, 14 if hp > 0.0 else 32)
	var hits_taken := int(roundf(max_hp - hp))
	if hits_taken >= 1 and hits_taken <= _pillars.size():
		_pillars[hits_taken - 1].visible = false
	if Fx != null:
		Fx.spark(hit_pos, hit_dir, 1.95)
		Fx.impact_ring(hit_pos, 4.2 * U, 1.55)
		Fx.clang(hit_pos, hit_dir)
		Fx.shake(0.34)
	Snd.play_at("hit", hit_pos, {"gain": 1.15, "rate": lerpf(0.90, 1.30, 1.0 - hp / max_hp)})
	Snd.play_at("clang", hit_pos, {"gain": 1.05, "rate": lerpf(0.82, 1.42, 1.0 - hp / max_hp)})
	_update_visuals()
	if hp <= 0.0:
		_destroy()


func _spawn_hit_shards(origin: Vector3, normal: Vector3, count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in count:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var is_core := (i % 3 == 0)
		bm.size = Vector3(
			rng.randf_range(0.28, 0.78),
			rng.randf_range(0.18, 0.55),
			rng.randf_range(0.32, 0.92)
		) * U * (0.75 if is_core else 1.0)
		mi.mesh = bm
		mi.material_override = _core_shard_mat if is_core else _shard_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = origin + Vector3(rng.randf_range(-1.2, 1.2), rng.randf_range(-1.2, 1.2), rng.randf_range(-1.2, 1.2)) * U
		var spread := (normal + Vector3(rng.randf_range(-1.1, 1.1), rng.randf_range(-1.1, 1.1), rng.randf_range(-1.1, 1.1))).normalized()
		_shards.append({
			"node": mi,
			"vel": spread * rng.randf_range(12.0, 34.0) * U,
			"spin": Vector3(rng.randf_range(-9.0, 9.0), rng.randf_range(-9.0, 9.0), rng.randf_range(-9.0, 9.0)),
			"life": rng.randf_range(0.75, 1.45),
			"max_life": 1.45,
		})


func _destroy() -> void:
	alive = false
	if _hum_voice != 0:
		Snd.stop(_hum_voice)
		_hum_voice = 0
	_core_mat.emission_energy_multiplier = 0.0
	_core_mat.albedo_color = Color(0.10, 0.11, 0.13)
	_light.light_energy = 0.0
	_light.visible = false
	for bm in _bar_mats:
		bm.emission_energy_multiplier = 0.0
		bm.albedo_color = Color(0.12, 0.12, 0.14)
	if Fx != null:
		Fx.death_burst(global_position)
		Fx.impact_ring(global_position, 8.5 * U, 2.2)
		Fx.shake(1.1)
	Snd.play_at("death", global_position, {"gain": 1.35, "rate": 0.65})
	if _on_destroyed.is_valid():
		_on_destroyed.call(hub_index)


func force_destroyed_state() -> void:
	alive = false
	hp = 0.0
	if _hum_voice != 0:
		Snd.stop(_hum_voice)
		_hum_voice = 0
	for pil in _pillars:
		if is_instance_valid(pil):
			pil.visible = false
	for s in _shards:
		if is_instance_valid(s["node"]):
			s["node"].queue_free()
	_shards.clear()
	if _core_mat != null:
		_core_mat.emission_energy_multiplier = 0.0
		_core_mat.albedo_color = Color(0.10, 0.11, 0.13)
	if _light != null:
		_light.light_energy = 0.0
		_light.visible = false
	for bm in _bar_mats:
		bm.emission_energy_multiplier = 0.0
		bm.albedo_color = Color(0.12, 0.12, 0.14)


func respawn() -> void:
	alive = true
	hp = max_hp
	for pil in _pillars:
		if is_instance_valid(pil):
			pil.visible = true
	for s in _shards:
		if is_instance_valid(s["node"]):
			s["node"].queue_free()
	_shards.clear()
	last_hit_serial = -1
	_hit_flash = 0.0
	_update_visuals()


func _stage() -> int:
	return clampi(int(roundf(max_hp - hp)), 0, 5)


## 濒灭闪烁：不规则多正弦叠加 + 随机熄断 + 偶发回光火花，一眼就看出快要熄灭
func _flicker_factor(tt: float) -> float:
	var w1 := sin(tt * 4.7 + 0.6) * 0.5 + sin(tt * 1.9 + 2.2) * 0.5
	var dropout := smoothstep(0.38, 0.80, w1)
	var notch := absf(sin(tt * 19.3 + 0.5)) * 0.62 + absf(sin(tt * 43.7 + 2.3)) * 0.38
	var sputter := pow(maxf(0.0, sin(tt * 13.7) * sin(tt * 31.1 + 1.1) * sin(tt * 7.3 + 3.7)), 3.0)
	var stutter := 0.35 if sin(tt * 57.0 + 1.4) < -0.72 else 1.0
	return ((1.0 - dropout) * (0.28 + 0.72 * notch) + sputter * 2.5) * stutter


func _update_visuals() -> void:
	var stage := _stage() if alive else 5
	var ratio := clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	var col: Color = SUN_COLORS[stage]
	var base_em: float = float(SUN_EMISSION[stage])
	var base_light: float = float(SUN_LIGHT[stage])
	# 受击瞬间的爆亮火花（按档位缩放，满血时最刺眼）
	_sun_emission = base_em + _hit_flash * (14.0 - 1.6 * float(stage))
	_sun_light = base_light + _hit_flash * (9.0 - 1.4 * float(stage))
	var flick := 1.0
	if alive and stage == 4:
		flick = _flicker_factor(_t)
	_core_mat.albedo_color = col
	_core_mat.emission = col
	_core_mat.emission_energy_multiplier = _sun_emission * flick
	_light.light_color = col
	_light.light_energy = _sun_light * flick if alive else 0.0
	_light.visible = alive
	var lit_bars := int(ceil(ratio * 5.0))
	for i in _bar_mats.size():
		var on := alive and i < lit_bars
		_bar_mats[i].emission_energy_multiplier = 3.4 * float(SUN_BAR_DIM[stage]) if on else 0.0
		_bar_mats[i].albedo_color = col if on else Color(0.12, 0.13, 0.15)


func step(dt: float, _ctx: Dictionary) -> void:
	_t += dt
	# 更新爆裂飞溅的碎片（零重力旋转飞散并渐缩消散）
	for i in range(_shards.size() - 1, -1, -1):
		var s: Dictionary = _shards[i]
		var n: Node3D = s["node"]
		s["life"] = float(s["life"]) - dt
		if float(s["life"]) <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_shards.remove_at(i)
			continue
		n.global_position += s["vel"] * dt
		n.rotation += s["spin"] * dt
		var f := clampf(float(s["life"]) / float(s["max_life"]), 0.0, 1.0)
		n.scale = Vector3.ONE * clampf(f * 1.4, 0.05, 1.0)
	if not alive:
		return
	if _jolt_t > 0.0:
		_jolt_t = maxf(0.0, _jolt_t - dt)
		var amp := (_jolt_t / 0.24) * 0.65 * U
		_core_mesh.position = Vector3(sin(_t * 95.0), cos(_t * 113.0), sin(_t * 81.0)) * amp
	else:
		_core_mesh.position = Vector3.ZERO
	var unstable := 1.0 - clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	# 核心嗡鸣：越接近崩解，音高越高、音量越紧（循环音，距离衰减由总线处理）
	if _hum_voice == 0 or not Snd.is_playing(_hum_voice):
		_hum_voice = Snd.loop_on("hub_hum", self, {"gain": 0.55, "prio": 1})
	Snd.set_rate(_hum_voice, 0.92 + 0.85 * unstable)
	Snd.set_gain(_hum_voice, 0.55 * (0.55 + 0.45 * unstable))
	var spin := 0.7 + unstable * 3.4
	_ring_a.rotation.y += dt * spin
	_ring_a.rotation.x += dt * spin * 0.45
	_ring_b.rotation.z -= dt * spin * 0.85
	_ring_b.rotation.x += dt * spin * 0.30
	# 第 4 刀命中后（hp == 1）：核心与点光源剧烈、不规则地闪烁，随时熄灭
	if _stage() == 4:
		var flick := _flicker_factor(_t)
		_core_mat.emission_energy_multiplier = _sun_emission * flick
		_light.light_energy = _sun_light * flick
		_light.visible = true
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - dt)
		_update_visuals()
	var pulse := 1.0 + sin(_t * (5.0 + unstable * 16.0)) * (0.04 + unstable * 0.08)
	_core_mesh.scale = Vector3.ONE * pulse
