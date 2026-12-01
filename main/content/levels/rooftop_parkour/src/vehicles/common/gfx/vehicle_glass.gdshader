shader_type spatial;
// ============================================================================
//  vehicle_glass — shared canopy / windscreen shader for all four vehicles.
//  style 0 sedan, 1 luxury, 2 police, 3 truck.  Preserves the tinted laminate,
//  fresnel rim, rain droplets / streaks, dust, haze and faint instrument glow.
// ============================================================================

render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 tint_color : source_color = vec3(0.035, 0.075, 0.10);
uniform vec3 rim_color : source_color = vec3(0.42, 0.78, 0.92);
uniform vec3 instrument_color : source_color = vec3(0.20, 0.72, 0.82);
uniform vec3 glass_tint : source_color = vec3(0.012, 0.018, 0.028);
uniform vec3 glass_edge : source_color = vec3(0.10, 0.20, 0.30);
uniform vec3 haze_color : source_color = vec3(0.10, 0.42, 0.70);
uniform vec3 tint : source_color = vec3(0.028, 0.042, 0.058);
uniform vec3 glow_col : source_color = vec3(0.24, 0.40, 0.36);

uniform float base_alpha : hint_range(0.05, 0.98) = 0.46;
uniform float tint_alpha : hint_range(0.0, 1.0) = 0.58;
uniform float rim_power : hint_range(1.0, 6.0) = 2.6;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.85;
uniform float rain : hint_range(0.0, 1.5) = 0.75;
uniform float dust : hint_range(0.0, 1.5) = 0.0;
uniform float dirt : hint_range(0.0, 1.0) = 0.55;
uniform float haze_strength : hint_range(0.0, 1.0) = 0.0;
uniform float glow : hint_range(0.0, 2.0) = 0.0;
uniform float glow_strength : hint_range(0.0, 2.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float glass_darken = 0.0;
uniform bool has_normal = true;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;
varying vec3 obj_pos;

void vertex() {
	lp = VERTEX;
	obj_pos = VERTEX;
}

void fragment() {
	vec3 nm = vec3(0.0, 0.0, 1.0);
	if (has_normal) {
		nm = texture(normal_tex, UV * vec2(2.6, 1.7)).rgb * 2.0 - 1.0;
	}

	// rain beads
	vec2 duv = UV * vec2(13.0, 9.0);
	vec2 cell = fract(duv) - 0.5;
	vec2 cid = floor(duv);
	float present = step(0.62, v_hash21(cid + 4.1));
	float drop = present * smoothstep(0.20, 0.06, length(cell * vec2(1.0, 1.35)));
	vec2 grad = normalize(cell + vec2(0.0001)) * drop;
	nm.xy += grad * 0.55 * rain_amount;

	// running streaks
	float streak = v_noise2(vec2(UV.x * 26.0, UV.y * 2.1 + TIME * 0.32));
	streak = smoothstep(0.72, 0.95, streak) * rain_amount;
	nm.y += (streak - 0.5) * 0.22;

	// dust / dirt film
	float film = v_fbm2(UV * 3.2 + 5.0, 3);
	float streak_dirt = smoothstep(0.50, 0.86, v_fbm2(vec2(UV.x * 6.5, UV.y * 0.8), 3));
	if (style == 2) {
		nm.xy *= 1.25;
	}

	NORMAL_MAP = normalize(nm);
	NORMAL_MAP_DEPTH = normal_strength * (0.65 + rain_amount * 0.4);

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, rim_power);

	// style-specific base tint
	vec3 tint_v = tint_color;
	float alpha = base_alpha;
	float rim_mix = 0.85;
	if (style == 1) {
		tint_v = glass_tint;
		alpha = tint_alpha;
		rim_mix = 0.65;
	} else if (style == 2) {
		tint_v = tint;
		alpha = max(base_alpha, 0.92);
		rim_mix = 0.45;
	} else if (style == 3) {
		tint_v = tint;
		alpha = max(base_alpha, 0.78);
		rim_mix = 0.55;
	}

	vec3 col = mix(tint_v, rim_color * 0.55, fres * rim_mix);
	col += rim_color * streak * 0.05;
	col = mix(col, vec3(0.30, 0.29, 0.27), streak_dirt * dirt * 0.55);
	col = mix(col, vec3(0.10, 0.11, 0.12), film * (0.12 + dust * 0.25));
	col = mix(col, haze_color * 0.22, haze_strength * (1.0 - fres) * 0.4);

	// faint dashboard / console glow visible through the laminate
	float glowzone = smoothstep(-0.62, -0.18, lp.y) * smoothstep(0.9, -1.2, lp.z);
	EMISSION = instrument_color * glowzone * 0.06
		+ glow_col * (glow + glow_strength) * (0.25 + 0.75 * smoothstep(0.55, 0.0, fres));

	ALBEDO = col * (1.0 - glass_darken);
	METALLIC = 0.25 + (style == 2 ? 0.45 : 0.0);
	ROUGHNESS = mix(0.055, 0.20, ndv) + streak * 0.05 + dust * 0.10;
	SPECULAR = 0.9;
	ALPHA = clamp(alpha + fres * 0.55 + streak * 0.10, 0.10, 0.98);
}
