shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Underside: machined titanium with stamped ribs, heat staining around the
// thruster ring and faint cyan service markings.

#include "luxury_common.gdshaderinc"

uniform vec3 metal_dark : source_color = vec3(0.028, 0.031, 0.038);
uniform vec3 metal_light : source_color = vec3(0.14, 0.155, 0.18);
uniform vec3 heat_tint : source_color = vec3(0.42, 0.28, 0.20);
uniform vec3 tech_color : source_color = vec3(0.22, 0.72, 0.95);
uniform sampler2D normal_tex : hint_normal;
uniform float rib_scale = 15.0;
uniform float rib_strength : hint_range(0.0, 2.0) = 1.0;

varying vec3 v_obj;
varying vec3 v_on;

void vertex() {
	v_obj = VERTEX;
	v_on = NORMAL;
}

void fragment() {
	vec3 n_obj = normalize(v_on);
	mat3 frame = lux_axis_frame(n_obj);
	vec2 uv = lux_axis_uv(v_obj, n_obj);

	// Concentric machining rings around the keel + longitudinal stiffeners.
	float r = length(v_obj.xz);
	float ring = 0.5 + 0.5 * sin(r * rib_scale * 6.28318);
	float rib = smoothstep(0.72, 0.98, abs(sin(v_obj.z * 21.0)));
	float panel = floor(v_obj.z * 3.0);
	float tone = (lux_hash21(vec2(panel, 3.1)) - 0.5) * 0.12;

	vec3 nt = texture(normal_tex, uv * 1.8).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nt.xy * 0.55, 1.0);
	n_tan.y += (ring - 0.5) * rib_strength * 0.55 + rib * 0.35;
	vec3 n_pert = normalize(frame * normalize(n_tan));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	// Heat bloom close to the nozzle ring.
	float edge_heat = smoothstep(0.0, 1.0, 1.0 - abs(v_obj.y + 1.52) * 2.2);
	vec3 col = mix(metal_dark, metal_light, ring * 0.35 + rib * 0.22 + tone);
	col = mix(col, heat_tint * 0.35, edge_heat * 0.18);

	// Thin service line along the keel centre.
	float line = lux_line(v_obj.x, 0.0, 0.006) * step(abs(v_obj.y + 1.58), 0.10);
	col = mix(col, tech_color * 0.5, line * 0.55);

	ALBEDO = col;
	METALLIC = 0.85;
	ROUGHNESS = clamp(0.30 + ring * 0.08 + rib * 0.20 + (1.0 - abs(n_obj.y)) * 0.06, 0.12, 0.75);
	EMISSION = tech_color * line * 0.12;
	AO = mix(0.5, 1.0, ring);
}
