// Camera-facing soft glow billboard used for neon halos inside rain / fog.
// Cylindrical billboard around world up so the halo stays upright.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.35, 0.55);
uniform float strength = 1.0;
uniform float core = 0.22;
uniform float softness = 3.0;
uniform float flicker = 0.0;
uniform float seed = 0.0;

varying float v_flick;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	float sx = max(length(MODEL_MATRIX[0].xyz), 0.0001);
	float sy = max(length(MODEL_MATRIX[1].xyz), 0.0001);
	vec3 fwd = INV_VIEW_MATRIX[3].xyz - center;
	vec3 right = cross(vec3(0.0, 1.0, 0.0), normalize(fwd));
	float rl = length(right);
	right = rl < 0.0001 ? vec3(1.0, 0.0, 0.0) : right / rl;
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 wp = center + right * (VERTEX.x * sx) + up * (VERTEX.y * sy);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);

	float t = TIME * (1.3 + 2.0 * h11(seed)) + seed * 31.0;
	v_flick = 1.0 - flicker * 0.5 * (0.5 + 0.5 * sin(t) * sin(t * 2.7 + 1.2));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core_m = exp(-r * r * 26.0) * core;
	float halo = pow(max(1.0 - r, 0.0), softness);
	float m = clamp(core_m + halo, 0.0, 1.5);
	ALBEDO = tint * 0.25;
	EMISSION = tint * strength * m;
	ALPHA = clamp(m * 0.75, 0.0, 1.0) * v_flick;
}
