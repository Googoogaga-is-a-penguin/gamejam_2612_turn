shader_type spatial;
// 舰体防空重型激光着色器（世界尺度沿束高频纹理，支持无限长激光束不拉伸）：
// 内外三层叠加、螺旋能量丝、高频能量环与边缘菲涅尔亮度调制。

render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.16, 0.06, 1.0);
uniform float strength = 1.0;
uniform float detail = 1.0;

varying float v_along;

void vertex() {
	// 沿激光束长度方向的局部坐标（世界单位），确保任意超长光束都保持锐利高频细节
	v_along = VERTEX.y;
}

void fragment() {
	float wall = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float y = v_along * 0.14;
	float flow = 0.78 + 0.22 * sin(y * 8.0 - TIME * 34.0 + UV.x * 6.283);
	float spiral = pow(0.5 + 0.5 * sin(UV.x * 18.85 + y * 5.2 - TIME * 26.0), 6.0);
	float filaments = pow(0.5 + 0.5 * sin(UV.x * 37.70 - y * 3.1 + TIME * 20.0), 8.0);
	float ribs = pow(0.5 + 0.5 * sin(y * 16.0 - TIME * 48.0), 10.0);
	float brightness = mix(1.18, 0.46 + 0.74 * spiral + 0.42 * filaments + 0.26 * ribs, detail) * flow;
	vec3 hot_strand = mix(color.rgb, vec3(1.0, 0.82, 0.48), detail * spiral * 0.62);
	ALBEDO = hot_strand * 2.15 * brightness;
	ALPHA = clamp(strength * (0.24 + 0.76 * wall) * brightness, 0.0, 1.0);
}
