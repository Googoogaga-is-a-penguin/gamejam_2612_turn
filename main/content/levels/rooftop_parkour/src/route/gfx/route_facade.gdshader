// ============================================================================
//  route_facade.gdshader — Physically-Based V4 Heavy-Industrial Building Facade
//  Zero fake wall/spandrel/mullion emission! Only recessed interior lit rooms
//  and furnace boiler louvers emit light; concrete, refractory brick, and
//  cast-iron frames rely 100% on real PBR roughness, normal relief, and lights.
//
//  facade_mode:
//    0 = Brutalist Poured-Concrete & Cast-Iron Industrial Facade (A base/tower)
//    1 = Dark Refractory Brick & Steel-Lintel Foundry/Tenement Facade (C building)
//    2 = Heavy Armored Citadel & Geothermal Boiler Tower Facade (B 320m tower)
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform int facade_mode = 0;
uniform vec3 frame_color : source_color = vec3(0.14, 0.15, 0.17);
uniform vec3 spandrel_color : source_color = vec3(0.26, 0.26, 0.29);
uniform vec3 brick_color : source_color = vec3(0.28, 0.14, 0.12);
uniform vec3 glass_color : source_color = vec3(0.018, 0.028, 0.042);
uniform vec3 warm_color : source_color = vec3(1.0, 0.56, 0.20);
uniform vec3 cool_color : source_color = vec3(0.46, 0.80, 0.98);
uniform vec3 teal_color : source_color = vec3(1.0, 0.24, 0.18);
uniform float floor_h = 3.6;
uniform float bay_w = 2.8;
uniform float lit_ratio = 0.26;
uniform float window_glow = 1.85;
uniform float wetness = 0.82;
uniform float seed = 0.0;
uniform float relief = 1.25;

varying vec3 v_wp;
varying vec3 v_wn;
varying vec4 v_col;

float interval_coverage(float pos, float lo, float hi, float footprint) {
	float half_pixel = max(0.5 * footprint, 0.0005);
	float overlap = min(pos + half_pixel, hi) - max(pos - half_pixel, lo);
	return clamp(overlap / (2.0 * half_pixel), 0.0, 1.0);
}

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_col = COLOR;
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
	vec3 mp = v_wp * R_WORLD_TO_M;
	float u = (abs(n.x) > abs(n.z)) ? mp.z : mp.x;
	float v = mp.y;
	vec2 grid = vec2(u / max(bay_w, 0.5), v / max(floor_h, 0.5));
	vec2 cell = floor(grid);
	vec2 f = fract(grid);
	float rnd = r_hash21(cell + seed * 13.7);
	float rnd2 = r_hash21(cell + seed * 7.1 + 31.3);
	float wm = (facade_mode == 2) ? 0.18 : 0.14;
	float wx = step(wm + 0.015, f.x) * step(f.x, 1.0 - wm - 0.015);
	float wy = step(0.275, f.y) * step(f.y, 0.85);
	float win = wx * wy;
	float iron_trim = step(0.21, f.y) * step(f.y, 0.275) * wx + step(0.85, f.y) * step(f.y, 0.91) * wx;
	vec3 wall_base = (facade_mode == 1) ? brick_color : spandrel_color;
	vec3 wall_col = wall_base * v_col.rgb * (0.86 + 0.22 * r_noise2_raw(vec2(u, v) * 0.38 + seed));
	wall_col = mix(wall_col, frame_color, clamp(iron_trim, 0.0, 1.0) * 0.85);
	vec3 col = wall_col;
	float rough = mix(0.80, 0.38, clamp(iron_trim, 0.0, 1.0));
	float metal = mix(0.04, 0.75, clamp(iron_trim, 0.0, 1.0));
	vec3 em = vec3(0.0);
	if (win > 0.5) {
		vec2 wuv = (f - vec2(wm, 0.275)) / vec2(max(1.0 - 2.0 * wm, 0.1), 0.575);
		float bars = step(abs(wuv.x - 0.5), 0.022) + step(abs(wuv.y - 0.66), 0.020);
		bool boiler = (facade_mode == 2) && (mod(cell.y + 2.0, 5.0) < 1.0);
		float bar_m = clamp(bars, 0.0, 1.0);
		col = mix(glass_color, frame_color * 0.75, bar_m);
		rough = mix(0.10, 0.42, bar_m);
		metal = mix(0.55, 0.78, bar_m);
		if (boiler) {
			float slats = step(0.45, fract(wuv.y * 10.0));
			em = mix(warm_color, teal_color, 0.25) * step(rnd, lit_ratio * 1.45) * (1.0 - slats) * window_glow * 0.85;
		} else {
			float grp = r_hash21(vec2(floor(cell.x * 0.5), cell.y) + seed * 19.0);
			float is_lit = step(rnd, lit_ratio * (0.75 + 0.55 * step(grp, 0.55)));
			if (is_lit > 0.5) {
				vec3 wc = mix(warm_color, cool_color, step(0.68, r_hash21(cell * 3.1 + seed)));
				float grad = (0.36 + 0.64 * wuv.y) * (0.55 + 0.50 * rnd2) * (1.0 - bar_m * 0.85);
				em = wc * grad * window_glow;
			}
		}
	}
	ALBEDO = sw_storm_shade(max(col, vec3(0.0)), max(em, vec3(0.0)), n, v_wp, CAMERA_POSITION_WORLD, rough, metal);
#else
	vec3 n = normalize(v_wn);
	vec3 mp = v_wp * R_WORLD_TO_M;
	vec3 up_ref = vec3(0.0, 1.0, 0.0);
	vec3 T = cross(up_ref, n);
	if (length(T) < 0.05) {
		T = vec3(1.0, 0.0, 0.0);
	} else {
		T = normalize(T);
	}
	vec3 B = normalize(cross(n, T));

	float u = (abs(n.x) > abs(n.z)) ? mp.z : mp.x;
	float v = mp.y;
	vec2 arch_uv = vec2(u, v);

	vec2 grid = vec2(u / max(bay_w, 0.5), v / max(floor_h, 0.5));
	vec2 cell = floor(grid);
	vec2 f = fract(grid);
	float rnd = r_hash21(cell + seed * 13.7);
	float rnd2 = r_hash21(cell + seed * 7.1 + 31.3);
	vec2 pixel = fwidth(grid);
	float px = max(pixel.x, pixel.y);
	float lod = smoothstep(0.18, 0.65, px);
	float det = 1.0 - lod;

	// Deep industrial recessed window aperture (narrower armored slits on mode 2)
	float w_margin = (facade_mode == 2) ? 0.18 : 0.14;
	float wx = interval_coverage(f.x, w_margin + 0.0175, 1.0 - w_margin - 0.0175, pixel.x);
	float wy = interval_coverage(f.y, 0.2775, 0.8475, pixel.y);
	float win = wx * wy;
	float spandrel = 1.0 - smoothstep(0.22, 0.255, f.y);
	float sill = smoothstep(0.21, 0.255, f.y) * (1.0 - smoothstep(0.255, 0.28, f.y))
		* smoothstep(w_margin - 0.03, w_margin, f.x) * (1.0 - smoothstep(1.0 - w_margin, 1.0 - w_margin + 0.03, f.x));
	float lintel = smoothstep(0.855, 0.875, f.y) * (1.0 - smoothstep(0.91, 0.93, f.y)) * wx;

	// Base masonry / concrete / cast-iron wall surface
	float broad = r_fbm2(arch_uv * 0.38 + seed, 3);
	float fine = r_noise2(arch_uv * 8.5 + seed * 2.1);
	float streaks = r_streaks(arch_uv, 2.1, seed * 3.1);

	vec3 wall_col = spandrel_color * v_col.rgb * (0.84 + 0.28 * broad);
	float wall_rough = 0.82;
	float wall_metal = 0.04;
	float wall_h = (broad - 0.5) * 0.014;
	float wall_ao = 1.0;

	if (facade_mode == 1) {
		// Refractory brick masonry + concrete floor spandrel bands
		vec2 bid;
		float brnd;
		float mortar = r_brick(arch_uv, vec2(0.34, 0.105), seed, bid, brnd);
		vec3 bcol = brick_color * v_col.rgb * (0.82 + 0.34 * brnd) * (0.90 + 0.18 * fine);
		bcol = mix(bcol, vec3(0.08, 0.075, 0.075), mortar * 0.82);
		float conc_band = 1.0 - smoothstep(0.11, 0.14, f.y);
		wall_col = mix(bcol, wall_col * 0.95, conc_band);
		wall_rough = mix(mix(0.76, 0.94, mortar), 0.82, conc_band);
		wall_h += mix((1.0 - mortar) * 0.018, -0.008, conc_band) * det;
		wall_ao -= mortar * 0.32 * (1.0 - conc_band);
	} else {
		// Brutalist formwork concrete panels + recessed refractory-brick spandrel inset
		vec2 p_uv = fract(arch_uv / vec2(2.4, 1.2));
		float f_seam = max(r_grid_line(arch_uv.x / 2.4, 0.014), r_grid_line(arch_uv.y / 1.2, 0.020));
		wall_col *= 0.92 + 0.14 * r_hash21(floor(arch_uv / vec2(2.4, 1.2)) + seed);
		wall_col = mix(wall_col, wall_col * 0.58, f_seam * 0.65);
		wall_h -= f_seam * 0.020 * det;
		wall_ao -= f_seam * 0.30;

		// Tie-rod holes in concrete pilasters
		float td = length((abs(p_uv - 0.5) - vec2(0.28, 0.22)) * vec2(2.4, 1.2));
		float tie = (1.0 - smoothstep(0.018, 0.046, td)) * det;
		wall_col *= 1.0 - tie * 0.42;
		wall_h -= tie * 0.024;

		// Dark refractory brick inset in the spandrel zone
		float brick_zone = smoothstep(0.04, 0.06, f.y) * (1.0 - smoothstep(0.18, 0.20, f.y))
			* smoothstep(0.10, 0.13, f.x) * (1.0 - smoothstep(0.87, 0.90, f.x));
		if (brick_zone > 0.01) {
			vec2 bid;
			float brnd;
			float mortar = r_brick(arch_uv, vec2(0.34, 0.105), seed + 4.0, bid, brnd);
			vec3 bcol = brick_color * v_col.rgb * (0.80 + 0.35 * brnd);
			bcol = mix(bcol, vec3(0.06, 0.055, 0.058), mortar * 0.80);
			wall_col = mix(wall_col, bcol, brick_zone * 0.88);
			wall_h += (brick_zone * (-0.016 + (1.0 - mortar) * 0.012)) * det;
		}
	}

	// Cast-iron sill, lintel & window frame trim
	vec3 iron_col = frame_color * (0.88 + 0.22 * fine);
	float iron_trim = clamp(sill + lintel, 0.0, 1.0);
	wall_col = mix(wall_col, iron_col, iron_trim * 0.88);
	wall_rough = mix(wall_rough, 0.38, iron_trim);
	wall_metal = mix(wall_metal, 0.78, iron_trim);
	wall_h += (sill * 0.042 + lintel * 0.028) * relief * det;

	// Weathering: soot below sills & damp rainwater streaks
	float drip = smoothstep(0.24, 0.0, f.y) * wx * 0.38;
	float wet_streak = clamp(smoothstep(0.44, 0.90, streaks) * wetness, 0.0, 1.0);
	wall_col = mix(wall_col, vec3(0.032, 0.032, 0.038), clamp(drip * det + wet_streak * 0.32, 0.0, 0.58));
	wall_rough = mix(wall_rough, 0.34, wet_streak * 0.58);

	// Recessed window glazing + industrial casement mullions + 3D interior room parallax!
	vec3 col = wall_col;
	float rough = wall_rough;
	float metal = wall_metal;
	float h = wall_h;
	float ao = wall_ao;
	vec3 em = vec3(0.0);

	if (win > 0.01) {
		vec2 pane_size = vec2(1.0 - 2.0 * w_margin, 0.58);
		vec2 pane_pixel = pixel / pane_size;
		vec2 wuv = clamp((f - vec2(w_margin, 0.27)) / pane_size, 0.0, 1.0);
		float casement_v = interval_coverage(wuv.x, 0.484, 0.516, pane_pixel.x);
		float casement_h = interval_coverage(wuv.y, 0.646, 0.674, pane_pixel.y);
		// Heavy industrial louver slats on mechanical floors (every 5th floor on mode 2)
		bool is_boiler_floor = (facade_mode == 2) && (mod(cell.y + 2.0, 5.0) < 1.0);
		float slat_pixel = pane_pixel.y * 11.0;
		float slats = is_boiler_floor
			? mix(step(0.45, fract(wuv.y * 11.0)), 0.55, smoothstep(0.1, 0.7, slat_pixel))
			: 0.0;
		float sec_bars = (!is_boiler_floor && rnd2 > 0.58)
			? interval_coverage(fract(wuv.x * 4.0), 0.489, 0.511, pane_pixel.x * 4.0) * 0.75
			: 0.0;
		float bar_mask = clamp(casement_v + casement_h + sec_bars + slats, 0.0, 1.0) * det;

		vec3 pane_col = glass_color * (0.80 + 0.40 * fine);
		pane_col = mix(pane_col, iron_col * 0.75, bar_mask);
		float pane_rough = mix(0.09, 0.42, bar_mask);
		float pane_metal = mix(0.58, 0.80, bar_mask);

		// Clustered lit rooms: warm tungsten/furnace vs cold cyan telemetry monitors
		float grp = r_hash21(vec2(floor(cell.x * 0.5), cell.y) + seed * 19.0);
		float is_lit = step(rnd, lit_ratio * (0.75 + 0.55 * step(grp, 0.55)));
		if (is_boiler_floor) {
			// Recessed glowing furnace exhaust louver!
			float boiler_lit = step(rnd, lit_ratio * 1.45);
			vec3 f_glow = mix(warm_color, teal_color, 0.25) * (0.75 + 0.25 * sin(TIME * 2.2 + rnd * 12.0));
			em = f_glow * boiler_lit * (1.0 - slats) * window_glow * 0.92 * win;
		} else if (is_lit > 0.5) {
			// 3D Ray-Box Interior Parallax Room
			vec3 v_in = normalize(v_wp - CAMERA_POSITION_WORLD);
			vec3 rd = vec3(dot(v_in, T), dot(v_in, B), max(dot(v_in, -n), 0.16));
			float tx = ((rd.x >= 0.0) ? (1.0 - wuv.x) : -wuv.x) / (abs(rd.x) > 1e-4 ? rd.x : 1e-4);
			float ty = ((rd.y >= 0.0) ? (1.0 - wuv.y) : -wuv.y) / (abs(rd.y) > 1e-4 ? rd.y : 1e-4);
			float tz = 0.85 / rd.z;
			float t_hit = min(min(max(tx, 0.0), max(ty, 0.0)), tz);
			vec3 rpos = vec3(wuv, 0.0) + rd * t_hit;

			float ceiling_lamp = smoothstep(0.42, 0.06, length(rpos.xz - vec2(0.5, 0.42)))
				* step(ty, min(tx, tz)) * step(0.0, rd.y);
			float wall_grad = 0.28 + 0.68 * smoothstep(0.04, 0.94, rpos.y);
			float rack_sil = 1.0 - 0.58 * step(rpos.y, 0.40) * step(0.32, fract(rpos.x * 3.0 + rnd2));
			float blind_mask = 1.0 - 0.55 * step(0.66, rnd2) * step(wuv.y, 0.35 + 0.35 * rnd);

			// 68% warm tungsten/furnace amber, 32% cold cyan control-room monitors
			vec3 wc = mix(warm_color, cool_color, step(0.68, r_hash21(cell * 3.1 + seed)));
			float lum = (wall_grad * rack_sil + ceiling_lamp * 1.15) * blind_mask * (0.52 + 0.58 * rnd2) * 0.92;
			pane_col += wc * 0.08 * (1.0 - bar_mask);
			em = wc * lum * (1.0 - bar_mask * 0.88) * window_glow * win;
		}

		col = mix(col, pane_col, win);
		rough = mix(rough, pane_rough, win);
		metal = mix(metal, pane_metal, win);
		h = mix(h, -0.055 * relief * det + bar_mask * 0.018, win);
		ao = mix(ao, 0.62 + 0.25 * bar_mask, win);
	}

	// Distance anti-aliasing LOD
	vec3 avg_col = mix(wall_col, glass_color, 0.28);
	vec3 avg_wc = mix(warm_color, cool_color, 0.32);
	col = mix(col, avg_col, lod);
	em = mix(em, avg_wc * lit_ratio * window_glow * 0.16, lod);

	ALBEDO = max(col, vec3(0.0));
	ROUGHNESS = clamp(mix(rough, wall_rough, lod), 0.05, 0.96);
	METALLIC = clamp(metal, 0.0, 0.92);
	SPECULAR = 0.56;
	EMISSION = max(em, vec3(0.0));
	AO = clamp(ao, 0.45, 1.0);
	AO_LIGHT_AFFECT = 0.55;

#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	NORMAL = r_bump(NORMAL, VERTEX, h, 1.25 * mix(1.0, 0.35, lod));
#endif
#endif
}
