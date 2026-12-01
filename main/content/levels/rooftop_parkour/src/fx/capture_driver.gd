extends Node
## Dev-only integrated capture driver (spawned by capture_integrated.gd) (bypasses tools/rooftop_capture.gd while that
## file is being edited by the harness agent). Run from the project root:
##   DISPLAY=:10 godot --path main res://runtime/vfx/rooftop_parkour/capture_integrated.tscn
##
## It loads the rooftop level through TurnSession, waits for the whole module
## build, freezes the level (fx keeps running via PROCESS_MODE_ALWAYS), drives
## its own camera and writes 1600x900 PNGs + manifest to /tmp/.../renders/fx/integrated.
##
## This file is a developer tool; the shipping level never loads it.

const Catalog = preload("res://core/level_catalog.gd")

const OUT_DIR := "/tmp/opencode/rooftop/renders/fx/integrated"
const LEVEL_ID := "rooftop_parkour"

const SHOTS := [
	{"name": "fx_a_roof_01", "pos": Vector3(0.0, 150.0, 3170.0), "look": Vector3(0.0, 137.0, 3520.0), "fov": 62.0, "wait": 5.0},
	{"name": "fx_a_roof_02", "pos": Vector3(24.0, 148.5, 3280.0), "look": Vector3(-8.0, 138.0, 3560.0), "fov": 70.0, "wait": 3.0},
	{"name": "fx_c_roof_river_01", "pos": Vector3(0.0, 141.0, 3636.0), "look": Vector3(0.0, 30.0, 5200.0), "fov": 65.0, "wait": 6.0},
	{"name": "fx_c_roof_river_02", "pos": Vector3(18.0, 143.0, 3628.0), "look": Vector3(-40.0, 25.0, 4950.0), "fov": 70.0, "wait": 4.0},
	{"name": "fx_upper_60_01", "pos": Vector3(767.82, 124.31, 7129.80), "look": Vector3(548.45, 113.35, 7915.90), "fov": 68.0, "wait": 6.0},
	{"name": "fx_upper_60_02", "pos": Vector3(1188.30, 124.31, 5758.70), "look": Vector3(-182.82, 116.99, 6764.20), "fov": 70.0, "wait": 5.0},
	{"name": "fx_upper_high_01", "pos": Vector3(0.0, 237.66, 8592.30), "look": Vector3(639.85, 219.38, 7495.40), "fov": 70.0, "wait": 5.0},
	{"name": "fx_upper_high_02", "pos": Vector3(0.0, 292.50, 8958.00), "look": Vector3(2193.80, 274.20, 8958.00), "fov": 72.0, "wait": 4.0},
	{"name": "fx_c_low_01", "pos": Vector3(0.0, 143.0, 3634.0), "look": Vector3(0.0, -10.0, 4400.0), "fov": 70.0, "wait": 6.0},
	{"name": "fx_c_low_02", "pos": Vector3(0.0, 145.0, 3632.0), "look": Vector3(0.0, -22.0, 4600.0), "fov": 72.0, "wait": 5.0},
]

var _cam: Camera3D
var _scene: Node
var _shots: Array = []
var _started_usec := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_started_usec = Time.get_ticks_usec()
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var win := get_window()
	if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
	win.size = Vector2i(1600, 900)
	win.position = Vector2i(60, 40)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	print("[fxcap] open level ", LEVEL_ID)
	TurnSession.open_level(Catalog.index_for_id(LEVEL_ID))

	var deadline := Time.get_ticks_msec() + 240000
	var waited := 0
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var cur := get_tree().current_scene
		var loading = TurnSession.get("_loading")
		if cur != null and cur.get("level") != null and cur.get("player") != null \
				and cur.get("hud") != null and loading == null:
			break
		waited += 1
		if waited % 120 == 0:
			print("[fxcap] waiting... %d s scene=%s loading=%s" % [
				waited / 60, str(cur != null), str(loading != null)])
	if get_tree().current_scene == null:
		print("[fxcap] ERROR: no current scene")
		get_tree().quit(1)
		return
	_scene = get_tree().current_scene
	print("[fxcap] level loaded in %.1f s" % [(Time.get_ticks_usec() - _started_usec) / 1000000.0])
	await get_tree().process_frame
	await get_tree().process_frame

	_skip_intro()
	_hide_hud()
	_cam = Camera3D.new()
	_cam.name = "FxCaptureCam"
	_cam.near = 0.05
	_cam.far = 20000.0
	add_child(_cam)
	_cam.current = true
	await get_tree().process_frame

	_scene.process_mode = Node.PROCESS_MODE_DISABLED
	print("[fxcap] world frozen; fx uses PROCESS_MODE_ALWAYS")
	await get_tree().process_frame

	var filter := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fx-only="):
			filter = a.trim_prefix("--fx-only=")
	for shot in SHOTS:
		if filter != "" and not String(shot["name"]).contains(filter):
			continue
		await _capture(shot)

	_write_manifest()
	print("[fxcap] done -> ", OUT_DIR)
	get_tree().quit(0)


func _skip_intro() -> void:
	var level = _scene.get("level") if _scene != null else null
	if level == null:
		return
	var cg = level.get("_cg")
	if cg != null and is_instance_valid(cg) and cg.get("running") and cg.has_method("_finish_intro"):
		cg.call("_finish_intro")
		print("[fxcap] intro skipped via _cg._finish_intro")
	elif String(level.get("state")) == "intro" and level.has_method("on_intro_cg_finished"):
		level.call("on_intro_cg_finished")
		print("[fxcap] intro skipped via on_intro_cg_finished")


func _hide_hud() -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var cl := n as CanvasLayer
		if cl == null or not cl.visible:
			continue
		# Keep the fx colour grade / grain layer in look-dev captures.
		if cl.name == "FxPostLayer":
			continue
		cl.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _scene != null and _scene.has_method("_release_mouse"):
		_scene.call("_release_mouse")


func _capture(shot: Dictionary) -> void:
	var pos: Vector3 = shot["pos"]
	var look: Vector3 = shot["look"]
	_cam.global_position = pos
	_cam.look_at(look, Vector3.UP)
	_cam.fov = float(shot["fov"])
	_cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().create_timer(float(shot["wait"])).timeout
	# The level may show its pause/menu layer when the capture window loses
	# focus; hide UI again right before saving (fx grade layer is preserved).
	_hide_hud()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var file := OUT_DIR.path_join(String(shot["name"]) + ".png")
	var err := img.save_png(file)
	_shots.append({
		"name": shot["name"], "file": file, "pixels": [img.get_size().x, img.get_size().y],
		"position": [pos.x, pos.y, pos.z], "target": [look.x, look.y, look.z],
		"fov": shot["fov"], "error": error_string(err),
	})
	print("[fxcap] %s %s %s" % [shot["name"], str(img.get_size()), error_string(err)])


func _write_manifest() -> void:
	var data := {
		"tool": "fx_capture_integrated",
		"level": LEVEL_ID,
		"started_at": Time.get_datetime_string_from_system(true),
		"shots": _shots,
		"window": [get_window().size.x, get_window().size.y],
		"viewport": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
	}
	var f := FileAccess.open(OUT_DIR.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  ") + "\n")
		f.close()
