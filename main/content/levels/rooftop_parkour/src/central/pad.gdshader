shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 60 x 60 m rooftop landing deck.  Model space is metres, XZ centred on 0.
// Painted composite panels, landing circle, corporate V, hazard chevrons,
// perimeter chase lights and wet rain sheen.

uniform vec3 u_deck : source_color = vec3(0.066, 0.069, 0.075);
uniform vec3 u_paint : source_color = vec3(0.62, 0.66, 0.70);
uniform vec3 u_warn : source_color = vec3(1.0, 0.52, 0.08);
uniform vec3 u_cyan : source_color = vec3(0.18, 0.92, 1.0);
uniform vec3 u_magenta : source_color = vec3(1.0, 0.18, 0.62);
uniform sampler2D u_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_seed = 0.0;

varying vec3 v_local;
varying vec3 v_nrm;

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

float line_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	vec2 p = v_local.xz;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float grain = vnoise(p * 7.0 + u_seed);
	float blotch = vnoise(p * 0.55 + u_seed * 3.0);

	// composite panel grid + subtle plate seams
	vec2 cell = floor(p / 4.0);
	vec2 f = abs(fract(p / 4.0) - 0.5);
	float seam = 1.0 - smoothstep(0.0, 0.014, min(f.x, f.y));
	float tone = 0.85 + 0.30 * hash12(cell + u_seed);

	vec3 col = u_deck * tone * (0.70 + 0.55 * grain * blotch);
	col = mix(col, u_deck * 0.45, seam * 0.7);

	// ---- landing circle ---------------------------------------------------
	float ring = smoothstep(0.55, 0.25, abs(r - 11.6));
	float ring2 = smoothstep(0.28, 0.10, abs(r - 9.4));
	float inner = 1.0 - smoothstep(9.2, 9.7, r);
	col = mix(col, u_deck * 1.35 + u_paint * 0.05, inner * 0.55);

	// corporate V + centre cross
	float vd = min(line_dist(p, vec2(-6.4, 5.4), vec2(0.0, -5.8)),
		line_dist(p, vec2(6.4, 5.4), vec2(0.0, -5.8)));
	float vmark = 1.0 - smoothstep(0.55, 0.95, vd);
	float cross = (1.0 - smoothstep(0.16, 0.34, min(abs(p.x), abs(p.y))))
		* (1.0 - smoothstep(3.0, 3.3, r));

	// hazard chevrons on the south approach (z < -23)
	float band = smoothstep(-23.4, -22.8, p.y) * (1.0 - smoothstep(-29.4, -28.8, p.y));
	float stripes = step(0.5, fract((p.x + p.y) * 0.34 + u_seed));
	float hazard = band * (1.0 - smoothstep(0.10, 0.16, abs(fract((p.x + p.y) * 0.34) - 0.5))) * stripes;

	// painted walkway arcs
	float walk = smoothstep(0.10, 0.03, abs(r - 16.8)) * step(p.y, 2.0);

	// ---- perimeter chase lights ------------------------------------------
	float per = max(abs(p.x), abs(p.y));
	float edge_t = atan(p.y / max(per, 0.001), p.x / max(per, 0.001)) / 6.28318 + 0.5;
	float dots = 1.0 - smoothstep(0.10, 0.28, abs(fract(edge_t * 72.0) - 0.5) * 6.28 * per / 72.0);
	float edge_band = smoothstep(28.2, 28.6, per) * (1.0 - smoothstep(29.2, 29.6, per));
	float chase = pow(0.5 + 0.5 * sin(edge_t * 6.28318 * 8.0 - TIME * 3.2), 10.0);
	float dot_glow = edge_band * dots * (0.35 + 2.4 * chase);
	// opening on the south edge (car approach)
	float gap = 1.0 - step(-28.4, p.y) * (1.0 - smoothstep(7.5, 8.6, abs(p.x)));
	dot_glow *= gap;

	// rain ripples: concentric rings + wet specular
	vec2 rp = vec2(p.x * 1.7, p.y * 1.7);
	float wet = 0.55 + 0.45 * blotch;

	// soft light pools under the six landing pods + a cool ambient wash so the
	// deck never reads as a black hole at night
	float pools = 0.0;
	for (int i = 0; i < 6; i++) {
		float a = 6.28318 * float(i) / 6.0 + 0.5236;
		vec2 pp = vec2(cos(a), sin(a)) * 15.5;
		pools += exp(-length(p - pp) / 5.5);
	}
	float halo = exp(-abs(r - 11.6) / 2.2);

	ALBEDO = col;
	METALLIC = 0.08 + 0.12 * (ring + vmark + hazard);
	ROUGHNESS = clamp(0.55 + 0.15 * grain - 0.06 * ring, 0.28, 0.82);
	EMISSION = u_cyan * ring * 1.35
		+ u_cyan * ring2 * 0.35
		+ u_warn * vmark * 1.0
		+ u_paint * cross * 0.12
		+ u_warn * hazard * 1.1
		+ u_cyan * walk * 0.22
		+ u_cyan * dot_glow * 2.0
		+ u_cyan * pools * 0.028
		+ u_cyan * halo * 0.08
		+ vec3(0.045, 0.050, 0.058) * 0.18;
	AO = mix(0.78, 1.0, 1.0 - seam);
	AO_LIGHT_AFFECT = 0.2;

	NORMAL_MAP = texture(u_normal, UV * 26.0 + vec2(u_seed * 0.3)).rgb;
	NORMAL_MAP_DEPTH = 0.16;
}
