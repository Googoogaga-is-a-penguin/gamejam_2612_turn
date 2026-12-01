shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

// Distant beacon layer: fog-immune glow bands, logo back-light and the vertical
// guide column.  Only shown beyond ~1.4 km (visibility_range on the node), so it
// keeps the tower legible from the city through fx's fog without changing the
// near-field art.

uniform vec3 u_tint : source_color = vec3(0.42, 0.86, 1.0);
uniform float u_intensity : hint_range(0.0, 4.0) = 0.55;
uniform float u_pulse = 1.0;

varying vec2 v_uv;
varying vec4 v_col;
varying vec3 v_local;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_uv = UV;
	v_col = COLOR;
	v_local = VERTEX;
}

void fragment() {
	float flick = 0.82 + 0.18 * sin(TIME * 1.4 + v_local.y * 0.03);
	float scan = 0.85 + 0.15 * sin(v_local.y * 0.5 - TIME * 2.0);
	float a = v_col.a * flick * scan * u_pulse;
	ALBEDO = v_col.rgb * u_intensity * (0.8 + 0.4 * scan);
	ALPHA = clamp(a, 0.0, 0.9);
}
