// One texel per city chunk, in the grid defined by city_lots.gd.
uniform bool use_stream_mask = false;
uniform sampler2D stream_mask : filter_nearest, repeat_disable;

bool streamed_city_covers(vec3 world_pos) {
	if (!use_stream_mask) {
		return false;
	}
	vec2 grid = (world_pos.xz * 0.547 - vec2(-2000.0, 0.0)) / 250.0;
	ivec2 extent = textureSize(stream_mask, 0);
	if (any(lessThan(grid, vec2(0.0))) || any(greaterThanEqual(grid, vec2(extent)))) {
		return false;
	}
	return texelFetch(stream_mask, ivec2(grid), 0).r > 0.5;
}
