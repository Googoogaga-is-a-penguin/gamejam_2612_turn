shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Soft additive light shaft.  Geometry is a cone (UV.y 0 at the lamp, 1 at the
// far end).  Used for the landing guide beams and the rotating beacon.

uniform vec3 u_tint : source_color = vec3(0.35, 0.85, 1.0);
uniform float u_strength : hint_range(0.0, 2.0) = 0.30;
uniform float u_noise = 1.0;

varying vec2 v_uv;
varying vec3 v_local;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	v_uv = UV;
	v_local = VERTEX;
}

void fragment() {
	float along = clamp(v_uv.y, 0.0, 1.0);
	float head = smoothstep(0.0, 0.12, along);
	float tail = pow(1.0 - along, 2.2);
	float dust = mix(1.0, 0.62 + 0.55 * vnoise(vec2(along * 12.0 - TIME * 0.6, v_uv.x * 7.0)), u_noise);
	float a = head * tail * dust * u_strength;
	ALBEDO = u_tint * 1.7;
	ALPHA = clamp(a, 0.0, 1.0);
}
