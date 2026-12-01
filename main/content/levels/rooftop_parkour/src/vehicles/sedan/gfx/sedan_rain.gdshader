shader_type spatial;
// Preview-only rain streak quad.

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.55, 0.68, 0.90);
uniform float energy = 0.30;

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float across = 1.0 - abs(q.x);
	float along = 1.0 - abs(q.y);
	float a = smoothstep(0.0, 0.30, across) * smoothstep(0.0, 0.55, along);
	ALBEDO = tint * energy * a;
	ALPHA = a * 0.65;
}
