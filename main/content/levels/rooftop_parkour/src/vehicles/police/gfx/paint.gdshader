shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Two-tone patrol livery with procedural panel seams, road grime, rain streaks
// and micro scratches. UVs arrive in metres from the mesh kit; the fine normal
// map adds painted-metal grain and tool marks.

uniform vec3 col_upper : source_color = vec3(0.66, 0.69, 0.72);
uniform vec3 col_lower : source_color = vec3(0.035, 0.042, 0.052);
uniform vec3 col_stripe : source_color = vec3(0.72, 0.55, 0.14);
uniform float livery_split = -1.18;
uniform float stripe_y = -1.00;
uniform float wear : hint_range(0.0, 1.0) = 0.34;
uniform float grime : hint_range(0.0, 1.0) = 0.62;
uniform float panel_z = 0.66;
uniform float panel_y = 0.62;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.0;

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
	vec2 _fwv = fwidth(p);
	float _fade = 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(0.5, mix(mix(a, b, f.x), mix(c, d, f.x), f.y), _fade);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.3);
		amp *= 0.5;
	}
	return v;
}

float aa_line(float x, float width) {
	float d = abs(fract(x + 0.5) - 0.5);
	float aa = fwidth(x) * 0.8 + 0.0006;
	return 1.0 - smoothstep(width, width + aa, d);
}

void fragment() {
	float split = smoothstep(-0.015, 0.015, lpos.y - livery_split);
	vec3 base = mix(col_lower, col_upper, split);

	// Gold command stripe along the belt line.
	float stripe = 1.0 - smoothstep(0.045, 0.075, abs(lpos.y - stripe_y));
	base = mix(base, col_stripe, stripe * 0.88);

	// Panel seams: vertical cuts down the flanks and horizontal datum lines.
	float seams = max(aa_line(lpos.z / panel_z, 0.0055), aa_line(lpos.y / panel_y, 0.0042) * 0.75);
	base *= 1.0 - seams * 0.52;

	// Road grime creeps up from the sill; rain streaks run down the flanks.
	float low = smoothstep(-1.25, -2.65, lpos.y);
	float n1 = fbm(vec2(lpos.z * 1.7, lpos.y * 3.1));
	float dirt = low * grime * (0.35 + 0.65 * n1);
	float streak = smoothstep(0.55, 0.86, fbm(vec2(lpos.z * 8.5, lpos.y * 0.7)))
			* smoothstep(-0.25, -2.2, lpos.y);
	base = mix(base, vec3(0.105, 0.096, 0.086), clamp(dirt * 0.70 + streak * 0.30, 0.0, 1.0));

	// Micro scratches / stone chips.
	float scr = smoothstep(0.60, 0.78, vnoise(vec2(lpos.z * 54.0, lpos.y * 4.0))) * wear;
	base = mix(base, vec3(0.42, 0.44, 0.47), scr * 0.30);
	float chip = smoothstep(0.70, 0.84, fbm(lpos.zy * 6.3)) * wear;
	base = mix(base, vec3(0.24, 0.23, 0.22), chip * 0.35);

	ALBEDO = base;
	METALLIC = clamp(0.15 + scr * 0.5 + chip * 0.3, 0.0, 1.0);
	ROUGHNESS = clamp(0.27 + dirt * 0.34 + scr * 0.16 + seams * 0.12 - stripe * 0.08, 0.07, 0.94);
	CLEARCOAT = (1.0 - dirt) * 0.42;
	CLEARCOAT_ROUGHNESS = 0.16;
	NORMAL_MAP = texture(normal_tex, UV * 1.6).rgb;
	NORMAL_MAP_DEPTH = normal_strength * (0.75 + dirt * 0.9 + chip);
}
