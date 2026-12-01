extends Node

const Style := preload("res://ui/turn_style.gd")
const Market := preload("res://warehouse/src/arena/warehouse_arena.gd")
const RecallGrade := preload("res://warehouse/src/arena/warehouse_recall.gdshader")
const U := Market.U
const ENTRY := Vector3(-5.38, 0, 12.0)
const AT_CRATE := Vector3(-9.72, 0, 9.23)
const FACE_START := -2.35
const ORBIT_START := -1.74
const ORBIT_END := 0.50
const WALK_START := 0.92
const WALK_END := 3.88
const CAMERA_MOVE_START := 1.60
const CAMERA_MOVE_END := 3.15
const TAKE_TIME := 5.62
const CUT_TIME := 6.84
const IGNITION_START := 7.22
const IGNITION_END := 8.40
const ENTRY_IMPACT := 8.48
const COMBAT_READY := 13.95
const TRAY_RISE := 0.28
const OPEN_START := 4.46
const OPEN_END := 5.23

var time := 0.0
var _rig: Node3D
var _cam: GameCam
var _hud: CanvasLayer
var _hud_visible := true
var _shot: Camera3D
var _overlay: CanvasLayer
var _fade: ColorRect
var _memory_grade: ColorRect
var _face_light: OmniLight3D
var _memory_chime := false
var _lid: Node3D
var _latch: Node3D
var _brace_at := Vector3.ZERO
var _parcel: Node3D
var _tray: Node3D
var _tray_y := 0.0
var _rest := Transform3D.IDENTITY
var _weapon: Node3D
var _blade_surfaces: Dictionary = {}
var _light_energy := 0.0
var _ignition_played := false
var _is_first := false
var _pose_dt := 0.0
var _hand_targets: Array[Vector3] = []
var _elbow_poles: Array[Vector3] = []
var _grip_frames: Array[Basis] = []
var _hand_started := [false, false]


func setup(arena: Dictionary, rig: Node3D, camera: GameCam, hud: CanvasLayer) -> void:
	_rig = rig
	_cam = camera
	_hud = hud
	_weapon = rig.weapon_root
	_parcel = arena["parcel_sword"]
	_lid = arena["parcel_lid"]
	_latch = arena["parcel_latch"]
	_brace_at = (_latch.global_position / U + Vector3(0.97, 0.00, -0.09)) * U
	_tray = arena["parcel_tray"]
	_tray_y = _tray.position.y
	_register_energy_surfaces()
	_copy_hilt()
	_parcel.rotation.z = PI * 0.5
	_parcel.scale = _weapon.global_basis.get_scale()
	_rest = _parcel.global_transform

	_shot = Camera3D.new()
	_shot.name = "RecallCamera"
	_shot.near = _cam.camera.near
	_shot.cull_mask = _cam.camera.cull_mask
	add_child(_shot)
	_face_light = OmniLight3D.new()
	_face_light.light_color = Color("#bddfff")
	_face_light.omni_range = 4.4 * U
	_shot.add_child(_face_light)
	_overlay = CanvasLayer.new()
	_overlay.layer = 26
	add_child(_overlay)
	_memory_grade = ColorRect.new()
	_memory_grade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_memory_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade := ShaderMaterial.new()
	grade.shader = RecallGrade
	_memory_grade.material = grade
	_overlay.add_child(_memory_grade)
	_fade = ColorRect.new()
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_fade)


func begin() -> void:
	time = FACE_START
	_memory_chime = false
	_is_first = false
	_ignition_played = false
	_hand_targets.clear()
	_elbow_poles.clear()
	_hand_targets.resize(2)
	_elbow_poles.resize(2)
	_grip_frames.resize(2)
	_hand_started.fill(false)
	_rig.reset_demo(ENTRY * U, -0.18)
	P.set_value("cam.mode", "third")
	_cam.set_first_person(false)
	_hud_visible = is_instance_valid(_hud) and _hud.visible
	if is_instance_valid(_hud):
		_hud.hide()
	_lid.rotation.x = 0.0
	_parcel.show()
	_weapon.hide()
	_set_blade_power(0.0)
	_fade.color = Style.RECALL_DARK
	_overlay.show()
	_step_actor(0.0)
	_step_camera()
	_shot.make_current()


func finish() -> void:
	if _weapon == null:
		return
	_lid.rotation.x = -1.71
	_tray.position.y = _tray_y + TRAY_RISE * U
	_parcel.hide()
	_weapon.show()
	_set_blade_power(1.0)
	_overlay.hide()
	_face_light.hide()
	if is_instance_valid(_hud):
		_hud.visible = _hud_visible
	P.set_value("cam.mode", "first")
	_cam.set_first_person(true)
	_cam.camera.make_current()


func step(dt: float) -> void:
	time = minf(time + dt, COMBAT_READY)
	_step_actor(dt)
	_step_camera()
	if not _memory_chime and time >= -2.04:
		_memory_chime = true
		Snd.play_at("chime", _rig.head.global_position, {"gain": 0.23, "rate": 0.60})
	if time >= IGNITION_START and not _ignition_played:
		_ignition_played = true
		Snd.play_at("ping", _weapon.global_position, {"gain": 0.60, "rate": 0.74})
	_set_blade_power(smoothstep(IGNITION_START, IGNITION_END, time))


func _feet_at(t: float) -> Vector3:
	var approach := smoothstep(WALK_START, WALK_END, t)
	var retreat := smoothstep(7.98, 9.62, t)
	return ENTRY.lerp(AT_CRATE, approach).lerp(Market.COMBAT_SPAWN, retreat) * U


func _step_actor(dt: float) -> void:
	_pose_dt = dt
	var feet := _feet_at(time)
	var heading := lerpf(-0.18, 1.00, smoothstep(0.52, 1.57, time))
	heading = lerpf(heading, -0.018, smoothstep(3.18, 4.08, time))
	heading = lerpf(heading, Market.COMBAT_YAW, smoothstep(8.04, 9.80, time))
	_rig.move_command = (feet - _feet_at(time - dt)) / dt if dt > 0.0 else Vector3.ZERO
	_rig.facing_override = true
	_rig.facing_heading = heading
	_rig.advance(dt)
	_rig.global_position = feet
	_rig.head.rotation.x += 0.18 * (1.0 - smoothstep(-2.26, -1.50, time))
	_rig.head.rotation.y += 0.25 * smoothstep(-0.16, 0.63, time) * (1.0 - smoothstep(0.92, 1.75, time))

	var lean := smoothstep(3.84, 4.78, time) * (1.0 - smoothstep(TAKE_TIME + 0.13, 6.66, time))
	_rig.body.position += Vector3(0, -0.10, -0.25) * lean
	_rig.torso.rotation.x -= 0.21 * lean
	_rig.torso.rotation.y += 0.075 * smoothstep(3.9, OPEN_START, time) * (1.0 - smoothstep(4.88, 5.24, time))
	_rig.head.rotation.x += 0.33 * lean
	if lean > 0.0:
		_rig._update_legs(dt, 0.0)

	_lid.rotation.x = -1.71 * smoothstep(OPEN_START, OPEN_END, time)
	_tray.position.y = _tray_y + TRAY_RISE * U * smoothstep(4.91, 5.49, time)
	var settle := smoothstep(TAKE_TIME, 6.70, time) * (1.0 - smoothstep(8.42, 9.78, time))
	var ready := _hold_transform(settle)
	if time < TAKE_TIME:
		_empty_hands(lean)
		_rig.sync_replay_pose()
		return
	var lift := smoothstep(TAKE_TIME, 6.67, time)
	var carried := _parcel.global_transform.interpolate_with(ready, lift)
	carried.origin += Vector3.UP * (0.14 * U * sin(PI * lift))
	_weapon.global_transform = carried
	# The sword stays in the right hand as it leaves the cradle. The left hand joins after the lift.
	_place_hand(0, _weapon.to_global(Vector3.DOWN * _rig.GRIP), carried.basis, _reach_over_rim())
	var left_join := smoothstep(6.14, 6.75, time)
	var left := _free_hand(1).lerp(_weapon.to_global(Vector3.UP * _rig.GRIP), left_join)
	var relaxed := _rig.global_basis.orthonormalized()
	_place_hand(1, left, relaxed.slerp(carried.basis.orthonormalized(), left_join))
	_parcel.hide()
	_weapon.show()
	_rig.sync_replay_pose()


func _hold_transform(inspect: float) -> Transform3D:
	var grip := Vector3(lerpf(0.18, 0.22, inspect), lerpf(0.15, 0.28, inspect),
		lerpf(-0.40, -0.47, inspect))
	var tilt := Vector3(lerpf(-1.222, -0.61, inspect), 0.0, lerpf(0.08, -0.22, inspect))
	return _rig.torso.global_transform * Transform3D(Basis.from_euler(tilt).scaled(_weapon.scale), grip)


func _free_hand(i: int) -> Vector3:
	var side := 1.0 if i == 0 else -1.0
	var arm: Dictionary = _rig.arms[i]
	var shoulder: Node3D = arm.shoulder
	var swing: float = sin(_rig.gait_phase * TAU) * minf(_rig.speed / (1.85 * U), 1.0)
	var reach: float = arm.upper + arm.fore
	return _rig.torso.to_global(shoulder.position + Vector3(side * 0.040, -reach * 0.963,
		-0.072 + side * 0.11 * swing))


func _empty_hands(lean: float) -> void:
	var body_frame := _rig.global_basis.orthonormalized()
	var right := _free_hand(0)
	var left := _free_hand(1)
	var grip_in := smoothstep(3.89, OPEN_START, time)
	var release := smoothstep(4.73, 5.50, time)
	var contact := grip_in * (1.0 - release)
	var handle_frame := _latch.global_basis.orthonormalized()
	var grasp_frame := Basis(handle_frame.z, handle_frame.x, handle_frame.y)
	var hand_at := _latch.global_position + handle_frame.z * (0.042 * U)
	var leaving := _rig.global_basis.x * (-0.13 * U * sin(PI * release))
	left = left.lerp(hand_at, contact) + leaving
	_place_hand(1, left, body_frame.slerp(grasp_frame, contact), contact * 0.74)
	var brace := smoothstep(3.86, 4.42, time)
	right = right.lerp(_brace_at, brace)
	var reach := smoothstep(4.94, TAKE_TIME, time)
	var dock_grip: Vector3 = _parcel.to_global(Vector3.DOWN * _rig.GRIP)
	var above := dock_grip + Vector3.UP * (0.15 * U)
	var raised_hand := Vector3(_brace_at.x + 0.13 * U, above.y, _brace_at.z + 0.13 * U)
	right = right.lerp(raised_hand, smoothstep(4.86, 5.16, time))
	right = right.lerp(above, smoothstep(5.16, 5.50, time))
	right = right.lerp(dock_grip, smoothstep(5.48, TAKE_TIME, time))
	_place_hand(0, right, body_frame.slerp(_rest.basis.orthonormalized(), reach * lean), _reach_over_rim())


func _reach_over_rim() -> float:
	return smoothstep(4.92, 5.23, time) * (1.0 - smoothstep(6.10, 6.49, time))


func _place_hand(i: int, at: Vector3, grip_frame: Basis, elbow_raise := 0.0) -> void:
	var torso: Node3D = _rig.torso
	var arm: Dictionary = _rig.arms[i]
	var shoulder: Node3D = arm.shoulder
	var local_grip := (torso.global_basis.orthonormalized().inverse() * grip_frame.orthonormalized()).orthonormalized()
	var local_target := torso.to_local(at)
	var side: float = arm.side
	var relaxed := Vector3(side * 0.23, 0.0, 0.91)
	var gripping := smoothstep(3.70, 4.55, time)
	var reach_pole := Vector3(0.95, -0.85, -0.25) if i == 0 else Vector3(-0.95, -0.55, -0.30)
	relaxed = relaxed.lerp(reach_pole, gripping)
	var raised := Vector3(0.94, 1.0, 0.55) if i == 0 else Vector3(-0.92, 0.48, 0.38)
	var pole := relaxed.lerp(raised, elbow_raise)
	if not _hand_started[i]:
		_hand_targets[i] = local_target
		_elbow_poles[i] = pole.normalized()
		_grip_frames[i] = local_grip
		_hand_started[i] = true
	var target := _hand_targets[i].move_toward(local_target, 4.4 * _pose_dt)
	var direction := (target - shoulder.position).normalized()
	var desired := pole.slide(direction)
	var previous := _elbow_poles[i].slide(direction).normalized()
	if previous.is_zero_approx():
		previous = relaxed.slide(direction).normalized()
	if desired.length_squared() > 0.008:
		var angle := previous.signed_angle_to(desired.normalized(), direction)
		previous = previous.rotated(direction, clampf(angle, -7.0 * _pose_dt, 7.0 * _pose_dt))
	var wrist := _grip_frames[i].get_rotation_quaternion()
	var requested := local_grip.get_rotation_quaternion()
	var turn := wrist.angle_to(requested)
	var blend := minf(1.0, 9.0 * _pose_dt / maxf(0.001, turn))
	var blended := Basis(wrist.slerp(requested, blend)).orthonormalized()
	var upper: float = arm.upper
	var fore: float = arm.fore
	var length := clampf(target.distance_to(shoulder.position), 0.10, upper + fore - 0.016)
	var elbow_along := (upper * upper - fore * fore + length * length) / (2.0 * length)
	var elbow_offset := sqrt(maxf(0.0, upper * upper - elbow_along * elbow_along))
	var elbow := shoulder.position + direction * elbow_along + previous * elbow_offset
	# The fingers point along the forearm when unoccupied; blend to the local grip only near contact.
	var forearm_y := (elbow - (shoulder.position + direction * length)).normalized()
	var forearm_x := Vector3.RIGHT.slide(forearm_y).normalized()
	var neutral := Basis(forearm_x, forearm_y, forearm_x.cross(forearm_y).normalized())
	var hold := smoothstep(3.81 if i == 0 else 3.89, 4.37 if i == 0 else OPEN_START, time)
	hold *= 1.0 - smoothstep(4.82, 5.46, time) if i == 1 else 1.0
	if i == 1:
		hold = maxf(hold, smoothstep(6.14, 6.75, time))
	var wrist_pose := neutral.slerp(blended, hold)
	_rig._apply_arm(arm, target, length, elbow, wrist_pose.y, wrist_pose.x)
	_hand_targets[i] = target
	_elbow_poles[i] = previous
	_grip_frames[i] = blended


func _step_camera() -> void:
	if time < CUT_TIME:
		if _cam.first_person:
			P.set_value("cam.mode", "third")
			_cam.set_first_person(false)
		var orbit := smoothstep(ORBIT_START, ORBIT_END, time)
		var camera_move := smoothstep(CAMERA_MOVE_START, CAMERA_MOVE_END, time)
		var head: Vector3 = _rig.head.global_position
		var angle := 3.06 * orbit
		var distance := lerpf(0.77, 3.25, orbit)
		var path := Basis(Vector3.UP, -0.18) * Vector3(sin(angle) * distance,
			lerpf(head.y / U + 0.03, 2.30, orbit), -cos(angle) * distance)
		# These are fixed compositions. The actor can turn and lean within each frame.
		var crate_at := (AT_CRATE + Vector3(4.05, 2.42, 2.18)) * U
		var at := ((ENTRY + path) * U).lerp(crate_at, camera_move)
		var walk_focus := (ENTRY + Vector3(-0.78, 1.28, -0.46)) * U
		var crate_focus := ((AT_CRATE + Vector3.UP * 1.30) * U).lerp(_rest.origin, 0.44)
		var focus := (head + Vector3.DOWN * 0.055 * U).lerp(walk_focus, orbit)
		focus = focus.lerp(crate_focus, camera_move)
		_shot.global_transform = Transform3D(Basis.IDENTITY, at).looking_at(focus)
		_shot.fov = lerpf(39.0, lerpf(60.0, 48.0, camera_move), orbit)
		var recollection := 1.0 - smoothstep(-1.43, 0.87, time)
		_memory_grade.visible = recollection > 0.0
		_memory_grade.material.set_shader_parameter("strength", recollection)
		_face_light.light_energy = 1.12 * (1.0 - smoothstep(-1.42, -0.58, time))
		_face_light.visible = _face_light.light_energy > 0.0
		_fade.color = Color(Style.RECALL_DARK, 1.0 - smoothstep(FACE_START + 0.06, -1.71, time))
		return
	if not _is_first or not _cam.first_person:
		_is_first = true
		P.set_value("cam.mode", "first")
		_cam.set_first_person(true)
		_cam.camera.make_current()
	var face_door := smoothstep(8.02, 9.78, time)
	_cam.yaw = lerpf(-0.06, Market.COMBAT_YAW, face_door)
	_cam.pitch = lerpf(-0.27, -0.065, face_door)
	_cam.step(0.0, {})
	var impact := (time - ENTRY_IMPACT) / 0.33
	if impact > 0.0 and impact < 1.0:
		var weight := smoothstep(0.0, 0.11, impact) * (1.0 - smoothstep(0.10, 1.0, impact))
		weight *= P.getf("cam.shake_scale")
		var camera := _cam.camera
		camera.position += camera.basis * Vector3(0.018 * sin(TAU * impact * 2.0),
			-0.048 * cos(TAU * impact * 2.55), 0.008) * U * weight
		camera.rotate_object_local(Vector3.BACK, 0.023 * sin(TAU * impact * 2.0) * weight)


func _register_energy_surfaces() -> void:
	var spin: Node3D = _rig.weapon_spin
	for child in spin.get_children():
		if child is not MeshInstance3D:
			continue
		var extent: Vector3 = child.get_aabb().size
		# The long mesh layers use the same extension as Cargo Hold 02.
		var guard: bool = absf(child.position.x) > 0.15 and absf(child.rotation.z) > 1.5 and extent.y > 0.05
		if extent.y > 0.8 or guard:
			_blade_surfaces[child] = {"scale": child.scale, "guard": guard}
	_light_energy = _rig.weapon_light.light_energy


func _copy_hilt() -> void:
	var to_local := _weapon.global_transform.affine_inverse()
	for child in _rig.weapon_spin.get_children():
		if child is not MeshInstance3D or child.mesh == null or _blade_surfaces.has(child):
			continue
		var copy := MeshInstance3D.new()
		copy.mesh = child.mesh
		copy.material_override = child.material_override
		for i in child.mesh.get_surface_count():
			copy.set_surface_override_material(i, child.get_surface_override_material(i))
		copy.transform = to_local * child.global_transform
		_parcel.add_child(copy)


func _set_blade_power(power: float) -> void:
	for mesh: MeshInstance3D in _blade_surfaces:
		var part: Dictionary = _blade_surfaces[mesh]
		var length := smoothstep(0.08, 0.65, power) if part.guard else power
		var full: Vector3 = part.scale
		mesh.visible = length > 0.001
		mesh.scale = Vector3(full.x, full.y * maxf(0.001, length), full.z)
	_rig.weapon_light.light_energy = _light_energy * power
