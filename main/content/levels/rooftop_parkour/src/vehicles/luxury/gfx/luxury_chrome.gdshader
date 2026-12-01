shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Polished chrome / brushed metal trim: anisotropic micro-scratches, smudges
// and a tinted edge so thin strips still catch neon highlights.

#include "luxury_common.gdshaderinc"

uniform vec3 chrome_color : source_color = vec3(0.78, 0.81, 0.86);
uniform vec3 chrome_tint : source_color = vec3(0.35, 0.52, 0.72);
uniform vec3 dark_color : source_color = vec3(0.16, 0.18, 0.22);
uniform sampler2D brush_tex : hint_normal;
uniform sampler2D normal_tex : hint_normal;
uniform float brush_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_base : hint_range(0.01, 1.0) = 0.075;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.28;

varying vec3 v_obj;
varying vec3 v_on;

void vertex() {
	v_obj = VERTEX;
	v_on = NORMAL;
}

void fragment() {
	vec3 n_obj = normalize(v_on);
	mat3 frame = lux_axis_frame(n_obj);
	vec2 uv = lux_axis_uv(v_obj, n_obj);

	float dist = length(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(v_obj, 1.0)).xyz);
	float detail = clamp(1.0 - dist / 22.0, 0.1, 1.0);

	vec3 nb = texture(brush_tex, uv * vec2(0.55, 9.0)).rgb * 2.0 - 1.0;
	vec3 nf = texture(normal_tex, uv * 2.0).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nb.xy * brush_strength + nf.xy * 0.25, 1.0);
	vec3 n_pert = normalize(frame * normalize(n_tan));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	// Brushed streaks + age spots; chrome should never be a flat grey.
	float brush = lux_noise(vec2(uv.x * 24.0, uv.y * 1.6));
	float smear = lux_fbm(uv * 3.2 + 8.0);
	float grime = smoothstep(0.55, 0.92, smear) * grime_amount;
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.4);

	vec3 col = chrome_color * (0.86 + 0.18 * brush);
	col = mix(col, chrome_tint * 0.55, fres * 0.45);
	col = mix(col, dark_color, grime * 0.55);

	ALBEDO = col;
	METALLIC = 1.0;
	SPECULAR = 0.7;
	ROUGHNESS = clamp(roughness_base + brush * 0.06 + grime * 0.24 + (1.0 - detail) * 0.10, 0.03, 0.7);
	CLEARCOAT = 0.0;
}
