extends Node
## Optional recordings for campaign audio. Missing cues use the existing synthesizers.

const Catalog := preload("res://core/level_catalog.gd")
const AUDIO_ROOT := "res://runtime/audio/recordings/"
const ENEMIES := {
	"duelist": "mobs/mech_duelist",
	"wheel": "mobs/wheel_sentry",
	"fold": "bosses/phase_boss",
}
const FORMATS := ["wav", "ogg", "mp3"]
const EMITTER_GROUP := &"turn_enemy_audio_emitter"
var _streams: Dictionary = {}
var _waves: Dictionary = {}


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
	return samples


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
	if sound_bus.master <= 0.001:
		return true
	var player := AudioStreamPlayer3D.new()
	player.stream = sample
	player.add_to_group(EMITTER_GROUP)
	owner.add_child(player)
	player.top_level = true
	player.global_position = at
	mix(player, sound_bus, kind, float(options.get("gain", 1.0)), float(options.get("rate", 1.0)))
	player.finished.connect(player.queue_free)
	player.play()
	return true


func mix(player: AudioStreamPlayer3D, sound_bus: Node, kind: String, gain: float, rate: float) -> void:
	player.volume_db = linear_to_db(maxf(0.00001, gain * sound_bus.master * sound_bus._kind_gain(kind)))
	player.pitch_scale = rate
	player.max_distance = sound_bus.max_dist if sound_bus.spatial else 0.0
	player.panning_strength = 1.0 if sound_bus.spatial else 0.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE if sound_bus.spatial \
		else AudioStreamPlayer3D.ATTENUATION_DISABLED


func stop_one_shots(owner: Node3D) -> void:
	for child in owner.get_children():
		if child.is_in_group(EMITTER_GROUP):
			child.stop()
			child.queue_free()
