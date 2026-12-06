extends Object

static var _inst: RefCounted = null
static var _checked: bool = false

static var _frustum_frame: int = -1
static var _frustum_cam_id: int = 0
static var _frustum_planes: PackedFloat32Array = PackedFloat32Array()

static var _parts_frame: int = -1
static var _parts_cache: Dictionary = {}

static var _solids_cache_id: int = 0
static var _solids_cache_sz: int = -1
static var _solids_f32: PackedFloat32Array = PackedFloat32Array()

static var _walls_cache_id: int = 0
static var _walls_cache_sz: int = -1
static var _walls_f32: PackedFloat32Array = PackedFloat32Array()


static func inst() -> RefCounted:
	if not _checked:
		_checked = true
		if ClassDB.class_exists(&"TurnNative"):
			_inst = ClassDB.instantiate(&"TurnNative")
	return _inst


static func new_instance() -> RefCounted:
	if ClassDB.class_exists(&"TurnNative"):
		return ClassDB.instantiate(&"TurnNative")
	return null


static func is_llvmpipe() -> bool:
	return RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe")


static func get_frustum_planes(cam: Camera3D) -> PackedFloat32Array:
	if cam == null or not is_instance_valid(cam):
		return PackedFloat32Array()
	var f := Engine.get_process_frames()
	var cid := cam.get_instance_id()
	if f == _frustum_frame and cid == _frustum_cam_id and _frustum_planes.size() == 24:
		return _frustum_planes
	var planes: Array[Plane] = cam.get_frustum()
	if planes.size() < 6:
		return PackedFloat32Array()
	if _frustum_planes.size() != 24:
		_frustum_planes.resize(24)
	var inside_pt: Vector3 = cam.global_position - cam.global_transform.basis.z * 2.5
	for i in 6:
		var pl: Plane = planes[i]
		var nx := pl.normal.x
		var ny := pl.normal.y
		var nz := pl.normal.z
		var d := pl.d
		if nx * inside_pt.x + ny * inside_pt.y + nz * inside_pt.z - d > 0.0:
			nx = -nx
			ny = -ny
			nz = -nz
			d = -d
		var o := i * 4
		_frustum_planes[o + 0] = nx
		_frustum_planes[o + 1] = ny
		_frustum_planes[o + 2] = nz
		_frustum_planes[o + 3] = d
	_frustum_frame = f
	_frustum_cam_id = cid
	return _frustum_planes


static func sphere_in_frustum(center: Vector3, rad: float, planes: PackedFloat32Array) -> bool:
	var np := planes.size() >> 2
	for p in np:
		var o := p << 2
		if planes[o] * center.x + planes[o + 1] * center.y + planes[o + 2] * center.z - planes[o + 3] > rad:
			return false
	return true


static func get_hit_parts_entry(rig: Object) -> Dictionary:
	if rig == null or not is_instance_valid(rig) or not rig.has_method("hit_parts"):
		return {"parts": [], "f32": PackedFloat32Array()}
	var f := Engine.get_process_frames()
	if f != _parts_frame:
		_parts_frame = f
		_parts_cache.clear()
	var rid := rig.get_instance_id()
	if _parts_cache.has(rid):
		return _parts_cache[rid]
	var parts: Array = rig.hit_parts()
	var n := parts.size()
	var arr := PackedFloat32Array()
	arr.resize(n * 8)
	for i in n:
		var p: Dictionary = parts[i]
		var a: Vector3 = p["a"]
		var b: Vector3 = p["b"]
		var nm := String(p.get("name", ""))
		var is_arm := 1.0 if (nm.find("arm") >= 0 or nm.find("hand") >= 0 or nm.find("finger") >= 0) else 0.0
		var o := i * 8
		arr[o + 0] = a.x; arr[o + 1] = a.y; arr[o + 2] = a.z
		arr[o + 3] = b.x; arr[o + 4] = b.y; arr[o + 5] = b.z
		arr[o + 6] = float(p["r"])
		arr[o + 7] = is_arm
	var entry := {"parts": parts, "f32": arr}
	_parts_cache[rid] = entry
	return entry


static func pack_parts_f32(parts: Array) -> PackedFloat32Array:
	var n := parts.size()
	var arr := PackedFloat32Array()
	arr.resize(n * 8)
	for i in n:
		var p: Dictionary = parts[i]
		var a: Vector3 = p["a"]
		var b: Vector3 = p["b"]
		var nm := String(p.get("name", ""))
		var is_arm := 1.0 if (nm.find("arm") >= 0 or nm.find("hand") >= 0 or nm.find("finger") >= 0) else 0.0
		var o := i * 8
		arr[o + 0] = a.x; arr[o + 1] = a.y; arr[o + 2] = a.z
		arr[o + 3] = b.x; arr[o + 4] = b.y; arr[o + 5] = b.z
		arr[o + 6] = float(p["r"])
		arr[o + 7] = is_arm
	return arr


static func get_solids_f32(solids: Array) -> PackedFloat32Array:
	var n := solids.size()
	var sid := solids.hash() if n <= 8 else (n * 1315423911)
	if n > 0 and solids[0] is AABB:
		var b0: AABB = solids[0]
		var bn: AABB = solids[n - 1]
		sid = int(b0.position.x * 100.0) ^ (int(bn.position.z * 100.0) << 10) ^ n
	if sid == _solids_cache_id and n == _solids_cache_sz:
		return _solids_f32
	_solids_f32.resize(n * 6)
	var w := 0
	for s in solids:
		if s is AABB:
			var b: AABB = s
			_solids_f32[w + 0] = b.position.x
			_solids_f32[w + 1] = b.position.y
			_solids_f32[w + 2] = b.position.z
			_solids_f32[w + 3] = b.position.x + b.size.x
			_solids_f32[w + 4] = b.position.y + b.size.y
			_solids_f32[w + 5] = b.position.z + b.size.z
			w += 6
	if w != _solids_f32.size():
		_solids_f32.resize(w)
	_solids_cache_id = sid
	_solids_cache_sz = n
	return _solids_f32


static func get_walls_f32(walls: Array) -> PackedFloat32Array:
	var n := walls.size()
	if n == 0:
		return PackedFloat32Array()
	var wid := n
	if walls[0] is Dictionary:
		var d0: Dictionary = walls[0]
		var dn: Dictionary = walls[n - 1]
		var a0: Vector2 = d0.get("a", Vector2.ZERO)
		var bn: Vector2 = dn.get("b", Vector2.ZERO)
		wid = int(a0.x * 100.0) ^ (int(bn.y * 100.0) << 9) ^ n
	if wid == _walls_cache_id and n == _walls_cache_sz:
		return _walls_f32
	_walls_f32.resize(n * 4)
	var w := 0
	for seg in walls:
		if seg is Dictionary:
			var a: Vector2 = seg["a"]
			var b: Vector2 = seg["b"]
			_walls_f32[w + 0] = a.x
			_walls_f32[w + 1] = a.y
			_walls_f32[w + 2] = b.x
			_walls_f32[w + 3] = b.y
			w += 4
	if w != _walls_f32.size():
		_walls_f32.resize(w)
	_walls_cache_id = wid
	_walls_cache_sz = n
	return _walls_f32
