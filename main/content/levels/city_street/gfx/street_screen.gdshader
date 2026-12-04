shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Physically-Based Cyber LED / Holographic Lightbox Shader
// Explicit `hint_default_black` ensures valid Vulkan uniform sets even when optional emission map is omitted.

uniform sampler2D media : source_color, filter_linear_mipmap, hint_default_black, repeat_disable;
uniform sampler2D media_emission : source_color, filter_linear_mipmap, hint_default_black, repeat_disable;
uniform bool has_emission_tex = false;
uniform float power = 1.0;

void fragment() {
	vec2 uv = UV;
	vec3 img = texture(media, uv).rgb;
	float luma = max(img.r, max(img.g, img.b));
	vec3 em_src = has_emission_tex
		? texture(media_emission, uv).rgb
		: img * smoothstep(0.10, 0.78, luma);

	float scan = 0.89 + 0.11 * sin(uv.y * 210.0 - TIME * 5.2);
	float fine_col = 0.94 + 0.06 * cos(uv.x * 320.0);
	float sweep = 1.0 + 0.16 * exp(-pow(fract(uv.y - TIME * 0.16) - 0.5, 2.0) * 38.0);
	float border = smoothstep(0.0, 0.026, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));

	ALBEDO = (img * 0.16 + vec3(0.014, 0.018, 0.026)) * border;
	ROUGHNESS = 0.15;
	METALLIC = 0.38;
	SPECULAR = 0.82;
	EMISSION = (em_src * 0.88 + img * 0.28) * power * 1.42 * scan * fine_col * sweep * border;
}
