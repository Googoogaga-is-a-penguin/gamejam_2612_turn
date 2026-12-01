// ============================================================================
//  route_puddle.gdshader — thin rain-water film on roofs and the parking deck.
//  Transparent, high specular, animated rain rings and a faint sky/neon sheen.
// ============================================================================
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 water_color : source_color = vec3(0.014, 0.020, 0.028);
uniform vec3 sky_sheen : source_color = vec3(0.09, 0.15, 0.24);
uniform float alpha_base : hint_range(0.0, 1.0) = 0.55;
uniform float ripple_strength : hint_range(0.0, 2.0) = 1.0;
uniform float seed = 0.0;

varying vec3 v_wp;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_wp.xz;
	float t = TIME;
	// Concentric rain rings at a few random centres plus wind-driven ripples.
	vec2 c1 = floor(p * 0.6 + seed) / 0.6;
	float r1 = length(p - c1);
	float ring1 = sin(r1 * 26.0 - t * 5.0) * exp(-r1 * 0.8);
	vec2 c2 = floor(p * 0.9 + 7.3 + seed) / 0.9;
	float ring2 = sin(length(p - c2) * 41.0 - t * 7.0) * exp(-length(p - c2) * 1.4);
	float wind = r_noise2(p * 3.2 + vec2(t * 0.35, t * 0.12));
	vec3 n = normalize(vec3(
		(ring1 * 0.10 + ring2 * 0.07 + (wind - 0.5) * 0.035) * ripple_strength,
		1.0,
		(ring2 * 0.08 + (wind - 0.5) * 0.03) * ripple_strength));
	float fres = pow(1.0 - clamp(dot(n, normalize(CAMERA_POSITION_WORLD - v_wp)), 0.0, 1.0), 3.0);

	ALBEDO = water_color;
	ALPHA = clamp(alpha_base + fres * 0.30, 0.18, 0.9);
	ROUGHNESS = 0.045 + 0.05 * abs(ring1);
	METALLIC = 0.55;
	SPECULAR = 0.9;
	EMISSION = sky_sheen * (0.10 + fres * 0.55);
	NORMAL = r_bump(NORMAL, VERTEX, (ring1 + ring2) * 0.0018, 1.0);
}
