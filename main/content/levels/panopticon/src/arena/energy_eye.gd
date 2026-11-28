extends Node3D
## The visible core, the shutter response and the self-destruct setup share one state.

const CORE_SHADER := preload("res://panopticon/gfx/energy_eye.gdshader")
const CORONA_SHADER := preload("res://panopticon/gfx/eye_corona.gdshader")
const RADIUS := 6.40
const AXIS := Vector3(-0.18, 0.035, 0.983)

var response: float = 0.0
var instability: float = 0.0
var _core: ShaderMaterial
var _corona: ShaderMaterial
var _light: OmniLight3D


func _ready() -> void:
	_core = ShaderMaterial.new()
	_core.shader = CORE_SHADER
	_core.set_shader_parameter("iris_axis", AXIS)
	var sphere := SphereMesh.new()
	sphere.radius = RADIUS
	sphere.height = RADIUS * 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	_mesh("PlasmaSurface", sphere, _core)
	_corona = ShaderMaterial.new()
	_corona.shader = CORONA_SHADER
	_corona.render_priority = -2
	var halo := QuadMesh.new()
	halo.size = Vector2.ONE * RADIUS * 3.10
	_mesh("LocalizedCorona", halo, _corona)
	_light = OmniLight3D.new()
	_light.light_color = Color("ffa759")
	_light.omni_range = 29.0
	_light.omni_attenuation = 1.7
	add_child(_light)
	_apply()


func observation_surface() -> Vector3:
	return global_position + AXIS.normalized() * (RADIUS + 0.04)


func set_observation(value: float) -> void:
	response = clampf(value, 0.0, 1.0)
	_apply()


func set_instability(value: float) -> void:
	instability = clampf(value, 0.0, 1.0)
	_apply()


func _apply() -> void:
	_core.set_shader_parameter("exposure_response", response)
	_core.set_shader_parameter("instability", instability)
	_corona.set_shader_parameter("instability", instability)
	_light.light_energy = 3.45 + 0.55 * response + 2.15 * instability
	_light.light_color = Color("ffa759").lerp(Color("ff633b"), instability * 0.65)


func _mesh(mesh_name: String, mesh: Mesh, material: Material) -> void:
	var part := MeshInstance3D.new()
	part.name = mesh_name
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
