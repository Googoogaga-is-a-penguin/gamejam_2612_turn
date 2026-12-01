shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Wet rooftop slab used only by the vehicle preview: dark concrete, standing
// water that mirrors the neon kickers through SSR, and weather stains.

uniform vec3 concrete : source_color = vec3(0.045, 0.050, 0.058);
uniform vec3 puddle_col : source_color = vec3(0.010, 0.014, 0.020);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;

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
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(5.1, 11.7);
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float puddle = smoothstep(0.47, 0.62, fbm(p * 0.28 + 3.0));
	float grime = fbm(p * 1.6);
	vec3 base = mix(concrete * (0.75 + grime * 0.5), puddle_col, puddle);
	// Slab joints every 4 m.
	vec2 g = abs(fract(p / 4.0 + 0.5) - 0.5);
	float joint = 1.0 - smoothstep(0.004, 0.010, min(g.x, g.y) * 4.0);
	base *= 1.0 - joint * 0.55;
	ALBEDO = base;
	METALLIC = mix(0.25, 0.92, puddle);
	ROUGHNESS = mix(0.72, 0.055, puddle) + grime * 0.06;
	NORMAL_MAP = texture(normal_tex, p * 1.8).rgb;
	NORMAL_MAP_DEPTH = mix(0.9, 0.28, puddle);
}
