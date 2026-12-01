shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, ambient_light_disabled;

// Ring-thruster plasma and nozzle glow: rotating energy bands with a slow
// flicker. Used for the torus inserts and the tail nozzle throat.

uniform vec3 core_col : source_color = vec3(0.62, 0.84, 1.0);
uniform vec3 edge_col : source_color = vec3(0.10, 0.30, 1.0);
uniform float intensity : hint_range(0.0, 16.0) = 3.0;
uniform float power : hint_range(0.0, 1.0) = 0.8;
uniform float speed : hint_range(0.0, 20.0) = 3.5;
uniform float seed = 0.0;
uniform float bands : hint_range(1.0, 16.0) = 5.0;

varying vec2 ring_uv;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	ring_uv = UV;
}

void fragment() {
	float flow = vnoise(vec2(ring_uv.x * bands - TIME * speed, ring_uv.y * 2.0 + seed));
	float bands2 = 0.5 + 0.5 * sin(ring_uv.x * TAU * bands + TIME * speed * 2.0 + seed * 6.0);
	vec3 col = mix(edge_col, core_col, clamp(flow * 0.7 + bands2 * 0.5, 0.0, 1.0));
	ALBEDO = col * intensity * (0.30 + 0.70 * power) * (0.55 + 0.75 * flow);
}
