extends RefCounted

const RECALL_DARK := Color(0.016, 0.026, 0.041)

const NeonPanel = preload("res://ui/neon_panel.gd")
const INK := Color("#070b14")
const TEXT := Color("#f2f7ff")
const MUTED := Color("#a6bdd6")
const FOCUS := Color("#72ccff")
const ACCENT_ALT := Color("#c5a3ff")
const BATTLE_CUE := Color("#72ccff")
const BLOCKED := Color("#ffca7a")
const DANGER := Color("#ff4d6d")
const PHASE := Color("#c5a3ff")

const METAL_LIGHT_SHADER_CODE := """
shader_type canvas_item;
render_mode blend_add;

uniform vec2 mouse_pos = vec2(640.0, 360.0);
uniform vec2 view_size = vec2(1280.0, 720.0);
uniform vec3 accent_primary : source_color = vec3(0.447, 0.800, 1.0);
uniform vec3 accent_secondary : source_color = vec3(0.773, 0.639, 1.0);
uniform float light_strength : hint_range(0.0, 1.0) = 0.42;
uniform float grid_strength : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.045;

void fragment() {
	vec2 px = UV * view_size;
	vec2 delta = px - mouse_pos;
	float dist = length(delta);
	float halo = exp(-dist * dist / (480.0 * 480.0));
	float core = exp(-dist * dist / (185.0 * 185.0));
	float glint = exp(-dist * dist / (72.0 * 72.0));

	// Anisotropic brushed cold-metal reflection + directional metallic streak
	float diag = px.x * 0.32 + px.y * 0.94;
	float brush = sin(diag * 1.25) * 0.5 + 0.5;
	float fine = sin(diag * 3.7) * 0.5 + 0.5;
	float sheen = pow(brush, 2.4) * 0.7 + fine * 0.3;
	// Subtle diagonal specular flare band passing through mouse position
	float band_d = abs(delta.x * 0.28 - delta.y * 0.96);
	float streak = exp(-band_d * band_d / (34.0 * 34.0)) * exp(-dist * dist / (320.0 * 320.0));

	vec3 light_col = mix(accent_secondary, accent_primary, clamp(0.28 + halo * 0.72, 0.0, 1.0));
	light_col = mix(light_col, vec3(0.94, 0.98, 1.0), clamp(glint * 0.65 + streak * 0.35, 0.0, 1.0));
	float intensity = halo * light_strength * (0.58 + sheen * 0.62);
	intensity += core * light_strength * 0.65;
	intensity += glint * light_strength * 0.52;
	intensity += streak * light_strength * 0.38;
	intensity += grain_strength * brush * (0.12 + halo * 0.85);

	if (grid_strength > 0.001) {
		vec2 cell = abs(fract(px / 56.0 - 0.5) - 0.5) * 56.0;
		float line = 1.0 - smoothstep(0.0, 1.5, min(cell.x, cell.y));
		float grid_mask = 0.08 + halo * 0.92 + core * 0.45;
		intensity += line * grid_strength * grid_mask;
	}

	COLOR = vec4(light_col * clamp(intensity, 0.0, 0.85), 1.0);
}
"""


class MetalLightOverlay extends ColorRect:
	var _mat: ShaderMaterial
	var _show_corners := true

	func _init(show_grid := false, strength := 0.38, show_corners := true) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_show_corners = show_corners
		var shader := Shader.new()
		shader.code = METAL_LIGHT_SHADER_CODE
		_mat = ShaderMaterial.new()
		_mat.shader = shader
		_mat.set_shader_parameter("light_strength", strength)
		_mat.set_shader_parameter("grid_strength", 0.24 if show_grid else 0.0)
		material = _mat

	func _process(_delta: float) -> void:
		var vp := get_viewport()
		if vp == null:
			return
		_mat.set_shader_parameter("mouse_pos", vp.get_mouse_position())
		_mat.set_shader_parameter("view_size", size.max(Vector2.ONE))
		if _show_corners:
			queue_redraw()

	func _draw() -> void:
		if not _show_corners or size.x < 60.0 or size.y < 60.0:
			return
		var pad := 22.0
		var arm := 28.0
		var col := Color(FOCUS.r, FOCUS.g, FOCUS.b, 0.62)
		var col2 := Color(ACCENT_ALT.r, ACCENT_ALT.g, ACCENT_ALT.b, 0.58)
		# Top-left
		draw_line(Vector2(pad, pad), Vector2(pad + arm, pad), col, 1.5, true)
		draw_line(Vector2(pad, pad), Vector2(pad, pad + arm), col, 1.5, true)
		# Top-right
		draw_line(Vector2(size.x - pad, pad), Vector2(size.x - pad - arm, pad), col2, 1.5, true)
		draw_line(Vector2(size.x - pad, pad), Vector2(size.x - pad, pad + arm), col2, 1.5, true)
		# Bottom-left
		draw_line(Vector2(pad, size.y - pad), Vector2(pad + arm, size.y - pad), col2, 1.5, true)
		draw_line(Vector2(pad, size.y - pad), Vector2(pad, size.y - pad - arm), col2, 1.5, true)
		# Bottom-right
		draw_line(Vector2(size.x - pad, size.y - pad), Vector2(size.x - pad - arm, size.y - pad), col, 1.5, true)
		draw_line(Vector2(size.x - pad, size.y - pad), Vector2(size.x - pad, size.y - pad - arm), col, 1.5, true)


static func add_metal_light(parent: Control, show_grid := false, strength := 0.38, show_corners := true) -> MetalLightOverlay:
	var overlay := MetalLightOverlay.new(show_grid, strength, show_corners)
	parent.add_child(overlay)
	return overlay


static func game_title() -> String:
	return String(ProjectSettings.get_setting("application/config/name"))


static func theme() -> Theme:
	var skin := Theme.new()
	skin.default_font = load("res://runtime/fonts/act/ui_font.tres") as Font
	skin.default_font_size = 22
	var normal := surface()
	var hover := surface(Color(0.075, 0.125, 0.215, 0.40), Color(FOCUS, 0.72), FOCUS)
	var pressed := surface(Color(0.055, 0.095, 0.175, 0.50), Color(ACCENT_ALT, 0.80), ACCENT_ALT)
	for control in ["Button", "CheckButton"]:
		skin.set_color("font_color", control, TEXT)
		skin.set_color("font_hover_color", control, TEXT)
		skin.set_color("font_pressed_color", control, TEXT)
		skin.set_color("font_hover_pressed_color", control, TEXT)
		skin.set_color("font_focus_color", control, TEXT)
		skin.set_color("font_disabled_color", control, Color("#6a7d96"))
		skin.set_stylebox("normal", control, normal)
		skin.set_stylebox("hover", control, hover)
		skin.set_stylebox("pressed", control, pressed)
		skin.set_stylebox("hover_pressed", control, hover)
		skin.set_stylebox("focus", control, surface(Color(0.07, 0.12, 0.20, 0.24), Color(FOCUS, 0.85), FOCUS))
		skin.set_stylebox("disabled", control, surface(Color(0.05, 0.08, 0.14, 0.22), Color(0.45, 0.55, 0.68, 0.20)))
	skin.set_stylebox("pressed", "CheckButton", normal)
	skin.set_color("button_checked_color", "CheckButton", FOCUS)
	skin.set_color("button_unchecked_color", "CheckButton", MUTED)
	skin.set_stylebox("slider", "HSlider", _slider_track(Color(0.14, 0.20, 0.30, 0.45)))
	skin.set_stylebox("grabber_area", "HSlider", _slider_track(Color(FOCUS, 0.68)))
	skin.set_stylebox("grabber_area_highlight", "HSlider", _slider_track(Color(ACCENT_ALT, 0.85)))
	return skin


static func surface(fill := Color(0.047, 0.075, 0.133, 0.24), rim := Color(0.69, 0.84, 1.0, 0.26),
		signal_color := Color.TRANSPARENT) -> StyleBox:
	var box := NeonPanel.new()
	box.fill = fill
	box.rim = rim
	box.signal_color = signal_color
	box.secondary_color = ACCENT_ALT
	box.content_margin_left = 24
	box.content_margin_right = 22
	box.content_margin_top = 7
	box.content_margin_bottom = 7
	return box


static func active_surface() -> StyleBox:
	return surface(Color(0.08, 0.14, 0.24, 0.38), Color(FOCUS, 0.82), FOCUS)


static func primary_surface() -> StyleBox:
	return surface(Color(0.068, 0.12, 0.21, 0.34), Color(FOCUS, 0.68), ACCENT_ALT)


static func comm_surface(emergency := false) -> StyleBox:
	if emergency:
		return surface(Color(0.18, 0.055, 0.11, 0.26), Color(DANGER, 0.64), DANGER)
	return surface(Color(0.06, 0.105, 0.185, 0.22), Color(FOCUS, 0.48), FOCUS)


static func _slider_track(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.content_margin_top = 2
	box.content_margin_bottom = 2
	box.set_corner_radius_all(2)
	return box


static func label(value: String, size: int, color := TEXT) -> Label:
	var result := Label.new()
	result.text = value
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	return result


static func bind_button_audio(control: BaseButton, click_cue := "ui_button_click") -> void:
	control.mouse_entered.connect(func() -> void:
		if not control.disabled:
			TurnEnemyAudio.play_ui("ui_hover_blip", 0.32)
	)
	if not click_cue.is_empty():
		control.pressed.connect(func() -> void: TurnEnemyAudio.play_ui(click_cue))


static func button(title: String, action := Callable(), click_cue := "ui_button_click") -> Button:
	var result := Button.new()
	result.text = title
	result.alignment = HORIZONTAL_ALIGNMENT_LEFT
	result.custom_minimum_size.y = 56
	bind_button_audio(result, click_cue)
	if action.is_valid():
		result.pressed.connect(action)
	return result


static func minimize_button(action: Callable) -> Button:
	var result := button("最小化", action)
	result.name = "MinimizeWindow"
	result.tooltip_text = "最小化到任务栏"
	result.accessibility_name = "最小化窗口"
	result.custom_minimum_size.x = 160
	result.add_theme_color_override("font_color", MUTED)
	return result


static func shade(colors: PackedColorArray, offsets: PackedFloat32Array, end := Vector2.RIGHT) -> TextureRect:
	var gradient := Gradient.new()
	gradient.offsets = offsets
	gradient.colors = colors
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = end
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return picture
