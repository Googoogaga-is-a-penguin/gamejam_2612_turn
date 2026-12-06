extends RefCounted
## Records the Master bus to a level-local, seekable stereo PCM timeline.

const MASTER := 0
const PCM_FRAME_BYTES := 4
# Godot's capture effect receives one 512-frame block for each speaker pair.
const MIX_BLOCK_FRAMES := 512
const MAX_SYNC_DRIFT := 0.08

var sample_rate := 0
var _capture: AudioEffectCapture
var _effect_index := -1
var _file: FileAccess
var _path := ""
var _speaker_pairs := 1
var _writing := false
var _align_next := true
var _segment_start := 0
var _written := 0
var _discarded := 0


func setup() -> Error:
	sample_rate = roundi(AudioServer.get_mix_rate())
	if sample_rate <= 0:
		return ERR_UNAVAILABLE
	_speaker_pairs = int(AudioServer.get_speaker_mode()) + 1
	_path = "user://film-audio-%d.pcm" % OS.get_process_id()
	_file = FileAccess.open(_path, FileAccess.WRITE_READ)
	if _file == null:
		return FileAccess.get_open_error()
	_effect_index = AudioServer.get_bus_effect_count(MASTER)
	_install_capture()
	AudioServer.set_bus_effect_enabled(MASTER, _effect_index, false)
	return OK


func _install_capture() -> void:
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 4.0
	AudioServer.add_bus_effect(MASTER, _capture, _effect_index)
	_discarded = 0


func dispose() -> void:
	if _capture != null:
		for index in AudioServer.get_bus_effect_count(MASTER):
			if AudioServer.get_bus_effect(MASTER, index) == _capture:
				AudioServer.remove_bus_effect(MASTER, index)
				break
		_capture = null
	_file = null
	if not _path.is_empty() and FileAccess.file_exists(_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))


func resume(time: float) -> void:
	if _writing:
		return
	_capture.clear_buffer()
	_discarded = _capture.get_discarded_frames()
	_segment_start = frame_at(time)
	_align_next = true
	AudioServer.set_bus_effect_enabled(MASTER, _effect_index, true)
	_writing = true


func suspend(time: float) -> void:
	if not _writing:
		return
	drain(time)
	AudioServer.set_bus_effect_enabled(MASTER, _effect_index, false)
	_writing = false
	# A mixer callback can reach slightly beyond the visible frame at a pause.
	_written = mini(_written, frame_at(time))
	_file.resize(_written * PCM_FRAME_BYTES)
	_file.flush()


func drain(time: float) -> void:
	var discarded := _capture.get_discarded_frames()
	if discarded != _discarded:
		# A partial surround block after an overrun would scramble the channels.
		AudioServer.remove_bus_effect(MASTER, _effect_index)
		_install_capture()
		_align_next = true
		return
	var available := _capture.get_frames_available()
	var packet_size := MIX_BLOCK_FRAMES * _speaker_pairs
	var count := available if _speaker_pairs == 1 else available - available % packet_size
	if count == 0:
		return
	var samples := _capture.get_buffer(count)
	if samples.is_empty():
		return
	var frames := samples.size() / _speaker_pairs
	var target_end := frame_at(time)
	var start := _written
	if _align_next or absi(target_end - (_written + frames)) > roundi(sample_rate * MAX_SYNC_DRIFT):
		start = target_end - frames
		_align_next = false
	var write_start := maxi(start, maxi(_written, _segment_start))
	var skip := write_start - start
	if skip >= frames:
		return
	var gain := 0.0 if AudioServer.is_bus_mute(MASTER) else AudioServer.get_bus_volume_linear(MASTER)
	var pcm := PackedByteArray()
	pcm.resize((frames - skip) * PCM_FRAME_BYTES)
	if gain > 0.0:
		for i in range(skip, frames):
			var sample := samples[i] if _speaker_pairs == 1 else _downmix(samples, i, packet_size)
			var offset := (i - skip) * PCM_FRAME_BYTES
			pcm.encode_s16(offset, roundi(clampf(sample.x * gain, -1.0, 1.0) * 32767.0))
			pcm.encode_s16(offset + 2, roundi(clampf(sample.y * gain, -1.0, 1.0) * 32767.0))
	_file.seek(write_start * PCM_FRAME_BYTES)
	_file.store_buffer(pcm)
	_written = write_start + frames - skip


func _downmix(samples: PackedVector2Array, frame: int, packet_size: int) -> Vector2:
	var first := (frame / MIX_BLOCK_FRAMES) * packet_size + frame % MIX_BLOCK_FRAMES
	var center_lfe := samples[first + MIX_BLOCK_FRAMES]
	var mixed := samples[first] + Vector2.ONE * (center_lfe.x * 0.707 + center_lfe.y * 0.25)
	for pair in range(2, _speaker_pairs):
		mixed += samples[first + pair * MIX_BLOCK_FRAMES] * 0.707
	return mixed


func frame_at(time: float) -> int:
	return maxi(0, roundi(time * sample_rate))


func read_pcm(start: int, count: int, clip_end: int) -> PackedByteArray:
	var pcm := PackedByteArray()
	var readable := clampi(mini(clip_end, _written) - start, 0, count)
	if readable > 0:
		_file.seek(start * PCM_FRAME_BYTES)
		pcm = _file.get_buffer(readable * PCM_FRAME_BYTES)
	pcm.resize(count * PCM_FRAME_BYTES)
	return pcm
