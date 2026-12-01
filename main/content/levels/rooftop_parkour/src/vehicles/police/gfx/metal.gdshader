shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Armour / machined steel / gunmetal. Brushed anisotropic grain, oxide bloom in
// recesses, oil film around the drivetrain and a fine normal map for the
// close-up hotspots (10 m and closer).

uniform vec3 tint : source_color = vec3(0.17, 0.19, 0.22);
uniform float rough_base : hint_range(0.0, 1.0) = 0.42;
uniform float rust : hint_range(0.0, 1.0) = 0.16;
uniform float oil : hint_range(0.0, 1.0) = 0.24;
uniform float brushed : hint_range(0.0, 1.0) = 1.0;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.88;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_strength : hint_range(0.0, 3.0) = 0.9;

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = p * 2.07 + vec2(11.3, 5.7);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	// Brushed grain runs along the vehicle length on the flanks.
	float grain = fbm(vec2(UV.x * 2.5, UV.y * 90.0 * brushed));
	vec3 base = tint * (0.84 + grain * 0.34);

	float patina = fbm(UV * 1.35 + 7.0);
	float rustm = smoothstep(0.58, 0.83, patina) * rust;
	base = mix(base, vec3(0.30, 0.17, 0.10), rustm);
	float oilm = smoothstep(0.58, 0.86, fbm(UV * 2.6 + 3.0)) * oil;
	base = mix(base, vec3(0.030, 0.027, 0.025), oilm * 0.65);

	// Edge polishing: slight brightening where the normal turns away from up.
	float edge = smoothstep(-2.55, -1.2, lpos.y) * 0.06;

	ALBEDO = base + edge;
	METALLIC = clamp(metallic_base - rustm * 0.55, 0.0, 1.0);
	ROUGHNESS = clamp(rough_base + grain * 0.20 + rustm * 0.34 + oilm * 0.22, 0.06, 0.96);
	NORMAL_MAP = texture(normal_tex, UV * 2.2).rgb;
	NORMAL_MAP_DEPTH = normal_strength * (0.7 + rustm * 0.8);
}
