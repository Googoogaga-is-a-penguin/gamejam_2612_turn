shader_type spatial;
// Orange-red hover-thruster plume.  One additive material renders the stacked
// core / sheath / halo of a cone mesh from a single radial+axial profile:
//   UV.y = 0 at the nozzle -> 1 at the tail tip
//   UV.x wraps around; 0.5 is the facing centre, 0/1 the silhouette seam.
// Multi-frequency flicker + travelling shock diamonds keep the flame boiling
// even at idle; `power` and `boost` only stretch / brighten the same palette.

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 core_color : source_color = vec3(1.0, 0.93, 0.66);
uniform vec3 sheath_color : source_color = vec3(1.0, 0.48, 0.10);
uniform vec3 outer_color : source_color = vec3(0.82, 0.16, 0.02);
uniform float energy = 1.7;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;
uniform float power : hint_range(0.0, 1.0) = 0.55;
uniform float boost : hint_range(0.0, 1.0) = 0.0;
uniform float flicker_speed = 21.0;
uniform float seed = 0.0;
uniform float length_power : hint_range(0.3, 4.0) = 1.5;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + 1.0), f.x), f.y);
}

void fragment() {
	float across = 1.0 - abs(UV.x - 0.5) * 2.0;
	float rr = clamp(across, 0.0, 1.0);
	float along = clamp(1.0 - UV.y, 0.0, 1.0);   // 1 at nozzle, 0 at tip
	float t = TIME;

	// broad multi-frequency flicker, never fully dies
	float fl = 0.78
		+ 0.13 * sin(t * flicker_speed + seed * 41.0)
		+ 0.08 * sin(t * flicker_speed * 1.71 + seed * 13.0 + 1.7)
		+ 0.05 * sin(t * flicker_speed * 0.47 + seed * 29.0 + 4.2)
		+ 0.04 * sin(t * flicker_speed * 3.07 + seed * 7.0);

	// travelling shock diamonds / turbulence rolls
	float dspeed = 9.0 + flicker_speed * 0.22 + boost * 8.0;
	float shock = sin(UV.y * 26.0 - t * dspeed + seed * 5.0)
		+ 0.62 * sin(UV.y * 54.0 + t * dspeed * 1.31 + seed * 11.0)
		+ 0.30 * sin(UV.y * 91.0 - t * dspeed * 2.07 + seed * 17.0);
	float turb = 0.52 + 0.30 * shock;
	// width undulation as the plume streams
	float pinch = 1.0 + 0.10 * sin(UV.y * 15.0 + t * dspeed * 0.85 + seed * 23.0);
	rr = clamp(rr * pinch, 0.0, 1.0);

	float ay = clamp(along * mix(1.0, 0.70, boost), 0.0, 1.0);
	float bright = (0.72 + 0.45 * power + 0.35 * boost) * mix(0.55, 1.0, power);

	// layer masks
	float core_x = smoothstep(0.78, 0.97, rr);
	float core_y = smoothstep(0.38, 0.94, ay);
	float core_amt = core_x * core_y;

	float sheath_x = smoothstep(0.42, 0.82, rr) * (1.0 - smoothstep(0.82, 0.97, rr));
	float sheath_y = smoothstep(0.05, 1.0, ay);
	float sheath_amt = sheath_x * sheath_y * turb;

	float halo_x = smoothstep(0.02, 0.58, rr) * (1.0 - smoothstep(0.58, 0.93, rr));
	float halo_y = smoothstep(0.02, 1.0, ay) * pow(clamp(ay, 0.0, 1.0), length_power * 0.85);
	float halo_amt = halo_x * halo_y;

	// ragged, boiling silhouette: erode the sheath/halo with a travelling mask
	float edge_n = vnoise(vec2(UV.x * 15.0 + seed * 9.0, UV.y * 5.0 - t * 3.4));
	float ragged = smoothstep(0.06, 0.42, rr + (edge_n - 0.5) * 0.42);
	vec3 layer = core_color * core_amt * 1.45
		+ (sheath_color * sheath_amt * 1.10 + outer_color * halo_amt) * ragged;

	float tail_fade = pow(smoothstep(0.0, 0.16, along), mix(length_power * 0.42, 0.55, boost));
	// hard-cut flicker at the very tip to avoid a frozen point
	tail_fade *= 0.7 + 0.3 * vnoise(vec2(UV.x * 6.0 + seed, UV.y * 9.0 - t * 6.0));

	ALBEDO = layer * fl * bright * tail_fade * energy * intensity;
	ALPHA = 1.0;
}
