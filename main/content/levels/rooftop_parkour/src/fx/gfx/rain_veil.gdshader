// Far rain curtain: two camera-centred shells with scrolling streaks.
// This is the cheap "distance layer" that fills the gaps between particle
// layers; depth test keeps it behind buildings.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.60, 0.70, 0.92);
uniform float alpha = 0.18;
uniform float brightness = 0.9;
uniform float lines = 150.0;
uniform float scroll_speed = 2.6;
uniform float slant = 0.16;
uniform float seed = 0.0;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 uv = UV;
	float u = uv.x + (uv.y - 0.5) * slant;
	float cell = floor(u * lines);
	float h = h11(cell + seed);
	float local = fract(u * lines) - 0.5;
	float width = 0.055 + 0.10 * h;
	float line = smoothstep(width, 0.0, abs(local));

	// broken, uneven streaks scrolling down
	float scroll = TIME * scroll_speed * (0.75 + 0.7 * h) + h * 19.0 + seed * 7.0;
	float vv = uv.y * 2.4 + scroll;
	float n = h11(floor(vv * 7.0) + cell * 3.7);
	float along = smoothstep(0.12, 0.45, fract(vv)) * smoothstep(1.0, 0.72, fract(vv));
	line *= along * (0.30 + 0.70 * n);

	float fade = smoothstep(0.0, 0.16, uv.y) * smoothstep(1.0, 0.72, uv.y);
	float a = line * fade * alpha * (0.4 + 0.6 * h);
	ALBEDO = tint * 0.5;
	EMISSION = tint * brightness * (0.45 + 0.55 * h);
	ALPHA = a;
}
