shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Streamlined Skyline & Upper-Facade PBR Shader (V4 Neo-Brutalist + V5 Curtain Wall)
// Zero fake wall/mullion self-emission; fast 3D Ray-Box Interior Mapping for instant LLVM JIT.

uniform vec3 glass_tint : source_color = vec3(0.04, 0.075, 0.13);
uniform vec3 frame_albedo : source_color = vec3(0.30, 0.34, 0.42);
uniform vec3 spandrel_albedo : source_color = vec3(0.12, 0.15, 0.21);
uniform vec3 room_warm : source_color = vec3(1.0, 0.74, 0.44);
uniform vec3 room_cool : source_color = vec3(0.36, 0.82, 1.0);
uniform vec3 accent_neon : source_color = vec3(0.20, 0.84, 1.0);
uniform float lit_probability : hint_range(0.0, 0.75) = 0.28;
uniform float interior_energy : hint_range(0.2, 5.0) = 1.45;
uniform float wetness : hint_range(0.0, 1.0) = 0.78;
uniform int arch_mode = 0;

varying vec3 v_world;
varying vec3 v_nrm;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 N = normalize(v_nrm);
	vec3 pm = v_world * 0.547;
	float dist_m = length(v_world - CAMERA_POSITION_WORLD) * 0.547;
	float lod_far = smoothstep(140.0, 420.0, dist_m);

	vec3 cr = cross(vec3(0.0, 1.0, 0.0), N);
	vec3 T = (length(cr) < 0.05) ? vec3(1.0, 0.0, 0.0) : normalize(cr);
	vec3 B = normalize(cross(N, T));
	vec2 arch_uv = vec2(dot(pm, T), pm.y);
	float b_seed = h12(floor(pm.xz / 22.0) + vec2(13.7, 29.3));

	vec3 alb = frame_albedo;
	float rough = 0.38;
	float met = 0.65;
	float spec = 0.68;
	vec3 emis = vec3(0.0);

	if (abs(N.y) >= 0.48) {
		alb = frame_albedo * 0.48;
		rough = 0.42;
		met = 0.30;
	} else if (arch_mode == 0) {
		vec2 cell = arch_uv / vec2(2.6, 3.6);
		vec2 cid = floor(cell);
		vec2 cf = fract(cell);

		float mull_x = smoothstep(0.04, 0.08, cf.x) * (1.0 - smoothstep(0.92, 0.96, cf.x));
		float spandrel_y = smoothstep(0.19, 0.23, cf.y) * (1.0 - smoothstep(0.93, 0.97, cf.y));
		float glass_mask = mix(mull_x * spandrel_y, 0.72, lod_far);

		float pvar = 0.92 + 0.16 * h12(cid * 1.7 + b_seed);
		alb = mix(frame_albedo * 0.85, mix(spandrel_albedo * pvar, glass_tint * pvar, spandrel_y), mull_x);
		rough = mix(0.32, mix(0.26, 0.06, spandrel_y), mull_x);
		met = mix(0.84, mix(0.62, 0.82, spandrel_y), mull_x);
		spec = mix(0.55, 0.92, glass_mask);

		float suite_id = floor(cid.x / 4.0);
		float suite_rnd = h12(vec2(suite_id, cid.y) + b_seed * 53.0);
		float bay_rnd = h12(cid + b_seed * 19.0);
		if (suite_rnd < lit_probability && bay_rnd > 0.15 && pm.y > 4.5 && glass_mask > 0.02) {
			vec2 wuv = clamp(vec2((cf.x - 0.05) / 0.90, (cf.y - 0.20) / 0.75), vec2(0.0), vec2(1.0));
			vec3 V_in = normalize(v_world - CAMERA_POSITION_WORLD);
			vec3 rd = vec3(dot(V_in, T), dot(V_in, B), max(dot(V_in, -N), 0.14));
			float tx = ((rd.x >= 0.0) ? (1.0 - wuv.x) : -wuv.x) / (abs(rd.x) > 1e-4 ? rd.x : 1e-4);
			float ty = ((rd.y >= 0.0) ? (1.0 - wuv.y) : -wuv.y) / (abs(rd.y) > 1e-4 ? rd.y : 1e-4);
			float tz = 1.10 / rd.z;
			float t_hit = min(min(max(tx, 0.0), max(ty, 0.0)), tz);
			vec3 rpos = vec3(wuv, 0.0) + rd * t_hit;

			float temp_sel = h12(vec2(suite_id * 2.3, cid.y * 0.9) + b_seed * 7.0);
			vec3 lcol = mix(room_warm, room_cool, smoothstep(0.42, 0.82, temp_sel));
			if (temp_sel > 0.92) {
				lcol = mix(lcol, accent_neon, 0.65);
			}
			float lum = 0.34 + 0.72 * smoothstep(0.10, 0.95, rpos.y);
			lum *= (1.0 - 0.45 * step(rpos.y, 0.30) * step(0.20, rpos.x) * step(rpos.x, 0.80));
			float bright = (0.60 + 0.60 * h12(cid * 2.9 + 1.7)) * interior_energy;
			emis = lcol * mix(lum * bright, 0.68 * bright, lod_far) * glass_mask * spandrel_y;
		}
	} else {
		vec2 cell = arch_uv / vec2(3.2, 3.5);
		vec2 cid = floor(cell);
		vec2 cf = fract(cell);
		float flute = 0.5 + 0.5 * cos(cf.x * 18.849556) * (1.0 - lod_far);
		float ashlar = smoothstep(0.0, 0.045, min(cf.y, 1.0 - cf.y));
		float win_m = smoothstep(0.24, 0.28, cf.x) * (1.0 - smoothstep(0.72, 0.76, cf.x))
			* smoothstep(0.22, 0.26, cf.y) * (1.0 - smoothstep(0.82, 0.86, cf.y));

		vec3 stone = frame_albedo * (0.84 + 0.20 * flute) * (0.88 + 0.12 * ashlar);
		alb = mix(stone, glass_tint * 0.75, win_m);
		rough = mix(0.60 - wetness * 0.12, 0.07, win_m);
		met = mix(0.16, 0.76, win_m);
		spec = mix(0.45, 0.88, win_m);

		float srnd = h12(vec2(floor(cid.x * 0.5), cid.y) + b_seed * 31.0);
		if (srnd < lit_probability * 0.92 && win_m > 0.05 && pm.y > 4.2) {
			vec2 wuv = vec2((cf.x - 0.26) / 0.48, (cf.y - 0.24) / 0.60);
			float grad = (0.35 + 0.85 * smoothstep(0.12, 0.95, wuv.y))
				* (1.0 - 0.52 * step(wuv.y, 0.34) * step(0.22, wuv.x) * step(wuv.x, 0.78));
			vec3 lcol = mix(room_warm, room_cool, step(0.68, h12(cid + b_seed)));
			emis = lcol * grad * win_m * interior_energy * 0.92;
		}
	}

	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.04, 0.98);
	METALLIC = clamp(met, 0.0, 0.96);
	SPECULAR = spec;
	EMISSION = emis;
}
