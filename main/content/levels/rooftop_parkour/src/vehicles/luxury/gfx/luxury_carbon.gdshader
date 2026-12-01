shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Standable carbon / ceramic deck plate. Procedural 2x2 twill weave with a
// generated normal map, laser-etched inlay border, wet gloss and a small
// cyan house emblem at the deck nose.

#include "luxury_common.gdshaderinc"

uniform vec3 carbon_dark : source_color = vec3(0.012, 0.014, 0.018);
uniform vec3 carbon_light : source_color = vec3(0.075, 0.082, 0.096);
uniform vec3 inlay_color : source_color = vec3(0.03, 0.28, 0.42);
uniform vec3 emblem_color : source_color = vec3(0.42, 0.86, 1.0);
uniform sampler2D weave_tex : hint_normal;
uniform sampler2D normal_tex : hint_normal;
uniform float weave_scale = 20.0;
uniform float weave_strength : hint_range(0.0, 2.0) = 0.18;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.7;

varying vec3 v_obj;
varying vec3 v_on;

void vertex() {
	v_obj = VERTEX;
	v_on = NORMAL;
}

void fragment() {
	vec3 n_obj = normalize(v_on);
	vec2 uv = v_obj.xz;
	float up = clamp(n_obj.y, 0.0, 1.0);

	// Twill weave: alternating warp/weft blocks. The texture already encodes
	// the rib normals; albedo uses the same block pattern for contrast.
	vec2 wuv = uv * weave_scale;
	vec2 cell = floor(wuv * 2.0);
	float block = mod(cell.x + cell.y, 2.0);
	float rib = 0.5 + 0.5 * sin(wuv.y * 6.28318 * 8.0 + block * 3.14159);
	float warp = 0.5 + 0.5 * sin(wuv.x * 6.28318 * 8.0 + block * 3.14159);
	float weave = mix(rib, warp, block) * 0.5 + 0.5;
	vec3 col = mix(carbon_dark, carbon_light, weave * 0.55);
	// Faint blue resin sheen on the weave crowns.
	col = mix(col, vec3(0.055, 0.10, 0.16), weave * up * 0.22);

	// Fine dust / rain film: broad streaks tuned for a soak.
	float wet = lux_fbm(uv * 1.6 + 4.0);
	col *= 0.92 + 0.16 * wet;

	// Laser-etched border line inset from the deck rim (rough rectangle).
	vec2 bp = abs(uv - vec2(0.0, 0.30));
	float border = max(lux_line(bp.x, 1.30, 0.010), lux_line(bp.y, 2.35, 0.010));
	border *= step(abs(uv.x), 1.36) * step(abs(uv.y - 0.30), 2.41);
	// Small triangular house crest at the deck nose.
	float crest = 0.0;
	{
		vec2 q = (uv - vec2(0.0, -1.15)) * vec2(1.0, 1.0);
		float tri = max(abs(q.x) * 0.9 + q.y * 0.9, -q.y - 0.014);
		crest = 1.0 - smoothstep(0.010, 0.020, tri);
		float inner = 1.0 - smoothstep(0.035, 0.045, abs(q.x) * 0.9 + q.y * 0.9 + 0.02);
		crest *= inner;
	}

	// Normal map (weave + micro texture) in the deck's local tangent frame.
	vec3 nw = texture(weave_tex, wuv * 0.5).rgb * 2.0 - 1.0;
	vec3 nf = texture(normal_tex, uv * 0.8).rgb * 2.0 - 1.0;
	vec3 n_tan = vec3(nw.xy * weave_strength + nf.xy * 0.35, 1.0);
	vec3 n_pert = normalize(vec3(n_tan.x, n_tan.z, n_tan.y));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_pert, 0.0)).xyz);

	ALBEDO = mix(col, inlay_color * 0.35, border * 0.7);
	METALLIC = 0.30 + border * 0.35;
	ROUGHNESS = clamp(0.40 + (1.0 - weave) * 0.10 + (1.0 - up) * 0.15 - wet * 0.05, 0.12, 0.85);
	CLEARCOAT = 0.38;
	CLEARCOAT_ROUGHNESS = 0.11 + (1.0 - up) * 0.10;
	SPECULAR = 0.5;
	EMISSION = emblem_color * crest * 0.55;
	AO = mix(0.72, 1.0, weave);
	AO_LIGHT_AFFECT = 0.4;
}
