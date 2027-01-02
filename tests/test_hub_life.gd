extends SceneTree

## Этап 41 (TD-53): живое лобби хаба — детерминированные расписания жителей и
## героев (день/вечер от guild_time), плавное перемещение и всплывающие реплики
## в `HubLobby`, события «Дня гильдии» у жителей и героев (data/hub_events.json),
## совместимость сохранений, UI smoke wide/compact.

const CivilianFormatter = preload("res://scripts/presentation/civilian_formatter.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const HubEventsLoader = preload("res://scripts/infrastructure/hub_events_loader.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const HubLobby = preload("res://scripts/presentation/ui/hub_lobby.gd")
const HubService = preload("res://scripts/domain/hub/hub_service.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")
const ProfessionsLoader = preload("res://scripts/infrastructure/professions_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://hub_life_tests"
const SAVE_PATH := "user://hub_life_tests/hub_life_save.json"
const UI_PATH := "user://hub_life_tests/ui_wide_save.json"
const UI_COMPACT_PATH := "user://hub_life_tests/ui_compact_save.json"
const TMP_EVENTS_PATH := "user://hub_life_tests/events_tmp.json"

var _passed := 0
var _failed := 0
var _professions: Dictionary = {}
var _professions_index: Dictionary = {}
var _talent_config: Dictionary = {}
var _hero_config: Dictionary = {}
var _class_names: Dictionary = {}
var _hub_locations: Array = []

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	call_deferred("_run")

func _run() -> void:
	var professions_loader = ProfessionsLoader.new()
	_professions = professions_loader.load_professions()
	if _professions.is_empty():
		printerr("FAIL: professions failed: %s" % professions_loader.last_error)
		quit(1)
		return
	_professions_index = _professions.get("index", {})
	_talent_config = _professions.get("talent", {})
	var config_loader = HeroGeneratorConfigLoader.new()
	_hero_config = config_loader.load_config()
	if _hero_config.is_empty():
		printerr("FAIL: hero generator config failed: %s" % config_loader.last_error)
		quit(1)
		return
	var catalogs: Dictionary = RpgCatalogLoader.new().load_all()
	if catalogs.is_empty():
		printerr("FAIL: RPG catalogs failed")
		quit(1)
		return
	for raw_class in (catalogs.get("classes", []) as Array):
		if typeof(raw_class) == TYPE_DICTIONARY:
			_class_names[String((raw_class as Dictionary).get("id", ""))] = String((raw_class as Dictionary).get("name", ""))
	_hub_locations = _load_hub_locations()
	if _hub_locations.is_empty():
		printerr("FAIL: hub locations failed")
		quit(1)
		return
	await process_frame
	_test_events_content()
	_test_events_loader_validation()
	_test_schedule_domain()
	_test_hub_view_schedule()
	_test_guild_day_events()
	_test_history_and_persistence()
	_test_formatters()
	_test_lobby_schedule_and_bubbles()
	_test_lobby_actor_layout()
	_test_layer_boundaries()
	await _test_ui_wide()
	await _test_ui_compact()
	_cleanup()
	print("\nHubLife tests: %d passed, %d failed" % [_passed, _failed])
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

func _load_hub_locations() -> Array:
	var raw := FileAccess.get_file_as_string("res://data/hub_locations.json")
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var locations: Variant = (parsed as Dictionary).get("locations", [])
	return locations if typeof(locations) == TYPE_ARRAY else []

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var raw := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(raw) != OK:
		return {}
	var data: Variant = json.data
	return data if typeof(data) == TYPE_DICTIONARY else {}

func _write_temp(path: String, content: Variant) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	if typeof(content) == TYPE_STRING:
		file.store_string(String(content))
	else:
		file.store_string(JSON.stringify(content))
	file.close()
	return true

func _legacy_party() -> Array[Dictionary]:
	return HeroContentLoader.new().load_starting_party()

func _new_unlocked_session(path: String = "") -> GameSession:
	var session: GameSession
	if path.is_empty():
		session = GameSession.new("", MemorySaveRepository.new())
	else:
		session = GameSession.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	var party := _legacy_party()
	session.heroes.clear()
	# Этап N2: активный отряд — 4 героя (лимит 5→4).
	for index in range(mini(party.size(), 4)):
		session.heroes.append(party[index].duplicate(true))
	session.reserve.clear()
	session.solo_start = false
	session.starter_seed = 0
	session.floor_number = 1
	session.gold = 5000
	return session

func _write_legacy_save(path: String, gold: int = 5000) -> bool:
	var manager = SaveManagerScript.new(path)
	var party := _legacy_party()
	var heroes: Array = []
	for hero in party:
		heroes.append(hero.duplicate(true))
	return manager.save_game({"heroes": heroes, "reserve": [], "floor": 1, "gold": gold})

func _generate_resident(session: GameSession, seed_value: int, profession_id: String, talent_type: String = "craft", class_id: String = "class_warrior") -> Dictionary:
	var profession: Dictionary = _professions_index.get(profession_id, {})
	var generation: Dictionary = session.citizen_generator.generate(seed_value, profession, _hero_config, {
		"talent": _talent_config,
		"class_names": _class_names,
		"force_talent_type": talent_type,
		"force_class_id": class_id
	})
	return generation.get("resident", {}) if bool(generation.get("ok", false)) else {}

func _add_assigned_resident(session: GameSession, seed_value: int, profession_id: String) -> Dictionary:
	var resident := _generate_resident(session, seed_value, profession_id)
	if resident.is_empty():
		return {}
	session.residents.append(resident)
	session.assign_resident(String(resident.get("id", "")), "")
	return resident

func _actor_of(actors: Array, kind: String, actor_id: String) -> Dictionary:
	for raw_actor in actors:
		if typeof(raw_actor) != TYPE_DICTIONARY:
			continue
		var actor: Dictionary = raw_actor
		if String(actor.get("kind", "")) == kind and String(actor.get("id", "")) == actor_id:
			return actor
	return {}

func _actors_at(actors: Array, location_id: String) -> Array:
	var result: Array = []
	for raw_actor in actors:
		if typeof(raw_actor) == TYPE_DICTIONARY and String((raw_actor as Dictionary).get("location_id", "")) == location_id:
			result.append(raw_actor)
	return result

# --- 1. Контент data/hub_events.json -----------------------------------------

func _test_events_content() -> void:
	var raw_text := FileAccess.get_file_as_string("res://data/hub_events.json").to_lower()
	for forbidden in ["guardian tales", "heavenhold", "d&d", "dungeons", "forgotten realms", "zelda", "genshin", "honkai"]:
		_check(not raw_text.contains(forbidden), "events content: no third-party reference '%s'" % forbidden)
	var loader = HubEventsLoader.new()
	var content: Dictionary = loader.load_events(HubEventsLoader.DEFAULT_PATH, _professions_index)
	_check(not content.is_empty(), "events content: loads (%s)" % loader.last_error)
	if content.is_empty():
		return
	_check(int(content.get("schema_version", 0)) == 1, "events content: schema 1")
	var events: Array = content.get("events", [])
	var hero_events: Array = content.get("hero_events", [])
	var hero_quotes: Array = content.get("hero_quotes", [])
	_check(events.size() == 18, "events content: 18 work events (%d)" % events.size())
	_check(hero_events.size() == 5, "events content: 5 hero events (%d)" % hero_events.size())
	_check(hero_quotes.size() == 6, "events content: 6 hero quotes (%d)" % hero_quotes.size())
	var index: Dictionary = content.get("index", {})
	for profession_id in _professions_index.keys():
		_check(index.has(profession_id), "events content: profession %s has day events" % String(profession_id))
		var profession_events: Array = index.get(profession_id, [])
		_check(profession_events.size() >= 2, "events content: %s has at least two events (%d)" % [String(profession_id), profession_events.size()])
		var has_name_placeholder := true
		for raw_event in profession_events:
			var event: Dictionary = raw_event
			if not String(event.get("text", "")).contains("{name}"):
				has_name_placeholder = false
		_check(has_name_placeholder, "events content: %s templates include {name}" % String(profession_id))
	var ids := {}
	for raw_event in events:
		var event: Dictionary = raw_event
		var event_id := String(event.get("id", ""))
		_check(not event_id.is_empty() and not ids.has(event_id), "events content: unique event id %s" % event_id)
		ids[event_id] = true
		_check(String(event.get("text", "")).length() <= HubEventsLoader.MAX_TEXT_LENGTH, "events content: %s text fits limit" % event_id)
	var phases := {}
	for raw_hero_event in hero_events:
		var hero_event: Dictionary = raw_hero_event
		var event_id := String(hero_event.get("id", ""))
		_check(not ids.has(event_id), "events content: hero event id %s unique" % event_id)
		ids[event_id] = true
		phases[String(hero_event.get("phase", ""))] = true
		_check(String(hero_event.get("text", "")).contains("{name}"), "events content: hero event %s has {name}" % event_id)
	_check(phases.has("day") and phases.has("evening"), "events content: hero events cover day and evening")
	for raw_quote in hero_quotes:
		_check(not String(raw_quote).strip_edges().is_empty(), "events content: hero quote non-empty")
		_check(String(raw_quote).length() <= HubEventsLoader.MAX_QUOTE_LENGTH, "events content: hero quote fits limit")

# --- 2. Валидация загрузчика событий ------------------------------------------

func _events_fixture() -> Dictionary:
	return {
		"schema_version": 1,
		"events": [
			{"id": "evt_a", "profession_id": "prof_cook", "text": "Повар {name} варит суп."},
			{"id": "evt_b", "profession_id": "prof_cook", "text": "Повар {name} печёт хлеб."}
		],
		"hero_events": [
			{"id": "hero_evt_a", "phase": "evening", "text": "{name} отдыхает у очага."}
		],
		"hero_quotes": ["Сегодня Башня ближе."]
	}

func _load_events_fixture(mutator: Callable) -> Dictionary:
	var fixture := _events_fixture()
	mutator.call(fixture)
	_write_temp(TMP_EVENTS_PATH, fixture)
	var loader = HubEventsLoader.new()
	return {"content": loader.load_events(TMP_EVENTS_PATH, _professions_index), "error": loader.last_error}

func _test_events_loader_validation() -> void:
	var valid := _load_events_fixture(func(_root: Dictionary) -> void: pass)
	_check(not (valid["content"] as Dictionary).is_empty(), "loader valid: fixture loads (%s)" % String(valid["error"]))
	var valid_content: Dictionary = valid["content"]
	_check((valid_content.get("events", []) as Array).size() == 2 and (valid_content.get("index", {}) as Dictionary).has("prof_cook"), "loader valid: events indexed by profession")
	# Отсутствующий файл.
	_check(HubEventsLoader.new().load_events("user://hub_life_tests/missing.json").is_empty(), "loader: missing file fails")
	# Битый JSON.
	_write_temp(TMP_EVENTS_PATH, "{ not json")
	var broken = HubEventsLoader.new()
	_check(broken.load_events(TMP_EVENTS_PATH).is_empty() and not broken.last_error.is_empty(), "loader: broken JSON fails with error")
	var cases: Array = [
		["root not object", func(root: Dictionary) -> void: root.erase("events")],
		["unknown root field", func(root: Dictionary) -> void: root["extra"] = 1],
		["schema missing", func(root: Dictionary) -> void: root.erase("schema_version")],
		["schema wrong", func(root: Dictionary) -> void: root["schema_version"] = 2],
		["schema string", func(root: Dictionary) -> void: root["schema_version"] = "1"],
		["events not array", func(root: Dictionary) -> void: root["events"] = {}],
		["events empty", func(root: Dictionary) -> void: root["events"] = []],
		["hero_events not array", func(root: Dictionary) -> void: root["hero_events"] = "x"],
		["hero_quotes not array", func(root: Dictionary) -> void: root["hero_quotes"] = 5],
		["hero_quotes empty", func(root: Dictionary) -> void: root["hero_quotes"] = []],
		["event unknown field", func(root: Dictionary) -> void: (root["events"] as Array)[0]["extra"] = true],
		["event missing text", func(root: Dictionary) -> void: (root["events"] as Array)[0].erase("text")],
		["event bad id", func(root: Dictionary) -> void: (root["events"] as Array)[0]["id"] = "Bad Id"],
		["event bsd profession", func(root: Dictionary) -> void: (root["events"] as Array)[0]["profession_id"] = "prof_nope"],
		["event empty text", func(root: Dictionary) -> void: (root["events"] as Array)[0]["text"] = "   "],
		["event text too long", func(root: Dictionary) -> void: (root["events"] as Array)[0]["text"] = "а".repeat(HubEventsLoader.MAX_TEXT_LENGTH + 1)],
		["event text not string", func(root: Dictionary) -> void: (root["events"] as Array)[0]["text"] = 42],
		["duplicate event id", func(root: Dictionary) -> void: (root["events"] as Array)[1]["id"] = "evt_a"],
		["too many events", func(root: Dictionary) -> void:
			var generated: Array = []
			for i in range(HubEventsLoader.MAX_EVENTS + 1):
				generated.append({"id": "evt_%d" % i, "profession_id": "prof_cook", "text": "Текст {name}."})
			root["events"] = generated],
		["hero event unknown field", func(root: Dictionary) -> void: (root["hero_events"] as Array)[0]["extra"] = 1],
		["hero event bad phase", func(root: Dictionary) -> void: (root["hero_events"] as Array)[0]["phase"] = "night"],
		["hero event empty text", func(root: Dictionary) -> void: (root["hero_events"] as Array)[0]["text"] = ""],
		["hero event duplicate id", func(root: Dictionary) -> void: (root["hero_events"] as Array)[0]["id"] = "evt_a"],
		["hero events empty", func(root: Dictionary) -> void: root["hero_events"] = []],
		["event without placeholder", func(root: Dictionary) -> void: (root["events"] as Array)[0]["text"] = "Повар варит суп."],
		["hero event without placeholder", func(root: Dictionary) -> void: (root["hero_events"] as Array)[0]["text"] = "Герой отдыхает у очага."],
		["hero quote too long", func(root: Dictionary) -> void: root["hero_quotes"] = ["я".repeat(HubEventsLoader.MAX_QUOTE_LENGTH + 1)]],
		["hero quote not string", func(root: Dictionary) -> void: root["hero_quotes"] = [7]]
	]
	for raw_case in cases:
		var case_entry: Array = raw_case
		var label := String(case_entry[0])
		var result := _load_events_fixture(case_entry[1] as Callable)
		_check((result["content"] as Dictionary).is_empty() and not String(result["error"]).is_empty(), "loader negative: %s rejected (%s)" % [label, String(result["error"])])
	# Пустой индекс профессий не мешает загрузке (обратная совместимость), а рендер текста подставляет имя.
	_write_temp(TMP_EVENTS_PATH, _events_fixture())
	var without_professions: Dictionary = HubEventsLoader.new().load_events(TMP_EVENTS_PATH)
	_check(not without_professions.is_empty(), "loader: professions index is optional")
	# С индексом профессий неизвестная профессия отклоняется (проверено выше), а известная — принимается.
	var with_professions: Dictionary = HubEventsLoader.new().load_events(TMP_EVENTS_PATH, _professions_index)
	_check(not with_professions.is_empty() and (with_professions.get("hero_quotes", []) as Array).size() == 1, "loader: hero quotes loaded")
	_check(HubEventsLoader.render_text("Повар {name} варит суп.", "  Ира ") == "Повар Ира варит суп.", "render_text: substitutes trimmed name")
	_check(HubEventsLoader.render_text("Длинный {name} текст", "я".repeat(HubEventsLoader.MAX_TEXT_LENGTH)).length() <= HubEventsLoader.MAX_TEXT_LENGTH, "render_text: caps length")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_EVENTS_PATH))

# --- 3. Доменный сервис расписаний -------------------------------------------

func _test_schedule_domain() -> void:
	var service = HubService.new()
	_check(service.day_phase(0) == "day", "schedule: guild_time 0 is day")
	_check(service.day_phase(1) == "evening", "schedule: guild_time 1 is evening")
	_check(service.day_phase(2) == "day", "schedule: guild_time 2 is day")
	_check(service.day_phase(3) == "evening", "schedule: guild_time 3 is evening")
	_check(service.day_phase(-4) == "day", "schedule: negative guild_time falls back to day")
	_check(service.normalize_phase(" Evening ") == "evening" and service.normalize_phase("DAY") == "day", "schedule: normalize_phase")
	_check(service.normalize_phase("night") == "" and service.normalize_phase(5) == "" and service.normalize_phase(null) == "", "schedule: normalize_phase rejects unknown")
	var ids := service.location_ids(_hub_locations)
	_check(ids.size() == 10 and ids.has("hub_kitchen") and ids.has("hub_tavern"), "schedule: location_ids covers content")
	var cook: Dictionary = _professions_index.get("prof_cook", {})
	var before_cook := JSON.stringify(cook)
	# День: повар у Кухни.
	var day_schedule: Dictionary = service.citizen_schedule("civ_abc", cook, _hub_locations, 0)
	_check(String(day_schedule.get("location_id", "")) == "hub_kitchen" and String(day_schedule.get("activity", "")) == "works", "schedule: cook works at kitchen during day")
	_check(String(day_schedule.get("phase", "")) == "day", "schedule: explicit phase day")
	# Вечер: детерминированный выбор по хешу id (таверна / площадь / задержка).
	var evening_buckets := {"rest": 0, "walk": 0, "stay": 0}
	var all_evening_same := true
	for index in range(60):
		var citizen_id := "civ_%04d" % index
		var evening: Dictionary = service.citizen_schedule(citizen_id, cook, _hub_locations, 1)
		var repeat: Dictionary = service.citizen_schedule(citizen_id, cook, _hub_locations, 1)
		if JSON.stringify(evening) != JSON.stringify(repeat):
			all_evening_same = false
		var activity := String(evening.get("activity", ""))
		evening_buckets[activity] = int(evening_buckets.get(activity, 0)) + 1
		var evening_hash: int = service.stable_hash(citizen_id + "|evening")
		if evening_hash % 5 == 0:
			_check(activity == "stay" and String(evening.get("location_id", "")) == "hub_kitchen", "schedule: evening stay rule for %s" % citizen_id)
		elif evening_hash % 3 != 0:
			_check(activity == "rest" and String(evening.get("location_id", "")) == "hub_tavern", "schedule: evening rest rule for %s" % citizen_id)
		else:
			_check(activity == "walk" and String(evening.get("location_id", "")) == "hub_summon_circle", "schedule: evening walk rule for %s" % citizen_id)
	_check(all_evening_same, "schedule: evening is deterministic")
	_check(int(evening_buckets["rest"]) > 0 and int(evening_buckets["walk"]) > 0 and int(evening_buckets["stay"]) > 0, "schedule: evening covers tavern, square and staying (%s)" % str(evening_buckets))
	# Частичный список точек: кухня закрыта → днём житель у таверны.
	var partial_locations: Array = []
	for raw_location in _hub_locations:
		if typeof(raw_location) == TYPE_DICTIONARY and String((raw_location as Dictionary).get("id", "")) == "hub_tavern":
			partial_locations.append(raw_location)
	var fallback_day: Dictionary = service.citizen_schedule("civ_abc", cook, partial_locations, 0)
	_check(String(fallback_day.get("location_id", "")) == "hub_tavern" and String(fallback_day.get("activity", "")) == "rest", "schedule: locked workplace falls back to tavern")
	var empty_schedule: Dictionary = service.citizen_schedule("civ_abc", cook, [], 0)
	_check(String(empty_schedule.get("location_id", "")) == "" and String(empty_schedule.get("activity", "")) == "", "schedule: empty locations give empty schedule")
	# Только рабочая точка без таверны и площади: вечером житель остаётся на месте.
	var kitchen_only: Array = []
	for raw_location in _hub_locations:
		if typeof(raw_location) == TYPE_DICTIONARY and String((raw_location as Dictionary).get("id", "")) == "hub_kitchen":
			kitchen_only.append(raw_location)
	var kitchen_evening: Dictionary = service.citizen_schedule("civ_abc", cook, kitchen_only, 1)
	_check(String(kitchen_evening.get("location_id", "")) == "hub_kitchen" and String(kitchen_evening.get("activity", "")) == "stay", "schedule: evening without tavern keeps citizen at workplace")
	_check(JSON.stringify(cook) == before_cook, "schedule: profession input not mutated")
	# Герои: днём дома, вечером таверна/площадь.
	var hero_day: Dictionary = service.hero_schedule("h001", "hub_barracks", _hub_locations, 0)
	_check(String(hero_day.get("location_id", "")) == "hub_barracks" and String(hero_day.get("activity", "")) == "rest", "schedule: hero stays home during day")
	var hero_evening: Dictionary = service.hero_schedule("h001", "hub_barracks", _hub_locations, 1)
	_check(String(hero_evening.get("location_id", "")) in ["hub_tavern", "hub_summon_circle"], "schedule: hero goes to tavern or square in evening (%s)" % String(hero_evening.get("location_id", "")))
	_check(JSON.stringify(service.hero_schedule("h001", "hub_barracks", _hub_locations, 1)) == JSON.stringify(hero_evening), "schedule: hero evening deterministic")
	var hero_no_home: Dictionary = service.hero_schedule("h001", "hub_locked_place", _hub_locations, 0)
	_check(String(hero_no_home.get("location_id", "")) == "", "schedule: hero without available home stays out of schedule")
	# Явная фаза переопределяет guild_time.
	var forced_day: Dictionary = service.hero_schedule("h001", "hub_barracks", _hub_locations, 1, "day")
	_check(String(forced_day.get("location_id", "")) == "hub_barracks", "schedule: explicit phase overrides guild_time")
	# Границы: число актёров расписания ограничено константой.
	_check(HubService.MAX_SCHEDULE_ACTORS >= 24, "schedule: actor limit covers party and residents")

# --- 4. Расписание в представлении хаба ---------------------------------------

func _test_hub_view_schedule() -> void:
	var session := _new_unlocked_session()
	var cook := _add_assigned_resident(session, 101, "prof_cook")
	var blacksmith := _add_assigned_resident(session, 102, "prof_blacksmith")
	var carpenter := _add_assigned_resident(session, 103, "prof_carpenter")
	var herbalist := _add_assigned_resident(session, 104, "prof_herbalist")
	var merchant := _add_assigned_resident(session, 105, "prof_merchant")
	var storyteller := _add_assigned_resident(session, 106, "prof_storyteller")
	for resident in [cook, blacksmith, carpenter, herbalist, merchant, storyteller]:
		_check(not resident.is_empty(), "hub view schedule: resident generated")
	session.guild_time = 0
	var view: Dictionary = session.get_hub_view()
	var schedule: Dictionary = view.get("schedule", {})
	_check(not schedule.is_empty(), "hub view schedule: schedule present")
	_check(String(schedule.get("phase", "")) == "day" and int(schedule.get("guild_time", -1)) == 0, "hub view schedule: day phase at guild_time 0")
	var actors: Array = schedule.get("actors", [])
	_check(actors.size() == session.heroes.size() + 6, "hub view schedule: all heroes and residents placed (%d)" % actors.size())
	var expected_day := {
		String(cook.get("id", "")): "hub_kitchen",
		String(blacksmith.get("id", "")): "hub_forge",
		String(carpenter.get("id", "")): "hub_workshop",
		String(herbalist.get("id", "")): "hub_infirmary",
		String(merchant.get("id", "")): "hub_merchant",
		String(storyteller.get("id", "")): "hub_tavern"
	}
	for raw_actor in actors:
		var actor: Dictionary = raw_actor
		var kind := String(actor.get("kind", ""))
		_check(kind == "hero" or kind == "citizen", "hub view schedule: actor kind valid (%s)" % kind)
		var location_id := String(actor.get("location_id", ""))
		_check(location_id in ["hub_summon_circle", "hub_tavern", "hub_merchant", "hub_barracks", "hub_mission_board", "hub_tower_gate", "hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"], "hub view schedule: actor %s placed at known location (%s)" % [String(actor.get("id", "")), location_id])
		var mood := int(actor.get("mood", -1))
		_check(mood >= 0 and mood <= 100, "hub view schedule: actor mood in 0..100 (%d)" % mood)
		_check(not String(actor.get("name", "")).is_empty(), "hub view schedule: actor has name")
		if kind == "citizen":
			_check(not String(actor.get("quote", "")).is_empty(), "hub view schedule: citizen quote present (%s)" % String(actor.get("id", "")))
			_check(String(actor.get("profession_name", "")) != "", "hub view schedule: citizen carries profession name")
			var citizen_id := String(actor.get("id", ""))
			if expected_day.has(citizen_id):
				_check(location_id == String(expected_day[citizen_id]), "hub view schedule: %s works at own workplace in day (%s)" % [citizen_id, location_id])
				_check(String(actor.get("activity", "")) == "works", "hub view schedule: %s has works activity" % citizen_id)
				_check(bool(actor.get("assigned", false)), "hub view schedule: assigned worker flagged (%s)" % citizen_id)
		else:
			_check(not String(actor.get("quote", "")).is_empty(), "hub view schedule: hero quote present (%s)" % String(actor.get("id", "")))
			_check(String(actor.get("home_location", "")) in ["hub_tavern", "hub_barracks"], "hub view schedule: hero home is a residence (%s)" % String(actor.get("home_location", "")))
			_check(location_id == String(actor.get("home_location", "")), "hub view schedule: hero daytime location is home")
	# Детерминизм повторного запроса.
	_check(JSON.stringify(session.get_hub_view().get("schedule", {})) == JSON.stringify(schedule), "hub view schedule: deterministic across calls")
	# Вечер (guild_time = 1): жители отдыхают в таверне / гуляют на площади / задерживаются.
	session.guild_time = 1
	var evening_view: Dictionary = session.get_hub_view()
	var evening_schedule: Dictionary = evening_view.get("schedule", {})
	_check(String(evening_schedule.get("phase", "")) == "evening", "hub view schedule: evening phase at guild_time 1")
	var evening_actors: Array = evening_schedule.get("actors", [])
	_check(evening_actors.size() == actors.size(), "hub view schedule: evening keeps all actors")
	var evening_rest := 0
	var evening_at_tavern := 0
	var moved := 0
	for raw_actor in evening_actors:
		var actor: Dictionary = raw_actor
		var actor_id := String(actor.get("id", ""))
		var evening_activity := String(actor.get("activity", ""))
		_check(evening_activity in ["rest", "walk", "stay"], "hub view schedule: evening activity valid (%s)" % evening_activity)
		if evening_activity == "rest" and String(actor.get("location_id", "")) == "hub_tavern":
			evening_rest += 1
		if String(actor.get("location_id", "")) == "hub_tavern":
			evening_at_tavern += 1
		var day_actor := _actor_of(actors, String(actor.get("kind", "")), actor_id)
		if String(day_actor.get("location_id", "")) != String(actor.get("location_id", "")):
			moved += 1
		if String(actor.get("kind", "")) == "citizen":
			_check(not bool(actor.get("assigned", false)) or String(actor.get("location_id", "")) == String(actor.get("home_location", "")), "hub view schedule: assigned flag only at own workplace")
	_check(evening_rest >= 4, "hub view schedule: most of the camp rests in tavern in evening (%d)" % evening_rest)
	_check(evening_at_tavern >= 4, "hub view schedule: tavern is busy in evening (%d)" % evening_at_tavern)
	_check(moved >= 4, "hub view schedule: evening moves several actors (%d)" % moved)
	# Одиночный старт: закрытые точки не показывают жителей и не получают актёров.
	var solo = GameSession.new("", MemorySaveRepository.new())
	solo.new_game_seed = 424242
	solo.load_or_create()
	var solo_view: Dictionary = solo.get_hub_view()
	var solo_schedule: Dictionary = solo_view.get("schedule", {})
	var solo_actors: Array = solo_schedule.get("actors", [])
	_check(solo_actors.size() >= 1, "hub view schedule solo: starter hero placed (%d)" % solo_actors.size())
	var solo_locked := ["hub_summon_circle", "hub_barracks", "hub_mission_board", "hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"]
	for raw_actor in solo_actors:
		var actor: Dictionary = raw_actor
		_check(not (String(actor.get("location_id", "")) in solo_locked), "hub view schedule solo: actor not at locked point (%s)" % String(actor.get("location_id", "")))
	# Житель с профессией закрытой точки (например, из сохранения) в сольной фазе
	# показывается в доступной таверне, а не на закрытой кухне.
	var solo_cook: Dictionary = _generate_resident(solo, 555, "prof_cook")
	if not solo_cook.is_empty():
		solo.residents.append(solo_cook)
		var solo_after: Dictionary = solo.get_hub_view()
		var solo_cook_actor := _actor_of((solo_after.get("schedule", {}) as Dictionary).get("actors", []), "citizen", String(solo_cook.get("id", "")))
		_check(not solo_cook_actor.is_empty() and String(solo_cook_actor.get("location_id", "")) == "hub_tavern", "hub view schedule solo: locked workplace resident falls back to tavern (%s)" % String(solo_cook_actor.get("location_id", "")))
	# Неназначенный житель днём стоит у своей точки, но не «работает»: занятие «ждёт назначения».
	var idle_cook_session := _new_unlocked_session()
	var idle_cook: Dictionary = _generate_resident(idle_cook_session, 606, "prof_cook")
	if not idle_cook.is_empty():
		idle_cook_session.residents.append(idle_cook)
		idle_cook_session.guild_time = 0
		var idle_actor := _actor_of(((idle_cook_session.get_hub_view().get("schedule", {}) as Dictionary).get("actors", [])), "citizen", String(idle_cook.get("id", "")))
		_check(not idle_actor.is_empty(), "hub view schedule: unassigned resident is scheduled")
		_check(String(idle_actor.get("location_id", "")) == "hub_kitchen", "hub view schedule: unassigned cook waits at kitchen")
		_check(String(idle_actor.get("activity", "")) == "wait", "hub view schedule: unassigned resident activity is wait (%s)" % String(idle_actor.get("activity", "")))
		_check(not bool(idle_actor.get("assigned", false)), "hub view schedule: unassigned resident is not assigned")
	# Лимит актёров расписания.
	var crowd := _new_unlocked_session()
	for index in range(20):
		var reserve_hero := (crowd.heroes[0] as Dictionary).duplicate(true)
		reserve_hero["id"] = "hx%03d" % index
		crowd.reserve.append(reserve_hero)
	for index in range(18):
		var base_resident := _generate_resident(crowd, 700 + index, "prof_cook")
		if base_resident.is_empty():
			continue
		var copy_resident := base_resident.duplicate(true)
		copy_resident["id"] = "civ_crowd%03d" % index
		crowd.residents.append(copy_resident)
	var crowd_schedule: Dictionary = crowd.get_hub_view().get("schedule", {})
	var crowd_actors: Array = crowd_schedule.get("actors", [])
	_check(crowd_actors.size() <= HubService.MAX_SCHEDULE_ACTORS, "hub view schedule: actor cap respected (%d)" % crowd_actors.size())
	_check(String((crowd_actors[0] as Dictionary).get("kind", "")) == "hero" if not crowd_actors.is_empty() else false, "hub view schedule: heroes come before citizens")

# --- 5. События «Дня гильдии» -------------------------------------------------

func _test_guild_day_events() -> void:
	var session := _new_unlocked_session()
	var cook := _add_assigned_resident(session, 201, "prof_cook")
	var blacksmith := _add_assigned_resident(session, 202, "prof_blacksmith")
	var storyteller := _add_assigned_resident(session, 203, "prof_storyteller")
	var herbalist := _add_assigned_resident(session, 204, "prof_herbalist")
	session.heroes[0]["hp"] = 10
	session.heroes[0]["life"]["state"]["mood"] = 20
	var gold_before: int = session.gold
	var report: Dictionary = session.simulate_guild_cycle(1)
	var workshops: Dictionary = report.get("workshops", {})
	_check(bool(report.get("ok", false)) and int(workshops.get("worked", 0)) == 4, "day events: four residents worked")
	var events: Array = workshops.get("events", [])
	_check(events.size() == 4, "day events: one event per working resident (%d)" % events.size())
	var expected_effects := {
		String(cook.get("id", "")): {"type": "heal_hp", "amount": 6, "profession": "Повар"},
		String(blacksmith.get("id", "")): {"type": "gold", "amount": 4, "profession": "Кузнец"},
		String(storyteller.get("id", "")): {"type": "morale", "amount": 4, "profession": "Сказитель"},
		String(herbalist.get("id", "")): {"type": "heal_hp", "amount": 11, "profession": "Травник"}
	}
	var event_ids := {}
	for raw_event in events:
		var event: Dictionary = raw_event
		var citizen_id := String(event.get("citizen_id", ""))
		var text := String(event.get("text", ""))
		_check(String(event.get("kind", "")) == "work", "day events: work event kind")
		_check(not text.is_empty() and text.length() <= HubEventsLoader.MAX_TEXT_LENGTH, "day events: text present and bounded")
		_check(event_ids.has(citizen_id) == false, "day events: single event per resident per day (%s)" % citizen_id)
		event_ids[citizen_id] = String(event.get("id", ""))
		_check(not String(event.get("location_name", "")).is_empty(), "day events: location name present")
		var effect: Dictionary = event.get("effect", {})
		if expected_effects.has(citizen_id):
			var expected: Dictionary = expected_effects[citizen_id]
			_check(String(effect.get("type", "")) == String(expected["type"]), "day events: effect type matches production for %s (%s)" % [citizen_id, String(effect.get("type", ""))])
			_check(int(effect.get("amount", -1)) == int(expected["amount"]), "day events: effect amount matches production for %s (%d)" % [citizen_id, int(effect.get("amount", -1))])
			_check(String(event.get("profession_name", "")) == String(expected["profession"]), "day events: profession name for %s" % citizen_id)
			_check(text.contains(String((session.get_resident(citizen_id)).get("name", ""))), "day events: event text names the resident")
	# Баланс не меняется: события — описание уже начисленной выработки.
	var exploration_gold := int(report.get("exploration_gold", 0))
	_check(int(workshops.get("gold_gained", -1)) == 4, "day events: gold from blacksmith only (got %d)" % int(workshops.get("gold_gained", -1)))
	_check(session.gold == gold_before + 4 + exploration_gold, "day events: session gold unchanged by events (%d -> %d)" % [gold_before, session.gold])
	_check(int(workshops.get("heal_total", -1)) == 17, "day events: heal pool unchanged (got %d)" % int(workshops.get("heal_total", -1)))
	_check(int(workshops.get("mood_total", -1)) == 4, "day events: mood pool unchanged (got %d)" % int(workshops.get("mood_total", -1)))
	var mastery_gained: Dictionary = workshops.get("mastery_gained", {})
	for resident in [cook, blacksmith, storyteller, herbalist]:
		_check(int(mastery_gained.get(String(resident.get("id", "")), -1)) == 10, "day events: mastery +10 for %s" % String(resident.get("id", "")))
	_check((workshops.get("lines", []) as Array).size() == 4, "day events: resident quotes lines unchanged (%d)" % (workshops.get("lines", []) as Array).size())
	# События героев: ровно одно за день, с именем реального героя.
	var hero_events: Array = workshops.get("hero_events", [])
	_check(hero_events.size() == 1, "day events: one hero event per day (%d)" % hero_events.size())
	if hero_events.size() == 1:
		var hero_event: Dictionary = hero_events[0]
		_check(String(hero_event.get("kind", "")) == "hero" and int(hero_event.get("day", 0)) == 1, "day events: hero event kind and day")
		var hero_event_id := String(hero_event.get("hero_id", ""))
		var hero := session._find_hero(hero_event_id)
		_check(not hero.is_empty(), "day events: hero event references party hero (%s)" % hero_event_id)
		_check(String(hero_event.get("text", "")).contains(String(hero.get("name", ""))), "day events: hero event names the hero")
		_check(String(hero_event.get("phase", "")) == "evening", "day events: day 1 is evening phase")
	_check(int(workshops.get("day", 0)) == 1, "day events: workshops report day 1")
	# История дня: сначала события работавших жителей, затем событие героя.
	var day_history: Array = session.get_hub_events_history()
	_check(day_history.size() == 5, "day events: history holds four work events and one hero event (%d)" % day_history.size())
	if day_history.size() == 5:
		_check(String((day_history[day_history.size() - 1] as Dictionary).get("kind", "")) == "hero", "day events: hero event closes the day in history")
		_check(String((day_history[0] as Dictionary).get("kind", "")) == "work", "day events: work events come first in history")
	# Детерминизм: две одинаковые сессии дают одинаковые события.
	var session_b := _new_unlocked_session()
	_add_assigned_resident(session_b, 201, "prof_cook")
	_add_assigned_resident(session_b, 202, "prof_blacksmith")
	_add_assigned_resident(session_b, 203, "prof_storyteller")
	_add_assigned_resident(session_b, 204, "prof_herbalist")
	var report_b: Dictionary = session_b.simulate_guild_cycle(1)
	_check(JSON.stringify((report_b.get("workshops", {}) as Dictionary).get("events", [])) == JSON.stringify(events), "day events: deterministic across identical sessions")
	_check(JSON.stringify((report_b.get("workshops", {}) as Dictionary).get("hero_events", [])) == JSON.stringify(hero_events), "day events: hero events deterministic")
	# События меняются от дня к дню (детерминированный выбор по дню).
	var first_day_ids := JSON.stringify(event_ids)
	var seen_combinations := {first_day_ids: true}
	for day in range(2, 7):
		var day_report: Dictionary = session.simulate_guild_cycle(1)
		var day_events: Array = (day_report.get("workshops", {}) as Dictionary).get("events", [])
		var day_ids := {}
		for raw_event in day_events:
			day_ids[String((raw_event as Dictionary).get("citizen_id", ""))] = String((raw_event as Dictionary).get("id", ""))
		seen_combinations[JSON.stringify(day_ids)] = true
	_check(seen_combinations.size() >= 3, "day events: events vary across days (%d combinations)" % seen_combinations.size())
	# Два дня за вызов: по событию на работника в день, герой — на каждый день.
	var multi_session := _new_unlocked_session()
	_add_assigned_resident(multi_session, 301, "prof_cook")
	_add_assigned_resident(multi_session, 302, "prof_blacksmith")
	var multi_report: Dictionary = multi_session.simulate_guild_cycle(2)
	var multi_workshops: Dictionary = multi_report.get("workshops", {})
	_check((multi_workshops.get("events", []) as Array).size() == 4, "day events: two cycles give four work events (%d)" % (multi_workshops.get("events", []) as Array).size())
	_check((multi_workshops.get("hero_events", []) as Array).size() == 2, "day events: two cycles give two hero events (%d)" % (multi_workshops.get("hero_events", []) as Array).size())
	# Без назначенных жителей события жителей пусты, но событие героя остаётся.
	var idle_session := _new_unlocked_session()
	idle_session.residents.append(_generate_resident(idle_session, 401, "prof_cook"))
	var idle_report: Dictionary = idle_session.simulate_guild_cycle(1)
	var idle_workshops: Dictionary = idle_report.get("workshops", {})
	_check(int(idle_workshops.get("worked", -1)) == 0 and (idle_workshops.get("events", []) as Array).is_empty(), "day events: idle residents give no work events")
	_check((idle_workshops.get("hero_events", []) as Array).size() == 1, "day events: hero event still happens on idle day")
	var formatter = CivilianFormatter.new()
	_check(formatter.format_workshops(idle_workshops).is_empty(), "day events: workshops formatter still empty for idle day")
	_check(formatter.format_day_events(idle_workshops).size() == 1, "day events: hero event formatted for idle day")
	# Пустой отряд: событий героев нет, ошибок нет.
	var no_heroes = GameSession.new("", MemorySaveRepository.new())
	no_heroes.heroes.clear()
	no_heroes.solo_start = false
	no_heroes.guild_time = 0
	no_heroes.gold = 100
	var no_hero_report: Dictionary = {}
	no_heroes._simulate_civilian_work(no_hero_report, 1)
	var no_hero_workshops: Dictionary = no_hero_report.get("workshops", {})
	_check(bool(no_hero_workshops.get("ok", false)) and (no_hero_workshops.get("hero_events", []) as Array).is_empty(), "day events: empty party produces no hero events")

# --- 6. История событий и совместимость сохранений ---------------------------

func _test_history_and_persistence() -> void:
	var session := _new_unlocked_session(SAVE_PATH)
	_add_assigned_resident(session, 501, "prof_cook")
	_add_assigned_resident(session, 502, "prof_merchant")
	_check(session.get_hub_events_history().is_empty(), "history: starts empty")
	session.simulate_guild_cycle(1)
	var history: Array = session.get_hub_events_history()
	_check(history.size() == 3, "history: two work events and one hero event (%d)" % history.size())
	var history_copy := session.get_hub_events_history()
	(history_copy[0] as Dictionary)["text"] = "changed"
	_check(String((session.get_hub_events_history()[0] as Dictionary).get("text", "")) != "changed", "history: copy is deep")
	# История ограничена кольцевым буфером.
	for _day in range(12):
		session.simulate_guild_cycle(1)
	var bounded_history: Array = session.get_hub_events_history()
	_check(bounded_history.size() == session.HUB_EVENTS_HISTORY_LIMIT, "history: bounded by limit (%d)" % bounded_history.size())
	var last_day := int((bounded_history[bounded_history.size() - 1] as Dictionary).get("day", 0))
	_check(last_day == session.guild_time, "history: last entry belongs to the last day (%d == %d)" % [last_day, session.guild_time])
	# Совместимость сохранения: новые поля не меняют схему и не пишутся в сейв.
	_check(session.save_progress(), "persistence: save succeeds")
	var saved: Dictionary = _load_json(SAVE_PATH)
	_check(int(saved.get("schema_version", 0)) == 3, "persistence: schema v3")
	_check(not saved.has("hub_events"), "persistence: no new save fields required")
	_check(not saved.has("schedule"), "persistence: schedule is not persisted")
	_check((saved.get("residents", []) as Array).size() == 2, "persistence: residents saved")
	# Загрузка сохранения: расписание и события восстанавливаются из guild_time и контента.
	var reloaded = GameSession.new(SAVE_PATH)
	reloaded.load_or_create()
	_check(reloaded.guild_time == session.guild_time, "persistence: guild_time restored")
	_check(reloaded.get_hub_events_history().is_empty(), "persistence: session history is not persisted")
	var reloaded_schedule: Dictionary = reloaded.get_hub_view().get("schedule", {})
	_check(not reloaded_schedule.is_empty() and (reloaded_schedule.get("actors", []) as Array).size() == reloaded.heroes.size() + 2, "persistence: schedule rebuilt after load (%d)" % (reloaded_schedule.get("actors", []) as Array).size())
	var after_load_report: Dictionary = reloaded.simulate_guild_cycle(1)
	var after_load_workshops: Dictionary = after_load_report.get("workshops", {})
	_check((after_load_workshops.get("events", []) as Array).size() == 2, "persistence: day events work after load")
	_check(reloaded.get_hub_events_history().size() == 3, "persistence: history starts collecting after load")
	# Старый сейв без жителей и без событий: события героев работают, жителей нет.
	_write_legacy_save(SAVE_PATH, 5000)
	var legacy = GameSession.new(SAVE_PATH)
	legacy.load_or_create()
	var legacy_report: Dictionary = legacy.simulate_guild_cycle(1)
	var legacy_workshops: Dictionary = legacy_report.get("workshops", {})
	_check(bool(legacy_workshops.get("ok", false)) and int(legacy_workshops.get("worked", -1)) == 0, "persistence: legacy save loads, no workers")
	_check((legacy_workshops.get("hero_events", []) as Array).size() == 1, "persistence: legacy save gets hero day event")
	_check((legacy_workshops.get("events", []) as Array).is_empty(), "persistence: legacy save has no work events")

# --- 7. Форматтеры -----------------------------------------------------------

func _test_formatters() -> void:
	var hub_formatter = HubFormatter.new()
	_check(hub_formatter.activity_label("works") == "работает", "formatter: works label")
	_check(hub_formatter.activity_label("rest") == "отдыхает", "formatter: rest label")
	_check(hub_formatter.activity_label("walk") == "гуляет", "formatter: walk label")
	_check(hub_formatter.activity_label("stay") == "задерживается", "formatter: stay label")
	_check(hub_formatter.activity_label("wait") == "ждёт назначения", "formatter: wait label")
	_check(hub_formatter.activity_label("unknown") == "на месте", "formatter: unknown activity fallback")
	var schedule := {
		"phase": "day",
		"actors": [
			{"kind": "citizen", "id": "civ_1", "name": "Ира", "profession_name": "Повар", "activity": "works", "location_id": "hub_kitchen"},
			{"kind": "hero", "id": "h001", "name": "Кай", "class": "Воин", "activity": "rest", "location_id": "hub_kitchen"},
			{"kind": "citizen", "id": "civ_2", "name": "Ян", "profession_name": "Кузнец", "activity": "works", "location_id": "hub_forge"},
			{"kind": "citizen", "id": "civ_1", "name": "Ира", "profession_name": "Повар", "activity": "works", "location_id": "hub_kitchen"}
		]
	}
	var present := hub_formatter.format_present_actors(schedule, "hub_kitchen")
	_check(present == "Сейчас здесь: Ира (Повар, работает), Кай (Воин, отдыхает).", "formatter: present actors line (%s)" % present)
	_check(hub_formatter.format_present_actors(schedule, "hub_tavern") == "", "formatter: empty present line for idle location")
	_check(hub_formatter.format_present_actors(schedule, "") == "", "formatter: empty location id gives empty line")
	_check(hub_formatter.format_present_actors({}, "hub_kitchen") == "", "formatter: empty schedule gives empty line")
	_check(hub_formatter.format_present_actors({"actors": "bad"}, "hub_kitchen") == "", "formatter: malformed actors give empty line")
	_check(hub_formatter.format_present_actors(schedule, "hub_kitchen", 1) == "Сейчас здесь: Ира (Повар, работает).", "formatter: present actors limit")
	var formatter = CivilianFormatter.new()
	var workshops := {
		"ok": true,
		"worked": 1,
		"events": [
			{"kind": "work", "citizen_id": "civ_1", "name": "Ира", "profession_name": "Повар", "text": "Повар приготовил суп: Ира помешивает котёл."}
		],
		"hero_events": [
			{"kind": "hero", "hero_id": "h001", "hero_name": "Кай", "text": "Кай отдыхает у очага."}
		]
	}
	var day_lines: Array[String] = formatter.format_day_events(workshops)
	_check(day_lines.size() == 2, "formatter: day events lines (%d)" % day_lines.size())
	if day_lines.size() == 2:
		_check(day_lines[0] == "Ира (Повар): Повар приготовил суп: Ира помешивает котёл.", "formatter: work event line (%s)" % day_lines[0])
		_check(day_lines[1] == "Кай: Кай отдыхает у очага.", "formatter: hero event line (%s)" % day_lines[1])
	_check(formatter.format_day_events({"ok": false, "worked": 1, "events": [{"text": "x"}]}).is_empty(), "formatter: failed report gives no day event lines")
	_check(formatter.format_day_events({}).is_empty(), "formatter: empty report gives no day event lines")
	_check(formatter.format_day_events({"ok": true, "events": "bad", "hero_events": 7}).is_empty(), "formatter: malformed lists give no lines")
	# BBCode-экранирование имён и текстов из сохранения.
	var evil := {"ok": true, "worked": 1, "events": [{"name": "[color=red]Ира", "profession_name": "[b]Повар", "text": "[i]суп[/i]"}]}
	var escaped: Array[String] = formatter.format_day_events(evil)
	_check(escaped.size() == 1 and escaped[0].contains("[lb]color=red]") and escaped[0].contains("[lb]b]") and escaped[0].contains("[lb]i]суп"), "formatter: escapes BBCode in day event lines (%s)" % str(escaped))
	_check(not escaped[0].contains("[color=red]"), "formatter: raw BBCode tag not present")
	# Ограничение числа строк.
	var many_events: Array = []
	for index in range(20):
		many_events.append({"name": "Житель %d" % index, "profession_name": "Повар", "text": "Строка %d." % index})
	var capped: Array[String] = formatter.format_day_events({"ok": true, "worked": 20, "events": many_events})
	_check(capped.size() == CivilianFormatter.MAX_DAY_EVENT_LINES, "formatter: day event lines capped (%d)" % capped.size())
	# Длинный список событий жителей не вытесняет события героев.
	var mixed_events: Array = []
	for index in range(12):
		mixed_events.append({"name": "Житель %d" % index, "profession_name": "Повар", "text": "Строка %d." % index})
	var mixed_heroes: Array = [
		{"hero_name": "Кай", "text": "Кай отдыхает у очага."},
		{"hero_name": "Лира", "text": "Лира точит клинок."}
	]
	var reserved_lines: Array[String] = formatter.format_day_events({"ok": true, "worked": 12, "events": mixed_events, "hero_events": mixed_heroes})
	_check(reserved_lines.size() == CivilianFormatter.MAX_DAY_EVENT_LINES, "formatter: day event lines capped with hero events (%d)" % reserved_lines.size())
	_check(reserved_lines.size() >= 2 and reserved_lines[reserved_lines.size() - 1].begins_with("Лира:") and reserved_lines[reserved_lines.size() - 2].begins_with("Кай:"), "formatter: hero events keep their reserved lines (%s)" % str(reserved_lines))
	_check(not reserved_lines.is_empty() and reserved_lines[0].begins_with("Житель 0 (Повар):"), "formatter: worker events still come first (%s)" % (reserved_lines[0] if not reserved_lines.is_empty() else ""))

# --- 8. HubLobby: расписание, реплики, движение ------------------------------

func _lobby_session() -> GameSession:
	var session := _new_unlocked_session()
	_add_assigned_resident(session, 601, "prof_cook")
	_add_assigned_resident(session, 602, "prof_blacksmith")
	_add_assigned_resident(session, 603, "prof_storyteller")
	_add_assigned_resident(session, 604, "prof_merchant")
	session.guild_time = 0
	return session

func _test_lobby_schedule_and_bubbles() -> void:
	var session := _lobby_session()
	var lobby = HubLobby.new()
	lobby.size = Vector2(1180, 230)
	lobby.set_hub_view(session.get_hub_view())
	_check(lobby.actors().size() == session.heroes.size() + 4, "lobby: actors parsed (%d)" % lobby.actors().size())
	_check(lobby.schedule_phase() == "day" and lobby.schedule_time() == 0, "lobby: schedule phase and time exposed")
	var actor_keys := {}
	for raw_actor in lobby.actors():
		var actor: Dictionary = raw_actor
		actor_keys[String(actor.get("key", ""))] = true
		_check(String(actor.get("key", "")).contains("|"), "lobby: actor key has kind and id")
	_check(actor_keys.size() == lobby.actors().size(), "lobby: actor keys unique")
	# Актёры закрытых и неизвестных точек отбрасываются, даже если пришли во view.
	var locked_lobby = HubLobby.new()
	locked_lobby.size = Vector2(800, 200)
	locked_lobby.set_hub_view({
		"locations": [
			{"id": "hub_tavern", "name": "Таверна", "action": "tavern", "anchor_x": 0.5, "anchor_y": 0.5},
			{"id": "hub_kitchen", "name": "Кухня", "action": "craft", "anchor_x": 0.2, "anchor_y": 0.5, "locked": true}
		],
		"schedule": {
			"phase": "day",
			"guild_time": 0,
			"actors": [
				{"kind": "citizen", "id": "civ_locked", "name": "Закрытая", "profession_name": "Повар", "location_id": "hub_kitchen"},
				{"kind": "hero", "id": "h_nowhere", "name": "Пропавший", "location_id": "hub_nowhere"},
				{"kind": "hero", "id": "h_ok", "name": "На месте", "location_id": "hub_tavern"}
			]
		}
	})
	_check(locked_lobby.actors().size() == 1 and String((locked_lobby.actors()[0] as Dictionary).get("id", "")) == "h_ok", "lobby: actors at locked or unknown locations dropped (%d)" % locked_lobby.actors().size())
	locked_lobby.free()
	# Раскладка: у каждого актёра есть слот в границах сцены.
	var slot_positions: Dictionary = lobby.actor_slot_positions()
	_check(slot_positions.size() >= 4, "lobby: actor slots laid out (%d)" % slot_positions.size())
	var rect := Rect2(Vector2.ZERO, lobby.size)
	for key in slot_positions.keys():
		var feet: Vector2 = slot_positions[key]
		_check(rect.has_point(feet), "lobby: actor slot %s inside scene" % String(key))
	var cook_actor_id := ""
	for raw_actor in lobby.actors():
		var actor: Dictionary = raw_actor
		if String(actor.get("kind", "")) == "citizen" and String(actor.get("profession_name", "")) == "Повар":
			cook_actor_id = String(actor.get("id", ""))
	var cook_key := "citizen|" + cook_actor_id
	_check(slot_positions.has(cook_key), "lobby: cook has a slot at kitchen during day")
	# Реплика по выбору точки: пузырь с именем, профессией и настроением.
	lobby.set_selected("hub_kitchen")
	var bubbles: Array = lobby.active_bubbles()
	_check(bubbles.size() == 1, "lobby: selecting location shows a bubble (%d)" % bubbles.size())
	if bubbles.size() == 1:
		var bubble: Dictionary = bubbles[0]
		_check(String(bubble.get("key", "")) == cook_key, "lobby: bubble belongs to the resident of the selected point")
		var header := String(bubble.get("header", ""))
		_check(header.contains("Повар") and header.contains("настроение:"), "lobby: bubble header has profession and mood (%s)" % header)
		_check(not String(bubble.get("text", "")).is_empty(), "lobby: bubble has text")
		_check(float(bubble.get("remaining", 0.0)) > 0.0, "lobby: bubble has lifetime")
	_check(lobby.has_active_bubble(cook_actor_id), "lobby: bubble found by actor id")
	# Переключение выбора: пузырь переезжает на жителя новой точки (без накопления).
	lobby.set_selected("hub_merchant")
	var merchant_bubbles: Array = lobby.active_bubbles()
	_check(merchant_bubbles.size() == 2, "lobby: second location adds its bubble (%d)" % merchant_bubbles.size())
	_check(String((merchant_bubbles[merchant_bubbles.size() - 1] as Dictionary).get("header", "")).contains("Торговец"), "lobby: merchant bubble header (%s)" % String((merchant_bubbles[merchant_bubbles.size() - 1] as Dictionary).get("header", "")))
	# Повторный выбор того же актёра заменяет пузырь, а не добавляет новый.
	lobby.show_actor_bubble(cook_actor_id)
	_check(lobby.active_bubbles().size() == 2, "lobby: same actor replaces own bubble (%d)" % lobby.active_bubbles().size())
	# Клик по жителю (мимо маркеров) показывает его реплику и не меняет точку.
	lobby.clear_bubbles()
	var cook_position: Vector2 = slot_positions[cook_key]
	_check(lobby.actor_at(Vector2(cook_position.x, cook_position.y - 5.0)) == cook_key, "lobby: actor_at finds the cook sprite")
	_check(lobby.actor_at(Vector2(1, 1)) == "", "lobby: actor_at misses empty corner")
	_check(lobby.select_at(Vector2(cook_position.x, cook_position.y - 5.0)) == "", "lobby: click on actor does not select a location")
	_check(lobby.active_bubbles().size() == 1 and String((lobby.active_bubbles()[0] as Dictionary).get("key", "")) == cook_key, "lobby: click on actor shows its bubble")
	# Не более MAX_BUBBLES одновременно.
	for location_id in ["hub_forge", "hub_tavern", "hub_kitchen", "hub_merchant", "hub_forge", "hub_tavern"]:
		lobby.show_location_bubble(location_id)
	_check(lobby.active_bubbles().size() <= HubLobby.MAX_BUBBLES, "lobby: bubbles capped at MAX_BUBBLES (%d)" % lobby.active_bubbles().size())
	# Затухание по времени: пузыри исчезают, процесс не блокируется.
	lobby.clear_bubbles()
	lobby.show_location_bubble("hub_kitchen", 2.0)
	_check(lobby.active_bubbles().size() == 1, "lobby: new bubble after clear")
	lobby.advance_idle(1.0)
	_check(lobby.active_bubbles().size() == 1, "lobby: bubble still active before ttl")
	lobby.advance_idle(1.5)
	_check(lobby.active_bubbles().is_empty(), "lobby: bubble expires after ttl (%d)" % lobby.active_bubbles().size())
	lobby.advance_idle(-5.0)
	lobby.advance_idle(0.0)
	lobby.advance_idle(NAN)
	_check(lobby.active_bubbles().is_empty(), "lobby: invalid delta does not create bubbles")
	# События «Дня гильдии» показываются пузырями; лишние отбрасываются.
	var day_report: Dictionary = session.simulate_guild_cycle(1)
	var workshops: Dictionary = day_report.get("workshops", {})
	var shown: int = lobby.show_bubbles((workshops.get("events", []) as Array) + (workshops.get("hero_events", []) as Array))
	_check(shown >= 1 and shown <= HubLobby.MAX_BUBBLES, "lobby: day events shown as bubbles (%d)" % shown)
	var event_bubbles: Array = lobby.active_bubbles()
	_check(not event_bubbles.is_empty(), "lobby: event bubbles active")
	var has_work_bubble := false
	for raw_bubble in event_bubbles:
		if String((raw_bubble as Dictionary).get("key", "")).begins_with("citizen|"):
			has_work_bubble = true
	_check(has_work_bubble, "lobby: work event bubbles use citizen keys")
	_check(lobby.show_bubbles([{"kind": "work", "citizen_id": "", "text": "x"}, {"kind": "hero", "hero_id": "", "text": "y"}, "bad"]) == 0, "lobby: malformed events ignored")
	# Пузыри неплохих событий без актёра не создаются.
	_check(lobby.show_bubble_for_key("", "текст") == false, "lobby: empty key rejected")
	_check(lobby.show_bubble_for_key("citizen|zzz", "   ") == false, "lobby: empty text rejected")
	_check(lobby.show_bubble_for_key("citizen|unknown_actor", "Текст") == false, "lobby: bubble for unknown actor rejected")
	_check(lobby.show_bubbles([{"kind": "work", "citizen_id": "civ_ghost", "text": "Привет"}]) == 0, "lobby: events for unknown actors produce no bubbles")
	# Метаданные актёров сохраняются и при нехватке слотов (лимит мест на точке —
	# только размещение): пузырь такого актёра всё равно с именем и профессией.
	var crowded_actors: Array = []
	for index in range(9):
		crowded_actors.append({
			"kind": "citizen", "id": "civ_crowd%d" % index, "name": "Житель %d" % index,
			"profession_id": "prof_cook", "profession_name": "Повар", "rarity": "N",
			"location_id": "hub_kitchen", "activity": "works", "quote": "Суп готов.", "mood": 80
		})
	var crowded_lobby = HubLobby.new()
	crowded_lobby.size = Vector2(760, 140)
	crowded_lobby.set_hub_view({
		"locations": _hub_locations,
		"schedule": {"phase": "day", "guild_time": 0, "actors": crowded_actors}
	})
	_check(crowded_lobby.actors().size() == 9, "lobby: crowded location keeps all actor metadata (%d)" % crowded_lobby.actors().size())
	_check(not crowded_lobby.actor_slot_positions().is_empty() and crowded_lobby.actor_slot_positions().size() <= 9, "lobby: crowded location places only fitting actors (%d)" % crowded_lobby.actor_slot_positions().size())
	var last_crowd_key := "citizen|civ_crowd8"
	_check(crowded_lobby.show_actor_bubble("civ_crowd8"), "lobby: bubble allowed for actor without a slot")
	var crowd_bubbles: Array = crowded_lobby.active_bubbles()
	_check(crowd_bubbles.size() == 1 and String((crowd_bubbles[0] as Dictionary).get("header", "")).contains("Житель 8"), "lobby: unplaced actor bubble keeps name (%s)" % (String((crowd_bubbles[0] as Dictionary).get("header", "")) if not crowd_bubbles.is_empty() else ""))
	_check(not crowd_bubbles.is_empty() and String((crowd_bubbles[0] as Dictionary).get("header", "")).contains("Повар") and String((crowd_bubbles[0] as Dictionary).get("header", "")).contains("настроение:"), "lobby: unplaced actor bubble keeps profession and mood")
	_check(not crowd_bubbles.is_empty() and String((crowd_bubbles[0] as Dictionary).get("key", "")) == last_crowd_key, "lobby: unplaced actor bubble key")
	crowded_lobby.free()
	# Атмосферное свечение: только доступные точки, закрытые не светятся.
	_check(lobby.ambient_glow_ids() == ["hub_summon_circle", "hub_tavern", "hub_forge"], "lobby: ambient glow covers summon circle, tavern and forge (%s)" % str(lobby.ambient_glow_ids()))
	var solo_session = GameSession.new("", MemorySaveRepository.new())
	solo_session.new_game_seed = 424242
	solo_session.load_or_create()
	var solo_lobby = HubLobby.new()
	solo_lobby.size = Vector2(760, 140)
	solo_lobby.set_hub_view(solo_session.get_hub_view())
	_check(solo_lobby.ambient_glow_ids() == ["hub_tavern"], "lobby: locked points have no ambient glow (%s)" % str(solo_lobby.ambient_glow_ids()))
	solo_lobby.free()
	# Длинный заголовок пузыря подрезается по ширине (как подписи).
	var fallback_font: Font = ThemeDB.fallback_font
	if fallback_font != null:
		var long_header := "Очень-длинное-имя-жителя-из-сохранения · Травник · настроение: восторженное"
		var fitted := HubLobby._fit_label(fallback_font, long_header, 120.0, 8)
		_check(fitted.length() < long_header.length() and fitted.ends_with("…"), "lobby: long bubble header is trimmed (%s)" % fitted)
		_check(fallback_font.get_string_size(fitted, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x <= 120.0, "lobby: trimmed bubble header fits its width")
	lobby.free()

func _test_lobby_actor_layout() -> void:
	var session := _lobby_session()
	var wide_view: Dictionary = session.get_hub_view()
	var lobby = HubLobby.new()
	lobby.size = Vector2(1180, 230)
	lobby.set_hub_view(wide_view)
	# Первый кадр анимации фиксирует стартовые позиции на дневных слотах.
	lobby.advance_idle(0.016)
	var day_slots: Dictionary = lobby.actor_slot_positions()
	_check(day_slots.size() >= 4, "lobby movement: day slots placed (%d)" % day_slots.size())
	var keys_before := day_slots.keys()
	# Слоты детерминированы.
	var lobby_repeat = HubLobby.new()
	lobby_repeat.size = Vector2(1180, 230)
	lobby_repeat.set_hub_view(session.get_hub_view())
	_check(JSON.stringify(lobby_repeat.actor_slot_positions()) == JSON.stringify(day_slots), "lobby movement: slot layout deterministic")
	lobby_repeat.free()
	# Смена фазы: часть актёров меняет точку, значит и целевой слот.
	session.guild_time = 1
	var evening_view: Dictionary = session.get_hub_view()
	lobby.set_hub_view(evening_view)
	var evening_slots: Dictionary = lobby.actor_slot_positions()
	var moved_keys: Array = []
	for key in keys_before:
		if not evening_slots.has(key):
			continue
		if (evening_slots[key] as Vector2).distance_to(day_slots[key] as Vector2) > 1.0:
			moved_keys.append(key)
	_check(moved_keys.size() >= 2, "lobby movement: evening changes targets for several actors (%d)" % moved_keys.size())
	if not moved_keys.is_empty():
		var moved_key := String(moved_keys[0])
		var old_position: Vector2 = day_slots[moved_key]
		var target: Vector2 = evening_slots[moved_key]
		# До первого кадра анимации позиция ещё прежняя; затем плавно движется к цели.
		var start_position: Vector2 = lobby.actor_feet(moved_key)
		_check(start_position.distance_to(old_position) < 0.5, "lobby movement: starts from previous position (%.1f)" % start_position.distance_to(old_position))
		lobby.advance_idle(0.05)
		var after_one: Vector2 = lobby.actor_feet(moved_key)
		_check(after_one.distance_to(target) < start_position.distance_to(target), "lobby movement: one frame moves toward target")
		_check(after_one.distance_to(start_position) > 0.05, "lobby movement: position actually changes")
		var previous_distance: float = after_one.distance_to(target)
		for _step in range(120):
			lobby.advance_idle(0.05)
		var settled: Vector2 = lobby.actor_feet(moved_key)
		_check(settled.distance_to(target) <= previous_distance, "lobby movement: interpolation never diverges")
		_check(settled.distance_to(target) < 0.6, "lobby movement: settles at target (%.2f)" % settled.distance_to(target))
		var wide_rect := Rect2(Vector2.ZERO, lobby.size)
		_check(wide_rect.has_point(settled), "lobby movement: settled position inside scene")
	# Активный процесс включается при наличии актёров/пузырей и уважает выключение.
	_check(lobby.is_processing(), "lobby movement: processing enabled with actors")
	lobby.set_idle_animation_enabled(false)
	_check(not lobby.is_processing(), "lobby movement: processing disabled by flag")
	lobby.set_idle_animation_enabled(true)
	_check(lobby.is_processing(), "lobby movement: processing back on")
	lobby.clear_bubbles()
	lobby.free()
	# Пустая сцена без граждан, актёров и пузырей не крутит процесс.
	var empty_lobby = HubLobby.new()
	empty_lobby.size = Vector2(800, 140)
	empty_lobby.set_hub_view({"locations": [{"id": "hub_tavern", "name": "Таверна", "action": "tavern", "anchor_x": 0.5, "anchor_y": 0.5}]})
	_check(not empty_lobby.is_processing(), "lobby movement: no processing without actors or citizens")
	empty_lobby.free()
	# Чистая функция слотов актёров: границы, отсутствие наездов, детерминизм.
	var markers_wide := HubLobby.layout_markers(Rect2(Vector2.ZERO, Vector2(1180, 230)), _hub_locations)
	var markers_compact := HubLobby.layout_markers(Rect2(Vector2.ZERO, Vector2(760, 140)), _hub_locations)
	for raw_rect in [[Rect2(Vector2.ZERO, Vector2(1180, 230)), markers_wide, "wide"], [Rect2(Vector2.ZERO, Vector2(760, 140)), markers_compact, "compact"]]:
		var rect: Rect2 = raw_rect[0]
		var markers: Dictionary = raw_rect[1]
		var label := String(raw_rect[2])
		var slots_kitchen: Array[Dictionary] = HubLobby.layout_actor_slots(rect, markers, "hub_kitchen", 3)
		_check(slots_kitchen.size() >= 1, "lobby layout %s: at least one actor slot at kitchen (%d)" % [label, slots_kitchen.size()])
		var placed_feet: Array = []
		for raw_slot in slots_kitchen:
			var slot: Dictionary = raw_slot
			var feet: Vector2 = slot["feet"]
			var sprite_size: Vector2 = slot["sprite_size"]
			_check(rect.has_point(feet), "lobby layout %s: actor feet inside rect" % label)
			_check(feet.y - sprite_size.y >= rect.position.y + 1.0, "lobby layout %s: actor sprite top inside rect" % label)
			_check(feet.x - sprite_size.x * 0.5 >= rect.position.x and feet.x + sprite_size.x * 0.5 <= rect.end.x, "lobby layout %s: actor sprite horizontally inside" % label)
			for marker_id in markers.keys():
				if String(marker_id) == "hub_kitchen":
					continue
				var marker: Dictionary = markers[marker_id]
				_check(feet.distance_to(marker["center"] as Vector2) >= float(marker["radius"]) + 3.9, "lobby layout %s: actor slot does not cover other marker %s" % [label, String(marker_id)])
			for placed in placed_feet:
				_check(feet.distance_to(placed as Vector2) >= sprite_size.x * 0.74, "lobby layout %s: actor slots do not overlap each other" % label)
			placed_feet.append(feet)
		_check(JSON.stringify(HubLobby.layout_actor_slots(rect, markers, "hub_kitchen", 3)) == JSON.stringify(slots_kitchen), "lobby layout %s: actor slots deterministic" % label)
		_check(HubLobby.layout_actor_slots(rect, markers, "hub_unknown", 3).is_empty(), "lobby layout %s: unknown location gives no slots" % label)
		_check(HubLobby.layout_actor_slots(rect, markers, "hub_kitchen", 0).is_empty(), "lobby layout %s: zero count gives no slots" % label)
		_check(HubLobby.layout_actor_slots(Rect2(), markers, "hub_kitchen", 3).is_empty(), "lobby layout %s: zero rect gives no slots" % label)
	# Компактная сцена: актёры не выходят за границы даже при 6 актёрах на точке.
	var compact_slots: Array[Dictionary] = HubLobby.layout_actor_slots(Rect2(Vector2.ZERO, Vector2(760, 140)), markers_compact, "hub_tavern", 6)
	for raw_slot in compact_slots:
		var compact_feet: Vector2 = (raw_slot as Dictionary)["feet"]
		_check(Rect2(Vector2.ZERO, Vector2(760, 140)).has_point(compact_feet), "lobby layout compact: tavern slot inside scene")
	# Пузыри: прямоугольник всегда внутри сцены, при нехватке места сверху — вниз.
	var bubble_scene := Rect2(Vector2.ZERO, Vector2(760, 140))
	var top_bubble := HubLobby.bubble_rect(bubble_scene, Vector2(380, 12), Vector2(160, 40))
	_check(bubble_scene.encloses(top_bubble), "lobby bubble: rect inside scene near top edge (%s)" % str(top_bubble))
	_check(top_bubble.position.y >= 2.0, "lobby bubble: top edge keeps margin (%.1f)" % top_bubble.position.y)
	var corner_bubble := HubLobby.bubble_rect(bubble_scene, Vector2(2, 138), Vector2(160, 40))
	_check(bubble_scene.encloses(corner_bubble), "lobby bubble: rect inside scene near corner (%s)" % str(corner_bubble))
	var huge_bubble := HubLobby.bubble_rect(bubble_scene, Vector2(380, 70), Vector2(2000, 2000))
	_check(bubble_scene.encloses(huge_bubble), "lobby bubble: oversized bubble clamped to scene (%s)" % str(huge_bubble))
	_check(HubLobby.bubble_rect(bubble_scene, Vector2(380, 70), Vector2.ZERO) == Rect2(), "lobby bubble: zero size gives empty rect")
	_check(HubLobby.bubble_rect(Rect2(), Vector2(380, 70), Vector2(100, 30)) == Rect2(), "lobby bubble: zero scene gives empty rect")
	_check(HubLobby.mood_label(0) == "подавленное" and HubLobby.mood_label(30) == "тревожное" and HubLobby.mood_label(50) == "ровное" and HubLobby.mood_label(75) == "бодрое" and HubLobby.mood_label(100) == "восторженное", "lobby bubble: mood labels")
	_check(HubLobby.mood_label(-50) == "подавленное" and HubLobby.mood_label(500) == "восторженное", "lobby bubble: mood label clamped")
	_check(HubLobby.actor_key("citizen", "civ_1") == "citizen|civ_1" and HubLobby.actor_key("", "x") == "" and HubLobby.actor_key("hero", " ") == "", "lobby bubble: actor_key helper")

# --- 9. Границы слоёв --------------------------------------------------------

func _test_layer_boundaries() -> void:
	var loader_source := FileAccess.get_file_as_string("res://scripts/infrastructure/hub_events_loader.gd")
	_check(not loader_source.is_empty(), "boundary: hub_events_loader.gd readable")
	for forbidden in ["GameSession", "SaveManager", "save_manager", "Node", "Control", "Button", "GameView", "HubLobby", "RandomNumberGenerator", "Time.", "randi", "randf"]:
		_check(not loader_source.contains(forbidden), "boundary: hub_events_loader.gd has no game/UI logic (%s)" % forbidden)
	_check(loader_source.contains("FileAccess") and loader_source.contains("last_error"), "boundary: hub_events_loader.gd validates content and reports errors")
	var service_source := FileAccess.get_file_as_string("res://scripts/domain/hub/hub_service.gd")
	for forbidden in ["FileAccess", "DirAccess", "preload(", "Node", "Control", "InputAdapter", "HubFormatter",
		"GameSession", "SaveManager", "save_manager", "RandomNumberGenerator", "Time.", "randi", "randf",
		"scripts/application/", "scripts/presentation/", "scripts/core/", "res://tools/", "res://tests/"]:
		_check(not service_source.contains(forbidden), "boundary: hub_service.gd stays pure domain (%s)" % forbidden)
	_check(service_source.contains("func citizen_schedule") and service_source.contains("func hero_schedule") and service_source.contains("func day_phase"), "boundary: hub_service.gd exposes schedule API")
	var lobby_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/hub_lobby.gd")
	for forbidden in [
		"FileAccess", "DirAccess", "Image.load_from_file", "ImageTexture.create_from_image",
		"GameSession", "SaveManager", "save_manager", "battle_manager", "BattleManager", "HubFormatter",
		"scripts/application/", "scripts/infrastructure/", "scripts/combat/", "scripts/core/",
		"res://tools/", "res://tests/", "RandomNumberGenerator", "Time.", "randi", "randf"
	]:
		_check(not lobby_source.contains(forbidden), "boundary: hub_lobby.gd stays pure presentation (%s)" % forbidden)
	_check(lobby_source.contains("layout_actor_slots") and lobby_source.contains("bubble_rect") and lobby_source.contains("show_bubbles"), "boundary: hub_lobby.gd exposes live lobby API")
	# Доменный сервис не зависит от загрузчика событий и наоборот.
	_check(not service_source.contains("hub_events"), "boundary: hub_service.gd does not depend on hub events content")
	var session_source := FileAccess.get_file_as_string("res://scripts/application/game_session.gd")
	_check(session_source.contains("HubEventsLoader") and session_source.contains("func _build_hub_schedule"), "boundary: game_session wires hub events and schedule")
	_check(not session_source.contains("HubLobby"), "boundary: game_session does not touch UI lobby")

# --- 10. UI smoke ------------------------------------------------------------

func _spawn_game(save_path: String, viewport_size: Vector2i = Vector2i.ZERO) -> Dictionary:
	var scene: PackedScene = load("res://scenes/main.tscn")
	if scene == null:
		return {}
	if viewport_size == Vector2i.ZERO:
		var game = scene.instantiate()
		game.save_manager.save_path = save_path
		game.start_in_lobby = false
		# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
		game.start_tutorial_on_new_game = false
		game.upgrade_legacy_save_on_start = false
		root.add_child(game)
		return {"game": game, "viewport": null}
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var game_in_viewport = scene.instantiate()
	game_in_viewport.save_manager.save_path = save_path
	game_in_viewport.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game_in_viewport.start_tutorial_on_new_game = false
	game_in_viewport.upgrade_legacy_save_on_start = false
	viewport.add_child(game_in_viewport)
	return {"game": game_in_viewport, "viewport": viewport}

func _add_ui_residents(game) -> Dictionary:
	var session = game.session
	var cook := _generate_resident(session, 9101, "prof_cook")
	var storyteller := _generate_resident(session, 9102, "prof_storyteller")
	session.residents.append(cook)
	session.residents.append(storyteller)
	session.assign_resident(String(cook.get("id", "")), "")
	session.assign_resident(String(storyteller.get("id", "")), "")
	game.gold = 5000
	game._refresh_ui()
	return {"cook": cook, "storyteller": storyteller}

func _test_ui_wide() -> void:
	_cleanup()
	_check(_write_legacy_save(UI_PATH, 5000), "ui wide: legacy save written")
	var spawned := _spawn_game(UI_PATH)
	if spawned.is_empty():
		_check(false, "ui wide: main scene loads")
		return
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	var residents := _add_ui_residents(game)
	await process_frame
	game._open_hub()
	await process_frame
	_check(view.is_hub_visible(), "ui wide: hub opens")
	_check(view.hub_lobby.actors().size() >= 7, "ui wide: lobby has scheduled actors (%d)" % view.hub_lobby.actors().size())
	game._select_hub_location("hub_kitchen", false)
	await process_frame
	_check(view.hub_residents_label.text.contains("Сейчас здесь:"), "ui wide: kitchen panel lists present actors (%s)" % view.hub_residents_label.text)
	_check(view.hub_residents_label.text.contains(String(residents["cook"].get("name", ""))), "ui wide: kitchen panel names the cook")
	_check(view.hub_lobby.active_bubbles().size() >= 1, "ui wide: selecting kitchen shows resident bubble")
	var bubble_keys: Array = []
	for raw_bubble in view.hub_lobby.active_bubbles():
		bubble_keys.append(String((raw_bubble as Dictionary).get("key", "")))
	_check(bubble_keys.has("citizen|" + String(residents["cook"].get("id", ""))), "ui wide: bubble belongs to the cook (%s)" % str(bubble_keys))
	# День гильдии из хаба: события жителей попадают в журнал и пузыри.
	game._select_hub_location("hub_tavern", false)
	await process_frame
	view.clear_hub_log()
	game._on_guild_day()
	await process_frame
	var hub_log_text: String = view.hub_log.get_parsed_text()
	var history: Array = game.session.get_hub_events_history()
	_check(history.size() >= 2, "ui wide: guild day records hub events history (%d)" % history.size())
	var logged_event := false
	for raw_event in history:
		var event_text := String((raw_event as Dictionary).get("text", ""))
		if not event_text.is_empty() and hub_log_text.contains(event_text):
			logged_event = true
			break
	_check(logged_event, "ui wide: guild day event text logged into hub log")
	_check(view.hub_lobby.active_bubbles().size() >= 1, "ui wide: guild day shows event bubbles (%d)" % view.hub_lobby.active_bubbles().size())
	# Смена фазы после дня: расписание пересчитано на новый день.
	_check(game.session.guild_time == 1 and view.hub_lobby.schedule_time() == 1, "ui wide: lobby schedule time follows guild day (%d)" % view.hub_lobby.schedule_time())
	game._close_hub()
	await process_frame
	_check(not view.is_hub_visible(), "ui wide: hub closes")
	_check(view.hub_lobby.active_bubbles().is_empty(), "ui wide: closing hub clears bubbles (%d)" % view.hub_lobby.active_bubbles().size())
	# Пузыри затухают по времени, пока хаб открыт; повторное открытие — без
	# устаревших реплик прошлого визита.
	game._open_hub()
	await process_frame
	_check(view.hub_lobby.active_bubbles().is_empty(), "ui wide: reopening hub has no stale bubbles (%d)" % view.hub_lobby.active_bubbles().size())
	_check(view.hub_lobby.show_location_bubble("hub_tavern"), "ui wide: bubble shown on reopen for inhabited tavern")
	_check(view.hub_lobby.active_bubbles().size() >= 1, "ui wide: tavern bubble active on reopen")
	view.hub_lobby.advance_idle(HubLobby.BUBBLE_TTL + 1.0)
	_check(view.hub_lobby.active_bubbles().is_empty(), "ui wide: bubbles expire after ttl")
	game._close_hub()
	game.queue_free()
	await process_frame
	await process_frame

func _test_ui_compact() -> void:
	_cleanup()
	_check(_write_legacy_save(UI_COMPACT_PATH, 5000), "ui compact: legacy save written")
	var spawned := _spawn_game(UI_COMPACT_PATH, Vector2i(800, 450))
	if spawned.is_empty():
		_check(false, "ui compact: main scene loads")
		return
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	_check(game.layout_mode() == "compact", "ui compact: compact layout (%s)" % game.layout_mode())
	var residents := _add_ui_residents(game)
	await process_frame
	game._open_hub()
	await process_frame
	_check(view.is_hub_visible(), "ui compact: hub opens")
	_check(view.hub_lobby.size.y >= 96.0, "ui compact: lobby usable height (%.1f)" % view.hub_lobby.size.y)
	_check(view.hub_lobby.actors().size() >= 7, "ui compact: lobby has scheduled actors (%d)" % view.hub_lobby.actors().size())
	var slot_positions: Dictionary = view.hub_lobby.actor_slot_positions()
	var lobby_rect := Rect2(Vector2.ZERO, view.hub_lobby.size)
	for key in slot_positions.keys():
		_check(lobby_rect.has_point(slot_positions[key] as Vector2), "ui compact: actor slot %s inside lobby" % String(key))
	game._select_hub_location("hub_kitchen", false)
	await process_frame
	_check(view.hub_lobby.active_bubbles().size() >= 1, "ui compact: selecting kitchen shows bubble")
	var bubble_keys: Array = []
	for raw_bubble in view.hub_lobby.active_bubbles():
		bubble_keys.append(String((raw_bubble as Dictionary).get("key", "")))
	_check(bubble_keys.has("citizen|" + String(residents["cook"].get("id", ""))), "ui compact: cook bubble shown (%s)" % str(bubble_keys))
	var compact_bubbles: Array = view.hub_lobby.active_bubbles()
	if not compact_bubbles.is_empty():
		var header := String((compact_bubbles[compact_bubbles.size() - 1] as Dictionary).get("header", ""))
		_check(header.contains("Повар") and header.contains("настроение:"), "ui compact: bubble header readable (%s)" % header)
	var bubble_rect := HubLobby.bubble_rect(lobby_rect, Vector2(lobby_rect.size.x * 0.5, lobby_rect.size.y * 0.5), Vector2(120, 34))
	_check(lobby_rect.encloses(bubble_rect), "ui compact: bubble rect fits lobby scene (%s)" % str(bubble_rect))
	_check(view.hub_lobby.marker_rect("hub_kitchen").size.x >= 56.0, "ui compact: touch target kept (%.1f)" % view.hub_lobby.marker_rect("hub_kitchen").size.x)
	view.hub_lobby.advance_idle(0.25)
	_check(view.hub_lobby.idle_time() > 0.0, "ui compact: idle animation time advances")
	game._close_hub()
	await process_frame
	_check(not view.is_hub_visible(), "ui compact: hub closes")
	viewport.queue_free()
	await process_frame
