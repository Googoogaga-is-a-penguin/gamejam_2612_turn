shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Drizzle streak for GPUParticles3D quads in the preview stage.

uniform vec3 rain_color : source_color = vec3(0.45, 0.68, 0.90);
uniform float intensity = 0.35;

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float y = UV.y;
	float streak = (1.0 - smoothstep(0.0, 0.10, x)) * smoothstep(0.0, 0.12, y) * smoothstep(1.0, 0.72, y);
	ALBEDO = rain_color * intensity * streak;
	ALPHA = streak;
}
