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
uniform int pattern = 0;
uniform float seed = 0.0;
uniform float scan_speed = 1.4;

varying vec2 v_uv;
varying vec4 v_col;

void vertex() {
	v_uv = UV;
	v_col = COLOR;
}

void fragment() {
	vec3 tint = v_col.rgb;
	float intensity = 0.55 + v_col.a * 1.45;
	float detail = 1.0 - smoothstep(0.065, 0.30, length(fwidth(v_uv)));
	vec3 col = tint;

	if (pattern == 1) {
		// A fixed diffuser with a bright centre and a softer edge.
		vec2 c = v_uv - 0.5;
		float d = length(c * vec2(1.0, 1.6));
		float panel = mix(1.0, 0.22, smoothstep(0.10, 0.62, d));
		col *= mix(0.57, panel * (0.82 + 0.18 * r_noise2(v_uv * vec2(5.0, 2.0) + seed)), detail);
	} else if (pattern == 2) {
		// A soft diagnostic scan stays readable as the sign recedes.
		float row = floor(v_uv.y * 9.0);
		float on = step(0.30, r_hash11(row + floor(v_uv.x * 3.0) + seed));
		float scan = 0.90 + 0.10 * sin(v_uv.y * 9.42478 - TIME * scan_speed);
		float line = smoothstep(0.42, 0.55, abs(fract(v_uv.y * 9.0) - 0.5));
		col *= mix(0.75, (0.55 + 0.45 * on) * scan * (1.0 - line * 0.35), detail);
	} else {
		col *= mix(0.93, 0.86 + 0.14 * r_noise2(v_uv * 9.0 + seed), detail);
	}
	ALBEDO = col * 0.035;
	ROUGHNESS = 0.32;
	METALLIC = 0.0;
	EMISSION = col * energy * intensity;
}
