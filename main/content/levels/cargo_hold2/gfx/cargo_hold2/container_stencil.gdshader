// ============================================================================
//  container_stencil.gdshader — brushed paint stencil matching corrugated steel
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque;

#include "res://gfx/cargo_hold2/lib/math.gdshaderinc"

uniform sampler2D stencil_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D surface_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 undercoat : source_color = vec3(0.38, 0.42, 0.46);
uniform float seed = 0.0;
uniform float rib_m = 0.28;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 tex = texture(stencil_tex, UV);
	if (tex.a < 0.04) {
		discard;
	}
	vec2 wuv = world_pos.xy;
	// Match container.gdshader vertical corrugation frequency and surface wear.
	float rib = sin(wuv.x / rib_m * 6.2831);
	float rib_Slope = cos(wuv.x / rib_m * 6.2831);
	float px = max(length(fwidth(wuv)), 0.0002);
	float detail = 1.0 - smoothstep(0.004, 0.030, px);

	// Paint flakes slightly along raised rib peaks and vertical scuff streaks.
	float wear_noise = m_turb2(wuv * vec2(1.4, 1.1) + seed, 3);
	float scr = m_scratches(wuv * vec2(0.85, 1.7), 1.0, seed + 4.2) * detail * 0.45;
	float rib_wear = smoothstep(0.55, 1.0, rib) * 0.14;
	float paint_keep = clamp(1.0 - max(0.0, wear_noise - 0.56) * 0.85 - scr * 0.65 - rib_wear, 0.35, 1.0);

	// Blend paint pigment slightly with container undercoat in deep troughs and worn spots.
	vec3 paint_col = mix(undercoat * (0.86 + 0.14 * rib), tex.rgb * (0.90 + 0.12 * rib), paint_keep);
	ALBEDO = paint_col;
	ALPHA = tex.a * mix(0.72, 0.96, paint_keep);
	METALLIC = mix(0.45, 0.14, paint_keep);
	ROUGHNESS = clamp(0.46 - scr * 0.16 + (1.0 - paint_keep) * 0.18, 0.24, 0.78);
	SPECULAR = 0.56;

	// Combine fine steel normal map with strong macro corrugation rib tilt so ridges remain pronounced.
	vec3 n_tex = texture(surface_normal, wuv / 1.12).rgb * 2.0 - 1.0;
	vec3 n_rib = normalize(vec3(-rib_Slope * 0.42, 0.0, 1.0));
	vec3 n_combined = normalize(vec3(n_tex.x * 0.65 + n_rib.x, n_tex.y * 0.65 + n_rib.y, n_rib.z));
	NORMAL_MAP = n_combined * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.92;
}
