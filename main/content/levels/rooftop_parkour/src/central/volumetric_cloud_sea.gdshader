shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled, fog_disabled;

// True 3D Raymarched Volumetric Cloud Sea (260m..404m) for Upper City & Central Megatower.
// Uses progressive near-to-far step sizing + Interleaved Gradient Noise jitter (zero contour
// banding at any grazing angle), multi-scale C++ 3D Perlin-Worley & cellular erosion textures,
// dual-lobe Henyey-Greenstein silver-lining scattering, and Reverse-Z depth clamping.

uniform sampler3D u_shape_tex : repeat_enable, filter_linear;
uniform sampler3D u_detail_tex : repeat_enable, filter_linear;
uniform sampler2D u_weather_tex : repeat_enable, filter_linear;
uniform sampler2D u_depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec3 u_box_half = vec3(2600.0, 72.0, 2800.0);
uniform vec2 u_tower_xz_local = vec2(0.0, 750.0);
uniform float u_unit = 1.8281536;

uniform vec3 u_sun_dir = vec3(-0.22, 0.66, -0.72);
uniform vec3 u_moon_color : source_color = vec3(0.58, 0.75, 1.00);
uniform vec3 u_sky_zenith : source_color = vec3(0.068, 0.112, 0.210);
uniform vec3 u_shadow_deep : source_color = vec3(0.012, 0.020, 0.046);
uniform vec3 u_cyan : source_color = vec3(0.14, 0.85, 1.00);
uniform vec3 u_magenta : source_color = vec3(1.00, 0.22, 0.64);
uniform vec3 u_amber : source_color = vec3(1.00, 0.74, 0.38);
uniform vec3 u_haze_color : source_color = vec3(0.016, 0.026, 0.052);

uniform float u_coverage : hint_range(0.0, 1.0) = 0.62;
uniform float u_density_scale : hint_range(0.005, 0.12) = 0.044;
uniform float u_drift_speed = 1.0;

varying vec3 v_pos_box;
varying vec3 v_cam_box;

float remap01(float v, float lo, float hi) {
	return clamp((v - lo) / max(hi - lo, 0.0001), 0.0, 1.0);
}

float hg_phase(float cos_t, float g) {
	float g2 = g * g;
	float denom = max(1.0 + g2 - 2.0 * g * cos_t, 0.001);
	return (1.0 - g2) / (4.0 * 3.14159265 * pow(denom, 1.5));
}

float dual_hg_phase(float cos_t) {
	return mix(hg_phase(cos_t, -0.30), hg_phase(cos_t, 0.66), 0.74);
}

vec2 intersect_box(vec3 ro, vec3 rd, vec3 half_ext) {
	vec3 inv_d = 1.0 / (rd + vec3(
		rd.x >= 0.0 ? 1e-6 : -1e-6,
		rd.y >= 0.0 ? 1e-6 : -1e-6,
		rd.z >= 0.0 ? 1e-6 : -1e-6
	));
	vec3 t0 = (-half_ext - ro) * inv_d;
	vec3 t1 = (half_ext - ro) * inv_d;
	vec3 tmin = min(t0, t1);
	vec3 tmax = max(t0, t1);
	return vec2(max(max(tmin.x, tmin.y), tmin.z), min(min(tmax.x, tmax.y), tmax.z));
}

float sample_cloud_density(vec3 p, float dist_m, bool use_detail, out float out_h01, out float out_weather) {
	float h01 = clamp((p.y + u_box_half.y) / (2.0 * u_box_half.y), 0.0, 1.0);
	out_h01 = h01;

	vec2 edge_ratio = abs(p.xz) / u_box_half.xz;
	float box_fade = 1.0 - smoothstep(0.72, 0.99, max(edge_ratio.x, edge_ratio.y));
	if (box_fade <= 0.002) {
		out_weather = 0.0;
		return 0.0;
	}

	float t = TIME * u_drift_speed;
	vec2 wind2 = vec2(t * 0.0036, t * 0.0019);
	float w_macro = textureLod(u_weather_tex, p.xz * 0.00028 + wind2 * 0.40, 0.0).r;
	float w_meso = textureLod(u_weather_tex, p.xz * 0.00074 - wind2 * 0.32 + vec2(0.41, 0.67), 0.0).r;
	float w_mix = clamp(w_macro * 0.64 + w_meso * 0.44, 0.0, 1.0);
	out_weather = w_mix;

	float local_top = mix(0.42, 0.98, smoothstep(0.22, 0.78, w_mix));
	float local_bot = mix(0.05, 0.19, w_meso);
	if (h01 <= local_bot || h01 >= local_top) {
		return 0.0;
	}

	float h_rel = (h01 - local_bot) / max(local_top - local_bot, 0.05);
	float anvil = smoothstep(0.0, 0.20, h_rel) * (1.0 - smoothstep(0.56, 1.0, h_rel));

	vec3 wind3 = vec3(t * 0.0050, t * 0.0008, t * 0.0028);
	// Dual-octave 3D cellular-billow lookup breaks macro smoothness into crisp cauliflower domes.
	float b_coarse = textureLod(u_shape_tex, p * vec3(0.00105, 0.0042, 0.00105) + wind3, 0.0).r;
	float b_med = textureLod(u_shape_tex, p * vec3(0.00235, 0.0078, 0.00235) - wind3 * 1.4 + vec3(0.29, 0.13, 0.51), 0.0).r;
	float billow = b_coarse * 0.66 + b_med * 0.34;

	float cov_cut = clamp(1.0 - u_coverage * (0.52 + 0.76 * w_mix), 0.18, 0.82);
	float dens = remap01(billow * anvil, cov_cut * 0.70, 0.94);
	if (dens <= 0.001) {
		return 0.0;
	}

	if (use_detail && dist_m < 1850.0) {
		float det_fade = 1.0 - smoothstep(750.0, 1850.0, dist_m);
		vec3 det_uvw = p * 0.0058 - wind3 * 2.5 + vec3(b_coarse * 0.22, b_med * 0.15, w_meso * 0.18);
		float det = textureLod(u_detail_tex, det_uvw, 0.0).r;
		float erode = mix(det, 1.0 - det, clamp(h_rel * 1.25, 0.0, 1.0));
		dens = remap01(dens, erode * 0.44 * det_fade, 1.0);
	}

	float d_tower = length(p.xz - u_tower_xz_local);
	float tower_collar = smoothstep(26.0, 74.0, d_tower);
	return dens * (0.64 + 0.56 * smoothstep(0.14, 0.70, h_rel)) * box_fade * tower_collar;
}

void vertex() {
	mat4 inv_m = inverse(MODEL_MATRIX);
	v_pos_box = VERTEX;
	v_cam_box = (inv_m * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	vec3 ro = v_cam_box;
	vec3 rd = normalize(v_pos_box - v_cam_box);

	vec2 hit = intersect_box(ro, rd, u_box_half);
	if (hit.y <= 0.0 || hit.x >= hit.y) {
		discard;
	}

	float t_start = max(hit.x, 0.0);
	float t_end = hit.y;

	float raw_d = textureLod(u_depth_tex, SCREEN_UV, 0.0).x;
	if (raw_d > 0.00001) {
		vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		vec4 vpos = INV_PROJECTION_MATRIX * ndc;
		vpos.xyz /= vpos.w;
		vec3 w_solid = (INV_VIEW_MATRIX * vec4(vpos.xyz, 1.0)).xyz;
		t_end = min(t_end, length(w_solid - CAMERA_POSITION_WORLD) / u_unit);
	}

	if (t_end <= t_start + 0.05) {
		discard;
	}

	float span = min(t_end - t_start, 2100.0);
	t_end = t_start + span;

	bool inside_box = hit.x < 0.0;
	int max_steps = inside_box ? 28 : 26;

	// Progressive step size: fine near-camera steps (eliminates all grazing slice contours!)
	// smoothly expanding with ray distance.
	float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float avg_step = span / float(max_steps);
	float first_step = min(avg_step, 18.0);
	float t = t_start + ign * first_step;

	vec3 sun_dir = normalize(u_sun_dir);
	float phase = dual_hg_phase(dot(rd, sun_dir));

	float transmittance = 1.0;
	vec3 accum_light = vec3(0.0);

	for (int i = 0; i < 28; i++) {
		if (i >= max_steps || t >= t_end || transmittance < 0.018) {
			break;
		}
		float prog = float(i) / float(max_steps - 1);
		float cur_step = mix(min(avg_step * 0.55, 16.0), avg_step * 1.45, prog);
		cur_step = clamp(cur_step, 4.0, max(t_end - t, 4.0));

		vec3 pos = ro + rd * t;
		float h01 = 0.0;
		float w_cov = 0.0;
		float dens = sample_cloud_density(pos, t, true, h01, w_cov);

		if (dens > 0.002) {
			float h_s = 0.0;
			float w_s = 0.0;
			float d_sun = sample_cloud_density(pos + sun_dir * 30.0, t + 1200.0, false, h_s, w_s);
			float light_tau = (d_sun * 38.0 + dens * (1.0 - h01) * 20.0) * u_density_scale * 1.45;

			float sun_trans = exp(-light_tau) * 0.68 + exp(-light_tau * 0.24) * 0.36;
			float powder = 1.0 - 0.54 * exp(-dens * 3.8);
			vec3 direct_moon = u_moon_color * (sun_trans * powder * (0.42 + 1.95 * phase));

			vec3 ambient_sky = mix(u_shadow_deep, u_sky_zenith, smoothstep(0.08, 0.92, h01));

			float d_tw = length(pos.xz - u_tower_xz_local);
			float district_wave = 0.5 + 0.5 * sin(pos.x * 0.0024 + cos(pos.z * 0.0021) * 1.8 + w_cov * 2.6);
			vec3 city_neon = mix(u_cyan, u_magenta, smoothstep(0.28, 0.72, district_wave));
			float tower_halo = exp(-d_tw / 340.0);
			city_neon = mix(city_neon, mix(u_cyan, u_amber, 0.48), tower_halo * 0.70);

			// Localized nocturnal underglow concentrated at thin cloud bases & Central Tower shaft.
			float under_weight = pow(1.0 - h01, 2.25) * (0.32 + 0.68 * exp(-dens * 2.2));
			float city_footprint = (1.0 - smoothstep(1300.0, 2500.0, length(pos.xz))) * (0.50 + 0.65 * tower_halo);
			vec3 S = ambient_sky + direct_moon + city_neon * (under_weight * city_footprint * 0.24);

			float dt_int = min(cur_step, t_end - t);
			float step_trans = exp(-dens * u_density_scale * dt_int);
			accum_light += transmittance * S * (1.0 - step_trans);
			transmittance *= step_trans;
			t += cur_step;
		} else {
			t += cur_step * 1.30;
		}
	}

	float alpha = clamp(1.0 - transmittance, 0.0, 0.96);
	if (alpha <= 0.003) {
		discard;
	}

	float aerial = smoothstep(1500.0, 3500.0, t_start + 0.35 * span);
	ALBEDO = mix(accum_light / max(alpha, 0.001), u_haze_color * 1.30, aerial * 0.58);
	ALPHA = alpha;
}
