shader_type sky;
// 近地轨道深空背景：繁星、微弱星云带与下方地球弧光大气层。

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = vec3(0.003, 0.006, 0.014);

	float band = exp(-pow(dot(d, normalize(vec3(0.35, 0.72, -0.58))) * 3.8, 2.0));
	col += vec3(0.014, 0.024, 0.044) * band;

	vec3 g1 = floor(d * 240.0);
	float s1 = hash31(g1);
	if (s1 > 0.994) {
		float b = smoothstep(0.994, 1.0, s1);
		vec3 tint = mix(vec3(0.75, 0.88, 1.0), vec3(1.0, 0.86, 0.72), fract(s1 * 173.0));
		col += tint * b * 1.4;
	}
	vec3 g2 = floor(d * 480.0);
	float s2 = hash31(g2);
	if (s2 > 0.9965) {
		col += vec3(0.65, 0.78, 0.96) * smoothstep(0.9965, 1.0, s2) * 0.7;
	}

	// 下方近地轨道蓝白大气弧光（朝 +Z 开放太空可见地球边缘）
	vec3 earth_dir = normalize(vec3(0.16, -0.48, 0.86));
	float ed = dot(d, earth_dir);
	float limb = smoothstep(0.75, 0.83, ed) * (1.0 - smoothstep(0.85, 0.94, ed));
	float globe = smoothstep(0.83, 0.88, ed);
	col += vec3(0.15, 0.48, 0.95) * limb * 0.95;
	col += vec3(0.04, 0.13, 0.26) * globe;

	COLOR = col;
}
