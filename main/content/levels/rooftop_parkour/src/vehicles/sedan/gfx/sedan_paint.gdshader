shader_type spatial;
// Sedan body paint: procedural clear-coat over metallic base, hand-cut panel
// seams, stone-chip primer wear, rain film and road grime.  The generated
// tangent-space normal map tiles across the body; panel geometry is keyed off
// car-local metres so the seams do not swim on the curved hull.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 paint_color : source_color = vec3(0.055, 0.105, 0.135);
uniform vec3 paint_deep : source_color = vec3(0.012, 0.022, 0.032);
uniform vec3 accent_color : source_color = vec3(0.30, 0.62, 0.70);
uniform vec3 primer_color : source_color = vec3(0.36, 0.38, 0.40);
uniform vec3 grime_color : source_color = vec3(0.020, 0.022, 0.026);
uniform float metallic_base : hint_range(0.0, 1.0) = 0.78;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.28;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.85;
uniform float wetness : hint_range(0.0, 1.0) = 0.70;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.85;
uniform float seam_strength : hint_range(0.0, 1.0) = 0.85;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;
varying vec3 ln;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.07 + vec2(5.3, 7.1);
		a *= 0.5;
	}
	return v;
}

float line_mask(float v, float c, float w) {
	return 1.0 - smoothstep(w * 0.25, w, abs(v - c));
}

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
}

void fragment() {
	// --- hand-cut panels, all measured in car-local metres ------------------
	float w = 0.011;
	float side = smoothstep(0.52, 0.86, abs(lp.x));
	float seam = 0.0;
	seam = max(seam, line_mask(lp.y, -0.74, w));                                   // beltline
	seam = max(seam, line_mask(lp.z, -2.06, w) * smoothstep(-0.92, -0.35, lp.y));  // hood
	seam = max(seam, line_mask(lp.z, 1.96, w) * smoothstep(-0.85, -0.30, lp.y));   // rear deck
	seam = max(seam, line_mask(lp.z, -0.55, w) * side * smoothstep(-1.38, -1.05, lp.y));
	seam = max(seam, line_mask(lp.z, 1.10, w) * side * smoothstep(-1.38, -1.05, lp.y));
	seam = max(seam, line_mask(lp.y, -1.34, 0.02) * side);                         // rocker cut
	seam = clamp(seam * seam_strength, 0.0, 1.0);

	// --- paint film ---------------------------------------------------------
	vec3 detail = texture(detail_tex, UV * 2.3).rgb;
	vec3 detail2 = texture(detail_tex, UV * 4.0 + vec2(0.31, 0.17)).rgb;
	float flake = detail2.r;
	float tone = (detail.r - 0.5) * 0.13 + (flake - 0.5) * 0.020;

	// body-to-rocker gradient + soft accent bloom on the shoulder
	float shoulder = smoothstep(-1.30, -0.25, lp.y);
	vec3 col = mix(paint_deep, paint_color, shoulder * 0.9 + 0.1);
	col = mix(col, accent_color, 0.10 * smoothstep(0.55, 0.95, shoulder) * (0.6 + 0.4 * detail.g));
	col *= 1.0 + tone;

	// stone chips / edge primer wear (mostly on seams and lower rocker)
	float chip = smoothstep(0.78, 0.93, vnoise(lp.zy * 18.0 + lp.xy * 7.0));
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	float wear = clamp(seam * 0.75 + chip * 0.30 * (0.4 + 0.6 * side) + edge * 0.20, 0.0, 1.0);
	col = mix(col, primer_color * (0.55 + 0.45 * detail.r), wear * 0.55);

	// --- rain film & road grime --------------------------------------------
	float streak = fbm(vec2(lp.z * 3.6, lp.y * 0.55));
	float grime_n = fbm(lp.zx * 1.4 + lp.zy * 0.9);
	float bottom = smoothstep(-1.05, -1.48, lp.y);
	float grime = clamp((grime_n * 0.55 + smoothstep(0.55, 0.92, streak) * 0.30 + bottom * 0.55), 0.0, 1.0);
	grime *= (1.0 - wetness * 0.35);
	col = mix(col, grime_color, grime * 0.45);
	col *= 1.0 - seam * 0.52;

	// wet sheen pools in the noise valleys
	float wet = wetness * smoothstep(0.22, 0.80, fbm(vec2(lp.z * 2.1, lp.y * 1.4) + 3.7));
	float rough = mix(roughness_base, roughness_base + 0.24, grime) + seam * 0.16;
	rough = mix(rough, 0.075, wet * 0.75);

	// --- normal: genuine tangent-space normal map + micro clearcoat ripple --
	vec3 nm = texture(normal_tex, UV * vec2(1.25, 0.95)).rgb * 2.0 - 1.0;
	nm.xy *= mix(1.0, 0.55, seam);
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.45, wet);

	ALBEDO = col;
	METALLIC = clamp(metallic_base * (1.0 - grime * 0.45) + flake * 0.10, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.03, 0.95);
	SPECULAR = 0.55;
	CLEARCOAT = clearcoat_amount * (1.0 - grime * 0.65);
	CLEARCOAT_ROUGHNESS = mix(0.045, 0.16, grime) * mix(1.0, 0.55, wet);
}
