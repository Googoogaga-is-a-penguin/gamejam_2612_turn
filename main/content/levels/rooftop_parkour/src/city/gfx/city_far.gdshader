// Distant skyline, Bund landmarks & mid/far chunks PBR shader (V4 + V5).
//
// Strict PBR contract:
//   - Specular & metallic enabled (specular_schlick_ggx) so distant sapphire towers,
//     champagne-silver Bund domes/ribs, and brutalist bastions catch real moonlight!
//   - Zero flat emission on unlit walls, concrete, or mullions (EMISSION = 0).
//   - Deep sapphire glass contrast so giant billboards & crisp flowing neon rails pop cleanly
//     without blooming into fat white zebra stripes at multi-km range.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, fog_disabled;


#include "res://rooftop_parkour/src/city/gfx/backdrop_stream_mask.gdshaderinc"

uniform vec3 haze_color : source_color = vec3(0.012, 0.018, 0.052);
uniform vec3 haze_top : source_color = vec3(0.026, 0.038, 0.098);
uniform float haze_start = 1850.0;
uniform float haze_end = 8800.0;
uniform float lit_ratio = 0.28;
uniform float emissive_boost = 1.05;
uniform float upper_mode = 0.0;

varying vec3 v_world;
varying vec3 v_cam_pos;
varying vec3 v_wn;
varying vec2 v_uv;
varying vec2 v_code;
varying vec4 v_color;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p += p * p;
	return fract(p);
}
float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float interval_coverage(float pos, float lo, float hi, float footprint) {
	float half_pixel = max(0.5 * footprint, 0.0005);
	float overlap = min(pos + half_pixel, hi) - max(pos - half_pixel, lo);
	return clamp(overlap / (2.0 * half_pixel), 0.0, 1.0);
}

void vertex() {
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
}

// SW_UNSHADED_READY
void fragment() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float seed = (v_color.a > 0.005 && v_color.a < 0.995) ? v_color.a : v_code.y;
	vec3 tint = (v_color.r + v_color.g + v_color.b < 0.001) ? vec3(1.0) : v_color.rgb;
	float is_up = step(0.5, upper_mode);
	vec3 wall = vec3(0.08, 0.09, 0.12);
	vec3 emis = vec3(0.0);
	float rough = 0.60;
	float metal = 0.10;
	if (mid == 6) {
		vec3 c = (tint.r + tint.g + tint.b < 0.10) ? (is_up > 0.5 ? vec3(0.16, 0.84, 1.0) : vec3(1.0, 0.50, 0.16)) : tint;
		wall = c * 0.12;
		emis = c * (1.25 * emissive_boost);
		rough = 0.22;
	} else if (mid == 7) {
		vec2 uv = fract(v_uv);
		vec3 c = (tint.r + tint.g + tint.b < 0.12) ? (is_up > 0.5 ? vec3(0.18, 0.82, 1.00) : vec3(1.00, 0.48, 0.18)) : tint;
		float glyph = step(0.50, h12(floor(uv * vec2(12.0, 7.0)) + seed * 31.0));
		vec3 col = mix(vec3(0.02, 0.04, 0.10), c, 0.25 + glyph * 0.75);
		wall = col * 0.16;
		emis = col * (1.75 * emissive_boost);
		rough = 0.16;
	} else if (mid >= 3) {
		wall = mix(vec3(0.06, 0.07, 0.09), vec3(0.10, 0.12, 0.16), is_up) * tint;
		metal = (mid == 4) ? 0.72 : 0.06;
		rough = (mid == 4) ? 0.30 : 0.65;
	} else {
		float bay = 5.4;
		vec2 cell = vec2(v_uv.x / bay, v_uv.y / 3.8);
		vec2 ci = floor(cell);
		vec2 cf2 = fract(cell);
		float win = step(0.18, cf2.x) * step(cf2.x, 0.82) * step(0.24, cf2.y) * step(cf2.y, 0.78);
		float lit = step(1.0 - clamp(lit_ratio, 0.16, 0.26), h12(ci * 1.17 + seed * 29.0)) * win;
		vec3 wcol = (is_up > 0.5)
			? mix(vec3(0.45, 0.75, 1.00), vec3(0.98, 0.78, 0.44), step(0.75, h11(ci.y * 0.79 + seed * 53.0)))
			: mix(vec3(1.00, 0.60, 0.26), vec3(0.58, 0.76, 0.94), step(0.65, h12(ci * 0.71 + seed * 19.0)));
		wall = mix(mix(vec3(0.06, 0.065, 0.08), vec3(0.04, 0.06, 0.12), is_up), vec3(0.015, 0.025, 0.055), win);
		emis = wcol * (lit * 1.15 * emissive_boost);
		rough = mix(0.65, 0.14, win);
	}
	float cam_d = length(v_world - v_cam_pos);
	float hz = clamp((cam_d - haze_start) / max(haze_end - haze_start, 1.0), 0.0, 1.0);
	ALBEDO = mix(wall * 0.55 + emis * (1.0 - hz * 0.75), haze_color, hz);
#else
	if (streamed_city_covers(v_world)) {
		discard;
	}
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float seed = (v_color.a > 0.005 && v_color.a < 0.995) ? v_color.a : v_code.y;
	vec3 tint = v_color.rgb;
	if (tint.r + tint.g + tint.b < 0.001) {
		tint = vec3(1.0);
	}
	float is_up = step(0.5, upper_mode);
	float t = TIME;
	float cam_d = length(v_world - v_cam_pos);

	vec3 wall = vec3(0.10, 0.11, 0.14);
	vec3 emis = vec3(0.0);
	float rough = 0.65;
	float spec = 0.40;
	float metal = 0.10;

	if (mid == 6) {
		// Active neon strip, furnace throat rim, or animated flowing spire rail
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.10) {
			c = is_up > 0.5 ? vec3(0.16, 0.84, 1.0) : vec3(1.0, 0.50, 0.16);
		}
		float pulse = 0.86 + 0.14 * sin(t * 2.3 + seed * 41.0);
		float comet_v = pow(0.5 + 0.5 * sin(v_uv.y * 0.20 - t * 4.4 + seed * 17.0), 2.8);
		float wave_h = pow(0.5 + 0.5 * sin(v_uv.x * 0.24 - t * 3.5 + seed * 11.0), 2.6);
		float dyn = 0.42 + 0.88 * max(comet_v, wave_h);
		vec3 hot = mix(c, vec3(0.95, 0.98, 1.0), 0.28 * max(comet_v, wave_h));
		wall = c * 0.12;
		float dist_atten = 1.0 - 0.52 * smoothstep(2200.0, 7800.0, cam_d);
		emis = hot * 1.35 * pulse * dyn * emissive_boost * dist_atten;
		rough = 0.20;
		spec = 0.60;
	} else if (mid == 7) {
		// Giant media facade / corporate ad / wanted board
		vec2 uv = fract(v_uv);
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.12) {
			c = is_up > 0.5 ? vec3(0.18, 0.82, 1.00) : vec3(1.00, 0.48, 0.18);
		}
		float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
		float frame = 1.0 - smoothstep(0.02, 0.055, edge);
		vec3 sec = mix(vec3(1.0, 0.26, 0.68), vec3(1.0, 0.78, 0.36), step(0.5, h11(seed * 19.0)));
		vec3 bg = mix(vec3(0.018, 0.036, 0.105), c * 0.24, uv.y);
		float header = smoothstep(0.76, 0.86, uv.y) * (1.0 - frame);
		float chevron = (1.0 - smoothstep(0.04, 0.12, abs(fract(uv.x * 2.5 - t * 0.38 + seed) - 0.5)))
			* step(0.24, uv.y) * step(uv.y, 0.74);
		float ticker = step(0.48, h12(floor(uv * vec2(14.0, 8.0) + vec2(t * 2.0, 0.0)) + seed * 31.0))
			* step(0.10, uv.y) * step(uv.y, 0.22);
		vec3 col = bg + c * (header * 1.15 + chevron * 0.88) + sec * (ticker * 0.95);
		col *= 0.90 + 0.10 * sin(uv.y * 150.0 - t * 6.5 + seed * 9.0);
		wall = mix(col * 0.14, vec3(0.14, 0.16, 0.22), frame);
		emis = col * 2.05 * emissive_boost * (1.0 - frame * 0.78);
		rough = mix(0.12, 0.35, frame);
		spec = 0.70;
	} else if (mid == 3 || mid == 4 || mid == 5 || mid == 8) {
		if (mid == 4) {
			wall = mix(vec3(0.07, 0.08, 0.10) * tint, mix(vec3(0.16, 0.16, 0.15), tint * 0.35, 0.35), is_up);
			rough = mix(0.36, 0.20, is_up);
			metal = mix(0.65, 0.84, is_up);
			spec = mix(0.50, 0.85, is_up);
		} else if (mid == 3) {
			wall = mix(vec3(0.08, 0.085, 0.10) * tint, mix(vec3(0.11, 0.13, 0.17), tint * 0.38, 0.35), is_up);
			rough = 0.78;
			metal = 0.05;
			spec = 0.28;
		} else {
			wall = mix(vec3(0.04, 0.05, 0.07), vec3(0.05, 0.07, 0.12), is_up) * tint;
			rough = 0.32;
			metal = 0.08;
			spec = 0.48;
		}
		emis = vec3(0.0);
	} else {
		// Facades (mid == 0, 1, 2): Deep sapphire glass + selective lit suites + razor-crisp flowing neon!
		float across = v_uv.x;
		float up = v_uv.y;
		float storey = 3.8;
		float bay = 4.8 + 1.6 * h11(seed * 7.0);
		vec2 cell = vec2(across / bay, up / storey);
		vec2 ci = floor(cell);
		vec2 cf = fract(cell);
		vec2 pixel = fwidth(cell);
		float px = max(pixel.x, pixel.y);
		float lod = smoothstep(0.19, 0.74, px);

		float mech_p = floor(8.0 + 4.0 * h11(seed * 21.0));
		float mech_row = step(abs(mod(ci.y + floor(seed * 5.0), mech_p) - 4.0), 0.45) * step(2.5, ci.y);

		float eff_lit = mix(clamp(lit_ratio, 0.14, 0.22), clamp(lit_ratio, 0.18, 0.27), is_up);
		float floor_r = h11(ci.y * 1.31 + seed * 73.0);
		float cell_r = h12(ci * 1.17 + seed * 29.0);
		float lit = step(1.0 - eff_lit, mix(floor_r, cell_r, 0.55)) * (1.0 - mech_row);
		float floor_dim = mix(0.45, 0.95, h11(ci.y * 0.53 + seed * 17.0));

		vec2 lo = vec2(0.16, 0.24);
		vec2 hi = vec2(0.84, 0.78);
		float win = interval_coverage(cf.x, lo.x, hi.x, pixel.x)
			* interval_coverage(cf.y, lo.y, hi.y, pixel.y) * (1.0 - mech_row);
		float pane_area = (hi.x - lo.x) * (hi.y - lo.y);
		float win_m = mix(win, pane_area, lod);

		vec3 wcol;
		if (is_up > 0.5) {
			float f_pick = h11(ci.y * 0.79 + seed * 53.0);
			float c_pick = h12(floor(vec2(across / 8.0, up / 4.0)) + seed * 31.0);
			if (f_pick > 0.82) {
				wcol = vec3(1.00, 0.76, 0.38);
			} else if (f_pick > 0.68) {
				wcol = vec3(0.14, 0.86, 0.96);
			} else if (f_pick > 0.56) {
				wcol = vec3(0.96, 0.26, 0.66);
			} else {
				wcol = c_pick < 0.55 ? vec3(0.56, 0.78, 1.00)
					: (c_pick < 0.84 ? vec3(0.24, 0.56, 1.00) : vec3(0.96, 0.80, 0.48));
			}
		} else {
			float warm = h12(ci * 0.71 + seed * 19.0);
			wcol = warm < 0.58 ? vec3(1.00, 0.62, 0.28)
				: (warm < 0.84 ? vec3(0.58, 0.76, 0.94) : vec3(1.00, 0.42, 0.14));
			if (up < 10.5 && h11(seed * 61.0) > 0.50) {
				wcol = vec3(1.00, 0.44, 0.12);
				lit = max(lit, step(0.36, h12(ci + seed * 7.0)));
			}
		}

		vec3 view_d = normalize(v_cam_pos - v_world);
		float ndv = clamp(abs(dot(v_wn, view_d)), 0.0, 1.0);
		float fres = pow(1.0 - ndv, 2.6);
		float spandrel = (1.0 - smoothstep(0.0, 0.10, min(cf.y, 1.0 - cf.y))) * (1.0 - lod);
		float mullion = (1.0 - smoothstep(0.0, 0.08, min(cf.x, 1.0 - cf.x))) * (1.0 - lod);
		float grid_f = clamp(spandrel + mullion * 0.8, 0.0, 1.0);
		vec3 v4_wall = (mid == 1) ? vec3(0.085, 0.058, 0.055) : vec3(0.075, 0.078, 0.092);
		v4_wall *= (0.80 + 0.28 * grid_f);
		// Deep night sapphire curtain wall with restrained dark champagne-titanium mullions (no chalky wash!)
		vec3 v5_champagne = mix(vec3(0.075, 0.085, 0.115), vec3(0.115, 0.105, 0.095), h11(seed * 14.0));
		vec3 v5_sapphire = vec3(0.010, 0.026, 0.072) + vec3(0.032, 0.088, 0.220) * fres;
		float mull_mask = clamp(grid_f * 0.75, 0.0, 1.0);
		vec3 upper_wall = mix(v5_sapphire, v5_champagne, mull_mask * 0.65);
		wall = mix(v4_wall * (0.82 + 0.24 * clamp(up / 90.0, 0.0, 1.0)), upper_wall, is_up);

		// At skyline distances, resolve groups of windows before fading to their mean.
		vec2 block = cell / vec2(2.15, 2.40);
		vec2 block_uv = fract(block);
		vec2 block_pixel = pixel / vec2(2.15, 2.40);
		float block_light = interval_coverage(block_uv.x, 0.16, 0.84, block_pixel.x)
			* interval_coverage(block_uv.y, 0.40, 0.60, block_pixel.y);
		float block_seed = h12(floor(block) + seed * 23.0);
		float resolved = 1.0 - smoothstep(0.20, 0.62, max(block_pixel.x, block_pixel.y));
		vec3 mean_tint = mix(vec3(0.86, 0.62, 0.43), vec3(0.58, 0.72, 0.93), is_up);
		vec3 group_tint = mix(mean_tint, vec3(0.93, 0.74, 0.56), step(0.75, block_seed) * is_up);
		vec3 avg_glow = mix(mean_tint * (pane_area * eff_lit * 0.34),
			group_tint * block_light * step(0.48, block_seed) * 0.26, resolved);
		emis = mix(wcol * lit * floor_dim * win, avg_glow, lod)
			* mix(0.85, 0.68, is_up) * emissive_boost;

		float is_vert = 1.0 - smoothstep(0.25, 0.55, abs(v_wn.y));
		float retail = (1.0 - smoothstep(4.0, 14.0, up)) * is_vert * is_up;
		vec3 pod_col = h11(seed * 31.0) < 0.5 ? vec3(1.00, 0.76, 0.40) : vec3(0.16, 0.82, 1.00);
		emis += pod_col * retail * 0.22 * emissive_boost;

		// Razor-crisp TIME-driven flowing neon strips (clamped width so they never bloat into zebra stripes!)
		float strip_vis = 1.0 - smoothstep(0.22, 0.85, px);
		if (is_up > 0.5 && is_vert > 0.22 && strip_vis > 0.01) {
			int theme = int(floor(h11(seed * 37.3) * 4.0));
			float cp = h11(seed * 13.0);
			vec3 ns1 = cp < 0.35 ? vec3(0.12, 0.86, 1.00)
				: (cp < 0.68 ? vec3(1.00, 0.22, 0.64) : vec3(1.00, 0.74, 0.30));
			vec3 ns2 = cp < 0.35 ? vec3(1.00, 0.74, 0.30)
				: (cp < 0.68 ? vec3(0.16, 0.80, 1.00) : vec3(0.96, 0.26, 0.68));
			vec3 hot = vec3(0.92, 0.97, 1.00);

			if (theme == 0 || theme == 3) {
				float v_sp = mix(15.0, 24.0, h11(seed * 7.3));
				float v_idx = floor(across / v_sp);
				float v_keep = step(0.52, h11(v_idx + seed * 5.0));
				float v_strip = interval_coverage(fract(across / v_sp), 0.484, 0.516,
					fwidth(across / v_sp)) * v_keep * strip_vis;
				float dir_s = (mod(v_idx, 2.0) < 0.5) ? -1.0 : 1.0;
				float c_ph = fract(up / 48.0 + dir_s * t * 0.55 + h11(v_idx + seed * 3.0));
				float comet = pow(smoothstep(0.12, 0.89, c_ph), 3.2) * (1.0 - smoothstep(0.90, 1.0, c_ph));
				emis += mix(ns1, hot, comet * 0.42) * v_strip * (0.22 + 1.35 * comet) * 1.55 * emissive_boost;
			}
			if (theme == 1) {
				float h_sp = mix(24.0, 38.0, h11(seed * 11.9));
				float h_idx = floor(up / h_sp);
				float h_keep = step(0.55, h11(h_idx + seed * 9.0)) * step(22.0, up);
				float h_strip = interval_coverage(fract(up / h_sp), 0.486, 0.514,
					fwidth(up / h_sp)) * h_keep * strip_vis;
				float wave = 0.28 + 0.72 * pow(0.5 + 0.5 * sin(across * 0.20 - t * 3.6 + h_idx), 2.5);
				emis += ns2 * h_strip * wave * 1.45 * emissive_boost;
			}
			if (theme == 2) {
				float d_sp = mix(20.0, 30.0, h11(seed * 19.7));
				float diagonal = (across + up * 0.56) / d_sp + seed;
				float s1 = interval_coverage(fract(diagonal), 0.486, 0.514, fwidth(diagonal)) * strip_vis;
				float p1 = 0.24 + 0.76 * pow(0.5 + 0.5 * sin(up * 0.16 - t * 3.8 + seed * 9.0), 2.8);
				emis += ns1 * s1 * p1 * 1.45 * emissive_boost;
			}
			float crown_cycle = up / 84.0 + seed * 0.6;
			float crown = interval_coverage(fract(crown_cycle + 0.5), 0.474, 0.498, fwidth(crown_cycle))
				* (0.72 + 0.28 * sin(t * 2.4 + seed * 15.0)) * strip_vis;
			emis += ns1 * crown * 1.20 * emissive_boost;
		}

		rough = mix(0.72, mix(mix(0.18, 0.08, win_m), 0.20, lod), is_up);
		spec = mix(0.32, 0.90, is_up);
		metal = mix(0.08, mix(0.72, 0.36, win_m), is_up);
	}

	float hz = smoothstep(haze_start, haze_end, cam_d);
	vec3 haze = mix(haze_color, haze_top, clamp(v_wn.y * 0.5 + 0.35, 0.0, 1.0));
	ALBEDO = mix(wall, haze, hz);
	EMISSION = max(emis * (1.0 - hz * 0.62), vec3(0.0));
	ROUGHNESS = clamp(mix(rough, 0.65, hz), 0.05, 0.95);
	SPECULAR = clamp(spec, 0.0, 1.0);
	METALLIC = clamp(metal * (1.0 - hz), 0.0, 1.0);
#endif
}
