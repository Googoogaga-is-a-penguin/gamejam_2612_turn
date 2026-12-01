shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back;

// Steady lamp: headlights, tail lamps, marker lights, engine glow plugs.
// Values above 1.0 feed the bloom pass.

uniform vec3 tint : source_color = vec3(0.82, 0.90, 1.0);
uniform float strength : hint_range(0.0, 24.0) = 5.0;
uniform float flicker : hint_range(0.0, 1.0) = 0.0;
uniform float ring_pattern : hint_range(0.0, 1.0) = 0.0;
uniform float lens_dirt : hint_range(0.0, 1.0) = 0.25;

varying vec2 lens_uv;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	lens_uv = UV;
}

void fragment() {
	float t = TIME;
	float f = 1.0;
	if (flicker > 0.0) {
		f = mix(1.0, 0.72 + 0.5 * hash21(vec2(floor(t * 14.0), 3.0)), flicker);
	}
	float ring = 1.0;
	if (ring_pattern > 0.5) {
		float r = length(lens_uv - 0.5) * 2.0;
		ring = mix(0.42, 1.0, smoothstep(0.52, 0.94, r));
	}
	float dirt = smoothstep(0.55, 0.9, hash21(floor(lens_uv * 23.0))) * lens_dirt;
	ALBEDO = tint * strength * f * ring * (1.0 - dirt);
}
