extends Node
## Optional recordings for campaign audio, with fallback handled by the caller.

const Catalog := preload("res://core/level_catalog.gd")
const AUDIO_ROOT := "res://runtime/audio/recordings/"
const ENEMIES := {
	"duelist": "mobs/mech_duelist",
	"wheel": "mobs/wheel_sentry",
	"fold": "bosses/phase_boss",
}
const FORMATS := ["wav", "ogg", "mp3"]
const EMITTER_GROUP := &"turn_enemy_audio_emitter"
const LOOP_GROUP := &"turn_enemy_audio_loop"
## 统一响度基线：所有录音都按 RMS 拉到同一条响度线，峰值上限只是防削顶。
## 原始素材峰值差 10 倍以上（信标 0.041、着陆 1.009），不归一化就只能靠
## 每个音色手工写 5×~14× 的补偿增益，换个素材就失效。
const TARGET_RMS := 0.22
const PEAK_CEIL := 0.92
## AudioStreamPlayer3D 直接并到 Master 总线、没有软限幅，归一化时得留出
## 后续音色/前景总线增益的余量，否则 0.92 峰值再乘 ~1.3 就硬削顶。
const STREAM_PEAK_CEIL := 0.7
const MEASURE_SECONDS := 1.0
var _streams: Dictionary = {}
var _waves: Dictionary = {}
var _norm_gain: Dictionary = {}
var _voice_player: AudioStreamPlayer
var _ui_players: Dictionary = {}


## 某个录音流应乘的响度补偿（按 RMS 归一化，再受峰值上限约束）。
## 结果按流实例缓存：AudioStreamPlayer3D 的 volume_db 在每次 mix() 时套用。
func loudness_gain(recording: AudioStream) -> float:
	if recording == null:
		return 1.0
	var key := recording.get_instance_id()
	if _norm_gain.has(key):
		return _norm_gain[key]
	var m := _measure(recording)
	var g := 1.0
	if float(m.peak) > 1e-6 and float(m.rms) > 1e-6:
		g = minf(TARGET_RMS / float(m.rms), STREAM_PEAK_CEIL / float(m.peak))
	_norm_gain[key] = g
	return g


## 测量一段录音的 RMS 与峰值（最多取前 MEASURE_SECONDS 秒）。
## 用和混音器相同的 12 kHz 单声道重采样（_decode_wave 同一口径），
## 这样两条播放路径对同一素材的响度判断一致。
func _measure(recording: AudioStream) -> Dictionary:
	if recording == null:
		return {"rms": 0.0, "peak": 0.0}
	var playback := recording.instantiate_playback()
	if playback == null:
		return {"rms": 0.0, "peak": 0.0}
	var rate := 12000.0
	var rate_scale := AudioServer.get_mix_rate() / rate
	var frames := mini(ceili(recording.get_length() * rate), ceili(MEASURE_SECONDS * rate))
	var sum := 0.0
	var peak := 0.0
	var count := 0
	playback.start()
	while frames > 0:
		var chunk := playback.mix_audio(rate_scale, mini(frames, 4096))
		if chunk.is_empty():
			break
		for i in chunk.size():
			var s := (chunk[i].x + chunk[i].y) * 0.5
			var a := absf(s)
			if a > peak:
				peak = a
			sum += s * s
		count += chunk.size()
		frames -= chunk.size()
	playback.stop()
	return {"rms": sqrt(sum / maxf(1.0, float(count))), "peak": peak}



func stream(enemy: String, cue: String, loop := false) -> AudioStream:
	var package: String = ENEMIES[enemy]
	var recording := _cached_stream(AUDIO_ROOT + "enemies/" + package + "/", cue, loop)
	if recording != null:
		return recording
	return _cached_stream("res://runtime/enemies/%s/design/assets/audio/" % package, cue, loop)


func level_stream(cue: String, loop := false) -> AudioStream:
	var index: int = TurnSession.active_level_index()
	if index >= 0:
		var folder := AUDIO_ROOT + "levels/" + Catalog.level_id(index) + "/"
		var recording := _cached_stream(folder, cue, loop)
		if recording != null:
			return recording
	return _cached_stream(AUDIO_ROOT + "common/", cue, loop)


func wave(cue: String, sample_rate: int) -> PackedFloat32Array:
	var recording := level_stream(cue)
	if recording == null:
		return PackedFloat32Array()
	var key := "%d:%d" % [recording.get_instance_id(), sample_rate]
	if not _waves.has(key):
		_waves[key] = _decode_wave(recording, sample_rate)
	return _waves[key]


func _decode_wave(recording: AudioStream, sample_rate: int) -> PackedFloat32Array:
	var playback := recording.instantiate_playback()
	if playback == null:
		return PackedFloat32Array()
	var frames_left := ceili(recording.get_length() * sample_rate)
	# Mix into the same mono sample rate used by the spatial sound bus.
	var rate_scale := AudioServer.get_mix_rate() / float(sample_rate)
	var samples := PackedFloat32Array()
	playback.start()
	while frames_left > 0:
		var chunk := playback.mix_audio(rate_scale, mini(frames_left, 4096))
		if chunk.is_empty():
			break
		var offset := samples.size()
		samples.resize(offset + chunk.size())
		for i in chunk.size():
			samples[offset + i] = (chunk[i].x + chunk[i].y) * 0.5
		frames_left -= chunk.size()
	playback.stop()
	return _normalize_wave(samples)


## 把解码出来的单声道波形拉到统一 RMS 基线（与合成音色的 Synth.normalize_wave 同一公式）。
func _normalize_wave(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	if n <= 0:
		return buf
	var sum := 0.0
	var peak := 0.0
	for v in buf:
		var a := absf(v)
		if a > peak:
			peak = a
		sum += v * v
	var rms := sqrt(sum / float(n))
	if peak < 1e-6 or rms < 1e-6:
		return buf
	var k := TARGET_RMS / rms
	var k_peak := PEAK_CEIL / peak
	if k > k_peak:
		k = k_peak
	for i in n:
		buf[i] = buf[i] * k
	return buf


func _cached_stream(folder: String, cue: String, loop: bool) -> AudioStream:
	var key := "%s%s:%s" % [folder, cue, loop]
	if not _streams.has(key):
		_streams[key] = _find_stream(folder, cue, loop)
	return _streams[key]


func _find_stream(folder: String, cue: String, loop: bool) -> AudioStream:
	for format: String in FORMATS:
		var path := "%s%s.%s" % [folder, cue, format]
		if not ResourceLoader.exists(path, "AudioStream"):
			continue
		var asset := ResourceLoader.load(path, "AudioStream") as AudioStream
		if asset == null or asset.get_length() <= 0.0:
			continue
		# A shared recording can be a loop in one cue and a one-shot in another.
		var sample := asset.duplicate() as AudioStream
		if sample is AudioStreamWAV:
			sample.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
			if loop:
				sample.loop_begin = 0
				sample.loop_end = roundi(sample.get_length() * sample.mix_rate)
		elif sample is AudioStreamOggVorbis or sample is AudioStreamMP3:
			sample.loop = loop
			sample.loop_offset = 0.0
		return sample
	return null


func play_at(owner: Node3D, enemy: String, cue: String, kind: String, at: Vector3,
		options: Dictionary, sound_bus: Node) -> bool:
	var sample := stream(enemy, cue)
	if sample == null:
		return false
	_play_one_shot(owner, sample, kind, at, sound_bus, float(options.get("gain", 1.0)),
		float(options.get("rate", 1.0)))
	return true


func play_level_at(owner: Node3D, cue: String, at: Vector3, sound_bus: Node, gain := 1.0) -> void:
	var sample := level_stream(cue)
	if sample != null:
		_play_one_shot(owner, sample, cue, at, sound_bus, gain, 1.0)


func _channel_gain(sound_bus: Node, kind: String) -> float:
	if sound_bus == null or not is_instance_valid(sound_bus):
		var m_opt := clampf(float(TurnSession.get_option("audio.master", 1.0)), 0.0, 1.5)
		var fg_opt := clampf(float(TurnSession.get_option("audio.fg_volume", 1.0)), 0.0, 1.0)
		if m_opt <= 0.001 or fg_opt <= 0.0001:
			return 0.0
		return m_opt * fg_opt
	var m := float(sound_bus.master)
	if m <= 0.001 or bool(sound_bus.get("muted")):
		return 0.0
	var kg: float = float(sound_bus._kind_gain(kind)) if sound_bus.has_method("_kind_gain") else 1.0
	if kg <= 0.0001:
		return 0.0
	return m * kg


func make_level_loop(source: Node3D, cue: String) -> AudioStreamPlayer3D:
	var sample := level_stream(cue, true)
	if sample == null:
		return null
	var player := AudioStreamPlayer3D.new()
	player.stream = sample
	player.volume_db = -80.0
	# 循环在 update_level_loop() 里每帧重新 mix，需要知道自己属于哪个音色（前景/背景）。
	player.set_meta(&"turn_audio_kind", cue)
	player.set_meta(&"turn_audio_gain", 1.0)
	player.add_to_group(LOOP_GROUP)
	source.add_child(player)
	return player


func update_level_loop(player: AudioStreamPlayer3D, sound_bus: Node, gain: float, active := true) -> void:
	if player == null:
		return
	var kind := String(player.get_meta(&"turn_audio_kind", ""))
	player.set_meta(&"turn_audio_gain", gain)
	var ch := _channel_gain(sound_bus, kind)
	if not active or gain <= 0.0001 or ch <= 0.0001:
		player.volume_db = -80.0
		if player.playing:
			player.stop()
		return
	mix(player, sound_bus, kind, gain, 1.0)
	if not player.playing:
		player.play()


func _play_one_shot(owner: Node3D, sample: AudioStream, kind: String, at: Vector3,
		sound_bus: Node, gain: float, rate: float) -> void:
	var ch := _channel_gain(sound_bus, kind)
	if gain <= 0.0001 or ch <= 0.0001:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = sample
	player.volume_db = -80.0
	player.set_meta(&"turn_audio_kind", kind)
	player.set_meta(&"turn_audio_gain", gain)
	player.add_to_group(EMITTER_GROUP)
	owner.add_child(player)
	player.top_level = true
	player.global_position = at
	mix(player, sound_bus, kind, gain, rate)
	player.finished.connect(player.queue_free)
	player.play()


func mix(player: AudioStreamPlayer3D, sound_bus: Node, kind: String, gain: float, rate: float) -> void:
	if player == null:
		return
	if kind.is_empty():
		kind = String(player.get_meta(&"turn_audio_kind", ""))
	else:
		player.set_meta(&"turn_audio_kind", kind)
	player.set_meta(&"turn_audio_gain", gain)
	# 录音先做响度归一化，再叠音色增益与前景/背景总线增益。
	var norm := loudness_gain(player.stream)
	var lin := gain * norm * _channel_gain(sound_bus, kind)
	if lin <= 0.0001:
		player.volume_db = -80.0
		if player.playing:
			player.stop()
		return
	player.volume_db = linear_to_db(lin)
	player.pitch_scale = rate
	var eff_unit: float = float(sound_bus.unit_distance_for(kind)) if sound_bus.has_method("unit_distance_for") else 12.0
	var eff_max: float = float(sound_bus.max_distance_for(kind)) if sound_bus.has_method("max_distance_for") else float(sound_bus.max_dist)
	player.unit_size = eff_unit
	player.max_distance = eff_max if sound_bus.spatial else 0.0
	player.panning_strength = 1.0 if sound_bus.spatial else 0.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE if sound_bus.spatial \
		else AudioStreamPlayer3D.ATTENUATION_DISABLED


func sync_active_emitters(sound_bus: Node = null) -> void:
	var tree := get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group(EMITTER_GROUP):
			if node is AudioStreamPlayer3D and is_instance_valid(node):
				var p3 := node as AudioStreamPlayer3D
				var k := String(p3.get_meta(&"turn_audio_kind", ""))
				var g := float(p3.get_meta(&"turn_audio_gain", 1.0))
				if _channel_gain(sound_bus, k) * g <= 0.0001:
					p3.stop()
					p3.queue_free()
				elif sound_bus != null:
					mix(p3, sound_bus, k, g, p3.pitch_scale)
		for node in tree.get_nodes_in_group(LOOP_GROUP):
			if node is AudioStreamPlayer3D and is_instance_valid(node):
				var lp := node as AudioStreamPlayer3D
				var lk := String(lp.get_meta(&"turn_audio_kind", ""))
				var lg := float(lp.get_meta(&"turn_audio_gain", 1.0))
				if _channel_gain(sound_bus, lk) * lg <= 0.0001:
					lp.volume_db = -80.0
					if lp.playing:
						lp.stop()
				elif sound_bus != null and lp.playing:
					mix(lp, sound_bus, lk, lg, lp.pitch_scale)
	var master := clampf(float(TurnSession.get_option("audio.master", 1.0)), 0.0, 1.5)
	var fg := clampf(float(TurnSession.get_option("audio.fg_volume", 1.0)), 0.0, 1.0)
	if master <= 0.001 or fg <= 0.0001:
		for cue_k in _ui_players:
			var up: AudioStreamPlayer = _ui_players[cue_k]
			if is_instance_valid(up) and up.playing:
				up.stop()
		if is_instance_valid(_voice_player) and _voice_player.playing:
			_voice_player.stop()


func stop_one_shots(owner: Node3D) -> void:
	for child in owner.get_children():
		if child.is_in_group(EMITTER_GROUP):
			child.stop()
			child.queue_free()


func _ensure_voice_player() -> AudioStreamPlayer:
	if _voice_player == null or not is_instance_valid(_voice_player):
		_voice_player = AudioStreamPlayer.new()
		_voice_player.name = "VoicePlayer"
		_voice_player.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(_voice_player)
	return _voice_player


func play_ui(cue: String, gain := 0.6) -> void:
	var master := clampf(float(TurnSession.get_option("audio.master", 1.0)), 0.0, 1.5)
	var foreground := clampf(float(TurnSession.get_option("audio.fg_volume", 1.0)), 0.0, 1.0)
	if master <= 0.001 or foreground <= 0.0001 or gain <= 0.0001:
		var existing: AudioStreamPlayer = _ui_players.get(cue)
		if is_instance_valid(existing) and existing.playing:
			existing.stop()
		return
	var sample := _cached_stream(AUDIO_ROOT + "common/", cue, false)
	if sample == null:
		return
	var player: AudioStreamPlayer = _ui_players.get(cue)
	if player == null:
		player = AudioStreamPlayer.new()
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.stream = sample
		add_child(player)
		_ui_players[cue] = player
	player.volume_db = linear_to_db(gain * master * foreground * loudness_gain(sample))
	player.play()


func voice_stream(cue: String) -> AudioStream:
	if cue.strip_edges().is_empty():
		return null
	var rel := cue.strip_edges()
	if not rel.ends_with(".wav") and not rel.ends_with(".ogg") and not rel.ends_with(".mp3"):
		rel += ".wav"
	var key := "voice:" + rel
	if _streams.has(key):
		return _streams[key]
	var path := AUDIO_ROOT + "voice/" + rel
	var asset: AudioStream = null
	if ResourceLoader.exists(path, "AudioStream"):
		asset = ResourceLoader.load(path, "AudioStream") as AudioStream
	if asset == null and rel.ends_with(".wav") and FileAccess.file_exists(path):
		asset = AudioStreamWAV.load_from_file(path)
	if asset != null and asset.get_length() > 0.0:
		_streams[key] = asset
		return asset
	return null


func voice_duration(cue: String) -> float:
	var s := voice_stream(cue)
	return s.get_length() if s != null else 0.0


func play_voice(cue: String, gain := 1.0) -> float:
	var sample := voice_stream(cue)
	if sample == null:
		return 0.0
	var vp := _ensure_voice_player()
	vp.stop()
	var master := 1.0
	var fg := 1.0
	var sess := get_node_or_null("/root/TurnSession")
	if sess != null:
		if sess.has_method("sound_service"):
			var snd = sess.call("sound_service")
			if snd != null and snd.get("master") != null:
				master = float(snd.get("master"))
			elif sess.has_method("get_option"):
				master = float(sess.call("get_option", "audio.master", 1.0))
			if snd != null and snd.get("fg_volume") != null:
				fg = float(snd.get("fg_volume"))
			elif sess.has_method("get_option"):
				fg = float(sess.call("get_option", "audio.fg_volume", 1.0))
		elif sess.has_method("get_option"):
			master = float(sess.call("get_option", "audio.master", 1.0))
			fg = float(sess.call("get_option", "audio.fg_volume", 1.0))
	if master > 0.001 and fg > 0.0001 and gain > 0.0001:
		var norm := loudness_gain(sample)
		vp.stream = sample
		vp.volume_db = linear_to_db(gain * norm * master * fg)
		vp.play()
	return sample.get_length()


func is_voice_playing() -> bool:
	return is_instance_valid(_voice_player) and _voice_player.playing


func stop_voice() -> void:
	if _voice_player != null and is_instance_valid(_voice_player):
		_voice_player.stop()
