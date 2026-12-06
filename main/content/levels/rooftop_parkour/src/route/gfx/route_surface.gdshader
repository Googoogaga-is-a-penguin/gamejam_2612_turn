// ============================================================================
//  route_surface.gdshader — Physically-Based V4 Heavy-Industrial Surface Shader
//  STRICT ZERO EMISSION: relies 100% on real normal relief, roughness contrast
//  (wet puddles 0.04 vs damp concrete 0.38 vs rough weathered concrete 0.82 vs
//  brushed black-iron/steel 0.32-0.38 / metallic 0.80) and local/sky lighting.
//  Shared noise fields keep SPIR-V instruction count compact for fast compile.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform int style = 0;
uniform vec3 base_color : source_color = vec3(0.32, 0.32, 0.35);
uniform vec3 alt_color : source_color = vec3(0.14, 0.15, 0.17);
uniform vec3 dirt_color : source_color = vec3(0.035, 0.033, 0.036);
uniform vec3 rust_color : source_color = vec3(0.24, 0.095, 0.042);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.82;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.02;
uniform float noise_scale = 1.0;
uniform float grime : hint_range(0.0, 1.5) = 0.42;
uniform float streak : hint_range(0.0, 1.5) = 0.35;
uniform float bump_strength : hint_range(0.0, 3.0) = 1.15;
uniform float panel_size = 2.4;
uniform float rust : hint_range(0.0, 1.5) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.65;
uniform float seed = 0.0;

varying vec3 v_wp;
varying vec3 v_wn;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}


// SW_UNSHADED_READY
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 sw_storm_shade(vec3 p_alb, vec3 p_emis, vec3 p_wn, vec3 p_wpos, vec3 p_cam, float p_rough, float p_metal) {
	const vec3 L = vec3(-0.4226, 0.6691, -0.6113);
	const vec3 L_col = vec3(0.56, 0.68, 0.92);
	const vec3 sky_amb = vec3(0.085, 0.118, 0.235);
	const vec3 gnd_amb = vec3(0.032, 0.038, 0.072);
	const vec3 fog_c = vec3(0.030, 0.039, 0.082);
	vec3 vd = normalize(p_cam - p_wpos);
	float ndl = max(dot(p_wn, L), 0.0);
	vec3 amb = mix(gnd_amb, sky_amb, p_wn.y * 0.5 + 0.5);
	vec3 diff = p_alb * (1.0 - p_metal * 0.72) * (amb + L_col * (ndl * 0.85));
	vec3 H = normalize(L + vd);
	float ndh = max(dot(p_wn, H), 0.0);
	float s2 = ndh * ndh; float s4 = s2 * s2; float s8 = s4 * s4;
	float spec_i = mix(s8 * s8, s4, p_rough) * (1.0 - p_rough * 0.78);
	vec3 f0 = mix(vec3(0.045), p_alb, p_metal);
	vec3 col = diff + mix(L_col, f0 * 1.6, p_metal * 0.6) * (spec_i * 0.75) + p_emis;
	float dist_u = length(p_wpos - p_cam);
	float fog_f = clamp(1.0 - 1.0 / (1.0 + dist_u * 0.00022 + dist_u * dist_u * 0.00000008), 0.0, 0.92);
	return mix(col, fog_c, fog_f);
}
#endif

void fragment() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 n = normalize(v_wn);
	vec3 an = abs(n);
	vec3 mp = v_wp * R_WORLD_TO_M;
	vec2 p = (an.y > max(an.x, an.z)) ? mp.xz : ((an.x > an.z) ? vec2(mp.z, mp.y) : vec2(mp.x, mp.y));
	float ps = max(panel_size, 0.6);
	vec2 cell_p = floor(p / ps);
	vec2 fp = abs(fract(p / ps) - 0.5);
	float rnd = r_hash21(cell_p + seed * 4.3);
	float seam = step(0.482, max(fp.x, fp.y));
	float broad = r_noise2_raw(p * noise_scale * 0.45 + seed);
	vec3 col = base_color * COLOR.rgb * (0.86 + 0.24 * broad) * (0.93 + 0.14 * rnd);
	float rough = roughness_base;
	float metal = metallic_base;
	vec3 emis = vec3(0.0);
	if (style <= 1) {
		col = mix(col, dirt_color * 1.25, seam * 0.62 + grime * (1.0 - broad) * 0.25);
		float pud = smoothstep(0.56, 0.72, broad) * step(0.72, an.y) * wetness;
		col = mix(col, col * 0.40 + vec3(0.012, 0.016, 0.026), pud * 0.80);
		rough = mix(mix(0.82, 0.42, wetness * 0.45), 0.06, pud);
		metal = mix(metal, 0.14, pud);
		float om = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
		emis = vec3(0.035, 0.055, 0.105) * (om * om * pud);
	} else if (style == 2 || style == 3) {
		col = mix(col, dirt_color, seam * 0.55);
		float rm = clamp((broad - 0.48) * 2.2 * rust, 0.0, 1.0);
		col = mix(col, rust_color, rm * 0.62);
		rough = clamp(roughness_base - wetness * 0.10, 0.18, 0.86);
		float om = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
		emis = vec3(0.024, 0.036, 0.068) * (om * om * metal);
	} else if (style == 7) {
		vec2 bp = p / vec2(0.34, 0.105);
		float row = floor(bp.y);
		vec2 bf = abs(fract(vec2(bp.x + mod(row, 2.0) * 0.5, bp.y)) - 0.5);
		float mort = step(0.43, max(bf.x, bf.y));
		col = mix(mix(base_color * COLOR.rgb, alt_color, rnd * 0.45), dirt_color * 1.8, mort * 0.80);
		rough = mix(0.70, 0.92, mort);
	}
	ALBEDO = sw_storm_shade(max(col, vec3(0.0)) * (1.0 - seam * 0.22), emis, n, v_wp, CAMERA_POSITION_WORLD, clamp(rough, 0.05, 0.98), clamp(metal, 0.0, 0.95));
#else
	vec3 n = normalize(v_wn);
	vec3 an = abs(n);
	vec3 mp = v_wp * R_WORLD_TO_M;
	vec2 p;
	int axis = 0;
	if (an.y > max(an.x, an.z)) {
		p = mp.xz;
		axis = 0;
	} else if (an.x > an.z) {
		p = vec2(mp.z, mp.y);
		axis = 1;
	} else {
		p = vec2(mp.x, mp.y);
		axis = 2;
	}

	vec3 tint = base_color * COLOR.rgb;
	float dist_m = length(v_wp - CAMERA_POSITION_WORLD) * R_WORLD_TO_M;
	float far_fade = 1.0 - smoothstep(42.0, 165.0, dist_m);
	float px = max(length(fwidth(p)), 0.0003);
	float det_fine = 1.0 - smoothstep(0.005, 0.032, px);
	float det_med = 1.0 - smoothstep(0.012, 0.075, px);

	// Shared multi-scale procedural fields (sampled once, reused across all styles)
	float macro_p = r_noise2(p * 0.21 + vec2(3.7, 5.1) + seed);
	float broad = r_fbm2(p * noise_scale * 0.52 + seed, 2);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float fine = (det_med > 0.02) ? r_noise2_raw(p * noise_scale * 8.5 + seed * 1.9) : 0.5;
	float micro = 0.5;
	float streaks = r_noise2_raw(vec2(p.x * 2.4, p.y * 0.20) + seed * 2.0);
#else
	float fine = r_noise2(p * noise_scale * 8.5 + seed * 1.9);
	float micro = r_noise2(p * noise_scale * 32.0 + seed * 3.1);
	float streaks = r_noise2(vec2(p.x * 2.4, p.y * 0.20) + seed * 2.0) * 0.65
		+ r_noise2(vec2(p.x * 5.8, p.y * 0.45) + seed * 3.7) * 0.35;
#endif

	vec3 col = tint;
	float rough = roughness_base;
	float metal = metallic_base;
	float spec = 0.48;
	float height = 0.0;
	float ao = 1.0;

	if (style == 0) {
		// 0: Raw Formwork Concrete (seams + conical tie-rod holes + damp/puddle contrast)
		float ps = max(panel_size, 0.6);
		col *= 0.84 + 0.30 * broad + 0.10 * (fine - 0.5);
		float agg = (micro - 0.5) * det_fine;
		col += vec3(0.024) * agg;

		if (axis == 0) {
			float slab_rnd = r_hash21(floor(p / ps) + seed * 5.7);
			col *= 0.92 + 0.16 * slab_rnd;
			float joint = max(r_grid_line(p.x / ps, 0.012), r_grid_line(p.y / ps, 0.012));
			col = mix(col, dirt_color * 1.4, joint * 0.78);
			height -= joint * 0.026;
			ao -= joint * 0.36;
		} else {
			vec2 f_sz = vec2(ps, ps * 0.52);
			vec2 pf = fract(p / f_sz);
			float p_rnd = r_hash21(floor(p / f_sz) + seed * 9.1);
			col *= 0.90 + 0.18 * p_rnd;
			float seam = max(r_grid_line(p.x / f_sz.x, 0.012), r_grid_line(p.y / f_sz.y, 0.018));
			col = mix(col, alt_color * 0.85, seam * 0.68);
			height -= seam * 0.022;
			ao -= seam * 0.34;

			// 4 formwork tie-rod cones per panel
			vec2 tf = (abs(pf - 0.5) - vec2(0.30, 0.24)) * f_sz;
			float td = length(tf);
			float tie = (1.0 - smoothstep(0.016, 0.048, td)) * det_med;
			col = mix(col, dirt_color * 0.75, tie * 0.72);
			height -= tie * 0.036;
			ao -= tie * 0.42;
		}

		float g = clamp(grime * (0.58 * broad + 0.42 * fine), 0.0, 1.0);
		col = mix(col, dirt_color, g * 0.38);
		float st = streak * smoothstep(0.46, 0.88, streaks) * (1.0 - 0.55 * an.y);
		col = mix(col, dirt_color * 1.15, st * 0.36);

		float damp = clamp((st * 0.75 + smoothstep(0.50, 0.82, broad) * 0.48) * wetness, 0.0, 1.0);
		col *= mix(1.0, 0.68, damp * 0.55);
		rough = mix(0.82 + (broad - 0.5) * 0.12, 0.38, damp);
		height += (broad - 0.5) * 0.014 + (fine - 0.5) * 0.005 * det_med + agg * 0.003;

		float pud = smoothstep(0.58, 0.74, macro_p * 0.7 + broad * 0.3) * step(0.75, an.y) * wetness;
		col = mix(col, col * 0.38 + vec3(0.010, 0.014, 0.020), pud * 0.82);
		rough = mix(rough, 0.04, pud);
		metal = mix(metal, 0.12, pud);
		spec = mix(0.46, 0.92, pud);
		height = mix(height, sin((p.x + p.y) * 14.0 + TIME * 2.5) * 0.0014 * det_fine, pud * 0.92);

	} else if (style == 1) {
		// 1: Heavy Industrial Roof / Armored Deck Slab + Rain Puddles
		float ps = max(panel_size, 0.8);
		float slab_rnd = r_hash21(floor(p / ps) + seed * 4.3);
		col *= (0.82 + 0.30 * broad) * (0.93 + 0.14 * slab_rnd);
		float gravel = (micro - 0.5) * det_fine;
		col += vec3(0.030) * gravel;

		float seam = max(r_grid_line(p.x / (ps * 2.0), 0.010), r_grid_line(p.y / ps, 0.012));
		col = mix(col, alt_color * 0.75, seam * 0.65);
		height -= seam * 0.020;
		ao -= seam * 0.32;

		float damp_patch = smoothstep(0.36, 0.74, broad * 0.6 + macro_p * 0.4) * wetness;
		col = mix(col, dirt_color, clamp(grime * (0.55 * broad + 0.45 * fine), 0.0, 1.0) * 0.42);
		col *= mix(1.0, 0.66, damp_patch * 0.55);
		rough = mix(0.84 + (fine - 0.5) * 0.10, 0.38, damp_patch);
		height += (broad - 0.5) * 0.016 + (fine - 0.5) * 0.005 * det_med + gravel * 0.004;

		float pud = smoothstep(0.54, 0.70, macro_p * 0.68 + broad * 0.32) * an.y * wetness;
		vec2 rp = p * 2.2;
		float rt = fract(TIME * 1.25 + r_hash21(floor(rp) + seed) * 7.0);
		float rdist = length(fract(rp) - 0.5);
		float ripple = sin((rdist - rt * 0.42) * 42.0) * smoothstep(0.42, 0.0, abs(rdist - rt * 0.42)) * (1.0 - rt);
		col = mix(col, col * 0.36 + vec3(0.010, 0.014, 0.022), pud * 0.84);
		rough = mix(rough, 0.04, pud);
		metal = mix(metal, 0.14, pud);
		spec = mix(0.48, 0.94, pud);
		height = mix(height, ripple * 0.0032 * det_fine, pud * 0.94);

	} else if (style == 2 || style == 3) {
		// 2: Cast / Riveted Black Iron | 3: Brushed Structural Steel & Steam Pipe
		vec2 c_sz = vec2(max(panel_size, 0.35), max(panel_size, 0.35) * 0.76);
		vec2 cell;
		vec2 f;
		float rnd;
		float seam = r_panels(p, c_sz, 0.5, seed, cell, f, rnd);
		float rivets = r_panel_rivets(f, c_sz, vec2(6.0, 5.0), px);
		col = tint * (0.88 + 0.22 * rnd) * (0.90 + 0.16 * fine);

		if (style == 3) {
			float brush = r_noise2(vec2(p.x * 2.2, p.y * 36.0) + seed);
			col *= 0.86 + 0.26 * brush;
			col = mix(col, col * 0.52, seam * 0.60);
			col = mix(col, col * 1.22, rivets * 0.35);
			rough = clamp(roughness_base + (brush - 0.5) * 0.12 - wetness * 0.08, 0.16, 0.62);
			metal = clamp(metallic_base + rivets * 0.08, 0.0, 0.95);
			spec = 0.78;
			height += (brush - 0.5) * 0.005 * det_med - seam * 0.018 + rivets * 0.014;
			ao -= seam * 0.38;
		} else {
			col *= 0.90 + 0.18 * micro * det_med;
			col = mix(col, alt_color * 1.35, smoothstep(0.60, 0.84, broad) * 0.24);
			col = mix(col, dirt_color, seam * 0.65);
			col = mix(col, col * 1.28, rivets * 0.42);
			rough = clamp(roughness_base + (rnd - 0.5) * 0.10 + (fine - 0.5) * 0.08, 0.20, 0.88);
			metal = clamp(mix(metallic_base, 0.82, rivets * 0.5), 0.0, 0.92);
			spec = 0.68;
			height += (fine - 0.5) * 0.005 - seam * 0.020 + rivets * 0.016;
			ao -= seam * 0.42;
		}

		float rust_mask = clamp((smoothstep(0.52, 0.84, broad) * smoothstep(0.32, 0.90, streaks) + seam * 0.22) * rust, 0.0, 1.0);
		col = mix(col, rust_color, rust_mask * 0.68);
		rough = mix(rough, 0.86, rust_mask * 0.72);
		metal = mix(metal, 0.14, rust_mask * 0.75);
		float wet_film = wetness * (0.45 + 0.55 * smoothstep(0.45, 0.88, streaks));
		col *= mix(1.0, 0.82, wet_film * 0.5);
		rough = mix(rough, 0.20, wet_film * 0.42);

	} else if (style == 4) {
		// 4: Industrial Interior Tile
		vec2 cell;
		vec2 f;
		float rnd;
		float tile = r_panels(p, vec2(max(panel_size, 0.1), max(panel_size, 0.1)), 0.0, seed, cell, f, rnd);
		col = tint * (0.90 + 0.16 * rnd) * (0.94 + 0.10 * fine);
		col = mix(col, alt_color, tile * 0.78);
		height -= tile * 0.008;
		ao -= tile * 0.28;
		rough = clamp(roughness_base + (rnd - 0.5) * 0.10, 0.18, 0.92);

	} else if (style == 5) {
		// 5: Industrial Traffic / Guidance Paint (Zero Emission)
		float wear = smoothstep(0.62, 0.88, broad * 0.6 + fine * 0.4);
		float grit = (micro - 0.5) * det_fine;
		col = mix(tint, tint * 0.68 + dirt_color * 0.5, wear * 0.26) + vec3(0.022) * grit;
		float wet_sheen = wetness * smoothstep(0.45, 0.78, macro_p) * an.y;
		rough = clamp(mix(roughness_base + wear * 0.16, 0.26, wet_sheen * 0.65), 0.20, 0.92);
		spec = mix(0.48, 0.72, wet_sheen);
		height = (1.0 - wear * 0.5) * 0.003 + grit * 0.0015;

	} else if (style == 7) {
		// 7: Dark Kiln-Fired Refractory Furnace Brick + Mortar Relief
		vec2 bid;
		float brnd;
		float mortar = r_brick(p, vec2(0.34, 0.105), seed, bid, brnd);
		vec3 brick_col = mix(tint, alt_color, smoothstep(0.25, 0.85, brnd) * 0.55) * (0.84 + 0.30 * fine);
		col = mix(brick_col, dirt_color * 1.85 + vec3(0.035, 0.032, 0.030), mortar * 0.85);
		col = mix(col, dirt_color, clamp(grime * (0.55 * broad + 0.45 * streaks), 0.0, 1.0) * 0.45);
		float damp = wetness * smoothstep(0.44, 0.88, streaks) * (1.0 - mortar);
		rough = mix(mix(0.74 - brnd * 0.16, 0.94, mortar), 0.34, damp * 0.65);
		metal = mix(0.06, 0.0, mortar);
		spec = 0.52;
		height = (1.0 - mortar) * 0.022 + (fine - 0.5) * 0.006 * det_med;
		ao -= mortar * 0.42;

	} else {
		// 6: Vulcanized Industrial Rubber
		col = tint * (0.84 + 0.24 * broad) + vec3(0.016) * (micro - 0.5) * det_fine;
		float oil = smoothstep(0.58, 0.86, macro_p) * wetness;
		col = mix(col, alt_color, oil * 0.35);
		rough = clamp(mix(roughness_base + (fine - 0.5) * 0.10, 0.34, oil * 0.65), 0.28, 0.98);
		spec = 0.42;
		height += (micro - 0.5) * 0.003 * det_fine;
	}

	ALBEDO = max(col, vec3(0.0));
	float roof_detail = 1.0 - smoothstep(0.020, 0.16, px);
	bool rooftop_floor = axis == 0 && n.y > 0.5 && style == 1;
	float rough_floor = rooftop_floor ? mix(0.26, 0.13, roof_detail) : 0.035;
	ROUGHNESS = clamp(rough, rough_floor, 0.98);
	METALLIC = clamp(metal, 0.0, 0.95);
	SPECULAR = spec;
	AO = clamp(ao, 0.45, 1.0);
	AO_LIGHT_AFFECT = 0.55;

	// Filter the finished bump normal at oblique and distant rooftop pixels.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	if (dist_m < 18.0) {
		NORMAL = r_bump(NORMAL, VERTEX, height, bump_strength * 0.75);
	}
#else
	vec3 bumped = r_bump(NORMAL, VERTEX, height, bump_strength * mix(0.45, 1.0, far_fade));
	NORMAL = normalize(mix(NORMAL, bumped, rooftop_floor ? roof_detail : 1.0));
#endif
#endif
}
