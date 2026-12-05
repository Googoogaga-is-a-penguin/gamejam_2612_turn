extends RefCounted
class_name TurnRuntimeCache
## Tier 2 Runtime Local Cache (machine/GPU/driver-dependent preprocessing).
##
## Architecture split:
##   - Tier 1 (Build-time / Pack-time Cook, `cook_all.py` -> `res://runtime/cooked/`):
##     Deterministic, hardware-independent assets (3D meshes, arenas, vehicle scenes,
##     procedural PBR textures, audio banks, NavField/fracture tables, shader catalog).
##   - Tier 2 (Runtime Local Cache, `user://runtime_cache/`):
##     Hardware/driver-dependent products generated on the player's machine on first run
##     (Vulkan/GLSL shader PSO precompilation state, GPU-rendered poster atlas, etc.).
##
## On every startup, `init_and_validate()` computes a deterministic SHA-256 fingerprint
## covering:
##   1. All shader sources & Tier 1 shader manifest hash (`shader_sources_hash`)
##   2. GPU adapter name, vendor, API version, rendering method & driver (`gpu_driver_id`)
##   3. Godot engine version (`godot_version`) & OS (`os_name`)
##   4. Cache schema version (`schema_version`)
##
## If the stored `user://runtime_cache/manifest.json` matches the fingerprint:
##   - Previously compiled shader pipeline keys are restored immediately, so startup
##     and level-entry shader prewarming skip redundant GPU compilation (0 ms stall).
##   - Validated local GPU artifacts (e.g. poster atlas) load directly from disk.
##
## If ANY component differs (shader edited, game patched, GPU/driver updated, Godot
## upgraded, or `--rebuild-runtime-cache` passed):
##   - Stale cache entries are automatically invalidated, shader precompilation re-runs,
##     and the updated manifest is persisted atomically to `user://runtime_cache/`.

const Cooked = preload("res://core/cooked_assets.gd")
const Bundle = preload("res://core/cooked_bundle.gd")

const CACHE_DIR := "user://runtime_cache"
const MANIFEST_PATH := "user://runtime_cache/manifest.json"
const SHADERS_BUNDLE_PATH := "res://runtime/cooked/shaders/all_materials.res"
const SCHEMA_VERSION := 1

static var _initialized := false
static var _disabled := false
static var _cache_hit := false
static var _invalid_reasons: PackedStringArray = PackedStringArray()
static var _fingerprint := ""
static var _components: Dictionary = {}
static var _manifest: Dictionary = {}
static var _warmed_keys: Dictionary = {}
static var _warmed_levels: Dictionary = {}
static var _local_artifacts: Dictionary = {}
static var _startup_complete := false
static var _dirty := false


static func is_enabled() -> bool:
	if not _initialized:
		init_and_validate()
	return not _disabled


static func is_cache_hit() -> bool:
	if not _initialized:
		init_and_validate()
	return _cache_hit


static func is_startup_complete() -> bool:
	if not _initialized:
		init_and_validate()
	return _cache_hit and _startup_complete


static func fingerprint() -> String:
	if not _initialized:
		init_and_validate()
	return _fingerprint


static func invalidation_reasons() -> PackedStringArray:
	if not _initialized:
		init_and_validate()
	return _invalid_reasons


static func warmed_keys() -> Dictionary:
	if not _initialized:
		init_and_validate()
	return _warmed_keys


static func reset_for_testing() -> void:
	_initialized = false
	_disabled = false
	_cache_hit = false
	_invalid_reasons = PackedStringArray()
	_fingerprint = ""
	_components.clear()
	_manifest.clear()
	_warmed_keys.clear()
	_warmed_levels.clear()
	_local_artifacts.clear()
	_startup_complete = false
	_dirty = false


static func init_and_validate(extra_salt := "") -> Dictionary:
	if _initialized and extra_salt.is_empty():
		return _status_dict()
	var t0 := Time.get_ticks_usec()
	_initialized = true
	_cache_hit = false
	_invalid_reasons = PackedStringArray()
	_warmed_keys.clear()
	_warmed_levels.clear()
	_local_artifacts.clear()
	_startup_complete = false
	_dirty = false

	var args := OS.get_cmdline_user_args()
	_disabled = "--no-runtime-cache" in args
	var force_rebuild := "--rebuild-runtime-cache" in args
	var cli_salt := extra_salt
	for a in args:
		if a.begins_with("--runtime-cache-salt="):
			cli_salt = a.substr("--runtime-cache-salt=".length())

	_components = _compute_components(cli_salt)
	_fingerprint = _hash_components(_components)

	if _disabled:
		_invalid_reasons.append("disabled_by_flag")
		print("[runtime_cache] DISABLED (--no-runtime-cache)")
		return _status_dict()

	var loaded := _read_manifest()
	if force_rebuild:
		_invalid_reasons.append("forced_rebuild")
	elif loaded.is_empty():
		_invalid_reasons.append("missing_manifest")
	elif int(loaded.get("schema_version", -1)) != SCHEMA_VERSION:
		_invalid_reasons.append("schema_version")
	else:
		var old_fp := String(loaded.get("fingerprint", ""))
		if old_fp != _fingerprint:
			var old_comp: Dictionary = loaded.get("components", {}) if loaded.get("components") is Dictionary else {}
			for k in _components.keys():
				if String(old_comp.get(k, "")) != String(_components[k]):
					_invalid_reasons.append(String(k))
			if _invalid_reasons.is_empty():
				_invalid_reasons.append("fingerprint_mismatch")

	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if _invalid_reasons.is_empty():
		_cache_hit = true
		_manifest = loaded
		_startup_complete = bool(loaded.get("startup_shaders_complete", false))
		var wk: Variant = loaded.get("warmed_material_keys", [])
		if wk is Array:
			for k in wk:
				var ks := String(k)
				if not ks.is_empty():
					_warmed_keys[ks] = true
		var wl: Variant = loaded.get("warmed_levels", {})
		if wl is Dictionary:
			_warmed_levels = (wl as Dictionary).duplicate(true)
		var la: Variant = loaded.get("local_artifacts", {})
		if la is Dictionary:
			_local_artifacts = (la as Dictionary).duplicate(true)
		print("[runtime_cache] HIT fp=%s warmed=%d startup=%s (%.1f ms)" % [
			_fingerprint.substr(0, 12), _warmed_keys.size(), str(_startup_complete), ms])
	else:
		_cache_hit = false
		_clear_stale_artifacts()
		_manifest = {
			"schema_version": SCHEMA_VERSION,
			"fingerprint": _fingerprint,
			"components": _components.duplicate(true),
			"startup_shaders_complete": false,
			"warmed_material_keys": [],
			"warmed_levels": {},
			"local_artifacts": {},
			"updated_at_unix": int(Time.get_unix_time_from_system()),
		}
		_dirty = true
		print("[runtime_cache] REBUILD fp=%s reasons=%s (%.1f ms)" % [
			_fingerprint.substr(0, 12), ",".join(_invalid_reasons), ms])
	return _status_dict()


static func is_material_warm(key: String) -> bool:
	if key.is_empty():
		return true
	if not _initialized:
		init_and_validate()
	if _disabled:
		return false
	return _warmed_keys.has(key)


static func record_warmed_key(key: String) -> void:
	if _disabled or key.is_empty():
		return
	if not _initialized:
		init_and_validate()
	if not _warmed_keys.has(key):
		_warmed_keys[key] = true
		_dirty = true


static func record_warmed_keys(keys: Array) -> void:
	if _disabled:
		return
	if not _initialized:
		init_and_validate()
	for k in keys:
		var ks := String(k)
		if not ks.is_empty() and not _warmed_keys.has(ks):
			_warmed_keys[ks] = true
			_dirty = true


static func mark_startup_complete(total_pipelines: int) -> void:
	if _disabled:
		return
	if not _initialized:
		init_and_validate()
	_startup_complete = true
	_manifest["startup_pipelines"] = total_pipelines
	_dirty = true
	save()


static func mark_level_warmed(level_id: String, newly_warmed: int) -> void:
	if _disabled:
		return
	if not _initialized:
		init_and_validate()
	if not level_id.is_empty():
		_warmed_levels[level_id] = {
			"newly_warmed": newly_warmed,
			"total_warmed_keys": _warmed_keys.size(),
			"unix": int(Time.get_unix_time_from_system()),
		}
		_dirty = true
	if _dirty:
		save()


static func save() -> bool:
	if _disabled:
		return false
	if not _initialized:
		init_and_validate()
	if DisplayServer.get_name() == "headless" and "--allow-headless-runtime-cache" not in OS.get_cmdline_user_args():
		# Headless has no real GPU/Vulkan PSO compilation; never poison real-GPU cache.
		return false
	var abs_dir := ProjectSettings.globalize_path(CACHE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var keys_arr: Array[String] = []
	for k in _warmed_keys.keys():
		keys_arr.append(String(k))
	keys_arr.sort()
	_manifest["schema_version"] = SCHEMA_VERSION
	_manifest["fingerprint"] = _fingerprint
	_manifest["components"] = _components.duplicate(true)
	_manifest["startup_shaders_complete"] = _startup_complete
	_manifest["warmed_material_keys"] = keys_arr
	_manifest["warmed_levels"] = _warmed_levels
	_manifest["local_artifacts"] = _local_artifacts
	_manifest["updated_at_unix"] = int(Time.get_unix_time_from_system())

	var tmp_path := MANIFEST_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_warning("[runtime_cache] failed to write %s" % tmp_path)
		return false
	f.store_string(JSON.stringify(_manifest, "  "))
	f.close()
	var err := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp_path),
		ProjectSettings.globalize_path(MANIFEST_PATH))
	if err != OK:
		# Fallback direct write if rename fails on some filesystems
		var f2 := FileAccess.open(MANIFEST_PATH, FileAccess.WRITE)
		if f2 == null:
			return false
		f2.store_string(JSON.stringify(_manifest, "  "))
		f2.close()
	_dirty = false
	return true


static func flush() -> void:
	if _dirty:
		save()


# ============================================== Tier 2 Local GPU Artifacts

static func compute_files_hash(paths: Array, extra := "") -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var sorted_paths: Array[String] = []
	for p in paths:
		sorted_paths.append(String(p))
	sorted_paths.sort()
	for p in sorted_paths:
		ctx.update(p.to_utf8_buffer())
		ctx.update(PackedByteArray([0]))
		if FileAccess.file_exists(p):
			var raw := FileAccess.get_file_as_bytes(p)
			ctx.update(raw)
		else:
			ctx.update("MISSING".to_utf8_buffer())
		ctx.update(PackedByteArray([10]))
	if not extra.is_empty():
		ctx.update(("extra:" + extra).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func load_local_image_texture(artifact_name: String, content_hash: String, generate_mips := true) -> ImageTexture:
	if not is_enabled() or DisplayServer.get_name() == "headless":
		return null
	if not _local_artifacts.has(artifact_name):
		return null
	var rec: Variant = _local_artifacts[artifact_name]
	if not (rec is Dictionary):
		return null
	if String((rec as Dictionary).get("hash", "")) != content_hash:
		return null
	var path := String((rec as Dictionary).get("path", ""))
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	var err := img.load(path)
	if err != OK or img.is_empty():
		return null
	if generate_mips:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func save_local_image_texture(artifact_name: String, content_hash: String, img: Image) -> bool:
	if not is_enabled() or img == null or img.is_empty():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	var abs_dir := ProjectSettings.globalize_path(CACHE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path := "%s/%s.png" % [CACHE_DIR, artifact_name]
	var err := img.save_png(path)
	if err != OK:
		return false
	_local_artifacts[artifact_name] = {
		"path": path,
		"hash": content_hash,
		"width": img.get_width(),
		"height": img.get_height(),
		"unix": int(Time.get_unix_time_from_system()),
	}
	_dirty = true
	return save()


# ============================================================ Fingerprinting

static func _compute_components(extra_salt: String) -> Dictionary:
	var adapter := RenderingServer.get_video_adapter_name()
	var vendor := RenderingServer.get_video_adapter_vendor()
	var api_ver := RenderingServer.get_video_adapter_api_version()
	var method := ""
	if RenderingServer.has_method("get_current_rendering_method"):
		method = String(RenderingServer.call("get_current_rendering_method"))
	var driver := ""
	if RenderingServer.has_method("get_current_rendering_driver_name"):
		driver = String(RenderingServer.call("get_current_rendering_driver_name"))
	var gpu_driver_id := "%s|%s|%s|%s|%s" % [adapter, vendor, api_ver, method, driver]

	var ver_info: Dictionary = Engine.get_version_info()
	var godot_ver := String(ver_info.get("string", "%s.%s.%s" % [
		ver_info.get("major", 0), ver_info.get("minor", 0), ver_info.get("patch", 0)]))

	var shader_hash := _compute_shader_sources_hash()

	var comp := {
		"shader_sources_hash": shader_hash,
		"gpu_driver_id": gpu_driver_id,
		"godot_version": godot_ver,
		"os_name": OS.get_name(),
		"display_driver": DisplayServer.get_name(),
		"schema_version": str(SCHEMA_VERSION),
	}
	if not extra_salt.is_empty():
		comp["salt"] = extra_salt
	return comp


static func _compute_shader_sources_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)

	var paths_set := {}
	var cooked_bundle := Cooked.load_cached(SHADERS_BUNDLE_PATH) as Bundle
	if cooked_bundle != null and cooked_bundle.data is Dictionary:
		var d: Dictionary = cooked_bundle.data
		if d.has("cooked_shader_hash"):
			ctx.update(("cooked_hash:" + String(d["cooked_shader_hash"])).to_utf8_buffer())
		var s_paths: Variant = d.get("shader_paths", [])
		if s_paths is Array:
			for sp in s_paths:
				var sps := String(sp)
				if not sps.is_empty():
					paths_set[sps] = true
		var mats: Variant = d.get("materials", [])
		if mats is Array:
			for m in mats:
				if m is ShaderMaterial:
					var sh: Shader = (m as ShaderMaterial).shader
					if sh != null:
						if not sh.resource_path.is_empty():
							paths_set[sh.resource_path] = true
						elif not sh.code.is_empty():
							ctx.update(("inline:%d\n" % sh.code.hash()).to_utf8_buffer())

	# Also discover any .gdshader / .gdshaderinc files directly under res://runtime/shaders
	# and res://runtime/levels (catches newly edited shaders even before re-running Tier 1 cook).
	_scan_shader_files("res://runtime/shaders", paths_set)
	_scan_shader_files("res://runtime/levels/rooftop_parkour", paths_set)
	_scan_shader_files("res://runtime/levels/space_hull", paths_set)

	var sorted_paths: Array[String] = []
	for p in paths_set.keys():
		sorted_paths.append(String(p))
	sorted_paths.sort()

	for p in sorted_paths:
		ctx.update(p.to_utf8_buffer())
		ctx.update(PackedByteArray([0]))
		if FileAccess.file_exists(p):
			ctx.update(FileAccess.get_file_as_bytes(p))
		elif ResourceLoader.exists(p):
			var res := ResourceLoader.load(p)
			if res is Shader:
				ctx.update((res as Shader).code.to_utf8_buffer())
		ctx.update(PackedByteArray([10]))

	return ctx.finish().hex_encode()


static func _scan_shader_files(dir_path: String, out: Dictionary) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fname := da.get_next()
	while not fname.is_empty():
		if not fname.begins_with("."):
			var full := dir_path.path_join(fname)
			if da.current_is_dir():
				_scan_shader_files(full, out)
			elif fname.ends_with(".gdshader") or fname.ends_with(".gdshaderinc"):
				out[full] = true
		fname = da.get_next()
	da.list_dir_end()


static func _hash_components(comp: Dictionary) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var keys: Array[String] = []
	for k in comp.keys():
		keys.append(String(k))
	keys.sort()
	for k in keys:
		ctx.update(("%s=%s\n" % [k, String(comp[k])]).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _read_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	return parsed as Dictionary if parsed is Dictionary else {}


static func _clear_stale_artifacts() -> void:
	var abs_dir := ProjectSettings.globalize_path(CACHE_DIR)
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.list_dir_begin()
	var fname := da.get_next()
	while not fname.is_empty():
		if not da.current_is_dir() and fname != "manifest.json":
			da.remove(fname)
		fname = da.get_next()
	da.list_dir_end()


static func _status_dict() -> Dictionary:
	return {
		"enabled": not _disabled,
		"hit": _cache_hit,
		"fingerprint": _fingerprint,
		"reasons": _invalid_reasons,
		"warmed_count": _warmed_keys.size(),
		"startup_complete": _startup_complete,
		"components": _components,
	}
