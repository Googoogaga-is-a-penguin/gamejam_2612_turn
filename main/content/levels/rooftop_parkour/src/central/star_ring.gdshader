shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// V5 High-Altitude Interlocking Astrolabe Holographic Star-Ring Shader
// UV.x = circumferential angle [0..1], UV.y = cross-section ribbon [0..1]
// COLOR.rgb = primary tint, COLOR.a = phase & ring variant seed

uniform vec3 u_secondary : source_color = vec3(1.0, 0.78, 0.42);
uniform float u_energy : hint_range(0.2, 8.0) = 2.6;
uniform float u_speed = 0.22;
uniform float u_ticks = 72.0;

varying vec2 v_uv;
varying vec4 v_col;

void vertex() {
	v_uv = UV;
	v_col = COLOR;
}

void fragment() {
	float u = v_uv.x;
	float v = v_uv.y;
	float dir = (v_col.a > 0.5) ? -1.0 : 1.0;
	float phase = v_col.a * 6.2831853;

	// Segmented astrolabe broken-arc mask (4 major arcs with precision calibration gaps)
	float arc_cycle = fract(u * 4.0 + phase * 0.15 + TIME * u_speed * 0.08 * dir);
	float arc_mask = smoothstep(0.025, 0.055, arc_cycle) * (1.0 - smoothstep(0.915, 0.955, arc_cycle));
	// Thin bridge filament across the gap so the silhouette stays continuous at km range
	float gap_filament = smoothstep(0.18, 0.0, abs(v - 0.5));
	float seg_alpha = mix(gap_filament * 0.45, 1.0, arc_mask);

	// Cross-section profile: bright twin rails + central plasma core + fine degree ticks
	float center_core = exp(-pow((v - 0.5) * 5.2, 2.0));
	float rail_outer = exp(-pow((abs(v - 0.5) - 0.36) * 16.0, 2.0));
	float tick_wave = step(0.52, fract(u * u_ticks));
	float major_tick = step(0.84, fract(u * (u_ticks / 6.0)));
	float tick_band = smoothstep(0.14, 0.34, abs(v - 0.5)) * (1.0 - smoothstep(0.42, 0.49, abs(v - 0.5)));
	float ticks = tick_band * (tick_wave * 0.55 + major_tick * 0.85);

	// Travelling harmonic energy pulses racing around the star-ring
	float flow1 = pow(0.5 + 0.5 * sin((u * 3.0 - TIME * u_speed * dir) * 6.2831853 + phase), 4.0);
	float flow2 = pow(0.5 + 0.5 * sin((u * 7.0 + TIME * u_speed * 1.6 * dir) * 6.2831853), 6.0);
	float scan = 0.85 + 0.15 * sin(u * 240.0 - TIME * 4.0 * dir);

	float profile = center_core * 0.95 + rail_outer * 1.15 + ticks * 0.75;
	float fresnel = 0.65 + 0.55 * pow(1.0 - abs(dot(NORMAL, VIEW)), 1.6);

	vec3 col = mix(v_col.rgb, u_secondary, rail_outer * 0.42 + flow2 * 0.45 + major_tick * 0.35);
	float lum = (0.72 + 0.95 * flow1 + 0.55 * flow2) * scan * fresnel;

	ALBEDO = col * u_energy * profile * lum * seg_alpha;
	ALPHA = clamp(profile * seg_alpha * 0.92, 0.0, 1.0);
}
