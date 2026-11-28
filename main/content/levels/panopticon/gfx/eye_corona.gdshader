shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float instability = 0.0;

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + 1.0), f.x), f.y);
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec2 ray = p / max(r, 0.01);
	float t = TIME * (0.22 + instability * 0.28);
	float curl = noise2(ray * 11.0 + t * 0.38);
	float plume = noise2(ray * 46.0 + (r - t * 0.27) * 18.0 + curl * 3.0);
	float fleck = noise2(p * 402.0 + ray * t * 6.0);
	float radius = 0.655 + (curl - 0.5) * 0.016;
	float tail = max(0.0, r - radius);
	float core = exp(-tail * 15.0) * smoothstep(radius - 0.057, radius + 0.015, r);
	float sparks = pow(plume, 2.0) * pow(fleck, 1.5) * exp(-tail * 9.0);
	float outer = 1.0 - smoothstep(0.86, 0.985, r);
	ALBEDO = mix(vec3(2.75, 1.17, 0.18), vec3(2.9, 0.62, 0.075), instability * 0.72);
	ALPHA = outer * (core * (0.09 + 0.17 * plume) + sparks * 0.32 * smoothstep(radius - 0.025, radius + 0.042, r));
}
