shader_type spatial;
// Emissive lens material for head / tail / marker / console lamps.
// LED segments are keyed off the mesh UVs; the output is HDR so bloom catches it.

render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.85, 0.62);
uniform vec3 core_tint : source_color = vec3(1.0, 0.97, 0.90);
uniform float energy = 3.2;
uniform float segments = 14.0;
uniform float stripe_mix : hint_range(0.0, 1.0) = 0.6;
uniform float hot_spot : hint_range(0.0, 2.0) = 0.7;
uniform float pulse : hint_range(0.0, 2.0) = 1.0;
uniform float lens_vignette : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float radial = clamp(1.0 - length(q), 0.0, 1.0);

	// LED bands along U, crisp but anti-aliased by the derivative
	float band = sin(UV.x * segments * PI * 2.0) * 0.5 + 0.5;
	band = smoothstep(0.25, 0.72, band);
	float led = mix(1.0, band, stripe_mix);

	// hot core + soft vignette
	float core = smoothstep(0.15, 0.95, radial) * hot_spot + 0.65;
	float vig = mix(1.0, smoothstep(0.0, 0.62, radial), lens_vignette);

	vec3 col = mix(tint, core_tint, clamp(core * 0.45, 0.0, 1.0));
	ALBEDO = col * energy * led * core * vig * pulse;
}
