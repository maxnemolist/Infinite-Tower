extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")

const DEFAULT_PATH := "res://data/heroes.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_PARTY_SIZE := 5
const MAX_TEMPLATE_COUNT := 40
const REQUIRED_STRING_FIELDS := ["id", "name", "class", "rarity"]
const REQUIRED_NUMERIC_FIELDS := ["hp", "attack", "defense"]

var last_error := ""
var _life_model := CharacterLifeModel.new()
var _rpg_loader = RpgCatalogLoader.new()
var _rpg_model := RpgProfileModel.new()
var _rpg_catalogs: Dictionary = {}
var _rpg_catalogs_error := ""

func load_starting_party(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	return _load_heroes(path, MAX_PARTY_SIZE, "стартовом отряде")

# Шаблоны героев для призыва (Gacha): тот же формат и валидация, что и у
# стартового отряда, но без ограничения в 5 героев.
func load_hero_templates(path: String) -> Array[Dictionary]:
	return _load_heroes(path, MAX_TEMPLATE_COUNT, "каталоге шаблонов")

func _load_heroes(path: String, max_count: int, list_label: String) -> Array[Dictionary]:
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
	if raw_array.size() > max_count:
		return _fail("в %s больше %d героев" % [list_label, max_count])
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
	var rpg_result := _normalize_rpg(source, hero_id, index)
	if not bool(rpg_result["ok"]):
		return {"ok": false, "error": String(rpg_result["error"]), "hero": {}}
	var hero := {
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
	if not (rpg_result["rpg"] as Dictionary).is_empty():
		hero["rpg"] = rpg_result["rpg"]
	return {"ok": true, "error": "", "hero": hero}

func _normalize_rpg(source: Dictionary, hero_id: String, index: int) -> Dictionary:
	if not source.has("rpg") or source["rpg"] == null:
		return {"ok": true, "rpg": {}}
	var catalogs := _get_rpg_catalogs()
	if catalogs.is_empty():
		return {"ok": false, "error": "у героя #%d не удалось загрузить RPG-каталоги: %s" % [index + 1, _rpg_catalogs_error], "rpg": {}}
	var result: Dictionary = _rpg_model.validate(source["rpg"], catalogs, 1, "герой #%d (%s) rpg" % [index + 1, hero_id])
	if not bool(result["ok"]):
		return {"ok": false, "error": String(result["error"]), "rpg": {}}
	return {"ok": true, "rpg": result["profile"]}

func _get_rpg_catalogs() -> Dictionary:
	# Cache only successful catalog loads; a failed load is retried on the next call.
	if not _rpg_catalogs.is_empty():
		return _rpg_catalogs
	var loaded: Dictionary = _rpg_loader.load_all()
	if loaded.is_empty():
		_rpg_catalogs_error = _rpg_loader.last_error
		return {}
	_rpg_catalogs = loaded
	_rpg_catalogs_error = ""
	return _rpg_catalogs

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
