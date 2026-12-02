extends Control
## Full-screen startup splash video player (Ogg Theora + Vorbis audio).
## Plays once on game launch, preserves audio, supports click/key skip,
## and fades smoothly into the main menu.

signal completed

const VIDEO_PATH := "res://assets/ui/intro/startup_intro.ogv"

var _player: VideoStreamPlayer
var _skip_label: Label
var _finishing := false


static func can_play() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var args := OS.get_cmdline_user_args()
	for flag in [
		"--no-intro", "--load-bench", "--bench", "--play-bench", "--hud-smoke",
		"--blade-terrain-check", "--repro", "--repro-stab", "--repro2", "--repro3",
		"--verify-body", "--rooftop-capture", "--rooftop-autotest",
		"--rooftop-c-jump-test", "--rooftop-respawn-test", "--rooftop-city-audit",
		"--rooftop-collision-check", "--rooftop-jump-probe"
	]:
		if flag in args:
			return false
	for a in args:
		if a.begins_with("--rooftop-preview="):
			return false
	return ResourceLoader.exists(VIDEO_PATH)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200

	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var stream := load(VIDEO_PATH) as VideoStream
	if stream == null:
		_finish_immediately()
		return

	_player = VideoStreamPlayer.new()
	_player.stream = stream
	_player.expand = true
	_player.autoplay = false
	_player.volume_db = 0.0
	_player.audio_track = 0
	_player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.finished.connect(_fade_out_and_finish)
	add_child(_player)

	_skip_label = Label.new()
	_skip_label.text = "点击或按任意键跳过"
	_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skip_label.add_theme_font_size_override("font_size", 18)
	_skip_label.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0, 0.45))
	_skip_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.offset_left = -240.0
	_skip_label.offset_top = -52.0
	_skip_label.offset_right = -28.0
	_skip_label.offset_bottom = -20.0
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_skip_label)

	_player.play()


func _input(event: InputEvent) -> void:
	if _finishing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		_fade_out_and_finish()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		_fade_out_and_finish()


func _fade_out_and_finish() -> void:
	if _finishing:
		return
	_finishing = true
	if is_instance_valid(_player):
		_player.stop()
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 0.0, 0.45)
	tw.tween_callback(func() -> void:
		completed.emit()
		queue_free()
	)


func _finish_immediately() -> void:
	_finishing = true
	completed.emit()
	queue_free()
