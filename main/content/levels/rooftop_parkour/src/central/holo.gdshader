shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Additive holographic billboard / window ad.  Vertex COLOR.rgb = tint,
// COLOR.a = opacity.  UV comes from the quad (0..1).  Procedural glyph blocks +
// scanlines + flicker.

uniform float u_glyph_cols = 26.0;
uniform float u_glyph_rows = 34.0;
uniform float u_speed = 1.0;
uniform float u_bright : hint_range(0.0, 6.0) = 1.8;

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
	float frame = smoothstep(0.0, 0.022, uv.x) * smoothstep(0.0, 0.022, 1.0 - uv.x)
		* smoothstep(0.0, 0.018, uv.y) * smoothstep(0.0, 0.018, 1.0 - uv.y);
	vec2 g = floor(uv * vec2(u_glyph_cols, u_glyph_rows));
	float t = floor(TIME * 2.0 * u_speed);
	float h = hash12(g + vec2(t * 0.37, t * 1.71));
	// sparse glyph strokes
	vec2 gf = fract(uv * vec2(u_glyph_cols, u_glyph_rows));
	float stroke = step(0.62, h) * step(0.18, fract(h * 13.7))
		* step(0.12, gf.x) * step(0.12, gf.y);
	float scan = 0.55 + 0.45 * sin(uv.y * 640.0 - TIME * 9.0);
	float sweep = smoothstep(0.18, 0.0, abs(fract(uv.y - TIME * 0.13) - 0.5));
	float border = 1.0 - smoothstep(0.0, 0.035, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
	float flicker = mix(1.0, 0.25, step(0.992, hash12(vec2(floor(TIME * 12.0), 4.0))));

	float a = (stroke * 0.42 + sweep * 0.22 + border * 0.8 + 0.05) * frame;
	a *= flicker * v_col.a;
	ALBEDO = v_col.rgb * u_bright * (0.65 + 0.55 * scan + 0.6 * border);
	ALPHA = clamp(a, 0.0, 1.0);
}
