extends SceneTree

const SaveManager = preload("res://scripts/core/save_manager.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")

const TEST_DIR := "user://rpg_persistence_tests"
const TEST_PATH := "user://rpg_persistence_tests/save_rpg.json"
const TEST_PATH_SESSION := "user://rpg_persistence_tests/session_rpg.json"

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
	print("\nRpgPersistence tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_save_manager_roundtrip_with_rpg()
	_test_save_manager_rejects_invalid_rpg()
	_test_legacy_saves_without_rpg()
	_test_null_rpg_normalized_away()
	_test_future_schema_unsupported()
	_test_game_session_legacy_rpg_migration()
	_test_game_session_keeps_existing_rpg()
	_test_game_session_unknown_hero_has_no_rpg()
	_test_new_session_has_rpg_and_roundtrip()
	_test_legacy_party_has_rpg_and_roundtrip()
	_test_v2_save_without_inventory()
	_test_game_session_consumes_inventory()
	_test_restock_inventory()
	_test_purchase_inventory()
	_test_item_transfer_sell_grant()
	_test_broken_rpg_catalogs()
	_test_level_cap()
	_test_null_rpg_on_disk()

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

func _write_raw(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write %s" % path)
		return false
	file.store_string(text)
	file.close()
	return true

func _read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_failed += 1
		printerr("FAIL: unable to parse %s" % path)
		return {}
	return parsed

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
		"equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"},
		"inventory": [{"item_id": "item_restoration_draught", "quantity": 2.0}]
	}

func _hero_with_rpg(hero_id: String = "h001", level: int = 1) -> Dictionary:
	var hero := {
		"id": hero_id,
		"name": "Рейн",
		"class": "Воин",
		"level": level,
		"hp": 145,
		"max_hp": 145,
		"attack": 22,
		"defense": 8,
		"alive": true,
		"xp": 0
	}
	if hero_id == "h001":
		hero["rpg"] = _valid_rpg()
	return hero

func _legacy_hero(hero_id: String = "h001") -> Dictionary:
	return {
		"id": hero_id,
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

func _state(hero: Dictionary) -> Dictionary:
	return {"heroes": [hero], "floor": 1, "gold": 100, "guild_time": 0}

func _legacy_party() -> Array[Dictionary]:
	return HeroContentLoader.new().load_starting_party()

# Legacy (pre solo-start) session state: 5 fixed content heroes and unlocked guild.
func _legacy_session():
	# Этап N2: активный отряд — 4 героя (лимит 5→4): h001..h004.
	# Для проверок h005 используется _legacy_session_with([0, 1, 2, 4]).
	return _legacy_session_with([0, 1, 2, 3])

func _legacy_session_with(indices: Array):
	var session = GameSession.new(TEST_PATH_SESSION)
	session.load_or_create()
	session.heroes.clear()
	var legacy_entries: Array[Dictionary] = _legacy_party()
	for legacy_index in indices:
		if int(legacy_index) < legacy_entries.size():
			session.heroes.append(legacy_entries[int(legacy_index)].duplicate(true))
	session.solo_start = false
	session.starter_seed = 0
	return session

func _test_save_manager_roundtrip_with_rpg() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	var hero := _hero_with_rpg("h001", 1)
	_check(manager.save_game(_state(hero)), "roundtrip: save with rpg succeeds")
	_check(FileAccess.file_exists(TEST_PATH), "roundtrip: save file written")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "roundtrip: load OK")
	_check(int(loaded.get("schema_version", 0)) == 3, "roundtrip: schema_version 3")
	var heroes: Array = loaded.get("heroes", [])
	_check(heroes.size() == 1, "roundtrip: one hero loaded")
	if heroes.size() == 1:
		var loaded_hero: Dictionary = heroes[0]
		var rpg: Dictionary = loaded_hero.get("rpg", {})
		_check(not rpg.is_empty(), "roundtrip: rpg present")
		_check(String(rpg.get("race_id", "")) == "race_human", "roundtrip: race preserved")
		_check(String(rpg.get("class_id", "")) == "class_warrior", "roundtrip: class preserved")
		_check(String(rpg.get("subclass_id", "")) == "subclass_vanguard", "roundtrip: subclass preserved")
		_check(String(rpg.get("background_id", "")) == "background_veteran_guard", "roundtrip: background preserved")
		_check((rpg.get("ability_scores", {}) as Dictionary).size() == 6, "roundtrip: ability scores preserved")
		_check((rpg.get("abilities", []) as Array) == ["ability_second_wind"], "roundtrip: abilities preserved")
		_check(String((rpg.get("equipment", {}) as Dictionary).get("weapon", "")) == "item_guard_blade", "roundtrip: equipment preserved")
		var inventory: Array = rpg.get("inventory", [])
		_check(inventory.size() == 1 and String((inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught", "roundtrip: inventory preserved")
		_check(typeof((inventory[0] as Dictionary).get("quantity")) == TYPE_INT and int((inventory[0] as Dictionary).get("quantity")) == 2, "roundtrip: inventory quantity normalized to int")
		var life: Dictionary = loaded_hero.get("life", {})
		_check(not life.is_empty(), "roundtrip: life still present")
		_check(not rpg.has("personality") and not life.has("rpg"), "roundtrip: life and rpg stay separate")
	var raw_file := _read_json(TEST_PATH)
	_check(int(raw_file.get("schema_version", 0)) == 3, "roundtrip: file schema 3")
	_check(not ((raw_file.get("heroes", []) as Array)[0] as Dictionary).get("rpg", {}).is_empty(), "roundtrip: file stores rpg")
	_cleanup()

func _test_save_manager_rejects_invalid_rpg() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	var bad_hero := _hero_with_rpg("h001", 1)
	(bad_hero["rpg"] as Dictionary)["race_id"] = "race_missing"
	_check(not manager.save_game(_state(bad_hero)), "invalid rpg: save rejected")
	_check(manager.last_save_error.contains("rpg"), "invalid rpg: save error mentions rpg")
	_check(not FileAccess.file_exists(TEST_PATH), "invalid rpg: no file written")
	var high_level_ability := _hero_with_rpg("h001", 1)
	(high_level_ability["rpg"] as Dictionary)["abilities"] = ["ability_action_surge"]
	_check(not manager.save_game(_state(high_level_ability)), "invalid rpg: ability level requirement rejected")
	var level_two := _hero_with_rpg("h001", 2)
	(level_two["rpg"] as Dictionary)["abilities"] = ["ability_second_wind", "ability_action_surge"]
	var level_two_manager = SaveManager.new(TEST_PATH)
	_check(level_two_manager.save_game(_state(level_two)), "invalid rpg: level 2 action surge accepted")
	_cleanup()
	var raw := {
		"version": 1,
		"schema_version": 2,
		"heroes": [bad_hero],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(raw)):
		return
	var load_manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = load_manager.load_game()
	_check(loaded.is_empty(), "invalid rpg: crafted save load rejected")
	_check(load_manager.last_load_status == SaveManager.LOAD_INVALID_STRUCTURE, "invalid rpg: INVALID_STRUCTURE status")
	_check(not load_manager.last_archived_path.is_empty() and FileAccess.file_exists(load_manager.last_archived_path), "invalid rpg: bad save archived")
	_cleanup()

func _test_legacy_saves_without_rpg() -> void:
	_cleanup()
	var legacy_v1 := {
		"version": 1,
		"schema_version": 1,
		"heroes": [_legacy_hero("h001")],
		"floor": 2,
		"gold": 150
	}
	if not _write_raw(TEST_PATH, JSON.stringify(legacy_v1)):
		return
	var manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "legacy v1: loads OK")
	_check(int(loaded.get("schema_version", 0)) == 3, "legacy v1: migrated to schema 3")
	var heroes: Array = loaded.get("heroes", [])
	_check(heroes.size() == 1 and not (heroes[0] as Dictionary).has("rpg"), "legacy v1: hero has no rpg")
	_check(manager.save_game({"heroes": loaded["heroes"], "floor": loaded["floor"], "gold": loaded["gold"]}), "legacy v1: save after migration succeeds")
	var saved := _read_json(TEST_PATH)
	_check(int(saved.get("schema_version", 0)) == 3, "legacy v1: saved as schema 3")
	_check(not ((saved.get("heroes", []) as Array)[0] as Dictionary).has("rpg"), "legacy v1: rpg stays optional")
	var reloaded: Dictionary = SaveManager.new(TEST_PATH).load_game()
	_check(not reloaded.is_empty() and not ((reloaded.get("heroes", []) as Array)[0] as Dictionary).has("rpg"), "legacy v1: reload keeps no rpg")
	_cleanup()
	var legacy_v0 := {
		"version": 1,
		"heroes": [_legacy_hero("h001")],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(legacy_v0)):
		return
	var manager_v0 = SaveManager.new(TEST_PATH)
	var loaded_v0: Dictionary = manager_v0.load_game()
	_check(manager_v0.last_load_status == SaveManager.LOAD_OK and int(loaded_v0.get("schema_version", 0)) == 3, "legacy v0: migrates to schema 3")
	_cleanup()

func _test_null_rpg_normalized_away() -> void:
	_cleanup()
	var hero := _legacy_hero("h001")
	hero["rpg"] = null
	var manager = SaveManager.new(TEST_PATH)
	_check(manager.save_game(_state(hero)), "null rpg: save accepted")
	var loaded: Dictionary = manager.load_game()
	var heroes: Array = loaded.get("heroes", [])
	_check(heroes.size() == 1 and not (heroes[0] as Dictionary).has("rpg"), "null rpg: normalized away")
	var raw := _read_json(TEST_PATH)
	_check(not ((raw.get("heroes", []) as Array)[0] as Dictionary).has("rpg"), "null rpg: not persisted")
	_cleanup()

func _test_future_schema_unsupported() -> void:
	_cleanup()
	var future := {
		"version": 1,
		"schema_version": 4,
		"heroes": [_hero_with_rpg("h001", 1)],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(future)):
		return
	var manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "future schema: load empty")
	_check(manager.last_load_status == SaveManager.LOAD_UNSUPPORTED_VERSION, "future schema: unsupported status")
	_check(manager.last_found_version == 4, "future schema: found version 4")
	_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "future schema: archived")
	_cleanup()

func _test_game_session_legacy_rpg_migration() -> void:
	_cleanup()
	var legacy := {
		"version": 1,
		"schema_version": 1,
		"heroes": [_legacy_hero("h001")],
		"floor": 2,
		"gold": 140
	}
	if not _write_raw(TEST_PATH_SESSION, JSON.stringify(legacy)):
		return
	var session = GameSession.new(TEST_PATH_SESSION)
	session.load_or_create()
	_check(session.heroes.size() == 1, "session legacy: one hero")
	if session.heroes.size() == 1:
		var hero: Dictionary = session.heroes[0]
		var rpg: Dictionary = hero.get("rpg", {})
		_check(not rpg.is_empty(), "session legacy: rpg restored from content")
		_check(String(rpg.get("race_id", "")) == "race_human", "session legacy: content race restored")
		_check(String(rpg.get("class_id", "")) == "class_warrior", "session legacy: content class restored")
		_check(String(rpg.get("subclass_id", "")) == "subclass_vanguard", "session legacy: content subclass restored")
		var life: Dictionary = hero.get("life", {})
		_check(not life.is_empty() and int((life.get("personality", {}) as Dictionary).get("traits", {}).get("courage", -1)) == 82, "session legacy: life still migrated")
	_check(session.save_progress(), "session legacy: save after rpg migration succeeds")
	var saved := _read_json(TEST_PATH_SESSION)
	_check(int(saved.get("schema_version", 0)) == 3, "session legacy: file schema 3")
	_check(not ((saved.get("heroes", []) as Array)[0] as Dictionary).get("rpg", {}).is_empty(), "session legacy: rpg persisted")
	var reloaded_session = GameSession.new(TEST_PATH_SESSION)
	reloaded_session.load_or_create()
	_check(reloaded_session.heroes.size() == 1 and not (reloaded_session.heroes[0].get("rpg", {}) as Dictionary).is_empty(), "session legacy: rpg survives reload")
	_cleanup()

func _test_game_session_keeps_existing_rpg() -> void:
	_cleanup()
	var hero := _legacy_hero("h001")
	hero["rpg"] = _valid_rpg()
	(hero["rpg"] as Dictionary)["race_id"] = "race_elf"
	(hero["rpg"] as Dictionary)["skills"] = ["skill_athletics", "skill_perception", "skill_survival"]
	var legacy := {
		"version": 1,
		"schema_version": 1,
		"heroes": [hero],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH_SESSION, JSON.stringify(legacy)):
		return
	var session = GameSession.new(TEST_PATH_SESSION)
	session.load_or_create()
	_check(session.heroes.size() == 1, "session existing rpg: one hero")
	if session.heroes.size() == 1:
		var loaded_rpg: Dictionary = session.heroes[0].get("rpg", {})
		_check(String(loaded_rpg.get("race_id", "")) == "race_elf", "session existing rpg: not overwritten by content")
	_cleanup()

func _test_game_session_unknown_hero_has_no_rpg() -> void:
	_cleanup()
	var legacy := {
		"version": 1,
		"schema_version": 1,
		"heroes": [_legacy_hero("h999")],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH_SESSION, JSON.stringify(legacy)):
		return
	var session = GameSession.new(TEST_PATH_SESSION)
	session.load_or_create()
	_check(session.heroes.size() == 1, "session unknown hero: one hero")
	if session.heroes.size() == 1:
		_check(not session.heroes[0].has("rpg"), "session unknown hero: rpg stays absent")
	_check(session.save_progress(), "session unknown hero: save without rpg succeeds")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1 and not reloaded.heroes[0].has("rpg"), "session unknown hero: reload keeps no rpg")
	_cleanup()

func _test_new_session_has_rpg_and_roundtrip() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH_SESSION)
	session.new_game_seed = 424242
	session.load_or_create()
	_check(session.heroes.size() == 1, "new session: one authored starter hero")
	_check(session.solo_start and session.starter_seed == 424242, "new session: solo start flag and injected seed")
	var starter_id := ""
	var starter_rpg: Dictionary = {}
	if session.heroes.size() == 1:
		var starter: Dictionary = session.heroes[0]
		starter_id = String(starter.get("id", ""))
		# Этап H1: стартовый герой — авторский Магнус из стартового пула.
		_check(starter_id == "magnus", "new session: authored starter id (%s)" % starter_id)
		_check(not starter.has("generation_seed"), "new session: starter is not procedurally generated")
		_check(starter_id != "h001", "new session: starter is not a fixed legacy roster hero")
		var raw_rpg: Variant = starter.get("rpg", null)
		_check(typeof(raw_rpg) == TYPE_DICTIONARY and not (raw_rpg as Dictionary).is_empty(), "new session: starter has rpg")
		if typeof(raw_rpg) == TYPE_DICTIONARY:
			starter_rpg = raw_rpg
			_check(not String(starter_rpg.get("class_id", "")).is_empty() and not String(starter_rpg.get("race_id", "")).is_empty(), "new session: starter rpg has class and race")
		_check(starter.has("life") and not (starter.get("life", {}) as Dictionary).is_empty(), "new session: starter has life")
	_check(session.save_progress(), "new session: save with rpg succeeds")
	var saved := _read_json(TEST_PATH_SESSION)
	_check(int(saved.get("schema_version", 0)) == 3, "new session: schema 3 on disk")
	_check(bool(saved.get("solo_start", false)) and int(saved.get("starter_seed", 0)) == 424242, "new session: solo start flag and seed saved")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1, "new session: one hero after reload")
	_check(reloaded.solo_start and reloaded.starter_seed == 424242, "new session: solo start restored")
	if reloaded.heroes.size() == 1 and not starter_rpg.is_empty():
		_check(String(reloaded.heroes[0].get("id", "")) == starter_id, "new session: hero id survives save/load")
		_check(String((reloaded.heroes[0].get("rpg", {}) as Dictionary).get("class_id", "")) == String(starter_rpg.get("class_id", "")), "new session: rpg survives save/load")
		_check(String((reloaded.heroes[0].get("rpg", {}) as Dictionary).get("race_id", "")) == String(starter_rpg.get("race_id", "")), "new session: rpg race survives save/load")
	_cleanup()

func _test_legacy_party_has_rpg_and_roundtrip() -> void:
	_cleanup()
	var session = _legacy_session()
	_check(session.heroes.size() == 4, "legacy party: four content heroes (party limit 4)")
	_check(not session.solo_start and session.starter_seed == 0, "legacy party: not a solo start")
	var all_have_rpg := true
	for hero in session.heroes:
		if typeof(hero.get("rpg", null)) != TYPE_DICTIONARY or (hero.get("rpg", {}) as Dictionary).is_empty():
			all_have_rpg = false
	_check(all_have_rpg, "legacy party: every hero has rpg")
	_check(String((session.heroes[0].get("rpg", {}) as Dictionary).get("class_id", "")) == "class_warrior", "legacy party: h001 class_warrior")
	_check(session.save_progress(), "legacy party: save with rpg succeeds")
	var saved := _read_json(TEST_PATH_SESSION)
	_check(int(saved.get("schema_version", 0)) == 3, "legacy party: schema 3 on disk")
	_check(not bool(saved.get("solo_start", true)) and int(saved.get("starter_seed", -1)) == 0, "legacy party: legacy flags saved")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 4, "legacy party: four heroes after reload")
	_check(not reloaded.solo_start, "legacy party: legacy flag kept after reload")
	if reloaded.heroes.size() == 4:
		_check(String((reloaded.heroes[0].get("rpg", {}) as Dictionary).get("race_id", "")) == "race_human", "legacy party: rpg survives save/load")
		_check(String((reloaded.heroes[1].get("rpg", {}) as Dictionary).get("race_id", "")) == "race_elf", "legacy party: h002 rpg survives")
	_cleanup()

func _test_v2_save_without_inventory() -> void:
	_cleanup()
	var create_manager = SaveManager.new(TEST_PATH)
	var hero := _hero_with_rpg("h001", 1)
	(hero["rpg"] as Dictionary).erase("inventory")
	_check(create_manager.save_game(_state(hero)), "v2 no inventory: baseline save succeeds")
	var raw := _read_json(TEST_PATH)
	var raw_heroes: Array = raw.get("heroes", [])
	if raw_heroes.is_empty() or typeof((raw_heroes[0] as Dictionary).get("rpg", null)) != TYPE_DICTIONARY:
		_check(false, "v2 no inventory: baseline file has hero rpg")
		_cleanup()
		return
	var raw_rpg: Dictionary = (raw_heroes[0] as Dictionary)["rpg"]
	_check(raw_rpg.has("inventory"), "v2 no inventory: baseline save already normalizes inventory")
	raw_rpg.erase("inventory")
	if not _write_raw(TEST_PATH, JSON.stringify(raw)):
		_cleanup()
		return
	var manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "v2 no inventory: old file without inventory loads OK")
	var loaded_heroes: Array = loaded.get("heroes", [])
	var loaded_rpg: Dictionary = (loaded_heroes[0] as Dictionary).get("rpg", {}) if not loaded_heroes.is_empty() else {}
	_check(loaded_rpg.has("inventory") and (loaded_rpg.get("inventory", []) as Array).is_empty(), "v2 no inventory: normalizes to empty array")
	_check(manager.save_game({"heroes": loaded.get("heroes", []), "floor": loaded.get("floor", 1), "gold": loaded.get("gold", 0), "guild_time": loaded.get("guild_time", 0)}), "v2 no inventory: resave succeeds")
	var saved := _read_json(TEST_PATH)
	var saved_heroes: Array = saved.get("heroes", [])
	var saved_rpg: Dictionary = (saved_heroes[0] as Dictionary).get("rpg", {}) if not saved_heroes.is_empty() else {}
	_check(saved_rpg.has("inventory") and (saved_rpg.get("inventory", []) as Array).is_empty(), "v2 no inventory: stays empty after resave")
	_cleanup()

func _test_game_session_consumes_inventory() -> void:
	_cleanup()
	# Отряд из 4: h001, h002, h004, h005 (h004 в слоте 2, h005 в слоте 3).
	var session = _legacy_session_with([0, 1, 3, 4])
	var rules := {"reward_base_gold": 0, "reward_gold_per_floor": 0, "reward_base_xp": 0, "reward_xp_per_floor": 0}
	_check(int(((session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "consume: h001 starts with 1 draught")
	_check(int(((session.heroes[2]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2, "consume: h004 starts with 2 draughts")
	var result: Dictionary = session.apply_battle_result(true, rules, {
		"h001": {"item_restoration_draught": 1},
		" h004 ": {"item_restoration_draught": 1},
		"h005": {"item_restoration_draught": 1.0},
		"h999": {"item_restoration_draught": 1},
		"h002": {"item_missing": 1, "item_restoration_draught": 0}
	})
	var spent: Array = result.get("consumables_spent", [])
	_check(spent.size() == 3 and int(result.get("consumables_spent_total", 0)) == 3, "consume: three draughts recorded")
	var names_by_hero := {}
	for entry in spent:
		names_by_hero[String((entry as Dictionary).get("hero_id", ""))] = entry
	_check(names_by_hero.has("h001") and names_by_hero.has("h004") and names_by_hero.has("h005"), "consume: records for valid heroes only")
	if names_by_hero.has("h001"):
		var first_record: Dictionary = names_by_hero["h001"]
		_check(String(first_record.get("hero_name", "")) == "Рейн" and String(first_record.get("item_name", "")) == "Настой восстановления" and int(first_record.get("quantity", 0)) == 1, "consume: record has hero/item names and quantity")
	_check((session.heroes[0]["rpg"]["inventory"] as Array).is_empty(), "consume: h001 inventory depleted")
	var h004_inventory: Array = session.heroes[2]["rpg"]["inventory"]
	_check(h004_inventory.size() == 1 and int((h004_inventory[0] as Dictionary).get("quantity", 0)) == 1, "consume: h004 keeps one draught")
	_check((session.heroes[3]["rpg"]["inventory"] as Array).is_empty(), "consume: integral float usage accepted")
	_check(int(((session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "consume: unknown/zero usage ignored for h002")
	_check(session.save_progress(), "consume: save with reduced inventory succeeds")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check((reloaded.heroes[0]["rpg"]["inventory"] as Array).is_empty(), "consume: depleted inventory survives reload")
	_check(int(((reloaded.heroes[2]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "consume: reduced quantity survives reload")
	# Defeat consumes as well; overspend is clamped to available amount.
	var floor_before: int = int(reloaded.floor_number)
	var gold_before: int = int(reloaded.gold)
	var defeat_result: Dictionary = reloaded.apply_battle_result(false, rules, {"h004": {"item_restoration_draught": 5}})
	var defeat_spent: Array = defeat_result.get("consumables_spent", [])
	_check(defeat_spent.size() == 1 and int((defeat_spent[0] as Dictionary).get("quantity", 0)) == 1, "consume: defeat consumes and clamps to available")
	_check((reloaded.heroes[3]["rpg"]["inventory"] as Array).is_empty(), "consume: h004 inventory depleted after defeat")
	_check(reloaded.floor_number == floor_before and reloaded.gold == gold_before, "consume: defeat keeps floor and gold")
	# Invalid usage shapes are ignored safely; default call keeps inventory untouched.
	var untouched: int = int(((reloaded.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0))
	var invalid_result: Dictionary = reloaded.apply_battle_result(true, rules, {"h002": "bad", "h004": {"item_restoration_draught": -1}, "bad_hero": {"item_restoration_draught": 1}})
	_check((invalid_result.get("consumables_spent", []) as Array).is_empty() and int(invalid_result.get("consumables_spent_total", -1)) == 0, "consume: invalid usage yields empty spent list")
	_check(int(((reloaded.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == untouched, "consume: invalid usage leaves inventory unchanged")
	var default_result: Dictionary = reloaded.apply_battle_result(true, rules)
	_check((default_result.get("consumables_spent", []) as Array).is_empty() and int(((reloaded.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == untouched, "consume: default call without usage keeps inventory")
	_cleanup()
	# Fresh session: repeated calls consume again (documented "one call per battle" contract).
	var repeat_session = _legacy_session()
	_check(int(((repeat_session.heroes[3]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2, "consume repeat: fresh h004 has 2")
	var first_repeat: Dictionary = repeat_session.apply_battle_result(true, rules, {"h004": {"item_restoration_draught": 1}})
	var second_repeat: Dictionary = repeat_session.apply_battle_result(true, rules, {"h004": {"item_restoration_draught": 1}})
	_check(int(first_repeat.get("consumables_spent_total", 0)) == 1 and int(second_repeat.get("consumables_spent_total", 0)) == 1, "consume repeat: each call consumes again")
	_check((repeat_session.heroes[3]["rpg"]["inventory"] as Array).is_empty(), "consume repeat: two calls deplete stack of two")
	for bad_quantity in [1.5, "1", true, NAN]:
		var bad_qty_result: Dictionary = repeat_session.apply_battle_result(true, rules, {"h002": {"item_restoration_draught": bad_quantity}})
		_check((bad_qty_result.get("consumables_spent", []) as Array).is_empty() and int(((repeat_session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "consume invalid quantity %s ignored" % str(bad_quantity))
	(repeat_session.heroes[1]["rpg"] as Dictionary).erase("inventory")
	var no_inv_result: Dictionary = repeat_session.apply_battle_result(true, rules, {"h002": {"item_restoration_draught": 1}})
	_check((no_inv_result.get("consumables_spent", []) as Array).is_empty() and int(no_inv_result.get("consumables_spent_total", -1)) == 0, "consume: hero without inventory yields no spend")
	repeat_session.heroes[2].erase("rpg")
	var no_rpg_result: Dictionary = repeat_session.apply_battle_result(true, rules, {"h003": {"item_restoration_draught": 1}})
	_check((no_rpg_result.get("consumables_spent", []) as Array).is_empty(), "consume: hero without rpg yields no spend")
	_cleanup()

func _test_restock_inventory() -> void:
	_cleanup()
	var rules := {"reward_base_gold": 0, "reward_gold_per_floor": 0, "reward_base_xp": 0, "reward_xp_per_floor": 0}
	var session = _legacy_session()
	for hero in session.heroes:
		if hero.has("rpg") and typeof(hero["rpg"]) == TYPE_DICTIONARY:
			(hero["rpg"] as Dictionary)["inventory"] = []
	# 1) Этаж 2 (не кратен 3): пополнения нет.
	session.floor_number = 2
	var not_multiple: Dictionary = session.apply_battle_result(true, rules)
	_check(int(not_multiple.get("consumables_granted_total", -1)) == 0 and (not_multiple.get("consumables_granted", []) as Array).is_empty(), "restock: floor 2 grants nothing")
	_check(session.floor_number == 3, "restock: victory advances floor to 3")
	# 2) Поражение на этаже 3: пополнения нет.
	var defeat_result: Dictionary = session.apply_battle_result(false, rules)
	_check(int(defeat_result.get("consumables_granted_total", -1)) == 0 and (defeat_result.get("consumables_granted", []) as Array).is_empty(), "restock: defeat on floor 3 grants nothing")
	_check(session.floor_number == 3, "restock: defeat keeps floor 3")
	# 3) Победа на этаже 3: все герои с пустым инвентарём получают по 1 настою.
	var granted_result: Dictionary = session.apply_battle_result(true, rules)
	var granted: Array = granted_result.get("consumables_granted", [])
	_check(granted.size() == 4 and int(granted_result.get("consumables_granted_total", 0)) == 4, "restock: floor 3 victory grants 4 draughts (party limit 4)")
	var granted_by_hero := {}
	for entry in granted:
		var grant: Dictionary = entry
		granted_by_hero[String(grant.get("hero_id", ""))] = grant
		_check(String(grant.get("item_id", "")) == "item_restoration_draught" and String(grant.get("item_name", "")) == "Настой восстановления" and int(grant.get("quantity", 0)) == 1, "restock: grant record fields")
	_check(granted_by_hero.has("h001") and granted_by_hero.has("h002") and granted_by_hero.has("h003") and granted_by_hero.has("h004"), "restock: grants for all four heroes")
	for hero in session.heroes:
		var inventory: Array = (hero["rpg"] as Dictionary).get("inventory", [])
		_check(inventory.size() == 1 and String((inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((inventory[0] as Dictionary).get("quantity", 0)) == 1, "restock: hero %s got one draught" % String(hero.get("id", "")))
	_check(session.floor_number == 4, "restock: floor advances to 4")
	# 4) Повторная победа на этаже 3 с уже имеющимися настоями: ничего не выдаётся.
	session.floor_number = 3
	var idempotent: Dictionary = session.apply_battle_result(true, rules)
	_check(int(idempotent.get("consumables_granted_total", -1)) == 0 and (idempotent.get("consumables_granted", []) as Array).is_empty(), "restock: hero with draught gets nothing")
	# 5) Часть героев с настоями, часть без; не-массив inventory пропускается; отсутствующий inventory создаётся; полный инвентарь пропускается.
	session.floor_number = 3
	(session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 2}]
	(session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	(session.heroes[2]["rpg"] as Dictionary)["inventory"] = "bad"
	(session.heroes[3]["rpg"] as Dictionary).erase("inventory")
	# Этап N2: отряд [h001, h002, h003, h004]: h001 со запасом, h002 пуст, h003 "bad", h004 без inventory.
	(session.heroes[3]["rpg"] as Dictionary).erase("inventory")
	var partial_result: Dictionary = session.apply_battle_result(true, rules)
	var partial_granted: Array = partial_result.get("consumables_granted", [])
	var partial_ids := {}
	for entry in partial_granted:
		partial_ids[String((entry as Dictionary).get("hero_id", ""))] = true
	_check(int(partial_result.get("consumables_granted_total", -1)) == 2 and partial_ids.has("h002") and partial_ids.has("h004"), "restock: only heroes without healing consumables get a draught")
	_check((partial_ids.has("h001") or partial_ids.has("h003")) == false, "restock: stocked/invalid heroes skipped")
	_check(((session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0) == 2, "restock: hero with draught untouched")
	_check((session.heroes[1]["rpg"]["inventory"] as Array).size() == 1 and int(((session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "restock: empty inventory gets one draught")
	_check(typeof(session.heroes[2]["rpg"]["inventory"]) == TYPE_STRING and String(session.heroes[2]["rpg"]["inventory"]) == "bad", "restock: non-array inventory untouched")
	var created_inventory: Variant = (session.heroes[3]["rpg"] as Dictionary).get("inventory", null)
	_check(typeof(created_inventory) == TYPE_ARRAY and (created_inventory as Array).size() == 1 and String(((created_inventory as Array)[0] as Dictionary).get("item_id", "")) == "item_restoration_draught", "restock: missing inventory created with one draught")
	# 6) Герой без rpg пропускается; остальные без лечебных расходников получают настой.
	session.floor_number = 3
	var saved_rpg: Variant = session.heroes[0]["rpg"]
	session.heroes[0].erase("rpg")
	(session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	(session.heroes[2]["rpg"] as Dictionary)["inventory"] = []
	var no_rpg_result: Dictionary = session.apply_battle_result(true, rules)
	var no_rpg_granted: Array = no_rpg_result.get("consumables_granted", [])
	var no_rpg_ids := {}
	for entry in no_rpg_granted:
		no_rpg_ids[String((entry as Dictionary).get("hero_id", ""))] = true
	_check(int(no_rpg_result.get("consumables_granted_total", -1)) == 2 and no_rpg_ids.has("h002") and no_rpg_ids.has("h003") and not no_rpg_ids.has("h001"), "restock: hero without rpg skipped, others granted")
	# 7) Другой лечебный расходник в каталоге тоже считается запасом (не выдаётся настой).
	session.heroes[0]["rpg"] = saved_rpg
	session.floor_number = 3
	var custom_catalogs: Dictionary = session._get_rpg_catalogs().duplicate(true)
	var custom_items: Array = custom_catalogs.get("items", [])
	custom_items.append({"id": "item_test_salve", "name": "Тестовая мазь", "item_type": "potion", "tags": ["consumable"], "heal_dice": "1d4"})
	custom_catalogs["items"] = custom_items
	session._rpg_catalogs = custom_catalogs
	(session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_test_salve", "quantity": 1}]
	(session.heroes[1]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	(session.heroes[2]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	var other_heal_result: Dictionary = session.apply_battle_result(true, rules)
	_check(int(other_heal_result.get("consumables_granted_total", -1)) == 0, "restock: another healing consumable counts as stocked")
	# 8) Недоступные каталоги: пополнение безопасно пропускается.
	session.floor_number = 3
	session._rpg_catalogs = {}
	session._rpg_loader = BrokenRpgLoader.new()
	(session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	var no_catalogs_result: Dictionary = session.apply_battle_result(true, rules)
	_check(int(no_catalogs_result.get("consumables_granted_total", -1)) == 0 and (no_catalogs_result.get("consumables_granted", []) as Array).is_empty(), "restock: unavailable catalogs skip restock")
	_check((session.heroes[1]["rpg"]["inventory"] as Array).is_empty(), "restock: unavailable catalogs leave inventory empty")
	# 9) Форматтер строки журнала.
	var formatter := EventLogFormatter.new()
	var grant_line: String = formatter.format_consumable_granted({"hero_name": "Рейн", "item_name": "Настой восстановления", "quantity": 1})
	_check(grant_line == "Рейн: получено «Настой восстановления» ×1.", "formatter granted: full line")
	var grant_fallback: String = formatter.format_consumable_granted({})
	_check(grant_fallback.is_empty(), "formatter granted: zero quantity hidden")
	var grant_names: String = formatter.format_consumable_granted({"quantity": 2})
	_check(grant_names == "Герой: получено «Предмет» ×2.", "formatter granted: fallback names")
	# 10) Порядок «списание → пополнение» в одном вызове (этаж 3): герой, потративший
	# последний настой, получает новый; герой, у которого остался настой, — нет.
	_cleanup()
	# Отряд [h001, h002, h004, h005]: h004 (слот 2) начинает с 2 настоев, h001 — с 1.
	var order_session = _legacy_session_with([0, 1, 3, 4])
	order_session.floor_number = 3
	var order_result: Dictionary = order_session.apply_battle_result(true, rules, {
		"h001": {"item_restoration_draught": 1},
		"h004": {"item_restoration_draught": 1}
	})
	_check(int(order_result.get("consumables_spent_total", 0)) == 2, "restock order: two draughts spent")
	var order_granted: Array = order_result.get("consumables_granted", [])
	var order_granted_ids := {}
	for entry in order_granted:
		order_granted_ids[String((entry as Dictionary).get("hero_id", ""))] = entry
	_check(order_granted_ids.has("h001") and not order_granted_ids.has("h004") and order_granted.size() == 1, "restock order: hero who spent last draught gets new one, hero with remaining draught does not")
	_check((order_session.heroes[0]["rpg"]["inventory"] as Array).size() == 1 and int(((order_session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "restock order: h001 has one draught after spend and restock")
	_check((order_session.heroes[2]["rpg"]["inventory"] as Array).size() == 1 and int(((order_session.heroes[2]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "restock order: h004 keeps remaining draught")
	# 11) Roundtrip выданного настоя через сохранение/загрузку.
	_cleanup()
	var roundtrip_session = _legacy_session()
	roundtrip_session.floor_number = 3
	for hero in roundtrip_session.heroes:
		(hero["rpg"] as Dictionary)["inventory"] = []
	var roundtrip_result: Dictionary = roundtrip_session.apply_battle_result(true, rules)
	_check(int(roundtrip_result.get("consumables_granted_total", 0)) == 4, "restock roundtrip: four draughts granted")
	_check(roundtrip_session.save_progress(), "restock roundtrip: save with granted draughts succeeds")
	var roundtrip_reloaded = GameSession.new(TEST_PATH_SESSION)
	roundtrip_reloaded.load_or_create()
	var roundtrip_ok: bool = roundtrip_reloaded.heroes.size() == 4
	if roundtrip_ok:
		for hero in roundtrip_reloaded.heroes:
			var inventory: Array = (hero["rpg"] as Dictionary).get("inventory", [])
			if inventory.size() != 1 or String((inventory[0] as Dictionary).get("item_id", "")) != "item_restoration_draught" or int((inventory[0] as Dictionary).get("quantity", 0)) != 1:
				roundtrip_ok = false
	_check(roundtrip_ok, "restock roundtrip: granted draughts survive save/load for all heroes")
	# 12) Герой с пустым id или пустым rpg пропускается.
	roundtrip_reloaded.floor_number = 3
	for hero in roundtrip_reloaded.heroes:
		(hero["rpg"] as Dictionary)["inventory"] = []
	roundtrip_reloaded.heroes[0]["id"] = "  "
	roundtrip_reloaded.heroes[2]["rpg"] = {}
	var skip_result: Dictionary = roundtrip_reloaded.apply_battle_result(true, rules)
	var skip_granted: Array = skip_result.get("consumables_granted", [])
	var skip_ids := {}
	for entry in skip_granted:
		skip_ids[String((entry as Dictionary).get("hero_id", ""))] = true
	_check(skip_granted.size() == 2 and int(skip_result.get("consumables_granted_total", 0)) == 2, "restock skip: blank id and empty rpg heroes skipped")
	_check(not skip_ids.has("") and skip_ids.has("h002") and skip_ids.has("h004"), "restock skip: only valid heroes granted")
	_check((roundtrip_reloaded.heroes[2]["rpg"] as Dictionary).is_empty(), "restock skip: empty rpg untouched")
	_check((roundtrip_reloaded.heroes[0]["rpg"]["inventory"] as Array).is_empty(), "restock skip: blank id hero inventory untouched")
	_cleanup()

func _test_purchase_inventory() -> void:
	_cleanup()
	var session = _legacy_session()
	# 1) Базовая покупка: h001 (1 настой) → 2, золото 100 → 50.
	var buy1: Dictionary = session.buy_item("h001")
	_check(bool(buy1.get("ok", false)) and String(buy1.get("reason", "")) == "", "purchase: basic buy ok")
	_check(String(buy1.get("hero_id", "")) == "h001" and String(buy1.get("hero_name", "")) == "Рейн", "purchase: hero fields")
	_check(String(buy1.get("item_id", "")) == "item_restoration_draught" and String(buy1.get("item_name", "")) == "Настой восстановления", "purchase: item fields")
	_check(int(buy1.get("quantity", 0)) == 1 and int(buy1.get("unit_price", 0)) == 50 and int(buy1.get("total_cost", 0)) == 50, "purchase: price fields")
	_check(int(buy1.get("gold", -1)) == 50 and session.gold == 50, "purchase: gold deducted")
	_check(int(buy1.get("quantity_after", -1)) == 2, "purchase: quantity_after")
	var inventory: Array = session.heroes[0]["rpg"]["inventory"]
	_check(inventory.size() == 1 and int((inventory[0] as Dictionary).get("quantity", 0)) == 2, "purchase: existing stack incremented")
	# 2) Покупка 2 шт. с пустым инвентарём и trim id: новый стек, 100 золота.
	(session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	session.gold = 200
	var buy2: Dictionary = session.buy_item(" h002 ", " item_restoration_draught ", 2)
	_check(bool(buy2.get("ok", false)) and int(buy2.get("quantity", 0)) == 2 and int(buy2.get("total_cost", 0)) == 100 and session.gold == 100, "purchase: quantity 2 costs 100")
	_check(int(buy2.get("quantity_after", -1)) == 2 and String(buy2.get("hero_id", "")) == "h002", "purchase: trimmed ids and quantity_after")
	var inventory_two: Array = session.heroes[1]["rpg"]["inventory"]
	_check(inventory_two.size() == 1 and String((inventory_two[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((inventory_two[0] as Dictionary).get("quantity", 0)) == 2, "purchase: new stack appended")
	# 3) Отсутствующий inventory создаётся.
	(session.heroes[2]["rpg"] as Dictionary).erase("inventory")
	session.gold = 50
	var buy3: Dictionary = session.buy_item("h003")
	_check(bool(buy3.get("ok", false)) and session.gold == 0 and int(buy3.get("quantity_after", -1)) == 1, "purchase: missing inventory created")
	var created_inventory: Variant = (session.heroes[2]["rpg"] as Dictionary).get("inventory", null)
	_check(typeof(created_inventory) == TYPE_ARRAY and (created_inventory as Array).size() == 1 and int(((created_inventory as Array)[0] as Dictionary).get("quantity", 0)) == 1, "purchase: created inventory has one draught")
	# 4) Недостаточно золота: отказ без изменений.
	session.gold = 49
	var no_gold: Dictionary = session.buy_item("h002")
	_check(not bool(no_gold.get("ok", true)) and String(no_gold.get("reason", "")) == "not_enough_gold" and int(no_gold.get("total_cost", 0)) == 50 and int(no_gold.get("gold", -1)) == 49, "purchase: insufficient gold rejected")
	_check(session.gold == 49 and int((((session.heroes[1]["rpg"]["inventory"] as Array)[0]) as Dictionary).get("quantity", 0)) == 2, "purchase: failed purchase does not mutate gold or inventory")
	# 5) Невалидное количество.
	session.gold = 1000
	for bad_quantity in [0, -1, 1.5, "1", true, null, 100]:
		var bad_result: Dictionary = session.buy_item("h001", "item_restoration_draught", bad_quantity)
		_check(not bool(bad_result.get("ok", true)) and String(bad_result.get("reason", "")) == "invalid_quantity", "purchase: invalid quantity rejected (%s)" % str(bad_quantity))
	_check(session.gold == 1000 and int((((session.heroes[0]["rpg"]["inventory"] as Array)[0]) as Dictionary).get("quantity", 0)) == 2, "purchase: invalid quantity does not mutate")
	# 6) Неизвестный герой / пустой id.
	_check(String(session.buy_item("h999").get("reason", "")) == "hero_not_found", "purchase: unknown hero rejected")
	_check(String(session.buy_item("  ").get("reason", "")) == "hero_not_found", "purchase: blank hero id rejected")
	# 7) Герой без rpg.
	session.heroes[3].erase("rpg")
	var no_rpg: Dictionary = session.buy_item("h004")
	_check(not bool(no_rpg.get("ok", true)) and String(no_rpg.get("reason", "")) == "hero_without_rpg" and session.gold == 1000, "purchase: hero without rpg rejected")
	session.heroes[3]["rpg"] = {}
	_check(String(session.buy_item("h004").get("reason", "")) == "hero_without_rpg", "purchase: empty rpg rejected")
	# 8) Повреждённый инвентарь: не-массив, не-словарные записи, лишние поля,
	# пустой/неизвестный/нелечебный item_id, дубли, невалидное количество.
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = "bad"
	_check(String(session.buy_item("h004").get("reason", "")) == "invalid_inventory", "purchase: non-array inventory rejected")
	var bad_inventories: Array = [
		["bad", {"item_id": "item_restoration_draught", "quantity": 1}],
		[{"item_id": "item_restoration_draught", "quantity": 1}, {"item_id": "item_restoration_draught", "quantity": 2}],
		[{"item_id": "item_restoration_draught", "quantity": "x"}],
		[{"item_id": "item_restoration_draught", "quantity": 0}],
		[{"item_id": "item_restoration_draught", "quantity": 150}],
		[{"item_id": "item_restoration_draught", "quantity": 1, "extra": true}],
		[{"item_id": "item_scout_lantern", "quantity": 1}],
		[{"item_id": "item_missing", "quantity": 1}],
		[{"item_id": "", "quantity": 1}],
		[{"item_id": 7, "quantity": 1}],
		[{"item_id": "item_restoration_draught"}]
	]
	for bad_inventory in bad_inventories:
		(session.heroes[3]["rpg"] as Dictionary)["inventory"] = (bad_inventory as Array).duplicate(true)
		_check(String(session.buy_item("h004", "item_restoration_draught", 1).get("reason", "")) == "invalid_inventory", "purchase: malformed inventory rejected (%s)" % str(bad_inventory))
	_check(session.gold == 1000, "purchase: inventory errors do not mutate gold")
	# 9) Предел количества в стеке: 98 + 2 → quantity_limit, 98 + 1 → 99.
	(session.heroes[0]["rpg"]["inventory"] as Array)[0]["quantity"] = 98
	var limit_result: Dictionary = session.buy_item("h001", "item_restoration_draught", 2)
	_check(String(limit_result.get("reason", "")) == "quantity_limit" and session.gold == 1000 and int(((session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 98, "purchase: stack limit rejected")
	var limit_ok: Dictionary = session.buy_item("h001", "item_restoration_draught", 1)
	_check(bool(limit_ok.get("ok", false)) and int(limit_ok.get("quantity_after", 0)) == 99 and session.gold == 950, "purchase: stack reaches 99")
	# 10) Неизвестный предмет и непродаваемый предмет.
	_check(String(session.buy_item("h001", "item_missing").get("reason", "")) == "item_not_found", "purchase: unknown item rejected")
	_check(String(session.buy_item("h001", "item_guard_blade").get("reason", "")) == "item_not_purchasable", "purchase: weapon not purchasable")
	_check(String(session.buy_item("h001", "item_scout_lantern").get("reason", "")) == "item_not_purchasable", "purchase: gear not purchasable")
	_check(session.gold == 950, "purchase: unknown/non-purchasable does not mutate gold")
	# 11) Пустой инвентарь + покупка 99 шт.; integral float 1.0 принимается.
	(session.heroes[2]["rpg"] as Dictionary)["inventory"] = []
	session.gold = 5000
	var bulk_buy: Dictionary = session.buy_item("h003", "item_restoration_draught", 99)
	_check(bool(bulk_buy.get("ok", false)) and int(bulk_buy.get("quantity", 0)) == 99 and int(bulk_buy.get("total_cost", 0)) == 4950 and session.gold == 50 and int(bulk_buy.get("quantity_after", 0)) == 99, "purchase: bulk buy 99 succeeds")
	session.gold = 5000
	var float_qty: Dictionary = session.buy_item("h002", "item_restoration_draught", 1.0)
	_check(bool(float_qty.get("ok", false)) and int(float_qty.get("quantity", 0)) == 1 and int(float_qty.get("quantity_after", 0)) == 3 and session.gold == 4950, "purchase: integral float quantity accepted")
	# 12) Кастомные каталоги: некорректная цена, переполнение суммы, полный
	# инвентарь из 8 лечебных расходников, дубль и битое количество чужого стека.
	session.gold = 1000
	var base_catalogs: Dictionary = (session.get_rpg_catalogs() as Dictionary).duplicate(true)
	for bad_price in [0, -5, 1.5, "50", true, null, 3000000000, NAN, INF]:
		var price_catalogs: Dictionary = base_catalogs.duplicate(true)
		for entry in (price_catalogs["items"] as Array):
			if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
				(entry as Dictionary)["value_gp"] = bad_price
		session._rpg_catalogs = price_catalogs
		var price_result: Dictionary = session.buy_item("h001", "item_restoration_draught", 1)
		_check(not bool(price_result.get("ok", true)) and String(price_result.get("reason", "")) == "item_not_purchasable", "purchase: invalid price rejected (%s)" % str(bad_price))
	_check(session.gold == 1000, "purchase: invalid price does not mutate gold")
	var overflow_catalogs: Dictionary = base_catalogs.duplicate(true)
	for entry in (overflow_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["value_gp"] = 50000000
	session._rpg_catalogs = overflow_catalogs
	var overflow_result: Dictionary = session.buy_item("h003", "item_restoration_draught", 99)
	_check(String(overflow_result.get("reason", "")) == "total_cost_limit" and session.gold == 1000, "purchase: total cost overflow rejected")
	var full_catalogs: Dictionary = base_catalogs.duplicate(true)
	for index in range(8):
		(full_catalogs["items"] as Array).append({"id": "item_test_potion_%d" % index, "name": "Тестовый настой %d" % index, "item_type": "potion", "tags": ["consumable"], "heal_dice": "1d4", "stackable": true, "value_gp": 10})
	session._rpg_catalogs = full_catalogs
	var potion_inventory: Array = []
	for index in range(8):
		potion_inventory.append({"item_id": "item_test_potion_%d" % index, "quantity": 1})
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = potion_inventory
	var full_ok_result: Dictionary = session.buy_item("h004", "item_restoration_draught", 1)
	_check(String(full_ok_result.get("reason", "")) == "inventory_full" and session.gold == 1000 and (session.heroes[3]["rpg"]["inventory"] as Array).size() == 8, "purchase: full valid inventory rejected")
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = [
		{"item_id": "item_test_potion_0", "quantity": 1},
		{"item_id": "item_test_potion_0", "quantity": 1}
	]
	_check(String(session.buy_item("h004").get("reason", "")) == "invalid_inventory", "purchase: duplicate other stack rejected")
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_test_potion_0", "quantity": 0}]
	_check(String(session.buy_item("h004").get("reason", "")) == "invalid_inventory", "purchase: malformed other stack quantity rejected")
	(session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_test_potion_0", "quantity": 1}]
	var other_stack_ok: Dictionary = session.buy_item("h004", "item_restoration_draught", 1)
	_check(bool(other_stack_ok.get("ok", false)) and int(other_stack_ok.get("quantity_after", 0)) == 1 and session.gold == 950, "purchase: second valid healing item can be bought")
	# 13) Недоступные каталоги: отказ без изменений.
	session._rpg_catalogs = {}
	session._rpg_loader = BrokenRpgLoader.new()
	var broken_result: Dictionary = session.buy_item("h001")
	_check(not bool(broken_result.get("ok", true)) and String(broken_result.get("reason", "")) == "catalogs_unavailable" and session.gold == 950, "purchase: unavailable catalogs rejected")
	_check(int(((session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 99, "purchase: unavailable catalogs keep inventory")
	# 14) Roundtrip покупки через сохранение/загрузку.
	_cleanup()
	var roundtrip = _legacy_session()
	var roundtrip_buy: Dictionary = roundtrip.buy_item("h002")
	_check(bool(roundtrip_buy.get("ok", false)) and roundtrip.gold == 50 and roundtrip.save_progress(), "purchase roundtrip: buy and save ok")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check(reloaded.gold == 50, "purchase roundtrip: gold persists")
	var reloaded_inventory: Array = (reloaded.heroes[1]["rpg"] as Dictionary).get("inventory", [])
	_check(reloaded_inventory.size() == 1 and String((reloaded_inventory[0] as Dictionary).get("item_id", "")) == "item_restoration_draught" and int((reloaded_inventory[0] as Dictionary).get("quantity", 0)) == 2, "purchase roundtrip: bought draught persists")
	_cleanup()

func _test_item_transfer_sell_grant() -> void:
	# 1) grant: выдача без оплаты.
	_cleanup()
	var grant_session = _legacy_session()
	var grant1: Dictionary = grant_session.grant_item("h001")
	_check(bool(grant1.get("ok", false)) and String(grant1.get("reason", "")) == "", "grant: basic grant ok")
	_check(String(grant1.get("hero_id", "")) == "h001" and String(grant1.get("hero_name", "")) == "Рейн", "grant: hero fields")
	_check(String(grant1.get("item_id", "")) == "item_restoration_draught" and String(grant1.get("item_name", "")) == "Настой восстановления", "grant: item fields")
	_check(int(grant1.get("quantity", 0)) == 1 and int(grant1.get("quantity_after", 0)) == 2 and grant_session.gold == 100, "grant: stack incremented without gold change")
	_check(not grant1.has("gold"), "grant: result has no gold field")
	(grant_session.heroes[1]["rpg"] as Dictionary)["inventory"] = []
	var grant2: Dictionary = grant_session.grant_item(" h002 ", " item_restoration_draught ", 2.0)
	_check(bool(grant2.get("ok", false)) and int(grant2.get("quantity", 0)) == 2 and int(grant2.get("quantity_after", 0)) == 2, "grant: quantity 2 into empty inventory with trimmed ids")
	(grant_session.heroes[2]["rpg"] as Dictionary).erase("inventory")
	var grant3: Dictionary = grant_session.grant_item("h003")
	_check(bool(grant3.get("ok", false)) and int(grant3.get("quantity_after", 0)) == 1, "grant: missing inventory created")
	var created_inventory: Variant = (grant_session.heroes[2]["rpg"] as Dictionary).get("inventory", null)
	_check(typeof(created_inventory) == TYPE_ARRAY and (created_inventory as Array).size() == 1, "grant: created inventory holds one stack")
	_check(grant_session.gold == 100, "grant: gold never changes")
	for bad_quantity in [0, -1, 1.5, "1", true, null, 100]:
		_check(String(grant_session.grant_item("h001", "item_restoration_draught", bad_quantity).get("reason", "")) == "invalid_quantity", "grant: invalid quantity rejected (%s)" % str(bad_quantity))
	_check(String(grant_session.grant_item("h999").get("reason", "")) == "hero_not_found", "grant: unknown hero rejected")
	_check(String(grant_session.grant_item("   ").get("reason", "")) == "hero_not_found", "grant: blank hero id rejected")
	grant_session.heroes[3].erase("rpg")
	_check(String(grant_session.grant_item("h004").get("reason", "")) == "hero_without_rpg", "grant: hero without rpg rejected")
	grant_session.heroes[3]["rpg"] = {}
	_check(String(grant_session.grant_item("h004").get("reason", "")) == "hero_without_rpg", "grant: empty rpg rejected")
	_check(String(grant_session.grant_item("h001", "item_missing").get("reason", "")) == "item_not_found", "grant: unknown item rejected")
	_check(String(grant_session.grant_item("h001", "item_guard_blade").get("reason", "")) == "item_not_allowed", "grant: weapon not allowed")
	_check(String(grant_session.grant_item("h001", "item_scout_lantern").get("reason", "")) == "item_not_allowed", "grant: gear not allowed")
	var grant_bulk: Dictionary = grant_session.grant_item("h001", "item_restoration_draught", 97)
	_check(bool(grant_bulk.get("ok", false)) and int(grant_bulk.get("quantity_after", 0)) == 99, "grant: stack reaches 99")
	_check(String(grant_session.grant_item("h001", "item_restoration_draught", 1).get("reason", "")) == "quantity_limit", "grant: stack limit rejected")
	_check(String(grant_session.grant_item("h002", "item_restoration_draught", 98).get("reason", "")) == "quantity_limit", "grant: stack limit rejected for quantity 98 on stack 2")
	# grant: полный инвентарь (8 позиций) и повреждённый инвентарь.
	var base_catalogs: Dictionary = (grant_session.get_rpg_catalogs() as Dictionary).duplicate(true)
	for index in range(8):
		(base_catalogs["items"] as Array).append({"id": "item_test_potion_%d" % index, "name": "Тестовый настой %d" % index, "item_type": "potion", "tags": ["consumable"], "heal_dice": "1d4", "stackable": true, "value_gp": 10})
	var full_catalogs: Dictionary = base_catalogs.duplicate(true)
	grant_session._rpg_catalogs = full_catalogs
	var full_inventory: Array = []
	for index in range(8):
		full_inventory.append({"item_id": "item_test_potion_%d" % index, "quantity": 1})
	(grant_session.heroes[3]["rpg"] as Dictionary)["inventory"] = full_inventory
	_check(String(grant_session.grant_item("h004").get("reason", "")) == "inventory_full", "grant: full inventory rejected")
	_check((grant_session.heroes[3]["rpg"]["inventory"] as Array).size() == 8, "grant: full inventory unchanged")
	(grant_session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_test_potion_0", "quantity": 1}]
	var other_potion_grant: Dictionary = grant_session.grant_item("h004", "item_restoration_draught", 1)
	_check(bool(other_potion_grant.get("ok", false)) and int(other_potion_grant.get("quantity_after", 0)) == 1, "grant: second healing item appended")
	_check((grant_session.heroes[3]["rpg"]["inventory"] as Array).size() == 2, "grant: second stack added")
	for bad_inventory in ["bad", null, [1], [{"item_id": "item_restoration_draught"}], [{"item_id": "item_restoration_draught", "quantity": 0}], [{"item_id": "item_restoration_draught", "quantity": 1}, {"item_id": "item_restoration_draught", "quantity": 1}]]:
		if bad_inventory == null:
			continue
		(grant_session.heroes[0]["rpg"] as Dictionary)["inventory"] = bad_inventory
		_check(String(grant_session.grant_item("h001").get("reason", "")) == "invalid_inventory", "grant: malformed inventory rejected (%s)" % str(bad_inventory))
	(grant_session.heroes[0]["rpg"] as Dictionary)["inventory"] = "bad"
	_check(String(grant_session.grant_item("h001").get("reason", "")) == "invalid_inventory", "grant: non-array inventory rejected")
	# Хранимый id героя с пробелами находится (trim с обеих сторон).
	(grant_session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	grant_session.heroes[3]["id"] = " h004 "
	var spaced_grant: Dictionary = grant_session.grant_item("h004")
	_check(bool(spaced_grant.get("ok", false)) and String(spaced_grant.get("hero_id", "")) == "h004" and String(spaced_grant.get("hero_name", "")) == "Мира", "grant: stored hero id with spaces is matched")
	grant_session.heroes[3]["id"] = "h004"
	grant_session._rpg_catalogs = {}
	grant_session._rpg_loader = BrokenRpgLoader.new()
	_check(String(grant_session.grant_item("h002").get("reason", "")) == "catalogs_unavailable", "grant: unavailable catalogs rejected")
	_cleanup()

	# 2) sell: продажа лечебного расходника за половину цены.
	var sell_session = _legacy_session()
	var sell1: Dictionary = sell_session.sell_item("h004")
	_check(bool(sell1.get("ok", false)) and String(sell1.get("reason", "")) == "", "sell: basic sell ok")
	_check(String(sell1.get("hero_id", "")) == "h004" and String(sell1.get("hero_name", "")) == "Мира", "sell: hero fields")
	_check(String(sell1.get("item_id", "")) == "item_restoration_draught" and String(sell1.get("item_name", "")) == "Настой восстановления", "sell: item fields")
	_check(int(sell1.get("quantity", 0)) == 1 and int(sell1.get("unit_price", 0)) == 25 and int(sell1.get("total_gold", 0)) == 25, "sell: price fields (half of 50)")
	_check(int(sell1.get("gold", -1)) == 125 and sell_session.gold == 125 and int(sell1.get("quantity_after", -1)) == 1, "sell: gold added and stack decremented")
	var h004_inv: Array = sell_session.heroes[3]["rpg"]["inventory"]
	_check(h004_inv.size() == 1 and int((h004_inv[0] as Dictionary).get("quantity", 0)) == 1, "sell: stack quantity updated")
	var sell2: Dictionary = sell_session.sell_item(" h004 ", " item_restoration_draught ", 1.0)
	_check(bool(sell2.get("ok", false)) and int(sell2.get("quantity_after", -1)) == 0 and sell_session.gold == 150, "sell: integral float and trimmed ids; last item sold")
	_check((sell_session.heroes[3]["rpg"]["inventory"] as Array).is_empty(), "sell: last item removes stack")
	var sell_none: Dictionary = sell_session.sell_item("h004")
	_check(String(sell_none.get("reason", "")) == "not_enough_item" and sell_session.gold == 150, "sell: not enough item rejected")
	# h002 (1 настой): продажа 2 шт. → not_enough_item, без изменений.
	var sell_too_many: Dictionary = sell_session.sell_item("h002", "item_restoration_draught", 2)
	_check(String(sell_too_many.get("reason", "")) == "not_enough_item" and sell_session.gold == 150, "sell: selling more than stack rejected")
	_check(int(((sell_session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "sell: failed sell keeps stack")
	(sell_session.heroes[0]["rpg"] as Dictionary).erase("inventory")
	_check(String(sell_session.sell_item("h001").get("reason", "")) == "not_enough_item", "sell: missing inventory means not enough item")
	for bad_quantity in [0, -1, 1.5, "1", true, null, 100]:
		_check(String(sell_session.sell_item("h002", "item_restoration_draught", bad_quantity).get("reason", "")) == "invalid_quantity", "sell: invalid quantity rejected (%s)" % str(bad_quantity))
	_check(String(sell_session.sell_item("h999").get("reason", "")) == "hero_not_found", "sell: unknown hero rejected")
	_check(String(sell_session.sell_item("   ").get("reason", "")) == "hero_not_found", "sell: blank hero id rejected")
	sell_session.heroes[3].erase("rpg")
	_check(String(sell_session.sell_item("h004").get("reason", "")) == "hero_without_rpg", "sell: hero without rpg rejected")
	sell_session.heroes[3]["rpg"] = {}
	_check(String(sell_session.sell_item("h004").get("reason", "")) == "hero_without_rpg", "sell: empty rpg rejected")
	_check(String(sell_session.sell_item("h002", "item_missing").get("reason", "")) == "item_not_found", "sell: unknown item rejected")
	_check(String(sell_session.sell_item("h002", "item_guard_blade").get("reason", "")) == "item_not_allowed", "sell: weapon not allowed")
	_check(String(sell_session.sell_item("h002", "item_scout_lantern").get("reason", "")) == "item_not_allowed", "sell: gear not allowed")
	# sell: повреждённый инвентарь.
	(sell_session.heroes[1]["rpg"] as Dictionary)["inventory"] = "bad"
	_check(String(sell_session.sell_item("h002").get("reason", "")) == "invalid_inventory", "sell: non-array inventory rejected")
	(sell_session.heroes[1]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 0}]
	_check(String(sell_session.sell_item("h002").get("reason", "")) == "invalid_inventory", "sell: malformed stack rejected")
	(sell_session.heroes[1]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	# sell: переполнение золота.
	sell_session.gold = 2147483647
	_check(String(sell_session.sell_item("h002").get("reason", "")) == "gold_limit" and sell_session.gold == 2147483647, "sell: gold limit rejected")
	_check(int(((sell_session.heroes[1]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "sell: gold limit keeps stack")
	sell_session.gold = 2147483622
	var sell_cap: Dictionary = sell_session.sell_item("h002")
	_check(bool(sell_cap.get("ok", false)) and sell_session.gold == 2147483647 and int(sell_cap.get("gold", -1)) == 2147483647, "sell: reaches int32 gold cap")
	# sell: кастомные каталоги — цена продажи (минимум 1) и некорректные цены.
	sell_session.gold = 100
	(sell_session.heroes[1]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 3}]
	var sell_base_catalogs: Dictionary = (sell_session.get_rpg_catalogs() as Dictionary).duplicate(true)
	for bad_price in [0, -5, 1.5, "50", true, null, 3000000000, NAN, INF]:
		var price_catalogs: Dictionary = sell_base_catalogs.duplicate(true)
		for entry in (price_catalogs["items"] as Array):
			if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
				(entry as Dictionary)["value_gp"] = bad_price
		sell_session._rpg_catalogs = price_catalogs
		_check(String(sell_session.sell_item("h002").get("reason", "")) == "item_not_allowed", "sell: invalid price rejected (%s)" % str(bad_price))
	var low_price_catalogs: Dictionary = sell_base_catalogs.duplicate(true)
	for entry in (low_price_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["value_gp"] = 1
	sell_session._rpg_catalogs = low_price_catalogs
	var sell_min: Dictionary = sell_session.sell_item("h002", "item_restoration_draught", 2)
	_check(bool(sell_min.get("ok", false)) and int(sell_min.get("unit_price", 0)) == 1 and int(sell_min.get("total_gold", 0)) == 2 and sell_session.gold == 102, "sell: minimum price is 1")
	# Дубликат id в каталоге: используется последняя запись (как в RpgProfileModel).
	var dup_catalogs: Dictionary = sell_base_catalogs.duplicate(true)
	(dup_catalogs["items"] as Array).append({"id": "item_restoration_draught", "name": "Настой восстановления", "item_type": "potion", "tags": ["consumable"], "heal_dice": "1d4", "stackable": true, "value_gp": 10})
	sell_session._rpg_catalogs = dup_catalogs
	(sell_session.heroes[1]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	sell_session.gold = 100
	var dup_sell: Dictionary = sell_session.sell_item("h002")
	_check(bool(dup_sell.get("ok", false)) and int(dup_sell.get("unit_price", 0)) == 5 and sell_session.gold == 105, "sell: duplicate catalog id uses last entry")
	sell_session._rpg_catalogs = {}
	sell_session._rpg_loader = BrokenRpgLoader.new()
	_check(String(sell_session.sell_item("h002").get("reason", "")) == "catalogs_unavailable", "sell: unavailable catalogs rejected")
	_cleanup()

	# 3) transfer: передача между героями (отряд [h001,h002,h004,h005]: h004 слот 2, h005 слот 3).
	var transfer_session = _legacy_session_with([0, 1, 3, 4])
	transfer_session.heroes[0]["id"] = " h001 "
	var transfer1: Dictionary = transfer_session.transfer_item(" h001 ", " h002 ", " item_restoration_draught ", 1.0)
	transfer_session.heroes[0]["id"] = "h001"
	_check(bool(transfer1.get("ok", false)) and String(transfer1.get("reason", "")) == "", "transfer: basic transfer ok")
	_check(String(transfer1.get("from_hero_id", "")) == "h001" and String(transfer1.get("from_hero_name", "")) == "Рейн", "transfer: source fields")
	_check(String(transfer1.get("to_hero_id", "")) == "h002" and String(transfer1.get("to_hero_name", "")) == "Лира", "transfer: target fields")
	_check(String(transfer1.get("item_id", "")) == "item_restoration_draught" and String(transfer1.get("item_name", "")) == "Настой восстановления", "transfer: item fields")
	_check(int(transfer1.get("quantity", 0)) == 1 and int(transfer1.get("from_quantity_after", -1)) == 0 and int(transfer1.get("to_quantity_after", -1)) == 2, "transfer: quantities updated")
	_check((transfer_session.heroes[0]["rpg"]["inventory"] as Array).is_empty(), "transfer: source stack removed")
	var h002_inv: Array = transfer_session.heroes[1]["rpg"]["inventory"]
	_check(h002_inv.size() == 1 and int((h002_inv[0] as Dictionary).get("quantity", 0)) == 2, "transfer: target stack incremented")
	# перенос в пустой инвентарь и в отсутствующий inventory (создаётся).
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = []
	var transfer2: Dictionary = transfer_session.transfer_item("h004", "h005", "item_restoration_draught", 1)
	_check(bool(transfer2.get("ok", false)) and int(transfer2.get("from_quantity_after", -1)) == 1 and int(transfer2.get("to_quantity_after", -1)) == 1, "transfer: to empty inventory")
	(transfer_session.heroes[2]["rpg"] as Dictionary).erase("inventory")
	var transfer3: Dictionary = transfer_session.transfer_item("h002", "h004", "item_restoration_draught", 1)
	_check(bool(transfer3.get("ok", false)) and int(transfer3.get("to_quantity_after", -1)) == 1, "transfer: missing target inventory created")
	var created_to: Variant = (transfer_session.heroes[2]["rpg"] as Dictionary).get("inventory", null)
	_check(typeof(created_to) == TYPE_ARRAY and (created_to as Array).size() == 1 and int(((created_to as Array)[0] as Dictionary).get("quantity", 0)) == 1, "transfer: created target inventory holds one stack")
	# same hero / неизвестные герои.
	_check(String(transfer_session.transfer_item("h001", " h001 ").get("reason", "")) == "same_hero", "transfer: same hero rejected")
	_check(String(transfer_session.transfer_item("h999", "h001").get("reason", "")) == "hero_not_found", "transfer: unknown source rejected")
	_check(String(transfer_session.transfer_item("  ", "h001").get("reason", "")) == "hero_not_found", "transfer: blank source rejected")
	_check(String(transfer_session.transfer_item("h001", "h999").get("reason", "")) == "target_hero_not_found", "transfer: unknown target rejected")
	_check(String(transfer_session.transfer_item("h001", "  ").get("reason", "")) == "target_hero_not_found", "transfer: blank target rejected")
	# герой без rpg (источник и получатель).
	transfer_session.heroes[2].erase("rpg")
	_check(String(transfer_session.transfer_item("h004", "h001").get("reason", "")) == "hero_without_rpg", "transfer: source without rpg rejected")
	transfer_session.heroes[2]["rpg"] = {}
	_check(String(transfer_session.transfer_item("h004", "h001").get("reason", "")) == "hero_without_rpg", "transfer: empty source rpg rejected")
	_check(String(transfer_session.transfer_item("h001", "h004").get("reason", "")) == "target_hero_without_rpg", "transfer: target without rpg rejected")
	transfer_session.heroes[2]["rpg"] = {"inventory": [{"item_id": "item_restoration_draught", "quantity": 1}]}
	# невалидное количество.
	for bad_quantity in [0, -1, 1.5, "1", true, null, 100]:
		_check(String(transfer_session.transfer_item("h001", "h002", "item_restoration_draught", bad_quantity).get("reason", "")) == "invalid_quantity", "transfer: invalid quantity rejected (%s)" % str(bad_quantity))
	# неизвестный предмет / нелечебный предмет.
	_check(String(transfer_session.transfer_item("h001", "h002", "item_missing").get("reason", "")) == "item_not_found", "transfer: unknown item rejected")
	_check(String(transfer_session.transfer_item("h001", "h002", "item_guard_blade").get("reason", "")) == "item_not_allowed", "transfer: weapon not allowed")
	# недостаточно предметов у источника.
	_check(String(transfer_session.transfer_item("h001", "h002", "item_restoration_draught", 1).get("reason", "")) == "not_enough_item", "transfer: empty source stack rejected")
	_check(String(transfer_session.transfer_item("h002", "h004", "item_restoration_draught", 2).get("reason", "")) == "not_enough_item", "transfer: source stack smaller than quantity rejected")
	# повреждённые инвентари.
	(transfer_session.heroes[0]["rpg"] as Dictionary)["inventory"] = "bad"
	_check(String(transfer_session.transfer_item("h001", "h002").get("reason", "")) == "invalid_inventory", "transfer: non-array source inventory rejected")
	(transfer_session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 0}]
	_check(String(transfer_session.transfer_item("h001", "h002").get("reason", "")) == "invalid_inventory", "transfer: malformed source inventory rejected")
	(transfer_session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 1}]
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = "bad"
	_check(String(transfer_session.transfer_item("h001", "h005").get("reason", "")) == "target_invalid_inventory", "transfer: non-array target inventory rejected")
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 0}]
	_check(String(transfer_session.transfer_item("h001", "h005").get("reason", "")) == "target_invalid_inventory", "transfer: malformed target inventory rejected")
	_check(int(((transfer_session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "transfer: target inventory error keeps source stack")
	# лимит стека получателя (99) и полный инвентарь получателя (8 позиций).
	(transfer_session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 2}]
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_restoration_draught", "quantity": 99}]
	var target_limit: Dictionary = transfer_session.transfer_item("h001", "h005", "item_restoration_draught", 1)
	_check(String(target_limit.get("reason", "")) == "target_quantity_limit", "transfer: target stack limit rejected")
	_check(int(((transfer_session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2 and int(((transfer_session.heroes[3]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 99, "transfer: target limit keeps both stacks")
	var transfer_base_catalogs: Dictionary = (transfer_session.get_rpg_catalogs() as Dictionary).duplicate(true)
	for index in range(8):
		(transfer_base_catalogs["items"] as Array).append({"id": "item_test_potion_%d" % index, "name": "Тестовый настой %d" % index, "item_type": "potion", "tags": ["consumable"], "heal_dice": "1d4", "stackable": true, "value_gp": 10})
	transfer_session._rpg_catalogs = transfer_base_catalogs
	var target_full_inventory: Array = []
	for index in range(8):
		target_full_inventory.append({"item_id": "item_test_potion_%d" % index, "quantity": 1})
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = target_full_inventory
	var target_full: Dictionary = transfer_session.transfer_item("h001", "h005", "item_restoration_draught", 1)
	_check(String(target_full.get("reason", "")) == "target_inventory_full", "transfer: full target inventory rejected")
	_check(int(((transfer_session.heroes[0]["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 2 and (transfer_session.heroes[3]["rpg"]["inventory"] as Array).size() == 8, "transfer: full target keeps inventories")
	# перенос другого лечебного расходника из кастомного каталога.
	(transfer_session.heroes[0]["rpg"] as Dictionary)["inventory"] = [{"item_id": "item_test_potion_0", "quantity": 3}]
	(transfer_session.heroes[3]["rpg"] as Dictionary)["inventory"] = []
	var transfer_other: Dictionary = transfer_session.transfer_item("h001", "h005", "item_test_potion_0", 2)
	_check(bool(transfer_other.get("ok", false)) and int(transfer_other.get("from_quantity_after", -1)) == 1 and int(transfer_other.get("to_quantity_after", -1)) == 2, "transfer: other healing item moved")
	# недоступные каталоги.
	transfer_session._rpg_catalogs = {}
	transfer_session._rpg_loader = BrokenRpgLoader.new()
	_check(String(transfer_session.transfer_item("h001", "h002").get("reason", "")) == "catalogs_unavailable", "transfer: unavailable catalogs rejected")
	_cleanup()

	# 4) Roundtrip: выдача, продажа и передача сохраняются и переживают загрузку.
	# Отряд [h001,h002,h004,h005]: h004 слот 2, h005 слот 3.
	var roundtrip = _legacy_session_with([0, 1, 3, 4])
	var rt_grant: Dictionary = roundtrip.grant_item("h001", "item_restoration_draught", 1)
	var rt_sell: Dictionary = roundtrip.sell_item("h002", "item_restoration_draught", 1)
	var rt_transfer: Dictionary = roundtrip.transfer_item("h004", "h005", "item_restoration_draught", 1)
	_check(bool(rt_grant.get("ok", false)) and bool(rt_sell.get("ok", false)) and bool(rt_transfer.get("ok", false)), "item ops roundtrip: operations ok")
	_check(roundtrip.gold == 125 and roundtrip.save_progress(), "item ops roundtrip: sell gold and save ok")
	var reloaded = GameSession.new(TEST_PATH_SESSION)
	reloaded.load_or_create()
	_check(reloaded.gold == 125, "item ops roundtrip: gold persists")
	var r_h001: Array = reloaded.heroes[0]["rpg"]["inventory"]
	var r_h002: Array = reloaded.heroes[1]["rpg"]["inventory"]
	var r_h004: Array = reloaded.heroes[2]["rpg"]["inventory"]
	var r_h005: Array = reloaded.heroes[3]["rpg"]["inventory"]
	_check(r_h001.size() == 1 and int((r_h001[0] as Dictionary).get("quantity", 0)) == 2, "item ops roundtrip: granted stack persists")
	_check(r_h002.is_empty(), "item ops roundtrip: sold stack persists empty")
	_check(r_h004.size() == 1 and int((r_h004[0] as Dictionary).get("quantity", 0)) == 1, "item ops roundtrip: transfer source persists")
	_check(r_h005.size() == 1 and int((r_h005[0] as Dictionary).get("quantity", 0)) == 2, "item ops roundtrip: transfer target persists")
	_cleanup()

func _test_broken_rpg_catalogs() -> void:
	_cleanup()
	var legacy_manager = SaveManager.new(TEST_PATH)
	legacy_manager._rpg_loader = BrokenRpgLoader.new()
	_check(legacy_manager.save_game(_state(_legacy_hero("h001"))), "broken catalogs: hero without rpg saves")
	var loaded_legacy: Dictionary = legacy_manager.load_game()
	_check(legacy_manager.last_load_status == SaveManager.LOAD_OK and (loaded_legacy.get("heroes", []) as Array).size() == 1, "broken catalogs: hero without rpg loads")
	var rpg_manager = SaveManager.new(TEST_PATH + ".rpg")
	rpg_manager._rpg_loader = BrokenRpgLoader.new()
	_check(not rpg_manager.save_game(_state(_hero_with_rpg("h001", 1))), "broken catalogs: hero with rpg save rejected")
	_check(rpg_manager.last_save_error.contains("RPG-каталоги"), "broken catalogs: save error mentions RPG catalogs")
	_check(not FileAccess.file_exists(TEST_PATH + ".rpg"), "broken catalogs: rpg save file not written")
	_cleanup()
	var crafted := {
		"version": 1,
		"schema_version": 2,
		"heroes": [_hero_with_rpg("h001", 1)],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(crafted)):
		return
	var load_manager = SaveManager.new(TEST_PATH)
	load_manager._rpg_loader = BrokenRpgLoader.new()
	var loaded: Dictionary = load_manager.load_game()
	_check(loaded.is_empty(), "broken catalogs: crafted rpg save load rejected")
	_check(load_manager.last_load_status == SaveManager.LOAD_INVALID_STRUCTURE, "broken catalogs: crafted load INVALID_STRUCTURE")
	_check(not load_manager.last_archived_path.is_empty() and FileAccess.file_exists(load_manager.last_archived_path), "broken catalogs: crafted save archived")
	_cleanup()
	var legacy := {
		"version": 1,
		"schema_version": 1,
		"heroes": [_legacy_hero("h001")],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH_SESSION, JSON.stringify(legacy)):
		return
	var session = GameSession.new(TEST_PATH_SESSION)
	session._rpg_loader = BrokenRpgLoader.new()
	session.load_or_create()
	_check(session.heroes.size() == 1, "broken catalogs: session loads legacy hero")
	if session.heroes.size() == 1:
		_check(not session.heroes[0].has("rpg"), "broken catalogs: legacy rpg migration skipped")
		_check(not session.heroes[0].get("life", {}).is_empty(), "broken catalogs: legacy life still migrated")
	_check(session.save_progress(), "broken catalogs: session saves hero without rpg")
	_cleanup()

func _test_level_cap() -> void:
	_cleanup()
	var manager = SaveManager.new(TEST_PATH)
	var over_cap := _legacy_hero("h001")
	over_cap["level"] = 21
	_check(not manager.save_game(_state(over_cap)), "level cap: level 21 save rejected")
	_check(manager.last_save_error.contains("уровень"), "level cap: save error mentions level")
	var at_cap := _legacy_hero("h001")
	at_cap["level"] = 20
	var cap_manager = SaveManager.new(TEST_PATH)
	_check(cap_manager.save_game(_state(at_cap)), "level cap: level 20 save accepted")
	_cleanup()
	var crafted := {
		"version": 1,
		"schema_version": 2,
		"heroes": [over_cap],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(crafted)):
		return
	var load_manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = load_manager.load_game()
	_check(loaded.is_empty(), "level cap: level 21 load rejected")
	_check(load_manager.last_load_status == SaveManager.LOAD_INVALID_STRUCTURE, "level cap: load INVALID_STRUCTURE")
	_check(not load_manager.last_archived_path.is_empty() and FileAccess.file_exists(load_manager.last_archived_path), "level cap: bad save archived")
	_cleanup()

func _test_null_rpg_on_disk() -> void:
	_cleanup()
	var hero := _legacy_hero("h001")
	hero["rpg"] = null
	var raw := {
		"version": 1,
		"schema_version": 1,
		"heroes": [hero],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(raw)):
		return
	var manager = SaveManager.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManager.LOAD_OK, "disk null rpg: load OK")
	var heroes: Array = loaded.get("heroes", [])
	_check(heroes.size() == 1 and not (heroes[0] as Dictionary).has("rpg"), "disk null rpg: normalized away on load")
	_cleanup()