extends Node3D
## 主循环：装配一切，跑固定步长的战斗模拟。
##
## 手感参数全部来自 P（~ 面板实时改）；按键全部来自 B（Esc 面板重绑）。

const GameHudScene = preload("res://src/game/hud.gd")
const ReplayScene = preload("res://src/game/replay.gd")
const Tuning = preload("res://src/ui/tuning.gd")
const BindsPanel = preload("res://src/ui/binds_panel.gd")
const WaveDeathCGScript = preload("res://core/wave_death_cg.gd")
const CombatPredictorScript = preload("res://core/combat_predictor.gd")
const SIM_DT := 1.0 / 60.0

@export var arena_builder: Script
@export var level_implementation: Script
@export var start_in_first_person := true
@export var advance_on_finish := false
@export var camera_distance := 20.0
@export var camera_height := -1.0

var player: PlayerUnit
var cam: GameCam
var level: LevelUnit
var proj: Projectiles
var hud
var tuning
var binds

var hitstop := 0.0
var replay
var _cam_mode_before := ""
var _block_banner_cd := 0.0
var _parry_snd_cd := 0.0
var _open_frame := -1
var _last_state := ""
var _was_in_cinematic := false
var _snd_sync_tick := 0
var _owns_mouse_capture := false
var _mouse_capture_enabled := DisplayServer.get_name() != "headless" and "--no-mouse-capture" not in OS.get_cmdline_user_args()
var sim_tick: int = 0
var sim_time_s: float = 0.0
var sim_rng_state: int = 0x70422612
var cg_active: bool = false
var _cg_controller = null
var _combat_predictor = null
var _sim_accum: float = 0.0


func _ready() -> void:
	_init_phase_rig()
	_init_phase_systems()
	if has_meta(&"defer_start_level"):
		return
	level.start_level()
	_init_phase_finalize()


func run_async_init(loading: Node = null) -> void:
	if is_instance_valid(loading):
		await get_tree().process_frame
	if level != null and level.has_method("prepare_arena_async"):
		await level.call("prepare_arena_async", loading)
	if level != null:
		if is_instance_valid(loading):
			loading.call("set_stage", "正在挂载场景与敌方单位", 0.74)
			await get_tree().process_frame
		if level.has_method("start_level_async"):
			await level.call("start_level_async", loading)
		else:
			level.start_level()
	_init_phase_finalize()


func _init_phase_rig() -> void:
	proj = Projectiles.new()
	proj.name = "Projectiles"
	add_child(proj)

	cam = GameCam.new()
	cam.name = "Camera"
	add_child(cam)

	player = PlayerUnit.new()
	player.name = "Player"
	add_child(player)
	player.set_camera(cam)
	player.projectiles = proj
	cam.set_rig(player.rig)
	cam.pitch = -0.16
	P.set_value("cam.mode", "first" if start_in_first_person else "third")
	P.set_value("cam.distance", camera_distance)
	if camera_height >= 0.0:
		P.set_value("cam.height", camera_height)
	cam.set_first_person(start_in_first_person)


func _init_phase_systems() -> void:
	level = LevelUnit.new() if level_implementation == null else level_implementation.new()
	level.name = "Level"
	add_child(level)
	level.setup(player, proj, cam, arena_builder)

	hud = GameHudScene.new()
	hud.name = "Hud"
	add_child(hud)

	tuning = Tuning.new()
	tuning.name = "Tuning"
	add_child(tuning)

	binds = BindsPanel.new()
	binds.name = "Binds"
	add_child(binds)

	level.on_level_changed = func(i: int, name_cn: String, hint: String) -> void:
		hud.set_level(i, name_cn, hint)
		hud.show_banner("第 %d 关" % (i + 1), name_cn, P.getf("rules.banner_time"))
		hud.clear_death()
	hud.set_hint("左键攻击 · 配合 A/D/S 出方向斩 · 右键弹反 · ~ 参数 · Esc 暂停")

	replay = ReplayScene.new()
	replay.name = "Replay"
	add_child(replay)
	replay.setup(player, level, proj)
	_init_wave_cg_systems()


func _init_phase_finalize() -> void:
	get_window().focus_exited.connect(_release_mouse)
	if _mouse_capture_enabled:
		hud.set_hint("")



func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_mouse()


func _exit_tree() -> void:
	if _cg_controller != null and _cg_controller.has_method("abort_and_restore"):
		_cg_controller.abort_and_restore()
	if _combat_predictor != null and _combat_predictor.has_method("shutdown"):
		_combat_predictor.shutdown()
	_release_mouse()


func _release_mouse() -> void:
	if _owns_mouse_capture:
		_owns_mouse_capture = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.set_hint("")


func _menus_open() -> bool:
	return (tuning != null and tuning.is_open()) or (binds != null and binds.is_open())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if _mouse_capture_enabled and not _owns_mouse_capture and not _menus_open() and get_window().has_focus():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_owns_mouse_capture = true
			hud.set_hint("左键攻击 · 配合 A/D/S 出方向斩 · 右键弹反 · ~ 参数 · Esc 暂停")
			return
	if _menus_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_close_menus()
			return
		if binds.is_open():
			binds.handle_input(event)
		else:
			tuning.handle_input(event)
		return
	if event is InputEventMouseMotion and _owns_mouse_capture:
		if not is_cg_active() and (player == null or not player.input_locked):
			cam.look(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_open_pause()


func _close_menus() -> void:
	tuning.close()
	binds.close()
	_release_mouse()
	# 关键：同一帧里 Esc 既关菜单又会被 B.just("pause") 轮询到，导致"关不掉"
	# 把本帧标记成"刚关闭"，跳过这一帧的热键轮询
	_open_frame = Engine.get_process_frames() + 1


func _open_pause() -> void:
	binds.open()
	_release_mouse()
	_open_frame = Engine.get_process_frames() + 1


func _process(delta: float) -> void:
	var frames := Engine.get_process_frames()
	var in_cinematic := level != null and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic"))
	if not _menus_open() and frames != _open_frame:
		if B.just("tuning"):
			tuning.open()
			_release_mouse()
			_open_frame = frames + 1
		if B.just("pause"):
			_open_pause()
		if not in_cinematic:
			if B.just("restart"):
				if level != null and level.state == "dead":
					restart_level()
				elif player != null and player.alive and level != null and level.state not in ["dead", "clear", "finished"]:
					if not P.getb("rules.god_mode"):
						player.invuln = 0.0
						player.hp = 0.0
					player.hurt(99999.0, Vector3.ZERO, "死于高维力量介入失控混乱死")
					if not player.alive and level.state != "dead" and level.state != "finished":
						level.on_player_died()
						hud.flash_death(player.last_cause if player.last_cause != "" else "你死了")
						hud.show_banner("", "", 0.01)
						_last_state = level.state
		if B.just("hud_toggle"):
			hud.set_hud_visible(not hud.visible)

	_block_banner_cd = maxf(0.0, _block_banner_cd - delta)
	_parry_snd_cd = maxf(0.0, _parry_snd_cd - delta)
	if _menus_open():
		return
	if level.step_cinematic(minf(delta, 0.05)):
		_was_in_cinematic = true
		if level.state == "finished" and advance_on_finish:
			next_level()
		return
	if _was_in_cinematic:
		_was_in_cinematic = false
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		if cam.camera != null:
			cam.camera.make_current()
		cam.snap(level.arena)
	if _mouse_capture_enabled and not _owns_mouse_capture:
		return

	_snd_sync_tick = (_snd_sync_tick + 1) & 15
	if _snd_sync_tick == 1:
		Snd.sync_params()
	if B.just("audio_test"):
		Snd.test_surround()
	if B.just("replay_toggle"):
		if replay.active:
			replay.stop()
			P.set_value("cam.mode", _cam_mode_before)
		else:
			_cam_mode_before = P.gets("cam.mode")
			P.set_value("cam.mode", "third")
			replay.start()
			hud.set_state("回放中")

	var dt := minf(delta, 0.05) * P.getf("rules.time_scale")
	if Fx != null:
		Fx.time_scale = 1.0
	if hitstop > 0.0:
		hitstop = maxf(0.0, hitstop - delta)
		if P.getb("rules.hitstop"):
			dt *= 0.06
			if Fx != null:
				Fx.time_scale = 0.06

	# ---------------- 回放模式：不模拟，只写回录下来的变换
	if replay.active:
		replay.step(dt)
		cam.step(dt, level.arena)
		var evs := ""
		for ev in replay.cur_events:
			evs += "  [%s]" % String(ev["k"])
		hud.set_state("回放 %.0f%% · Del 退出 · 橙十字=刀身判定圆盘  青圈=敌人判定件  绿/红叉=命中/被格挡%s"
			% [replay.progress() * 100.0, evs])
		hud.set_first_person(false)
		return

	# ---------------- 模拟
	if is_cg_active():
		if _cg_controller != null and _cg_controller.get("active") == true and _cg_controller.has_method("step_and_render"):
			_cg_controller.step_and_render(delta, self)
		else:
			var real_dt := clampf(delta / maxf(Engine.time_scale, 0.0001), 0.0, 0.05)
			_step_cg_frame(real_dt)
	else:
		_sync_predict_always()
		_step_simulation(dt, false)
		if _combat_predictor != null and _combat_predictor.has_method("tick") and not is_cg_active():
			_combat_predictor.tick(self, dt)

	# 死亡
	if is_cg_active():
		if level != null and level.state == "clear":
			level.state_t = 0.0
	elif not player.alive and level.state != "dead" and level.state != "finished":
		level.on_player_died()
		hud.flash_death(player.last_cause if player.last_cause != "" else "你死了")
		hud.show_banner("", "", 0.01)
	elif level.state == "clear" and _last_state != "clear":
		Snd.play_2d("victory", {"gain": 1.0, "prio": 5})
		hud.show_banner("本关通过", "下一关即将开始…", 1.4)
	elif level.state == "finished" and _last_state != "finished":
		if advance_on_finish:
			next_level()
		else:
			var restart_key: String = B.event_text("restart")
			var restart_hint := "" if restart_key == "—" else "按 %s 重开本关" % restart_key
			hud.show_banner("全部通关", restart_hint, 6.0)
	if not is_cg_active():
		_last_state = level.state

	# ---------------- 相机 / HUD
	hud.set_enemy_count(level.alive_count(), level.total_enemies)
	hud.set_first_person(cam.first_person)
	hud.set_markers(level.build_markers())
	var blocking := 0
	for e in level.enemies:
		if is_instance_valid(e) and e.alive and e.blocks_when_seen() \
				and (e.is_in_view(cam.camera) if e.has_method("is_in_view") else Vision.is_visible(cam.camera, e.center(), e.mark_radius())):
			blocking += 1
	if player.is_parrying():
		var tag := player.parry_plan_label()
		hud.set_state("弹反窗口 %.0f%%%s" % [player.parry_progress() * 100.0,
			(" · 架刀：" + tag) if tag != "" else ""])
	elif player.is_guard_up():
		hud.set_state("刀还架着（收势中）· 架刀：%s" % player.parry_plan_label())
	elif blocking > 0:
		hud.set_state("⚠ 画面里 %d 个敌人在格挡 —— 转开视线" % blocking)
	elif player.rig.is_attacking:
		hud.set_state("出刀中 · %s" % player.rig.attack_name)
	else:
		hud.set_state("")


func _on_combat_event(ev: Dictionary) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	replay.note_event(String(ev["kind"]), pos)
	match String(ev["kind"]):
		"block":
			# 被格挡 = 它在你画面里。反馈要醒目到不可能忽略：
			Snd.play_at("clang", pos, {"gain": 1.6, "prio": 4})
			if Fx != null:
				Fx.clang(pos, ev.get("normal", Vector3.UP))
				Fx.impact_ring(pos, 3.4, 1.6)
				Fx.screen_flash(0.22, Color(0.45, 0.9, 1.0))
				Fx.shake(0.7)
			hud.flash_block()
			if _block_banner_cd <= 0.0:
				_block_banner_cd = 1.2
				var side: String = "左"
				var ve = ev.get("enemy")
				if ve != null and is_instance_valid(ve) and cam != null:
					var to: Vector3 = ve.center() - player.rig.global_position
					var right: Vector3 = cam.flat_right()
					side = "右" if to.dot(right) > 0.0 else "左"
				hud.show_banner("被格挡", "它在你画面里 —— 朝边缘箭头的方向转身，再用%s斩（%s键）" % [side, "D" if side == "右" else "A"], 1.0)
		"hit", "kill":
			Snd.play_at("hit", pos, {"gain": 0.9})
			if Fx != null:
				Fx.spark(pos, ev.get("normal", Vector3.UP), 1.2)
			hitstop = maxf(hitstop, P.getf("attack.%s.hitstop" % player.last_attack))
			if String(ev["kind"]) == "kill":
				if Fx != null:
					Fx.shake(0.9)


## 架住敌人一刀：免伤 + 被击退，给足反馈（击退本身在 Combat 里就生效了）
func _on_melee_parry(r: Dictionary) -> void:
	var pos: Vector3 = r.get("pos", Vector3.ZERO)
	replay.note_event("parry", pos)
	hitstop = maxf(hitstop, P.getf("parry.block_hitstop"))
	if _parry_snd_cd <= 0.0:
		_parry_snd_cd = 0.045
		Snd.play_at("parry", pos, {"gain": 1.25, "prio": 4})
	if Fx != null:
		Fx.clang(pos, r.get("normal", Vector3.UP))
		Fx.impact_ring(pos, 2.8, 1.3)
		Fx.screen_flash(0.16, Color(0.55, 0.95, 1.0))
		Fx.shake(0.8)
	hud.flash_parry()


func _on_projectile_event(ev: Dictionary) -> void:
	match String(ev["kind"]):
		"parry":
			# 高频格挡时同一帧会有多颗弹同时弹反：短冷却只保留一记刀鸣，避免叠成爆音。
			if _parry_snd_cd <= 0.0:
				_parry_snd_cd = 0.045
				Snd.play_at("parry", ev.get("pos", Vector3.ZERO), {"gain": 1.1})
			hud.set_state("弹反成功！")
		"counter":
			hud.set_state("它补射了一箭拦截！")
		"clash":
			Snd.play_at("clang", ev.get("pos", Vector3.ZERO), {"gain": 0.7})
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 1.4)
		"wall":
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 0.5)
		"player_hit":
			if not player.alive:
				hud.flash_death(player.last_cause if player.last_cause != "" else "你被击中")
		"enemy_hit":
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 1.0)


func _init_wave_cg_systems() -> void:
	if _cg_controller == null:
		_cg_controller = WaveDeathCGScript.new()
		_cg_controller.name = "WaveDeathCG"
		add_child(_cg_controller)
	if _cg_controller.has_method("setup"):
		_cg_controller.setup(self)
	if _combat_predictor == null:
		_combat_predictor = CombatPredictorScript.new()
		_combat_predictor.name = "CombatPredictor"
		add_child(_combat_predictor)
	if _combat_predictor.has_method("ensure_started"):
		_combat_predictor.ensure_started()
	_sync_predict_always()
	_connect_player_action_hook()


func _connect_player_action_hook() -> void:
	if player != null and is_instance_valid(player):
		player.on_combat_action = func(kind: StringName, move_id: StringName) -> void:
			if _combat_predictor != null and _combat_predictor.has_method("on_player_action"):
				_combat_predictor.on_player_action(level, player, kind, move_id)


func _sync_predict_always() -> void:
	if _combat_predictor == null or not _combat_predictor.has_method("set_predict_always"):
		return
	var pa := P.getb("rules.predict_always") or ("--predict-always" in OS.get_cmdline_user_args())
	if TurnSession.has_method("is_predict_always"):
		pa = pa or bool(TurnSession.call("is_predict_always"))
	_combat_predictor.set_predict_always(pa)


func _find_last_wave_target() -> Node:
	if level == null:
		return null
	var list: Array = level.combat_targets() if level.has_method("combat_targets") else level.enemies
	for e in list:
		if e != null and is_instance_valid(e) and e.get("alive") == true:
			var k: Variant = e.get("kind")
			var eid: Variant = e.get("enemy_id")
			if (k != null and str(k) == "hub") or (eid != null and str(eid) == "energy_hub"):
				continue
			return e as Node
	return null


func _player_or_proj_imminent() -> bool:
	if player != null and player.alive:
		if player.rig != null and player.rig.in_hit_window():
			return true
		if player.is_guard_up():
			return true
	if proj != null:
		for it in proj.items:
			if it is Dictionary and it.get("alive", false) == true and it.get("owner", "") == "player" and it.get("spent", false) != true:
				return true
	return false


func _combat_predictor_has_inflight() -> bool:
	if _combat_predictor == null or not _combat_predictor.has_method("get_metrics"):
		return false
	var m: Dictionary = _combat_predictor.get_metrics()
	return m.get("worker_busy", false) == true or m.get("has_pending", false) == true


func _handle_fast_kill_race(target_enemy: Node, _kill_ev: Dictionary) -> void:
	if _combat_predictor != null and _combat_predictor.has_method("handle_fast_kill_race"):
		_combat_predictor.handle_fast_kill_race(self, _cg_controller, target_enemy)


func set_cg_controller(ctrl) -> void:
	_cg_controller = ctrl


func set_combat_predictor(pred) -> void:
	_combat_predictor = pred


func set_cg_active(active: bool) -> void:
	cg_active = active
	_sim_accum = 0.0
	if player != null:
		player.det_mode = active
		if not active:
			player.input_locked = false
			player.cg_invuln = false


func is_cg_active() -> bool:
	return cg_active or (_cg_controller != null and _cg_controller.get("active") == true)


func _reset_sim_state() -> void:
	if _cg_controller != null and _cg_controller.has_method("abort_and_restore"):
		_cg_controller.abort_and_restore()
	cg_active = false
	_sim_accum = 0.0
	sim_tick = 0
	sim_time_s = 0.0
	sim_rng_state = 0x70422612
	if player != null:
		player.det_mode = false
		player.input_locked = false
		player.cg_invuln = false


func _step_external_traffic(step_dt: float) -> void:
	if level == null:
		return
	var mods: Variant = level.get("modules")
	if mods is Dictionary:
		var tr: Variant = (mods as Dictionary).get("traffic")
		if tr != null and is_instance_valid(tr) and tr.has_method("external_step"):
			tr.call("external_step", step_dt)


func step_cg_substep(step_dt: float = SIM_DT) -> void:
	_step_external_traffic(step_dt)
	_step_simulation(step_dt, true)


func _step_cg_frame(real_dt: float) -> void:
	if _cg_controller != null and _cg_controller.has_method("advance_frame"):
		_cg_controller.advance_frame(self, real_dt)
		return
	var cg_scale := Engine.time_scale
	if _cg_controller != null and _cg_controller.has_method("get_time_scale"):
		cg_scale = float(_cg_controller.get_time_scale())
	_sim_accum += real_dt * cg_scale
	var substeps := 0
	while _sim_accum >= SIM_DT and substeps < 6:
		_sim_accum -= SIM_DT
		step_cg_substep(SIM_DT)
		substeps += 1
	if _cg_controller != null and _cg_controller.has_method("post_step_visual"):
		_cg_controller.post_step_visual(_sim_accum / SIM_DT, real_dt)


func _step_simulation(dt: float, is_cg_substep: bool) -> void:
	var pre_monitored := false
	var pre_target: Node = null
	if not is_cg_substep and _cg_controller != null and _combat_predictor != null and not is_cg_active():
		pre_monitored = CombatPredictorScript.should_monitor(level, player)
		if pre_monitored:
			pre_target = _find_last_wave_target()
			if _combat_predictor.has_method("try_pre_step_trigger") and _combat_predictor.try_pre_step_trigger(self, _cg_controller, level, player, _player_or_proj_imminent()):
				return
	sim_tick += 1
	sim_time_s += dt
	var ctx := level.context()
	ctx["sim_tick"] = sim_tick
	ctx["sim_time_s"] = sim_time_s
	ctx["rng_state"] = sim_rng_state
	if player.alive:
		var previous: Vector3 = player.rig.global_position
		player.step(dt, level.arena, level.enemies)
		level.constrain_player(previous)
		player.blade_terrain.advance_player(player.rig, dt, player.swing_serial, Snd, Fx, level.get("geometry"))
	level.step(dt, ctx)
	if not is_cg_substep or _cg_controller == null:
		cam.step(dt, level.arena)
	elif _cg_controller.has_method("sync_sim_vision_camera"):
		_cg_controller.call("sync_sim_vision_camera")
	var targets: Array = level.combat_targets() if level.has_method("combat_targets") else level.enemies
	var p_events := Combat.player_swing(player, targets, cam, level.arena.get("walls", []), replay, dt)
	var fast_kill_ev: Dictionary = {}
	var last_killed_target: Node = null
	for ev in p_events:
		if ev.get("kind", "") in ["hit", "kill"]:
			ev["causal_action_id"] = player.active_action_id
			ev["causal_kind"] = &"slash"
			var hit_target: Variant = ev.get("enemy", null)
			if is_instance_valid(hit_target):
				if hit_target.has_method("set_causal_hit"):
					hit_target.set_causal_hit(player.active_action_id, &"slash")
				elif hit_target is Object:
					hit_target.set_meta(&"causal_action_id", player.active_action_id)
					hit_target.set_meta(&"causal_kind", &"slash")
			if ev.get("kind", "") == "kill" and hit_target is Node and is_instance_valid(hit_target):
				var hk: Variant = hit_target.get("kind")
				var heid: Variant = hit_target.get("enemy_id")
				if not ((hk != null and str(hk) == "hub") or (heid != null and str(heid) == "energy_hub")):
					last_killed_target = hit_target as Node
					fast_kill_ev = ev
		_on_combat_event(ev)
	for e in level.enemies:
		if is_instance_valid(e) and e.alive:
			var r := Combat.enemy_swing(e, player)
			if r.get("hit", false) == true:
				Snd.play_at("hit", r.get("pos", Vector3.ZERO), {"gain": 1.1})
				if Fx != null:
					Fx.screen_flash(0.3, Color(0.9, 0.1, 0.1))
				hitstop = maxf(hitstop, 0.04)
			elif r.get("parried", false) == true:
				_on_melee_parry(r)
	replay.record()
	var proj_events := proj.step(dt, ctx)
	var rng_v: Variant = ctx.get("rng_state", sim_rng_state)
	sim_rng_state = int(rng_v) if rng_v != null else sim_rng_state
	for ev in proj_events:
		if ev.get("kind", "") == "enemy_hit":
			var pe: Variant = ev.get("enemy", null)
			if pe is Node and is_instance_valid(pe) and pe.get("alive") != true:
				var pk: Variant = pe.get("kind")
				var peid: Variant = pe.get("enemy_id")
				if not ((pk != null and str(pk) == "hub") or (peid != null and str(peid) == "energy_hub")):
					last_killed_target = pe as Node
					fast_kill_ev = ev
		_on_projectile_event(ev)
	var wave_cleared_now := pre_monitored and not is_cg_active() \
		and level.has_method("current_wave_alive_count") and int(level.call("current_wave_alive_count")) == 0 \
		and not (level.has_method("has_pending_wave_reinforcements") and bool(level.call("has_pending_wave_reinforcements")))
	if wave_cleared_now:
		var race_target: Node = last_killed_target if (last_killed_target != null and is_instance_valid(last_killed_target)) else pre_target
		if race_target != null and is_instance_valid(race_target):
			_handle_fast_kill_race(race_target, fast_kill_ev)


func restart_level() -> void:
	_reset_sim_state()
	level.start_level()
	_connect_player_action_hook()
	_sync_predict_always()
	hitstop = 0.0
	TurnSession.request_gameplay_control()


func next_level() -> void:
	if level.can_advance():
		TurnSession.advance_level()
