shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Preview-only neon tube: soft hot core with a diffuse colored coronas.

uniform vec3 neon_color : source_color = vec3(0.2, 0.8, 1.0);
uniform float intensity = 6.0;
uniform float flicker : hint_range(0.0, 1.0) = 0.05;
uniform float core_width : hint_range(0.0, 1.0) = 0.55;

void fragment() {
	float across = abs(UV.y * 2.0 - 1.0);
	float core = 1.0 - smoothstep(0.0, core_width, across);
	float halo = pow(max(1.0, 1.0 - across), 2.0);
	float f = 1.0 - flicker * (0.5 + 0.5 * sin(TIME * 9.0 + UV.x * 3.0));
	vec3 col = mix(neon_color, vec3(1.0), core * 0.55);
	ALBEDO = col * intensity * (core + halo * 0.35) * f;
	ALPHA = 1.0;
}
