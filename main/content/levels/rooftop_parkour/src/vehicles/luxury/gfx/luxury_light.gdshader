shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// Emissive lamp lenses. style 0 = light blade, 1 = LED matrix, 2 = segmented
// bar, 3 = soft cove strip. UV.x runs along the strip, UV.y across it.

#include "luxury_common.gdshaderinc"

uniform vec3 light_color : source_color = vec3(0.74, 0.92, 1.0);
uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);
uniform float intensity = 6.0;
uniform float pulse_speed = 0.0;
uniform float pulse_depth : hint_range(0.0, 1.0) = 0.0;
uniform int style = 0;
uniform float led_density = 42.0;
uniform sampler2D normal_tex : hint_normal;

varying vec3 v_obj;
varying vec3 v_on;

void vertex() {
	v_obj = VERTEX;
	v_on = NORMAL;
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float fres = clamp(pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 2.0), 0.0, 1.0);

	float mask = 1.0;
	float hot = 1.0;
	if (style == 0) {
		// Continuous blade with a soft elliptical falloff across its width.
		mask = 1.0 - smoothstep(0.55, 1.0, abs(v * 2.0 - 1.0));
		hot = 1.0 - abs(v * 2.0 - 1.0);
	} else if (style == 1) {
		// LED matrix: two staggered rows of round emitters.
		vec2 g = vec2(u * led_density, v * 2.0);
		vec2 cell = abs(fract(g) - 0.5);
		float dot_mask = 1.0 - smoothstep(0.20, 0.34, length(cell * vec2(1.0, 1.15)));
		mask = dot_mask * 0.85 + 0.15;
		hot = dot_mask;
	} else if (style == 2) {
		// Segmented bar: vertical slats with a dark gap.
		float seg = abs(fract(u * led_density * 0.5) - 0.5);
		mask = smoothstep(0.06, 0.14, seg);
		hot = mask * (1.0 - abs(v * 2.0 - 1.0));
	} else {
		// Soft cove strip, brightest along its centre line.
		mask = 1.0 - smoothstep(0.0, 1.0, abs(v * 2.0 - 1.0));
		hot = mask * mask;
	}

	float pulse = 1.0;
	if (pulse_depth > 0.001 && pulse_speed > 0.001) {
		pulse = 1.0 - pulse_depth * (0.5 + 0.5 * sin(TIME * pulse_speed + u * 6.28318));
	}

	// A travelling glint keeps long strips alive.
	float glint = 0.86 + 0.14 * sin(u * 14.0 - TIME * 1.3 + v * 3.0);
	vec3 col = mix(light_color, core_color, clamp(hot, 0.0, 1.0) * 0.85);
	float edge = 0.55 + 0.45 * fres;
	ALBEDO = col * 0.06;
	METALLIC = 0.15;
	ROUGHNESS = 0.08 + (1.0 - hot) * 0.22;
	EMISSION = col * intensity * mask * pulse * glint * edge;
}
