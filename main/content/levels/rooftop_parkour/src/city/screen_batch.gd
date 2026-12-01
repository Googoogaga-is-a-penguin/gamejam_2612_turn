extends RefCounted
## Batched luminous mega-LED screen builder for Uptown skyscrapers, landmarks,
## and corporate hero logos.  Groups all quads by texture key into 1 surface per
## texture using mega_screen.gdshader (HDR glow + anti-aliased scanlines + rain).

const U := 1.0 / 0.547
const SCREEN_SHADER := preload("res://rooftop_parkour/src/city/gfx/mega_screen.gdshader")

const TEX_PATHS := {
	"portrait_01": "res://rooftop_parkour/assets/screens/screen_portrait_01.png",
	"portrait_02": "res://rooftop_parkour/assets/screens/screen_portrait_02.png",
	"portrait_03": "res://rooftop_parkour/assets/screens/screen_portrait_03.png",
	"wanted_01": "res://rooftop_parkour/assets/screens/screen_wanted_01.png",
	"ad_wide_01": "res://rooftop_parkour/assets/screens/screen_ad_wide_01.png",
	"ad_wide_02": "res://rooftop_parkour/assets/screens/screen_ad_wide_02.png",
	"corp_riverfront": "res://rooftop_parkour/assets/screens/screen_corp_riverfront.png",
	"corp_datacenter": "res://rooftop_parkour/assets/screens/screen_corp_datacenter.png",
}

const PORTRAIT_KEYS := ["portrait_01", "portrait_02", "portrait_03", "wanted_01"]
const WIDE_KEYS := ["ad_wide_01", "ad_wide_02"]

var _quads := {}        # tex_key -> Array of dicts
var _energies := {}     # tex_key -> float max energy
var _tex_cache := {}
var _mats := {}


func add_screen(tex_key: String, center_u: Vector3, right_u: Vector3, up_u: Vector3,
		energy := 2.65, double_sided := false, uv_scale := Vector2.ONE) -> void:
	if not _quads.has(tex_key):
		_quads[tex_key] = []
	_energies[tex_key] = maxf(float(_energies.get(tex_key, energy)), energy)
	_quads[tex_key].append({
		"c": center_u,
		"r": right_u,
		"u": up_u,
		"uv_scale": uv_scale,
		"two": double_sided,
	})


## Convenience: add a vertical screen on an axis-aligned / yawed face in world units.
func add_panel(tex_key: String, center_u: Vector3, size_u: Vector2, normal: Vector3,
		energy := 2.65, double_sided := false, uv_scale := Vector2.ONE) -> void:
	var n := normal.normalized()
	var right := Vector3.UP.cross(n).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	var up := n.cross(right).normalized()
	add_screen(tex_key, center_u, right * (size_u.x * 0.5), up * (size_u.y * 0.5),
		energy, double_sided, uv_scale)


func commit(parent: Node3D, batch_name := "MegaScreens") -> Node3D:
	var root := Node3D.new()
	root.name = batch_name
	for key in _quads:
		var list: Array = _quads[key]
		if list.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for q in list:
			var c: Vector3 = q["c"]
			var r: Vector3 = q["r"]
			var u: Vector3 = q["u"]
			var uvs: Vector2 = q["uv_scale"]
			var p0 := c - r - u
			var p1 := c + r - u
			var p2 := c + r + u
			var p3 := c - r + u
			var n := r.cross(u).normalized()
			_emit_quad(st, p0, p1, p2, p3, n, uvs)
			if bool(q["two"]):
				_emit_quad(st, p1, p0, p3, p2, -n, uvs)
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.name = "Screen_" + String(key)
		mi.mesh = mesh
		mi.material_override = _material_for(String(key), float(_energies.get(key, 2.65)))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(mi)
	parent.add_child(root)
	return root


static func _emit_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3, uvs: Vector2) -> void:
	# Clockwise front-face winding (matches Godot/Vulkan + central/builder.gd), UV top-left = (0,0).
	st.set_normal(n)
	st.set_uv(Vector2(0.0, uvs.y))
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_uv(Vector2(uvs.x, 0.0))
	st.add_vertex(p2)
	st.set_normal(n)
	st.set_uv(Vector2(uvs.x, uvs.y))
	st.add_vertex(p1)

	st.set_normal(n)
	st.set_uv(Vector2(0.0, uvs.y))
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(p3)
	st.set_normal(n)
	st.set_uv(Vector2(uvs.x, 0.0))
	st.add_vertex(p2)


func _material_for(key: String, energy: float) -> ShaderMaterial:
	var ck := "%s_%.2f" % [key, energy]
	if _mats.has(ck):
		return _mats[ck]
	var m := ShaderMaterial.new()
	m.shader = SCREEN_SHADER
	var tex := _load_tex(key)
	if tex != null:
		m.set_shader_parameter("screen_tex", tex)
	m.set_shader_parameter("emission_energy", energy)
	m.set_shader_parameter("scanline_strength", 0.16)
	m.set_shader_parameter("rain_strength", 0.22)
	m.set_shader_parameter("glass_reflect", 0.35)
	_mats[ck] = m
	return m


func _load_tex(key: String) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var path: String = String(TEX_PATHS.get(key, TEX_PATHS["portrait_01"]))
	var res = ResourceLoader.load(path)
	if res is Texture2D:
		_tex_cache[key] = res
		return res
	var img := Image.load_from_file(path)
	if img != null and not img.is_empty():
		var it := ImageTexture.create_from_image(img)
		_tex_cache[key] = it
		return it
	return null
