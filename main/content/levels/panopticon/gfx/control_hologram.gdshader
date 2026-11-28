shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform int channel = 0;
uniform float armed = 0.0;
uniform float override_mode = 0.0;
uniform float recall = 0.0;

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
	float crop = smoothstep(0.090, 0.096, corner) * step(0.010, min(inset.x, inset.y));
	float trim = stroke(min(inset.x, inset.y) - 0.020, 0.0014) * step(0.091, corner);
	trim += stroke(corner - 0.099, 0.0022) * (1.0 - step(0.080, min(inset.x, inset.y)));
	float grid = (stroke(fract(p.x * 32.0) - 0.5, 0.015) + stroke(fract(p.y * 21.0) - 0.5, 0.016)) * 0.075;
	float row = stroke(p.y - 0.233, 0.0011) * rect(p, vec2(0.065, 0.10), vec2(0.935, 0.89));
	float highlight = 0.0;
	float secondary = 0.0;
	float backing = 0.16;
	float sweep = exp(-abs(p.y - fract(TIME * 0.18)) * 136.0);
	if (channel == 0) {
		vec2 d = (p - vec2(0.50, 0.432)) * vec2(1.58, 1.06);
		float radius = length(d);
		float angle = atan(d.y, d.x);
		float dial = fract(angle * 10.18);
		highlight += stroke(radius - 0.300, 0.0020) * step(0.28, fract(angle * 2.546 + TIME * 0.14));
		highlight += stroke(radius - 0.269, 0.0014) * step(0.64, dial);
		secondary = stroke(radius - 0.349, 0.0018) * step(0.88, dial);
		secondary += stroke(radius - 0.320, 0.0012) * step(0.82, fract(angle * 1.91 - TIME * 0.19));
		vec2 a = abs(d);
		highlight += stroke(a.x - 0.352, 0.002) * (1.0 - step(0.031, a.y));
		highlight += stroke(a.y - 0.350, 0.002) * (1.0 - step(0.031, a.x));
		backing = mix(0.018, 0.105, smoothstep(0.23, 0.36, radius));
		grid *= smoothstep(0.23, 0.34, radius);
		sweep *= smoothstep(0.20, 0.37, radius);
		row *= smoothstep(0.22, 0.34, radius);
	} else if (channel == 1) {
		float x = (p.x - 0.082) / 0.83;
		float band = floor((p.y - 0.35) / 0.112);
		float sample_y = fract((p.y - 0.35) / 0.112);
		float remaining = 0.90 - armed * (0.49 + band * 0.06) - override_mode * 0.12;
		float bars = rect(p, vec2(0.082, 0.350), vec2(0.912, 0.685))
			* step(0.19, sample_y) * (1.0 - step(0.50, sample_y)) * step(fract(x * 25.0), 0.63);
		highlight += bars * step(x, remaining);
		secondary += bars * 0.24;
		secondary += 0.55 * stroke(x - remaining, 0.0022) * rect(p, vec2(0.082, 0.33), vec2(0.912, 0.70));
	} else {
		float x = (p.x - 0.06) / 0.88;
		float t = TIME;
		float sample = sin(x * 24.0 - t * 3.8 + armed * sin(x * 18.0 - t * 4.0)) + 0.46 * sin(x * 57.0 - t * 1.5);
		float signal_y = 0.445 + sample * (0.027 + armed * 0.026);
		float chart = rect(p, vec2(0.060, 0.27), vec2(0.940, 0.71));
		highlight = stroke(p.y - signal_y, 0.003) * chart;
		float secondary_y = mix(0.618 + 0.020 * sin(x * 41.0 + t * 2.8) + 0.013 * sample,
			signal_y + 0.010, recall);
		secondary = (stroke(p.y - secondary_y, 0.0027)
			+ 0.83 * stroke(x - fract(t * 0.32), 0.002)) * chart;
	}
	vec3 ice = vec3(0.13, 0.69, 1.08);
	vec3 hot = mix(vec3(0.27, 0.92, 1.19), vec3(1.70, 0.30, 0.069), max(armed, override_mode));
	hot = mix(hot, vec3(0.84, 1.11, 1.52), recall * 0.71);
	vec3 accent = mix(vec3(0.48, 0.36, 1.06), vec3(1.27, 0.66, 0.21), max(armed, override_mode));
	ALBEDO = vec3(0.025, 0.103, 0.158) + ice * (trim * 0.91 + grid + 0.48 * row + sweep * 0.22)
		+ hot * highlight + accent * secondary * 0.79;
	ALPHA = crop * clamp(backing + trim * 0.70 + grid + row * 0.30 + highlight * 0.89 + secondary * 0.55 + sweep * 0.13, 0.0, 0.93);
	if (channel == 3) {
		p = UV;
		float fan = smoothstep(0.0, 0.42, inset.x) * (1.0 - smoothstep(0.40, 1.0, p.y));
		float rays = 0.62 + 0.38 * sin(p.x * 39.0 + p.y * 6.0 - TIME * 1.9);
		ALBEDO = vec3(0.081, 0.58, 0.96);
		ALPHA = fan * (0.070 + rays * 0.14);
	}
}
