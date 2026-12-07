extends Node3D
## DeathField —— 关卡级死亡物理管理器（requirement #5/#6/#7）。
##
## 由每个 level 模块在 start_level 里 `DeathField.install(self)`：
##   * arena → StaticBody3D：walls 段 / cover 圆柱 / platforms 台板 /
##     solids+walkables AABB / 主地面薄板（layer 1，世界几何）。
##   * 击杀入口 `enemy_died(enemy, info)`：DeathFracture 模板化切割 +
##     PinJoint ragdoll + 冲量；旧的 Knockdown/Wreckage 路径不再触发。
##   * 碎块管理：layer 1<<8，世界封顶 300 个体（FIFO 回收最老的，
##     连同其 PinJoint），重生时全部清掉并还原被隐藏的 rig 网格。
##   * 推挤体：玩家 + 每个活敌人一根 AnimatableBody3D 胶囊
##     （layer 1<<9，碎块 mask 含它；它自己 mask=0 不被任何东西挡），
##     sync_to_physics 让"被挤开"带真实动量。
##   * F7：发现 /root/TurnSession.body_debug_view() 变化时自动登记
##     body provider（0.5s 刷新画橙线框）。

const Fracture = preload("res://core/death_fracture.gd")

const DEBRIS_LAYER := 1 << 8
const PUSHER_LAYER := 1 << 9
const WORLD_LAYER := 1
const DEBRIS_CAP := 120           # 同时参与物理模拟的碎屑上限
const FROZEN_CAP := 900           # 冻结静态残骸上限（几乎到不了才会真正回收）
const WALL_THICK := 0.45
const FLOOR_THICK := 0.6
const PLATFORM_THICK := 0.5

var _level: Node
var _arena_node: Node3D
var _statics: Node3D
var _debris: Node3D
var _pushers: Node3D
var _live: Array = []                 # 还在模拟的 RigidBody3D FIFO（含整块+碎块）
var _frozen_bodies: Array = []        # 冻结成静态的残骸 FIFO（永不消失，只等清场）
var _joints: Array = []               # {joint, a, b, born_t}
var _frozen := {}                     # enemy -> {"rig","hidden":[[node,vis]]}
var _pusher_map := {}                 # owner(Node) -> AnimatableBody3D
var _bound_view: Node3D
var _report: Dictionary = {}
var _warm_queue: Array = []           # 待预处理的敌人（spawn 后逐帧摊销）
var _pool_chunks: Array = []          # 可复用的盒体碎块刚体（击杀零 new）
var _pool_whole := {}                 # part_key -> [整块刚体]（形状随模板绑定）
const POOL_CHUNK_TARGET := 96         # 池化碎块体数量（覆盖连续多次击杀的预算）
var _pusher_sync_tick := 0
var _pusher_last_enemy_count := -1
var _session_node: Node = null
var _shader_warm_root: Node3D = null
var _shader_warm_frames := 0
var _shader_warm_mats := {}
static var _finale_shader: Shader = null

var use_wave_death_cg: bool = false
var _next_finale_token: int = 1
var _finale_kills: Dictionary = {}
var _pending_enemy_to_token: Dictionary = {}
var _recent_enemy_bodies: Dictionary = {}
var _car_deck_proxies: Dictionary = {}


## ================================================================ 安装
static func install(level: Node) -> Node3D:
	var field := _ensure_field(level)
	field.call("reset")
	return field


static func install_async(level: Node, loading: Node = null) -> Node3D:
	var field := _ensure_field(level)
	await field.call("reset_async", loading)
	return field


static func _ensure_field(level: Node) -> Node3D:
	var field: Node3D = null
	for c in level.get_children():
		if c != null and c.get_script() == load("res://core/death_field.gd"):
			field = c
			break
	if field == null:
		field = new()
		field.name = "DeathField"
		level.add_child(field)
	level.set_meta(&"death_field", field)
	return field


static func find(level: Node) -> Node3D:
	if level == null or not is_instance_valid(level):
		return null
	var f: Variant = level.get_meta(&"death_field", null)
	if f != null and is_instance_valid(f):
		return f
	return null


## 敌人侧的统一入口：返回 true 表示新死亡系统已接管（旧 knockdown 不走）。
static func try_kill(enemy: Node, info := {}) -> bool:
	var lvl: Node = enemy.get("level")
	var field := find(lvl)
	if field == null or enemy.get_meta(&"death_done", false):
		return false
	enemy.set_meta(&"death_done", true)
	field.enemy_died(enemy, info)
	return true


## ================================================================ 复位
func reset() -> void:
	_reset_begin()
	var pl_node: Node = _level.get("player")
	if pl_node != null and is_instance_valid(pl_node) and pl_node.get("rig") != null and pl_node.get("rig").has_method("hit_parts"):
		pl_node.get("rig").hit_parts()
	for e in _level.get("enemies") if _level.get("enemies") is Array else []:
		if e != null and is_instance_valid(e):
			e.set_meta(&"death_done", false)
			if e.has_method("hit_parts"):
				e.hit_parts()
			if e.get("rig") != null:
				var t := Fracture.prepare(e, e.get("rig"))
				prime_template(t, 1)
	for i in POOL_CHUNK_TARGET - _pool_chunks.size():
		_pool_chunks.append(_make_chunk())


func reset_async(loading: Node = null) -> void:
	_reset_begin()
	var tree := get_tree()
	if tree != null:
		await tree.process_frame
	var pl_node: Node = _level.get("player")
	if pl_node != null and is_instance_valid(pl_node) and pl_node.get("rig") != null and pl_node.get("rig").has_method("hit_parts"):
		pl_node.get("rig").hit_parts()
	var slice_t0 := Time.get_ticks_usec()
	var enemy_list: Array = _level.get("enemies") if _level.get("enemies") is Array else []
	for e in enemy_list:
		if e != null and is_instance_valid(e):
			e.set_meta(&"death_done", false)
			if e.has_method("hit_parts"):
				e.hit_parts()
			if e.get("rig") != null:
				var t := Fracture.prepare(e, e.get("rig"))
				prime_template(t, 1)
		if tree != null and (Time.get_ticks_usec() - slice_t0) > 8000:
			if is_instance_valid(loading):
				loading.call("set_stage", "正在预热破坏物理", 0.77)
			await tree.process_frame
			slice_t0 = Time.get_ticks_usec()
	var needed := maxi(0, POOL_CHUNK_TARGET - _pool_chunks.size())
	for i in needed:
		_pool_chunks.append(_make_chunk())
		if tree != null and ((i + 1) % 16 == 0):
			await tree.process_frame


func _reset_begin() -> void:
	# 重开/切关：终局演出必须收尾，否则慢放会残留到下一局。
	if _finale > 0.0:
		_end_finale()
	_finale_done = false
	_kill_ms = -1
	_finale_kills.clear()
	_pending_enemy_to_token.clear()
	_recent_enemy_bodies.clear()
	_clear_car_deck_proxies()
	_level = get_parent()
	if _statics == null:
		_statics = Node3D.new()
		_statics.name = "Statics"
		add_child(_statics)
		_debris = Node3D.new()
		_debris.name = "Debris"
		add_child(_debris)
		_pushers = Node3D.new()
		_pushers.name = "Pushers"
		add_child(_pushers)
	# 重生：清碎块（回池不销毁）、解冻 rig（respawn 的敌人下一帧会重摆姿态）。
	for e in _frozen.keys():
		_unfreeze(e)
	_frozen.clear()
	for b in _live:
		if is_instance_valid(b):
			_checkin(b)
	_live.clear()
	for b in _frozen_bodies:
		if not is_instance_valid(b):
			continue
		if b is RigidBody3D:
			_checkin(b)
		else:
			b.free()   # 合并的 StaticBody 不进池，直接释放
	_frozen_bodies.clear()
	for j in _joints:
		if is_instance_valid(j["joint"]):
			j["joint"].queue_free()
	_joints.clear()
	# arena 重建过才重做静态体；同一场景重生直接复用。
	var arena: Dictionary = _level.get("arena")
	var node: Node3D = _level.get("arena_node")
	if node != _arena_node or _statics.get_child_count() == 0:
		_arena_node = node
		for c in _statics.get_children():
			c.queue_free()
		if arena is Dictionary:
			_build_statics(arena)
	# 推挤体：活着的对象各一根胶囊。
	_sync_pushers(true)
	# 预热：reset() 运行在 start_level 内（加载遮罩/暂停期），同步排空
	# 队列而不是摊到战斗帧——同型敌人的切割几何已按 rig 签名共享
	# （death_fracture._geo），第二只起只做轻绑定，排空总耗 ≈ 每类型一次。
	_warm_queue.clear()


## ================================================================ 静态体
var _static_body: StaticBody3D


func _build_statics(arena: Dictionary) -> void:
	_static_body = _new_static()
	_static_body.name = "ArenaStatic"
	_statics.add_child(_static_body)
	var bounds: AABB = arena.get("bounds", AABB())
	var floor_y := float(arena.get("floor_y", 0.0))
	# 主地面：bounds xz 的一薄板。
	if bounds.size.x > 0.1:
		_add_box(Vector3(bounds.position.x + bounds.size.x * 0.5,
				floor_y - FLOOR_THICK * 0.5,
				bounds.position.z + bounds.size.z * 0.5),
			Vector3(bounds.size.x + 8.0, FLOOR_THICK, bounds.size.z + 8.0))
	# walls 段：沿 (a,b) 的薄长方体（法线方向留厚度）。
	for w in arena.get("walls", []):
		var a: Vector2 = w.get("a", Vector2.ZERO)
		var b: Vector2 = w.get("b", Vector2.ZERO)
		var h := float(w.get("h", 0.0))
		if h <= 0.05 or a.distance_squared_to(b) < 0.01:
			continue
		var y0 := float(w.get("base_y", 0.0))
		var d := b - a
		var dir := Vector3(d.x, 0.0, d.y).normalized()
		var zdir := dir.cross(Vector3.UP).normalized()
		var mid := Vector3((a.x + b.x) * 0.5, y0 + h * 0.5, (a.y + b.y) * 0.5)
		var sh := _box(Vector3(d.length() + WALL_THICK, h, WALL_THICK))
		sh.transform = Transform3D(Basis(dir, Vector3.UP, zdir), mid)
		_static_body.add_child(sh)
	# cover 圆柱：c 是柱心（y = 底），r/h 高。
	for cvr in arena.get("cover", []):
		var c: Vector3 = cvr.get("c", Vector3.ZERO)
		var r := float(cvr.get("r", 0.0))
		var h := float(cvr.get("h", 0.0))
		if r <= 0.02 or h <= 0.02:
			continue
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = r
		cyl.height = h
		cs.shape = cyl
		cs.position = Vector3(c.x, c.y + h * 0.5, c.z)
		_static_body.add_child(cs)
	# platforms {c,hx,hz,h}：顶在 h 的台板；低台填到底，高台只做顶板。
	for p in arena.get("platforms", []):
		if not p is Dictionary:
			continue
		var c: Vector3 = p.get("c", Vector3.ZERO)
		var hx := float(p.get("hx", 0.0))
		var hz := float(p.get("hz", 0.0))
		var top := float(p.get("h", 0.0))
		if hx <= 0.02 or hz <= 0.02 or top <= c.y + 0.02:
			continue
		var th := minf(top - c.y, PLATFORM_THICK)
		var sh := _box(Vector3(hx * 2.0, th, hz * 2.0))
		sh.position = Vector3(c.x, top - th * 0.5, c.z)
		_static_body.add_child(sh)
	# solids / walkables：已是绝对 AABB。
	var done := {}
	var solids: Array = arena.get("solids", [])
	var dynamic_indices: Array = arena.get("dynamic_solid_indices", [])
	for i in solids.size():
		# Moving doors own a body that follows the mesh. A static copy would block the open doorway.
		if i in dynamic_indices:
			continue
		var box = solids[i]
		if box is AABB:
			done[box] = true
			_add_aabb(box)
	for box in arena.get("walkables", []):
		if box is AABB and not done.has(box):
			_add_aabb(box)


func _new_static() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	return body


func _box(size: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	return cs


func _add_box(center: Vector3, size: Vector3) -> void:
	var sh := _box(size)
	sh.position = center
	_static_body.add_child(sh)


func _add_aabb(box: AABB) -> void:
	if box.size.x <= 0.01 or box.size.z <= 0.01:
		return
	_add_box(box.get_center(), box.size)


## ================================================================ 击杀
func enemy_died(enemy: Node, info := {}) -> Dictionary:
	var rig: Node3D = enemy.get("rig")
	if rig == null or not is_instance_valid(rig):
		return {}
	# 无刀口信息时（plunge/beam/环境杀）用敌人中心当切点、远离玩家的
	# 方向当剑迹 —— 绝不能让默认 Vector3.ZERO 落到世界原点。
	var e_center: Vector3 = enemy.center() if enemy.has_method("center") \
		else rig.global_position
	var contact: Vector3 = info.get("contact", Vector3.ZERO)
	if contact.length_squared() < 0.01 or contact.distance_to(e_center) > 12.0:
		contact = e_center
	var travel: Vector3 = info.get("travel", Vector3.ZERO)
	if travel.length_squared() < 0.001:
		travel = _kill_dir(enemy, e_center)
	info["contact"] = contact
	info["travel"] = travel
	var eid := enemy.get_instance_id()
	var pending_token := int(_pending_enemy_to_token.get(eid, 0))
	var pending_rec: Dictionary = _finale_kills.get(pending_token, {}) if pending_token > 0 else {}
	if not pending_rec.is_empty():
		if not info.has("splash_boost"):
			info["splash_boost"] = float(pending_rec.get("splash_boost", 1.35))
		if not info.has("zero_g_mode"):
			info["zero_g_mode"] = bool(pending_rec.get("zero_g_mode", false))
		if not info.has("base_velocity"):
			info["base_velocity"] = pending_rec.get("base_velocity", Vector3.ZERO)
	elif not info.has("zero_g_mode") and _is_enemy_zero_g(enemy):
		info["zero_g_mode"] = true
	if not info.has("base_velocity"):
		var tcar: Variant = _detect_target_car(enemy)
		var bvel := _detect_base_velocity(enemy, tcar)
		if bvel != Vector3.ZERO:
			info["base_velocity"] = bvel
	var is_zero_g := bool(info.get("zero_g_mode", _is_enemy_zero_g(enemy)))
	var t0 := Time.get_ticks_usec()
	_freeze(enemy, rig)
	var res := Fracture.kill(self, enemy, rig, info)
	res["freeze_ms"] = 0.0
	var now_s := _sim_t
	var spawned_list: Array = res.get("list", [])
	for b: RigidBody3D in spawned_list:
		b.set_meta(&"born_t", now_s)
		b.set_meta(&"zero_g", is_zero_g)
		if is_zero_g:
			b.gravity_scale = 0.0
			b.linear_damp = 0.65
			b.angular_damp = 0.65
		else:
			b.gravity_scale = Fracture.GRAVITY_SCALE
			b.linear_damp = 0.25
			b.angular_damp = 0.65
		_live.append(b)
	_recent_enemy_bodies[eid] = {
		"bodies": spawned_list.duplicate(),
		"contact": contact,
		"travel": travel,
		"boosted": float(info.get("splash_boost", 1.0)) > 1.01,
		"zero_g": is_zero_g,
	}
	if not pending_rec.is_empty():
		pending_rec["bodies"] = spawned_list.duplicate()
		pending_rec["boost_applied"] = true
		_pending_enemy_to_token.erase(eid)
	for j in res.get("joint_list", []):
		var ja := _path_body(j.node_a)
		var jb := _path_body(j.node_b)
		_joints.append({"joint": j, "a": ja, "b": jb, "born_t": now_s})
	# 死掉的敌人不再有推挤体。
	var pb: Node = _pusher_map.get(enemy)
	if pb != null:
		pb.queue_free()
		_pusher_map.erase(enemy)
	_pusher_last_enemy_count = -1
	_enforce_cap()
	res["ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	var eid_raw: Variant = enemy.get("enemy_id")
	var eid_str := str(eid_raw) if eid_raw != null else ""
	res["enemy"] = eid_str
	_report[eid_str] = res
	_arm_finale(e_center)
	return res


## 非刀击杀的默认方向：敌人朝远离玩家的方向倒；没有玩家就顺 rig 朝向。
func _kill_dir(enemy: Node, e_center: Vector3) -> Vector3:
	var p: Variant = enemy.get("player")
	if p is Node and is_instance_valid(p):
		var pc: Vector3 = p.center() if p.has_method("center") \
			else (p as Node3D).global_position
		var away := e_center - pc
		away.y = 0.0
		if away.length_squared() > 0.01:
			return away.normalized() * 1.2
	var rig: Node3D = enemy.get("rig")
	if rig != null and is_instance_valid(rig):
		var fwd := -rig.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.01:
			return fwd.normalized() * 1.2
	return Vector3.RIGHT * 1.2


func _path_body(p: NodePath) -> Node:
	var n := get_node_or_null(p)
	if n == null and _debris != null:
		n = _debris.get_node_or_null(str(p).get_file())
	return n


func _freeze(enemy: Node, rig: Node3D) -> void:
	var hidden: Array = []
	var stack: Array = [rig]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is GeometryInstance3D or n is Light3D \
				or n is GPUParticles3D or n is CPUParticles3D:
			hidden.append([n, n.visible])
			n.visible = false
	# 也收 rig 之外、enemy 名下的散件（shard 的 field mods 已在 rig 下，
	# 但 encounter 包装层偶尔会自己持特效子节点）。
	for c in enemy.get_children():
		if c != rig and c is GeometryInstance3D:
			hidden.append([c, c.visible])
			c.visible = false
	_frozen[enemy] = {"rig": rig, "hidden": hidden}


func _unfreeze(enemy: Node) -> void:
	var rec: Dictionary = _frozen.get(enemy, {})
	for pair in rec.get("hidden", []):
		if is_instance_valid(pair[0]):
			pair[0].visible = pair[1]


func _player_world_pos() -> Vector3:
	if _level != null and is_instance_valid(_level):
		var pl: Variant = _level.get("player")
		if pl != null and is_instance_valid(pl) and pl.get("rig") != null and is_instance_valid(pl.get("rig")):
			return (pl.get("rig") as Node3D).global_position
	return Vector3(INF, INF, INF)


func _recycle_fallen_debris(now_s: float) -> void:
	if _live.is_empty():
		return
	var floor_y := 0.0
	if _level != null and is_instance_valid(_level):
		var ar = _level.get("arena")
		if ar is Dictionary:
			floor_y = float((ar as Dictionary).get("floor_y", 0.0))
	var ppos := _player_world_pos()
	var has_p := ppos.y < 1e9
	var abyss_y := floor_y - 25.0
	var level_zg := _is_level_zero_g()
	var recycled := {}
	for li in range(_live.size() - 1, -1, -1):
		var b: RigidBody3D = _live[li]
		if not is_instance_valid(b):
			_live.remove_at(li)
			continue
		var bp := b.global_position
		var age := now_s - float(b.get_meta(&"born_t", now_s))
		var b_zg := level_zg or bool(b.get_meta(&"zero_g", false))
		var sunk_void: bool = (not b_zg) and bp.y < abyss_y
		var fallen_far: bool = (not b_zg) and (age > 1.6 and b.linear_velocity.y < -8.0 and has_p and (ppos.y - bp.y) > 25.0)
		var lost_far: bool = (not b_zg) and (age > 2.0 and has_p and bp.distance_squared_to(ppos) > 32400.0 and b.linear_velocity.y < -2.0)
		if sunk_void or fallen_far or lost_far:
			_live.remove_at(li)
			recycled[b.get_instance_id()] = true
			_checkin(b)
	if not recycled.is_empty() and not _joints.is_empty():
		for ji in range(_joints.size() - 1, -1, -1):
			var j: Dictionary = _joints[ji]
			var ja = j["a"]
			var jb = j["b"]
			var dead_a: bool = (not is_instance_valid(ja)) or recycled.has((ja as Object).get_instance_id())
			var dead_b: bool = (not is_instance_valid(jb)) or recycled.has((jb as Object).get_instance_id())
			if dead_a or dead_b:
				if is_instance_valid(j["joint"]):
					j["joint"].queue_free()
				_joints.remove_at(ji)


func _enforce_cap() -> void:
	# 只把"已经沉降"的最老碎屑冻结成静态体：还在飞/滚的继续模拟，
	# 宁可临时超上限也不允许半空定格（需求：散落到地上、永不消失）；
	# 但如果已在虚空中自由落体或已被飞车远远甩在身后，直接回池复用。
	var now_s := _sim_t
	var ppos := _player_world_pos()
	var has_p := ppos.y < 1e9
	var scanned := 0
	var removed := 0
	while _live.size() > DEBRIS_CAP and scanned < _live.size() and scanned < 96:
		var old: RigidBody3D = _live[0]
		scanned += 1
		if not is_instance_valid(old):
			_live.pop_front()
			continue
		if not _settled(old):
			var age := now_s - float(old.get_meta(&"born_t", now_s))
			var far_or_falling: bool = (age > 1.0 and old.linear_velocity.y < -5.0) or (age > 1.2 and has_p and old.global_position.distance_squared_to(ppos) > 14400.0)
			if far_or_falling:
				_live.pop_front()
				for ji in range(_joints.size() - 1, -1, -1):
					var j: Dictionary = _joints[ji]
					if j["a"] == old or j["b"] == old:
						if is_instance_valid(j["joint"]):
							j["joint"].queue_free()
						_joints.remove_at(ji)
				_checkin(old)
				continue
			_live.append(_live.pop_front())   # 未沉降：排到队尾等下次
			continue
		_live.pop_front()
		removed += 1
		for ji in range(_joints.size() - 1, -1, -1):
			var j: Dictionary = _joints[ji]
			if j["a"] == old or j["b"] == old:
				if is_instance_valid(j["joint"]):
					j["joint"].queue_free()
				_joints.remove_at(ji)
		_freeze_body(old)


## 沉降判定：必须有"不会动的支撑"——live 刚体支撑可能被推挤体
## 继续搬走，把上面的体冻在半空；只有静态世界/已冻结残骸才算数。
func _settled(body: RigidBody3D) -> bool:
	if not body.sleeping and body.linear_velocity.length_squared() > 0.04:
		return false
	var hit := _support_ray(body)
	if hit.is_empty():
		return false
	var col: Object = hit.get("collider")
	# AnimatableBody3D 推挤体也会动，不算支撑；live 刚体会被推挤/冲击
	# 继续挪动，也不算；只有静态世界几何和已冻结残骸稳定。
	if col is StaticBody3D:
		return true
	return col is RigidBody3D and col.freeze


func _support_ray(body: PhysicsBody3D) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := body.global_position
	var aabb: AABB = body.get_meta(&"aabb", AABB())
	var reach := 0.28 + aabb.get_longest_axis_size() * 0.62
	var q := PhysicsRayQueryParameters3D.create(from,
		from + Vector3.DOWN * reach, WORLD_LAYER | DEBRIS_LAYER,
		[body.get_rid()])
	return space.intersect_ray(q)


## QA/调试用贴地检测：下方有没有任何东西托住（live/静态都算）。
func _has_support(body: PhysicsBody3D) -> bool:
	return not _support_ray(body).is_empty()


## 超上限的碎屑**冻结**而不是消失：FREEZE_MODE_STATIC 让 RigidBody
## 退化成静态体（不再模拟、其他碎屑/推挤体不再搬动它），网格与
## 落地位置原样保留。只有关卡重生/切换才统一清场。
func _freeze_body(body: RigidBody3D) -> void:
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	# 冻住的残骸退到 WORLD 层：live 碎屑 mask 只有 WORLD|PUSHER，
	# 这样才继续支撑沉降判定与落地；live×live 彻底不成对。
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	body.set_meta(&"frozen", true)
	_frozen_bodies.append(body)
	# 冻结堆也满：最老的一批合并成一个 StaticBody（形状/网格全部
## 原样保留，依然不消失），物理节点数收敛。
	while _frozen_bodies.size() > FROZEN_CAP:
		_merge_frozen(24)


## 把 n 个最老冻结碎屑合成一个 StaticBody3D：CollisionShape/MeshInstance
## 直接重挂（网格共享资源、变换沿用世界位姿），刚体壳回收。
func _merge_frozen(n: int) -> void:
	var merged := StaticBody3D.new()
	merged.name = "Pile"
	merged.collision_layer = WORLD_LAYER
	merged.collision_mask = 0
	merged.top_level = true
	var union := AABB()
	var members := 0
	for i in mini(n, _frozen_bodies.size()):
		var old: Node = _frozen_bodies.pop_front()
		if not is_instance_valid(old):
			continue
		var xf: Transform3D = old.global_transform
		for c in old.get_children():
			c.reparent(merged, true)
		var aabb: AABB = old.get_meta(&"aabb", AABB())
		var waabb: AABB = xf * aabb
		union = waabb if members == 0 else union.merge(waabb)
		old.free()
		members += 1
	if members == 0:
		merged.queue_free()
		return
	# merged 停在原点（top_level），成员子节点保留原世界变换；
	# debug aabb 存的是世界空间并集，配 identity xf 画线框正好。
	merged.set_meta(&"aabb", union)
	merged.set_meta(&"frozen", true)
	_frozen_bodies.push_back(merged)
	_debris.add_child(merged)


## ================================================================ 刚体池
## 击杀帧预算 < 1 帧：所有 new()/CollisionShape/MeshInstance 都在预热期
## 完成；kill 只 add_child + 摆变换 + 设冲量。
func _whole_pool_key(p: Dictionary) -> int:
	# Reuse only bodies built for this exact fracture geometry and collision shape.
	var shape: Shape3D = p["whole"]["shape"]
	return shape.get_instance_id()


func take_whole(p: Dictionary, xf: Transform3D, rel := Basis.IDENTITY) -> RigidBody3D:
	var key := _whole_pool_key(p)
	var pool: Array = _pool_whole.get(key, [])
	var body: RigidBody3D = null
	while not pool.is_empty():
		body = pool.pop_back()
		if is_instance_valid(body):
			break
		body = null
	if body == null:
		body = _make_whole(p)
	_pool_whole[key] = pool
	body.transform = xf
	var cs: CollisionShape3D = body.get_meta(&"shape_node", null)
	var whole0: Dictionary = p["whole"]
	var rt := Transform3D(rel, Vector3.ZERO)
	var waabb: AABB = p["aabb"]
	if cs != null:
		if rel.is_equal_approx(Basis.IDENTITY):
			cs.shape = whole0["shape"]
			cs.position = whole0.get("shape_pos", Vector3.ZERO)
			body.mass = float(whole0["mass"])
		else:
			var src: Shape3D = whole0["shape"]
			if src is BoxShape3D:
				var nb := BoxShape3D.new()
				var sz: Vector3 = (src as BoxShape3D).size
				nb.size = (rt * AABB(-sz * 0.5, sz)).size
				cs.shape = nb
			else:
				cs.shape = src
			cs.position = rel * whole0.get("shape_pos", Vector3.ZERO)
			body.mass = float(whole0["mass"]) * absf(rel.determinant())
			waabb = rt * waabb
	body.set_meta(&"aabb", waabb)
	var mi_s: MeshInstance3D = body.get_meta(&"mi", null)
	if mi_s != null:
		mi_s.transform = rt
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.gravity_scale = Fracture.GRAVITY_SCALE
	body.linear_damp = 0.25
	body.angular_damp = 0.65
	body.set_meta(&"zero_g", false)
	body.sleeping = false
	body.freeze = false
	_debris.add_child(body)
	body.set_meta(&"weapon", bool(p["is_weapon"]))
	body.set_meta(&"mod", bool(p.get("mod", false)))
	var mi_w: MeshInstance3D = body.get_meta(&"mi", null)
	if mi_w != null and is_instance_valid(mi_w):
		var whole: Dictionary = p.get("whole", {})
		mi_w.material_override = whole.get("mat", null)
		var sp: Variant = whole.get("shader_params")
		if sp is Dictionary:
			for pname in sp:
				mi_w.set_instance_shader_parameter(pname, sp[pname])
	return body


func _make_whole(p: Dictionary) -> RigidBody3D:
	var body := _new_pool_body("D_" + String(p["node"].name).validate_node_name())
	var shape := CollisionShape3D.new()
	shape.shape = p["whole"]["shape"]
	shape.position = p["whole"].get("shape_pos", Vector3.ZERO)
	body.add_child(shape)
	body.set_meta(&"shape_node", shape)
	var mi := MeshInstance3D.new()
	mi.mesh = p["whole"]["mesh"]
	if p["whole"].get("mat") != null:
		mi.material_override = p["whole"]["mat"]
	var sp: Variant = p["whole"].get("shader_params")
	if sp is Dictionary:
		for pname in sp:
			mi.set_instance_shader_parameter(pname, sp[pname])
	if (p["aabb"] as AABB).size.length() < 0.7:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.collision_mask = WORLD_LAYER
	body.add_child(mi)
	body.mass = float(p["whole"]["mass"])
	body.set_meta(&"mi", mi)
	body.set_meta(&"tris", p["tri_count"])
	body.set_meta(&"aabb", p["aabb"])
	body.set_meta(&"mod", bool(p.get("mod", false)))
	body.set_meta(&"pool_kind", "whole")
	body.set_meta(&"pool_key", _whole_pool_key(p))
	return body


func take_chunk(mesh: Mesh, aabb0: AABB, xf: Transform3D, rel := Basis.IDENTITY) -> RigidBody3D:
	var rt := Transform3D(rel, Vector3.ZERO)
	var aabb: AABB = rt * aabb0
	var body: RigidBody3D = null
	while not _pool_chunks.is_empty():
		body = _pool_chunks.pop_back()
		if is_instance_valid(body):
			break
		body = null
	if body == null:
		body = _make_chunk()
	var shape: CollisionShape3D = body.get_meta(&"shape")
	var box: BoxShape3D = body.get_meta(&"box")
	box.size = aabb.size
	shape.position = aabb.get_center()
	var mi: MeshInstance3D = body.get_meta(&"mi")
	mi.mesh = mesh
	mi.transform = rt
	body.transform = xf
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.gravity_scale = Fracture.GRAVITY_SCALE
	body.linear_damp = 0.25
	body.angular_damp = 0.65
	body.set_meta(&"zero_g", false)
	body.sleeping = false
	body.freeze = false
	body.mass = maxf(aabb.size.x * aabb.size.y * aabb.size.z * 0.14, 0.04)
	body.set_meta(&"aabb", aabb)
	_debris.add_child(body)
	return body


func _make_chunk() -> RigidBody3D:
	var body := _new_pool_body("C")
	body.collision_mask = WORLD_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	body.set_meta(&"shape", shape)
	body.set_meta(&"box", box)
	body.set_meta(&"mi", mi)
	body.set_meta(&"chunk", true)
	body.set_meta(&"pool_kind", "chunk")
	return body


func _new_pool_body(name_: String) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = name_
	body.collision_layer = DEBRIS_LAYER
	# 碎屑不互相碰撞：60+ 块同帧激活时 live×live 对数爆到 ~1000+，
	# 物理岛解算单帧 100ms+。冻住的残骸放在 WORLD 层，仍然当支撑。
	body.collision_mask = WORLD_LAYER | PUSHER_LAYER
	body.top_level = true
	body.can_sleep = true
	body.gravity_scale = Fracture.GRAVITY_SCALE
	body.physics_material_override = Fracture._phys_mat()
	body.contact_monitor = false
	body.max_contacts_reported = 0
	body.linear_damp = 0.25
	body.angular_damp = 0.65
	return body


## 尸体下场：摘出树、停物理、回池（不销毁 → 池子越打越厚，后续击杀零 new）。
func _checkin(body: RigidBody3D) -> void:
	if not is_instance_valid(body):
		return
	if body.get_parent() == _debris:
		_debris.remove_child(body)
	body.freeze = false
	body.sleeping = true
	body.collision_layer = DEBRIS_LAYER
	var is_small: bool = bool(body.get_meta(&"chunk", false)) or ((body.get_meta(&"aabb", AABB()) as AABB).size.length() < 0.7)
	body.collision_mask = WORLD_LAYER if is_small else (WORLD_LAYER | PUSHER_LAYER)
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.gravity_scale = Fracture.GRAVITY_SCALE
	body.linear_damp = 0.25
	body.angular_damp = 0.65
	body.set_meta(&"zero_g", false)
	match String(body.get_meta(&"pool_kind", "")):
		"whole":
			var key := int(body.get_meta(&"pool_key"))
			if not _pool_whole.has(key):
				_pool_whole[key] = []
			_pool_whole[key].append(body)
		"chunk":
			_pool_chunks.append(body)
		_:
			body.queue_free()


## ================================================================ 推挤体
func _sync_pushers(rebuild := false) -> void:
	if _level == null:
		return
	var want := {}
	var player: Node = _level.get("player")
	if player != null and is_instance_valid(player) and player.get("alive") == true:
		want[player] = true
	for e in _level.get("enemies") if _level.get("enemies") is Array else []:
		if e != null and is_instance_valid(e) and e.get("alive") == true \
				and e.get("rig") != null:
			want[e] = true
	for k in _pusher_map.keys():
		if not want.has(k) or not is_instance_valid(_pusher_map[k]) or rebuild:
			if is_instance_valid(_pusher_map[k]):
				_pusher_map[k].queue_free()
			_pusher_map.erase(k)
	for k in want:
		if _pusher_map.has(k):
			continue
		var body := _new_pusher()
		_pusher_map[k] = body
		_update_pusher(k, body)


func _new_pusher() -> AnimatableBody3D:
	var b := AnimatableBody3D.new()
	b.name = "Push"
	b.collision_layer = PUSHER_LAYER
	b.collision_mask = 0
	b.sync_to_physics = true
	b.top_level = true
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cs.shape = cap
	b.add_child(cs)
	b.set_meta(&"cap", cap)
	_pushers.add_child(b)
	return b


func _update_pusher(owner: Node, body: AnimatableBody3D) -> void:
	var cap := _capsule_of(owner)
	var cap_shape: CapsuleShape3D = body.get_meta(&"cap")
	var a: Vector3 = cap["a"]
	var b: Vector3 = cap["b"]
	var new_r := maxf(float(cap["r"]), 0.12)
	var new_h := maxf((b - a).length() + new_r * 2.0, new_r * 2.0)
	if absf(cap_shape.radius - new_r) > 0.025:
		cap_shape.radius = new_r
	if absf(cap_shape.height - new_h) > 0.04:
		cap_shape.height = new_h
	body.global_transform = _capsule_xf(a, b)


func _capsule_of(owner: Node) -> Dictionary:
	# 玩家走 combat_capsule；敌人用 hit_parts 的联合胶囊（粗推挤即可）。
	if owner.has_method("capsule"):
		var cap: Dictionary = owner.capsule()
		if cap.has("a"):
			return cap
	var parts: Array = []
	if owner.has_method("hit_parts"):
		parts = owner.hit_parts()
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var r := 0.0
	for p: Dictionary in parts:
		var pa: Vector3 = p.get("a", Vector3.ZERO)
		var pb: Vector3 = p.get("b", pa)
		var pr := float(p.get("r", 0.4))
		r = maxf(r, pr)
		lo = lo.min(pa).min(pb)
		hi = hi.max(pa).max(pb)
	if parts.is_empty() or lo.x > hi.x:
		var rig: Node3D = owner.get("rig")
		var pos := rig.global_position if rig != null else Vector3.ZERO
		var sc := float(owner.get("scale_factor")) if owner.get("scale_factor") != null else 1.0
		return {"a": pos + Vector3.UP * 0.3 * sc, "b": pos + Vector3.UP * 3.4 * sc,
			"r": 1.0 * sc}
	var c := (lo + hi) * 0.5
	var rad := maxf(r, maxf(hi.x - lo.x, hi.z - lo.z) * 0.5)
	return {"a": Vector3(c.x, lo.y - r * 0.4, c.z),
		"b": Vector3(c.x, hi.y + r * 0.4, c.z), "r": rad}


static func _capsule_xf(a: Vector3, b: Vector3) -> Transform3D:
	var mid := (a + b) * 0.5
	var d := b - a
	var y := d.normalized() if d.length_squared() > 1e-8 else Vector3.UP
	var z := y.cross(Vector3.FORWARD)
	if z.length_squared() < 1e-4:
		z = y.cross(Vector3.RIGHT)
	z = z.normalized()
	var x := y.cross(z).normalized()
	return Transform3D(Basis(x, y, z).orthonormalized(), mid)


## ================================================================ 帧循环
var _cap_tick := 0.0
var _sim_t := 0.0
var _pusher_stagger := false

## --death-prof：物理帧打点（与 nav_field 同款惰性 cmdline 查询）。
var _prof := {}
var _prof_on := false
var _prof_asked := false


func _prof_tick() -> bool:
	if not _prof_asked:
		_prof_asked = true
		_prof_on = "--nav-profile" in OS.get_cmdline_user_args() \
			or "--death-prof" in OS.get_cmdline_user_args()
	return _prof_on


func _prof_add(name: String, start_us: int) -> void:
	var e: Dictionary = _prof.get(name, {"us": 0, "n": 0, "max": 0})
	var us := Time.get_ticks_usec() - start_us
	e["us"] = int(e["us"]) + us
	e["n"] = int(e["n"]) + 1
	e["max"] = maxi(int(e["max"]), us)
	_prof[name] = e


func prof_dump() -> String:
	var out := PackedStringArray()
	var keys := _prof.keys()
	keys.sort()
	for k in keys:
		var e: Dictionary = _prof[k]
		out.append("%s=%.1fms/%d/max%.1f" % [k, float(e["us"]) / 1000.0,
			int(e["n"]), float(e["max"]) / 1000.0])
	_prof.clear()
	out.append("live=%d frozen=%d pool=%d" % [_live.size(),
		_frozen_bodies.size(), _pool_chunks.size()])
	return ", ".join(out)


func _physics_process(dt: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_sim_t += dt
	_sync_car_deck_proxies()
	_pusher_sync_tick += 1
	var e_arr = _level.get("enemies") if _level != null else null
	var e_cnt := (e_arr as Array).size() if e_arr is Array else 0
	if e_cnt != _pusher_last_enemy_count or (_pusher_sync_tick & 7) == 0:
		_pusher_last_enemy_count = e_cnt
		_sync_pushers()
	# 推挤胶囊：玩家每帧（移动快、单个体）；敌人 30Hz 交错，
	# 碎屑推挤精度不变（体位近似、对碎屑是持续接触而非瞬时判定）。
	_pusher_stagger = not _pusher_stagger
	var player: Node = _level.get("player") if _level != null else null
	var keys := _pusher_map.keys()
	var n := keys.size()
	for i in n:
		var k = keys[i]
		if k == player or (i % 2 == 0) == _pusher_stagger or n == 1:
			_update_pusher(k, _pusher_map[k])
	# 击杀时未沉降的碎屑留在 live 里；每 0.4s 复查一次，
	# 等它们落地后再冻结（防止一直超额模拟、也不允许半空定格）。
	_cap_tick += dt
	if _cap_tick >= 0.25:
		_cap_tick = 0.0
		var now_s := _sim_t
		# 回收已坠出场地/江面虚空深处的碎块回池（例如空中飞车上击杀后坠落的碎块），避免物理体无限泄漏。
		_recycle_fallen_debris(now_s)
		# 关节沉降解散：超过 1.8s 且两端刚体已慢下/休眠时拆掉 PinJoint3D，让刚体彻底休眠（~0 CPU）
		if not _joints.is_empty():
			for ji in range(_joints.size() - 1, -1, -1):
				var j: Dictionary = _joints[ji]
				if now_s - float(j.get("born_t", 0.0)) < 1.8:
					continue
				var ja = j["a"]
				var jb = j["b"]
				var a_slow: bool = not is_instance_valid(ja) or (ja is RigidBody3D and (bool((ja as RigidBody3D).sleeping) or (ja as RigidBody3D).linear_velocity.length_squared() < 0.08))
				var b_slow: bool = not is_instance_valid(jb) or (jb is RigidBody3D and (bool((jb as RigidBody3D).sleeping) or (jb as RigidBody3D).linear_velocity.length_squared() < 0.08))
				if a_slow and b_slow:
					if is_instance_valid(j["joint"]):
						j["joint"].queue_free()
					_joints.remove_at(ji)
		if _live.size() > DEBRIS_CAP:
			_enforce_cap()
	# --death-prof：打点（平时两次字典查找 ≈ 0 开销）
	if _prof_on or _prof_tick():
		_prof_add("death_phys", _t0)


func _process(_dt: float) -> void:
	# 模板摊销：每帧最多预处理一个敌人 / 补一个池化体，spawn 尖峰被铺平。
	if not _warm_queue.is_empty():
		var item = _warm_queue.pop_front()
		if item is Dictionary and item.get("pool_chunk"):
			_pool_chunks.append(_make_chunk())
		elif item != null and is_instance_valid(item) and item.get("rig") != null:
			var t := Fracture.prepare(item, item.get("rig"))
			_prime_whole_pool(t)
	if _shader_warm_root != null and is_instance_valid(_shader_warm_root):
		var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
		if cam != null:
			_shader_warm_root.global_position = cam.global_position - cam.global_basis.z * 2.5
		_shader_warm_frames -= 1
		if _shader_warm_frames <= 0:
			_shader_warm_root.queue_free()
			_shader_warm_root = null
	# 敌人复活 → 还原被隐藏的网格。
	if not _frozen.is_empty():
		for e in _frozen.keys().duplicate():
			if not is_instance_valid(e):
				_frozen.erase(e)
			elif e.get("alive") == true:
				_unfreeze(e)
				_frozen.erase(e)
	# F7：视图被重建时重新登记 provider。
	if _session_node == null or not is_instance_valid(_session_node):
		_session_node = get_node_or_null("/root/TurnSession")
	var view: Node3D = null
	if _session_node != null and _session_node.has_method("body_debug_view"):
		view = _session_node.body_debug_view()
	if view != _bound_view:
		_bound_view = view
		if view != null and view.has_method("add_body_provider"):
			view.add_body_provider(Callable(self, "debug_bodies"))
	if _finale > 0.0:
		_tick_finale(_dt)
	else:
		_poll_finale()


## 外部预热接口：供多波次关卡（如 rooftop_waves）在加载/预建池化怪时
## 顺手把整块刚体池与切割端盖着色器 PSO 预热好，避免首次击杀单帧卡顿。
func prime_template(t: Dictionary, copies := 1) -> void:
	_prime_whole_pool(t, copies)
	_warm_fracture_shaders(t)


func _warm_fracture_shaders(t: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var sess: Node = get_node_or_null("/root/TurnSession")
	var prewarmer: Variant = sess.get("shader_prewarmer") if sess != null else null
	var mats_to_warm: Array = []
	var cap_m := Fracture._cap_material()
	if cap_m != null and not _shader_warm_mats.has(cap_m.get_instance_id()):
		_shader_warm_mats[cap_m.get_instance_id()] = true
		if prewarmer == null or not prewarmer.is_material_warm(cap_m):
			mats_to_warm.append(cap_m)
	for p: Dictionary in t.get("parts", []):
		var whole: Variant = p.get("whole")
		if whole is Dictionary:
			var wm: Variant = (whole as Dictionary).get("mesh")
			if wm is Mesh:
				for si in (wm as Mesh).get_surface_count():
					var sm: Material = (wm as Mesh).surface_get_material(si)
					if sm != null and not _shader_warm_mats.has(sm.get_instance_id()):
						_shader_warm_mats[sm.get_instance_id()] = true
						if prewarmer == null or not prewarmer.is_material_warm(sm):
							mats_to_warm.append(sm)
	if mats_to_warm.is_empty():
		return
	if _shader_warm_root == null or not is_instance_valid(_shader_warm_root):
		_shader_warm_root = Node3D.new()
		_shader_warm_root.name = "DeathShaderWarm"
		_shader_warm_root.top_level = true
		add_child(_shader_warm_root)
	var box_m := BoxMesh.new()
	box_m.size = Vector3(0.002, 0.002, 0.002)
	for m: Material in mats_to_warm:
		var mi := MeshInstance3D.new()
		mi.mesh = box_m
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 100.0
		_shader_warm_root.add_child(mi)
	_shader_warm_frames = maxi(_shader_warm_frames, 3)


## 把模板里的"整块"部位预制刚体进池，避免首次击杀现场大量实例化节点。
func _prime_whole_pool(t: Dictionary, copies := 1) -> void:
	var want := maxi(1, copies)
	for p: Dictionary in t.get("parts", []):
		if p.get("tri_count", 0) <= 0 or not p.has("whole"):
			continue
		var key := _whole_pool_key(p)
		var pool: Array = _pool_whole.get(key, [])
		while pool.size() < want:
			pool.append(_make_whole(p))
		_pool_whole[key] = pool


## F7 body provider：关卡静态物理体（绿）+ 推挤胶囊（青）+ 活动碎块（橙）+ 冻结残骸（黄绿）。
func debug_bodies() -> Array:
	var out: Array = []
	if _static_body != null and is_instance_valid(_static_body):
		for cs in _static_body.get_children():
			if cs is CollisionShape3D and (cs as CollisionShape3D).shape != null:
				var c3 := cs as CollisionShape3D
				var s := c3.shape
				var ab := AABB()
				if s is BoxShape3D:
					var sz := (s as BoxShape3D).size
					ab = AABB(-sz * 0.5, sz)
				elif s is CylinderShape3D:
					var cy := s as CylinderShape3D
					var sz := Vector3(cy.radius * 2.0, cy.height, cy.radius * 2.0)
					ab = AABB(-sz * 0.5, sz)
				if ab.size.length_squared() > 1e-6:
					out.append({"aabb": ab, "xf": c3.global_transform,
						"color": Color(0.25, 1.0, 0.45, 0.85)})
	if _pushers != null and is_instance_valid(_pushers):
		for pb in _pushers.get_children():
			if not is_instance_valid(pb):
				continue
			var cap: Variant = pb.get_meta(&"cap", null)
			if cap is CapsuleShape3D:
				var csh := cap as CapsuleShape3D
				var sz := Vector3(csh.radius * 2.0, csh.height, csh.radius * 2.0)
				out.append({"aabb": AABB(-sz * 0.5, sz), "xf": (pb as Node3D).global_transform,
					"color": Color(0.25, 0.9, 1.0, 0.95)})
	for b in _live:
		if not is_instance_valid(b):
			continue
		var aabb: AABB = b.get_meta(&"aabb", AABB())
		out.append({"aabb": aabb, "xf": b.global_transform,
			"color": Color(1.0, 0.55, 0.15, 0.95)})
	for b in _frozen_bodies:
		if not is_instance_valid(b):
			continue
		var aabb: AABB = b.get_meta(&"aabb", AABB())
		out.append({"aabb": aabb, "xf": b.global_transform,
			"color": Color(0.55, 0.9, 0.35, 0.85)})
	return out


## 报告：每类敌人最近一次击杀的统计（play_bench/QA 用）。
func report() -> Dictionary:
	return {"debris": _live.size(), "frozen": _frozen_bodies.size(),
		"joints": _joints.size(),
		"kills": _report.duplicate(), "templates": Fracture.stats()}


func _exit_tree() -> void:
	_clear_car_deck_proxies()
	_finale_kills.clear()
	_pending_enemy_to_token.clear()
	_recent_enemy_bodies.clear()
	# 池化节点在树外挂着（_checkin remove_child 但没 free）：退场统一释放，
	# 否则退出时按对象泄漏报。
	for b in _pool_chunks:
		if is_instance_valid(b):
			b.free()
	_pool_chunks.clear()
	for key in _pool_whole.keys():
		for b in _pool_whole[key]:
			if is_instance_valid(b):
				b.free()
	_pool_whole.clear()
	# 演出期间改的是全局 Engine.time_scale 和 banner_time，节点释放时必须还原，
	# 否则整局都会卡在慢动作 / 关卡永远不切。
	if _finale > 0.0:
		_finale = 0.0
		Engine.time_scale = _finale_engine_ts
		var params := _params()
		if params != null:
			params.set_value("rules.banner_time", _finale_banner)
		_restore_finale_body()


# ================================================================== 终局击杀镜头
## 本关最后一个敌人倒下 → 切第三人称环绕镜头 + 慢放 + 漫画风覆盖。
## 触发用「关卡进入 clear」而不是「enemies 全灭」：楼顶跑酷等多波关卡在
## 场敌人清空时下一波还没刷，直接判断会提前演出；自由号·外壳则是靠进坞
## 进入 clear、并没有击杀，所以只认「击杀后 FINALE_KILL_WINDOW 秒内 clear」。
const FINALE_LEN := 3.6
const FINALE_KILL_WINDOW := 1.5
const FINALE_SLOW := 0.22          # 慢放段的世界时间倍率
const FINALE_STOP_TS := 0.04       # 起手定格
const FINALE_ORBIT_DEG := 220.0    # 镜头环绕角度（不是整圈，避免丢失方向）
const FINALE_MIN_RADIUS := 3.0
## 各关「打完了」的状态名不统一：多数用 clear，货舱 02 是 evacuate、黑市是
## egress、城市街道是 street_exit、楼顶是 roof_egress、回廊实验舱是 explore。
## 只有这些状态才算清场，配合「击杀后 1.5 秒内」的时间窗，避免多波关卡提前触发。
const FINALE_STATES := ["clear", "evacuate", "egress", "street_exit", "roof_egress", "explore"]

var _finale := 0.0
var _finale_pos := Vector3.ZERO
var _finale_layer: CanvasLayer
var _finale_rect: ColorRect
var _finale_engine_ts := 1.0
var _finale_banner := 2.2
var _finale_done := false
var _kill_ms := -1
var _kill_pos := Vector3.ZERO
var _finale_cam: Camera3D
var _finale_prev_cam: Camera3D
var _finale_mid := Vector3.ZERO
var _finale_ang0 := 0.0
var _finale_radius := 4.5
var _params_node: Node
var _finale_rig: Node = null


## 参数服务（TurnXxxPService）由各关 services.gd 挂到 root，节点名随关卡不同，
## 不能写死 /root/P；按方法签名找一次并缓存。
func _params() -> Node:
	if _params_node != null and is_instance_valid(_params_node) and _params_node.is_inside_tree():
		return _params_node
	_params_node = null
	var root := get_tree().root
	for c in root.get_children():
		if c.has_method("getf") and c.has_method("set_value") and c.has_method("gets"):
			_params_node = c
			break
	return _params_node


func _uses_wave_death_cg() -> bool:
	if use_wave_death_cg:
		return true
	if _level != null and is_instance_valid(_level):
		if _level.has_method("supports_wave_death_cg") and bool(_level.call("supports_wave_death_cg")):
			return true
	return false


func _is_level_zero_g() -> bool:
	if _level == null or not is_instance_valid(_level):
		return false
	var pl: Variant = _level.get("player")
	if pl != null and is_instance_valid(pl) and pl.get("zero_g_mode") == true:
		return true
	var cm: Variant = _level.get("cam")
	if cm != null and is_instance_valid(cm) and cm.get("zero_g_mode") == true:
		return true
	return false


func _is_enemy_zero_g(enemy: Node) -> bool:
	if enemy != null and is_instance_valid(enemy) and enemy.get("zero_g_mode") == true:
		return true
	return _is_level_zero_g()


func _detect_target_car(enemy: Node) -> Variant:
	if enemy != null and is_instance_valid(enemy) and enemy.has_meta(&"deck"):
		var d: Variant = enemy.get_meta(&"deck", null)
		if d != null and is_instance_valid(d):
			return d
	return null


func _detect_base_velocity(enemy: Node, target_car: Variant) -> Vector3:
	if target_car != null and is_instance_valid(target_car) and "world_velocity" in target_car:
		return target_car.world_velocity
	if enemy != null and is_instance_valid(enemy):
		if enemy.has_meta(&"deck") or enemy.get("zero_g_mode") == true:
			if enemy.has_method("current_velocity"):
				return enemy.current_velocity()
	return Vector3.ZERO


func _detect_settle_floor_y(enemy: Node, target_car: Variant) -> float:
	if target_car != null and is_instance_valid(target_car):
		if "curr_transform" in target_car:
			return (target_car.curr_transform as Transform3D).origin.y
		if target_car is Node3D:
			return (target_car as Node3D).global_position.y
	if enemy != null and is_instance_valid(enemy):
		if enemy.has_method("ground_position"):
			return (enemy.ground_position() as Vector3).y
		var erig: Variant = enemy.get("rig")
		if erig is Node3D and is_instance_valid(erig):
			return (erig as Node3D).global_position.y
	if _level != null and is_instance_valid(_level):
		var ar: Variant = _level.get("arena")
		if ar is Dictionary:
			return float((ar as Dictionary).get("floor_y", 0.0))
	return 0.0


func _ensure_car_deck_proxy(target_car: Variant) -> void:
	if target_car == null or not is_instance_valid(target_car) or not (target_car is Node3D):
		return
	if _statics == null or not is_instance_valid(_statics):
		return
	var cid: int = (target_car as Object).get_instance_id()
	if _car_deck_proxies.has(cid) and is_instance_valid(_car_deck_proxies[cid]["body"]):
		return
	var half_x := 4.3
	var half_z := 7.5
	var dh: Variant = target_car.get("deck_half")
	if dh is Vector2 and (dh as Vector2).x > 0.1 and (dh as Vector2).y > 0.1:
		half_x = (dh as Vector2).x
		half_z = (dh as Vector2).y
	var slab := AnimatableBody3D.new()
	slab.name = "FinaleCarDeck"
	slab.collision_layer = WORLD_LAYER
	slab.collision_mask = 0
	slab.sync_to_physics = true
	slab.top_level = true
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(half_x * 2.0, 0.6, half_z * 2.0)
	cs.shape = box
	cs.position = Vector3(0.0, -0.3, 0.0)
	slab.add_child(cs)
	var cxf: Transform3D = target_car.curr_transform if "curr_transform" in target_car else (target_car as Node3D).global_transform
	_statics.add_child(slab)
	slab.global_transform = cxf
	_car_deck_proxies[cid] = {"car": target_car, "body": slab}


func _sync_car_deck_proxies() -> void:
	if _car_deck_proxies.is_empty():
		return
	for cid in _car_deck_proxies.keys():
		var rec: Dictionary = _car_deck_proxies[cid]
		var car: Variant = rec.get("car")
		var body: Variant = rec.get("body")
		if car == null or not is_instance_valid(car) or body == null or not is_instance_valid(body):
			if body != null and is_instance_valid(body):
				(body as Node).queue_free()
			_car_deck_proxies.erase(cid)
			continue
		var cxf: Transform3D = car.curr_transform if "curr_transform" in car else (car as Node3D).global_transform
		(body as Node3D).global_transform = cxf


func _clear_car_deck_proxies() -> void:
	for cid in _car_deck_proxies.keys():
		var rec: Dictionary = _car_deck_proxies[cid]
		var body: Variant = rec.get("body")
		if body != null and is_instance_valid(body):
			(body as Node).queue_free()
	_car_deck_proxies.clear()


func _release_car_deck_proxy_if_unused(target_car: Variant) -> void:
	if target_car == null or not is_instance_valid(target_car):
		return
	var cid: int = (target_car as Object).get_instance_id()
	if not _car_deck_proxies.has(cid):
		return
	for t in _finale_kills.keys():
		var rec: Dictionary = _finale_kills[t]
		if rec.get("target_car") == target_car:
			return
	var proxy: Dictionary = _car_deck_proxies[cid]
	var body: Variant = proxy.get("body")
	if body != null and is_instance_valid(body):
		(body as Node).queue_free()
	_car_deck_proxies.erase(cid)


## Register a wave-clear finale kill (pre-death or immediately post-death).
## Returns an integer token for are_debris_settled(token, elapsed_1x_s).
func register_finale_kill(enemy: Variant, opts := {}) -> int:
	var token := _next_finale_token
	_next_finale_token += 1
	var enemy_node: Node = enemy as Node if enemy is Node else null
	var zg_v: Variant = opts.get("zero_g_mode", null)
	var zero_g: bool = bool(zg_v) if zg_v != null else _is_enemy_zero_g(enemy_node)
	var target_car: Variant = opts.get("target_car", null)
	if target_car == null:
		target_car = _detect_target_car(enemy_node)
	var floor_v: Variant = opts.get("settle_floor_y", null)
	var settle_floor_y: float = float(floor_v) if floor_v != null else _detect_settle_floor_y(enemy_node, target_car)
	var boost_v: Variant = opts.get("splash_boost", null)
	var splash_boost: float = maxf(float(boost_v) if boost_v != null else 1.35, 0.1)
	var bvel_v: Variant = opts.get("base_velocity", null)
	var base_velocity: Vector3 = bvel_v as Vector3 if bvel_v is Vector3 else _detect_base_velocity(enemy_node, target_car)
	var rec := {
		"enemy_id": enemy_node.get_instance_id() if is_instance_valid(enemy_node) else 0,
		"zero_g_mode": zero_g,
		"target_car": target_car,
		"settle_floor_y": settle_floor_y,
		"splash_boost": splash_boost,
		"base_velocity": base_velocity,
		"bodies": [],
		"boost_applied": false,
	}
	if opts.has("bodies") and opts["bodies"] is Array:
		var custom_bodies: Array = (opts["bodies"] as Array).duplicate()
		rec["bodies"] = custom_bodies
		rec["boost_applied"] = true
		for b in custom_bodies:
			if b is RigidBody3D and is_instance_valid(b):
				var rb := b as RigidBody3D
				rb.set_meta(&"zero_g", zero_g)
				if zero_g:
					rb.gravity_scale = 0.0
					rb.linear_damp = 0.65
					rb.angular_damp = 0.65
	elif is_instance_valid(enemy_node):
		var eid := enemy_node.get_instance_id()
		if _recent_enemy_bodies.has(eid):
			var recent: Dictionary = _recent_enemy_bodies[eid]
			var bodies: Array = (recent.get("bodies", []) as Array).duplicate()
			rec["bodies"] = bodies
			var already_boosted := bool(recent.get("boosted", false))
			var contact: Vector3 = recent.get("contact", enemy_node.global_position if enemy_node is Node3D else Vector3.ZERO)
			for b in bodies:
				if not (b is RigidBody3D) or not is_instance_valid(b):
					continue
				var rb := b as RigidBody3D
				rb.set_meta(&"zero_g", zero_g)
				if zero_g:
					rb.gravity_scale = 0.0
					rb.linear_damp = 0.65
					rb.angular_damp = 0.65
				if not already_boosted and splash_boost > 1.01:
					var rel_v := rb.linear_velocity - base_velocity
					var radial := (rb.global_position - contact)
					if radial.length_squared() > 0.002:
						rel_v = rel_v * lerpf(1.0, splash_boost, 0.5) + radial.normalized() * (3.2 * (splash_boost - 1.0))
					else:
						rel_v *= splash_boost
					rb.linear_velocity = base_velocity + rel_v
			rec["boost_applied"] = true
		else:
			_pending_enemy_to_token[eid] = token
	_finale_kills[token] = rec
	if not zero_g and target_car != null and is_instance_valid(target_car):
		_ensure_car_deck_proxy(target_car)
	return token


func are_debris_settled(token: int, elapsed_1x_s: float) -> bool:
	if not _finale_kills.has(token):
		return elapsed_1x_s >= 0.35
	var rec: Dictionary = _finale_kills[token]
	var zero_g := bool(rec.get("zero_g_mode", false))
	var target_car: Variant = rec.get("target_car", null)
	var has_car := target_car != null and is_instance_valid(target_car)
	var settle_floor_y := float(rec.get("settle_floor_y", 0.0))
	if zero_g:
		if elapsed_1x_s >= 1.2:
			_finale_kills.erase(token)
			return true
	elif has_car:
		if elapsed_1x_s >= 2.2:
			_finale_kills.erase(token)
			_release_car_deck_proxy_if_unused(target_car)
			return true
	else:
		if elapsed_1x_s >= 2.5:
			_finale_kills.erase(token)
			return true
	if elapsed_1x_s < 0.35:
		return false
	var ref_vel := Vector3.ZERO
	if has_car:
		if "world_velocity" in target_car:
			ref_vel = target_car.world_velocity
		if "curr_transform" in target_car:
			settle_floor_y = (target_car.curr_transform as Transform3D).origin.y
		elif target_car is Node3D:
			settle_floor_y = (target_car as Node3D).global_position.y
	var bodies: Array = rec.get("bodies", [])
	for b in bodies:
		if not (b is RigidBody3D) or not is_instance_valid(b):
			continue
		var rb := b as RigidBody3D
		if rb.freeze or rb.sleeping:
			continue
		if not zero_g and rb.global_position.y < settle_floor_y - 3.0:
			continue
		if zero_g:
			if rb.linear_velocity.length_squared() >= 0.55:
				return false
		elif has_car:
			var rel_vel := rb.linear_velocity - ref_vel
			if rel_vel.length_squared() >= 0.35:
				return false
		else:
			if rb.linear_velocity.length_squared() >= 0.25:
				return false
	_finale_kills.erase(token)
	if has_car:
		_release_car_deck_proxy_if_unused(target_car)
	return true


func _arm_finale(at: Vector3) -> void:
	if _uses_wave_death_cg() or _finale_done or _finale > 0.0:
		return
	_kill_pos = at
	_kill_ms = Time.get_ticks_msec()


func _poll_finale() -> void:
	if _uses_wave_death_cg() or _finale_done or _kill_ms < 0:
		return
	if Time.get_ticks_msec() - _kill_ms > int(FINALE_KILL_WINDOW * 1000.0):
		_kill_ms = -1
		return
	if _level == null or not is_instance_valid(_level):
		return
	var st_v: Variant = _level.get("state")
	if st_v == null or not (str(st_v) in FINALE_STATES):
		return
	_finale_done = true
	_kill_ms = -1
	_begin_finale(_kill_pos)


func _begin_finale(at: Vector3) -> void:
	if _uses_wave_death_cg():
		return
	_finale = FINALE_LEN
	_finale_pos = at
	# 慢放必须走 Engine.time_scale：碎块、粒子是物理/引擎侧推进的，
	# 只压 rules.time_scale（主循环的 dt）的话尸体会照常落地，回放里什么都看不到。
	_finale_engine_ts = Engine.time_scale
	Engine.time_scale = _finale_engine_ts * FINALE_STOP_TS
	var params := _params()
	if params != null:
		# 关卡 clear 后 banner_time 秒就切下一关；演出期间把它顶住，
		# 结束后恢复原值（此时 state_t 已超过原时长，下一帧正常切关）。
		_finale_banner = float(params.getf("rules.banner_time"))
		params.set_value("rules.banner_time", maxf(_finale_banner, FINALE_LEN + 1.0))

	# ---- 取景：以「玩家 + 尸体」的中点为圆心，切到侧面再缓慢环绕
	_finale_prev_cam = get_viewport().get_camera_3d()
	var start_fov := 70.0
	var start_pos := at + Vector3(3.0, 2.0, 3.0)
	if _finale_prev_cam != null:
		start_fov = _finale_prev_cam.fov
		start_pos = _finale_prev_cam.global_position
	var pp := at
	var pl: Variant = _level.get("player") if _level != null else null
	if pl != null and is_instance_valid(pl) and pl.get("rig") != null:
		pp = (pl.get("rig") as Node3D).global_position + Vector3(0.0, 1.0, 0.0)
		# 第一人称会隐藏头/头发/领口；切到第三人称时必须还原，否则回放里没头。
		_finale_rig = pl.get("rig")
		if _finale_rig.has_method("set_first_person_view"):
			_finale_rig.call("set_first_person_view", false)
	var corpse := at + Vector3(0.0, 0.75, 0.0)
	_finale_mid = (pp + corpse) * 0.5
	_finale_radius = clampf(pp.distance_to(corpse) * 1.15 + 2.2,
		FINALE_MIN_RADIUS, 7.0)
	var flat := Vector3(start_pos.x - _finale_mid.x, 0.0, start_pos.z - _finale_mid.z)
	var ang := atan2(flat.z, flat.x) if flat.length_squared() > 0.01 else 0.0
	# 先切到侧后方，再顺势绕过去：既有“换了个机位”的爽感，又不会整圈转晕
	_finale_ang0 = ang + deg_to_rad(70.0)

	_finale_cam = Camera3D.new()
	_finale_cam.name = "FinaleCam"
	_finale_cam.fov = clampf(start_fov - 6.0, 45.0, 70.0)
	if _finale_prev_cam != null:
		_finale_cam.near = _finale_prev_cam.near
		_finale_cam.far = _finale_prev_cam.far
	add_child(_finale_cam)
	_finale_cam.top_level = true
	_place_finale_cam(0.0)
	_finale_cam.current = true

	# 漫画风覆盖：短白闪 + 向击杀点收缩的径向模糊 + 边缘半调网点
	_finale_layer = CanvasLayer.new()
	_finale_layer.layer = 90
	add_child(_finale_layer)
	_finale_rect = ColorRect.new()
	_finale_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_finale_layer.add_child(_finale_rect)
	_finale_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _finale_shader == null:
		_finale_shader = Shader.new()
		_finale_shader.code = """shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float k = 1.0;
uniform float flash = 0.0;
uniform float blur = 0.0;
uniform vec2 center = vec2(0.5, 0.5);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - center;
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	for (int i = 0; i < 8; i++) {
		float f = float(i) / 7.0;
		vec2 suv = center + dir * (1.0 - 0.055 * blur * f);
		float w = 1.0 - f * 0.55;
		acc += texture(screen_tex, suv).rgb * w;
		wsum += w;
	}
	vec3 col = acc / wsum;
	vec2 c = (uv - vec2(0.5)) * vec2(1.7778, 1.0);
	float r = length(c) * 1.32;
	vec2 g = fract(c * 74.0) - vec2(0.5);
	float dots = smoothstep(0.30, 0.10, length(g));
	float edge = smoothstep(0.90, 1.14, r);
	float ink = edge * dots * 0.38;
	col = mix(col, vec3(0.02, 0.02, 0.03), ink * k);
	col = mix(col, vec3(1.0), flash * 0.50);
	COLOR = vec4(col, 1.0);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = _finale_shader
	var vp := get_viewport().get_visible_rect().size
	var center := Vector2(0.5, 0.5)
	if _finale_prev_cam != null and not _finale_prev_cam.is_position_behind(corpse):
		var sp := _finale_prev_cam.unproject_position(corpse)
		center = Vector2(sp.x / maxf(vp.x, 1.0), sp.y / maxf(vp.y, 1.0))
	mat.set_shader_parameter("k", 1.0)
	mat.set_shader_parameter("flash", 1.0)
	mat.set_shader_parameter("blur", 1.0)
	mat.set_shader_parameter("center", center)
	_finale_rect.material = mat


## 环绕机位：中点 + 半径 + 高度；撞墙就把半径收短，避免镜头穿进几何。
func _place_finale_cam(t: float) -> void:
	if _finale_cam == null or not is_instance_valid(_finale_cam):
		return
	var e := smoothstep(0.10, 1.0, t)
	var ang: float = _finale_ang0 + deg_to_rad(FINALE_ORBIT_DEG) * e
	var radius: float = _finale_radius * (1.0 - 0.12 * e)
	var target := _finale_mid + Vector3(0.0, 0.5, 0.0)
	var want := _finale_mid + Vector3(cos(ang) * radius,
		1.55 + sin(t * PI) * 0.35, sin(ang) * radius)
	var space := get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(_finale_mid + Vector3(0.0, 1.0, 0.0), want)
		q.collision_mask = WORLD_LAYER
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit.get("position", want)
			want = hp - (want - _finale_mid).normalized() * 0.35
	want.y = maxf(want.y, 1.0)
	_finale_cam.global_position = want
	_finale_cam.look_at(target, Vector3.UP)


## 时间曲线：短定格 → 慢放 → 平滑恢复。
func _finale_timescale(t: float) -> float:
	if t < 0.03:
		return FINALE_STOP_TS
	if t < 0.12:
		return lerpf(FINALE_STOP_TS, FINALE_SLOW,
			smoothstep(0.0, 1.0, (t - 0.03) / 0.09))
	if t < 0.82:
		return FINALE_SLOW
	return lerpf(FINALE_SLOW, 1.0,
		smoothstep(0.0, 1.0, clampf((t - 0.82) / 0.18, 0.0, 1.0)))


func _tick_finale(dt: float) -> void:
	# 引擎把 delta 按 time_scale 缩过了；演出计时/镜头要用真实时间。
	var real_dt: float = dt / maxf(Engine.time_scale, 0.0001)
	_finale = maxf(0.0, _finale - real_dt)
	var t: float = clampf(1.0 - _finale / FINALE_LEN, 0.0, 1.0)
	Engine.time_scale = _finale_engine_ts * _finale_timescale(t)

	_place_finale_cam(t)
	if _finale_cam != null and is_instance_valid(_finale_cam):
		var amp := 0.04 * exp(-9.0 * t)
		_finale_cam.global_position += Vector3(sin(t * 97.0), cos(t * 83.0), sin(t * 71.0)) * amp

	if _finale_rect != null and is_instance_valid(_finale_rect):
		var mat := _finale_rect.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("k", 1.0 - smoothstep(0.55, 0.88, t))
			mat.set_shader_parameter("flash", 1.0 - smoothstep(0.0, 0.09, t))
			mat.set_shader_parameter("blur", 1.0 - smoothstep(0.02, 0.26, t))
	if _finale <= 0.0:
		_end_finale()


## 演出结束：第一人称要重新藏头，第三人称保持完整身体。
func _restore_finale_body() -> void:
	if _finale_rig == null or not is_instance_valid(_finale_rig):
		_finale_rig = null
		return
	if _finale_rig.has_method("set_first_person_view"):
		var params := _params()
		var fp := true
		if params != null and params.has_method("gets"):
			fp = String(params.gets("cam.mode")) == "first"
		_finale_rig.call("set_first_person_view", fp)
	_finale_rig = null


func _end_finale() -> void:
	if _finale_cam != null and is_instance_valid(_finale_cam):
		_finale_cam.queue_free()
	_finale_cam = null
	if _finale_prev_cam != null and is_instance_valid(_finale_prev_cam):
		_finale_prev_cam.current = true
	_finale_prev_cam = null
	if _finale_layer != null and is_instance_valid(_finale_layer):
		_finale_layer.queue_free()
	_finale_layer = null
	_finale_rect = null
	Engine.time_scale = _finale_engine_ts
	var params := _params()
	if params != null:
		params.set_value("rules.banner_time", _finale_banner)
	_restore_finale_body()
	_finale = 0.0
