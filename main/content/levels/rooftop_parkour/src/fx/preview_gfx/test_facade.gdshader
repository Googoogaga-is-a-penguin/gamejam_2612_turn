// Preview-only facade: world-space window grid for the mock city.
// Not part of the shipped level; used to judge sky/fog/rain exposure.
shader_type spatial;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 vcol;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcol = COLOR.rgb;
}

void fragment() {
	vec3 an = abs(wnrm);
	float side = step(an.y, 0.55);
	vec2 uvw = an.x > an.z ? wpos.zy : wpos.xy;

	vec2 cell = uvw / vec2(4.7, 5.9);
	vec2 gid = floor(cell);
	vec2 f = fract(cell);
	vec2 fw = fwidth(cell);
	float lod = clamp(max(fw.x, fw.y) * 1.35, 0.0, 1.0);
	float win = step(0.20, f.x) * step(f.x, 0.80) * step(0.24, f.y) * step(f.y, 0.76);
	win *= side * (1.0 - lod);

	float seed = dot(vcol, vec3(37.0, 11.0, 5.0));
	float lit = step(0.58, h21(gid + vec2(seed, seed * 0.37)));
	float warm = step(0.5, h21(gid + vec2(seed + 3.7, seed)));
	vec3 lamp = mix(vec3(0.35, 0.55, 1.0), vec3(1.0, 0.62, 0.28), warm);
	lamp = mix(lamp, vec3(1.0, 0.30, 0.55), vcol.b * 0.55);
	float inten = 0.45 + 1.25 * h21(gid + vec2(seed * 0.7, 9.1));
	lit *= step(0.15, win);

	vec3 wall = mix(vec3(0.020, 0.023, 0.030), vcol.rgb * 0.055, 0.4);
	wall *= 0.75 + 0.45 * h21(floor(cell * 0.5) + seed);
	wall *= 0.7 + 0.3 * smoothstep(0.0, 120.0, wpos.y);

	ALBEDO = wall * (1.0 - win * 0.6);
	ROUGHNESS = mix(0.62, 0.16, win);
	METALLIC = mix(0.04, 0.10, win);
	SPECULAR = 0.35;
	EMISSION = lamp * win * lit * inten * 0.85;
}
