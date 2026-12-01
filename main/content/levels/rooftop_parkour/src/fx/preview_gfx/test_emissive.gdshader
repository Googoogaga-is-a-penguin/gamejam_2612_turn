// Preview-only emissive material (neon signs, car lights, street lamps).
shader_type spatial;
render_mode unshaded;

uniform float gain = 1.0;
uniform float flicker = 0.0;
varying vec3 vcol;

void vertex() {
	vcol = COLOR.rgb;
}

void fragment() {
	float f = 1.0 - flicker * 0.5 * (0.5 + 0.5 * sin(TIME * 7.0 + vcol.r * 23.0));
	ALBEDO = vcol * 0.6;
	EMISSION = vcol * gain * f;
}
