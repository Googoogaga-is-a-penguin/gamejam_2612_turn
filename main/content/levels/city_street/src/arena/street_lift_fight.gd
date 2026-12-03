extends RefCounted

const Lift := preload("res://city_street/src/arena/street_lift.gd")
const U := Lift.U
const CHARGE_AT := 3.78
const GUARD_AT := 4.35
const FIRE_AT := 4.58
const PHASE_START := 4.64
const PHANTOM_AT := Lift.STREET + Vector3(-0.56, 0.0, -0.52)

var parry_at := Vector3.ZERO
var parry_time := -1.0
var slash_at := -1.0
var _reforming := false
var _ready_to_strike := false
var _swing_sounded := false
var _combat_eye: Camera3D


func reset(host: Node3D) -> void:
	parry_at = Vector3.ZERO
	parry_time = -1.0
	slash_at = -1.0
	_reforming = false
	_ready_to_strike = false
	_swing_sounded = false
	if _combat_eye == null:
		_combat_eye = Camera3D.new()
		_combat_eye.name = "LiftCombatEye"
		host.add_child(_combat_eye)
	_combat_eye.fov = P.getf("cam.first_fov")


func prepare_pose(t: float, previous: float, player) -> void:
	var rig = player.rig
	if previous < GUARD_AT and t >= GUARD_AT:
		var target: Vector3 = rig.global_position + Vector3(-0.61, 1.94, -0.20) * U
		var blade_axis := Vector3(0.0, 0.93, -0.37).normalized()
		var plan: Dictionary = rig.plan_blade_intercept(target, blade_axis, Vector3.RIGHT,
			P.getf("parry.torso_turn"), FIRE_AT - GUARD_AT, P.getf("parry.plan_speed"), Vector3.UP)
		player._intercept_on = not plan.is_empty()
	var release_at := parry_time + 0.24 if parry_time >= 0.0 else FIRE_AT + 0.34
	if previous < release_at and t >= release_at:
		player._end_intercept()
		rig.guard = 0.0
	if _ready_to_strike and slash_at < 0.0 and not _swing_sounded and not rig.is_attacking:
		player._attack("spin", 0.0)


func turn_progress(t: float) -> float:
	var start := parry_time + 0.14 if parry_time >= 0.0 else FIRE_AT + 0.34
	return smoothstep(start, start + 0.82, t)


func fit_blade(rig, geometry: RefCounted, t: float) -> void:
	# Keep both hands on the hilt while pulling it in beside the lift doors and walls.
	var pose: Transform3D = rig.weapon_xf
	var axis := pose.basis.y.normalized()
	var span: Vector2 = rig.blade_span()
	var tip := pose * (Vector3.UP * span.y)
	var contact: Dictionary = geometry.raycast(pose.origin, tip, 0.065 * U)
	var withdrawal := 0.0
	if not contact.is_empty():
		withdrawal = tip.distance_to(contact.point) + 0.035 * U
	var age := t - parry_time
	var flinch := 0.0
	if parry_time >= 0.0:
		flinch = smoothstep(0.0, 0.055, age) * (1.0 - smoothstep(0.055, 0.22, age))
	if withdrawal > 0.0 or flinch > 0.0:
		pose.origin -= axis * minf(withdrawal, 0.43 * U)
		pose.origin += Vector3.RIGHT * (0.09 * U * flinch)
		rig.apply_terrain_blade(pose, Vector3.RIGHT * flinch)


func step(t: float, previous: float, dt: float, level, pursuit) -> void:
	_laser(t, previous, dt, level, pursuit.gunner)
	_phase(t, previous, dt, level, pursuit.phantom)


func _laser(t: float, previous: float, dt: float, level, gunner) -> void:
	if t < CHARGE_AT:
		return
	var rig = level.player.rig
	if previous < FIRE_AT:
		var span: Vector2 = rig.blade_span()
		var target: Vector3 = rig.weapon_xf * (Vector3.UP * lerpf(span.x, span.y, 0.47))
		var progress := smoothstep(CHARGE_AT, FIRE_AT, t)
		gunner._aim_at(target, 1.0 - exp(-12.0 * dt))
		gunner.rig.set_attack_charge(progress, false)
		gunner._update_charge_sound(progress, false)
		if t >= FIRE_AT:
			gunner._aim_at(target, 1.0)
			gunner.fire_light_bolt()
			gunner.rig.set_attack_charge(0.0, false)
			gunner.stop_charge_sound()
	if level.projectiles.items.is_empty():
		return
	var ctx: Dictionary = level.context()
	# The reflected bolt may hit the gunner. The remaining pursuit cast stays outside the fight.
	ctx["enemies"] = [gunner]
	ctx["archers"] = []
	var gameplay: Node = level.get_parent()
	var substeps := maxi(1, ceili(dt * 120.0))
	for i in substeps:
		for event: Dictionary in level.projectiles.step(dt / substeps, ctx):
			if event.kind == "parry":
				parry_time = t
				parry_at = event.pos
				rig.plan_blade_return(0.24)
			gameplay._on_projectile_event(event)


func _phase(t: float, previous: float, dt: float, level, phantom) -> void:
	if t < PHASE_START or slash_at >= 0.0:
		return
	var model = phantom.rig
	if previous < PHASE_START:
		var gap := Vector3(Lift.STREET.x - Lift.HALF_LENGTH, 1.31, 0.0) * U
		model.disperse_to(PHANTOM_AT * U, gap)
		Snd.play_at("ping", phantom.center(), {"gain": 0.45})
	model._process(dt)
	if not _reforming and level.lift_sealed() and model.field.state == model.field.State.FLYING:
		var toward_player: Vector3 = level.player.rig.global_position - PHANTOM_AT * U
		model.rig.global_rotation.y = atan2(toward_player.x, toward_player.z)
		model.reform()
		_reforming = true
	if _reforming and not _ready_to_strike:
		_ready_to_strike = model.field.sim_t >= model.field.ref_dur_est() - 0.10
	if not model.is_assembled():
		return
	var rig = level.player.rig
	if rig.in_hit_window() and not _swing_sounded:
		_swing_sounded = true
		Snd.play_at("swing_heavy", rig.weapon_xf * Vector3(0.0, 1.4, 0.0), {"gain": 1.0})
	if not rig.in_hit_window():
		return
	var gameplay: Node = level.get_parent()
	level.cam.yaw = rig.heading
	level.cam.pitch = -0.06
	_combat_eye.global_transform = level.cam.fp_transform()
	for event: Dictionary in Combat.player_swing(level.player, [phantom], level.cam, level.arena.walls,
			gameplay.replay, dt, _combat_eye):
		gameplay._on_combat_event(event)
		if event.kind == "kill":
			slash_at = t
