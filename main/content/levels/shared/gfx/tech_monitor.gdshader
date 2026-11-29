shader_type spatial;
render_mode shadows_disabled, specular_schlick_ggx;

uniform int mode = 0; // 0 = medical ECG/SpO2, 1 = scope/telemetry
uniform float draw_trace = 1.0;
uniform float seed = 0.0;
uniform vec4 primary : source_color = vec4(0.18, 0.88, 0.82, 1.0);
uniform vec4 secondary : source_color = vec4(0.95, 0.72, 0.32, 1.0);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float vnoise1(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), u);
}

float gauss(float x, float t_seed) {
	float s = vnoise1(x + t_seed * 17.3)
		+ vnoise1(x * 2.17 - t_seed * 29.1 + 11.4)
		+ vnoise1(x * 4.43 + t_seed * 47.9 + 5.2);
	return (s / 3.0 - 0.5) * 2.0;
}

float chamfer(vec2 p, vec2 c, vec2 sz, float cut) {
	vec2 d = abs(p - c) - sz * 0.5;
	return max(max(d.x, d.y), (d.x + d.y + cut) * 0.7071);
}

float fill(float d) {
	return 1.0 - smoothstep(-0.0020, 0.0020, d);
}

float stroke(float d, float t) {
	return fill(d) - fill(d + t);
}

float ecg_wave(float x) {
	float ph = fract(x);
	float p_wave = 0.10 * exp(-pow((ph - 0.18) / 0.038, 2.0));
	float q_dip = -0.14 * exp(-pow((ph - 0.34) / 0.014, 2.0));
	float r_peak = 0.78 * exp(-pow((ph - 0.37) / 0.012, 2.0));
	float s_dip = -0.22 * exp(-pow((ph - 0.405) / 0.015, 2.0));
	float t_wave = 0.18 * exp(-pow((ph - 0.62) / 0.055, 2.0));
	return p_wave + q_dip + r_peak + s_dip + t_wave;
}

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y);
	float t = TIME + seed * 3.7;
	float tq = floor(t * 24.0);

	float outer = chamfer(p, vec2(0.5), vec2(0.985, 0.975), 0.032);
	float header = chamfer(p, vec2(0.5, 0.915), vec2(0.942, 0.088), 0.016);
	float footer = chamfer(p, vec2(0.5, 0.055), vec2(0.942, 0.056), 0.010);
	float chart = chamfer(p, vec2(0.415, 0.482), vec2(0.770, 0.720), 0.014);
	float side_box = chamfer(p, vec2(0.892, 0.482), vec2(0.155, 0.720), 0.014);

	if (draw_trace < 0.5) {
		chart = chamfer(p, vec2(0.500, 0.482), vec2(0.935, 0.720), 0.014);
		side_box = 1.0;
	}

	vec3 ink = vec3(0.004, 0.010, 0.014);
	ink += stroke(outer, 0.0045) * primary.rgb * 0.55;
	ink += fill(header) * primary.rgb * 0.06 + stroke(header, 0.0025) * primary.rgb * 0.42;
	ink += fill(footer) * primary.rgb * 0.04 + stroke(footer, 0.0022) * primary.rgb * 0.35;
	ink += stroke(chart, 0.0028) * primary.rgb * 0.45;
	if (draw_trace >= 0.5) {
		ink += fill(side_box) * vec3(0.006, 0.014, 0.020) + stroke(side_box, 0.0025) * primary.rgb * 0.38;
	}

	// Titlebar control dots & header bar ticks
	float dot_live = fill(length(p - vec2(0.065, 0.915)) - 0.012);
	float c_min = stroke(chamfer(p, vec2(0.862, 0.915), vec2(0.024, 0.022), 0.004), 0.0025);
	float c_max = stroke(chamfer(p, vec2(0.900, 0.915), vec2(0.024, 0.022), 0.004), 0.0025);
	float c_cls = fill(chamfer(p, vec2(0.938, 0.915), vec2(0.024, 0.022), 0.004));
	ink += dot_live * primary.rgb * (0.65 + 0.35 * sin(t * 6.0));
	ink += (c_min + c_max) * primary.rgb * 0.65 + c_cls * secondary.rgb * 0.70;

	// Simulated header text block bars
	float hdr_bars = step(0.10, p.x) * step(p.x, 0.56) * step(0.903, p.y) * step(p.y, 0.927)
		* step(0.28, fract(p.x * 26.0 + seed));
	ink += hdr_bars * primary.rgb * 0.42;

	// Chart coordinate space
	vec2 lo = draw_trace < 0.5 ? vec2(0.032, 0.122) : vec2(0.030, 0.122);
	vec2 sz = draw_trace < 0.5 ? vec2(0.935, 0.720) : vec2(0.770, 0.720);
	vec2 cp = (p - lo) / sz;
	float in_c = fill(chart);

	vec2 gr = abs(fract(cp * vec2(10.0, 6.0) + 0.5) - 0.5);
	float grid_l = max(1.0 - smoothstep(0.012, 0.035, gr.x), 1.0 - smoothstep(0.012, 0.035, gr.y));
	float zero_l = (1.0 - smoothstep(0.0018, 0.0045, abs(cp.y - 0.5))) * step(0.45, fract(cp.x * 32.0));
	float tx = (1.0 - smoothstep(0.020, 0.055, abs(fract(cp.x * 20.0) - 0.5))) * step(cp.y, 0.045);
	float ty = (1.0 - smoothstep(0.020, 0.055, abs(fract(cp.y * 12.0) - 0.5))) * step(cp.x, 0.022);
	ink += in_c * primary.rgb * (grid_l * 0.16 + zero_l * 0.25 + (tx + ty) * 0.55);

	if (draw_trace >= 0.5) {
		float sweep_x = fract(t * 0.28);
		float blank = step(0.028, abs(cp.x - sweep_x));
		float xc = cp.x * 3.2 - t * 0.85;
		float n_g = gauss(cp.x * 46.0, tq * 0.19) * 0.028;
		float n_s = step(0.94, hash11(floor(cp.x * 55.0 + tq * 0.11))) * (hash11(floor(cp.x * 91.0)) - 0.5) * 0.12;
		float y1;
		float y2;
		if (mode == 0) {
			y1 = 0.68 + ecg_wave(cp.x * 2.4 + seed * 0.3) * 0.26 + n_g;
			y2 = 0.28 + (0.11 * sin(cp.x * 15.0 + seed) + 0.05 * sin(cp.x * 30.0)) + n_g * 0.7;
		} else {
			float env = 0.55 + 0.45 * vnoise1(xc * 1.9 + seed);
			y1 = 0.64 + (sin(xc * 12.0) * 0.14 + gauss(xc * 14.0, tq * 0.11) * 0.10) * env + n_s;
			y2 = 0.30 + gauss(xc * 22.0 + 7.0, tq * 0.23) * 0.12 + 0.07 * (vnoise1(xc * 4.0) - 0.5);
		}
		float w1 = (1.0 - smoothstep(0.008, 0.024, abs(cp.y - y1))) * blank;
		float w2 = (1.0 - smoothstep(0.007, 0.020, abs(cp.y - y2))) * blank;
		float cursor = (1.0 - smoothstep(0.002, 0.008, abs(cp.x - sweep_x))) * 0.48;
		ink += in_c * (primary.rgb * (w1 * 1.15 + cursor) + secondary.rgb * w2 * 0.95);

		// Side numeric bar meters
		float in_s = fill(side_box);
		float row_idx = floor((p.y - 0.15) / 0.165);
		float row_f = fract((p.y - 0.15) / 0.165);
		float bar_level = 0.38 + 0.48 * vnoise1(row_idx * 4.3 + t * 0.45 + seed);
		float sx = (p.x - 0.825) / 0.132;
		float bar = step(0.18, row_f) * step(row_f, 0.52) * step(0.0, sx) * step(sx, bar_level) * step(0.32, fract(sx * 10.0));
		ink += in_s * mix(primary.rgb, secondary.rgb, step(2.5, row_idx)) * bar * 0.78;
	}

	float scan = sin(p.y * 320.0) * 0.015;
	ALBEDO = vec3(0.008, 0.014, 0.020);
	METALLIC = 0.25;
	ROUGHNESS = 0.30;
	SPECULAR = 0.35;
	EMISSION = ink * (1.0 + scan);
}
