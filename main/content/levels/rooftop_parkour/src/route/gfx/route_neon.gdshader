// ============================================================================
//  route_neon.gdshader — emissive neon bars, light strips, beacons and lamp
//  panels.  COLOR.rgb = tint, COLOR.a = intensity scale.
//  pattern: 0 solid tube, 1 soft lamp panel, 2 glyph bars / scanline sign.
//  Shaded emission (not unshaded) keeps the HDR range in check and lets fog
//  and bloom do the glow instead of a flat white albedo.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform float energy = 1.35;
uniform float flicker : hint_range(0.0, 1.0) = 0.12;
uniform int pattern = 0;
uniform float seed = 0.0;
uniform float scan_speed = 1.4;

varying vec3 v_wp;
varying vec2 v_uv;
varying vec4 v_col;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_uv = UV;
	v_col = COLOR;
}

void fragment() {
	vec3 tint = v_col.rgb;
	float intensity = 0.55 + v_col.a * 1.45;
	vec3 col = tint;

	if (pattern == 1) {
		// Diffused lamp panel: hot centre, cool edge, subtle mains hum.
		vec2 c = v_uv - 0.5;
		float d = length(c * vec2(1.0, 1.6));
		col *= mix(1.0, 0.22, smoothstep(0.10, 0.62, d));
		col *= 0.82 + 0.18 * r_noise2(v_uv * vec2(5.0, 2.0) + seed);
		col *= 0.94 + 0.06 * sin(TIME * 31.0 + seed * 9.0);
	} else if (pattern == 2) {
		// Sign face: horizontal glyph strokes, scanline, dead segments.
		float row = floor(v_uv.y * 9.0);
		float on = step(0.30, r_hash11(row + floor(v_uv.x * 3.0) + seed));
		float scan = 0.72 + 0.28 * smoothstep(0.0, 1.0, fract(v_uv.y * 1.5 - TIME * scan_speed * 0.15));
		float line = smoothstep(0.42, 0.55, abs(fract(v_uv.y * 9.0) - 0.5));
		col *= (0.55 + 0.45 * on) * scan * (1.0 - line * 0.35);
	} else {
		col *= 0.86 + 0.14 * r_noise2(v_uv * 9.0 + seed);
	}

	// A neon tube is steady with a faint mains flicker; occasional dropouts
	// never fully extinguish.  The albedo stays dark so bloom is not doubled.
	float pulse = 1.0 - flicker * (0.5 + 0.5 * sin(TIME * 17.0 + seed * 7.0));
	float drop = 1.0 - step(0.988, r_hash11(floor(TIME * 9.0) + seed * 3.0)) * 0.45;
	ALBEDO = col * 0.035;
	ROUGHNESS = 0.32;
	METALLIC = 0.0;
	EMISSION = col * energy * intensity * pulse * drop;
}
