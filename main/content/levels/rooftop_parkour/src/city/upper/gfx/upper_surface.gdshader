// Upper-city uber surface.
//
// One shader, nine fixed material keys (kind):
//   0 facade_a         punched corporate facade (stone/metal frame + real window grid)
//   1 facade_b         darker secondary skin (ribbon glass + spandrel bands)
//   2 facade_glass     full curtain wall, opaque fake glass with bright interiors
//   3 concrete         clean pale concrete, tight panel joints
//   4 metal            brushed steel / aluminium ribs and trusses
//   5 roof             dark roof membrane, seams, puddles
//   6 neon             emissive strips / billboard backplate / sign glyphs, time driven
//   7 billboard_frame  matte sign housing + maintenance steel
//   8 ground_wet       wet plaza / street concrete
//
// Vertex conventions match the project's MB / city-core mesh layout:
//   UV     metres, per-face projected (billboards use explicit 0..1 UVs)
//   COLOR  linear tint; COLOR.a is an emission multiplier (1 = plain surface)
//
// All glass is OPAQUE.  Interior light, blinds and sky reflection are shader maths.

shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform int kind : hint_range(0, 8) = 0;
uniform float night : hint_range(0.0, 1.0) = 1.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.78;
uniform float glow_scale = 1.0;
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.34;
uniform vec3 sky_tint : source_color = vec3(0.050, 0.070, 0.115);
uniform vec3 horizon_tint : source_color = vec3(0.115, 0.105, 0.155);

varying vec3 vpos;
varying vec3 vnrm;
varying vec3 vcol;
varying float vglow;
varying vec2 vuv;
varying vec3 vwpos;

// ------------------------------------------------------------------ hash
float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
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

// Surface-gradient bump mapping; works without tangents or textures.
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

void vertex() {
	vpos = VERTEX;
	vnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcol = COLOR.rgb;
	vglow = COLOR.a;
	vuv = UV;
	vwpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// ------------------------------------------------------------------ windows
// Corporate punched facade: generous glass, thin dark frames, banded floors.
void windows_punched(vec2 uv, out vec3 emis, out float mask, out float frame, out float reflect) {
	vec2 bay = vec2(3.15, 3.75);
	float open_x = 0.70;
	float open_y = 0.62;
	float sill = 0.72;
	vec2 cell = uv / bay;
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	float fy0 = sill / bay.y;
	float fy1 = clamp(fy0 + open_y * (bay.y - sill) / bay.y, 0.0, 0.96);
	vec2 lo = vec2(0.5 - open_x * 0.5, fy0);
	vec2 hi = vec2(0.5 + open_x * 0.5, fy1);
	vec2 w = smoothstep(lo, lo + 0.004, f) * (1.0 - smoothstep(hi - 0.004, hi, f));
	mask = w.x * w.y;
	vec2 e = min(f, 1.0 - f);
	frame = 1.0 - smoothstep(0.012, 0.030, min(e.x, e.y));
	// recessed reveal: luminous only deeper inside the opening
	float ex = min(f.x - lo.x, hi.x - f.x) * bay.x;
	float ey = min(f.y - lo.y, hi.y - f.y) * bay.y;
	float recess = smoothstep(0.0, 0.05, min(ex, ey));

	float r = h12(id * vec2(1.0, 1.0) + vec2(3.1, 7.7));
	float r2 = h12(id * 2.7 + vec2(11.0, 5.0));
	float r3 = h12(id * 5.3 + vec2(2.0, 13.0));
	float floor_id = floor(cell.y);
	float office = step(0.74, h11(floor_id * 0.37 + 2.0));
	float lit = step(1.0 - lit_ratio, r);
	lit = max(lit, office * step(0.42, r2));
	lit *= 1.0 - step(0.965, r3);
	lit *= 1.0 - step(0.985, fract(TIME * 0.31 + r * 7.0));

	vec3 warm = vec3(1.00, 0.72, 0.44);
	vec3 neutral = vec3(0.86, 0.91, 0.98);
	vec3 cool = vec3(0.50, 0.76, 1.00);
	vec3 c = mix(neutral, warm, step(0.55, r2));
	c = mix(c, cool, step(0.74, r3));
	c = mix(c, vec3(0.95, 0.30, 0.62), step(0.975, r2) * 0.45);

	float g = clamp((f.y - lo.y) / max(hi.y - lo.y, 0.001), 0.0, 1.0);
	float grad = mix(0.28, 1.0, smoothstep(0.0, 1.0, g));
	float blind = step(0.60, r3);
	float stripes = mix(1.0, 0.38 + 0.62 * step(0.5, fract(g * 5.0 + r)), blind);
	float desk = mix(1.0, 0.55, step(0.3, g) * step(g, 0.38) * step(0.62, r2));
	emis = c * lit * (0.30 + 0.45 * r2) * grad * stripes * desk * mix(0.18, 1.0, recess);
	emis += vec3(0.014, 0.020, 0.030) * (1.0 - lit) * (0.3 + 0.7 * g) * recess;
	reflect = mix(0.15, 0.75, smoothstep(0.0, 1.0, g));
}

// Opaque curtain wall: full-height panes, bright office floors, distant sky sheen.
void windows_curtain(vec2 uv, out vec3 emis, out float mask, out float frame, out float reflect) {
	vec2 pane = vec2(2.65, 3.90);
	vec2 cell = uv / pane;
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	vec2 e = min(f, 1.0 - f) * pane;
	float mull = 1.0 - smoothstep(0.035, 0.115, min(e.x, e.y));
	float transom = 1.0 - smoothstep(0.025, 0.075, min(e.y, pane.y - e.y));
	frame = max(mull, transom * 0.8);
	mask = 1.0 - frame;

	float r = h12(id * vec2(1.0, 1.0) + vec2(5.3, 1.7));
	float r2 = h12(id * 2.3 + vec2(3.0, 9.0));
	float r3 = h12(id * 7.1 + vec2(13.0, 2.0));
	float floor_id = floor(cell.y);
	float office = step(0.55, h11(floor_id * 0.29 + 7.0));
	float lit = step(1.0 - lit_ratio, r);
	lit = max(lit, office * step(0.24, r2));
	lit *= 1.0 - step(0.955, r3);
	lit *= 1.0 - step(0.988, fract(TIME * 0.19 + r * 11.0));

	vec3 warm = vec3(1.00, 0.76, 0.48);
	vec3 neutral = vec3(0.84, 0.92, 1.00);
	vec3 cool = vec3(0.48, 0.78, 1.00);
	vec3 c = mix(neutral, warm, step(0.58, r2));
	c = mix(c, cool, step(0.78, r3));
	// corporate accent: whole office floors glow cyan-white
	c = mix(c, vec3(0.55, 0.95, 1.00), office * 0.45);

	float g = f.y;
	float grad = mix(0.45, 1.0, smoothstep(0.0, 0.85, g));
	float blinds = mix(1.0, 0.30 + 0.70 * step(0.46, fract(g * 6.0 + r)), step(0.68, r3));
	float ceiling = smoothstep(0.0, 0.10, min(f.y, pane.y - f.y));
	emis = c * lit * (0.32 + 0.42 * r2) * grad * blinds * ceiling * vglow;
	// ceiling luminaire bar: a crisp bright line at the top of every lit pane
	emis += c * lit * smoothstep(0.16, 0.05, abs(g - 0.90)) * 0.18 * vglow;
	// meeting-room silhouettes: dark table / partition bands
	float part = step(0.42, fract(f.x * 2.0 + r * 0.4)) * step(0.18, g) * step(g, 0.58) * step(0.72, r2);
	emis *= 1.0 - part * 0.55;
	emis += vec3(0.012, 0.017, 0.026) * (1.0 - lit) * (0.25 + 0.75 * g);
	reflect = 0.35 + 0.65 * smoothstep(0.0, 1.0, g);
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
	vec3 n_w = normalize(vnrm);
	vec3 alb = vcol;
	float rough = 0.55;
	float metal = 0.0;
	vec3 emis = vec3(0.0);
	if (kind <= 2) {
		vec2 pane = (kind == 2) ? vec2(2.65, 3.90) : vec2(3.15, 3.75);
		vec2 cell = vuv / pane;
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		float frame = (kind == 2)
			? (1.0 - step(0.04, min(f.x, 1.0 - f.x)) * step(0.03, min(f.y, 1.0 - f.y)))
			: (1.0 - step(0.15, f.x) * step(f.x, 0.85) * step(0.20, f.y) * step(f.y, 0.86));
		float mask = 1.0 - frame;
		float r = h12(id + vec2(5.3, 1.7));
		float r2 = h12(id * 2.3 + vec2(3.0, 9.0));
		float r3 = h12(id * 7.1 + vec2(13.0, 2.0));
		float office = step(0.60, h11(id.y * 0.31 + 5.0));
		float lit = max(step(1.0 - lit_ratio, r), office * step(0.32, r2)) * (1.0 - step(0.96, r3));
		vec3 c = mix(vec3(0.86, 0.92, 1.0), vec3(1.0, 0.74, 0.46), step(0.56, r2));
		c = mix(c, vec3(0.50, 0.80, 1.0), step(0.76, r3));
		float om = 1.0 - clamp(abs(dot(n_w, VIEW)), 0.0, 1.0);
		vec3 sky = mix(sky_tint, horizon_tint, clamp(n_w.y * 1.6 + 0.35, 0.0, 1.0));
		alb = mix(max(alb, vec3(0.12, 0.15, 0.20)), vec3(0.010, 0.015, 0.024), mask * 0.82);
		emis = c * (lit * mask * (0.35 + 0.45 * f.y) * vglow) + sky * (mask * (0.14 + 0.45 * om * om * om));
		metal = mix(0.25, 0.82, mask);
		rough = mix(0.52, 0.08, mask);
	} else if (kind == 6) {
		float fl = 0.55 + 0.65 * abs(fract((vuv.y + TIME * 11.0) / 22.0) - 0.5);
		emis = alb * ((0.85 + 1.55 * vglow) * fl * glow_scale);
		alb *= 0.22; rough = 0.28; metal = 0.15;
	} else if (kind == 7) {
		bool scr = vuv.x > -0.02 && vuv.x < 1.02 && vuv.y > -0.02 && vuv.y < 1.02;
		if (scr) {
			float edge = min(min(vuv.x, 1.0 - vuv.x), min(vuv.y, 1.0 - vuv.y));
			float panel = step(0.08, edge);
			float glyph = step(0.52, h12(floor(vuv * vec2(23.0, 15.0)) + 7.0));
			vec3 sc = vcol * 2.6 * (0.15 + glyph * 1.5);
			emis = sc * panel * (0.65 + 0.65 * vglow);
			alb = mix(vec3(0.22, 0.25, 0.28), sc * 0.18, panel);
			rough = mix(0.65, 0.16, panel);
		} else {
			metal = 0.75; rough = 0.52;
		}
	} else if (kind == 4) {
		metal = 0.90; rough = 0.34;
	} else {
		rough = (kind == 8 || kind == 5) ? 0.35 : 0.72;
	}
	if (kind != 6) {
		emis += alb * mix(0.10, 0.22, max(n_w.y, 0.0)) * (0.55 + 0.45 * night);
	}
	ALBEDO = sw_storm_shade(max(alb, vec3(0.004)), emis * glow_scale, n_w, vwpos, CAMERA_POSITION_WORLD, rough, metal);
#else
	vec3 n_w = normalize(vnrm);
	vec3 alb = vcol;
	float rough = 0.55;
	float metal = 0.0;
	vec3 emis = vec3(0.0);
	float hgt = 0.0;
	float bump = 0.0;
	float ao = 1.0;

	float grime = clamp(fbm(vuv * 0.30) * 0.7 + vnoise(vec2(vuv.x * 1.8, vuv.y * 0.10)) * 0.3, 0.0, 1.0);
	// upper city is cleaner than the lower city: grime mostly at the base
	float low = smoothstep(14.0, 0.0, vuv.y) * 0.28;

	if (kind == 2) {
		// full curtain wall -------------------------------------------------
		vec3 wem = vec3(0.0);
		float mask = 0.0;
		float frame = 0.0;
		float reflect = 0.0;
		windows_curtain(vuv, wem, mask, frame, reflect);
		float lod = clamp(max(fwidth(vuv.x / 2.65), fwidth(vuv.y / 3.90)) * 2.5, 0.0, 1.0);
		vec3 base = max(alb, vec3(0.10, 0.13, 0.17));
		alb = mix(base, vec3(0.34, 0.40, 0.48), frame * 0.9);
		alb = mix(alb, vec3(0.010, 0.014, 0.022), mask * 0.62);
		emis = wem * mix(0.55, 0.25 + 0.30 * mask, lod);
		metal = mix(0.42, 0.88, mask);
		rough = mix(0.30, 0.055, mask) + 0.04 * (1.0 - lod);
		hgt = frame * 0.8 + mask * 0.15;
		bump = 0.22;
		// fake sky reflection: brighter towards grazing angles, tinted horizon
		float fres = pow(1.0 - clamp(dot(n_w, VIEW), 0.0, 1.0), 3.2);
		vec3 sky = mix(sky_tint, horizon_tint, clamp(n_w.y * 1.6 + 0.35, 0.0, 1.0));
		emis += (sky * 0.55 + vec3(0.012, 0.016, 0.024)) * (0.25 + 0.65 * fres) * (1.0 - lit_ratio * 0.35);
		// rain film on the panes
		float drop = smoothstep(0.76, 0.94, vnoise(vuv * 3.1 + vec2(vuv.y * 0.7, 0.0))) * wetness;
		emis += vec3(0.05, 0.07, 0.10) * drop * 0.4;
		alb *= 1.0 - 0.18 * smoothstep(0.55, 0.95, grime) * (0.3 + low);
		ao = 1.0 - low * 0.5;
	} else if (kind == 0 || kind == 1) {
		// punched corporate facade / darker secondary skin -------------------
		vec3 wem = vec3(0.0);
		float mask = 0.0;
		float frame = 0.0;
		float reflect = 0.0;
		windows_punched(vuv, wem, mask, frame, reflect);
		float lod = clamp(max(fwidth(vuv.x / 3.15), fwidth(vuv.y / 3.75)) * 2.5, 0.0, 1.0);
		vec3 wall = alb;
		// stone / precast panel joints every 1.55 m
		vec2 pj = vuv / vec2(1.55, 1.55);
		vec2 pf = abs(fract(pj) - 0.5);
		float joint = smoothstep(0.468, 0.5, max(pf.x, pf.y)) * (1.0 - lod);
		wall *= 1.0 - joint * 0.16;
		// spandrel band under every floor line
		float band = smoothstep(0.75, 0.98, fract(vuv.y / 3.75)) * (1.0 - mask);
		wall = mix(wall, wall * vec3(0.72, 0.78, 0.88), band * 0.35);
		alb = mix(wall, alb * 2.3, frame * 0.45);
		alb = mix(alb, vec3(0.008, 0.012, 0.020), mask * 0.92);
		emis = wem * vglow;
		metal = mix(0.10, 0.70, mask);
		rough = mix(0.62, 0.10, mask);
		hgt = joint * 0.6 + frame * 0.35 + mask * 0.1;
		bump = 0.35;
		if (kind == 1) {
			// curtain-wall-like ribbon: darker, more glass, horizontal spandrels
			vec2 ribbon = vuv / vec2(3.4, 3.75);
			float span = smoothstep(0.18, 0.30, abs(fract(ribbon.y) - 0.5));
			alb = mix(alb, alb * 0.55, span * 0.4);
			emis *= mix(0.45, 1.0, span);
			metal = mix(metal, 0.72, 0.25);
		}
		alb *= 1.0 - (grime * 0.22 + low * 0.35);
		ao = 1.0 - low * 0.45;
	} else if (kind == 3) {
		// concrete -----------------------------------------------------------
		vec2 t = vuv / vec2(2.4, 1.8);
		vec2 f = abs(fract(t) - 0.5);
		float joint = smoothstep(0.47, 0.5, max(f.x, f.y));
		alb *= 0.86 + 0.18 * h12(floor(t)) + 0.12 * fbm(vuv * 0.45);
		alb *= 1.0 - joint * 0.32;
		alb *= 1.0 - (grime * 0.20 + low * 0.30);
		hgt = joint * 0.7 + fbm(vuv * 0.9) * 0.35;
		bump = 0.3;
		rough = 0.74;
		ao = 1.0 - low * 0.35;
	} else if (kind == 4) {
		// metal --------------------------------------------------------------
		float brush = vnoise(vec2(vuv.x * 0.20, vuv.y * 22.0));
		alb *= 0.82 + 0.28 * brush;
		vec2 seam = abs(fract(vuv / vec2(1.4, 0.9)) - 0.5);
		float s = smoothstep(0.47, 0.5, max(seam.x, seam.y));
		alb *= 1.0 - s * 0.28;
		metal = 0.92;
		rough = 0.26 + 0.20 * brush;
		hgt = s * 0.7 + brush * 0.25;
		bump = 0.3;
		float fres = pow(1.0 - clamp(dot(n_w, VIEW), 0.0, 1.0), 4.0);
		emis += horizon_tint * fres * 0.28 * night;
	} else if (kind == 5) {
		// roof ---------------------------------------------------------------
		vec2 t = vuv / vec2(3.0, 3.0);
		vec2 f = abs(fract(t) - 0.5);
		float seam = smoothstep(0.48, 0.5, max(f.x, f.y));
		alb *= 0.84 + 0.26 * fbm(vuv * 0.55 + 3.0) * 0.5;
		alb *= 1.0 - seam * 0.22;
		float pud = smoothstep(0.60, 0.82, fbm(vuv * 0.10 + 7.0));
		alb *= 1.0 - pud * 0.35;
		rough = mix(0.82, 0.10, pud);
		metal = pud * 0.35;
		hgt = seam * 0.4 + pud * 0.2;
		bump = 0.2;
	} else if (kind == 6) {
		// neon / glowing screen ----------------------------------------------
		float pulse = 0.78 + 0.22 * sin(TIME * 2.1 + vuv.y * 0.035 + vuv.x * 0.012);
		float flick = 1.0;
		float fseq = fract(TIME * 0.37 + vuv.x * 0.0017 + vuv.y * 0.0009);
		flick *= 1.0 - 0.55 * step(0.992, fseq);
		// energy travelling along the strip
		float flow = 0.28 + 0.72 * smoothstep(0.0, 0.42, abs(fract((vuv.y + TIME * 11.0) / 22.0) - 0.5));
		// vertical scan streaks flowing downward
		float scan = 0.78 + 0.22 * sin(vuv.y * 9.0 + TIME * 8.0);
		vec3 c = alb;
		float lum = max(c.r, max(c.g, c.b));
		emis = c * (0.85 + 1.55 * vglow) * pulse * flick * flow * scan * glow_scale;
		// white-hot core
		emis += vec3(lum) * 0.22 * vglow;
		alb = c * 0.22;
		rough = 0.28;
		metal = 0.15;
		// broad glow bloom around the strip (haze in the air)
		emis += c * 0.30 * vglow;
	} else if (kind == 7) {
		// billboard housing / maintenance steel ------------------------------
		// The screen quad carries explicit 0..1 UVs; everything else is metre-UV.
		vec2 buv = vuv;
		bool screen = buv.x > -0.02 && buv.x < 1.02 && buv.y > -0.02 && buv.y < 1.02;
		if (screen) {
			vec2 b = min(buv, vec2(1.0) - buv);
			float edge = min(b.x, b.y);
			float frame = 1.0 - smoothstep(0.055, 0.078, edge);
			float panel = 1.0 - smoothstep(0.078, 0.115, edge);
			float band = floor(buv.y * 5.0 + 0.3);
			vec3 col = mix(vcol * 3.0, vec3(1.0), 0.08);
			col = mix(col, vec3(1.0, 0.16, 0.55), step(0.70, h11(band + 3.0)) * 0.50);
			col = mix(col, vec3(0.20, 0.85, 1.0), step(0.80, h11(band * 1.7 + 2.0)) * 0.40);
			float rows = floor(buv.y * 15.0);
			float cols = floor(buv.x * 23.0);
			float glyph = step(0.52, h12(vec2(cols, rows) + 7.0));
			glyph *= step(0.16, buv.x) * step(buv.x, 0.84) * step(0.20, buv.y) * step(buv.y, 0.80);
			float scan = 0.78 + 0.22 * smoothstep(0.35, 0.50, fract(buv.y * 90.0));
			vec3 sign_col = col * (0.12 + glyph * 1.8) * scan;
			float sweep = exp(-pow(fract(buv.x * 0.7 + buv.y * 0.2 - TIME * 0.035) - 0.5, 2.0) * 30.0);
			sign_col += col * sweep * 0.5;
			emis = sign_col * panel * (0.65 + 0.65 * vglow);
			alb = mix(vec3(0.045, 0.05, 0.058), sign_col * 0.18, panel);
			alb = mix(alb, vec3(0.26, 0.29, 0.32), frame);
			rough = mix(0.72, 0.16, panel);
			metal = 0.10;
			hgt = frame * 0.1 + panel * 0.025;
		} else {
			float brush = vnoise(vec2(vuv.x * 0.4, vuv.y * 14.0));
			alb *= 0.72 + 0.26 * brush;
			vec2 panel2 = abs(fract(vuv / vec2(2.0, 1.2)) - 0.5);
			float seam = smoothstep(0.46, 0.5, max(panel2.x, panel2.y));
			alb *= 1.0 - seam * 0.35;
			metal = 0.75;
			rough = 0.48 + 0.16 * brush;
			hgt = seam * 0.6;
			bump = 0.35;
			emis = alb * vglow * 0.25 * night;
		}
	} else {
		// wet plaza / street (preview ground) --------------------------------
		float agg = fbm(vuv * 5.0) * 0.65 + vnoise(vuv * 31.0) * 0.35;
		alb *= 0.62 + 0.5 * agg;
		vec2 t = vuv / vec2(2.6, 2.6);
		float joint = smoothstep(0.47, 0.5, max(abs(fract(t.x) - 0.5), abs(fract(t.y) - 0.5)));
		alb *= 1.0 - joint * 0.4;
		float pud = smoothstep(0.55, 0.78, fbm(vuv * 0.085 + 4.0)) * wetness;
		alb *= 1.0 - pud * 0.45;
		rough = mix(0.72, 0.08, pud);
		metal = pud * 0.45;
		hgt = joint * 0.5 + agg * 0.3 + pud * 0.2;
		bump = 0.45;
	}

	// rain runoff on vertical surfaces
	if (abs(n_w.y) < 0.45) {
		float run = vnoise(vec2(vuv.x * 22.0, vuv.y * 0.6 + TIME * 0.22));
		alb *= 1.0 - 0.08 * smoothstep(0.65, 0.92, run) * wetness;
		rough = mix(rough, rough * 0.55, smoothstep(0.65, 0.92, run) * wetness);
	}

	ALBEDO = max(alb, vec3(0.004));
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	SPECULAR = 0.48;
	if (kind != 6) {
		// Upper-city bounce fill: keeps clean concrete/metal readable at night.
		float fill = mix(0.10, 0.22, max(n_w.y, 0.0));
		emis += alb * fill * (0.55 + 0.45 * night);
	}
	EMISSION = emis * glow_scale;
	AO = ao;
	AO_LIGHT_AFFECT = 0.28;

#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	if (kind <= 5 || kind == 8) {
		vec3 nb = bump_map(n_w, vpos, hgt, bump * 0.05);
		NORMAL = normalize((VIEW_MATRIX * vec4(nb, 0.0)).xyz);
	}
#endif
#endif
}
