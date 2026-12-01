extends SceneTree
## Headless acceptance check for the first-person body visibility pass.
##
##   godot --headless --path main --script res://tools/qa_fp_body_check.gd
##
## Verifies that entering FPS hides only the head/hair/high neck rings, keeps
## the torso, pauldrons, arms and lower body, adds the neck seal cap, and that
## leaving/entering FPS restores the same visibility set (no one-way state).

var _fails := 0
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _ok(cond: bool, label: String, detail := "") -> void:
	_checks += 1
	if cond:
		print("PASS  ", label, "  ", detail)
	else:
		_fails += 1
		print("FAIL  ", label, "  ", detail)


func _run() -> void:
	var Rig = load("res://runtime/characters/vesper/design/integration/campaign_rig.gd")
	var rig = Rig.new()
	rig.name = "FpBodyRig"
	get_root().add_child(rig)
	for i in 8:
		await process_frame

	var torso: Node3D = rig.torso
	var head: Node3D = rig.head
	var hair: Node3D = rig.hair
	var lower: Node3D = rig.lower_body
	var arms: Array = rig.arms
	_ok(torso != null and head != null and lower != null, "rig built")
	_ok(arms.size() == 2, "two arms built")

	# Baseline visibility before FPS.
	var baseline := {}
	for c in torso.get_children():
		if c is MeshInstance3D:
			baseline[c] = (c as MeshInstance3D).visible

	rig.call("set_body_hidden", true)
	await process_frame
	var cap := torso.get_node_or_null("FpNeckSealCap") as MeshInstance3D

	_ok(head != null and not head.is_visible_in_tree(), "FPS hides head")
	_ok(hair == null or not hair.is_visible_in_tree(), "FPS hides hair")
	_ok(torso.is_visible_in_tree(), "FPS keeps torso")
	_ok(lower.is_visible_in_tree(), "FPS keeps lower body")
	_ok((torso.get_node("TorsoCuirassWhite") as MeshInstance3D).is_visible_in_tree(),
		"FPS keeps torso cuirass")
	_ok((arms[0]["shoulder"] as Node3D).is_visible_in_tree(), "FPS keeps right arm")
	_ok((arms[1]["shoulder"] as Node3D).is_visible_in_tree(), "FPS keeps left arm")
	var pauldrons: Array = rig.pauldrons
	_ok(pauldrons.size() == 2 and (pauldrons[0] as Node3D).is_visible_in_tree()
			and (pauldrons[1] as Node3D).is_visible_in_tree(),
		"FPS keeps both pauldrons (they cover the arm-root caps)")
	_ok(cap != null and cap.is_visible_in_tree(), "FPS adds a visible neck seal cap")
	_ok(cap != null and cap.mesh != null, "neck seal cap has a mesh")
	if cap != null:
		var cap_aabb: AABB = cap.global_transform * cap.get_aabb()
		_ok(cap_aabb.size.x > 0.05 and cap_aabb.size.y > 0.005 and cap_aabb.size.z > 0.05,
			"neck seal cap has real size", str(cap_aabb.size))

	# High neck rings must be hidden, chest/waist shells must stay.
	var hidden_high := 0
	var hidden_low := 0
	for c in torso.get_children():
		if not (c is MeshInstance3D) or c == cap:
			continue
		var mi := c as MeshInstance3D
		var y_min := mi.position.y + mi.get_aabb().position.y
		if y_min >= 0.48:
			if not mi.visible:
				hidden_high += 1
			else:
				_hidden_note("high torso mesh still visible", mi)
		else:
			if mi.visible:
				hidden_low += 1
	_ok(hidden_high > 0, "FPS hides high neck/collar meshes", str(hidden_high))
	_ok(hidden_low > 0, "FPS keeps chest/waist meshes", str(hidden_low))

	# Leaving FPS must restore exactly the baseline direct torso meshes.
	rig.call("set_body_hidden", false)
	await process_frame
	_ok(head.is_visible_in_tree(), "exiting FPS restores head")
	_ok(hair == null or hair.is_visible_in_tree(), "exiting FPS restores hair")
	_ok(cap == null or not cap.is_visible_in_tree(), "exiting FPS hides the seal cap")
	var restored := 0
	var mismatched := 0
	for c in baseline:
		if not is_instance_valid(c):
			continue
		if (c as MeshInstance3D).visible == bool(baseline[c]):
			restored += 1
		else:
			mismatched += 1
	_ok(mismatched == 0, "exiting FPS restores torso mesh visibility", "%d/%d" % [
		restored, baseline.size()])

	# Re-entering must not be a one-way no-op.
	rig.call("set_body_hidden", true)
	await process_frame
	_ok(not head.is_visible_in_tree(), "re-entering FPS hides head again")
	_ok(cap != null and cap.is_visible_in_tree(), "re-entering FPS shows the seal cap again")

	print("== fp body QA: %d checks, %d fail(s) ==" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


func _hidden_note(msg: String, mi: MeshInstance3D) -> void:
	_ok(false, msg, String(mi.name))
