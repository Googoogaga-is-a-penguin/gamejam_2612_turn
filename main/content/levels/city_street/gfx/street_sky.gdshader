shader_type sky;

uniform sampler2D noise_tex : filter_linear_mipmap, hint_default_white, repeat_enable;

void sky() {
	vec3 d = normalize(EYEDIR);
	float y = d.y;
	float up = clamp(y, 0.0, 1.0);

	vec3 zenith = vec3(0.008, 0.015, 0.036);
	vec3 mid_sky = vec3(0.024, 0.040, 0.082);
	vec3 horizon = vec3(0.068, 0.088, 0.152);

	vec3 col = mix(horizon, mid_sky, smoothstep(0.0, 0.26, up));
	col = mix(col, zenith, smoothstep(0.22, 0.86, up));

	float upper_city_dir = smoothstep(-0.35, 0.78, d.x);
	vec3 bounce = mix(vec3(0.62, 0.22, 0.10), vec3(0.16, 0.44, 0.82), upper_city_dir);
	col += bounce * exp(-max(y + 0.025, 0.0) * 5.6) * 0.24;

	vec3 moon_dir = normalize(vec3(0.62, 0.616, -0.485));
	vec3 moon_col = vec3(0.74, 0.85, 1.0);
	float mdot = max(dot(d, moon_dir), 0.0);
	float moon_halo = pow(mdot, 14.0) * 0.32 + pow(mdot, 190.0) * 1.45;

	if (y > -0.03) {
		vec2 cp = d.xz / (max(y, 0.065) + 0.16) * 0.22;
		vec3 cn = texture(noise_tex, cp).rgb;
		float cmask = smoothstep(0.36, 0.76, cn.r * 0.72 + cn.g * 0.28) * smoothstep(-0.03, 0.11, y);
		float silver_rim = smoothstep(0.42, 0.80, cn.g) * pow(mdot, 3.5);
		vec3 cloud_under = bounce * (0.12 + 0.22 * exp(-up * 3.2)) + horizon * 0.46;
		vec3 cloud_col = mix(zenith * 0.85, cloud_under, smoothstep(0.26, 0.78, cn.r)) + moon_col * silver_rim * 0.62;
		col += moon_col * moon_halo * (1.0 - cmask * 0.76);
		col = mix(col, cloud_col, cmask * 0.86);
	} else {
		col = mix(horizon * 0.55 + bounce * 0.16, vec3(0.008, 0.011, 0.018), smoothstep(0.0, 0.50, clamp(-y, 0.0, 1.0)));
	}

	COLOR = col * 1.18;
}
