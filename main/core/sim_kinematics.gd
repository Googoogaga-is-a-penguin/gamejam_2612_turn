class_name SimKinematics
extends RefCounted

## Pure-POD kinematic descriptors and evaluators for M3 async prediction.
## Zero Node, zero SceneTree, zero GPU / PhysicsServer calls.
## Descriptors are extracted once on the main thread and treated as immutable
## read-only RefCounted objects on the DetSimWorld worker thread.

const BladeProxyScript = preload("res://core/blade_proxy.gd")
const HitMath = preload("res://core/body_colliders.gd")
const VesperMath = preload("res://core/vesper_kinematics_math.gd")
const BodyVisionRef = preload("res://core/body_vision.gd")
const DeathFractureRef = preload("res://core/death_fracture.gd")
const SimVisionCore = preload("res://core/sim_vision_core.gd")

const PLAYER_RADIUS := 0.78
const PLAYER_HEIGHT := 3.74
const DEFAULT_BLADE_SPAN := Vector2(0.0, 2.05)


class RigKinematicsDesc extends RefCounted:
	var key: String = ""
	var hip_y: float = 1.235
	var lower_scale: float = 0.78
	var grip: Vector3 = Vector3.ZERO
	var blade_y0: float = 0.28
	var blade_len: float = 1.60
	var blade_span: Vector2 = Vector2(0.28, 1.88)
	var attack_rate: float = 1.5
	var torso_offset: Vector3 = Vector3(0.0, 1.95, 0.0)
	var pelvis_offset: Vector3 = Vector3(0.0, 1.55, 0.0)
	var head_offset: Vector3 = Vector3(0.0, 2.95, 0.0)
	var shoulder_r: Vector3 = Vector3(0.36, 2.52, 0.0)
	var shoulder_l: Vector3 = Vector3(-0.36, 2.52, 0.0)
	var upper_arm_len: float = 0.56
	var lower_arm_len: float = 0.56
	var weapon_spin_offset: Vector3 = Vector3(0.0, 0.0, 0.0)
	var body_local_pos: Vector3 = Vector3(0.0, 0.9633, 0.0)
	var torso_local_pos: Vector3 = Vector3(0.0, 1.95, 0.0)
	var torso_scale: Vector3 = Vector3.ONE
	var weapon_root_scale: Vector3 = Vector3.ONE
	var rig_scale: Vector3 = Vector3(1.0 / 0.547, 1.0 / 0.547, 1.0 / 0.547)
	var weapon_spin_xf: Transform3D = Transform3D.IDENTITY
	var base_pose: Dictionary = {}
	var clips: Dictionary = {}
	var action_to_clip: Dictionary = {}
	var timings: Dictionary = {}
	var back_waypoints: Array = []
	var front_clip_names: Array[String] = []
	var blade_proxy: RefCounted = null
	var local_parts: Array = []
	var exact_mesh_parts: Array = []


class EnemyKinematicsDesc extends RefCounted:
	var key: String = ""
	var enemy_id: String = ""
	var kind: String = ""
	var scale_factor: float = 1.0
	var rig_scale: Vector3 = Vector3.ONE
	var body_radius: float = 0.96
	var body_height: float = 3.21
	var blade_span: Vector2 = Vector2(0.0, 2.0)
	var blade_proxy: RefCounted = null
	var weapon_local_xf: Transform3D = Transform3D.IDENTITY
	var muzzle_local: Vector3 = Vector3(0.0, 1.8, -1.2)
	var vision_center_local: Vector3 = Vector3(0.0, 1.6, 0.0)
	var vision_radius: float = 1.6
	var local_parts: Array = []
	var visual_pod_pieces: Array = []
	var exact_mesh_parts: Array = []
	var attack_samples: Dictionary = {}
	var contact_windows: Dictionary = {}


class TrafficPathDesc extends RefCounted:
	var pts: PackedVector3Array = PackedVector3Array()
	var tangents: PackedVector3Array = PackedVector3Array()
	var cum_len: PackedFloat32Array = PackedFloat32Array()
	var total_len: float = 0.0
	var looped: bool = false

	func sample_at(dist_m: float) -> Dictionary:
		var n := pts.size()
		if n == 0:
			return {"pos": Vector3.ZERO, "tangent": Vector3.FORWARD}
		if n == 1 or total_len <= 1e-4:
			var t0 := tangents[0] if tangents.size() > 0 else Vector3.FORWARD
			return {"pos": pts[0], "tangent": t0}
		var d := dist_m
		if looped:
			d = fposmod(d, total_len)
		else:
			d = clampf(d, 0.0, total_len)
		var seg_idx := 0
		if cum_len.size() == n:
			var lo := 0
			var hi := n - 2
			while lo <= hi:
				var mid := (lo + hi) >> 1
				if cum_len[mid + 1] < d:
					lo = mid + 1
				elif cum_len[mid] > d:
					hi = mid - 1
				else:
					seg_idx = mid
					break
			seg_idx = clampi(lo if lo < n - 1 else seg_idx, 0, n - 2)
			var l0 := cum_len[seg_idx]
			var l1 := cum_len[seg_idx + 1]
			var span := maxf(l1 - l0, 1e-5)
			var u := clampf((d - l0) / span, 0.0, 1.0)
			var p := pts[seg_idx].lerp(pts[seg_idx + 1], u)
			var ta := tangents[seg_idx] if seg_idx < tangents.size() else Vector3.FORWARD
			var tb := tangents[seg_idx + 1] if (seg_idx + 1) < tangents.size() else ta
			var t := ta.lerp(tb, u)
			if t.length_squared() > 1e-6:
				t = t.normalized()
			return {"pos": p, "tangent": t}
		var fidx := (d / total_len) * float(n - 1)
		var i0 := clampi(int(floorf(fidx)), 0, n - 2)
		var u2 := clampf(fidx - float(i0), 0.0, 1.0)
		var p2 := pts[i0].lerp(pts[i0 + 1], u2)
		var t2a := tangents[i0] if i0 < tangents.size() else Vector3.FORWARD
		var t2b := tangents[i0 + 1] if (i0 + 1) < tangents.size() else t2a
		var t2 := t2a.lerp(t2b, u2)
		if t2.length_squared() > 1e-6:
			t2 = t2.normalized()
		return {"pos": p2, "tangent": t2}


static var _cache_mutex := Mutex.new()
static var _rig_cache: Dictionary = {}
static var _enemy_cache: Dictionary = {}
static var _path_cache: Dictionary = {}


static func _s(v: Variant, fallback: String = "") -> String:
	return str(v) if v != null else fallback


static func _sn(v: Variant, fallback: StringName = &"") -> StringName:
	return StringName(str(v)) if v != null else fallback


static func _f(v: Variant, fallback: float = 0.0) -> float:
	if v is float or v is int:
		return float(v)
	return fallback


static func _i(v: Variant, fallback: int = 0) -> int:
	if v is int or v is float:
		return int(v)
	return fallback


static func _b(v: Variant, fallback: bool = false) -> bool:
	if v is bool:
		return v
	if v is int or v is float:
		return bool(v)
	return fallback


static func _v3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	return v as Vector3 if v is Vector3 else fallback


static func clear_caches() -> void:
	_cache_mutex.lock()
	_rig_cache.clear()
	_enemy_cache.clear()
	_path_cache.clear()
	_cache_mutex.unlock()


## Extract immutable POD RigKinematicsDesc once on the main thread from a live rig.
static func extract_rig_desc(rig: Object) -> RigKinematicsDesc:
	if rig == null:
		return _default_vesper_desc()
	var scr: Script = rig.get_script()
	var key := String(scr.resource_path) if scr != null else str(rig.get_class())
	var scale_v: Vector3 = rig.get("scale") if rig is Node3D else Vector3.ONE
	key = "%s|%.4f" % [key, scale_v.y]
	_cache_mutex.lock()
	var cached: RigKinematicsDesc = _rig_cache.get(key)
	_cache_mutex.unlock()
	if cached != null:
		return cached

	var desc := _default_vesper_desc()
	desc.key = key
	if rig is Node3D:
		var scv: Vector3 = (rig as Node3D).scale
		if scv.length_squared() > 1e-4:
			desc.rig_scale = scv
	desc.hip_y = _f(_read_const_or_prop(rig, &"HIP_Y"), desc.hip_y)
	desc.lower_scale = _f(_read_const_or_prop(rig, &"LOWER_SCALE"), desc.lower_scale)
	var grip_v: Variant = _read_const_or_prop(rig, &"GRIP")
	if grip_v is Vector3:
		desc.grip = grip_v
	desc.blade_y0 = _f(_read_const_or_prop(rig, &"BLADE_Y0"), desc.blade_y0)
	desc.blade_len = _f(_read_const_or_prop(rig, &"BLADE_LEN"), desc.blade_len)
	if rig.has_method("blade_span"):
		var bs: Variant = rig.call("blade_span")
		if bs is Vector2:
			desc.blade_span = bs
	else:
		desc.blade_span = Vector2(desc.blade_y0, desc.blade_y0 + desc.blade_len)
	desc.attack_rate = _f(_read_const_or_prop(rig, &"ATTACK_RATE"), desc.attack_rate)
	var bp_pose: Variant = _read_const_or_prop(rig, &"BASE_POSE")
	if bp_pose is Dictionary:
		desc.base_pose = (bp_pose as Dictionary).duplicate(true)

	if rig is Node3D:
		var rig_node := rig as Node3D
		var rig_xf := rig_node.global_transform if rig_node.is_inside_tree() else rig_node.transform
		var inv_rig := rig_xf.affine_inverse()
		var body_n: Variant = rig.get("body")
		if body_n is Node3D:
			desc.body_local_pos = (body_n as Node3D).position
		var torso_n: Variant = rig.get("torso")
		if torso_n is Node3D:
			var tn := torso_n as Node3D
			desc.torso_local_pos = tn.position
			desc.torso_scale = tn.scale
			desc.torso_offset = inv_rig * (tn.global_position if tn.is_inside_tree() else tn.position)
		var wr_n: Variant = rig.get("weapon_root")
		if wr_n is Node3D:
			desc.weapon_root_scale = (wr_n as Node3D).scale
		var ws_n: Variant = rig.get("weapon_spin")
		if ws_n is Node3D:
			desc.weapon_spin_xf = (ws_n as Node3D).transform
		var pelvis_n: Variant = rig.get("pelvis")
		if pelvis_n is Node3D:
			var pn := pelvis_n as Node3D
			desc.pelvis_offset = inv_rig * (pn.global_position if pn.is_inside_tree() else pn.position)
		var head_n: Variant = rig.get("head")
		if head_n is Node3D:
			var hn := head_n as Node3D
			desc.head_offset = inv_rig * (hn.global_position if hn.is_inside_tree() else hn.position)
		var bp_var: Variant = rig.get("blade_proxy")
		if bp_var == null and rig.get("sword") is Object:
			bp_var = (rig.get("sword") as Object).get("blade_proxy")
		if bp_var != null:
			desc.blade_proxy = _clone_blade_proxy(bp_var)

	# Extract authored clips from _clips (MechRig) and action->clip map from CLIPS (CampaignRig).
	var authored_clips: Variant = rig.get("_clips")
	if authored_clips is Dictionary:
		for cname in (authored_clips as Dictionary).keys():
			var cdata: Variant = (authored_clips as Dictionary)[cname]
			if cdata is Dictionary:
				desc.clips[String(cname)] = (cdata as Dictionary).duplicate(true)
	var clips_var: Variant = _read_const_or_prop(rig, &"CLIPS")
	if clips_var is Dictionary:
		for cname in (clips_var as Dictionary).keys():
			var cdata: Variant = (clips_var as Dictionary)[cname]
			if cdata is Dictionary:
				desc.clips[String(cname)] = (cdata as Dictionary).duplicate(true)
			elif cdata is String or cdata is StringName:
				desc.action_to_clip[String(cname)] = String(cdata)
	var tim_var: Variant = rig.get("_timings")
	if tim_var is Dictionary:
		desc.timings = (tim_var as Dictionary).duplicate(true)
	var bwp: Variant = _read_const_or_prop(rig, &"BACK_WAYPOINTS")
	if bwp is Array:
		desc.back_waypoints = (bwp as Array).duplicate(true)

	# Snapshot capsule colliders in actor-local space (or torso-local).
	desc.local_parts = _extract_local_parts_from_rig(rig)
	if rig is Node3D:
		var rn_mesh := rig as Node3D
		if rn_mesh.is_inside_tree():
			desc.exact_mesh_parts = DeathFractureRef.extract_pod_mesh_parts(rn_mesh.get_parent(), rn_mesh, true)

	_cache_mutex.lock()
	_rig_cache[key] = desc
	_cache_mutex.unlock()
	return desc


static func _default_vesper_desc() -> RigKinematicsDesc:
	var desc := RigKinematicsDesc.new()
	desc.key = "vesper_default"
	desc.local_parts = [
		{"a": Vector3(0.0, 0.35, 0.0), "b": Vector3(0.0, 1.45, 0.0), "r": 0.42, "anchor": &"pelvis", "label": "legs", "part_id": "legs", "side": 0.0},
		{"a": Vector3(0.0, 1.45, 0.0), "b": Vector3(0.0, 2.55, 0.0), "r": 0.44, "anchor": &"torso", "label": "torso", "part_id": "torso", "side": 0.0},
		{"a": Vector3(0.0, 2.55, 0.0), "b": Vector3(0.0, 3.30, 0.0), "r": 0.30, "anchor": &"torso", "label": "head", "part_id": "head", "side": 0.0},
	]
	return desc


## Extract immutable POD EnemyKinematicsDesc once on the main thread from a live enemy.
static func extract_enemy_desc(enemy: Object) -> EnemyKinematicsDesc:
	if enemy == null:
		return EnemyKinematicsDesc.new()
	var eid := _s(enemy.get("enemy_id"), "")
	var ekind := _s(enemy.get("kind"), "")
	var sf := _f(enemy.get("scale_factor"), 1.0)
	var key := "%s|%s|%.4f" % [eid, ekind, sf]
	_cache_mutex.lock()
	var cached: EnemyKinematicsDesc = _enemy_cache.get(key)
	_cache_mutex.unlock()
	if cached != null:
		return cached

	var is_phantom := ekind == "phase" or eid == "shard_phantom"
	var phantom_dispersed := false
	if is_phantom:
		if enemy.get("phase_visible") == false:
			phantom_dispersed = true
		else:
			var prig_chk: Variant = enemy.get("rig")
			if prig_chk is Object and (prig_chk as Object).has_method("is_assembled") and not bool((prig_chk as Object).call("is_assembled")):
				phantom_dispersed = true
		if phantom_dispersed:
			var fb_key := key + "|dispersed"
			_cache_mutex.lock()
			var fb_cached: EnemyKinematicsDesc = _enemy_cache.get(fb_key)
			_cache_mutex.unlock()
			if fb_cached != null:
				return fb_cached

	var desc := EnemyKinematicsDesc.new()
	desc.key = key
	desc.enemy_id = eid
	desc.kind = ekind
	desc.scale_factor = sf
	if enemy.has_method("body_radius"):
		desc.body_radius = float(enemy.call("body_radius"))
	elif ekind == "archer" or eid == "wheel_sentry":
		desc.body_radius = 1.10
	elif ekind == "duelist" or eid == "mech_duelist":
		desc.body_radius = 0.78 * 1.36
	elif ekind == "phase" or eid == "shard_phantom":
		desc.body_radius = 0.72
	elif ekind == "boss" or eid == "phase_boss":
		desc.body_radius = 1.85
	else:
		desc.body_radius = 0.96

	if enemy.has_method("body_height"):
		desc.body_height = float(enemy.call("body_height"))
	elif ekind == "archer" or eid == "wheel_sentry":
		desc.body_height = 3.66
	elif ekind == "phase" or eid == "shard_phantom":
		desc.body_height = 5.05
	else:
		desc.body_height = 3.21 * sf

	var rig: Variant = enemy.get("rig")
	if rig == null:
		rig = enemy.get("combat_rig")
	if rig == null:
		rig = enemy.get("model")

	var pos_node: Node3D = rig as Node3D if rig is Node3D else (enemy as Node3D if enemy is Node3D else null)
	if pos_node != null:
		var ps_v := pos_node.scale
		if ps_v.length_squared() > 1e-4:
			desc.rig_scale = ps_v
		var raw_xf := pos_node.global_transform if pos_node.is_inside_tree() else pos_node.transform
		var en_xf := Transform3D(raw_xf.basis.orthonormalized(), raw_xf.origin)
		var inv_en := en_xf.affine_inverse()
		desc.local_parts = _extract_local_parts_from_enemy(enemy, rig, inv_en)
		desc.vision_center_local = Vector3(0.0, desc.body_height * 0.5, 0.0)
		desc.vision_radius = maxf(desc.body_radius * 1.45, desc.body_height * 0.45)
		if not desc.local_parts.is_empty():
			if enemy.has_method("center"):
				var wc_v: Variant = enemy.call("center")
				if wc_v is Vector3:
					desc.vision_center_local = inv_en * (wc_v as Vector3)
			if enemy.has_method("mark_radius"):
				var mr := _f(enemy.call("mark_radius"), 0.0)
				if mr > 0.1:
					desc.vision_radius = mr
		# Extract exact visual mesh pieces (SimVisionCore) & exact fracture mesh triangles (SimProjectileCore)
		if pos_node.is_inside_tree():
			desc.visual_pod_pieces = BodyVisionRef.get_rig_pod_pieces(pos_node)
			if enemy is Node:
				desc.exact_mesh_parts = DeathFractureRef.extract_pod_mesh_parts(enemy as Node, pos_node, false)

		if rig != null:
			if rig is Object and (rig as Object).has_method("blade_span"):
				var bs: Variant = (rig as Object).call("blade_span")
				if bs is Vector2:
					desc.blade_span = bs
			var bp: Variant = (rig as Object).get("blade_proxy") if rig is Object else null
			if bp == null:
				bp = enemy.get("blade_proxy")
			if bp != null:
				desc.blade_proxy = _clone_blade_proxy(bp)
				if desc.blade_proxy != null and desc.blade_proxy.get("span") is Vector2 and not (rig is Object and (rig as Object).has_method("blade_span")):
					desc.blade_span = desc.blade_proxy.get("span") as Vector2
			if rig is Object and (rig as Object).get("weapon_xf") is Transform3D:
				desc.weapon_local_xf = inv_en * ((rig as Object).get("weapon_xf") as Transform3D)
			var muzzle_node: Variant = (rig as Object).get("muzzle") if rig is Object else null
			if not (muzzle_node is Node3D) and rig is Object:
				muzzle_node = (rig as Object).get("shot_origin")
			if muzzle_node is Node3D:
				var mn := muzzle_node as Node3D
				desc.muzzle_local = inv_en * (mn.global_position if mn.is_inside_tree() else mn.position)
			elif ekind == "archer" or eid == "wheel_sentry":
				desc.muzzle_local = Vector3(0.0, 2.05, -1.25)

	var used_fallback_parts := desc.local_parts.is_empty()
	if used_fallback_parts:
		desc.local_parts = [{
			"a": Vector3(0.0, desc.body_radius, 0.0),
			"b": Vector3(0.0, maxf(desc.body_height - desc.body_radius, desc.body_radius + 0.2), 0.0),
			"r": desc.body_radius,
			"anchor": &"root",
			"label": "body",
			"part_id": "body",
			"side": 0.0,
		}]

	# Cache arc_sentinel clip tables or phase_boss contact windows if present.
	if eid == "arc_sentinel" and rig is Object:
		desc.attack_samples = _extract_arc_attack_samples(enemy, rig as Object, desc.contact_windows)
	elif (ekind == "boss" or eid == "phase_boss"):
		var combat: Variant = enemy.get("combat")
		if combat == null:
			combat = enemy.get("_combat")
		if combat is Object and (combat as Object).get("_contacts") is Dictionary:
			desc.contact_windows = ((combat as Object).get("_contacts") as Dictionary).duplicate(true)

	# Cache dispersed/reforming ShardPhantom fallback under a separate key so it never
	# overwrites assembled parts while still avoiding per-capture allocations.
	if used_fallback_parts and is_phantom:
		var fb_store_key := key + "|dispersed"
		_cache_mutex.lock()
		_enemy_cache[fb_store_key] = desc
		_cache_mutex.unlock()
	else:
		_cache_mutex.lock()
		_enemy_cache[key] = desc
		_cache_mutex.unlock()
	return desc


static func extract_traffic_path_desc(path_obj: Object, looped := false) -> TrafficPathDesc:
	if path_obj == null:
		return TrafficPathDesc.new()
	var iid := path_obj.get_instance_id()
	_cache_mutex.lock()
	var cached: TrafficPathDesc = _path_cache.get(iid)
	_cache_mutex.unlock()
	if cached != null:
		return cached

	var d := TrafficPathDesc.new()
	d.looped = looped
	var raw_pts: Variant = path_obj.get("pts")
	if raw_pts is PackedVector3Array:
		d.pts = raw_pts
	elif raw_pts is Array:
		var arr := PackedVector3Array()
		for p in raw_pts:
			if p is Vector3:
				arr.append(p)
		d.pts = arr
	var raw_tan: Variant = path_obj.get("tangents")
	if raw_tan is PackedVector3Array:
		d.tangents = raw_tan
	var n := d.pts.size()
	if n > 0:
		var cum := PackedFloat32Array()
		cum.resize(n)
		cum[0] = 0.0
		var acc := 0.0
		for i in range(1, n):
			acc += d.pts[i - 1].distance_to(d.pts[i])
			cum[i] = acc
		d.cum_len = cum
		var tl: Variant = path_obj.get("total_len")
		d.total_len = float(tl) if tl != null and float(tl) > 0.0 else acc
		if d.tangents.size() != n:
			var tans := PackedVector3Array()
			tans.resize(n)
			for i in n:
				var p0 := d.pts[maxi(i - 1, 0)]
				var p1 := d.pts[mini(i + 1, n - 1)]
				var tv := p1 - p0
				tans[i] = tv.normalized() if tv.length_squared() > 1e-6 else Vector3.FORWARD
			d.tangents = tans

	_cache_mutex.lock()
	_path_cache[iid] = d
	_cache_mutex.unlock()
	return d


static func _read_const_or_prop(obj: Object, prop: StringName) -> Variant:
	if obj == null:
		return null
	var v: Variant = obj.get(prop)
	if v != null:
		return v
	var s := obj.get_script() as Script
	while s != null:
		var cm := s.get_script_constant_map()
		if cm.has(prop):
			return cm[prop]
		s = s.get_base_script()
	return null


static func _clone_blade_proxy(src: Object) -> RefCounted:
	if src == null:
		return null
	var ax_v: Variant = src.get("axis")
	var ax := int(ax_v) if (ax_v is int or ax_v is float) else BladeProxyScript.AXIS_Y
	var dst := BladeProxyScript.new([], ax)
	var pieces_v: Variant = src.get("pieces")
	if pieces_v is Array:
		dst.pieces = (pieces_v as Array).duplicate(true)
	dst._recompute_span()
	var span_v: Variant = src.get("span")
	if span_v is Vector2 and dst.pieces.is_empty():
		dst.span = span_v
	return dst


static func _extract_local_parts_from_rig(rig: Object) -> Array:
	var out: Array = []
	if rig == null or not (rig is Node3D):
		return out
	if rig.has_method("hit_parts"):
		var raw: Variant = rig.call("hit_parts")
		if raw is Array:
			var rn := rig as Node3D
			var raw_xf := rn.global_transform if rn.is_inside_tree() else rn.transform
			var inv := Transform3D(raw_xf.basis.orthonormalized(), raw_xf.origin).affine_inverse()
			for p in raw:
				if p is Dictionary:
					var pd := p as Dictionary
					var a_loc := inv * _v3(pd.get("a"), Vector3.ZERO)
					var b_loc := inv * _v3(pd.get("b"), Vector3.UP)
					var lbl := _s(pd.get("label"), "torso")
					var pname := _s(pd.get("part_id"), lbl)
					var anchor := &"torso"
					if pname.contains("leg") or pname.contains("shin") or pname.contains("thigh") or pname.contains("foot") or pname.contains("pelvis") or pname.contains("hip"):
						anchor = &"pelvis"
					out.append({
						"a": a_loc,
						"b": b_loc,
						"r": _f(pd.get("r"), 0.35),
						"anchor": anchor,
						"label": lbl,
						"part_id": pname,
						"side": _f(pd.get("side"), 0.0),
					})
	if out.is_empty():
		return _default_vesper_desc().local_parts
	return out


static func _extract_local_parts_from_enemy(enemy: Object, rig: Variant, inv_en: Transform3D) -> Array:
	var out: Array = []
	var raw: Variant = null
	if enemy.has_method("hit_parts"):
		raw = enemy.call("hit_parts")
	elif rig is Object and (rig as Object).has_method("hit_parts"):
		raw = (rig as Object).call("hit_parts")
	if raw is Array:
		for p in raw:
			if p is Dictionary:
				var pd := p as Dictionary
				var lbl := _s(pd.get("label"), "body")
				out.append({
					"a": inv_en * _v3(pd.get("a"), Vector3.ZERO),
					"b": inv_en * _v3(pd.get("b"), Vector3.UP),
					"r": _f(pd.get("r"), 0.45),
					"anchor": &"root",
					"label": lbl,
					"part_id": _s(pd.get("part_id"), lbl),
					"side": _f(pd.get("side"), 0.0),
				})
	return out


static func _extract_arc_attack_samples(enemy: Object, rig: Object, out_windows: Dictionary) -> Dictionary:
	# ArcSentinel clips: sample local blade transforms from rig.predict_blade_pose_for(clip, t)
	var samples := {}
	var has_pose_for := rig.has_method("predict_blade_pose_for")
	var anim_obj: Variant = rig.get("anim")
	var rig_scale := (rig as Node3D).scale if rig is Node3D else Vector3.ONE
	for cname in ["attack1", "attack2"]:
		var dur := 0.90
		if anim_obj is Object and (anim_obj as Object).has_method("duration"):
			var dv := _f((anim_obj as Object).call("duration", cname), 0.0)
			if dv > 0.05:
				dur = dv
		out_windows[cname] = {"duration": dur, "hit_from": dur * 0.30, "hit_to": dur * 0.87}
		var arr: Array = []
		if has_pose_for:
			for i in 25:
				var t := dur * float(i) / 24.0
				var joints_v: Variant = rig.call("predict_blade_pose_for", cname, t)
				if joints_v is Dictionary:
					var jd := joints_v as Dictionary
					var base_l := _v3(jd.get("tool"), Vector3.ZERO) * rig_scale
					var tip_l := _v3(jd.get("tip"), Vector3.UP) * rig_scale
					var axis := (tip_l - base_l)
					if axis.length_squared() > 1e-8:
						axis = axis.normalized()
					else:
						axis = Vector3.UP
					var ref := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.97 else Vector3.UP
					var right := axis.cross(ref).normalized()
					arr.append(Transform3D(Basis(right, axis, right.cross(axis)), base_l))
		elif rig.has_method("predict_weapon_xf"):
			for i in 25:
				var t := dur * float(i) / 24.0
				var xf_v: Variant = rig.call("predict_weapon_xf", cname, t)
				if xf_v is Transform3D:
					arr.append(xf_v)
		if not arr.is_empty():
			samples[cname] = {"duration": dur, "xfs": arr}
	return samples


# ============================================================================
# Pure-POD Evaluators (Worker-Thread Safe)
# ============================================================================

static func quintic_smooth(u: float) -> float:
	var c := clampf(u, 0.0, 1.0)
	return c * c * c * (c * (c * 6.0 - 15.0) + 10.0)


static func eval_blade_path(bp: Dictionary, t: float) -> Transform3D:
	if bp.is_empty():
		return Transform3D.IDENTITY
	var dur := maxf(_f(bp.get("duration"), 0.15), 1e-5)
	var u := clampf(t / dur, 0.0, 1.0)
	var s := quintic_smooth(u)
	var omt := 1.0 - u
	var p0 := _v3(bp.get("p0"), Vector3.ZERO)
	var p1 := _v3(bp.get("p1"), p0)
	var p2 := _v3(bp.get("p2"), p0)
	var p3 := _v3(bp.get("p3"), p0)
	var pos := (omt * omt * omt) * p0 \
		+ (3.0 * omt * omt * u) * p1 \
		+ (3.0 * omt * u * u) * p2 \
		+ (u * u * u) * p3
	var q0_v: Variant = bp.get("q0")
	var q0: Quaternion = q0_v as Quaternion if q0_v is Quaternion else Quaternion.IDENTITY
	var q1_v: Variant = bp.get("q1")
	var q1: Quaternion = q1_v as Quaternion if q1_v is Quaternion else q0
	var q := q0.slerp(q1, s).normalized()
	return Transform3D(Basis(q), pos)


static func eval_swing_path(sp: Dictionary, t: float) -> Transform3D:
	if sp.is_empty():
		return Transform3D.IDENTITY
	var t_app := _f(sp.get("t_approach"), 0.08)
	var t_str := _f(sp.get("t_strike"), 0.12)
	if t <= t_app:
		var app_v: Variant = sp.get("approach")
		return eval_blade_path(app_v as Dictionary if app_v is Dictionary else {}, t)
	if t <= t_app + t_str:
		var str_v: Variant = sp.get("strike")
		return eval_blade_path(str_v as Dictionary if str_v is Dictionary else {}, t - t_app)
	var rec_v: Variant = sp.get("recover")
	return eval_blade_path(rec_v as Dictionary if rec_v is Dictionary else {}, t - t_app - t_str)


static func _eval_rig_torso_xf(desc: RigKinematicsDesc, rig_state: Dictionary, yaw_t: float) -> Transform3D:
	var te := _v3(rig_state.get("torso_euler"), Vector3.ZERO)
	var bxf_v: Variant = rig_state.get("body_local_xf")
	var bxf: Transform3D = bxf_v as Transform3D if bxf_v is Transform3D else Transform3D(Basis.IDENTITY, desc.body_local_pos)
	var t_basis := Basis.from_euler(Vector3(te.x, yaw_t, te.z)).scaled(desc.torso_scale)
	return bxf * Transform3D(t_basis, desc.torso_local_pos)


## Compute Vesper world weapon Transform3D from POD rig_state + actor transform.
static func eval_vesper_weapon_xf(desc: RigKinematicsDesc, actor_xf: Transform3D, rig_state: Dictionary) -> Transform3D:
	var scaled_xf := Transform3D(actor_xf.basis.orthonormalized().scaled(desc.rig_scale), actor_xf.origin)
	var has_swing := _b(rig_state.get("has_swing"), false)
	if has_swing:
		var sp_v: Variant = rig_state.get("swing_path")
		var spd: Dictionary = sp_v as Dictionary if sp_v is Dictionary else {}
		var st := _f(rig_state.get("swing_t"), 0.0)
		var local_sp: Transform3D = eval_swing_path(spd, st)
		if _b(rig_state.get("swing_in_actor_space"), true):
			var ta := maxf(_f(spd.get("t_approach"), 0.05), 1e-4)
			var tb := maxf(_f(spd.get("t_strike"), 0.04), 1e-4)
			var tc := maxf(_f(spd.get("t_recover"), 0.14), 1e-4)
			var fy := _f(spd.get("from_yaw"), 0.0)
			var cy := _f(spd.get("contact_yaw"), fy)
			var yaw_t := cy
			if st <= ta:
				yaw_t = lerp_angle(fy, cy, quintic_smooth(clampf(st / ta, 0.0, 1.0)))
			elif st > ta + tb:
				yaw_t = lerp_angle(cy, 0.0, quintic_smooth(clampf((st - ta - tb) / tc, 0.0, 1.0)))
			var t_xf := _eval_rig_torso_xf(desc, rig_state, yaw_t)
			return scaled_xf * t_xf * local_sp * desc.weapon_spin_xf
		return local_sp
	var has_blade := _b(rig_state.get("has_blade_path"), false)
	if has_blade:
		var bp_v: Variant = rig_state.get("blade_path")
		var bpd: Dictionary = bp_v as Dictionary if bp_v is Dictionary else {}
		var bt := _f(rig_state.get("blade_t"), 0.0)
		var local_bp: Transform3D = eval_blade_path(bpd, bt)
		if _b(rig_state.get("blade_in_actor_space"), true):
			var dur := maxf(_f(bpd.get("duration"), 0.10), 1e-4)
			var u := clampf(bt / dur, 0.0, 1.0)
			var yaw_t := lerp_angle(_f(bpd.get("from_yaw"), 0.0), _f(bpd.get("to_yaw"), 0.0), quintic_smooth(u))
			var t_xf := _eval_rig_torso_xf(desc, rig_state, yaw_t)
			return scaled_xf * t_xf * local_bp * desc.weapon_spin_xf
		return local_bp
	# Authored clip evaluation (_clips + BASE_POSE) or guard pose:
	var guard_up := _b(rig_state.get("guard_up"), false)
	var attack_name := _s(rig_state.get("attack_name"), "")
	if guard_up:
		var guard_pos := Vector3(0.30, desc.hip_y * 0.60, -0.45)
		var guard_basis := Basis.from_euler(Vector3(deg_to_rad(-14.0), 0.0, deg_to_rad(58.0)))
		return scaled_xf * Transform3D(guard_basis, guard_pos)
	if not attack_name.is_empty():
		var clip_dict := resolve_clip_dict(desc, attack_name)
		var at := _f(rig_state.get("attack_time"), 0.0)
		if not clip_dict.is_empty():
			var keys_v: Variant = clip_dict.get("keys")
			if keys_v is Array and not (keys_v as Array).is_empty():
				var trail_v: Variant = clip_dict.get("trail")
				var ts0 := 0.0
				var ts1 := 1.0
				if trail_v is Array and (trail_v as Array).size() >= 2:
					ts0 = _f((trail_v as Array)[0], 0.0)
					ts1 = _f((trail_v as Array)[1], 1.0)
				var cdur := _f(clip_dict.get("duration"), 1.0)
				var hf := _f(rig_state.get("attack_hit_from"), 0.0)
				var ht := _f(rig_state.get("attack_hit_to"), 0.25)
				var adur := maxf(_f(rig_state.get("attack_dur"), 0.36), ht + 0.01)
				var t_clip := eval_clip_time(at, hf, ht, adur, ts0, ts1, cdur)
				return _eval_authored_clip_weapon_xf(desc, scaled_xf, rig_state, clip_dict, t_clip)
		var dur := maxf(_f(rig_state.get("attack_dur"), 0.36), 0.05)
		var u := clampf(at / dur, 0.0, 1.0)
		var base_yaw := 0.0
		var sweep_span := 1.15
		if attack_name.contains("SIDE_THRUST"):
			base_yaw = PI * 0.5 if (attack_name.ends_with("_L") or attack_name.ends_with("_l")) else -PI * 0.5
			sweep_span = 0.45
		elif attack_name.contains("BACK"):
			base_yaw = PI
			sweep_span = 0.55
		var sweep_yaw := lerpf(-sweep_span, sweep_span, quintic_smooth(u))
		if attack_name.ends_with("_L") or attack_name.ends_with("_l") or attack_name.contains("left"):
			sweep_yaw = -sweep_yaw
		var yaw_tot := base_yaw + sweep_yaw
		var atk_pos := Vector3(-sin(yaw_tot) * 0.40, desc.hip_y * 0.65, -cos(yaw_tot) * 0.40)
		var atk_basis := Basis.from_euler(Vector3(deg_to_rad(-84.0), yaw_tot, deg_to_rad(12.0)))
		return scaled_xf * Transform3D(atk_basis, atk_pos)
	# Idle carry pose (wlocal was stored in unscaled rig space)
	var wloc_v: Variant = rig_state.get("weapon_local_xf")
	var wlocal: Transform3D = wloc_v as Transform3D if wloc_v is Transform3D else Transform3D(Basis.from_euler(Vector3(0.25, 0.2, 0.4)), Vector3(0.25, desc.hip_y * 0.62, -0.15))
	return scaled_xf * wlocal


static func resolve_clip_dict(desc: RigKinematicsDesc, attack_name: String) -> Dictionary:
	if desc == null or attack_name.is_empty():
		return {}
	var clip_key := attack_name
	if clip_key.begins_with("slash_fwd:"):
		clip_key = clip_key.split(":", true, 1)[1]
	if not desc.clips.has(clip_key) and desc.action_to_clip.has(clip_key):
		clip_key = _s(desc.action_to_clip.get(clip_key), clip_key)
	var c_v: Variant = desc.clips.get(clip_key)
	return c_v as Dictionary if c_v is Dictionary else {}


static func eval_vesper_lunge_at(desc: RigKinematicsDesc, rig_state: Dictionary, elapsed: float) -> float:
	var lunge_d := _f(rig_state.get("lunge_distance"), 0.0)
	if lunge_d <= 0.001:
		return 0.0
	var aname := _s(rig_state.get("attack_name"), "")
	var hf := _f(rig_state.get("attack_hit_from"), 0.0)
	var ht := _f(rig_state.get("attack_hit_to"), 0.25)
	var adur := maxf(_f(rig_state.get("attack_dur"), 0.36), ht + 0.01)
	var clip_dict := resolve_clip_dict(desc, aname)
	if not clip_dict.is_empty():
		var trail_v: Variant = clip_dict.get("trail")
		var ts0 := 0.0
		var ts1 := 1.0
		if trail_v is Array and (trail_v as Array).size() >= 2:
			ts0 = _f((trail_v as Array)[0], 0.0)
			ts1 = _f((trail_v as Array)[1], 1.0)
		var cdur := _f(clip_dict.get("duration"), 1.0)
		var t_clip := eval_clip_time(elapsed, hf, ht, adur, ts0, ts1, cdur)
		var lcurve: Variant = clip_dict.get("lunge")
		if lcurve is Array and not (lcurve as Array).is_empty():
			var authored := eval_lunge_curve(lcurve as Array, cdur)
			if absf(authored) > 0.001:
				return eval_lunge_curve(lcurve as Array, t_clip) * lunge_d / absf(authored)
		if t_clip <= ts0:
			return 0.0
		return smoothstep(ts0, ts1, t_clip) * lunge_d
	return smoothstep(hf, ht, elapsed) * lunge_d if elapsed > hf else 0.0


static func eval_clip_time(elapsed: float, hit_from: float, hit_to: float, total: float,
		strike_x: float, strike_y: float, clip_dur: float) -> float:
	return VesperMath.eval_clip_time(elapsed, hit_from, hit_to, total, strike_x, strike_y, clip_dur)


static func eval_lunge_curve(curve: Array, t: float) -> float:
	return VesperMath.eval_lunge_curve(curve, t)


static func eval_pchip_keys(keys: Array, t: float, base_pose: Dictionary,
		key0_override: Dictionary = {}) -> Dictionary:
	return VesperMath.eval_pchip_keys(keys, t, base_pose, key0_override)


static func _eval_authored_clip_weapon_xf(desc: RigKinematicsDesc, scaled_xf: Transform3D,
		rig_state: Dictionary, clip_dict: Dictionary, t_clip: float) -> Transform3D:
	var keys := clip_dict.get("keys") as Array
	var k0_v: Variant = rig_state.get("key0_pose")
	var k0_ovr: Dictionary = k0_v as Dictionary if k0_v is Dictionary else {}
	var pose := eval_pchip_keys(keys, t_clip, desc.base_pose, k0_ovr)
	var ty := _f(pose.get("ty"), 0.0) + _f(rig_state.get("torso_turn_offset"), 0.0)
	var tx := _f(pose.get("tx"), 0.0)
	var tz := _f(pose.get("tz"), 0.0)
	var body_y := desc.hip_y * desc.lower_scale - _f(pose.get("crouch"), 0.0) * desc.lower_scale
	var bxf := Transform3D(Basis.from_euler(Vector3(-_f(pose.get("lean"), 0.0), 0.0, 0.0)), Vector3(0.0, body_y, 0.0))
	var t_basis := Basis.from_euler(Vector3(tx, ty, tz)).scaled(desc.torso_scale)
	var t_xf := bxf * Transform3D(t_basis, desc.torso_local_pos)
	var wr_pos := Vector3(_f(pose.get("wpx"), 0.0), _f(pose.get("wpy"), 0.0), _f(pose.get("wpz"), 0.0))
	var wr_eul := Vector3(_f(pose.get("wrx"), 0.0), _f(pose.get("wry"), 0.0), _f(pose.get("wrz"), 0.0))
	var wr_xf := Transform3D(Basis.from_euler(wr_eul).scaled(desc.weapon_root_scale), wr_pos)
	return scaled_xf * t_xf * wr_xf * desc.weapon_spin_xf


## Populate out_parts with world-space capsule specs for Vesper.
static func eval_vesper_hit_parts(desc: RigKinematicsDesc, actor_xf: Transform3D, rig_state: Dictionary, out_parts: Array) -> void:
	out_parts.clear()
	var lean_pitch := _f(rig_state.get("lean_pitch"), 0.0)
	var crouch := _f(rig_state.get("crouch"), 0.0)
	var torso_xf := actor_xf * Transform3D(Basis(Vector3.RIGHT, lean_pitch), Vector3(0.0, -crouch * 0.45, 0.0))
	var pelvis_xf := actor_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -crouch * 0.25, 0.0))
	for lp in desc.local_parts:
		var pd := lp as Dictionary
		var anchor := _sn(pd.get("anchor"), &"torso")
		var xf := actor_xf
		if anchor == &"torso":
			xf = torso_xf
		elif anchor == &"pelvis":
			xf = pelvis_xf
		out_parts.append({
			"a": xf * _v3(pd.get("a"), Vector3.ZERO),
			"b": xf * _v3(pd.get("b"), Vector3.UP),
			"r": _f(pd.get("r"), 0.35),
			"label": _s(pd.get("label"), "torso"),
			"part_id": _s(pd.get("part_id"), "torso"),
			"side": _f(pd.get("side"), 0.0),
		})


## Populate out_parts with world-space capsule specs for an enemy.
static func eval_enemy_hit_parts(desc: EnemyKinematicsDesc, enemy_xf: Transform3D, out_parts: Array) -> void:
	out_parts.clear()
	for lp in desc.local_parts:
		var pd := lp as Dictionary
		out_parts.append({
			"a": enemy_xf * _v3(pd.get("a"), Vector3.ZERO),
			"b": enemy_xf * _v3(pd.get("b"), Vector3.UP),
			"r": _f(pd.get("r"), 0.45),
			"label": _s(pd.get("label"), "body"),
			"part_id": _s(pd.get("part_id"), "body"),
			"side": _f(pd.get("side"), 0.0),
		})


## Evaluate enemy weapon Transform3D in world space from POD enemy state.
static func eval_enemy_weapon_xf(desc: EnemyKinematicsDesc, enemy_xf: Transform3D, enemy_state: Dictionary) -> Transform3D:
	if desc.enemy_id == "arc_sentinel":
		var clip := _s(enemy_state.get("clip"), "")
		var t := _f(enemy_state.get("clip_time"), 0.0)
		var cdata: Variant = desc.attack_samples.get(clip)
		if cdata is Dictionary:
			var xfs_v: Variant = (cdata as Dictionary).get("xfs")
			var xfs: Array = xfs_v as Array if xfs_v is Array else []
			var dur := maxf(_f((cdata as Dictionary).get("duration"), 0.9), 1e-4)
			if not xfs.is_empty():
				var u := clampf(t / dur, 0.0, 1.0)
				var fidx := u * float(xfs.size() - 1)
				var i0 := clampi(int(floorf(fidx)), 0, xfs.size() - 1)
				var i1 := clampi(i0 + 1, 0, xfs.size() - 1)
				var frac := fidx - float(i0)
				var lx0: Transform3D = xfs[i0]
				var lx1: Transform3D = xfs[i1]
				return enemy_xf * lx0.interpolate_with(lx1, frac)
	# MechDuelist or fallback: use live weapon_local_xf with dynamic slash arc if swinging
	var wloc_v: Variant = enemy_state.get("weapon_local_xf")
	var wloc: Transform3D = wloc_v as Transform3D if wloc_v is Transform3D else desc.weapon_local_xf
	if (desc.enemy_id == "mech_duelist" or desc.kind == "duelist") and _s(enemy_state.get("clip"), "") == "slash":
		var ct := _f(enemy_state.get("clip_time"), 0.0)
		var h0 := _f(enemy_state.get("attack_hit_from"), 0.14)
		var h1 := maxf(_f(enemy_state.get("attack_hit_to"), 0.56), h0 + 0.05)
		var u := clampf((ct - h0) / (h1 - h0), 0.0, 1.0)
		var sweep_ang := lerpf(-1.05, 1.15, u)
		var swing_b := Basis(Vector3.UP, sweep_ang) * Basis(Vector3.RIGHT, -1.25)
		var shoulder := Vector3(0.45, 1.65, -0.35)
		var sweep_xf := Transform3D(swing_b, shoulder + Vector3(sin(sweep_ang) * 0.45, 0.0, -cos(sweep_ang) * 0.65))
		return enemy_xf * sweep_xf
	return enemy_xf * wloc


## Compute blade world segment endpoints (base, tip) from transform and span (preserving basis scale).
static func blade_segment(xf: Transform3D, span: Vector2) -> Array:
	return [xf * Vector3(0.0, span.x, 0.0), xf * Vector3(0.0, span.y, 0.0)]


## POD 6-plane frustum test (matches TurnNativeBridge.sphere_in_frustum).
static func sphere_in_frustum_planes(center: Vector3, rad: float, planes: PackedFloat32Array) -> bool:
	var np := planes.size() >> 2
	if np <= 0:
		return true
	for p in np:
		var o := p << 2
		if planes[o] * center.x + planes[o + 1] * center.y + planes[o + 2] * center.z - planes[o + 3] > rad:
			return false
	return true


## POD 2D LOS blocked check (matches Vision.los_blocked_2d / TurnNative.los_blocked_2d).
static func los_blocked_2d_pod(ax: float, az: float, bx: float, bz: float, walls_f32: PackedFloat32Array, native_inst: RefCounted = null) -> bool:
	var n := walls_f32.size() >> 2
	if n <= 0:
		return false
	if native_inst != null and native_inst.has_method("los_blocked_2d"):
		return bool(native_inst.call("los_blocked_2d", ax, az, bx, bz, walls_f32))
	for i in n:
		var o := i << 2
		if _segments_cross_2d(ax, az, bx, bz, walls_f32[o], walls_f32[o + 1], walls_f32[o + 2], walls_f32[o + 3]):
			return true
	return false


static func _segments_cross_2d(ax: float, az: float, bx: float, bz: float, cx: float, cz: float, dx: float, dz: float) -> bool:
	var abx := bx - ax
	var abz := bz - az
	var cdx := dx - cx
	var cdz := dz - cz
	var denom := abx * cdz - abz * cdx
	if absf(denom) < 1e-7:
		return false
	var acx := cx - ax
	var acz := cz - az
	var t := (acx * cdz - acz * cdx) / denom
	if t <= 0.001 or t >= 0.999:
		return false
	var u := (acx * abz - acz * abx) / denom
	return u >= 0.0 and u <= 1.0


static func _tri_d2(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return p.distance_squared_to(a)
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return p.distance_squared_to(b)
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return p.distance_squared_to(a + ab * (d1 / (d1 - d3)))
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return p.distance_squared_to(c)
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return p.distance_squared_to(a + ac * (d2 / (d2 - d6)))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		return p.distance_squared_to(b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))))
	var denom := 1.0 / (va + vb + vc)
	return p.distance_squared_to(a + ab * (vb * denom) + ac * (vc * denom))


## Pure-math 6-plane perspective frustum builder from arbitrary 6-DOF camera Transform3D & cam_proj (tan_hx, tan_hy, near, far).
## Outward-pointing normals matching TurnNativeBridge.get_frustum_planes: n.dot(p) - d > rad => strictly outside.
static func build_frustum_planes(cxf: Transform3D, cam_proj: Vector4) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if cam_proj.x <= 0.0 or cam_proj.y <= 0.0 or cam_proj.w <= cam_proj.z:
		return out
	out.resize(24)
	var b := cxf.basis.orthonormalized()
	var t := cxf.origin
	var rx := b.x
	var ry := b.y
	var rz := b.z
	var tx := cam_proj.x
	var ty := cam_proj.y
	var near_z := cam_proj.z
	var far_z := cam_proj.w
	var inv_lx := 1.0 / sqrt(1.0 + tx * tx)
	var inv_ly := 1.0 / sqrt(1.0 + ty * ty)
	# 0: Near (local +Z, d = -near_z)
	out[0] = rz.x; out[1] = rz.y; out[2] = rz.z; out[3] = rz.dot(t) - near_z
	# 1: Far (local -Z, d = far_z)
	out[4] = -rz.x; out[5] = -rz.y; out[6] = -rz.z; out[7] = (-rz).dot(t) + far_z
	# 2: Right (local normalize(+1, 0, tx))
	var nr := (rx + rz * tx) * inv_lx
	out[8] = nr.x; out[9] = nr.y; out[10] = nr.z; out[11] = nr.dot(t)
	# 3: Left (local normalize(-1, 0, tx))
	var nl := (-rx + rz * tx) * inv_lx
	out[12] = nl.x; out[13] = nl.y; out[14] = nl.z; out[15] = nl.dot(t)
	# 4: Top (local normalize(0, +1, ty))
	var nt := (ry + rz * ty) * inv_ly
	out[16] = nt.x; out[17] = nt.y; out[18] = nt.z; out[19] = nt.dot(t)
	# 5: Bottom (local normalize(0, -1, ty))
	var nb := (-ry + rz * ty) * inv_ly
	out[20] = nb.x; out[21] = nb.y; out[22] = nb.z; out[23] = nb.dot(t)
	return out


## Exact point-in-frustum test matching Camera3D.is_position_in_frustum (supports full 6-DOF roll/pitch/yaw).
static func point_in_frustum_exact(pt: Vector3, cam_inv_xf: Transform3D, cam_proj: Vector4, cam_frustum: PackedFloat32Array) -> bool:
	if cam_proj.x > 0.0 and cam_proj.y > 0.0 and cam_proj.w > cam_proj.z:
		var loc := cam_inv_xf * pt
		var depth := -loc.z
		return depth >= cam_proj.z and depth <= cam_proj.w \
			and absf(loc.x) <= depth * cam_proj.x and absf(loc.y) <= depth * cam_proj.y
	return sphere_in_frustum_planes(pt, 0.0, cam_frustum)


static func _sphere_in_frustum_exact(center: Vector3, radius: float, cam_inv_xf: Transform3D, cam_proj: Vector4) -> bool:
	var c_loc := cam_inv_xf * center
	var tan_hx := cam_proj.x
	var tan_hy := cam_proj.y
	var near_z := cam_proj.z
	var real_far := cam_proj.w
	var depth := -c_loc.z
	if depth < near_z - radius or depth > real_far + radius:
		return false
	if depth >= near_z and depth <= real_far and absf(c_loc.x) <= depth * tan_hx and absf(c_loc.y) <= depth * tan_hy:
		return true
	# Bound the side-quad far distance locally around depth to prevent float32 cancellation on space_hull (far=28000)
	var far_z := minf(real_far, maxf(depth + radius + 32.0, 250.0))
	var nx := near_z * tan_hx
	var ny := near_z * tan_hy
	var fx := far_z * tan_hx
	var fy := far_z * tan_hy
	var n00 := Vector3(-nx, -ny, -near_z)
	var n10 := Vector3(nx, -ny, -near_z)
	var n11 := Vector3(nx, ny, -near_z)
	var n01 := Vector3(-nx, ny, -near_z)
	var f00 := Vector3(-fx, -fy, -far_z)
	var f10 := Vector3(fx, -fy, -far_z)
	var f11 := Vector3(fx, fy, -far_z)
	var f01 := Vector3(-fx, fy, -far_z)
	var r2 := radius * radius
	if _tri_d2(c_loc, n00, n10, n11) <= r2 or _tri_d2(c_loc, n00, n11, n01) <= r2:
		return true
	if _tri_d2(c_loc, f00, f11, f10) <= r2 or _tri_d2(c_loc, f00, f01, f11) <= r2:
		return true
	if _tri_d2(c_loc, n00, f00, f01) <= r2 or _tri_d2(c_loc, n00, f01, n01) <= r2:
		return true
	if _tri_d2(c_loc, n10, n11, f11) <= r2 or _tri_d2(c_loc, n10, f11, f10) <= r2:
		return true
	if _tri_d2(c_loc, n01, f01, f11) <= r2 or _tri_d2(c_loc, n01, f11, n11) <= r2:
		return true
	if _tri_d2(c_loc, n00, n10, f10) <= r2 or _tri_d2(c_loc, n00, f10, f00) <= r2:
		return true
	return false


## POD enemy visibility check: uses exact SimVisionCore triangle frustum clipping
## (100% single-source parity with live BodyVision.body_in_view for ALL enemy types)
## with sphere+capsule fallback only for headless mock enemies lacking visual meshes.
static func is_enemy_seen_pod(desc: EnemyKinematicsDesc, enemy_pos: Vector3, enemy_yaw: float,
		cam_pos: Vector3, cam_frustum: PackedFloat32Array, walls_f32: PackedFloat32Array,
		native_inst: RefCounted = null, vision_occlusion: bool = false,
		cam_inv_xf: Transform3D = Transform3D.IDENTITY, cam_proj: Vector4 = Vector4.ZERO) -> bool:
	var exf := Transform3D(Basis(Vector3.UP, enemy_yaw), enemy_pos)
	var center := exf * desc.vision_center_local
	if not desc.visual_pod_pieces.is_empty() and cam_frustum.size() >= 24:
		var scaled_exf := Transform3D(Basis(Vector3.UP, enemy_yaw).scaled(desc.rig_scale), enemy_pos)
		var frustum_planes := SimVisionCore.planes_from_f32(cam_frustum)
		var seen_exact := SimVisionCore.pieces_in_frustum_pod(scaled_exf, desc.visual_pod_pieces, frustum_planes)
		if not seen_exact:
			return false
		if vision_occlusion and los_blocked_2d_pod(cam_pos.x, cam_pos.z, center.x, center.z, walls_f32, native_inst):
			return false
		return true
	if not sphere_in_frustum_planes(center, desc.vision_radius, cam_frustum):
		return false
	var has_exact := cam_proj.x > 0.0 and cam_proj.y > 0.0 and cam_proj.w > cam_proj.z
	if has_exact and not _sphere_in_frustum_exact(center, desc.vision_radius, cam_inv_xf, cam_proj):
		return false
	if vision_occlusion and los_blocked_2d_pod(cam_pos.x, cam_pos.z, center.x, center.z, walls_f32, native_inst):
		return false
	return true


## Exact POD mirror of level.phase_visible(shard_phantom) across all levels (ground & space_hull).
static func is_phase_visible_pod(desc: EnemyKinematicsDesc, enemy_pos: Vector3, enemy_yaw: float,
		level_kind: String, cam_pos: Vector3, cam_frustum: PackedFloat32Array,
		cam_inv_xf: Transform3D, cam_proj: Vector4, solids: Array,
		level_geometry: RefCounted = null, on_deck: bool = false) -> bool:
	if on_deck and level_kind == "rooftop_parkour":
		return false
	var exf := Transform3D(Basis(Vector3.UP, enemy_yaw), enemy_pos)
	var ctr := exf * desc.vision_center_local
	if level_kind == "space_hull":
		return point_in_frustum_exact(ctr, cam_inv_xf, cam_proj, cam_frustum)
	if level_kind == "galleria" or level_kind == "city":
		for off: Vector3 in [Vector3.ZERO, Vector3(0.0, 1.5, 0.0), Vector3(-1.0, 0.2, 0.0), Vector3(1.0, 0.2, 0.0), Vector3(0.0, -1.3, 0.0)]:
			var pt := ctr + off
			if not point_in_frustum_exact(pt, cam_inv_xf, cam_proj, cam_frustum):
				continue
			var blocked := false
			for sb_v in solids:
				if sb_v is AABB and (sb_v as AABB).intersects_segment(cam_pos, pt) != null:
					blocked = true
					break
			if not blocked:
				return true
		return false
	var offsets: Array[Vector3]
	if level_kind == "city_street" or level_kind == "warehouse":
		offsets = [Vector3.ZERO, Vector3.UP, Vector3(-0.64, 0.0, 0.0), Vector3(0.64, 0.0, 0.0)]
	else:
		offsets = [Vector3(0.0, 0.45, 0.0), Vector3(0.0, 1.6, 0.0), Vector3(-0.75, 0.35, 0.0), Vector3(0.75, 0.35, 0.0)]
	var has_seg_clear := level_geometry != null and level_geometry.has_method("segment_clear")
	for off in offsets:
		var sample := ctr + off
		if not point_in_frustum_exact(sample, cam_inv_xf, cam_proj, cam_frustum):
			continue
		if has_seg_clear and not bool(level_geometry.call("segment_clear", cam_pos, sample)):
			continue
		return true
	return false


## POD blade vs static LevelGeometry check (matches PlayerBladeTerrain / BladeTerrain).
static func blade_blocked_by_terrain_pod(level_geometry: RefCounted, weapon_prev: Transform3D,
		weapon_curr: Transform3D, blade_span: Vector2, blade_proxy: RefCounted = null) -> bool:
	if level_geometry == null or not level_geometry.has_method("sweep_blade"):
		return false
	var pieces: Array = []
	var has_proxy_pieces := false
	if blade_proxy != null:
		var bp_pieces: Variant = blade_proxy.get("pieces")
		if bp_pieces is Array and not (bp_pieces as Array).is_empty():
			pieces = bp_pieces as Array
			has_proxy_pieces = true
	if pieces.is_empty():
		var y0 := blade_span.x
		var y1 := blade_span.y
		if absf(y1 - y0) < 0.05:
			y1 = y0 + 2.05
		pieces = [{"v": PackedVector3Array([Vector3(0.0, y0, 0.0), Vector3(0.0, y1, 0.0)])}]
	var radius := 0.0 if has_proxy_pieces else 0.06
	var tip_len := maxf(absf(blade_span.y), 0.5)
	var hit: Variant = level_geometry.call("sweep_blade", weapon_prev, weapon_curr, pieces, radius, tip_len)
	if hit is Dictionary:
		var hd := hit as Dictionary
		return hd.has("point") or float(hd.get("t", 1.0)) < 1.0
	return false


## Extract rig_state POD dictionary from a live Vesper rig on main thread (fast flat field copy).
static func capture_vesper_rig_state(rig: Object) -> Dictionary:
	if rig == null:
		return {
			"guard_up": false,
			"is_attacking": false,
			"attack_name": "",
			"attack_time": 0.0,
			"attack_dur": 0.36,
			"attack_hit_from": 0.0,
			"attack_hit_to": 0.36,
			"lunge_distance": 0.0,
			"has_swing": false,
			"has_blade_path": false,
			"swing_t": 0.0,
			"blade_t": 0.0,
			"lean_pitch": 0.0,
			"crouch": 0.0,
			"weapon_local_xf": Transform3D.IDENTITY,
		}
	var guard_up := _f(rig.get("guard"), 0.0) > 0.0
	if not guard_up and rig.has_method("is_guard_up"):
		guard_up = _b(rig.call("is_guard_up"), false)
	elif not guard_up:
		guard_up = _b(rig.get("_guard_up"), false)

	var is_atk := _b(rig.get("is_attacking"), false)
	var atk_name := _s(rig.get("attack_name"), _s(rig.get("_attack_name"), ""))
	var atk_time := _f(rig.get("attack_elapsed"), _f(rig.get("attack_time"), _f(rig.get("_attack_time"), 0.0)))
	var atk_dur := _f(rig.get("_attack_total"), _f(rig.get("_attack_duration"), 0.36))
	var hit_from := _f(rig.get("attack_hit_from"), 0.0)
	var hit_to := _f(rig.get("attack_hit_to"), atk_dur)
	var lunge_d := _f(rig.get("_lunge_distance"), 0.0)
	var lean := _f(rig.get("_lean_pitch"), 0.0)
	var crouch := _f(rig.get("_crouch"), 0.0)
	var w_local := Transform3D.IDENTITY
	if rig is Node3D and rig.get("weapon_xf") is Transform3D:
		var rn := rig as Node3D
		var rxf := rn.global_transform if rn.is_inside_tree() else rn.transform
		w_local = rxf.affine_inverse() * (rig.get("weapon_xf") as Transform3D)

	var sp_dict := {}
	var has_swing := false
	var swing_t := 0.0
	var sp: Variant = rig.get("_swing_path")
	if sp is Object and _b((sp as Object).get("active"), false):
		has_swing = true
		swing_t = _f((sp as Object).get("_t"), _f(rig.get("_swing_t"), 0.0))
		sp_dict = _capture_swing_path(sp as Object)

	var bp_dict := {}
	var has_blade := false
	var blade_t := 0.0
	var bp: Variant = rig.get("_blade_path")
	if bp is Object and _b((bp as Object).get("active"), false):
		has_blade = true
		blade_t = _f((bp as Object).get("_t"), _f(rig.get("_blade_t"), 0.0))
		bp_dict = _capture_blade_path(bp as Object)

	var torso_eul := Vector3.ZERO
	var torso_node: Variant = rig.get("torso")
	if torso_node is Node3D:
		torso_eul = (torso_node as Node3D).rotation
	var torso_turn := _f(rig.get("_torso_turn_offset"), 0.0)
	var body_lxf := Transform3D.IDENTITY
	var body_node: Variant = rig.get("body")
	if body_node is Node3D:
		body_lxf = (body_node as Node3D).transform
	var key0_pose: Dictionary = {}
	if is_atk:
		var cur_atk: Variant = rig.get("_attack")
		if cur_atk is Dictionary:
			var ak: Variant = (cur_atk as Dictionary).get("keys")
			if ak is Array and not (ak as Array).is_empty() and (ak as Array)[0] is Dictionary:
				var kp: Variant = ((ak as Array)[0] as Dictionary).get("p")
				if kp is Dictionary:
					key0_pose = (kp as Dictionary).duplicate()
	if key0_pose.is_empty():
		var sp_pose: Variant = rig.get("_smooth_pose")
		if sp_pose is Dictionary and not (sp_pose as Dictionary).is_empty():
			var spd := sp_pose as Dictionary
			lean = _f(spd.get("lean"), lean)
			crouch = _f(spd.get("crouch"), crouch)

	return {
		"guard_up": guard_up,
		"is_attacking": is_atk,
		"attack_name": atk_name,
		"attack_time": atk_time,
		"attack_dur": atk_dur,
		"attack_hit_from": hit_from,
		"attack_hit_to": hit_to,
		"lunge_distance": lunge_d,
		"torso_euler": torso_eul,
		"torso_turn_offset": torso_turn,
		"body_local_xf": body_lxf,
		"key0_pose": key0_pose,
		"has_swing": has_swing,
		"swing_path": sp_dict,
		"swing_t": swing_t,
		"swing_in_actor_space": true,
		"has_blade_path": has_blade,
		"blade_path": bp_dict,
		"blade_t": blade_t,
		"blade_in_actor_space": true,
		"lean_pitch": lean,
		"crouch": crouch,
		"weapon_local_xf": w_local,
	}


static func _capture_blade_path(bp: Object) -> Dictionary:
	# Supports both cubic (p0..p3) and live CampaignRig BladePath (_from_pos, _ctl, _to_pos, _dur)
	if bp.get("_dur") != null or bp.get("_from_pos") != null:
		var p0 := _v3(bp.get("_from_pos"), Vector3.ZERO)
		var ctl := _v3(bp.get("_ctl"), p0)
		var p3 := _v3(bp.get("_to_pos"), p0)
		var q0_v: Variant = bp.get("_from_q")
		var q1_v: Variant = bp.get("_to_q")
		return {
			"duration": maxf(_f(bp.get("_dur"), 0.10), 1e-4),
			"p0": p0,
			"p1": p0.lerp(ctl, 2.0 / 3.0),
			"p2": p3.lerp(ctl, 2.0 / 3.0),
			"p3": p3,
			"q0": q0_v if q0_v is Quaternion else Quaternion.IDENTITY,
			"q1": q1_v if q1_v is Quaternion else Quaternion.IDENTITY,
			"from_yaw": _f(bp.get("_from_yaw"), 0.0),
			"to_yaw": _f(bp.get("_to_yaw"), 0.0),
		}
	return {
		"duration": _f(bp.get("duration"), 0.15),
		"p0": _v3(bp.get("p0"), Vector3.ZERO),
		"p1": _v3(bp.get("p1"), Vector3.ZERO),
		"p2": _v3(bp.get("p2"), Vector3.ZERO),
		"p3": _v3(bp.get("p3"), Vector3.ZERO),
		"q0": bp.get("q0") if bp.get("q0") is Quaternion else Quaternion.IDENTITY,
		"q1": bp.get("q1") if bp.get("q1") is Quaternion else Quaternion.IDENTITY,
	}


static func _capture_swing_path(sp: Object) -> Dictionary:
	if sp.get("_ta") != null or sp.get("_pre_pos") != null:
		var ta := maxf(_f(sp.get("_ta"), 0.05), 1e-4)
		var tb := maxf(_f(sp.get("_tb"), 0.04), 1e-4)
		var tc := maxf(_f(sp.get("_tc"), 0.14), 1e-4)
		var p_from := _v3(sp.get("_from_pos"), Vector3.ZERO)
		var p_ctl := _v3(sp.get("_ctl"), p_from)
		var p_pre := _v3(sp.get("_pre_pos"), p_from)
		var p_post := _v3(sp.get("_post_pos"), p_pre)
		var p_hold := _v3(sp.get("_hold_pos"), p_from)
		var q_from_v: Variant = sp.get("_from_q")
		var q_con_v: Variant = sp.get("_contact_q")
		var q_from: Quaternion = q_from_v as Quaternion if q_from_v is Quaternion else Quaternion.IDENTITY
		var q_con: Quaternion = q_con_v as Quaternion if q_con_v is Quaternion else q_from
		return {
			"t_approach": ta,
			"t_strike": tb,
			"t_recover": tc,
			"from_yaw": _f(sp.get("_from_yaw"), 0.0),
			"contact_yaw": _f(sp.get("_contact_yaw"), 0.0),
			"approach": {
				"duration": ta, "p0": p_from, "p1": p_from.lerp(p_ctl, 2.0 / 3.0),
				"p2": p_pre.lerp(p_ctl, 2.0 / 3.0), "p3": p_pre, "q0": q_from, "q1": q_con,
			},
			"strike": {
				"duration": tb, "p0": p_pre, "p1": p_pre.lerp(p_post, 1.0 / 3.0),
				"p2": p_pre.lerp(p_post, 2.0 / 3.0), "p3": p_post, "q0": q_con, "q1": q_con,
			},
			"recover": {
				"duration": tc, "p0": p_post, "p1": p_post.lerp(p_hold, 1.0 / 3.0),
				"p2": p_post.lerp(p_hold, 2.0 / 3.0), "p3": p_hold, "q0": q_con, "q1": q_from,
			},
		}
	var app: Variant = sp.get("approach")
	var strk: Variant = sp.get("strike")
	var rec: Variant = sp.get("recover")
	return {
		"t_approach": _f(sp.get("t_approach"), 0.08),
		"t_strike": _f(sp.get("t_strike"), 0.12),
		"t_recover": _f(sp.get("t_recover"), 0.14),
		"approach": _capture_blade_path(app as Object) if app is Object else {},
		"strike": _capture_blade_path(strk as Object) if strk is Object else {},
		"recover": _capture_blade_path(rec as Object) if rec is Object else {},
	}
