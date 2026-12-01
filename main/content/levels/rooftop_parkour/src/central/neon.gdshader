shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back, shadows_disabled, fog_disabled;

// Pure emissive neon tube / light strip.  Vertex COLOR.rgb = tint,
// COLOR.a = phase (0..1) so one material and one draw call can drive hundreds
// of independent strips.

uniform float u_intensity : hint_range(0.0, 2.0) = 1.0;

varying vec3 v_local;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_local = VERTEX;
	v_col = COLOR;
}

void fragment() {
	float phase = v_col.a * 6.28318;
	float pulse = 0.72 + 0.28 * sin(TIME * 1.7 + phase + v_local.y * 0.035);
	// occasional failing tube / power flicker
	float fl = hash12(vec2(floor(TIME * 9.0 + phase), floor(v_local.y * 0.03)));
	pulse *= mix(1.0, 0.35, step(0.985, fl));

	float scan = 0.88 + 0.12 * sin(v_local.y * 14.0 - TIME * 5.0 + phase);
	float hot = 1.0 + 0.55 * pow(max(0.0, sin(v_local.y * 0.9 - TIME * 2.2 + phase)), 12.0);

	ALBEDO = v_col.rgb * u_intensity * (1.55 * pulse * scan * hot + 0.25);
}
