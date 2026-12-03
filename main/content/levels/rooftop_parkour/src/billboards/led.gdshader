shader_type spatial;
render_mode unshaded, cull_back;

// ============================================================================
//  led.gdshader — thin emissive strips / warning beacons on the billboard frame
//  Kept deliberately cheap: no texture fetch, just a dirty phosphor gradient.
// ============================================================================

uniform vec3 tint : source_color = vec3(1.0, 0.62, 0.28);
uniform float energy = 3.2;
uniform float seed = 0.0;
uniform float flicker = 0.06;

varying flat vec3 vseed;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	vseed = COLOR.rgb;
}

void fragment() {
	float s = seed + vseed.r * 7.0;
	// dim / hot spots along the strip
	float n = 0.82 + 0.18 * sin(UV.x * 22.0 + s * 5.0) * sin(UV.y * 3.0 + s);
	float dirty = 0.88 + 0.12 * h11(floor(UV.x * 40.0) + s);
	float tk = floor(TIME * 9.0 + s * 30.0);
	float stutter = 1.0 - step(1.0 - flicker, h11(tk)) * 0.35;
	vec3 col = mix(tint, vec3(1.0), 0.28) * energy * n * dirty * stutter;
	ALBEDO = vec3(0.0);
	EMISSION = col;
	ROUGHNESS = 0.4;
}
