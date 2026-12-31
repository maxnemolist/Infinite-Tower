extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgEquipmentService = preload("res://scripts/domain/rpg/rpg_equipment_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _equipment := RpgEquipmentService.new()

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
	print("\nRpgEquipment tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_dice_average()
	_test_equipment_modifiers()
	_test_modifiers_edge_cases()
	_test_battle_equipment_application()
	_test_battle_equipment_rollback_and_forged()
	_test_battle_equipment_with_abilities()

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

func _combat_rules(overrides: Dictionary = {}) -> Dictionary:
	var rules := {
		"turn_interval": 0.85,
		"max_advance_delta": 1.0,
		"max_rounds_per_advance": 4,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 100,
		"enemy_count_max": 1,
		"enemy_hp_base": 1000,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 10,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Манекен"],
		"rpg_abilities_enabled": true,
		"rpg_equipment_enabled": true,
		"rpg_consumables_enabled": false
	}
	for key in overrides.keys():
		rules[key] = overrides[key]
	return rules

func _setup_battle(heroes: Array[Dictionary], rules: Dictionary, seed_value: int, with_catalogs: bool) -> Dictionary:
	var battle = BattleManager.new(seed_value)
	if with_catalogs:
		battle.setup(heroes, 1, rules, _catalogs)
	else:
		battle.setup(heroes, 1, rules)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	return {"battle": battle, "events": events}

func _events_of_type(events: Array, event_type: String) -> Array:
	var result: Array = []
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String((event as Dictionary).get("type", "")) == event_type:
			result.append(event)
	return result

func _test_dice_average() -> void:
	_check(_equipment.dice_average("1d4") == 2, "dice avg: 1d4 = 2")
	_check(_equipment.dice_average("1d6") == 3, "dice avg: 1d6 = 3")
	_check(_equipment.dice_average("1d8") == 4, "dice avg: 1d8 = 4")
	_check(_equipment.dice_average("1d10") == 5, "dice avg: 1d10 = 5")
	_check(_equipment.dice_average("1d12") == 6, "dice avg: 1d12 = 6")
	_check(_equipment.dice_average("2d6") == 7, "dice avg: 2d6 = 7")
	_check(_equipment.dice_average("1d8+2") == 6, "dice avg: 1d8+2 = 6")
	_check(_equipment.dice_average(" 1d6 ") == 3, "dice avg: trimmed")
	_check(_equipment.dice_average("bad") == 0, "dice avg: invalid text -> 0")
	_check(_equipment.dice_average("0d6") == 0, "dice avg: zero dice -> 0")
	_check(_equipment.dice_average("") == 0, "dice avg: empty -> 0")

func _test_equipment_modifiers() -> void:
	var snapshot_catalogs := JSON.stringify(_catalogs)
	var h001 := _clone_hero("h001")
	var h001_snapshot := JSON.stringify(h001)
	var mods: Dictionary = _equipment.equipment_modifiers(h001, _catalogs)
	_check(int(mods.get("attack_bonus", -1)) == 4, "h001: guard blade attack bonus 4")
	_check(int(mods.get("defense_bonus", -1)) == 1, "h001: leather armor defense bonus 1")
	_check(String(mods.get("weapon_id", "")) == "item_guard_blade", "h001: weapon id")
	_check(String(mods.get("weapon_name", "")) == "Клинок стража", "h001: weapon name")
	_check(String(mods.get("weapon_damage_dice", "")) == "1d8", "h001: weapon dice")
	_check(String(mods.get("weapon_damage_type", "")) == "slashing", "h001: weapon damage type")
	_check(String(mods.get("armor_id", "")) == "item_leather_armor", "h001: armor id")
	_check(String(mods.get("armor_name", "")) == "Кожаный доспех", "h001: armor name")
	_check(JSON.stringify(h001) == h001_snapshot, "h001: source hero not mutated")
	_check(JSON.stringify(_catalogs) == snapshot_catalogs, "modifiers: catalogs not mutated")

	var h002_mods: Dictionary = _equipment.equipment_modifiers(_clone_hero("h002"), _catalogs)
	_check(int(h002_mods.get("attack_bonus", -1)) == 3, "h002: shortbow attack bonus 3")
	_check(int(h002_mods.get("defense_bonus", -1)) == 1, "h002: leather defense bonus 1")
	_check(String(h002_mods.get("weapon_damage_dice", "")) == "1d6", "h002: bow dice")
	_check(String(h002_mods.get("weapon_damage_type", "")) == "piercing", "h002: bow damage type")

	var h003_mods: Dictionary = _equipment.equipment_modifiers(_clone_hero("h003"), _catalogs)
	_check(int(h003_mods.get("attack_bonus", -1)) == 0 and String(h003_mods.get("weapon_id", "x")).is_empty(), "h003: no weapon gives zero attack bonus")
	_check(int(h003_mods.get("defense_bonus", -1)) == 1, "h003: leather defense bonus 1")

	var h005_mods: Dictionary = _equipment.equipment_modifiers(_clone_hero("h005"), _catalogs)
	_check(int(h005_mods.get("attack_bonus", -1)) == 4, "h005: blade attack bonus 4")
	_check(int(h005_mods.get("defense_bonus", -1)) == 2, "h005: shield defense bonus 2")
	_check(String(h005_mods.get("armor_id", "")) == "item_guard_shield", "h005: shield in armor slot")

func _test_modifiers_edge_cases() -> void:
	var empty_equipment := _clone_hero("h001")
	empty_equipment["rpg"]["equipment"] = {}
	var empty_mods: Dictionary = _equipment.equipment_modifiers(empty_equipment, _catalogs)
	_check(not empty_mods.is_empty() and int(empty_mods.get("attack_bonus", -1)) == 0 and int(empty_mods.get("defense_bonus", -1)) == 0, "empty equipment: zero modifiers")
	_check(empty_mods.has("weapon_id") and String(empty_mods.get("weapon_id", "x")).is_empty(), "empty equipment: empty weapon id")

	var trinket_only := _clone_hero("h001")
	trinket_only["rpg"]["equipment"] = {"trinket": "item_restoration_draught"}
	var trinket_mods: Dictionary = _equipment.equipment_modifiers(trinket_only, _catalogs)
	_check(int(trinket_mods.get("attack_bonus", -1)) == 0 and int(trinket_mods.get("defense_bonus", -1)) == 0, "trinket only: no combat modifiers in slice")

	var invalid_rpg := _clone_hero("h001")
	invalid_rpg["rpg"].erase("race_id")
	_check(_equipment.equipment_modifiers(invalid_rpg, _catalogs).is_empty(), "invalid rpg: empty modifiers")
	var no_rpg := _clone_hero("h001")
	no_rpg.erase("rpg")
	_check(_equipment.equipment_modifiers(no_rpg, _catalogs).is_empty(), "no rpg: empty modifiers")
	_check(_equipment.equipment_modifiers(_clone_hero("h001"), {}).is_empty(), "empty catalogs: empty modifiers")
	_check(_equipment.equipment_modifiers("hero", _catalogs).is_empty(), "non-dict hero: empty modifiers")
	var wrong_slot := _clone_hero("h001")
	wrong_slot["rpg"]["equipment"]["weapon"] = "item_leather_armor"
	_check(_equipment.equipment_modifiers(wrong_slot, _catalogs).is_empty(), "wrong weapon slot: profile invalid -> empty modifiers")
	var invalid_level := _clone_hero("h001")
	invalid_level["level"] = 0
	_check(_equipment.equipment_modifiers(invalid_level, _catalogs).is_empty(), "invalid hero level: empty modifiers")
	var shield_armor := _clone_hero("h001")
	shield_armor["rpg"]["equipment"]["armor"] = "item_guard_shield"
	var shield_mods: Dictionary = _equipment.equipment_modifiers(shield_armor, _catalogs)
	_check(int(shield_mods.get("defense_bonus", -1)) == 2, "shield in armor slot: defense bonus 2")

func _test_battle_equipment_application() -> void:
	var source_hero := _clone_hero("h001")
	var source_snapshot := JSON.stringify(source_hero)
	var setup_data := _setup_battle([source_hero], _combat_rules(), 5, true)
	var battle = setup_data["battle"]
	var battle_hero: Dictionary = battle.party[0]
	_check(int(battle_hero.get("attack", 0)) == 26, "battle: h001 attack 22 + 4")
	_check(int(battle_hero.get("defense", 0)) == 9, "battle: h001 defense 8 + 1")
	var state: Dictionary = battle_hero.get("rpg_equipment", {})
	_check(int(state.get("attack_bonus", -1)) == 4 and int(state.get("defense_bonus", -1)) == 1, "battle: equipment state attached")
	_check(String(state.get("weapon_id", "")) == "item_guard_blade", "battle: equipment state weapon id")
	_check(JSON.stringify(source_hero) == source_snapshot and not source_hero.has("rpg_equipment"), "battle: source hero unaffected")
	battle.start()
	battle.advance(0.85)
	var hero_attacks := _events_of_type(setup_data["events"], "hero_attack")
	_check(hero_attacks.size() == 1 and int((hero_attacks[0] as Dictionary).get("damage", 0)) == 26, "battle: hero outgoing damage uses equipment bonus")
	_check(int((hero_attacks[0] as Dictionary).get("target_hp", 0)) == 1000 - 26, "battle: enemy hp reduced by equipped damage")
	var enemy_attacks := _events_of_type(setup_data["events"], "enemy_attack")
	_check(enemy_attacks.size() == 1 and int((enemy_attacks[0] as Dictionary).get("damage", 0)) == 1, "battle: enemy damage reduced by armor defense")

	var h005_data := _setup_battle([_clone_hero("h005")], _combat_rules(), 5, true)
	var h005_hero: Dictionary = (h005_data["battle"] as Object).party[0]
	_check(int(h005_hero.get("attack", 0)) == 19 and int(h005_hero.get("defense", 0)) == 15, "battle: h005 blade+shield stats 19/15")
	var h002_data := _setup_battle([_clone_hero("h002")], _combat_rules(), 5, true)
	var h002_hero: Dictionary = (h002_data["battle"] as Object).party[0]
	_check(int(h002_hero.get("attack", 0)) == 30 and int(h002_hero.get("defense", 0)) == 4, "battle: h002 bow+leather stats 30/4")

func _test_battle_equipment_rollback_and_forged() -> void:
	var disabled_data := _setup_battle([_clone_hero("h001")], _combat_rules({"rpg_equipment_enabled": false}), 5, true)
	var disabled_battle = disabled_data["battle"]
	_check(int((disabled_battle.party[0] as Dictionary).get("attack", 0)) == 22 and int((disabled_battle.party[0] as Dictionary).get("defense", 0)) == 8, "rollback: base stats when equipment disabled")
	_check(not (disabled_battle.party[0] as Dictionary).has("rpg_equipment"), "rollback: no equipment state attached")
	disabled_battle.start()
	disabled_battle.advance(0.85)
	var disabled_attacks := _events_of_type(disabled_data["events"], "hero_attack")
	var disabled_enemy_attacks := _events_of_type(disabled_data["events"], "enemy_attack")
	_check(disabled_attacks.size() == 1 and int((disabled_attacks[0] as Dictionary).get("damage", 0)) == 22, "rollback: hero damage 22 without equipment")
	_check(disabled_enemy_attacks.size() == 1 and int((disabled_enemy_attacks[0] as Dictionary).get("damage", 0)) == 2, "rollback: enemy damage 2 without armor")

	var no_catalogs_data := _setup_battle([_clone_hero("h001")], _combat_rules(), 5, false)
	var no_catalogs_battle = no_catalogs_data["battle"]
	_check(int((no_catalogs_battle.party[0] as Dictionary).get("attack", 0)) == 22 and int((no_catalogs_battle.party[0] as Dictionary).get("defense", 0)) == 8, "no catalogs: base stats")
	_check(not (no_catalogs_battle.party[0] as Dictionary).has("rpg_equipment"), "no catalogs: no equipment state")

	var forged := _clone_hero("h001")
	forged["rpg_equipment"] = {"attack_bonus": 999, "defense_bonus": 999, "weapon_id": "fake", "armor_id": "fake"}
	var forged_data := _setup_battle([forged], _combat_rules(), 5, true)
	var forged_hero: Dictionary = (forged_data["battle"] as Object).party[0]
	_check(int(forged_hero.get("attack", 0)) == 26 and int(forged_hero.get("defense", 0)) == 9, "forged: state replaced by catalog values")
	var forged_state: Dictionary = forged_hero.get("rpg_equipment", {})
	_check(int(forged_state.get("attack_bonus", -1)) == 4 and String(forged_state.get("weapon_id", "")) == "item_guard_blade", "forged: catalog weapon state")
	forged["rpg_equipment"] = {"attack_bonus": 999, "defense_bonus": 999}
	var forged_disabled_data := _setup_battle([forged], _combat_rules({"rpg_equipment_enabled": false}), 5, true)
	var forged_disabled_hero: Dictionary = (forged_disabled_data["battle"] as Object).party[0]
	_check(int(forged_disabled_hero.get("attack", 0)) == 22 and int(forged_disabled_hero.get("defense", 0)) == 8, "forged disabled: stats unchanged")
	_check(not forged_disabled_hero.has("rpg_equipment"), "forged disabled: state cleared")

	var broken_hero := _clone_hero("h001")
	broken_hero["rpg"].erase("race_id")
	broken_hero["rpg_equipment"] = {"attack_bonus": 999, "defense_bonus": 999}
	var broken_data := _setup_battle([broken_hero], _combat_rules(), 5, true)
	var broken_battle_hero: Dictionary = (broken_data["battle"] as Object).party[0]
	_check(int(broken_battle_hero.get("attack", 0)) == 22 and int(broken_battle_hero.get("defense", 0)) == 8, "invalid rpg: base stats")
	_check(not broken_battle_hero.has("rpg_equipment"), "invalid rpg: no equipment state")

	var empty_hero := _clone_hero("h001")
	empty_hero["rpg"]["equipment"] = {}
	var empty_data := _setup_battle([empty_hero], _combat_rules(), 5, true)
	var empty_battle_hero: Dictionary = (empty_data["battle"] as Object).party[0]
	_check(int(empty_battle_hero.get("attack", 0)) == 22 and int(empty_battle_hero.get("defense", 0)) == 8, "empty equipment: base stats")
	_check(not empty_battle_hero.has("rpg_equipment"), "empty equipment: no equipment state attached")

	var trinket_hero := _clone_hero("h001")
	trinket_hero["rpg"]["equipment"] = {"trinket": "item_scout_lantern"}
	var trinket_data := _setup_battle([trinket_hero], _combat_rules(), 5, true)
	var trinket_battle_hero: Dictionary = (trinket_data["battle"] as Object).party[0]
	_check(int(trinket_battle_hero.get("attack", 0)) == 22 and int(trinket_battle_hero.get("defense", 0)) == 8, "trinket only: base stats")
	_check(not trinket_battle_hero.has("rpg_equipment"), "trinket only: no equipment state attached")

func _test_battle_equipment_with_abilities() -> void:
	var hero := _clone_hero("h001")
	hero["hp"] = 20
	hero["max_hp"] = 145
	hero["alive"] = true
	var setup_data := _setup_battle([hero], _combat_rules(), 7, true)
	var battle = setup_data["battle"]
	battle.start()
	battle.advance(0.85)
	var ability_events := _events_of_type(setup_data["events"], "ability_used")
	_check(ability_events.size() == 1 and String((ability_events[0] as Dictionary).get("ability_id", "")) == "ability_second_wind", "abilities+equipment: second wind still triggers")
	var attacks := _events_of_type(setup_data["events"], "hero_attack")
	_check(attacks.size() == 1 and int((attacks[0] as Dictionary).get("damage", 0)) == 26, "abilities+equipment: attack uses equipment bonus")
	_check(int((battle.party[0] as Dictionary).get("attack", 0)) == 26, "abilities+equipment: stats preserved")
	_check((battle.party[0] as Dictionary).has("rpg_abilities") and (battle.party[0] as Dictionary).has("rpg_equipment"), "abilities+equipment: both states present")
