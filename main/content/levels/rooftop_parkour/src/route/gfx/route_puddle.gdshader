// ============================================================================
//  route_puddle.gdshader — Physically-Based Rainwater Film & Contact AO Decal
//  STRICT ZERO EMISSION: relies 100% on crisp GGX Fresnel mirror specular
//  (roughness ~0.03-0.05) + multi-layered animated raindrop concentric ripple
//  normals catching real sky cubemap and local OmniLight/SpotLight reflections!
//  `shadows_disabled` prevents coplanar directional shadow-map striping acne
//  against the underlying concrete slab 4mm below.
// ============================================================================
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://rooftop_parkour/src/route/gfx/route_math.gdshaderinc"

uniform vec3 water_color : source_color = vec3(0.010, 0.014, 0.020);
uniform float alpha_base : hint_range(0.0, 1.0) = 0.52;
uniform float ripple_strength : hint_range(0.0, 2.5) = 1.0;
uniform float seed = 0.0;
uniform bool is_ao = false;

varying vec3 v_wp;
varying vec3 v_wn;
varying vec2 v_uv;
varying vec4 v_col;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_col = COLOR;
}

void fragment() {
	if (is_ao) {
		float d = length(v_uv - vec2(0.5)) * 2.0;
		float mask = smoothstep(1.0, 0.22, d);
		ALBEDO = vec3(0.008, 0.009, 0.012);
		ALPHA = clamp(mask * alpha_base * v_col.a * 0.72, 0.0, 0.72);
		ROUGHNESS = 0.96;
		METALLIC = 0.0;
		SPECULAR = 0.0;
		EMISSION = vec3(0.0);
	} else {
		// Soft organic puddle shoreline so rectangular boxes blend seamlessly onto the deck
		vec2 edge_uv = abs(v_uv - vec2(0.5)) * 2.0;
		vec2 mp = v_wp.xz * R_WORLD_TO_M;
		float shore_n = r_fbm2(mp * 1.35 + seed * 3.1, 3);
		float radial = length(edge_uv * vec2(0.95, 0.98)) - (shore_n - 0.5) * 0.34;
		float box_fade = 1.0 - smoothstep(0.76, 0.98, max(edge_uv.x, edge_uv.y));
		float puddle_mask = (1.0 - smoothstep(0.54, 0.94, radial)) * box_fade;
		puddle_mask *= smoothstep(0.5, 0.9, v_wn.y);

		float t = TIME;
		vec2 g1 = mp * 1.85 + vec2(seed, seed * 1.7);
		vec2 id1 = floor(g1);
		vec2 f1 = fract(g1) - 0.5;
		float ph1 = fract(t * 1.30 + r_hash21(id1) * 11.0);
		float rad1 = length(f1 - (r_hash22(id1 + 4.1) - 0.5) * 0.35);
		float ring1 = sin((rad1 - ph1 * 0.44) * 48.0)
			* smoothstep(0.14, 0.0, abs(rad1 - ph1 * 0.44)) * (1.0 - ph1);

		vec2 g2 = mp * 2.65 + vec2(7.3 + seed, 2.9);
		vec2 id2 = floor(g2);
		vec2 f2 = fract(g2) - 0.5;
		float ph2 = fract(t * 1.65 + r_hash21(id2 + 9.2) * 13.0);
		float rad2 = length(f2 - (r_hash22(id2 + 8.3) - 0.5) * 0.32);
		float ring2 = sin((rad2 - ph2 * 0.40) * 54.0)
			* smoothstep(0.12, 0.0, abs(rad2 - ph2 * 0.40)) * (1.0 - ph2);

		float wind = r_noise2(mp * 4.5 + vec2(t * 0.45, t * 0.18)) - 0.5;
		float h = (ring1 * 0.0038 + ring2 * 0.0028 + wind * 0.0010) * ripple_strength * puddle_mask;

		vec3 V_dir = normalize(CAMERA_POSITION_WORLD - v_wp);
		float ndv = clamp(dot(normalize(v_wn), V_dir), 0.0, 1.0);
		float fres = 0.04 + 0.96 * pow(1.0 - ndv, 4.2);

		ALBEDO = water_color;
		ALPHA = clamp((alpha_base * 0.30 + fres * 0.78) * puddle_mask, 0.0, 0.92);
		ROUGHNESS = clamp(0.032 + 0.028 * abs(ring1 + ring2) * ripple_strength, 0.025, 0.12);
		METALLIC = 0.12;
		SPECULAR = 1.0;
		EMISSION = vec3(0.0);
		NORMAL = r_bump(NORMAL, VERTEX, h, 1.35);
	}
}
