extends SceneTree

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

const TEST_DIR := "user://content_tests"
const TEST_PATH := "user://content_tests/heroes_case.json"

var _passed := 0
var _failed := 0

class BrokenRpgLoader:
	var last_error := "fake rpg catalogs failure"
	func load_all(_base_dir: String = "") -> Dictionary:
		return {}

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_run_tests()
	_cleanup()
	print("\nHeroContentLoader tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_real_content_file()
	_test_real_content_rpg()
	_test_missing_file()
	_test_invalid_cases()
	_test_invalid_rpg_cases()
	_test_broken_rpg_catalogs()
	_test_custom_valid_hero()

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

func _write_case(payload: Variant) -> bool:
	_cleanup()
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write content test file")
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _valid_hero() -> Dictionary:
	return {"id": "h001", "name": "Рейн", "class": "Воин", "rarity": "R", "hp": 145, "attack": 22, "defense": 8}

func _valid_rpg() -> Dictionary:
	return {
		"race_id": "race_human",
		"class_id": "class_warrior",
		"subclass_id": "subclass_vanguard",
		"background_id": "background_veteran_guard",
		"ability_scores": {"STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 13, "CHA": 8},
		"skills": ["skill_athletics", "skill_perception", "skill_survival"],
		"proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
		"known_spells": [],
		"abilities": ["ability_second_wind"],
		"equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"}
	}

func _test_real_content_rpg() -> void:
	var loader = HeroContentLoader.new()
	var heroes: Array[Dictionary] = loader.load_starting_party()
	_check(heroes.size() == 5 and loader.last_error.is_empty(), "rpg: real content loads")
	if heroes.size() != 5:
		return
	for hero in heroes:
		_check(typeof(hero.get("rpg", null)) == TYPE_DICTIONARY, "rpg: %s has rpg block" % String(hero.get("id", "")))
		_check(typeof(hero.get("life", null)) == TYPE_DICTIONARY, "rpg: %s keeps life block" % String(hero.get("id", "")))
	var first_rpg: Dictionary = heroes[0].get("rpg", {})
	_check(String(first_rpg.get("race_id", "")) == "race_human", "rpg: h001 race human")
	_check(String(first_rpg.get("class_id", "")) == "class_warrior", "rpg: h001 class warrior")
	_check(String(first_rpg.get("subclass_id", "")) == "subclass_vanguard", "rpg: h001 subclass vanguard")
	_check(String(first_rpg.get("background_id", "")) == "background_veteran_guard", "rpg: h001 background")
	_check((first_rpg.get("ability_scores", {}) as Dictionary).size() == 6, "rpg: h001 six ability scores")
	_check((first_rpg.get("abilities", []) as Array) == ["ability_second_wind"], "rpg: h001 abilities at level 1")
	_check(not first_rpg.has("personality"), "rpg: h001 rpg does not mix life")
	_check(not (heroes[0].get("life", {}) as Dictionary).has("race_id"), "rpg: h001 life does not mix rpg")
	var archer_rpg: Dictionary = heroes[1].get("rpg", {})
	_check(String(archer_rpg.get("race_id", "")) == "race_elf" and String(archer_rpg.get("class_id", "")) == "class_archer", "rpg: h002 elf archer")
	_check(String(archer_rpg.get("subclass_id", "")) == "subclass_shadow_master", "rpg: h002 shadow master")
	var mage_rpg: Dictionary = heroes[2].get("rpg", {})
	_check(String(mage_rpg.get("class_id", "")) == "class_mage", "rpg: h003 mage")
	_check(mage_rpg.has("subclass_id") and mage_rpg["subclass_id"] == null, "rpg: h003 no subclass")
	_check((mage_rpg.get("known_spells", []) as Array).size() == 3, "rpg: h003 known spells")
	var support_rpg: Dictionary = heroes[3].get("rpg", {})
	_check(String(support_rpg.get("class_id", "")) == "class_support" and String(support_rpg.get("subclass_id", "")) == "subclass_hearth_keeper", "rpg: h004 support hearth keeper")
	var guardian_rpg: Dictionary = heroes[4].get("rpg", {})
	_check(String(guardian_rpg.get("race_id", "")) == "race_dwarf" and String(guardian_rpg.get("class_id", "")) == "class_guardian", "rpg: h005 dwarf guardian")
	_check(guardian_rpg.has("subclass_id") and guardian_rpg["subclass_id"] == null, "rpg: h005 no subclass")
	_check((guardian_rpg.get("abilities", []) as Array) == ["ability_lay_on_hands"], "rpg: h005 abilities at level 1")
	for index in range(heroes.size()):
		var hero_rpg: Dictionary = heroes[index].get("rpg", {})
		var inv: Array = hero_rpg.get("inventory", [])
		var expected_qty := 2 if String(heroes[index].get("id", "")) == "h004" else 1
		_check(inv.size() == 1 and String((inv[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((inv[0] as Dictionary).get("quantity", 0)) == expected_qty, "rpg: %s starter inventory quantity" % String(heroes[index].get("id", "")))

func _test_real_content_file() -> void:
	var loader = HeroContentLoader.new()
	var heroes: Array[Dictionary] = loader.load_starting_party()
	_check(heroes.size() == 5, "real content: loads 5 heroes")
	_check(loader.last_error.is_empty(), "real content: no error")
	if heroes.size() == 5:
		var first: Dictionary = heroes[0]
		_check(String(first.get("id", "")) == "h001", "real content: first id")
		_check(String(first.get("name", "")) == "Рейн", "real content: first name")
		_check(String(first.get("class", "")) == "Воин", "real content: first class")
		_check(String(first.get("rarity", "")) == "R", "real content: rarity preserved")
		_check(int(first.get("level", 0)) == 1, "real content: default level 1")
		_check(int(first.get("hp", 0)) == 145 and int(first.get("max_hp", 0)) == 145, "real content: hp and max_hp")
		_check(int(first.get("attack", 0)) == 22 and int(first.get("defense", 0)) == 8, "real content: stats")
		_check(bool(first.get("alive", false)), "real content: alive true")
		_check(int(first.get("xp", -1)) == 0, "real content: xp default 0")
		var life: Dictionary = first.get("life", {})
		_check(not life.is_empty(), "real content: life present")
		var personality: Dictionary = life.get("personality", {})
		var traits: Dictionary = personality.get("traits", {})
		var state: Dictionary = life.get("state", {})
		_check(int(traits.get("courage", -1)) == 82, "real content: life trait courage")
		_check(int(traits.get("empathy", -1)) == 55, "real content: life trait empathy")
		_check(not String(personality.get("bio", "")).is_empty(), "real content: life bio present")
		_check(int(state.get("mood", -1)) == 62, "real content: life state mood")
		_check((life.get("memories", []) as Array).is_empty(), "real content: new hero has no memories")
		var goals: Array = life.get("goals", [])
		_check(goals.size() == 1, "real content: first hero has a personal goal")
		if goals.size() == 1:
			var goal: Dictionary = goals[0]
			_check(String(goal.get("id", "")) == "goal_rein_vanguard", "real content: first goal id")
			_check(String(goal.get("trigger", "")) == "battle_victory", "real content: first goal trigger")
			_check(int(goal.get("progress_per_trigger", 0)) == 20, "real content: first goal step")

func _test_missing_file() -> void:
	var loader = HeroContentLoader.new()
	var heroes: Array[Dictionary] = loader.load_starting_party("user://content_tests/missing_heroes.json")
	_check(heroes.is_empty(), "missing: empty result")
	_check(not loader.last_error.is_empty(), "missing: error reported")

func _test_invalid_cases() -> void:
	var loader = HeroContentLoader.new()
	var base_hero := _valid_hero()
	var cases: Array[Dictionary] = []
	cases.append({"name": "root array", "payload": [base_hero]})
	cases.append({"name": "unsupported version", "payload": {"schema_version": 2, "heroes": [base_hero]}})
	cases.append({"name": "missing version", "payload": {"heroes": [base_hero]}})
	cases.append({"name": "heroes not array", "payload": {"schema_version": 1, "heroes": "oops"}})
	cases.append({"name": "empty heroes", "payload": {"schema_version": 1, "heroes": []}})
	var six: Array = []
	for i in range(6):
		var hero := base_hero.duplicate(true)
		hero["id"] = "h%03d" % (i + 1)
		six.append(hero)
	cases.append({"name": "six heroes", "payload": {"schema_version": 1, "heroes": six}})
	cases.append({"name": "hero not object", "payload": {"schema_version": 1, "heroes": ["h001"]}})
	var missing_field := base_hero.duplicate(true)
	missing_field.erase("rarity")
	cases.append({"name": "missing rarity", "payload": {"schema_version": 1, "heroes": [missing_field]}})
	var empty_name := base_hero.duplicate(true)
	empty_name["name"] = "   "
	cases.append({"name": "empty name", "payload": {"schema_version": 1, "heroes": [empty_name]}})
	var string_hp := base_hero.duplicate(true)
	string_hp["hp"] = "145"
	cases.append({"name": "string hp", "payload": {"schema_version": 1, "heroes": [string_hp]}})
	var zero_hp := base_hero.duplicate(true)
	zero_hp["hp"] = 0
	cases.append({"name": "zero hp", "payload": {"schema_version": 1, "heroes": [zero_hp]}})
	var negative_attack := base_hero.duplicate(true)
	negative_attack["attack"] = -1
	cases.append({"name": "negative attack", "payload": {"schema_version": 1, "heroes": [negative_attack]}})
	var duplicate_id := base_hero.duplicate(true)
	cases.append({"name": "duplicate id", "payload": {"schema_version": 1, "heroes": [base_hero, duplicate_id]}})
	var invalid_life := base_hero.duplicate(true)
	invalid_life["life"] = {"personality": {"traits": {"courage": 101}}}
	cases.append({"name": "invalid life trait", "payload": {"schema_version": 1, "heroes": [invalid_life]}})
	var invalid_life_type := base_hero.duplicate(true)
	invalid_life_type["life"] = "brave"
	cases.append({"name": "invalid life type", "payload": {"schema_version": 1, "heroes": [invalid_life_type]}})
	for test_case in cases:
		if not _write_case(test_case["payload"]):
			continue
		var heroes: Array[Dictionary] = loader.load_starting_party(TEST_PATH)
		var case_name := String(test_case["name"])
		_check(heroes.is_empty(), "invalid (%s): empty result" % case_name)
		_check(not loader.last_error.is_empty(), "invalid (%s): error reported" % case_name)

func _test_invalid_rpg_cases() -> void:
	var loader = HeroContentLoader.new()
	var base_hero := _valid_hero()
	var cases: Array[Dictionary] = []
	var not_object := base_hero.duplicate(true)
	not_object["rpg"] = "strong"
	cases.append({"name": "rpg not object", "hero": not_object})
	var unknown_race := base_hero.duplicate(true)
	unknown_race["rpg"] = _valid_rpg()
	unknown_race["rpg"]["race_id"] = "race_missing"
	cases.append({"name": "rpg unknown race", "hero": unknown_race})
	var wrong_subclass := base_hero.duplicate(true)
	wrong_subclass["rpg"] = _valid_rpg()
	wrong_subclass["rpg"]["subclass_id"] = "subclass_hearth_keeper"
	cases.append({"name": "rpg subclass of another class", "hero": wrong_subclass})
	var low_level_ability := base_hero.duplicate(true)
	low_level_ability["rpg"] = _valid_rpg()
	low_level_ability["rpg"]["abilities"] = ["ability_action_surge"]
	cases.append({"name": "rpg ability level requirement", "hero": low_level_ability})
	var foreign_ability := base_hero.duplicate(true)
	foreign_ability["rpg"] = _valid_rpg()
	foreign_ability["rpg"]["abilities"] = ["ability_favored_enemy"]
	cases.append({"name": "rpg ability of another class", "hero": foreign_ability})
	var missing_background_skill := base_hero.duplicate(true)
	missing_background_skill["rpg"] = _valid_rpg()
	missing_background_skill["rpg"]["skills"] = ["skill_athletics", "skill_survival"]
	cases.append({"name": "rpg missing background skill", "hero": missing_background_skill})
	var foreign_skill := base_hero.duplicate(true)
	foreign_skill["rpg"] = _valid_rpg()
	foreign_skill["rpg"]["skills"] = ["skill_athletics", "skill_perception", "skill_arcana"]
	cases.append({"name": "rpg skill not allowed", "hero": foreign_skill})
	var unknown_item := base_hero.duplicate(true)
	unknown_item["rpg"] = _valid_rpg()
	unknown_item["rpg"]["equipment"]["weapon"] = "item_missing"
	cases.append({"name": "rpg unknown item", "hero": unknown_item})
	var wrong_weapon_slot := base_hero.duplicate(true)
	wrong_weapon_slot["rpg"] = _valid_rpg()
	wrong_weapon_slot["rpg"]["equipment"]["weapon"] = "item_leather_armor"
	cases.append({"name": "rpg wrong weapon slot", "hero": wrong_weapon_slot})
	var unknown_field := base_hero.duplicate(true)
	unknown_field["rpg"] = _valid_rpg()
	unknown_field["rpg"]["extra"] = true
	cases.append({"name": "rpg unknown field", "hero": unknown_field})
	var missing_field := base_hero.duplicate(true)
	missing_field["rpg"] = _valid_rpg()
	missing_field["rpg"].erase("equipment")
	cases.append({"name": "rpg missing equipment", "hero": missing_field})
	var bad_score := base_hero.duplicate(true)
	bad_score["rpg"] = _valid_rpg()
	bad_score["rpg"]["ability_scores"]["STR"] = 99
	cases.append({"name": "rpg ability score out of range", "hero": bad_score})
	for test_case in cases:
		var payload := {"schema_version": 1, "heroes": [test_case["hero"]]}
		if not _write_case(payload):
			continue
		var heroes: Array[Dictionary] = loader.load_starting_party(TEST_PATH)
		var case_name := String(test_case["name"])
		_check(heroes.is_empty(), "invalid rpg (%s): empty result" % case_name)
		_check(not loader.last_error.is_empty(), "invalid rpg (%s): error reported" % case_name)
		_check(loader.last_error.contains("rpg"), "invalid rpg (%s): error context" % case_name)

func _test_broken_rpg_catalogs() -> void:
	var loader = HeroContentLoader.new()
	loader._rpg_loader = BrokenRpgLoader.new()
	var heroes: Array[Dictionary] = loader.load_starting_party()
	_check(heroes.is_empty(), "broken rpg catalogs: real content rejected")
	_check(loader.last_error.contains("RPG-каталоги"), "broken rpg catalogs: error mentions RPG catalogs")
	var legacy_payload := {"schema_version": 1, "heroes": [_valid_hero()]}
	if not _write_case(legacy_payload):
		return
	var legacy_loader = HeroContentLoader.new()
	legacy_loader._rpg_loader = BrokenRpgLoader.new()
	var legacy_heroes: Array[Dictionary] = legacy_loader.load_starting_party(TEST_PATH)
	_check(legacy_heroes.size() == 1 and legacy_loader.last_error.is_empty(), "broken rpg catalogs: hero without rpg still loads")
	_check(not legacy_heroes.is_empty() and not legacy_heroes[0].has("rpg"), "broken rpg catalogs: legacy hero has no rpg")

func _test_custom_valid_hero() -> void:
	var payload := {
		"schema_version": 1,
		"heroes": [
			{"id": " h900 ", "name": " Тест ", "class": " Маг ", "rarity": "SR", "hp": 77.0, "attack": 11.0, "defense": 4.0}
		]
	}
	if not _write_case(payload):
		return
	var loader = HeroContentLoader.new()
	var heroes: Array[Dictionary] = loader.load_starting_party(TEST_PATH)
	_check(heroes.size() == 1, "custom: one hero loaded")
	_check(loader.last_error.is_empty(), "custom: no error")
	if heroes.size() == 1:
		var hero: Dictionary = heroes[0]
		_check(String(hero.get("id", "")) == "h900", "custom: id trimmed")
		_check(String(hero.get("name", "")) == "Тест", "custom: name trimmed")
		_check(int(hero.get("hp", 0)) == 77 and int(hero.get("max_hp", 0)) == 77, "custom: float numbers normalized")
		_check(typeof(hero.get("hp")) == TYPE_INT, "custom: hp is int")
		_check(int(hero.get("level", 0)) == 1 and bool(hero.get("alive", false)), "custom: defaults set")
		_check(not hero.has("rpg"), "custom: legacy hero without rpg stays without rpg")
		var default_life: Dictionary = hero.get("life", {})
		_check(not default_life.is_empty(), "custom: default life added")
		_check(int((default_life.get("state", {}) as Dictionary).get("mood", -1)) == 50, "custom: default life mood")
		_check((default_life.get("goals", []) as Array).is_empty(), "custom: default life has no goals")
	var with_rpg_payload := {
		"schema_version": 1,
		"heroes": [
			{
				"id": "h901",
				"name": "Рейн II",
				"class": "Воин",
				"rarity": "R",
				"hp": 120,
				"attack": 20,
				"defense": 7,
				"rpg": _valid_rpg()
			}
		]
	}
	if not _write_case(with_rpg_payload):
		return
	var rpg_loader = HeroContentLoader.new()
	var rpg_heroes: Array[Dictionary] = rpg_loader.load_starting_party(TEST_PATH)
	_check(rpg_heroes.size() == 1 and rpg_loader.last_error.is_empty(), "custom rpg: hero with rpg loads")
	if rpg_heroes.size() == 1:
		var rpg_hero: Dictionary = rpg_heroes[0]
		_check(typeof(rpg_hero.get("rpg", null)) == TYPE_DICTIONARY, "custom rpg: rpg block present")
		_check(String((rpg_hero.get("rpg", {}) as Dictionary).get("class_id", "")) == "class_warrior", "custom rpg: class normalized")
