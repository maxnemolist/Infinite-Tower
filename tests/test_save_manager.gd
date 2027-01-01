extends SceneTree

const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const FailingSaveManagerScript = preload("res://tests/faulty_save_manager.gd")

var _passed := 0
var _failed := 0
var _test_dir := "user://save_manager_tests"
var _base_path := "user://save_manager_tests/save_v1.json"

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_test_dir))
	if dir_error != OK and DirAccess.open(_test_dir) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [_test_dir, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nSaveManager tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_missing_file()
	_test_save_and_load_roundtrip()
	_test_existing_v1_float_numbers_are_normalized()
	_test_second_save_creates_backup()
	_test_backup_rotation_replaces_existing_backup()
	_test_backup_copy_failure_preserves_previous_files()
	_test_backup_rename_failure_removes_destination_restores_backup()
	_test_backup_rename_failure_keeps_existing_backup()
	_test_main_rename_failure_restores_main_from_backup()
	_test_restore_from_backup_when_primary_missing()
	_test_corrupt_file_is_preserved_and_reported()
	_test_corrupt_primary_recovers_from_backup()
	_test_invalid_structure_cases()
	_test_unsupported_version_is_preserved()
	_test_invalid_state_does_not_overwrite_save()
	_test_write_error_returns_false()
	_test_damaged_primary_does_not_destroy_valid_backup()
	_test_guild_time_roundtrip_and_defaults()
	_test_starter_seed_and_solo_start()
	_test_generated_hero_optional_fields()
	_test_v3_sections_roundtrip_and_defaults()

func _new_manager() -> SaveManagerScript:
	return SaveManagerScript.new(_base_path)

func _new_failing_manager() -> FailingSaveManagerScript:
	var manager = FailingSaveManagerScript.new()
	manager.save_path = _base_path
	return manager

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(_test_dir)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with("save_v1.json"):
			var path := _test_dir + "/" + file_name
			var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			if remove_error != OK:
				_failed += 1
				printerr("FAIL: unable to remove test file %s (error %d)" % [path, remove_error])

func _write_raw(text: String) -> bool:
	var file := FileAccess.open(_base_path, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write test file %s (error %d)" % [_base_path, FileAccess.get_open_error()])
		return false
	file.store_string(text)
	file.close()
	return true

func _make_hero(id: String, hero_name: String, hero_class: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {
		"id": id,
		"name": hero_name,
		"class": hero_class,
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0
	}

func _make_state(floor_value: int, gold_value: int) -> Dictionary:
	return {
		"heroes": [
			_make_hero("h001", "Рейн", "Воин", 145, 22, 8),
			_make_hero("h002", "Лира", "Лучник", 95, 27, 3),
			_make_hero("h003", "Элвин", "Маг", 82, 31, 2),
			_make_hero("h004", "Мира", "Поддержка", 105, 12, 4),
			_make_hero("h005", "Бран", "Страж", 190, 15, 13)
		],
		"floor": floor_value,
		"gold": gold_value
	}

func _test_missing_file() -> void:
	_cleanup()
	var manager = _new_manager()
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "missing: load result is empty")
	_check(manager.last_load_status == SaveManagerScript.LOAD_NOT_FOUND, "missing: NOT_FOUND status")

func _test_save_and_load_roundtrip() -> void:
	_cleanup()
	var manager = _new_manager()
	_check(manager.save_game(_make_state(3, 245)), "roundtrip: save_game returns true")
	_check(FileAccess.file_exists(_base_path), "roundtrip: save file exists")
	_check(not FileAccess.file_exists(_base_path + ".bak"), "roundtrip: no backup after first save")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "roundtrip: OK status")
	_check(int(loaded.get("floor", 0)) == 3, "roundtrip: floor restored")
	_check(int(loaded.get("gold", 0)) == 245, "roundtrip: gold restored")
	var loaded_heroes: Variant = loaded.get("heroes", null)
	_check(typeof(loaded_heroes) == TYPE_ARRAY, "roundtrip: heroes is Array")
	if typeof(loaded_heroes) == TYPE_ARRAY:
		var heroes_array: Array = loaded_heroes
		# Этап N2: лимит отряда 4 — 5-й герой старого набора переносится в резерв.
		_check(heroes_array.size() == 4 and (loaded.get("reserve", []) as Array).size() == 1, "roundtrip: 4 heroes restored + 1 in reserve")
		if heroes_array.size() == 4:
			_check(String(((loaded.get("reserve", []) as Array)[0] as Dictionary).get("id", "")) == "h005", "roundtrip: 5th hero h005 moved to reserve")
			_check(typeof(heroes_array[0]) == TYPE_DICTIONARY, "roundtrip: hero is Dictionary")
			var first_hero: Dictionary = heroes_array[0]
			_check(String(first_hero.get("name", "")) == "Рейн", "roundtrip: hero name restored")
			_check(int(first_hero.get("hp", 0)) == 145, "roundtrip: hero hp restored")
			_check(typeof(first_hero.get("hp", null)) == TYPE_INT, "roundtrip: loaded hp is int")

func _test_starter_seed_and_solo_start() -> void:
	_cleanup()
	# Аддитивные поля одиночного старта сохраняются и загружаются.
	var manager = _new_manager()
	var state := _make_state(1, 100)
	state["starter_seed"] = 12345
	state["solo_start"] = true
	_check(manager.save_game(state), "solo start: save succeeds")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "solo start: load OK")
	_check(int(loaded.get("starter_seed", -1)) == 12345 and typeof(loaded.get("starter_seed", null)) == TYPE_INT, "solo start: starter_seed restored as int")
	_check(typeof(loaded.get("solo_start", null)) == TYPE_BOOL and bool(loaded.get("solo_start", false)), "solo start: solo_start restored")
	# Старый сейв без полей получает 0/false.
	_cleanup()
	var legacy_raw := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 2, "gold": 130}'
	_write_raw(legacy_raw)
	var legacy_loaded: Dictionary = manager.load_game()
	_check(not legacy_loaded.is_empty(), "solo start legacy: payload without fields loads")
	_check(int(legacy_loaded.get("starter_seed", -1)) == 0, "solo start legacy: starter_seed defaults to 0")
	_check(typeof(legacy_loaded.get("solo_start", null)) == TYPE_BOOL and not bool(legacy_loaded.get("solo_start", true)), "solo start legacy: solo_start defaults to false")
	# Некорректные типы/значения отклоняются без ослабления проверок.
	var invalid_raw_payloads: Array[Dictionary] = []
	var negative_seed := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "starter_seed": -5}'
	invalid_raw_payloads.append({"name": "negative starter_seed", "raw": negative_seed})
	var fractional_seed := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "starter_seed": 1.5}'
	invalid_raw_payloads.append({"name": "fractional starter_seed", "raw": fractional_seed})
	var string_seed := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "starter_seed": "123"}'
	invalid_raw_payloads.append({"name": "string starter_seed", "raw": string_seed})
	var string_solo_flag := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "solo_start": "true"}'
	invalid_raw_payloads.append({"name": "string solo_start", "raw": string_solo_flag})
	var numeric_solo_flag := '{"version": 1, "schema_version": 2, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "solo_start": 1}'
	invalid_raw_payloads.append({"name": "numeric solo_start", "raw": numeric_solo_flag})
	for case in invalid_raw_payloads:
		_cleanup()
		_write_raw(String(case["raw"]))
		var invalid_manager = _new_manager()
		var result: Dictionary = invalid_manager.load_game()
		_check(result.is_empty(), "solo start invalid (%s): rejected on load" % String(case["name"]))
		_check(invalid_manager.last_load_status != SaveManagerScript.LOAD_OK, "solo start invalid (%s): non-OK status" % String(case["name"]))
	_cleanup()
	var invalid_state_manager = _new_manager()
	var invalid_state := _make_state(1, 100)
	invalid_state["solo_start"] = "yes"
	_check(not invalid_state_manager.save_game(invalid_state), "solo start invalid: non-bool solo_start rejected on save")
	var invalid_seed_state := _make_state(1, 100)
	invalid_seed_state["starter_seed"] = -1
	_check(not invalid_state_manager.save_game(invalid_seed_state), "solo start invalid: negative starter_seed rejected on save")

func _test_v3_sections_roundtrip_and_defaults() -> void:
	_cleanup()
	# Минимальное состояние (как у старых вызовов save_game) получает дефолты v3.
	var manager = _new_manager()
	_check(manager.save_game(_make_state(2, 150)), "v3: minimal state save succeeds (%s)" % manager.last_save_error)
	var raw_file: Variant = JSON.parse_string(FileAccess.get_file_as_string(_base_path))
	_check(typeof(raw_file) == TYPE_DICTIONARY and int((raw_file as Dictionary).get("schema_version", 0)) == 3, "v3: file schema_version 3")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("schema_version", 0)) == 3, "v3: load OK schema 3")
	_check(String(loaded.get("content_version", "")) == "0.0.0", "v3: content_version default")
	_check(int(loaded.get("world_seed", 0)) == 20260101, "v3: world_seed default for starter_seed 0")
	var exploration: Dictionary = loaded.get("exploration", {})
	_check(String(exploration.get("location_ref", "")) == "floors/camp_foothold" and String(exploration.get("facing", "")) == "down", "v3: exploration defaults")
	_check((exploration.get("rooms", {"x": 1}) as Dictionary).is_empty() and (exploration.get("objects", {"x": 1}) as Dictionary).is_empty(), "v3: exploration maps default empty")
	var narrative: Dictionary = loaded.get("narrative", {})
	_check((narrative.get("flags", {"x": 1}) as Dictionary).is_empty() and (narrative.get("seen", [1]) as Array).is_empty() and String(narrative.get("arc", "x")) == "", "v3: narrative defaults")
	_check((loaded.get("npcs", {"x": 1}) as Dictionary).is_empty(), "v3: npcs default empty")
	var presentation: Dictionary = loaded.get("presentation", {})
	_check(String(presentation.get("locale", "")) == "ru" and (presentation.get("visual_costumes", {"x": 1}) as Dictionary).is_empty(), "v3: presentation defaults")
	# Полные секции v3 сохраняются и нормализуются.
	var rich_state := _make_state(1, 100)
	rich_state["content_version"] = "0.5.0"
	rich_state["world_seed"] = 987654321
	rich_state["exploration"] = {
		"location_ref": "floors/floor_001",
		"room_ref": "floors/floor_001/rooms/room_ruined_corridors",
		"position": {"x": 272, "y": 150.0},
		"facing": "up",
		"leader_hero_id": "h001",
		"visited_locations": ["floors/camp_foothold", "floors/floor_001"],
		"rooms": {"floors/floor_001/rooms/room_ruined_corridors": {"visited": true, "cleared": false}},
		"objects": {"floors/floor_001/objects/object_chest_corridors": {"state": "used", "interactions": 1, "consumed": true}},
		"encounters_done": ["floors/floor_001/encounters/encounter_patrol_corridors"],
		"flags": {"gear_alpha_on": true, "met_gatekeeper": true},
		"discovered": {"floors/floor_001/rooms/room_ruined_corridors": true},
		"triggers": {"floors/floor_001/triggers/trigger_trap_training": true},
		"encounters": {"floors/floor_001/encounters/encounter_training_hall": {"triggered": true, "cleared": false, "trigger_ref": "trigger_training_encounter"}},
		"reward_claims": {"floors/floor_001/rewards/reward_corridors_chest": true},
		"world_items": {"blue_crystal": {"id": "blue_crystal", "name": "Синий кристалл", "category": "crystal", "quantity": 1}}
	}
	rich_state["narrative"] = {"flags": {"prologue_done": true}, "seen": ["scene_intro"], "codex": ["codex_tower"], "arc": "prologue", "hero_beats": {"magnus": ["intro_done"]}}
	rich_state["npcs"] = {"floors/camp_foothold/npcs/npc_gatekeeper": {"met": true, "talk_count": 2}}
	rich_state["presentation"] = {"visual_costumes": {"magnus": "default"}, "locale": "ru", "settings": {"audio_master": 0.75, "fullscreen": false}}
	_check(manager.save_game(rich_state), "v3 rich: save succeeds (%s)" % manager.last_save_error)
	var rich_loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "v3 rich: load OK")
	_check(String(rich_loaded.get("content_version", "")) == "0.5.0" and int(rich_loaded.get("world_seed", 0)) == 987654321, "v3 rich: content_version/world_seed restored")
	var rich_exploration: Dictionary = rich_loaded.get("exploration", {})
	_check(String(rich_exploration.get("location_ref", "")) == "floors/floor_001" and String(rich_exploration.get("room_ref", "")) == "floors/floor_001/rooms/room_ruined_corridors", "v3 rich: exploration location/room restored")
	var rich_position: Dictionary = rich_exploration.get("position", {})
	_check(is_equal_approx(float(rich_position.get("x", 0.0)), 272.0) and is_equal_approx(float(rich_position.get("y", 0.0)), 150.0), "v3 rich: position normalized to floats")
	_check(int((rich_exploration.get("objects", {}) as Dictionary).get("floors/floor_001/objects/object_chest_corridors", {}).get("interactions", 0)) == 1, "v3 rich: objects restored")
	_check((rich_exploration.get("flags", {}) as Dictionary).has("gear_alpha_on") and (rich_exploration.get("flags", {}) as Dictionary).has("met_gatekeeper"), "v3 rich: flags restored")
	_check((rich_exploration.get("reward_claims", {}) as Dictionary).has("floors/floor_001/rewards/reward_corridors_chest"), "v3 rich: reward_claims restored")
	_check(int((rich_exploration.get("world_items", {}) as Dictionary).get("blue_crystal", {}).get("quantity", 0)) == 1, "v3 rich: world_items restored")
	_check(int((rich_loaded.get("npcs", {}) as Dictionary).get("floors/camp_foothold/npcs/npc_gatekeeper", {}).get("talk_count", 0)) == 2, "v3 rich: npcs restored")
	_check(String((rich_loaded.get("narrative", {}) as Dictionary).get("arc", "")) == "prologue" and ((rich_loaded.get("narrative", {}) as Dictionary).get("hero_beats", {}) as Dictionary).has("magnus"), "v3 rich: narrative restored")
	_check(String(((rich_loaded.get("presentation", {}) as Dictionary).get("visual_costumes", {}) as Dictionary).get("magnus", "")) == "default", "v3 rich: presentation restored")
	# Неизвестное корневое поле в файле отклоняется (строгий whitelist v3).
	_cleanup()
	var whitelist_manager = _new_manager()
	_check(whitelist_manager.save_game(_make_state(1, 100)), "v3 whitelist: base save written")
	var raw_whitelist: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_base_path))
	raw_whitelist["unknown_section"] = {"x": 1}
	_write_raw(JSON.stringify(raw_whitelist))
	var raw_whitelist_manager = _new_manager()
	var raw_whitelist_loaded: Dictionary = raw_whitelist_manager.load_game()
	_check(raw_whitelist_loaded.is_empty() and raw_whitelist_manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "v3 whitelist: unknown root field in file rejected")
	# Неизвестные id контента в exploration сохраняются (структурная валидация).
	_cleanup()
	var unknown_ids_state := _make_state(1, 100)
	unknown_ids_state["exploration"] = {
		"location_ref": "floors/unknown_floor",
		"room_ref": "floors/unknown_floor/rooms/room_x",
		"position": {"x": 1.0, "y": 2.0},
		"facing": "down",
		"leader_hero_id": "hero_unknown",
		"visited_locations": ["floors/unknown_floor"],
		"rooms": {"floors/unknown_floor/rooms/room_x": {"visited": true, "cleared": false}},
		"objects": {"floors/unknown_floor/objects/object_x": {"state": "used", "interactions": 1, "consumed": false}},
		"encounters_done": ["floors/unknown_floor/encounters/encounter_x"],
		"flags": {"unknown_flag": true},
		"discovered": {"floors/unknown_floor/rooms/room_x": true},
		"triggers": {"floors/unknown_floor/triggers/trigger_x": true},
		"encounters": {"floors/unknown_floor/encounters/encounter_x": {"triggered": true, "cleared": true, "trigger_ref": "trigger_x"}},
		"reward_claims": {"floors/unknown_floor/rewards/reward_x": true},
		"world_items": {"unknown_item": {"id": "unknown_item", "name": "Неизвестный предмет", "category": "loot", "quantity": 3}}
	}
	unknown_ids_state["npcs"] = {"floors/unknown_floor/npcs/npc_x": {"met": true, "talk_count": 1}}
	var unknown_ids_manager = _new_manager()
	_check(unknown_ids_manager.save_game(unknown_ids_state), "v3 unknown ids: save accepted (%s)" % unknown_ids_manager.last_save_error)
	var unknown_loaded: Dictionary = unknown_ids_manager.load_game()
	_check(unknown_ids_manager.last_load_status == SaveManagerScript.LOAD_OK, "v3 unknown ids: load OK")
	var unknown_exploration: Dictionary = unknown_loaded.get("exploration", {})
	_check(String(unknown_exploration.get("location_ref", "")) == "floors/unknown_floor" and (unknown_exploration.get("objects", {}) as Dictionary).has("floors/unknown_floor/objects/object_x"), "v3 unknown ids: exploration entries preserved")
	_check((unknown_exploration.get("reward_claims", {}) as Dictionary).has("floors/unknown_floor/rewards/reward_x") and (unknown_exploration.get("world_items", {}) as Dictionary).has("unknown_item"), "v3 unknown ids: rewards/items preserved")
	_check((unknown_loaded.get("npcs", {}) as Dictionary).has("floors/unknown_floor/npcs/npc_x"), "v3 unknown ids: npc entries preserved")
	_cleanup()

func _test_generated_hero_optional_fields() -> void:
	_cleanup()
	# Валидные необязательные поля сгенерированного героя сохраняются и нормализуются.
	var manager = _new_manager()
	var state := _make_state(1, 100)
	var hero: Dictionary = (state["heroes"] as Array)[0]
	hero["rarity"] = "R"
	hero["generation_seed"] = 12345
	hero["appearance"] = {"hair": "каштановые", "eyes": "зелёные", "build": "крепкая", "feature": "шрам на брови", "height_cm": 180}
	_check(manager.save_game(state), "hero fields: valid generated hero fields accepted (%s)" % manager.last_save_error)
	var loaded: Dictionary = manager.load_game()
	var loaded_hero: Dictionary = ((loaded.get("heroes", []) as Array)[0] as Dictionary)
	_check(String(loaded_hero.get("rarity", "")) == "R", "hero fields: rarity preserved")
	_check(int(loaded_hero.get("generation_seed", 0)) == 12345 and typeof(loaded_hero.get("generation_seed", null)) == TYPE_INT, "hero fields: generation_seed normalized to int")
	var loaded_appearance: Dictionary = loaded_hero.get("appearance", {})
	_check(String(loaded_appearance.get("hair", "")) == "каштановые" and int(loaded_appearance.get("height_cm", 0)) == 180, "hero fields: appearance preserved")
	_check(typeof(loaded_appearance.get("height_cm", null)) == TYPE_INT, "hero fields: appearance height normalized to int")
	# Старые герои без этих полей остаются валидными.
	_check(manager.save_game(_make_state(2, 120)), "hero fields: legacy hero without optional fields accepted")
	# Некорректные значения отклоняются без ослабления проверок.
	var invalid_cases: Array[Dictionary] = []
	var bad_rarity := _make_state(1, 100)
	((bad_rarity["heroes"] as Array)[0] as Dictionary)["rarity"] = "mythic"
	invalid_cases.append({"name": "unknown rarity", "state": bad_rarity})
	var bad_rarity_type := _make_state(1, 100)
	((bad_rarity_type["heroes"] as Array)[0] as Dictionary)["rarity"] = 7
	invalid_cases.append({"name": "non-string rarity", "state": bad_rarity_type})
	var bad_seed := _make_state(1, 100)
	((bad_seed["heroes"] as Array)[0] as Dictionary)["generation_seed"] = -1
	invalid_cases.append({"name": "negative generation_seed", "state": bad_seed})
	var fractional_seed := _make_state(1, 100)
	((fractional_seed["heroes"] as Array)[0] as Dictionary)["generation_seed"] = 1.5
	invalid_cases.append({"name": "fractional generation_seed", "state": fractional_seed})
	var bad_appearance := _make_state(1, 100)
	((bad_appearance["heroes"] as Array)[0] as Dictionary)["appearance"] = {"hair": "", "eyes": "серые", "build": "крепкая", "feature": "шрам", "height_cm": 175}
	invalid_cases.append({"name": "empty appearance field", "state": bad_appearance})
	var bad_height := _make_state(1, 100)
	((bad_height["heroes"] as Array)[0] as Dictionary)["appearance"] = {"hair": "русые", "eyes": "серые", "build": "крепкая", "feature": "шрам", "height_cm": 10}
	invalid_cases.append({"name": "appearance height out of range", "state": bad_height})
	var unknown_appearance_field := _make_state(1, 100)
	((unknown_appearance_field["heroes"] as Array)[0] as Dictionary)["appearance"] = {"hair": "русые", "eyes": "серые", "build": "крепкая", "feature": "шрам", "height_cm": 175, "extra": "x"}
	invalid_cases.append({"name": "appearance unknown field", "state": unknown_appearance_field})
	var non_dict_appearance := _make_state(1, 100)
	((non_dict_appearance["heroes"] as Array)[0] as Dictionary)["appearance"] = "строка"
	invalid_cases.append({"name": "appearance not object", "state": non_dict_appearance})
	for case in invalid_cases:
		var invalid_manager = _new_manager()
		_check(not invalid_manager.save_game(case["state"]), "hero fields invalid (%s): rejected" % String(case["name"]))

func _test_existing_v1_float_numbers_are_normalized() -> void:
	_cleanup()
	var raw := '{"version": 1.0, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1.0, "hp": 145.0, "max_hp": 145.0, "attack": 22.0, "defense": 8.0, "alive": true, "xp": 0.0}], "floor": 2.0, "gold": 130.0}'
	_write_raw(raw)
	var manager = _new_manager()
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "v1 floats: OK status")
	_check(typeof(loaded.get("floor", null)) == TYPE_INT and int(loaded.get("floor", 0)) == 2, "v1 floats: floor normalized to int")
	_check(typeof(loaded.get("gold", null)) == TYPE_INT and int(loaded.get("gold", 0)) == 130, "v1 floats: gold normalized to int")
	var loaded_heroes: Array = loaded.get("heroes", [])
	_check(loaded_heroes.size() == 1, "v1 floats: one hero restored")
	if loaded_heroes.size() == 1:
		var hero: Dictionary = loaded_heroes[0]
		_check(typeof(hero["hp"]) == TYPE_INT and int(hero["hp"]) == 145, "v1 floats: hp normalized to int")
		_check(typeof(hero["level"]) == TYPE_INT and int(hero["level"]) == 1, "v1 floats: level normalized to int")
		_check(typeof(hero["alive"]) == TYPE_BOOL and bool(hero["alive"]), "v1 floats: alive stays bool")

func _test_second_save_creates_backup() -> void:
	_cleanup()
	var manager = _new_manager()
	manager.save_game(_make_state(2, 110))
	_check(manager.save_game(_make_state(3, 140)), "backup: second save returns true")
	_check(FileAccess.file_exists(_base_path + ".bak"), "backup: .bak created on second save")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK, "backup: backup is a valid save")
	_check(int(backup.get("floor", 0)) == 2 and int(backup.get("gold", 0)) == 110, "backup: backup contains previous state")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "backup: primary still loads")
	_check(int(loaded.get("floor", 0)) == 3 and int(loaded.get("gold", 0)) == 140, "backup: primary contains latest state")

func _test_backup_rotation_replaces_existing_backup() -> void:
	_cleanup()
	var manager = _new_manager()
	_check(manager.save_game(_make_state(1, 100)), "rotation: first save succeeds")
	_check(manager.save_game(_make_state(2, 200)), "rotation: second save succeeds")
	_check(manager.save_game(_make_state(3, 300)), "rotation: third save succeeds")
	_check(not FileAccess.file_exists(_base_path + ".bak.tmp"), "rotation: no .bak.tmp left")
	_check(not FileAccess.file_exists(_base_path + ".bak.old"), "rotation: no .bak.old left")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 3 and int(loaded.get("gold", 0)) == 300, "rotation: main has latest state")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK and int(backup.get("floor", 0)) == 2 and int(backup.get("gold", 0)) == 200, "rotation: .bak has previous state")

func _test_backup_copy_failure_preserves_previous_files() -> void:
	_cleanup()
	var manager = _new_failing_manager()
	_check(manager.save_game(_make_state(1, 100)), "copy fail: first save succeeds")
	_check(manager.save_game(_make_state(2, 200)), "copy fail: second save succeeds")
	manager.fail_copy_to_suffix = ".bak.tmp"
	_check(not manager.save_game(_make_state(3, 300)), "copy fail: save_game returns false")
	manager.fail_copy_to_suffix = ""
	_check(not FileAccess.file_exists(_base_path + ".bak.tmp"), "copy fail: no .bak.tmp left")
	_check(not FileAccess.file_exists(_base_path + ".bak.old"), "copy fail: no .bak.old created")
	_check(not FileAccess.file_exists(_base_path + ".tmp"), "copy fail: no main .tmp left")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 200, "copy fail: previous main preserved")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK and int(backup.get("floor", 0)) == 1 and int(backup.get("gold", 0)) == 100, "copy fail: previous backup preserved")

func _test_backup_rename_failure_removes_destination_restores_backup() -> void:
	_cleanup()
	var manager = _new_failing_manager()
	_check(manager.save_game(_make_state(1, 100)), "rename rm: first save succeeds")
	_check(manager.save_game(_make_state(2, 200)), "rename rm: second save succeeds")
	manager.fail_rename_to_suffix = ".bak"
	manager.rename_failures_remaining = 1
	manager.rename_failure_removes_destination = true
	_check(not manager.save_game(_make_state(3, 300)), "rename rm: save_game returns false")
	manager.rename_failure_removes_destination = false
	_check(not FileAccess.file_exists(_base_path + ".bak.tmp"), "rename rm: .bak.tmp cleaned")
	_check(not FileAccess.file_exists(_base_path + ".bak.old"), "rename rm: .bak.old consumed by restore")
	_check(not FileAccess.file_exists(_base_path + ".tmp"), "rename rm: main .tmp cleaned")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 200, "rename rm: previous main intact")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK and int(backup.get("floor", 0)) == 1 and int(backup.get("gold", 0)) == 100, "rename rm: previous backup restored")

func _test_backup_rename_failure_keeps_existing_backup() -> void:
	_cleanup()
	var manager = _new_failing_manager()
	_check(manager.save_game(_make_state(1, 100)), "rename keep: first save succeeds")
	_check(manager.save_game(_make_state(2, 200)), "rename keep: second save succeeds")
	manager.fail_rename_to_suffix = ".bak"
	manager.rename_failures_remaining = 1
	manager.rename_failure_removes_destination = false
	_check(not manager.save_game(_make_state(3, 300)), "rename keep: save_game returns false")
	_check(not FileAccess.file_exists(_base_path + ".bak.tmp"), "rename keep: .bak.tmp cleaned")
	_check(not FileAccess.file_exists(_base_path + ".bak.old"), "rename keep: .bak.old cleaned")
	_check(not FileAccess.file_exists(_base_path + ".tmp"), "rename keep: main .tmp cleaned")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 200, "rename keep: previous main intact")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK and int(backup.get("floor", 0)) == 1 and int(backup.get("gold", 0)) == 100, "rename keep: existing backup kept")

func _test_main_rename_failure_restores_main_from_backup() -> void:
	_cleanup()
	var manager = _new_failing_manager()
	_check(manager.save_game(_make_state(1, 100)), "main rename: first save succeeds")
	_check(manager.save_game(_make_state(2, 200)), "main rename: second save succeeds")
	manager.fail_rename_to_suffix = "save_v1.json"
	manager.rename_failures_remaining = 1
	manager.rename_failure_removes_destination = false
	_check(not manager.save_game(_make_state(3, 300)), "main rename: save_game returns false")
	_check(not FileAccess.file_exists(_base_path + ".tmp"), "main rename: .tmp cleaned")
	_check(not FileAccess.file_exists(_base_path + ".bak.tmp"), "main rename: .bak.tmp cleaned")
	_check(not FileAccess.file_exists(_base_path + ".bak.old"), "main rename: .bak.old cleaned")
	_check(FileAccess.file_exists(_base_path), "main rename: main restored")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 2 and int(loaded.get("gold", 0)) == 200, "main rename: previous main state restored")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK, "main rename: backup remains valid")

func _test_restore_from_backup_when_primary_missing() -> void:
	_cleanup()
	var manager = _new_manager()
	manager.save_game(_make_state(2, 110))
	manager.save_game(_make_state(3, 140))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_base_path))
	var restored: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_RECOVERED_FROM_BACKUP, "missing primary: RECOVERED_FROM_BACKUP status")
	_check(int(restored.get("floor", 0)) == 2 and int(restored.get("gold", 0)) == 110, "missing primary: backup restored")

func _test_corrupt_file_is_preserved_and_reported() -> void:
	_cleanup()
	_write_raw('{"version": 1, "heroes": [')
	var manager = _new_manager()
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "corrupt: load result is empty")
	_check(manager.last_load_status == SaveManagerScript.LOAD_CORRUPT, "corrupt: CORRUPT status")
	_check(not manager.last_archived_path.is_empty(), "corrupt: archived path reported")
	_check(FileAccess.file_exists(manager.last_archived_path), "corrupt: archived copy exists")
	_check(not FileAccess.file_exists(_base_path), "corrupt: damaged primary moved aside")
	var archived_path: String = manager.last_archived_path
	_check(manager.save_game(_make_state(1, 100)), "corrupt: new save succeeds after quarantine")
	_check(FileAccess.file_exists(archived_path), "corrupt: archived copy survives new save")
	var loaded_after: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded_after.get("floor", 0)) == 1, "corrupt: new save loads normally")

func _test_corrupt_primary_recovers_from_backup() -> void:
	_cleanup()
	var manager = _new_manager()
	manager.save_game(_make_state(2, 110))
	manager.save_game(_make_state(3, 140))
	_write_raw("{ broken")
	var recovered: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_RECOVERED_FROM_BACKUP, "corrupt+backup: RECOVERED_FROM_BACKUP status")
	_check(int(recovered.get("floor", 0)) == 2 and int(recovered.get("gold", 0)) == 110, "corrupt+backup: backup restored")
	_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "corrupt+backup: damaged file archived")

func _test_invalid_structure_cases() -> void:
	var base_hero := _make_hero("h001", "Рейн", "Воин", 145, 22, 8)
	var base_payload := {"version": 1, "heroes": [base_hero], "floor": 1, "gold": 100}
	var cases: Array[Dictionary] = []
	cases.append({"name": "root is array", "payload": [base_payload]})
	var no_version: Dictionary = base_payload.duplicate(true)
	no_version.erase("version")
	cases.append({"name": "missing version", "payload": no_version})
	var string_version: Dictionary = base_payload.duplicate(true)
	string_version["version"] = "1"
	cases.append({"name": "version is string", "payload": string_version})
	var fractional_version: Dictionary = base_payload.duplicate(true)
	fractional_version["version"] = 1.5
	cases.append({"name": "fractional version", "payload": fractional_version})
	var no_heroes: Dictionary = base_payload.duplicate(true)
	no_heroes.erase("heroes")
	cases.append({"name": "missing heroes", "payload": no_heroes})
	var empty_heroes: Dictionary = base_payload.duplicate(true)
	empty_heroes["heroes"] = []
	cases.append({"name": "empty heroes", "payload": empty_heroes})
	var wrong_heroes_type: Dictionary = base_payload.duplicate(true)
	wrong_heroes_type["heroes"] = "oops"
	cases.append({"name": "heroes not array", "payload": wrong_heroes_type})
	var hero_not_object: Dictionary = base_payload.duplicate(true)
	hero_not_object["heroes"] = ["h001"]
	cases.append({"name": "hero not object", "payload": hero_not_object})
	var missing_hero_field: Dictionary = base_payload.duplicate(true)
	missing_hero_field["heroes"] = [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)]
	missing_hero_field["heroes"][0].erase("defense")
	cases.append({"name": "missing hero field", "payload": missing_hero_field})
	var string_hp: Dictionary = base_payload.duplicate(true)
	string_hp["heroes"] = [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)]
	string_hp["heroes"][0]["hp"] = "145"
	cases.append({"name": "hp is string", "payload": string_hp})
	var hp_above_max: Dictionary = base_payload.duplicate(true)
	hp_above_max["heroes"] = [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)]
	hp_above_max["heroes"][0]["hp"] = 999
	cases.append({"name": "hp above max_hp", "payload": hp_above_max})
	var bad_alive: Dictionary = base_payload.duplicate(true)
	bad_alive["heroes"] = [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)]
	bad_alive["heroes"][0]["alive"] = "true"
	cases.append({"name": "alive is string", "payload": bad_alive})
	var zero_level: Dictionary = base_payload.duplicate(true)
	zero_level["heroes"] = [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)]
	zero_level["heroes"][0]["level"] = 0
	cases.append({"name": "zero level", "payload": zero_level})
	var zero_floor: Dictionary = base_payload.duplicate(true)
	zero_floor["floor"] = 0
	cases.append({"name": "zero floor", "payload": zero_floor})
	var fractional_floor: Dictionary = base_payload.duplicate(true)
	fractional_floor["floor"] = 1.5
	cases.append({"name": "fractional floor", "payload": fractional_floor})
	var negative_gold: Dictionary = base_payload.duplicate(true)
	negative_gold["gold"] = -1
	cases.append({"name": "negative gold", "payload": negative_gold})
	var six_heroes: Dictionary = base_payload.duplicate(true)
	six_heroes["heroes"] = []
	for i in range(6):
		six_heroes["heroes"].append(_make_hero("h%03d" % (i + 1), "Герой", "Воин", 100, 10, 5))
	cases.append({"name": "six heroes", "payload": six_heroes})
	for test_case in cases:
		_cleanup()
		_write_raw(JSON.stringify(test_case["payload"]))
		var manager = _new_manager()
		var loaded: Dictionary = manager.load_game()
		var case_name := String(test_case["name"])
		_check(loaded.is_empty(), "invalid (%s): load result is empty" % case_name)
		_check(manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "invalid (%s): INVALID_STRUCTURE status" % case_name)
		_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "invalid (%s): damaged file archived" % case_name)

func _test_unsupported_version_is_preserved() -> void:
	_cleanup()
	var payload := {
		"version": 2,
		"heroes": [_make_hero("h001", "Рейн", "Воин", 145, 22, 8)],
		"floor": 5,
		"gold": 500
	}
	_write_raw(JSON.stringify(payload))
	var manager = _new_manager()
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "unsupported: load result is empty")
	_check(manager.last_load_status == SaveManagerScript.LOAD_UNSUPPORTED_VERSION, "unsupported: UNSUPPORTED_VERSION status")
	_check(manager.last_found_version == 2, "unsupported: found version reported")
	_check(not manager.last_archived_path.is_empty(), "unsupported: archived path reported")
	_check(FileAccess.file_exists(manager.last_archived_path), "unsupported: archived copy exists")
	var archived_text := FileAccess.get_file_as_string(manager.last_archived_path)
	var archived_data: Variant = JSON.parse_string(archived_text)
	var archived_version := -1
	if typeof(archived_data) == TYPE_DICTIONARY:
		var archived_dict: Dictionary = archived_data
		archived_version = int(archived_dict.get("version", -1))
	_check(archived_version == 2, "unsupported: archived copy keeps original content")
	_check(not FileAccess.file_exists(_base_path), "unsupported: incompatible primary moved aside")
	var archived_path: String = manager.last_archived_path
	_check(manager.save_game(_make_state(1, 100)), "unsupported: new save succeeds")
	_check(FileAccess.file_exists(archived_path), "unsupported: archived copy survives new save")
	manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "unsupported: new save loads normally")

func _test_invalid_state_does_not_overwrite_save() -> void:
	_cleanup()
	var manager = _new_manager()
	_check(manager.save_game(_make_state(4, 200)), "invalid state: initial save succeeds")
	var bad_state := _make_state(9, 999)
	bad_state["heroes"] = []
	_check(not manager.save_game(bad_state), "invalid state: save_game returns false")
	_check(not manager.last_save_error.is_empty(), "invalid state: error message is set")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "invalid state: previous save still valid")
	_check(int(loaded.get("floor", 0)) == 4 and int(loaded.get("gold", 0)) == 200, "invalid state: previous save is untouched")

func _test_write_error_returns_false() -> void:
	_cleanup()
	var bad_path := "%s/missing_dir_%d/save_v1.json" % [_test_dir, Time.get_ticks_usec()]
	var manager = SaveManagerScript.new(bad_path)
	_check(not manager.save_game(_make_state(1, 100)), "write error: save_game returns false")
	_check(not manager.last_save_error.is_empty(), "write error: error message is set")
	_check(not FileAccess.file_exists(bad_path), "write error: no save file created")

func _test_damaged_primary_does_not_destroy_valid_backup() -> void:
	_cleanup()
	var manager = _new_manager()
	manager.save_game(_make_state(2, 110))
	manager.save_game(_make_state(3, 140))
	_write_raw("{ broken")
	_check(manager.save_game(_make_state(4, 200)), "damaged primary: save succeeds")
	_check(not manager.last_archived_path.is_empty() and FileAccess.file_exists(manager.last_archived_path), "damaged primary: archived before overwrite")
	var backup_manager = SaveManagerScript.new(_base_path + ".bak")
	var backup: Dictionary = backup_manager.load_game()
	_check(backup_manager.last_load_status == SaveManagerScript.LOAD_OK, "damaged primary: backup stays valid")
	_check(int(backup.get("floor", 0)) == 2 and int(backup.get("gold", 0)) == 110, "damaged primary: backup keeps previous state")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK and int(loaded.get("floor", 0)) == 4, "damaged primary: new save loads")

func _test_guild_time_roundtrip_and_defaults() -> void:
	_cleanup()
	var manager = _new_manager()
	var state := _make_state(2, 120)
	state["guild_time"] = 7
	_check(manager.save_game(state), "guild time: save with guild_time succeeds")
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "guild time: load OK")
	_check(typeof(loaded.get("guild_time", null)) == TYPE_INT and int(loaded.get("guild_time", -1)) == 7, "guild time: restored as int")
	var default_state := _make_state(2, 120)
	_check(manager.save_game(default_state), "guild time: save without guild_time succeeds")
	var loaded_default: Dictionary = manager.load_game()
	_check(int(loaded_default.get("guild_time", -1)) == 0, "guild time: defaults to 0")
	var legacy_raw := '{"version": 1, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "guild_time": 4.0}'
	_write_raw(legacy_raw)
	var legacy_manager = _new_manager()
	var legacy_loaded: Dictionary = legacy_manager.load_game()
	_check(legacy_manager.last_load_status == SaveManagerScript.LOAD_OK, "guild time: raw float save loads")
	_check(typeof(legacy_loaded.get("guild_time", null)) == TYPE_INT and int(legacy_loaded.get("guild_time", -1)) == 4, "guild time: float normalized to int")
	for entry in [["negative", -1], ["fractional", 1.5], ["string", "3"], ["boolean", true], ["null", null], ["array", []], ["object", {}], ["overflow", 2147483648]]:
		_cleanup()
		var invalid_raw := '{"version": 1, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "guild_time": %s}' % JSON.stringify(entry[1])
		_write_raw(invalid_raw)
		var invalid_manager = _new_manager()
		var invalid_loaded: Dictionary = invalid_manager.load_game()
		_check(invalid_loaded.is_empty(), "guild time invalid (%s): rejected" % String(entry[0]))
		_check(invalid_manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "guild time invalid (%s): status" % String(entry[0]))
	for bound in [0, 2147483647]:
		_cleanup()
		var bound_raw := '{"version": 1, "heroes": [{"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145, "attack": 22, "defense": 8, "alive": true, "xp": 0}], "floor": 1, "gold": 100, "guild_time": %s}' % JSON.stringify(bound)
		_write_raw(bound_raw)
		var bound_manager = _new_manager()
		var bound_loaded: Dictionary = bound_manager.load_game()
		_check(bound_manager.last_load_status == SaveManagerScript.LOAD_OK, "guild time bound (%d): loads" % bound)
		_check(typeof(bound_loaded.get("guild_time", null)) == TYPE_INT and int(bound_loaded.get("guild_time", -1)) == bound, "guild time bound (%d): value restored" % bound)
	_cleanup()
	var guard_manager = _new_manager()
	_check(guard_manager.save_game(_make_state(2, 120)), "guild time guard: base save succeeds")
	var boundary_state := _make_state(2, 120)
	boundary_state["guild_time"] = 2147483647
	_check(guard_manager.save_game(boundary_state), "guild time guard: max int32 accepted")
	for invalid_value in [null, -1, 2147483648, "5", 1.5]:
		var bad_state := _make_state(2, 120)
		bad_state["guild_time"] = invalid_value
		_check(not guard_manager.save_game(bad_state), "guild time guard: invalid state value rejected (%s)" % str(invalid_value))
	_check(guard_manager.load_game().get("guild_time", -1) == 2147483647, "guild time guard: rejected saves do not overwrite previous save")
	_cleanup()
