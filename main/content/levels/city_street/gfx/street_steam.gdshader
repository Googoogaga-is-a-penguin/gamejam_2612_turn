shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D noise_tex : filter_linear_mipmap, hint_default_white, repeat_enable;
uniform vec3 steam_col : source_color = vec3(1.0, 0.54, 0.22);
uniform float opacity : hint_range(0.02, 0.75) = 0.26;
uniform float speed : hint_range(0.1, 4.0) = 1.05;
uniform float seed = 0.0;

varying vec2 v_uv;

void vertex() {
	v_uv = UV;
	vec3 cam_pos = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to_cam = cam_pos - world_origin;
	to_cam.y = 0.0;
	if (length(to_cam) > 0.001) {
		vec3 fwd = normalize(to_cam);
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
		vec3 scale_v = vec3(
			length(MODEL_MATRIX[0].xyz),
			length(MODEL_MATRIX[1].xyz),
			length(MODEL_MATRIX[2].xyz)
		);
		vec3 wpos = world_origin + right * (VERTEX.x * scale_v.x) + vec3(0.0, VERTEX.y * scale_v.y, 0.0);
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wpos, 1.0);
	}
}

void fragment() {
	vec2 p = v_uv;
	float rise = TIME * speed * 0.08 + seed * 0.13;
	float n1 = texture(noise_tex, vec2(p.x * 0.55, p.y * 0.45 + rise)).r;
	float n2 = texture(noise_tex, vec2(p.x * 1.10 - rise * 0.35, p.y * 0.85 + rise * 1.35)).g;
	float plume = n1 * 0.64 + n2 * 0.36;

	float x_fade = 1.0 - smoothstep(0.10, 0.48, abs(p.x - 0.5));
	float y_fade = smoothstep(0.0, 0.22, 1.0 - p.y) * smoothstep(1.0, 0.16, 1.0 - p.y);
	float alpha = smoothstep(0.28, 0.78, plume) * x_fade * y_fade * opacity;

	ALBEDO = steam_col * (0.76 + 0.46 * plume);
	ALPHA = clamp(alpha, 0.0, 0.80);
}
