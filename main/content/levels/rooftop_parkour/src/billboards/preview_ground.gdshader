shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Wet rooftop asphalt for the preview shot: puddles (low roughness + SSR),
// cracks, drains and the slight sheen of standing water.

uniform vec3 asphalt : source_color = vec3(0.045, 0.05, 0.06);
uniform vec3 puddle_col : source_color = vec3(0.035, 0.045, 0.06);
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.55;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x),
		mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p *= 2.05;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = wp.xz;
	float grain = fbm(uv * 0.35);
	float broad = fbm(uv * 0.045 + 11.0);
	vec3 col = asphalt * (0.7 + 0.55 * grain);
	col *= 0.9 + 0.2 * broad;

	// puddle mask
	float pud = smoothstep(0.52, 0.66, broad * 0.7 + grain * 0.45) * puddle_amount;
	col = mix(col, puddle_col * 0.8, pud);

	// expansion joints every ~12 m (22 world units)
	vec2 joint = abs(fract(uv / 22.0) - 0.5);
	float j = 1.0 - smoothstep(0.0, 0.012, min(joint.x, joint.y));
	col *= 1.0 - j * 0.5;

	// painted lane markings, worn
	float line = (1.0 - smoothstep(0.0, 0.35, abs(fract(uv.x / 60.0) - 0.5) * 60.0 - 26.0));
	line *= step(0.4, vnoise(uv * 0.8));
	col = mix(col, vec3(0.55, 0.52, 0.42), line * 0.25 * (1.0 - pud));

	ALBEDO = col;
	ROUGHNESS = mix(0.55, 0.045, pud);
	METALLIC = mix(0.0, 0.35, pud);
	SPECULAR = 0.5;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
}
