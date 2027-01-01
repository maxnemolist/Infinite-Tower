extends SceneTree

const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const HeroContentLoaderScript = preload("res://scripts/infrastructure/hero_content_loader.gd")

const TEST_DIR := "user://gacha_content_tests"
const TEST_BANNERS_PATH := "user://gacha_content_tests/banners.json"
const TEST_HEROES_PATH := "user://gacha_content_tests/heroes.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nGachaContentLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _run_tests() -> void:
	_test_real_content()
	_test_missing_and_invalid_files()
	_test_banner_invalid_cases()
	_test_hero_template_cases()
	_test_hero_template_limit()

func _real_banner() -> Dictionary:
	var text := FileAccess.get_file_as_string("res://data/gacha_banners.json")
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var banners: Variant = (parsed as Dictionary).get("banners", [])
	if typeof(banners) != TYPE_ARRAY or (banners as Array).is_empty():
		return {}
	var first: Variant = (banners as Array)[0]
	return (first as Dictionary).duplicate(true) if typeof(first) == TYPE_DICTIONARY else {}

func _real_hero_template() -> Dictionary:
	var text := FileAccess.get_file_as_string("res://data/gacha_heroes.json")
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var heroes: Variant = (parsed as Dictionary).get("heroes", [])
	if typeof(heroes) != TYPE_ARRAY or (heroes as Array).is_empty():
		return {}
	var first: Variant = (heroes as Array)[0]
	return (first as Dictionary).duplicate(true) if typeof(first) == TYPE_DICTIONARY else {}

func _write_json(path: String, payload: Variant) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _load_with_banner(banner_payload: Variant) -> Dictionary:
	if not _write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": [banner_payload]}):
		return {"__write_failed__": true}
	var loader = GachaContentLoader.new()
	return loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)

func _test_real_content() -> void:
	var loader = GachaContentLoader.new()
	var content: Dictionary = loader.load_content()
	_check(not content.is_empty() and loader.last_error.is_empty(), "real: content loads without error")
	if content.is_empty():
		return
	var banners: Array = content.get("banners", [])
	_check(banners.size() == 2, "real: two banners (heroes + civilians)")
	if banners.size() == 2:
		var banner: Dictionary = banners[0]
		_check(String(banner.get("id", "")) == "banner_tower_call", "real: banner id")
		_check(String(banner.get("category", "")) == "hero", "real: hero banner category")
		_check(String(banner.get("pity_rarity", "")) == "SR", "real: hero banner pity rarity SR")
		_check(String(banner.get("name", "")) == "Зов Башни", "real: banner name")
		_check(int(banner.get("cost_gold", 0)) == 100, "real: single cost 100")
		_check(int(banner.get("multi_pull_count", 0)) == 10, "real: multi count 10")
		_check(int(banner.get("multi_pull_cost_gold", 0)) == 900, "real: multi cost 900")
		var rates: Dictionary = banner.get("rarity_rates", {})
		_check(int(rates.get("N", 0)) == 50 and int(rates.get("R", 0)) == 35 and int(rates.get("SR", 0)) == 12 and int(rates.get("SSR", 0)) == 3, "real: rarity rates 50/35/12/3")
		var pity: Dictionary = banner.get("pity", {})
		_check(int(pity.get("sr_plus_pulls", 0)) == 10 and int(pity.get("ssr_pulls", 0)) == 80, "real: pity 10/80")
		var duplicate_gold: Dictionary = banner.get("duplicate_gold", {})
		_check(int(duplicate_gold.get("N", -1)) == 10 and int(duplicate_gold.get("R", -1)) == 25 and int(duplicate_gold.get("SR", -1)) == 75 and int(duplicate_gold.get("SSR", -1)) == 250, "real: duplicate gold by rarity")
		var pool: Array = banner.get("pool", [])
		_check(pool.size() == 24, "real: twenty-four pool entries (9 base + 15 homebrew)")
		var pool_ids := {}
		for entry in pool:
			pool_ids[String((entry as Dictionary).get("hero_id", ""))] = true
		for hero_id in ["g101", "g102", "g103", "g104", "g105", "g106", "g107", "g108", "g109", "g110", "g111", "g112", "g113", "g114", "g115", "g116", "g117", "g118", "g119"]:
			_check(pool_ids.has(hero_id), "real: hero %s is in pool" % hero_id)
		_check(pool_ids.has("h001") and pool_ids.has("h002") and pool_ids.has("h003") and pool_ids.has("h004") and pool_ids.has("h005"), "real: existing heroes are in pool")
		var civilian: Dictionary = banners[1]
		_check(String(civilian.get("id", "")) == "banner_foothold_call", "real: civilian banner id")
		_check(String(civilian.get("category", "")) == "civilian", "real: civilian banner category")
		_check(String(civilian.get("pity_rarity", "")) == "R", "real: civilian pity rarity R")
		_check(int(civilian.get("cost_gold", 0)) == 50, "real: civilian single cost 50")
		_check(int(civilian.get("multi_pull_count", 0)) == 10 and int(civilian.get("multi_pull_cost_gold", 0)) == 450, "real: civilian multi 10/450")
		var civilian_rates: Dictionary = civilian.get("rarity_rates", {})
		_check(int(civilian_rates.get("N", 0)) == 70 and int(civilian_rates.get("R", 0)) == 30 and civilian_rates.size() == 2, "real: civilian rates 70/30")
		var civilian_pity: Dictionary = civilian.get("pity", {})
		_check(int(civilian_pity.get("sr_plus_pulls", 0)) == 10 and int(civilian_pity.get("ssr_pulls", -1)) == 0, "real: civilian pity 10/0")
		var civilian_dup: Dictionary = civilian.get("duplicate_gold", {})
		_check(int(civilian_dup.get("N", -1)) == 5 and int(civilian_dup.get("R", -1)) == 10, "real: civilian duplicate gold 5/10")
		var civilian_pool: Array = civilian.get("pool", [])
		_check(civilian_pool.size() == 6, "real: six profession pool entries")
		var profession_ids := {}
		for entry in civilian_pool:
			_check(not (entry as Dictionary).has("hero_id"), "real: civilian pool has no hero_id")
			profession_ids[String((entry as Dictionary).get("profession_id", ""))] = true
		for profession_id in ["prof_cook", "prof_carpenter", "prof_merchant", "prof_storyteller", "prof_blacksmith", "prof_herbalist"]:
			_check(profession_ids.has(profession_id), "real: civilian pool has %s" % profession_id)
		var professions: Dictionary = content.get("professions", {})
		_check(professions.size() == 6, "real: professions index loaded")
	var heroes: Dictionary = content.get("heroes", {})
	_check(heroes.size() == 24, "real: 24 hero templates (5 base + 19 gacha)")
	for hero_id in ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104", "g105", "g106", "g107", "g108", "g109", "g110", "g111", "g112", "g113", "g114", "g115", "g116", "g117", "g118", "g119"]:
		_check(heroes.has(hero_id), "real: template %s present" % hero_id)
	if heroes.has("g104"):
		var ssr: Dictionary = heroes["g104"]
		_check(String(ssr.get("rarity", "")) == "SSR" and String(ssr.get("name", "")) == "Вейла", "real: SSR template normalized")
		_check(typeof(ssr.get("life", null)) == TYPE_DICTIONARY and typeof(ssr.get("rpg", null)) == TYPE_DICTIONARY, "real: template has life and rpg")
		_check((ssr.get("life", {}) as Dictionary).has("memories") and (ssr.get("life", {}) as Dictionary).has("relationships"), "real: template life normalized with defaults")
	if heroes.has("g110"):
		var hb_ssr: Dictionary = heroes["g110"]
		_check(String(hb_ssr.get("rarity", "")) == "SSR" and String(hb_ssr.get("class", "")) == "Магус", "real: homebrew SSR template normalized")
		_check(String(((hb_ssr.get("rpg", {}) as Dictionary).get("class_id", ""))) == "class_magus", "real: homebrew template rpg class id")
	var homebrew_heroes := {
		"g105": "class_alchemist", "g106": "class_blood_hunter", "g107": "class_shaman",
		"g108": "class_warlord", "g109": "class_stargazer", "g110": "class_magus",
		"g111": "class_mystic", "g112": "class_jaeger", "g113": "class_runekeeper",
		"g114": "class_savant", "g115": "class_alternate_barbarian",
		"g116": "class_alternate_fighter", "g117": "class_alternate_monk",
		"g118": "class_alternate_rogue", "g119": "class_the_lingering_soul",
	}
	for hero_id in homebrew_heroes.keys():
		if heroes.has(hero_id):
			var hb_hero: Dictionary = heroes[hero_id]
			var hb_rpg: Dictionary = hb_hero.get("rpg", {})
			_check(String(hb_rpg.get("class_id", "")) == String(homebrew_heroes[hero_id]), "real: %s homebrew class id" % hero_id)
			_check(not (hb_rpg.get("abilities", []) as Array).is_empty(), "real: %s homebrew abilities present" % hero_id)

func _test_missing_and_invalid_files() -> void:
	var loader = GachaContentLoader.new()
	var missing: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", "user://gacha_content_tests/missing.json")
	_check(missing.is_empty() and not loader.last_error.is_empty(), "missing banners: error reported")
	_check(loader.last_error.contains("не найден"), "missing banners: error mentions missing file")
	var bad_json_path := TEST_BANNERS_PATH
	var file := FileAccess.open(bad_json_path, FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	var bad_json: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", bad_json_path)
	_check(bad_json.is_empty() and loader.last_error.contains("JSON"), "bad json: error mentions JSON")
	_write_json(TEST_BANNERS_PATH, [])
	var not_object: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(not_object.is_empty() and loader.last_error.contains("объектом"), "root not object: rejected")
	_write_json(TEST_BANNERS_PATH, {"schema_version": 2, "banners": [_real_banner()]})
	var wrong_schema: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(wrong_schema.is_empty() and loader.last_error.contains("schema_version"), "wrong schema: rejected")
	_write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": []})
	var empty_banners: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(empty_banners.is_empty() and loader.last_error.contains("пуст"), "empty banners: rejected")
	var many_banners: Array = []
	for i in range(GachaContentLoader.MAX_BANNERS + 1):
		var banner := _real_banner()
		banner["id"] = "banner_%d" % i
		many_banners.append(banner)
	_write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": many_banners})
	var too_many: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(too_many.is_empty() and loader.last_error.contains("больше"), "too many banners: rejected")
	var dup_banner_a := _real_banner()
	var dup_banner_b := _real_banner()
	_write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": [dup_banner_a, dup_banner_b]})
	var duplicate_banners: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(duplicate_banners.is_empty() and loader.last_error.contains("дублирующийся"), "duplicate banner id: rejected")
	var bad_base: Dictionary = loader.load_content("user://gacha_content_tests/no_base.json", "res://data/gacha_heroes.json", "res://data/gacha_banners.json")
	_check(bad_base.is_empty() and loader.last_error.contains("стартового отряда"), "missing base heroes: rejected")
	var bad_templates: Dictionary = loader.load_content("res://data/heroes.json", "user://gacha_content_tests/no_templates.json", "res://data/gacha_banners.json")
	_check(bad_templates.is_empty() and loader.last_error.contains("шаблоны"), "missing hero templates: rejected")

func _expect_banner_invalid(banner: Variant, label: String, expected_error_fragment: String = "") -> void:
	if not _write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": [banner]}):
		_check(false, "invalid (%s): fixture written" % label)
		return
	var loader = GachaContentLoader.new()
	var rejected: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TEST_BANNERS_PATH)
	_check(rejected.is_empty(), "invalid (%s): rejected" % label)
	if expected_error_fragment.is_empty():
		return
	_check(loader.last_error.contains(expected_error_fragment), "invalid (%s): error mentions '%s' (got: %s)" % [label, expected_error_fragment, loader.last_error])

func _test_banner_invalid_cases() -> void:
	var base := _real_banner()
	_expect_banner_invalid("not object", "banner not object", "объектом")
	var unknown_field := base.duplicate(true)
	unknown_field["extra"] = true
	_expect_banner_invalid(unknown_field, "unknown field", "неизвестное поле")
	var missing_field := base.duplicate(true)
	missing_field.erase("pool")
	_expect_banner_invalid(missing_field, "missing pool", "отсутствует поле pool")
	for field in ["id", "name"]:
		var empty_string := base.duplicate(true)
		empty_string[field] = "  "
		_expect_banner_invalid(empty_string, "empty %s" % field, "непустой строкой")
	var bad_description := base.duplicate(true)
	bad_description["description"] = 5
	_expect_banner_invalid(bad_description, "description not string", "строкой")
	for field in ["cost_gold", "multi_pull_count", "multi_pull_cost_gold"]:
		var bad_value := base.duplicate(true)
		bad_value[field] = "10"
		_expect_banner_invalid(bad_value, "%s string" % field, "целым")
		var fractional := base.duplicate(true)
		fractional[field] = 1.5
		_expect_banner_invalid(fractional, "%s fractional" % field, "целым")
	var zero_cost := base.duplicate(true)
	zero_cost["cost_gold"] = 0
	_expect_banner_invalid(zero_cost, "zero cost", "cost_gold")
	var huge_cost := base.duplicate(true)
	huge_cost["cost_gold"] = 2147483648
	_expect_banner_invalid(huge_cost, "huge cost", "cost_gold")
	var low_multi := base.duplicate(true)
	low_multi["multi_pull_count"] = 1
	_expect_banner_invalid(low_multi, "multi count 1", "multi_pull_count")
	var high_multi := base.duplicate(true)
	high_multi["multi_pull_count"] = 101
	_expect_banner_invalid(high_multi, "multi count 101", "multi_pull_count")
	var bad_rates_type := base.duplicate(true)
	bad_rates_type["rarity_rates"] = []
	_expect_banner_invalid(bad_rates_type, "rates not object", "rarity_rates")
	var empty_rates := base.duplicate(true)
	empty_rates["rarity_rates"] = {}
	_expect_banner_invalid(empty_rates, "empty rates", "rarity_rates")
	var unknown_rarity := base.duplicate(true)
	unknown_rarity["rarity_rates"] = {"N": 50, "MYTHIC": 50}
	_expect_banner_invalid(unknown_rarity, "unknown rarity", "неизвестная редкость")
	var zero_rate := base.duplicate(true)
	zero_rate["rarity_rates"] = {"N": 100, "R": 0}
	_expect_banner_invalid(zero_rate, "zero rate", "rarity_rates.R")
	var fractional_rate := base.duplicate(true)
	fractional_rate["rarity_rates"] = {"N": 99.5}
	_expect_banner_invalid(fractional_rate, "fractional rate", "целым")
	var collision_rate := base.duplicate(true)
	collision_rate["rarity_rates"] = {"N": 50, " N ": 50}
	_expect_banner_invalid(collision_rate, "rate key collision after trim", "дублирующаяся редкость")
	var collision_dup := base.duplicate(true)
	collision_dup["duplicate_gold"] = {"N": 10, " N ": 20}
	_expect_banner_invalid(collision_dup, "duplicate_gold key collision after trim", "дублирующаяся редкость")
	var missing_pool_rarity := base.duplicate(true)
	missing_pool_rarity["rarity_rates"] = {"N": 50, "R": 50, "UR": 1}
	missing_pool_rarity["pool"] = [
		{"hero_id": "g101", "rarity": "N"},
		{"hero_id": "h001", "rarity": "R"}
	]
	_expect_banner_invalid(missing_pool_rarity, "rate rarity without pool", "нет героев в пуле")
	var bad_pity_type := base.duplicate(true)
	bad_pity_type["pity"] = []
	_expect_banner_invalid(bad_pity_type, "pity not object", "pity")
	var pity_unknown := base.duplicate(true)
	pity_unknown["pity"] = {"sr_plus_pulls": 10, "ssr_pulls": 80, "extra": 1}
	_expect_banner_invalid(pity_unknown, "pity unknown field", "pity.extra")
	var pity_missing := base.duplicate(true)
	pity_missing["pity"] = {"sr_plus_pulls": 10}
	_expect_banner_invalid(pity_missing, "pity missing key", "ssr_pulls")
	var pity_negative := base.duplicate(true)
	pity_negative["pity"] = {"sr_plus_pulls": -1, "ssr_pulls": 80}
	_expect_banner_invalid(pity_negative, "pity negative", "pity")
	var pity_order := base.duplicate(true)
	pity_order["pity"] = {"sr_plus_pulls": 20, "ssr_pulls": 10}
	_expect_banner_invalid(pity_order, "pity order", "ssr_pulls")
	var pity_no_ssr := base.duplicate(true)
	pity_no_ssr["rarity_rates"] = {"N": 50, "R": 50}
	pity_no_ssr["pity"] = {"sr_plus_pulls": 0, "ssr_pulls": 10}
	pity_no_ssr["pool"] = [
		{"hero_id": "g101", "rarity": "N"},
		{"hero_id": "h001", "rarity": "R"}
	]
	_expect_banner_invalid(pity_no_ssr, "pity ssr without ssr rate", "pity SSR")
	var bad_dup_type := base.duplicate(true)
	bad_dup_type["duplicate_gold"] = []
	_expect_banner_invalid(bad_dup_type, "duplicate_gold not object", "duplicate_gold")
	var bad_dup_key := base.duplicate(true)
	bad_dup_key["duplicate_gold"] = {"N": 10, "MYTHIC": 10}
	_expect_banner_invalid(bad_dup_key, "duplicate_gold unknown rarity", "неизвестная редкость")
	var negative_dup := base.duplicate(true)
	negative_dup["duplicate_gold"]["N"] = -1
	_expect_banner_invalid(negative_dup, "duplicate_gold negative", "duplicate_gold.N")
	var bad_pool_type := base.duplicate(true)
	bad_pool_type["pool"] = {}
	_expect_banner_invalid(bad_pool_type, "pool not array", "pool")
	var empty_pool := base.duplicate(true)
	empty_pool["pool"] = []
	_expect_banner_invalid(empty_pool, "empty pool", "pool пуст")
	var pool_item_not_object := base.duplicate(true)
	pool_item_not_object["pool"] = ["g101"]
	_expect_banner_invalid(pool_item_not_object, "pool item not object", "pool[0]")
	var pool_item_unknown_field := base.duplicate(true)
	pool_item_unknown_field["pool"][0]["weight"] = 5
	_expect_banner_invalid(pool_item_unknown_field, "pool item unknown field", "неизвестное поле")
	var pool_item_missing = base.duplicate(true)
	pool_item_missing["pool"] = [{"hero_id": "g101"}]
	_expect_banner_invalid(pool_item_missing, "pool item missing rarity", "hero_id и rarity")
	var pool_unknown_hero := base.duplicate(true)
	pool_unknown_hero["pool"][0]["hero_id"] = "nope"
	_expect_banner_invalid(pool_unknown_hero, "pool unknown hero", "неизвестный герой")
	var pool_rarity_mismatch := base.duplicate(true)
	pool_rarity_mismatch["pool"][0]["rarity"] = "R"
	_expect_banner_invalid(pool_rarity_mismatch, "pool rarity mismatch", "не совпадает")
	var pool_rarity_not_in_rates := base.duplicate(true)
	pool_rarity_not_in_rates["rarity_rates"].erase("N")
	pool_rarity_not_in_rates["pool"] = [
		{"hero_id": "h001", "rarity": "R"},
		{"hero_id": "h003", "rarity": "SR"},
		{"hero_id": "g104", "rarity": "SSR"},
		{"hero_id": "g101", "rarity": "N"}
	]
	_expect_banner_invalid(pool_rarity_not_in_rates, "pool rarity absent from rates", "отсутствует в rarity_rates")
	var pool_duplicate_hero := base.duplicate(true)
	pool_duplicate_hero["pool"].append({"hero_id": "g101", "rarity": "N"})
	_expect_banner_invalid(pool_duplicate_hero, "pool duplicate hero", "дважды")
	var too_big_pool := base.duplicate(true)
	too_big_pool["pool"] = []
	for i in range(GachaContentLoader.MAX_POOL_SIZE + 1):
		too_big_pool["pool"].append({"hero_id": "h001", "rarity": "R"})
	_expect_banner_invalid(too_big_pool, "pool too big", "больше")
	# Отсутствующее значение по умолчанию для duplicate_gold добирается нулём.
	var no_dup_gold := base.duplicate(true)
	no_dup_gold["duplicate_gold"] = {"SSR": 250}
	var defaults_result := _load_with_banner(no_dup_gold)
	_check(not defaults_result.is_empty(), "duplicate_gold: missing rarities defaulted")
	if not defaults_result.is_empty():
		var banner: Dictionary = (defaults_result.get("banners", []) as Array)[0]
		var dup_map: Dictionary = banner.get("duplicate_gold", {})
		_check(int(dup_map.get("N", -1)) == 0 and int(dup_map.get("R", -1)) == 0 and int(dup_map.get("SR", -1)) == 0 and int(dup_map.get("SSR", -1)) == 250, "duplicate_gold: missing entries normalized to 0")

func _test_hero_template_cases() -> void:
	var base := _real_banner()
	var loader = GachaContentLoader.new()
	# Пересечение id шаблона со стартовым отрядом.
	var colliding_hero := _real_hero_template()
	colliding_hero["id"] = "h001"
	_write_json(TEST_HEROES_PATH, {"schema_version": 1, "heroes": [colliding_hero]})
	_write_json(TEST_BANNERS_PATH, {"schema_version": 1, "banners": [base]})
	var collision: Dictionary = loader.load_content("res://data/heroes.json", TEST_HEROES_PATH, TEST_BANNERS_PATH)
	_check(collision.is_empty() and loader.last_error.contains("пересекается"), "templates: id collision with base hero rejected")
	# Некорректный шаблон (отсутствует rpg -> каталоги всё ещё валидны, но пул
	# ссылается на g101, которого нет в загруженном файле).
	var other_hero := _real_hero_template()
	other_hero["id"] = "g999"
	_write_json(TEST_HEROES_PATH, {"schema_version": 1, "heroes": [other_hero]})
	var missing_pool_ref: Dictionary = loader.load_content("res://data/heroes.json", TEST_HEROES_PATH, TEST_BANNERS_PATH)
	_check(missing_pool_ref.is_empty() and loader.last_error.contains("неизвестный герой"), "templates: pool reference requires loaded template")
	# Некорректные данные героя (life) отклоняются HeroContentLoader.
	var bad_hero := _real_hero_template()
	bad_hero["life"] = {"state": {"mood": 500}}
	_write_json(TEST_HEROES_PATH, {"schema_version": 1, "heroes": [bad_hero]})
	var bad_life: Dictionary = loader.load_content("res://data/heroes.json", TEST_HEROES_PATH, TEST_BANNERS_PATH)
	_check(bad_life.is_empty() and loader.last_error.contains("шаблоны"), "templates: invalid hero life rejected")

func _test_hero_template_limit() -> void:
	var hero_loader = HeroContentLoaderScript.new()
	var template := _real_hero_template()
	var six: Array = []
	for i in range(6):
		var hero := template.duplicate(true)
		hero["id"] = "gt%02d" % i
		hero["name"] = "Шаблон %d" % i
		six.append(hero)
	_write_json(TEST_HEROES_PATH, {"schema_version": 1, "heroes": six})
	var six_loaded: Array = hero_loader.load_hero_templates(TEST_HEROES_PATH)
	_check(six_loaded.size() == 6 and hero_loader.last_error.is_empty(), "templates: six templates accepted (party limit 5 not applied)")
	var too_many: Array = []
	for i in range(HeroContentLoaderScript.MAX_TEMPLATE_COUNT + 1):
		var hero := template.duplicate(true)
		hero["id"] = "gt%03d" % i
		hero["name"] = "Шаблон %d" % i
		too_many.append(hero)
	_write_json(TEST_HEROES_PATH, {"schema_version": 1, "heroes": too_many})
	var rejected: Array = hero_loader.load_hero_templates(TEST_HEROES_PATH)
	_check(rejected.is_empty() and hero_loader.last_error.contains("больше"), "templates: more than MAX_TEMPLATE_COUNT rejected")