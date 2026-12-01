shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Terminal / access-door screens on the rooftop.  Dark glass, scrolling data
// rows, a large locked-access bar and scanlines.

uniform vec3 u_glass : source_color = vec3(0.015, 0.022, 0.030);
uniform vec3 u_ink : source_color = vec3(0.30, 0.92, 1.0);
uniform vec3 u_warn : source_color = vec3(1.0, 0.28, 0.16);
uniform float u_speed = 1.0;
uniform float u_bright : hint_range(0.0, 4.0) = 1.2;

varying vec2 v_uv;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_uv = UV;
	v_col = COLOR;
}

void fragment() {
	vec2 uv = v_uv;
	float border = 1.0 - smoothstep(0.0, 0.035, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));

	// data rows
	vec2 g = floor(uv * vec2(30.0, 44.0));
	float h = hash12(g + floor(TIME * 3.0 * u_speed));
	float glyph = step(0.72, h) * step(0.16, fract(h * 11.0));
	float rows = smoothstep(0.10, 0.18, fract(uv.y * 44.0));
	glyph *= rows;

	// central lock bar
	float lock = smoothstep(0.48, 0.50, uv.y) * (1.0 - smoothstep(0.58, 0.60, uv.y))
		* smoothstep(0.08, 0.10, uv.x) * (1.0 - smoothstep(0.92, 0.94, uv.x));
	float lock_slots = step(0.4, fract(uv.x * 22.0 - TIME * 0.2));

	float scan = 0.75 + 0.25 * sin(uv.y * 700.0 + TIME * 12.0);
	float flick = mix(1.0, 0.55, step(0.993, hash12(vec2(floor(TIME * 11.0), 2.0))));

	ALBEDO = u_glass;
	METALLIC = 0.65;
	ROUGHNESS = 0.10;
	EMISSION = (u_ink * glyph * 0.55 + u_ink * border * 0.9 + u_warn * lock * 0.55 * lock_slots)
		* scan * flick * u_bright * v_col.a;
	AO = 0.8;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
}
