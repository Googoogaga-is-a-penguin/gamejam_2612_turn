extends RefCounted
## Single-source-of-truth pure projectile kinematics, reflection, terrain/wall/hull collision,
## interceptor homing, pairwise clash, and unconditional AABB broadphase -> exact mesh fine hit.
## Shared by BOTH live `projectiles.gd` (all episodes) and lookahead `DetSimWorld` (worker thread).
## NOTE: Intentionally omits `class_name` so `prepare_game.py` staging never collides.

const SimRng = preload("res://core/sim_rng.gd")
const SimVisionCore = preload("res://core/sim_vision_core.gd")

const _EPS := 1e-6


## Quadratic intercept direction solver: returns unit direction from `origin` at `speed`
## to intercept a target at `target_pos` moving at `rel_target_vel`.
static func predict_intercept_dir(origin: Vector3, speed: float, target_pos: Vector3,
		rel_target_vel: Vector3) -> Vector3:
	var r := target_pos - origin
	var spd := maxf(speed, 1.0)
	var a := rel_target_vel.dot(rel_target_vel) - spd * spd
	var b := 2.0 * r.dot(rel_target_vel)
	var c := r.dot(r)
	var t := -1.0
	if absf(a) < 1e-4:
		if absf(b) > 1e-4:
			t = -c / b
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a)
			var t2 := (-b + sq) / (2.0 * a)
			if t1 > 0.0 and t2 > 0.0:
				t = minf(t1, t2)
			elif t1 > 0.0:
				t = t1
			elif t2 > 0.0:
				t = t2
	if t <= 0.0 or t > 4.0:
		t = clampf(r.length() / spd, 0.0, 2.0)
	var aim := target_pos + rel_target_vel * t
	var d := aim - origin
	if d.length_squared() < 1e-6:
		return r.normalized() if r.length_squared() > 1e-6 else Vector3.FORWARD
	return d.normalized()


## Update interceptor velocity toward target projectile; reports clash if within intercept gap.
static func update_interceptor_vel(it: Dictionary, target_pos: Vector3, target_vel: Vector3,
		use_host_vel: bool = true) -> Dictionary:
	var cur_p: Vector3 = it["pos"]
	var to_t := target_pos - cur_p
	var gap := to_t.length()
	if gap < maxf(float(it.get("radius", 0.16)) * 3.0, 0.9):
		var n := to_t / gap if gap > 1e-6 else Vector3.RIGHT
		return {"clash": true, "normal": n, "point": cur_p}
	if gap > 0.0001:
		if use_host_vel:
			var hvel: Vector3 = it.get("host_vel", Vector3.ZERO)
			var rsp := maxf(float(it.get("rel_speed", float(it.get("speed0", 40.0)))), 1.0)
			it["vel"] = hvel + (to_t / gap) * rsp
		else:
			it["vel"] = (to_t / gap) * maxf(float(it.get("speed0", 40.0)), 1.0)
	return {"clash": false}


## Galilean reference-frame homing for reflected player projectiles targeting moving/zero-G/hovercar enemies.
static func update_refl_homing_vel(it: Dictionary, target_pos: Vector3, target_vel: Vector3, dt: float,
		has_car_xf: bool = false, car_prev_xf: Transform3D = Transform3D.IDENTITY,
		car_curr_xf: Transform3D = Transform3D.IDENTITY) -> void:
	var cur_p: Vector3 = it["pos"]
	var p_carried := cur_p
	var carried_by_xf := false
	if has_car_xf:
		if not car_prev_xf.is_equal_approx(car_curr_xf):
			p_carried = (car_curr_xf * car_prev_xf.affine_inverse()) * cur_p
		carried_by_xf = true
	if not carried_by_xf:
		p_carried = cur_p + target_vel * dt
	var to_r := target_pos - p_carried
	var rdist := to_r.length()
	var rsp_r := maxf(float(it.get("refl_rel_speed", float(it.get("rel_speed0", 60.0)))), 30.0)
	if carried_by_xf and dt > 1e-5:
		var step_p: Vector3 = p_carried + ((to_r / rdist) * rsp_r * dt if rdist > 0.01 else Vector3.ZERO)
		it["vel"] = (step_p - cur_p) / dt
	elif rdist > 0.01:
		it["vel"] = target_vel + (to_r / rdist) * rsp_r
	else:
		it["vel"] = target_vel


## Advance projectile position and lifetime by `dt`. Returns true if alive, false if expired.
static func advance_projectile_motion(it: Dictionary, dt: float) -> bool:
	var prev: Vector3 = it["pos"]
	it["prev"] = prev
	var pos: Vector3 = prev + (it["vel"] as Vector3) * dt
	it["pos"] = pos
	var life := float(it.get("life", 4.5)) - dt
	it["life"] = life
	return life > 0.0


## Raycast against LevelGeometry (covers walls, floors, slopes, ramps, AND space_hull analytic hull).
static func check_terrain_geometry(level_geometry: RefCounted, prev: Vector3, pos: Vector3) -> Dictionary:
	if level_geometry == null or not level_geometry.has_method("raycast"):
		return {"hit": false}
	var terrain: Variant = level_geometry.call("raycast", prev, pos)
	if terrain is Dictionary and not (terrain as Dictionary).is_empty():
		return {"hit": true, "point": (terrain as Dictionary).get("point", pos)}
	return {"hit": false}


## Floor + 2D wall segment intersection check (accepts either live wall_segs Array[Dictionary] or packed walls_f32).
static func check_floor_and_walls_2d(prev: Vector3, pos: Vector3, floor_y: float,
		wall_segs: Array = [], walls_f32: PackedFloat32Array = PackedFloat32Array(),
		check_floor: bool = true) -> bool:
	if check_floor and pos.y < floor_y + 0.04:
		return true
	if walls_f32.size() >= 4:
		var n := walls_f32.size()
		var rx := pos.x - prev.x
		var rz := pos.z - prev.z
		for k in range(0, n - 3, 4):
			var px := walls_f32[k]
			var pz := walls_f32[k + 1]
			var sx := walls_f32[k + 2] - px
			var sz := walls_f32[k + 3] - pz
			var den := rx * sz - rz * sx
			if absf(den) < 1e-6:
				continue
			var qpx := px - prev.x
			var qpz := pz - prev.z
			var t := (qpx * sz - qpz * sx) / den
			var u := (qpx * rz - qpz * rx) / den
			if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
				return true
		return false
	if not wall_segs.is_empty():
		var p0 := Vector2(prev.x, prev.z)
		var p1 := Vector2(pos.x, pos.z)
		var r := p1 - p0
		for w in wall_segs:
			if not (w is Dictionary):
				continue
			var wd := w as Dictionary
			var a: Vector2 = wd["a"]
			var b: Vector2 = wd["b"]
			var s := b - a
			var den := r.x * s.y - r.y * s.x
			if absf(den) < 1e-6:
				continue
			var qp := a - p0
			var t := (qp.x * s.y - qp.y * s.x) / den
			var u := (qp.x * r.y - qp.y * r.x) / den
			if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
				return true
	return false


## Pure Galilean parry reflection calculation. Mutates `it` in-place (vel, speed0, rel_speed0,
## owner="player", life, causal_action_id, causal_kind, deflect_tick, refl_rel_speed).
static func compute_reflection(it: Dictionary, player_vel: Vector3, reflect_speed_mult: float,
		has_target: bool, target_center: Vector3, target_vel: Vector3, track_target: bool,
		act_id: int, deflect_tick: int) -> Dictionary:
	var v: Vector3 = it["vel"]
	var v_rel_in := v - player_vel
	var rel_base := maxf(v_rel_in.length(), float(it.get("rel_speed0", 0.0)))
	if rel_base < 0.1:
		rel_base = maxf(v.length(), 20.0)
	var rel_refl_speed := rel_base * reflect_speed_mult
	var cur_pos: Vector3 = it["pos"]
	if has_target:
		var to_t := target_center - cur_pos
		var refl_dir := to_t.normalized() if to_t.length_squared() > 1e-5 else (-v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v.normalized())
		it["vel"] = target_vel + refl_dir * rel_refl_speed
	else:
		var fallback_dir := -v_rel_in.normalized() if v_rel_in.length_squared() > 1e-5 else -v.normalized()
		it["vel"] = player_vel + fallback_dir * rel_refl_speed
	it["speed0"] = (it["vel"] as Vector3).length()
	it["rel_speed0"] = rel_refl_speed
	it["refl_rel_speed"] = rel_refl_speed
	it["owner"] = "player"
	it["life"] = maxf(float(it.get("life", 4.0)), 4.0)
	it["causal_action_id"] = act_id
	it["causal_kind"] = &"parry"
	it["deflect_tick"] = deflect_tick
	return {"v_in": v, "rel_refl_speed": rel_refl_speed, "track_target": track_target}


## Broadphase AABB for a live actor rig (hit_broadphase -> combat_capsule -> hit_parts -> fallback box).
static func broad_aabb_live(rig: Variant) -> AABB:
	if rig == null or not is_instance_valid(rig):
		return AABB()
	if rig.has_method("hit_broadphase"):
		var bb: AABB = rig.hit_broadphase()
		if bb.size.length_squared() > 0.0:
			return bb
	if rig.has_method("combat_capsule"):
		var cap: Dictionary = rig.combat_capsule()
		var a: Vector3 = cap.get("a", Vector3.ZERO)
		var b: Vector3 = cap.get("b", a)
		var r: float = float(cap.get("r", 1.1)) + 0.2
		return AABB(a.min(b) - Vector3(r, r, r), (a.max(b) - a.min(b)) + Vector3(r, r, r) * 2.0)
	if rig.has_method("hit_parts"):
		var hp_list: Array = rig.hit_parts()
		if not hp_list.is_empty():
			var first_p: Dictionary = hp_list[0]
			var fa: Vector3 = first_p.get("a", Vector3.ZERO)
			var fb: Vector3 = first_p.get("b", fa)
			var fr: float = float(first_p.get("r", 1.0)) + 0.2
			var box := AABB(fa.min(fb) - Vector3(fr, fr, fr), (fa.max(fb) - fa.min(fb)) + Vector3(fr, fr, fr) * 2.0)
			for i in range(1, hp_list.size()):
				var p: Dictionary = hp_list[i]
				var pa: Vector3 = p.get("a", Vector3.ZERO)
				var pb: Vector3 = p.get("b", pa)
				var pr: float = float(p.get("r", 1.0)) + 0.2
				box = box.merge(AABB(pa.min(pb) - Vector3(pr, pr, pr), (pa.max(pb) - pa.min(pb)) + Vector3(pr, pr, pr) * 2.0))
			return box
	if rig.has_method("body_colliders"):
		var bc_list: Array = rig.body_colliders()
		if not bc_list.is_empty():
			var bbox := AABB()
			var bhave := false
			for bp_v in bc_list:
				if not (bp_v is Dictionary):
					continue
				var bp := bp_v as Dictionary
				var ba: Vector3 = bp.get("a", Vector3.ZERO)
				var bb2: Vector3 = bp.get("b", ba)
				var br: float = float(bp.get("r", 1.0)) + 0.2
				var pbox := AABB(ba.min(bb2) - Vector3(br, br, br), (ba.max(bb2) - ba.min(bb2)) + Vector3(br, br, br) * 2.0)
				bbox = pbox if not bhave else bbox.merge(pbox)
				bhave = true
			if bhave:
				return bbox
	if rig.has_method("body_bounding_sphere"):
		var bs: Dictionary = rig.body_bounding_sphere()
		if bool(bs.get("valid", false)):
			var bc: Vector3 = bs["center"]
			var brad := float(bs["radius"]) + 0.3
			return AABB(bc - Vector3(brad, brad, brad), Vector3(brad, brad, brad) * 2.0)
	if rig is Node3D:
		var c: Vector3 = (rig as Node3D).global_position + Vector3.UP * 1.8
		var rr := Vector3(2.8, 2.4, 2.8)
		return AABB(c - rr, rr * 2.0)
	return AABB()


## Fast slab segment vs expanded AABB broadphase test.
static func segment_aabb_overlaps(a: Vector3, b: Vector3, r: float, box: AABB) -> bool:
	var lo := box.position - Vector3(r, r, r)
	var hi := box.end + Vector3(r, r, r)
	var d := b - a
	var tmin := 0.0
	var tmax := 1.0
	for axis in 3:
		var av: float = a[axis]
		var dv: float = d[axis]
		var l: float = lo[axis]
		var h: float = hi[axis]
		if absf(dv) < 1e-8:
			if av < l or av > h:
				return false
		else:
			var inv := 1.0 / dv
			var t0 := (l - av) * inv
			var t1 := (h - av) * inv
			if t0 > t1:
				var tmp := t0
				t0 = t1
				t1 = tmp
			tmin = maxf(tmin, t0)
			tmax = minf(tmax, t1)
			if tmin > tmax:
				return false
	return true


## Compute tight world AABB enclosing all POD exact-mesh parts at simulated `rig_xf`.
static func compute_world_aabb_pod(rig_xf: Transform3D, pod_parts: Array) -> AABB:
	var out := AABB()
	var have := false
	for p_v in pod_parts:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var ab: AABB = p.get("aabb", AABB())
		if ab.size.length_squared() <= 0.0:
			continue
		var pbb := SimVisionCore.transform_aabb_world(ab, rig_xf * (p["local_xf"] as Transform3D))
		if not have:
			out = pbb
			have = true
		else:
			out = out.merge(pbb)
	return out


## Canonical local-space exact triangle-soup sweep (5-ray small-radius bundle + local AABB reject).
static func sweep_tris_local(p0: Vector3, p1: Vector3, dir_w: Vector3, radius: float,
		use_bundle: bool, off_u: Vector3, off_v: Vector3,
		gxf: Transform3D, part_aabb: AABB, tris: PackedVector3Array, best_t: float) -> Dictionary:
	var t_sz := tris.size()
	if t_sz < 3:
		return {"hit": false}
	var inv: Transform3D = gxf.affine_inverse()
	var lp0: Vector3 = inv * p0
	var lp1: Vector3 = inv * p1
	var lseg := lp1 - lp0
	var lseg_len2 := lseg.length_squared()
	if lseg_len2 < 1e-12:
		return {"hit": false}

	var min_sc := maxf(minf(gxf.basis.x.length(), minf(gxf.basis.y.length(), gxf.basis.z.length())), 1e-4)
	var lr := radius / min_sc
	var pad_ab := part_aabb.grow(lr + 0.015)
	var seg_lo := lp0.min(lp1)
	var seg_hi := lp0.max(lp1)
	if seg_lo.x > pad_ab.end.x or seg_hi.x < pad_ab.position.x \
			or seg_lo.y > pad_ab.end.y or seg_hi.y < pad_ab.position.y \
			or seg_lo.z > pad_ab.end.z or seg_hi.z < pad_ab.position.z:
		return {"hit": false}

	var lu := inv.basis * off_u if use_bundle else Vector3.ZERO
	var lv := inv.basis * off_v if use_bundle else Vector3.ZERO
	var b_pad := Vector3(absf(lu.x) + absf(lv.x), absf(lu.y) + absf(lv.y), absf(lu.z) + absf(lv.z)) + Vector3(0.005, 0.005, 0.005)
	var b_lo := seg_lo - b_pad
	var b_hi := seg_hi + b_pad

	var r0_a := lp0 + lu; var r0_b := lp1 + lu
	var r1_a := lp0 - lu; var r1_b := lp1 - lu
	var r2_a := lp0 + lv; var r2_b := lp1 + lv
	var r3_a := lp0 - lv; var r3_b := lp1 - lv
	var wide := use_bundle and radius > 0.12
	var d0_a := lp0 + (lu + lv) * 0.55; var d0_b := lp1 + (lu + lv) * 0.55
	var d1_a := lp0 + (lu - lv) * 0.55; var d1_b := lp1 + (lu - lv) * 0.55
	var d2_a := lp0 + (lv - lu) * 0.55; var d2_b := lp1 + (lv - lu) * 0.55
	var d3_a := lp0 - (lu + lv) * 0.55; var d3_b := lp1 - (lu + lv) * 0.55

	var hit_any := false
	var cur_t := best_t
	var best_pt := Vector3.ZERO
	var best_n := -dir_w

	for k in range(0, t_sz - 2, 3):
		var a := tris[k]
		var b := tris[k + 1]
		var c := tris[k + 2]
		if minf(a.x, minf(b.x, c.x)) > b_hi.x:
			continue
		if maxf(a.x, maxf(b.x, c.x)) < b_lo.x:
			continue
		if minf(a.y, minf(b.y, c.y)) > b_hi.y:
			continue
		if maxf(a.y, maxf(b.y, c.y)) < b_lo.y:
			continue
		if minf(a.z, minf(b.z, c.z)) > b_hi.z:
			continue
		if maxf(a.z, maxf(b.z, c.z)) < b_lo.z:
			continue

		var hit_lp: Variant = Geometry3D.segment_intersects_triangle(lp0, lp1, a, b, c)
		if hit_lp == null and use_bundle:
			hit_lp = Geometry3D.segment_intersects_triangle(r0_a, r0_b, a, b, c)
			if hit_lp == null:
				hit_lp = Geometry3D.segment_intersects_triangle(r1_a, r1_b, a, b, c)
			if hit_lp == null:
				hit_lp = Geometry3D.segment_intersects_triangle(r2_a, r2_b, a, b, c)
			if hit_lp == null:
				hit_lp = Geometry3D.segment_intersects_triangle(r3_a, r3_b, a, b, c)
			if hit_lp == null and wide:
				hit_lp = Geometry3D.segment_intersects_triangle(d0_a, d0_b, a, b, c)
				if hit_lp == null:
					hit_lp = Geometry3D.segment_intersects_triangle(d1_a, d1_b, a, b, c)
				if hit_lp == null:
					hit_lp = Geometry3D.segment_intersects_triangle(d2_a, d2_b, a, b, c)
				if hit_lp == null:
					hit_lp = Geometry3D.segment_intersects_triangle(d3_a, d3_b, a, b, c)
		if hit_lp is Vector3:
			var hp := hit_lp as Vector3
			var th := clampf((hp - lp0).dot(lseg) / lseg_len2, 0.0, 1.0)
			if th < cur_t:
				cur_t = th
				best_pt = gxf * hp
				var fn := (b - a).cross(c - a)
				var wn := gxf.basis * fn
				if wn.length_squared() > 1e-10:
					wn = wn.normalized()
					if wn.dot(dir_w) > 0.0:
						wn = -wn
				else:
					wn = -dir_w
				best_n = wn
				hit_any = true

	if not hit_any:
		return {"hit": false}
	return {"hit": true, "t": cur_t, "point": best_pt, "normal": best_n}


## Worker-thread-safe exact mesh sweep over immutable POD parts (zero Node access).
static func sweep_mesh_parts_pod(rig_xf: Transform3D, pod_parts: Array, p0: Vector3, p1: Vector3,
		radius: float = 0.06, broad_aabb: AABB = AABB()) -> Dictionary:
	if pod_parts.is_empty():
		return {"hit": false}
	var seg_w := p1 - p0
	var seg_len2 := seg_w.length_squared()
	if seg_len2 < 1e-10:
		return {"hit": false}
	if broad_aabb.size.length_squared() > 0.0 and not segment_aabb_overlaps(p0, p1, radius + 0.02, broad_aabb):
		return {"hit": false}

	var dir_w := seg_w / sqrt(seg_len2)
	var use_bundle := radius > 0.005
	var off_u := Vector3.ZERO
	var off_v := Vector3.ZERO
	if use_bundle:
		var ref_up := Vector3.UP if absf(dir_w.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		off_u = dir_w.cross(ref_up).normalized() * radius
		off_v = dir_w.cross(off_u).normalized() * radius

	var best_t := INF
	var best_pt := Vector3.ZERO
	var best_n := -dir_w
	var hit_any := false

	for p_v in pod_parts:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var tris_v: Variant = p.get("tris")
		if not (tris_v is PackedVector3Array):
			continue
		var gxf: Transform3D = rig_xf * (p["local_xf"] as Transform3D)
		var res := sweep_tris_local(p0, p1, dir_w, radius, use_bundle, off_u, off_v,
			gxf, p.get("aabb", AABB()) as AABB, tris_v as PackedVector3Array, best_t)
		if bool(res["hit"]):
			best_t = float(res["t"])
			best_pt = res["point"] as Vector3
			best_n = res["normal"] as Vector3
			hit_any = true

	if not hit_any:
		return {"hit": false}
	return {"hit": true, "t": best_t, "point": best_pt, "normal": best_n}


## Main-thread exact mesh sweep over live Node3D parts (used by DeathFracture.sweep_exact_mesh & projectiles.gd).
static func sweep_mesh_parts_live(live_parts: Array, p0: Vector3, p1: Vector3,
		radius: float = 0.06, ignore_visibility: bool = false, mod_tris_fn: Callable = Callable()) -> Dictionary:
	if live_parts.is_empty():
		return {"hit": false}
	var seg_w := p1 - p0
	var seg_len2 := seg_w.length_squared()
	if seg_len2 < 1e-10:
		return {"hit": false}

	var dir_w := seg_w / sqrt(seg_len2)
	var use_bundle := radius > 0.005
	var off_u := Vector3.ZERO
	var off_v := Vector3.ZERO
	if use_bundle:
		var ref_up := Vector3.UP if absf(dir_w.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		off_u = dir_w.cross(ref_up).normalized() * radius
		off_v = dir_w.cross(off_u).normalized() * radius

	var best_t := INF
	var best_pt := Vector3.ZERO
	var best_n := -dir_w
	var hit_any := false

	for p_v in live_parts:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		if int(p.get("tri_count", 1)) <= 0:
			continue
		var node_v: Variant = p.get("node")
		if not (node_v is Node3D) or not is_instance_valid(node_v):
			continue
		var node := node_v as Node3D
		if not node.is_inside_tree():
			continue
		if not ignore_visibility and not node.is_visible_in_tree():
			continue
		var tris: PackedVector3Array
		if bool(p.get("mod", false)):
			var whole_v: Variant = p.get("whole")
			if not (whole_v is Dictionary):
				continue
			var m_v: Variant = (whole_v as Dictionary).get("mesh")
			if not (m_v is Mesh) or not mod_tris_fn.is_valid():
				continue
			tris = mod_tris_fn.call(m_v as Mesh) as PackedVector3Array
		else:
			var tv: Variant = p.get("tris")
			if not (tv is PackedVector3Array):
				continue
			tris = tv as PackedVector3Array
		if tris.size() < 3:
			continue
		var res := sweep_tris_local(p0, p1, dir_w, radius, use_bundle, off_u, off_v,
			node.global_transform, p.get("aabb", AABB()) as AABB, tris, best_t)
		if bool(res["hit"]):
			best_t = float(res["t"])
			best_pt = res["point"] as Vector3
			best_n = res["normal"] as Vector3
			hit_any = true

	if not hit_any:
		return {"hit": false}
	return {"hit": true, "t": best_t, "point": best_pt, "normal": best_n}


## Closest point pair between two 3D line segments (Ericson algorithm).
static func seg_seg_closest(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3) -> Dictionary:
	var d1 := a1 - a0
	var d2 := b1 - b0
	var r := a0 - b0
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= _EPS and e <= _EPS:
		return {"d": a0.distance_to(b0), "s": 0.0, "t": 0.0, "c0": a0, "c1": b0}
	if a <= _EPS:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= _EPS:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom != 0.0:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var c0 := a0 + d1 * s
	var c1 := b0 + d2 * t
	return {"d": c0.distance_to(c1), "s": s, "t": t, "c0": c0, "c1": c1}


## Capsule-list sweep fallback (ONLY used for non-mesh targets like EnergyHubs or unit-test mocks).
static func sweep_sphere_parts_pod(a: Vector3, b: Vector3, radius: float, parts: Array) -> Dictionary:
	var best := {"hit": false, "depth": 0.0}
	for p_v in parts:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var res := seg_seg_closest(a, b, p["a"] as Vector3, p["b"] as Vector3)
		var rr := radius + float(p["r"])
		var dist := float(res["d"])
		if dist > rr:
			continue
		var depth := rr - dist
		if bool(best["hit"]) and depth <= float(best["depth"]):
			continue
		var n: Vector3 = (res["c0"] as Vector3) - (res["c1"] as Vector3)
		if n.length_squared() < _EPS:
			n = Vector3.UP
		best = {
			"hit": true, "depth": depth, "t": float(res["s"]),
			"point": res["c1"], "blade_point": res["c0"], "normal": n.normalized(),
			"part": String(p.get("label", "")),
		}
	return best


## Unified unconditional AABB broadphase -> exact mesh triangle fine hit for ALL ranged projectiles
## (worker-thread / POD path). Falls back to `fallback_parts` ONLY when `pod_parts` is empty.
static func check_ranged_hit_exact_pod(p0: Vector3, p1: Vector3, bolt_r: float, is_shuriken: bool,
		broad_aabb: AABB, rig_xf: Transform3D, pod_parts: Array,
		fallback_parts: Array = []) -> Dictionary:
	if broad_aabb.size.length_squared() > 0.0 and not segment_aabb_overlaps(p0, p1, bolt_r, broad_aabb):
		return {"hit": false}
	if not pod_parts.is_empty():
		var exact_r := clampf(bolt_r, 0.24, 0.36) if is_shuriken else clampf(bolt_r * 0.5, 0.04, 0.08)
		var exact_res := sweep_mesh_parts_pod(rig_xf, pod_parts, p0, p1, exact_r)
		if is_shuriken and not bool(exact_res.get("hit", false)) and not fallback_parts.is_empty():
			return sweep_sphere_parts_pod(p0, p1, bolt_r, fallback_parts)
		return exact_res
	if not fallback_parts.is_empty():
		return sweep_sphere_parts_pod(p0, p1, bolt_r, fallback_parts)
	return {"hit": false}


## Swept pair of projectile spheres (for pairwise interceptor / projectile clash).
static func check_sphere_pair(a0: Vector3, a1: Vector3, ra: float, b0: Vector3, b1: Vector3, rb: float) -> Dictionary:
	var va := a1 - a0
	var vb := b1 - b0
	var d0 := a0 - b0
	var dv := va - vb
	var rr := ra + rb
	var a := dv.dot(dv)
	var t := 0.0
	if a > _EPS:
		t = clampf(-d0.dot(dv) / a, 0.0, 1.0)
	var pa := a0 + va * t
	var pb := b0 + vb * t
	var diff := pa - pb
	var d := diff.length()
	if d > rr:
		return {"hit": false}
	var n := diff / d if d > _EPS else Vector3.RIGHT
	return {"hit": true, "t": t, "point": (pa + pb) * 0.5, "normal": n}


## Deterministic pairwise projectile clash scatter (shared by live projectiles.gd & DetSimWorld).
static func apply_clash_scatter(a: Dictionary, b: Dictionary, normal: Vector3, rng_box: Variant) -> void:
	for it in [a, b]:
		it["spent"] = true
		var v: Vector3 = it["vel"]
		var side := v.cross(Vector3.UP).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var r_n := SimRng.randf_range_step(rng_box, 2.0, 5.0)
		var r_s := SimRng.randf_range_step(rng_box, -4.0, 4.0)
		var r_x := SimRng.randf_range_step(rng_box, -2.0, 2.0)
		var r_y := SimRng.randf_range_step(rng_box, 1.0, 4.0)
		var r_z := SimRng.randf_range_step(rng_box, -2.0, 2.0)
		it["vel"] = normal * r_n + side * r_s + Vector3(r_x, r_y, r_z)
		it["life"] = minf(float(it.get("life", 0.9)), 0.9)
