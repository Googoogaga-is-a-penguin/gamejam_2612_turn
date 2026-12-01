// Post-process + optional wet-lens layer.
//
// Always-on filmic grade (screen space): radial chromatic aberration, highlight
// desaturation (kills "pure RGB" neon), cool-shadow / warm-highlight split tone,
// a soft blur-based rain/fog scatter, fine animated grain and a gentle vignette.
// On top of that, the optional lens droplets/rivulets (strength=0 disables only
// the droplets; the grade stays).
//
// CanvasLayer only. The capture harness hides CanvasLayers, so official stills
// do not include the grain/CA; the in-game image does. The dedicated fx capture
// driver keeps this layer visible for look-dev comparisons.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;

// wet lens droplets (optional)
uniform float strength : hint_range(0.0, 1.5) = 0.45;
uniform float droplet_scale = 1.0;
uniform float rivulet_scale = 1.0;

// always-on filmic post grade
uniform float post_strength : hint_range(0.0, 1.5) = 1.0;
uniform float ca_strength = 0.0016;
uniform float grain_strength = 0.010;
uniform float scatter_strength = 0.060;
uniform float scatter_lod = 2.4;
uniform float highlight_desat : hint_range(0.0, 1.0) = 0.34;
uniform vec3 shadow_tint = vec3(0.014, 0.026, 0.050);
uniform vec3 highlight_tint = vec3(0.045, 0.014, -0.006);
uniform float vignette = 0.22;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 suv = uv;

	// ---- lens droplets (optional; strength=0 gives no distortion)
	vec2 grid = vec2(34.0, 19.0) * droplet_scale;
	vec2 sp = suv * grid;
	vec2 id = floor(sp);
	vec2 f = fract(sp) - 0.5;
	vec2 rnd = vec2(h21(id + 3.17), h21(id + 9.41));
	vec2 dpos = (rnd - 0.5) * 0.46;
	float exist = step(0.74, h21(id + 0.73));
	float rad = 0.10 + 0.20 * h11(id.x * 7.1 + id.y * 3.3);
	float d = length(f - dpos);
	float drop = smoothstep(rad, rad * 0.42, d) * exist;

	float col_id = floor(suv.x * 42.0 * rivulet_scale);
	float ch = h11(col_id + 4.7);
	float lx = fract(suv.x * 42.0 * rivulet_scale) - 0.5;
	float stream = smoothstep(0.055, 0.0, abs(lx)) * step(0.70, ch);
	float sy = fract(suv.y + TIME * (0.025 + 0.055 * ch) + ch * 11.0);
	stream *= smoothstep(0.0, 0.10, sy) * smoothstep(1.0, 0.55, sy);

	float edge = smoothstep(0.20, 0.78, length((uv - 0.5) * vec2(1.35, 1.0)));
	float mask = clamp(drop + stream * 0.35, 0.0, 1.0) * edge;

	vec2 dir = normalize(f - dpos + vec2(0.0001));
	vec2 droff = dir * drop * 0.0022 * strength
		+ vec2(0.0, 0.0016 * stream) * strength;

	// ---- radial chromatic aberration (samples R/B slightly apart at edges)
	vec2 cdir = uv - 0.5;
	float cr2 = dot(cdir, cdir);
	vec2 ca = cdir * cr2 * ca_strength * 4.0 * post_strength;
	vec2 base_uv = clamp(uv + droff, vec2(0.001), vec2(0.999));
	vec3 col;
	col.r = texture(screen_tex, clamp(base_uv + ca, vec2(0.001), vec2(0.999))).r;
	col.g = texture(screen_tex, base_uv).g;
	col.b = texture(screen_tex, clamp(base_uv - ca, vec2(0.001), vec2(0.999))).b;

	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));

	// ---- highlight desaturation: pure neon RGB becomes lit glass, not plastic
	col = mix(col, vec3(luma), smoothstep(0.60, 1.0, luma) * highlight_desat * post_strength);

	// ---- cool shadows / warm highlights (filmic split tone)
	float sh = 1.0 - smoothstep(0.08, 0.48, luma);
	float hi = smoothstep(0.48, 0.95, luma);
	col += (shadow_tint * sh + highlight_tint * hi) * post_strength;

	// ---- rain/fog scattering: a very soft blurred veil around bright sources
	vec3 blur = textureLod(screen_tex, uv, scatter_lod).rgb;
	float bl = dot(blur, vec3(0.2126, 0.7152, 0.0722));
	col += blur * scatter_strength * smoothstep(0.22, 0.90, bl) * post_strength;

	// ---- fine animated grain, stronger in shadows (kills banding/flat areas)
	float g = h21(uv * vec2(1920.0, 1080.0) + TIME * 61.0) - 0.5;
	col += g * grain_strength * (0.45 + 0.55 * (1.0 - smoothstep(0.0, 0.70, luma))) * post_strength;

	// ---- lens droplet rim highlights
	float rim = smoothstep(rad * 1.05, rad * 0.72, d) * smoothstep(rad * 0.40, rad * 0.78, d);
	vec3 hi_l = vec3(0.55, 0.68, 0.90) * rim * 0.05 * strength * exist;
	hi_l += vec3(0.35, 0.45, 0.70) * stream * 0.05 * strength;

	// ---- gentle vignette
	float vig = smoothstep(0.42, 1.0, length((uv - 0.5) * vec2(1.25, 1.0)));
	col *= 1.0 - vignette * vig;

	COLOR = vec4(col + hi_l, 1.0);
}
