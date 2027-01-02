extends SceneTree
## Этап N3a: искры развития персонажей (character_sparks).
## Проверяет: доменный SparkService (накопление/трата/лимиты/валидация/без
## мутации входа), вложение искр бойца через RpgProgressionService (XP/уровень),
## отказы (нехватка искр, герой не найден, нет каталогов), сохранение v3
## (секция zov.sparks), строгую валидацию сейва, отображение для не-бойцов.

const SparkService = preload("res://scripts/domain/summon/spark_service.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://hero_sparks_tests"
const SAVE_PATH := "user://hero_sparks_tests/save.json"
const FRESH_PATH := "user://hero_sparks_tests/new_game.json"

var _passed := 0
var _failed := 0

class BrokenRpgLoader:
	extends RefCounted
	var last_error := "broken rpg"
	func load_all(_base_dir: String = "") -> Dictionary:
		return {}

class BrokenZovLoader:
	extends RefCounted
	var last_error := "broken zov economy"
	func load_economy(_path: String = "") -> Dictionary:
		return {}

func _init() -> void:
	_run_tests()
	print("\nHero sparks tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _new_session(path: String = ""):
	var GameSessionScript = load("res://scripts/application/game_session.gd")
	if path.is_empty():
		path = FRESH_PATH
	var session = GameSessionScript.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	return session

func _run_tests() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_service_pure()
	_test_service_validation()
	_test_session_invest()
	_test_session_failures()
	_test_reserve_hero_invest()
	_test_authored_citizen_hero_spark_key()
	_test_non_fighter_sparks_view()
	_test_save_and_validation()
	_cleanup()

func _test_service_pure() -> void:
	var service = SparkService.new()
	_check(service.default_state().is_empty(), "service: default state empty")
	var empty: Dictionary = service.normalize_state(null)
	_check(empty.is_empty(), "service: normalize null -> empty")
	_check(service.get_count({}, "g101") == 0, "service: missing character count 0")
	var added: Dictionary = service.add({}, "g101", 5)
	_check(bool(added.get("ok", false)) and int(added.get("count", 0)) == 5 and int((added.get("sparks", {}) as Dictionary).get("g101", 0)) == 5, "service: add creates entry")
	var source := {"g101": 5}
	var added_again: Dictionary = service.add(source, "g101", 10)
	_check(bool(added_again.get("ok", false)) and int(added_again.get("count", 0)) == 15, "service: add accumulates")
	_check(int(source.get("g101", 0)) == 5, "service: input not mutated by add")
	var spent: Dictionary = service.spend(added_again["sparks"], "g101", 15)
	_check(bool(spent.get("ok", false)) and int(spent.get("count", -1)) == 0 and (spent.get("sparks", {}) as Dictionary).is_empty(), "service: spend to zero removes entry")
	var too_much: Dictionary = service.spend({"g101": 3}, "g101", 4)
	_check(not bool(too_much.get("ok", true)) and String(too_much.get("error", "")) != "" and int((too_much.get("sparks", {}) as Dictionary).get("g101", 0)) == 3, "service: insufficient sparks rejected without mutation")
	_check(not bool(service.add({}, "g101", 0).get("ok", true)), "service: add zero rejected")
	_check(not bool(service.add({}, "g101", -5).get("ok", true)), "service: add negative rejected")
	_check(not bool(service.spend({"g101": 5}, "g101", 0).get("ok", true)), "service: spend zero rejected")
	_check(not bool(service.add({}, "Bad-Id", 1).get("ok", true)), "service: invalid id rejected")
	_check(not bool(service.spend({"g101": 5}, "missing", 1).get("ok", true)), "service: spend unknown character rejected")
	# Лимит на персонажа.
	var near_max: Dictionary = service.add({"g101": 999995}, "g101", 5)
	_check(bool(near_max.get("ok", false)) and int(near_max.get("count", 0)) == 1000000, "service: add up to MAX_SPARKS allowed")
	var over_max: Dictionary = service.add({"g101": 1000000}, "g101", 1)
	_check(not bool(over_max.get("ok", true)) and String(over_max.get("error", "")) != "" and int((over_max.get("sparks", {}) as Dictionary).get("g101", 0)) == 1000000, "service: over MAX_SPARKS rejected atomically")
	# Лимит числа ключей.
	var many := {}
	for i in range(512):
		many["char_%d" % i] = 1
	_check(bool(service.add(many, "char_512", 1).get("ok", false)) == false, "service: 513th key rejected")
	var near_many := {}
	for i in range(511):
		near_many["char_%d" % i] = 1
	var extra: Dictionary = service.add(near_many, "char_511", 1)
	_check(bool(extra.get("ok", false)) and (extra.get("sparks", {}) as Dictionary).size() == 512, "service: 512 keys allowed")
	# Нормализация мягкая: мусор отбрасывается.
	var normalized: Dictionary = service.normalize_state({"g101": 5, "Bad-Id": 3, "zero": 0, "neg": -1, "big": 9999999, "str": "5"})
	_check(int(normalized.get("g101", 0)) == 5 and int(normalized.get("big", 0)) == 1000000 and not normalized.has("Bad-Id") and not normalized.has("zero") and not normalized.has("neg") and not normalized.has("str"), "service: normalize filters invalid entries (%s)" % str(normalized))

func _test_service_validation() -> void:
	var service = SparkService.new()
	_check(bool(service.validate_state({}).get("ok", false)), "validate: empty map ok")
	_check(bool(service.validate_state({"g101": 0}).get("ok", false)), "validate: zero value allowed (normalized away)")
	var ok_result: Dictionary = service.validate_state({"g101": 15, "cit_marfa": 5})
	_check(bool(ok_result.get("ok", false)) and int((ok_result.get("sparks", {}) as Dictionary).get("g101", 0)) == 15, "validate: valid entries kept")
	_check(not bool(service.validate_state([]).get("ok", true)), "validate: non-dict rejected")
	_check(not bool(service.validate_state({"Bad-Id": 1}).get("ok", true)), "validate: bad id rejected")
	_check(not bool(service.validate_state({"g101": -1}).get("ok", true)), "validate: negative rejected")
	_check(not bool(service.validate_state({"g101": 1000001}).get("ok", true)), "validate: above max rejected")
	_check(not bool(service.validate_state({"g101": 1.5}).get("ok", true)), "validate: fractional rejected")
	_check(not bool(service.validate_state({"g101": "5"}).get("ok", true)), "validate: string value rejected")

func _test_session_invest() -> void:
	var session = _new_session()
	session.tutorial_done = true
	session.solo_start = false
	_check(session.get_spark_invest_cost() == 5 and session.get_spark_invest_xp() == 60, "session: spark invest config 5 -> 60 xp")
	# Стартовый Магнус: искры копятся по id героя.
	session.character_sparks = {"magnus": 12}
	var hero_before: Dictionary = session.heroes[0].duplicate(true)
	var xp_before := int(hero_before.get("xp", 0))
	var level_before := int(hero_before.get("level", 1))
	var invested: Dictionary = session.invest_character_sparks("magnus")
	_check(bool(invested.get("ok", false)) and int(invested.get("sparks_cost", 0)) == 5 and int(invested.get("xp_gained", 0)) == 60, "invest: ok with cost 5 and +60 xp (%s)" % String(invested.get("reason", "")))
	_check(session.get_character_spark_count("magnus") == 7 and int(invested.get("sparks_after", -1)) == 7, "invest: sparks 12 -> 7")
	_check(int(session.heroes[0].get("xp", -1)) == int(invested.get("xp_after", -2)) and int(session.heroes[0].get("xp", -1)) > xp_before, "invest: hero xp increased (%d -> %d)" % [xp_before, int(session.heroes[0].get("xp", 0))])
	_check(int(invested.get("xp_before", -1)) == xp_before and int(invested.get("xp_after", -1)) == xp_before + 60, "invest: xp gain applied exactly")
	_check(int(invested.get("level_before", -1)) == level_before and int(session.heroes[0].get("level", 0)) == int(invested.get("level_after", -1)), "invest: level fields consistent")
	_check(int(invested.get("level_after", 0)) >= level_before, "invest: level never decreases")
	# Повторное вложение: 7 -> 2.
	var second: Dictionary = session.invest_character_sparks("magnus")
	_check(bool(second.get("ok", false)) and session.get_character_spark_count("magnus") == 2, "invest: second investment leaves 2 sparks")
	# Много вложений: уровень растёт при достаточном XP (5 искр × N).
	session.character_sparks = {"magnus": 500}
	var level_start := int(session.heroes[0].get("level", 1))
	var level_grew := false
	for i in range(40):
		var step: Dictionary = session.invest_character_sparks("magnus")
		if not bool(step.get("ok", false)):
			break
		if int(step.get("level_after", 1)) > level_start:
			level_grew = true
	_check(session.get_character_spark_count("magnus") == 300, "invest: 500 - 40*5 = 300 sparks remain (%d)" % session.get_character_spark_count("magnus"))
	_check(level_grew and int(session.heroes[0].get("level", 1)) > level_start, "invest: repeated investments level up the hero (%d -> %d)" % [level_start, int(session.heroes[0].get("level", 1))])
	# Отображение: список накопленных искр.
	session.character_sparks["cit_marfa"] = 9
	var view: Dictionary = session.get_character_sparks_view()
	_check(int(view.get("total", 0)) == 309, "sparks view: total 309 (%d)" % int(view.get("total", 0)))
	var items: Array = view.get("items", [])
	var found_marfa := false
	for raw_item in items:
		var item: Dictionary = raw_item
		if String(item.get("character_id", "")) == "cit_marfa":
			found_marfa = int(item.get("sparks", 0)) == 9 and not String(item.get("name", "")).is_empty()
	_check(found_marfa, "sparks view: citizen sparks listed with name/amount")

func _test_session_failures() -> void:
	var session = _new_session()
	session.tutorial_done = true
	session.solo_start = false
	session.character_sparks = {"magnus": 3}
	var xp_before := int(session.heroes[0].get("xp", 0))
	var weak: Dictionary = session.invest_character_sparks("magnus")
	_check(String(weak.get("reason", "")) == "not_enough_sparks" and session.get_character_spark_count("magnus") == 3 and int(session.heroes[0].get("xp", 0)) == xp_before, "invest: not_enough_sparks leaves hero unchanged")
	var unknown: Dictionary = session.invest_character_sparks("ghost_hero")
	_check(String(unknown.get("reason", "")) == "hero_not_found", "invest: unknown hero rejected")
	var empty_id: Dictionary = session.invest_character_sparks("  ")
	_check(String(empty_id.get("reason", "")) == "hero_not_found", "invest: empty hero id rejected")
	# Не-боец (искра есть у гражданина, но не у героя ростера): вложение по id жителя недоступно.
	var resident_attempt: Dictionary = session.invest_character_sparks("cit_marfa")
	_check(String(resident_attempt.get("reason", "")) == "hero_not_found", "invest: non-fighter sparks cannot be invested as hero")
	# Нет каталогов RPG — отказ без списания искр.
	session.character_sparks = {"magnus": 10}
	var registry = session.content_registry
	registry.reset_legacy("rpg_catalogs")
	registry.set_legacy_loader("rpg_catalogs", BrokenRpgLoader.new())
	var no_catalogs: Dictionary = session.invest_character_sparks("magnus")
	_check(String(no_catalogs.get("reason", "")) == "catalogs_unavailable" and session.get_character_spark_count("magnus") == 10, "invest: missing catalogs rejected atomically (%s)" % String(no_catalogs.get("reason", "")))
	# Экономика недоступна → отказ без списания искр.
	registry.set_legacy_loader("zov_economy", BrokenZovLoader.new())
	var no_economy: Dictionary = session.invest_character_sparks("magnus")
	_check(String(no_economy.get("reason", "")) == "economy_unavailable" and session.get_character_spark_count("magnus") == 10, "invest: missing economy rejected atomically (%s)" % String(no_economy.get("reason", "")))

func _test_reserve_hero_invest() -> void:
	var session = _new_session()
	session.tutorial_done = true
	session.solo_start = false
	# Второй герой в резерве (копия стартового с новым id).
	var reserve_hero: Dictionary = session.heroes[0].duplicate(true)
	reserve_hero["id"] = "hero_reserve_test"
	reserve_hero["name"] = "Резервист"
	reserve_hero["xp"] = 0
	session.reserve.append(reserve_hero)
	session.character_sparks = {"hero_reserve_test": 5}
	var invested: Dictionary = session.invest_character_sparks("hero_reserve_test")
	_check(bool(invested.get("ok", false)) and int(invested.get("sparks_after", -1)) == 0, "invest: reserve hero can invest sparks (%s)" % String(invested.get("reason", "")))
	_check(int(session.reserve[0].get("xp", 0)) == 60 and int(session.reserve[0].get("level", 0)) == int(invested.get("level_after", -1)), "invest: reserve hero record updated")
	_check(int(session.heroes[0].get("xp", 0)) == 0, "invest: party hero untouched")

## Аудит H2: искры обученного авторского не-бойца живут на id шаблона `cit_*`
## (как их начисляют дубликаты) и вкладываются через id героя ростера.
func _test_authored_citizen_hero_spark_key() -> void:
	var session = _new_session()
	session.tutorial_done = true
	session.solo_start = false
	var trained_hero: Dictionary = session.heroes[0].duplicate(true)
	trained_hero["id"] = "hero_trained_citizen"
	trained_hero["name"] = "Лука"
	trained_hero["xp"] = 0
	trained_hero["authored_citizen"] = "cit_luka"
	trained_hero["content_source"] = "authored_citizen"
	session.reserve.append(trained_hero)
	session.character_sparks = {"cit_luka": 10}
	_check(session.get_character_spark_key("hero_trained_citizen") == "cit_luka", "spark key: trained authored hero resolves to template id")
	_check(session.get_character_spark_key("magnus") == "magnus" and session.get_character_spark_key("cit_luka") == "cit_luka", "spark key: normal hero/template ids unchanged")
	_check(session.get_character_spark_count(session.get_character_spark_key("hero_trained_citizen")) == 10, "spark key: count resolves to template sparks")
	var view: Dictionary = session.get_character_sparks_view()
	var listed_name := ""
	for raw_item in (view.get("items", []) as Array):
		if typeof(raw_item) == TYPE_DICTIONARY and String((raw_item as Dictionary).get("character_id", "")) == "cit_luka":
			listed_name = String((raw_item as Dictionary).get("name", ""))
	_check(listed_name == "Лука", "spark key: sparks view names template by trained hero name (%s)" % listed_name)
	var invested: Dictionary = session.invest_character_sparks("hero_trained_citizen")
	_check(bool(invested.get("ok", false)) and String(invested.get("spark_key", "")) == "cit_luka", "spark key: trained authored hero invests template sparks (%s)" % String(invested.get("reason", "")))
	_check(session.get_character_spark_count("cit_luka") == 5 and int(invested.get("sparks_after", -1)) == 5, "spark key: template sparks 10 -> 5")
	_check(int(session.reserve[session.reserve.size() - 1].get("xp", 0)) == 60, "spark key: trained hero got +60 xp")
	_check(session.get_character_sparks_view().get("items", []).size() == 1, "spark key: sparks entry remains with 5")

func _test_non_fighter_sparks_view() -> void:
	# Искры не-бойца копятся и отображаются (трата — этап N5);
	# в сессии это поле живёт в character_sparks и валидируется сохранением.
	var session = _new_session(SAVE_PATH)
	session.tutorial_done = true
	session.solo_start = false
	session.character_sparks = {"cit_marfa": 20, "cit_luka": 10, "magnus": 15}
	_check(session.save_progress(), "non-fighter: save ok")
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	_check(text.contains("cit_marfa") and text.contains("\"sparks\""), "non-fighter: sparks persisted in zov.sparks")
	var reloaded = _new_session(SAVE_PATH)
	_check(reloaded.tutorial_done == true and int(reloaded.character_sparks.get("cit_marfa", 0)) == 20 and int(reloaded.character_sparks.get("cit_luka", 0)) == 10 and int(reloaded.character_sparks.get("magnus", 0)) == 15, "non-fighter: sparks survive save/load")
	var view: Dictionary = reloaded.get_character_sparks_view()
	_check((view.get("items", []) as Array).size() == 3 and int(view.get("total", 0)) == 45, "non-fighter: view lists 3 characters total 45")

func _test_save_and_validation() -> void:
	var session = _new_session(SAVE_PATH)
	session.tutorial_done = true
	session.solo_start = false
	session.zov_seals = 10
	_check(session.save_progress(), "save: base ok")
	var base: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH)) as Dictionary).duplicate(true)
	var manager = SaveManagerScript.new("user://hero_sparks_tests/invalid_sparks.json")
	var bad_cases := [
		["negative sparks", {"g101": -1}],
		["fractional sparks", {"g101": 2.5}],
		["string sparks", {"g101": "5"}],
		["too big sparks", {"g101": 1000001}],
		["bad id sparks", {"Bad-Id": 5}],
		["empty id sparks", {"": 5}],
		["bool sparks", {"g101": true}]
	]
	var index := 0
	for raw_case in bad_cases:
		index += 1
		var case_entry: Array = raw_case
		var candidate: Dictionary = base.duplicate(true)
		candidate["zov"] = {"seals": 10, "sparks": case_entry[1], "summon": {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}}
		candidate["revision"] = int(base.get("revision", 0)) + 1
		candidate["operation_id"] = "sparks-invalid-%d" % index
		_check(not manager.save_game(candidate), "validation: rejects %s" % String(case_entry[0]))
	# Больше 512 ключей — отказ.
	var too_many := {}
	for i in range(513):
		too_many["c_%d" % i] = 1
	var many_candidate: Dictionary = base.duplicate(true)
	many_candidate["zov"] = {"seals": 10, "sparks": too_many, "summon": {"total_pulls": 0, "pulls_since_sr_plus": 0, "pulls_since_ssr": 0}}
	many_candidate["revision"] = int(base.get("revision", 0)) + 1
	many_candidate["operation_id"] = "sparks-many"
	_check(not manager.save_game(many_candidate), "validation: rejects >512 spark keys")
	# Валидный набор с искрами сохраняется и читается.
	var valid_candidate: Dictionary = base.duplicate(true)
	valid_candidate["zov"] = {"seals": 10, "sparks": {"g101": 5, "magnus": 40, "cit_vena": 0}, "summon": {"total_pulls": 2, "pulls_since_sr_plus": 2, "pulls_since_ssr": 2}}
	valid_candidate["revision"] = int(base.get("revision", 0)) + 1
	valid_candidate["operation_id"] = "sparks-valid"
	_check(manager.save_game(valid_candidate), "validation: valid sparks accepted")
	var loaded: Dictionary = manager.load_game()
	var loaded_sparks: Dictionary = (loaded.get("zov", {}) as Dictionary).get("sparks", {})
	_check(int(loaded_sparks.get("g101", 0)) == 5 and int(loaded_sparks.get("magnus", 0)) == 40 and not loaded_sparks.has("cit_vena"), "validation: zero spark entries normalized away, valid kept (%s)" % str(loaded_sparks))
