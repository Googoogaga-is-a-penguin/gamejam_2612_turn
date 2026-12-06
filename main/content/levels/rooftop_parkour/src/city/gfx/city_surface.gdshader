// Rooftop city physically-based uber-surface (V4 Furnace Undercity + V5 Twin-Star Sapphire Skyport).
//
// Strict PBR contract:
//   - Zero flat ambient emission on unlit concrete, metal mullions, roofs, or unlit glass (EMISSION = 0).
//   - V5 Upper City (upper_mode > 0.5): Deep-sea sapphire coated curtain-wall glass (roughness 0.07..0.15,
//     per-pane micro-tilt normals + directional Fresnel sky/city sheen) framed by champagne-titanium
//     silver anodized mullions & louvers, 3D interior parallax multi-color rooms, mechanical louver
//     interruption floors, and TIME-driven flowing neon channels (vertical comets, horizontal waves,
//     diagonal helical rails).
//   - V4 Lower City (upper_mode < 0.5): Raw architectural poured concrete with formwork seams & tie-holes,
//     dark refractory brick, black-iron armor plates, rainwater grime streaks, and warm tungsten/furnace rooms.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D tex_concrete_a : source_color, repeat_enable;
uniform sampler2D tex_concrete_n : hint_normal, repeat_enable;
uniform sampler2D tex_concrete_r : hint_default_white, repeat_enable;
uniform sampler2D tex_metal_a : source_color, repeat_enable;
uniform sampler2D tex_metal_n : hint_normal, repeat_enable;
uniform sampler2D tex_metal_r : hint_default_white, repeat_enable;
uniform sampler2D tex_roof_a : source_color, repeat_enable;
uniform sampler2D tex_roof_n : hint_normal, repeat_enable;
uniform sampler2D tex_roof_r : hint_default_white, repeat_enable;
uniform sampler2D tex_glass_a : source_color, repeat_enable;
uniform sampler2D tex_glass_n : hint_normal, repeat_enable;
uniform sampler2D tex_glass_r : hint_default_white, repeat_enable;

uniform float wetness : hint_range(0.0, 1.0) = 0.85;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float emissive_boost = 1.0;
uniform int force_mat = -1;
uniform float far_lod = 0.0;
uniform vec3 neon_a : source_color = vec3(0.16, 0.84, 1.00);
uniform vec3 neon_b : source_color = vec3(1.00, 0.24, 0.66);
uniform vec3 neon_c : source_color = vec3(1.00, 0.76, 0.36);
uniform float ground_pool_gain = 1.0;
uniform float upper_mode = 0.0;

varying vec3 v_local_m;
varying vec3 v_world;
varying vec3 v_cam_pos;
varying vec3 v_wn;
varying vec2 v_uv;
varying flat vec2 v_code;
varying vec4 v_color;

// ------------------------------------------------------------------- hashes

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

vec2 h22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 _fwv = fwidth(p);
	float _fade = 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = h12(i);
	float b = h12(i + vec2(1.0, 0.0));
	float c = h12(i + vec2(0.0, 1.0));
	float d = h12(i + vec2(1.0, 1.0));
	return mix(0.5, mix(mix(a, b, u.x), mix(c, d, u.x), u.y), _fade);
}

float fbm(vec2 p) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return vnoise(p);
#else
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return s;
#endif
}

float fbm3(vec2 p) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return vnoise(p);
#else
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec2(5.1, 13.7);
		a *= 0.5;
	}
	return s * 1.33;
#endif
}

// Surface-gradient bump (tangent-free; stable on merged chunk meshes).
vec3 bump_map(vec3 n_world, vec3 p, float hgt, float strength) {
	vec3 dpx = dFdx(p);
	vec3 dpy = dFdy(p);
	float foot = max(length(dpx), length(dpy));
	float foot_fade = 1.0 - smoothstep(0.02, 0.16, foot);
	float w = strength * foot_fade;
	if (w <= 0.001) {
		return n_world;
	}
	vec3 r1 = cross(dpy, n_world);
	vec3 r2 = cross(n_world, dpx);
	float det = dot(dpx, r1);
	float inv_det = det / (det * det + 1e-6);
	vec3 grad = (dFdx(hgt) * r1 + dFdy(hgt) * r2) * inv_det;
	grad *= smoothstep(1e-6, 1e-4, abs(det));
	float gl = length(grad);
	grad /= (1.0 + gl / 0.55);
	return normalize(n_world - w * grad);
}

vec3 normal_tex_world(vec3 n_world, vec3 p, vec2 uv, vec3 tn) {
	vec3 dp1 = dFdx(p);
	vec3 dp2 = dFdy(p);
	vec2 du1 = dFdx(uv);
	vec2 du2 = dFdy(uv);
	vec3 dp2perp = cross(dp2, n_world);
	vec3 dp1perp = cross(n_world, dp1);
	vec3 T = dp2perp * du1.x + dp1perp * du2.x;
	vec3 B = dp2perp * du1.y + dp1perp * du2.y;
	float lt = length(T);
	float lb = length(B);
	if (lt < 1e-5 || lb < 1e-5) {
		return n_world;
	}
	return normalize(T / lt * tn.x + B / lb * tn.y + n_world * tn.z);
}

// Per-pane coated curtain-wall glass reflection & normal perturbation (zero flat emission!).
vec3 fake_glass_reflection(inout vec3 wn, vec3 world_pos, vec3 cam_pos, vec2 uv, vec2 bay, float seed, float pane_mask, bool do_tilt) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 view_d = normalize(cam_pos - world_pos);
	vec3 rdir = reflect(-view_d, wn);
	float one_m = 1.0 - clamp(abs(dot(wn, view_d)), 0.0, 1.0);
	float fres = one_m * one_m * one_m;
	vec3 sky_grad = mix(vec3(0.018, 0.042, 0.115), vec3(0.09, 0.22, 0.48), clamp((rdir.y + 0.2) * 1.4, 0.0, 1.0));
	float hb = max(0.0, 1.0 - abs(rdir.y - 0.08) * 3.2);
	vec3 env_col = sky_grad + vec3(0.24, 0.38, 0.76) * (hb * hb) * 0.65;
	return env_col * mix(0.12, 0.85, fres);
#else
	vec3 view_d = normalize(cam_pos - world_pos);
	if (do_tilt) {
		vec2 pane_id = floor(uv / max(bay, vec2(0.5)));
		vec2 pane_tilt = (vec2(h12(pane_id + seed * 11.0), h12(pane_id * 1.7 + seed * 19.0)) - 0.5) * 0.085;
		vec3 t_axis = abs(wn.y) < 0.85 ? normalize(cross(vec3(0.0, 1.0, 0.0), wn)) : vec3(1.0, 0.0, 0.0);
		vec3 b_axis = normalize(cross(wn, t_axis));
		wn = normalize(wn + (t_axis * pane_tilt.x + b_axis * pane_tilt.y * 0.65) * pane_mask);
	}
	vec3 rdir = reflect(-view_d, wn);
	float ndv = clamp(abs(dot(wn, view_d)), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 2.6);
	float h_band = exp(-pow((rdir.y - 0.08) * 3.8, 2.0));
	vec3 sky_grad = mix(vec3(0.018, 0.042, 0.115), vec3(0.09, 0.22, 0.48), smoothstep(-0.2, 0.5, rdir.y));
	float az = atan(rdir.x, rdir.z);
	vec3 hor_col = mix(vec3(0.12, 0.46, 0.86), vec3(0.46, 0.22, 0.64), 0.5 + 0.5 * sin(az * 2.0));
	float streak_wave = 0.5 + 0.5 * sin(az * 12.0 + rdir.y * 8.0);
	float streak_mask = pow(streak_wave, 4.0) * smoothstep(0.38, 0.90, vnoise(vec2(az * 4.2, rdir.y * 8.5)));
	vec3 streak_col = mix(vec3(0.18, 0.72, 1.00), vec3(0.95, 0.74, 0.42), step(0.58, sin(az * 5.0) * 0.5 + 0.5));
	vec3 env_col = sky_grad + hor_col * h_band * 0.75 + streak_col * streak_mask * 0.42;
	return env_col * mix(0.12, 0.85, fres);
#endif
}

// ------------------------------------------------------------------- facades

float interval_coverage(float pos, float lo, float hi, float footprint) {
	float half_pixel = max(0.5 * footprint, 0.0005);
	float overlap = min(pos + half_pixel, hi) - max(pos - half_pixel, lo);
	return clamp(overlap / (2.0 * half_pixel), 0.0, 1.0);
}

void facade_surface(vec2 uv, int st, int mid, float seed, vec3 tint,
		out vec3 alb, out vec3 emis, out float rough, out float spec,
		out float metal_out, out float hgt, out float glass_m, out vec2 bay_out) {
	vec2 bay;
	vec2 open;
	float sill;
	float lit_ratio;
	int tex_kind = 0;  // 0 concrete/brick, 1 metal/armor, 2 curtain-wall glass
	float is_up = step(0.5, upper_mode);

	if (is_up > 0.5) {
		// V5 Upper City: sleek sapphire curtain-wall bays & champagne-titanium louver frames
		if (st == 0 || mid == 2) {
			bay = vec2(2.20, 3.90); open = vec2(0.88, 0.82); sill = 0.32; lit_ratio = 0.30; tex_kind = 2;
		} else if (st == 1) {
			bay = vec2(1.85, 4.00); open = vec2(0.84, 0.78); sill = 0.38; lit_ratio = 0.29; tex_kind = 2;
		} else if (st == 2 || st == 6) {
			bay = vec2(2.80, 3.85); open = vec2(0.76, 0.72); sill = 0.52; lit_ratio = 0.28; tex_kind = 1;
		} else if (st == 3) {
			bay = vec2(2.40, 3.95); open = vec2(0.86, 0.80); sill = 0.34; lit_ratio = 0.31; tex_kind = 2;
		} else if (st == 5) {
			bay = vec2(2.60, 4.10); open = vec2(0.82, 0.76); sill = 0.44; lit_ratio = 0.32; tex_kind = 2;
		} else {
			bay = vec2(1.55, 3.95); open = vec2(0.90, 0.84); sill = 0.26; lit_ratio = 0.31; tex_kind = 2;
		}
	} else {
		// V4 Lower City: heavy concrete, dark refractory brick & black-iron industrial bays
		if (st == 0) {
			bay = vec2(2.85, 3.55); open = vec2(0.46, 0.48); sill = 0.68; lit_ratio = 0.25; tex_kind = 0;
		} else if (st == 1) {
			bay = vec2(2.15, 3.75); open = vec2(0.66, 0.62); sill = 0.48; lit_ratio = 0.27; tex_kind = 0;
		} else if (st == 2) {
			bay = vec2(3.40, 3.40); open = vec2(0.38, 0.42); sill = 0.84; lit_ratio = 0.22; tex_kind = 0;
		} else if (st == 3 || st == 4) {
			bay = vec2(3.50, 3.80); open = vec2(0.56, 0.46); sill = 0.64; lit_ratio = 0.26; tex_kind = 1;
		} else if (st == 5) {
			bay = vec2(2.50, 3.45); open = vec2(0.52, 0.50); sill = 0.60; lit_ratio = 0.26; tex_kind = 0;
		} else {
			bay = vec2(4.20, 4.40); open = vec2(0.34, 0.28); sill = 1.55; lit_ratio = 0.22; tex_kind = 1;
		}
	}
	bay_out = bay;

	float lower_lit = clamp(lit_ratio - 0.02 + (h11(seed * 7.7) - 0.5) * 0.06, 0.16, 0.30);
	float upper_lit = clamp(lit_ratio + 0.03 + (h11(seed * 7.7) - 0.5) * 0.08, 0.24, 0.38);
	float lit_ratio2 = mix(lower_lit, upper_lit, is_up);

	vec2 cell = uv / bay;
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	vec2 pixel = fwidth(cell);
	float px = max(pixel.x, pixel.y);
	float fade = smoothstep(0.22, 0.74, px);
	float detail = 1.0 - smoothstep(0.05, 0.32, px);

	// Mechanical louver interruption floors every 8..11 storeys break monotonous grids!
	float mech_period = floor(8.0 + 4.0 * h11(seed * 21.3));
	float mech_row = step(abs(mod(id.y + floor(seed * 7.0), mech_period) - 4.0), 0.45)
		* step(2.5, id.y);

	vec2 lo = vec2(0.5 - open.x * 0.5, sill / bay.y);
	vec2 hi = vec2(0.5 + open.x * 0.5, min(lo.y + open.y, 0.96));
	vec2 d = max(lo - f, f - hi);
	float inside = (fade < 0.995)
		? (interval_coverage(f.x, lo.x, hi.x, pixel.x) * interval_coverage(f.y, lo.y, hi.y, pixel.y) * (1.0 - mech_row))
		: 0.0;
	float win_avg = open.x * open.y * (1.0 - mech_row * 0.85);
	float win = mix(inside, win_avg, fade);

	float border = 0.0;
	float sill_band = 0.0;
	float floor_line = 0.0;
	float v_mullion = 0.0;
	float louver_slat = 0.0;
	if (detail > 0.001) {
		border = (1.0 - smoothstep(0.0, max(px, 0.004),
			min(abs(f.x - lo.x), min(abs(f.x - hi.x), min(abs(f.y - lo.y), abs(f.y - hi.y)))))) * detail;
		sill_band = (1.0 - smoothstep(0.0, max(px * 1.4, 0.005), abs(f.y - lo.y + 0.024)))
			* smoothstep(lo.x - 0.10, lo.x, f.x) * smoothstep(hi.x + 0.10, hi.x, f.x) * detail;
		floor_line = (1.0 - smoothstep(0.0, max(px * 1.6, 0.016), min(f.y, 1.0 - f.y))) * detail;
		v_mullion = (1.0 - smoothstep(0.0, max(px * 1.4, 0.012), min(f.x, 1.0 - f.x))) * detail;
		louver_slat = (0.5 + 0.5 * sin(f.y * 42.0)) * detail;
	}

	// Base PBR wall textures & district-specific wall material (uniform branch on is_up)
	vec3 wall_tex;
	float wall_r = 0.7;
	vec3 wall;
	vec3 frame_col;
	vec3 sill_col;
	if (is_up > 0.5) {
		if (tex_kind == 2) {
			vec2 tuv = uv / 4.0 + vec2(seed * 11.0, seed * 7.0);
			wall_tex = texture(tex_glass_a, tuv).rgb;
		} else if (tex_kind == 1) {
			vec2 tuv = uv / 2.0 + vec2(seed * 5.0, seed * 3.0);
			wall_tex = texture(tex_metal_a, tuv).rgb;
		} else {
			vec2 tuv = uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
			wall_tex = texture(tex_concrete_a, tuv).rgb;
		}
		vec3 champ_silver = mix(vec3(0.10, 0.11, 0.14), vec3(0.14, 0.13, 0.12), h11(seed * 14.3));
		wall = mix(vec3(0.012, 0.024, 0.064), champ_silver * 0.58, mech_row * (0.45 + 0.45 * louver_slat));
		wall *= (0.85 + 0.30 * wall_tex.g);
		frame_col = champ_silver;
		sill_col = champ_silver * 1.08;
	} else {
		if (tex_kind == 2) {
			vec2 tuv = uv / 4.0 + vec2(seed * 11.0, seed * 7.0);
			wall_tex = texture(tex_glass_a, tuv).rgb;
			wall_r = texture(tex_glass_r, tuv).r;
		} else if (tex_kind == 1) {
			vec2 tuv = uv / 2.0 + vec2(seed * 5.0, seed * 3.0);
			wall_tex = texture(tex_metal_a, tuv).rgb;
			wall_r = texture(tex_metal_r, tuv).r;
		} else {
			vec2 tuv = uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
			wall_tex = texture(tex_concrete_a, tuv).rgb;
			wall_r = texture(tex_concrete_r, tuv).r;
		}
		float pxm = max(fwidth(uv.x), fwidth(uv.y));
		float streak = smoothstep(0.50, 0.94, vnoise(vec2(uv.x * 1.6 + seed * 29.0, uv.y * 0.11)));
		streak *= 0.55 + 0.45 * smoothstep(0.0, 0.5, fract(uv.y * 0.35 + seed));
		float runoff = smoothstep(0.0, 0.22, abs(f.x - 0.5)) * smoothstep(0.0, 0.9, f.y) * step(0.50, h12(id + seed * 4.0));
		vec3 v4_conc = wall_tex * mix(vec3(0.32, 0.32, 0.35), tint * 0.72, 0.45);
		vec3 v4_brick = wall_tex * vec3(0.36, 0.19, 0.16);
		if (mid == 1 && tex_kind != 1 && pxm < 0.18) {
			float brick_mx = 1.0 - smoothstep(0.0, max(pxm * 1.5, 0.012), abs(fract(uv.x / 0.48 + mod(floor(uv.y / 0.16), 2.0) * 0.5) - 0.5) * 0.48);
			float brick_my = 1.0 - smoothstep(0.0, max(pxm * 1.5, 0.010), abs(fract(uv.y / 0.16) - 0.5) * 0.16);
			float mortar = max(brick_mx, brick_my) * (1.0 - smoothstep(0.04, 0.18, pxm));
			v4_brick = mix(v4_brick, vec3(0.24, 0.22, 0.21), mortar * 0.55);
		}
		vec3 v4_iron = wall_tex * vec3(0.32, 0.34, 0.39);
		wall = (mid == 1) ? ((tex_kind == 1) ? v4_iron : v4_brick) : v4_conc;
		wall *= (1.0 - 0.26 * streak - 0.16 * runoff) * (1.0 - wetness * 0.18);
		frame_col = vec3(0.14, 0.15, 0.18);
		sill_col = vec3(0.22, 0.22, 0.24);
	}

	if (detail > 0.001) {
		wall = mix(wall, frame_col, clamp(border * 0.80 + v_mullion * mix(0.25, 0.85, is_up), 0.0, 1.0));
		wall = mix(wall, sill_col, clamp(sill_band * 0.82 + floor_line * mix(0.35, 0.78, is_up), 0.0, 1.0));
	}
	if (mech_row > 0.5) {
		wall = mix(wall * 0.48, frame_col * 0.72, louver_slat * 0.65);
	}

	// ---------------- 3D Interior Parallax Multi-Color Windows ----------------
	// Unlit glass albedo: rich deep-sea sapphire coating in V5 Upper City, dark smoky glass in V4 Lower City
	vec3 unlit_glass = mix(vec3(0.020, 0.028, 0.042), vec3(0.010, 0.026, 0.072), is_up);
	vec3 room_glow = vec3(0.0);
	float lit = 0.0;
	float inten = 0.0;
	vec3 wcol = vec3(0.68, 0.85, 1.00);
	if (fade < 0.995) {
		float office_w = (is_up > 0.5) ? 2.0 : 1.0;
		vec2 oid = vec2(floor(id.x / office_w), id.y);
		float r = h12(oid + vec2(seed * 91.7, seed * 37.1));
		float floor_on = step(0.12, h11(id.y * 1.31 + seed * 13.7));
		float office_lit = step(1.0 - lit_ratio2, r) * floor_on;
		float cell_on = step(0.14, h12(id * 1.93 + seed * 23.0));
		lit = office_lit * cell_on * (1.0 - mech_row);

		inten = (0.50 + 0.55 * h11(r * 37.0 + seed * 5.0))
			* mix(0.62, 1.0, h12(id * 5.7 + seed * 41.0));
		float curtain = smoothstep(0.45, 0.96, h12(id * 3.7 + seed * 19.0));
		inten *= mix(1.0, 0.45, curtain);

		// Rich diverse interior color palette!
		if (is_up > 0.5) {
			float floor_theme = h11(id.y * 0.83 + seed * 53.0);
			float room_pick = h12(oid * 1.37 + seed * 71.0);
			if (floor_theme > 0.84) {
				wcol = mix(vec3(1.00, 0.78, 0.42), vec3(1.00, 0.88, 0.68), room_pick);
			} else if (floor_theme > 0.70) {
				wcol = mix(vec3(0.14, 0.90, 0.96), vec3(0.38, 0.96, 0.86), room_pick);
			} else if (floor_theme > 0.58) {
				wcol = mix(vec3(1.00, 0.28, 0.68), vec3(0.68, 0.36, 1.00), room_pick);
			} else {
				wcol = room_pick < 0.48 ? vec3(0.68, 0.85, 1.00)
					: (room_pick < 0.78 ? vec3(0.30, 0.64, 1.00) : vec3(0.98, 0.82, 0.56));
			}
		} else {
			float room_pick = h12(oid * 1.37 + seed * 71.0);
			wcol = room_pick < 0.56 ? vec3(1.00, 0.66, 0.32)
				: (room_pick < 0.82 ? vec3(0.68, 0.84, 0.98) : vec3(1.00, 0.46, 0.16));
			if (id.y < 2.5 && h11(seed * 67.0) > 0.62) {
				wcol = vec3(1.00, 0.44, 0.12);
				lit = max(lit, step(0.35, h12(id + seed * 9.0)) * (1.0 - mech_row));
			}
		}

		vec2 wuv = vec2(
			clamp((f.x - lo.x) / max(hi.x - lo.x, 0.001), 0.0, 1.0),
			clamp((f.y - lo.y) / max(hi.y - lo.y, 0.001), 0.0, 1.0));

		// True 3D Parallax Room Ray-Offset using camera direction in wall plane
		vec3 view_dir = normalize(v_cam_pos - v_world);
		vec3 t_wall = abs(v_wn.y) < 0.85 ? normalize(cross(vec3(0.0, 1.0, 0.0), v_wn)) : vec3(1.0, 0.0, 0.0);
		float vn = max(abs(dot(view_dir, v_wn)), 0.22);
		vec2 par_shift = vec2(dot(view_dir, t_wall), view_dir.y) / vn * 0.28;
		vec2 puv = clamp(wuv - par_shift, vec2(0.0), vec2(1.0));

		float ceil_grid = smoothstep(0.58, 0.96, puv.y) * (0.75 + 0.25 * sin(puv.x * 12.56));
		float partition = 1.0 - smoothstep(0.02, 0.05, abs(puv.x - (0.35 + 0.35 * h12(oid + 5.1))));
		float desk = smoothstep(0.0, 0.24, puv.y) * (1.0 - smoothstep(0.24, 0.34, puv.y));
		float blind_has = step(0.64, h12(id * 2.11 + seed * 3.0));
		float blind_drop = smoothstep(0.35 + 0.45 * h12(id + 9.3), 1.0, wuv.y);
		float slats = 0.55 + 0.45 * sin(wuv.y * 44.0);
		float blind_atten = mix(1.0, mix(1.0, 0.48 * slats, blind_drop), blind_has);

		vec2 pane_pixel = pixel / max(hi - lo, vec2(0.001));
		float sub_mull = interval_coverage(wuv.x, 0.491, 0.509, pane_pixel.x) * detail;
		float sub_trans = interval_coverage(wuv.y, 0.653, 0.667, pane_pixel.y) * detail;

		float room_lum = (0.48 + 0.72 * ceil_grid) * (1.0 - partition * 0.42) * (1.0 - desk * 0.48);
		room_lum = mix(room_lum, 0.82, fade);
		room_glow = wcol * lit * inten * inside * room_lum * blind_atten
			* (1.0 - sub_mull * 0.65) * (1.0 - sub_trans * 0.45);
	}
	vec3 lit_glass_tint = mix(unlit_glass, wcol * 0.14, lit);
	alb = mix(wall, lit_glass_tint, win * 0.94);

	// Strict PBR: ONLY lit windows emit interior light! Unlit glass & walls emit 0!
	vec3 far_glow = vec3(0.0);
	if (fade > 0.001) {
		if (is_up > 0.5) {
			vec2 blk = cell / vec2(2.15, 2.40);
			vec2 blk_uv = fract(blk);
			vec2 blk_px = max(pixel / vec2(2.15, 2.40), vec2(0.001));
			float bx_cov = clamp((blk_uv.x - (0.16 - 0.5 * blk_px.x)) / blk_px.x, 0.0, 1.0)
				- clamp((blk_uv.x - (0.84 - 0.5 * blk_px.x)) / blk_px.x, 0.0, 1.0);
			float by_cov = clamp((blk_uv.y - (0.40 - 0.5 * blk_px.y)) / blk_px.y, 0.0, 1.0)
				- clamp((blk_uv.y - (0.60 - 0.5 * blk_px.y)) / blk_px.y, 0.0, 1.0);
			float blk_seed = h11(dot(floor(blk), vec2(127.1, 311.7)) + seed * 23.0);
			float blk_resolved = 1.0 - smoothstep(0.25, 0.72, max(blk_px.x, blk_px.y));
			float blk_lit = bx_cov * by_cov * step(0.46, blk_seed) * (0.45 + 0.55 * fract(blk_seed * 7.3));
			vec3 upper_blk_col = mix(vec3(0.32, 0.48, 0.80), vec3(0.64, 0.54, 0.38), step(0.76, fract(blk_seed * 13.7)));
			far_glow = mix(vec3(0.012, 0.016, 0.024), upper_blk_col * blk_lit * 0.14, blk_resolved) * emissive_boost;
		} else {
			far_glow = vec3(0.86, 0.62, 0.43) * (open.x * (hi.y - lo.y) * lit_ratio2 * 0.39) * 1.45 * emissive_boost;
		}
	}
	emis = mix(room_glow * 1.45 * emissive_boost, far_glow, fade);

	// Subtle light bounce onto the immediate window sill of LIT windows only
	if (detail > 0.001 && lit > 0.001) {
		float halo = exp(-max(max(d.x, d.y), 0.0) / max(px * 5.0, 0.018))
			* (1.0 - win) * step(0.0, max(d.x, d.y)) * detail;
		emis += wcol * lit * inten * halo * 0.28 * emissive_boost;
	}

	// ---------------- V5 Upper City Diverse Flowing Neon Facade Themes ----------------
	float is_vert_face = 1.0 - smoothstep(0.25, 0.55, abs(v_wn.y));
	if (is_up > 0.5 && is_vert_face > 0.25) {
		int theme = int(floor(h11(seed * 31.7) * 5.0));
		float pal_pick = h11(seed * 19.1);
		vec3 col1 = pal_pick < 0.34 ? vec3(0.14, 0.86, 1.00)
			: (pal_pick < 0.67 ? vec3(1.00, 0.24, 0.66) : vec3(1.00, 0.76, 0.34));
		vec3 col2 = pal_pick < 0.34 ? vec3(1.00, 0.76, 0.34)
			: (pal_pick < 0.67 ? vec3(0.18, 0.78, 1.00) : vec3(0.96, 0.28, 0.70));
		vec3 hot_white = vec3(0.94, 0.97, 1.00);

		// Theme 0 & 3: High-speed vertical comet-chasing LED channels recessed in mullion grooves
		if (theme == 0 || theme == 3) {
			float v_sp = bay.x * floor(4.0 + 3.0 * h11(seed * 11.3));
			float v_idx = floor(uv.x / v_sp);
			float v_keep = step(0.42, h11(v_idx * 1.7 + seed * 5.0));
			float vx = (fract(uv.x / v_sp) - 0.5) * v_sp;
			float v_line = interval_coverage(vx, -0.075, 0.075, pixel.x * bay.x) * v_keep;
			float dir_s = (mod(v_idx, 2.0) < 0.5) ? -1.0 : 1.0;
			float c_phase = fract(uv.y / 44.0 + dir_s * TIME * 0.58 + h11(v_idx + seed * 9.0));
			float comet = pow(smoothstep(0.15, 0.98, c_phase), 3.5) * smoothstep(1.0, 0.94, c_phase);
			float base_glow = 0.16 + 0.84 * comet;
			vec3 c_col = mix(col1, hot_white, comet * 0.55);
			emis += c_col * v_line * base_glow * 2.35 * emissive_boost;
		}
		// Theme 1 & 3: Horizontal flowing wave / equalizer spectrum belts on setback & sky-lobby bands
		if (theme == 1 || theme == 3) {
			float h_sp = bay.y * floor(5.0 + 3.0 * h11(seed * 29.7));
			float h_idx = floor(uv.y / h_sp);
			float h_keep = step(0.38, h11(h_idx * 2.3 + seed * 9.0)) * step(2.0, id.y);
			float hy = (fract(uv.y / h_sp + 0.46) - 0.5) * h_sp;
			float h_line = interval_coverage(hy, -0.09, 0.09, pixel.y * bay.y) * h_keep;
			float wave = 0.25 + 0.75 * pow(0.5 + 0.5 * sin(uv.x * 0.28 - TIME * 3.8 + h_idx * 2.1), 2.5);
			vec3 w_col = mix(col1, col2, 0.5 + 0.5 * sin(uv.x * 0.12 + TIME * 1.6));
			emis += mix(w_col, hot_white, wave * 0.35) * h_line * wave * 2.15 * emissive_boost;
		}
		// Theme 2: Diagonal / helical cross-diagrid flowing light rails
		if (theme == 2) {
			float d_sp = 14.0 + 6.0 * h11(seed * 17.7);
			float diag_a = uv.x + uv.y * 0.58;
			float diag_b = uv.x - uv.y * 0.58;
			float da = (fract(diag_a / d_sp + seed) - 0.5) * d_sp;
			float db = (fract(diag_b / d_sp + seed * 1.7) - 0.5) * d_sp;
			float d_line_a = interval_coverage(da, -0.095, 0.095, fwidth(diag_a));
			float d_line_b = interval_coverage(db, -0.095, 0.095, fwidth(diag_b));
			float pulse_a = 0.22 + 0.78 * pow(0.5 + 0.5 * sin(uv.y * 0.20 - TIME * 4.2 + seed * 13.0), 3.0);
			float pulse_b = 0.22 + 0.78 * pow(0.5 + 0.5 * sin(uv.y * 0.20 + TIME * 3.6 + seed * 7.0), 3.0);
			emis += (col1 * d_line_a * pulse_a + col2 * d_line_b * pulse_b * 0.85) * 1.95 * emissive_boost;
		}
		// Theme 4: Architectural mid-height animated cyber spectrum curtain zone (8 storeys tall)
		if (theme == 4 && fade < 0.995) {
			float zone_center = 42.0 + 48.0 * h11(seed * 43.1);
			float in_zone = smoothstep(zone_center - 14.0, zone_center - 11.0, uv.y)
				* (1.0 - smoothstep(zone_center + 11.0, zone_center + 14.0, uv.y));
			if (in_zone > 0.01) {
				float col_id = floor(uv.x / (bay.x * 0.5));
				float bar_h = 0.30 + 0.65 * (0.5 + 0.5 * sin(col_id * 0.75 + TIME * 3.4 + sin(col_id * 0.22 - TIME * 1.7) * 2.0));
				float z_uv_y = clamp((uv.y - (zone_center - 12.5)) / 25.0, 0.0, 1.0);
				float eq_on = smoothstep(bar_h + 0.04, bar_h - 0.04, abs(z_uv_y - 0.5) * 2.0);
				vec3 eq_col = mix(col1, col2, z_uv_y);
				float eq_mix = in_zone * 0.88 * (1.0 - fade);
				emis = mix(emis, eq_col * eq_on * win * 2.25 * emissive_boost, eq_mix);
			}
		}
	}

	// Height relief & PBR outputs
	hgt = win * -0.075 + border * 0.022 + v_mullion * mix(0.012, 0.045, is_up)
		+ sill_band * 0.080 + floor_line * 0.028 - mech_row * louver_slat * 0.030;
	float frame_mask = clamp(border + v_mullion * is_up + sill_band + floor_line * is_up + mech_row * 0.7, 0.0, 1.0) * (1.0 - win);
	float lower_r = mix(wall_r * mix(1.0, 0.65, wetness), 0.14, win);
	float upper_r = mix(mix(0.22, 0.19, frame_mask), 0.085, win);
	rough = clamp(mix(lower_r, mix(upper_r, 0.14, fade), is_up), 0.06, 0.95);
	spec = mix(mix(0.32, 0.62, win), mix(0.68, 0.90, win), is_up);
	metal_out = mix(mix((tex_kind == 1) ? 0.52 : 0.04, 0.12, win), mix(0.76, 0.34, win), is_up);
	glass_m = win;
}

// --------------------------------------------------------------- billboards

void billboard_surface(vec2 uv, float seed, vec3 tint, float n_up,
		out vec3 alb, out vec3 emis, out float rough, out float metal_out, out float hgt) {
	vec2 p0 = uv;
	if (p0.x > 1.5 || p0.y > 1.5 || p0.x < -0.1 || p0.y < -0.1) {
		p0 = fract(p0 / vec2(14.0, 8.0));
	}
	uv = p0;
	vec2 b = min(uv, vec2(1.0) - uv);
	float edge = min(b.x, b.y);
	float frame = 1.0 - smoothstep(0.045, 0.068, edge);
	float bezel_led = smoothstep(0.042, 0.052, edge) * (1.0 - smoothstep(0.062, 0.074, edge));
	float panel = (1.0 - smoothstep(0.068, 0.095, edge)) * (1.0 - step(0.75, abs(n_up)));
	vec2 p = uv;

	// High-contrast animated cyber-billboard graphics (scrolling ticker + emblem + flowing border)
	int layout = int(floor(h11(seed * 23.3) * 3.0));
	vec3 pri = (tint.r + tint.g + tint.b > 0.25) ? tint : mix(neon_a, neon_b, step(0.5, h11(seed * 7.0)));
	vec3 sec = mix(neon_c, vec3(0.16, 0.86, 1.00), step(0.5, h11(seed * 13.0)));
	vec3 bg = mix(vec3(0.015, 0.032, 0.095), vec3(0.075, 0.025, 0.140), p.y);

	float scan = 0.86 + 0.14 * sin(p.y * 190.0 - TIME * 6.0 + seed * 7.0);
	float sweep = exp(-pow(fract(p.x * 0.55 + p.y * 0.30 - TIME * 0.18 + seed) - 0.5, 2.0) * 32.0);
	// Scrolling bottom ticker
	float in_ticker = step(0.08, p.y) * step(p.y, 0.20);
	float tick_blocks = step(0.46, h12(floor(vec2(p.x * 18.0 + TIME * 2.4, p.y * 24.0)) + seed * 11.0)) * in_ticker;

	vec3 graphic = bg * 0.75;
	if (layout == 0) {
		float ring = 1.0 - smoothstep(0.014, 0.036, abs(length((p - vec2(0.32, 0.56)) * vec2(1.0, 1.35)) - 0.20));
		float core_d = 1.0 - smoothstep(0.06, 0.09, length((p - vec2(0.32, 0.56)) * vec2(1.0, 1.35)));
		float hdr_bars = step(0.52, p.x) * step(p.x, 0.88) * step(0.38, p.y) * step(p.y, 0.78)
			* step(0.42, sin(p.y * 38.0) * 0.5 + 0.5);
		graphic += pri * (ring * 1.25 + hdr_bars * 0.95) + sec * (core_d * 1.15 + tick_blocks * 1.10);
	} else if (layout == 1) {
		float chevron = 1.0 - smoothstep(0.03, 0.08, abs(fract(p.x * 3.0 - abs(p.y - 0.56) * 1.8 - TIME * 0.45) - 0.5));
		chevron *= step(0.26, p.y) * step(p.y, 0.86);
		graphic += mix(pri, sec, p.x) * chevron * 1.15 + sec * tick_blocks * 1.10;
	} else {
		float col_x = floor(p.x * 20.0);
		float eq_h = 0.24 + 0.52 * (0.5 + 0.5 * sin(col_x * 0.8 + TIME * 4.2 + seed * 9.0));
		float eq = step(0.24, p.y) * step(p.y, 0.24 + eq_h) * step(0.18, fract(p.x * 20.0));
		graphic += mix(pri, sec, (p.y - 0.24) / 0.65) * eq * 1.25 + pri * tick_blocks * 1.05;
	}
	graphic += vec3(0.85, 0.94, 1.0) * sweep * 0.35;
	graphic *= scan;

	float border_flow = 0.45 + 0.55 * sin((p.x + p.y) * 12.0 - TIME * 4.5 + seed * 15.0);
	emis = (graphic * panel * 1.55 + pri * bezel_led * border_flow * 1.85) * emissive_boost;
	alb = mix(vec3(0.16, 0.18, 0.22), graphic * 0.18, panel);
	alb = mix(alb, vec3(0.24, 0.26, 0.32), frame);
	rough = mix(0.36, 0.11, panel);
	metal_out = mix(0.68, 0.12, panel);
	hgt = frame * 0.08 + panel * 0.02;
}

// ------------------------------------------------------------------- ground

void ground_surface(vec2 p, float seed, vec3 tint, out vec3 alb, out vec3 emis,
		out float rough, out float spec, out float hgt) {
	float is_up = step(0.5, upper_mode);
	vec2 pxw = fwidth(p);
	float fwp = max(pxw.x, pxw.y);
	float detail_vis = 1.0 - smoothstep(0.18, 0.85, fwp);

	if (is_up < 0.5) {
		// V4 Lower City ground (preserved verbatim)
		float patch = fbm3(p * 0.055 + vec2(seed * 13.0, seed * 7.0));
		float gravel = fbm(p * 1.7 + seed * 31.0);
		vec2 tile = p / vec2(3.0, 3.0);
		vec2 tf = abs(fract(tile) - 0.5);
		float joint = 1.0 - smoothstep(0.0, 0.026, min(0.5 - tf.x, 0.5 - tf.y));
		float asphalt = smoothstep(0.32, 0.68, patch);
		vec3 pav = vec3(0.14, 0.14, 0.16);
		vec3 asph = vec3(0.075, 0.080, 0.092);
		alb = mix(pav, asph, asphalt) * tint;
		alb *= 0.80 + gravel * 0.32;
		alb *= 1.0 - joint * 0.36;

		float pud = smoothstep(0.52, 0.70, fbm3(p * 0.12 + vec2(seed * 5.0, 1.7)) + 0.10 * fbm(p * 0.7));
		alb = alb * (1.0 - pud * 0.38) * (1.0 - wetness * 0.24);

		vec2 rc = fract(p / 3.1 + 0.5) - 0.5;
		vec2 ripple_cell = floor(p / 3.1 + 0.5);
		float rip_phase = fract(TIME * 0.55 + h12(ripple_cell + seed * 7.0));
		float ring = smoothstep(0.045, 0.0, abs(length(rc) - rip_phase * 0.46)) * (1.0 - rip_phase) * pud;

		vec2 mc = fract(p / 19.0 + 0.5) - 0.5;
		float manhole = 1.0 - smoothstep(0.035, 0.052, length(mc));
		alb = mix(alb, vec3(0.08, 0.09, 0.10), manhole);

		vec2 pc = floor(p / 42.0);
		float ph = h12(pc + seed * 3.7);
		vec2 pf = fract(p / 42.0) - 0.5;
		vec2 wobble = vec2(h12(pc + 1.7), h12(pc + 9.1)) - 0.5;
		float dist2 = dot((pf - wobble * 0.36) * vec2(1.0, 1.55), (pf - wobble * 0.36) * vec2(1.0, 1.55));
		float pool = exp(-dist2 * 34.0) * step(0.44, ph);
		vec3 pool_col = mix(neon_a, neon_b, step(0.55, h12(pc + 8.3)));
		pool_col = mix(pool_col, neon_c, step(0.82, h12(pc + 2.2)));
		emis = pool_col * pool * pud * 0.24 * ground_pool_gain * wetness;

		rough = mix(0.76, 0.11, wetness * 0.70 + pud * 0.22);
		rough = mix(rough, 0.035, pud * wetness);
		spec = mix(0.22, 0.55, pud);
		hgt = -joint * 0.018 - pud * 0.035 + ring * 0.006 + manhole * 0.020;
		return;
	}

	// --- V5 Upper City: 250m Chunk-Aligned Street Asphalt vs Polished Granite Plaza/Sidewalk ---
	vec2 cp = p - floor(p / 250.0) * 250.0;
	float d_art_x = min(cp.x, 250.0 - cp.x);
	float d_art_z = min(cp.y, 250.0 - cp.y);
	float d_int_x = min(abs(cp.x - 85.1667), abs(cp.x - 164.8333));
	float d_int_z = min(abs(cp.y - 85.1667), abs(cp.y - 164.8333));

	float road_z = max(1.0 - smoothstep(8.50, 8.85, d_art_x), 1.0 - smoothstep(3.55, 3.85, d_int_x));
	float road_x = max(1.0 - smoothstep(8.50, 8.85, d_art_z), 1.0 - smoothstep(3.55, 3.85, d_int_z));
	float road_m = clamp(max(road_x, road_z), 0.0, 1.0);
	float junc_m = road_x * road_z;

	// 1. Carriageway: fine basalt-sapphire asphalt aggregate + dual tire-track sheen
	float fine_agg = fbm(p * 3.1 + seed * 23.0);
	float micro_agg = vnoise(p * 8.4 + seed * 11.0);
	vec3 asph_col = vec3(0.068, 0.082, 0.116) * (0.80 + 0.30 * fine_agg + 0.10 * micro_agg);
	float rut_z = pow(0.5 + 0.5 * cos(d_art_x * 2.35), 3.0) * step(d_art_x, 8.2)
		+ pow(0.5 + 0.5 * cos(d_int_x * 2.85), 3.0) * step(d_int_x, 3.3);
	float rut_x = pow(0.5 + 0.5 * cos(d_art_z * 2.35), 3.0) * step(d_art_z, 8.2)
		+ pow(0.5 + 0.5 * cos(d_int_z * 2.85), 3.0) * step(d_int_z, 3.3);
	float rut = clamp(rut_z * road_z + rut_x * road_x, 0.0, 1.0) * (1.0 - junc_m * 0.72);
	asph_col *= 1.0 - rut * 0.15;

	// 2. Sidewalk / Plaza: 4.5m polished deep-sea grey granite slabs + 13.5m champagne-titanium inlays
	vec2 slab_uv = p / 4.5;
	vec2 slab_id = floor(slab_uv);
	vec2 sf = abs(fract(slab_uv) - 0.5);
	float slab_edge_m = min(0.5 - sf.x, 0.5 - sf.y) * 4.5;
	float joint_g = (1.0 - smoothstep(0.0, max(0.045, fwp * 1.4), slab_edge_m)) * detail_vis;
	float slab_var = 0.90 + 0.20 * h12(slab_id + seed * 17.0);
	vec3 gran_col = mix(vec3(0.165, 0.190, 0.252), vec3(0.195, 0.212, 0.268), h12(slab_id + 4.3)) * slab_var;
	gran_col *= 0.92 + 0.16 * fbm3(p * 0.65 + seed * 9.0);

	vec2 inlay_f = abs(fract(p / 13.5) - 0.5) * 13.5;
	float inlay_d = min(6.75 - inlay_f.x, 6.75 - inlay_f.y);
	float inlay = (1.0 - smoothstep(0.0, max(0.055, fwp * 1.5), inlay_d)) * detail_vis * (1.0 - road_m);
	gran_col = mix(gran_col, vec3(0.54, 0.50, 0.42), inlay * 0.85);

	// 3. Curbside storm-drainage gutters, slotted metal grates & utility manholes
	float gut_z = (1.0 - smoothstep(0.0, 0.28, abs(d_art_x - 8.22))) + (1.0 - smoothstep(0.0, 0.24, abs(d_int_x - 3.32)));
	float gut_x = (1.0 - smoothstep(0.0, 0.28, abs(d_art_z - 8.22))) + (1.0 - smoothstep(0.0, 0.24, abs(d_int_z - 3.32)));
	float gutter = clamp(gut_z * (1.0 - road_x) + gut_x * (1.0 - road_z), 0.0, 1.0);
	float grate_pat = step(0.55, sin(p.x * 1.15) * sin(p.y * 1.15)) * (0.45 + 0.55 * step(0.0, sin((p.x + p.y) * 20.0) * detail_vis));
	float grate_m = gutter * grate_pat;

	vec2 mc = fract(p / 22.0 + 0.5) - 0.5;
	float md = length(mc) * 22.0;
	float mh_disc = (1.0 - smoothstep(0.58, 0.66, md)) * road_m;
	float mh_rim = (1.0 - smoothstep(0.0, 0.08, abs(md - 0.58))) * road_m * detail_vis;
	float mh_ribs = (0.5 + 0.5 * sin(mc.x * 220.0) * sin(mc.y * 220.0)) * mh_disc * detail_vis;

	alb = mix(gran_col, asph_col, road_m) * tint;
	alb *= 1.0 - joint_g * (1.0 - road_m) * 0.38;
	alb = mix(alb, vec3(0.14, 0.16, 0.20), gutter * 0.45);
	alb = mix(alb, vec3(0.24, 0.26, 0.31), grate_m * 0.78);
	alb = mix(alb, vec3(0.16, 0.18, 0.22) + vec3(0.14, 0.14, 0.12) * mh_rim, mh_disc);

	// 4. Puddles + dual-frequency rain ripples + capillary wavelets
	float pud_n = fbm3(p * 0.105 + vec2(seed * 5.0, 1.7)) + 0.11 * fbm(p * 0.65) + gutter * 0.16 + rut * 0.08;
	float pud = smoothstep(0.50, 0.69, pud_n);
	alb = alb * (1.0 - pud * 0.36) * (1.0 - wetness * 0.22);

	vec2 rc1 = fract(p / 2.9 + 0.5) - 0.5;
	vec2 rcell1 = floor(p / 2.9 + 0.5);
	float rph1 = fract(TIME * 0.58 + h12(rcell1 + seed * 7.0));
	float ring1 = smoothstep(0.042, 0.0, abs(length(rc1) - rph1 * 0.46)) * (1.0 - rph1);

	vec2 rc2 = fract(p / 1.85 + 0.27) - 0.5;
	vec2 rcell2 = floor(p / 1.85 + 0.27);
	float rph2 = fract(TIME * 0.74 + h12(rcell2 + seed * 19.0));
	float ring2 = smoothstep(0.050, 0.0, abs(length(rc2) - rph2 * 0.44)) * (1.0 - rph2);
	float cap_wave = sin(p.x * 5.2 + p.y * 3.8 - TIME * 2.4) * 0.0025 * pud * detail_vis;
	float ring = (ring1 + ring2 * 0.72) * pud * detail_vis;

	// 5. Layered wet neon puddle reflections (STRICT PBR: zero emission outside wet puddles!)
	vec2 pc = floor(p / 38.0);
	float ph = h12(pc + seed * 3.7);
	vec2 pf = fract(p / 38.0) - 0.5;
	vec2 wobble = vec2(h12(pc + 1.7), h12(pc + 9.1)) - 0.5;
	float dist2 = dot((pf - wobble * 0.34) * vec2(1.0, 1.50), (pf - wobble * 0.34) * vec2(1.0, 1.50));
	float pool_macro = exp(-dist2 * 30.0) * step(0.40, ph);
	vec3 col_macro = mix(neon_a, neon_b, step(0.52, h12(pc + 8.3)));
	col_macro = mix(col_macro, neon_c, step(0.80, h12(pc + 2.2)));

	vec2 sc = floor(p / 15.5);
	vec2 s_frac = fract(p / 15.5) - 0.5;
	vec2 aniso = mix(vec2(1.25, 1.25), (road_z > road_x) ? vec2(2.3, 0.72) : vec2(0.72, 2.3), road_m);
	float s_dist2 = dot(s_frac * aniso, s_frac * aniso);
	float pool_street = exp(-s_dist2 * 26.0) * step(0.48, h12(sc + seed * 13.1));
	vec3 col_street = mix(neon_a, neon_c, step(0.50, h12(sc + 5.7)));
	col_street = mix(col_street, neon_b, step(0.82, h12(sc + 9.9)));

	vec3 refl_glow = col_macro * pool_macro * 0.24 + col_street * pool_street * (0.16 + 0.12 * rut);
	emis = refl_glow * (pud * wetness) * ground_pool_gain;

	float base_rough = mix(0.36, 0.68, road_m);
	base_rough = mix(base_rough, 0.20, rut * 0.65);
	base_rough = mix(base_rough, 0.16, max(inlay, max(grate_m, mh_disc)));
	rough = mix(base_rough, 0.085, wetness * 0.68 + pud * 0.24);
	rough = mix(rough, 0.030, pud * wetness);

	float base_spec = mix(0.42, 0.26, road_m);
	base_spec = max(base_spec, rut * 0.54);
	base_spec = mix(base_spec, 0.76, max(inlay, max(grate_m, mh_disc)));
	spec = mix(base_spec, 0.62, pud);

	hgt = -joint_g * (1.0 - road_m) * 0.020 + inlay * 0.006 - gutter * 0.016 - rut * 0.007
		- pud * 0.032 + ring * 0.0085 + cap_wave + mh_disc * 0.018 + mh_ribs * 0.006;
}

// --------------------------------------------------------------- entry point

void vertex() {
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_local_m = VERTEX * 0.547;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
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
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float style = v_code.x - float(mid) * 16.0;
	float seed = v_code.y;
	if (force_mat >= 0) { mid = force_mat; }
	vec3 tint = (v_color.r + v_color.g + v_color.b < 0.001) ? vec3(1.0) : v_color.rgb;
	float is_up = step(0.5, upper_mode);
	vec3 N = normalize(v_wn);
	vec3 alb = vec3(0.18);
	vec3 emis = vec3(0.0);
	float rough = 0.60;
	float metal = 0.05;
	float spec = 0.40;
	if (mid <= 2) {
		int st = (mid == 2) ? ((style > 4.5) ? 1 : 0) : int(style + 0.5);
		vec2 bay = (is_up > 0.5) ? ((st == 1) ? vec2(1.85, 4.0) : vec2(2.35, 3.95)) : ((st == 0) ? vec2(2.85, 3.55) : vec2(2.45, 3.65));
		vec2 open = (is_up > 0.5) ? vec2(0.84, 0.80) : vec2(0.54, 0.50);
		float sill_r = (is_up > 0.5) ? 0.09 : 0.18;
		vec2 cell = v_uv / bay;
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		float mech_p = floor(8.0 + 4.0 * h11(seed * 21.3));
		float mech_row = step(abs(mod(id.y + floor(seed * 7.0), mech_p) - 4.0), 0.45) * step(2.5, id.y);
		vec2 lo = vec2(0.5 - open.x * 0.5, sill_r);
		vec2 hi = vec2(0.5 + open.x * 0.5, min(sill_r + open.y, 0.95));
		float win = step(lo.x, f.x) * step(f.x, hi.x) * step(lo.y, f.y) * step(f.y, hi.y) * (1.0 - mech_row);
		vec3 wall_t = texture(tex_concrete_a, v_uv * 0.25 + vec2(seed * 3.0, seed * 7.0)).rgb;
		vec3 wall_c = (is_up > 0.5)
			? mix(vec3(0.016, 0.030, 0.072), vec3(0.11, 0.12, 0.15), mech_row * 0.8 + (1.0 - win) * 0.5) * (0.85 + 0.30 * wall_t.g)
			: wall_t * ((mid == 1) ? vec3(0.32, 0.18, 0.15) : mix(vec3(0.28, 0.29, 0.32), tint * 0.65, 0.45)) * (1.0 - wetness * 0.18);
		float office_w = (is_up > 0.5) ? 2.0 : 1.0;
		vec2 oid = vec2(floor(id.x / office_w), id.y);
		float r = h12(oid + vec2(seed * 91.7, seed * 37.1));
		float lit_thr = (is_up > 0.5) ? 0.68 : 0.74;
		float lit = step(lit_thr, r) * step(0.14, h12(id * 1.93 + seed * 23.0)) * win;
		float rp = h12(oid * 1.37 + seed * 71.0);
		vec3 wcol = (is_up > 0.5)
			? ((rp < 0.48) ? vec3(0.68, 0.85, 1.00) : ((rp < 0.78) ? vec3(0.26, 0.74, 1.00) : vec3(1.00, 0.80, 0.52)))
			: ((rp < 0.58) ? vec3(1.00, 0.66, 0.32) : ((rp < 0.84) ? vec3(0.68, 0.84, 0.98) : vec3(1.00, 0.46, 0.16)));
		float wy = clamp((f.y - lo.y) / max(hi.y - lo.y, 0.01), 0.0, 1.0);
		vec3 unlit_g = mix(vec3(0.020, 0.028, 0.044), vec3(0.012, 0.030, 0.078), is_up);
		alb = mix(wall_c, mix(unlit_g, wcol * 0.16, lit), win * 0.94);
		emis = wcol * (lit * (0.45 + 0.65 * wy) * (0.55 + 0.45 * r) * 1.35 * emissive_boost);
		if (is_up > 0.5 && abs(N.y) < 0.45) {
			float pp = h11(seed * 19.1);
			vec3 nc = (pp < 0.34) ? neon_a : ((pp < 0.67) ? neon_b : neon_c);
			float v_sp = bay.x * 5.0;
			float v_idx = floor(v_uv.x / v_sp);
			float v_line = step(abs(fract(v_uv.x / v_sp) - 0.5) * v_sp, 0.085) * step(0.45, h11(v_idx * 1.7 + seed * 5.0));
			float c_ph = fract(v_uv.y / 44.0 + TIME * 0.55 + h11(v_idx + seed * 9.0));
			float comet = c_ph * c_ph * c_ph;
			emis += nc * (v_line * (0.20 + 0.80 * comet) * 2.1 * emissive_boost);
		}
		if (win > 0.5) {
			vec3 vd = normalize(v_cam_pos - v_world);
			float om = 1.0 - clamp(abs(dot(N, vd)), 0.0, 1.0);
			alb += vec3(0.06, 0.14, 0.34) * (om * om * om * 0.55);
		}
		rough = mix(0.65, 0.09, win);
		metal = mix(0.18, 0.45, win);
		spec = mix(0.38, 0.82, win);
	} else if (mid == 3) {
		vec3 ct = texture(tex_concrete_a, v_uv * 0.25 + vec2(seed * 3.0, seed * 9.0)).rgb;
		alb = ct * mix(vec3(0.32, 0.32, 0.36), vec3(0.16, 0.18, 0.24), is_up) * (1.0 - wetness * 0.16);
		rough = 0.58;
	} else if (mid == 4) {
		vec3 mt = texture(tex_metal_a, v_uv * 0.5 + vec2(seed * 5.0, seed * 3.0)).rgb;
		alb = mt * mix(vec3(0.34, 0.36, 0.40), vec3(0.26, 0.26, 0.26), is_up);
		metal = 0.72; rough = 0.32;
	} else if (mid == 5) {
		vec3 rt = texture(tex_roof_a, v_uv * 0.16 + vec2(seed * 2.0, seed * 6.0)).rgb;
		alb = rt * mix(vec3(0.60, 0.62, 0.66), tint, 0.40) * (1.0 - wetness * 0.22);
		rough = 0.36;
	} else if (mid == 6) {
		vec3 c = (tint.r + tint.g + tint.b < 0.08) ? mix(neon_a, neon_b, h11(seed * 3.0)) : tint;
		float fl = 0.65 + 0.70 * abs(fract(v_uv.y * 0.05 - TIME * 0.65 + seed) * 2.0 - 1.0);
		alb = c * 0.12;
		emis = c * (2.15 * fl * emissive_boost);
		rough = 0.22;
	} else if (mid == 7) {
		vec2 p0 = (v_uv.x > 1.5 || v_uv.y > 1.5 || v_uv.x < -0.1 || v_uv.y < -0.1) ? fract(v_uv / vec2(14.0, 8.0)) : v_uv;
		float edge = min(min(p0.x, 1.0 - p0.x), min(p0.y, 1.0 - p0.y));
		float panel = step(0.075, edge) * (1.0 - step(0.75, abs(N.y)));
		vec3 pri = (tint.r + tint.g + tint.b > 0.25) ? tint : mix(neon_a, neon_b, step(0.5, h11(seed * 7.0)));
		vec3 sec = mix(neon_c, vec3(0.16, 0.86, 1.00), step(0.5, h11(seed * 13.0)));
		float glyph = step(0.48, h12(floor(p0 * vec2(16.0, 10.0)) + seed * 11.0));
		vec3 gcol = mix(vec3(0.02, 0.04, 0.11), mix(pri, sec, p0.x), glyph * 0.85 + 0.15);
		alb = mix(vec3(0.20, 0.22, 0.28), gcol * 0.18, panel);
		emis = gcol * (panel * 1.55 * emissive_boost);
		rough = mix(0.40, 0.12, panel);
	} else {
		vec2 cp = v_uv - floor(v_uv / 250.0) * 250.0;
		float dx = min(min(cp.x, 250.0 - cp.x), min(abs(cp.x - 85.17), abs(cp.x - 164.83)));
		float dz = min(min(cp.y, 250.0 - cp.y), min(abs(cp.y - 85.17), abs(cp.y - 164.83)));
		float road = max(step(dx, 6.2), step(dz, 6.2)) * is_up;
		vec2 pc = floor(v_uv / 38.0);
		vec2 pf = fract(v_uv / 38.0) - 0.5;
		float d2 = dot(pf, pf);
		float pool = max(0.0, 1.0 - d2 * 9.0);
		pool = pool * pool * step(0.42, h12(pc + seed * 3.7));
		vec3 pcol = mix(neon_a, neon_b, step(0.52, h12(pc + 8.3)));
		alb = mix(vec3(0.12, 0.14, 0.19), vec3(0.065, 0.078, 0.105), road) * tint * (1.0 - wetness * 0.22);
		emis = pcol * (pool * 0.20 * wetness * ground_pool_gain);
		rough = mix(0.28, 0.08, pool);
	}
	ALBEDO = sw_storm_shade(max(alb, vec3(0.0)), max(emis * mix(1.0, 0.95, far_lod), vec3(0.0)), N, v_world, v_cam_pos, clamp(rough, 0.04, 0.98), metal);
#else
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float style = v_code.x - float(mid) * 16.0;
	float seed = v_code.y;
	if (force_mat >= 0) {
		mid = force_mat;
	}
	vec3 tint = v_color.rgb;
	if (tint.r + tint.g + tint.b < 0.001) {
		tint = vec3(1.0);
	}
	float is_up = step(0.5, upper_mode);
	vec3 N = normalize(v_wn);
	vec3 alb = vec3(0.32);
	vec3 emis = vec3(0.0);
	float rough = 0.65;
	float spec = 0.35;
	float hgt = 0.0;
	float metal = 0.04;
	float glass_m = 0.0;
	vec2 bay = vec2(2.4, 3.9);
	vec3 wn = N;

	float cam_d_u = length(v_world - v_cam_pos);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	bool near_norm = false;
#else
	bool near_norm = cam_d_u < 360.0;
#endif

	if (mid <= 1) {
		facade_surface(v_uv, int(style + 0.5), mid, seed, tint, alb, emis, rough, spec, metal, hgt, glass_m, bay);
		if (near_norm) {
			vec2 tuv = v_uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
			vec3 tn = ((is_up > 0.5) ? texture(tex_glass_n, tuv).rgb : texture(tex_concrete_n, tuv).rgb) * 2.0 - 1.0;
			wn = normal_tex_world(N, v_local_m, tuv, tn);
			wn = bump_map(wn, v_local_m, hgt, mix(1.85, 1.25, is_up));
		}
	} else if (mid == 2) {
		int st = (style > 4.5) ? 1 : 0;
		facade_surface(v_uv, st, 2, seed, tint, alb, emis, rough, spec, metal, hgt, glass_m, bay);
		rough = mix(rough, 0.08, glass_m * 0.65);
		spec = max(spec, 0.78);
		if (near_norm) {
			vec2 tuv = v_uv / 4.0 + vec2(seed * 11.0, seed * 7.0);
			vec3 tn = texture(tex_glass_n, tuv).rgb * 2.0 - 1.0;
			wn = normal_tex_world(N, v_local_m, tuv, tn);
			wn = bump_map(wn, v_local_m, hgt, 1.15);
		}
	} else if (mid == 3) {
		// Raw architectural concrete (V4 poured concrete / V5 light limestone-basalt plinths). EMISSION = 0!
		vec2 tuv = v_uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
		vec3 c_tex = texture(tex_concrete_a, tuv).rgb;
		rough = texture(tex_concrete_r, tuv).r;
		vec3 base_c = mix(c_tex * mix(vec3(0.34, 0.34, 0.37), tint * 0.68, 0.50),
			c_tex * mix(vec3(0.16, 0.18, 0.24), tint * 0.36, 0.40), is_up);
		if (near_norm) {
			vec3 tn = texture(tex_concrete_n, tuv).rgb * 2.0 - 1.0;
			float streak = smoothstep(0.52, 0.94, vnoise(vec2(v_uv.x * 1.3 + seed * 13.0, v_uv.y * 0.10)));
			alb = base_c * (0.88 + 0.24 * fbm(v_uv * 0.65 + seed * 8.0));
			alb *= (1.0 - streak * mix(0.28, 0.12, is_up)) * (1.0 - wetness * 0.16);
			hgt = (tn.x + tn.y) * 0.014;
			wn = normal_tex_world(N, v_local_m, tuv, tn);
			wn = bump_map(wn, v_local_m, hgt, 2.3);
		} else {
			alb = base_c * (1.0 - wetness * 0.16);
		}
		rough = clamp(rough * mix(1.0, 0.66, wetness), 0.34, 0.94);
		metal = 0.03;
		spec = 0.28;
		emis = vec3(0.0);
	} else if (mid == 4) {
		// Structural metal: V4 black-iron armor & weathered steel vs V5 champagne-titanium silver! EMISSION = 0!
		vec2 tuv = v_uv / 2.0 + vec2(seed * 5.0, seed * 3.0);
		vec3 m_tex = texture(tex_metal_a, tuv).rgb;
		rough = texture(tex_metal_r, tuv).r;
		vec3 v4_iron = m_tex * mix(vec3(0.36, 0.38, 0.42), tint * 1.15, 0.55);
		if (near_norm && is_up < 0.5) {
			float rust = smoothstep(0.58, 0.95, vnoise(vec2(v_uv.x * 2.2 + seed * 17.0, v_uv.y * 0.4)));
			v4_iron = mix(v4_iron, vec3(0.34, 0.18, 0.12), rust * 0.28);
		}
		vec3 v5_titanium = m_tex * mix(vec3(0.26, 0.26, 0.25), tint * 0.45, 0.35);
		alb = mix(v4_iron, v5_titanium, is_up) * (1.0 - wetness * 0.12);
		if (near_norm) {
			vec3 tn = texture(tex_metal_n, tuv).rgb * 2.0 - 1.0;
			hgt = (tn.x + tn.y) * 0.010;
			wn = normal_tex_world(N, v_local_m, tuv, tn);
			wn = bump_map(wn, v_local_m, hgt, 1.5);
		}
		metal = mix(0.62, 0.80, is_up);
		rough = clamp(mix(rough * 1.05, rough * 0.72, is_up) * mix(1.0, 0.72, wetness), 0.14, 0.68);
		spec = mix(0.45, 0.78, is_up);
		emis = vec3(0.0);
	} else if (mid == 5) {
		// Wet rooftop membrane & rain puddles. EMISSION = 0!
		vec2 tuv = v_uv / 6.0 + vec2(seed * 2.0, seed * 6.0);
		alb = texture(tex_roof_a, tuv).rgb * mix(vec3(0.75, 0.76, 0.80), tint, 0.45);
		rough = texture(tex_roof_r, tuv).r;
		float pud = near_norm ? smoothstep(0.50, 0.76, fbm3(v_uv * 0.16 + seed * 9.0)) : 0.25;
		alb = alb * (1.0 - pud * 0.40) * (1.0 - wetness * 0.20);
		rough = mix(rough, 0.045, pud * wetness);
		if (near_norm) {
			vec3 tn = texture(tex_roof_n, tuv).rgb * 2.0 - 1.0;
			hgt = (tn.x + tn.y) * 0.020 - pud * 0.03;
			wn = normal_tex_world(N, v_local_m, tuv, tn);
			wn = bump_map(wn, v_local_m, hgt, 2.4);
		}
		metal = 0.05;
		spec = mix(0.28, 0.65, pud);
		emis = vec3(0.0);
	} else if (mid == 6) {
		// Active neon strips, furnace throats & flowing architectural light tubes (BOTH Lower & Upper City!)
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.08) {
			c = mix(neon_a, neon_b, h11(seed * 3.0));
		}
		float pulse = 0.88 + 0.12 * sin(TIME * 2.2 + seed * 31.0);
		// TIME-driven flowing comet pulse along both vertical & horizontal strip UVs
		float flow_v = pow(0.5 + 0.5 * sin(v_uv.y * 0.32 - TIME * 4.4 + seed * 19.0), 2.5);
		float flow_h = pow(0.5 + 0.5 * sin(v_uv.x * 0.32 - TIME * 3.8 + seed * 11.0), 2.5);
		float flow = mix(0.55, 1.35, max(flow_v, flow_h));
		vec3 hot = mix(c, vec3(1.0, 0.97, 0.93), 0.52);
		alb = c * 0.12;
		float tube_near = 1.0 - smoothstep(650.0, 1800.0, cam_d_u);
		emis = (c * 1.95 + hot * 0.95 * max(flow_v, flow_h)) * pulse * flow * emissive_boost
			* max(tube_near, 0.18);
		rough = 0.22;
		spec = 0.55;
		metal = 0.0;
		wn = N;
	} else if (mid == 7) {
		float up = abs(dot(N, vec3(0.0, 1.0, 0.0)));
		billboard_surface(v_uv, seed, tint, up, alb, emis, rough, metal, hgt);
		spec = 0.50;
		if (near_norm) {
			wn = bump_map(N, v_local_m, hgt, 1.5);
		}
	} else {
		ground_surface(v_uv, seed, tint, alb, emis, rough, spec, hgt);
		metal = 0.02;
		if (near_norm) {
			wn = bump_map(N, v_local_m, hgt, 2.2);
		}
	}

	// Apply per-pane micro-tilt reflection ONLY to curtain-wall glass panes (zero flat wall glow!)
	if (mid <= 2 && glass_m > 0.05) {
		vec3 g_refl = fake_glass_reflection(wn, v_world, v_cam_pos, v_uv, bay, seed, glass_m, near_norm);
		alb += g_refl * glass_m * mix(0.22, 0.12, is_up);
	}

	ALBEDO = max(alb, vec3(0.0));
	ROUGHNESS = clamp(rough, 0.04, 0.98);
	SPECULAR = clamp(spec, 0.0, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	EMISSION = max(emis * mix(1.0, 0.95, far_lod), vec3(0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
#endif
}
