extends RefCounted

# Keep the first level's saved binding available in the other playable levels.
const SAVE_PATH := "user://turn_cargo_interaction.json"


static func load_events(_actions: Dictionary, _same_desc: Callable) -> Array:
	if FileAccess.file_exists(SAVE_PATH):
		var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if value is Array:
			var saved: Array = []
			for entry in value:
				if entry is Dictionary:
					saved.append({"t": String(entry.get("t", "key")),
						"k": int(entry.get("k", 0)), "b": int(entry.get("b", 0))})
			if not saved.is_empty():
				return saved
	return [{"t": "key", "k": KEY_F}]


static func save_events(events: Array) -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(events))
