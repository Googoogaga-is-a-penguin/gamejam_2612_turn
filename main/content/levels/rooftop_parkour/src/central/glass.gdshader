shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// V5 Sky-Garden Atrium & Sightseeing Lift Core Sapphire Glass Shader
// Champagne-titanium mullions have EMISSION = 0; recessed atrium panes reveal warm gold
// & bioluminescent sky-garden terraces behind reflective low-roughness sapphire glass.

uniform vec3 u_glass : source_color = vec3(0.024, 0.052, 0.115);
uniform vec3 u_mullion : source_color = vec3(0.36, 0.35, 0.32);
uniform vec3 u_interior : source_color = vec3(0.22, 0.38, 0.48);
uniform vec3 u_warm : source_color = vec3(1.00, 0.78, 0.46);
uniform vec3 u_cool : source_color = vec3(0.20, 0.88, 1.00);
uniform vec3 u_garden : source_color = vec3(0.18, 0.76, 0.56);
uniform vec3 u_sky : source_color = vec3(0.06, 0.11, 0.22);
uniform float u_floor = 3.8;
uniform float u_bay = 3.2;
uniform float u_seed = 0.0;
uniform float u_emissive : hint_range(0.0, 4.0) = 1.15;
uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_local;
varying vec3 v_nrm;
varying vec4 v_col;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
	v_col = COLOR;
}

void fragment() {
	vec3 nrm = normalize(v_nrm);
	bool cap = abs(nrm.y) > 0.58;
	bool side_x = abs(nrm.x) > abs(nrm.z);
	float u = side_x ? v_local.z : v_local.x;
	float y = v_local.y;

	vec2 cell = vec2(u / u_bay, y / u_floor);
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	vec2 aa = fwidth(f) * 0.85 + 0.0012;

	float mx = smoothstep(0.04 - aa.x, 0.04 + aa.x, f.x) * (1.0 - smoothstep(0.96 - aa.x, 0.96 + aa.x, f.x));
	float my = smoothstep(0.06 - aa.y, 0.06 + aa.y, f.y) * (1.0 - smoothstep(0.94 - aa.y, 0.94 + aa.y, f.y));
	float pane = cap ? 0.0 : (mx * my);
	float mull = 1.0 - pane;

	float h = hash12(id + vec2(u_seed * 9.1, 2.3));
	float lit = step(0.26, h);
	float px = max(fwidth(cell.x), fwidth(cell.y));
	float lod = smoothstep(0.16, 0.92, px);

	// Multi-tier Sky-Garden Atrium interior: illuminated coffered ceiling, terraced greenery & columns
	float ceil_glow = smoothstep(0.80, 0.95, f.y);
	float terrace = smoothstep(0.28, 0.10, f.y);
	float foliage = smoothstep(0.36, 0.14, f.y + 0.08 * sin(u * 1.9 + h * 6.0));
	float col_sil = 1.0 - 0.55 * smoothstep(0.08, 0.0, abs(fract(f.x * 0.5 + 0.25) - 0.5));

	vec3 inner = u_interior * (0.28 + 0.82 * lit) * col_sil;
	inner += u_warm * ceil_glow * 1.05 * lit;
	inner += u_garden * foliage * 0.62 * lit;
	inner += u_cool * terrace * 0.38 * lit;

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	vec3 refl = u_sky * (0.35 + 1.45 * fres);

	vec3 glass_col = u_glass * (0.80 + 0.40 * h) + refl;
	vec3 mull_col = u_mullion * v_col.rgb;

	ALBEDO = mix(glass_col, mull_col, mull);
	METALLIC = mix(0.92, 0.86, mull);
	ROUGHNESS = mix(0.04, 0.28, mull);
	SPECULAR = mix(0.92, 0.68, mull);
	// Strictly zero emission on mullions & caps!
	vec3 avg_inner = (u_interior * 0.42 + u_warm * 0.34 + u_cool * 0.18);
	EMISSION = mix(inner, avg_inner, lod) * pane * u_emissive * v_col.a;
	AO = mix(0.75, 1.0, pane);
	AO_LIGHT_AFFECT = 0.40;

	NORMAL_MAP = texture(u_normal, UV * 4.5).rgb;
	NORMAL_MAP_DEPTH = mix(0.12, 0.35, mull);
}
