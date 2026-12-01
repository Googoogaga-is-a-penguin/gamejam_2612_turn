shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Continuous triangular thruster curtain. UV.x wraps around the nozzle ring,
// UV.y runs from the throat (0) to the plume tip (1). Three additive shells
// (core / plume / halo) share this shader with different uniforms.

uniform vec3 core_color : source_color = vec3(0.92, 0.99, 1.0);
uniform vec3 mid_color : source_color = vec3(0.42, 0.82, 1.0);
uniform vec3 tip_color : source_color = vec3(0.10, 0.36, 1.0);
uniform float intensity = 0.08;
uniform float speed = 7.0;
uniform float engine = 0.7;
uniform float alpha_scale = 1.0;
uniform float layer = 0.0;
uniform float turbulence = 0.65;
uniform float flicker = 1.0;
uniform float pulse = 0.08;
uniform float debug_noise = 0.0;

varying vec3 v_obj;

float h2(vec2 p) {
	p = fract(p * vec2(127.31, 311.7));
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
	float y = clamp(UV.y, 0.0, 1.0);
	float a = UV.x * 6.28318;
	// Turbulent wobble grows toward the plume tip; keeps the ring from looking
	// like a static extrusion.
	float wob = (sin(a * 11.0 + TIME * 2.3 + y * 7.0) * 0.011
		+ sin(a * 23.0 - TIME * 3.7 + y * 13.0) * 0.005) * smoothstep(0.0, 1.0, y);
	vec2 dir = normalize(VERTEX.xz + vec2(0.0001, 0.0001));
	VERTEX.xz += dir * wob;
	VERTEX.y += sin(a * 17.0 + TIME * 6.0) * 0.004 * y;
}

void fragment() {
	float y = clamp(UV.y, 0.0, 1.0);
	float a = UV.x * 6.28318;
	// Seamless-around-the-ring noise, driven by the actual object position so
	// it never depends on the UV layout of the swept band.
	vec2 c = normalize(v_obj.xz + vec2(0.0001, 0.0001));
	float nA = n2(c * 11.0 + vec2(0.0, v_obj.y * 5.0 + TIME * speed * 0.22));
	float nB = n2(c * 27.0 + vec2(3.1, v_obj.y * 12.0 - TIME * speed * 0.62));
	float nC = n2(c * 53.0 + vec2(-2.0, v_obj.y * 22.0 + TIME * speed * 1.35));
	float turb = nA * 0.55 + nB * 0.30 + nC * 0.15;
	turb = smoothstep(0.16, 0.84, turb);
	turb = mix(0.55, turb, turbulence);

	float flick = 1.0 + pulse * sin(TIME * 18.0 + a * 23.0) + 0.05 * sin(TIME * 41.0 + y * 9.0);
	float body = pow(max(1.0 - y, 0.0), 1.55);
	float hot = pow(max(1.0 - y, 0.0), 3.0);
	float alpha = body * (0.18 + 0.82 * turb) * alpha_scale * flick * (0.25 + 0.75 * engine);

	vec3 col = mix(tip_color, mid_color, smoothstep(0.05, 0.65, body));
	col = mix(col, core_color, hot * 0.55);
	// Halo shell is bluer and softer.
	if (layer > 1.5) {
		col = mix(tip_color * 0.6, mid_color, body * 0.5);
		alpha *= 0.45;
	}

	if (debug_noise > 0.5) {
		ALBEDO = vec3(nA, nB, nC) * 0.35;
	} else {
		ALBEDO = col * intensity * alpha * (0.55 + 0.65 * engine);
	}
	ALPHA = 1.0;
}
