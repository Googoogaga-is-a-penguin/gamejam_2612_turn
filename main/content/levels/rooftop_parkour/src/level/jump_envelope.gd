extends RefCounted
class_name RooftopJumpEnvelope
## 楼顶跑酷 · 跳跃射程包络（纯解析 + 逐帧积分，无场景依赖）。
##
## 用**游戏代码的默认参数**回答一个问题：从边缘全速起跳，最多能跨多远？
## 所有长度都是真实米，速度/加速度是米制；和 P 面板用的是同一把尺子。
##
## 假设（与关卡验收口径一致）：
##   · 全程按住前进，水平速度恒为 move.speed（5.2 m/s）；不转向、不斜跳、
##     不后退，空中不减速。
##   · 无攻击：攻击前冲 / 后摇 / 命中停顿都不参与；落地硬直 land_time 只影响
##     落地后的下一次起跳，不影响空中段。
##   · 起跳输入在**起跳边缘**按下；jump.takeoff_time（0.10 s）内机体仍在台面
##     高度前进（游戏行为，不是物理下落），这 0.52 m 计入射程。
##   · 二段跳 = 垂直速度重置为 +sqrt(2·g·h)（不是叠加），AIR 中任意时刻可触发，
##     包括下落中；只有一次。
##   · 冲刺在起跳同帧按下（游戏允许 TAKEOFF 中冲刺）；水平位移按 mech_rig 的
##     衰减曲线逐帧积分（∫v dt = dash.distance），不是简单叠加在跑速上。
##     冲刺冷却允许时立即再冲，最多 dashes 次。
##   · 落点 = 轨迹**第一次向下穿越**目标高度（目标平台从远端边缘开始）。
##     跨空隙时可以低于目标高度（空隙里没有楼板），但不能低于
##     target − jump.height，否则二段跳也拉不回来。
##   · 不模拟游戏里 top − 0.10 世界单位（5.5 cm）的台面吸附容差（偏保守），
##     也不模拟机体胶囊 / 墙体 / 雨风等。
##   · 游戏用渲染帧 dt 推进（player.step(delta)），所以射程与帧率有关。默认取
##     dt = 1/120 与 1/60 两种积分里**较大**的那个（对关卡更安全）。
##
## 参数来源：优先读场景树根下的 P 服务节点（楼顶关卡运行时由 services.start()
## 挂到 root），拿不到时退回 P 的默认值（见 P_DEFAULTS，与 params.gd 一致）。
## 需要显式注入时调用 use_params(P)。

const DT_120 := 1.0 / 120.0
const DT_60 := 1.0 / 60.0
## 二段跳时机主搜索步长（秒）。随后在最优格点 ±1 格内以 0.001 s 细化。
const SEARCH_STEP := 0.01
const REFINE_STEP := 0.001
const MAX_FRAMES := 4000

## params.gd 的默认值（真实米）。只在拿不到 P 服务节点时使用；
## 探针会逐项和 P.getm() 比对，保证这份镜像不会漂移。
const P_DEFAULTS := {
	"move.speed": 5.2,
	"jump.gravity": 10.0,
	"jump.height": 2.0,
	"jump.takeoff_time": 0.10,
	"jump.land_time": 0.22,
	"jump.double_jump": true,
	"dash.distance": 3.0,
	"dash.duration": 0.28,
	"dash.cooldown": 0.80,
}

static var _injected_params: Object = null


# ------------------------------------------------------------------ params
## 显式注入参数源（P 服务节点或任何有 getm/getb 的对象）。传 null 取消。
static func use_params(p: Object) -> void:
	_injected_params = p


static func _params() -> Object:
	if _injected_params != null and is_instance_valid(_injected_params):
		return _injected_params
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		for node in (loop as SceneTree).root.get_children():
			if node.has_method("getm") and node.has_method("jump_velocity"):
				return node
	return null


static func _m(path: String, dflt: float) -> float:
	var p := _params()
	if p != null:
		return float(p.getm(path))
	return dflt


static func _b(path: String, dflt: bool) -> bool:
	var p := _params()
	if p != null and p.has_method("getb"):
		return bool(p.getb(path))
	return dflt


## 当前生效的参数快照（米制）。探针/报告直接打印它。
static func params_snapshot() -> Dictionary:
	var g := _m("jump.gravity", float(P_DEFAULTS["jump.gravity"]))
	var h := _m("jump.height", float(P_DEFAULTS["jump.height"]))
	return {
		"speed": _m("move.speed", float(P_DEFAULTS["move.speed"])),
		"gravity": g,
		"jump_height": h,
		"jump_velocity": sqrt(maxf(0.001, 2.0 * g * h)),
		"takeoff": _m("jump.takeoff_time", float(P_DEFAULTS["jump.takeoff_time"])),
		"land": _m("jump.land_time", float(P_DEFAULTS["jump.land_time"])),
		"double_jump": _b("jump.double_jump", bool(P_DEFAULTS["jump.double_jump"])),
		"dash_distance": _m("dash.distance", float(P_DEFAULTS["dash.distance"])),
		"dash_duration": _m("dash.duration", float(P_DEFAULTS["dash.duration"])),
		"dash_cooldown": _m("dash.cooldown", float(P_DEFAULTS["dash.cooldown"])),
	}


# ------------------------------------------------------------------ public
## 该高差下的极限水平距离（米）。
## drop_m 向下为正、rise_m 向上为正，二选一；同时给出时按净高差 rise_m − drop_m
## 处理。air_jumps 是**总跳跃次数**（含起跳）：2 = 起跳 + 二段跳（默认），
## 1 = 只跳一次；超过游戏上限（2，或 double_jump 关闭时 1）会被夹紧。
## dashes = 可用冲刺次数（默认 1）。
static func max_gap_m(drop_m: float, rise_m: float, air_jumps := 2, dashes := 1) -> float:
	return float(simulate(drop_m, rise_m, air_jumps, dashes).get("distance_m", 0.0))


## 留出 tol_m 余量的建议间距（米），不会小于 0。
static func max_gap_m_with_tolerance(drop_m: float, rise_m: float, tol_m := 2.0) -> float:
	return maxf(0.0, max_gap_m(drop_m, rise_m) - tol_m)


## 完整模拟：搜索最优二段跳时机（0.01 s 主搜索），返回逐段数据。
## 结果字典字段：
##   reachable / distance_m / distance_120_m / distance_60_m / recommended_gap_m
##   target_y_m / drop_m / rise_m / air_jumps / dashes / dt
##   takeoff_s / takeoff_distance_m / airtime_s / total_time_s
##   air_jump_time_s / air_jump_height_m / air_jump_vy_mps
##   peak_height_m / peak_time_s / dash_count / dash_bonus_m
##   landing {t,x,y,frame} / phases [{name,t0,t1,dx_m,dy_m,peak_m}]
##   dash_windows [{t0,t1,x0,x1,distance_m}]
static func simulate(drop_m: float, rise_m: float, air_jumps := 2, dashes := 1) -> Dictionary:
	var cfg := params_snapshot()
	var cap := 2 if bool(cfg["double_jump"]) else 1
	var jumps := clampi(air_jumps, 1, cap)
	var n_dash := maxi(dashes, 0)
	var target := float(rise_m) - float(drop_m)
	var r120 := _finalize(_search(target, jumps, n_dash, DT_120, cfg),
		drop_m, rise_m, jumps, n_dash, cfg, DT_120)
	var r60 := _finalize(_search(target, jumps, n_dash, DT_60, cfg),
		drop_m, rise_m, jumps, n_dash, cfg, DT_60)
	var d120 := float(r120.get("distance_m", 0.0))
	var d60 := float(r60.get("distance_m", 0.0))
	if not bool(r120.get("reachable", false)) and not bool(r60.get("reachable", false)):
		var miss := r120.duplicate(true)
		miss["distance_120_m"] = 0.0
		miss["distance_60_m"] = 0.0
		miss["distance_m"] = 0.0
		miss["recommended_gap_m"] = 0.0
		return miss
	var best: Dictionary = r120 if d120 >= d60 else r60
	best = best.duplicate(true)
	best["distance_120_m"] = d120
	best["distance_60_m"] = d60
	best["distance_m"] = maxf(d120, d60)
	best["recommended_gap_m"] = maxf(0.0, float(best["distance_m"]) - 2.0)
	return best


## 指定帧率的模拟（探针用同一帧率和同一输入时机做逐点对比）。
static func simulate_at(dt: float, drop_m: float, rise_m: float,
		air_jumps := 2, dashes := 1) -> Dictionary:
	var cfg := params_snapshot()
	var cap := 2 if bool(cfg["double_jump"]) else 1
	var jumps := clampi(air_jumps, 1, cap)
	var n_dash := maxi(dashes, 0)
	var target := float(rise_m) - float(drop_m)
	return _finalize(_search(target, jumps, n_dash, dt, cfg),
		drop_m, rise_m, jumps, n_dash, cfg, dt)


static func _finalize(run: Dictionary, drop_m: float, rise_m: float, jumps: int,
		n_dash: int, cfg: Dictionary, dt: float) -> Dictionary:
	var target := float(rise_m) - float(drop_m)
	if run.is_empty():
		return {
			"reachable": false, "landed": false, "distance_m": 0.0,
			"target_y_m": target, "drop_m": drop_m, "rise_m": rise_m,
			"air_jumps": jumps, "dashes": n_dash, "dt": dt, "cfg": cfg,
			"reason": "目标高度超过二段跳可达范围（target > 2·jump.height）或网格内无解",
		}
	var out := run.duplicate(true)
	out["reachable"] = true
	out["drop_m"] = drop_m
	out["rise_m"] = rise_m
	out["air_jumps"] = jumps
	out["dashes"] = n_dash
	out["dt"] = dt
	out["cfg"] = cfg
	out["recommended_gap_m"] = maxf(0.0, float(out["distance_m"]) - 2.0)
	return out


# ------------------------------------------------------------------ search
static func _search(target_y: float, jumps: int, dashes: int, dt: float,
		cfg: Dictionary) -> Dictionary:
	if jumps < 2:
		return _run(target_y, jumps, dashes, dt, -1.0, cfg)
	var takeoff: float = cfg["takeoff"]
	var arc0 := _takeoff_end_time(takeoff, dt)
	var v0: float = cfg["jump_velocity"]
	var g: float = cfg["gravity"]
	var h: float = cfg["jump_height"]
	# 二段跳后还能摸到目标高度的最晚时刻：y(t) = target − h（下落根）。
	var low := target_y - h
	if low > h + 1e-6:
		return {}
	var disc := v0 * v0 - 2.0 * g * low
	if disc < -1e-6:
		return {}
	var hi := arc0 + (v0 + sqrt(maxf(0.0, disc))) / g + 2.0 * dt
	var best := {}
	var at := arc0
	while at <= hi + 1e-9:
		var r := _run(target_y, jumps, dashes, dt, at, cfg)
		if bool(r.get("landed", false)) \
				and (best.is_empty() or float(r["distance_m"]) > float(best["distance_m"])):
			best = r
		at += SEARCH_STEP
	if best.is_empty():
		return {}
	# 在最优格点附近细化，避免 0.01 s 网格把极限低估几厘米。
	var center := float(best["air_jump_time_s"])
	var fine := center - SEARCH_STEP
	while fine <= center + SEARCH_STEP + 1e-9:
		var r2 := _run(target_y, jumps, dashes, dt, fine, cfg)
		if bool(r2.get("landed", false)) \
				and float(r2["distance_m"]) > float(best["distance_m"]):
			best = r2
		fine += REFINE_STEP
	return best


## 复刻 rig 的浮点累加：takeoff_time/dt 恰好是整数时，累加结果常常略小于
## 目标值，真实游戏会多等一帧（120 Hz 是 13 帧＝0.1083 s，60 Hz 是 7 帧＝0.1167 s）。
static func _takeoff_end_time(takeoff: float, dt: float) -> float:
	var t := 0.0
	var jump_t := 0.0
	while jump_t < takeoff and t < 5.0:
		jump_t += dt
		t += dt
	return t


# ------------------------------------------------------------------ one run
## 逐帧复刻 mech_rig.advance()：先输入（二段跳/冲刺），再 vertical（TAKEOFF/AIR），
## 再 horizontal（冲刺曲线 / 匀速）。水平位移与垂直位移互不影响。
static func _run(target_y: float, jumps: int, dashes: int, dt: float,
		air_t: float, cfg: Dictionary) -> Dictionary:
	var speed: float = cfg["speed"]
	var g: float = cfg["gravity"]
	var v0: float = cfg["jump_velocity"]
	var takeoff: float = cfg["takeoff"]
	var dash_dist: float = cfg["dash_distance"]
	var dash_dur: float = maxf(0.01, cfg["dash_duration"])
	var dash_cd: float = cfg["dash_cooldown"]
	var air_resets := maxi(0, jumps - 1)

	var y := 0.0
	var vy := 0.0
	var x := 0.0
	var state := "TAKEOFF"
	var jump_t := 0.0
	var dash_time := 0.0
	var dash_cd_left := 0.0
	var dash_used := 0
	var air_used := 0
	var armed := air_resets == 0
	var peak := 0.0
	var peak_t := 0.0
	var land_t := -1.0
	var land_x := 0.0
	var land_frame := -1
	var air_time_s := -1.0
	var air_x := 0.0
	var air_height := 0.0
	var air_vy_before := 0.0
	var takeoff_end_t := -1.0
	var takeoff_end_x := 0.0
	var dash_windows: Array = []
	var dash_total := 0.0
	var frame := 0

	while frame < MAX_FRAMES:
		var t := float(frame) * dt
		# ---- 输入边界（player.gd 在 rig.advance 之前处理）
		if air_resets > 0 and air_used < air_resets and air_t >= 0.0 \
				and state == "AIR" and t + 1e-9 >= air_t:
			air_vy_before = vy
			air_height = y
			air_x = x
			air_time_s = t
			vy = v0
			state = "AIR"
			jump_t = 0.0
			air_used += 1
			armed = air_used >= air_resets
		if dash_used < dashes and dash_cd_left <= 0.0 and state != "GROUND":
			dash_time = dash_dur
			dash_cd_left = dash_cd
			dash_used += 1
			dash_windows.append({"t0": t, "x0": x, "distance_m": 0.0})
		dash_cd_left = maxf(0.0, dash_cd_left - dt)

		# ---- 垂直（_advance_jump）
		match state:
			"TAKEOFF":
				jump_t += dt
				if jump_t >= takeoff:
					state = "AIR"
					jump_t = 0.0
					vy = v0
					takeoff_end_t = t + dt
					takeoff_end_x = x
			"AIR":
				var y_prev := y
				vy -= g * dt
				y += vy * dt
				if y > peak:
					peak = y
					peak_t = t + dt
				if armed and vy < 0.0 and y_prev > target_y and y <= target_y:
					y = target_y
					land_t = t + dt
					land_frame = frame + 1
					# 本帧的水平位移还没结算，land_x 在下面补齐

		# ---- 水平（dash 曲线 / 匀速）
		if dash_time > 0.0:
			var dash_t := 1.0 - dash_time / dash_dur
			var dash_speed: float = speed + maxf(dash_dist / dash_dur - speed, 0.0) \
				* 3.0 * pow(1.0 - dash_t, 2.0)
			var step := minf(dt, dash_time)
			x += dash_speed * step
			dash_total += dash_speed * step
			dash_time = maxf(0.0, dash_time - step)
			if not dash_windows.is_empty():
				var w: Dictionary = dash_windows[dash_windows.size() - 1]
				w["distance_m"] = float(w["distance_m"]) + dash_speed * step
				w["t1"] = t + step
				w["x1"] = x
		else:
			x += speed * dt

		frame += 1
		if land_t >= 0.0:
			land_x = x
			break

	if land_t < 0.0:
		return {"landed": false, "distance_m": 0.0, "dt": dt, "air_jumps": jumps,
			"dashes": dashes, "target_y_m": target_y}

	if takeoff_end_t < 0.0:
		takeoff_end_t = land_t
		takeoff_end_x = land_x
	var air_start := takeoff_end_t
	var phases: Array = [{
		"name": "takeoff", "t0": 0.0, "t1": takeoff_end_t,
		"dx_m": takeoff_end_x, "dy_m": 0.0, "peak_m": 0.0,
	}]
	if air_time_s >= 0.0:
		phases.append({
			"name": "air1", "t0": air_start, "t1": air_time_s,
			"dx_m": air_x - takeoff_end_x,
			"dy_m": air_height, "peak_m": peak,
		})
		phases.append({
			"name": "air2", "t0": air_time_s, "t1": land_t,
			"dx_m": land_x - air_x,
			"dy_m": target_y - air_height, "peak_m": peak,
		})
	else:
		phases.append({
			"name": "air1", "t0": air_start, "t1": land_t,
			"dx_m": land_x - takeoff_end_x, "dy_m": target_y,
			"peak_m": peak,
		})
	var dash_bonus := 0.0
	for w: Dictionary in dash_windows:
		dash_bonus += float(w["distance_m"]) - speed * (float(w["t1"]) - float(w["t0"]))
	return {
		"landed": true,
		"reachable": true,
		"distance_m": land_x,
		"target_y_m": target_y,
		"dt": dt,
		"air_jumps": jumps,
		"dashes": dashes,
		"takeoff_s": takeoff_end_t,
		"takeoff_distance_m": takeoff_end_x,
		"airtime_s": land_t - air_start,
		"total_time_s": land_t,
		"air_jump_time_s": air_time_s,
		"air_jump_height_m": air_height,
		"air_jump_vy_mps": air_vy_before,
		"peak_height_m": peak,
		"peak_time_s": peak_t,
		"dash_count": dash_used,
		"dash_distance_m": dash_total,
		"dash_bonus_m": dash_bonus,
		"landing": {"t": land_t, "x": land_x, "y": target_y, "frame": land_frame},
		"phases": phases,
		"dash_windows": dash_windows,
	}
