shader_type spatial;
// ============================================================================
//  vehicle_metal — shared metal / chrome / underbody / interior uber shader.
//  style: 0 generic armour/steel (sedan, police, truck), 1 chrome,
//         2 luxury underbody, 3 luxury quilted interior.
// ============================================================================

render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 tint : source_color = vec3(0.42, 0.45, 0.47);
uniform vec3 tint_alt : source_color = vec3(0.10, 0.11, 0.13);
uniform vec3 edge_color : source_color = vec3(0.52, 0.56, 0.62);
uniform vec3 grime_color : source_color = vec3(0.012, 0.013, 0.016);
uniform vec3 rust_col : source_color = vec3(0.25, 0.10, 0.045);
uniform vec3 heat_col : source_color = vec3(0.30, 0.20, 0.30);
uniform vec3 chrome_color : source_color = vec3(0.78, 0.81, 0.86);
uniform vec3 chrome_tint : source_color = vec3(0.35, 0.52, 0.72);
uniform vec3 dark_color : source_color = vec3(0.16, 0.18, 0.22);
uniform vec3 metal_dark : source_color = vec3(0.028, 0.031, 0.038);
uniform vec3 metal_light : source_color = vec3(0.14, 0.155, 0.18);
uniform vec3 heat_tint : source_color = vec3(0.42, 0.28, 0.20);
uniform vec3 tech_color : source_color = vec3(0.22, 0.72, 0.95);
uniform vec3 leather_dark : source_color = vec3(0.016, 0.017, 0.021);
uniform vec3 leather_light : source_color = vec3(0.055, 0.060, 0.072);
uniform vec3 stitch_color : source_color = vec3(0.34, 0.36, 0.40);
uniform vec3 cove_color : source_color = vec3(0.18, 0.58, 0.92);

uniform float metallic_base : hint_range(0.0, 1.0) = 0.85;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.36;
uniform float brushed_strength : hint_range(0.0, 1.0) = 0.4;
uniform float scratch_strength : hint_range(0.0, 1.0) = 0.28;
uniform float grime_strength : hint_range(0.0, 1.0) = 0.45;
uniform float seam_scale = 2.2;
uniform float normal_strength : hint_range(0.0, 3.0) = 0.9;
uniform float wetness : hint_range(0.0, 1.0) = 0.5;
uniform float normal_scale = 1.4;
uniform float normal_depth = 0.0;
uniform float rust_amount : hint_range(0.0, 1.5) = 0.18;
uniform float oil_grime : hint_range(0.0, 1.5) = 0.3;
uniform float heat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;
uniform float scale = 1.0;
uniform float brush_strength : hint_range(0.0, 2.0) = 1.0;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.28;
uniform float rib_scale = 15.0;
uniform float rib_strength : hint_range(0.0, 2.0) = 1.0;
uniform float quilt_scale = 9.0;
uniform float cove_strength : hint_range(0.0, 2.0) = 0.65;
uniform bool use_vertex_color = false;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brush_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;
varying vec3 ln;
varying vec3 v_obj;
varying vec3 v_on;
varying vec3 vcol;
varying float v_obj_y;
varying vec3 obj_pos;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
varying vec3 v_sw_lit;
varying float v_sw_spec;
varying float v_sw_fog;
#endif

// SW_UNSHADED_READY
void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	v_obj = VERTEX;
	v_on = NORMAL;
	vcol = COLOR.rgb;
	v_obj_y = VERTEX.y;
	obj_pos = VERTEX;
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
	vec3 c = (style == 1) ? chrome_color : ((style == 2) ? mix(metal_dark, metal_light, 0.55) : ((style == 3) ? mix(leather_dark, leather_light, 0.5) : tint));
	float met = (style == 3) ? 0.10 : metallic_base;
	vec3 lit = c * (1.0 - met * 0.50) * v_sw_lit + mix(vec3(0.60, 0.74, 0.98), c * 1.4, met * 0.55) * (v_sw_spec * (1.0 - roughness_base * 0.7) * 0.55);
	ALBEDO = mix(lit, vec3(0.030, 0.039, 0.082), v_sw_fog);
#else
	if (style == 0) {
		// -------------------------------------------------------- generic metal
		vec2 uv = UV * scale;
		float part = seed + vcol.x * 17.0;
		float px = max(length(fwidth(uv)), 0.0001);
		float detail = 1.0 - smoothstep(0.006, 0.05, px);
		float brushed = max(brushed_strength, 0.0);
		float brushed_n = t_noise2(vec2(uv.x * 0.35, uv.y * 52.0) + part);
		float brushed_f = t_noise2(vec2(uv.x * 1.4, uv.y * 190.0) + part * 1.7);
		float broad = t_fbm2(uv * 0.7 + part, 4);
		float fine = t_noise2(uv * 9.0 + part);
		float micro = t_noise2(uv * 48.0 + part * 2.0);

		vec3 col = mix(tint, tint_alt, 0.18) * (0.88 + 0.16 * brushed_n * brushed + 0.07 * brushed_f * brushed);
		col *= 0.9 + 0.18 * broad + 0.05 * fine;
		float rough = roughness_base + brushed_f * 0.05 * brushed;
		float metal = metallic_base;
		float h = 0.0;

		// machined rings on round stock
		float rings = sin(uv.y * 38.0 + broad * 5.0) * 0.5 + 0.5;
		col *= 0.97 + rings * 0.04 * detail * (1.0 - brushed);
		h += (fine - 0.5) * 0.0016 + (micro - 0.5) * 0.0005;

		// weld beads along panel borders
		float weld = 1.0 - smoothstep(0.0, 0.045, abs(fract(uv.y / 1.9) - 0.5) * 1.9 - 0.86);
		weld *= step(0.78, t_noise2(vec2(uv.x * 1.1, uv.y * 0.25) + part));
		col = mix(col, tint * 0.62, weld * 0.65);
		h += weld * 0.0042;
		rough += weld * 0.14;

		// heat discolouration near nozzles
		float heat = smoothstep(-2.2, -4.6, v_obj_y) * heat_amount;
		vec3 heat_tint_v = mix(vec3(0.46, 0.30, 0.14), vec3(0.16, 0.18, 0.30),
			smoothstep(-3.2, -5.0, v_obj_y));
		col = mix(col, col * 0.45 + heat_tint_v * 0.55, heat * 0.55);
		rough += heat * 0.1;

		// rust + oil + grime + scratches
		float rust_mask = smoothstep(0.50, 0.78, t_turb2(uv * 1.4 + part * 0.8, 4))
			* max(rust_amount, 0.0) * (0.45 + 0.7 * broad);
		float drip = smoothstep(0.45, 0.78, t_streaks(uv, 2.6, part * 2.1)) * oil_grime;
		float grime = max(drip, grime_strength * 0.6) * (0.6 + 0.4 * broad);
		col = mix(col, rust_col * (0.7 + 0.6 * broad), rust_mask * 0.8);
		col *= 1.0 - drip * 0.45;
		metal *= 1.0 - rust_mask * 0.6;
		rough += rust_mask * 0.36 + drip * 0.14 + grime * 0.10;
		h += rust_mask * 0.0018;

		float soot = smoothstep(0.72, 0.92, t_noise2(uv * 14.0 + part)) * oil_grime * 0.25 * detail;
		col = mix(col, vec3(0.02, 0.02, 0.02), soot);

		float scratch = t_scratches(uv * 1.7, 1.4, part) * scratch_strength * detail;
		col = mix(col, edge_color, scratch * 0.55);
		metal = mix(metal, 0.95, scratch * 0.5);
		rough = mix(rough, 0.22, scratch * 0.4);
		h += scratch * 0.0008;

		float wet = wetness * smoothstep(0.30, 0.82, t_fbm2(uv * 2.4 + part, 3));
		rough = mix(rough, rough * 0.55, wet * 0.35);
		col = mix(col, grime_color, grime * 0.22);

		ALBEDO = col;
		METALLIC = clamp(metal * (1.0 - rust_mask * 0.55) + scratch * 0.15, 0.0, 1.0);
		ROUGHNESS = clamp(rough + rust_mask * 0.32 + drip * 0.1 - wet * 0.12, 0.04, 1.0);
		SPECULAR = 0.55;
		AO = clamp(1.0 - rust_mask * 0.18, 0.0, 1.0);
		AO_LIGHT_AFFECT = 0.25;
		NORMAL_MAP = texture(normal_tex, uv * normal_scale).rgb;
		NORMAL_MAP_DEPTH = normal_depth > 0.001 ? normal_depth : normal_strength;
		NORMAL = t_bump(NORMAL, VERTEX, h, 1.0);
	} else if (style == 1) {
		// -------------------------------------------------------------- chrome
		vec3 n_obj = normalize(v_on);
		mat3 frame = l_axis_frame(n_obj);
		vec2 uv = l_axis_uv(v_obj, n_obj);

		float dist = length(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(v_obj, 1.0)).xyz);
		float detail = clamp(1.0 - dist / 22.0, 0.1, 1.0);

		vec3 nb = texture(brush_tex, uv * vec2(0.55, 9.0)).rgb * 2.0 - 1.0;
		vec3 nf = texture(normal_tex, uv * 2.0).rgb * 2.0 - 1.0;
		vec3 n_tan = vec3(nb.xy * brush_strength + nf.xy * 0.25, 1.0);
		vec3 n_pert = normalize(frame * normalize(n_tan));
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

		float brush = l_noise(vec2(uv.x * 24.0, uv.y * 1.6));
		float smear = l_fbm(uv * 3.2 + 8.0);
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
	} else if (style == 2) {
		// ----------------------------------------------------------- underbody
		vec3 n_obj = normalize(v_on);
		mat3 frame = l_axis_frame(n_obj);
		vec2 uv = l_axis_uv(v_obj, n_obj);

		float r = length(v_obj.xz);
		float ring = 0.5 + 0.5 * sin(r * rib_scale * 6.28318);
		float rib = smoothstep(0.72, 0.98, abs(sin(v_obj.z * 21.0)));
		float panel = floor(v_obj.z * 3.0);
		float tone = (l_hash21(vec2(panel, 3.1)) - 0.5) * 0.12;

		vec3 nt = texture(normal_tex, uv * 1.8).rgb * 2.0 - 1.0;
		vec3 n_tan = vec3(nt.xy * 0.55, 1.0);
		n_tan.y += (ring - 0.5) * rib_strength * 0.55 + rib * 0.35;
		vec3 n_pert = normalize(frame * normalize(n_tan));
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

		float edge_heat = smoothstep(0.0, 1.0, 1.0 - abs(v_obj.y + 1.52) * 2.2);
		vec3 col = mix(metal_dark, metal_light, ring * 0.35 + rib * 0.22 + tone);
		col = mix(col, heat_tint * 0.35, edge_heat * 0.18);

		float line = l_line(v_obj.x, 0.0, 0.006) * step(abs(v_obj.y + 1.58), 0.10);
		col = mix(col, tech_color * 0.5, line * 0.55);

		ALBEDO = col;
		METALLIC = 0.85;
		ROUGHNESS = clamp(0.30 + ring * 0.08 + rib * 0.20 + (1.0 - abs(n_obj.y)) * 0.06, 0.12, 0.75);
		EMISSION = tech_color * line * 0.12;
		AO = mix(0.5, 1.0, ring);
	} else {
		// ------------------------------------------------------------ interior
		vec3 n_obj = normalize(v_on);
		mat3 frame = l_axis_frame(n_obj);
		vec2 uv = l_axis_uv(v_obj, n_obj);

		vec2 q = l_rot(uv * quilt_scale, 0.785398);
		vec2 c = abs(fract(q) - 0.5);
		float crown = smoothstep(0.02, 0.20, min(c.x, c.y));
		float stitch = 1.0 - smoothstep(0.0, 0.025, abs(min(c.x, c.y) - 0.085));
		float pores = l_fbm(uv * 34.0);

		vec3 col = mix(leather_dark, leather_light, crown * 0.55 + pores * 0.18);
		col = mix(col, stitch_color * 0.35, stitch * 0.8);

		vec3 nt = texture(normal_tex, uv * 3.4).rgb * 2.0 - 1.0;
		vec3 n_tan = vec3(nt.xy * 0.45, 1.0);
		vec3 n_pert = normalize(frame * normalize(n_tan));
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

		float cove = smoothstep(-0.74, -0.30, v_obj.y) * (0.4 + 0.6 * crown);
		ALBEDO = col;
		METALLIC = 0.05;
		ROUGHNESS = clamp(0.48 + pores * 0.16 - crown * 0.06, 0.25, 0.85);
		EMISSION = cove_color * cove * cove_strength * 0.22;
		AO = mix(0.45, 1.0, crown);
		AO_LIGHT_AFFECT = 0.3;
	}
#endif
}
