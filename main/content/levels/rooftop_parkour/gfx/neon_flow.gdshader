shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// ============================================================================
// neon_flow.gdshader
// Flowing / flickering / strobing HDR neon strip shader for building edges,
// stair treads, signage trim, and cyberpunk police warning beacons.
// Dual-pipeline compatible: Godot 4.7.2 gl_compatibility & forward_plus.
// ============================================================================

uniform sampler2D pattern_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec3 primary_color : source_color = vec3(0.12, 0.90, 1.0);
uniform vec3 secondary_color : source_color = vec3(1.0, 0.16, 0.58);
uniform float emission_energy : hint_range(0.0, 16.0) = 4.2;
uniform float core_hotness : hint_range(0.0, 1.0) = 0.35;

uniform float flow_speed = 1.6;
uniform float flow_scale = 2.5;
uniform float flow_sharpness : hint_range(0.5, 8.0) = 2.4;
uniform float flow_intensity : hint_range(0.0, 1.0) = 0.65;
uniform int flow_axis : hint_range(0, 1) = 0; // 0 = U axis, 1 = V axis

uniform float glitch_amount : hint_range(0.0, 1.0) = 0.18;
uniform float glitch_speed = 9.0;
uniform float flicker_seed = 0.0;

uniform float hue_shift_speed = 0.0;
uniform float hue_shift_amount : hint_range(0.0, 1.0) = 0.0;

// Strobe mode > 0.5 alternates primary_color & secondary_color (e.g. police red/blue)
uniform float strobe_mode : hint_range(0.0, 1.0) = 0.0;
uniform float strobe_speed = 7.5;

varying vec3 v_color;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

vec3 hue_rotate(vec3 col, float angle) {
	const vec3 k = vec3(0.57735, 0.57735, 0.57735);
	float cos_a = cos(angle);
	return col * cos_a + cross(k, col) * sin(angle) + k * dot(k, col) * (1.0 - cos_a);
}

void vertex() {
	v_color = COLOR.rgb;
}

void fragment() {
	float axis_coord = (flow_axis == 0) ? UV.x : UV.y;
	float cross_coord = (flow_axis == 0) ? UV.y : UV.x;

	// Diffuser tube pattern & normal map
	float diffuser = texture(pattern_tex, UV * vec2(2.0, 1.0)).r;
	NORMAL_MAP = texture(normal_tex, UV * vec2(2.0, 1.0)).rgb;
	NORMAL_MAP_DEPTH = 0.45;

	// Scanning light pulse traveling along the strip
	float scan_wave = 0.5 + 0.5 * sin((axis_coord * flow_scale - TIME * flow_speed) * 6.28318);
	float scan_pulse = pow(scan_wave, flow_sharpness);
	float flow_mod = mix(1.0, 0.35 + 1.15 * scan_pulse, flow_intensity);

	// Faulty voltage flicker / glitch bursts
	float t_step = floor(TIME * glitch_speed + flicker_seed * 17.0);
	float r_glitch = hash11(t_step + flicker_seed * 3.7);
	float glitch_drop = 1.0 - step(1.0 - glitch_amount * 0.35, r_glitch) * (0.45 + 0.5 * hash11(t_step * 2.3));
	float micro_buzz = 1.0 - glitch_amount * 0.12 * sin(TIME * 47.0 + axis_coord * 18.0);
	float stability = clamp(glitch_drop * micro_buzz, 0.08, 1.15);

	// Color blending: flow gradient + optional hue shift + optional police strobe
	vec3 col = mix(primary_color, secondary_color, scan_pulse * 0.35);
	if (hue_shift_amount > 0.001) {
		float h_angle = TIME * hue_shift_speed + axis_coord * 1.5;
		col = mix(col, max(hue_rotate(col, h_angle), vec3(0.0)), hue_shift_amount);
	}
	if (strobe_mode > 0.5) {
		float half_cycle = step(0.5, fract(TIME * strobe_speed * 0.25 + flicker_seed));
		float double_flash = step(0.35, fract(TIME * strobe_speed));
		vec3 strobe_col = mix(primary_color, secondary_color, half_cycle);
		col = mix(col, strobe_col, strobe_mode);
		flow_mod = mix(flow_mod, 0.15 + 1.65 * double_flash, strobe_mode);
	}

	// Cross-sectional phosphor diffusion + view-facing hot core
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float tube_profile = 0.72 + 0.28 * sin(clamp(cross_coord, 0.0, 1.0) * 3.14159);
	vec3 phosphor = mix(col, vec3(1.0), core_hotness * pow(facing, 2.0) * tube_profile);

	ALBEDO = col * (0.18 + 0.12 * diffuser) * v_color;
	METALLIC = 0.05;
	ROUGHNESS = 0.28;
	SPECULAR = 0.35;
	EMISSION = phosphor * v_color * emission_energy * flow_mod * stability * (0.82 + 0.18 * diffuser) * tube_profile;
}
