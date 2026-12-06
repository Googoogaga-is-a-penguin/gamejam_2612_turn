extends RefCounted
## Single-stream Motion JPEG AVI. Godot supplies rendered frames and JPEG encoding.

var _file: FileAccess
var _riff: int
var _movie: int
var _total_frames: int
var _stream_length: int
var _index := PackedInt64Array()


func start(path: String, size: Vector2i, fps: int) -> Error:
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return FileAccess.get_open_error()
	_riff = _chunk("RIFF", "AVI ")
	var header := _chunk("LIST", "hdrl")
	var main := _chunk("avih")
	_words([1000000 / fps, 0, 0, 0x10])
	_total_frames = _file.get_position()
	_words([0, 0, 1, size.x * size.y * 3, size.x, size.y, 0, 0, 0, 0])
	_close_chunk(main)
	var stream := _chunk("LIST", "strl")
	var stream_header := _chunk("strh")
	_file.store_buffer("vidsMJPG".to_ascii_buffer())
	_words([0, 0, 0, 1, fps, 0])
	_stream_length = _file.get_position()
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
	_close_chunk(header)
	_movie = _chunk("LIST", "movi")
	return OK


func add_frame(jpeg: PackedByteArray) -> Error:
	if jpeg.is_empty():
		return ERR_INVALID_DATA
	if _file.get_position() + jpeg.size() + 16 * (_index.size() / 2 + 1) >= 0xf0000000:
		return ERR_FILE_CANT_WRITE
	var offset := _file.get_position() - _movie - 4
	var frame := _chunk("00dc")
	_file.store_buffer(jpeg)
	_close_chunk(frame)
	if jpeg.size() % 2 != 0:
		_file.store_8(0)
	_index.append(offset)
	_index.append(jpeg.size())
	return _file.get_error()


func finish() -> Error:
	_close_chunk(_movie)
	var idx := _chunk("idx1")
	for i in range(0, _index.size(), 2):
		_file.store_buffer("00dc".to_ascii_buffer())
		_words([0x10, _index[i], _index[i + 1]])
	_close_chunk(idx)
	_close_chunk(_riff)
	_file.seek(_total_frames)
	_file.store_32(_index.size() / 2)
	_file.seek(_stream_length)
	_file.store_32(_index.size() / 2)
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
