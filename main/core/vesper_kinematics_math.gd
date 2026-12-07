extends RefCounted
## Pure mathematical helpers shared identically between live MechRig/CampaignRig
## and deterministic DetSimWorld/SimKinematics (no class_name so prepare_game copies cleanly).


static func eval_clip_time(elapsed: float, hit_from: float, hit_to: float, total: float,
		strike_x: float, strike_y: float, clip_dur: float) -> float:
	if elapsed < hit_from:
		return lerpf(0.0, strike_x, elapsed / maxf(hit_from, 0.001))
	if elapsed < hit_to:
		var progress := inverse_lerp(hit_from, hit_to, elapsed)
		return lerpf(strike_x, strike_y, progress)
	var recovery := clampf(inverse_lerp(hit_to, total, elapsed), 0.0, 1.0)
	return lerpf(strike_y, clip_dur, recovery)


static func eval_lunge_curve(curve: Array, t: float) -> float:
	if curve.is_empty():
		return 0.0
	if t <= float(curve[0][0]):
		return float(curve[0][1])
	for i in curve.size() - 1:
		if t >= float(curve[i][0]) and t <= float(curve[i + 1][0]):
			var u: float = (t - float(curve[i][0])) / maxf(float(curve[i + 1][0]) - float(curve[i][0]), 0.0001)
			u = u * u * (3.0 - 2.0 * u)
			return lerpf(float(curve[i][1]), float(curve[i + 1][1]), u)
	return float(curve[curve.size() - 1][1])


static func _pchip_key_value(keys: Array, i: int, ch: String, base_pose: Dictionary,
		key0_override: Dictionary) -> float:
	var k: Dictionary = keys[i] as Dictionary
	var p: Dictionary = k.get("p") as Dictionary if k.get("p") is Dictionary else {}
	if i == 0 and not key0_override.is_empty():
		if p.has(ch):
			return float(p[ch]) if (p[ch] is float or p[ch] is int) else float(base_pose.get(ch, 0.0))
		if key0_override.has(ch):
			return float(key0_override[ch]) if (key0_override[ch] is float or key0_override[ch] is int) else float(base_pose.get(ch, 0.0))
	if p.has(ch):
		return float(p[ch]) if (p[ch] is float or p[ch] is int) else 0.0
	return float(base_pose.get(ch, 0.0))


static func _pchip_key_tangent(keys: Array, i: int, ch: String, base_pose: Dictionary,
		key0_override: Dictionary) -> float:
	var n := keys.size()
	if i <= 0 or i >= n - 1:
		return 0.0
	var vm := _pchip_key_value(keys, i - 1, ch, base_pose, key0_override)
	var vi := _pchip_key_value(keys, i, ch, base_pose, key0_override)
	var vp := _pchip_key_value(keys, i + 1, ch, base_pose, key0_override)
	var tm := float((keys[i - 1] as Dictionary)["t"])
	var ti := float((keys[i] as Dictionary)["t"])
	var tp := float((keys[i + 1] as Dictionary)["t"])
	var dm := (vi - vm) / maxf(ti - tm, 0.0001)
	var dp := (vp - vi) / maxf(tp - ti, 0.0001)
	if dm * dp <= 0.0:
		return 0.0
	var lim := 3.0 * minf(absf(dm), absf(dp))
	return clampf(0.5 * (dm + dp), -lim, lim)


## Canonical Fritsch-Carlson PCHIP keyframe evaluator shared by live MechRig and DetSimWorld.
static func eval_pchip_keys(keys: Array, t: float, base_pose: Dictionary,
		key0_override: Dictionary = {}) -> Dictionary:
	if keys.is_empty():
		return base_pose.duplicate()
	var n := keys.size()
	if n == 1:
		var out_one := base_pose.duplicate()
		if not key0_override.is_empty():
			out_one.merge(key0_override, true)
		var p0_only: Variant = (keys[0] as Dictionary).get("p")
		if p0_only is Dictionary:
			out_one.merge(p0_only as Dictionary, true)
		return out_one
	var seg := 0
	for i in range(n - 1):
		if t <= float((keys[i + 1] as Dictionary)["t"]):
			seg = i
			break
		seg = i
	var a: Dictionary = keys[seg] as Dictionary
	var b: Dictionary = keys[seg + 1] as Dictionary
	var span := maxf(float(b["t"]) - float(a["t"]), 0.0001)
	var u := clampf((t - float(a["t"])) / span, 0.0, 1.0)
	var u2 := u * u
	var u3 := u2 * u
	var h00 := 2.0 * u3 - 3.0 * u2 + 1.0
	var h10 := u3 - 2.0 * u2 + u
	var h01 := -2.0 * u3 + 3.0 * u2
	var h11 := u3 - u2
	var out := {}
	for ch_v in base_pose.keys():
		var ch := str(ch_v)
		var va := _pchip_key_value(keys, seg, ch, base_pose, key0_override)
		var vb := _pchip_key_value(keys, seg + 1, ch, base_pose, key0_override)
		var m0 := _pchip_key_tangent(keys, seg, ch, base_pose, key0_override)
		var m1 := _pchip_key_tangent(keys, seg + 1, ch, base_pose, key0_override)
		out[ch_v] = h00 * va + h10 * (m0 * span) + h01 * vb + h11 * (m1 * span)
	return out
