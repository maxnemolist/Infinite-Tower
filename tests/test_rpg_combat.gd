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
	_test_forged_rpg_abilities_rejected()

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
		"rpg_equipment_enabled": false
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
	_check(_combat.ability_state(_clone_hero("h003"), _catalogs).is_empty(), "state: mage unsupported abilities empty")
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
		_check(event.has("hp") and int(event.get("hp", -1)) == 145, "battle surge: event includes current hp")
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
