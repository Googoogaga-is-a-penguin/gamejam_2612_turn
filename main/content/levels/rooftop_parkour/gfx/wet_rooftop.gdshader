shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// ============================================================================
// wet_rooftop.gdshader
// Rainy-night rooftop concrete / parking deck / steel skybridge surface shader.
// Features:
//  - Procedural concrete / diamond-plate / asphalt texture + tangent normal map
//  - Dynamic puddle mask with multi-layer expanding raindrop ripples
//  - Wet mirror-like specular & fake neon glow reflections (no extra lights!)
//  - Dual-pipeline compatible: Godot 4.7.2 gl_compatibility & forward_plus
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 base_tint : source_color = vec3(0.78, 0.82, 0.88);
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform bool use_world_uv = true;
uniform float world_uv_scale = 0.25;

uniform float metallic_base : hint_range(0.0, 1.0) = 0.08;
uniform float roughness_dry : hint_range(0.05, 1.0) = 0.68;
uniform float roughness_wet : hint_range(0.02, 0.4) = 0.06;
uniform float normal_depth : hint_range(0.0, 2.0) = 1.0;

uniform float wetness : hint_range(0.0, 1.0) = 0.82;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.58;
uniform float puddle_scale = 0.14;
uniform float ripple_density = 2.4;
uniform float ripple_speed = 1.15;
uniform float ripple_strength : hint_range(0.0, 1.0) = 0.45;

uniform vec3 neon_reflect_color_a : source_color = vec3(0.12, 0.82, 1.0);
uniform vec3 neon_reflect_color_b : source_color = vec3(1.0, 0.18, 0.62);
uniform float neon_reflect_intensity : hint_range(0.0, 3.0) = 0.55;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_color;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec2 compute_ripples(vec2 p, float t) {
	vec2 accum = vec2(0.0);
	// Two offset cellular layers of expanding raindrop rings
	for (int layer = 0; layer < 2; layer++) {
		float f_layer = float(layer);
		vec2 lp = p * (ripple_density + f_layer * 0.75) + vec2(f_layer * 13.7, f_layer * 7.3);
		vec2 cell = floor(lp);
		vec2 local = fract(lp) - 0.5;
		float rnd = hash21(cell + vec2(f_layer * 19.1, 3.7));
		vec2 center = (vec2(hash21(cell + 1.3), hash21(cell + 5.7)) - 0.5) * 0.45;
		vec2 diff = local - center;
		float dist = length(diff);
		float phase = fract(t * (0.85 + 0.35 * rnd) + rnd * 6.2831);
		float radius = phase * 0.48;
		float ring_delta = dist - radius;
		float wave = sin(ring_delta * 52.0) * exp(-abs(ring_delta) * 28.0) * (1.0 - phase) * smoothstep(0.01, 0.06, dist);
		vec2 dir = diff / max(dist, 0.001);
		accum += dir * wave;
	}
	return accum;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_color = COLOR.rgb;
}

void fragment() {
	vec2 surf_uv = use_world_uv ? (v_world_pos.xz * world_uv_scale * uv_scale) : (UV * uv_scale);

	vec3 tex_col = texture(albedo_tex, surf_uv).rgb * base_tint;
	vec3 tex_norm = texture(normal_tex, surf_uv).rgb * 2.0 - 1.0;
	float tex_rough = texture(roughness_tex, surf_uv).r;

	// Puddle distribution (only on upward-facing surfaces)
	float up_mask = smoothstep(0.55, 0.85, v_world_normal.y);
	float n_large = texture(noise_tex, v_world_pos.xz * puddle_scale).r;
	float n_mid = texture(noise_tex, v_world_pos.xz * puddle_scale * 2.7 + vec2(0.37, 0.71)).r;
	float puddle_field = n_large * 0.68 + n_mid * 0.32;
	float threshold = mix(0.88, 0.28, puddle_amount);
	float puddle_mask = smoothstep(threshold - 0.08, threshold + 0.08, puddle_field) * wetness * up_mask;

	// Animated raindrop ripples inside puddles
	vec2 ripple_n = compute_ripples(v_world_pos.xz, TIME * ripple_speed) * ripple_strength * puddle_mask;

	// Wet concrete/asphalt darkens via internal light trapping
	float damp = clamp(wetness * 0.55 + puddle_mask * 0.45, 0.0, 1.0);
	vec3 albedo = tex_col * mix(1.0, 0.46, damp) * mix(vec3(1.0), v_color, 0.3);

	// Blend base normal map (flattened in puddles) with ripple normal perturbation
	vec2 flat_base_xy = tex_norm.xy * (1.0 - puddle_mask * 0.88);
	vec3 final_n = normalize(vec3(flat_base_xy + ripple_n, max(tex_norm.z, 0.35)));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_depth;

	// Roughness & Specular
	float dry_r = clamp(tex_rough * roughness_dry, 0.08, 0.96);
	float damp_r = mix(dry_r, roughness_wet + 0.12, wetness * 0.55);
	ROUGHNESS = mix(damp_r, roughness_wet, puddle_mask);
	METALLIC = mix(metallic_base, max(metallic_base, 0.14), puddle_mask);
	SPECULAR = mix(0.5, 0.92, clamp(wetness * 0.5 + puddle_mask * 0.5, 0.0, 1.0));

	// Shimmering cyberpunk neon reflections on wet puddles (shader-driven, zero OmniLights)
	vec3 view_dir = normalize(VIEW);
	float ndotv = clamp(dot(normalize(NORMAL), view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.2);

	vec2 refl_coord = v_world_pos.xz * 0.045 + ripple_n * 0.65;
	float refl_band_a = smoothstep(0.42, 0.78, texture(noise_tex, refl_coord + vec2(0.0, TIME * 0.015)).r);
	float refl_band_b = smoothstep(0.48, 0.82, texture(noise_tex, refl_coord * 1.35 + vec2(0.52, -TIME * 0.012)).r);
	vec3 neon_glow = (neon_reflect_color_a * refl_band_a + neon_reflect_color_b * refl_band_b * 0.85);
	float puddle_shine = (0.18 + 0.82 * fresnel) * (puddle_mask * 0.85 + wetness * 0.15 * up_mask);

	ALBEDO = albedo;
	EMISSION = neon_glow * neon_reflect_intensity * puddle_shine;
}
