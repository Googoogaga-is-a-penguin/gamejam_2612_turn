// Distant skyline silhouette.  One static mesh, one draw call, no collision.
// Window grids are procedural and fade with screen footprint; atmospheric
// haze is applied here (engine fog is disabled for this background layer so
// the silhouette reads at 2–7 km without becoming a flat fog wall).
shader_type spatial;
render_mode diffuse_burley, specular_disabled, fog_disabled;

uniform vec3 haze_color : source_color = vec3(0.055, 0.070, 0.095);
uniform vec3 haze_top : source_color = vec3(0.10, 0.10, 0.16);
uniform float haze_start = 1600.0;
uniform float haze_end = 6800.0;
uniform float lit_ratio = 0.31;
uniform float emissive_boost = 1.0;

varying vec3 v_wn;
varying vec2 v_uv;
varying vec2 v_code;
varying vec4 v_color;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_code = UV2;
	v_color = COLOR;
}

void fragment() {
	int mid = int(floor(v_code.x / 16.0 + 0.001));
	float seed = v_code.y;
	vec3 tint = v_color.rgb;
	if (tint.r + tint.g + tint.b < 0.001) {
		tint = vec3(1.0);
	}
	vec3 wall = vec3(0.040, 0.050, 0.068) * tint;
	vec3 emis = vec3(0.0);
	if (mid == 6) {
		// beacons / neon crowns on the tallest towers
		float blink = 0.62 + 0.38 * sin(TIME * 1.3 + seed * 9.0);
		vec3 c = tint;
		if (c.r + c.g + c.b < 0.1) { c = vec3(1.0, 0.10, 0.055); }
		wall = c * 0.16;
		emis = c * 1.7 * blink * emissive_boost;
	} else {
		float up = abs(v_wn.y);
		if (up < 0.55) {
			vec2 bay = vec2(4.15, 4.55);
			vec2 cell = v_uv / bay;
			vec2 id = floor(cell);
			vec2 f = fract(cell);
			float px = max(fwidth(cell.x), fwidth(cell.y));
			vec2 lo = vec2(0.30, 0.30);
			vec2 hi = vec2(0.70, 0.74);
			vec2 d = max(lo - f, f - hi);
			float inside = 1.0 - smoothstep(0.0, max(px * 1.1, 0.004), max(d.x, d.y));
			float fade = smoothstep(0.18, 0.8, px);
			// Whole-floor lighting: offices switch on by floor, not by pane, so
			// distant towers read as lit bands instead of RGB confetti.
			float floor_id = id.y;
			float floor_r = h12(vec2(floor_id, seed * 3.0));
			float row_lit = step(1.0 - lit_ratio, floor_r);
			float pane = h12(id + vec2(seed * 61.0, seed * 23.0));
			float lit = row_lit * mix(0.55, 1.0, step(0.18, pane));
			// Two accent families (cool cyan-white / warm sodium) and a rare
			// magenta sign, chosen per run of floors instead of per window.
			float fam = h12(vec2(floor(floor_id * 0.35), seed * 7.0));
			vec3 wcol = mix(vec3(0.74, 0.86, 1.0), vec3(1.0, 0.74, 0.42), step(0.46, fam));
			wcol = mix(wcol, vec3(0.88, 0.32, 0.54),
				step(0.955, h12(id * 1.7 + seed * 13.0)) * 0.65);
			float inten = mix(0.62, 1.0, h12(vec2(floor_id, seed * 11.0)));
			inside = mix(inside, 0.24, fade);
			lit = mix(lit, lit_ratio, fade * 0.8);
			// mullion columns and floor spandrels keep it architectural
			float mull = 1.0 - smoothstep(0.0, max(px, 0.004), min(abs(f.x - lo.x), abs(f.x - hi.x)));
			float spandrel = 1.0 - smoothstep(0.0, max(px, 0.004), min(f.y, 1.0 - f.y));
			// the spandrel line cuts the lit band so floors stay legible
			emis = wcol * lit * inside * inten * (1.0 - spandrel * 0.85);
			wall *= 1.0 - spandrel * 0.55;
			wall = mix(wall, vec3(0.075, 0.082, 0.095), spandrel * 0.55);
			wall = mix(wall, vec3(0.11, 0.12, 0.14), mull * 0.35);
			// glazing tint in unlit cells
			wall = mix(wall, vec3(0.018, 0.030, 0.046), inside * 0.7);
		} else {
			wall = vec3(0.028, 0.031, 0.036) * tint;
		}
		// roof edge highlight so the silhouette does not merge with the sky
		wall += vec3(0.012, 0.016, 0.024) * smoothstep(0.65, 1.0, abs(v_wn.y));
	}
	float dist = length(VERTEX);
	float hz = smoothstep(haze_start, haze_end, dist);
	emis *= 1.0 + smoothstep(500.0, 2600.0, dist) * 0.45;
	vec3 haze = mix(haze_color, haze_top, clamp(v_wn.y * 0.5 + 0.35, 0.0, 1.0));
	ALBEDO = mix(wall, haze, hz);
	ALBEDO += wall * 0.42 * (1.0 - hz);
	EMISSION = emis * (1.0 - hz * 0.82);
	ROUGHNESS = 0.92;
	SPECULAR = 0.1;
	METALLIC = 0.0;
}
