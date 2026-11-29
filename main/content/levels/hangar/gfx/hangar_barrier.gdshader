shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
// 船坞广场与逃生飞船之间的「若隐若现」半透明波动能量屏障：
// 极高透光度让后方 145m 巨型逃生飞船清晰可见，仅在六边形细丝、波动涟漪与边缘处泛起微弱光晕。

uniform vec3 base_color : source_color = vec3(0.18, 0.72, 1.0);
uniform vec3 rim_color : source_color = vec3(0.62, 0.92, 1.0);
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.13;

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
	return smoothstep(0.008, 0.032, d);
}

void fragment() {
	vec2 uv = UV;
	float wave = pow(sin(uv.y * 16.0 - TIME * 2.6 + sin(uv.x * 7.0 + TIME * 1.1) * 1.6) * 0.5 + 0.5, 2.2);
	vec2 huv = vec2(uv.x * 48.0, uv.y * 18.0) + vec2(0.0, sin(uv.x * 6.0 + TIME * 0.9) * 0.14);
	float edge_line = 1.0 - hex_grid(huv);

	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.8);
	float frame = smoothstep(0.035, 0.0, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));

	float n = fract(sin(dot(floor(huv), vec2(127.1, 311.7))) * 43758.5453);
	float cut = n * 0.65 + (1.0 - uv.y) * 0.35;
	if (dissolve > 0.001 && cut < dissolve) {
		discard;
	}
	float burn = smoothstep(dissolve + 0.07, dissolve, cut) * step(0.01, dissolve);

	vec3 col = mix(base_color, rim_color, edge_line * 0.7 + wave * 0.35 + frame);
	col += vec3(1.0, 0.82, 0.48) * burn * 3.0;

	// 中央极低透明度（若隐若现），波纹扫过与细六边形丝线处轻微浮现
	float a = opacity * (0.14 + edge_line * 0.72 * (0.35 + 0.65 * wave) + wave * 0.25 + fres * 0.55 + frame * 1.4);
	a *= (1.0 - dissolve * 0.7);

	ALBEDO = col * (0.95 + wave * 0.45);
	ALPHA = clamp(a + burn * 0.85, 0.0, 0.65);
}
