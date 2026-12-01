shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Procedural facade for the billboard preview backdrop (not part of the
// billboard itself): concrete piers, ribbon windows, floor slabs, lit office
// clusters, rain streaks and grime.  World-space so every box keeps its scale.

uniform float variant = 0.0;
uniform float seed = 0.0;
uniform vec3 wall_col : source_color = vec3(0.055, 0.062, 0.078);
uniform vec3 frame_col : source_color = vec3(0.11, 0.125, 0.15);
uniform float window_scale = 3.1;    // world units per window cell
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.16;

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
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p *= 2.07;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv;
	if (abs(NORMAL.y) > 0.7) {
		uv = wp.xz;
	} else if (abs(NORMAL.x) > abs(NORMAL.z)) {
		uv = wp.zy;
	} else {
		uv = wp.xy;
	}
	float s = seed * 9.1 + variant * 3.3;

	// ---------------------------------------------------------- concrete skin
	float n = fbm(uv * 0.045 + s);
	float fine = vnoise(uv * 0.55 + s * 2.0);
	vec3 col = wall_col * (0.72 + 0.52 * n) * (0.93 + 0.14 * fine);
	float streak = smoothstep(0.55, 0.95, vnoise(vec2(uv.x * 0.09 + s, uv.y * 0.010)));
	col *= 1.0 - streak * 0.30;
	float soot = smoothstep(0.60, 0.9, fbm(vec2(uv.x * 0.018, uv.y * 0.045) + s));
	col *= 1.0 - soot * 0.30;

	// ------------------------------------------------------- structure grid
	vec2 wuv = uv / window_scale;
	vec2 cell = floor(wuv);
	vec2 f = fract(wuv);
	// piers every 5 bays, slabs every 3 storeys
	float pierf = fract(wuv.x / 5.0);
	float pier = 1.0 - smoothstep(0.0, 0.045, min(pierf, 1.0 - pierf));
	float slabf = fract(wuv.y / 3.0);
	float slab = 1.0 - smoothstep(0.0, 0.05, slabf);
	// ribbon windows: wide, shallow, thin mullions
	float win = step(0.05, f.x) * step(f.x, 0.95) * step(0.34, f.y) * step(f.y, 0.88);
	win *= 1.0 - pier;
	// interior depth: window recess darkens the top, sill catches light
	float recess = smoothstep(0.34, 0.44, f.y) * 0.5 + 0.5;

	// ---------------------------------------------------------- lit windows
	float h = h21(cell + vec2(s, variant * 7.0));
	// whole floors are lit together sometimes (office clusters)
	float floor_id = floor(wuv.y / 3.0);
	float cluster = h21(vec2(floor_id, variant * 3.0));
	float lit = step(1.0 - lit_ratio * (0.4 + 1.2 * cluster), h);
	vec3 warm = mix(vec3(0.9, 0.62, 0.34), vec3(0.42, 0.66, 0.86), step(0.6, h21(cell + 9.0)));
	float glow = lit * (0.25 + 0.75 * pow(h21(cell + 21.0), 2.0));
	float curtain = step(0.7, h21(cell + 41.0));
	glow *= 1.0 - curtain * 0.7;

	// ------------------------------------------------------------- shading
	col = mix(col, frame_col * (0.5 + 0.35 * fine), win * 0.55);
	col *= 1.0 - pier * 0.35;
	col *= 1.0 - slab * 0.45;
	// glass reflects the sky: brighter at the top of every window
	float sheen = smoothstep(0.5, 0.95, f.y) * win * (1.0 - lit);
	col += vec3(0.05, 0.075, 0.11) * sheen;

	float cam_dist = length(VERTEX);  // view space distance
	float far_fade = 1.0 - smoothstep(260.0, 780.0, cam_dist);
	ALBEDO = col;
	EMISSION = warm * glow * win * recess * 1.1 * far_fade;
	ROUGHNESS = mix(0.82, 0.34, win);
	METALLIC = mix(0.05, 0.25, win);
	SPECULAR = 0.22;
}
