extends RefCounted
## Scene transforms are sampled once and replayed without running gameplay.
## Older keys spill to a temporary file, so recording can span a whole level.

const SAMPLE_RATE := 60.0
const CHUNK := 240
const STRIDE := 15 # time, 12 transform components, visibility, visual scalar

class Track:
	var live: WeakRef
	var bone := -1
	var parent: Track
	var ghost: Node3D
	var mesh: Mesh
	var material: Material
	var surface_overrides: Array[Material] = []
	var layers := 1
	var cast_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var start := 0.0
	var ended := INF
	var keys := PackedFloat32Array()
	var blocks: Array[Dictionary] = []
	var loaded := PackedFloat32Array()
	var loaded_index := -1
	var last_pose := Transform3D.IDENTITY
	var last_flag := -1
	var last_value := NAN
	var last_key := -1.0
	var last_observed := -1.0
	var saved_pose := Transform3D.IDENTITY
	var saved_visible := true
	var saved_value := 0.0
	var is_static := false
	var vis_kind := 0


class FxTrack:
	var live: WeakRef
	var times := PackedFloat32Array()
	var offsets := PackedInt64Array()
	var last_snapshot := PackedFloat32Array()
	var loaded := PackedFloat32Array()
	var loaded_index := -1
	var saved_snapshot := PackedFloat32Array()


var duration := 0.0
var _tracks: Array[Track] = []
var _ids := {}
var _active: Array[Track] = []
var _static_active: Array[Track] = []
var _fx_tracks: Array[FxTrack] = []
var _fx_ids := {}
var _scene: Node3D
var _player: Node3D
var _pending: Array[Node3D] = []
var _ghost_root: Node3D
var _file: FileAccess
var _path := ""
var _playing := false
var _traffic: Node
var _traffic_frames := PackedInt64Array()
var _traffic_frame := PackedFloat32Array()
var _traffic_frame_index := -1
var _occluders: Dictionary[OccluderInstance3D, Occluder3D] = {}

func setup(scene: Node3D, player: Node3D) -> bool:
	_scene = scene
	_player = player
	_path = "user://film-cache-%d.tmp" % OS.get_process_id()
	_file = FileAccess.open(_path, FileAccess.WRITE_READ)
	if _file == null:
		return false
	scene.get_tree().node_added.connect(_on_node_added)
	for source in scene.get_tree().get_nodes_in_group(&"film_traffic"):
		if scene.is_ancestor_of(source):
			_traffic = source
			break
	_register_tree(scene)
	return true


func dispose() -> void:
	if is_instance_valid(_scene) and _scene.is_inside_tree() and _scene.get_tree().node_added.is_connected(_on_node_added):
		_scene.get_tree().node_added.disconnect(_on_node_added)
	_file = null
	if not _path.is_empty() and FileAccess.file_exists(_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))
	_scene = null


func _on_node_added(node: Node) -> void:
	if not _playing and node is Node3D and not node is OccluderInstance3D and not node is SkeletonModifier3D \
			and not _is_cg_helper_node(node) and _is_level_node(node):
		_pending.append(node)


func _is_cg_helper_node(node: Node) -> bool:
	var nm := node.name
	return nm == &"WaveCGCam" or nm == &"FilmHistoricalGeometry"


func _is_level_node(node: Node3D) -> bool:
	# A pooled model can be detached even while one of its render leaves still
	# reports is_inside_tree(). Only use nodes still owned by this level.
	return is_instance_valid(node) and node.is_inside_tree() and is_instance_valid(_scene) \
		and (node == _scene or _scene.is_ancestor_of(node))


func _register_tree(node: Node) -> void:
	if _is_cg_helper_node(node):
		return
	if node is Node3D and not node is OccluderInstance3D and not node is SkeletonModifier3D:
		_register_node(node)
	for child in node.get_children():
		_register_tree(child)


func _register_node(node: Node3D) -> Track:
	var id := node.get_instance_id()
	var existing: Track = _ids.get(id)
	if existing != null and existing.ended == INF:
		return existing
	var track := Track.new()
	track.live = weakref(node)
	track.start = duration
	var parent := node.get_parent() as Node3D
	if not node.top_level and _is_level_node(parent):
		track.parent = _register_node(parent)
	track.vis_kind = 1 if node is Light3D else (2 if node is GeometryInstance3D else 0)
	if node is MeshInstance3D and node.mesh != null:
		track.mesh = node.mesh
		track.material = node.material_override
		track.layers = node.layers
		track.cast_shadow = node.cast_shadow
		for i in node.get_surface_override_material_count():
			track.surface_overrides.append(node.get_surface_override_material(i))
		if track.parent != null and node.get_script() == null and node.get_child_count() == 0:
			var nm := String(node.name)
			if nm.begins_with("Batch") or nm.begins_with("VesperBatch") or nm.begins_with("Truck") or nm.begins_with("VehBatch") or nm.begins_with("UpperBand") or nm.begins_with("LowerBand") or nm.begins_with("Skyline"):
				track.is_static = true
	_tracks.append(track)
	_ids[id] = track
	if not _fx_ids.has(id) and node.has_method("film_fx_snapshot") and node.has_method("film_fx_apply"):
		var fx_track := FxTrack.new()
		fx_track.live = weakref(node)
		_fx_tracks.append(fx_track)
		_fx_ids[id] = fx_track
	if track.is_static:
		_append(track, duration, node.transform, int(node.visible), _get_visual_value_fast(node, track.vis_kind))
		track.last_observed = duration
		_static_active.append(track)
	else:
		_active.append(track)
	if node is Skeleton3D:
		for index in node.get_bone_count():
			var bone_track := Track.new()
			bone_track.live = track.live
			bone_track.start = track.start
			bone_track.bone = index
			_tracks.append(bone_track)
			_active.append(bone_track)
	return track


func record(time: float) -> void:
	if _file == null or _playing:
		return
	duration = time
	if is_instance_valid(_traffic):
		var snapshot: PackedFloat32Array = _traffic.call("film_flow_snapshot")
		_traffic_frames.append(-1 if snapshot.is_empty() else _store_chunk(snapshot.to_byte_array()))
	for node in _pending:
		if is_instance_valid(node) and _is_level_node(node):
			_register_node(node)
	_pending.clear()
	var hidden: Variant = _player.get("_fp_hidden") if is_instance_valid(_player) else null
	var fp_hidden_ids := {}
	if hidden is Array:
		for hn in (hidden as Array):
			if is_instance_valid(hn):
				fp_hidden_ids[(hn as Object).get_instance_id()] = true
	var has_fp_hidden := not fp_hidden_ids.is_empty()
	var neck_cap: Variant = _player.get("_fp_neck_cap") if is_instance_valid(_player) else null
	var scene_ok := is_instance_valid(_scene) and _scene.is_inside_tree()
	for i in range(_static_active.size() - 1, -1, -1):
		var static_track := _static_active[i]
		var static_node := static_track.live.get_ref() as Node3D
		if not scene_ok or not is_instance_valid(static_node) or not static_node.is_inside_tree():
			static_track.ended = time
			_static_active[i] = _static_active.back()
			_static_active.pop_back()
	for i in range(_active.size() - 1, -1, -1):
		var track := _active[i]
		var node := track.live.get_ref() as Node3D
		if not scene_ok or not is_instance_valid(node) or not node.is_inside_tree():
			track.ended = time
			_active[i] = _active.back()
			_active.pop_back()
			continue
		if track.bone >= 0:
			var bone_pose := (node as Skeleton3D).get_bone_pose(track.bone)
			_sample(track, time, bone_pose, 1, 0.0)
			continue
		var pose := node.transform
		var vis := node.visible
		var flag := int(vis)
		if node == neck_cap:
			flag = 3
		elif not vis and ((has_fp_hidden and fp_hidden_ids.has(node.get_instance_id())) or bool(node.get_meta(&"turn_fp_hidden", false))):
			flag = 2
		var value := _get_visual_value_fast(node, track.vis_kind)
		_sample(track, time, pose, flag, value)
	for fx_track in _fx_tracks:
		var fx_node := fx_track.live.get_ref() as Node3D
		if not scene_ok or not _is_level_node(fx_node):
			continue
		var snap: PackedFloat32Array = fx_node.call("film_fx_snapshot")
		if snap.is_empty():
			continue
		if not _same_floats(snap, fx_track.last_snapshot):
			fx_track.times.append(time)
			fx_track.offsets.append(_store_chunk(snap.to_byte_array()))
			fx_track.last_snapshot = snap.duplicate()


static func _same_floats(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not is_equal_approx(a[i], b[i]):
			return false
	return true


func _sample(track: Track, time: float, pose: Transform3D, flag: int, value: float) -> void:
	if flag != track.last_flag or not pose.is_equal_approx(track.last_pose) or not is_equal_approx(value, track.last_value):
		# Preserve the stationary pose up to the sample before movement begins.
		if track.last_observed > track.last_key:
			_append(track, track.last_observed, track.last_pose, track.last_flag, track.last_value)
		_append(track, time, pose, flag, value)
	track.last_observed = time


func _append(track: Track, time: float, pose: Transform3D, flag: int, value: float) -> void:
	track.keys.append_array(PackedFloat32Array([
		time, pose.basis.x.x, pose.basis.x.y, pose.basis.x.z,
		pose.basis.y.x, pose.basis.y.y, pose.basis.y.z,
		pose.basis.z.x, pose.basis.z.y, pose.basis.z.z,
		pose.origin.x, pose.origin.y, pose.origin.z, float(flag), value,
	]))
	track.last_pose = pose
	track.last_flag = flag
	track.last_value = value
	track.last_key = time
	if track.keys.size() < CHUNK * STRIDE:
		return
	track.blocks.append({"time": track.keys[0], "offset": _store_chunk(track.keys.to_byte_array())})
	# Keep a shared key at the block boundary for interpolation during playback.
	track.keys = track.keys.slice(track.keys.size() - STRIDE)


func _store_chunk(raw: PackedByteArray) -> int:
	var packed := raw.compress(FileAccess.COMPRESSION_FASTLZ)
	_file.seek_end()
	var offset := _file.get_position()
	_file.store_32(raw.size())
	_file.store_32(packed.size())
	_file.store_buffer(packed)
	return offset


func _read_chunk(offset: int) -> PackedFloat32Array:
	_file.seek(offset)
	var raw_size := _file.get_32()
	var packed_size := _file.get_32()
	return _file.get_buffer(packed_size).decompress(raw_size, FileAccess.COMPRESSION_FASTLZ).to_float32_array()


func is_playing() -> bool:
	return _playing


func get_duration() -> float:
	return duration


func has_range(start_time: float, end_time: float) -> bool:
	return _file != null and duration > 0.0 and end_time > start_time + 0.001 \
		and start_time >= -0.001 and duration >= start_time + 0.005


func flush_sample(time: float) -> void:
	if _file == null or _playing:
		return
	if time > duration + 0.0005:
		record(time)


func apply_traffic_at_time(time: float, camera: Camera3D) -> void:
	if not is_instance_valid(_traffic) or _traffic_frames.is_empty() or camera == null:
		return
	var idx := clampi(int(roundf(time * SAMPLE_RATE)), 0, _traffic_frames.size() - 1)
	show_traffic_frame(idx, camera)


func show_traffic_frame(index: int, camera: Camera3D) -> void:
	if not is_instance_valid(_traffic):
		return
	if index != _traffic_frame_index:
		_traffic_frame_index = index
		_traffic_frame = _read_chunk(_traffic_frames[index]) if index >= 0 and index < _traffic_frames.size() and _traffic_frames[index] >= 0 else PackedFloat32Array()
	_traffic.call("film_render_flow", camera, _traffic_frame)


func begin_playback(parent: Node) -> void:
	if _playing or _file == null or not is_instance_valid(_scene):
		return
	_playing = true
	# A seek can show and hide many streamed chunks together. Suspend their
	# occluders while the replay changes chunk visibility.
	for node in _scene.find_children("*", "OccluderInstance3D", true, false):
		var instance := node as OccluderInstance3D
		if instance.occluder != null:
			_occluders[instance] = instance.occluder
			instance.occluder = null
	_ghost_root = Node3D.new()
	_ghost_root.name = "FilmHistoricalGeometry"
	parent.add_child(_ghost_root)
	for track in _tracks:
		var node := track.live.get_ref() as Node3D
		if _is_level_node(node) and track.ended == INF:
			if track.bone >= 0:
				track.saved_pose = (node as Skeleton3D).get_bone_pose(track.bone)
				continue
			track.saved_pose = node.transform
			track.saved_visible = node.visible
			track.saved_value = _get_visual_value(node)
	for fx_track in _fx_tracks:
		var fx_node := fx_track.live.get_ref() as Node3D
		if _is_level_node(fx_node):
			fx_track.saved_snapshot = fx_node.call("film_fx_snapshot")


func end_playback() -> void:
	if not _playing:
		return
	if is_instance_valid(_ghost_root):
		_ghost_root.queue_free()
		_ghost_root = null
	for track in _tracks:
		if is_instance_valid(track.ghost):
			track.ghost.queue_free()
		track.ghost = null
		track.loaded.clear()
		track.loaded_index = -1
		var node := track.live.get_ref() as Node3D
		if _is_level_node(node) and track.ended == INF:
			if track.bone >= 0:
				(node as Skeleton3D).set_bone_pose(track.bone, track.saved_pose)
				continue
			node.transform = track.saved_pose
			node.visible = track.saved_visible
			_set_visual_value(node, track.saved_value)

	if is_instance_valid(_player) and _player.has_method("sync_replay_pose"):
		_player.call("sync_replay_pose")
	for fx_track in _fx_tracks:
		fx_track.loaded.clear()
		fx_track.loaded_index = -1
		var fx_node := fx_track.live.get_ref() as Node3D
		if _is_level_node(fx_node) and not fx_track.saved_snapshot.is_empty():
			fx_node.call("film_fx_apply", fx_track.saved_snapshot, duration)

	for instance in _occluders:
		if is_instance_valid(instance) and instance.is_inside_tree():
			instance.occluder = _occluders[instance]
	_occluders.clear()
	_playing = false


func apply(time: float, first_person: bool) -> void:
	for track in _tracks:
		var in_range := time + 0.00001 >= track.start and time < track.ended
		var node := track.live.get_ref() as Node3D
		var live := track.ended == INF and _is_level_node(node)
		if track.bone >= 0 and (not in_range or not live):
			continue
		if not live:
			if not in_range and not is_instance_valid(track.ghost):
				continue
			node = _make_ghost(track)
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		if not in_range:
			_set_visible(node, false)
			continue
		if track.blocks.is_empty() and track.keys.size() == STRIDE and track.last_flag in [0, 1]:
			if track.bone >= 0:
				continue
			_set_visible(node, track.last_flag == 1)
			if node == track.ghost:
				node.transform = track.last_pose
				_set_visual_value(node, track.last_value)
			continue
		var keys := _keys_at(track, time)
		if keys.is_empty():
			continue
		var n := keys.size() / STRIDE
		var lo := 0
		var hi := n
		while lo + 1 < hi:
			var mid := (lo + hi) / 2
			if keys[mid * STRIDE] <= time + 0.000001:
				lo = mid
			else:
				hi = mid
		var at := lo * STRIDE
		var pose := _unpack(keys, at)
		if lo + 1 < n:
			var next := at + STRIDE
			var gap := keys[next] - keys[at]
			if gap > 0.0 and gap <= maxf(2.5 / SAMPLE_RATE, 0.12):
				pose = pose.interpolate_with(_unpack(keys, next), clampf((time - keys[at]) / gap, 0.0, 1.0))
		if track.bone >= 0:
			(node as Skeleton3D).set_bone_pose(track.bone, pose)
			continue
		node.transform = pose
		var flag := int(keys[at + 13])
		_set_visible(node, flag == 1 or (flag == 2 and not first_person) or (flag == 3 and first_person))
		_set_visual_value(node, keys[at + 14])
	if is_instance_valid(_player) and _player.has_method("sync_replay_pose"):
		_player.call("sync_replay_pose")
	for fx_track in _fx_tracks:
		var fx_node := fx_track.live.get_ref() as Node3D
		if not _is_level_node(fx_node) or fx_track.times.is_empty():
			continue
		var lo := 0
		var hi := fx_track.times.size()
		while lo + 1 < hi:
			var mid := (lo + hi) / 2
			if fx_track.times[mid] <= time + 0.000001:
				lo = mid
			else:
				hi = mid
		if fx_track.loaded_index != lo:
			fx_track.loaded = _read_chunk(fx_track.offsets[lo])
			fx_track.loaded_index = lo
		if not fx_track.loaded.is_empty():
			fx_node.call("film_fx_apply", fx_track.loaded, time)


func _keys_at(track: Track, time: float) -> PackedFloat32Array:
	if track.blocks.is_empty() or (not track.keys.is_empty() and time >= track.keys[0]):
		return track.keys
	var lo := 0
	var hi := track.blocks.size()
	while lo + 1 < hi:
		var mid := (lo + hi) / 2
		if track.blocks[mid]["time"] <= time:
			lo = mid
		else:
			hi = mid
	if track.loaded_index != lo:
		track.loaded = _read_chunk(track.blocks[lo]["offset"])
		track.loaded_index = lo
	return track.loaded


func _unpack(keys: PackedFloat32Array, i: int) -> Transform3D:
	return Transform3D(
		Vector3(keys[i + 1], keys[i + 2], keys[i + 3]),
		Vector3(keys[i + 4], keys[i + 5], keys[i + 6]),
		Vector3(keys[i + 7], keys[i + 8], keys[i + 9]),
		Vector3(keys[i + 10], keys[i + 11], keys[i + 12]))


func _make_ghost(track: Track) -> Node3D:
	if is_instance_valid(track.ghost):
		return track.ghost
	var node: Node3D
	if track.mesh != null:
		var copy := MeshInstance3D.new()
		copy.mesh = track.mesh
		copy.material_override = track.material
		copy.layers = track.layers
		copy.cast_shadow = track.cast_shadow
		for i in track.surface_overrides.size():
			copy.set_surface_override_material(i, track.surface_overrides[i])
		node = copy
	else:
		node = Node3D.new()
	var parent := _ghost_root
	if track.parent != null:
		parent = track.parent.live.get_ref() as Node3D
		if track.parent.ended != INF or not _is_level_node(parent):
			parent = _make_ghost(track.parent)
	parent.add_child(node)
	track.ghost = node
	return node


func _get_visual_value_fast(node: Node3D, kind: int) -> float:
	if kind == 2:
		return (node as GeometryInstance3D).transparency
	if kind == 1:
		return (node as Light3D).light_energy
	return 0.0


func _get_visual_value(node: Node3D) -> float:
	if node is Light3D:
		return node.light_energy
	if node is GeometryInstance3D:
		return node.transparency
	return 0.0


func _set_visible(node: Node3D, value: bool) -> void:
	if node.visible != value:
		node.visible = value


func _set_visual_value(node: Node3D, value: float) -> void:
	if node is Light3D:
		node.light_energy = value
	elif node is GeometryInstance3D:
		node.transparency = value
