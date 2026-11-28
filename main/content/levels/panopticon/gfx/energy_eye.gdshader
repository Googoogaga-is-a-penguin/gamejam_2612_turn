shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform float exposure_response = 0.0;
uniform float instability = 0.0;
uniform vec3 iris_axis = vec3(-0.18, 0.035, 0.983);
varying vec3 surface_point;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.17, 0.11, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1,0,0)), f.x),
		mix(hash3(i + vec3(0,1,0)), hash3(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0,0,1)), hash3(i + vec3(1,0,1)), f.x),
		mix(hash3(i + vec3(0,1,1)), hash3(i + vec3(1,1,1)), f.x), f.y), f.z);
}

float turbulence(vec3 p) {
	return noise3(p) * 0.52 + noise3(p * 2.03 + 4.7) * 0.28
		+ noise3(p * 4.13 - 3.5) * 0.14 + noise3(p * 8.5 + 7.0) * 0.06;
}

void vertex() {
	surface_point = normalize(VERTEX);
}

void fragment() {
	vec3 point = normalize(surface_point);
	vec3 axis = normalize(iris_axis);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), axis));
	vec3 up = cross(axis, right);
	vec2 disc = vec2(dot(point, right), dot(point, up));
	float r = length(disc);
	float angle = atan(disc.y, disc.x);
	float face = smoothstep(0.22, 0.74, dot(point, axis));
	float t = TIME * (0.24 + instability * 0.25);
	vec3 flow = point * 9.6 + vec3(t * 0.43, -t * 0.54, t * 0.37);
	vec3 eddies = vec3(noise3(flow * 0.57 + 2.7), noise3(flow * 0.53 - 4.3), noise3(flow * 0.64 + 13.0));
	float heat = turbulence(flow + eddies * 3.3);
	float grain = noise3(point * 98.0 + eddies * 6.3 - t * 0.62);
	float filament = pow(0.5 + 0.5 * sin(angle * 48.0 + r * 22.0 + heat * 12.0 - t * 2.0), 3.0);
	float pupil_radius = 0.238 - exposure_response * 0.080 - instability * 0.061;
	float pupil = (1.0 - smoothstep(pupil_radius - 0.022, pupil_radius + 0.058, r)) * face;
	float iris = smoothstep(pupil_radius, pupil_radius + 0.035, r)
		* (1.0 - smoothstep(0.53, 0.72, r)) * face;
	float limb = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 4.5);
	vec3 dark_plasma = mix(vec3(0.29, 0.036, 0.008), vec3(0.65, 0.047, 0.013), instability);
	vec3 hot_plasma = vec3(2.34, 0.74, 0.095);
	vec3 white_heat = vec3(3.40, 1.96, 0.69);
	vec3 color = mix(dark_plasma, hot_plasma, smoothstep(0.25, 0.68, heat + grain * 0.095));
	color = mix(color, white_heat, smoothstep(0.55, 0.76, heat + grain * 0.13) * 0.81);
	color += (vec3(1.6, 0.36, 0.027) * filament + vec3(0.65, 0.16, 0.018)) * iris;
	color += vec3(1.22, 0.66, 0.14) * limb * (0.55 + grain * 0.56);
	color = mix(color, vec3(0.080, 0.016, 0.006) + vec3(0.33, 0.061, 0.015) * heat, pupil);
	float beat = sin(TIME * 12.0 + heat * 7.0) * instability;
	color *= 1.0 + beat * 0.16;
	ALBEDO = color;
}
