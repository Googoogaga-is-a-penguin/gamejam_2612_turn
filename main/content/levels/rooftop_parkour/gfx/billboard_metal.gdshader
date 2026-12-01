shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Procedural + textured weathered industrial steel shader for rooftop billboard
// truss frames, diagonal bracing, catwalks, and rain hoods.
// Compatible with Godot 4.7.2 forward_plus and gl_compatibility.

uniform sampler2D metal_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D metal_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec3 base_tint : source_color = vec3(0.76, 0.80, 0.86);
uniform vec3 grime_tint : source_color = vec3(0.22, 0.20, 0.18);
uniform float uv_scale : hint_range(0.1, 4.0) = 0.65;
uniform float normal_depth : hint_range(0.0, 2.0) = 1.1;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.84;
uniform float roughness_base : hint_range(0.1, 0.9) = 0.42;
uniform float wetness : hint_range(0.0, 1.0) = 0.45;

varying vec3 local_pos;
varying vec3 local_nrm;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(h12(i), h12(i + vec2(1.0, 0.0)), u.x),
		mix(h12(i + vec2(0.0, 1.0)), h12(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	local_pos = VERTEX;
	local_nrm = abs(NORMAL);
}

void fragment() {
	// Box-projected UV so beams of any aspect ratio never stretch metal grain
	vec2 proj_uv;
	if (local_nrm.y > local_nrm.x && local_nrm.y > local_nrm.z) {
		proj_uv = local_pos.xz * uv_scale;
	} else if (local_nrm.x > local_nrm.z) {
		proj_uv = local_pos.zy * uv_scale;
	} else {
		proj_uv = local_pos.xy * uv_scale;
	}

	vec3 tex_alb = texture(metal_albedo_tex, proj_uv).rgb;
	vec3 tex_nrm = texture(metal_normal_tex, proj_uv).rgb;

	// Procedural brushed streaks + vertical rain grime variation
	float grime = vnoise(proj_uv * 2.4 + vec2(1.7, 3.1));
	float rain_streak = vnoise(vec2(proj_uv.x * 9.0, proj_uv.y * 1.1));
	float wear = smoothstep(0.62, 0.88, tex_alb.b);

	vec3 col = mix(tex_alb * base_tint, grime_tint, grime * 0.32 * (1.0 - wear));
	col *= (0.86 + 0.24 * rain_streak);

	float rough = clamp(roughness_base + grime * 0.24 - wear * 0.18 - wetness * 0.22 * rain_streak, 0.14, 0.88);
	float met = clamp(metallic_base - grime * 0.22 + wear * 0.12, 0.35, 0.96);

	ALBEDO = col;
	METALLIC = met;
	ROUGHNESS = rough;
	SPECULAR = 0.58;
	NORMAL_MAP = tex_nrm;
	NORMAL_MAP_DEPTH = normal_depth;
}
