shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// ============================================================================
// cyber_building_facade.gdshader
// Realistic cyberpunk skyscraper curtain-wall & concrete/metal facade shader.
// CPU/llvmpipe-optimized & MultiMesh non-uniform-scale safe:
//  - Computes true world-space geometric face normal via screen-space
//    derivatives (dFdx/dFdy of world_pos) with MODEL_NORMAL_MATRIX fallback,
//    completely eliminating MultiMesh non-uniform-scale & smoothed-corner
//    normal distortion (no black walls on scaled unit-cube MultiMeshes!).
//  - Single dominant-axis Box UV projection (1 Albedo + 1 Normal + 1 Roughness
//    + 1 Rain Noise fetch; zero 3x triplanar overhead).
//  - Single-layer interior parallax skipped on roofs, walls, unlit windows, or
//    when parallax_depth <= 0.01.
//  - Soft HDR highlight compression prevents harsh white blowout.
//  - Dual-pipeline compatible: Godot 4.7.2 gl_compatibility & forward_plus.
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform float uptown_factor : hint_range(0.0, 1.0) = 0.0;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform bool use_world_triplanar = true;
uniform float world_uv_scale = 0.125;

uniform vec3 downtown_tint : source_color = vec3(0.32, 0.36, 0.42);
uniform vec3 uptown_tint : source_color = vec3(0.16, 0.22, 0.30);
uniform vec3 frame_color : source_color = vec3(0.08, 0.095, 0.12);

uniform vec2 window_grid = vec2(3.0, 2.0);
uniform vec2 window_border = vec2(0.14, 0.18);
uniform float window_lit_ratio : hint_range(0.0, 1.0) = 0.42;
uniform float parallax_depth : hint_range(0.0, 1.5) = 0.55;
uniform float emission_strength : hint_range(0.0, 10.0) = 2.6;

uniform vec3 downtown_win_color_a : source_color = vec3(0.35, 0.68, 0.78);
uniform vec3 downtown_win_color_b : source_color = vec3(0.88, 0.58, 0.28);
uniform vec3 uptown_win_color_a : source_color = vec3(0.22, 0.88, 1.0);
uniform vec3 uptown_win_color_b : source_color = vec3(1.0, 0.26, 0.68);
uniform vec3 uptown_win_color_c : source_color = vec3(1.0, 0.82, 0.48);

uniform float neon_band_strength : hint_range(0.0, 6.0) = 1.6;
uniform vec3 neon_band_color : source_color = vec3(0.15, 0.90, 1.0);
uniform float neon_band_spacing = 12.0;

uniform float wetness : hint_range(0.0, 1.0) = 0.72;
uniform float rain_streak_intensity : hint_range(0.0, 1.0) = 0.55;
uniform float rain_speed = 0.65;
uniform float normal_depth : hint_range(0.0, 2.0) = 1.0;
uniform float building_seed = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_color;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	float n = hash21(p);
	return vec2(n, hash21(p + n * 17.31));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Use MODEL_NORMAL_MATRIX (inverse-transpose) so non-uniform MultiMesh scaling never skews normals
	vec3 wn = MODEL_NORMAL_MATRIX * NORMAL;
	float wn_len = length(wn);
	v_world_normal = (wn_len > 0.0001) ? (wn / wn_len) : vec3(0.0, 0.0, 1.0);
	v_color = COLOR.rgb;
}

void fragment() {
	// True geometric face normal in world space: immune to smoothed box-corner normals & non-uniform scale
	vec3 dpdx = dFdx(v_world_pos);
	vec3 dpdy = dFdy(v_world_pos);
	vec3 cross_n = cross(dpdx, dpdy);
	float cross_len = length(cross_n);
	vec3 face_n = (cross_len > 0.00001) ? (cross_n / cross_len) : normalize(v_world_normal);

	float is_roof = step(0.72, abs(face_n.y));

	// Single dominant-axis world-space Box UV (1 texture fetch per map, zero 3x triplanar cost)
	vec2 base_uv = UV * uv_scale;
	if (use_world_triplanar) {
		vec3 abs_n = abs(face_n);
		if (abs_n.x > abs_n.z && abs_n.x > abs_n.y) {
			base_uv = vec2(v_world_pos.z, v_world_pos.y) * world_uv_scale * uv_scale;
		} else if (abs_n.z >= abs_n.x && abs_n.z > abs_n.y) {
			base_uv = vec2(v_world_pos.x, v_world_pos.y) * world_uv_scale * uv_scale;
		} else {
			base_uv = v_world_pos.xz * world_uv_scale * uv_scale;
		}
	}

	// Single-pass procedural texture fetches (1 Albedo + 1 Normal + 1 Roughness + 1 Rain Noise)
	vec3 tex_albedo = texture(albedo_tex, base_uv).rgb;
	vec3 tex_normal = texture(normal_tex, base_uv).rgb * 2.0 - 1.0;
	float tex_rough = texture(roughness_tex, base_uv).r;
	float streak_sample = texture(noise_tex, vec2(base_uv.x * 4.5, base_uv.y * 0.45 + TIME * rain_speed * 0.16)).r;

	// Architectural panel seams
	vec2 panel_uv = base_uv * window_grid;
	vec2 panel_f = fract(panel_uv);
	vec2 panel_id = floor(panel_uv);
	vec2 seam_d = min(panel_f, 1.0 - panel_f);
	float seam_mask = 1.0 - smoothstep(0.015, 0.04, min(seam_d.x, seam_d.y));

	// Window aperture mask (only on vertical walls, never on roofs)
	vec2 win_edge = smoothstep(window_border, window_border + vec2(0.025), panel_f)
		* smoothstep(window_border, window_border + vec2(0.025), 1.0 - panel_f);
	float win_mask = win_edge.x * win_edge.y * (1.0 - is_roof);

	// Rain streaks sliding down vertical walls
	float rain_rivulet = smoothstep(0.54, 0.86, streak_sample) * rain_streak_intensity * (1.0 - is_roof);

	// Fresnel for glass & wet sheen
	vec3 view_dir = normalize(VIEW);
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), view_dir), 0.0, 1.0), 3.0);
	vec3 glass_reflect = mix(vec3(0.06, 0.12, 0.18), vec3(0.18, 0.35, 0.52), uptown_factor) * (0.35 + 0.65 * fresnel);

	// Window interior lighting (single-layer parallax only on lit windows when parallax_depth > 0.01)
	vec3 win_emit = vec3(0.0);
	if (win_mask > 0.001) {
		float bldg_hash = floor(v_world_pos.x * 0.018) * 7.3 + floor(v_world_pos.z * 0.018) * 11.9 + building_seed * 13.7;
		float room_seed = hash21(panel_id + vec2(bldg_hash, floor(panel_id.y * 0.5)));
		float effective_lit_ratio = mix(window_lit_ratio * 0.82, clamp(window_lit_ratio + 0.34, 0.0, 0.90), uptown_factor);
		float is_lit = step(1.0 - effective_lit_ratio, room_seed);

		if (is_lit > 0.5) {
			vec2 win_uv = clamp((panel_f - window_border) / max(vec2(1.0) - 2.0 * window_border, vec2(0.01)), 0.0, 1.0);
			vec2 room_rand = hash22(panel_id + vec2(bldg_hash * 0.31, 19.4));

			vec2 back_uv = win_uv;
			if (parallax_depth > 0.01) {
				vec3 ts_view = vec3(
					dot(view_dir, normalize(TANGENT)),
					dot(view_dir, normalize(BINORMAL)),
					max(abs(dot(view_dir, normalize(NORMAL))), 0.22)
				);
				back_uv = clamp(win_uv - (ts_view.xy / ts_view.z) * parallax_depth * 0.38, 0.0, 1.0);
			}

			// Single-layer room ceiling glow, floor shade, pillar & blinds
			float ceiling_glow = smoothstep(0.62, 0.96, back_uv.y);
			float floor_shade = smoothstep(0.0, 0.26, back_uv.y);
			float back_pillar = smoothstep(0.08, 0.02, abs(back_uv.x - (0.25 + room_rand.x * 0.5)));
			float blinds = step(0.62, room_rand.y) * step(0.50 + room_rand.x * 0.22, win_uv.y) * 0.42;

			vec3 dt_col = mix(downtown_win_color_a, downtown_win_color_b, step(0.58, room_rand.x));
			vec3 ut_col = mix(uptown_win_color_a, uptown_win_color_b, step(0.42, room_rand.x));
			ut_col = mix(ut_col, uptown_win_color_c, step(0.74, room_rand.y));
			vec3 room_col = mix(dt_col, ut_col, uptown_factor);

			float flicker = (room_rand.y > 0.92) ? (0.74 + 0.26 * sin(TIME * 9.0 + room_seed * 40.0)) : 1.0;
			float room_lum = (0.48 + 0.65 * ceiling_glow) * (0.50 + 0.50 * floor_shade)
				* (1.0 - back_pillar * 0.38) * (1.0 - blinds) * (0.70 + 0.45 * room_rand.y) * flicker;

			float hdr_scale = emission_strength * mix(0.85, 1.45, uptown_factor);
			vec3 raw_emit = room_col * room_lum * hdr_scale + glass_reflect * (0.15 + 0.25 * uptown_factor);
			// Soft highlight compression to preserve saturated cyberpunk color without blowing out to white
			win_emit = raw_emit / (vec3(1.0) + raw_emit * 0.28);
		} else {
			win_emit = glass_reflect * (0.25 + 0.45 * uptown_factor);
		}
	}

	// Horizontal architectural neon accent band
	float band_phase = fract(v_world_pos.y / max(neon_band_spacing, 1.0));
	float band_line = smoothstep(0.028, 0.0, abs(band_phase - 0.5)) * (1.0 - is_roof);
	vec3 neon_band_emit = neon_band_color * band_line * neon_band_strength * mix(0.25, 1.25, uptown_factor);

	// Combine wall and window surface properties
	vec3 wall_tint = mix(downtown_tint, uptown_tint, uptown_factor);
	vec3 wall_col = tex_albedo * wall_tint * (0.82 + 0.36 * tex_rough);
	wall_col = mix(wall_col, frame_color, seam_mask * 0.85);
	float wet_mask = clamp(wetness * (0.65 + 0.55 * rain_rivulet), 0.0, 1.0);
	wall_col *= mix(1.0, 0.58, wet_mask);

	vec3 window_albedo = mix(vec3(0.02, 0.035, 0.05), vec3(0.04, 0.06, 0.09), uptown_factor) + glass_reflect * 0.25;
	ALBEDO = mix(wall_col, window_albedo, win_mask) * mix(vec3(1.0), v_color, 0.35);

	float wall_metallic = mix(0.32, 0.72, uptown_factor) * (1.0 - seam_mask * 0.4);
	METALLIC = mix(wall_metallic, 0.18, win_mask);

	float wall_rough = clamp(tex_rough * mix(0.68, 0.38, uptown_factor) - wet_mask * 0.28 + seam_mask * 0.15, 0.08, 0.92);
	float win_rough = clamp(0.07 + (1.0 - rain_rivulet) * 0.06, 0.04, 0.25);
	ROUGHNESS = mix(wall_rough, win_rough, win_mask);
	SPECULAR = mix(0.55, 0.85, max(win_mask, wet_mask));

	// Perturb tangent-space normal with seams & rain streaks
	vec2 proc_n = vec2(step(0.5, panel_f.x) * 2.0 - 1.0, step(0.5, panel_f.y) * 2.0 - 1.0) * seam_mask * 0.35
		+ vec2((streak_sample - 0.5) * 0.42, 0.0) * rain_rivulet;
	vec3 final_n = normalize(vec3(mix(tex_normal.xy, vec2(0.0), win_mask * 0.85) + proc_n, max(tex_normal.z, 0.25)));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_depth;

	EMISSION = win_emit * win_mask + neon_band_emit * (1.0 - win_mask * 0.6);
}
