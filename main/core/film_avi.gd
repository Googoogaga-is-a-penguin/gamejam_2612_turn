extends RefCounted
## Interleaved Motion JPEG video and stereo 16-bit PCM audio.

const PCM_FRAME_BYTES := 4
const VIDEO_CHUNK := "00dc"
const AUDIO_CHUNK := "01wb"

var _file: FileAccess
var _riff: int
var _movie: int
var _total_frames: int
var _video_length: int
var _audio_length: int
var _video_frames := 0
var _audio_frames := 0
var _index := PackedInt64Array()


func start(path: String, size: Vector2i, fps: int, audio_rate: int) -> Error:
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return FileAccess.get_open_error()
	_riff = _chunk("RIFF", "AVI ")
	var header := _chunk("LIST", "hdrl")
	var main := _chunk("avih")
	_words([1000000 / fps, 0, 0, 0x110])
	_total_frames = _file.get_position()
	_words([0, 0, 2, size.x * size.y * 3, size.x, size.y, 0, 0, 0, 0])
	_close_chunk(main)
	var stream := _chunk("LIST", "strl")
	var stream_header := _chunk("strh")
	_file.store_buffer("vidsMJPG".to_ascii_buffer())
	_words([0, 0, 0, 1, fps, 0])
	_video_length = _file.get_position()
	_words([0, size.x * size.y * 3, 0xffffffff, 0])
	_file.store_16(0)
	_file.store_16(0)
	_file.store_16(size.x)
	_file.store_16(size.y)
	_close_chunk(stream_header)
	var format := _chunk("strf")
	_words([40, size.x, size.y])
	_file.store_16(1)
	_file.store_16(24)
	_file.store_buffer("MJPG".to_ascii_buffer())
	_words([size.x * size.y * 3, 0, 0, 0, 0])
	_close_chunk(format)
	_close_chunk(stream)
	_write_audio_header(audio_rate, fps)
	_close_chunk(header)
	_movie = _chunk("LIST", "movi")
	return OK


func _write_audio_header(rate: int, fps: int) -> void:
	var stream := _chunk("LIST", "strl")
	var bytes_per_second := rate * PCM_FRAME_BYTES
	var header := _chunk("strh")
	_file.store_buffer("auds".to_ascii_buffer())
	_words([0, 0, 0, 0, PCM_FRAME_BYTES, bytes_per_second, 0])
	_audio_length = _file.get_position()
	_words([0, ceili(float(bytes_per_second) / fps), 0xffffffff, PCM_FRAME_BYTES, 0, 0])
	_close_chunk(header)
	var format := _chunk("strf")
	_file.store_16(1) # PCM
	_file.store_16(2) # Stereo
	_words([rate, bytes_per_second])
	_file.store_16(PCM_FRAME_BYTES)
	_file.store_16(16)
	_close_chunk(format)
	_close_chunk(stream)


func add_frame(jpeg: PackedByteArray, pcm: PackedByteArray) -> Error:
	if jpeg.is_empty() or pcm.is_empty() or pcm.size() % PCM_FRAME_BYTES != 0:
		return ERR_INVALID_DATA
	if _file.get_position() + jpeg.size() + pcm.size() + 16 * (_index.size() / 2 + 2) + 32 >= 0xf0000000:
		return ERR_FILE_CANT_WRITE
	_write_frame_chunk(VIDEO_CHUNK, jpeg)
	_write_frame_chunk(AUDIO_CHUNK, pcm)
	_video_frames += 1
	_audio_frames += pcm.size() / PCM_FRAME_BYTES
	return _file.get_error()


func _write_frame_chunk(tag: String, data: PackedByteArray) -> void:
	var offset := _file.get_position() - _movie - 4
	var frame := _chunk(tag)
	_file.store_buffer(data)
	_close_chunk(frame)
	if data.size() % 2 != 0:
		_file.store_8(0)
	_index.append(offset)
	_index.append(data.size())


func finish() -> Error:
	_close_chunk(_movie)
	var idx := _chunk("idx1")
	for i in range(0, _index.size(), 4):
		_file.store_buffer(VIDEO_CHUNK.to_ascii_buffer())
		_words([0x10, _index[i], _index[i + 1]])
		_file.store_buffer(AUDIO_CHUNK.to_ascii_buffer())
		_words([0x10, _index[i + 2], _index[i + 3]])
	_close_chunk(idx)
	_close_chunk(_riff)
	_file.seek(_total_frames)
	_file.store_32(_video_frames)
	_file.seek(_video_length)
	_file.store_32(_video_frames)
	_file.seek(_audio_length)
	_file.store_32(_audio_frames)
	_file.flush()
	var result := _file.get_error()
	cancel()
	return result


func cancel() -> void:
	if _file != null:
		_file.close()
		_file = null


func _words(values: Array) -> void:
	for value: int in values:
		_file.store_32(value)


func _chunk(tag: String, kind := "") -> int:
	_file.store_buffer(tag.to_ascii_buffer())
	var size_pos := _file.get_position()
	_file.store_32(0)
	if not kind.is_empty():
		_file.store_buffer(kind.to_ascii_buffer())
	return size_pos


func _close_chunk(size_pos: int) -> void:
	var end := _file.get_position()
	_file.seek(size_pos)
	_file.store_32(end - size_pos - 4)
	_file.seek(end)
