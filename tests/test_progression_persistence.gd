extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

const TEST_DIR := "user://progression_tests"
const TEST_PATH := "user://progression_tests/session_progression.json"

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
	print("\nProgressionPersistence tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_victory_xp_and_level_up_persist()
	_test_custom_rules_multi_level_jump_and_max()
	_test_broken_catalogs_skips_progression()
	_test_broken_catalogs_both_loaders()
	_test_legacy_hero_without_rpg_levels()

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
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_failed += 1
		printerr("FAIL: unable to parse %s" % path)
		return {}
	return parsed

func _find_hero(session, hero_id: String) -> Dictionary:
	for hero in session.heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero
	return {}

func _abilities(hero: Dictionary) -> Array:
	var rpg: Variant = hero.get("rpg", null)
	if typeof(rpg) != TYPE_DICTIONARY:
		return []
	return (rpg as Dictionary).get("abilities", [])

func _event_for(result: Dictionary, hero_id: String) -> Dictionary:
	for event in (result.get("xp_events", []) as Array):
		if typeof(event) == TYPE_DICTIONARY and String(event.get("hero_id", "")) == hero_id:
			return event
	return {}

func _legacy_party() -> Array[Dictionary]:
	return HeroContentLoader.new().load_starting_party()

# Legacy (pre solo-start) state: 5 fixed content heroes and unlocked guild.
func _legacy_session():
	return _legacy_session_with([0, 1, 2, 3])

# Этап N2: активный отряд — 4 героя (лимит 5→4); helper позволяет выбрать
# четырёх из пяти легаси-героев (например, [0,1,2,4] с h005-паладином).
func _legacy_session_with(indices: Array):
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.heroes.clear()
	var legacy_entries: Array[Dictionary] = _legacy_party()
	for legacy_index in indices:
		if int(legacy_index) < legacy_entries.size():
			session.heroes.append(legacy_entries[int(legacy_index)].duplicate(true))
	session.solo_start = false
	session.starter_seed = 0
	return session

func _test_victory_xp_and_level_up_persist() -> void:
	_cleanup()
	var session = _legacy_session()
	_check(session.heroes.size() == 4, "xp: new session has four heroes (limit 4)")
	_check(session.floor_number == 1 and session.gold == 100, "xp: initial floor and gold")

	var first: Dictionary = session.apply_battle_result(true)
	_check(int(first.get("xp_reward", 0)) == 110, "xp: floor 1 victory grants 110 xp")
	_check(int(first.get("xp_applied", 0)) == 4, "xp: all four heroes processed")
	_check(int(first.get("level_ups", -1)) == 0, "xp: no level up after first victory")
	_check((first.get("xp_events", []) as Array).size() == 4, "xp: four xp events reported")
	var first_event := _event_for(first, "h001")
	_check(bool(first_event.get("ok", false)) and int(first_event.get("xp_gained", 0)) == 110, "xp: h001 event grants 110")
	_check(int(first_event.get("xp_after", 0)) == 110 and int(first_event.get("level_after", 0)) == 1, "xp: h001 event state")
	for hero in session.heroes:
		_check(int(hero.get("xp", -1)) == 110 and int(hero.get("level", 0)) == 1, "xp: %s level 1 xp 110" % String(hero.get("id", "")))
	_check(session.floor_number == 2 and session.gold == 135, "xp: floor and gold still advance")
	_check(_abilities(_find_hero(session, "h001")) == ["ability_second_wind"], "xp: no unlock at level 1")
	_check(session.save_progress(), "xp: save after first victory succeeds")
	var raw_after_first := _read_json(TEST_PATH)
	_check(int(raw_after_first.get("schema_version", 0)) == 3, "xp: save schema 3")
	var raw_heroes: Array = raw_after_first.get("heroes", [])
	_check(raw_heroes.size() == 4 and int((raw_heroes[0] as Dictionary).get("xp", -1)) == 110, "xp: xp persisted in file")

	var second: Dictionary = session.apply_battle_result(true)
	_check(int(second.get("xp_reward", 0)) == 140, "xp: floor 2 victory grants 140 xp")
	_check(int(_find_hero(session, "h001").get("xp", 0)) == 250, "xp: h001 total 250 after second victory")
	_check(int(second.get("level_ups", -1)) == 0 and int(_find_hero(session, "h001").get("level", 0)) == 1, "xp: still level 1 at 250 xp")
	var third: Dictionary = session.apply_battle_result(true)
	_check(int(third.get("xp_reward", 0)) == 170, "xp: floor 3 victory grants 170 xp")
	_check(int(third.get("xp_applied", 0)) == 4, "xp: all heroes applied on level up")
	_check(int(third.get("level_ups", 0)) == 4, "xp: four level ups reported")
	for hero in session.heroes:
		_check(int(hero.get("level", 0)) == 2 and int(hero.get("xp", 0)) == 420, "xp: %s reaches level 2 xp 420" % String(hero.get("id", "")))
	var h001_event := _event_for(third, "h001")
	_check(int(h001_event.get("level_before", 0)) == 1 and int(h001_event.get("level_after", 0)) == 2, "xp: h001 level 1 -> 2")
	_check(int(h001_event.get("levels_gained", 0)) == 1, "xp: h001 gained one level")
	_check((h001_event.get("unlocked_ability_ids", []) as Array) == ["ability_action_surge"], "xp: h001 unlocks action surge")
	_check(int(h001_event.get("next_level_xp", 0)) == 480, "xp: h001 next level xp 480")
	_check(_abilities(_find_hero(session, "h001")) == ["ability_second_wind", "ability_action_surge"], "xp: h001 abilities persisted in memory")
	var h002_event := _event_for(third, "h002")
	_check((h002_event.get("unlocked_ability_ids", []) as Array).is_empty(), "xp: h002 unlocks nothing at level 2")
	_check(_abilities(_find_hero(session, "h002")) == ["ability_favored_enemy"], "xp: h002 abilities unchanged")
	_check(_abilities(_find_hero(session, "h004")) == ["ability_mending_prayer"], "xp: h004 abilities unchanged")

	_check(session.save_progress(), "xp: save after level up succeeds")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 4, "xp reload: four heroes")
	for hero in reloaded.heroes:
		_check(int(hero.get("level", 0)) == 2 and int(hero.get("xp", 0)) == 420, "xp reload: %s level 2 xp 420 persisted" % String(hero.get("id", "")))
	_check(_abilities(_find_hero(reloaded, "h001")) == ["ability_second_wind", "ability_action_surge"], "xp reload: h001 unlocked ability persisted")
	var summary: Dictionary = reloaded.get_progression_summary("h001")
	_check(bool(summary.get("ok", false)) and int(summary.get("level", 0)) == 2 and int(summary.get("next_level_xp", 0)) == 480, "xp reload: summary level 2 next 480")
	_check(int(summary.get("proficiency_bonus", 0)) == 2, "xp reload: summary PB 2")
	var mage_summary: Dictionary = reloaded.get_progression_summary("h003")
	_check((mage_summary.get("spell_slots", {}) as Dictionary) == {"1": 3}, "xp reload: mage level 2 slots 1:3")
	var missing_summary: Dictionary = reloaded.get_progression_summary("h999")
	_check(not bool(missing_summary.get("ok", true)) and String(missing_summary.get("reason", "")) == "hero_not_found", "xp reload: summary missing hero")

	var defeat: Dictionary = reloaded.apply_battle_result(false)
	_check(int(defeat.get("xp_reward", -1)) == 0, "xp defeat: no xp reward")
	_check(int(defeat.get("xp_applied", -1)) == 0, "xp defeat: no heroes applied")
	_check((defeat.get("xp_events", [1]) as Array).is_empty(), "xp defeat: no xp events")
	_check(int(_find_hero(reloaded, "h001").get("xp", 0)) == 420 and int(_find_hero(reloaded, "h001").get("level", 0)) == 2, "xp defeat: hero progression unchanged")
	var fourth: Dictionary = reloaded.apply_battle_result(true)
	_check(int(fourth.get("xp_reward", 0)) == 200, "xp: floor 4 victory grants 200 xp")
	_check(int(fourth.get("level_ups", -1)) == 0, "xp: no level up at 620 xp")
	for hero in reloaded.heroes:
		_check(int(hero.get("level", 0)) == 2 and int(hero.get("xp", 0)) == 620, "xp: %s stays level 2 xp 620" % String(hero.get("id", "")))
	_cleanup()

func _test_custom_rules_multi_level_jump_and_max() -> void:
	_cleanup()
	var session = _legacy_session()
	var rules := {
		"reward_base_gold": 10,
		"reward_gold_per_floor": 0,
		"reward_base_xp": 6500,
		"reward_xp_per_floor": 0
	}
	var jump: Dictionary = session.apply_battle_result(true, rules)
	_check(int(jump.get("xp_reward", 0)) == 6500, "jump: custom xp reward 6500")
	_check(int(jump.get("xp_applied", 0)) == 4, "jump: all heroes applied")
	_check(int(jump.get("level_ups", 0)) == 16, "jump: 4 heroes x 4 levels = 16 level ups")
	for hero in session.heroes:
		_check(int(hero.get("level", 0)) == 5 and int(hero.get("xp", 0)) == 6500, "jump: %s reaches level 5 xp 6500" % String(hero.get("id", "")))
	_check(_abilities(_find_hero(session, "h001")) == ["ability_second_wind", "ability_action_surge", "ability_improved_critical"], "jump: h001 abilities at level 5")
	_check(_abilities(_find_hero(session, "h002")) == ["ability_favored_enemy", "ability_colossus_slayer", "ability_extra_attack"], "jump: h002 abilities at level 5")
	_check(_abilities(_find_hero(session, "h003")) == ["ability_arcane_recovery"], "jump: h003 abilities at level 5")
	_check(_abilities(_find_hero(session, "h004")) == ["ability_mending_prayer", "ability_hearth_ward"], "jump: h004 abilities at level 5")
	var h001_event := _event_for(jump, "h001")
	_check((h001_event.get("asi_levels", []) as Array) == [4], "jump: h001 ASI level 4 reported")
	var h001_improvements: Array = h001_event.get("ability_score_improvements", [])
	_check(h001_improvements.size() == 1 and int((h001_improvements[0] as Dictionary).get("level", 0)) == 4 and String((h001_improvements[0] as Dictionary).get("ability_id", "")) == "STR" and int((h001_improvements[0] as Dictionary).get("score_after", 0)) == 17, "jump: h001 ASI applied STR 15 -> 17")
	_check(int(((_find_hero(session, "h001")["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 17, "jump: h001 STR persisted in memory")
	_check(int(((_find_hero(session, "h002")["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("DEX", 0)) == 17, "jump: h002 ASI applied to DEX")
	_check(int(((_find_hero(session, "h003")["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("INT", 0)) == 17, "jump: h003 ASI applied to INT (spellcasting)")
	_check(int(((_find_hero(session, "h004")["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("WIS", 0)) == 17, "jump: h004 ASI applied to WIS (spellcasting)")
	_check(int(h001_event.get("next_level_xp", -1)) == 7500 and not bool(h001_event.get("at_max_level", true)), "jump: h001 level 5 not max, next remaining 7500")
	_check(session.save_progress(), "jump: save at max level succeeds")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	# h005 (паладин) не входит в отряд из 4: его прогрессия проверяется отдельной сессией ниже.
	_check(reloaded.heroes.size() == 4 and int(reloaded.heroes[0].get("level", 0)) == 5, "jump reload: level 5 persisted")
	_check(int((((reloaded.heroes[0]["rpg"] as Dictionary)["ability_scores"]) as Dictionary).get("STR", 0)) == 17, "jump reload: h001 STR 17 persisted")
	_check(_abilities(_find_hero(reloaded, "h001")) == ["ability_second_wind", "ability_action_surge", "ability_improved_critical"], "jump reload: abilities persisted")
	var mage_summary: Dictionary = reloaded.get_progression_summary("h003")
	_check((mage_summary.get("spell_slots", {}) as Dictionary) == {"1": 4, "2": 3, "3": 2}, "jump reload: mage level 5 slots")
	_check(int(mage_summary.get("proficiency_bonus", 0)) == 3 and not bool(mage_summary.get("at_max_level", true)) and int(mage_summary.get("next_level_xp", -1)) == 7500, "jump reload: mage PB 3, level 5 not max, next 7500")
	var beyond_rules := {"reward_base_gold": 0, "reward_gold_per_floor": 0, "reward_base_xp": 500, "reward_xp_per_floor": 0}
	var beyond: Dictionary = reloaded.apply_battle_result(true, beyond_rules)
	_check(int(beyond.get("xp_reward", 0)) == 500 and int(beyond.get("level_ups", -1)) == 0, "level 5: 500 xp below level 6 threshold does not level up")
	for hero in reloaded.heroes:
		_check(int(hero.get("level", 0)) == 5 and int(hero.get("xp", 0)) == 7000, "below threshold: %s stays level 5 xp 7000" % String(hero.get("id", "")))
	_check(reloaded.save_progress(), "below threshold: save with xp 7000 succeeds")
	var reloaded_mid = GameSession.new(TEST_PATH)
	reloaded_mid.load_or_create()
	_check(int(reloaded_mid.heroes[0].get("xp", 0)) == 7000 and int(reloaded_mid.heroes[0].get("level", 0)) == 5, "below threshold reload: xp 7000 persisted")
	# Потолок 20: огромная награда доводит всех до уровня 20, сейв/загрузка сохраняют уровень и ASI.
	var cap_rules := {"reward_base_gold": 0, "reward_gold_per_floor": 0, "reward_base_xp": 355000, "reward_xp_per_floor": 0}
	var capped: Dictionary = reloaded_mid.apply_battle_result(true, cap_rules)
	_check(int(capped.get("xp_reward", 0)) == 355000 and int(capped.get("level_ups", -1)) == 4 * 15, "cap: 355000 xp levels all four heroes to 20 (15 levels each)")
	for hero in reloaded_mid.heroes:
		_check(int(hero.get("level", 0)) == 20 and int(hero.get("xp", 0)) == 362000, "cap: %s reaches level 20 xp 362000" % String(hero.get("id", "")))
	var h003_cap: Dictionary = _event_for(capped, "h003")
	_check((h003_cap.get("asi_levels", []) as Array) == [8, 12, 16, 19], "cap: h003 gained ASI levels 8/12/16/19")
	_check((h003_cap.get("ability_score_improvements", []) as Array).size() == 4 and int(h003_cap.get("next_level_xp", -1)) == 0 and bool(h003_cap.get("at_max_level", false)), "cap: four new ASIs applied, at max level 20")
	_check(reloaded_mid.save_progress(), "cap: save at level 20 succeeds")
	var reloaded_cap = GameSession.new(TEST_PATH)
	reloaded_cap.load_or_create()
	_check(int(reloaded_cap.heroes[0].get("level", 0)) == 20 and int(reloaded_cap.heroes[0].get("xp", 0)) == 362000, "cap reload: level 20 and xp persisted")
	var cap_mage_summary: Dictionary = reloaded_cap.get_progression_summary("h003")
	_check(int(cap_mage_summary.get("max_level", 0)) == 20 and bool(cap_mage_summary.get("at_max_level", false)) and int(cap_mage_summary.get("proficiency_bonus", 0)) == 6, "cap reload: mage summary max 20, PB 6")
	_check(int((cap_mage_summary.get("spell_slots", {}) as Dictionary).get("9", 0)) == 1 and int((cap_mage_summary.get("spell_slots", {}) as Dictionary).get("1", 0)) == 4, "cap reload: mage level 20 spell slots")
	# Этап N2: отряд из 4 — прогрессия h005 (паладин) отдельной сессией [h001,h002,h003,h005].
	_cleanup()
	var paladin_session = _legacy_session_with([0, 1, 2, 4])
	var paladin_jump: Dictionary = paladin_session.apply_battle_result(true, rules)
	_check(int(paladin_jump.get("xp_applied", 0)) == 4 and int(paladin_jump.get("level_ups", 0)) == 16, "paladin jump: 4 heroes applied, 16 level ups")
	_check(_abilities(_find_hero(paladin_session, "h005")) == ["ability_lay_on_hands", "ability_extra_attack"], "paladin jump: h005 abilities at level 5")
	_check(int(((_find_hero(paladin_session, "h005")["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 17, "paladin jump: h005 ASI applied to STR")
	_cleanup()

func _test_broken_catalogs_skips_progression() -> void:
	_cleanup()
	var session = _legacy_session()
	session._rpg_loader = BrokenRpgLoader.new()
	session._rpg_catalogs = {}
	var result: Dictionary = session.apply_battle_result(true)
	_check(int(result.get("gold_reward", 0)) == 35, "broken catalogs: battle gold still awarded")
	_check(bool(result.get("xp_skipped", false)), "broken catalogs: progression marked skipped")
	_check(int(result.get("xp_applied", -1)) == 0, "broken catalogs: no heroes applied")
	_check((result.get("xp_events", [1]) as Array).is_empty(), "broken catalogs: no xp events")
	for hero in session.heroes:
		_check(int(hero.get("xp", -1)) == 0 and int(hero.get("level", 0)) == 1, "broken catalogs: %s progression unchanged" % String(hero.get("id", "")))
	var summary: Dictionary = session.get_progression_summary("h001")
	_check(not bool(summary.get("ok", true)) and String(summary.get("reason", "")) == "catalogs_unavailable", "broken catalogs: summary unavailable")
	_check(session.save_progress(), "broken catalogs: session still saves when SaveManager has catalogs")
	_cleanup()

func _test_broken_catalogs_both_loaders() -> void:
	_cleanup()
	var session = _legacy_session()
	_check(session.heroes.size() == 4, "both broken: new session loaded")
	session._rpg_loader = BrokenRpgLoader.new()
	session._rpg_catalogs = {}
	session.save_manager._rpg_loader = BrokenRpgLoader.new()
	var result: Dictionary = session.apply_battle_result(true)
	_check(int(result.get("gold_reward", 0)) == 35, "both broken: gold still awarded in memory")
	_check(session.floor_number == 2 and session.gold == 135, "both broken: floor and gold advanced in memory")
	_check(bool(result.get("xp_skipped", false)) and int(result.get("xp_applied", -1)) == 0, "both broken: progression skipped")
	for hero in session.heroes:
		_check(int(hero.get("xp", -1)) == 0 and int(hero.get("level", 0)) == 1, "both broken: %s progression unchanged" % String(hero.get("id", "")))
	_check(not session.save_progress(), "both broken: saving heroes with rpg requires catalogs")
	_check(session.save_manager.last_save_error.contains("RPG-каталоги"), "both broken: save error mentions RPG catalogs")
	_check(not FileAccess.file_exists(TEST_PATH), "both broken: no save file written")
	# Legacy hero without rpg can still be saved when catalogs are unavailable.
	_cleanup()
	var legacy_hero := {
		"id": "h999",
		"name": "Легаси",
		"class": "Воин",
		"level": 1,
		"hp": 100,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": true,
		"xp": 0
	}
	if not _write_raw(TEST_PATH, JSON.stringify({"version": 1, "schema_version": 1, "heroes": [legacy_hero], "floor": 1, "gold": 100})):
		return
	var legacy_session = GameSession.new(TEST_PATH)
	legacy_session._rpg_loader = BrokenRpgLoader.new()
	legacy_session.save_manager._rpg_loader = BrokenRpgLoader.new()
	legacy_session.load_or_create()
	_check(legacy_session.heroes.size() == 1 and not legacy_session.heroes[0].has("rpg"), "both broken legacy: hero loads without rpg")
	var legacy_result: Dictionary = legacy_session.apply_battle_result(true, {"reward_base_xp": 300, "reward_xp_per_floor": 0, "reward_base_gold": 0, "reward_gold_per_floor": 0})
	_check(bool(legacy_result.get("xp_skipped", false)), "both broken legacy: progression skipped")
	_check(int(legacy_session.heroes[0].get("xp", -1)) == 0 and int(legacy_session.heroes[0].get("level", 0)) == 1, "both broken legacy: xp/level unchanged")
	_check(legacy_session.save_progress(), "both broken legacy: hero without rpg saves")
	var reloaded_legacy = GameSession.new(TEST_PATH)
	reloaded_legacy.load_or_create()
	_check(reloaded_legacy.heroes.size() == 1 and int(reloaded_legacy.heroes[0].get("level", 0)) == 1, "both broken legacy: save reloads")
	_cleanup()

func _test_legacy_hero_without_rpg_levels() -> void:
	_cleanup()
	var legacy_hero := {
		"id": "h999",
		"name": "Легаси",
		"class": "Воин",
		"level": 1,
		"hp": 100,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": true,
		"xp": 0
	}
	var legacy := {
		"version": 1,
		"schema_version": 1,
		"heroes": [legacy_hero],
		"floor": 1,
		"gold": 100
	}
	if not _write_raw(TEST_PATH, JSON.stringify(legacy)):
		return
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	_check(session.heroes.size() == 1, "legacy no rpg: one hero loaded")
	if session.heroes.size() != 1:
		return
	var result: Dictionary = session.apply_battle_result(true, {"reward_base_xp": 300, "reward_xp_per_floor": 0, "reward_base_gold": 0, "reward_gold_per_floor": 0})
	_check(int(result.get("xp_applied", 0)) == 1 and int(result.get("level_ups", 0)) == 1, "legacy no rpg: level up applied")
	var hero: Dictionary = session.heroes[0]
	_check(int(hero.get("level", 0)) == 2 and int(hero.get("xp", 0)) == 300, "legacy no rpg: level 2 xp 300")
	_check(not hero.has("rpg"), "legacy no rpg: no rpg invented")
	_check(_abilities(hero).is_empty(), "legacy no rpg: no abilities unlocked")
	_check(session.save_progress(), "legacy no rpg: save after level up succeeds")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 1 and int(reloaded.heroes[0].get("level", 0)) == 2 and int(reloaded.heroes[0].get("xp", 0)) == 300, "legacy no rpg: level persisted")
	_cleanup()
