// ============================================================================
//  truck_metal.gdshader — bare / brushed / cast alloy with weld beads, rust,
//  oil grime and heat discolouration around the thruster nozzles.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/truck/gfx/truck_lib.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.42, 0.45, 0.47);
uniform vec3 rust_col : source_color = vec3(0.25, 0.10, 0.045);
uniform vec3 heat_col : source_color = vec3(0.30, 0.20, 0.30);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.4;
uniform float normal_depth : hint_range(0.0, 2.0) = 1.0;
uniform float rust_amount : hint_range(0.0, 1.5) = 0.45;
uniform float oil_grime : hint_range(0.0, 1.5) = 0.5;
uniform float rough_base : hint_range(0.0, 1.0) = 0.38;
uniform float metal_amount : hint_range(0.0, 1.0) = 0.9;
uniform float brushed : hint_range(0.0, 1.0) = 0.6;
uniform float heat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;
uniform float scale = 1.0;

varying vec3 vcol;
varying float v_obj_y;

void vertex() {
	vcol = COLOR.rgb;
	v_obj_y = VERTEX.y;
}

void fragment() {
	vec2 uv = UV * scale;
	float part = seed + vcol.x * 17.0;
	float px = max(length(fwidth(uv)), 0.0001);
	float detail = 1.0 - smoothstep(0.006, 0.05, px);
	float brushed_n = t_noise2(vec2(uv.x * 0.35, uv.y * 52.0) + part);
	float brushed_f = t_noise2(vec2(uv.x * 1.4, uv.y * 190.0) + part * 1.7);
	float broad = t_fbm2(uv * 0.7 + part, 4);
	float fine = t_noise2(uv * 9.0 + part);
	float micro = t_noise2(uv * 48.0 + part * 2.0);

	vec3 col = tint * (0.88 + 0.16 * brushed_n * brushed + 0.07 * brushed_f * brushed);
	col *= 0.9 + 0.18 * broad + 0.05 * fine;
	float rough = rough_base + brushed_f * 0.05 * brushed;
	float metal = metal_amount;
	float h = 0.0;

	// Cast/machined tooling rings on round stock.
	float rings = sin(uv.y * 38.0 + broad * 5.0) * 0.5 + 0.5;
	col *= 0.97 + rings * 0.04 * detail * (1.0 - brushed);
	h += (fine - 0.5) * 0.0016 + (micro - 0.5) * 0.0005;

	// Weld beads along the panel borders (metric v roughly along stock).
	float weld = 1.0 - smoothstep(0.0, 0.045, abs(fract(uv.y / 1.9) - 0.5) * 1.9 - 0.86);
	weld *= step(0.78, t_noise2(vec2(uv.x * 1.1, uv.y * 0.25) + part));
	col = mix(col, tint * 0.62, weld * 0.65);
	h += weld * 0.0042;
	rough += weld * 0.14;

	// Heat discolouration near the nozzles (straw -> blue -> soot).
	float heat = smoothstep(-2.2, -4.6, v_obj_y) * heat_amount;
	vec3 heat_tint = mix(vec3(0.46, 0.30, 0.14), vec3(0.16, 0.18, 0.30),
		smoothstep(-3.2, -5.0, v_obj_y));
	col = mix(col, col * 0.45 + heat_tint * 0.55, heat * 0.55);
	rough += heat * 0.1;

	// Rust patches + oil runs.
	float rust_mask = smoothstep(0.50, 0.78, t_turb2(uv * 1.4 + part * 0.8, 4))
		* rust_amount * (0.45 + 0.7 * broad);
	float drip = smoothstep(0.45, 0.78, t_streaks(uv, 2.6, part * 2.1)) * oil_grime;
	col = mix(col, rust_col * (0.7 + 0.6 * broad), rust_mask * 0.8);
	col *= 1.0 - drip * 0.45;
	metal *= 1.0 - rust_mask * 0.6;
	rough += rust_mask * 0.36 + drip * 0.14;
	h += rust_mask * 0.0018;

	// Soot grime in the nozzle throat.
	float soot = smoothstep(0.72, 0.92, t_noise2(uv * 14.0 + part)) * oil_grime * 0.25 * detail;
	col = mix(col, vec3(0.02, 0.02, 0.02), soot);

	ALBEDO = col;
	METALLIC = clamp(metal * (1.0 - rust_mask * 0.55), 0.0, 1.0);
	ROUGHNESS = clamp(rough + rust_mask * 0.32 + drip * 0.1, 0.04, 1.0);
	SPECULAR = 0.55;
	AO = clamp(1.0 - rust_mask * 0.18, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.25;
	NORMAL_MAP = texture(normal_tex, uv * normal_scale).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	NORMAL = t_bump(NORMAL, VERTEX, h, 1.0);
}
