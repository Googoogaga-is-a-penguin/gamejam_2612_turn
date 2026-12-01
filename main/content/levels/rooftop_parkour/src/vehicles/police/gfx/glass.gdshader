shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Opaque armoured glazing: dark tinted laminate with rain film, wiper arcs and
// heavy specular response so the cabin reads at night.

uniform vec3 tint : source_color = vec3(0.028, 0.042, 0.058);
uniform float dirt : hint_range(0.0, 1.0) = 0.55;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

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
		p = p * 2.1 + vec2(3.7, 14.1);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	float streak = smoothstep(0.50, 0.86, fbm(vec2(UV.x * 6.5, UV.y * 0.8)));
	float film = fbm(UV * 3.2 + 5.0);
	vec3 base = mix(tint, vec3(0.30, 0.29, 0.27), streak * dirt * 0.55);
	base = mix(base, vec3(0.10, 0.11, 0.12), film * 0.18);
	ALBEDO = base;
	METALLIC = 0.72;
	ROUGHNESS = clamp(0.055 + streak * dirt * 0.28 + film * 0.05, 0.03, 0.52);
	SPECULAR = 0.92;
	NORMAL_MAP = texture(normal_tex, UV * 3.0).rgb;
	NORMAL_MAP_DEPTH = 0.35;
}
