extends RefCounted
## Fingerprints the inputs to each offline level build. Generated bakes are outputs.

const BUILD_TOOLS := [
	"res://tools/cook_assets.gd",
	"res://tools/arena_cook_inputs.gd",
	"res://core/cooked_assets.gd",
	"res://core/cooked_bundle.gd",
	"res://core/mesh_fixer.gd",
	"res://core/static_batch.gd",
]

var _references := RegEx.create_from_string("[\"'](res://[^\"'\\s]+)[\"']")
var _classes := RegEx.create_from_string("\\bTurn[A-Z]\\w*\\b")
var _class_paths := {}
var _dependencies := {}
var _hashes := {}


func _init() -> void:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		_class_paths[entry["class"]] = entry["path"]


func fingerprint(spec: Dictionary) -> String:
	var pending: Array = [spec["script"]]
	var visited := {}
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if visited.has(path):
			continue
		visited[path] = true
		pending.append_array(_get_dependencies(path))
	for tool: String in BUILD_TOOLS:
		visited[tool] = true
	var paths := visited.keys()
	paths.sort()
	var inputs: Array = [spec, Engine.get_version_info()["string"]]
	for path: String in paths:
		if not _hashes.has(path):
			_hashes[path] = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		inputs.append([path, _hashes[path]])
	return JSON.stringify(inputs).sha256_text()


func _get_dependencies(path: String) -> Array:
	if _dependencies.has(path):
		return _dependencies[path]
	var found := {}
	if FileAccess.file_exists(path + ".import"):
		found[path + ".import"] = true
	var extension := path.get_extension()
	if extension in ["gd", "tscn", "tres", "gdshader", "gdshaderinc"] and FileAccess.file_exists(path):
		var source := FileAccess.get_file_as_string(path)
		for match_: RegExMatch in _references.search_all(source):
			var ref := match_.get_string(1)
			if ref.ends_with("/") or ref.contains("%"):
				var folder := ref.trim_suffix("/") if ref.ends_with("/") else ref.get_slice("%", 0).get_base_dir()
				# Only walk scoped asset directories used by procedural loaders.
				if folder.trim_prefix("res://").get_slice_count("/") >= 3:
					_add_directory(folder, found)
			else:
				found[ref] = true
		if extension == "gd":
			for match_: RegExMatch in _classes.search_all(source):
				var name := match_.get_string()
				if _class_paths.has(name):
					found[_class_paths[name]] = true
	var inputs: Array = []
	for ref: String in found:
		if not ref.begins_with("res://runtime/cooked/"):
			inputs.append(ref)
	_dependencies[path] = inputs
	return inputs


func _add_directory(folder: String, found: Dictionary) -> void:
	if folder.begins_with("res://runtime/cooked/"):
		return
	for file: String in DirAccess.get_files_at(folder):
		if not file.begins_with(".") and file.get_extension() not in ["uid", "import"]:
			found[folder.path_join(file)] = true
	for child: String in DirAccess.get_directories_at(folder):
		if not child.begins_with("."):
			_add_directory(folder.path_join(child), found)
