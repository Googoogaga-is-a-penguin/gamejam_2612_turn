shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Procedural curtain-wall facade for the central megatower.
// Everything is driven from model-space metres, so it stays stable at 660 m.

uniform vec3 u_glass : source_color = vec3(0.040, 0.055, 0.074);
uniform vec3 u_frame : source_color = vec3(0.085, 0.094, 0.108);
uniform vec3 u_warm : source_color = vec3(0.86, 0.70, 0.50);
uniform vec3 u_cool : source_color = vec3(0.48, 0.64, 0.82);
uniform vec3 u_mint : source_color = vec3(0.62, 0.82, 0.74);
uniform vec3 u_sky_tint : source_color = vec3(0.05, 0.09, 0.14);
uniform float u_bay = 3.0;
uniform float u_floor = 4.0;
uniform float u_lit : hint_range(0.0, 1.0) = 0.42;
uniform float u_seed = 0.0;
uniform float u_detail : hint_range(0.0, 1.0) = 1.0;
uniform float u_emissive : hint_range(0.0, 4.0) = 1.0;
uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_normal_scale = 3.5;
uniform float u_normal_depth : hint_range(0.0, 2.0) = 0.45;

varying vec3 v_local;
varying vec3 v_nrm;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 _fwv = fwidth(p);
	float _fade = 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(0.5, mix(mix(a, b, f.x), mix(c, d, f.x), f.y), _fade);
}

float fbm2(vec2 p) {
	return vnoise(p) * 0.62 + vnoise(p * 2.13 + 7.1) * 0.27 + vnoise(p * 4.37 + 3.3) * 0.11;
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	bool cap = abs(nrm.y) > 0.55;
	bool side_x = abs(nrm.x) > abs(nrm.z);
	float u = side_x ? v_local.z : v_local.x;
	float y = v_local.y;

	vec2 cell = vec2(u / u_bay, y / u_floor);
	vec2 f = fract(cell);
	vec2 id = floor(cell);

	// ---- per-window data -------------------------------------------------
	float h1 = hash12(id + vec2(u_seed * 13.17, u_seed * 7.71));
	float h2 = hash12(id.yx + vec2(u_seed * 3.31, 41.7));
	float h3 = hash12(id * 1.37 + 8.2);
	// office lighting is correlated: whole floors / groups of bays are dark or
	// lit, not independent random pixels
	float fh = hash12(vec2(id.y, 3.7 + u_seed));
	float fh2 = hash12(vec2(floor(id.x / 4.0), id.y * 1.7 + 5.0));
	float lit_base = (0.08 + 0.58 * step(0.44, fh) + 0.20 * step(0.78, fh2)) * (u_lit * 2.4);
	float lit = step(1.0 - clamp(lit_base, 0.0, 0.92), h1);
	float bright = 0.20 + 0.62 * fract(h1 * 13.37);
	vec3 wc = mix(u_warm, u_cool, step(0.80, h2));
	wc = mix(wc, u_mint, step(0.96, fract(h2 * 7.13)));
	wc *= (0.82 + 0.30 * fract(h3 * 21.0)) * (0.86 + 0.22 * fract(fh * 9.0));

	// ---- analytic window mask (anti-aliased even at km distance) ----------
	vec2 aa = fwidth(f) * 0.80 + vec2(0.0012);
	float mx0 = smoothstep(0.140 - aa.x, 0.140 + aa.x, f.x);
	float mx1 = 1.0 - smoothstep(0.860 - aa.x, 0.860 + aa.x, f.x);
	float my0 = smoothstep(0.340 - aa.y, 0.340 + aa.y, f.y);
	float my1 = 1.0 - smoothstep(0.820 - aa.y, 0.820 + aa.y, f.y);
	float win = mx0 * mx1 * my0 * my1;

	// ---- distance LOD: fade the cell pattern into its average -----------
	float px = max(fwidth(cell.x), fwidth(cell.y));
	float lod = smoothstep(0.16, 0.80, px);
	float lod2 = smoothstep(1.2, 3.4, px);

	// vertical blind / interior falloff
	float blind = 0.70 + 0.30 * smoothstep(0.30, 0.85, fract(f.y * 8.0 + h3));
	float grad = 0.62 + 0.38 * (1.0 - f.y);
	vec3 per_win = wc * (lit * bright * blind * grad * 0.72);
	// at distance the window grid averages to the real office occupancy of
	// that floor, keeping dark floors dark instead of turning the tower beige
	vec3 avg_win = mix(u_warm, u_cool, 0.55) * (lit_base * 0.62);
	vec3 emis = mix(per_win, avg_win, lod);
	// thin continuous slab line on every floor: gives the facade body mass at
	// 1 km instead of reading as a wireframe of isolated windows
	float slab_glow = smoothstep(0.075, 0.0, f.y) * (0.35 + 0.65 * step(0.5, hash12(vec2(id.y, 5.0))));
	emis += mix(u_warm, u_cool, 0.3) * slab_glow * 0.30;
	// when the whole bay is subpixel, keep a dim continuous interior glow
	emis += mix(vec3(0.0), u_sky_tint * 0.18, lod2);

	// occasional lit spandrel strip (mechanical / retail floors)
	float retail = step(0.972, hash12(vec2(floor(y / 26.0), 8.0 + u_seed)));
	emis += u_warm * retail * 0.55 * (1.0 - lod);

	// wet vertical streaks on glass
	float streak = smoothstep(0.55, 1.0, fbm2(vec2(u * 0.14 + u_seed, y * 0.018)));
	vec3 glass_col = u_glass * (0.72 + 0.55 * h2) * (1.0 - 0.35 * streak);
	vec3 frame_col = u_frame * (0.80 + 0.35 * h2) * v_col.rgb;

	// spandrel panels / mullions / slab edge
	vec3 solid = frame_col;
	float slab_line = smoothstep(0.055, 0.0, f.y) * smoothstep(0.0, 0.012, f.y);
	solid = mix(solid, frame_col * 1.45, slab_line * 0.65);

	// fin / floor-line shadow so the facade has depth even without shadows
	float fin_shadow = smoothstep(0.055, 0.0, abs(fract(u / 6.0 + 0.5) - 0.5));
	float slab_shadow = smoothstep(0.035, 0.0, fract(y / 4.0));
	solid = mix(solid, solid * 0.45, fin_shadow * 0.55 + slab_shadow * 0.35);
	vec3 albedo = cap ? frame_col * 0.55 : mix(glass_col, solid, 1.0 - win);
	float metal = cap ? 0.55 : mix(0.94, 0.28, 1.0 - win);
	float rough = cap ? 0.42 : mix(0.055 + 0.06 * fract(h3 * 17.0), 0.34, 1.0 - win);

	// sky reflection on the glass (cheap, no SSR required)
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	albedo += u_sky_tint * fres * (0.75 + 0.55 * win);
	rough = mix(rough, 0.16, fres * win);

	ALBEDO = albedo;
	METALLIC = metal;
	ROUGHNESS = clamp(rough, 0.03, 0.85);
	// faint continuous sky bounce keeps the tower a solid blue-grey mass at
	// night instead of a hollow neon cage
	vec3 body_glow = u_sky_tint * 0.95;
	EMISSION = cap ? vec3(0.0) : (emis * u_emissive + body_glow);
	AO = mix(0.72, 1.0, win);
	AO_LIGHT_AFFECT = 0.35;

	vec3 ntex = texture(u_normal, UV * u_normal_scale + vec2(u_seed * 0.13)).rgb;
	NORMAL_MAP = mix(vec3(0.5), ntex, 0.65 + 0.35 * win);
	NORMAL_MAP_DEPTH = u_normal_depth;
}
