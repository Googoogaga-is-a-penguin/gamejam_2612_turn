shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

// Camera-following screen wash for flying inside the cloud deck.  This is a
// 3D quad placed just in front of the active camera, NOT volumetric fog and NOT
// a CanvasLayer (capture tools hide CanvasLayers, the world-space quad survives).
// The script scales it to the camera FOV every frame.

uniform float u_immersion : hint_range(0.0, 1.0) = 0.0;
uniform vec3 u_tint : source_color = vec3(0.38, 0.44, 0.52);
uniform vec3 u_warm : source_color = vec3(0.42, 0.40, 0.38);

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

void fragment() {
	vec2 uv = UV;
	vec2 p = uv * vec2(3.0, 2.2);
	vec2 drift = vec2(TIME * 0.010, TIME * 0.004);
	float n = vnoise(p + drift) * 0.55 + vnoise(p * 2.3 - drift * 1.7) * 0.28
		+ vnoise(p * 5.1 + drift * 2.2) * 0.17;
	float band = smoothstep(0.25, 0.8, n);
	vec2 c = uv - 0.5;
	float edge = smoothstep(0.2, 0.8, length(c) * 1.35);
	float a = u_immersion * (0.42 + 0.38 * band + 0.18 * edge);
	vec3 col = mix(u_tint, u_warm, 0.18 * (1.0 - uv.y));
	ALBEDO = col * (0.92 + 0.16 * n);
	ALPHA = clamp(a, 0.0, 0.90);
}
