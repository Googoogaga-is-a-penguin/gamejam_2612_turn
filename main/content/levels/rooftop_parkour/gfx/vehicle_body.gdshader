shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// =============================================================================
// Rooftop Parkour // Realistic Hover Vehicle Body Shader
// Supports metallic paint, carbon fiber, brushed metal, anti-slip deck,
// corrugated cargo armor, reflective rain-slick windshields, and LED strips.
// Compatible with both forward_plus and gl_compatibility renderers.
// =============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform float metallic_val : hint_range(0.0, 1.0) = 0.72;
uniform float roughness_val : hint_range(0.05, 1.0) = 0.34;
uniform float normal_depth : hint_range(0.0, 2.5) = 1.0;

// Procedural armor panel seams
uniform float panel_seam_strength : hint_range(0.0, 1.0) = 0.42;
uniform vec2 panel_grid = vec2(2.0, 2.0);
uniform float panel_seam_width : hint_range(0.004, 0.06) = 0.016;

// Rain-night wet Fresnel sheen & animated rain streaks
uniform float wetness : hint_range(0.0, 1.0) = 0.65;
uniform float clearcoat_val : hint_range(0.0, 1.0) = 0.55;
uniform float fresnel_power : hint_range(1.0, 8.0) = 3.8;
uniform vec4 wet_rim_color : source_color = vec4(0.42, 0.64, 0.92, 1.0);
uniform float wet_rim_strength : hint_range(0.0, 1.5) = 0.28;
uniform float rain_speed : hint_range(0.0, 6.0) = 1.4;

// Glass / windshield reflection mode (0.0 = opaque armor, 1.0 = tinted reflective canopy)
uniform float glass_mode : hint_range(0.0, 1.0) = 0.0;
uniform vec4 glass_reflect_color : source_color = vec4(0.18, 0.38, 0.62, 1.0);

// Self-illuminated LED strips / accents
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 12.0) = 0.0;
uniform float emission_pulse_speed : hint_range(0.0, 12.0) = 0.0;
uniform float emission_pulse_amp : hint_range(0.0, 0.8) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV * uv_scale;

	vec3 tex_albedo = texture(albedo_tex, uv).rgb;
	vec3 tex_normal = texture(normal_tex, uv).rgb;
	float tex_rough = texture(roughness_tex, uv).r;

	// Procedural armor panel seams (darkened groove + slightly rougher recess)
	vec2 pg = fract(uv * panel_grid);
	vec2 edge_dist = min(pg, 1.0 - pg);
	float seam_line = 1.0 - smoothstep(panel_seam_width * 0.4, panel_seam_width, min(edge_dist.x, edge_dist.y));
	float seam_mask = seam_line * panel_seam_strength;

	// Subtle per-panel tonal variation so large hulls never look flat
	vec2 cell_id = floor(uv * panel_grid);
	float cell_var = (hash21(cell_id) - 0.5) * 0.07 * panel_seam_strength;

	vec3 base_col = tex_albedo * tint_color.rgb * (1.0 + cell_var);
	base_col *= (1.0 - seam_mask * 0.55);

	// Rain streaks on vertical/angled surfaces + puddled wetness on upward surfaces
	float up_mask = clamp(v_world_normal.y * 0.8 + 0.2, 0.0, 1.0);
	float streak_x = floor(v_world_pos.x * 7.5 + v_world_pos.z * 7.5);
	float streak_phase = fract(v_world_pos.y * 0.9 + TIME * rain_speed * (0.65 + 0.5 * hash21(vec2(streak_x, 3.1))));
	float rain_streak = smoothstep(0.72, 0.98, streak_phase) * (1.0 - up_mask) * wetness;
	float wet_factor = clamp(wetness * (0.55 + 0.45 * up_mask) + rain_streak * 0.35, 0.0, 1.0);

	// Fresnel grazing reflection (rain-slick cyber night atmosphere)
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	float final_rough = clamp(mix(roughness_val * tex_rough, 0.09, wet_factor * 0.65) + seam_mask * 0.22, 0.05, 0.98);
	float final_metal = clamp(metallic_val * (1.0 - seam_mask * 0.4), 0.0, 1.0);

	// Glass / reflective canopy blend
	if (glass_mode > 0.01) {
		vec3 glass_base = mix(base_col * 0.22, glass_reflect_color.rgb, clamp(fresnel * 1.15, 0.0, 1.0));
		base_col = mix(base_col, glass_base, glass_mode);
		final_rough = mix(final_rough, 0.06, glass_mode);
		final_metal = mix(final_metal, 0.88, glass_mode);
	}

	ALBEDO = base_col;
	METALLIC = final_metal;
	ROUGHNESS = final_rough;
	SPECULAR = mix(0.55, 0.92, clamp(wet_factor + glass_mode, 0.0, 1.0));

	CLEARCOAT = clamp(clearcoat_val + wet_factor * 0.35 + glass_mode * 0.45, 0.0, 1.0);
	CLEARCOAT_ROUGHNESS = mix(0.18, 0.04, clamp(wet_factor + glass_mode, 0.0, 1.0));

	NORMAL_MAP = tex_normal;
	NORMAL_MAP_DEPTH = normal_depth * (1.0 - glass_mode * 0.75);

	// Wet night rim glow + emissive LED / accent strips
	vec3 rim_emit = wet_rim_color.rgb * fresnel * (wet_rim_strength * wet_factor + glass_mode * 0.42);
	float pulse = 1.0;
	if (emission_pulse_speed > 0.001) {
		pulse = 1.0 + sin(TIME * emission_pulse_speed) * emission_pulse_amp;
	}
	EMISSION = rim_emit + emission_color.rgb * emission_energy * pulse;
}
