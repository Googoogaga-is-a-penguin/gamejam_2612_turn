shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Cabin: quilted leather, stitching and a soft cyan cove wash. Only seen
// through the canopy, so it is tuned for low light and close inspection.

#include "luxury_common.gdshaderinc"

uniform vec3 leather_dark : source_color = vec3(0.016, 0.017, 0.021);
uniform vec3 leather_light : source_color = vec3(0.055, 0.060, 0.072);
uniform vec3 stitch_color : source_color = vec3(0.34, 0.36, 0.40);
uniform vec3 cove_color : source_color = vec3(0.18, 0.58, 0.92);
uniform sampler2D normal_tex : hint_normal;
uniform float quilt_scale = 9.0;
uniform float cove_strength : hint_range(0.0, 2.0) = 0.65;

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

	// Diamond quilt pattern with a raised crown and recessed stitch line.
	vec2 q = lux_rot(uv * quilt_scale, 0.785398);
	vec2 c = abs(fract(q) - 0.5);
	float crown = smoothstep(0.02, 0.20, min(c.x, c.y));
	float stitch = 1.0 - smoothstep(0.0, 0.025, abs(min(c.x, c.y) - 0.085));
	float pores = lux_fbm(uv * 34.0);

	vec3 col = mix(leather_dark, leather_light, crown * 0.55 + pores * 0.18);
	col = mix(col, stitch_color * 0.35, stitch * 0.8);

	vec3 nt = texture(normal_tex, uv * 3.4).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nt.xy * 0.45, 1.0);
	n_tan.xy += (vec2(crown) - 0.5) * 0.0;
	vec3 n_pert = normalize(frame * normalize(n_tan));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	// Cove light: strongest just under the deck rim, falling down the tub.
	float cove = smoothstep(-0.74, -0.30, v_obj.y) * (0.4 + 0.6 * crown);
	ALBEDO = col;
	METALLIC = 0.05;
	ROUGHNESS = clamp(0.48 + pores * 0.16 - crown * 0.06, 0.25, 0.85);
	EMISSION = cove_color * cove * cove_strength * 0.22;
	AO = mix(0.45, 1.0, crown);
	AO_LIGHT_AFFECT = 0.3;
}
