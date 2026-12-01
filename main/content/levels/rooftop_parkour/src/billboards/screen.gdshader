shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// ============================================================================
//  screen.gdshader — giant LED billboard panel
//
//  Content comes from the shared poster atlas; each billboard owns one material
//  instance that only changes `uv_rect` + a few seed/brightness values.
//  Everything else (scanlines, rain on the glass, dead pixels, flicker, LED
//  subpixel mask, grime) is computed here, so one quad + one texture = one
//  draw call per screen.
// ============================================================================

uniform sampler2D poster_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 uv_rect = vec4(0.0, 0.0, 0.25, 0.25);
uniform bool flip_x = false;
uniform float content_aspect = 0.5;     // cell height / width
uniform float quad_aspect = 2.0;        // screen width / height
uniform float brightness = 3.4;
uniform float flicker = 0.35;
uniform float seed = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.7;
uniform float dead_pixels : hint_range(0.0, 1.0) = 0.5;
uniform float scanline : hint_range(0.0, 1.0) = 0.55;
uniform vec3 tint : source_color = vec3(1.0);
uniform float bleed = 0.30;             // halo around bright content

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = h21(i);
	float b = h21(i + vec2(1.0, 0.0));
	float c = h21(i + vec2(0.0, 1.0));
	float d = h21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 panel_uv = flip_x ? vec2(1.0 - UV.x, UV.y) : UV;
	// ---------------------------------------------------------- fit content
	float ca = max(content_aspect, 0.05);
	float qa = max(quad_aspect, 0.05);
	float t = ca * qa;
	vec2 fit = t <= 1.0 ? vec2(1.0, t) : vec2(1.0 / t, 1.0);
	vec2 q = (panel_uv - 0.5) / fit + 0.5;
	float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
	vec2 cq = clamp(q, 0.0, 1.0);

	// ------------------------------------------------------- time behaviour
	float pulse = 0.965 + 0.035 * sin(TIME * 1.9 + seed * 11.0);
	float tk = floor(TIME * 15.0 + seed * 100.0);
	float roll = h11(tk);
	float drop = step(1.0 - flicker * 0.045, roll);
	float dim = 1.0 - drop * (0.25 + 0.55 * h11(tk + 7.0));
	// horizontal tearing on rare frames
	float tear = step(0.982, roll) * (h11(tk + 3.0) - 0.5) * 0.09 * flicker;
	cq.x = clamp(cq.x + tear, 0.0, 1.0);

	// ---------------------------------------------------------- atlas sample
	vec2 inset = vec2(1.5 / 1024.0, 1.5 / 512.0);
	vec2 auv = uv_rect.xy + inset + cq * (uv_rect.zw - inset * 2.0);
	vec2 ca_shift = (cq - 0.5) * 0.00035;
	vec3 col;
	col.r = texture(poster_tex, auv + ca_shift).r;
	col.g = texture(poster_tex, auv).g;
	col.b = texture(poster_tex, auv - ca_shift).b;

	// ---------------------------------------------------------- LED lattice
	float px = max(fwidth(cq.x), fwidth(cq.y));
	float detail = 1.0 - smoothstep(0.0015, 0.012, px);
	// panel seams of the physical LED cabinet (every 1/4 of the screen)
	vec2 pgrid = fract(cq * vec2(4.0, 2.0));
	float seam = (1.0 - smoothstep(0.0, 0.006, min(pgrid.x, 1.0 - pgrid.x)))
		+ (1.0 - smoothstep(0.0, 0.010, min(pgrid.y, 1.0 - pgrid.y)));
	seam = clamp(seam, 0.0, 1.0) * 0.55;
	// fine scanlines
	float sl = 0.5 + 0.5 * sin(cq.y * 512.0 * 3.14159);
	col *= 1.0 - scanline * 0.16 * sl * detail;
	col *= 1.0 - seam * 0.5;
	// RGB subpixel shimmer (very subtle, only when close)
	float sub = 0.5 + 0.5 * sin(cq.x * 1024.0 * 1.5708);
	col *= 1.0 + detail * 0.05 * vec3(sub, 1.0 - sub * 0.5, 1.0 - sub);

	// --------------------------------------------------------- dead pixels
	vec2 dc = floor(cq * vec2(384.0, 192.0));
	float dh = h21(dc + vec2(seed * 37.0, seed * 11.0));
	float dead = step(1.0 - dead_pixels * 0.010, dh);
	float stuck = step(0.9975 - dead_pixels * 0.002, dh);
	col = mix(col, vec3(0.015, 0.02, 0.024), dead);
	col = mix(col, vec3(0.5, 0.56, 0.52), stuck * 0.30);

	// ------------------------------------------------------ rain on the glass
	float rain = 0.0;
	if (rain_amount > 0.001) {
		// streaks slide down slowly, slightly bent by the panel
		vec2 rp = vec2(panel_uv.x * 34.0, panel_uv.y * 2.2 - TIME * 0.30);
		float streak = smoothstep(0.90, 1.0, vnoise(rp * vec2(6.0, 0.35)));
		// beads
		vec2 bp = vec2(panel_uv.x * 70.0, panel_uv.y * 46.0 - TIME * 0.55);
		vec2 bc = floor(bp);
		vec2 bf = fract(bp) - 0.5;
		float bead = step(0.86, h21(bc)) * smoothstep(0.42, 0.05, length(bf));
		rain = clamp(streak * 0.7 + bead * 0.6, 0.0, 1.0) * rain_amount;
	}
	col = mix(col, col * 0.55 + vec3(0.18, 0.26, 0.32) * 0.35, rain * 0.55);

	// -------------------------------------------------------------- grime
	float g1 = vnoise(cq * 7.0 + seed * 5.0);
	float g2 = vnoise(cq * 31.0 - seed * 2.0);
	float grime = g1 * 0.06 + g2 * 0.03;
	col *= 1.0 - grime;

	// ----------------------------------------------------------- vignette
	float vd = length((cq - 0.5) * vec2(1.06, 1.0));
	float vig = 1.0 - smoothstep(0.45, 0.85, vd) * 0.20;

	// ------------------------------------------------------- bezel / margin
	vec3 bezel = vec3(0.012, 0.016, 0.022);
	float bezel_led = 0.5 + 0.5 * sin(panel_uv.y * 220.0 + panel_uv.x * 40.0);
	bezel += vec3(0.03, 0.05, 0.06) * bezel_led * 0.6;
	col = mix(bezel, col, inside);

	// ------------------------------------------------------------- output
	vec3 lit = col * tint * brightness * pulse * dim * vig;
	// faint light bleeding from the panel onto its own bezel
	lit += tint * 0.05 * bleed * (1.0 - inside);
	EMISSION = lit;
	ALBEDO = col * 0.035;
	ROUGHNESS = mix(0.16, 0.38, rain);
	METALLIC = 0.0;
	SPECULAR = 0.42;
}
