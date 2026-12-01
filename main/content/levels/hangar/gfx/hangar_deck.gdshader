shader_type spatial;
// 三号船坞战损工业系留甲板 PBR 着色器：
// 粗糙不均的机加工钢板、深裂板缝、灼烧焦痕、油污积渍、锈斑剥漆与不规则划伤磨损。

uniform vec3 base_color : source_color = vec3(0.13, 0.142, 0.158);
uniform vec3 plate_alt : source_color = vec3(0.175, 0.184, 0.198);
uniform vec3 oil_color : source_color = vec3(0.018, 0.020, 0.026);
uniform vec3 rust_color : source_color = vec3(0.165, 0.078, 0.042);
uniform float metallic_base : hint_range(0.0, 1.0) = 0.48;
uniform float roughness_base : hint_range(0.05, 1.0) = 0.56;
uniform float tile_size = 2.8;
uniform float radial_mode : hint_range(0.0, 1.0) = 0.0;
uniform float tread_strength : hint_range(0.0, 1.0) = 0.45;

varying vec3 wp;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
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
		p = p * 2.07 + vec2(3.7, 9.1);
		a *= 0.5;
	}
	return v;
}

float deck_height(vec2 xz) {
	vec2 g = xz / tile_size;
	vec2 f = fract(g);
	vec2 d = min(f, 1.0 - f);
	float fw_g = max(length(dFdx(g)), length(dFdy(g)));
	float seam_rect = mix(1.0, smoothstep(0.0, 0.026 + fw_g * 1.2, min(d.x, d.y)), 1.0 - smoothstep(0.25, 0.75, fw_g));
	float r = length(xz);
	float ang = atan(xz.y, xz.x);
	float ring_f = fract(r / 3.6);
	float sector_f = fract((ang + 3.14159265) / (6.2831853 / 24.0));
	float seam_rad = smoothstep(0.0, 0.022, min(ring_f, 1.0 - ring_f))
		* smoothstep(0.0, 0.016, min(sector_f, 1.0 - sector_f));
	float seam = mix(seam_rect, seam_rad, radial_mode);

	// 角落螺栓孔
	vec2 corner = abs(abs(f - 0.5) - vec2(0.42, 0.42));
	float bolt = smoothstep(0.014, 0.026, length(corner));

	// 磨损斑驳的防滑压花
	vec2 tr_p = xz * 4.2;
	float fw_tr = max(length(dFdx(tr_p)), length(dFdy(tr_p)));
	vec2 tr = abs(fract(tr_p) - 0.5);
	float tread = smoothstep(0.30, 0.44 + fw_tr * 0.5, tr.x + tr.y) * tread_strength * (1.0 - smoothstep(0.25, 0.75, fw_tr));
	float wear_mask = smoothstep(0.35, 0.72, fbm(xz * 0.42));
	return seam * mix(0.76, 1.0, bolt) * (1.0 - tread * 0.28 * wear_mask);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = wp.xz;
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float bump_fade = clamp(1.0 - dist / 28.0, 0.0, 1.0);
	bump_fade *= bump_fade;

	vec2 tid = floor(xz / tile_size);
	float t_var = hash21(tid);
	float h0 = deck_height(xz);

	float n_large = fbm(xz * 0.14);
	float n_mid = fbm(xz * 0.72);
	float n_fine = fbm(xz * 3.1);

	// 重度机油污渍 + 锈蚀斑块 + 推进器/机械爪拖曳划痕
	float center_scorch = exp(-dot(xz, xz) / 1100.0) * 0.52;
	float oil = smoothstep(0.48, 0.80, n_large + center_scorch * 0.45);
	float rust = smoothstep(0.62, 0.86, fbm(xz * 0.34 + vec2(11.4, -7.2))) * (1.0 - oil * 0.6);
	float scuff = smoothstep(0.76, 0.94, vnoise(vec2(xz.x * 2.2 + xz.y * 0.6, xz.y * 9.5))) * 0.45;

	vec3 col = mix(base_color, plate_alt, t_var * 0.78);
	col *= (0.84 + 0.32 * n_mid);
	col = mix(col, rust_color, rust * 0.62);
	col = mix(col, oil_color, oil * 0.75);
	col = mix(col, vec3(0.42, 0.46, 0.52), scuff * 0.55);
	col *= mix(0.30, 1.0, h0);

	if (bump_fade > 0.01) {
		float e = 0.018;
		float hx = deck_height(xz + vec2(e, 0.0)) + fbm((xz + vec2(e, 0.0)) * 2.6) * 0.22;
		float hz = deck_height(xz + vec2(0.0, e)) + fbm((xz + vec2(0.0, e)) * 2.6) * 0.22;
		float hc = h0 + n_fine * 0.22;
		vec3 grad_w = vec3(hx - hc, 0.0, hz - hc) / e;
		vec3 gv = (VIEW_MATRIX * vec4(grad_w * bump_fade, 0.0)).xyz;
		gv -= NORMAL * dot(gv, NORMAL);
		NORMAL = normalize(NORMAL - gv * 0.048);
	}

	float rough = roughness_base + (n_mid - 0.5) * 0.34 + rust * 0.28 - oil * 0.34 - scuff * 0.28 + (1.0 - h0) * 0.36;
	ALBEDO = col;
	METALLIC = clamp(metallic_base * mix(0.3, 1.0, h0) * (1.0 - rust * 0.7) + scuff * 0.35, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.12, 0.96);
	AO = mix(0.38, 1.0, h0);
}
