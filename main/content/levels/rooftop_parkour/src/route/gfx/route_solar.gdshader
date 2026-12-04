// ============================================================================
//  route_solar.gdshader — V4 Armored Photovoltaic / High-Voltage Capacitor Panel
//  STRICT ZERO EMISSION: relies 100% on wet tempered glass specular (0.04-0.12),
//  metallic copper/silver busbar grid, recessed anodized valleys & normal bump.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 cell_color : source_color = vec3(0.032, 0.058, 0.105);
uniform vec3 sheen_color : source_color = vec3(0.46, 0.34, 0.22);
uniform float cells_x = 6.0;
uniform float cells_y = 10.0;
uniform float rough_base = 0.14;
uniform float wetness = 0.85;
uniform float seed = 0.0;

varying vec2 v_uv;
varying vec3 v_wp;

void vertex() {
	v_uv = UV;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = clamp(v_uv, 0.0, 1.0);
	vec2 grid = uv * vec2(cells_x, cells_y);
	vec2 cell = floor(grid);
	vec2 f = fract(grid);
	float rnd = r_hash21(cell + seed);

	// Deep obsidian-blue silicon wafer with subtle crystalline variation
	vec3 col = cell_color * (0.76 + 0.42 * rnd);
	float micro = r_noise2(uv * 85.0 + seed);
	col *= 0.90 + 0.22 * micro;

	// Industrial silver-copper collector busbars & fine conductive fingers
	vec2 fw_g = max(fwidth(grid), vec2(0.0004));
	float fade_g = 1.0 - smoothstep(0.24, 0.72, max(fw_g.x, fw_g.y));
	float finger = (1.0 - smoothstep(0.0, 0.048 + fw_g.x * 1.1, abs(abs(f.x - 0.5) - 0.26))) * fade_g;
	float cross_finger = (1.0 - smoothstep(0.0, 0.020, abs(fract(f.y * 4.0) - 0.5))) * 0.35 * fade_g;
	float bus = 1.0 - smoothstep(0.016, 0.032, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
	vec3 trace_col = mix(vec3(0.42, 0.46, 0.52), sheen_color, 0.35);
	float metal_trace = clamp(finger * 0.75 + cross_finger * 0.45 + bus * 0.85, 0.0, 1.0);
	col = mix(col, trace_col, metal_trace * 0.78);

	// Recessed black-anodized armor cell channels
	float gap = (1.0 - smoothstep(0.0, 0.042 + max(fw_g.x, fw_g.y) * 1.1,
		min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)))) * fade_g;
	col = mix(col, vec3(0.014, 0.016, 0.020), gap * 0.92);

	// Rain beads & runnels on tilted armored glass
	float bead = smoothstep(0.68, 0.93, r_noise2(uv * vec2(44.0, 68.0) + seed * 2.0));
	float runnel = smoothstep(0.56, 0.88, r_turb2(uv * vec2(24.0, 2.2) + seed, 2));
	float wet = clamp((bead * 0.65 + runnel * 0.55) * wetness, 0.0, 1.0);

	ALBEDO = max(col, vec3(0.0));
	ROUGHNESS = clamp(mix(mix(rough_base, 0.26, metal_trace * 0.5 + gap * 0.8), 0.038, wet), 0.03, 0.85);
	METALLIC = clamp(mix(0.55, 0.88, metal_trace) * (1.0 - gap * 0.65), 0.0, 0.92);
	SPECULAR = 0.88;
	AO = 1.0 - gap * 0.45;
	AO_LIGHT_AFFECT = 0.5;
	// Strictly zero emission — reflections come from real lights & sky!
	EMISSION = vec3(0.0);

	float h = -gap * 0.0045 + metal_trace * 0.0016 + bead * 0.0022 * wetness + (micro - 0.5) * 0.0006;
	NORMAL = r_bump(NORMAL, VERTEX, h, 1.15);
}
