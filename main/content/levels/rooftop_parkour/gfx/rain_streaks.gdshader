shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// ============================================================================
// rain_streaks.gdshader
// High-performance slanted rainy-night rain streaks shader for MultiMesh.
// Features:
//  - GPU-driven continuous looping fall animation (zero CPU transform updates)
//  - Wind-slanted cylindrical billboard aligned toward camera so thin quads
//    never vanish edge-on
//  - Subtle cyberpunk neon ambient tinting + smooth near/far distance fade
//  - Dual-pipeline compatible: Godot 4.7.2 gl_compatibility & forward_plus
// ============================================================================

uniform sampler2D streak_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 rain_color : source_color = vec3(0.55, 0.72, 0.88);
uniform vec3 neon_tint_a : source_color = vec3(0.15, 0.88, 1.0);
uniform vec3 neon_tint_b : source_color = vec3(1.0, 0.22, 0.64);
uniform float neon_tint_strength : hint_range(0.0, 1.0) = 0.35;

uniform float opacity : hint_range(0.0, 1.5) = 0.42;
uniform float fall_speed = 24.0;
uniform float box_height = 42.0;
uniform vec2 wind_slant = vec2(0.16, 0.08);
uniform vec2 streak_size = vec2(0.032, 1.35);

uniform float fade_near = 1.6;
uniform float fade_far = 52.0;

varying float v_dist_fade;
varying flat float v_seed;
varying vec3 v_color;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	float h_seed = hash13(inst_origin * 0.37);

	// Use INSTANCE_CUSTOM if provided by MultiMesh, otherwise deterministic world hash
	float phase_off = (INSTANCE_CUSTOM.x > 0.0001) ? INSTANCE_CUSTOM.x : h_seed;
	float speed_mul = (INSTANCE_CUSTOM.y > 0.0001) ? INSTANCE_CUSTOM.y : (0.82 + 0.36 * fract(h_seed * 13.7));
	v_seed = (INSTANCE_CUSTOM.z > 0.0001) ? INSTANCE_CUSTOM.z : fract(h_seed * 29.1);
	v_color = COLOR.rgb;

	// Continuous looping downward motion with wind slant
	float cycle = fract(phase_off + TIME * (fall_speed * speed_mul) / max(box_height, 1.0));
	float y_drop = (0.5 - cycle) * box_height;
	vec3 world_center = inst_origin + vec3(wind_slant.x * y_drop, y_drop, wind_slant.y * y_drop);

	// Slanted up axis of the rain streak
	vec3 streak_up = normalize(vec3(-wind_slant.x, 1.0, -wind_slant.y));
	vec3 to_cam = CAMERA_POSITION_WORLD - world_center;
	float cam_dist = length(to_cam);
	vec3 view_vec = to_cam / max(cam_dist, 0.001);

	// Cylindrical billboard right axis perpendicular to both fall vector and camera ray
	vec3 right_axis = cross(streak_up, view_vec);
	float right_len = length(right_axis);
	right_axis = (right_len > 0.001) ? (right_axis / right_len) : vec3(1.0, 0.0, 0.0);

	// Build world-space quad vertex from local quad [-0.5, 0.5]
	vec3 world_pos = world_center
		+ right_axis * (VERTEX.x * streak_size.x)
		+ streak_up * (VERTEX.y * streak_size.y);

	// Transform back to clip space via VIEW_MATRIX & PROJECTION_MATRIX
	vec4 view_pos = VIEW_MATRIX * vec4(world_pos, 1.0);
	POSITION = PROJECTION_MATRIX * view_pos;

	// Smooth near/far fade + vertical box boundary fade so wrapping is invisible
	float near_f = smoothstep(fade_near, fade_near + 2.5, cam_dist);
	float far_f = 1.0 - smoothstep(fade_far * 0.65, fade_far, cam_dist);
	float wrap_f = smoothstep(0.0, 0.12, cycle) * (1.0 - smoothstep(0.88, 1.0, cycle));
	v_dist_fade = near_f * far_f * wrap_f;
}

void fragment() {
	float tex_a = texture(streak_tex, UV).r;
	// Soft tapered rain streak fallback & enhancement
	float horiz = 1.0 - smoothstep(0.0, 0.5, abs(UV.x - 0.5));
	float vert = smoothstep(0.0, 0.25, UV.y) * (1.0 - smoothstep(0.65, 1.0, UV.y));
	float shape = tex_a * horiz * vert;

	vec3 neon_mix = mix(neon_tint_a, neon_tint_b, step(0.5, v_seed));
	vec3 col = mix(rain_color, neon_mix, neon_tint_strength * (0.4 + 0.6 * v_seed));

	float alpha = shape * opacity * v_dist_fade;
	ALBEDO = col * v_color * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
