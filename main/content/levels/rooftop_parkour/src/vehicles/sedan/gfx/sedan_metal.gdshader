shader_type spatial;
// Machined / brushed metal for nacelles, trim, grilles and undercarriage.
// Procedural brushed grain, turning marks, panel seams, scratches, oxidation
// and a tiling generated normal map.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 tint : source_color = vec3(0.20, 0.22, 0.25);
uniform vec3 tint_alt : source_color = vec3(0.10, 0.11, 0.13);
uniform vec3 edge_color : source_color = vec3(0.52, 0.56, 0.62);
uniform vec3 grime_color : source_color = vec3(0.012, 0.013, 0.016);
uniform float metallic_base : hint_range(0.0, 1.0) = 0.85;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.36;
uniform float brushed_strength : hint_range(0.0, 1.0) = 0.35;
uniform float scratch_strength : hint_range(0.0, 1.0) = 0.35;
uniform float grime_strength : hint_range(0.0, 1.0) = 0.45;
uniform float seam_scale = 2.2;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.9;
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(3.1, 8.7);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	// panel / segment seams measured in local metres
	vec2 g = lp.xz * seam_scale + lp.zy * 0.35;
	vec2 f = fract(g);
	vec2 d = min(f, 1.0 - f);
	float seam = smoothstep(0.0, 0.028, min(d.x, d.y));
	float seam_h = mix(1.0, seam, 0.72);

	// brushed grain runs around the lathe (U wraps the circumference)
	float brush = (vnoise(vec2(UV.x * 190.0, UV.y * 3.0 + lp.y * 2.0)) - 0.5) * brushed_strength;
	float brush2 = (vnoise(vec2(UV.x * 460.0, UV.y * 9.0)) - 0.5) * brushed_strength * 0.5;

	// machining rings on turned parts + random scratches
	float ring = sin(UV.y * 210.0 + fbm(lp.xz * 4.0) * 2.0) * 0.5 + 0.5;
	ring = smoothstep(0.72, 0.96, ring) * brushed_strength * 0.25;
	float s = vnoise(vec2(UV.x * 24.0 + UV.y * 9.0, UV.y * 2.2));
	float scratch = smoothstep(0.83, 0.965, s) * scratch_strength;

	// grime in recesses and oxidation bloom
	float grime_n = fbm(lp.zx * 2.1 + lp.zy * 1.4);
	float streak = fbm(vec2(lp.x * 4.0 + lp.z * 0.7, lp.y * 0.5));
	float grime = clamp((grime_n * 0.7 + smoothstep(0.58, 0.92, streak) * 0.35) * grime_strength, 0.0, 0.9);

	// edge wear catches light on chamfers
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2) * 0.6;

	vec3 col = mix(tint, tint_alt, (1.0 - seam) * 0.55 + grime_n * 0.22);
	col *= mix(0.62, 1.0, seam_h);
	col += (brush + brush2) * 0.25 + ring * 0.10;
	col = mix(col, edge_color, clamp(edge * 0.55 + scratch * 0.5, 0.0, 0.75));
	col = mix(col, grime_color, grime * 0.6);

	float wet = wetness * smoothstep(0.30, 0.82, fbm(vec2(lp.z * 2.4, lp.y * 1.7)));
	vec3 nm = texture(normal_tex, UV * vec2(1.45, 0.95)).rgb * 2.0 - 1.0;
	nm.xy *= mix(1.0, 0.5, seam);
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_strength * (0.6 + 0.4 * seam_h);

	ALBEDO = col;
	METALLIC = clamp(metallic_base * (1.0 - grime * 0.5) + scratch * 0.2, 0.0, 1.0);
	ROUGHNESS = clamp(roughness_base + (grime_n - 0.5) * 0.22 + grime * 0.28 - scratch * 0.20
		- wet * 0.22 + (1.0 - seam_h) * 0.18, 0.05, 0.96);
}
