extends Node
## Snd — 运行时合成 + 原生 C++ 空间混音总线。
##
## 合成波形由 `Synth` 算出来（或从烘焙音色库 / `TurnEnemyAudio` 录音加载），
## 在后台线程完成 RMS 归一化、`AudioStreamWAV` 打包与弹道循环裁剪，
## 播放阶段全部交给 Godot 原生 `AudioStreamPlayer` / `AudioStreamPlayer3D` 池 +
## 原生 C++ `AudioBus`（`AudioEffectReverb` + `AudioEffectLimiter` + 遮挡低通 `SndMuffled`）
## 在独立音频线程混音，主线程 `_process` 只做每声部每帧一次的空间参数更新（< 0.15 ms）。
##
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

const SynthKit = preload("res://src/audio/synth.gd")

const SR := 12000
const BLK := 64
const MAX_VOICES := 32
const MAX_2D_VOICES := 12
const FULL_TIER := 12
## 听阈：远场衰减后的有效振幅低于此值的声部**不进入混音**。
## 单发音在生成前就被拒绝（不占声部），循环音转入 dormant（暂停原生播放器、
## 零音频线程成本、优先被抢占），进入可听范围后立刻无缝恢复。
const AUDIBLE_MIN_GAIN := 0.012
const OUT_KNEE := 0.72
const OUT_CEIL := 0.985
const VARIANTS := 4
const UNIT_DIST := 12.0
const ATTEN_POWER := 1.0
const AIR_DIST := 90.0
const BUS_MAIN := &"SndBus"
const BUS_MUFFLED := &"SndMuffled"
const REC_MEASURE_SR := 4000.0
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
const LOOP_PREWARM_KINDS := {
	"arrow_whistle": true, "shuriken_fly": true, "qi_loop": true, "sentry_charge": true,
	"rain": true, "hover_engine": true, "police_siren": true, "target_beacon": true,
	"target_ascent": true, "airlock_wind": true, "thruster_jet": true, "hub_hum": true,
	"stern_rumble": true, "dock_beacon": true, "wind_shear": true,
	"crane_motor_loop": true, "energy_eye_hum_loop": true,
}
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
	var dormant := false        # 循环音在听阈之外：暂停原生播放器，不占混音预算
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
	# 原生播放器状态
	var player_3d: AudioStreamPlayer3D = null
	var player_2d: AudioStreamPlayer = null
	var stream_dur := 0.0
	var elapsed := 0.0
	var rec_key := ""
	var rec_gain := 1.0
	var occ_gain := 1.0
	var behind_gain := 1.0
	var muffled := false
	var stopping := false
	var fade_left := 0.0
	var fade_dur := 0.03
	var last_db := -999.0
	var last_pitch := -1.0
	var last_bus: StringName = &""
	var last_pan := -1.0
	# 预计算常量（分配声部时算一次，帧内零查表、零字符串比较）
	var eff_udist := 12.0
	var eff_mdist_min := 0.0
	var kind_base := 1.0
	var is_bg := false
	var vol_cat := 0            # 0=other, 1=step, 2=swing/qi/slam, 3=arrow
	var last_d := 0.0
	var spatial_tick := 0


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
var fg_volume := 1.0
var bg_volume := 0.5

var last_mix_usec := 0
var last_peak := 0.0
var voice_peak := 0

var _voices: Array = []
var _by_id: Dictionary = {}
var _cache: Dictionary = {}
var _wav_cache: Dictionary = {}
var _loop_trim_cache: Dictionary = {}
var _next_id := 1
var _rng := RandomNumberGenerator.new()
var _wall_segs: Array = []
var _prev_listener := Vector3.ZERO
var _listener_vel := Vector3.ZERO
var _tmp_l := PackedFloat32Array()
var _tmp_r := PackedFloat32Array()
var _var_counter := 0
var reverb_mix := 0.22

# 原生总线与播放器池
var _bus_main_idx := -1
var _bus_muffled_idx := -1
var _reverb_fx: AudioEffectReverb = null
var _last_reverb_wet := -1.0
var _last_bus_muted := false
var _frame_seq := 0
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []

# 录音直通缓存（避免主线程解码 MP3）
var _level_key := "default"
var _rec_streams: Dictionary = {}        # kind -> AudioStream (non-loop)
var _rec_loop_streams: Dictionary = {}   # kind -> AudioStream (loop or trimmed WAV)
var _rec_gains: Dictionary = {}          # "level_key:kind" -> full-clip RMS/peak gain
var _rec_trimmed_wavs: Dictionary = {}   # "level_key:kind" -> AudioStreamWAV (trimmed loop)
var _rec_checked: Dictionary = {}        # kind -> true
var _pending_rec_work: Array = []        # [{kind, rk, stream, trim}] 仅在启动后台线程前写入
var _existing_wav_keys: Dictionary = {}  # 启动后台线程前的只读快照，避免跨线程读 _wav_cache
var _mix_rate_cached := 44100.0


func _ready() -> void:
	_rng.seed = 0x5EEDA0D1
	_mix_rate_cached = maxf(AudioServer.get_mix_rate(), 12000.0)
	_setup_buses()
	_setup_pools()
	process_priority = 127
	# 必须在 _start_prewarm() 之前准备好录音资源与待测任务：
	# prepare_game.py 会在 _start_prewarm() 顶部注入烘焙音色库早返回钩子。
	_prepare_recording_prewarm()
	_start_prewarm()


func _setup_buses() -> void:
	_bus_main_idx = AudioServer.get_bus_index(BUS_MAIN)
	if _bus_main_idx < 0:
		AudioServer.add_bus()
		_bus_main_idx = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(_bus_main_idx, BUS_MAIN)
		AudioServer.set_bus_send(_bus_main_idx, &"Master")
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.42
		rev.damping = 0.45
		rev.spread = 0.85
		rev.dry = 1.0
		rev.wet = reverb_mix * 0.65
		AudioServer.add_bus_effect(_bus_main_idx, rev, 0)
		var lim := AudioEffectLimiter.new()
		lim.ceiling_db = -0.3
		lim.threshold_db = -3.0
		lim.soft_clip_db = 2.5
		AudioServer.add_bus_effect(_bus_main_idx, lim, 1)
	if AudioServer.get_bus_effect_count(_bus_main_idx) > 0:
		_reverb_fx = AudioServer.get_bus_effect(_bus_main_idx, 0) as AudioEffectReverb
	AudioServer.set_bus_mute(_bus_main_idx, false)
	_last_bus_muted = false
	_last_reverb_wet = -1.0

	_bus_muffled_idx = AudioServer.get_bus_index(BUS_MUFFLED)
	if _bus_muffled_idx < 0:
		AudioServer.add_bus()
		_bus_muffled_idx = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(_bus_muffled_idx, BUS_MUFFLED)
		AudioServer.set_bus_send(_bus_muffled_idx, BUS_MAIN)
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 1350.0
		lpf.resonance = 0.5
		AudioServer.add_bus_effect(_bus_muffled_idx, lpf, 0)


func _setup_pools() -> void:
	for i in MAX_VOICES:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Snd3D_%d" % i
		p3.bus = BUS_MAIN
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p3.panning_strength = 1.15
		p3.max_polyphony = 1
		p3.volume_db = -80.0
		add_child(p3)
		_pool_3d.append(p3)
	for i in MAX_2D_VOICES:
		var p2 := AudioStreamPlayer.new()
		p2.name = "Snd2D_%d" % i
		p2.bus = BUS_MAIN
		p2.max_polyphony = 1
		p2.volume_db = -80.0
		add_child(p2)
		_pool_2d.append(p2)


# ------------------------------------------------------------------ 波形与录音预热
## 合成是逐样本的纯数学，录音全长响度测量与静音裁剪也会解码 MP3。
## 两者都在后台线程完成，主线程在 _ready() 时只做极轻量的 AudioStream 引用加载，
## 绝不在帧内合成或解码任何音频。
var _prewarm_thread: Thread = null
var _prewarm_result: Dictionary = {}
var _prewarm_wavs: Dictionary = {}
var _prewarm_rec_gains: Dictionary = {}
var _prewarm_rec_trimmed: Dictionary = {}
var _prewarm_kinds: Array = ["step", "swing_light", "swing_heavy", "arrow_whistle",
	"arrow_hit", "clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
	"sentry_break", "laser", "slam", "death", "player_death", "chime", "ping", "gaze_alert",
	"rain", "thunder", "hover_engine", "police_siren", "car_horn", "target_beacon",
	"target_ascent", "board_cue", "jump", "land", "dash", "parry_ready", "ui_ping", "victory"]


func _prepare_recording_prewarm() -> void:
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null:
		if sess.has_method("active_level_index"):
			_level_key = str(sess.call("active_level_index"))
		if sess.has_meta(&"snd_wav_cache"):
			var wc: Variant = sess.get_meta(&"snd_wav_cache")
			if wc is Dictionary:
				_wav_cache = wc as Dictionary
		if sess.has_meta(&"snd_rec_gains"):
			var rg: Variant = sess.get_meta(&"snd_rec_gains")
			if rg is Dictionary:
				_rec_gains = rg as Dictionary
		if sess.has_meta(&"snd_rec_trimmed"):
			var rt: Variant = sess.get_meta(&"snd_rec_trimmed")
			if rt is Dictionary:
				_rec_trimmed_wavs = rt as Dictionary
	_existing_wav_keys.clear()
	for wk in _wav_cache:
		_existing_wav_keys[wk] = true

	var ea := get_node_or_null("/root/TurnEnemyAudio")
	if ea == null or not ea.has_method("level_stream"):
		return
	var trim_work: Array = []
	var measure_work: Array = []
	var seen: Dictionary = {}
	var candidates: Array = BASE_GAIN.keys()
	candidates.append_array(_prewarm_kinds)
	for raw_k in candidates:
		var kind := String(raw_k)
		if seen.has(kind):
			continue
		seen[kind] = true
		_rec_checked[kind] = true
		var s_one: AudioStream = ea.call("level_stream", kind, false)
		if s_one == null:
			continue
		_rec_streams[kind] = s_one
		var s_loop: AudioStream = ea.call("level_stream", kind, true)
		if s_loop != null:
			_rec_loop_streams[kind] = s_loop
		var rk := "%s:%s" % [_level_key, kind]
		if LOOP_TRIM_KINDS.has(kind):
			if _rec_trimmed_wavs.has(rk):
				_rec_loop_streams[kind] = _rec_trimmed_wavs[rk]
			else:
				trim_work.append({"kind": kind, "rk": rk, "stream": s_one, "trim": true})
		elif not _rec_gains.has(rk):
			measure_work.append({"kind": kind, "rk": rk, "stream": s_one, "trim": false})
	# 弹道循环裁剪任务排最前（~18ms 完成），保证首个敌人开火前就绪
	_pending_rec_work = trim_work
	_pending_rec_work.append_array(measure_work)


func _start_prewarm() -> void:
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null and sess.has_meta(&"snd_wave_cache"):
		var shared: Variant = sess.get_meta(&"snd_wave_cache")
		if shared is Dictionary and (shared as Dictionary).size() >= 60:
			_cache = shared as Dictionary
			# 烘焙音色库是旧的峰值归一化结果：后台线程里按 RMS 重拉一遍并打包 WAV，
			# 免得首次触发某个变体时才在帧内归一化或转换、造成卡顿。
			_prewarm_thread = Thread.new()
			_prewarm_thread.start(_normalize_bank_worker.bind(_cache.duplicate()))
			return
	for k in ["step", "swing_light", "hit", "clang"]:
		var buf := _synth_wave(k, 0)
		_build_wav_cached("%s#0" % k, k, buf)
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
		for wkey in _prewarm_wavs:
			_wav_cache[wkey] = _prewarm_wavs[wkey]
		_prewarm_wavs.clear()
		for rk in _prewarm_rec_gains:
			_rec_gains[rk] = _prewarm_rec_gains[rk]
		_prewarm_rec_gains.clear()
		for rk in _prewarm_rec_trimmed:
			var tw: AudioStreamWAV = _prewarm_rec_trimmed[rk]
			_rec_trimmed_wavs[rk] = tw
			var sep := String(rk).find(":")
			if sep >= 0:
				var kind := String(rk).substr(sep + 1)
				_rec_loop_streams[kind] = tw
		_prewarm_rec_trimmed.clear()
		# 更新在预热完成前就已经开播的录音循环增益
		for v in _voices:
			if v.alive and not v.rec_key.is_empty() and _rec_gains.has(v.rec_key):
				v.rec_gain = float(_rec_gains[v.rec_key])
		var sess := get_node_or_null("/root/TurnSession")
		if sess != null:
			sess.set_meta(&"snd_wave_cache", _cache)
			sess.set_meta(&"snd_wav_cache", _wav_cache)
			sess.set_meta(&"snd_rec_gains", _rec_gains)
			sess.set_meta(&"snd_rec_trimmed", _rec_trimmed_wavs)
		print("[snd] prewarm done: %d waves, %d wavs, %d rec_gains cached" % [
			_cache.size(), _wav_cache.size(), _rec_gains.size()])


func _prewarm_worker() -> void:
	var rec_out := _process_pending_recordings_worker(_pending_rec_work, _mix_rate_cached)
	var out: Dictionary = {}
	var wavs: Dictionary = {}
	for k in _prewarm_kinds:
		var ks := String(k)
		var want_loop := LOOP_PREWARM_KINDS.has(ks)
		for v in VARIANTS:
			var key := "%s#%d" % [ks, v]
			var buf: PackedFloat32Array = SynthKit.samples(ks, v)
			out[key] = buf
			var w0 := SynthKit.to_wav(buf, false)
			wavs[key + "#0"] = w0
			if want_loop:
				wavs[key + "#1"] = _as_loop_wav(w0)
	_prewarm_rec_gains = rec_out["gains"]
	_prewarm_rec_trimmed = rec_out["trimmed"]
	_prewarm_wavs = wavs
	_prewarm_result = out


## 烘焙音色库的归一化与 WAV 打包：与 _prewarm_worker 共用同一条后台线程通道。
func _normalize_bank_worker(bank: Dictionary) -> void:
	var rec_out := _process_pending_recordings_worker(_pending_rec_work, _mix_rate_cached)
	var out: Dictionary = {}
	var wavs: Dictionary = {}
	for key in bank:
		var ks := String(key)
		var buf = bank[key]
		if buf is PackedFloat32Array and not (buf as PackedFloat32Array).is_empty():
			var norm_buf: PackedFloat32Array = SynthKit.normalize_wave(buf)
			out[ks] = norm_buf
			if not _existing_wav_keys.has(ks + "#0"):
				var w0 := SynthKit.to_wav(norm_buf, false)
				wavs[ks + "#0"] = w0
				var kind := ks.get_slice("#", 0)
				if LOOP_PREWARM_KINDS.has(kind):
					wavs[ks + "#1"] = _as_loop_wav(w0)
		else:
			out[ks] = buf
	for k in _prewarm_kinds:
		var kind := String(k)
		var k0 := "%s#0" % kind
		if not out.has(k0):
			var buf := SynthKit.samples(kind, 0)
			out[k0] = buf
			var w0 := SynthKit.to_wav(buf, false)
			wavs[k0 + "#0"] = w0
			if LOOP_PREWARM_KINDS.has(kind):
				wavs[k0 + "#1"] = _as_loop_wav(w0)
	_prewarm_rec_gains = rec_out["gains"]
	_prewarm_rec_trimmed = rec_out["trimmed"]
	_prewarm_wavs = wavs
	_prewarm_result = out


## 后台线程任务：裁剪弹道循环录音并全长测量关卡录音响度（主线程 0 ms）。
static func _process_pending_recordings_worker(work: Array, mix_rate: float) -> Dictionary:
	var gains: Dictionary = {}
	var trimmed: Dictionary = {}
	if work.is_empty():
		return {"gains": gains, "trimmed": trimmed}
	var rate_scale_full := mix_rate / float(SR)
	var rate_scale_fast := mix_rate / REC_MEASURE_SR
	for item in work:
		var rk := String(item["rk"])
		var s: AudioStream = item["stream"]
		if s == null or s.get_length() <= 0.0:
			continue
		var do_trim := bool(item.get("trim", false))
		var pb := s.instantiate_playback()
		if pb == null:
			continue
		if do_trim:
			var frames := ceili(s.get_length() * float(SR))
			var samples := PackedFloat32Array()
			var sum := 0.0
			var peak := 0.0
			pb.start()
			while frames > 0:
				var chunk := pb.mix_audio(rate_scale_full, mini(frames, 4096))
				if chunk.is_empty():
					break
				var offset := samples.size()
				samples.resize(offset + chunk.size())
				for i in chunk.size():
					var m := (chunk[i].x + chunk[i].y) * 0.5
					samples[offset + i] = m
					var a := absf(m)
					if a > peak:
						peak = a
					sum += m * m
				frames -= chunk.size()
			pb.stop()
			if not samples.is_empty():
				var rms := sqrt(sum / float(samples.size()))
				if peak > 1e-6 and rms > 1e-6:
					gains[rk] = minf(SynthKit.RMS_TARGET / rms, SynthKit.PEAK_CEIL / peak)
				var sliced := _trim_loop_samples_static(samples)
				trimmed[rk] = SynthKit.to_wav(sliced, true)
		else:
			var frames_fast := ceili(s.get_length() * REC_MEASURE_SR)
			var sum2 := 0.0
			var peak2 := 0.0
			var count2 := 0
			pb.start()
			while frames_fast > 0:
				var chunk2 := pb.mix_audio(rate_scale_fast, mini(frames_fast, 4096))
				if chunk2.is_empty():
					break
				for i in chunk2.size():
					var m2 := (chunk2[i].x + chunk2[i].y) * 0.5
					var a2 := absf(m2)
					if a2 > peak2:
						peak2 = a2
					sum2 += m2 * m2
				count2 += chunk2.size()
				frames_fast -= chunk2.size()
			pb.stop()
			if count2 > 0:
				var rms2 := sqrt(sum2 / float(count2))
				if peak2 > 1e-6 and rms2 > 1e-6:
					gains[rk] = minf(SynthKit.RMS_TARGET / rms2, SynthKit.PEAK_CEIL / peak2)
	return {"gains": gains, "trimmed": trimmed}


static func _as_loop_wav(src: AudioStreamWAV) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = src.format
	w.mix_rate = src.mix_rate
	w.stereo = src.stereo
	w.data = src.data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = src.data.size() >> 1
	return w


func _build_wav_cached(key: String, kind: String, buf: PackedFloat32Array) -> AudioStreamWAV:
	var wkey0 := key + "#0"
	if _wav_cache.has(wkey0):
		return _wav_cache[wkey0]
	var w0 := SynthKit.to_wav(buf, false)
	_wav_cache[wkey0] = w0
	if LOOP_PREWARM_KINDS.has(kind):
		_wav_cache[key + "#1"] = _as_loop_wav(w0)
	return w0


func _collect_prewarm() -> void:
	if _prewarm_thread != null and not _prewarm_thread.is_alive():
		finish_prewarm()


func _exit_tree() -> void:
	if _prewarm_thread != null:
		_prewarm_thread.wait_to_finish()
		_prewarm_thread = null
	stop_all()
	for p3 in _pool_3d:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null
	for p2 in _pool_2d:
		if is_instance_valid(p2):
			p2.stop()
			p2.stream = null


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
	_sync_bus_mute()
	_sync_reverb()
	_enforce_mute_on_active_voices()


func _enforce_mute_on_active_voices() -> void:
	if _voices.is_empty():
		return
	var any_dead := false
	for raw_v in _voices:
		var v: V = raw_v
		if not v.alive:
			any_dead = true
			continue
		var kg := _voice_kind_gain(v)
		if muted or kg <= 0.0001 or v.gain <= 0.0001:
			v.dormant = true
			if v.loop:
				if v.player_3d != null and is_instance_valid(v.player_3d):
					v.player_3d.volume_db = -80.0
					v.last_db = -80.0
					if v.player_3d.playing:
						v.player_3d.stop()
				if v.player_2d != null and is_instance_valid(v.player_2d):
					v.player_2d.volume_db = -80.0
					v.last_db = -80.0
					if v.player_2d.playing:
						v.player_2d.stop()
			else:
				_release_voice(v)
				v.alive = false
				any_dead = true
	if any_dead:
		var write_i := 0
		for read_i in _voices.size():
			var q: V = _voices[read_i]
			if q.alive:
				_voices[write_i] = q
				write_i += 1
			else:
				_by_id.erase(q.id)
		_voices.resize(write_i)


func _sync_reverb() -> void:
	if _reverb_fx != null and _bus_main_idx >= 0:
		var rv: float = clampf(P.getf("audio.reverb") if P != null else reverb_mix, 0.0, 1.0)
		if absf(rv - _last_reverb_wet) > 0.002:
			_last_reverb_wet = rv
			AudioServer.set_bus_effect_enabled(_bus_main_idx, 0, rv > 0.001)
			_reverb_fx.wet = rv * 0.65


func _sync_bus_mute() -> void:
	var bus_muted: bool = muted or (fg_volume <= 0.0001 and bg_volume <= 0.0001)
	if _bus_main_idx >= 0 and bus_muted != _last_bus_muted:
		AudioServer.set_bus_mute(_bus_main_idx, bus_muted)
		_last_bus_muted = bus_muted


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


# ------------------------------------------------------------------ 波形与流解析
func _synth_wave(kind: String, variant: int) -> PackedFloat32Array:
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


func _wave(kind: String, variant: int) -> PackedFloat32Array:
	return _synth_wave(kind, variant)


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


## 解析播放用的原生 AudioStream：
## 1) 优先直通关卡/公共录音 AudioStream（零 GDScript 解码、无冷启动卡顿）
## 2) 弹道循环音优先使用后台线程裁剪好的无缝 AudioStreamWAV
## 3) 合成音色从 _wav_cache O(1) 取预打包的 AudioStreamWAV
func _resolve_stream(kind: String, loop: bool) -> Dictionary:
	if not _rec_checked.has(kind):
		_rec_checked[kind] = true
		var ea := get_node_or_null("/root/TurnEnemyAudio")
		if ea != null and ea.has_method("level_stream"):
			var s_one: AudioStream = ea.call("level_stream", kind, false)
			if s_one != null:
				_rec_streams[kind] = s_one
				var s_lp: AudioStream = ea.call("level_stream", kind, true)
				if s_lp != null:
					_rec_loop_streams[kind] = s_lp
	if loop and _rec_loop_streams.has(kind):
		var s_loop: AudioStream = _rec_loop_streams[kind]
		var rk := "%s:%s" % [_level_key, kind]
		# 已裁剪的 WAV 已经归一化过（gain = 1.0）；未裁剪的原生 MP3/WAV 套用实测增益
		var is_trimmed: bool = _rec_trimmed_wavs.has(rk) and s_loop == _rec_trimmed_wavs[rk]
		var rg := 1.0 if is_trimmed else float(_rec_gains.get(rk, 1.0))
		return {"stream": s_loop, "rec_key": "" if is_trimmed else rk, "rec_gain": rg, "buf": PackedFloat32Array()}
	if not loop and _rec_streams.has(kind):
		var s_rec: AudioStream = _rec_streams[kind]
		var rk2 := "%s:%s" % [_level_key, kind]
		var rg2 := float(_rec_gains.get(rk2, 1.0))
		return {"stream": s_rec, "rec_key": rk2, "rec_gain": rg2, "buf": PackedFloat32Array()}

	# 合成音色路径
	var variant := _pick_variant()
	var suffix := "#1" if loop else "#0"
	var base_key := "%s#%d" % [kind, variant]
	var wkey := base_key + suffix
	if _wav_cache.has(wkey):
		return {"stream": _wav_cache[wkey], "rec_key": "", "rec_gain": 1.0,
			"buf": _cache.get(base_key, PackedFloat32Array())}
	# 若已有同变体非循环 WAV，O(1) 共享字节缓冲派生循环头
	if loop and _wav_cache.has(base_key + "#0"):
		var lw := _as_loop_wav(_wav_cache[base_key + "#0"] as AudioStreamWAV)
		_wav_cache[wkey] = lw
		return {"stream": lw, "rec_key": "", "rec_gain": 1.0,
			"buf": _cache.get(base_key, PackedFloat32Array())}
	# 查找已缓存的其他变体（绝不在预热期间阻塞主线程）
	for alt_v in VARIANTS:
		var alt_base := "%s#%d" % [kind, alt_v]
		if _wav_cache.has(alt_base + suffix):
			var aw: AudioStreamWAV = _wav_cache[alt_base + suffix]
			_wav_cache[wkey] = aw
			return {"stream": aw, "rec_key": "", "rec_gain": 1.0,
				"buf": _cache.get(alt_base, PackedFloat32Array())}
		if loop and _wav_cache.has(alt_base + "#0"):
			var alw := _as_loop_wav(_wav_cache[alt_base + "#0"] as AudioStreamWAV)
			_wav_cache[wkey] = alw
			return {"stream": alw, "rec_key": "", "rec_gain": 1.0,
				"buf": _cache.get(alt_base, PackedFloat32Array())}
	# 已有浮点波形缓存但尚未打包 WAV 时，立刻轻量打包
	if _cache.has(base_key):
		var buf0 := _synth_wave(kind, variant)
		var w0 := _build_wav_cached(base_key, kind, buf0)
		var out_w: AudioStreamWAV = _as_loop_wav(w0) if loop else w0
		if loop:
			_wav_cache[wkey] = out_w
		return {"stream": out_w, "rec_key": "", "rec_gain": 1.0, "buf": buf0}
	if _prewarm_thread != null:
		return {"stream": null, "rec_key": "", "rec_gain": 1.0, "buf": PackedFloat32Array()}
	# 预热已结束且遇到未预热音色：按需合成并缓存
	var buf := _synth_wave(kind, variant)
	var wn := _build_wav_cached(base_key, kind, buf)
	var final_w: AudioStreamWAV = _as_loop_wav(wn) if loop else wn
	if loop:
		_wav_cache[wkey] = final_w
	return {"stream": final_w, "rec_key": "", "rec_gain": 1.0, "buf": buf}


# ------------------------------------------------------------------ 播放 API
func play_at(kind: String, pos: Vector3, opts := {}) -> int:
	if muted:
		return 0
	var kg_check := _kind_gain(kind)
	var opt_gain := float(opts.get("gain", 1.0))
	if kg_check <= 0.0001 or opt_gain <= 0.0001:
		return 0
	var is_global := bool(opts.get("global", false))
	if not is_global:
		var amp := _distance_atten(pos, kind, opts) * opt_gain * kg_check
		if amp < AUDIBLE_MIN_GAIN:
			return 0
	var res := _resolve_stream(kind, false)
	var stream: AudioStream = res["stream"]
	if stream == null:
		return 0
	var v := _alloc(kind, opts)
	if v == null:
		return 0
	v.pos = pos
	v.prev_pos = pos
	v.buf = res["buf"]
	v.stream_dur = maxf(stream.get_length(), 0.02)
	v.n = v.buf.size() if not v.buf.is_empty() else int(v.stream_dur * float(SR))
	v.rec_key = String(res["rec_key"])
	v.rec_gain = float(res["rec_gain"])
	_attach_and_start(v, stream)
	return v.id


## 2D / UI 音效：固定以听者为位置播放，不做距离衰减。
func play_2d(kind: String, opts := {}) -> int:
	var o: Dictionary = opts.duplicate()
	o["global"] = true
	return play_at(kind, listener_pos, o)


func loop_on(kind: String, node: Node3D, opts := {}) -> int:
	if muted or node == null:
		return 0
	var res := _resolve_stream(kind, true)
	var stream: AudioStream = res["stream"]
	if stream == null:
		return 0
	var v := _alloc(kind, opts)
	if v == null:
		return 0
	v.buf = res["buf"]
	v.stream_dur = maxf(stream.get_length(), 0.05)
	v.n = v.buf.size() if not v.buf.is_empty() else int(v.stream_dur * float(SR))
	v.loop = true
	v.node = node
	v.pos = node.global_position
	v.prev_pos = v.pos
	v.rec_key = String(res["rec_key"])
	v.rec_gain = float(res["rec_gain"])
	_attach_and_start(v, stream)
	return v.id


func _attach_and_start(v: V, stream: AudioStream) -> void:
	var kg := _voice_kind_gain(v)
	if v.global_sound and not _pool_2d.is_empty():
		var p2: AudioStreamPlayer = _pool_2d.pop_back()
		v.player_2d = p2
		p2.stream = stream
		p2.stream_paused = false
		p2.volume_db = -80.0
		v.last_db = -80.0
		_update_spatial(v, 1.0 / 60.0, kg)
		var lin2 := _apply_voice_to_player(v, kg)
		if not v.alive:
			_release_voice(v)
			return
		if not v.dormant and lin2 >= 0.0001 and not p2.playing:
			p2.play()
		return
	if _pool_3d.is_empty():
		v.alive = false
		return
	var p3: AudioStreamPlayer3D = _pool_3d.pop_back()
	v.player_3d = p3
	p3.stream = stream
	p3.stream_paused = false
	p3.volume_db = -80.0
	v.last_db = -80.0
	p3.position = listener_pos if v.global_sound else v.pos
	_update_spatial(v, 1.0 / 60.0, kg)
	var lin3 := _apply_voice_to_player(v, kg)
	if not v.alive:
		_release_voice(v)
		return
	if not v.dormant and lin3 >= 0.0001 and not p3.playing:
		p3.play()


func _release_voice(v: V) -> void:
	if v.player_3d != null:
		var p3 := v.player_3d
		v.player_3d = null
		if is_instance_valid(p3):
			if p3.playing:
				p3.stop()
			if p3.stream_paused:
				p3.stream_paused = false
			p3.volume_db = -80.0
			p3.pitch_scale = 1.0
			p3.stream = null
			_pool_3d.append(p3)
	if v.player_2d != null:
		var p2 := v.player_2d
		v.player_2d = null
		if is_instance_valid(p2):
			if p2.playing:
				p2.stop()
			if p2.stream_paused:
				p2.stream_paused = false
			p2.volume_db = -80.0
			p2.pitch_scale = 1.0
			p2.stream = null
			_pool_2d.append(p2)


## 运行中调整某个声部的音量（环境循环随强度/威胁度变化）。
func set_gain(id: int, gain: float) -> void:
	var v: V = _by_id.get(id)
	if v != null:
		v.gain = maxf(gain, 0.0)


## 声部是否还在混音（被抢占/自然结束后循环音需要重新挂载）。
func is_playing(id: int) -> bool:
	var v: V = _by_id.get(id)
	return v != null and v.alive and not v.stopping


## 运行中调整某个声部的基准播放速率（能量枢纽频率、慢动作剑啸等）。
func set_rate(id: int, rate: float) -> void:
	var v: V = _by_id.get(id)
	if v != null:
		v.base_rate = clampf(rate, 0.25, 4.0)


## 一次性调整循环声部的音量与基准速率（供 wheel_sentry 蓄力等使用）。
func set_loop_mix(id: int, gain: float, rate: float) -> bool:
	var v: V = _by_id.get(id)
	if v == null or not v.alive or not v.loop or v.stopping:
		return false
	v.gain = maxf(gain, 0.0)
	v.base_rate = clampf(rate, 0.25, 4.0)
	return true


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
	var base: float = u / (u + maxf(d, 0.0))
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
static func _trim_loop_samples_static(buf: PackedFloat32Array) -> PackedFloat32Array:
	if buf.size() < int(SR * 0.35):
		return SynthKit.normalize_wave(buf)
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
		return SynthKit.normalize_wave(buf)
	var pad := int(SR * 0.025)
	first = maxi(0, first - pad)
	last = mini(buf.size() - 1, last + pad)
	if first <= int(SR * 0.08) and (buf.size() - 1 - last) <= int(SR * 0.15):
		return SynthKit.normalize_wave(buf)
	var sliced := buf.slice(first, last + 1)
	var fade := mini(int(SR * 0.015), sliced.size() / 4)
	for i in fade:
		var w := float(i + 1) / float(fade + 1)
		sliced[i] *= w
		sliced[sliced.size() - 1 - i] *= w
	return SynthKit.normalize_wave(sliced)


func _trim_loop_buffer(kind: String, buf: PackedFloat32Array) -> PackedFloat32Array:
	var key := "%s:%d" % [kind, buf.size()]
	if _loop_trim_cache.has(key):
		return _loop_trim_cache[key]
	var sliced := _trim_loop_samples_static(buf)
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
	if v.loop and not v.stopping:
		v.idx = _wrap_idx(v.idx, maxi(v.n, 1))
		v.loop = false
		if v.dormant or (v.player_3d == null and v.player_2d == null):
			_release_voice(v)
			v.alive = false
		else:
			# 30 ms 线性淡出，避免咔哒
			v.stopping = true
			v.fade_dur = 0.03
			v.fade_left = 0.03
	else:
		_release_voice(v)
		v.alive = false


func stop_all() -> void:
	for v in _voices:
		_release_voice(v)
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
			# 正在淡出或听阈外的循环音优先被抢占，其次才看优先级与音量
			var key: float = float(q.prio) - (12.0 if q.stopping else (8.0 if q.dormant else 0.0))
			if key < worst_key or (is_equal_approx(key, worst_key) and q.gain < worst.gain):
				worst = q
				worst_key = key
		if worst == null or float(prio) <= worst_key:
			return null
		_release_voice(worst)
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
	v.eff_udist = v.unit_dist if v.unit_dist > 0.0 else float(KIND_UNIT_DIST.get(kind, UNIT_DIST))
	v.eff_mdist_min = float(KIND_MIN_MAX_DIST.get(kind, 0.0))
	v.kind_base = float(BASE_GAIN.get(kind, 1.0))
	v.is_bg = BG_KINDS.has(kind)
	if kind.begins_with("step"):
		v.vol_cat = 1
	elif kind.begins_with("swing") or kind.begins_with("qi") or kind.begins_with("slam"):
		v.vol_cat = 2
	elif kind.begins_with("arrow"):
		v.vol_cat = 3
	else:
		v.vol_cat = 0
	v.spatial_tick = v.id % 3
	_voices.append(v)
	_by_id[v.id] = v
	voice_peak = maxi(voice_peak, alive_n + 1)
	return v


func _voice_kind_gain(v: V) -> float:
	var base: float = v.kind_base * (BG_MIX * bg_volume if v.is_bg else FG_MIX * fg_volume)
	match v.vol_cat:
		1:
			return vol_step * base
		2:
			return vol_swing * base
		3:
			return vol_arrow * base
	return base


# ------------------------------------------------------------------ 主循环
func _process(delta: float) -> void:
	if _prewarm_thread != null:
		_collect_prewarm()
	var t0 := Time.get_ticks_usec()
	_frame_seq += 1
	# 滑块/混响参数：每帧同步通道音量，保证零延迟响应滑块与调试参数
	fg_volume = _param_volume("audio.fg_volume", fg_volume)
	bg_volume = _param_volume("audio.bg_volume", bg_volume)
	if (_frame_seq & 7) == 1:
		_sync_reverb()
	_sync_bus_mute()
	if muted:
		_enforce_mute_on_active_voices()
		last_peak = 0.0
		last_mix_usec = Time.get_ticks_usec() - t0
		return
	_update_listener(delta)
	if _voices.is_empty():
		last_peak = 0.0
		last_mix_usec = Time.get_ticks_usec() - t0
		return
	var dt := maxf(delta, 1.0 / 240.0)
	var slot3 := _frame_seq % 3
	var any_dead := false
	var est_peak := 0.0
	for raw_v in _voices:
		var v: V = raw_v
		if not v.alive:
			any_dead = true
			continue
		if v.stopping:
			v.fade_left -= delta
			if v.fade_left <= 0.0:
				_release_voice(v)
				v.alive = false
				any_dead = true
				continue
		elif not v.loop:
			v.elapsed += delta * v.rate
			var p_alive := false
			if v.player_2d != null:
				p_alive = v.player_2d.playing
			elif v.player_3d != null:
				p_alive = v.player_3d.playing
			if (not p_alive and not v.dormant) or (v.stream_dur > 0.0 and v.elapsed >= v.stream_dur + 0.08):
				_release_voice(v)
				v.alive = false
				any_dead = true
				continue
		var kg := _voice_kind_gain(v)
		# 远场循环声部（>12u）或固定位置单发音降为 20 Hz 交错更新；当通道归零时绝不交错延迟，立即当帧静音
		var stagger := false
		if kg > 0.0001 and v.gain > 0.0001 and not v.stopping and not v.global_sound:
			if v.loop and v.last_d > 12.0:
				stagger = true
			elif not v.loop and v.node == null:
				stagger = true
		if stagger and v.spatial_tick != slot3:
			if v.node != null and not is_instance_valid(v.node):
				_release_voice(v)
				v.alive = false
				any_dead = true
			elif not v.dormant:
				est_peak = maxf(est_peak, v.atend * v.gain * v.kind_base)
			continue
		_update_spatial(v, dt * 3.0 if stagger else dt, kg)
		if not v.alive:
			_release_voice(v)
			any_dead = true
			continue
		var lin := _apply_voice_to_player(v, kg)
		if not v.alive:
			_release_voice(v)
			any_dead = true
			continue
		if not v.dormant:
			est_peak = maxf(est_peak, lin)
	if any_dead:
		var write_i := 0
		for read_i in _voices.size():
			var q: V = _voices[read_i]
			if q.alive:
				_voices[write_i] = q
				write_i += 1
			else:
				_by_id.erase(q.id)
		_voices.resize(write_i)
	last_peak = clampf(est_peak * 0.22, 0.0, 1.0)
	last_mix_usec = Time.get_ticks_usec() - t0


func _apply_voice_to_player(v: V, k_gain: float) -> float:
	var fade_mul := 1.0
	if v.stopping:
		fade_mul = clampf(v.fade_left / maxf(v.fade_dur, 0.001), 0.0, 1.0)
	var base_lin := v.gain * k_gain * v.rec_gain * master * 1.15 * fade_mul
	var lin := 0.0
	if v.global_sound:
		lin = 0.85 * base_lin
	else:
		lin = v.atend * v.occ_gain * v.behind_gain * base_lin
		if not spatial:
			lin *= 1.14
	var target_db := -80.0 if (v.dormant or lin < 0.0001) else linear_to_db(clampf(lin, 0.0001, 4.0))
	var target_pitch := clampf(v.rate, 0.25, 4.0)
	var target_bus := BUS_MUFFLED if (v.muffled and not v.global_sound) else BUS_MAIN
	var db_thr := 0.05 if v.stopping else 0.35

	var silent_now := v.dormant or lin < 0.0001
	if v.player_2d != null:
		var p2 := v.player_2d
		if silent_now:
			p2.volume_db = -80.0
			v.last_db = -80.0
			# AudioStreamWAV 在 Godot 4 中不支持 stream_paused（置 true 仍会以原音量继续混音），必须直接 stop()
			if p2.playing:
				p2.stop()
			if not v.loop:
				v.alive = false
			return 0.0
		if absf(target_db - v.last_db) > db_thr:
			p2.volume_db = target_db
			v.last_db = target_db
		if absf(target_pitch - v.last_pitch) > 0.012:
			p2.pitch_scale = target_pitch
			v.last_pitch = target_pitch
		if target_bus != v.last_bus:
			p2.bus = target_bus
			v.last_bus = target_bus
		if v.loop:
			if p2.stream_paused:
				p2.stream_paused = false
			if not p2.playing:
				p2.play()
	elif v.player_3d != null:
		var p3 := v.player_3d
		if silent_now:
			p3.volume_db = -80.0
			v.last_db = -80.0
			if p3.playing:
				p3.stop()
			if not v.loop:
				v.alive = false
			return 0.0
		var target_pos := listener_pos if v.global_sound else v.pos
		if p3.position.distance_squared_to(target_pos) > 0.0025:
			p3.position = target_pos
		var target_pan := 0.0 if (v.global_sound or not spatial) else 1.15
		if absf(target_pan - v.last_pan) > 0.02:
			p3.panning_strength = target_pan
			v.last_pan = target_pan
		if absf(target_db - v.last_db) > db_thr:
			p3.volume_db = target_db
			v.last_db = target_db
		if absf(target_pitch - v.last_pitch) > 0.012:
			p3.pitch_scale = target_pitch
			v.last_pitch = target_pitch
		if target_bus != v.last_bus:
			p3.bus = target_bus
			v.last_bus = target_bus
		if v.loop:
			if p3.stream_paused:
				p3.stream_paused = false
			if not p3.playing:
				p3.play()
	return lin


func _update_listener(delta: float) -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null:
		listener_pos = cam.global_position
		listener_basis = cam.global_transform.basis
	var dt := maxf(delta, 1.0 / 240.0)
	_listener_vel = (listener_pos - _prev_listener) / dt
	_prev_listener = listener_pos


func _update_spatial(v: V, dt: float, k_gain: float) -> void:
	var p: Vector3 = v.pos
	if v.node != null:
		if not is_instance_valid(v.node):
			v.alive = false
			return
		p = v.node.global_position
	v.vel = (p - v.prev_pos) / maxf(dt, 1e-4)
	v.prev_pos = p
	v.pos = p
	if muted or k_gain <= 0.0001 or v.gain <= 0.0001:
		v.dormant = true
		v.atend = 0.0
		v.g_l = 0.0
		v.g_r = 0.0
		v.occ_gain = 1.0
		v.behind_gain = 1.0
		v.muffled = false
		v.rate = v.base_rate
		return
	# 2D / UI / 环境底噪：固定以听者为参照，不受距离衰减（但严格遵守通道零音量剔除）
	if v.global_sound:
		v.dormant = false
		v.atend = 1.0
		v.last_d = 0.0
		v.g_l = 0.85
		v.g_r = 0.85
		v.occ_gain = 1.0
		v.behind_gain = 1.0
		v.muffled = false
		v.cf = 0.6
		v.rate = v.base_rate
		return
	var rel := p - listener_pos
	var d_sq := rel.length_squared()
	var mdist := v.max_dist_override if v.max_dist_override > 0.0 else (maxf(max_dist, v.eff_mdist_min) if max_dist > 0.01 else v.eff_mdist_min)
	if mdist > 0.0 and d_sq > mdist * mdist:
		v.dormant = true
		v.atend = 0.0
		v.last_d = mdist + 1.0
		v.g_l = 0.0
		v.g_r = 0.0
		v.occ_gain = 1.0
		v.behind_gain = 1.0
		v.muffled = false
		return
	var d := sqrt(d_sq)
	v.last_d = d
	var att := _atten_for(d, v.eff_udist, mdist)
	v.atend = att
	# 听阈剔除：衰减 + 音量 + 该音色的基础增益都算上，听不见就暂停原生播放器
	if att * v.gain * k_gain < AUDIBLE_MIN_GAIN:
		v.dormant = true
		v.atend = 0.0
		v.g_l = 0.0
		v.g_r = 0.0
		v.occ_gain = 1.0
		v.behind_gain = 1.0
		v.muffled = false
		v.rate = v.base_rate
		return
	v.dormant = false
	if not spatial:
		v.g_l = 0.808 * att
		v.g_r = 0.808 * att
		v.occ_gain = 1.0
		v.behind_gain = 1.0
		v.muffled = false
		v.cf = 0.6
		v.rate = v.base_rate
		return
	var inv_d := 1.0 / maxf(d, 0.001)
	var dir := rel * inv_d
	v.g_l = 0.707 * att
	v.g_r = 0.707 * att
	var fb: float = dir.dot(-listener_basis.z)
	var behind: float = clampf(-fb, 0.0, 1.0)
	var air: float = 1.0 / (1.0 + d / AIR_DIST)
	var occ := 1.0
	v.occ_gain = 1.0
	if occlusion and not _wall_segs.is_empty():
		var f_occ := Engine.get_process_frames()
		var need_occ := (not v.has_meta(&"occ_f")) or ((f_occ + v.get_instance_id()) & 3) == 0
		var blocked := false
		if need_occ:
			blocked = Vision.los_blocked_2d(Vector2(listener_pos.x, listener_pos.z), Vector2(p.x, p.z), _wall_segs)
			v.set_meta(&"occ_f", blocked)
		else:
			blocked = bool(v.get_meta(&"occ_f"))
		if blocked:
			occ = 0.20
			v.occ_gain = 0.55
	v.behind_gain = lerpf(1.0, 0.85, behind)
	var k_air: float = air * occ * lerpf(1.0, 0.42, behind)
	v.cf = clampf(0.72 * k_air, 0.05, 0.95)
	# 遮挡或极远/背后显著变闷时，切到原生低通总线 SndMuffled（C++ 音频线程处理）
	v.muffled = occ < 0.5 or v.cf < 0.26
	if doppler_scale > 0.0:
		var radial: float = (v.vel - _listener_vel).dot(dir)   # 正 = 远离
		var denom: float = SOUND_SPEED + radial
		if absf(denom) > 0.001:
			var f: float = SOUND_SPEED / denom
			if is_finite(f):
				v.rate = v.base_rate * clampf(lerpf(1.0, f, clampf(doppler_scale, 0.0, 1.0)), 0.5, 2.0)
	else:
		v.rate = v.base_rate
	# 远处持续音（飞行物呼啸等）音高随距离下降：越远越低闷
	if v.loop:
		v.rate *= clampf(1.0 - d / (d + 30.0) * 0.22, 0.86, 1.0)


## 软膝限幅（保留静态接口兼容）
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


## 兼容旧探针直接调用 _render 的轻量接口（_process 永不调用）
func _render(v: V, n: int, base: int) -> void:
	if v.n <= 0 or not is_finite(v.idx):
		v.alive = false
		return
	v.idx += v.rate * float(n)
	if v.loop:
		v.idx = _wrap_idx(v.idx, v.n)
	elif v.idx >= float(v.n):
		v.alive = false
	if _tmp_l.size() >= base + n and _tmp_r.size() >= base + n and not v.buf.is_empty():
		var i0 := clampi(int(v.idx), 0, v.buf.size() - 1)
		var s := v.buf[i0] * v.gain * _kind_gain(v.kind)
		_tmp_l[base] += s * v.g_l
		_tmp_r[base] += s * v.g_r


## 每个音色的相对音量。波形已经统一归一化到同一 RMS 基线，
## 这里只表达"这个音色在混音里该比别的重多少"，不再承担补偿录音响度的职责。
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
