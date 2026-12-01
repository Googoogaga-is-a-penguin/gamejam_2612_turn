// ============================================================================
//  truck_emissive.gdshader — lamp lenses, marker lights, status rings.
//  Unshaded with a procedural lens pattern so it never reads as flat colour.
// ============================================================================
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.55, 0.18);
uniform float energy : hint_range(0.0, 12.0) = 3.0;
uniform float blink_rate = 0.0;
uniform float blink_depth : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;
uniform float lens_rings : hint_range(0.0, 40.0) = 9.0;
uniform float seed = 0.0;

varying vec3 vcol;

void vertex() {
	vcol = COLOR.rgb;
}

void fragment() {
	vec2 uv = UV;
	float part = seed + vcol.x * 11.0;
	// Fresnel-ish hot centre: UV is metric, so build a soft radial mask.
	float ring = 0.88 + 0.12 * sin(uv.x * lens_rings * 6.2831 + part);
	float grid = smoothstep(0.86, 1.0, abs(sin(uv.x * 23.0)) * abs(sin(uv.y * 23.0)));
	float flick = 1.0;
	if (blink_rate > 0.001) {
		float b = 0.5 + 0.5 * sin(TIME * blink_rate + phase + part);
		flick = mix(1.0, smoothstep(0.15, 0.55, b), blink_depth);
	}
	// Slight high-frequency filament noise keeps the lens alive.
	float filament = 0.94 + 0.06 * sin(TIME * 7.0 + uv.x * 61.0 + uv.y * 47.0 + part);
	ALBEDO = tint * energy * ring * flick * filament * (1.0 + grid * 0.25);
	ALPHA = 1.0;
}
