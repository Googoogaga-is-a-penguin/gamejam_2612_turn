// ============================================================================
//  truck_rain.gdshader — preview-only falling rain streaks (additive quads).
// ============================================================================
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.55, 0.66, 0.80);
uniform float energy = 0.12;

void fragment() {
	float edge = smoothstep(0.0, 0.42, UV.x) * (1.0 - smoothstep(0.58, 1.0, UV.x));
	float tail = smoothstep(0.0, 0.18, UV.y) * (1.0 - smoothstep(0.82, 1.0, UV.y));
	ALBEDO = tint * energy * edge * tail;
	ALPHA = 1.0;
}
