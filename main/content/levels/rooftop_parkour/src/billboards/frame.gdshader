shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// ============================================================================
//  frame.gdshader — painted structural steel for billboard frames & trusses
//
//  Procedural: panel seams, bolts, brushed grain, rust runs, chipped paint,
//  grime in the crevices.  A generated normal map adds the micro relief that
//  the flat boxes would otherwise lack.  No flat colours anywhere.
// ============================================================================

uniform vec3 base_col : source_color = vec3(0.20, 0.22, 0.25);
uniform vec3 rust_col : source_color = vec3(0.36, 0.15, 0.06);
uniform float seed = 0.0;
uniform float rust_amount : hint_range(0.0, 1.5) = 0.55;
uniform float grime : hint_range(0.0, 1.5) = 0.65;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.48;
uniform float metalness : hint_range(0.0, 1.0) = 0.72;
uniform float panel_scale = 1.0;
uniform sampler2D normal_tex : hint_normal;
uniform float normal_strength : hint_range(0.0, 4.0) = 1.15;
varying flat vec3 vseed;

float h21(vec2 p) {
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
	return mix(0.5, mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
		mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y), _fade);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	vseed = COLOR.rgb;
}

void fragment() {
	vec2 uv = UV * panel_scale;
	float s = seed * 13.7 + vseed.r * 9.0;
	float px = max(length(fwidth(uv)), 0.0004);
	float detail = 1.0 - smoothstep(0.02, 0.16, px);

	// ---------------------------------------------------------- base metal
	vec3 col = base_col;
	// brushed grain along the dominant axis
	float brush = vnoise(vec2(uv.x * 1.5, uv.y * 9.0) + s);
	float brush2 = vnoise(vec2(uv.x * 12.0, uv.y * 34.0) + s * 1.7);
	col *= 0.86 + 0.18 * brush + 0.07 * brush2 * detail;
	// broad blotches (weathered paint)
	float blotch = fbm(uv * 0.42 + s);
	col *= 0.86 + 0.28 * blotch;
	// paint hue drift between panels
	vec2 cell = floor(uv / vec2(1.5, 1.05));
	float rnd = h21(cell + s);
	col = mix(col, col * 1.12 + base_col * 0.10, rnd * 0.35);

	// ------------------------------------------------------- panel seams
	vec2 puv = uv / vec2(1.5, 1.05);
	vec2 pf = fract(puv);
	vec2 pw = max(fwidth(puv), vec2(0.0002));
	float ex = min(pf.x, 1.0 - pf.x) / pw.x;
	float ey = min(pf.y, 1.0 - pf.y) / pw.y;
	float seam = (1.0 - smoothstep(1.0, 2.2, ex)) + (1.0 - smoothstep(1.0, 2.2, ey));
	seam = clamp(seam, 0.0, 1.0) * (1.0 - smoothstep(0.05, 0.25, px)) * 0.38;
	float bevel = clamp(1.0 - min(ex, ey) * 0.4, 0.0, 1.0);

	// ------------------------------------------------- rust streaks & chips
	float streak_seed = h21(vec2(cell.x * 3.0 + s, 7.0));
	float run = smoothstep(0.55, 0.95, vnoise(vec2(uv.x * 5.0 + streak_seed * 30.0, uv.y * 0.55 + s)));
	run *= smoothstep(0.2, 0.9, uv.y) * (0.4 + 0.6 * streak_seed) * rust_amount;
	// chips: hard edged patches of bare metal
	float chip_n = fbm(uv * 2.3 + s * 2.0);
	float chips = smoothstep(0.62, 0.70, chip_n) * rust_amount * (1.0 - smoothstep(0.05, 0.3, px));
	// rust bloom inside chips
	vec3 rust = mix(rust_col, rust_col * 0.55 + vec3(0.20, 0.09, 0.03), vnoise(uv * 18.0));
	col = mix(col, rust, clamp(run * 0.85 + chips * 0.55, 0.0, 1.0));

	// -------------------------------------------------------- grime & soot
	float crevice = clamp(seam * 0.9 + (1.0 - bevel) * 0.3, 0.0, 1.0);
	float soot = fbm(uv * 0.9 + 3.0 + s) * grime;
	col *= 1.0 - clamp(crevice * 0.55 + soot * 0.28, 0.0, 0.8);
	// rain wash channels brighten the paint slightly in the middle of panels
	float wash = smoothstep(0.55, 0.9, vnoise(vec2(uv.x * 3.0, uv.y * 0.3 + s)));
	col *= 1.0 + wash * 0.10;

	// ------------------------------------------------------------- bolts
	vec2 bsc = fract(puv) - 0.5;
	vec2 bpos = abs(bsc) * vec2(1.5, 1.05);
	float bolt = 1.0 - smoothstep(0.030, 0.052, min(bpos.x, bpos.y));
	bolt *= step(0.60, h21(cell * 1.7 + s));
	col = mix(col, vec3(0.30, 0.30, 0.31), bolt * 0.8 * detail);
	col *= 1.0 - bolt * 0.35 * (1.0 - detail);

	// ------------------------------------------------------------ lighting
	NORMAL_MAP = texture(normal_tex, uv * 0.55).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ALBEDO = col;
	ROUGHNESS = clamp(roughness_base + chips * 0.30 + run * 0.35 - wash * 0.12, 0.05, 1.0);
	METALLIC = mix(metalness, 0.95, clamp(chips * 0.8 + run * 0.3, 0.0, 1.0));
	SPECULAR = 0.45;
	AO = 1.0 - clamp(crevice * 0.55 + bolt * 0.18, 0.0, 0.85);
	AO_LIGHT_AFFECT = 0.4;
}
