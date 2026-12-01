// Shared procedural helpers for the luxury hover sedan shaders.
// Kept dependency-free so any of the vehicle shaders can include it.

float lux_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float lux_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(lux_hash21(i), lux_hash21(i + vec2(1.0, 0.0)), f.x),
		mix(lux_hash21(i + vec2(0.0, 1.0)), lux_hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float lux_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * lux_noise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}

// Cheap voronoi returning (F1 distance, cell id).
vec2 lux_cell(vec2 p) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float id = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = vec2(lux_hash21(n + g), lux_hash21(n + g + vec2(31.7, 17.3)));
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < d1) {
				d1 = d;
				id = lux_hash21(n + g + vec2(5.1, 9.7));
			}
		}
	}
	return vec2(sqrt(d1), id);
}

// Soft blade around a coordinate.
float lux_line(float x, float center, float width) {
	return 1.0 - smoothstep(0.0, width, abs(x - center));
}

// Streak field: thin vertical scratches in uv space (y stretched).
float lux_streak(vec2 uv, float density, float sharpness) {
	float n = lux_noise(vec2(uv.x * density, uv.y * 0.35));
	return smoothstep(0.68, 0.68 + sharpness, n);
}

vec2 lux_rot(vec2 p, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Triplanar frame for object-space procedural mapping.
// Returns tangent bases (u, v, normal) for the dominant object axis.
mat3 lux_axis_frame(vec3 n) {
	vec3 an = abs(n);
	if (an.y > max(an.x, an.z)) {
		return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0));
	}
	if (an.x > an.z) {
		return mat3(vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0));
	}
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0));
}

vec2 lux_axis_uv(vec3 p, vec3 n) {
	vec3 an = abs(n);
	if (an.y > max(an.x, an.z)) {
		return p.xz;
	}
	if (an.x > an.z) {
		return vec2(p.z, p.y);
	}
	return vec2(p.x, p.y);
}
