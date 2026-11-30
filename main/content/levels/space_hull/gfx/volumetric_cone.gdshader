shader_type spatial;
// 舰体强光探照灯体积光锥着色器：边缘菲涅尔柔化 + 纵向距离衰减，消除生硬白色几何感。

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 beam_color : source_color = vec3(0.76, 0.88, 1.0);
uniform float opacity = 0.16;

void fragment() {
	// CylinderMesh UV.y: 0 = 远端大口, 1 = 灯头小口
	float axial = clamp(UV.y, 0.0, 1.0);
	float dist_fade = pow(axial, 1.85);
	float edge_fade = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.9);
	float a = dist_fade * edge_fade * opacity;
	ALBEDO = beam_color * a * 2.2;
	ALPHA = clamp(a, 0.0, 1.0);
}
