extends "res://src/game/level.gd"
## 楼顶跑酷（rooftop_parkour）关卡控制器：
##   - 管理动态空中车流（RooftopTrafficManager）、LOD 流式刷新、雨夜雨丝跟随
##   - 分阶段波次：停车坪 3 Arc Sentinel -> S 形通道 4*(Shard+Arc) -> 过江红灯警车(1刀客+2Wheel)
##     -> 上城区 2 辆红灯警车(各 1刀客+1Wheel+2Sentinel) -> 目标蓝灯警车
##     -> 终局 3 辆红灯警车(两辆各 2Wheel+1Sentinel, 一辆 2刀客) -> 穿云登顶 260m 中心最高楼
##   - 完整实现玩家与敌人在移动悬浮车上的随行平动、高速防穿模及车顶边界约束

const U := 1.0 / 0.547

const ArcMob = preload("res://src/game/arc_encounter.gd")
const WheelMob = preload("res://src/game/wheel_encounter.gd")
const DuelistMob = preload("res://src/game/duelist_encounter.gd")
const PhantomMob = preload("res://src/game/shard_encounter.gd")
const TrafficManager = preload("res://rooftop_parkour/src/vehicles/traffic_manager.gd")

var traffic: TrafficManager = null
var _static_platform_count := -1
var _rng := RandomNumberGenerator.new()

# 波次状态与门控列表
var _wave_s_turn_spawned := false
var _wave_river_spawned := false
var _wave_uptown_spawned := false
var _blue_spawned := false
var _wave_final_spawned := false
var _ascent_unlocked := false
var _goal_reached := false

var _dynamic_enemies: Array = []
var _wave2_enemies: Array = []
var _wave3_enemies: Array = []
var _lod_tick := 0


func start_level() -> void:
	# 重生前清理动态懒加载波次的敌人，并恢复静态 platforms 长度避免重复追加
	if arena_node != null and is_instance_valid(arena_node):
		_clear_dynamic_enemies()
		if _static_platform_count >= 0 and arena.has("platforms"):
			var plats: Array = arena["platforms"]
			if plats.size() > _static_platform_count:
				plats.resize(_static_platform_count)
		if traffic != null and is_instance_valid(traffic):
			traffic.setup(arena)

	super.start_level()

	if _static_platform_count < 0 and arena.has("platforms"):
		_static_platform_count = (arena["platforms"] as Array).size()

	_wave_s_turn_spawned = false
	_wave_river_spawned = false
	_wave_uptown_spawned = false
	_blue_spawned = false
	_wave_final_spawned = false
	_ascent_unlocked = false
	_goal_reached = false
	_wave2_enemies.clear()
	_wave3_enemies.clear()
	_lod_tick = 0
	_rng.seed = 20261203

	# 确保高空楼顶出生时 rig.position.y 与 ground_height 严格对齐楼顶顶面
	var spawn_pos: Vector3 = arena["player_spawn"].origin
	player.rig.ground_height = spawn_pos.y
	player.rig.position = spawn_pos
	player.rig.vertical_velocity = 0.0
	player.rig.jump_state = "GROUND"
	player._last_platform = spawn_pos.y
	player._platform_grace = 0.16
	player._prev_rig_pos = spawn_pos

	if cam != null:
		cam.yaw = 0.0
		cam.pitch = -0.14
		cam.snap(arena)

	var hud = get_parent().get("hud")
	if hud != null:
		hud.set_hint("WASD 跑酷 · 空格二段跳 · Shift 冲刺 · 左键挥刀 · 右键弹反 · 沿楼顶与悬浮车流前进")


func _spawn_enemies() -> void:
	if traffic == null or not is_instance_valid(traffic):
		traffic = TrafficManager.new()
		traffic.name = "TrafficManager"
		add_child(traffic)
	_static_platform_count = (arena.get("platforms", []) as Array).size()
	traffic.setup(arena)

	# 第一栋楼为空；第二栋楼停车坪生成 3 个 Arc Sentinel（东、西、北三个方向）
	_spawn_parking_sentinels()


func _clear_dynamic_enemies() -> void:
	for e in _dynamic_enemies:
		enemies.erase(e)
		archers.erase(e)
		if is_instance_valid(e):
			e.queue_free()
	_dynamic_enemies.clear()
	_wave2_enemies.clear()
	_wave3_enemies.clear()


func _spawn_parking_sentinels() -> void:
	var pc: Vector3 = arena.get("parking_center", Vector3(0.0, 75.0 * U, -39.0 * U))
	var deck_y: float = 75.0 * U
	var rect := Rect2(-6.1 * U, -44.2 * U, 12.2 * U, 10.4 * U)
	# 玩家从南侧 (Z = -33m) 跳入南半侧中心附近，东(右)、西(左)、北(前)三方向各站 1 个
	var specs := [
		{"pos": Vector3(0.0, deck_y, pc.z - 4.2 * U), "yaw": 0.0},
		{"pos": Vector3(5.0 * U, deck_y, pc.z), "yaw": -PI * 0.5},
		{"pos": Vector3(-2.3 * U, deck_y, pc.z - 2.6 * U), "yaw": PI * 0.35},
	]
	for sp in specs:
		var e := _spawn_static_arc(sp["pos"], sp["yaw"], rect, deck_y)
		enemies.append(e)


func _spawn_static_arc(pos: Vector3, yaw: float, rect: Rect2, floor_y: float) -> Node:
	var e := ArcMob.new()
	e.level = self
	add_child(e)
	e.rig.global_position = pos
	e.rig.rotation.y = yaw
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.use_ground_routes(
		Callable(self, "_static_rect_move").bind(rect, floor_y),
		Callable(self, "_static_rect_floor").bind(floor_y),
		Callable()
	)
	return e


func _static_rect_move(from: Vector3, goal: Vector3, rect: Rect2, floor_y: float) -> Vector3:
	var nx := clampf(goal.x, rect.position.x, rect.end.x)
	var nz := clampf(goal.z, rect.position.y, rect.end.y)
	var p := Vector3(nx, floor_y, nz)
	return Hit.resolve_circles(p, 1.1, arena.get("cover", []), floor_y)


func _static_rect_floor(_at: Vector3, floor_y: float) -> float:
	return floor_y


# ============================================================================
# 懒加载波次触发与怪物生成
# ============================================================================

func _step_wave_spawns(ppos: Vector3) -> void:
	# 1. 第三栋楼 S 形通道：每个转弯处 1 Shard Phantom + 1 Arc Sentinel
	if not _wave_s_turn_spawned and ppos.z < -72.0 * U:
		_wave_s_turn_spawned = true
		_spawn_s_turn_wave()

	# 2. 过江阶段：进入第三栋楼北段或接近北缘时，生成过江红灯警车（1 刀客 + 2 Wheel）
	if not _wave_river_spawned and ppos.z < -160.0 * U:
		_wave_river_spawned = true
		var r_car = traffic.spawn_river_police(ppos)
		if r_car != null:
			_spawn_car_duelist(r_car, Vector3(0.0, 0.0, 1.8 * U))
			_spawn_car_wheel(r_car, Vector3(-1.1 * U, 0.0, -1.6 * U), 0.75)
			_spawn_car_wheel(r_car, Vector3(1.1 * U, 0.0, -1.6 * U), 1.15)

	# 3. 上城区 60m 主回路（第 2 波）：2 辆红灯警车，每辆 1刀客(后+Z) + 1Wheel(中) + 2Sentinel(前-Z)
	if not _wave_uptown_spawned and ppos.z < -1880.0 * U:
		_wave_uptown_spawned = true
		var u_cars: Array = traffic.spawn_uptown_police_pair()
		for car in u_cars:
			_wave2_enemies.append(_spawn_car_duelist(car, Vector3(0.0, 0.0, 2.1 * U)))
			_wave2_enemies.append(_spawn_car_wheel(car, Vector3(0.0, 0.0, 0.0), 0.9))
			_wave2_enemies.append(_spawn_car_arc(car, Vector3(-1.1 * U, 0.0, -2.1 * U)))
			_wave2_enemies.append(_spawn_car_arc(car, Vector3(1.1 * U, 0.0, -2.1 * U)))

	# 4. 第 2 波全灭后才生成目标蓝灯警车切入主车流
	if _wave_uptown_spawned and not _blue_spawned and _all_dead(_wave2_enemies):
		_blue_spawned = true
		traffic.spawn_target_blue_police(ppos)
		var hud = get_parent().get("hud")
		if hud != null:
			hud.show_banner("Aethel 出行", "您的网约车已经赶到,车体闪烁蓝灯,请即时上车,Aethel伴您出行", 6.0)

	# 5. 玩家跳上蓝灯警车后触发第 3 波：最后 3 辆红灯警车
	if _blue_spawned and not _wave_final_spawned:
		var on_blue: bool = traffic.is_player_on_blue_police(ppos)
		var b_state: int = traffic.get_blue_police_state()
		if on_blue or b_state == TrafficManager.BluePoliceState.LOOP_HIGH_95M:
			_wave_final_spawned = true
			var f_cars: Array = traffic.spawn_final_wave_police()
			for i in f_cars.size():
				var car = f_cars[i]
				if i < 2:
					# 前两辆：2 Wheel + 1 Sentinel
					_wave3_enemies.append(_spawn_car_arc(car, Vector3(0.0, 0.0, -2.1 * U)))
					_wave3_enemies.append(_spawn_car_wheel(car, Vector3(-1.1 * U, 0.0, 1.4 * U), 0.8))
					_wave3_enemies.append(_spawn_car_wheel(car, Vector3(1.1 * U, 0.0, 1.4 * U), 1.25))
				else:
					# 第 3 辆：2 刀客
					_wave3_enemies.append(_spawn_car_duelist(car, Vector3(-1.0 * U, 0.0, 0.9 * U)))
					_wave3_enemies.append(_spawn_car_duelist(car, Vector3(1.0 * U, 0.0, -0.9 * U)))

	# 6. 第 3 波全灭后才解锁蓝灯警车穿云登顶
	if _wave_final_spawned and not _ascent_unlocked and _all_dead(_wave3_enemies):
		_ascent_unlocked = true
		traffic.unlock_final_ascent()
		var hud = get_parent().get("hud")
		if hud != null:
			hud.show_banner("防线已肃清 · 穿云登顶", "蓝灯警车正穿云飞往 260m 中心最高楼，停靠后登上顶楼平台", 4.0)


func _spawn_s_turn_wave() -> void:
	var turns: Array = arena.get("s_turn_points", [])
	if turns.is_empty():
		return
	# 第三栋楼 S 形通道：保留 4 个转弯主锚点，并沿避开空调/太阳能板/天线掩体的安全走道补充 12 个辅助瞬移点
	var anchors: Array = arena.get("anchors", [])
	anchors.clear()
	for tp in turns:
		anchors.append(tp)
	var b3_cover: Array = arena.get("cover", [])
	var extra_b3_m := [
		Vector3(19.5, 76.5, -106.0), Vector3(14.5, 76.5, -110.0), Vector3(24.2, 76.5, -110.0),
		Vector3(19.5, 76.5, -127.5), Vector3(14.5, 76.5, -127.5), Vector3(24.2, 76.5, -127.5),
		Vector3(19.5, 76.5, -147.0), Vector3(14.5, 76.5, -147.0), Vector3(24.2, 76.5, -147.0),
		Vector3(19.5, 76.5, -163.5), Vector3(15.0, 76.5, -163.5), Vector3(24.0, 76.5, -176.0),
	]
	for pm in extra_b3_m:
		var wp: Vector3 = pm * U
		var clear := true
		for c in b3_cover:
			var cc: Vector3 = c["c"]
			var cr: float = float(c["r"])
			var cy0: float = float(c.get("y0", 0.0))
			var ch: float = float(c.get("h", 4.0))
			if wp.y >= cy0 - 1.0 and wp.y <= cy0 + ch + 1.0:
				if Vector2(wp.x - cc.x, wp.z - cc.z).length() < cr + 1.8:
					clear = false
					break
		if clear:
			anchors.append(wp)
	arena["anchors"] = anchors

	var b3_rect := Rect2(12.8 * U, -179.5 * U, 13.4 * U, 78.0 * U)
	var b3_y: float = 76.5 * U
	for i in turns.size():
		var tp: Vector3 = turns[i]
		var arc_pos := tp + Vector3(0.0, 0.0, 1.6 * U)
		arc_pos.x = clampf(arc_pos.x, b3_rect.position.x, b3_rect.end.x)
		arc_pos.z = clampf(arc_pos.z, b3_rect.position.y, b3_rect.end.y)
		var arc := _spawn_static_arc(arc_pos, 0.0, b3_rect, b3_y)
		enemies.append(arc)
		_dynamic_enemies.append(arc)

		var ph := PhantomMob.new()
		ph.level = self
		ph.anchor_index = i
		add_child(ph)
		var ph_pos: Vector3 = tp + Vector3(0.0, 0.0, -1.4 * U)
		ph.global_position = ph_pos
		if ph.rig != null:
			ph.rig.global_position = ph_pos
			ph.spawn_rig_xf = ph.rig.transform
		ph.spawn_xf = ph.global_transform
		enemies.append(ph)
		_dynamic_enemies.append(ph)


func _car_local_to_world(car, local_off: Vector3) -> Vector3:
	var world_off := local_off.rotated(Vector3.UP, car.yaw_rad)
	return Vector3(car.pos_u.x + world_off.x, car.pos_u.y + car.deck_y_u, car.pos_u.z + world_off.z)


func _spawn_car_arc(car, local_off: Vector3) -> Node:
	var e := ArcMob.new()
	e.level = self
	add_child(e)
	var pos := _car_local_to_world(car, local_off)
	e.rig.global_position = pos
	e.rig.rotation.y = car.yaw_rad
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"host_car", car)
	e.use_ground_routes(
		Callable(self, "_car_enemy_move").bind(e, 0.65 * U),
		Callable(self, "_car_enemy_floor").bind(e),
		Callable()
	)
	enemies.append(e)
	_dynamic_enemies.append(e)
	return e


func _spawn_car_wheel(car, local_off: Vector3, delay: float) -> Node:
	var e := WheelMob.new()
	e.level = self
	add_child(e)
	e.setup_sentry(car.yaw_rad, delay)
	var pos := _car_local_to_world(car, local_off)
	e.rig.global_position = pos
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"host_car", car)
	# 必须覆盖 setup_sentry 自动绑定的静态导航回调
	e._ground_roll = Callable(self, "_car_enemy_move").bind(e, 0.72 * U)
	e.rig.support_ground = Callable(self, "_car_duelist_floor").bind(e)
	enemies.append(e)
	archers.append(e)
	_dynamic_enemies.append(e)
	return e


func _spawn_car_duelist(car, local_off: Vector3) -> Node:
	var e := DuelistMob.new()
	e.level = self
	add_child(e)
	var pos := _car_local_to_world(car, local_off)
	e.setup_duelist(player, [], AABB(), pos, 1.0)
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"host_car", car)
	e.rig.ground_sampler = Callable(self, "_car_duelist_floor").bind(e)
	enemies.append(e)
	_dynamic_enemies.append(e)
	return e


func _all_dead(list: Array) -> bool:
	if list.is_empty():
		return false
	for e in list:
		if is_instance_valid(e) and bool(e.get("alive")):
			return false
	return true


# ============================================================================
# 移动警车车顶敌人回调与随车平移
# ============================================================================

func _clamp_to_car_deck(pos: Vector3, car, margin_u: float) -> Vector3:
	var top_y: float = car.pos_u.y + car.deck_y_u
	var rel := Vector3(pos.x - car.pos_u.x, 0.0, pos.z - car.pos_u.z).rotated(Vector3.UP, -car.yaw_rad)
	var lim_x := maxf(0.15, car.half_x_u - margin_u)
	var lim_z := maxf(0.15, car.half_z_u - margin_u)
	rel.x = clampf(rel.x, -lim_x, lim_x)
	rel.z = clampf(rel.z, -lim_z, lim_z)
	var back := rel.rotated(Vector3.UP, car.yaw_rad)
	return Vector3(car.pos_u.x + back.x, top_y, car.pos_u.z + back.z)


func _car_enemy_move(_from: Vector3, goal: Vector3, enemy, margin_u: float) -> Vector3:
	var car = (enemy.get_meta(&"host_car") if enemy.has_meta(&"host_car") else null) if enemy != null else null
	if car == null:
		return goal
	return _clamp_to_car_deck(goal, car, margin_u)


func _car_enemy_floor(_at: Vector3, enemy) -> float:
	var car = (enemy.get_meta(&"host_car") if enemy.has_meta(&"host_car") else null) if enemy != null else null
	if car == null:
		return 0.0
	return car.pos_u.y + car.deck_y_u


func _car_duelist_floor(_at: Vector3, _ceiling: float, enemy) -> float:
	return _car_enemy_floor(_at, enemy)


func _carry_car_enemies() -> void:
	for e in _dynamic_enemies:
		if not is_instance_valid(e) or not bool(e.get("alive")) or e.rig == null:
			continue
		var car = (e.get_meta(&"host_car") if e.has_meta(&"host_car") else null)
		if car == null:
			continue
		var delta: Vector3 = car.frame_delta_u
		if delta.is_zero_approx():
			continue
		e.rig.global_position += delta
		var ekind: String = String(e.get("kind"))
		if ekind == "mob":
			e._blade_prev.origin += delta
			e._blade_now.origin += delta
		elif ekind == "archer":
			e._locked_position += delta
			e._locked_turret.origin += delta
			if e.beam != null and is_instance_valid(e.beam):
				e.beam.global_position += delta
				e.beam.start += delta
				e.beam.end += delta
		elif ekind == "duelist":
			e._pace_center += delta
			if e.sequence != null and not e.sequence.dash.is_empty() and e.sequence.dash.has("end"):
				e.sequence.dash["end"] = (e.sequence.dash["end"] as Vector3) + delta


func _clamp_enemy(enemy) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.rig == null:
		return
	var car = (enemy.get_meta(&"host_car") if enemy.has_meta(&"host_car") else null)
	if car != null:
		var ekind: String = String(enemy.get("kind"))
		var margin := 0.80 * U if ekind == "duelist" else (0.72 * U if ekind == "archer" else 0.65 * U)
		enemy.rig.global_position = _clamp_to_car_deck(enemy.rig.global_position, car, margin)
		return
	# 静态平台（停车坪 / S 通道）不做全局 bounds 夹紧，各自回调已限制范围


func melee_clear(a: Vector3, b: Vector3) -> bool:
	# 校验屋顶空调/太阳能板/天线塔等圆形掩体是否遮挡视线与弹道
	var seg := Vector2(b.x - a.x, b.z - a.z)
	var seg_len_sq := seg.length_squared()
	if seg_len_sq < 0.0001:
		return true
	var min_y := minf(a.y, b.y)
	var max_y := maxf(a.y, b.y)
	for c in arena.get("cover", []):
		var cy0: float = float(c.get("y0", 0.0))
		var ch: float = float(c.get("h", 4.0))
		if max_y < cy0 or min_y > cy0 + ch:
			continue
		var cc: Vector3 = c["c"]
		var r: float = float(c["r"]) * 0.85
		var ac := Vector2(cc.x - a.x, cc.z - a.z)
		var t := clampf(ac.dot(seg) / seg_len_sq, 0.0, 1.0)
		var closest := Vector2(a.x, a.z) + seg * t
		if closest.distance_squared_to(Vector2(cc.x, cc.z)) < r * r:
			return false
	return true


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	var cpos: Vector3 = enemy.center()
	if not cam.camera.is_position_in_frustum(cpos):
		return false
	return melee_clear(cam.camera.global_position, cpos)


func choose_phase_point(enemy) -> int:
	var anchors: Array = arena.get("anchors", [])
	if anchors.is_empty() or player == null or player.rig == null:
		return -1
	var ppos: Vector3 = player.rig.global_position
	# 玩家离开第三栋楼屋顶（如已跳上悬浮车过江）后，楼顶 Shard Phantom 不再无意义瞬移
	if absf(ppos.y - 76.5 * U) > 16.0 * U or ppos.z < -195.0 * U:
		return -1
	var clear_choices: Array[int] = []
	var any_choices: Array[int] = []
	for i in anchors.size():
		if i == int(enemy.anchor_index):
			continue
		var at: Vector3 = anchors[i]
		var dist := at.distance_to(ppos)
		if dist < 4.0 or dist > 42.0:
			continue
		var occupied := false
		for other in enemies:
			if other == enemy or not is_instance_valid(other) or not bool(other.get("alive")):
				continue
			if other.get("anchor_index") == i or other.get("_destination") == i:
				occupied = true
				break
			if other.ground_position().distance_to(at) < 2.8:
				occupied = true
				break
		if occupied:
			continue
		any_choices.append(i)
		if melee_clear(at + Vector3.UP * 2.2, ppos + Vector3.UP * 1.8):
			clear_choices.append(i)
	var choices: Array[int] = clear_choices if not clear_choices.is_empty() else any_choices
	if choices.is_empty():
		return -1
	return enemy.pick_behind_anchor(choices) if enemy.has_method("pick_behind_anchor") else choices[_rng.randi_range(0, choices.size() - 1)]


func on_enemy_died(_e) -> void:
	# 通关条件为登上 260m 中心最高楼目标区域，不因中途杀怪提前结束
	pass


# ============================================================================
# 玩家动态悬浮车随行与高速防穿模
# ============================================================================

func _find_supporting_car(pos: Vector3, vel_y: float):
	if traffic == null:
		return null
	var best_car = null
	var best_h := -INF
	for car in traffic.get_all_rideable_cars():
		var plat: Dictionary = arena["platforms"][car.plat_idx]
		var hx: float = float(plat["hx"]) + 0.6
		var hz: float = float(plat["hz"]) + 0.6
		# 优先用本帧移动前的 prev_pos_u 判定（确保蓝灯警车急速爬升/切入高空回路时不脱脚）
		var prev_top: float = car.prev_pos_u.y + car.deck_y_u
		var on_prev := absf(pos.x - car.prev_pos_u.x) <= hx and absf(pos.z - car.prev_pos_u.z) <= hz \
			and pos.y >= prev_top - 0.45 and pos.y <= prev_top + 0.45
		var cur_top: float = car.pos_u.y + car.deck_y_u
		var on_cur := absf(pos.x - car.pos_u.x) <= hx and absf(pos.z - car.pos_u.z) <= hz \
			and pos.y >= cur_top - 0.45 and pos.y <= cur_top + 0.45
		if vel_y <= 0.0 and (on_prev or on_cur) and cur_top > best_h:
			best_h = cur_top
			best_car = car
	return best_car


static func _push_out_solid_boxes(pos: Vector3, radius: float, height: float, boxes: Array) -> Vector3:
	var p := pos
	for box: AABB in boxes:
		if p.y >= box.end.y - 0.15 or p.y + height <= box.position.y + 0.05:
			continue
		var cx := clampf(p.x, box.position.x, box.end.x)
		var cz := clampf(p.z, box.position.z, box.end.z)
		var dx := p.x - cx
		var dz := p.z - cz
		var d2 := dx * dx + dz * dz
		if d2 >= radius * radius:
			continue
		if d2 > 1e-6:
			var d := sqrt(d2)
			var push := (radius - d) / d
			p.x += dx * push
			p.z += dz * push
		else:
			# 中心已落入 AABB 内：沿最短轴推出
			var pen_l := p.x - box.position.x
			var pen_r := box.end.x - p.x
			var pen_f := p.z - box.position.z
			var pen_b := box.end.z - p.z
			var m := minf(minf(pen_l, pen_r), minf(pen_f, pen_b))
			if m == pen_l:
				p.x = box.position.x - radius
			elif m == pen_r:
				p.x = box.end.x + radius
			elif m == pen_f:
				p.z = box.position.z - radius
			else:
				p.z = box.end.z + radius
	return p


func constrain_player(previous: Vector3) -> void:
	if player == null or not player.alive or player.rig == null:
		return
	var rig = player.rig
	var before: Vector3 = rig.position
	var p: Vector3 = before

	# 1. 解析圆形掩体（空调外机、楼梯间、太阳能板、天桥/停车坪障碍）
	var cov: Array = arena.get("cover", [])
	if not cov.is_empty():
		p = Hit.resolve_circles(p, 1.1, cov, p.y)

	# 2. 解析实体挡墙/锁着的玻璃门/女儿墙/护栏 AABB
	var sboxes: Array = arena.get("solid_boxes", [])
	if not sboxes.is_empty():
		p = _push_out_solid_boxes(p, 1.1, 3.8, sboxes)

	# 3. 高速下落防穿模：对全部静态楼顶 + 移动悬浮车做垂直扫掠着陆截停
	if rig.vertical_velocity <= 0.0:
		var best_y := -INF
		for plat in arena.get("platforms", []):
			var c: Vector3 = plat["c"]
			var top_y: float = float(plat["h"])
			var margin := 0.0 if bool(plat.get("strict", false)) else 0.6
			var hx: float = float(plat["hx"]) + margin
			var hz: float = float(plat["hz"]) + margin
			if absf(p.x - c.x) <= hx and absf(p.z - c.z) <= hz:
				if previous.y >= top_y - 0.15 and p.y < top_y and top_y > best_y:
					best_y = top_y
		if best_y > -INF * 0.5:
			p.y = best_y
			rig.ground_height = best_y
			rig.vertical_velocity = 0.0
			if rig.jump_state == "AIR":
				rig.jump_state = "LANDING"
				rig.jump_t = 0.0

	if not p.is_equal_approx(before):
		var corr := p - before
		rig.position = p
		rig.weapon_xf.origin += corr
		player._swing_cur_xf.origin += corr


# ============================================================================
# 帧循环：车流、玩家乘车携带、LOD 流式、雨丝跟随、深渊与通关判定
# ============================================================================

func step(dt: float, ctx: Dictionary) -> void:
	var ppos: Vector3 = player.rig.global_position if player != null and player.rig != null else Vector3.ZERO

	# 1. 更新悬浮车流、漂浮船只与雨丝跟随
	if traffic != null and is_instance_valid(traffic):
		traffic.step(dt, ppos)
		_carry_car_enemies()

		# 若玩家站在移动悬浮车上，执行随车平动
		if player != null and player.alive and player.rig != null:
			var rig = player.rig
			if rig.jump_state in ["GROUND", "LANDING"]:
				var ride_car = _find_supporting_car(rig.position, rig.vertical_velocity)
				if ride_car != null:
					var delta: Vector3 = ride_car.frame_delta_u
					var top_y: float = ride_car.pos_u.y + ride_car.deck_y_u
					rig.position += delta
					rig.weapon_xf.origin += delta
					player._swing_cur_xf.origin += delta
					player._prev_rig_pos += delta
					if rig.jump_state == "GROUND":
						rig.position.y = top_y
						rig.ground_height = top_y

	var uptown: Dictionary = arena.get("uptown_river", {})
	if uptown.has("step_boats"):
		(uptown["step_boats"] as Callable).call(dt)

	_lod_tick += 1
	if _lod_tick % 4 == 0:
		var far_builder = arena.get("downtown_far", null)
		if far_builder != null and is_instance_valid(far_builder):
			far_builder.update_lod(ppos)
		if uptown.has("update_lod"):
			(uptown["update_lod"] as Callable).call(ppos)

	var rain_node: Node3D = arena.get("rain_node", null)
	if rain_node != null and is_instance_valid(rain_node):
		rain_node.global_position = ppos + Vector3(0.0, 10.0, 0.0)

	# 2. 按进度懒加载各波次怪物
	if state == "fight":
		_step_wave_spawns(ppos)

	# 3. 基类推进所有已激活敌人与状态机
	super.step(dt, ctx)

	# 4. 坠落深渊致死判定
	var kill_y: float = float(arena.get("fall_kill_y", -45.0 * U))
	if state == "fight" and player != null and player.alive and player.rig != null:
		if player.rig.global_position.y < kill_y:
			player.invuln = 0.0
			player.hp = 0.0
			player.hurt(9999.0, Vector3.UP, "坠落霓虹城市深渊")
			return

	# 5. 登顶 260m 中心最高楼目标区域通关判定
	if not _goal_reached and state == "fight" and player != null and player.alive:
		var goal_c: Vector3 = arena.get("goal_center", Vector3(0.0, 260.0 * U, -3500.0 * U))
		var goal_r: float = float(arena.get("goal_radius_u", 25.0 * U))
		var horiz := Vector2(ppos.x - goal_c.x, ppos.z - goal_c.z).length()
		if horiz <= goal_r and absf(ppos.y - goal_c.y) <= 4.5 * U:
			_goal_reached = true
			state = "clear"
			state_t = 0.0
			var hud = get_parent().get("hud")
			if hud != null:
				hud.show_banner("已登顶中心大厦", "夜雨楼顶跑酷完成", 2.4)
