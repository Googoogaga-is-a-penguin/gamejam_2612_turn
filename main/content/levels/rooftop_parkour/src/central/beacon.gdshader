shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back, shadows_disabled;

// Aviation obstruction beacon / blinking marker.  COLOR.rgb = tint,
// COLOR.a = phase offset.

varying vec4 v_col;
varying vec3 v_local;

void vertex() {
	v_col = COLOR;
	v_local = VERTEX;
}

void fragment() {
	float phase = v_col.a * 6.28318;
	float p = pow(0.5 + 0.5 * sin(TIME * 2.4 + phase), 7.0);
	float core = 0.15 + 3.2 * p;
	ALBEDO = v_col.rgb * core;
}
