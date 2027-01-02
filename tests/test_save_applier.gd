extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveApplier = preload("res://scripts/application/save_applier.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const SaveMigrations = preload("res://scripts/infrastructure/save_migrations.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")

const TEST_DIR := "user://save_applier_tests"
const TEST_PATH := "user://save_applier_tests/legacy_save.json"
const REFERENCE_PATH := "res://tests/fixtures/save/v2_state_reference.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nSaveApplier tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_v2_reference_equivalence()
	_test_snapshot_shape_without_content()
	_test_content_filters_with_real_content()
	_test_apply_loaded_normalization()
	_test_apply_loaded_migrations()
	_test_apply_loaded_residents_filtering()
	_test_load_notices()
	_test_make_hero()
	_test_boundaries()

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
		if file_name.begins_with("legacy_save.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

class CaptureRepository:
	extends "res://scripts/infrastructure/save_repository.gd"
	var captured: Dictionary = {}
	var calls := 0
	func load_game() -> Dictionary:
		last_load_status = LOAD_NOT_FOUND
		return {}
	func save_game(state: Dictionary) -> bool:
		calls += 1
		captured = state.duplicate(true)
		return true

class StatusRepository:
	extends "res://scripts/infrastructure/save_repository.gd"
	func load_game() -> Dictionary:
		return {}
	func save_game(_state: Dictionary) -> bool:
		return true

func _canonical(value: Variant) -> String:
	if typeof(value) == TYPE_DICTIONARY:
		var keys: Array = (value as Dictionary).keys()
		keys.sort_custom(func(a, b): return String(a) < String(b))
		var parts: Array[String] = []
		for key in keys:
			parts.append(JSON.stringify(String(key)) + ":" + _canonical((value as Dictionary)[key]))
		return "{" + ",".join(parts) + "}"
	if typeof(value) == TYPE_ARRAY:
		var parts: Array[String] = []
		for item in (value as Array):
			parts.append(_canonical(item))
		return "[" + ",".join(parts) + "]"
	if typeof(value) == TYPE_INT:
		return str(int(value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number) and number == floor(number) and absf(number) <= 9007199254740992.0:
			return str(int(number))
		return str(number)
	if typeof(value) == TYPE_BOOL:
		return "true" if bool(value) else "false"
	if typeof(value) == TYPE_STRING:
		return JSON.stringify(String(value))
	return str(value)

class BrokenHubLoader:
	extends RefCounted
	var last_error := "broken hub"
	func load_hub(_path: String = "") -> Dictionary:
		return {}

class BrokenMissionsLoader:
	extends RefCounted
	var last_error := "broken missions"
	func load_missions(_path: String = "") -> Array[Dictionary]:
		return []

class BrokenProfessionsLoader:
	extends RefCounted
	var last_error := "broken professions"
	func load_professions(_path: String = "") -> Dictionary:
		return {}

class BrokenRpgLoader:
	extends RefCounted
	var last_error := "broken rpg"
	func load_all(_base_dir: String = "") -> Dictionary:
		return {}

func _test_v2_reference_equivalence() -> void:
	var manager := SaveManager.new(TEST_PATH)
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	_check(manager.save_game({
		"heroes": party,
		"reserve": [],
		"floor": 3,
		"gold": 250,
		"guild_time": 2,
		"starter_seed": 0,
		"solo_start": false
	}), "reference: legacy save written")
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	# Этап N2: лимит отряда 4 — 5-й герой старого набора переносится в резерв.
	_check(session.heroes.size() == 4 and session.reserve.size() == 1 and session.floor_number == 3 and session.guild_time == 2, "reference: legacy session loaded (4 party + 1 reserve)")
	session.missions_state = {"progress": {"mission_first_victory": 2, "mission_unknown": 1}, "claimed": {"mission_first_victory": true, "mission_unknown": true}}
	session.hub_state = {"visited": {"hub_tavern": true, "hub_missing": true}, "last_location": "hub_tavern"}
	session.gacha_state = {"total_pulls": 3, "banners": {"banner_tower_call": {"pulls_since_sr_plus": 2, "pulls_since_ssr": 1}}, "duplicates": {"h001": 1}}
	session.gold = 5000
	var summoned: Dictionary = session.summon_civilians("banner_foothold_call", false, 424242)
	_check(bool(summoned.get("ok", false)), "reference: civilian summon ok")
	var new_residents: Array = summoned.get("new_residents", [])
	var assigned_id := ""
	if not new_residents.is_empty():
		var resident: Dictionary = new_residents[0]
		assigned_id = String(resident.get("citizen_id", ""))
		var professions: Dictionary = session.get_professions_content()
		var profession: Dictionary = (professions.get("index", {}) as Dictionary).get(String(resident.get("profession_id", "")), {})
		var location_id := String(profession.get("hub_location", ""))
		var assigned: Dictionary = session.assign_resident(assigned_id, location_id)
		_check(bool(assigned.get("ok", false)), "reference: resident assigned")
	if not assigned_id.is_empty():
		session.civilian_state["assignments"]["civ_unknown"] = "hub_tavern"
	session.gold = 250
	var repo := CaptureRepository.new()
	session.save_repository = repo
	_check(session.save_progress(), "reference: save_progress ok")
	_check(repo.calls == 1, "reference: save_game called once")
	_check(repo.captured.size() == 21, "reference: snapshot has 21 root fields (12 v2 + 6 v3 + 2 N3a + 1 N3b floor_progress)")
	# Этап N3a: аддитивные поля v3 `zov` (Печати Зова/искры/призыв) и `tutorial_done`.
	# Этап N3b: аддитивное поле v3 `floor_progress` (мета забегов этажей).
	var expected_keys := ["heroes", "reserve", "gacha", "missions", "hub", "residents", "civilian", "floor", "gold", "guild_time", "starter_seed", "solo_start", "content_version", "world_seed", "exploration", "narrative", "npcs", "presentation", "zov", "tutorial_done", "floor_progress"]
	var keys: Array = repo.captured.keys()
	_check(keys == expected_keys, "reference: snapshot key order preserved")
	_check(not (repo.captured.get("gacha", {}) as Dictionary).is_empty(), "reference: gacha state present")
	_check((repo.captured.get("residents", []) as Array).size() == 1, "reference: one resident in snapshot")
	var civilian_assignments: Dictionary = (repo.captured.get("civilian", {}) as Dictionary).get("assignments", {})
	_check(civilian_assignments.has(assigned_id) and not civilian_assignments.has("civ_unknown"), "reference: civilian assignments filtered")
	var missions_snapshot: Dictionary = repo.captured.get("missions", {})
	_check((missions_snapshot.get("progress", {}) as Dictionary).has("mission_first_victory") and not (missions_snapshot.get("progress", {}) as Dictionary).has("mission_unknown"), "reference: missions filtered")
	var hub_snapshot: Dictionary = repo.captured.get("hub", {})
	_check((hub_snapshot.get("visited", {}) as Dictionary).has("hub_tavern") and not (hub_snapshot.get("visited", {}) as Dictionary).has("hub_missing"), "reference: hub visited filtered")
	_check(String(hub_snapshot.get("last_location", "")) == "hub_tavern", "reference: hub last_location preserved")
	var reference_text := FileAccess.get_file_as_string(REFERENCE_PATH)
	_check(not reference_text.is_empty(), "reference: fixture file readable")
	var reference: Variant = JSON.parse_string(reference_text)
	_check(typeof(reference) == TYPE_DICTIONARY, "reference: fixture parsed")
	var legacy_subset := {}
	for legacy_key in expected_keys.slice(0, 12):
		legacy_subset[legacy_key] = repo.captured.get(legacy_key)
	# Этап N2: v2-фикстура содержит 5 героев в отряде; после загрузки с лимитом 4
	# 5-й герой переносится в резерв — сравниваем с эквивалентным ожиданием.
	var expected_reference: Dictionary = (reference as Dictionary).duplicate(true)
	var ref_heroes: Array = expected_reference.get("heroes", []) as Array
	if ref_heroes.size() > 4:
		var moved: Array = []
		while ref_heroes.size() > 4:
			moved.append(ref_heroes.pop_back())
		var expected_reserve: Array = expected_reference.get("reserve", []) as Array
		for index in range(moved.size() - 1, -1, -1):
			expected_reserve.append(moved[index])
		expected_reference["reserve"] = expected_reserve
	_check(_canonical(legacy_subset) == _canonical(expected_reference), "reference: 12 v2 fields match pre-refactor v2 fixture (5th hero moved to reserve)")
	_check(String(repo.captured.get("content_version", "")) == session.current_content_version() and not String(repo.captured.get("content_version", "")).is_empty(), "reference: v3 content_version from registry")
	_check(int(repo.captured.get("world_seed", 0)) == session.world_seed and int(repo.captured.get("world_seed", 0)) > 0, "reference: v3 world_seed stored")
	_check(_canonical(repo.captured.get("exploration", {})) == _canonical(SaveMigrations.default_exploration_state()), "reference: v3 exploration defaults")
	_check(_canonical(repo.captured.get("narrative", {})) == _canonical(SaveMigrations.default_narrative_state()), "reference: v3 narrative defaults")
	_check((repo.captured.get("npcs", {}) as Dictionary).is_empty(), "reference: v3 npcs empty")
	_check(_canonical(repo.captured.get("presentation", {})) == _canonical(SaveMigrations.default_presentation_state()), "reference: v3 presentation defaults")
	_check(_canonical(repo.captured.get("zov", {})) == _canonical(SaveMigrations.default_zov_state()), "reference: N3a zov defaults")
	_check(bool(repo.captured.get("tutorial_done", false)) == true, "reference: N3a legacy save without tutorial_done loads as passed")
	# build_snapshot напрямую даёт тот же результат (без репозитория).
	var applier = SaveApplier.new(session.content_registry)
	var direct := applier.build_snapshot({
		"heroes": session.heroes,
		"reserve": session.reserve,
		"gacha_state": session.gacha_state,
		"missions_state": session.missions_state,
		"hub_state": session.hub_state,
		"residents": session.residents,
		"civilian_state": session.civilian_state,
		"floor_number": session.floor_number,
		"gold": session.gold,
		"guild_time": session.guild_time,
		"starter_seed": session.starter_seed,
		"solo_start": session.solo_start,
		"content_version": repo.captured.get("content_version"),
		"world_seed": repo.captured.get("world_seed"),
		"exploration_state": session.exploration_state,
		"narrative_state": session.narrative_state,
		"npcs_state": session.npcs_state,
		"presentation_state": session.presentation_state,
		"zov_state": {"seals": session.zov_seals, "sparks": session.character_sparks, "summon": session.zov_summon_state},
		"tutorial_done": session.tutorial_done
	})
	_check(_canonical(direct) == _canonical(repo.captured), "reference: build_snapshot matches save_progress payload")

func _test_snapshot_shape_without_content() -> void:
	var applier = SaveApplier.new(null)
	var snapshot: Dictionary = applier.build_snapshot({
		"heroes": [{"id": "h001"}],
		"reserve": [],
		"gacha_state": {"total_pulls": 1, "banners": {}, "duplicates": {}},
		"missions_state": {"progress": {"m": 1}, "claimed": {"m": true}},
		"hub_state": {"visited": {"hub_x": true}, "last_location": " hub_x "},
		"residents": [{"id": "bad"}],
		"civilian_state": {"assignments": {"civ_1": "hub_a"}},
		"floor_number": 4,
		"gold": 123,
		"guild_time": 2,
		"starter_seed": 77,
		"solo_start": true
	})
	var expected_keys := ["heroes", "reserve", "gacha", "missions", "hub", "residents", "civilian", "floor", "gold", "guild_time", "starter_seed", "solo_start", "content_version", "world_seed", "exploration", "narrative", "npcs", "presentation", "zov", "tutorial_done", "floor_progress"]
	_check(snapshot.keys() == expected_keys, "no-content: 21 keys in v2+v3+N3a+N3b order")
	_check(_canonical(snapshot.get("zov", {})) == _canonical(SaveMigrations.default_zov_state()), "no-content: zov defaults")
	_check(_canonical(snapshot.get("floor_progress", {})) == _canonical(SaveMigrations.default_floor_progress_state()), "no-content: floor_progress defaults (N3b)")
	_check(bool(snapshot.get("tutorial_done", false)) == true, "no-content: tutorial_done defaults true for old/partial saves")
	_check(String(snapshot.get("content_version", "")) == SaveMigrations.DEFAULT_CONTENT_VERSION, "no-content: content_version default")
	_check(int(snapshot.get("world_seed", 0)) == SaveMigrations.default_world_seed_for(77), "no-content: world_seed derived from starter_seed")
	_check(_canonical(snapshot.get("exploration", {})) == _canonical(SaveMigrations.default_exploration_state()), "no-content: exploration defaults")
	_check(_canonical(snapshot.get("narrative", {})) == _canonical(SaveMigrations.default_narrative_state()), "no-content: narrative defaults")
	_check((snapshot.get("npcs", {}) as Dictionary).is_empty(), "no-content: npcs empty")
	_check(_canonical(snapshot.get("presentation", {})) == _canonical(SaveMigrations.default_presentation_state()), "no-content: presentation defaults")
	_check(int(snapshot.get("floor", 0)) == 4 and int(snapshot.get("gold", 0)) == 123 and int(snapshot.get("guild_time", 0)) == 2 and int(snapshot.get("starter_seed", 0)) == 77 and bool(snapshot.get("solo_start", false)), "no-content: scalar fields passed through")
	_check((snapshot.get("missions", {}) as Dictionary).get("progress", {}).has("m"), "no-content: missions state returned as-is without content")
	var hub_snapshot: Dictionary = snapshot.get("hub", {})
	_check((hub_snapshot.get("visited", {}) as Dictionary).has("hub_x") and String(hub_snapshot.get("last_location", "")) == "hub_x", "no-content: hub normalized only")
	_check((snapshot.get("residents", []) as Array).is_empty(), "no-content: invalid residents dropped")
	var civilian_snapshot: Dictionary = snapshot.get("civilian", {})
	_check(String((civilian_snapshot.get("assignments", {}) as Dictionary).get("civ_1", "")) == "hub_a", "no-content: civilian assignments normalized copy")

func _test_content_filters_with_real_content() -> void:
	var registry = ContentRegistry.new()
	var applier = SaveApplier.new(registry)
	var missions: Dictionary = applier.missions_state_for_save({
		"progress": {"mission_first_victory": 2, "unknown_mission": 5},
		"claimed": {"mission_first_victory": true, "unknown_mission": true}
	})
	_check((missions.get("progress", {}) as Dictionary).size() == 1 and int((missions.get("progress", {}) as Dictionary).get("mission_first_victory", 0)) == 2, "filters: known mission progress kept")
	_check((missions.get("claimed", {}) as Dictionary).size() == 1 and bool((missions.get("claimed", {}) as Dictionary).get("mission_first_victory", false)), "filters: known mission claim kept")
	var hub: Dictionary = applier.hub_state_for_save({
		"visited": {"hub_tavern": true, "hub_unknown": true},
		"last_location": "hub_unknown"
	})
	_check((hub.get("visited", {}) as Dictionary).size() == 1 and (hub.get("visited", {}) as Dictionary).has("hub_tavern"), "filters: unknown hub locations dropped")
	_check(String(hub.get("last_location", "x")) == "", "filters: unknown last_location reset")
	hub = applier.hub_state_for_save({"visited": {"hub_tavern": true}, "last_location": " hub_tavern "})
	_check(String(hub.get("last_location", "")) == "hub_tavern", "filters: known last_location trimmed")
	# Недоступный контент: missions возвращаются как есть, hub — нормализованная копия.
	var broken_registry = ContentRegistry.new()
	broken_registry.set_legacy_loader("missions", BrokenMissionsLoader.new())
	broken_registry.set_legacy_loader("hub", BrokenHubLoader.new())
	var broken_applier = SaveApplier.new(broken_registry)
	var raw_missions := {"progress": {"unknown_mission": 3}, "claimed": {"unknown_mission": true}}
	_check(JSON.stringify(broken_applier.missions_state_for_save(raw_missions)) == JSON.stringify(raw_missions), "filters: missions unavailable -> state unchanged")
	var broken_hub: Dictionary = broken_applier.hub_state_for_save({"visited": {"hub_any": true}, "last_location": "hub_any"})
	_check((broken_hub.get("visited", {}) as Dictionary).has("hub_any") and String(broken_hub.get("last_location", "")) == "hub_any", "filters: hub unavailable -> normalized state unchanged")

func _test_apply_loaded_normalization() -> void:
	var applier = SaveApplier.new(null)
	var saved := {
		"heroes": [{"id": "h001", "name": "Тест", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 3, "defense": 1, "alive": true, "xp": 0}],
		"reserve": [{"id": "h002", "name": "Резерв"}],
		"gacha": {"total_pulls": 2},
		"missions": {"progress": {}},
		"hub": {"visited": {"hub_a": true}, "last_location": "hub_a"},
		"residents": [{"id": "bad"}],
		"civilian": {"assignments": {"civ_1": "hub_a"}},
		"floor": 0,
		"gold": -7,
		"guild_time": -1,
		"starter_seed": -5,
		"solo_start": "yes"
	}
	var result: Dictionary = applier.apply_loaded(saved, null)
	_check(bool(result.get("loaded", false)), "apply: loaded with valid hero")
	_check((result.get("heroes", []) as Array).size() == 1, "apply: heroes returned")
	_check((result.get("reserve", []) as Array).size() == 1, "apply: reserve returned")
	saved["heroes"][0]["name"] = "mutated_hero"
	saved["reserve"][0]["id"] = "mutated"
	_check(String(((result.get("heroes", []) as Array)[0] as Dictionary).get("name", "")) == "Тест", "apply: heroes deep-copied from saved (repository payload not aliased)")
	_check(String(((result.get("reserve", []) as Array)[0] as Dictionary).get("id", "")) == "h002", "apply: reserve deep-copied from saved")
	var gacha: Dictionary = result.get("gacha_state", {})
	_check(int(gacha.get("total_pulls", -1)) == 2 and (gacha.get("banners", {"x": 1}) as Dictionary).is_empty() and (gacha.get("duplicates", {"x": 1}) as Dictionary).is_empty(), "apply: gacha normalized with defaults")
	var hub: Dictionary = result.get("hub_state", {})
	_check((hub.get("visited", {}) as Dictionary).has("hub_a"), "apply: hub state normalized")
	_check(int(result.get("floor_number", -1)) == 1, "apply: floor clamped to >= 1")
	_check(int(result.get("gold", -1)) == 0, "apply: gold clamped to >= 0")
	_check(int(result.get("guild_time", -1)) == 0, "apply: guild_time clamped to >= 0")
	_check(int(result.get("starter_seed", -1)) == 0, "apply: starter_seed clamped to >= 0")
	_check(bool(result.get("solo_start", true)) == false, "apply: non-bool solo_start -> false")
	_check((result.get("residents", [1]) as Array).is_empty(), "apply: invalid residents dropped")
	_check(String(result.get("content_version", "x")) == "", "apply: legacy save content_version default empty")
	_check(int(result.get("world_seed", -1)) == 0, "apply: legacy save world_seed default 0 (derive)")
	_check(_canonical(result.get("exploration_state", {})) == _canonical(SaveMigrations.default_exploration_state()), "apply: exploration defaults")
	_check(_canonical(result.get("narrative_state", {})) == _canonical(SaveMigrations.default_narrative_state()), "apply: narrative defaults")
	_check((result.get("npcs_state", {}) as Dictionary).is_empty(), "apply: npcs defaults empty")
	_check(_canonical(result.get("presentation_state", {})) == _canonical(SaveMigrations.default_presentation_state()), "apply: presentation defaults")
	var v3_saved := {
		"heroes": [{"id": "h001", "name": "Тест", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 3, "defense": 1, "alive": true, "xp": 0}],
		"exploration": {"location_ref": "floors/floor_001", "room_ref": "floors/floor_001/rooms/room_archive", "position": {"x": 80.0, "y": 192.0}, "facing": "right", "leader_hero_id": "h001", "visited_locations": ["floors/floor_001"], "rooms": {"floors/floor_001/rooms/room_archive": {"visited": true, "cleared": false}}, "objects": {"floors/floor_001/objects/object_chest_archive": {"state": "used", "interactions": 1, "consumed": true}}, "encounters_done": ["floors/floor_001/encounters/encounter_patrol_corridors"], "flags": {"gear_alpha_on": true}, "discovered": {}, "triggers": {}, "encounters": {}, "reward_claims": {"floors/floor_001/rewards/reward_archive_chest": true}, "world_items": {"pioneers_tome": {"id": "pioneers_tome", "name": "Том", "category": "book", "quantity": 1}}},
		"narrative": {"flags": {"intro": true}, "seen": ["scene_1"], "codex": ["codex_1"], "arc": "prologue", "hero_beats": {"h001": ["intro_done"]}},
		"npcs": {"floors/camp_foothold/npcs/npc_gatekeeper": {"met": true, "talk_count": 2}},
		"presentation": {"visual_costumes": {"h001": "default"}, "locale": "ru", "settings": {"audio_master": 0.8, "fullscreen": false}},
		"content_version": "0.5.0", "world_seed": 20260101, "floor": 1, "gold": 100
	}
	var v3_result: Dictionary = applier.apply_loaded(v3_saved, null)
	_check(bool(v3_result.get("loaded", false)), "apply v3: loaded")
	_check(String(v3_result.get("content_version", "")) == "0.5.0" and int(v3_result.get("world_seed", 0)) == 20260101, "apply v3: content_version/world_seed restored")
	_check(String((v3_result.get("exploration_state", {}) as Dictionary).get("room_ref", "")) == "floors/floor_001/rooms/room_archive", "apply v3: exploration restored")
	_check((v3_result.get("npcs_state", {}) as Dictionary).has("floors/camp_foothold/npcs/npc_gatekeeper"), "apply v3: npcs restored")
	_check(String((v3_result.get("narrative_state", {}) as Dictionary).get("arc", "")) == "prologue", "apply v3: narrative restored")
	_check(String(((v3_result.get("presentation_state", {}) as Dictionary).get("visual_costumes", {}) as Dictionary).get("h001", "")) == "default", "apply v3: presentation restored")
	v3_saved["exploration"]["flags"]["mutated"] = true
	_check(not ((v3_result.get("exploration_state", {}) as Dictionary).get("flags", {}) as Dictionary).has("mutated"), "apply v3: sections deep-copied")
	var empty_result: Dictionary = applier.apply_loaded({}, null)
	_check(bool(empty_result.get("loaded", true)) == false and String(empty_result.get("load_notice", "x")) == "", "apply: empty save -> not loaded, no notice")
	var no_heroes: Dictionary = applier.apply_loaded({"heroes": [], "floor": 5}, null)
	_check(bool(no_heroes.get("loaded", true)) == false, "apply: empty heroes -> not loaded")

func _test_apply_loaded_migrations() -> void:
	var life_model = CharacterLifeModel.new()
	var registry = ContentRegistry.new()
	var applier = SaveApplier.new(registry)
	var content_heroes: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	var h001_content: Dictionary = content_heroes[0]
	var placeholder_hero := {
		"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145,
		"attack": 22, "defense": 8, "alive": true, "xp": 0,
		"life": life_model.default_life()
	}
	var custom_life: Dictionary = life_model.default_life()
	custom_life["personality"]["traits"]["courage"] = 99
	custom_life["personality"]["bio"] = "Собственная история"
	var custom_hero := {"id": "h002", "name": "Кастом", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 1, "defense": 1, "alive": true, "xp": 0, "life": custom_life, "rpg": {"marker": true}}
	var mira_hero := {
		"id": "h004", "name": "Мира", "class": "Жрица", "level": 1, "hp": 10, "max_hp": 10, "attack": 1, "defense": 1, "alive": true, "xp": 0,
		"life": {
			"personality": {"traits": {"courage": 70}},
			"state": {"mood": 50},
			"goals": [{"id": "goal_mira_care", "title": "Забота", "description": "", "progress": 0, "status": "active", "trigger": "shared_training", "progress_per_trigger": 25}],
			"memories": [],
			"relationships": {}
		}
	}
	var result: Dictionary = applier.apply_loaded({"heroes": [placeholder_hero, custom_hero, mira_hero], "floor": 1, "gold": 100}, null)
	_check(bool(result.get("loaded", false)), "migrations: apply_loaded ok")
	var heroes: Array = result.get("heroes", [])
	_check(heroes.size() == 3, "migrations: three heroes returned")
	var migrated_h001: Dictionary = heroes[0]
	_check((migrated_h001.get("life", {}) as Dictionary).get("personality", {}).has("bio"), "migrations: neutral placeholder life repaired")
	var content_life: Dictionary = h001_content.get("life", {})
	_check(JSON.stringify((migrated_h001.get("life", {}) as Dictionary).get("personality", {}).get("traits", {})) == JSON.stringify((content_life.get("personality", {}) as Dictionary).get("traits", {})), "migrations: content personality restored")
	_check(typeof(migrated_h001.get("rpg", null)) == TYPE_DICTIONARY and not (migrated_h001.get("rpg", {}) as Dictionary).is_empty(), "migrations: legacy rpg restored from content")
	var untouched: Dictionary = heroes[1]
	_check(int((untouched.get("life", {}) as Dictionary)["personality"]["traits"]["courage"]) == 99, "migrations: non-neutral life untouched")
	_check(JSON.stringify(untouched.get("rpg", {})) == JSON.stringify({"marker": true}), "migrations: existing non-empty rpg untouched")
	var mira: Dictionary = heroes[2]
	_check(String(((mira.get("life", {}) as Dictionary).get("goals", []) as Array)[0].get("trigger", "")) == "training", "migrations: mira goal trigger migrated")
	# Битые RPG-каталоги: миграция rpg пропускается, life-миграция остаётся.
	var broken_registry = ContentRegistry.new()
	broken_registry.set_legacy_loader("rpg_catalogs", BrokenRpgLoader.new())
	var broken_applier = SaveApplier.new(broken_registry)
	var broken_hero := {
		"id": "h001", "name": "Рейн", "class": "Воин", "level": 1, "hp": 145, "max_hp": 145,
		"attack": 22, "defense": 8, "alive": true, "xp": 0,
		"life": life_model.default_life()
	}
	var broken_result: Dictionary = broken_applier.apply_loaded({"heroes": [broken_hero], "floor": 1, "gold": 100}, null)
	var broken_migrated: Dictionary = (broken_result.get("heroes", []) as Array)[0]
	_check(not broken_migrated.has("rpg"), "migrations: rpg skipped when catalogs unavailable")
	_check(JSON.stringify((broken_migrated.get("life", {}) as Dictionary).get("personality", {}).get("traits", {})) == JSON.stringify((content_life.get("personality", {}) as Dictionary).get("traits", {})), "migrations: life repaired even without rpg catalogs")

func _test_apply_loaded_residents_filtering() -> void:
	var registry = ContentRegistry.new()
	var applier = SaveApplier.new(registry)
	var result: Dictionary = applier.apply_loaded({
		"heroes": [{"id": "h001", "name": "Тест", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 1, "defense": 1, "alive": true, "xp": 0}],
		"residents": [{"id": "bad"}, "not_a_dict"],
		"civilian": {"assignments": {"civ_bad": "hub_tavern"}},
		"floor": 1,
		"gold": 100
	}, null)
	_check((result.get("residents", [1]) as Array).is_empty(), "residents: invalid records dropped")
	_check(((result.get("civilian_state", {}) as Dictionary).get("assignments", {"x": 1}) as Dictionary).is_empty(), "residents: assignments without residents filtered")

func _test_load_notices() -> void:
	var applier = SaveApplier.new(null)
	var repo := StatusRepository.new()
	repo.last_load_status = SaveRepository.LOAD_OK
	_check(applier.build_load_notice(repo) == "", "notice: OK -> empty")
	repo.last_load_status = SaveRepository.LOAD_NOT_FOUND
	_check(applier.build_load_notice(repo) == "", "notice: NOT_FOUND -> empty")
	repo.last_load_status = SaveRepository.LOAD_RECOVERED_FROM_BACKUP
	_check(applier.build_load_notice(repo).contains("резервная копия"), "notice: recovered from backup message")
	repo.last_load_status = SaveRepository.LOAD_CORRUPT
	repo.last_archived_path = ""
	_check(applier.build_load_notice(repo).contains("Сохранение повреждено") and not applier.build_load_notice(repo).contains("Копия файла"), "notice: corrupt without archive")
	repo.last_archived_path = "user://archived_corrupt.json"
	_check(applier.build_load_notice(repo).contains("user://archived_corrupt.json"), "notice: corrupt with archive path")
	repo.last_load_status = SaveRepository.LOAD_INVALID_STRUCTURE
	_check(applier.build_load_notice(repo).contains("повреждено"), "notice: invalid structure message")
	repo.last_load_status = SaveRepository.LOAD_UNSUPPORTED_VERSION
	repo.last_found_version = 5
	_check(applier.build_load_notice(repo).contains("5") and applier.build_load_notice(repo).contains("user://archived_corrupt.json"), "notice: unsupported version message")
	repo.last_archived_path = ""
	_check(applier.build_load_notice(repo).contains("Версия сохранения 5"), "notice: unsupported version without archive")
	repo.last_load_status = SaveRepository.LOAD_READ_ERROR
	_check(applier.build_load_notice(repo).contains("Не удалось прочитать"), "notice: read error message")
	_check(applier.build_load_notice(null) == "", "notice: null repository -> empty")
	# apply_loaded: recovered backup + валидный герой -> notice; пустой сейв -> notice.
	repo.last_load_status = SaveRepository.LOAD_RECOVERED_FROM_BACKUP
	var recovered: Dictionary = applier.apply_loaded({
		"heroes": [{"id": "h001", "name": "Тест", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 1, "defense": 1, "alive": true, "xp": 0}],
		"floor": 2,
		"gold": 150
	}, repo)
	_check(bool(recovered.get("loaded", false)) and String(recovered.get("load_notice", "")).contains("резервная копия"), "notice: apply_loaded sets recovered-backup notice")
	repo.last_load_status = SaveRepository.LOAD_UNSUPPORTED_VERSION
	repo.last_found_version = 7
	var empty: Dictionary = applier.apply_loaded({}, repo)
	_check(bool(empty.get("loaded", true)) == false and String(empty.get("load_notice", "")).contains("7"), "notice: empty save keeps load notice")
	repo.last_load_status = SaveRepository.LOAD_OK
	var normal: Dictionary = applier.apply_loaded({
		"heroes": [{"id": "h001", "name": "Тест", "class": "Воин", "level": 1, "hp": 10, "max_hp": 10, "attack": 1, "defense": 1, "alive": true, "xp": 0}],
		"floor": 1,
		"gold": 100
	}, repo)
	_check(bool(normal.get("loaded", false)) and String(normal.get("load_notice", "x")) == "", "notice: normal load has empty notice")

func _test_make_hero() -> void:
	var hero: Dictionary = SaveApplier.make_hero("hero_1", "Путник", "Воин", 100, 12, 5)
	_check(String(hero.get("id", "")) == "hero_1" and String(hero.get("name", "")) == "Путник" and String(hero.get("class", "")) == "Воин", "make_hero: identity fields")
	_check(int(hero.get("level", 0)) == 1 and int(hero.get("hp", 0)) == 100 and int(hero.get("max_hp", 0)) == 100, "make_hero: hp fields")
	_check(int(hero.get("attack", 0)) == 12 and int(hero.get("defense", 0)) == 5 and bool(hero.get("alive", false)) and int(hero.get("xp", -1)) == 0, "make_hero: combat fields")
	_check(hero.size() == 10, "make_hero: exact field set")

func _test_boundaries() -> void:
	var session_source := FileAccess.get_file_as_string("res://scripts/application/game_session.gd")
	_check(not session_source.contains("func _build_load_notice"), "boundary: load notice moved out of session")
	_check(not session_source.contains("func _migrate_legacy_life"), "boundary: legacy life migration moved out of session")
	_check(not session_source.contains("func _migrate_legacy_rpg"), "boundary: legacy rpg migration moved out of session")
	_check(not session_source.contains("func _missions_state_for_save"), "boundary: mission snapshot shaping moved out of session")
	_check(session_source.contains("save_applier.build_snapshot") and session_source.contains("save_applier.apply_loaded"), "boundary: session delegates snapshot/apply to SaveApplier")
