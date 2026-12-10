extends RefCounted
## 关卡内随机怪物防穿模与边界审计器（供全部 10 关 level.gd 在真实 CPU 渲染管线下直接调用）。

const ActorSep = preload("res://core/actor_separation.gd")
const OVERLAP_TOL := 0.025


static func is_enabled() -> bool:
	for a in OS.get_cmdline_user_args():
		if a == "--random-monster-collision-test":
			return true
	return false


static func seed_for_level(level_idx: int) -> int:
	var base_seed := 20261209
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--monster-seed="):
			base_seed = int(a.trim_prefix("--monster-seed="))
	return base_seed + level_idx * 7919


static func build_mixed_roster(rng: RandomNumberGenerator, count: int = 7) -> Array[String]:
	# 强制包含 2 只 Wheel Sentry (同种测试) + Arc + Duelist + Shard (全种类异种交叉测试)，其余位置用 RNG 随机抽取并打乱
	var roster: Array[String] = ["wheel", "wheel", "arc", "duelist", "shard"]
	var pool := ["wheel", "arc", "duelist"]
	while roster.size() < count:
		roster.append(pool[rng.randi_range(0, pool.size() - 1)])
	for i in range(roster.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := roster[i]
		roster[i] = roster[j]
		roster[j] = tmp
	return roster


## 将测试刷怪点或玩家站位安全吸附到导航可行走区域（避免随机采样落入圆柱罐、箱体或掩体内部导致 nav.move_slide 锁死）。
static func snap_to_walkable(nav: Object, desired: Vector3, fallback_center: Vector3, idx: int = 0, clearance := 1.32) -> Vector3:
	if nav == null or not nav.has_method("can_stand"):
		return desired
	if bool(nav.call("can_stand", desired, clearance)):
		return desired
	var bases := [desired, fallback_center]
	var radii := [1.6, 3.0, 5.0, 8.0, 12.0, 18.0, 26.0, 36.0]
	for b in bases:
		for r in radii:
			for k in 16:
				var ang := float(k) * (TAU / 16.0) + float(idx) * 0.618034
				var cand := Vector3(b.x + cos(ang) * r, desired.y, b.z + sin(ang) * r)
				if bool(nav.call("can_stand", cand, clearance)):
					return cand
	return desired

static func begin_audit(level_id: String, level_idx: int, seed_val: int, zero_g := false) -> Dictionary:
	return {
		"active": true,
		"level_id": level_id,
		"level_index": level_idx,
		"seed": seed_val,
		"zero_g": zero_g,
		"frames": 0,
		"active_enemy_peak": 0,
		"pairs_checked": 0,
		"same_kind_pairs_checked": 0,
		"cross_kind_pairs_checked": 0,
		"overlaps": 0,
		"same_kind_overlaps": 0,
		"cross_kind_overlaps": 0,
		"out_of_bounds": 0,
		"nan_inf": 0,
		"min_clearance_ratio": INF,
		"worst_deficit": 0.0,
		"worst_pair": "",
		"species_seen": {},
		"pair_stats": {},
	}


static func _canonical_pair(a: String, b: String) -> String:
	return (a + "×" + b) if a <= b else (b + "×" + a)


static func record_step(audit: Dictionary, enemies: Array, bounds_check := Callable()) -> void:
	if audit.is_empty() or not bool(audit.get("active", false)):
		return
	audit["frames"] = int(audit["frames"]) + 1
	var zero_g := bool(audit.get("zero_g", false))
	var shapes: Array[Dictionary] = []
	var sp_seen: Dictionary = audit["species_seen"]
	for e in enemies:
		if not (e is Object):
			continue
		var sh := ActorSep.live_enemy_collision_shape(e as Object)
		if not bool(sh.get("active", false)):
			continue
		var p: Vector3 = sh["center"] if zero_g else sh["pos"]
		if not p.is_finite():
			audit["nan_inf"] = int(audit["nan_inf"]) + 1
			continue
		var eid := String(sh["enemy_id"])
		sp_seen[eid] = int(sp_seen.get(eid, 0)) + 1
		if bounds_check.is_valid():
			var ok_b: bool = bool(bounds_check.call(e, sh["pos"] as Vector3))
			if not ok_b:
				audit["out_of_bounds"] = int(audit["out_of_bounds"]) + 1
		shapes.append(sh)

	var n := shapes.size()
	if n > int(audit["active_enemy_peak"]):
		audit["active_enemy_peak"] = n

	var pstats: Dictionary = audit["pair_stats"]
	for i in range(n - 1):
		var si := shapes[i]
		var cari: Object = si["car"]
		var ri := float(si["r"])
		var hi := float(si["h"])
		var idi := String(si["enemy_id"])
		for j in range(i + 1, n):
			var sj := shapes[j]
			var carj: Object = sj["car"]
			if (cari != null or carj != null) and cari != carj:
				continue
			if not zero_g:
				if not ActorSep.vertical_overlaps(si["pos"] as Vector3, hi, sj["pos"] as Vector3, float(sj["h"])):
					continue
			var rj := float(sj["r"])
			var req := ri + rj
			var dist := 0.0
			if zero_g:
				dist = (si["center"] as Vector3).distance_to(sj["center"] as Vector3)
			else:
				var pi: Vector3 = si["pos"]
				var pj: Vector3 = sj["pos"]
				dist = Vector2(pi.x - pj.x, pi.z - pj.z).length()
			var idj := String(sj["enemy_id"])
			var same_k := (idi == idj)
			audit["pairs_checked"] = int(audit["pairs_checked"]) + 1
			if same_k:
				audit["same_kind_pairs_checked"] = int(audit["same_kind_pairs_checked"]) + 1
			else:
				audit["cross_kind_pairs_checked"] = int(audit["cross_kind_pairs_checked"]) + 1
			var pkey := _canonical_pair(idi, idj)
			if not pstats.has(pkey):
				pstats[pkey] = {
					"min_dist": dist,
					"required": req,
					"samples": 1,
					"overlaps": 0,
				}
			else:
				var rec: Dictionary = pstats[pkey]
				rec["min_dist"] = minf(float(rec["min_dist"]), dist)
				rec["required"] = maxf(float(rec["required"]), req)
				rec["samples"] = int(rec["samples"]) + 1
			var ratio := dist / maxf(req, 1e-4)
			if ratio < float(audit["min_clearance_ratio"]):
				audit["min_clearance_ratio"] = ratio
			if dist < req - OVERLAP_TOL:
				var deficit := req - dist
				audit["overlaps"] = int(audit["overlaps"]) + 1
				if same_k:
					audit["same_kind_overlaps"] = int(audit["same_kind_overlaps"]) + 1
				else:
					audit["cross_kind_overlaps"] = int(audit["cross_kind_overlaps"]) + 1
				var rec2: Dictionary = pstats[pkey]
				rec2["overlaps"] = int(rec2["overlaps"]) + 1
				if deficit > float(audit["worst_deficit"]):
					audit["worst_deficit"] = deficit
					audit["worst_pair"] = "%s (dist=%.4f < req=%.4f)" % [pkey, dist, req]
