// ============================================================================
//  truck_flame.gdshader — layered downward thruster plume.
//  One additive material draws a turbulent, flickering flame whose profile is
//  selected per mesh by `layer` (0 = outer halo, 0.5 = amber sheath, 1 = core).
//  UV.x wraps the funnel, UV.y runs nozzle (0) -> tail (1).
// ============================================================================
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 outer_col : source_color = vec3(1.0, 0.28, 0.025);
uniform vec3 mid_col : source_color = vec3(1.0, 0.62, 0.16);
uniform vec3 core_col : source_color = vec3(1.0, 0.94, 0.82);
uniform float energy = 2.4;
uniform float power : hint_range(0.0, 1.0) = 0.7;
uniform float layer : hint_range(0.0, 1.0) = 0.0;
uniform float speed = 12.0;
uniform float seed = 0.0;

float f_hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float f_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(f_hash21(i), f_hash21(i + vec2(1.0, 0.0)), u.x),
		mix(f_hash21(i + vec2(0.0, 1.0)), f_hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	// Animated silhouette: the plume edges ripple and boil instead of forming
	// a rigid cone. Zero at the nozzle, strongest at the tail.
	float t = TIME * speed;
	float wob = f_noise2(vec2(UV.x * 7.0 + seed * 5.0, UV.y * 4.0 - t * 0.8)) - 0.5;
	float wob2 = f_noise2(vec2(UV.x * 17.0 + 3.1, UV.y * 9.0 - t * 1.3)) - 0.5;
	float amt = UV.y * (0.16 + 0.06 * layer);
	VERTEX.x += wob * amt;
	VERTEX.z += wob2 * amt;
}

void fragment() {
	float across = clamp(1.0 - abs(UV.x - 0.5) * 2.0, 0.0, 1.0);
	float along = clamp(UV.y, 0.0, 1.0);
	float t = TIME * speed;
	float part = seed * 13.0;

	// Streaming turbulence: two detuned noise fields pulled tailward.
	float n1 = f_noise2(vec2(UV.x * 9.0 + part, along * 5.0 - t * 0.9));
	float n2 = f_noise2(vec2(UV.x * 21.0 + part * 1.7, along * 12.0 - t * 1.5));
	float turb = 0.52 + 0.72 * (n1 * 0.62 + n2 * 0.38);

	// Travelling shock diamonds + edge wobble.
	float shock = 0.5 + 0.5 * sin(along * 24.0 - t * 4.2 + part);
	float wobble = 1.0 + 0.075 * sin(along * 11.0 - t * 2.1 + part * 3.0);
	float rr = clamp(across * wobble, 0.0, 1.0);

	// Layer masks: outer halo wide/soft, core narrow/hot.
	float radial = pow(rr, mix(1.55, 4.4, layer));
	float axial = pow(1.0 - along, mix(1.05, 2.35, layer));
	float bands = 0.84 + 0.16 * sin(along * 34.0 - t * 6.0 + part * 2.0);
	float body = radial * axial * turb * bands * (0.78 + 0.22 * shock);
	// Torn, noisy silhouette instead of a clean cone edge.
	body *= smoothstep(0.02, 0.30, across + (n2 - 0.5) * 0.42);
	// Outer sheaths are translucent on the axis so the blue-white core reads.
	float hole = smoothstep(0.05, 0.62, 1.0 - rr);
	body *= mix(1.0, hole, 0.78 * (1.0 - layer));
	// Nozzle hot spot.
	body += smoothstep(0.32, 0.0, along) * pow(rr, 2.2) * 0.10;

	// Multi-frequency flicker; never fully extinguishes.
	float fl = 0.80 + 0.12 * sin(t * 1.7 + part * 41.0)
		+ 0.08 * sin(t * 2.9 + part * 13.0 + 1.7)
		+ 0.05 * sin(t * 0.83 + part * 29.0 + 4.2);

	vec3 col = mix(outer_col, mid_col, smoothstep(0.0, 0.55, layer));
	col = mix(col, core_col, smoothstep(0.55, 1.0, layer) * smoothstep(0.25, 0.9, across));
	float boost = 0.42 + power * 1.05;
	ALBEDO = col * body * energy * fl * boost;
	ALPHA = 1.0;
}
