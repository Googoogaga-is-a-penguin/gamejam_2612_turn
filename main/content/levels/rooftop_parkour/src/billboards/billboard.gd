extends Node3D
## billboard.gd — giant facade-mounted LED billboard (30x15 m up to 80x40 m).
##
## Local frame: the screen faces +Z, the back structure extends along -Z.
## `size_m` is in METRES (design units).  Everything is built once in _ready()
## into a handful of merged meshes:
##   Screen     1 draw call, 1 material instance (shared atlas texture)
##   FrameSteel 1 draw call, shared ShaderMaterial
##   FrameDark  1 draw call, shared ShaderMaterial
##   FrameLED   1 draw call, shared ShaderMaterial
## plus an optional spill light.  Nothing is rebuilt per frame.

const Atlas = preload("res://rooftop_parkour/src/billboards/poster_atlas.gd")
const SCREEN_SHADER = preload("res://rooftop_parkour/src/billboards/screen.gdshader")
const FRAME_SHADER = preload("res://rooftop_parkour/src/billboards/frame.gdshader")
const LED_SHADER = preload("res://rooftop_parkour/src/billboards/led.gdshader")

const U := 1.0 / 0.547  # metres -> world units

@export var poster_index := 0:
	set(value):
		poster_index = value
		if is_inside_tree() and _screen != null:
			_refresh_poster()
@export var size_m := Vector2(48.0, 24.0):
	set(value):
		size_m = value
		if is_inside_tree() and _screen != null:
			build()
@export var brightness := 3.2
@export var flicker := 0.35:
	set(value):
		flicker = value
		if _screen_mat != null:
			_screen_mat.set_shader_parameter("flicker", flicker)
@export var seed_value := 0
@export var emit_light := true
@export var supports := true
@export var detail := 1  ## 0 = roof/far LOD, 1 = full truss + catwalk + cables
@export var double_sided := false  ## also paint the screen on the housing back
@export var mount_depth := 3.6  ## metres the support arms reach back into the facade

static var _steel_mat: ShaderMaterial
static var _dark_mat: ShaderMaterial
static var _led_mat: ShaderMaterial
static var _normal_tex: NoiseTexture2D

var _screen: MeshInstance3D
var _screen_mat: ShaderMaterial
var _lamp: OmniLight3D


func _ready() -> void:
	if _screen == null:
		build()


func build() -> void:
	_clear()
	_ensure_materials()

	var w := clampf(size_m.x, 6.0, 240.0)
	var h := clampf(size_m.y, 3.0, 110.0)
	var b := clampf(minf(w, h) * 0.058, 0.5, 2.4)      # bezel band width
	var d := clampf(minf(w, h) * 0.055, 0.7, 2.4)      # body depth
	var sw := w - b * 2.0
	var sh := h - b * 2.0
	var tint_r := fposmod(float(seed_value) * 0.137, 1.0)

	# ---------------------------------------------------------------- screen
	var quad := QuadMesh.new()
	quad.size = Vector2(sw, sh) * U
	_screen = MeshInstance3D.new()
	_screen.name = "Screen"
	_screen.mesh = quad
	_screen.position = Vector3(0.0, 0.0, 0.05 * U)
	_screen_mat = ShaderMaterial.new()
	_screen_mat.shader = SCREEN_SHADER
	_screen_mat.set_shader_parameter("brightness", brightness)
	_screen_mat.set_shader_parameter("flicker", flicker)
	_screen_mat.set_shader_parameter("seed", fposmod(float(seed_value) * 0.618, 1.0))
	_screen_mat.set_shader_parameter("quad_aspect", sw / maxf(sh, 0.01))
	_screen_mat.set_shader_parameter("content_aspect", 0.49)
	_screen_mat.set_shader_parameter("rain_amount", 0.55)
	_screen_mat.set_shader_parameter("dead_pixels", 0.65)
	var accent: Color = Atlas.get_accent(poster_index)
	_screen_mat.set_shader_parameter("tint", Color.WHITE.lerp(accent, 0.16))
	_screen.material_override = _screen_mat
	_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_screen)
	_refresh_poster()
	_bind_atlas()
	if double_sided:
		var back_mat: ShaderMaterial = _screen_mat.duplicate()
		back_mat.set_shader_parameter("flip_x", true)
		# The upper loop passes much closer than the river view; keep the
		# reverse side readable instead of a wall of white bloom.
		back_mat.set_shader_parameter("brightness", 0.55)
		var back := MeshInstance3D.new()
		back.name = "ScreenBack"
		back.mesh = quad
		back.position = Vector3(0.0, 0.0, (-d - 0.06) * U)
		back.rotation.y = PI
		back.material_override = back_mat
		back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(back)

	# ------------------------------------------------------------ frame body
	var steel := _new_surface(tint_r)
	var dark := _new_surface(tint_r + 0.37)
	var led := _new_surface(tint_r)

	# back shell
	_box(steel, Vector3(0.0, 0.0, -d * 0.5), Vector3(w, h, d))
	# bezel ring (protrudes in front of the panel)
	var bz := 0.0 + 0.05
	_box(steel, Vector3(0.0, h * 0.5 - b * 0.5, bz), Vector3(w, b, 0.34))
	_box(steel, Vector3(0.0, -h * 0.5 + b * 0.5, bz), Vector3(w, b, 0.34))
	_box(steel, Vector3(-w * 0.5 + b * 0.5, 0.0, bz), Vector3(b, h - b * 2.0, 0.34))
	_box(steel, Vector3(w * 0.5 - b * 0.5, 0.0, bz), Vector3(b, h - b * 2.0, 0.34))
	# bezel step / rain lip
	_box(dark, Vector3(0.0, h * 0.5 + 0.10, bz - 0.02), Vector3(w + 0.18, 0.20, 0.42))
	_box(dark, Vector3(0.0, -h * 0.5 - 0.10, bz - 0.02), Vector3(w + 0.18, 0.20, 0.42))

	# ------------------------------------------------------------- LED strips
	var lz := 0.22
	_box(led, Vector3(0.0, sh * 0.5 - 0.05, lz), Vector3(sw - 0.1, 0.07, 0.05))
	_box(led, Vector3(0.0, -sh * 0.5 + 0.05, lz), Vector3(sw - 0.1, 0.07, 0.05))
	_box(led, Vector3(-sw * 0.5 + 0.05, 0.0, lz), Vector3(0.07, sh - 0.1, 0.05))
	_box(led, Vector3(sw * 0.5 - 0.05, 0.0, lz), Vector3(0.07, sh - 0.1, 0.05))

	# ------------------------------------------------------------- rear truss
	if supports:
		_build_supports(steel, dark, led, w, h, d, sw, sh, tint_r)

	# cooling fins on the top edge (visible against the sky)
	if detail >= 1:
		var fin_n := 9 if w > 30.0 else 5
		for i in fin_n:
			var fx := lerpf(-w * 0.36, w * 0.36, float(i) / float(maxi(fin_n - 1, 1)))
			_box(dark, Vector3(fx, h * 0.5 + 0.55, -d * 0.55), Vector3(0.10, 1.0, d * 0.75))

	# junction boxes / conduit on the back
	_box(dark, Vector3(-sw * 0.22, -sh * 0.22, -d - 0.35), Vector3(1.3, 0.9, 0.7))
	_box(dark, Vector3(sw * 0.10, sh * 0.18, -d - 0.30), Vector3(0.9, 1.4, 0.6))
	_box(led, Vector3(-sw * 0.22, -sh * 0.22 + 0.55, -d - 0.72), Vector3(0.12, 0.05, 0.05))

	# corner warning beacons
	_box(led, Vector3(-w * 0.5 + 0.35, h * 0.5 + 0.30, 0.10), Vector3(0.22, 0.22, 0.14))
	_box(led, Vector3(w * 0.5 - 0.35, h * 0.5 + 0.30, 0.10), Vector3(0.22, 0.22, 0.14))

	_commit(steel, "FrameSteel", _steel_mat)
	_commit(dark, "FrameDark", _dark_mat)
	_commit(led, "FrameLED", _led_mat)

	# ---------------------------------------------------------- spill light
	if emit_light and _lamp == null:
		_lamp = OmniLight3D.new()
		_lamp.name = "SpillLight"
		_lamp.light_color = accent
		_lamp.light_energy = 2.2
		_lamp.omni_range = maxf(w, h) * 1.1 * U
		_lamp.omni_attenuation = 1.25
		_lamp.light_size = 1.2 * U
		_lamp.light_specular = 0.35
		_lamp.shadow_enabled = false
		_lamp.position = Vector3(0.0, -h * 0.1, (d * 0.5 + h * 0.22) * U)
		_lamp.distance_fade_enabled = true
		_lamp.distance_fade_begin = maxf(w, h) * 2.6 * U
		_lamp.distance_fade_length = maxf(w, h) * 1.4 * U
		add_child(_lamp)


func _build_supports(steel: SurfaceTool, dark: SurfaceTool, led: SurfaceTool,
		w: float, h: float, d: float, sw: float, sh: float, tint_r: float) -> void:
	# two vertical space-truss columns behind the panel
	var col_x := sw * 0.38
	var truss_front := -d - 0.10
	var truss_back := -d - 1.15
	for sx in [-1.0, 1.0]:
		var cx: float = sx * col_x
		for cz in [truss_front, truss_back]:
			for ox in [-0.45, 0.45]:
				_box(steel, Vector3(cx + ox, 0.0, cz), Vector3(0.22, sh, 0.22))
		# rungs + zigzag lattice on the front and back chords
		var step := 1.9
		var n := maxi(2, int(sh / step))
		for i in n:
			var y0 := -sh * 0.5 + sh * float(i) / float(n)
			var y1 := -sh * 0.5 + sh * float(i + 1) / float(n)
			_box(steel, Vector3(cx, y0, (truss_front + truss_back) * 0.5),
				Vector3(0.9, 0.14, 0.14))
			if detail >= 1:
				# diagonals in both the X/Z and Y/X planes
				_cyl(steel, Vector3(cx - 0.45, y0, truss_front), Vector3(cx + 0.45, y1, truss_front), 0.055)
				_cyl(steel, Vector3(cx + 0.45, y0, truss_front), Vector3(cx - 0.45, y1, truss_front), 0.055)
				_cyl(steel, Vector3(cx - 0.45, y0, truss_front), Vector3(cx - 0.45, y1, truss_back), 0.05)
		if detail >= 1:
			# ladder rungs on the outer column
			for i in 7:
				var ly := -sh * 0.30 + i * 1.1
				_box(dark, Vector3(cx + 0.75, ly, truss_front + 0.02), Vector3(0.5, 0.06, 0.06))

	# horizontal mount arms into the facade + diagonal tie rods
	var arm_y := sh * 0.30
	for sy in [-1.0, 1.0]:
		var ay: float = sy * arm_y
		_box(steel, Vector3(0.0, ay, -d - 1.15 - mount_depth * 0.5),
			Vector3(0.34, 0.34, mount_depth + 0.2))
		if detail >= 1:
			_cyl(steel, Vector3(0.0, ay, -d - 1.15),
				Vector3(-w * 0.30, ay + sy * h * 0.18, -d - 0.2), 0.07)
			_cyl(steel, Vector3(0.0, ay, -d - 1.15),
				Vector3(w * 0.30, ay + sy * h * 0.18, -d - 0.2), 0.07)
	# wall plates
	for sy in [-1.0, 1.0]:
		_box(dark, Vector3(0.0, sy * arm_y, -d - 1.15 - mount_depth),
			Vector3(w * 0.7, 0.5, 0.28))

	if detail >= 1:
		# service catwalk under the panel
		var cw := sw * 0.92
		var cy2 := -h * 0.5 - 0.62
		var cz := -d - 0.55
		_box(dark, Vector3(0.0, cy2, cz), Vector3(cw, 0.09, 1.0))
		for i in 10:
			_box(steel, Vector3(lerpf(-cw * 0.45, cw * 0.45, float(i) / 9.0), cy2 + 0.05, cz),
				Vector3(0.06, 0.05, 1.0))
		# railings
		for i in 5:
			var rx := lerpf(-cw * 0.46, cw * 0.46, float(i) / 4.0)
			_box(steel, Vector3(rx, cy2 + 0.62, cz + 0.46), Vector3(0.06, 1.15, 0.06))
		_cyl(steel, Vector3(-cw * 0.46, cy2 + 1.16, cz + 0.46),
			Vector3(cw * 0.46, cy2 + 1.16, cz + 0.46), 0.035)
		_cyl(steel, Vector3(-cw * 0.46, cy2 + 0.62, cz + 0.46),
			Vector3(cw * 0.46, cy2 + 0.62, cz + 0.46), 0.028)
		# maintenance ladder up the left column
		for i in 6:
			_box(steel, Vector3(-col_x - 0.75, -h * 0.5 + i * 1.25, -d - 0.35),
				Vector3(0.5, 0.05, 0.05))

	# cable runs (sagging) from the frame into the facade
	if detail >= 1:
		for i in 3:
			var sxo := -sw * 0.30 + i * sw * 0.30
			var pts: Array[Vector3] = []
			var z0 := -d - 0.15
			var z1 := -d - 1.15 - mount_depth
			for j in 7:
				var t := float(j) / 6.0
				var sag := sin(t * PI) * (1.1 + i * 0.35)
				pts.append(Vector3(lerpf(sxo, sxo * 0.55, t),
					-h * 0.5 + 0.25 - sag, lerpf(z0, z1, t)))
			_tube_path(dark, pts, 0.045 + i * 0.005)

	# small warning lamps on the truss
	_box(led, Vector3(-col_x, h * 0.5 - 0.1, -d - 1.15), Vector3(0.16, 0.16, 0.16))
	_box(led, Vector3(col_x, -h * 0.5 + 0.1, -d - 1.15), Vector3(0.16, 0.16, 0.16))


# ------------------------------------------------------------------ helpers

func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_screen = null
	_screen_mat = null
	_lamp = null


func _bind_atlas() -> void:
	if _screen_mat == null:
		return
	var tex := Atlas.get_atlas_texture()
	if tex != null:
		_apply_atlas(tex)
	else:
		Atlas.when_ready(_apply_atlas)


func _apply_atlas(tex: Texture2D) -> void:
	if _screen_mat == null or tex == null:
		return
	_screen_mat.set_shader_parameter("poster_tex", tex)
	_refresh_poster()


func _refresh_poster() -> void:
	if _screen_mat == null:
		return
	var uv: Rect2 = Atlas.get_uv(poster_index)
	_screen_mat.set_shader_parameter("uv_rect", Vector4(uv.position.x, uv.position.y, uv.size.x, uv.size.y))
	var accent: Color = Atlas.get_accent(poster_index)
	_screen_mat.set_shader_parameter("tint", Color.WHITE.lerp(accent, 0.16))
	_screen_mat.set_shader_parameter("seed", fposmod(float(seed_value + poster_index * 31) * 0.618, 1.0))
	if _lamp != null:
		_lamp.light_color = accent


static func _ensure_materials() -> void:
	if _steel_mat != null:
		return
	_normal_tex = _make_normal_texture()
	_steel_mat = _make_metal(Color("#5b6470"), 0.55, 0.62, 0.35)
	_dark_mat = _make_metal(Color("#232831"), 0.62, 1.05, 0.12)
	_led_mat = ShaderMaterial.new()
	_led_mat.shader = LED_SHADER
	_led_mat.set_shader_parameter("tint", Color("#ffb066"))
	_led_mat.set_shader_parameter("energy", 3.4)


static func _make_metal(base: Color, rust: float, grime: float, metalness: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FRAME_SHADER
	mat.set_shader_parameter("base_col", base)
	mat.set_shader_parameter("rust_col", Color("#6a2c12"))
	mat.set_shader_parameter("rust_amount", rust)
	mat.set_shader_parameter("grime", grime)
	mat.set_shader_parameter("roughness_base", 0.46)
	mat.set_shader_parameter("metalness", metalness)
	mat.set_shader_parameter("normal_tex", _normal_tex)
	mat.set_shader_parameter("normal_strength", 1.1)
	return mat


static func _make_normal_texture() -> NoiseTexture2D:
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.032
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 4
	fn.seed = 4471
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = 7.0
	tex.noise = fn
	return tex


func _new_surface(tint_r: float) -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(tint_r, 0.5, 0.5, 1.0))
	return st


func _commit(st: SurfaceTool, node_name: String, mat: Material) -> void:
	st.generate_tangents()
	var mesh := st.commit()
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


## Axis aligned box, centre/size in metres.  UVs are in metres so the procedural
## panel/rust pattern keeps a constant physical scale on every billboard.
func _box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var c := center
	var k := 0.62  # texture density
	# +Z / -Z
	_face(st, Vector3(c.x - hx, c.y - hy, c.z + hz), Vector3(c.x + hx, c.y - hy, c.z + hz),
		Vector3(c.x + hx, c.y + hy, c.z + hz), Vector3(c.x - hx, c.y + hy, c.z + hz),
		Vector3.FORWARD * -1.0, k)
	_face(st, Vector3(c.x + hx, c.y - hy, c.z - hz), Vector3(c.x - hx, c.y - hy, c.z - hz),
		Vector3(c.x - hx, c.y + hy, c.z - hz), Vector3(c.x + hx, c.y + hy, c.z - hz),
		Vector3.FORWARD, k)
	# +X / -X
	_face(st, Vector3(c.x + hx, c.y - hy, c.z - hz), Vector3(c.x + hx, c.y - hy, c.z + hz),
		Vector3(c.x + hx, c.y + hy, c.z + hz), Vector3(c.x + hx, c.y + hy, c.z - hz),
		Vector3.RIGHT, k)
	_face(st, Vector3(c.x - hx, c.y - hy, c.z + hz), Vector3(c.x - hx, c.y - hy, c.z - hz),
		Vector3(c.x - hx, c.y + hy, c.z - hz), Vector3(c.x - hx, c.y + hy, c.z + hz),
		Vector3.LEFT, k)
	# +Y / -Y
	_face(st, Vector3(c.x - hx, c.y + hy, c.z + hz), Vector3(c.x + hx, c.y + hy, c.z + hz),
		Vector3(c.x + hx, c.y + hy, c.z - hz), Vector3(c.x - hx, c.y + hy, c.z - hz),
		Vector3.UP, k)
	_face(st, Vector3(c.x - hx, c.y - hy, c.z - hz), Vector3(c.x + hx, c.y - hy, c.z - hz),
		Vector3(c.x + hx, c.y - hy, c.z + hz), Vector3(c.x - hx, c.y - hy, c.z + hz),
		Vector3.DOWN, k)


func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, k: float) -> void:
	# UV projected onto the dominant axes of the face, in metres.
	var u_axis := (b - a).normalized()
	var v_axis := (d - a).normalized()
	var base_u := a.dot(u_axis) * k
	var base_v := a.dot(v_axis) * k
	var uv_a := Vector2(base_u, base_v)
	var uv_b := Vector2(uv_a.x + a.distance_to(b) * k, uv_a.y)
	var uv_c := Vector2(uv_b.x, uv_b.y + b.distance_to(c) * k)
	var uv_d := Vector2(uv_a.x, uv_c.y)
	st.set_normal(n)
	for pair in [[a, uv_a], [b, uv_b], [c, uv_c], [a, uv_a], [c, uv_c], [d, uv_d]]:
		st.set_uv(pair[1])
		st.add_vertex((pair[0] as Vector3) * U)


func _cyl(st: SurfaceTool, a: Vector3, b: Vector3, radius: float, sides := 8) -> void:
	var axis := b - a
	var length := axis.length()
	if length < 0.0001:
		return
	var dir := axis / length
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	var side2 := dir.cross(side).normalized()
	for i in sides:
		var t0 := TAU * float(i) / float(sides)
		var t1 := TAU * float(i + 1) / float(sides)
		var o0 := side * cos(t0) + side2 * sin(t0)
		var o1 := side * cos(t1) + side2 * sin(t1)
		var p0 := a + o0 * radius
		var p1 := a + o1 * radius
		var p2 := b + o1 * radius
		var p3 := b + o0 * radius
		var n0 := o0
		var n1 := o1
		var u0 := t0 * radius * 1.2
		var u1 := t1 * radius * 1.2
		# two triangles, each vertex carries its own radial normal
		st.set_normal(n0)
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(p0 * U)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(p1 * U)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, length * 0.6))
		st.add_vertex(p2 * U)
		st.set_normal(n0)
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(p0 * U)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, length * 0.6))
		st.add_vertex(p2 * U)
		st.set_normal(n0)
		st.set_uv(Vector2(u0, length * 0.6))
		st.add_vertex(p3 * U)


func _tube_path(st: SurfaceTool, points: Array[Vector3], radius: float) -> void:
	for i in points.size() - 1:
		_cyl(st, points[i], points[i + 1], radius, 6)


## Cheap runtime API for the city builder: change what the screen shows without
## rebuilding geometry.
func set_poster(index: int) -> void:
	poster_index = index


func get_screen_material() -> ShaderMaterial:
	return _screen_mat


func set_brightness(value: float) -> void:
	brightness = value
	if _screen_mat != null:
		_screen_mat.set_shader_parameter("brightness", brightness)
