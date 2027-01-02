extends SceneTree

## Хаб-лобби (этап 36): загрузчик контента `data/hub_locations.json`,
## доменный сервис (детерминированное расселение героев, посещения),
## форматтер, сохранение состояния `hub`, 2D-сцена `HubLobby` (раскладка
## маркеров, hit-testing, отрисовка) и интеграция в игровой UI (кнопка «Хаб»,
## оверлей, выбор точки, действия через InputAdapter, жители, журнал).

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HubLoader = preload("res://scripts/infrastructure/hub_loader.gd")
const HubService = preload("res://scripts/domain/hub/hub_service.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const HubLobby = preload("res://scripts/presentation/ui/hub_lobby.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

const TEST_DIR := "user://hub_lobby_tests"
const TEST_PATH := "user://hub_lobby_tests/hub_save.json"
const TMP_DIR := "user://hub_lobby_tests/tmp"

var _passed := 0
var _failed := 0

class FakeHubLoader:
	var content: Dictionary = {}
	var last_error := ""
	var calls := 0
	func load_hub(_path: String = "") -> Dictionary:
		calls += 1
		if content.is_empty() and last_error.is_empty():
			last_error = "fake hub failure"
		return content

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TMP_DIR))
	if dir_error != OK and DirAccess.open(TMP_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TMP_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	await process_frame
	_test_loader_real_content()
	_test_loader_validation()
	_test_service_state()
	_test_service_residents()
	_test_formatter()
	_test_persistence()
	_test_save_validation()
	_test_lobby_layout_rules()
	_test_layer_boundaries()
	await _test_ui_new_game_locked()
	await _test_ui_wide()
	await _test_ui_compact()
	await _test_ui_unavailable()
	_cleanup()
	print("\nHubLobby tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	for dir_path in [TEST_DIR, TMP_DIR]:
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		for file_name in dir.get_files():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path + "/" + file_name))

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

## Легаси-сохранение (без solo_start): 5 фиксированных героев data/heroes.json,
## открытая гильдия — прежнее поведение хаба (жители в таверне и шатре).
func _legacy_save_payload() -> Dictionary:
	var heroes := HeroContentLoader.new().load_starting_party()
	return {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": 100
	}

func _write_legacy_save(path: String = TEST_PATH) -> bool:
	return _write_text(path, JSON.stringify(_legacy_save_payload()))

# --- 1. Загрузчик: реальный контент -----------------------------------------

func _test_loader_real_content() -> void:
	var loader = HubLoader.new()
	var content: Dictionary = loader.load_hub()
	_check(not content.is_empty(), "loader real: content loaded (%s)" % loader.last_error)
	_check(loader.last_error.is_empty(), "loader real: no error")
	if content.is_empty():
		return
	var hub: Dictionary = content.get("hub", {})
	_check(String(hub.get("id", "")) == "hub_foothold", "loader real: hub id")
	_check(String(hub.get("name", "")) == "Приют Подножия", "loader real: hub name is original")
	_check(not String(hub.get("tagline", "")).is_empty(), "loader real: hub tagline present")
	var locations: Array = content.get("locations", [])
	_check(locations.size() == 10, "loader real: ten hub locations, 6 base + 4 craft points (got %d)" % locations.size())
	var ids: Dictionary = {}
	var residence_count := 0
	var actions: Dictionary = {}
	var solo_clear_required: Dictionary = {}
	for raw_location in locations:
		var location: Dictionary = raw_location
		var location_id := String(location.get("id", ""))
		_check(not location_id.is_empty() and not ids.has(location_id), "loader real: unique id %s" % location_id)
		ids[location_id] = true
		_check(not String(location.get("name", "")).is_empty(), "loader real: name %s" % location_id)
		_check(not String(location.get("description", "")).is_empty(), "loader real: description %s" % location_id)
		_check(not String(location.get("icon", "")).is_empty(), "loader real: icon %s" % location_id)
		_check(ProceduralArt.icon_asset_path(String(location.get("icon", ""))) != "", "loader real: icon %s has generated asset" % location_id)
		var anchor_x := float(location.get("anchor_x", -1.0))
		var anchor_y := float(location.get("anchor_y", -1.0))
		_check(anchor_x >= 0.0 and anchor_x <= 1.0 and anchor_y >= 0.0 and anchor_y <= 1.0, "loader real: anchors 0..1 %s" % location_id)
		_check(typeof(location.get("heroes_reside", null)) == TYPE_BOOL, "loader real: heroes_reside bool %s" % location_id)
		if bool(location.get("heroes_reside", false)):
			residence_count += 1
		_check(location.has("requires_solo_clear") and typeof(location.get("requires_solo_clear", null)) == TYPE_BOOL, "loader real: requires_solo_clear bool %s" % location_id)
		solo_clear_required[location_id] = bool(location.get("requires_solo_clear", false))
		actions[String(location.get("action", ""))] = true
	_check(locations.size() > 0 and String((locations[0] as Dictionary).get("id", "")) == "hub_summon_circle", "loader real: first location is summon circle")
	_check(residence_count == 2, "loader real: two residential locations (got %d)" % residence_count)
	for expected_locked_id in ["hub_summon_circle", "hub_barracks", "hub_mission_board"]:
		_check(bool(solo_clear_required.get(expected_locked_id, false)), "loader real: %s requires solo clear" % expected_locked_id)
	for expected_open_id in ["hub_tavern", "hub_merchant", "hub_tower_gate"]:
		_check(solo_clear_required.has(expected_open_id) and not bool(solo_clear_required[expected_open_id]), "loader real: %s available during solo floors" % expected_open_id)
	for expected_action in ["summon", "tavern", "merchant", "missions", "barracks", "tower"]:
		_check(actions.has(expected_action), "loader real: action %s present" % expected_action)
	# Контент не содержит отсылок к сторонним играм/сеттингам.
	var raw_text := FileAccess.get_file_as_string("res://data/hub_locations.json").to_lower()
	for forbidden in ["guardian tales", "heavenhold", "d&d", "dungeons", "забытые королевства", "forgotten realms", "zelda", "genshin", "honkai"]:
		_check(not raw_text.contains(forbidden), "loader real: no third-party reference '%s'" % forbidden)

# --- 2. Загрузчик: валидация -------------------------------------------------

func _base_hub_root() -> Dictionary:
	return {
		"schema_version": 1,
		"hub": {"id": "hub_a", "name": "Тестовый хаб", "tagline": "Лагерь"},
		"locations": [
			{
				"id": "loc_a", "name": "Точка А", "icon": "hub_tavern", "action": "tavern",
				"description": "Описание", "anchor_x": 0.25, "anchor_y": 0.5, "heroes_reside": true
			},
			{
				"id": "loc_b", "name": "Точка Б", "icon": "hub_gate", "action": "tower",
				"description": "Описание", "anchor_x": 0.75, "anchor_y": 0.5, "heroes_reside": false
			}
		]
	}

func _load_root(root: Dictionary) -> Dictionary:
	var path := TMP_DIR + "/hub_case.json"
	if not _write_text(path, JSON.stringify(root)):
		return {"error": "write failed"}
	var loader = HubLoader.new()
	var content: Dictionary = loader.load_hub(path)
	return {"content": content, "error": loader.last_error}

func _test_loader_validation() -> void:
	var loader = HubLoader.new()
	_check(loader.load_hub(TMP_DIR + "/missing_hub.json").is_empty() and not loader.last_error.is_empty(), "loader: missing file fails")
	_check(_write_text(TMP_DIR + "/broken.json", "{not json"), "loader: write broken json")
	_check(loader.load_hub(TMP_DIR + "/broken.json").is_empty() and not loader.last_error.is_empty(), "loader: malformed json rejected")
	_check(_load_root(_base_hub_root())["content"].size() > 0, "loader: base fixture valid")
	var cases: Array = []
	var root: Dictionary
	root = _base_hub_root(); root["schema_version"] = 2; cases.append([root, "unsupported schema 2"])
	root = _base_hub_root(); root["schema_version"] = 0; cases.append([root, "schema 0"])
	root = _base_hub_root(); root["schema_version"] = "1"; cases.append([root, "string schema"])
	root = _base_hub_root(); root["schema_version"] = 1.5; cases.append([root, "fractional schema"])
	root = _base_hub_root(); root.erase("schema_version"); cases.append([root, "missing schema"])
	root = _base_hub_root(); root["extra"] = true; cases.append([root, "unknown root field"])
	root = _base_hub_root(); root.erase("hub"); cases.append([root, "missing hub"])
	root = _base_hub_root(); root["hub"] = []; cases.append([root, "hub not object"])
	root = _base_hub_root(); var hub_meta: Dictionary = root["hub"]; hub_meta["extra"] = 1; cases.append([root, "hub unknown field"])
	root = _base_hub_root(); hub_meta = root["hub"]; hub_meta.erase("tagline"); cases.append([root, "hub missing tagline"])
	root = _base_hub_root(); hub_meta = root["hub"]; hub_meta["id"] = "Bad Id"; cases.append([root, "hub id not slug"])
	root = _base_hub_root(); hub_meta = root["hub"]; hub_meta["name"] = "   "; cases.append([root, "hub empty name"])
	root = _base_hub_root(); hub_meta = root["hub"]; hub_meta["tagline"] = 5; cases.append([root, "hub tagline not string"])
	root = _base_hub_root(); root["locations"] = []; cases.append([root, "empty locations"])
	root = _base_hub_root(); root["locations"] = {}; cases.append([root, "locations not array"])
	root = _base_hub_root(); var many: Array = []; var base_locs: Array = root["locations"]; var base_loc0: Dictionary = base_locs[0]; for i in range(HubLoader.MAX_LOCATIONS + 1): many.append(base_loc0.duplicate(true)); root["locations"] = many; cases.append([root, "too many locations"])
	root = _base_hub_root(); var locs: Array = root["locations"]; locs[0] = "loc"; cases.append([root, "location not object"])
	root = _base_hub_root(); locs = root["locations"]; var first_loc: Dictionary = locs[0]; first_loc["extra"] = 1; cases.append([root, "location unknown field"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc.erase("icon"); cases.append([root, "location missing icon"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["id"] = "loc a"; cases.append([root, "location id not slug"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["id"] = "LOC_A"; cases.append([root, "location id uppercase"])
	root = _base_hub_root(); locs = root["locations"]; var second_loc: Dictionary = locs[1]; second_loc["id"] = "loc_a"; cases.append([root, "duplicate location id"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["name"] = " "; cases.append([root, "location empty name"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["description"] = 7; cases.append([root, "location description not string"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["icon"] = "icon with space"; cases.append([root, "location icon not slug"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["icon"] = "hub_unknown"; cases.append([root, "location icon not allowed hub icon"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["icon"] = "summon"; cases.append([root, "location icon outside hub set"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["action"] = "dance"; cases.append([root, "unknown action"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["action"] = 3; cases.append([root, "action not string"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["anchor_x"] = -0.1; cases.append([root, "anchor x negative"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["anchor_y"] = 1.1; cases.append([root, "anchor y > 1"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["anchor_x"] = "0.5"; cases.append([root, "anchor x string"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["anchor_y"] = true; cases.append([root, "anchor y bool"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["heroes_reside"] = "yes"; cases.append([root, "heroes_reside not bool"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["heroes_reside"] = false; cases.append([root, "no residence location"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["requires_solo_clear"] = "yes"; cases.append([root, "requires_solo_clear not bool (string)"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["requires_solo_clear"] = 1; cases.append([root, "requires_solo_clear not bool (int)"])
	root = _base_hub_root(); locs = root["locations"]; first_loc = locs[0]; first_loc["requires_solo_clear"] = []; cases.append([root, "requires_solo_clear not bool (array)"])
	for case in cases:
		var candidate: Dictionary = case[0]
		var result := _load_root(candidate)
		var content: Dictionary = result.get("content", {})
		_check(content.is_empty() and not String(result.get("error", "")).is_empty(), "loader rejects %s" % String(case[1]))
	# Допустимые варианты: int-якоря, action "none", текст обрезается по лимиту.
	root = _base_hub_root()
	var valid_locs: Array = root["locations"]
	var valid_first: Dictionary = valid_locs[0]
	var valid_second: Dictionary = valid_locs[1]
	valid_first["anchor_x"] = 0
	valid_first["anchor_y"] = 1
	valid_second["action"] = "none"
	valid_second["description"] = "Д".repeat(HubLoader.MAX_TEXT_LENGTH + 50)
	var valid := _load_root(root)
	var valid_content: Dictionary = valid.get("content", {})
	_check(valid_content.size() > 0, "loader accepts int anchors, 0..1 bounds and action none")
	if valid_content.size() > 0:
		var location_a: Dictionary = (valid_content["locations"] as Array)[0]
		_check(is_equal_approx(float(location_a.get("anchor_x", -1.0)), 0.0), "loader: int anchor normalized to float 0.0")
		_check(is_equal_approx(float(location_a.get("anchor_y", -1.0)), 1.0), "loader: int anchor normalized to float 1.0")
		_check(location_a.has("requires_solo_clear") and typeof(location_a.get("requires_solo_clear", null)) == TYPE_BOOL and not bool(location_a.get("requires_solo_clear", true)), "loader: absent requires_solo_clear normalized to false")
		var location_b: Dictionary = (valid_content["locations"] as Array)[1]
		_check(String(location_b.get("action", "")) == "none", "loader: action none kept")
		_check(String(location_b.get("description", "")).length() == HubLoader.MAX_TEXT_LENGTH, "loader: long description capped")
	# Явные bool-значения requires_solo_clear сохраняются в нормализованных точках.
	root = _base_hub_root()
	var solo_locs: Array = root["locations"]
	(solo_locs[0] as Dictionary)["requires_solo_clear"] = true
	(solo_locs[1] as Dictionary)["requires_solo_clear"] = false
	var solo_result := _load_root(root)
	var solo_content: Dictionary = solo_result.get("content", {})
	_check(solo_content.size() > 0, "loader accepts optional requires_solo_clear booleans")
	if solo_content.size() > 0:
		var solo_location_a: Dictionary = (solo_content["locations"] as Array)[0]
		var solo_location_b: Dictionary = (solo_content["locations"] as Array)[1]
		_check(bool(solo_location_a.get("requires_solo_clear", false)), "loader: requires_solo_clear true kept")
		_check(solo_location_b.has("requires_solo_clear") and not bool(solo_location_b.get("requires_solo_clear", true)), "loader: requires_solo_clear false kept")
	# Максимум локаций допустим.
	root = _base_hub_root()
	var max_locations: Array = []
	var max_source: Array = root["locations"]
	var max_template: Dictionary = max_source[0]
	for i in range(HubLoader.MAX_LOCATIONS):
		var copy: Dictionary = max_template.duplicate(true)
		copy["id"] = "loc_%d" % i
		max_locations.append(copy)
	root["locations"] = max_locations
	var max_result := _load_root(root)
	_check(max_result.get("content", {}).size() > 0, "loader accepts max locations")

# --- 3. Сервис: состояние и посещения ---------------------------------------

func _locations() -> Array:
	return [
		{"id": "loc_a", "name": "А", "action": "tavern", "heroes_reside": true},
		{"id": "loc_b", "name": "Б", "action": "tower", "heroes_reside": false},
		{"id": "loc_c", "name": "В", "action": "none", "heroes_reside": true},
		{"id": "loc_a", "name": "Дубль", "action": "none", "heroes_reside": true}
	]

func _test_service_state() -> void:
	var service = HubService.new()
	_check(service.default_state() == {"visited": {}, "last_location": ""}, "service: default state")
	_check(service.normalize_state(null) == service.default_state(), "service: normalize non-dict -> default")
	_check(service.normalize_state("x") == service.default_state(), "service: normalize string -> default")
	var normalized: Dictionary = service.normalize_state({
		"visited": {" loc_a ": true, "loc_b": false, "loc_c": true, " loc_c ": true, "": true, "loc_x": 1},
		"last_location": "  loc_a  "
	})
	var visited: Dictionary = normalized["visited"]
	_check(visited.has("loc_a") and bool(visited["loc_a"]), "service: visited key trimmed")
	_check(not visited.has("loc_b"), "service: visited value false dropped")
	_check(not visited.has("loc_c"), "service: duplicate visited key dropped deterministically")
	_check(not visited.has(""), "service: empty visited key dropped")
	_check(not visited.has("loc_x"), "service: non-bool visited value dropped")
	_check(String(normalized["last_location"]) == "loc_a", "service: last_location trimmed")
	_check(String(service.normalize_state({"last_location": "x".repeat(HubService.MAX_ID_LENGTH + 1)})["last_location"]) == "", "service: overlong last_location dropped")
	_check(String(service.normalize_state({"last_location": 5})["last_location"]) == "", "service: non-string last_location dropped")
	var many_visited := {}
	for i in range(HubService.MAX_VISITED_KEYS + 5):
		many_visited["k%03d" % i] = true
	var capped: Dictionary = service.normalize_state({"visited": many_visited})
	_check((capped["visited"] as Dictionary).size() == HubService.MAX_VISITED_KEYS, "service: visited keys capped")
	# mark_visited.
	var locations := _locations()
	var initial: Dictionary = service.default_state()
	var first: Dictionary = service.mark_visited(initial, " loc_a ", locations)
	_check(bool(first.get("ok", false)) and bool(first.get("first_visit", false)) and bool(first.get("changed", false)), "service: first visit flags")
	_check(String(first.get("location_id", "")) == "loc_a", "service: visit trims id")
	_check(initial.is_empty() or not (initial.get("visited", {}) as Dictionary).has("loc_a"), "service: input state not mutated")
	_check((first["state"]["visited"] as Dictionary).has("loc_a") and String(first["state"]["last_location"]) == "loc_a", "service: state updated after visit")
	var second: Dictionary = service.mark_visited(first["state"], "loc_a", locations)
	_check(bool(second.get("ok", false)) and not bool(second.get("first_visit", true)) and not bool(second.get("changed", true)), "service: repeated visit not first/changed")
	var switch_result: Dictionary = service.mark_visited(first["state"], "loc_b", locations)
	_check(bool(switch_result.get("ok", false)) and bool(switch_result.get("first_visit", false)) and bool(switch_result.get("changed", false)), "service: switch location changes state")
	_check(String(switch_result["state"]["last_location"]) == "loc_b", "service: switch updates last_location")
	var unknown: Dictionary = service.mark_visited(first["state"], "loc_zzz", locations)
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "location_not_found", "service: unknown location rejected")
	_check(String(unknown["state"]["last_location"]) == "loc_a" and not (unknown["state"]["visited"] as Dictionary).has("loc_zzz"), "service: rejected visit keeps state")
	var blank: Dictionary = service.mark_visited(first["state"], "   ", locations)
	_check(not bool(blank.get("ok", true)) and String(blank.get("reason", "")) == "location_not_found", "service: blank location rejected")
	var full_state := {"visited": {}, "last_location": ""}
	for i in range(HubService.MAX_VISITED_KEYS):
		full_state["visited"]["pad_%02d" % i] = true
	var limited: Dictionary = service.mark_visited(full_state, "loc_a", locations)
	_check(not bool(limited.get("ok", true)) and String(limited.get("reason", "")) == "visited_limit", "service: visited limit rejects new visit")
	var again_limited: Dictionary = service.mark_visited(full_state, "pad_00", locations)
	_check(not bool(again_limited.get("ok", true)) and String(again_limited.get("reason", "")) == "location_not_found", "service: unknown with full state")
	# summary.
	var summary: Dictionary = service.summary(switch_result["state"], locations)
	_check(int(summary.get("total", -1)) == 3, "service: summary unique total (got %d)" % int(summary.get("total", -1)))
	_check(int(summary.get("interactive", -1)) == 2, "service: summary interactive")
	_check(int(summary.get("residence", -1)) == 2, "service: summary residence")
	_check(int(summary.get("visited", -1)) == 2, "service: summary visited")
	_check(int(service.summary(service.default_state(), [])["total"]) == 0, "service: summary empty locations")
	# Повреждённые записи: точка без action не считается интерактивной.
	var damaged_summary: Dictionary = service.summary({"visited": {"loc_x": true, "loc_y": true}, "last_location": ""}, [
		{"id": "loc_x"}, {"id": "loc_y", "action": ""}, {"id": "loc_z", "action": "none"}, {"id": "loc_w", "action": "tavern"}
	])
	_check(int(damaged_summary.get("total", -1)) == 4, "service: damaged summary total")
	_check(int(damaged_summary.get("interactive", -1)) == 1, "service: missing/empty action is not interactive")
	_check(int(damaged_summary.get("visited", -1)) == 2, "service: damaged summary counts visited")
	# stable_hash детерминирован и не зависит от вызова.
	_check(service.stable_hash("h001") == service.stable_hash("h001"), "service: stable_hash deterministic")
	_check(service.stable_hash("h001") != service.stable_hash("h002"), "service: stable_hash distinguishes ids")
	_check(service.stable_hash("") == 2166136261, "service: stable_hash empty string FNV offset")

# --- 4. Сервис: расселение героев -------------------------------------------

func _test_service_residents() -> void:
	var service = HubService.new()
	var locations := _locations()
	_check(service.residence_location_ids(locations) == ["loc_a", "loc_c"], "residents: residence ids ordered/unique")
	_check(service.hero_home_location("", locations) == "", "residents: empty hero id has no home")
	_check(service.hero_home_location("h001", []) == "", "residents: no locations -> no home")
	_check(service.hero_home_location("h001", [{"id": "loc_x", "heroes_reside": false}]) == "", "residents: no residence -> no home")
	var home_a := service.hero_home_location("h001", locations)
	_check(home_a == "loc_a" or home_a == "loc_c", "residents: home is a residence id")
	_check(home_a == service.hero_home_location(" h001 ", locations), "residents: hero id trimmed for home")
	var heroes: Array = []
	for hero_id in ["h001", "h002", "h003", "h004", "h005"]:
		heroes.append({"id": hero_id, "name": "Имя " + hero_id, "class": "Класс", "rarity": "R"})
	heroes.append({"id": " h001 ", "name": "Дубль", "class": "", "rarity": ""})
	heroes.append({"id": "", "name": "Без id"})
	heroes.append("мусор")
	var residents_a: Dictionary = service.residents_by_location(heroes, locations)
	_check(residents_a.has("loc_a") and residents_a.has("loc_c"), "residents: all residence locations present")
	_check(not residents_a.has("loc_b"), "residents: non-residence location absent")
	var total := 0
	var seen_hero_ids: Dictionary = {}
	var all_entries_valid := true
	for location_id in residents_a.keys():
		for raw_entry in (residents_a[location_id] as Array):
			var entry: Dictionary = raw_entry
			total += 1
			var entry_id := String(entry.get("id", ""))
			if entry_id.is_empty() or seen_hero_ids.has(entry_id):
				all_entries_valid = false
			seen_hero_ids[entry_id] = true
			if not entry.has("name") or not entry.has("class") or not entry.has("rarity"):
				all_entries_valid = false
			if entry_id == "h001" and String(entry.get("name", "")) != "Имя h001":
				all_entries_valid = false
	_check(total == 5 and all_entries_valid, "residents: five unique heroes distributed with fields (got %d)" % total)
	_check(not seen_hero_ids.has(""), "residents: empty id skipped")
	var again: Dictionary = service.residents_by_location(heroes, locations)
	_check(JSON.stringify(residents_a) == JSON.stringify(again), "residents: deterministic")
	# Контентные герои из data/heroes.json все получают жильё в реальном хабе.
	var loader = HubLoader.new()
	var content: Dictionary = loader.load_hub()
	var real_locations: Array = content.get("locations", [])
	var data_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/heroes.json"))
	var content_heroes: Array = []
	if typeof(data_parsed) == TYPE_DICTIONARY:
		content_heroes = (data_parsed as Dictionary).get("heroes", [])
	var real_residents: Dictionary = service.residents_by_location(content_heroes, real_locations)
	var real_total := 0
	for location_id in real_residents.keys():
		real_total += (real_residents[location_id] as Array).size()
	_check(real_total == content_heroes.size() and real_total == 5, "residents: all 5 content heroes have a home in the hub (got %d)" % real_total)
	# Входные данные не мутируются.
	_check(heroes.size() == 8 and typeof(heroes[7]) == TYPE_STRING, "residents: input array not mutated")

# --- 5. Форматтер ------------------------------------------------------------

func _test_formatter() -> void:
	var formatter = HubFormatter.new()
	_check(formatter.hub_name({"name": "Приют"}) == "Приют", "formatter: hub name")
	_check(formatter.hub_name({}) == "Хаб гильдии", "formatter: hub name fallback")
	_check(formatter.hub_tagline({"tagline": " Лагерь "}) == "Лагерь", "formatter: hub tagline")
	_check(formatter.location_name({"name": "Круг", "id": "x"}) == "Круг", "formatter: location name")
	_check(formatter.location_name({"id": "loc_x"}) == "loc_x", "formatter: location name falls back to id")
	_check(formatter.location_name({}) == "Точка хаба", "formatter: location name fallback")
	_check(formatter.format_description({"description": "Текст"}) == "Текст", "formatter: description")
	_check(formatter.format_description({}).contains("недоступно"), "formatter: description fallback")
	var non_residence := {"heroes_reside": false, "residents": [{"id": "h1", "name": "Кай"}]}
	_check(formatter.format_residents(non_residence) == "Герои здесь не живут.", "formatter: non-residence residents text")
	_check(formatter.format_residents({"heroes_reside": true, "residents": []}) == "Пока никто не живёт.", "formatter: empty residence text")
	var residents_text := formatter.format_residents({
		"heroes_reside": true,
		"residents": [
			{"id": "h1", "name": "Кай"}, {"id": "h2", "name": "Лира"}, {"id": "h1", "name": "Кай"}, {"id": "h3", "name": " "}
		]
	})
	_check(residents_text == "Живут здесь: Кай, Лира, h3.", "formatter: residents names (got '%s')" % residents_text)
	_check(formatter.format_summary({"total": 6, "visited": 2}) == "Точки хаба: исследовано 2 из 6.", "formatter: summary")
	_check(formatter.format_summary({}) == "Точки хаба: исследовано 0 из 0.", "formatter: summary fallback")
	_check(formatter.format_summary({"total": 3, "visited": 9}) == "Точки хаба: исследовано 3 из 3.", "formatter: summary clamps visited")
	_check(formatter.format_first_visit(" Круг Призыва ") == "Первое посещение: «Круг Призыва».", "formatter: first visit line")
	_check(formatter.format_first_visit("") == "Первое посещение: «Точка хаба».", "formatter: first visit fallback")
	_check(formatter.failure_label("location_not_found") == "точка хаба не найдена", "formatter: failure label known")
	_check(formatter.failure_label("hub_unavailable") == "хаб недоступен", "formatter: hub unavailable label")
	_check(formatter.failure_label("other") == "other", "formatter: failure label passthrough")
	# Подписи закрытых гильдейских точек до прохождения сольных этажей.
	_check(HubFormatter.LOCKED_ACTION_ICON == "lock", "formatter: locked action icon is lock")
	_check(formatter.locked_hint(5) == "Откроется после этажа 5", "formatter: locked hint uses solo limit")
	_check(formatter.locked_hint(0) == "Откроется после этажа 1", "formatter: locked hint clamps limit to 1")
	var locked_buttons: Array[Dictionary] = formatter.locked_actions(5)
	_check(locked_buttons.size() == 1, "formatter: locked actions is a single hint button")
	if locked_buttons.size() == 1:
		_check(String(locked_buttons[0].get("command", "x")) == "", "formatter: locked hint has empty command")
		_check(String(locked_buttons[0].get("label", "")) == "Откроется после этажа 5", "formatter: locked hint label")
		_check(String(locked_buttons[0].get("icon", "")) == HubFormatter.LOCKED_ACTION_ICON, "formatter: locked hint icon")
		_check(bool(locked_buttons[0].get("disabled", false)), "formatter: locked hint is disabled")
	var locked_desc := formatter.format_locked_description({"description": "Текст"}, 5)
	_check(locked_desc == "Текст\nОткроется после этажа 5.", "formatter: locked description appends hint (got '%s')" % locked_desc)
	_check(formatter.format_locked_description({}, 5).contains("недоступно") and formatter.format_locked_description({}, 5).contains("Откроется после этажа 5."), "formatter: locked description fallback keeps hint")
	var expected_commands := {
		"summon": [InputAdapter.CMD_SUMMON, InputAdapter.CMD_SUMMON_MULTI],
		"tavern": [InputAdapter.CMD_GUILD_DAY, InputAdapter.CMD_REST],
		"merchant": [InputAdapter.CMD_BUY_ITEM, InputAdapter.CMD_SELL_ITEM, InputAdapter.CMD_TRANSFER_ITEM],
		"missions": [InputAdapter.CMD_CLAIM_MISSIONS],
		"barracks": [InputAdapter.CMD_PROMOTE_RESERVE, InputAdapter.CMD_DEMOTE_PARTY],
		"tower": [InputAdapter.CMD_START_BATTLE],
		"craft": [InputAdapter.CMD_HUB_CITIZEN_ASSIGN, InputAdapter.CMD_HUB_CITIZEN_UNASSIGN]
	}
	for action in expected_commands.keys():
		var buttons: Array[Dictionary] = formatter.action_buttons(String(action))
		var commands: Array = []
		for button in buttons:
			commands.append(String(button.get("command", "")))
			_check(not String(button.get("label", "")).is_empty(), "formatter: action %s button label non-empty" % String(action))
			_check(not String(button.get("icon", "")).is_empty(), "formatter: action %s button icon non-empty" % String(action))
			_check(ProceduralArt.icon_asset_path(String(button.get("icon", ""))) != "", "formatter: action %s icon exists in assets" % String(action))
		_check(commands == expected_commands[action], "formatter: action %s commands %s (got %s)" % [String(action), str(expected_commands[action]), str(commands)])
	_check(formatter.action_buttons("none").is_empty(), "formatter: action none has no buttons")
	_check(formatter.action_buttons("unknown").is_empty(), "formatter: unknown action has no buttons")
	# Возвращаемая копия: мутация не влияет на таблицу.
	var first_buttons: Array[Dictionary] = formatter.action_buttons("tower")
	first_buttons[0]["label"] = "Изменено"
	_check(String(formatter.action_buttons("tower")[0].get("label", "")) == "Войти в Башню", "formatter: action buttons returned as copy")
	# Все действия из реального контента поддержаны форматтером и все команды —
	# известные команды InputAdapter.
	var adapter = InputAdapter.new()
	var known_commands: Array = adapter.key_bindings.values()
	for command in [InputAdapter.CMD_CLAIM_MISSIONS, InputAdapter.CMD_BUY_ITEM, InputAdapter.CMD_SELL_ITEM, InputAdapter.CMD_TRANSFER_ITEM, InputAdapter.CMD_HUB_CITIZEN_ASSIGN, InputAdapter.CMD_HUB_CITIZEN_UNASSIGN]:
		if not known_commands.has(command):
			known_commands.append(command)
	for action in ["summon", "tavern", "merchant", "missions", "barracks", "tower", "craft"]:
		for button in formatter.action_buttons(action):
			_check(known_commands.has(String(button.get("command", ""))), "formatter: command %s is a known game command" % String(button.get("command", "")))
	# Ключи: H — хаб, Esc — закрыть.
	_check(adapter.key_bindings.get(KEY_H, "") == InputAdapter.CMD_TOGGLE_HUB, "input: H toggles hub")
	_check(adapter.key_bindings.get(KEY_ESCAPE, "") == InputAdapter.CMD_CLOSE_HUB, "input: Esc closes hub")
	_check(InputAdapter.CMD_TOGGLE_HUB == "toggle_hub" and InputAdapter.CMD_CLOSE_HUB == "close_hub", "input: hub command constants")

# --- 6. Персистентность (GameSession + SaveManager) -------------------------

func _test_persistence() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	_check(session.hub_state == {"visited": {}, "last_location": ""}, "persist: default hub state on fresh session")
	_check(session.solo_start and session.heroes.size() == 1 and session.reserve.is_empty(), "persist: fresh session is solo new game with one generated hero")
	var hub_view: Dictionary = session.get_hub_view()
	_check(not hub_view.is_empty() and (hub_view.get("locations", []) as Array).size() == 10, "persist: hub view has 10 locations")
	var summary: Dictionary = hub_view.get("summary", {})
	_check(int(summary.get("total", 0)) == 10 and int(summary.get("visited", -1)) == 0, "persist: initial summary")
	# Одиночный старт: гильдейские точки закрыты (locked + locked_hint),
	# единственный стартовый герой живёт в доступной таверне, а закрытый
	# Шатёр отряда не заселяется.
	var expected_locked := {
		"hub_summon_circle": true, "hub_tavern": false, "hub_merchant": false,
		"hub_barracks": true, "hub_mission_board": true, "hub_tower_gate": false,
		"hub_kitchen": true, "hub_forge": true, "hub_workshop": true, "hub_infirmary": true
	}
	var residents_total := 0
	var tavern_residents := 0
	var barracks_residents := -1
	for raw_location in (hub_view.get("locations", []) as Array):
		var location: Dictionary = raw_location
		var location_id := String(location.get("id", ""))
		_check(location.has("locked") and typeof(location.get("locked", null)) == TYPE_BOOL, "persist: location %s exposes locked bool" % location_id)
		var location_locked := bool(location.get("locked", false))
		_check(location_locked == bool(expected_locked.get(location_id, false)), "persist: location %s locked state during solo start" % location_id)
		if location_locked:
			_check(String(location.get("locked_hint", "")) == "Откроется после этажа 5", "persist: locked location %s hint" % location_id)
			_check((location.get("residents", []) as Array).is_empty(), "persist: locked location %s has no residents" % location_id)
		else:
			_check(String(location.get("locked_hint", "x")) == "", "persist: unlocked location %s has empty hint" % location_id)
		if not bool(location.get("heroes_reside", false)):
			_check((location.get("residents", []) as Array).is_empty(), "persist: non-residence %s has no residents" % location_id)
		var residents_count := (location.get("residents", []) as Array).size()
		residents_total += residents_count
		if location_id == "hub_tavern":
			tavern_residents = residents_count
		elif location_id == "hub_barracks":
			barracks_residents = residents_count
	_check(residents_total == 1 and tavern_residents == 1 and barracks_residents == 0, "persist: single starter lives in tavern while locked barracks is empty (total %d, tavern %d, barracks %d)" % [residents_total, tavern_residents, barracks_residents])
	# Глубокая копия представления.
	hub_view["locations"][0]["name"] = "Изменено"
	_check(String((session.get_hub_view()["locations"] as Array)[0].get("name", "")) == "Круг Призыва", "persist: hub view returned as deep copy")
	# Посещение.
	var visit: Dictionary = session.visit_hub_location(" hub_tavern ")
	_check(bool(visit.get("ok", false)) and bool(visit.get("first_visit", false)) and bool(visit.get("changed", false)), "persist: visit tavern ok")
	_check(String(visit.get("location_id", "")) == "hub_tavern", "persist: visit trims id")
	_check(session.hub_state["visited"].has("hub_tavern") and String(session.hub_state["last_location"]) == "hub_tavern", "persist: state updated")
	var repeat: Dictionary = session.visit_hub_location("hub_tavern")
	_check(bool(repeat.get("ok", false)) and not bool(repeat.get("first_visit", true)) and not bool(repeat.get("changed", true)), "persist: repeat visit flags")
	var unknown: Dictionary = session.visit_hub_location("hub_missing")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "location_not_found", "persist: unknown location rejected")
	_check(session.save_progress(), "persist: save_progress ok")
	var saved: Dictionary = _load_json(TEST_PATH)
	var saved_hub: Dictionary = saved.get("hub", {})
	_check((saved_hub.get("visited", {}) as Dictionary).has("hub_tavern"), "persist: hub.visited saved")
	_check(String(saved_hub.get("last_location", "")) == "hub_tavern", "persist: hub.last_location saved")
	# Загрузка в новую сессию.
	var loaded = GameSession.new(TEST_PATH)
	loaded.load_or_create()
	_check(loaded.hub_state["visited"].has("hub_tavern"), "persist: visited restored")
	_check(String(loaded.hub_state["last_location"]) == "hub_tavern", "persist: last_location restored")
	_check(int(loaded.get_hub_view().get("summary", {}).get("visited", 0)) == 1, "persist: summary restored")
	# Старый сейв (без solo_start и hub): 5 героев, открытая гильдия, жители
	# распределены по обеим жилым точкам, пустое состояние хаба.
	var legacy_payload: Dictionary = _legacy_save_payload()
	legacy_payload.erase("hub")
	_check(_write_text(TEST_PATH, JSON.stringify(legacy_payload)), "persist: write legacy payload")
	var legacy = GameSession.new(TEST_PATH)
	legacy.load_or_create()
	_check(legacy.hub_state == {"visited": {}, "last_location": ""} and legacy.heroes.size() == 4 and legacy.reserve.size() == 1, "persist: legacy save without hub loads with default state (4 party + 1 reserve)")
	_check(not legacy.solo_start and not legacy.is_guild_locked(), "persist: legacy save is not solo and guild is unlocked")
	var legacy_view: Dictionary = legacy.get_hub_view()
	var legacy_total := 0
	var legacy_tavern := 0
	var legacy_barracks := 0
	var legacy_all_open := true
	for raw_location in (legacy_view.get("locations", []) as Array):
		var location: Dictionary = raw_location
		if bool(location.get("locked", true)) or String(location.get("locked_hint", "x")) != "":
			legacy_all_open = false
		var location_id := String(location.get("id", ""))
		var count := (location.get("residents", []) as Array).size()
		legacy_total += count
		if location_id == "hub_tavern":
			legacy_tavern = count
		elif location_id == "hub_barracks":
			legacy_barracks = count
	_check(legacy_all_open, "persist: legacy save has all hub locations unlocked with empty hints")
	_check(legacy_total == 5, "persist: legacy save houses all 5 content heroes (got %d)" % legacy_total)
	_check(legacy_tavern > 0 and legacy_barracks > 0, "persist: legacy residents split over tavern and barracks (%d/%d)" % [legacy_tavern, legacy_barracks])
	# Неизвестные id точек отбрасываются при сохранении при доступном контенте.
	legacy.hub_state = {"visited": {"hub_tavern": true, "hub_unknown": true}, "last_location": "hub_unknown"}
	_check(legacy.save_progress(), "persist: save with unknown hub ids")
	var filtered_saved: Dictionary = _load_json(TEST_PATH)
	var filtered_hub: Dictionary = filtered_saved.get("hub", {})
	_check((filtered_hub.get("visited", {}) as Dictionary).has("hub_tavern") and not (filtered_hub.get("visited", {}) as Dictionary).has("hub_unknown"), "persist: unknown visited filtered on save")
	_check(String(filtered_hub.get("last_location", "")) == "", "persist: unknown last_location filtered on save")
	# Контент недоступен: get_hub_view пуст, visit → hub_unavailable, сохранение не падает.
	var broken = GameSession.new(TEST_PATH)
	var fake = FakeHubLoader.new()
	broken.hub_loader = fake
	broken.load_or_create()
	_check(broken.get_hub_view().is_empty(), "persist: no content -> empty hub view")
	_check(fake.calls == 1, "persist: content load attempted once")
	_check(broken.get_hub_view().is_empty() and fake.calls == 2, "persist: failed hub content load not cached (retried)")
	_check(not broken.get_hub_error().is_empty() and fake.calls == 3, "persist: hub error reported")
	var broken_visit: Dictionary = broken.visit_hub_location("hub_tavern")
	_check(not bool(broken_visit.get("ok", true)) and String(broken_visit.get("reason", "")) == "hub_unavailable", "persist: visit without content -> hub_unavailable")
	broken.hub_state = {"visited": {"hub_tavern": true, "hub_extra": true}, "last_location": "hub_tavern"}
	_check(broken.save_progress(), "persist: save works without hub content")
	var calls_before: int = int(fake.calls)
	_check(broken._get_hub_content().is_empty() and int(fake.calls) == calls_before + 1, "persist: failed load retried on every call")

# --- 7. Валидация сохранения (SaveManager) ----------------------------------

func _valid_base_payload() -> Dictionary:
	var session = GameSession.new(TMP_DIR + "/base_save.json")
	session.load_or_create()
	session.save_progress()
	return _load_json(TMP_DIR + "/base_save.json")



func _hubbed_payload(hub_value: Variant) -> Dictionary:
	var payload := _valid_base_payload()
	payload["hub"] = hub_value
	return payload

func _test_save_validation() -> void:
	var base := _valid_base_payload()
	_check(not base.is_empty(), "save: base payload created")
	var manager = SaveManager.new(TMP_DIR + "/validate_save.json")
	var ok_result: Dictionary = manager._validate_payload(_hubbed_payload({"visited": {" hub_tavern ": true}, "last_location": " hub_tavern "}))
	_check(int(ok_result.get("status", -1)) == SaveManager.LOAD_OK, "save: valid hub accepted")
	if int(ok_result.get("status", -1)) == SaveManager.LOAD_OK:
		var normalized_hub: Dictionary = ok_result["payload"].get("hub", {})
		_check((normalized_hub.get("visited", {}) as Dictionary).has("hub_tavern"), "save: visited key trimmed")
		_check(String(normalized_hub.get("last_location", "")) == "hub_tavern", "save: last_location trimmed")
	var missing: Dictionary = base.duplicate(true)
	missing.erase("hub")
	var missing_result: Dictionary = manager._validate_payload(missing)
	_check(int(missing_result.get("status", -1)) == SaveManager.LOAD_OK, "save: missing hub accepted (legacy)")
	if int(missing_result.get("status", -1)) == SaveManager.LOAD_OK:
		_check(missing_result["payload"].get("hub", {}) == {"visited": {}, "last_location": ""}, "save: missing hub -> default state")
	var too_many := {}
	for i in range(SaveManager.MAX_HUB_KEYS + 1):
		too_many["loc_%03d" % i] = true
	var bad_cases: Array = [
		[{"visited": {}}, [], "hub not object"],
		[{"visited": {}}, {"visited": {}, "extra": 1}, "hub unknown field"],
		[{"visited": {}}, {"visited": []}, "visited not object"],
		[{"visited": {}}, {"visited": too_many}, "visited too many"],
		[{"visited": {}}, {"visited": {"": true}}, "visited empty key"],
		[{"visited": {}}, {"visited": {"loc": false}}, "visited value false"],
		[{"visited": {}}, {"visited": {"loc": 1}}, "visited value non-bool"],
		[{"visited": {}}, {"visited": {"loc": "true"}}, "visited value string"],
		[{"visited": {}}, {"visited": {"a": true, " a ": true}}, "visited duplicate after trim"],
		[{"visited": {}}, {"visited": {"x".repeat(SaveManager.MAX_HUB_ID_LENGTH + 1): true}}, "visited overlong key"],
		[{"visited": {}}, {"last_location": 5}, "last_location non-string"],
		[{"visited": {}}, {"last_location": "x".repeat(SaveManager.MAX_HUB_ID_LENGTH + 1)}, "last_location overlong"]
	]
	for case in bad_cases:
		var payload: Dictionary = base.duplicate(true)
		payload["hub"] = case[1]
		var result: Dictionary = manager._validate_payload(payload)
		_check(int(result.get("status", SaveManager.LOAD_OK)) != SaveManager.LOAD_OK, "save rejects %s" % String(case[2]))
	# Круговой рейс через файл: валидный hub сохраняется и читается.
	var roundtrip_session = GameSession.new(TMP_DIR + "/roundtrip_save.json")
	roundtrip_session.load_or_create()
	roundtrip_session.visit_hub_location("hub_merchant")
	_check(roundtrip_session.save_progress(), "save: roundtrip session saved")
	var reloaded: Dictionary = SaveManager.new(TMP_DIR + "/roundtrip_save.json").load_game()
	_check(typeof(reloaded.get("hub", null)) == TYPE_DICTIONARY and (reloaded["hub"].get("visited", {}) as Dictionary).has("hub_merchant"), "save: hub roundtrip through file")

# --- 8. HubLobby: чистые правила раскладки ----------------------------------

func _test_lobby_layout_rules() -> void:
	var locations: Array = [
		{"id": "a", "anchor_x": 0.0, "anchor_y": 0.0},
		{"id": "b", "anchor_x": 0.5, "anchor_y": 0.5},
		{"id": "c", "anchor_x": 1.0, "anchor_y": 1.0},
		{"id": "b", "anchor_x": 0.2, "anchor_y": 0.2},
		{"anchor_x": 0.1}
	]
	for size in [Vector2(720, 140), Vector2(1100, 300), Vector2(300, 90)]:
		var rect := Rect2(Vector2.ZERO, size)
		var radius := HubLobby.marker_radius(rect)
		var hit := HubLobby.hit_radius(rect)
		_check(radius >= 18.0 and radius <= 30.0, "lobby layout %s: marker radius in range (%.1f)" % [str(size), radius])
		_check(hit >= 28.0 and hit > radius, "lobby layout %s: hit radius covers touch (%.1f)" % [str(size), hit])
		var markers := HubLobby.layout_markers(rect, locations)
		_check(markers.size() == 3, "lobby layout %s: three unique markers" % str(size))
		for id in markers.keys():
			var marker: Dictionary = markers[id]
			var center: Vector2 = marker["center"]
			var label_rect: Rect2 = marker["label_rect"]
			_check(rect.has_point(center), "lobby layout %s: center %s inside rect" % [str(size), String(id)])
			_check(label_rect.position.x >= rect.position.x - 0.01 and label_rect.end.x <= rect.end.x + 0.01, "lobby layout %s: label %s horizontally inside" % [str(size), String(id)])
			_check(label_rect.position.y >= rect.position.y - 0.01 and label_rect.end.y <= rect.end.y + 0.01, "lobby layout %s: label %s vertically inside" % [str(size), String(id)])
			var marker_rect := Rect2(center - Vector2(hit, hit), Vector2(hit * 2.0, hit * 2.0))
			_check(rect.encloses(marker_rect), "lobby layout %s: hit zone %s inside rect" % [str(size), String(id)])
		_check(HubLobby.marker_at(rect, locations, (markers["a"]["center"] as Vector2)) == "a", "lobby layout %s: hit at center a" % str(size))
		_check(HubLobby.marker_at(rect, locations, (markers["c"]["center"] as Vector2) + Vector2(hit - 0.5, 0.0)) == "c", "lobby layout %s: hit inside hit-zone edge" % str(size))
		_check(HubLobby.marker_at(rect, locations, (markers["b"]["center"] as Vector2)) == "b", "lobby layout %s: hit at center b" % str(size))
		_check(HubLobby.marker_at(rect, locations, Vector2(-50, -50)) == "", "lobby layout %s: miss outside" % str(size))
		var label_point: Vector2 = (markers["b"]["label_rect"] as Rect2).get_center()
		# Клик по подписи выбирает точку, если не попал в чужой маркер.
		var label_hit := HubLobby.marker_at(rect, locations, label_point)
		_check(label_hit == "b", "lobby layout %s: label click selects point (got '%s')" % [str(size), label_hit])
	_check(HubLobby.layout_markers(Rect2(), locations).is_empty(), "lobby layout: zero rect -> empty")
	_check(HubLobby.layout_markers(Rect2(0, 0, 1, 1), locations).is_empty(), "lobby layout: 1x1 rect -> empty")
	_check(HubLobby.marker_at(Rect2(0, 0, 400, 200), locations, Vector2(10, 10)) == "", "lobby layout: corner point misses markers and labels")
	_check(HubLobby.marker_at(Rect2(0, 0, 400, 200), [], Vector2(10, 10)) == "", "lobby layout: no locations no hit")
	# Слоты героев вокруг маркера.
	var rect := Rect2(0, 0, 800, 220)
	var markers := HubLobby.layout_markers(rect, locations)
	var slots := HubLobby.layout_hero_slots(rect, markers, "b", 5)
	_check(slots.size() == 5, "lobby layout: five hero slots")
	var feet_set: Dictionary = {}
	for slot in slots:
		var feet: Vector2 = slot["feet"]
		var sprite_size: Vector2 = slot["sprite_size"]
		_check(rect.has_point(feet), "lobby layout: hero feet inside rect")
		_check(feet.y >= rect.position.y + sprite_size.y - 0.01 and feet.y <= rect.end.y - 11.0, "lobby layout: hero stands inside bottom bounds")
		feet_set[str(feet)] = true
	_check(feet_set.size() == 5, "lobby layout: five distinct hero slots")
	_check(HubLobby.layout_hero_slots(rect, markers, "zzz", 3).is_empty(), "lobby layout: unknown marker no slots")
	_check(HubLobby.layout_hero_slots(rect, markers, "b", 0).is_empty(), "lobby layout: zero residents no slots")
	_check(HubLobby.layout_hero_slots(rect, markers, "b", 5) == slots, "lobby layout: hero slots deterministic")

# --- 9. UI: широкая раскладка и полный сценарий ----------------------------

func _spawn_game(viewport_size: Vector2i, use_legacy_save: bool = true) -> Dictionary:
	if use_legacy_save:
		_write_legacy_save()
	else:
		_cleanup()
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	root.add_child(viewport)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = TEST_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	viewport.add_child(game)
	return {"viewport": viewport, "game": game}

func _saved_hub() -> Dictionary:
	var saved: Dictionary = _load_json(TEST_PATH)
	return saved.get("hub", {}) if typeof(saved.get("hub", null)) == TYPE_DICTIONARY else {}

func _key_event(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	return event

func _action_commands(row: Node) -> Array:
	var result: Array = []
	# У кнопок нет прямого свойства команды; сопоставляем по подписи из форматтера.
	var formatter = HubFormatter.new()
	var by_label: Dictionary = {}
	for action in ["summon", "tavern", "merchant", "missions", "barracks", "tower"]:
		for entry in formatter.action_buttons(action):
			by_label[String(entry.get("label", ""))] = String(entry.get("command", ""))
	for child in row.get_children():
		if child is Button:
			var button: Button = child
			result.append(String(by_label.get(button.text, "")))
	return result

func _button_by_text(row: Node, text: String) -> Button:
	for child in row.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
	return null

func _row_buttons(row: Node) -> Array:
	var result: Array = []
	for child in row.get_children():
		if child is Button:
			result.append(child)
	return result

# --- 8c. UI: одиночный старт — закрытые точки хаба ---------------------------

func _test_ui_new_game_locked() -> void:
	_cleanup()
	var spawned := _spawn_game(Vector2i(1280, 720), false)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "solo locked"
	_check(game.session.solo_start and game.heroes.size() == 1, "%s: new game has solo start and one generated hero" % label)
	_check(game.status_label.text.begins_with("Сольный этаж 1/5"), "%s: status shows solo floor 1/5 (got '%s')" % [label, game.status_label.text])
	_check(game.summon_button.disabled and game.summon_button.text.contains("(после этажа 5)"), "%s: summon button locked in solo" % label)
	# Этап 7a: основная кнопка «Хаб» открывает пространственный хаб (мир);
	# старая диорама доступна как legacy-панель (_open_hub / CMD_HUB_PANEL).
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and view.world_screen.is_open(), "%s: hub button opens spatial hub world" % label)
	game._unhandled_input(_key_event(KEY_ESCAPE))
	await process_frame
	await process_frame
	_check(not view.is_world_visible(), "%s: spatial hub closes by Escape" % label)
	game._open_hub()
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_tavern", "%s: hub opens on available tavern, not locked circle" % label)
	_check(not view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: default tavern has no lock hint" % label)
	_check(not game.session.hub_state["visited"].has("hub_summon_circle"), "%s: locked circle not marked visited on open" % label)
	_check(game.session.hub_state["visited"].has("hub_tavern"), "%s: available tavern marked visited on open" % label)
	# Закрытый Круг Призыва можно выбрать для просмотра подсказки (без визита).
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_summon_circle").get_center())
	await process_frame
	_check(game.hub_selected_location == "hub_summon_circle", "%s: locked summon circle selectable for preview" % label)
	_check(view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: locked summon circle description hint (got '%s')" % [label, view.hub_location_desc_label.text])
	var summon_row_buttons := _row_buttons(game.hub_actions_row)
	_check(summon_row_buttons.size() == 1 and (summon_row_buttons[0] as Button).disabled and (summon_row_buttons[0] as Button).text == "Откроется после этажа 5", "%s: locked summon circle shows single disabled hint button" % label)
	_check(_action_commands(game.hub_actions_row) == [""], "%s: locked summon circle has no command buttons" % label)
	_check(not game.session.hub_state["visited"].has("hub_summon_circle") and game.session.hub_state["last_location"] != "hub_summon_circle", "%s: locked circle preview does not mark visited or last_location" % label)
	# locations() в HubLobby нормализует locked и locked_hint.
	var lobby_locked := {}
	var lobby_hints_ok := true
	for location in game.hub_lobby.locations():
		if not location.has("locked") or not location.has("locked_hint") or typeof(location.get("locked", null)) != TYPE_BOOL:
			lobby_hints_ok = false
			continue
		var location_id := String(location.get("id", ""))
		lobby_locked[location_id] = bool(location.get("locked", false))
		if bool(location.get("locked", false)):
			if String(location.get("locked_hint", "")) != "Откроется после этажа 5":
				lobby_hints_ok = false
		elif String(location.get("locked_hint", "x")) != "":
			lobby_hints_ok = false
	_check(lobby_hints_ok, "%s: HubLobby exposes locked/locked_hint keys" % label)
	_check(bool(lobby_locked.get("hub_summon_circle", false)) and bool(lobby_locked.get("hub_barracks", false)) and bool(lobby_locked.get("hub_mission_board", false)), "%s: guild locations locked in lobby" % label)
	_check(lobby_locked.has("hub_tavern") and not bool(lobby_locked["hub_tavern"]) and lobby_locked.has("hub_merchant") and not bool(lobby_locked["hub_merchant"]) and lobby_locked.has("hub_tower_gate") and not bool(lobby_locked["hub_tower_gate"]), "%s: tavern, merchant and tower gate unlocked in lobby" % label)
	# Таверна доступна: один стартовый герой живёт там, действия дня гильдии/отдыха.
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tavern").get_center())
	await process_frame
	_check(game.hub_selected_location == "hub_tavern", "%s: tavern selectable" % label)
	_check(not view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: tavern description has no lock hint" % label)
	var starter_name := String((game.heroes[0] as Dictionary).get("name", ""))
	_check(view.hub_residents_label.text.begins_with("Живут здесь: ") and view.hub_residents_label.text.contains(starter_name), "%s: starter lives in tavern (got '%s')" % [label, view.hub_residents_label.text])
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_GUILD_DAY, InputAdapter.CMD_REST], "%s: tavern actions available" % label)
	_check(_button_by_text(game.hub_actions_row, "Прожить день в гильдии") != null and not _button_by_text(game.hub_actions_row, "Прожить день в гильдии").disabled, "%s: guild day enabled during solo" % label)
	_check(_button_by_text(game.hub_actions_row, "Дать отдых герою") != null and not _button_by_text(game.hub_actions_row, "Дать отдых герою").disabled, "%s: rest enabled during solo" % label)
	# Торговец доступен: покупка/продажа для единственного героя отряда.
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_merchant").get_center())
	await process_frame
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_BUY_ITEM, InputAdapter.CMD_SELL_ITEM, InputAdapter.CMD_TRANSFER_ITEM], "%s: merchant actions" % label)
	_check(_button_by_text(game.hub_actions_row, "Купить настой") != null and not _button_by_text(game.hub_actions_row, "Купить настой").disabled, "%s: merchant buy enabled during solo" % label)
	_check(_button_by_text(game.hub_actions_row, "Продать настой") != null and not _button_by_text(game.hub_actions_row, "Продать настой").disabled, "%s: merchant sell enabled during solo" % label)
	_check(_button_by_text(game.hub_actions_row, "Передать настой") != null and _button_by_text(game.hub_actions_row, "Передать настой").disabled, "%s: transfer disabled with single hero" % label)
	# Закрытый Шатёр отряда: подсказка, жителей нет, действий-команд нет.
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_barracks").get_center())
	await process_frame
	_check(game.hub_selected_location == "hub_barracks", "%s: locked barracks selectable" % label)
	_check(view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: locked barracks description hint" % label)
	_check((view.hub_residents_label.text == "Пока никто не живёт." or view.hub_residents_label.text == "Герои здесь не живут."), "%s: locked barracks has no residents (got '%s')" % [label, view.hub_residents_label.text])
	var barracks_row_buttons := _row_buttons(game.hub_actions_row)
	_check(barracks_row_buttons.size() == 1 and (barracks_row_buttons[0] as Button).disabled and (barracks_row_buttons[0] as Button).text == "Откроется после этажа 5", "%s: locked barracks shows single hint button" % label)
	# Закрытая Доска заказов и открытые Врата Башни.
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_mission_board").get_center())
	await process_frame
	_check(view.hub_location_desc_label.text.contains("Откроется после этажа 5") and _row_buttons(game.hub_actions_row).size() == 1, "%s: locked mission board hint" % label)
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tower_gate").get_center())
	await process_frame
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_START_BATTLE], "%s: tower gate action available during solo" % label)
	_check(_button_by_text(game.hub_actions_row, "Войти в Башню") != null and not _button_by_text(game.hub_actions_row, "Войти в Башню").disabled, "%s: tower gate battle enabled during solo" % label)
	# После открытия гильдии (этаж 6) точки разблокируются, подписи возвращаются.
	game.floor_number = 6
	game._refresh_ui()
	await process_frame
	_check(not game.session.is_guild_locked(), "%s: floor 6 unlocks guild" % label)
	_check(not game.summon_button.disabled and not game.summon_button.text.contains("(после этажа 5)") and game.summon_button.tooltip_text == "", "%s: summon captions restored after unlock (got '%s')" % [label, game.summon_button.text])
	_check(game.status_label.text.begins_with("Этаж 6") and not game.status_label.text.contains("Сольный этаж"), "%s: status reverts to normal after unlock (got '%s')" % [label, game.status_label.text])
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_summon_circle").get_center())
	await process_frame
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_SUMMON, InputAdapter.CMD_SUMMON_MULTI], "%s: summon circle actions restored after unlock" % label)
	_check(not view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "%s: unlocked summon circle has no lock hint" % label)
	var restored_buttons := _row_buttons(game.hub_actions_row)
	_check(restored_buttons.size() == 2 and not (restored_buttons[0] as Button).disabled and not (restored_buttons[1] as Button).disabled, "%s: unlocked summon buttons enabled" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

# --- 8b. Границы слоёв (статические проверки новых файлов) -------------------

func _test_layer_boundaries() -> void:
	var service_source := FileAccess.get_file_as_string("res://scripts/domain/hub/hub_service.gd")
	_check(not service_source.is_empty(), "boundary: hub_service.gd readable")
	for forbidden in [
		"FileAccess", "DirAccess", "preload(", "Node", "Control", "InputAdapter", "HubFormatter",
		"GameSession", "SaveManager", "save_manager", "RandomNumberGenerator", "Time.", "randi", "randf",
		"scripts/application/", "scripts/presentation/", "scripts/core/", "res://tools/", "res://tests/"
	]:
		_check(not service_source.contains(forbidden), "boundary: hub_service.gd is pure domain (%s)" % forbidden)
	_check(service_source.contains("func mark_visited") and service_source.contains("func residents_by_location"), "boundary: hub_service.gd exposes hub API")
	var loader_source := FileAccess.get_file_as_string("res://scripts/infrastructure/hub_loader.gd")
	_check(not loader_source.is_empty(), "boundary: hub_loader.gd readable")
	for forbidden in ["GameSession", "SaveManager", "save_manager", "Node", "Control", "Button", "GameView", "HubLobby", "RandomNumberGenerator", "Time.", "randi", "randf"]:
		_check(not loader_source.contains(forbidden), "boundary: hub_loader.gd has no game/UI logic (%s)" % forbidden)
	_check(loader_source.contains("FileAccess") and loader_source.contains("ALLOWED_ICONS") and loader_source.contains("last_error"), "boundary: hub_loader.gd validates content and reports errors")
	var formatter_source := FileAccess.get_file_as_string("res://scripts/presentation/hub_formatter.gd")
	_check(not formatter_source.is_empty(), "boundary: hub_formatter.gd readable")
	for forbidden in ["FileAccess", "DirAccess", "GameSession", "SaveManager", "save_manager", "battle_manager", "BattleManager", "Node", "Control", "RandomNumberGenerator", "Time."]:
		_check(not formatter_source.contains(forbidden), "boundary: hub_formatter.gd is pure presentation (%s)" % forbidden)
	_check(formatter_source.contains("InputAdapter") and formatter_source.contains("action_buttons"), "boundary: hub_formatter.gd maps actions to InputAdapter commands")
	var lobby_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/hub_lobby.gd")
	_check(not lobby_source.is_empty(), "boundary: hub_lobby.gd readable")
	for forbidden in [
		"FileAccess", "DirAccess", "Image.load_from_file", "ImageTexture.create_from_image",
		"GameSession", "SaveManager", "save_manager", "battle_manager", "BattleManager", "HubFormatter",
		"scripts/application/", "scripts/infrastructure/", "scripts/combat/", "scripts/core/",
		"res://tools/", "res://tests/", "RandomNumberGenerator", "Time.", "randi", "randf"
	]:
		_check(not lobby_source.contains(forbidden), "boundary: hub_lobby.gd is pure presentation (%s)" % forbidden)
	_check(lobby_source.contains("AssetLibrary") and lobby_source.contains("layout_markers") and lobby_source.contains("marker_at"), "boundary: hub_lobby.gd uses AssetLibrary and exposes layout API")
	var game_source := FileAccess.get_file_as_string("res://scripts/core/game.gd")
	for forbidden in ["Button.new()", "Label.new()", "RichTextLabel.new()", "PanelContainer.new()", "HBoxContainer.new()", "VBoxContainer.new()", "Control.new()", "StyleBoxFlat.new()"]:
		_check(not game_source.contains(forbidden), "boundary: game.gd does not build hub UI nodes (%s)" % forbidden)
	_check(game_source.contains("HubFormatter") and game_source.contains("_refresh_hub") and game_source.contains("_hub_action_disabled"), "boundary: game.gd uses hub formatter and helpers")
	var view_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/game_view.gd")
	for forbidden in ["GameSession", "save_manager", "SaveManager", "battle_manager", "BattleManager", "FileAccess", "DirAccess", "scripts/application/", "scripts/infrastructure/"]:
		_check(not view_source.contains(forbidden), "boundary: game_view.gd does not touch hub game logic (%s)" % forbidden)
	_check(view_source.contains("HubLobby") and view_source.contains("set_hub_data") and view_source.contains("set_hub_selection"), "boundary: game_view.gd wires HubLobby overlay")

func _test_ui_wide() -> void:
	_cleanup()
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "wide"
	# Кнопка «Хаб» в шапке.
	_check(game.hub_toggle_button != null and game.hub_toggle_button.text == "Хаб", "ui %s: hub toggle button in header" % label)
	_check(game.hub_toggle_button.icon != null and is_same(game.hub_toggle_button.icon, view.assets.icon_texture("hub")), "ui %s: hub toggle uses hub icon" % label)
	_check(game.hub_toggle_button.custom_minimum_size.y >= 48.0, "ui %s: hub toggle touch height" % label)
	_check(game.hub_toggle_button.focus_mode == Control.FOCUS_NONE, "ui %s: hub toggle no focus" % label)
	_check(not game.hub_toggle_button.disabled, "ui %s: hub toggle enabled outside battle" % label)
	_check(view.hub_overlay != null and not view.hub_overlay.visible and not view.is_hub_visible(), "ui %s: hub overlay hidden by default" % label)
	# Этап 7a: кнопка «Хаб» открывает пространственный хаб (мир, площадь Приюта);
	# legacy-диорама открывается командой CMD_HUB_PANEL (клавиша P / fallback).
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_world_visible() and view.world_screen.is_open() and view.world_screen.current_world_id() == "camp_foothold", "ui %s: hub button opens spatial hub (camp world)" % label)
	_check(view.world_screen.room_label.text == "Площадь Приюта", "ui %s: spatial hub starts at square (%s)" % [label, view.world_screen.room_label.text])
	game._unhandled_input(_key_event(KEY_ESCAPE))
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and not view.is_hub_visible(), "ui %s: spatial hub closes by Escape" % label)
	# Legacy-панель хаба (диорама HubLobby).
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and view.hub_overlay.visible, "ui %s: legacy hub panel opens via CMD_HUB_PANEL" % label)
	_check(view.hub_title_label.text == "Приют Подножия", "ui %s: hub title (got '%s')" % [label, view.hub_title_label.text])
	_check(view.hub_tagline_label.text.contains("подножия"), "ui %s: hub tagline shown" % label)
	_check(view.hub_summary_label.text == "Точки хаба: исследовано 1 из 10.", "ui %s: summary after auto-visit (got '%s')" % [label, view.hub_summary_label.text])
	_check(game.hub_lobby != null and game.hub_lobby.has_locations() and game.hub_lobby.locations().size() == 10, "ui %s: ten hub locations rendered" % label)
	_check(game.hub_selected_location == "hub_summon_circle" and game.hub_lobby.selected_location_id() == "hub_summon_circle", "ui %s: first location selected on open" % label)
	_check(view.hub_location_name_label.text == "Круг Призыва", "ui %s: selected location name (got '%s')" % [label, view.hub_location_name_label.text])
	_check(view.hub_location_desc_label.text.contains("Зов Башни"), "ui %s: selected location description" % label)
	_check(view.hub_residents_label.text == "Герои здесь не живут.", "ui %s: non-residence residents text" % label)
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_SUMMON, InputAdapter.CMD_SUMMON_MULTI], "ui %s: summon point actions (got %s)" % [label, str(_action_commands(game.hub_actions_row))])
	_check(_button_by_text(game.hub_actions_row, "Призвать героя") != null and not _button_by_text(game.hub_actions_row, "Призвать героя").disabled, "ui %s: summon action enabled outside battle" % label)
	_check(_button_by_text(game.hub_actions_row, "Призыв ×10") != null and not _button_by_text(game.hub_actions_row, "Призыв ×10").disabled, "ui %s: multi summon action enabled outside battle" % label)
	var hub_log_text: String = view.hub_log.get_parsed_text()
	_check(hub_log_text.contains("Первое посещение: «Круг Призыва»."), "ui %s: first visit logged in hub log" % label)
	_check(game.log_box.get_parsed_text().contains("Первое посещение: «Круг Призыва»."), "ui %s: first visit logged in main log" % label)
	_check(String(_saved_hub().get("last_location", "")) == "hub_summon_circle", "ui %s: auto-visit persisted" % label)
	_check((_saved_hub().get("visited", {}) as Dictionary).has("hub_summon_circle"), "ui %s: auto-visit marked visited in save" % label)
	# Размеры сцены и маркеров в широком режиме.
	_check(game.hub_lobby.size.y >= 170.0, "ui %s: hub scene height wide (%.1f)" % [label, game.hub_lobby.size.y])
	for location in game.hub_lobby.locations():
		var marker_rect: Rect2 = game.hub_lobby.marker_rect(String(location.get("id", "")))
		_check(marker_rect.size.x >= 56.0 and marker_rect.size.y >= 56.0, "ui %s: marker %s touch size >= 56 (got %s)" % [label, String(location.get("id", "")), str(marker_rect.size)])
		_check(Rect2(Vector2.ZERO, game.hub_lobby.size).encloses(marker_rect), "ui %s: marker %s inside lobby" % [label, String(location.get("id", ""))])
	# Клик по маркеру таверны через select_at (эквивалент тапа по сцене).
	var tavern_center: Vector2 = game.hub_lobby.marker_rect("hub_tavern").get_center()
	var picked: String = game.hub_lobby.select_at(tavern_center)
	await process_frame
	_check(picked == "hub_tavern", "ui %s: clicking tavern marker selects it" % label)
	_check(game.hub_selected_location == "hub_tavern" and view.hub_lobby.selected_location_id() == "hub_tavern", "ui %s: tavern selected (got '%s')" % [label, game.hub_selected_location])
	_check(view.hub_location_name_label.text == "Таверна «Тёплый Уголёк»", "ui %s: tavern name shown (got '%s')" % [label, view.hub_location_name_label.text])
	_check(view.hub_residents_label.text.begins_with("Живут здесь: "), "ui %s: tavern residents listed (got '%s')" % [label, view.hub_residents_label.text])
	_check(view.hub_log.get_parsed_text().contains("Первое посещение: «Таверна «Тёплый Уголёк»»."), "ui %s: tavern first visit logged" % label)
	_check(view.hub_summary_label.text == "Точки хаба: исследовано 2 из 10.", "ui %s: summary 2 of 10 (got '%s')" % [label, view.hub_summary_label.text])
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_GUILD_DAY, InputAdapter.CMD_REST], "ui %s: tavern actions" % label)
	_check(_button_by_text(game.hub_actions_row, "Прожить день в гильдии") != null and not _button_by_text(game.hub_actions_row, "Прожить день в гильдии").disabled, "ui %s: tavern guild day enabled" % label)
	_check(_button_by_text(game.hub_actions_row, "Дать отдых герою") != null and not _button_by_text(game.hub_actions_row, "Дать отдых герою").disabled, "ui %s: tavern rest enabled for party hero" % label)
	_check(String(_saved_hub().get("last_location", "")) == "hub_tavern" and (_saved_hub().get("visited", {}) as Dictionary).has("hub_tavern"), "ui %s: tavern visit persisted" % label)
	# Действие таверны: «Прожить день в гильдии» — хаб остаётся открытым,
	# результат в журнале хаба.
	var tavern_buttons: Array = []
	for child in game.hub_actions_row.get_children():
		if child is Button:
			tavern_buttons.append(child)
	_check(tavern_buttons.size() == 2, "ui %s: two tavern action buttons" % label)
	if tavern_buttons.size() == 2:
		var guild_day_button: Button = tavern_buttons[0]
		_check(guild_day_button.custom_minimum_size.y >= 48.0 and guild_day_button.focus_mode == Control.FOCUS_NONE, "ui %s: action button touch/focus" % label)
		_check(guild_day_button.icon != null, "ui %s: action button has icon" % label)
		view.clear_hub_log()
		guild_day_button.pressed.emit()
		await process_frame
		_check(game.session.guild_time == 1, "ui %s: guild day action executed from hub (got %d)" % [label, game.session.guild_time])
		_check(view.is_hub_visible(), "ui %s: hub stays open after tavern action" % label)
		_check(view.hub_log.get_parsed_text().contains("День гильдии 1"), "ui %s: guild day feedback in hub log" % label)
		_check(view.hub_log.get_parsed_text().contains("Прогресс сохранён."), "ui %s: hub action autosaves" % label)
	# Проверка остальных точек: выбор через _gui_input (как реальный клик).
	var merchant_center: Vector2 = game.hub_lobby.marker_rect("hub_merchant").get_center()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = merchant_center
	game.hub_lobby._gui_input(click)
	await process_frame
	_check(game.hub_selected_location == "hub_merchant", "ui %s: _gui_input click selects merchant (got '%s')" % [label, game.hub_selected_location])
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_BUY_ITEM, InputAdapter.CMD_SELL_ITEM, InputAdapter.CMD_TRANSFER_ITEM], "ui %s: merchant actions" % label)
	for merchant_label in ["Купить настой", "Продать настой", "Передать настой"]:
		var merchant_button := _button_by_text(game.hub_actions_row, merchant_label)
		_check(merchant_button != null and not merchant_button.disabled, "ui %s: merchant '%s' enabled for party hero" % [label, merchant_label])
	# Клик мимо точек ничего не меняет.
	var missed: String = game.hub_lobby.select_at(Vector2(1, 1))
	_check(missed == "" and game.hub_selected_location == "hub_merchant", "ui %s: click outside markers ignored" % label)
	# Шатёр отряда: жители и действия состава.
	var barracks_center: Vector2 = game.hub_lobby.marker_rect("hub_barracks").get_center()
	game.hub_lobby.select_at(barracks_center)
	await process_frame
	_check(game.hub_selected_location == "hub_barracks", "ui %s: barracks selected" % label)
	_check(_action_commands(game.hub_actions_row) == [InputAdapter.CMD_PROMOTE_RESERVE, InputAdapter.CMD_DEMOTE_PARTY], "ui %s: barracks actions" % label)
	_check(view.hub_location_name_label.text == "Шатёр отряда", "ui %s: barracks name" % label)
	_check(view.hub_residents_label.text.begins_with("Живут здесь: "), "ui %s: barracks residents listed" % label)
	# Кнопки состава синхронизированы с основными контролами: выбран герой
	# отряда → «Взять в отряд» недоступна, «В резерв» доступна.
	_check(_button_by_text(game.hub_actions_row, "Взять в отряд") != null and _button_by_text(game.hub_actions_row, "Взять в отряд").disabled, "ui %s: promote disabled for party hero" % label)
	_check(_button_by_text(game.hub_actions_row, "В резерв") != null and not _button_by_text(game.hub_actions_row, "В резерв").disabled, "ui %s: demote enabled for party hero" % label)
	# Выбран герой резерва: действия, требующие героя отряда, недоступны.
	# Этап N2: h005 из старого 5-геройного сейва уже в резерве; освобождаем слот, сняв h004.
	_check(game.session.reserve.size() == 1 and String((game.session.reserve[0] as Dictionary).get("id", "")) == "h005", "ui %s: legacy h005 in reserve after limit-4 migration" % label)
	_check(bool(game.session.demote_party_hero("h004").get("ok", false)), "ui %s: h004 moved to reserve" % label)
	game._select_hero("h005")
	game._refresh_ui()
	await process_frame
	_check(_button_by_text(game.hub_actions_row, "Взять в отряд") != null and not _button_by_text(game.hub_actions_row, "Взять в отряд").disabled, "ui %s: promote enabled for reserve hero" % label)
	_check(_button_by_text(game.hub_actions_row, "В резерв") != null and _button_by_text(game.hub_actions_row, "В резерв").disabled, "ui %s: demote disabled for reserve hero" % label)
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tavern").get_center())
	await process_frame
	_check(_button_by_text(game.hub_actions_row, "Прожить день в гильдии") != null and not _button_by_text(game.hub_actions_row, "Прожить день в гильдии").disabled, "ui %s: guild day enabled with reserve hero selected" % label)
	_check(_button_by_text(game.hub_actions_row, "Дать отдых герою") != null and _button_by_text(game.hub_actions_row, "Дать отдых герою").disabled, "ui %s: rest disabled for reserve hero" % label)
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_merchant").get_center())
	await process_frame
	_check(_button_by_text(game.hub_actions_row, "Купить настой") != null and _button_by_text(game.hub_actions_row, "Купить настой").disabled, "ui %s: buy disabled for reserve hero" % label)
	_check(_button_by_text(game.hub_actions_row, "Продать настой") != null and _button_by_text(game.hub_actions_row, "Продать настой").disabled, "ui %s: sell disabled for reserve hero" % label)
	_check(_button_by_text(game.hub_actions_row, "Передать настой") != null and _button_by_text(game.hub_actions_row, "Передать настой").disabled, "ui %s: transfer disabled for reserve hero" % label)
	# Возврат героя в отряд и выбор героя отряда.
	_check(bool(game.session.promote_reserve_hero("h005").get("ok", false)), "ui %s: h005 promoted from reserve into free slot" % label)
	game._select_hero("h001")
	game._refresh_ui()
	await process_frame
	# Доска заказов: награды недоступны без готовых заданий, после прогресса —
	# доступны и выдаются из хаба. Действия с составом выше могли завершить
	# новые задания (например, «Собранный отряд»), поэтому начинаем с чистого
	# состояния прогресса заданий.
	game.session.missions_state = {"progress": {}, "claimed": {}}
	game._refresh_ui()
	await process_frame
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_mission_board").get_center())
	await process_frame
	_check(game.hub_selected_location == "hub_mission_board" and _action_commands(game.hub_actions_row) == [InputAdapter.CMD_CLAIM_MISSIONS], "ui %s: mission board actions" % label)
	var claim_button := _button_by_text(game.hub_actions_row, "Забрать награды")
	_check(claim_button != null and claim_button.disabled, "ui %s: claim disabled without completed missions" % label)
	game.session.missions_state = {"progress": {"mission_first_victory": 1}, "claimed": {}}
	game._refresh_ui()
	await process_frame
	claim_button = _button_by_text(game.hub_actions_row, "Забрать награды")
	_check(claim_button != null and not claim_button.disabled, "ui %s: claim enabled with completed mission" % label)
	if claim_button != null and not claim_button.disabled:
		var gold_before_claim: int = int(game.gold)
		view.clear_hub_log()
		claim_button.pressed.emit()
		await process_frame
		_check(int(game.gold) == gold_before_claim + 40, "ui %s: mission reward claimed from hub (gold %d -> %d)" % [label, gold_before_claim, int(game.gold)])
		_check(view.hub_log.get_parsed_text().contains("Получены награды за задания"), "ui %s: claim feedback in hub log" % label)
		_check(bool((game.session.missions_state.get("claimed", {}) as Dictionary).get("mission_first_victory", false)), "ui %s: mission marked claimed" % label)
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tower_gate").get_center())
	await process_frame
	_check(game.hub_selected_location == "hub_tower_gate" and _action_commands(game.hub_actions_row) == [InputAdapter.CMD_START_BATTLE], "ui %s: tower gate actions" % label)
	_check(view.hub_summary_label.text == "Точки хаба: исследовано 6 из 10.", "ui %s: six base points visited out of ten (got '%s')" % [label, view.hub_summary_label.text])
	# Журнал хаба — кольцевой буфер последних HUB_LOG_MAX_LINES строк.
	for i in range(30):
		view.append_log("тест-строка %d" % i)
	var capped_log: String = view.hub_log.get_parsed_text()
	_check(not capped_log.contains("тест-строка 0") and capped_log.contains("тест-строка 29"), "ui %s: hub log keeps only recent lines" % label)
	_check(capped_log.split("\n").size() <= 26, "ui %s: hub log line count bounded (got %d)" % [label, capped_log.split("\n").size()])
	# Вне открытого хаба строки в журнал хаба не попадают.
	view.clear_hub_log()
	view.set_hub_visible(false)
	view.append_log("вне хаба")
	_check(view.hub_log.get_parsed_text().strip_edges().is_empty(), "ui %s: hidden hub does not collect log lines" % label)
	view.set_hub_visible(true)
	# Закрытие кнопкой и повторное открытие: выбирается последняя точка,
	# журнал хаба начинается заново.
	view.hub_close_button.pressed.emit()
	await process_frame
	_check(not view.is_hub_visible(), "ui %s: close button hides hub" % label)
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_tower_gate", "ui %s: reopen selects last location (got '%s')" % [label, game.hub_selected_location])
	_check(view.hub_log.get_parsed_text().strip_edges().is_empty(), "ui %s: hub log cleared on reopen (got '%s')" % [label, view.hub_log.get_parsed_text()])
	# Выбор уже посещённой точки не пишет строку первого посещения.
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tavern").get_center())
	await process_frame
	_check(view.hub_log.get_parsed_text().strip_edges().is_empty(), "ui %s: repeat visit adds no log line" % label)
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_tower_gate").get_center())
	await process_frame
	# Закрытие командой (Esc) и открытие командой (H) через InputAdapter.
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	_check(not view.is_hub_visible(), "ui %s: close command hides hub" % label)
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	_check(view.is_hub_visible(), "ui %s: CMD_HUB_PANEL opens legacy panel" % label)
	# Действие «Войти в Башню» закрывает хаб и запускает бой.
	var tower_buttons: Array = []
	for child in game.hub_actions_row.get_children():
		if child is Button:
			tower_buttons.append(child)
	_check(tower_buttons.size() == 1, "ui %s: one tower action button" % label)
	if tower_buttons.size() == 1:
		(tower_buttons[0] as Button).pressed.emit()
		await process_frame
		await process_frame
		_check(not view.is_hub_visible(), "ui %s: entering tower closes hub" % label)
		_check(game.battle_running, "ui %s: entering tower starts battle" % label)
		_check(view.hub_log.get_parsed_text().strip_edges().is_empty(), "ui %s: battle start clears hub log" % label)
		_check(view.hub_toggle_button.disabled, "ui %s: hub toggle disabled during battle" % label)
		game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
		game.input_adapter.send_command(InputAdapter.CMD_TOGGLE_HUB)
		await process_frame
		_check(not view.is_hub_visible() and not view.is_world_visible(), "ui %s: hub cannot open during battle" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

# --- 10. UI: компактная раскладка -------------------------------------------

func _test_ui_compact() -> void:
	_cleanup()
	var spawned := _spawn_game(Vector2i(800, 450))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var label := "compact"
	_check(game.layout_mode() == "compact", "ui %s: compact mode" % label)
	_check(game.hub_toggle_button != null and game.hub_toggle_button.visible, "ui %s: hub toggle visible in compact header" % label)
	_check(game.hub_toggle_button.custom_minimum_size.y >= 48.0, "ui %s: hub toggle keeps 48dp touch height in compact (got %.1f)" % [label, game.hub_toggle_button.custom_minimum_size.y])
	_check(game.hub_toggle_button.size.y >= 48.0, "ui %s: hub toggle actual height >= 48 in compact (got %.1f)" % [label, game.hub_toggle_button.size.y])
	_check(view.hub_overlay.visible == false, "ui %s: hub hidden by default" % label)
	# Окно 800×450 с шапкой и вкладками: кнопка хаба не ломает основную раскладку.
	_check(view.banner.size.y >= 52.0 and view.compact_tab_bar.visible, "ui %s: main layout preserved with hub button" % label)
	_check(view.center_panel.visible and view.center_panel.global_position.y + view.center_panel.size.y <= 450 - 10 + 1, "ui %s: battle panel still fits bottom margin" % label)
	game.input_adapter.send_command(InputAdapter.CMD_HUB_PANEL)
	await process_frame
	await process_frame
	_check(view.is_hub_visible(), "ui %s: hub opens in compact mode" % label)
	_check(view.hub_overlay.global_position.x >= 14 - 1 and view.hub_overlay.global_position.x + view.hub_overlay.size.x <= 800 - 14 + 1, "ui %s: hub overlay inside horizontal margins (x %.1f w %.1f)" % [label, view.hub_overlay.global_position.x, view.hub_overlay.size.x])
	_check(view.hub_overlay.global_position.y >= 10 - 1 and view.hub_overlay.global_position.y + view.hub_overlay.size.y <= 450 - 10 + 1, "ui %s: hub overlay inside vertical margins (y %.1f h %.1f)" % [label, view.hub_overlay.global_position.y, view.hub_overlay.size.y])
	_check(view.hub_close_button.custom_minimum_size.y >= 48.0 and view.hub_close_button.focus_mode == Control.FOCUS_NONE, "ui %s: hub close button touch height" % label)
	_check(view.hub_lobby.size.y >= 96.0, "ui %s: hub lobby usable height in compact (%.1f)" % [label, view.hub_lobby.size.y])
	_check(view.hub_title_label.text == "Приют Подножия", "ui %s: hub title in compact" % label)
	_check(view.hub_location_name_label.text == "Круг Призыва", "ui %s: selection detail in compact" % label)
	# Маркеры в компактной сцене: все внутри сцены и с touch-зоной >= 56.
	for location in game.hub_lobby.locations():
		var marker_rect: Rect2 = game.hub_lobby.marker_rect(String(location.get("id", "")))
		_check(marker_rect.size.x >= 56.0, "ui %s: marker %s touch size" % [label, String(location.get("id", ""))])
		_check(Rect2(Vector2.ZERO, game.hub_lobby.size).encloses(marker_rect), "ui %s: marker %s inside compact lobby" % [label, String(location.get("id", ""))])
	# Выбор точки тапом (ScreenTouch) в компактном режиме.
	var tavern_center: Vector2 = game.hub_lobby.marker_rect("hub_tavern").get_center()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = tavern_center
	game.hub_lobby._gui_input(touch)
	await process_frame
	_check(game.hub_selected_location == "hub_tavern", "ui %s: touch selects tavern" % label)
	_check(view.hub_actions_row.get_child_count() == 2, "ui %s: tavern action buttons built" % label)
	for child in view.hub_actions_row.get_children():
		if child is Button:
			_check((child as Button).custom_minimum_size.y >= 48.0 and (child as Button).size.y >= 48.0, "ui %s: compact action button touch height" % label)
	# Действие в компактном режиме: призыв с площади (возврат на круг).
	game.hub_lobby.select_at(game.hub_lobby.marker_rect("hub_summon_circle").get_center())
	await process_frame
	var summon_buttons: Array = []
	for child in view.hub_actions_row.get_children():
		if child is Button:
			summon_buttons.append(child)
	_check(summon_buttons.size() == 2, "ui %s: summon buttons built" % label)
	if summon_buttons.size() == 2:
		view.clear_hub_log()
		(summon_buttons[0] as Button).pressed.emit()
		await process_frame
		var hub_log_text: String = view.hub_log.get_parsed_text()
		_check(int(game.gold) < 100 and hub_log_text.contains("Призыв «Зов Башни» ×1"), "ui %s: summon action works from compact hub" % label)
		_check(view.is_hub_visible(), "ui %s: hub stays open after summon" % label)
		_check(int(game.session.gacha_state.get("total_pulls", 0)) == 1, "ui %s: summon state updated" % label)
	# Закрытие и возврат к основной раскладке.
	view.hub_close_button.pressed.emit()
	await process_frame
	_check(not view.is_hub_visible(), "ui %s: hub closes in compact" % label)
	_check(view.center_panel.visible, "ui %s: battle panel visible after closing hub" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

# --- 11. UI: недоступный контент хаба ---------------------------------------

func _test_ui_unavailable() -> void:
	_cleanup()
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	# Принудительно помечаем контент хаба недоступным (как при ошибке загрузки).
	game.session._hub_content = {}
	game.session._hub_content_error = "тестовый сбой"
	game.session._hub_content_attempted = true
	game._open_hub()
	await process_frame
	_check(view.is_hub_visible(), "ui unavailable: hub overlay still opens")
	_check(view.hub_title_label.text == "Хаб гильдии", "ui unavailable: fallback hub title")
	_check(view.hub_location_name_label.text == "Хаб недоступен", "ui unavailable: unavailable message (got '%s')" % view.hub_location_name_label.text)
	_check(not game.hub_lobby.has_locations(), "ui unavailable: no markers")
	_check(game.hub_lobby.has_method("set_hub_view"), "ui unavailable: lobby scene present")
	# Пустой выбор и пустой вид не ломают сцену.
	game.hub_lobby.set_selected("hub_tavern")
	_check(game.hub_lobby.selected_location_id() == "", "ui unavailable: unknown selection ignored")
	game.hub_lobby.set_hub_view({})
	_check(not game.hub_lobby.has_locations(), "ui unavailable: empty view accepted")
	view.hub_close_button.pressed.emit()
	await process_frame
	_check(not view.is_hub_visible(), "ui unavailable: close works")
	# «Осиротевшая» выбранная точка в сессии сбрасывается на точку по умолчанию.
	game.session._hub_content = {}
	game.session._hub_content_attempted = false
	game.session.load_or_create()
	game.hub_selected_location = "hub_missing"
	game._open_hub()
	await process_frame
	_check(view.is_hub_visible() and game.hub_selected_location == "hub_summon_circle", "ui unavailable: invalid selection falls back to default (got '%s')" % game.hub_selected_location)
	viewport.queue_free()
	await process_frame
	await process_frame
