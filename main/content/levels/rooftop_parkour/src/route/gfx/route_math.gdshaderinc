// ============================================================================
//  route_math.gdshaderinc — procedural surface math for the rooftop route.
//  Everything is analytic: hashes, value noise, fbm, panels, derivative bump.
//  Kept self-contained so the route module owns no other level's shader code.
// ============================================================================

float r_sat(float x) { return clamp(x, 0.0, 1.0); }

float r_hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float r_hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 r_hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float r_hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float r_noise2_raw(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = r_hash21(i);
	float b = r_hash21(i + vec2(1.0, 0.0));
	float c = r_hash21(i + vec2(0.0, 1.0));
	float d = r_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float r_noise2(vec2 p) {
	vec2 fwv = fwidth(p);
	float fade = 1.0 - smoothstep(0.40, 1.40, max(fwv.x, fwv.y));
	return mix(0.5, r_noise2_raw(p), fade);
}

float r_fbm2(vec2 p, int oct) {
	vec2 fwv = fwidth(p);
	float fw = max(fwv.x, fwv.y);
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		float fade = 1.0 - smoothstep(0.40, 1.40, fw);
		s += a * mix(0.5, r_noise2_raw(p), fade);
		n += a;
		p = p * 2.03 + vec2(11.7, 5.1);
		fw *= 2.03;
		a *= 0.5;
	}
	return s / max(n, 0.0001);
}

float r_turb2(vec2 p, int oct) {
	vec2 fwv = fwidth(p);
	float fw = max(fwv.x, fwv.y);
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		float fade = 1.0 - smoothstep(0.40, 1.40, fw);
		s += a * abs(mix(0.5, r_noise2_raw(p), fade) * 2.0 - 1.0);
		n += a;
		p = p * 2.05 + vec2(4.3, 9.1);
		fw *= 2.05;
		a *= 0.5;
	}
	return s / max(n, 0.0001);
}

// Panel seam mask.  uv/metric p in meters, cell size in meters.
// Returns 1 at seams (already footprint-faded), 0 inside cells.
float r_panels(vec2 p, vec2 cell_size, float stagger, float seed,
		out vec2 cell, out vec2 f, out float rnd) {
	vec2 s = p / cell_size;
	float row = floor(s.y);
	s.x += r_hash21(vec2(row, 3.7) + seed) * stagger;
	cell = floor(s);
	f = fract(s);
	vec2 d = min(f, 1.0 - f) * cell_size;
	float dist = min(d.x, d.y);
	rnd = r_hash21(cell + seed * 17.0);
	float footprint = max(length(fwidth(p)), 0.0001);
	float coverage = 1.0 - smoothstep(0.002, 0.014 + footprint * 0.7, dist);
	return coverage * min(1.0, 0.014 / footprint);
}

// Derivative-based bump.  N and P (view space) are the fragment normal / position.
vec3 r_bump(vec3 N, vec3 P, float h, float strength) {
	vec3 dpdx = dFdx(P);
	vec3 dpdy = dFdy(P);
	float foot = max(length(dpdx), length(dpdy));
	float foot_fade = 1.0 - smoothstep(0.015, 0.09, foot);
	float ndv = abs(dot(N, normalize(-P)));
	float view_fade = smoothstep(0.08, 0.35, ndv);
	float w = strength * foot_fade * view_fade;
	if (w <= 0.001) {
		return N;
	}
	float dhdx = dFdx(h) * w;
	float dhdy = dFdy(h) * w;
	vec3 r1 = cross(dpdy, N);
	vec3 r2 = cross(N, dpdx);
	float det = dot(dpdx, r1);
	float inv_det = det / (det * det + 1e-6);
	vec3 slope = (dhdx * r1 + dhdy * r2) * inv_det;
	slope *= smoothstep(1e-6, 1e-4, abs(det));
	float sl = length(slope);
	slope /= (1.0 + sl / 0.45);
	return normalize(N - slope);
}

// Anti-aliased grid line on a metric coordinate (1 at cell boundary).
float r_grid_line(float x, float width) {
	float fw = max(fwidth(x), 1e-4);
	float w = clamp(width, 0.0, 1.0);
	float f = abs(fract(x) - 0.5) * 2.0;
	float aa = smoothstep(1.0 - w - fw, 1.0 - w + fw, f);
	float fade = 1.0 - smoothstep(0.28, 0.85, fw);
	return mix(w * 0.5, aa, fade);
}

float r_streaks(vec2 p, float scale, float seed) {
	return r_turb2(vec2(p.x * scale, p.y * scale * 0.07) + seed, 3);
}

float r_scratches(vec2 p, float scale, float seed) {
	vec2 q = vec2(p.x * scale * 0.06, p.y * scale * 1.9) + seed;
	return smoothstep(0.74, 0.92, r_noise2(q));
}
