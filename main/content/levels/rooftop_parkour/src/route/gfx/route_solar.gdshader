// ============================================================================
//  route_solar.gdshader — photovoltaic panel glass.  Per-panel UV carries a
//  cell grid, silver busbars, anti-reflective blue coating, rain beads and
//  a dark anodised frame.  Designed for tilted quads on the parking deck.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 cell_color : source_color = vec3(0.040, 0.090, 0.190);
uniform vec3 sheen_color : source_color = vec3(0.105, 0.185, 0.320);
uniform float cells_x = 6.0;
uniform float cells_y = 10.0;
uniform float rough_base = 0.10;
uniform float wetness = 0.8;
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

	// Cell body: slight per-cell tint variation, blue anti-reflective coating.
	vec3 col = cell_color * (0.78 + 0.34 * rnd);
	float micro = r_noise2(uv * 90.0 + seed);
	col += sheen_color * 0.08 * micro;

	// Busbars: thin silver fingers every cell, wider collector bars.
	vec2 fw_g = max(fwidth(grid), vec2(0.0004));
	float fade_g = 1.0 - smoothstep(0.25, 0.75, max(fw_g.x, fw_g.y));
	float finger = (1.0 - smoothstep(0.0, 0.055 + fw_g.x * 1.2, abs(f.x - 0.5) - 0.38)) * fade_g;
	float bus = 1.0 - smoothstep(0.010, 0.024, min(uv.x, 1.0 - uv.x));
	col = mix(col, vec3(0.20, 0.24, 0.29), finger * 0.45 + bus * 0.6);

	// Cell gaps: dark anodised valleys.
	float gap = (1.0 - smoothstep(0.0, 0.035 + max(fw_g.x, fw_g.y) * 1.2, min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)))) * fade_g;
	col = mix(col, vec3(0.010, 0.012, 0.016), gap * 0.9);

	// Rain beads / run-off on the glass.
	float bead = smoothstep(0.66, 0.92, r_noise2(uv * vec2(46.0, 70.0) + seed * 2.0));
	float wet = clamp((bead * 0.7 + 0.3 * r_turb2(uv * vec2(30.0, 2.0) + seed, 2)) * wetness, 0.0, 1.0);
	col = mix(col, col * 0.62, wet * 0.5);

	ALBEDO = max(col, vec3(0.0));
	ROUGHNESS = clamp(mix(rough_base, 0.04, wet), 0.02, 0.8);
	METALLIC = 0.55;
	SPECULAR = 0.8;
	EMISSION = sheen_color * 0.22 * (1.0 - wet);

	float h = -gap * 0.0012 - finger * 0.0004 + (r_noise2(uv * 120.0) - 0.5) * 0.0004;
	NORMAL = r_bump(NORMAL, VERTEX, h, 0.9);
}
