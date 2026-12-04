extends RefCounted

const Catalog = preload("res://core/level_catalog.gd")
const SAVE_PATH := "user://turn_progress.cfg"
const SECTION := "levels"
const LEGACY_RESUME := {
	"neon_alley": "city_street", "rain_plaza": "city_street", "neon_district": "city_street",
	"shadow_chamber": "antenna_plaza", "night_ward": "space_hull", "galleria_height_test": "galleria",
}

var _cleared := PackedStringArray()
var _resume_id := ""
var _dirty := false
var panopticon_story := ""
var _flashback_resume_id := ""


func load_progress() -> void:
	var save := ConfigFile.new()
	if save.load(SAVE_PATH) != OK:
		return
	var story: Variant = save.get_value(SECTION, "panopticon_story", "")
	if story in ["flashback", "airlock"]:
		panopticon_story = story
	if panopticon_story == "flashback":
		var previous := str(save.get_value(SECTION, "flashback_resume", "warehouse"))
		var chapter: String = LEGACY_RESUME.get(previous, previous)
		_flashback_resume_id = chapter if _is_flashback_level(Catalog.index_for_id(chapter)) else "warehouse"
	var cleared: Variant = save.get_value(SECTION, "cleared", PackedStringArray())
	if cleared is PackedStringArray:
		for id: String in cleared:
			if Catalog.index_for_id(id) >= 0 and not _cleared.has(id):
				_cleared.append(id)
	var resume: Variant = save.get_value(SECTION, "resume", "")
	var chapter: String = LEGACY_RESUME.get(resume, resume) if resume is String else ""
	if Catalog.index_for_id(chapter) >= 0 and not _cleared.has(chapter):
		_resume_id = chapter
	elif not _cleared.is_empty():
		_resume_id = _next_unfinished_id(-1)


func resume_index() -> int:
	if panopticon_story == "airlock":
		return Catalog.index_for_id("panopticon")
	if panopticon_story == "flashback":
		return Catalog.index_for_id(_flashback_resume_id)
	return Catalog.index_for_id(_resume_id)


func is_cleared(index: int) -> bool:
	return _cleared.has(Catalog.level_id(index))


func cleared_count() -> int:
	return _cleared.size()


func visit(index: int) -> Error:
	var id := Catalog.level_id(index)
	if panopticon_story == "flashback" and _is_flashback_level(index) and id != _flashback_resume_id:
		_flashback_resume_id = id
		_dirty = true
	if id != _resume_id and not _cleared.has(id):
		_resume_id = id
		_dirty = true
	return flush()


func complete(index: int) -> Error:
	var id := Catalog.level_id(index)
	if not _cleared.has(id):
		_cleared.append(id)
		if _resume_id.is_empty() or _resume_id == id:
			_resume_id = _next_unfinished_id(index)
		_dirty = true
	return flush()


func set_panopticon_story(phase: String) -> Error:
	if phase != panopticon_story:
		panopticon_story = phase
		_flashback_resume_id = "warehouse" if phase == "flashback" else ""
		_dirty = true
	return flush()


func flush() -> Error:
	if not _dirty:
		return OK
	var save := ConfigFile.new()
	save.set_value(SECTION, "resume", _resume_id)
	save.set_value(SECTION, "cleared", _cleared)
	save.set_value(SECTION, "panopticon_story", panopticon_story)
	if panopticon_story == "flashback":
		save.set_value(SECTION, "flashback_resume", _flashback_resume_id)
	var temporary := "%s.%d.tmp" % [SAVE_PATH, OS.get_process_id()]
	var result := save.save(temporary)
	if result == OK:
		result = DirAccess.rename_absolute(temporary, SAVE_PATH)
	if result != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	_dirty = result != OK
	return result


func _is_flashback_level(index: int) -> bool:
	if index < 0 or index >= Catalog.level_count():
		return false
	return Catalog.level_id(index) in [
		"warehouse", "city_street", "roof_entry", "rooftop_parkour", "antenna_plaza",
	]


func _next_unfinished_id(after: int) -> String:
	for offset in range(1, Catalog.level_count() + 1):
		var id := Catalog.level_id((after + offset) % Catalog.level_count())
		if not _cleared.has(id):
			return id
	return ""
