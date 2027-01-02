extends SceneTree

const ContentRegistryScript = preload("res://scripts/infrastructure/content/content_registry.gd")
const EventBus = preload("res://scripts/application/event_bus.gd")
const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const HubEventsLoader = preload("res://scripts/infrastructure/hub_events_loader.gd")
const HubLoader = preload("res://scripts/infrastructure/hub_loader.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")

const TEST_DIR := "user://content_registry_tests"
const TEST_BASE := "user://content_registry_tests/content"

var _passed := 0
var _failed := 0

func _init() -> void:
	_remove_tree(TEST_DIR)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_run_tests()
	_remove_tree(TEST_DIR)
	print("\nContentRegistry tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_legacy_adapters_lazy_and_errors()
	_test_legacy_equivalence_with_loaders()
	_test_legacy_battle_rules_fallback()
	_test_legacy_hub_events_professions_index()
	_test_legacy_rpg_catalogs_override()
	_test_legacy_hero_content_attempt_once()
	_test_legacy_guild_activities_and_config()
	_test_default_manifest()
	_test_manifest_errors()
	_test_manifest_validation_edge_cases()
	_test_indexes_entities_and_cache()
	_test_entity_errors()
	_test_security_paths()
	_test_resolve_ref_and_sub_index()
	_test_rpg_index_shape()
	_test_validate_all()
	_test_validate_all_many_errors()
	_test_unload_and_stats()
	_test_events()
	_test_boundaries()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _write_file(rel_path: String, text: String) -> bool:
	var full := TEST_BASE + "/" + rel_path
	var dir_path := full.get_base_dir()
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	if dir_error != OK and DirAccess.open(dir_path) == null:
		return false
	var file := FileAccess.open(full, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var entry_name := dir.get_next()
		while not entry_name.is_empty():
			if entry_name != "." and entry_name != "..":
				var full := path + "/" + entry_name
				if dir.current_is_dir():
					_remove_tree(full)
				else:
					DirAccess.remove_absolute(ProjectSettings.globalize_path(full))
			entry_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _write_valid_fixture() -> void:
	_write_file("manifest.json", JSON.stringify({
		"schema_version": 1,
		"content_version": "9.9.9",
		"kinds": ["heroes", "creatures"]
	}))
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [{"id": "h001", "path": "heroes/h001/hero.json"}]
	}))
	_write_file("heroes/h001/hero.json", JSON.stringify({
		"schema_version": 1,
		"id": "h001",
		"name": "Тестовый герой",
		"class_ref": "classes/class_warrior",
		"ability_refs": ["class_abilities/ability_second_wind"]
	}))
	_write_file("creatures/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "creatures",
		"ids": ["goblin"]
	}))
	_write_file("creatures/goblin.json", JSON.stringify({
		"schema_version": 1,
		"id": "goblin",
		"name": "Гоблин"
	}))
	_write_file("floors/floor_001/rooms.json", JSON.stringify({
		"kind": "rooms",
		"ids": ["room_001"]
	}))
	_write_file("floors/floor_001/rooms/room_001.json", JSON.stringify({
		"schema_version": 1,
		"id": "room_001",
		"title": "Зал"
	}))

func _has_error_code(errors: Array, code: String) -> bool:
	for raw_error in errors:
		if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("code", "")) == code:
			return true
	return false

# --- Legacy-адаптеры ----------------------------------------------------------

class FakeHubLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var content: Dictionary = {}
	func load_hub(_path: String = "") -> Dictionary:
		calls += 1
		return content

class FakeProfessionsLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var content: Dictionary = {}
	func load_professions(_path: String = "") -> Dictionary:
		calls += 1
		return content

class FakeHubEventsLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var last_path := ""
	var last_index: Dictionary = {}
	var content: Dictionary = {}
	func load_events(path: String = "", professions_index: Dictionary = {}) -> Dictionary:
		calls += 1
		last_path = path
		last_index = professions_index.duplicate(true)
		return content

class FakeGachaLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var content: Dictionary = {}
	func load_content(_banners_path: String = "", _heroes_path: String = "", _professions_path: String = "") -> Dictionary:
		calls += 1
		return content

class FakeMissionsLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var missions: Array = []
	func load_missions(_path: String = "") -> Array[Dictionary]:
		calls += 1
		var result: Array[Dictionary] = []
		for item in missions:
			if typeof(item) == TYPE_DICTIONARY:
				result.append((item as Dictionary).duplicate(true))
		return result

class FakeRpgLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var data: Dictionary = {}
	func load_all(_base_dir: String = "") -> Dictionary:
		calls += 1
		return data

class FakeHeroContentLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var party: Array = []
	func load_starting_party(_path: String = "") -> Array[Dictionary]:
		calls += 1
		var result: Array[Dictionary] = []
		for item in party:
			if typeof(item) == TYPE_DICTIONARY:
				result.append((item as Dictionary).duplicate(true))
		return result

class FakeActivitiesLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var activities: Array = []
	func load_activities(_path: String = "") -> Array[Dictionary]:
		calls += 1
		var result: Array[Dictionary] = []
		for item in activities:
			if typeof(item) == TYPE_DICTIONARY:
				result.append((item as Dictionary).duplicate(true))
		return result

class FakeConfigLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var config: Dictionary = {}
	func load_config(_path: String = "") -> Dictionary:
		calls += 1
		return config

class FailingRulesLoader:
	extends RefCounted
	var last_error := "fake rules failure"
	var calls := 0
	func load_rules(_path: String = "") -> Dictionary:
		calls += 1
		return {}

class CustomRulesLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	var rules: Dictionary = {}
	func load_rules(_path: String = "") -> Dictionary:
		calls += 1
		return rules

class FlakyRulesLoader:
	extends RefCounted
	var last_error := ""
	var calls := 0
	func load_rules(_path: String = "") -> Dictionary:
		calls += 1
		if calls == 1:
			last_error = "rules down"
			return {}
		last_error = ""
		return {"solo_floor_limit": 7}

func _test_legacy_adapters_lazy_and_errors() -> void:
	var registry = ContentRegistryScript.new()
	_check(registry.has_legacy("hub") and registry.has_legacy("battle_rules") and registry.has_legacy("rpg_catalogs") and registry.has_legacy("zov_economy"), "legacy: eleven adapters registered (N3a adds zov_economy)")
	_check(registry.legacy_kinds().size() == 11, "legacy: exactly 11 kinds")
	var fake = FakeHubLoader.new()
	fake.last_error = "fake hub failure"
	registry.set_legacy_loader("hub", fake)
	_check(fake.calls == 0, "legacy: loader not called before access")
	var first: Variant = registry.legacy_data("hub")
	_check(typeof(first) == TYPE_DICTIONARY and (first as Dictionary).is_empty(), "legacy: failed hub returns empty")
	_check(fake.calls == 1, "legacy: failing loader called once")
	_check(registry.legacy_error("hub") == "fake hub failure", "legacy: hub error text kept")
	registry.legacy_data("hub")
	_check(fake.calls == 2, "legacy: failed load retried (not cached)")
	fake.content = {"locations": [{"id": "hub_a"}]}
	fake.last_error = ""
	var loaded: Variant = registry.legacy_data("hub")
	_check(typeof(loaded) == TYPE_DICTIONARY and not (loaded as Dictionary).is_empty(), "legacy: recovery loads hub")
	_check(registry.legacy_error("hub") == "", "legacy: error cleared on success")
	registry.legacy_data("hub")
	_check(fake.calls == 3, "legacy: successful load cached")
	_check(registry.legacy_attempted("hub"), "legacy: attempted set after success")
	# Повторное обращение возвращает тот же кэш без вызова загрузчика;
	# глубокие копии наружу делают фасады (dispatch/GameSession).
	var again: Variant = registry.legacy_data("hub")
	_check(((again as Dictionary).get("locations", []) as Array).size() == 1 and fake.calls == 3, "legacy: cached content returned without reload")
	# Профессии: пустой last_error даёт fallback-текст ошибки.
	var prof = FakeProfessionsLoader.new()
	registry.set_legacy_loader("professions", prof)
	_check((registry.legacy_data("professions") as Dictionary).is_empty(), "legacy: professions empty on failure")
	_check(registry.legacy_error("professions") == "каталог профессий недоступен", "legacy: professions fallback error text")
	# reset сбрасывает кэш и ошибку.
	prof.content = {"index": {"prof_a": {"name": "A"}}, "max_residents": 3}
	registry.reset_legacy("professions")
	_check(not registry.legacy_attempted("professions") and registry.legacy_error("professions") == "", "legacy: reset clears state")
	var prof_data: Dictionary = registry.legacy_data("professions")
	_check(String((prof_data.get("index", {}) as Dictionary).keys()[0]) == "prof_a", "legacy: professions loads after reset")
	# Миссии: кэш с копиями элементов.
	var missions = FakeMissionsLoader.new()
	missions.missions = [{"id": "m1", "title": "T"}]
	registry.set_legacy_loader("missions", missions)
	var mission_list: Variant = registry.legacy_data("missions")
	_check(typeof(mission_list) == TYPE_ARRAY and (mission_list as Array).size() == 1, "legacy: missions array loaded")
	_check(String(((mission_list as Array)[0] as Dictionary).get("id", "")) == "m1", "legacy: mission id")
	registry.legacy_data("missions")
	_check(missions.calls == 1, "legacy: missions cached")
	missions.missions = []
	missions.last_error = ""
	registry.set_legacy_loader("missions", missions)
	_check((registry.legacy_data("missions") as Array).is_empty(), "legacy: missions empty on broken loader")
	_check(registry.legacy_error("missions") == "каталог заданий недоступен", "legacy: missions fallback error")
	# Gacha и config: ошибка с fallback-текстом и повтор.
	var gacha = FakeGachaLoader.new()
	gacha.last_error = "fake gacha failure"
	registry.set_legacy_loader("gacha", gacha)
	_check((registry.legacy_data("gacha") as Dictionary).is_empty(), "legacy: gacha empty on failure")
	_check(registry.legacy_error("gacha") == "fake gacha failure", "legacy: gacha error text")
	gacha.content = {"banners": [], "heroes": {}}
	_check(not (registry.legacy_data("gacha") as Dictionary).is_empty(), "legacy: gacha retries after failure")
	var config = FakeConfigLoader.new()
	registry.set_legacy_loader("hero_generator_config", config)
	_check((registry.legacy_data("hero_generator_config") as Dictionary).is_empty(), "legacy: config empty on failure")
	_check(registry.legacy_error("hero_generator_config") == "конфигурация генератора недоступна", "legacy: config fallback error")
	config.config = {"classes": []}
	_check(not (registry.legacy_data("hero_generator_config") as Dictionary).is_empty(), "legacy: config retries after failure")

func _test_legacy_equivalence_with_loaders() -> void:
	var registry = ContentRegistryScript.new()
	var direct_hub = HubLoader.new().load_hub()
	var via_registry: Variant = registry.legacy_data("hub")
	_check(not (direct_hub as Dictionary).is_empty(), "equivalent: direct hub loader content")
	_check(JSON.stringify(direct_hub) == JSON.stringify(via_registry), "equivalent: hub registry matches direct loader")
	var direct_gacha = GachaContentLoader.new().load_content()
	_check(JSON.stringify(direct_gacha) == JSON.stringify(registry.legacy_data("gacha")), "equivalent: gacha registry matches direct loader")
	var rpg = RpgCatalogLoader.new().load_all()
	_check(JSON.stringify(rpg) == JSON.stringify(registry.legacy_data("rpg_catalogs")), "equivalent: rpg catalogs match direct loader")
	# Реальные события хаба: индекс профессий передаётся адаптером из реестра.
	var expected_events = HubEventsLoader.new().load_events(HubEventsLoader.DEFAULT_PATH, (registry.legacy_data("professions") as Dictionary).get("index", {}))
	_check(not (expected_events as Dictionary).is_empty(), "equivalent: direct hub events load")
	_check(JSON.stringify(expected_events) == JSON.stringify(registry.legacy_data("hub_events")), "equivalent: hub events match direct loader")

func _test_legacy_battle_rules_fallback() -> void:
	var registry = ContentRegistryScript.new()
	var failing = FailingRulesLoader.new()
	registry.set_legacy_loader("battle_rules", failing)
	var loaded: Variant = registry.legacy_data("battle_rules")
	_check(JSON.stringify(loaded) == JSON.stringify(BattleRulesLoader.fallback_rules()), "battle rules: fallback rules used on failure")
	_check(registry.legacy_error("battle_rules") == "fake rules failure", "battle rules: error text from loader")
	_check(not registry.legacy_attempted("battle_rules"), "battle rules: failed attempt not cached")
	registry.legacy_data("battle_rules")
	_check(failing.calls == 2, "battle rules: retried on next call")
	var custom = CustomRulesLoader.new()
	custom.rules = {"solo_floor_limit": 7}
	registry.set_legacy_loader("battle_rules", custom)
	var recovered: Dictionary = registry.legacy_data("battle_rules")
	_check(int(recovered.get("solo_floor_limit", 0)) == 7, "battle rules: working loader after failure")
	_check(registry.legacy_error("battle_rules") == "" and registry.legacy_attempted("battle_rules"), "battle rules: success cached and error cleared")
	registry.legacy_data("battle_rules")
	_check(custom.calls == 1, "battle rules: success cached (no extra call)")

func _test_legacy_hub_events_professions_index() -> void:
	var registry = ContentRegistryScript.new()
	var prof = FakeProfessionsLoader.new()
	prof.content = {"index": {"prof_blacksmith": {"hub_location": "hub_forge"}}, "max_residents": 30}
	registry.set_legacy_loader("professions", prof)
	var events = FakeHubEventsLoader.new()
	events.content = {"events": [{"id": "ev1"}]}
	registry.set_legacy_loader("hub_events", events)
	var loaded: Dictionary = registry.legacy_data("hub_events")
	_check(not loaded.is_empty(), "hub events: fake loader content loaded")
	_check(events.last_path == HubEventsLoader.DEFAULT_PATH, "hub events: default path passed by adapter")
	_check(events.last_index.has("prof_blacksmith"), "hub events: professions index wired from registry")
	_check(prof.calls == 1, "hub events: professions loaded lazily via registry")

func _test_legacy_rpg_catalogs_override() -> void:
	var registry = ContentRegistryScript.new()
	var custom = {"items": [{"id": "item_x"}]}
	registry.set_legacy_data("rpg_catalogs", custom)
	_check(JSON.stringify(registry.legacy_data("rpg_catalogs")) == JSON.stringify(custom), "rpg: explicit override returned")
	var broken = FakeRpgLoader.new()
	broken.last_error = "broken rpg"
	registry.set_legacy_data("rpg_catalogs", {})
	registry.set_legacy_loader("rpg_catalogs", broken)
	_check((registry.legacy_data("rpg_catalogs") as Dictionary).is_empty(), "rpg: broken loader yields empty")
	_check(registry.legacy_error("rpg_catalogs") == "broken rpg", "rpg: loader error exposed")
	broken.data = {"classes": [{"id": "class_warrior"}]}
	broken.last_error = ""
	var loaded: Dictionary = registry.legacy_data("rpg_catalogs")
	_check((loaded.get("classes", []) as Array).size() == 1, "rpg: retry after failure succeeds")
	_check(registry.legacy_error("rpg_catalogs") == "", "rpg: error cleared")

func _test_legacy_hero_content_attempt_once() -> void:
	var registry = ContentRegistryScript.new()
	var loader = FakeHeroContentLoader.new()
	loader.party = [{"id": "h001", "life": {}, "rpg": {}}]
	registry.set_legacy_loader("hero_content", loader)
	var first: Variant = registry.legacy_data("hero_content")
	_check(typeof(first) == TYPE_ARRAY and (first as Array).size() == 1, "hero content: loaded array")
	registry.legacy_data("hero_content")
	_check(loader.calls == 1, "hero content: attempt cached")
	var broken = FakeHeroContentLoader.new()
	broken.last_error = "forced failure"
	registry.set_legacy_loader("hero_content", broken)
	_check((registry.legacy_data("hero_content") as Array).is_empty(), "hero content: broken loader empty")
	registry.legacy_data("hero_content")
	_check(broken.calls == 1, "hero content: failed attempt not repeated until reset")
	_check(registry.legacy_error("hero_content") == "forced failure", "hero content: error kept")
	loader.party = [{"id": "h001", "life": {}, "rpg": {}}]
	registry.set_legacy_loader("hero_content", loader)
	_check((registry.legacy_data("hero_content") as Array).size() == 1, "hero content: reload after reset")

func _test_legacy_guild_activities_and_config() -> void:
	var registry = ContentRegistryScript.new()
	var broken = FakeActivitiesLoader.new()
	broken.last_error = "acts failure"
	registry.set_legacy_loader("guild_activities", broken)
	var fallback: Variant = registry.legacy_data("guild_activities")
	_check(typeof(fallback) == TYPE_ARRAY and (fallback as Array).size() == 5, "activities: five built-in fallback activities")
	_check(String(((fallback as Array)[0] as Dictionary).get("id", "")) == "guild_rest", "activities: fallback first id")
	_check(registry.legacy_error("guild_activities") == "acts failure", "activities: error kept")
	registry.legacy_data("guild_activities")
	_check(broken.calls == 1, "activities: fallback cached (no retry)")
	var working = FakeActivitiesLoader.new()
	working.activities = [{"id": "custom_rest", "type": "rest", "label": "R", "description": "D"}]
	registry.set_legacy_loader("guild_activities", working)
	var custom: Variant = registry.legacy_data("guild_activities")
	_check((custom as Array).size() == 1 and String(((custom as Array)[0] as Dictionary).get("id", "")) == "custom_rest", "activities: working loader after reset")
	# Конфиг генератора (реальный загрузчик).
	var real_registry = ContentRegistryScript.new()
	var real_config: Dictionary = real_registry.legacy_data("hero_generator_config")
	_check(not real_config.is_empty() and real_config.has("class_ids") and real_config.has("class_templates"), "config: real generator config loads via adapter")
	_check(real_registry.legacy_error("hero_generator_config") == "", "config: no error for real config")

# --- Обобщённый контент --------------------------------------------------------

func _test_default_manifest() -> void:
	var registry = ContentRegistryScript.new()
	_check(registry.base_dir == "res://content", "manifest: default base dir")
	_check(registry.load_manifest(), "manifest: repository content/manifest.json loads")
	_check(registry.last_error() == "", "manifest: no error on valid manifest")
	var available: PackedStringArray = registry.available_kinds()
	_check(available.has("battle_rules") and available.has("spells") and available.has("hub"), "manifest: available_kinds includes legacy and rpg kinds")
	var stats: Dictionary = registry.stats()
	_check(bool(stats.get("manifest_loaded", false)), "manifest: stats manifest_loaded")

func _test_manifest_errors() -> void:
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	_check(not registry.load_manifest(), "manifest errors: missing manifest returns false")
	_check(registry.last_error().contains("не найден"), "manifest errors: missing manifest message")
	_check(_has_error_code(registry.errors(), "file_not_found"), "manifest errors: file_not_found code")
	_write_file("manifest.json", "{bad json")
	registry.configure(TEST_BASE, {})
	_check(not registry.load_manifest(), "manifest errors: invalid json returns false")
	_check(_has_error_code(registry.errors(), "invalid_json"), "manifest errors: invalid_json code")
	_write_file("manifest.json", JSON.stringify({"schema_version": 2, "content_version": "1.0.0"}))
	registry.configure(TEST_BASE, {})
	_check(not registry.load_manifest(), "manifest errors: future schema rejected")
	_check(_has_error_code(registry.errors(), "schema_version_unsupported"), "manifest errors: schema_version_unsupported code")
	_write_file("manifest.json", JSON.stringify({"schema_version": 1}))
	registry.configure(TEST_BASE, {})
	_check(not registry.load_manifest(), "manifest errors: missing content_version rejected")
	_check(_has_error_code(registry.errors(), "missing_field"), "manifest errors: missing_field code")
	_write_file("manifest.json", JSON.stringify({"schema_version": 1, "content_version": "1.0.0"}))
	registry.configure(TEST_BASE, {})
	_check(registry.load_manifest(), "manifest errors: valid manifest accepted after fixes")

func _test_manifest_validation_edge_cases() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	var invalid_manifests := [
		{"manifest": {"schema_version": 1, "content_version": "1.0.0", "packs": "bad"}, "code": "bad_type", "label": "packs not array"},
		{"manifest": {"schema_version": 1, "content_version": "1.0.0", "packs": [1]}, "code": "bad_type", "label": "pack not object"},
		{"manifest": {"schema_version": 1, "content_version": "1.0.0", "kinds": "heroes"}, "code": "bad_type", "label": "kinds not array"},
		{"manifest": {"schema_version": 1, "content_version": "1.0.0", "kinds": ["Bad-Kind"]}, "code": "bad_id", "label": "invalid kind slug"},
		{"manifest": {"schema_version": 1, "content_version": ""}, "code": "bad_type", "label": "empty content_version"},
		{"manifest": {"schema_version": 1, "content_version": "x".repeat(33)}, "code": "bad_value", "label": "content_version too long"},
		{"manifest": {"schema_version": 1, "content_version": 5}, "code": "bad_type", "label": "non-string content_version"},
		{"manifest": {"content_version": "1.0.0"}, "code": "missing_field", "label": "missing manifest schema_version"}
	]
	for case in invalid_manifests:
		_write_file("manifest.json", JSON.stringify(case["manifest"]))
		registry.configure(TEST_BASE, {})
		_check(not registry.load_manifest(), "manifest edge: %s rejected" % String(case["label"]))
		_check(_has_error_code(registry.errors(), String(case["code"])), "manifest edge: %s -> %s" % [String(case["label"]), String(case["code"])])
	_write_valid_fixture()
	registry.configure(TEST_BASE, {})
	_check(registry.load_manifest(), "manifest edge: valid fixture restored")

func _test_indexes_entities_and_cache() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	_check(registry.load_manifest(), "index: manifest loads")
	_check(registry.errors().is_empty(), "index: no errors before access")
	_check(int((registry.stats().get("entities_cached", -1) as int)) == 0, "index: entity cache initially empty")
	var index: Dictionary = registry.read_index("heroes")
	_check((index.get("ids", []) as Array).size() == 1 and String((index.get("ids", []) as Array)[0]) == "h001", "index: ids parsed")
	_check(int((registry.stats().get("entities_cached", -1) as int)) == 0, "index: reading index does not load entities (lazy)")
	_check(int((registry.stats().get("indexes_cached", -1) as int)) == 1, "index: reading heroes index does not load other kinds (cross-kind lazy)")
	_check(registry.has("heroes", "h001") and not registry.has("heroes", "h404"), "index: has() by index")
	_check(registry.list_ids("creatures") == PackedStringArray(["goblin"]), "index: ids-only index lists ids")
	var entity: Dictionary = registry.get_entity("heroes", "h001")
	_check(String(entity.get("name", "")) == "Тестовый герой", "entity: loaded with fields")
	_check(int((registry.stats().get("entities_cached", -1) as int)) == 1, "entity: cached after get_entity")
	entity["name"] = "Изменено"
	var entity_again: Dictionary = registry.get_entity("heroes", "h001")
	_check(String(entity_again.get("name", "")) == "Тестовый герой", "entity: returned deep copy protects cache")
	var index_mutated: Dictionary = registry.read_index("heroes")
	(index_mutated["ids"] as Array).clear()
	_check((registry.read_index("heroes").get("ids", []) as Array).size() == 1, "index: returned copy protects cache")
	_check(registry.require_entity("creatures", "goblin").get("id", "") == "goblin", "entity: require_entity returns entity")
	_check(registry.list_ids("heroes") == PackedStringArray(["h001"]), "entity: list_ids sorted")

func _test_entity_errors() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.clear_errors()
	var missing: Dictionary = registry.get_entity("heroes", "h404")
	_check(missing.is_empty(), "errors: unknown entity returns empty")
	_check(_has_error_code(registry.errors(), "unknown_ref"), "errors: unknown entity -> unknown_ref")
	_check(registry.last_error().contains("h404"), "errors: message names id")
	_check(registry.require_entity("heroes", "h404").is_empty(), "errors: require_entity returns empty")
	_check(_has_error_code(registry.errors(), "missing_required_entity"), "errors: missing_required_entity recorded")
	_check(registry.get_entity("BadKind", "h001").is_empty(), "errors: invalid kind rejected")
	_check(_has_error_code(registry.errors(), "bad_id"), "errors: invalid kind -> bad_id")
	registry.clear_errors()
	_write_file("heroes/h002.json", "{broken")
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [
			{"id": "h001", "path": "heroes/h001/hero.json"},
			{"id": "h002", "path": "heroes/h002.json"},
			{"id": "h003", "path": "heroes/h003.json"},
			{"id": "h004", "path": "heroes/h004.json"},
			{"id": "h005", "path": "heroes/h005.json"}
		]
	}))
	registry.configure(TEST_BASE, {})
	registry.get_entity("heroes", "h002")
	_check(_has_error_code(registry.errors(), "invalid_json"), "errors: broken json -> invalid_json")
	registry.clear_errors()
	registry.get_entity("heroes", "h003")
	_check(_has_error_code(registry.errors(), "file_not_found"), "errors: missing entity file -> file_not_found")
	_write_file("heroes/h004.json", JSON.stringify({"schema_version": 9, "id": "h004"}))
	registry.clear_errors()
	registry.get_entity("heroes", "h004")
	_check(_has_error_code(registry.errors(), "schema_version_unsupported"), "errors: future entity schema rejected")
	_write_file("heroes/h005.json", JSON.stringify({"schema_version": 1, "id": "wrong_id"}))
	registry.clear_errors()
	registry.get_entity("heroes", "h005")
	_check(_has_error_code(registry.errors(), "bad_id"), "errors: entity id mismatch rejected")
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [
			{"id": "h001", "path": "heroes/h001/hero.json"},
			{"id": "h001", "path": "heroes/h001/hero.json"}
		]
	}))
	registry.configure(TEST_BASE, {})
	_check(registry.read_index("heroes").is_empty(), "errors: duplicate index id rejected")
	_check(_has_error_code(registry.errors(), "duplicate_id"), "errors: duplicate_id code")

func _test_security_paths() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	# Traversal через path в индексе отклоняется до чтения файла.
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [{"id": "h001", "path": "../outside.json"}]
	}))
	registry.configure(TEST_BASE, {})
	registry.clear_errors()
	_check(registry.read_index("heroes").is_empty(), "security: traversal in index path rejected")
	_check(_has_error_code(registry.errors(), "bad_id"), "security: traversal path -> bad_id")
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [{"id": "h001", "path": "/absolute.json"}]
	}))
	registry.configure(TEST_BASE, {})
	_check(registry.read_index("heroes").is_empty(), "security: absolute index path rejected")
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [{"id": "h001", "path": "heroes\\h001\\hero.json"}]
	}))
	registry.configure(TEST_BASE, {})
	_check(registry.read_index("heroes").is_empty(), "security: backslash index path rejected")
	_write_legacy_fixture_valid()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.clear_errors()
	_check(registry.get_index("heroes", "../outside").is_empty(), "security: traversal in sub-index name rejected")
	_check(_has_error_code(registry.errors(), "bad_id"), "security: sub-index traversal -> bad_id")
	registry.clear_errors()
	_check(registry.resolve_ref("heroes/../../secret").is_empty(), "security: traversal nested ref rejected")
	_check(_has_error_code(registry.errors(), "unknown_ref"), "security: traversal ref -> unknown_ref")
	registry.clear_errors()
	_check(registry.resolve_ref("../secret").is_empty(), "security: traversal 2-part ref rejected")
	_check(_has_error_code(registry.errors(), "bad_id"), "security: traversal 2-part ref -> bad_id")
	_check(registry.get_entity("../evil", "id").is_empty(), "security: traversal kind rejected")
	_check(_has_error_code(registry.errors(), "bad_id"), "security: traversal kind -> bad_id")

func _write_legacy_fixture_valid() -> void:
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [{"id": "h001", "path": "heroes/h001/hero.json"}]
	}))

func _test_rpg_index_shape() -> void:
	var registry = ContentRegistryScript.new()
	var index: Dictionary = registry.read_index("spells")
	var ids: Variant = index.get("ids", null)
	_check(typeof(ids) == TYPE_ARRAY, "rpg index: ids is Array (same shape as content indexes)")
	_check((ids as Array).has("spell_ember_bolt"), "rpg index: spell id listed")
	_check((index.get("entries", []) as Array).size() == (ids as Array).size(), "rpg index: entries match ids")
	var entries: Array = index.get("entries", [])
	var first_entry: Dictionary = entries[0] if not entries.is_empty() else {}
	_check(String(first_entry.get("id", "")) == String((ids as Array)[0]) and String(first_entry.get("path", "x")) == "", "rpg index: sorted entry shape")
	_check(registry.has("spells", "spell_ember_bolt") and registry.list_ids("spells").has("spell_ember_bolt"), "rpg index: has/list_ids agree")
	_check(JSON.stringify(registry.read_index("spells")) == JSON.stringify(index), "rpg index: deterministic between calls")

func _test_resolve_ref_and_sub_index() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	var hero: Dictionary = registry.resolve_ref("heroes/h001")
	_check(String(hero.get("id", "")) == "h001", "resolve_ref: content entity resolved")
	var spell: Dictionary = registry.resolve_ref("spells/spell_ember_bolt")
	_check(String(spell.get("id", "")) == "spell_ember_bolt", "resolve_ref: rpg legacy kind resolved")
	var item: Dictionary = registry.resolve_ref("items/item_restoration_draught")
	_check(String(item.get("id", "")) == "item_restoration_draught", "resolve_ref: rpg items resolved")
	_check(registry.has("spells", "spell_ember_bolt") and not registry.has("spells", "missing_spell"), "resolve_ref: has() for rpg virtual kind")
	_check(registry.list_ids("conditions").has("condition_shielded"), "resolve_ref: list_ids for rpg virtual kind")
	registry.clear_errors()
	_check(registry.resolve_ref("heroes/h999").is_empty(), "resolve_ref: unknown ref returns empty")
	_check(_has_error_code(registry.errors(), "unknown_ref"), "resolve_ref: unknown_ref recorded")
	_check(registry.resolve_ref("").is_empty() and registry.resolve_ref("noslash").is_empty(), "resolve_ref: malformed refs rejected")
	var room: Dictionary = registry.resolve_ref("floors/floor_001/rooms/room_001")
	_check(String(room.get("title", "")) == "Зал", "resolve_ref: nested path resolved")
	var sub_index: Dictionary = registry.get_index("floors/floor_001", "rooms")
	_check(sub_index.has("ids") and String((sub_index.get("ids", []) as Array)[0]) == "room_001", "get_index: sub-index loaded")
	_check(registry.get_index("floors/floor_001", "missing").is_empty(), "get_index: missing sub-index returns empty")
	_check(JSON.stringify(registry.get_index("creatures", "")) == JSON.stringify(registry.read_index("creatures")), "get_index: empty name returns kind index")

func _test_validate_all() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.clear_errors()
	var errors: Array = registry.validate_all()
	_check(errors.is_empty(), "validate_all: valid fixture passes (errors=%s)" % str(errors))
	_write_file("heroes/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "heroes",
		"entries": [
			{"id": "h001", "path": "heroes/h001/hero.json"},
			{"id": "h002", "path": "heroes/h002/hero.json"}
		]
	}))
	_write_file("heroes/h002/hero.json", JSON.stringify({
		"schema_version": 1,
		"id": "h002",
		"class_ref": "classes/missing_class"
	}))
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.clear_errors()
	var invalid_errors: Array = registry.validate_all()
	_check(_has_error_code(invalid_errors, "unknown_ref"), "validate_all: unknown ref detected")
	var bad_field := false
	for raw_error in invalid_errors:
		if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("field", "")).contains("class_ref"):
			bad_field = true
	_check(bad_field, "validate_all: error reports ref field path")
	_check(not registry.errors().is_empty(), "validate_all: errors also collected in errors()")
	var refs_off: Array = registry.validate_all({"refs": false})
	_check(refs_off.is_empty(), "validate_all: refs=false skips reference validation")

func _test_validate_all_many_errors() -> void:
	_write_valid_fixture()
	var many_entries: Array = []
	for index in range(300):
		many_entries.append({"id": "entity_%03d" % index, "path": "many/entity_%03d.json" % index})
	_write_file("many/index.json", JSON.stringify({
		"schema_version": 1,
		"kind": "many",
		"entries": many_entries
	}))
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.clear_errors()
	var first_errors: Array = registry.validate_all()
	var first_missing := 0
	for raw_error in first_errors:
		if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("code", "")) == "file_not_found" and String((raw_error as Dictionary).get("kind", "")) == "many":
			first_missing += 1
	_check(first_missing == 300, "validate_all many: all 300 missing entities reported (got %d)" % first_missing)
	_check(registry.errors().size() <= 256, "validate_all many: persistent errors log capped at 256")
	var second_errors: Array = registry.validate_all()
	var second_missing := 0
	for raw_error in second_errors:
		if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("code", "")) == "file_not_found" and String((raw_error as Dictionary).get("kind", "")) == "many":
			second_missing += 1
	_check(second_missing == 300, "validate_all many: repeated call still reports 300 (not clipped by MAX_ERRORS)")
	_check(second_errors.size() == first_errors.size(), "validate_all many: repeated call same error count")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/many/index.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BASE + "/many"))

func _test_unload_and_stats() -> void:
	_write_valid_fixture()
	var registry = ContentRegistryScript.new()
	registry.configure(TEST_BASE, {})
	registry.load_manifest()
	registry.get_entity("heroes", "h001")
	_check(int((registry.stats().get("entities_cached", 0) as int)) == 1, "unload: entity cached before unload")
	registry.get_index("floors/floor_001", "rooms")
	_check(int((registry.stats().get("sub_indexes_cached", 0) as int)) == 1, "unload: sub-index cached before unload")
	registry.unload("heroes")
	registry.unload("floors")
	_check(int((registry.stats().get("entities_cached", 0) as int)) == 0, "unload: entities evicted for kind")
	_check(int((registry.stats().get("sub_indexes_cached", 0) as int)) == 0, "unload: sub-index evicted for kind")
	_check(not registry.read_index("heroes").is_empty(), "unload: index reloads after unload")
	_check(registry.get_entity("heroes", "h001").get("id", "") == "h001", "unload: entity reloads after unload")
	# Legacy unload сбрасывает кэш адаптера.
	var fake = FakeHubLoader.new()
	fake.content = {"locations": [{"id": "hub_a"}]}
	registry.set_legacy_loader("hub", fake)
	registry.legacy_data("hub")
	_check(registry.legacy_attempted("hub"), "unload: legacy cached before unload")
	registry.unload("hub")
	_check(not registry.legacy_attempted("hub"), "unload: legacy adapter reset")
	_check((registry.legacy_data("hub") as Dictionary).get("locations", []).size() == 1, "unload: legacy reloads after unload")
	_check(fake.calls == 2, "unload: legacy loader called again after unload")
	var stats: Dictionary = registry.stats()
	for key in ["base_dir", "manifest_loaded", "available_kinds", "indexes_cached", "entities_cached", "errors", "legacy"]:
		_check(stats.has(key), "stats: key %s present" % key)

func _test_events() -> void:
	_write_valid_fixture()
	var bus = EventBus.new()
	var registry = ContentRegistryScript.new(bus)
	registry.configure(TEST_BASE, {})
	var loaded_events: Array = []
	var error_events: Array = []
	var on_loaded := func(payload: Dictionary) -> void: loaded_events.append(payload.duplicate(true))
	var on_error := func(payload: Dictionary) -> void: error_events.append(payload.duplicate(true))
	bus.subscribe("content_loaded", on_loaded)
	bus.subscribe("content_error", on_error)
	registry.load_manifest()
	_check(loaded_events.size() == 1 and String((loaded_events[0] as Dictionary).get("kind", "")) == "manifest", "events: manifest content_loaded published")
	loaded_events.clear()
	registry.read_index("heroes")
	_check(loaded_events.size() == 1 and String((loaded_events[0] as Dictionary).get("id", "")) == "index", "events: index content_loaded published")
	loaded_events.clear()
	registry.get_entity("heroes", "h001")
	_check(loaded_events.size() == 1 and String((loaded_events[0] as Dictionary).get("id", "")) == "h001", "events: entity content_loaded published")
	loaded_events.clear()
	registry.get_entity("heroes", "h001")
	_check(loaded_events.is_empty(), "events: cached entity does not republish content_loaded")
	registry.get_entity("heroes", "h404")
	_check(not error_events.is_empty() and _has_error_code(error_events, "unknown_ref"), "events: content_error published on missing entity")
	# Legacy: ошибка пишется один раз на текст ошибки, успех — при переходе к данным.
	var legacy_bus = EventBus.new()
	var legacy_registry = ContentRegistryScript.new(legacy_bus)
	var legacy_loaded: Array = []
	var legacy_errors: Array = []
	legacy_bus.subscribe("content_loaded", func(payload: Dictionary) -> void: legacy_loaded.append(payload.duplicate(true)))
	legacy_bus.subscribe("content_error", func(payload: Dictionary) -> void: legacy_errors.append(payload.duplicate(true)))
	var fake = FakeHubLoader.new()
	fake.last_error = "hub down"
	legacy_registry.set_legacy_loader("hub", fake)
	legacy_registry.legacy_data("hub")
	legacy_registry.legacy_data("hub")
	_check(legacy_errors.size() == 1 and String((legacy_errors[0] as Dictionary).get("kind", "")) == "hub", "events: legacy content_error published once per error text")
	fake.content = {"locations": [{"id": "hub_a"}]}
	fake.last_error = ""
	legacy_registry.legacy_data("hub")
	_check(legacy_loaded.size() == 1 and String((legacy_loaded[0] as Dictionary).get("kind", "")) == "hub", "events: legacy content_loaded published on recovery")
	legacy_registry.legacy_data("hub")
	_check(legacy_loaded.size() == 1, "events: cached legacy data does not republish")
	# Battle rules: ошибка (fallback) -> восстановление реальными правилами публикует content_loaded.
	var rules_bus = EventBus.new()
	var rules_registry = ContentRegistryScript.new(rules_bus)
	var rules_loaded: Array = []
	var rules_errors: Array = []
	rules_bus.subscribe("content_loaded", func(payload: Dictionary) -> void: rules_loaded.append(payload.duplicate(true)))
	rules_bus.subscribe("content_error", func(payload: Dictionary) -> void: rules_errors.append(payload.duplicate(true)))
	rules_registry.set_legacy_loader("battle_rules", FlakyRulesLoader.new())
	var fallback_rules: Variant = rules_registry.legacy_data("battle_rules")
	_check(JSON.stringify(fallback_rules) == JSON.stringify(BattleRulesLoader.fallback_rules()), "events: battle rules fallback on first failure")
	_check(rules_errors.size() == 1 and String((rules_errors[0] as Dictionary).get("kind", "")) == "battle_rules", "events: battle rules error published")
	_check(rules_loaded.is_empty(), "events: no content_loaded for fallback data")
	var recovered_rules: Dictionary = rules_registry.legacy_data("battle_rules")
	_check(int(recovered_rules.get("solo_floor_limit", 0)) == 7, "events: battle rules recovered on retry")
	_check(rules_loaded.size() == 1 and String((rules_loaded[0] as Dictionary).get("kind", "")) == "battle_rules", "events: battle rules recovery publishes content_loaded")
	rules_registry.legacy_data("battle_rules")
	_check(rules_loaded.size() == 1, "events: cached battle rules do not republish")

func _test_boundaries() -> void:
	var session_source := FileAccess.get_file_as_string("res://scripts/application/game_session.gd")
	_check(not session_source.is_empty(), "boundary: game_session.gd readable")
	for forbidden in [
		"FileAccess", "DirAccess", "res://data/", "res://content/", "DEFAULT_PATH",
		".load_rules(", ".load_hub(", ".load_events(", ".load_professions(",
		".load_content(", ".load_missions(", ".load_activities(", ".load_config(", ".load_all(",
		"HubLoader.new", "GachaContentLoader.new", "MissionsLoader.new", "ProfessionsLoader.new",
		"GuildActivitiesLoader.new", "RpgCatalogLoader.new", "HeroContentLoader.new",
		"HeroGeneratorConfigLoader.new", "BattleRulesLoader.new", "HubEventsLoader.new"
	]:
		_check(not session_source.contains(forbidden), "boundary: game_session.gd free of I/O and direct loaders (%s)" % forbidden)
	_check(session_source.contains("ContentRegistry") and session_source.contains("SaveApplier"), "boundary: game_session.gd delegates to ContentRegistry/SaveApplier")
	_check(session_source.contains("HubEventsLoader") and session_source.contains("func _build_hub_schedule"), "boundary: game_session wires hub events formatter and schedule")
	_check(not session_source.contains("HubLobby"), "boundary: game_session does not touch UI lobby")
	var adapter_source := FileAccess.get_file_as_string("res://scripts/infrastructure/content/legacy_content_adapter.gd")
	_check(not adapter_source.is_empty(), "boundary: legacy_content_adapter.gd readable")
	for forbidden in ["GameSession", "SaveManager", "HubLobby", "GameView", "RandomNumberGenerator", "Time.", "randi", "randf"]:
		_check(not adapter_source.contains(forbidden), "boundary: legacy_content_adapter.gd is infrastructure only (%s)" % forbidden)
	_check(adapter_source.contains("last_error") and adapter_source.contains("fallback"), "boundary: adapter keeps error/fallback semantics")
	var applier_source := FileAccess.get_file_as_string("res://scripts/application/save_applier.gd")
	_check(not applier_source.is_empty(), "boundary: save_applier.gd readable")
	for forbidden in ["FileAccess", "DirAccess", "res://data/", "res://content/", "DEFAULT_PATH"]:
		_check(not applier_source.contains(forbidden), "boundary: save_applier.gd free of I/O (%s)" % forbidden)
	_check(applier_source.contains("func build_snapshot") and applier_source.contains("func apply_loaded"), "boundary: save_applier exposes snapshot/apply API")
	var game_source := FileAccess.get_file_as_string("res://scripts/core/game.gd")
	_check(not game_source.is_empty(), "boundary: game.gd readable")
	_check(not game_source.contains("BattleRulesLoader") and not game_source.contains("battle_rules_loader"), "boundary: game.gd has no unused battle rules loader")
	var registry_source := FileAccess.get_file_as_string("res://scripts/infrastructure/content/content_registry.gd")
	_check(registry_source.contains("FileAccess") and registry_source.contains("func load_manifest") and registry_source.contains("func resolve_ref"), "boundary: ContentRegistry owns file I/O and API")
