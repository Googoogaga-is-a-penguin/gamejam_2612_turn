shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float printed = 0.833333;
uniform float received = 0.0;
uniform float pending = 0.0;
uniform float carrier = 0.0;
uniform float fault = 0.0;
uniform float interrupted = 0.0;

const vec3 IDENTITY = vec3(0.74, 0.24, 0.94);
const vec3 BUILD = vec3(0.09, 0.82, 0.88);
const vec3 LINK = vec3(0.56, 0.36, 1.0);
const vec3 LOSS = vec3(1.0, 0.28, 0.18);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise1(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), u);
}

float gauss_noise(float x, float t_seed) {
	float s = vnoise1(x + t_seed * 17.3)
		+ vnoise1(x * 2.13 - t_seed * 31.7 + 19.1)
		+ vnoise1(x * 4.71 + t_seed * 53.1 + 7.4);
	return (s / 3.0 - 0.5) * 2.0;
}

float chamfer(vec2 p, vec2 center, vec2 size, float cut) {
	vec2 d = abs(p - center) - size * 0.5;
	return max(max(d.x, d.y), (d.x + d.y + cut) * 0.7071);
}

float fill(float d) {
	return 1.0 - smoothstep(-0.0016, 0.0016, d);
}

float stroke(float d, float thickness) {
	return fill(d) - fill(d + thickness);
}

float circle_sdf(vec2 p, vec2 c, float r) {
	return length(p - c) - r;
}

vec3 meter(vec2 p, float height, float confirmed, float retry, vec3 tint) {
	float cell = (p.x - 0.105) * (12.0 / 0.79);
	float index = floor(cell);
	float slot = chamfer(vec2(fract(cell), p.y), vec2(0.5, height), vec2(0.827, 0.056), 0.017);
	float outline = stroke(slot, 0.0032);
	float in_bounds = step(0.0, cell) * (1.0 - step(12.0, cell));
	float active_cell = 1.0 - step(floor(confirmed * 12.0 + 0.5), index);
	float progress = 0.40 + 0.24 * smoothstep(-0.024, 0.025, p.y - height);
	float lit = fill(slot) * active_cell * progress + outline * active_cell * 0.28;
	float breathing = 0.34 + 0.34 * (0.5 + 0.5 * sin(TIME * 17.0));
	float next_cell = (1.0 - step(0.5, abs(index - floor(confirmed * 12.0 + 0.5))))
		* retry * breathing;
	// Ruler ticks below meter
	float tick_y = step(height - 0.044, p.y) * step(p.y, height - 0.035);
	float major_tick = (1.0 - smoothstep(0.0018, 0.004, abs(fract((p.x - 0.105) / 0.1975) - 0.5) * 0.1975))
		* step(0.100, p.x) * step(p.x, 0.900);
	float minor_tick = (1.0 - smoothstep(0.0012, 0.003, abs(fract((p.x - 0.105) / 0.0658) - 0.5) * 0.0658))
		* step(0.100, p.x) * step(p.x, 0.900) * step(height - 0.040, p.y);
	vec3 ruler = tint * (major_tick * 0.55 + minor_tick * 0.28) * tick_y;
	return in_bounds * (tint * (lit + next_cell * (0.16 * fill(slot) + 0.95 * outline))
		+ vec3(0.010, 0.012, 0.022) * fill(slot) + tint * 0.16 * outline) + ruler;
}

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y);
	vec3 link_tint = mix(LINK, LOSS, interrupted);

	float outer_frame = chamfer(p, vec2(0.5), vec2(0.986, 0.978), 0.040);
	float inner_frame = chamfer(p, vec2(0.5), vec2(0.966, 0.952), 0.032);
	float header = chamfer(p, vec2(0.5, 0.896), vec2(0.934, 0.102), 0.022);
	float id_tab = chamfer(p, vec2(0.125, 0.896), vec2(0.162, 0.088), 0.018);
	float build_card = chamfer(p, vec2(0.5, 0.678), vec2(0.934, 0.252), 0.018);
	float link_card = chamfer(p, vec2(0.5, 0.308), vec2(0.934, 0.430), 0.018);
	float build_status = chamfer(p, vec2(0.796, 0.742), vec2(0.240, 0.086), 0.013);
	float link_status = chamfer(p, vec2(0.796, 0.456), vec2(0.240, 0.086), 0.013);
	float trace_box = chamfer(p, vec2(0.515, 0.214), vec2(0.770, 0.172), 0.011);
	float footer = chamfer(p, vec2(0.5, 0.056), vec2(0.934, 0.052), 0.010);

	vec3 ink = mix(vec3(0.004, 0.005, 0.012), vec3(0.009, 0.011, 0.022), p.y);
	ink += stroke(outer_frame, 0.0045) * mix(BUILD, link_tint, 0.35) * 0.45;
	ink += stroke(inner_frame, 0.0020) * vec3(0.10, 0.22, 0.32) * 0.6;
	ink += fill(header) * vec3(0.018, 0.016, 0.040) + stroke(header, 0.0024) * vec3(0.24, 0.34, 0.52) * 0.6;
	ink += fill(id_tab) * IDENTITY * 0.20 + stroke(id_tab, 0.0045) * IDENTITY * 0.62;
	ink += fill(build_card) * vec3(0.004, 0.013, 0.019) + stroke(build_card, 0.0025) * BUILD * 0.28;
	ink += fill(link_card) * vec3(0.010, 0.008, 0.022) + stroke(link_card, 0.0025) * link_tint * 0.28;
	ink += fill(build_status) * BUILD * (0.075 + 0.05 * step(0.99, printed))
		+ stroke(build_status, 0.0032) * BUILD * 0.45;
	ink += fill(link_status) * link_tint * (0.065 + 0.07 * interrupted)
		+ stroke(link_status, 0.0032) * link_tint * (0.42 + 0.28 * interrupted);
	ink += fill(footer) * vec3(0.008, 0.012, 0.020) + stroke(footer, 0.0018) * vec3(0.16, 0.32, 0.40) * 0.5;

	// Window control dots (top-right of header: LIVE dot, MIN, MAX, CLOSE)
	float ctrl_live = fill(circle_sdf(p, vec2(0.840, 0.896), 0.011));
	float ctrl_min = stroke(chamfer(p, vec2(0.878, 0.896), vec2(0.024, 0.022), 0.004), 0.0022);
	float ctrl_max = stroke(chamfer(p, vec2(0.912, 0.896), vec2(0.024, 0.022), 0.004), 0.0022);
	float ctrl_cls = fill(chamfer(p, vec2(0.946, 0.896), vec2(0.024, 0.022), 0.004));
	ink += ctrl_live * mix(BUILD, LOSS, interrupted) * (0.65 + 0.35 * sin(TIME * 7.0));
	ink += (ctrl_min + ctrl_max) * vec3(0.32, 0.65, 0.78) * 0.65;
	ink += ctrl_cls * mix(vec3(0.45, 0.32, 0.65), LOSS, interrupted) * 0.65;

	// Corner anchor nodes
	for (int cy = 0; cy < 2; cy++) {
		for (int cx = 0; cx < 2; cx++) {
			vec2 corner_p = vec2(cx == 0 ? 0.025 : 0.975, cy == 0 ? 0.030 : 0.970);
			ink += fill(circle_sdf(p, corner_p, 0.0055)) * BUILD * 0.55;
		}
	}

	ink += meter(p, 0.625, printed, 0.0, BUILD);
	ink += meter(p, 0.365, received, pending, LINK);

	// Calibrated oscilloscope trace box with rulers & stochastic distribution noise
	float in_scope = fill(trace_box);
	ink += stroke(trace_box, 0.0026) * link_tint * 0.48;
	vec2 sp = (p - vec2(0.130, 0.128)) / vec2(0.770, 0.172);
	vec2 grid = abs(fract(sp * vec2(10.0, 4.0) + 0.5) - 0.5);
	float g_lines = max(1.0 - smoothstep(0.015, 0.045, grid.x), 1.0 - smoothstep(0.015, 0.045, grid.y));
	float zero_axis = (1.0 - smoothstep(0.0012, 0.0032, abs(sp.y - 0.5))) * step(0.4, fract(sp.x * 28.0));
	// Ruler ticks along left and bottom of scope
	float x_ticks = (1.0 - smoothstep(0.018, 0.055, abs(fract(sp.x * 20.0) - 0.5))) * step(sp.y, 0.09);
	float y_ticks = (1.0 - smoothstep(0.018, 0.055, abs(fract(sp.y * 8.0) - 0.5))) * step(sp.x, 0.025);

	float t_quant = floor(TIME * 28.0);
	float x_coord = sp.x * 64.0 - TIME * 7.2;
	float therm = gauss_noise(x_coord * 2.2, t_quant * 0.13) * 0.075;
	float pink = (vnoise1(x_coord * 0.55) - 0.5) * 0.14 + (vnoise1(x_coord * 1.4) - 0.5) * 0.08;
	float spike_cell = floor(x_coord * 1.7 + t_quant * 0.07);
	float spike = step(0.91, hash11(spike_cell * 7.13)) * (hash11(spike_cell * 13.7) - 0.5) * 0.42;
	float mod_env = 0.48 + 0.52 * vnoise1(sp.x * 9.0 + TIME * 2.3);
	float sig = (sin(x_coord * 3.1) * 0.18 + sin(x_coord * 7.3 + 1.1) * 0.09) * mod_env;
	float burst_fault = (fault + interrupted * 0.38) * gauss_noise(x_coord * 3.8, t_quant * 0.37) * 0.45;
	float drop_mask = 1.0 - interrupted * step(0.55, sp.x) * (1.0 - step(0.76, sp.x));
	float y_val = 0.5 + (carrier * (sig + pink) + therm + spike * (0.35 + carrier + fault) + burst_fault) * drop_mask;
	float trace_a = 1.0 - smoothstep(0.012, 0.036, abs(sp.y - clamp(y_val, 0.06, 0.94)));
	float y_val_b = 0.5 + (therm * 0.6 - pink * 0.5 * carrier + burst_fault * 0.4) * drop_mask;
	float trace_b = 1.0 - smoothstep(0.008, 0.026, abs(sp.y - clamp(y_val_b, 0.06, 0.94)));
	// Sweep cursor
	float sweep_x = fract(TIME * 0.34);
	float sweep_line = (1.0 - smoothstep(0.002, 0.007, abs(sp.x - sweep_x))) * 0.38;
	float scan = sin(p.y * 420.0) * 0.009;
	float noise_bar = pow(max(sin(p.y * 112.0 + TIME * 45.0), 0.0), 18.0) * fault;

	ink += in_scope * (link_tint * (g_lines * 0.11 + zero_axis * 0.22 + (x_ticks + y_ticks) * 0.42 + sweep_line)
		+ link_tint * trace_a * (0.45 + 0.65 * carrier + 0.45 * interrupted)
		+ BUILD * trace_b * 0.38
		+ LOSS * noise_bar * 0.42);

	ALBEDO = mix(vec3(0.010, 0.011, 0.019), vec3(0.004, 0.005, 0.010), fill(outer_frame));
	METALLIC = 0.28;
	ROUGHNESS = 0.26;
	SPECULAR = 0.34;
	EMISSION = ink * (1.0 + scan);
}
