extends RefCounted

## Загрузчик контента заданий гильдии (система миссий, первый вертикальный срез).
## Читает `data/missions.json` (schema_version 1): список заданий с целями
## (`objective`: type/required) и наградами (`rewards`: gold). Не зависит от UI,
## не мутирует входные данные; при ошибке возвращает пустой список и заполняет
## `last_error`.

const DEFAULT_PATH := "res://data/missions.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_MISSIONS := 32
const MAX_OBJECTIVE_REQUIRED := 100000
const OBJECTIVE_TYPES := ["win_battles", "reach_floor", "guild_days", "explore_successes", "summon_heroes", "party_size"]
const ROOT_FIELDS := ["schema_version", "missions"]
const MISSION_FIELDS := ["id", "title", "description", "objective", "rewards"]
const OBJECTIVE_FIELDS := ["type", "required"]
const REWARD_FIELDS := ["gold"]

var last_error := ""

func load_missions(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл заданий не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл заданий: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла заданий должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле файла заданий: %s" % String(key))
	if not root.has("schema_version") or not _is_integral(root["schema_version"]):
		return _fail("отсутствует или некорректна schema_version заданий")
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version заданий: %d" % int(root["schema_version"]))
	var raw_missions: Variant = root.get("missions", null)
	if typeof(raw_missions) != TYPE_ARRAY:
		return _fail("поле missions отсутствует или не является массивом")
	var raw_array: Array = raw_missions
	if raw_array.is_empty():
		return _fail("список заданий пуст")
	if raw_array.size() > MAX_MISSIONS:
		return _fail("в списке заданий больше %d записей" % MAX_MISSIONS)
	var result: Array[Dictionary] = []
	var seen_ids := {}
	for index in range(raw_array.size()):
		var normalized := _normalize_mission(raw_array[index], index)
		if not bool(normalized["ok"]):
			return _fail(String(normalized["error"]))
		var mission: Dictionary = normalized["mission"]
		var mission_id := String(mission["id"])
		if seen_ids.has(mission_id):
			return _fail("дублирующийся id задания: %s" % mission_id)
		seen_ids[mission_id] = true
		result.append(mission)
	return result

func _normalize_mission(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _mission_fail("задание #%d не является объектом" % (index + 1))
	var source: Dictionary = raw
	for key in source.keys():
		if not MISSION_FIELDS.has(String(key)):
			return _mission_fail("задание #%d: неизвестное поле %s" % [index + 1, String(key)])
	for field in MISSION_FIELDS:
		if not source.has(field):
			return _mission_fail("задание #%d: отсутствует поле %s" % [index + 1, field])
	for field in ["id", "title", "description"]:
		if typeof(source[field]) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return _mission_fail("задание #%d: поле %s должно быть непустой строкой" % [index + 1, field])
	var mission_id := String(source["id"]).strip_edges()
	var title := String(source["title"]).strip_edges()
	var description := String(source["description"]).strip_edges()

	var objective_result := _normalize_objective(source["objective"], mission_id)
	if not bool(objective_result["ok"]):
		return objective_result
	var objective: Dictionary = objective_result["objective"]

	var rewards_result := _normalize_rewards(source["rewards"], mission_id)
	if not bool(rewards_result["ok"]):
		return rewards_result
	var rewards: Dictionary = rewards_result["rewards"]

	return {
		"ok": true,
		"error": "",
		"mission": {
			"id": mission_id,
			"title": title,
			"description": description,
			"objective": objective,
			"rewards": rewards
		}
	}

func _normalize_objective(raw: Variant, mission_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _mission_fail("задание %s: objective должен быть объектом" % mission_id)
	var source: Dictionary = raw
	for key in source.keys():
		if not OBJECTIVE_FIELDS.has(String(key)):
			return _mission_fail("задание %s: неизвестное поле objective.%s" % [mission_id, String(key)])
	for field in OBJECTIVE_FIELDS:
		if not source.has(field):
			return _mission_fail("задание %s: в objective отсутствует поле %s" % [mission_id, field])
	if typeof(source["type"]) != TYPE_STRING:
		return _mission_fail("задание %s: objective.type должен быть строкой" % mission_id)
	var objective_type := String(source["type"]).strip_edges()
	if not OBJECTIVE_TYPES.has(objective_type):
		return _mission_fail("задание %s: неизвестный тип цели %s" % [mission_id, objective_type])
	if not _is_integral(source["required"]):
		return _mission_fail("задание %s: objective.required должен быть целым числом" % mission_id)
	var required := int(source["required"])
	if required < 1 or required > MAX_OBJECTIVE_REQUIRED:
		return _mission_fail("задание %s: objective.required должен быть в диапазоне 1..%d" % [mission_id, MAX_OBJECTIVE_REQUIRED])
	return {
		"ok": true,
		"error": "",
		"objective": {"type": objective_type, "required": required}
	}

func _normalize_rewards(raw: Variant, mission_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _mission_fail("задание %s: rewards должен быть объектом" % mission_id)
	var source: Dictionary = raw
	for key in source.keys():
		if not REWARD_FIELDS.has(String(key)):
			return _mission_fail("задание %s: неизвестное поле rewards.%s" % [mission_id, String(key)])
	if not source.has("gold"):
		return _mission_fail("задание %s: в rewards отсутствует поле gold" % mission_id)
	if not _is_integral(source["gold"]):
		return _mission_fail("задание %s: rewards.gold должен быть целым числом" % mission_id)
	var gold := int(source["gold"])
	if gold < 0 or gold > 2147483647:
		return _mission_fail("задание %s: rewards.gold должен быть в диапазоне 0..2147483647" % mission_id)
	return {
		"ok": true,
		"error": "",
		"rewards": {"gold": gold}
	}

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _mission_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "mission": {}}

func _fail(message: String) -> Array[Dictionary]:
	last_error = message
	push_warning("Missions content error: %s" % message)
	return []
