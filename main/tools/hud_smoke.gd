extends Node
## HUD / 位移怪 / 死亡行 视觉与逻辑冒烟（非验收，人工看图用）。
##
##   DISPLAY=:10 godot --path main -- --hud-smoke --shots=/tmp/opencode/hud
##
## 步骤：开 panopticon → 等敌人就位 → 直接调用 phase_evade 验证视野内瞬移 →
## 调 player._begin_parry() + projectiles._reflect() 走真实弹反路径 → 截图（准星
## 圆弧条 + 第一人称）→ 玩家受致死伤害 → 截图（死亡行）。

const Catalog = preload("res://core/level_catalog.gd")

var _args := {}
var _phase := "boot"
var _t := 0.0
var _level
var _player
var _proj
var _cam
var _scene
var _phantom
var _report := {"checks": []}
var _evaded := false
var _reflect_killed := false
var _teleported := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			var kv := a.trim_prefix("--").split("=", false, 1)
			_args[kv[0]] = kv[1]
		elif a.begins_with("--"):
			_args[a.trim_prefix("--")] = true


func _check(name: String, ok: bool, detail := "") -> void:
	_report["checks"].append({"name": name, "ok": ok, "detail": detail})
	print("[hud-smoke] %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _process(dt: float) -> void:
	_t += dt
	match _phase:
		"boot":
			var id := String(_args.get("level", "panopticon"))
			var index: int = Catalog.index_for_id(id) if Catalog.index_for_id(id) >= 0 else int(id)
			_open_level(index)
			_phase = "wait_level"
		"wait_level":
			_scene = get_tree().current_scene
			if _scene == null or _scene.get("level") == null:
				return
			_level = _scene.get("level")
			_player = _scene.get("player")
			_proj = _scene.get("proj") if _scene.get("proj") != null else _scene.get("projectiles")
			_cam = _scene.get("cam")
			if _level.get("enemies") == null or (_level.get("enemies") as Array).is_empty():
				return
			for e in _level.get("enemies"):
				if String(e.get("enemy_id")) == "shard_phantom" or e.has_method("phase_evade"):
					_phantom = e
					break
			_check("level loaded + phantom found", _phantom != null,
				"enemies=%d" % (_level.get("enemies") as Array).size())
			_phase = "frame_first_person"
			_t = 0.0
		"frame_first_person":
			# 相机对准 phantom 并把玩家挪到附近，随后等它发手里剑。
			if _phantom == null or not is_instance_valid(_phantom):
				_phase = "finish"
				return
			_aim_at_phantom()
			if _t > 1.2:
				_phase = "evade"
				_t = 0.0
		"evade":
			# 视野内的弹反：对当前画面里的 phantom 直接 _reflect，它必须立刻散开瞬移。
			_aim_at_phantom()
			if _phantom != null and is_instance_valid(_phantom) and _level.phase_visible(_phantom):
				var origin: Vector3 = _player.rig.global_position + Vector3.UP * 2.0 + _cam.flat_forward() * 3.0
				var dir: Vector3 = (_player.rig.global_position + Vector3.UP * 1.5 - origin).normalized()
				var it: Dictionary = _proj.spawn_shard(origin, dir, 12.0, 1.0, _phantom)
				_check("spawn_shard carries shooter+cause",
					it.get("shooter") == _phantom and String(it.get("cause", "")).contains("MX-04"),
					str(it.get("cause")))
				var dest0 := int(_phantom.get("_destination"))
				_proj._reflect(it, _player, [])
				var dest1 := int(_phantom.get("_destination"))
				_reflect_killed = not bool(it["alive"])
				_check("_reflect triggers evade + kills shard",
					_reflect_killed and dest1 >= 0 and dest1 != dest0,
					"alive=%s dest %d→%d" % [bool(it["alive"]), dest0, dest1])
				_evaded = true
				_phase = "shot_hud"
				_t = 0.0
			elif _t > 4.0:
				# 幻影太远或隔着掩体：把玩家挪到最近的组装态幻影旁边再对准。
				for e in _level.get("enemies"):
					if e != null and is_instance_valid(e) and e.has_method("phase_evade") \
							and e.alive and int(e.get("_destination")) < 0:
						_phantom = e
						break
				if _phantom != null and is_instance_valid(_phantom) and not _teleported:
					_teleported = true
					_player.rig.global_position = _phantom.ground_position() + Vector3(5.0, 0.0, 0.0)
				_aim_at_phantom()
				if _t > 16.0:
					_check("_reflect triggers evade + kills shard", false, "never visible")
					_phase = "shot_hud"
					_t = 0.0
		"shot_hud":
			# cam.mode 走参数服务：cam.step 每帧会按它复位 first_person，直接 set 会被翻回去。
			# 参数服务实例挂在 root 下（P/params.gd），按方法签名在根子节点里找。
			for n in get_tree().root.get_children():
				if n.has_method("set_value") and n.has_method("gets"):
					n.set_value("cam.mode", "first")
					break
			if _cam != null:
				_cam.set_first_person(true)
			_cam.pitch = -0.42
			if _t > 0.7:
				await _screenshot("hud_meters")
				_phase = "kill"
				_t = 0.0
		"kill":
			_player.hurt(9999.0, Vector3.UP, "死于 MX-04 的能量手里剑")
			_phase = "shot_death"
			_t = 0.0
		"shot_death":
			if _t > 0.8:
				await _screenshot("death_screen")
				_phase = "finish"
		"finish":
			_save_report()
			get_tree().quit()


func _open_level(index: int) -> void:
	print("[hud-smoke] opening level %d %s" % [index, Catalog.get_entry(index)[0]])
	TurnSession.open_level(index)


func _aim_at_phantom() -> void:
	if _phantom == null or not is_instance_valid(_phantom) or _cam == null:
		return
	var target: Vector3 = _phantom.center() if _phantom.has_method("center") else _phantom.global_position
	var to: Vector3 = target - _player.rig.global_position
	if to.length_squared() > 0.01:
		_cam.yaw = atan2(-to.x, -to.z)
		_cam.pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.2, 1.2)


func _screenshot(name: String) -> void:
	var dir := String(_args.get("shots", "/tmp/opencode/hud"))
	DirAccess.make_dir_recursive_absolute(dir)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [dir, name]
	image.save_png(path)
	print("[hud-smoke] screenshot %s" % path)


func _save_report() -> void:
	var dir := String(_args.get("shots", "/tmp/opencode/hud"))
	DirAccess.make_dir_recursive_absolute(dir)
	var fails := 0
	for c in _report["checks"]:
		if not c["ok"]:
			fails += 1
	_report["failures"] = fails
	var f := FileAccess.open("%s/report.json" % dir, FileAccess.WRITE)
	f.store_string(JSON.stringify(_report, "  "))
	f.close()
	print("[hud-smoke] failures=%d" % fails)
