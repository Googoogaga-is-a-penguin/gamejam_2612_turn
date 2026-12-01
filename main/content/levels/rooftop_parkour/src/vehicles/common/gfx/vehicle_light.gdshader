shader_type spatial;
// ============================================================================
//  vehicle_light — all opaque emissive lenses in one pipeline.
//  style 0 sedan LED lens, 1 luxury lamp (lens_style 0..3), 2 police lamp,
//  3 truck emissive lamp.  HDR output feeds bloom.
// ============================================================================

render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled, fog_disabled;

#include "res://rooftop_parkour/src/vehicles/common/gfx/vehicle_common.gdshaderinc"

uniform int style = 0;

uniform vec3 tint : source_color = vec3(0.82, 0.90, 1.0);
uniform vec3 core_tint : source_color = vec3(1.0, 0.97, 0.90);
uniform vec3 light_color : source_color = vec3(0.74, 0.92, 1.0);
uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);

uniform float energy = 3.2;
uniform float intensity = 6.0;
uniform float strength : hint_range(0.0, 24.0) = 5.0;
uniform float segments = 14.0;
uniform float stripe_mix : hint_range(0.0, 1.0) = 0.6;
uniform float hot_spot : hint_range(0.0, 2.0) = 0.7;
uniform float pulse : hint_range(0.0, 2.0) = 1.0;
uniform float lens_vignette : hint_range(0.0, 1.0) = 0.35;
uniform float pulse_speed = 0.0;
uniform float pulse_depth : hint_range(0.0, 1.0) = 0.0;
uniform int lens_style = 0;
uniform float led_density = 42.0;
uniform float flicker : hint_range(0.0, 1.0) = 0.0;
uniform float ring_pattern : hint_range(0.0, 1.0) = 0.0;
uniform float lens_dirt : hint_range(0.0, 1.0) = 0.0;
uniform float blink_rate = 0.0;
uniform float blink_depth : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;
uniform float lens_rings : hint_range(0.0, 40.0) = 9.0;
uniform float seed = 0.0;
uniform bool has_normal = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 lens_uv;

void vertex() {
	lens_uv = UV;
}

void fragment() {
	if (style == 0) {
		// ------------------------------------------------------------- sedan
		vec2 q = UV * 2.0 - 1.0;
		float radial = clamp(1.0 - length(q), 0.0, 1.0);

		float band = sin(UV.x * segments * PI * 2.0) * 0.5 + 0.5;
		band = smoothstep(0.25, 0.72, band);
		float led = mix(1.0, band, stripe_mix);

		float core = smoothstep(0.15, 0.95, radial) * hot_spot + 0.65;
		float vig = mix(1.0, smoothstep(0.0, 0.62, radial), lens_vignette);

		vec3 col = mix(tint, core_tint, clamp(core * 0.45, 0.0, 1.0));
		ALBEDO = col * energy * led * core * vig * pulse;
	} else if (style == 1) {
		// ------------------------------------------------------------- luxury
		float u = UV.x;
		float v = UV.y;
		float fres = clamp(pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 2.0), 0.0, 1.0);

		float mask = 1.0;
		float hot = 1.0;
		if (lens_style == 0) {
			mask = 1.0 - smoothstep(0.55, 1.0, abs(v * 2.0 - 1.0));
			hot = 1.0 - abs(v * 2.0 - 1.0);
		} else if (lens_style == 1) {
			vec2 g = vec2(u * led_density, v * 2.0);
			vec2 cell = abs(fract(g) - 0.5);
			float dot_mask = 1.0 - smoothstep(0.20, 0.34, length(cell * vec2(1.0, 1.15)));
			mask = dot_mask * 0.85 + 0.15;
			hot = dot_mask;
		} else if (lens_style == 2) {
			float seg = abs(fract(u * led_density * 0.5) - 0.5);
			mask = smoothstep(0.06, 0.14, seg);
			hot = mask * (1.0 - abs(v * 2.0 - 1.0));
		} else {
			mask = 1.0 - smoothstep(0.0, 1.0, abs(v * 2.0 - 1.0));
			hot = mask * mask;
		}

		float pulse_v = 1.0;
		if (pulse_depth > 0.001 && pulse_speed > 0.001) {
			pulse_v = 1.0 - pulse_depth * (0.5 + 0.5 * sin(TIME * pulse_speed + u * 6.28318));
		}
		float glint = 0.86 + 0.14 * sin(u * 14.0 - TIME * 1.3 + v * 3.0);
		vec3 col = mix(light_color, core_color, clamp(hot, 0.0, 1.0) * 0.85);
		float edge = 0.55 + 0.45 * fres;
		ALBEDO = col * intensity * mask * pulse_v * glint * edge;
	} else if (style == 2) {
		// ------------------------------------------------------------- police
		float t = TIME;
		float f = 1.0;
		if (flicker > 0.0) {
			f = mix(1.0, 0.72 + 0.5 * v_hash21(vec2(floor(t * 14.0), 3.0)), flicker);
		}
		float ring = 1.0;
		if (ring_pattern > 0.5) {
			float r = length(UV - 0.5) * 2.0;
			ring = mix(0.42, 1.0, smoothstep(0.52, 0.94, r));
		}
		float dirt = smoothstep(0.55, 0.9, v_hash21(floor(UV * 23.0))) * lens_dirt;
		ALBEDO = tint * strength * f * ring * (1.0 - dirt);
	} else {
		// -------------------------------------------------------------- truck
		float blink = 1.0;
		if (blink_rate > 0.001 && blink_depth > 0.001) {
			blink = 1.0 - blink_depth * (0.5 + 0.5 * sin(TIME * blink_rate * TAU + phase));
		}
		float rings = 1.0;
		if (lens_rings > 0.5) {
			vec2 q = UV * 2.0 - 1.0;
			float r = length(q);
			rings = 0.72 + 0.28 * sin(r * lens_rings * PI + TIME * 1.2 + seed * 9.0);
		}
		ALBEDO = tint * energy * blink * rings;
	}
}
