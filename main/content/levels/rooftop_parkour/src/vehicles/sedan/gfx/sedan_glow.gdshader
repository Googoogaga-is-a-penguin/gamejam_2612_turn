shader_type spatial;
// Soft additive glow: under-body hover wash, nozzle throats, stage neon bars.

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(0.25, 0.72, 0.95);
uniform float strength = 2.2;
uniform float radial_power : hint_range(0.2, 8.0) = 2.4;
uniform float noise_scale = 7.0;
uniform float flow_speed = 0.45;
uniform float seed = 0.0;
uniform float edge_softness : hint_range(0.0, 1.0) = 0.5;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + 1.0), f.x), f.y);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float mask = pow(clamp(1.0 - r, 0.0, 1.0), radial_power);
	float rim = smoothstep(0.0, 0.16 + edge_softness * 0.2, mask);
	float n = vnoise(UV * noise_scale + vec2(seed * 3.1, TIME * flow_speed));
	float n2 = vnoise(UV * (noise_scale * 2.3) - vec2(TIME * flow_speed * 1.7, seed));
	float flick = 0.62 + 0.28 * n + 0.14 * n2;
	ALBEDO = color * strength * mask * rim * flick;
	ALPHA = clamp(mask * rim, 0.0, 1.0);
}
