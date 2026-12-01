shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://gfx/cargo_hold2/lib/math.gdshaderinc"

uniform vec3 base_col : source_color = vec3(0.42, 0.45, 0.48);
uniform vec3 trim_col : source_color = vec3(0.16, 0.19, 0.23);
uniform vec3 glow_col : source_color = vec3(0.32, 0.78, 0.86);
uniform vec3 fog_col : source_color = vec3(0.06, 0.08, 0.10);
uniform float fade_near = -88.0;
uniform float fade_far = -182.0;
uniform int mode = 0; // 0 = wall, 1 = ceiling, 2 = floor

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_NORMAL_MATRIX * NORMAL));
}

void fragment() {
	vec2 p = (mode == 0) ? vec2(wpos.z, wpos.y) : vec2(wpos.x, wpos.z);
	float depth_fade = 1.0 - smoothstep(fade_near, fade_far, wpos.z);
	vec2 cell;
	vec2 f;
	float rnd;

	vec3 col = base_col;
	float rough = 0.44;
	float metal = 0.46;
	vec3 emis = vec3(0.0);
	float ao = 1.0;

	if (mode == 0) {
		float seam = m_panels(p, vec2(3.25, 1.85), 0.0, 7.0, cell, f, rnd);
		float sub_seam = m_panels(p, vec2(1.625, 0.925), 0.0, 13.0, cell, f, rnd) * 0.4;
		float flute_ph = p.x * 14.0;
		float flute = 0.5 + 0.5 * sin(flute_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(flute_ph)));
		float mid_band = step(2.6, p.y) * (1.0 - step(5.2, p.y));
		col *= 0.92 + 0.14 * rnd;
		col = mix(col, base_col * (0.88 + 0.18 * flute), mid_band * 0.55);
		col = mix(col, trim_col, clamp(seam * 0.72 + sub_seam * 0.45, 0.0, 1.0));
		// Dado rails
		float rail = (1.0 - smoothstep(0.03, 0.09, abs(p.y - 1.35)))
			+ (1.0 - smoothstep(0.03, 0.09, abs(p.y - 5.65)));
		col = mix(col, trim_col * 0.85, clamp(rail, 0.0, 1.0));
		// Illuminated vertical slit every 6.5 m
		float bay_x = abs(fract((wpos.z + 3.25) / 6.5) - 0.5) * 6.5;
		float slot = (1.0 - smoothstep(0.025, 0.065, bay_x)) * step(1.6, p.y) * (1.0 - step(5.4, p.y));
		// Directional transit pulse along lower guide strip
		float strip = (1.0 - smoothstep(0.02, 0.055, abs(p.y - 0.55)))
			* (0.35 + 0.65 * smoothstep(0.55, 0.95, fract(wpos.z * 0.16 + TIME * 0.42)));
		emis = glow_col * (slot * 0.95 + strip * 0.65);
		ao = 1.0 - seam * 0.45;
		rough = 0.42 + seam * 0.16;
	} else if (mode == 1) {
		float seam = m_panels(p, vec2(2.6, 3.25), 0.0, 19.0, cell, f, rnd);
		float louver_ph = wpos.z * 11.0;
		float louver = 0.5 + 0.5 * sin(louver_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(louver_ph)));
		float center_bay = 1.0 - step(3.1, abs(wpos.x - 27.0));
		col = mix(trim_col * 1.15, base_col * 0.72, center_bay * (0.5 + 0.5 * louver));
		col = mix(col, trim_col * 0.7, seam * 0.6);
		float light_bay = (1.0 - step(2.6, abs(wpos.x - 27.0)))
			* (1.0 - smoothstep(0.18, 0.34, abs(fract(wpos.z / 6.5) - 0.5) * 6.5));
		emis = vec3(0.86, 0.92, 0.96) * light_bay * 1.35;
		metal = 0.55;
		rough = 0.48;
	} else {
		float seam = m_panels(p, vec2(2.2, 2.2), 0.0, 29.0, cell, f, rnd);
		float gz_ph = wpos.z * 26.0; float gx_ph = wpos.x * 26.0;
		float grate = 0.5 + 0.5 * sin(gz_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(gz_ph))) * sin(gx_ph) * (1.0 - smoothstep(1.2, 3.2, fwidth(gx_ph)));
		float center_lane = 1.0 - smoothstep(1.3, 1.5, abs(wpos.x - 27.0));
		col = mix(base_col * 0.85, trim_col * 1.1 * (0.75 + 0.25 * grate), center_lane);
		col = mix(col, trim_col * 0.8, seam * 0.5);
		float guide = (1.0 - smoothstep(0.03, 0.08, abs(abs(wpos.x - 27.0) - 2.35)))
			* (0.42 + 0.58 * smoothstep(0.45, 0.95, fract(wpos.z * 0.18 + TIME * 0.55)));
		emis = glow_col * guide * 0.95;
		metal = 0.52;
		rough = mix(0.32, 0.52, center_lane);
	}

	ALBEDO = mix(col, fog_col, depth_fade);
	METALLIC = metal * (1.0 - depth_fade);
	ROUGHNESS = mix(rough, 0.95, depth_fade);
	SPECULAR = 0.5 * (1.0 - depth_fade);
	AO = ao;
	EMISSION = emis * (1.0 - depth_fade);
}
