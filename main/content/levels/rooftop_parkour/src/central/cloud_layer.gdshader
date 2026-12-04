shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// V5 Lightweight Dual-Tone Nebula Cloud Sea Upper Decks (280m..380m)

uniform vec3 u_shadow : source_color = vec3(0.020, 0.028, 0.052);
uniform vec3 u_lit : source_color = vec3(0.18, 0.24, 0.38);
uniform vec3 u_warm : source_color = vec3(0.32, 0.16, 0.28);
uniform vec3 u_rim : source_color = vec3(0.52, 0.72, 0.98);
uniform vec3 u_cyan : source_color = vec3(0.14, 0.82, 1.00);
uniform vec3 u_magenta : source_color = vec3(1.00, 0.22, 0.64);
uniform float u_layer_y = 300.0;
uniform float u_layer_t : hint_range(0.0, 1.0) = 0.5;
uniform float u_alpha : hint_range(0.0, 1.0) = 0.72;
uniform float u_min_alpha : hint_range(0.0, 1.0) = 0.0;
uniform float u_scale = 1.0;
uniform float u_cut : hint_range(0.0, 1.0) = 0.44;
uniform float u_edge = 2100.0;
uniform float u_seed = 0.0;
uniform float u_unit = 1.8281536;
uniform float u_drift = 1.0;

varying vec3 v_local;
varying vec3 v_world;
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
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_uv = UV;
}

void fragment() {
	vec2 p = v_local.xz * 0.0011 * u_scale;
	vec2 pf = v_local.xz * 0.0042 * u_scale;
	vec2 drift = vec2(TIME * 0.0015, TIME * 0.00085) * u_drift;
	vec2 warp = vec2(vnoise(p * 1.4 + u_seed), vnoise(p * 1.4 + u_seed + 4.7)) - 0.5;
	float n = fbm3(p * 2.0 + warp * 1.35 + drift);
	float n2 = fbm3(pf * 1.7 - warp * 0.85 + drift * 2.0 + 11.0);
	float thick = n * 0.72 + n2 * 0.36;

	float cover = smoothstep(u_cut, u_cut + 0.26, thick);
	cover *= 0.64 + 0.36 * smoothstep(0.32, 0.74, n2);

	float dist_shaft = length(v_local.xz);
	float cam_dist_m = abs(CAMERA_POSITION_WORLD.y - v_world.y) / u_unit;
	float prox = smoothstep(6.0, 30.0, cam_dist_m);
	float uv_r = length((v_uv - vec2(0.5)) * 2.0);
	float edge = (1.0 - smoothstep(u_edge * 0.72, u_edge, dist_shaft))
		* (1.0 - smoothstep(0.58, 0.96, uv_r + (n - 0.5) * 0.12));
	float tower_collar = 0.42 + 0.58 * smoothstep(28.0, 72.0, dist_shaft);

	float a = cover * u_alpha * prox * edge * tower_collar;

	float topness = smoothstep(0.18, 0.86, n2 * 0.56 + n * 0.44);
	float ridge = smoothstep(0.38, 0.72, n) * (1.0 - smoothstep(0.62, 0.92, n2));
	float diff = clamp(topness * 0.72 + ridge * 0.28, 0.0, 1.0);
	vec3 col = mix(u_shadow, u_lit, 0.16 + 0.84 * diff);

	float zone_n = clamp(0.5 + 0.5 * cos(p.x * 2.1 + p.y * 1.9 + n * 3.0), 0.0, 1.0);
	vec3 dual_neon = mix(u_cyan, u_magenta, smoothstep(0.28, 0.72, zone_n));
	float scatter_strength = mix(0.32, 0.12, u_layer_t) * (1.0 - topness * 0.65);
	col += dual_neon * scatter_strength * (0.55 + 0.45 * exp(-dist_shaft / 1600.0));

	float halo = exp(-dist_shaft / 340.0);
	col += mix(u_cyan, u_magenta, 0.5 + 0.5 * sin(atan(v_local.z, v_local.x) * 2.0 + u_layer_t * 2.5)) * halo * 0.20;

	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world);
	float grazing = pow(1.0 - abs(V.y), 4.0);
	col += u_rim * grazing * (0.12 + 0.30 * topness);
	col += u_rim * smoothstep(0.045, 0.0, abs(thick - u_cut - 0.14)) * 0.12;

	ALBEDO = col * (0.94 + 0.20 * n2);
	ALPHA = clamp(max(a, u_min_alpha * prox * edge), 0.0, 0.88);
}
