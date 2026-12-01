shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Cyberpunk giant LED billboard screen shader for rooftop_parkour.
// Compatible with both Godot 4.7.2 forward_plus and gl_compatibility renderers.
// Features: RGB LED subpixel dot-matrix, tangent-space normal micro-bumps,
// subtle animated scanlines, localized glitch slice & flicker, and HDR emission.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D emission_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D led_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec2 screen_size_m = vec2(12.0, 6.0);
uniform float led_pitch_per_meter : hint_range(4.0, 48.0) = 16.0;
uniform float led_matrix_strength : hint_range(0.0, 1.0) = 0.38;
uniform float normal_tile_per_meter : hint_range(0.2, 6.0) = 1.25;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.85;

uniform float scanline_strength : hint_range(0.0, 0.5) = 0.14;
uniform float scanline_density : hint_range(30.0, 400.0) = 150.0;
uniform float scanline_speed : hint_range(0.0, 4.0) = 0.55;

uniform float glitch_intensity : hint_range(0.0, 1.0) = 0.18;
uniform float glitch_speed : hint_range(0.2, 8.0) = 1.6;
uniform float flicker_amount : hint_range(0.0, 0.35) = 0.06;
uniform float time_offset = 0.0;

uniform vec3 tint_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 2.4;
uniform float hdr_boost : hint_range(0.5, 4.0) = 1.45;
uniform float roughness_val : hint_range(0.05, 0.9) = 0.24;
uniform float specular_val : hint_range(0.0, 1.0) = 0.65;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	float t = TIME + time_offset;
	vec2 uv = UV;

	// --- 1. Localized horizontal glitch slice & brief chromatic offset ---
	float glitch_tick = floor(t * glitch_speed * 3.0);
	float burst_gate = step(1.0 - glitch_intensity * 0.42, hash11(glitch_tick * 1.37));
	float band_id = floor(uv.y * 22.0 + hash11(glitch_tick) * 7.0);
	float band_rand = hash12(vec2(band_id, glitch_tick));
	float band_active = burst_gate * step(0.84, band_rand);
	float uv_shift = (band_rand - 0.92) * 0.18 * band_active * glitch_intensity;

	vec2 sample_uv = clamp(vec2(uv.x + uv_shift, uv.y), vec2(0.001), vec2(0.999));
	float chroma_dx = 0.0045 * band_active * glitch_intensity;

	vec3 alb;
	vec3 em_col;
	if (band_active > 0.5) {
		alb.r = texture(albedo_tex, clamp(sample_uv + vec2(chroma_dx, 0.0), vec2(0.001), vec2(0.999))).r;
		alb.g = texture(albedo_tex, sample_uv).g;
		alb.b = texture(albedo_tex, clamp(sample_uv - vec2(chroma_dx, 0.0), vec2(0.001), vec2(0.999))).b;
		em_col.r = texture(emission_tex, clamp(sample_uv + vec2(chroma_dx, 0.0), vec2(0.001), vec2(0.999))).r;
		em_col.g = texture(emission_tex, sample_uv).g;
		em_col.b = texture(emission_tex, clamp(sample_uv - vec2(chroma_dx, 0.0), vec2(0.001), vec2(0.999))).b;
	} else {
		alb = texture(albedo_tex, sample_uv).rgb;
		em_col = texture(emission_tex, sample_uv).rgb;
	}

	// --- 2. Distance-aware RGB LED pixel dot-matrix & cabinet seam modulation ---
	vec2 metric_uv = uv * screen_size_m;
	vec2 led_coord = metric_uv * led_pitch_per_meter;
	// Fade dot-matrix smoothly at long range to prevent aliasing shimmer
	float px_deriv = max(length(vec2(dFdx(led_coord.x), dFdy(led_coord.x))),
	                     length(vec2(dFdx(led_coord.y), dFdy(led_coord.y))));
	float detail_fade = 1.0 - smoothstep(0.28, 1.15, px_deriv);

	vec2 cell_uv = fract(led_coord);
	float sub_col = floor(cell_uv.x * 3.0);
	vec3 rgb_mask = vec3(
		1.0 - abs(sub_col - 0.0) * 0.45,
		1.0 - abs(sub_col - 1.0) * 0.45,
		1.0 - abs(sub_col - 2.0) * 0.45
	);
	rgb_mask = clamp(rgb_mask, 0.35, 1.0);

	// Rounded dark bezel around each LED diode cell
	vec2 d_edge = abs(cell_uv - vec2(0.5)) * 2.0;
	float diode_mask = smoothstep(0.96, 0.62, max(d_edge.x, d_edge.y));
	vec3 led_mod = mix(vec3(1.0), rgb_mask * (0.45 + 0.65 * diode_mask), led_matrix_strength * detail_fade);

	// Subtle physical LED cabinet module grid (every 1.0m x 1.0m)
	vec2 cab_uv = fract(metric_uv);
	float cab_edge = min(min(cab_uv.x, 1.0 - cab_uv.x), min(cab_uv.y, 1.0 - cab_uv.y));
	float cab_seam = smoothstep(0.0, 0.018, cab_edge);
	led_mod *= mix(0.68, 1.0, cab_seam);

	// --- 3. Subtle animated scanlines & localized LED panel block flicker ---
	float scan = 0.5 + 0.5 * sin(uv.y * scanline_density * 6.2831853 - t * scanline_speed * 6.2831853);
	float scan_mod = 1.0 - scanline_strength * (1.0 - scan);

	// Slow rolling refresh bar
	float roll_bar = exp(-pow(fract(uv.y - t * 0.14) - 0.5, 2.0) * 42.0) * 0.12;

	// Subtle per-cabinet power flicker
	vec2 cab_id = floor(metric_uv);
	float cab_hash = hash12(cab_id + vec2(floor(t * 9.0) * 0.13));
	float cab_flicker = 1.0 - flicker_amount * step(0.92, cab_hash) * (0.5 + 0.5 * sin(t * 37.0));
	float global_flicker = 1.0 - flicker_amount * 0.35 * sin(t * 17.3) * sin(t * 5.7);

	// --- 4. Tangent-space LED normal map ---
	vec2 nrm_uv = metric_uv * normal_tile_per_meter;
	NORMAL_MAP = texture(led_normal_tex, nrm_uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength * (0.35 + 0.65 * detail_fade);

	// --- 5. Final PBR + HDR Emissive output ---
	float env_mod = scan_mod * cab_flicker * global_flicker;
	vec3 lit_alb = alb * tint_color * led_mod * (0.28 + 0.72 * env_mod);

	// Boost bright graphic/text regions cleanly into HDR for Godot Glow
	vec3 em_base = max(em_col, alb * 0.32) * tint_color;
	float luma = dot(em_base, vec3(0.299, 0.587, 0.114));
	vec3 hdr_em = em_base * led_mod * (env_mod + roll_bar) * emission_energy * mix(1.0, hdr_boost, smoothstep(0.35, 0.85, luma));

	ALBEDO = lit_alb * 0.35;
	METALLIC = 0.12;
	ROUGHNESS = mix(roughness_val + 0.18, roughness_val, cab_seam);
	SPECULAR = specular_val;
	EMISSION = hdr_em;
}
