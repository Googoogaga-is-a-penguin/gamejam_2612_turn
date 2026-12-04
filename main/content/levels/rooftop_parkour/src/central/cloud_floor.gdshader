shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// V5 Lightweight Dual-Tone Ice-Cyan x Cyber-Magenta Nebula Cloud Sea Base Layer (280m..380m)
// Ultra-fast 3-octave warped billow field with parted rifts revealing Upper City lights below
// and seamless circular UV-radial feathering (zero square PlaneMesh edge).

uniform vec3 u_shadow : source_color = vec3(0.016, 0.024, 0.048);
uniform vec3 u_lit : source_color = vec3(0.14, 0.20, 0.32);
uniform vec3 u_warm : source_color = vec3(0.28, 0.16, 0.24);
uniform vec3 u_cyan : source_color = vec3(0.12, 0.78, 1.00);
uniform vec3 u_magenta : source_color = vec3(1.00, 0.20, 0.62);
uniform float u_scale = 1.0;
uniform float u_edge = 2100.0;
uniform float u_seed = 0.0;
uniform float u_drift = 1.0;

varying vec3 v_local;
varying vec2 v_uv;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
	           mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm3(vec2 p) {
	float v = 0.56 * vnoise(p);
	p = p * 2.07 + vec2(13.7, 7.1);
	v += 0.30 * vnoise(p);
	p = p * 2.03 + vec2(5.3, 11.9);
	v += 0.14 * vnoise(p);
	return v;
}

void vertex() {
	v_local = VERTEX;
	v_uv = UV;
}

void fragment() {
	vec2 p = v_local.xz * 0.0011 * u_scale;
	vec2 drift = vec2(TIME * 0.0016, TIME * 0.0009) * u_drift;
	vec2 warp = vec2(vnoise(p * 1.4 + u_seed), vnoise(p * 1.4 + u_seed + 4.7)) - 0.5;
	float n = fbm3(p * 2.0 + warp * 1.35 + drift);
	float n2 = fbm3(v_local.xz * 0.0042 * u_scale - warp * 0.85 + drift * 1.9 + 11.0);
	float billow = n * 0.68 + n2 * 0.32;

	float topness = smoothstep(0.22, 0.84, n2 * 0.54 + n * 0.46);
	float ridge = smoothstep(0.36, 0.72, n) * (1.0 - smoothstep(0.64, 0.92, n2));
	float shade = clamp(topness * 0.76 + ridge * 0.24, 0.0, 1.0);

	vec3 col = mix(u_shadow, u_lit, 0.14 + 0.86 * shade);

	float color_zone = clamp(0.5 + 0.5 * sin(p.x * 2.4 - p.y * 1.7 + n * 3.2), 0.0, 1.0);
	vec3 neon_scatter = mix(u_cyan, u_magenta, smoothstep(0.28, 0.72, color_zone));
	float thin_valley = 1.0 - smoothstep(0.32, 0.74, billow);
	float city_reach = exp(-length(v_local.xz - vec2(0.0, -550.0)) / 1850.0);
	col += neon_scatter * (0.14 + 0.34 * thin_valley) * (0.45 + 0.55 * city_reach);

	float dist_shaft = length(v_local.xz);
	float tower_halo = exp(-dist_shaft / 380.0);
	float ang_mix = 0.5 + 0.5 * sin(atan(v_local.z, v_local.x) * 2.0 - TIME * 0.35);
	col += mix(u_cyan, u_magenta, ang_mix) * tower_halo * 0.28;

	float rr = dist_shaft / max(u_edge, 1.0);
	float uv_r = length((v_uv - vec2(0.5)) * 2.0);
	float edge_fade = (1.0 - smoothstep(0.70, 0.98, rr + (n - 0.5) * 0.08))
		* (1.0 - smoothstep(0.56, 0.95, uv_r + (n - 0.5) * 0.12));
	float tower_collar = smoothstep(26.0, 68.0, dist_shaft);
	float alpha = smoothstep(0.28, 0.68, billow) * 0.84 * edge_fade * (0.35 + 0.65 * tower_collar);

	ALBEDO = col * (0.94 + 0.18 * n2);
	ALPHA = clamp(alpha, 0.0, 0.86);
}
