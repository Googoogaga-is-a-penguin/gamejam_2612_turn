// ============================================================================
//  route_math.gdshaderinc — procedural surface math for the V4 rooftop route.
//  Analytic hashes, anti-aliased value noise, FBM, staggered iron/concrete
//  panels, running-bond refractory brick, rivet rows, and derivative bump.
// ============================================================================

const float R_WORLD_TO_M = 0.547;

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
	float fade = 1.0 - smoothstep(0.38, 1.35, max(fwv.x, fwv.y));
	return mix(0.5, r_noise2_raw(p), fade);
}

float r_fbm2(vec2 p, int oct) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return r_noise2(p);
#else
	vec2 fwv = fwidth(p);
	float fw = max(fwv.x, fwv.y);
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		float fade = 1.0 - smoothstep(0.38, 1.35, fw);
		s += a * mix(0.5, r_noise2_raw(p), fade);
		n += a;
		p = p * 2.03 + vec2(11.7, 5.1);
		fw *= 2.03;
		a *= 0.5;
	}
	return s / max(n, 0.0001);
#endif
}

float r_turb2(vec2 p, int oct) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return abs(r_noise2(p) * 2.0 - 1.0);
#else
	vec2 fwv = fwidth(p);
	float fw = max(fwv.x, fwv.y);
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		float fade = 1.0 - smoothstep(0.38, 1.35, fw);
		s += a * abs(mix(0.5, r_noise2_raw(p), fade) * 2.0 - 1.0);
		n += a;
		p = p * 2.05 + vec2(4.3, 9.1);
		fw *= 2.05;
		a *= 0.5;
	}
	return s / max(n, 0.0001);
#endif
}

// Panel seam mask. p in meters, cell_size in meters.
// Returns 1 at seams (footprint-faded), 0 inside cells.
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
	float footprint = max(length(fwidth(p)), 0.0002);
	float coverage = 1.0 - smoothstep(0.003, 0.018 + footprint * 0.75, dist);
	return coverage * min(1.0, 0.022 / footprint);
}

// Running-bond brick mask. p in meters, brick_sz in meters (e.g. 0.32 x 0.095).
// Returns mortar mask (1 in mortar joint, 0 on brick face).
float r_brick(vec2 p, vec2 brick_sz, float seed, out vec2 bid, out float rnd) {
	vec2 g = p / brick_sz;
	float row = floor(g.y);
	g.x += mod(row, 2.0) * 0.5;
	bid = floor(g);
	rnd = r_hash21(bid + seed * 11.3);
	vec2 bf = abs(fract(g) - 0.5);
	vec2 fw = max(fwidth(g), vec2(0.0005));
	float lod = 1.0 - smoothstep(0.16, 0.58, max(fw.x, fw.y));
	float mx = smoothstep(0.45 - fw.x * 0.8, 0.49 + fw.x * 0.8, bf.x);
	float my = smoothstep(0.40 - fw.y * 0.8, 0.48 + fw.y * 0.8, bf.y);
	return max(mx, my) * lod;
}

// Rivet heads inset along a panel's perimeter. f in [0..1]^2 cell UV.
float r_panel_rivets(vec2 f, vec2 cell_size, vec2 counts, float footprint) {
	float lod = 1.0 - smoothstep(0.008, 0.036, footprint);
	if (lod <= 0.001) {
		return 0.0;
	}
	vec2 margin = vec2(0.045, 0.055) / max(cell_size, vec2(0.35));
	vec2 d_edge = min(f, 1.0 - f);
	float near_x = 1.0 - smoothstep(0.012, 0.032, abs(d_edge.x - margin.x));
	float near_y = 1.0 - smoothstep(0.012, 0.032, abs(d_edge.y - margin.y));
	float rx = length(vec2((d_edge.x - margin.x) * cell_size.x, (fract(f.y * counts.y) - 0.5) * (cell_size.y / counts.y)));
	float ry = length(vec2((fract(f.x * counts.x) - 0.5) * (cell_size.x / counts.x), (d_edge.y - margin.y) * cell_size.y));
	float dome_x = (1.0 - smoothstep(0.006, 0.016, rx)) * step(margin.y * 0.7, d_edge.y) * near_x;
	float dome_y = (1.0 - smoothstep(0.006, 0.016, ry)) * step(margin.x * 0.7, d_edge.x) * near_y;
	return max(dome_x, dome_y) * lod;
}

// Derivative-based bump in view space (Godot spatial NORMAL & VERTEX are view-space).
// Calibrated for U = 1 / 0.547 world units so formwork, mortar, rivets & ripples
// hold crisp directional specular out to 45+ metres without distant shimmer.
vec3 r_bump(vec3 N, vec3 P, float h, float strength) {
	vec3 dpdx = dFdx(P);
	vec3 dpdy = dFdy(P);
	float foot = max(length(dpdx), length(dpdy));
	float foot_fade = 1.0 - smoothstep(0.14, 0.68, foot);
	float ndv = abs(dot(N, normalize(-P)));
	float view_fade = smoothstep(0.05, 0.26, ndv);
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
	slope *= smoothstep(1e-6, 5e-5, abs(det));
	float sl = length(slope);
	slope /= (1.0 + sl / 0.82);
	return normalize(N - slope);
}

// Anti-aliased grid line on a unit-interval coordinate (1 at integer boundary).
float r_grid_line(float x, float width) {
	float fw = max(fwidth(x), 1e-4);
	float w = clamp(width, 0.0, 1.0);
	float f = abs(fract(x) - 0.5) * 2.0;
	float aa = smoothstep(1.0 - w - fw, 1.0 - w + fw, f);
	float fade = 1.0 - smoothstep(0.26, 0.82, fw);
	return mix(w * 0.4, aa, fade);
}

float r_streaks(vec2 p, float scale, float seed) {
	return r_turb2(vec2(p.x * scale, p.y * scale * 0.08) + seed, 3);
}

float r_scratches(vec2 p, float scale, float seed) {
	vec2 q = vec2(p.x * scale * 0.06, p.y * scale * 1.9) + seed;
	return smoothstep(0.74, 0.92, r_noise2(q));
}
