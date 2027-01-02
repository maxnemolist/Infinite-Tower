extends RefCounted
## ZovEconomyLoader — загрузчик data/zov_economy.json (этап N3a):
## Печати Зова (курс обмена золота, награды туториала/этажей),
## искры персонажей (вложение) и единый общий призыв (стоимость, веса
## категорий, редкости, pity, искры за дубликат).
## Чистые данные: только чтение файла и строгая валидация при загрузке;
## ошибки не кэшируются адаптером (повторная попытка при следующем обращении).

const DEFAULT_PATH := "res://data/zov_economy.json"
const SUPPORTED_SCHEMA_VERSION := 1
const ROOT_FIELDS := ["schema_version", "seals", "sparks", "summon", "tutorial", "floor_runs"]
const FLOOR_RUNS_FIELDS := ["repeat_gold", "unique_item_repeat_gold", "unique_item_categories", "auto_report_max_ticks"]
const FLOOR_RUNS_ALLOWED_ITEM_CATEGORIES := ["loot", "crystal", "book", "equipment"]
const SEALS_FIELDS := [
	"exchange_gold_cost", "exchange_seals_gain", "tutorial_reward",
	"floor_first_clear_reward", "floor_repeat_reward"
]
const SPARKS_FIELDS := ["invest_cost", "invest_xp"]
const SUMMON_FIELDS := [
	"id", "name", "single_cost", "multi_count", "multi_cost", "pity",
	"category_weights", "rarity_rates", "sparks_by_rarity",
	"fighter_authored_heroes", "fighter_include_legacy_templates", "history_limit"
]
const PITY_FIELDS := ["sr_plus_pulls", "ssr_pulls"]
const CATEGORIES := ["fighter", "worker", "unprofessed"]
const RARITIES := ["N", "R", "SR", "SSR"]
const TUTORIAL_FIELDS := ["floor_id", "title", "hints"]
const MAX_ID_LENGTH := 64

var last_error := ""

## Загружает экономику Печатей Зова. Возвращает нормализованный словарь
## или {} при ошибке (текст — в last_error).
func load_economy(path: String = DEFAULT_PATH) -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path):
		return _fail("файл экономики Печатей Зова не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("не удалось открыть файл экономики Печатей Зова: %s (код %d)" % [path, FileAccess.get_open_error()])
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail("ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("корень zov_economy.json должен быть объектом")
	var root: Dictionary = data
	for key in root.keys():
		if not ROOT_FIELDS.has(String(key)):
			return _fail("неизвестное поле zov_economy: %s" % String(key))
	if not _is_int(root.get("schema_version", null)):
		return _fail("отсутствует или некорректна schema_version")
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return _fail("неподдерживаемая schema_version: %d" % int(root["schema_version"]))
	var seals := _parse_seals(root.get("seals", null))
	if seals.is_empty():
		return {}
	var sparks := _parse_sparks(root.get("sparks", null))
	if sparks.is_empty():
		return {}
	var summon := _parse_summon(root.get("summon", null))
	if summon.is_empty():
		return {}
	var tutorial := _parse_tutorial(root.get("tutorial", null))
	if tutorial.is_empty():
		return {}
	# Этап N3b: аддитивная секция floor_runs (повторные забеги/уникальные предметы).
	# Отсутствующая секция (старые данные/тестовые копии) получает дефолты.
	var floor_runs := default_floor_runs()
	if root.has("floor_runs") and root.get("floor_runs") != null:
		floor_runs = _parse_floor_runs(root.get("floor_runs"))
		if floor_runs.is_empty():
			return {}
	return {
		"schema_version": SUPPORTED_SCHEMA_VERSION,
		"seals": seals,
		"sparks": sparks,
		"summon": summon,
		"tutorial": tutorial,
		"floor_runs": floor_runs
	}

## Дефолты секции floor_runs (совпадают с data/zov_economy.json).
static func default_floor_runs() -> Dictionary:
	return {
		"repeat_gold": 25,
		"unique_item_repeat_gold": 50,
		"unique_item_categories": ["book", "equipment"],
		"auto_report_max_ticks": 90000
	}

func _parse_floor_runs(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.floor_runs должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not FLOOR_RUNS_FIELDS.has(String(key)):
			last_error = "zov_economy.floor_runs: неизвестное поле %s" % String(key)
			return {}
	var result := {}
	for field in ["repeat_gold", "unique_item_repeat_gold", "auto_report_max_ticks"]:
		var value: Variant = source.get(field, null)
		if not _is_int(value) or int(value) < 0:
			last_error = "zov_economy.floor_runs.%s должен быть неотрицательным целым" % field
			return {}
		result[field] = int(value)
	if int(result["auto_report_max_ticks"]) < 100:
		last_error = "zov_economy.floor_runs.auto_report_max_ticks должен быть >= 100"
		return {}
	var raw_categories: Variant = source.get("unique_item_categories", null)
	if typeof(raw_categories) != TYPE_ARRAY:
		last_error = "zov_economy.floor_runs.unique_item_categories должен быть массивом"
		return {}
	var categories: Array[String] = []
	for raw_category in (raw_categories as Array):
		var category := _text(raw_category)
		if not FLOOR_RUNS_ALLOWED_ITEM_CATEGORIES.has(category):
			last_error = "zov_economy.floor_runs.unique_item_categories: недопустимая категория '%s'" % str(raw_category)
			return {}
		if not categories.has(category):
			categories.append(category)
	result["unique_item_categories"] = categories
	return result

func _parse_seals(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.seals должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not SEALS_FIELDS.has(String(key)):
			last_error = "zov_economy.seals: неизвестное поле %s" % String(key)
			return {}
	var result := {}
	for field in SEALS_FIELDS:
		if not _is_int(source.get(field, null)) or int(source[field]) < 0:
			last_error = "zov_economy.seals.%s должен быть неотрицательным целым" % String(field)
			return {}
		result[String(field)] = int(source[field])
	if int(result["exchange_gold_cost"]) < 1 or int(result["exchange_seals_gain"]) < 1:
		last_error = "zov_economy.seals: курс обмена должен быть положительным"
		return {}
	return result

func _parse_sparks(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.sparks должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not SPARKS_FIELDS.has(String(key)):
			last_error = "zov_economy.sparks: неизвестное поле %s" % String(key)
			return {}
	var result := {}
	for field in SPARKS_FIELDS:
		if not _is_int(source.get(field, null)) or int(source[field]) < 1:
			last_error = "zov_economy.sparks.%s должен быть положительным целым" % String(field)
			return {}
		result[String(field)] = int(source[field])
	return result

func _parse_summon(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.summon должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not SUMMON_FIELDS.has(String(key)):
			last_error = "zov_economy.summon: неизвестное поле %s" % String(key)
			return {}
	var summon_id := _text(source.get("id", null))
	var name := _text(source.get("name", null))
	if summon_id.is_empty() or not _is_slug(summon_id) or summon_id.length() > MAX_ID_LENGTH:
		last_error = "zov_economy.summon.id должен быть непустым slug"
		return {}
	if name.is_empty():
		last_error = "zov_economy.summon.name должен быть непустой строкой"
		return {}
	var result := {"id": summon_id, "name": name}
	for field in ["single_cost", "multi_count", "multi_cost", "history_limit"]:
		var minimum := 1 if field != "history_limit" else 0
		if not _is_int(source.get(field, null)) or int(source[field]) < minimum:
			last_error = "zov_economy.summon.%s должен быть целым >= %d" % [String(field), minimum]
			return {}
		result[String(field)] = int(source[field])
	if int(result["multi_count"]) > 100:
		last_error = "zov_economy.summon.multi_count не может быть больше 100"
		return {}
	var pity := _parse_pity(source.get("pity", null))
	if pity.is_empty():
		return {}
	result["pity"] = pity
	var category_weights := _parse_int_map(source.get("category_weights", null), CATEGORIES, 0, "summon.category_weights")
	if category_weights.is_empty():
		return {}
	var total_weight := 0
	for key in category_weights.keys():
		total_weight += int(category_weights[key])
	if total_weight < 1:
		last_error = "zov_economy.summon.category_weights: сумма весов должна быть положительной"
		return {}
	result["category_weights"] = category_weights
	var rarity_rates := _parse_int_map(source.get("rarity_rates", null), RARITIES, 0, "summon.rarity_rates")
	if rarity_rates.is_empty():
		return {}
	if _sum_values(rarity_rates) <= 0:
		last_error = "zov_economy.summon.rarity_rates: сумма ставок редкостей должна быть положительной"
		return {}
	result["rarity_rates"] = rarity_rates
	var sparks_by_rarity := _parse_int_map(source.get("sparks_by_rarity", null), RARITIES, 0, "summon.sparks_by_rarity")
	if sparks_by_rarity.is_empty():
		return {}
	if _sum_values(sparks_by_rarity) <= 0:
		last_error = "zov_economy.summon.sparks_by_rarity: сумма искр по редкостям должна быть положительной"
		return {}
	result["sparks_by_rarity"] = sparks_by_rarity
	var authored: Variant = source.get("fighter_authored_heroes", null)
	if typeof(authored) != TYPE_ARRAY:
		last_error = "zov_economy.summon.fighter_authored_heroes должен быть массивом"
		return {}
	var authored_ids: Array[String] = []
	for raw_id in (authored as Array):
		var hero_id := _text(raw_id)
		if hero_id.is_empty() or not _is_slug(hero_id) or hero_id.length() > MAX_ID_LENGTH:
			last_error = "zov_economy.summon.fighter_authored_heroes: некорректный id '%s'" % str(raw_id)
			return {}
		if not authored_ids.has(hero_id):
			authored_ids.append(hero_id)
	result["fighter_authored_heroes"] = authored_ids
	if typeof(source.get("fighter_include_legacy_templates", null)) != TYPE_BOOL:
		last_error = "zov_economy.summon.fighter_include_legacy_templates должен быть bool"
		return {}
	result["fighter_include_legacy_templates"] = bool(source["fighter_include_legacy_templates"])
	return result

func _parse_pity(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.summon.pity должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not PITY_FIELDS.has(String(key)):
			last_error = "zov_economy.summon.pity: неизвестное поле %s" % String(key)
			return {}
	var result := {}
	for field in PITY_FIELDS:
		if not _is_int(source.get(field, null)) or int(source[field]) < 0:
			last_error = "zov_economy.summon.pity.%s должен быть неотрицательным целым" % String(field)
			return {}
		result[String(field)] = int(source[field])
	if int(result["ssr_pulls"]) > 0 and int(result["sr_plus_pulls"]) > 0 and int(result["ssr_pulls"]) < int(result["sr_plus_pulls"]):
		last_error = "zov_economy.summon.pity: ssr_pulls не может быть меньше sr_plus_pulls"
		return {}
	return result

func _parse_int_map(raw: Variant, allowed: Array, minimum: int, label: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.%s должен быть объектом" % label
		return {}
	var source: Dictionary = raw
	var result := {}
	for key in source.keys():
		if not allowed.has(String(key)):
			last_error = "zov_economy.%s: неизвестный ключ %s" % [label, String(key)]
			return {}
		var value: Variant = source[key]
		if not _is_int(value) or int(value) < minimum:
			last_error = "zov_economy.%s.%s должен быть целым >= %d" % [label, String(key), minimum]
			return {}
		result[String(key)] = int(value)
	for key in allowed:
		if not result.has(String(key)):
			result[String(key)] = 0
	return result

func _sum_values(values: Dictionary) -> int:
	var total := 0
	for key in values.keys():
		total += int(values[key])
	return total

func _parse_tutorial(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		last_error = "zov_economy.tutorial должен быть объектом"
		return {}
	var source: Dictionary = raw
	for key in source.keys():
		if not TUTORIAL_FIELDS.has(String(key)):
			last_error = "zov_economy.tutorial: неизвестное поле %s" % String(key)
			return {}
	var floor_id := _text(source.get("floor_id", null))
	var title := _text(source.get("title", null))
	if floor_id.is_empty() or not _is_slug(floor_id):
		last_error = "zov_economy.tutorial.floor_id должен быть slug"
		return {}
	if title.is_empty():
		last_error = "zov_economy.tutorial.title должен быть непустой строкой"
		return {}
	var raw_hints: Variant = source.get("hints", null)
	if typeof(raw_hints) != TYPE_ARRAY:
		last_error = "zov_economy.tutorial.hints должен быть массивом"
		return {}
	var hints: Array[String] = []
	for raw_hint in (raw_hints as Array):
		var hint := _text(raw_hint)
		if hint.is_empty():
			last_error = "zov_economy.tutorial.hints: элементы должны быть непустыми строками"
			return {}
		hints.append(hint)
	return {"floor_id": floor_id, "title": title, "hints": hints}

func _text(value: Variant) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	return String(value).strip_edges()

func _is_slug(value: String) -> bool:
	if value.is_empty() or value.length() > MAX_ID_LENGTH:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not (is_lower or is_digit or code == 95):
			return false
	return true

func _is_int(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Zov economy error: %s" % message)
	return {}
