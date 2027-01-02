extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgCombatService = preload("res://scripts/domain/rpg/rpg_combat_service.gd")
const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _combat := RpgCombatService.new()
var _decision := CharacterDecisionService.new()
var _formatter := EventLogFormatter.new()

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
	print("\nRpgCombat tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_ability_state()
	_test_dice_rolling()
	_test_decision_ability()
	_test_battle_second_wind()
	_test_battle_action_surge_and_rollback()
	_test_formatter_ability_used()
	_test_no_ability_heroes_and_invalid_rpg()
	_test_second_wind_cap_at_max_hp()
	_test_action_surge_focus_order()
	_test_action_surge_kills_last_enemy()
	_test_battle_healing_abilities()
	_test_passive_abilities()
	_test_consumables()
	_test_consumable_usage()
	_test_critical_hits()
	_test_spells()
	_test_warding_veil()
	_test_arcane_recovery()
	_test_forged_rpg_abilities_rejected()
	_test_attack_rolls()
	_test_attack_rolls_interactions()
	_test_conditions()
	_test_saving_throws()
	_test_orders_healing_thresholds()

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

func _warrior(level: int = 1) -> Dictionary:
	var hero := _clone_hero("h001")
	if level >= 2:
		var progression = RpgProgressionService.new()
		var report: Dictionary = progression.apply_xp(hero, 300, _catalogs)
		if not bool(report.get("ok", false)):
			_failed += 1
			printerr("FAIL: test setup unable to level warrior: %s" % String(report.get("error", "")))
	return hero

func _hero_at_level(hero_id: String, xp_amount: int) -> Dictionary:
	var hero := _clone_hero(hero_id)
	var progression = RpgProgressionService.new()
	var report: Dictionary = progression.apply_xp(hero, xp_amount, _catalogs)
	if not bool(report.get("ok", false)):
		_failed += 1
		printerr("FAIL: test setup unable to level %s: %s" % [hero_id, String(report.get("error", ""))])
	return hero

func _forged_passives() -> Dictionary:
	return {
		"ability_colossus_slayer": {
			"id": "ability_colossus_slayer",
			"name": "Подделка",
			"activation": "passive",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "damage_bonus", "value": "99d99"}]
		},
		"ability_extra_attack": {
			"id": "ability_extra_attack",
			"name": "Подделка",
			"activation": "passive",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "extra_attack", "amount": 99}]
		},
		"ability_hearth_ward": {
			"id": "ability_hearth_ward",
			"name": "Подделка",
			"activation": "passive",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "heal_bonus", "amount": 99}]
		},
		"ability_improved_critical": {
			"id": "ability_improved_critical",
			"name": "Подделка",
			"activation": "passive",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "critical_range", "amount": 2}]
		}
	}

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
		"enemy_attack_base": 0,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 0,
		"enemy_defense_per_floor": 0,
		"enemy_names": ["Манекен"],
		"rpg_abilities_enabled": true,
		"rpg_equipment_enabled": false,
		"rpg_consumables_enabled": false,
		"rpg_critical_enabled": false,
		"rpg_spells_enabled": false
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

func _test_ability_state() -> void:
	var state: Dictionary = _combat.ability_state(_warrior(1), _catalogs)
	_check(state.size() == 1 and state.has("ability_second_wind"), "state: level 1 warrior has second wind only")
	if state.has("ability_second_wind"):
		var second_wind: Dictionary = state["ability_second_wind"]
		_check(String(second_wind.get("id", "")) == "ability_second_wind", "state: second wind id")
		_check(String(second_wind.get("name", "")) == "Второе дыхание", "state: second wind name")
		_check(int(second_wind.get("uses_per_rest", 0)) == 2 and int(second_wind.get("uses_remaining", 0)) == 2, "state: second wind uses 2")
		_check(String(second_wind.get("activation", "")) == "bonus_action", "state: second wind activation copied")
		_check((second_wind.get("effects", []) as Array).size() >= 1, "state: second wind effects copied")
	var level_two_state: Dictionary = _combat.ability_state(_warrior(2), _catalogs)
	_check(level_two_state.size() == 2 and level_two_state.has("ability_second_wind") and level_two_state.has("ability_action_surge"), "state: level 2 warrior has both abilities")
	if level_two_state.has("ability_action_surge"):
		var action_surge: Dictionary = level_two_state["ability_action_surge"]
		_check(String(action_surge.get("name", "")) == "Рывок действия", "state: action surge name")
		_check(int(action_surge.get("uses_per_rest", 0)) == 1 and int(action_surge.get("uses_remaining", 0)) == 1, "state: action surge uses 1")
		_check(String(action_surge.get("activation", "")) == "free", "state: action surge activation copied")
	_check(_combat.ability_state(_clone_hero("h002"), _catalogs).is_empty(), "state: archer has no supported abilities")
	var support_state: Dictionary = _combat.ability_state(_clone_hero("h004"), _catalogs)
	_check(support_state.size() == 1 and support_state.has("ability_mending_prayer"), "state: support has mending prayer")
	if support_state.has("ability_mending_prayer"):
		var mending: Dictionary = support_state["ability_mending_prayer"]
		_check(String(mending.get("name", "")) == "Молитва восстановления", "state: mending prayer name")
		_check(int(mending.get("uses_per_rest", 0)) == 2 and int(mending.get("uses_remaining", 0)) == 2, "state: mending prayer uses 2")
		_check(String(mending.get("activation", "")) == "action", "state: mending prayer activation copied")
		_check((mending.get("effects", []) as Array).size() == 1, "state: mending prayer effects copied")
	var guardian_state: Dictionary = _combat.ability_state(_clone_hero("h005"), _catalogs)
	_check(guardian_state.size() == 1 and guardian_state.has("ability_lay_on_hands"), "state: guardian has lay on hands")
	if guardian_state.has("ability_lay_on_hands"):
		var lay_on_hands: Dictionary = guardian_state["ability_lay_on_hands"]
		_check(String(lay_on_hands.get("name", "")) == "Возложение рук", "state: lay on hands name")
		_check(int(lay_on_hands.get("uses_per_rest", 0)) == 1 and int(lay_on_hands.get("uses_remaining", 0)) == 1, "state: lay on hands uses 1")
		_check(String(lay_on_hands.get("activation", "")) == "action", "state: lay on hands activation copied")
	var mage_abilities: Dictionary = _combat.ability_state(_clone_hero("h003"), _catalogs)
	_check(mage_abilities.size() == 1 and mage_abilities.has("ability_arcane_recovery"), "state: mage has arcane recovery only")
	if mage_abilities.has("ability_arcane_recovery"):
		var arcane: Dictionary = mage_abilities["ability_arcane_recovery"]
		_check(String(arcane.get("name", "")) == "Магическое восстановление" and String(arcane.get("activation", "")) == "rest", "state: arcane recovery name and rest activation")
		_check(int(arcane.get("uses_per_rest", 0)) == 1 and int(arcane.get("uses_remaining", 0)) == 1, "state: arcane recovery uses 1")
	_check(_combat.ability_state(_clone_hero("h002"), _catalogs).is_empty(), "state: archer unsupported abilities empty")
	var bad_effects_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_effects_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_mending_prayer":
			(entry as Dictionary)["effects"] = null
	_check(_combat.ability_state(_clone_hero("h004"), bad_effects_catalogs).is_empty(), "state: non-array effects skipped safely")
	var bad_effects_int: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_effects_int["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_lay_on_hands":
			(entry as Dictionary)["effects"] = 5
	_check(_combat.ability_state(_clone_hero("h005"), bad_effects_int).is_empty(), "state: numeric effects skipped safely")
	_check(_combat.ability_state({}, _catalogs).is_empty(), "state: non-dict hero empty")
	var no_rpg := _clone_hero("h001")
	no_rpg.erase("rpg")
	_check(_combat.ability_state(no_rpg, _catalogs).is_empty(), "state: hero without rpg empty")
	var broken_rpg := _clone_hero("h001")
	(broken_rpg["rpg"] as Dictionary).erase("race_id")
	_check(_combat.ability_state(broken_rpg, _catalogs).is_empty(), "state: invalid rpg empty")
	_check(_combat.ability_state(_warrior(1), {}).is_empty(), "state: empty catalogs empty")
	var wrong_level := _clone_hero("h001")
	(wrong_level["rpg"] as Dictionary)["abilities"] = ["ability_second_wind", "ability_action_surge"]
	_check(_combat.ability_state(wrong_level, _catalogs).is_empty(), "state: ability above level invalidates rpg")
	var state_snapshot := JSON.stringify(state)
	_check(JSON.stringify(state) == state_snapshot and _combat.ability_state(_warrior(1), _catalogs).size() == 1, "state: independent per call")

func _test_dice_rolling() -> void:
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 42
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 42
	var first_rolls := [_combat.roll_dice("1d10", rng_a), _combat.roll_dice("1d10", rng_a), _combat.roll_dice("2d4+2", rng_a)]
	var second_rolls := [_combat.roll_dice("1d10", rng_b), _combat.roll_dice("1d10", rng_b), _combat.roll_dice("2d4+2", rng_b)]
	_check(first_rolls == second_rolls, "dice: same seed gives same sequence")
	_check(int(first_rolls[0]) >= 1 and int(first_rolls[0]) <= 10, "dice: 1d10 range")
	_check(int(first_rolls[1]) >= 1 and int(first_rolls[1]) <= 10, "dice: second 1d10 range")
	_check(int(first_rolls[2]) >= 4 and int(first_rolls[2]) <= 10, "dice: 2d4+2 range")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_check(_combat.roll_dice("bad", rng) == 0, "dice: invalid expression -> 0")
	_check(_combat.roll_dice("0d6", rng) == 0, "dice: zero dice -> 0")
	_check(_combat.roll_dice("1d6-bad", rng) == 0, "dice: bad modifier -> 0")
	_check(_combat.roll_dice("1d6", null) == 0, "dice: null rng -> 0")
	var entry := {"effects": [{"type": "heal", "value": "1d10"}]}
	var heal_a: int = _combat.heal_roll(entry, rng_a)
	var heal_b: int = _combat.heal_roll(entry, rng_b)
	_check(heal_a == heal_b and heal_a >= 1 and heal_a <= 10, "heal roll: deterministic in range")
	_check(_combat.heal_roll({"effects": [{"type": "defense_bonus", "amount": 1}]}, rng) == 0, "heal roll: no heal effect -> 0")
	_check(_combat.heal_roll({"effects": [{"type": "heal", "value": "bad"}]}, rng) == 0, "heal roll: bad dice -> 0")
	_check(_combat.heal_roll({"effects": "bad"}, rng) == 0, "heal roll: bad effects -> 0")

func _test_decision_ability() -> void:
	var actor := _warrior(1)
	actor["hp"] = 70
	actor["max_hp"] = 145
	actor["alive"] = true
	var enemies: Array[Dictionary] = [{"id": "e0", "name": "Манекен", "hp": 50, "max_hp": 50, "attack": 5, "defense": 0, "alive": true}]
	var state: Dictionary = _combat.ability_state(actor, _catalogs)
	var state_snapshot := JSON.stringify(state)
	var choices: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": state})
	_check(String(choices.get("action", "")) == "ability" and String(choices.get("ability_id", "")) == "ability_second_wind", "decision: low hp chooses second wind")
	_check(String(choices.get("reason", "")) == "wounded_self", "decision: second wind reason")
	_check(String(choices.get("ability_name", "")) == "Второе дыхание", "decision: second wind name")
	_check(String(choices.get("explanation", "")) == "Здоровье 48% не выше порога 50%.", "decision: second wind explanation")
	_check(float(choices.get("score", 0.0)) == 100.0, "decision: second wind score")
	_check(JSON.stringify(state) == state_snapshot, "decision: state not mutated")
	_check(int(actor["hp"]) == 70, "decision: actor hp not mutated")

	actor["hp"] = 73
	_check(String(_decision.choose_rpg_ability(actor, [], enemies, {"abilities": state}).get("action", "")) == "none", "decision: above half hp does nothing")
	actor["hp"] = 72
	_check(String(_decision.choose_rpg_ability(actor, [], enemies, {"abilities": state}).get("ability_id", "")) == "ability_second_wind", "decision: exact half threshold triggers")
	actor["hp"] = 73
	var overridden: Dictionary = _decision.choose_rpg_ability(actor, [], enemies, {"abilities": state, "second_wind_threshold": 0.9})
	_check(String(overridden.get("ability_id", "")) == "ability_second_wind", "decision: threshold override triggers")
	_check(String(overridden.get("explanation", "")) == "Здоровье 50% не выше порога 90%.", "decision: explanation reflects overridden threshold")

	var level_two := _warrior(2)
	level_two["hp"] = 145
	level_two["max_hp"] = 145
	level_two["alive"] = true
	var both_state: Dictionary = _combat.ability_state(level_two, _catalogs)
	var surge_choice: Dictionary = _decision.choose_rpg_ability(level_two, [], enemies, {"abilities": both_state})
	_check(String(surge_choice.get("action", "")) == "ability" and String(surge_choice.get("ability_id", "")) == "ability_action_surge", "decision: full hp chooses action surge")
	_check(String(surge_choice.get("reason", "")) == "press_advantage", "decision: action surge reason")
	_check(String(surge_choice.get("ability_name", "")) == "Рывок действия", "decision: action surge name")
	_check(String(surge_choice.get("explanation", "")) == "Есть живые противники и запас сил — дополнительная атака.", "decision: action surge explanation")
	level_two["hp"] = 50
	var priority_choice: Dictionary = _decision.choose_rpg_ability(level_two, [], enemies, {"abilities": both_state})
	_check(String(priority_choice.get("ability_id", "")) == "ability_second_wind", "decision: second wind has priority when wounded")

	var spent_state: Dictionary = both_state.duplicate(true)
	spent_state["ability_second_wind"]["uses_remaining"] = 0
	spent_state["ability_action_surge"]["uses_remaining"] = 0
	_check(String(_decision.choose_rpg_ability(level_two, [], enemies, {"abilities": spent_state}).get("action", "")) == "none", "decision: spent abilities do nothing")
	var only_second_spent: Dictionary = state.duplicate(true)
	only_second_spent["ability_second_wind"]["uses_remaining"] = 0
	_check(String(_decision.choose_rpg_ability(actor, [], enemies, {"abilities": only_second_spent}).get("action", "")) == "none", "decision: spent second wind does nothing")

	var dead_actor := actor.duplicate(true)
	dead_actor["alive"] = false
	_check(String(_decision.choose_rpg_ability(dead_actor, [], enemies, {"abilities": state}).get("action", "")) == "none", "decision: dead actor does nothing")
	var zero_hp_actor := actor.duplicate(true)
	zero_hp_actor["hp"] = 0
	_check(String(_decision.choose_rpg_ability(zero_hp_actor, [], enemies, {"abilities": state}).get("action", "")) == "none", "decision: zero hp actor does nothing")
	_check(String(_decision.choose_rpg_ability(actor, [], [], {"abilities": state}).get("action", "")) == "none", "decision: no enemies does nothing")
	var dead_enemies: Array[Dictionary] = [{"id": "e0", "hp": 0, "alive": false}]
	_check(String(_decision.choose_rpg_ability(actor, [], dead_enemies, {"abilities": state}).get("action", "")) == "none", "decision: dead enemies does nothing")
	_check(String(_decision.choose_rpg_ability(actor, [], enemies, {}).get("action", "")) == "none", "decision: no abilities does nothing")
	var empty := _decision.choose_rpg_ability(actor, [], enemies, {"abilities": {}})
	_check(String(empty.get("reason", "")) == "no_ability" and String(empty.get("ability_id", "")).is_empty(), "decision: empty result shape")

	var support := _clone_hero("h004")
	support["hp"] = 50
	support["max_hp"] = 105
	support["alive"] = true
	var support_state: Dictionary = _combat.ability_state(support, _catalogs)
	var support_snapshot := JSON.stringify(support_state)
	var support_choice: Dictionary = _decision.choose_rpg_ability(support, [], enemies, {"abilities": support_state})
	_check(String(support_choice.get("action", "")) == "ability" and String(support_choice.get("ability_id", "")) == "ability_mending_prayer", "decision: support heals when wounded")
	_check(String(support_choice.get("reason", "")) == "wounded_self" and String(support_choice.get("ability_name", "")) == "Молитва восстановления", "decision: mending prayer reason and name")
	_check(String(support_choice.get("explanation", "")) == "Здоровье 48% не выше порога 50%.", "decision: mending prayer explanation")
	_check(float(support_choice.get("score", 0.0)) == 100.0, "decision: mending prayer score")
	_check(JSON.stringify(support_state) == support_snapshot and int(support["hp"]) == 50, "decision: mending prayer keeps state and actor")
	support["hp"] = 53
	_check(String(_decision.choose_rpg_ability(support, [], enemies, {"abilities": support_state}).get("action", "")) == "none", "decision: support above heal threshold does nothing")
	var boundary_support := support.duplicate(true)
	boundary_support["hp"] = 50
	boundary_support["max_hp"] = 100
	_check(String(_decision.choose_rpg_ability(boundary_support, [], enemies, {"abilities": support_state}).get("ability_id", "")) == "ability_mending_prayer", "decision: exact heal threshold triggers")
	var support_override: Dictionary = _decision.choose_rpg_ability(support, [], enemies, {"abilities": support_state, "heal_threshold": 0.8})
	_check(String(support_override.get("ability_id", "")) == "ability_mending_prayer", "decision: heal threshold override triggers")
	_check(String(support_override.get("explanation", "")) == "Здоровье 50% не выше порога 80%.", "decision: heal explanation reflects overridden threshold")
	var spent_mending: Dictionary = support_state.duplicate(true)
	spent_mending["ability_mending_prayer"]["uses_remaining"] = 0
	_check(String(_decision.choose_rpg_ability(support, [], enemies, {"abilities": spent_mending}).get("action", "")) == "none", "decision: spent mending prayer does nothing")

	var guardian := _clone_hero("h005")
	guardian["hp"] = 90
	guardian["max_hp"] = 190
	guardian["alive"] = true
	var guardian_state: Dictionary = _combat.ability_state(guardian, _catalogs)
	var guardian_choice: Dictionary = _decision.choose_rpg_ability(guardian, [], enemies, {"abilities": guardian_state})
	_check(String(guardian_choice.get("action", "")) == "ability" and String(guardian_choice.get("ability_id", "")) == "ability_lay_on_hands", "decision: guardian heals when wounded")
	_check(String(guardian_choice.get("ability_name", "")) == "Возложение рук", "decision: lay on hands name")
	_check(String(guardian_choice.get("explanation", "")) == "Здоровье 47% не выше порога 50%.", "decision: lay on hands explanation")
	guardian["hp"] = 96
	_check(String(_decision.choose_rpg_ability(guardian, [], enemies, {"abilities": guardian_state}).get("action", "")) == "none", "decision: guardian above heal threshold does nothing")
	_check(String(_decision.choose_rpg_ability(guardian, [], [], {"abilities": guardian_state}).get("action", "")) == "none", "decision: no enemies blocks heals")

func _test_battle_second_wind() -> void:
	var source_hero := _warrior(1)
	source_hero["hp"] = 20
	source_hero["max_hp"] = 145
	source_hero["alive"] = true
	var setup_data := _setup_battle([source_hero], _combat_rules(), 7, true)
	var battle = setup_data["battle"]
	var events: Array = setup_data["events"]
	battle.start()
	battle.advance(0.85)
	var ability_events := _events_of_type(events, "ability_used")
	_check(ability_events.size() == 1, "battle second wind: one ability event in round 1")
	var party_hero: Dictionary = battle.party[0]
	if ability_events.size() == 1:
		var event: Dictionary = ability_events[0]
		_check(String(event.get("ability_id", "")) == "ability_second_wind", "battle second wind: event ability id")
		_check(String(event.get("ability_name", "")) == "Второе дыхание", "battle second wind: event name")
		_check(String(event.get("actor", "")) == "Рейн", "battle second wind: event actor")
		var heal_value := int(event.get("heal", 0))
		_check(heal_value >= 1 and heal_value <= 10, "battle second wind: heal in 1d10 range")
		_check(int(event.get("hp", -1)) == 20 + heal_value, "battle second wind: hp after heal")
		_check(int(event.get("uses_remaining", -1)) == 1, "battle second wind: uses remaining 1")
		_check(not String(event.get("explanation", "")).is_empty(), "battle second wind: explanation present")
		_check(int(party_hero.get("hp", -1)) == 20 + heal_value - 1, "battle second wind: hero hp healed then enemy hit 1")
		_check(_events_of_type(events, "hero_attack").size() == 1, "battle second wind: hero still attacks in same round")
		_check(int(party_hero["rpg_abilities"]["ability_second_wind"]["uses_remaining"]) == 1, "battle second wind: state uses 1")
		_check(int(source_hero.get("hp", -1)) == 20 and not source_hero.has("rpg_abilities"), "battle second wind: source hero unaffected")
	battle.advance(0.85)
	ability_events = _events_of_type(events, "ability_used")
	_check(ability_events.size() == 2, "battle second wind: second use in round 2")
	if ability_events.size() == 2:
		_check(int((ability_events[1] as Dictionary).get("uses_remaining", -1)) == 0, "battle second wind: uses depleted to 0")
	battle.advance(0.85)
	_check(_events_of_type(events, "ability_used").size() == 2, "battle second wind: no third use")
	_check(_events_of_type(events, "hero_attack").size() == 3, "battle second wind: one attack per round")

	# Determinism: same seed + fresh copies produce identical events.
	var source_a := _warrior(1)
	source_a["hp"] = 20
	source_a["max_hp"] = 145
	var source_b := _warrior(1)
	source_b["hp"] = 20
	source_b["max_hp"] = 145
	var run_a := _setup_battle([source_a], _combat_rules(), 7, true)
	var run_b := _setup_battle([source_b], _combat_rules(), 7, true)
	(run_a["battle"] as Object).start()
	(run_b["battle"] as Object).start()
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(run_a["events"]) == JSON.stringify(run_b["events"]), "battle second wind: deterministic events")

func _test_battle_action_surge_and_rollback() -> void:
	var source_hero := _warrior(2)
	var setup_data := _setup_battle([source_hero], _combat_rules(), 11, true)
	var battle = setup_data["battle"]
	var events: Array = setup_data["events"]
	battle.start()
	battle.advance(0.85)
	var ability_events := _events_of_type(events, "ability_used")
	_check(ability_events.size() == 1, "battle surge: one ability event in round 1")
	if ability_events.size() == 1:
		var event: Dictionary = ability_events[0]
		_check(String(event.get("ability_id", "")) == "ability_action_surge", "battle surge: ability id")
		_check(String(event.get("ability_name", "")) == "Рывок действия", "battle surge: ability name")
		_check(int(event.get("heal", -1)) == 0, "battle surge: no heal")
		_check(event.has("hp") and int(event.get("hp", -1)) == 151, "battle surge: event includes current hp")
		_check(int(event.get("uses_remaining", -1)) == 0, "battle surge: uses depleted")
		_check(not String(event.get("explanation", "")).is_empty(), "battle surge: explanation present")
	_check(_events_of_type(events, "hero_attack").size() == 2, "battle surge: extra attack in round 1")
	_check(int(battle.party[0]["rpg_abilities"]["ability_action_surge"]["uses_remaining"]) == 0, "battle surge: state uses 0")
	_check(int(battle.party[0]["rpg_abilities"]["ability_second_wind"]["uses_remaining"]) == 2, "battle surge: second wind untouched at full hp")
	var hero_events_round_one: Array = []
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String((event as Dictionary).get("type", "")) in ["ability_used", "hero_attack"]:
			hero_events_round_one.append(String((event as Dictionary).get("type", "")))
	_check(hero_events_round_one == ["ability_used", "hero_attack", "hero_attack"], "battle surge: ability resolves before extra and normal attacks")
	battle.advance(0.85)
	_check(_events_of_type(events, "ability_used").size() == 1, "battle surge: no second use")
	_check(_events_of_type(events, "hero_attack").size() == 3, "battle surge: normal attacks resume next round")

	# Rollback via rules.
	var rollback_source := _warrior(2)
	var rollback_data := _setup_battle([rollback_source], _combat_rules({"rpg_abilities_enabled": false}), 11, true)
	var rollback_battle = rollback_data["battle"]
	var rollback_events: Array = rollback_data["events"]
	rollback_battle.start()
	rollback_battle.advance(0.85)
	_check(_events_of_type(rollback_events, "ability_used").is_empty(), "battle rollback: no ability events")
	_check(_events_of_type(rollback_events, "hero_attack").size() == 1, "battle rollback: one attack per round")
	_check(not (rollback_battle.party[0] as Dictionary).has("rpg_abilities"), "battle rollback: no ability state attached")

	# Without catalogs old behavior is preserved.
	var no_catalogs_source := _warrior(2)
	var no_catalogs_data := _setup_battle([no_catalogs_source], _combat_rules(), 11, false)
	var no_catalogs_battle = no_catalogs_data["battle"]
	no_catalogs_battle.start()
	no_catalogs_battle.advance(0.85)
	_check(_events_of_type(no_catalogs_data["events"], "ability_used").is_empty(), "battle no catalogs: no abilities")
	_check(_events_of_type(no_catalogs_data["events"], "hero_attack").size() == 1, "battle no catalogs: one attack")
	_check(not (no_catalogs_battle.party[0] as Dictionary).has("rpg_abilities"), "battle no catalogs: no ability state")

func _test_formatter_ability_used() -> void:
	var heal_line: String = _formatter.format_battle_event({
		"type": "ability_used",
		"actor": "Рейн",
		"ability_name": "Второе дыхание",
		"heal": 7,
		"explanation": "Здоровье ниже половины — применяет «Второе дыхание»."
	})
	_check(heal_line.contains("Рейн") and heal_line.contains("Второе дыхание"), "formatter: ability actor and name")
	_check(heal_line.contains("Восстановлено HP: 7"), "formatter: heal amount")
	_check(heal_line.contains("Здоровье ниже половины"), "formatter: explanation")
	var surge_line: String = _formatter.format_battle_event({
		"type": "ability_used",
		"actor": "Рейн",
		"ability_name": "Рывок действия",
		"heal": 0,
		"explanation": "Есть противники — применяет «Рывок действия»."
	})
	_check(surge_line.contains("Рывок действия") and not surge_line.contains("Восстановлено HP"), "formatter: action surge without heal text")
	var fallback_line: String = _formatter.format_battle_event({"type": "ability_used", "heal": 0})
	_check(fallback_line.contains("Герой") and fallback_line.contains("Способность"), "formatter: fallback actor and ability")

func _test_no_ability_heroes_and_invalid_rpg() -> void:
	var archer := _clone_hero("h002")
	var archer_data := _setup_battle([archer], _combat_rules(), 5, true)
	(archer_data["battle"] as Object).start()
	(archer_data["battle"] as Object).advance(0.85)
	_check(_events_of_type(archer_data["events"], "ability_used").is_empty(), "no abilities: archer has no ability events")
	_check(not ((archer_data["battle"] as Object).party[0] as Dictionary).has("rpg_abilities"), "no abilities: archer has no ability state")

	var invalid_hero := _warrior(1)
	(invalid_hero["rpg"] as Dictionary).erase("background_id")
	invalid_hero["hp"] = 20
	invalid_hero["max_hp"] = 145
	var invalid_data := _setup_battle([invalid_hero], _combat_rules(), 5, true)
	(invalid_data["battle"] as Object).start()
	(invalid_data["battle"] as Object).advance(0.85)
	_check(_events_of_type(invalid_data["events"], "ability_used").is_empty(), "no abilities: invalid rpg has no ability events")
	_check(_events_of_type(invalid_data["events"], "hero_attack").size() == 1, "no abilities: invalid rpg still attacks")
	_check(not ((invalid_data["battle"] as Object).party[0] as Dictionary).has("rpg_abilities"), "no abilities: invalid rpg has no ability state")

	var full_hp_warrior := _warrior(1)
	full_hp_warrior["hp"] = 145
	full_hp_warrior["max_hp"] = 145
	var full_data := _setup_battle([full_hp_warrior], _combat_rules(), 5, true)
	(full_data["battle"] as Object).start()
	(full_data["battle"] as Object).advance(0.85)
	_check(_events_of_type(full_data["events"], "ability_used").is_empty(), "no abilities: full hp level 1 warrior does not heal")

func _forged_abilities() -> Dictionary:
	return {
		"ability_second_wind": {
			"id": "ability_second_wind",
			"name": "Подделка",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "heal", "value": "1d10"}]
		},
		"ability_action_surge": {
			"id": "ability_action_surge",
			"name": "Подделка",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": []
		}
	}

func _test_second_wind_cap_at_max_hp() -> void:
	var chosen_seed := 1
	for candidate in range(1, 200):
		var rng := RandomNumberGenerator.new()
		rng.seed = candidate
		if _combat.roll_dice("1d10", rng) >= 5:
			chosen_seed = candidate
			break
	var hero := _warrior(1)
	hero["hp"] = 5
	hero["max_hp"] = 10
	hero["alive"] = true
	var setup_data := _setup_battle([hero], _combat_rules(), chosen_seed, true)
	var battle = setup_data["battle"]
	battle.start()
	battle.advance(0.85)
	var ability_events := _events_of_type(setup_data["events"], "ability_used")
	_check(ability_events.size() == 1, "cap: second wind used once")
	if ability_events.size() == 1:
		var event: Dictionary = ability_events[0]
		_check(int(event.get("hp", -1)) == 10, "cap: hp capped at max_hp")
		_check(int(event.get("heal", -1)) == 5, "cap: reported heal is actual restored hp")
		_check(int(event.get("uses_remaining", -1)) == 1, "cap: use consumed")
	_check(int((battle.party[0] as Dictionary).get("hp", -1)) == 9, "cap: enemy hits 1 after capped heal")

func _test_action_surge_focus_order() -> void:
	# Make e0 a full-hp enemy and e1 a nearly dead enemy so the default decision
	# prefers e1 (finish target), while focus order must force both attacks onto e0.
	var rules := _combat_rules({
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 100,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": -90
	})
	var baseline_data := _setup_battle([_warrior(2)], rules, 13, true)
	var baseline_battle = baseline_data["battle"]
	baseline_battle.start()
	baseline_battle.advance(0.85)
	var baseline_attacks := _events_of_type(baseline_data["events"], "hero_attack")
	_check(baseline_attacks.size() == 2 and String((baseline_attacks[0] as Dictionary).get("target_id", "")) == "e1", "surge focus baseline: without order extra attack finishes e1 first")

	var setup_data := _setup_battle([_warrior(2)], rules, 13, true)
	var battle = setup_data["battle"]
	battle.start()
	battle.issue_focus_order()
	battle.advance(0.85)
	var attacks := _events_of_type(setup_data["events"], "hero_attack")
	_check(attacks.size() == 2, "surge focus: extra and normal attacks")
	var all_on_focus := true
	for event in attacks:
		if String((event as Dictionary).get("target_id", "")) != "e0":
			all_on_focus = false
	_check(all_on_focus, "surge focus: both attacks follow focus order target")
	_check(_events_of_type(setup_data["events"], "ability_used").size() == 1, "surge focus: ability used once")

func _test_action_surge_kills_last_enemy() -> void:
	var hero := _warrior(2)
	var rules := _combat_rules({
		"enemy_hp_base": 1,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0
	})
	var setup_data := _setup_battle([hero], rules, 17, true)
	var battle = setup_data["battle"]
	var finish_results: Array = []
	battle.battle_finished.connect(func(victory: bool) -> void:
		finish_results.append(victory)
	)
	battle.start()
	battle.advance(0.85)
	_check(_events_of_type(setup_data["events"], "ability_used").size() == 1, "surge kill: ability triggered before attacks")
	_check(_events_of_type(setup_data["events"], "hero_attack").size() == 1, "surge kill: normal attack skipped after extra killed last enemy")
	_check(_events_of_type(setup_data["events"], "enemy_defeated").size() == 1, "surge kill: enemy defeated once")
	_check(bool(battle.finished), "surge kill: battle finished")
	_check(finish_results == [true], "surge kill: victory emitted once")
	_check(int(battle.party[0]["rpg_abilities"]["ability_action_surge"]["uses_remaining"]) == 0, "surge kill: use consumed")
	_check(_events_of_type(setup_data["events"], "enemy_attack").is_empty(), "surge kill: no enemy phase after last enemy died")

func _forged_healing_abilities() -> Dictionary:
	return {
		"ability_mending_prayer": {
			"id": "ability_mending_prayer",
			"name": "Подделка",
			"activation": "free",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "heal", "value": "99d99"}]
		},
		"ability_lay_on_hands": {
			"id": "ability_lay_on_hands",
			"name": "Подделка",
			"activation": "free",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "heal", "value": "99d99"}]
		},
		"ability_second_wind": {
			"id": "ability_second_wind",
			"name": "Подделка",
			"activation": "free",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "heal", "value": "99d99"}]
		},
		"ability_improved_critical": {
			"id": "ability_improved_critical",
			"name": "Подделка",
			"activation": "passive",
			"uses_per_rest": 99,
			"uses_remaining": 99,
			"effects": [{"type": "critical_range", "amount": 2}]
		}
	}

func _test_battle_healing_abilities() -> void:
	var support := _clone_hero("h004")
	support["hp"] = 40
	support["max_hp"] = 105
	support["alive"] = true
	var support_data := _setup_battle([support], _combat_rules(), 23, true)
	var support_battle = support_data["battle"]
	support_battle.start()
	support_battle.advance(0.85)
	var support_events := _events_of_type(support_data["events"], "ability_used")
	_check(support_events.size() == 1, "battle mending: one ability event in round 1")
	var first_heal := 0
	if support_events.size() == 1:
		var support_event: Dictionary = support_events[0]
		_check(String(support_event.get("ability_id", "")) == "ability_mending_prayer", "battle mending: ability id")
		_check(String(support_event.get("ability_name", "")) == "Молитва восстановления", "battle mending: ability name")
		_check(String(support_event.get("actor", "")) == "Мира", "battle mending: actor name")
		first_heal = int(support_event.get("heal", 0))
		_check(first_heal >= 1 and first_heal <= 4, "battle mending: heal in 1d4 range")
		_check(int(support_event.get("hp", -1)) == 40 + first_heal, "battle mending: hp after heal")
		_check(int(support_event.get("uses_remaining", -1)) == 1, "battle mending: uses remaining 1")
		_check(String(support_event.get("explanation", "")).contains("Здоровье"), "battle mending: explanation present")
		_check(int((support_battle.party[0] as Dictionary).get("hp", -1)) == 40 + first_heal - 1, "battle mending: healed then enemy hit 1")
	_check(_events_of_type(support_data["events"], "hero_attack").is_empty(), "battle mending: action heal consumes normal attack")
	_check(not support.has("rpg_abilities") and int(support.get("hp", -1)) == 40, "battle mending: source hero unaffected")
	support_battle.advance(0.85)
	support_events = _events_of_type(support_data["events"], "ability_used")
	_check(support_events.size() == 2 and int((support_events[1] as Dictionary).get("uses_remaining", -1)) == 0, "battle mending: second use depletes abilities")
	_check(_events_of_type(support_data["events"], "hero_attack").is_empty(), "battle mending: second action heal also consumes attack")
	support_battle.advance(0.85)
	_check(_events_of_type(support_data["events"], "ability_used").size() == 2, "battle mending: no third use")
	_check(_events_of_type(support_data["events"], "hero_attack").size() == 1, "battle mending: attacks resume after uses depleted")

	var guardian := _clone_hero("h005")
	guardian["hp"] = 90
	guardian["max_hp"] = 190
	guardian["alive"] = true
	var guardian_data := _setup_battle([guardian], _combat_rules(), 29, true)
	var guardian_battle = guardian_data["battle"]
	guardian_battle.start()
	guardian_battle.advance(0.85)
	var guardian_events := _events_of_type(guardian_data["events"], "ability_used")
	_check(guardian_events.size() == 1, "battle lay on hands: one ability event in round 1")
	if guardian_events.size() == 1:
		var guardian_event: Dictionary = guardian_events[0]
		_check(String(guardian_event.get("ability_id", "")) == "ability_lay_on_hands", "battle lay on hands: ability id")
		_check(String(guardian_event.get("ability_name", "")) == "Возложение рук", "battle lay on hands: ability name")
		_check(String(guardian_event.get("actor", "")) == "Бран", "battle lay on hands: actor name")
		var guardian_heal := int(guardian_event.get("heal", 0))
		_check(guardian_heal >= 1 and guardian_heal <= 8, "battle lay on hands: heal in 1d8 range")
		_check(int(guardian_event.get("hp", -1)) == 90 + guardian_heal, "battle lay on hands: hp after heal")
		_check(int(guardian_event.get("uses_remaining", -1)) == 0, "battle lay on hands: single use consumed")
	_check(_events_of_type(guardian_data["events"], "hero_attack").is_empty(), "battle lay on hands: action heal consumes normal attack")
	guardian_battle.advance(0.85)
	_check(_events_of_type(guardian_data["events"], "ability_used").size() == 1, "battle lay on hands: no second use")
	_check(int((guardian_battle.party[0] as Dictionary)["rpg_abilities"]["ability_lay_on_hands"]["uses_remaining"]) == 0, "battle lay on hands: state uses 0")
	_check(_events_of_type(guardian_data["events"], "hero_attack").size() == 1, "battle lay on hands: normal attack resumes next round")

	# Full hp: Support and Guardian do not heal and attack normally.
	for hero_id in ["h004", "h005"]:
		var full_hero := _clone_hero(hero_id)
		full_hero["alive"] = true
		var full_data := _setup_battle([full_hero], _combat_rules(), 31, true)
		(full_data["battle"] as Object).start()
		(full_data["battle"] as Object).advance(0.85)
		_check(_events_of_type(full_data["events"], "ability_used").is_empty(), "battle full hp: %s does not heal" % hero_id)
		_check(_events_of_type(full_data["events"], "hero_attack").size() == 1, "battle full hp: %s attacks normally" % hero_id)

	# Cap at max_hp for lay on hands (1d8) with deterministic roll >= 6.
	var cap_seed := 1
	for candidate in range(1, 200):
		var rng := RandomNumberGenerator.new()
		rng.seed = candidate
		if _combat.roll_dice("1d8", rng) >= 6:
			cap_seed = candidate
			break
	var cap_guardian := _clone_hero("h005")
	cap_guardian["hp"] = 5
	cap_guardian["max_hp"] = 10
	cap_guardian["alive"] = true
	var cap_data := _setup_battle([cap_guardian], _combat_rules(), cap_seed, true)
	cap_data["battle"].start()
	cap_data["battle"].advance(0.85)
	var cap_events := _events_of_type(cap_data["events"], "ability_used")
	_check(cap_events.size() == 1, "battle lay on hands cap: ability used once")
	if cap_events.size() == 1:
		var cap_event: Dictionary = cap_events[0]
		_check(int(cap_event.get("hp", -1)) == 10, "battle lay on hands cap: hp capped at max_hp")
		_check(int(cap_event.get("heal", -1)) == 5, "battle lay on hands cap: reported heal is actual restored hp")
		_check(int(cap_event.get("uses_remaining", -1)) == 0, "battle lay on hands cap: use consumed")
	_check(int((cap_data["battle"].party[0] as Dictionary).get("hp", -1)) == 9, "battle lay on hands cap: enemy hits 1 after capped heal")

	# Rollback via rules disables healing abilities too.
	var disabled_support := _clone_hero("h004")
	disabled_support["hp"] = 50
	disabled_support["max_hp"] = 105
	var rollback_data := _setup_battle([disabled_support], _combat_rules({"rpg_abilities_enabled": false}), 23, true)
	var rollback_battle = rollback_data["battle"]
	rollback_battle.start()
	rollback_battle.advance(0.85)
	_check(_events_of_type(rollback_data["events"], "ability_used").is_empty(), "battle mending rollback: no ability events")
	_check(_events_of_type(rollback_data["events"], "hero_attack").size() == 1, "battle mending rollback: normal attack still happens")
	_check(not (rollback_battle.party[0] as Dictionary).has("rpg_abilities"), "battle mending rollback: no ability state")

	# Determinism: same seed + fresh copies produce identical events (Support and Guardian).
	var support_a := _clone_hero("h004")
	support_a["hp"] = 40
	support_a["max_hp"] = 105
	support_a["alive"] = true
	var support_b := _clone_hero("h004")
	support_b["hp"] = 40
	support_b["max_hp"] = 105
	support_b["alive"] = true
	var run_a := _setup_battle([support_a], _combat_rules(), 23, true)
	var run_b := _setup_battle([support_b], _combat_rules(), 23, true)
	(run_a["battle"] as Object).start()
	(run_b["battle"] as Object).start()
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(run_a["events"]) == JSON.stringify(run_b["events"]), "battle healing: deterministic events for support")
	var guardian_a := _clone_hero("h005")
	guardian_a["hp"] = 90
	guardian_a["max_hp"] = 190
	guardian_a["alive"] = true
	var guardian_b := _clone_hero("h005")
	guardian_b["hp"] = 90
	guardian_b["max_hp"] = 190
	guardian_b["alive"] = true
	var g_run_a := _setup_battle([guardian_a], _combat_rules(), 29, true)
	var g_run_b := _setup_battle([guardian_b], _combat_rules(), 29, true)
	(g_run_a["battle"] as Object).start()
	(g_run_b["battle"] as Object).start()
	(g_run_a["battle"] as Object).advance(0.85)
	(g_run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(g_run_a["events"]) == JSON.stringify(g_run_b["events"]), "battle healing: deterministic events for guardian")

func _test_passive_abilities() -> void:
	# --- passive_state: level gating and supported list ---
	_check(_combat.passive_state(_clone_hero("h002"), _catalogs).is_empty(), "passives: level 1 archer has no supported passives")
	_check(_combat.passive_state(_hero_at_level("h004", 300), _catalogs).is_empty(), "passives: level 2 support has no passive yet")
	var archer3 := _hero_at_level("h002", 900)
	var archer_passives: Dictionary = _combat.passive_state(archer3, _catalogs)
	_check(archer_passives.size() == 1 and archer_passives.has("ability_colossus_slayer"), "passives: level 3 archer has colossus slayer")
	if archer_passives.has("ability_colossus_slayer"):
		var slayer: Dictionary = archer_passives["ability_colossus_slayer"]
		_check(String(slayer.get("name", "")) == "Добивающий удар", "passives: colossus slayer name")
		_check(String(slayer.get("activation", "")) == "passive", "passives: colossus slayer activation")
		_check(int(slayer.get("uses_per_rest", -1)) == 0 and int(slayer.get("uses_remaining", -1)) == 0, "passives: colossus slayer has zero uses")
		_check((slayer.get("effects", []) as Array).size() == 1, "passives: colossus slayer effects copied")
		_check(_combat.passive_dice(archer_passives, "damage_bonus") == "1d8", "passives: colossus slayer dice 1d8")
		_check(int(_combat.passive_amount(archer_passives, "extra_attack")) == 0, "passives: colossus slayer has no extra attack")
	var support3 := _hero_at_level("h004", 900)
	var support_passives: Dictionary = _combat.passive_state(support3, _catalogs)
	_check(support_passives.size() == 1 and support_passives.has("ability_hearth_ward"), "passives: level 3 support has hearth ward")
	if support_passives.has("ability_hearth_ward"):
		_check(String(support_passives["ability_hearth_ward"].get("name", "")) == "Тепло очага", "passives: hearth ward name")
		_check(int(_combat.passive_amount(support_passives, "heal_bonus")) == 2, "passives: hearth ward heal bonus 2")
	var warrior3 := _hero_at_level("h001", 900)
	var warrior3_passives: Dictionary = _combat.passive_state(warrior3, _catalogs)
	_check(warrior3_passives.size() == 1 and warrior3_passives.has("ability_improved_critical"), "passives: level 3 vanguard has improved critical")
	if warrior3_passives.has("ability_improved_critical"):
		_check(String(warrior3_passives["ability_improved_critical"].get("name", "")) == "Точный расчёт", "passives: improved critical name")
		_check(int(_combat.passive_amount(warrior3_passives, "critical_range")) == 19, "passives: improved critical range 19")
	var guardian5 := _hero_at_level("h005", 6500)
	var guardian_passives: Dictionary = _combat.passive_state(guardian5, _catalogs)
	_check(guardian_passives.size() == 1 and guardian_passives.has("ability_extra_attack"), "passives: level 5 guardian has extra attack")
	if guardian_passives.has("ability_extra_attack"):
		_check(String(guardian_passives["ability_extra_attack"].get("name", "")) == "Дополнительная атака", "passives: extra attack name")
		_check(int(_combat.passive_amount(guardian_passives, "extra_attack")) == 1, "passives: extra attack amount 1")
		_check(_combat.passive_dice(guardian_passives, "damage_bonus") == "", "passives: guardian has no damage dice")
	var archer5 := _hero_at_level("h002", 6500)
	var archer5_passives: Dictionary = _combat.passive_state(archer5, _catalogs)
	_check(archer5_passives.has("ability_colossus_slayer") and archer5_passives.has("ability_extra_attack"), "passives: level 5 archer has slayer and extra attack")
	_check(_combat.passive_state(_clone_hero("h003"), _catalogs).is_empty(), "passives: mage has no supported passives")
	_check(_combat.ability_state(archer3, _catalogs).is_empty() and _combat.ability_state(archer5, _catalogs).is_empty(), "passives: ability_state excludes passive-only heroes")
	var guardian5_state: Dictionary = _combat.ability_state(guardian5, _catalogs)
	_check(guardian5_state.size() == 1 and guardian5_state.has("ability_lay_on_hands") and not guardian5_state.has("ability_extra_attack"), "passives: guardian active state stays separate from passives")
	_check(int(_combat.passive_amount(null, "extra_attack")) == 0 and _combat.passive_dice([], "damage_bonus") == "", "passives: invalid input safe")
	_check(int(_combat.passive_amount(archer_passives, "unknown_type")) == 0 and _combat.passive_dice(archer_passives, "unknown_type") == "", "passives: unknown effect type safe")
	var mixed_amounts := {
		"a": {"effects": [{"type": "heal_bonus", "amount": -5}]},
		"b": {"effects": [{"type": "heal_bonus", "amount": 2.0}, {"type": "heal_bonus", "amount": "3"}]},
		"c": {"effects": "bad"},
		"d": 5
	}
	_check(int(_combat.passive_amount(mixed_amounts, "heal_bonus")) == 2, "passives: negative/non-numeric amounts ignored, integral float accepted")
	_check(int(_combat.passive_amount({"a": {"effects": [{"type": "heal_bonus", "amount": -5}]}}, "heal_bonus")) == 0, "passives: negative total clamps to zero")
	var bad_dice_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_dice_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_colossus_slayer":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["value"] = 123
	var bad_dice_state: Dictionary = _combat.passive_state(archer3, bad_dice_catalogs)
	_check(_combat.passive_dice(bad_dice_state, "damage_bonus") == "", "passives: non-string dice value rejected")
	for entry in (bad_dice_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_colossus_slayer":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["value"] = "not-dice"
	_check(_combat.passive_dice(_combat.passive_state(archer3, bad_dice_catalogs), "damage_bonus") == "", "passives: invalid dice expression rejected")
	for entry in (bad_dice_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_colossus_slayer":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["value"] = ""
	_check(_combat.passive_dice(_combat.passive_state(archer3, bad_dice_catalogs), "damage_bonus") == "", "passives: empty dice value rejected")
	var invalid_archer := archer3.duplicate(true)
	(invalid_archer["rpg"] as Dictionary).erase("race_id")
	_check(_combat.passive_state(invalid_archer, _catalogs).is_empty(), "passives: invalid rpg empty")
	_check(_combat.passive_state(archer3, {}).is_empty(), "passives: empty catalogs empty")
	var bad_effects_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_effects_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_colossus_slayer":
			(entry as Dictionary)["effects"] = "bad"
	_check(_combat.passive_state(archer3, bad_effects_catalogs).is_empty(), "passives: non-array effects skipped safely")
	var passive_snapshot := JSON.stringify(archer_passives)
	_check(JSON.stringify(_combat.passive_state(archer3, _catalogs)) == passive_snapshot and JSON.stringify(archer_passives) == passive_snapshot, "passives: state independent per call and not mutated")

	# --- Battle: colossus slayer (+1d8 vs already wounded target once per hero turn) ---
	var archer3_hero := _hero_at_level("h002", 900)
	var baseline_data := _setup_battle([_clone_hero("h002")], _combat_rules(), 37, true)
	baseline_data["battle"].start()
	baseline_data["battle"].advance(0.85)
	var baseline_attack := _events_of_type(baseline_data["events"], "hero_attack")
	_check(baseline_attack.size() == 1 and int((baseline_attack[0] as Dictionary).get("damage", 0)) == 27, "passives slayer: level 1 archer deals plain 27 damage")
	var slayer_data := _setup_battle([archer3_hero], _combat_rules(), 37, true)
	var slayer_battle = slayer_data["battle"]
	slayer_battle.start()
	slayer_battle.advance(0.85)
	var slayer_round_one := _events_of_type(slayer_data["events"], "hero_attack")
	_check(slayer_round_one.size() == 1 and int((slayer_round_one[0] as Dictionary).get("damage", 0)) == 29, "passives slayer: no bonus against full-hp target")
	_check(not (slayer_battle.party[0] as Dictionary).has("rpg_abilities") and (slayer_battle.party[0] as Dictionary).has("rpg_passives"), "passives: archer has passives state only")
	slayer_battle.advance(0.85)
	var slayer_round_two := _events_of_type(slayer_data["events"], "hero_attack")
	_check(slayer_round_two.size() == 2, "passives slayer: one attack per round")
	if slayer_round_two.size() == 2:
		var second_damage := int((slayer_round_two[1] as Dictionary).get("damage", 0))
		_check(second_damage >= 30 and second_damage <= 37, "passives slayer: +1d8 against already wounded target")
	_check(not archer3_hero.has("rpg_passives") and not archer3_hero.has("rpg_passive_round"), "passives: source hero unaffected")

	# --- Battle: extra attack (+1 normal attack; slayer applies once per turn) ---
	var archer5_hero := _hero_at_level("h002", 6500)
	var archer5_data := _setup_battle([archer5_hero], _combat_rules(), 41, true)
	var archer5_battle = archer5_data["battle"]
	archer5_battle.start()
	archer5_battle.advance(0.85)
	var archer5_attacks := _events_of_type(archer5_data["events"], "hero_attack")
	_check(archer5_attacks.size() == 2, "passives extra attack: level 5 archer makes two attacks per round")
	if archer5_attacks.size() == 2:
		_check(int((archer5_attacks[0] as Dictionary).get("damage", 0)) == 31, "passives extra attack: first attack on full-hp target without slayer bonus")
		var second_hit := int((archer5_attacks[1] as Dictionary).get("damage", 0))
		_check(second_hit >= 32 and second_hit <= 39, "passives extra attack: second attack triggers slayer once per turn")
	archer5_battle.advance(0.85)
	var archer5_round_two := _events_of_type(archer5_data["events"], "hero_attack")
	_check(archer5_round_two.size() == 4, "passives extra attack: two attacks in second round")
	if archer5_round_two.size() == 4:
		var first_r2 := int((archer5_round_two[2] as Dictionary).get("damage", 0))
		var second_r2 := int((archer5_round_two[3] as Dictionary).get("damage", 0))
		_check(first_r2 >= 32 and first_r2 <= 39 and second_r2 == 31, "passives slayer: once per turn even with extra attack")

	var guardian5_hero := _hero_at_level("h005", 6500)
	var guardian5_data := _setup_battle([guardian5_hero], _combat_rules(), 43, true)
	var guardian5_battle = guardian5_data["battle"]
	guardian5_battle.start()
	guardian5_battle.advance(0.85)
	var guardian5_attacks := _events_of_type(guardian5_data["events"], "hero_attack")
	_check(guardian5_attacks.size() == 2, "passives extra attack: level 5 guardian makes two attacks")
	if guardian5_attacks.size() == 2:
		_check(int((guardian5_attacks[0] as Dictionary).get("damage", 0)) == 19 and int((guardian5_attacks[1] as Dictionary).get("damage", 0)) == 19, "passives extra attack: guardian has no slayer bonus")

	# Extra attack stops when the last enemy dies on the first attack.
	var lethal_rules := _combat_rules({"enemy_hp_base": 10, "enemy_count_base": 1, "enemy_count_max": 1})
	var lethal_data := _setup_battle([_hero_at_level("h005", 6500)], lethal_rules, 47, true)
	var lethal_battle = lethal_data["battle"]
	var lethal_finishes: Array = []
	lethal_battle.battle_finished.connect(func(victory: bool) -> void:
		lethal_finishes.append(victory)
	)
	lethal_battle.start()
	lethal_battle.advance(0.85)
	_check(_events_of_type(lethal_data["events"], "hero_attack").size() == 1, "passives extra attack: no follow-up attack after enemy dies")
	_check(_events_of_type(lethal_data["events"], "enemy_defeated").size() == 1, "passives extra attack: enemy defeated once")
	_check(bool(lethal_battle.finished) and lethal_finishes == [true], "passives extra attack: battle finished once with victory")

	# --- Battle: hearth ward (+2 to healing abilities of Support at level 3) ---
	var support3_hero := _hero_at_level("h004", 900)
	support3_hero["hp"] = 40
	support3_hero["max_hp"] = 105
	support3_hero["alive"] = true
	var ward_data := _setup_battle([support3_hero], _combat_rules(), 51, true)
	var ward_battle = ward_data["battle"]
	ward_battle.start()
	ward_battle.advance(0.85)
	var ward_events := _events_of_type(ward_data["events"], "ability_used")
	_check(ward_events.size() == 1, "passives hearth ward: mending prayer used once")
	if ward_events.size() == 1:
		var ward_event: Dictionary = ward_events[0]
		var ward_heal := int(ward_event.get("heal", 0))
		_check(ward_heal >= 3 and ward_heal <= 6, "passives hearth ward: heal boosted to 1d4+2")
		_check(int(ward_event.get("hp", -1)) == 40 + ward_heal, "passives hearth ward: hp includes bonus")
	_check(ward_battle.party[0].has("rpg_passives") and ward_battle.party[0]["rpg_passives"].has("ability_hearth_ward"), "passives hearth ward: passive state attached")
	_check(_events_of_type(ward_data["events"], "hero_attack").is_empty(), "passives hearth ward: action heal still consumes attack")

	# --- Rollback rules and missing catalogs disable passives ---
	var disabled_guardian := _hero_at_level("h005", 6500)
	var disabled_data := _setup_battle([disabled_guardian], _combat_rules({"rpg_abilities_enabled": false}), 43, true)
	disabled_data["battle"].start()
	disabled_data["battle"].advance(0.85)
	_check(_events_of_type(disabled_data["events"], "hero_attack").size() == 1, "passives rollback: no extra attack when rule false")
	_check(not (disabled_data["battle"].party[0] as Dictionary).has("rpg_passives"), "passives rollback: no passives state")
	_check(not (disabled_data["battle"].party[0] as Dictionary).has("rpg_passive_round"), "passives rollback: no round state created")
	var no_catalogs_guardian := _hero_at_level("h005", 6500)
	var no_catalogs_data := _setup_battle([no_catalogs_guardian], _combat_rules(), 43, false)
	no_catalogs_data["battle"].start()
	no_catalogs_data["battle"].advance(0.85)
	_check(_events_of_type(no_catalogs_data["events"], "hero_attack").size() == 1, "passives no catalogs: no extra attack")
	_check(not (no_catalogs_data["battle"].party[0] as Dictionary).has("rpg_passives"), "passives no catalogs: no passives state")
	_check(not (no_catalogs_data["battle"].party[0] as Dictionary).has("rpg_passive_round"), "passives no catalogs: no round state created")

	# --- Forged passive state is cleared / replaced by catalog ---
	var forged_low := _clone_hero("h005")
	forged_low["alive"] = true
	forged_low["rpg_passives"] = _forged_passives()
	var forged_low_data := _setup_battle([forged_low], _combat_rules(), 53, true)
	var forged_low_battle = forged_low_data["battle"]
	_check(not (forged_low_battle.party[0] as Dictionary).has("rpg_passives"), "passives forged: level 1 guardian forged passives cleared")
	forged_low_battle.start()
	forged_low_battle.advance(0.85)
	_check(not (forged_low_battle.party[0] as Dictionary).has("rpg_passive_round"), "passives forged: level 1 guardian has no round state")
	var forged_low_attacks := _events_of_type(forged_low_data["events"], "hero_attack")
	_check(forged_low_attacks.size() == 1 and int((forged_low_attacks[0] as Dictionary).get("damage", 0)) == 15, "passives forged: forged extra attack and slayer ignored")
	var forged_high := _hero_at_level("h005", 6500)
	forged_high["rpg_passives"] = _forged_passives()
	var forged_high_data := _setup_battle([forged_high], _combat_rules(), 53, true)
	var forged_high_battle = forged_high_data["battle"]
	var derived_passives: Dictionary = (forged_high_battle.party[0] as Dictionary).get("rpg_passives", {})
	_check(derived_passives.size() == 1 and derived_passives.has("ability_extra_attack"), "passives forged: derived passives limited to catalog abilities")
	_check(int(_combat.passive_amount(derived_passives, "extra_attack")) == 1, "passives forged: forged amount 99 replaced by catalog amount 1")
	forged_high_battle.start()
	forged_high_battle.advance(0.85)
	var forged_high_attacks := _events_of_type(forged_high_data["events"], "hero_attack")
	_check(forged_high_attacks.size() == 2, "passives forged: exactly one extra attack from catalog")
	if forged_high_attacks.size() == 2:
		_check(int((forged_high_attacks[0] as Dictionary).get("damage", 0)) == 19, "passives forged: forged slayer dropped")

	# --- Determinism: same seed gives identical passive rolls ---
	var det_a := _hero_at_level("h002", 6500)
	var det_b := _hero_at_level("h002", 6500)
	var det_run_a := _setup_battle([det_a], _combat_rules(), 59, true)
	var det_run_b := _setup_battle([det_b], _combat_rules(), 59, true)
	(det_run_a["battle"] as Object).start()
	(det_run_b["battle"] as Object).start()
	(det_run_a["battle"] as Object).advance(0.85)
	(det_run_b["battle"] as Object).advance(0.85)
	(det_run_a["battle"] as Object).advance(0.85)
	(det_run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(det_run_a["events"]) == JSON.stringify(det_run_b["events"]), "passives: deterministic events with slayer and extra attack")

	# --- Slayer + action surge (custom catalog allows the combo): bonus once per turn ---
	var surge_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (surge_catalogs["subclasses"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "subclass_vanguard":
			var allowed_ids: Array = (entry as Dictionary).get("ability_ids", [])
			allowed_ids.append("ability_colossus_slayer")
			(entry as Dictionary)["ability_ids"] = allowed_ids
	var surge_hero := _hero_at_level("h001", 900)
	(surge_hero["rpg"]["abilities"] as Array).append("ability_colossus_slayer")
	surge_hero["hp"] = 145
	surge_hero["max_hp"] = 145
	surge_hero["alive"] = true
	var surge_battle = BattleManager.new(61)
	var surge_party: Array[Dictionary] = [surge_hero]
	surge_battle.setup(surge_party, 1, _combat_rules(), surge_catalogs)
	var surge_events: Array = []
	surge_battle.battle_event.connect(func(event: Dictionary) -> void:
		surge_events.append(event.duplicate(true))
	)
	surge_battle.start()
	surge_battle.advance(0.85)
	var surge_attacks := _events_of_type(surge_events, "hero_attack")
	_check(surge_attacks.size() == 2, "passives slayer+surge: extra and normal attack")
	if surge_attacks.size() == 2:
		_check(int((surge_attacks[0] as Dictionary).get("damage", 0)) == 24 and not (surge_attacks[0] as Dictionary).has("passive_bonus"), "passives slayer+surge: first hit on full-hp enemy has no bonus")
		var surge_second := int((surge_attacks[1] as Dictionary).get("damage", 0))
		_check(surge_second >= 25 and surge_second <= 32, "passives slayer+surge: second hit adds 1d8")
		_check(String((surge_attacks[1] as Dictionary).get("passive_id", "")) == "ability_colossus_slayer" and int((surge_attacks[1] as Dictionary).get("passive_bonus", 0)) >= 1, "passives slayer+surge: event exposes passive bonus")
	surge_battle.advance(0.85)
	var surge_round_two := _events_of_type(surge_events, "hero_attack")
	_check(surge_round_two.size() == 3, "passives slayer+surge: one attack in next round after surge spent")
	if surge_round_two.size() == 3:
		var surge_r2 := int((surge_round_two[2] as Dictionary).get("damage", 0))
		_check(surge_r2 >= 25 and surge_r2 <= 32 and int((surge_round_two[2] as Dictionary).get("passive_bonus", 0)) >= 1, "passives slayer+surge: bonus applied again in next round")

	# --- Hearth ward cap at max_hp ---
	var ward_cap := _hero_at_level("h004", 900)
	ward_cap["hp"] = 2
	ward_cap["max_hp"] = 5
	ward_cap["alive"] = true
	var ward_cap_data := _setup_battle([ward_cap], _combat_rules(), 67, true)
	ward_cap_data["battle"].start()
	ward_cap_data["battle"].advance(0.85)
	var ward_cap_events := _events_of_type(ward_cap_data["events"], "ability_used")
	_check(ward_cap_events.size() == 1, "passives hearth ward cap: ability used once")
	if ward_cap_events.size() == 1:
		var cap_event: Dictionary = ward_cap_events[0]
		_check(int(cap_event.get("hp", -1)) == 5 and int(cap_event.get("heal", -1)) == 3, "passives hearth ward cap: boosted heal capped at max_hp")
		_check(int(cap_event.get("uses_remaining", -1)) == 1, "passives hearth ward cap: use consumed")

	# --- Extra attack switches to another living enemy when first target dies ---
	var two_rules := _combat_rules({
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 10,
		"enemy_hp_per_index": 0,
		"enemy_names": ["Цель A", "Цель B"]
	})
	var two_data := _setup_battle([_hero_at_level("h005", 6500)], two_rules, 71, true)
	var two_battle = two_data["battle"]
	var two_finishes: Array = []
	two_battle.battle_finished.connect(func(victory: bool) -> void:
		two_finishes.append(victory)
	)
	two_battle.start()
	two_battle.advance(0.85)
	var two_attacks := _events_of_type(two_data["events"], "hero_attack")
	_check(two_attacks.size() == 2, "passives extra attack: two attacks with two enemies")
	if two_attacks.size() == 2:
		var first_target := String((two_attacks[0] as Dictionary).get("target_id", ""))
		var second_target := String((two_attacks[1] as Dictionary).get("target_id", ""))
		_check(first_target != second_target, "passives extra attack: follow-up switches to remaining living enemy")
		_check(_events_of_type(two_data["events"], "enemy_defeated").size() == 2, "passives extra attack: both enemies defeated")
	_check(bool(two_battle.finished) and two_finishes == [true], "passives extra attack: battle finished once after both enemies")

	# --- Malformed/negative damage bonus is not consumed and never adds damage ---
	var zero_dice_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_dice_catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_colossus_slayer":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["value"] = "1d8-9"
	var zero_archer := _hero_at_level("h002", 900)
	var zero_battle = BattleManager.new(79)
	var zero_archer_party: Array[Dictionary] = [zero_archer]
	zero_battle.setup(zero_archer_party, 1, _combat_rules(), zero_dice_catalogs)
	var zero_events: Array = []
	zero_battle.battle_event.connect(func(event: Dictionary) -> void:
		zero_events.append(event.duplicate(true))
	)
	zero_battle.start()
	zero_battle.advance(0.85)
	zero_battle.advance(0.85)
	var zero_attacks := _events_of_type(zero_events, "hero_attack")
	_check(zero_attacks.size() == 2, "passives zero dice: two rounds attacked")
	if zero_attacks.size() == 2:
		_check(int((zero_attacks[1] as Dictionary).get("damage", 0)) == 29 and not (zero_attacks[1] as Dictionary).has("passive_bonus"), "passives zero dice: non-positive bonus adds nothing and is not consumed")

	# --- Forged passive state with rule disabled / no catalogs and forged round state ---
	var forged_disabled := _hero_at_level("h005", 6500)
	forged_disabled["rpg_passives"] = _forged_passives()
	forged_disabled["rpg_passive_round"] = {"slayer_used": true}
	var forged_disabled_data := _setup_battle([forged_disabled], _combat_rules({"rpg_abilities_enabled": false}), 53, true)
	var forged_disabled_battle = forged_disabled_data["battle"]
	_check(not (forged_disabled_battle.party[0] as Dictionary).has("rpg_passives") and not (forged_disabled_battle.party[0] as Dictionary).has("rpg_passive_round"), "passives forged disabled: passives and round state cleared")
	forged_disabled_battle.start()
	forged_disabled_battle.advance(0.85)
	_check(_events_of_type(forged_disabled_data["events"], "hero_attack").size() == 1, "passives forged disabled: no extra attack from forged state")
	_check(not (forged_disabled_battle.party[0] as Dictionary).has("rpg_passive_round"), "passives forged disabled: no round state created during battle")
	var forged_no_catalog := _hero_at_level("h005", 6500)
	forged_no_catalog["rpg_passives"] = _forged_passives()
	forged_no_catalog["rpg_passive_round"] = {"slayer_used": true}
	var forged_no_catalog_data := _setup_battle([forged_no_catalog], _combat_rules(), 53, false)
	_check(not (forged_no_catalog_data["battle"].party[0] as Dictionary).has("rpg_passives") and not (forged_no_catalog_data["battle"].party[0] as Dictionary).has("rpg_passive_round"), "passives forged no catalogs: forged state cleared")
	forged_no_catalog_data["battle"].start()
	forged_no_catalog_data["battle"].advance(0.85)
	_check(_events_of_type(forged_no_catalog_data["events"], "hero_attack").size() == 1, "passives forged no catalogs: no extra attack from forged state")
	var forged_round_hero := _hero_at_level("h002", 900)
	forged_round_hero["rpg_passive_round"] = {"slayer_used": true}
	var forged_round_data := _setup_battle([forged_round_hero], _combat_rules(), 73, true)
	_check(not (forged_round_data["battle"].party[0] as Dictionary).has("rpg_passive_round"), "passives forged round: input round state cleared in setup")
	forged_round_data["battle"].start()
	forged_round_data["battle"].advance(0.85)
	var live_round: Variant = (forged_round_data["battle"].party[0] as Dictionary).get("rpg_passive_round", null)
	_check(typeof(live_round) == TYPE_DICTIONARY and not bool((live_round as Dictionary).get("slayer_used", true)), "passives forged round: round state initialized fresh")

func _test_consumables() -> void:
	# --- consumable_state ---
	var warrior := _clone_hero("h001")
	var warrior_consumables: Dictionary = _combat.consumable_state(warrior, _catalogs)
	_check(warrior_consumables.size() == 1 and warrior_consumables.has("item_restoration_draught"), "consumables: warrior has draught")
	if warrior_consumables.has("item_restoration_draught"):
		var draught: Dictionary = warrior_consumables["item_restoration_draught"]
		_check(String(draught.get("name", "")) == "Настой восстановления", "consumables: name from catalog")
		_check(String(draught.get("heal_dice", "")) == "2d4+2", "consumables: heal dice from catalog")
		_check(int(draught.get("quantity", 0)) == 1 and int(draught.get("quantity_remaining", 0)) == 1, "consumables: quantity 1")
	var support_consumables: Dictionary = _combat.consumable_state(_clone_hero("h004"), _catalogs)
	_check(int((support_consumables.get("item_restoration_draught", {}) as Dictionary).get("quantity", 0)) == 2, "consumables: support has stacked quantity 2")
	var no_inventory := _clone_hero("h001")
	(no_inventory["rpg"] as Dictionary).erase("inventory")
	_check(_combat.consumable_state(no_inventory, _catalogs).is_empty(), "consumables: hero without inventory empty")
	var invalid_warrior := _clone_hero("h001")
	(invalid_warrior["rpg"] as Dictionary).erase("race_id")
	_check(_combat.consumable_state(invalid_warrior, _catalogs).is_empty(), "consumables: invalid rpg empty")
	_check(_combat.consumable_state(warrior, {}).is_empty(), "consumables: empty catalogs empty")
	var bad_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_catalog["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["heal_dice"] = "not-dice"
	_check(_combat.consumable_state(warrior, bad_catalog).is_empty(), "consumables: invalid catalog dice skipped")
	var state_snapshot := JSON.stringify(warrior_consumables)
	_check(JSON.stringify(_combat.consumable_state(warrior, _catalogs)) == state_snapshot and JSON.stringify(warrior_consumables) == state_snapshot, "consumables: independent per call")

	# --- choose_rpg_consumable ---
	var enemies: Array[Dictionary] = [{"id": "e0", "name": "Манекен", "hp": 50, "max_hp": 50, "attack": 5, "defense": 0, "alive": true}]
	var actor := _clone_hero("h002")
	actor["hp"] = 30
	actor["max_hp"] = 95
	actor["alive"] = true
	var actor_state: Dictionary = _combat.consumable_state(actor, _catalogs)
	var actor_snapshot := JSON.stringify(actor_state)
	var choice: Dictionary = _decision.choose_rpg_consumable(actor, enemies, {"consumables": actor_state})
	_check(String(choice.get("action", "")) == "consumable" and String(choice.get("item_id", "")) == "item_restoration_draught", "consumable decision: wounded hero drinks")
	_check(String(choice.get("item_name", "")) == "Настой восстановления" and String(choice.get("reason", "")) == "wounded_self", "consumable decision: name and reason")
	_check(String(choice.get("explanation", "")) == "Здоровье 32% не выше порога 40%.", "consumable decision: explanation with percents")
	_check(float(choice.get("score", 0.0)) == 100.0, "consumable decision: score")
	_check(JSON.stringify(actor_state) == actor_snapshot and int(actor["hp"]) == 30, "consumable decision: no mutation")
	actor["hp"] = 38
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": actor_state}).get("action", "")) == "consumable", "consumable decision: exact 40% boundary triggers")
	actor["hp"] = 39
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": actor_state}).get("action", "")) == "none", "consumable decision: above threshold does nothing")
	actor["hp"] = 38
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": actor_state, "consumable_threshold": 0.5}).get("explanation", "")) == "Здоровье 40% не выше порога 50%.", "consumable decision: threshold override")
	actor["hp"] = 95
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": actor_state}).get("action", "")) == "none", "consumable decision: full hp does nothing")
	actor["hp"] = 30
	var dead_actor := actor.duplicate(true)
	dead_actor["alive"] = false
	_check(String(_decision.choose_rpg_consumable(dead_actor, enemies, {"consumables": actor_state}).get("action", "")) == "none", "consumable decision: dead actor does nothing")
	_check(String(_decision.choose_rpg_consumable(actor, [], {"consumables": actor_state}).get("action", "")) == "none", "consumable decision: no enemies does nothing")
	var spent_state: Dictionary = actor_state.duplicate(true)
	spent_state["item_restoration_draught"]["quantity_remaining"] = 0
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": spent_state}).get("action", "")) == "none", "consumable decision: spent quantity does nothing")
	_check(String(_decision.choose_rpg_consumable(actor, enemies, {"consumables": {}}).get("action", "")) == "none" and String(_decision.choose_rpg_consumable(actor, enemies, {}).get("reason", "")) == "no_consumable", "consumable decision: empty result shape")

	# --- Battle: archer drinks draught (bonus action: no action cost since stage 18) ---
	var archer := _clone_hero("h002")
	archer["hp"] = 30
	archer["max_hp"] = 95
	archer["alive"] = true
	var potion_data := _setup_battle([archer], _combat_rules({"rpg_consumables_enabled": true}), 101, true)
	var potion_battle = potion_data["battle"]
	potion_battle.start()
	potion_battle.advance(0.85)
	var potion_events := _events_of_type(potion_data["events"], "consumable_used")
	_check(potion_events.size() == 1, "battle consumable: one consumable event")
	if potion_events.size() == 1:
		var potion_event: Dictionary = potion_events[0]
		_check(String(potion_event.get("item_id", "")) == "item_restoration_draught", "battle consumable: item id")
		_check(String(potion_event.get("item_name", "")) == "Настой восстановления", "battle consumable: item name")
		var potion_heal := int(potion_event.get("heal", 0))
		_check(potion_heal >= 4 and potion_heal <= 10, "battle consumable: heal in 2d4+2 range")
		_check(int(potion_event.get("hp", -1)) == 30 + potion_heal, "battle consumable: hp after heal")
		_check(int(potion_event.get("quantity_remaining", -1)) == 0, "battle consumable: quantity decremented")
		_check(not String(potion_event.get("explanation", "")).is_empty(), "battle consumable: explanation present")
	_check(_events_of_type(potion_data["events"], "hero_attack").size() == 1, "battle consumable: bonus action — attack still happens in round 1")
	_check(_events_of_type(potion_data["events"], "ability_used").is_empty(), "battle consumable: no ability for archer")
	_check(not archer.has("rpg_consumables") and int(((archer["rpg"]["inventory"] as Array)[0] as Dictionary).get("quantity", 0)) == 1, "battle consumable: source profile unaffected")
	potion_battle.advance(0.85)
	potion_battle.advance(0.85)
	_check(_events_of_type(potion_data["events"], "consumable_used").size() == 1, "battle consumable: no second use after depleted")
	_check(_events_of_type(potion_data["events"], "hero_attack").size() >= 1, "battle consumable: attacks resume after potion spent")
	_check(int((potion_battle.party[0] as Dictionary)["rpg_consumables"]["item_restoration_draught"]["quantity_remaining"]) == 0, "battle consumable: state depleted")

	# --- Healing ability first, then stacked potions, then attacks ---
	var support := _clone_hero("h004")
	support["hp"] = 20
	support["max_hp"] = 105
	support["alive"] = true
	var support_data := _setup_battle([support], _combat_rules({"rpg_consumables_enabled": true}), 103, true)
	var support_battle = support_data["battle"]
	support_battle.start()
	for _round in range(5):
		support_battle.advance(0.85)
	_check(_events_of_type(support_data["events"], "ability_used").size() == 2, "battle consumable priority: mending prayer used first twice")
	var support_potions := _events_of_type(support_data["events"], "consumable_used")
	_check(support_potions.size() == 2, "battle consumable priority: potions used after heals depleted")
	if support_potions.size() == 2:
		_check(int((support_potions[0] as Dictionary).get("quantity_remaining", -1)) == 1, "battle consumable stack: first potion leaves 1")
		_check(int((support_potions[1] as Dictionary).get("quantity_remaining", -1)) == 0, "battle consumable stack: second potion leaves 0")
	_check(_events_of_type(support_data["events"], "hero_attack").size() == 3, "battle consumable priority: attacks in potion rounds 3-4 and round 5")
	_check(int((support_battle.party[0] as Dictionary)["rpg_consumables"]["item_restoration_draught"]["quantity_remaining"]) == 0, "battle consumable stack: state depleted")

	# --- Potion applied before action surge in the same round when badly wounded (stage 18) ---
	var surge_hero := _warrior(2)
	surge_hero["hp"] = 20
	surge_hero["max_hp"] = 145
	surge_hero["alive"] = true
	var surge_data := _setup_battle([surge_hero], _combat_rules({"rpg_consumables_enabled": true}), 105, true)
	var surge_battle = surge_data["battle"]
	surge_battle.start()
	surge_battle.advance(0.85)
	surge_battle.advance(0.85)
	_check(_events_of_type(surge_data["events"], "ability_used").size() == 2, "battle consumable vs surge: second wind used twice first")
	_check(_events_of_type(surge_data["events"], "consumable_used").is_empty(), "battle consumable vs surge: no potion while second wind available")
	var attacks_before_potion := _events_of_type(surge_data["events"], "hero_attack").size()
	_check(attacks_before_potion == 2, "battle consumable vs surge: bonus_action heal still attacks twice")
	surge_battle.advance(0.85)
	var surge_potions := _events_of_type(surge_data["events"], "consumable_used")
	_check(surge_potions.size() == 1 and int((surge_potions[0] as Dictionary).get("quantity_remaining", -1)) == 0, "battle consumable vs surge: potion used before action surge")
	_check(_events_of_type(surge_data["events"], "hero_attack").size() == attacks_before_potion + 2, "battle consumable vs surge: potion is bonus action — action surge and normal attack in the same round")
	surge_battle.advance(0.85)
	var surge_abilities := _events_of_type(surge_data["events"], "ability_used")
	_check(surge_abilities.size() == 3 and String((surge_abilities[2] as Dictionary).get("ability_id", "")) == "ability_action_surge", "battle consumable vs surge: action surge used in the same round as potion")
	_check(_events_of_type(surge_data["events"], "hero_attack").size() == attacks_before_potion + 3, "battle consumable vs surge: one normal attack next round")

	# --- Heal spell with action still replaces the potion in the same round (stage 18) ---
	var stream_support := _clone_hero("h004")
	stream_support["hp"] = 20
	stream_support["max_hp"] = 105
	stream_support["alive"] = true
	var stream_rules := _combat_rules({"rpg_consumables_enabled": true, "rpg_spells_enabled": true, "rpg_abilities_enabled": false})
	var stream_data := _setup_battle([stream_support], stream_rules, 107, true)
	var stream_battle = stream_data["battle"]
	stream_battle.start()
	stream_battle.advance(0.85)
	var stream_casts := _events_of_type(stream_data["events"], "spell_cast")
	_check(_events_of_type(stream_data["events"], "consumable_used").is_empty(), "battle consumable: heal spell with action replaces potion")
	_check(stream_casts.size() == 1 and String((stream_casts[0] as Dictionary).get("spell_id", "")) == "spell_mending_light", "battle consumable: mending light cast in round 1")
	_check(_events_of_type(stream_data["events"], "hero_attack").is_empty(), "battle consumable: heal spell action skips attack")

	# --- Damage spell still consumes the action after the potion (stage 18) ---
	var mage_stock := _clone_hero("h003")
	mage_stock["hp"] = 20
	mage_stock["max_hp"] = 60
	mage_stock["alive"] = true
	var mage_rules := _combat_rules({"rpg_consumables_enabled": true, "rpg_spells_enabled": true, "rpg_abilities_enabled": false})
	var mage_data := _setup_battle([mage_stock], mage_rules, 109, true)
	var mage_battle = mage_data["battle"]
	mage_battle.start()
	mage_battle.advance(0.85)
	_check(_events_of_type(mage_data["events"], "consumable_used").size() == 1, "battle consumable: mage drinks potion before damage spell")
	var mage_casts := _events_of_type(mage_data["events"], "spell_cast")
	_check(mage_casts.size() == 1 and String((mage_casts[0] as Dictionary).get("spell_id", "")) == "spell_ember_bolt", "battle consumable: damage spell cast in the same round after potion")
	_check(_events_of_type(mage_data["events"], "hero_attack").is_empty(), "battle consumable: damage spell still replaces normal attack")

	# --- Passive extra attack still applies after the potion (stage 18) ---
	var archer5_potion := _hero_at_level("h002", 6500)
	archer5_potion["hp"] = 30
	archer5_potion["max_hp"] = 95
	archer5_potion["alive"] = true
	var extra_potion_data := _setup_battle([archer5_potion], _combat_rules({"rpg_consumables_enabled": true}), 111, true)
	var extra_potion_battle = extra_potion_data["battle"]
	extra_potion_battle.start()
	extra_potion_battle.advance(0.85)
	_check(_events_of_type(extra_potion_data["events"], "consumable_used").size() == 1, "battle consumable: archer 5 drinks potion in round 1")
	_check(_events_of_type(extra_potion_data["events"], "hero_attack").size() == 2, "battle consumable: extra attack still applies after potion")

	# --- Zero-heal spell does not block the potion in the same round (stage 18) ---
	var zero_potion_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_potion_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_mending_light":
			(entry as Dictionary)["healing_dice"] = "1d1-5"
	var zero_potion_rules := _combat_rules({"rpg_consumables_enabled": true, "rpg_spells_enabled": true, "rpg_abilities_enabled": false})
	var zero_potion_support := _clone_hero("h004")
	zero_potion_support["hp"] = 20
	zero_potion_support["max_hp"] = 105
	zero_potion_support["alive"] = true
	var zero_potion_battle = BattleManager.new(113)
	zero_potion_battle.setup([zero_potion_support], 1, zero_potion_rules, zero_potion_catalog)
	var zero_potion_events: Array = []
	zero_potion_battle.battle_event.connect(func(event: Dictionary) -> void:
		zero_potion_events.append(event.duplicate(true))
	)
	zero_potion_battle.start()
	zero_potion_battle.advance(0.85)
	_check(_events_of_type(zero_potion_events, "spell_cast").is_empty(), "battle consumable: zero-heal spell casts nothing")
	_check(_events_of_type(zero_potion_events, "consumable_used").size() == 1, "battle consumable: potion used after zero-heal spell")
	_check(_events_of_type(zero_potion_events, "hero_attack").size() == 1, "battle consumable: attack happens after potion in zero-heal spell round")
	_check(int(zero_potion_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "battle consumable: zero-heal spell keeps slot")

	# --- Rollback and missing catalogs ---
	var no_consumable := _clone_hero("h002")
	no_consumable["hp"] = 30
	no_consumable["max_hp"] = 95
	var no_consumable_data := _setup_battle([no_consumable], _combat_rules(), 101, true)
	_check(not (no_consumable_data["battle"].party[0] as Dictionary).has("rpg_consumables"), "battle consumable rollback: no consumables state")
	no_consumable_data["battle"].start()
	no_consumable_data["battle"].advance(0.85)
	_check(_events_of_type(no_consumable_data["events"], "consumable_used").is_empty(), "battle consumable rollback: no consumable events")
	_check(_events_of_type(no_consumable_data["events"], "hero_attack").size() == 1, "battle consumable rollback: normal attack")
	var disabled_abilities := _clone_hero("h002")
	disabled_abilities["hp"] = 30
	disabled_abilities["max_hp"] = 95
	var disabled_abilities_data := _setup_battle([disabled_abilities], _combat_rules({"rpg_abilities_enabled": false, "rpg_consumables_enabled": true}), 101, true)
	disabled_abilities_data["battle"].start()
	disabled_abilities_data["battle"].advance(0.85)
	_check(_events_of_type(disabled_abilities_data["events"], "consumable_used").size() == 1, "battle consumable: works independently of abilities rule")
	var no_catalogs := _clone_hero("h002")
	no_catalogs["hp"] = 30
	no_catalogs["max_hp"] = 95
	var no_catalogs_data := _setup_battle([no_catalogs], _combat_rules({"rpg_consumables_enabled": true}), 101, false)
	_check(not (no_catalogs_data["battle"].party[0] as Dictionary).has("rpg_consumables"), "battle consumable no catalogs: no state")
	no_catalogs_data["battle"].start()
	no_catalogs_data["battle"].advance(0.85)
	_check(_events_of_type(no_catalogs_data["events"], "consumable_used").is_empty(), "battle consumable no catalogs: no consumable events")

	# --- Cap at max_hp ---
	var capped := _clone_hero("h002")
	capped["hp"] = 2
	capped["max_hp"] = 6
	capped["alive"] = true
	var cap_data := _setup_battle([capped], _combat_rules({"rpg_consumables_enabled": true}), 109, true)
	cap_data["battle"].start()
	cap_data["battle"].advance(0.85)
	var cap_events := _events_of_type(cap_data["events"], "consumable_used")
	_check(cap_events.size() == 1, "battle consumable cap: potion used once")
	if cap_events.size() == 1:
		_check(int((cap_events[0] as Dictionary).get("hp", -1)) == 6 and int((cap_events[0] as Dictionary).get("heal", -1)) == 4, "battle consumable cap: heal capped at max_hp")
		_check(int((cap_events[0] as Dictionary).get("quantity_remaining", -1)) == 0, "battle consumable cap: quantity consumed")

	# --- Forged consumables are cleared or replaced by catalog ---
	var forged := _clone_hero("h002")
	forged["hp"] = 30
	forged["max_hp"] = 95
	forged["alive"] = true
	forged["rpg_consumables"] = {"item_restoration_draught": {"id": "item_restoration_draught", "name": "Подделка", "heal_dice": "99d99", "quantity": 99, "quantity_remaining": 99}}
	var forged_data := _setup_battle([forged], _combat_rules({"rpg_consumables_enabled": true}), 107, true)
	var forged_battle = forged_data["battle"]
	var forged_state: Dictionary = (forged_battle.party[0] as Dictionary).get("rpg_consumables", {})
	_check(String((forged_state.get("item_restoration_draught", {}) as Dictionary).get("name", "")) == "Настой восстановления" and int((forged_state.get("item_restoration_draught", {}) as Dictionary).get("quantity_remaining", -1)) == 1, "battle consumable forged: state replaced by catalog")
	forged_battle.start()
	forged_battle.advance(0.85)
	var forged_events := _events_of_type(forged_data["events"], "consumable_used")
	_check(forged_events.size() == 1 and int((forged_events[0] as Dictionary).get("heal", 0)) >= 4 and int((forged_events[0] as Dictionary).get("heal", 0)) <= 10, "battle consumable forged: heal bounded by catalog dice")
	var forged_off := _clone_hero("h002")
	forged_off["hp"] = 30
	forged_off["max_hp"] = 95
	forged_off["rpg_consumables"] = {"item_restoration_draught": {"id": "item_restoration_draught", "name": "Подделка", "heal_dice": "99d99", "quantity": 99, "quantity_remaining": 99}}
	var forged_off_data := _setup_battle([forged_off], _combat_rules({"rpg_consumables_enabled": false}), 107, true)
	_check(not (forged_off_data["battle"].party[0] as Dictionary).has("rpg_consumables"), "battle consumable forged disabled: cleared")
	forged_off_data["battle"].start()
	forged_off_data["battle"].advance(0.85)
	_check(_events_of_type(forged_off_data["events"], "consumable_used").is_empty() and _events_of_type(forged_off_data["events"], "hero_attack").size() == 1, "battle consumable forged disabled: no consumable and normal attack")
	var forged_empty := _clone_hero("h002")
	(forged_empty["rpg"] as Dictionary).erase("inventory")
	forged_empty["hp"] = 30
	forged_empty["max_hp"] = 95
	forged_empty["rpg_consumables"] = {"item_restoration_draught": {"id": "item_restoration_draught", "name": "Подделка", "heal_dice": "99d99", "quantity": 99, "quantity_remaining": 99}}
	var forged_empty_data := _setup_battle([forged_empty], _combat_rules({"rpg_consumables_enabled": true}), 107, true)
	_check(not (forged_empty_data["battle"].party[0] as Dictionary).has("rpg_consumables"), "battle consumable forged no inventory: cleared")
	forged_empty_data["battle"].start()
	forged_empty_data["battle"].advance(0.85)
	_check(_events_of_type(forged_empty_data["events"], "consumable_used").is_empty(), "battle consumable forged no inventory: no consumable used")
	_check(_events_of_type(forged_empty_data["events"], "hero_attack").size() == 1, "battle consumable forged no inventory: normal attack")

	# --- Missing rule key defaults to enabled; both flags disabled clears state ---
	var default_rules := _combat_rules()
	default_rules.erase("rpg_consumables_enabled")
	var default_archer := _clone_hero("h002")
	default_archer["hp"] = 30
	default_archer["max_hp"] = 95
	default_archer["alive"] = true
	var default_data := _setup_battle([default_archer], default_rules, 117, true)
	var default_battle = default_data["battle"]
	default_battle.start()
	default_battle.advance(0.85)
	_check(_events_of_type(default_data["events"], "consumable_used").size() == 1, "battle consumable: missing rule key defaults to enabled")
	var both_off_hero := _warrior(2)
	both_off_hero["hp"] = 20
	both_off_hero["max_hp"] = 145
	both_off_hero["alive"] = true
	var both_off_data := _setup_battle([both_off_hero], _combat_rules({"rpg_abilities_enabled": false, "rpg_consumables_enabled": false}), 117, true)
	var both_off_battle = both_off_data["battle"]
	_check(not (both_off_battle.party[0] as Dictionary).has("rpg_abilities") and not (both_off_battle.party[0] as Dictionary).has("rpg_consumables"), "battle consumable: both flags off clears abilities and consumables")
	both_off_battle.start()
	both_off_battle.advance(0.85)
	_check(_events_of_type(both_off_data["events"], "ability_used").is_empty() and _events_of_type(both_off_data["events"], "consumable_used").is_empty(), "battle consumable: both flags off no ability or consumable events")
	_check(_events_of_type(both_off_data["events"], "hero_attack").size() == 1, "battle consumable: both flags off normal attack")

	# --- Zero/negative heal dice: no event, quantity and action preserved ---
	var zero_dice_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_dice_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["heal_dice"] = "1d4-4"
	var zero_dice_hero := _clone_hero("h002")
	zero_dice_hero["hp"] = 30
	zero_dice_hero["max_hp"] = 95
	zero_dice_hero["alive"] = true
	var zero_battle = BattleManager.new(119)
	var zero_dice_party: Array[Dictionary] = [zero_dice_hero]
	zero_battle.setup(zero_dice_party, 1, _combat_rules({"rpg_consumables_enabled": true}), zero_dice_catalogs)
	var zero_events: Array = []
	zero_battle.battle_event.connect(func(event: Dictionary) -> void:
		zero_events.append(event.duplicate(true))
	)
	zero_battle.start()
	zero_battle.advance(0.85)
	_check(_events_of_type(zero_events, "consumable_used").is_empty(), "battle consumable zero heal: no consumable event")
	_check(_events_of_type(zero_events, "hero_attack").size() == 1, "battle consumable zero heal: action not consumed")
	_check(int(((zero_battle.party[0] as Dictionary)["rpg_consumables"]["item_restoration_draught"] as Dictionary).get("quantity_remaining", -1)) == 1, "battle consumable zero heal: quantity preserved")

	# --- Determinism and formatter ---
	var det_a := _clone_hero("h002")
	det_a["hp"] = 30
	det_a["max_hp"] = 95
	det_a["alive"] = true
	var det_b := _clone_hero("h002")
	det_b["hp"] = 30
	det_b["max_hp"] = 95
	det_b["alive"] = true
	var det_run_a := _setup_battle([det_a], _combat_rules({"rpg_consumables_enabled": true}), 113, true)
	var det_run_b := _setup_battle([det_b], _combat_rules({"rpg_consumables_enabled": true}), 113, true)
	(det_run_a["battle"] as Object).start()
	(det_run_b["battle"] as Object).start()
	(det_run_a["battle"] as Object).advance(0.85)
	(det_run_b["battle"] as Object).advance(0.85)
	(det_run_a["battle"] as Object).advance(0.85)
	(det_run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(det_run_a["events"]) == JSON.stringify(det_run_b["events"]), "battle consumable: deterministic events")
	var potion_line: String = _formatter.format_battle_event({
		"type": "consumable_used",
		"actor": "Лайн",
		"item_name": "Настой восстановления",
		"heal": 6,
		"explanation": "Здоровье 32% не выше порога 40%."
	})
	_check(potion_line.contains("Лайн") and potion_line.contains("Настой восстановления"), "formatter consumable: actor and item")
	_check(potion_line.contains("Восстановлено HP: 6") and potion_line.contains("Здоровье 32%"), "formatter consumable: heal and explanation")
	var potion_fallback: String = _formatter.format_battle_event({"type": "consumable_used"})
	_check(potion_fallback.contains("Герой") and potion_fallback.contains("Предмет"), "formatter consumable: fallback")

func _test_consumable_usage() -> void:
	# Single potion use is recorded for the hero id and not duplicated afterwards.
	var archer := _clone_hero("h002")
	archer["hp"] = 30
	archer["max_hp"] = 95
	archer["alive"] = true
	var potion_data := _setup_battle([archer], _combat_rules({"rpg_consumables_enabled": true}), 101, true)
	var potion_battle = potion_data["battle"]
	_check(potion_battle.get_rpg_consumable_usage().is_empty(), "usage: empty before battle")
	potion_battle.start()
	potion_battle.advance(0.85)
	var usage: Dictionary = potion_battle.get_rpg_consumable_usage()
	_check(usage.size() == 1 and int((usage.get("h002", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "usage: single potion recorded")
	potion_battle.advance(0.85)
	potion_battle.advance(0.85)
	usage = potion_battle.get_rpg_consumable_usage()
	_check(int((usage.get("h002", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "usage: no extra use after depletion")
	# Getter returns a copy.
	usage["h002"]["item_restoration_draught"] = 99
	_check(int((potion_battle.get_rpg_consumable_usage().get("h002", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "usage: getter returns deep copy")
	# New setup resets usage.
	var reset_party: Array[Dictionary] = [_clone_hero("h002")]
	potion_battle.setup(reset_party, 1, _combat_rules({"rpg_consumables_enabled": true}), _catalogs)
	_check(potion_battle.get_rpg_consumable_usage().is_empty(), "usage: setup resets usage")

	# Stacked potions: two uses recorded for support.
	var support := _clone_hero("h004")
	support["hp"] = 20
	support["max_hp"] = 105
	support["alive"] = true
	var support_data := _setup_battle([support], _combat_rules({"rpg_consumables_enabled": true}), 103, true)
	var support_battle = support_data["battle"]
	support_battle.start()
	for _round in range(5):
		support_battle.advance(0.85)
	var support_usage: Dictionary = support_battle.get_rpg_consumable_usage()
	_check(support_usage.size() == 1 and int((support_usage.get("h004", {}) as Dictionary).get("item_restoration_draught", 0)) == 2, "usage: stacked potions recorded twice")

	# Zero heal, rollback rule and missing catalogs produce no usage.
	var zero_dice_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_dice_catalogs["items"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "item_restoration_draught":
			(entry as Dictionary)["heal_dice"] = "1d4-4"
	var zero_hero := _clone_hero("h002")
	zero_hero["hp"] = 30
	zero_hero["max_hp"] = 95
	zero_hero["alive"] = true
	var zero_battle = BattleManager.new(119)
	var zero_party: Array[Dictionary] = [zero_hero]
	zero_battle.setup(zero_party, 1, _combat_rules({"rpg_consumables_enabled": true}), zero_dice_catalogs)
	zero_battle.start()
	zero_battle.advance(0.85)
	_check(zero_battle.get_rpg_consumable_usage().is_empty(), "usage: zero heal produces no usage")
	var disabled_hero := _clone_hero("h002")
	disabled_hero["hp"] = 30
	disabled_hero["max_hp"] = 95
	var disabled_battle = BattleManager.new(101)
	var disabled_party: Array[Dictionary] = [disabled_hero]
	disabled_battle.setup(disabled_party, 1, _combat_rules({"rpg_consumables_enabled": false}), _catalogs)
	disabled_battle.start()
	disabled_battle.advance(0.85)
	_check(disabled_battle.get_rpg_consumable_usage().is_empty(), "usage: disabled rule produces no usage")
	var no_cat_hero := _clone_hero("h002")
	no_cat_hero["hp"] = 30
	no_cat_hero["max_hp"] = 95
	var no_cat_battle = BattleManager.new(101)
	var no_cat_party: Array[Dictionary] = [no_cat_hero]
	no_cat_battle.setup(no_cat_party, 1, _combat_rules({"rpg_consumables_enabled": true}), {})
	no_cat_battle.start()
	no_cat_battle.advance(0.85)
	_check(no_cat_battle.get_rpg_consumable_usage().is_empty(), "usage: missing catalogs produces no usage")

	# Hero id is normalized (trimmed) when recording usage.
	var spaced_archer := _clone_hero("h002")
	spaced_archer["id"] = " h002 "
	spaced_archer["hp"] = 30
	spaced_archer["max_hp"] = 95
	spaced_archer["alive"] = true
	var spaced_battle = BattleManager.new(121)
	var spaced_party: Array[Dictionary] = [spaced_archer]
	spaced_battle.setup(spaced_party, 1, _combat_rules({"rpg_consumables_enabled": true}), _catalogs)
	spaced_battle.start()
	spaced_battle.advance(0.85)
	var spaced_usage: Dictionary = spaced_battle.get_rpg_consumable_usage()
	_check(spaced_usage.size() == 1 and spaced_usage.has("h002") and int((spaced_usage.get("h002", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "usage: hero id trimmed")

	# Formatter line for spent consumables.
	_check(_formatter.format_consumable_spent({"hero_name": "Мира", "item_name": "Настой восстановления", "quantity": 2}) == "Мира: израсходовано «Настой восстановления» ×2.", "formatter spent: full line")
	_check(_formatter.format_consumable_spent({"quantity": 1}) == "Герой: израсходовано «Предмет» ×1.", "formatter spent: fallback names")
	_check(_formatter.format_consumable_spent({"hero_name": "Мира", "item_name": "Настой", "quantity": 0}) == "", "formatter spent: zero quantity hidden")

func _critical_warrior(keep_improved: bool) -> Dictionary:
	var hero := _hero_at_level("h001", 900)
	hero["hp"] = 145
	hero["max_hp"] = 145
	hero["alive"] = true
	var abilities: Array = hero["rpg"]["abilities"]
	abilities.erase("ability_action_surge")
	if not keep_improved:
		abilities.erase("ability_improved_critical")
		hero["rpg"]["subclass_id"] = null
	return hero

func _run_single_attack(hero: Dictionary, rules: Dictionary, seed_value: int, catalogs: Variant = null) -> Dictionary:
	var battle = BattleManager.new(seed_value)
	var hero_copy: Dictionary = hero.duplicate(true)
	var party: Array[Dictionary] = [hero_copy]
	var active_catalogs: Dictionary = _catalogs if typeof(catalogs) != TYPE_DICTIONARY else catalogs
	battle.setup(party, 1, rules, active_catalogs)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void:
		events.append(event.duplicate(true))
	)
	battle.start()
	battle.advance(0.85)
	var attacks := _events_of_type(events, "hero_attack")
	if attacks.is_empty():
		return {}
	return attacks[0]

func _find_critical_seed(hero: Dictionary, rules: Dictionary, desired_roll: int, limit: int = 400, catalogs: Variant = null) -> int:
	var hero_copy_for_rules: Dictionary = hero.duplicate(true)
	for candidate in range(1, limit + 1):
		var event := _run_single_attack(hero_copy_for_rules, rules, candidate, catalogs)
		if not event.is_empty() and int(event.get("critical_roll", 0)) == desired_roll:
			return candidate
	return 0

func _crit_catalogs_with_range(amount: Variant) -> Dictionary:
	var modified: Dictionary = _catalogs.duplicate(true)
	for entry in (modified["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_improved_critical":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("type", "")) == "critical_range":
					(effect as Dictionary)["amount"] = amount
	return modified

func _test_critical_hits() -> void:
	var crit_rules := _combat_rules({"rpg_critical_enabled": true})
	var improved := _critical_warrior(true)
	var plain := _critical_warrior(false)
	# Same seed produces the same d20 roll for both heroes (identical attack/defense/enemy).
	var seed_19 := _find_critical_seed(improved, crit_rules, 19)
	_check(seed_19 > 0, "critical: found seed with natural roll 19")
	if seed_19 > 0:
		var improved_19 := _run_single_attack(improved, crit_rules, seed_19)
		var plain_19 := _run_single_attack(plain, crit_rules, seed_19)
		_check(int(improved_19.get("critical_roll", 0)) == 19 and int(improved_19.get("critical_threshold", 0)) == 19 and bool(improved_19.get("critical", false)), "critical: improved critical crits on 19")
		_check(int(improved_19.get("damage", 0)) == 48, "critical: improved critical doubles damage on 19")
		_check(int(plain_19.get("critical_roll", 0)) == 19 and int(plain_19.get("critical_threshold", 0)) == 20 and not bool(plain_19.get("critical", false)), "critical: plain hero does not crit on 19")
		_check(not plain_19.has("critical"), "critical: non-critical event has no critical flag")
		_check(int(plain_19.get("damage", 0)) == 24, "critical: plain hero deals normal damage on 19")
	var seed_20 := _find_critical_seed(improved, crit_rules, 20)
	_check(seed_20 > 0, "critical: found seed with natural roll 20")
	if seed_20 > 0:
		var improved_20 := _run_single_attack(improved, crit_rules, seed_20)
		var plain_20 := _run_single_attack(plain, crit_rules, seed_20)
		_check(bool(improved_20.get("critical", false)) and int(improved_20.get("damage", 0)) == 48 and int(improved_20.get("critical_threshold", 0)) == 19, "critical: improved hero crits on 20")
		_check(bool(plain_20.get("critical", false)) and int(plain_20.get("damage", 0)) == 48 and int(plain_20.get("critical_threshold", 0)) == 20, "critical: any hero crits on natural 20")
	var seed_low := _find_critical_seed(improved, crit_rules, 5)
	_check(seed_low > 0, "critical: found seed with natural roll 5")
	if seed_low > 0:
		var improved_low := _run_single_attack(improved, crit_rules, seed_low)
		_check(not bool(improved_low.get("critical", false)) and int(improved_low.get("damage", 0)) == 24, "critical: low roll deals normal damage")
		_check(int(improved_low.get("critical_roll", 0)) == 5 and int(improved_low.get("critical_threshold", 0)) == 19, "critical: event exposes roll and threshold")

	# Rule disabled or absent: no critical rolls at all, even on natural 20.
	var disabled_rules := _combat_rules({"rpg_critical_enabled": false})
	if seed_20 > 0:
		var disabled_event := _run_single_attack(improved, disabled_rules, seed_20)
		_check(not disabled_event.has("critical_roll") and not disabled_event.has("critical") and int(disabled_event.get("damage", 0)) == 24, "critical: disabled rule produces no crit fields")
	var missing_rules := _combat_rules()
	missing_rules.erase("rpg_critical_enabled")
	if seed_20 > 0:
		var missing_event := _run_single_attack(improved, missing_rules, seed_20)
		_check(not missing_event.has("critical_roll") and not missing_event.has("critical") and int(missing_event.get("damage", 0)) == 24, "critical: missing rule key defaults to disabled")
	# Abilities disabled: improved critical passive is off, threshold reverts to 20.
	var abilities_off_rules := _combat_rules({"rpg_critical_enabled": true, "rpg_abilities_enabled": false})
	if seed_19 > 0:
		var abilities_off_event := _run_single_attack(improved, abilities_off_rules, seed_19)
		_check(int(abilities_off_event.get("critical_roll", 0)) == 19 and int(abilities_off_event.get("critical_threshold", 0)) == 20 and not bool(abilities_off_event.get("critical", false)) and int(abilities_off_event.get("damage", 0)) == 24, "critical: improved passive requires abilities enabled")

	# Critical doubles passive damage bonus as part of total damage (archer slayer on wounded target).
	var archer3 := _hero_at_level("h002", 900)
	archer3["hp"] = 95
	archer3["max_hp"] = 95
	archer3["alive"] = true
	var crit_slayer_seed := 0
	for candidate in range(1, 600):
		var battle = BattleManager.new(candidate)
		var archer_copy: Dictionary = archer3.duplicate(true)
		var party: Array[Dictionary] = [archer_copy]
		battle.setup(party, 1, crit_rules, _catalogs)
		var events: Array = []
		battle.battle_event.connect(func(event: Dictionary) -> void:
			events.append(event.duplicate(true))
		)
		battle.start()
		battle.advance(0.85)
		battle.advance(0.85)
		var attacks := _events_of_type(events, "hero_attack")
		if attacks.size() >= 2 and int((attacks[1] as Dictionary).get("critical_roll", 0)) == 20 and int((attacks[1] as Dictionary).get("passive_bonus", 0)) >= 1:
			crit_slayer_seed = candidate
			var second_attack: Dictionary = attacks[1]
			var expected_damage := (29 + int(second_attack.get("passive_bonus", 0))) * 2
			_check(bool(second_attack.get("critical", false)) and int(second_attack.get("critical_threshold", 0)) == 20, "critical: archer crits on natural 20")
			_check(int(second_attack.get("damage", 0)) == expected_damage, "critical: doubles base damage plus passive bonus")
			_check(int(second_attack.get("passive_bonus", 0)) >= 1, "critical: passive bonus preserved in event")
			break
	_check(crit_slayer_seed > 0, "critical: found seed for critical with slayer bonus")
	# First attack on full-hp enemy had no slayer bonus, so a critical there doubles only base damage.
	var seed_20_slayer := _find_critical_seed(archer3, crit_rules, 20)
	if seed_20_slayer > 0:
		var first_event := _run_single_attack(archer3, crit_rules, seed_20_slayer)
		_check(bool(first_event.get("critical", false)) and not first_event.has("passive_bonus") and int(first_event.get("damage", 0)) == 58, "critical: full-hp target crit doubles base damage only")

	# Determinism with criticals enabled.
	if crit_slayer_seed > 0:
		var det_a := _hero_at_level("h002", 900)
		var det_b := _hero_at_level("h002", 900)
		var run_a = BattleManager.new(crit_slayer_seed)
		var run_b = BattleManager.new(crit_slayer_seed)
		var party_a: Array[Dictionary] = [det_a]
		var party_b: Array[Dictionary] = [det_b]
		run_a.setup(party_a, 1, crit_rules, _catalogs)
		run_b.setup(party_b, 1, crit_rules, _catalogs)
		var events_a: Array = []
		var events_b: Array = []
		run_a.battle_event.connect(func(event: Dictionary) -> void:
			events_a.append(event.duplicate(true))
		)
		run_b.battle_event.connect(func(event: Dictionary) -> void:
			events_b.append(event.duplicate(true))
		)
		run_a.start()
		run_b.start()
		run_a.advance(0.85)
		run_b.advance(0.85)
		run_a.advance(0.85)
		run_b.advance(0.85)
		_check(JSON.stringify(events_a) == JSON.stringify(events_b), "critical: deterministic events with criticals")

	# critical_range whitelist 15..20 (invalid values keep threshold 20; 15 works).
	var seed_15 := _find_critical_seed(improved, crit_rules, 15)
	_check(seed_15 > 0, "critical range: found seed with natural roll 15")
	if seed_15 > 0:
		for bad_range in [2, 14, 21, "19", 19.5, null]:
			var bad_catalogs := _crit_catalogs_with_range(bad_range)
			var bad_event := _run_single_attack(improved, crit_rules, seed_15, bad_catalogs)
			_check(int(bad_event.get("critical_roll", 0)) == 15 and int(bad_event.get("critical_threshold", 0)) == 20 and not bool(bad_event.get("critical", false)) and int(bad_event.get("damage", 0)) == 24, "critical range: invalid range %s ignored (threshold 20)" % str(bad_range))
		var range_15_catalogs := _crit_catalogs_with_range(15)
		var range_15_event := _run_single_attack(improved, crit_rules, seed_15, range_15_catalogs)
		_check(int(range_15_event.get("critical_threshold", 0)) == 15 and bool(range_15_event.get("critical", false)) and int(range_15_event.get("damage", 0)) == 48, "critical range: whitelisted range 15 crits on 15")
	# Forged improved critical passive is not accepted from input.
	if seed_19 > 0:
		var forged_rules_hero := plain.duplicate(true)
		forged_rules_hero["rpg_passives"] = _forged_passives()
		var forged_rules_event := _run_single_attack(forged_rules_hero, crit_rules, seed_19)
		_check(int(forged_rules_event.get("critical_roll", 0)) == 19 and int(forged_rules_event.get("critical_threshold", 0)) == 20 and not bool(forged_rules_event.get("critical", false)), "critical: forged improved critical passive rejected")

	# Critical applies to action surge attacks as well.
	var surge_hero := _warrior(2)
	surge_hero["hp"] = 145
	surge_hero["max_hp"] = 145
	surge_hero["alive"] = true
	var surge_crit_seed := 0
	for candidate in range(1, 400):
		var surge_battle = BattleManager.new(candidate)
		var surge_copy: Dictionary = surge_hero.duplicate(true)
		var surge_party: Array[Dictionary] = [surge_copy]
		surge_battle.setup(surge_party, 1, crit_rules, _catalogs)
		var surge_events: Array = []
		surge_battle.battle_event.connect(func(event: Dictionary) -> void:
			surge_events.append(event.duplicate(true))
		)
		surge_battle.start()
		surge_battle.advance(0.85)
		var surge_attacks := _events_of_type(surge_events, "hero_attack")
		if surge_attacks.size() >= 2 and (int((surge_attacks[0] as Dictionary).get("critical_roll", 0)) == 20 or int((surge_attacks[1] as Dictionary).get("critical_roll", 0)) == 20):
			surge_crit_seed = candidate
			_check(int((surge_attacks[0] as Dictionary).get("critical_roll", 0)) != 0 and int((surge_attacks[1] as Dictionary).get("critical_roll", 0)) != 0, "critical surge: both surge and normal attack roll d20")
			var any_crit := false
			for attack_event in surge_attacks:
				if bool((attack_event as Dictionary).get("critical", false)):
					any_crit = true
					_check(int((attack_event as Dictionary).get("damage", 0)) == 46, "critical surge: critical attack doubles warrior damage")
			_check(any_crit, "critical surge: critical attack found among surge attacks")
			break
	_check(surge_crit_seed > 0, "critical surge: found seed with critical action surge attack")

	# Critical applies to extra_attack as well (archer 5 with extra attack and slayer).
	var archer5_crit := _hero_at_level("h002", 6500)
	archer5_crit["hp"] = 95
	archer5_crit["max_hp"] = 95
	archer5_crit["alive"] = true
	var extra_crit_seed := 0
	for candidate in range(1, 600):
		var extra_battle = BattleManager.new(candidate)
		var extra_copy: Dictionary = archer5_crit.duplicate(true)
		var extra_party: Array[Dictionary] = [extra_copy]
		extra_battle.setup(extra_party, 1, crit_rules, _catalogs)
		var extra_events: Array = []
		extra_battle.battle_event.connect(func(event: Dictionary) -> void:
			extra_events.append(event.duplicate(true))
		)
		extra_battle.start()
		extra_battle.advance(0.85)
		var extra_attacks := _events_of_type(extra_events, "hero_attack")
		if extra_attacks.size() >= 2 and int((extra_attacks[1] as Dictionary).get("critical_roll", 0)) == 20 and int((extra_attacks[1] as Dictionary).get("passive_bonus", 0)) >= 1:
			extra_crit_seed = candidate
			var extra_second: Dictionary = extra_attacks[1]
			_check(bool(extra_second.get("critical", false)) and int(extra_second.get("damage", 0)) == (31 + int(extra_second.get("passive_bonus", 0))) * 2, "critical extra attack: critical doubles damage with slayer bonus")
			_check(int((extra_attacks[0] as Dictionary).get("critical_roll", 0)) != 0, "critical extra attack: first attack also rolls d20")
			break
	_check(extra_crit_seed > 0, "critical extra attack: found seed with critical follow-up attack")

	# Enemy attacks never crit even with criticals enabled.
	var enemy_rules := _combat_rules({"rpg_critical_enabled": true, "enemy_attack_base": 5})
	var enemy_hero := _clone_hero("h002")
	enemy_hero["hp"] = 95
	enemy_hero["max_hp"] = 95
	enemy_hero["alive"] = true
	var enemy_battle = BattleManager.new(7)
	var enemy_party: Array[Dictionary] = [enemy_hero]
	enemy_battle.setup(enemy_party, 1, enemy_rules, _catalogs)
	var enemy_events: Array = []
	enemy_battle.battle_event.connect(func(event: Dictionary) -> void:
		enemy_events.append(event.duplicate(true))
	)
	enemy_battle.start()
	enemy_battle.advance(0.85)
	enemy_battle.advance(0.85)
	var enemy_attacks := _events_of_type(enemy_events, "enemy_attack")
	_check(enemy_attacks.size() >= 1, "critical enemy: enemy attacks present")
	for enemy_attack in enemy_attacks:
		var enemy_dict: Dictionary = enemy_attack
		_check(not enemy_dict.has("critical") and not enemy_dict.has("critical_roll") and int(enemy_dict.get("damage", 0)) == 2, "critical enemy: enemy attack has no crit fields and normal damage")

	# Formatter marks critical hits without changing normal lines.
	var crit_line: String = _formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Враг", "damage": 44, "critical": true})
	_check(crit_line.contains("44 урона") and crit_line.contains("Крит!"), "formatter critical: crit marker shown")
	var normal_line: String = _formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Враг", "damage": 22})
	_check(not normal_line.contains("Крит!"), "formatter critical: normal attack has no crit marker")

func _test_spells() -> void:
	# --- spell_state ---
	var mage := _clone_hero("h003")
	var mage_state: Dictionary = _combat.spell_state(mage, _catalogs)
	var mage_spells: Dictionary = mage_state.get("spells", {})
	_check(mage_spells.has("spell_ember_bolt") and mage_spells.has("spell_cinder_fan") and mage_spells.has("spell_warding_veil"), "spells state: mage has ember bolt, cinder fan and warding veil")
	var mage_veil: Dictionary = mage_spells.get("spell_warding_veil", {})
	_check(int(mage_veil.get("level", -1)) == 1 and String(mage_veil.get("casting_time", "")) == "reaction" and int(mage_veil.get("defense_bonus", 0)) == 5, "spells state: warding veil reaction defense bonus 5")
	_check(int((mage_spells.get("spell_ember_bolt", {}) as Dictionary).get("defense_bonus", -1)) == 0, "spells state: action spells have zero defense bonus")
	_check(int((mage_state.get("slots_remaining", {}) as Dictionary).get("1", 0)) == 2 and int((mage_state.get("slots_max", {}) as Dictionary).get("1", 0)) == 2, "spells state: level 1 slots 2")
	_check(String(mage_state.get("casting_ability", "")) == "INT" and int(mage_state.get("casting_modifier", 0)) == 2, "spells state: mage casting INT +2")
	_check(String((mage_spells.get("spell_ember_bolt", {}) as Dictionary).get("damage_dice", "")) == "1d10" and int((mage_spells.get("spell_ember_bolt", {}) as Dictionary).get("level", -1)) == 0, "spells state: ember bolt cantrip data")
	_check(String((mage_spells.get("spell_cinder_fan", {}) as Dictionary).get("damage_dice", "")) == "3d6" and int((mage_spells.get("spell_cinder_fan", {}) as Dictionary).get("level", -1)) == 1, "spells state: cinder fan data")
	var support := _clone_hero("h004")
	var support_state: Dictionary = _combat.spell_state(support, _catalogs)
	var support_spells: Dictionary = support_state.get("spells", {})
	_check(support_spells.size() == 4 and support_spells.has("spell_mending_light") and support_spells.has("spell_warding_veil") and support_spells.has("spell_shield_of_faith") and support_spells.has("spell_guiding_bolt"), "spells state: support knows mending light, warding veil, shield of faith and guiding bolt")
	_check(String(support_state.get("casting_ability", "")) == "WIS" and int(support_state.get("casting_modifier", 0)) == 3, "spells state: support casting WIS +3")
	_check(String((support_spells.get("spell_mending_light", {}) as Dictionary).get("healing_dice", "")) == "1d8", "spells state: mending light healing dice")
	var shield_spell_state: Dictionary = support_spells.get("spell_shield_of_faith", {})
	_check(String(shield_spell_state.get("casting_time", "")) == "action" and String(shield_spell_state.get("condition_target", "")) == "self", "spells state: shield of faith action self condition")
	var shield_conditions: Array = shield_spell_state.get("conditions", [])
	_check(shield_conditions.size() == 1 and String((shield_conditions[0] as Dictionary).get("id", "")) == "condition_shielded" and int((shield_conditions[0] as Dictionary).get("defense_bonus", 0)) == 2 and int((shield_conditions[0] as Dictionary).get("duration_rounds", 0)) == 10, "spells state: shield of faith applies shielded +2 defense 10 rounds")
	var guided_spell_state: Dictionary = support_spells.get("spell_guiding_bolt", {})
	_check(String(guided_spell_state.get("damage_dice", "")) == "4d6" and String(guided_spell_state.get("condition_target", "")) == "enemy", "spells state: guiding bolt 4d6 enemy condition")
	var guided_conditions: Array = guided_spell_state.get("conditions", [])
	_check(guided_conditions.size() == 1 and String((guided_conditions[0] as Dictionary).get("id", "")) == "condition_helped" and bool((guided_conditions[0] as Dictionary).get("attack_advantage", false)) and int((guided_conditions[0] as Dictionary).get("duration_rounds", 0)) == 0, "spells state: guiding bolt applies helped advantage until consumed")
	var conditions_off_state: Dictionary = _combat.spell_state(support, _catalogs, {"conditions_enabled": false})
	var conditions_off_spells: Dictionary = conditions_off_state.get("spells", {})
	_check(conditions_off_spells.size() == 2 and conditions_off_spells.has("spell_mending_light") and conditions_off_spells.has("spell_warding_veil"), "spells state: conditions disabled skips condition spells")
	_check(_combat.spell_state(_clone_hero("h001"), _catalogs).is_empty(), "spells state: warrior non-caster empty")
	var invalid_mage := _clone_hero("h003")
	(invalid_mage["rpg"] as Dictionary).erase("race_id")
	_check(_combat.spell_state(invalid_mage, _catalogs).is_empty(), "spells state: invalid rpg empty")
	_check(_combat.spell_state(mage, {}).is_empty(), "spells state: empty catalogs empty")
	var expected_slots_20 := {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 2, "7": 2, "8": 1, "9": 1}
	var mage20 := _hero_at_level("h003", 355000)
	var mage20_state: Dictionary = _combat.spell_state(mage20, _catalogs)
	_check((mage20_state.get("slots_max", {}) as Dictionary) == expected_slots_20 and (mage20_state.get("slots_remaining", {}) as Dictionary) == expected_slots_20, "spells state: level 20 mage slots 1..9 full vector")
	var support20 := _hero_at_level("h004", 355000)
	var support20_state: Dictionary = _combat.spell_state(support20, _catalogs)
	_check((support20_state.get("slots_max", {}) as Dictionary) == expected_slots_20 and (support20_state.get("slots_remaining", {}) as Dictionary) == expected_slots_20, "spells state: level 20 support slots 1..9 full vector")
	_check(int(mage20.get("level", 0)) == 20 and int(support20.get("level", 0)) == 20, "spells state: level 20 fixtures reached")
	var bad_dice_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_dice_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_ember_bolt":
			(entry as Dictionary)["damage_dice"] = "bad"
	var bad_dice_state: Dictionary = _combat.spell_state(mage, bad_dice_catalog)
	_check(not (bad_dice_state.get("spells", {}) as Dictionary).has("spell_ember_bolt") and (bad_dice_state.get("spells", {}) as Dictionary).has("spell_cinder_fan"), "spells state: invalid dice spell skipped")
	var state_snapshot := JSON.stringify(mage_state)
	_check(JSON.stringify(_combat.spell_state(mage, _catalogs)) == state_snapshot and JSON.stringify(mage_state) == state_snapshot, "spells state: independent per call")

	# --- choose_rpg_spell ---
	var enemy_one: Dictionary = {"id": "e0", "name": "Манекен", "hp": 100, "max_hp": 100, "attack": 5, "defense": 0, "alive": true}
	var enemies_one: Array[Dictionary] = [enemy_one]
	var enemies_two: Array[Dictionary] = [enemy_one.duplicate(true), {"id": "e1", "name": "Манекен 2", "hp": 100, "max_hp": 100, "attack": 5, "defense": 0, "alive": true}]
	mage["hp"] = 82
	mage["max_hp"] = 82
	mage["alive"] = true
	var mage_choice: Dictionary = _decision.choose_rpg_spell(mage, [], enemies_one, {"spells": mage_state})
	_check(String(mage_choice.get("action", "")) == "spell" and String(mage_choice.get("spell_id", "")) == "spell_ember_bolt" and String(mage_choice.get("category", "")) == "damage" and not bool(mage_choice.get("area", true)), "spell decision: mage uses ember bolt on single enemy")
	_check(String(mage_choice.get("reason", "")) == "spell_attack" and String(mage_choice.get("explanation", "")).contains("Уголёк"), "spell decision: ember bolt reason and explanation")
	var mage_area: Dictionary = _decision.choose_rpg_spell(mage, [], enemies_two, {"spells": mage_state})
	_check(String(mage_area.get("spell_id", "")) == "spell_cinder_fan" and bool(mage_area.get("area", false)) and int(mage_area.get("spell_level", -1)) == 1, "spell decision: mage uses cinder fan on two enemies")
	_check(String(mage_area.get("reason", "")) == "area_advantage" and String(mage_area.get("explanation", "")).contains("2"), "spell decision: cinder fan reason")
	var no_slots_state: Dictionary = mage_state.duplicate(true)
	no_slots_state["slots_remaining"] = {}
	_check(String(_decision.choose_rpg_spell(mage, [], enemies_two, {"spells": no_slots_state}).get("spell_id", "")) == "spell_ember_bolt", "spell decision: no slots falls back to cantrip")
	var only_cinder_state: Dictionary = mage_state.duplicate(true)
	(only_cinder_state["spells"] as Dictionary).erase("spell_ember_bolt")
	_check(String(_decision.choose_rpg_spell(mage, [], enemies_one, {"spells": only_cinder_state}).get("spell_id", "")) == "spell_cinder_fan", "spell decision: cinder fan fallback for single enemy")
	_check(String(_decision.choose_rpg_spell(mage, [], [], {"spells": mage_state}).get("action", "")) == "none", "spell decision: no enemies does nothing")
	var dead_mage := mage.duplicate(true)
	dead_mage["alive"] = false
	_check(String(_decision.choose_rpg_spell(dead_mage, [], enemies_one, {"spells": mage_state}).get("action", "")) == "none", "spell decision: dead actor does nothing")
	var empty_spell_choice: Dictionary = _decision.choose_rpg_spell(mage, [], enemies_one, {})
	_check(String(empty_spell_choice.get("action", "")) == "none" and String(empty_spell_choice.get("reason", "")) == "no_spell", "spell decision: empty result shape")

	support["hp"] = 40
	support["max_hp"] = 105
	support["alive"] = true
	var support_choice: Dictionary = _decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state})
	_check(String(support_choice.get("action", "")) == "spell" and String(support_choice.get("spell_id", "")) == "spell_mending_light" and String(support_choice.get("category", "")) == "heal", "spell decision: wounded support heals")
	_check(String(support_choice.get("reason", "")) == "wounded_self" and String(support_choice.get("explanation", "")) == "Здоровье 38% не выше порога 50%.", "spell decision: mending light explanation")
	support["hp"] = 53
	support.erase("rpg_conditions")
	var support_buff: Dictionary = _decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state})
	_check(String(support_buff.get("action", "")) == "spell" and String(support_buff.get("spell_id", "")) == "spell_shield_of_faith" and String(support_buff.get("category", "")) == "buff" and String(support_buff.get("reason", "")) == "defense_buff", "spell decision: healthy support casts shield of faith")
	_check(String(support_buff.get("explanation", "")).contains("Щит веры"), "spell decision: shield of faith explanation")
	_check(is_equal_approx(float(support_buff.get("score", 0.0)), 96.0), "spell decision: shield of faith score above area spell")
	support["rpg_conditions"] = {"condition_shielded": null}
	_check(String(_decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state}).get("spell_id", "")) == "spell_shield_of_faith", "spell decision: null condition entry is not an active shield")
	support["rpg_conditions"] = {"condition_shielded": {}}
	_check(String(_decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state}).get("spell_id", "")) == "spell_shield_of_faith", "spell decision: empty condition entry is not an active shield")
	support["rpg_conditions"] = {"condition_shielded": {"id": "condition_shielded", "remaining_rounds": 7}}
	var support_guided: Dictionary = _decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state})
	_check(String(support_guided.get("action", "")) == "spell" and String(support_guided.get("spell_id", "")) == "spell_guiding_bolt" and String(support_guided.get("category", "")) == "damage" and String(support_guided.get("reason", "")) == "guided_strike" and not bool(support_guided.get("area", true)), "spell decision: shielded support casts guiding bolt")
	_check(String(support_guided.get("explanation", "")).contains("Путеводный луч"), "spell decision: guiding bolt explanation")
	support.erase("rpg_conditions")
	support["hp"] = 40
	var support_override: Dictionary = _decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_state, "spell_heal_threshold": 0.3})
	_check(String(support_override.get("spell_id", "")) == "spell_shield_of_faith", "spell decision: spell heal threshold override falls through to shield of faith")
	var support_no_slots: Dictionary = support_state.duplicate(true)
	support_no_slots["slots_remaining"] = {}
	support.erase("rpg_conditions")
	_check(String(_decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_no_slots}).get("action", "")) == "none", "spell decision: support without slots does nothing")
	support["hp"] = 53
	support["rpg_conditions"] = {"condition_shielded": {"id": "condition_shielded", "remaining_rounds": 5}}
	var support_no_slots_guard: Dictionary = support_state.duplicate(true)
	support_no_slots_guard["slots_remaining"] = {"1": 0}
	_check(String(_decision.choose_rpg_spell(support, [], enemies_one, {"spells": support_no_slots_guard}).get("action", "")) == "none", "spell decision: active shield with zero slots does nothing")
	support.erase("rpg_conditions")

	# --- Battle: mage ember bolt (cantrip, no slot) ---
	var spell_rules := _combat_rules({"rpg_spells_enabled": true})
	var mage_hero := _clone_hero("h003")
	mage_hero["hp"] = 82
	mage_hero["max_hp"] = 82
	mage_hero["alive"] = true
	var bolt_data := _setup_battle([mage_hero], spell_rules, 141, true)
	var bolt_battle = bolt_data["battle"]
	bolt_battle.start()
	bolt_battle.advance(0.85)
	var bolt_events := _events_of_type(bolt_data["events"], "spell_cast")
	_check(bolt_events.size() == 1, "battle spell: one ember bolt cast")
	if bolt_events.size() == 1:
		var bolt_event: Dictionary = bolt_events[0]
		_check(String(bolt_event.get("spell_id", "")) == "spell_ember_bolt" and String(bolt_event.get("category", "")) == "damage", "battle spell: ember bolt id/category")
		_check(String(bolt_event.get("actor", "")) == "Элвин", "battle spell: mage actor name")
		var bolt_damage := int(bolt_event.get("damage", 0))
		_check(bolt_damage >= 32 and bolt_damage <= 41, "battle spell: ember bolt damage base+1d10")
		_check(int(bolt_event.get("target_hp", -1)) == 1000 - bolt_damage, "battle spell: target hp reduced")
		_check(int(bolt_event.get("slot_remaining", 0)) == -1, "battle spell: cantrip uses no slot")
		_check(not String(bolt_event.get("explanation", "")).is_empty(), "battle spell: explanation present")
	_check(_events_of_type(bolt_data["events"], "hero_attack").is_empty(), "battle spell: spell replaces normal attack")
	_check(int(bolt_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "battle spell: cantrip keeps slots")
	_check(not mage_hero.has("rpg_spells"), "battle spell: source hero unaffected")
	bolt_battle.advance(0.85)
	_check(_events_of_type(bolt_data["events"], "spell_cast").size() == 2, "battle spell: cantrip repeats next round")
	_check(int(bolt_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "battle spell: cantrip repeats without slots")

	# --- Battle: mage cinder fan (area, consumes slot, then cantrip when depleted) ---
	# Способности отключены: проверяется именно исчерпание ячеек без «Магического восстановления».
	var aoe_rules := _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": false,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 1000,
		"enemy_names": ["Цель A", "Цель B"]
	})
	var mage_aoe := _clone_hero("h003")
	mage_aoe["hp"] = 82
	mage_aoe["max_hp"] = 82
	mage_aoe["alive"] = true
	var aoe_data := _setup_battle([mage_aoe], aoe_rules, 143, true)
	var aoe_battle = aoe_data["battle"]
	aoe_battle.start()
	aoe_battle.advance(0.85)
	var aoe_events := _events_of_type(aoe_data["events"], "spell_cast")
	_check(aoe_events.size() == 2, "battle spell: cinder fan hits both enemies")
	if aoe_events.size() == 2:
		var first_hit: Dictionary = aoe_events[0]
		var second_hit: Dictionary = aoe_events[1]
		_check(String(first_hit.get("spell_id", "")) == "spell_cinder_fan" and bool(first_hit.get("area", false)) and bool(second_hit.get("area", false)), "battle spell: cinder fan area flags")
		_check(String(first_hit.get("target_id", "")) != String(second_hit.get("target_id", "")), "battle spell: cinder fan targets differ")
		var first_damage := int(first_hit.get("damage", 0))
		var second_damage := int(second_hit.get("damage", 0))
		_check(first_damage >= 34 and first_damage <= 49 and second_damage >= 34 and second_damage <= 49, "battle spell: cinder fan damage base+3d6")
		_check(first_damage == second_damage, "battle spell: cinder fan rolls damage dice once")
		_check(int(first_hit.get("slot_remaining", -1)) == 1 and int(second_hit.get("slot_remaining", -1)) == 1, "battle spell: cinder fan consumes one slot")
	_check(int(aoe_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 1, "battle spell: cinder fan slot remaining 1")
	aoe_battle.advance(0.85)
	_check(_events_of_type(aoe_data["events"], "spell_cast").size() == 4, "battle spell: cinder fan cast again with second slot")
	_check(int(aoe_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "battle spell: cinder fan slots depleted")
	aoe_battle.advance(0.85)
	var after_aoe_events := _events_of_type(aoe_data["events"], "spell_cast")
	_check(after_aoe_events.size() == 5 and String((after_aoe_events[4] as Dictionary).get("spell_id", "")) == "spell_ember_bolt", "battle spell: no slots falls back to ember bolt")

	# --- Battle: support healing spell after mending prayer uses depleted ---
	var support_battle_hero := _clone_hero("h004")
	support_battle_hero["hp"] = 40
	support_battle_hero["max_hp"] = 105
	support_battle_hero["alive"] = true
	var support_spell_data := _setup_battle([support_battle_hero], spell_rules, 147, true)
	var support_spell_battle = support_spell_data["battle"]
	support_spell_battle.start()
	for _round in range(6):
		support_spell_battle.advance(0.85)
	_check(_events_of_type(support_spell_data["events"], "ability_used").size() == 2, "battle spell: mending prayer used first twice")
	var heal_spells := _events_of_type(support_spell_data["events"], "spell_cast")
	_check(heal_spells.size() >= 1 and heal_spells.size() <= 2, "battle spell: support casts mending light after prayer depleted")
	var all_heals_valid := true
	for heal_spell in heal_spells:
		var heal_event: Dictionary = heal_spell
		var heal_value := int(heal_event.get("heal", 0))
		if String(heal_event.get("spell_id", "")) != "spell_mending_light" or String(heal_event.get("category", "")) != "heal" or heal_value < 4 or heal_value > 11:
			all_heals_valid = false
	_check(all_heals_valid, "battle spell: mending light id/category and heal 1d8+3")
	if heal_spells.size() >= 1:
		_check(int((heal_spells[0] as Dictionary).get("slot_remaining", -1)) == 1, "battle spell: mending light consumes slot")
	var support_attacks := _events_of_type(support_spell_data["events"], "hero_attack").size()
	_check(support_attacks == 6 - 2 - heal_spells.size(), "battle spell: support attacks on rounds without actions")
	_check(int(support_spell_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2 - heal_spells.size(), "battle spell: support slots decremented per heal")

	# --- Rollback / missing key / independence from abilities rule ---
	var disabled_mage := _clone_hero("h003")
	disabled_mage["alive"] = true
	var disabled_data := _setup_battle([disabled_mage], _combat_rules({"rpg_spells_enabled": false}), 151, true)
	var disabled_battle = disabled_data["battle"]
	_check(not (disabled_battle.party[0] as Dictionary).has("rpg_spells"), "battle spell rollback: no spell state")
	disabled_battle.start()
	disabled_battle.advance(0.85)
	_check(_events_of_type(disabled_data["events"], "spell_cast").is_empty(), "battle spell rollback: no spell events")
	_check(_events_of_type(disabled_data["events"], "hero_attack").size() == 1, "battle spell rollback: normal attack")
	var missing_rules := _combat_rules()
	missing_rules.erase("rpg_spells_enabled")
	var missing_mage := _clone_hero("h003")
	missing_mage["alive"] = true
	var missing_data := _setup_battle([missing_mage], missing_rules, 151, true)
	_check(not (missing_data["battle"].party[0] as Dictionary).has("rpg_spells"), "battle spell: missing rule key defaults to disabled")
	var abilities_off_mage := _clone_hero("h003")
	abilities_off_mage["alive"] = true
	var abilities_off_data := _setup_battle([abilities_off_mage], _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false}), 151, true)
	abilities_off_data["battle"].start()
	abilities_off_data["battle"].advance(0.85)
	_check(_events_of_type(abilities_off_data["events"], "spell_cast").size() == 1, "battle spell: works independently of abilities rule")
	var no_cat_mage := _clone_hero("h003")
	no_cat_mage["alive"] = true
	var no_cat_data := _setup_battle([no_cat_mage], spell_rules, 151, false)
	_check(not (no_cat_data["battle"].party[0] as Dictionary).has("rpg_spells"), "battle spell no catalogs: no spell state")

	# --- Forged spell state is cleared/replaced ---
	var forged_state := {
		"spells": {
			"spell_ember_bolt": {"id": "spell_ember_bolt", "name": "Подделка", "level": 0, "damage_dice": "99d99"},
			"spell_forbidden": {"id": "spell_forbidden", "name": "Подделка", "level": 0, "damage_dice": "99d99"}
		},
		"slots_remaining": {"1": 99},
		"casting_modifier": 99
	}
	var forged_mage := _clone_hero("h003")
	forged_mage["alive"] = true
	forged_mage["rpg_spells"] = forged_state
	var forged_data := _setup_battle([forged_mage], spell_rules, 153, true)
	var forged_battle = forged_data["battle"]
	var derived_spells: Dictionary = (forged_battle.party[0] as Dictionary).get("rpg_spells", {})
	_check(String(((derived_spells.get("spells", {}) as Dictionary).get("spell_ember_bolt", {}) as Dictionary).get("name", "")) == "Уголёк", "battle spell forged: state replaced by catalog")
	_check(int((derived_spells.get("slots_remaining", {}) as Dictionary).get("1", -1)) == 2 and int(derived_spells.get("casting_modifier", -1)) == 2, "battle spell forged: slots and modifier from catalog")
	forged_battle.start()
	forged_battle.advance(0.85)
	var forged_spell_events := _events_of_type(forged_data["events"], "spell_cast")
	_check(forged_spell_events.size() == 1 and int((forged_spell_events[0] as Dictionary).get("damage", 0)) >= 32 and int((forged_spell_events[0] as Dictionary).get("damage", 0)) <= 41 and String((forged_spell_events[0] as Dictionary).get("spell_id", "")) == "spell_ember_bolt", "battle spell forged: only catalog spell used with bounded damage")
	var forged_warrior := _clone_hero("h001")
	forged_warrior["alive"] = true
	forged_warrior["hp"] = 145
	forged_warrior["rpg_spells"] = forged_state
	var forged_warrior_data := _setup_battle([forged_warrior], spell_rules, 153, true)
	_check(not (forged_warrior_data["battle"].party[0] as Dictionary).has("rpg_spells"), "battle spell forged: non-caster forged state cleared")
	forged_warrior_data["battle"].start()
	forged_warrior_data["battle"].advance(0.85)
	_check(_events_of_type(forged_warrior_data["events"], "spell_cast").is_empty(), "battle spell forged: non-caster casts nothing")

	# --- Victory by spell ---
	var lethal_rules := _combat_rules({"rpg_spells_enabled": true, "enemy_hp_base": 10})
	var lethal_mage := _clone_hero("h003")
	lethal_mage["alive"] = true
	var lethal_data := _setup_battle([lethal_mage], lethal_rules, 157, true)
	var lethal_battle = lethal_data["battle"]
	var finishes: Array = []
	lethal_battle.battle_finished.connect(func(victory: bool) -> void:
		finishes.append(victory)
	)
	lethal_battle.start()
	lethal_battle.advance(0.85)
	_check(_events_of_type(lethal_data["events"], "spell_cast").size() == 1, "battle spell kill: spell cast once")
	_check(_events_of_type(lethal_data["events"], "enemy_defeated").size() == 1, "battle spell kill: enemy defeated once")
	_check(bool(lethal_battle.finished) and finishes == [true], "battle spell kill: victory emitted once")
	_check(_events_of_type(lethal_data["events"], "enemy_attack").is_empty(), "battle spell kill: no enemy phase after last enemy dies")

	# --- Determinism and formatter ---
	var det_a := _clone_hero("h003")
	det_a["alive"] = true
	var det_b := _clone_hero("h003")
	det_b["alive"] = true
	var run_a := _setup_battle([det_a], aoe_rules, 159, true)
	var run_b := _setup_battle([det_b], aoe_rules, 159, true)
	(run_a["battle"] as Object).start()
	(run_b["battle"] as Object).start()
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(run_a["events"]) == JSON.stringify(run_b["events"]), "battle spell: deterministic events")
	var damage_line: String = _formatter.format_battle_event({"type": "spell_cast", "actor": "Элвин", "spell_name": "Уголёк", "category": "damage", "target": "Манекен", "damage": 35, "explanation": "Есть живые противники — заклинание «Уголёк»."})
	_check(damage_line.contains("Элвин") and damage_line.contains("Уголёк") and damage_line.contains("Манекен") and damage_line.contains("35 урона"), "formatter spell: damage line")
	var heal_line: String = _formatter.format_battle_event({"type": "spell_cast", "actor": "Мира", "spell_name": "Тёплый свет", "category": "heal", "heal": 8, "explanation": "Здоровье 38% не выше порога 50%."})
	_check(heal_line.contains("Мира") and heal_line.contains("Тёплый свет") and heal_line.contains("Восстановлено HP: 8"), "formatter spell: heal line")
	var fallback_line: String = _formatter.format_battle_event({"type": "spell_cast"})
	_check(fallback_line.contains("Герой") and fallback_line.contains("Заклинание"), "formatter spell: fallback")

	# --- Audit follow-ups ---
	# Малформленные записи заклинаний в контексте решения игнорируются.
	var malformed_choice: Dictionary = _decision.choose_rpg_spell(mage, [], enemies_one, {"spells": {"spells": {"spell_ember_bolt": "x", "spell_cinder_fan": 5, "spell_mending_light": []}}})
	_check(String(malformed_choice.get("action", "")) == "none", "spell decision: malformed spell entries ignored")
	# Нет мутаций актора/состояния в choose_rpg_spell.
	var immut_actor: Dictionary = _clone_hero("h003")
	immut_actor["hp"] = 70
	immut_actor["max_hp"] = 82
	immut_actor["alive"] = true
	var immut_state: Dictionary = _combat.spell_state(immut_actor, _catalogs)
	var immut_actor_before := JSON.stringify(immut_actor)
	var immut_state_before := JSON.stringify(immut_state)
	var _immut_choice: Dictionary = _decision.choose_rpg_spell(immut_actor, [], enemies_two, {"spells": immut_state})
	_check(JSON.stringify(immut_actor) == immut_actor_before and JSON.stringify(immut_state) == immut_state_before, "spell decision: actor/state not mutated")
	# slots_max независим от расхода slots_remaining; записи заклинаний — новые словари.
	var slot_state: Dictionary = _combat.spell_state(mage, _catalogs)
	(slot_state["slots_remaining"] as Dictionary)["1"] = 0
	_check(int((slot_state["slots_max"] as Dictionary).get("1", 0)) == 2, "spells state: slots_max independent from remaining mutation")
	_check(int((_combat.spell_state(mage, _catalogs).get("slots_remaining", {}) as Dictionary).get("1", 0)) == 2, "spells state: fresh slots per call")
	# Валидация метаданных каталога: level, casting_time, requires_attack_roll, пустое имя.
	var bad_meta_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_meta_catalog["spells"] as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var meta_entry: Dictionary = entry
		match String(meta_entry.get("id", "")):
			"spell_cinder_fan":
				meta_entry["casting_time"] = "bonus_action"
			"spell_mending_light":
				meta_entry["level"] = "1"
			"spell_ember_bolt":
				meta_entry["name"] = ""
				meta_entry["requires_attack_roll"] = "yes"
			"spell_warding_veil":
				meta_entry["level"] = -1
	var bad_meta_mage_spells: Dictionary = _combat.spell_state(mage, bad_meta_catalog).get("spells", {})
	_check(not bad_meta_mage_spells.has("spell_cinder_fan"), "spells state: non-action casting time skipped")
	_check(bad_meta_mage_spells.has("spell_ember_bolt") and String((bad_meta_mage_spells["spell_ember_bolt"] as Dictionary).get("name", "")) == "spell_ember_bolt", "spells state: empty name falls back to id")
	_check(not bool((bad_meta_mage_spells["spell_ember_bolt"] as Dictionary).get("requires_attack_roll", true)), "spells state: non-bool requires_attack_roll is false")
	var bad_meta_support_spells: Dictionary = _combat.spell_state(support, bad_meta_catalog).get("spells", {})
	_check(not bad_meta_support_spells.has("spell_mending_light") and not bad_meta_support_spells.has("spell_warding_veil"), "spells state: non-integral level skipped")
	_check(bad_meta_support_spells.has("spell_shield_of_faith") and bad_meta_support_spells.has("spell_guiding_bolt"), "spells state: valid condition spells kept when other spells invalid")
	var bad_level_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_level_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_cinder_fan":
			(entry as Dictionary)["level"] = 10
	var bad_level_spells: Dictionary = _combat.spell_state(mage, bad_level_catalog).get("spells", {})
	_check(not bad_level_spells.has("spell_cinder_fan") and bad_level_spells.has("spell_ember_bolt"), "spells state: out-of-range level skipped")
	# Заклинания не критуют и не получают пассивный бонус даже при включённых критах.
	var crit_spell_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_critical_enabled": true, "rpg_abilities_enabled": false})
	var crit_mage := _clone_hero("h003")
	crit_mage["alive"] = true
	var crit_data := _setup_battle([crit_mage], crit_spell_rules, 161, true)
	var crit_battle = crit_data["battle"]
	crit_battle.start()
	for _round in range(12):
		crit_battle.advance(0.85)
	var crit_spells := _events_of_type(crit_data["events"], "spell_cast")
	var no_crit_on_spells := crit_spells.size() == 12
	if no_crit_on_spells:
		for crit_spell in crit_spells:
			var crit_event: Dictionary = crit_spell
			if crit_event.has("critical") or crit_event.has("critical_roll") or crit_event.has("critical_threshold") or crit_event.has("passive_bonus"):
				no_crit_on_spells = false
			var crit_damage := int(crit_event.get("damage", 0))
			if crit_damage < 32 or crit_damage > 41:
				no_crit_on_spells = false
	_check(no_crit_on_spells, "battle spell crit: spells never crit and keep bounded damage")
	_check(_events_of_type(crit_data["events"], "hero_attack").is_empty(), "battle spell crit: mage keeps casting instead of attacking")
	# Нулевой/отрицательный бросок урона: заклинание не применяется, слот не тратится, обычная атака.
	var zero_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_ember_bolt":
			(entry as Dictionary)["damage_dice"] = "1d1-5"
	var zero_mage := _clone_hero("h003")
	zero_mage["alive"] = true
	var zero_battle = BattleManager.new(163)
	zero_battle.setup([zero_mage], 1, spell_rules, zero_catalog)
	var zero_events: Array = []
	zero_battle.battle_event.connect(func(event: Dictionary) -> void: zero_events.append(event.duplicate(true)))
	zero_battle.start()
	zero_battle.advance(0.85)
	_check(_events_of_type(zero_events, "spell_cast").is_empty(), "battle spell: zero damage roll casts nothing")
	_check(_events_of_type(zero_events, "hero_attack").size() == 1, "battle spell: zero damage roll falls back to normal attack")
	# Нулевое/отрицательное лечение (1d1-5 + модификатор < 0): слот сохраняется, цепочка продолжается.
	var zero_heal_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_heal_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_mending_light":
			(entry as Dictionary)["healing_dice"] = "1d1-5"
	var zero_heal_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false})
	var zero_support := _clone_hero("h004")
	zero_support["hp"] = 40
	zero_support["max_hp"] = 105
	zero_support["alive"] = true
	var zero_heal_battle = BattleManager.new(165)
	zero_heal_battle.setup([zero_support], 1, zero_heal_rules, zero_heal_catalog)
	var zero_heal_events: Array = []
	zero_heal_battle.battle_event.connect(func(event: Dictionary) -> void: zero_heal_events.append(event.duplicate(true)))
	zero_heal_battle.start()
	zero_heal_battle.advance(0.85)
	_check(_events_of_type(zero_heal_events, "spell_cast").is_empty(), "battle spell: zero heal roll casts nothing")
	_check(_events_of_type(zero_heal_events, "hero_attack").size() == 1, "battle spell: zero heal roll falls back to normal attack")
	_check(int(zero_heal_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "battle spell: failed heal keeps slot")
	# Лечение mending_light ограничено max_hp (actual_heal в событии).
	var cap_support := _clone_hero("h004")
	cap_support["hp"] = 2
	cap_support["max_hp"] = 4
	cap_support["alive"] = true
	var cap_data := _setup_battle([cap_support], zero_heal_rules, 167, true)
	cap_data["battle"].start()
	cap_data["battle"].advance(0.85)
	var cap_events := _events_of_type(cap_data["events"], "spell_cast")
	_check(cap_events.size() == 1 and int((cap_events[0] as Dictionary).get("heal", 0)) == 2 and int((cap_events[0] as Dictionary).get("hp", 0)) == 4, "battle spell: mending light capped at max hp")
	_check(int(cap_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 1, "battle spell: capped heal consumes slot")
	# Приоритет: лечащее заклинание важнее расходника (расходник был бы выбран по порогу 40%).
	var priority_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "rpg_consumables_enabled": true})
	var priority_support := _clone_hero("h004")
	priority_support["hp"] = 40
	priority_support["max_hp"] = 105
	priority_support["alive"] = true
	var priority_data := _setup_battle([priority_support], priority_rules, 169, true)
	priority_data["battle"].start()
	priority_data["battle"].advance(0.85)
	_check(_events_of_type(priority_data["events"], "spell_cast").size() == 1, "battle spell priority: heal spell before consumable")
	_check(_events_of_type(priority_data["events"], "consumable_used").is_empty(), "battle spell priority: consumable not used when heal spell applies")
	_check(int(priority_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 1, "battle spell priority: heal spell consumed slot")
	# Forged rpg_spells очищается и при выключенном правиле, и при невалидном rpg.
	var forged_disabled_mage := _clone_hero("h003")
	forged_disabled_mage["alive"] = true
	forged_disabled_mage["rpg_spells"] = forged_state
	var forged_disabled_data := _setup_battle([forged_disabled_mage], _combat_rules({"rpg_spells_enabled": false}), 151, true)
	_check(not (forged_disabled_data["battle"].party[0] as Dictionary).has("rpg_spells"), "battle spell forged: disabled rule still clears forged state")
	var forged_invalid_mage := _clone_hero("h003")
	forged_invalid_mage["alive"] = true
	(forged_invalid_mage["rpg"] as Dictionary).erase("race_id")
	forged_invalid_mage["rpg_spells"] = forged_state
	var forged_invalid_data := _setup_battle([forged_invalid_mage], spell_rules, 151, true)
	_check(not (forged_invalid_data["battle"].party[0] as Dictionary).has("rpg_spells"), "battle spell forged: invalid rpg clears forged state")
	# Победа заклинанием по площади: две цели, два enemy_defeated, одна победа, без фазы врагов.
	var area_lethal_rules := _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": false,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 10
	})
	var area_lethal_mage := _clone_hero("h003")
	area_lethal_mage["alive"] = true
	var area_lethal_data := _setup_battle([area_lethal_mage], area_lethal_rules, 171, true)
	var area_lethal_battle = area_lethal_data["battle"]
	var area_finishes: Array = []
	area_lethal_battle.battle_finished.connect(func(victory: bool) -> void: area_finishes.append(victory))
	area_lethal_battle.start()
	area_lethal_battle.advance(0.85)
	_check(_events_of_type(area_lethal_data["events"], "spell_cast").size() == 2, "battle spell area kill: two spell events")
	_check(_events_of_type(area_lethal_data["events"], "enemy_defeated").size() == 2, "battle spell area kill: two enemies defeated")
	_check(bool(area_lethal_battle.finished) and area_finishes == [true], "battle spell area kill: victory emitted once")
	_check(_events_of_type(area_lethal_data["events"], "enemy_attack").is_empty(), "battle spell area kill: no enemy phase")
	# Фокус-приказ: ember_bolt по одному врагу следует приказу (e0 вместо добивания e1).
	var bolt_focus_rules := _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": false,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 100,
		"enemy_hp_per_index": -90
	})
	var bolt_focus_mage := _clone_hero("h003")
	bolt_focus_mage["alive"] = true
	(bolt_focus_mage["rpg"] as Dictionary)["known_spells"] = ["spell_ember_bolt"]
	var bolt_focus_data := _setup_battle([bolt_focus_mage], bolt_focus_rules, 173, true)
	var bolt_focus_battle = bolt_focus_data["battle"]
	bolt_focus_battle.start()
	bolt_focus_battle.issue_focus_order()
	bolt_focus_battle.advance(0.85)
	var bolt_focus_events := _events_of_type(bolt_focus_data["events"], "spell_cast")
	_check(bolt_focus_events.size() == 1 and String((bolt_focus_events[0] as Dictionary).get("target_id", "")) == "e0", "battle spell focus: ember bolt follows focus order")
	# Форматтер: пустые actor/target подменяются, heal без category форматируется как лечение.
	var empty_actor_line: String = _formatter.format_battle_event({"type": "spell_cast", "category": "damage", "damage": 5})
	_check(empty_actor_line.contains("Герой") and empty_actor_line.contains("Цель получает 5"), "formatter spell: empty actor/target fallbacks")
	var heal_only_line: String = _formatter.format_battle_event({"type": "spell_cast", "actor": "Мира", "spell_name": "Тёплый свет", "heal": 7})
	_check(heal_only_line.contains("Восстановлено HP: 7"), "formatter spell: heal without category uses heal format")

func _test_warding_veil() -> void:
	# --- choose_rpg_spell не выбирает реакцию ---
	var veil_mage := _clone_hero("h003")
	veil_mage["alive"] = true
	(veil_mage["rpg"] as Dictionary)["known_spells"] = ["spell_warding_veil"]
	var veil_state: Dictionary = _combat.spell_state(veil_mage, _catalogs)
	_check(veil_state.get("spells", {}).has("spell_warding_veil") and (veil_state.get("spells", {}) as Dictionary).size() == 1, "warding veil state: only reaction spell in state")
	var enemy_one: Dictionary = {"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 25, "defense": 0, "alive": true}
	var enemies_one: Array[Dictionary] = [enemy_one]
	var veil_choice: Dictionary = _decision.choose_rpg_spell(veil_mage, [], enemies_one, {"spells": veil_state})
	_check(String(veil_choice.get("action", "")) == "none", "warding veil decision: reaction is never chosen as action")

	# --- Реакция в бою: Маг, 1 враг attack 25, defense 2 ---
	# Способности отключены: проверяется реакция завесы без «Магического восстановления».
	var veil_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "enemy_attack_base": 25})
	var battle_mage := _clone_hero("h003")
	battle_mage["hp"] = 82
	battle_mage["max_hp"] = 82
	battle_mage["alive"] = true
	var veil_data := _setup_battle([battle_mage], veil_rules, 201, true)
	var veil_battle = veil_data["battle"]
	veil_battle.start()
	for _round in range(3):
		veil_battle.advance(0.85)
	var defense_events := _events_of_type(veil_data["events"], "spell_cast")
	var veil_events: Array = []
	for spell_event in defense_events:
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			veil_events.append(spell_event)
	_check(veil_events.size() == 2, "warding veil battle: reaction triggered twice (two slots)")
	if veil_events.size() == 2:
		var first_veil: Dictionary = veil_events[0]
		_check(String(first_veil.get("spell_id", "")) == "spell_warding_veil" and String(first_veil.get("actor", "")) == "Элвин", "warding veil battle: spell id and actor")
		_check(int(first_veil.get("defense_bonus", 0)) == 5 and int(first_veil.get("slot_remaining", -1)) == 1, "warding veil battle: bonus 5 and first slot spent")
		var second_veil: Dictionary = veil_events[1]
		_check(int(second_veil.get("slot_remaining", -1)) == 0, "warding veil battle: second slot spent")
		_check(String(first_veil.get("decision_reason", "")) == "reaction_defense" and String(first_veil.get("explanation", "")) == "Атака «Манекен».", "warding veil battle: reason and explanation without duplicate defense phrase")
	var enemy_attacks := _events_of_type(veil_data["events"], "enemy_attack")
	_check(enemy_attacks.size() == 3, "warding veil battle: three enemy attacks")
	if enemy_attacks.size() == 3:
		_check(int((enemy_attacks[0] as Dictionary).get("damage", 0)) == 18 and int((enemy_attacks[1] as Dictionary).get("damage", 0)) == 18, "warding veil battle: warded damage 25-(2+5)=18")
		_check(int((enemy_attacks[2] as Dictionary).get("damage", 0)) == 23, "warding veil battle: no slot -> damage 25-2=23")
	_check(int(veil_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "warding veil battle: slots depleted")
	var veil_damage_casts := 0
	for spell_event in _events_of_type(veil_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "damage":
			veil_damage_casts += 1
	_check(_events_of_type(veil_data["events"], "hero_attack").is_empty() and veil_damage_casts == 3, "warding veil battle: mage keeps casting cantrip every round")

	# --- Два врага в фазе: одна завеса на раунд, бонус на обе атаки ---
	var two_enemy_rules := _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": false,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_attack_base": 25
	})
	var two_mage := _clone_hero("h003")
	two_mage["hp"] = 82
	two_mage["max_hp"] = 82
	two_mage["alive"] = true
	var two_data := _setup_battle([two_mage], two_enemy_rules, 203, true)
	two_data["battle"].start()
	two_data["battle"].advance(0.85)
	var two_defense_events: Array = []
	for spell_event in _events_of_type(two_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			two_defense_events.append(spell_event)
	_check(two_defense_events.size() == 1, "warding veil two enemies: one reaction per round")
	# С двумя врагами Маг сначала тратит ячейку на «Веер искр» (2 -> 1), затем завеса (1 -> 0).
	if two_defense_events.size() == 1:
		_check(int((two_defense_events[0] as Dictionary).get("slot_remaining", -1)) == 0, "warding veil two enemies: reaction spends remaining slot after area cast")
	_check(int(two_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "warding veil two enemies: both slots spent (area cast + veil)")
	_check(_events_of_type(two_data["events"], "spell_cast").size() == 3, "warding veil two enemies: two area hits and one reaction event")
	var two_attacks := _events_of_type(two_data["events"], "enemy_attack")
	_check(two_attacks.size() == 2 and int((two_attacks[0] as Dictionary).get("damage", 0)) == 18 and int((two_attacks[1] as Dictionary).get("damage", 0)) == 18, "warding veil two enemies: both attacks warded")
	_check(int(two_data["battle"].party[0]["hp"]) == 82 - 36, "warding veil two enemies: hp reduced by warded damage")

	# --- Слабая атака (attack <= defense) не тратит ячейку ---
	var weak_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "enemy_attack_base": 2})
	var weak_mage := _clone_hero("h003")
	weak_mage["hp"] = 82
	weak_mage["max_hp"] = 82
	weak_mage["alive"] = true
	var weak_data := _setup_battle([weak_mage], weak_rules, 205, true)
	weak_data["battle"].start()
	weak_data["battle"].advance(0.85)
	var weak_defense := 0
	for spell_event in _events_of_type(weak_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			weak_defense += 1
	_check(weak_defense == 0 and int(weak_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "warding veil weak attack: reaction not triggered and slot kept")
	var weak_attacks := _events_of_type(weak_data["events"], "enemy_attack")
	_check(weak_attacks.size() == 1 and int((weak_attacks[0] as Dictionary).get("damage", 0)) == 1, "warding veil weak attack: minimal damage 1")

	# --- Откат rpg_spells_enabled=false и независимость от rpg_abilities_enabled ---
	var off_rules := _combat_rules({"rpg_spells_enabled": false, "enemy_attack_base": 25})
	var off_mage := _clone_hero("h003")
	off_mage["hp"] = 82
	off_mage["max_hp"] = 82
	off_mage["alive"] = true
	var off_data := _setup_battle([off_mage], off_rules, 207, true)
	off_data["battle"].start()
	off_data["battle"].advance(0.85)
	var off_spawned_defense := 0
	for spell_event in _events_of_type(off_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			off_spawned_defense += 1
	_check(off_spawned_defense == 0, "warding veil rollback: no reaction events")
	_check(_events_of_type(off_data["events"], "hero_attack").size() == 1, "warding veil rollback: normal attack")
	var off_attacks := _events_of_type(off_data["events"], "enemy_attack")
	_check(off_attacks.size() == 1 and int((off_attacks[0] as Dictionary).get("damage", 0)) == 23, "warding veil rollback: unwarded damage")
	var no_abil_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "enemy_attack_base": 25})
	var no_abil_mage := _clone_hero("h003")
	no_abil_mage["hp"] = 82
	no_abil_mage["max_hp"] = 82
	no_abil_mage["alive"] = true
	var no_abil_data := _setup_battle([no_abil_mage], no_abil_rules, 209, true)
	no_abil_data["battle"].start()
	no_abil_data["battle"].advance(0.85)
	var no_abil_defense := 0
	for spell_event in _events_of_type(no_abil_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			no_abil_defense += 1
	_check(no_abil_defense == 1, "warding veil: works with rpg_abilities_enabled=false")
	var no_abil_attacks := _events_of_type(no_abil_data["events"], "enemy_attack")
	_check(no_abil_attacks.size() == 1 and int((no_abil_attacks[0] as Dictionary).get("damage", 0)) == 18, "warding veil: warded damage independent of abilities")

	# --- Поддержка: лечащее заклинание и завеса в одном раунде (слоты 2 -> 1 -> 0) ---
	var support_veil_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "enemy_attack_base": 25})
	var support_veil := _clone_hero("h004")
	support_veil["hp"] = 40
	support_veil["max_hp"] = 105
	support_veil["alive"] = true
	var support_veil_data := _setup_battle([support_veil], support_veil_rules, 211, true)
	support_veil_data["battle"].start()
	support_veil_data["battle"].advance(0.85)
	var support_spell_casts := _events_of_type(support_veil_data["events"], "spell_cast")
	var support_heal_casts := 0
	var support_defense_casts := 0
	for spell_event in support_spell_casts:
		var cast_event: Dictionary = spell_event
		if String(cast_event.get("category", "")) == "heal" and String(cast_event.get("spell_id", "")) == "spell_mending_light":
			support_heal_casts += 1
			_check(int(cast_event.get("slot_remaining", -1)) == 1, "warding veil support: heal spends first slot")
		elif String(cast_event.get("category", "")) == "defense":
			support_defense_casts += 1
			_check(int(cast_event.get("slot_remaining", -1)) == 0, "warding veil support: veil spends second slot")
	_check(support_heal_casts == 1 and support_defense_casts == 1, "warding veil support: heal and reaction in one round")
	_check(int(support_veil_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "warding veil support: both slots spent")
	var support_attacks := _events_of_type(support_veil_data["events"], "enemy_attack")
	_check(support_attacks.size() == 1 and int((support_attacks[0] as Dictionary).get("damage", 0)) == 16, "warding veil support: damage 25-(4+5)=16")

	# --- Кастомный каталог: defense_bonus 7 учитывается, 999 — отклоняется ---
	var strong_veil_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (strong_veil_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["amount"] = 7
	var strong_mage := _clone_hero("h003")
	strong_mage["hp"] = 82
	strong_mage["max_hp"] = 82
	strong_mage["alive"] = true
	var strong_battle = BattleManager.new(213)
	strong_battle.setup([strong_mage], 1, veil_rules, strong_veil_catalog)
	var strong_events: Array = []
	strong_battle.battle_event.connect(func(event: Dictionary) -> void: strong_events.append(event.duplicate(true)))
	strong_battle.start()
	strong_battle.advance(0.85)
	var strong_attacks := _events_of_type(strong_events, "enemy_attack")
	_check(strong_attacks.size() == 1 and int((strong_attacks[0] as Dictionary).get("damage", 0)) == 16, "warding veil custom catalog: bonus 7 reduces damage to 16")
	var huge_veil_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (huge_veil_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			for effect in ((entry as Dictionary).get("effects", []) as Array):
				if typeof(effect) == TYPE_DICTIONARY:
					(effect as Dictionary)["amount"] = 999
	var huge_mage := _clone_hero("h003")
	huge_mage["hp"] = 82
	huge_mage["max_hp"] = 82
	huge_mage["alive"] = true
	var huge_state: Dictionary = _combat.spell_state(huge_mage, huge_veil_catalog)
	_check((huge_state.get("spells", {}) as Dictionary).has("spell_ember_bolt") and not (huge_state.get("spells", {}) as Dictionary).has("spell_warding_veil"), "warding veil state: out-of-range defense bonus skips reaction spell")
	var huge_battle = BattleManager.new(215)
	huge_battle.setup([huge_mage], 1, veil_rules, huge_veil_catalog)
	var huge_events: Array = []
	huge_battle.battle_event.connect(func(event: Dictionary) -> void: huge_events.append(event.duplicate(true)))
	huge_battle.start()
	huge_battle.advance(0.85)
	var huge_attacks := _events_of_type(huge_events, "enemy_attack")
	_check(huge_attacks.size() == 1 and int((huge_attacks[0] as Dictionary).get("damage", 0)) == 23, "warding veil custom catalog: huge bonus rejected, damage 23")

	# --- Форматтер и детерминизм ---
	var defense_line: String = _formatter.format_battle_event({"type": "spell_cast", "actor": "Элвин", "spell_name": "Мерцающая завеса", "category": "defense", "defense_bonus": 5, "explanation": "Атака «Манекен»."})
	_check(defense_line.contains("Элвин") and defense_line.contains("Мерцающая завеса") and defense_line.contains("защита +5 до начала следующего хода. Атака «Манекен»."), "formatter warding veil: defense line without duplicate phrase")
	var defense_fallback: String = _formatter.format_battle_event({"type": "spell_cast", "spell_name": "Мерцающая завеса", "defense_bonus": 5})
	_check(defense_fallback.contains("защита +5"), "formatter warding veil: defense fallback without category")

	# --- Аудит: границы defense_bonus, casting_time, ключ по индексу, летальное выживание ---
	var amount_cases: Array = [
		[1, 1, "min 1"],
		[20, 20, "max 20"],
		[0, -1, "zero rejected"],
		[-3, -1, "negative rejected"],
		["5", -1, "string rejected"],
		[true, -1, "bool rejected"],
		[5.5, -1, "fractional rejected"],
		[5.0, 5, "integral float accepted"]
	]
	for amount_case in amount_cases:
		var case_catalog: Dictionary = _catalogs.duplicate(true)
		for entry in (case_catalog["spells"] as Array):
			if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
				for effect in ((entry as Dictionary).get("effects", []) as Array):
					if typeof(effect) == TYPE_DICTIONARY:
						(effect as Dictionary)["amount"] = amount_case[0]
		var case_mage := _clone_hero("h003")
		case_mage["alive"] = true
		var case_spells: Dictionary = _combat.spell_state(case_mage, case_catalog).get("spells", {})
		var expected_amount: int = amount_case[1]
		if expected_amount < 0:
			_check(not case_spells.has("spell_warding_veil"), "warding veil amount: %s" % amount_case[2])
		else:
			_check(case_spells.has("spell_warding_veil") and int((case_spells["spell_warding_veil"] as Dictionary).get("defense_bonus", -1)) == expected_amount, "warding veil amount: %s" % amount_case[2])
	# Несколько эффектов defense_bonus — берётся максимум.
	var multi_effect_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (multi_effect_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			((entry as Dictionary)["effects"] as Array).append({"type": "defense_bonus", "amount": 3})
	var multi_mage := _clone_hero("h003")
	multi_mage["alive"] = true
	var multi_spells: Dictionary = _combat.spell_state(multi_mage, multi_effect_catalog).get("spells", {})
	_check(int((multi_spells.get("spell_warding_veil", {}) as Dictionary).get("defense_bonus", 0)) == 5, "warding veil amount: multiple effects take maximum")
	# Реакция без defense_bonus не попадает в состояние и не срабатывает.
	var no_effect_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (no_effect_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			(entry as Dictionary)["effects"] = []
	var no_effect_mage := _clone_hero("h003")
	no_effect_mage["alive"] = true
	var no_effect_spells: Dictionary = _combat.spell_state(no_effect_mage, no_effect_catalog).get("spells", {})
	_check(not no_effect_spells.has("spell_warding_veil") and no_effect_spells.has("spell_ember_bolt"), "warding veil state: reaction without defense bonus skipped")
	# defense_bonus у action-заклинания обнуляется и не работает как реакция.
	var action_bonus_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (action_bonus_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_ember_bolt":
			(entry as Dictionary)["effects"] = [{"type": "defense_bonus", "amount": 5}]
	var action_bonus_mage := _clone_hero("h003")
	action_bonus_mage["hp"] = 82
	action_bonus_mage["max_hp"] = 82
	action_bonus_mage["alive"] = true
	(action_bonus_mage["rpg"] as Dictionary)["known_spells"] = ["spell_ember_bolt"]
	var action_bonus_spells: Dictionary = _combat.spell_state(action_bonus_mage, action_bonus_catalog).get("spells", {})
	_check(int((action_bonus_spells.get("spell_ember_bolt", {}) as Dictionary).get("defense_bonus", -1)) == 0, "warding veil state: action spell defense bonus forced to zero")
	var action_bonus_battle = BattleManager.new(219)
	action_bonus_battle.setup([action_bonus_mage], 1, veil_rules, action_bonus_catalog)
	var action_bonus_events: Array = []
	action_bonus_battle.battle_event.connect(func(event: Dictionary) -> void: action_bonus_events.append(event.duplicate(true)))
	action_bonus_battle.start()
	action_bonus_battle.advance(0.85)
	var action_bonus_defense := 0
	for spell_event in _events_of_type(action_bonus_events, "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			action_bonus_defense += 1
	_check(action_bonus_defense == 0 and int(action_bonus_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "warding veil: action spell with defense effect never triggers reaction")
	# Завеса с caster_time != reaction (даже с defense_bonus) не попадает в состояние.
	var reaction_meta_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (reaction_meta_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			(entry as Dictionary)["casting_time"] = "bonus_action"
	var reaction_meta_mage := _clone_hero("h003")
	reaction_meta_mage["alive"] = true
	var reaction_meta_spells: Dictionary = _combat.spell_state(reaction_meta_mage, reaction_meta_catalog).get("spells", {})
	_check(not reaction_meta_spells.has("spell_warding_veil"), "warding veil state: non-action/non-reaction casting time skipped")
	# Завеса уровня 0 (заговор) срабатывает без списания ячейки.
	var zero_level_veil_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_level_veil_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_warding_veil":
			(entry as Dictionary)["level"] = 0
	var zero_veil_mage := _clone_hero("h003")
	zero_veil_mage["hp"] = 82
	zero_veil_mage["max_hp"] = 82
	zero_veil_mage["alive"] = true
	var zero_veil_battle = BattleManager.new(221)
	zero_veil_battle.setup([zero_veil_mage], 1, veil_rules, zero_level_veil_catalog)
	var zero_veil_events: Array = []
	zero_veil_battle.battle_event.connect(func(event: Dictionary) -> void: zero_veil_events.append(event.duplicate(true)))
	zero_veil_battle.start()
	zero_veil_battle.advance(0.85)
	var zero_veil_defense: Array = []
	for spell_event in _events_of_type(zero_veil_events, "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			zero_veil_defense.append(spell_event)
	_check(zero_veil_defense.size() == 1 and int((zero_veil_defense[0] as Dictionary).get("slot_remaining", 0)) == -1, "warding veil level 0: reaction uses no slot")
	_check(int(zero_veil_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "warding veil level 0: slots untouched")
	var zero_veil_attacks := _events_of_type(zero_veil_events, "enemy_attack")
	_check(zero_veil_attacks.size() == 1 and int((zero_veil_attacks[0] as Dictionary).get("damage", 0)) == 18, "warding veil level 0: bonus applied")
	# Герой без id: ключ завесы — индекс в party, реакция работает.
	var no_id_mage := _clone_hero("h003")
	no_id_mage.erase("id")
	no_id_mage["hp"] = 82
	no_id_mage["max_hp"] = 82
	no_id_mage["alive"] = true
	var no_id_data := _setup_battle([no_id_mage], veil_rules, 223, true)
	no_id_data["battle"].start()
	no_id_data["battle"].advance(0.85)
	var no_id_defense := 0
	for spell_event in _events_of_type(no_id_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			no_id_defense += 1
	_check(no_id_defense == 1 and int(no_id_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 1, "warding veil hero without id: indexed key works")
	var no_id_attacks := _events_of_type(no_id_data["events"], "enemy_attack")
	_check(no_id_attacks.size() == 1 and int((no_id_attacks[0] as Dictionary).get("damage", 0)) == 18, "warding veil hero without id: warded damage")
	# Два кастера: завеса атакованного не даёт бонус второму герою.
	var pair_mage := _clone_hero("h003")
	pair_mage["hp"] = 82
	pair_mage["max_hp"] = 82
	pair_mage["alive"] = true
	var pair_support := _clone_hero("h004")
	pair_support["hp"] = 105
	pair_support["max_hp"] = 105
	pair_support["alive"] = true
	var pair_data := _setup_battle([pair_mage, pair_support], veil_rules, 225, true)
	pair_data["battle"].start()
	pair_data["battle"].advance(0.85)
	var pair_events: Array = pair_data["events"]
	var pair_defense := 0
	for spell_event in _events_of_type(pair_events, "spell_cast"):
		if String((spell_event as Dictionary).get("category", "")) == "defense":
			pair_defense += 1
	_check(pair_defense == 1, "warding veil two casters: exactly one reaction in enemy phase")
	_check(int(pair_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) + int(pair_data["battle"].party[1]["rpg_spells"]["slots_remaining"]["1"]) == 3, "warding veil two casters: only attacked hero spent a slot")
	var pair_attacks := _events_of_type(pair_events, "enemy_attack")
	var pair_attack_valid := pair_attacks.size() == 1
	if pair_attack_valid:
		var pair_target := String((pair_attacks[0] as Dictionary).get("target", ""))
		var pair_damage := int((pair_attacks[0] as Dictionary).get("damage", 0))
		if pair_target == "Элвин":
			pair_attack_valid = pair_damage == 18 and int(pair_data["battle"].party[0]["rpg_spells"]["slots_remaining"]["1"]) == 1
		else:
			pair_attack_valid = pair_target == "Мира" and pair_damage == 16 and int(pair_data["battle"].party[1]["rpg_spells"]["slots_remaining"]["1"]) == 1
	_check(pair_attack_valid, "warding veil two casters: attacked hero gets warded damage and spends his own slot")
	# Повторный setup очищает активные завесы.
	var reuse_mage := _clone_hero("h003")
	reuse_mage["hp"] = 82
	reuse_mage["max_hp"] = 82
	reuse_mage["alive"] = true
	var reuse_battle = BattleManager.new(227)
	reuse_battle.setup([reuse_mage], 1, veil_rules, _catalogs)
	reuse_battle.start()
	reuse_battle.advance(0.85)
	_check(reuse_battle.rpg_warding_active.size() == 1, "warding veil reuse: active entry after first round")
	var reuse_mage_again := _clone_hero("h003")
	reuse_mage_again["hp"] = 82
	reuse_mage_again["max_hp"] = 82
	reuse_mage_again["alive"] = true
	reuse_battle.setup([reuse_mage_again], 1, veil_rules, _catalogs)
	_check(reuse_battle.rpg_warding_active.is_empty(), "warding veil reuse: setup clears active warding")
	_check(int(reuse_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "warding veil reuse: slots refreshed in setup")
	# Летальная атака: завеса спасает героя (hp 5, attack 10, defense 2 -> урон 3 вместо 8).
	var lethal_veil_rules := _combat_rules({"rpg_spells_enabled": true, "rpg_abilities_enabled": false, "enemy_attack_base": 10})
	var lethal_veil_mage := _clone_hero("h003")
	lethal_veil_mage["hp"] = 5
	lethal_veil_mage["max_hp"] = 82
	lethal_veil_mage["alive"] = true
	var lethal_veil_data := _setup_battle([lethal_veil_mage], lethal_veil_rules, 229, true)
	lethal_veil_data["battle"].start()
	lethal_veil_data["battle"].advance(0.85)
	_check(_events_of_type(lethal_veil_data["events"], "hero_defeated").is_empty() and int(lethal_veil_data["battle"].party[0]["hp"]) == 2, "warding veil lethal attack: hero survives with 2 hp")
	_check(_events_of_type(lethal_veil_data["events"], "enemy_attack").size() == 1, "warding veil lethal attack: enemy attack event emitted")
	var det_a := _clone_hero("h003")
	det_a["hp"] = 82
	det_a["max_hp"] = 82
	det_a["alive"] = true
	var det_b := _clone_hero("h003")
	det_b["hp"] = 82
	det_b["max_hp"] = 82
	det_b["alive"] = true
	var run_a := _setup_battle([det_a], veil_rules, 217, true)
	var run_b := _setup_battle([det_b], veil_rules, 217, true)
	(run_a["battle"] as Object).start()
	(run_b["battle"] as Object).start()
	(run_a["battle"] as Object).advance(0.85)
	(run_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(run_a["events"]) == JSON.stringify(run_b["events"]), "warding veil: deterministic events")

func _test_arcane_recovery() -> void:
	# --- ability_state / choose_rpg_ability ---
	var arcane_state: Dictionary = _combat.ability_state(_clone_hero("h003"), _catalogs)
	_check(arcane_state.has("ability_arcane_recovery") and arcane_state.size() == 1, "arcane recovery state: mage has only arcane recovery")
	var enemy: Dictionary = {"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0, "alive": true}
	var enemies: Array[Dictionary] = [enemy]
	var mage := _clone_hero("h003")
	mage["alive"] = true
	var arcane_choice: Dictionary = _decision.choose_rpg_ability(mage, [], enemies, {"abilities": arcane_state})
	_check(String(arcane_choice.get("action", "")) == "none", "arcane recovery decision: rest ability is never chosen as action")
	var support_state: Dictionary = _combat.ability_state(_clone_hero("h004"), _catalogs)
	_check(not support_state.has("ability_arcane_recovery"), "arcane recovery state: support has no arcane recovery")
	var arcane_effects: Variant = (arcane_state.get("ability_arcane_recovery", {}) as Dictionary).get("effects", [])
	_check(typeof(arcane_effects) == TYPE_ARRAY and (arcane_effects as Array).size() == 1 and String(((arcane_effects as Array)[0] as Dictionary).get("type", "")) == "resource_grant" and String(((arcane_effects as Array)[0] as Dictionary).get("value", "")) == "spell_slot" and int(((arcane_effects as Array)[0] as Dictionary).get("amount", 0)) == 1, "arcane recovery state: resource grant spell slot 1 effect")
	_check(not mage.has("rpg_spells") and not mage.has("rpg_abilities"), "arcane recovery state: choose does not mutate hero")

	# --- Бой: 2 врага, 2 ячейки: раунды 1-2 «Веер искр», раунд 3 восстановление -> «Веер искр», раунды 4-5 «Уголёк» ---
	var arcane_rules := _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 1000
	})
	var battle_mage := _clone_hero("h003")
	battle_mage["hp"] = 82
	battle_mage["max_hp"] = 82
	battle_mage["alive"] = true
	var arcane_data := _setup_battle([battle_mage], arcane_rules, 301, true)
	var arcane_battle = arcane_data["battle"]
	arcane_battle.start()
	for _round in range(5):
		arcane_battle.advance(0.85)
	var ability_events := _events_of_type(arcane_data["events"], "ability_used")
	_check(ability_events.size() == 1, "arcane recovery battle: one recovery per battle")
	if ability_events.size() == 1:
		var recovery_event: Dictionary = ability_events[0]
		_check(String(recovery_event.get("ability_id", "")) == "ability_arcane_recovery" and String(recovery_event.get("actor", "")) == "Элвин", "arcane recovery battle: ability id and actor")
		_check(int(recovery_event.get("slot_restored", 0)) == 1 and int(recovery_event.get("slot_level", -1)) == 1 and int(recovery_event.get("slot_remaining", -1)) == 1, "arcane recovery battle: one level-1 slot restored")
		_check(int(recovery_event.get("uses_remaining", -1)) == 0, "arcane recovery battle: use consumed")
		_check(String(recovery_event.get("decision_reason", "")) == "arcane_recovery" and String(recovery_event.get("explanation", "")) == "Ячейки заклинаний исчерпаны.", "arcane recovery battle: reason and explanation")
	_check(int((arcane_battle.party[0]["rpg_abilities"]["ability_arcane_recovery"] as Dictionary).get("uses_remaining", -1)) == 0, "arcane recovery battle: uses_remaining 0 in state")
	_check(int(arcane_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 0, "arcane recovery battle: slots spent again after recovery")
	var spell_events := _events_of_type(arcane_data["events"], "spell_cast")
	var cinder_casts := 0
	var bolt_casts := 0
	for spell_event in spell_events:
		var cast_event: Dictionary = spell_event
		if String(cast_event.get("spell_id", "")) == "spell_cinder_fan":
			cinder_casts += 1
		elif String(cast_event.get("spell_id", "")) == "spell_ember_bolt":
			bolt_casts += 1
	_check(cinder_casts == 6, "arcane recovery battle: three area casts (two targets each)")
	_check(bolt_casts == 2, "arcane recovery battle: two cantrips after recovery used")
	var recovery_index := -1
	for i in range((arcane_data["events"] as Array).size()):
		var event: Dictionary = arcane_data["events"][i]
		if String(event.get("type", "")) == "ability_used" and String(event.get("ability_id", "")) == "ability_arcane_recovery" and recovery_index < 0:
			recovery_index = i
	_check(recovery_index >= 0, "arcane recovery battle: recovery event found")
	var cinder_after_recovery := 0
	if recovery_index >= 0:
		for i in range(recovery_index + 1, (arcane_data["events"] as Array).size()):
			var event: Dictionary = arcane_data["events"][i]
			if String(event.get("type", "")) == "spell_cast" and String(event.get("spell_id", "")) == "spell_cinder_fan":
				cinder_after_recovery += 1
	_check(cinder_after_recovery == 2, "arcane recovery battle: restored slot used in the same round")

	# --- Без исчерпания ячеек восстановление не срабатывает ---
	var short_mage := _clone_hero("h003")
	short_mage["hp"] = 82
	short_mage["max_hp"] = 82
	short_mage["alive"] = true
	var short_data := _setup_battle([short_mage], _combat_rules({"rpg_spells_enabled": true, "enemy_hp_base": 1000}), 303, true)
	short_data["battle"].start()
	short_data["battle"].advance(0.85)
	_check(_events_of_type(short_data["events"], "ability_used").is_empty(), "arcane recovery: not triggered while slots remain")
	_check(int((short_data["battle"].party[0]["rpg_abilities"]["ability_arcane_recovery"] as Dictionary).get("uses_remaining", -1)) == 1, "arcane recovery: use kept when slots remain")

	# --- Откат rpg_abilities_enabled=false: восстановления нет ---
	var no_abil_data := _setup_battle([battle_mage], _combat_rules({
		"rpg_spells_enabled": true,
		"rpg_abilities_enabled": false,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 1000
	}), 305, true)
	no_abil_data["battle"].start()
	for _round in range(5):
		no_abil_data["battle"].advance(0.85)
	_check(_events_of_type(no_abil_data["events"], "ability_used").is_empty(), "arcane recovery rollback: abilities disabled means no recovery")
	var no_abil_cinder := 0
	for spell_event in _events_of_type(no_abil_data["events"], "spell_cast"):
		if String((spell_event as Dictionary).get("spell_id", "")) == "spell_cinder_fan":
			no_abil_cinder += 1
	_check(no_abil_cinder == 4, "arcane recovery rollback: only two area casts without recovery")

	# --- Откат rpg_spells_enabled=false: восстановления нет ---
	var no_spells_data := _setup_battle([battle_mage], _combat_rules({
		"rpg_spells_enabled": false,
		"rpg_abilities_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_names": ["Цель A", "Цель B"],
		"enemy_hp_base": 1000
	}), 307, true)
	no_spells_data["battle"].start()
	for _round in range(3):
		no_spells_data["battle"].advance(0.85)
	_check(_events_of_type(no_spells_data["events"], "ability_used").is_empty(), "arcane recovery rollback: spells disabled means no recovery")
	_check(_events_of_type(no_spells_data["events"], "hero_attack").size() == 3, "arcane recovery rollback: mage attacks normally without spells")

	# --- forged rpg_abilities заменяется каталожным (uses_remaining 99 -> 1) ---
	var forged_mage := _clone_hero("h003")
	forged_mage["hp"] = 82
	forged_mage["max_hp"] = 82
	forged_mage["alive"] = true
	forged_mage["rpg_abilities"] = {
		"ability_arcane_recovery": {"id": "ability_arcane_recovery", "name": "Подделка", "activation": "rest", "uses_per_rest": 99, "uses_remaining": 99, "effects": []},
		"ability_second_wind": {"id": "ability_second_wind", "uses_remaining": 99}
	}
	var forged_data := _setup_battle([forged_mage], arcane_rules, 309, true)
	var forged_abilities: Dictionary = (forged_data["battle"].party[0] as Dictionary).get("rpg_abilities", {})
	_check(forged_abilities.has("ability_arcane_recovery") and not forged_abilities.has("ability_second_wind"), "arcane recovery forged: state replaced by catalog")
	_check(int((forged_abilities.get("ability_arcane_recovery", {}) as Dictionary).get("uses_remaining", -1)) == 1 and String((forged_abilities.get("ability_arcane_recovery", {}) as Dictionary).get("name", "")) == "Магическое восстановление", "arcane recovery forged: uses and name from catalog")

	# --- Многуровневые слоты: ячейка другого уровня не даёт восстановлению сработать ---
	var multi_mage := _clone_hero("h003")
	multi_mage["hp"] = 82
	multi_mage["max_hp"] = 82
	multi_mage["alive"] = true
	var multi_data := _setup_battle([multi_mage], arcane_rules, 311, true)
	var multi_battle = multi_data["battle"]
	var multi_events: Array = multi_data["events"]
	var multi_hero: Dictionary = multi_battle.party[0]
	(multi_hero["rpg_spells"] as Dictionary)["slots_max"] = {"1": 4, "2": 2}
	(multi_hero["rpg_spells"] as Dictionary)["slots_remaining"] = {"1": 0, "2": 1}
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	_check(_events_of_type(multi_events, "ability_used").is_empty() and int((multi_hero["rpg_abilities"]["ability_arcane_recovery"] as Dictionary).get("uses_remaining", -1)) == 1, "arcane recovery multi-level: other level slot keeps use unused")
	(multi_hero["rpg_spells"] as Dictionary)["slots_remaining"] = {"1": 0, "2": 0}
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	var multi_used := _events_of_type(multi_events, "ability_used")
	_check(multi_used.size() == 1 and int((multi_used[0] as Dictionary).get("slot_level", -1)) == 1 and int((multi_used[0] as Dictionary).get("slot_restored", -1)) == 1 and int((multi_used[0] as Dictionary).get("slot_remaining", -1)) == 1, "arcane recovery multi-level: lowest exhausted level restored")
	_check(int(((multi_hero["rpg_spells"] as Dictionary)["slots_remaining"] as Dictionary).get("1", -1)) == 1 and int(((multi_hero["rpg_spells"] as Dictionary)["slots_remaining"] as Dictionary).get("2", -1)) == 0, "arcane recovery multi-level: only level 1 changed")
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	_check(_events_of_type(multi_events, "ability_used").size() == 1, "arcane recovery multi-level: second call does nothing")
	# --- Малформленный state: не-словари, пустой/невалидный slots_max ---
	(multi_hero["rpg_spells"] as Dictionary)["slots_max"] = "bad"
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	(multi_hero["rpg_spells"] as Dictionary)["slots_max"] = {}
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	(multi_hero["rpg_spells"] as Dictionary)["slots_max"] = {"0": 2, "abc": 2, "1": "2", "-1": 2}
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	_check(_events_of_type(multi_events, "ability_used").size() == 1, "arcane recovery malformed: invalid slots_max ignored")
	(multi_hero["rpg_spells"] as Dictionary)["slots_max"] = {"1": 2}
	(multi_hero["rpg_spells"] as Dictionary)["slots_remaining"] = "bad"
	multi_battle._process_rpg_arcane_recovery(multi_hero)
	_check(_events_of_type(multi_events, "ability_used").size() == 1, "arcane recovery malformed: non-dictionary remaining ignored")
	# Отрицательный остаток трактуется как 0 и восстанавливается до 1 (а не остаётся отрицательным).
	var negative_mage := _clone_hero("h003")
	negative_mage["hp"] = 82
	negative_mage["max_hp"] = 82
	negative_mage["alive"] = true
	var negative_data := _setup_battle([negative_mage], arcane_rules, 313, true)
	var negative_battle = negative_data["battle"]
	var negative_events: Array = negative_data["events"]
	var negative_target: Dictionary = negative_battle.party[0]
	(negative_target["rpg_spells"] as Dictionary)["slots_max"] = {"1": 2}
	(negative_target["rpg_spells"] as Dictionary)["slots_remaining"] = {"1": -5}
	negative_battle._process_rpg_arcane_recovery(negative_target)
	var negative_used := _events_of_type(negative_events, "ability_used")
	_check(negative_used.size() == 1 and int((negative_used[0] as Dictionary).get("slot_restored", -1)) == 1 and int((negative_used[0] as Dictionary).get("slot_remaining", -99)) == 1, "arcane recovery malformed: negative remaining treated as zero")
	_check(int(((negative_target["rpg_spells"] as Dictionary)["slots_remaining"] as Dictionary).get("1", -1)) == 1, "arcane recovery malformed: remaining stored as 1")
	# int-ключи и отсутствующий ключ в slots_remaining.
	var int_key_mage := _clone_hero("h003")
	int_key_mage["hp"] = 82
	int_key_mage["max_hp"] = 82
	int_key_mage["alive"] = true
	var int_key_data := _setup_battle([int_key_mage], arcane_rules, 315, true)
	var int_key_battle = int_key_data["battle"]
	var int_key_events: Array = int_key_data["events"]
	var int_key_target: Dictionary = int_key_battle.party[0]
	(int_key_target["rpg_spells"] as Dictionary)["slots_max"] = {1: 2}
	(int_key_target["rpg_spells"] as Dictionary)["slots_remaining"] = {1: 0}
	int_key_battle._process_rpg_arcane_recovery(int_key_target)
	_check(_events_of_type(int_key_events, "ability_used").size() == 1 and int(((int_key_target["rpg_spells"] as Dictionary)["slots_remaining"] as Dictionary).get(1, -1)) == 1, "arcane recovery malformed: int key handled")
	var missing_key_mage := _clone_hero("h003")
	missing_key_mage["hp"] = 82
	missing_key_mage["max_hp"] = 82
	missing_key_mage["alive"] = true
	var missing_key_data := _setup_battle([missing_key_mage], arcane_rules, 317, true)
	var missing_key_battle = missing_key_data["battle"]
	var missing_key_events: Array = missing_key_data["events"]
	var missing_key_target: Dictionary = missing_key_battle.party[0]
	(missing_key_target["rpg_spells"] as Dictionary)["slots_max"] = {"1": 2}
	(missing_key_target["rpg_spells"] as Dictionary)["slots_remaining"] = {}
	missing_key_battle._process_rpg_arcane_recovery(missing_key_target)
	_check(_events_of_type(missing_key_events, "ability_used").size() == 1 and int(((missing_key_target["rpg_spells"] as Dictionary)["slots_remaining"] as Dictionary).get("1", -1)) == 1, "arcane recovery malformed: missing remaining key created")

	# --- Повторный setup сбрасывает применение и слоты; исходный герой не мутирован ---
	_check(not battle_mage.has("rpg_spells") and not battle_mage.has("rpg_abilities"), "arcane recovery battle: source hero not mutated")
	var reset_heroes: Array[Dictionary] = [battle_mage]
	arcane_battle.setup(reset_heroes, 1, arcane_rules, _catalogs)
	_check(int((arcane_battle.party[0]["rpg_abilities"]["ability_arcane_recovery"] as Dictionary).get("uses_remaining", -1)) == 1, "arcane recovery battle: repeated setup resets use")
	_check(int(arcane_battle.party[0]["rpg_spells"]["slots_remaining"]["1"]) == 2, "arcane recovery battle: repeated setup resets slots")

	# --- Детерминизм по seed с восстановлением ---
	var det_mage_a := _clone_hero("h003")
	det_mage_a["hp"] = 82
	det_mage_a["max_hp"] = 82
	det_mage_a["alive"] = true
	var det_mage_b := _clone_hero("h003")
	det_mage_b["hp"] = 82
	det_mage_b["max_hp"] = 82
	det_mage_b["alive"] = true
	var det_a := _setup_battle([det_mage_a], arcane_rules, 319, true)
	var det_b := _setup_battle([det_mage_b], arcane_rules, 319, true)
	(det_a["battle"] as Object).start()
	(det_b["battle"] as Object).start()
	for _round in range(4):
		(det_a["battle"] as Object).advance(0.85)
		(det_b["battle"] as Object).advance(0.85)
	_check(JSON.stringify(det_a["events"]) == JSON.stringify(det_b["events"]), "arcane recovery: deterministic events with recovery")
	_check(not _events_of_type(det_a["events"], "ability_used").is_empty(), "arcane recovery: deterministic run actually triggered recovery")

	# --- Форматтер ---
	var recovery_line: String = _formatter.format_battle_event({"type": "ability_used", "actor": "Элвин", "ability_name": "Магическое восстановление", "slot_restored": 1, "slot_level": 1, "explanation": "Ячейки заклинаний исчерпаны."})
	_check(recovery_line.contains("Элвин") and recovery_line.contains("Магическое восстановление") and recovery_line.contains("Восстановлена ячейка заклинаний: 1 (уровень 1).") and recovery_line.contains("Ячейки заклинаний исчерпаны."), "formatter arcane recovery: restored slot line")
	var heal_priority_line: String = _formatter.format_battle_event({"type": "ability_used", "actor": "Рейн", "ability_name": "Второе дыхание", "heal": 5, "slot_restored": 1, "slot_level": 1})
	_check(heal_priority_line.contains("Восстановлено HP: 5.") and not heal_priority_line.contains("ячейка"), "formatter arcane recovery: heal takes precedence over slot text")

func _test_forged_rpg_abilities_rejected() -> void:
	# Rule disabled: forged state must be cleared and never used.
	var disabled_hero := _warrior(2)
	disabled_hero["hp"] = 20
	disabled_hero["max_hp"] = 145
	disabled_hero["rpg_abilities"] = _forged_abilities()
	var disabled_data := _setup_battle([disabled_hero], _combat_rules({"rpg_abilities_enabled": false}), 21, true)
	var disabled_battle = disabled_data["battle"]
	disabled_battle.start()
	disabled_battle.advance(0.85)
	_check(_events_of_type(disabled_data["events"], "ability_used").is_empty(), "forged disabled: no abilities")
	_check(_events_of_type(disabled_data["events"], "hero_attack").size() == 1, "forged disabled: one normal attack")
	_check(not (disabled_battle.party[0] as Dictionary).has("rpg_abilities"), "forged disabled: state cleared")

	# No catalogs: forged state must be cleared.
	var no_cat_hero := _warrior(2)
	no_cat_hero["hp"] = 20
	no_cat_hero["rpg_abilities"] = _forged_abilities()
	var no_cat_data := _setup_battle([no_cat_hero], _combat_rules(), 21, false)
	var no_cat_battle = no_cat_data["battle"]
	no_cat_battle.start()
	no_cat_battle.advance(0.85)
	_check(_events_of_type(no_cat_data["events"], "ability_used").is_empty(), "forged no catalogs: no abilities")
	_check(not (no_cat_battle.party[0] as Dictionary).has("rpg_abilities"), "forged no catalogs: state cleared")

	# Invalid rpg with forged state.
	var invalid_hero := _warrior(2)
	(invalid_hero["rpg"] as Dictionary).erase("race_id")
	invalid_hero["hp"] = 20
	invalid_hero["rpg_abilities"] = _forged_abilities()
	var invalid_data := _setup_battle([invalid_hero], _combat_rules(), 21, true)
	var invalid_battle = invalid_data["battle"]
	invalid_battle.start()
	invalid_battle.advance(0.85)
	_check(_events_of_type(invalid_data["events"], "ability_used").is_empty(), "forged invalid rpg: no abilities")
	_check(not (invalid_battle.party[0] as Dictionary).has("rpg_abilities"), "forged invalid rpg: state cleared")

	# Non-warrior class with forged state.
	var archer := _clone_hero("h002")
	archer["hp"] = 20
	archer["max_hp"] = 95
	archer["rpg_abilities"] = _forged_abilities()
	var archer_data := _setup_battle([archer], _combat_rules(), 21, true)
	var archer_battle = archer_data["battle"]
	archer_battle.start()
	archer_battle.advance(0.85)
	_check(_events_of_type(archer_data["events"], "ability_used").is_empty(), "forged archer: no abilities")
	_check(not (archer_battle.party[0] as Dictionary).has("rpg_abilities"), "forged archer: state cleared")

	# Forged state on a valid warrior is replaced by catalog-derived state.
	var valid_hero := _warrior(2)
	valid_hero["hp"] = 20
	valid_hero["rpg_abilities"] = _forged_abilities()
	var valid_data := _setup_battle([valid_hero], _combat_rules(), 21, true)
	var valid_battle = valid_data["battle"]
	var derived_state: Dictionary = (valid_battle.party[0] as Dictionary).get("rpg_abilities", {})
	_check(String((derived_state.get("ability_action_surge", {}) as Dictionary).get("name", "")) == "Рывок действия", "forged valid: state replaced by catalog definition")
	_check(int((derived_state.get("ability_action_surge", {}) as Dictionary).get("uses_remaining", -1)) == 1, "forged valid: uses bounded by catalog")
	_check(int((derived_state.get("ability_second_wind", {}) as Dictionary).get("uses_remaining", -1)) == 2, "forged valid: second wind uses bounded")

	# Forged state on a valid support hero is replaced by catalog-derived state.
	var forged_support := _clone_hero("h004")
	forged_support["hp"] = 40
	forged_support["max_hp"] = 105
	forged_support["rpg_abilities"] = _forged_healing_abilities()
	var forged_support_data := _setup_battle([forged_support], _combat_rules(), 21, true)
	var forged_support_battle = forged_support_data["battle"]
	var support_derived: Dictionary = (forged_support_battle.party[0] as Dictionary).get("rpg_abilities", {})
	_check(String((support_derived.get("ability_mending_prayer", {}) as Dictionary).get("name", "")) == "Молитва восстановления", "forged support: state replaced by catalog definition")
	_check(int((support_derived.get("ability_mending_prayer", {}) as Dictionary).get("uses_remaining", -1)) == 2, "forged support: mending uses bounded")
	_check(String((support_derived.get("ability_mending_prayer", {}) as Dictionary).get("activation", "")) == "action", "forged support: activation from catalog")
	var support_derived_effects: Variant = (support_derived.get("ability_mending_prayer", {}) as Dictionary).get("effects", [])
	_check(typeof(support_derived_effects) == TYPE_ARRAY and (support_derived_effects as Array).size() == 1 and String(((support_derived_effects as Array)[0] as Dictionary).get("value", "")) == "1d4", "forged support: effects replaced from catalog")
	_check(not support_derived.has("ability_second_wind") and not support_derived.has("ability_action_surge") and not support_derived.has("ability_lay_on_hands"), "forged support: forged foreign abilities dropped")
	forged_support_battle.start()
	forged_support_battle.advance(0.85)
	var forged_support_events := _events_of_type(forged_support_data["events"], "ability_used")
	_check(forged_support_events.size() == 1, "forged support: battle uses derived ability once")
	if forged_support_events.size() == 1:
		var forged_support_heal := int((forged_support_events[0] as Dictionary).get("heal", 0))
		_check(forged_support_heal >= 1 and forged_support_heal <= 4, "forged support: heal bounded by catalog dice (1d4)")

	# Forged state on a valid guardian hero is replaced by catalog-derived state.
	var forged_guardian := _clone_hero("h005")
	forged_guardian["hp"] = 90
	forged_guardian["max_hp"] = 190
	forged_guardian["rpg_abilities"] = _forged_healing_abilities()
	var forged_guardian_data := _setup_battle([forged_guardian], _combat_rules(), 21, true)
	var forged_guardian_battle = forged_guardian_data["battle"]
	var guardian_derived: Dictionary = (forged_guardian_battle.party[0] as Dictionary).get("rpg_abilities", {})
	_check(String((guardian_derived.get("ability_lay_on_hands", {}) as Dictionary).get("name", "")) == "Возложение рук", "forged guardian: state replaced by catalog definition")
	_check(int((guardian_derived.get("ability_lay_on_hands", {}) as Dictionary).get("uses_remaining", -1)) == 1, "forged guardian: lay on hands uses bounded")
	_check(String((guardian_derived.get("ability_lay_on_hands", {}) as Dictionary).get("activation", "")) == "action", "forged guardian: activation from catalog")
	_check(not guardian_derived.has("ability_mending_prayer") and not guardian_derived.has("ability_second_wind"), "forged guardian: forged foreign abilities dropped")
	forged_guardian_battle.start()
	forged_guardian_battle.advance(0.85)
	var forged_guardian_events := _events_of_type(forged_guardian_data["events"], "ability_used")
	_check(forged_guardian_events.size() == 1, "forged guardian: battle uses derived ability once")
	if forged_guardian_events.size() == 1:
		var forged_guardian_heal := int((forged_guardian_events[0] as Dictionary).get("heal", 0))
		_check(forged_guardian_heal >= 1 and forged_guardian_heal <= 8, "forged guardian: heal bounded by catalog dice (1d8)")

func _test_attack_rolls() -> void:
	var manager = BattleManager.new()
	_check(not manager._attack_roll_hits(100, 0, 1), "attack rolls: natural 1 always misses")
	_check(manager._attack_roll_hits(0, 1000, 20), "attack rolls: natural 20 always hits")
	_check(not manager._attack_roll_hits(22, 3, 1), "attack rolls: natural 1 misses even with huge attack")
	_check(manager._attack_roll_hits(22, 3, 2), "attack rolls: natural 2 with bonus hits")
	_check(manager._attack_roll_hits(10, 5, 5), "attack rolls: exact threshold hits")
	_check(not manager._attack_roll_hits(10, 5, 4), "attack rolls: one below threshold misses")
	_check(manager._attack_roll_hits(0, 0, 10), "attack rolls: equal stats need 10")
	_check(not manager._attack_roll_hits(0, 0, 9), "attack rolls: equal stats roll 9 misses")
	var archer := _clone_hero("h002")
	var base_event := _run_single_attack(archer, _combat_rules({"rpg_abilities_enabled": false}), 7)
	_check(not base_event.is_empty() and not base_event.has("miss") and not base_event.has("attack_roll") and int(base_event.get("damage", 0)) > 0, "attack rolls: disabled rule keeps legacy hero attack event")
	var attack_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true})
	var miss_seed := 0
	var miss_event := {}
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(archer, attack_rules, candidate)
		if bool(candidate_event.get("miss", false)) and int(candidate_event.get("attack_roll", 0)) == 1:
			miss_seed = candidate
			miss_event = candidate_event
			break
	_check(miss_seed > 0, "attack rolls: found seed with natural 1")
	_check(bool(miss_event.get("miss", false)) and int(miss_event.get("damage", -1)) == 0 and int(miss_event.get("attack_roll", 0)) == 1, "attack rolls: natural 1 misses with zero damage")
	_check(int(miss_event.get("target_hp", 0)) == 1000, "attack rolls: miss keeps enemy hp")
	var hit_seed := 0
	var hit_event := {}
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(archer, attack_rules, candidate)
		if not bool(candidate_event.get("miss", false)) and int(candidate_event.get("attack_roll", 0)) >= 2 and int(candidate_event.get("damage", 0)) > 0:
			hit_seed = candidate
			hit_event = candidate_event
			break
	_check(hit_seed > 0, "attack rolls: found hitting seed")
	_check(not bool(hit_event.get("miss", false)) and int(hit_event.get("attack_roll", 0)) >= 2 and int(hit_event.get("damage", 0)) > 0, "attack rolls: hit carries attack_roll and damage")
	_check(int(hit_event.get("target_hp", 0)) < 1000, "attack rolls: hit reduces enemy hp")
	var weak_hero := _clone_hero("h002")
	weak_hero["attack"] = 0
	weak_hero["defense"] = 1000
	var hard_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "enemy_defense_base": 1000})
	var nat20_seed := 0
	var nat20_event := {}
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(weak_hero, hard_rules, candidate)
		if int(candidate_event.get("attack_roll", 0)) == 20:
			nat20_seed = candidate
			nat20_event = candidate_event
			break
	_check(nat20_seed > 0, "attack rolls: found seed with natural 20")
	_check(not bool(nat20_event.get("miss", false)) and int(nat20_event.get("attack_roll", 0)) == 20, "attack rolls: natural 20 hits against overwhelming defense")
	_check(int(nat20_event.get("damage", 0)) == 1 and int(nat20_event.get("target_hp", -1)) == 999, "attack rolls: natural 20 hit deals minimum damage 1")
	var nat2_event := {}
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(weak_hero, hard_rules, candidate)
		if int(candidate_event.get("attack_roll", 0)) == 2:
			nat2_event = candidate_event
			break
	_check(not nat2_event.is_empty(), "attack rolls: found seed with natural 2")
	_check(bool(nat2_event.get("miss", false)) and int(nat2_event.get("attack_roll", 0)) == 2 and int(nat2_event.get("damage", -1)) == 0, "attack rolls: roll 2 misses against overwhelming defense")
	var tank := _clone_hero("h001")
	tank["attack"] = 0
	tank["defense"] = 1000
	tank["hp"] = 500
	tank["max_hp"] = 500
	var enemy_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 0, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var enemy_miss_found := false
	var enemy_hit_found := false
	var enemy_nat1_found := false
	var enemy_miss_ok := true
	var enemy_hit_ok := true
	for candidate in range(1, 301):
		var battle_data := _setup_battle([tank.duplicate(true)], enemy_rules, candidate, false)
		var enemy_battle = battle_data["battle"]
		enemy_battle.start()
		enemy_battle.advance(0.85)
		for enemy_event in _events_of_type(battle_data["events"], "enemy_attack"):
			var ev: Dictionary = enemy_event
			if bool(ev.get("miss", false)):
				enemy_miss_found = true
				var enemy_miss_roll := int(ev.get("attack_roll", 0))
				if enemy_miss_roll == 1:
					enemy_nat1_found = true
				if int(ev.get("damage", -1)) != 0 or enemy_miss_roll < 1 or enemy_miss_roll > 19 or int(ev.get("target_hp", 0)) != 500:
					enemy_miss_ok = false
			else:
				enemy_hit_found = true
				if int(ev.get("damage", 0)) != 1 or int(ev.get("attack_roll", 0)) != 20 or int(ev.get("target_hp", 0)) != 499:
					enemy_hit_ok = false
		if enemy_miss_found and enemy_hit_found and enemy_nat1_found:
			break
	_check(enemy_miss_found and enemy_miss_ok, "attack rolls: enemy misses against overwhelming defense with zero damage")
	_check(enemy_nat1_found, "attack rolls: enemy natural 1 specifically observed")
	_check(enemy_hit_found and enemy_hit_ok, "attack rolls: enemy natural 20 hits for minimum damage")
	var legacy_enemy_data := _setup_battle([tank.duplicate(true)], _combat_rules({"rpg_abilities_enabled": false, "enemy_attack_base": 5}), 11, false)
	var legacy_battle = legacy_enemy_data["battle"]
	legacy_battle.start()
	legacy_battle.advance(0.85)
	var legacy_enemy_events := _events_of_type(legacy_enemy_data["events"], "enemy_attack")
	_check(legacy_enemy_events.size() == 1 and not (legacy_enemy_events[0] as Dictionary).has("miss") and not (legacy_enemy_events[0] as Dictionary).has("attack_roll"), "attack rolls: disabled rule keeps legacy enemy event")

func _test_attack_rolls_interactions() -> void:
	# M-1: завеса + проверка попадания — триггер по попаданию без завесы.
	var mage := _hero_at_level("h003", 0)
	var veil_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 2, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var deflected_found := false
	var clean_miss_found := false
	var veil_hit_found := false
	var invariant_ok := true
	for candidate in range(1, 301):
		var data := _setup_battle([mage.duplicate(true)], veil_rules, candidate, true)
		var battle = data["battle"]
		battle.start()
		battle.advance(0.85)
		var defense_casts := 0
		for ev in data["events"]:
			if typeof(ev) == TYPE_DICTIONARY and String((ev as Dictionary).get("type", "")) == "spell_cast" and String((ev as Dictionary).get("category", "")) == "defense":
				defense_casts += 1
		for ev in _events_of_type(data["events"], "enemy_attack"):
			var attack_event: Dictionary = ev
			var roll := int(attack_event.get("attack_roll", 0))
			if bool(attack_event.get("miss", false)):
				if roll >= 10:
					if defense_casts < 1 or int(attack_event.get("target_hp", -1)) != 82:
						invariant_ok = false
					elif roll <= 14:
						deflected_found = true
				else:
					if defense_casts > 0 or int(attack_event.get("target_hp", -1)) != 82:
						invariant_ok = false
					else:
						clean_miss_found = true
			else:
				if roll >= 15 and defense_casts >= 1 and int(attack_event.get("damage", 0)) == 1 and int(attack_event.get("target_hp", -1)) == 81:
					veil_hit_found = true
		if not invariant_ok or (deflected_found and clean_miss_found and veil_hit_found):
			break
	_check(invariant_ok, "attack rolls + veil: trigger only on hits without veil; deflected hits consume slot")
	_check(deflected_found, "attack rolls + veil: attack<=defense hit deflected by veil (roll 10..14)")
	_check(clean_miss_found, "attack rolls + veil: miss without veil spends no slot")
	_check(veil_hit_found, "attack rolls + veil: hit with veil deals reduced damage")
	var legacy_veil_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "enemy_attack_base": 2, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var legacy_data := _setup_battle([mage.duplicate(true)], legacy_veil_rules, 5, true)
	var legacy_battle = legacy_data["battle"]
	legacy_battle.start()
	legacy_battle.advance(0.85)
	var legacy_casts := 0
	for ev in legacy_data["events"]:
		if typeof(ev) == TYPE_DICTIONARY and String((ev as Dictionary).get("type", "")) == "spell_cast" and String((ev as Dictionary).get("category", "")) == "defense":
			legacy_casts += 1
	var legacy_enemy_attacks := _events_of_type(legacy_data["events"], "enemy_attack")
	_check(legacy_casts == 0 and legacy_enemy_attacks.size() == 1 and not bool((legacy_enemy_attacks[0] as Dictionary).get("miss", false)) and int((legacy_enemy_attacks[0] as Dictionary).get("damage", 0)) == 1, "attack rolls + veil: disabled rolls keep legacy trigger (attack<=defense no reaction)")
	# Промах героя при включённом крите: бросок крита не выполняется, полей крита нет.
	var crit_attack_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "rpg_critical_enabled": true})
	var crit_miss_event := {}
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(_clone_hero("h002"), crit_attack_rules, candidate)
		if bool(candidate_event.get("miss", false)) and int(candidate_event.get("attack_roll", 0)) == 1:
			crit_miss_event = candidate_event
			break
	_check(not crit_miss_event.is_empty() and not crit_miss_event.has("critical_roll") and not crit_miss_event.has("critical"), "attack rolls: hero miss skips critical roll")
	# Промах не тратит «Добивающий удар» (slayer_used остаётся false).
	var slayer_hero := _hero_at_level("h002", 900)
	var slayer_rules := _combat_rules({"rpg_abilities_enabled": true, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 0, "enemy_defense_base": 0, "enemy_hp_base": 100})
	var slayer_miss_ok := false
	for candidate in range(1, 400):
		var data := _setup_battle([slayer_hero.duplicate(true)], slayer_rules, candidate, true)
		var battle = data["battle"]
		battle.start()
		battle.advance(0.85)
		battle.advance(0.85)
		var hero_attacks := _events_of_type(data["events"], "hero_attack")
		if hero_attacks.size() >= 2:
			var first_attack: Dictionary = hero_attacks[0]
			var second_attack: Dictionary = hero_attacks[1]
			if not bool(first_attack.get("miss", false)) and bool(second_attack.get("miss", false)) and int(second_attack.get("attack_roll", 0)) == 1:
				var passive_state: Variant = (battle.party[0] as Dictionary).get("rpg_passive_round", {})
				slayer_miss_ok = typeof(passive_state) == TYPE_DICTIONARY and not bool((passive_state as Dictionary).get("slayer_used", true))
				break
	_check(slayer_miss_ok, "attack rolls: slayer bonus not consumed on miss")
	# «Рывок действия» и обычная атака — отдельные броски d20.
	var surge_hero := _hero_at_level("h001", 300)
	var surge_rules := _combat_rules({"rpg_abilities_enabled": true, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 0, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var surge_data := _setup_battle([surge_hero.duplicate(true)], surge_rules, 3, true)
	var surge_battle = surge_data["battle"]
	surge_battle.start()
	surge_battle.advance(0.85)
	var surge_attacks := _events_of_type(surge_data["events"], "hero_attack")
	_check(surge_attacks.size() == 2 and (surge_attacks[0] as Dictionary).has("attack_roll") and (surge_attacks[1] as Dictionary).has("attack_roll"), "attack rolls: action surge and normal attack roll separately")
	# Экипировка участвует в пороге попадания (лук +3: бросок 2 попадает по защите 20).
	var equip_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "rpg_equipment_enabled": true, "enemy_defense_base": 20})
	var no_equip_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "rpg_equipment_enabled": false, "enemy_defense_base": 20})
	var equip_seed := 0
	for candidate in range(1, 300):
		var candidate_event := _run_single_attack(_clone_hero("h002"), equip_rules, candidate)
		if int(candidate_event.get("attack_roll", 0)) == 2:
			equip_seed = candidate
			break
	_check(equip_seed > 0, "attack rolls + equipment: found seed with roll 2")
	if equip_seed > 0:
		var equip_hit := _run_single_attack(_clone_hero("h002"), equip_rules, equip_seed)
		var plain_miss := _run_single_attack(_clone_hero("h002"), no_equip_rules, equip_seed)
		_check(not bool(equip_hit.get("miss", false)) and int(equip_hit.get("damage", 0)) > 0, "attack rolls + equipment: bow bonus makes roll 2 hit defense 20")
		_check(bool(plain_miss.get("miss", false)) and int(plain_miss.get("damage", -1)) == 0, "attack rolls + equipment: without equipment roll 2 misses defense 20")
	# Летальное попадание врага: hero_defeated содержит attack_roll.
	var fragile_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 100, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var fragile := _clone_hero("h003")
	fragile["hp"] = 1
	fragile["max_hp"] = 1
	var defeated_found := false
	var defeated_ok := false
	for candidate in range(1, 60):
		var data := _setup_battle([fragile.duplicate(true)], fragile_rules, candidate, false)
		var battle = data["battle"]
		battle.start()
		battle.advance(0.85)
		var defeated_events := _events_of_type(data["events"], "hero_defeated")
		if not defeated_events.is_empty():
			defeated_found = true
			var defeat_event: Dictionary = defeated_events[0]
			defeated_ok = defeat_event.has("attack_roll") and int(defeat_event.get("attack_roll", 0)) >= 2
			break
	_check(defeated_found and defeated_ok, "attack rolls: hero_defeated event carries attack_roll")

func _test_conditions() -> void:
	# --- _roll_attack_d20: преимущество/помеха/взаимное гашение ---
	var roller = BattleManager.new(12345)
	var advantage_ok := true
	var disadvantage_ok := true
	var normal_ok := true
	var cancel_ok := true
	for _index in range(200):
		var adv: Dictionary = roller._roll_attack_d20(true, false)
		var adv_rolls: Array = adv.get("rolls", [])
		if String(adv.get("mode", "")) != "advantage" or adv_rolls.size() != 2 or int(adv["roll"]) != maxi(int(adv_rolls[0]), int(adv_rolls[1])):
			advantage_ok = false
		var dis: Dictionary = roller._roll_attack_d20(false, true)
		var dis_rolls: Array = dis.get("rolls", [])
		if String(dis.get("mode", "")) != "disadvantage" or dis_rolls.size() != 2 or int(dis["roll"]) != mini(int(dis_rolls[0]), int(dis_rolls[1])):
			disadvantage_ok = false
		var norm: Dictionary = roller._roll_attack_d20(false, false)
		var norm_rolls: Array = norm.get("rolls", [])
		if String(norm.get("mode", "")) != "" or norm_rolls.size() != 1 or int(norm["roll"]) != int(norm_rolls[0]):
			normal_ok = false
		var cancel: Dictionary = roller._roll_attack_d20(true, true)
		var cancel_rolls: Array = cancel.get("rolls", [])
		if String(cancel.get("mode", "")) != "" or cancel_rolls.size() != 1 or int(cancel["roll"]) != int(cancel_rolls[0]):
			cancel_ok = false
	_check(advantage_ok, "conditions: advantage keeps best of two d20")
	_check(disadvantage_ok, "conditions: disadvantage keeps worst of two d20")
	_check(normal_ok, "conditions: normal roll is a single d20")
	_check(cancel_ok, "conditions: advantage and disadvantage cancel to single d20")

	# --- helpers: defense bonus / advantage flags по активным состояниям ---
	var helper = BattleManager.new(1)
	helper.rpg_conditions_enabled = true
	var shielded_unit := {"name": "Цель", "defense": 10, "rpg_conditions": {"condition_shielded": {"id": "condition_shielded", "remaining_rounds": 10, "duration_rounds": 10, "defense_bonus": 2, "attack_advantage": false, "attack_disadvantage": false}}}
	_check(helper._effective_defense(shielded_unit) == 12, "conditions: shielded adds +2 defense")
	_check(not helper._condition_attack_advantage(shielded_unit) and not helper._condition_attack_disadvantage(shielded_unit), "conditions: shielded has no advantage flags")
	var helped_unit := {"name": "Цель", "defense": 10, "rpg_conditions": {"condition_helped": {"defense_bonus": 0, "attack_advantage": true, "attack_disadvantage": false}}}
	_check(helper._condition_attack_advantage(helped_unit) and not helper._condition_attack_disadvantage(helped_unit) and helper._effective_defense(helped_unit) == 10, "conditions: helped grants advantage against unit")
	var frightened_unit := {"name": "Цель", "defense": 10, "rpg_conditions": {"condition_frightened": {"defense_bonus": 0, "attack_advantage": false, "attack_disadvantage": true}}}
	_check(helper._condition_attack_disadvantage(frightened_unit) and not helper._condition_attack_advantage(frightened_unit), "conditions: frightened imposes attack disadvantage")
	var multi_unit := {"name": "Цель", "defense": 5, "rpg_conditions": {"a": {"defense_bonus": 2}, "b": {"defense_bonus": 3}, "bad": "x"}}
	_check(helper._effective_defense(multi_unit) == 10, "conditions: defense bonuses sum and malformed entries ignored")
	helper.rpg_conditions_enabled = false
	_check(helper._effective_defense(shielded_unit) == 10 and not helper._condition_attack_advantage(helped_unit) and not helper._condition_attack_disadvantage(frightened_unit), "conditions: disabled rule ignores condition effects")
	helper.rpg_conditions_enabled = true
	var no_conditions_unit := {"name": "Цель", "defense": 7}
	_check(helper._effective_defense(no_conditions_unit) == 7 and not helper._condition_attack_advantage(no_conditions_unit), "conditions: unit without conditions unaffected")

	# --- forged runtime conditions из входа отбрасываются в setup ---
	var forged_hero := _clone_hero("h002")
	forged_hero["rpg_conditions"] = {"condition_shielded": {"id": "condition_shielded", "remaining_rounds": 99, "duration_rounds": 99, "defense_bonus": 99, "attack_advantage": true, "attack_disadvantage": true}}
	var forged_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_conditions_enabled": true, "rpg_attack_rolls_enabled": true})
	var forged_data := _setup_battle([forged_hero], forged_rules, 5, false)
	var forged_battle = forged_data["battle"]
	_check(not (forged_battle.party[0] as Dictionary).has("rpg_conditions") and forged_battle._effective_defense(forged_battle.party[0]) == int(forged_battle.party[0].defense), "conditions: forged rpg_conditions dropped in setup")
	forged_battle.start()
	forged_battle.advance(0.85)
	var forged_attacks := _events_of_type(forged_data["events"], "hero_attack")
	_check(forged_attacks.size() == 1 and not (forged_attacks[0] as Dictionary).has("attack_mode") and ((forged_attacks[0] as Dictionary).get("attack_rolls", []) as Array).size() == 1, "conditions: forged input does not grant advantage or disadvantage")

	# --- «Щит веры»: Поддержка накладывает «Под защитой» (+2 защиты), 10 раундов ---
	# В сценариях состояний из known_spells убрана «Мерцающая завеса», чтобы
	# реакция не перехватывала ячейки и не искажала проверку щита/помочи.
	var support := _clone_hero("h004")
	support["hp"] = 105
	support["max_hp"] = 105
	support["alive"] = true
	(support["rpg"] as Dictionary)["known_spells"] = ["spell_mending_light", "spell_shield_of_faith", "spell_guiding_bolt"]
	var support_defense := int(support.get("defense", 0))
	# Порог попадания врага без щита: бросок >= 2; со щитом (+2): бросок >= 4.
	# Урон: без щита 8, со щитом 6.
	var shield_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": true,
		"rpg_attack_rolls_enabled": true,
		"enemy_attack_base": support_defense + 8,
		"enemy_defense_base": 0,
		"enemy_hp_base": 1000
	})
	var shield_cast_found := false
	var shield_applied_found := false
	var shielded_miss_found := false
	var shielded_hit_found := false
	var shield_invariant_ok := true
	for candidate in range(1, 400):
		var shield_data := _setup_battle([support.duplicate(true)], shield_rules, candidate, true)
		var shield_battle = shield_data["battle"]
		shield_battle.start()
		shield_battle.advance(0.85)
		var cast_found := false
		for spell_event in _events_of_type(shield_data["events"], "spell_cast"):
			var se: Dictionary = spell_event
			if String(se.get("spell_id", "")) == "spell_shield_of_faith" and String(se.get("category", "")) == "buff":
				cast_found = true
				if int(se.get("slot_remaining", -1)) != 1:
					shield_invariant_ok = false
		if not cast_found:
			shield_invariant_ok = false
		var applied := _events_of_type(shield_data["events"], "condition_applied")
		if applied.size() == 1 and String((applied[0] as Dictionary).get("condition_id", "")) == "condition_shielded" and String((applied[0] as Dictionary).get("target", "")) == String(support.get("name", "")) and int((applied[0] as Dictionary).get("duration_rounds", 0)) == 10:
			shield_applied_found = true
		elif not applied.is_empty():
			shield_invariant_ok = false
		if cast_found and applied.size() == 1:
			shield_cast_found = true
		var hero_conditions: Variant = shield_battle.party[0].get("rpg_conditions", {})
		if typeof(hero_conditions) != TYPE_DICTIONARY or not (hero_conditions as Dictionary).has("condition_shielded") or int(((hero_conditions as Dictionary)["condition_shielded"] as Dictionary).get("remaining_rounds", -1)) != 9:
			shield_invariant_ok = false
		var enemy_attacks := _events_of_type(shield_data["events"], "enemy_attack")
		if enemy_attacks.size() != 1:
			shield_invariant_ok = false
		else:
			var enemy_event: Dictionary = enemy_attacks[0]
			var enemy_roll := int(enemy_event.get("attack_roll", 0))
			if bool(enemy_event.get("miss", false)):
				if enemy_roll < 1 or enemy_roll > 3 or int(enemy_event.get("damage", -1)) != 0 or int(enemy_event.get("target_hp", -1)) != 105:
					shield_invariant_ok = false
				elif enemy_roll >= 2:
					shielded_miss_found = true
			else:
				if enemy_roll < 4 or int(enemy_event.get("damage", 0)) != 6 or int(enemy_event.get("target_hp", -1)) != 99:
					shield_invariant_ok = false
				shielded_hit_found = true
		if shielded_miss_found and shielded_hit_found:
			break
	_check(shield_cast_found and shield_invariant_ok, "conditions: shield of faith casts buff, spends slot and applies shielded")
	_check(shield_applied_found, "conditions: condition_applied event for shielded with 10 rounds")
	_check(shielded_miss_found, "conditions: shielded raises hit threshold by 2")
	_check(shielded_hit_found, "conditions: shielded reduces incoming damage by 2")

	# --- Длительность 10 раундов: истечение в конце 10-го раунда ---
	var long_support := _clone_hero("h004")
	long_support["hp"] = 5000
	long_support["max_hp"] = 5000
	long_support["alive"] = true
	var duration_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": true,
		"enemy_attack_base": 0,
		"enemy_defense_base": 0,
		"enemy_hp_base": 100000
	})
	var duration_data := _setup_battle([long_support], duration_rules, 9, true)
	var duration_battle = duration_data["battle"]
	duration_battle.start()
	var active_after_nine := false
	for round_index in range(9):
		duration_battle.advance(0.85)
		if round_index == 8:
			var cond_after_nine: Variant = duration_battle.party[0].get("rpg_conditions", {})
			active_after_nine = typeof(cond_after_nine) == TYPE_DICTIONARY and (cond_after_nine as Dictionary).has("condition_shielded") and int(((cond_after_nine as Dictionary)["condition_shielded"] as Dictionary).get("remaining_rounds", 0)) == 1
	duration_battle.advance(0.85)
	var cond_after_ten: Variant = duration_battle.party[0].get("rpg_conditions", {})
	var expired_after_ten := typeof(cond_after_ten) == TYPE_DICTIONARY and not (cond_after_ten as Dictionary).has("condition_shielded")
	var shield_expired_events := 0
	for expired_event in _events_of_type(duration_data["events"], "condition_expired"):
		if String((expired_event as Dictionary).get("condition_id", "")) == "condition_shielded" and String((expired_event as Dictionary).get("reason", "")) == "expired":
			shield_expired_events += 1
	_check(active_after_nine, "conditions: shielded still active after 9 rounds with 1 round left")
	_check(expired_after_ten and shield_expired_events == 1, "conditions: shielded expires at end of round 10")

	# --- «Путеводный луч»: Поддержка накладывает «Наведённую цель»; состояние
	#     сохраняется до первого броска атаки по цели (без ограничения по раундам,
	#     аудит M-1) и расходуется следующей же атакой ---
	var solo_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": true,
		"rpg_attack_rolls_enabled": true,
		"enemy_attack_base": 0,
		"enemy_defense_base": 0,
		"enemy_hp_base": 100000
	})
	var solo_data := _setup_battle([support.duplicate(true)], solo_rules, 11, true)
	var solo_battle = solo_data["battle"]
	solo_battle.start()
	solo_battle.advance(0.85)
	var solo_round_one_applied := _events_of_type(solo_data["events"], "condition_applied")
	solo_battle.advance(0.85)
	var solo_round_two_applied := _events_of_type(solo_data["events"], "condition_applied")
	var solo_helped_event := {}
	for applied_event in solo_round_two_applied:
		if String((applied_event as Dictionary).get("condition_id", "")) == "condition_helped":
			solo_helped_event = applied_event
	var solo_round_two_casts := _events_of_type(solo_data["events"], "spell_cast")
	var solo_guiding_cast := false
	for cast_event in solo_round_two_casts:
		if String((cast_event as Dictionary).get("spell_id", "")) == "spell_guiding_bolt" and String((cast_event as Dictionary).get("category", "")) == "damage" and int((cast_event as Dictionary).get("damage", 0)) > 0:
			solo_guiding_cast = true
	# Конец 2-го раунда: по цели не били — «Наведённая цель» сохраняется
	# (duration_rounds 0 — до расхода или конца боя).
	var solo_enemy_conditions_after: Variant = solo_battle.enemies[0].get("rpg_conditions", {})
	var solo_helped_persisted := typeof(solo_enemy_conditions_after) == TYPE_DICTIONARY and (solo_enemy_conditions_after as Dictionary).has("condition_helped")
	# 3-й раунд: Поддержка (без ячеек) бьёт обычной атакой — преимущество
	# расходуется ею же, атака идёт с двумя d20.
	solo_battle.advance(0.85)
	var solo_round_three_attacks := _events_of_type(solo_data["events"], "hero_attack")
	var solo_round_three_advantage := solo_round_three_attacks.size() == 1 and String((solo_round_three_attacks[0] as Dictionary).get("attack_mode", "")) == "advantage" and ((solo_round_three_attacks[0] as Dictionary).get("attack_rolls", []) as Array).size() == 2
	var solo_enemy_after_attack: Variant = solo_battle.enemies[0].get("rpg_conditions", {})
	var solo_consumed_after_attack := typeof(solo_enemy_after_attack) == TYPE_DICTIONARY and not (solo_enemy_after_attack as Dictionary).has("condition_helped")
	var solo_expired_reasons: Array = []
	for expired_event in _events_of_type(solo_data["events"], "condition_expired"):
		if String((expired_event as Dictionary).get("condition_id", "")) == "condition_helped":
			solo_expired_reasons.append(String((expired_event as Dictionary).get("reason", "")))
	_check(solo_round_one_applied.size() == 1 and String((solo_round_one_applied[0] as Dictionary).get("condition_id", "")) == "condition_shielded", "conditions: round one applies only shielded")
	_check(solo_guiding_cast and not solo_helped_event.is_empty() and String(solo_helped_event.get("target", "")) == String(solo_battle.enemies[0].get("name", "")) and int(solo_helped_event.get("duration_rounds", 0)) == 0, "conditions: guiding bolt damages and applies helped to enemy")
	_check(solo_helped_persisted and solo_round_three_advantage and solo_consumed_after_attack and solo_expired_reasons == ["consumed"], "conditions: helped persists until the next attack roll and is consumed by it")

	# --- «Наведённая цель» + второй боец: преимущество на следующий бросок атаки ---
	var archer := _clone_hero("h002")
	archer["hp"] = 120
	archer["max_hp"] = 120
	archer["alive"] = true
	var helped_found := false
	var helped_consumed_found := false
	var helped_nat1_kept_found := false
	var helped_ok := true
	var helped_nat1_miss_ok := true
	for candidate in range(1, 400):
		var pair_data := _setup_battle([support.duplicate(true), archer.duplicate(true)], solo_rules, candidate, true)
		var pair_battle = pair_data["battle"]
		pair_battle.start()
		pair_battle.advance(0.85)
		pair_battle.advance(0.85)
		var hero_attacks := _events_of_type(pair_data["events"], "hero_attack")
		var helped_attack := {}
		for attack_event in hero_attacks:
			var ae: Dictionary = attack_event
			if String(ae.get("attack_mode", "")) == "advantage":
				helped_attack = ae
		if helped_attack.is_empty():
			continue
		helped_found = true
		var rolls: Array = helped_attack.get("attack_rolls", [])
		if rolls.size() != 2 or int(helped_attack.get("attack_roll", 0)) != maxi(int(rolls[0]), int(rolls[1])) or String(helped_attack.get("actor", "")) != String(archer.get("name", "")):
			helped_ok = false
		if rolls.has(1) and maxi(int(rolls[0]), int(rolls[1])) >= 2 and not bool(helped_attack.get("miss", false)) and int(helped_attack.get("damage", 0)) > 0:
			helped_nat1_kept_found = true
		if rolls.has(1) and maxi(int(rolls[0]), int(rolls[1])) == 1:
			if not bool(helped_attack.get("miss", false)) or int(helped_attack.get("damage", -1)) != 0:
				helped_nat1_miss_ok = false
		var enemy_conditions: Variant = pair_battle.enemies[0].get("rpg_conditions", {})
		if typeof(enemy_conditions) == TYPE_DICTIONARY and (enemy_conditions as Dictionary).has("condition_helped"):
			helped_ok = false
		for expired_event in _events_of_type(pair_data["events"], "condition_expired"):
			if String((expired_event as Dictionary).get("condition_id", "")) == "condition_helped" and String((expired_event as Dictionary).get("reason", "")) == "consumed":
				helped_consumed_found = true
		if helped_found and helped_nat1_kept_found:
			break
	_check(helped_found and helped_ok and helped_nat1_miss_ok, "conditions: helped grants advantage (best of two d20) to next hero attack")
	_check(helped_consumed_found, "conditions: helped consumed after the attack roll")
	_check(helped_nat1_kept_found, "conditions: natural 1 die with advantage does not auto-miss when the other die hits")

	# --- Помеха (Испуг): атака героя с помехой ---
	var fright_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_conditions_enabled": true, "rpg_attack_rolls_enabled": true})
	var fright_data := _setup_battle([archer.duplicate(true)], fright_rules, 31, false)
	var fright_battle = fright_data["battle"]
	fright_battle._apply_condition(fright_battle.party[0], {"id": "condition_frightened", "name": "Испуг", "duration_rounds": 10, "defense_bonus": 0, "attack_advantage": false, "attack_disadvantage": true}, "")
	fright_battle.start()
	fright_battle.advance(0.85)
	var fright_applied := _events_of_type(fright_data["events"], "condition_applied")
	var fright_attacks := _events_of_type(fright_data["events"], "hero_attack")
	var fright_mode_ok := fright_attacks.size() == 1
	if fright_mode_ok:
		var fright_attack: Dictionary = fright_attacks[0]
		var fright_rolls: Array = fright_attack.get("attack_rolls", [])
		fright_mode_ok = String(fright_attack.get("attack_mode", "")) == "disadvantage" and fright_rolls.size() == 2 and int(fright_attack.get("attack_roll", 0)) == mini(int(fright_rolls[0]), int(fright_rolls[1]))
	_check(fright_applied.size() == 1 and String((fright_applied[0] as Dictionary).get("condition_id", "")) == "condition_frightened", "conditions: frightened condition_applied event")
	_check(fright_mode_ok, "conditions: frightened hero attacks with disadvantage (worst of two d20)")

	# --- Взаимное гашение: помеха героя + преимущество по цели → один d20 ---
	var cancel_data := _setup_battle([archer.duplicate(true)], fright_rules, 37, false)
	var cancel_battle = cancel_data["battle"]
	cancel_battle._apply_condition(cancel_battle.party[0], {"id": "condition_frightened", "name": "Испуг", "duration_rounds": 10, "defense_bonus": 0, "attack_advantage": false, "attack_disadvantage": true}, "")
	cancel_battle._apply_condition(cancel_battle.enemies[0], {"id": "condition_helped", "name": "Наведённая цель", "duration_rounds": 1, "defense_bonus": 0, "attack_advantage": true, "attack_disadvantage": false}, "")
	cancel_battle.start()
	cancel_battle.advance(0.85)
	var cancel_attacks := _events_of_type(cancel_data["events"], "hero_attack")
	var cancel_consumed := false
	for expired_event in _events_of_type(cancel_data["events"], "condition_expired"):
		if String((expired_event as Dictionary).get("condition_id", "")) == "condition_helped" and String((expired_event as Dictionary).get("reason", "")) == "consumed":
			cancel_consumed = true
	var cancel_enemy_conditions: Variant = cancel_battle.enemies[0].get("rpg_conditions", {})
	_check(cancel_attacks.size() == 1 and not (cancel_attacks[0] as Dictionary).has("attack_mode") and ((cancel_attacks[0] as Dictionary).get("attack_rolls", []) as Array).size() == 1, "conditions: advantage and disadvantage cancel to single d20 in battle")
	_check(cancel_consumed and typeof(cancel_enemy_conditions) == TYPE_DICTIONARY and not (cancel_enemy_conditions as Dictionary).has("condition_helped"), "conditions: helped consumed after roll even when cancelled")

	# --- Помеха врага: атака врага с помехой ---
	var enemy_fright_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_conditions_enabled": true, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 20, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var enemy_fright_data := _setup_battle([_clone_hero("h001")], enemy_fright_rules, 41, false)
	var enemy_fright_battle = enemy_fright_data["battle"]
	enemy_fright_battle._apply_condition(enemy_fright_battle.enemies[0], {"id": "condition_frightened", "name": "Испуг", "duration_rounds": 10, "defense_bonus": 0, "attack_advantage": false, "attack_disadvantage": true}, "")
	enemy_fright_battle.start()
	enemy_fright_battle.advance(0.85)
	var enemy_fright_attacks := _events_of_type(enemy_fright_data["events"], "enemy_attack")
	var enemy_fright_ok := enemy_fright_attacks.size() == 1
	if enemy_fright_ok:
		var enemy_fright_attack: Dictionary = enemy_fright_attacks[0]
		var enemy_fright_rolls: Array = enemy_fright_attack.get("attack_rolls", [])
		enemy_fright_ok = String(enemy_fright_attack.get("attack_mode", "")) == "disadvantage" and enemy_fright_rolls.size() == 2 and int(enemy_fright_attack.get("attack_roll", 0)) == mini(int(enemy_fright_rolls[0]), int(enemy_fright_rolls[1]))
	_check(enemy_fright_ok, "conditions: frightened enemy attacks with disadvantage")

	# --- правила выключены: состояния не накладываются и не влияют ---
	var off_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_conditions_enabled": false, "rpg_attack_rolls_enabled": true})
	var off_data := _setup_battle([archer.duplicate(true)], off_rules, 43, false)
	var off_battle = off_data["battle"]
	off_battle._apply_condition(off_battle.party[0], {"id": "condition_frightened", "name": "Испуг", "duration_rounds": 10, "defense_bonus": 0, "attack_advantage": false, "attack_disadvantage": true}, "")
	off_battle.start()
	off_battle.advance(0.85)
	var off_attacks := _events_of_type(off_data["events"], "hero_attack")
	var off_applied := _events_of_type(off_data["events"], "condition_applied")
	_check(off_applied.is_empty() and not (off_battle.party[0] as Dictionary).has("rpg_conditions") and off_attacks.size() == 1 and not (off_attacks[0] as Dictionary).has("attack_mode") and ((off_attacks[0] as Dictionary).get("attack_rolls", []) as Array).size() == 1, "conditions: disabled rule ignores applied conditions and keeps normal rolls")

	# --- малформленные/неподдержанные состояния в каталоге: заклинание пропускается ---
	var bad_cond_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_cond_catalog["conditions"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "condition_shielded":
			(entry as Dictionary)["effects"] = [{"type": "unknown_effect"}]
	var bad_cond_spells: Dictionary = _combat.spell_state(_clone_hero("h004"), bad_cond_catalog).get("spells", {})
	_check(not bad_cond_spells.has("spell_shield_of_faith") and bad_cond_spells.has("spell_guiding_bolt"), "conditions: condition with unknown effect skips applying spell")
	var missing_cond_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (missing_cond_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_guiding_bolt":
			(entry as Dictionary)["condition_ids"] = ["condition_helped", "condition_missing"]
	_check(not (_combat.spell_state(_clone_hero("h004"), missing_cond_catalog).get("spells", {}) as Dictionary).has("spell_guiding_bolt"), "conditions: unknown condition id skips spell")
	var duplicate_cond_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (duplicate_cond_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_guiding_bolt":
			(entry as Dictionary)["condition_ids"] = ["condition_helped", "condition_helped"]
	_check(not (_combat.spell_state(_clone_hero("h004"), duplicate_cond_catalog).get("spells", {}) as Dictionary).has("spell_guiding_bolt"), "conditions: duplicate condition id skips spell")
	var malformed_ids_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (malformed_ids_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_guiding_bolt":
			(entry as Dictionary)["condition_ids"] = "condition_helped"
	_check(not (_combat.spell_state(_clone_hero("h004"), malformed_ids_catalog).get("spells", {}) as Dictionary).has("spell_guiding_bolt"), "conditions: non-array condition_ids skips spell")
	var slowed_spell_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (slowed_spell_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_shield_of_faith":
			(entry as Dictionary)["condition_ids"] = ["condition_slowed"]
	var slowed_spells: Dictionary = _combat.spell_state(_clone_hero("h004"), slowed_spell_catalog).get("spells", {})
	_check(not slowed_spells.has("spell_shield_of_faith"), "conditions: unsupported spell condition (slowed) skips spell")
	var slowed_catalog_index := {}
	for entry in (_catalogs["conditions"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "condition_slowed":
			slowed_catalog_index["condition_slowed"] = entry
	var slowed_runtime: Dictionary = _combat._spell_condition_entry("condition_slowed", slowed_catalog_index)
	_check(not slowed_runtime.is_empty() and int(slowed_runtime.get("defense_bonus", -1)) == 0 and not bool(slowed_runtime.get("attack_advantage", true)) and not bool(slowed_runtime.get("attack_disadvantage", true)), "conditions: movement-only condition normalizes without combat effect")

	# --- «Наведённая цель» сохраняется до первого броска атаки, даже если
	#     Поддержка последняя в отряде (порядок [Лучник, Поддержка]) ---
	var late_data := _setup_battle([archer.duplicate(true), support.duplicate(true)], solo_rules, 13, true)
	var late_battle = late_data["battle"]
	late_battle.start()
	late_battle.advance(0.85)
	late_battle.advance(0.85)
	var late_enemy_after_two: Variant = late_battle.enemies[0].get("rpg_conditions", {})
	var late_persisted := typeof(late_enemy_after_two) == TYPE_DICTIONARY and (late_enemy_after_two as Dictionary).has("condition_helped")
	late_battle.advance(0.85)
	var late_attacks := _events_of_type(late_data["events"], "hero_attack")
	var late_advantage_found := false
	for attack_event in late_attacks:
		var late_attack: Dictionary = attack_event
		if String(late_attack.get("actor", "")) == String(archer.get("name", "")) and String(late_attack.get("attack_mode", "")) == "advantage":
			var late_rolls: Array = late_attack.get("attack_rolls", [])
			if late_rolls.size() == 2 and int(late_attack.get("attack_roll", 0)) == maxi(int(late_rolls[0]), int(late_rolls[1])):
				late_advantage_found = true
	var late_enemy_after: Variant = late_battle.enemies[0].get("rpg_conditions", {})
	var late_consumed := typeof(late_enemy_after) == TYPE_DICTIONARY and not (late_enemy_after as Dictionary).has("condition_helped")
	_check(late_persisted and late_advantage_found and late_consumed, "conditions: helped persists to the next round and is consumed by the next attack (support last in party)")

	# --- Преимущество расходуется и при промахе ---
	var weak_archer := _clone_hero("h002")
	weak_archer["attack"] = 0
	weak_archer["hp"] = 120
	weak_archer["max_hp"] = 120
	var miss_adv_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_conditions_enabled": true,
		"rpg_attack_rolls_enabled": true,
		"enemy_defense_base": 1000,
		"enemy_hp_base": 1000
	})
	var miss_adv_found := false
	var miss_adv_consumed := false
	var miss_adv_ok := true
	for candidate in range(1, 300):
		var ma_data := _setup_battle([weak_archer.duplicate(true)], miss_adv_rules, candidate, false)
		var ma_battle = ma_data["battle"]
		ma_battle._apply_condition(ma_battle.enemies[0], {"id": "condition_helped", "name": "Наведённая цель", "duration_rounds": 0, "defense_bonus": 0, "attack_advantage": true, "attack_disadvantage": false}, "")
		ma_battle.start()
		ma_battle.advance(0.85)
		var ma_attacks := _events_of_type(ma_data["events"], "hero_attack")
		if ma_attacks.size() != 1:
			continue
		var ma_attack: Dictionary = ma_attacks[0]
		if not bool(ma_attack.get("miss", false)) or int(ma_attack.get("attack_roll", 0)) >= 20:
			continue
		miss_adv_found = true
		var ma_rolls: Array = ma_attack.get("attack_rolls", [])
		if String(ma_attack.get("attack_mode", "")) != "advantage" or ma_rolls.size() != 2 or int(ma_attack.get("attack_roll", 0)) != maxi(int(ma_rolls[0]), int(ma_rolls[1])) or int(ma_attack.get("damage", -1)) != 0:
			miss_adv_ok = false
		for expired_event in _events_of_type(ma_data["events"], "condition_expired"):
			if String((expired_event as Dictionary).get("condition_id", "")) == "condition_helped" and String((expired_event as Dictionary).get("reason", "")) == "consumed":
				miss_adv_consumed = true
		break
	_check(miss_adv_found and miss_adv_ok and miss_adv_consumed, "conditions: helped is consumed on a miss too")

	# --- Убийство цели «Путеводным лучом» не накладывает «Наведённую цель» ---
	var killer_support := _clone_hero("h004")
	(killer_support["rpg"] as Dictionary)["known_spells"] = ["spell_guiding_bolt"]
	killer_support["hp"] = 105
	killer_support["max_hp"] = 105
	killer_support["alive"] = true
	var kill_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": true,
		"enemy_hp_base": 1,
		"enemy_defense_base": 0
	})
	var kill_data := _setup_battle([killer_support], kill_rules, 17, true)
	var kill_battle = kill_data["battle"]
	kill_battle.start()
	kill_battle.advance(0.85)
	var kill_applied := _events_of_type(kill_data["events"], "condition_applied")
	var kill_defeated := _events_of_type(kill_data["events"], "enemy_defeated")
	var kill_casts := _events_of_type(kill_data["events"], "spell_cast")
	_check(kill_defeated.size() == 1 and kill_casts.size() == 1 and String((kill_casts[0] as Dictionary).get("spell_id", "")) == "spell_guiding_bolt" and kill_applied.is_empty(), "conditions: guiding bolt killing the target applies no condition")

	# --- rpg_conditions_enabled=false при включённых заклинаниях: остаются
	#     только «Тёплый свет» и «Мерцающая завеса» ---
	var no_cond_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "rpg_conditions_enabled": false, "enemy_attack_base": 25})
	var no_cond_support := _clone_hero("h004")
	no_cond_support["hp"] = 105
	no_cond_support["max_hp"] = 105
	no_cond_support["alive"] = true
	var no_cond_data := _setup_battle([no_cond_support], no_cond_rules, 19, true)
	var no_cond_battle = no_cond_data["battle"]
	no_cond_battle.start()
	no_cond_battle.advance(0.85)
	var no_cond_casts := _events_of_type(no_cond_data["events"], "spell_cast")
	var no_cond_ok := no_cond_casts.size() == 1 and String((no_cond_casts[0] as Dictionary).get("spell_id", "")) == "spell_warding_veil" and _events_of_type(no_cond_data["events"], "condition_applied").is_empty() and _events_of_type(no_cond_data["events"], "hero_attack").size() == 1
	_check(no_cond_ok, "conditions: disabled conditions with spells enabled keeps only mending light and warding veil")

	# --- «Под защитой» + реакция «Мерцающая завеса»: эффективная защита
	#     складывается в пороге попадания и уроне ---
	var combo_support := _clone_hero("h004")
	combo_support["hp"] = 105
	combo_support["max_hp"] = 105
	combo_support["alive"] = true
	var combo_defense := int(combo_support.get("defense", 0))
	# Атака врага = защита + 10. Со щитом (+2) порог попадания — бросок >= 2;
	# с завесой (+5, всего +7) — бросок >= 7, урон 3.
	var combo_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_conditions_enabled": true,
		"rpg_attack_rolls_enabled": true,
		"enemy_attack_base": combo_defense + 10,
		"enemy_defense_base": 0,
		"enemy_hp_base": 1000
	})
	var combo_deflected := false
	var combo_hit_found := false
	var combo_ok := true
	for candidate in range(1, 500):
		var combo_data := _setup_battle([combo_support.duplicate(true)], combo_rules, candidate, true)
		var combo_battle = combo_data["battle"]
		combo_battle.start()
		combo_battle.advance(0.85)
		var combo_casts := _events_of_type(combo_data["events"], "spell_cast")
		var combo_buff_casts := 0
		var combo_veil_casts := 0
		for cast_event in combo_casts:
			var combo_cast: Dictionary = cast_event
			if String(combo_cast.get("spell_id", "")) == "spell_shield_of_faith":
				combo_buff_casts += 1
			elif String(combo_cast.get("spell_id", "")) == "spell_warding_veil":
				combo_veil_casts += 1
		if combo_buff_casts != 1:
			combo_ok = false
		var combo_attacks := _events_of_type(combo_data["events"], "enemy_attack")
		if combo_attacks.size() != 1:
			combo_ok = false
		else:
			var combo_attack: Dictionary = combo_attacks[0]
			var combo_roll := int(combo_attack.get("attack_roll", 0))
			if bool(combo_attack.get("miss", false)):
				if combo_roll <= 1:
					if combo_veil_casts != 0 or int(combo_attack.get("target_hp", -1)) != 105:
						combo_ok = false
				elif combo_roll <= 6:
					if combo_veil_casts != 1 or int(combo_attack.get("damage", -1)) != 0 or int(combo_attack.get("target_hp", -1)) != 105:
						combo_ok = false
					combo_deflected = true
				else:
					combo_ok = false
			else:
				if combo_roll < 7 or combo_veil_casts != 1 or int(combo_attack.get("damage", 0)) != 3 or int(combo_attack.get("target_hp", -1)) != 102:
					combo_ok = false
				combo_hit_found = true
		if combo_deflected and combo_hit_found:
			break
	_check(combo_ok and combo_deflected and combo_hit_found, "conditions: shielded and warding veil stack in hit threshold and damage")

	# --- состояния заклинаний: цель и совместимость (аудит M-2) ---
	# 1) Заклинание урона с помехой на врага (condition_frightened): цель enemy, применяется.
	var fright_spell_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (fright_spell_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_guiding_bolt":
			(entry as Dictionary)["condition_ids"] = ["condition_frightened"]
	var fright_spell_state: Dictionary = _combat.spell_state(_clone_hero("h004"), fright_spell_catalog).get("spells", {})
	var fright_spell: Dictionary = fright_spell_state.get("spell_guiding_bolt", {})
	_check(String(fright_spell.get("condition_target", "")) == "enemy" and (fright_spell.get("conditions", []) as Array).size() == 1 and bool((fright_spell["conditions"][0] as Dictionary).get("attack_disadvantage", false)), "conditions: damage spell with frightened targets enemy")
	var fright_apply_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "rpg_conditions_enabled": true, "rpg_attack_rolls_enabled": true, "enemy_attack_base": 20, "enemy_defense_base": 0, "enemy_hp_base": 1000})
	var fright_caster := _clone_hero("h004")
	(fright_caster["rpg"] as Dictionary)["known_spells"] = ["spell_guiding_bolt"]
	fright_caster["hp"] = 105
	fright_caster["max_hp"] = 105
	fright_caster["alive"] = true
	var fright_apply_battle = BattleManager.new(23)
	var fright_party: Array[Dictionary] = [fright_caster.duplicate(true)]
	fright_apply_battle.setup(fright_party, 1, fright_apply_rules, fright_spell_catalog)
	var fright_apply_events: Array = []
	fright_apply_battle.battle_event.connect(func(event: Dictionary) -> void:
		fright_apply_events.append(event.duplicate(true))
	)
	fright_apply_battle.start()
	fright_apply_battle.advance(0.85)
	var fright_apply_applied := _events_of_type(fright_apply_events, "condition_applied")
	var fright_apply_attacks := _events_of_type(fright_apply_events, "enemy_attack")
	_check(fright_apply_applied.size() == 1 and String((fright_apply_applied[0] as Dictionary).get("condition_id", "")) == "condition_frightened" and String((fright_apply_applied[0] as Dictionary).get("target", "")) == String(fright_apply_battle.enemies[0].get("name", "")) and fright_apply_attacks.size() == 1 and String((fright_apply_attacks[0] as Dictionary).get("attack_mode", "")) == "disadvantage", "conditions: guiding bolt with frightened debuffs enemy attack")
	# 2) Заклинание лечения с self-состоянием (condition_shielded): лечит и накладывает щит.
	var heal_cond_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (heal_cond_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_mending_light":
			(entry as Dictionary)["condition_ids"] = ["condition_shielded"]
	var heal_cond_state: Dictionary = _combat.spell_state(_clone_hero("h004"), heal_cond_catalog).get("spells", {})
	var heal_cond_spell: Dictionary = heal_cond_state.get("spell_mending_light", {})
	_check(String(heal_cond_spell.get("condition_target", "")) == "self" and (heal_cond_spell.get("conditions", []) as Array).size() == 1, "conditions: heal spell keeps self condition")
	var heal_caster := _clone_hero("h004")
	heal_caster["hp"] = 40
	heal_caster["max_hp"] = 105
	heal_caster["alive"] = true
	var heal_apply_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "rpg_conditions_enabled": true, "enemy_attack_base": 0, "enemy_defense_base": 0, "enemy_hp_base": 100000})
	var heal_apply_battle = BattleManager.new(29)
	var heal_party: Array[Dictionary] = [heal_caster.duplicate(true)]
	heal_apply_battle.setup(heal_party, 1, heal_apply_rules, heal_cond_catalog)
	var heal_apply_events: Array = []
	heal_apply_battle.battle_event.connect(func(event: Dictionary) -> void:
		heal_apply_events.append(event.duplicate(true))
	)
	heal_apply_battle.start()
	heal_apply_battle.advance(0.85)
	var heal_apply_casts := _events_of_type(heal_apply_events, "spell_cast")
	var heal_apply_applied := _events_of_type(heal_apply_events, "condition_applied")
	_check(heal_apply_casts.size() == 1 and String((heal_apply_casts[0] as Dictionary).get("category", "")) == "heal" and heal_apply_applied.size() == 1 and String((heal_apply_applied[0] as Dictionary).get("condition_id", "")) == "condition_shielded" and String((heal_apply_applied[0] as Dictionary).get("target", "")) == String(heal_caster.get("name", "")), "conditions: heal spell applies self condition after healing")
	# 3) Смешанный список состояний → заклинание не подключается.
	var mixed_cond_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (mixed_cond_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_guiding_bolt":
			(entry as Dictionary)["condition_ids"] = ["condition_helped", "condition_shielded"]
	_check(not (_combat.spell_state(_clone_hero("h004"), mixed_cond_catalog).get("spells", {}) as Dictionary).has("spell_guiding_bolt"), "conditions: mixed self and enemy conditions skip spell")
	# 4) Урон с self-состоянием и лечение с enemy-состоянием отклоняются.
	var damage_self_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (damage_self_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_cinder_fan":
			(entry as Dictionary)["condition_ids"] = ["condition_shielded"]
	_check(not (_combat.spell_state(_clone_hero("h003"), damage_self_catalog).get("spells", {}) as Dictionary).has("spell_cinder_fan"), "conditions: damage spell with self condition skips spell")
	var heal_enemy_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (heal_enemy_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_mending_light":
			(entry as Dictionary)["condition_ids"] = ["condition_helped"]
	_check(not (_combat.spell_state(_clone_hero("h004"), heal_enemy_catalog).get("spells", {}) as Dictionary).has("spell_mending_light"), "conditions: heal spell with enemy condition skips spell")
	# 5) Заклинание без кубиков с enemy-состоянием (только дебафф) не подключается.
	var debuff_only_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (debuff_only_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_shield_of_faith":
			(entry as Dictionary)["condition_ids"] = ["condition_helped"]
	_check(not (_combat.spell_state(_clone_hero("h004"), debuff_only_catalog).get("spells", {}) as Dictionary).has("spell_shield_of_faith"), "conditions: debuff-only action spell skips")

	# --- защитная проверка buff-ветки: правило выключено после setup (аудит L-5) ---
	var guard_support := _clone_hero("h004")
	(guard_support["rpg"] as Dictionary)["known_spells"] = ["spell_shield_of_faith", "spell_guiding_bolt"]
	guard_support["hp"] = 105
	guard_support["max_hp"] = 105
	guard_support["alive"] = true
	var guard_rules := _combat_rules({"rpg_abilities_enabled": false, "rpg_spells_enabled": true, "rpg_conditions_enabled": true, "enemy_hp_base": 1000})
	var guard_data := _setup_battle([guard_support], guard_rules, 33, true)
	var guard_battle = guard_data["battle"]
	guard_battle.rpg_conditions_enabled = false
	var guard_result: int = guard_battle._process_rpg_spell(guard_battle.party[0], {"spell_id": "spell_shield_of_faith", "category": "buff", "reason": "defense_buff", "explanation": ""})
	var guard_slots: Dictionary = (guard_battle.party[0]["rpg_spells"] as Dictionary).get("slots_remaining", {})
	_check(guard_result == 0 and int(guard_slots.get("1", 0)) == 2 and _events_of_type(guard_data["events"], "spell_cast").is_empty() and not (guard_battle.party[0] as Dictionary).has("rpg_conditions"), "conditions: buff cast rejected when conditions rule disabled after setup")

	# --- опция conditions_enabled: только bool (аудит N-6) ---
	var strict_bool_state: Dictionary = _combat.spell_state(_clone_hero("h004"), _catalogs, {"conditions_enabled": "false"})
	_check((strict_bool_state.get("spells", {}) as Dictionary).has("spell_shield_of_faith") and (strict_bool_state.get("spells", {}) as Dictionary).has("spell_guiding_bolt"), "conditions: non-bool conditions_enabled ignored (default true)")

	# --- тик состояний: малформленные ключи и погибшие юниты (аудит N-1) ---
	var tick_battle = BattleManager.new(3)
	tick_battle.rpg_conditions_enabled = true
	var tick_events: Array = []
	tick_battle.battle_event.connect(func(event: Dictionary) -> void:
		tick_events.append(event.duplicate(true))
	)
	var tick_unit := {"id": "x", "name": "Цель", "hp": 10, "alive": true, "rpg_conditions": {"condition_shielded": {"id": "condition_shielded", "name": "Под защитой", "remaining_rounds": 1, "duration_rounds": 10, "defense_bonus": 2, "attack_advantage": false, "attack_disadvantage": false}, 7: "bad"}}
	tick_battle._tick_unit_conditions(tick_unit)
	var tick_conditions: Variant = tick_unit.get("rpg_conditions", {})
	_check(typeof(tick_conditions) == TYPE_DICTIONARY and (tick_conditions as Dictionary).is_empty() and _events_of_type(tick_events, "condition_expired").size() == 2, "conditions: tick removes expired and malformed non-string entries")
	var dead_tick_battle = BattleManager.new(3)
	dead_tick_battle.rpg_conditions_enabled = true
	var dead_tick_events: Array = []
	dead_tick_battle.battle_event.connect(func(event: Dictionary) -> void:
		dead_tick_events.append(event.duplicate(true))
	)
	var dead_unit := {"id": "y", "name": "Павший", "hp": 0, "alive": false, "rpg_conditions": {"condition_shielded": {"id": "condition_shielded", "name": "Под защитой", "remaining_rounds": 1, "duration_rounds": 10, "defense_bonus": 2}}}
	dead_tick_battle._tick_unit_conditions(dead_unit)
	var dead_conditions: Variant = dead_unit.get("rpg_conditions", {})
	_check(typeof(dead_conditions) == TYPE_DICTIONARY and (dead_conditions as Dictionary).has("condition_shielded") and int(((dead_conditions as Dictionary)["condition_shielded"] as Dictionary).get("remaining_rounds", -1)) == 1 and dead_tick_events.is_empty(), "conditions: tick skips dead units")


func _test_saving_throws() -> void:
	# --- spell_state: характеристика и сложность спасброска ---
	var mage := _clone_hero("h003")
	var mage_spells: Dictionary = _combat.spell_state(mage, _catalogs).get("spells", {})
	var cinder: Dictionary = mage_spells.get("spell_cinder_fan", {})
	_check(String(cinder.get("saving_throw", "")) == "DEX" and int(cinder.get("save_dc", -1)) == 12, "saving throws: cinder fan DEX save DC 12 at level 1 (8 + PB 2 + INT 2)")
	_check(String((mage_spells.get("spell_ember_bolt", {}) as Dictionary).get("saving_throw", "x")) == "" and int((mage_spells.get("spell_ember_bolt", {}) as Dictionary).get("save_dc", -1)) == 0, "saving throws: ember bolt has no saving throw")
	_check(String((mage_spells.get("spell_warding_veil", {}) as Dictionary).get("saving_throw", "x")) == "" and int((mage_spells.get("spell_warding_veil", {}) as Dictionary).get("save_dc", -1)) == 0, "saving throws: warding veil has no saving throw")
	var support_spells: Dictionary = _combat.spell_state(_clone_hero("h004"), _catalogs).get("spells", {})
	_check(int((support_spells.get("spell_mending_light", {}) as Dictionary).get("save_dc", -1)) == 0 and int((support_spells.get("spell_guiding_bolt", {}) as Dictionary).get("save_dc", -1)) == 0, "saving throws: support spells have no saving throw")
	var mage5 := _hero_at_level("h003", 6500)
	_check(int(mage5.get("level", 0)) == 5, "saving throws: level 5 mage fixture")
	var mage5_spells: Dictionary = _combat.spell_state(mage5, _catalogs).get("spells", {})
	_check(int((mage5_spells.get("spell_cinder_fan", {}) as Dictionary).get("save_dc", -1)) == 14, "saving throws: level 5 save DC 14 (8 + PB 3 + INT 3)")
	var bad_save_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (bad_save_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_cinder_fan":
			(entry as Dictionary)["saving_throw"] = "LUCK"
	var bad_save_cinder: Dictionary = _combat.spell_state(mage, bad_save_catalog).get("spells", {}).get("spell_cinder_fan", {})
	_check(String(bad_save_cinder.get("saving_throw", "x")) == "" and int(bad_save_cinder.get("save_dc", -1)) == 0, "saving throws: invalid saving throw ability is cleared")

	# --- unit_save_modifier: герои (эффективные характеристики) и монстры каталога ---
	_check(_combat.unit_save_modifier(_clone_hero("h003"), "DEX", _catalogs) == 3 and _combat.unit_save_modifier(_clone_hero("h003"), "CON", _catalogs) == 1 and _combat.unit_save_modifier(_clone_hero("h003"), "INT", _catalogs) == 2, "saving throws: hero modifiers use effective ability scores (race bonus)")
	_check(_combat.unit_save_modifier(_clone_hero("h001"), "STR", _catalogs) == 3 and _combat.unit_save_modifier(_clone_hero("h002"), "DEX", _catalogs) == 3 and _combat.unit_save_modifier(_clone_hero("h005"), "DEX", _catalogs) == 0, "saving throws: other hero modifiers")
	_check(_combat.unit_save_modifier({"name": "Пещерный зверь"}, "DEX", _catalogs) == 0 and _combat.unit_save_modifier({"name": "Теневой охотник"}, "DEX", _catalogs) == 2 and _combat.unit_save_modifier({"name": "Страж руин"}, "DEX", _catalogs) == -1, "saving throws: monster DEX modifiers from catalog by name")
	_check(_combat.unit_save_modifier({"name": "Теневой охотник"}, "STR", _catalogs) == 1 and _combat.unit_save_modifier({"name": "Пещерный зверь"}, "STR", _catalogs) == 4, "saving throws: monster STR modifiers")
	_check(_combat.unit_save_modifier({"name": " Теневой охотник "}, "DEX", _catalogs) == 2 and _combat.unit_save_modifier({"name": "Манекен"}, "DEX", _catalogs) == 0 and _combat.unit_save_modifier({"name": "Теневой охотник"}, "LUCK", _catalogs) == 0, "saving throws: trimmed name, unknown monster or ability give zero")
	_check(_combat.unit_save_modifier({}, "DEX", _catalogs) == 0 and _combat.unit_save_modifier("x", "DEX", _catalogs) == 0 and _combat.unit_save_modifier({"name": "Теневой охотник"}, "DEX", {}) == 0, "saving throws: malformed units and empty catalogs give zero")
	var invalid_hero := _clone_hero("h003")
	(invalid_hero["rpg"] as Dictionary).erase("race_id")
	_check(_combat.unit_save_modifier(invalid_hero, "DEX", _catalogs) == 0, "saving throws: invalid hero rpg gives zero")

	# --- Бой: «Веер искр» с спасброском DEX (враги «Манекен»: модификатор 0, DC 12) ---
	var save_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_saving_throws_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 1000,
		"enemy_defense_base": 0
	})
	var no_save_rules := save_rules.duplicate(true)
	no_save_rules["rpg_saving_throws_enabled"] = false
	var saved_found := false
	var failed_found := false
	var save_invariants_ok := true
	for candidate in range(1, 100):
		var no_save_data := _setup_battle([mage.duplicate(true)], no_save_rules, candidate, true)
		no_save_data["battle"].start()
		no_save_data["battle"].advance(0.85)
		var no_save_casts := _events_of_type(no_save_data["events"], "spell_cast")
		if no_save_casts.size() != 2 or String((no_save_casts[0] as Dictionary).get("spell_id", "")) != "spell_cinder_fan":
			save_invariants_ok = false
			continue
		var no_save_first: Dictionary = no_save_casts[0]
		if no_save_first.has("saved") or no_save_first.has("save_roll") or no_save_first.has("save_ability") or no_save_first.has("save_modifier") or no_save_first.has("save_total") or no_save_first.has("save_dc"):
			save_invariants_ok = false
		var full_damage := int(no_save_first.get("damage", 0))
		var save_data := _setup_battle([mage.duplicate(true)], save_rules, candidate, true)
		save_data["battle"].start()
		save_data["battle"].advance(0.85)
		var save_casts := _events_of_type(save_data["events"], "spell_cast")
		if save_casts.size() != 2:
			save_invariants_ok = false
			continue
		var save_cast: Dictionary = save_casts[0]
		if not save_cast.has("saved") or String(save_cast.get("save_ability", "")) != "DEX" or int(save_cast.get("save_modifier", -99)) != 0 or int(save_cast.get("save_dc", -1)) != 12 or int(save_cast.get("save_total", -99)) != int(save_cast.get("save_roll", -99)):
			save_invariants_ok = false
			continue
		var save_roll := int(save_cast.get("save_roll", 0))
		var saved := bool(save_cast.get("saved", false))
		if save_roll < 1 or save_roll > 20 or saved != (save_roll >= 12):
			save_invariants_ok = false
		var expected_damage := full_damage
		if saved:
			expected_damage = maxi(1, full_damage / 2)
			saved_found = true
		else:
			failed_found = true
		if int(save_cast.get("damage", -1)) != expected_damage or expected_damage <= 0:
			save_invariants_ok = false
		if saved_found and failed_found:
			break
	_check(save_invariants_ok and saved_found and failed_found, "saving throws: cinder fan DEX save halves damage on success (DC 12, modifier 0)")
	# --- Враг «Теневой охотник»: модификатор DEX +2 → успех при броске >= 10 (граница) ---
	var hunter_rules := save_rules.duplicate(true)
	hunter_rules["enemy_names"] = ["Теневой охотник"]
	var hunter_roll9_found := false
	var hunter_roll10_found := false
	var hunter_ok := true
	for candidate in range(1, 300):
		var hunter_data := _setup_battle([mage.duplicate(true)], hunter_rules, candidate, true)
		hunter_data["battle"].start()
		hunter_data["battle"].advance(0.85)
		var hunter_casts := _events_of_type(hunter_data["events"], "spell_cast")
		if hunter_casts.size() != 2:
			continue
		var hunter_cast: Dictionary = hunter_casts[0]
		if int(hunter_cast.get("save_modifier", -99)) != 2 or int(hunter_cast.get("save_dc", -1)) != 12:
			hunter_ok = false
		var hunter_roll := int(hunter_cast.get("save_roll", 0))
		var hunter_saved := bool(hunter_cast.get("saved", false))
		if int(hunter_cast.get("save_total", -99)) != hunter_roll + 2 or hunter_saved != (hunter_roll >= 10):
			hunter_ok = false
		if hunter_roll == 9:
			hunter_ok = hunter_ok and not hunter_saved
			hunter_roll9_found = true
		if hunter_roll == 10:
			hunter_ok = hunter_ok and hunter_saved
			hunter_roll10_found = true
		if hunter_roll9_found and hunter_roll10_found:
			break
	_check(hunter_ok and hunter_roll9_found and hunter_roll10_found, "saving throws: shadow hunter DEX +2 saves on roll 10 and fails on roll 9")
	# --- «Страж руин»: модификатор DEX -1 → успех при броске >= 13 ---
	var guardian_rules := save_rules.duplicate(true)
	guardian_rules["enemy_names"] = ["Страж руин"]
	var guardian_checked := false
	var guardian_roll12_fail_found := false
	var guardian_roll13_save_found := false
	var guardian_ok := true
	for candidate in range(1, 300):
		var guardian_data := _setup_battle([mage.duplicate(true)], guardian_rules, candidate, true)
		guardian_data["battle"].start()
		guardian_data["battle"].advance(0.85)
		var guardian_casts := _events_of_type(guardian_data["events"], "spell_cast")
		if guardian_casts.size() != 2:
			continue
		guardian_checked = true
		var guardian_cast: Dictionary = guardian_casts[0]
		var guardian_roll := int(guardian_cast.get("save_roll", 0))
		var guardian_saved := bool(guardian_cast.get("saved", false))
		if int(guardian_cast.get("save_modifier", -99)) != -1 or int(guardian_cast.get("save_total", -99)) != guardian_roll - 1 or guardian_saved != (guardian_roll >= 13):
			guardian_ok = false
		if guardian_roll == 12:
			guardian_ok = guardian_ok and not guardian_saved
			guardian_roll12_fail_found = true
		if guardian_roll == 13:
			guardian_ok = guardian_ok and guardian_saved
			guardian_roll13_save_found = true
		if guardian_roll12_fail_found and guardian_roll13_save_found:
			break
	_check(guardian_ok and guardian_checked and guardian_roll12_fail_found and guardian_roll13_save_found, "saving throws: ruin guardian DEX -1 fails on roll 12 and saves on roll 13+")
	# --- Детерминизм и откат правила ---
	var det_a := _setup_battle([mage.duplicate(true)], save_rules, 7, true)
	det_a["battle"].start()
	det_a["battle"].advance(0.85)
	var det_b := _setup_battle([mage.duplicate(true)], save_rules, 7, true)
	det_b["battle"].start()
	det_b["battle"].advance(0.85)
	_check(JSON.stringify(det_a["events"]) == JSON.stringify(det_b["events"]), "saving throws: deterministic by seed")
	var off_data := _setup_battle([mage.duplicate(true)], no_save_rules, 7, true)
	off_data["battle"].start()
	off_data["battle"].advance(0.85)
	var off_casts := _events_of_type(off_data["events"], "spell_cast")
	var off_ok := off_casts.size() == 2
	for cast_event in off_casts:
		var off_cast: Dictionary = cast_event
		if off_cast.has("saved") or off_cast.has("save_roll") or off_cast.has("save_ability") or off_cast.has("save_modifier") or off_cast.has("save_total") or off_cast.has("save_dc"):
			off_ok = false
	_check(off_ok, "saving throws: disabled rule emits no save fields")
	# --- Заклинание с проверкой попадания (без спасброска) спасбросок не бросает ---
	var bolt_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_saving_throws_enabled": true,
		"enemy_hp_base": 1000
	})
	var bolt_data := _setup_battle([mage.duplicate(true)], bolt_rules, 5, true)
	bolt_data["battle"].start()
	bolt_data["battle"].advance(0.85)
	var bolt_casts := _events_of_type(bolt_data["events"], "spell_cast")
	_check(bolt_casts.size() == 1 and String((bolt_casts[0] as Dictionary).get("spell_id", "")) == "spell_ember_bolt" and not (bolt_casts[0] as Dictionary).has("saved") and not (bolt_casts[0] as Dictionary).has("save_roll"), "saving throws: attack-roll spell does not roll a save")
	# --- Натуральная 1 не даёт автоуспеха: кастомный монстр с DEX 30 (+10), DC 12 → 1 + 10 = 11 — провал ---
	var dummy_catalog: Dictionary = _catalogs.duplicate(true)
	(dummy_catalog["monsters"] as Array).append({"id": "monster_dummy", "name": "Манекен", "ability_scores": {"DEX": 30}})
	_check(_combat.unit_save_modifier({"name": "Манекен"}, "DEX", dummy_catalog) == 10, "saving throws: custom monster ability score modifier")
	var nat1_failed_found := false
	var nat1_ok := true
	for candidate in range(1, 300):
		var nat1_battle = BattleManager.new(candidate)
		var nat1_party: Array[Dictionary] = [mage.duplicate(true)]
		nat1_battle.setup(nat1_party, 1, save_rules, dummy_catalog)
		var nat1_events: Array = []
		nat1_battle.battle_event.connect(func(event: Dictionary) -> void:
			nat1_events.append(event.duplicate(true))
		)
		nat1_battle.start()
		nat1_battle.advance(0.85)
		var nat1_casts := _events_of_type(nat1_events, "spell_cast")
		if nat1_casts.size() != 2:
			continue
		var nat1_cast: Dictionary = nat1_casts[0]
		if int(nat1_cast.get("save_modifier", -99)) != 10:
			nat1_ok = false
		var nat1_roll := int(nat1_cast.get("save_roll", 0))
		if int(nat1_cast.get("save_total", -99)) != nat1_roll + 10:
			nat1_ok = false
		if nat1_roll == 1:
			nat1_failed_found = true
			if bool(nat1_cast.get("saved", true)) or int(nat1_cast.get("save_total", -99)) != 11:
				nat1_ok = false
			break
	_check(nat1_ok and nat1_failed_found, "saving throws: natural 1 gives total 11 against DC 12 and fails (no auto-success)")

	# --- аудит L-1: без валидного бонуса мастерства спасбросок не подключается ---
	var no_progression_catalog: Dictionary = _catalogs.duplicate(true)
	no_progression_catalog.erase("progression")
	var no_progression_cinder: Dictionary = _combat.spell_state(mage, no_progression_catalog).get("spells", {}).get("spell_cinder_fan", {})
	_check(String(no_progression_cinder.get("saving_throw", "x")) == "" and int(no_progression_cinder.get("save_dc", -1)) == 0, "saving throws: missing progression disables spell saving throw")
	var zero_pb_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (zero_pb_catalog["progression"]["levels"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and int((entry as Dictionary).get("level", 0)) == 1:
			(entry as Dictionary)["proficiency_bonus"] = 0
	var zero_pb_cinder: Dictionary = _combat.spell_state(mage, zero_pb_catalog).get("spells", {}).get("spell_cinder_fan", {})
	_check(String(zero_pb_cinder.get("saving_throw", "x")) == "" and int(zero_pb_cinder.get("save_dc", -1)) == 0, "saving throws: zero proficiency bonus disables spell saving throw")
	# --- аудит L-2: невалидный rpg героя не подменяется монстром с тем же именем ---
	var collision_hero := _clone_hero("h003")
	(collision_hero["rpg"] as Dictionary).erase("race_id")
	collision_hero["name"] = "Теневой охотник"
	_check(_combat.unit_save_modifier(collision_hero, "DEX", _catalogs) == 0, "saving throws: invalid hero rpg is not resolved as monster by name")
	# --- аудит L-2/N-1: каждый enemy_names из battle_rules.json есть в monsters.json ровно один раз ---
	var rules_file := FileAccess.open("res://data/battle_rules.json", FileAccess.READ)
	var rule_names: Array = []
	if rules_file != null:
		var parsed_rules: Variant = JSON.parse_string(rules_file.get_as_text())
		rules_file.close()
		if typeof(parsed_rules) == TYPE_DICTIONARY and typeof((parsed_rules as Dictionary).get("enemy_names", null)) == TYPE_ARRAY:
			rule_names = (parsed_rules as Dictionary)["enemy_names"]
	var monster_name_counts: Dictionary = {}
	for monster_entry in (_catalogs["monsters"] as Array):
		if typeof(monster_entry) == TYPE_DICTIONARY:
			var monster_name := String((monster_entry as Dictionary).get("name", ""))
			monster_name_counts[monster_name] = int(monster_name_counts.get(monster_name, 0)) + 1
	var enemy_names_match := rule_names.size() == 3
	for rule_name in rule_names:
		if int(monster_name_counts.get(String(rule_name), 0)) != 1:
			enemy_names_match = false
	_check(enemy_names_match, "saving throws: every battle_rules enemy name matches exactly one monster in catalog")
	# --- N-1: малформленные/дублирующиеся monsters безопасны ---
	var dup_monster_catalog: Dictionary = _catalogs.duplicate(true)
	(dup_monster_catalog["monsters"] as Array).append({"id": "monster_dup", "name": "Теневой охотник", "ability_scores": {"DEX": 1}})
	_check(_combat.unit_save_modifier({"name": "Теневой охотник"}, "DEX", dup_monster_catalog) == 2, "saving throws: duplicate monster name uses first catalog entry")
	var malformed_monsters_catalog: Dictionary = _catalogs.duplicate(true)
	malformed_monsters_catalog["monsters"] = "bad"
	_check(_combat.unit_save_modifier({"name": "Теневой охотник"}, "DEX", malformed_monsters_catalog) == 0, "saving throws: non-array monsters catalog gives zero")
	# --- N-1: герой как цель спасброска через боевой расчёт ---
	var hero_target_battle = BattleManager.new(123)
	var hero_target_party: Array[Dictionary] = [mage.duplicate(true)]
	hero_target_battle.setup(hero_target_party, 1, save_rules, _catalogs)
	var hero_target_result: Dictionary = hero_target_battle._roll_spell_save(hero_target_battle.party[0], "DEX", 12)
	_check(int(hero_target_result.get("modifier", -99)) == 3 and int(hero_target_result.get("total", -99)) == int(hero_target_result.get("roll", -99)) + 3 and bool(hero_target_result.get("saved", false)) == (int(hero_target_result.get("total", 0)) >= 12), "saving throws: hero target uses effective DEX modifier in battle roll")
	# --- N-1: успех при малом уроне не даёт 0 (maxi(1, damage / 2)) ---
	var tiny_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (tiny_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_cinder_fan":
			(entry as Dictionary)["damage_dice"] = "1d1+0"
	var tiny_mage := _clone_hero("h003")
	tiny_mage["attack"] = 0
	var tiny_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_saving_throws_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 1000,
		"enemy_defense_base": 1000
	})
	var tiny_saved_found := false
	var tiny_failed_found := false
	var tiny_ok := true
	for candidate in range(1, 120):
		var tiny_battle = BattleManager.new(candidate)
		var tiny_party: Array[Dictionary] = [tiny_mage.duplicate(true)]
		tiny_battle.setup(tiny_party, 1, tiny_rules, tiny_catalog)
		var tiny_events: Array = []
		tiny_battle.battle_event.connect(func(event: Dictionary) -> void:
			tiny_events.append(event.duplicate(true))
		)
		tiny_battle.start()
		tiny_battle.advance(0.85)
		var tiny_casts := _events_of_type(tiny_events, "spell_cast")
		if tiny_casts.size() != 2:
			tiny_ok = false
			continue
		var tiny_cast: Dictionary = tiny_casts[0]
		var tiny_saved := bool(tiny_cast.get("saved", false))
		var tiny_damage := int(tiny_cast.get("damage", -1))
		if tiny_saved:
			tiny_saved_found = true
			if tiny_damage != 1:
				tiny_ok = false
		else:
			tiny_failed_found = true
			if tiny_damage != 2:
				tiny_ok = false
		if tiny_saved_found and tiny_failed_found:
			break
	_check(tiny_ok and tiny_saved_found and tiny_failed_found, "saving throws: successful save halves 2 damage to 1 (minimum 1)")
	# --- N-1: убийство цели заклинанием со спасброском ---
	var kill2_catalog: Dictionary = _catalogs.duplicate(true)
	for entry in (kill2_catalog["spells"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "spell_cinder_fan":
			(entry as Dictionary)["damage_dice"] = "20d20"
	var kill2_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"rpg_saving_throws_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 1,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_defense_base": 0
	})
	var kill2_battle = BattleManager.new(31)
	var kill2_party: Array[Dictionary] = [mage.duplicate(true)]
	kill2_battle.setup(kill2_party, 1, kill2_rules, kill2_catalog)
	var kill2_events: Array = []
	kill2_battle.battle_event.connect(func(event: Dictionary) -> void:
		kill2_events.append(event.duplicate(true))
	)
	kill2_battle.start()
	kill2_battle.advance(0.85)
	var kill2_casts := _events_of_type(kill2_events, "spell_cast")
	var kill2_defeated := _events_of_type(kill2_events, "enemy_defeated")
	var kill2_ok := kill2_casts.size() == 2 and kill2_defeated.size() == 2
	for cast_event in kill2_casts:
		var kill2_cast: Dictionary = cast_event
		if int(kill2_cast.get("target_hp", -1)) != 0 or int(kill2_cast.get("damage", 0)) <= 0 or not kill2_cast.has("saved"):
			kill2_ok = false
	_check(kill2_ok, "saving throws: save spell killing targets emits enemy_defeated for each")
	# --- N-1: отсутствие ключа rpg_saving_throws_enabled в кастомных правилах = правило выключено ---
	var absent_rules := _combat_rules({
		"rpg_abilities_enabled": false,
		"rpg_spells_enabled": true,
		"enemy_count_base": 2,
		"enemy_count_max": 2,
		"enemy_hp_base": 1000,
		"enemy_defense_base": 0
	})
	absent_rules.erase("rpg_saving_throws_enabled")
	var absent_data := _setup_battle([mage.duplicate(true)], absent_rules, 9, true)
	absent_data["battle"].start()
	absent_data["battle"].advance(0.85)
	var absent_casts := _events_of_type(absent_data["events"], "spell_cast")
	_check(absent_casts.size() == 2 and not (absent_casts[0] as Dictionary).has("saved") and not (absent_casts[0] as Dictionary).has("save_roll"), "saving throws: missing rule key in custom rules disables saves")

# Этап N4a: лечебные пороги под боевыми приказами (free/focus — прежние).
func _test_orders_healing_thresholds() -> void:
	var support := _clone_hero("h004")
	var max_hp := int(support.get("max_hp", 100))
	support["hp"] = int(round(float(max_hp) * 0.6))
	var support_state: Dictionary = _combat.ability_state(support, _catalogs)
	var enemies_one: Array[Dictionary] = [{"id": "e0", "name": "Манекен", "hp": 1000, "max_hp": 1000, "attack": 0, "defense": 0, "alive": true}]
	var base_choice: Dictionary = _decision.choose_rpg_ability(support, [support], enemies_one, {"abilities": support_state})
	_check(String(base_choice.get("action", "")) == "none", "orders rpg: free tactics no heal at 60%")
	var retreat_choice: Dictionary = _decision.choose_rpg_ability(support, [support], enemies_one, {"abilities": support_state, "order": {"id": "retreat_regroup", "target_id": ""}})
	_check(String(retreat_choice.get("ability_id", "")) == "ability_mending_prayer", "orders rpg: retreat heals at 60%")
	_check(String(retreat_choice.get("order_id", "")) == "retreat_regroup", "orders rpg: retreat ability carries order_id")
	var hold_choice: Dictionary = _decision.choose_rpg_ability(support, [support], enemies_one, {"abilities": support_state, "order": {"id": "hold_position", "target_id": ""}})
	_check(String(hold_choice.get("ability_id", "")) == "ability_mending_prayer", "orders rpg: hold heals at 60%")
	var protect_choice: Dictionary = _decision.choose_rpg_ability(support, [support], enemies_one, {"abilities": support_state, "order": {"id": "protect_ally", "target_id": ""}})
	_check(String(protect_choice.get("ability_id", "")) == "ability_mending_prayer", "orders rpg: protect heals at 60%")
	var focus_choice: Dictionary = _decision.choose_rpg_ability(support, [support], enemies_one, {"abilities": support_state, "order": {"id": "focus_target", "target_id": "e0"}})
	_check(String(focus_choice.get("action", "")) == "none", "orders rpg: focus keeps default heal threshold")
	# Бой: h004 под приказом retreat_regroup лечит на 60% HP (в free — нет).
	var rules := _combat_rules({"rpg_abilities_enabled": true, "rpg_equipment_enabled": false})
	var baseline_hero := _clone_hero("h004")
	baseline_hero["hp"] = int(round(float(int(baseline_hero.get("max_hp", 100))) * 0.6))
	var baseline_data := _setup_battle([baseline_hero], rules, 27, true)
	baseline_data["battle"].start()
	baseline_data["battle"].advance(0.85)
	_check(_events_of_type(baseline_data["events"], "ability_used").is_empty(), "orders rpg battle: free no heal at 60%")
	var retreat_rules := _combat_rules({"rpg_abilities_enabled": true, "rpg_equipment_enabled": false})
	var retreat_hero := _clone_hero("h004")
	retreat_hero["hp"] = int(round(float(int(retreat_hero.get("max_hp", 100))) * 0.6))
	var retreat_data := _setup_battle([retreat_hero], retreat_rules, 27, true)
	retreat_data["battle"].start()
	retreat_data["battle"].issue_order("retreat_regroup")
	retreat_data["battle"].advance(0.85)
	var retreat_events := _events_of_type(retreat_data["events"], "ability_used")
	_check(retreat_events.size() == 1 and String((retreat_events[0] as Dictionary).get("ability_id", "")) == "ability_mending_prayer", "orders rpg battle: retreat heals at 60%")
	_check(String((retreat_events[0] as Dictionary).get("order_id", "")) == "retreat_regroup", "orders rpg battle: ability event tagged order_id")
