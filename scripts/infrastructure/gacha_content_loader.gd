extends RefCounted

## Загрузчик контента призыва героев (Gacha / Summon).
## Читает `data/gacha_banners.json` (баннеры: цены, вероятности редкости,
## pity, компенсация за дубликаты, пул героев) и `data/gacha_heroes.json`
## (шаблоны новых героев). Ссылки на героев проверяются по объединённому
## каталогу `data/heroes.json` + `data/gacha_heroes.json`; шаблоны героев
## валидируются тем же `HeroContentLoader`, что и стартовый отряд.
## Не зависит от UI и не мутирует входные данные.

const HeroContentLoaderScript = preload("res://scripts/infrastructure/hero_content_loader.gd")

const BASE_HEROES_PATH := "res://data/heroes.json"
const GACHA_HEROES_PATH := "res://data/gacha_heroes.json"
const BANNERS_PATH := "res://data/gacha_banners.json"
const SUPPORTED_SCHEMA_VERSION := 1
const RARITY_ORDER := ["N", "R", "SR", "SSR", "UR"]
const MAX_BANNERS := 10
const MAX_POOL_SIZE := 100
const BANNER_FIELDS := [
	"id",
	"name",
	"description",
	"cost_gold",
	"multi_pull_count",
	"multi_pull_cost_gold",
	"rarity_rates",
	"pity",
	"duplicate_gold",
	"pool"
]

var last_error := ""

func load_content(
	base_heroes_path: String = BASE_HEROES_PATH,
	gacha_heroes_path: String = GACHA_HEROES_PATH,
	banners_path: String = BANNERS_PATH
) -> Dictionary:
	last_error = ""
	var hero_loader = HeroContentLoaderScript.new()
	var base_heroes: Array[Dictionary] = hero_loader.load_starting_party(base_heroes_path)
	if base_heroes.is_empty():
		return _fail("не удалось загрузить героев стартового отряда: %s" % hero_loader.last_error)
	var template_heroes: Array[Dictionary] = hero_loader.load_hero_templates(gacha_heroes_path)
	if template_heroes.is_empty():
		return _fail("не удалось загрузить шаблоны героев призыва: %s" % hero_loader.last_error)
	var heroes_index := {}
	for hero in base_heroes:
		var base_id := String(hero.get("id", "")).strip_edges()
		heroes_index[base_id] = hero
	for hero in template_heroes:
		var template_id := String(hero.get("id", "")).strip_edges()
		if heroes_index.has(template_id):
			return _fail("шаблон героя %s пересекается с героем стартового отряда" % template_id)
		heroes_index[template_id] = hero
	var parsed := _parse_banners_file(banners_path, heroes_index)
	if not bool(parsed["ok"]):
		return _fail(String(parsed["error"]))
	return {
		"banners": parsed["banners"],
		"heroes": heroes_index
	}

func _parse_banners_file(path: String, heroes_index: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "файл баннеров призыва не найден: %s" % path, "banners": []}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "не удалось открыть файл баннеров призыва: %s (код %d)" % [path, FileAccess.get_open_error()], "banners": []}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return {"ok": false, "error": "ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()], "banners": []}
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "корень файла баннеров призыва должен быть объектом", "banners": []}
	var root: Dictionary = data
	if not _is_integral(root.get("schema_version", null)):
		return {"ok": false, "error": "отсутствует или некорректна schema_version баннеров призыва", "banners": []}
	if int(root["schema_version"]) != SUPPORTED_SCHEMA_VERSION:
		return {"ok": false, "error": "неподдерживаемая schema_version баннеров призыва: %d" % int(root["schema_version"]), "banners": []}
	var raw_banners: Variant = root.get("banners", null)
	if typeof(raw_banners) != TYPE_ARRAY:
		return {"ok": false, "error": "поле banners отсутствует или не является массивом", "banners": []}
	var raw_array: Array = raw_banners
	if raw_array.is_empty():
		return {"ok": false, "error": "список баннеров пуст", "banners": []}
	if raw_array.size() > MAX_BANNERS:
		return {"ok": false, "error": "баннеров больше %d" % MAX_BANNERS, "banners": []}
	var result: Array = []
	var seen_ids := {}
	for index in range(raw_array.size()):
		var normalized := _normalize_banner(raw_array[index], index, heroes_index)
		if not bool(normalized["ok"]):
			return {"ok": false, "error": String(normalized["error"]), "banners": []}
		var banner: Dictionary = normalized["banner"]
		var banner_id := String(banner["id"])
		if seen_ids.has(banner_id):
			return {"ok": false, "error": "дублирующийся id баннера: %s" % banner_id, "banners": []}
		seen_ids[banner_id] = true
		result.append(banner)
	return {"ok": true, "error": "", "banners": result}

func _normalize_banner(raw: Variant, index: int, heroes_index: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _banner_fail("баннер #%d не является объектом" % (index + 1))
	var source: Dictionary = raw
	for key in source.keys():
		if not BANNER_FIELDS.has(String(key)):
			return _banner_fail("баннер #%d: неизвестное поле %s" % [index + 1, String(key)])
	for field in BANNER_FIELDS:
		if not source.has(field):
			return _banner_fail("баннер #%d: отсутствует поле %s" % [index + 1, field])
	for field in ["id", "name"]:
		if typeof(source[field]) != TYPE_STRING or String(source[field]).strip_edges().is_empty():
			return _banner_fail("баннер #%d: поле %s должно быть непустой строкой" % [index + 1, field])
	if typeof(source["description"]) != TYPE_STRING:
		return _banner_fail("баннер #%d: поле description должно быть строкой" % (index + 1))
	var banner_id := String(source["id"]).strip_edges()
	var banner_name := String(source["name"]).strip_edges()
	for field in ["cost_gold", "multi_pull_count", "multi_pull_cost_gold"]:
		if not _is_integral(source[field]):
			return _banner_fail("баннер %s: поле %s должно быть целым числом" % [banner_id, field])
	var cost_gold := int(source["cost_gold"])
	var multi_pull_count := int(source["multi_pull_count"])
	var multi_pull_cost_gold := int(source["multi_pull_cost_gold"])
	if cost_gold < 1 or cost_gold > 2147483647:
		return _banner_fail("баннер %s: cost_gold должен быть в диапазоне 1..2147483647" % banner_id)
	if multi_pull_count < 2 or multi_pull_count > 100:
		return _banner_fail("баннер %s: multi_pull_count должен быть в диапазоне 2..100" % banner_id)
	if multi_pull_cost_gold < 1 or multi_pull_cost_gold > 2147483647:
		return _banner_fail("баннер %s: multi_pull_cost_gold должен быть в диапазоне 1..2147483647" % banner_id)

	var rates_result := _normalize_rarity_rates(source["rarity_rates"], banner_id)
	if not bool(rates_result["ok"]):
		return rates_result
	var rarity_rates: Dictionary = rates_result["rates"]

	var pity_result := _normalize_pity(source["pity"], banner_id, rarity_rates)
	if not bool(pity_result["ok"]):
		return pity_result
	var pity: Dictionary = pity_result["pity"]

	var duplicate_result := _normalize_duplicate_gold(source["duplicate_gold"], banner_id, rarity_rates)
	if not bool(duplicate_result["ok"]):
		return duplicate_result
	var duplicate_gold: Dictionary = duplicate_result["duplicate_gold"]

	var pool_result := _normalize_pool(source["pool"], banner_id, rarity_rates, heroes_index)
	if not bool(pool_result["ok"]):
		return pool_result
	var pool: Array = pool_result["pool"]

	for rarity in rarity_rates.keys():
		if _pool_count_for_rarity(pool, String(rarity)) == 0:
			return _banner_fail("баннер %s: для редкости %s нет героев в пуле" % [banner_id, String(rarity)])
	if int(pity["ssr_pulls"]) > 0 and not _pool_has_rank_at_least(pool, "SSR"):
		return _banner_fail("баннер %s: включён pity SSR, но в пуле нет героев SSR+" % banner_id)
	if int(pity["sr_plus_pulls"]) > 0 and not _pool_has_rank_at_least(pool, "SR"):
		return _banner_fail("баннер %s: включён pity SR+, но в пуле нет героев SR+" % banner_id)

	return {
		"ok": true,
		"error": "",
		"banner": {
			"id": banner_id,
			"name": banner_name,
			"description": String(source["description"]).strip_edges(),
			"cost_gold": cost_gold,
			"multi_pull_count": multi_pull_count,
			"multi_pull_cost_gold": multi_pull_cost_gold,
			"rarity_rates": rarity_rates,
			"pity": pity,
			"duplicate_gold": duplicate_gold,
			"pool": pool
		}
	}

func _normalize_rarity_rates(raw: Variant, banner_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "баннер %s: rarity_rates должен быть объектом" % banner_id, "rates": {}}
	var source: Dictionary = raw
	if source.is_empty():
		return {"ok": false, "error": "баннер %s: rarity_rates пуст" % banner_id, "rates": {}}
	var result := {}
	var total := 0
	for key in source.keys():
		var rarity_key := String(key).strip_edges()
		if not RARITY_ORDER.has(rarity_key):
			return {"ok": false, "error": "баннер %s: неизвестная редкость %s" % [banner_id, rarity_key], "rates": {}}
		if result.has(rarity_key):
			return {"ok": false, "error": "баннер %s: дублирующаяся редкость после нормализации: %s" % [banner_id, rarity_key], "rates": {}}
		if not _is_integral(source[key]):
			return {"ok": false, "error": "баннер %s: rarity_rates.%s должен быть целым" % [banner_id, rarity_key], "rates": {}}
		var weight := int(source[key])
		if weight < 1 or weight > 1000000000:
			return {"ok": false, "error": "баннер %s: rarity_rates.%s должен быть в диапазоне 1..1000000000" % [banner_id, rarity_key], "rates": {}}
		total += weight
		if total > 1000000000:
			return {"ok": false, "error": "баннер %s: сумма rarity_rates слишком велика" % banner_id, "rates": {}}
		result[rarity_key] = weight
	return {"ok": true, "error": "", "rates": result}

func _normalize_pity(raw: Variant, banner_id: String, rarity_rates: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "баннер %s: pity должен быть объектом" % banner_id, "pity": {}}
	var source: Dictionary = raw
	for key in source.keys():
		if String(key) != "sr_plus_pulls" and String(key) != "ssr_pulls":
			return {"ok": false, "error": "баннер %s: неизвестное поле pity.%s" % [banner_id, String(key)], "pity": {}}
	if not source.has("sr_plus_pulls") or not source.has("ssr_pulls"):
		return {"ok": false, "error": "баннер %s: pity требует sr_plus_pulls и ssr_pulls" % banner_id, "pity": {}}
	for field in ["sr_plus_pulls", "ssr_pulls"]:
		if not _is_integral(source[field]):
			return {"ok": false, "error": "баннер %s: pity.%s должен быть целым" % [banner_id, field], "pity": {}}
	var sr_plus_pulls := int(source["sr_plus_pulls"])
	var ssr_pulls := int(source["ssr_pulls"])
	if sr_plus_pulls < 0 or sr_plus_pulls > 100000 or ssr_pulls < 0 or ssr_pulls > 100000:
		return {"ok": false, "error": "баннер %s: значения pity должны быть в диапазоне 0..100000" % banner_id, "pity": {}}
	if sr_plus_pulls > 0 and ssr_pulls > 0 and ssr_pulls < sr_plus_pulls:
		return {"ok": false, "error": "баннер %s: ssr_pulls не может быть меньше sr_plus_pulls" % banner_id, "pity": {}}
	if sr_plus_pulls > 0 and not _rarity_rates_have_rank_at_least(rarity_rates, "SR"):
		return {"ok": false, "error": "баннер %s: pity SR+ включён без положительной ставки SR+" % banner_id, "pity": {}}
	if ssr_pulls > 0 and not _rarity_rates_have_rank_at_least(rarity_rates, "SSR"):
		return {"ok": false, "error": "баннер %s: pity SSR включён без положительной ставки SSR+" % banner_id, "pity": {}}
	return {"ok": true, "error": "", "pity": {"sr_plus_pulls": sr_plus_pulls, "ssr_pulls": ssr_pulls}}

func _normalize_duplicate_gold(raw: Variant, banner_id: String, rarity_rates: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "баннер %s: duplicate_gold должен быть объектом" % banner_id, "duplicate_gold": {}}
	var source: Dictionary = raw
	var result := {}
	for key in source.keys():
		var rarity_key := String(key).strip_edges()
		if not RARITY_ORDER.has(rarity_key):
			return {"ok": false, "error": "баннер %s: duplicate_gold.%s — неизвестная редкость" % [banner_id, rarity_key], "duplicate_gold": {}}
		if result.has(rarity_key):
			return {"ok": false, "error": "баннер %s: duplicate_gold: дублирующаяся редкость после нормализации: %s" % [banner_id, rarity_key], "duplicate_gold": {}}
		if not _is_integral(source[key]):
			return {"ok": false, "error": "баннер %s: duplicate_gold.%s должен быть целым" % [banner_id, rarity_key], "duplicate_gold": {}}
		var amount := int(source[key])
		if amount < 0 or amount > 2147483647:
			return {"ok": false, "error": "баннер %s: duplicate_gold.%s должен быть в диапазоне 0..2147483647" % [banner_id, rarity_key], "duplicate_gold": {}}
		result[rarity_key] = amount
	for rarity in rarity_rates.keys():
		if not result.has(String(rarity)):
			result[String(rarity)] = 0
	return {"ok": true, "error": "", "duplicate_gold": result}

func _normalize_pool(raw: Variant, banner_id: String, rarity_rates: Dictionary, heroes_index: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "баннер %s: pool должен быть массивом" % banner_id, "pool": []}
	var source: Array = raw
	if source.is_empty():
		return {"ok": false, "error": "баннер %s: pool пуст" % banner_id, "pool": []}
	if source.size() > MAX_POOL_SIZE:
		return {"ok": false, "error": "баннер %s: в пуле больше %d героев" % [banner_id, MAX_POOL_SIZE], "pool": []}
	var result: Array = []
	var seen_hero_ids := {}
	for index in range(source.size()):
		var entry_value: Variant = source[index]
		if typeof(entry_value) != TYPE_DICTIONARY:
			return {"ok": false, "error": "баннер %s: pool[%d] должен быть объектом" % [banner_id, index], "pool": []}
		var entry: Dictionary = entry_value
		for key in entry.keys():
			if String(key) != "hero_id" and String(key) != "rarity":
				return {"ok": false, "error": "баннер %s: pool[%d]: неизвестное поле %s" % [banner_id, index, String(key)], "pool": []}
		if not entry.has("hero_id") or not entry.has("rarity"):
			return {"ok": false, "error": "баннер %s: pool[%d] требует hero_id и rarity" % [banner_id, index], "pool": []}
		if typeof(entry["hero_id"]) != TYPE_STRING or String(entry["hero_id"]).strip_edges().is_empty():
			return {"ok": false, "error": "баннер %s: pool[%d].hero_id должен быть непустой строкой" % [banner_id, index], "pool": []}
		if typeof(entry["rarity"]) != TYPE_STRING or String(entry["rarity"]).strip_edges().is_empty():
			return {"ok": false, "error": "баннер %s: pool[%d].rarity должен быть непустой строкой" % [banner_id, index], "pool": []}
		var hero_id := String(entry["hero_id"]).strip_edges()
		var rarity := String(entry["rarity"]).strip_edges()
		if not RARITY_ORDER.has(rarity):
			return {"ok": false, "error": "баннер %s: pool[%d] — неизвестная редкость %s" % [banner_id, index, rarity], "pool": []}
		if not rarity_rates.has(rarity):
			return {"ok": false, "error": "баннер %s: редкость %s из пула отсутствует в rarity_rates" % [banner_id, rarity], "pool": []}
		if seen_hero_ids.has(hero_id):
			return {"ok": false, "error": "баннер %s: герой %s указан в пуле дважды" % [banner_id, hero_id], "pool": []}
		if not heroes_index.has(hero_id):
			return {"ok": false, "error": "баннер %s: неизвестный герой пула %s" % [banner_id, hero_id], "pool": []}
		var template: Dictionary = heroes_index[hero_id]
		var template_rarity := String(template.get("rarity", "")).strip_edges()
		if template_rarity != rarity:
			return {"ok": false, "error": "баннер %s: редкость пула %s (%s) не совпадает с редкостью шаблона (%s)" % [banner_id, hero_id, rarity, template_rarity], "pool": []}
		seen_hero_ids[hero_id] = true
		result.append({"hero_id": hero_id, "rarity": rarity})
	return {"ok": true, "error": "", "pool": result}

func _pool_count_for_rarity(pool: Array, rarity: String) -> int:
	var count := 0
	for entry in pool:
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("rarity", "")) == rarity:
			count += 1
	return count

func _pool_has_rank_at_least(pool: Array, min_rarity: String) -> bool:
	var min_rank := RARITY_ORDER.find(min_rarity)
	if min_rank < 0:
		return false
	for entry in pool:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var rank := RARITY_ORDER.find(String((entry as Dictionary).get("rarity", "")))
		if rank >= min_rank:
			return true
	return false

func _rarity_rates_have_rank_at_least(rarity_rates: Dictionary, min_rarity: String) -> bool:
	var min_rank := RARITY_ORDER.find(min_rarity)
	if min_rank < 0:
		return false
	for rarity in rarity_rates.keys():
		if int(rarity_rates[rarity]) > 0 and RARITY_ORDER.find(String(rarity)) >= min_rank:
			return true
	return false

func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= -2147483648 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _banner_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "banner": {}}

func _fail(message: String) -> Dictionary:
	last_error = message
	push_warning("Gacha content error: %s" % message)
	return {}
