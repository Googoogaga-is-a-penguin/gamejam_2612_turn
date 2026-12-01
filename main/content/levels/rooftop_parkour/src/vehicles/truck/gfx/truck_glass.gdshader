// ============================================================================
//  truck_glass.gdshader — armoured cab glazing: dark, highly reflective,
//  rain-beaded and dusty, with a faint instrument glow behind the pane.
// ============================================================================
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://rooftop_parkour/src/vehicles/truck/gfx/truck_lib.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.015, 0.030, 0.038);
uniform vec3 glow_col : source_color = vec3(0.24, 0.40, 0.36);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rain : hint_range(0.0, 1.5) = 0.75;
uniform float dust : hint_range(0.0, 1.5) = 0.5;
uniform float glow : hint_range(0.0, 2.0) = 0.15;
uniform float seed = 0.0;
uniform float scale = 1.0;

varying vec3 vcol;

void vertex() {
	vcol = COLOR.rgb;
}

void fragment() {
	vec2 uv = UV * scale;
	float part = seed + vcol.x * 23.0;
	float px = max(length(fwidth(uv)), 0.0001);
	float detail = 1.0 - smoothstep(0.008, 0.06, px);
	float n = t_fbm2(uv * 2.1 + part, 3);
	// Rain beads: high-frequency droplets, stretched into runs.
	float drops = smoothstep(0.72, 0.88, t_noise2(uv * vec2(26.0, 19.0) + part)) * detail;
	float runs = smoothstep(0.40, 0.62, t_streaks(uv, 5.0, part)) * rain;
	float dirt = smoothstep(0.35, 0.8, t_fbm2(uv * 0.9 + part * 0.5, 4)) * dust;

	vec3 col = tint * (0.8 + 0.5 * n);
	col = mix(col, tint * 1.8 + vec3(0.02, 0.03, 0.03), drops * 0.35);
	col = mix(col, vec3(0.10, 0.10, 0.095), dirt * 0.28);
	ALBEDO = col;
	METALLIC = 0.88 - dirt * 0.25;
	ROUGHNESS = clamp(0.055 + drops * 0.16 + runs * 0.20 + dirt * 0.30, 0.03, 0.6);
	SPECULAR = 0.7;
	// Faint interior light bleeding along the bottom of the pane.
	float instrument = smoothstep(0.55, 0.0, UV.y) * glow * (0.6 + 0.4 * n);
	EMISSION = glow_col * instrument * (0.5 + 0.5 * sin(TIME * 0.8 + part));
	NORMAL_MAP = texture(normal_tex, uv * 0.9).rgb;
	NORMAL_MAP_DEPTH = 0.5;
	float h = -drops * 0.0012 - runs * 0.0008;
	NORMAL = t_bump(NORMAL, VERTEX, h, 1.0);
}
