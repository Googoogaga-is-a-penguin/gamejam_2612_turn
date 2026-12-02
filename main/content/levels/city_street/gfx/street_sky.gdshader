shader_type sky;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float cloud_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void sky() {
	float y = EYEDIR.y;
	float high = smoothstep(0.0, 0.63, y);
	vec3 horizon = vec3(0.095, 0.090, 0.135);
	vec3 zenith = vec3(0.009, 0.015, 0.035);
	vec3 color = mix(horizon, zenith, high);
	vec2 uv = EYEDIR.xz / (0.26 + max(0.0, y)) * 3.7;
	float layer = cloud_noise(uv) * 0.57 + cloud_noise(uv * 2.15 + 4.5) * 0.29
		+ cloud_noise(uv * 4.6 + 7.4) * 0.14;
	float cloud = smoothstep(0.39, 0.73, layer) * smoothstep(-0.055, 0.12, y);
	vec3 bank = mix(vec3(0.145, 0.133, 0.177), vec3(0.025, 0.035, 0.065), high);
	color = mix(color, bank, cloud * 0.82);
	COLOR = mix(vec3(0.045, 0.048, 0.075), color, smoothstep(-0.25, 0.012, y));
}
