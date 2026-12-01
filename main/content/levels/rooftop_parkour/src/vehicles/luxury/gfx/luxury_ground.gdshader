shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Wet rooftop asphalt for the preview stage: puddles, ripples and runoff.
// Reflections come from the sky + SSR; no baked environment is needed.

#include "luxury_common.gdshaderinc"

uniform vec3 asphalt_dark : source_color = vec3(0.014, 0.016, 0.019);
uniform vec3 asphalt_light : source_color = vec3(0.050, 0.054, 0.060);
uniform vec3 puddle_tint : source_color = vec3(0.010, 0.020, 0.032);
uniform sampler2D normal_tex : hint_normal;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.42;

varying vec3 v_obj;
varying vec3 v_wn;

void vertex() {
	v_obj = VERTEX;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = v_obj.xz;
	float grain = lux_fbm(uv * 3.2);
	float patches = lux_fbm(uv * 1.3 + 5.0);

	// Puddle mask: broad smooth basins with sharp wet edges.
	float puddle = smoothstep(0.44, 0.62, patches * 0.7 + grain * 0.3);
	puddle *= puddle_amount;

	// Ripples from drizzle.
	float r1 = sin(length(uv - vec2(-3.0, 2.0)) * 18.0 - TIME * 3.0) * 0.5 + 0.5;
	float r2 = sin(length(uv - vec2(4.5, -1.5)) * 26.0 - TIME * 4.3) * 0.5 + 0.5;
	float ripple = (r1 + r2) * 0.5 * puddle;

	vec3 nt = texture(normal_tex, uv * 1.2).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nt.xy * 0.55, 1.0);
	n_tan.xy += vec2(sin(uv.x * 6.0 + TIME * 2.0), cos(uv.y * 5.0 - TIME * 1.7)) * 0.02 * puddle;
	vec3 n_obj = normalize(vec3(n_tan.x, n_tan.z, n_tan.y));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_obj, 0.0)).xyz);

	vec3 col = mix(asphalt_dark, asphalt_light, grain * 0.55 + 0.2);
	col = mix(col, puddle_tint, puddle * 0.65);
	// Tar seams.
	float seam = lux_line(fract(uv.x * 0.35 + 0.5) - 0.5, 0.0, 0.012);
	col = mix(col, asphalt_dark * 0.5, seam * 0.5);

	ALBEDO = col;
	METALLIC = mix(0.04, 0.30, puddle);
	ROUGHNESS = clamp(mix(0.68, 0.13, puddle) + ripple * 0.08 - grain * 0.04, 0.04, 0.9);
	CLEARCOAT = puddle * 0.8;
	CLEARCOAT_ROUGHNESS = 0.03 + ripple * 0.06;
	SPECULAR = 0.6;
}
