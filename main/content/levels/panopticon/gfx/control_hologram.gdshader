shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform int channel = 0;
uniform float armed = 0.0;
uniform float emergency = 0.0;
uniform float override_mode = 0.0;
uniform float recall = 0.0;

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
	float s = vnoise1(x + t_seed * 17.1)
		+ vnoise1(x * 2.19 - t_seed * 28.7 + 9.3)
		+ vnoise1(x * 4.57 + t_seed * 41.3 + 4.1);
	return (s / 3.0 - 0.5) * 2.0;
}

float stroke(float d, float width) {
	return 1.0 - smoothstep(width, width + max(0.0011, fwidth(d)), abs(d));
}

float rect(vec2 p, vec2 lo, vec2 hi) {
	vec2 inside = step(lo, p) * (1.0 - step(hi, p));
	return inside.x * inside.y;
}

void fragment() {
	vec2 p = FRONT_FACING ? UV : vec2(1.0 - UV.x, UV.y);
	vec2 inset = min(p, 1.0 - p);
	float corner = inset.x * 1.26 + inset.y;
	float crop = smoothstep(0.088, 0.095, corner) * step(0.010, min(inset.x, inset.y));
	// Double chamfered holographic OS window border
	float trim = stroke(min(inset.x, inset.y) - 0.020, 0.0016) * step(0.091, corner);
	trim += stroke(min(inset.x, inset.y) - 0.032, 0.0009) * step(0.098, corner) * 0.65;
	trim += stroke(corner - 0.099, 0.0022) * (1.0 - step(0.080, min(inset.x, inset.y)));
	// Top title bar + bottom footer bar
	float top_bar = stroke(p.y - 0.875, 0.0014) * rect(p, vec2(0.045, 0.10), vec2(0.955, 0.94));
	float row = stroke(p.y - 0.175, 0.0012) * rect(p, vec2(0.045, 0.10), vec2(0.955, 0.94));
	// Window control nodes (top-right)
	float ctrl_dots = 0.0;
	for (int k = 0; k < 3; k++) {
		vec2 dc = vec2(0.855 + float(k) * 0.034, 0.922);
		ctrl_dots += 1.0 - smoothstep(0.006, 0.009, length(p - dc));
	}
	float grid = (stroke(fract(p.x * 24.0) - 0.5, 0.015) + stroke(fract(p.y * 16.0) - 0.5, 0.016)) * 0.09;
	float highlight = 0.0;
	float secondary = 0.0;
	float backing = 0.17;
	float sweep = exp(-abs(p.y - fract(TIME * 0.18)) * 136.0);

	if (channel == 0) {
		vec2 d = (p - vec2(0.50, 0.525)) * vec2(1.56, 1.06);
		float radius = length(d);
		float angle = atan(d.y, d.x);
		float dial = fract(angle * 10.18);
		highlight += stroke(radius - 0.300, 0.0022) * step(0.28, fract(angle * 2.546 + TIME * 0.14));
		highlight += stroke(radius - 0.269, 0.0015) * step(0.64, dial);
		highlight += stroke(radius - 0.185, 0.0011) * step(0.50, fract(angle * 7.64));
		secondary = stroke(radius - 0.352, 0.0018) * step(0.86, dial);
		secondary += stroke(radius - 0.322, 0.0013) * step(0.80, fract(angle * 1.91 - TIME * 0.19));
		// Radial tick marks & crosshair axes
		vec2 a = abs(d);
		highlight += stroke(a.x - 0.356, 0.0022) * (1.0 - step(0.036, a.y));
		highlight += stroke(a.y - 0.356, 0.0022) * (1.0 - step(0.036, a.x));
		secondary += (stroke(a.x, 0.0009) + stroke(a.y, 0.0009)) * step(0.16, radius) * step(radius, 0.36) * 0.45;
		backing = mix(0.025, 0.125, smoothstep(0.22, 0.36, radius));
		grid *= smoothstep(0.20, 0.35, radius);
		sweep *= smoothstep(0.20, 0.37, radius);
	} else if (channel == 1) {
		float x = (p.x - 0.085) / 0.83;
		float band = floor((p.y - 0.27) / 0.132);
		float sample_y = fract((p.y - 0.27) / 0.132);
		float jit = gauss(band * 11.3, floor(TIME * 12.0)) * 0.022;
		float remaining = clamp(0.88 - armed * (0.48 + band * 0.06) - override_mode * 0.12 + jit, 0.05, 0.98);
		float bars = rect(p, vec2(0.085, 0.270), vec2(0.915, 0.790))
			* step(0.20, sample_y) * (1.0 - step(0.52, sample_y)) * step(fract(x * 25.0), 0.64);
		highlight += bars * step(x, remaining);
		secondary += bars * 0.24;
		secondary += 0.60 * stroke(x - remaining, 0.0024) * rect(p, vec2(0.085, 0.25), vec2(0.915, 0.81));
		// Calibrated ruler ticks below each meter
		float ruler = rect(p, vec2(0.085, 0.23), vec2(0.915, 0.26)) * step(0.82, fract(x * 10.0));
		secondary += ruler * 0.75;
	} else {
		float x = (p.x - 0.075) / 0.85;
		float chart = rect(p, vec2(0.075, 0.24), vec2(0.925, 0.80));
		float t = TIME;
		float tq = floor(t * 24.0);
		float n1 = gauss(x * 38.0 - t * 6.5, tq * 0.17) * (0.026 + armed * 0.032);
		float n2 = gauss(x * 52.0 + t * 4.2, tq * 0.29) * 0.020;
		float spike = step(0.93, hash11(floor(x * 42.0 - t * 6.0 + tq * 0.07)))
			* (hash11(floor(x * 89.0)) - 0.5) * (0.045 + armed * 0.055);
		float mod_env = 0.55 + 0.45 * vnoise1(x * 7.0 + t * 1.4);
		float carrier_sig = (sin(x * 22.0 - t * 3.8 + armed * sin(x * 16.0 - t * 4.0)) * 0.022
			+ 0.011 * (vnoise1(x * 14.0 - t * 2.5) - 0.5)) * mod_env;
		float signal_y = 0.43 + carrier_sig + n1 + spike;
		highlight = stroke(p.y - signal_y, 0.0032) * chart;
		float secondary_y = mix(0.64 + 0.018 * (vnoise1(x * 18.0 + t * 2.8) - 0.5) + n2,
			signal_y + 0.012, recall);
		secondary = (stroke(p.y - secondary_y, 0.0027)
			+ 0.85 * stroke(x - fract(t * 0.32), 0.0022)) * chart;
		// Axis ticks & dashed reference baseline
		float zero_ref = stroke(p.y - 0.52, 0.0012) * chart * step(0.45, fract(x * 24.0));
		float x_ticks = rect(p, vec2(0.075, 0.24), vec2(0.925, 0.262)) * step(0.84, fract(x * 10.0));
		float y_ticks = rect(p, vec2(0.075, 0.24), vec2(0.095, 0.80)) * step(0.84, fract((p.y - 0.24) / 0.56 * 8.0));
		secondary += (zero_ref * 0.45 + x_ticks * 0.8 + y_ticks * 0.8);
	}
	vec3 ice = vec3(0.14, 0.72, 1.10);
	vec3 hot = mix(vec3(0.27, 0.92, 1.19), vec3(1.70, 0.30, 0.069), max(armed, override_mode));
	hot = mix(hot, vec3(0.84, 1.11, 1.52), recall * 0.71);
	vec3 accent = mix(vec3(0.48, 0.36, 1.06), vec3(1.27, 0.66, 0.21), max(armed, override_mode));
	ALBEDO = vec3(0.025, 0.103, 0.158) + ice * (trim * 0.95 + grid + 0.55 * (row + top_bar) + ctrl_dots * 0.85 + sweep * 0.22)
		+ hot * highlight + accent * secondary * 0.79;
	ALPHA = crop * clamp(backing + trim * 0.72 + grid + (row + top_bar) * 0.35 + ctrl_dots * 0.6 + highlight * 0.90 + secondary * 0.56 + sweep * 0.13, 0.0, 0.93);
	if (channel == 3) {
		p = UV;
		float fan = smoothstep(0.0, 0.42, inset.x) * (1.0 - smoothstep(0.40, 1.0, p.y));
		float rays = 0.62 + 0.38 * sin(p.x * 39.0 + p.y * 6.0 - TIME * 1.9);
		ALBEDO = vec3(0.081, 0.58, 0.96);
		ALPHA = fan * (0.070 + rays * 0.14);
	}
	if (emergency > 0.5) {
		float pulse = 0.76 + 0.24 * sin(TIME * 5.0);
		if (channel == 3) {
			ALBEDO = vec3(1.8, 0.035, 0.014) * pulse;
			ALPHA *= 1.16;
		} else {
			float rail = trim * 0.9 + top_bar * 0.65;
			float band = rect(p, vec2(0.05, 0.11), vec2(0.95, 0.18));
			float hatch = smoothstep(0.40, 0.54, fract(p.x * 25.0 - p.y * 13.0 - TIME * 0.5));
			float scan = exp(-abs(p.y - fract(TIME * 0.32)) * 57.0);
			ALBEDO = vec3(0.19, 0.012, 0.008) + vec3(2.15, 0.046, 0.021) * pulse
				* (rail + band * hatch * 0.57 + scan * 0.30 + grid * 0.8 + highlight * 0.13);
			ALPHA = crop * clamp(0.49 + rail * 0.38 + band * 0.20 + scan * 0.12, 0.0, 0.94);
		}
	}
}
