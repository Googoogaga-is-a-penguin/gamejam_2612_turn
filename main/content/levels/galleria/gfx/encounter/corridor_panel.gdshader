shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://gfx/encounter/lib/math.gdshaderinc"

uniform vec3 base_col : source_color = vec3(0.24, 0.38, 0.42);
uniform vec3 trim_col : source_color = vec3(0.13, 0.17, 0.21);
uniform vec3 glow_col : source_color = vec3(0.48, 0.88, 0.95);
uniform vec3 fog_col : source_color = vec3(0.07, 0.10, 0.13);
uniform float fade_near = -82.0;
uniform float fade_far = -178.0;
uniform float center_x = 0.0;
uniform int mode = 0; // 0 = wall, 1 = ceiling, 2 = floor

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = (mode == 0) ? vec2(wpos.z, wpos.y) : vec2(wpos.x - center_x, wpos.z);
	float depth_fade = 1.0 - smoothstep(fade_near, fade_far, wpos.z);
	vec2 cell;
	vec2 f;
	float rnd;

	vec3 col = base_col;
	float rough = 0.36;
	float metal = 0.42;
	vec3 emis = vec3(0.0);
	float ao = 1.0;

	if (mode == 0) {
		float seam = m_panels(p, vec2(3.25, 1.95), 0.0, 11.0, cell, f, rnd);
		float flute_ph = p.x * 16.0;
		float flute = 0.5 + 0.5 * sin(flute_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(flute_ph)));
		float upper = smoothstep(3.6, 3.8, p.y);
		col = mix(base_col, base_col * 1.18, upper * 0.45);
		col *= 0.94 + 0.10 * rnd;
		col = mix(col, col * (0.90 + 0.14 * flute), 0.45);
		col = mix(col, trim_col, seam * 0.65);
		float rail = (1.0 - smoothstep(0.03, 0.09, abs(p.y - 1.25)))
			+ (1.0 - smoothstep(0.03, 0.09, abs(p.y - 5.90)));
		col = mix(col, trim_col * 0.82, clamp(rail, 0.0, 1.0));
		float bay_x = abs(fract((wpos.z + 3.25) / 6.5) - 0.5) * 6.5;
		float slot = (1.0 - smoothstep(0.025, 0.065, bay_x)) * step(1.5, p.y) * (1.0 - step(5.6, p.y));
		float dado_glow = (1.0 - smoothstep(0.015, 0.045, abs(p.y - 0.48)))
			* (0.40 + 0.60 * smoothstep(0.50, 0.95, fract(wpos.z * 0.18 + TIME * 0.45)));
		emis = glow_col * (slot * 0.85 + dado_glow * 0.62);
		ao = 1.0 - seam * 0.42;
		rough = 0.34 + seam * 0.16;
	} else if (mode == 1) {
		float seam = m_panels(p, vec2(2.4, 3.25), 0.0, 17.0, cell, f, rnd);
		float coffer = 1.0 - step(2.9, abs(wpos.x - center_x));
		col = mix(trim_col * 1.25, base_col * 0.78, coffer);
		col = mix(col, trim_col * 0.72, seam * 0.55);
		float light_bay = (1.0 - step(2.5, abs(wpos.x - center_x)))
			* (1.0 - smoothstep(0.16, 0.30, abs(fract(wpos.z / 6.5) - 0.5) * 6.5));
		emis = vec3(0.84, 0.94, 0.97) * light_bay * 1.40;
		metal = 0.48;
		rough = 0.44;
	} else {
		float seam = m_panels(p, vec2(2.4, 2.4), 0.0, 23.0, cell, f, rnd);
		float center_lane = 1.0 - smoothstep(1.25, 1.45, abs(wpos.x - center_x));
		float gz_ph = wpos.z * 28.0; float gx_ph = (wpos.x - center_x) * 24.0;
		float grate = 0.5 + 0.5 * sin(gz_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(gz_ph))) * sin(gx_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(gx_ph)));
		col = mix(base_col * 0.70, trim_col * 1.15 * (0.78 + 0.22 * grate), center_lane);
		col = mix(col, trim_col * 0.80, seam * 0.55);
		float guide = (1.0 - smoothstep(0.03, 0.08, abs(abs(wpos.x - center_x) - 2.35)))
			* (0.45 + 0.55 * smoothstep(0.45, 0.95, fract(wpos.z * 0.18 + TIME * 0.55)));
		emis = glow_col * guide * 0.92;
		metal = 0.45;
		rough = mix(0.24, 0.48, center_lane);
	}

	ALBEDO = mix(col, fog_col, depth_fade);
	METALLIC = metal * (1.0 - depth_fade);
	ROUGHNESS = mix(rough, 0.95, depth_fade);
	SPECULAR = 0.52 * (1.0 - depth_fade);
	AO = ao;
	EMISSION = emis * (1.0 - depth_fade);
}
