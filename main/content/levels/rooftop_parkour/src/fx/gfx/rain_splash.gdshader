// Ground splash / ripple billboard (lies flat, PlaneMesh).
// Ring + crown spokes, lifetime alpha from the particle colour ramp.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.58, 0.70, 0.90);
uniform float alpha = 0.55;
uniform float brightness = 1.0;

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float ring = smoothstep(1.0, 0.80, r) * smoothstep(0.48, 0.74, r);
	float ring2 = smoothstep(0.62, 0.44, r) * smoothstep(0.16, 0.38, r) * 0.35;
	float core = smoothstep(0.20, 0.0, r) * 0.55;
	float ang = atan(p.y, p.x);
	float spokes = pow(abs(sin(ang * 5.0 + 0.6)), 7.0)
		* smoothstep(1.0, 0.62, r) * smoothstep(0.28, 0.55, r) * 0.45;

	float m = clamp(ring + ring2 + core + spokes, 0.0, 1.0);
	ALBEDO = tint * 0.4;
	EMISSION = tint * brightness * (ring * 1.15 + ring2 * 0.45 + core * 0.8 + spokes);
	ALPHA = m * alpha * COLOR.a;
}
