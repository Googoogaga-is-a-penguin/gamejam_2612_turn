// Rain streak billboard for GPUParticles3D.
// The process material aligns each particle's +Y to its velocity; here we keep
// that axis (the streak direction, including wind tilt) and rotate the quad
// around it so it always faces the camera. This avoids the classic "rain quads
// vanish when you turn" bug of non-billboarded particle meshes.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.62, 0.72, 0.94);
uniform float alpha = 0.34;
uniform float brightness = 1.0;
uniform float near_fade = 1.0;
uniform float near_begin = 0.7;
uniform float near_end = 3.4;

varying float v_rnd;
varying float v_near;
varying float v_len;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 up_axis = MODEL_MATRIX[1].xyz;
	float sy = max(length(up_axis), 0.0001);
	up_axis /= sy;
	float sx = max(length(MODEL_MATRIX[0].xyz), 0.0001);
	vec3 fallback_right = MODEL_MATRIX[0].xyz / sx;

	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - center;
	float dist = length(to_cam);
	vec3 fwd = to_cam / max(dist, 0.0001);
	vec3 right = cross(up_axis, fwd);
	float rl = length(right);
	if (rl < 0.0001) {
		right = fallback_right;
	} else {
		right /= rl;
	}

	vec3 wp = center + right * (VERTEX.x * sx) + up_axis * (VERTEX.y * sy);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);

	v_rnd = h11(center.x * 0.371 + center.z * 0.713 + center.y * 0.137);
	v_near = mix(1.0, smoothstep(near_begin, near_end, dist), near_fade);
	v_len = sy;
}

void fragment() {
	vec2 uv = UV;
	float x = abs(uv.x - 0.5) * 2.0;
	float body = smoothstep(1.0, 0.12, x);
	float head = smoothstep(0.45, 1.0, uv.y);
	float tail = smoothstep(0.0, 0.38, uv.y);
	float m = body * mix(0.30, 1.0, head) * mix(0.45, 1.0, tail);

	vec3 c = tint * (0.55 + 0.55 * v_rnd);
	ALBEDO = c * 0.55;
	EMISSION = c * brightness * (0.25 + 0.95 * head);
	ALPHA = m * alpha * COLOR.a * (0.55 + 0.55 * v_rnd) * v_near;
}
