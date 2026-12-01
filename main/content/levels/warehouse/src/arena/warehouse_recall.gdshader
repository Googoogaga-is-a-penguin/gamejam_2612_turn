shader_type canvas_item;
render_mode unshaded;
uniform sampler2D frame : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 edge = uv - vec2(0.5);
	float falloff = smoothstep(0.17, 0.65, length(edge));
	vec2 split = edge * falloff * 0.006 * strength;
	vec3 scene = texture(frame, uv).rgb;
	vec3 memory = vec3(texture(frame, uv + split).r, scene.g, texture(frame, uv - split).b);
	float gray = dot(memory, vec3(0.2126, 0.7152, 0.0722));
	memory = mix(memory, vec3(gray), 0.33) * vec3(0.88, 0.98, 1.13);
	memory *= 1.0 - 0.29 * falloff;
	memory += vec3(0.009, 0.017, 0.035) * (1.0 - falloff);
	COLOR = vec4(mix(scene, memory, strength), 1.0);
}
