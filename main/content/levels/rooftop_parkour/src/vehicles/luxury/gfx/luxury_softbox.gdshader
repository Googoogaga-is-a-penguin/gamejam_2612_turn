shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Soft neon fog-bank / studio reflector used only by the preview stage.
// Large emissive panels give the black coachwork something to reflect so the
// facets read at night without flattening the scene with fill lights.

uniform vec3 color_a : source_color = vec3(0.06, 0.30, 0.55);
uniform vec3 color_b : source_color = vec3(0.45, 0.10, 0.35);
uniform float intensity = 0.8;
uniform float edge_start : hint_range(0.0, 1.0) = 0.35;
uniform float edge_end : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = max(abs(p.x), abs(p.y));
	float shape = 1.0 - smoothstep(edge_start, edge_end, d);
	float band = 0.65 + 0.35 * smoothstep(0.0, 1.0, UV.y);
	vec3 col = mix(color_a, color_b, clamp(UV.y, 0.0, 1.0));
	ALBEDO = col * intensity * shape * band;
	ALPHA = 1.0;
}
