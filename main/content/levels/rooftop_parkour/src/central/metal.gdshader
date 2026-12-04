shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// V5 Physically-Based Structural Titanium, Champagne Alloy & Gunmetal Steel
// Vertex COLOR.rgb = tint
// Vertex COLOR.a = mode:
//   0.00..0.25 -> Brushed Champagne-Silver Titanium Exoskeleton (EMISSION = 0)
//   0.25..0.72 -> Anodized Deep Gunmetal / Black-Iron Truss (EMISSION = 0)
//   0.72..1.00 -> Mechanical Louver Grille (EMISSION = 0 on metal blades, subtle inner slot glow only)

uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_normal_scale = 4.2;
uniform float u_normal_depth : hint_range(0.0, 2.0) = 0.52;
uniform vec3 u_base : source_color = vec3(0.30, 0.32, 0.36);
uniform vec3 u_dark : source_color = vec3(0.10, 0.115, 0.14);
uniform vec3 u_louver_glow : source_color = vec3(1.0, 0.62, 0.26);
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
	float fade = 1.0 - smoothstep(0.35, 1.35, max(fw.x, fw.y));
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

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	float up = clamp(nrm.y, 0.0, 1.0);
	float mode = v_col.a;
	float is_dark = smoothstep(0.24, 0.48, mode) * (1.0 - smoothstep(0.72, 0.88, mode));
	float louver = smoothstep(0.74, 0.92, mode);

	// Anisotropic brushed titanium grain
	vec2 q = (abs(nrm.y) > 0.6)
		? vec2(v_local.x * 16.0, v_local.z * 1.8)
		: vec2((v_local.x + v_local.z) * 18.0, v_local.y * 1.4);
	float brush = vnoise(q + u_seed);
	float macro = vnoise(v_local.xz * 0.12 + v_local.y * 0.02 + u_seed * 3.1);
	float rain_streak = smoothstep(0.58, 0.96, vnoise(vec2((v_local.x + v_local.z) * 0.42, v_local.y * 0.025 + u_seed)));

	// Panel joints every 3.0m
	vec2 p_seam = (abs(nrm.y) > 0.6) ? v_local.xz : vec2(v_local.x + v_local.z, v_local.y);
	vec2 seam_d = abs(fract(p_seam / 3.0) - 0.5);
	float px = max(fwidth(p_seam.x), fwidth(p_seam.y));
	float det = 1.0 - smoothstep(0.08, 0.40, px);
	float seam = (1.0 - smoothstep(0.0, 0.016, min(seam_d.x, seam_d.y))) * det * (1.0 - louver);

	vec3 ti_col = u_base * v_col.rgb * (0.86 + 0.26 * brush);
	vec3 gun_col = u_dark * mix(vec3(1.0), v_col.rgb, 0.65) * (0.84 + 0.28 * brush);
	vec3 base = mix(ti_col, gun_col, is_dark);
	base *= (1.0 - rain_streak * 0.16) * (1.0 - seam * 0.42);

	// Mechanical louver slats (only when mode >= 0.75)
	float slat = fract(v_local.y * 1.8 + u_seed * 2.0);
	float gap = smoothstep(0.76, 0.84, slat) * (1.0 - smoothstep(0.93, 0.99, slat));
	float blade_shade = 0.42 + 0.68 * smoothstep(0.12, 0.72, slat);
	base = mix(base, base * mix(blade_shade, 0.08, gap), louver);
	float inner_slot_glow = gap * louver * (0.35 + 0.65 * hash12(vec2(floor(v_local.y * 1.8), 7.0)));

	float met = mix(0.90, 0.84, is_dark) * (1.0 - gap * louver * 0.7);
	float rough = mix(0.25, 0.38, is_dark) + (brush - 0.5) * 0.08 + rain_streak * 0.08 - up * 0.09;

	ALBEDO = base;
	METALLIC = clamp(met, 0.10, 0.95);
	ROUGHNESS = clamp(rough, 0.07, 0.82);
	SPECULAR = mix(0.75, 0.55, is_dark);
	// Strictly ZERO emission on all brushed titanium & gunmetal steel!
	EMISSION = u_louver_glow * inner_slot_glow * 0.48;
	AO = clamp(mix(0.80, 1.0, up) * (1.0 - seam * 0.35) * (1.0 - macro * 0.08), 0.35, 1.0);
	AO_LIGHT_AFFECT = 0.45;

	NORMAL_MAP = texture(u_normal, UV * u_normal_scale + vec2(u_seed * 0.07)).rgb;
	NORMAL_MAP_DEPTH = u_normal_depth * (1.0 - 0.35 * louver);
}
