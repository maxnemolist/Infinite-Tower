extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://gacha_persistence_tests"
const TEST_PATH := "user://gacha_persistence_tests/gacha_save.json"
const TEST_PATH_B := "user://gacha_persistence_tests/gacha_save_b.json"
const TEST_PATH_C := "user://gacha_persistence_tests/gacha_save_c.json"

var _passed := 0
var _failed := 0

class FakeGachaLoader:
	var content: Dictionary = {}
	var last_error := ""
	func load_content(_base: String = "", _heroes: String = "", _banners: String = "") -> Dictionary:
		if content.is_empty() and last_error.is_empty():
			last_error = "fake gacha failure"
		return content

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nGachaPersistence tests: %d passed, %d failed" % [_passed, _failed])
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
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _run_tests() -> void:
	_test_session_defaults_and_real_content()
	_test_save_roundtrip_and_legacy_compat()
	_test_save_manager_rejects_invalid_reserve_and_gacha()
	_test_save_manager_normalizes_gacha_numbers()
	_test_summon_failures_and_insufficient_gold()
	_test_summon_new_hero_and_duplicate()
	_test_summon_new_hero_joins_open_party_slot()
	_test_summon_multi_pull()
	_test_summon_duplicate_gold_by_rarity()
	_test_summon_roster_full_and_rollback()
	_test_summon_gold_overflow()
	_test_summon_duplicate_counter_overflow()
	_test_summon_template_missing_and_invalid_banner()
	_test_summon_deterministic_seeds()
	_test_summon_content_unavailable()
	_test_gacha_content_cache_and_copy()

func _all_templates() -> Dictionary:
	var loader = HeroContentLoader.new()
	var result := {}
	var party: Array[Dictionary] = loader.load_starting_party()
	for hero in party:
		result[String(hero.get("id", ""))] = hero
	var templates: Array[Dictionary] = loader.load_hero_templates("res://data/gacha_heroes.json")
	for hero in templates:
		result[String(hero.get("id", ""))] = hero
	return result

func _make_banner(overrides: Dictionary = {}) -> Dictionary:
	var banner := {
		"id": "test_banner",
		"name": "Тестовый баннер",
		"description": "",
		"cost_gold": 10,
		"multi_pull_count": 3,
		"multi_pull_cost_gold": 25,
		"rarity_rates": {"N": 100},
		"pity": {"sr_plus_pulls": 0, "ssr_pulls": 0},
		"duplicate_gold": {"N": 5},
		"pool": [{"hero_id": "g101", "rarity": "N"}]
	}
	for key in overrides.keys():
		banner[key] = overrides[key]
	return banner

func _content_with(banner: Dictionary, extra_heroes: Dictionary = {}) -> Dictionary:
	var heroes := _all_templates()
	for hero_id in extra_heroes.keys():
		heroes[hero_id] = extra_heroes[hero_id]
	return {"banners": [banner], "heroes": heroes}

# Legacy-состояние (старый сейв): 5 фиксированных героев, гильдия открыта,
# призыв доступен на любом этаже. Новая игра (solo start) создаёт одного
# сгенерированного героя и блокирует призыв до этажа 6.
func _apply_legacy_party(session: GameSession) -> void:
	# Этап N2: активный отряд — 4 героя (лимит 5→4); пятый герой старого
	# фикстура-отряда не добавляется в сессию (легаси-сейв проверяется отдельно).
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	session.heroes.clear()
	for index in range(mini(party.size(), SaveManagerScript.MAX_PARTY_SIZE)):
		session.heroes.append(party[index].duplicate(true))
	session.reserve.clear()
	session.solo_start = false
	session.starter_seed = 0
	session.floor_number = 1
	session.gold = 100

func _new_session(content: Dictionary, path: String = TEST_PATH) -> GameSession:
	var session = GameSession.new(path)
	if not content.is_empty():
		var fake_loader = FakeGachaLoader.new()
		fake_loader.content = content
		session.gacha_content_loader = fake_loader
	session.new_game_seed = 424242
	session.load_or_create()
	_apply_legacy_party(session)
	return session

func _cleanup_path(path: String) -> void:
	for suffix in ["", ".bak", ".tmp", ".old"]:
		var full: String = path + String(suffix)
		if FileAccess.file_exists(full):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(full))

func _write_raw(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _simple_hero(hero_id: String) -> Dictionary:
	return {
		"id": hero_id,
		"name": "Тестовый герой",
		"class": "Воин",
		"level": 1,
		"hp": 100,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": true,
		"xp": 0
	}

func _base_payload() -> Dictionary:
	return {
		"version": 1,
		"schema_version": 2,
		"heroes": [_simple_hero("h001")],
		"floor": 1,
		"gold": 100
	}

func _test_session_defaults_and_real_content() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.new_game_seed = 424242
	session.load_or_create()
	_check(session.reserve.is_empty(), "defaults: reserve empty on new game")
	var gacha_state: Dictionary = session.gacha_state
	_check(int(gacha_state.get("total_pulls", -1)) == 0 and (gacha_state.get("banners", {}) as Dictionary).is_empty() and (gacha_state.get("duplicates", {}) as Dictionary).is_empty(), "defaults: gacha state empty")
	_check(session.heroes.size() == 1, "defaults: new game solo start has one authored hero")
	_check(session.solo_start and session.starter_seed == 424242, "defaults: new game is solo start with injected seed")
	_check(session.floor_number == 1 and session.gold == 100, "defaults: new game floor 1 and 100 gold")
	_check(session.is_guild_locked(), "defaults: guild locked on new game")
	if session.heroes.size() == 1:
		var starter_id := String(session.heroes[0].get("id", ""))
		# Этап H1: стартовый герой — авторский Магнус из content/heroes/starter_pool.json.
		_check(starter_id == "magnus", "defaults: authored starter id is magnus (%s)" % starter_id)
		_check(not ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"].has(starter_id), "defaults: authored starter not from fixed legacy roster")
		_check(not (session.heroes[0] as Dictionary).has("generation_seed"), "defaults: authored starter not procedurally generated")
	var content: Dictionary = session.get_gacha_content()
	_check(not content.is_empty(), "defaults: real gacha content loads")
	var banners: Array = content.get("banners", [])
	_check(banners.size() == 2 and String((banners[0] as Dictionary).get("id", "")) == "banner_tower_call", "defaults: real banners available (hero + civilian)")
	_check(banners.size() == 2 and String((banners[1] as Dictionary).get("id", "")) == "banner_foothold_call" and String((banners[1] as Dictionary).get("category", "")) == "civilian", "defaults: civilian banner available")
	_check(session._gacha_content_error.is_empty(), "defaults: no content error")
	# Legacy-состояние (старый сейв с 5 фиксированными героями) работает как раньше.
	_cleanup()
	var legacy_manager = SaveManagerScript.new(TEST_PATH)
	var starting_party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	_check(legacy_manager.save_game({"heroes": starting_party, "reserve": [], "floor": 1, "gold": 100}), "defaults: legacy save written")
	var legacy = GameSession.new(TEST_PATH)
	legacy.load_or_create()
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех (4 в отряде + h005 в резерве).
	_check(legacy.heroes.size() == 4 and legacy.reserve.size() == 1 and not legacy.solo_start and not legacy.is_guild_locked(), "defaults: legacy save keeps five unlocked heroes (4 party + 1 reserve)")
	_check(String(legacy.heroes[0].get("id", "")) == "h001" and String(legacy.heroes[3].get("id", "")) == "h004" and String(legacy.reserve[0].get("id", "")) == "h005", "defaults: legacy party ids")
	_check(legacy.starter_seed == 0 and legacy.floor_number == 1 and legacy.gold == 100, "defaults: legacy save fields")

func _test_save_roundtrip_and_legacy_compat() -> void:
	_cleanup()
	var session = _new_session({})
	session.gold = 500
	var pull: Dictionary = session.summon_heroes("", false, 424242)
	_check(bool(pull.get("ok", false)), "roundtrip: real summon succeeds")
	_check(session.save_progress(), "roundtrip: session saves")
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "roundtrip: save loads OK")
	_check(int(loaded.get("schema_version", 0)) == 3, "roundtrip: schema_version 3")
	_check(String((loaded.get("exploration", {}) as Dictionary).get("location_ref", "")) == "floors/camp_foothold", "roundtrip: exploration section default present")
	_check(bool(loaded.get("solo_start", true)) == false and int(loaded.get("starter_seed", -1)) == 0, "roundtrip: legacy payload keeps solo_start false and starter_seed 0")
	_check(typeof(loaded.get("reserve", null)) == TYPE_ARRAY and typeof(loaded.get("gacha", null)) == TYPE_DICTIONARY, "roundtrip: reserve and gacha persisted")
	_check((loaded.get("reserve", []) as Array).size() == session.reserve.size(), "roundtrip: reserve size persisted")
	var loaded_gacha: Dictionary = loaded.get("gacha", {})
	_check(int(loaded_gacha.get("total_pulls", 0)) == 1, "roundtrip: total_pulls persisted")
	_check(JSON.stringify(loaded_gacha) == JSON.stringify(session.gacha_state), "roundtrip: gacha state matches session")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(int(reloaded.gold) == int(session.gold), "roundtrip: gold restored")
	_check(JSON.stringify(reloaded.gacha_state) == JSON.stringify(session.gacha_state), "roundtrip: gacha state restored in session")
	_check(JSON.stringify(reloaded.reserve) == JSON.stringify(session.reserve), "roundtrip: reserve heroes restored")
	_check(reloaded.reserve.size() == session.reserve.size(), "roundtrip: reserve count restored")
	# Legacy-сохранение без reserve/gacha (schema 1 -> 2) получает значения по умолчанию
	# и может призывать героев; при неполном отряде новый герой встаёт в отряд.
	_cleanup()
	var legacy_payload := {
		"version": 1,
		"schema_version": 1,
		"heroes": [_simple_hero("h001")],
		"floor": 2,
		"gold": 100
	}
	_check(_write_raw(TEST_PATH, JSON.stringify(legacy_payload)), "legacy: raw save written")
	var legacy = GameSession.new(TEST_PATH)
	var banner := _make_banner()
	var fake_loader = FakeGachaLoader.new()
	fake_loader.content = _content_with(banner)
	legacy.gacha_content_loader = fake_loader
	legacy.load_or_create()
	_check(legacy.heroes.size() == 1 and legacy.floor_number == 2 and legacy.gold == 100, "legacy: party and progress load")
	_check(legacy.reserve.is_empty() and int(legacy.gacha_state.get("total_pulls", -1)) == 0, "legacy: gacha defaults applied")
	var legacy_pull: Dictionary = legacy.summon_heroes("", false, 77)
	_check(bool(legacy_pull.get("ok", false)), "legacy: summon works after load")
	_check(String((legacy_pull.get("results", []) as Array)[0].get("storage", "")) == "party", "legacy: new hero joins open party slot")
	_check(legacy.heroes.size() == 2 and String(legacy.heroes[1].get("id", "")) == "g101", "legacy: summoned hero added to party")
	_check(legacy.reserve.is_empty(), "legacy: reserve stays empty")
	_check(legacy.save_progress(), "legacy: migrated save written")
	var legacy_reloaded = GameSession.new(TEST_PATH)
	legacy_reloaded.load_or_create()
	_check(legacy_reloaded.heroes.size() == 2 and legacy_reloaded.reserve.is_empty(), "legacy: reload keeps party and empty reserve")
	_check(int(legacy_reloaded.gacha_state.get("total_pulls", 0)) == 1, "legacy: gacha state persists after migration")

func _expect_invalid_payload(payload: Dictionary, label: String) -> void:
	_cleanup()
	if not _write_raw(TEST_PATH, JSON.stringify(payload)):
		_check(false, "invalid (%s): write raw failed" % label)
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "invalid (%s): load result empty" % label)
	_check(manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "invalid (%s): INVALID_STRUCTURE (got %d)" % [label, manager.last_load_status])

func _test_save_manager_rejects_invalid_reserve_and_gacha() -> void:
	var base := _base_payload()
	var cases: Array = []
	var reserve_not_array := base.duplicate(true)
	reserve_not_array["reserve"] = {}
	cases.append({"label": "reserve not array", "payload": reserve_not_array})
	var reserve_string := base.duplicate(true)
	reserve_string["reserve"] = "[]"
	cases.append({"label": "reserve string", "payload": reserve_string})
	var reserve_too_big := base.duplicate(true)
	reserve_too_big["reserve"] = []
	for i in range(SaveManagerScript.MAX_RESERVE_SIZE + 1):
		reserve_too_big["reserve"].append(_simple_hero("r%03d" % i))
	cases.append({"label": "reserve too big", "payload": reserve_too_big})
	var reserve_dup_with_party := base.duplicate(true)
	reserve_dup_with_party["reserve"] = [_simple_hero("h001")]
	cases.append({"label": "reserve duplicates party id", "payload": reserve_dup_with_party})
	var reserve_dup_inside := base.duplicate(true)
	reserve_dup_inside["reserve"] = [_simple_hero("r001"), _simple_hero("r001")]
	cases.append({"label": "reserve duplicates own id", "payload": reserve_dup_inside})
	var reserve_invalid_hero := base.duplicate(true)
	reserve_invalid_hero["reserve"] = [_simple_hero("r001")]
	reserve_invalid_hero["reserve"][0].erase("defense")
	cases.append({"label": "reserve invalid hero", "payload": reserve_invalid_hero})
	var reserve_whitespace_party := base.duplicate(true)
	reserve_whitespace_party["reserve"] = [_simple_hero(" h001 ")]
	cases.append({"label": "reserve whitespace id collides with party", "payload": reserve_whitespace_party})
	var reserve_whitespace_dup := base.duplicate(true)
	reserve_whitespace_dup["reserve"] = [_simple_hero("r001"), _simple_hero(" r001 ")]
	cases.append({"label": "reserve whitespace duplicate ids", "payload": reserve_whitespace_dup})
	var gacha_not_object := base.duplicate(true)
	gacha_not_object["gacha"] = []
	cases.append({"label": "gacha not object", "payload": gacha_not_object})
	var gacha_unknown_field := base.duplicate(true)
	gacha_unknown_field["gacha"] = {"total_pulls": 0, "banners": {}, "duplicates": {}, "extra": 1}
	cases.append({"label": "gacha unknown field", "payload": gacha_unknown_field})
	for bad_total in [-1, 1.5, "3", true, 2147483648]:
		var bad_payload := base.duplicate(true)
		bad_payload["gacha"] = {"total_pulls": bad_total, "banners": {}, "duplicates": {}}
		cases.append({"label": "gacha total_pulls %s" % str(bad_total), "payload": bad_payload})
	var banners_not_object := base.duplicate(true)
	banners_not_object["gacha"] = {"total_pulls": 0, "banners": [], "duplicates": {}}
	cases.append({"label": "gacha banners not object", "payload": banners_not_object})
	var banner_entry_not_object := base.duplicate(true)
	banner_entry_not_object["gacha"] = {"total_pulls": 0, "banners": {"banner_a": 5}, "duplicates": {}}
	cases.append({"label": "gacha banner entry not object", "payload": banner_entry_not_object})
	var banner_entry_unknown_field := base.duplicate(true)
	banner_entry_unknown_field["gacha"] = {"total_pulls": 0, "banners": {"banner_a": {"pulls_since_sr_plus": 1, "pulls_since_ssr": 2, "extra": 0}}, "duplicates": {}}
	cases.append({"label": "gacha banner entry unknown field", "payload": banner_entry_unknown_field})
	var banner_entry_bad_counter := base.duplicate(true)
	banner_entry_bad_counter["gacha"] = {"total_pulls": 0, "banners": {"banner_a": {"pulls_since_sr_plus": -1, "pulls_since_ssr": 2}}, "duplicates": {}}
	cases.append({"label": "gacha banner negative counter", "payload": banner_entry_bad_counter})
	var banner_entry_fractional := base.duplicate(true)
	banner_entry_fractional["gacha"] = {"total_pulls": 0, "banners": {"banner_a": {"pulls_since_sr_plus": 1.5, "pulls_since_ssr": 2}}, "duplicates": {}}
	cases.append({"label": "gacha banner fractional counter", "payload": banner_entry_fractional})
	var banner_entry_empty_key := base.duplicate(true)
	banner_entry_empty_key["gacha"] = {"total_pulls": 0, "banners": {" ": {"pulls_since_sr_plus": 1}}, "duplicates": {}}
	cases.append({"label": "gacha banner empty key", "payload": banner_entry_empty_key})
	var duplicates_not_object := base.duplicate(true)
	duplicates_not_object["gacha"] = {"total_pulls": 0, "banners": {}, "duplicates": []}
	cases.append({"label": "gacha duplicates not object", "payload": duplicates_not_object})
	for bad_count in [-1, 1.5, "2", true]:
		var bad_dup := base.duplicate(true)
		bad_dup["gacha"] = {"total_pulls": 0, "banners": {}, "duplicates": {"h001": bad_count}}
		cases.append({"label": "gacha duplicate count %s" % str(bad_count), "payload": bad_dup})
	var duplicate_empty_key := base.duplicate(true)
	duplicate_empty_key["gacha"] = {"total_pulls": 0, "banners": {}, "duplicates": {" ": 1}}
	cases.append({"label": "gacha duplicate empty key", "payload": duplicate_empty_key})
	var banner_key_collision := base.duplicate(true)
	banner_key_collision["gacha"] = {
		"total_pulls": 0,
		"banners": {
			"b1": {"pulls_since_sr_plus": 1, "pulls_since_ssr": 0},
			" b1 ": {"pulls_since_sr_plus": 2, "pulls_since_ssr": 0}
		},
		"duplicates": {}
	}
	cases.append({"label": "gacha banner key collision after trim", "payload": banner_key_collision})
	var duplicate_key_collision := base.duplicate(true)
	duplicate_key_collision["gacha"] = {
		"total_pulls": 0,
		"banners": {},
		"duplicates": {"h001": 1, " h001 ": 2}
	}
	cases.append({"label": "gacha duplicates key collision after trim", "payload": duplicate_key_collision})
	for test_case in cases:
		_expect_invalid_payload(test_case["payload"], String(test_case["label"]))

func _test_save_manager_normalizes_gacha_numbers() -> void:
	_cleanup()
	var payload := _base_payload()
	payload["reserve"] = [_simple_hero("r001")]
	payload["gacha"] = {
		"total_pulls": 4.0,
		"banners": {"banner_tower_call": {"pulls_since_sr_plus": 3.0, "pulls_since_ssr": 2.0}},
		"duplicates": {"h001": 5.0}
	}
	_check(_write_raw(TEST_PATH, JSON.stringify(payload)), "normalize: raw save written")
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "normalize: float ints load OK")
	if not loaded.is_empty():
		var gacha: Dictionary = loaded.get("gacha", {})
		_check(typeof(gacha.get("total_pulls", null)) == TYPE_INT and int(gacha.get("total_pulls", 0)) == 4, "normalize: total_pulls int")
		var counters: Dictionary = (gacha.get("banners", {}) as Dictionary).get("banner_tower_call", {})
		_check(typeof(counters.get("pulls_since_sr_plus", null)) == TYPE_INT and int(counters.get("pulls_since_sr_plus", 0)) == 3, "normalize: sr counter int")
		_check(typeof(counters.get("pulls_since_ssr", null)) == TYPE_INT and int(counters.get("pulls_since_ssr", 0)) == 2, "normalize: ssr counter int")
		var duplicates: Dictionary = gacha.get("duplicates", {})
		_check(typeof(duplicates.get("h001", null)) == TYPE_INT and int(duplicates.get("h001", 0)) == 5, "normalize: duplicate counter int")
		_check((loaded.get("reserve", []) as Array).size() == 1, "normalize: reserve preserved")
	# Отсутствующие поля default-ятся и в сохранённом результате.
	_cleanup()
	var manager_default = SaveManagerScript.new(TEST_PATH)
	_check(manager_default.save_game(_base_payload()), "defaults: save base payload")
	var loaded_default: Dictionary = manager_default.load_game()
	_check((loaded_default.get("reserve", null) as Array) == [], "defaults: reserve defaults to empty array")
	var default_gacha: Dictionary = loaded_default.get("gacha", {})
	_check(int(default_gacha.get("total_pulls", -1)) == 0 and (default_gacha.get("banners", {}) as Dictionary).is_empty() and (default_gacha.get("duplicates", {}) as Dictionary).is_empty(), "defaults: gacha state defaults")

func _test_summon_failures_and_insufficient_gold() -> void:
	_cleanup()
	var banner := _make_banner()
	var session = _new_session(_content_with(banner))
	session.gold = 5
	var before_state := JSON.stringify(session.gacha_state)
	var failed: Dictionary = session.summon_heroes("", false, 1)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "not_enough_gold", "failure: insufficient gold reason")
	_check(session.gold == 5 and session.reserve.is_empty() and session.heroes.size() == 4, "failure: state unchanged on insufficient gold")
	_check(JSON.stringify(session.gacha_state) == before_state, "failure: gacha state unchanged on insufficient gold")
	_check((failed.get("results", []) as Array).is_empty() and int(failed.get("count", -1)) == 1 and int(failed.get("total_cost", -1)) == 10, "failure: failure payload shape")
	session.gold = 100
	var unknown_banner: Dictionary = session.summon_heroes("missing_banner", false, 1)
	_check(not bool(unknown_banner.get("ok", true)) and String(unknown_banner.get("reason", "")) == "banner_not_found", "failure: unknown banner reason")
	_check(session.gold == 100 and JSON.stringify(session.gacha_state) == before_state, "failure: unknown banner leaves state unchanged")
	var trimmed_banner: Dictionary = session.summon_heroes("  test_banner  ", false, 1)
	_check(bool(trimmed_banner.get("ok", false)) and String(trimmed_banner.get("banner_id", "")) == "test_banner", "failure: banner id trimmed and resolved")
	_check(int(trimmed_banner.get("seed", 0)) == 1, "failure: seed echoed")
	_check(int(trimmed_banner.get("gold_before", 0)) == 100 and int(trimmed_banner.get("gold_after", 0)) == 90, "failure: gold before/after reported")
	# seed == 0 означает случайный seed; фактический seed ненулевой и возвращается.
	var random_seed_pull: Dictionary = session.summon_heroes("", false, 0)
	_check(bool(random_seed_pull.get("ok", false)) and int(random_seed_pull.get("seed", 0)) != 0, "failure: zero seed generates non-zero seed")

func _test_summon_new_hero_and_duplicate() -> void:
	_cleanup()
	var banner := _make_banner()
	var session = _new_session(_content_with(banner))
	session.gold = 100
	var first: Dictionary = session.summon_heroes("", false, 123)
	_check(bool(first.get("ok", false)), "single: first pull ok")
	_check(int(first.get("new_hero_count", 0)) == 1 and int(first.get("duplicate_count", 0)) == 0, "single: first pull is new")
	_check(int(first.get("duplicate_gold_total", 0)) == 0, "single: no duplicate gold")
	_check(session.gold == 90 and session.reserve.size() == 1, "single: gold deducted and hero added to reserve")
	_check(session.heroes.size() == 4, "single: party stays at four (limit 4)")
	var results: Array = first.get("results", [])
	_check(results.size() == 1, "single: one result entry")
	if results.size() == 1:
		var entry: Dictionary = results[0]
		_check(String(entry.get("hero_id", "")) == "g101" and String(entry.get("hero_name", "")) == "Тим", "single: hero id and name")
		_check(String(entry.get("rarity", "")) == "N", "single: rarity reported")
		_check(bool(entry.get("is_new", false)) and not bool(entry.get("duplicate", true)), "single: new flag")
		_check(String(entry.get("storage", "")) == "reserve", "single: storage reserve")
		_check(int(entry.get("duplicate_gold", -1)) == 0 and String(entry.get("pity", "x")) == "", "single: no duplicate gold and no pity")
	var added: Dictionary = session.reserve[0]
	_check(String(added.get("id", "")) == "g101" and int(added.get("level", 0)) == 1, "single: reserve hero record valid")
	_check(typeof(added.get("life", null)) == TYPE_DICTIONARY and typeof(added.get("rpg", null)) == TYPE_DICTIONARY, "single: reserve hero keeps life and rpg")
	_check(int(session.gacha_state.get("total_pulls", 0)) == 1, "single: total pulls incremented")
	_check(session.gacha_state.get("banners", {}).has("test_banner"), "single: banner counters created")
	# Дубликат: герой уже в резерве.
	var second: Dictionary = session.summon_heroes("", false, 124)
	_check(bool(second.get("ok", false)), "duplicate: second pull ok")
	_check(int(second.get("new_hero_count", 0)) == 0 and int(second.get("duplicate_count", 0)) == 1, "duplicate: counted as duplicate")
	_check(int(second.get("duplicate_gold_total", 0)) == 5, "duplicate: duplicate gold total")
	_check(session.gold == 85, "duplicate: cost minus compensation applied")
	_check(session.reserve.size() == 1, "duplicate: reserve not grown")
	var dup_entry: Dictionary = (second.get("results", []) as Array)[0]
	_check(bool(dup_entry.get("duplicate", false)) and not bool(dup_entry.get("is_new", true)), "duplicate: result flags")
	_check(int(dup_entry.get("duplicate_gold", 0)) == 5, "duplicate: result duplicate gold")
	var duplicates: Dictionary = session.gacha_state.get("duplicates", {})
	_check(int(duplicates.get("g101", 0)) == 1, "duplicate: duplicate counter incremented")
	_check(int(session.gacha_state.get("total_pulls", 0)) == 2, "duplicate: total pulls 2")
	# Дубликат героя из стартового отряда тоже распознаётся.
	var owned_banner := _make_banner({
		"rarity_rates": {"R": 100},
		"duplicate_gold": {"R": 25},
		"pool": [{"hero_id": "h001", "rarity": "R"}]
	})
	var owned_session = _new_session(_content_with(owned_banner), TEST_PATH_B)
	owned_session.gold = 50
	var owned_pull: Dictionary = owned_session.summon_heroes("", false, 1)
	_check(bool(owned_pull.get("ok", false)) and int(owned_pull.get("duplicate_count", 0)) == 1, "duplicate: party hero recognised as owned")
	_check(owned_session.gold == 50 - 10 + 25, "duplicate: party hero gives compensation")
	_check(int((owned_session.gacha_state.get("duplicates", {}) as Dictionary).get("h001", 0)) == 1, "duplicate: party hero counter incremented")

func _test_summon_new_hero_joins_open_party_slot() -> void:
	_cleanup()
	var banner := _make_banner()
	var session = _new_session(_content_with(banner))
	session.heroes.remove_at(3)
	session.gold = 50
	var pull: Dictionary = session.summon_heroes("", false, 9)
	_check(bool(pull.get("ok", false)), "open slot: pull ok")
	_check(session.heroes.size() == 4 and String(session.heroes[3].get("id", "")) == "g101", "open slot: hero added to party")
	_check(session.reserve.is_empty(), "open slot: reserve stays empty")
	var entry: Dictionary = (pull.get("results", []) as Array)[0]
	_check(String(entry.get("storage", "")) == "party", "open slot: storage party reported")
	var new_heroes: Array = pull.get("new_heroes", [])
	_check(new_heroes.size() == 1 and String((new_heroes[0] as Dictionary).get("storage", "")) == "party", "open slot: new_heroes list")

func _test_summon_multi_pull() -> void:
	_cleanup()
	var banner := _make_banner()
	var session = _new_session(_content_with(banner))
	session.gold = 100
	var pull: Dictionary = session.summon_heroes("", true, 55)
	_check(bool(pull.get("ok", false)), "multi: pull ok")
	_check(int(pull.get("count", 0)) == 3 and int(pull.get("total_cost", 0)) == 25, "multi: count and cost from banner")
	_check(bool(pull.get("multi", false)), "multi: multi flag in result")
	var results: Array = pull.get("results", [])
	_check(results.size() == 3, "multi: three result entries")
	_check(int(pull.get("new_hero_count", 0)) == 1 and int(pull.get("duplicate_count", 0)) == 2, "multi: one new two duplicates")
	_check(int(pull.get("duplicate_gold_total", 0)) == 10, "multi: duplicate gold total 10")
	_check(session.gold == 100 - 25 + 10, "multi: gold math 85")
	_check(session.reserve.size() == 1, "multi: only new hero stored")
	_check((session.gacha_state.get("duplicates", {}) as Dictionary).get("g101", 0) == 2, "multi: duplicate counter 2")
	_check(int(session.gacha_state.get("total_pulls", 0)) == 3, "multi: total pulls 3")
	if results.size() == 3:
		_check(bool((results[0] as Dictionary).get("is_new", false)), "multi: first entry new")
		_check(bool((results[1] as Dictionary).get("duplicate", false)) and bool((results[2] as Dictionary).get("duplicate", false)), "multi: later entries duplicates")
		for index in range(results.size()):
			_check(int((results[index] as Dictionary).get("slot", -1)) == index, "multi: slot %d" % index)
	_check(session.reserve.size() == 1 and String(session.reserve[0].get("id", "")) == "g101", "multi: reserve contains new hero")

func _test_summon_duplicate_gold_by_rarity() -> void:
	_cleanup()
	var banner := _make_banner({
		"rarity_rates": {"SR": 100},
		"duplicate_gold": {"SR": 75},
		"pool": [{"hero_id": "g103", "rarity": "SR"}]
	})
	var session = _new_session(_content_with(banner))
	session.gold = 100
	var first: Dictionary = session.summon_heroes("", false, 1)
	_check(bool(first.get("ok", false)) and int(first.get("new_hero_count", 0)) == 1, "rarity dup: first is new SR")
	_check(session.reserve.size() == 1 and String(session.reserve[0].get("id", "")) == "g103" and String(session.reserve[0].get("rarity", "")) == "SR", "rarity dup: SR hero stored")
	var second: Dictionary = session.summon_heroes("", false, 2)
	_check(bool(second.get("ok", false)) and int(second.get("duplicate_gold_total", 0)) == 75, "rarity dup: SR duplicate gold 75")
	_check(session.gold == 100 - 10 - 10 + 75, "rarity dup: gold math 155")

func _test_summon_roster_full_and_rollback() -> void:
	_cleanup()
	var banner := _make_banner()
	var session = _new_session(_content_with(banner))
	for i in range(SaveManagerScript.MAX_RESERVE_SIZE):
		session.reserve.append({"id": "r%02d" % i})
	session.gold = 100
	var before_state := JSON.stringify(session.gacha_state)
	var before_reserve := JSON.stringify(session.reserve)
	var failed: Dictionary = session.summon_heroes("", false, 4)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "roster_full", "roster full: rejected with roster_full")
	_check(session.gold == 100 and session.reserve.size() == SaveManagerScript.MAX_RESERVE_SIZE, "roster full: gold and reserve unchanged")
	_check(JSON.stringify(session.gacha_state) == before_state, "roster full: gacha state unchanged")
	_check(JSON.stringify(session.reserve) == before_reserve, "roster full: reserve content unchanged")
	# Пакетный призыв откатывается целиком, если новых героев больше, чем мест.
	_cleanup()
	var templates := _all_templates()
	var extra := {}
	for suffix in ["1", "2", "3"]:
		var clone: Dictionary = (templates["g101"] as Dictionary).duplicate(true)
		clone["id"] = "x" + suffix
		clone["rarity"] = "N"
		extra["x" + suffix] = clone
	var multi_new_banner := _make_banner({
		"pool": [
			{"hero_id": "x1", "rarity": "N"},
			{"hero_id": "x2", "rarity": "N"},
			{"hero_id": "x3", "rarity": "N"}
		]
	})
	var session2 = _new_session(_content_with(multi_new_banner, extra))
	for i in range(SaveManagerScript.MAX_RESERVE_SIZE - 1):
		session2.reserve.append({"id": "q%02d" % i})
	session2.gold = 100
	var before_state2 := JSON.stringify(session2.gacha_state)
	var before_reserve2 := JSON.stringify(session2.reserve)
	var before_heroes2 := JSON.stringify(session2.heroes)
	var failed_multi: Dictionary = session2.summon_heroes("", true, 6)
	_check(not bool(failed_multi.get("ok", true)) and String(failed_multi.get("reason", "")) == "roster_full", "roster full multi: rejected")
	_check(session2.gold == 100, "roster full multi: gold unchanged")
	_check(JSON.stringify(session2.gacha_state) == before_state2, "roster full multi: gacha state unchanged")
	_check(JSON.stringify(session2.reserve) == before_reserve2 and session2.reserve.size() == SaveManagerScript.MAX_RESERVE_SIZE - 1, "roster full multi: partial new heroes not committed")
	_check(JSON.stringify(session2.heroes) == before_heroes2, "roster full multi: party unchanged")
	# Один свободный слот + пакет, где новые герои помещаются.
	var single_slot_session = _new_session(_content_with(multi_new_banner, extra), TEST_PATH_B)
	single_slot_session.gold = 100
	single_slot_session.reserve.append({"id": "q00"})
	var success: Dictionary = single_slot_session.summon_heroes("", true, 6)
	_check(bool(success.get("ok", false)) and int(success.get("new_hero_count", 0)) >= 1, "roster full multi: fits remaining slots")
	_check(single_slot_session.reserve.size() <= SaveManagerScript.MAX_RESERVE_SIZE, "roster full multi: reserve within limit")

func _test_summon_gold_overflow() -> void:
	_cleanup()
	var banner := _make_banner({
		"rarity_rates": {"R": 100},
		"duplicate_gold": {"R": 25},
		"pool": [{"hero_id": "h001", "rarity": "R"}]
	})
	var session = _new_session(_content_with(banner))
	session.gold = 2147483640
	var before_state := JSON.stringify(session.gacha_state)
	var failed: Dictionary = session.summon_heroes("", false, 1)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "gold_limit", "gold overflow: rejected")
	_check(session.gold == 2147483640, "gold overflow: gold unchanged")
	_check(JSON.stringify(session.gacha_state) == before_state, "gold overflow: state unchanged")
	_check((session.gacha_state.get("duplicates", {}) as Dictionary).is_empty(), "gold overflow: duplicates unchanged")

func _test_summon_duplicate_counter_overflow() -> void:
	_cleanup()
	var banner := _make_banner({
		"rarity_rates": {"R": 100},
		"duplicate_gold": {"R": 25},
		"pool": [{"hero_id": "h001", "rarity": "R"}]
	})
	var session = _new_session(_content_with(banner))
	session.gold = 100
	session.gacha_state = {"total_pulls": 0, "banners": {}, "duplicates": {"h001": 2147483647}}
	var before_state := JSON.stringify(session.gacha_state)
	var before_reserve := JSON.stringify(session.reserve)
	var failed: Dictionary = session.summon_heroes("", false, 1)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "duplicate_limit", "duplicate overflow: rejected with duplicate_limit")
	_check(session.gold == 100 and JSON.stringify(session.gacha_state) == before_state, "duplicate overflow: gold and state unchanged")
	_check(JSON.stringify(session.reserve) == before_reserve and session.reserve.is_empty(), "duplicate overflow: reserve unchanged")

func _test_summon_template_missing_and_invalid_banner() -> void:
	_cleanup()
	var ghost_banner := _make_banner({
		"pool": [{"hero_id": "ghost_hero", "rarity": "N"}]
	})
	var session = _new_session(_content_with(ghost_banner))
	session.gold = 100
	var before_state := JSON.stringify(session.gacha_state)
	var missing: Dictionary = session.summon_heroes("", false, 1)
	_check(not bool(missing.get("ok", true)) and String(missing.get("reason", "")) == "hero_template_missing", "template missing: rejected")
	_check(session.gold == 100 and session.reserve.is_empty() and JSON.stringify(session.gacha_state) == before_state, "template missing: state unchanged")
	_cleanup()
	var invalid_banner := _make_banner({"cost_gold": 0})
	var invalid_session = _new_session(_content_with(invalid_banner))
	invalid_session.gold = 100
	var before_invalid := JSON.stringify(invalid_session.gacha_state)
	var invalid: Dictionary = invalid_session.summon_heroes("", false, 1)
	_check(not bool(invalid.get("ok", true)) and String(invalid.get("reason", "")) == "invalid_banner", "invalid banner: rejected")
	_check(invalid_session.gold == 100 and invalid_session.reserve.is_empty() and JSON.stringify(invalid_session.gacha_state) == before_invalid, "invalid banner: state unchanged")
	_cleanup()
	var invalid_multi_banner := _make_banner({
		"multi_pull_count": 1,
		"multi_pull_cost_gold": 0
	})
	var invalid_multi_session = _new_session(_content_with(invalid_multi_banner), TEST_PATH_B)
	invalid_multi_session.gold = 100
	var invalid_multi: Dictionary = invalid_multi_session.summon_heroes("", true, 1)
	_check(not bool(invalid_multi.get("ok", true)) and String(invalid_multi.get("reason", "")) == "invalid_banner", "invalid multi banner: rejected")
	_check(invalid_multi_session.gold == 100 and invalid_multi_session.reserve.is_empty(), "invalid multi banner: state unchanged")

func _test_summon_deterministic_seeds() -> void:
	_cleanup()
	var banner := _make_banner({
		"rarity_rates": {"N": 70, "SR": 30},
		"duplicate_gold": {"N": 5, "SR": 75},
		"pool": [
			{"hero_id": "g101", "rarity": "N"},
			{"hero_id": "g103", "rarity": "SR"}
		]
	})
	var content := _content_with(banner)
	var first = _new_session(content, TEST_PATH)
	var second = _new_session(content, TEST_PATH_B)
	first.gold = 500
	second.gold = 500
	var pull_first: Dictionary = first.summon_heroes("", true, 999)
	var pull_second: Dictionary = second.summon_heroes("", true, 999)
	_check(bool(pull_first.get("ok", false)) and bool(pull_second.get("ok", false)), "deterministic: both pulls ok")
	_check(JSON.stringify(pull_first.get("results", [])) == JSON.stringify(pull_second.get("results", [])), "deterministic: same seed same results")
	_check(JSON.stringify(first.gacha_state) == JSON.stringify(second.gacha_state), "deterministic: same seed same state")
	_check(JSON.stringify(first.reserve) == JSON.stringify(second.reserve), "deterministic: same seed same reserve")
	_check(first.gold == second.gold, "deterministic: same seed same gold")
	var pull_third: Dictionary = first.summon_heroes("", true, 1000)
	_check(bool(pull_third.get("ok", false)) and JSON.stringify(pull_third.get("results", [])) != JSON.stringify(pull_first.get("results", [])), "deterministic: different seed differs")

func _test_summon_content_unavailable() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	var broken = FakeGachaLoader.new()
	broken.content = {}
	broken.last_error = "fake gacha failure"
	session.gacha_content_loader = broken
	session.new_game_seed = 424242
	session.load_or_create()
	_apply_legacy_party(session)
	session.gold = 100
	var result: Dictionary = session.summon_heroes("", false, 1)
	_check(not bool(result.get("ok", true)) and String(result.get("reason", "")) == "gacha_content_unavailable", "content unavailable: reason")
	_check(session.gold == 100 and session.reserve.is_empty(), "content unavailable: state unchanged")
	# Пустой контент без текста ошибки тоже даёт gacha_content_unavailable.
	_cleanup()
	var session2 = GameSession.new(TEST_PATH_B)
	var empty_loader = FakeGachaLoader.new()
	empty_loader.content = {}
	session2.gacha_content_loader = empty_loader
	session2.new_game_seed = 424242
	session2.load_or_create()
	_apply_legacy_party(session2)
	var result2: Dictionary = session2.summon_heroes("", false, 1)
	_check(not bool(result2.get("ok", true)) and String(result2.get("reason", "")) == "gacha_content_unavailable", "content unavailable: empty loader rejected")

func _test_gacha_content_cache_and_copy() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	var broken = FakeGachaLoader.new()
	broken.content = {}
	broken.last_error = "fake gacha failure"
	session.gacha_content_loader = broken
	session.load_or_create()
	_check(session.get_gacha_content().is_empty(), "cache: broken loader yields empty content")
	# Ошибка загрузки не кэшируется: после исправления загрузчика контент читается.
	var good_banner := _make_banner()
	var working = FakeGachaLoader.new()
	working.content = _content_with(good_banner)
	session.gacha_content_loader = working
	var loaded: Dictionary = session.get_gacha_content()
	_check(not loaded.is_empty(), "cache: failed load retried on next call")
	# Публичный get_gacha_content отдаёт копию: мутация не портит кэш сессии.
	if not loaded.is_empty():
		loaded["banners"] = []
		(loaded.get("heroes", {}) as Dictionary).clear()
		var again: Dictionary = session.get_gacha_content()
		_check((again.get("banners", []) as Array).size() == 1, "cache: returned content is a copy (banners intact)")
		_check((again.get("heroes", {}) as Dictionary).has("g101"), "cache: returned content is a copy (heroes intact)")
	# load_or_create сбрасывает кэш контента.
	session.gacha_content_loader = broken
	session.load_or_create()
	_check(session.get_gacha_content().is_empty(), "cache: load_or_create resets cached content")