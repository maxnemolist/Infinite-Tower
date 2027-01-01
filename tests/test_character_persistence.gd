extends SceneTree

const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://save_manager_tests"
const TEST_PATH := "user://save_manager_tests/character_life_persistence.json"

var _passed := 0
var _failed := 0
var _service = CharacterLifeService.new()

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nCharacterPersistence tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_content_hero_life_roundtrip()
	_test_legacy_save_gets_default_life()
	_test_legacy_goal_format_normalized()
	_test_invalid_life_is_rejected()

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
		if file_name.begins_with("character_life_persistence.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_raw(text: String) -> bool:
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write persistence test file")
		return false
	file.store_string(text)
	file.close()
	return true

func _legacy_hero() -> Dictionary:
	return {
		"id": "h001",
		"name": "Рейн",
		"class": "Воин",
		"level": 1,
		"hp": 145,
		"max_hp": 145,
		"attack": 22,
		"defense": 8,
		"alive": true,
		"xp": 0
	}

func _test_content_hero_life_roundtrip() -> void:
	_cleanup()
	var loader = HeroContentLoader.new()
	var party: Array[Dictionary] = loader.load_starting_party()
	_check(party.size() == 5, "roundtrip: content party loaded")
	if party.size() != 5:
		return
	var hero: Dictionary = party[0]
	_check(String(hero["id"]) == "h001", "roundtrip: first hero")
	_check(int(hero["life"]["personality"]["traits"]["courage"]) == 82, "roundtrip: loaded trait courage")
	_check(not String(hero["life"]["personality"]["bio"]).is_empty(), "roundtrip: loaded bio")
	_check(int(hero["life"]["state"]["mood"]) == 62, "roundtrip: loaded state mood")
	_check(_service.apply_event(hero, {"type": "commander_praise", "game_time": 1})["applied"], "roundtrip: praise applied")
	_check(_service.apply_event(hero, {"type": "battle_victory", "participants": ["h002"], "game_time": 2})["applied"], "roundtrip: victory applied")
	_check(_service.update_relationship(hero, "h002", {"trust": 15, "respect": 5}), "roundtrip: relationship updated")
	var manager = SaveManagerScript.new(TEST_PATH)
	_check(manager.save_game({"heroes": party, "floor": 2, "gold": 140}), "roundtrip: save succeeds")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "roundtrip: load OK")
	_check(int(loaded.get("schema_version", 0)) == 3, "roundtrip: schema_version 3")
	_check(String((loaded.get("exploration", {}) as Dictionary).get("location_ref", "")) == "floors/camp_foothold", "roundtrip: exploration section default present")
	var loaded_heroes: Array = loaded.get("heroes", [])
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет 4 в отряде + h005 в резерве.
	_check(loaded_heroes.size() == 4 and (loaded.get("reserve", []) as Array).size() == 1, "roundtrip: hero count preserved (4 party + 1 reserve)")
	if loaded_heroes.size() == 4:
		var loaded_hero: Dictionary = loaded_heroes[0]
		var life: Dictionary = loaded_hero.get("life", {})
		_check(not life.is_empty(), "roundtrip: life preserved")
		var personality: Dictionary = life.get("personality", {})
		_check(int((personality.get("traits", {}) as Dictionary).get("courage", -1)) == 82, "roundtrip: trait preserved")
		_check(not String(personality.get("bio", "")).is_empty(), "roundtrip: bio preserved")
		var state: Dictionary = life.get("state", {})
		_check(int(state.get("mood", 0)) == 72, "roundtrip: state change preserved")
		_check(int(state.get("trust_in_commander", 0)) == 64, "roundtrip: trust change preserved")
		var memories: Array = life.get("memories", [])
		_check(memories.size() == 2, "roundtrip: two memories preserved")
		if memories.size() == 2:
			_check(String((memories[0] as Dictionary).get("type", "")) == "recognition", "roundtrip: first memory type")
			_check(String((memories[1] as Dictionary).get("type", "")) == "victory", "roundtrip: second memory type")
		var rels: Dictionary = life.get("relationships", {})
		_check(rels.has("h002"), "roundtrip: relationship preserved")
		if rels.has("h002"):
			var rel: Dictionary = rels["h002"]
			_check(int(rel.get("trust", 0)) == 15 and int(rel.get("respect", 0)) == 5, "roundtrip: relationship values preserved")
		var goals: Array = life.get("goals", [])
		_check(goals.size() == 1, "roundtrip: goal preserved")
		if goals.size() == 1:
			var goal: Dictionary = goals[0]
			_check(String(goal.get("id", "")) == "goal_rein_vanguard", "roundtrip: goal id preserved")
			_check(int(goal.get("progress", -1)) == 20, "roundtrip: goal progress preserved")
			_check(String(goal.get("trigger", "")) == "battle_victory", "roundtrip: goal trigger preserved")
			_check(int(goal.get("progress_per_trigger", -1)) == 20, "roundtrip: goal trigger step preserved")

func _test_legacy_save_gets_default_life() -> void:
	_cleanup()
	var legacy := {"version": 1, "heroes": [_legacy_hero()], "floor": 3, "gold": 120}
	if not _write_raw(JSON.stringify(legacy)):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "legacy: load OK")
	var loaded_heroes: Array = loaded.get("heroes", [])
	_check(loaded_heroes.size() == 1, "legacy: one hero")
	if loaded_heroes.size() == 1:
		var life: Dictionary = (loaded_heroes[0] as Dictionary).get("life", {})
		_check(not life.is_empty(), "legacy: default life added")
		_check(int((life.get("personality", {}) as Dictionary).get("traits", {}).get("courage", -1)) == 50, "legacy: default trait")
		_check(int((life.get("state", {}) as Dictionary).get("mood", -1)) == 50, "legacy: default mood")
		_check((life.get("memories", []) as Array).is_empty(), "legacy: default empty memories")
	_check(manager.save_game({"heroes": loaded_heroes, "floor": 3, "gold": 120}), "legacy: save with life succeeds")
	var reloaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "legacy: reload OK")
	var reloaded_heroes: Array = reloaded.get("heroes", [])
	_check(reloaded_heroes.size() == 1 and (reloaded_heroes[0] as Dictionary).has("life"), "legacy: life persisted after migration")

func _test_legacy_goal_format_normalized() -> void:
	_cleanup()
	var hero := _legacy_hero()
	hero["life"] = {
		"goals": [{"id": "g_old", "title": "Старая цель", "description": "Без триггера", "progress": 40, "status": "active"}]
	}
	if not _write_raw(JSON.stringify({"version": 1, "heroes": [hero], "floor": 1, "gold": 100})):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "legacy goal: load OK")
	var loaded_heroes: Array = loaded.get("heroes", [])
	_check(loaded_heroes.size() == 1, "legacy goal: one hero")
	if loaded_heroes.size() == 1:
		var goals: Array = ((loaded_heroes[0] as Dictionary).get("life", {}) as Dictionary).get("goals", [])
		_check(goals.size() == 1, "legacy goal: goal preserved")
		if goals.size() == 1:
			var goal: Dictionary = goals[0]
			_check(String(goal.get("id", "")) == "g_old", "legacy goal: id preserved")
			_check(int(goal.get("progress", -1)) == 40, "legacy goal: progress preserved")
			_check(String(goal.get("trigger", "x")) == "" and int(goal.get("progress_per_trigger", -1)) == 0, "legacy goal: trigger defaults normalized")
	_check(manager.save_game({"heroes": loaded_heroes, "floor": 1, "gold": 100}), "legacy goal: save succeeds")
	_check(manager.load_game().get("heroes", []).size() == 1, "legacy goal: reload OK")

func _test_invalid_life_is_rejected() -> void:
	_cleanup()
	var invalid_hero := _legacy_hero()
	invalid_hero["life"] = {"personality": {"traits": {"courage": 101}}}
	var raw_save := {"version": 1, "heroes": [invalid_hero], "floor": 1, "gold": 100}
	if not _write_raw(JSON.stringify(raw_save)):
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "invalid life: load returns empty")
	_check(manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "invalid life: status INVALID_STRUCTURE")
	_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "invalid life: file archived")
	var save_manager = SaveManagerScript.new(TEST_PATH + ".save_invalid")
	_check(not save_manager.save_game({"heroes": [invalid_hero], "floor": 1, "gold": 100}), "invalid life: save_game returns false")
	_check(save_manager.last_save_error.contains("личности"), "invalid life: save error mentions character life")
	_check(not FileAccess.file_exists(TEST_PATH + ".save_invalid"), "invalid life: no save file written")
