shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Ultra-fast Physically-Based Formwork Concrete, Refractory Brick, Riveted Black-Iron & Alloy Shader
// Zero self-emission (EMISSION = 0). Uses pre-baked seamless 3-octave noise texture for 1-second LLVM compile!

uniform sampler2D noise_tex : filter_linear_mipmap, hint_default_white, repeat_enable;
uniform vec3 base_albedo : source_color = vec3(0.24, 0.26, 0.30);
uniform vec3 sec_albedo : source_color = vec3(0.10, 0.08, 0.08);
uniform vec3 grime_col : source_color = vec3(0.032, 0.030, 0.036);
uniform float base_roughness : hint_range(0.03, 0.98) = 0.65;
uniform float base_metallic : hint_range(0.0, 0.98) = 0.08;
uniform float wetness : hint_range(0.0, 1.0) = 0.82;
uniform float rib_freq : hint_range(0.0, 40.0) = 0.0;
uniform int surf_mode = 2;

varying vec3 v_world;
varying vec3 v_nrm;

float h12(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 N = normalize(v_nrm);
	vec3 an = abs(N);
	vec3 pm = v_world * 0.547;
	float dist_m = length(v_world - CAMERA_POSITION_WORLD) * 0.547;
	float det = clamp(1.0 - dist_m / 44.0, 0.0, 1.0);
	float micro = clamp(1.0 - dist_m / 18.0, 0.0, 1.0);

	vec2 uv_p;
	vec3 t_u;
	vec3 t_v;
	if (an.y > max(an.x, an.z)) {
		uv_p = pm.xz;
		t_u = vec3(1.0, 0.0, 0.0);
		t_v = vec3(0.0, 0.0, 1.0);
	} else if (an.x > an.z) {
		uv_p = vec2(pm.z, pm.y);
		t_u = vec3(0.0, 0.0, 1.0);
		t_v = vec3(0.0, 1.0, 0.0);
	} else {
		uv_p = vec2(pm.x, pm.y);
		t_u = vec3(1.0, 0.0, 0.0);
		t_v = vec3(0.0, 1.0, 0.0);
	}

	vec3 n_surf = texture(noise_tex, uv_p * 0.14).rgb;
	vec3 n_streak = texture(noise_tex, vec2(uv_p.x * 0.22, pm.y * 0.035)).rgb;

	float is_wall = step(an.y, 0.55);
	float rain_s = smoothstep(0.46, 0.86, n_streak.g) * is_wall;
	float damp_base = exp(-max(pm.y, 0.0) * 0.42);

	vec3 alb = base_albedo;
	float rough = base_roughness;
	float met = base_metallic;
	float spec = 0.50;
	float ao = 1.0;
	vec2 b_uv = vec2(0.0);

	if (surf_mode == 2) {
		vec2 psz = vec2(2.4, 1.2);
		vec2 cell = uv_p / psz;
		vec2 cid = floor(cell);
		vec2 cf = fract(cell);
		vec2 cc = cf - 0.5;

		float sx = 1.0 - smoothstep(0.0, 0.025, min(cf.x, 1.0 - cf.x));
		float sy = 1.0 - smoothstep(0.0, 0.038, min(cf.y, 1.0 - cf.y));
		float seam = max(sx, sy) * det;

		vec2 h_vec = vec2(abs(cc.x) - 0.32, abs(cc.y) - 0.26) * psz;
		float hd = max(length(h_vec), 0.001);
		float hole = (1.0 - smoothstep(0.024, 0.052, hd)) * is_wall * det;

		float grain = n_surf.g * 0.65 + n_surf.b * 0.35;
		float panel_tone = 0.90 + 0.18 * h12(cid);
		float grime = clamp(rain_s * 0.48 + damp_base * 0.52 + seam * 0.35 + hole * 0.72, 0.0, 1.0);

		alb = mix(base_albedo * panel_tone * (0.86 + 0.24 * grain), grime_col, grime * 0.60) * (1.0 - hole * 0.52);
		float wet_f = clamp((rain_s * 0.65 + damp_base * 0.50) * wetness, 0.0, 1.0);
		rough = mix(clamp(base_roughness + (0.5 - grain) * 0.16, 0.58, 0.90), 0.34, wet_f);
		met = 0.04;
		spec = mix(0.34, 0.52, wet_f);
		ao = clamp(1.0 - seam * 0.42 - hole * 0.65, 0.25, 1.0);
		b_uv = sign(cc) * vec2(sx, sy) * 0.18 + (h_vec / hd) * sign(cc) * hole * 0.28 + vec2(n_surf.b - 0.5) * 0.08 * micro;
	} else if (surf_mode == 4) {
		vec2 brk = uv_p / vec2(0.32, 0.105);
		brk.x += mod(floor(brk.y), 2.0) * 0.5;
		vec2 bid = floor(brk);
		vec2 bf = fract(brk) - 0.5;
		vec2 abf = abs(bf);
		float mortar = smoothstep(0.40, 0.47, max(abf.x, abf.y * 1.06)) * micro;

		float brnd = h12(bid);
		float vit = step(0.70, brnd);
		float soot = clamp(rain_s * 0.45 + damp_base * 0.55, 0.0, 0.75);

		vec3 b_col = mix(base_albedo, sec_albedo, brnd * 0.65) * (0.84 + 0.30 * brnd);
		alb = mix(mix(b_col, grime_col * 2.0, mortar), grime_col, soot * 0.52);
		rough = mix(clamp(mix(0.72, 0.35, vit) - wetness * 0.14, 0.28, 0.82), 0.92, mortar);
		met = mix(0.10 + vit * 0.18, 0.02, mortar);
		spec = mix(0.54, 0.28, mortar);
		ao = 1.0 - mortar * 0.48;
		b_uv = sign(bf) * smoothstep(0.36, 0.46, abf) * 0.22 * micro;
	} else if (surf_mode == 5) {
		vec2 cell = uv_p / vec2(1.6, 1.15);
		vec2 cid = floor(cell);
		vec2 cf = fract(cell);
		vec2 cc = cf - 0.5;

		float seam = (1.0 - smoothstep(0.0, 0.028, min(min(cf.x, 1.0 - cf.x), min(cf.y, 1.0 - cf.y)))) * det;
		vec2 rg = vec2(fract(cf.x * 8.0) - 0.5, (min(cf.y, 1.0 - cf.y) - 0.065) * 11.5);
		float rd = max(length(rg), 0.001);
		float rivet = (1.0 - smoothstep(0.15, 0.30, rd)) * step(min(cf.y, 1.0 - cf.y), 0.12) * micro;

		float brush = texture(noise_tex, vec2(uv_p.x * 0.15, uv_p.y * 1.4)).b;
		float rust = smoothstep(0.60, 0.88, n_surf.r);

		alb = base_albedo * (0.92 + 0.15 * h12(cid)) * (0.88 + 0.22 * brush);
		alb = mix(alb, vec3(0.19, 0.075, 0.038), rust * 0.42) * (1.0 - seam * 0.48) * (1.0 + rivet * 0.18);
		met = mix(base_metallic, 0.24, rust * 0.72);
		rough = mix(base_roughness + (0.5 - brush) * 0.10, 0.78, rust * 0.62);
		rough = mix(rough, rough * 0.58, rain_s * wetness * 0.60);
		spec = 0.74;
		ao = clamp(1.0 - seam * 0.45, 0.35, 1.0);
		b_uv = sign(cc) * seam * 0.18 - (rg / rd) * rivet * 0.20;
	} else if (surf_mode == 6) {
		vec2 cf = fract(uv_p / vec2(1.9, 2.6)) - 0.5;
		vec2 acf = abs(cf);
		float seam = smoothstep(0.474, 0.498, max(acf.x, acf.y)) * det;
		float rib_s = (rib_freq > 0.5) ? sin(uv_p.x * rib_freq * 6.2831853) * det : 0.0;
		float rib_c = (rib_freq > 0.5) ? cos(uv_p.x * rib_freq * 6.2831853) * det : 0.0;
		float brush = n_surf.b;

		alb = mix(base_albedo * (0.90 + 0.18 * brush + rib_s * 0.08) * (1.0 - seam * 0.42), grime_col, rain_s * 0.26);
		met = base_metallic;
		rough = clamp(base_roughness + (0.5 - brush) * 0.09 - rain_s * wetness * 0.12, 0.12, 0.86);
		spec = 0.78;
		ao = 1.0 - seam * 0.38;
		b_uv = vec2(-rib_c * 0.16, 0.0) + sign(cf) * seam * 0.15;
	} else {
		float g_rain = smoothstep(0.66, 0.92, texture(noise_tex, vec2(uv_p.x * 0.45, pm.y * 0.04 + TIME * 0.03)).b) * wetness;
		alb = base_albedo * (0.92 + 0.12 * g_rain);
		rough = clamp(0.055 + g_rain * 0.12, 0.04, 0.24);
		met = base_metallic;
		spec = 0.92;
	}

	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.035, 0.98);
	METALLIC = clamp(met, 0.0, 0.96);
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.58;

	vec3 wn = normalize(N + t_u * b_uv.x + t_v * b_uv.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
