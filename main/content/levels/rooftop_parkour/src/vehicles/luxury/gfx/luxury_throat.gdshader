shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Plasma inside the annular nozzle duct: a continuous band with fast rolling
// noise, visible from below and through the flame curtain.

uniform vec3 glow_color : source_color = vec3(0.55, 0.90, 1.0);
uniform vec3 hot_color : source_color = vec3(0.95, 1.0, 1.0);
uniform float intensity = 3.2;
uniform float engine = 0.7;
uniform float speed = 4.0;
uniform float segment_glow = 0.35;

varying vec3 v_obj;

float h2(vec2 p) {
	p = fract(p * vec2(157.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float n2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x),
		mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	float a = UV.x * 6.28318;
	float v = clamp(UV.y, 0.0, 1.0);
	vec2 c = vec2(cos(a), sin(a));
	float n = n2(c * 6.0 + vec2(0.0, TIME * speed * 0.25));
	float n2v = n2(c * 14.0 + vec2(2.3, -TIME * speed * 0.6));
	float flows = 0.55 + 0.45 * n + 0.25 * n2v;
	// Rib shadows across the duct give the ring a mechanical read.
	float ribs = 0.78 + 0.22 * sin(UV.x * 6.28318 * 130.0);
	float edge = smoothstep(0.0, 0.22, v) * smoothstep(1.0, 0.7, v);
	vec3 col = mix(glow_color, hot_color, 0.20 + 0.35 * flows);
	float a_out = (0.45 + 0.55 * flows) * ribs * edge * (0.35 + 0.65 * engine);
	ALBEDO = col * intensity * a_out;
	ALPHA = 1.0;
}
