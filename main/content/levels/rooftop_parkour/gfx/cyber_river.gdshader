shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// ============================================================================
// cyber_river.gdshader
// Rainy-night cyberpunk river shader (balanced steep-angle readability +
// blowout-free multicolored uptown neon reflections).
// Features:
//  - Dual-layer flowing wave normal maps + raindrop impact ripples
//  - Rich dark teal-blue water body & wave-crest highlights at steep rooftop
//    overlook angles (+88m from Building 3)
//  - Phase-separated vertical cyan / magenta / warm-gold uptown neon reflection
//    columns (never summing to white) with Reinhard soft-clamp to eliminate
//    distant pure-white overexposure bands
//  - Dual-pipeline compatible: Godot 4.7.2 gl_compatibility & forward_plus
// ============================================================================

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D skyline_mask_tex : source_color, filter_linear_mipmap, repeat_enable;

uniform vec3 water_deep_color : source_color = vec3(0.026, 0.072, 0.125);
uniform vec3 water_shallow_color : source_color = vec3(0.065, 0.175, 0.265);

uniform vec2 flow_dir = vec2(1.0, 0.12);
uniform float flow_speed = 0.28;
uniform float wave_scale_a = 0.032;
uniform float wave_scale_b = 0.085;
uniform float wave_strength : hint_range(0.0, 1.5) = 0.82;

uniform float ripple_density = 1.25;
uniform float ripple_speed = 1.35;
uniform float ripple_strength : hint_range(0.0, 1.0) = 0.36;

uniform float reflection_intensity : hint_range(0.0, 5.0) = 1.55;
uniform float reflection_distortion : hint_range(0.0, 1.5) = 0.48;
uniform vec2 skyline_uv_scale = vec2(0.010, 0.014);
uniform float skyline_scroll_offset = 0.0;

uniform vec3 neon_color_1 : source_color = vec3(0.08, 0.88, 1.0);
uniform vec3 neon_color_2 : source_color = vec3(1.0, 0.16, 0.62);
uniform vec3 neon_color_3 : source_color = vec3(1.0, 0.64, 0.16);

uniform float fresnel_power : hint_range(1.0, 8.0) = 2.4;
uniform float roughness_base : hint_range(0.02, 0.4) = 0.08;

varying vec3 v_world_pos;
varying float v_cam_dist;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.53);
	return fract(p.x * p.y);
}

vec2 river_ripples(vec2 p, float t) {
	vec2 accum = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		vec2 lp = p * (ripple_density + fi * 0.60) + vec2(fi * 9.3, fi * 5.7);
		vec2 cell = floor(lp);
		vec2 local = fract(lp) - 0.5;
		float rnd = hash21(cell + fi * 13.0);
		float phase = fract(t * (0.9 + 0.3 * rnd) + rnd * 6.2831);
		float dist = length(local);
		float ring = sin((dist - phase * 0.45) * 44.0) * exp(-abs(dist - phase * 0.45) * 24.0) * (1.0 - phase);
		accum += (local / max(dist, 0.001)) * ring;
	}
	return accum;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
}

void fragment() {
	vec2 flow_n = normalize(flow_dir + vec2(0.0001, 0.0));
	vec2 uv_a = v_world_pos.xz * wave_scale_a + flow_n * TIME * flow_speed;
	vec2 uv_b = v_world_pos.xz * wave_scale_b + vec2(flow_n.y, -flow_n.x) * TIME * flow_speed * 0.65 + flow_n * TIME * flow_speed * 0.45;

	// Dual-layer scrolling water normals
	vec3 na = texture(normal_tex, uv_a).rgb * 2.0 - 1.0;
	vec3 nb = texture(normal_tex, uv_b).rgb * 2.0 - 1.0;
	vec2 wave_xy = (na.xy * 0.58 + nb.xy * 0.42) * wave_strength;

	// Raindrop impact ripples (fade out in far distance to avoid aliasing)
	float near_ripple_w = 1.0 - smoothstep(160.0, 520.0, v_cam_dist);
	vec2 ripple_xy = river_ripples(v_world_pos.xz, TIME * ripple_speed) * ripple_strength * near_ripple_w;
	vec2 total_xy = wave_xy + ripple_xy;

	vec3 final_n = normalize(vec3(total_xy, 1.0));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// View & Fresnel: keep strong near-angle visibility while taming extreme far grazing blowout
	vec3 view_dir = normalize(VIEW);
	float ndotv = clamp(dot(normalize(NORMAL), view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);
	float far_tame = mix(1.0, 0.52, smoothstep(700.0, 2600.0, v_cam_dist));
	float refl_weight = mix(0.68, 0.96, fresnel) * far_tame;

	// Wave-broken shimmer & steep-angle wave crest highlights
	float wave_crest = smoothstep(0.35, 0.85, texture(noise_tex, uv_a * 0.95).r);
	float wave_spec = pow(clamp(dot(final_n, normalize(vec3(0.22, 0.42, 0.88))), 0.0, 1.0), 8.0);
	float shimmer = texture(noise_tex, vec2(
		v_world_pos.x * 0.055 + total_xy.x * 0.65,
		v_world_pos.z * 0.018 + total_xy.y * 1.45 - TIME * 0.24
	)).r;
	float broken_bars = smoothstep(0.22, 0.82, shimmer);

	// Uptown skyline reflection texture (clamped into active tower band v in [0.06, 0.62] so no dead black bands)
	vec2 refl_uv = vec2(
		v_world_pos.x * skyline_uv_scale.x + skyline_scroll_offset + total_xy.x * reflection_distortion * 0.18,
		0.08 + fract(v_world_pos.z * skyline_uv_scale.y + total_xy.y * reflection_distortion * 0.35) * 0.54
	);
	vec3 skyline_col = texture(skyline_mask_tex, refl_uv).rgb;

	// Mutually-exclusive vertical neon reflection columns (cyan / magenta / amber-gold)
	// Separated along X so colors stay vivid & distinct rather than adding into white
	float x_coord = v_world_pos.x * 0.022 + total_xy.x * 1.35;
	float col_phase = fract(x_coord);
	float w_cyan = smoothstep(0.04, 0.14, col_phase) * (1.0 - smoothstep(0.24, 0.34, col_phase));
	float w_mag  = smoothstep(0.36, 0.46, col_phase) * (1.0 - smoothstep(0.56, 0.66, col_phase));
	float w_gold = smoothstep(0.68, 0.78, col_phase) * (1.0 - smoothstep(0.88, 0.97, col_phase));

	// Secondary finer neon streaks between main towers
	float fine_phase = fract(v_world_pos.x * 0.058 + 0.37 + total_xy.x * 1.8);
	float fine_streak = smoothstep(0.42, 0.50, fine_phase) * (1.0 - smoothstep(0.52, 0.60, fine_phase));
	vec3 fine_col = mix(neon_color_1, neon_color_2, step(0.5, fract(v_world_pos.x * 0.013)));

	vec3 proc_neon = (neon_color_1 * w_cyan + neon_color_2 * w_mag + neon_color_3 * w_gold) * (0.45 + 0.95 * broken_bars)
		+ fine_col * fine_streak * 0.45 * broken_bars;

	// Combine ambient teal water sheen + skyline reflection + vivid neon reflection pillars
	vec3 water_sheen = mix(water_deep_color, water_shallow_color, wave_crest) * (0.65 + 0.95 * wave_spec);
	vec3 raw_refl = (skyline_col * (0.45 + 0.65 * broken_bars) + proc_neon * 0.85) * refl_weight;
	vec3 raw_emit = (raw_refl + water_sheen * 0.75) * reflection_intensity;

	// Reinhard soft-clamp + hard ceiling: completely eliminates distant pure-white blowout
	vec3 soft_emit = raw_emit / (vec3(1.0) + raw_emit * 0.65);
	EMISSION = min(soft_emit, vec3(1.45));

	float depth_noise = texture(noise_tex, v_world_pos.xz * 0.028 + flow_n * TIME * 0.04).r;
	ALBEDO = mix(water_deep_color, water_shallow_color, depth_noise * 0.55 + wave_crest * 0.35 + fresnel * 0.10);
	METALLIC = 0.18;
	ROUGHNESS = clamp(roughness_base + length(total_xy) * 0.07, 0.04, 0.30);
	SPECULAR = 0.92;
}
