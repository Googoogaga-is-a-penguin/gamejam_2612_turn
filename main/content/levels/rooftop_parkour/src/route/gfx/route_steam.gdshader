// ============================================================================
//  route_steam.gdshader — Soft rising geothermal / furnace steam plume for
//  crossed static quads in route_kit.gd (zero collision, zero shadow).
// ============================================================================
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 steam_color : source_color = vec3(0.86, 0.62, 0.42);
uniform float opacity : hint_range(0.01, 0.6) = 0.20;
uniform float speed : hint_range(0.1, 3.0) = 0.95;
uniform float seed = 0.0;

varying vec2 v_uv;
varying vec4 v_col;
varying vec3 v_wn;
varying vec3 v_wp;

void vertex() {
	v_uv = UV;
	v_col = COLOR;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = v_uv;
	float rise = TIME * speed * 0.36 + seed + v_col.a * 5.0;
	// UV.y = 0 at base nozzle, 1 at top dissipation
	float spread = mix(0.22, 0.48, p.y);
	float x_fade = 1.0 - smoothstep(spread * 0.25, spread, abs(p.x - 0.5));
	float y_fade = smoothstep(0.0, 0.16, p.y) * (1.0 - smoothstep(0.45, 1.0, p.y));

	float n1 = r_noise2_raw(vec2(p.x * 3.4 + sin(p.y * 3.0 - rise) * 0.25, p.y * 2.8 - rise));
	float n2 = r_noise2_raw(vec2(p.x * 6.8 - rise * 0.35, p.y * 5.6 - rise * 1.45));
	float plume = n1 * 0.64 + n2 * 0.36;

	// Fade out edge-on crossed quad so no plane seam is visible
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_wp);
	float angle_fade = smoothstep(0.06, 0.32, abs(dot(normalize(v_wn), view_dir)));

	float a = smoothstep(0.28, 0.78, plume) * x_fade * y_fade * angle_fade * opacity;
	// Warm furnace glow near the vent throat transitioning to cool steel-grey steam higher up
	vec3 base_tint = steam_color * v_col.rgb;
	vec3 top_tint = mix(base_tint, vec3(0.55, 0.62, 0.74), smoothstep(0.15, 0.85, p.y) * 0.65);

	ALBEDO = top_tint * (0.72 + 0.48 * plume);
	ALPHA = clamp(a, 0.0, 0.65);
}
