extends Node3D
## One ridable traffic car.  Wrapper around a vehicle scene (or placeholder).
##
## The wrapper itself has scale 1 and works in WORLD UNITS.  The vehicle scene
## is authored in METRES and is scaled by 1/U on its own root (never the wrapper).
##
## Root origin = deck-top centre, local -Z = forward (same contract as vehicles).
## Provides the per-car platform data + prev/curr transforms used by the level.

const U := 1.0 / 0.547
const TARGET_POLICE_SCALE := 2.15
const PlaceholderScript := preload("res://rooftop_parkour/src/traffic/traffic_placeholder.gd")
const VehicleFactory := preload("res://rooftop_parkour/src/vehicles/vehicle_factory.gd")
const TurnNativeBridge := preload("res://core/turn_native_bridge.gd")
var _cur_lod := -1
var _vis_culled := false

var car_id := ""
var combat_scale := 1.0
var marker_color := Color(1.0, 0.86, 0.62)
const MARKER_PALETTE := [
	Color(1.0, 0.86, 0.62),   # warm white
	Color(1.0, 0.58, 0.16),   # amber
	Color(0.35, 0.95, 1.0),   # cyan
	Color(0.85, 0.22, 0.55),  # dark magenta
	Color(0.72, 0.86, 1.0),   # cool white
]
var vehicle_kind := "truck"
var deck_size_m := Vector2(8.6, 15.0)
var deck_half_m := Vector2(4.3, 7.5)
var hull_size_m := Vector2(8.6, 15.0)
var hull_half_m := Vector2(4.3, 7.5)
var hull_half := Vector2.ZERO      # world units (full width x length)
var deck_height_m := 4.6
var deck_half := Vector2.ZERO      # world units
var deck_height := 0.0             # world units
var cruise_speed_mps := 16.0

var vehicle: Node3D = null
var prev_transform := Transform3D.IDENTITY
var curr_transform := Transform3D.IDENTITY
var world_velocity := Vector3.ZERO
var step_delta := Vector3.ZERO
var yaw_delta := 0.0

var group := "convoy"              # "convoy" | "target" | "wave"
var slot := Vector3.ZERO           # metres, convoy/target frame local
var boarding := false
var is_target := false
var engine_power := 0.6
var alert_color := Color(1.0, 0.10, 0.06)
var enemy_plan := ""

var _marker_mat: ShaderMaterial
var _marker: MeshInstance3D
var _beacon: MeshInstance3D
var _beacon_mat: ShaderMaterial
var _emissive: ShaderMaterial
var _alert_mat: ShaderMaterial
var _target_arrow: MeshInstance3D
var _target_arrow_mat: ShaderMaterial
var _headlight_beams: Array[Node]
var _headlight_beam_mat: ShaderMaterial

# 目标车顶悬浮指引箭头（世界单位）；几何在本地按米建模后再 * U。
const ARROW_HOVER_M := 5.6
const ARROW_BOB_M := 0.42
const ARROW_SPIN_RADPS := 0.55
const ARROW_COLOR := Color(0.16, 0.60, 1.0)
const ARROW_ALPHA := 0.46


const MARKER_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec2 deck = vec2(14.0, 24.0);
uniform vec4 glow : source_color = vec4(1.0, 0.86, 0.62, 1.0);
uniform float energy = 1.5;
uniform float boarding : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 half_deck = deck * 0.5;
	vec2 p = (UV - 0.5) * deck;
	vec2 q = abs(p);
	float r = min(deck.x, deck.y);
	float edge = min(half_deck.x - q.x, half_deck.y - q.y);
	float border = 1.0 - smoothstep(0.006 * r, 0.016 * r, edge);
	float corner_r = 0.13 * r;
	float cx = smoothstep(half_deck.x - 3.4 * corner_r, half_deck.x - 1.3 * corner_r, q.x);
	float cz = smoothstep(half_deck.y - 3.4 * corner_r, half_deck.y - 1.3 * corner_r, q.y);
	float corner = cx * cz;
	float ring = 1.0 - smoothstep(0.008 * r, 0.016 * r, abs(length(p) - 0.20 * r));
	float bar_x = (1.0 - smoothstep(0.003 * r, 0.007 * r, abs(p.x))) * step(abs(p.y), 0.22 * r);
	float bar_y = (1.0 - smoothstep(0.003 * r, 0.007 * r, abs(p.y))) * step(abs(p.x), 0.18 * r);
	float pulse = 0.66 + 0.34 * sin(TIME * (2.6 + boarding * 5.0));
	float a = border * 0.30 + corner * 0.46 + ring * 0.52 + (bar_x + bar_y) * 0.20;
	a *= mix(1.0, 1.45, boarding);
	ALBEDO = glow.rgb * energy * pulse;
	ALPHA = clamp(a, 0.0, 1.0) * 0.72;
}
"""

const BEACON_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 glow : source_color = vec4(1.0, 0.86, 0.62, 1.0);
uniform float energy = 1.6;
void fragment() {
	float fade = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.7);
	float pulse = 0.70 + 0.30 * sin(TIME * 4.0 - UV.y * 8.0);
	float streak = 0.62 + 0.38 * sin(UV.x * 60.0 + TIME * 2.6);
	ALBEDO = glow.rgb * energy;
	ALPHA = fade * pulse * streak * 0.05;
}
"""

const TARGET_ARROW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 glow : source_color = vec4(0.16, 0.60, 1.0, 1.0);
uniform float alpha = 0.46;
uniform float energy = 1.85;
varying float v_h;
void vertex() {
	v_h = clamp(VERTEX.y / 6.8, 0.0, 1.0);
}
void fragment() {
	float pulse = 0.80 + 0.20 * sin(TIME * 2.5);
	// 箭头尖部更亮，尾部略淡，读起来像一束向下的光。
	float grad = mix(1.0, 0.72, smoothstep(0.55, 1.0, v_h));
	ALBEDO = glow.rgb * energy * grad;
	ALPHA = clamp(alpha * pulse, 0.0, 1.0);
}
"""


func configure(kind: String, scene: PackedScene) -> void:
	vehicle_kind = kind
	_apply_kind_defaults(kind)
	if scene != null:
		vehicle = scene.instantiate()
		if vehicle != null:
			vehicle.scale = Vector3.ONE * (U * combat_scale)
			add_child(vehicle)
			_strip_heavy_fx(vehicle)
			_read_vehicle_fields()
	elif kind in ["police_car", "cargo_truck", "sedan_normal", "sedan_luxury"]:
		vehicle = VehicleFactory.create_vehicle(kind, 0, is_target)
		if vehicle != null:
			vehicle.scale = Vector3.ONE * combat_scale
			vehicle.position = Vector3(0.0, -deck_height_m * U * combat_scale, 0.0)
			add_child(vehicle)
			_strip_heavy_fx(vehicle)
	else:
		var ph = PlaceholderScript.new()
		ph.name = "Placeholder"
		ph.build(kind)
		ph.scale = Vector3.ONE * (U * combat_scale)
		vehicle = ph
		add_child(ph)
		_read_vehicle_fields()

	deck_size_m *= combat_scale
	deck_height_m *= combat_scale
	deck_half_m = deck_size_m * 0.5
	deck_half = deck_half_m * U
	deck_height = deck_height_m * U
	hull_size_m *= combat_scale
	hull_half_m = hull_size_m * 0.5
	hull_half = hull_half_m * U

	_build_marker()
	_build_beacon()
	_build_body_lights()
	_build_target_arrow()
	set_engine(engine_power)
	set_lod(0)
	_batch_vehicle_static_meshes()
	if TurnNativeBridge.is_llvmpipe():
		TurnNativeBridge.optimize_subtree_materials_llvmpipe(self)
	prev_transform = global_transform
	curr_transform = global_transform


func _apply_kind_defaults(kind: String) -> void:
	match kind:
		"truck":
			length_m_default(15.0, 8.6, 4.6, Vector2(8.6, 15.0), 16.0)
		"police":
			length_m_default(13.0, 8.2, 3.4, Vector2(8.2, 13.0), 18.0)
		"police_car":
			length_m_default(7.2, 4.4, 2.2, Vector2(4.16, 6.76), 19.0)
		"sedan":
			length_m_default(6.2, 3.2, 1.9, Vector2(3.2, 6.2), 18.0)
		"luxury":
			length_m_default(6.0, 3.2, 1.7, Vector2(3.2, 6.0), 20.0)
		_:
			length_m_default(13.0, 8.2, 3.4, Vector2(8.2, 13.0), 18.0)


func length_m_default(l: float, w: float, h: float, ds: Vector2, spd: float) -> void:
	# Named helper keeps the match arms short; values are metres.
	deck_height_m = h
	deck_size_m = ds
	hull_size_m = Vector2(maxf(w, ds.x), maxf(l, ds.y))
	cruise_speed_mps = spd


func _read_vehicle_fields() -> void:
	if vehicle == null:
		return
	var ds = vehicle.get("deck_size_m")
	var l = vehicle.get("length_m")
	var w = vehicle.get("width_m")
	if ds is Vector2 and ds.x > 0.2 and ds.y > 0.2:
		# A couple of vehicle scenes authored deck_size_m as (length, width);
		# the traffic contract is (X width, Z length).  Detect the swap when
		# the values line up with length_m / width_m the other way round.
		if l is float and w is float and l > w:
			if absf(ds.x - l) < absf(ds.x - w) and absf(ds.y - w) < absf(ds.y - l):
				ds = Vector2(ds.y, ds.x)
		deck_size_m = ds
	var hull_w := float(w) if (w is float and float(w) > 0.2) else hull_size_m.x
	var hull_l := float(l) if (l is float and float(l) > 0.2) else hull_size_m.y
	hull_size_m = Vector2(maxf(hull_w, deck_size_m.x), maxf(hull_l, deck_size_m.y))
	var h = vehicle.get("height_m")
	if h is float and h > 0.2:
		deck_height_m = h
	var k = vehicle.get("vehicle_kind")
	if k is String and not k.is_empty():
		vehicle_kind = k
	var spd = vehicle.get("cruise_speed_mps")
	if spd is float and spd > 1.0:
		cruise_speed_mps = spd


func _build_marker() -> void:
	var plane := PlaneMesh.new()
	plane.size = deck_size_m * U
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	_marker = MeshInstance3D.new()
	_marker.name = "LandingPad"
	_marker.mesh = plane
	_marker.position = Vector3(0.0, 0.03 * U, 0.0)
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker_mat = ShaderMaterial.new()
	_marker_mat.shader = _shader("marker", MARKER_SHADER)
	_marker_mat.set_shader_parameter("deck", deck_size_m * U)
	_marker_mat.set_shader_parameter("glow", marker_color)
	_marker_mat.set_shader_parameter("energy", 0.78)
	_marker_mat.set_shader_parameter("boarding", 0.0)
	_marker.material_override = _marker_mat
	add_child(_marker)


static var _body_lights_mat: StandardMaterial3D = null


func _build_body_lights() -> void:
	var front_col := Color(0.85, 0.94, 1.0) if (vehicle_kind == "police" or vehicle_kind == "police_car") else Color(1.0, 0.90, 0.70)
	var rear_col := Color(1.0, 0.12, 0.08)
	var side_col := Color(0.20, 0.55, 1.0) if is_target else (Color(0.35, 0.78, 1.0) if (vehicle_kind == "police" or vehicle_kind == "police_car") else Color(1.0, 0.62, 0.18))
	var specs := [
		{"size": Vector3(deck_size_m.x * 0.72, 0.26, 0.30) * U, "pos": Vector3(0.0, -0.38, -deck_half_m.y + 0.10) * U, "col": front_col * 3.4},
		{"size": Vector3(deck_size_m.x * 0.76, 0.24, 0.26) * U, "pos": Vector3(0.0, -0.38, deck_half_m.y - 0.10) * U, "col": rear_col * 3.2},
		{"size": Vector3(0.18, 0.22, deck_size_m.y * 0.66) * U, "pos": Vector3(-deck_half_m.x - 0.06, -0.48, 0.0) * U, "col": side_col * 2.6},
		{"size": Vector3(0.18, 0.22, deck_size_m.y * 0.66) * U, "pos": Vector3(deck_half_m.x + 0.06, -0.48, 0.0) * U, "col": side_col * 2.6},
	]
	if _body_lights_mat == null:
		_body_lights_mat = StandardMaterial3D.new()
		_body_lights_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_body_lights_mat.vertex_color_use_as_albedo = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sp in specs:
		var c: Color = sp["col"]
		c.a = 1.0
		st.set_color(c)
		_arrow_box(st, sp["pos"] as Vector3, sp["size"] as Vector3)
	var mi := MeshInstance3D.new()
	mi.name = "BodyLights"
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.material_override = _body_lights_mat
	add_child(mi)


func _build_beacon() -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22 * U
	cyl.bottom_radius = 0.34 * U
	cyl.height = 7.0 * U
	cyl.radial_segments = 18
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	_beacon = MeshInstance3D.new()
	_beacon.name = "BoardingBeacon"
	_beacon.mesh = cyl
	_beacon.position = Vector3(0.0, 3.5 * U, 0.0)
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_mat = ShaderMaterial.new()
	_beacon_mat.shader = _shader("beacon", BEACON_SHADER)
	_beacon_mat.set_shader_parameter("glow", marker_color)
	_beacon_mat.set_shader_parameter("energy", 0.62)
	_beacon.material_override = _beacon_mat
	_beacon.visible = false
	add_child(_beacon)


func _build_target_arrow() -> void:
	if _target_arrow != null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 本地坐标按米建模（后方再 * U）。箭头朝下：箭尖在 y=0，尾部在 y=6.8。
	_arrow_box(st, Vector3(0.0, 4.8, 0.0), Vector3(2.4, 4.0, 1.2))
	_arrow_pyramid(st, Vector3(0.0, 2.8, 0.0), Vector2(3.4, 1.7), Vector3(0.0, 0.0, 0.0))
	_target_arrow = MeshInstance3D.new()
	_target_arrow.name = "TargetArrow"
	_target_arrow.mesh = st.commit()
	_target_arrow.scale = Vector3.ONE * U
	_target_arrow.position = Vector3(0.0, ARROW_HOVER_M * U, 0.0)
	_target_arrow.rotation.y = 0.0
	_target_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_target_arrow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_target_arrow_mat = ShaderMaterial.new()
	_target_arrow_mat.shader = _shader("target_arrow", TARGET_ARROW_SHADER)
	_target_arrow_mat.set_shader_parameter("glow", ARROW_COLOR)
	_target_arrow_mat.set_shader_parameter("alpha", ARROW_ALPHA)
	_target_arrow_mat.set_shader_parameter("energy", 1.85)
	_target_arrow.material_override = _target_arrow_mat
	_target_arrow.visible = false
	add_child(_target_arrow)


func _arrow_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	var p := [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	for face in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
		_arrow_quad(st, p[face[0]], p[face[1]], p[face[2]], p[face[3]])


func _arrow_pyramid(st: SurfaceTool, base_center: Vector3, base_half: Vector2, apex: Vector3) -> void:
	var b0 := base_center + Vector3(-base_half.x, 0.0, -base_half.y)
	var b1 := base_center + Vector3(base_half.x, 0.0, -base_half.y)
	var b2 := base_center + Vector3(base_half.x, 0.0, base_half.y)
	var b3 := base_center + Vector3(-base_half.x, 0.0, base_half.y)
	_arrow_tri(st, b0, b1, apex)
	_arrow_tri(st, b1, b2, apex)
	_arrow_tri(st, b2, b3, apex)
	_arrow_tri(st, b3, b0, apex)
	_arrow_tri(st, b0, b3, b1)
	_arrow_tri(st, b1, b3, b2)


func _arrow_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_arrow_tri(st, a, b, c)
	_arrow_tri(st, a, c, d)


func _arrow_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func set_target_arrow_visible(on: bool) -> void:
	if _target_arrow != null:
		_target_arrow.visible = on and is_target


func update_target_arrow(t: float) -> void:
	if _target_arrow == null or not _target_arrow.visible:
		return
	var bob := sin(t * 1.6) * ARROW_BOB_M * U
	_target_arrow.position = Vector3(0.0, ARROW_HOVER_M * U + bob, 0.0)
	_target_arrow.rotation = Vector3(0.0, fposmod(t * ARROW_SPIN_RADPS, TAU), 0.0)


func set_motion(curr: Transform3D, prev: Transform3D, dt := 0.0) -> void:
	# Keep every rideable vehicle deck strictly pitch/roll-level (pitch = 0) so standing players never glitch.
	var fwd_h := Vector3(-curr.basis.z.x, 0.0, -curr.basis.z.z)
	if fwd_h.length_squared() > 1e-6:
		curr = Transform3D(Basis.looking_at(fwd_h.normalized(), Vector3.UP), curr.origin)
	prev_transform = prev
	curr_transform = curr
	global_transform = curr
	step_delta = Vector3(curr.origin.x - prev.origin.x, 0.0, curr.origin.z - prev.origin.z)
	if dt > 0.0001:
		world_velocity = step_delta / dt
		var prev_yaw := atan2(-prev.basis.z.x, -prev.basis.z.z)
		var curr_yaw := atan2(-curr.basis.z.x, -curr.basis.z.z)
		yaw_delta = wrapf(curr_yaw - prev_yaw, -PI, PI)
	else:
		world_velocity = Vector3.ZERO
		yaw_delta = 0.0


func deck_transform() -> Transform3D:
	return global_transform


func contains_point(p_world: Vector3, margin_m := 0.7) -> bool:
	var l := (global_transform.affine_inverse() * p_world) / U
	var h := hull_half_m if hull_half_m.x > 0.1 else deck_half_m
	if absf(l.x) > h.x + margin_m:
		return false
	if absf(l.z) > h.y + margin_m:
		return false
	return l.y >= -2.4 and l.y <= 2.2


func near_point(p_world: Vector3, above_m: float, lateral_m: float) -> bool:
	var l := (global_transform.affine_inverse() * p_world) / U
	var h := hull_half_m if hull_half_m.x > 0.1 else deck_half_m
	if absf(l.x) > h.x + lateral_m:
		return false
	if absf(l.z) > h.y + lateral_m:
		return false
	return l.y >= -3.0 and l.y <= above_m


func local_to_world(local_m: Vector3) -> Vector3:
	return global_transform * (local_m * U)


func set_engine(power: float) -> void:
	engine_power = clampf(power, 0.0, 1.0)
	if vehicle != null and vehicle.has_method("set_engine"):
		vehicle.call("set_engine", engine_power)
	if vehicle != null:
		var em = vehicle.get("_emissive")
		if em is ShaderMaterial:
			em.set_shader_parameter("engine", engine_power)


func set_headlight_beam_strength(strength: float) -> void:
	if vehicle == null:
		return
	if _headlight_beam_mat == null:
		if is_equal_approx(strength, 1.0):
			return
		_headlight_beams = vehicle.find_children("HeadlightBeam_*", "MeshInstance3D", false, false)
		if _headlight_beams.is_empty():
			return
		_headlight_beam_mat = _headlight_beams[0].material_override.duplicate()
		for beam in _headlight_beams:
			beam.material_override = _headlight_beam_mat
	_headlight_beam_mat.set_shader_parameter("intensity", strength)
	for beam in _headlight_beams:
		beam.visible = strength > 0.001


func set_lod(level: int) -> void:
	var lv := clampi(level, 0, 1)
	if _cur_lod == lv:
		return
	_cur_lod = lv
	if vehicle != null and vehicle.has_method("set_lod"):
		vehicle.call("set_lod", lv)
		# Police/truck set_lod(0) re-enables shadow casting & SpotLight3D searchlights;
		# keep heavy FX stripped as configured in configure().
		_strip_heavy_fx(vehicle)
	if _marker != null and not _vis_culled:
		_marker.visible = lv <= 0


func set_visual_culled(culled: bool) -> void:
	if _vis_culled == culled:
		return
	_vis_culled = culled
	if vehicle != null and is_instance_valid(vehicle):
		vehicle.visible = not culled
	if _marker != null and is_instance_valid(_marker):
		_marker.visible = (not culled) and (_cur_lod <= 0)
	if _beacon != null and is_instance_valid(_beacon):
		_beacon.visible = (not culled) and boarding


func _batch_vehicle_static_meshes() -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	if vehicle_kind == "police_car":
		# Batch VehicleFactory static hull MeshInstance3Ds by exact Material (preserving HeadlightBeam_* & siren mats).
		var list: Array[MeshInstance3D] = []
		for ch in vehicle.get_children():
			if ch is MeshInstance3D:
				var mi := ch as MeshInstance3D
				if not mi.visible or mi.get_child_count() > 0 or mi.get_script() != null:
					continue
				if String(mi.name).begins_with("HeadlightBeam_"):
					continue
				if mi.mesh != null and mi.mesh.get_surface_count() == 1:
					list.append(mi)
		_merge_vehicle_mesh_list(vehicle, list, "VehBatch")
	elif vehicle_kind == "truck":
		# Batch truck._main_meshes and truck._detail_meshes separately so set_lod() keeps working identically.
		var main_arr: Variant = vehicle.get("_main_meshes")
		if main_arr is Array and (main_arr as Array).size() >= 2:
			var new_main := _merge_vehicle_mesh_list(vehicle, main_arr as Array, "TruckMainBatch")
			if not new_main.is_empty():
				vehicle.set("_main_meshes", new_main)
		var det_arr: Variant = vehicle.get("_detail_meshes")
		if det_arr is Array and (det_arr as Array).size() >= 2:
			var new_det := _merge_vehicle_mesh_list(vehicle, det_arr as Array, "TruckDetBatch")
			if not new_det.is_empty():
				vehicle.set("_detail_meshes", new_det)


func _rel_xf_to(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _merge_vehicle_mesh_list(root: Node3D, items: Array, prefix: String) -> Array:
	var groups := {}
	var kept: Array = []
	for item in items:
		if not (item is MeshInstance3D) or not is_instance_valid(item):
			continue
		var mi := item as MeshInstance3D
		if not root.is_ancestor_of(mi) or mi.get_child_count() > 0 or mi.get_script() != null \
				or mi.mesh == null or mi.mesh.get_surface_count() != 1 or mi.material_overlay != null:
			kept.append(mi)
			continue
		var mesh := mi.mesh
		var fmt := 0
		if mesh is ArrayMesh:
			if (mesh as ArrayMesh).surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
				kept.append(mi)
				continue
			fmt = (mesh as ArrayMesh).surface_get_format(0)
		elif not (mesh is PrimitiveMesh):
			kept.append(mi)
			continue
		var mat: Material = mi.material_override
		if mat == null:
			mat = mi.get_active_material(0)
		var key := "%d|%d|%d|%d" % [mat.get_instance_id() if mat != null else 0, mi.layers, mi.gi_mode, fmt]
		if not groups.has(key):
			groups[key] = {"mat": mat, "ref": mi, "list": []}
		(groups[key]["list"] as Array).append(mi)
	for key in groups:
		var g: Dictionary = groups[key]
		var list: Array = g["list"]
		if list.size() < 2:
			kept.append(list[0])
			continue
		var ref: MeshInstance3D = g["ref"]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for it in list:
			var smi := it as MeshInstance3D
			st.append_from(smi.mesh, 0, _rel_xf_to(smi, root))
		var am: ArrayMesh = st.commit()
		if am == null or am.get_surface_count() == 0:
			kept.append_array(list)
			continue
		var out := MeshInstance3D.new()
		out.name = prefix
		out.mesh = am
		out.material_override = g["mat"]
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		out.layers = ref.layers
		out.visible = ref.visible
		root.add_child(out)
		kept.append(out)
		for it in list:
			var smi := it as MeshInstance3D
			if is_instance_valid(smi):
				smi.visible = false
				smi.queue_free()
	return kept


func _strip_heavy_fx(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(node as MeshInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	elif node is OmniLight3D or node is SpotLight3D:
		(node as Light3D).visible = false
	for ch in node.get_children():
		_strip_heavy_fx(ch)


func set_alert_color(c: Color) -> void:
	alert_color = c
	if vehicle != null and vehicle.has_method("set_alert_color"):
		vehicle.call("set_alert_color", c)
	var am = vehicle.get("_alert_mat") if vehicle != null else null
	if am is ShaderMaterial:
		am.set_shader_parameter("color_a", c)
		am.set_shader_parameter("color_b", c)
		am.set_shader_parameter("dual", 0.0)


func set_boarding(on: bool) -> void:
	boarding = on
	if _marker_mat != null:
		_marker_mat.set_shader_parameter("boarding", 1.0 if on else 0.0)
	if _beacon != null:
		_beacon.visible = on
	if on:
		set_engine(0.92)


func apply_marker_palette() -> void:
	var c: Color = MARKER_PALETTE[absi(car_id.hash()) % MARKER_PALETTE.size()]
	if vehicle_kind == "police":
		c = Color(0.72, 0.86, 1.0)
	if car_id == "target" or is_target:
		c = Color(0.05, 0.35, 1.0)
	marker_color = c
	if _marker_mat != null:
		_marker_mat.set_shader_parameter("glow", c)
	if _beacon_mat != null:
		_beacon_mat.set_shader_parameter("glow", c)


func set_target(on: bool) -> void:
	is_target = on
	if on:
		marker_color = Color(0.05, 0.35, 1.0)
		if _marker_mat != null:
			_marker_mat.set_shader_parameter("glow", marker_color)
		if _beacon_mat != null:
			_beacon_mat.set_shader_parameter("glow", marker_color)
	else:
		apply_marker_palette()
	if _target_arrow != null:
		_target_arrow.visible = on


static var _shader_cache: Dictionary = {}


func _shader(key: String, code: String) -> Shader:
	var cached: Variant = _shader_cache.get(key)
	if cached is Shader:
		return cached as Shader
	var sh := Shader.new()
	sh.code = code
	_shader_cache[key] = sh
	return sh
