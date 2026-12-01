shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// Tinted wrap-around canopy. Fresnel-driven opacity, rain droplets with real
// normal perturbation, faint interior haze so the lit cabin reads through it.

#include "luxury_common.gdshaderinc"

uniform vec3 glass_tint : source_color = vec3(0.012, 0.018, 0.028);
uniform vec3 glass_edge : source_color = vec3(0.10, 0.20, 0.30);
uniform vec3 haze_color : source_color = vec3(0.10, 0.42, 0.70);
uniform sampler2D normal_tex : hint_normal;
uniform float tint_alpha : hint_range(0.0, 1.0) = 0.30;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.85;
uniform float haze_strength : hint_range(0.0, 1.0) = 0.16;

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

	float fres = clamp(pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 2.0), 0.0, 1.0);

	// Rain droplets: two scales of voronoi cells + long run-off streaks.
	vec2 c1 = lux_cell(uv * 34.0);
	vec2 c2 = lux_cell(uv * 71.0 + 5.3);
	float drop = 0.0;
	drop = max(drop, (1.0 - smoothstep(0.04, 0.20, c1.x)) * step(0.58, c1.y));
	drop = max(drop, 0.7 * (1.0 - smoothstep(0.04, 0.18, c2.x)) * step(0.66, c2.y));
	drop *= rain_amount;
	vec2 dg = vec2(c1.x - 0.5, c1.y - 0.5);
	float streak = lux_streak(uv * vec2(0.55, 0.16), 38.0, 0.10) * rain_amount;

	// Normal map + droplet lenses.
	vec3 nt = texture(normal_tex, uv * 1.15).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nt.xy * 0.55, 1.0);
	n_tan.xy += dg * drop * 0.9;
	n_tan.xy += vec2(streak * 0.05, 0.0);
	vec3 n_pert = normalize(frame * normalize(n_tan));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	// Smudged tint: the glass is darkest near the pillars, lighter at eye level.
	float band = smoothstep(-0.72, -0.16, v_obj.y);
	vec3 col = mix(glass_tint * 0.7, glass_edge * 0.35, band * 0.5);
	col = mix(col, vec3(0.35, 0.45, 0.55), drop * 0.16 + streak * 0.05);

	ALBEDO = col;
	METALLIC = 0.0;
	SPECULAR = 0.82;
	ROUGHNESS = clamp(0.035 + drop * 0.06 + streak * 0.08 + (1.0 - band) * 0.03, 0.02, 0.4);
	EMISSION = haze_color * (haze_strength * (0.35 + 0.65 * band) + drop * 0.02);
	ALPHA = clamp(tint_alpha + fres * 0.58 + drop * 0.16, 0.0, 0.96);
}
