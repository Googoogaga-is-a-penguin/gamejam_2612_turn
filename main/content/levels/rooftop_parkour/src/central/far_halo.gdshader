shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

// Distant crown halo.  One camera-facing quad; fog-immune so the top of the
// tower remains the visual anchor from across the map.

uniform vec3 u_tint : source_color = vec3(0.55, 0.86, 1.0);
uniform float u_intensity : hint_range(0.0, 4.0) = 0.55;

varying vec2 v_uv;

void vertex() {
	v_uv = UV;
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 world = center + right * VERTEX.x * sx + up * VERTEX.y * sy;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float r = length(v_uv - 0.5) * 2.0;
	float core = smoothstep(1.0, 0.0, r);
	float ring = smoothstep(0.10, 0.0, abs(r - 0.42));
	float a = (pow(core, 3.0) * 0.55 + ring * 0.35) * (0.85 + 0.15 * sin(TIME * 1.8));
	ALBEDO = u_tint * u_intensity * (0.8 + 1.2 * core);
	ALPHA = clamp(a, 0.0, 0.75);
}
