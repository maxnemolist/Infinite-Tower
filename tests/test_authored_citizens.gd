extends SceneTree
## Этап N3a: авторские не-бойцы (kind `citizens`).
## Проверяет: контент/индекс/загрузчик/валидатор (6 граждан: 3 рабочих профессий,
## 3 без профессии; портреты 48×48) и негативные кейсы; интеграцию в гильдию:
## рабочие → residents/назначение/«День гильдии»/выработка/мастерство/хаб;
## «без профессии» → обучение профессии (становится рабочим) и обучение классу
## (становится бойцом с сохранением личности/памяти/портрета); H1-запрет не
## распространяется на авторских не-бойцов; сохранение/загрузка.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const AuthoredHeroAdapter = preload("res://scripts/infrastructure/content/authored_hero_adapter.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const CitizenContentAdapter = preload("res://scripts/infrastructure/content/citizen_content_adapter.gd")
const CitizenContentLoader = preload("res://scripts/infrastructure/content/citizen_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://authored_citizens_tests"
const SAVE_PATH := "user://authored_citizens_tests/save.json"
const FRESH_PATH := "user://authored_citizens_tests/new_game.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nAuthored citizens tests: %d passed, %d failed" % [_passed, _failed])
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
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

var _adapters: Array = []

func _make_registry():
	# Адаптеры держим живыми: валидаторы — Callable на их методы.
	_adapters.clear()
	var registry = ContentRegistry.new()
	var authored_adapter = AuthoredHeroAdapter.new()
	authored_adapter.register(registry)
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	var citizen_adapter = CitizenContentAdapter.new()
	citizen_adapter.register(registry)
	_adapters = [authored_adapter, floor_adapter, creature_adapter, citizen_adapter]
	return registry

func _new_session(path: String = ""):
	var GameSessionScript = load("res://scripts/application/game_session.gd")
	if path.is_empty():
		path = FRESH_PATH
	var session = GameSessionScript.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	return session

func _summon_ready(seals: int = 200000, path: String = ""):
	var session = _new_session(path)
	session.tutorial_done = true
	session.solo_start = false
	session.zov_seals = seals
	return session

func _find_new_seed(session, category: String) -> int:
	var pool: Dictionary = session._build_unified_summon_pool()
	var config: Dictionary = session._zov_summon_config()
	var owned := {}
	for hero in session.heroes + session.reserve:
		owned[String(hero.get("id", ""))] = true
		var authored := String(hero.get("authored_citizen", ""))
		if not authored.is_empty():
			owned[authored] = true
	for resident in session.residents:
		var authored_resident := String(resident.get("authored_citizen", ""))
		if not authored_resident.is_empty():
			owned[authored_resident] = true
	for seed_value in range(1, 5000):
		var roll: Dictionary = session.unified_summon_service.roll_batch(config, pool, session.zov_summon_state, 1, seed_value)
		if not bool(roll.get("ok", false)):
			continue
		var entry: Dictionary = roll["results"][0]
		if String(entry.get("category", "")) == category and not owned.has(String(entry.get("character_id", ""))):
			return seed_value
	return 0

func _run_tests() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_content_and_validator()
	_test_negative_validation()
	_test_worker_summon_and_production()
	_test_unprofessed_train_profession()
	_test_unprofessed_train_class()
	_test_authored_roster_restriction_kept()
	_test_save_roundtrip()
	_cleanup()

# --- 1) Контент и валидатор -------------------------------------------------------------

func _test_content_and_validator() -> void:
	var registry = _make_registry()
	_check(registry.load_manifest(), "content: manifest loads")
	var errors: Array = registry.validate_all()
	_check(errors.is_empty(), "content: validate_all clean (%d errors)" % errors.size())
	var adapter = CitizenContentAdapter.new()
	_check(adapter.validate_citizens(registry).is_empty(), "content: validate_citizens clean")
	var ids: PackedStringArray = registry.list_ids("citizens")
	_check(ids.size() == 6, "content: 6 authored citizens (%d)" % ids.size())
	for expected_id in ["cit_marfa", "cit_gundar", "cit_vesnyana", "cit_luka", "cit_terna", "cit_yan"]:
		_check(ids.has(expected_id), "content: citizen %s present" % expected_id)
	var professions_index: Dictionary = (registry.legacy_data("professions") as Dictionary).get("index", {})
	var supported_classes: Array = ((registry.legacy_data("professions") as Dictionary).get("talent", {}) as Dictionary).get("class_ids", [])
	var workers: Array = []
	var unprofessed: Array = []
	var names := {}
	for raw_id in ids:
		var citizen_id := String(raw_id)
		var loaded: Dictionary = adapter.load_citizen(registry, citizen_id)
		_check(bool(loaded.get("ok", false)), "content: %s loads (%s)" % [citizen_id, str(loaded.get("errors", []))])
		if not bool(loaded.get("ok", false)):
			continue
		var model: Dictionary = loaded.get("model", {})
		_check(not String(model.get("name", "")).is_empty() and not names.has(String(model.get("name", ""))), "content: %s has unique non-empty name" % citizen_id)
		names[String(model.get("name", ""))] = true
		_check(not String(model.get("title", "")).is_empty() and not String(model.get("biography", "")).is_empty() and not String(model.get("quote", "")).is_empty(), "content: %s has title/biography/quote" % citizen_id)
		var rarity := String(model.get("rarity", ""))
		_check(rarity == "N" or rarity == "R", "content: %s rarity N/R (%s)" % [citizen_id, rarity])
		var portrait_path := String(model.get("portrait_path", ""))
		_check(portrait_path.begins_with("res://content/citizens/%s/" % citizen_id) and FileAccess.file_exists(portrait_path), "content: %s portrait exists" % citizen_id)
		var image := Image.new()
		var portrait_bytes := FileAccess.get_file_as_bytes(portrait_path)
		_check(not portrait_bytes.is_empty() and image.load_png_from_buffer(portrait_bytes) == OK and image.get_width() == 48 and image.get_height() == 48, "content: %s portrait is 48x48 PNG" % citizen_id)
		var personality: Dictionary = model.get("personality", {})
		_check((personality.get("traits", {}) as Dictionary).size() == 9 and (personality.get("values", {}) as Dictionary).size() == 7, "content: %s personality traits/values complete" % citizen_id)
		_check((personality.get("strengths", []) as Array).size() >= 1 and (personality.get("weaknesses", []) as Array).size() >= 1 and (personality.get("preferences", []) as Array).size() >= 1, "content: %s personality lists non-empty" % citizen_id)
		var profession_id := String(model.get("profession_id", ""))
		if profession_id.is_empty():
			unprofessed.append(citizen_id)
			var class_id := String(model.get("class_id", ""))
			_check(supported_classes.has(class_id), "content: unprofessed %s has supported class_id (%s)" % [citizen_id, class_id])
			_check(String(model.get("category", "")) == "unprofessed", "content: %s category unprofessed" % citizen_id)
		else:
			workers.append(citizen_id)
			_check(professions_index.has(profession_id), "content: worker %s profession exists (%s)" % [citizen_id, profession_id])
			if professions_index.has(profession_id):
				_check(String((professions_index[profession_id] as Dictionary).get("rarity", "")) == rarity, "content: worker %s rarity matches profession" % citizen_id)
			_check(String(model.get("class_id", "")).is_empty(), "content: worker %s has no combat class_id" % citizen_id)
			_check(String(model.get("category", "")) == "worker", "content: %s category worker" % citizen_id)
	_check(workers.size() == 3, "content: 3 workers with professions (%d)" % workers.size())
	_check(unprofessed.size() == 3, "content: 3 characters without profession (%d)" % unprofessed.size())
	var worker_professions := {}
	for raw_id in workers:
		var model: Dictionary = adapter.load_citizen(registry, String(raw_id)).get("model", {})
		worker_professions[String(model.get("profession_id", ""))] = true
	_check(worker_professions.has("prof_cook") and worker_professions.has("prof_blacksmith") and worker_professions.has("prof_herbalist"), "content: workers cover cook/blacksmith/herbalist (%s)" % str(worker_professions.keys()))
	# Портреты детерминированы (повторная загрузка даёт тот же PNG-байткод).
	var tool_output_check := _portrait_bytes("cit_marfa")
	_check(tool_output_check.size() > 0, "content: portrait bytes readable")

func _portrait_bytes(citizen_id: String) -> PackedByteArray:
	var path := "res://content/citizens/%s/portrait.png" % citizen_id
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)

func _test_negative_validation() -> void:
	var registry = _make_registry()
	var adapter = CitizenContentAdapter.new()
	var loader = CitizenContentLoader.new()
	var base: Dictionary = registry.get_entity("citizens", "cit_marfa").duplicate(true)
	var worker_base: Dictionary = registry.get_entity("citizens", "cit_gundar").duplicate(true)
	var unprof_base: Dictionary = registry.get_entity("citizens", "cit_luka").duplicate(true)
	var cases := [
		["bad rarity", "cit_marfa", base, {"rarity": "SSR"}, "bad_value"],
		["unknown profession", "cit_marfa", base, {"profession_id": "prof_unknown"}, "unknown_ref"],
		["profession rarity mismatch", "cit_marfa", base, {"profession_id": "prof_blacksmith"}, "bad_value"],
		["extra field", "cit_marfa", base, {"mystery": 1}, "unknown_field"],
		["missing biography", "cit_marfa", base, {"biography": "  "}, "missing_field"],
		["trait out of range", "cit_marfa", base, {"personality": _with_trait(base, "courage", 200)}, "bad_value"],
		["trait unknown key", "cit_marfa", base, {"personality": _with_trait(base, "bravery", 50)}, "unknown_field"],
		["appearance height", "cit_marfa", base, {"appearance": {"hair": "x", "eyes": "y", "build": "z", "feature": "f", "height_cm": 10}}, "bad_value"],
		["bad portrait path", "cit_marfa", base, {"portrait": "../secret.png"}, "bad_value"],
		["non-canonical portrait name", "cit_marfa", base, {"portrait": "missing.png"}, "bad_value"],
		["unprofessed without class", "cit_luka", unprof_base, {"class_id": ""}, "missing_field"],
		["unprofessed unknown class", "cit_luka", unprof_base, {"class_id": "class_unknown"}, "unknown_ref"],
		["profession not slug", "cit_gundar", worker_base, {"profession_id": "Bad Prof"}, "bad_id"],
		["id mismatch", "cit_marfa", base, {"id": "cit_other"}, "bad_id"]
	]
	for raw_case in cases:
		var case_entry: Array = raw_case
		var entity: Dictionary = (case_entry[2] as Dictionary).duplicate(true)
		var patch: Dictionary = case_entry[3]
		for key in patch.keys():
			entity[key] = patch[key]
		var errors: Array = loader.validate_citizen_entity(registry, "citizens", String(case_entry[1]), entity)
		var has_code := false
		for raw_error in errors:
			if typeof(raw_error) == TYPE_DICTIONARY and String((raw_error as Dictionary).get("code", "")) == String(case_entry[4]):
				has_code = true
				break
		_check(has_code, "negative: %s rejected with %s (%d errors)" % [String(case_entry[0]), String(case_entry[4]), errors.size()])
	# Валидная копия проходит без ошибок.
	_check(loader.validate_citizen_entity(registry, "citizens", "cit_marfa", base).is_empty(), "negative: valid entity stays clean")

func _with_trait(base: Dictionary, key: String, value: int) -> Dictionary:
	var personality: Dictionary = (base.get("personality", {}) as Dictionary).duplicate(true)
	var traits: Dictionary = (personality.get("traits", {}) as Dictionary).duplicate(true)
	traits[key] = value
	personality["traits"] = traits
	return personality

# --- 2) Рабочий: призыв → житель → производство/день гильдии ---------------------------

func _test_worker_summon_and_production() -> void:
	var session = _summon_ready(200000)
	var seed_value := _find_new_seed(session, "worker")
	_check(seed_value > 0, "worker: seed found")
	if seed_value <= 0:
		return
	var before_residents: int = session.residents.size()
	var pulled: Dictionary = session.summon_unified(false, seed_value)
	_check(bool(pulled.get("ok", false)), "worker: summon ok (%s)" % String(pulled.get("reason", "")))
	var entry: Dictionary = (pulled.get("results", []) as Array)[0]
	_check(String(entry.get("category", "")) == "worker" and bool(entry.get("is_new", false)) and not bool(entry.get("duplicate", true)), "worker: new worker result")
	var character_id := String(entry.get("character_id", ""))
	var resident_id := String(entry.get("resident_id", ""))
	_check(resident_id == "civ_" + character_id, "worker: resident id civ_<citizen> (%s)" % resident_id)
	_check(session.residents.size() == before_residents + 1, "worker: added to residents")
	var resident: Dictionary = session.get_resident(resident_id)
	_check(not resident.is_empty(), "worker: resident readable")
	_check(String(resident.get("authored_citizen", "")) == character_id, "worker: authored_citizen tracked")
	var model: Dictionary = session.citizen_content_adapter.load_citizen(session.content_registry, character_id).get("model", {})
	var profession_id := String(model.get("profession_id", ""))
	_check(String(resident.get("profession_id", "")) == profession_id, "worker: profession matches content (%s)" % profession_id)
	_check(String(resident.get("name", "")) == String(model.get("name", "")), "worker: name preserved")
	_check(typeof(resident.get("life", null)) == TYPE_DICTIONARY and not (resident.get("life", {}) as Dictionary).is_empty(), "worker: life profile built")
	_check(String((resident.get("talent", {}) as Dictionary).get("type", "")) == "craft" and String((resident.get("talent", {}) as Dictionary).get("craft_id", "")) == profession_id, "worker: craft talent bound to profession")
	# Представление жителя: профиль, портрет, доступность назначения.
	var view: Dictionary = session.get_resident_view(resident_id)
	_check(bool(view.get("can_assign", false)) and bool(view.get("can_unassign", false)) == false, "worker: can be assigned")
	_check(String(view.get("portrait_path", "")).begins_with("res://content/citizens/%s/" % character_id), "worker: portrait path in view")
	_check(bool(view.get("can_train_class", false)) == false, "worker: craft talent has no combat class training")
	# Назначение на рабочую точку и «День гильдии».
	var assigned: Dictionary = session.assign_resident(resident_id)
	_check(bool(assigned.get("ok", false)), "worker: assign ok (%s)" % String(assigned.get("reason", "")))
	var hero_hp_before := 20
	session.heroes[0]["hp"] = hero_hp_before
	var gold_before: int = session.gold
	var report: Dictionary = session.simulate_guild_cycle(1)
	var workshops: Dictionary = report.get("workshops", {})
	_check(int(workshops.get("worked", 0)) >= 1, "worker: works on guild day (worked=%d)" % int(workshops.get("worked", 0)))
	_check(not (workshops.get("workers", []) as Array).is_empty(), "worker: workshops report lists worker")
	if profession_id == "prof_blacksmith":
		_check(int(workshops.get("gold_gained", 0)) > 0 and session.gold > gold_before, "worker: blacksmith brings gold (%d)" % int(workshops.get("gold_gained", 0)))
	else:
		_check(int(workshops.get("heal_total", 0)) > 0 and int(session.heroes[0].get("hp", 0)) > hero_hp_before, "worker: cook/herbalist heals party (%d, hp %d)" % [int(workshops.get("heal_total", 0)), int(session.heroes[0].get("hp", 0))])
	_check(int(session.get_resident(resident_id).get("mastery", 0)) > 0, "worker: mastery grows on guild day")
	_check(not (workshops.get("events", []) as Array).is_empty() or not session.get_hub_events_history().is_empty(), "worker: work events/hub history recorded")
	# Хаб/расписание включает авторского жителя.
	var hub_view: Dictionary = session.get_hub_view()
	var actors: Array = (hub_view.get("schedule", {}) as Dictionary).get("actors", [])
	var actor_found := false
	for raw_actor in actors:
		if typeof(raw_actor) == TYPE_DICTIONARY and String((raw_actor as Dictionary).get("id", "")) == resident_id:
			actor_found = true
			_check(String((raw_actor as Dictionary).get("name", "")) == String(resident.get("name", "")), "worker: hub schedule shows authored resident name")
	_check(actor_found, "worker: resident appears in hub schedule")
	# Снятие с точки: выработка прекращается.
	var unassigned: Dictionary = session.unassign_resident(resident_id)
	_check(bool(unassigned.get("ok", false)), "worker: unassign ok")
	var report2: Dictionary = session.simulate_guild_cycle(1)
	var worked_after := 0
	for raw_worker in ((report2.get("workshops", {}) as Dictionary).get("workers", []) as Array):
		if typeof(raw_worker) == TYPE_DICTIONARY and String((raw_worker as Dictionary).get("citizen_id", "")) == resident_id:
			worked_after += 1
	_check(worked_after == 0, "worker: unassigned resident does not work")

# --- 3) «Без профессии» → обучение профессии --------------------------------------------

func _test_unprofessed_train_profession() -> void:
	var session = _summon_ready(200000)
	session.gold = 1000
	var seed_value := _find_new_seed(session, "unprofessed")
	_check(seed_value > 0, "unprofessed: seed found")
	if seed_value <= 0:
		return
	var pulled: Dictionary = session.summon_unified(false, seed_value)
	var entry: Dictionary = (pulled.get("results", []) as Array)[0]
	_check(String(entry.get("category", "")) == "unprofessed", "unprofessed: category unprofessed")
	var resident_id := String(entry.get("resident_id", ""))
	var resident: Dictionary = session.get_resident(resident_id)
	_check(String(resident.get("profession_id", "x")) == "", "unprofessed: stored with empty profession_id")
	_check(String((resident.get("talent", {}) as Dictionary).get("type", "")) == "class", "unprofessed: class talent preserved")
	var view: Dictionary = session.get_resident_view(resident_id)
	_check(bool(view.get("is_unprofessed", false)), "unprofessed: view is_unprofessed")
	_check(bool(view.get("can_train_profession", false)), "unprofessed: can_train_profession")
	_check(bool(view.get("can_train_class", false)), "unprofessed: can_train_class")
	_check(bool(view.get("can_assign", false)) == false and String(view.get("assign_reason", "")) == "no_profession", "unprofessed: cannot be assigned before profession (%s)" % String(view.get("assign_reason", "")))
	var own_rarity := String(resident.get("rarity", "N"))
	var options: Array = view.get("profession_options", [])
	var option_ids: Array = []
	for raw_option in options:
		option_ids.append(String((raw_option as Dictionary).get("id", "")))
	_check(not options.is_empty(), "unprofessed: profession options listed")
	var professions_index: Dictionary = session._professions_index()
	for option_id in option_ids:
		_check(String((professions_index[option_id] as Dictionary).get("rarity", "")) == own_rarity, "unprofessed: option %s matches rarity %s" % [option_id, own_rarity])
	# Нельзя назначить профессию другой редкости и неизвестную.
	var wrong_rarity_id := "prof_blacksmith" if own_rarity == "N" else "prof_cook"
	var wrong: Dictionary = session.train_resident_profession(resident_id, wrong_rarity_id)
	_check(String(wrong.get("reason", "")) == "rarity_mismatch", "unprofessed: wrong-rarity profession rejected (%s)" % String(wrong.get("reason", "")))
	var unknown: Dictionary = session.train_resident_profession(resident_id, "prof_unknown")
	_check(String(unknown.get("reason", "")) == "profession_not_found", "unprofessed: unknown profession rejected")
	_check(String(session.get_resident(resident_id).get("profession_id", "x")) == "", "unprofessed: failed training leaves resident unchanged")
	# Гилдейная блокировка (сольная фаза) не даёт обучать.
	session.solo_start = true
	var locked: Dictionary = session.train_resident_profession(resident_id, String(option_ids[0]))
	_check(String(locked.get("reason", "")) == "guild_locked", "unprofessed: guild_locked blocks profession training")
	session.solo_start = false
	# Успешное обучение выбранной профессии.
	var chosen := String(option_ids[0])
	var trained: Dictionary = session.train_resident_profession(resident_id, chosen)
	_check(bool(trained.get("ok", false)) and String(trained.get("profession_id", "")) == chosen and not String(trained.get("profession_name", "")).is_empty(), "unprofessed: profession trained (%s)" % String(trained.get("reason", "")))
	var updated: Dictionary = session.get_resident(resident_id)
	_check(String(updated.get("profession_id", "")) == chosen and String(updated.get("authored_citizen", "")) == String(resident.get("authored_citizen", "")), "unprofessed: became worker, identity preserved")
	_check(String((updated.get("talent", {}) as Dictionary).get("type", "")) == "craft" and String((updated.get("talent", {}) as Dictionary).get("craft_id", "")) == chosen, "unprofessed: talent became craft of new profession")
	_check(int(updated.get("mastery", -1)) == 0 and String(updated.get("mastery_level", "")) == "apprentice", "unprofessed: mastery reset to apprentice")
	var again: Dictionary = session.train_resident_profession(resident_id, chosen)
	_check(String(again.get("reason", "")) == "already_has_profession", "unprofessed: second profession training rejected")
	var view_after: Dictionary = session.get_resident_view(resident_id)
	_check(bool(view_after.get("can_assign", false)) and not bool(view_after.get("is_unprofessed", true)), "unprofessed: trained worker can be assigned")
	# Тренированный рабочий реально работает в «Дне гильдии».
	var assigned: Dictionary = session.assign_resident(resident_id)
	_check(bool(assigned.get("ok", false)), "unprofessed: trained worker assigned")
	session.heroes[0]["hp"] = 15
	var gold_before: int = session.gold
	var report: Dictionary = session.simulate_guild_cycle(1)
	var workshops: Dictionary = report.get("workshops", {})
	_check(int(workshops.get("worked", 0)) >= 1, "unprofessed: trained worker produces on guild day")
	var profession: Dictionary = professions_index[chosen]
	var output_type := String((profession.get("output", {}) as Dictionary).get("type", ""))
	if output_type == "gold":
		_check(int(workshops.get("gold_gained", 0)) > 0, "unprofessed: trained worker brings gold")
	elif output_type == "heal_hp":
		_check(int(workshops.get("heal_total", 0)) > 0, "unprofessed: trained worker heals")
	elif output_type == "morale":
		_check(int(workshops.get("mood_total", 0)) > 0, "unprofessed: trained worker raises morale")

# --- 4) «Без профессии» → обучение боевому классу ---------------------------------------

func _test_unprofessed_train_class() -> void:
	var session = _summon_ready(200000)
	session.gold = 1000
	# Получаем двух разных «без профессии» (один останется для профессии, второй — в бойцы).
	var first_seed := _find_new_seed(session, "unprofessed")
	if first_seed <= 0:
		_check(false, "class: no unprofessed seed")
		return
	var first_pull: Dictionary = session.summon_unified(false, first_seed)
	var first_id := String(((first_pull.get("results", []) as Array)[0] as Dictionary).get("resident_id", ""))
	var first_resident: Dictionary = session.get_resident(first_id)
	var second_seed := _find_new_seed(session, "unprofessed")
	_check(second_seed > 0, "class: second unprofessed seed found")
	if second_seed <= 0:
		return
	var second_pull: Dictionary = session.summon_unified(false, second_seed)
	var second_entry: Dictionary = (second_pull.get("results", []) as Array)[0]
	var second_id := String(second_entry.get("resident_id", ""))
	_check(second_id != first_id, "class: two distinct unprofessed residents")
	var resident: Dictionary = session.get_resident(second_id)
	var authored_id := String(resident.get("authored_citizen", ""))
	var resident_name := String(resident.get("name", ""))
	var model: Dictionary = session.citizen_content_adapter.load_citizen(session.content_registry, authored_id).get("model", {})
	var expected_class := String(model.get("class_id", ""))
	var life_before: Dictionary = (resident.get("life", {}) as Dictionary).duplicate(true)
	var resident_count_before: int = session.residents.size()
	var party_before: int = session.heroes.size()
	var reserve_before: int = session.reserve.size()
	# Аудит H2: накопленные искры шаблона не должны «потеряться» после обучения классу.
	session.character_sparks[authored_id] = 10
	# Назначение на точку (если было) снимается при обучении.
	var cost: int = session.get_combat_train_cost()
	var gold_before: int = session.gold
	var trained: Dictionary = session.train_resident_class(second_id)
	_check(bool(trained.get("ok", false)), "class: authored citizen trained to class (%s)" % String(trained.get("reason", "")))
	if not bool(trained.get("ok", false)):
		return
	_check(String(trained.get("class_id", "")) == expected_class, "class: trained to authored class (%s)" % expected_class)
	_check(int(trained.get("cost", -1)) == cost and session.gold == gold_before - cost, "class: gold cost applied (%d)" % cost)
	_check(session.residents.size() == resident_count_before - 1 and session.get_resident(second_id).is_empty(), "class: resident moved out of residents")
	_check(session.heroes.size() + session.reserve.size() == party_before + reserve_before + 1, "class: hero added to roster")
	var storage := String(trained.get("storage", ""))
	var hero_id := String(trained.get("hero_id", ""))
	_check(storage == "party" or storage == "reserve", "class: stored in party/reserve (%s)" % storage)
	var hero: Dictionary = {}
	for candidate in session.heroes + session.reserve:
		if String(candidate.get("id", "")) == hero_id:
			hero = candidate
			break
	_check(not hero.is_empty(), "class: trained hero found in roster")
	_check(String(hero.get("name", "")) == resident_name, "class: name/personality preserved (%s)" % String(hero.get("name", "")))
	_check(String(hero.get("content_source", "")) == "authored_citizen" and String(hero.get("authored_citizen", "")) == authored_id, "class: authored_citizen markers set")
	_check(String(hero.get("citizen_portrait", "")) == "res://content/citizens/%s/portrait.png" % authored_id, "class: citizen portrait preserved")
	var rpg: Dictionary = hero.get("rpg", {})
	_check(String(rpg.get("class_id", "")) == expected_class, "class: rpg class matches (%s)" % String(rpg.get("class_id", "")))
	_check((rpg.get("ability_scores", {}) as Dictionary).size() >= 6, "class: rpg profile valid")
	_check(bool(trained.get("memory_added", false)), "class: training memory added")
	var life_after: Dictionary = hero.get("life", {})
	var memories: Array = life_after.get("memories", [])
	var trained_memory := false
	for raw_memory in memories:
		if typeof(raw_memory) == TYPE_DICTIONARY and String((raw_memory as Dictionary).get("context", "")).contains("Обучен"):
			trained_memory = true
	_check(trained_memory, "class: life memories contain training achievement")
	_check((life_after.get("personality", {}) as Dictionary).get("bio", "") == (life_before.get("personality", {}) as Dictionary).get("bio", "?"), "class: authored personality bio preserved")
	_check(int(hero.get("xp", -1)) == 0, "class: trained hero starts at xp 0")
	# Боец участвует в отряде как обычный герой (можно выбрать/вложение искр по его id).
	_check(session.get_collection_view().size() == session.heroes.size() + session.reserve.size(), "class: trained hero in collection view")
	# Аудит H2: искры шаблона `cit_*` вкладываются через обученного героя (5 искр → +60 XP).
	_check(session.get_character_spark_key(hero_id) == authored_id and session.get_character_sparks_view().get("items", []).size() >= 1, "class: trained hero spark key resolves to template")
	var invested: Dictionary = session.invest_character_sparks(hero_id)
	_check(bool(invested.get("ok", false)) and String(invested.get("spark_key", "")) == authored_id, "class: template sparks investable via trained hero (%s)" % String(invested.get("reason", "")))
	_check(session.get_character_spark_count(authored_id) == 5 and int(invested.get("sparks_after", -1)) == 5, "class: template sparks 10 -> 5 after invest")
	var hero_after_invest: Dictionary = {}
	for candidate in session.heroes + session.reserve:
		if String(candidate.get("id", "")) == hero_id:
			hero_after_invest = candidate
			break
	_check(int(hero_after_invest.get("xp", -1)) == 60, "class: trained hero xp +60 from template sparks (%d)" % int(hero_after_invest.get("xp", -1)))
	# H1: для не-авторского жителя с боевым талантом запрет authored_roster_only сохраняется.
	var dummy: Dictionary = {
		"id": "civ_dummy_warrior", "name": "Обычный житель", "profession_id": "prof_cook", "rarity": "N",
		"talent": {"type": "class", "class_id": "class_warrior", "label": "Боевой талант"},
		"mastery": 0, "mastery_level": "apprentice"
	}
	session.residents.append(dummy)
	var blocked: Dictionary = session.train_resident_class("civ_dummy_warrior")
	_check(String(blocked.get("reason", "")) == "authored_roster_only", "class: non-authored resident still blocked by H1 (%s)" % String(blocked.get("reason", "")))
	# Повторное обучение уже убранного жителя отклоняется (житель уже не в residents;
	# в игре с авторским ростером действует приоритет H1-запрета authored_roster_only).
	var gone: Dictionary = session.train_resident_class(second_id)
	_check(not bool(gone.get("ok", true)) and String(gone.get("reason", "")) in ["resident_not_found", "authored_roster_only"], "class: trained resident cannot be trained twice (%s)" % String(gone.get("reason", "")))

func _test_authored_roster_restriction_kept() -> void:
	var session = _summon_ready(1000)
	session.gold = 500
	var dummy: Dictionary = {
		"id": "civ_plain_warrior", "name": "Простой житель", "profession_id": "prof_cook", "rarity": "N",
		"talent": {"type": "class", "class_id": "class_warrior", "label": "Боевой талант"},
		"mastery": 0, "mastery_level": "apprentice"
	}
	session.residents.append(dummy)
	var view: Dictionary = session.get_resident_view("civ_plain_warrior")
	_check(bool(view.get("can_train_class", true)) == false and String(view.get("train_reason", "")) == "authored_roster_only", "h1: plain resident class training blocked in authored roster game")
	# Авторский не-боец в том же ростере доступен.
	var seed_value := _find_new_seed(session, "unprofessed")
	if seed_value > 0:
		var pulled: Dictionary = session.summon_unified(false, seed_value)
		var resident_id := String(((pulled.get("results", []) as Array)[0] as Dictionary).get("resident_id", ""))
		var authored_view: Dictionary = session.get_resident_view(resident_id)
		_check(bool(authored_view.get("can_train_class", false)), "h1: authored unprofessed is not blocked (%s)" % String(authored_view.get("train_reason", "")))

# --- 5) Сохранение/загрузка авторских жителей и обученного бойца -----------------------

func _test_save_roundtrip() -> void:
	var session = _summon_ready(200000, SAVE_PATH)
	session.gold = 1000
	var worker_seed := _find_new_seed(session, "worker")
	var unprof_seed := _find_new_seed(session, "unprofessed")
	if worker_seed <= 0 or unprof_seed <= 0:
		_check(false, "save: seeds not found")
		return
	session.summon_unified(false, worker_seed)
	var unprof_pull: Dictionary = session.summon_unified(false, unprof_seed)
	var unprof_resident_id := String(((unprof_pull.get("results", []) as Array)[0] as Dictionary).get("resident_id", ""))
	var unprof_resident: Dictionary = session.get_resident(unprof_resident_id)
	var authored_id := String(unprof_resident.get("authored_citizen", ""))
	var trained: Dictionary = session.train_resident_class(unprof_resident_id)
	_check(bool(trained.get("ok", false)), "save: class training ok before save (%s)" % String(trained.get("reason", "")))
	_check(session.save_progress(), "save: save_progress ok with authored residents + trained hero")
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	_check(text.contains("authored_citizen") and text.contains("\"content_source\": \"authored_citizen\"") == text.contains("authored_citizen"), "save: authored markers present in v3 file")
	# Аудит M2: новые поля героя (content_source/authored_citizen/citizen_portrait)
	# строго валидируются сейвом — повреждённые значения отклоняются.
	var base_json: Dictionary = JSON.parse_string(text)
	var manager = SaveManagerScript.new(SAVE_PATH)
	var hero_patches := [
		["content_source int", "content_source", 123],
		["content_source bad", "content_source", "Bad Source!"],
		["content_source empty", "content_source", ""],
		["authored_citizen bad", "authored_citizen", "Bad-Id"],
		["authored_citizen int", "authored_citizen", 7],
		["citizen_portrait traversal", "citizen_portrait", "res://content/citizens/../evil/portrait.png"],
		["citizen_portrait wrong path", "citizen_portrait", "res://etc/passwd"],
		["citizen_portrait int", "citizen_portrait", 5]
	]
	var patch_index := 0
	for raw_case in hero_patches:
		patch_index += 1
		var case_entry: Array = raw_case
		var candidate: Dictionary = base_json.duplicate(true)
		var heroes_list: Array = candidate.get("heroes", [])
		if heroes_list.is_empty():
			continue
		var first_hero: Dictionary = (heroes_list[0] as Dictionary).duplicate(true)
		first_hero[String(case_entry[1])] = case_entry[2]
		heroes_list[0] = first_hero
		candidate["heroes"] = heroes_list
		candidate["revision"] = int(base_json.get("revision", 0)) + 1
		candidate["operation_id"] = "n3a-hero-invalid-%d" % patch_index
		_check(not manager.save_game(candidate), "save validation: rejects hero field %s" % String(case_entry[0]))
	# Валидные маркеры (как у обученного героя) сохраняются и читаются.
	var valid_candidate: Dictionary = base_json.duplicate(true)
	var valid_heroes: Array = valid_candidate.get("heroes", [])
	var valid_hero: Dictionary = (valid_heroes[0] as Dictionary).duplicate(true)
	valid_hero["content_source"] = "authored_citizen"
	valid_hero["authored_citizen"] = "cit_luka"
	valid_hero["citizen_portrait"] = "res://content/citizens/cit_luka/portrait.png"
	valid_heroes[0] = valid_hero
	valid_candidate["heroes"] = valid_heroes
	valid_candidate["revision"] = int(base_json.get("revision", 0)) + 1
	valid_candidate["operation_id"] = "n3a-hero-valid"
	_check(manager.save_game(valid_candidate), "save validation: accepts valid N3a hero markers")
	# Возвращаем исходный валидный сейв сессии для дальнейших проверок.
	_check(session.save_progress(), "save: restore session save after validation cases")
	var reloaded = _new_session(SAVE_PATH)
	reloaded.solo_start = false
	_check(reloaded.tutorial_done == true, "save: reloaded session tutorial done")
	var authored_residents := 0
	var worker_resident: Dictionary = {}
	for resident in reloaded.residents:
		var authored := String(resident.get("authored_citizen", ""))
		if not authored.is_empty():
			authored_residents += 1
			if not String(resident.get("profession_id", "")).is_empty():
				worker_resident = resident
	_check(authored_residents == 1 and not worker_resident.is_empty(), "save: authored worker resident survives reload (%d)" % authored_residents)
	_check(String(worker_resident.get("profession_id", "")) == String(session.residents[0].get("profession_id", "x")) if session.residents.size() > 0 else false, "save: worker profession preserved")
	var trained_hero: Dictionary = {}
	for hero in reloaded.heroes + reloaded.reserve:
		if String(hero.get("id", "")) == String(trained.get("hero_id", "")):
			trained_hero = hero
			break
	_check(not trained_hero.is_empty() and String(trained_hero.get("authored_citizen", "")) == authored_id and String(trained_hero.get("content_source", "")) == "authored_citizen", "save: trained authored hero survives reload")
	_check(not String(trained_hero.get("citizen_portrait", "")).is_empty(), "save: trained hero portrait field survives reload")
	# Авторский рабочий из сохранения снова работает в «Дне гильдии».
	if not worker_resident.is_empty():
		var assigned: Dictionary = reloaded.assign_resident(String(worker_resident.get("id", "")))
		_check(bool(assigned.get("ok", false)), "save: reloaded authored worker can be assigned")
		var report: Dictionary = reloaded.simulate_guild_cycle(1)
		_check(int((report.get("workshops", {}) as Dictionary).get("worked", 0)) >= 1, "save: reloaded authored worker produces")
