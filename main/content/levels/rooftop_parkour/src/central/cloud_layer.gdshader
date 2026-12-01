shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// One horizontal cloud deck (4 decks stacked between 280 m and 380 m).
// The plane is authored in metres under a U-scaled node, so vertex space is
// stable.  Alpha is faded near the camera plane so flying through never shows a
// hard slice; the screen-space overlay sells the "inside the cloud" moment.

uniform vec3 u_shadow : source_color = vec3(0.022, 0.029, 0.040);
uniform vec3 u_lit : source_color = vec3(0.15, 0.19, 0.25);
uniform vec3 u_warm : source_color = vec3(0.42, 0.24, 0.13);
uniform vec3 u_rim : source_color = vec3(0.48, 0.60, 0.82);
uniform float u_layer_y = 300.0;
uniform float u_layer_t : hint_range(0.0, 1.0) = 0.5;
uniform float u_alpha : hint_range(0.0, 1.0) = 0.8;
uniform float u_min_alpha : hint_range(0.0, 1.0) = 0.0;
uniform float u_scale = 1.0;
uniform float u_cut : hint_range(0.0, 1.0) = 0.44;
uniform float u_edge = 5600.0;
uniform float u_seed = 0.0;
uniform float u_unit = 1.8281536;
uniform float u_drift = 1.0;

varying vec3 v_local;
varying vec3 v_world;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(13.7, 7.1);
		a *= 0.50;
	}
	return v;
}

void vertex() {
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// two scales: kilometre-scale banks + metre-scale billows
	vec2 p = v_local.xz * 0.0011 * u_scale;
	vec2 pf = v_local.xz * 0.0042 * u_scale;
	vec2 drift = vec2(TIME * 0.0014, TIME * 0.0008) * u_drift;
	vec2 warp = vec2(fbm(p * 0.9 + u_seed), fbm(p * 0.9 + u_seed + 4.7)) - 0.5;
	float n = fbm(p * 2.0 + warp * 1.5 + drift);
	float n2 = fbm(pf * 1.7 - warp * 0.9 + drift * 2.0 + 11.0);
	float thick = n * 0.74 + n2 * 0.36;

	float cover = smoothstep(u_cut, u_cut + 0.24, thick);
	cover *= 0.66 + 0.34 * smoothstep(0.32, 0.72, n2);

	// fade the plane where the camera crosses it
	float cam_y_m = CAMERA_POSITION_WORLD.y / u_unit;
	float prox = smoothstep(6.0, 30.0, abs(cam_y_m - u_layer_y));
	// fade the square edge of the plate
	float edge = 1.0 - smoothstep(u_edge * 0.80, u_edge, length(v_local.xz));

	float a = cover * u_alpha * prox * edge;

	// cheap billow shading: density ridges + a soft top-light term (no screen
	// derivatives, which produced radial artifacts on the huge planes)
	float topness = smoothstep(0.16, 0.88, n2 * 0.58 + n * 0.42);
	float ridge = smoothstep(0.38, 0.72, n) * (1.0 - smoothstep(0.62, 0.92, n2));
	float diff = clamp(topness * 0.72 + ridge * 0.28, 0.0, 1.0);
	vec3 col = mix(u_shadow, u_lit, 0.18 + 0.82 * diff);
	col = mix(col, col * vec3(1.07, 1.03, 0.97), u_layer_t);
	col += u_warm * (1.0 - topness) * 0.14 * (0.6 + 0.4 * n);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world);
	float grazing = pow(1.0 - abs(V.y), 4.0);
	col += u_rim * grazing * (0.14 + 0.34 * topness);
	col += u_rim * pow(diff, 10.0) * 0.10;
	// silver lining on the density edge
	col += u_rim * smoothstep(0.045, 0.0, abs(thick - u_cut - 0.14)) * 0.12;

	ALBEDO = col * (0.94 + 0.22 * n2);
	ALPHA = clamp(max(a, u_min_alpha * prox * edge), 0.0, 1.0);
}
