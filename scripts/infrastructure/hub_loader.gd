extends RefCounted

## Загрузчик контента хаба-лобби (2D-локация гильдии у подножия Башни).
## Читает `data/hub_locations.json` (schema_version 1): метаданные хаба
## (`hub`: id/name/tagline) и список интерактивных точек (`locations`:
## id/name/icon/action/description/anchor_x/anchor_y/heroes_reside).
## Не зависит от UI и игровых правил, не мутирует входные данные; при ошибке
## возвращает пустой словарь и заполняет `last_error`.

const DEFAULT_PATH := "res://data/hub_locations.json"
const SUPPORTED_SCHEMA_VERSION := 1
const MAX_LOCATIONS := 12
const MAX_TEXT_LENGTH := 240
const MAX_ID_LENGTH := 64
const ACTIONS := ["summon", "tavern", "merchant", "missions", "barracks", "tower", "craft", "none"]
const ALLOWED_ICONS := [
	"hub", "hub_summon", "hub_tavern", "hub_merchant", "hub_missions", "hub_barracks", "hub_gate",
	"hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"
]
const ROOT_FIELDS := ["schema_version", "hub", "locations"]
const HUB_FIELDS := ["id", "name", "tagline"]
const LOCATION_FIELDS := ["id", "name", "icon", "action", "description", "anchor_x", "anchor_y", "heroes_reside"]
# Необязательные аддитивные поля: точка требует открытия гильдии (после
# прохождения сольных этажей) и число рабочих мест обывателей (`work_slots`,
# 0..4, по умолчанию 0 — точка не является рабочим местом). Старые файлы без
# этих полей дают false/0.
const OPTIONAL_LOCATION_FIELDS := ["requires_solo_clear", "work_slots"]
const MAX_WORK_SLOTS := 4

var last_error := ""

## Возвращает `{"hub": {id, name, tagline}, "locations": Array[Dictionary]}`.
## `locations` сохраняет порядок из файла; якоря нормализуются в float 0..1.
func load_hub(path: String = DEFAULT_PATH) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл хаба не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл хаба: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень файла хаба должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле файла хаба: %s" % String(key))
	if not root.has("schema_version") or not _is_integral(root["schema_version"]):
		return _fail("отсутствует или некорректна schema_version хаба")
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version хаба: %d" % int(root["schema_version"]))
	var hub_result := _normalize_hub(root.get("hub", null))
	if not bool(hub_result["ok"]):
		return _fail(String(hub_result["error"]))
	var raw_locations: Variant = root.get("locations", null)
	if typeof(raw_locations) != TYPE_ARRAY:
		return _fail("поле locations отсутствует или не является массивом")
	var raw_array: Array = raw_locations
	if raw_array.is_empty():
		return _fail("список точек хаба пуст")
	if raw_array.size() > MAX_LOCATIONS:
		return _fail("в списке точек хаба больше %d записей" % MAX_LOCATIONS)
	var locations: Array[Dictionary] = []
	var seen_ids := {}
	var has_residence := false
	for index in range(raw_array.size()):
		var normalized := _normalize_location(raw_array[index], index)
		if not bool(normalized["ok"]):
			return _fail(String(normalized["error"]))
		var location: Dictionary = normalized["location"]
		var location_id := String(location["id"])
		if seen_ids.has(location_id):
			return _fail("дублирующийся id точки хаба: %s" % location_id)
		seen_ids[location_id] = true
		if bool(location["heroes_reside"]):
			has_residence = true
		locations.append(location)
	if not has_residence:
		return _fail("в хабе нет ни одной жилой точки (heroes_reside)")
	return {"hub": hub_result["hub"], "locations": locations}

func _normalize_hub(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _hub_fail("поле hub должно быть объектом")
	var source: Dictionary = raw
	for key in source.keys():
		if not HUB_FIELDS.has(String(key)):
			return _hub_fail("hub: неизвестное поле %s" % String(key))
	for field in HUB_FIELDS:
		if not source.has(field):
			return _hub_fail("hub: отсутствует поле %s" % field)
	for field in HUB_FIELDS:
		if typeof(source[field]) != TYPE_STRING:
			return _hub_fail("hub.%s должен быть строкой" % field)
	var hub_id := String(source["id"]).strip_edges()
	if hub_id.is_empty() or hub_id.length() > MAX_ID_LENGTH or not _is_slug(hub_id):
		return _hub_fail("hub.id должен быть непустым slug [a-z0-9_] длиной до %d" % MAX_ID_LENGTH)
	var hub_name := _normalize_text(source["name"])
	if hub_name.is_empty():
		return _hub_fail("hub.name должен быть непустой строкой")
	var tagline := _normalize_text(source["tagline"])
	if tagline.is_empty():
		return _hub_fail("hub.tagline должен быть непустой строкой")
	return {"ok": true, "error": "", "hub": {"id": hub_id, "name": hub_name, "tagline": tagline}}

func _normalize_location(raw: Variant, index: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _location_fail("точка #%d не является объектом" % (index + 1))
	var source: Dictionary = raw
	for key in source.keys():
		if not LOCATION_FIELDS.has(String(key)) and not OPTIONAL_LOCATION_FIELDS.has(String(key)):
			return _location_fail("точка #%d: неизвестное поле %s" % [index + 1, String(key)])
	for field in LOCATION_FIELDS:
		if not source.has(field):
			return _location_fail("точка #%d: отсутствует поле %s" % [index + 1, field])
	if typeof(source["id"]) != TYPE_STRING:
		return _location_fail("точка #%d: id должен быть строкой" % (index + 1))
	var location_id := String(source["id"]).strip_edges()
	if location_id.is_empty() or location_id.length() > MAX_ID_LENGTH or not _is_slug(location_id):
		return _location_fail("точка #%d: id должен быть непустым slug [a-z0-9_] длиной до %d" % [index + 1, MAX_ID_LENGTH])
	var name_result := _normalize_required_text(source["name"], "точка %s: name" % location_id)
	if not bool(name_result["ok"]):
		return _location_fail(String(name_result["error"]))
	if typeof(source["icon"]) != TYPE_STRING:
		return _location_fail("точка %s: icon должен быть строкой" % location_id)
	var icon := String(source["icon"]).strip_edges()
	if icon.is_empty() or icon.length() > MAX_ID_LENGTH or not _is_slug(icon):
		return _location_fail("точка %s: icon должен быть непустым slug [a-z0-9_]" % location_id)
	if not ALLOWED_ICONS.has(icon):
		return _location_fail("точка %s: icon %s не является иконкой хаба (%s)" % [location_id, icon, ", ".join(ALLOWED_ICONS)])
	if typeof(source["action"]) != TYPE_STRING:
		return _location_fail("точка %s: action должен быть строкой" % location_id)
	var action := String(source["action"]).strip_edges()
	if not ACTIONS.has(action):
		return _location_fail("точка %s: неизвестное действие %s" % [location_id, action])
	var description_result := _normalize_required_text(source["description"], "точка %s: description" % location_id)
	if not bool(description_result["ok"]):
		return _location_fail(String(description_result["error"]))
	var anchor_x := _normalize_anchor(source["anchor_x"])
	var anchor_y := _normalize_anchor(source["anchor_y"])
	if anchor_x < 0.0 or anchor_y < 0.0:
		return _location_fail("точка %s: якоря anchor_x/anchor_y должны быть числами в диапазоне 0..1" % location_id)
	if typeof(source["heroes_reside"]) != TYPE_BOOL:
		return _location_fail("точка %s: heroes_reside должен быть bool" % location_id)
	var requires_solo_clear := false
	if source.has("requires_solo_clear") and source["requires_solo_clear"] != null:
		if typeof(source["requires_solo_clear"]) != TYPE_BOOL:
			return _location_fail("точка %s: requires_solo_clear должен быть bool" % location_id)
		requires_solo_clear = bool(source["requires_solo_clear"])
	var work_slots := 0
	if source.has("work_slots") and source["work_slots"] != null:
		if not _is_integral(source["work_slots"]):
			return _location_fail("точка %s: work_slots должен быть целым" % location_id)
		work_slots = int(source["work_slots"])
		if work_slots < 0 or work_slots > MAX_WORK_SLOTS:
			return _location_fail("точка %s: work_slots должен быть в диапазоне 0..%d" % [location_id, MAX_WORK_SLOTS])
	return {
		"ok": true,
		"error": "",
		"location": {
			"id": location_id,
			"name": String(name_result["text"]),
			"icon": icon,
			"action": action,
			"description": String(description_result["text"]),
			"anchor_x": anchor_x,
			"anchor_y": anchor_y,
			"heroes_reside": bool(source["heroes_reside"]),
			"requires_solo_clear": requires_solo_clear,
			"work_slots": work_slots
		}
	}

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

## Числовой якорь 0..1; при неверном типе/значении возвращает -1.0 (ошибка).
func _normalize_anchor(raw: Variant) -> float:
	var number := -1.0
	if typeof(raw) == TYPE_INT:
		number = float(int(raw))
	elif typeof(raw) == TYPE_FLOAT:
		number = float(raw)
	else:
		return -1.0
	if not is_finite(number) or number < 0.0 or number > 1.0:
		return -1.0
	return number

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

func _hub_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "hub": {}}

func _location_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "location": {}}

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Hub content error: %s" % message)
	return {}
