// Rooftop city uber-surface.
//
// One ShaderMaterial draws a whole 250 m chunk.  The material family of every
// vertex is baked into UV2.x by the streamer (mat_id * 16 + style), and UV2.y
// carries a per-building seed.  Vertex COLOR is a tint (linear).
//
// Families: 0 facade_a, 1 facade_b, 2 facade_glass, 3 concrete, 4 metal,
//           5 roof, 6 neon, 7 billboard_frame, 8 ground_wet.
//
// Everything is evaluated from metre-scaled UVs and generated procedural PNG
// maps (albedo / roughness / normal).  Screen-footprint fwidth fades kill
// moire on distant facades; all specular is fake (low metallic) so unlit walls
// never turn black.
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

uniform float wetness : hint_range(0.0, 1.0) = 0.86;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float emissive_boost = 1.0;
uniform int force_mat = -1;
uniform float far_lod = 0.0;
uniform vec3 neon_a : source_color = vec3(0.24, 0.56, 1.00);
uniform vec3 neon_b : source_color = vec3(1.00, 0.24, 0.68);
uniform vec3 neon_c : source_color = vec3(0.64, 0.34, 1.00);
uniform float ground_pool_gain = 1.0;
uniform float upper_mode = 0.0;

varying vec3 v_local_m;
varying vec3 v_world;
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
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return s;
}

float fbm3(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec2(5.1, 13.7);
		a *= 0.5;
	}
	return s * 1.33;
}

// Surface-gradient bump (no tangents required; stable on merged meshes).
vec3 bump_map(vec3 n_world, vec3 p, float hgt, float strength) {
	vec3 dpx = dFdx(p);
	vec3 dpy = dFdy(p);
	float foot = max(length(dpx), length(dpy));
	float foot_fade = 1.0 - smoothstep(0.02, 0.14, foot);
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

// Cotangent frame, used to bring generated normal maps into world space.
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
	vec3 wn = normalize(T / lt * tn.x + B / lb * tn.y + n_world * tn.z);
	return wn;
}

// Procedural mirror-glass Tokyo Night exterior reflection (zero SSR cost).
vec3 fake_glass_reflection(vec3 wn, vec3 world_pos, vec3 cam_pos, vec2 uv, vec2 bay, float seed) {
	vec3 view_d = normalize(cam_pos - world_pos);
	vec2 pane_id = floor(uv / max(bay, vec2(0.5)));
	vec2 pane_tilt = (vec2(h12(pane_id + seed * 11.0), h12(pane_id * 1.7 + seed * 19.0)) - 0.5) * 0.08;
	vec3 n_pane = normalize(wn + vec3(pane_tilt.x, pane_tilt.y * 0.6, pane_tilt.x));
	vec3 rdir = reflect(-view_d, n_pane);
	float ndv = clamp(abs(dot(n_pane, view_d)), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 2.3);
	float h_band = exp(-pow((rdir.y - 0.06) * 4.2, 2.0));
	vec3 sky_grad = mix(vec3(0.014, 0.020, 0.075), vec3(0.08, 0.16, 0.42), smoothstep(-0.2, 0.4, rdir.y));
	vec3 hor_col = mix(vec3(0.14, 0.34, 0.82), vec3(0.32, 0.14, 0.56), 0.5 + 0.5 * sin(atan(rdir.x, rdir.z) * 2.0));
	float az = atan(rdir.x, rdir.z);
	float streak_wave = 0.5 + 0.5 * sin(az * 14.0 + rdir.y * 10.0);
	float streak_mask = pow(streak_wave, 4.0) * smoothstep(0.35, 0.90, vnoise(vec2(az * 4.5, rdir.y * 9.0)));
	vec3 streak_col = mix(vec3(0.24, 0.56, 1.00), mix(vec3(0.64, 0.34, 1.00), vec3(1.00, 0.24, 0.68), step(0.55, sin(az * 7.0) * 0.5 + 0.5)), 0.55);
	vec3 env_col = sky_grad + hor_col * h_band * 0.95 + streak_col * streak_mask * (0.55 + 0.65 * h_band);
	return env_col * mix(0.24, 0.96, fres);
}

// ------------------------------------------------------------------- facades

void facade_surface(vec2 uv, int st, float seed, vec3 tint,
		out vec3 alb, out vec3 emis, out float rough, out float spec,
		out float hgt, out float glass_m) {
	vec2 bay;
	vec2 open;
	float sill;
	float frame_w;
	float lit_ratio;
	int tex_kind = 0;  // 0 concrete, 1 metal, 2 glass
	if (st == 0) {
		bay = vec2(2.75, 3.60); open = vec2(0.46, 0.50); sill = 0.62; frame_w = 0.10; lit_ratio = 0.24;
	} else if (st == 1) {
		bay = vec2(1.70, 3.95); open = vec2(0.92, 0.78); sill = 0.24; frame_w = 0.055; lit_ratio = 0.27; tex_kind = 2;
	} else if (st == 2) {
		bay = vec2(3.30, 3.30); open = vec2(0.36, 0.42); sill = 0.82; frame_w = 0.14; lit_ratio = 0.23;
	} else if (st == 3) {
		bay = vec2(3.60, 3.92); open = vec2(0.60, 0.48); sill = 0.58; frame_w = 0.10; lit_ratio = 0.28; tex_kind = 1;
	} else if (st == 4) {
		bay = vec2(3.02, 3.70); open = vec2(0.86, 0.28); sill = 1.02; frame_w = 0.06; lit_ratio = 0.28; tex_kind = 1;
	} else if (st == 5) {
		bay = vec2(1.45, 3.82); open = vec2(0.80, 0.62); sill = 0.46; frame_w = 0.22; lit_ratio = 0.24;
	} else if (st == 6) {
		bay = vec2(6.20, 5.10); open = vec2(0.26, 0.18); sill = 3.20; frame_w = 0.08; lit_ratio = 0.28; tex_kind = 1;
	} else {
		bay = vec2(1.12, 3.90); open = vec2(0.96, 0.88); sill = 0.20; frame_w = 0.030; lit_ratio = 0.29; tex_kind = 2;
	}
	float is_up = step(0.5, upper_mode);
	float lower_lit = clamp(lit_ratio - 0.07 + (h11(seed * 7.7) - 0.5) * 0.06, 0.08, 0.22);
	float upper_lit = clamp(lit_ratio + 0.04 + (h11(seed * 7.7) - 0.5) * 0.08, 0.22, 0.34);
	float lit_ratio2 = mix(lower_lit, upper_lit, is_up);

	vec2 cell = uv / bay;
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	float px = max(fwidth(cell.x), fwidth(cell.y));
	float pxm = max(fwidth(uv.x), fwidth(uv.y));
	float fade = smoothstep(0.12, 0.55, px);

	vec2 lo = vec2(0.5 - open.x * 0.5, sill / bay.y);
	vec2 hi = vec2(0.5 + open.x * 0.5, min(lo.y + open.y, 0.965));
	vec2 d = max(lo - f, f - hi);
	float inside = 1.0 - smoothstep(0.0, max(px * 1.15, 0.003), max(d.x, d.y));
	float win_avg = open.x * open.y;
	float win = mix(inside, win_avg, fade);

	// frame ring, sill band, floor line
	float ring = 1.0 - smoothstep(0.0, max(px * 1.1, 0.004), abs(max(d.x, d.y)) + 0.003);
	ring *= step(max(d.x, d.y), 0.0);
	float border = 1.0 - smoothstep(0.0, max(px, 0.004), min(abs(f.x - lo.x), min(abs(f.x - hi.x), min(abs(f.y - lo.y), abs(f.y - hi.y)))));
	float sill_band = 1.0 - smoothstep(0.0, max(px * 1.4, 0.005), abs(f.y - lo.y + 0.022));
	sill_band *= smoothstep(lo.x - 0.12, lo.x, f.x) * smoothstep(hi.x + 0.12, hi.x, f.x);
	float floor_line = 1.0 - smoothstep(0.0, max(px * 1.8, 0.018), min(f.y, 1.0 - f.y));
	// Once a bay is only a few pixels wide, every distance-scaled line term
	// saturates and the facade turns into a bright wireframe.  Fade ALL of
	// them out with the same footprint LOD; the averaged window colour is
	// what should survive at range.
	float detail = 1.0 - smoothstep(0.045, 0.30, px);
	ring *= detail;
	border *= detail;
	sill_band *= detail;
	floor_line *= detail;

	// Window lighting is grouped into small individual office bays so glass shafts stay crisp,
	// never merging into large white blocks.
	float office_w = (st == 7 || st == 1) ? 2.0 : 1.0;
	vec2 oid = vec2(floor(id.x / office_w), id.y);
	float r = h12(oid + vec2(seed * 91.7, seed * 37.1));
	float floor_on = step(0.10, h11(id.y * 1.31 + seed * 13.7));
	float office_lit = step(1.0 - lit_ratio2, r) * floor_on;
	float cell_on = step(0.15, h12(id * 1.93 + seed * 23.0));
	float lit = office_lit * cell_on;
	float inten = 0.42 + 0.58 * h11(r * 37.0 + seed * 5.0);
	inten *= mix(0.56, 1.0, h12(id * 5.7 + seed * 41.0));
	float floor_dim = mix(0.58, 1.0, step(0.24, h11(id.y * 0.71 + seed * 37.0)));
	inten *= floor_dim;
	float curtain = smoothstep(0.35, 0.95, h12(id * 3.7 + seed * 19.0));
	inten *= mix(1.0, 0.42, curtain);
	// Office interiors: Building B tungsten/cool-white in Lower City; royal violet & electric blue in Uptown.
	vec3 warm = mix(vec3(1.00, 0.68, 0.42), vec3(0.48, 0.22, 1.00), is_up);
	vec3 cool = mix(vec3(0.58, 0.76, 1.00), vec3(0.16, 0.48, 1.00), is_up);
	vec3 teal = mix(vec3(0.58, 0.76, 1.00), vec3(0.36, 0.30, 1.00), is_up);
	vec3 wcol = mix(cool, warm, step(mix(0.35, 0.50, is_up), h12(oid * 1.37 + seed * 71.0)));
	wcol = mix(wcol, teal, step(0.76, h12(oid * 0.77 + seed * 17.0)) * is_up);
	wcol = mix(wcol, vec3(0.62, 0.44, 1.00), step(0.86, h12(oid * 0.53 + seed * 43.0)) * is_up);
	wcol = mix(wcol, vec3(0.88, 0.92, 1.00), mix(0.06, 0.12, is_up));
	float blind = mix(0.42, 1.0, step(0.62, h12(id * 2.11 + seed * 3.0)));
	// blinds: horizontal bright bands inside the opening
	float blind_band = smoothstep(0.30, 0.52, fract(f.y * 13.0 + r * 4.0));
	blind = mix(blind, blind * (0.62 + 0.38 * blind_band), step(0.72, h12(id + seed * 8.0)));

	// wall texture
	vec3 wall;
	vec3 wall_n;
	float wall_r;
	vec2 tuv;
	if (tex_kind == 2) {
		tuv = uv / 4.0 + vec2(seed * 11.0, seed * 7.0);
		wall = texture(tex_glass_a, tuv).rgb * tint;
		wall_n = texture(tex_glass_n, tuv).rgb * 2.0 - 1.0;
		wall_r = texture(tex_glass_r, tuv).r;
	} else if (tex_kind == 1) {
		tuv = uv / 2.0 + vec2(seed * 5.0, seed * 3.0);
		wall = texture(tex_metal_a, tuv).rgb * tint;
		wall_n = texture(tex_metal_n, tuv).rgb * 2.0 - 1.0;
		wall_r = texture(tex_metal_r, tuv).r;
	} else {
		tuv = uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
		wall = texture(tex_concrete_a, tuv).rgb * tint;
		wall_n = texture(tex_concrete_n, tuv).rgb * 2.0 - 1.0;
		wall_r = texture(tex_concrete_r, tuv).r;
	}

	// rain streaks: vertical grime columns and sill run-off
	float streak = smoothstep(0.52, 0.95, vnoise(vec2(uv.x * 1.7 + seed * 29.0, uv.y * 0.11)));
	streak *= 0.55 + 0.45 * smoothstep(0.0, 0.5, fract(uv.y * 0.37 + seed));
	float runoff = smoothstep(0.0, 0.20, abs(f.x - 0.5)) * smoothstep(0.0, 0.9, f.y) * step(0.55, h12(id + seed * 4.0));
	wall = wall * (1.0 - 0.16 * streak - 0.10 * runoff);
	vec3 lower_obsidian = wall * vec3(0.08, 0.09, 0.11) + vec3(0.005, 0.006, 0.009);
	vec3 upper_obsidian = wall * vec3(0.14, 0.16, 0.22) * 0.72 + vec3(0.008, 0.010, 0.016);
	wall = mix(lower_obsidian, upper_obsidian, is_up);
	wall = mix(wall, mix(vec3(0.005, 0.006, 0.009), vec3(0.008, 0.010, 0.018), is_up), win * 0.94);
	// frames / sills match Building B black steel in Lower City and dark obsidian in Uptown
	vec3 frame_col = mix(vec3(0.018, 0.020, 0.025), vec3(0.055, 0.062, 0.076), is_up) * tint;
	vec3 sill_col = mix(vec3(0.022, 0.025, 0.030), vec3(0.062, 0.068, 0.082), is_up) * tint;
	wall = mix(wall, frame_col, ring * 0.65 + border * 0.65);
	wall = mix(wall, sill_col, sill_band * 0.72);
	wall = mix(wall, frame_col * 0.72, floor_line * 0.55);
	// AO around the window recess
	wall = wall * (1.0 - (1.0 - win) * border * 0.28);

	// Interior structure inside each pane: ceiling wash, a desk/partition band
	// and a mullion/transom grid.  This is what stops a lit window from being
	// a flat colour rectangle at close range.
	vec2 wuv = vec2(
		clamp((f.x - lo.x) / max(hi.x - lo.x, 0.001), 0.0, 1.0),
		clamp((f.y - lo.y) / max(hi.y - lo.y, 0.001), 0.0, 1.0));
	float mull = 1.0 - smoothstep(0.0, 0.020, abs(wuv.x - 0.5));
	float transom = 1.0 - smoothstep(0.0, 0.015, abs(wuv.y - 0.62));
	float ceil_wash = smoothstep(0.48, 1.0, wuv.y);
	float desk_band = smoothstep(0.05, 0.16, wuv.y) * smoothstep(0.34, 0.22, wuv.y);
	float interior = mix(0.42, 1.12, ceil_wash) - desk_band * 0.34;
	interior = mix(interior, 0.78, fade);
	float pane_core = smoothstep(0.0, 0.55, wuv.x) * smoothstep(1.0, 0.45, wuv.x);
	float refl_sheen = pow(1.0 - abs(wuv.x * 2.0 - 1.0), 2.0)
		* smoothstep(0.15, 0.9, wuv.y) * (0.18 + 0.22 * lit);
	// Per-pane furniture / person silhouette and local tint shift.  Without
	// this, a large lit office window is a single flat colour rectangle.
	float sil_x = 0.24 + 0.52 * h12(id * 1.37 + seed * 29.0);
	float sil = (1.0 - smoothstep(0.035, 0.075, abs(wuv.x - sil_x)))
		* step(0.72, h12(id * 0.91 + seed * 7.0));
	sil *= smoothstep(0.02, 0.18, wuv.y) * (1.0 - smoothstep(0.72, 0.98, wuv.y));
	float pane_warm = 0.82 + 0.30 * h12(id * 2.71 + seed * 47.0);
	float lower_dim = mix(0.62, 1.0, smoothstep(0.05, 0.55, wuv.y));
	// Light spilling from the window onto the frame / surrounding wall.
	float halo = exp(-max(max(d.x, d.y), 0.0) / max(px * 7.0, 0.020));
	halo *= (1.0 - win) * step(0.0, max(d.x, d.y)) * detail;

	// glass: dark obsidian slate in BOTH Lower City and Uptown (light comes from dense neon strips & dots).
	float flow_tower = step(0.50, h11(seed * 19.3)) * is_up;
	vec3 upper_glass = vec3(0.006, 0.008, 0.016) + wcol * ((0.03 + 0.09 * lit) * (1.0 - flow_tower * 0.85));
	vec3 glass_col = mix(vec3(0.008, 0.012, 0.020) + wcol * (0.015 + 0.06 * lit), upper_glass, is_up);
	glass_col = mix(glass_col, vec3(0.04, 0.05, 0.10), refl_sheen * 0.16);
	vec3 upper_wall = mix(wall, vec3(0.008, 0.010, 0.018) * tint, is_up * 0.85);
	alb = mix(upper_wall, glass_col, win * 0.94);
	emis = wcol * pane_warm * lit * inten * win * blind * interior * lower_dim
		* emissive_boost * (1.0 - mull * 0.50) * (1.0 - transom * 0.26);
	emis *= 1.0 - sil * 0.62;
	emis += wcol * lit * inten * win * halo * 0.52 * emissive_boost;
	emis += wcol * lit * 0.20 * halo * emissive_boost;
	emis *= mix(1.15, 0.92, is_up);
	alb = mix(alb, alb * 0.55, sil * 0.55);
	float is_vert_face = 1.0 - smoothstep(0.25, 0.55, abs(v_wn.y));
	if (is_up > 0.5 && is_vert_face > 0.2) {
		vec3 base_rc = h11(seed * 23.0) < 0.50 ? vec3(0.50, 0.20, 1.00)
			: (h11(seed * 41.0) < 0.88 ? vec3(0.16, 0.46, 1.00) : vec3(0.62, 0.44, 1.00));
		vec3 sec_rc = mix(vec3(0.16, 0.46, 1.00), vec3(0.50, 0.20, 1.00), step(0.5, h11(seed * 61.0)));
		vec3 core_col = mix(base_rc, vec3(0.84, 0.88, 1.00), 0.36);
		float lod_uv = 1.0 - smoothstep(0.15, 0.65, px);
		// The neon lattice itself travels DOWN over TIME: only the vertical phase
		// of the existing rails / dot rows is offset, so spacing, strip width and
		// colours stay identical to the original pattern — it now flows on its own
		// instead of only appearing to move through camera parallax.
		vec2 uv_rail = vec2(uv.x, uv.y + TIME * 3.0);
		vec2 uv_dot = vec2(uv.x, uv.y + TIME * 1.5);
		// Dense dot-matrix LED grid on black facade panels
		vec2 dcell = uv_dot / vec2(1.18, 1.18);
		vec2 did = floor(dcell);
		vec2 df = fract(dcell) - 0.5;
		float dmask = (1.0 - smoothstep(0.14, 0.28, length(df))) * step(0.64, h12(did + seed * 17.3));
		float dzone = step(0.46, h12(floor(uv_dot / vec2(9.5, 11.4)) + seed * 31.1));
		float dtwink = 0.65 + 0.35 * sin(TIME * 3.1 + h12(did) * 19.0);
		vec3 dcol = mix(base_rc, sec_rc, step(0.68, h12(floor(uv_dot / vec2(9.5, 11.4)) + seed * 7.3)));
		// Dense linear neon rails (vertical & horizontal strips)
		float v_sp = mix(6.2, 10.2, h11(seed * 11.3));
		float h_sp = mix(10.5, 16.5, h11(seed * 29.7));
		float v_dist = abs(fract(uv.x / v_sp + seed * 0.31) - 0.5);
		float h_dist = abs(fract(uv_rail.y / h_sp + seed * 0.17) - 0.5);
		float v_strip = 1.0 - smoothstep(0.0, max(0.024, pxm * 0.045), v_dist);
		float h_strip = 1.0 - smoothstep(0.0, max(0.022, pxm * 0.045), h_dist);
		float v_core = 1.0 - smoothstep(0.0, 0.010, v_dist);
		float h_core = 1.0 - smoothstep(0.0, 0.010, h_dist);
		// Continuous TIME-driven downward neon cascade on ALL Uptown towers (independent of camera/player motion)
		float down_wave = 0.24 + 0.76 * pow(0.5 + 0.5 * sin(uv.y * 0.20 + TIME * 4.2 + seed * 13.0), 2.5);
		float down_comet = exp(-pow(fract(uv.y / 38.0 + TIME * 0.52 + seed * 0.7) - 0.5, 2.0) * 26.0);
		float pulse_h = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(uv.x * 0.22 + TIME * 3.0 + seed * 7.0), 2.5);
		if (flow_tower > 0.5) {
			emis *= 0.05;
			alb = vec3(0.007, 0.009, 0.016);
			float f_keep_v = step(0.22, h11(floor(uv.x / v_sp) + seed * 5.0));
			float f_keep_h = step(0.34, h11(floor(uv_rail.y / h_sp) + seed * 9.0));
			vec3 v_lum = mix(base_rc, core_col, v_core) * v_strip * f_keep_v * (down_wave + down_comet * 1.65) * 1.60;
			vec3 h_lum = mix(sec_rc, core_col, h_core) * h_strip * f_keep_h * pulse_h * 1.35;
			vec3 dot_lum = dcol * dmask * dzone * dtwink * 2.40 * mix(0.40, 1.0, lod_uv);
			emis += (v_lum + h_lum + dot_lum) * 2.15 * emissive_boost;
		} else {
			emis *= 0.55;
			alb = vec3(0.008, 0.010, 0.018);
			float rib_keep_v = step(0.54, h11(floor(uv.x / v_sp) + seed * 5.0));
			float rib_keep_h = step(0.62, h11(floor(uv_rail.y / h_sp) + seed * 9.0));
			vec3 rail_lum = (mix(base_rc, core_col, v_core) * v_strip * rib_keep_v * (down_wave + down_comet * 1.15) * 1.45
				+ mix(sec_rc, core_col, h_core) * h_strip * rib_keep_h * pulse_h * 1.15) * 1.45;
			vec3 dot_lum = dcol * dmask * dzone * dtwink * 2.25 * mix(0.35, 1.0, lod_uv);
			emis += (rail_lum + dot_lum) * 1.35 * emissive_boost;
		}
	}

	// normal / height field: recessed glass, raised frame + sill + floor slab
	hgt = win * -0.075 + ring * 0.020 + border * 0.014 + sill_band * 0.085 + floor_line * 0.022;
	// combine the generated normal map with the procedural relief
	vec3 tn = normalize(wall_n);
	float shade = 0.55 + 0.45 * win;
	float nstr = 0.55 * shade;
	rough = mix(mix(wall_r + win * 0.10, 0.22, win * 0.35), mix(0.14, 0.08, win), is_up);
	spec = mix(mix(0.28, 0.55, win), 0.75, is_up);
	glass_m = max(win, is_up * 0.65);
	// normal map is applied by the caller through a derivative frame
	hgt += (tn.x + tn.y) * 0.006;
}

// --------------------------------------------------------------- billboards

void billboard_surface(vec2 uv, float seed, vec3 tint, float n_up,
		out vec3 alb, out vec3 emis, out float rough, out float hgt) {
	// Some upstream backplates carry metre UVs on a box face.  Wrap those into
	// a repeated panel so they can never become a pure-colour slab.
	vec2 p0 = uv;
	if (p0.x > 1.5 || p0.y > 1.5 || p0.x < -0.1 || p0.y < -0.1) {
		p0 = fract(p0 / vec2(11.0, 6.5));
	}
	uv = p0;
	// frame border
	vec2 b = min(uv, vec2(1.0) - uv);
	float edge = min(b.x, b.y);
	float frame = 1.0 - smoothstep(0.055, 0.075, edge);
	float panel = (1.0 - smoothstep(0.075, 0.11, edge)) * (1.0 - step(0.75, abs(n_up)));
	vec2 p = uv;
	// Clean holographic neon screen graphics: smooth cyan/violet/magenta gradient + animated scanlines + geometric emblem.
	vec3 bg = mix(vec3(0.02, 0.06, 0.18), vec3(0.10, 0.04, 0.22), p.y);
	vec3 pri = mix(neon_a, neon_b, step(0.48, h11(seed * 7.0)));
	vec3 sec = mix(neon_c, vec3(0.26, 0.58, 1.00), step(0.5, h11(seed * 13.0)));
	float hdr = smoothstep(0.74, 0.86, p.y) * (1.0 - smoothstep(0.90, 0.96, p.y));
	float ring = 1.0 - smoothstep(0.015, 0.040, abs(length((p - vec2(0.5, 0.46)) * vec2(1.0, 1.35)) - 0.20));
	float bars = (1.0 - smoothstep(0.02, 0.06, abs(p.y - 0.18))) * step(0.16, p.x) * step(p.x, 0.84);
	float scan = 0.84 + 0.16 * sin(p.y * 160.0 - TIME * 5.0 + seed * 7.0);
	float sweep = exp(-pow(fract(p.x * 0.65 + p.y * 0.25 - TIME * 0.08 + seed) - 0.5, 2.0) * 28.0);
	vec3 sign_col = (bg * 0.55 + pri * (hdr * 0.95 + ring * 0.90) + sec * (bars * 0.70 + sweep * 0.45)) * scan;
	emis = sign_col * panel * emissive_boost * 1.15;
	alb = mix(vec3(0.03, 0.04, 0.08), sign_col * 0.22, panel);
	alb = mix(alb, vec3(0.14, 0.18, 0.28), frame);
	rough = mix(0.72, 0.16, panel);
	hgt = frame * 0.10 + panel * 0.025;
}

// ------------------------------------------------------------------- ground

void ground_surface(vec2 p, float seed, vec3 tint, out vec3 alb, out vec3 emis,
		out float rough, out float spec, out float hgt) {
	// paving / asphalt mix
	float patch = fbm3(p * 0.055 + vec2(seed * 13.0, seed * 7.0));
	float gravel = fbm(p * 1.7 + seed * 31.0);
	vec2 tile = p / vec2(2.9, 2.9);
	vec2 tf = abs(fract(tile) - 0.5);
	float joint = 1.0 - smoothstep(0.0, 0.028, min(0.5 - tf.x, 0.5 - tf.y));
	float asphalt = smoothstep(0.32, 0.68, patch);
	vec3 pav = vec3(0.100, 0.106, 0.116);
	vec3 asph = vec3(0.052, 0.057, 0.066);
	alb = mix(pav, asph, asphalt) * tint;
	alb *= 0.78 + gravel * 0.35;
	alb *= 1.0 - joint * 0.38;
	// wet film and puddles
	float pud = smoothstep(0.54, 0.70, fbm3(p * 0.12 + vec2(seed * 5.0, 1.7)) + 0.10 * fbm(p * 0.7));
	alb = alb * (1.0 - pud * 0.42) * (1.0 - wetness * 0.28);
	// puddle ripples (only visible in the puddles, subtle)
	vec2 rc = fract(p / 3.1 + 0.5) - 0.5;
	vec2 ripple_cell = floor(p / 3.1 + 0.5);
	float rip_phase = fract(TIME * 0.55 + h12(ripple_cell + seed * 7.0));
	float ring = smoothstep(0.045, 0.0, abs(length(rc) - rip_phase * 0.46));
	ring *= (1.0 - rip_phase) * pud;
	// manholes / drains
	vec2 mc = fract(p / 19.0 + 0.5) - 0.5;
	float manhole = 1.0 - smoothstep(0.035, 0.052, length(mc));
	float manhole_ring = smoothstep(0.030, 0.040, length(mc)) * (1.0 - smoothstep(0.048, 0.060, length(mc)));
	alb = mix(alb, vec3(0.045, 0.048, 0.052), manhole);
	alb = mix(alb, vec3(0.16, 0.16, 0.15), manhole_ring * 0.5);

	// neon light pools: clusters at 30–50 m cells, like storefront spill
	vec2 pc = floor(p / 41.0);
	float ph = h12(pc + seed * 3.7);
	vec2 pf = fract(p / 41.0) - 0.5;
	vec2 wobble = vec2(h12(pc + 1.7), h12(pc + 9.1)) - 0.5;
	float dist2 = dot((pf - wobble * 0.36) * vec2(1.0, 1.55), (pf - wobble * 0.36) * vec2(1.0, 1.55));
	float pool = exp(-dist2 * 33.0) * step(0.42, ph);
	vec3 pool_col = mix(neon_a, neon_b, step(0.62, h12(pc + 8.3)));
	pool_col = mix(pool_col, neon_c, step(0.86, h12(pc + 2.2)));
	// reflect the pool along the wet ground grain
	float smear = exp(-abs(pf.x - wobble.x * 0.36) * 24.0) * smoothstep(0.5, 0.0, abs(pf.y)) * step(0.5, ph);
	emis = pool_col * (pool * 0.22 + smear * 0.10) * ground_pool_gain * (0.55 + wetness * 0.7);
	emis += pool_col * pool * joint * 0.05;

	rough = mix(0.72, 0.10, wetness * 0.72 + pud * 0.20);
	rough = mix(rough, 0.035, pud * wetness);
	spec = mix(0.18, 0.42, pud);
	hgt = -joint * 0.018 - pud * 0.035 + ring * 0.006 + manhole * 0.020;
}

// --------------------------------------------------------------- entry point

void vertex() {
	v_local_m = VERTEX * 0.547;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
}

void fragment() {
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
	vec3 N = normalize(v_wn);
	vec3 alb = vec3(0.25);
	vec3 emis = vec3(0.0);
	float rough = 0.6;
	float spec = 0.35;
	float hgt = 0.0;
	float metal = 0.04;
	float glass_m = 0.0;
	vec3 wn = N;

	if (mid <= 1) {
		facade_surface(v_uv, int(style + 0.5), seed, tint, alb, emis, rough, spec, hgt, glass_m);
		metal = 0.03;
		vec2 tuv = v_uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
		vec3 tn = texture(tex_concrete_n, tuv).rgb * 2.0 - 1.0;
		wn = normal_tex_world(N, v_local_m, tuv, tn);
		wn = bump_map(wn, v_local_m, hgt, 1.7);
	} else if (mid == 2) {
		// curtain-wall variants: force the full-glass grammar for most of the tower
		int st = 7;
		if (style > 4.5) { st = 1; }
		facade_surface(v_uv, st, seed, tint, alb, emis, rough, spec, hgt, glass_m);
		metal = 0.05;
		spec = 0.62;
		rough = mix(rough, 0.055, 0.55);
		vec2 tuv = v_uv / 4.0 + vec2(seed * 11.0, seed * 7.0);
		vec3 tn = texture(tex_glass_n, tuv).rgb * 2.0 - 1.0;
		wn = normal_tex_world(N, v_local_m, tuv, tn);
		wn = bump_map(wn, v_local_m, hgt, 1.1);
	} else if (mid == 3) {
		vec2 tuv = v_uv / 4.0 + vec2(seed * 3.0, seed * 9.0);
		alb = texture(tex_concrete_a, tuv).rgb * tint;
		rough = texture(tex_concrete_r, tuv).r;
		vec3 tn = texture(tex_concrete_n, tuv).rgb * 2.0 - 1.0;
		alb = alb * (0.86 + 0.28 * fbm(v_uv * 0.7 + seed * 8.0));
		// water stains run down vertical concrete
		float streak = smoothstep(0.55, 0.95, vnoise(vec2(v_uv.x * 1.3 + seed * 13.0, v_uv.y * 0.10)));
		alb = alb * (1.0 - streak * 0.24) * (1.0 - wetness * 0.18);
		hgt = (tn.x + tn.y) * 0.012;
		wn = normal_tex_world(N, v_local_m, tuv, tn);
		wn = bump_map(wn, v_local_m, hgt, 2.2);
		rough = rough * mix(1.0, 0.62, wetness);
		spec = 0.24;
	} else if (mid == 4) {
		vec2 tuv = v_uv / 2.0 + vec2(seed * 5.0, seed * 3.0);
		alb = texture(tex_metal_a, tuv).rgb * tint;
		rough = texture(tex_metal_r, tuv).r;
		vec3 tn = texture(tex_metal_n, tuv).rgb * 2.0 - 1.0;
		// rust / oil streaks on the lower parts of a face
		float rust = smoothstep(0.60, 0.95, vnoise(vec2(v_uv.x * 2.2 + seed * 17.0, v_uv.y * 0.4)));
		alb = mix(alb, vec3(0.30, 0.18, 0.10), rust * 0.22);
		alb = alb * (1.0 - wetness * 0.22);
		hgt = (tn.x + tn.y) * 0.010;
		wn = normal_tex_world(N, v_local_m, tuv, tn);
		wn = bump_map(wn, v_local_m, hgt, 1.5);
		metal = 0.10;
		rough = rough * mix(1.0, 0.55, wetness * 0.8);
		spec = 0.34;
	} else if (mid == 5) {
		vec2 tuv = v_uv / 6.0 + vec2(seed * 2.0, seed * 6.0);
		alb = texture(tex_roof_a, tuv).rgb * tint;
		rough = texture(tex_roof_r, tuv).r;
		vec3 tn = texture(tex_roof_n, tuv).rgb * 2.0 - 1.0;
		float pud = smoothstep(0.55, 0.78, fbm3(v_uv * 0.16 + seed * 9.0));
		alb = alb * (1.0 - pud * 0.45) * (1.0 - wetness * 0.25);
		rough = mix(rough, 0.045, pud * wetness);
		hgt = (tn.x + tn.y) * 0.020 - pud * 0.03;
		wn = normal_tex_world(N, v_local_m, tuv, tn);
		wn = bump_map(wn, v_local_m, hgt, 2.6);
		spec = 0.26;
	} else if (mid == 6) {
		// neon tube / light strip: tinted emission with a hot core
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.1) {
			c = mix(neon_a, neon_b, h11(seed * 3.0));
		}
		float pulse = 0.90 + 0.10 * sin(TIME * 1.7 + seed * 31.0);
		float flick = step(0.975, h11(floor(TIME * 5.0) + seed * 71.0));
		pulse *= 1.0 - flick * 0.55;
		// wet-tube attenuation + a hot white core inside a coloured halo
		float wet_noise = 0.82 + 0.18 * vnoise(vec2(v_uv.x * 2.4, TIME * 0.15 + seed * 11.0));
		float core = 1.0 - smoothstep(0.0, 0.09, abs(fract(v_uv.y * 0.25 + TIME * 0.65 + seed) - 0.5));
		vec3 hot = mix(c, vec3(1.0, 0.96, 0.90), 0.55);
		alb = c * 0.06;
		// Thin tubes are sub-pixel beyond ~1 km; leaving them at full power
		// turns every tower into a bright wireframe.  Fade the emission out.
		float cam_d = length(v_world - CAMERA_POSITION_WORLD);
		float tube_near = 1.0 - smoothstep(520.0, 1350.0, cam_d);
		emis = (c * 2.15 + hot * 1.10 * core) * pulse * wet_noise * emissive_boost
			* max(tube_near, 0.08);
		rough = 0.28;
		spec = 0.5;
		metal = 0.0;
		wn = N;
	} else if (mid == 7) {
		float up = abs(dot(N, vec3(0.0, 1.0, 0.0)));
		billboard_surface(v_uv, seed, tint, up, alb, emis, rough, hgt);
		metal = 0.12;
		spec = 0.34;
		wn = bump_map(N, v_local_m, hgt, 1.7);
	} else {
		ground_surface(v_uv, seed, tint, alb, emis, rough, spec, hgt);
		metal = 0.02;
		wn = bump_map(N, v_local_m, hgt, 2.4);
		// wet ground catches the sky at grazing angles; keep it dark and neutral
		alb *= 1.02;
	}

	// Pure black architectural body matching Building B in Lower City; jet-black + dense blue-violet neon in Uptown.
	float grazing = clamp(1.0 - abs(dot(normalize(VIEW_MATRIX * vec4(wn, 0.0)).xyz, vec3(0.0, 0.0, 1.0))), 0.0, 1.0);
	float is_up = step(0.5, upper_mode);
	float is_arch = step(2.5, float(mid)) * step(float(mid), 5.5);
	if (is_arch > 0.5) {
		alb = mix(vec3(0.006, 0.007, 0.010), alb * 0.22 + vec3(0.008, 0.010, 0.014), is_up);
		rough = clamp(mix(rough, 0.46, 0.55), 0.28, 0.72);
		metal = mix(metal, 0.38, 0.50);
	}
	if (mid == 6) {
		emis *= mix(0.04, 1.0, is_up);
	}
	if (mid == 7) {
		emis *= mix(0.06, 1.0, is_up);
	}
	float is_facade = step(float(mid), 2.5);
	float glass_drive = clamp(is_up * 0.85 + glass_m * 0.5 * is_up, 0.0, 1.0) * is_facade;
	spec = mix(spec + grazing * wetness * 0.10, 0.90, glass_drive);
	rough = clamp(mix(rough - wetness * 0.10 * (1.0 - glass_m), 0.075, glass_drive), 0.035, 0.98);
	metal = mix(mix(metal, 0.35, (1.0 - is_up) * is_facade), mix(metal, 0.65, glass_drive), is_up * is_facade);
	CLEARCOAT = mix(0.06, 0.85, glass_drive);
	CLEARCOAT_ROUGHNESS = 0.05;
	if (mid <= 2 && is_up > 0.5) {
		emis += fake_glass_reflection(wn, v_world, CAMERA_POSITION_WORLD, v_uv, vec2(2.6, 3.8), seed)
			* 0.05 * (1.0 - min(length(emis) * 0.22, 0.65));
	}

	// Lower City walls stay pure black (matching Building B); Uptown gets minimal seam lift only.
	if (mid != 6) {
		float up_amt = max(wn.y, 0.0);
		float fill = mix(0.0, mix(0.015, 0.035, up_amt), is_up);
		if (mid == 8) { fill *= 0.28; }
		if (mid == 2) { fill *= 0.40; }
		emis += alb * fill;
	}
	ALBEDO = max(alb, vec3(0.0));
	ROUGHNESS = rough;
	SPECULAR = clamp(spec, 0.0, 1.0);
	METALLIC = metal;
	emis *= mix(1.0, 0.95, far_lod);
	EMISSION = emis;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
