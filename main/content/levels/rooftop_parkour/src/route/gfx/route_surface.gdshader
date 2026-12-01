// ============================================================================
//  route_surface.gdshader — one PBR surface shader for the near route.
//  style: 0 concrete/plaster   1 roof membrane   2 painted metal
//         3 brushed steel      4 interior tile    5 floor paint
//         6 rubber/asphalt
//  All detail is world-space procedural: albedo variation, roughness break-up,
//  layered grime, rain streaks, puddles and derivative normal bump.
//  Vertex COLOR carries per-piece tint (batch merge keeps draw calls low).
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform int style = 0;
uniform vec3 base_color : source_color = vec3(0.30, 0.30, 0.29);
uniform vec3 alt_color : source_color = vec3(0.10, 0.10, 0.11);
uniform vec3 dirt_color : source_color = vec3(0.025, 0.024, 0.026);
uniform vec3 rust_color : source_color = vec3(0.22, 0.095, 0.040);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.85;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float noise_scale = 1.0;
uniform float grime : hint_range(0.0, 1.5) = 0.35;
uniform float streak : hint_range(0.0, 1.5) = 0.2;
uniform float bump_strength : hint_range(0.0, 2.0) = 0.55;
uniform float panel_size = 2.0;
uniform float rust : hint_range(0.0, 1.5) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;

varying vec3 v_wp;
varying vec3 v_wn;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_wn);
	vec3 an = abs(n);
	vec2 p;
	int axis = 0;                     // 0 floor-like, 1 x-facing, 2 z-facing
	if (an.y > max(an.x, an.z)) {
		p = v_wp.xz;
		axis = 0;
	} else if (an.x > an.z) {
		p = vec2(v_wp.z, v_wp.y);
		axis = 1;
	} else {
		p = vec2(v_wp.x, v_wp.y);
		axis = 2;
	}

	vec3 tint = base_color * COLOR.rgb;
	float dist = length(v_wp - CAMERA_POSITION_WORLD);
	float far_fade = 1.0 - smoothstep(40.0, 160.0, dist);
	float px = max(length(fwidth(p)), 0.0002);

	float broad = r_fbm2(p * noise_scale * 0.55 + seed, 3);
	float fine = r_noise2(p * noise_scale * 7.0 + seed * 1.7);
	float micro = r_noise2(p * noise_scale * 31.0 + seed * 3.1);
	float very_fine = r_noise2(p * noise_scale * 46.0 + seed * 5.3);
	float det = 1.0 - smoothstep(0.003, 0.022, px);
	float det2 = 1.0 - smoothstep(0.006, 0.055, px);
	float streaks = r_streaks(p, 3.4, seed * 2.0);

	vec3 col = tint;
	float rough = roughness_base;
	float metal = metallic_base;
	float height = 0.0;
	float ao = 1.0;
	float edge = 0.0;

	if (style == 0) {
		// ---------------------------------------------------------- concrete
		col *= 0.80 + 0.34 * broad + 0.10 * (fine - 0.5);
		col += vec3(0.020, 0.019, 0.017) * smoothstep(0.62, 0.92, micro) * det2;
		float agg = smoothstep(0.58, 0.86, very_fine) * det;
		col += agg * 0.035;
		if (axis == 0) {
			// saw-cut expansion joints + drainage slope grime
			float jx = r_grid_line(p.x / max(panel_size, 0.5), 0.010);
			float jz = r_grid_line(p.y / max(panel_size, 0.5), 0.010);
			float joint = max(jx, jz);
			col = mix(col, col * 0.42 + dirt_color, joint * 0.85);
			height -= joint * 0.020;
			float slope = smoothstep(0.2, 1.0, length(fract(p / 7.2) - 0.5));
			col = mix(col, dirt_color, slope * 0.10 * grime);
		} else {
			// formwork seams + tie holes
			float seam = r_grid_line(p.x / max(panel_size, 0.5), 0.008);
			col = mix(col, col * 0.72, seam * 0.55);
			float tie = 1.0 - smoothstep(0.04, 0.07, length(fract(p / max(panel_size, 0.5)) - 0.5));
			col -= tie * 0.03;
			height -= seam * 0.012 - tie * 0.006;
		}
		float g = clamp(grime * (0.62 * broad + 0.38 * fine), 0.0, 1.0);
		col = mix(col, dirt_color, g * 0.46);
		float st = streak * smoothstep(0.52, 0.92, streaks) * (1.0 - 0.4 * an.y);
		col = mix(col, dirt_color * 1.2, st * 0.38);
		// moss/algae in horizontal damp edges
		float moss = smoothstep(0.68, 0.92, r_fbm2(p * 0.7 + 9.3 + seed, 3)) * (0.35 + 0.65 * an.y);
		col = mix(col, vec3(0.045, 0.055, 0.038), moss * 0.16 * grime);
		height += broad * 0.010 + fine * 0.004 * far_fade * det2;
		rough = clamp(roughness_base + (broad - 0.5) * 0.18 + fine * 0.05, 0.12, 1.0);
		// puddles only on up-facing surfaces
		float pud = smoothstep(0.54, 0.70, r_fbm2(p * 0.24 + 3.7 + seed, 3)) * an.y * wetness;
		pud *= 1.0 - smoothstep(0.04, 0.16, px * 2.0);
		col = mix(col, col * 0.36 + vec3(0.006, 0.009, 0.013), pud * 0.88);
		rough = mix(rough, 0.055, pud);
		metal = mix(metal, 0.08, pud);
		height += sin((p.x + p.y) * 11.0) * 0.0008 * pud * det;
		edge = 0.0;
	} else if (style == 1) {
		// ------------------------------------------------------ roof membrane
		col *= 0.74 + 0.38 * broad + 0.12 * (fine - 0.5);
		float gravel = smoothstep(0.55, 0.90, very_fine) * det;
		col += gravel * 0.045;
		float seam = r_grid_line(p.y / 1.25, 0.012);
		seam *= 0.75 + 0.25 * r_hash11(floor(p.y / 1.25) + seed);
		col = mix(col, alt_color, seam * 0.55);
		height -= seam * 0.015;
		float patch = smoothstep(0.72, 0.88, r_fbm2(p * 0.42 + seed + 13.0, 3));
		col = mix(col, alt_color * 0.9, patch * 0.42);
		float pud = smoothstep(0.48, 0.66, r_fbm2(p * 0.20 + 5.1 + seed, 3)) * an.y * wetness;
		pud *= 1.0 - smoothstep(0.03, 0.12, px);
		col = mix(col, col * 0.30 + vec3(0.005, 0.008, 0.012), pud * 0.92);
		rough = mix(roughness_base, 0.06, pud);
		metal = mix(metal, 0.10, pud);
		col = mix(col, dirt_color, clamp(grime * (0.5 * broad + 0.5 * micro), 0.0, 1.0) * 0.55);
		height += broad * 0.012 + gravel * 0.004 * far_fade;
		height += sin((p.x * 0.7 + p.y) * 8.0) * 0.0007 * pud * det;
		col += vec3(0.010, 0.008, 0.005) * smoothstep(0.75, 0.95, r_noise2(p * 3.1 + 7.0));
	} else if (style == 2 || style == 3) {
		// --------------------------------------------------------- metal sheet
		vec2 cell;
		vec2 f;
		float rnd;
		float seam = r_panels(p, vec2(max(panel_size, 0.2), max(panel_size, 0.2) * 0.78),
			0.0, seed, cell, f, rnd);
		vec3 panel_tint = tint * (0.86 + 0.24 * rnd);
		col = panel_tint * (0.88 + 0.16 * fine);
		if (style == 3) {
			// brushed direction: long thin streaks
			float brush = r_noise2(vec2(p.x * 1.3, p.y * 42.0) + seed);
			col *= 0.84 + 0.26 * brush;
			col = mix(col, vec3(0.52, 0.55, 0.58) * COLOR.rgb, 0.10 * brush);
			rough = clamp(roughness_base + (brush - 0.5) * 0.16, 0.10, 0.7);
			metal = metallic_base;
			height += brush * 0.0025 * far_fade;
		} else {
			// painted steel: paint wear + exposed primer at seams
			float wear = smoothstep(0.62, 0.82, r_fbm2(p * 1.4 + seed + 4.0, 3));
			col = mix(col, alt_color * 1.2, wear * 0.20);
			col = mix(col, col * 0.55 + dirt_color, seam * 0.55);
			rough = clamp(roughness_base + (rnd - 0.5) * 0.12 + wear * 0.16, 0.14, 1.0);
			metal = mix(metallic_base, 0.35, wear * 0.5);
			height -= seam * 0.012 + wear * 0.0015 * far_fade;
		}
		// rust bleeding from seams and lower areas
		float rust_mask = smoothstep(0.58, 0.86, r_fbm2(vec2(p.x * 1.6, p.y * 0.25) + seed, 3));
		rust_mask *= smoothstep(0.30, 0.95, streaks) * rust;
		col = mix(col, rust_color, rust_mask * 0.62);
		rough = mix(rough, 0.86, rust_mask * 0.6);
		metal = mix(metal, 0.20, rust_mask * 0.5);
		float g = clamp(grime * (0.5 * broad + 0.5 * fine), 0.0, 1.0);
		col = mix(col, dirt_color, g * 0.35);
		height += (fine - 0.5) * 0.0016 * far_fade;
		// wet film on metal
		col *= 1.0 - 0.12 * wetness * (1.0 - an.y);
		rough = mix(rough, 0.18, wetness * 0.35 * (1.0 - an.y));
		edge = seam;
	} else if (style == 4) {
		// -------------------------------------------------------- interior tile
		vec2 cell;
		vec2 f;
		float rnd;
		float tile = r_panels(p, vec2(max(panel_size, 0.05), max(panel_size, 0.05)),
			0.0, seed, cell, f, rnd);
		float grout = tile;
		col = tint * (0.90 + 0.14 * rnd) * (0.94 + 0.10 * fine);
		col = mix(col, alt_color, grout * 0.75);
		height -= grout * 0.004;
		float damp = smoothstep(0.60, 0.85, r_fbm2(vec2(p.x * 2.0, p.y * 0.5) + seed, 3));
		col = mix(col, dirt_color, damp * 0.22 * grime);
		float g = clamp(grime * (0.65 * fine + 0.35 * broad), 0.0, 1.0);
		col = mix(col, dirt_color, g * 0.25);
		rough = clamp(roughness_base + (rnd - 0.5) * 0.10, 0.18, 0.95);
		height += fine * 0.0009 * far_fade;
	} else if (style == 5) {
		// ------------------------------------------------------------ paint
		float wear = smoothstep(0.55, 0.80, r_fbm2(p * 2.6 + seed, 3));
		col = mix(tint, tint * 0.55 + dirt_color, wear * 0.45);
		col = mix(col, dirt_color, clamp(grime * fine, 0.0, 1.0) * 0.35);
		rough = clamp(roughness_base + wear * 0.25, 0.25, 1.0);
		height = wear * 0.0012 * far_fade;
	} else {
		// ------------------------------------------------------ rubber/asphalt
		col = tint * (0.82 + 0.26 * broad);
		col += vec3(0.018, 0.016, 0.014) * smoothstep(0.62, 0.9, very_fine) * det2;
		float oil = smoothstep(0.66, 0.88, r_fbm2(p * 0.8 + seed, 3));
		col = mix(col, alt_color, oil * 0.45);
		rough = clamp(roughness_base + (fine - 0.5) * 0.14, 0.35, 1.0);
		height += (micro - 0.5) * 0.002 * far_fade * det;
	}

	col = mix(col, dirt_color, clamp(grime * 0.12, 0.0, 0.3));
	ALBEDO = max(col, vec3(0.0));
	ROUGHNESS = clamp(rough, 0.035, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	SPECULAR = mix(0.5, 0.35, clamp(wetness * 0.5, 0.0, 1.0));

	float bump_scale = bump_strength * mix(0.35, 1.0, far_fade);
	bump_scale *= 1.0 - smoothstep(0.02, 0.08, px) * 0.7;
	NORMAL = r_bump(NORMAL, VERTEX, height, bump_scale);

	// Slight ambient occlusion in seams / panel gaps.
	AO = clamp(1.0 - edge * 0.35 - (style == 4 ? 0.12 : 0.0), 0.55, 1.0);
}
