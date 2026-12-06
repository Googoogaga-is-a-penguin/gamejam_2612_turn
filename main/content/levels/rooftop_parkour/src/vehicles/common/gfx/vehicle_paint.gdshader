shader_type spatial;
// ============================================================================
//  vehicle_paint — one uber shader for all four rooftop vehicle families.
//  style: 0 sedan, 1 luxury paint, 2 police livery, 3 truck industrial,
//         4 luxury carbon, 5 traffic placeholder.
//  The branches below are ports of the original per-vehicle paint shaders so
//  colours, seams, wear, livery, rust and normal maps keep their look while
//  the whole game only compiles ONE paint pipeline.
// ============================================================================

render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 paint_color : source_color = vec3(0.055, 0.105, 0.135);
uniform vec3 paint_deep : source_color = vec3(0.012, 0.022, 0.032);
uniform vec3 paint_top : source_color = vec3(0.022, 0.034, 0.058);
uniform vec3 accent_color : source_color = vec3(0.30, 0.62, 0.70);
uniform vec3 primer_color : source_color = vec3(0.36, 0.38, 0.40);
uniform vec3 flake_color : source_color = vec3(0.60, 0.78, 1.00);
uniform vec3 sheen_color : source_color = vec3(0.16, 0.44, 0.90);
uniform vec3 grime_color : source_color = vec3(0.020, 0.022, 0.026);
uniform vec3 edge_color : source_color = vec3(0.42, 0.56, 0.72);
uniform vec3 col_upper : source_color = vec3(0.66, 0.69, 0.72);
uniform vec3 col_lower : source_color = vec3(0.035, 0.042, 0.052);
uniform vec3 col_stripe : source_color = vec3(0.72, 0.55, 0.14);
uniform vec3 paint_col : source_color = vec3(0.30, 0.34, 0.37);
uniform vec3 accent_col : source_color = vec3(0.41, 0.23, 0.12);
uniform vec3 rust_col : source_color = vec3(0.26, 0.11, 0.045);
uniform vec3 bare_col : source_color = vec3(0.50, 0.53, 0.55);
uniform vec3 carbon_dark : source_color = vec3(0.012, 0.014, 0.018);
uniform vec3 carbon_light : source_color = vec3(0.075, 0.082, 0.096);
uniform vec3 inlay_color : source_color = vec3(0.03, 0.28, 0.42);
uniform vec3 emblem_color : source_color = vec3(0.42, 0.86, 1.0);
uniform vec3 tint : source_color = vec3(0.36, 0.39, 0.44);

uniform float metallic_base : hint_range(0.0, 1.0) = 0.78;
uniform float roughness_base : hint_range(0.02, 1.0) = 0.28;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.85;
uniform float clearcoat_rough : hint_range(0.0, 1.0) = 0.055;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float normal_strength : hint_range(0.0, 3.0) = 0.85;
uniform float seam_strength : hint_range(0.0, 1.0) = 0.85;
uniform float flake_amount : hint_range(0.0, 1.0) = 0.55;
uniform float flake_scale = 26.0;
uniform float flake_boost : hint_range(0.0, 1.0) = 1.0;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.30;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.55;
uniform float wear : hint_range(0.0, 1.5) = 0.4;
uniform float grime : hint_range(0.0, 1.5) = 0.55;
uniform float rust_amount : hint_range(0.0, 1.5) = 0.55;
uniform float oil_grime : hint_range(0.0, 1.5) = 0.55;
uniform float metal_base : hint_range(0.0, 1.0) = 0.30;
uniform float rough_base : hint_range(0.0, 1.0) = 0.42;
uniform float scale = 1.0;
uniform float seed = 0.0;
uniform float livery_split = -1.18;
uniform float stripe_y = -1.00;
uniform float panel_z = 0.66;
uniform float panel_y = 0.62;
uniform float normal_scale = 1.25;
uniform float normal_depth : hint_range(0.0, 2.0) = 0.9;
uniform float weave_scale = 20.0;
uniform float weave_strength : hint_range(0.0, 2.0) = 0.18;
uniform float metallic = 0.78;
uniform float roughness = 0.44;
uniform float instance_variation = 0.0;
uniform int pattern : hint_range(0, 3) = 0;
uniform bool use_vertex_color = false;
uniform bool use_instance_color = false;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flake_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weave_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;
varying vec3 ln;
varying vec3 v_obj;
varying vec3 v_on;
varying vec3 v_wn;
varying vec3 lpos;
varying vec3 vcol;
varying float v_obj_y;
varying vec3 obj_pos;
varying flat float v_inst;
varying vec3 v_inst_color;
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
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lpos = VERTEX;
	vcol = COLOR.rgb;
	v_obj_y = VERTEX.y;
	obj_pos = VERTEX;
	v_inst = INSTANCE_CUSTOM.a;
	v_inst_color = INSTANCE_CUSTOM.rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	const vec3 L = vec3(-0.4226, 0.6691, -0.6113);
	float ndl = max(dot(v_wn, L), 0.0);
	v_sw_lit = mix(vec3(0.042, 0.052, 0.095), vec3(0.11, 0.15, 0.29), v_wn.y * 0.5 + 0.5) + vec3(0.62, 0.74, 0.98) * (ndl * 0.88);
	vec3 dc = CAMERA_POSITION_WORLD - wp;
	float d2 = dot(dc, dc);
	float inv_d = inversesqrt(max(d2, 0.001));
	vec3 H = normalize(L + dc * inv_d);
	float ndh = max(dot(v_wn, H), 0.0);
	float s2 = ndh * ndh;
	v_sw_spec = s2 * s2;
	float du = d2 * inv_d;
	v_sw_fog = clamp(1.0 - 1.0 / (1.0 + du * 0.00022 + d2 * 0.00000008), 0.0, 0.92);
#endif
}

void fragment() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 c = tint;
	float met = 0.68;
	if (style == 0) {
		c = use_instance_color ? v_inst_color : mix(paint_deep, paint_color, 0.72);
	} else if (style == 1) {
		c = use_instance_color ? v_inst_color : mix(paint_deep, paint_color, 0.75);
	} else if (style == 2) {
		float up = step(livery_split, lp.y);
		float st = 1.0 - step(0.055, abs(lp.y - stripe_y));
		c = mix(mix(col_lower, col_upper, up), col_stripe, st);
		met = 0.52;
	} else if (style == 3) {
		c = use_instance_color ? v_inst_color : mix(paint_col, accent_col, step(0.5, vcol.g) * 0.55);
		met = 0.45;
	} else if (style == 4) {
		c = mix(carbon_dark, carbon_light, 0.5);
	} else {
		c = use_instance_color ? mix(tint, v_inst_color, 0.82) : tint;
	}
	vec3 lit = c * (1.0 - met * 0.52) * v_sw_lit + mix(vec3(0.58, 0.72, 0.96), c * 1.4, met * 0.5) * (v_sw_spec * 0.48);
	ALBEDO = mix(lit, vec3(0.030, 0.039, 0.082), v_sw_fog);
#else
	if (style == 0) {
		// ------------------------------------------------------------ sedan
		float w = 0.011;
		float side = smoothstep(0.52, 0.86, abs(lp.x));
		float seam = 0.0;
		seam = max(seam, line_mask(lp.y, -0.74, w));
		seam = max(seam, line_mask(lp.z, -2.06, w) * smoothstep(-0.92, -0.35, lp.y));
		seam = max(seam, line_mask(lp.z, 1.96, w) * smoothstep(-0.85, -0.30, lp.y));
		seam = max(seam, line_mask(lp.z, -0.55, w) * side * smoothstep(-1.38, -1.05, lp.y));
		seam = max(seam, line_mask(lp.z, 1.10, w) * side * smoothstep(-1.38, -1.05, lp.y));
		seam = max(seam, line_mask(lp.y, -1.34, 0.02) * side);
		seam = clamp(seam * seam_strength, 0.0, 1.0);

		vec3 detail = texture(detail_tex, UV * 2.3).rgb;
		vec3 detail2 = texture(detail_tex, UV * 4.0 + vec2(0.31, 0.17)).rgb;
		float flake = detail2.r;
		float tone = (detail.r - 0.5) * 0.13 + (flake - 0.5) * 0.020;

		float shoulder = smoothstep(-1.30, -0.25, lp.y);
		vec3 col = mix(paint_deep, paint_color, shoulder * 0.9 + 0.1);
		col = mix(col, accent_color, 0.10 * smoothstep(0.55, 0.95, shoulder) * (0.6 + 0.4 * detail.g));
		col *= 1.0 + tone;

		float chip = smoothstep(0.78, 0.93, v_noise2(lp.zy * 18.0 + lp.xy * 7.0));
		float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
		float wearf = clamp(seam * 0.75 + chip * 0.30 * (0.4 + 0.6 * side) + edge * 0.20, 0.0, 1.0);
		col = mix(col, primer_color * (0.55 + 0.45 * detail.r), wearf * 0.55);

		float streak = v_fbm2(vec2(lp.z * 3.6, lp.y * 0.55), 4);
		float grime_n = v_fbm2(lp.zx * 1.4 + lp.zy * 0.9, 4);
		float bottom = smoothstep(-1.05, -1.48, lp.y);
		float grimef = clamp((grime_n * 0.55 + smoothstep(0.55, 0.92, streak) * 0.30 + bottom * 0.55), 0.0, 1.0);
		grimef *= (1.0 - wetness * 0.35);
		col = mix(col, grime_color, grimef * 0.45);
		col *= 1.0 - seam * 0.52;

		float wet = wetness * smoothstep(0.22, 0.80, v_fbm2(vec2(lp.z * 2.1, lp.y * 1.4) + 3.7, 4));
		float rough = mix(roughness_base, roughness_base + 0.24, grimef) + seam * 0.16;
		rough = mix(rough, 0.075, wet * 0.75);

		vec3 nm = texture(normal_tex, UV * vec2(1.25, 0.95)).rgb * 2.0 - 1.0;
		nm.xy *= mix(1.0, 0.55, seam);
		NORMAL_MAP = nm;
		NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.45, wet);

		ALBEDO = col;
		METALLIC = clamp(metallic_base * (1.0 - grimef * 0.45) + flake * 0.10, 0.0, 1.0);
		ROUGHNESS = clamp(rough, 0.03, 0.95);
		SPECULAR = 0.55;
		CLEARCOAT = clearcoat_amount * (1.0 - grimef * 0.65);
		CLEARCOAT_ROUGHNESS = mix(0.045, 0.16, grimef) * mix(1.0, 0.55, wet);
	} else if (style == 1) {
		// ------------------------------------------------------------ luxury
		vec3 n_obj = normalize(v_on);
		vec3 n_world = normalize(v_wn);
		mat3 frame = l_axis_frame(n_obj);
		vec2 uv = l_axis_uv(v_obj, n_obj);

		vec3 wp = (MODEL_MATRIX * vec4(v_obj, 1.0)).xyz;
		float dist = length(CAMERA_POSITION_WORLD - wp);
		float detail = clamp(1.0 - dist / 34.0, 0.12, 1.0);

		float seam = l_seam_at(v_obj.z);
		float seam_grad = (l_seam_at(v_obj.z + 0.004) - seam) / 0.004;
		float seam_shadow = seam * seam_strength;

		float height_mix = smoothstep(-1.75, -0.02, v_obj.y);
		vec3 col = mix(paint_deep, paint_top, height_mix);
		float up = clamp(n_world.y, 0.0, 1.0);
		col = mix(col, sheen_color * 0.16, up * up * 0.55);

		vec2 fuv = uv * flake_scale + v_obj.y * 13.7;
		float flake_a = l_noise(fuv * 2.0);
		float flake_b = l_noise(fuv * 5.0 + 11.0);
		float sparkle = smoothstep(0.70, 0.94, flake_a * 0.62 + flake_b * 0.38);
		col = mix(col, flake_color * 0.34, sparkle * flake_amount * flake_boost * detail * 0.55);

		float mottle = l_fbm(uv * 1.1 + v_obj.y * 0.7);
		col *= 0.86 + 0.24 * mottle;

		float bead = 0.0;
		if (rain_amount > 0.001 && up > 0.25) {
			vec2 cuv = uv * 46.0;
			vec2 cell = l_cell(cuv);
			float rnd = l_hash21(vec2(cell.y * 83.1, 4.7));
			float droplet = (1.0 - smoothstep(0.05, 0.24, cell.x)) * smoothstep(0.55, 0.85, rnd) * up;
			bead = droplet * rain_amount;
		}
		float beads_grad_x = (l_noise(uv * 70.0 + vec2(0.006, 0.0)) - l_noise(uv * 70.0)) / 0.006;
		float beads_grad_y = (l_noise(uv * 70.0 + vec2(0.0, 0.006)) - l_noise(uv * 70.0)) / 0.006;

		vec3 nt_fine = texture(normal_tex, uv * 0.55).rgb * 2.0 - 1.0;
		vec3 nt_flake = texture(flake_tex, uv * 6.0).rgb * 2.0 - 1.0;
		vec3 nm = vec3(nt_fine.xy + nt_flake.xy * 0.45, 1.0);
		nm.xy *= normal_strength * (0.35 + 0.65 * detail);
		vec3 n_pert = normalize(frame * normalize(nm));
		n_pert += frame * vec3(seam_grad * 0.0016 * seam_strength, 0.0, 0.0);
		n_pert += frame * vec3(beads_grad_x, beads_grad_y, 0.0) * 0.0009;
		n_pert = normalize(n_pert);
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

		float fres = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
		float wearl = fres * wear_amount;
		col = mix(col, edge_color * 0.55, wearl * 0.30);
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
	} else if (style == 2) {
		// ------------------------------------------------------------ police
		float split = smoothstep(-0.015, 0.015, lpos.y - livery_split);
		vec3 base = mix(col_lower, col_upper, split);

		float stripe = 1.0 - smoothstep(0.045, 0.075, abs(lpos.y - stripe_y));
		base = mix(base, col_stripe, stripe * 0.88);

		float seams = max(aa_line(lpos.z / panel_z, 0.0055), aa_line(lpos.y / panel_y, 0.0042) * 0.75);
		base *= 1.0 - seams * 0.52;

		float low = smoothstep(-1.25, -2.65, lpos.y);
		float n1 = fbm(vec2(lpos.z * 1.7, lpos.y * 3.1));
		float dirt = low * grime * (0.35 + 0.65 * n1);
		float streak = smoothstep(0.55, 0.86, fbm(vec2(lpos.z * 8.5, lpos.y * 0.7)))
			* smoothstep(-0.25, -2.2, lpos.y);
		base = mix(base, vec3(0.105, 0.096, 0.086), clamp(dirt * 0.70 + streak * 0.30, 0.0, 1.0));

		float scr = smoothstep(0.60, 0.78, vnoise(vec2(lpos.z * 54.0, lpos.y * 4.0))) * wear;
		base = mix(base, vec3(0.42, 0.44, 0.47), scr * 0.30);
		float chip = smoothstep(0.70, 0.84, fbm(lpos.zy * 6.3)) * wear;
		base = mix(base, vec3(0.24, 0.23, 0.22), chip * 0.35);

		ALBEDO = base;
		METALLIC = clamp(0.15 + scr * 0.5 + chip * 0.3, 0.0, 1.0);
		ROUGHNESS = clamp(0.27 + dirt * 0.34 + scr * 0.16 + seams * 0.12 - stripe * 0.08, 0.07, 0.94);
		CLEARCOAT = (1.0 - dirt) * 0.42;
		CLEARCOAT_ROUGHNESS = 0.16;
		NORMAL_MAP = texture(normal_tex, UV * 1.6).rgb;
		NORMAL_MAP_DEPTH = normal_strength * (0.75 + dirt * 0.9 + chip);
	} else if (style == 3) {
		// ------------------------------------------------------------ truck
		vec2 uv = UV * scale;
		float part = seed + vcol.x * 13.0;
		float px = max(length(fwidth(uv)), 0.0001);
		float detail = 1.0 - smoothstep(0.006, 0.05, px);
		float low = clamp(-v_obj_y / 6.0, 0.0, 1.0);
		float broad = t_fbm2(uv * 0.55 + part, 4);
		float fine = t_noise2(uv * 6.0 + part);

		vec3 col = paint_col;
		float rough = rough_base;
		float metal = metal_base;
		float h = 0.0;
		float ao = 1.0;

		if (pattern == 0) {
			vec2 cell;
			vec2 f;
			float rnd;
			float seam = t_panels(uv, vec2(3.6, 2.2), 0.42, part, cell, f, rnd);
			col *= 0.93 + rnd * 0.14;
			col = mix(col, col * 0.42, seam * 0.75);
			h -= seam * 0.004;
			ao *= 1.0 - seam * 0.45;
			float chip = smoothstep(0.68, 0.82, t_turb2(uv * 3.1 + part, 3)) * wear;
			chip = max(chip, smoothstep(0.80, 0.93, t_turb2(uv * 9.0 + part * 2.0, 2)) * wear * 0.6);
			float primer = smoothstep(0.52, 0.64, t_turb2(uv * 3.1 + part, 3)) * (1.0 - chip);
			col = mix(col, accent_col * 0.55, primer * 0.22 * wear);
			col = mix(col, bare_col * (0.75 + 0.35 * broad), chip);
			metal = mix(metal, 0.92, chip);
			rough = mix(rough, 0.30, chip);
			h += chip * 0.0012;
			float belly = smoothstep(0.55, 1.0, low) * wear;
			col = mix(col, bare_col * 0.9, belly * 0.25 * (0.5 + broad));
			metal = mix(metal, 0.85, belly * 0.35);
			rough = mix(rough, 0.36, belly * 0.4);
		} else if (pattern == 1) {
			vec2 g = fract(uv * 5.2 + vec2(0.0, step(1.0, mod(floor(uv.x * 5.2), 2.0)) * 0.5)) - 0.5;
			vec2 d = vec2(g.x + g.y, g.x - g.y) * vec2(0.62, 1.35);
			float loz = smoothstep(0.32, 0.16, length(d)) * detail;
			float wear_top = smoothstep(0.35, 0.85, t_fbm2(uv * 0.9 + part, 3));
			col = paint_col * (0.86 + 0.22 * broad);
			col = mix(col, bare_col, loz * (0.35 + 0.4 * wear_top));
			rough = mix(0.52 + broad * 0.18, 0.26, loz);
			metal = mix(0.38, 0.9, loz);
			h += loz * 0.0035;
			ao *= 1.0 - (1.0 - loz) * 0.12;
			float seam = 1.0 - smoothstep(0.0, 0.035, min(abs(fract(uv.x / 2.0 + 0.5) - 0.5) * 2.0,
				abs(fract(uv.y / 2.0 + 0.5) - 0.5) * 2.0) * 2.0);
			col = mix(col, col * 0.45, seam * 0.6);
			h -= seam * 0.003;
		} else if (pattern == 2) {
			float stripes = step(0.5, fract((uv.x + uv.y) * 1.15 + part));
			vec3 hazard = mix(vec3(0.035, 0.032, 0.030), accent_col * 1.25, stripes);
			float chip = smoothstep(0.70, 0.84, t_turb2(uv * 4.0 + part, 3)) * wear;
			col = mix(hazard, bare_col * 0.8, chip);
			rough = mix(0.55, 0.32, chip);
			metal = mix(0.15, 0.85, chip);
			h += chip * 0.001 + (stripes - 0.5) * 0.0006;
		} else {
			col = mix(paint_col, vec3(0.018, 0.019, 0.021), 0.55 + broad * 0.2);
			col *= 0.9 + fine * 0.18;
			rough = 0.82 + fine * 0.08;
			metal = 0.03;
			h += (fine - 0.5) * 0.0016 * detail;
			ao *= 0.9;
		}

		float rust_mask = t_turb2(uv * 1.25 + part * 0.7, 4);
		rust_mask = smoothstep(0.48, 0.78, rust_mask) * rust_amount
			* (0.25 + 0.95 * smoothstep(0.18, 0.95, low));
		float drip = smoothstep(0.42, 0.75, t_streaks(uv, 2.2, part * 1.7)) * oil_grime;
		col = mix(col, rust_col * (0.65 + 0.75 * broad), rust_mask * 0.75);
		col *= 1.0 - drip * 0.38;
		col *= 0.86 + 0.22 * broad;
		col = mix(col, col * 0.45, smoothstep(0.62, 0.9, fine) * oil_grime * 0.25 * detail);
		rough += rust_mask * 0.4 + drip * 0.12 + (1.0 - detail) * 0.05;
		metal *= 1.0 - rust_mask * 0.65;

		float scratch = t_scratches(uv * 1.7, 1.4, part) * detail;
		col = mix(col, bare_col, scratch * 0.35);
		metal = mix(metal, 0.9, scratch * 0.4);
		rough = mix(rough, 0.24, scratch * 0.35);
		h += scratch * 0.0008;

		ALBEDO = col;
		METALLIC = clamp(metal, 0.0, 1.0);
		ROUGHNESS = clamp(rough, 0.05, 1.0);
		SPECULAR = 0.5;
		AO = clamp(ao * (1.0 - rust_mask * 0.2), 0.0, 1.0);
		AO_LIGHT_AFFECT = 0.3;
		NORMAL_MAP = texture(normal_tex, uv * normal_scale).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
		NORMAL = t_bump(NORMAL, VERTEX, h, 1.0);
	} else if (style == 4) {
		// ------------------------------------------------------------ carbon
		vec3 n_obj = normalize(v_on);
		vec2 uv = v_obj.xz;
		float up = clamp(n_obj.y, 0.0, 1.0);

		vec2 wuv = uv * weave_scale;
		vec2 cell = floor(wuv * 2.0);
		float block = mod(cell.x + cell.y, 2.0);
		float rib = 0.5 + 0.5 * sin(wuv.y * 6.28318 * 8.0 + block * 3.14159);
		float warp = 0.5 + 0.5 * sin(wuv.x * 6.28318 * 8.0 + block * 3.14159);
		float weave = mix(rib, warp, block) * 0.5 + 0.5;
		vec3 col = mix(carbon_dark, carbon_light, weave * 0.55);
		col = mix(col, vec3(0.055, 0.10, 0.16), weave * up * 0.22);

		float wet = l_fbm(uv * 1.6 + 4.0);
		col *= 0.92 + 0.16 * wet;

		vec2 bp = abs(uv - vec2(0.0, 0.30));
		float border = max(l_line(bp.x, 1.30, 0.010), l_line(bp.y, 2.35, 0.010));
		border *= step(abs(uv.x), 1.36) * step(abs(uv.y - 0.30), 2.41);
		float crest = 0.0;
		{
			vec2 q = (uv - vec2(0.0, -1.15)) * vec2(1.0, 1.0);
			float tri = max(abs(q.x) * 0.9 + q.y * 0.9, -q.y - 0.014);
			crest = 1.0 - smoothstep(0.010, 0.020, tri);
			float inner = 1.0 - smoothstep(0.035, 0.045, abs(q.x) * 0.9 + q.y * 0.9 + 0.02);
			crest *= inner;
		}

		vec3 nw = texture(weave_tex, wuv * 0.5).rgb * 2.0 - 1.0;
		vec3 nf = texture(normal_tex, uv * 0.8).rgb * 2.0 - 1.0;
		vec3 n_tan = vec3(nw.xy * weave_strength + nf.xy * 0.35, 1.0);
		vec3 n_pert = normalize(vec3(n_tan.x, n_tan.z, n_tan.y));
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

		ALBEDO = mix(col, inlay_color * 0.35, border * 0.7);
		METALLIC = 0.30 + border * 0.35;
		ROUGHNESS = clamp(0.40 + (1.0 - weave) * 0.10 + (1.0 - up) * 0.15 - wet * 0.05, 0.12, 0.85);
		CLEARCOAT = 0.38;
		CLEARCOAT_ROUGHNESS = 0.11 + (1.0 - up) * 0.10;
		SPECULAR = 0.5;
		EMISSION = emblem_color * crest * 0.55;
		AO = mix(0.72, 1.0, weave);
		AO_LIGHT_AFFECT = 0.4;
	} else {
		// ------------------------------------------------------------ traffic placeholder
		float n = v_noise3(obj_pos * 1.55);
		float streak = v_noise3(vec3(obj_pos.x * 4.2, obj_pos.y * 0.55, obj_pos.z * 0.75));
		vec3 base = tint;
		if (use_instance_color) {
			base = v_inst_color;
		}
		base *= 0.74 + 0.48 * n;
		float sx = abs(fract(obj_pos.x * 1.05) - 0.5);
		float sz = abs(fract(obj_pos.z * 0.82) - 0.5);
		float seam = min(sx, sz);
		base *= 1.0 - 0.38 * smoothstep(0.465, 0.5, 0.5 - seam);
		// Large cargo-deck panel grid: kills the single flat colour slab when
		// the car is viewed from above.
		float deck_x = abs(fract(obj_pos.x * 0.46) - 0.5);
		float deck_z = abs(fract(obj_pos.z * 0.31) - 0.5);
		float deck_seam = 1.0 - smoothstep(0.0, 0.018, min(deck_x, deck_z));
		base *= 1.0 - deck_seam * 0.28;
		base = mix(base, base * 0.58, grime * smoothstep(0.42, 0.82, streak));
		// Traffic decks are cargo steel, not a painted billboard: from above the
		// old full-face body colour read as one giant slab light.  Keep the
		// colour on the flanks and use dark gunmetal with panel seams on top.
		float up_face = smoothstep(0.55, 0.95, v_on.y);
		vec3 deck = vec3(0.050, 0.056, 0.066) * (0.70 + 0.62 * n);
		deck = mix(deck, base * 0.42, 0.16);
		base = mix(base, deck, up_face * 0.84);
		base *= 1.0 - deck_seam * 0.34 * up_face;
		base *= 1.0 + (v_inst - 0.5) * instance_variation;
		vec3 bump = vec3(
			v_noise3(obj_pos * 8.0) - 0.5,
			v_noise3(obj_pos * 8.0 + 5.3) - 0.5,
			v_noise3(obj_pos * 8.0 + 11.7) - 0.5);
		NORMAL = normalize(NORMAL + bump * 0.26);
		ALBEDO = base;
		METALLIC = metallic;
		ROUGHNESS = clamp(roughness + (n - 0.5) * 0.34 + grime * 0.10, 0.04, 1.0);
	}
#endif
}
