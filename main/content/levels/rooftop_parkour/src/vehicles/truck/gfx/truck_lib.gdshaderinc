// ============================================================================
//  truck_lib — procedural surface math shared by the hauler shaders.
//  Noise, panel grids, grime streaks and derivative bump only.
// ============================================================================

float t_hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 t_hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float t_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = t_hash21(i);
	float b = t_hash21(i + vec2(1.0, 0.0));
	float c = t_hash21(i + vec2(0.0, 1.0));
	float d = t_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float t_fbm2(vec2 p, int oct) {
	float a = 0.5, s = 0.0, n = 0.0;
	for (int i = 0; i < oct; i++) {
		s += a * t_noise2(p);
		n += a;
		p = p * 2.03 + vec2(11.7, 5.1);
		a *= 0.5;
	}
	return s / max(n, 0.0001);
}

float t_turb2(vec2 p, int oct) {
	float a = 0.5, s = 0.0, n = 0.0;
	for (int i = 0; i < oct; i++) {
		s += a * abs(t_noise2(p) * 2.0 - 1.0);
		n += a;
		p = p * 2.05 + vec2(4.3, 9.1);
		a *= 0.5;
	}
	return s / max(n, 0.0001);
}

// Panel seams (1 = seam) + per-cell random tint + inside-cell coordinates.
float t_panels(vec2 uv, vec2 size, float stagger, float seed,
		out vec2 cell, out vec2 f, out float rnd) {
	vec2 s = uv / size;
	float row = floor(s.y);
	s.x += t_hash21(vec2(row, 3.7) + seed) * stagger;
	cell = floor(s);
	f = fract(s);
	vec2 d = min(f, 1.0 - f) * size;
	float dist = min(d.x, d.y);
	rnd = t_hash21(cell + seed * 17.0);
	float footprint = max(length(fwidth(uv)), 0.0001);
	float coverage = 1.0 - smoothstep(0.004, 0.018 + footprint * 0.65, dist);
	return coverage * min(1.0, 0.018 / footprint);
}

// Vertically stretched turbulence used for rain streaks and oil runs.
float t_streaks(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale, uv.y * scale * 0.07) + seed;
	return t_turb2(p, 4);
}

float t_scratches(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale * 0.05, uv.y * scale * 1.8) + seed;
	float n = t_noise2(p);
	return smoothstep(0.74, 0.92, n);
}

// Derivative bump; caps grazing gradients so highlights never invert.
vec3 t_bump(vec3 N, vec3 P, float h, float strength) {
	vec3 dpdx = dFdx(P);
	vec3 dpdy = dFdy(P);
	float dhdx = dFdx(h) * strength;
	float dhdy = dFdy(h) * strength;
	vec3 r1 = cross(dpdy, N);
	vec3 r2 = cross(N, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhdx * r1 + dhdy * r2);
	vec3 slope = grad / max(abs(det), 1e-8);
	slope /= max(1.0, length(slope) / 1.2);
	return normalize(N - slope);
}
