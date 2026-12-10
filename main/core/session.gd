extends Node

const MENU := "res://ui/menu/menu.tscn"
const Catalog = preload("res://core/level_catalog.gd")
const LevelProgress = preload("res://core/level_progress.gd")
const LevelLoading = preload("res://ui/loading/level_loading.gd")
const CgSkipPrompt = preload("res://ui/cg_skip_prompt.gd")
const PauseMenu = preload("res://ui/pause/pause_menu.gd")
const NavDebugView = preload("res://core/nav_debug_view.gd")
const ShaderPrewarmer = preload("res://core/shader_prewarmer.gd")
const RuntimeCache = preload("res://core/runtime_cache.gd")
const CookedAssets = preload("res://core/cooked_assets.gd")
const DeathFractureRef = preload("res://core/death_fracture.gd")
const Style = preload("res://ui/turn_style.gd")
const LevelFilm = preload("res://ui/replay/level_film.gd")
const OPTIONS_PATH := "user://turn_options.cfg"
const LEVEL_MUSIC := {
	"cargo_hold_02": "cargo_opening",
	"galleria": "calm_combat",
	"panopticon": "calm_combat",
	"warehouse": "intense_combat",
	"city_street": "intense_combat",
	"roof_entry": "intense_combat",
	"rooftop_parkour": "intense_combat",
	"antenna_plaza": "fold_boss",
	"space_hull": "calm_combat",
	"hangar": "leviathan_boss",
}
## Full-track mean volume (dBFS, measured via ffmpeg volumedetect) for each music cue.
## Unified to the 7-track average (-14.07 dBFS) so every track plays at consistent average loudness.
const MUSIC_TARGET_MEAN_DB := -14.07
const MUSIC_BASE_GAIN := 0.38 * 1.5 # 1.5x BGM loudness: (Master=100, Music=100) matches old (Master=150, Music=100)
const MUSIC_MEAN_DB := {
	"calm_combat": -15.4,
	"cargo_opening": -12.7,
	"ending": -17.6,
	"fold_boss": -12.9,
	"intense_combat": -14.2,
	"leviathan_boss": -13.0,
	"menu_space": -12.7,
}

const AUTHORED_SCREEN_EFFECTS := &"turn_authored_screen_effects"
# x is the general scale; y preserves the parkour level's lower baseline.
const QUALITY_SCALES := {
	"standard": Vector2(1.0, 0.67),
	"balanced": Vector2(0.77, 0.59),
	"performance": Vector2(0.60, 0.50),
}

enum MenuPage { HOME, LEVELS }

var menu_page := MenuPage.HOME
var intro_played := false
var selected_level_index := 0
var progress := LevelProgress.new()
var progress_save_failed := false
var _active := -1
var _changing := false
var _music := AudioStreamPlayer.new()
var _music_cue := ""
var _music_gain := 0.0
var _music_paused_pos := 0.0
var _services: Script
var _arguments := PackedStringArray()
var _options := ConfigFile.new()
var _pause_menu: PauseMenu
var _hud_was_visible := true
var _resume_mouse := false
var _mode_before_minimize := Window.MODE_MINIMIZED
var _home_settings: PauseMenu
var _home_focus: Control
var _loading: LevelLoading
var _cg_skip_prompt: CgSkipPrompt
var _cg_skip_frame := -10
var _cg_skip_unlock_msec := 0
var _cg_control_pending := false
var _shared_cooked_warmed := false
var _film: LevelFilm
var shader_prewarmer: TurnShaderPrewarmer
var _debug_hud: CanvasLayer
var _debug_panel: PanelContainer
var _debug_label: Label
var _debug_on := false
var _debug_samples := PackedFloat32Array()
var _debug_cursor := 0
var _debug_filled := 0
var _debug_gpu_ms := 0.0
var _debug_gpu_tick := 0
var _god_mode := false
var _predict_always := false
var _registered_wave_cg: Variant = null
var _god_mode_badge: Label
const DEBUG_SAMPLES := 240
## GPU 时间查询是同步型（驱动要等管线回读），每帧调会把 10–100ms 的
## 查询等待周期性打进帧时间 —— 实测就是 ~140ms 尖峰的来源之一。
## 显示上 0.5s 精度足够，降频到每 30 帧查一次、其余帧用缓存值。
const DEBUG_GPU_INTERVAL := 30
var _nav_view: Node3D
var _solids_view: Node3D
var _collisions_hint := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	progress.load_progress()
	selected_level_index = maxi(0, progress.resume_index())
	if _options.load(OPTIONS_PATH) == OK and _options.has_section_key("game", "display.fullscreen"):
		_set_fullscreen(bool(_options.get_value("game", "display.fullscreen")))
	_music.name = "BackgroundMusic"
	_music.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_music)
	_music.finished.connect(_on_music_finished)
	play_music("menu_space")
	_set_vsync(bool(get_option("display.vsync", false)))
	_apply_render_options()
	_build_debug_hud()
	_build_god_mode_badge()
	_film = LevelFilm.new()
	_film.name = "LevelFilm"
	add_child(_film)
	_film.closed.connect(_on_film_closed)
	_cg_skip_prompt = CgSkipPrompt.new()
	_cg_skip_prompt.name = "CgSkipPrompt"
	add_child(_cg_skip_prompt)
	shader_prewarmer = ShaderPrewarmer.new()
	shader_prewarmer.name = "ShaderPrewarmer"
	shader_prewarmer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(shader_prewarmer)
	shader_prewarmer.start_startup_precompile.call_deferred()
	get_window().focus_exited.connect(_pause_on_focus_loss)
	get_window().focus_entered.connect(_restore_minimized_mode, CONNECT_DEFERRED)


func _exit_tree() -> void:
	skip_cinematic()
	_music.stop()
	_music.stream = null
	RuntimeCache.flush()
	CookedAssets.clear_cache()
	DeathFractureRef._geo.clear()
	DeathFractureRef._templates.clear()


func _build_debug_hud() -> void:
	_debug_hud = CanvasLayer.new()
	_debug_hud.name = "DebugHud"
	_debug_hud.layer = 90
	_debug_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	_debug_hud.visible = false
	add_child(_debug_hud)
	_debug_panel = PanelContainer.new()
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.015, 0.025, 0.04, 0.84)
	style.border_color = Color(0.34, 0.94, 1.0, 0.75)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	_debug_panel.add_theme_stylebox_override("panel", style)
	_debug_hud.add_child(_debug_panel)
	_debug_panel.set_anchors_and_offsets_preset(
		Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
	_debug_label = Label.new()
	_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font: Font = load("res://runtime/fonts/act/ui_font.tres")
	if font != null:
		_debug_label.add_theme_font_override("font", font)
	_debug_label.add_theme_font_size_override("font_size", 15)
	_debug_label.add_theme_color_override("font_color", Color(0.84, 0.96, 1.0))
	_debug_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_debug_label.add_theme_constant_override("shadow_offset_x", 1)
	_debug_label.add_theme_constant_override("shadow_offset_y", 1)
	_debug_panel.add_child(_debug_label)
	_debug_samples.resize(DEBUG_SAMPLES)


func _build_god_mode_badge() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 18
	add_child(layer)
	_god_mode_badge = Style.label("F8  无敌调试", 17, Style.BATTLE_CUE)
	_god_mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_god_mode_badge)
	_god_mode_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_god_mode_badge.offset_left = -156
	_god_mode_badge.offset_right = -16
	_god_mode_badge.offset_top = 58
	_god_mode_badge.offset_bottom = 86
	_god_mode_badge.hide()


func toggle_debug_hud() -> void:
	_debug_on = not _debug_on
	_debug_hud.visible = _debug_on and _pause_menu == null and not _film.active
	RenderingServer.viewport_set_measure_render_time(
		get_viewport().get_viewport_rid(), _debug_on)
	if _debug_on:
		_debug_cursor = 0
		_debug_filled = 0
		_debug_gpu_ms = 0.0
		_debug_gpu_tick = DEBUG_GPU_INTERVAL  # 第一帧就查一次，立即可读
		_update_debug_hud(get_process_delta_time())


## 彻底关掉 F5 与 GPU 计时（--hud=0 基准用；与 toggle 的 open 路径区分）。
func force_debug_hud_off() -> void:
	if _debug_on:
		toggle_debug_hud()
	_debug_hud.visible = false
	RenderingServer.viewport_set_measure_render_time(
		get_viewport().get_viewport_rid(), false)


## F6：导航元信息视图。挂到当前关卡场景的 level 旁；关闭即整棵释放（零开销）。
func toggle_nav_view() -> void:
	if _nav_view != null:
		_nav_view.queue_free()
		_nav_view = null
		return
	var current := get_tree().current_scene
	if current == null:
		return
	var level: Node = current.get("level")
	if level == null:
		return
	_nav_view = NavDebugView.attach(level, current)


## F7：物理体视图 —— 引擎 debug_collisions_hint（真 CollisionShape3D）
## + 数据驱动碰撞（arena solids/walkables）的叠加层。
## 动态刚体（death 任务的 RigidBody3D/碎片）用
## TurnSession.body_debug_view().add_body_provider(callable) 接入。
func body_debug_view() -> Node3D:
	return _solids_view


func toggle_collision_view() -> void:
	_collisions_hint = not _collisions_hint
	get_tree().debug_collisions_hint = _collisions_hint
	if _collisions_hint:
		var current := get_tree().current_scene
		var level: Node = current.get("level") if current != null else null
		if level != null:
			_solids_view = NavDebugView.attach(level, current, "solids")
			var df: Variant = level.get_meta(&"death_field", null)
			if df != null and is_instance_valid(df) and df.has_method("debug_bodies"):
				_solids_view.call("add_body_provider", Callable(df, "debug_bodies"))
				_solids_view.call("_rebuild_solids")
	elif _solids_view != null and is_instance_valid(_solids_view):
		_solids_view.queue_free()
		_solids_view = null
	else:
		_solids_view = null


func _drop_nav_view() -> void:
	if _nav_view != null and is_instance_valid(_nav_view):
		_nav_view.queue_free()
	_nav_view = null
	if _solids_view != null and is_instance_valid(_solids_view):
		_solids_view.queue_free()
	_solids_view = null
	_collisions_hint = false
	if get_tree() != null:
		get_tree().debug_collisions_hint = false


func _update_debug_hud(delta: float) -> void:
	if not _debug_on:
		return
	var ms := delta * 1000.0
	_debug_samples[_debug_cursor] = ms
	_debug_cursor = (_debug_cursor + 1) % DEBUG_SAMPLES
	_debug_filled = mini(_debug_filled + 1, DEBUG_SAMPLES)
	var count := mini(_debug_filled, 60)
	var average := 0.0
	for i in count:
		average += _debug_samples[(_debug_cursor - 1 - i + DEBUG_SAMPLES * 2) % DEBUG_SAMPLES]
	average /= float(maxi(count, 1))
	var sorted: Array[float] = []
	for i in _debug_filled:
		sorted.append(_debug_samples[i])
	sorted.sort()
	var p95 := sorted[mini(int(float(sorted.size()) * 0.95), sorted.size() - 1)] if not sorted.is_empty() else ms
	# 该接口返回毫秒（不是文档里写的秒），直接显示。
	# 同步型查询降频：每 DEBUG_GPU_INTERVAL 帧回读一次（见上方常量注释）。
	_debug_gpu_tick += 1
	if _debug_gpu_tick >= DEBUG_GPU_INTERVAL:
		_debug_gpu_tick = 0
		_debug_gpu_ms = RenderingServer.viewport_get_measured_render_time_gpu(
			get_viewport().get_viewport_rid())
	var gpu := _debug_gpu_ms
	var cpu := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var objects := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var enemies := ""
	var current := get_tree().current_scene
	if is_instance_valid(current):
		var level: Node = current.get("level")
		if level != null and level.get("enemies") != null:
			var alive := 0
			var total := 0
			for e in level.get("enemies"):
				if is_instance_valid(e):
					total += 1
					if e.get("alive") == true:
						alive += 1
			if total > 0:
				enemies = " · 敌 %d/%d" % [alive, total]
	_debug_label.text = "帧时 %.2f ms  (%.0f FPS)\n60帧均 %.2f · p95 %.2f · 最大 %.2f\nGPU %.2f ms · CPU %.2f ms · 物理 %.2f ms\ndraws %d · prims %s · objs %d\nnodes %d%s" % [
		ms, 1000.0 / maxf(ms, 0.001), average, p95, sorted[sorted.size() - 1] if not sorted.is_empty() else ms,
		gpu, cpu, physics, draws, _compact(prims), objects, nodes, enemies]


func open_home_settings() -> void:
	if _home_settings != null or _active >= 0 or _changing:
		return
	_home_focus = get_viewport().gui_get_focus_owner()
	var panel := PauseMenu.new()
	panel.home_settings = true
	panel.options = {}
	if _options.has_section("game"):
		for key in _options.get_section_keys("game"):
			panel.options[key] = _options.get_value("game", key)
	panel.binds = preload("res://runtime/systems/act/core/binds.gd").new()
	panel.add_child(panel.binds)
	panel.resume_requested.connect(_close_home_settings)
	panel.setting_changed.connect(_set_option)
	_home_settings = panel
	add_child(panel)


func _close_home_settings() -> void:
	_home_settings.hide()
	_home_settings.queue_free()
	_home_settings = null
	InputMap.load_from_project_settings()
	if is_instance_valid(_home_focus):
		_home_focus.grab_focus()


func binding_label(action: String) -> String:
	return _services.get("b").event_text(action) if _services != null else "—"


func open_level(index: int, extra_arguments := PackedStringArray()) -> void:
	if _home_settings != null or _changing or index < 0 or index >= Catalog.level_count():
		return
	_changing = true
	_switch.call_deferred(index, extra_arguments)


func return_to_menu() -> void:
	if _changing or _active < 0:
		return
	_changing = true
	_switch.call_deferred(-1)


func level_arguments() -> PackedStringArray:
	var result := OS.get_cmdline_user_args()
	result.append_array(_arguments)
	return result


func active_level_index() -> int:
	return _active


## 当前关卡的音频总线（音频服务实例）。UI 等没有服务引用的脚本用它播放 2D 音效。
func sound_service() -> Node:
	if _services == null:
		return null
	var snd_node: Variant = _services.get("snd")
	if snd_node is Node:
		return snd_node as Node
	return null


func advance_level() -> void:
	if _active < 0 or _changing:
		return
	var current := get_tree().current_scene
	var level: Node = current.get("level")
	if level == null or (level.has_method("can_advance") and not level.call("can_advance")):
		return
	var player: Node = current.get("player")
	if level.get("state") in ["clear", "finished"] or (level.get("total_enemies") == 0 and player.get("alive")):
		record_level_clear()
	var id := Catalog.level_id(_active)
	if level.get("state") == "finished":
		if id == "panopticon":
			if progress.panopticon_story == "airlock":
				_update_save_status(progress.set_panopticon_story(""))
				open_level(Catalog.index_for_id("space_hull"), PackedStringArray(["--continue-airlock-ejection"]))
				return
			_update_save_status(progress.set_panopticon_story("flashback"))
		elif id == "antenna_plaza":
			_update_save_status(progress.set_panopticon_story("airlock"))
			open_level(Catalog.index_for_id("panopticon"))
			return
	if _active == Catalog.level_count() - 1:
		return_to_menu()
	else:
		open_level(_active + 1)


func record_level_clear() -> void:
	if _active < 0:
		return
	if Catalog.level_id(_active) == "panopticon" and progress.panopticon_story == "airlock":
		return
	_update_save_status(progress.complete(_active))


func _update_save_status(result: Error) -> void:
	progress_save_failed = result != OK
	if progress_save_failed:
		push_warning("TURN could not write the level progress: " + error_string(result))


func was_cg_just_skipped() -> bool:
	return Engine.get_process_frames() <= _cg_skip_frame + 1


func register_wave_cg(cg: Variant) -> void:
	_registered_wave_cg = cg


func unregister_wave_cg(cg: Variant) -> void:
	if _registered_wave_cg == cg:
		_registered_wave_cg = null


func set_predict_always(enabled: bool) -> void:
	_predict_always = enabled
	set_game_param("rules.predict_always", enabled)


func is_predict_always() -> bool:
	if "--predict-always" in level_arguments() or "--predict-always" in OS.get_cmdline_user_args():
		return true
	if _services != null:
		var p: Variant = _services.get("p")
		if p != null and p.has_method("getb"):
			return bool(p.call("getb", "rules.predict_always"))
	return _predict_always


func _is_wave_cg_active(scene: Node) -> bool:
	if _registered_wave_cg != null and is_instance_valid(_registered_wave_cg) and _registered_wave_cg.get("active") == true:
		return true
	if scene == null or not is_instance_valid(scene):
		return false
	if scene.has_method("is_cg_active") and scene.call("is_cg_active") == true:
		return true
	var ctrl: Variant = scene.get("_cg_controller")
	return ctrl != null and is_instance_valid(ctrl) and ctrl.get("active") == true


func skip_cinematic() -> void:
	var tree := get_tree()
	var current: Node = tree.current_scene if tree != null else null
	if _registered_wave_cg != null and is_instance_valid(_registered_wave_cg) and _registered_wave_cg.has_method("abort_and_restore"):
		_registered_wave_cg.call("abort_and_restore")
	if is_instance_valid(current):
		var ctrl: Variant = current.get("_cg_controller")
		if ctrl != null and is_instance_valid(ctrl) and ctrl != _registered_wave_cg and ctrl.has_method("abort_and_restore"):
			ctrl.call("abort_and_restore")
		if current.has_method("set_cg_active"):
			current.call("set_cg_active", false)
		var lvl: Variant = current.get("level")
		if lvl != null and is_instance_valid(lvl) and lvl.has_method("is_in_cinematic") and bool(lvl.call("is_in_cinematic")):
			if lvl.has_method("skip_cinematic"):
				lvl.call("skip_cinematic")


func _active_cg_level() -> Node:
	if _changing or _active < 0 or _pause_menu != null or get_tree().paused:
		return null
	var current := get_tree().current_scene
	if not is_instance_valid(current):
		return null
	if current.has_method("_menus_open") and bool(current.call("_menus_open")):
		return null
	var level: Node = current.get("level")
	if level != null and is_instance_valid(level) and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic")):
		return level
	return null


func _any_cg_active() -> bool:
	if _changing or _active < 0 or _pause_menu != null or get_tree().paused:
		return false
	var current := get_tree().current_scene
	if not is_instance_valid(current):
		return false
	if current.has_method("_menus_open") and bool(current.call("_menus_open")):
		return false
	return _active_cg_level() != null or _is_wave_cg_active(current)


func _refresh_god_mode_badge() -> void:
	if _god_mode_badge == null:
		return
	var key_txt := binding_label("debug_god_mode")
	if key_txt == "—":
		key_txt = "F8"
	_god_mode_badge.text = "%s  无敌调试" % key_txt


func _event_matches_bind(action_id: String, event: InputEvent) -> bool:
	if _services != null:
		var b: Variant = _services.get("b")
		if b != null and b.has_method("matches_event"):
			return bool(b.call("matches_event", action_id, event))
	return false


func _is_session_hotkey(key: Key, event: InputEvent) -> bool:
	if key in [KEY_ESCAPE, KEY_F1, KEY_F11]:
		return true
	return _event_matches_bind("debug_hud", event) \
		or _event_matches_bind("debug_nav", event) \
		or _event_matches_bind("debug_collision", event) \
		or _event_matches_bind("debug_god_mode", event) \
		or _event_matches_bind("debug_film", event)


func _input(event: InputEvent) -> void:
	if is_instance_valid(_loading):
		get_viewport().set_input_as_handled()
		return
	var active_panel := _pause_menu if _pause_menu != null else _home_settings
	if active_panel != null and active_panel.has_method("is_capturing") and bool(active_panel.call("is_capturing")):
		return
	if not event.is_pressed() or event.is_echo():
		return
	var key: Key = KEY_NONE
	if event is InputEventKey:
		key = event.keycode if event.keycode != 0 else event.physical_keycode
	var match_film := _event_matches_bind("debug_film", event)
	if _film.active:
		if key == KEY_ESCAPE and _film.dismiss_export_dialog():
			get_viewport().set_input_as_handled()
			return
		if match_film or key == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_film.close()
		return
	var cg_active_now := _any_cg_active()
	if cg_active_now and not _is_session_hotkey(key, event):
		var has_mod := (event is InputEventWithModifiers) and (
			(event as InputEventWithModifiers).alt_pressed
			or (event as InputEventWithModifiers).ctrl_pressed
			or (event as InputEventWithModifiers).meta_pressed
			or (event as InputEventWithModifiers).shift_pressed
		)
		if event is InputEventKey:
			if key == KEY_TAB and not has_mod:
				if Time.get_ticks_msec() < _cg_skip_unlock_msec:
					return
				get_viewport().set_input_as_handled()
				_cg_skip_frame = Engine.get_process_frames()
				if _cg_skip_prompt != null:
					_cg_skip_prompt.hide_immediate()
				_cg_control_pending = true
				skip_cinematic()
				return
			elif not has_mod and _cg_skip_prompt != null:
				_cg_skip_prompt.poke()
		elif event is InputEventMouseButton and not has_mod and _cg_skip_prompt != null:
			_cg_skip_prompt.poke()
	var current := get_tree().current_scene
	var menus_open := is_instance_valid(current) and current.has_method("_menus_open") and bool(current.call("_menus_open"))
	var has_level := is_instance_valid(current) and current.get("level") != null
	var handled_debug := false
	if match_film and _active >= 0 and not _changing and _pause_menu == null and not menus_open:
		if _film.open():
			_debug_hud.hide()
			_god_mode_badge.hide()
			_cg_skip_prompt.hide_immediate()
			handled_debug = true
	if _event_matches_bind("debug_god_mode", event) and _active >= 0 and not _changing and _services != null:
		set_game_param("rules.god_mode", not _god_mode)
		handled_debug = true
	if _event_matches_bind("debug_hud", event) and _active >= 0 and not menus_open:
		toggle_debug_hud()
		handled_debug = true
	if _event_matches_bind("debug_nav", event) and has_level and not menus_open:
		toggle_nav_view()
		handled_debug = true
	if _event_matches_bind("debug_collision", event) and has_level and not menus_open:
		toggle_collision_view()
		handled_debug = true
	if handled_debug:
		get_viewport().set_input_as_handled()
		return
	if key == KEY_F11:
		get_viewport().set_input_as_handled()
		_set_option("display.fullscreen", not _is_fullscreen())
	elif key == KEY_ESCAPE and _home_settings != null:
		get_viewport().set_input_as_handled()
		_home_settings.back()
	elif key == KEY_F1 and _active >= 0:
		get_viewport().set_input_as_handled()
		if _pause_menu != null:
			_pause_menu.request_exit()
		else:
			return_to_menu()
	elif _active >= 0 and not _changing and (key == KEY_ESCAPE or event.is_action_pressed("pause")):
		if _pause_menu != null:
			get_viewport().set_input_as_handled()
			_pause_menu.back()
		elif not menus_open:
			get_viewport().set_input_as_handled()
			_open_pause()


func _on_film_closed() -> void:
	_debug_hud.visible = _debug_on
	_god_mode_badge.visible = _god_mode


func _pause_on_focus_loss() -> void:
	if _film != null and _film.active:
		return
	# 自动基准需要无人值守连续跑，焦点丢失不打断模拟。
	var args := OS.get_cmdline_user_args()
	var unattended := "--play-bench" in args or "--rooftop-capture" in args \
		or "--rooftop-autotest" in args or "--rooftop-c-jump-test" in args \
		or "--rooftop-respawn-test" in args or "--rooftop-city-audit" in args \
		or "--rooftop-collision-check" in args
	if DisplayServer.get_name() != "headless" and not unattended:
		_open_pause(true)


func _open_pause(from_focus_loss := false) -> void:
	if _pause_menu != null or _changing or _active < 0:
		return
	var current := get_tree().current_scene
	if current == null or bool(current.call("_menus_open")):
		return
	var hud: CanvasLayer = current.get("hud")
	var level: Node = current.get("level")
	var entry := Catalog.get_entry(_active)
	_hud_was_visible = hud.visible
	_resume_mouse = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or from_focus_loss
	current.call("_release_mouse")
	hud.hide()

	var overlay := PauseMenu.new()
	overlay.name = "PauseMenu"
	overlay.level_title = String(entry[0])
	overlay.level_hint = Catalog.play_hint(_active)
	var te_v: Variant = level.get("total_enemies")
	overlay.battle_active = (int(te_v) if te_v != null else 0) > 0 and level.get("state") in ["fight", "clear"]
	overlay.params = _services.get("p")
	overlay.binds = _services.get("b")
	overlay.resume_requested.connect(func() -> void: _resume_level.call_deferred())
	overlay.restart_requested.connect(func() -> void: _restart_paused_level.call_deferred())
	overlay.exit_requested.connect(return_to_menu)
	overlay.setting_changed.connect(_set_option)
	_pause_menu = overlay
	_debug_hud.hide()
	get_tree().paused = true
	var capture_frame := DisplayServer.get_name() != "headless"
	overlay.visible = not capture_frame
	add_child(overlay)
	if capture_frame:
		_show_paused_frame(overlay)


func _show_paused_frame(overlay: PauseMenu) -> void:
	# Capture one frame with the combat HUD hidden and before the pause layer is drawn.
	await RenderingServer.frame_post_draw
	if is_instance_valid(overlay) and overlay == _pause_menu:
		overlay.show_frame(get_viewport().get_texture().get_image())


func _resume_level() -> void:
	if _pause_menu == null or _changing:
		return
	var current := get_tree().current_scene
	_close_pause()
	if _resume_mouse and current != null:
		current.call("_capture_mouse")


func _restart_paused_level() -> void:
	if _pause_menu == null or _changing:
		return
	TurnEnemyAudio.stop_voice()
	skip_cinematic()
	if _cg_skip_prompt != null:
		_cg_skip_prompt.hide_immediate()
	var current := get_tree().current_scene
	current.call("restart_level")
	_close_pause()
	request_gameplay_control()


func request_gameplay_control() -> void:
	_cg_control_pending = true


func _close_pause() -> void:
	if _pause_menu == null:
		return
	_pause_menu.hide()
	_pause_menu.queue_free()
	_pause_menu = null
	var current := get_tree().current_scene
	if is_instance_valid(current):
		var hud: CanvasLayer = current.get("hud")
		hud.visible = _hud_was_visible
	get_tree().paused = false
	_debug_hud.visible = _debug_on
	_refresh_god_mode_badge()


func minimize_window() -> void:
	var window := get_window()
	if window.mode != Window.MODE_MINIMIZED:
		_mode_before_minimize = window.mode
		window.mode = Window.MODE_MINIMIZED


func _restore_minimized_mode() -> void:
	if _mode_before_minimize == Window.MODE_MINIMIZED:
		return
	var window := get_window()
	if window.mode == Window.MODE_MINIMIZED:
		return
	var previous_mode := _mode_before_minimize
	_mode_before_minimize = Window.MODE_MINIMIZED
	if window.mode != previous_mode:
		window.mode = previous_mode


func _is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func _set_fullscreen(enabled: bool) -> void:
	get_window().mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
	if _pause_menu != null:
		_pause_menu.sync_window_mode(enabled)
	if _home_settings != null:
		_home_settings.sync_window_mode(enabled)


## 关卡运行期的调试参数（如 rules.god_mode），不写入存档。
func set_game_param(key: String, value: Variant) -> void:
	if _services != null:
		_services.get("p").set_value(key, value)



func _set_option(key: String, value: Variant) -> void:
	_options.set_value("game", key, value)
	if key == "display.fullscreen":
		_set_fullscreen(bool(value))
	elif key == "display.vsync":
		_set_vsync(bool(value))
	elif key.begins_with("display."):
		_apply_render_options()
	else:
		if _services != null:
			_services.get("p").set_value(key, value)
			# 音量类参数要立刻生效，而不是等下一次重开关卡。
			if key.begins_with("audio."):
				var snd: Variant = _services.get("snd")
				if snd is Node and (snd as Node).has_method("sync_params"):
					(snd as Node).call("sync_params")
		if key.begins_with("audio."):
			_update_music(0.0)
			TurnEnemyAudio.sync_active_emitters(sound_service())
	var error := _options.save(OPTIONS_PATH)
	var panel := _pause_menu if _pause_menu != null else _home_settings
	if error != OK and panel != null:
		panel.show_error("设置暂未保存")


func get_option(key: String, fallback: Variant = null) -> Variant:
	return _options.get_value("game", key, fallback)


func _set_vsync(enabled: bool) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if enabled else DisplayServer.VSYNC_DISABLED)


func graphics_quality() -> String:
	var quality := String(get_option("display.quality", "standard"))
	return quality if QUALITY_SCALES.has(quality) else "standard"


## --perf-* command line overrides stay available for rendering benchmarks.
func _apply_render_options() -> void:
	var cli := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-"):
			var kv := a.trim_prefix("--perf-").split("=", false, 1)
			if kv.size() > 1:
				cli[kv[0]] = kv[1]
	var quality := graphics_quality()
	var performance := quality == "performance"
	var scales: Vector2 = QUALITY_SCALES[quality]
	var parkour := _active >= 0 and Catalog.level_id(_active) == "rooftop_parkour"
	var scale := clampf(float(cli.get("scale", scales.y if parkour else scales.x)), 0.5, 1.0)
	var msaa := int(get_option("display.msaa", Viewport.MSAA_2X))
	if performance:
		msaa = Viewport.MSAA_DISABLED
	var vp := get_viewport()
	vp.msaa_3d = clampi(int(cli.get("msaa", msaa)), Viewport.MSAA_DISABLED, Viewport.MSAA_8X)
	var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 and forward_plus else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale

	var screen_effects := bool(get_option("display.post_fx", true)) and not performance
	_apply_screen_effects(cli, screen_effects)
	var gi: Variant = cli.get("gi")
	if gi == null and _options.has_section_key("game", "display.gi"):
		gi = get_option("display.gi", true)
	var current := get_tree().current_scene
	if gi != null and current != null:
		for n in current.find_children("*", "VoxelGI", true, false):
			(n as VoxelGI).visible = _render_flag(gi)


func _apply_screen_effects(cli: Dictionary, enabled: bool) -> void:
	var world := get_viewport().find_world_3d()
	var camera := get_viewport().get_camera_3d()
	var env := world.environment if world != null else null
	if camera != null and camera.environment != null:
		env = camera.environment
	if env == null:
		return
	# Cached arena instances can reuse this Environment resource on the next visit.
	if not env.has_meta(AUTHORED_SCREEN_EFFECTS):
		env.set_meta(AUTHORED_SCREEN_EFFECTS, Vector3i(int(env.ssr_enabled), int(env.ssao_enabled), int(env.ssil_enabled)))
	var authored: Vector3i = env.get_meta(AUTHORED_SCREEN_EFFECTS)
	var ssr := enabled and _render_flag(get_option("display.ssr", authored.x))
	var ssao := enabled and _render_flag(get_option("display.ssao", authored.y))
	env.ssr_enabled = _render_flag(cli.get("ssr", ssr))
	env.ssao_enabled = _render_flag(cli.get("ssao", ssao))
	env.ssil_enabled = enabled and bool(authored.z)


func _render_flag(value: Variant) -> bool:
	return str(value).strip_edges().to_lower() in ["1", "true"] if value is String else bool(value)


func _apply_level_options() -> void:
	var parameters: Node = _services.get("p")
	for key in ["audio.master", "audio.fg_volume", "audio.bg_volume", "audio.spatial",
			"cam.shake_scale", "cam.sensitivity"]:
		if _options.has_section_key("game", key):
			parameters.set_value(key, _options.get_value("game", key))
	var snd: Variant = _services.get("snd")
	if snd is Node and (snd as Node).has_method("sync_params"):
		(snd as Node).call("sync_params")
	TurnEnemyAudio.sync_active_emitters(snd as Node if snd is Node else null)
	parameters.set_value("rules.god_mode", _god_mode)
	var predict_cli := "--predict-always" in level_arguments() or "--predict-always" in OS.get_cmdline_user_args()
	_predict_always = _predict_always or predict_cli
	parameters.set_value("rules.predict_always", _predict_always)
	parameters.changed.connect(_on_level_param_changed)
	_refresh_god_mode_badge()
	_god_mode_badge.visible = _god_mode


func _on_level_param_changed(key: String, _value: Variant) -> void:
	if key == "rules.god_mode" or key == "*":
		_god_mode = _services.get("p").getb("rules.god_mode")
		_refresh_god_mode_badge()
		_god_mode_badge.visible = _god_mode and _active >= 0
	if key == "rules.predict_always" or key == "*":
		_predict_always = _services.get("p").getb("rules.predict_always")


func _is_music_audible() -> bool:
	var master := clampf(float(get_option("audio.master", 1.0)), 0.0, 1.5)
	var music_vol := clampf(float(get_option("audio.music_volume", 1.0)), 0.0, 1.0)
	return master > 0.0001 and music_vol > 0.0001


func play_music(cue: String) -> void:
	if cue == _music_cue:
		return
	_music.stop()
	_music.stream = null
	_music_cue = cue
	_music_gain = 0.0
	_music_paused_pos = 0.0
	if cue.is_empty():
		return
	var path := "res://runtime/audio/recordings/music/%s.mp3" % cue
	if not ResourceLoader.exists(path, "AudioStream"):
		return
	var track := load(path) as AudioStreamMP3
	if track == null:
		return
	track.loop = cue != "ending"
	_music.stream = track
	_music.volume_db = -80.0
	if _is_music_audible():
		_music.play()


func _on_music_finished() -> void:
	if _music_cue == "ending" and _active < 0:
		play_music("menu_space")


func _music_norm_gain(cue: String) -> float:
	if not MUSIC_MEAN_DB.has(cue):
		return 1.0
	return db_to_linear(MUSIC_TARGET_MEAN_DB - float(MUSIC_MEAN_DB[cue]))


func _update_music(delta: float) -> void:
	if _music.stream == null or _music_cue.is_empty():
		return
	var master := clampf(float(get_option("audio.master", 1.0)), 0.0, 1.5)
	var music_vol := clampf(float(get_option("audio.music_volume", 1.0)), 0.0, 1.0)
	if master <= 0.0001 or music_vol <= 0.0001:
		_music_gain = 0.0
		_music.volume_db = -80.0
		if _music.playing:
			_music_paused_pos = maxf(0.0, _music.get_playback_position())
			_music.stop()
		return
	if not _music.playing:
		_music.volume_db = -80.0
		_music.play(_music_paused_pos)
	var duck := 0.30 if TurnEnemyAudio.is_voice_playing() else 1.0
	var target := MUSIC_BASE_GAIN * master * music_vol * _music_norm_gain(_music_cue) * duck
	if delta <= 0.0:
		_music_gain = target
	else:
		_music_gain = lerpf(_music_gain, target, 1.0 - exp(-delta * (20.0 if target < _music_gain else 4.0)))
	_music.volume_db = linear_to_db(maxf(0.0001, _music_gain))


func _process(delta: float) -> void:
	_update_music(delta)
	_update_debug_hud(delta)
	var cg_active_now := _any_cg_active()
	if _cg_skip_prompt != null:
		_cg_skip_prompt.set_cg_active(cg_active_now)
	if cg_active_now:
		_cg_control_pending = true
	if _changing or _active < 0 or get_tree().paused:
		return
	var current := get_tree().current_scene
	if not is_instance_valid(current):
		return
	var level: Node = current.get("level")
	if level != null and level.get("state") == "finished":
		advance_level()
		return
	if _cg_control_pending and not cg_active_now and _pause_menu == null \
			and not current.call("_menus_open") and get_window().has_focus():
		_cg_control_pending = false
		current.call("_capture_mouse")


func _compact(value: int) -> String:
	if value >= 1000000:
		return "%.1fM" % (value / 1000000.0)
	if value >= 1000:
		return "%.1fK" % (value / 1000.0)
	return str(value)


func _antenna_landing_snapshot(scene: Node, level: Node) -> Dictionary:
	var modules: Dictionary = level.get("modules")
	var tower = modules.get("central")
	var traffic = modules.get("traffic")
	var weather: Node = modules.get("fx")
	if not is_instance_valid(tower) or not is_instance_valid(traffic):
		return {}
	var car = traffic.get_target_car()
	if not is_instance_valid(car) or not traffic.is_target_arrived():
		return {}
	var deck: Vector3 = tower.get_platform_center()
	var rig: Node3D = level.get("player").rig
	var view = scene.get("cam")
	var camera_pose: Transform3D = view.camera.global_transform
	camera_pose.origin -= deck
	var car_pose: Transform3D = car.global_transform
	car_pose.origin -= deck
	var look_settings := {}
	for key in ["cam.distance", "cam.height", "cam.focus_height", "cam.fov", "cam.first_fov", "cam.first_height"]:
		look_settings[key] = _services.get("p").getm(key)
	return {
		"feet": Transform3D(Basis(Vector3.UP, rig.heading), rig.global_position - deck),
		"camera": camera_pose, "yaw": view.yaw, "pitch": view.pitch, "first": view.first_person,
		"fov": view.camera.fov, "near": view.camera.near, "look_settings": look_settings,
		"car": car_pose, "car_kind": car.vehicle_kind, "car_scale": car.combat_scale,
		"car_departed": traffic.get("_target_state") == "departing",
		"weather": weather.landing_weather() if is_instance_valid(weather) else {},
	}


func _switch(index: int, extra_arguments := PackedStringArray()) -> void:
	var from_id := Catalog.level_id(_active) if _active >= 0 else ""
	var to_id := Catalog.level_id(index) if index >= 0 else ""
	var airlock_cut := from_id == "panopticon" and to_id == "space_hull" and (
		"--continue-airlock-ejection" in extra_arguments)
	var earth_seam: bool = {"warehouse": "city_street", "city_street": "roof_entry",
		"roof_entry": "rooftop_parkour", "rooftop_parkour": "antenna_plaza"}.get(from_id) == to_id
	var scene_path := MENU
	var services_path := ""
	var tree := get_tree()
	var old := tree.current_scene
	var old_mode := Node.PROCESS_MODE_INHERIT if old == null else old.process_mode
	var previous_level: Node = old.get("level") if is_instance_valid(old) and _active >= 0 else null
	var street_arrival: bool = from_id == "city_street" and to_id == "roof_entry" and previous_level != null \
		and previous_level.get("state") == "finished"
	var antenna_landing := {}
	if from_id == "rooftop_parkour" and to_id == "antenna_plaza" and previous_level != null \
			and previous_level.get("state") == "finished":
		antenna_landing = _antenna_landing_snapshot(old, previous_level)
	var market_arrival := Vector3.INF
	if from_id == "warehouse" and to_id == "city_street" and previous_level != null \
		and previous_level.get("state") == "finished":
		market_arrival = previous_level.call("street_arrival_position")
	var recapture := false
	var carry_view := Vector2.INF
	var carry_first_person := false
	if market_arrival.is_finite() or (is_instance_valid(old) and earth_seam and from_id == "roof_entry"):
		var view = old.get("cam")
		if is_instance_valid(view):
			carry_view = Vector2(view.yaw, view.pitch)
			carry_first_person = view.first_person
	if shader_prewarmer != null and index >= 0:
		shader_prewarmer.pause_startup()
	if index >= 0:
		var entry := Catalog.get_entry(index)
		var episode := String(entry[2])
		var entry_scene := String(entry[3])
		scene_path = "res://runtime/levels/%s/%s" % [episode, "main.tscn" if entry_scene.is_empty() else entry_scene]
		services_path = "res://runtime/systems/%s/services.gd" % Catalog.services_for(index)
		if DisplayServer.get_name() != "headless":
			_loading = LevelLoading.new()
			if is_instance_valid(old):
				old.process_mode = Node.PROCESS_MODE_DISABLED
				if _active >= 0 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					recapture = true
					old.call("_release_mouse")
			_loading.level_title = entry[0]
			var recall_exit := from_id == "panopticon" and to_id == "warehouse" and progress.panopticon_story == "flashback"
			var recall_return := from_id == "antenna_plaza" and to_id == "panopticon" and progress.panopticon_story == "airlock"
			_loading.recall_fade = (recall_exit or recall_return or airlock_cut) and (
				previous_level != null and previous_level.get("state") == "finished")
			add_child(_loading)
			_loading.set_stage("正在载入关卡场景", 0.08)
			await RenderingServer.frame_post_draw

	var _tp0 := Time.get_ticks_usec()
	var packed := await _load_scene(scene_path)
	var _tp1 := Time.get_ticks_usec()
	if is_instance_valid(_loading):
		_loading.set_stage("正在载入烘焙音频与系统", 0.46)
		await get_tree().process_frame
	var next_services: Script = await _load_resource_threaded(services_path, "Script", "正在载入烘焙音频与系统", 0.46, 0.54) as Script if not services_path.is_empty() else null
	if packed == null or (index >= 0 and next_services == null):
		_end_loading()
		if is_instance_valid(old):
			old.process_mode = old_mode
			if recapture:
				old.call("_capture_mouse")
		_switch_failed(scene_path)
		return

	_close_pause()
	_film.clear_recording()
	TurnEnemyAudio.stop_voice()
	skip_cinematic()
	if _cg_skip_prompt != null:
		_cg_skip_prompt.hide_immediate()
	tree.current_scene = null
	if is_instance_valid(old):
		old.process_mode = Node.PROCESS_MODE_DISABLED
		if old is CanvasItem:
			(old as CanvasItem).hide()
		elif old is Node3D:
			(old as Node3D).hide()
		old.queue_free()
		if is_instance_valid(_loading):
			await get_tree().process_frame
	_drop_nav_view()
	if _services != null:
		_services.call("stop")
	_active = index
	_debug_hud.visible = _debug_on and _active >= 0
	if index < 0:
		_god_mode_badge.hide()
	_arguments.clear()
	var returning_to_lab := to_id == "panopticon" and progress.panopticon_story == "airlock"
	InputMap.load_from_project_settings()

	_services = next_services
	if index >= 0:
		menu_page = MenuPage.LEVELS
		selected_level_index = index
		_arguments = PackedStringArray(Catalog.get_entry(index)[4])
		_arguments.append_array(extra_arguments)
		if returning_to_lab:
			_arguments.append("--panopticon-after-flashback")
		if DisplayServer.get_name() == "headless":
			_arguments.append("--no-mouse-capture")
		_services.call("start", tree.root)
		_apply_level_options()
		if is_instance_valid(_loading):
			await get_tree().process_frame
	var _tp2 := Time.get_ticks_usec()
	if index >= 0 and not _shared_cooked_warmed and is_instance_valid(_loading):
		await _prewarm_shared_cooked_async()
	if is_instance_valid(_loading):
		_loading.set_stage("正在装配场景与角色", 0.58)
		await get_tree().process_frame
	var current: Node = await _instantiate_threaded(packed)
	var _tp3 := Time.get_ticks_usec()
	_update_save_status(progress.visit(index) if index >= 0 and not returning_to_lab else progress.flush())
	var current_mode := current.process_mode
	var use_async_init := is_instance_valid(_loading) and current.has_method("run_async_init")
	if use_async_init:
		current.set_meta(&"defer_start_level", true)
	if is_instance_valid(_loading):
		current.process_mode = Node.PROCESS_MODE_DISABLED
	if not antenna_landing.is_empty():
		current.set_meta(&"antenna_landing", antenna_landing)
	var hide_during_init := use_async_init and not airlock_cut and current is Node3D
	var prev_current_visible := (current as Node3D).visible if hide_during_init else true
	if hide_during_init:
		(current as Node3D).visible = false
	tree.root.add_child(current)
	tree.current_scene = current
	if use_async_init:
		await current.call("run_async_init", _loading)
	if market_arrival.is_finite():
		current.get("level").call("arrive_from_market", market_arrival)
	if street_arrival:
		current.get("level").call("arrive_from_street")
	if carry_view.is_finite():
		var view = current.get("cam")
		var level = current.get("level")
		if is_instance_valid(view) and is_instance_valid(level):
			view.yaw = carry_view.x
			view.pitch = carry_view.y
			_services.get("p").call("set_value", "cam.mode", "first" if carry_first_person else "third")
			view.set_first_person(carry_first_person)
			view.snap(level.arena)
	var _tp4 := Time.get_ticks_usec()
	_apply_render_options()
	if index < 0:
		_cg_control_pending = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if shader_prewarmer != null:
			shader_prewarmer.resume_startup()
	tree.root.title = Style.game_title()
	if index >= 0:
		tree.root.title += " · " + String(Catalog.get_entry(index)[0])
	if is_instance_valid(_loading):
		var snd_node: Node = _services.get("snd") if _services != null else null
		if snd_node != null and snd_node.has_method("is_prewarming"):
			while bool(snd_node.call("is_prewarming")):
				_loading.set_stage("正在合成音频波形", 0.78)
				await get_tree().process_frame
			if snd_node.has_method("finish_prewarm"):
				snd_node.call("finish_prewarm")
		# For the matched ejection shot, draw the actual scene under the veil.
		# A separate material showcase would hold the middle of the shot in black.
		if not airlock_cut:
			await _warmup_shaders_sliced(current, to_id)
		if hide_during_init and is_instance_valid(current):
			(current as Node3D).visible = prev_current_visible
		var cp_node: Variant = current.get("_combat_predictor") if is_instance_valid(current) else null
		if cp_node is Object and (cp_node as Object).has_method("warm_level"):
			(cp_node as Object).call("warm_level", current)
		_loading.set_stage("准备就绪", 1.0)
		await RenderingServer.frame_post_draw
		_end_loading()
		current.process_mode = current_mode
	if index >= 0:
		play_music(String(LEVEL_MUSIC.get(to_id, "calm_combat")))
	elif _music_cue != "ending" or not _music.playing:
		play_music("menu_space")
	if not antenna_landing.is_empty():
		current.get("level").apply_landing_weather(antenna_landing.weather)
	if index >= 0 and ("--load-bench" in OS.get_cmdline_user_args() or "--load-prof" in OS.get_cmdline_user_args()):
		var _tp5 := Time.get_ticks_usec()
		print("[load_prof] #%02d load_scn=%.0fms svc=%.0fms inst=%.0fms add_child=%.0fms warmup=%.0fms" % [
			index, (_tp1-_tp0)/1000.0, (_tp2-_tp1)/1000.0, (_tp3-_tp2)/1000.0, (_tp4-_tp3)/1000.0, (_tp5-_tp4)/1000.0])
	if index >= 0 and recapture:
		_cg_control_pending = true
	_cg_skip_unlock_msec = Time.get_ticks_msec() + 500
	_changing = false
	if index >= 0 and current is Node3D and DisplayServer.get_name() != "headless":
		_film.record_level(current)


static var _warm_stub_mesh: ArrayMesh = null
static var _warm_session_variants: Dictionary = {}


static func _get_default_warmup_mesh() -> ArrayMesh:
	if _warm_stub_mesh != null:
		return _warm_stub_mesh
	var q := QuadMesh.new()
	q.size = Vector2(0.01, 0.01)
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, q.get_mesh_arrays())
	_warm_stub_mesh = am
	return am


## 对本进程尚未编译的材质及本关全部 (精确顶点压缩格式 / 骨骼蒙皮 / 阴影 / 透明度 / material_overlay / MultiMesh / 点光源特化) 管线变体做分帧预热。
func _warmup_shaders_sliced(scene: Node, level_id := "") -> void:
	if scene != null and scene.has_meta(&"skip_shader_warmup"):
		print("[load] shader warmup skipped by level meta")
		return
	if DisplayServer.get_name() == "headless" or scene == null or "--no-shader-prewarm" in OS.get_cmdline_user_args():
		return
	if ShaderPrewarmer.is_adreno_vulkan_crash_prone():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var specs := {}
	var add_spec := func(mat: Material, mesh_obj: Mesh, surf_idx: int, skin_obj: Skin, shadow: bool, transp: float, overlay: Material, is_mm: bool, mm_custom: bool) -> void:
		if mat == null and overlay == null:
			return
		var mk := ShaderPrewarmer.material_key(mat) if mat != null else "null"
		var ok := ShaderPrewarmer.material_key(overlay) if overlay != null else ""
		if mk.is_empty() and ok.is_empty():
			return
		var use_mesh: Mesh = mesh_obj if (mesh_obj != null and mesh_obj.get_surface_count() > 0) else _get_default_warmup_mesh()
		var si := clampi(surf_idx, 0, maxi(0, use_mesh.get_surface_count() - 1))
		var rs_fmt: int = ((use_mesh as ArrayMesh).surface_get_format(si) if use_mesh is ArrayMesh else int(RenderingServer.mesh_get_surface(use_mesh.get_rid(), si).get("format", 0)))
		var mcls := use_mesh.get_class()
		var tr_flag := 1 if transp > 0.001 else 0
		var sh_flag := 1 if shadow else 0
		var mm_flag := (2 if mm_custom else 1) if is_mm else 0
		var sk_flag := 1 if skin_obj != null else 0
		var vkey := "%s|c=%s|f=%d|s=%d|t=%d|m=%d|k=%d|o=%s" % [mk, mcls, rs_fmt, sh_flag, tr_flag, mm_flag, sk_flag, ok]
		if _warm_session_variants.has(vkey) or specs.has(vkey):
			return
		specs[vkey] = {
			"vkey": vkey,
			"mat": mat,
			"mesh": use_mesh,
			"surf_idx": si,
			"skin": skin_obj,
			"shadow": shadow,
			"transparency": transp,
			"overlay": overlay,
			"is_mm": is_mm,
			"mm_custom": mm_custom,
		}
	var collect := func(root: Node) -> void:
		if root == null:
			return
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			var m3 := mi as MeshInstance3D
			var sh := m3.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var tr := m3.transparency
			var ov := m3.material_overlay
			var sk: Skin = m3.skin
			if m3.mesh != null and m3.mesh.get_surface_count() > 0:
				for si in m3.mesh.get_surface_count():
					var active_m: Material = m3.material_override
					if active_m == null:
						active_m = m3.get_surface_override_material(si)
					if active_m == null:
						active_m = m3.mesh.surface_get_material(si)
					add_spec.call(active_m, m3.mesh, si, sk, sh, tr, ov, false, false)
			elif m3.material_override != null or ov != null:
				add_spec.call(m3.material_override, null, 0, sk, sh, tr, ov, false, false)
		for mmi in root.find_children("*", "MultiMeshInstance3D", true, false):
			var m3i := mmi as MultiMeshInstance3D
			if m3i.multimesh != null and m3i.multimesh.mesh != null and m3i.multimesh.mesh.get_surface_count() > 0:
				var use_cd := m3i.multimesh.use_custom_data
				var sh2 := m3i.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for si2 in m3i.multimesh.mesh.get_surface_count():
					var mm_mat: Material = m3i.material_override
					if mm_mat == null:
						mm_mat = m3i.multimesh.mesh.surface_get_material(si2)
					add_spec.call(mm_mat, m3i.multimesh.mesh, si2, null, sh2, m3i.transparency, m3i.material_overlay, true, use_cd)
		for n in root.find_children("*", "Node", true, false):
			if n.has_method("get_extra_warmup_specs"):
				var exs: Variant = n.call("get_extra_warmup_specs")
				if exs is Array:
					for item in (exs as Array):
						if item is Dictionary:
							var d := item as Dictionary
							add_spec.call(
								d.get("mat") as Material,
								d.get("mesh") as Mesh,
								int(d.get("surf_idx", 0)),
								d.get("skin") as Skin,
								bool(d.get("shadow", false)),
								float(d.get("transparency", 0.0)),
								d.get("overlay") as Material,
								bool(d.get("is_mm", false)),
								bool(d.get("mm_custom", false))
							)
			if n.has_method("get_warmup_materials"):
				var wms: Variant = n.call("get_warmup_materials")
				if wms is Array:
					for wm in (wms as Array):
						if wm is Material:
							add_spec.call(wm as Material, null, 0, null, false, 0.0, null, false, false)
	collect.call(scene)
	var fx_node: Node = _services.get("fx") if _services != null else null
	collect.call(fx_node)
	var df_script = load("res://core/death_fracture.gd")
	if df_script != null:
		var st_df := SurfaceTool.new()
		st_df.begin(Mesh.PRIMITIVE_TRIANGLES)
		st_df.set_normal(Vector3.UP); st_df.set_uv(Vector2.ZERO); st_df.add_vertex(Vector3.ZERO)
		st_df.set_normal(Vector3.UP); st_df.set_uv(Vector2.RIGHT); st_df.add_vertex(Vector3(0.01, 0.0, 0.0))
		st_df.set_normal(Vector3.UP); st_df.set_uv(Vector2.DOWN); st_df.add_vertex(Vector3(0.0, 0.0, 0.01))
		var df_mesh := st_df.commit()
		add_spec.call(df_script.call("_cap_material"), df_mesh, 0, null, true, 0.0, null, false, false)
		add_spec.call(df_script.call("_cap_material"), df_mesh, 0, null, false, 0.0, null, false, false)
	var bs_script = load("res://core/blade_scorch.gd")
	if bs_script != null:
		add_spec.call(bs_script.call("ensure_material"), null, 0, null, false, 0.0, null, false, false)
	if specs.is_empty():
		print("[load] shader warmup HIT for %s (0 cold pipeline variants)" % level_id)
		return

	var t_w0 := Time.get_ticks_usec()
	var cold_list: Array = specs.values()
	var total := cold_list.size()
	var holder := Node3D.new()
	holder.name = "ShaderWarmup"
	get_tree().root.add_child(holder)
	holder.global_transform = cam.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -2.2))
	var warm_dir: DirectionalLight3D = null
	for dl in scene.find_children("*", "DirectionalLight3D", true, false):
		var d3 := dl as DirectionalLight3D
		if not d3.visible or d3.light_energy <= 0.0:
			continue
		var anc_ok := true
		var cur_anc: Node = d3.get_parent()
		while cur_anc != null and cur_anc != scene:
			if cur_anc is Node3D and not (cur_anc as Node3D).visible:
				anc_ok = false
				break
			cur_anc = cur_anc.get_parent()
		if anc_ok:
			warm_dir = DirectionalLight3D.new()
			warm_dir.name = "WarmupDirLight"
			warm_dir.light_color = d3.light_color
			warm_dir.light_energy = maxf(0.01, d3.light_energy)
			warm_dir.shadow_enabled = d3.shadow_enabled
			warm_dir.directional_shadow_mode = d3.directional_shadow_mode
			warm_dir.directional_shadow_blend_splits = d3.directional_shadow_blend_splits
			warm_dir.sky_mode = d3.sky_mode
			holder.add_child(warm_dir)
			break
	var warm_omni := OmniLight3D.new()
	warm_omni.name = "WarmupOmni"
	warm_omni.omni_range = 1.5
	warm_omni.light_energy = 0.002
	warm_omni.shadow_enabled = false
	warm_omni.visible = false
	holder.add_child(warm_omni)
	var slice_size := 2 if "d3d12" in ShaderPrewarmer._current_driver_lower() else 24
	var idx := 0
	while idx < total:
		for c in holder.get_children():
			if c != warm_omni and c != warm_dir:
				c.queue_free()
		var end := mini(idx + slice_size, total)
		for j in range(idx, end):
			var sp: Dictionary = cold_list[j]
			var m: Material = sp["mat"]
			var ov_m: Material = sp["overlay"]
			var use_m: Mesh = sp["mesh"]
			var sk_obj: Skin = sp["skin"]
			var sc := 0.0005
			var ab: AABB = use_m.get_aabb()
			var ab_center := (ab.position + ab.size * 0.5) * sc if ab.size.length_squared() > 1e-8 else Vector3.ZERO
			var slot_pos := Vector3(float(j - idx) * 0.008 - 0.09, 0.0, 0.0) - ab_center
			if bool(sp["is_mm"]):
				var mmi := MultiMeshInstance3D.new()
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_custom_data = bool(sp["mm_custom"])
				mm.mesh = use_m
				mm.instance_count = 1
				mm.set_instance_transform(0, Transform3D.IDENTITY)
				if mm.use_custom_data:
					mm.set_instance_custom_data(0, Color(0.5, 0.5, 0.5, 1.0))
				mmi.multimesh = mm
				mmi.material_override = m
				mmi.material_overlay = ov_m
				mmi.transparency = float(sp["transparency"])
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(sp["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.scale = Vector3(sc, sc, sc)
				mmi.position = slot_pos
				holder.add_child(mmi)
			else:
				var mi := MeshInstance3D.new()
				mi.mesh = use_m
				var s_idx := int(sp.get("surf_idx", 0))
				if use_m != null and use_m.get_surface_count() > 1 and s_idx >= 0 and s_idx < use_m.get_surface_count():
					mi.set_surface_override_material(s_idx, m)
				else:
					mi.material_override = m
				mi.material_overlay = ov_m
				mi.transparency = float(sp["transparency"])
				mi.scale = Vector3(sc, sc, sc)
				mi.position = slot_pos
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(sp["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if sk_obj != null:
					var skel := Skeleton3D.new()
					skel.name = "WarmSkel"
					var bcnt := maxi(1, sk_obj.get_bind_count())
					for bi in bcnt:
						skel.add_bone("b%d" % bi)
					mi.add_child(skel)
					mi.skin = sk_obj
					mi.skeleton = NodePath("WarmSkel")
				holder.add_child(mi)
			_warm_session_variants[String(sp["vkey"])] = true
			if m != null and shader_prewarmer != null:
				shader_prewarmer.mark_material_warm(m)
			if ov_m != null and shader_prewarmer != null:
				shader_prewarmer.mark_material_warm(ov_m)
		idx = end
		if is_instance_valid(_loading):
			_loading.set_stage("正在编译着色器 %d/%d" % [idx, total], 0.80 + 0.18 * (float(idx) / float(total)))
		warm_omni.visible = false
		await RenderingServer.frame_post_draw
		warm_omni.visible = true
		var ft0 := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		warm_omni.visible = false
		if (Time.get_ticks_usec() - ft0) > 40000 and is_instance_valid(_loading):
			await get_tree().process_frame
	if is_instance_valid(holder):
		holder.queue_free()
	await RenderingServer.frame_post_draw
	RuntimeCache.mark_level_warmed(level_id, total)
	print("[load] shader warmup compiled %d cold pipeline variants for %s in %.0f ms (saved to Tier 2 cache)" % [
		total, level_id, (Time.get_ticks_usec() - t_w0) / 1000.0])


func _load_scene(path: String) -> PackedScene:
	if not is_instance_valid(_loading):
		return load(path) as PackedScene
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
		return null
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(path, progress)
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var p_val := float(progress[0]) if not progress.is_empty() else 0.0
		_loading.set_stage("正在载入关卡场景", 0.08 + 0.38 * p_val)
		await get_tree().process_frame
		status = ResourceLoader.load_threaded_get_status(path, progress)
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		return null
	return ResourceLoader.load_threaded_get(path) as PackedScene


func _load_resource_threaded(path: String, type_hint: String, stage_text: String, p_from: float, p_to: float) -> Resource:
	if not is_instance_valid(_loading):
		return load(path)
	if ResourceLoader.load_threaded_request(path, type_hint) != OK:
		return load(path)
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(path, progress)
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var p_val := float(progress[0]) if not progress.is_empty() else 0.0
		_loading.set_stage(stage_text, lerpf(p_from, p_to, p_val))
		await get_tree().process_frame
		status = ResourceLoader.load_threaded_get_status(path, progress)
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		return load(path)
	return ResourceLoader.load_threaded_get(path)


func _prewarm_shared_cooked_async() -> void:
	if _shared_cooked_warmed or not CookedAssets.enabled():
		_shared_cooked_warmed = true
		return
	if is_instance_valid(_loading):
		_loading.set_stage("正在后台预载角色与材质资产", 0.55)
		await get_tree().process_frame
	var paths: Array[String] = [
		CookedAssets.character_scene_path("vesper"),
		CookedAssets.character_meta_path("vesper"),
		CookedAssets.bundle_path("enemies/rig_caches.res"),
	]
	for ename in ["arc_sentinel", "mech_duelist", "wheel_sentry", "phase_boss"]:
		paths.append(CookedAssets.enemy_scene_path(ename))
		paths.append(CookedAssets.enemy_meta_path(ename))
	var task_id := WorkerThreadPool.add_task(func() -> void:
		for p in paths:
			CookedAssets.load_cached(p)
		DeathFractureRef.preload_cooked_geo()
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	_shared_cooked_warmed = true


func _instantiate_threaded(packed: PackedScene) -> Node:
	if not is_instance_valid(_loading):
		return packed.instantiate()
	var holder := [null]
	var task_id := WorkerThreadPool.add_task(func() -> void:
		holder[0] = packed.instantiate()
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	return holder[0] as Node


func _end_loading() -> void:
	if is_instance_valid(_loading):
		_loading.hide()
		_loading.queue_free()
		_loading = null


func _switch_failed(path: String) -> void:
	_changing = false
	push_error("Unable to load " + path)
	if _pause_menu != null:
		_pause_menu.show_error("载入失败，请重试")
		return
	var current := get_tree().current_scene
	if current != null and current.has_method("show_load_error"):
		current.call("show_load_error")
