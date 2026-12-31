extends RefCounted

const SAVE_PATH := "user://save_v1.json"
const SAVE_VERSION := 1
const BACKUP_SUFFIX := ".bak"
const TEMP_SUFFIX := ".tmp"

const LOAD_OK := 0
const LOAD_NOT_FOUND := 1
const LOAD_RECOVERED_FROM_BACKUP := 2
const LOAD_CORRUPT := 3
const LOAD_UNSUPPORTED_VERSION := 4
const LOAD_INVALID_STRUCTURE := 5
const LOAD_READ_ERROR := 6

const REQUIRED_HERO_FIELDS := ["id", "name", "class", "level", "hp", "max_hp", "attack", "defense", "alive", "xp"]
const MAX_PARTY_SIZE := 5

var save_path: String
var last_load_status: int = LOAD_NOT_FOUND
var last_save_error: String = ""
var last_archived_path: String = ""
var last_found_version: int = -1

func _init(path: String = SAVE_PATH) -> void:
	save_path = path

func save_game(state: Dictionary) -> bool:
	last_save_error = ""
	last_archived_path = ""
	var prepared := _prepare_payload(state)
	if not bool(prepared["ok"]):
		last_save_error = String(prepared["error"])
		push_error("Save validation failed: %s" % last_save_error)
		return false
	var payload: Dictionary = prepared["payload"]
	var temp_path := save_path + TEMP_SUFFIX
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		last_save_error = "Не удалось открыть временный файл для записи (код %d)." % FileAccess.get_open_error()
		push_error(last_save_error)
		return false
	# In Godot 4.3 get_error() may remain OK after a failed fwrite/fflush,
	# so the read-back verification below is the primary integrity check.
	file.store_string(JSON.stringify(payload, "\t"))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_remove_file(temp_path)
		last_save_error = "Ошибка записи временного файла (код %d)." % write_error
		push_error(last_save_error)
		return false
	var verification := _read_file(temp_path)
	if int(verification["status"]) != LOAD_OK:
		_remove_file(temp_path)
		last_save_error = "Записанный файл не прошёл проверку: %s" % String(verification["error"])
		push_error(last_save_error)
		return false
	if FileAccess.file_exists(save_path):
		var existing := _read_file(save_path)
		if int(existing["status"]) == LOAD_OK:
			if not _replace_file_copy(save_path, save_path + BACKUP_SUFFIX):
				_remove_file(temp_path)
				last_save_error = "Не удалось создать резервную копию предыдущего сохранения."
				push_error(last_save_error)
				return false
		else:
			var archived := _archive_file(save_path, "damaged")
			if archived.is_empty():
				_remove_file(temp_path)
				last_save_error = "Не удалось сохранить копию повреждённого файла перед заменой."
				push_error(last_save_error)
				return false
			last_archived_path = archived
		if not _remove_file(save_path):
			_remove_file(temp_path)
			last_save_error = "Не удалось подготовить файл сохранения к замене."
			push_error(last_save_error)
			return false
	var rename_error := _rename_file(temp_path, save_path)
	if rename_error != OK:
		_remove_file(temp_path)
		if not FileAccess.file_exists(save_path) and FileAccess.file_exists(save_path + BACKUP_SUFFIX):
			_replace_file_copy(save_path + BACKUP_SUFFIX, save_path)
		last_save_error = "Не удалось заменить файл сохранения (код %d)." % rename_error
		push_error(last_save_error)
		return false
	return true

func load_game() -> Dictionary:
	last_load_status = LOAD_NOT_FOUND
	last_archived_path = ""
	last_found_version = -1
	var primary := _read_file(save_path)
	var primary_status := int(primary["status"])
	if primary_status == LOAD_OK:
		last_load_status = LOAD_OK
		return primary["payload"]
	if primary_status == LOAD_NOT_FOUND:
		var backup := _read_file(save_path + BACKUP_SUFFIX)
		if int(backup["status"]) == LOAD_OK:
			last_load_status = LOAD_RECOVERED_FROM_BACKUP
			push_warning("Primary save is missing; loaded backup.")
			return backup["payload"]
		last_load_status = LOAD_NOT_FOUND
		return {}
	if primary_status == LOAD_UNSUPPORTED_VERSION:
		last_found_version = int(primary.get("found_version", -1))
		last_load_status = LOAD_UNSUPPORTED_VERSION
		last_archived_path = _archive_and_remove_primary("v%d" % last_found_version)
		push_warning("Unsupported save version %d." % last_found_version)
		return {}
	if primary_status == LOAD_CORRUPT or primary_status == LOAD_INVALID_STRUCTURE:
		last_archived_path = _archive_and_remove_primary("corrupt")
		var backup := _read_file(save_path + BACKUP_SUFFIX)
		if int(backup["status"]) == LOAD_OK:
			last_load_status = LOAD_RECOVERED_FROM_BACKUP
			push_warning("Primary save is damaged; loaded backup.")
			return backup["payload"]
		last_load_status = primary_status
		push_warning("Save file is invalid: %s" % String(primary["error"]))
		return {}
	last_load_status = LOAD_READ_ERROR
	push_warning("Unable to read save file: %s" % String(primary["error"]))
	return {}

func _prepare_payload(state: Dictionary) -> Dictionary:
	var candidate := {
		"version": SAVE_VERSION,
		"heroes": state.get("heroes", []),
		"floor": state.get("floor", 1),
		"gold": state.get("gold", 0)
	}
	var result := _validate_payload(candidate)
	if int(result["status"]) != LOAD_OK:
		return {"ok": false, "payload": {}, "error": String(result["error"])}
	return {"ok": true, "payload": result["payload"], "error": ""}

func _validate_payload(parsed: Variant) -> Dictionary:
	if typeof(parsed) != TYPE_DICTIONARY:
		return _invalid("корень сохранения не является объектом")
	var root: Dictionary = parsed
	if not root.has("version") or not _is_integral_number(root["version"]):
		return _invalid("отсутствует или некорректна версия формата")
	var version := int(root["version"])
	if version != SAVE_VERSION:
		return {
			"status": LOAD_UNSUPPORTED_VERSION,
			"payload": {},
			"error": "неподдерживаемая версия сохранения: %d" % version,
			"found_version": version
		}
	var raw_heroes: Variant = root.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return _invalid("поле heroes отсутствует или не является массивом")
	var raw_heroes_array: Array = raw_heroes
	if raw_heroes_array.is_empty():
		return _invalid("список героев пуст")
	if raw_heroes_array.size() > MAX_PARTY_SIZE:
		return _invalid("в сохранении больше %d героев" % MAX_PARTY_SIZE)
	var normalized_heroes: Array[Dictionary] = []
	for index in range(raw_heroes_array.size()):
		var hero_result := _validate_hero(raw_heroes_array[index], index)
		if not bool(hero_result["ok"]):
			return _invalid(String(hero_result["error"]))
		var normalized_hero: Dictionary = hero_result["hero"]
		normalized_heroes.append(normalized_hero)
	if not root.has("floor") or not _is_integral_number(root["floor"]):
		return _invalid("поле floor отсутствует или не является целым числом")
	var floor_value := int(root["floor"])
	if floor_value < 1:
		return _invalid("этаж должен быть не меньше 1")
	if not root.has("gold") or not _is_integral_number(root["gold"]):
		return _invalid("поле gold отсутствует или не является целым числом")
	var gold_value := int(root["gold"])
	if gold_value < 0:
		return _invalid("золото не может быть отрицательным")
	return {
		"status": LOAD_OK,
		"payload": {
			"version": SAVE_VERSION,
			"heroes": normalized_heroes,
			"floor": floor_value,
			"gold": gold_value
		},
		"error": ""
	}

func _validate_hero(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "герой #%d не является объектом" % (index + 1), "hero": {}}
	var hero: Dictionary = raw
	for field in REQUIRED_HERO_FIELDS:
		if not hero.has(field):
			return {"ok": false, "error": "у героя #%d отсутствует поле %s" % [index + 1, field], "hero": {}}
	for field in ["id", "name", "class"]:
		if typeof(hero[field]) != TYPE_STRING or String(hero[field]).strip_edges().is_empty():
			return {"ok": false, "error": "у героя #%d поле %s должно быть непустой строкой" % [index + 1, field], "hero": {}}
	if typeof(hero["alive"]) != TYPE_BOOL:
		return {"ok": false, "error": "у героя #%d поле alive должно быть bool" % (index + 1), "hero": {}}
	for field in ["level", "hp", "max_hp", "attack", "defense", "xp"]:
		if not _is_integral_number(hero[field]):
			return {"ok": false, "error": "у героя #%d поле %s должно быть целым числом" % [index + 1, field], "hero": {}}
	var level := int(hero["level"])
	var hp := int(hero["hp"])
	var max_hp := int(hero["max_hp"])
	var attack := int(hero["attack"])
	var defense := int(hero["defense"])
	var xp := int(hero["xp"])
	if level < 1:
		return {"ok": false, "error": "у героя #%d уровень должен быть не меньше 1" % (index + 1), "hero": {}}
	if max_hp < 1:
		return {"ok": false, "error": "у героя #%d max_hp должен быть не меньше 1" % (index + 1), "hero": {}}
	if hp < 0 or hp > max_hp:
		return {"ok": false, "error": "у героя #%d hp вне диапазона 0..max_hp" % (index + 1), "hero": {}}
	if attack < 0 or defense < 0 or xp < 0:
		return {"ok": false, "error": "у героя #%d отрицательные характеристики" % (index + 1), "hero": {}}
	var normalized: Dictionary = hero.duplicate(true)
	normalized["level"] = level
	normalized["hp"] = hp
	normalized["max_hp"] = max_hp
	normalized["attack"] = attack
	normalized["defense"] = defense
	normalized["xp"] = xp
	normalized["alive"] = bool(hero["alive"])
	return {"ok": true, "error": "", "hero": normalized}

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _invalid(reason: String) -> Dictionary:
	return {"status": LOAD_INVALID_STRUCTURE, "payload": {}, "error": reason}

func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"status": LOAD_NOT_FOUND, "payload": {}, "error": "файл не найден"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"status": LOAD_READ_ERROR, "payload": {}, "error": "не удалось открыть файл (код %d)" % FileAccess.get_open_error()}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {"status": LOAD_CORRUPT, "payload": {}, "error": "файл пуст"}
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return {"status": LOAD_CORRUPT, "payload": {}, "error": "ошибка JSON (строка %d): %s" % [json.get_error_line(), json.get_error_message()]}
	return _validate_payload(json.data)

func _archive_and_remove_primary(tag: String) -> String:
	var archived := _archive_file(save_path, tag)
	if not archived.is_empty():
		_remove_file(save_path)
	return archived

func _global_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)

func _copy_file(from_path: String, to_path: String) -> bool:
	var error := DirAccess.copy_absolute(_global_path(from_path), _global_path(to_path))
	if error != OK:
		push_error("Unable to copy %s to %s (error %d)." % [from_path, to_path, error])
		return false
	return true

func _rename_file(from_path: String, to_path: String) -> Error:
	return DirAccess.rename_absolute(_global_path(from_path), _global_path(to_path))

func _replace_file_copy(from_path: String, to_path: String) -> bool:
	var temp_path := to_path + TEMP_SUFFIX
	var rollback_path := to_path + ".old"
	if FileAccess.file_exists(temp_path) and not _remove_file(temp_path):
		return false
	if not _copy_file(from_path, temp_path):
		_remove_file(temp_path)
		return false
	var verification := _read_file(temp_path)
	if int(verification["status"]) != LOAD_OK:
		_remove_file(temp_path)
		push_error("Refusing to replace %s: copied file failed validation: %s" % [to_path, String(verification["error"])])
		return false
	var had_destination := FileAccess.file_exists(to_path)
	if had_destination:
		if FileAccess.file_exists(rollback_path) and not _remove_file(rollback_path):
			_remove_file(temp_path)
			return false
		if not _copy_file(to_path, rollback_path):
			_remove_file(rollback_path)
			_remove_file(temp_path)
			return false
	var rename_error := _rename_file(temp_path, to_path)
	if rename_error == OK:
		if FileAccess.file_exists(rollback_path):
			_remove_file(rollback_path)
		return true
	if FileAccess.file_exists(to_path):
		_remove_file(temp_path)
		if FileAccess.file_exists(rollback_path):
			_remove_file(rollback_path)
		push_error("Unable to replace %s (error %d); previous file kept." % [to_path, rename_error])
		return false
	if not had_destination:
		_remove_file(temp_path)
		push_error("Unable to replace %s (error %d)." % [to_path, rename_error])
		return false
	if FileAccess.file_exists(rollback_path):
		var restore_error := _rename_file(rollback_path, to_path)
		if restore_error != OK:
			push_error("Unable to replace %s (error %d) and unable to restore previous file (error %d)." % [to_path, rename_error, restore_error])
			return false
		_remove_file(temp_path)
		push_error("Unable to replace %s (error %d); previous file restored." % [to_path, rename_error])
		return false
	_remove_file(temp_path)
	push_error("Unable to replace %s (error %d); previous file is missing." % [to_path, rename_error])
	return false

func _remove_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var error := DirAccess.remove_absolute(_global_path(path))
	if error != OK:
		push_error("Unable to remove %s (error %d)." % [path, error])
		return false
	return true

func _archive_file(path: String, tag: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var archive_path := "%s.%s-%s" % [path, tag, stamp]
	var suffix := 1
	while FileAccess.file_exists(archive_path):
		archive_path = "%s.%s-%s-%d" % [path, tag, stamp, suffix]
		suffix += 1
	if not _copy_file(path, archive_path):
		return ""
	return archive_path
