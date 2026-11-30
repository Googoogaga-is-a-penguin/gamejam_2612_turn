shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;
// 装甲观察窗 / 座舱玻璃着色器：菲涅尔反射 + 蓝青薄膜微干涉 + 微微内反射。

uniform vec3 tint_color : source_color = vec3(0.18, 0.42, 0.58);
uniform vec3 rim_color : source_color = vec3(0.55, 0.82, 0.96);
uniform float base_alpha : hint_range(0.05, 0.95) = 0.26;
uniform float rim_power : hint_range(1.0, 6.0) = 2.8;

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, rim_power);
	vec3 col = mix(tint_color, rim_color, fres * 0.78);
	ALBEDO = col;
	METALLIC = 0.35;
	ROUGHNESS = mix(0.06, 0.14, ndv);
	SPECULAR = 0.85;
	EMISSION = rim_color * fres * 0.28;
	ALPHA = clamp(base_alpha + fres * 0.58, 0.08, 0.92);
}
