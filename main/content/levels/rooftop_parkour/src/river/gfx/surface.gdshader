// River waterfront uber surface.
// One draw call covers quays, piers, pipes, railings, sheds, cranes, boat hulls and
// signage. All surface variation is procedural (multi-scale fbm + derivative bump),
// material family is carried in CUSTOM0.r, tint in COLOR, emissive strength in
// CUSTOM0.b. Everything is evaluated in METRES so design values transfer directly.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float night : hint_range(0.0, 1.0) = 1.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.9;
uniform float rain : hint_range(0.0, 1.0) = 0.8;
uniform float metres_per_unit = 0.547;
uniform float water_y_m = -8.0;
uniform vec3 horizon_col : source_color = vec3(0.055, 0.07, 0.10);

varying vec3 wpos;
varying vec3 wnrm;
varying vec2 suv;
varying flat vec4 par;   // mat, seed01, em01, style
varying vec3 vtint;

void vertex() {
	par = CUSTOM0 * 255.0;
	par.y /= 255.0;
	par.z /= 255.0;
	par.w /= 255.0;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	suv = UV;
	vtint = COLOR.rgb;
}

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
	return mix(0.5, mix(mix(h12(i), h12(i + vec2(1, 0)), u.x),
		mix(h12(i + vec2(0, 1)), h12(i + vec2(1, 1)), u.x), u.y), _fade);
}
float fbm2(vec2 p) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return vnoise(p);
#else
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 2; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec2(9.1, 3.7);
		a *= 0.5;
	}
	return s * 1.33;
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
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return s * 1.14;
#endif
}

// derivative bump mapping, no tangents needed (works on merged meshes)
vec3 bump_map(vec3 n, vec3 p, float h, float strength) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return n;
#else
	vec3 dpx = dFdx(p);
	vec3 dpy = dFdy(p);
	vec3 r1 = cross(dpy, n);
	vec3 r2 = cross(n, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	return normalize(abs(det) * n - grad * strength);
#endif
}

// vertical run-off streaks on walls
float streak(vec2 uv, float seedv) {
	float col = floor(uv.x * 7.0 + seedv * 13.0);
	float r = h12(vec2(col, seedv * 31.0));
	float s = vnoise(vec2(uv.x * 26.0, uv.y * 0.22 + seedv * 7.0));
	return smoothstep(0.45, 0.95, s) * (0.4 + 0.6 * r);
}

void fragment() {
	vec3 wp = wpos * metres_per_unit;   // metres
	vec3 n = normalize(wnrm);
	int mid = int(par.x + 0.5);
	float seedv = par.y;
	float emis = par.z;
	float style = par.w;
	float t = TIME;
	float dist = length(wpos - INV_VIEW_MATRIX[3].xyz) * metres_per_unit;

	// world projected surface coords (metres)
	vec2 uv = suv;
	float fine_fade = 1.0 - smoothstep(70.0, 200.0, dist);
	float mid_fade = 1.0 - smoothstep(400.0, 1400.0, dist);

	vec3 base = vtint;
	float metal = 0.0;
	float rough = 0.7;
	float em = 0.0;
	vec3 emc = vec3(0.0);
	float h = 0.0;
	vec3 nn = n;

	if (mid == 0) {
		// ---------------------------------------------------- concrete
		float coarse = fbm3(uv * 0.09 + seedv * 3.1);
		float midn = fbm2(uv * 0.55 + vec2(seedv * 7.0));
		float fine = vnoise(uv * 6.5 + seedv * 2.0);
		float panel_u = abs(fract(uv.x * 0.42) - 0.5);
		float panel_v = abs(fract(uv.y * 0.31) - 0.5);
		float seam = smoothstep(0.47, 0.5, panel_u) + smoothstep(0.47, 0.5, panel_v);
		vec3 c = base * (0.62 + coarse * 0.35 + midn * 0.12);
		c *= 0.86 + fine * fine_fade * 0.22;
		c *= 1.0 - seam * 0.35 * (0.4 + midn * 0.6);
		// cracks
		float crack = smoothstep(0.965, 1.0, vnoise(uv * vec2(1.1, 0.32) + seedv * 11.0));
		c *= 1.0 - crack * 0.55;
		// wet vertical streaks + dirty base
		float st = streak(uv, seedv) * (1.0 - smoothstep(0.3, 0.9, n.y));
		c *= 1.0 - st * 0.35;
		c = mix(c, c * vec3(0.55, 0.58, 0.5), 0.25 * midn);
		// algae / wet band just above the waterline
		float water_band = 1.0 - smoothstep(water_y_m + 0.2, water_y_m + 2.4, wp.y);
		float algae = water_band * (1.0 - smoothstep(0.25, 0.7, n.y)) * smoothstep(0.2, 0.65, midn);
		c = mix(c, vec3(0.045, 0.075, 0.048), algae * 0.85);
		// puddles on top-facing surfaces
		float pud = smoothstep(0.58, 0.78, fbm2(uv * 0.16 + seedv * 5.0)) * smoothstep(0.55, 0.95, n.y);
		c *= 1.0 - pud * 0.40;
		rough = mix(0.78, 0.22, pud) * mix(1.0, 0.55, wetness);
		h = (coarse * 0.6 + midn * 0.3 + fine * fine_fade * 0.35) * 0.03 - seam * 0.012;
		h += crack * 0.006;
	} else if (mid == 1) {
		// ---------------------------------------------------- steel panel
		float coarse = fbm3(uv * 0.22 + seedv * 9.0);
		float midn = fbm2(uv * 1.2);
		float scuff = vnoise(uv * vec2(14.0, 3.0) + seedv);
		vec3 c = base * (0.72 + coarse * 0.22 + midn * 0.10);
		float seams = smoothstep(0.475, 0.5, abs(fract(uv.x * 0.86) - 0.5))
			+ smoothstep(0.475, 0.5, abs(fract(uv.y * 0.55) - 0.5));
		c *= 1.0 - seams * 0.45;
		// rivet rows
		vec2 rv = fract(uv * vec2(2.2, 1.35)) - 0.5;
		float rivet = smoothstep(0.055, 0.02, length(rv)) * step(0.92, fract(uv.x * 0.35));
		c = mix(c, c * 1.5 + 0.03, rivet * 0.6);
		h = (coarse * 0.5 + midn * 0.4) * 0.02 - seams * 0.02 + rivet * 0.012;
		rough = mix(0.46, 0.62, midn) * mix(1.0, 0.6, wetness);
		metal = 0.35;
		// rust bleed
		float rust = smoothstep(0.52, 0.8, fbm2(uv * 0.35 + seedv * 17.0));
		c = mix(c, vec3(0.19, 0.085, 0.045), rust * 0.6);
		rough = mix(rough, 0.85, rust * 0.6);
		metal = mix(metal, 0.05, rust);
	} else if (mid == 2) {
		// ---------------------------------------------------- painted metal
		float coarse = fbm3(uv * 0.5 + seedv * 2.0);
		float chipn = fbm2(uv * 2.6 + seedv * 8.0);
		vec3 c = base * (0.80 + coarse * 0.18);
		float chip = smoothstep(0.62, 0.72, chipn);
		c = mix(c, vec3(0.22, 0.17, 0.14) * (0.6 + fine_fade), chip * 0.7);
		c *= 0.94 + vnoise(uv * 9.0) * fine_fade * 0.12;
		rough = mix(0.42, 0.7, chip) * mix(1.0, 0.55, wetness);
		metal = 0.18;
		h = coarse * 0.008 + chip * 0.004;
	} else if (mid == 3) {
		// ---------------------------------------------------- rust / pipe
		float coarse = fbm3(uv * 0.7 + seedv * 4.0);
		float midn = fbm2(uv * 3.1 + seedv);
		float flake = smoothstep(0.55, 0.75, midn);
		vec3 c = mix(vec3(0.20, 0.09, 0.045), vec3(0.34, 0.17, 0.08), coarse);
		c *= 0.7 + midn * 0.5;
		c *= 1.0 - flake * 0.3;
		rough = 0.82;
		metal = 0.1;
		h = coarse * 0.012 + flake * 0.006;
	} else if (mid == 4) {
		// ---------------------------------------------------- neon tube
		float seg = vnoise(vec2(uv.x * 1.7, seedv * 9.0));
		float dead = step(0.90, h12(vec2(floor(uv.x * 0.8), seedv * 3.0)));
		float flick = 0.82 + 0.18 * sin(t * (5.0 + seedv * 9.0) + seedv * 30.0);
		flick *= 0.9 + 0.1 * vnoise(vec2(t * 8.0, seedv));
		float pulse = 0.75 + 0.25 * sin(t * 0.9 + uv.x * 0.08);
		emc = base * (2.2 + 4.0 * emis) * pulse * flick * (1.0 - dead * 0.95);
		em = 1.0;
		base *= 0.16;
		rough = 0.3;
	} else if (mid == 5) {
		// ---------------------------------------------------- glass / windows
		vec2 cell = uv / vec2(1.55, 1.9);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		float pane = step(0.08, f.x) * step(f.x, 0.92) * step(0.12, f.y) * step(f.y, 0.88);
		float lr = h12(id + seedv * 13.0);
		float lit = step(0.42, lr) * pane;
		vec3 warm = vec3(1.0, 0.62, 0.30);
		vec3 cool = vec3(0.45, 0.66, 1.0);
		vec3 wc = mix(warm, cool, step(0.55, h12(id * 1.7 + 3.0)));
		float blind = 0.55 + 0.45 * step(0.5, fract(f.y * 9.0 + lr * 5.0));
		emc = wc * lit * (0.55 + 0.85 * h12(id + 7.0)) * blind * (1.4 + emis * 2.0);
		base = mix(vec3(0.018, 0.030, 0.038), vec3(0.05, 0.09, 0.11), pane);
		rough = 0.08;
		metal = 0.2;
		em = 1.0;
		float frame = (1.0 - pane) * smoothstep(0.0, 0.03, min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)));
		base = mix(base, vec3(0.06, 0.06, 0.065), frame * 0.8);
		emc *= 1.0 - frame * 0.8;
	} else if (mid == 6) {
		// ---------------------------------------------------- rubber / fender
		float coarse = fbm2(uv * 2.0 + seedv * 6.0);
		base *= 0.55 + coarse * 0.35;
		rough = 0.9;
		metal = 0.0;
		h = coarse * 0.01;
	} else if (mid == 7) {
		// ---------------------------------------------------- dock wood
		vec2 plank = uv * vec2(0.7, 3.2);
		float pid = floor(plank.y);
		float gap = smoothstep(0.47, 0.5, abs(fract(plank.y) - 0.5));
		float grain = vnoise(vec2(plank.x * 2.2 + pid * 1.7, plank.y * 0.35));
		base *= 0.55 + grain * 0.55;
		base = mix(base, vec3(0.10, 0.075, 0.05), gap * 0.7);
		rough = 0.72;
		h = grain * 0.008 - gap * 0.006;
	} else if (mid == 8) {
		// ---------------------------------------------------- wet asphalt / paving
		float aggregate = vnoise(uv * 9.0);
		float coarse = fbm2(uv * 0.22 + seedv);
		float pud = smoothstep(0.52, 0.72, fbm2(uv * 0.11 + seedv * 4.0));
		base *= 0.55 + coarse * 0.3 + aggregate * fine_fade * 0.18;
		base = mix(base, base * 0.55, pud * 0.6);
		rough = mix(0.62, 0.12, pud) * mix(1.0, 0.6, wetness);
		h = aggregate * 0.004 * fine_fade + coarse * 0.01;
		// painted lane/stripe lines
		float stripe = step(0.94, fract(uv.y * 0.5 + seedv)) * step(abs(n.y), 0.5);
		stripe *= step(0.5, fract(uv.x * 0.13));
		base = mix(base, vec3(0.45, 0.36, 0.16), stripe * 0.35);
	} else if (mid == 9) {
		// ---------------------------------------------------- animated screen / sign
		vec2 sc = uv * 0.5;
		sc.y += floor(t * 16.0) * 0.0;
		float scan = 0.75 + 0.25 * sin(uv.y * 40.0 - t * 3.0);
		float bars = 0.0;
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float row = floor(uv.y * (3.0 + fi));
			float rn = h12(vec2(row, seedv * 7.0 + fi + floor(t * 0.4)));
			float bx = step(rn, abs(fract(uv.x * (0.35 + rn * 0.5) + rn)));
			bars += bx * step(fract(uv.y * (3.0 + fi)), 0.28) * (0.5 + 0.5 * rn);
		}
		vec3 sc_col = mix(vec3(0.9, 0.2, 0.45), vec3(0.25, 0.75, 1.0), h12(vec2(seedv * 5.0, 1.0)));
		emc = sc_col * (0.35 + bars * 1.5) * scan * (1.4 + emis * 2.2);
		base *= 0.12;
		em = 1.0;
		rough = 0.18;
		h = 0.0;
	}

	// ------------------------------------------------------ finish
	float fres = pow(1.0 - clamp(dot(normalize(n), VIEW), 0.0, 1.0), 4.0);
	rough = mix(rough, 0.06, fres * 0.35 * wetness);
	nn = bump_map(n, wp, h, 0.9);
	NORMAL = normalize((VIEW_MATRIX * vec4(nn, 0.0)).xyz);

	// rain wetness darkening + sheen
	base *= mix(1.0, 0.82, wetness * 0.55);
	ALBEDO = base;
	METALLIC = clamp(metal, 0.0, 0.5);
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	SPECULAR = 0.5;
	EMISSION = emc * em;

	// distance haze so 1.5 km of waterfront does not read as a black cutout
	float hz = 1.0 - exp(-dist * 0.00065 - dist * dist * 2.2e-8);
	EMISSION += horizon_col * hz * 0.055;
}
