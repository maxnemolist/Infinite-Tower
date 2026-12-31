extends SceneTree

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

const TEST_DIR := "user://content_tests"
const TEST_PATH := "user://content_tests/heroes_case.json"

var _passed := 0
var _failed := 0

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
	_test_missing_file()
	_test_invalid_cases()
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
		var default_life: Dictionary = hero.get("life", {})
		_check(not default_life.is_empty(), "custom: default life added")
		_check(int((default_life.get("state", {}) as Dictionary).get("mood", -1)) == 50, "custom: default life mood")
		_check((default_life.get("goals", []) as Array).is_empty(), "custom: default life has no goals")
