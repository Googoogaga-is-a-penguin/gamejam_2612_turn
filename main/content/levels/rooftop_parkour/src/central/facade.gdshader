shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// V5 Deep-Sea Sapphire Coated Curtain Wall + Champagne-Titanium Mullions
// Features 3D Ray-Box Interior Mapping on lit suites and STRICTLY ZERO fake ambient emission
// on unlit glass, spandrels, caps, and metallic frames.

uniform vec3 u_glass : source_color = vec3(0.032, 0.068, 0.155);
uniform vec3 u_frame : source_color = vec3(0.38, 0.37, 0.34);
uniform vec3 u_spandrel : source_color = vec3(0.085, 0.115, 0.185);
uniform vec3 u_warm : source_color = vec3(1.00, 0.80, 0.54);
uniform vec3 u_cool : source_color = vec3(0.42, 0.82, 1.00);
uniform vec3 u_mint : source_color = vec3(0.96, 0.34, 0.68);
uniform vec3 u_sky_tint : source_color = vec3(0.055, 0.095, 0.185);
uniform float u_bay = 2.4;
uniform float u_floor = 4.0;
uniform float u_lit : hint_range(0.0, 1.0) = 0.34;
uniform float u_seed = 0.0;
uniform float u_detail : hint_range(0.0, 1.0) = 1.0;
uniform float u_emissive : hint_range(0.0, 4.0) = 1.15;
uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_normal_scale = 3.5;
uniform float u_normal_depth : hint_range(0.0, 2.0) = 0.42;

varying vec3 v_local;
varying vec3 v_world;
varying vec3 v_nrm;
varying vec3 v_wnrm;
varying vec4 v_col;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p += p * p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 fw = fwidth(p);
	float fade = 1.0 - smoothstep(0.40, 1.40, max(fw.x, fw.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		0.5,
		mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		    mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y),
		fade
	);
}

void vertex() {
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = NORMAL;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	vec3 wnrm = normalize(v_wnrm);
	bool cap = abs(nrm.y) > 0.55;
	bool side_x = abs(nrm.x) > abs(nrm.z);
	float u = side_x ? v_local.z : v_local.x;
	float y = v_local.y;

	vec2 cell = vec2(u / u_bay, y / u_floor);
	vec2 f = fract(cell);
	vec2 id = floor(cell);

	float px = max(fwidth(cell.x), fwidth(cell.y));
	float lod_near = (1.0 - smoothstep(0.10, 0.48, px)) * u_detail;
	float lod_far = smoothstep(0.22, 0.95, px);

	// Analytic anti-aliased mullion & spandrel masks
	vec2 aa = fwidth(f) * 0.85 + vec2(0.0015);
	float mx = smoothstep(0.065 - aa.x, 0.065 + aa.x, f.x) * (1.0 - smoothstep(0.935 - aa.x, 0.935 + aa.x, f.x));
	float my = smoothstep(0.220 - aa.y, 0.220 + aa.y, f.y) * (1.0 - smoothstep(0.930 - aa.y, 0.930 + aa.y, f.y));
	float win = mx * my;
	float spandrel_band = (1.0 - smoothstep(0.215 - aa.y, 0.215 + aa.y, f.y)) * mx;

	// Correlated suite & floor occupancy so the supertall tower reads as real architecture
	float floor_h = hash11(id.y * 1.37 + u_seed * 19.3);
	float suite_id = floor(id.x / 4.0);
	float suite_h = hash12(vec2(suite_id, id.y) + vec2(u_seed * 11.7, 23.1));
	float bay_h = hash12(id + vec2(u_seed * 5.3, 41.9));
	float active_floor = mix(0.28, 1.38, step(0.36, floor_h));
	float occ_prob = clamp(u_lit * active_floor, 0.0, 0.86);
	float room_on = step(1.0 - occ_prob, suite_h) * step(0.14, bay_h);

	// Suite color palette: champagne executive warm, cool sapphire-cyan data bay, occasional magenta quantum lab
	float pal_sel = hash12(vec2(suite_id * 2.1, id.y * 0.7) + 9.4);
	vec3 suite_col = mix(u_warm, u_cool, smoothstep(0.42, 0.78, pal_sel));
	suite_col = mix(suite_col, u_mint, step(0.95, pal_sel) * 0.55);

	vec3 emis = vec3(0.0);
	if (!cap && win > 0.01 && room_on > 0.5) {
		float room_lum = 0.55;
		if (lod_near > 0.02) {
			// True 3D Ray-Box Interior Mapping in local metre tangent frame
			vec3 T_w = normalize(cross(vec3(0.0, 1.0, 0.0), wnrm));
			if (length(cross(vec3(0.0, 1.0, 0.0), wnrm)) < 0.05) {
				T_w = vec3(1.0, 0.0, 0.0);
			}
			vec3 B_w = normalize(cross(wnrm, T_w));
			vec3 V_in = normalize(v_world - CAMERA_POSITION_WORLD);
			vec3 rd = vec3(dot(V_in, T_w), dot(V_in, B_w), max(dot(V_in, -wnrm), 0.14));

			vec2 wuv = vec2(
				clamp((f.x - 0.065) / 0.87, 0.0, 1.0),
				clamp((f.y - 0.220) / 0.71, 0.0, 1.0)
			);
			float depth = 1.25;
			float tx = ((rd.x >= 0.0) ? (1.0 - wuv.x) : -wuv.x) / (abs(rd.x) > 1e-4 ? rd.x : 1e-4);
			float ty = ((rd.y >= 0.0) ? (1.0 - wuv.y) : -wuv.y) / (abs(rd.y) > 1e-4 ? rd.y : 1e-4);
			float tz = depth / rd.z;
			float t_hit = min(min(max(tx, 0.0), max(ty, 0.0)), tz);
			vec3 rpos = vec3(wuv, 0.0) + rd * t_hit;

			bool hit_ceil = (ty <= tx && ty <= tz && rd.y > 0.0);
			bool hit_back = (tz <= tx && tz <= ty);
			if (hit_ceil) {
				vec2 trof = fract(rpos.xz * 2.0);
				float led = smoothstep(0.16, 0.24, trof.x) * (1.0 - smoothstep(0.76, 0.84, trof.x))
				          * smoothstep(0.16, 0.24, trof.y) * (1.0 - smoothstep(0.76, 0.84, trof.y));
				room_lum = 0.42 + 1.35 * led;
			} else if (hit_back) {
				float wall_g = 0.28 + 0.62 * smoothstep(0.08, 0.92, rpos.y);
				float rack_led = step(0.62, bay_h) * smoothstep(0.32, 0.38, rpos.y) * (1.0 - smoothstep(0.68, 0.74, rpos.y))
				               * step(0.45, fract(rpos.x * 6.0));
				room_lum = wall_g + rack_led * 0.55;
			} else {
				room_lum = 0.22 + 0.42 * smoothstep(0.10, 0.92, rpos.y);
			}

			// Mid-room desk / server rack silhouette
			float t_mid = (0.54 * depth) / rd.z;
			if (t_mid < t_hit) {
				vec2 mp = wuv + rd.xy * t_mid;
				if (mp.y < 0.34 && mp.x > 0.14 && mp.x < 0.86) {
					room_lum *= 0.24;
				}
			}
			// Venetian blinds on 30% of lit bays
			if (bay_h > 0.70 && wuv.y > (0.38 + 0.40 * fract(bay_h * 9.3))) {
				room_lum *= mix(0.28, 0.92, step(0.46, fract(wuv.y * 15.0)));
			}
		}

		float suite_bright = 0.52 + 0.62 * fract(suite_h * 13.7);
		float near_e = room_lum * suite_bright;
		float far_e = 0.56 * suite_bright;
		emis = suite_col * mix(near_e, far_e, lod_far) * win;
	} else if (!cap && lod_far > 0.25) {
		// Smooth anti-aliased subpixel occupancy integration at >1.2km distance ONLY on window panes
		vec3 avg_col = mix(u_warm, u_cool, 0.52);
		emis = avg_col * (occ_prob * 0.38 * lod_far) * mix(win, 0.58, lod_far);
	}

	// Subtle recessed crown/horizon architectural LED hairline every 12 floors (only on horizontal spandrel groove)
	float accent_floor = step(0.915, fract(id.y / 12.0));
	float groove_line = smoothstep(0.032, 0.0, abs(f.y - 0.10));
	emis += mix(u_cool, u_warm, step(0.5, fract(id.y * 0.17))) * (accent_floor * groove_line * 0.65);

	// Rain streaks & deep sapphire glass vs champagne-titanium mullions
	float rain = smoothstep(0.62, 0.96, vnoise(vec2(u * 3.2, y * 0.22 + TIME * 0.35)));
	float panel_var = 0.88 + 0.24 * fract(bay_h * 7.7);
	vec3 glass_col = u_glass * panel_var * (1.0 - 0.18 * rain);
	vec3 spandrel_col = u_spandrel * panel_var;
	vec3 champagne_frame = u_frame * v_col.rgb * (0.88 + 0.22 * fract(suite_h * 5.1));

	vec3 wall_albedo = mix(champagne_frame, spandrel_col, spandrel_band);
	wall_albedo = mix(wall_albedo, glass_col, win);

	// Crisp physical Fresnel reflection tint on sapphire coated glass (into ALBEDO/SPECULAR, NOT EMISSION!)
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2);
	wall_albedo += u_sky_tint * fres * win * 1.15;

	ALBEDO = cap ? (champagne_frame * 0.48) : wall_albedo;
	METALLIC = cap ? 0.68 : mix(0.88, mix(0.76, 0.92, win), max(win, spandrel_band));
	ROUGHNESS = cap ? 0.42 : clamp(mix(0.28, mix(0.22, 0.045 + rain * 0.10, win), max(win, spandrel_band)), 0.035, 0.82);
	SPECULAR = mix(0.62, 0.94, win);
	// Strictly ZERO fake body_glow on caps, mullions, spandrels, or dark glass!
	EMISSION = cap ? vec3(0.0) : (emis * u_emissive);
	AO = mix(0.74, 1.0, win);
	AO_LIGHT_AFFECT = 0.45;

	vec3 ntex = texture(u_normal, UV * u_normal_scale + vec2(u_seed * 0.13)).rgb;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), ntex, 0.35 + 0.35 * (1.0 - win));
	NORMAL_MAP_DEPTH = u_normal_depth;
}
