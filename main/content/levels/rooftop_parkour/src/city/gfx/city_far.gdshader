// Distant skyline / upper-city backdrop.
//
// Main-branch-inspired night grammar: lit FLOOR BANDS (never per-pane white
// confetti), warm sodium / tungsten / cool office colours, coloured retail
// podiums, thin animation neon, and large billboard/wanted-poster panels.
// One static mesh, no colliders; fog is custom so the far city stays readable.
shader_type spatial;
render_mode diffuse_burley, specular_disabled, fog_disabled;

uniform vec3 haze_color : source_color = vec3(0.020, 0.036, 0.115);
uniform vec3 haze_top : source_color = vec3(0.065, 0.085, 0.245);
uniform float haze_start = 900.0;
uniform float haze_end = 5200.0;
uniform float lit_ratio = 0.48;
uniform float emissive_boost = 1.35;
uniform float upper_mode = 0.0;

varying vec3 v_world;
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

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
}

void fragment() {
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float seed = v_code.y;
	vec3 tint = v_color.rgb;
	if (tint.r + tint.g + tint.b < 0.001) {
		tint = vec3(1.0);
	}
	vec3 wall = vec3(0.075, 0.085, 0.110) * tint;
	vec3 emis = vec3(0.0);
	float t = TIME;

	if (mid == 6) {
		// Thin neon strip / animated media band.  Colour comes from the tint
		// (varied per building), not a global white.
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.12) {
			c = vec3(0.55, 0.72, 1.0);
		}
		float pulse = 0.82 + 0.18 * sin(t * 2.1 + seed * 41.0);
		float flow = smoothstep(0.15, 0.0, abs(fract(v_uv.y * 0.35 - t * 0.12 + seed) - 0.5));
		float sweep = exp(-pow(fract(v_uv.x * 0.55 - t * 0.06 + seed) - 0.5, 2.0) * 36.0);
		float glyph = step(0.58, h12(floor(v_uv * vec2(3.2, 2.4)) + seed * 13.0));
		vec3 col = c * (0.5 + 0.8 * flow + 0.45 * sweep + 0.35 * glyph);
		wall = c * 0.10;
		// Strip lights become 1 px wires at 2 km; fade them into the haze.
		float cam_d = length(v_world - CAMERA_POSITION_WORLD);
		emis = col * 1.00 * pulse * emissive_boost
			* (1.0 - 0.75 * smoothstep(1400.0, 3200.0, cam_d));
	} else if (mid == 7) {
		// Giant media facade / wanted poster.  UV is 0..1 for billboard quads.
		vec2 uv = v_uv;
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.12) {
			c = vec3(0.95, 0.55, 0.28);
		}
		float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
		float frame = 1.0 - smoothstep(0.018, 0.050, edge);
		float wanted = step(0.78, c.r) * step(c.g, 0.32);
		vec3 bg = mix(vec3(0.025, 0.030, 0.045), c * 0.22, 1.0 - wanted);
		vec3 accent = mix(c, vec3(0.95, 0.10, 0.08), wanted);
		float header = smoothstep(0.80, 0.88, uv.y) * (1.0 - frame);
		float banner = smoothstep(0.10, 0.02, abs(uv.y - 0.50 - 0.03 * sin(uv.x * 7.0 + seed)));
		float glyph = step(0.52, h12(floor(uv * vec2(13.0, 7.0)) + seed * 31.0));
		glyph *= step(0.12, uv.x) * step(uv.x, 0.88) * step(0.16, uv.y) * step(uv.y, 0.74);
		float portrait = (1.0 - smoothstep(0.10, 0.26, abs(uv.x - 0.5))) * smoothstep(0.20, 0.38, uv.y) * (1.0 - smoothstep(0.72, 0.86, uv.y));
		vec3 col = bg + accent * (header * 0.95 + glyph * 0.55 + banner * 0.35);
		col = mix(col, vec3(0.02, 0.02, 0.03), portrait * 0.65);
		col *= 0.92 + 0.08 * sin(uv.y * 170.0 - t * 7.0 + seed * 9.0);
		wall = mix(vec3(0.06, 0.065, 0.08), c * 0.14, 0.6);
		wall = mix(wall, vec3(0.18, 0.19, 0.21), frame);
		emis = col * 2.15 * emissive_boost * (1.0 - frame * 0.55);
	} else {
		// Facade: metre-scale floor bands.  At distance the window grid fades
		// into whole-floor bands; there are no per-pane white blocks.
		float across = v_uv.x;
		float up = v_uv.y;
		float storey = 3.6;
		float bay = 5.4 + 1.8 * h11(seed * 7.0);
		vec2 cell = vec2(across / bay, up / storey);
		vec2 ci = floor(cell);
		vec2 cf = fract(cell);
		float px = max(fwidth(cell.x), fwidth(cell.y));
		// Filter cleanly: keep individual windows crisp further out, then transition
		// into sleek horizontal floor light pinstripes (never giant pastel blocks).
		float lod = smoothstep(0.08, 0.36, px);
		float is_upper = step(0.5, upper_mode);
		float band_y = mix(ci.y, floor(ci.y / 2.0), is_upper);
		float eff_lit = clamp(lit_ratio + is_upper * 0.10, 0.18, 0.48);
		float lit_eff = mix(clamp(lit_ratio * 0.65, 0.08, 0.20), eff_lit, is_upper);
		float floor_r = h11(band_y * 1.31 + seed * 73.0);
		float lit = step(1.0 - lit_eff, floor_r);
		float floor_dim = mix(0.54, 1.0, h11(band_y * 0.53 + seed * 17.0));
		float warm = h11(band_y * 0.71 + seed * 19.0);
		vec3 lc = warm < 0.55 ? vec3(0.96, 0.52, 0.56)
			: (warm < 0.88 ? vec3(0.26, 0.58, 1.00) : vec3(0.84, 0.88, 1.00));
		lc = mix(lc, tint, 0.16);
		vec2 lo = vec2(0.20, 0.28);
		vec2 hi = vec2(0.80, 0.72);
		vec2 d = max(lo - cf, cf - hi);
		float win = 1.0 - smoothstep(0.0, max(px * 1.2, 0.004), max(d.x, d.y));
		float far_rows = step(0.45, h11(floor(up / 3.8) + seed * 17.0)) * (0.45 + 0.55 * smoothstep(0.15, 0.85, sin(up * 1.65 + seed) * 0.5 + 0.5));
		float far_bays = 0.38 + 0.62 * step(0.35, h12(floor(vec2(across / 6.0, up / 7.6)) + seed * 19.0));
		win = mix(win, far_rows * far_bays, lod);
		// Tokyo Night palette & mirror-glass reflection: pure blue / violet / pink / ice-white.
		vec3 view_d = normalize(CAMERA_POSITION_WORLD - v_world);
		vec3 rdir = reflect(-view_d, v_wn);
		float ndv = clamp(abs(dot(v_wn, view_d)), 0.0, 1.0);
		float fres = pow(1.0 - ndv, 2.3);
		float col_pick = h12(floor(vec2(across / 7.0, up / 4.2)) + seed * 29.0);
		vec3 glass_lc = col_pick < 0.34 ? vec3(0.84, 0.90, 1.00)
			: (col_pick < 0.68 ? vec3(0.24, 0.56, 1.00)
			: (col_pick < 0.88 ? vec3(0.64, 0.34, 1.00) : vec3(1.00, 0.24, 0.68)));
		vec3 used_lc = mix(lc, mix(glass_lc, tint, 0.12), is_upper);

		float band = lit * floor_dim * win;
		band = mix(band, far_rows * far_bays * eff_lit * 0.88, lod);
		float col_var = mix(0.60 + 0.40 * h12(ci + seed * 23.0), 0.72 + 0.28 * far_bays, lod);
		float block = 0.68 + 0.32 * h12(vec2(floor(up / (18.0 + 12.0 * h11(seed * 3.1))), seed * 5.0));
		float gain = mix(0.30, 0.76, is_upper);
		float flow_tower = step(0.55, h11(seed * 19.3)) * is_upper;
		emis = used_lc * band * col_var * block * gain * emissive_boost * (1.0 - flow_tower * 0.95);

		// Retail / waterfront podium glow at the base (vertical walls only so horizontal roofs/quays stay dark).
		float is_vert = 1.0 - smoothstep(0.25, 0.55, abs(v_wn.y));
		float retail = (1.0 - smoothstep(4.0, 22.0, up)) * is_vert * (1.0 - flow_tower * 0.6);
		vec3 rc = h11(seed * 31.0) < 0.5 ? vec3(0.24, 0.56, 1.00) : vec3(0.66, 0.32, 1.00);
		emis += rc * retail * mix(0.10, 0.34, is_upper) * emissive_boost;

		// Wall body: dark obsidian matte-black wall in Lower City vs mirror-glossy obsidian sapphire glass in Uptown.
		vec3 lower_base = vec3(0.014, 0.017, 0.024) * mix(vec3(0.55), tint, 0.45);
		float h_refl = exp(-pow((rdir.y - 0.05) * 4.0, 2.0));
		float az = atan(rdir.x, rdir.z);
		float streak_r = pow(0.5 + 0.5 * sin(az * 14.0 + rdir.y * 9.0), 4.0);
		vec3 sky_refl = mix(vec3(0.020, 0.055, 0.20), vec3(0.14, 0.32, 0.82), fres)
			+ mix(vec3(0.16, 0.34, 0.86), vec3(0.46, 0.18, 0.72), 0.5 + 0.5 * sin(az * 3.0)) * h_refl * 0.65
			+ mix(vec3(0.24, 0.56, 1.00), vec3(1.00, 0.24, 0.68), step(0.5, sin(az * 7.0) * 0.5 + 0.5)) * streak_r * (0.40 + 0.55 * h_refl);
		vec3 upper_base = (vec3(0.006, 0.012, 0.046) + sky_refl * 0.20) * mix(tint, vec3(0.68, 0.80, 1.0), 0.32);
		vec3 base = mix(lower_base, upper_base, is_upper);

		float seam = 1.0 - smoothstep(0.0, max(px * 2.0, 0.02), min(abs(cf.x - lo.x), abs(cf.x - hi.x)));
		float floor_line = 1.0 - smoothstep(0.0, max(px * 1.5, 0.012), min(cf.y, 1.0 - cf.y));
		float mull = 1.0 - smoothstep(0.0, max(px * 1.8, 0.03), abs(fract(across / 4.2 + seed) - 0.5));
		float pier = 1.0 - smoothstep(0.0, 0.06, abs(fract(across / 18.0 + seed) - 0.5));
		base *= 0.84 + 0.20 * h12(ci * 0.7 + seed * 11.0);
		base *= 1.0 - (seam * 0.22 + floor_line * mix(0.28, 0.16, is_upper)) * (1.0 - lod);
		base = mix(base, vec3(0.04, 0.09, 0.24), mull * is_upper * (1.0 - lod) * 0.45);
		base = mix(base, vec3(0.022, 0.026, 0.036), pier * mix(0.26, 0.16, is_upper));
		base *= 0.80 + 0.26 * clamp(up / 80.0, 0.0, 1.0);
		wall = mix(base, mix(vec3(0.008, 0.010, 0.016), vec3(0.008, 0.022, 0.085), is_upper), win * 0.40 * (1.0 - lod));
		wall = mix(wall, vec3(0.008, 0.014, 0.042), flow_tower * 0.65);
		// Mirror-glossy glass reflection sheen across Uptown shafts (dark obsidian lower city stays matte).
		emis += sky_refl * mix(0.01, 0.44, is_upper) * (0.28 + 0.72 * fres) * (1.0 - min(length(emis) * 0.20, 0.60));
		// Dedicated ultra-bright flowing Tokyo Night neon towers (clearly outshining window grids).
		vec3 ns = h11(seed * 13.0) < 0.45 ? vec3(0.24, 0.56, 1.00) : (h11(seed * 17.0) < 0.55 ? vec3(0.64, 0.34, 1.00) : vec3(1.00, 0.24, 0.68));
		if (flow_tower > 0.5 && is_vert > 0.2) {
			float v_d = abs(fract(across / 14.0 + seed * 0.37) - 0.5);
			float h_d = abs(fract(up / 24.0 + seed * 0.23) - 0.5);
			float v_strip = 1.0 - smoothstep(0.0, 0.036, v_d);
			float h_strip = 1.0 - smoothstep(0.0, 0.034, h_d);
			float pulse_v = 0.52 + 0.48 * pow(0.5 + 0.5 * sin(up * 0.15 - t * 3.2 + seed * 11.0), 3.0);
			float comet = exp(-pow(fract(up / 56.0 - t * 0.36 + seed * 0.7) - 0.5, 2.0) * 55.0);
			float pulse_h = 0.50 + 0.50 * pow(0.5 + 0.5 * sin(across * 0.18 + t * 2.4 + seed * 5.0), 3.0);
			vec3 core_ns = mix(ns, vec3(0.94, 0.90, 1.00), 0.45);
			emis += core_ns * (v_strip * (pulse_v + comet * 1.40) * 1.35 + h_strip * pulse_h * 1.05) * 3.1 * emissive_boost;
			wall += ns * (v_strip + h_strip) * 0.12;
		} else {
			float crown_band = smoothstep(0.93, 0.99, fract(up / 75.0 + seed * 0.7)) * is_upper * is_vert * step(0.45, h11(seed * 29.0));
			emis += ns * crown_band * 0.55 * emissive_boost;
		}
	}
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float hz = smoothstep(haze_start, haze_end, dist);
	vec3 haze = mix(haze_color, haze_top, clamp(v_wn.y * 0.5 + 0.35, 0.0, 1.0));
	ALBEDO = mix(wall, haze, hz);
	EMISSION = emis * (1.0 - hz * 0.65);
	float is_up = step(0.5, upper_mode);
	ROUGHNESS = mix(0.58, 0.06, is_up * (1.0 - hz));
	SPECULAR = mix(0.35, 0.95, is_up);
	METALLIC = mix(0.25, 0.78, is_up);
	CLEARCOAT = is_up * 0.88;
	CLEARCOAT_ROUGHNESS = 0.05;
}
