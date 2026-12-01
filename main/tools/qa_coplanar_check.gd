extends SceneTree
## Static coplanar-overlap check for the cargo container shell.
##
##   godot --headless --path main --script res://tools/qa_coplanar_check.gd
##
## Builds the runtime container geometry (no rendering), extracts its raw
## triangles per material, and counts coplanar, same-facing triangle pairs that
## overlap with positive area and come from different materials. Those are the
## surfaces that can Z-fight on screen. The fixed container should report ~0
## cross-material coplanar overlaps at the frame/casting/shell joints.

const EPS_NORMAL := 0.9999
const EPS_PLANE := 0.0002
const MIN_AREA := 0.00001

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
	var Kit = load("res://runtime/levels/cargo/cargo_hold2/mesh_kit.gd")
	var Container = load("res://runtime/levels/cargo/cargo_hold2/container.gd")
	var kit = Kit.new()
	var keys := ["container_0", "container_1", "container_2", "orion_frame",
		"metal_dark", "metal", "tread", "track", "bare_steel", "cyan", "amber",
		"white", "paint", "safety_yellow"]
	for k in keys:
		kit.material(k, null)
	var c = Container.new(kit)
	c.container(Vector3.ZERO, "container_0", 0.0, Vector3(10.0, 5.5, 6.0), false)

	var per_key := {}
	var vmap: Dictionary = kit.get("_v")
	var imap: Dictionary = kit.get("_i")
	var total_tris := 0
	for k in keys:
		var verts: PackedVector3Array = vmap.get(k, PackedVector3Array())
		var idx: PackedInt32Array = imap.get(k, PackedInt32Array())
		if idx.size() < 3:
			continue
		var tris: Array = []
		for i in range(0, idx.size(), 3):
			var a: Vector3 = verts[idx[i]]
			var b: Vector3 = verts[idx[i + 1]]
			var cc: Vector3 = verts[idx[i + 2]]
			var n: Vector3 = (b - a).cross(cc - a)
			var area := n.length() * 0.5
			if area < 1e-7:
				continue
			n = n.normalized()
			tris.append({"a": a, "b": b, "c": cc, "n": n, "d": n.dot(a), "key": k})
		per_key[k] = tris
		total_tris += tris.size()
	print("container triangles: %d (materials: %d)" % [total_tris, per_key.size()])

	var hits := {}
	var samples: Array = []
	var klist: Array = per_key.keys()
	for i in klist.size():
		for j in range(i + 1, klist.size()):
			var ka: String = klist[i]
			var kb: String = klist[j]
			var ta: Array = per_key[ka]
			var tb: Array = per_key[kb]
			for a in ta:
				var aa: AABB = AABB(a["a"], Vector3.ZERO).expand(a["b"]).expand(a["c"])
				for b in tb:
					if a["n"].dot(b["n"]) < EPS_NORMAL:
						continue
					var d: float = abs(a["n"].dot(b["a"] - a["a"]))
					if d > EPS_PLANE:
						continue
					var bb: AABB = AABB(b["a"], Vector3.ZERO).expand(b["b"]).expand(b["c"])
					if not aa.grow(0.0005).intersects(bb):
						continue
					var area := _coplanar_overlap(a, b)
					if area <= MIN_AREA:
						continue
					var pair := "%s | %s" % [ka, kb]
					hits[pair] = int(hits.get(pair, 0)) + 1
					if samples.size() < 8:
						samples.append("%s area=%.6f a=%s b=%s" % [
							pair, area, str(a["a"]), str(b["a"])])

	var total := 0
	for pair in hits:
		total += int(hits[pair])
		print("  coplanar %s: %d pair(s)" % [pair, hits[pair]])
	for s in samples:
		print("    sample: ", s)

	# The fixed container must have no cross-material coplanar overlaps between
	# the shell, the horizontal frames and the corner castings.
	_ok(total == 0, "container has no cross-material coplanar overlaps", str(total))
	print("== coplanar QA: %d checks, %d fail(s) ==" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


func _coplanar_overlap(a: Dictionary, b: Dictionary) -> float:
	var n: Vector3 = a["n"]
	var u: Vector3 = n.cross(Vector3.UP)
	if u.length_squared() < 1e-6:
		u = n.cross(Vector3.RIGHT)
	u = u.normalized()
	var v: Vector3 = n.cross(u).normalized()
	var pa := PackedVector2Array([
		Vector2(u.dot(a["a"]), v.dot(a["a"])),
		Vector2(u.dot(a["b"]), v.dot(a["b"])),
		Vector2(u.dot(a["c"]), v.dot(a["c"])),
	])
	var pb := PackedVector2Array([
		Vector2(u.dot(b["a"]), v.dot(b["a"])),
		Vector2(u.dot(b["b"]), v.dot(b["b"])),
		Vector2(u.dot(b["c"]), v.dot(b["c"])),
	])
	var out: Array = Geometry2D.intersect_polygons(pa, pb)
	var area := 0.0
	for poly in out:
		var pts: PackedVector2Array = poly
		if pts.size() < 3:
			continue
		var a2 := 0.0
		for i in pts.size():
			var p: Vector2 = pts[i]
			var q: Vector2 = pts[(i + 1) % pts.size()]
			a2 += p.x * q.y - q.x * p.y
		area += abs(a2) * 0.5
	return area
