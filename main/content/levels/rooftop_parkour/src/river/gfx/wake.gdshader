// Boat wake: animated foam on a local ribbon. Vertex alpha carries the fade.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 foam_col : source_color = vec3(0.62, 0.72, 0.74);
uniform float wake_energy = 1.15;

varying vec3 wpos;
varying vec4 vcol;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1, 0)), u.x),
		mix(h12(i + vec2(0, 1)), h12(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcol = COLOR;
}

void fragment() {
	vec2 p = wpos.xz;
	float n = vnoise(p * 3.1 + vec2(TIME * 1.6, TIME * 0.8));
	float n2 = vnoise(p * 8.5 - vec2(TIME * 2.2, 0.0));
	float foam = smoothstep(0.28, 0.72, n * 0.65 + n2 * 0.45);
	float a = vcol.a * foam * wake_energy;
	// close-up camera: hide the big flat wake sheet so boat close-ups stay clean
	float cam_d = length(wpos - INV_VIEW_MATRIX[3].xyz) * 0.547;
	a *= smoothstep(5.0, 22.0, cam_d);
	ALBEDO = foam_col * (0.8 + 0.5 * n);
	ALPHA = clamp(a, 0.0, 0.85);
	EMISSION = foam_col * a * 0.35;
}
