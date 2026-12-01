// Mirrored light mass below the river surface.
//
// river_mirror.gd builds the upper-city light towers, the central tower and the
// waterfront light bands as boxes reflected through the water plane and stretched
// 2x downward. This shader draws them as an additive, fog-immune set of window
// bands + vertical neon ribs, so the water surface above can blend over them and
// the C roof sees long, unmistakable coloured light columns in the river.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float energy = 1.0;
uniform float metres_per_unit = 0.547;
uniform float ripple = 1.0;
uniform float debug_flat = 0.0;

varying vec3 wpos;
varying vec3 vcol;
varying float vheight;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	// liquid wobble: the reflected columns must never read as straight rulers
	float w = sin(VERTEX.y * 0.021 + TIME * 1.15 + VERTEX.z * 0.015) * 5.0
		+ sin(VERTEX.y * 0.007 - TIME * 0.6 + VERTEX.x * 0.01) * 3.0;
	VERTEX.x += w * ripple;
	VERTEX.z += sin(VERTEX.y * 0.013 + TIME * 0.8 + VERTEX.x * 0.02) * 2.0 * ripple;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcol = COLOR.rgb;
	vheight = COLOR.a;
}

void fragment() {
	vec3 wp = wpos * metres_per_unit;
	// mirrored world y is  y' = -24 - 2*oy  (water y=-8, 2x stretch)
	float oy = max((-wp.y - 24.0) * 0.5, 0.0);
	float floor_h = 5.5;
	float f = oy / floor_h;
	float row = floor(f);
	float win_y = smoothstep(0.18, 0.32, fract(f)) * smoothstep(0.88, 0.70, fract(f));
	float bay = 8.0;
	float bx = wp.x / bay + step(0.5, h12(vec2(row, 2.0))) * 0.37;
	float win_x = smoothstep(0.10, 0.22, abs(fract(bx) - 0.5) * 2.0);
	float lit = step(0.46, h12(vec2(floor(bx), row + floor(wp.z / 11.0) * 3.0)));
	float window = win_y * win_x * lit;

	// vertical neon ribs on the tower faces
	float rib = smoothstep(0.72, 0.96, sin(wp.x * 0.21 + wp.z * 0.17 + row * 0.7) * 0.5 + 0.5);
	// broad vertical streak so the reflection reads as a column, not a wall
	float streak = 0.55 + 0.45 * sin(wp.x * 0.33 + wp.z * 0.07 + TIME * 0.25);

	vec3 c = vcol * (0.16 + 1.35 * window) * streak;
	c += vcol * rib * 0.30;
	// brighter near the waterline, fading with depth
	// reflections dissolve with depth: bright at the waterline, fading down
	float fade = 0.06 + 0.94 * exp(-oy * 0.011);
	// per-tower height lets the column bottom taper out instead of ending on a
	// hard box edge (bands have height 0 and skip this)
	float th = vheight * 1000.0;
	if (th > 1.0) {
		fade *= smoothstep(0.0, 34.0, th - oy);
	}
	// unshaded materials are driven by ALBEDO; keep EMISSION too for lit pipelines
	ALBEDO = c * fade * energy * 0.36;
	EMISSION = c * fade * energy * 0.30;
	ALPHA = 0.78;
	if (debug_flat > 0.5) {
		EMISSION = vec3(2.0, 0.0, 2.0);
		ALPHA = 1.0;
	}
}
