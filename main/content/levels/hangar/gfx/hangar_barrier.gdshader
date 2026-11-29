shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
// 船坞广场与逃生飞船之间的半透明波动能量屏障：
// 六边形力场网格纹理 + 波动涟漪 + 边缘高光 + 击破 Boss 后的溶解动画（dissolve 0..1）。

uniform vec3 base_color : source_color = vec3(0.16, 0.68, 1.0);
uniform vec3 rim_color : source_color = vec3(0.65, 0.92, 1.0);
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.42;

float hex_dist(vec2 p) {
	p = abs(p);
	return max(dot(p, normalize(vec2(1.0, 1.73205))), p.x);
}

float hex_grid(vec2 uv) {
	vec2 r = vec2(1.0, 1.73205);
	vec2 h = r * 0.5;
	vec2 a = mod(uv, r) - h;
	vec2 b = mod(uv - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	float d = 0.5 - hex_dist(gv);
	return smoothstep(0.02, 0.075, d);
}

void fragment() {
	vec2 uv = UV;
	// 波动涟漪
	float wave = sin(uv.y * 22.0 - TIME * 3.4 + sin(uv.x * 9.0 + TIME * 1.7) * 1.4) * 0.5 + 0.5;
	float scan = sin(uv.y * 64.0 - TIME * 7.5) * 0.5 + 0.5;

	// 六边形力场纹理
	vec2 huv = vec2(uv.x * 26.0, uv.y * 14.0) + vec2(0.0, sin(uv.x * 8.0 + TIME * 1.2) * 0.18);
	float cell = hex_grid(huv);
	float edge_line = 1.0 - cell;

	// 菲涅尔 + 边框亮带
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.2);
	float frame = smoothstep(0.08, 0.0, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));

	// 溶解遮罩
	float n = fract(sin(dot(floor(huv), vec2(127.1, 311.7))) * 43758.5453);
	float cut = n * 0.65 + (1.0 - uv.y) * 0.35;
	if (dissolve > 0.001 && cut < dissolve) {
		discard;
	}
	float burn = smoothstep(dissolve + 0.08, dissolve, cut) * step(0.01, dissolve);

	vec3 col = mix(base_color, rim_color, edge_line * 0.65 + wave * 0.25 + fres * 0.5 + frame);
	col += vec3(1.0, 0.85, 0.55) * burn * 3.5;

	float a = opacity * (0.32 + edge_line * 0.68 + wave * 0.28 + scan * 0.10 + fres * 0.55 + frame * 0.85);
	a *= (1.0 - dissolve * 0.65);

	ALBEDO = col * (1.25 + wave * 0.55);
	ALPHA = clamp(a + burn, 0.0, 0.92);
}
