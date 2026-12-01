// Rooftop city media facades / light-flow system.
// One shared material draws every media panel + light strip + frame in a chunk.
// Per-vertex data:
//   UV    : 0..1 panel/strip local UV
//   UV2.x : mode (0 poster, 1 vertical flow, 2 horizontal flow, 3 logo,
//           4 LED matrix, 5 dark frame)
//   UV2.y : poster index 0..15 (atlas is 4x4)
//   COLOR : rgb = low-saturation tint, a = seed
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D poster_tex : source_color, repeat_enable;
uniform float atlas_ready = 0.0;
uniform float intensity = 1.0;
uniform vec3 fallback_a : source_color = vec3(0.95, 0.68, 0.34);
uniform vec3 fallback_b : source_color = vec3(0.20, 0.68, 0.64);

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p += p * p;
	return fract(p);
}
float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h12(i), h12(i + vec2(1, 0)), u.x),
		mix(h12(i + vec2(0, 1)), h12(i + vec2(1, 1)), u.x), u.y);
}

varying vec2 v_uv;
varying vec2 v_code;
varying vec4 v_color;

void vertex() {
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
}

void fragment() {
	int mode = int(v_code.x + 0.5);
	int poster = int(v_code.y + 0.5);
	vec2 uv = v_uv;
	vec3 tint = v_color.rgb;
	float seed = v_color.a;
	float t = TIME;
	vec3 col = tint;
	float emis = 0.0;

	if (mode == 5) {
		// dark metal frame / housing
		float grain = vnoise(uv * 34.0 + seed * 11.0);
		col = vec3(0.045, 0.050, 0.060) * (0.7 + grain * 0.6) + tint * 0.08;
		ALBEDO = col;
		EMISSION = vec3(0.0);
		ROUGHNESS = 0.55;
	} else {
		float scan = 0.82 + 0.18 * sin(uv.y * 620.0 + t * 8.0);
		float grain = vnoise(uv * vec2(23.0, 41.0) + vec2(seed * 19.0, t * 0.15));
		float rain = smoothstep(0.55, 0.95, vnoise(vec2(uv.x * 7.0 + seed * 9.0, uv.y * 0.7)));
		if (mode == 0) {
			// WANTED / advert poster from the shared 4x4 atlas
			float pi = float(poster - 16 * int(floor(float(poster) / 16.0)));
			vec2 cell = vec2(mod(pi, 4.0), floor(pi / 4.0));
			vec2 auv = (cell + uv) * vec2(0.25, 0.25);
			vec3 poster_col = tint * 0.22;
			if (atlas_ready >= 0.5) {
				poster_col = texture(poster_tex, auv).rgb;
			} else {
				float g = step(0.55, h12(floor(uv * vec2(18.0, 9.0)) + seed * 13.0));
				poster_col = mix(tint * 0.25, tint, g);
				poster_col = mix(poster_col, vec3(0.9), 0.18);
			}
			col = poster_col * (0.65 + grain * 0.35) * scan;
			col = mix(col, tint * 0.55, 0.18);
			emis = 2.1;
		} else if (mode == 1) {
			float band = fract(uv.y * 3.2 - t * 0.22 + seed);
			float core = smoothstep(0.0, 0.10, band) * smoothstep(0.34, 0.18, band);
			col = mix(tint * 0.20, tint * 1.15 + vec3(0.28), core);
			emis = 0.45 + core * 1.9;
		} else if (mode == 2) {
			float band = fract(uv.x * 4.0 - t * 0.30 + seed * 3.0);
			float core = smoothstep(0.0, 0.08, band) * smoothstep(0.28, 0.12, band);
			col = mix(tint * 0.18, tint * 1.10 + vec3(0.22), core);
			emis = 0.40 + core * 1.8;
		} else if (mode == 3) {
			vec2 g = floor(uv * vec2(12.0, 6.0));
			float blocks = step(0.58, h12(g + seed * 7.0));
			float sweep = exp(-pow(fract(uv.x - t * 0.09 + seed) - 0.5, 2.0) * 42.0);
			col = tint * (0.22 + blocks * 0.95 + sweep * 0.8);
			emis = 0.75 + blocks * 1.25 + sweep * 1.05;
		} else {
			// LED matrix / dot screen
			vec2 cell = fract(uv * vec2(48.0, 26.0));
			float dotm = smoothstep(0.34, 0.20, length(cell - 0.5));
			float lit = step(0.62, h12(floor(uv * vec2(48.0, 26.0)) + floor(t * 2.0) * 0.13 + seed));
			col = tint * (0.16 + dotm * (0.35 + lit * 1.0));
			emis = 0.35 + dotm * (0.45 + lit * 1.45);
		}
		// all modes: wet glass attenuation + rain streaks + low-sat halo
		col *= (1.0 - rain * 0.22) * (0.82 + grain * 0.30);
		emis *= (1.0 - rain * 0.25) * (0.88 + 0.12 * sin(t * 1.3 + seed * 23.0));
		col = mix(col, tint * 0.35, 0.10);
		ALBEDO = col * emis * intensity;
		EMISSION = vec3(0.0);
		ROUGHNESS = 0.28;
		METALLIC = 0.0;
	}
}
