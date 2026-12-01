shader_type spatial;
// Cockpit canopy glass: dark tinted laminate, strong fresnel sheen, rain
// droplets and running water streaks, faint cyan instrument spill inside.

render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform vec3 tint_color : source_color = vec3(0.035, 0.075, 0.10);
uniform vec3 rim_color : source_color = vec3(0.42, 0.78, 0.92);
uniform vec3 instrument_color : source_color = vec3(0.20, 0.72, 0.82);
uniform float base_alpha : hint_range(0.05, 0.95) = 0.42;
uniform float rim_power : hint_range(1.0, 6.0) = 2.6;
uniform float rain_amount : hint_range(0.0, 1.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 lp;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	vec3 nm = texture(normal_tex, UV * vec2(2.6, 1.7)).rgb * 2.0 - 1.0;

	// rain droplets: sparse beads, each a tiny lens bump
	vec2 duv = UV * vec2(13.0, 9.0);
	vec2 cell = fract(duv) - 0.5;
	vec2 cid = floor(duv);
	float present = step(0.62, hash21(cid + 4.1));
	float drop = present * smoothstep(0.20, 0.06, length(cell * vec2(1.0, 1.35)));
	vec2 grad = normalize(cell + vec2(0.0001)) * drop;
	nm.xy += grad * 0.55 * rain_amount;

	// running streaks: stretched noise columns drifting down
	float streak = vnoise(vec2(UV.x * 26.0, UV.y * 2.1 + TIME * 0.32));
	streak = smoothstep(0.72, 0.95, streak) * rain_amount;
	nm.y += (streak - 0.5) * 0.22;

	NORMAL_MAP = normalize(nm);
	NORMAL_MAP_DEPTH = normal_strength;

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, rim_power);

	vec3 col = mix(tint_color, rim_color * 0.55, fres * 0.85);
	col += rim_color * streak * 0.05;

	// faint dashboard / console glow visible through the laminate
	float glow = smoothstep(-0.62, -0.18, lp.y) * smoothstep(0.9, -1.2, lp.z);
	EMISSION = instrument_color * glow * 0.09;

	ALBEDO = col;
	METALLIC = 0.25;
	ROUGHNESS = mix(0.055, 0.18, ndv) + streak * 0.05;
	SPECULAR = 0.9;
	ALPHA = clamp(base_alpha + fres * 0.55 + streak * 0.10, 0.10, 0.94);
}
