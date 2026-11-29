shader_type spatial;
render_mode shadows_disabled, specular_schlick_ggx;

uniform sampler2D instrument : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D corp_logo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 primary : source_color = vec4(0.35, 0.78, 0.81, 1.0);
uniform vec4 secondary : source_color = vec4(0.55, 0.51, 0.89, 1.0);
uniform int channel = 0;
uniform float scan_offset = 0.0;
uniform float travel = -1.0;
uniform int signal_state = -1;

float band(float offset, float half_width) {
	float edge = clamp(fwidth(offset), 0.5, 5.0);
	return 1.0 - smoothstep(max(0.0, half_width - edge), half_width + edge, abs(offset));
}

float box_mask(vec2 p, vec2 lo, vec2 hi) {
	vec2 mask = smoothstep(lo - 1.0, lo + 1.0, p) * (1.0 - smoothstep(hi - 1.0, hi + 1.0, p));
	return mask.x * mask.y;
}

float border_mask(vec2 p, vec2 lo, vec2 hi, float t) {
	return box_mask(p, lo, hi) - box_mask(p, lo + vec2(t), hi - vec2(t));
}

float signal_dot(vec2 p, vec2 center, float radius) {
	float d = length(p - center);
	return (1.0 - smoothstep(radius - 1.5, radius + 2.0, d)) + exp(-d * 0.086) * 0.58;
}

float packet(float x, float t, float spacing) {
	float line = fract((x - t) / spacing);
	return smoothstep(0.40, 0.86, line) * (1.0 - smoothstep(0.91, 1.0, line));
}

vec3 manifest_signal(vec2 p, float t) {
	float scan_x = mix(517.0, 965.0, fract(t * 0.31));
	float bar = band(p.x - scan_x, 2.2) + exp(-abs(p.x - scan_x) * 0.055) * 0.40;
	float marks = 0.55 + 0.32 * step(0.4, fract(t * 0.8 + p.y * 0.01));
	float badge = box_mask(p, vec2(940.0, 246.0), vec2(957.0, 263.0))
		+ box_mask(p, vec2(940.0, 320.0), vec2(957.0, 337.0));
	return primary.rgb * bar * box_mask(p, vec2(514.0, 396.0), vec2(969.0, 457.0))
		+ secondary.rgb * badge * marks;
}

vec3 conveyor_signal(vec2 p, float t) {
	float center = mix(124.0, 883.0, fract(t * 0.17));
	float gate = smoothstep(140.0, 240.0, center) * (1.0 - smoothstep(787.0, 865.0, center));
	vec2 cargo = p - vec2(center, 271.0);
	float blk = box_mask(cargo, vec2(-46.0, -27.0), vec2(46.0, 28.0));
	float inset = box_mask(cargo, vec2(-40.0, -21.0), vec2(40.0, 22.0));
	float tick = band(p.y - 337.0, 5.5) * packet(p.x, t * 108.0, 87.0);
	return primary.rgb * (blk * 0.63 - inset * 0.47) * gate
		+ secondary.rgb * tick * box_mask(p, vec2(94.0, 318.0), vec2(910.0, 353.0)) * 0.82;
}

vec2 service_position(float distance_along) {
	if (distance_along < 176.0) {
		return vec2(182.0 + distance_along, 356.0);
	}
	if (distance_along < 207.0) {
		return vec2(358.0, 356.0 - (distance_along - 176.0));
	}
	if (distance_along < 628.0) {
		return vec2(358.0 + (distance_along - 207.0), 325.0);
	}
	if (distance_along < 686.0) {
		return vec2(779.0, 325.0 - (distance_along - 628.0));
	}
	return vec2(779.0 + (distance_along - 686.0), 267.0);
}

vec3 service_signal(vec2 p, float t) {
	float distance_along = mod(t * 121.0, 734.0);
	float flash = 0.45 + 0.20 * step(0.5, fract(t * 1.4));
	return primary.rgb * signal_dot(p, service_position(distance_along), 6.5)
		+ secondary.rgb * (signal_dot(p, service_position(mod(distance_along + 367.0, 734.0)), 5.0) * 0.85
		+ signal_dot(p, vec2(510.0, 325.0), 8.5) * flash);
}

// 气闸压差：直观双柱气压计+刻度标尺+目标压差游标（无任何波形）
vec3 pressure_signal(vec2 p, float t) {
	float lvl_a = 0.82; // 货舱侧 101.3 kPa 稳态
	float lvl_b = mix(0.62, 0.82, smoothstep(0.0, 1.0, 0.5 + 0.5 * cos(t * 0.35)));
	float col_a = box_mask(p, vec2(150.0, mix(396.0, 174.0, lvl_a)), vec2(276.0, 396.0));
	float col_b = box_mask(p, vec2(460.0, mix(396.0, 174.0, lvl_b)), vec2(586.0, 396.0));
	float seg = step(0.18, fract((396.0 - p.y) / 14.0));
	float target_line = band(p.y - mix(396.0, 174.0, 0.82), 1.8) * step(0.45, fract(p.x / 18.0))
		* box_mask(p, vec2(110.0, 160.0), vec2(626.0, 402.0));
	float scale_ticks = box_mask(p, vec2(116.0, 174.0), vec2(138.0, 396.0))
		* step(0.76, fract((396.0 - p.y) / 22.0));
	float scale_ticks_r = box_mask(p, vec2(426.0, 174.0), vec2(448.0, 396.0))
		* step(0.76, fract((396.0 - p.y) / 22.0));
	return primary.rgb * (col_a * seg * 0.82 + scale_ticks * 0.65)
		+ secondary.rgb * (col_b * seg * 0.86 + scale_ticks_r * 0.65 + target_line * 0.72);
}

// 乘员区维生：三组校准进度量表+正常区间括号+刻度（彻底移除波形）
vec3 habitat_signal(vec2 p, float t) {
	float t_norm = 0.62; // 21.6 C
	float h_norm = 0.43; // 43% RH
	float o_norm = 0.94; // 94% loop nominal
	float b1 = box_mask(p, vec2(56.0, 326.0), vec2(mix(56.0, 304.0, t_norm), 356.0));
	float b2 = box_mask(p, vec2(374.0, 326.0), vec2(mix(374.0, 634.0, h_norm), 356.0));
	float b3 = box_mask(p, vec2(702.0, 326.0), vec2(mix(702.0, 968.0, o_norm), 356.0));
	float cell_div = step(0.16, fract(p.x / 18.0));
	float frames = border_mask(p, vec2(52.0, 320.0), vec2(308.0, 362.0), 2.5)
		+ border_mask(p, vec2(370.0, 320.0), vec2(638.0, 362.0), 2.5)
		+ border_mask(p, vec2(698.0, 320.0), vec2(972.0, 362.0), 2.5);
	float ticks = box_mask(p, vec2(52.0, 368.0), vec2(972.0, 382.0))
		* step(0.80, fract(p.x / 24.0))
		* (box_mask(p, vec2(52.0, 368.0), vec2(308.0, 382.0))
		+ box_mask(p, vec2(370.0, 368.0), vec2(638.0, 382.0))
		+ box_mask(p, vec2(698.0, 368.0), vec2(972.0, 382.0)));
	float ok_bar = box_mask(p, vec2(56.0, 404.0), vec2(304.0, 424.0))
		+ box_mask(p, vec2(374.0, 404.0), vec2(634.0, 424.0))
		+ box_mask(p, vec2(702.0, 404.0), vec2(968.0, 424.0));
	float pulse = 0.85 + 0.15 * step(0.25, fract(t * 0.5));
	return primary.rgb * ((b1 + b2 + b3) * cell_div * 0.88 + ok_bar * 0.24 * pulse)
		+ secondary.rgb * (frames * 0.65 + ticks * 0.72);
}

vec3 stair_signal(vec2 p, float t) {
	float scan_x = mix(97.0, 905.0, fract(t * 0.21));
	float steps_up = clamp(floor((scan_x - 268.0) / 16.0), 0.0, 28.0);
	float scan_y = 383.0 - steps_up * 8.0;
	float marker = signal_dot(p, vec2(scan_x, scan_y - 2.0), 5.5);
	float axis = band(p.x - scan_x, 1.6) * box_mask(p, vec2(86.0, 160.0), vec2(916.0, 401.0));
	return primary.rgb * marker + secondary.rgb * axis * 0.41;
}

vec3 duct_signal(vec2 p, float t) {
	float supply = packet(p.x, t * 128.0, 147.0) * band(p.y - 242.0, 12.0);
	float exhaust = packet(-p.x, t * 107.0, 131.0) * band(p.y - 362.0, 11.0);
	float fins = packet(p.x, t * 128.0, 148.0) * 0.29
		* box_mask(p, vec2(333.0, 172.0), vec2(563.0, 306.0));
	return (primary.rgb * supply + secondary.rgb * exhaust)
		* box_mask(p, vec2(126.0, 214.0), vec2(862.0, 391.0)) + primary.rgb * fins;
}

vec3 power_signal(vec2 p, float t) {
	float current = packet(p.x, t * 149.0, 178.0) * band(p.y - 218.0, 3.6);
	float width = 96.0 + 36.0 * floor(fract(t * 0.25) * 2.0);
	float meters = band(p.y - 361.0, 3.9) + band(p.y - 380.0, 3.9) * 0.58;
	float local = p.x - (118.0 + clamp(floor((p.x + 15.0) / 323.0), 0.0, 2.0) * 323.0);
	meters *= smoothstep(0.0, 3.0, local) * (1.0 - smoothstep(width, width + 4.0, local));
	float branch = (band(p.x - 194.0, 3.2) + band(p.x - 518.0, 3.2) + band(p.x - 840.0, 3.2))
		* box_mask(p, vec2(176.0, 220.0), vec2(850.0, 296.0)) * packet(p.y, t * 63.0, 88.0);
	return primary.rgb * (current * box_mask(p, vec2(71.0, 208.0), vec2(948.0, 229.0)) + branch)
		+ secondary.rgb * meters;
}

vec3 lock_signal(vec2 p, float t) {
	float signal_y = 201.0 + float(signal_state) * 33.5;
	float light = box_mask(p, vec2(865.0, signal_y - 7.0), vec2(933.0, signal_y + 7.0));
	float pending_pulse = 0.77 + 0.20 * step(0.5, fract(t * 2.0));
	float strength = signal_state == 1 ? pending_pulse : 0.93;
	return (signal_state == 2 ? secondary.rgb : primary.rgb) * light * strength;
}

vec3 actuator_signal(vec2 p) {
	float position = clamp(travel, 0.0, 1.0);
	float scale_x = (p.x - 96.0) / 832.0;
	float filled = (1.0 - smoothstep(position - 0.003, position + 0.003, scale_x)) * step(0.001, position);
	float segment = smoothstep(0.08, 0.21, fract(scale_x * 32.0));
	float rod_end = mix(378.0, 610.0, position);
	float rod = box_mask(p, vec2(170.0, 232.0), vec2(rod_end, 251.0));
	float carriage = box_mask(p, vec2(rod_end - 13.0, 218.0), vec2(rod_end, 264.0));
	return primary.rgb * filled * segment * box_mask(p, vec2(96.0, 388.0), vec2(928.0, 417.0))
		+ secondary.rgb * (rod * 0.48 + carriage * 0.76);
}

void fragment() {
	vec2 point = UV * vec2(1024.0, 512.0);
	float time = TIME + scan_offset * 4.0;
	vec4 ink = texture(instrument, UV);
	vec3 phosphor = ink.rgb * ink.a;
	float scan_distance = abs(UV.y - fract(time * 0.075));
	float scan = exp(-scan_distance * 42.0);
	float glass_angle = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float reflection_band = smoothstep(0.12, 0.27, UV.y) * (1.0 - smoothstep(0.28, 0.58, UV.y));

	// 统一企业级 OS 视窗边框、顶栏、操作点与底部标尺
	float outer_border = border_mask(point, vec2(16.0, 14.0), vec2(1008.0, 498.0), 2.6);
	float header_bg = box_mask(point, vec2(24.0, 22.0), vec2(1000.0, 108.0));
	float header_border = border_mask(point, vec2(24.0, 22.0), vec2(1000.0, 108.0), 1.8);
	float footer_bar = box_mask(point, vec2(24.0, 472.0), vec2(1000.0, 492.0));
	float ruler_ticks = box_mask(point, vec2(28.0, 474.0), vec2(740.0, 483.0))
		* step(0.84, fract(point.x / 24.0));

	// 视窗右上角标准控制点 (-, □, ×) + 运行指示灯
	float ctrl_dot_1 = border_mask(point, vec2(910.0, 46.0), vec2(928.0, 64.0), 2.2);
	float ctrl_dot_2 = border_mask(point, vec2(936.0, 46.0), vec2(954.0, 64.0), 2.2);
	float ctrl_dot_3 = box_mask(point, vec2(962.0, 46.0), vec2(980.0, 64.0));
	float corner_tl = box_mask(point, vec2(16.0, 14.0), vec2(38.0, 18.0)) + box_mask(point, vec2(16.0, 14.0), vec2(20.0, 36.0));
	float corner_br = box_mask(point, vec2(986.0, 494.0), vec2(1008.0, 498.0)) + box_mask(point, vec2(1004.0, 476.0), vec2(1008.0, 498.0));

	// 艾瑟尔环球（Aethel Global）企业徽标嵌入视窗左上角 (x=42..96, y=34..88)
	vec2 logo_uv = (point - vec2(42.0, 34.0)) / vec2(54.0, 54.0);
	float in_logo = step(0.0, logo_uv.x) * step(logo_uv.x, 1.0) * step(0.0, logo_uv.y) * step(logo_uv.y, 1.0);
	vec4 logo_tex = texture(corp_logo, clamp(logo_uv, vec2(0.0), vec2(1.0)));
	vec3 logo_em = mix(vec3(0.86, 0.93, 0.98), primary.rgb, 0.35) * logo_tex.a * in_logo * 0.95;

	float edge_key = box_mask(point, vec2(106.0, 95.0), vec2(246.0, 100.0));
	vec3 ambient_tint = mix(primary.rgb, secondary.rgb, smoothstep(0.0, 1.0, UV.x));
	vec3 changing;
	if (channel == 0) {
		changing = manifest_signal(point, time);
	} else if (channel == 1) {
		changing = conveyor_signal(point, time);
	} else if (channel == 2) {
		changing = service_signal(point, time);
	} else if (channel == 3) {
		changing = pressure_signal(point, time);
	} else if (channel == 4) {
		changing = habitat_signal(point, time);
	} else if (channel == 5) {
		changing = stair_signal(point, time);
	} else if (channel == 6) {
		changing = duct_signal(point, time);
	} else if (channel == 7) {
		changing = lock_signal(point, time);
	} else if (channel == 8) {
		changing = actuator_signal(point);
	} else {
		changing = power_signal(point, time);
	}
	vec3 chrome_em = primary.rgb * (outer_border * 0.50 + header_bg * 0.055 + header_border * 0.32
		+ (ctrl_dot_1 + ctrl_dot_2) * 0.58 + (corner_tl + corner_br) * 0.85 + ruler_ticks * 0.45)
		+ secondary.rgb * (ctrl_dot_3 * 0.65)
		+ ambient_tint * (footer_bar * 0.045);

	ALBEDO = vec3(0.012, 0.019, 0.025) + ambient_tint * 0.023
		+ vec3(0.025, 0.037, 0.046) * reflection_band * glass_angle;
	METALLIC = 0.24;
	ROUGHNESS = 0.36;
	SPECULAR = 0.26;
	EMISSION = phosphor * (0.84 + scan * 0.12) + changing * 0.85 + chrome_em + logo_em
		+ primary.rgb * edge_key * 0.52 + ambient_tint * scan * 0.028;
}
