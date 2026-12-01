shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// =============================================================================
// Rooftop Parkour // Police Car Emergency Siren Strobe Shader
// Supports standard Red combat cruiser mode (is_blue_mode = 0.0) and
// Target Blue cruiser mode (is_blue_mode = 1.0), with double-pulse LED strobe
// cadence and lightweight volumetric halo falloff (no shadow lights required).
// =============================================================================

uniform vec4 red_color  : source_color = vec4(1.0, 0.07, 0.05, 1.0);
uniform vec4 blue_color : source_color = vec4(0.08, 0.52, 1.0, 1.0);
uniform vec4 hot_core   : source_color = vec4(1.0, 0.96, 0.92, 1.0);

uniform float is_blue_mode : hint_range(0.0, 1.0) = 0.0;
uniform float strobe_hz : hint_range(0.5, 10.0) = 2.6;
uniform float phase_offset : hint_range(0.0, 1.0) = 0.0;
uniform float energy : hint_range(0.0, 8.0) = 3.2;
uniform float halo_mode : hint_range(0.0, 1.0) = 0.0; // 0 = solid LED lens, 1 = soft volumetric glow shell

void fragment() {
	float cyc = fract(TIME * strobe_hz + phase_offset);

	// Realistic emergency LED double-strobe pulse:
	// two crisp high-intensity flashes followed by a brief dark trough
	float pulse_a = smoothstep(0.02, 0.08, cyc) * (1.0 - smoothstep(0.14, 0.22, cyc));
	float pulse_b = smoothstep(0.24, 0.30, cyc) * (1.0 - smoothstep(0.38, 0.48, cyc));
	float strobe = clamp(0.18 + (pulse_a + pulse_b) * 1.15, 0.0, 1.35);

	vec3 base_col = mix(red_color.rgb, blue_color.rgb, is_blue_mode);
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));

	vec3 out_col;
	if (halo_mode > 0.5) {
		// Soft radial glow halo around the siren bar/underbody (additive)
		float radial = pow(clamp(ndotv, 0.0, 1.0), 2.2);
		float edge_uv = 1.0 - clamp(length((UV - vec2(0.5)) * 2.0), 0.0, 1.0);
		float glow = radial * mix(0.65, 1.0, edge_uv);
		out_col = mix(base_col, hot_core.rgb, 0.22 * strobe) * glow * strobe * energy * 0.55;
	} else {
		// Crisp LED diode bar with hot center core during peak flash
		float core_mask = smoothstep(0.55, 0.98, ndotv) * smoothstep(0.55, 1.25, strobe);
		out_col = mix(base_col, hot_core.rgb, core_mask * 0.65) * strobe * energy;
	}

	ALBEDO = out_col;
	ALPHA = 1.0;
}
