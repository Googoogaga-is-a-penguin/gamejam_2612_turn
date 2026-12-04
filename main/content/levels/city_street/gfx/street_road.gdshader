shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Physically-Based Wet Asphalt, Puddle, Sidewalk & Paint Shader (EMISSION = 0)
uniform sampler2D noise_tex : filter_linear_mipmap, hint_default_white, repeat_enable;
uniform vec3 base_albedo : source_color = vec3(0.18, 0.20, 0.25);
uniform vec3 sec_albedo : source_color = vec3(0.08, 0.09, 0.12);
uniform vec3 grime_col : source_color = vec3(0.032, 0.030, 0.036);
uniform float base_roughness : hint_range(0.03, 0.98) = 0.56;
uniform float base_metallic : hint_range(0.0, 0.98) = 0.06;
uniform float wetness : hint_range(0.0, 1.0) = 0.88;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.60;
uniform int road_mode = 0;

varying vec3 v_world;
varying vec3 v_nrm;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 N = normalize(v_nrm);
	vec3 pm = v_world * 0.547;
	float dist_m = length(v_world - CAMERA_POSITION_WORLD) * 0.547;
	float near_fade = clamp(1.0 - dist_m / 42.0, 0.0, 1.0);
	float micro_fade = clamp(1.0 - dist_m / 18.0, 0.0, 1.0);

	vec2 p = (abs(N.y) > 0.5) ? pm.xz : vec2(pm.x + pm.z, pm.y);
	vec3 n_macro = texture(noise_tex, p * 0.022).rgb;
	vec3 n_fine = texture(noise_tex, p * 0.35).rgb;

	vec3 alb = base_albedo;
	float rough = base_roughness;
	float met = base_metallic;
	float spec = 0.52;
	float ao = 1.0;
	vec2 n_grad = vec2(0.0);

	if (road_mode == 0) {
		float agg = mix(0.5, n_fine.g * 0.55 + n_fine.b * 0.45, micro_fade);
		float crack = smoothstep(0.74, 0.84, n_macro.b) * near_fade;

		alb = mix(sec_albedo, base_albedo, smoothstep(0.26, 0.74, n_macro.r));
		alb *= (0.78 + 0.44 * agg) * (1.0 - crack * 0.40);

		float rut = exp(-pow((abs(p.y) - 2.35) * 0.65, 2.0)) * 0.18
			+ exp(-pow((abs(p.y) - 5.10) * 0.55, 2.0)) * 0.14;
		float pud = smoothstep(1.0 - puddle_amount, 1.0 - puddle_amount + 0.18, n_macro.g + rut) * wetness * clamp(N.y, 0.0, 1.0);

		// Sparse, organic raindrop ripples only in ~34% of active puddle cells
		vec2 rp = p * 1.45 + vec2(n_macro.r * 1.7, n_macro.b * 1.7);
		vec2 rf = fract(rp) - 0.5;
		float rnd_r = fract(sin(dot(floor(rp), vec2(12.9898, 78.233))) * 43758.5453);
		float active_drop = step(0.66, rnd_r);
		float rt = fract(TIME * 1.15 + rnd_r * 13.0);
		float rd = max(length(rf), 0.001);
		float ring = cos((rd - rt * 0.38) * 42.0) * smoothstep(0.38, 0.0, abs(rd - rt * 0.38)) * (1.0 - rt) * active_drop * pud * micro_fade;

		float dry_rough = clamp(0.55 + (0.5 - agg) * 0.24 + crack * 0.08, 0.42, 0.68);
		alb = mix(alb * 0.76, vec3(0.016, 0.022, 0.032), pud * 0.76);
		rough = mix(dry_rough, 0.052, pud);
		met = mix(0.04, 0.36, pud);
		spec = mix(0.46, 0.92, pud);
		ao = 1.0 - crack * 0.32;
		n_grad = (vec2(n_fine.b, n_fine.g) - 0.5) * 0.18 * (1.0 - pud * 0.94) * micro_fade + (rf / rd) * ring * 0.038;
	} else if (road_mode == 1) {
		vec2 rp = p * 1.55 + vec2(n_macro.g * 1.4, n_macro.r * 1.4);
		vec2 rf = fract(rp) - 0.5;
		float rnd_r = fract(sin(dot(floor(rp), vec2(12.9898, 78.233))) * 43758.5453);
		float active_drop = step(0.68, rnd_r);
		float rt = fract(TIME * 1.25 + rnd_r * 11.3);
		float rd = max(length(rf), 0.001);
		float ring = cos((rd - rt * 0.36) * 44.0) * smoothstep(0.36, 0.0, abs(rd - rt * 0.36)) * (1.0 - rt) * active_drop * micro_fade;
		alb = mix(base_albedo * 0.52, vec3(0.014, 0.020, 0.032), 0.76 + 0.14 * n_macro.g);
		rough = mix(0.080, 0.042, n_macro.g);
		met = 0.38;
		spec = 0.94;
		n_grad = (rf / rd) * ring * 0.035;
	} else if (road_mode == 2) {
		vec2 tile = p / 1.5;
		vec2 tid = floor(tile);
		vec2 tf = fract(tile) - 0.5;
		vec2 atf = abs(tf);
		float joint = smoothstep(0.47, 0.496, max(atf.x, atf.y)) * near_fade;
		float slab_rnd = fract(sin(dot(tid, vec2(12.9898, 78.233))) * 43758.5453);
		float pud = smoothstep(1.0 - puddle_amount, 1.0 - puddle_amount + 0.20, n_macro.r) * wetness * clamp(N.y, 0.0, 1.0);

		alb = base_albedo * (0.90 + 0.18 * slab_rnd) * (0.86 + 0.24 * n_fine.r) * (1.0 - joint * 0.46);
		alb = mix(alb * 0.80, vec3(0.020, 0.026, 0.036), pud * 0.68);
		rough = mix(clamp(base_roughness + (0.5 - n_fine.r) * 0.14, 0.42, 0.72), 0.055, pud);
		met = mix(0.05, 0.34, pud);
		spec = mix(0.44, 0.88, pud);
		ao = 1.0 - joint * 0.45;
		n_grad = sign(tf) * smoothstep(0.45, 0.495, atf) * 0.14 * near_fade * (1.0 - pud);
	} else {
		float wear = smoothstep(0.46, 0.84, n_fine.r);
		alb = mix(base_albedo, grime_col * 2.2, wear * 0.52);
		rough = clamp(mix(base_roughness, 0.76, wear) - wetness * 0.16, 0.18, 0.84);
		met = 0.04;
		spec = 0.54;
	}

	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.035, 0.98);
	METALLIC = clamp(met, 0.0, 0.96);
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.55;

	if (abs(N.y) > 0.5) {
		vec3 wn = normalize(N + vec3(n_grad.x, 0.0, n_grad.y));
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	}
}
