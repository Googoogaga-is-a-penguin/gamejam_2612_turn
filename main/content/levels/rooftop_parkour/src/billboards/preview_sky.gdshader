shader_type sky;

// Rainy cyberpunk sky for the billboard preview: zenith gradient, city glow at
// the horizon, low cloud deck and a smeared moon.

uniform vec3 zenith : source_color = vec3(0.012, 0.018, 0.038);
uniform vec3 horizon : source_color = vec3(0.115, 0.075, 0.115);
uniform vec3 city_glow : source_color = vec3(0.42, 0.14, 0.26);
uniform vec3 moon_dir = vec3(0.42, 0.38, -0.82);
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.62;
uniform float star_amount : hint_range(0.0, 1.0) = 0.35;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x),
		mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += vnoise(p) * a;
		p *= 2.11;
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = clamp(dir.y, -0.05, 1.0);
	vec3 col = mix(horizon, zenith, smoothstep(-0.02, 0.62, y));
	float hz = exp(-max(y, 0.0) * 6.0);
	// uneven city haze around the horizon
	float az = atan(dir.z, dir.x);
	float band = 0.55 + 0.45 * fbm(vec2(az * 1.6, 2.0));
	col += city_glow * hz * band * 0.85;

	// cloud deck projected onto a plane above the camera
	vec2 cuv = dir.xz / max(dir.y + 0.16, 0.09);
	float c1 = fbm(cuv * 0.55 + vec2(TIME * 0.0035, 0.0));
	float c2 = fbm(cuv * 1.7 - vec2(TIME * 0.002, 4.0));
	float cover = smoothstep(0.42, 0.72, c1 * 0.75 + c2 * 0.35) * cloud_amount;
	vec3 cloud_dark = vec3(0.035, 0.042, 0.06);
	vec3 cloud_lit = mix(vec3(0.16, 0.12, 0.16), city_glow * 1.4, hz);
	vec3 cloud_col = mix(cloud_dark, cloud_lit, smoothstep(0.12, 0.5, dir.y));
	col = mix(col, cloud_col, cover * 0.9);

	// stars poking through the cloud gaps
	float star = step(0.9992, h21(floor(dir.xz * 1400.0) + 3.0));
	col += vec3(0.7, 0.8, 1.0) * star * star_amount * (1.0 - cover) * smoothstep(0.15, 0.7, y);

	// moon
	vec3 md = normalize(moon_dir);
	float m = dot(dir, md);
	col += vec3(0.55, 0.6, 0.75) * smoothstep(0.9975, 0.9993, m) * 2.5;
	col += vec3(0.14, 0.16, 0.24) * smoothstep(0.985, 0.998, m) * 0.8;

	COLOR = col;
}
