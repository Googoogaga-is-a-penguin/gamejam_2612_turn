shader_type spatial;
render_mode cull_back, depth_draw_opaque;


#include "res://rooftop_parkour/src/city/gfx/backdrop_stream_mask.gdshaderinc"

uniform sampler2D screen_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 2.65;
uniform float scanline_strength : hint_range(0.0, 0.8) = 0.20;
uniform float rain_strength : hint_range(0.0, 1.0) = 0.22;
uniform float glass_reflect : hint_range(0.0, 1.0) = 0.38;
uniform vec2 tile_scale = vec2(1.0, 1.0);
uniform vec2 pixel_density = vec2(190.0, 148.0);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (streamed_city_covers(v_world)) {
		discard;
	}
	vec2 uv = fract(UV * tile_scale);
	vec3 tex = texture(screen_tex, uv).rgb * tint_color;

	// Anti-aliased horizontal scanline + LED subpixel fade at distance
	float line_fw = max(fwidth(uv.y) * pixel_density.y, 0.001);
	float line_aa = 1.0 - smoothstep(0.35, 1.15, line_fw);
	float scan = 1.0 - scanline_strength * 0.5 * (1.0 - cos(uv.y * pixel_density.y * 6.28318)) * line_aa;

	float col_fw = max(fwidth(uv.x) * pixel_density.x, 0.001);
	float col_aa = 1.0 - smoothstep(0.35, 1.15, col_fw);
	float sub = 1.0 - (scanline_strength * 0.32) * (1.0 - cos(uv.x * pixel_density.x * 6.28318)) * col_aa;

	// Animated holographic scan beam gliding across the mega-screen
	float holo_sweep = exp(-pow(fract(uv.y * 0.85 + uv.x * 0.20 - TIME * 0.20) - 0.5, 2.0) * 44.0);

	// Thin glossy rain streaks gliding down the screen glass
	float streak_x = floor(uv.x * 96.0);
	float streak_phase = hash12(vec2(streak_x, 11.7));
	float streak_y = fract(uv.y * 1.4 - TIME * (0.28 + 0.35 * streak_phase) + streak_phase * 7.0);
	float streak_line = smoothstep(0.35, 0.0, abs(fract(uv.x * 96.0) - 0.5)) * smoothstep(0.55, 0.98, streak_y);
	float wet = streak_line * rain_strength;

	// Animated flowing neon bezel rim around screen perimeter
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	float rim = 1.0 - smoothstep(0.007, 0.018, edge);
	float rim_wave = 0.45 + 0.55 * sin((uv.x + uv.y) * 16.0 - TIME * 4.6);
	vec3 rim_col = mix(vec3(0.16, 0.86, 1.0), vec3(1.0, 0.32, 0.72), 0.5 + 0.5 * sin(TIME * 1.3 + uv.x * 3.14));

	float pulse = 0.96 + 0.04 * sin(TIME * 2.2 + uv.y * 3.0);
	float fresnel = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0);
	vec3 sky_spec = vec3(0.10, 0.28, 0.54) * fresnel * glass_reflect;

	vec3 lit = tex * scan * sub * pulse + vec3(0.85, 0.95, 1.0) * holo_sweep * 0.16;
	lit = mix(lit, rim_col * (0.85 + 0.65 * rim_wave), rim * 0.82);

	ALBEDO = lit * 0.14 + sky_spec * 0.35;
	ROUGHNESS = clamp(0.10 - wet * 0.05, 0.04, 0.24);
	METALLIC = 0.18;
	EMISSION = lit * emission_energy + vec3(0.16, 0.52, 0.82) * wet * 0.40;
}
