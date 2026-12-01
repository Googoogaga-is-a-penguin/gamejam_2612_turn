shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

// Camera-facing cloud puff for the billows that give the deck volume.
// One MultiMesh = one draw call.  Instance COLOR.a = density.
// Godot 4 spatial shaders have no "billboard" render mode, so the quad is
// billboarded explicitly in vertex().

uniform vec3 u_shadow : source_color = vec3(0.045, 0.055, 0.075);
uniform vec3 u_lit : source_color = vec3(0.21, 0.24, 0.30);
uniform vec3 u_warm : source_color = vec3(0.45, 0.25, 0.14);
uniform float u_soft = 0.52;

varying vec2 v_uv;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	v_uv = UV;
	v_col = COLOR;
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 world = center + right * VERTEX.x * sx + up * VERTEX.y * sy;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 c = v_uv - 0.5;
	float r = length(c * vec2(1.0, 1.18));
	float soft = smoothstep(u_soft, 0.02, r);
	float n = vnoise(v_uv * 5.0 + vec2(TIME * 0.02, v_col.r * 9.0));
	float n2 = vnoise(v_uv * 12.0 - vec2(TIME * 0.035, 0.0));
	float density = soft * (0.30 + 0.70 * smoothstep(0.22, 0.78, n * 0.7 + n2 * 0.3));
	// dark undersides, cool tops — reads as a lit volume from any angle
	float topness = smoothstep(0.22, 0.85, v_uv.y + (n - 0.5) * 0.35);
	vec3 col = mix(u_shadow, u_lit, topness);
	col += u_warm * (1.0 - topness) * 0.10;
	ALBEDO = col;
	ALPHA = clamp(density * v_col.a, 0.0, 0.92);
}
