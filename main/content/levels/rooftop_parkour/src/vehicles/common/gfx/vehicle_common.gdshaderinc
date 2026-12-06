// ============================================================================
//  vehicle_common.gdshaderinc
//  Shared procedural math for all rooftop vehicle uber-shaders.
//  Helpers never touch fragment built-ins, so they can be called from any
//  style branch.  Prefixes: v_ = generic, l_ = luxury, t_ = truck.
// ============================================================================

float v_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float v_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = v_hash21(i);
	float b = v_hash21(i + vec2(1.0, 0.0));
	float c = v_hash21(i + vec2(0.0, 1.0));
	float d = v_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float v_fbm2(vec2 p, int oct) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return v_noise2(p);
#else
	float v = 0.0;
	float a = 0.5;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		v += a * v_noise2(p);
		n += a;
		p = p * 2.03 + vec2(11.7, 5.1);
		a *= 0.5;
	}
	return v / max(n, 0.0001);
#endif
}

float v_turb2(vec2 p, int oct) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return abs(v_noise2(p) * 2.0 - 1.0);
#else
	float v = 0.0;
	float a = 0.5;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		v += a * abs(v_noise2(p) * 2.0 - 1.0);
		n += a;
		p = p * 2.05 + vec2(4.3, 9.1);
		a *= 0.5;
	}
	return v / max(n, 0.0001);
#endif
}

float v_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = v_hash21(i.xy + i.z * 17.0);
	float n100 = v_hash21(i.xy + vec2(1.0, 0.0) + i.z * 17.0);
	float n010 = v_hash21(i.xy + vec2(0.0, 1.0) + i.z * 17.0);
	float n110 = v_hash21(i.xy + vec2(1.0, 1.0) + i.z * 17.0);
	float n001 = v_hash21(i.xy + (i.z + 1.0) * 17.0);
	float n101 = v_hash21(i.xy + vec2(1.0, 0.0) + (i.z + 1.0) * 17.0);
	float n011 = v_hash21(i.xy + vec2(0.0, 1.0) + (i.z + 1.0) * 17.0);
	float n111 = v_hash21(i.xy + vec2(1.0, 1.0) + (i.z + 1.0) * 17.0);
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

// Panel grid: 1 = seam.  `size` is the panel size in metres.
float v_panels(vec2 uv, vec2 size, float stagger, float seed,
		out vec2 cell, out vec2 f, out float rnd) {
	vec2 s = uv / size;
	float row = floor(s.y);
	s.x += v_hash21(vec2(row, 3.7) + seed) * stagger;
	cell = floor(s);
	f = fract(s);
	vec2 d = min(f, 1.0 - f) * size;
	float dist = min(d.x, d.y);
	rnd = v_hash21(cell + seed * 17.0);
	float footprint = max(length(fwidth(uv)), 0.0001);
	float coverage = 1.0 - smoothstep(0.004, 0.018 + footprint * 0.65, dist);
	return coverage * min(1.0, 0.018 / footprint);
}

float v_streaks(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale, uv.y * scale * 0.07) + seed;
	return v_turb2(p, 4);
}

float v_scratches(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale * 0.05, uv.y * scale * 1.8) + seed;
	return smoothstep(0.74, 0.92, v_noise2(p));
}

// Derivative bump (stable at grazing angles).
vec3 v_bump(vec3 N, vec3 P, float h, float strength) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return N;
#else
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
#endif
}

float v_aa_line(float x, float width) {
	float d = abs(fract(x + 0.5) - 0.5);
	float aa = fwidth(x) * 0.8 + 0.0006;
	return 1.0 - smoothstep(width, width + aa, d);
}

// ---------------------------------------------------------------- luxury set

float l_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float l_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(l_hash21(i), l_hash21(i + vec2(1.0, 0.0)), f.x),
		mix(l_hash21(i + vec2(0.0, 1.0)), l_hash21(i + vec2(1.0, 1.0)), f.x),
		f.y);
}

float l_fbm(vec2 p) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return l_noise(p);
#else
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * l_noise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
#endif
}

vec2 l_cell(vec2 p) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec2 n0 = floor(p);
	return vec2(length(fract(p) - 0.5), l_hash21(n0));
#else
	vec2 n = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float id = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = vec2(l_hash21(n + g), l_hash21(n + g + vec2(31.7, 17.3)));
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < d1) {
				d1 = d;
				id = l_hash21(n + g + vec2(5.1, 9.7));
			}
		}
	}
	return vec2(sqrt(d1), id);
#endif
}

float l_line(float x, float center, float width) {
	return 1.0 - smoothstep(0.0, width, abs(x - center));
}

vec2 l_rot(vec2 p, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

mat3 l_axis_frame(vec3 n) {
	vec3 an = abs(n);
	if (an.y > max(an.x, an.z)) {
		return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0));
	}
	if (an.x > an.z) {
		return mat3(vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0));
	}
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0));
}

vec2 l_axis_uv(vec3 p, vec3 n) {
	vec3 an = abs(n);
	if (an.y > max(an.x, an.z)) {
		return p.xz;
	}
	if (an.x > an.z) {
		return vec2(p.z, p.y);
	}
	return vec2(p.x, p.y);
}

// ---------------------------------------------------------------- truck set

float t_hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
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
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return t_noise2(p);
#else
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		s += a * t_noise2(p);
		n += a;
		p = p * 2.03 + vec2(11.7, 5.1);
		a *= 0.5;
	}
	return s / max(n, 0.0001);
#endif
}

float t_turb2(vec2 p, int oct) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return abs(t_noise2(p) * 2.0 - 1.0);
#else
	float a = 0.5;
	float s = 0.0;
	float n = 0.0;
	for (int i = 0; i < oct; i++) {
		s += a * abs(t_noise2(p) * 2.0 - 1.0);
		n += a;
		p = p * 2.05 + vec2(4.3, 9.1);
		a *= 0.5;
	}
	return s / max(n, 0.0001);
#endif
}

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

float t_streaks(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale, uv.y * scale * 0.07) + seed;
	return t_turb2(p, 4);
}

float t_scratches(vec2 uv, float scale, float seed) {
	vec2 p = vec2(uv.x * scale * 0.05, uv.y * scale * 1.8) + seed;
	float n = t_noise2(p);
	return smoothstep(0.74, 0.92, n);
}

vec3 t_bump(vec3 N, vec3 P, float h, float strength) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return N;
#else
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
#endif
}

// ---------------------------------------------------------------- layering

// Additive plume axial/radial masks shared by all flame styles.
float plume_radial(float uvx, float uvy, float layer) {
	float across = clamp(1.0 - abs(uvx - 0.5) * 2.0, 0.0, 1.0);
	float radial = pow(across, mix(1.55, 4.4, layer));
	float axial = pow(clamp(1.0 - uvy, 0.0, 1.0), mix(1.05, 2.35, layer));
	return radial * axial;
}

// ---------------------------------------------------------------- aliases

float hash21(vec2 p) { return v_hash21(p); }
float vnoise(vec2 p) {
	vec2 _fwv = fwidth(p);
	return mix(0.5, v_noise2(p), 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y)));
}
float fbm(vec2 p) { return v_fbm2(p, 4); }
float aa_line(float x, float width) { return v_aa_line(x, width); }

float line_mask(float v, float c, float w) {
	return 1.0 - smoothstep(w * 0.25, w, abs(v - c));
}

float l_seam_at(float z) {
	float d = 1e9;
	d = min(d, abs(z + 1.82));
	d = min(d, abs(z - 0.58));
	d = min(d, abs(z - 2.58));
	return 1.0 - smoothstep(0.0025, 0.0115, d);
}
