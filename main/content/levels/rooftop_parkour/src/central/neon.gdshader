shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back, shadows_disabled, fog_disabled;

// V5 Dynamic Flowing Neon Energy Conduit & Architectural Strip Shader
// Vertex COLOR.rgb = HDR tint, COLOR.a = progressive helical/spatial phase (0..1)
// Drives smooth upward-racing energy waves along the +-180 deg double-helix rails!

uniform float u_intensity : hint_range(0.0, 3.0) = 1.0;

varying vec3 v_local;
varying vec4 v_col;

void vertex() {
	v_local = VERTEX;
	v_col = COLOR;
}

void fragment() {
	float phase = v_col.a * 6.2831853;
	// Smooth upward-travelling harmonic energy wave along tower height & helical phase
	float wave_primary = 0.78 + 0.22 * sin(v_local.y * 0.055 - TIME * 2.6 + phase);
	float surge = pow(0.5 + 0.5 * sin(v_local.y * 0.032 - TIME * 1.85 + phase), 6.0);
	float fine_scan = 0.92 + 0.08 * sin(v_local.y * 6.0 - TIME * 4.5 + phase);

	vec3 core_boost = mix(v_col.rgb, vec3(1.0, 0.98, 1.0), surge * 0.38);
	float energy = (1.42 * wave_primary * fine_scan + 0.85 * surge + 0.22) * u_intensity;

	ALBEDO = core_boost * energy;
}
