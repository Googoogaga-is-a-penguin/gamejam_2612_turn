// River water: dark moving water, procedural wind waves + rain rings, shore foam,
// and a planar-reflection composite with long neon streaks from the upper city.
//
// Reflection: river.gd mirrors the gameplay camera under the water plane into a
// low-resolution SubViewport. The reflected render is sampled with the water
// fragment's screen UV (standard planar mapping) and distorted by the wave normal.
// A procedural skyline term underneath keeps the surface from ever going black.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back, depth_draw_opaque;

uniform sampler2D reflection_tex : source_color, hint_default_black, filter_linear, repeat_disable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform float reflection_strength : hint_range(0.0, 2.0) = 1.0;
uniform float reflection_blur : hint_range(0.0, 3.0) = 1.0;
uniform float wave_scale : hint_range(0.0, 2.0) = 1.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.8;
uniform float flow_speed = 0.55;
uniform float foam_strength : hint_range(0.0, 2.0) = 1.0;
uniform float night : hint_range(0.0, 1.0) = 1.0;
uniform float metres_per_unit = 0.547;
uniform float debug_mode = 0.0;
uniform float planar_mix : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1, 0)), u.x),
		mix(h12(i + vec2(0, 1)), h12(i + vec2(1, 1)), u.x), u.y);
}
float fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec2(13.1, 7.3);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// ---------------------------------------------------------------- waves
// Returns height in metres at water-plane position p (metres).
float wave_height(vec2 p, float t) {
	float h = 0.0;
	h += 0.068 * sin(dot(p, vec2(0.24, 0.14)) * 0.42 + t * 0.72);
	h += 0.048 * sin(dot(p, vec2(-0.18, 0.31)) * 0.78 + t * 1.05);
	h += 0.036 * sin(dot(p, vec2(0.62, 0.28)) * 1.55 + t * 1.25);
	h += 0.024 * sin(dot(p, vec2(-0.34, 0.71)) * 2.6 + t * 1.65);
	h += 0.014 * sin(dot(p, vec2(0.88, -0.41)) * 4.7 + t * 2.15);
	h += 0.008 * sin(dot(p, vec2(-0.72, -0.63)) * 8.3 + t * 2.75);
	float n = fbm2(p * 0.36 + vec2(t * flow_speed * 0.12, t * 0.032));
	h += (n - 0.5) * 0.085;
	return h * wave_scale;
}

// Rain impact rings: cell-based, returns (height, radial gradient vector).
void rain_rings(vec2 p, float t, inout float h, inout vec2 grad) {
	const float cell_sz = 0.95;
	vec2 q = p / cell_sz;
	vec2 cell = floor(q);
	vec2 fp = fract(q) - 0.5;
	float rnd = h12(cell);
	float phase = fract(t * (0.55 + rnd * 0.55) + rnd * 7.13);
	float radius = phase * 0.46;
	vec2 d = fp * cell_sz;
	float dist = length(d);
	float band = (dist - radius) / 0.07;
	float wave = exp(-band * band) * (1.0 - phase) * 0.010 * rain_amount;
	h += wave;
	// derivative of the gaussian ring along radial direction
	float dw = -2.0 * band / 0.07 * wave;
	grad += (dist > 1e-4 ? d / dist : vec2(0.0)) * dw;
}

// ---------------------------------------------------------------- fake city reflection
vec3 neon_palette(float h) {
	if (h < 0.30) return vec3(0.22, 0.54, 1.00);  // sapphire blue
	if (h < 0.54) return vec3(0.36, 0.70, 1.00);  // electric cobalt
	if (h < 0.76) return vec3(0.62, 0.32, 1.00);  // neon violet
	if (h < 0.90) return vec3(1.00, 0.24, 0.68);  // hot pink
	return vec3(0.92, 0.36, 0.88);                // magenta rose
}

// Vertical neon bands anchored at the far bank and stretching toward the viewer.
// Works with or without the planar reflection: it is the guaranteed readable
// "upper-city lights on the water" layer.
vec3 fake_city_streaks(vec2 p, float t) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	const float far_z = 3000.0;
	float reach = clamp((far_z - p.y) / 1080.0, 0.0, 1.0);
	if (reach <= 0.002 || reach >= 0.998) return vec3(0.0);
	float zone = clamp(reach * 40.0, 0.0, 1.0) * (1.0 - reach);
	vec3 acc = vec3(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float spacing = (layer == 0) ? 56.0 : 128.0;
		float cell = floor((p.x + 320.0) / spacing);
		float h = h12(vec2(cell, float(layer) * 7.1));
		if (h < 0.16) continue;
		float h2 = h12(vec2(cell * 1.7 + 3.0, float(layer) + 2.0));
		float cx = (cell + 0.5) * spacing - 320.0 + (h2 - 0.5) * spacing * 0.44;
		float tri = abs(fract(p.y * 0.012 + t * 0.12 + cell * 0.37) * 2.0 - 1.0) * 2.0 - 1.0;
		float dx = p.x - cx - tri * (1.2 + 2.5 * reach);
		float w = (1.3 + 2.5 * reach) * ((layer == 0) ? 1.0 : 1.6);
		float q = (dx * dx) / (w * w);
		float core = 1.0 / ((1.0 + q) * (1.0 + q));
		acc += neon_palette(h) * (core * (0.45 + 0.55 * h2) * ((layer == 0) ? 1.15 : 0.65));
	}
	float bg = max(0.0, 1.0 - max(far_z - p.y, 0.0) / 80.0);
	acc += vec3(0.20, 0.58, 1.0) * (bg * bg * 0.24);
	return acc * (zone * 2.0);
#else
	const float far_z = 3000.0;
	float reach = clamp((far_z - p.y) / 1080.0, 0.0, 1.0);
	float zone = smoothstep(0.0, 0.025, reach) * pow(1.0 - reach, 0.88);
	vec3 acc = vec3(0.0);
	for (int layer = 0; layer < 3; layer++) {
		float spacing = layer == 0 ? 52.0 : (layer == 1 ? 112.0 : 210.0);
		float cell = floor((p.x + 320.0) / spacing);
		float cx = (cell + 0.5) * spacing - 320.0;
		float h = h12(vec2(cell, float(layer) * 7.1));
		float h2 = h12(vec2(cell * 1.7 + 3.0, float(layer) + 2.0));
		if (h < 0.14) continue;
		cx += (h2 - 0.5) * spacing * 0.46;
		float sway = sin(p.y * 0.06 + t * (0.55 + h2 * 0.8) + cell * 1.73)
			* (1.0 + 2.8 * reach);
		sway += sin(p.y * 0.31 + t * 1.7 + cell * 2.7) * (0.3 + 1.2 * reach);
		sway += sin(p.x * 0.008 + p.y * 0.018 + cell) * 3.2;
		float dx = p.x - cx - sway;
		float width = (1.15 + 2.45 * reach) * (layer == 0 ? 1.0 : (layer == 1 ? 1.45 : 2.1));
		float core = exp(-dx * dx / (width * width));
		core += 0.36 * exp(-dx * dx / (width * width * 0.24));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		float shatter = 0.52 + 0.34 * sin(p.y * 0.22 - t * 1.4 + cell * 1.3);
#else
		float shatter = vnoise(vec2(p.x * 0.48, p.y * 0.14 + t * 0.70))
			+ 0.28 * sin(p.y * 0.38 - t * 1.8 + cell);
#endif
		shatter = smoothstep(0.28, 0.72, shatter);
		float streak = core * (0.35 + 0.65 * h2) * shatter * (1.0 - reach * 0.52);
		acc += neon_palette(h) * streak * (layer == 0 ? 1.15 : (layer == 1 ? 0.75 : 0.45));
	}
	float bank_glow = exp(-max(far_z - p.y, 0.0) / 52.0);
	acc += vec3(0.20, 0.58, 1.0) * bank_glow * 0.24;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	acc *= 0.80 + 0.30 * vnoise(p * vec2(0.85, 0.45) + vec2(t * 0.65, 0.0));
#endif
	return acc * zone * 2.10;
#endif
}

void fragment() {
	vec2 p = wpos.xz * metres_per_unit;  // metres
	float t = TIME;
	float shore = texture(shore_tex, (p + vec2(2000.0, -2000.0)) / vec2(4000.0, 1000.0)).r * 64.0;
	float shore_fade = smoothstep(0.0, 14.0, shore);

	float dist0 = length(wpos - INV_VIEW_MATRIX[3].xyz) * metres_per_unit;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float sf_w = (0.35 + 0.65 * shore_fade) * wave_scale;
	float ph0 = dot(p, vec2(0.1008, 0.0588)) + t * 0.72;
	float ph1 = dot(p, vec2(-0.1404, 0.2418)) + t * 1.05;
	float ph2 = dot(p, vec2(0.9610, 0.4340)) + t * 1.25;
	float h = (0.068 * sin(ph0) + 0.048 * sin(ph1) + 0.036 * sin(ph2)) * sf_w;
	vec2 grad = (0.068 * cos(ph0) * vec2(0.1008, 0.0588)
		+ 0.048 * cos(ph1) * vec2(-0.1404, 0.2418)
		+ 0.036 * cos(ph2) * vec2(0.9610, 0.4340)) * (sf_w * (0.35 + 0.65 * shore_fade));
	grad *= mix(1.0, 0.58, smoothstep(50.0, 900.0, dist0));
#else
	float h = wave_height(p, t) * (0.35 + 0.65 * shore_fade);
	vec2 grad = vec2(0.0);
	float e = 0.22;
	float hx = wave_height(p + vec2(e, 0.0), t) * (0.35 + 0.65 * shore_fade);
	float hz = wave_height(p + vec2(0.0, e), t) * (0.35 + 0.65 * shore_fade);
	grad = vec2(hx - h, hz - h) / e;
	if (dist0 < 220.0) {
		rain_rings(p + vec2(t * 0.15, 0.0), t, h, grad);
	}
	grad *= (0.35 + 0.65 * shore_fade);

	// micro chop, two frequencies, faded with distance so the far field is not salt-and-pepper
	vec2 chop = vec2(
		vnoise(p * 2.7 + vec2(t * 0.7, 0.0)) - 0.5,
		vnoise(p * 2.7 + vec2(0.0, t * 0.55)) - 0.5);
	grad += chop * 0.16 * mix(1.0, 0.15, smoothstep(40.0, 500.0, dist0));
	grad *= mix(1.0, 0.58, smoothstep(50.0, 900.0, dist0));
#endif

	float gscale = 0.68;
	vec3 n_world = normalize(vec3(-grad.x * gscale, 1.0, -grad.y * gscale));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	// ---------------------------------------------------------- reflection
	vec3 refl = vec3(0.0);
	if (planar_mix > 0.001) {
		vec2 base_uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y);
		float dist_att = mix(1.0, 0.36, smoothstep(60.0, 1400.0, dist0));
		vec2 wave_dist = vec2(n_world.x * 0.065, n_world.z * 0.125) * dist_att;
		vec2 jit = (vec2(
			vnoise(vec2(p.x * 1.2, p.y * 0.55 + t * 0.95)),
			vnoise(vec2(p.x * 0.7 - t * 0.45, p.y * 1.45))) - 0.5) * 0.008 * dist_att;
		vec2 duv = base_uv + wave_dist + jit;
		float bx = 0.0025 * reflection_blur;
		float by = 0.0050 * reflection_blur;
		vec3 p0 = texture(reflection_tex, clamp(duv, vec2(0.002), vec2(0.998))).rgb;
		vec3 px0 = texture(reflection_tex, clamp(duv + vec2(-bx, 0.0), vec2(0.002), vec2(0.998))).rgb;
		vec3 px1 = texture(reflection_tex, clamp(duv + vec2(bx, 0.0), vec2(0.002), vec2(0.998))).rgb;
		vec3 py0 = texture(reflection_tex, clamp(duv + vec2(0.0, -by), vec2(0.002), vec2(0.998))).rgb;
		vec3 py1 = texture(reflection_tex, clamp(duv + vec2(0.0, by), vec2(0.002), vec2(0.998))).rgb;
		vec3 planar = (p0 * 1.4 + px0 + px1 + py0 + py1) / 5.4;
		refl = planar * planar_mix;
	} else {
		refl = fake_city_streaks(vec2(p.x, p.y), t);
	}
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = clamp(0.18 + 0.82 * pow(1.0 - ndv, 3.5), 0.18, 1.0);
	float crest_glint = smoothstep(0.03, 0.11, h) * 0.10 * rain_amount * shore_fade;

	vec3 deep = vec3(0.003, 0.008, 0.020);
	vec3 shallow = vec3(0.007, 0.016, 0.038);
	float shallowness = 1.0 - smoothstep(0.0, 34.0, shore);
	vec3 alb = mix(deep, shallow, shallowness * 0.70);
	// faint oil-slick/neon colour in the chop
	alb += vec3(0.010, 0.004, 0.018) * smoothstep(0.55, 1.0, h * 3.0 + 0.5) * shore_fade;

	ALBEDO = alb;
	METALLIC = 0.05;
	ROUGHNESS = mix(0.045, 0.16, shallowness) + 0.02 * rain_amount;
	SPECULAR = 0.65;
	EMISSION = refl * fres * reflection_strength * (0.95 + 0.20 * night) + vec3(0.08, 0.18, 0.42) * crest_glint;

	// shoreline foam / wet edge
	float foam_band = 1.0 - smoothstep(0.5, 5.5, shore);
	if (foam_band > 0.001) {
		float fn = fbm2(p * 3.4 + vec2(t * 0.7, -t * 0.4));
		float foam = foam_band * smoothstep(0.35, 0.72, fn + foam_band * 0.25) * foam_strength;
		foam *= 0.55 + 0.45 * sin(t * 1.7 + p.x * 0.8 + p.y * 0.6);
		ALBEDO = mix(ALBEDO, vec3(0.30, 0.36, 0.37), clamp(foam, 0.0, 0.85));
		ROUGHNESS = mix(ROUGHNESS, 0.55, clamp(foam, 0.0, 0.9));
		EMISSION += vec3(0.055, 0.075, 0.08) * foam * 0.55;
	}

	// a touch of surface sheen from the city above (not the sky colour)
	EMISSION += vec3(0.003, 0.006, 0.011) * (1.0 - shore_fade * 0.5);

	if (debug_mode > 4.5) {
		ALBEDO = vec3(0.0, 1.0, 0.0);
		EMISSION = vec3(0.0, 0.4, 0.0);
	} else if (debug_mode > 3.5) {
		ALBEDO = vec3(1.0, 0.0, 1.0);
		EMISSION = vec3(0.5, 0.0, 0.5);
	} else if (debug_mode > 0.5 && debug_mode < 1.5) {
		EMISSION = refl;
		ALBEDO = vec3(0.0);
	} else if (debug_mode > 1.5 && debug_mode < 2.5) {
		ALBEDO = vec3(shore / 64.0);
		EMISSION = vec3(0.0);
	} else if (debug_mode > 2.5) {
		ALBEDO = n_world * 0.5 + 0.5;
		EMISSION = vec3(0.0);
	}
}
