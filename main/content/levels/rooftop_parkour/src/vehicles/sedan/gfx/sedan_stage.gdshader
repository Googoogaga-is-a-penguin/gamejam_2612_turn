shader_type spatial;
// Preview stage floor: wet asphalt with aggregate grain, puddles, expanding
// rain rings and a subtle tint response to the neon rig.  Used only by
// preview.tscn.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 asphalt_color : source_color = vec3(0.055, 0.062, 0.078);
uniform vec3 puddle_color : source_color = vec3(0.012, 0.016, 0.024);
uniform vec3 neon_tint : source_color = vec3(0.35, 0.55, 0.85);
uniform float roughness_base : hint_range(0.02, 1.0) = 0.42;
uniform float wetness : hint_range(0.0, 1.0) = 0.9;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wp;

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
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(4.1, 9.3);
		a *= 0.5;
	}
	return v;
}

// tiled camera-centred coordinate so the huge preview floor never runs out of UV
vec2 stage_uv(vec3 p) {
	return p.xz * 0.18;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = stage_uv(wp);
	float grain = vnoise(uv * 95.0);
	float broad = fbm(uv * 3.4);
	float wet_n = fbm(uv * 1.55 + 2.7);
	float puddle = smoothstep(0.50, 0.70, wet_n) * wetness;

	// rain impact rings: cell-based expanding rings with random phase
	vec2 cells = uv * 9.0;
	vec2 cid = floor(cells);
	vec2 cf = fract(cells) - 0.5;
	float phase = hash21(cid + 11.0);
	float ring_t = fract(TIME * 0.55 + phase);
	float ring = smoothstep(0.035, 0.0, abs(length(cf) - ring_t * 0.42));
	ring *= (1.0 - ring_t) * wetness;
	vec2 ring_grad = normalize(cf + 0.0001) * ring * 0.8;

	vec3 nm = texture(normal_tex, uv * 2.4).rgb * 2.0 - 1.0;
	nm.xy += ring_grad * 0.4;
	NORMAL_MAP = normalize(nm);
	NORMAL_MAP_DEPTH = 0.34;

	vec3 col = mix(asphalt_color, puddle_color, puddle * 0.8);
	col *= 0.7 + 0.55 * grain;
	col += neon_tint * broad * 0.006;

	ALBEDO = col;
	METALLIC = 0.15 + puddle * 0.35;
	ROUGHNESS = clamp(roughness_base + (1.0 - puddle) * 0.22 + grain * 0.10 - ring * 0.2, 0.03, 0.9);
	CLEARCOAT = puddle * 0.85;
	CLEARCOAT_ROUGHNESS = 0.025;
}
