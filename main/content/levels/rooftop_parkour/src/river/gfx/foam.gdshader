// Shore foam ribbon: soft noise breakup, thin bright edge, fades out toward open
// water using the shore distance field. Transparent, no depth write.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform float metres_per_unit = 0.547;
uniform float foam_energy = 0.6;
uniform vec3 foam_col : source_color = vec3(0.35, 0.44, 0.46);
uniform float flow_speed = 0.7;

varying vec3 wpos;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1, 0)), u.x),
		mix(h12(i + vec2(0, 1)), h12(i + vec2(1, 1)), u.x), u.y);
}
float fbm3(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vnoise(p);
		p = p * 2.11 + vec2(9.3, 5.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz * metres_per_unit;
	vec2 uvb = (p + vec2(2000.0, -2000.0)) / vec2(4000.0, 1000.0);
	float shore = texture(shore_tex, uvb).r * 64.0;
	float band = 1.0 - smoothstep(0.3, 7.5, shore);
	vec2 flow = vec2(TIME * flow_speed, TIME * -0.22);
	float n1 = fbm3(p * 1.25 + flow);
	float n2 = fbm3(p * 3.4 - flow * 1.6);
	float foam = band * smoothstep(0.34, 0.72, n1 * 0.7 + n2 * 0.5);
	// thin bright tongue at the waterline
	float edge = 1.0 - smoothstep(0.0, 1.4, shore);
	foam = max(foam, edge * (0.4 + 0.5 * n2));
	float a = foam * foam_energy * (0.35 + 0.65 * n2);
	ALBEDO = foam_col * (0.7 + 0.5 * n1);
	ALPHA = clamp(a, 0.0, 0.8);
	EMISSION = foam_col * a * 0.25;
}
