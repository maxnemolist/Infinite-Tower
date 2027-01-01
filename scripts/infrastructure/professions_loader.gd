extends RefCounted

## Загрузчик контента профессий обывателей и ремесленников (этап 38).
## Читает `data/professions.json` (schema_version 1): лимит жителей, правила
## мастерства/обучения/дубликатов, параметры предрасположенности (таланта) и
## список профессий (редкость N/R, точка хаба, дневная выработка, вклад в
## обучение, реплики и заготовки биографий). Не зависит от UI и игровых правил,
## не мутирует входные данные; при ошибке возвращает пустой словарь и
## заполняет `last_error`. Ссылки на точки хаба проверяются тестами по
## `data/hub_locations.json` (загрузчик не знает контент хаба).

const DEFAULT_PATH := "res://data/professions.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_PROFESSIONS := 12
# Жёсткий предел жителей согласован со схемой сохранения (SaveManager.MAX_RESIDENTS):
# контент не может поднять лимит выше, иначе автосохранение стало бы невозможным.
const MAX_RESIDENTS_LIMIT := 30
const MAX_TEXT_LENGTH := 240
const MAX_QUOTES := 8
const MAX_BIOS := 4
const MAX_ID_LENGTH := 64
const RARITIES := ["N", "R"]
const OUTPUT_TYPES := ["heal_hp", "gold", "morale"]
const ROOT_FIELDS := ["schema_version", "max_residents", "progression", "talent", "professions"]
const PROGRESSION_FIELDS := [
	"mastery_max",
	"mastery_day_gain",
	"mastery_duplicate_gain",
	"master_threshold",
	"promote_cost_gold",
	"combat_train_cost_gold",
	"training_discount_cap_percent",
	"duplicate_gold",
	"rarity_output_bonus"
]
const TALENT_FIELDS := ["class_chance_percent", "class_ids"]
const PROFESSION_FIELDS := [
	"id",
	"name",
	"description",
	"rarity",
	"hub_location",
	"icon",
	"output",
	"training_discount_percent",
	"quotes",
	"bios"
]
const OUTPUT_FIELDS := ["type", "apprentice", "master", "label"]

var last_error := ""

## Возвращает `{max_residents, progression, talent, professions, index}`.
## `index` — `{profession_id: profession}` для быстрых ссылок вызывающего кода.
func load_professions(path: String = DEFAULT_PATH) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл профессий не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл профессий: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла профессий должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле файла профессий: %s" % String(key))
	for field in ROOT_FIELDS:
		if not root.has(field):
			return _fail("в файле профессий отсутствует поле %s" % field)
	if not _is_integral(root["schema_version"]) or int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version профессий: %s" % str(root["schema_version"]))
	if not _is_integral(root["max_residents"]) or int(root["max_residents"]) < 1 or int(root["max_residents"]) > MAX_RESIDENTS_LIMIT:
		return _fail("max_residents должен быть целым в диапазоне 1..%d" % MAX_RESIDENTS_LIMIT)
	var progression_result := _normalize_progression(root["progression"])
	if not bool(progression_result["ok"]):
		return _fail(String(progression_result["error"]))
	var talent_result := _normalize_talent(root["talent"])
	if not bool(talent_result["ok"]):
		return _fail(String(talent_result["error"]))
	var raw_professions: Variant = root["professions"]
	if typeof(raw_professions) != TYPE_ARRAY:
		return _fail("поле professions должно быть массивом")
	var raw_array: Array = raw_professions
	if raw_array.is_empty():
		return _fail("список профессий пуст")
	if raw_array.size() > MAX_PROFESSIONS:
		return _fail("профессий больше %d" % MAX_PROFESSIONS)
	var professions: Array[Dictionary] = []
	var index := {}
	var location_owners := {}
	for position in range(raw_array.size()):
		var normalized := _normalize_profession(raw_array[position], position)
		if not bool(normalized["ok"]):
			return _fail(String(normalized["error"]))
		var profession: Dictionary = normalized["profession"]
		var profession_id := String(profession["id"])
		if index.has(profession_id):
			return _fail("дублирующийся id профессии: %s" % profession_id)
		# Одна рабочая точка хаба — одна профессия (иначе слоты и выработка
		# точки были бы неоднозначны в представлении хаба).
		var hub_location := String(profession["hub_location"])
		if location_owners.has(hub_location):
			return _fail("профессия %s: точка хаба %s уже занята профессией %s" % [profession_id, hub_location, String(location_owners[hub_location])])
		location_owners[hub_location] = profession_id
		index[profession_id] = profession
		professions.append(profession)
	return {
		"max_residents": int(root["max_residents"]),
		"progression": progression_result["progression"],
		"talent": talent_result["talent"],
		"professions": professions,
		"index": index
	}

func _normalize_progression(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _section_fail("progression должен быть объектом")
	var source: Dictionary = raw
	for key in source.keys():
		if not PROGRESSION_FIELDS.has(String(key)):
			return _section_fail("progression: неизвестное поле %s" % String(key))
	for field in PROGRESSION_FIELDS:
		if not source.has(field):
			return _section_fail("progression: отсутствует поле %s" % field)
	for field in ["mastery_max", "mastery_day_gain", "master_threshold", "promote_cost_gold", "combat_train_cost_gold", "training_discount_cap_percent"]:
		if not _is_integral(source[field]):
			return _section_fail("progression.%s должен быть целым" % field)
	var mastery_max := int(source["mastery_max"])
	if mastery_max < 1 or mastery_max > 1000000:
		return _section_fail("progression.mastery_max должен быть в диапазоне 1..1000000")
	var mastery_day_gain := int(source["mastery_day_gain"])
	if mastery_day_gain < 0 or mastery_day_gain > mastery_max:
		return _section_fail("progression.mastery_day_gain должен быть в диапазоне 0..mastery_max")
	var master_threshold := int(source["master_threshold"])
	if master_threshold < 0 or master_threshold > mastery_max:
		return _section_fail("progression.master_threshold должен быть в диапазоне 0..mastery_max")
	var promote_cost := int(source["promote_cost_gold"])
	if promote_cost < 0 or promote_cost > 2147483647:
		return _section_fail("progression.promote_cost_gold должен быть в диапазоне 0..2147483647")
	var train_cost := int(source["combat_train_cost_gold"])
	if train_cost < 1 or train_cost > 2147483647:
		return _section_fail("progression.combat_train_cost_gold должен быть в диапазоне 1..2147483647")
	var discount_cap := int(source["training_discount_cap_percent"])
	if discount_cap < 0 or discount_cap > 100:
		return _section_fail("progression.training_discount_cap_percent должен быть в диапазоне 0..100")
	var duplicate_gain_result := _normalize_rarity_map(source["mastery_duplicate_gain"], "progression.mastery_duplicate_gain", 100000)
	if not bool(duplicate_gain_result["ok"]):
		return _section_fail(String(duplicate_gain_result["error"]))
	var duplicate_gold_result := _normalize_rarity_map(source["duplicate_gold"], "progression.duplicate_gold", 2147483647)
	if not bool(duplicate_gold_result["ok"]):
		return _section_fail(String(duplicate_gold_result["error"]))
	var rarity_bonus_result := _normalize_rarity_map(source["rarity_output_bonus"], "progression.rarity_output_bonus", 100000)
	if not bool(rarity_bonus_result["ok"]):
		return _section_fail(String(rarity_bonus_result["error"]))
	return {
		"ok": true,
		"error": "",
		"progression": {
			"mastery_max": mastery_max,
			"mastery_day_gain": mastery_day_gain,
			"mastery_duplicate_gain": duplicate_gain_result["map"],
			"master_threshold": master_threshold,
			"promote_cost_gold": promote_cost,
			"combat_train_cost_gold": train_cost,
			"training_discount_cap_percent": discount_cap,
			"duplicate_gold": duplicate_gold_result["map"],
			"rarity_output_bonus": rarity_bonus_result["map"]
		}
	}

func _normalize_rarity_map(raw: Variant, label: String, max_value: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "%s должен быть объектом" % label, "map": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not RARITIES.has(String(key).strip_edges()):
			return {"ok": false, "error": "%s: неизвестная редкость %s" % [label, String(key)], "map": {}}
	if source.size() != RARITIES.size():
		return {"ok": false, "error": "%s должен задавать редкости N и R" % label, "map": {}}
	var result := {}
	for rarity in RARITIES:
		if not source.has(rarity):
			return {"ok": false, "error": "%s: отсутствует редкость %s" % [label, rarity], "map": {}}
		if not _is_integral(source[rarity]):
			return {"ok": false, "error": "%s.%s должен быть целым" % [label, rarity], "map": {}}
		var value := int(source[rarity])
		if value < 0 or value > max_value:
			return {"ok": false, "error": "%s.%s должен быть в диапазоне 0..%d" % [label, rarity, max_value], "map": {}}
		result[rarity] = value
	return {"ok": true, "error": "", "map": result}

func _normalize_talent(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _section_fail("talent должен быть объектом")
	var source: Dictionary = raw
	for key in source.keys():
		if not TALENT_FIELDS.has(String(key)):
			return _section_fail("talent: неизвестное поле %s" % String(key))
	for field in TALENT_FIELDS:
		if not source.has(field):
			return _section_fail("talent: отсутствует поле %s" % field)
	if not _is_integral(source["class_chance_percent"]):
		return _section_fail("talent.class_chance_percent должен быть целым")
	var chance := int(source["class_chance_percent"])
	if chance < 0 or chance > 100:
		return _section_fail("talent.class_chance_percent должен быть в диапазоне 0..100")
	if typeof(source["class_ids"]) != TYPE_ARRAY or (source["class_ids"] as Array).is_empty():
		return _section_fail("talent.class_ids должен быть непустым массивом")
	var class_ids: Array[String] = []
	var seen := {}
	for raw_id in (source["class_ids"] as Array):
		if typeof(raw_id) != TYPE_STRING:
			return _section_fail("talent.class_ids: элемент должен быть строкой")
		var class_id := String(raw_id).strip_edges()
		if class_id.is_empty() or class_id.length() > MAX_ID_LENGTH or not _is_slug(class_id):
			return _section_fail("talent.class_ids: недопустимый id класса %s" % class_id)
		if seen.has(class_id):
			return _section_fail("talent.class_ids: дублирующийся класс %s" % class_id)
		seen[class_id] = true
		class_ids.append(class_id)
	return {"ok": true, "error": "", "talent": {"class_chance_percent": chance, "class_ids": class_ids}}

func _normalize_profession(raw: Variant, position: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _profession_fail("профессия #%d не является объектом" % (position + 1))
	var source: Dictionary = raw
	for key in source.keys():
		if not PROFESSION_FIELDS.has(String(key)):
			return _profession_fail("профессия #%d: неизвестное поле %s" % [position + 1, String(key)])
	for field in PROFESSION_FIELDS:
		if not source.has(field):
			return _profession_fail("профессия #%d: отсутствует поле %s" % [position + 1, field])
	if typeof(source["id"]) != TYPE_STRING:
		return _profession_fail("профессия #%d: id должен быть строкой" % (position + 1))
	var profession_id := String(source["id"]).strip_edges()
	if profession_id.is_empty() or profession_id.length() > MAX_ID_LENGTH or not _is_slug(profession_id):
		return _profession_fail("профессия #%d: id должен быть непустым slug [a-z0-9_]" % (position + 1))
	var name_result := _normalize_required_text(source["name"], "профессия %s: name" % profession_id)
	if not bool(name_result["ok"]):
		return _profession_fail(String(name_result["error"]))
	var description_result := _normalize_required_text(source["description"], "профессия %s: description" % profession_id)
	if not bool(description_result["ok"]):
		return _profession_fail(String(description_result["error"]))
	if typeof(source["rarity"]) != TYPE_STRING or not RARITIES.has(String(source["rarity"]).strip_edges()):
		return _profession_fail("профессия %s: rarity должна быть N или R" % profession_id)
	var rarity := String(source["rarity"]).strip_edges()
	var hub_location := ""
	if typeof(source["hub_location"]) != TYPE_STRING:
		return _profession_fail("профессия %s: hub_location должен быть строкой" % profession_id)
	hub_location = String(source["hub_location"]).strip_edges()
	if hub_location.is_empty() or hub_location.length() > MAX_ID_LENGTH or not _is_slug(hub_location):
		return _profession_fail("профессия %s: hub_location должен быть непустым slug [a-z0-9_]" % profession_id)
	var icon := ""
	if typeof(source["icon"]) != TYPE_STRING:
		return _profession_fail("профессия %s: icon должен быть строкой" % profession_id)
	icon = String(source["icon"]).strip_edges()
	if icon.is_empty() or icon.length() > MAX_ID_LENGTH or not _is_slug(icon):
		return _profession_fail("профессия %s: icon должен быть непустым slug [a-z0-9_]" % profession_id)
	var output_result := _normalize_output(source["output"], profession_id)
	if not bool(output_result["ok"]):
		return _profession_fail(String(output_result["error"]))
	var discount_result := _normalize_discount(source["training_discount_percent"], profession_id)
	if not bool(discount_result["ok"]):
		return _profession_fail(String(discount_result["error"]))
	var quotes_result := _normalize_text_list(source["quotes"], "профессия %s: quotes" % profession_id, MAX_QUOTES, false)
	if not bool(quotes_result["ok"]):
		return _profession_fail(String(quotes_result["error"]))
	var bios_result := _normalize_text_list(source["bios"], "профессия %s: bios" % profession_id, MAX_BIOS, false)
	if not bool(bios_result["ok"]):
		return _profession_fail(String(bios_result["error"]))
	return {
		"ok": true,
		"error": "",
		"profession": {
			"id": profession_id,
			"name": String(name_result["text"]),
			"description": String(description_result["text"]),
			"rarity": rarity,
			"hub_location": hub_location,
			"icon": icon,
			"output": output_result["output"],
			"training_discount_percent": discount_result["discount"],
			"quotes": quotes_result["list"],
			"bios": bios_result["list"]
		}
	}

func _normalize_output(raw: Variant, profession_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "профессия %s: output должен быть объектом" % profession_id, "output": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if not OUTPUT_FIELDS.has(String(key)):
			return {"ok": false, "error": "профессия %s: output: неизвестное поле %s" % [profession_id, String(key)], "output": {}}
	for field in OUTPUT_FIELDS:
		if not source.has(field):
			return {"ok": false, "error": "профессия %s: output: отсутствует поле %s" % [profession_id, field], "output": {}}
	if typeof(source["type"]) != TYPE_STRING or not OUTPUT_TYPES.has(String(source["type"]).strip_edges()):
		return {"ok": false, "error": "профессия %s: output.type должен быть одним из %s" % [profession_id, ", ".join(OUTPUT_TYPES)], "output": {}}
	for field in ["apprentice", "master"]:
		if not _is_integral(source[field]):
			return {"ok": false, "error": "профессия %s: output.%s должен быть целым" % [profession_id, field], "output": {}}
	var apprentice := int(source["apprentice"])
	var master := int(source["master"])
	if apprentice < 0 or apprentice > 1000000 or master < 0 or master > 1000000:
		return {"ok": false, "error": "профессия %s: output.apprentice/master должны быть в диапазоне 0..1000000" % profession_id, "output": {}}
	if master < apprentice:
		return {"ok": false, "error": "профессия %s: output.master не может быть меньше output.apprentice" % profession_id, "output": {}}
	if typeof(source["label"]) != TYPE_STRING or String(source["label"]).strip_edges().is_empty():
		return {"ok": false, "error": "профессия %s: output.label должен быть непустой строкой" % profession_id, "output": {}}
	return {
		"ok": true,
		"error": "",
		"output": {
			"type": String(source["type"]).strip_edges(),
			"apprentice": apprentice,
			"master": master,
			"label": _normalize_text(source["label"])
		}
	}

func _normalize_discount(raw: Variant, profession_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "профессия %s: training_discount_percent должен быть объектом" % profession_id, "discount": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if String(key) != "apprentice" and String(key) != "master":
			return {"ok": false, "error": "профессия %s: training_discount_percent: неизвестное поле %s" % [profession_id, String(key)], "discount": {}}
	for field in ["apprentice", "master"]:
		if not source.has(field) or not _is_integral(source[field]):
			return {"ok": false, "error": "профессия %s: training_discount_percent.%s должен быть целым" % [profession_id, field], "discount": {}}
	var apprentice := int(source["apprentice"])
	var master := int(source["master"])
	if apprentice < 0 or apprentice > 100 or master < 0 or master > 100 or master < apprentice:
		return {"ok": false, "error": "профессия %s: training_discount_percent должен быть в диапазоне 0..100 (master >= apprentice)" % profession_id, "discount": {}}
	return {"ok": true, "error": "", "discount": {"apprentice": apprentice, "master": master}}

func _normalize_text_list(raw: Variant, label: String, max_items: int, allow_empty: bool) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "list": []}
	var source: Array = raw
	if source.is_empty() and not allow_empty:
		return {"ok": false, "error": "%s не может быть пустым" % label, "list": []}
	if source.size() > max_items:
		return {"ok": false, "error": "%s содержит больше %d элементов" % [label, max_items], "list": []}
	var result: Array[String] = []
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_STRING:
			return {"ok": false, "error": "%s[%d] должен быть строкой" % [label, index], "list": []}
		var text := _normalize_text(source[index])
		if text.is_empty():
			return {"ok": false, "error": "%s[%d] должен быть непустой строкой" % [label, index], "list": []}
		result.append(text)
	return {"ok": true, "error": "", "list": result}

func _normalize_required_text(raw: Variant, label: String) -> Dictionary:
	if typeof(raw) != TYPE_STRING:
		return {"ok": false, "error": "%s должен быть строкой" % label, "text": ""}
	var text := _normalize_text(raw)
	if text.is_empty():
		return {"ok": false, "error": "%s должен быть непустой строкой" % label, "text": ""}
	return {"ok": true, "error": "", "text": text}

func _normalize_text(raw: Variant) -> String:
	var text := String(raw).strip_edges()
	if text.length() > MAX_TEXT_LENGTH:
		text = text.substr(0, MAX_TEXT_LENGTH).strip_edges()
	return text

func _is_slug(text: String) -> bool:
	if text.is_empty():
		return false
	for i in range(text.length()):
		var code := text.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 122
		if not (is_digit or is_lower or code == 95):
			return false
	return true

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _section_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "progression": {}, "talent": {}}

func _profession_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "profession": {}}

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Professions content error: %s" % message)
	return {}
