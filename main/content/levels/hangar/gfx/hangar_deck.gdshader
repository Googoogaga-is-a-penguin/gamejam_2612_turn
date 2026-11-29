shader_type spatial;
// 三号船坞系留甲板 & 转盘 PBR 着色器：
// 极坐标 + 正交机加工装甲板缝、微防滑压花法线、油污/灼痕、可控镜面反射变化。

uniform vec3 base_color : source_color = vec3(0.135, 0.148, 0.165);
uniform vec3 plate_alt : source_color = vec3(0.168, 0.180, 0.198);
uniform vec3 oil_color : source_color = vec3(0.024, 0.028, 0.034);
uniform float metallic_base : hint_range(0.0, 1.0) = 0.42;
uniform float roughness_base : hint_range(0.05, 1.0) = 0.48;
uniform float tile_size = 3.2;
uniform float radial_mode : hint_range(0.0, 1.0) = 0.0;
uniform float tread_strength : hint_range(0.0, 1.0) = 0.35;

varying vec3 wp;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.04 + vec2(3.7, 9.1);
		a *= 0.5;
	}
	return v;
}

float deck_height(vec2 xz) {
	vec2 g = xz / tile_size;
	vec2 f = fract(g);
	vec2 d = min(f, 1.0 - f);
	float seam_rect = smoothstep(0.0, 0.018, min(d.x, d.y));
	float r = length(xz);
	float ang = atan(xz.y, xz.x);
	float ring_f = fract(r / 4.5);
	float sector_f = fract((ang + 3.14159265) / (6.2831853 / 16.0));
	float seam_rad = smoothstep(0.0, 0.016, min(ring_f, 1.0 - ring_f))
		* smoothstep(0.0, 0.012, min(sector_f, 1.0 - sector_f));
	float seam = mix(seam_rect, seam_rad, radial_mode);

	// 菱形防滑压花
	vec2 tr = abs(fract(xz * 3.6) - 0.5);
	float tread = smoothstep(0.32, 0.45, tr.x + tr.y) * tread_strength;
	return seam * (1.0 - tread * 0.25);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = wp.xz;
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float bump_fade = clamp(1.0 - dist / 24.0, 0.0, 1.0);
	bump_fade *= bump_fade;

	vec2 tid = floor(xz / tile_size);
	float t_var = hash21(tid);
	float h0 = deck_height(xz);

	float n_large = fbm(xz * 0.18);
	float n_mid = fbm(xz * 0.95);
	// 中心系留区周围的烧蚀与机油暗斑
	float center_wear = exp(-dot(xz, xz) / 1400.0) * 0.35;
	float oil = smoothstep(0.56, 0.84, n_large + center_wear * 0.45);

	vec3 col = mix(base_color, plate_alt, t_var * 0.65);
	col = mix(col, oil_color, oil * 0.62);
	col *= mix(0.38, 1.0, h0);

	// 视图空间法线扰动（板缝 + 防滑纹 + 磨损微起伏）
	if (bump_fade > 0.01) {
		float e = 0.018;
		float hx = deck_height(xz + vec2(e, 0.0)) + fbm((xz + vec2(e, 0.0)) * 2.2) * 0.12;
		float hz = deck_height(xz + vec2(0.0, e)) + fbm((xz + vec2(0.0, e)) * 2.2) * 0.12;
		float hc = h0 + fbm(xz * 2.2) * 0.12;
		vec3 grad_w = vec3(hx - hc, 0.0, hz - hc) / e;
		vec3 gv = (VIEW_MATRIX * vec4(grad_w * bump_fade, 0.0)).xyz;
		gv -= NORMAL * dot(gv, NORMAL);
		NORMAL = normalize(NORMAL - gv * 0.032);
	}

	// 油膜区更光滑反射更强（配合 SSR），磨损区粗糙
	float rough = roughness_base + (n_mid - 0.5) * 0.24 - oil * 0.24 + (1.0 - h0) * 0.32;
	ALBEDO = col;
	METALLIC = clamp(metallic_base * mix(0.4, 1.0, h0) + (1.0 - oil) * 0.10, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.14, 0.94);
	AO = mix(0.45, 1.0, h0);
}
