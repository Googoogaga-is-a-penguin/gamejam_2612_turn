shader_type spatial;
// 三号船坞工业/航天金属 PBR 着色器：
// 三向投影程序化拉丝纹理 + 装甲板接缝与铆钉 AO + 微划痕 + 掠射边缘磨损 + 氧化污渍。

uniform vec3 albedo_color : source_color = vec3(0.18, 0.20, 0.23);
uniform float metallic_base : hint_range(0.0, 1.0) = 0.68;
uniform float roughness_base : hint_range(0.04, 1.0) = 0.42;
uniform float panel_scale = 0.55;
uniform float seam_depth : hint_range(0.0, 1.0) = 0.45;
uniform float brush_strength : hint_range(0.0, 1.0) = 0.28;
uniform float scratch_strength : hint_range(0.0, 1.0) = 0.24;
uniform float grime_strength : hint_range(0.0, 1.0) = 0.22;
uniform float edge_wear : hint_range(0.0, 1.0) = 0.32;
uniform vec3 edge_color : source_color = vec3(0.46, 0.50, 0.56);
uniform vec3 grime_color : source_color = vec3(0.035, 0.038, 0.044);
uniform float bump_strength : hint_range(0.0, 1.0) = 0.35;

varying vec3 wp;
varying vec3 wn;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	float fw = max(length(dFdx(p)), length(dFdy(p)));
	float fade = 1.0 - smoothstep(0.35, 1.25, fw);
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(0.5, mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	), fade);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.07 + vec2(7.1, 3.3);
		a *= 0.5;
	}
	return v;
}

float panel_height(vec2 uv) {
	vec2 g = uv * panel_scale;
	vec2 f = fract(g);
	vec2 d = min(f, 1.0 - f);
	float fw_g = max(length(dFdx(g)), length(dFdy(g)));
	float seam = mix(1.0, smoothstep(0.0, 0.022 + fw_g * 1.2, min(d.x, d.y)), 1.0 - smoothstep(0.25, 0.75, fw_g));
	// 角落铆钉微凹
	vec2 ruv = abs(f - 0.5);
	vec2 corner = abs(ruv - vec2(0.42, 0.42));
	float rivet = smoothstep(0.012, 0.024, length(corner));
	return mix(1.0, seam * mix(0.82, 1.0, rivet), seam_depth);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(normalize(wn));
	vec2 uv;
	if (an.y > max(an.x, an.z)) {
		uv = wp.xz;
	} else if (an.x > an.z) {
		uv = vec2(wp.z, wp.y);
	} else {
		uv = vec2(wp.x, wp.y);
	}

	float dist = length(wp - CAMERA_POSITION_WORLD);
	float detail_fade = clamp(1.0 - dist / 48.0, 0.08, 1.0);
	float bump_fade = clamp(1.0 - dist / 28.0, 0.0, 1.0);
	bump_fade *= bump_fade;

	vec2 pid = floor(uv * panel_scale);
	float panel_tone = (hash21(pid) - 0.5) * 0.11;
	float ph = panel_height(uv);

	// 各向异性拉丝微纹 + 随机微划痕
	float brush = (vnoise(vec2(uv.x * 4.5, uv.y * 52.0)) - 0.5) * brush_strength * detail_fade;
	float s1 = vnoise(vec2(uv.x * 18.0 + uv.y * 6.0, uv.y * 2.5));
	float scratch = smoothstep(0.84, 0.96, s1) * scratch_strength * detail_fade;

	// 大尺度脏污与竖向流痕
	float grime_n = fbm(uv * 0.85);
	float streak = fbm(vec2(uv.x * 2.8, wp.y * 0.22));
	float grime = clamp((grime_n * 0.65 + smoothstep(0.48, 0.90, streak) * 0.45) * grime_strength, 0.0, 0.85);

	// 掠射角边缘磨损（金属倒角高光）
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.4);
	float wear = fres * edge_wear * (0.65 + 0.35 * grime_n);

	vec3 col = albedo_color * (1.0 + panel_tone + brush * 0.45);
	col = mix(col, edge_color, clamp(wear + scratch * 0.55, 0.0, 0.85));
	col = mix(col, grime_color, grime);
	col *= mix(0.42, 1.0, ph);

	// 切线/视图空间法线扰动（板缝 + 拉丝 + 脏污凹凸）
	if (bump_fade > 0.01 && bump_strength > 0.001) {
		float e = 0.014;
		float h0 = ph * 0.75 + fbm(uv * 3.8) * 0.25;
		float hx = panel_height(uv + vec2(e, 0.0)) * 0.75 + fbm((uv + vec2(e, 0.0)) * 3.8) * 0.25;
		float hy = panel_height(uv + vec2(0.0, e)) * 0.75 + fbm((uv + vec2(0.0, e)) * 3.8) * 0.25;
		vec3 grad_w;
		if (an.y > max(an.x, an.z)) {
			grad_w = vec3(hx - h0, 0.0, hy - h0) / e;
		} else if (an.x > an.z) {
			grad_w = vec3(0.0, hy - h0, hx - h0) / e;
		} else {
			grad_w = vec3(hx - h0, hy - h0, 0.0) / e;
		}
		vec3 gv = (VIEW_MATRIX * vec4(grad_w * bump_fade, 0.0)).xyz;
		gv -= NORMAL * dot(gv, NORMAL);
		NORMAL = normalize(NORMAL - gv * bump_strength * 0.045);
	}

	ALBEDO = col;
	METALLIC = clamp(metallic_base * mix(0.4, 1.0, ph) * (1.0 - grime * 0.55) + scratch * 0.25, 0.0, 1.0);
	ROUGHNESS = clamp(roughness_base + (grime_n - 0.5) * 0.20 + grime * 0.35 - scratch * 0.22 - wear * 0.14 + (1.0 - ph) * 0.35, 0.08, 0.96);
	AO = mix(0.45, 1.0, ph);
}
