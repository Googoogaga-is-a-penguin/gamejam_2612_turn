// ============================================================================
//  truck_paint.gdshader — painted armour, tread-plate deck, hazard stripes,
//  rubber trim. Procedural albedo, roughness, rust/oil and a real normal map.
//  pattern: 0 = painted panel, 1 = tread plate, 2 = hazard, 3 = rubber
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/truck/gfx/truck_lib.gdshaderinc"

uniform vec3 paint_col : source_color = vec3(0.30, 0.34, 0.37);
uniform vec3 accent_col : source_color = vec3(0.41, 0.23, 0.12);
uniform vec3 rust_col : source_color = vec3(0.26, 0.11, 0.045);
uniform vec3 bare_col : source_color = vec3(0.50, 0.53, 0.55);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.25;
uniform float normal_depth : hint_range(0.0, 2.0) = 0.9;
uniform float wear : hint_range(0.0, 1.5) = 0.55;
uniform float rust_amount : hint_range(0.0, 1.5) = 0.55;
uniform float oil_grime : hint_range(0.0, 1.5) = 0.55;
uniform float rough_base : hint_range(0.0, 1.0) = 0.42;
uniform float metal_base : hint_range(0.0, 1.0) = 0.30;
uniform float seed = 0.0;
uniform float scale = 1.0;
uniform int pattern : hint_range(0, 3) = 0;

varying vec3 vcol;
varying float v_obj_y;

void vertex() {
	vcol = COLOR.rgb;
	v_obj_y = VERTEX.y;
}

void fragment() {
	vec2 uv = UV * scale;
	float part = seed + vcol.x * 13.0;
	float px = max(length(fwidth(uv)), 0.0001);
	float detail = 1.0 - smoothstep(0.006, 0.05, px);
	float low = clamp(-v_obj_y / 6.0, 0.0, 1.0);          // 0 deck -> 1 belly
	float broad = t_fbm2(uv * 0.55 + part, 4);
	float fine = t_noise2(uv * 6.0 + part);

	vec3 col = paint_col;
	float rough = rough_base;
	float metal = metal_base;
	float h = 0.0;
	float ao = 1.0;

	if (pattern == 0) {
		// Painted armour: real panel grid, per-panel tint, seam shadow.
		vec2 cell;
		vec2 f;
		float rnd;
		float seam = t_panels(uv, vec2(3.6, 2.2), 0.42, part, cell, f, rnd);
		col *= 0.93 + rnd * 0.14;
		col = mix(col, col * 0.42, seam * 0.75);
		h -= seam * 0.004;
		ao *= 1.0 - seam * 0.45;
		// Paint chips: bare alloy with a primer halo.
		float chip = smoothstep(0.68, 0.82, t_turb2(uv * 3.1 + part, 3)) * wear;
		chip = max(chip, smoothstep(0.80, 0.93, t_turb2(uv * 9.0 + part * 2.0, 2)) * wear * 0.6);
		float primer = smoothstep(0.52, 0.64, t_turb2(uv * 3.1 + part, 3)) * (1.0 - chip);
		col = mix(col, accent_col * 0.55, primer * 0.22 * wear);
		col = mix(col, bare_col * (0.75 + 0.35 * broad), chip);
		metal = mix(metal, 0.92, chip);
		rough = mix(rough, 0.30, chip);
		h += chip * 0.0012;
		// Edge wear driven by the object-space belly (rocker panels / corners).
		float belly = smoothstep(0.55, 1.0, low) * wear;
		col = mix(col, bare_col * 0.9, belly * 0.25 * (0.5 + broad));
		metal = mix(metal, 0.85, belly * 0.35);
		rough = mix(rough, 0.36, belly * 0.4);
	} else if (pattern == 1) {
		// Diamond tread plate.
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
		// Grid seams every 2 m.
		float seam = 1.0 - smoothstep(0.0, 0.035, min(abs(fract(uv.x / 2.0 + 0.5) - 0.5) * 2.0,
			abs(fract(uv.y / 2.0 + 0.5) - 0.5) * 2.0) * 2.0);
		col = mix(col, col * 0.45, seam * 0.6);
		h -= seam * 0.003;
	} else if (pattern == 2) {
		// Hazard chevrons: black / ochre, chipped by wear.
		float stripes = step(0.5, fract((uv.x + uv.y) * 1.15 + part));
		vec3 hazard = mix(vec3(0.035, 0.032, 0.030), accent_col * 1.25, stripes);
		float chip = smoothstep(0.70, 0.84, t_turb2(uv * 4.0 + part, 3)) * wear;
		col = mix(hazard, bare_col * 0.8, chip);
		rough = mix(0.55, 0.32, chip);
		metal = mix(0.15, 0.85, chip);
		h += chip * 0.001 + (stripes - 0.5) * 0.0006;
	} else {
		// Rubber / dark trim: dense grain, almost no metal.
		col = mix(paint_col, vec3(0.018, 0.019, 0.021), 0.55 + broad * 0.2);
		col *= 0.9 + fine * 0.18;
		rough = 0.82 + fine * 0.08;
		metal = 0.03;
		h += (fine - 0.5) * 0.0016 * detail;
		ao *= 0.9;
	}

	// Rust blooms climbing from the belly and around chips.
	float rust_mask = t_turb2(uv * 1.25 + part * 0.7, 4);
	rust_mask = smoothstep(0.48, 0.78, rust_mask) * rust_amount
		* (0.25 + 0.95 * smoothstep(0.18, 0.95, low));
	// Vertical oil / rain runs.
	float drip = smoothstep(0.42, 0.75, t_streaks(uv, 2.2, part * 1.7)) * oil_grime;
	// Grime settles in seams and low areas (screen-space independent).
	col = mix(col, rust_col * (0.65 + 0.75 * broad), rust_mask * 0.75);
	col *= 1.0 - drip * 0.38;
	col *= 0.86 + 0.22 * broad;
	col = mix(col, col * 0.45, smoothstep(0.62, 0.9, fine) * oil_grime * 0.25 * detail);
	rough += rust_mask * 0.4 + drip * 0.12 + (1.0 - detail) * 0.05;
	metal *= 1.0 - rust_mask * 0.65;

	// Scratches catching the neon.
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
}
