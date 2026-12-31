extends RefCounted

const DEFAULT_PATH := "res://data/battle_rules.json"
const SUPPORTED_SCHEMA_VERSION := 1

const FLOAT_FIELDS := {
	"turn_interval": 0.01,
	"max_advance_delta": 0.01
}
const INT_FIELDS := {
	"max_rounds_per_advance": 1,
	"hero_damage_spread": 0,
	"enemy_damage_spread": 1,
	"enemy_count_base": 1,
	"enemy_count_floor_divisor": 1,
	"enemy_count_max": 1,
	"enemy_hp_base": 1,
	"enemy_hp_per_floor": 0,
	"enemy_hp_per_index": 0,
	"enemy_attack_base": 0,
	"enemy_attack_per_floor": 0,
	"enemy_defense_base": 0,
	"enemy_defense_per_floor": 1,
	"reward_base_gold": 0,
	"reward_gold_per_floor": 0,
	"reward_base_xp": 0,
	"reward_xp_per_floor": 0
}
const BOOL_FIELDS := ["rpg_abilities_enabled", "rpg_equipment_enabled", "rpg_consumables_enabled", "rpg_critical_enabled", "rpg_spells_enabled", "rpg_attack_rolls_enabled", "rpg_conditions_enabled", "rpg_saving_throws_enabled"]

var last_error := ""

func load_rules(path: String = DEFAULT_PATH) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл правил боя не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл правил боя: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла правил боя должен быть объектом")
	var root: Dictionary = data
	var version_value: Variant = root.get("schema_version", null)
	if not _is_integral_number(version_value):
		return _fail("отсутствует или некорректна schema_version")
	if int(version_value) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version: %d" % int(version_value))
	var result := {"schema_version": SUPPORTED_SCHEMA_VERSION}
	for field in FLOAT_FIELDS.keys():
		if not root.has(field) or not _is_number(root[field]):
			return _fail("поле %s отсутствует или не является числом" % field)
		var float_value := float(root[field])
		var minimum := float(FLOAT_FIELDS[field])
		if not is_finite(float_value) or float_value < minimum:
			return _fail("поле %s должно быть не меньше %s" % [field, minimum])
		result[field] = float_value
	for field in INT_FIELDS.keys():
		if not root.has(field) or not _is_integral_number(root[field]):
			return _fail("поле %s отсутствует или не является целым числом" % field)
		var int_value := int(root[field])
		var minimum := int(INT_FIELDS[field])
		if int_value < minimum:
			return _fail("поле %s должно быть не меньше %d" % [field, minimum])
		result[field] = int_value
	for field in BOOL_FIELDS:
		if not root.has(field) or typeof(root[field]) != TYPE_BOOL:
			return _fail("поле %s отсутствует или не является bool" % field)
		result[field] = bool(root[field])
	var raw_names: Variant = root.get("enemy_names", null)
	if typeof(raw_names) != TYPE_ARRAY:
		return _fail("поле enemy_names отсутствует или не является массивом")
	var names_array: Array = raw_names
	if names_array.is_empty():
		return _fail("список enemy_names пуст")
	var names: Array[String] = []
	for index in range(names_array.size()):
		var entry: Variant = names_array[index]
		if typeof(entry) != TYPE_STRING or String(entry).strip_edges().is_empty():
			return _fail("enemy_names[%d] должен быть непустой строкой" % index)
		names.append(String(entry).strip_edges())
	result["enemy_names"] = names
	return result

func _is_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		return is_finite(float(value))
	return false

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Battle rules error: %s" % message)
	return {}
