shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back, shadows_disabled, fog_disabled;

// V5 Dynamic Flowing Neon Energy Conduit & Architectural Strip Shader
// Vertex COLOR.rgb = HDR tint, COLOR.a = progressive helical/spatial phase (0..1)
// Drives smooth upward-racing energy waves along the +-180 deg double-helix rails!

uniform float u_intensity : hint_range(0.0, 3.0) = 1.0;
uniform bool u_flow = false;

varying vec3 v_local;
varying vec4 v_col;

void vertex() {
	v_local = VERTEX;
	v_col = COLOR;
}

void fragment() {
	ALBEDO = v_col.rgb * (1.42 * u_intensity);
	if (u_flow) {
		// Slow energy travel on the helix conduits. Filter the finer ripple
		// once the rail recedes, so it does not break into bright pixels.
		float phase = v_col.a * 6.2831853;
		float wave = 0.88 + 0.12 * sin(v_local.y * 0.055 - TIME * 2.6 + phase);
		float surge = pow(0.5 + 0.5 * sin(v_local.y * 0.032 - TIME * 1.85 + phase), 6.0);
		float detail = 1.0 - smoothstep(0.06, 0.32, fwidth(v_local.y));
		float fine_scan = 1.0 + 0.035 * detail * sin(v_local.y * 6.0 - TIME * 4.5 + phase);
		vec3 core = mix(v_col.rgb, vec3(1.0, 0.98, 1.0), surge * 0.28);
		ALBEDO = core * ((1.42 * wave * fine_scan + 0.38 * surge + 0.16) * u_intensity);
	}
}
