extends SceneTree

## Одиночный старт новой игры INFINITE TOWER: один авторский герой из
## настраиваемого стартового пула (этап H1 — Магнус; HeroGenerator остаётся
## dev/legacy-инструментом), сольные этажи 1..5, гейтинг гильдии
## (призыв/состав/доска/хаб), разблокировка после рубежа, совместимость
## старых сейвов и UI-подсказки.

const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const HeroGenerator = preload("res://scripts/domain/heroes/hero_generator.gd")
const HeroGeneratorConfigLoader = preload("res://scripts/infrastructure/hero_generator_config_loader.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const MemorySaveRepository = preload("res://tools/memory_save_repository.gd")
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://solo_start_tests"
const TEST_PATH := "user://solo_start_tests/solo_save.json"
const TEST_PATH_B := "user://solo_start_tests/solo_save_b.json"
const LEGACY_PATH := "user://solo_start_tests/legacy_save.json"
const UI_SAVE_PATH := "user://solo_start_tests/ui_save.json"
const UI_COMPACT_PATH := "user://solo_start_tests/ui_compact_save.json"
const FIXED_IDS := ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"]
const FIXED_NAMES := ["Рейн", "Лира", "Элвин", "Мира", "Бран", "Тим", "Кай", "Ная", "Вейла"]
const CLASS_NAMES := [
	"Воин", "Лучник", "Маг", "Поддержка", "Страж",
	"Алхимик", "Кровавый охотник", "Шаман", "Воевода", "Звездочёт", "Магус",
	"Мистик", "Егерь", "Хранитель рун", "Савант", "Альтернативный Варвар",
	"Альтернативный Воин", "Альтернативный монах", "Альтернативный Плут",
	"Неупокоенная душа",
]
const CLASS_IDS := [
	"class_warrior", "class_archer", "class_mage", "class_support", "class_guardian",
	"class_alchemist", "class_blood_hunter", "class_shaman", "class_warlord",
	"class_stargazer", "class_magus", "class_mystic", "class_jaeger",
	"class_runekeeper", "class_savant", "class_alternate_barbarian",
	"class_alternate_fighter", "class_alternate_monk", "class_alternate_rogue",
	"class_the_lingering_soul",
]
const MAX_ROUNDS := 200
const START_NEW_GAME_SEED := 424242

class FailingCatalogLoader:
	var last_error := ""
	func load_all() -> Dictionary:
		last_error = "fake catalog failure"
		return {}

class FailingConfigLoader:
	var last_error := ""
	func load_config(_path: String = "") -> Dictionary:
		last_error = "fake config failure"
		return {}

class FailingRulesLoader:
	var last_error := ""
	func load_rules(_path: String = "") -> Dictionary:
		last_error = "fake rules failure"
		return {}

class ZeroLimitRulesLoader:
	var last_error := ""
	func load_rules(_path: String = "") -> Dictionary:
		return {"solo_floor_limit": 0}

var _passed := 0
var _failed := 0
var _rules: Dictionary = {}
var _catalogs: Dictionary = {}
var _config: Dictionary = {}
var _generator = HeroGenerator.new()

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	var rules_loader = BattleRulesLoader.new()
	_rules = rules_loader.load_rules()
	if _rules.is_empty():
		printerr("FAIL: battle rules failed: %s" % rules_loader.last_error)
		quit(1)
		return
	var catalog_loader = RpgCatalogLoader.new()
	_catalogs = catalog_loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: RPG catalogs failed: %s" % catalog_loader.last_error)
		quit(1)
		return
	var config_loader = HeroGeneratorConfigLoader.new()
	_config = config_loader.load_config()
	if _config.is_empty():
		printerr("FAIL: generator config failed: %s" % config_loader.last_error)
		quit(1)
		return
	await process_frame
	_test_new_game_authored_starter()
	_test_solo_gating_and_unlock_flow()
	_test_solo_floors_single_hero_battle()
	_test_solo_campaign_growth_per_class()
	_test_authored_magnus_solo_campaign()
	_test_legacy_saves_still_work()
	_test_fallback_start_and_tampered_state()
	await _test_ui_gating_and_hints()
	await _test_ui_compact_and_hub()
	_cleanup()
	print("\nSoloStart tests: %d passed, %d failed" % [_passed, _failed])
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

func _new_solo_session(seed_value: int) -> GameSession:
	var session = GameSession.new("", MemorySaveRepository.new())
	session.new_game_seed = seed_value
	session.load_or_create()
	return session

func _all_heroes_full(heroes: Array) -> bool:
	for hero in heroes:
		if int(hero.get("hp", -1)) != int(hero.get("max_hp", -2)):
			return false
		if not bool(hero.get("alive", false)):
			return false
	return true

# --- 1. Новая игра: ровно один авторский герой из стартового пула ---------

func _test_new_game_authored_starter() -> void:
	var session = _new_solo_session(START_NEW_GAME_SEED)
	_check(session.heroes.size() == 1, "new game: exactly one starter hero (got %d)" % session.heroes.size())
	_check(session.reserve.is_empty(), "new game: reserve is empty")
	_check(session.floor_number == 1 and session.gold == 100, "new game: floor 1 and 100 gold")
	_check(session.load_notice.is_empty(), "new game: no load notice")
	_check(session.solo_start and session.starter_seed == START_NEW_GAME_SEED, "new game: solo start flag and injected seed")
	if session.heroes.size() != 1:
		return
	var hero: Dictionary = session.heroes[0]
	var hero_id := String(hero.get("id", ""))
	# Этап H1: новый старт — авторский герой из content/heroes/starter_pool.json
	# (пул из одного героя — Магнус); процедурной генерации в новой игре нет.
	_check(hero_id == "magnus", "new game: starter is authored Magnus (%s)" % hero_id)
	_check(not hero.has("generation_seed"), "new game: authored starter has no generation_seed")
	_check(not FIXED_IDS.has(hero_id), "new game: starter id is not from fixed legacy roster")
	_check(String(hero.get("name", "")) == "Магнус", "new game: starter name is Magnus (%s)" % String(hero.get("name", "")))
	_check(String(hero.get("class", "")) == "Паладин", "new game: starter class is Paladin (%s)" % String(hero.get("class", "")))
	_check(String((hero.get("rpg", {}) as Dictionary).get("race_id", "")) == "race_giff", "new game: starter race is giff")
	_check(int(hero.get("level", 0)) == 1 and int(hero.get("xp", -1)) == 0, "new game: level 1 and zero xp")
	_check(int(hero.get("hp", 0)) == int(hero.get("max_hp", -1)) and int(hero.get("max_hp", 0)) >= 1, "new game: full hp")
	_check(String(hero.get("rarity", "")) == "SSR", "new game: authored rarity SSR (%s)" % String(hero.get("rarity", "")))
	_check(int(hero.get("stars", 0)) == 5 and String(hero.get("element", "")) == "light" and (hero.get("roles", []) as Array).has("tank") and (hero.get("roles", []) as Array).has("support"), "new game: 5-star light tank/support metadata")
	_check(hero.has("rpg") and hero.has("life") and hero.has("appearance"), "new game: hero has rpg, life and appearance")
	_check(String((hero.get("life", {}) as Dictionary).get("personality", {}).get("bio", "")).contains("гифф"), "new game: hero has authored biography")
	_check((hero.get("rpg", {}) as Dictionary).has("class_id") and (hero.get("rpg", {}) as Dictionary).has("race_id"), "new game: hero has rpg profile")
	_check(String((hero.get("rpg", {}) as Dictionary).get("class_id", "")) == "class_paladin", "new game: rpg class matches authored hero")
	var view: Dictionary = session.get_solo_start_view()
	_check(bool(view.get("solo_phase", false)) and bool(view.get("guild_locked", false)) and not bool(view.get("guild_unlocked", true)), "new game: solo phase active, guild locked")
	_check(int(view.get("solo_floor_limit", 0)) == 5, "new game: solo floor limit is 5")
	_check(int(view.get("floors_remaining", 0)) == 5, "new game: 5 solo floors remaining")
	_check(String(view.get("lock_hint", "")) == "Откроется после этажа 5", "new game: lock hint text")
	# Детерминизм: тот же seed — тот же герой; при пуле из одного героя другой
	# seed даёт того же Магнуса, но другой world_seed (выбор разных героев из
	# пула 2+ проверяется в test_authored_heroes.gd).
	var again = _new_solo_session(START_NEW_GAME_SEED)
	_check(again.heroes.size() == 1 and JSON.stringify(again.heroes[0]) == JSON.stringify(hero), "new game: same seed yields identical authored hero")
	var other = _new_solo_session(START_NEW_GAME_SEED + 1)
	_check(other.heroes.size() == 1 and String(other.heroes[0].get("id", "")) == "magnus", "new game: another seed with single-hero pool yields Magnus")
	_check(other.world_seed != session.world_seed, "new game: another seed yields another world_seed")
	# Случайный seed (0 по умолчанию) не равен нулю и сохраняется.
	var random_session = GameSession.new("", MemorySaveRepository.new())
	random_session.load_or_create()
	_check(random_session.heroes.size() == 1 and random_session.starter_seed > 0 and random_session.solo_start, "new game: random seed picked and stored")
	_check(String(random_session.heroes[0].get("id", "")) == "magnus" and not (random_session.heroes[0] as Dictionary).has("generation_seed"), "new game: random seed still picks authored hero")
	# Сохранение/загрузка авторского героя и seed.
	_cleanup()
	var file_session = GameSession.new(TEST_PATH)
	file_session.new_game_seed = START_NEW_GAME_SEED
	file_session.load_or_create()
	var saved_hero_id := String(file_session.heroes[0].get("id", ""))
	file_session.apply_battle_result(true, _rules)
	_check(file_session.save_progress(), "persist: new solo game saves")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1 and String(reloaded.heroes[0].get("id", "")) == saved_hero_id, "persist: authored hero restored")
	_check(reloaded.solo_start and reloaded.starter_seed == START_NEW_GAME_SEED, "persist: solo flag and starter seed restored")
	_check(reloaded.floor_number == 2 and int(reloaded.heroes[0].get("xp", 0)) > 0, "persist: progress and xp restored")
	_check(reloaded.is_guild_locked(), "persist: still solo phase after floor 1")

# --- 2. Гейтинг гильдии и разблокировка после этажа 5 ----------------------

func _test_solo_gating_and_unlock_flow() -> void:
	var session = _new_solo_session(START_NEW_GAME_SEED)
	var hero: Dictionary = session.heroes[0]
	var hero_id := String(hero.get("id", ""))
	# Закрытые гильдейские операции.
	var summon_blocked: Dictionary = session.summon_heroes("", false, 777)
	_check(not bool(summon_blocked.get("ok", true)) and String(summon_blocked.get("reason", "")) == "guild_locked", "gating: summon refused during solo floors")
	_check(session.gold == 100 and session.heroes.size() == 1 and session.reserve.is_empty(), "gating: refused summon changes nothing")
	var summon_multi_blocked: Dictionary = session.summon_heroes("", true, 777)
	_check(not bool(summon_multi_blocked.get("ok", true)) and String(summon_multi_blocked.get("reason", "")) == "guild_locked", "gating: multi summon refused during solo floors")
	var promote_blocked: Dictionary = session.promote_reserve_hero("any")
	_check(not bool(promote_blocked.get("ok", true)) and String(promote_blocked.get("reason", "")) == "guild_locked", "gating: promote refused during solo floors")
	var demote_blocked: Dictionary = session.demote_party_hero(hero_id)
	_check(not bool(demote_blocked.get("ok", true)) and String(demote_blocked.get("reason", "")) == "guild_locked", "gating: demote refused during solo floors")
	var swap_blocked: Dictionary = session.swap_reserve_and_party("a", "b")
	_check(not bool(swap_blocked.get("ok", true)) and String(swap_blocked.get("reason", "")) == "guild_locked", "gating: swap refused during solo floors")
	var claim_blocked: Dictionary = session.claim_mission("mission_first_victory")
	_check(not bool(claim_blocked.get("ok", true)) and String(claim_blocked.get("reason", "")) == "guild_locked", "gating: single mission claim refused during solo floors")
	var claim_all_blocked: Dictionary = session.claim_completed_missions()
	_check(not bool(claim_all_blocked.get("ok", true)) and String(claim_all_blocked.get("reason", "")) == "guild_locked", "gating: mission rewards claim refused during solo floors")
	# Доступные действия: таверна (день гильдии, отдых), лавка, командир, Врата (бой).
	var guild_day: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(guild_day.get("ok", false)), "allowed: guild day (tavern) works during solo floors")
	var rest_action: Dictionary = session.apply_commander_action(hero_id, "rest")
	_check(bool(rest_action.get("ok", false)), "allowed: commander rest works during solo floors")
	var buy: Dictionary = session.buy_item(hero_id, GameSession.CONSUMABLE_RESTOCK_ITEM_ID, 1)
	_check(bool(buy.get("ok", false)) and session.gold == 50, "allowed: merchant buy works during solo floors")
	var sell: Dictionary = session.sell_item(hero_id, GameSession.CONSUMABLE_RESTOCK_ITEM_ID, 1)
	_check(bool(sell.get("ok", false)), "allowed: merchant sell works during solo floors")
	var collection: Array[Dictionary] = session.get_collection_view()
	_check(collection.size() == 1 and String(collection[0].get("location", "")) == "party", "collection: single starter in party at start")
	# Хаб: закрытые точки и один житель в доступной таверне.
	var hub_view: Dictionary = session.get_hub_view()
	_check(not hub_view.is_empty(), "hub: content available")
	var locations: Array = hub_view.get("locations", [])
	_check(locations.size() == 10, "hub: ten locations (6 base + 4 craft points)")
	var by_id := {}
	var residents_total := 0
	var solo_locked_ids := ["hub_summon_circle", "hub_barracks", "hub_mission_board", "hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary"]
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		var location_id := String(location.get("id", ""))
		by_id[location_id] = location
		var location_residents: Array = location.get("residents", [])
		residents_total += location_residents.size()
		if solo_locked_ids.has(location_id):
			_check(bool(location.get("locked", false)), "hub: %s locked during solo floors" % location_id)
			_check(String(location.get("locked_hint", "")) == "Откроется после этажа 5", "hub: %s locked hint" % location_id)
		else:
			_check(not bool(location.get("locked", true)), "hub: %s available during solo floors" % location_id)
			_check(String(location.get("locked_hint", "x")).is_empty(), "hub: %s has no lock hint" % location_id)
	_check(residents_total == 1, "hub: exactly one resident at start (got %d)" % residents_total)
	_check(by_id.has("hub_tavern") and (by_id["hub_tavern"].get("residents", []) as Array).size() == 1, "hub: starter lives in available tavern")
	_check(by_id.has("hub_barracks") and (by_id["hub_barracks"].get("residents", []) as Array).is_empty(), "hub: locked barracks has no residents")
	var named_resident: Dictionary = ((by_id["hub_tavern"].get("residents", []) as Array)[0] as Dictionary)
	_check(String(named_resident.get("name", "")) == String(hero.get("name", "")), "hub: resident is the authored starter")
	var hub_formatter = HubFormatter.new()
	_check(hub_formatter.locked_hint(5) == "Откроется после этажа 5", "hub formatter: lock hint text")
	var locked_actions: Array[Dictionary] = hub_formatter.locked_actions(5)
	_check(locked_actions.size() == 1 and bool(locked_actions[0].get("disabled", false)) and String(locked_actions[0].get("label", "")) == "Откроется после этажа 5", "hub formatter: single disabled lock action")
	# Проходим сольные этажи 1..4: гильдия всё ещё закрыта.
	for floor_index in range(1, 5):
		var before: Dictionary = session.apply_battle_result(true, _rules)
		_check(bool(before.get("ok", true)) and not bool(before.get("guild_unlocked_now", false)), "solo floor %d: no guild unlock yet" % floor_index)
		_check(session.floor_number == floor_index + 1 and session.is_guild_locked(), "solo floor %d: guild still locked" % floor_index)
	# Задания копят прогресс, но награды недоступны до открытия гильдии.
	var missions_view: Array[Dictionary] = session.get_missions_view()
	var missions_by_id := {}
	for mission in missions_view:
		missions_by_id[String(mission.get("mission_id", ""))] = mission
	_check(missions_by_id.has("mission_first_victory") and bool(missions_by_id["mission_first_victory"].get("completed", false)), "missions: first victory completed during solo floors")
	_check(missions_by_id.has("mission_solo_milestone") and int(missions_by_id["mission_solo_milestone"].get("progress", 0)) == 5, "missions: solo milestone progress 5/6 before threshold (got %d)" % int((missions_by_id.get("mission_solo_milestone", {}) as Dictionary).get("progress", -1)))
	_check(missions_by_id.has("mission_solo_milestone") and not bool(missions_by_id["mission_solo_milestone"].get("completed", true)), "missions: solo milestone not completed before floor 5 cleared")
	_check(missions_by_id.has("mission_floor_3") and bool(missions_by_id["mission_floor_3"].get("completed", false)), "missions: floor 3 mission completed")
	_check(missions_by_id.has("mission_first_summon") and int(missions_by_id["mission_first_summon"].get("progress", 0)) == 0, "missions: summon mission not progressed before unlock")
	_check(session.get_claimable_mission_count() >= 2, "missions: completed missions await claiming")
	# Победа на этаже 5 открывает гильдию.
	var gold_before_unlock: int = session.gold
	var unlock_result: Dictionary = session.apply_battle_result(true, _rules)
	_check(bool(unlock_result.get("guild_unlocked_now", false)), "unlock: victory on floor 5 unlocks guild")
	_check(session.floor_number == 6, "unlock: floor advanced to 6")
	_check(not session.is_guild_locked() and not session.is_solo_phase() and bool(session.get_solo_start_view().get("guild_unlocked", false)), "unlock: solo phase finished")
	var reward_gold := int(unlock_result.get("gold_reward", 0))
	_check(reward_gold == 30 + 5 * 5 + 40, "unlock: solo floor 5 reward includes solo bonus (%d)" % reward_gold)
	_check(session.gold == gold_before_unlock + reward_gold, "unlock: gold increased by reward")
	_check(session.solo_start and session.starter_seed == START_NEW_GAME_SEED, "unlock: solo start flag kept for save")
	# После открытия награды заданий доступны.
	_check(int((missions_by_id.get("mission_solo_milestone", {}) as Dictionary).get("progress", 0)) == 5, "unlock: previous mission snapshot unchanged")
	var unlock_missions: Array[Dictionary] = session.get_missions_view()
	var solo_completed := false
	for mission in unlock_missions:
		if String(mission.get("mission_id", "")) == "mission_solo_milestone":
			solo_completed = bool(mission.get("completed", false)) and int(mission.get("progress", 0)) == 6
	_check(solo_completed, "unlock: solo milestone completed after floor 5 cleared")
	var claim: Dictionary = session.claim_completed_missions()
	_check(bool(claim.get("ok", false)), "unlock: mission rewards claimable after guild opens")
	_check(int(claim.get("total_gold", 0)) == 40 + 60 + 80 + 120, "unlock: claimed first-step missions gold (got %d)" % int(claim.get("total_gold", 0)))
	_check(session.gold >= 100, "unlock: gold at threshold is enough for first summon (%d)" % session.gold)
	# Хаб после разблокировки.
	var unlocked_hub: Dictionary = session.get_hub_view()
	var unlocked_by_id := {}
	for raw_location in (unlocked_hub.get("locations", []) as Array):
		if typeof(raw_location) == TYPE_DICTIONARY:
			unlocked_by_id[String((raw_location as Dictionary).get("id", ""))] = raw_location
	_check(unlocked_by_id.has("hub_summon_circle") and not bool(unlocked_by_id["hub_summon_circle"].get("locked", true)), "unlock: summon circle available")
	_check(unlocked_by_id.has("hub_barracks") and not bool(unlocked_by_id["hub_barracks"].get("locked", true)), "unlock: barracks available")
	_check(unlocked_by_id.has("hub_mission_board") and not bool(unlocked_by_id["hub_mission_board"].get("locked", true)), "unlock: mission board available")
	_check(String(unlocked_by_id["hub_summon_circle"].get("locked_hint", "x")).is_empty(), "unlock: no lock hint after unlock")
	# Призыв доступен; новый герой встаёт в свободный слот отряда.
	var gold_before_summon: int = session.gold
	var summon: Dictionary = session.summon_heroes("", false, 20260101)
	_check(bool(summon.get("ok", false)) and int(summon.get("total_cost", 0)) == 100, "unlock: summon works after floor 5 (reason %s)" % String(summon.get("reason", "")))
	_check(session.gold == gold_before_summon - 100, "unlock: summon cost paid")
	_check(session.heroes.size() >= 2 and session.heroes.size() <= 5, "unlock: new hero joins party (%d)" % session.heroes.size())
	var summon_missions: Variant = summon.get("missions", {})
	_check(typeof(summon_missions) == TYPE_DICTIONARY and bool((summon_missions as Dictionary).get("ok", false)), "unlock: summon reports mission events")
	var missions_after_summon: Array[Dictionary] = session.get_missions_view()
	var summon_progress := 0
	var party_progress := 0
	for mission in missions_after_summon:
		if String(mission.get("mission_id", "")) == "mission_first_summon":
			summon_progress = int(mission.get("progress", 0))
		if String(mission.get("mission_id", "")) == "mission_party_of_three":
			party_progress = int(mission.get("progress", 0))
	_check(summon_progress == 1, "missions: first summon mission progressed (got %d)" % summon_progress)
	_check(party_progress == session.heroes.size(), "missions: party size mission reflects party size (got %d)" % party_progress)
	# Этап N2: добираем отряд до 4 призывами (детерминированные seed).
	var summon_attempt := 0
	while session.heroes.size() < 4 and summon_attempt < 12:
		summon_attempt += 1
		var extra: Dictionary = session.summon_heroes("", false, 3000000 + summon_attempt)
		if not bool(extra.get("ok", false)):
			break
	_check(session.heroes.size() == 4, "unlock: party can be filled up to 4 by summons (got %d)" % session.heroes.size())
	_check(session.get_claimable_mission_count() >= 2, "missions: summon and party missions become claimable")
	# Состав отряда: demote/promote работают после разблокировки.
	var last_id := String(session.heroes[3].get("id", ""))
	var demote: Dictionary = session.demote_party_hero(last_id)
	_check(bool(demote.get("ok", false)) and session.reserve.size() == 1 and session.heroes.size() == 3, "unlock: demote works after floor 5")
	var promote: Dictionary = session.promote_reserve_hero(last_id)
	_check(bool(promote.get("ok", false)) and session.heroes.size() == 4 and session.reserve.is_empty(), "unlock: promote works after floor 5")
	var final_missions: Array[Dictionary] = session.get_missions_view()
	var final_party_progress := 0
	for mission in final_missions:
		if String(mission.get("mission_id", "")) == "mission_party_of_three":
			final_party_progress = int(mission.get("progress", 0))
	_check(final_party_progress == 3, "missions: party of three completed after full roster (got %d)" % final_party_progress)
	var claim_after: Dictionary = session.claim_completed_missions()
	_check(bool(claim_after.get("ok", false)) and int(claim_after.get("total_gold", 0)) >= 60 + 80, "missions: later missions claimable after unlock (got %d)" % int(claim_after.get("total_gold", 0)))

# --- 3. Сольные этажи: бой только с одним героем --------------------------

func _test_solo_floors_single_hero_battle() -> void:
	var session = _new_solo_session(START_NEW_GAME_SEED)
	var hero: Dictionary = session.heroes[0]
	for floor_number in range(1, 6):
		var battle = BattleManager.new(1000 + floor_number)
		battle.setup(session.heroes, floor_number, _rules, _catalogs)
		_check(battle.party.size() == 1 and String(battle.party[0].get("id", "")) == String(hero.get("id", "")), "solo floor %d: exactly one hero participates" % floor_number)
		_check(battle.enemies.size() == 1, "solo floor %d: one enemy (got %d)" % [floor_number, battle.enemies.size()])
		if battle.enemies.size() == 1:
			var enemy: Dictionary = battle.enemies[0]
			_check(int(enemy.get("max_hp", 0)) == 48 + 16 * floor_number, "solo floor %d: solo enemy hp formula (%d)" % [floor_number, int(enemy.get("max_hp", 0))])
			_check(int(enemy.get("attack", 0)) == 7 + floor_number, "solo floor %d: solo enemy attack formula" % floor_number)
			_check(int(enemy.get("defense", 0)) == 1 + floor_number, "solo floor %d: solo enemy defense formula" % floor_number)
	# Групповые формулы после рубежа (отряд из 5) и до рубежа (старый сейв с 5 героями).
	var party5 := _legacy_party()
	var group_floor_3 = BattleManager.new(1)
	group_floor_3.setup(party5, 3, _rules, _catalogs)
	_check(group_floor_3.party.size() == 5 and group_floor_3.enemies.size() == 4, "legacy party floor 3: group enemy count 4 (got %d)" % group_floor_3.enemies.size())
	var group_hp_base := int(_rules.get("enemy_hp_base", 55))
	var group_hp_per_floor := int(_rules.get("enemy_hp_per_floor", 11))
	if group_floor_3.enemies.size() == 4:
		_check(int(group_floor_3.enemies[0].get("max_hp", 0)) == group_hp_base + group_hp_per_floor * 3, "legacy party floor 3: group enemy hp formula")
	var group_floor_6 = BattleManager.new(2)
	group_floor_6.setup(party5, 6, _rules, _catalogs)
	_check(group_floor_6.enemies.size() == 5, "party of 5 floor 6: group enemy count 5 (got %d)" % group_floor_6.enemies.size())
	if group_floor_6.enemies.size() == 5:
		_check(int(group_floor_6.enemies[0].get("max_hp", 0)) == group_hp_base + group_hp_per_floor * 6, "party of 5 floor 6: group enemy hp formula (%d)" % int(group_floor_6.enemies[0].get("max_hp", 0)))
		_check(int(group_floor_6.enemies[0].get("attack", 0)) == 8 + 6, "party of 5 floor 6: group enemy attack formula")
	# Этап N2: полный отряд — 4 героя (лимит 5→4); неполный отряд из 3 получает
	# пропорционально меньше врагов: 5 - (4 - 3) = 4.
	var party4: Array[Dictionary] = []
	for index in range(4):
		party4.append(party5[index])
	var full_party := BattleManager.new(3)
	full_party.setup(party4, 6, _rules, _catalogs)
	_check(full_party.party.size() == 4 and full_party.enemies.size() == 5, "party of 4 floor 6: full N2 party keeps group enemy count 5 (got %d)" % full_party.enemies.size())
	var party3: Array[Dictionary] = []
	for index in range(3):
		party3.append(party5[index])
	var small_party := BattleManager.new(3)
	small_party.setup(party3, 6, _rules, _catalogs)
	_check(small_party.enemies.size() == 4, "party of 3 floor 6: scaled enemy count 4 (got %d)" % small_party.enemies.size())

# --- 4. Прохождение сольных этажей 1..5 и рост героя для всех 20 классов ---

func _class_seed(class_id: String, start_seed: int) -> int:
	for seed_value in range(start_seed, start_seed + 5000):
		var generated: Dictionary = _generator.generate(seed_value, _catalogs, _config)
		if not bool(generated.get("ok", false)):
			continue
		var rpg: Dictionary = (generated["hero"] as Dictionary).get("rpg", {})
		if String(rpg.get("class_id", "")) == class_id:
			return seed_value
	return 0

func _test_solo_campaign_growth_per_class() -> void:
	var turn_interval := float(_rules.get("turn_interval", 0.85))
	for class_index in range(CLASS_IDS.size()):
		var class_id := String(CLASS_IDS[class_index])
		var starter_seed := _class_seed(class_id, 1000 + class_index * 100)
		_check(starter_seed > 0, "class %s: starter seed found" % class_id)
		if starter_seed <= 0:
			continue
		var session = _new_solo_session(starter_seed)
		_check(session.heroes.size() == 1, "class %s: new game has one hero" % class_id)
		# Этап H1: новая игра стартует авторским героем, поэтому сольный баланс
		# для всех 20 классов проверяется инъекцией сгенерированного героя
		# (HeroGenerator остаётся инструментом разработчика/тестов/legacy).
		var injected_result: Dictionary = _generator.generate(starter_seed, _catalogs, _config)
		_check(bool(injected_result.get("ok", false)), "class %s: dev generator produced test hero" % class_id)
		var injected_hero: Variant = injected_result.get("hero", {})
		if typeof(injected_hero) == TYPE_DICTIONARY:
			session.heroes.clear()
			session.heroes.append((injected_hero as Dictionary).duplicate(true))
		var starter: Dictionary = session.heroes[0]
		_check(String(starter.get("class", "")) == String(CLASS_NAMES[class_index]), "class %s: starter class matches (%s)" % [class_id, String(starter.get("class", ""))])
		var start_xp := int(starter.get("xp", 0))
		var cleared := 0
		for floor_number in range(1, 6):
			var won := false
			var battle = null
			for seed_offset in range(20):
				var trial = BattleManager.new(700000 + class_index * 100000 + seed_offset * 100 + floor_number)
				var outcome := {"victory": false}
				trial.battle_finished.connect(func(victory: bool) -> void:
					outcome["victory"] = victory
				)
				trial.setup(session.heroes, floor_number, _rules, session.get_rpg_catalogs())
				trial.start()
				var rounds := 0
				while not bool(trial.finished) and rounds < MAX_ROUNDS:
					trial.advance(turn_interval)
					rounds += 1
				if bool(trial.finished) and bool(outcome["victory"]):
					won = true
					battle = trial
					break
			_check(won, "class %s floor %d: solo floor is winnable" % [class_id, floor_number])
			if not won:
				break
			_check(battle != null and battle.party.size() == 1, "class %s floor %d: battle had exactly one hero" % [class_id, floor_number])
			var usage: Dictionary = battle.get_rpg_consumable_usage()
			var result: Dictionary = session.apply_battle_result(true, _rules, usage)
			cleared += 1
			_check(int(result.get("xp_applied", 0)) == 1, "class %s floor %d: xp applied to solo hero" % [class_id, floor_number])
			_check(_all_heroes_full(session.heroes), "class %s floor %d: hero restored after victory" % [class_id, floor_number])
		_check(cleared == 5, "class %s: all five solo floors cleared (got %d)" % [class_id, cleared])
		_check(session.floor_number == 6, "class %s: floor 6 reached" % class_id)
		_check(not session.is_guild_locked(), "class %s: guild unlocked after floor 5" % class_id)
		var hero: Dictionary = session.heroes[0]
		_check(int(hero.get("xp", 0)) > start_xp, "class %s: hero gained xp (%d)" % [class_id, int(hero.get("xp", 0))])
		_check(int(hero.get("xp", 0)) == 165 + 210 + 255 + 300 + 345, "class %s: solo xp total matches rules with bonus (got %d)" % [class_id, int(hero.get("xp", 0))])
		_check(int(hero.get("level", 0)) >= 2, "class %s: hero levelled up (lvl %d)" % [class_id, int(hero.get("level", 0))])
		_check(session.gold >= 100, "class %s: gold at threshold allows first summon (%d)" % [class_id, session.gold])
		_check(session.heroes.size() == 1 and session.reserve.is_empty(), "class %s: still solo party before unlock actions" % class_id)
		# После рубежа: призыв и групповой бой этажа 6 с отрядом.
		var summon: Dictionary = session.summon_heroes("", false, 500000 + class_index)
		_check(bool(summon.get("ok", false)) and session.heroes.size() == 2, "class %s: post-unlock summon works" % class_id)

# --- 4b. Реальный старт H1: Магнус проходит сольные этажи 1..5 --------------

func _test_authored_magnus_solo_campaign() -> void:
	# Этап H1: новая игра начинается авторским Магнусом; проверяем, что он
	# реально проходит сольные этажи 1..5 детерминированными боями, растёт и
	# открывает гильдию (дыма без инъекции генератора).
	var session = _new_solo_session(START_NEW_GAME_SEED)
	_check(session.heroes.size() == 1 and String(session.heroes[0].get("id", "")) == "magnus", "authored solo: new game starts with Magnus")
	if session.heroes.size() != 1:
		return
	var turn_interval := float(_rules.get("turn_interval", 0.85))
	var cleared := 0
	for floor_number in range(1, 6):
		var won := false
		for seed_offset in range(40):
			var trial = BattleManager.new(910000 + floor_number * 1000 + seed_offset)
			var outcome := {"victory": false}
			trial.battle_finished.connect(func(victory: bool) -> void:
				outcome["victory"] = victory
			)
			trial.setup(session.heroes, floor_number, _rules, session.get_rpg_catalogs())
			trial.start()
			var rounds := 0
			while not bool(trial.finished) and rounds < MAX_ROUNDS:
				trial.advance(turn_interval)
				rounds += 1
			if bool(trial.finished) and bool(outcome["victory"]):
				won = true
				var usage: Dictionary = trial.get_rpg_consumable_usage()
				var result: Dictionary = session.apply_battle_result(true, _rules, usage)
				_check(int(result.get("xp_applied", 0)) == 1, "authored solo floor %d: xp applied to Magnus" % floor_number)
				break
		_check(won, "authored solo floor %d: Magnus is winnable" % floor_number)
		if not won:
			break
		cleared += 1
	_check(cleared == 5, "authored solo: all five solo floors cleared by Magnus (got %d)" % cleared)
	_check(session.floor_number == 6 and not session.is_guild_locked(), "authored solo: guild unlocked after floor 5")
	var hero: Dictionary = session.heroes[0]
	_check(int(hero.get("xp", 0)) > 0 and int(hero.get("level", 0)) >= 2, "authored solo: Magnus gained xp and leveled up")
	_check(_all_heroes_full(session.heroes), "authored solo: Magnus restored after victories")

# --- 5. Старые сейвы (5/9 героев) загружаются и работают как раньше --------

func _legacy_party() -> Array[Dictionary]:
	var loader = HeroContentLoader.new()
	return loader.load_starting_party()

func _test_legacy_saves_still_work() -> void:
	_cleanup()
	var party: Array[Dictionary] = _legacy_party()
	_check(party.size() == 5, "legacy: content party loads 5 heroes")
	if party.size() != 5:
		return
	# Старый сейв (schema v2, без solo_start/starter_seed): 5 героев, этаж 3.
	var manager = SaveManagerScript.new(LEGACY_PATH)
	var saved: bool = manager.save_game({
		"heroes": party,
		"reserve": [],
		"floor": 3,
		"gold": 150
	})
	_check(saved, "legacy save: written")
	var session = GameSession.new(LEGACY_PATH)
	session.load_or_create()
	# Этап N2: лимит отряда 4 — старый 5-геройный сейв сохраняет всех (4 + 1 резерв).
	_check(session.heroes.size() == 4 and session.reserve.size() == 1 and String(session.heroes[0].get("id", "")) == "h001", "legacy save: five fixed heroes restored as 4 party + 1 reserve")
	_check(not session.solo_start and session.starter_seed == 0, "legacy save: not a solo-start save")
	var view: Dictionary = session.get_solo_start_view()
	_check(not bool(view.get("solo_phase", true)) and not bool(view.get("guild_locked", true)) and bool(view.get("guild_unlocked", false)), "legacy save: guild never locked")
	_check(session.floor_number == 3 and session.gold == 150, "legacy save: progress restored")
	# Старый сейв не получает сольное масштабирование и гейтинг.
	var battle = BattleManager.new(11)
	battle.setup(session.heroes, session.floor_number, _rules, session.get_rpg_catalogs())
	_check(battle.party.size() == 4 and battle.enemies.size() == 4, "legacy save: floor 3 battle keeps 4 heroes (N2) and group enemies")
	if battle.enemies.size() == 4:
		_check(int(battle.enemies[0].get("max_hp", 0)) == int(_rules.get("enemy_hp_base", 55)) + int(_rules.get("enemy_hp_per_floor", 11)) * 3, "legacy save: group enemy hp formula")
	var hub_view: Dictionary = session.get_hub_view()
	for raw_location in (hub_view.get("locations", []) as Array):
		if typeof(raw_location) == TYPE_DICTIONARY:
			_check(not bool((raw_location as Dictionary).get("locked", true)), "legacy save: hub location available (%s)" % String((raw_location as Dictionary).get("id", "")))
	var summon: Dictionary = session.summon_heroes("", false, 987654)
	_check(bool(summon.get("ok", false)), "legacy save: summon works as before (%s)" % String(summon.get("reason", "")))
	_check(session.heroes.size() == 4 and session.reserve.size() == 2, "legacy save: party of 4 filled, new hero goes to reserve")
	var claim: Dictionary = session.apply_battle_result(true, _rules)
	_check(session.floor_number == 4 and not bool(claim.get("guild_unlocked_now", false)), "legacy save: battle result advances floor as before")
	_check(session.save_progress(), "legacy save: saves again after migration")
	var reloaded = GameSession.new(LEGACY_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 4 and reloaded.reserve.size() == 2 and not reloaded.solo_start, "legacy save: reload keeps legacy party (4+2) and flag")
	# Старый сейв с одиноким героем (без solo_start) тоже не блокируется.
	var lone := [party[0].duplicate(true)]
	var manager_b = SaveManagerScript.new(TEST_PATH_B)
	_check(manager_b.save_game({"heroes": lone, "reserve": [], "floor": 2, "gold": 100}), "legacy lone save: written")
	var lone_session = GameSession.new(TEST_PATH_B)
	lone_session.load_or_create()
	_check(lone_session.heroes.size() == 1 and not lone_session.solo_start and not lone_session.is_guild_locked(), "legacy lone save: not treated as solo start")
	var lone_summon: Dictionary = lone_session.summon_heroes("", false, 13579)
	_check(bool(lone_summon.get("ok", false)) and lone_session.heroes.size() == 2, "legacy lone save: summon works")
	# Старый сейв с 9 героями (5 в отряде + 4 в резерве, как после призывов).
	var reserve_loader = HeroContentLoader.new()
	var all_templates: Array[Dictionary] = reserve_loader.load_hero_templates("res://data/gacha_heroes.json")
	var reserve_heroes: Array[Dictionary] = []
	for template_hero in all_templates:
		if ["g101", "g102", "g103", "g104"].has(String(template_hero.get("id", ""))):
			reserve_heroes.append(template_hero)
	_check(reserve_heroes.size() == 4, "legacy nine-hero save: four gacha templates (g101-g104) for reserve")
	var manager_c = SaveManagerScript.new(TEST_PATH_B)
	_check(manager_c.save_game({"heroes": party, "reserve": reserve_heroes, "floor": 4, "gold": 200}), "legacy nine-hero save: written")
	var nine_session = GameSession.new(TEST_PATH_B)
	nine_session.load_or_create()
	_check(nine_session.heroes.size() == 4 and nine_session.reserve.size() == 5, "legacy nine-hero save: loaded (4 party + 5 reserve with moved h005)")
	_check(not nine_session.is_guild_locked(), "legacy nine-hero save: unlocked")
	_check(bool(nine_session.promote_reserve_hero("h002").get("ok", false)) == false, "legacy nine-hero save: full party promote rejected as before")
	var demote: Dictionary = nine_session.demote_party_hero("h004")
	_check(bool(demote.get("ok", false)) and nine_session.reserve.size() == 6, "legacy nine-hero save: roster operations work")

# --- 5b. Резервный старт без каталогов/конфига и защита от рассинхрона ----

func _test_fallback_start_and_tampered_state() -> void:
	_cleanup()
	# RPG-каталоги недоступны: новая игра всё равно создаёт одного валидного
	# героя (fallback без rpg), сейв принимается SaveManager, гейтинг работает.
	var fallback_session = GameSession.new(TEST_PATH_B)
	fallback_session.new_game_seed = 555
	fallback_session._rpg_loader = FailingCatalogLoader.new()
	fallback_session.load_or_create()
	_check(fallback_session.heroes.size() == 1, "fallback start: one hero created without catalogs")
	if fallback_session.heroes.size() == 1:
		var fallback_hero: Dictionary = fallback_session.heroes[0]
		_check(String(fallback_hero.get("id", "")) == "hero_00000001" and not FIXED_IDS.has(String(fallback_hero.get("id", ""))), "fallback start: minimal stub id not from fixed roster")
		_check(not fallback_hero.has("generation_seed"), "fallback start: minimal stub is not procedurally generated hero")
		_check(not fallback_hero.has("rpg"), "fallback start: hero has no rpg block without catalogs")
		_check(bool(CharacterLifeModel.new().validate(fallback_hero.get("life", null), String(fallback_hero.get("id", ""))).get("ok", false)), "fallback start: life is valid")
		_check(int(fallback_hero.get("level", 0)) == 1 and int(fallback_hero.get("hp", 0)) == int(fallback_hero.get("max_hp", -1)), "fallback start: level 1 full hp")
	_check(fallback_session.solo_start and fallback_session.starter_seed == 555, "fallback start: solo flag and seed stored")
	_check(fallback_session.is_guild_locked(), "fallback start: guild locked during solo floors")
	_check(fallback_session.save_progress(), "fallback start: save without rpg accepted by SaveManager")
	var fallback_reloaded = GameSession.new(TEST_PATH_B)
	fallback_reloaded.load_or_create()
	_check(fallback_reloaded.heroes.size() == 1 and not (fallback_reloaded.heroes[0] as Dictionary).has("rpg"), "fallback start: reload keeps hero without rpg")
	_check(fallback_reloaded.solo_start and fallback_reloaded.starter_seed == 555 and fallback_reloaded.is_guild_locked(), "fallback start: reload keeps solo state")
	_check(fallback_reloaded.summon_heroes("", false, 1).get("reason", "") == "guild_locked", "fallback start: gating still works")
	# Конфигурация HeroGenerator недоступна: новая игра этапа H1 от неё не
	# зависит (авторский герой из стартового пула), поэтому создаётся Магнус
	# с полным rpg-профилем; генератор остаётся для инструментов/legacy.
	_cleanup()
	var config_fail = GameSession.new(TEST_PATH_B)
	config_fail.new_game_seed = 556
	config_fail.hero_generator_config_loader = FailingConfigLoader.new()
	config_fail.load_or_create()
	_check(config_fail.heroes.size() == 1 and String(config_fail.heroes[0].get("id", "")) == "magnus", "new game: generator config failure does not affect authored starter")
	_check((config_fail.heroes[0] as Dictionary).has("rpg") and not (config_fail.heroes[0] as Dictionary).has("generation_seed"), "new game: authored starter has rpg and no generation_seed")
	_check(config_fail.solo_start and config_fail.starter_seed == 556, "new game: generator config failure keeps solo start")
	# Fallback правил боя согласован с данными (сольный режим этапов 1..5).
	var fallback_rules: Dictionary = BattleRulesLoader.fallback_rules()
	_check(int(fallback_rules.get("solo_floor_limit", 0)) == 5 and int(fallback_rules.get("enemy_count_max", 0)) == 5, "fallback rules: solo limit and enemy cap")
	_check(int(fallback_rules.get("enemy_hp_per_floor", 0)) == 13 and int(fallback_rules.get("reward_base_xp", 0)) == 100 and int(fallback_rules.get("reward_xp_per_floor", 0)) == 45, "fallback rules: tuned group/XP values")
	_check(int(fallback_rules.get("solo_reward_gold_bonus", 0)) == 40 and int(fallback_rules.get("solo_reward_xp_bonus", 0)) == 20, "fallback rules: solo bonuses")
	var rules_match := _rules.size() == fallback_rules.size()
	if rules_match:
		for key in fallback_rules.keys():
			if not _rules.has(key) or JSON.stringify(_rules[key]) != JSON.stringify(fallback_rules[key]):
				rules_match = false
				printerr("fallback rules mismatch: %s (%s vs %s)" % [String(key), JSON.stringify(_rules.get(key)), JSON.stringify(fallback_rules[key])])
	_check(rules_match, "fallback rules: match data/battle_rules.json exactly (%d vs %d keys)" % [_rules.size(), fallback_rules.size()])
	# Правила боя недоступны: сессия отдаёт fallback (гейтинг, бой и награды согласованы).
	var rules_fail_session = GameSession.new("", MemorySaveRepository.new())
	rules_fail_session.new_game_seed = 777
	rules_fail_session.battle_rules_loader = FailingRulesLoader.new()
	rules_fail_session.load_or_create()
	var rules_view: Dictionary = rules_fail_session.get_solo_start_view()
	_check(int(rules_view.get("solo_floor_limit", 0)) == 5 and bool(rules_view.get("guild_locked", false)), "fallback rules: session gating uses solo limit 5")
	var rules_result: Dictionary = rules_fail_session.apply_battle_result(true, rules_fail_session.get_battle_rules())
	_check(int(rules_result.get("gold_reward", 0)) == 75 and int(rules_result.get("xp_reward", 0)) == 165, "fallback rules: solo reward bonus applies on floor 1")
	var rules_battle = BattleManager.new(1)
	rules_battle.setup(rules_fail_session.heroes, 1, rules_fail_session.get_battle_rules(), {})
	_check(rules_battle.enemies.size() == 1, "fallback rules: solo battle has one enemy")
	# Рассинхрон сейва: solo_start=true, но отряд > 1 на этаже <= рубежа —
	# состояние трактуется как обычная групповая игра (без гейтинга и solo-UI).
	_cleanup()
	var tampered = _new_solo_session(START_NEW_GAME_SEED)
	var second_hero: Dictionary = _legacy_party()[1].duplicate(true)
	tampered.heroes.append(second_hero)
	tampered.floor_number = 2
	_check(tampered.solo_start and tampered.heroes.size() == 2, "tampered: solo flag with two heroes at floor 2")
	_check(not tampered.is_solo_phase() and not tampered.is_guild_locked(), "tampered: two-hero party is not treated as solo phase")
	var tampered_view: Dictionary = tampered.get_solo_start_view()
	_check(not bool(tampered_view.get("solo_phase", true)) and not bool(tampered_view.get("guild_locked", true)) and bool(tampered_view.get("guild_unlocked", false)), "tampered: view reports guild unlocked")
	var tampered_battle = BattleManager.new(2)
	tampered_battle.setup(tampered.heroes, 2, _rules, _catalogs)
	_check(tampered_battle.enemies.size() == 3, "tampered: group enemy count applies for two heroes (got %d)" % tampered_battle.enemies.size())
	if tampered_battle.enemies.size() == 3:
		_check(int(tampered_battle.enemies[0].get("max_hp", 0)) == int(_rules.get("enemy_hp_base", 55)) + int(_rules.get("enemy_hp_per_floor", 13)) * 2, "tampered: group enemy hp formula applies")
	var tampered_summon: Dictionary = tampered.summon_heroes("", false, 4242)
	_check(bool(tampered_summon.get("ok", false)), "tampered: summon allowed when guild not locked (%s)" % String(tampered_summon.get("reason", "")))
	# Непустой резерв при одном герое также снимает одиночную фазу.
	var reserve_state = _new_solo_session(START_NEW_GAME_SEED)
	reserve_state.reserve.append(_legacy_party()[2].duplicate(true))
	_check(not reserve_state.is_solo_phase() and not reserve_state.is_guild_locked(), "tampered: non-empty reserve is not solo phase")
	# Пользовательские правила без сольного лимита: подсказка пустая, гейтинг не активен.
	var zero_limit = _new_solo_session(START_NEW_GAME_SEED)
	zero_limit.battle_rules_loader = ZeroLimitRulesLoader.new()
	zero_limit._battle_rules = {}
	zero_limit._battle_rules_attempted = false
	_check(not zero_limit.is_solo_phase() and zero_limit.guild_lock_hint() == "", "zero solo limit: no solo phase and empty hint")

# --- 6. UI: подсказки, disabled-состояния, уведомление об открытии --------

func _new_game_scene(save_path: String, seed_value: int, viewport: SubViewport = null):
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = seed_value
	if viewport != null:
		viewport.add_child(game)
	else:
		root.add_child(game)
	return game

func _test_ui_gating_and_hints() -> void:
	_cleanup()
	var game = _new_game_scene(UI_SAVE_PATH, START_NEW_GAME_SEED)
	await process_frame
	await process_frame
	_check(game.session.heroes.size() == 1, "ui: new game has one hero")
	var hero: Dictionary = game.session.heroes[0]
	var hero_name := String(hero.get("name", ""))
	_check(game.hero_container.get_child_count() == 1, "ui: one hero card rendered (got %d)" % game.hero_container.get_child_count())
	if game.hero_container.get_child_count() >= 1:
		var first_card = game.hero_container.get_child(0)
		_check(first_card is Button and first_card.text.contains(hero_name), "ui: hero card shows generated hero name")
		_check(first_card.text.contains(String(hero.get("class", ""))) and first_card.text.contains("· %s" % String(hero.get("rarity", ""))), "ui: hero card shows class and rarity (%s)" % first_card.text)
	_check(game.status_label.text.contains("Сольный этаж 1/5"), "ui: status shows solo floor hint (%s)" % game.status_label.text)
	_check(game.status_label.text.contains("Гильдия: день 0"), "ui: status keeps guild day")
	_check(game.selected_hero_id == String(hero.get("id", "")), "ui: starter selected")
	_check(game.hero_detail_label.text.contains(hero_name), "ui: hero panel shows generated hero name")
	_check(game.hero_detail_label.text.contains(String(hero.get("class", ""))), "ui: hero panel shows generated hero class")
	_check(game.collection_container.get_child_count() == 1, "ui: collection shows single hero")
	_check(game.collection_summary_label.text.contains("В отряде: 1 / 4"), "ui: collection summary shows 1 of 4 (party limit 4)")
	_check(game.summon_button.disabled, "ui: summon button disabled during solo floors")
	_check(game.summon_button.text.contains("после этажа 5"), "ui: summon caption explains lock (%s)" % game.summon_button.text)
	_check(game.summon_button.tooltip_text == "Откроется после этажа 5", "ui: summon tooltip lock hint")
	_check(game.summon_multi_button.disabled and game.summon_multi_button.text.contains("после этажа 5"), "ui: multi summon disabled with lock caption")
	_check(game.claim_missions_button.disabled and game.claim_missions_button.text.contains("после этажа 5"), "ui: mission rewards disabled with lock caption")
	_check(game.promote_button.disabled and game.promote_button.text.contains("после этажа 5"), "ui: promote disabled with lock caption")
	_check(game.demote_button.disabled and game.demote_button.text.contains("после этажа 5"), "ui: demote disabled with lock caption")
	_check(not game.start_button.disabled, "ui: tower gate battle available")
	_check(not game.guild_day_button.disabled, "ui: tavern guild day available")
	_check(not game.buy_button.disabled and not game.sell_button.disabled, "ui: merchant actions available")
	_check(game.transfer_button.disabled, "ui: transfer disabled with one hero")
	# Хаб: закрытые точки с подписью, таверна доступна.
	game._open_hub()
	await process_frame
	_check(game.view.is_hub_visible(), "ui: hub opened")
	_check(game.hub_selected_location == "hub_tavern", "ui hub: default selection is available tavern (%s)" % game.hub_selected_location)
	_check(game.session.hub_state["visited"].has("hub_tavern"), "ui hub: available tavern visited on open")
	_check(not game.session.hub_state["visited"].has("hub_summon_circle"), "ui hub: locked location not marked visited by default")
	var lobby_locations: Array[Dictionary] = game.hub_lobby.locations()
	var lobby_by_id := {}
	for location in lobby_locations:
		lobby_by_id[String(location.get("id", ""))] = location
	_check(lobby_by_id.has("hub_summon_circle") and bool(lobby_by_id["hub_summon_circle"].get("locked", false)), "ui hub: summon circle locked")
	_check(lobby_by_id.has("hub_tavern") and not bool(lobby_by_id["hub_tavern"].get("locked", true)), "ui hub: tavern available")
	_check((lobby_by_id["hub_tavern"].get("residents", []) as Array).size() == 1, "ui hub: one resident in tavern")
	game._select_hub_location("hub_summon_circle", false)
	await process_frame
	_check(game.hub_actions_row.get_child_count() == 1, "ui hub: locked location shows one hint button")
	if game.hub_actions_row.get_child_count() >= 1:
		var hint_button = game.hub_actions_row.get_child(0)
		_check(hint_button is Button and hint_button.disabled, "ui hub: hint button disabled")
		_check(hint_button.text == "Откроется после этажа 5", "ui hub: hint caption text (%s)" % hint_button.text)
	_check(game.view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "ui hub: locked location description hint")
	_check(not game.session.hub_state["visited"].has("hub_summon_circle"), "ui hub: selecting locked location does not mark it visited")
	_check(not game.session.hub_state["last_location"] == "hub_summon_circle", "ui hub: locked location not stored as last_location")
	game._select_hub_location("hub_tavern", false)
	await process_frame
	_check(game.hub_actions_row.get_child_count() == 2, "ui hub: tavern has two actions")
	if game.hub_actions_row.get_child_count() >= 1:
		_check(not game.hub_actions_row.get_child(0).disabled, "ui hub: tavern guild day enabled")
	_check(game.view.hub_residents_label.text.contains(hero_name), "ui hub: tavern residents show starter")
	game._select_hub_location("hub_mission_board", false)
	await process_frame
	_check(game.hub_actions_row.get_child_count() == 1 and game.hub_actions_row.get_child(0).disabled, "ui hub: mission board locked")
	game._close_hub()
	await process_frame
	# Проходим 4 этажа: подсказка сольного этажа обновляется.
	for _i in range(4):
		game.session.apply_battle_result(true, game.battle_rules)
	game._refresh_ui()
	_check(game.status_label.text.contains("Сольный этаж 5/5"), "ui: status shows solo floor 5/5 (%s)" % game.status_label.text)
	_check(game.summon_button.disabled, "ui: summon still disabled on floor 5")
	# Победа на этаже 5 через обработчик завершения боя: уведомление и разблокировка.
	var log_before: String = game.log_box.get_parsed_text()
	game._on_battle_finished(true)
	await process_frame
	await process_frame
	var log_after: String = game.log_box.get_parsed_text()
	_check(log_after != log_before and log_after.length() > log_before.length(), "ui: battle finish appends log")
	_check(log_after.contains("Гильдия открыта!"), "ui: unlock notification shown after floor 5")
	_check(not game.status_label.text.contains("Сольный этаж"), "ui: solo hint removed after unlock (%s)" % game.status_label.text)
	_check(not game.summon_button.disabled, "ui: summon enabled after unlock")
	_check(game.summon_button.text == "Призвать героя (100)", "ui: summon caption restored after unlock (%s)" % game.summon_button.text)
	_check(game.summon_button.tooltip_text.is_empty(), "ui: summon tooltip cleared after unlock")
	_check(game.session.is_guild_locked() == false and game.session.floor_number == 6, "ui: session unlocked at floor 6")
	_check(game.session.get_claimable_mission_count() > 0, "ui: claimed missions ready after unlock")
	_check(not game.claim_missions_button.disabled, "ui: mission rewards enabled after unlock")
	_check(game.claim_missions_button.text.begins_with("Забрать награды ("), "ui: mission caption restored after unlock (%s)" % game.claim_missions_button.text)
	# Забираем награды первых шагов и призываем героя: журнал показывает события заданий.
	game.claim_missions_button.pressed.emit()
	await process_frame
	_check(game.session.gold >= 800, "ui: first-step mission rewards claimed (%d)" % game.session.gold)
	game.log_box.clear()
	game._on_summon(false)
	await process_frame
	var summon_log: String = game.log_box.get_parsed_text()
	_check(game.session.heroes.size() == 2, "ui: summon after unlock adds a hero to party (%d)" % game.session.heroes.size())
	_check(summon_log.contains("Задание выполнено: «Зов Башни»"), "ui: summon logs completed summon mission")
	_check(summon_log.contains("Задание «Собранный отряд»: 2/3"), "ui: summon logs party size mission progress")
	# Хаб после открытия: точка призыва разблокирована и показывает действия.
	game._open_hub()
	await process_frame
	game._select_hub_location("hub_summon_circle", false)
	await process_frame
	_check(game.hub_actions_row.get_child_count() == 2, "ui hub: summon circle actions available after unlock")
	if game.hub_actions_row.get_child_count() >= 1:
		_check(not game.hub_actions_row.get_child(0).disabled, "ui hub: summon action enabled after unlock")
	game._close_hub()
	await process_frame
	game.queue_free()
	await process_frame

func _test_ui_compact_and_hub() -> void:
	_cleanup()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 450)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var game = _new_game_scene(UI_COMPACT_PATH, START_NEW_GAME_SEED, viewport)
	await process_frame
	await process_frame
	_check(game.layout_mode() == "compact", "compact 800x450: layout mode is compact (%s)" % game.layout_mode())
	_check(game.hero_container.get_child_count() == 1, "compact: one hero card rendered")
	_check(game.status_label.text.contains("Сольный этаж 1/5"), "compact: solo floor hint visible")
	_check(game.summon_button.disabled and game.summon_button.text.contains("после этажа 5"), "compact: summon disabled with lock caption")
	game._open_hub()
	await process_frame
	_check(game.view.is_hub_visible(), "compact: hub opens")
	var lobby_locations: Array[Dictionary] = game.hub_lobby.locations()
	_check(lobby_locations.size() == 10, "compact: hub has ten locations")
	var resident_total := 0
	var locked_count := 0
	for location in lobby_locations:
		resident_total += (location.get("residents", []) as Array).size()
		if bool(location.get("locked", false)):
			locked_count += 1
	_check(resident_total == 1, "compact hub: one resident at start")
	_check(locked_count == 7, "compact hub: seven locked locations at start (3 base + 4 craft)")
	game._select_hub_location("hub_barracks", false)
	await process_frame
	_check(game.hub_actions_row.get_child_count() == 1 and game.hub_actions_row.get_child(0).disabled, "compact hub: barracks locked hint")
	if game.hub_actions_row.get_child_count() >= 1:
		_check(game.hub_actions_row.get_child(0).text == "Откроется после этажа 5", "compact hub: lock caption")
	# Маркеры хаба не выходят за границы и содержат все точки.
	var rect := Rect2(Vector2.ZERO, Vector2(800, 300))
	var markers: Dictionary = game.hub_lobby.layout_markers(rect, game.hub_lobby.locations())
	_check(markers.size() == 10, "compact hub: all markers laid out")
	game.queue_free()
	viewport.queue_free()
	await process_frame
