shader_type sky;
// 火星/小行星带轨道深空：深邃星野、淡银河带，以及远距离呈锐利光点与微弱星芒的太阳。

uniform vec3 sun_dir = vec3(-0.62, 0.34, -0.71);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.84);
uniform float star_grid = 980.0;
uniform vec3 galaxy_normal = vec3(0.28, 0.87, 0.41);

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = vec3(0.0010, 0.0016, 0.0036);

	// 淡银河带
	vec3 gn = normalize(galaxy_normal);
	float band = 1.0 - smoothstep(0.0, 0.20, abs(dot(d, gn)));
	float dust = hash13(floor(d * 180.0));
	col += vec3(0.006, 0.009, 0.018) * band * (0.50 + 0.65 * dust);

	// 高密度细星
	vec3 gp = d * star_grid;
	vec3 cell = floor(gp);
	vec3 f = fract(gp) - 0.5;
	float h = hash13(cell);
	if (h > 0.9984) {
		float r = length(f);
		float core = smoothstep(0.45, 0.02, r);
		float b = (h - 0.9984) / 0.0016;
		vec3 tint = mix(vec3(0.74, 0.84, 1.0), vec3(1.0, 0.88, 0.72), hash13(cell + 7.0));
		col += tint * core * (0.28 + b * 1.15);
	}

	// 少量亮恒星
	vec3 gp2 = d * (star_grid * 0.28);
	vec3 cell2 = floor(gp2);
	vec3 f2 = fract(gp2) - 0.5;
	float h2 = hash13(cell2 + 19.0);
	if (h2 > 0.9996) {
		float r2 = length(f2);
		float core2 = smoothstep(0.38, 0.02, r2);
		vec3 tint2 = mix(vec3(0.70, 0.84, 1.0), vec3(1.0, 0.85, 0.68), hash13(cell2 + 3.0));
		col += tint2 * core2 * 1.25;
	}

	// 远距离太阳：更接近刺眼的亮点 + 紧致日冕 + 轻微镜头衍射星芒
	vec3 sdir = normalize(sun_dir);
	float sd = max(dot(d, sdir), 0.0);
	// 极小光点内核
	col += sun_color * pow(sd, 18000.0) * 28.0;
	// 紧致内晕
	col += vec3(1.0, 0.82, 0.52) * pow(sd, 1400.0) * 2.2;
	// 极淡外层光晕
	col += vec3(1.0, 0.74, 0.42) * pow(sd, 120.0) * 0.045;

	// 十字衍射星芒
	vec3 right_s = normalize(cross(vec3(0.0, 1.0, 0.0), sdir));
	vec3 up_s = normalize(cross(sdir, right_s));
	vec3 delta = d - sdir;
	float sx = abs(dot(delta, right_s));
	float sy = abs(dot(delta, up_s));
	float spike = (exp(-sx * 420.0) * exp(-sy * 28.0) + exp(-sy * 420.0) * exp(-sx * 28.0)) * step(0.95, sd);
	col += sun_color * spike * 0.85;

	COLOR = col;
}
