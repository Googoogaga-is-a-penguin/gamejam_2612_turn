shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D media : source_color, filter_linear_mipmap;
uniform float power = 1.0;

void fragment() {
	vec3 image = texture(media, UV).rgb;
	float scan = 0.94 + 0.06 * sin(TIME * 0.6 + UV.y * 11.0);
	float border = smoothstep(0.0, 0.023, min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y)));
	ALBEDO = image * (0.36 + power * 0.32) * scan * border;
	EMISSION = image * power * 0.40 * scan * border;
	ROUGHNESS = 0.66;
}
