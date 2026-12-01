shader_type spatial;
// Shared preview stage floor: wet asphalt / concrete / dark mirror.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;
uniform vec3 base_color : source_color = vec3(0.055, 0.062, 0.078);
uniform vec3 puddle_color : source_color = vec3(0.012, 0.016, 0.024);
uniform vec3 neon_tint : source_color = vec3(0.35, 0.55, 0.85);
uniform float roughness_base : hint_range(0.02, 1.0) = 0.44;
uniform float wetness : hint_range(0.0, 1.0) = 0.9;
uniform float ripple_amount : hint_range(0.0, 2.0) = 1.0;
uniform bool has_normal = true;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wp.xz * 0.18;
	float grain = v_noise2(uv * 95.0);
	float broad = v_fbm2(uv * 3.4, 4);
	float wet_n = v_fbm2(uv * 1.55 + 2.7, 4);
	float puddle = smoothstep(0.50, 0.70, wet_n) * wetness;

	vec2 cells = uv * 9.0;
	vec2 cid = floor(cells);
	vec2 cf = fract(cells) - 0.5;
	float ph = v_hash21(cid + 11.0);
	float ring_t = fract(TIME * 0.55 + ph);
	float ring = smoothstep(0.035, 0.0, abs(length(cf) - ring_t * 0.42));
	ring *= (1.0 - ring_t) * wetness * ripple_amount;
	vec2 ring_grad = normalize(cf + 0.0001) * ring * 0.8;

	vec3 nm = vec3(0.0, 0.0, 1.0);
	if (has_normal) {
		nm = texture(normal_tex, uv * 2.4).rgb * 2.0 - 1.0;
	}
	nm.xy += ring_grad * 0.4;
	NORMAL_MAP = normalize(nm);
	NORMAL_MAP_DEPTH = 0.34;

	vec3 col = mix(base_color, puddle_color, puddle * 0.8);
	if (style == 1) {
		col *= 0.82 + 0.30 * v_noise2(uv * 42.0);
	} else if (style == 2) {
		col = mix(vec3(0.012, 0.016, 0.024), puddle_color, 0.5);
	}
	col *= 0.7 + 0.55 * grain;
	col += neon_tint * broad * 0.006;

	ALBEDO = col;
	METALLIC = 0.15 + puddle * 0.35;
	ROUGHNESS = clamp(roughness_base + (1.0 - puddle) * 0.22 + grain * 0.10 - ring * 0.2, 0.03, 0.9);
	CLEARCOAT = puddle * 0.85;
	CLEARCOAT_ROUGHNESS = 0.025;
}
