extends RefCounted

## Загрузчик конфигурации генератора стартового героя (`data/hero_generator.json`).
## Читает schema_version 1: пулы классов/народов/предысторий, шаблоны классов
## (базовые характеристики, пулы снаряжения/заклинаний/способностей, приоритет
## характеристик), стандартный массив характеристик, слоговый генератор имён,
## запрещённые имена, шаблоны внешности/биографии/целей. Не зависит от UI и
## игровых правил; при ошибке возвращает пустой словарь и заполняет `last_error`.

const DEFAULT_PATH := "res://data/hero_generator.json"
const SUPPORTED_SCHEMA_VERSION := 1
const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const RARITIES := ["N", "R"]
const GOAL_TRIGGERS := ["battle_victory", "battle_defeat", "commander_praise", "commander_unfair", "rest", "shared_training", "training", "study", "social", "explore"]
const MAX_TEXT_LENGTH := 400
const MAX_LIST_SIZE := 256
const ROOT_FIELDS := [
	"schema_version",
	"rarity_weights",
	"rarity_bonuses",
	"class_ids",
	"race_ids",
	"background_ids",
	"standard_array",
	"primary_ability_count",
	"personality_score_min",
	"personality_score_max",
	"appearance",
	"potion_item_id",
	"potion_quantity",
	"name_onsets",
	"name_vowels",
	"name_codas",
	"max_name_attempts",
	"forbidden_names",
	"personality",
	"goal_templates",
	"class_templates"
]
const RARITY_WEIGHT_FIELDS := ["rarity", "weight"]
const RARITY_BONUS_FIELDS := ["hp", "attack", "defense"]
const APPEARANCE_FIELDS := ["min_height_cm", "max_height_cm", "hair_colors", "eye_colors", "builds", "features"]
const PERSONALITY_FIELDS := ["bios", "strengths", "weaknesses", "preferences"]
const GOAL_TEMPLATE_FIELDS := ["id_suffix", "title", "description", "trigger", "progress_per_trigger"]
const CLASS_TEMPLATE_FIELDS := [
	"base_hp",
	"base_attack",
	"base_defense",
	"ability_priority",
	"weapon_pool",
	"armor_pool",
	"trinket_pool",
	"spell_pool",
	"guaranteed_spells",
	"spell_pick",
	"ability_pool",
	"ability_pick"
]

var last_error := ""

func load_config(path: String = DEFAULT_PATH) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл конфигурации генератора не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл конфигурации генератора: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла генератора должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле файла генератора: %s" % String(key))
	if not root.has("schema_version") or not _is_integral(root["schema_version"]):
		return _fail("отсутствует или некорректна schema_version генератора")
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version генератора: %d" % int(root["schema_version"]))
	for field in ROOT_FIELDS:
		if field == "schema_version":
			continue
		if not root.has(field):
			return _fail("в конфигурации генератора отсутствует поле %s" % field)
	var result := {"schema_version": SUPPORTED_SCHEMA_VERSION}

	var rarity_result := _normalize_rarity_weights(root["rarity_weights"])
	if not bool(rarity_result["ok"]):
		return _fail(String(rarity_result["error"]))
	result["rarity_weights"] = rarity_result["entries"]

	var bonuses_result := _normalize_rarity_bonuses(root["rarity_bonuses"])
	if not bool(bonuses_result["ok"]):
		return _fail(String(bonuses_result["error"]))
	result["rarity_bonuses"] = bonuses_result["bonuses"]

	for list_field in ["class_ids", "race_ids", "background_ids"]:
		var ids_result := _normalize_slug_list(root[list_field], list_field)
		if not bool(ids_result["ok"]):
			return _fail(String(ids_result["error"]))
		result[list_field] = ids_result["values"]

	var array_result := _normalize_standard_array(root["standard_array"])
	if not bool(array_result["ok"]):
		return _fail(String(array_result["error"]))
	result["standard_array"] = array_result["values"]

	var primary_result := _normalize_int_range(root["primary_ability_count"], 1, 6, "primary_ability_count")
	if not bool(primary_result["ok"]):
		return _fail(String(primary_result["error"]))
	result["primary_ability_count"] = int(primary_result["value"])

	var min_result := _normalize_int_range(root["personality_score_min"], 0, 100, "personality_score_min")
	if not bool(min_result["ok"]):
		return _fail(String(min_result["error"]))
	result["personality_score_min"] = int(min_result["value"])
	var max_result := _normalize_int_range(root["personality_score_max"], 0, 100, "personality_score_max")
	if not bool(max_result["ok"]):
		return _fail(String(max_result["error"]))
	result["personality_score_max"] = int(max_result["value"])
	if int(result["personality_score_min"]) > int(result["personality_score_max"]):
		return _fail("personality_score_min не может быть больше personality_score_max")

	var appearance_result := _normalize_appearance(root["appearance"])
	if not bool(appearance_result["ok"]):
		return _fail(String(appearance_result["error"]))
	result["appearance"] = appearance_result["appearance"]

	if typeof(root["potion_item_id"]) != TYPE_STRING or _slug(String(root["potion_item_id"])).is_empty():
		return _fail("potion_item_id должен быть непустым slug [a-z0-9_]")
	result["potion_item_id"] = _slug(String(root["potion_item_id"]))
	var potion_result := _normalize_int_range(root["potion_quantity"], 1, 99, "potion_quantity")
	if not bool(potion_result["ok"]):
		return _fail(String(potion_result["error"]))
	result["potion_quantity"] = int(potion_result["value"])

	var onsets_result := _normalize_text_list(root["name_onsets"], "name_onsets", false, false)
	if not bool(onsets_result["ok"]):
		return _fail(String(onsets_result["error"]))
	result["name_onsets"] = onsets_result["values"]
	var vowels_result := _normalize_text_list(root["name_vowels"], "name_vowels", false, false)
	if not bool(vowels_result["ok"]):
		return _fail(String(vowels_result["error"]))
	result["name_vowels"] = vowels_result["values"]
	var codas_result := _normalize_text_list(root["name_codas"], "name_codas", false, true)
	if not bool(codas_result["ok"]):
		return _fail(String(codas_result["error"]))
	result["name_codas"] = codas_result["values"]
	var attempts_result := _normalize_int_range(root["max_name_attempts"], 1, 100, "max_name_attempts")
	if not bool(attempts_result["ok"]):
		return _fail(String(attempts_result["error"]))
	result["max_name_attempts"] = int(attempts_result["value"])
	var forbidden_result := _normalize_text_list(root["forbidden_names"], "forbidden_names", true, false)
	if not bool(forbidden_result["ok"]):
		return _fail(String(forbidden_result["error"]))
	result["forbidden_names"] = forbidden_result["values"]

	var personality_result := _normalize_personality(root["personality"])
	if not bool(personality_result["ok"]):
		return _fail(String(personality_result["error"]))
	result["personality"] = personality_result["personality"]

	var goals_result := _normalize_goal_templates(root["goal_templates"])
	if not bool(goals_result["ok"]):
		return _fail(String(goals_result["error"]))
	result["goal_templates"] = goals_result["templates"]

	var class_ids: Array = result["class_ids"]
	var templates_result := _normalize_class_templates(root["class_templates"], class_ids)
	if not bool(templates_result["ok"]):
		return _fail(String(templates_result["error"]))
	result["class_templates"] = templates_result["templates"]
	return result

func _normalize_rarity_weights(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return {"ok": false, "error": "rarity_weights должен быть непустым массивом", "entries": []}
	if (raw as Array).size() > 8:
		return {"ok": false, "error": "rarity_weights: слишком много записей", "entries": []}
	var entries: Array = []
	var seen := {}
	for index in range((raw as Array).size()):
		var item: Variant = (raw as Array)[index]
		if typeof(item) != TYPE_DICTIONARY:
			return {"ok": false, "error": "rarity_weights[%d] должен быть объектом" % index, "entries": []}
		var entry: Dictionary = item
		for key in entry.keys():
			if not RARITY_WEIGHT_FIELDS.has(String(key)):
				return {"ok": false, "error": "rarity_weights[%d]: неизвестное поле %s" % [index, String(key)], "entries": []}
		for field in RARITY_WEIGHT_FIELDS:
			if not entry.has(field):
				return {"ok": false, "error": "rarity_weights[%d]: отсутствует поле %s" % [index, field], "entries": []}
		if typeof(entry["rarity"]) != TYPE_STRING or not RARITIES.has(String(entry["rarity"]).strip_edges()):
			return {"ok": false, "error": "rarity_weights[%d].rarity должен быть N или R" % index, "entries": []}
		var rarity := String(entry["rarity"]).strip_edges()
		if seen.has(rarity):
			return {"ok": false, "error": "rarity_weights: дублирующаяся редкость %s" % rarity, "entries": []}
		seen[rarity] = true
		if not _is_integral(entry["weight"]) or int(entry["weight"]) < 1 or int(entry["weight"]) > 100000:
			return {"ok": false, "error": "rarity_weights[%d].weight должен быть целым 1..100000" % index, "entries": []}
		entries.append({"rarity": rarity, "weight": int(entry["weight"])})
	if entries.is_empty():
		return {"ok": false, "error": "rarity_weights пуст", "entries": []}
	return {"ok": true, "error": "", "entries": entries}

func _normalize_rarity_bonuses(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "rarity_bonuses должен быть объектом", "bonuses": {}}
	var source: Dictionary = raw
	var bonuses := {}
	for key in source.keys():
		var rarity := String(key).strip_edges()
		if not RARITIES.has(rarity):
			return {"ok": false, "error": "rarity_bonuses: неизвестная редкость %s" % rarity, "bonuses": {}}
		var value: Variant = source[key]
		if typeof(value) != TYPE_DICTIONARY:
			return {"ok": false, "error": "rarity_bonuses.%s должен быть объектом" % rarity, "bonuses": {}}
		var entry: Dictionary = value
		for field in entry.keys():
			if not RARITY_BONUS_FIELDS.has(String(field)):
				return {"ok": false, "error": "rarity_bonuses.%s: неизвестное поле %s" % [rarity, String(field)], "bonuses": {}}
		var normalized := {"hp": 0, "attack": 0, "defense": 0}
		for field in RARITY_BONUS_FIELDS:
			if not entry.has(field):
				return {"ok": false, "error": "rarity_bonuses.%s: отсутствует поле %s" % [rarity, field], "bonuses": {}}
			if not _is_integral(entry[field]) or int(entry[field]) < 0 or int(entry[field]) > 100000:
				return {"ok": false, "error": "rarity_bonuses.%s.%s должен быть неотрицательным целым" % [rarity, field], "bonuses": {}}
			normalized[field] = int(entry[field])
		bonuses[rarity] = normalized
	for rarity in RARITIES:
		if not bonuses.has(rarity):
			return {"ok": false, "error": "rarity_bonuses: отсутствует редкость %s" % rarity, "bonuses": {}}
	return {"ok": true, "error": "", "bonuses": bonuses}

func _normalize_slug_list(raw: Variant, label: String) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return {"ok": false, "error": "%s должен быть непустым массивом" % label, "values": []}
	var source: Array = raw
	if source.size() > MAX_LIST_SIZE:
		return {"ok": false, "error": "%s: слишком много элементов" % label, "values": []}
	var values: Array = []
	var seen := {}
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_STRING:
			return {"ok": false, "error": "%s[%d] должен быть строкой" % [label, index], "values": []}
		var slug := _slug(String(source[index]))
		if slug.is_empty():
			return {"ok": false, "error": "%s[%d] должен быть непустым slug [a-z0-9_]" % [label, index], "values": []}
		if seen.has(slug):
			return {"ok": false, "error": "%s[%d]: дублирующееся значение %s" % [label, index, slug], "values": []}
		seen[slug] = true
		values.append(slug)
	return {"ok": true, "error": "", "values": values}

func _normalize_standard_array(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "standard_array должен быть массивом", "values": []}
	var source: Array = raw
	if source.size() != ABILITY_IDS.size():
		return {"ok": false, "error": "standard_array должен содержать ровно %d значений" % ABILITY_IDS.size(), "values": []}
	var values: Array = []
	for index in range(source.size()):
		if not _is_integral(source[index]):
			return {"ok": false, "error": "standard_array[%d] должен быть целым" % index, "values": []}
		var value := int(source[index])
		if value < 3 or value > 15:
			return {"ok": false, "error": "standard_array[%d] должен быть в диапазоне 3..15" % index, "values": []}
		values.append(value)
	return {"ok": true, "error": "", "values": values}

func _normalize_appearance(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "appearance должен быть объектом", "appearance": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not APPEARANCE_FIELDS.has(String(key)):
			return {"ok": false, "error": "appearance: неизвестное поле %s" % String(key), "appearance": {}}
	for field in APPEARANCE_FIELDS:
		if not source.has(field):
			return {"ok": false, "error": "appearance: отсутствует поле %s" % field, "appearance": {}}
	var min_result := _normalize_int_range(source["min_height_cm"], 50, 250, "appearance.min_height_cm")
	if not bool(min_result["ok"]):
		return {"ok": false, "error": String(min_result["error"]), "appearance": {}}
	var max_result := _normalize_int_range(source["max_height_cm"], 50, 250, "appearance.max_height_cm")
	if not bool(max_result["ok"]):
		return {"ok": false, "error": String(max_result["error"]), "appearance": {}}
	if int(min_result["value"]) > int(max_result["value"]):
		return {"ok": false, "error": "appearance.min_height_cm не может быть больше max_height_cm", "appearance": {}}
	var appearance := {
		"min_height_cm": int(min_result["value"]),
		"max_height_cm": int(max_result["value"])
	}
	for list_field in ["hair_colors", "eye_colors", "builds", "features"]:
		var list_result := _normalize_text_list(source[list_field], "appearance.%s" % list_field, false, false)
		if not bool(list_result["ok"]):
			return {"ok": false, "error": String(list_result["error"]), "appearance": {}}
		appearance[list_field] = list_result["values"]
	return {"ok": true, "error": "", "appearance": appearance}

func _normalize_personality(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "personality должен быть объектом", "personality": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not PERSONALITY_FIELDS.has(String(key)):
			return {"ok": false, "error": "personality: неизвестное поле %s" % String(key), "personality": {}}
	var personality := {}
	for field in PERSONALITY_FIELDS:
		if not source.has(field):
			return {"ok": false, "error": "personality: отсутствует поле %s" % field, "personality": {}}
		var list_result := _normalize_text_list(source[field], "personality.%s" % field, false, false)
		if not bool(list_result["ok"]):
			return {"ok": false, "error": String(list_result["error"]), "personality": {}}
		personality[field] = list_result["values"]
	return {"ok": true, "error": "", "personality": personality}

func _normalize_goal_templates(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return {"ok": false, "error": "goal_templates должен быть непустым массивом", "templates": []}
	if (raw as Array).size() > 32:
		return {"ok": false, "error": "goal_templates: слишком много шаблонов", "templates": []}
	var templates: Array = []
	var seen := {}
	for index in range((raw as Array).size()):
		var item: Variant = (raw as Array)[index]
		if typeof(item) != TYPE_DICTIONARY:
			return {"ok": false, "error": "goal_templates[%d] должен быть объектом" % index, "templates": []}
		var entry: Dictionary = item
		for key in entry.keys():
			if not GOAL_TEMPLATE_FIELDS.has(String(key)):
				return {"ok": false, "error": "goal_templates[%d]: неизвестное поле %s" % [index, String(key)], "templates": []}
		for field in GOAL_TEMPLATE_FIELDS:
			if not entry.has(field):
				return {"ok": false, "error": "goal_templates[%d]: отсутствует поле %s" % [index, field], "templates": []}
		var suffix := _slug(String(entry["id_suffix"])) if typeof(entry["id_suffix"]) == TYPE_STRING else ""
		if suffix.is_empty():
			return {"ok": false, "error": "goal_templates[%d].id_suffix должен быть непустым slug" % index, "templates": []}
		if seen.has(suffix):
			return {"ok": false, "error": "goal_templates[%d]: дублирующийся id_suffix %s" % [index, suffix], "templates": []}
		seen[suffix] = true
		for text_field in ["title", "description"]:
			if typeof(entry[text_field]) != TYPE_STRING or String(entry[text_field]).strip_edges().is_empty():
				return {"ok": false, "error": "goal_templates[%d].%s должен быть непустой строкой" % [index, text_field], "templates": []}
			if String(entry[text_field]).strip_edges().length() > MAX_TEXT_LENGTH:
				return {"ok": false, "error": "goal_templates[%d].%s слишком длинный" % [index, text_field], "templates": []}
		if typeof(entry["trigger"]) != TYPE_STRING or not GOAL_TRIGGERS.has(String(entry["trigger"]).strip_edges()):
			return {"ok": false, "error": "goal_templates[%d].trigger недопустим" % index, "templates": []}
		if not _is_integral(entry["progress_per_trigger"]) or int(entry["progress_per_trigger"]) < 1 or int(entry["progress_per_trigger"]) > 100:
			return {"ok": false, "error": "goal_templates[%d].progress_per_trigger должен быть 1..100" % index, "templates": []}
		templates.append({
			"id_suffix": suffix,
			"title": String(entry["title"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"trigger": String(entry["trigger"]).strip_edges(),
			"progress_per_trigger": int(entry["progress_per_trigger"])
		})
	return {"ok": true, "error": "", "templates": templates}

func _normalize_class_templates(raw: Variant, class_ids: Array) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "class_templates должен быть объектом", "templates": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not class_ids.has(String(key)):
			return {"ok": false, "error": "class_templates: класс %s не указан в class_ids" % String(key), "templates": {}}
	var templates := {}
	for class_id_value in class_ids:
		var class_id := String(class_id_value)
		if not source.has(class_id):
			return {"ok": false, "error": "class_templates: отсутствует шаблон класса %s" % class_id, "templates": {}}
		var value: Variant = source[class_id]
		if typeof(value) != TYPE_DICTIONARY:
			return {"ok": false, "error": "class_templates.%s должен быть объектом" % class_id, "templates": {}}
		var entry: Dictionary = value
		for field in entry.keys():
			if not CLASS_TEMPLATE_FIELDS.has(String(field)):
				return {"ok": false, "error": "class_templates.%s: неизвестное поле %s" % [class_id, String(field)], "templates": {}}
		for field in CLASS_TEMPLATE_FIELDS:
			if not entry.has(field):
				return {"ok": false, "error": "class_templates.%s: отсутствует поле %s" % [class_id, field], "templates": {}}
		var template := {}
		for stat_field in ["base_hp", "base_attack", "base_defense"]:
			var minimum: int = 1 if String(stat_field) == "base_hp" else 0
			var stat_result := _normalize_int_range(entry[stat_field], minimum, 100000, "class_templates.%s.%s" % [class_id, stat_field])
			if not bool(stat_result["ok"]):
				return {"ok": false, "error": String(stat_result["error"]), "templates": {}}
			template[stat_field] = int(stat_result["value"])
		var priority: Variant = entry["ability_priority"]
		if typeof(priority) != TYPE_ARRAY or (priority as Array).size() != ABILITY_IDS.size():
			return {"ok": false, "error": "class_templates.%s.ability_priority должен содержать все 6 характеристик" % class_id, "templates": {}}
		var priority_values: Array = []
		for ability in (priority as Array):
			if typeof(ability) != TYPE_STRING or not ABILITY_IDS.has(String(ability).strip_edges()):
				return {"ok": false, "error": "class_templates.%s.ability_priority: недопустимая характеристика" % class_id, "templates": {}}
			if priority_values.has(String(ability).strip_edges()):
				return {"ok": false, "error": "class_templates.%s.ability_priority: дубликат %s" % [class_id, String(ability)], "templates": {}}
			priority_values.append(String(ability).strip_edges())
		template["ability_priority"] = priority_values
		for pool_field in ["weapon_pool", "armor_pool", "trinket_pool", "spell_pool", "guaranteed_spells", "ability_pool"]:
			var allow_empty: bool = String(pool_field) != "trinket_pool"
			var pool_result := _normalize_slug_list_optional(entry[pool_field], "class_templates.%s.%s" % [class_id, pool_field], allow_empty)
			if not bool(pool_result["ok"]):
				return {"ok": false, "error": String(pool_result["error"]), "templates": {}}
			template[pool_field] = pool_result["values"]
		var pick_result := _normalize_int_range(entry["spell_pick"], 0, 12, "class_templates.%s.spell_pick" % class_id)
		if not bool(pick_result["ok"]):
			return {"ok": false, "error": String(pick_result["error"]), "templates": {}}
		template["spell_pick"] = int(pick_result["value"])
		var ability_pick_result := _normalize_int_range(entry["ability_pick"], 0, 8, "class_templates.%s.ability_pick" % class_id)
		if not bool(ability_pick_result["ok"]):
			return {"ok": false, "error": String(ability_pick_result["error"]), "templates": {}}
		template["ability_pick"] = int(ability_pick_result["value"])
		var guaranteed: Array = template["guaranteed_spells"]
		var spell_options := {}
		for spell_id in guaranteed:
			spell_options[String(spell_id)] = true
		for spell_id in (template["spell_pool"] as Array):
			spell_options[String(spell_id)] = true
		if guaranteed.size() > int(template["spell_pick"]):
			return {"ok": false, "error": "class_templates.%s: guaranteed_spells больше spell_pick" % class_id, "templates": {}}
		if int(template["spell_pick"]) > spell_options.size():
			return {"ok": false, "error": "class_templates.%s: spell_pick больше числа доступных заклинаний" % class_id, "templates": {}}
		if int(template["ability_pick"]) > (template["ability_pool"] as Array).size():
			return {"ok": false, "error": "class_templates.%s: ability_pick больше ability_pool" % class_id, "templates": {}}
		templates[class_id] = template
	return {"ok": true, "error": "", "templates": templates}

func _normalize_slug_list_optional(raw: Variant, label: String, allow_empty: bool) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "values": []}
	var source: Array = raw
	if source.is_empty() and not allow_empty:
		return {"ok": false, "error": "%s не может быть пустым" % label, "values": []}
	if source.size() > 64:
		return {"ok": false, "error": "%s: слишком много элементов" % label, "values": []}
	var values: Array = []
	var seen := {}
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_STRING:
			return {"ok": false, "error": "%s[%d] должен быть строкой" % [label, index], "values": []}
		var slug := _slug(String(source[index]))
		if slug.is_empty():
			return {"ok": false, "error": "%s[%d] должен быть непустым slug [a-z0-9_]" % [label, index], "values": []}
		if seen.has(slug):
			return {"ok": false, "error": "%s[%d]: дублирующееся значение %s" % [label, index, slug], "values": []}
		seen[slug] = true
		values.append(slug)
	return {"ok": true, "error": "", "values": values}

func _normalize_text_list(raw: Variant, label: String, allow_empty: bool, allow_empty_items: bool = true) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "values": []}
	var source: Array = raw
	if source.is_empty() and not allow_empty:
		return {"ok": false, "error": "%s не может быть пустым" % label, "values": []}
	if source.size() > MAX_LIST_SIZE:
		return {"ok": false, "error": "%s: слишком много элементов" % label, "values": []}
	var values: Array = []
	var seen := {}
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_STRING:
			return {"ok": false, "error": "%s[%d] должен быть строкой" % [label, index], "values": []}
		var text := String(source[index]).strip_edges()
		if text.is_empty() and not allow_empty_items:
			return {"ok": false, "error": "%s[%d] не может быть пустой строкой" % [label, index], "values": []}
		if text.length() > MAX_TEXT_LENGTH:
			return {"ok": false, "error": "%s[%d] слишком длинная строка" % [label, index], "values": []}
		if seen.has(text):
			return {"ok": false, "error": "%s[%d]: дублирующееся значение" % [label, index], "values": []}
		seen[text] = true
		values.append(text)
	return {"ok": true, "error": "", "values": values}

func _normalize_int_range(raw: Variant, minimum: int, maximum: int, label: String) -> Dictionary:
	if not _is_integral(raw):
		return {"ok": false, "error": "%s должен быть целым числом" % label, "value": 0}
	var value := int(raw)
	if value < minimum or value > maximum:
		return {"ok": false, "error": "%s должен быть в диапазоне %d..%d" % [label, minimum, maximum], "value": 0}
	return {"ok": true, "error": "", "value": value}

func _slug(text: String) -> String:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return ""
	for i in range(trimmed.length()):
		var code := trimmed.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 122
		if not (is_digit or is_lower or code == 95):
			return ""
	return trimmed

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Hero generator config error: %s" % message)
	return {}
