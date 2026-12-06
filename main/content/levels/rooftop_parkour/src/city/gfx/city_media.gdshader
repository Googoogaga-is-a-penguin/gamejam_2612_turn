// Rooftop city media facades, giant holographic/LED ad walls & dynamic flowing neon strips.
// One shared ShaderMaterial draws every media panel, wrap-around corner screen,
// flowing neon rail, crown ring, and structural housing in a chunk (1 draw call).
//
// Per-vertex encoding:
//   UV    : 0..1 panel/strip local UV
//   UV2.x : mode
//           0 = Giant High-Res Cyber Ad / 4x4 Poster Atlas (with flowing border & ticker)
//           1 = Vertical Comet Chasing Neon Strip (TIME-driven up/down comet + gradient tail)
//           2 = Horizontal Wave & Spectrum Belt (bidirectional sinusoidal traveling wave)
//           3 = Scrolling Cyber Brand Ticker & Chevron Banner
//           4 = High-Contrast Animated LED Equalizer & Pixel Matrix Curtain
//           5 = PBR Anodized Titanium / Dark Steel Structural Frame (EMISSION = 0!)
//           6 = Diagonal / Helical Flowing Light Rail (angled chasing chevrons)
//           7 = Breathing Pulse Crown Ring & Beacon
//   UV2.y : poster / texture index (0..15 = 4x4 procedural atlas; 16..23 = high-res PNG screens)
//   COLOR : rgb = neon accent tint, a = per-panel random seed [0..1]
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D poster_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_atlas_tex : source_color, filter_linear_mipmap, repeat_disable;

uniform float atlas_ready = 0.0;
uniform float screens_ready = 0.0;
uniform float intensity = 1.35;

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
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1.0, 0.0)), u.x),
		mix(h12(i + vec2(0.0, 1.0)), h12(i + vec2(1.0, 1.0)), u.x), u.y);
}

vec3 sample_highres_screen(int idx, vec2 uv) {
	int ci = clamp(idx, 0, 7);
	vec2 cell = vec2(float(ci % 4), float(ci / 4));
	vec2 cuv = clamp(uv, vec2(0.012), vec2(0.988));
	vec2 auv = (cell + cuv) / vec2(4.0, 2.0);
	return texture(screen_atlas_tex, auv).rgb;
}

varying vec2 v_uv;
varying flat vec2 v_code;
varying vec4 v_color;
varying vec3 v_world;
varying vec3 v_cam_pos;

void vertex() {
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	int mode = int(floor(v_code.x + 0.5));
	int poster = int(floor(v_code.y + 0.5));
	vec2 uv = v_uv;
	vec3 tint = v_color.rgb;
	if (tint.r + tint.g + tint.b < 0.08) {
		tint = vec3(0.18, 0.84, 1.00);
	}
	float seed = v_color.a;
	float t = TIME;

	if (mode == 5) {
		// True PBR anodized metal housing / support arm — ZERO emission!
		float grain = vnoise(uv * 28.0 + seed * 11.0);
		ALBEDO = tint * (0.78 + grain * 0.36);
		ROUGHNESS = 0.28;
		METALLIC = 0.72;
		SPECULAR = 0.65;
		EMISSION = vec3(0.0);
	} else {
		vec3 sec = mix(vec3(1.00, 0.26, 0.68), vec3(1.00, 0.78, 0.36), step(0.5, h11(seed * 17.3)));
		if (tint.r > 0.75 && tint.b > 0.45) {
			sec = vec3(0.14, 0.88, 1.00);
		}
		vec3 hot_white = vec3(0.95, 0.98, 1.00);
		vec3 col = tint;
		float emis_gain = 1.0;

		// Anti-aliased scanlines + rain-sheen streaks (skip sub-pixel work on far billboards)
		float fw_y = max(fwidth(uv.y) * 220.0, 0.001);
		float scan = 1.0;
		if ((mode == 0 || mode == 3) && fw_y < 1.15) {
			float scan_aa = 1.0 - smoothstep(0.35, 1.15, fw_y);
			scan = 1.0 - 0.14 * (0.5 - 0.5 * cos(uv.y * 220.0 * 6.28318 - t * 6.0)) * scan_aa;
		}
		float rain = (fw_y < 1.15)
			? smoothstep(0.58, 0.96, vnoise(vec2(uv.x * 12.0 + seed * 9.0, uv.y * 0.9 - t * 0.35)))
			: 0.0;

		if (mode == 0) {
			// Giant High-Res Cyber Ad / 4x4 Poster Atlas + Flowing Neon Border + Bottom Ticker
			vec3 img_col = vec3(0.0);
			if (poster >= 16 && screens_ready >= 0.5) {
				img_col = sample_highres_screen((poster - 16) % 8, uv);
			} else if (atlas_ready >= 0.5) {
				int pi = poster % 16;
				if (pi < 0) { pi += 16; }
				vec2 cell = vec2(float(pi % 4), float(pi / 4));
				vec2 auv = (cell + clamp(uv, vec2(0.005), vec2(0.995))) * 0.25;
				img_col = texture(poster_tex, auv).rgb;
			} else if (screens_ready >= 0.5) {
				img_col = sample_highres_screen(poster % 8, uv);
			} else {
				float g = step(0.50, h12(floor(uv * vec2(16.0, 8.0)) + seed * 13.0));
				img_col = mix(tint * 0.20, mix(tint, sec, uv.x), g);
			}
			// Holographic diagonal laser sweep
			float holo_sweep = exp(-pow(fract(uv.y * 0.85 + uv.x * 0.25 - t * 0.22 + seed) - 0.5, 2.0) * 48.0);
			// Animated flowing neon perimeter border
			float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
			float border_mask = 1.0 - smoothstep(0.008, 0.022, edge);
			float border_wave = 0.45 + 0.55 * sin((uv.x + uv.y) * 18.0 - t * 5.2 + seed * 19.0);
			// Subtle scrolling ticker overlay on bottom 6% of ultra-tall/wide ads when seed > 0.45
			float ticker_band = step(uv.y, 0.065) * step(0.015, uv.y) * step(0.45, seed);
			float ticker_bits = step(0.48, h12(floor(vec2(uv.x * 32.0 + t * 3.5, uv.y * 64.0)) + seed * 7.0));
			col = img_col * scan + hot_white * holo_sweep * 0.22;
			col = mix(col, mix(vec3(0.02, 0.04, 0.09), sec * 1.25, ticker_bits), ticker_band * 0.85);
			col = mix(col, mix(tint, hot_white, border_wave * 0.45) * (0.75 + 0.65 * border_wave), border_mask);
			emis_gain = 2.05;
		} else if (mode == 1) {
			// Vertical Comet Chasing Neon Strip (high-speed upward/downward comets + gradient tail)
			float dir_s = (seed > 0.5) ? -1.0 : 1.0;
			float ph1 = fract(uv.y * 2.2 + dir_s * t * 0.68 + seed * 3.1);
			float ph2 = fract(uv.y * 2.2 + dir_s * t * 0.68 + seed * 3.1 + 0.5);
			float c1 = pow(smoothstep(0.08, 0.97, ph1), 3.2) * smoothstep(1.0, 0.94, ph1);
			float c2 = pow(smoothstep(0.18, 0.97, ph2), 4.0) * smoothstep(1.0, 0.94, ph2) * 0.75;
			float comet = max(c1, c2);
			float seg = 0.84 + 0.16 * sin(uv.y * 90.0);
			vec3 grad = mix(tint, sec, smoothstep(0.1, 0.9, ph1));
			col = mix(grad * 0.26, mix(grad * 1.25, hot_white, comet * 0.58), comet) * seg;
			emis_gain = 0.85 + comet * 2.45;
		} else if (mode == 2) {
			// Horizontal Wave & Spectrum Ribbon (bidirectional traveling neon waves)
			float w1 = 0.5 + 0.5 * sin(uv.x * 18.85 - t * 4.4 + seed * 12.0);
			float w2 = 0.5 + 0.5 * sin(uv.x * 12.56 + t * 3.1 + seed * 7.0);
			float wave = pow(mix(w1, w2, 0.42), 2.4);
			float core_y = 1.0 - smoothstep(0.08, 0.48, abs(uv.y - 0.5));
			vec3 wcol = mix(tint, sec, 0.5 + 0.5 * sin(uv.x * 6.28 - t * 1.8 + seed * 5.0));
			col = mix(wcol * 0.28, mix(wcol * 1.2, hot_white, wave * core_y * 0.55), wave);
			emis_gain = 0.80 + wave * 2.15;
		} else if (mode == 3) {
			// Scrolling Cyber Brand Ticker & Racing Chevrons
			float chevron = 1.0 - smoothstep(0.06, 0.18, abs(fract(uv.x * 6.0 - abs(uv.y - 0.5) * 1.6 - t * 0.85 + seed) - 0.5));
			vec2 g = floor(vec2(uv.x * 20.0 + t * 2.8, uv.y * 6.0));
			float blocks = step(0.54, h12(g + seed * 7.0)) * step(0.18, uv.y) * step(uv.y, 0.82);
			float rail = step(0.86, abs(uv.y - 0.5) * 2.0);
			col = vec3(0.02, 0.04, 0.10) + tint * (blocks * 1.05 + rail * 0.95) + sec * (chevron * 0.90);
			col *= scan;
			emis_gain = 1.65;
		} else if (mode == 4) {
			// High-Contrast Animated LED Equalizer & Pixel Matrix Curtain
			vec2 grid = vec2(36.0, 24.0);
			vec2 cid = floor(uv * grid);
			vec2 cf = fract(uv * grid);
			float dot_m = smoothstep(0.44, 0.24, length(cf - 0.5));
			float bar_norm = cid.y / grid.y;
			float eq_h = 0.22 + 0.72 * (0.5 + 0.5 * sin(cid.x * 0.55 + t * 4.0 + sin(cid.x * 0.19 - t * 1.9) * 2.2 + seed * 11.0));
			float on_eq = step(bar_norm, eq_h);
			float sparkle = step(0.86, h12(cid + floor(t * 4.0) * 0.17 + seed));
			vec3 bar_col = mix(tint, sec, clamp(bar_norm * 1.25, 0.0, 1.0));
			bar_col = mix(bar_col, hot_white, smoothstep(eq_h - 0.08, eq_h, bar_norm) * on_eq * 0.65);
			col = mix(tint * 0.08, bar_col, clamp(on_eq + sparkle * 0.6, 0.0, 1.0)) * (0.35 + 0.85 * dot_m);
			emis_gain = 1.85;
		} else if (mode == 6) {
			// Diagonal / Helical Flowing Light Rail
			float ph = fract(uv.x * 1.5 + uv.y * 4.5 - t * 0.95 + seed * 2.3);
			float pulse = pow(smoothstep(0.10, 0.96, ph), 3.0) * smoothstep(1.0, 0.93, ph);
			float core = 1.0 - smoothstep(0.08, 0.46, abs(uv.x - 0.5));
			vec3 rcol = mix(tint, sec, 0.5 + 0.5 * sin(uv.y * 6.28 - t * 2.2));
			col = mix(rcol * 0.28, mix(rcol * 1.25, hot_white, pulse * core * 0.6), pulse);
			emis_gain = 0.90 + pulse * 2.35;
		} else {
			// mode == 7: Breathing Pulse Crown Ring & Beacon
			float breath = 0.58 + 0.42 * sin(t * 2.6 + seed * 17.0);
			float spin = 0.5 + 0.5 * sin(uv.x * 12.566 - t * 3.2 + seed * 9.0);
			vec3 ccol = mix(tint, sec, spin * 0.55);
			col = mix(ccol, hot_white, spin * breath * 0.42);
			emis_gain = (1.35 + 1.15 * spin) * breath;
		}

		float cam_d = length(v_world - v_cam_pos);
		float dist_fade = 1.0 - 0.35 * smoothstep(1100.0, 2800.0, cam_d);
		col *= (1.0 - rain * 0.16);

		ALBEDO = col * 0.14;
		ROUGHNESS = clamp(0.12 - rain * 0.05, 0.05, 0.24);
		METALLIC = 0.16;
		SPECULAR = 0.75;
		EMISSION = max(col * emis_gain * intensity * dist_fade, vec3(0.0));
	}
}
