shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
// 逃生飞行器等离子推进器尾焰着色器：可由 throttle(0..1) 实时驱动待机蓝焰 → 紧急点火暴燃。

uniform vec3 core_color : source_color = vec3(0.85, 0.95, 1.0);
uniform vec3 outer_color : source_color = vec3(0.18, 0.62, 1.0);
uniform float throttle : hint_range(0.0, 2.0) = 0.45;
uniform float pulse_speed = 18.0;

void fragment() {
	float v = UV.y;
	float shock = 0.75 + 0.25 * sin(v * 26.0 - TIME * pulse_speed);
	float axial = smoothstep(0.0, 0.12, v) * (1.0 - smoothstep(0.28, 1.0, v));
	float rim = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.3);
	float intensity = axial * rim * shock * (0.6 + 1.8 * throttle);
	vec3 col = mix(outer_color, core_color, smoothstep(0.35, 0.95, rim * (1.0 - v * 0.6)));
	ALBEDO = col * intensity * 2.2;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
