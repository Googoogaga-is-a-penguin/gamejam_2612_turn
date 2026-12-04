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
			* (1.0 - 0.75 * smoothstep(1400.0, 3200.0, cam_d)) * step(0.5, upper_mode);
	} else if (mid == 7) {
		// Giant media facade / wanted poster.  UV is 0..1 for billboard quads.
		vec2 uv = v_uv;
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.12) {
			c = vec3(0.48, 0.20, 1.00);
		}
		float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
		float frame = 1.0 - smoothstep(0.018, 0.050, edge);
		float wanted = step(0.78, c.r) * step(c.g, 0.32);
		vec3 bg = mix(vec3(0.018, 0.020, 0.038), c * 0.20, 1.0 - wanted);
		vec3 accent = mix(c, vec3(0.95, 0.10, 0.08), wanted);
		float header = smoothstep(0.80, 0.88, uv.y) * (1.0 - frame);
		float banner = smoothstep(0.10, 0.02, abs(uv.y - 0.50 - 0.03 * sin(uv.x * 7.0 + seed)));
		float glyph = step(0.52, h12(floor(uv * vec2(13.0, 7.0)) + seed * 31.0));
		glyph *= step(0.12, uv.x) * step(uv.x, 0.88) * step(0.16, uv.y) * step(uv.y, 0.74);
		float portrait = (1.0 - smoothstep(0.10, 0.26, abs(uv.x - 0.5))) * smoothstep(0.20, 0.38, uv.y) * (1.0 - smoothstep(0.72, 0.86, uv.y));
		vec3 col = bg + accent * (header * 0.95 + glyph * 0.55 + banner * 0.35);
		col = mix(col, vec3(0.02, 0.02, 0.03), portrait * 0.65);
		col *= 0.92 + 0.08 * sin(uv.y * 170.0 - t * 7.0 + seed * 9.0);
		wall = mix(vec3(0.04, 0.045, 0.06), c * 0.12, 0.5);
		wall = mix(wall, vec3(0.14, 0.15, 0.18), frame);
		emis = col * 2.15 * emissive_boost * (1.0 - frame * 0.55) * step(0.5, upper_mode);
	} else {
		// Facade: metre-scale floor bands.  Building B tungsten/cool-white in Lower City;
		// pure black walls + ultra-dense blue-violet neon rails/dots in Uptown.
		float across = v_uv.x;
		float up = v_uv.y;
		float storey = 3.6;
		float bay = 5.4 + 1.8 * h11(seed * 7.0);
		vec2 cell = vec2(across / bay, up / storey);
		vec2 ci = floor(cell);
		vec2 cf = fract(cell);
		float px = max(fwidth(cell.x), fwidth(cell.y));
		float lod = smoothstep(0.08, 0.36, px);
		float is_upper = step(0.5, upper_mode);
		float band_y = mix(ci.y, floor(ci.y / 2.0), is_upper);
		float eff_lit = clamp(lit_ratio + is_upper * 0.04, 0.18, 0.34);
		float lit_eff = mix(clamp(lit_ratio, 0.12, 0.22), eff_lit, is_upper);
		float floor_r = h11(band_y * 1.31 + seed * 73.0);
		float lit = step(1.0 - lit_eff, floor_r);
		float floor_dim = mix(0.54, 1.0, h11(band_y * 0.53 + seed * 17.0));
		float warm = h11(band_y * 0.71 + seed * 19.0);
		vec3 lc = warm < 0.65 ? vec3(1.00, 0.68, 0.42) : vec3(0.58, 0.76, 1.00);
		vec2 lo = vec2(0.20, 0.28);
		vec2 hi = vec2(0.80, 0.72);
		vec2 d = max(lo - cf, cf - hi);
		float win = 1.0 - smoothstep(0.0, max(px * 1.2, 0.004), max(d.x, d.y));
		float far_rows = step(0.45, h11(floor(up / 3.8) + seed * 17.0)) * (0.45 + 0.55 * smoothstep(0.15, 0.85, sin(up * 1.65 + seed) * 0.5 + 0.5));
		float far_bays = 0.38 + 0.62 * step(0.35, h12(floor(vec2(across / 6.0, up / 7.6)) + seed * 19.0));
		win = mix(win, far_rows * far_bays, lod);
		// Uptown blue-violet palette over jet-black walls; Lower City keeps Building B tungsten/cool-white windows.
		vec3 view_d = normalize(CAMERA_POSITION_WORLD - v_world);
		vec3 rdir = reflect(-view_d, v_wn);
		float ndv = clamp(abs(dot(v_wn, view_d)), 0.0, 1.0);
		float fres = pow(1.0 - ndv, 2.3);
		float col_pick = h12(floor(vec2(across / 7.0, up / 4.2)) + seed * 29.0);
		vec3 glass_lc = col_pick < 0.48 ? vec3(0.16, 0.46, 1.00)
			: (col_pick < 0.86 ? vec3(0.50, 0.20, 1.00)
			: (col_pick < 0.95 ? vec3(0.34, 0.32, 1.00) : vec3(0.76, 0.84, 1.00)));
		vec3 used_lc = mix(lc, mix(glass_lc, tint, 0.06), is_upper);

		float band = lit * floor_dim * win;
		band = mix(band, far_rows * far_bays * lit_eff * 0.88, lod);
		float col_var = mix(0.60 + 0.40 * h12(ci + seed * 23.0), 0.72 + 0.28 * far_bays, lod);
		float block = 0.68 + 0.32 * h12(vec2(floor(up / (18.0 + 12.0 * h11(seed * 3.1))), seed * 5.0));
		float gain = mix(0.75, 0.48, is_upper);
		float flow_tower = step(0.45, h11(seed * 19.3)) * is_upper;
		emis = used_lc * band * col_var * block * gain * emissive_boost * (1.0 - flow_tower * 0.92);

		// Retail / waterfront podium glow in Uptown only (Lower City stays pure Building B black + windows).
		float is_vert = 1.0 - smoothstep(0.25, 0.55, abs(v_wn.y));
		float retail = (1.0 - smoothstep(4.0, 22.0, up)) * is_vert * (1.0 - flow_tower * 0.5);
		vec3 rc = h11(seed * 31.0) < 0.50 ? vec3(0.50, 0.20, 1.00) : vec3(0.16, 0.46, 1.00);
		emis += rc * retail * mix(0.0, 0.26, is_upper) * emissive_boost;

		// Wall body: pure black walls across BOTH districts.
		vec3 lower_base = vec3(0.005, 0.006, 0.009);
		float h_refl = exp(-pow((rdir.y - 0.05) * 4.0, 2.0));
		float az = atan(rdir.x, rdir.z);
		vec3 sky_refl = mix(vec3(0.010, 0.014, 0.036), vec3(0.04, 0.04, 0.14), fres)
			+ mix(vec3(0.06, 0.08, 0.22), vec3(0.12, 0.05, 0.28), 0.5 + 0.5 * sin(az * 3.0)) * h_refl * 0.28;
		vec3 upper_base = vec3(0.006, 0.008, 0.014);
		vec3 base = mix(lower_base, upper_base, is_upper);

		float seam = 1.0 - smoothstep(0.0, max(px * 2.0, 0.02), min(abs(cf.x - lo.x), abs(cf.x - hi.x)));
		float floor_line = 1.0 - smoothstep(0.0, max(px * 1.5, 0.012), min(cf.y, 1.0 - cf.y));
		float pier = 1.0 - smoothstep(0.0, 0.06, abs(fract(across / 18.0 + seed) - 0.5));
		base *= 0.84 + 0.20 * h12(ci * 0.7 + seed * 11.0);
		base *= 1.0 - (seam * 0.22 + floor_line * 0.22) * (1.0 - lod);
		base = mix(base, vec3(0.012, 0.014, 0.020), pier * 0.20 * is_upper);
		base *= 0.82 + 0.22 * clamp(up / 80.0, 0.0, 1.0);
		wall = mix(base, vec3(0.005, 0.006, 0.010), win * 0.45 * (1.0 - lod));
		wall = mix(wall, vec3(0.005, 0.006, 0.010), flow_tower * 0.65);
		emis += sky_refl * mix(0.0, 0.03, is_upper) * (0.28 + 0.72 * fres);

		// Ultra-dense royal violet & electric blue LINEAR & DOT-MATRIX neon on Uptown towers.
		vec3 ns = h11(seed * 13.0) < 0.50 ? vec3(0.50, 0.20, 1.00) : (h11(seed * 17.0) < 0.88 ? vec3(0.16, 0.46, 1.00) : vec3(0.62, 0.44, 1.00));
		vec3 ns2 = h11(seed * 23.0) < 0.52 ? vec3(0.16, 0.46, 1.00) : vec3(0.48, 0.20, 1.00);
		vec3 core_ns = mix(ns, vec3(0.84, 0.88, 1.00), 0.36);
		if (is_upper > 0.5 && is_vert > 0.2) {
			// The neon lattice itself travels DOWN over TIME: only the vertical
			// phase of the existing rails / dot rows is offset, so spacing, strip
			// width and colours are byte-for-byte the original pattern — it just
			// keeps flowing when the player stands still instead of relying on
			// camera parallax to make the static lattice appear to move.
			float rail_up = up + t * 3.0;
			float dot_up = up + t * 1.5;
			// Linear neon rails: dense vertical + horizontal lines on every Uptown tower
			float v_sp = mix(9.5, 17.0, h11(seed * 7.3));
			float h_sp = mix(13.5, 24.0, h11(seed * 11.9));
			float v_d = abs(fract(across / v_sp + seed * 0.37) - 0.5);
			float h_d = abs(fract(rail_up / h_sp + seed * 0.23) - 0.5);
			float v_strip = 1.0 - smoothstep(0.0, max(0.032, px * 0.06), v_d);
			float h_strip = 1.0 - smoothstep(0.0, max(0.030, px * 0.06), h_d);
			// Dot-matrix LED beaded arrays over the dark tower skin
			float dot_x = smoothstep(0.26, 0.05, abs(fract(across / 2.8) - 0.5));
			float dot_y = smoothstep(0.26, 0.05, abs(fract(dot_up / 3.0) - 0.5));
			float dot_on = step(0.64, h12(floor(vec2(across / 2.8, dot_up / 3.0)) + seed * 19.7));
			float dot_zone = step(0.50, h12(floor(vec2(across / 13.0, dot_up / 14.0)) + seed * 31.3));
			float dot_glint = 0.72 + 0.28 * sin(t * 2.6 + floor(across / 2.8) * 1.7 + floor(dot_up / 3.0) * 2.3 + seed * 9.0);
			float dots = mix(dot_x * dot_y * dot_on, 0.42 * dot_on, lod) * dot_zone * dot_glint;
			float v_mask = step(0.46, h11(floor(across / v_sp) + seed * 5.0));
			float h_mask = step(0.54, h11(floor(rail_up / h_sp) + seed * 9.0));
			float down_wave = 0.24 + 0.76 * pow(0.5 + 0.5 * sin(up * 0.18 + t * 4.0 + seed * 11.0), 2.5);
			float down_comet = exp(-pow(fract(up / 40.0 + t * 0.50 + seed * 0.7) - 0.5, 2.0) * 26.0);
			float pulse_h = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(across * 0.18 + t * 2.8 + seed * 5.0), 2.5);
			if (flow_tower > 0.5) {
				float f_v_mask = step(0.22, h11(floor(across / v_sp) + seed * 5.0));
				float f_h_mask = step(0.34, h11(floor(rail_up / h_sp) + seed * 9.0));
				emis += core_ns * (v_strip * f_v_mask * (down_wave + down_comet * 1.60) * 1.45 + h_strip * f_h_mask * pulse_h * 1.15) * 2.8 * emissive_boost;
				emis += mix(ns, ns2, 0.5) * dots * 2.4 * emissive_boost;
			} else {
				emis += core_ns * (v_strip * v_mask * (down_wave + down_comet * 1.10) * 1.25 + h_strip * h_mask * pulse_h * 1.05) * 1.95 * emissive_boost;
				emis += ns2 * dots * 1.95 * emissive_boost;
			}
			float crown_band = smoothstep(0.92, 0.99, fract(up / 65.0 + seed * 0.7)) * 0.85;
			emis += ns * crown_band * 1.25 * emissive_boost;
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
