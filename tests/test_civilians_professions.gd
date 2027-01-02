extends SceneTree

## Этап 38: обыватели и ремесленники, разделение призыва по категориям,
## живое лобби (жители у рабочих точек), производство за «День в гильдии»,
## мастерство, обучение в бойца/мастера, сохранение/миграция и UI.

const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CitizenGenerator = preload("res://scripts/domain/civilians/citizen_generator.gd")
const CivilianFormatter = preload("res://scripts/presentation/civilian_formatter.gd")
const CivilianService = preload("res://scripts/domain/civilians/civilian_service.gd")
const GachaContentLoader = preload("res://scripts/infrastructure/gacha_content_loader.gd")
const GachaService = preload("res://scripts/domain/gacha/gacha_service.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const HubLobby = preload("res://scripts/presentation/ui/hub_lobby.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const ProfessionsLoader = preload("res://scripts/infrastructure/professions_loader.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://civilians_professions_tests"
const SAVE_PATH := "user://civilians_professions_tests/civilians_save.json"
const LEGACY_PATH := "user://civilians_professions_tests/legacy_save.json"
const SOLO_PATH := "user://civilians_professions_tests/solo_save.json"
const UI_PATH := "user://civilians_professions_tests/ui_save.json"
const UI_COMPACT_PATH := "user://civilians_professions_tests/ui_compact_save.json"
const TMP_BANNERS_PATH := "user://civilians_professions_tests/banners.json"
const TMP_PROFESSIONS_PATH := "user://civilians_professions_tests/professions.json"

var _passed := 0
var _failed := 0
var _professions: Dictionary = {}
var _professions_index: Dictionary = {}
var _progression: Dictionary = {}
var _talent_config: Dictionary = {}
var _hero_config: Dictionary = {}
var _class_names: Dictionary = {}
var _rules: Dictionary = {}

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	call_deferred("_run")

func _run() -> void:
	var rules_loader = BattleRulesLoader.new()
	_rules = rules_loader.load_rules()
	if _rules.is_empty():
		printerr("FAIL: battle rules failed: %s" % rules_loader.last_error)
		quit(1)
		return
	var loader = ProfessionsLoader.new()
	_professions = loader.load_professions()
	if _professions.is_empty():
		printerr("FAIL: professions failed: %s" % loader.last_error)
		quit(1)
		return
	_professions_index = _professions.get("index", {})
	_progression = _professions.get("progression", {})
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
	await process_frame
	_test_professions_loader_content()
	_test_professions_loader_invalid()
	_test_hub_loader_work_slots()
	_test_citizen_generator()
	_test_gacha_content_civilian()
	_test_gacha_service_civilian_pool()
	_test_summon_civilians()
	_test_assignment_and_slots()
	_test_guild_day_production()
	_test_training_discount_and_costs()
	_test_train_class()
	_test_promote_master()
	_test_persistence_and_legacy()
	_test_formatters()
	_test_hub_view_and_lobby()
	await _test_ui_wide()
	await _test_ui_compact()
	_test_overflow_assignments()
	_cleanup()
	print("\nCiviliansProfessions tests: %d passed, %d failed" % [_passed, _failed])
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

func _generate_resident(session: GameSession, seed_value: int, profession_id: String, talent_type: String, class_id: String = "class_warrior") -> Dictionary:
	var profession: Dictionary = _professions_index.get(profession_id, {})
	var generation: Dictionary = session.citizen_generator.generate(seed_value, profession, _hero_config, {
		"talent": _talent_config,
		"class_names": _class_names,
		"force_talent_type": talent_type,
		"force_class_id": class_id
	})
	return generation.get("resident", {}) if bool(generation.get("ok", false)) else {}

func _snapshot(session: GameSession) -> String:
	return JSON.stringify({
		"gold": session.gold,
		"residents": session.residents,
		"civilian": session.civilian_state,
		"gacha": session.gacha_state,
		"heroes": session.heroes,
		"reserve": session.reserve,
		"guild_time": session.guild_time
	})

func _row_buttons(row: Node) -> Array:
	var result: Array = []
	if row == null:
		return result
	for child in row.get_children():
		if child is Button:
			result.append(child)
	return result

func _button_by_text_prefix(row: Node, prefix: String) -> Button:
	for child in row.get_children():
		if child is Button and (child as Button).text.begins_with(prefix):
			return child as Button
	return null

func _button_by_exact_text(row: Node, text: String) -> Button:
	for child in row.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
	return null

# --- 1. Загрузчик профессий: реальный контент --------------------------------

func _test_professions_loader_content() -> void:
	_check(_professions_index.size() == 6, "professions: six professions loaded (got %d)" % _professions_index.size())
	var expected := {
		"prof_cook": ["Повар", "N", "hub_kitchen", "heal_hp"],
		"prof_carpenter": ["Плотник", "N", "hub_workshop", "gold"],
		"prof_merchant": ["Торговец", "N", "hub_merchant", "gold"],
		"prof_storyteller": ["Сказитель", "N", "hub_tavern", "morale"],
		"prof_blacksmith": ["Кузнец", "R", "hub_forge", "gold"],
		"prof_herbalist": ["Травник", "R", "hub_infirmary", "heal_hp"]
	}
	var hub_loader = preload("res://scripts/infrastructure/hub_loader.gd").new()
	var hub: Dictionary = hub_loader.load_hub()
	var hub_by_id := {}
	for raw_location in (hub.get("locations", []) as Array):
		if typeof(raw_location) == TYPE_DICTIONARY:
			hub_by_id[String((raw_location as Dictionary).get("id", ""))] = raw_location
	_check(hub_by_id.size() == 10, "professions: hub content has ten locations")
	for profession_id in expected.keys():
		_check(_professions_index.has(profession_id), "professions: %s present" % profession_id)
		if not _professions_index.has(profession_id):
			continue
		var profession: Dictionary = _professions_index[profession_id]
		var want: Array = expected[profession_id]
		_check(String(profession.get("name", "")) == String(want[0]), "professions: %s name" % profession_id)
		_check(String(profession.get("rarity", "")) == String(want[1]), "professions: %s rarity %s" % [profession_id, String(want[1])])
		_check(String(profession.get("hub_location", "")) == String(want[2]), "professions: %s hub_location" % profession_id)
		_check(String((profession.get("output", {}) as Dictionary).get("type", "")) == String(want[3]), "professions: %s output type %s" % [profession_id, String(want[3])])
		_check(not String(profession.get("description", "")).is_empty(), "professions: %s description non-empty" % profession_id)
		var output: Dictionary = profession.get("output", {})
		var apprentice := int(output.get("apprentice", 0))
		var master := int(output.get("master", 0))
		_check(apprentice > 0 and master > apprentice, "professions: %s master output above apprentice (%d/%d)" % [profession_id, apprentice, master])
		_check(not String(output.get("label", "")).strip_edges().is_empty(), "professions: %s output label" % profession_id)
		var discount: Dictionary = profession.get("training_discount_percent", {})
		_check(int(discount.get("master", -1)) >= int(discount.get("apprentice", -1)), "professions: %s discount master >= apprentice" % profession_id)
		var quotes: Array = profession.get("quotes", [])
		var bios: Array = profession.get("bios", [])
		_check(quotes.size() >= 2 and quotes.size() <= ProfessionsLoader.MAX_QUOTES, "professions: %s has original quotes (%d)" % [profession_id, quotes.size()])
		_check(bios.size() >= 1 and bios.size() <= ProfessionsLoader.MAX_BIOS, "professions: %s has bio templates" % profession_id)
		_check(_all_strings(quotes) and _all_strings(bios), "professions: %s quotes/bios are non-empty strings" % profession_id)
		var icon := String(profession.get("icon", ""))
		_check(icon == profession_id, "professions: %s icon matches profession id" % profession_id)
		_check(ProceduralArt.icon_asset_path(icon) != "", "professions: %s icon exists in assets" % profession_id)
		_check(ProceduralArt.citizen_portrait_path(profession_id, String(profession.get("rarity", "N"))) != "", "professions: %s portrait asset exists" % profession_id)
		_check(ProceduralArt.citizen_sprite_path(profession_id, String(profession.get("rarity", "N"))) != "", "professions: %s sprite asset exists" % profession_id)
		_check(hub_by_id.has(String(profession.get("hub_location", ""))), "professions: %s hub location exists in hub content" % profession_id)
		if hub_by_id.has(String(profession.get("hub_location", ""))):
			var location: Dictionary = hub_by_id[String(profession.get("hub_location", ""))]
			_check(int(location.get("work_slots", 0)) >= 1, "professions: %s location has work slots" % profession_id)
	_check(int(_professions.get("max_residents", 0)) == 30, "professions: max_residents 30")
	_check(int(_progression.get("mastery_max", 0)) == 100 and int(_progression.get("mastery_day_gain", 0)) == 10, "professions: mastery progression 100/10")
	_check(int(_progression.get("master_threshold", 0)) == 40, "professions: master threshold 40")
	_check(int(_progression.get("combat_train_cost_gold", 0)) == 120 and int(_progression.get("promote_cost_gold", 0)) == 60, "professions: training costs 120/60")
	_check(int(_progression.get("training_discount_cap_percent", 0)) == 50, "professions: training discount cap 50")
	_check(int((_progression.get("duplicate_gold", {}) as Dictionary).get("N", -1)) == 5 and int((_progression.get("duplicate_gold", {}) as Dictionary).get("R", -1)) == 10, "professions: duplicate gold N/R 5/10")
	_check(int((_progression.get("mastery_duplicate_gain", {}) as Dictionary).get("N", -1)) == 10 and int((_progression.get("mastery_duplicate_gain", {}) as Dictionary).get("R", -1)) == 20, "professions: duplicate mastery gain N/R 10/20")
	_check(int(_talent_config.get("class_chance_percent", -1)) == 60, "professions: talent class chance 60%")
	var class_ids: Array = _talent_config.get("class_ids", [])
	_check(class_ids.size() == 5 and class_ids.has("class_warrior") and class_ids.has("class_guardian"), "professions: five combat classes in talent config")
	for class_id in class_ids:
		_check(_class_names.has(String(class_id)), "professions: talent class %s exists in RPG catalogs" % String(class_id))

func _all_strings(raw: Variant) -> bool:
	if typeof(raw) != TYPE_ARRAY:
		return false
	for entry in (raw as Array):
		if typeof(entry) != TYPE_STRING or String(entry).strip_edges().is_empty():
			return false
	return true

func _professions_root() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/professions.json"))

func _write_json(path: String, payload: Variant) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _expect_professions_invalid(root: Variant, label: String, expected_fragment: String = "") -> void:
	if not _write_json(TMP_PROFESSIONS_PATH, root):
		_check(false, "professions invalid (%s): fixture written" % label)
		return
	var loader = ProfessionsLoader.new()
	var loaded: Dictionary = loader.load_professions(TMP_PROFESSIONS_PATH)
	_check(loaded.is_empty(), "professions invalid (%s): rejected" % label)
	if not expected_fragment.is_empty():
		_check(loader.last_error.contains(expected_fragment), "professions invalid (%s): error mentions '%s' (got: %s)" % [label, expected_fragment, loader.last_error])

func _test_professions_loader_invalid() -> void:
	var loader = ProfessionsLoader.new()
	_check(loader.load_professions("user://civilians_professions_tests/missing.json").is_empty() and loader.last_error.contains("не найден"), "professions invalid: missing file rejected")
	var file := FileAccess.open(TMP_PROFESSIONS_PATH, FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	_check(loader.load_professions(TMP_PROFESSIONS_PATH).is_empty() and loader.last_error.contains("JSON"), "professions invalid: bad JSON rejected")
	_expect_professions_invalid([], "root not object", "объектом")
	var base: Dictionary = _professions_root()
	var schema_two := base.duplicate(true)
	schema_two["schema_version"] = 2
	_expect_professions_invalid(schema_two, "wrong schema", "schema_version")
	var unknown_root := base.duplicate(true)
	unknown_root["extra"] = true
	_expect_professions_invalid(unknown_root, "unknown root field", "неизвестное поле")
	var missing_root := base.duplicate(true)
	missing_root.erase("talent")
	_expect_professions_invalid(missing_root, "missing root field", "talent")
	var bad_max := base.duplicate(true)
	bad_max["max_residents"] = 0
	_expect_professions_invalid(bad_max, "max_residents zero", "max_residents")
	var bad_max_high := base.duplicate(true)
	bad_max_high["max_residents"] = 1001
	_expect_professions_invalid(bad_max_high, "max_residents high", "max_residents")
	var bad_max_over_schema := base.duplicate(true)
	bad_max_over_schema["max_residents"] = ProfessionsLoader.MAX_RESIDENTS_LIMIT + 1
	_expect_professions_invalid(bad_max_over_schema, "max_residents above schema limit", "max_residents")
	_check(ProfessionsLoader.MAX_RESIDENTS_LIMIT == SaveManagerScript.MAX_RESIDENTS, "professions loader: resident limit matches SaveManager schema")
	# progression
	var prog_unknown := base.duplicate(true)
	prog_unknown["progression"]["extra"] = 1
	_expect_professions_invalid(prog_unknown, "progression unknown field", "progression")
	var prog_missing := base.duplicate(true)
	(prog_missing["progression"] as Dictionary).erase("mastery_max")
	_expect_professions_invalid(prog_missing, "progression missing field", "mastery_max")
	var prog_threshold := base.duplicate(true)
	prog_threshold["progression"]["master_threshold"] = 101
	_expect_professions_invalid(prog_threshold, "master_threshold above max", "master_threshold")
	var prog_train := base.duplicate(true)
	prog_train["progression"]["combat_train_cost_gold"] = 0
	_expect_professions_invalid(prog_train, "combat_train_cost_gold zero", "combat_train_cost_gold")
	var prog_cap := base.duplicate(true)
	prog_cap["progression"]["training_discount_cap_percent"] = 101
	_expect_professions_invalid(prog_cap, "discount cap over 100", "training_discount_cap_percent")
	var prog_dup := base.duplicate(true)
	prog_dup["progression"]["duplicate_gold"] = {"N": 5}
	_expect_professions_invalid(prog_dup, "duplicate_gold missing R", "R")
	var prog_dup_unknown := base.duplicate(true)
	prog_dup_unknown["progression"]["duplicate_gold"] = {"N": 5, "R": 10, "SR": 1}
	_expect_professions_invalid(prog_dup_unknown, "duplicate_gold unknown rarity", "неизвестная редкость")
	var prog_dup_neg := base.duplicate(true)
	prog_dup_neg["progression"]["duplicate_gold"] = {"N": -1, "R": 10}
	_expect_professions_invalid(prog_dup_neg, "duplicate_gold negative", "duplicate_gold.N")
	# talent
	var talent_chance := base.duplicate(true)
	talent_chance["talent"]["class_chance_percent"] = 101
	_expect_professions_invalid(talent_chance, "talent chance over 100", "class_chance_percent")
	var talent_empty := base.duplicate(true)
	talent_empty["talent"]["class_ids"] = []
	_expect_professions_invalid(talent_empty, "talent empty classes", "class_ids")
	var talent_bad := base.duplicate(true)
	talent_bad["talent"]["class_ids"] = ["class_warrior", "Bad Class"]
	_expect_professions_invalid(talent_bad, "talent bad class id", "class_ids")
	var talent_dup := base.duplicate(true)
	talent_dup["talent"]["class_ids"] = ["class_warrior", "class_warrior"]
	_expect_professions_invalid(talent_dup, "talent duplicate class", "дублирующийся")
	# professions
	var not_array := base.duplicate(true)
	not_array["professions"] = {}
	_expect_professions_invalid(not_array, "professions not array", "массивом")
	var empty_list := base.duplicate(true)
	empty_list["professions"] = []
	_expect_professions_invalid(empty_list, "professions empty", "пуст")
	var first: Dictionary = (base["professions"] as Array)[0]
	var profession_cases: Array = []
	var c1: Dictionary = base.duplicate(true); (c1["professions"] as Array)[0] = "not object"; profession_cases.append([c1, "profession not object", "объектом"])
	var c2: Dictionary = base.duplicate(true); ((c2["professions"] as Array)[0] as Dictionary)["extra"] = 1; profession_cases.append([c2, "profession unknown field", "неизвестное поле"])
	var c3: Dictionary = base.duplicate(true); ((c3["professions"] as Array)[0] as Dictionary).erase("icon"); profession_cases.append([c3, "profession missing icon", "icon"])
	var c4: Dictionary = base.duplicate(true); ((c4["professions"] as Array)[0] as Dictionary)["id"] = "Bad Id"; profession_cases.append([c4, "profession bad id", "slug"])
	var c5: Dictionary = base.duplicate(true); ((c5["professions"] as Array)[0] as Dictionary)["rarity"] = "SR"; profession_cases.append([c5, "profession bad rarity", "N или R"])
	var c6: Dictionary = base.duplicate(true); ((c6["professions"] as Array)[0] as Dictionary)["hub_location"] = ""; profession_cases.append([c6, "profession empty hub location", "hub_location"])
	var c7: Dictionary = base.duplicate(true); ((c7["professions"] as Array)[0] as Dictionary)["output"] = {"type": "dance", "apprentice": 1, "master": 2, "label": "x"}; profession_cases.append([c7, "profession bad output type", "output.type"])
	var c8: Dictionary = base.duplicate(true); ((c8["professions"] as Array)[0] as Dictionary)["output"] = {"type": "gold", "apprentice": 5, "master": 2, "label": "x"}; profession_cases.append([c8, "profession master output below apprentice", "output.master"])
	var c9: Dictionary = base.duplicate(true); ((c9["professions"] as Array)[0] as Dictionary)["output"] = {"type": "gold", "apprentice": 5, "master": 10, "label": ""}; profession_cases.append([c9, "profession empty output label", "output.label"])
	var c10: Dictionary = base.duplicate(true); ((c10["professions"] as Array)[0] as Dictionary)["quotes"] = []; profession_cases.append([c10, "profession empty quotes", "quotes"])
	var c11: Dictionary = base.duplicate(true); ((c11["professions"] as Array)[0] as Dictionary)["training_discount_percent"] = {"apprentice": 30, "master": 10}; profession_cases.append([c11, "profession discount master below apprentice", "training_discount_percent"])
	var c12: Dictionary = base.duplicate(true); ((c12["professions"] as Array)[0] as Dictionary)["training_discount_percent"] = {"apprentice": 101, "master": 101}; profession_cases.append([c12, "profession discount over 100", "training_discount_percent"])
	var c13: Dictionary = base.duplicate(true); ((c13["professions"] as Array)[0] as Dictionary)["name"] = "  "; profession_cases.append([c13, "profession empty name", "name"])
	for entry in profession_cases:
		_expect_professions_invalid(entry[0], String(entry[1]), String(entry[2]))
	var dup: Dictionary = base.duplicate(true)
	var duplicated: Dictionary = first.duplicate(true)
	(dup["professions"] as Array).append(duplicated)
	_expect_professions_invalid(dup, "duplicate profession id", "дублирующийся id профессии")
	var shared_location: Dictionary = base.duplicate(true)
	var second_profession: Dictionary = ((base["professions"] as Array)[1] as Dictionary).duplicate(true)
	second_profession["id"] = "prof_cook_extra"
	second_profession["icon"] = "prof_cook_extra"
	second_profession["hub_location"] = String(first.get("hub_location", ""))
	(shared_location["professions"] as Array).append(second_profession)
	_expect_professions_invalid(shared_location, "two professions share hub location", "уже занята")
	# Слишком много профессий.
	var many: Dictionary = base.duplicate(true)
	many["professions"] = []
	for i in range(ProfessionsLoader.MAX_PROFESSIONS + 1):
		var item: Dictionary = first.duplicate(true)
		item["id"] = "prof_%02d" % i
		(many["professions"] as Array).append(item)
	_expect_professions_invalid(many, "too many professions", "больше")

# --- 2. Hub loader: рабочие места и действия ---------------------------------

func _base_hub_root() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/hub_locations.json"))

func _test_hub_loader_work_slots() -> void:
	var hub_loader = preload("res://scripts/infrastructure/hub_loader.gd").new()
	var real: Dictionary = hub_loader.load_hub()
	var by_id := {}
	for raw_location in (real.get("locations", []) as Array):
		by_id[String((raw_location as Dictionary).get("id", ""))] = raw_location
	_check(int((by_id["hub_kitchen"] as Dictionary).get("work_slots", 0)) == 2, "hub loader: kitchen has 2 work slots")
	_check(int((by_id["hub_tavern"] as Dictionary).get("work_slots", 0)) == 1, "hub loader: tavern has 1 work slot")
	_check(String((by_id["hub_kitchen"] as Dictionary).get("action", "")) == "craft", "hub loader: kitchen action craft")
	_check(String((by_id["hub_kitchen"] as Dictionary).get("icon", "")) == "hub_kitchen", "hub loader: kitchen icon")
	_check(int((by_id["hub_tower_gate"] as Dictionary).get("work_slots", 0)) == 0, "hub loader: tower gate has no work slots")
	# Старый файл без work_slots/action craft остаётся валидным (значения по умолчанию).
	var legacy: Dictionary = _base_hub_root()
	var legacy_locations: Array = []
	for raw_location in (legacy["locations"] as Array):
		if String((raw_location as Dictionary).get("id", "")) in ["hub_summon_circle", "hub_tavern"]:
			var copy: Dictionary = (raw_location as Dictionary).duplicate(true)
			copy.erase("work_slots")
			legacy_locations.append(copy)
	legacy["locations"] = legacy_locations
	_write_json(TMP_PROFESSIONS_PATH, legacy)
	var legacy_loaded: Dictionary = hub_loader.load_hub(TMP_PROFESSIONS_PATH)
	_check(not legacy_loaded.is_empty(), "hub loader: legacy file without work_slots accepted (%s)" % hub_loader.last_error)
	if not legacy_loaded.is_empty():
		for raw_location in (legacy_loaded.get("locations", []) as Array):
			_check(int((raw_location as Dictionary).get("work_slots", -1)) == 0, "hub loader: legacy location defaults work_slots to 0")
	# Некорректные work_slots отклоняются.
	var bad_type: Dictionary = _base_hub_root()
	((bad_type["locations"] as Array)[0] as Dictionary)["work_slots"] = "two"
	_write_json(TMP_PROFESSIONS_PATH, bad_type)
	var bad_type_loaded: Dictionary = hub_loader.load_hub(TMP_PROFESSIONS_PATH)
	_check(bad_type_loaded.is_empty() and hub_loader.last_error.contains("work_slots"), "hub loader: non-integer work_slots rejected")
	var bad_range: Dictionary = _base_hub_root()
	((bad_range["locations"] as Array)[0] as Dictionary)["work_slots"] = 9
	_write_json(TMP_PROFESSIONS_PATH, bad_range)
	var bad_range_loaded: Dictionary = hub_loader.load_hub(TMP_PROFESSIONS_PATH)
	_check(bad_range_loaded.is_empty() and hub_loader.last_error.contains("work_slots"), "hub loader: work_slots above max rejected")
	_check(InputAdapter.CMD_HUB_CITIZEN_ASSIGN == "hub_citizen_assign" and InputAdapter.CMD_HUB_CITIZEN_UNASSIGN == "hub_citizen_unassign", "input: citizen assign command constants")
	var formatter = HubFormatter.new()
	var craft_buttons: Array[Dictionary] = formatter.action_buttons("craft")
	_check(craft_buttons.size() == 2 and String(craft_buttons[0].get("command", "")) == InputAdapter.CMD_HUB_CITIZEN_ASSIGN and String(craft_buttons[1].get("command", "")) == InputAdapter.CMD_HUB_CITIZEN_UNASSIGN, "hub formatter: craft actions assign/unassign")
	for button in craft_buttons:
		_check(ProceduralArt.icon_asset_path(String(button.get("icon", ""))) != "", "hub formatter: craft action icon exists")

# --- 3. Генератор обывателей ---------------------------------------------------

func _citizen_options(talent_type: String = "class", class_id: String = "class_warrior") -> Dictionary:
	return {
		"talent": _talent_config,
		"class_names": _class_names,
		"force_talent_type": talent_type,
		"force_class_id": class_id
	}

func _test_citizen_generator() -> void:
	var generator = CitizenGenerator.new()
	var cook: Dictionary = _professions_index["prof_cook"]
	var input_copy: Dictionary = cook.duplicate(true)
	var config_copy: Dictionary = _hero_config.duplicate(true)
	var first: Dictionary = generator.generate(777, cook, _hero_config, _citizen_options("class", "class_mage"))
	_check(bool(first.get("ok", false)), "citizen: generation ok (%s)" % String(first.get("error", "")))
	_check(cook == input_copy and _hero_config == config_copy, "citizen: inputs not mutated")
	if not bool(first.get("ok", false)):
		return
	var resident: Dictionary = first["resident"]
	var second: Dictionary = generator.generate(777, cook, _hero_config, _citizen_options("class", "class_mage"))
	_check(bool(second.get("ok", false)) and JSON.stringify(second["resident"]) == JSON.stringify(resident), "citizen: deterministic by seed")
	var other: Dictionary = generator.generate(778, cook, _hero_config, _citizen_options("class", "class_mage"))
	_check(bool(other.get("ok", false)) and String((other["resident"] as Dictionary).get("id", "")) != String(resident.get("id", "")), "citizen: different seed -> different id")
	var resident_id := String(resident.get("id", ""))
	_check(resident_id.begins_with("civ_") and resident_id.length() == 12, "citizen: id civ_<8hex> (got %s)" % resident_id)
	var resident_name := String(resident.get("name", ""))
	_check(resident_name.length() >= 3 and resident_name.length() <= 12, "citizen: generated name length 3..12 (got '%s')" % resident_name)
	_check(not (_hero_config.get("forbidden_names", []) as Array).has(resident_name), "citizen: name not in forbidden list")
	_check(String(resident.get("profession_id", "")) == "prof_cook" and String(resident.get("rarity", "")) == "N", "citizen: profession and rarity from content")
	_check(int(resident.get("mastery", -1)) == 0 and String(resident.get("mastery_level", "")) == "apprentice", "citizen: starts as apprentice with zero mastery")
	var talent: Dictionary = resident.get("talent", {})
	_check(String(talent.get("type", "")) == "class" and String(talent.get("class_id", "")) == "class_mage" and String(talent.get("label", "")) == "Маг", "citizen: forced class talent recorded")
	var life_model = CharacterLifeModel.new()
	var life_result: Dictionary = life_model.validate(resident.get("life", null), resident_id)
	_check(bool(life_result.get("ok", false)), "citizen: life profile valid (%s)" % String(life_result.get("error", "")))
	if bool(life_result.get("ok", false)):
		var life: Dictionary = life_result["life"]
		var personality: Dictionary = life["personality"]
		_check(not String(personality.get("bio", "")).is_empty(), "citizen: life bio non-empty")
		_check(not (personality.get("strengths", []) as Array).is_empty(), "citizen: life strengths chosen")
		_check(not (personality.get("weaknesses", []) as Array).is_empty(), "citizen: life weaknesses chosen")
		_check(not (personality.get("preferences", []) as Array).is_empty(), "citizen: life preferences chosen")
		_check((life.get("goals", []) as Array).is_empty() and (life.get("memories", []) as Array).is_empty() and (life.get("relationships", {}) as Dictionary).is_empty(), "citizen: neutral goals/memories/relationships")
		_check(int((life["state"] as Dictionary).get("mood", -1)) == 50, "citizen: default state")
	var appearance: Dictionary = resident.get("appearance", {})
	_check(generator.validate_appearance(appearance).is_empty(), "citizen: appearance valid for procedural portrait")
	_check(typeof(resident.get("generation_seed", null)) != TYPE_NIL and int(resident["generation_seed"]) == 777, "citizen: generation seed stored")
	# Ремесленная предрасположенность.
	var craft_result: Dictionary = generator.generate(901, cook, _hero_config, _citizen_options("craft"))
	_check(bool(craft_result.get("ok", false)), "citizen: craft talent generation ok")
	if bool(craft_result.get("ok", false)):
		var craft_talent: Dictionary = (craft_result["resident"] as Dictionary).get("talent", {})
		_check(String(craft_talent.get("type", "")) == "craft" and String(craft_talent.get("craft_id", "")) == "prof_cook" and String(craft_talent.get("label", "")).contains("Повар"), "citizen: craft talent points to profession")
	# Случайная предрасположенность: оба типа встречаются на серии seed.
	var saw_class := false
	var saw_craft := false
	var seen_ids := {}
	var seen_names := {}
	for seed_value in range(1, 41):
		var generated: Dictionary = generator.generate(seed_value, _professions_index["prof_blacksmith"], _hero_config, {"talent": _talent_config, "class_names": _class_names})
		if not bool(generated.get("ok", false)):
			continue
		var r: Dictionary = generated["resident"]
		seen_ids[String(r.get("id", ""))] = true
		seen_names[String(r.get("name", ""))] = true
		var t: Dictionary = r.get("talent", {})
		if String(t.get("type", "")) == "class":
			saw_class = true
			_check((_talent_config.get("class_ids", []) as Array).has(String(t.get("class_id", ""))), "citizen: random class talent within configured classes")
		elif String(t.get("type", "")) == "craft":
			saw_craft = true
		_check(String(r.get("rarity", "")) == "R", "citizen: blacksmith rarity R")
	_check(saw_class and saw_craft, "citizen: random talent produces both classes and craft over 40 seeds")
	_check(seen_ids.size() == 40, "citizen: ids unique over 40 seeds")
	_check(seen_names.size() >= 20, "citizen: names vary over 40 seeds (%d unique)" % seen_names.size())
	# Ошибки генератора.
	_check(not bool(generator.generate(1, {}, _hero_config, _citizen_options()).get("ok", true)), "citizen: empty profession rejected")
	var bad_profession: Dictionary = cook.duplicate(true)
	bad_profession["rarity"] = "SSR"
	_check(not bool(generator.generate(1, bad_profession, _hero_config, _citizen_options()).get("ok", true)), "citizen: bad profession rarity rejected")
	_check(not bool(generator.generate(1, cook, {}, _citizen_options()).get("ok", true)), "citizen: missing generator config rejected")
	var no_classes: Dictionary = _citizen_options()
	no_classes["talent"] = {"class_chance_percent": 100, "class_ids": []}
	no_classes["class_names"] = {}
	_check(not bool(generator.generate(1, cook, _hero_config, no_classes).get("ok", true)), "citizen: no classes available rejected")
	# Валидатор контента.
	var service = CivilianService.new()
	var record: Dictionary = service.validate_resident_record(resident)
	_check(bool(record.get("ok", false)), "citizen: record passes SaveManager-level validation (%s)" % String(record.get("error", "")))
	var content_check: Dictionary = service.validate_with_content(resident, _professions_index)
	_check(bool(content_check.get("ok", false)), "citizen: record matches professions content (%s)" % String(content_check.get("error", "")))
	var wrong_rarity: Dictionary = resident.duplicate(true)
	wrong_rarity["rarity"] = "R"
	_check(not bool(service.validate_with_content(wrong_rarity, _professions_index).get("ok", true)), "citizen: content validator rejects rarity mismatch")
	var unknown_profession: Dictionary = resident.duplicate(true)
	unknown_profession["profession_id"] = "prof_unknown"
	_check(not bool(service.validate_with_content(unknown_profession, _professions_index).get("ok", true)), "citizen: content validator rejects unknown profession")
	# Процедурная графика: нормализация профессии/редкости (регистр, пробелы).
	_check(ProceduralArt.citizen_portrait("PROF_COOK", "r").get_data() == ProceduralArt.citizen_portrait("prof_cook", "R").get_data(), "citizen art: portrait normalizes profession case and rarity")
	_check(ProceduralArt.citizen_sprite(" Prof_Cook ", "r").get_data() == ProceduralArt.citizen_sprite("prof_cook", "R").get_data(), "citizen art: sprite normalizes profession case and rarity")
	_check(ProceduralArt.citizen_portrait("prof_cook", "SSR").get_data() == ProceduralArt.citizen_portrait("prof_cook", "N").get_data(), "citizen art: unsupported rarity falls back to N")

# --- 4. Призыв: контент и сервис ----------------------------------------------

func _real_banners_root() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/gacha_banners.json"))

func _expect_banner_with_professions(banners: Array, label: String, expected_fragment: String = "") -> void:
	_write_json(TMP_BANNERS_PATH, {"schema_version": 1, "banners": banners})
	var loader = GachaContentLoader.new()
	var loaded: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TMP_BANNERS_PATH)
	_check(loaded.is_empty(), "gacha loader civilians (%s): rejected" % label)
	if not expected_fragment.is_empty():
		_check(loader.last_error.contains(expected_fragment), "gacha loader civilians (%s): error mentions '%s' (got: %s)" % [label, expected_fragment, loader.last_error])

func _test_gacha_content_civilian() -> void:
	var base: Dictionary = _real_banners_root()
	var hero_banner: Dictionary = {}
	var civilian: Dictionary = {}
	for raw_banner in (base["banners"] as Array):
		if typeof(raw_banner) != TYPE_DICTIONARY:
			continue
		if String((raw_banner as Dictionary).get("category", "")) == "civilian":
			civilian = raw_banner
		else:
			hero_banner = raw_banner
	_check(not hero_banner.is_empty() and not civilian.is_empty(), "gacha loader civilians: found hero and civilian banners by category")
	# Категория по умолчанию — hero (обратная совместимость).
	var legacy_hero: Dictionary = hero_banner.duplicate(true)
	legacy_hero.erase("category")
	legacy_hero.erase("pity_rarity")
	_write_json(TMP_BANNERS_PATH, {"schema_version": 1, "banners": [legacy_hero]})
	var loader = GachaContentLoader.new()
	var legacy_loaded: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TMP_BANNERS_PATH)
	_check(not legacy_loaded.is_empty(), "gacha loader: hero banner without category defaults to hero (%s)" % loader.last_error)
	if not legacy_loaded.is_empty():
		var normalized: Dictionary = (legacy_loaded["banners"] as Array)[0]
		_check(String(normalized.get("category", "")) == "hero" and String(normalized.get("pity_rarity", "")) == "SR", "gacha loader: defaults hero/SR")
	var bad_category: Dictionary = hero_banner.duplicate(true)
	bad_category["category"] = "monsters"
	_expect_banner_with_professions([bad_category], "unknown category", "category")
	var bad_pity_rarity: Dictionary = civilian.duplicate(true)
	bad_pity_rarity["pity_rarity"] = "MYTHIC"
	_expect_banner_with_professions([bad_pity_rarity], "unknown pity_rarity", "pity_rarity")
	var hero_id_in_civilian: Dictionary = civilian.duplicate(true)
	hero_id_in_civilian["pool"] = [{"hero_id": "g101", "rarity": "N"}]
	_expect_banner_with_professions([hero_id_in_civilian], "hero_id in civilian pool", "hero_id")
	var unknown_profession: Dictionary = civilian.duplicate(true)
	unknown_profession["pool"] = [{"profession_id": "prof_unknown", "rarity": "N"}, {"profession_id": "prof_cook", "rarity": "N"}, {"profession_id": "prof_blacksmith", "rarity": "R"}]
	_expect_banner_with_professions([unknown_profession], "unknown profession", "неизвестная профессия")
	var rarity_mismatch: Dictionary = civilian.duplicate(true)
	rarity_mismatch["pool"] = [{"profession_id": "prof_cook", "rarity": "R"}]
	_expect_banner_with_professions([rarity_mismatch], "profession rarity mismatch", "не совпадает")
	var duplicate_profession: Dictionary = civilian.duplicate(true)
	duplicate_profession["pool"] = [{"profession_id": "prof_cook", "rarity": "N"}, {"profession_id": "prof_cook", "rarity": "N"}]
	_expect_banner_with_professions([duplicate_profession], "duplicate profession", "дважды")
	var pity_without_r: Dictionary = civilian.duplicate(true)
	pity_without_r["rarity_rates"] = {"N": 100}
	pity_without_r["pool"] = [{"profession_id": "prof_cook", "rarity": "N"}]
	_expect_banner_with_professions([pity_without_r], "civilian pity R without R rate", "pity R+")
	var pool_missing_rarity: Dictionary = civilian.duplicate(true)
	pool_missing_rarity["rarity_rates"] = {"N": 70, "R": 30, "SR": 1}
	_expect_banner_with_professions([pool_missing_rarity], "civilian rate rarity without pool", "нет обывателей в пуле")
	var pity_n_rarity: Dictionary = civilian.duplicate(true)
	pity_n_rarity["pity_rarity"] = "N"
	_expect_banner_with_professions([pity_n_rarity], "pity_rarity N cannot guarantee", "pity_rarity N")
	var missing_professions_path: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", "res://data/gacha_banners.json", "user://civilians_professions_tests/no_professions.json")
	_check(missing_professions_path.is_empty() and loader.last_error.contains("профессии"), "gacha loader: missing professions content rejected for civilian banner")
	# Обратная совместимость: без профессий hero-баннеры продолжают грузиться.
	_write_json(TMP_BANNERS_PATH, {"schema_version": 1, "banners": [hero_banner]})
	var hero_only_no_professions: Dictionary = loader.load_content("res://data/heroes.json", "res://data/gacha_heroes.json", TMP_BANNERS_PATH, "user://civilians_professions_tests/no_professions.json")
	_check(not hero_only_no_professions.is_empty() and (hero_only_no_professions.get("banners", []) as Array).size() == 1, "gacha loader: hero banners load even if professions file is missing (%s)" % loader.last_error)

func _civilian_banner(session: GameSession, banner_id: String = "") -> Dictionary:
	var content: Dictionary = session.get_gacha_content()
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) != TYPE_ARRAY:
		return {}
	for raw_banner in (raw_banners as Array):
		if typeof(raw_banner) != TYPE_DICTIONARY:
			continue
		var banner: Dictionary = raw_banner
		if not banner_id.is_empty():
			if String(banner.get("id", "")) == banner_id:
				return banner
			continue
		if String(banner.get("category", "hero")) == "civilian":
			return banner
	return {}

func _hero_banner(session: GameSession) -> Dictionary:
	var content: Dictionary = session.get_gacha_content()
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) != TYPE_ARRAY:
		return {}
	for raw_banner in (raw_banners as Array):
		if typeof(raw_banner) == TYPE_DICTIONARY and String((raw_banner as Dictionary).get("category", "hero")) == "hero":
			return raw_banner
	return {}

func _find_pity_seed(banner: Dictionary, service: GachaService, desired_count: int = 10) -> int:
	for seed_value in range(1, 400):
		var roll: Dictionary = service.roll_batch(banner, service.default_state(), desired_count, seed_value)
		if not bool(roll.get("ok", false)):
			continue
		var results: Array = roll.get("results", [])
		if results.size() == desired_count and String((results[desired_count - 1] as Dictionary).get("pity", "")) == "sr_plus":
			return seed_value
	return 0

func _test_gacha_service_civilian_pool() -> void:
	var session = _new_unlocked_session()
	var banner := _civilian_banner(session)
	_check(not banner.is_empty(), "gacha service: real civilian banner available")
	if banner.is_empty():
		return
	var service = GachaService.new()
	var roll: Dictionary = service.roll_batch(banner, service.default_state(), 10, 123456)
	_check(bool(roll.get("ok", false)), "gacha service: civilian roll ok (%s)" % String(roll.get("error", "")))
	if bool(roll.get("ok", false)):
		var results: Array = roll.get("results", [])
		_check(results.size() == 10, "gacha service: ten civilian results")
		var all_professions := true
		var all_hero_keys_absent := true
		for raw_entry in results:
			var entry: Dictionary = raw_entry
			if not _professions_index.has(String(entry.get("profession_id", ""))):
				all_professions = false
			if entry.has("hero_id"):
				all_hero_keys_absent = false
			if not ["N", "R"].has(String(entry.get("rarity", ""))):
				all_professions = false
		_check(all_professions, "gacha service: results carry known profession_id and N/R rarity")
		_check(all_hero_keys_absent, "gacha service: civilian results omit hero_id")
		var state: Dictionary = roll.get("state", {})
		var banners_state: Dictionary = state.get("banners", {})
		_check(banners_state.has("banner_foothold_call"), "gacha service: civilian banner counter recorded")
		# Гарантия R+ на 10-м призыве.
		var pity_seed := _find_pity_seed(banner, service, 10)
		_check(pity_seed != 0, "gacha service: found deterministic seed with R+ guarantee on pull 10")
		if pity_seed != 0:
			var pity_roll: Dictionary = service.roll_batch(banner, service.default_state(), 10, pity_seed)
			var pity_results: Array = pity_roll.get("results", [])
			var last: Dictionary = pity_results[9]
			_check(String(last.get("rarity", "")) == "R" and String(last.get("pity", "")) == "sr_plus", "gacha service: 10th civilian pull guaranteed R")
			var first_nine_n := true
			for i in range(9):
				if String((pity_results[i] as Dictionary).get("rarity", "")) != "N":
					first_nine_n = false
			_check(first_nine_n, "gacha service: pity seed yields N on pulls 1..9")
	# Ручной баннер с profession pool и без SR/SSR.
	var custom := {
		"id": "custom_civ",
		"category": "civilian",
		"pity_rarity": "R",
		"rarity_rates": {"N": 99, "R": 1},
		"pity": {"sr_plus_pulls": 3, "ssr_pulls": 0},
		"pool": [{"profession_id": "prof_cook", "rarity": "N"}, {"profession_id": "prof_blacksmith", "rarity": "R"}]
	}
	var custom_roll: Dictionary = service.roll_batch(custom, service.default_state(), 3, 5)
	_check(bool(custom_roll.get("ok", false)), "gacha service: custom civilian banner roll ok")
	if bool(custom_roll.get("ok", false)):
		var custom_results: Array = custom_roll.get("results", [])
		_check(String((custom_results[2] as Dictionary).get("rarity", "")) == "R" and String((custom_results[2] as Dictionary).get("pity", "")) == "sr_plus", "gacha service: custom pity guarantees R at threshold 3")
	# Независимые счётчики: призыв на баннере обывателей не меняет счётчики героев.
	var hero_banner := _hero_banner(session)
	var state_after_civ: Dictionary = customer_default_state(service)
	var civ_roll: Dictionary = service.roll_batch(banner, state_after_civ, 10, 321)
	var hero_roll: Dictionary = service.roll_batch(hero_banner, civ_roll.get("state", {}), 1, 77)
	var final_state: Dictionary = hero_roll.get("state", {})
	var hero_pity: Dictionary = service.banner_pity("banner_tower_call", final_state)
	var civ_pity: Dictionary = service.banner_pity("banner_foothold_call", final_state)
	_check(int(hero_pity.get("pulls_since_sr_plus", -1)) == 1, "gacha service: hero pity counts only hero pulls (got %s)" % str(hero_pity))
	_check(int(civ_pity.get("pulls_since_sr_plus", -1)) == int(civ_roll.get("state", {}).get("banners", {}).get("banner_foothold_call", {}).get("pulls_since_sr_plus", -2)), "gacha service: civilian pity unaffected by hero pulls")

func customer_default_state(service: GachaService) -> Dictionary:
	return service.default_state()

# --- 5. GameSession: призыв обывателей ---------------------------------------

func _test_summon_civilians() -> void:
	# Гейтинг: в одиночной фазе призыв обывателей закрыт и ничего не меняет.
	var solo = GameSession.new("", MemorySaveRepository.new())
	solo.new_game_seed = 424242
	solo.load_or_create()
	solo.gold = 1000
	var solo_before := _snapshot(solo)
	var locked: Dictionary = solo.summon_civilians("", false, 1)
	_check(not bool(locked.get("ok", true)) and String(locked.get("reason", "")) == "guild_locked", "summon civilians: guild locked in solo phase")
	_check(_snapshot(solo) == solo_before, "summon civilians: locked leaves state unchanged")
	var locked_assign: Dictionary = solo.assign_first_unassigned_at("hub_merchant")
	_check(not bool(locked_assign.get("ok", true)) and String(locked_assign.get("reason", "")) == "guild_locked", "assign: guild locked in solo phase")
	# После разблокировки.
	var session = _new_unlocked_session()
	var gold_before: int = session.gold
	var single: Dictionary = session.summon_civilians("", false, 20260101)
	_check(bool(single.get("ok", false)), "summon civilians: single works after unlock (%s)" % String(single.get("reason", "")))
	_check(int(single.get("total_cost", 0)) == 50 and session.gold == gold_before - 50, "summon civilians: single costs 50 gold")
	_check(String(single.get("banner_id", "")) == "banner_foothold_call" and String(single.get("banner_name", "")) == "Клич у Подножия", "summon civilians: default civilian banner resolved")
	_check(int(single.get("count", 0)) == 1 and session.residents.size() == 1, "summon civilians: one resident added")
	_check(int(session.get_residents_summary().get("count", 0)) == 1 and int(session.get_residents_summary().get("limit", 0)) == 30, "summon civilians: residents summary count/limit")
	var resident: Dictionary = session.residents[0]
	_check(String(resident.get("id", "")).begins_with("civ_"), "summon civilians: resident id prefix")
	_check(String((single["results"][0] as Dictionary).get("citizen_id", "")) == String(resident.get("id", "")), "summon civilians: result references resident")
	_check(bool((single["results"][0] as Dictionary).get("is_new", false)) and not bool((single["results"][0] as Dictionary).get("duplicate", true)), "summon civilians: result marked new")
	_check(int(session.gacha_state.get("total_pulls", 0)) == 1, "summon civilians: total pulls incremented")
	_check(int((session.gacha_state.get("banners", {}) as Dictionary).size()) == 1, "summon civilians: banner counter stored")
	# Детерминизм: тот же seed после сброса состояния даёт того же жителя.
	var det_a = _new_unlocked_session()
	var det_b = _new_unlocked_session()
	var ra: Dictionary = det_a.summon_civilians("", false, 555)
	var rb: Dictionary = det_b.summon_civilians("", false, 555)
	_check(bool(ra.get("ok", false)) and bool(rb.get("ok", false)) and JSON.stringify(ra.get("results", [])) == JSON.stringify(rb.get("results", [])), "summon civilians: deterministic by seed")
	# Дубликат: повторный призыв с тем же seed даёт знакомого мастера с прогрессом мастерства.
	var dup_before: int = int(resident.get("mastery", -1))
	var dup_gold_before: int = session.gold
	var duplicate: Dictionary = session.summon_civilians("", false, 20260101)
	_check(bool(duplicate.get("ok", false)), "summon civilians: duplicate pull ok (%s)" % String(duplicate.get("reason", "")))
	_check(session.residents.size() == 1, "summon civilians: duplicate does not add resident")
	_check(int(duplicate.get("duplicate_count", 0)) == 1 and bool((duplicate["results"][0] as Dictionary).get("duplicate", false)), "summon civilians: duplicate flagged")
	var dup_entry: Dictionary = duplicate["results"][0]
	var expected_gain := int((_progression.get("mastery_duplicate_gain", {}) as Dictionary).get(String(resident.get("rarity", "N")), 0))
	_check(int(dup_entry.get("mastery_gain", -1)) == expected_gain, "summon civilians: duplicate grants mastery gain (%d)" % expected_gain)
	_check(int((session.residents[0] as Dictionary).get("mastery", -1)) == dup_before + expected_gain, "summon civilians: resident mastery increased")
	_check(session.gold == dup_gold_before - 50 and int(duplicate.get("duplicate_gold_total", -1)) == 0, "summon civilians: duplicate still costs pull price, no gold compensation before master cap")
	_check(String(dup_entry.get("citizen_name", "")) == String(resident.get("name", "")) and String(dup_entry.get("citizen_id", "")) == String(resident.get("id", "")), "summon civilians: duplicate references existing resident")
	# Дубликат мастера на максимуме мастерства: малая компенсация золотом.
	session.residents[0]["mastery_level"] = "master"
	session.residents[0]["mastery"] = int(_progression.get("mastery_max", 100))
	var master_gold_before: int = session.gold
	var master_dup: Dictionary = session.summon_civilians("", false, 20260101)
	_check(bool(master_dup.get("ok", false)), "summon civilians: master duplicate ok")
	var expected_comp := int((_progression.get("duplicate_gold", {}) as Dictionary).get(String(resident.get("rarity", "N")), 0))
	_check(int(master_dup.get("duplicate_gold_total", -1)) == expected_comp and session.gold == master_gold_before - 50 + expected_comp, "summon civilians: master cap duplicate gives gold compensation (%d)" % expected_comp)
	_check(int(session.residents[0].get("mastery", -1)) == int(_progression.get("mastery_max", 100)), "summon civilians: mastery capped at max")
	# Пакетный призыв ×10.
	var multi_session = _new_unlocked_session()
	var multi_gold_before: int = multi_session.gold
	var multi: Dictionary = multi_session.summon_civilians("", true, 777)
	_check(bool(multi.get("ok", false)), "summon civilians: multi ok (%s)" % String(multi.get("reason", "")))
	_check(int(multi.get("count", 0)) == 10 and int(multi.get("total_cost", 0)) == 450, "summon civilians: multi 10 pulls for 450")
	_check(multi_session.gold == multi_gold_before - 450 + int(multi.get("duplicate_gold_total", 0)), "summon civilians: multi gold accounting")
	_check((multi.get("results", []) as Array).size() == 10, "summon civilians: ten result entries")
	_check(int(multi.get("new_resident_count", 0)) + int(multi.get("duplicate_count", 0)) == 10, "summon civilians: new + duplicate = 10")
	_check(multi_session.residents.size() == int(multi.get("new_resident_count", 0)), "summon civilians: residents match new count")
	var levels := {}
	for raw_resident in multi_session.residents:
		levels[String((raw_resident as Dictionary).get("mastery_level", ""))] = true
	_check(levels.size() == 1 and levels.has("apprentice"), "summon civilians: new residents start as apprentices")
	# Отказ: недостаточно золота — состояние не меняется.
	var poor = _new_unlocked_session()
	poor.gold = 49
	var poor_before := _snapshot(poor)
	var poor_result: Dictionary = poor.summon_civilians("", false, 1)
	_check(not bool(poor_result.get("ok", true)) and String(poor_result.get("reason", "")) == "not_enough_gold", "summon civilians: not enough gold rejected")
	_check(_snapshot(poor) == poor_before, "summon civilians: not enough gold leaves state unchanged")
	poor.gold = 449
	var poor_multi_before := _snapshot(poor)
	var poor_multi: Dictionary = poor.summon_civilians("", true, 1)
	_check(not bool(poor_multi.get("ok", true)) and String(poor_multi.get("reason", "")) == "not_enough_gold", "summon civilians: multi not enough gold rejected")
	_check(_snapshot(poor) == poor_multi_before, "summon civilians: multi rejection leaves state unchanged")
	# Отказ: лимит жителей (30) — пакет откатывается целиком.
	var full = _new_unlocked_session()
	var banner := _civilian_banner(full)
	var probe_roll: Dictionary = full.gacha_service.roll_batch(banner, full.gacha_state, 1, 999)
	var probe_profession := ""
	if bool(probe_roll.get("ok", false)):
		probe_profession = String(((probe_roll["results"] as Array)[0] as Dictionary).get("profession_id", ""))
	var probe_profession_dict: Dictionary = _professions_index.get(probe_profession, {})
	var probe_seed: int = full._citizen_seed_for(999, 0, probe_profession)
	var probe_gen: Dictionary = full.citizen_generator.generate(probe_seed, probe_profession_dict, _hero_config, {"talent": _talent_config, "class_names": _class_names})
	var probe_key := ""
	if bool(probe_gen.get("ok", false)):
		probe_key = full.civilian_service.duplicate_key(probe_profession, (probe_gen["resident"] as Dictionary).get("talent", {}))
	var filler_seed := 10000
	var guard := 0
	while full.residents.size() < 30 and guard < 5000:
		guard += 1
		filler_seed += 1
		var profession_id := String((_professions.get("professions") as Array)[filler_seed % 6].get("id", ""))
		var generated := _generate_resident(full, filler_seed * 13 + 7, profession_id, "class", "class_warrior")
		if generated.is_empty():
			continue
		var key: String = full.civilian_service.duplicate_key(String(generated.get("profession_id", "")), generated.get("talent", {}))
		if key == probe_key:
			continue
		var id_taken := false
		for existing in full.residents:
			if String((existing as Dictionary).get("id", "")) == String(generated.get("id", "")):
				id_taken = true
		if id_taken:
			continue
		full.residents.append(generated)
	_check(full.residents.size() == 30, "summon civilians: thirty filler residents prepared (%d)" % full.residents.size())
	var full_before := _snapshot(full)
	var full_result: Dictionary = full.summon_civilians("", false, 999)
	_check(not bool(full_result.get("ok", true)) and String(full_result.get("reason", "")) == "residents_full", "summon civilians: residents limit rejects new resident (got %s)" % String(full_result.get("reason", "")))
	_check(_snapshot(full) == full_before, "summon civilians: residents_full leaves state unchanged")
	# Категории баннеров: несоответствие категории и неизвестный баннер.
	var mismatch_hero: Dictionary = session.summon_heroes("banner_foothold_call", false, 1)
	_check(not bool(mismatch_hero.get("ok", true)) and String(mismatch_hero.get("reason", "")) == "banner_category_mismatch", "summon heroes: civilian banner rejected as category mismatch")
	var mismatch_civ: Dictionary = session.summon_civilians("banner_tower_call", false, 1)
	_check(not bool(mismatch_civ.get("ok", true)) and String(mismatch_civ.get("reason", "")) == "banner_category_mismatch", "summon civilians: hero banner rejected as category mismatch")
	var unknown_banner: Dictionary = session.summon_civilians("missing_banner", false, 1)
	_check(not bool(unknown_banner.get("ok", true)) and String(unknown_banner.get("reason", "")) == "banner_not_found", "summon civilians: unknown banner rejected")
	# Герои по-прежнему призываются на баннере героев, счётчики независимы.
	var hero_session = _new_unlocked_session()
	var hero_pull: Dictionary = hero_session.summon_heroes("", false, 424242)
	_check(bool(hero_pull.get("ok", false)) and int(hero_pull.get("total_cost", 0)) == 100, "summon heroes: hero banner unchanged after adding civilian banner")
	var civ_pull: Dictionary = hero_session.summon_civilians("", false, 424242)
	_check(bool(civ_pull.get("ok", false)), "summon civilians: civilian banner works alongside hero banner")
	var banners_state: Dictionary = hero_session.gacha_state.get("banners", {})
	_check(banners_state.has("banner_tower_call") and banners_state.has("banner_foothold_call"), "summon: independent pity counters per banner")
	var hero_counter: Dictionary = banners_state.get("banner_tower_call", {})
	var civ_counter: Dictionary = banners_state.get("banner_foothold_call", {})
	_check(int(hero_counter.get("pulls_since_ssr", -1)) == 1 and int(civ_counter.get("pulls_since_ssr", -1)) == 1, "summon: each banner counts its own pulls")
	# Гарантия R на баннере обывателей через сессию (мульти-призыв ×10 с pity-seed).
	var pity_session = _new_unlocked_session()
	var pity_seed := _find_pity_seed(_civilian_banner(pity_session), GachaService.new(), 10)
	_check(pity_seed != 0, "summon civilians: pity seed found")
	if pity_seed != 0:
		pity_session.gold = 1000
		var pity_multi: Dictionary = pity_session.summon_civilians("", true, pity_seed)
		_check(bool(pity_multi.get("ok", false)), "summon civilians: pity multi ok (%s)" % String(pity_multi.get("reason", "")))
		var pity_results: Array = pity_multi.get("results", [])
		_check(pity_results.size() == 10, "summon civilians: pity multi has ten results")
		if pity_results.size() == 10:
			var last_result: Dictionary = pity_results[9]
			_check(String(last_result.get("rarity", "")) == "R" and String(last_result.get("pity", "")) == "sr_plus", "summon civilians: 10th pull guaranteed R with sr_plus marker")
			var last_line := CivilianFormatter.new().format_summon_result(last_result)
			_check(last_line.contains("Гарантия R+!"), "summon civilians: formatter marks R+ guarantee (%s)" % last_line)
		var hero_pity_after: Dictionary = pity_session.gacha_service.banner_pity("banner_tower_call", pity_session.gacha_state)
		_check(int(hero_pity_after.get("pulls_since_sr_plus", -1)) == 0 and int(hero_pity_after.get("pulls_since_ssr", -1)) == 0, "summon civilians: hero pity untouched by civilian multi")

# --- 6. Назначение на рабочие точки и слоты ----------------------------------

func _test_assignment_and_slots() -> void:
	var session = _new_unlocked_session()
	# Два повара (разные таланты) и один торговец.
	var cook_a := _generate_resident(session, 101, "prof_cook", "class", "class_warrior")
	var cook_b := _generate_resident(session, 102, "prof_cook", "class", "class_mage")
	var cook_c := _generate_resident(session, 103, "prof_cook", "craft")
	var merchant_a := _generate_resident(session, 104, "prof_merchant", "craft")
	_check(not cook_a.is_empty() and not cook_b.is_empty() and not cook_c.is_empty() and not merchant_a.is_empty(), "assign: fixtures generated")
	session.residents.append(cook_a)
	session.residents.append(cook_b)
	session.residents.append(cook_c)
	session.residents.append(merchant_a)
	var cook_a_id := String(cook_a.get("id", ""))
	var cook_b_id := String(cook_b.get("id", ""))
	var cook_c_id := String(cook_c.get("id", ""))
	var merchant_id := String(merchant_a.get("id", ""))
	# Назначение по умолчанию — точка профессии.
	var assign_a: Dictionary = session.assign_resident(cook_a_id, "")
	_check(bool(assign_a.get("ok", false)) and String(assign_a.get("location_id", "")) == "hub_kitchen" and String(assign_a.get("location_name", "")) == "Кухня", "assign: defaults to profession workplace")
	_check(String(session.civilian_state.get("assignments", {}).get(cook_a_id, "")) == "hub_kitchen", "assign: stored in civilian state")
	var repeat_assign: Dictionary = session.assign_resident(cook_a_id, "")
	_check(not bool(repeat_assign.get("ok", true)) and String(repeat_assign.get("reason", "")) == "already_assigned", "assign: second assignment rejected as already_assigned")
	var wrong_place: Dictionary = session.assign_resident(cook_b_id, "hub_merchant")
	_check(not bool(wrong_place.get("ok", true)) and String(wrong_place.get("reason", "")) == "not_profession_workplace", "assign: foreign workplace rejected")
	var unknown_place: Dictionary = session.assign_resident(cook_b_id, "hub_nowhere")
	_check(not bool(unknown_place.get("ok", true)) and String(unknown_place.get("reason", "")) == "location_not_found", "assign: unknown location rejected")
	var missing_resident: Dictionary = session.assign_resident("civ_00000000", "")
	_check(not bool(missing_resident.get("ok", true)) and String(missing_resident.get("reason", "")) == "resident_not_found", "assign: unknown resident rejected")
	# Второй повар занимает второй слот кухни (2 места), третий — отказ no_free_slot.
	var assign_b: Dictionary = session.assign_resident(cook_b_id, "hub_kitchen")
	_check(bool(assign_b.get("ok", false)), "assign: second cook takes second slot")
	var assign_c: Dictionary = session.assign_resident(cook_c_id, "hub_kitchen")
	_check(not bool(assign_c.get("ok", true)) and String(assign_c.get("reason", "")) == "no_free_slot", "assign: third cook rejected as no_free_slot")
	_check(not (session.civilian_state.get("assignments", {}) as Dictionary).has(cook_c_id), "assign: rejected assignment not stored")
	# Торговец — единственное место в лавке.
	var assign_m: Dictionary = session.assign_resident(merchant_id, "")
	_check(bool(assign_m.get("ok", false)) and String(assign_m.get("location_id", "")) == "hub_merchant", "assign: merchant assigned to shop")
	# Снятие.
	var unassign_a: Dictionary = session.unassign_resident(cook_a_id)
	_check(bool(unassign_a.get("ok", false)) and String(unassign_a.get("location_id", "")) == "hub_kitchen", "unassign: ok")
	_check(not (session.civilian_state.get("assignments", {}) as Dictionary).has(cook_a_id), "unassign: removed from state")
	var unassign_again: Dictionary = session.unassign_resident(cook_a_id)
	_check(not bool(unassign_again.get("ok", true)) and String(unassign_again.get("reason", "")) == "not_assigned", "unassign: second removal rejected as not_assigned")
	var unassign_missing: Dictionary = session.unassign_resident("civ_00000000")
	_check(not bool(unassign_missing.get("ok", true)) and String(unassign_missing.get("reason", "")) == "resident_not_found", "unassign: unknown resident rejected")
	# Быстрые действия точки: первый свободный повар -> кухня; снятие последнего.
	var quick_assign: Dictionary = session.assign_first_unassigned_at("hub_kitchen")
	_check(bool(quick_assign.get("ok", false)) and String(quick_assign.get("citizen_id", "")) == cook_a_id, "assign quick: first unassigned cook assigned")
	# Слоты кухни снова заняты (cook_a и cook_b) — третий повар получает no_free_slot.
	var quick_full: Dictionary = session.assign_first_unassigned_at("hub_kitchen")
	_check(not bool(quick_full.get("ok", true)) and String(quick_full.get("reason", "")) == "no_free_slot", "assign quick: full workplace rejects (got %s)" % String(quick_full.get("reason", "")))
	var quick_unknown: Dictionary = session.assign_first_unassigned_at("hub_nowhere")
	_check(not bool(quick_unknown.get("ok", true)) and String(quick_unknown.get("reason", "")) == "location_not_found", "assign quick: unknown location rejected")
	var quick_unassign: Dictionary = session.unassign_last_at("hub_kitchen")
	_check(bool(quick_unassign.get("ok", false)) and String(quick_unassign.get("citizen_id", "")) == cook_b_id, "unassign quick: last assigned cook removed")
	var quick_unassign_empty: Dictionary = session.unassign_last_at("hub_forge")
	_check(not bool(quick_unassign_empty.get("ok", true)) and String(quick_unassign_empty.get("reason", "")) == "no_worker_at_location", "unassign quick: empty workplace rejected")
	var summary: Dictionary = session.get_residents_summary()
	_check(int(summary.get("assigned", -1)) == 2, "summary: two residents still assigned (cook_a, merchant)")
	# Представление жителя: после снятия cook_b на кухне свободен один слот.
	var view: Dictionary = session.get_resident_view(cook_c_id)
	_check(not view.is_empty() and bool(view.get("ok", false)), "resident view: available")
	_check(bool(view.get("can_assign", false)) and String(view.get("assign_reason", "")) == "", "resident view: assign available with free slot")
	var free_assign: Dictionary = session.assign_resident(cook_c_id, "")
	_check(bool(free_assign.get("ok", false)), "assign: cook_c fills freed slot")
	var full_view: Dictionary = session.get_resident_view(cook_b_id)
	_check(not bool(full_view.get("can_assign", true)) and String(full_view.get("assign_reason", "")) == "no_free_slot", "resident view: assign blocked by full workplace")
	var master_view: Dictionary = session.get_resident_view(merchant_id)
	_check(String(master_view.get("assigned_location", "")) == "hub_merchant" and bool(master_view.get("can_unassign", false)) and not bool(master_view.get("can_assign", true)), "resident view: assigned state exposed")
	_check(String((master_view.get("location", {}) as Dictionary).get("name", "")) == "Лавка «Медный Гвоздь»", "resident view: location info")
	_check((master_view.get("quotes", []) as Array).size() >= 2, "resident view: profession quotes")
	_check(session.get_resident_view("civ_unknown").is_empty(), "resident view: unknown resident empty")

# --- 7. День гильдии: производство, мастерство, реплики ------------------------

func _test_guild_day_production() -> void:
	var session = _new_unlocked_session()
	var merchant := _generate_resident(session, 201, "prof_merchant", "craft")
	var cook := _generate_resident(session, 202, "prof_cook", "class", "class_warrior")
	var storyteller := _generate_resident(session, 203, "prof_storyteller", "craft")
	var herbalist := _generate_resident(session, 204, "prof_herbalist", "craft")
	for resident in [merchant, cook, storyteller, herbalist]:
		session.residents.append(resident)
	session.assign_resident(String(merchant.get("id", "")), "")
	session.assign_resident(String(cook.get("id", "")), "")
	session.assign_resident(String(storyteller.get("id", "")), "")
	session.assign_resident(String(herbalist.get("id", "")), "")
	# Раненый герой и низкое настроение для проверки лечения/настроения.
	session.heroes[0]["hp"] = 10
	session.heroes[1]["hp"] = int(session.heroes[1].get("max_hp", 100)) - 4
	session.heroes[0]["life"]["state"]["mood"] = 20
	var gold_before: int = session.gold
	var report: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(report.get("ok", false)) and session.guild_time == 1, "guild day: cycle ok and time advanced")
	var workshops: Dictionary = report.get("workshops", {})
	_check(bool(workshops.get("ok", false)), "guild day: workshops report ok")
	_check(int(workshops.get("worked", 0)) == 4, "guild day: four residents worked (got %d)" % int(workshops.get("worked", 0)))
	# Выработка: торговец (N) 4 золота; повар (N) 6 HP; травник (R: 10+1) 11 HP; сказатель (N) 4 настроения каждому.
	var expected_gold := 4
	_check(int(workshops.get("gold_gained", -1)) == expected_gold, "guild day: gold from merchant (got %d, expected %d)" % [int(workshops.get("gold_gained", -1)), expected_gold])
	var exploration_gold := int(report.get("exploration_gold", 0))
	_check(session.gold == gold_before + expected_gold + exploration_gold, "guild day: gold credited to session (gold %d -> %d, work %d, explore %d)" % [gold_before, session.gold, expected_gold, exploration_gold])
	var heal_expected := 6 + 11
	_check(int(workshops.get("heal_total", -1)) == heal_expected, "guild day: heal pool from cook + herbalist (got %d, expected %d)" % [int(workshops.get("heal_total", -1)), heal_expected])
	var healed: Array = workshops.get("healed", [])
	var healed_by_id := {}
	for raw_entry in healed:
		if typeof(raw_entry) == TYPE_DICTIONARY:
			var entry_hero := String((raw_entry as Dictionary).get("hero_id", ""))
			healed_by_id[entry_hero] = int(healed_by_id.get(entry_hero, 0)) + int((raw_entry as Dictionary).get("amount", 0))
	var hero0_id := String(session.heroes[0].get("id", ""))
	var hero1_id := String(session.heroes[1].get("id", ""))
	var missing0 := maxi(0, int(session.heroes[0].get("max_hp", 0)) - 10)
	var expected_hero0 := mini(heal_expected, missing0)
	_check(int(healed_by_id.get(hero0_id, 0)) == expected_hero0 and int(session.heroes[0].get("hp", 0)) == 10 + expected_hero0, "guild day: most injured hero healed first up to pool (missing %d, got %d)" % [missing0, int(healed_by_id.get(hero0_id, 0))])
	if missing0 >= heal_expected:
		_check(not healed_by_id.has(hero1_id) and int(session.heroes[1].get("hp", 0)) == int(session.heroes[1].get("max_hp", 0)) - 4, "guild day: pool spent on most injured only")
	_check(int(workshops.get("mood_changed", -1)) >= 4 and int(workshops.get("mood_heroes", -1)) >= 1, "guild day: storyteller raises party mood (%d/%d)" % [int(workshops.get("mood_changed", -1)), int(workshops.get("mood_heroes", -1))])
	# Точная проверка эффектов лечения/настроения — на чистых функциях (без влияния занятий гильдии).
	var effect_session = _new_unlocked_session()
	effect_session.heroes[0]["hp"] = int(effect_session.heroes[0].get("max_hp", 0)) - 10
	effect_session.heroes[1]["hp"] = int(effect_session.heroes[1].get("max_hp", 0)) - 4
	effect_session.heroes[2]["hp"] = int(effect_session.heroes[2].get("max_hp", 0)) - 3
	var heal_rule_entries: Array = effect_session._apply_party_heal(12)
	_check(heal_rule_entries.size() == 2, "heal rule: pool heals most injured first then the rest (%d)" % heal_rule_entries.size())
	if heal_rule_entries.size() == 2:
		_check(int((heal_rule_entries[0] as Dictionary).get("amount", 0)) == 10 and int((heal_rule_entries[1] as Dictionary).get("amount", 0)) == 2, "heal rule: 10 to missing 10, 2 to missing 4")
	_check(int(effect_session.heroes[0].get("hp", 0)) == int(effect_session.heroes[0].get("max_hp", 0)), "heal rule: first hero full hp")
	_check(int(effect_session.heroes[1].get("hp", 0)) == int(effect_session.heroes[1].get("max_hp", 0)) - 2, "heal rule: second hero partially healed")
	_check(int(effect_session.heroes[2].get("hp", 0)) == int(effect_session.heroes[2].get("max_hp", 0)) - 3, "heal rule: untouched hero unchanged")
	for index in range(effect_session.heroes.size()):
		effect_session.heroes[index]["life"]["state"]["mood"] = [10, 98, 100, 100, 100][index]
	var mood_result: Dictionary = effect_session._apply_party_mood(4)
	_check(int(mood_result.get("changed", -1)) == 6 and int(mood_result.get("heroes", -1)) == 2, "mood rule: +4 to 10 and +2 to 98, capped heroes unchanged")
	_check(int(effect_session.heroes[0]["life"]["state"]["mood"]) == 14 and int(effect_session.heroes[1]["life"]["state"]["mood"]) == 100, "mood rule: clamped to 0..100")
	_check(int(effect_session._apply_party_mood(0).get("changed", -1)) == 0, "mood rule: zero delta no-op")
	var mastery_gained: Dictionary = workshops.get("mastery_gained", {})
	for resident in [merchant, cook, storyteller, herbalist]:
		var resident_id := String(resident.get("id", ""))
		_check(int(mastery_gained.get(resident_id, -1)) == 10, "guild day: mastery +10 for working resident %s" % resident_id)
	_check(int((session.residents[0] as Dictionary).get("mastery", -1)) == 10, "guild day: resident mastery persisted")
	var lines: Array = workshops.get("lines", [])
	_check(lines.size() == 4, "guild day: four resident quotes")
	var all_quotes_ok := true
	for raw_line in lines:
		var line := String(raw_line)
		if not (line.contains("(Повар):") or line.contains("(Торговец):") or line.contains("(Сказитель):") or line.contains("(Травник):")):
			all_quotes_ok = false
	_check(all_quotes_ok, "guild day: quotes include resident name and profession")
	var fmt = CivilianFormatter.new()
	var formatted: Array[String] = fmt.format_workshops(workshops)
	_check(formatted.size() == 5, "guild day: formatter returns summary + four quotes (%d)" % formatted.size())
	if formatted.size() >= 1:
		# Этап N2: отряд 4 героя — вклад настроения +16 (по 4 на героя) вместо +20 при 5 героях.
		_check(formatted[0].contains("Работа обывателей: дел на 4") and formatted[0].contains("золото +4") and formatted[0].contains("лечение +17") and formatted[0].contains("настроение +16"), "guild day: summary line lists effects (%s)" % formatted[0])
	# Второй день: мастерство растёт дальше; реплика детерминирована днём.
	var second_day: Dictionary = session.simulate_guild_cycle(1)
	var second_lines: Array = (second_day.get("workshops", {}) as Dictionary).get("lines", [])
	_check(second_lines.size() == 4, "guild day: second day quotes present")
	_check(int((session.residents[0] as Dictionary).get("mastery", -1)) == 20, "guild day: mastery accumulates over days")
	# Два дня за один вызов.
	var multi_day: Dictionary = session.simulate_guild_cycle(2)
	var multi_workshops: Dictionary = multi_day.get("workshops", {})
	_check(int(multi_workshops.get("worked", 0)) == 8, "guild day: two cycles produce 8 worker entries")
	_check(int((session.residents[0] as Dictionary).get("mastery", -1)) == 40, "guild day: two cycles add 20 mastery")
	# Без назначенных жителей — пустой отчёт работы, день всё равно идёт.
	var idle = _new_unlocked_session()
	idle.residents.append(_generate_resident(idle, 301, "prof_cook", "craft"))
	var idle_report: Dictionary = idle.simulate_guild_cycle(1)
	var idle_workshops: Dictionary = idle_report.get("workshops", {})
	_check(bool(idle_workshops.get("ok", false)) and int(idle_workshops.get("worked", -1)) == 0, "guild day: unassigned residents do not work")
	_check(fmt.format_workshops(idle_workshops).is_empty(), "guild day: formatter returns no lines when nobody worked")
	_check(int((idle.residents[0] as Dictionary).get("mastery", -1)) == 0, "guild day: unassigned resident mastery unchanged")
	# Лечение не превышает недостающее здоровье; полностью здоровый отряд — healed пуст.
	var heal_session = _new_unlocked_session()
	var healer := _generate_resident(heal_session, 401, "prof_herbalist", "craft")
	heal_session.residents.append(healer)
	heal_session.assign_resident(String(healer.get("id", "")), "")
	heal_session.heroes[0]["hp"] = int(heal_session.heroes[0].get("max_hp", 100)) - 3
	var heal_report: Dictionary = heal_session.simulate_guild_cycle(1)
	var healed_entries: Array = (heal_report.get("workshops", {}) as Dictionary).get("healed", [])
	_check(healed_entries.size() == 1 and int((healed_entries[0] as Dictionary).get("amount", 0)) == 3, "guild day: heal capped by missing hp")
	_check(int(heal_session.heroes[0].get("hp", 0)) == int(heal_session.heroes[0].get("max_hp", 0)), "guild day: healed hero at full hp")
	var full_report: Dictionary = heal_session.simulate_guild_cycle(1)
	_check(((full_report.get("workshops", {}) as Dictionary).get("healed", []) as Array).is_empty(), "guild day: full hp party receives no healing")

# --- 8. Скидка на обучение и стоимости ---------------------------------------

func _test_training_discount_and_costs() -> void:
	var session = _new_unlocked_session()
	_check(int(session.get_training_discount_percent()) == 0 and session.get_combat_train_cost() == 120 and session.get_master_promote_cost() == 60, "costs: base 120/60 without workers")
	var blacksmith := _generate_resident(session, 501, "prof_blacksmith", "craft")
	session.residents.append(blacksmith)
	session.assign_resident(String(blacksmith.get("id", "")), "")
	_check(int(session.get_training_discount_percent()) == 10, "costs: apprentice blacksmith gives 10%% discount (%d)" % session.get_training_discount_percent())
	_check(session.get_combat_train_cost() == 108 and session.get_master_promote_cost() == 54, "costs: discounted 108/54")
	blacksmith["mastery_level"] = "master"
	_check(int(session.get_training_discount_percent()) == 20, "costs: master blacksmith gives 20%% discount")
	_check(session.get_combat_train_cost() == 96 and session.get_master_promote_cost() == 48, "costs: master discounted 96/48")
	# Снятие с точки убирает скидку; не назначенный житель не влияет.
	session.unassign_resident(String(blacksmith.get("id", "")))
	_check(int(session.get_training_discount_percent()) == 0 and session.get_combat_train_cost() == 120, "costs: unassigned resident gives no discount")
	# Колпак скидки и расчёт стоимости — чистые правила сервиса.
	var service = CivilianService.new()
	var rich_residents: Array = []
	var rich_assignments := {}
	var fake_professions := {
		"prof_a": {"hub_location": "loc", "training_discount_percent": {"apprentice": 30, "master": 40}},
		"prof_b": {"hub_location": "loc", "training_discount_percent": {"apprentice": 30, "master": 40}}
	}
	rich_residents.append({"id": "civ_aaaa0001", "profession_id": "prof_a", "mastery_level": "master"})
	rich_residents.append({"id": "civ_aaaa0002", "profession_id": "prof_b", "mastery_level": "master"})
	rich_assignments = {"civ_aaaa0001": "loc", "civ_aaaa0002": "loc"}
	_check(service.training_discount_percent(rich_residents, rich_assignments, fake_professions, 50) == 50, "service: discount capped at 50")
	_check(service.training_discount_percent(rich_residents, {"civ_aaaa0001": "other"}, fake_professions, 50) == 0, "service: assignment outside workplace gives no discount")
	_check(service.discounted_cost(120, 10) == 108 and service.discounted_cost(120, 0) == 120 and service.discounted_cost(120, 100) == 1 and service.discounted_cost(0, 50) == 0, "service: discounted_cost rounding and bounds")
	_check(service.discounted_cost(60, 15) == 51, "service: discounted_cost integer floor")

# --- 9. Обучение в боевой класс ------------------------------------------------

func _test_train_class() -> void:
	var session = _new_unlocked_session(SAVE_PATH)
	# Житель с боевой предрасположенностью и ремесленник без неё.
	var warrior := _generate_resident(session, 601, "prof_cook", "class", "class_warrior")
	var craft_only := _generate_resident(session, 602, "prof_cook", "craft")
	session.residents.append(warrior)
	session.residents.append(craft_only)
	session.assign_resident(String(craft_only.get("id", "")), "")
	# Сохраним характер/отношения/внешность для проверки переноса.
	var warrior_id := String(warrior.get("id", ""))
	var warrior_name := String(warrior.get("name", ""))
	var warrior_rarity := String(warrior.get("rarity", ""))
	var custom_relationships := {"h001": {"trust": 30, "respect": 20, "affection": 5, "rivalry": 0, "tension": 0, "gratitude": 10}}
	var warrior_index: int = -1
	for index in range(session.residents.size()):
		if String((session.residents[index] as Dictionary).get("id", "")) == warrior_id:
			warrior_index = index
	session.residents[warrior_index]["life"]["relationships"] = custom_relationships.duplicate(true)
	var original_bio := String(((session.residents[warrior_index]["life"] as Dictionary)["personality"] as Dictionary).get("bio", ""))
	var original_appearance: Dictionary = (session.residents[warrior_index]["appearance"] as Dictionary).duplicate(true)
	# Успешное обучение бойца по предрасположенности.
	var locked_result: Dictionary = session.train_resident_class(warrior_id)
	_check(bool(locked_result.get("ok", false)), "train class: warrior trained (%s)" % String(locked_result.get("reason", "")))
	_check(String(locked_result.get("storage", "")) == "reserve", "train class: full party sends hero to reserve")
	_check(String(locked_result.get("class_id", "")) == "class_warrior" and String(locked_result.get("class_name", "")) == "Воин", "train class: class from talent")
	_check(int(locked_result.get("cost", 0)) == 120 and session.gold == 5000 - 120, "train class: cost charged")
	var hero_id := String(locked_result.get("hero_id", ""))
	var hero: Dictionary = {}
	for candidate in session.reserve:
		if String((candidate as Dictionary).get("id", "")) == hero_id:
			hero = candidate
	_check(not hero.is_empty(), "train class: hero appended to reserve")
	_check(hero_id.begins_with("hero_"), "train class: new hero id has hero prefix")
	_check(String(hero.get("name", "")) == warrior_name and String(hero.get("class", "")) == "Воин" and int(hero.get("level", 0)) == 1 and int(hero.get("xp", -1)) == 0, "train class: name/class/level preserved")
	_check(String(hero.get("rarity", "")) == warrior_rarity and bool(hero.get("alive", false)), "train class: rarity and alive")
	_check(JSON.stringify(hero.get("appearance", {})) == JSON.stringify(original_appearance), "train class: appearance preserved")
	var hero_life: Dictionary = hero.get("life", {})
	var hero_life_validation: Dictionary = CharacterLifeModel.new().validate(hero_life, hero_id)
	_check(bool(hero_life_validation.get("ok", false)), "train class: hero life profile valid (%s)" % String(hero_life_validation.get("error", "")))
	_check(String(((hero_life.get("personality", {}) as Dictionary).get("bio", ""))) == original_bio, "train class: personality bio preserved")
	var memories: Array = hero_life.get("memories", [])
	_check(memories.size() == 1 and String((memories[0] as Dictionary).get("type", "")) == "achievement" and String((memories[0] as Dictionary).get("context", "")).contains("Обучен(а) в гильдии: Воин"), "train class: guild training memory added")
	_check(bool(locked_result.get("memory_added", false)), "train class: result reports memory added")
	var relationships: Dictionary = hero_life.get("relationships", {})
	_check(relationships.has("h001") and int((relationships["h001"] as Dictionary).get("trust", 0)) == 30, "train class: resident relationships preserved")
	_check(typeof(hero.get("rpg", null)) == TYPE_DICTIONARY and String((hero.get("rpg", {}) as Dictionary).get("class_id", "")) == "class_warrior", "train class: rpg profile matches class")
	_check(session.get_resident(warrior_id).is_empty(), "train class: warrior no longer resident")
	_check(not (session.civilian_state.get("assignments", {}) as Dictionary).has(warrior_id), "train class: removed from assignments")
	_check(not bool(locked_result.get("missions", {}).get("ok", false)) or (locked_result.get("missions", {}) as Dictionary).has("changed"), "train class: mission report present")
	# Ремесленник без боевой предрасположенности.
	var before_craft := _snapshot(session)
	var craft_result: Dictionary = session.train_resident_class(String(craft_only.get("id", "")))
	_check(not bool(craft_result.get("ok", true)) and String(craft_result.get("reason", "")) == "no_combat_talent", "train class: craft-only talent rejected")
	_check(_snapshot(session) == before_craft, "train class: no_combat_talent leaves state unchanged")
	# Недостаточно золота.
	var fresh = _new_unlocked_session()
	var trainee := _generate_resident(fresh, 611, "prof_cook", "class", "class_archer")
	fresh.residents.append(trainee)
	fresh.gold = 119
	var poor_before := _snapshot(fresh)
	var poor_result: Dictionary = fresh.train_resident_class(String(trainee.get("id", "")))
	_check(not bool(poor_result.get("ok", true)) and String(poor_result.get("reason", "")) == "not_enough_gold", "train class: not enough gold rejected")
	_check(_snapshot(fresh) == poor_before, "train class: not enough gold leaves state unchanged")
	# Свободный слот отряда: герой встаёт в отряд и засчитывает задание состава.
	fresh.gold = 1000
	fresh.heroes.resize(2)
	fresh.reserve.clear()
	var party_result: Dictionary = fresh.train_resident_class(String(trainee.get("id", "")))
	_check(bool(party_result.get("ok", false)) and String(party_result.get("storage", "")) == "party" and fresh.heroes.size() == 3, "train class: open party slot used")
	_check(String(fresh.heroes[fresh.heroes.size() - 1].get("class", "")) == "Лучник", "train class: trained archer joins party")
	_check((party_result.get("missions", {}) as Dictionary).has("progressed") or (party_result.get("missions", {}) as Dictionary).has("changed"), "train class: party roster mission event applied")
	# Нет места ни в отряде, ни в резерве.
	var full = _new_unlocked_session()
	var extra_hero := _legacy_party()[0].duplicate(true)
	extra_hero["id"] = "reserve_extra"
	for i in range(SaveManagerScript.MAX_RESERVE_SIZE):
		var clone: Dictionary = extra_hero.duplicate(true)
		clone["id"] = "reserve_extra_%02d" % i
		full.reserve.append(clone)
	var last_trainee := _generate_resident(full, 621, "prof_cook", "class", "class_guardian")
	full.residents.append(last_trainee)
	var full_before := _snapshot(full)
	var roster_full: Dictionary = full.train_resident_class(String(last_trainee.get("id", "")))
	_check(not bool(roster_full.get("ok", true)) and String(roster_full.get("reason", "")) == "roster_full", "train class: roster full rejected")
	_check(_snapshot(full) == full_before, "train class: roster_full leaves state unchanged")
	# Неизвестный житель.
	var unknown_result: Dictionary = session.train_resident_class("civ_00000000")
	_check(not bool(unknown_result.get("ok", true)) and String(unknown_result.get("reason", "")) == "resident_not_found", "train class: unknown resident rejected")
	# Класс из каталога RPG, но не поддерживаемый генератором героев: отказ без мутации.
	var other_class_id := ""
	for class_key in _class_names.keys():
		if not (_hero_config.get("class_ids", []) as Array).has(String(class_key)):
			other_class_id = String(class_key)
			break
	if other_class_id.is_empty():
		_check(false, "train class: found RPG class outside generator config")
	else:
		var weird_session = _new_unlocked_session()
		var weird := _generate_resident(weird_session, 631, "prof_cook", "craft")
		weird["talent"] = {"type": "class", "class_id": other_class_id, "label": String(_class_names[other_class_id])}
		weird_session.residents.append(weird)
		var weird_id := String(weird.get("id", ""))
		var weird_before := _snapshot(weird_session)
		var weird_view: Dictionary = weird_session.get_resident_view(weird_id)
		_check(not bool(weird_view.get("can_train_class", true)) and String(weird_view.get("train_reason", "")) == "class_unavailable", "train class: class outside generator config blocked in view (%s)" % String(weird_view.get("train_reason", "")))
		var weird_result: Dictionary = weird_session.train_resident_class(weird_id)
		_check(not bool(weird_result.get("ok", true)) and String(weird_result.get("reason", "")) == "class_unavailable", "train class: class outside generator config rejected")
		_check(_snapshot(weird_session) == weird_before, "train class: unsupported class leaves state unchanged")
	# Память жителя: при переполнении 20 записей старейшая вытесняется, запись об обучении сохраняется.
	var mem_session = _new_unlocked_session()
	var mem_resident := _generate_resident(mem_session, 641, "prof_cook", "class", "class_warrior")
	var old_memories: Array = []
	for i in range(20):
		old_memories.append({"type": "achievement", "participants": [], "game_time": i, "valence": 0, "importance": 10, "context": "old_%d" % i})
	mem_resident["life"]["memories"] = old_memories
	mem_session.residents.append(mem_resident)
	var mem_result: Dictionary = mem_session.train_resident_class(String(mem_resident.get("id", "")))
	_check(bool(mem_result.get("ok", false)), "train class: memories fixture trained (%s)" % String(mem_result.get("reason", "")))
	if bool(mem_result.get("ok", false)):
		var mem_hero: Dictionary = {}
		for candidate in mem_session.reserve:
			if String((candidate as Dictionary).get("id", "")) == String(mem_result.get("hero_id", "")):
				mem_hero = candidate
		var mem_life: Dictionary = mem_hero.get("life", {})
		var mem_list: Array = mem_life.get("memories", [])
		_check(mem_list.size() == 20, "train class: memories capped at 20 (got %d)" % mem_list.size())
		if mem_list.size() == 20:
			_check(String((mem_list[0] as Dictionary).get("context", "")) == "old_1", "train class: oldest memory pruned")
			_check(String((mem_list[19] as Dictionary).get("context", "")).contains("Обучен(а) в гильдии: Воин"), "train class: new training memory kept at the end")
	# Тренированный герой сохраняется и проходит строгую валидацию SaveManager.
	_check(session.save_progress(), "train class: save works after training")
	var manager = SaveManagerScript.new(SAVE_PATH)
	var reloaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "train class: saved game with trained hero loads (status %d)" % manager.last_load_status)
	var found_hero := false
	for raw_hero in (reloaded.get("reserve", []) as Array):
		if typeof(raw_hero) == TYPE_DICTIONARY and String((raw_hero as Dictionary).get("id", "")) == hero_id:
			found_hero = true
			_check(String((raw_hero as Dictionary).get("name", "")) == warrior_name, "train class: trained hero roundtrips through save")
	_check(found_hero, "train class: trained hero present in reloaded save")

# --- 10. Повышение до мастера профессии --------------------------------------

func _test_promote_master() -> void:
	var session = _new_unlocked_session()
	var cook := _generate_resident(session, 701, "prof_cook", "craft")
	session.residents.append(cook)
	session.assign_resident(String(cook.get("id", "")), "")
	var cook_id := String(cook.get("id", ""))
	# Мало мастерства.
	var low_before := _snapshot(session)
	var low_result: Dictionary = session.promote_resident_master(cook_id)
	_check(not bool(low_result.get("ok", true)) and String(low_result.get("reason", "")) == "not_enough_mastery", "promote: low mastery rejected")
	_check(_snapshot(session) == low_before, "promote: not_enough_mastery leaves state unchanged")
	# Копим мастерство днями гильдии: 4 дня дают 40 (порог).
	for _i in range(4):
		session.simulate_guild_cycle(1)
	_check(int((session.residents[0] as Dictionary).get("mastery", -1)) == 40, "promote: four days give mastery 40")
	# Недостаточно золота — отказ без мутации.
	var gold_saved: int = session.gold
	session.gold = 59
	var poor_result: Dictionary = session.promote_resident_master(cook_id)
	_check(not bool(poor_result.get("ok", true)) and String(poor_result.get("reason", "")) == "not_enough_gold", "promote: not enough gold rejected")
	_check(String((session.residents[0] as Dictionary).get("mastery_level", "")) == "apprentice", "promote: rejected promotion keeps apprentice")
	session.gold = 1000
	var promote: Dictionary = session.promote_resident_master(cook_id)
	_check(bool(promote.get("ok", false)), "promote: master promotion ok (%s)" % String(promote.get("reason", "")))
	_check(int(promote.get("cost", 0)) == 60 and session.gold == 940, "promote: cost 60 charged")
	_check(String(promote.get("mastery_level", "")) == "master" and String(promote.get("profession_name", "")) == "Повар", "promote: result reports master and profession")
	_check(String((session.residents[0] as Dictionary).get("mastery_level", "")) == "master", "promote: resident now master")
	_check(int(session.residents[0].get("mastery", -1)) == 40, "promote: mastery kept")
	var again: Dictionary = session.promote_resident_master(cook_id)
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "already_master", "promote: already master rejected")
	# Мастер производит больше: 12 вместо 6 HP за день (и даёт скидку 0% — повар).
	session.heroes[0]["hp"] = 1
	var before_hp := int(session.heroes[0].get("hp", 0))
	var report: Dictionary = session.simulate_guild_cycle(1)
	_check(int((report.get("workshops", {}) as Dictionary).get("heal_total", -1)) == 12, "promote: master cook output 12")
	_check(int(session.heroes[0].get("hp", -1)) == before_hp + 12, "promote: master healing applied")
	# Неизвестный житель.
	var unknown: Dictionary = session.promote_resident_master("civ_00000000")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "resident_not_found", "promote: unknown resident rejected")

# --- 11. Сохранение, загрузка, миграция и строгая валидация --------------------

func _test_persistence_and_legacy() -> void:
	_cleanup()
	# Полный круг: жители, назначения, мастерство, мастера, счётчики баннеров, обученный герой.
	var session = _new_unlocked_session(SAVE_PATH)
	session.gold = 3000
	session.summon_civilians("", true, 31337)
	_check(session.residents.size() >= 1, "persist: residents summoned")
	var cook_master := _generate_resident(session, 800, "prof_cook", "craft")
	session.residents.append(cook_master)
	var cook_id := String(cook_master.get("id", ""))
	session.assign_resident(cook_id, "")
	var cook_index := session._resident_index_of(cook_id)
	if cook_index >= 0:
		session.residents[cook_index]["mastery"] = 40
	var promote_ok: Dictionary = session.promote_resident_master(cook_id)
	_check(bool(promote_ok.get("ok", false)), "persist: cook promoted before save (%s)" % String(promote_ok.get("reason", "")))
	_check(String(session.get_resident(cook_id).get("mastery_level", "")) == "master", "persist: cook is master before save")
	var trained := false
	for raw_resident in session.residents.duplicate():
		var t: Dictionary = raw_resident
		var talent: Dictionary = t.get("talent", {})
		if String(talent.get("type", "")) == "class" and not trained:
			var train_result: Dictionary = session.train_resident_class(String(t.get("id", "")))
			trained = bool(train_result.get("ok", false))
	_check(session.save_progress(), "persist: session saved")
	var before_load := _snapshot(session)
	var loaded = GameSession.new(SAVE_PATH)
	loaded.load_or_create()
	_check(not loaded.is_guild_locked(), "persist: unlocked state restored")
	_check(loaded.residents.size() == session.residents.size(), "persist: residents restored (%d vs %d)" % [loaded.residents.size(), session.residents.size()])
	_check(JSON.stringify(loaded.civilian_state) == JSON.stringify(session.civilian_state), "persist: assignments restored")
	_check(JSON.stringify(loaded.gacha_state) == JSON.stringify(session.gacha_state), "persist: gacha counters restored")
	var reloaded_cook: Dictionary = loaded.get_resident(cook_id)
	_check(not reloaded_cook.is_empty() and int(reloaded_cook.get("mastery", -1)) == int(session.get_resident(cook_id).get("mastery", -2)), "persist: mastery restored")
	_check(String(reloaded_cook.get("mastery_level", "")) == String(session.get_resident(cook_id).get("mastery_level", "")), "persist: mastery level restored")
	_check(String(reloaded_cook.get("name", "")) == String(session.get_resident(cook_id).get("name", "")), "persist: resident name/appearance/life restored")
	_check(JSON.stringify((reloaded_cook.get("life", {}) as Dictionary)) == JSON.stringify((session.get_resident(cook_id).get("life", {}) as Dictionary)), "persist: life profile roundtrip")
	# Пересохранение загруженной сессии стабильно.
	_check(loaded.save_progress(), "persist: reloaded session saves again")
	var saved_payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	_check(typeof(saved_payload.get("residents", null)) == TYPE_ARRAY and (saved_payload["residents"] as Array).size() == loaded.residents.size(), "persist: residents stored in save file")
	_check(typeof(saved_payload.get("civilian", null)) == TYPE_DICTIONARY and (saved_payload["civilian"] as Dictionary).has("assignments"), "persist: civilian state stored in save file")
	# Неизвестные контенту id отфильтровываются при загрузке.
	var tampered_payload: Dictionary = _load_json(SAVE_PATH)
	var tampered_residents: Array = tampered_payload.get("residents", [])
	var unknown_resident: Dictionary = (tampered_residents[0] as Dictionary).duplicate(true)
	unknown_resident["id"] = "civ_deadbeef"
	unknown_resident["profession_id"] = "prof_removed"
	tampered_residents.append(unknown_resident)
	tampered_payload["residents"] = tampered_residents
	var tampered_assignments: Dictionary = (tampered_payload["civilian"] as Dictionary).get("assignments", {})
	tampered_assignments["civ_deadbeef"] = "hub_merchant"
	tampered_assignments[cook_id] = "hub_unknown_location"
	_write_json(SAVE_PATH, tampered_payload)
	# SaveManager примет структурно (назначение civ_deadbeef есть в residents), GameSession отфильтрует контент.
	var filtered = GameSession.new(SAVE_PATH)
	filtered.load_or_create()
	_check(filtered.get_resident("civ_deadbeef").is_empty(), "persist: unknown profession resident filtered on load")
	_check(not (filtered.civilian_state.get("assignments", {}) as Dictionary).has("civ_deadbeef"), "persist: assignment of unknown profession resident filtered")
	_check(not (filtered.civilian_state.get("assignments", {}) as Dictionary).has(cook_id), "persist: assignment to unknown location filtered")
	# Сохранение без выбора неизвестных точек (фильтрация при записи).
	filtered.civilian_state = {"assignments": {cook_id: "hub_nowhere", "civ_missing": "hub_kitchen"}}
	filtered.save_progress()
	var filtered_saved: Dictionary = _load_json(SAVE_PATH)
	var saved_assignments: Dictionary = (filtered_saved.get("civilian", {}) as Dictionary).get("assignments", {})
	_check(not saved_assignments.has("hub_nowhere") and not saved_assignments.has("civ_missing") and not saved_assignments.has(cook_id), "persist: unknown assignments filtered on save")
	# Старый сейв с 5 героями (без residents/civilian) и сольный сейв (этап 37) грузятся и работают.
	_check(_write_legacy_save(LEGACY_PATH, 500), "legacy: five-hero save written")
	var legacy = GameSession.new(LEGACY_PATH)
	legacy.load_or_create()
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех (4+1 резерв).
	_check(legacy.heroes.size() == 4 and legacy.reserve.size() == 1 and not legacy.solo_start and not legacy.is_guild_locked(), "legacy: five-hero save loads unlocked as 4 party + 1 reserve")
	_check(legacy.residents.is_empty() and legacy.civilian_state == {"assignments": {}}, "legacy: residents default empty")
	var legacy_summon: Dictionary = legacy.summon_civilians("", false, 11)
	_check(bool(legacy_summon.get("ok", false)) and legacy.gold == 450, "legacy: civilians can be summoned in old save")
	var legacy_view: Dictionary = legacy.get_hub_view()
	_check(not legacy_view.is_empty() and (legacy_view.get("locations", []) as Array).size() == 10, "legacy: hub view works with old save")
	_check(legacy.save_progress(), "legacy: old save saves with new fields")
	var legacy_reloaded: Dictionary = _load_json(LEGACY_PATH)
	_check(typeof(legacy_reloaded.get("residents", null)) == TYPE_ARRAY and (legacy_reloaded["residents"] as Array).size() == 1, "legacy: new fields written additively")
	# Сольный сейв (один герой, solo_start): играется, гильдия закрыта, призыв обывателей закрыт.
	_cleanup()
	var solo_session = GameSession.new(SOLO_PATH)
	solo_session.new_game_seed = 424242
	solo_session.load_or_create()
	solo_session.gold = 700
	_check(solo_session.save_progress(), "legacy: solo save written")
	var solo_loaded = GameSession.new(SOLO_PATH)
	solo_loaded.load_or_create()
	_check(solo_loaded.solo_start and solo_loaded.heroes.size() == 1 and solo_loaded.is_guild_locked(), "legacy: solo save still gated")
	_check(solo_loaded.residents.is_empty(), "legacy: solo save has no residents")
	_check(String(solo_loaded.summon_civilians("", false, 1).get("reason", "")) == "guild_locked", "legacy: solo save blocks civilians until floor 5 cleared")
	# Строгая валидация SaveManager: residents/civilian.
	_cleanup()
	var base_session = _new_unlocked_session(TMP_PROFESSIONS_PATH.replace("professions.json", "base_save.json"))
	var r1 := _generate_resident(base_session, 7001, "prof_cook", "class", "class_warrior")
	var r2 := _generate_resident(base_session, 7002, "prof_merchant", "craft")
	base_session.residents.append(r1)
	base_session.residents.append(r2)
	base_session.assign_resident(String(r1.get("id", "")), "")
	base_session.save_progress()
	var base_payload: Dictionary = _load_json(TMP_PROFESSIONS_PATH.replace("professions.json", "base_save.json"))
	_check(not base_payload.is_empty(), "save validation: base payload with residents created")
	var manager = SaveManagerScript.new(TMP_PROFESSIONS_PATH.replace("professions.json", "validate_save.json"))
	var valid_result: Dictionary = manager._validate_payload(base_payload)
	_check(int(valid_result.get("status", -1)) == SaveManagerScript.LOAD_OK, "save validation: valid residents accepted (%s)" % String(valid_result.get("error", "")))
	var missing_residents: Dictionary = base_payload.duplicate(true)
	missing_residents.erase("residents")
	missing_residents.erase("civilian")
	var legacy_valid: Dictionary = manager._validate_payload(missing_residents)
	_check(int(legacy_valid.get("status", -1)) == SaveManagerScript.LOAD_OK, "save validation: missing residents/civilian accepted as defaults")
	if int(legacy_valid.get("status", -1)) == SaveManagerScript.LOAD_OK:
		_check((legacy_valid["payload"].get("residents", []) as Array).is_empty() and legacy_valid["payload"].get("civilian", {}) == {"assignments": {}}, "save validation: defaults empty")
	var residents_array: Array = base_payload.get("residents", [])
	_check(residents_array.size() == 2, "save validation: two residents in base payload (%d)" % residents_array.size())
	var resident_template: Dictionary = (residents_array[0] as Dictionary).duplicate(true)
	var bad_resident_cases: Array = []
	var tests_residents: Array = []
	var b1: Dictionary = resident_template.duplicate(true); b1.erase("name"); tests_residents.append([b1, "missing name"])
	var b2: Dictionary = resident_template.duplicate(true); b2["unknown"] = 1; tests_residents.append([b2, "unknown field"])
	var b3: Dictionary = resident_template.duplicate(true); b3["id"] = "hero_1234"; tests_residents.append([b3, "id without civ prefix"])
	var b4: Dictionary = resident_template.duplicate(true); b4["id"] = "civ_bad id"; tests_residents.append([b4, "id not slug"])
	var b5: Dictionary = resident_template.duplicate(true); b5["name"] = "  "; tests_residents.append([b5, "empty name"])
	var b6: Dictionary = resident_template.duplicate(true); b6["profession_id"] = "Bad Prof"; tests_residents.append([b6, "bad profession id"])
	var b7: Dictionary = resident_template.duplicate(true); b7["rarity"] = "SSR"; tests_residents.append([b7, "bad rarity"])
	var b8: Dictionary = resident_template.duplicate(true); b8["talent"] = {"type": "magic", "label": "x"}; tests_residents.append([b8, "bad talent type"])
	var b9: Dictionary = resident_template.duplicate(true); b9["talent"] = {"type": "craft", "craft_id": "prof_cook"}; tests_residents.append([b9, "talent missing label"])
	var b10: Dictionary = resident_template.duplicate(true); b10["talent"] = {"type": "class", "label": "Воин"}; tests_residents.append([b10, "class talent missing class_id"])
	var b11: Dictionary = resident_template.duplicate(true); b11["talent"] = {"type": "class", "class_id": "class_warrior", "craft_id": "prof_cook", "label": "Воин"}; tests_residents.append([b11, "class talent with craft_id"])
	var b12: Dictionary = resident_template.duplicate(true); b12["talent"] = {"type": "class", "class_id": "class_warrior", "label": "Воин", "extra": 1}; tests_residents.append([b12, "talent unknown field"])
	var b13: Dictionary = resident_template.duplicate(true); b13["mastery"] = -1; tests_residents.append([b13, "negative mastery"])
	var b14: Dictionary = resident_template.duplicate(true); b14["mastery"] = 1.5; tests_residents.append([b14, "fractional mastery"])
	var b15: Dictionary = resident_template.duplicate(true); b15["mastery_level"] = "grandmaster"; tests_residents.append([b15, "bad mastery level"])
	var b16: Dictionary = resident_template.duplicate(true); b16["life"] = {"state": {"mood": 500}}; tests_residents.append([b16, "invalid life"])
	var b17: Dictionary = resident_template.duplicate(true); b17["appearance"] = {"hair": "x"}; tests_residents.append([b17, "invalid appearance"])
	var b18: Dictionary = resident_template.duplicate(true); b18["generation_seed"] = -5; tests_residents.append([b18, "negative generation seed"])
	var b19: Dictionary = resident_template.duplicate(true); b19["life"] = null; tests_residents.append([b19, "null life"])
	for entry in tests_residents:
		var payload: Dictionary = base_payload.duplicate(true)
		payload["residents"] = [entry[0]]
		(payload["civilian"] as Dictionary)["assignments"] = {}
		var result: Dictionary = manager._validate_payload(payload)
		_check(int(result.get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects resident: %s" % String(entry[1]))
	var residents_not_array: Dictionary = base_payload.duplicate(true)
	residents_not_array["residents"] = {}
	_check(int(manager._validate_payload(residents_not_array).get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects residents not array")
	var too_many_residents: Array = []
	for i in range(SaveManagerScript.MAX_RESIDENTS + 1):
		var clone: Dictionary = resident_template.duplicate(true)
		clone["id"] = "civ_%08x" % (i + 1)
		too_many_residents.append(clone)
	var too_many_payload: Dictionary = base_payload.duplicate(true)
	too_many_payload["residents"] = too_many_residents
	(too_many_payload["civilian"] as Dictionary)["assignments"] = {}
	_check(int(manager._validate_payload(too_many_payload).get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects more than MAX_RESIDENTS")
	var duplicate_ids: Dictionary = base_payload.duplicate(true)
	duplicate_ids["residents"] = [resident_template, resident_template]
	(duplicate_ids["civilian"] as Dictionary)["assignments"] = {}
	_check(int(manager._validate_payload(duplicate_ids).get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects duplicate resident ids")
	# Защита от коллизии id: герой с id civ_* в отряде конфликтует с жителем.
	var collision_payload: Dictionary = base_payload.duplicate(true)
	var hero_with_civ_id: Dictionary = ((base_payload["heroes"] as Array)[0] as Dictionary).duplicate(true)
	hero_with_civ_id["id"] = String(resident_template.get("id", ""))
	(collision_payload["heroes"] as Array)[0] = hero_with_civ_id
	(collision_payload["civilian"] as Dictionary)["assignments"] = {}
	_check(int(manager._validate_payload(collision_payload).get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects resident id colliding with hero id")
	var civilian_bad_cases: Array = [
		[[], "civilian not object"],
		[{"extra": 1}, "civilian unknown field"],
		[{"assignments": []}, "assignments not object"],
		[{"assignments": {"civ_missing": "hub_kitchen"}}, "assignment unknown resident"],
		[{"assignments": {String(resident_template.get("id", "")): "Bad Loc"}}, "assignment invalid location"],
		[{"assignments": {String(resident_template.get("id", "")): ""}}, "assignment empty location"],
		[{"assignments": {String(resident_template.get("id", "")): 5}}, "assignment non-string location"],
		[{"assignments": {"civ_bad id": "hub_kitchen"}}, "assignment invalid resident key"],
		[{"assignments": {String(resident_template.get("id", "")): "hub_kitchen", (" " + String(resident_template.get("id", "")) + " "): "hub_merchant"}}, "assignment duplicate key after trim"]
	]
	for entry in civilian_bad_cases:
		var payload: Dictionary = base_payload.duplicate(true)
		payload["civilian"] = entry[0]
		var result: Dictionary = manager._validate_payload(payload)
		_check(int(result.get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects civilian: %s" % String(entry[1]))
	# Назначение неизвестного жителя отклоняется и при пустом/отсутствующем списке жителей.
	var empty_residents_payload: Dictionary = base_payload.duplicate(true)
	empty_residents_payload["residents"] = []
	empty_residents_payload["civilian"] = {"assignments": {String(resident_template.get("id", "")): "hub_kitchen"}}
	var empty_residents_result: Dictionary = manager._validate_payload(empty_residents_payload)
	_check(int(empty_residents_result.get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects assignment with empty residents")
	var missing_residents_payload: Dictionary = base_payload.duplicate(true)
	missing_residents_payload.erase("residents")
	missing_residents_payload["civilian"] = {"assignments": {String(resident_template.get("id", "")): "hub_kitchen"}}
	var missing_residents_result: Dictionary = manager._validate_payload(missing_residents_payload)
	_check(int(missing_residents_result.get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects assignment when residents field is missing")
	# Превышение лимита назначений отклоняется до проверки жителей.
	var too_many_assignments := {}
	for i in range(CivilianService.MAX_ASSIGNMENTS + 1):
		too_many_assignments["civ_%08x" % (i + 1)] = "hub_kitchen"
	var too_many_assign_payload: Dictionary = base_payload.duplicate(true)
	too_many_assign_payload["civilian"] = {"assignments": too_many_assignments}
	var too_many_assign_result: Dictionary = manager._validate_payload(too_many_assign_payload)
	_check(int(too_many_assign_result.get("status", SaveManagerScript.LOAD_OK)) != SaveManagerScript.LOAD_OK, "save rejects more than MAX_CITIZEN_ASSIGNMENTS assignments")
	# Валид нормализует trim значений.
	var trimmed_payload: Dictionary = base_payload.duplicate(true)
	trimmed_payload["civilian"] = {"assignments": {(" " + String(resident_template.get("id", "")) + " "): " hub_kitchen "}}
	var trimmed_result: Dictionary = manager._validate_payload(trimmed_payload)
	_check(int(trimmed_result.get("status", SaveManagerScript.LOAD_OK)) == SaveManagerScript.LOAD_OK, "save: assignment trim normalized (%s)" % String(trimmed_result.get("error", "")))
	if int(trimmed_result.get("status", SaveManagerScript.LOAD_OK)) == SaveManagerScript.LOAD_OK:
		var normalized_assignments: Dictionary = (trimmed_result["payload"].get("civilian", {}) as Dictionary).get("assignments", {})
		_check(String(normalized_assignments.get(String(resident_template.get("id", "")), "")) == "hub_kitchen", "save: assignment keys/values trimmed")

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

# --- 12. Форматтеры -------------------------------------------------------------

func _test_formatters() -> void:
	var fmt = CivilianFormatter.new()
	var header := fmt.format_summon_header({"banner_name": "Клич у Подножия", "count": 10, "total_cost": 450, "gold_after": 120})
	_check(header == "Клич «Клич у Подножия» ×10: потрачено 450 золота (осталось 120).", "formatter: summon header (%s)" % header)
	_check(fmt.format_summon_header({}).contains("Клич") and fmt.format_summon_header({}).contains("×0"), "formatter: header fallback")
	var new_line := fmt.format_summon_result({"citizen_name": "Ира", "profession_name": "Повар", "rarity": "N", "talent_label": "Воин", "duplicate": false})
	_check(new_line == "[N] Ира (Повар) — новый житель гильдии — талант: Воин!", "formatter: new resident line (%s)" % new_line)
	var dup_line := fmt.format_summon_result({"citizen_name": "Ира", "profession_name": "Повар", "rarity": "N", "duplicate": true, "mastery_gain": 10, "duplicate_gold": 0})
	_check(dup_line == "[N] Ира (Повар) — знакомый мастер: опыт профессии +10.", "formatter: duplicate mastery line (%s)" % dup_line)
	var dup_gold_line := fmt.format_summon_result({"citizen_name": "Ира", "profession_name": "Повар", "rarity": "R", "duplicate": true, "mastery_gain": 0, "duplicate_gold": 10})
	_check(dup_gold_line.contains("+10 золота") and dup_gold_line.contains("[R]"), "formatter: duplicate gold compensation line (%s)" % dup_gold_line)
	var dup_empty_line := fmt.format_summon_result({"citizen_name": "Ира", "duplicate": true})
	_check(dup_empty_line.contains("без изменений"), "formatter: duplicate with no gains (%s)" % dup_empty_line)
	var pity_line := fmt.format_summon_result({"citizen_name": "Ира", "profession_name": "Кузнец", "rarity": "R", "duplicate": false, "pity": "sr_plus"})
	_check(pity_line.contains("Гарантия R+!"), "formatter: R+ pity suffix (%s)" % pity_line)
	var fallback_name := fmt.format_summon_result({"citizen_id": "civ_1234"})
	_check(fallback_name.contains("civ_1234"), "formatter: result falls back to citizen id")
	var workshops_lines: Array[String] = fmt.format_workshops({
		"ok": true,
		"worked": 2,
		"gold_gained": 7,
		"heal_total": 0,
		"mood_changed": 0,
		"lines": ["Ира (Повар): Бульон уже на огне.", "Гай (Торговец): Монета любит счёт."]
	})
	_check(workshops_lines.size() == 3 and workshops_lines[0] == "Работа обывателей: дел на 2 (золото +7)." and workshops_lines[1] == "Ира (Повар): Бульон уже на огне.", "formatter: workshops summary and quotes (%s)" % str(workshops_lines))
	_check(fmt.format_workshops({"ok": true, "worked": 0}).is_empty(), "formatter: workshops empty when nobody worked")
	_check(fmt.format_workshops({"ok": false, "reason": "professions_unavailable"}).is_empty(), "formatter: failed workshops report empty")
	var view := {
		"resident": {"id": "civ_x", "name": "Ира", "profession_name": "Повар", "rarity": "N", "mastery_level": "apprentice", "talent_label": "Воин"},
		"location": {"name": "Кухня"},
		"assigned_location": "hub_kitchen",
		"can_train_class": true,
		"train_class_name": "Воин",
		"train_cost": 120,
		"train_reason": "",
		"promote_cost": 60,
		"promote_reason": "not_enough_mastery"
	}
	_check(fmt.format_resident_summary(view) == "Ира — Повар (N, подмастерье), талант: Воин; назначена: Кухня.", "formatter: resident summary (%s)" % fmt.format_resident_summary(view))
	var unassigned_view := view.duplicate(true)
	unassigned_view["assigned_location"] = ""
	_check(fmt.format_resident_summary(unassigned_view).contains("не назначена"), "formatter: unassigned summary")
	_check(fmt.format_train_action(view) == "Обучить: Ира → Воин (120)", "formatter: train action label (%s)" % fmt.format_train_action(view))
	_check(fmt.format_promote_action(view) == "Мастер: Ира (60)", "formatter: promote action label (%s)" % fmt.format_promote_action(view))
	_check(fmt.format_assign_action(view) == "Назначить: Ира", "formatter: assign action label")
	_check(fmt.format_unassign_action(view) == "Снять: Ира", "formatter: unassign action label")
	_check(fmt.format_train_result({"hero_name": "Ира", "class_name": "Воин", "storage": "reserve", "cost": 120}) == "Обучение завершено: Ира — Воин, 1 уровень (в резерв), потрачено 120 золота.", "formatter: train result line")
	_check(fmt.format_train_result({"hero_name": "Ира", "class_name": "Маг", "storage": "party", "cost": 108}).contains("в отряд"), "formatter: train result party storage")
	_check(fmt.format_promote_result({"citizen_name": "Ира", "profession_name": "Повар", "cost": 60}) == "Ира — теперь мастер профессии «Повар», потрачено 60 золота.", "formatter: promote result line")
	var location: Dictionary = {"id": "hub_kitchen", "name": "Кухня", "work_slots": 2}
	var profession: Dictionary = _professions_index["prof_cook"]
	var citizens := [
		{"id": "civ_1", "name": "Ира", "mastery_level": "master", "assigned": true},
		{"id": "civ_2", "name": "Гай", "mastery_level": "apprentice", "assigned": false}
	]
	var workers_text := fmt.format_location_workers(location, profession, citizens)
	_check(workers_text.contains("Рабочее место: Повар, занято 1 из 2."), "formatter: location workers slots (%s)" % workers_text)
	_check(workers_text.contains("За день: Сытный обед — 6 (подмастерье) / 12 (мастер), лечение отряда."), "formatter: location output line")
	_check(workers_text.contains("Работают: Ира (мастер)."), "formatter: working residents listed")
	_check(workers_text.contains("Ждут назначения: Гай."), "formatter: waiting residents listed")
	var empty_workers := fmt.format_location_workers(location, profession, [])
	_check(empty_workers.contains("На точке пока никто не работает.") and not empty_workers.contains("Ждут назначения"), "formatter: empty workplace text")
	_check(fmt.format_location_workers({"id": "x", "work_slots": 0}, {}, []).is_empty(), "formatter: non-workplace returns empty")
	_check(fmt.format_assignment_result({"citizen_name": "Ира", "location_name": "Кухня"}, true) == "Ира назначена на точку «Кухня».", "formatter: assign result line")
	_check(fmt.format_assignment_result({"citizen_name": "Ира", "location_id": "hub_kitchen"}, false) == "Ира снята с точки «hub_kitchen».", "formatter: unassign result fallback id")
	# BBCode-экранирование имён из сейва: имя не должно рендериться как разметка.
	var evil_name := "[color=red]Ира[/color]"
	var escaped_summary := fmt.format_resident_summary({"resident": {"name": evil_name, "profession_name": "Повар", "rarity": "N", "mastery_level": "apprentice", "talent_label": "Воин"}, "assigned_location": ""})
	_check(escaped_summary.contains("[lb]color=red]") and not escaped_summary.contains("[color=red]"), "formatter: resident summary escapes BBCode in name (%s)" % escaped_summary)
	var escaped_summon := fmt.format_summon_result({"citizen_name": evil_name, "profession_name": "Повар", "rarity": "N"})
	_check(escaped_summon.contains("[lb]color=red]") and not escaped_summon.contains("[color=red]"), "formatter: summon result escapes BBCode in name")
	var escaped_train := fmt.format_train_result({"hero_name": evil_name, "class_name": "Воин", "storage": "party", "cost": 120})
	_check(escaped_train.contains("[lb]color=red]") and not escaped_train.contains("[color=red]"), "formatter: train result escapes BBCode in name")
	var escaped_workshops: Array[String] = fmt.format_workshops({"ok": true, "worked": 1, "gold_gained": 2, "lines": ["%s (Повар): привет" % evil_name]})
	_check(escaped_workshops.size() == 2 and escaped_workshops[1].contains("[lb]color=red]") and not escaped_workshops[1].contains("[color=red]"), "formatter: workshop quotes escape BBCode")
	var escaped_workers := fmt.format_location_workers({"id": "hub_kitchen", "work_slots": 1}, {"name": "Повар"}, [{"id": "civ_1", "name": evil_name, "mastery_level": "apprentice", "assigned": true}])
	_check(escaped_workers.contains("[lb]color=red]") and not escaped_workers.contains("[color=red]"), "formatter: location workers escape BBCode")
	for reason in ["guild_locked", "not_enough_gold", "residents_full", "no_combat_talent", "no_free_slot", "already_assigned", "not_enough_mastery", "already_master", "roster_full", "not_enough_gold", "banner_category_mismatch"]:
		_check(not fmt.failure_label(reason).is_empty() and fmt.failure_label(reason) != reason, "formatter: failure label known (%s)" % reason)
	_check(fmt.failure_label("unknown_reason") == "unknown_reason", "formatter: unknown failure passthrough")
	var adapter = InputAdapter.new()
	_check(adapter.key_bindings.get(KEY_R, "") == InputAdapter.CMD_SUMMON and not adapter.key_bindings.values().has(InputAdapter.CMD_HUB_CITIZEN_ASSIGN), "input: keys unchanged, citizen assign commands not bound to keys")

# --- 13. Хаб: представление и лобби ---------------------------------------------

func _test_hub_view_and_lobby() -> void:
	var session = _new_unlocked_session()
	var cook := _generate_resident(session, 851, "prof_cook", "class", "class_warrior")
	var cook2 := _generate_resident(session, 852, "prof_cook", "craft")
	var merchant := _generate_resident(session, 853, "prof_merchant", "craft")
	session.residents.append(cook)
	session.residents.append(cook2)
	session.residents.append(merchant)
	session.assign_resident(String(cook.get("id", "")), "")
	var hub_view: Dictionary = session.get_hub_view()
	var locations: Array = hub_view.get("locations", [])
	_check(locations.size() == 10, "hub view: ten locations (%d)" % locations.size())
	var by_id := {}
	for raw_location in locations:
		if typeof(raw_location) == TYPE_DICTIONARY:
			by_id[String((raw_location as Dictionary).get("id", ""))] = raw_location
	var kitchen: Dictionary = by_id.get("hub_kitchen", {})
	_check(int(kitchen.get("work_slots", 0)) == 2 and String(kitchen.get("profession_id", "")) == "prof_cook", "hub view: kitchen exposes work slots and profession")
	_check(not bool(kitchen.get("locked", true)), "hub view: kitchen unlocked for legacy save")
	var kitchen_citizens: Array = kitchen.get("citizens", [])
	_check(kitchen_citizens.size() == 2, "hub view: kitchen lists two cooks (%d)" % kitchen_citizens.size())
	var assigned_flags := {}
	for raw_citizen in kitchen_citizens:
		var citizen: Dictionary = raw_citizen
		assigned_flags[String(citizen.get("id", ""))] = bool(citizen.get("assigned", false))
		_check(String(citizen.get("profession_name", "")) == "Повар", "hub view: citizen carries profession name")
		_check(citizen.has("mastery_level") and citizen.has("talent_label"), "hub view: citizen carries mastery and talent")
	_check(bool(assigned_flags.get(String(cook.get("id", "")), false)), "hub view: assigned cook flagged")
	_check(not bool(assigned_flags.get(String(cook2.get("id", "")), true)), "hub view: unassigned cook flagged as idle")
	_check((kitchen.get("workers", []) as Array).size() == 1 and int(kitchen.get("assigned_count", -1)) == 1, "hub view: workers contains only assigned")
	var merchant_location: Dictionary = by_id.get("hub_merchant", {})
	_check((merchant_location.get("citizens", []) as Array).size() == 1 and int(merchant_location.get("work_slots", 0)) == 1, "hub view: merchant shop lists the merchant")
	var tavern_location: Dictionary = by_id.get("hub_tavern", {})
	_check(int(tavern_location.get("work_slots", 0)) == 1 and String(tavern_location.get("profession_id", "")) == "prof_storyteller", "hub view: tavern has storyteller workplace")
	_check((tavern_location.get("citizens", []) as Array).is_empty(), "hub view: tavern has no storyteller yet")
	# Сольная фаза: рабочие точки закрыты и не показывают жителей (жителей ещё нет).
	var solo = GameSession.new("", MemorySaveRepository.new())
	solo.new_game_seed = 424242
	solo.load_or_create()
	var solo_hub: Dictionary = solo.get_hub_view()
	for raw_location in (solo_hub.get("locations", []) as Array):
		var location: Dictionary = raw_location
		if String(location.get("action", "")) == "craft":
			_check(bool(location.get("locked", false)) and (location.get("citizens", []) as Array).is_empty() and (location.get("workers", []) as Array).is_empty(), "hub view solo: craft location %s locked and empty" % String(location.get("id", "")))
	# HubLobby: парсинг жителей, раскладка, idle-анимация.
	var lobby = HubLobby.new()
	lobby.size = Vector2(960, 360)
	lobby.set_hub_view(hub_view)
	_check(lobby.has_locations() and lobby.locations().size() == 10, "lobby: ten locations parsed")
	var lobby_kitchen: Dictionary = {}
	for location in lobby.locations():
		if String(location.get("id", "")) == "hub_kitchen":
			lobby_kitchen = location
	_check(int(lobby_kitchen.get("work_slots", -1)) == 2 and String(lobby_kitchen.get("profession_id", "")) == "prof_cook", "lobby: workplace fields parsed")
	_check((lobby_kitchen.get("citizens", []) as Array).size() == 2, "lobby: citizens parsed")
	var first_lobby_citizen: Dictionary = (lobby_kitchen.get("citizens", []) as Array)[0]
	_check(first_lobby_citizen.has("id") and first_lobby_citizen.has("name") and first_lobby_citizen.has("profession_id") and first_lobby_citizen.has("rarity") and first_lobby_citizen.has("assigned"), "lobby: citizen entry fields")
	var rect := Rect2(Vector2.ZERO, Vector2(960, 360))
	var markers: Dictionary = HubLobby.layout_markers(rect, lobby.locations())
	_check(markers.size() == 10, "lobby: ten markers laid out")
	var slots: Array[Dictionary] = HubLobby.layout_citizen_slots(rect, markers, "hub_kitchen", 2)
	_check(slots.size() == 2 and not slots[0].get("feet", Vector2.ZERO) == slots[1].get("feet", Vector2.ZERO), "lobby: two distinct citizen slots")
	for slot in slots:
		_check(rect.has_point(slot["feet"] as Vector2), "lobby: citizen slot inside scene")
	var hero_slots: Array[Dictionary] = HubLobby.layout_hero_slots(rect, markers, "hub_kitchen", 2)
	_check(hero_slots.size() == 2 and (hero_slots[0]["feet"] as Vector2) == (slots[0]["feet"] as Vector2), "lobby: citizen slots reuse hero slot geometry")
	# Точка с героями и обывателями (таверна): слоты обывателей не совпадают со слотами героев.
	var tavern_with_hero: Array[Dictionary] = HubLobby.layout_citizen_slots_with_heroes(rect, markers, "hub_tavern", 1, 1)
	var tavern_all_slots: Array[Dictionary] = HubLobby.layout_hero_slots(rect, markers, "hub_tavern", 2)
	_check(tavern_with_hero.size() == 1 and tavern_all_slots.size() == 2, "lobby: shared location allocates separate hero/citizen slots")
	if tavern_with_hero.size() == 1 and tavern_all_slots.size() == 2:
		_check((tavern_with_hero[0]["feet"] as Vector2) == (tavern_all_slots[1]["feet"] as Vector2) and (tavern_with_hero[0]["feet"] as Vector2) != (tavern_all_slots[0]["feet"] as Vector2), "lobby: citizen slot offset past hero slot")
	var plain_without_heroes: Array[Dictionary] = HubLobby.layout_citizen_slots_with_heroes(rect, markers, "hub_kitchen", 0, 2)
	_check(plain_without_heroes.size() == 2 and (plain_without_heroes[0]["feet"] as Vector2) == (slots[0]["feet"] as Vector2), "lobby: no offset when no heroes live at the location")
	_check(HubLobby.layout_citizen_slots_with_heroes(rect, markers, "hub_kitchen", 1, 0).is_empty(), "lobby: zero citizens gives no slots")
	# Idle-анимация: время растёт только при включённой анимации; отключается флагом;
	# скрытая сцена (не в дереве/невидима) не тратит кадры.
	_check(lobby.is_processing(), "lobby: idle processing enabled when citizens present")
	var t0: float = lobby.idle_time()
	lobby.advance_idle(0.5)
	_check(lobby.idle_time() > t0 + 0.49, "lobby: idle time advances")
	lobby._process(0.5)
	_check(is_equal_approx(lobby.idle_time(), t0 + 0.5), "lobby: idle processing skipped while hidden/not in tree")
	lobby.set_idle_animation_enabled(false)
	_check(not lobby.is_processing(), "lobby: idle processing disabled by flag")
	var t1: float = lobby.idle_time()
	lobby._process(0.5)
	_check(is_equal_approx(lobby.idle_time(), t1), "lobby: _process respects disabled idle")
	lobby.advance_idle(0.5)
	_check(lobby.idle_time() > t1 + 0.49, "lobby: explicit advance works even when disabled")
	var no_citizens = HubLobby.new()
	no_citizens.size = Vector2(960, 360)
	no_citizens.set_hub_view({"locations": [{"id": "hub_tavern", "name": "Таверна", "action": "tavern", "anchor_x": 0.5, "anchor_y": 0.5}]})
	_check(not no_citizens.is_processing(), "lobby: no idle processing without citizens")
	no_citizens.free()
	lobby.free()

# --- 14. UI: переключатель категорий, призыв, хаб, обучение -------------------

func _spawn_game(save_path: String, viewport_size: Vector2i = Vector2i.ZERO):
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "ui: main scene loads")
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

func _collect_buttons(node: Node, result: Array) -> void:
	if node is Button:
		result.append(node)
	for child in node.get_children():
		_collect_buttons(child, result)

func _test_ui_wide() -> void:
	_cleanup()
	_check(_write_legacy_save(UI_PATH, 5000), "ui wide: legacy save written")
	var spawned: Dictionary = _spawn_game(UI_PATH)
	if spawned.is_empty():
		return
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	_check(game.gacha_category == "hero" and view.gacha_category == "hero", "ui wide: hero category by default")
	_check(view.gacha_category_buttons.has("hero") and view.gacha_category_buttons.has("civilian"), "ui wide: category toggle buttons built")
	var hero_toggle: Button = view.gacha_category_buttons["hero"]
	var civilian_toggle: Button = view.gacha_category_buttons["civilian"]
	_check(hero_toggle.text == "Герои" and civilian_toggle.text == "Обыватели", "ui wide: toggle captions")
	_check(hero_toggle.button_pressed and not civilian_toggle.button_pressed, "ui wide: hero toggle pressed by default")
	_check(hero_toggle.custom_minimum_size.y >= 48.0 and civilian_toggle.custom_minimum_size.y >= 48.0, "ui wide: toggle touch height 48")
	_check(hero_toggle.focus_mode == Control.FOCUS_NONE and civilian_toggle.focus_mode == Control.FOCUS_NONE, "ui wide: toggles never take focus")
	_check(hero_toggle.icon != null and is_same(hero_toggle.icon, view.assets.icon_texture("party")), "ui wide: hero toggle icon")
	_check(civilian_toggle.icon != null and is_same(civilian_toggle.icon, view.assets.icon_texture("summon_civilian")), "ui wide: civilian toggle icon")
	_check(game.summon_button.text == "Призвать героя (100)", "ui wide: hero single caption (got '%s')" % game.summon_button.text)
	_check(game.summon_multi_button.text == "Призыв ×10 (900)", "ui wide: hero multi caption (got '%s')" % game.summon_multi_button.text)
	# Переключение на обывателей.
	civilian_toggle.pressed.emit()
	await process_frame
	_check(game.gacha_category == "civilian" and view.gacha_category == "civilian", "ui wide: civilian category selected")
	_check(civilian_toggle.button_pressed and not hero_toggle.button_pressed, "ui wide: toggle pressed states updated")
	_check(game.summon_button.text == "Клич у Подножия (50)", "ui wide: civilian single caption (got '%s')" % game.summon_button.text)
	_check(game.summon_multi_button.text == "Клич ×10 (450)", "ui wide: civilian multi caption (got '%s')" % game.summon_multi_button.text)
	var gold_before: int = game.session.gold
	view.clear_log()
	game.summon_button.pressed.emit()
	await process_frame
	var log_text: String = game.log_box.get_parsed_text()
	_check(int(game.gold) == gold_before - 50, "ui wide: civilian summon spends 50 (gold %d -> %d)" % [gold_before, int(game.gold)])
	_check(log_text.contains("Клич «Клич у Подножия» ×1: потрачено 50 золота"), "ui wide: civilian summon header logged")
	_check(log_text.contains("новый житель гильдии") or log_text.contains("знакомый мастер"), "ui wide: civilian summon result logged")
	_check(log_text.contains("Прогресс сохранён."), "ui wide: civilian summon autosaved")
	_check(game.session.residents.size() >= 1, "ui wide: resident created")
	var saved_after_summon: Dictionary = _load_json(UI_PATH)
	_check((saved_after_summon.get("residents", []) as Array).size() == game.session.residents.size() and (saved_after_summon.get("residents", []) as Array).size() >= 1, "ui wide: residents autosaved")
	# Пакетный призыв обывателей через кнопку.
	game.log_box.clear()
	game.summon_multi_button.pressed.emit()
	await process_frame
	var multi_log: String = game.log_box.get_parsed_text()
	_check(multi_log.contains("Клич «Клич у Подножия» ×10: потрачено 450 золота"), "ui wide: civilian multi logged")
	_check(int(game.session.gacha_state.get("total_pulls", 0)) == 11, "ui wide: civilian pulls counted (got %d)" % int(game.session.gacha_state.get("total_pulls", 0)))
	# Возврат к героям: призыв героев работает как раньше.
	hero_toggle.pressed.emit()
	await process_frame
	_check(game.gacha_category == "hero" and game.summon_button.text == "Призвать героя (100)", "ui wide: hero category restored")
	var heroes_before: int = game.session.heroes.size() + game.session.reserve.size()
	game.log_box.clear()
	game.summon_button.pressed.emit()
	await process_frame
	var hero_log: String = game.log_box.get_parsed_text()
	_check(hero_log.contains("Призыв «Зов Башни» ×1: потрачено 100 золота"), "ui wide: hero summon still logs after category switch")
	var heroes_after: int = game.session.heroes.size() + game.session.reserve.size()
	if hero_log.contains("новый герой"):
		_check(heroes_after == heroes_before + 1, "ui wide: new hero added after category switch")
	else:
		_check(hero_log.contains("дубликат") and heroes_after == heroes_before, "ui wide: duplicate hero gives gold and keeps roster")
	# Хаб: рабочая точка с жителями, назначение и обучение из панели точки.
	var session = game.session
	# Готовим предсказуемых жителей: повар с боевым талантом и торговец.
	var cook := _generate_resident(session, 9001, "prof_cook", "class", "class_warrior")
	var merchant := _generate_resident(session, 9002, "prof_merchant", "craft")
	session.residents.append(cook)
	session.residents.append(merchant)
	game.gold = 5000
	game._refresh_ui()
	await process_frame
	game._open_hub()
	await process_frame
	_check(game.view.is_hub_visible(), "ui wide: hub opened")
	game._select_hub_location("hub_merchant", false)
	await process_frame
	_check(game.hub_selected_location == "hub_merchant", "ui wide: merchant location selected")
	var hub_residents_text: String = view.hub_residents_label.text
	_check(hub_residents_text.contains("Рабочее место: Торговец, занято 0 из 1."), "ui wide: craft point workers text (%s)" % hub_residents_text)
	_check(hub_residents_text.contains("За день: Торговая выручка"), "ui wide: craft point output text")
	_check(view.hub_citizen_actions_row.visible, "ui wide: citizen actions row visible for residents")
	var assign_button := _button_by_exact_text(view.hub_citizen_actions_row, "Назначить: %s" % String(merchant.get("name", "")))
	_check(assign_button != null and not assign_button.disabled, "ui wide: assign action button for idle merchant")
	_check(assign_button != null and assign_button.custom_minimum_size.y >= 48.0 and assign_button.focus_mode == Control.FOCUS_NONE, "ui wide: citizen action touch/focus")
	if assign_button != null:
		view.clear_hub_log()
		assign_button.pressed.emit()
		await process_frame
		_check(String(session.civilian_state.get("assignments", {}).get(String(merchant.get("id", "")), "")) == "hub_merchant", "ui wide: assign action assigns resident")
		_check(view.hub_log.get_parsed_text().contains("назначена на точку «Лавка «Медный Гвоздь»»"), "ui wide: assign logged in hub log (%s)" % view.hub_log.get_parsed_text())
		_check(session.hub_state["visited"].has("hub_merchant"), "ui wide: merchant visited")
	_check(view.hub_residents_label.text.contains("Работают: %s (подмастерье)." % String(merchant.get("name", ""))), "ui wide: assigned merchant shown as worker (%s)" % view.hub_residents_label.text)
	var unassign_button := _button_by_exact_text(view.hub_citizen_actions_row, "Снять: %s" % String(merchant.get("name", "")))
	_check(unassign_button != null and not unassign_button.disabled, "ui wide: unassign action button for assigned merchant")
	if unassign_button != null:
		unassign_button.pressed.emit()
		await process_frame
		_check(not (session.civilian_state.get("assignments", {}) as Dictionary).has(String(merchant.get("id", ""))), "ui wide: unassign action removes assignment")
	# Кухня: назначение повара, обучение в бойца, повышение мастера.
	game._select_hub_location("hub_kitchen", false)
	await process_frame
	_check(String(view.hub_location_name_label.text) == "Кухня", "ui wide: kitchen selected")
	var cook_assign := _button_by_exact_text(view.hub_citizen_actions_row, "Назначить: %s" % String(cook.get("name", "")))
	_check(cook_assign != null and not cook_assign.disabled, "ui wide: assign button for cook")
	if cook_assign != null:
		cook_assign.pressed.emit()
		await process_frame
	var train_button := _button_by_text_prefix(view.hub_citizen_actions_row, "Обучить: %s → " % String(cook.get("name", "")))
	_check(train_button != null and not train_button.disabled and train_button.text.contains("Воин") and train_button.text.contains("120"), "ui wide: train action button for class-talent cook (%s)" % (train_button.text if train_button != null else "none"))
	var master_button := _button_by_text_prefix(view.hub_citizen_actions_row, "Мастер: %s (" % String(cook.get("name", "")))
	_check(master_button != null and master_button.disabled and master_button.tooltip_text.contains("недостаточно опыта"), "ui wide: master action disabled with mastery tooltip (%s / %s)" % [(master_button.text if master_button != null else "none"), (master_button.tooltip_text if master_button != null else "none")])
	var gold_before_train: int = session.gold
	if train_button != null:
		view.clear_hub_log()
		train_button.pressed.emit()
		await process_frame
		_check(session.gold == gold_before_train - 120, "ui wide: training cost paid from hub (%d -> %d)" % [gold_before_train, session.gold])
		_check(view.hub_log.get_parsed_text().contains("Обучение завершено: %s — Воин" % String(cook.get("name", ""))), "ui wide: training logged in hub log (%s)" % view.hub_log.get_parsed_text())
		_check(session.get_resident(String(cook.get("id", ""))).is_empty(), "ui wide: trained resident removed from hub")
		_check(_button_by_text_prefix(view.hub_citizen_actions_row, "Обучить: %s → " % String(cook.get("name", ""))) == null, "ui wide: trained resident actions removed")
	# Повышение мастера через панель точки: мастерство 40 и подмастерье-повар.
	var cook_master := _generate_resident(session, 9003, "prof_cook", "craft")
	cook_master["mastery"] = 40
	session.residents.append(cook_master)
	game._refresh_ui()
	await process_frame
	var master_ready := _button_by_text_prefix(view.hub_citizen_actions_row, "Мастер: %s (" % String(cook_master.get("name", "")))
	_check(master_ready != null and not master_ready.disabled, "ui wide: master action enabled with enough mastery")
	if master_ready != null:
		view.clear_hub_log()
		master_ready.pressed.emit()
		await process_frame
		var promoted: Dictionary = session.get_resident(String(cook_master.get("id", "")))
		_check(String(promoted.get("mastery_level", "")) == "master", "ui wide: master promotion applied from hub")
		_check(view.hub_log.get_parsed_text().contains("теперь мастер профессии"), "ui wide: promotion logged in hub log")
	# День гильдии из хаба логирует работу обывателей: назначаем повара-мастера.
	var cook_master_assign := _button_by_exact_text(view.hub_citizen_actions_row, "Назначить: %s" % String(cook_master.get("name", "")))
	if cook_master_assign != null and not cook_master_assign.disabled:
		cook_master_assign.pressed.emit()
		await process_frame
	game._select_hub_location("hub_tavern", false)
	await process_frame
	var guild_day_button: Button = null
	for raw_button in _row_buttons(game.hub_actions_row):
		if (raw_button as Button).text.contains("Прожить день"):
			guild_day_button = raw_button
	_check(guild_day_button != null, "ui wide: guild day button in tavern")
	if guild_day_button != null:
		view.clear_hub_log()
		guild_day_button.pressed.emit()
		await process_frame
		_check(view.hub_log.get_parsed_text().contains("День гильдии"), "ui wide: guild day logged in hub")
		if String(session.get_resident(String(cook_master.get("id", ""))).get("mastery_level", "")) == "master" and String((session.civilian_state.get("assignments", {}) as Dictionary).get(String(cook_master.get("id", "")), "")) == "hub_kitchen":
			_check(view.hub_log.get_parsed_text().contains("Работа обывателей"), "ui wide: guild day logs resident work")
	# Рабочие точки: быстрые craft-действия присутствуют.
	game._select_hub_location("hub_forge", false)
	await process_frame
	_check(view.hub_residents_label.text.contains("Рабочее место: Кузнец"), "ui wide: forge shows workplace info (%s)" % view.hub_residents_label.text)
	_check(_row_buttons(game.hub_actions_row).size() == 2 and _button_by_text_prefix(game.hub_actions_row, "Назначить на точку") != null and _button_by_text_prefix(game.hub_actions_row, "Снять с точки") != null, "ui wide: craft quick actions present")
	var quick_assign_button := _button_by_text_prefix(game.hub_actions_row, "Назначить на точку")
	if quick_assign_button != null:
		var assign_before: Dictionary = (session.civilian_state.get("assignments", {}) as Dictionary).duplicate(true)
		view.clear_hub_log()
		quick_assign_button.pressed.emit()
		await process_frame
		var quick_log: String = view.hub_log.get_parsed_text()
		_check(quick_log.contains("назначена на точку «Кузница»") or quick_log.contains("нет свободных жителей этой профессии"), "ui wide: quick assign either assigns a blacksmith or explains refusal (%s)" % quick_log)
		var quick_assigned := quick_log.contains("назначена")
		_check((session.civilian_state.get("assignments", {}) as Dictionary).size() == assign_before.size() + (1 if quick_assigned else 0), "ui wide: quick assign assignment count consistent")
	game._close_hub()
	await process_frame
	if spawned["viewport"] != null:
		(spawned["viewport"] as Node).queue_free()
	else:
		game.queue_free()
	await process_frame

func _test_ui_compact() -> void:
	_cleanup()
	_check(_write_legacy_save(UI_COMPACT_PATH, 5000), "ui compact: legacy save written")
	var spawned: Dictionary = _spawn_game(UI_COMPACT_PATH, Vector2i(800, 450))
	if spawned.is_empty():
		return
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var view = game.view
	_check(game.layout_mode() == "compact", "ui compact: compact layout (%s)" % game.layout_mode())
	var buttons: Array = []
	_collect_buttons(view.controls_scroll, buttons)
	_check(buttons.size() == 19, "ui compact: 19 control buttons (got %d)" % buttons.size())
	var all_touch := true
	var all_icons := true
	for raw_button in buttons:
		var button: Button = raw_button
		if button.custom_minimum_size.y < 48.0 or button.focus_mode != Control.FOCUS_NONE:
			all_touch = false
		if button.icon == null:
			all_icons = false
	_check(all_touch, "ui compact: all control buttons 48px and no focus")
	_check(all_icons, "ui compact: all control buttons have icons")
	var civilian_toggle: Button = view.gacha_category_buttons["civilian"]
	var hero_toggle: Button = view.gacha_category_buttons["hero"]
	_check(civilian_toggle != null and hero_toggle != null, "ui compact: category toggles present")
	_check(not civilian_toggle.icon == null and is_same(civilian_toggle.icon, view.assets.icon_texture("summon_civilian")), "ui compact: civilian toggle icon")
	view.set_compact_tab("controls")
	await process_frame
	_check(view.controls_panel.visible, "ui compact: controls tab visible")
	civilian_toggle.pressed.emit()
	await process_frame
	_check(game.gacha_category == "civilian" and game.summon_button.text == "Клич у Подножия (50)", "ui compact: civilian category selected in compact")
	var gold_before: int = game.session.gold
	game.summon_button.pressed.emit()
	await process_frame
	_check(int(game.gold) == gold_before - 50 and game.session.residents.size() >= 1, "ui compact: civilian summon works in compact")
	_check(game.log_box.get_parsed_text().contains("Клич «Клич у Подножия» ×1: потрачено 50 золота"), "ui compact: civilian summon logged")
	view.set_compact_tab("battle")
	await process_frame
	game._open_hub()
	await process_frame
	_check(game.view.is_hub_visible() and game.hub_lobby.locations().size() == 10, "ui compact: hub opens with ten locations")
	game._select_hub_location("hub_kitchen", false)
	await process_frame
	_check(view.hub_location_name_label.text == "Кухня", "ui compact: craft point selected")
	_check(view.hub_residents_label.text.contains("Рабочее место: Повар"), "ui compact: craft point panel shows workplace info")
	_check(view.hub_residents_label.text.contains("Рабочее место: Повар"), "ui compact: craft point panel text")
	game._close_hub()
	await process_frame
	viewport.queue_free()
	await process_frame

# --- 15. Переполнение слотов в отредактированном сейве -------------------------

func _test_overflow_assignments() -> void:
	_cleanup()
	var session = _new_unlocked_session(SAVE_PATH)
	var smith_ids: Array[String] = []
	var class_ids := ["class_warrior", "class_archer", "class_mage"]
	for i in range(3):
		var smith := _generate_resident(session, 7100 + i, "prof_blacksmith", "class", String(class_ids[i]))
		session.residents.append(smith)
		smith_ids.append(String(smith.get("id", "")))
	_check(smith_ids.size() == 3, "overflow: three blacksmiths prepared")
	_check(bool(session.assign_resident(smith_ids[0], "").get("ok", false)), "overflow: first blacksmith assigned")
	_check(bool(session.assign_resident(smith_ids[1], "").get("ok", false)), "overflow: second blacksmith assigned")
	var third_assign: Dictionary = session.assign_resident(smith_ids[2], "")
	_check(not bool(third_assign.get("ok", true)) and String(third_assign.get("reason", "")) == "no_free_slot", "overflow: third blacksmith rejected by slots")
	_check(session.save_progress(), "overflow: base save written")
	var payload: Dictionary = _load_json(SAVE_PATH)
	var assignments: Dictionary = (payload.get("civilian", {}) as Dictionary).get("assignments", {})
	_check(assignments.size() == 2, "overflow: base save has two assignments (%d)" % assignments.size())
	assignments[smith_ids[2]] = "hub_forge"
	payload["civilian"] = {"assignments": assignments}
	_write_json(SAVE_PATH, payload)
	var tampered = GameSession.new(SAVE_PATH)
	tampered.load_or_create()
	_check(tampered.residents.size() == 3, "overflow: three residents loaded")
	_check(int(tampered.get_training_discount_percent()) == 20, "overflow: discount respects two work slots (got %d)" % tampered.get_training_discount_percent())
	_check(tampered.get_combat_train_cost() == 96, "overflow: discounted training cost uses two workers only")
	var view: Dictionary = tampered.get_hub_view()
	var forge: Dictionary = {}
	for raw_location in (view.get("locations", []) as Array):
		if typeof(raw_location) == TYPE_DICTIONARY and String((raw_location as Dictionary).get("id", "")) == "hub_forge":
			forge = raw_location
	_check((forge.get("workers", []) as Array).size() == 2 and int(forge.get("assigned_count", -1)) == 2, "overflow: hub view shows only two workers at forge")
	var forge_citizens := 0
	for raw_citizen in (forge.get("citizens", []) as Array):
		if typeof(raw_citizen) == TYPE_DICTIONARY:
			forge_citizens += 1
			_check(String((raw_citizen as Dictionary).get("id", "")) != smith_ids[2] or not bool((raw_citizen as Dictionary).get("assigned", false)), "overflow: over-slot resident not marked assigned")
	_check(forge_citizens == 3, "overflow: all three blacksmiths still visible near forge")
	var report: Dictionary = tampered.simulate_guild_cycle(1)
	var workshops: Dictionary = report.get("workshops", {})
	_check(int(workshops.get("worked", -1)) == 2, "overflow: only two residents work beyond slots (got %d)" % int(workshops.get("worked", -1)))
	_check((workshops.get("workers", []) as Array).size() == 2, "overflow: workers report has two entries")
	var mastery_gained: Dictionary = workshops.get("mastery_gained", {})
	_check(mastery_gained.size() == 2 and not mastery_gained.has(smith_ids[2]), "overflow: third resident gains no mastery")
	_check(tampered.residents.size() == 3, "overflow: tampered residents kept in memory")
	_check(tampered.save_progress(), "overflow: save after tampered load")
	var resaved: Dictionary = _load_json(SAVE_PATH)
	var resaved_assignments: Dictionary = (resaved.get("civilian", {}) as Dictionary).get("assignments", {})
	_check(resaved_assignments.size() == 2 and not resaved_assignments.has(smith_ids[2]), "overflow: over-slot assignment dropped on next save")
	_check((resaved.get("residents", []) as Array).size() == 3, "overflow: all residents still saved (no silent loss)")
