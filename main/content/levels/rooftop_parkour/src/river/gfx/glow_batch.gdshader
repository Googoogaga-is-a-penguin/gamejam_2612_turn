// Batched additive billboard halos for static waterfront lamps/signs (1 MultiMesh draw call).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

uniform float core_size = 0.16;

varying vec3 v_col;

void vertex() {
	vec3 inst_pos = MODEL_MATRIX[3].xyz;
	float cam_d = length(INV_VIEW_MATRIX[3].xyz - inst_pos);
	float fade_end = INSTANCE_CUSTOM.x;
	float fade_margin = max(INSTANCE_CUSTOM.y, 1.0);
	float fade = fade_end > 0.0 ? (1.0 - smoothstep(max(0.0, fade_end - fade_margin), fade_end, cam_d)) : 1.0;
	v_col = COLOR.rgb * COLOR.a * fade;
	if (fade <= 0.001) {
		VERTEX = vec3(0.0);
	}
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(sx, 0.0, 0.0, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(0.0, 0.0, sz, 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float d = length(uv);
	float halo = exp(-d * 4.0) * 0.55 + exp(-d * 12.0) * 0.5;
	float core = 1.0 - smoothstep(core_size, core_size + 0.06, d);
	float a = clamp(halo + core, 0.0, 1.0);
	ALBEDO = v_col;
	EMISSION = v_col * (halo * 1.2 + core * 2.2);
	ALPHA = a;
}
