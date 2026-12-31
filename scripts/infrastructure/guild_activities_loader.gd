extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const DEFAULT_PATH := "res://data/guild_activities.json"
const SUPPORTED_SCHEMA_VERSION := 1
const ALLOWED_TYPES := CharacterLifeModel.ACTIVITY_TYPES
const MAX_ACTIVITIES := 8
const REQUIRED_STRING_FIELDS := ["id", "type", "label", "description"]
const ACTIVITY_KEYS := ["id", "type", "label", "description"]

var last_error := ""

func load_activities(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл активностей гильдии не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл активностей гильдии: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла активностей гильдии должен быть объектом")
	var root: Dictionary = data
	var version_value: Variant = root.get("schema_version", null)
	if not _is_integral_number(version_value):
		return _fail("отсутствует или некорректна schema_version")
	if int(version_value) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version: %d" % int(version_value))
	var raw_activities: Variant = root.get("activities", null)
	if typeof(raw_activities) != TYPE_ARRAY:
		return _fail("поле activities отсутствует или не является массивом")
	var raw_array: Array = raw_activities
	if raw_array.is_empty():
		return _fail("список activities пуст")
	if raw_array.size() > MAX_ACTIVITIES:
		return _fail("в списке activities больше %d записей" % MAX_ACTIVITIES)
	var result: Array[Dictionary] = []
	var seen_ids := {}
	for index in range(raw_array.size()):
		var entry: Variant = raw_array[index]
		if typeof(entry) != TYPE_DICTIONARY:
			return _fail("activity[%d] должен быть объектом" % index)
		var item: Dictionary = entry
		for key in item.keys():
			if not ACTIVITY_KEYS.has(key):
				return _fail("неизвестное поле activity[%d]: %s" % [index, String(key)])
		for field in REQUIRED_STRING_FIELDS:
			if not item.has(field) or typeof(item[field]) != TYPE_STRING or String(item[field]).strip_edges().is_empty():
				return _fail("activity[%d].%s должен быть непустой строкой" % [index, field])
		var activity_id := String(item["id"]).strip_edges()
		if seen_ids.has(activity_id):
			return _fail("дублирующийся id активности: %s" % activity_id)
		seen_ids[activity_id] = true
		var activity_type := String(item["type"]).strip_edges()
		if not ALLOWED_TYPES.has(activity_type):
			return _fail("activity[%d].type недопустим: %s" % [index, activity_type])
		result.append({
			"id": activity_id,
			"type": activity_type,
			"label": String(item["label"]).strip_edges(),
			"description": String(item["description"]).strip_edges()
		})
	return result

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Array[Dictionary]:
	last_error = message
	push_warning("Guild activities error: %s" % message)
	return []
