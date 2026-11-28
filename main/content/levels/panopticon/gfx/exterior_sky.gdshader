shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

varying vec3 sky_dir;

float hash3(vec3 p) {
	p = fract(p * vec3(0.321, 0.539, 0.734));
	p += dot(p, p.zxy + 17.31);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	sky_dir = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(sky_dir);
	vec3 g = d * 306.0;
	float star = step(0.977, hash3(floor(g))) * (1.0 - smoothstep(0.055, 0.22, length(fract(g) - 0.50)));
	float falloff = exp(-abs(d.y + 0.06) * 19.0);
	vec3 planet = normalize(vec3(-0.41, -0.48, -0.80));
	float limb = dot(d, planet);
	float disk = smoothstep(0.945, 0.947, limb);
	float blue_edge = exp(-abs(limb - 0.945) * 175.0);
	float cloud = 0.5 + 0.24 * sin(d.x * 31.0 + sin(d.y * 49.0)) + 0.16 * sin(d.y * 86.0 + d.x * 26.0);
	vec3 world = mix(vec3(0.018, 0.080, 0.15), vec3(0.14, 0.36, 0.52), cloud);
	ALBEDO = (vec3(0.004, 0.008, 0.019) + vec3(0.032, 0.05, 0.087) * falloff + star * 0.65) * (1.0 - disk)
		+ world * disk + vec3(0.041, 0.17, 0.27) * blue_edge;
}
