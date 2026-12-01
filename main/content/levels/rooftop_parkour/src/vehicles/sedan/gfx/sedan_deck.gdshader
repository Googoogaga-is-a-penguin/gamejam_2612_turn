shader_type spatial;
// Roof deck plate: anti-slip diamond tread, recessed grip rails, wet puddles,
// scuffed paint.  The deck top is exactly y = 0 (the standable plane).

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_color : source_color = vec3(0.085, 0.095, 0.11);
uniform vec3 plate_color : source_color = vec3(0.135, 0.15, 0.17);
uniform vec3 scuff_color : source_color = vec3(0.32, 0.34, 0.37);
uniform vec3 puddle_color : source_color = vec3(0.012, 0.017, 0.024);
uniform float roughness_base : hint_range(0.02, 1.0) = 0.78;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.10;
uniform float wetness : hint_range(0.0, 1.0) = 0.8;
uniform float tread_strength : hint_range(0.0, 1.0) = 0.8;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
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
		p = p * 2.11 + vec2(6.2, 2.4);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	// deck panel joints every ~0.7 m
	vec2 panel = abs(fract(lp.xz / 0.72) - 0.5);
	float joint = smoothstep(0.465, 0.5, max(panel.x, panel.y));
	float plate_tone = hash21(floor(lp.xz / 0.72));

	// diamond tread: two rotated line grids, raised where they cross
	vec2 q = lp.xz * 5.2;
	float a = abs(fract((q.x + q.y) * 0.5) - 0.5);
	float b = abs(fract((q.x - q.y) * 0.5) - 0.5);
	float tread = smoothstep(0.40, 0.48, min(a, b)) * tread_strength;
	tread *= 1.0 - joint;

	// scuffs from boots / cargo
	float scuff_n = fbm(lp.xz * 3.2);
	float scuff = smoothstep(0.72, 0.9, scuff_n) * 0.6;

	// wet puddles sit in low spots, very reflective
	float puddle_n = fbm(lp.xz * 1.15 + 7.3);
	float puddle = smoothstep(0.52, 0.72, puddle_n) * wetness;

	vec3 col = mix(base_color, plate_color, plate_tone * 0.8 + 0.1);
	col = mix(col, col * 1.6, tread * 0.7);
	col = mix(col, scuff_color, scuff * 0.35);
	col = mix(col, puddle_color, puddle * 0.45);
	col *= mix(0.55, 1.0, 1.0 - joint);

	// painted guide lines along the deck edge and a centre stripe
	float line_x = 1.0 - smoothstep(0.012, 0.030, abs(abs(lp.x) - 1.235));
	float line_z = 1.0 - smoothstep(0.012, 0.026, abs(abs(lp.z) - 0.86));
	float marking = clamp(line_x + line_z * 0.6, 0.0, 1.0);
	col = mix(col, vec3(0.34, 0.37, 0.39), marking * 0.55);
	vec3 nm = texture(normal_tex, UV * vec2(1.5, 1.3)).rgb * 2.0 - 1.0;
	nm.xy += vec2(tread - 0.4, joint * 0.6) * 0.18;
	NORMAL_MAP = normalize(nm);
	NORMAL_MAP_DEPTH = 0.42;

	ALBEDO = col;
	METALLIC = clamp(metallic_base + tread * 0.15 - puddle * 0.2, 0.0, 1.0);
	ROUGHNESS = clamp(roughness_base + (1.0 - tread) * 0.10 + joint * 0.30 - puddle * 0.26
		+ (scuff_n - 0.5) * 0.10, 0.04, 0.95);
	CLEARCOAT = puddle * 0.08;
	CLEARCOAT_ROUGHNESS = 0.05;
}
