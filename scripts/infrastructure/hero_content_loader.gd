extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const DEFAULT_PATH := "res://data/heroes.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_PARTY_SIZE := 5
const REQUIRED_STRING_FIELDS := ["id", "name", "class", "rarity"]
const REQUIRED_NUMERIC_FIELDS := ["hp", "attack", "defense"]

var last_error := ""
var _life_model := CharacterLifeModel.new()

func load_starting_party(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл контента не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл контента: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла героев должен быть объектом")
	var root: Dictionary = data
	var version_value: Variant = root.get("schema_version", null)
	if not _is_integral_number(version_value):
		return _fail("отсутствует или некорректна schema_version")
	if int(version_value) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version: %d" % int(version_value))
	var raw_heroes: Variant = root.get("heroes", null)
	if typeof(raw_heroes) != TYPE_ARRAY:
		return _fail("поле heroes отсутствует или не является массивом")
	var raw_array: Array = raw_heroes
	if raw_array.is_empty():
		return _fail("список героев пуст")
	if raw_array.size() > MAX_PARTY_SIZE:
		return _fail("в стартовом отряде больше %d героев" % MAX_PARTY_SIZE)
	var result: Array[Dictionary] = []
	var seen_ids := {}
	for index in range(raw_array.size()):
		var hero_result := _normalize_hero(raw_array[index], index)
		if not bool(hero_result["ok"]):
			return _fail(String(hero_result["error"]))
		var hero: Dictionary = hero_result["hero"]
		var hero_id := String(hero["id"])
		if seen_ids.has(hero_id):
			return _fail("дублирующийся id героя: %s" % hero_id)
		seen_ids[hero_id] = true
		result.append(hero)
	return result

func _normalize_hero(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "герой #%d не является объектом" % (index + 1), "hero": {}}
	var source: Dictionary = raw
	for field in REQUIRED_STRING_FIELDS:
		if not source.has(field) or typeof(source[field]) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return {"ok": false, "error": "у героя #%d поле %s должно быть непустой строкой" % [index + 1, field], "hero": {}}
	for field in REQUIRED_NUMERIC_FIELDS:
		if not source.has(field) or not _is_integral_number(source[field]):
			return {"ok": false, "error": "у героя #%d поле %s должно быть целым числом" % [index + 1, field], "hero": {}}
	var hp := int(source["hp"])
	var attack := int(source["attack"])
	var defense := int(source["defense"])
	if hp < 1:
		return {"ok": false, "error": "у героя #%d hp должен быть не меньше 1" % (index + 1), "hero": {}}
	if attack < 0 or defense < 0:
		return {"ok": false, "error": "у героя #%d отрицательные характеристики" % (index + 1), "hero": {}}
	var hero_id := String(source["id"]).strip_edges()
	var life_result := _life_model.validate(source.get("life", null), hero_id)
	if not bool(life_result["ok"]):
		return {"ok": false, "error": "у героя #%d некорректные данные личности: %s" % [index + 1, String(life_result["error"])], "hero": {}}
	return {
		"ok": true,
		"error": "",
		"hero": {
			"id": hero_id,
			"name": String(source["name"]).strip_edges(),
			"class": String(source["class"]).strip_edges(),
			"rarity": String(source["rarity"]).strip_edges(),
			"level": 1,
			"hp": hp,
			"max_hp": hp,
			"attack": attack,
			"defense": defense,
			"alive": true,
			"xp": 0,
			"life": life_result["life"]
		}
	}

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Array[Dictionary]:
	last_error = message
	push_warning("Hero content error: %s" % message)
	return []
