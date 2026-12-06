shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D decal_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float metallic = 0.72;
uniform float roughness = 0.24;
uniform float emission_boost = 0.42;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec4 cargo_print_clip = vec4(1e5, 0.0, 0.08, 0.24);
#else
instance uniform vec4 cargo_print_clip = vec4(1e5, 0.0, 0.08, 0.24);
#endif
varying vec3 print_wpos;

void vertex() {
	print_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float print_seam = 0.0;
	if (cargo_print_clip.y > 0.5) {
		float dy = print_wpos.y - cargo_print_clip.x;
		if (dy > 0.0) {
			discard;
		}
		print_seam = exp(-max(0.0, -dy) / max(cargo_print_clip.z, 0.01));
	}
	vec4 tex = texture(decal_tex, UV);
	if (tex.a < 0.08) {
		discard;
	}
	ALBEDO = tex.rgb;
	METALLIC = metallic;
	ROUGHNESS = roughness;
	SPECULAR = 0.6;
	ALPHA = tex.a;
	EMISSION = tex.rgb * emission_boost
		+ mix(vec3(0.20, 0.80, 1.0), vec3(1.0, 0.52, 0.14), print_seam) * print_seam * 2.2;
}
