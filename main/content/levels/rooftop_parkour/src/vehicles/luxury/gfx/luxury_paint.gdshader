shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Deep obsidian coachwork: metallic flake paint under a wet clearcoat.
// All albedo / roughness / normal detail is procedural; normal_tex is a
// generated tangent-space normal map sampled triplanar in object space.

#include "luxury_common.gdshaderinc"

uniform vec3 paint_deep : source_color = vec3(0.004, 0.006, 0.011);
uniform vec3 paint_top : source_color = vec3(0.014, 0.021, 0.038);
uniform vec3 flake_color : source_color = vec3(0.60, 0.78, 1.00);
uniform vec3 sheen_color : source_color = vec3(0.16, 0.44, 0.90);
uniform vec3 edge_color : source_color = vec3(0.42, 0.56, 0.72);
uniform sampler2D normal_tex : hint_normal;
uniform sampler2D flake_tex : hint_normal;
uniform float flake_scale = 26.0;
uniform float flake_amount : hint_range(0.0, 1.0) = 0.55;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.85;
uniform float seam_strength : hint_range(0.0, 1.0) = 1.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.55;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.30;
uniform float clearcoat_rough : hint_range(0.0, 1.0) = 0.055;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.20;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.48;
uniform float flake_boost : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_obj;
varying vec3 v_on;
varying vec3 v_wn;

void vertex() {
	v_obj = VERTEX;
	v_on = NORMAL;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// 1 inside an engraved panel seam. Constant-Z planes read as door / hood
// shut lines because the coachwork is a longitudinal loft.
float seam_at(float z) {
	float d = 1e9;
	d = min(d, abs(z + 1.82));
	d = min(d, abs(z - 0.58));
	d = min(d, abs(z - 2.58));
	return 1.0 - smoothstep(0.0025, 0.0115, d);
}

void fragment() {
	vec3 n_obj = normalize(v_on);
	vec3 n_world = normalize(v_wn);
	mat3 frame = lux_axis_frame(n_obj);
	vec2 uv = lux_axis_uv(v_obj, n_obj);

	vec3 wp = (MODEL_MATRIX * vec4(v_obj, 1.0)).xyz;
	float dist = length(CAMERA_POSITION_WORLD - wp);
	float detail = clamp(1.0 - dist / 34.0, 0.12, 1.0);
	float close = clamp(1.0 - dist / 14.0, 0.0, 1.0);

	// ---------------------------------------------------------- panel seams
	float seam = seam_at(v_obj.z);
	float seam_grad = (seam_at(v_obj.z + 0.004) - seam) / 0.004;
	float seam_shadow = seam * seam_strength;

	// ---------------------------------------------------------- paint base
	float height_mix = smoothstep(-1.75, -0.02, v_obj.y);
	vec3 col = mix(paint_deep, paint_top, height_mix);
	float up = clamp(n_world.y, 0.0, 1.0);
	col = mix(col, sheen_color * 0.16, up * up * 0.55);

	// Metallic flakes: dense micro glints in the base coat.
	vec2 fuv = uv * flake_scale + v_obj.y * 13.7;
	float flake_a = lux_noise(fuv * 2.0);
	float flake_b = lux_noise(fuv * 5.0 + 11.0);
	float sparkle = smoothstep(0.70, 0.94, flake_a * 0.62 + flake_b * 0.38);
	col = mix(col, flake_color * 0.34, sparkle * flake_amount * flake_boost * detail * 0.55);

	// Subtle large-scale mottling from the paint layers.
	float mottle = lux_fbm(uv * 1.1 + v_obj.y * 0.7);
	col *= 0.86 + 0.24 * mottle;

	// ---------------------------------------------------------- rain beading
	float bead = 0.0;
	float droplet = 0.0;
	if (rain_amount > 0.001 && up > 0.25) {
		vec2 cuv = uv * 46.0;
		vec2 cell = lux_cell(cuv);
		float rnd = lux_hash21(vec2(cell.y * 83.1, 4.7));
		droplet = (1.0 - smoothstep(0.05, 0.24, cell.x)) * smoothstep(0.55, 0.85, rnd) * up;
		bead = droplet * rain_amount;
	}
	float beads_grad_x = (lux_noise(uv * 70.0 + vec2(0.006, 0.0)) - lux_noise(uv * 70.0)) / 0.006;
	float beads_grad_y = (lux_noise(uv * 70.0 + vec2(0.0, 0.006)) - lux_noise(uv * 70.0)) / 0.006;

	// ---------------------------------------------------------- normal map
	vec3 nt_fine = texture(normal_tex, uv * 0.55).rgb * 2.0 - 1.0;
	vec3 nt_flake = texture(flake_tex, uv * 6.0).rgb * 2.0 - 1.0;
	vec3 nm = vec3(nt_fine.xy + nt_flake.xy * 0.45, 1.0);
	nm.xy *= normal_strength * (0.35 + 0.65 * detail);
	vec3 n_pert = normalize(frame * normalize(nm));
	// Panel groove + rain beads as object-space gradients.
	n_pert += frame * vec3(seam_grad * 0.0016 * seam_strength, 0.0, 0.0);
	n_pert += frame * vec3(beads_grad_x, beads_grad_y, 0.0) * 0.0009;
	n_pert = normalize(n_pert);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	// ---------------------------------------------------------- edge sheen
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	float wear = fres * wear_amount;
	col = mix(col, edge_color * 0.55, wear * 0.30);
	col = mix(col, paint_deep * 0.6, seam_shadow * 0.85);

	ALBEDO = col;
	METALLIC = metallic_base;
	SPECULAR = 0.55;
	ROUGHNESS = clamp(roughness_base + sparkle * 0.10 + seam_shadow * 0.34
		+ (1.0 - detail) * 0.08 - bead * 0.06, 0.055, 0.92);
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = clamp(clearcoat_rough + bead * 0.16 + (1.0 - detail) * 0.10, 0.02, 0.5);
	AO = mix(1.0, 0.42, seam_shadow * 0.7);
	AO_LIGHT_AFFECT = 0.35;
}
