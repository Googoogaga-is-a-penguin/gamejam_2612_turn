shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// Camera-facing rain streak for the preview particle system.

uniform vec3 streak_col : source_color = vec3(0.55, 0.68, 0.86);
uniform float opacity = 0.32;

void fragment() {
	float a = smoothstep(0.5, 0.0, abs(UV.x - 0.5));
	a *= smoothstep(0.0, 0.30, UV.y) * smoothstep(1.0, 0.70, UV.y);
	ALBEDO = streak_col * a * 2.2;
	ALPHA = a * opacity;
}
