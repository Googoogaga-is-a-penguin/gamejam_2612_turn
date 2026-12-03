shader_type spatial;
// ============================================================================
//  vehicle_flame — all additive vehicle emission in one pipeline.
//  style 0 = plume cone (sedan / luxury / police / truck share the layer body)
//  style 1 = ring plasma / nozzle throat
//  style 2 = alert strobe (police + traffic)
//  style 3 = traffic placeholder zoned emissive
//  style 4 = soft radial glow (underglow, far glow)
// ============================================================================

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 core_color : source_color = vec3(1.0, 0.93, 0.66);
uniform vec3 sheath_color : source_color = vec3(1.0, 0.48, 0.10);
uniform vec3 outer_color : source_color = vec3(0.82, 0.16, 0.02);
uniform vec3 mid_color : source_color = vec3(0.30, 0.72, 1.0);
uniform vec3 tip_color : source_color = vec3(0.16, 0.48, 1.0);
uniform vec3 col_core : source_color = vec3(1.0, 0.62, 0.22);
uniform vec3 col_tip : source_color = vec3(0.85, 0.12, 0.03);
uniform vec3 outer_col : source_color = vec3(1.0, 0.28, 0.025);
uniform vec3 mid_col : source_color = vec3(1.0, 0.62, 0.16);
uniform vec3 core_col : source_color = vec3(1.0, 0.94, 0.82);
uniform vec3 glow_color : source_color = vec3(0.55, 0.90, 1.0);
uniform vec3 hot_color : source_color = vec3(0.95, 1.0, 1.0);
uniform vec3 edge_col : source_color = vec3(0.10, 0.30, 1.0);
uniform vec3 alert_color : source_color = vec3(1.0, 0.055, 0.035);
uniform vec3 color_a : source_color = vec3(1.0, 0.08, 0.04);
uniform vec3 color_b : source_color = vec3(0.06, 0.22, 1.0);
uniform vec3 color : source_color = vec3(0.25, 0.72, 0.95);
uniform vec3 glow : source_color = vec3(1.0, 0.45, 0.14);

uniform float energy = 2.4;
uniform float intensity : hint_range(0.0, 24.0) = 1.0;
uniform float power : hint_range(0.0, 1.0) = 0.8;
uniform float boost : hint_range(0.0, 1.0) = 0.0;
uniform float engine : hint_range(0.0, 1.0) = 0.6;
uniform float flow_len : hint_range(0.02, 1.5) = 1.0;
uniform float speed = 12.0;
uniform float seed = 0.0;
uniform float length_power : hint_range(0.3, 4.0) = 1.5;
uniform float flicker = 1.0;
uniform float turbulence : hint_range(0.0, 2.0) = 0.65;
uniform float erosion : hint_range(0.0, 1.0) = 0.42;
uniform float alpha_scale = 1.0;
uniform float layer : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_gain : hint_range(0.0, 2.0) = 0.9;
uniform float pulse : hint_range(0.0, 1.0) = 0.08;
uniform float bands : hint_range(1.0, 16.0) = 5.0;
uniform float segment_glow : hint_range(0.0, 1.0) = 0.35;
uniform float alert_on : hint_range(0.0, 1.0) = 1.0;
uniform float pattern : hint_range(0.0, 1.0) = 0.0;
uniform float alert_time = 0.0;
uniform float rate = 1.0;
uniform float phase = 0.0;
uniform float led_density = 20.0;
uniform float edge_hot : hint_range(0.0, 1.0) = 0.05;
uniform float dual : hint_range(0.0, 1.0) = 0.0;
uniform float radial_power : hint_range(0.2, 8.0) = 2.4;
uniform float noise_scale = 7.0;
uniform float flow_speed = 0.45;
uniform float strength = 2.2;
uniform float instance_variation = 0.0;

varying vec3 lp;
varying vec3 v_obj;
varying vec2 plume_uv;
varying vec2 lens_uv;
varying flat float v_inst;

void vertex() {
	VERTEX.z *= flow_len;
	lp = VERTEX;
	v_obj = VERTEX;
	plume_uv = UV;
	lens_uv = UV;
	v_inst = INSTANCE_CUSTOM.a;
}

float pulse_train(float t) {
	float c = fract(t);
	float p1 = smoothstep(0.0, 0.028, c) * (1.0 - smoothstep(0.075, 0.135, c));
	float p2 = smoothstep(0.190, 0.218, c) * (1.0 - smoothstep(0.275, 0.335, c));
	float single = smoothstep(0.0, 0.05, c) * (1.0 - smoothstep(0.23, 0.34, c));
	return mix(max(p1, p2), single, step(0.5, pattern));
}

void fragment() {
	if (style == 0) {
		// -------------------------------------------------------------- plume
		float t = clamp(plume_uv.y, 0.0, 1.0);
		float across = clamp(1.0 - abs(plume_uv.x - 0.5) * 2.0, 0.0, 1.0);
		float tt = TIME * max(speed, 0.001);
		float part = seed * 13.0;

		float n1 = v_noise2(vec2(plume_uv.x * 9.0 + part, t * 5.0 - tt * 0.10));
		float n2 = v_noise2(vec2(plume_uv.x * 21.0 + part * 1.7, t * 12.0 - tt * 0.16));
		float turb = 0.52 + 0.72 * (n1 * 0.62 + n2 * 0.38) * turbulence;

		float shock = 0.5 + 0.5 * sin(t * 24.0 - tt * 0.45 + part);
		float wobble = 1.0 + 0.075 * sin(t * 11.0 - tt * 0.22 + part * 3.0);
		float rr = clamp(across * wobble, 0.0, 1.0);

		float radial = pow(rr, mix(1.55, 4.4, layer));
		float axial = pow(1.0 - t, mix(1.05, 2.35, layer) * length_power);
		float bands_f = 0.84 + 0.16 * sin(t * 34.0 - tt * 0.65 + part * 2.0);
		float body = radial * axial * turb * bands_f * (0.78 + 0.22 * shock);
		body *= smoothstep(0.02, 0.30, across + (n2 - 0.5) * 0.42);
		float hole = smoothstep(0.05, 0.62, 1.0 - rr);
		body *= mix(1.0, hole, 0.78 * (1.0 - layer));
		body += smoothstep(0.32, 0.0, t) * pow(rr, 2.2) * 0.10;
		// Baseline glow: guarantees the plume reads even from above / through a
		// nozzle bell, where the thin layered body is mostly edge-on.
		float base_glow = pow(clamp(1.0 - t, 0.0, 1.0), 1.35)
			* pow(clamp(across, 0.0, 1.0), 1.45) * (0.22 + 0.16 * (1.0 - layer));
		body = max(body - erosion * 0.10 * t, base_glow);

		float fl = 0.80 + 0.12 * sin(tt * 0.17 + part * 41.0)
			+ 0.08 * sin(tt * 0.29 + part * 13.0 + 1.7)
			+ 0.05 * sin(tt * 0.083 + part * 29.0 + 4.2);
		fl *= flicker;

		vec3 c = mix(outer_color, sheath_color, smoothstep(0.0, 0.55, layer));
		c = mix(c, core_color, smoothstep(0.55, 1.0, layer) * smoothstep(0.25, 0.9, across));
		float lit = energy * intensity * (0.55 + 0.55 * power + 0.25 * boost);
		ALBEDO = c * body * fl * lit;
		ALPHA = 1.0;
	} else if (style == 1) {
		// --------------------------------------------------------- plasma ring
		float flow = v_noise2(vec2(lens_uv.x * bands - TIME * speed, lens_uv.y * 2.0 + seed));
		float bands2 = 0.5 + 0.5 * sin(lens_uv.x * TAU * bands + TIME * speed * 2.0 + seed * 6.0);
		vec3 col = mix(edge_col, core_col, clamp(flow * 0.7 + bands2 * 0.5, 0.0, 1.0));
		float seg = 1.0 + segment_glow * (0.5 + 0.5 * sin(lens_uv.x * TAU * 18.0 + TIME * 2.0));
		ALBEDO = col * intensity * (0.30 + 0.70 * power) * (0.55 + 0.75 * flow) * seg;
		ALPHA = 1.0;
	} else if (style == 2) {
		// -------------------------------------------------------------- alert
		float t = alert_time;
		if (t < 0.001) {
			t = TIME;
		}
		float p = pulse_train(t * rate + phase);
		vec3 hue = alert_color;
		if (dual > 0.001) {
			float alt = step(0.0, sin(TIME * 7.0 + lp.x * 1.7));
			hue = mix(color_a, color_b, dual * alt);
		}
		float led = 1.0;
		if (led_density > 0.5) {
			vec2 cell = fract(lens_uv * vec2(led_density, max(led_density * 0.32, 1.0))) - 0.5;
			led = mix(0.20, 1.0, smoothstep(0.46, 0.30, length(cell)));
		}
		float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
		vec3 hot = mix(hue, vec3(1.0), p * edge_hot);
		vec3 col = hot * (0.035 + (0.055 + p) * intensity * max(energy, 0.001)) * led;
		col *= 1.0 + rim * 0.55;
		ALBEDO = col * alert_on;
		ALPHA = 1.0;
	} else if (style == 3) {
		// ------------------------------------------------- traffic placeholder glow
		if (v_obj.y < -2.2) {
			ALBEDO = vec3(1.0, 0.34, 0.06) * energy * mix(0.85, 0.35 + 1.9 * engine, 1.0);
		} else if (v_obj.z < -4.8) {
			ALBEDO = vec3(0.78, 0.90, 1.0) * energy;
		} else if (v_obj.z > 4.8) {
			ALBEDO = vec3(1.0, 0.07, 0.04) * energy;
		} else {
			ALBEDO = vec3(1.0, 0.42, 0.08) * energy;
		}
		ALBEDO *= 1.0 + (v_inst - 0.5) * instance_variation;
		ALPHA = 1.0;
	} else {
		// --------------------------------------------------------- radial glow
		vec2 q = lens_uv * 2.0 - 1.0;
		float r = length(q);
		float mask = pow(clamp(1.0 - r, 0.0, 1.0), radial_power);
		float n = v_noise2(lens_uv * noise_scale + vec2(seed * 3.1, TIME * flow_speed));
		float n2 = v_noise2(lens_uv * (noise_scale * 2.3) - vec2(TIME * flow_speed * 1.7, seed));
		float flick = 0.62 + 0.28 * n + 0.14 * n2;
		vec3 c = mix(glow_color, hot_color, clamp(mask * 0.45, 0.0, 1.0));
		ALBEDO = c * strength * mask * flick;
		ALPHA = clamp(mask, 0.0, 1.0);
	}
}
