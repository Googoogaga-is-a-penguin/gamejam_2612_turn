// River water: dark moving water, procedural wind waves + rain rings, shore foam,
// and a planar-reflection composite with long neon streaks from the upper city.
//
// Reflection: river.gd mirrors the gameplay camera under the water plane into a
// low-resolution SubViewport. The reflected render is sampled with the water
// fragment's screen UV (standard planar mapping) and distorted by the wave normal.
// A procedural skyline term underneath keeps the surface from ever going black.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back, blend_mix, depth_draw_never;

uniform sampler2D reflection_tex : source_color, filter_linear, repeat_disable;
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
	h += 0.040 * sin(dot(p, vec2(0.62, 0.28)) * 1.55 + t * 0.85);
	h += 0.026 * sin(dot(p, vec2(-0.34, 0.71)) * 2.6 + t * 1.22);
	h += 0.014 * sin(dot(p, vec2(0.88, -0.41)) * 4.7 + t * 1.9);
	h += 0.008 * sin(dot(p, vec2(-0.72, -0.63)) * 8.3 + t * 2.6);
	float n = fbm2(p * 0.42 + vec2(t * flow_speed * 0.11, t * 0.028));
	h += (n - 0.5) * 0.075;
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
	if (h < 0.22) return vec3(0.15, 0.80, 1.00);
	if (h < 0.44) return vec3(1.00, 0.20, 0.55);
	if (h < 0.64) return vec3(1.00, 0.55, 0.18);
	if (h < 0.82) return vec3(0.35, 1.00, 0.65);
	return vec3(0.82, 0.88, 1.00);
}

// Vertical neon bands anchored at the far bank and stretching toward the viewer.
// Works with or without the planar reflection: it is the guaranteed readable
// "upper-city lights on the water" layer.
vec3 fake_city_streaks(vec2 p, float t) {
	const float far_z = 3000.0;
	float reach = clamp((far_z - p.y) / 1080.0, 0.0, 1.0);
	// only the far half of the river carries strong bands; the near water stays dark
	float zone = smoothstep(0.0, 0.02, reach) * pow(1.0 - reach, 0.95);
	vec3 acc = vec3(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float spacing = layer == 0 ? 74.0 : 188.0;
		float cell = floor((p.x + 260.0) / spacing);
		float cx = (cell + 0.5) * spacing - 260.0;
		float h = h12(vec2(cell, float(layer) * 7.1));
		float h2 = h12(vec2(cell * 1.7 + 3.0, float(layer) + 2.0));
		if (h < 0.22) continue;
		// irregular spacing + a slow meander so the bands never form a ruler grid
		cx += (h2 - 0.5) * spacing * 0.42;
		float sway = sin(p.y * 0.06 + TIME * (0.55 + h2 * 0.8) + cell * 1.73)
			* (0.6 + 2.2 * reach);
		sway += sin(p.y * 0.31 + TIME * 1.7 + cell * 2.7) * (0.2 + 0.9 * reach);
		sway += sin(p.x * 0.008 + p.y * 0.018 + cell) * 3.0;
		float dx = p.x - cx - sway;
		float width = (0.5 + 1.35 * reach) * (layer == 0 ? 1.0 : 1.55);
		float core = exp(-dx * dx / (width * width));
		core += 0.28 * exp(-dx * dx / (width * width * 0.18));
		// shatter into broken glints; more gaps near the viewer
		float shatter = vnoise(vec2(p.x * 0.55, p.y * 0.16 + TIME * 0.75))
			+ 0.30 * sin(p.y * 0.42 - TIME * 1.9 + cell);
		shatter = smoothstep(0.36, 0.78, shatter);
		float streak = core * (0.22 + 0.78 * h2) * shatter
			* (1.0 - reach * 0.72);
		acc += neon_palette(h) * streak * (layer == 0 ? 1.0 : 0.42);
	}
	// small warm haze right at the far quay
	float bank_glow = exp(-max(far_z - p.y, 0.0) / 28.0);
	acc += vec3(1.0, 0.5, 0.24) * bank_glow * 0.06;
	acc *= 0.75 + 0.35 * vnoise(p * vec2(0.9, 0.5) + vec2(TIME * 0.7, 0.0));
	return acc * zone * 1.30;
}

void fragment() {
	vec2 p = wpos.xz * metres_per_unit;  // metres
	float t = TIME;
	float shore = texture(shore_tex, (p + vec2(2000.0, -2000.0)) / vec2(4000.0, 1000.0)).r * 64.0;
	float shore_fade = smoothstep(0.0, 14.0, shore);

	float h = wave_height(p, t) * (0.35 + 0.65 * shore_fade);
	vec2 grad = vec2(0.0);
	float e = 0.22;
	float hx = wave_height(p + vec2(e, 0.0), t) * (0.35 + 0.65 * shore_fade);
	float hz = wave_height(p + vec2(0.0, e), t) * (0.35 + 0.65 * shore_fade);
	grad = vec2(hx - h, hz - h) / e;
	rain_rings(p + vec2(t * 0.15, 0.0), t, h, grad);
	grad *= (0.35 + 0.65 * shore_fade);

	float dist0 = length(wpos - INV_VIEW_MATRIX[3].xyz) * metres_per_unit;

	// micro chop, two frequencies, faded with distance so the far field is not salt-and-pepper
	vec2 chop = vec2(
		vnoise(p * 2.7 + vec2(t * 0.7, 0.0)) - 0.5,
		vnoise(p * 2.7 + vec2(0.0, t * 0.55)) - 0.5);
	grad += chop * 0.16 * mix(1.0, 0.15, smoothstep(40.0, 500.0, dist0));
	grad *= mix(1.0, 0.58, smoothstep(50.0, 900.0, dist0));

	float gscale = 0.55;
	vec3 n_world = normalize(vec3(-grad.x * gscale, 1.0, -grad.y * gscale));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	// ---------------------------------------------------------- reflection
	float dist = dist0;
	vec2 suv = SCREEN_UV;
	vec3 n_low = normalize(mix(n_world, vec3(0.0, 1.0, 0.0), 0.52));
	float wob = 0.7 + 0.6 * vnoise(vec2(p.x * 0.11, p.y * 0.07 + TIME * 0.35));
	vec2 distort = vec2(n_low.x, n_low.z) * 0.085 * wob;
	// fine, incoherent jitter: breaks the reflected window grid into wet glints
	vec2 jit = vec2(
		vnoise(vec2(p.x * 1.35, p.y * 0.55 + TIME * 0.9)),
		vnoise(vec2(p.x * 0.75 - TIME * 0.4, p.y * 1.55))) - 0.5;
	distort += jit * 0.030;
	vec3 refl = fake_city_streaks(vec2(p.x, p.y), t);
	// optional planar reflection (low-res mirrored camera). A wide cross blur
	// destroys the regular window grid of the city facade and leaves coloured
	// light smears; the fake streaks above carry the long vertical bands.
	if (planar_mix > 0.001) {
		vec3 planar = vec3(0.0);
		float pw = 0.0;
		for (int i = 0; i < 3; i++) {
			for (int j = 0; j < 3; j++) {
				float fx = float(i) - 1.0;
				float fy = float(j) - 1.0;
				float w = (i == 1 ? 1.0 : 0.62) * (j == 1 ? 1.0 : 0.72);
				vec2 uv = suv + distort
					+ vec2(fx * 0.0085 * reflection_blur, fy * 0.010 * reflection_blur + 0.006 * abs(fx));
				planar += texture(reflection_tex, clamp(uv, vec2(0.001), vec2(0.999))).rgb * w;
				pw += w;
			}
		}
		planar /= max(pw, 0.0001);
		refl += planar * planar_mix;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	refl *= reflection_strength * (0.85 + 0.30 * fres);
	float mirror = clamp(0.62 + 0.35 * fres, 0.0, 1.0);
	// semi-transparent surface: the mirrored light mass below shows through and
	// reads as the city's reflection; the surface still supplies waves/rain/foam.
	float alpha = clamp(0.46 + 0.20 * fres, 0.44, 0.64);

	vec3 deep = vec3(0.0035, 0.0080, 0.0125);
	vec3 shallow = vec3(0.010, 0.024, 0.028);
	float shallowness = 1.0 - smoothstep(0.0, 34.0, shore);
	vec3 alb = mix(deep, shallow, shallowness * 0.75);
	// faint oil-slick/neon colour in the chop
	alb += vec3(0.020, 0.006, 0.030) * smoothstep(0.55, 1.0, h * 3.0 + 0.5) * shore_fade;

	ALBEDO = alb;
	ALPHA = alpha;
	METALLIC = 0.0;
	ROUGHNESS = mix(0.075, 0.22, shallowness) + 0.04 * rain_amount;
	SPECULAR = 0.0;
	EMISSION = refl * mirror * (0.80 + 0.35 * night);

	// shoreline foam / wet edge
	float foam_band = 1.0 - smoothstep(0.5, 5.5, shore);
	float fn = fbm2(p * 3.4 + vec2(t * 0.7, -t * 0.4));
	float foam = foam_band * smoothstep(0.35, 0.72, fn + foam_band * 0.25) * foam_strength;
	foam *= 0.55 + 0.45 * sin(t * 1.7 + p.x * 0.8 + p.y * 0.6);
	ALBEDO = mix(ALBEDO, vec3(0.30, 0.36, 0.37), clamp(foam, 0.0, 0.85));
	ROUGHNESS = mix(ROUGHNESS, 0.55, clamp(foam, 0.0, 0.9));
	EMISSION += vec3(0.055, 0.075, 0.08) * foam * 0.55;

	// a touch of surface sheen from the city above (not the sky colour)
	EMISSION += vec3(0.003, 0.006, 0.011) * (1.0 - shore_fade * 0.5);

	if (debug_mode > 4.5) {
		ALPHA = 1.0;
		ALBEDO = vec3(0.0, 1.0, 0.0);
		EMISSION = vec3(0.0, 0.4, 0.0);
		ALPHA = 1.0;
	} else if (debug_mode > 3.5) {
		ALPHA = 1.0;
		ALBEDO = vec3(1.0, 0.0, 1.0);
		EMISSION = vec3(0.5, 0.0, 0.5);
	} else if (debug_mode > 0.5 && debug_mode < 1.5) {
		ALPHA = 1.0;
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
