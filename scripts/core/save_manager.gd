extends RefCounted

const SAVE_PATH := "user://save_v1.json"
const SAVE_VERSION := 1

func save_game(state: Dictionary) -> bool:
	var payload := {"version": SAVE_VERSION, "heroes": state.get("heroes", []), "floor": state.get("floor", 1), "gold": state.get("gold", 0)}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Unable to open save file for writing: %s" % FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	return true

func load_game() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_error("Unable to open save file for reading.")
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Save file is invalid; starting a new game.")
		return {}
	if int(parsed.get("version", 0)) != SAVE_VERSION:
		push_warning("Unsupported save version; starting a new game.")
		return {}
	return parsed
