extends RefCounted
## Batched luminous mega-LED screen builder for Uptown skyscrapers, landmarks,
## wrap-around L-corner curtains, and corporate hero logos.  Groups all quads by
## texture key into 1 surface per texture using mega_screen.gdshader.

const U := 1.0 / 0.547
const SCREEN_SHADER := preload("res://rooftop_parkour/src/city/gfx/mega_screen.gdshader")

const PRELOADED_TEX := {
	"portrait_01": preload("res://rooftop_parkour/assets/screens/screen_portrait_01.png"),
	"portrait_02": preload("res://rooftop_parkour/assets/screens/screen_portrait_02.png"),
	"portrait_03": preload("res://rooftop_parkour/assets/screens/screen_portrait_03.png"),
	"wanted_01": preload("res://rooftop_parkour/assets/screens/screen_wanted_01.png"),
	"ad_wide_01": preload("res://rooftop_parkour/assets/screens/screen_ad_wide_01.png"),
	"ad_wide_02": preload("res://rooftop_parkour/assets/screens/screen_ad_wide_02.png"),
	"corp_riverfront": preload("res://rooftop_parkour/assets/screens/screen_corp_riverfront.png"),
	"corp_datacenter": preload("res://rooftop_parkour/assets/screens/screen_corp_datacenter.png"),
}

const PORTRAIT_KEYS := ["portrait_01", "portrait_02", "portrait_03", "wanted_01"]
const WIDE_KEYS := ["ad_wide_01", "ad_wide_02", "corp_riverfront", "corp_datacenter"]

var _quads := {}        # tex_key -> Array of dicts
var _energies := {}     # tex_key -> float max energy
static var _tex_cache := {}
static var _mats := {}


func add_screen(tex_key: String, center_u: Vector3, right_u: Vector3, up_u: Vector3,
		energy := 2.65, double_sided := false, uv_scale := Vector2.ONE,
		uv_min := Vector2.ZERO) -> void:
	if not _quads.has(tex_key):
		_quads[tex_key] = []
	_energies[tex_key] = maxf(float(_energies.get(tex_key, energy)), energy)
	_quads[tex_key].append({
		"c": center_u,
		"r": right_u,
		"u": up_u,
		"uv0": uv_min,
		"uv1": uv_scale,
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


## Add an L-shaped 90-degree wrap-around corner mega-screen in world units!
func add_corner_wrap(tex_key: String, corner_u: Vector3, wing_a_dir: Vector3, wing_a_len_u: float,
		n_a: Vector3, wing_b_dir: Vector3, wing_b_len_u: float, n_b: Vector3,
		height_u: float, energy := 2.65) -> void:
	var up := Vector3.UP * (height_u * 0.5)
	var ca := corner_u + wing_a_dir * (wing_a_len_u * 0.5)
	var cb := corner_u + wing_b_dir * (wing_b_len_u * 0.5)
	var ra := Vector3.UP.cross(n_a.normalized()).normalized() * (wing_a_len_u * 0.5)
	var rb := Vector3.UP.cross(n_b.normalized()).normalized() * (wing_b_len_u * 0.5)
	add_screen(tex_key, ca, ra, up, energy, false, Vector2(0.5, 1.0), Vector2(0.0, 0.0))
	add_screen(tex_key, cb, rb, up, energy, false, Vector2(1.0, 1.0), Vector2(0.5, 0.0))


func commit(parent: Node3D, batch_name := "MegaScreens", stream_mask: Texture2D = null) -> Node3D:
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
			var uv0: Vector2 = q["uv0"]
			var uv1: Vector2 = q["uv1"]
			var p0 := c - r - u
			var p1 := c + r - u
			var p2 := c + r + u
			var p3 := c - r + u
			var n := r.cross(u).normalized()
			_emit_quad(st, p0, p1, p2, p3, n, uv0, uv1)
			if bool(q["two"]):
				_emit_quad(st, p1, p0, p3, p2, -n, uv0, uv1)
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.name = "Screen_" + String(key)
		mi.mesh = mesh
		var material := _material_for(String(key), float(_energies.get(key, 2.65)))
		if stream_mask != null:
			material = material.duplicate() as ShaderMaterial
			material.set_shader_parameter("use_stream_mask", true)
			material.set_shader_parameter("stream_mask", stream_mask)
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(mi)
	parent.add_child(root)
	return root


static func _emit_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3, uv0: Vector2, uv1: Vector2) -> void:
	st.set_normal(n)
	st.set_uv(Vector2(uv0.x, uv1.y))
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_uv(Vector2(uv1.x, uv0.y))
	st.add_vertex(p2)
	st.set_normal(n)
	st.set_uv(Vector2(uv1.x, uv1.y))
	st.add_vertex(p1)

	st.set_normal(n)
	st.set_uv(Vector2(uv0.x, uv1.y))
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_uv(Vector2(uv0.x, uv0.y))
	st.add_vertex(p3)
	st.set_normal(n)
	st.set_uv(Vector2(uv1.x, uv0.y))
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
	m.set_shader_parameter("rain_strength", 0.20)
	m.set_shader_parameter("glass_reflect", 0.38)
	_mats[ck] = m
	return m


func _load_tex(key: String) -> Texture2D:
	if PRELOADED_TEX.has(key):
		return PRELOADED_TEX[key]
	return PRELOADED_TEX["portrait_01"]
