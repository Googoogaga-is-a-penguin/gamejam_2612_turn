shader_type spatial;
// Temporary ground / river placeholder for the rooftop-parkour skeleton.
// Not final art: the river/fx agents replace this with real water, wet roads,
// reflections and rain.  Until then this keeps the lower city from reading as
// one flat colour.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.026, 0.034, 0.048, 1.0);
uniform vec4 block_color : source_color = vec4(0.060, 0.072, 0.096, 1.0);
uniform vec4 line_color : source_color = vec4(0.32, 0.46, 0.62, 1.0);
uniform vec4 lamp_color : source_color = vec4(0.95, 0.55, 0.22, 1.0);
uniform float tile = 26.0;
uniform float block_scale = 4.0;
uniform float grime = 0.45;
uniform float line_strength = 0.35;
uniform float lamp_strength = 0.0;
uniform float water = 0.0;
uniform float wave_strength = 0.0;
uniform float metallic_amount = 0.15;
uniform float roughness_amount = 0.82;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 _fwv = fwidth(p);
	float _fade = 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(0.5, mix(mix(a, b, f.x), mix(c, d, f.x), f.y), _fade);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += value_noise(p) * amp;
		p *= 2.03;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = wp.xz;

	float n_small = fbm(p * 0.09);
	float n_big = fbm(p * 0.012 + vec2(7.3, 2.1));
	float patch = smoothstep(0.35, 0.75, n_big);

	// City block grid: wide dark streets, slightly lighter roofs, all hashed.
	vec2 cell = floor(p / tile);
	vec2 local = fract(p / tile);
	float block_hash = hash21(cell);
	float roof = step(0.16, local.x) * step(0.16, local.y);
	vec3 albedo = mix(base_color.rgb, block_color.rgb, patch * 0.75);
	albedo = mix(albedo, albedo * (0.55 + block_hash * 0.9), roof * 0.35);

	// Street centre lines / lane hint.  Fade with distance to kill shimmer.
	float line_w = fwidth(p.x / tile) * 1.4 + 0.004;
	float street_x = 1.0 - smoothstep(0.0, line_w + 0.010, abs(local.x - 0.08));
	float street_y = 1.0 - smoothstep(0.0, line_w + 0.010, abs(local.y - 0.08));
	float lines = max(street_x, street_y) * (1.0 - roof);
	float fade = 1.0 - smoothstep(180.0, 900.0, length(wp - CAMERA_POSITION_WORLD));
	albedo = mix(albedo, line_color.rgb * 0.35, lines * line_strength * fade);

	// Occasional sodium lamps along the street grid.
	float lamp_cell = hash21(cell + vec2(31.7, 9.2));
	float lamp = step(0.86, lamp_cell) * (1.0 - roof);
	lamp *= smoothstep(0.02, 0.0, abs(local.y - 0.5)) * smoothstep(0.03, 0.0, abs(local.x - 0.5));
	vec3 emission = lamp_color.rgb * lamp * lamp_strength;

	// River: broad low-frequency ripples plus a faint neon sheen.
	if (water > 0.5) {
		float w1 = sin(p.x * 0.045 + TIME * 0.55) + sin(p.y * 0.031 - TIME * 0.42);
		float w2 = sin((p.x + p.y) * 0.021 + TIME * 0.31);
		float ripple = (w1 + w2) * 0.25;
		albedo = mix(base_color.rgb * vec4(0.55, 0.85, 1.15, 1.0).rgb, block_color.rgb, 0.35 + ripple * 0.2);
		albedo += vec3(0.02, 0.05, 0.08) * (0.5 + 0.5 * ripple);
		float streak = pow(max(0.0, sin(p.x * 0.017 + TIME * 0.18)), 18.0);
		emission += vec3(1.0, 0.42, 0.12) * streak * 0.10 * wave_strength * (0.4 + 0.6 * n_small);
		emission += vec3(0.12, 0.42, 0.85) * (0.5 + 0.5 * n_big) * 0.055 * wave_strength;
	}

	// Cheap normal perturbation (no texture needed for the placeholder).
	float e = 0.35;
	float nx = fbm((p + vec2(e, 0.0)) * 0.11) - fbm((p - vec2(e, 0.0)) * 0.11);
	float nz = fbm((p + vec2(0.0, e)) * 0.11) - fbm((p - vec2(0.0, e)) * 0.11);
	vec3 bump = (VIEW_MATRIX * vec4(nx, 0.0, nz, 0.0)).xyz;
	NORMAL = normalize(NORMAL + bump * (water > 0.5 ? 1.6 : 0.55));

	albedo *= 0.78 + n_small * 0.44;
	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness_amount + (n_small - 0.5) * grime * 0.35, 0.05, 1.0);
	METALLIC = metallic_amount + patch * 0.1;
	EMISSION = emission;
	SPECULAR = 0.35;
}
