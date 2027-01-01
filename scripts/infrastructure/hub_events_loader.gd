extends RefCounted

## Загрузчик событий «Дня гильдии» у жителей хаба (этап 41, живое лобби).
## Читает `data/hub_events.json` (schema_version 1): короткие оригинальные
## события-строки для обывателей (`events`: id, profession_id, text с
## подстановкой `{name}`), для героев (`hero_events`: id, text, phase) и
## короткие реплики героев для пузырей (`hero_quotes`: строки).
## Не зависит от UI и игровых правил, не мутирует входные данные; при ошибке
## возвращает пустой словарь и заполняет `last_error`.

const DEFAULT_PATH := "res://data/hub_events.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_EVENTS := 64
const MAX_HERO_EVENTS := 32
const MAX_TEXT_LENGTH := 240
const MAX_ID_LENGTH := 64
const PLACEHOLDER := "{name}"
const ROOT_FIELDS := ["schema_version", "events", "hero_events", "hero_quotes"]
const EVENT_FIELDS := ["id", "profession_id", "text"]
const HERO_EVENT_FIELDS := ["id", "text"]
const HERO_EVENT_OPTIONAL_FIELDS := ["phase"]
const HERO_PHASES := ["day", "evening", "any"]
const DEFAULT_HERO_PHASE := "any"
const MAX_HERO_QUOTES := 24
const MAX_QUOTE_LENGTH := 160

var last_error := ""

## Возвращает `{schema_version, events: Array[Dictionary], hero_events:
## Array[Dictionary], hero_quotes: Array[String], index: {profession_id:
## [event, ...]}}`.
## `professions_index` (необязательно) — индекс профессий из
## `data/professions.json`: если передан, `profession_id` события обязан
## существовать в контенте профессий.
func load_events(path: String = DEFAULT_PATH, professions_index: Dictionary = {}) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл событий хаба не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл событий хаба: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла событий хаба должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле файла событий хаба: %s" % String(key))
	if not root.has("schema_version") or not _is_integral(root["schema_version"]):
		return _fail("отсутствует или некорректна schema_version событий хаба")
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version событий хаба: %d" % int(root["schema_version"]))
	var raw_events: Variant = root.get("events", null)
	if typeof(raw_events) != TYPE_ARRAY:
		return _fail("поле events отсутствует или не является массивом")
	var raw_event_array: Array = raw_events
	if raw_event_array.is_empty():
		return _fail("список событий обывателей пуст")
	if raw_event_array.size() > MAX_EVENTS:
		return _fail("в списке событий обывателей больше %d записей" % MAX_EVENTS)
	var raw_hero_events: Variant = root.get("hero_events", null)
	if typeof(raw_hero_events) != TYPE_ARRAY:
		return _fail("поле hero_events отсутствует или не является массивом")
	var raw_hero_array: Array = raw_hero_events
	if raw_hero_array.is_empty():
		return _fail("список событий героев пуст")
	if raw_hero_array.size() > MAX_HERO_EVENTS:
		return _fail("в списке событий героев больше %d записей" % MAX_HERO_EVENTS)
	var events: Array[Dictionary] = []
	var seen_ids := {}
	var index := {}
	for event_index in range(raw_event_array.size()):
		var normalized := _normalize_event(raw_event_array[event_index], event_index, professions_index)
		if not bool(normalized["ok"]):
			return _fail(String(normalized["error"]))
		var event: Dictionary = normalized["event"]
		var event_id := String(event["id"])
		if seen_ids.has(event_id):
			return _fail("дублирующийся id события хаба: %s" % event_id)
		seen_ids[event_id] = true
		var profession_id := String(event["profession_id"])
		if not index.has(profession_id):
			index[profession_id] = []
		(index[profession_id] as Array).append(event.duplicate(true))
		events.append(event)
	var hero_events: Array[Dictionary] = []
	for hero_index in range(raw_hero_array.size()):
		var normalized_hero := _normalize_hero_event(raw_hero_array[hero_index], hero_index)
		if not bool(normalized_hero["ok"]):
			return _fail(String(normalized_hero["error"]))
		var hero_event: Dictionary = normalized_hero["event"]
		var hero_event_id := String(hero_event["id"])
		if seen_ids.has(hero_event_id):
			return _fail("дублирующийся id события хаба: %s" % hero_event_id)
		seen_ids[hero_event_id] = true
		hero_events.append(hero_event)
	var raw_quotes: Variant = root.get("hero_quotes", null)
	if typeof(raw_quotes) != TYPE_ARRAY:
		return _fail("поле hero_quotes отсутствует или не является массивом")
	var raw_quote_array: Array = raw_quotes
	if raw_quote_array.is_empty():
		return _fail("список реплик героев пуст")
	if raw_quote_array.size() > MAX_HERO_QUOTES:
		return _fail("в списке реплик героев больше %d записей" % MAX_HERO_QUOTES)
	var hero_quotes: Array[String] = []
	for quote_index in range(raw_quote_array.size()):
		var quote_result := _normalize_quote(raw_quote_array[quote_index], quote_index)
		if not bool(quote_result["ok"]):
			return _fail(String(quote_result["error"]))
		hero_quotes.append(String(quote_result["text"]))
	return {
		"schema_version": SUPPORTED_SCHEMA_VERSION,
		"events": events,
		"hero_events": hero_events,
		"hero_quotes": hero_quotes,
		"index": index
	}

## Подстановка имени в текст события (`{name}` → имя); лишние пробелы
## обрезаются, длина ограничивается `MAX_TEXT_LENGTH` с многоточием.
static func render_text(template: String, actor_name: String) -> String:
	var text := template.replace(PLACEHOLDER, actor_name.strip_edges()).strip_edges()
	if text.length() > MAX_TEXT_LENGTH:
		text = text.substr(0, MAX_TEXT_LENGTH - 1).strip_edges() + "…"
	return text

func _normalize_event(raw: Variant, index: int, professions_index: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _event_fail("событие #%d не является объектом" % (index + 1))
	var source: Dictionary = raw
	for key in source.keys():
		if not EVENT_FIELDS.has(String(key)):
			return _event_fail("событие #%d: неизвестное поле %s" % [index + 1, String(key)])
	for field in EVENT_FIELDS:
		if not source.has(field):
			return _event_fail("событие #%d: отсутствует поле %s" % [index + 1, field])
	var id_result := _normalize_slug(source["id"], "событие #%d: id" % (index + 1))
	if not bool(id_result["ok"]):
		return id_result
	var profession_result := _normalize_slug(source["profession_id"], "событие %s: profession_id" % String(id_result["value"]))
	if not bool(profession_result["ok"]):
		return profession_result
	var profession_id := String(profession_result["value"])
	if not professions_index.is_empty() and not professions_index.has(profession_id):
		return _event_fail("событие %s: профессия %s отсутствует в контенте профессий" % [String(id_result["value"]), profession_id])
	var text_result := _normalize_text(source["text"], "событие %s: text" % String(id_result["value"]))
	if not bool(text_result["ok"]):
		return text_result
	if not String(text_result["text"]).contains(PLACEHOLDER):
		return _event_fail("событие %s: text должен содержать %s" % [String(id_result["value"]), PLACEHOLDER])
	return {
		"ok": true,
		"error": "",
		"event": {
			"id": String(id_result["value"]),
			"profession_id": profession_id,
			"text": String(text_result["text"])
		}
	}

func _normalize_hero_event(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _event_fail("событие героя #%d не является объектом" % (index + 1))
	var source: Dictionary = raw
	for key in source.keys():
		var key_text := String(key)
		if not HERO_EVENT_FIELDS.has(key_text) and not HERO_EVENT_OPTIONAL_FIELDS.has(key_text):
			return _event_fail("событие героя #%d: неизвестное поле %s" % [index + 1, key_text])
	for field in HERO_EVENT_FIELDS:
		if not source.has(field):
			return _event_fail("событие героя #%d: отсутствует поле %s" % [index + 1, field])
	var id_result := _normalize_slug(source["id"], "событие героя #%d: id" % (index + 1))
	if not bool(id_result["ok"]):
		return id_result
	var text_result := _normalize_text(source["text"], "событие героя %s: text" % String(id_result["value"]))
	if not bool(text_result["ok"]):
		return text_result
	if not String(text_result["text"]).contains(PLACEHOLDER):
		return _event_fail("событие героя %s: text должен содержать %s" % [String(id_result["value"]), PLACEHOLDER])
	var phase := DEFAULT_HERO_PHASE
	if source.has("phase") and source["phase"] != null:
		if typeof(source["phase"]) != TYPE_STRING:
			return _event_fail("событие героя %s: phase должен быть строкой" % String(id_result["value"]))
		var raw_phase := String(source["phase"]).strip_edges().to_lower()
		if not HERO_PHASES.has(raw_phase):
			return _event_fail("событие героя %s: неизвестная фаза %s" % [String(id_result["value"]), raw_phase])
		phase = raw_phase
	return {
		"ok": true,
		"error": "",
		"event": {
			"id": String(id_result["value"]),
			"phase": phase,
			"text": String(text_result["text"])
		}
	}

func _normalize_slug(raw: Variant, label: String) -> Dictionary:
	if typeof(raw) != TYPE_STRING:
		return {"ok": false, "error": "%s должен быть строкой" % label, "value": ""}
	var value := String(raw).strip_edges()
	if value.is_empty() or value.length() > MAX_ID_LENGTH or not _is_slug(value):
		return {"ok": false, "error": "%s должен быть slug [a-z0-9_] длиной до %d" % [label, MAX_ID_LENGTH], "value": ""}
	return {"ok": true, "error": "", "value": value}

func _normalize_quote(raw: Variant, index: int) -> Dictionary:
	var label := "реплика героя #%d" % (index + 1)
	if typeof(raw) != TYPE_STRING:
		return {"ok": false, "error": "%s должен быть строкой" % label, "text": ""}
	var text := String(raw).strip_edges()
	if text.is_empty():
		return {"ok": false, "error": "%s должен быть непустой строкой" % label, "text": ""}
	if text.length() > MAX_QUOTE_LENGTH:
		return {"ok": false, "error": "%s длиннее %d символов" % [label, MAX_QUOTE_LENGTH], "text": ""}
	return {"ok": true, "error": "", "text": text}

func _normalize_text(raw: Variant, label: String) -> Dictionary:
	if typeof(raw) != TYPE_STRING:
		return {"ok": false, "error": "%s должен быть строкой" % label, "text": ""}
	var text := String(raw).strip_edges()
	if text.is_empty():
		return {"ok": false, "error": "%s должен быть непустой строкой" % label, "text": ""}
	if text.length() > MAX_TEXT_LENGTH:
		return {"ok": false, "error": "%s длиннее %d символов" % [label, MAX_TEXT_LENGTH], "text": ""}
	return {"ok": true, "error": "", "text": text}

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

func _event_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "event": {}}

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Hub events content error: %s" % message)
	return {}
