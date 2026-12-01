shader_type sky;

// Rainy megacity night sky for the showroom preview: deep indigo zenith,
// sodium/neon horizon glow, low scudding cloud deck and faint drizzle.

uniform vec3 zenith : source_color = vec3(0.018, 0.026, 0.050);
uniform vec3 horizon : source_color = vec3(0.130, 0.165, 0.235);
uniform vec3 city_glow : source_color = vec3(0.26, 0.12, 0.38);
uniform vec3 neon_edge : source_color = vec3(0.05, 0.24, 0.38);
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.55;

float h21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
		mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 6; i++) {
		v += a * vn(p);
		p = p * 2.07 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(horizon, zenith, pow(up, 0.55));

	// City light dome hugging the horizon.
	float band = exp(-abs(d.y) * 14.0);
	col += city_glow * band * 0.35;
	col += neon_edge * exp(-max(d.y, 0.0) * 30.0) * 0.25;

	// Cloud deck projected on a plane above the camera.
	if (d.y > 0.002) {
		vec2 cp = d.xz / (d.y + 0.10) * 0.55 + vec2(TIME * 0.004, TIME * 0.0015);
		float cloud = fbm(cp * 1.4);
		float veil = smoothstep(0.42, 0.78, cloud) * smoothstep(0.0, 0.25, d.y);
		vec3 cloud_col = mix(vec3(0.020, 0.028, 0.045), vec3(0.075, 0.080, 0.115), cloud);
		cloud_col += city_glow * 0.18 * (1.0 - smoothstep(0.0, 0.4, d.y));
		col = mix(col, cloud_col, veil * cloud_amount);
	}

	// High haze where the city lights scatter.
	col += vec3(0.06, 0.10, 0.16) * pow(1.0 - up, 7.0) * 0.4;

	COLOR = col;
}
