// Additive billboard halo for lamps/signs. One material, per-instance colour.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec4 glow_color : source_color = vec4(1.0, 0.5, 0.2, 1.0);
#else
instance uniform vec4 glow_color : source_color = vec4(1.0, 0.5, 0.2, 1.0);
#endif
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform float glow_energy = 1.0;
#else
instance uniform float glow_energy = 1.0;
#endif

uniform float core_size = 0.16;

void vertex() {
	// billboard, keep model scale
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float d = length(uv);
	float halo = exp(-d * 4.0) * 0.55 + exp(-d * 12.0) * 0.5;
	float core = 1.0 - smoothstep(core_size, core_size + 0.06, d);
	float a = clamp(halo + core, 0.0, 1.0);
	ALBEDO = glow_color.rgb * glow_energy;
	EMISSION = glow_color.rgb * glow_energy * (halo * 1.2 + core * 2.2);
	ALPHA = a;
}
