// ============================================================================
//  route_facade.gdshader — near/mid curtain-wall façade with real window
//  rhythm, spandrels, mullions, warm/cool interior light, blinds, wet streaks
//  and derivative normal relief.  Pixel-footprint LOD collapses to an average
//  lit band at distance so it never sparkles into salt-and-pepper noise.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 frame_color : source_color = vec3(0.055, 0.060, 0.068);
uniform vec3 spandrel_color : source_color = vec3(0.085, 0.092, 0.104);
uniform vec3 glass_color : source_color = vec3(0.020, 0.032, 0.045);
uniform vec3 warm_color : source_color = vec3(1.0, 0.72, 0.50);
uniform vec3 cool_color : source_color = vec3(0.58, 0.74, 1.0);
uniform vec3 teal_color : source_color = vec3(0.32, 0.82, 0.76);
uniform float floor_h = 3.6;
uniform float bay_w = 2.8;
uniform float lit_ratio = 0.32;
uniform float window_glow = 2.2;
uniform float wetness = 0.7;
uniform float seed = 0.0;
uniform float relief = 1.0;

varying vec3 v_wp;
varying vec3 v_wn;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_wn);
	float u;
	if (abs(n.x) > abs(n.z)) {
		u = v_wp.z;
	} else {
		u = v_wp.x;
	}
	float v = v_wp.y;
	float dist = length(v_wp - CAMERA_POSITION_WORLD);

	vec2 grid = vec2(u / max(bay_w, 0.5), v / max(floor_h, 0.5));
	vec2 cell = floor(grid);
	vec2 f = fract(grid);
	float rnd = r_hash21(cell + seed * 13.7);
	float rnd2 = r_hash21(cell + seed * 7.1 + 31.3);

	// Window aperture insets.
	float wx = smoothstep(0.095, 0.125, f.x) * (1.0 - smoothstep(0.875, 0.905, f.x));
	float wy = smoothstep(0.205, 0.235, f.y) * (1.0 - smoothstep(0.865, 0.895, f.y));
	float win = wx * wy;
	float spandrel = 1.0 - smoothstep(0.155, 0.185, f.y);
	float mullion = clamp(1.0 - win - spandrel, 0.0, 1.0);
	// Slim transom in the upper third of some windows.
	float transom = (1.0 - smoothstep(0.010, 0.028, abs(f.y - 0.72))) * wx * step(0.45, rnd2);

	// Lit state / colour temperature / interior brightness.
	float lit = step(rnd, lit_ratio);
	vec3 wc = mix(cool_color, warm_color, step(0.42, rnd2));
	wc = mix(wc, teal_color, step(0.92, rnd2) * 0.7);
	float grad = mix(0.40, 1.0, smoothstep(0.20, 0.95, f.y));
	float flick = 0.86 + 0.14 * r_noise2(vec2(TIME * 1.7, rnd * 41.0));
	float bright = (0.55 + 0.65 * rnd2) * flick;
	// Blinds and curtains break up the flat glow.
	float blind = step(0.62, r_hash21(cell + 9.4 + seed)) * (0.74 + 0.26 * step(0.5, fract(f.y * 13.0)));
	// A dark vertical silhouette (furniture / resident) in some windows.
	float sil = step(0.80, r_hash21(cell + 21.7 + seed));
	float sil_x = 0.28 + 0.44 * r_hash21(cell + 33.1 + seed);
	float silhouette = sil * (1.0 - smoothstep(0.045, 0.085, abs(f.x - sil_x)));
	wc *= mix(1.0, 0.42, silhouette * 0.55);
	wc *= mix(1.0, 0.58, (1.0 - blind) * 0.4);

	// Base materials.
	vec3 frame_col = frame_color * (0.86 + 0.20 * r_noise2(vec2(u * 9.0, v * 0.6) + seed));
	vec3 span_col = spandrel_color * (0.82 + 0.28 * r_fbm2(vec2(u * 0.8, v * 0.8) + seed, 3));
	span_col = mix(span_col, frame_col, 0.25);
	vec3 glass_col = glass_color * (0.75 + 0.5 * r_noise2(vec2(u * 21.0, v * 1.2) + seed));

	vec3 col = glass_col;
	col = mix(col, frame_col, clamp(mullion + transom * 0.85, 0.0, 1.0));
	col = mix(col, span_col, spandrel);
	col = mix(col, wc * 0.10 + glass_col, win * lit);

	// Emission: only lit glass.  Kept below HDR burn-out; glow settings lift it.
	vec3 em = wc * (lit * win * window_glow * grad * bright);
	em *= mix(1.0, 0.35, transom * 0.6);
	em *= 1.0 - silhouette * 0.55;

	// Wet rain film / vertical dirt streaks (stronger under sills).
	float streak = r_streaks(vec2(u, v), 2.2, seed * 3.1);
	float below_sill = smoothstep(0.18, 0.0, f.y) * (1.0 - spandrel);
	col = mix(col, vec3(0.018, 0.022, 0.028), clamp(streak * wetness * 0.30 + below_sill * 0.16, 0.0, 0.55));
	col *= 1.0 - wetness * 0.10 * (1.0 - abs(n.y));
	em *= 0.92 + 0.08 * r_noise2(vec2(u * 30.0, TIME * 2.0));

	// Pixel-footprint LOD: collapse the window grid before it can alias.
	float px = max(fwidth(u) / max(bay_w, 0.5), fwidth(v) / max(floor_h, 0.5));
	float lod = smoothstep(0.22, 0.75, px);
	vec3 avg = mix(span_col, wc * 0.12 + glass_col, lit_ratio * 0.55);
	col = mix(col, avg, lod);
	em = mix(em, wc * lit_ratio * window_glow * 0.22, lod);

	ALBEDO = max(col, vec3(0.0));
	EMISSION = max(em, vec3(0.0));
	ROUGHNESS = mix(mix(0.11, 0.48, spandrel), 0.34, mullion);
	METALLIC = mix(0.55, 0.12, win);
	SPECULAR = 0.55;

	// Relief: window recessed, mullion raised, spandrel flush.
	float h = -win * 0.028 * relief + mullion * 0.014 * relief + transom * 0.006;
	h += (r_noise2(vec2(u * 6.0, v * 6.0) + seed) - 0.5) * 0.0025;
	h *= 1.0 - lod * 0.7;
	NORMAL = r_bump(NORMAL, VERTEX, h, 0.9 * mix(1.0, 0.4, lod));

	AO = mix(0.78, 1.0, clamp(spandrel + mullion, 0.0, 1.0));
}
