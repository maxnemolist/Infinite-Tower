extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

var _passed := 0
var _failed := 0
var _service = RpgProgressionService.new()
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []

func _init() -> void:
	var loader = RpgCatalogLoader.new()
	_catalogs = loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % loader.last_error)
		quit(1)
		return
	var content_loader = HeroContentLoader.new()
	_heroes = content_loader.load_starting_party()
	if _heroes.size() != 5:
		printerr("FAIL: unable to load hero content: %s" % content_loader.last_error)
		quit(1)
		return
	_run_tests()
	print("\nRpgProgressionService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_level_tables()
	_test_spell_slots()
	_test_apply_xp_basic_and_level_ups()
	_test_multi_level_jump_and_max_level()
	_test_other_classes_unlocks()
	_test_hero_without_rpg()
	_test_zero_and_exact_boundaries()
	_test_invalid_inputs_no_mutation()
	_test_invalid_progression_data()
	_test_progression_summary()
	_test_catalogs_not_mutated()
	_test_combat_growth()
	_test_asi()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _clone_hero(hero_id: String) -> Dictionary:
	for hero in _heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero.duplicate(true)
	return {}

func _snapshot(value: Variant) -> String:
	return JSON.stringify(value)

func _legacy_hero() -> Dictionary:
	return {
		"id": "h900",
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

func _valid_mutated_rpg(mutator: Callable) -> Dictionary:
	var rpg := {
		"race_id": "race_human",
		"class_id": "class_warrior",
		"subclass_id": "subclass_vanguard",
		"background_id": "background_veteran_guard",
		"ability_scores": {"STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 13, "CHA": 8},
		"skills": ["skill_athletics", "skill_perception", "skill_survival"],
		"proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
		"known_spells": [],
		"abilities": ["ability_second_wind"],
		"equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"}
	}
	mutator.call(rpg)
	return rpg

func _ability_ids(hero: Dictionary) -> Array:
	var rpg: Variant = hero.get("rpg", null)
	if typeof(rpg) != TYPE_DICTIONARY:
		return []
	return (rpg as Dictionary).get("abilities", [])

func _test_level_tables() -> void:
	_check(_service.xp_required_for_level(1, _catalogs) == 0, "tables: level 1 threshold 0")
	_check(_service.xp_required_for_level(2, _catalogs) == 300, "tables: level 2 threshold 300")
	_check(_service.xp_required_for_level(3, _catalogs) == 900, "tables: level 3 threshold 900")
	_check(_service.xp_required_for_level(4, _catalogs) == 2700, "tables: level 4 threshold 2700")
	_check(_service.xp_required_for_level(5, _catalogs) == 6500, "tables: level 5 threshold 6500")
	_check(_service.xp_required_for_level(6, _catalogs) == 14000, "tables: level 6 threshold 14000")
	_check(_service.xp_required_for_level(20, _catalogs) == 355000, "tables: level 20 threshold 355000")
	_check(_service.xp_required_for_level(21, _catalogs) == -1, "tables: level 21 missing -1")
	_check(_service.xp_required_for_level(0, _catalogs) == -1, "tables: level 0 missing -1")
	_check(_service.xp_required_for_level("1", _catalogs) == -1, "tables: string level -1")
	_check(_service.xp_required_for_level(1, {}) == -1, "tables: missing catalogs -1")
	_check(_service.level_for_xp(0, _catalogs) == 1, "tables: 0 xp -> level 1")
	_check(_service.level_for_xp(299, _catalogs) == 1, "tables: 299 xp -> level 1")
	_check(_service.level_for_xp(300, _catalogs) == 2, "tables: 300 xp -> level 2")
	_check(_service.level_for_xp(899, _catalogs) == 2, "tables: 899 xp -> level 2")
	_check(_service.level_for_xp(900, _catalogs) == 3, "tables: 900 xp -> level 3")
	_check(_service.level_for_xp(2699, _catalogs) == 3, "tables: 2699 xp -> level 3")
	_check(_service.level_for_xp(2700, _catalogs) == 4, "tables: 2700 xp -> level 4")
	_check(_service.level_for_xp(6499, _catalogs) == 4, "tables: 6499 xp -> level 4")
	_check(_service.level_for_xp(6500, _catalogs) == 5, "tables: 6500 xp -> level 5")
	_check(_service.level_for_xp(14000, _catalogs) == 6, "tables: 14000 xp -> level 6")
	_check(_service.level_for_xp(355000, _catalogs) == 20, "tables: 355000 xp -> level 20")
	_check(_service.level_for_xp(355001, _catalogs) == 20, "tables: xp above level 20 stays 20")
	_check(_service.level_for_xp(999999, _catalogs) == 20, "tables: huge xp capped at max level 20")
	_check(_service.level_for_xp(-1, _catalogs) == 0, "tables: negative xp -> 0")
	_check(_service.level_for_xp("0", _catalogs) == 0, "tables: string xp -> 0")
	_check(_service.level_for_xp(0, {}) == 0, "tables: missing catalogs -> 0")
	_check(_service.next_level_xp(1, 0, _catalogs) == 300, "tables: next level from 1/0 is 300")
	_check(_service.next_level_xp(1, 299, _catalogs) == 1, "tables: next level remaining 1")
	_check(_service.next_level_xp(2, 300, _catalogs) == 600, "tables: next level from 2/300 is 600")
	_check(_service.next_level_xp(4, 2700, _catalogs) == 3800, "tables: next level from 4/2700 is 3800")
	_check(_service.next_level_xp(5, 6500, _catalogs) == 7500, "tables: level 5 next remaining 7500")
	_check(_service.next_level_xp(5, 7000, _catalogs) == 7000, "tables: level 5 at 7000 next remaining 7000")
	_check(_service.next_level_xp(6, 7000, _catalogs) == 16000, "tables: level 6 at 7000 next remaining 16000")
	_check(_service.next_level_xp(20, 7000, _catalogs) == 0, "tables: max level 20 next is 0")
	_check(_service.next_level_xp(20, 355000, _catalogs) == 0, "tables: max level 20 at threshold next is 0")
	_check(_service.next_level_xp(21, 7000, _catalogs) == -1, "tables: level 21 invalid -1")
	_check(_service.next_level_xp(-1, 0, _catalogs) == -1, "tables: invalid level -1")
	_check(_service.next_level_xp(1, "0", _catalogs) == -1, "tables: invalid xp -1")
	_check(_service.proficiency_bonus_for_level(1, _catalogs) == 2, "tables: PB level 1 = 2")
	_check(_service.proficiency_bonus_for_level(4, _catalogs) == 2, "tables: PB level 4 = 2")
	_check(_service.proficiency_bonus_for_level(5, _catalogs) == 3, "tables: PB level 5 = 3")
	_check(_service.proficiency_bonus_for_level(6, _catalogs) == 3, "tables: PB level 6 = 3")
	_check(_service.proficiency_bonus_for_level(9, _catalogs) == 4, "tables: PB level 9 = 4")
	_check(_service.proficiency_bonus_for_level(17, _catalogs) == 6, "tables: PB level 17 = 6")
	_check(_service.proficiency_bonus_for_level(20, _catalogs) == 6, "tables: PB level 20 = 6")
	_check(_service.proficiency_bonus_for_level(21, _catalogs) == 0, "tables: PB level 21 = 0")
	_check(_service.proficiency_bonus_for_level(1, {}) == 0, "tables: PB missing catalogs = 0")

func _test_spell_slots() -> void:
	var mage := _clone_hero("h003")
	_check(_service.spell_slots_for(mage, _catalogs) == {"1": 2}, "slots: mage level 1 has 2 first-level slots")
	mage["level"] = 3
	_check(_service.spell_slots_for(mage, _catalogs) == {"1": 4, "2": 2}, "slots: mage level 3 has 4/2 slots")
	mage["level"] = 5
	_check(_service.spell_slots_for(mage, _catalogs) == {"1": 4, "2": 3, "3": 2}, "slots: mage level 5 has 4/3/2 slots")
	mage["level"] = 20
	_check(_service.spell_slots_for(mage, _catalogs) == {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 2, "7": 2, "8": 1, "9": 1}, "slots: mage level 20 has slots 1..9")
	var warrior := _clone_hero("h001")
	_check(_service.spell_slots_for(warrior, _catalogs).is_empty(), "slots: warrior has no spell slots")
	var unknown_class := _clone_hero("h003")
	(unknown_class["rpg"] as Dictionary)["class_id"] = "class_missing"
	_check(_service.spell_slots_for(unknown_class, _catalogs).is_empty(), "slots: unknown class gives empty")
	var no_rpg := _legacy_hero()
	_check(_service.spell_slots_for(no_rpg, _catalogs).is_empty(), "slots: hero without rpg gives empty")
	_check(_service.spell_slots_for("hero", _catalogs).is_empty(), "slots: non-dict hero gives empty")
	_check(_service.spell_slots_for(mage, {}).is_empty(), "slots: missing catalogs gives empty")

func _test_apply_xp_basic_and_level_ups() -> void:
	var hero := _clone_hero("h001")
	var snapshot_catalogs := _snapshot(_catalogs)
	var model = RpgProfileModel.new()
	var report: Dictionary = _service.apply_xp(hero, 75, _catalogs)
	_check(bool(report["ok"]), "h001 +75: ok")
	_check(int(hero["level"]) == 1 and int(hero["xp"]) == 75, "h001 +75: level 1 xp 75")
	_check(int(report["xp_gained"]) == 75 and int(report["xp_before"]) == 0 and int(report["xp_after"]) == 75, "h001 +75: xp report")
	_check(int(report["levels_gained"]) == 0 and (report["level_ups"] as Array).is_empty(), "h001 +75: no level up")
	_check(int(report["proficiency_bonus"]) == 2 and int(report["next_level_xp"]) == 225, "h001 +75: PB 2 next 225")
	_check(_service.last_error.is_empty(), "h001 +75: no last_error")
	_check(_ability_ids(hero) == ["ability_second_wind"], "h001 +75: abilities unchanged")
	_check(bool(model.validate(hero["rpg"], _catalogs, int(hero["level"]))["ok"]), "h001 +75: rpg valid after xp")

	report = _service.apply_xp(hero, 225, _catalogs)
	_check(bool(report["ok"]) and int(hero["level"]) == 2 and int(hero["xp"]) == 300, "h001 +225: level 2 xp 300")
	_check(int(report["levels_gained"]) == 1, "h001 +225: one level gained")
	_check((report["unlocked_ability_ids"] as Array) == ["ability_action_surge"], "h001 +225: unlocks action surge")
	var level_up: Dictionary = (report["level_ups"] as Array)[0]
	_check(int(level_up["level"]) == 2 and not bool(level_up["ability_score_improvement"]), "h001 +225: level_up report")
	_check(_ability_ids(hero) == ["ability_second_wind", "ability_action_surge"], "h001 +225: ability appended")
	_check(String((report["unlocked_abilities"] as Array)[0]["name"]) == "Рывок действия", "h001 +225: unlocked ability name")
	_check(bool(model.validate(hero["rpg"], _catalogs, 2)["ok"]), "h001 level 2: rpg valid after unlock")
	_check(int(report["next_level_xp"]) == 600, "h001 +225: next level xp 600")

	report = _service.apply_xp(hero, 600, _catalogs)
	_check(int(hero["level"]) == 3 and int(hero["xp"]) == 900, "h001 +600: level 3 xp 900")
	_check((report["unlocked_ability_ids"] as Array) == ["ability_improved_critical"], "h001 +600: unlocks subclass improved critical")
	_check(_ability_ids(hero) == ["ability_second_wind", "ability_action_surge", "ability_improved_critical"], "h001 level 3: abilities")
	_check(bool(model.validate(hero["rpg"], _catalogs, 3)["ok"]), "h001 level 3: rpg valid")

	report = _service.apply_xp(hero, 1800, _catalogs)
	_check(int(hero["level"]) == 4 and int(hero["xp"]) == 2700, "h001 +1800: level 4 xp 2700")
	_check((report["unlocked_ability_ids"] as Array).is_empty(), "h001 level 4: no new abilities")
	_check((report["asi_levels"] as Array) == [4], "h001 level 4: ASI level reported")
	_check(bool((report["level_ups"] as Array)[0]["ability_score_improvement"]), "h001 level 4: ASI flag in level_up")
	_check(bool(model.validate(hero["rpg"], _catalogs, 4)["ok"]), "h001 level 4: rpg valid")

	report = _service.apply_xp(hero, 3800, _catalogs)
	_check(int(hero["level"]) == 5 and int(hero["xp"]) == 6500, "h001 +3800: level 5 xp 6500")
	_check((report["unlocked_ability_ids"] as Array).is_empty(), "h001 level 5: no new abilities")
	_check(int(report["proficiency_bonus"]) == 3, "h001 level 5: PB 3")
	_check(int(report["next_level_xp"]) == 7500 and not bool(report["at_max_level"]), "h001 level 5: next 14000 threshold, not max")
	_check(bool(model.validate(hero["rpg"], _catalogs, 5)["ok"]), "h001 level 5: rpg valid")
	_check(_snapshot(_catalogs) == snapshot_catalogs, "h001: catalogs not mutated")

func _test_multi_level_jump_and_max_level() -> void:
	var hero := _clone_hero("h001")
	var report: Dictionary = _service.apply_xp(hero, 6500, _catalogs)
	_check(bool(report["ok"]) and int(hero["level"]) == 5 and int(hero["xp"]) == 6500, "jump: level 5 xp 6500")
	_check(int(report["levels_gained"]) == 4, "jump: four levels gained")
	_check((report["level_ups"] as Array).size() == 4, "jump: four level_up entries")
	_check((report["unlocked_ability_ids"] as Array) == ["ability_action_surge", "ability_improved_critical"], "jump: unlocks ordered by level")
	_check(_ability_ids(hero) == ["ability_second_wind", "ability_action_surge", "ability_improved_critical"], "jump: abilities order")
	_check((report["asi_levels"] as Array) == [4], "jump: ASI level 4")
	var snapshot_hero := _snapshot(hero)
	var extra: Dictionary = _service.apply_xp(hero, 100, _catalogs)
	_check(bool(extra["ok"]) and int(hero["level"]) == 5 and int(hero["xp"]) == 6600, "level 5: xp accumulates below next threshold")
	_check(int(extra["levels_gained"]) == 0 and (extra["level_ups"] as Array).is_empty(), "level 5: no level up entries")
	_check(int(extra["next_level_xp"]) == 7400 and not bool(extra["at_max_level"]), "level 5: next remaining 7400, not max")
	_check(_ability_ids(hero) == (JSON.parse_string(snapshot_hero)["rpg"]["abilities"] as Array), "level 5: abilities preserved")
	# Потолок 20: XP выше 355000, уровень не растёт, at_max_level true.
	var capped := _clone_hero("h001")
	var cap_report: Dictionary = _service.apply_xp(capped, 355000, _catalogs)
	_check(bool(cap_report["ok"]) and int(capped["level"]) == 20 and int(capped["xp"]) == 355000, "cap: reaches level 20 xp 355000")
	_check(int(cap_report["proficiency_bonus"]) == 6 and int(cap_report["next_level_xp"]) == 0 and bool(cap_report["at_max_level"]), "cap: PB 6, next 0, at max")
	_check((cap_report["asi_levels"] as Array) == [4, 8, 12, 16, 19], "cap: all ASI levels 4/8/12/16/19 reported")
	var cap_extra: Dictionary = _service.apply_xp(capped, 500, _catalogs)
	_check(bool(cap_extra["ok"]) and int(capped["level"]) == 20 and int(capped["xp"]) == 355500 and int(cap_extra["levels_gained"]) == 0, "cap: xp above 355000 accumulates, level stays 20")
	_check(int(cap_extra["next_level_xp"]) == 0 and bool(cap_extra["at_max_level"]), "cap: summary flags at max 20")
	_check(bool(RpgProfileModel.new().validate(capped["rpg"], _catalogs, 20)["ok"]), "cap: level 20 rpg valid")

func _test_other_classes_unlocks() -> void:
	var mage := _clone_hero("h003")
	var mage_report: Dictionary = _service.apply_xp(mage, 900, _catalogs)
	_check(int(mage["level"]) == 3 and bool(mage_report["ok"]), "mage: reaches level 3")
	_check(_ability_ids(mage) == ["ability_arcane_recovery"], "mage: no new abilities at level 3")
	_check((mage_report["spell_slots"] as Dictionary) == {"1": 4, "2": 2}, "mage level 3: spell slots 4/2")
	_check((mage_report["asi_levels"] as Array).is_empty(), "mage level 3: no ASI")
	_service.apply_xp(mage, 5600, _catalogs)
	_check(int(mage["level"]) == 5, "mage: reaches level 5")
	_check(_service.spell_slots_for(mage, _catalogs) == {"1": 4, "2": 3, "3": 2}, "mage level 5: spell slots 4/3/2")

	var support := _clone_hero("h004")
	var support_report: Dictionary = _service.apply_xp(support, 900, _catalogs)
	_check(int(support["level"]) == 3 and bool(support_report["ok"]), "support: reaches level 3")
	_check((support_report["unlocked_ability_ids"] as Array) == ["ability_hearth_ward"], "support: unlocks hearth ward at level 3")
	_check(_ability_ids(support) == ["ability_mending_prayer", "ability_hearth_ward"], "support: abilities after unlock")
	_check((support_report["spell_slots"] as Dictionary) == {"1": 4, "2": 2}, "support level 3: spell slots")

	var archer := _clone_hero("h002")
	var archer_report: Dictionary = _service.apply_xp(archer, 900, _catalogs)
	_check(int(archer["level"]) == 3, "archer: reaches level 3")
	_check((archer_report["unlocked_ability_ids"] as Array) == ["ability_colossus_slayer"], "archer: unlocks colossus slayer at level 3")
	archer_report = _service.apply_xp(archer, 5600, _catalogs)
	_check(int(archer["level"]) == 5, "archer: reaches level 5")
	_check((archer_report["unlocked_ability_ids"] as Array) == ["ability_extra_attack"], "archer: unlocks extra attack at level 5")
	_check(_ability_ids(archer) == ["ability_favored_enemy", "ability_colossus_slayer", "ability_extra_attack"], "archer: abilities order")

	var guardian := _clone_hero("h005")
	var guardian_report: Dictionary = _service.apply_xp(guardian, 6500, _catalogs)
	_check(int(guardian["level"]) == 5, "guardian: reaches level 5")
	_check((guardian_report["unlocked_ability_ids"] as Array) == ["ability_extra_attack"], "guardian: unlocks extra attack at level 5")
	_check(_ability_ids(guardian) == ["ability_lay_on_hands", "ability_extra_attack"], "guardian: abilities")
	_check((guardian_report["spell_slots"] as Dictionary).is_empty(), "guardian: no spell slots")
	var model = RpgProfileModel.new()
	for test_hero in [mage, support, archer, guardian]:
		_check(bool(model.validate(test_hero["rpg"], _catalogs, int(test_hero["level"]))["ok"]), "%s: rpg valid after progression" % String(test_hero["id"]))

func _test_hero_without_rpg() -> void:
	var hero := _legacy_hero()
	var report: Dictionary = _service.apply_xp(hero, 300, _catalogs)
	_check(bool(report["ok"]) and int(hero["level"]) == 2 and int(hero["xp"]) == 300, "no rpg: level 2 xp 300")
	_check(int(report["levels_gained"]) == 1, "no rpg: one level gained")
	_check((report["unlocked_ability_ids"] as Array).is_empty(), "no rpg: no ability unlocks")
	_check(int(report["proficiency_bonus"]) == 2, "no rpg: PB 2")
	_check((report["spell_slots"] as Dictionary).is_empty(), "no rpg: no spell slots")
	_check(not hero.has("rpg"), "no rpg: hero stays without rpg")

func _test_zero_and_exact_boundaries() -> void:
	var hero := _clone_hero("h001")
	var before := _snapshot(hero)
	var zero_report: Dictionary = _service.apply_xp(hero, 0, _catalogs)
	_check(bool(zero_report["ok"]) and int(zero_report["xp_gained"]) == 0 and int(hero["xp"]) == 0 and int(hero["level"]) == 1, "zero xp: ok no changes")
	_check(int(zero_report["levels_gained"]) == 0, "zero xp: no level up")
	var near_report: Dictionary = _service.apply_xp(hero, 299, _catalogs)
	_check(int(hero["level"]) == 1 and int(hero["xp"]) == 299 and int(near_report["next_level_xp"]) == 1, "boundary 299: still level 1")
	var last_report: Dictionary = _service.apply_xp(hero, 1, _catalogs)
	_check(int(hero["level"]) == 2 and int(hero["xp"]) == 300 and int(last_report["levels_gained"]) == 1, "boundary 300: level 2")
	_check(_ability_ids(hero) == ["ability_second_wind", "ability_action_surge"], "boundary 300: unlock triggered")
	_check(before != _snapshot(hero), "boundary: hero changed after real xp")

func _expect_failure(case_name: String, hero: Variant, amount: Variant, catalogs: Dictionary, expected_reason: String) -> void:
	var snapshot := _snapshot(hero)
	var report: Dictionary = _service.apply_xp(hero, amount, catalogs)
	_check(not bool(report["ok"]), "invalid (%s): rejected" % case_name)
	_check(String(report["reason"]) == expected_reason, "invalid (%s): reason %s" % [case_name, expected_reason])
	_check(not String(report["error"]).is_empty() and _service.last_error == String(report["error"]), "invalid (%s): error and last_error" % case_name)
	_check(_snapshot(hero) == snapshot, "invalid (%s): hero not mutated" % case_name)

func _test_invalid_inputs_no_mutation() -> void:
	for case_entry in [
		{"name": "negative amount", "amount": -1},
		{"name": "fractional amount", "amount": 1.5},
		{"name": "string amount", "amount": "10"},
		{"name": "bool amount", "amount": true},
		{"name": "null amount", "amount": null},
		{"name": "array amount", "amount": []},
		{"name": "overflow amount", "amount": 2147483648}
	]:
		_expect_failure(String(case_entry["name"]), _clone_hero("h001"), case_entry["amount"], _catalogs, "invalid_amount" if not String(case_entry["name"]).contains("overflow") else "overflow")
	_expect_failure("hero not object", "hero", 100, _catalogs, "invalid_hero")
	var overflow_hero := _clone_hero("h001")
	overflow_hero["level"] = 5
	overflow_hero["xp"] = 2147483640
	_expect_failure("xp sum overflow", overflow_hero, 100, _catalogs, "overflow")
	for bad_hero_case in [
		{"name": "missing level", "mutator": func(h: Dictionary) -> void: h.erase("level")},
		{"name": "level 0", "mutator": func(h: Dictionary) -> void: h["level"] = 0},
		{"name": "level 21", "mutator": func(h: Dictionary) -> void: h["level"] = 21},
		{"name": "level float", "mutator": func(h: Dictionary) -> void: h["level"] = 1.5},
		{"name": "level string", "mutator": func(h: Dictionary) -> void: h["level"] = "1"},
		{"name": "missing xp", "mutator": func(h: Dictionary) -> void: h.erase("xp")},
		{"name": "negative xp", "mutator": func(h: Dictionary) -> void: h["xp"] = -1},
		{"name": "xp float", "mutator": func(h: Dictionary) -> void: h["xp"] = 0.5},
		{"name": "xp string", "mutator": func(h: Dictionary) -> void: h["xp"] = "0"}
	]:
		var bad_hero := _clone_hero("h001")
		(bad_hero_case["mutator"] as Callable).call(bad_hero)
		_expect_failure(String(bad_hero_case["name"]), bad_hero, 100, _catalogs, "invalid_hero")
	# Malformed rpg data does not block level/xp update; it must not be mutated or unlock abilities.
	var malformed_cases := [
		{"name": "abilities not array", "rpg": {"class_id": "class_warrior", "abilities": "not-array"}},
		{"name": "missing required fields", "rpg": {"class_id": "class_warrior", "abilities": []}},
		{"name": "foreign subclass", "rpg": _valid_mutated_rpg(func(rpg: Dictionary) -> void: rpg["subclass_id"] = "subclass_hearth_keeper")},
		{"name": "unknown subclass", "rpg": _valid_mutated_rpg(func(rpg: Dictionary) -> void: rpg["subclass_id"] = "subclass_missing")},
		{"name": "duplicate abilities", "rpg": _valid_mutated_rpg(func(rpg: Dictionary) -> void: rpg["abilities"] = ["ability_second_wind", "ability_second_wind"])},
		{"name": "non-string ability", "rpg": _valid_mutated_rpg(func(rpg: Dictionary) -> void: rpg["abilities"] = ["ability_second_wind", 5])},
		{"name": "unknown ability", "rpg": _valid_mutated_rpg(func(rpg: Dictionary) -> void: rpg["abilities"] = ["ability_second_wind", "ability_missing"])}
	]
	for malformed_case in malformed_cases:
		var malformed_hero := _clone_hero("h001")
		malformed_hero["rpg"] = (malformed_case["rpg"] as Dictionary).duplicate(true)
		var rpg_snapshot := _snapshot(malformed_hero["rpg"])
		var malformed_report: Dictionary = _service.apply_xp(malformed_hero, 900, _catalogs)
		var case_name := String(malformed_case["name"])
		_check(bool(malformed_report["ok"]) and int(malformed_hero["level"]) == 3 and int(malformed_hero["xp"]) == 900, "malformed rpg (%s): level/xp updated" % case_name)
		_check((malformed_report["unlocked_ability_ids"] as Array).is_empty(), "malformed rpg (%s): no unlock" % case_name)
		_check(_snapshot(malformed_hero["rpg"]) == rpg_snapshot, "malformed rpg (%s): rpg untouched" % case_name)
	# Valid hero at max level 20 keeps level and gets consistent report fields.
	var over_level := _clone_hero("h001")
	over_level["level"] = 20
	over_level["xp"] = 355000
	var over_report: Dictionary = _service.apply_xp(over_level, 100, _catalogs)
	_check(bool(over_report["ok"]) and int(over_level["level"]) == 20 and int(over_level["xp"]) == 355100, "level 20: xp accumulates, level kept")
	_check(int(over_report["levels_gained"]) == 0 and int(over_report["next_level_xp"]) == 0 and bool(over_report["at_max_level"]), "level 20: report matches summary contract")
	# Hero level 6 (now inside table) with xp below next threshold keeps level and reports next.
	var level6 := _clone_hero("h001")
	level6["level"] = 6
	level6["xp"] = 6500
	var level6_report: Dictionary = _service.apply_xp(level6, 100, _catalogs)
	_check(bool(level6_report["ok"]) and int(level6["level"]) == 6 and int(level6["xp"]) == 6600, "level 6: xp accumulates, level kept")
	_check(int(level6_report["levels_gained"]) == 0 and int(level6_report["next_level_xp"]) == 16400 and not bool(level6_report["at_max_level"]), "level 6: next remaining 16400, not max")

func _test_invalid_progression_data() -> void:
	var hero := _clone_hero("h001")
	_expect_failure("empty catalogs", hero, 100, {}, "invalid_progression")
	_expect_failure("missing progression", hero, 100, {"races": []}, "invalid_progression")
	_expect_failure("progression not object", hero, 100, {"progression": []}, "invalid_progression")
	_expect_failure("levels missing", hero, 100, {"progression": {}}, "invalid_progression")
	_expect_failure("levels empty", hero, 100, {"progression": {"levels": []}}, "invalid_progression")
	_expect_failure("levels not array", hero, 100, {"progression": {"levels": "x"}}, "invalid_progression")
	_expect_failure("level entry not object", hero, 100, {"progression": {"levels": ["x"]}}, "invalid_progression")
	var base_levels: Array = (_catalogs["progression"] as Dictionary)["levels"]
	var malformed_cases := [
		{"name": "level gap", "mutator": func(levels: Array) -> void: levels[1]["level"] = 3},
		{"name": "level starts at 2", "mutator": func(levels: Array) -> void: levels[0]["level"] = 2},
		{"name": "first xp nonzero", "mutator": func(levels: Array) -> void: levels[0]["xp_required"] = 10},
		{"name": "xp not increasing", "mutator": func(levels: Array) -> void: levels[2]["xp_required"] = 200},
		{"name": "negative xp", "mutator": func(levels: Array) -> void: levels[1]["xp_required"] = -1},
		{"name": "string xp", "mutator": func(levels: Array) -> void: levels[1]["xp_required"] = "300"},
		{"name": "bad pb", "mutator": func(levels: Array) -> void: levels[0]["proficiency_bonus"] = 7},
		{"name": "pb decreasing", "mutator": func(levels: Array) -> void: levels[1]["proficiency_bonus"] = 1},
		{"name": "asi not bool", "mutator": func(levels: Array) -> void: levels[3]["ability_score_improvement"] = 1},
		{"name": "asi on wrong level", "mutator": func(levels: Array) -> void: levels[1]["ability_score_improvement"] = true},
		{"name": "slots not object", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"] = []},
		{"name": "missing slots", "mutator": func(levels: Array) -> void: levels[0].erase("spell_slots")},
		{"name": "caster slots not object", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"]["class_mage"] = []},
		{"name": "slot key zero", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"]["class_mage"] = {"0": 2}},
		{"name": "slot key ten", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"]["class_mage"] = {"10": 2}},
		{"name": "slot count zero", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"]["class_mage"] = {"1": 0}},
		{"name": "slot count ten", "mutator": func(levels: Array) -> void: levels[0]["spell_slots"]["class_mage"] = {"1": 10}}
	]
	for case_entry in malformed_cases:
		var levels: Array = base_levels.duplicate(true)
		(case_entry["mutator"] as Callable).call(levels)
		_expect_failure(String(case_entry["name"]), hero, 100, {"progression": {"max_level": levels.size(), "levels": levels}, "classes": _catalogs["classes"], "class_abilities": _catalogs["class_abilities"], "subclasses": _catalogs["subclasses"]}, "invalid_progression")
	var mismatched_levels: Array = base_levels.duplicate(true)
	_expect_failure("max_level mismatch", hero, 100, {"progression": {"max_level": 4, "levels": mismatched_levels}, "classes": _catalogs["classes"], "class_abilities": _catalogs["class_abilities"], "subclasses": _catalogs["subclasses"]}, "invalid_progression")
	_expect_failure("max_level missing", hero, 100, {"progression": {"levels": base_levels.duplicate(true)}, "classes": _catalogs["classes"], "class_abilities": _catalogs["class_abilities"], "subclasses": _catalogs["subclasses"]}, "invalid_progression")
	_expect_failure("max_level above 20", hero, 100, {"progression": {"max_level": 25, "levels": base_levels.duplicate(true)}, "classes": _catalogs["classes"], "class_abilities": _catalogs["class_abilities"], "subclasses": _catalogs["subclasses"]}, "invalid_progression")
	for table_call in [
		func() -> Variant: return _service.xp_required_for_level(1, {"progression": {"levels": "bad"}}),
		func() -> Variant: return _service.level_for_xp(100, {"progression": {"levels": "bad"}}),
		func() -> Variant: return _service.next_level_xp(1, 0, {"progression": {"levels": "bad"}}),
		func() -> Variant: return _service.proficiency_bonus_for_level(1, {"progression": {"levels": "bad"}})
	]:
		var result: Variant = (table_call as Callable).call()
		_check(int(result) <= 0, "invalid progression: table helper returns safe fallback")

func _test_progression_summary() -> void:
	var hero := _clone_hero("h001")
	var summary: Dictionary = _service.progression_summary(hero, _catalogs)
	_check(bool(summary["ok"]) and int(summary["level"]) == 1 and int(summary["xp"]) == 0, "summary: h001 level 1 xp 0")
	_check(int(summary["max_level"]) == 20 and int(summary["next_level_xp"]) == 300, "summary: max 20 next 300")
	_check(int(summary["xp_for_current_level"]) == 0 and int(summary["xp_for_next_level"]) == 300, "summary: thresholds")
	_check(int(summary["proficiency_bonus"]) == 2 and not bool(summary["at_max_level"]), "summary: PB 2 not max")
	_check((summary["spell_slots"] as Dictionary).is_empty(), "summary: warrior slots empty")
	_service.apply_xp(hero, 6500, _catalogs)
	var level5_summary: Dictionary = _service.progression_summary(hero, _catalogs)
	_check(int(level5_summary["level"]) == 5 and int(level5_summary["next_level_xp"]) == 7500 and not bool(level5_summary["at_max_level"]), "summary: level 5 not max, next 7500")
	_check(int(level5_summary["proficiency_bonus"]) == 3 and int(level5_summary["xp_for_next_level"]) == 14000, "summary: level 5 PB 3 next threshold 14000")
	_service.apply_xp(hero, 348500, _catalogs)
	var max_summary: Dictionary = _service.progression_summary(hero, _catalogs)
	_check(int(max_summary["level"]) == 20 and int(max_summary["xp"]) == 355000 and int(max_summary["next_level_xp"]) == 0 and bool(max_summary["at_max_level"]), "summary: max level 20 flags")
	_check(int(max_summary["proficiency_bonus"]) == 6 and int(max_summary["xp_for_next_level"]) == 0, "summary: max PB 6 no next threshold")
	var mage := _clone_hero("h003")
	_service.apply_xp(mage, 2700, _catalogs)
	var mage_summary: Dictionary = _service.progression_summary(mage, _catalogs)
	_check((mage_summary["spell_slots"] as Dictionary) == {"1": 4, "2": 3}, "summary: mage level 4 slots 4/3")
	_check(int(mage_summary["xp_for_next_level"]) == 6500 and int(mage_summary["next_level_xp"]) == 3800, "summary: mage level 4 next remaining 3800")
	var over_max := _clone_hero("h001")
	over_max["level"] = 20
	over_max["xp"] = 7000
	var over_summary: Dictionary = _service.progression_summary(over_max, _catalogs)
	_check(bool(over_summary["ok"]) and int(over_summary["level"]) == 20 and bool(over_summary["at_max_level"]) and int(over_summary["next_level_xp"]) == 0, "summary: level 20 is max")
	var invalid_hero: Dictionary = _service.progression_summary("hero", _catalogs)
	_check(not bool(invalid_hero["ok"]) and String(invalid_hero["reason"]) == "invalid_hero" and not String(invalid_hero["error"]).is_empty(), "summary: invalid hero rejected")
	_check(int(invalid_hero.get("level", -1)) == 0 and int(invalid_hero.get("next_level_xp", -1)) == 0 and (invalid_hero.get("spell_slots", {}) as Dictionary).is_empty(), "summary failure: schema has safe defaults")
	var invalid_level := _clone_hero("h001")
	invalid_level["level"] = 0
	var level_summary: Dictionary = _service.progression_summary(invalid_level, _catalogs)
	_check(not bool(level_summary["ok"]) and String(level_summary["reason"]) == "invalid_hero", "summary: level 0 rejected")
	var missing_catalogs: Dictionary = _service.progression_summary(_clone_hero("h001"), {})
	_check(not bool(missing_catalogs["ok"]) and String(missing_catalogs["reason"]) == "invalid_progression", "summary: missing catalogs rejected")
	_check(int(missing_catalogs.get("max_level", -1)) == 0 and int(missing_catalogs.get("xp", -1)) == 0, "summary failure: missing catalogs safe defaults")

func _test_combat_growth() -> void:
	# Воин 1 -> 2 (300 XP): +6 hp/max_hp (1d10), +1 attack, +1 defense (чётный уровень 2).
	var warrior := _clone_hero("h001")
	var warrior_base_hp := int(warrior.get("hp", 0))
	var warrior_base_attack := int(warrior.get("attack", 0))
	var warrior_base_defense := int(warrior.get("defense", 0))
	var r2: Dictionary = _service.apply_xp(warrior, 300, _catalogs)
	var growth2: Dictionary = r2.get("combat_growth", {})
	_check(bool(r2.get("ok", false)) and int(warrior.get("level", 0)) == 2, "growth: warrior reaches level 2")
	_check(int(warrior.get("hp", 0)) == warrior_base_hp + 6 and int(warrior.get("max_hp", 0)) == warrior_base_hp + 6, "growth: warrior 1->2 hp +6 (1d10)")
	_check(int(warrior.get("attack", 0)) == warrior_base_attack + 1, "growth: warrior 1->2 attack +1")
	_check(int(warrior.get("defense", 0)) == warrior_base_defense + 1, "growth: warrior 1->2 defense +1 (even level)")
	_check(String(growth2.get("hit_die", "")) == "1d10" and int(growth2.get("hp_gain", 0)) == 6 and int(growth2.get("attack_gain", 0)) == 1 and int(growth2.get("defense_gain", 0)) == 1, "growth: report fields 1->2")
	_check(int(growth2.get("hp_after", 0)) == warrior_base_hp + 6 and int(growth2.get("attack_after", 0)) == warrior_base_attack + 1 and int(growth2.get("defense_after", 0)) == warrior_base_defense + 1, "growth: report after values")
	# Воин 2 -> 3 (ещё 600 XP): +6 hp, +1 attack, defense не растёт (уровень 3).
	var r3: Dictionary = _service.apply_xp(warrior, 600, _catalogs)
	var growth3: Dictionary = r3.get("combat_growth", {})
	_check(int(warrior.get("level", 0)) == 3 and int(warrior.get("hp", 0)) == warrior_base_hp + 12, "growth: warrior 2->3 hp +6")
	_check(int(warrior.get("attack", 0)) == warrior_base_attack + 2, "growth: warrior 2->3 attack +1")
	_check(int(warrior.get("defense", 0)) == warrior_base_defense + 1 and int(growth3.get("defense_gain", -1)) == 0, "growth: warrior 2->3 defense +0")
	# Воин 3 -> 4 (ещё 1800 XP): +6 hp, +1 attack, +1 defense (уровень 4), ASI фиксируется.
	var r4: Dictionary = _service.apply_xp(warrior, 1800, _catalogs)
	_check(int(warrior.get("level", 0)) == 4 and int(warrior.get("defense", 0)) == warrior_base_defense + 2 and (r4.get("asi_levels", []) as Array) == [4], "growth: warrior 3->4 defense +1 and ASI level 4")
	# Воин 4 -> 5 (ещё 3800 XP): +6 hp, +1 attack, defense не растёт.
	_service.apply_xp(warrior, 3800, _catalogs)
	_check(int(warrior.get("level", 0)) == 5 and int(warrior.get("hp", 0)) == warrior_base_hp + 24 and int(warrior.get("attack", 0)) == warrior_base_attack + 4 and int(warrior.get("defense", 0)) == warrior_base_defense + 2, "growth: warrior to level 5 totals hp +24, attack +4, defense +2")
	# Маг 1 -> 2 (1d6): +4 hp, +1 attack, +1 defense.
	var mage := _clone_hero("h003")
	var mage_hp := int(mage.get("hp", 0))
	var mage_attack := int(mage.get("attack", 0))
	var mage_defense := int(mage.get("defense", 0))
	_service.apply_xp(mage, 300, _catalogs)
	_check(int(mage.get("hp", 0)) == mage_hp + 4 and int(mage.get("attack", 0)) == mage_attack + 1 and int(mage.get("defense", 0)) == mage_defense + 1, "growth: mage 1->2 +4 hp (1d6), +1 attack, +1 defense")
	# Поддержка 1 -> 2 (1d8): +5 hp.
	var support := _clone_hero("h004")
	var support_hp := int(support.get("hp", 0))
	_service.apply_xp(support, 300, _catalogs)
	_check(int(support.get("hp", 0)) == support_hp + 5, "growth: support 1->2 +5 hp (1d8)")
	# Страж 1 -> 2 (1d10): +6 hp.
	var guardian := _clone_hero("h005")
	var guardian_hp := int(guardian.get("hp", 0))
	_service.apply_xp(guardian, 300, _catalogs)
	_check(int(guardian.get("hp", 0)) == guardian_hp + 6, "growth: guardian 1->2 +6 hp (1d10)")
	# Нет повышения уровня — combat_growth пуст, статы не меняются.
	var no_level := _clone_hero("h001")
	var no_level_hp := int(no_level.get("hp", 0))
	var no_level_attack := int(no_level.get("attack", 0))
	var no_level_defense := int(no_level.get("defense", 0))
	var r_none: Dictionary = _service.apply_xp(no_level, 299, _catalogs)
	_check((r_none.get("combat_growth", {}) as Dictionary).is_empty() and int(no_level.get("hp", 0)) == no_level_hp and int(no_level.get("attack", 0)) == no_level_attack and int(no_level.get("defense", 0)) == no_level_defense, "growth: no level up keeps stats and empty report")
	# Легаси-герой без rpg: уровень/опыт меняются, боевые характеристики — нет.
	var legacy := _legacy_hero()
	var legacy_report: Dictionary = _service.apply_xp(legacy, 300, _catalogs)
	_check(bool(legacy_report.get("ok", false)) and int(legacy.get("level", 0)) == 2 and int(legacy.get("hp", 0)) == 100 and int(legacy.get("attack", 0)) == 10 and int(legacy.get("defense", 0)) == 5, "growth: legacy hero without rpg gets no combat growth")
	_check((legacy_report.get("combat_growth", {}) as Dictionary).is_empty(), "growth: legacy hero report empty")
	# Невалидный rpg: роста нет.
	var invalid := _clone_hero("h001")
	(invalid["rpg"] as Dictionary).erase("race_id")
	var invalid_report: Dictionary = _service.apply_xp(invalid, 300, _catalogs)
	_check(int(invalid.get("level", 0)) == 2 and int(invalid.get("hp", 0)) == warrior_base_hp and int(invalid.get("attack", 0)) == warrior_base_attack, "growth: invalid rpg gets no combat growth")
	_check((invalid_report.get("combat_growth", {}) as Dictionary).is_empty(), "growth: invalid rpg report empty")
	# Нечисловые hp/max_hp не растут, attack/defense растут.
	var weird := _clone_hero("h001")
	weird["hp"] = "bad"
	weird["max_hp"] = null
	var weird_attack := int(weird.get("attack", 0))
	var weird_report: Dictionary = _service.apply_xp(weird, 300, _catalogs)
	var weird_growth: Dictionary = weird_report.get("combat_growth", {})
	_check(int(weird_growth.get("hp_gain", -1)) == 0 and String(weird.get("hp", "")) == "bad" and int(weird.get("attack", 0)) == weird_attack + 1, "growth: malformed hp fields skipped, attack still grows")
	# Раненый герой остаётся ранен на ту же величину (hp и max_hp растут одинаково).
	var wounded := _clone_hero("h001")
	wounded["hp"] = 100
	var wounded_max := int(wounded.get("max_hp", 0))
	_service.apply_xp(wounded, 300, _catalogs)
	_check(int(wounded.get("hp", 0)) == 106 and int(wounded.get("max_hp", 0)) == wounded_max + 6, "growth: wounded hero keeps missing hp amount")
	# Прыжок 1 -> 5 одним вызовом (6500 XP): hit_die×4, attack +4, defense +2.
	var jumper := _clone_hero("h001")
	var jumper_hp := int(jumper.get("hp", 0))
	var jumper_attack := int(jumper.get("attack", 0))
	var jumper_defense := int(jumper.get("defense", 0))
	var jump_report: Dictionary = _service.apply_xp(jumper, 6500, _catalogs)
	var jump_growth: Dictionary = jump_report.get("combat_growth", {})
	_check(int(jumper.get("level", 0)) == 5 and int(jumper.get("hp", 0)) == jumper_hp + 24 and int(jumper.get("attack", 0)) == jumper_attack + 4 and int(jumper.get("defense", 0)) == jumper_defense + 2, "growth: single 1->5 jump hp +24, attack +4, defense +2")
	_check(int(jump_growth.get("hp_gain", 0)) == 24 and int(jump_growth.get("attack_gain", 0)) == 4 and int(jump_growth.get("defense_gain", 0)) == 2, "growth: jump report gains")
	# Невалидные hit_die в каталоге: hp не растёт, attack/defense растут.
	var bad_dice_cases: Array = ["d10", "0d6", "1d1", "1d", "", 123, null]
	for bad_dice in bad_dice_cases:
		var bad_catalog: Dictionary = _catalogs.duplicate(true)
		for entry in (bad_catalog["classes"] as Array):
			if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "class_warrior":
				(entry as Dictionary)["hit_die"] = bad_dice
		var dice_hero := _clone_hero("h001")
		var dice_hp := int(dice_hero.get("hp", 0))
		var dice_attack := int(dice_hero.get("attack", 0))
		var dice_report: Dictionary = _service.apply_xp(dice_hero, 300, bad_catalog)
		var dice_growth: Dictionary = dice_report.get("combat_growth", {})
		_check(int(dice_hero.get("hp", 0)) == dice_hp and int(dice_growth.get("hp_gain", -1)) == 0, "growth: invalid hit_die %s gives no hp gain" % str(bad_dice))
		_check(int(dice_hero.get("attack", 0)) == dice_attack + 1 and int(dice_hero.get("defense", 0)) == int(_clone_hero("h001").get("defense", 0)) + 1, "growth: invalid hit_die %s still grows attack/defense" % str(bad_dice))
	# Отрицательные/дробные/NaN/INF поля героя пропускаются; целочисленный float нормализуется.
	var bad_stats_cases: Array = [
		[{"hp": -10, "max_hp": -10}, "negative hp"],
		[{"hp": 100.5, "max_hp": 100.5}, "fractional hp"],
		[{"hp": NAN, "max_hp": NAN}, "nan hp"],
		[{"hp": INF, "max_hp": INF}, "inf hp"],
		[{"max_hp": 0, "hp": 0}, "zero max_hp"],
		[{"attack": -3, "defense": -1}, "negative attack/defense"],
		[{"attack": "5", "defense": null}, "non-numeric attack/defense"]
	]
	for bad_case in bad_stats_cases:
		var stats_hero := _clone_hero("h001")
		var patch: Dictionary = bad_case[0]
		for key in patch.keys():
			stats_hero[key] = patch[key]
		var before_values: Dictionary = {}
		for key in patch.keys():
			before_values[key] = stats_hero.get(key, null)
		var stats_report: Dictionary = _service.apply_xp(stats_hero, 300, _catalogs)
		var stats_growth: Dictionary = stats_report.get("combat_growth", {})
		_check(bool(stats_report.get("ok", false)), "growth: malformed stats %s still levels up" % bad_case[1])
		if patch.has("hp") or patch.has("max_hp"):
			var hp_gain_zero := int(stats_growth.get("hp_gain", -1)) == 0
			var hp_unchanged := true
			for key in ["hp", "max_hp"]:
				if patch.has(key):
					var before: Variant = before_values.get(key, null)
					var after: Variant = stats_hero.get(key, null)
					if typeof(before) == TYPE_FLOAT and typeof(after) == TYPE_FLOAT and is_nan(float(before)):
						hp_unchanged = hp_unchanged and is_nan(float(after))
					else:
						hp_unchanged = hp_unchanged and after == before
			_check(hp_gain_zero and hp_unchanged, "growth: malformed hp %s skipped" % bad_case[1])
		if patch.has("attack"):
			_check(int(stats_growth.get("attack_gain", -1)) == 0 and stats_hero.get("attack", null) == before_values.get("attack", null), "growth: malformed attack %s skipped" % bad_case[1])
		if patch.has("defense"):
			_check(int(stats_growth.get("defense_gain", -1)) == 0 and stats_hero.get("defense", null) == before_values.get("defense", null), "growth: malformed defense %s skipped" % bad_case[1])
	# Целочисленные float нормализуются в int и получают рост.
	var float_hero := _clone_hero("h001")
	float_hero["hp"] = 145.0
	float_hero["max_hp"] = 145.0
	float_hero["attack"] = 22.0
	float_hero["defense"] = 8.0
	_service.apply_xp(float_hero, 300, _catalogs)
	_check(typeof(float_hero.get("hp", null)) == TYPE_INT and int(float_hero.get("hp", 0)) == 151 and int(float_hero.get("max_hp", 0)) == 151 and int(float_hero.get("attack", 0)) == 23 and int(float_hero.get("defense", 0)) == 9, "growth: integral float stats normalized and grown")
	# Отчёт ошибки содержит combat_growth = {}.
	var fail_report: Dictionary = _service.apply_xp(_clone_hero("h001"), -5, _catalogs)
	_check(not bool(fail_report.get("ok", true)) and fail_report.has("combat_growth") and (fail_report.get("combat_growth", null) as Dictionary).is_empty(), "growth: failure report includes empty combat_growth")

func _test_catalogs_not_mutated() -> void:
	var snapshot := _snapshot(_catalogs)
	var hero := _clone_hero("h003")
	_service.apply_xp(hero, 6500, _catalogs)
	_service.progression_summary(hero, _catalogs)
	_service.spell_slots_for(hero, _catalogs)
	_check(_snapshot(_catalogs) == snapshot, "catalogs: service does not mutate catalog data")

func _test_asi() -> void:
	# Воин 1→4: ASI на 4 уровне, STR 15→17 (наибольшая характеристика).
	var warrior := _clone_hero("h001")
	var r4: Dictionary = _service.apply_xp(warrior, 2700, _catalogs)
	_check(bool(r4.get("ok", false)) and int(warrior.get("level", 0)) == 4, "asi: warrior reaches level 4")
	var improvements: Array = r4.get("ability_score_improvements", [])
	_check(improvements.size() == 1, "asi: one improvement at level 4")
	if improvements.size() == 1:
		var info: Dictionary = improvements[0]
		_check(int(info.get("level", 0)) == 4 and String(info.get("ability_id", "")) == "STR" and int(info.get("amount", 0)) == 2 and int(info.get("score_before", 0)) == 15 and int(info.get("score_after", 0)) == 17, "asi: warrior STR 15 -> 17 at level 4")
	var warrior_scores: Dictionary = (warrior["rpg"] as Dictionary)["ability_scores"]
	_check(int(warrior_scores.get("STR", 0)) == 17 and int(warrior_scores.get("DEX", 0)) == 12, "asi: only chosen ability changed")
	var level_ups: Array = r4.get("level_ups", [])
	_check(level_ups.size() == 3, "asi: three level ups 1->4")
	if level_ups.size() == 3:
		_check(((level_ups[0] as Dictionary).get("asi_applied", {"x": 1}) as Dictionary).is_empty() and ((level_ups[1] as Dictionary).get("asi_applied", {"x": 1}) as Dictionary).is_empty(), "asi: levels 2-3 have no ASI applied")
		_check(bool((level_ups[2] as Dictionary).get("ability_score_improvement", false)) and String(((level_ups[2] as Dictionary).get("asi_applied", {}) as Dictionary).get("ability_id", "")) == "STR", "asi: level 4 level_up carries asi_applied")
	# Кастеры: заклинательная характеристика (Маг INT, Поддержка WIS); Лучник/Страж — наибольшая.
	var mage := _clone_hero("h003")
	var mage_report: Dictionary = _service.apply_xp(mage, 2700, _catalogs)
	_check(bool(mage_report.get("ok", false)) and int(((mage["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("INT", 0)) == 17, "asi: mage INT 15 -> 17 (spellcasting)")
	var support := _clone_hero("h004")
	var support_report: Dictionary = _service.apply_xp(support, 2700, _catalogs)
	_check(bool(support_report.get("ok", false)) and int(((support["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("WIS", 0)) == 17, "asi: support WIS 15 -> 17 (spellcasting)")
	var archer := _clone_hero("h002")
	var archer_report: Dictionary = _service.apply_xp(archer, 2700, _catalogs)
	_check(bool(archer_report.get("ok", false)) and int(((archer["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("DEX", 0)) == 17, "asi: archer DEX 15 -> 17")
	var guardian := _clone_hero("h005")
	var guardian_report: Dictionary = _service.apply_xp(guardian, 2700, _catalogs)
	_check(bool(guardian_report.get("ok", false)) and int(((guardian["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 17, "asi: guardian STR 15 -> 17")
	# Прыжок 1→5: ASI применяется один раз (только на 4 уровне).
	var jumper := _clone_hero("h001")
	var jump: Dictionary = _service.apply_xp(jumper, 6500, _catalogs)
	var jump_improvements: Array = jump.get("ability_score_improvements", [])
	_check(jump_improvements.size() == 1 and int((jump_improvements[0] as Dictionary).get("level", 0)) == 4 and int(((jumper["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 17, "asi: jump 1->5 applies ASI once")
	# Потолок 20: 19 + 2 -> 20 (amount 1); 20 -> без изменений.
	var cap_hero := _clone_hero("h001")
	((cap_hero["rpg"] as Dictionary)["ability_scores"] as Dictionary)["STR"] = 19
	var cap_report: Dictionary = _service.apply_xp(cap_hero, 2700, _catalogs)
	var cap_improvements: Array = cap_report.get("ability_score_improvements", [])
	_check(cap_improvements.size() == 1 and int((cap_improvements[0] as Dictionary).get("amount", 0)) == 1, "asi: cap 20 trims amount to 1")
	_check(int(((cap_hero["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 20, "asi: capped score is 20")
	var full_hero := _clone_hero("h001")
	((full_hero["rpg"] as Dictionary)["ability_scores"] as Dictionary)["STR"] = 20
	var full_report: Dictionary = _service.apply_xp(full_hero, 2700, _catalogs)
	var fallback_improvements: Array = full_report.get("ability_score_improvements", [])
	_check(fallback_improvements.size() == 1 and String((fallback_improvements[0] as Dictionary).get("ability_id", "")) == "CON" and int((fallback_improvements[0] as Dictionary).get("score_before", 0)) == 14 and int((fallback_improvements[0] as Dictionary).get("score_after", 0)) == 16, "asi: capped primary falls back to next highest (CON 14 -> 16)")
	_check(int(((full_hero["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 20 and int(((full_hero["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("CON", 0)) == 16, "asi: fallback changes only next highest ability")
	_check(int(full_hero.get("level", 0)) == 4, "asi: fallback hero still reaches level 4")
	# Заклинательная характеристика на 20: приоритет переходит к наибольшей другой.
	var capped_mage := _clone_hero("h003")
	((capped_mage["rpg"] as Dictionary)["ability_scores"] as Dictionary)["INT"] = 20
	var capped_mage_report: Dictionary = _service.apply_xp(capped_mage, 2700, _catalogs)
	var capped_mage_improvements: Array = capped_mage_report.get("ability_score_improvements", [])
	_check(capped_mage_improvements.size() == 1 and String((capped_mage_improvements[0] as Dictionary).get("ability_id", "")) == "DEX" and int((capped_mage_improvements[0] as Dictionary).get("score_after", 0)) == 16, "asi: capped spellcasting falls back to next highest (mage DEX 14 -> 16)")
	_check(int(((capped_mage["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("INT", 0)) == 20 and int(((capped_mage["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("DEX", 0)) == 16, "asi: capped mage INT unchanged, DEX raised")
	# Все характеристики на 20: улучшение не применяется, asi_applied пуст.
	var all_cap := _clone_hero("h001")
	var all_cap_scores: Dictionary = (all_cap["rpg"] as Dictionary)["ability_scores"]
	for ability_id in ["STR", "DEX", "CON", "INT", "WIS", "CHA"]:
		all_cap_scores[ability_id] = 20
	var all_cap_report: Dictionary = _service.apply_xp(all_cap, 2700, _catalogs)
	_check((all_cap_report.get("ability_score_improvements", [1]) as Array).is_empty(), "asi: all abilities at 20 yields no improvement")
	_check(((all_cap_report.get("level_ups", []) as Array)[2] as Dictionary).get("asi_applied", {"x": 1}).is_empty(), "asi: all abilities at 20 level_up asi_applied empty")
	_check((all_cap_report.get("asi_levels", []) as Array) == [4] and int(all_cap.get("level", 0)) == 4, "asi: all cap still reports ASI level and level 4")
	# Несколько ASI за один прыжок (реальная таблица 1–20, ASI на 4 и 8):
	# STR 15→17 на 4 ур., затем 17→19 на 8 ур.; две записи с уровнями 4 и 8.
	var multi_asi := _clone_hero("h001")
	var multi_report: Dictionary = _service.apply_xp(multi_asi, 34000, _catalogs)
	_check(bool(multi_report.get("ok", false)) and int(multi_asi.get("level", 0)) == 8, "asi: jump 1->8 reaches level 8")
	var multi_improvements: Array = multi_report.get("ability_score_improvements", [])
	_check(multi_improvements.size() == 2, "asi: jump 1->8 applies two ASIs")
	if multi_improvements.size() == 2:
		var first_asi: Dictionary = multi_improvements[0]
		var second_asi: Dictionary = multi_improvements[1]
		_check(int(first_asi.get("level", 0)) == 4 and String(first_asi.get("ability_id", "")) == "STR" and int(first_asi.get("score_before", 0)) == 15 and int(first_asi.get("score_after", 0)) == 17, "asi: first ASI at level 4 STR 15 -> 17")
		_check(int(second_asi.get("level", 0)) == 8 and String(second_asi.get("ability_id", "")) == "STR" and int(second_asi.get("score_before", 0)) == 17 and int(second_asi.get("score_after", 0)) == 19, "asi: second ASI at level 8 STR 17 -> 19")
	var multi_level_ups: Array = multi_report.get("level_ups", [])
	_check(multi_level_ups.size() == 7, "asi: jump 1->8 has seven level ups")
	if multi_level_ups.size() == 7:
		_check(int((multi_level_ups[2] as Dictionary).get("level", 0)) == 4 and String(((multi_level_ups[2] as Dictionary).get("asi_applied", {}) as Dictionary).get("ability_id", "")) == "STR" and int(((multi_level_ups[2] as Dictionary).get("asi_applied", {}) as Dictionary).get("score_after", 0)) == 17, "asi: level 4 level_up carries first ASI")
		_check(int((multi_level_ups[6] as Dictionary).get("level", 0)) == 8 and String(((multi_level_ups[6] as Dictionary).get("asi_applied", {}) as Dictionary).get("ability_id", "")) == "STR" and int(((multi_level_ups[6] as Dictionary).get("asi_applied", {}) as Dictionary).get("score_after", 0)) == 19, "asi: level 8 level_up carries second ASI")
		_check(((multi_level_ups[3] as Dictionary).get("asi_applied", {"x": 1}) as Dictionary).is_empty() and ((multi_level_ups[4] as Dictionary).get("asi_applied", {"x": 1}) as Dictionary).is_empty() and ((multi_level_ups[5] as Dictionary).get("asi_applied", {"x": 1}) as Dictionary).is_empty(), "asi: non-ASI levels 5-7 have empty asi_applied")
	_check(int(((multi_asi["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 19, "asi: multi-ASI final STR 19")
	_check((_catalogs["progression"] as Dictionary)["max_level"] == 20, "asi: real catalog max_level 20")
	# Прыжок до 20 уровня: ASI на 4/8/12/16/19, характеристики не выше 20, rpg валиден.
	var top_asi := _clone_hero("h001")
	var top_report: Dictionary = _service.apply_xp(top_asi, 355000, _catalogs)
	_check(bool(top_report.get("ok", false)) and int(top_asi.get("level", 0)) == 20, "asi: jump to level 20 ok")
	_check((top_report.get("asi_levels", []) as Array) == [4, 8, 12, 16, 19], "asi: jump to 20 reports all five ASI levels")
	_check((top_report.get("ability_score_improvements", []) as Array).size() == 5, "asi: jump to 20 applies five ASIs")
	var top_scores: Dictionary = (top_asi["rpg"] as Dictionary)["ability_scores"]
	var top_scores_ok := true
	for ability_id in ["STR", "DEX", "CON", "INT", "WIS", "CHA"]:
		if int(top_scores.get(ability_id, 0)) > 20:
			top_scores_ok = false
	_check(top_scores_ok, "asi: level 20 ability scores capped at 20")
	_check(bool(RpgProfileModel.new().validate(top_asi["rpg"], _catalogs, 20)["ok"]), "asi: level 20 rpg valid")
	# Нет ASI на уровнях 2-3; легаси/невалидный rpg без ASI.
	var low := _clone_hero("h001")
	var low_report: Dictionary = _service.apply_xp(low, 900, _catalogs)
	_check(int(low.get("level", 0)) == 3 and (low_report.get("ability_score_improvements", [1]) as Array).is_empty() and (low_report.get("asi_levels", [1]) as Array).is_empty(), "asi: no ASI before level 4")
	var legacy := _legacy_hero()
	var legacy_report: Dictionary = _service.apply_xp(legacy, 2700, _catalogs)
	_check(int(legacy.get("level", 0)) == 4 and (legacy_report.get("asi_levels", []) as Array) == [4] and (legacy_report.get("ability_score_improvements", [1]) as Array).is_empty() and not legacy.has("rpg"), "asi: legacy hero no ASI applied")
	var bad_rpg := _clone_hero("h001")
	(bad_rpg["rpg"] as Dictionary).erase("race_id")
	var bad_report: Dictionary = _service.apply_xp(bad_rpg, 2700, _catalogs)
	_check((bad_report.get("ability_score_improvements", [1]) as Array).is_empty() and int(bad_rpg.get("level", 0)) == 4, "asi: invalid rpg no ASI applied")
	_check(int(((bad_rpg["rpg"] as Dictionary)["ability_scores"] as Dictionary).get("STR", 0)) == 15, "asi: invalid rpg scores unchanged")
	# Каталоги не мутированы; _fail_result содержит пустой список улучшений.
	var catalogs_before := _snapshot(_catalogs)
	_service.apply_xp(_clone_hero("h001"), 6500, _catalogs)
	_check(_snapshot(_catalogs) == catalogs_before, "asi: catalogs not mutated")
	var fail: Dictionary = _service.apply_xp("bad", 100, _catalogs)
	_check(fail.has("ability_score_improvements") and (fail.get("ability_score_improvements", null) as Array).is_empty(), "asi: fail result has empty improvements")
