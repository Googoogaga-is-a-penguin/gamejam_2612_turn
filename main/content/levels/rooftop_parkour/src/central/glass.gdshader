shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque "fake" glass for the lift shaft, sky lobbies and entrance.
// Interior floors / lift cars are painted procedurally; the surface reflects the
// night sky via fresnel + environment so no SSR is required.

uniform vec3 u_glass : source_color = vec3(0.020, 0.042, 0.058);
uniform vec3 u_mullion : source_color = vec3(0.045, 0.050, 0.058);
uniform vec3 u_interior : source_color = vec3(0.20, 0.30, 0.38);
uniform vec3 u_warm : source_color = vec3(1.0, 0.62, 0.30);
uniform vec3 u_cool : source_color = vec3(0.35, 0.82, 1.0);
uniform vec3 u_sky : source_color = vec3(0.06, 0.10, 0.16);
uniform float u_floor = 4.0;
uniform float u_bay = 3.4;
uniform float u_seed = 0.0;
uniform float u_emissive : hint_range(0.0, 4.0) = 1.0;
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
	bool side_x = abs(nrm.x) > abs(nrm.z);
	float u = side_x ? v_local.z : v_local.x;
	float y = v_local.y;

	vec2 cell = vec2(u / u_bay, y / u_floor);
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	vec2 aa = fwidth(f) * 0.8 + 0.001;

	float mx = smoothstep(0.03 - aa.x, 0.03 + aa.x, f.x) * (1.0 - smoothstep(0.97 - aa.x, 0.97 + aa.x, f.x));
	float my = smoothstep(0.05 - aa.y, 0.05 + aa.y, f.y) * (1.0 - smoothstep(0.95 - aa.y, 0.95 + aa.y, f.y));
	float pane = mx * my;
	float mull = 1.0 - pane;

	float h = hash12(id + vec2(u_seed * 9.1, 2.3));
	float lit = step(0.52, h);
	float px = max(fwidth(cell.x), fwidth(cell.y));
	float lod = smoothstep(0.15, 0.9, px);

	// interior: floor slab, ceiling light, lift car silhouette
	float slab = smoothstep(0.18, 0.12, f.y);
	float ceil = smoothstep(0.88, 0.95, f.y);
	float cab = step(0.30, h) * (1.0 - smoothstep(0.05, 0.15, abs(fract(f.x * 2.0 + h) - 0.5)));
	vec3 inner = u_interior * (0.18 + 0.9 * lit) * (0.5 + 0.5 * slab);
	inner += u_warm * ceil * 0.8 * lit;
	inner += u_cool * cab * 0.35 * lit;

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	vec3 refl = u_sky * (0.5 + 1.6 * fres);
	float scan = 1.0 - smoothstep(0.03, 0.0, abs(fract(f.y * 6.0) - 0.5)) * 0.15;

	vec3 glass_col = u_glass * (0.7 + 0.5 * h);
	ALBEDO = mix(glass_col, u_mullion * v_col.rgb, mull * 0.82) + refl * (1.0 - mull * 0.5);
	METALLIC = mix(0.90, 0.45, mull);
	ROUGHNESS = mix(0.05, 0.38, mull);
	EMISSION = mix(inner, u_interior * 0.16 * u_emissive, lod) * pane * scan * u_emissive;
	AO = mix(0.7, 1.0, pane);
	AO_LIGHT_AFFECT = 0.3;

	NORMAL_MAP = texture(u_normal, UV * 5.0).rgb;
	NORMAL_MAP_DEPTH = 0.25;
}
