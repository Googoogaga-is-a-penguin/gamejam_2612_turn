// Dark riverbed backdrop below the mirrored light columns. Only seen through the
// transparent water; blocks the sky so the water stays deep/dark.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

varying vec3 wpos;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = h12(floor(wpos.xz * 0.15));
	float g = 0.0035 + n * 0.0025;
	ALBEDO = vec3(g * 0.7, g * 1.0, g * 1.5);
}
