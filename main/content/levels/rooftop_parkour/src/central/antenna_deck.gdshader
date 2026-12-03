shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float deck_half = 52.0;
varying vec2 metres;

void vertex() {
	metres = VERTEX.xz;
}

float stripe(float distance, float width) {
	float aa = max(fwidth(distance), 0.015);
	return 1.0 - smoothstep(width - aa, width + aa, distance);
}

float hash_tile(vec2 tile) {
	return fract(sin(dot(tile, vec2(36.37, 81.15))) * 13377.53);
}

float segment_distance(vec2 p, vec2 a, vec2 b) {
	vec2 edge = b - a;
	return length(p - a - edge * clamp(dot(p - a, edge) / dot(edge, edge), 0.0, 1.0));
}

void fragment() {
	vec2 p = metres;
	float radius = length(p);
	vec2 panel = p / vec2(4.8, 3.8);
	vec2 seam_dist = abs(fract(panel + 0.5) - 0.5) * vec2(4.8, 3.8);
	float seam = stripe(min(seam_dist.x, seam_dist.y), 0.035);
	float tone = hash_tile(floor(panel + 0.5));
	float grain = hash_tile(floor(p * 33.0));
	vec3 metal = vec3(0.095, 0.116, 0.138) * (0.83 + tone * 0.18 + grain * 0.07);
	metal *= 1.0 - seam * 0.43;
	metal += vec3(0.025, 0.033, 0.036) * (1.0 - smoothstep(11.6, 12.15, radius));
	float landing_ring = stripe(abs(radius - 11.6), 0.32);
	float inner_ring = stripe(abs(radius - 9.4), 0.12);
	float crest = stripe(min(segment_distance(p, vec2(-6.40, 5.40), vec2(0, -5.80)),
		segment_distance(p, vec2(6.40, 5.40), vec2(0, -5.80))), 0.61);
	float guide = stripe(abs(abs(p.x) - 1.5), 0.06) * smoothstep(7.1, 7.4, p.y) * (1.0 - smoothstep(18.8, 19.1, p.y));
	float edge = stripe(abs(max(abs(p.x), abs(p.y)) - (deck_half - 1.2)), 0.085);
	float ticks = stripe(abs(max(abs(p.x), abs(p.y)) - (deck_half - 2.45)), 0.055);
	ticks *= step(0.70, fract((p.x + p.y) / 3.4));
	vec2 combat = p - vec2(0, 27.0);
	float arc = stripe(abs(length(combat) - 14.4), 0.07) * (0.20 + 0.80 * step(0.75, fract(atan(combat.y, combat.x) * 5.1)));
	vec3 cyan = vec3(0.045, 0.64, 0.90);
	vec3 amber = vec3(0.94, 0.48, 0.15);
	ALBEDO = mix(metal, amber * 0.52, crest * 0.82);
	METALLIC = 0.42;
	ROUGHNESS = 0.51 + tone * 0.12;
	EMISSION = cyan * (landing_ring * 1.44 + inner_ring * 0.41 + guide * 0.81 + edge * 0.59 + arc * 0.24)
		+ amber * (crest * 0.51 + ticks * 0.43) + vec3(0.013, 0.016, 0.021);
}
