// Preview-only water: dark river with a moving normal, reflections from the
// environment sky (the real river module owns the shipping water).
shader_type spatial;

varying vec3 wp;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), u.x),
		mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wp.xz * 0.075;
	float t = TIME * 0.55;
	float n = vnoise(p * 1.7 + vec2(t * 0.5, t * 0.2))
		+ 0.5 * vnoise(p * 4.1 - vec2(t * 0.9, t * 0.35));
	vec2 grad = vec2(
		vnoise(p * 1.7 + vec2(0.08, 0.0) + vec2(t * 0.5, t * 0.2)) - vnoise(p * 1.7 + vec2(t * 0.5, t * 0.2)),
		vnoise(p * 1.7 + vec2(0.0, 0.08) + vec2(t * 0.5, t * 0.2)) - vnoise(p * 1.7 + vec2(t * 0.5, t * 0.2)));
	vec3 wn = normalize(vec3(grad.x * 1.6, 1.0, grad.y * 1.6));
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	NORMAL = vn;

	ALBEDO = mix(vec3(0.006, 0.014, 0.026), vec3(0.020, 0.030, 0.055), n * 0.5);
	ROUGHNESS = 0.055;
	METALLIC = 0.02;
	SPECULAR = 0.75;
}
