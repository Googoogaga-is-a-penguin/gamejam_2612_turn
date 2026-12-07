extends Node3D
## 主循环：装配一切，跑固定步长的战斗模拟。
##
## 手感参数全部来自 P（~ 面板实时改）；按键全部来自 B（Esc 面板重绑）。

const GameHudScene = preload("res://src/game/hud.gd")
const ReplayScene = preload("res://src/game/replay.gd")
const FinishingShot = preload("res://src/game/finishing_shot.gd")
const Tuning = preload("res://src/ui/tuning.gd")
const BindsPanel = preload("res://src/ui/binds_panel.gd")
const WaveDeathCGScript = preload("res://core/wave_death_cg.gd")
const CombatPredictorScript = preload("res://core/combat_predictor.gd")
const SIM_DT := 1.0 / 60.0

var player: PlayerUnit
var cam: GameCam
var level: LevelUnit
var proj: Projectiles
var hud
var tuning
var binds

var hitstop := 0.0
var _finish := FinishingShot.new()
var _finish_hud_visible := true
var replay
var _cam_mode_before := ""
var _block_banner_cd := 0.0
var _open_frame := -1
var _last_state := ""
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
	set_process(false)
	var interface_font: Font = load("res://assets/fonts/ui_font.tres")
	if interface_font != null:
		ThemeDB.fallback_font = interface_font
	get_window().title = ProjectSettings.get_setting("application/config/name")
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
	cam.set_first_person(P.gets("cam.mode") == "first")

	level = preload("res://src/encounter/level.gd").new()
	level.name = "Level"
	add_child(level)
	level.setup(player, proj, cam)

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
		hud.show_banner(level.arena["name_cn"], level.arena["hint"], 5.0)
		hud.clear_death()
	hud.set_hint("左键攻击 · 配合 A/D/S 出方向斩 · 右键弹反 · ~ 参数 · Esc 暂停")

	replay = ReplayScene.new()
	replay.name = "Replay"
	add_child(replay)
	replay.setup(player, level, proj)
	_init_wave_cg_systems()

	if has_meta(&"defer_start_level"):
		return
	level.start_level(0)
	set_process(true)
	Snd.set_arena(level.arena)
	get_window().focus_exited.connect(_release_mouse)
	if _mouse_capture_enabled:
		hud.set_hint("")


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
			level.start_level(0)
	set_process(true)
	Snd.set_arena(level.arena)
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
	if not _menus_open() and frames != _open_frame:
		if B.just("tuning"):
			tuning.open()
			_release_mouse()
			_open_frame = frames + 1
		if B.just("pause"):
			_open_pause()
		if B.just("restart"):
			restart_level()
		if B.just("hud_toggle"):
			hud.set_hud_visible(not hud.visible)

	_block_banner_cd = maxf(0.0, _block_banner_cd - delta)
	if _menus_open() or (_mouse_capture_enabled and not _owns_mouse_capture):
		return

	Snd.sync_params()
	if B.just("audio_test"):
		Snd.test_surround()
	if B.just("replay_toggle") and not _finish.active:
		if replay.active:
			replay.stop()
			P.set_value("cam.mode", _cam_mode_before)
		else:
			_cam_mode_before = P.gets("cam.mode")
			P.set_value("cam.mode", "third")
			replay.start()
			hud.set_state("回放中")

	var dt := minf(delta, 0.05) * P.getf("rules.time_scale")
	if _finish.active:
		dt = _advance_finishing_shot(minf(delta, 0.05))
		if is_zero_approx(dt):
			return
	if Fx != null:
		Fx.time_scale = _finish.rate() if _finish.active else 1.0
	if hitstop > 0.0:
		hitstop = maxf(0.0, hitstop - delta)
		if P.getb("rules.hitstop") and not _finish.active:
			dt *= 0.06
			if Fx != null:
				Fx.time_scale = 0.06

	# ---------------- 回放模式：不模拟，只写回录下来的变换
	if replay.active:
		replay.step(dt)
		cam.step(dt, level.arena)
		level.constrain_camera()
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
		if _step_simulation(dt, false):
			return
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
		if level.arena.get("height_test", false):
			hud.show_banner("本关通过", "区域已肃清", 1.4)
	elif level.state == "finished" and _last_state != "finished":
		hud.show_banner("全部通关", "按 R 重开本关", 6.0)
	if not is_cg_active():
		_last_state = level.state

	# ---------------- 相机 / HUD
	if _finish.active:
		_finish.frame(cam.camera, Fx.shake_amount)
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
	var approach: String = level.approach_hint()
	if not approach.is_empty():
		hud.set_state(approach)


func _advance_finishing_shot(delta: float) -> float:
	var simulation_dt := _finish.advance(delta, replay)
	var rate := _finish.rate()
	if _finish.windup_now:
		Snd.play_at("swing_heavy", _finish.point, {"gain": 1.05, "rate": 0.78})
	if _finish.impact_now:
		if _finish.target.has_method("show_fatal_damage"):
			_finish.target.show_fatal_damage(_finish.point)
		Snd.play_at("clang", _finish.point, {"gain": 1.05, "rate": 0.84, "prio": 4})
		Snd.play_at("hit", _finish.point, {"gain": 1.78, "rate": 0.76, "prio": 4})
		Fx.critical_strike(_finish.point, _finish.impact_force)
		Fx.screen_flash(0.085, Color(0.66, 0.88, 1.0))
	if _finish.early_reaction_dt > 0.0:
		_finish.target.advance_fatal_reaction(_finish.early_reaction_dt, rate)
	if _finish.complete():
		_end_finishing_shot()
	elif is_zero_approx(simulation_dt):
		Fx.time_scale = rate
		var rig = player.rig
		var drawing_arc := _finish.age > _finish.hit_at * 0.28
		rig.blade_trail.tick(delta * rate, drawing_arc)
		if drawing_arc:
			rig.blade_trail.add_sample(rig.blade_base.global_position, rig.blade_tip.global_position, Color(0.55, 0.83, 1.0))
		_finish.frame(cam.camera, 0.0)
	return simulation_dt


func _end_finishing_shot() -> void:
	if _finish.active:
		_finish.active = false
		hud.set_hud_visible(_finish_hud_visible)
		player.rig.set_first_person_view(cam.first_person)
		cam.snap(level.arena)


func _on_combat_event(ev: Dictionary, record_event := true) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	if record_event:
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
			var enemy = ev.get("enemy")
			if ev["kind"] == "kill" and enemy != null and enemy.has_method("show_fatal_damage"):
				var contact: Vector3 = ev.get("contact", pos)
				var travel: Vector3 = ev.get("travel", Vector3.UP)
				var force: Vector3 = ev.get("force", travel)
				enemy.show_fatal_damage(contact)
				Fx.critical_strike(contact, force)
			elif Fx != null:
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


func step_cg_substep(step_dt: float = SIM_DT) -> void:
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


func _step_simulation(dt: float, is_cg_substep: bool) -> bool:
	var pre_monitored := false
	var pre_target: Node = null
	if not is_cg_substep and _cg_controller != null and _combat_predictor != null and not is_cg_active():
		pre_monitored = CombatPredictorScript.should_monitor(level, player)
		if pre_monitored:
			pre_target = _find_last_wave_target()
			if _combat_predictor.has_method("try_pre_step_trigger") and _combat_predictor.try_pre_step_trigger(self, _cg_controller, level, player, _player_or_proj_imminent()):
				return false
	sim_tick += 1
	sim_time_s += dt
	var ctx := level.context()
	ctx["sim_tick"] = sim_tick
	ctx["sim_time_s"] = sim_time_s
	ctx["rng_state"] = sim_rng_state
	if player.alive:
		level.prepare_player()
		player.step(dt, level.arena, level.enemies)
		level.constrain_player()
		player.blade_terrain.advance_player(player.rig, dt, player.swing_serial, Snd, Fx, level.get("geometry"))
	level.step(dt, ctx)
	if not is_cg_substep or _cg_controller == null:
		cam.step(dt, level.arena)
		level.constrain_camera()
	var terrain_clear: Callable = level.terrain_blade_clear
	var targets: Array = level.combat_targets() if level.has_method("combat_targets") else level.enemies
	var p_events := Combat.player_swing(player, targets, cam, level.arena.get("walls", []), replay, dt)
	var final_hit := {}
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
				last_killed_target = hit_target as Node
				fast_kill_ev = ev
		if ev["kind"] == "kill" and ev["enemy"] == level.finishing_enemy:
			final_hit = ev
			replay.note_event("kill", ev["pos"])
		else:
			_on_combat_event(ev)
	for e in level.enemies:
		if is_instance_valid(e) and e.alive and level.melee_clear(e.center(), player.rig.global_position + Vector3(0, 2.3, 0)):
			var r := Combat.enemy_swing(e, player, terrain_clear if e.kind == "duelist" else Callable())
			if r.get("hit", false) == true:
				Snd.play_at("hit", r.get("pos", Vector3.ZERO), {"gain": 1.1})
				if Fx != null:
					Fx.screen_flash(0.3, Color(0.9, 0.1, 0.1))
				hitstop = maxf(hitstop, 0.04)
			elif r.get("parried", false) == true:
				_on_melee_parry(r)
	replay.record(dt)
	if not final_hit.is_empty():
		var df_script = load("res://core/death_field.gd")
		var use_wave_cg: bool = (df_script != null and df_script.find(level) != null) \
			or (level.has_method("supports_wave_death_cg") and level.call("supports_wave_death_cg") == true)
		if use_wave_cg:
			_on_combat_event(final_hit, false)
		elif not is_cg_substep and _finish.begin(final_hit, player, level, replay):
			proj.clear_all()
			hitstop = 0.0
			_finish_hud_visible = hud.visible
			hud.set_hud_visible(false)
			player.rig.set_first_person_view(false)
			player.rig.blade_trail.clear()
			_advance_finishing_shot(0.0)
			return true
		else:
			_on_combat_event(final_hit, false)
	if not is_instance_valid(level.finishing_enemy) or (level.has_method("supports_wave_death_cg") and level.call("supports_wave_death_cg") == true):
		var proj_events := proj.step(dt, ctx)
		var rng_v: Variant = ctx.get("rng_state", sim_rng_state)
		sim_rng_state = int(rng_v) if rng_v != null else sim_rng_state
		for ev in proj_events:
			if ev.get("kind", "") == "enemy_hit":
				var pe: Variant = ev.get("enemy", null)
				if pe is Node and is_instance_valid(pe) and pe.get("alive") != true:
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
	return false


func restart_level() -> void:
	_reset_sim_state()
	_end_finishing_shot()
	level.start_level(level.index)
	_connect_player_action_hook()
	_sync_predict_always()
	hitstop = 0.0
	replay.clear()
	TurnSession.request_gameplay_control()


func next_level() -> void:
	restart_level()
