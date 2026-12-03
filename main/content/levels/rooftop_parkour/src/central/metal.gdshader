shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Painted / brushed structural steel: fins, trusses, railings, mechanical bands.
// Vertex COLOR.rgb = tint, COLOR.a = mode (0 brushed, 0.5 dark paint, 1 louver).

uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_normal_scale = 4.0;
uniform float u_normal_depth : hint_range(0.0, 2.0) = 0.55;
uniform vec3 u_base : source_color = vec3(0.075, 0.082, 0.094);
uniform vec3 u_rust : source_color = vec3(0.19, 0.085, 0.045);
uniform vec3 u_louver_glow : source_color = vec3(1.0, 0.55, 0.22);
uniform float u_seed = 0.0;

varying vec3 v_local;
varying vec3 v_nrm;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 _fwv = fwidth(p);
	float _fade = 1.0 - smoothstep(0.40, 1.40, max(_fwv.x, _fwv.y));
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(0.5, mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y), _fade);
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	float up = clamp(nrm.y, 0.0, 1.0);
	float mode = v_col.a;
	float louver = smoothstep(0.72, 0.92, mode);

	// brushed grain runs along the dominant vertical axis
	vec2 q = vec2((v_local.x + v_local.z) * 0.55, v_local.y * 0.045);
	float grain = vnoise(q * 55.0 + u_seed);
	float blotch = vnoise(v_local.xz * 0.09 + v_local.y * 0.013 + u_seed * 3.0);

	// rust / grime streaks pulled down by rain
	float streak = vnoise(vec2((v_local.x + v_local.z) * 0.33, v_local.y * 0.018 + u_seed));
	float rust = smoothstep(0.58, 0.95, blotch) * smoothstep(0.62, 1.0, streak);
	rust *= 0.55 + 0.45 * smoothstep(120.0, 0.0, v_local.y);

	vec3 base = u_base * v_col.rgb * (0.78 + 0.38 * grain);
	base = mix(base, u_rust * (0.8 + 0.4 * grain), rust * 0.55);

	// dark painted mechanical bands
	base = mix(base, base * 0.55 + vec3(0.012, 0.014, 0.016), smoothstep(0.30, 0.55, mode) * (1.0 - louver));

	// louver slats: horizontal bright gaps with warm service light behind
	float slat = fract(v_local.y * 1.65 + u_seed * 3.0);
	float gap = smoothstep(0.72, 0.82, slat) * (1.0 - smoothstep(0.94, 1.0, slat));
	float slat_face = smoothstep(0.2, 0.7, slat);
	base = mix(base * 0.30, base * 1.10, mix(slat_face, gap * 0.2, louver));
	float service = gap * louver * (0.45 + 0.55 * hash12(vec2(floor(v_local.y * 1.65), 3.0)));

	// bolts on panel seams
	vec2 seam = abs(fract(v_local.xz * 0.5 + v_local.y * 0.01) - 0.5);
	float bolt = (1.0 - smoothstep(0.02, 0.045, min(seam.x, seam.y))) * (1.0 - louver);
	base += vec3(0.05) * bolt;

	float wet = mix(0.55, 0.92, up) * (0.65 + 0.35 * blotch);
	ALBEDO = base;
	METALLIC = mix(0.82, 0.55, rust) * (1.0 - 0.25 * louver);
	ROUGHNESS = clamp(mix(0.30, 0.14, up) + grain * 0.16 + rust * 0.30, 0.06, 0.85);
	EMISSION = u_louver_glow * service * 0.55;
	AO = mix(0.78, 1.0, up);
	AO_LIGHT_AFFECT = 0.25;
	SPECULAR = mix(0.5, 0.3, rust);

	NORMAL_MAP = texture(u_normal, UV * u_normal_scale + vec2(u_seed * 0.07)).rgb;
	NORMAL_MAP_DEPTH = u_normal_depth * (1.0 - 0.4 * louver);
}
