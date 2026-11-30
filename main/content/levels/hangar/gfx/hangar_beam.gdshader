shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
// 固定逃生飞船的牵引能量束着色器（沿 V 方向流动脉冲）。

uniform vec3 beam_color : source_color = vec3(0.22, 0.74, 1.0);
uniform float intensity = 1.6;
uniform float speed = 4.2;

void fragment() {
	float pulse = 0.72 + 0.28 * sin(UV.y * 28.0 - TIME * speed);
	float core = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.4);
	float ends = smoothstep(0.0, 0.08, UV.y) * smoothstep(1.0, 0.92, UV.y);
	ALBEDO = beam_color * intensity * pulse * (0.45 + 1.2 * core) * ends;
	ALPHA = clamp((0.35 + 0.65 * core) * ends, 0.0, 1.0);
}
