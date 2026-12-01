extends SceneTree
## Headless acceptance check for blade_scorch surface attachment.
##
##   godot --headless --path main --script res://tools/qa_scorch_check.gd
##
## Covers: translation-only dictionary surface, rotating dictionary surface
## (explicit visual_xf), Node3D surface, dead surface, and rebind to a new
## LevelGeometry with the same surface.

const BladeScorch = preload("res://core/blade_scorch.gd")
const LevelGeometry = preload("res://core/level_geometry.gd")

var _fails := 0
var _checks := 0
var _root: Node3D
var _scorch: Node3D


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
	_root = Node3D.new()
	_root.name = "ScorchQaRoot"
	get_root().add_child(_root)
	_scorch = BladeScorch.new()
	_root.add_child(_scorch)
	await process_frame

	var box := AABB(Vector3(0, 0, 0), Vector3(2, 2, 2))
	var geo = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0,
		"solids": [box],
	})
	var surf: Dictionary = _solid_at(geo, box)
	_ok(not surf.is_empty(), "solid surface registered", str(surf.get("aabb", AABB())))

	# 1) translation only: mark must move with the box and keep its local offset.
	var p := Vector3(0.6, 2.0, 0.4)
	_scorch.call("add_mark", p, Vector3.UP, Vector3.RIGHT, 0.4, 0.12, surf)
	var xf0: Transform3D = _instance(0)
	var offset := Vector3(3.0, 0.0, -1.5)
	var new_xf: Transform3D = (surf["xf"] as Transform3D)
	new_xf.origin += offset
	var moved = geo.translate_box(box, offset, new_xf)
	_ok(moved, "translate_box matched the solid")
	_scorch.call("sync_marks")
	var xf1: Transform3D = _instance(0)
	_ok(xf1.origin.is_equal_approx(xf0.origin + offset),
		"mark follows translated surface", "%s -> %s" % [str(xf0.origin), str(xf1.origin)])
	_ok(xf1.basis.is_equal_approx(xf0.basis), "translation preserves mark orientation")

	# 2) rotating surface (explicit visual_xf): mark must orbit the surface origin.
	var pivot: Vector3 = new_xf.origin
	var rot := Transform3D(Basis(Vector3.UP, PI * 0.5), pivot)
	var box2 := AABB(box.position + offset, box.size)
	_ok(geo.translate_box(box2, Vector3.ZERO, rot), "translate_box accepted visual_xf rotation")
	_scorch.call("sync_marks")
	var xf2: Transform3D = _instance(0)
	var expected := rot * (new_xf.affine_inverse() * xf1)
	_ok(xf2.origin.is_equal_approx(expected.origin),
		"mark follows rotated surface", "%s -> %s expected %s" % [
			str(xf1.origin), str(xf2.origin), str(expected.origin)])
	_ok(xf2.basis.orthonormalized().is_equal_approx(expected.basis.orthonormalized()),
		"mark rotates with surface")

	# 3) Node3D surface: follow a moving parent by global transform.
	var mover := Node3D.new()
	mover.name = "Mover"
	_root.add_child(mover)
	mover.global_position = Vector3(20, 1, 0)
	var mover_old := mover.global_transform
	_scorch.call("add_mark", Vector3(20.5, 1.0, 0.0), Vector3.UP, Vector3.RIGHT,
		0.4, 0.12, mover)
	var node0 := _instance(1)
	mover.global_position = Vector3(24, 2, -2)
	mover.rotate_y(PI * 0.5)
	_scorch.call("sync_marks")
	var node1 := _instance(1)
	var node_expected := mover.global_transform * mover_old.affine_inverse() * node0
	_ok(node1.origin.is_equal_approx(node_expected.origin),
		"mark follows Node3D surface", "%s -> %s expected %s" % [
			str(node0.origin), str(node1.origin), str(node_expected.origin)])

	# 4) Destroyed surface: mark must be hidden, not left floating.
	(surf as Dictionary)["alive"] = false
	_scorch.call("sync_marks")
	var dead := _mark(0)
	_ok(not bool(dead.get("alive", true)), "dead surface hides its mark", str(dead.get("alive")))

	# 5) Rebind to a rebuilt geometry with the same surface keeps the mark.
	var rebaked := AABB(Vector3(10, 0, 10), Vector3(2, 2, 2))
	var geo_old = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0,
		"solids": [rebaked],
	})
	var geo2 = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0,
		"solids": [rebaked],
	})
	var surf_old: Dictionary = _solid_at(geo_old, rebaked)
	_scorch.call("add_mark", Vector3(10.6, 2.0, 10.4), Vector3.UP, Vector3.RIGHT,
		0.4, 0.12, surf_old)
	var before_rebind := _instance(2)
	_scorch.call("rebind_geometry", geo2)
	_scorch.call("sync_marks")
	var after_rebind := _instance(2)
	_ok(after_rebind.origin.is_equal_approx(before_rebind.origin),
		"rebind keeps a mark on an unchanged rebuilt surface",
		"%s -> %s" % [str(before_rebind.origin), str(after_rebind.origin)])

	# 6) Warehouse freight integration: update_traffic() drives the surface with
	#    an explicit visual pose (rotation + translation) and the mark follows.
	var Freight = load("res://runtime/levels/warehouse/arena/warehouse_freight.gd")
	var curve := Curve3D.new()
	curve.bake_interval = 0.2
	curve.add_point(Vector3(-4, 0, 0), Vector3.ZERO, Vector3(4, 0, 0))
	curve.add_point(Vector3(0, 0, 4), Vector3(-4, 0, 0), Vector3.ZERO)
	curve.add_point(Vector3(4, 0, 0), Vector3.ZERO, Vector3(4, 0, 0))
	var body := Node3D.new()
	_root.add_child(body)
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 1
	mmi.multimesh = mm
	_root.add_child(mmi)
	var exhaust_mmi := MultiMeshInstance3D.new()
	var exhaust_mm := MultiMesh.new()
	exhaust_mm.transform_format = MultiMesh.TRANSFORM_3D
	exhaust_mm.instance_count = 1
	exhaust_mmi.multimesh = exhaust_mm
	_root.add_child(exhaust_mmi)
	var flight := {
		"route": curve, "cycle": 30.0, "phase": 0.0, "transfer": true,
		"lane_id": 0, "trim": 0.0, "solid": 0, "body": body, "exhaust_slot": 0,
	}
	var u: float = float(Freight.U)
	var flight_proxy: Vector3 = Freight.FLIGHT_PROXY
	var body_center: Vector3 = Freight.BODY_CENTER
	var pose_0: Transform3D = Freight._flight_pose(flight, 0.0)
	var center_0 := pose_0.origin + body_center * u
	var box_0 := AABB(center_0 - flight_proxy * u * 0.5, flight_proxy * u)
	var arena := {
		"cargo_traffic": [{"lanes": [flight], "batch": mmi}],
		"solids": [box_0],
		"solid_orientations": {box_0: pose_0.basis},
		"cargo_exhaust": exhaust_mmi,
		"breakable_freight": [],
	}
	var geo_freight = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0,
		"solids": [box_0],
		"solid_orientations": {box_0: pose_0.basis},
	})
	# First step establishes the decorative pose on the obstacle.
	Freight.update_traffic(arena, 0.01, geo_freight, 0.01)
	var pose_a: Transform3D = Freight._flight_pose(flight, 0.01)
	var center_a := pose_a.origin + body_center * u
	var box_a := AABB(center_a - flight_proxy * u * 0.5, flight_proxy * u)
	var surf_f: Dictionary = _first_solid(geo_freight)
	_ok(not surf_f.is_empty(), "freight solid registered")
	var pose_b: Transform3D = Freight._flight_pose(flight, 1.0)
	var mark_pt := box_a.get_center() + Vector3(0, box_a.size.y * 0.5, 0)
	_scorch.call("add_mark", mark_pt, Vector3.UP, Vector3.RIGHT, 0.4, 0.12, surf_f)
	var mark_before := _instance(3)
	var mark_local: Transform3D = (surf_f["xf"] as Transform3D).affine_inverse() * mark_before
	Freight.update_traffic(arena, 1.0, geo_freight, 0.99)
	_scorch.call("sync_marks")
	var mark_after := _instance(3)
	var mark_expected := pose_b * mark_local
	_ok(mark_after.origin.is_equal_approx(mark_expected.origin),
		"freight mark follows rotating carrier", "%s -> %s expected %s" % [
			str(mark_before.origin), str(mark_after.origin), str(mark_expected.origin)])

	# 5b) Rebuild must preserve a non-AABB visual frame (rotating carrier), so
	#     the mark keeps following the visual pose afterwards.
	var pose_box := AABB(Vector3(-2, 0, -2), Vector3(2, 2, 2))
	var pose_old := Transform3D(Basis(Vector3.UP, PI * 0.35), Vector3(1, 0.5, -1))
	var pose_new := Transform3D(Basis(Vector3.UP, PI * 0.75), Vector3(2, 0.5, 1))
	var geo_pose_old = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0, "solids": [pose_box],
	})
	geo_pose_old.translate_box(pose_box, Vector3.ZERO, pose_old)
	var surf_pose_old: Dictionary = _solid_at(geo_pose_old, pose_box)
	var pose_pt: Vector3 = pose_old * Vector3(0.5, 2.0, 0.3)
	var pose_n: Vector3 = pose_old.basis * Vector3.UP
	var pose_t: Vector3 = pose_old.basis * Vector3.RIGHT
	_scorch.call("add_mark", pose_pt, pose_n, pose_t, 0.4, 0.12, surf_pose_old)
	var pose_before := _instance(4)
	var geo_pose_new = LevelGeometry.build({
		"bounds": AABB(Vector3(-40, 0, -40), Vector3(80, 20, 80)),
		"floor_y": 0.0, "solids": [pose_box],
	})
	_scorch.call("rebind_geometry", geo_pose_new)
	var surf_pose_new: Dictionary = _solid_at(geo_pose_new, pose_box)
	geo_pose_new.translate_box(pose_box, Vector3.ZERO, pose_new)
	_scorch.call("sync_marks")
	var pose_after := _instance(4)
	var pose_expected := pose_new * pose_old.affine_inverse() * pose_before
	_ok(pose_after.origin.is_equal_approx(pose_expected.origin),
		"rebind preserves a rotating visual frame", "%s -> %s expected %s (new surf xf %s)" % [
			str(pose_before.origin), str(pose_after.origin), str(pose_expected.origin),
			str(surf_pose_new.get("xf", Transform3D.IDENTITY))])

	print("== scorch QA: %d checks, %d fail(s) ==" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


func _solid_at(geo, box: AABB) -> Dictionary:
	for o in geo.obstacles:
		if String(o["kind"]) == "solid":
			var a: AABB = o["aabb"]
			if a.position.is_equal_approx(box.position) and a.size.is_equal_approx(box.size):
				return o
	return {}


func _first_solid(geo) -> Dictionary:
	for o in geo.obstacles:
		if String(o["kind"]) == "solid":
			return o
	return {}


func _mark(i: int) -> Dictionary:
	var marks: Array = _scorch.get("_marks")
	return marks[i]


func _instance(i: int) -> Transform3D:
	var m: Dictionary = _mark(i)
	return m["xf"] as Transform3D
