shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Opaque base of the cloud sea.  Rendering this in the opaque pass guarantees
// the tower below the cloud deck cannot ghost through the transparent layers
// above, and gives the sea a solid silhouette from below as well.

uniform vec3 u_shadow : source_color = vec3(0.018, 0.024, 0.034);
uniform vec3 u_lit : source_color = vec3(0.100, 0.130, 0.180);
uniform vec3 u_warm : source_color = vec3(0.30, 0.18, 0.10);
uniform float u_scale = 1.0;
uniform float u_edge = 2100.0;
uniform float u_seed = 0.0;
uniform float u_drift = 1.0;

varying vec3 v_local;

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
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(13.7, 7.1);
		a *= 0.50;
	}
	return v;
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	vec2 p = v_local.xz * 0.0011 * u_scale;
	vec2 drift = vec2(TIME * 0.0014, TIME * 0.0008) * u_drift;
	vec2 warp = vec2(fbm(p * 0.9 + u_seed), fbm(p * 0.9 + u_seed + 4.7)) - 0.5;
	vec2 q = p * 2.0 + warp * 1.5 + drift;
	float n = fbm(q);
	float n2 = fbm(v_local.xz * 0.0042 * u_scale - warp * 0.9 + drift * 2.0 + 11.0);
	// world-space normal of the billow field: directional shading gives the sea
	// volume instead of a flat water-like sheet
	float hx = fbm(q + vec2(0.012, 0.0));
	float hz = fbm(q + vec2(0.0, 0.012));
	vec3 cn = normalize(vec3(-(hx - n) * 34.0, 1.0, -(hz - n) * 34.0));
	float diff = clamp(dot(cn, normalize(vec3(0.42, 0.82, 0.32))), 0.0, 1.0);
	float topness = smoothstep(0.18, 0.86, n2 * 0.58 + n * 0.42);
	float ridge = smoothstep(0.36, 0.72, n) * (1.0 - smoothstep(0.62, 0.92, n2));
	float shade = clamp(diff * 0.72 + topness * 0.18 + ridge * 0.10, 0.0, 1.0);
	vec3 col = mix(u_shadow, u_lit, 0.12 + 0.88 * shade);
	col += u_warm * (1.0 - topness) * 0.12;
	// the tower's own lights spill into the cloud deck around it
	float halo = exp(-length(v_local.xz) / 520.0);
	col += vec3(0.10, 0.15, 0.20) * halo * 0.55;
	// darken toward the rim so the finite cloud bank melts into the night
	float rr = length(v_local.xz) / max(u_edge, 1.0);
	float rim = smoothstep(0.72, 1.0, rr + (n - 0.5) * 0.10);
	col *= mix(1.0, 0.18, rim);
	ALBEDO = col * (0.92 + 0.22 * n2);
}
