// Rooftop parkour — rainy cyberpunk night sky.
// Pure procedural: smog gradient + district light pollution + two heavy cloud
// decks lit from below by the city + faint lightning sheets + hidden moon.
// No panorama textures. Entry point is sky(); EYEDIR is the view ray.
shader_type sky;

uniform vec3 zenith_col : source_color = vec3(0.0040, 0.0060, 0.0200);
uniform vec3 mid_col : source_color = vec3(0.0170, 0.0200, 0.0550);
uniform vec3 horizon_col : source_color = vec3(0.0950, 0.0750, 0.1750);
uniform vec3 city_glow : source_color = vec3(0.52, 0.25, 0.72);
uniform vec3 city_glow_2 : source_color = vec3(0.09, 0.33, 0.78);
uniform vec3 cloud_dark : source_color = vec3(0.0060, 0.0080, 0.0200);
uniform vec3 cloud_lit : source_color = vec3(0.050, 0.045, 0.110);
uniform vec3 lightning_col : source_color = vec3(0.62, 0.74, 1.0);

uniform float night : hint_range(0.0, 1.0) = 1.0;
uniform float sky_gain = 1.0;
uniform float smog : hint_range(0.0, 1.0) = 0.72;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.78;
uniform float cloud_soft : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_speed = 1.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float stars : hint_range(0.0, 1.0) = 0.10;
uniform float moon_energy : hint_range(0.0, 2.0) = 0.55;
uniform vec3 moon_dir = vec3(0.34, 0.46, -0.82);
uniform float rain_haze : hint_range(0.0, 1.0) = 0.8;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1.0, 0.0)), u.x),
		mix(h12(i + vec2(0.0, 1.0)), h12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p, int oct) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 6; i++) {
		if (i >= oct) {
			break;
		}
		s += a * vnoise(p);
		p = p * 2.03 + vec2(13.7, 7.3);
		a *= 0.5;
	}
	return s;
}

// Azimuth light-pollution profile: a few wide districts, not a uniform ring.
float glow_lobes(float az) {
	return 0.58
		+ 0.20 * sin(az * 2.0 + 1.7)
		+ 0.12 * sin(az * 5.0 - 0.6)
		+ 0.07 * sin(az * 11.0 + 2.3);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float y = d.y;
	float up = clamp(y, 0.0, 1.0);
	float az = atan(d.z, d.x);
	float lobes = max(glow_lobes(az), 0.18);

	// ---- base gradient
	vec3 col = mix(horizon_col, mid_col, smoothstep(-0.02, 0.34, y));
	col = mix(col, zenith_col, smoothstep(0.14, 0.92, pow(up, 0.62)));

	// ---- horizon / city light pollution
	float band = exp(-max(y, 0.0) * 26.0);
	float low_haze = exp(-max(y, 0.0) * 6.0);
	col += city_glow * band * lobes * night * 0.55;
	col += city_glow * low_haze * 0.022 * night;
	// cool cyan district far behind (keeps the palette from being all sodium)
	float az2 = az - 2.35;
	float cyan_lobe = pow(max(cos(az2), 0.0), 6.0);
	col += city_glow_2 * exp(-max(y, 0.0) * 9.0) * cyan_lobe * night * 0.22;

	// ---- heavy cloud deck (projected on a plane above the viewer)
	if (y > -0.03) {
		float py = max(y, 0.012);
		vec2 cuv = d.xz / (py + 0.075) * 1.05;
		float drift = TIME * 0.0035 * cloud_speed;
		float warp = fbm(cuv * 0.55 + vec2(drift * 0.8, drift * 0.3), 2);
		vec2 q = cuv * 1.45 + vec2(warp * 0.85, warp * 0.45);
		float n = fbm(q + vec2(drift, drift * 0.45), 4);
		float n2 = fbm(cuv * 4.1 - vec2(drift * 1.9, drift * 0.7), 3);
		float shape = n * 0.74 + n2 * 0.26;

		float lo = mix(0.55, 0.30, cloud_cover);
		float hi = lo + mix(0.22, 0.12, cloud_cover);
		float cov = smoothstep(lo, hi, shape);
		cov *= smoothstep(-0.015, 0.05, y);

		// underside colour: city bounce near the horizon, near-black overhead
		float under = exp(-max(y, 0.0) * 7.0);
		vec3 lit = mix(cloud_dark, cloud_lit, under);
		// thickness shading: dense cores dark, ragged edges catch the glow
		lit *= mix(0.25, 1.30, smoothstep(0.28, 0.78, shape));
		lit *= 0.72 + 0.55 * n2;
		float hz = exp(-max(y, 0.0) * 22.0);
		lit += city_glow * hz * lobes * 0.42 * night;
		lit += city_glow_2 * hz * cyan_lobe * 0.20 * night;
		// lightning sheet inside the deck
		float bolt_mask = 0.25 + 0.85 * smoothstep(0.15, 0.7, shape);
		lit += lightning_col * flash * bolt_mask * (0.55 + 0.9 * n2);
		col = mix(col, lit, cov * 0.95);
	}

	// ---- faint moon behind the overcast
	vec3 md = normalize(moon_dir);
	float mdot = clamp(dot(d, md), 0.0, 1.0);
	float moon_block = 1.0 - 0.55 * (1.0 - smoothstep(0.35, 0.9, y));
	col += vec3(0.72, 0.78, 0.96) * pow(mdot, 2400.0) * 1.6 * moon_energy * moon_block;
	col += vec3(0.34, 0.40, 0.62) * pow(mdot, 70.0) * 0.06 * moon_energy;

	// ---- stars (mostly drowned by cloud)
	if (y > 0.04) {
		vec2 sp = d.xz / (y + 0.30) * 54.0;
		vec2 si = floor(sp);
		float s = h12(si);
		float sbase = clamp(1.0 - length(fract(sp) - 0.5) * 2.0, 0.0, 1.0);
		float star = step(0.9965, s) * pow(sbase, 8.0);
		star *= smoothstep(0.04, 0.4, y) * stars * (1.0 - cloud_cover * 0.75);
		col += vec3(0.80, 0.86, 1.0) * star * 2.2;
	}

	// ---- lightning bleed across the whole dome
	col += lightning_col * flash * vec3(0.10, 0.12, 0.16);

	// ---- rain haze: horizon gets smeared, kills the hard gradient
	float horizon = exp(-abs(y - 0.015) * 16.0);
	col = mix(col, horizon_col * 0.55 + city_glow * 0.35,
		smog * rain_haze * horizon * 0.55);

	// ---- below the horizon (reflections / downward views)
	if (y < -0.02) {
		vec3 below = mix(horizon_col * 0.32, vec3(0.012, 0.014, 0.024),
			smoothstep(0.0, 0.45, -y));
		col = mix(col, below, smoothstep(0.0, 0.22, -y));
	}

	if (any(isnan(col)) || any(isinf(col))) {
		col = vec3(0.08, 0.06, 0.12);
	}
	COLOR = max(col, vec3(0.0)) * sky_gain;
}
