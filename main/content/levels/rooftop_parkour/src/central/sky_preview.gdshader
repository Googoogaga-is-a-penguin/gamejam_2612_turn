shader_type sky;
render_mode use_debanding;

// Preview-only sky.  The level's fx module owns the final sky; this one exists
// so the central tower can be lit and captured correctly in isolation.

uniform vec3 u_zenith : source_color = vec3(0.004, 0.008, 0.018);
uniform vec3 u_horizon : source_color = vec3(0.028, 0.036, 0.052);
uniform vec3 u_glow : source_color = vec3(0.055, 0.048, 0.042);
uniform vec3 u_moon_dir = vec3(-0.35, 0.55, 0.75);
uniform vec3 u_moon_col : source_color = vec3(0.72, 0.78, 0.92);

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash13(vec3(i, 0.0)), hash13(vec3(i + vec2(1, 0), 0.0)), f.x),
		mix(hash13(vec3(i + vec2(0, 1), 0.0)), hash13(vec3(i + vec2(1, 1), 0.0)), f.x), f.y);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = clamp(d.y, -0.2, 1.0);
	vec3 col = mix(u_horizon, u_zenith, pow(clamp(h, 0.0, 1.0), 0.55));

	// low city glow, stronger on the +Z city side
	float low = exp(-max(h, 0.0) * 13.0);
	col += u_glow * low * (0.45 + 0.55 * smoothstep(0.0, 0.65, d.z * 0.5 + 0.5));

	// stars: small round points, not blocky cells
	vec3 sp = d * 560.0;
	vec3 cell = floor(sp);
	vec3 f = fract(sp) - 0.5;
	float hs = hash13(cell);
	float star = step(0.9972, hs) * smoothstep(0.30, 0.02, length(f));
	float twinkle = 0.55 + 0.45 * sin(TIME * 2.6 + hs * 60.0);
	col += vec3(0.78, 0.84, 1.0) * star * twinkle * smoothstep(0.10, 0.55, h) * 0.8;

	// moon disc + halo
	float md = dot(d, normalize(u_moon_dir));
	col += u_moon_col * pow(max(md, 0.0), 1600.0) * 1.8;
	col += u_moon_col * pow(max(md, 0.0), 70.0) * 0.06;

	// high thin cloud bands
	if (h > 0.0) {
		vec2 cp = d.xz / max(h + 0.18, 0.08) * 2.2;
		float c = vnoise(cp * 1.1 + vec2(TIME * 0.004, 0.0)) * 0.6
			+ vnoise(cp * 2.7) * 0.4;
		float band = smoothstep(0.62, 0.9, c) * smoothstep(0.0, 0.22, h) * (1.0 - smoothstep(0.55, 1.0, h));
		col += vec3(0.10, 0.11, 0.14) * band;
	}

	COLOR = col;
}
