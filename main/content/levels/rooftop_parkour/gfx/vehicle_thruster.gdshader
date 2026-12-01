shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// =============================================================================
// Rooftop Parkour // Hover Vehicle Thruster Plume Shader
// Inspired by Vesper's coaxial 3-layer thruster shader (inner core, shock-diamond
// middle sheath, soft outer halo), extended with:
//   plume_mode = 0 : coaxial cone / cylindrical jet (sedan_normal orange pods,
//                    cargo_truck giant cylinders, police_car rear afterburner)
//   plume_mode = 1 : annular / triangular ring plasma curtain (sedan_luxury
//                    triangular ring, police_car bottom hover ring)
// Compatible with both forward_plus and gl_compatibility renderers.
// =============================================================================

uniform vec4 outer_color : source_color = vec4(0.85, 0.16, 0.02, 1.0); // outer halo
uniform vec4 mid_color   : source_color = vec4(1.00, 0.42, 0.06, 1.0); // middle sheath
uniform vec4 core_color  : source_color = vec4(1.00, 0.92, 0.72, 1.0); // inner hot core

uniform int plume_mode = 0; // 0 = coaxial jet, 1 = annular/triangular ring
uniform float energy : hint_range(0.0, 5.0) = 1.35;
uniform float intensity : hint_range(0.0, 3.0) = 1.0;
uniform float flicker_speed : hint_range(1.0, 40.0) = 19.0;
uniform float seed = 0.0;
uniform float length_power : hint_range(0.3, 4.0) = 1.55;
uniform float boost : hint_range(0.0, 1.5) = 0.25;
uniform float ring_wave_freq : hint_range(1.0, 24.0) = 6.0;
uniform float shock_freq : hint_range(4.0, 40.0) = 18.0;

void fragment() {
	// UV.y: 0 at nozzle exit -> 1 at tail tip
	float along = clamp(1.0 - UV.y, 0.0, 1.0);
	float t = TIME;

	// Multi-frequency organic burn flicker (always alive even at hover idle)
	float fl = 0.78
		+ 0.12 * sin(t * flicker_speed * 1.00 + seed * 37.0)
		+ 0.08 * sin(t * flicker_speed * 1.71 + seed * 13.0 + 1.4)
		+ 0.05 * sin(t * flicker_speed * 0.53 + seed * 29.0 + 3.9)
		+ 0.03 * sin(t * flicker_speed * 3.17 + seed * 7.0);

	// Travelling shock diamonds & turbulent plasma ripples along the jet
	float dspeed = (3.2 + flicker_speed * 0.14) * (1.0 + 1.4 * boost);
	float shock = sin(UV.y * shock_freq - t * dspeed + seed * 5.0)
		+ 0.55 * sin(UV.y * (shock_freq * 2.15) + t * dspeed * 1.25 + seed * 11.0)
		+ 0.30 * sin(UV.y * (shock_freq * 3.70) - t * dspeed * 2.05 + seed * 17.0);
	float turb = 0.55 + 0.45 * shock * 0.32;

	// View-angle volumetric core falloff so 3D cones/cylinders look full from any angle
	float view_dot = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float ay = clamp(along * mix(1.0, 0.76, clamp(boost, 0.0, 1.0)), 0.0, 1.0);
	float bright = 0.88 + 0.48 * boost + 0.18 * boost * fl;

	vec3 layer = vec3(0.0);
	float tail_fade = pow(smoothstep(0.0, 0.22, along), mix(length_power * 0.48, 0.52, clamp(boost, 0.0, 1.0)));

	if (plume_mode == 1) {
		// Annular / triangular ring plasma curtain:
		// UV.x wraps around the closed ring (0..1), UV.y runs from emitter ring (0) to exhaust tip (1)
		float angle = UV.x * 6.2831853;
		float az_wave = 0.72
			+ 0.18 * sin(angle * ring_wave_freq - t * (4.5 + boost * 3.0) + seed * 9.0)
			+ 0.10 * sin(angle * (ring_wave_freq * 2.0) + t * 6.8 + UV.y * 10.0);

		float nozzle_core = smoothstep(0.58, 0.98, ay);
		float mid_band = smoothstep(0.16, 0.92, ay) * (0.65 + 0.35 * turb);
		float outer_band = pow(clamp(ay, 0.0, 1.0), length_power * 0.75);

		// Soft grazing boost so the plasma curtain reads crisply from side & below
		float rim_vis = mix(0.68, 1.15, clamp(view_dot + 0.35, 0.0, 1.0));
		layer = (core_color.rgb * nozzle_core * 1.15
			+ mid_color.rgb * mid_band * az_wave
			+ outer_color.rgb * outer_band * 0.85) * rim_vis;
	} else {
		// Coaxial 3-layer jet (cone / cylinder):
		// Combine UV-based radial profile with view-angle fullness for true 3D volume
		float pinch = 1.0 + 0.08 * sin(UV.y * 14.0 + t * dspeed * 0.85 + seed * 23.0);
		float rr = clamp(pow(view_dot, 0.65) * pinch, 0.0, 1.0);

		float core_x = smoothstep(0.66, 0.96, rr);
		float core_y = smoothstep(0.38, 0.96, ay);
		float core_amt = core_x * core_y;

		float sheath_x = smoothstep(0.28, 0.82, rr) * (1.0 - smoothstep(0.84, 0.99, rr));
		float sheath_y = smoothstep(0.06, 1.0, ay);
		float sheath_amt = sheath_x * sheath_y;

		float halo_x = smoothstep(0.02, 0.62, rr);
		float halo_y = smoothstep(0.02, 1.0, ay) * pow(clamp(ay, 0.0, 1.0), length_power * 0.85);
		float halo_amt = halo_x * halo_y;

		// Subtle shock-diamond rings right down the core
		float diamond = smoothstep(0.45, 0.95, sin(UV.y * shock_freq - t * dspeed) * 0.5 + 0.5) * core_y * core_x;

		layer = core_color.rgb * (core_amt + diamond * 0.45)
			+ mid_color.rgb * sheath_amt * turb
			+ outer_color.rgb * halo_amt * 0.85;
	}

	// Softly taper nozzle root (tiny 3% feather) so geometry never hard-clips
	float root_fade = smoothstep(0.0, 0.04, UV.y);

	ALBEDO = layer * fl * bright * tail_fade * mix(0.85, 1.0, root_fade) * energy * intensity;
	ALPHA = 1.0;
}
