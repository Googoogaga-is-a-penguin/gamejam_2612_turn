extends RefCounted
## Preview material set for the upper archetypes.
##
## The shipping level uses city_materials.gd (one merged chunk material whose
## family comes from UV2.x).  This helper is only for the standalone upper-city
## preview scene: one ShaderMaterial per fixed key so the local shader can be
## checked without city-core running.

const SHADER_PATH := "res://rooftop_parkour/src/city/upper/gfx/upper_surface.gdshader"

const KINDS := {
	"facade_a": 0,
	"facade_b": 1,
	"facade_glass": 2,
	"concrete": 3,
	"metal": 4,
	"roof": 5,
	"neon": 6,
	"billboard_frame": 7,
	"ground_wet": 8,
}


static func build() -> Dictionary:
	var sh: Shader = load(SHADER_PATH)
	var out := {}
	for key in KINDS.keys():
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("kind", int(KINDS[key]))
		m.set_shader_parameter("night", 1.0)
		m.set_shader_parameter("wetness", 0.82)
		m.set_shader_parameter("glow_scale", 1.0)
		m.set_shader_parameter("sky_tint", Color(0.048, 0.066, 0.105))
		m.set_shader_parameter("horizon_tint", Color(0.12, 0.105, 0.16))
		match key:
			"facade_glass":
				m.set_shader_parameter("lit_ratio", 0.34)
			"facade_a":
				m.set_shader_parameter("lit_ratio", 0.28)
			"facade_b":
				m.set_shader_parameter("lit_ratio", 0.25)
			"neon":
				m.set_shader_parameter("glow_scale", 1.15)
		out[key] = m
	return out
