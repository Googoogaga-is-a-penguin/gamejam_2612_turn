shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, ambient_light_disabled;

// Two-layer thruster plume. The cone mesh is authored along local +Z; vertex()
// scales that axis to match engine power, so all four ring jets can share one
// mesh and still throttle together. Erosion noise gives a ragged, flickering
// plume instead of a clean translucent cone.

uniform vec3 col_core : source_color = vec3(1.0, 0.62, 0.22);
uniform vec3 col_tip : source_color = vec3(0.85, 0.12, 0.03);
uniform float power : hint_range(0.0, 1.0) = 0.8;
uniform float flow_len : hint_range(0.02, 1.5) = 1.0;
uniform float intensity : hint_range(0.0, 16.0) = 3.2;
uniform float seed = 0.0;
uniform float speed : hint_range(0.0, 40.0) = 9.0;
uniform float erosion : hint_range(0.0, 1.0) = 0.42;
uniform float alpha_gain : hint_range(0.0, 2.0) = 0.9;

varying vec3 lpos;
varying vec2 plume_uv;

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

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.13 + vec2(8.2, 3.4);
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	VERTEX.z *= flow_len;
	lpos = VERTEX;
	plume_uv = UV;
}

void fragment() {
	float t = clamp(plume_uv.y, 0.0, 1.0);
	float ang = atan(lpos.y, lpos.x);
	float n1 = fbm(vec2(ang * 1.4 + seed, lpos.z * 2.1 - TIME * speed));
	float n2 = fbm(vec2(ang * 2.9 - seed, lpos.z * 5.4 - TIME * speed * 1.8));
	float turb = mix(n1, n2, 0.38);

	float axial = smoothstep(1.0, 0.72, t) * smoothstep(0.0, 0.05, t);
	float body = clamp((0.52 + turb * 0.95) - t * erosion, 0.0, 1.0);
	// Ragged wisps: cut the smooth cone silhouette with the turbulence field.
	body *= mix(0.55, 1.0, smoothstep(0.30, 0.62, turb + 0.18 * sin(ang * 7.0 + TIME * 2.0)));
	float heat = clamp(1.0 - t * 0.9, 0.0, 1.0);
	vec3 col = mix(col_tip, col_core, pow(heat, 1.7));
	col += vec3(1.0) * pow(heat, 6.0) * 0.35;

	ALBEDO = col * intensity * (0.55 + 0.85 * turb) * (0.25 + 0.75 * power);
	ALPHA = clamp(axial * body * alpha_gain * (0.35 + 0.65 * power), 0.0, 1.0);
}
