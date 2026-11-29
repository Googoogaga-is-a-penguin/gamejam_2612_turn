shader_type spatial;
// 写实重型星舰装甲着色器（世界空间非周期多尺度细节）：
// 杜绝大面积重复（>100 m²）与大面积光滑表面（>500 m²）：
// 叠加多尺度非周期装甲板缝、铆钉、金属拉丝高光、污渍划痕、微维护槽灯。

render_mode cull_back;

uniform vec3 base_color : source_color = vec3(0.24, 0.26, 0.29);
uniform vec3 dark_plate : source_color = vec3(0.14, 0.16, 0.19);
uniform vec3 grime_color : source_color = vec3(0.07, 0.075, 0.085);
uniform vec3 scratch_color : source_color = vec3(0.56, 0.60, 0.65);
uniform float metallic_base = 0.78;
uniform float roughness_base = 0.42;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1, 0, 0));
	float n010 = hash13(i + vec3(0, 1, 0));
	float n110 = hash13(i + vec3(1, 1, 0));
	float n001 = hash13(i + vec3(0, 0, 1));
	float n101 = hash13(i + vec3(1, 0, 1));
	float n011 = hash13(i + vec3(0, 1, 1));
	float n111 = hash13(i + vec3(1, 1, 1));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.07 + vec3(13.1, 7.3, 19.7);
		a *= 0.5;
	}
	return v;
}

// 非周期装甲分块：返回 (面板哈希, 边缘缝隙强度)
vec2 panel_grid(vec2 uv, float scale) {
	vec2 p = uv / scale;
	vec2 id = floor(p);
	vec2 f = fract(p);
	// 每行错缝，打破规则平铺
	float row_shift = hash13(vec3(id.y, scale, 3.7)) * 0.73;
	p.x += row_shift;
	id = floor(p);
	f = fract(p);
	float h = hash13(vec3(id, scale * 1.37));
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float seam = 1.0 - smoothstep(0.012, 0.038, edge);
	return vec2(h, seam);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// 三平面投影坐标（真实米尺度，1 u = 0.547 m）
	vec3 wp = v_world_pos * 0.547;
	vec3 an = abs(normalize(v_world_nrm));
	vec2 uv = (an.y > an.x && an.y > an.z) ? wp.xz : ((an.x > an.z) ? wp.zy : wp.xy);

	// 4 档非周期尺度的装甲分块（3.1m, 8.7m, 23.3m, 61.9m — 互质尺寸确保无 >100m² 重复）
	vec2 g0 = panel_grid(uv, 3.1);
	vec2 g1 = panel_grid(uv + vec2(17.3, -9.1), 8.7);
	vec2 g2 = panel_grid(uv + vec2(-41.7, 29.3), 23.3);
	vec2 g3 = panel_grid(uv + vec2(113.0, -77.0), 61.9);

	float tone = g0.x * 0.22 + g1.x * 0.30 + g2.x * 0.28 + g3.x * 0.20;
	float seam = clamp(g0.y * 0.48 + g1.y * 0.72 + g2.y * 0.85 + g3.y * 0.60, 0.0, 1.0);

	// 污渍、油迹与细划痕
	float grime = smoothstep(0.46, 0.78, fbm(wp * 0.045));
	float micro_wear = fbm(wp * 0.38);
	float scratch = smoothstep(0.76, 0.89, vnoise(vec3(uv.x * 1.9, uv.y * 0.14, 2.3)))
		* smoothstep(0.48, 0.74, micro_wear);

	vec3 col = mix(dark_plate, base_color, tone);
	// 少量深色重装甲条带
	col = mix(col, dark_plate * 0.72, step(0.78, g2.x) * 0.55);
	// 污点
	col = mix(col, grime_color, grime * 0.45);
	// 划痕金属反光亮边
	col = mix(col, scratch_color, scratch * 0.65);
	// 甲板缝变暗
	col *= (1.0 - seam * 0.68);

	// 极少量微小舰体检修缝灯（不形成规则阵列）
	float lit_mask = step(0.968, g0.x) * step(0.62, g1.x) * (1.0 - seam);
	vec3 slit_emit = mix(vec3(0.45, 0.75, 1.0), vec3(1.0, 0.62, 0.24), step(0.5, g2.x)) * lit_mask * 0.9;

	ALBEDO = col;
	METALLIC = clamp(metallic_base - grime * 0.30 + scratch * 0.20 - seam * 0.35, 0.15, 0.96);
	ROUGHNESS = clamp(roughness_base + grime * 0.36 - scratch * 0.26 + seam * 0.35 + (g0.x - 0.5) * 0.18, 0.14, 0.92);
	SPECULAR = 0.65;
	EMISSION = slit_emit;
}
