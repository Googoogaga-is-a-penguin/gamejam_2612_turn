// ============================================================================
//  route_glass.gdshader — wet tinted glazing for doors, rail panels and
//  observation windows.  Rain film, fresnel, faint interior glow, dust.
// ============================================================================
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 tint_color : source_color = vec3(0.06, 0.10, 0.13);
uniform vec3 glow_color : source_color = vec3(0.55, 0.31, 0.12);
uniform float base_alpha : hint_range(0.0, 1.0) = 0.30;
uniform float glow_strength : hint_range(0.0, 4.0) = 0.35;
uniform float rain_amount : hint_range(0.0, 2.0) = 1.0;
uniform float seed = 0.0;

varying vec3 v_wp;
varying vec3 v_wn;
varying vec2 v_uv;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
}

void fragment() {
	vec3 n = normalize(v_wn);
	float fres = pow(1.0 - clamp(dot(n, normalize(CAMERA_POSITION_WORLD - v_wp)), 0.0, 1.0), 3.2);

	// Rain beads and runnels on the pane.
	float bead = smoothstep(0.70, 0.94, r_noise2(v_uv * vec2(38.0, 52.0) + seed));
	float runnel = smoothstep(0.60, 0.88, r_turb2(vec2(v_uv.x * 26.0, v_uv.y * 1.6) + seed, 3));
	float wet = clamp((bead * 0.5 + runnel * 0.7) * rain_amount, 0.0, 1.0);

	vec3 col = tint_color * (0.8 + 0.35 * r_noise2(v_uv * 7.0 + seed));
	col = mix(col, vec3(0.30, 0.34, 0.38), fres * 0.45);
	ALBEDO = col;
	ALPHA = clamp(base_alpha + fres * 0.28 + wet * 0.12, 0.05, 0.92);
	ROUGHNESS = mix(0.045, 0.22, wet);
	METALLIC = 0.28;
	SPECULAR = 0.75;

	// Interior spill, mostly at night: cyan/amber wall light seen through glass.
	EMISSION = glow_color * glow_strength * (0.30 + 0.70 * (1.0 - fres)) * (0.9 + 0.1 * r_noise2(v_uv * 4.0));
	float h = (r_noise2(v_uv * 40.0 + seed) - 0.5) * 0.0012 + bead * 0.0008;
	NORMAL = r_bump(NORMAL, VERTEX, h, 0.8);
}
