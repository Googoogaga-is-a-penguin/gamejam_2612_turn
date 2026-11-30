shader_type spatial;
// 写实航天推进器橙红尾焰着色器：叠加混合、无深度写入、边缘菲涅尔柔化、轴向白热→橙红→透明渐隐 + 湍流脉动。

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 core_color : source_color = vec3(1.0, 0.88, 0.45);
uniform vec3 outer_color : source_color = vec3(1.0, 0.30, 0.04);
uniform float intensity = 2.8;
uniform float speed = 14.0;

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

void fragment() {
	// CylinderMesh UV.y: 0 = 顶部(尖端), 1 = 底部(喷口根部)
	float axial = clamp(UV.y, 0.0, 1.0);
	// 边缘菲涅尔衰减（让圆柱/圆锥轮廓柔和不生硬）
	float fres = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 0.95);
	// 沿喷射方向高速流动的湍流噪声
	float n1 = noise2(vec2(UV.x * 10.0, axial * 6.0 + TIME * speed));
	float n2 = noise2(vec2(UV.x * 22.0 + 3.1, axial * 14.0 + TIME * speed * 1.4));
	float turb = 0.72 + 0.38 * (n1 * 0.65 + n2 * 0.35);

	// 尖端平滑消散 + 喷口根部微收口
	float tip_fade = smoothstep(0.0, 0.65, axial);
	float root_fade = smoothstep(1.0, 0.90, axial);
	float alpha = tip_fade * (0.25 + 0.75 * root_fade) * fres * turb;

	vec3 col = mix(outer_color, core_color, pow(axial, 1.8) * fres);
	ALBEDO = col * intensity * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
