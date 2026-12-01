shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// ============================================================================
// volumetric_cloud.gdshader
// Multi-layer volumetric rainstorm cloud shader for >=80m high-altitude cloud
// deck and final skyscraper cloud-piercing experience.
// Cinematic Blade Runner 2049 rainy-night palette:
//  - Deep charcoal steel-blue storm cloud base + muted overcast moonlight
//  - Restrained cold blue-gray & subtle warm amber urban light-pollution glow
//    blended smoothly via low-frequency base noise (zero purple/green tie-dye!)
//  - Optimized for CPU gl_compatibility: 2 texture fetches per fragment,
//    vertex-interpolated height & camera-proximity fade, branchless radial mask.
// ============================================================================

uniform sampler2D cloud_noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 cloud_base_color : source_color = vec3(0.055, 0.068, 0.095);
uniform vec3 moonlight_color : source_color = vec3(0.18, 0.22, 0.30);
uniform vec3 underglow_color_a : source_color = vec3(0.09, 0.14, 0.22);
uniform vec3 underglow_color_b : source_color = vec3(0.18, 0.13, 0.11);
uniform float underglow_strength : hint_range(0.0, 2.0) = 0.38;

uniform float cloud_scale = 0.008;
uniform float detail_scale = 0.022;
uniform vec2 drift_speed_a = vec2(0.006, 0.003);
uniform vec2 drift_speed_b = vec2(-0.004, 0.005);

uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.56;
uniform float cloud_density : hint_range(0.0, 1.5) = 0.60;
uniform float edge_softness : hint_range(0.05, 0.8) = 0.36;

// World-height band for city underglow tint (clouds closer to 80m catch more city light pollution)
uniform float underglow_height_min = 75.0;
uniform float underglow_height_max = 155.0;

// Smoothly dissolve cloud slab when camera passes right through it
uniform float camera_fade_near = 3.5;
uniform float camera_fade_far = 16.0;
uniform bool use_radial_uv_fade = true;

varying vec2 v_world_xz;
varying float v_height_t;
varying float v_near_veil;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_xz = world_pos.xz;
	v_height_t = clamp(
		(world_pos.y - underglow_height_min) / max(underglow_height_max - underglow_height_min, 1.0),
		0.0,
		1.0
	);
	float cam_dist = length(CAMERA_POSITION_WORLD - world_pos);
	float cam_fade = smoothstep(camera_fade_near, camera_fade_far, cam_dist);
	v_near_veil = mix(0.18, 1.0, cam_fade);
}

void fragment() {
	// 2-tap drifting noise (broad macro billow + gentle wisp detail)
	float base_n = texture(cloud_noise_tex, v_world_xz * cloud_scale + drift_speed_a * TIME).r;
	float detail_n = texture(detail_noise_tex, v_world_xz * detail_scale + drift_speed_b * TIME).r;
	float billow = base_n * 0.74 + detail_n * 0.26;

	// Soft, natural overcast cumulus density curve (no harsh high-contrast bands)
	float threshold = mix(0.82, 0.16, cloud_coverage);
	float raw_density = smoothstep(threshold - edge_softness, threshold + edge_softness, billow);
	float density = raw_density * (0.65 + 0.35 * raw_density);

	// Branchless squared-distance radial UV fade (no sqrt)
	vec2 uv_centered = UV - vec2(0.5);
	float dist_sq = dot(uv_centered, uv_centered) * 4.0;
	float radial_mask = mix(1.0, 1.0 - smoothstep(0.16, 0.96, dist_sq), float(use_radial_uv_fade));

	// Grazing angle soft transition
	float ndotv = abs(dot(NORMAL, VIEW));
	float angle_fade = smoothstep(0.05, 0.42, ndotv);

	// Broad, restrained urban light-pollution underglow driven by macro base_n (zero high-freq blotches)
	vec3 city_glow = mix(underglow_color_a, underglow_color_b, smoothstep(0.25, 0.80, base_n));
	float top_lit = clamp(0.42 + base_n * 0.46 - detail_n * 0.16, 0.0, 1.0);
	vec3 lit_cloud = mix(cloud_base_color, moonlight_color, top_lit * (0.30 + 0.55 * v_height_t));

	float underglow_weight = (1.0 - v_height_t * 0.72) * (0.40 + 0.60 * (1.0 - density * 0.45));
	ALBEDO = lit_cloud + city_glow * underglow_strength * underglow_weight;
	ALPHA = clamp(density * radial_mask * angle_fade * v_near_veil * cloud_density, 0.0, 0.78);
}
