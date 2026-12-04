shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// V5 Physically-Based Architectural Cast Concrete (Zero Fake Self-Emission)

uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_normal_scale = 1.8;
uniform float u_normal_depth : hint_range(0.0, 2.0) = 0.68;
uniform vec3 u_base : source_color = vec3(0.165, 0.172, 0.192);
uniform vec3 u_dirt : source_color = vec3(0.055, 0.058, 0.068);
uniform float u_seed = 0.0;

varying vec3 v_local;
varying vec3 v_nrm;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 fw = fwidth(p);
	float fade = 1.0 - smoothstep(0.40, 1.40, max(fw.x, fw.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		0.5,
		mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		    mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y),
		fade
	);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.55 + vnoise(p * 2.13 + 4.7) * 0.28 + vnoise(p * 4.35 + 9.1) * 0.17;
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	float up = clamp(nrm.y, 0.0, 1.0);
	vec2 q = (up > 0.55) ? v_local.xz : vec2(v_local.x + v_local.z, v_local.y);

	float aggregate = fbm(q * 3.4 + u_seed);
	float fine = vnoise(q * 32.0 + u_seed * 2.0);
	float stain = fbm(vec2((v_local.x + v_local.z) * 0.24, v_local.y * 0.035) + u_seed * 5.0);
	float streak = smoothstep(0.52, 0.94, vnoise(vec2((v_local.x + v_local.z) * 0.52, v_local.y * 0.014)));

	// Architectural formwork joints every 4.5 m
	vec2 seam_d = abs(fract(q / 4.5) - 0.5);
	float px = max(fwidth(q.x), fwidth(q.y));
	float det = 1.0 - smoothstep(0.10, 0.50, px);
	float seam = (1.0 - smoothstep(0.0, 0.013, min(seam_d.x, seam_d.y))) * det;

	// Damp puddles on upward concrete ledges
	float pud = smoothstep(0.60, 0.78, fbm(v_local.xz * 0.12 + u_seed)) * up;

	vec3 base = u_base * v_col.rgb * (0.78 + 0.42 * aggregate);
	base = mix(base, u_dirt, stain * 0.28 + streak * 0.22);
	base *= (1.0 - seam * 0.42) * (1.0 - pud * 0.35);
	base += (fine - 0.5) * 0.018;

	ALBEDO = base;
	METALLIC = mix(0.04, 0.45, pud);
	ROUGHNESS = clamp(mix(0.68 + aggregate * 0.16 - up * 0.12, 0.06, pud), 0.05, 0.95);
	SPECULAR = mix(0.42, 0.88, pud);
	EMISSION = vec3(0.0);
	AO = clamp(mix(0.72, 1.0, up) * (1.0 - seam * 0.38), 0.35, 1.0);
	AO_LIGHT_AFFECT = 0.45;

	NORMAL_MAP = texture(u_normal, UV * u_normal_scale + vec2(u_seed * 0.11)).rgb;
	NORMAL_MAP_DEPTH = u_normal_depth * (1.0 - pud * 0.85);
}
