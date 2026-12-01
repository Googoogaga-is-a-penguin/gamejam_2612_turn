shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Walkable roof deck: painted anti-slip plate, hazard border, white landing
// markings and standing rain water. The tread normal map is generated at
// runtime (see gfx/texgen.gd). Local position drives the border so the marking
// is identical on every instance without extra UV islands.

uniform vec3 plate_col : source_color = vec3(0.050, 0.056, 0.064);
uniform vec3 hazard_col : source_color = vec3(0.72, 0.55, 0.10);
uniform vec3 mark_col : source_color = vec3(0.58, 0.60, 0.58);
uniform float deck_hx = 3.5;
uniform float deck_hz = 2.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
uniform sampler2D tread_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.05 + vec2(13.7, 8.1);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	float ax = abs(lpos.x) / deck_hx;
	float az = abs(lpos.z) / deck_hz;
	float border = max(ax, az);
	float top_face = smoothstep(-0.035, -0.005, -lpos.y + 0.0) * 0.0 + smoothstep(-0.035, -0.004, lpos.y);

	// Yellow/black hazard rim (0.86..0.90 of the half extents).
	float rim = smoothstep(0.858, 0.888, border) * top_face;
	float hazard = step(0.5, fract((lpos.x + lpos.z) * 1.35));
	vec3 base = mix(plate_col, hazard_col * 0.62, rim * 0.85);
	base = mix(base, hazard_col, rim * hazard * 0.85);
	base = mix(base, plate_col * 0.7, (1.0 - top_face) * 0.85);

	// White landing square and centre cross, flush with the plate.
	float diamond = abs(lpos.x) + abs(lpos.z) * 1.25;
	float mark = 1.0 - smoothstep(0.020, 0.045, abs(diamond - 1.15));
	mark *= 1.0 - smoothstep(0.80, 0.86, border);
	float cross_x = (1.0 - smoothstep(0.025, 0.05, abs(lpos.x))) * (1.0 - smoothstep(0.42, 0.5, abs(lpos.z)));
	float cross_z = (1.0 - smoothstep(0.025, 0.05, abs(lpos.z))) * (1.0 - smoothstep(0.42, 0.5, abs(lpos.x)));
	base = mix(base, mark_col, clamp(mark + cross_x + cross_z, 0.0, 1.0) * 0.65);

	// Scuffed traffic lanes, water pooling in the recesses.
	float scuff = smoothstep(0.55, 0.80, fbm(lpos.xz * 3.4 + 4.0));
	base = mix(base, base * 0.62, scuff * 0.45);
	float puddle = smoothstep(0.52, 0.72, fbm(lpos.xz * 0.75 + 21.0)) * wetness;
	float grime = smoothstep(0.4, 0.9, fbm(lpos.xz * 1.8)) * 0.25;

	ALBEDO = mix(base, base * 0.55, grime);
	METALLIC = 0.55 + rim * 0.2;
	ROUGHNESS = clamp(0.46 - puddle * 0.40 + scuff * 0.18 + grime * 0.15, 0.05, 0.92);
	// Tread stamp plus fine grain so the plate never looks flat.
	vec3 tread = texture(tread_normal, UV * 2.0).rgb * 2.0 - 1.0;
	vec3 grain = texture(grain_normal, UV * 5.0).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(mix(tread, grain, 0.18)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.30, 1.05, top_face);
}
