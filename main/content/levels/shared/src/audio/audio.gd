extends Node
## Snd — 运行时合成 + 双耳空间混音总线。
##
## 没有任何音频文件：所有波形都由 `Synth` 用振荡器/噪声 + 双二阶滤波 + 包络算出来，
## 缓存成 PackedFloat32Array，再由这里逐样本混音成**立体声**输出。
##
## 空间化不是"引擎摆位"，是自己按物理建模做的双耳线索：
##   ILD  双耳声级差（等功率摆位）
##   ITD  双耳时间差（远耳最多 ~0.65 ms，短历史缓冲插值）
##   头部阴影  远耳一阶低通（越偏侧越闷）
##   前后线索  声源在背后时整体变闷 + 轻微衰减（近似耳廓方向滤波）
##   距离  1/(1+d/d0) 衰减 + 空气吸收低通（越远越闷）
##   遮挡  视线被墙挡住 → 更闷更小（用关卡墙段做 2D 视线判定）
##   多普勒  按声源/听者径向相对速度改播放速率（343 m/s）
## 这些量每 64 个样本更新一次，逐样本只做取包 + 插值 + 两个一阶滤波。
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

const SynthKit = preload("res://src/audio/synth.gd")

const SR := 12000
const BLK := 64
const MAX_VOICES := 32
const FULL_TIER := 12         # 音量大/近的 12 个声部走完整双耳处理，其余走廉价通道
## 听阈：远场衰减后的有效振幅低于此值的声部**不进入混音**。
## 单发音在生成前就被拒绝（不占声部），循环音转入 dormant（只推进播放位置、
## 零采样成本、优先被抢占），进入可听范围后立刻无缝恢复。
const AUDIBLE_MIN_GAIN := 0.012
## 输出级软限幅：只在峰值超过膝盖时收一点，保证 Master 总线不因多声部叠加硬削。
const OUT_KNEE := 0.72
const OUT_CEIL := 0.985
const VARIANTS := 4
const UNIT_DIST := 12.0
const ATTEN_POWER := 1.0
const AIR_DIST := 90.0
const KIND_UNIT_DIST := {
	"police_siren": 20.0,
	"target_ascent": 22.0,
	"target_beacon": 16.0,
	"car_horn": 14.0,
	"laser": 14.0,
	"qi": 14.0,
	"arrow_whistle": 14.0,
	"arrow_hit": 14.0,
	"shuriken_fly": 14.0,
}
const KIND_MIN_MAX_DIST := {
	"police_siren": 115.0,
	"target_ascent": 120.0,
	"target_beacon": 100.0,
	"laser": 75.0,
	"qi": 75.0,
	"arrow_whistle": 75.0,
	"arrow_hit": 75.0,
	"shuriken_fly": 75.0,
}
const LOOP_TRIM_KINDS := {"arrow_whistle": true, "shuriken_fly": true}
const SOUND_SPEED := 343.0
const ITD_MAX_SMP := 8.0

const PRIO := {"step": 1, "hit": 2, "swing": 2, "swing_light": 2, "swing_heavy": 2, "arrow": 3,
	"arrow_whistle": 3, "arrow_hit": 3, "clang": 3, "qi": 2, "laser": 3, "shuriken": 3, "shuriken_fly": 3,
	"sentry_charge": 3, "sentry_break": 3,
	"slam": 3, "death": 2, "player_death": 4, "parry": 3, "chime": 2, "ping": 3, "gaze_alert": 4,
	# 玩家动作 / UI / 胜利：绝不被环境循环抢占
	"jump": 3, "land": 3, "dash": 3, "parry_ready": 4, "ui_ping": 4, "victory": 5, "broadcast_ping": 4,
	# 环境与机械循环：低优先级，只占空闲声部
	"rain": 1, "thunder": 3, "hover_engine": 1, "car_horn": 2, "police_siren": 2,
	"target_beacon": 2, "board_cue": 2, "target_ascent": 4,
	"airlock_burst": 3, "airlock_wind": 1, "thruster_jet": 1, "hub_hum": 1,
	"aa_lock": 3, "aa_offline": 3, "stern_rumble": 1, "dock_beacon": 2,
	"wind_shear": 2, "sword_scrape": 3, "ship_ignite": 4, "blade_charge": 3, "low_energy_alarm": 3,
	"sword_whistle": 3, "ship_boom": 4, "reactor_alarm": 4, "whiteout_boom": 5}

## 前景音色：动作、战斗、载具、演出与 UI 反馈 —— 近处必须清楚、默认压过环境。
const FG_KINDS := {"step": true, "swing_light": true, "swing_heavy": true, "hit": true,
	"clang": true, "parry": true, "parry_ready": true, "land": true, "jump": true, "dash": true,
	"qi": true, "qi_loop": true, "slam": true, "death": true, "player_death": true,
	"arrow_whistle": true, "arrow_hit": true, "shuriken_fly": true, "laser": true, "gaze_alert": true,
	"police_siren": true, "car_horn": true, "thruster_jet": true, "target_beacon": true,
	"board_cue": true, "sentry_charge": true, "sentry_break": true, "armor_snap": true,
	"ui_ping": true, "broadcast_ping": true, "victory": true, "chime": true,
	"aa_lock": true, "aa_offline": true, "airlock_burst": true, "sword_scrape": true,
	"blade_charge": true, "low_energy_alarm": true, "sword_whistle": true, "ship_boom": true,
	"reactor_alarm": true, "whiteout_boom": true,
	"cargo_radio": true, "cargo_alarm": true, "fabricator_servo": true,
	"fabricator_contact": true, "fabricator_transfer": true}
## 背景音色：环境底噪 / 持续氛围 —— 默认被压在前景之下，不抢脚步与刀风。
## 未列出的音色一律按前景处理（反馈类音效占多数）。
const BG_KINDS := {"rain": true, "thunder": true, "hover_engine": true, "hub_hum": true,
	"stern_rumble": true, "dock_beacon": true, "airlock_wind": true, "target_ascent": true,
	"ship_ignite": true, "wind_shear": true, "crane_motor_loop": true, "energy_eye_hum_loop": true}


class V:
	var id := 0
	var kind := ""
	var buf: PackedFloat32Array
	var n := 0
	var idx := 0.0
	var rate := 1.0
	var base_rate := 1.0        # 调用方给定的基准播放速率（多普勒/距离音高在其上叠加）
	var loop := false
	var alive := true
	var global_sound := false   # 2D / UI / 环境底噪：不参与距离衰减与听阈剔除
	var dormant := false        # 循环音在听阈之外：只推进播放位置，不混音
	var gain := 1.0
	var prio := 1
	var pos := Vector3.ZERO
	var prev_pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var node: Node3D = null
	var g_l := 0.7
	var g_r := 0.7
	var c_l := 0.6
	var c_r := 0.6
	var d_l := 0.0
	var d_r := 0.0
	var lp_l := 0.0
	var lp_r := 0.0
	var itd := 0.0
	var shadow_l := 1.0
	var shadow_r := 1.0
	var atend := 0.0
	var hist: PackedFloat32Array
	var hi := 0
	var fade_out_from := -1
	var tier := 0
	var cf := 0.6
	var unit_dist := -1.0
	var max_dist_override := -1.0


var listener_pos := Vector3.ZERO
var listener_basis := Basis.IDENTITY

var master := 0.85
var vol_step := 1.0
var vol_swing := 1.0
var vol_arrow := 1.0
var max_dist := 90.0
var spatial := true
var occlusion := true
var doppler_scale := 1.0
var muted := false

## 前景 / 背景两条独立总线（设置里各有一条滑块）。
## fg = 动作 / 战斗 / 车辆 / UI 反馈；bg = 环境底噪与持续氛围。
## 常量是"默认混音比例"，滑杆是玩家自己的 0..1 倍率。
const FG_MIX := 1.45
const BG_MIX := 0.52
var fg_volume := 0.9
var bg_volume := 0.6

var last_mix_usec := 0
var last_peak := 0.0
var voice_peak := 0

var _voices: Array = []
var _by_id: Dictionary = {}
var _cache: Dictionary = {}
var _loop_trim_cache: Dictionary = {}
var _next_id := 1
var _rng := RandomNumberGenerator.new()
var _player: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _wall_segs: Array = []
var _prev_listener := Vector3.ZERO
var _listener_vel := Vector3.ZERO
var _tmp_l := PackedFloat32Array()
var _tmp_r := PackedFloat32Array()
var _out := PackedVector2Array()
var _var_counter := 0
var _silent_frames := 0
var reverb_mix := 0.22
# Schroeder 混响状态（12 kHz 下按 44.1k 的经典延时等比缩短）
const CB1 := 424
const CB2 := 440
const AP1 := 61
var _cb1 := PackedFloat32Array()
var _cb2 := PackedFloat32Array()
var _ap1 := PackedFloat32Array()
var _ci1 := 0
var _ci2 := 0
var _ai1 := 0


func _ready() -> void:
	_rng.seed = 0x5EEDA0D1
	_player = AudioStreamPlayer.new()
	_player.name = "BinauralOut"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(SR)
	gen.buffer_length = 0.14
	_player.stream = gen
	_player.bus = &"Master"
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback()
	_cb1.resize(CB1)
	_cb2.resize(CB2)
	_ap1.resize(AP1)
	process_priority = 127
	_start_prewarm()


# ------------------------------------------------------------------ 波形预热
## 合成是逐样本的纯数学（~50–350ms/变体），在游戏里首次触发某个变体会卡帧。
## 在后台线程里把全部 kind × VARIANTS 预先合成好；主线程只收结果。
## 声部播放时若缓存还没好，就用已经合完的其它变体顶上，绝不在帧内合成。
var _prewarm_thread: Thread = null
var _prewarm_result: Dictionary = {}
var _prewarm_kinds: Array = ["step", "swing_light", "swing_heavy", "arrow_whistle",
	"arrow_hit", "clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
	"laser", "slam", "death", "player_death", "chime", "ping", "gaze_alert",
	"hover_engine", "police_siren", "car_horn", "target_beacon", "target_ascent", "board_cue"]


func _start_prewarm() -> void:
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null and sess.has_meta(&"snd_wave_cache"):
		var shared: Variant = sess.get_meta(&"snd_wave_cache")
		if shared is Dictionary and (shared as Dictionary).size() >= 60:
			_cache = shared as Dictionary
			# 烘焙音色库是旧的峰值归一化结果：后台线程里按 RMS 重拉一遍，
			# 免得首次触发某个变体时才在帧内归一化、造成卡顿。
			_prewarm_thread = Thread.new()
			_prewarm_thread.start(_normalize_bank_worker.bind(_cache.duplicate()))
			return
	for k in ["step", "swing_light", "hit", "clang"]:
		_wave(k, 0)
	_prewarm_thread = Thread.new()
	_prewarm_thread.start(_prewarm_worker)


func is_prewarming() -> bool:
	return _prewarm_thread != null and _prewarm_thread.is_alive()


func finish_prewarm() -> void:
	if _prewarm_thread != null:
		_prewarm_thread.wait_to_finish()
		_prewarm_thread = null
		for key in _prewarm_result:
			_cache[key] = _prewarm_result[key]
			_normalized[key] = true
		_prewarm_result.clear()
		var sess := get_node_or_null("/root/TurnSession")
		if sess != null:
			sess.set_meta(&"snd_wave_cache", _cache)
		print("[snd] prewarm done: %d waves cached" % _cache.size())


func _prewarm_worker() -> void:
	var out: Dictionary = {}
	for k in _prewarm_kinds:
		for v in VARIANTS:
			out["%s#%d" % [k, v]] = SynthKit.samples(k, v)
	_prewarm_result = out


## 烘焙音色库的归一化：与 _prewarm_worker 共用同一条后台线程通道。
func _normalize_bank_worker(bank: Dictionary) -> void:
	var out: Dictionary = {}
	for key in bank:
		var buf = bank[key]
		if buf is PackedFloat32Array and not (buf as PackedFloat32Array).is_empty():
			out[key] = SynthKit.normalize_wave(buf)
		else:
			out[key] = buf
	for k in _prewarm_kinds:
		var k0: String = "%s#0" % k
		if not out.has(k0):
			out[k0] = SynthKit.samples(k, 0)
	_prewarm_result = out


func _collect_prewarm() -> void:
	if _prewarm_thread != null and not _prewarm_thread.is_alive():
		finish_prewarm()


func _exit_tree() -> void:
	if _prewarm_thread != null:
		_prewarm_thread.wait_to_finish()
		_prewarm_thread = null


func set_arena(arena: Dictionary) -> void:
	_wall_segs = arena.get("walls", [])


func sync_params() -> void:
	master = P.getf("audio.master")
	vol_step = P.getf("audio.step_volume")
	vol_swing = P.getf("audio.swing_volume")
	vol_arrow = P.getf("audio.arrow_volume")
	max_dist = P.getf("audio.max_distance")
	spatial = P.getb("audio.spatial")
	occlusion = P.getb("audio.occlusion")
	doppler_scale = P.getf("audio.doppler")
	fg_volume = _param_volume("audio.fg_volume", fg_volume)
	bg_volume = _param_volume("audio.bg_volume", bg_volume)
	muted = master <= 0.001


## 读 0..1 的音量参数；参数表里没有这一项时（旧存档 / 旧运行时）退回默认值。
func _param_volume(path: String, fallback: float) -> float:
	if P == null or not P.has_method("value"):
		return clampf(fallback, 0.0, 1.0)
	var v: Variant = P.value(path)
	if v == null:
		return clampf(fallback, 0.0, 1.0)
	return clampf(float(v), 0.0, 1.0)


## 总线增益：前景默认明显高于背景（约 3 倍），两条滑块各自独立缩放。
func _bus_gain(kind: String) -> float:
	if BG_KINDS.has(kind):
		return BG_MIX * bg_volume
	return FG_MIX * fg_volume


# ------------------------------------------------------------------ 波形缓存
func _wave(kind: String, variant: int) -> PackedFloat32Array:
	var key := "%s#%d" % [kind, variant]
	if _cache.has(key):
		_normalize_cached(key)
		return _cache[key]
	for v in VARIANTS:
		var alt := "%s#%d" % [kind, v]
		if _cache.has(alt):
			_normalize_cached(alt)
			_cache[key] = _cache[alt]
			return _cache[alt]
	if _prewarm_thread != null:
		var silent := PackedFloat32Array()
		silent.resize(64)
		return silent
	var buf: PackedFloat32Array = SynthKit.samples(kind, variant)
	_cache[key] = buf
	_normalized[key] = true
	return buf


## 统一响度基线：烘焙音色库（cooked bank）是旧的峰值归一化结果，不能直接信；
## 取用时按 RMS 再拉一次（幂等，已归一化的波形增益 ≈ 1）。
var _normalized: Dictionary = {}


func _normalize_cached(key: String) -> void:
	if _normalized.has(key):
		return
	var buf: PackedFloat32Array = _cache[key]
	if not buf.is_empty():
		_cache[key] = SynthKit.normalize_wave(buf)
	_normalized[key] = true


func _pick_variant() -> int:
	_var_counter += 1
	return _var_counter % VARIANTS


# ------------------------------------------------------------------ 播放 API
func play_at(kind: String, pos: Vector3, opts := {}) -> int:
	if muted:
		return 0
	# 听阈剔除：远到（乘上增益后）已经听不见的单发音根本不该占声部。
	# global=true（UI / 环境底噪 / 过场演出）不受距离影响，也永远不会被剔除。
	var is_global := bool(opts.get("global", false))
	if not is_global:
		var amp := _distance_atten(pos, kind, opts) * float(opts.get("gain", 1.0)) * _kind_gain(kind)
		if amp < AUDIBLE_MIN_GAIN:
			return 0
	var v := _alloc(kind, opts)
	if v == null:
		return 0
	# play_at 的 pos 之前完全没用上：_alloc 只认 opts.pos，缺省是原点，
	# 于是脚步/挥刀/命中全被钉在场景中心，走到边缘就听不见。
	v.pos = pos
	v.prev_pos = pos
	v.buf = _wave(kind, _pick_variant())
	v.n = v.buf.size()
	return v.id


## 2D / UI 音效：固定以听者为位置播放，不做距离衰减。
func play_2d(kind: String, opts := {}) -> int:
	var o: Dictionary = opts.duplicate()
	o["global"] = true
	return play_at(kind, listener_pos, o)


func loop_on(kind: String, node: Node3D, opts := {}) -> int:
	if muted or node == null:
		return 0
	var v := _alloc(kind, opts)
	if v == null:
		return 0
	var buf := _wave(kind, _pick_variant())
	if LOOP_TRIM_KINDS.has(kind):
		buf = _trim_loop_buffer(kind, buf)
	v.buf = buf
	v.n = v.buf.size()
	v.loop = true
	v.node = node
	v.pos = node.global_position
	v.prev_pos = v.pos
	return v.id


## 运行中调整某个声部的音量（环境循环随强度/威胁度变化）。
func set_gain(id: int, gain: float) -> void:
	var v: V = _by_id.get(id)
	if v != null:
		v.gain = maxf(gain, 0.0)


## 声部是否还在混音（被抢占/自然结束后循环音需要重新挂载）。
func is_playing(id: int) -> bool:
	var v: V = _by_id.get(id)
	return v != null and v.alive


## 运行中调整某个声部的基准播放速率（能量枢纽频率、慢动作剑啸等）。
func set_rate(id: int, rate: float) -> void:
	var v: V = _by_id.get(id)
	if v != null:
		v.base_rate = clampf(rate, 0.25, 4.0)


func unit_distance_for(kind: String, opts := {}) -> float:
	var ov := float(opts.get("unit_dist", opts.get("unit_size", -1.0)))
	if ov > 0.0:
		return ov
	return float(KIND_UNIT_DIST.get(kind, UNIT_DIST))


func max_distance_for(kind: String, opts := {}) -> float:
	var ov := float(opts.get("max_distance", opts.get("max_dist", -1.0)))
	if ov > 0.0:
		return ov
	var min_k := float(KIND_MIN_MAX_DIST.get(kind, 0.0))
	return maxf(max_dist, min_k) if max_dist > 0.01 else min_k


static func _atten_for(d: float, udist: float, mdist: float) -> float:
	if mdist > 0.0 and d > mdist:
		return 0.0
	var u := maxf(udist, 0.1)
	var base := pow(u / (u + maxf(d, 0.0)), ATTEN_POWER)
	if mdist > 0.0:
		var fade_start := mdist * 0.92
		if d > fade_start:
			base *= clampf((mdist - d) / maxf(mdist - fade_start, 0.001), 0.0, 1.0)
	return base


## 距离衰减（与 _update_spatial 同一公式），用于生成前的听阈判断。
func _distance_atten(pos: Vector3, kind := "", opts := {}) -> float:
	var d := pos.distance_to(listener_pos)
	return _atten_for(d, unit_distance_for(kind, opts), max_distance_for(kind, opts))


## 弹道循环音裁剪：去掉录音声头/声尾死寂段（如 arrow_whistle/shuriken_fly 3s 音频前 0.4-0.9s 无声），
## 加短淡入淡出并重拉 RMS，确保子弹一发射立即可闻。
func _trim_loop_buffer(kind: String, buf: PackedFloat32Array) -> PackedFloat32Array:
	if buf.size() < int(SR * 0.35):
		return buf
	var key := "%s:%d" % [kind, buf.size()]
	if _loop_trim_cache.has(key):
		return _loop_trim_cache[key]
	var peak := 0.0
	for s in buf:
		peak = maxf(peak, absf(s))
	if peak < 1e-5:
		return buf
	var thr := peak * 0.08
	var first := -1
	var last := -1
	for i in buf.size():
		if absf(buf[i]) >= thr:
			if first < 0:
				first = i
			last = i
	if first < 0 or (last - first) < int(SR * 0.12):
		return buf
	var pad := int(SR * 0.025)
	first = maxi(0, first - pad)
	last = mini(buf.size() - 1, last + pad)
	if first <= int(SR * 0.08) and (buf.size() - 1 - last) <= int(SR * 0.15):
		_loop_trim_cache[key] = buf
		return buf
	var sliced := buf.slice(first, last + 1)
	var fade := mini(int(SR * 0.015), sliced.size() / 4)
	for i in fade:
		var w := float(i + 1) / float(fade + 1)
		sliced[i] *= w
		sliced[sliced.size() - 1 - i] *= w
	sliced = SynthKit.normalize_wave(sliced)
	_loop_trim_cache[key] = sliced
	return sliced


func set_pos(id: int, pos: Vector3) -> void:
	var v: V = _by_id.get(id)
	if v != null:
		v.pos = pos


func stop(id: int) -> void:
	var v: V = _by_id.get(id)
	if v == null:
		return
	if v.loop:
		# 循环音的 idx 可能因为长期「听不到」而远超缓冲区长度：
		# 先绕回一个周期内，否则会把缓冲区撑到几万个样本、尾巴还会取到越界样本
		v.idx = _wrap_idx(v.idx, v.buf.size())
		# 30 ms 线性淡出，避免咔哒
		var need := int(v.idx) + int(SR * 0.03) + 1
		if need > v.buf.size():
			var ext := v.buf
			ext.resize(need)
			v.buf = ext
			v.n = need
		v.loop = false
		v.fade_out_from = int(v.idx)
	else:
		v.alive = false


func stop_all() -> void:
	for v in _voices:
		v.alive = false
	_voices.clear()
	_by_id.clear()


func _alloc(kind: String, opts: Dictionary) -> V:
	var alive_n := 0
	for q in _voices:
		if q.alive:
			alive_n += 1
	var prio: int = int(opts.get("prio", PRIO.get(kind, 1)))
	if alive_n >= MAX_VOICES:
		var worst: V = null
		var worst_key := 1e9
		for q in _voices:
			if not q.alive:
				continue
			# 听阈外的循环音优先被抢占（-8），其次才看优先级与音量
			var key: float = float(q.prio) - (8.0 if q.dormant else 0.0)
			if key < worst_key or (is_equal_approx(key, worst_key) and q.gain < worst.gain):
				worst = q
				worst_key = key
		if worst == null or float(prio) <= worst_key:
			return null
		worst.alive = false
		_by_id.erase(worst.id)
	var v := V.new()
	v.id = _next_id
	_next_id += 1
	v.kind = kind
	v.prio = prio
	v.pos = opts.get("pos", Vector3.ZERO)
	v.prev_pos = v.pos
	v.gain = float(opts.get("gain", 1.0))
	v.rate = float(opts.get("rate", 1.0))
	v.base_rate = v.rate
	v.global_sound = bool(opts.get("global", false))
	v.unit_dist = float(opts.get("unit_dist", opts.get("unit_size", -1.0)))
	v.max_dist_override = float(opts.get("max_distance", opts.get("max_dist", -1.0)))
	v.hist = PackedFloat32Array()
	v.hist.resize(32)
	_voices.append(v)
	_by_id[v.id] = v
	voice_peak = maxi(voice_peak, alive_n + 1)
	return v


# ------------------------------------------------------------------ 主循环
func _process(delta: float) -> void:
	if _prewarm_thread != null:
		_collect_prewarm()
	# 两条音量滑块要能实时生效：每帧重新读（两次字典查表，成本可忽略）。
	fg_volume = _param_volume("audio.fg_volume", fg_volume)
	bg_volume = _param_volume("audio.bg_volume", bg_volume)
	if _pb == null or muted:
		return
	var t0 := Time.get_ticks_usec()
	_update_listener(delta)
	var avail := _pb.get_frames_available()
	if avail <= 0:
		return
	avail = mini(avail, int(SR * 0.14))
	if _tmp_l.size() < avail:
		_tmp_l.resize(avail)
		_tmp_r.resize(avail)
	if _out.size() != avail:
		_out.resize(avail)
	# 没有任何声部时直接推静音（省掉整条混音链与混响）
	if _voices.is_empty():
		_silent_frames += 1
		if _silent_frames > 45:
			_cb1.fill(0.0)
			_cb2.fill(0.0)
			_ap1.fill(0.0)
			for i in avail:
				_out[i] = Vector2.ZERO
			_pb.push_buffer(_out)
			last_peak = 0.0
			last_mix_usec = Time.get_ticks_usec() - t0
			return
	else:
		_silent_frames = 0
	_tmp_l.fill(0.0)
	_tmp_r.fill(0.0)
	var done := 0
	while done < avail:
		var n: int = mini(BLK, avail - done)
		for v in _voices:
			if v.alive:
				_update_spatial(v, float(n) / float(SR))
		_assign_tiers()
		for v in _voices:
			if v.alive:
				_render(v, n, done)
		done += n
	var m := master * 1.15
	var peak := 0.0
	var rv: float = clampf(P.getf("audio.reverb"), 0.0, 1.0)
	for i in avail:
		var l := _tmp_l[i] * m
		var r := _tmp_r[i] * m
		var dry_l := l
		var dry_r := r
		if rv > 0.001:
			# 两条梳状滤波器（带阻尼）+ 一条全通
			var mono := (l + r) * 0.5
			var d1: float = _cb1[_ci1]
			_cb1[_ci1] = mono + d1 * 0.72
			_ci1 = (_ci1 + 1) % CB1
			var d2: float = _cb2[_ci2]
			_cb2[_ci2] = mono + d2 * 0.66
			_ci2 = (_ci2 + 1) % CB2
			var wet: float = (d1 + d2) * 0.5
			var ap: float = _ap1[_ai1]
			var ap_out: float = -wet * 0.5 + ap
			_ap1[_ai1] = wet + ap * 0.5
			_ai1 = (_ai1 + 1) % AP1
			l = dry_l + ap_out * rv
			r = dry_r + ap_out * rv
		l = l / (1.0 + 0.35 * absf(l))
		r = r / (1.0 + 0.35 * absf(r))
		l = _soft_knee(l)
		r = _soft_knee(r)
		peak = maxf(peak, maxf(absf(l), absf(r)))
		_out[i] = Vector2(l, r)
	last_peak = peak
	_pb.push_buffer(_out)
	var dead: Array = []
	for v in _voices:
		if not v.alive:
			dead.append(v)
	for v in dead:
		_voices.erase(v)
		_by_id.erase(v.id)
	last_mix_usec = Time.get_ticks_usec() - t0


## 只有最响的若干声部走完整双耳处理，其余走廉价通道（保 CPU）
func _assign_tiers() -> void:
	var sorted: Array = []
	for v in _voices:
		if v.alive:
			sorted.append(v)
	sorted.sort_custom(func(a, b): return (a.g_l + a.g_r) > (b.g_l + b.g_r))
	for i in sorted.size():
		sorted[i].tier = 0 if i < FULL_TIER else 1


func _update_listener(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		listener_pos = cam.global_position
		listener_basis = cam.global_transform.basis
	var dt := maxf(delta, 1.0 / 240.0)
	_listener_vel = (listener_pos - _prev_listener) / dt
	_prev_listener = listener_pos


func _update_spatial(v: V, dt: float) -> void:
	var p: Vector3 = v.pos
	if v.node != null:
		if not is_instance_valid(v.node):
			v.alive = false
			return
		p = v.node.global_position
	v.vel = (p - v.prev_pos) / maxf(dt, 1e-4)
	v.prev_pos = p
	v.pos = p
	# 2D / UI / 环境底噪：固定以听者为参照，永不衰减、永不被听阈剔除
	if v.global_sound:
		v.dormant = false
		v.atend = 1.0
		v.g_l = 0.85
		v.g_r = 0.85
		v.c_l = 0.6
		v.c_r = 0.6
		v.cf = 0.6
		v.itd = 0.0
		v.d_l = 0.0
		v.d_r = 0.0
		v.shadow_l = 1.0
		v.shadow_r = 1.0
		v.rate = v.base_rate
		return
	var rel := p - listener_pos
	var d := rel.length()
	var udist := v.unit_dist if v.unit_dist > 0.0 else float(KIND_UNIT_DIST.get(v.kind, UNIT_DIST))
	var mdist := v.max_dist_override if v.max_dist_override > 0.0 else max_distance_for(v.kind)
	if mdist > 0.0 and d > mdist:
		v.dormant = true
		v.atend = 0.0
		v.g_l = 0.0
		v.g_r = 0.0
		v.d_l = 0.0
		v.d_r = 0.0
		return
	var dir := rel / maxf(d, 0.001)
	var att := _atten_for(d, udist, mdist)
	v.atend = att
	# 听阈剔除：衰减 + 音量 + 该音色的基础增益都算上，听不见就不占混音预算
	if att * v.gain * _kind_gain(v.kind) < AUDIBLE_MIN_GAIN:
		v.dormant = true
		v.atend = 0.0
		v.g_l = 0.0
		v.g_r = 0.0
		v.d_l = 0.0
		v.d_r = 0.0
		v.rate = v.base_rate
		return
	v.dormant = false
	if not spatial:
		v.g_l = 0.577 * att * 1.4
		v.g_r = 0.577 * att * 1.4
		v.c_l = 0.6
		v.c_r = 0.6
		v.d_l = 0.0
		v.d_r = 0.0
		v.itd = 0.0
		v.rate = v.base_rate
		return
	var pan: float = clampf(dir.dot(listener_basis.x), -1.0, 1.0)
	v.g_l = sqrt((1.0 - pan) * 0.5) * att
	v.g_r = sqrt((1.0 + pan) * 0.5) * att
	v.itd = absf(pan) * ITD_MAX_SMP
	v.d_l = maxf(0.0, pan)      # 声源在右 → 左耳拿延迟样本
	v.d_r = maxf(0.0, -pan)
	var fb: float = dir.dot(-listener_basis.z)
	var behind: float = clampf(-fb, 0.0, 1.0)
	var air: float = 1.0 / (1.0 + d / AIR_DIST)
	var shadow: float = lerpf(1.0, 0.22, absf(pan))
	var occ := 1.0
	if occlusion and not _wall_segs.is_empty():
		if Vision.los_blocked_2d(Vector2(listener_pos.x, listener_pos.z), Vector2(p.x, p.z),
				_wall_segs):
			occ = 0.20
			v.g_l *= 0.55
			v.g_r *= 0.55
	var k_l: float = air * occ * lerpf(1.0, 0.42, behind)
	var k_r: float = air * occ * lerpf(1.0, 0.42, behind)
	if pan > 0.0:
		k_l *= lerpf(1.0, shadow, pan)
	else:
		k_r *= lerpf(1.0, shadow, -pan)
	v.c_l = clampf(0.72 * k_l, 0.05, 0.95)
	v.c_r = clampf(0.72 * k_r, 0.05, 0.95)
	# 单滤波系数（气吸/遮挡/背后变闷）—— 逐样本只跑一个一阶低通
	v.cf = clampf(0.72 * minf(k_l, k_r), 0.05, 0.95)
	v.shadow_l = lerpf(1.0, 0.72, maxf(0.0, pan))
	v.shadow_r = lerpf(1.0, 0.72, maxf(0.0, -pan))
	if doppler_scale > 0.0:
		var radial: float = (v.vel - _listener_vel).dot(dir)   # 正 = 远离
		var denom: float = SOUND_SPEED + radial
		if absf(denom) > 0.001:
			var f: float = SOUND_SPEED / denom
			if is_finite(f):
				v.rate = v.base_rate * clampf(lerpf(1.0, f, clampf(doppler_scale, 0.0, 1.0)), 0.5, 2.0)
	else:
		v.rate = v.base_rate
	# 远处持续音（飞行物呼啸等）音高随距离下降：越远越低闷，配合气吸低通。
	# 只在循环音上叠加，单发音（爆炸/脚步）保持原样。
	if v.loop:
		v.rate *= clampf(1.0 - d / (d + 30.0) * 0.22, 0.86, 1.0)


## 把播放位置绕回 [0, n)。循环音长期「听不到」时 idx 会一直累加，
## 不绕回一个周期内就会取到缓冲区外面（曾经直接让引擎报越界并崩掉）。
## 软膝限幅：|x| <= OUT_KNEE 时原样通过，之上平滑逼近 OUT_CEIL（C1 连续，无咔哒）。
static func _soft_knee(x: float) -> float:
	var a := absf(x)
	if a <= OUT_KNEE:
		return x
	var span := OUT_CEIL - OUT_KNEE
	return signf(x) * (OUT_KNEE + span * (1.0 - exp(-(a - OUT_KNEE) / span)))


static func _wrap_idx(idx: float, n: int) -> float:
	if n <= 0 or not is_finite(idx):
		return 0.0
	var w := fmod(idx, float(n))
	if w < 0.0:
		w += float(n)
	return w


func _render(v: V, n: int, base: int) -> void:
	# 空缓冲区 / 坏掉的播放位置：直接收尾，别在这里制造越界和死循环
	if v.n <= 0 or not is_finite(v.idx):
		v.alive = false
		return
	if v.g_l + v.g_r < 0.0008 and v.atend < 0.002:
		# 听不到：只推进播放位置（但仍然要负责收尾，否则声部槽位会被占满）
		v.idx += v.rate * float(n)
		if v.loop:
			v.idx = _wrap_idx(v.idx, v.n)      # 听不到的时候也要绕回来
		elif v.idx >= float(v.n):
			v.alive = false
		return
	var buf := v.buf
	var nbuf := v.n
	var idx := v.idx
	var rate := v.rate
	var gain := v.gain * _kind_gain(v.kind)
	var fade_from := v.fade_out_from
	var full := v.tier == 0
	var gl := v.g_l * v.shadow_l
	var gr := v.g_r * v.shadow_r
	var cf := v.cf
	var lp := v.lp_l
	var hist := v.hist
	var hlen := hist.size()
	var hi := v.hi
	var itd := v.itd
	var dl := v.d_l
	var dr := v.d_r
	for i in n:
		if idx >= float(nbuf) or idx < 0.0:
			if v.loop:
				idx = _wrap_idx(idx, nbuf)
			else:
				v.alive = false
				break
		var i0 := int(idx)
		if i0 < 0:
			i0 = 0
		elif i0 >= nbuf:
			i0 = nbuf - 1
		var s := buf[i0]
		var sf := s
		var sl := s
		var sr := s
		if full:
			# 一个共享一阶低通：空气吸收 + 遮挡 + 背后变闷
			lp += (s - lp) * cf
			sf = lp
			sl = sf
			sr = sf
			if itd > 0.01:
				hist[hi] = sf
				hi += 1
				if hi >= hlen:
					hi = 0
				var back := float(hi) - 1.0 - itd
				while back < 0.0:
					back += float(hlen)
				var b0 := int(back)
				var bf := back - float(b0)
				var sd := lerpf(hist[b0 % hlen], hist[(b0 + 1) % hlen], bf)
				# 只延迟「远耳」：这是真正的耳间时间差
				sl = lerpf(sf, sd, dl)
				sr = lerpf(sf, sd, dr)
		if fade_from > 0:
			var u: float = clampf((float(i0) - float(fade_from)) / float(SR * 0.03), 0.0, 1.0)
			_tmp_l[base + i] += sl * gl * gain * (1.0 - u)
			_tmp_r[base + i] += sr * gr * gain * (1.0 - u)
		else:
			_tmp_l[base + i] += sl * gl * gain
			_tmp_r[base + i] += sr * gr * gain
		idx += rate
	v.idx = idx
	v.hi = hi
	v.lp_l = lp


## 每个音色的相对音量。波形已经统一归一化到同一 RMS 基线，
## 这里只表达"这个音色在混音里该比别的重多少"，不再承担补偿录音响度的职责
## （以前雨声 5×、能量枢纽 10×、信标 14× 的补偿全部删掉）。
const BASE_GAIN := {"step": 1.25, "swing_light": 1.3, "swing_heavy": 1.25, "arrow_whistle": 1.1,
	"arrow_hit": 1.1, "clang": 1.0, "parry": 1.15, "hit": 1.0, "qi": 1.05, "qi_loop": 0.85,
	"shuriken_fly": 1.1, "laser": 1.15, "slam": 1.2, "death": 1.2, "player_death": 1.25,
	"chime": 0.8, "ping": 0.75,
	# 玩家动作 / UI：单发，保持清晰
	"jump": 1.0, "land": 1.15, "dash": 1.05, "parry_ready": 1.0,
	"ui_ping": 1.0, "broadcast_ping": 0.9, "victory": 1.1,
	# 载具 / 机械前景：警笛与汽笛比普通动作音更突出
	"police_siren": 1.35, "car_horn": 1.1, "thruster_jet": 1.15, "target_beacon": 1.2,
	"board_cue": 1.1, "sentry_charge": 1.0, "sentry_break": 1.0,
	# 环境 / 机械循环与提示（背景总线会再统一压一道）
	"rain": 1.0, "thunder": 1.0, "hover_engine": 1.0, "target_ascent": 1.0,
	"airlock_burst": 1.0, "airlock_wind": 1.0, "hub_hum": 1.0,
	"aa_lock": 1.0, "aa_offline": 1.0, "stern_rumble": 1.0, "dock_beacon": 1.1,
	"wind_shear": 1.0, "sword_scrape": 1.0, "ship_ignite": 1.0, "blade_charge": 1.0,
	"low_energy_alarm": 1.0, "sword_whistle": 1.0, "ship_boom": 1.1, "reactor_alarm": 1.0,
	"whiteout_boom": 1.1, "crane_motor_loop": 1.0, "energy_eye_hum_loop": 1.0}


func _kind_gain(kind: String) -> float:
	var base: float = float(BASE_GAIN.get(kind, 1.0)) * _bus_gain(kind)
	if kind.begins_with("step"):
		return vol_step * base
	if kind.begins_with("swing") or kind.begins_with("qi") or kind.begins_with("slam"):
		return vol_swing * base
	if kind.begins_with("arrow"):
		return vol_arrow * base
	if kind.begins_with("clang") or kind.begins_with("parry") or kind.begins_with("hit"):
		return base
	return base


# ------------------------------------------------------------------ 自检 / 调试
## 给定世界坐标返回"应听到"的左右增益（自测 + 说明用）
func pan_preview(pos: Vector3, kind := "") -> Vector2:
	var rel := pos - listener_pos
	var d := rel.length()
	if d < 0.001:
		return Vector2(0.707, 0.707)
	var dir := rel / d
	var pan: float = clampf(dir.dot(listener_basis.x), -1.0, 1.0)
	var att: float = _atten_for(d, unit_distance_for(kind), max_distance_for(kind))
	return Vector2(sqrt((1.0 - pan) * 0.5) * att, sqrt((1.0 + pan) * 0.5) * att)


## 听声辨位测试：听者周围 8 个方位依次响一声
func test_surround() -> void:
	var f := listener_basis.z
	var r := listener_basis.x
	for i in 8:
		var a := TAU * float(i) / 8.0
		var dir := (r * sin(a) - f * cos(a)).normalized()
		play_at("ping", listener_pos + dir * 9.0, {"prio": 3})


func voice_count() -> int:
	var n := 0
	for v in _voices:
		if v.alive:
			n += 1
	return n


func cached_kinds() -> int:
	return _cache.size()
