shader_type spatial;
// 遥远地球着色器：程序化大陆/海洋/极冠 + 随时间动态漂移的多层云气 + 昼夜线 + 夜面城市光 + 大气边缘散射。

render_mode unshaded, cull_back;

uniform vec3 sun_dir = vec3(-0.62, 0.34, -0.71);
uniform vec3 ocean_color = vec3(0.008, 0.032, 0.095);
uniform vec3 land_color = vec3(0.048, 0.086, 0.044);
uniform vec3 desert_color = vec3(0.24, 0.185, 0.105);
uniform vec3 cloud_color = vec3(0.76, 0.80, 0.85);
uniform vec3 atmo_color = vec3(0.20, 0.46, 0.94);
uniform float cloud_speed = 0.018;

varying vec3 v_local;
varying vec3 v_world;
varying vec3 v_wn;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1, 0, 0));
	float n010 = hash13(i + vec3(0, 1, 0));
	float n110 = hash13(i + vec3(1, 1, 0));
	float n001 = hash13(i + vec3(0, 0, 1));
	float n101 = hash13(i + vec3(1, 0, 1));
	float n011 = hash13(i + vec3(0, 1, 1));
	float n111 = hash13(i + vec3(1, 1, 1));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p *= 2.04;
		a *= 0.5;
	}
	return v;
}

vec3 rot_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}

void vertex() {
	v_local = normalize(VERTEX);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_local);
	vec3 wn = normalize(v_wn);

	// 大陆与地形
	float c = fbm(n * 2.8 + vec3(1.3, 0.4, -0.7));
	float land = smoothstep(0.49, 0.57, c);
	float desert = smoothstep(0.51, 0.66, fbm(n * 3.6 + 11.0));
	vec3 surface = mix(ocean_color, land_color, land);
	surface = mix(surface, desert_color, desert * land * 0.55);

	// 极冠
	float ice = smoothstep(0.75, 0.89, abs(n.y));
	surface = mix(surface, vec3(0.74, 0.80, 0.86), ice);

	// 动态云气：两层不同角速度 + 涡旋扰动
	float t = TIME * cloud_speed;
	vec3 cn1 = rot_y(n, t * 1.0);
	vec3 cn2 = rot_y(n, -t * 0.55 + 0.35 * sin(n.y * 4.0));
	vec3 swirl = vec3(fbm(cn1 * 3.2 + 5.0), 0.0, fbm(cn2 * 3.5 + 17.0)) * 0.35;
	float cl1 = smoothstep(0.50, 0.72, fbm((cn1 + swirl) * 4.8 + 23.0));
	float cl2 = smoothstep(0.56, 0.78, fbm((cn2 - swirl * 0.5) * 7.6 + 41.0));
	float clouds = clamp(cl1 * 0.75 + cl2 * 0.45, 0.0, 1.0);
	surface = mix(surface, cloud_color, clouds * 0.72);

	// 昼夜光照（太阳光强按火星/小行星带距离偏低）
	vec3 sun = normalize(sun_dir);
	float ndl = dot(wn, sun);
	float day = smoothstep(-0.14, 0.32, ndl);
	vec3 lit = surface * (0.015 + 0.76 * day);

	// 海洋太阳反光
	vec3 vdir = normalize(CAMERA_POSITION_WORLD - v_world);
	vec3 hdir = normalize(sun + vdir);
	float spec = pow(max(dot(wn, hdir), 0.0), 48.0) * (1.0 - land) * (1.0 - clouds) * day;
	lit += vec3(0.75, 0.82, 0.92) * spec * 0.32;

	// 夜面城市微光
	float city = smoothstep(0.62, 0.71, fbm(n * 9.2 + 41.0)) * land * (1.0 - day) * (1.0 - clouds);
	lit += vec3(1.0, 0.68, 0.30) * city * 0.38;

	// 大气边缘散射
	float fres = pow(1.0 - abs(dot(wn, vdir)), 3.2);
	lit += atmo_color * fres * (0.14 + 0.64 * day);

	ALBEDO = lit;
	EMISSION = vec3(0.0);
}
