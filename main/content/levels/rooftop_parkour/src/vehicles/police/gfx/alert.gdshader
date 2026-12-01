shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// Emergency light lens / underbody strobe panel.
// Colour, on/off and the timing phase are driven from GDScript so the same
// material can serve the red patrol car and the blue target car.
// pattern: 0 = double flash, 1 = single long flash.

uniform vec3 alert_color : source_color = vec3(1.0, 0.055, 0.035);
uniform float alert_on : hint_range(0.0, 1.0) = 1.0;
uniform float intensity : hint_range(0.0, 24.0) = 7.0;
uniform float pattern : hint_range(0.0, 1.0) = 0.0;
uniform float alert_time = 0.0;
uniform float rate = 1.0;
uniform float phase = 0.0;
uniform float led_density = 20.0;
uniform float edge_hot : hint_range(0.0, 1.0) = 0.05;

varying vec2 lens_uv;

float pulse_train(float t) {
	float c = fract(t);
	float p1 = smoothstep(0.0, 0.028, c) * (1.0 - smoothstep(0.075, 0.135, c));
	float p2 = smoothstep(0.190, 0.218, c) * (1.0 - smoothstep(0.275, 0.335, c));
	float single = smoothstep(0.0, 0.05, c) * (1.0 - smoothstep(0.23, 0.34, c));
	return mix(max(p1, p2), single, step(0.5, pattern));
}

void vertex() {
	lens_uv = UV;
}

void fragment() {
	float p = pulse_train(alert_time * rate + phase);
	float led = 1.0;
	if (led_density > 0.5) {
		vec2 cell = fract(lens_uv * vec2(led_density, max(led_density * 0.32, 1.0))) - 0.5;
		led = mix(0.20, 1.0, smoothstep(0.46, 0.30, length(cell)));
	}
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec3 hot = mix(alert_color, vec3(1.0), p * edge_hot);
	vec3 col = hot * (0.035 + (0.055 + p) * intensity) * led;
	col *= 1.0 + rim * 0.55;
	ALBEDO = col * alert_on;
}
