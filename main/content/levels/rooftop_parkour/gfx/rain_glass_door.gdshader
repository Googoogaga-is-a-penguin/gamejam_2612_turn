shader_type spatial;
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// rain_glass_door.gdshader
// Translucent rainy-night glass door & curtain wall shader.
// Designed for Building 2's locked parking-deck glass door:
//  - Animated sliding raindrop beads & trails perturbing tangent-space normal
//  - Crisp Fresnel sky & cyberpunk neon glint reflections
//  - High straight-on clarity so interior office/props behind the door remain
//    clearly visible in BOTH gl_compatibility and forward_plus.
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 glass_tint : source_color = vec3(0.08, 0.16, 0.22);
uniform vec3 reflection_color : source_color = vec3(0.28, 0.56, 0.72);
uniform vec3 neon_glint_color : source_color = vec3(0.22, 0.92, 1.0);

uniform float base_alpha : hint_range(0.05, 0.85) = 0.22;
uniform float fresnel_alpha_boost : hint_range(0.0, 0.75) = 0.42;
uniform float fresnel_power : hint_range(1.0, 8.0) = 3.2;
uniform float reflection_strength : hint_range(0.0, 2.5) = 0.75;

uniform vec2 rain_grid = vec2(6.0, 3.0);
uniform float rain_speed = 0.55;
uniform float drop_normal_strength : hint_range(0.0, 1.5) = 0.72;
uniform float edge_condensation : hint_range(0.0, 1.0) = 0.22;
uniform vec2 uv_scale = vec2(1.0, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Returns vec3(normal_dx, normal_dy, drop_mask) for animated sliding raindrops
vec3 rain_layer(vec2 uv, float t) {
	vec2 aspect = vec2(2.0, 1.0);
	vec2 st = uv * rain_grid * aspect;
	st.y += t * 0.25;

	vec2 id = floor(st);
	vec2 gv = fract(st) - 0.5;

	float n = hash21(id);
	float local_t = t + n * 6.28318;

	// Horizontal wiggle as drop slides down
	float w = uv.y * 10.0;
	float x = (n - 0.5) * 0.72;
	x += (0.36 - abs(x)) * sin(3.0 * w) * pow(sin(w), 6.0) * 0.42;

	// Sawtooth-like slow-then-fast downward slide
	float y = -sin(local_t + sin(local_t + sin(local_t) * 0.5)) * 0.42;
	y -= (gv.x - x) * (gv.x - x);

	vec2 drop_pos = (gv - vec2(x, y)) / aspect;
	float drop_dist = length(drop_pos);
	float drop_mask = smoothstep(0.055, 0.025, drop_dist);

	// Trailing micro-beads above the sliding drop
	vec2 trail_pos = (gv - vec2(x, local_t * 0.25)) / aspect;
	trail_pos.y = (fract(trail_pos.y * 8.0) - 0.5) / 8.0;
	float trail_dist = length(trail_pos);
	float fog_trail = smoothstep(-0.05, 0.05, drop_pos.y);
	fog_trail *= smoothstep(0.5, y, gv.y);
	float trail_mask = smoothstep(0.032, 0.012, trail_dist) * fog_trail;

	vec2 n_offset = drop_pos * drop_mask * 14.0 + trail_pos * trail_mask * 8.0;
	return vec3(n_offset, clamp(drop_mask + trail_mask * 0.7, 0.0, 1.0));
}

void fragment() {
	vec2 uv = UV * uv_scale;

	vec3 tex_albedo = texture(albedo_tex, uv).rgb;
	vec3 tex_norm = texture(normal_tex, uv).rgb * 2.0 - 1.0;
	float mist_noise = texture(noise_tex, uv * 1.4).r;

	// Two layers of sliding rain droplets
	vec3 r1 = rain_layer(uv, TIME * rain_speed);
	vec3 r2 = rain_layer(uv * 1.45 + vec2(0.31, 0.17), TIME * rain_speed * 0.78);
	vec2 rain_n = (r1.xy + r2.xy * 0.65) * drop_normal_strength;
	float drop_mask = clamp(r1.z + r2.z * 0.65, 0.0, 1.0);

	// Edge condensation (keeps center crystal clear for seeing interior behind door)
	vec2 edge_d = min(UV, 1.0 - UV);
	float border_mist = (1.0 - smoothstep(0.03, 0.18, min(edge_d.x, edge_d.y))) * edge_condensation * (0.6 + 0.4 * mist_noise);
	// Clear streaks where drops wipe away condensation
	float fog_amount = clamp(border_mist * (1.0 - drop_mask * 0.85), 0.0, 0.65);

	// Fresnel reflection
	vec3 view_dir = normalize(VIEW);
	float ndotv = clamp(dot(normalize(NORMAL), view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	// Tangent-space normal perturbation
	vec3 final_n = normalize(vec3(tex_norm.xy * 0.25 + rain_n, max(tex_norm.z, 0.45)));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// Subtle neon rim catch on raindrop edges + grazing reflection
	float drop_glint = clamp(length(rain_n) * 1.8, 0.0, 1.0);
	vec3 refl_tint = mix(reflection_color, neon_glint_color, clamp(fresnel * 0.6 + drop_glint * 0.5, 0.0, 1.0));

	ALBEDO = mix(glass_tint * (0.75 + 0.25 * tex_albedo), vec3(0.45, 0.55, 0.62), fog_amount * 0.45);
	METALLIC = 0.08;
	ROUGHNESS = clamp(0.04 + fog_amount * 0.35 - drop_mask * 0.03, 0.02, 0.45);
	SPECULAR = 0.92;
	EMISSION = refl_tint * reflection_strength * (fresnel * 0.72 + drop_glint * 0.48);

	// Keep center transparency high so interior behind the locked glass door is clearly visible
	ALPHA = clamp(base_alpha + fresnel * fresnel_alpha_boost + fog_amount * 0.35 + drop_mask * 0.18, 0.08, 0.88);
}
