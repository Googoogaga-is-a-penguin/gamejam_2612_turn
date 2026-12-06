shader_type spatial;
// ============================================================================
//  vehicle_deck — walkable deck plate for the sedan and police interceptor.
//  style 0 sedan anti-slip / guide lines, style 1 police hazard rim + landing
//  markings.  Shared by both vehicles so only one deck pipeline compiles.
// ============================================================================

render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 base_color : source_color = vec3(0.085, 0.095, 0.11);
uniform vec3 plate_color : source_color = vec3(0.135, 0.15, 0.17);
uniform vec3 scuff_color : source_color = vec3(0.32, 0.34, 0.37);
uniform vec3 puddle_color : source_color = vec3(0.012, 0.017, 0.024);
uniform vec3 plate_col : source_color = vec3(0.050, 0.056, 0.064);
uniform vec3 hazard_col : source_color = vec3(0.72, 0.55, 0.10);
uniform vec3 mark_col : source_color = vec3(0.58, 0.60, 0.58);

uniform float deck_hx = 3.5;
uniform float deck_hz = 2.0;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.66;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.10;
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
uniform float tread_strength : hint_range(0.0, 1.0) = 0.8;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.8;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tread_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
varying vec3 v_sw_lit;
varying float v_sw_spec;
varying float v_sw_fog;
#endif

// SW_UNSHADED_READY
void vertex() {
	lp = VERTEX;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	const vec3 L = vec3(-0.4226, 0.6691, -0.6113);
	float ndl = max(dot(wn, L), 0.0);
	v_sw_lit = mix(vec3(0.042, 0.052, 0.095), vec3(0.11, 0.15, 0.29), wn.y * 0.5 + 0.5) + vec3(0.62, 0.74, 0.98) * (ndl * 0.88);
	vec3 dc = CAMERA_POSITION_WORLD - wp;
	float d2 = dot(dc, dc);
	float inv_d = inversesqrt(max(d2, 0.001));
	vec3 H = normalize(L + dc * inv_d);
	float ndh = max(dot(wn, H), 0.0);
	float s2 = ndh * ndh;
	v_sw_spec = s2 * s2;
	float du = d2 * inv_d;
	v_sw_fog = clamp(1.0 - 1.0 / (1.0 + du * 0.00022 + d2 * 0.00000008), 0.0, 0.92);
#endif
}

void fragment() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 c = base_color;
	if (style == 0) {
		vec2 panel = abs(fract(lp.xz / 0.72) - 0.5);
		float joint = step(0.47, max(panel.x, panel.y));
		c = mix(mix(base_color, plate_color, 0.5), base_color * 0.55, joint);
	} else {
		float border = max(abs(lp.x) / deck_hx, abs(lp.z) / deck_hz);
		float rim = step(0.865, border) * step(-0.02, lp.y);
		float hazard = step(0.5, fract((lp.x + lp.z) * 1.35));
		c = mix(plate_col, hazard_col * (0.45 + 0.55 * hazard), rim * 0.85);
	}
	vec3 lit = c * 0.82 * v_sw_lit + vec3(0.55, 0.68, 0.92) * (v_sw_spec * 0.28);
	ALBEDO = mix(lit, vec3(0.030, 0.039, 0.082), v_sw_fog);
#else
	if (style == 0) {
		// ------------------------------------------------------------ sedan
		vec2 panel = abs(fract(lp.xz / 0.72) - 0.5);
		float joint = smoothstep(0.465, 0.5, max(panel.x, panel.y));
		float plate_tone = v_hash21(floor(lp.xz / 0.72));

		vec2 q = lp.xz * 5.2;
		float a = abs(fract((q.x + q.y) * 0.5) - 0.5);
		float b = abs(fract((q.x - q.y) * 0.5) - 0.5);
		float tread = smoothstep(0.40, 0.48, min(a, b)) * tread_strength;
		tread *= 1.0 - joint;

		float scuff_n = v_fbm2(lp.xz * 3.2, 4);
		float scuff = smoothstep(0.72, 0.9, scuff_n) * 0.6;
		float puddle_n = v_fbm2(lp.xz * 1.15 + 7.3, 4);
		float puddle = smoothstep(0.52, 0.72, puddle_n) * wetness;

		vec3 col = mix(base_color, plate_color, plate_tone * 0.8 + 0.1);
		col = mix(col, col * 1.6, tread * 0.7);
		col = mix(col, scuff_color, scuff * 0.35);
		col = mix(col, puddle_color, puddle * 0.45);
		col *= mix(0.55, 1.0, 1.0 - joint);

		float line_x = 1.0 - smoothstep(0.012, 0.030, abs(abs(lp.x) - 1.235));
		float line_z = 1.0 - smoothstep(0.012, 0.026, abs(abs(lp.z) - 0.86));
		float marking = clamp(line_x + line_z * 0.6, 0.0, 1.0);
		col = mix(col, vec3(0.34, 0.37, 0.39), marking * 0.55);

		vec3 nm = texture(normal_tex, UV * vec2(1.5, 1.3)).rgb * 2.0 - 1.0;
		nm.xy += vec2(tread - 0.4, joint * 0.6) * 0.18;
		NORMAL_MAP = normalize(nm);
		NORMAL_MAP_DEPTH = normal_strength * 0.5;

		ALBEDO = col;
		METALLIC = clamp(metallic_base + tread * 0.15 - puddle * 0.2, 0.0, 1.0);
		ROUGHNESS = clamp(roughness_base + (1.0 - tread) * 0.10 + joint * 0.30 - puddle * 0.26
			+ (scuff_n - 0.5) * 0.10, 0.04, 0.95);
		CLEARCOAT = puddle * 0.08;
		CLEARCOAT_ROUGHNESS = 0.05;
	} else {
		// ------------------------------------------------------------ police
		float ax = abs(lp.x) / deck_hx;
		float az = abs(lp.z) / deck_hz;
		float border = max(ax, az);
		float top_face = smoothstep(-0.035, -0.004, lp.y);

		float rim = smoothstep(0.858, 0.888, border) * top_face;
		float hazard = step(0.5, fract((lp.x + lp.z) * 1.35));
		vec3 base = mix(plate_col, hazard_col * 0.62, rim * 0.85);
		base = mix(base, hazard_col, rim * hazard * 0.85);
		base = mix(base, plate_col * 0.7, (1.0 - top_face) * 0.85);

		float diamond = abs(lp.x) + abs(lp.z) * 1.25;
		float mark = 1.0 - smoothstep(0.020, 0.045, abs(diamond - 1.15));
		mark *= 1.0 - smoothstep(0.80, 0.86, border);
		float cross_x = (1.0 - smoothstep(0.025, 0.05, abs(lp.x))) * (1.0 - smoothstep(0.42, 0.5, abs(lp.z)));
		float cross_z = (1.0 - smoothstep(0.025, 0.05, abs(lp.z))) * (1.0 - smoothstep(0.42, 0.5, abs(lp.x)));
		base = mix(base, mark_col, clamp(mark + cross_x + cross_z, 0.0, 1.0) * 0.65);

		float scuff = smoothstep(0.55, 0.80, v_fbm2(lp.xz * 3.4 + 4.0, 4));
		base = mix(base, base * 0.62, scuff * 0.45);
		float puddle = smoothstep(0.52, 0.72, v_fbm2(lp.xz * 0.75 + 21.0, 4)) * wetness;
		float grime = smoothstep(0.4, 0.9, v_fbm2(lp.xz * 1.8, 4)) * 0.25;

		ALBEDO = mix(base, base * 0.55, grime);
		METALLIC = 0.55 + rim * 0.2;
		ROUGHNESS = clamp(0.46 - puddle * 0.40 + scuff * 0.18 + grime * 0.15, 0.05, 0.92);
		vec3 tread = texture(tread_normal, UV * 2.0).rgb * 2.0 - 1.0;
		vec3 grain = texture(grain_normal, UV * 5.0).rgb * 2.0 - 1.0;
		NORMAL_MAP = normalize(mix(tread, grain, 0.18)) * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = mix(0.30, 1.05, top_face) * normal_strength;
	}
#endif
}
