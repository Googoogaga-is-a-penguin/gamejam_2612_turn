extends "res://src/game/level.gd"
## 自由号星舰外侧零重力关卡控制器：
##   - 玩家从船头实验室被炸飞出舱，沿 3km 歼星舰外侧向船尾船坞推进
##   - 无限外层空间（无边界空气墙）、无重力无阻力、Z/X 滚转教学提示
##   - 3 波编队怪物（除 Shard Phantom 外均装配双自由度外挂推进器，刀客大一号）+ 3 座桁架外伸式能量枢纽（约 10s 连续打击摧毁）
##   - 3 段防空激光覆盖区间（枢纽未摧毁前闯入即遭不可格挡致命激光击杀）
##   - 抵达船尾推进器旁的船坞入口即通关衔接船坞关

const ArcMob = preload("res://src/game/arc_encounter.gd")
const WheelMob = preload("res://src/game/wheel_encounter.gd")
const DuelistMob = preload("res://src/game/duelist_encounter.gd")
const PhantomMob = preload("res://src/game/shard_encounter.gd")
const EnergyHub = preload("res://space_hull/src/arena/space_energy_hub.gd")
const SpaceThruster = preload("res://space_hull/src/arena/space_thruster.gd")
const SpaceArena = preload("res://space_hull/src/arena/space_hull_arena.gd")
const U := 1.0 / 0.547

var _hubs: Array = []
var _wave_units: Array = [[], [], []]
var _wave_activated: Array[bool] = [false, false, false]
var _space_anchors: Array[Vector3] = []
var _kill_beam: Node3D = null
var _kill_beam_t := 0.0
var _tutorial_timer := 0.0
var _time := 0.0
var _dock_reached := false
var _eject_active := false
var _eject_t := 0.0
const EJECT_DURATION := 1.45
var _aa_lock_zone := -1
var _aa_lock_barrel := -1
var _aa_lock_t := 0.0
const AA_LOCK_DURATION := 0.32
var _rng := RandomNumberGenerator.new()


func start_level() -> void:
	super.start_level()
	_dock_reached = false
	_eject_active = true
	_eject_t = 0.0
	_aa_lock_zone = -1
	_aa_lock_barrel = -1
	_aa_lock_t = 0.0
	_time = 0.0
	_tutorial_timer = 9.0
	_kill_beam_t = 0.0
	if _kill_beam != null and is_instance_valid(_kill_beam):
		_kill_beam.visible = false
	for i in 3:
		_wave_activated[i] = false
	# 复位 3 段防空激光状态
	for z: Dictionary in arena.get("aa_zones", []):
		_set_aa_zone_active(z, true)
	# 启动玩家零重力 6-DOF 模式：从船头实验室破口向船尾 (-Z) 与船背外侧 (+Y) 初始炸飞初速度
	var initial_vel := Vector3(0.0, 4.5, -24.0)
	player.set_zero_g(true, initial_vel, Basis.IDENTITY)
	cam.snap(arena)
	# 零重力与 Z/X Roll 教学提示
	var hud = get_parent().get("hud")
	if hud != null:
		hud.show_banner("零重力外层空间",
			"鼠标转向 · Z/X 滚转(Roll) · WASD+Shift 推进 · 空格 向上推进 · 摧毁桁架能量枢纽关闭防空激光", 5.5)
		hud.set_hint("Z / X 控制滚转(Roll) · WASD+Shift 推进器冲刺 · 空格 向上推进 · 左键攻击枢纽与敌机")


## 开场衔接演出：从第三关同款舷外气闸垂直向外 (+Y) 弹出至船背上空，避免任何出生穿模
func step_cinematic(real_dt: float) -> bool:
	if not _eject_active or player == null or player.rig == null or cam == null:
		return false
	_eject_t += real_dt
	var u := clampf(_eject_t / EJECT_DURATION, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - u, 3.0)
	var mouth: Vector3 = arena.get("airlock_mouth", player.rig.global_position)
	var eject_pos := mouth + Vector3(0.0, lerpf(2.0, 56.0, ease_out) * U, lerpf(0.0, -18.0, u * u) * U)
	# 弹出初期略微仰视深空，随后平滑俯转面向船尾方向 (-Z)
	var pitch := lerpf(0.75, -0.06, smoothstep(0.18, 0.92, u))
	var b := Basis(Vector3.RIGHT, pitch).orthonormalized()
	cam.zero_g_basis = b
	player.rig.global_transform = Transform3D(b * Basis.from_scale(player.rig.scale), eject_pos)
	cam.step(real_dt, arena)
	if Fx != null and u < 0.65:
		Fx.shake(0.28 * (1.0 - u))
	if _eject_t >= EJECT_DURATION:
		_eject_active = false
		player.zero_g_velocity = Vector3(0.0, 5.0, -22.0)
		state = "fight"
		state_t = 0.0
	return true


func _spawn_enemies() -> void:
	_hubs.clear()
	_wave_units = [[], [], []]
	_space_anchors.clear()
	_rng.seed = 20571130

	# 1. 生成 3 座桁架外伸式能量枢纽（纳入 enemies 以便近战刀身扫掠命中）
	var hub_specs: Array = arena.get("hub_specs", [])
	for i in hub_specs.size():
		var sp: Dictionary = hub_specs[i]
		var hub := EnergyHub.new()
		hub.name = "EnergyHub_%d" % i
		add_child(hub)
		hub.setup(i, sp["hub_pos"], sp["hull_anchor"], self, Callable(self, "_on_hub_destroyed"))
		_hubs.append(hub)
		enemies.append(hub)

	# 2. 为 Shard Phantom 生成三维空间瞬移锚点云（覆盖第 2、3 波空域的 3D 体积）
	for wave_z_m: float in [SpaceArena.WAVE2_Z_M, SpaceArena.WAVE3_Z_M]:
		var base_y := SpaceArena.dorsal_y_at_z_m(wave_z_m) + 58.0
		for ix in [-36.0, -14.0, 14.0, 36.0]:
			for iy in [-18.0, 6.0, 28.0]:
				for iz in [-28.0, 0.0, 28.0]:
					_space_anchors.append(Vector3(ix, base_y + iy, wave_z_m + iz) * U)
	arena["anchors"] = _space_anchors

	# 3. 第一波：3 Arc Sentinel（前三角形）+ 2 Wheel Sentry（后并排）= 瘦长轴对称五边形
	var w1_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE1_Z_M) + 56.0, SpaceArena.WAVE1_Z_M) * U
	var w1_arcs := [
		w1_c + Vector3(0.0, 0.0, 26.0) * U,      # 顶点（最前）
		w1_c + Vector3(-16.0, 4.0, 6.0) * U,     # 左前翼
		w1_c + Vector3(16.0, 4.0, 6.0) * U,      # 右前翼
	]
	var w1_wheels := [
		w1_c + Vector3(-13.0, -3.0, -24.0) * U,  # 后左并排
		w1_c + Vector3(13.0, -3.0, -24.0) * U,   # 后右并排
	]
	for p in w1_arcs:
		_wave_units[0].append(_spawn_arc(p))
	for p in w1_wheels:
		_wave_units[0].append(_spawn_wheel(p))

	# 第 2、3 波在玩家接近对应空域时按需生成，避免首帧同时构建 18 台高精度机甲造成加载卡顿


func _ensure_wave_spawned(wi: int) -> void:
	if not _wave_units[wi].is_empty():
		return
	if wi == 1:
		# 第二波：3 Arc Sentinel 在中间 + 2 Shard Phantom 与 2 Wheel Sentry（远程怪）围在四周
		var w2_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE2_Z_M) + 60.0, SpaceArena.WAVE2_Z_M) * U
		for p in [w2_c + Vector3(0.0, 0.0, 8.0) * U, w2_c + Vector3(-11.0, -2.0, -6.0) * U, w2_c + Vector3(11.0, 2.0, -6.0) * U]:
			_wave_units[1].append(_spawn_arc(p))
		for p in [w2_c + Vector3(-34.0, 12.0, 16.0) * U, w2_c + Vector3(34.0, -10.0, -16.0) * U]:
			_wave_units[1].append(_spawn_wheel(p))
		for p in [w2_c + Vector3(34.0, 12.0, 16.0) * U, w2_c + Vector3(-34.0, -10.0, -16.0) * U]:
			_wave_units[1].append(_spawn_phantom(p))
	elif wi == 2:
		# 第三波：2 刀客在中间 + 4 Shard Phantom 围在四周
		var w3_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE3_Z_M) + 64.0, SpaceArena.WAVE3_Z_M) * U
		for p in [w3_c + Vector3(-9.0, 0.0, 0.0) * U, w3_c + Vector3(9.0, 0.0, 0.0) * U]:
			_wave_units[2].append(_spawn_duelist(p))
		for p in [w3_c + Vector3(-34.0, 14.0, 22.0) * U, w3_c + Vector3(34.0, 14.0, 22.0) * U,
				w3_c + Vector3(-34.0, -12.0, -22.0) * U, w3_c + Vector3(34.0, -12.0, -22.0) * U]:
			_wave_units[2].append(_spawn_phantom(p))


func _spawn_arc(pos: Vector3) -> Node:
	var e := ArcMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.rig.global_position = pos
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在 Arc Sentinel 两侧
	e.space_thruster = SpaceThruster.attach_to(e.rig, [
		Vector3(-0.62, 0.74, 0.0),
		Vector3(0.62, 0.74, 0.0),
	], 0.72)
	enemies.append(e)
	return e


func _spawn_wheel(pos: Vector3) -> Node:
	var e := WheelMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.setup_sentry(0.0, 0.85)
	e.rig.global_position = pos
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在 Wheel Sentry 轮子两侧
	e.space_thruster = SpaceThruster.attach_to(e.rig.wheel_frame, [
		Vector3(-1.18, 1.32, 0.0),
		Vector3(1.18, 1.32, 0.0),
	], 1.32)
	enemies.append(e)
	archers.append(e)
	return e


func _spawn_duelist(pos: Vector3) -> Node:
	var e := DuelistMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.setup_duelist(player, [], AABB(), pos, 3.0)
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在刀客背上，且比其他怪大一号
	e.space_thruster = SpaceThruster.attach_to(e.rig.torso, [
		Vector3(0.0, 0.55, 0.58),
	], 1.45)
	enemies.append(e)
	return e


func _spawn_phantom(pos: Vector3) -> Node:
	var e := PhantomMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.global_position = pos
	e.rig.global_position = pos
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	enemies.append(e)
	return e


## 无限外层空间无空气墙，但严格阻止玩家与敌人穿透 3km 实心星舰外壳与舰桥
func constrain_player(_previous: Vector3) -> void:
	if player == null or player.rig == null or arena.is_empty():
		return
	var res: Dictionary = SpaceArena.resolve_hull_collision(
		player.rig.global_position, 2.60 * U, arena.get("hull_boxes", []))
	if bool(res["hit"]):
		var old_p: Vector3 = player.rig.global_position
		var new_p: Vector3 = res["pos"]
		var nrm: Vector3 = res["normal"]
		player.rig.global_position = new_p
		var delta := new_p - old_p
		player.rig.weapon_xf.origin += delta
		player._swing_cur_xf.origin += delta
		var vn: float = player.zero_g_velocity.dot(nrm)
		if vn < 0.0:
			player.zero_g_velocity -= nrm * vn * 1.15


func _clamp_enemy(enemy) -> void:
	if enemy == null or enemy.rig == null or String(enemy.get("kind")) == "hub" or arena.is_empty():
		return
	var res: Dictionary = SpaceArena.resolve_hull_collision(
		enemy.rig.global_position, 1.55 * U, arena.get("hull_boxes", []))
	if bool(res["hit"]):
		enemy.rig.global_position = res["pos"]
		if enemy.get("zero_g_vel") is Vector3:
			var nrm: Vector3 = res["normal"]
			var v: Vector3 = enemy.zero_g_vel
			var vn := v.dot(nrm)
			if vn < 0.0:
				enemy.zero_g_vel = v - nrm * vn * 1.15


## 太空视野畅通
func melee_clear(_a: Vector3, _b: Vector3) -> bool:
	return true


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	return cam.camera.is_position_in_frustum(enemy.center())


## Shard Phantom 3D 空间瞬移选点（从玩家附近 3D 锚点云中选取）
func choose_phase_point(enemy) -> int:
	if _space_anchors.is_empty() or player == null:
		return -1
	var ppos: Vector3 = player.rig.global_position
	var choices: Array[int] = []
	for i in _space_anchors.size():
		if i == enemy.anchor_index:
			continue
		var d := _space_anchors[i].distance_to(ppos)
		if d >= 10.0 * U and d <= 68.0 * U:
			choices.append(i)
	if choices.is_empty():
		return -1
	return choices[_rng.randi_range(0, choices.size() - 1)]


func _on_hub_destroyed(hub_idx: int) -> void:
	var zones: Array = arena.get("aa_zones", [])
	if hub_idx >= 0 and hub_idx < zones.size():
		_set_aa_zone_active(zones[hub_idx], false)
	var hud = get_parent().get("hud")
	if hud != null:
		hud.show_banner("防空阵列 #%d 已离线" % (hub_idx + 1),
			"能量枢纽已摧毁，可安全穿越该段防空空域", 3.0)


func _set_aa_zone_active(zone: Dictionary, active: bool) -> void:
	zone["active"] = active
	var beams: Array = zone.get("beams", [])
	for b in beams:
		if is_instance_valid(b):
			b.visible = active
	for l in zone.get("lights", []):
		if is_instance_valid(l):
			l.visible = active


func on_enemy_died(_e) -> void:
	# 本关通关条件为抵达船尾船坞（不因击杀完单个目标提前结束）
	pass


func step(dt: float, ctx: Dictionary) -> void:
	_time += dt
	state_t += dt

	# 仅激活距离玩家足够近的波次，避免全图 3km 怪同时从远端冲来
	var ppos: Vector3 = player.rig.global_position if player != null and player.rig != null else Vector3.ZERO
	var wave_z_m: Array = arena.get("wave_z_m", [])
	for wi in 3:
		if not _wave_activated[wi] and wi < wave_z_m.size():
			# 严格按枢纽进度门控：第 1 座枢纽未摧毁前绝不刷第 2 波，第 2 座未摧毁前绝不刷第 3 波
			if wi > 0 and (wi - 1) < _hubs.size() and is_instance_valid(_hubs[wi - 1]) and _hubs[wi - 1].alive:
				continue
			var wz := float(wave_z_m[wi]) * U
			if wi == 0 or absf(ppos.z - wz) < 340.0 * U:
				_ensure_wave_spawned(wi)
				_wave_activated[wi] = true

	# 更新枢纽与已激活波次敌人
	for hub in _hubs:
		if is_instance_valid(hub):
			hub.step(dt, ctx)
	for wi in 3:
		if not _wave_activated[wi]:
			continue
		for e in _wave_units[wi]:
			if is_instance_valid(e):
				e.step(dt, ctx)
				_clamp_enemy(e)

	# 流程状态切换
	match state:
		"intro":
			if state_t > 1.2:
				state = "fight"
				state_t = 0.0
		"clear":
			if state_t > 2.2:
				state = "finished"
				state_t = 0.0

	# 动态更新探照灯摆动、船尾推进器尾焰脉动、防空激光扫射与致死检测、船坞抵达检测
	_update_searchlights(ppos)
	_update_stern_thrusters()
	_update_aa_zones(ppos, dt)
	_update_dock_goal(ppos)
	_update_hud_status(ppos, dt)


func _update_searchlights(ppos: Vector3) -> void:
	for sl: Dictionary in arena.get("searchlights", []):
		var pivot: Node3D = sl["pivot"]
		if not is_instance_valid(pivot):
			continue
		var phase: float = sl["phase"]
		var spd: float = sl["speed"]
		var dist := pivot.global_position.distance_to(ppos)
		var target := pivot.global_position + Vector3(sin(_time * spd + phase) * 90.0 * U, 120.0 * U, cos(_time * spd * 0.7 + phase) * 90.0 * U)
		if dist < 420.0 * U:
			# 在玩家附近一定范围内来回扫动
			var sweep := Vector3(sin(_time * spd * 1.4 + phase) * 42.0 * U,
				cos(_time * spd * 1.1 + phase) * 28.0 * U,
				sin(_time * spd * 0.9 - phase) * 35.0 * U)
			target = ppos + sweep
		pivot.look_at(target, Vector3.UP)


func _update_stern_thrusters() -> void:
	var flick := 0.94 + 0.08 * sin(_time * 21.0) + 0.04 * cos(_time * 37.0)
	for pl: Dictionary in arena.get("stern_thrusters", []):
		var outer: Node3D = pl["outer"]
		var inner: Node3D = pl["inner"]
		if is_instance_valid(outer):
			outer.scale = Vector3(1.0, flick, 1.0)
		if is_instance_valid(inner):
			inner.scale = Vector3(1.0, flick * 1.03, 1.0)


func _update_aa_zones(ppos: Vector3, dt: float) -> void:
	if _kill_beam_t > 0.0:
		_kill_beam_t = maxf(0.0, _kill_beam_t - dt)
		if _kill_beam_t <= 0.0 and _kill_beam != null and is_instance_valid(_kill_beam):
			_kill_beam.visible = false

	var in_danger_zone := -1
	for z: Dictionary in arena.get("aa_zones", []):
		if not bool(z["active"]):
			continue
		var z_idx: int = int(z["index"])
		var z_min: float = float(z["z_min"])
		var z_max: float = float(z["z_max"])
		var barrels: Array = z.get("barrels", [])
		var muzzles: Array = z.get("muzzles", [])

		# 当玩家接近该防空区（180m 内）或进入区间时，重型防空炮管平滑旋转跟踪玩家（绝不瞬移）
		var near_zone := ppos.z <= z_max + 180.0 * U and ppos.z >= z_min - 120.0 * U
		if near_zone and player != null and player.alive:
			for bi in barrels.size():
				var br: Node3D = barrels[bi]
				if not is_instance_valid(br):
					continue
				var span := ppos - br.global_position
				if span.length_squared() < 1.0:
					continue
				var dir := span.normalized()
				var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
				var want_b := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, -PI * 0.5)
				var cur_q := br.global_transform.basis.orthonormalized().get_rotation_quaternion()
				var want_q := want_b.orthonormalized().get_rotation_quaternion()
				var rate := 11.0 if (ppos.z <= z_max and ppos.z >= z_min) else 3.2
				br.global_transform.basis = Basis(cur_q.slerp(want_q, 1.0 - exp(-rate * dt)))

		# 玩家闯入未断电防空区间：平滑转炮锁敌 0.32s 后发射无限长三层致命激光
		if player != null and player.alive and state == "fight" and ppos.z <= z_max and ppos.z >= z_min:
			in_danger_zone = z_idx
			if _aa_lock_zone != z_idx:
				_aa_lock_zone = z_idx
				_aa_lock_t = 0.0
				var best_bi := 0
				var best_d := INF
				for i in muzzles.size():
					if is_instance_valid(muzzles[i]):
						var m_node: Node3D = muzzles[i]
						var d: float = m_node.global_position.distance_squared_to(ppos)
						if d < best_d:
							best_d = d
							best_bi = i
				_aa_lock_barrel = best_bi
				Snd.play_at("ping", ppos, {"gain": 1.15, "rate": 1.45})
			_aa_lock_t += dt
			if _aa_lock_t >= AA_LOCK_DURATION:
				_fire_lethal_aa_laser(z, ppos, _aa_lock_barrel)
				_aa_lock_zone = -1
				_aa_lock_t = 0.0
			break
	if in_danger_zone < 0:
		_aa_lock_zone = -1
		_aa_lock_t = 0.0


func _fire_lethal_aa_laser(zone: Dictionary, ppos: Vector3, barrel_idx := 0) -> void:
	var muzzles: Array = zone.get("muzzles", [])
	var origin: Vector3 = muzzles[barrel_idx].global_position if barrel_idx < muzzles.size() and is_instance_valid(muzzles[barrel_idx]) else ppos - Vector3(0.0, 50.0 * U, 0.0)
	var span := ppos - origin
	var dist := maxf(span.length(), 0.1)
	var dir := span / dist
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var b := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, -PI * 0.5)
	if _kill_beam == null or not is_instance_valid(_kill_beam):
		_kill_beam = SpaceArena.build_layered_laser(self, SpaceArena.AA_BEAM_INF_LEN, 1.35 * U)
	_kill_beam.global_transform = Transform3D(b, origin)
	_kill_beam.visible = true
	_kill_beam_t = 0.85
	Snd.play_at("laser", ppos, {"gain": 1.6, "rate": 0.72})
	player.invuln = 0.0
	player.hurt(9999.0, -dir, "死于舰体防空激光阵列（未先摧毁对应能量枢纽）")


func _update_dock_goal(ppos: Vector3) -> void:
	if _dock_reached or player == null or not player.alive or state != "fight":
		return
	var dock_center: Vector3 = arena.get("dock_center", Vector3.ZERO)
	var dock_rad: float = float(arena.get("dock_radius", 46.0 * U))
	if ppos.distance_to(dock_center) <= dock_rad:
		_dock_reached = true
		state = "clear"
		state_t = 0.0
		var hud = get_parent().get("hud")
		if hud != null:
			hud.show_banner("已进入船尾三号船坞", "正在切入船坞内部……", 2.2)


func _update_hud_status(ppos: Vector3, dt: float) -> void:
	var hud = get_parent().get("hud")
	if hud == null:
		return
	if _tutorial_timer > 0.0:
		_tutorial_timer = maxf(0.0, _tutorial_timer - dt)
		return
	var dock_center: Vector3 = arena.get("dock_center", Vector3.ZERO)
	var dist_dock_m := int(roundf(ppos.distance_to(dock_center) * 0.547))
	var active_hub_idx := -1
	for i in _hubs.size():
		if is_instance_valid(_hubs[i]) and _hubs[i].alive:
			active_hub_idx = i
			break
	if active_hub_idx >= 0:
		var hub = _hubs[active_hub_idx]
		var pct := int(roundf(hub.hp / maxf(hub.max_hp, 0.001) * 100.0))
		var dist_hub_m := int(roundf(ppos.distance_to(hub.global_position) * 0.547))
		hud.set_hint("目标：摧毁防空能量枢纽 #%d（剩余 %d%% · 距离 %d m） | 距船尾船坞 %d m | Z/X 滚转"
			% [active_hub_idx + 1, pct, dist_hub_m, dist_dock_m])
	else:
		hud.set_hint("全部防空阵列已离线 · 沿船背飞向船尾推进器旁的船坞入口（距离 %d m） | Z/X 滚转" % dist_dock_m)
