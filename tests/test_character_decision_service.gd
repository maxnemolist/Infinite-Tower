extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterDecisionService = preload("res://scripts/domain/character/character_decision_service.gd")

var _passed := 0
var _failed := 0
var _model = CharacterLifeModel.new()
var _service = CharacterDecisionService.new()

func _init() -> void:
	_run_tests()
	print("\nCharacterDecisionService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_no_living_enemies()
	_test_focus_order_overrides_decision()
	_test_counter_threat_by_default()
	_test_finish_target_with_ambition()
	_test_exploit_weakness()
	_test_protect_wounded_ally()
	_test_stress_reduces_threat_weight()
	_test_dead_enemies_are_ignored()
	_test_deterministic_and_pure()
	_test_hero_without_life_uses_defaults()
	_test_defeat_memory_increases_threat()
	_test_relationship_increases_ally_protection()
	_test_battle_orders_context()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _make_hero(id: String = "h001", attack: int = 10, traits_override: Dictionary = {}, state_override: Dictionary = {}) -> Dictionary:
	var life: Dictionary = _model.default_life()
	for key in traits_override.keys():
		life["personality"]["traits"][key] = int(traits_override[key])
	for key in state_override.keys():
		life["state"][key] = int(state_override[key])
	return {
		"id": id,
		"name": "Тестовый герой",
		"class": "Воин",
		"hp": 100,
		"max_hp": 100,
		"attack": attack,
		"defense": 5,
		"alive": true,
		"life": life
	}

func _make_enemy(id: String, hp: int, attack: int, defense: int = 0, max_hp: int = -1) -> Dictionary:
	return {
		"id": id,
		"name": "Враг %s" % id,
		"hp": hp,
		"max_hp": hp if max_hp < 0 else max_hp,
		"attack": attack,
		"defense": defense,
		"alive": hp > 0
	}

func _test_no_living_enemies() -> void:
	var hero := _make_hero()
	var enemies: Array[Dictionary] = [_make_enemy("e1", 0, 50), _make_enemy("e2", 0, 10)]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["action"]) == "none", "no enemies: action none")
	_check(String(result["reason"]) == "no_living_enemies", "no enemies: reason")
	_check(String(result["target_id"]).is_empty(), "no enemies: no target")
	_check((result["scores"] as Dictionary).is_empty(), "no enemies: empty score table")

func _test_focus_order_overrides_decision() -> void:
	var hero := _make_hero("h001", 10, {"caution": 50, "ambition": 100, "confidence": 100})
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 5, 1),
		_make_enemy("e1", 100, 40)
	]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies, {"focus_order": true})
	_check(String(result["target_id"]) == "e0", "focus order: first enemy selected")
	_check(String(result["reason"]) == "commander_focus_order", "focus order: reason")
	_check(String(result["action"]) == "attack", "focus order: action attack")
	_check(is_equal_approx(float(result["score"]), 100.0), "focus order: fixed score")

func _test_counter_threat_by_default() -> void:
	var hero := _make_hero("h001", 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 50, 5),
		_make_enemy("e1", 50, 20)
	]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["target_id"]) == "e1", "threat: highest attack enemy chosen")
	_check(String(result["reason"]) == "counter_threat", "threat: reason")
	var scores: Dictionary = result["scores"]
	_check(float((scores["e1"] as Dictionary)["threat"]) > float((scores["e0"] as Dictionary)["threat"]), "threat: score component higher")
	_check(not String(result["explanation"]).is_empty(), "threat: explanation present")

func _test_finish_target_with_ambition() -> void:
	var hero := _make_hero("h002", 20, {"caution": 20, "courage": 50, "ambition": 100, "empathy": 10}, {"confidence": 100, "stress": 0})
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 100, 30, 2),
		_make_enemy("e1", 5, 5, 1, 5)
	]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["target_id"]) == "e1", "finish: killable enemy chosen")
	_check(String(result["reason"]) == "finish_target", "finish: reason")
	var components: Dictionary = result["components"]
	_check(float(components["finish"]) > 0.0, "finish: finish component positive")
	_check(float(components["total"]) > float((result["scores"]["e0"] as Dictionary)["total"]), "finish: total above threat target")

func _test_exploit_weakness() -> void:
	var hero := _make_hero("h003", 5, {"caution": 10, "courage": 10, "ambition": 100, "empathy": 10})
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 100, 10, 0, 100),
		_make_enemy("e1", 20, 10, 0, 100)
	]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["target_id"]) == "e1", "weakness: wounded enemy chosen")
	_check(String(result["reason"]) == "exploit_weakness", "weakness: reason")
	_check(float((result["scores"]["e1"] as Dictionary)["weakness"]) > 0.0, "weakness: component positive")

func _test_protect_wounded_ally() -> void:
	var hero := _make_hero("h004", 5, {"caution": 10, "courage": 10, "ambition": 10, "empathy": 100})
	var wounded := _make_hero("h005", 10)
	wounded["hp"] = 10
	wounded["max_hp"] = 100
	var allies: Array[Dictionary] = [hero, wounded]
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 50, 25, 0),
		_make_enemy("e1", 50, 5, 0)
	]
	var result: Dictionary = _service.choose_attack_target(hero, allies, enemies)
	_check(String(result["target_id"]) == "e0", "protection: dangerous enemy chosen")
	_check(String(result["reason"]) == "protect_allies", "protection: reason")
	var components: Dictionary = result["components"]
	_check(float(components["protection"]) > float(components["threat"]), "protection: component dominates")

func _test_stress_reduces_threat_weight() -> void:
	var calm := _make_hero("h001", 10, {}, {"stress": 0})
	var stressed := _make_hero("h001", 10, {}, {"stress": 100})
	var enemies: Array[Dictionary] = [_make_enemy("e0", 50, 20), _make_enemy("e1", 50, 5)]
	var calm_result: Dictionary = _service.choose_attack_target(calm, [calm], enemies)
	var stressed_result: Dictionary = _service.choose_attack_target(stressed, [stressed], enemies)
	var calm_threat := float((calm_result["scores"]["e0"] as Dictionary)["threat"])
	var stressed_threat := float((stressed_result["scores"]["e0"] as Dictionary)["threat"])
	_check(calm_threat > stressed_threat, "stress: threat score decreases")
	_check(is_equal_approx(stressed_threat, calm_threat * 0.5), "stress: threat halved at stress 100")

func _test_dead_enemies_are_ignored() -> void:
	var hero := _make_hero("h001", 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 0, 100),
		_make_enemy("e1", 50, 5)
	]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["target_id"]) == "e1", "dead: living enemy chosen")
	_check((result["scores"] as Dictionary).has("e1"), "dead: living enemy scored")
	_check(not (result["scores"] as Dictionary).has("e0"), "dead: dead enemy not scored")

func _test_deterministic_and_pure() -> void:
	var hero := _make_hero("h001", 10, {"caution": 70, "empathy": 60, "ambition": 55})
	var ally := _make_hero("h002", 8)
	ally["hp"] = 20
	var allies: Array[Dictionary] = [hero, ally]
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 50, 15, 1, 80),
		_make_enemy("e1", 25, 8, 0, 25),
		_make_enemy("e2", 60, 22, 2, 60)
	]
	var before := JSON.stringify({"hero": hero, "allies": allies, "enemies": enemies})
	var first: Dictionary = _service.choose_attack_target(hero, allies, enemies)
	var second: Dictionary = _service.choose_attack_target(hero, allies, enemies)
	_check(JSON.stringify(first) == JSON.stringify(second), "determinism: repeated results equal")
	var after := JSON.stringify({"hero": hero, "allies": allies, "enemies": enemies})
	_check(before == after, "purity: inputs are not mutated")
	_check((first["scores"] as Dictionary).size() == 3, "scores: one entry per living enemy")

func _test_hero_without_life_uses_defaults() -> void:
	var hero := {"id": "legacy", "name": "Без личности", "hp": 100, "max_hp": 100, "attack": 10, "defense": 5, "alive": true}
	var enemies: Array[Dictionary] = [_make_enemy("e0", 50, 5), _make_enemy("e1", 50, 20)]
	var result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(result["actor_id"]) == "legacy", "legacy: actor id")
	_check(String(result["target_id"]) == "e1", "legacy: default decision still picks threat")
	_check(not hero.has("life"), "legacy: decision does not mutate actor")

func _test_defeat_memory_increases_threat() -> void:
	var without_memory := _make_hero("h001", 10)
	var with_memory := _make_hero("h001", 10)
	with_memory["life"]["memories"] = [
		{"type": "defeat", "participants": [], "game_time": 1, "valence": -30, "importance": 100, "context": "battle_defeat"}
	]
	var enemies: Array[Dictionary] = [_make_enemy("e0", 50, 20), _make_enemy("e1", 50, 5)]
	var base_result: Dictionary = _service.choose_attack_target(without_memory, [without_memory], enemies)
	var memory_result: Dictionary = _service.choose_attack_target(with_memory, [with_memory], enemies)
	var base_threat := float((base_result["scores"]["e0"] as Dictionary)["threat"])
	var memory_threat := float((memory_result["scores"]["e0"] as Dictionary)["threat"])
	_check(memory_threat > base_threat, "memory: defeat memory increases threat caution")
	_check(is_equal_approx(memory_threat, base_threat * 1.2), "memory: full defeat memory adds 20 percent")
	_check(String(memory_result["target_id"]) == "e0", "memory: dangerous target still chosen")
	var positive_memory := _make_hero("h001", 10)
	positive_memory["life"]["memories"] = [
		{"type": "victory", "participants": [], "game_time": 1, "valence": 40, "importance": 100, "context": "battle_victory"}
	]
	var positive_result: Dictionary = _service.choose_attack_target(positive_memory, [positive_memory], enemies)
	var positive_threat := float((positive_result["scores"]["e0"] as Dictionary)["threat"])
	_check(is_equal_approx(positive_threat, base_threat), "memory: positive memory does not add defeat caution")

func _test_relationship_increases_ally_protection() -> void:
	var hero_no_bond := _make_hero("h001", 5, {"caution": 10, "courage": 10, "ambition": 10, "empathy": 50})
	var hero_bond := _make_hero("h001", 5, {"caution": 10, "courage": 10, "ambition": 10, "empathy": 50})
	hero_bond["life"]["relationships"] = {"h002": {"trust": 100, "affection": 100, "gratitude": 100}}
	_check(bool(_model.validate(hero_bond["life"], "h001")["ok"]), "relationship: fixture life is valid")
	var wounded := _make_hero("h002", 10)
	wounded["hp"] = 10
	wounded["max_hp"] = 100
	var allies: Array[Dictionary] = []
	var enemies: Array[Dictionary] = [_make_enemy("e0", 50, 25)]
	allies = [hero_no_bond, wounded]
	var no_bond_result: Dictionary = _service.choose_attack_target(hero_no_bond, allies, enemies)
	allies = [hero_bond, wounded]
	var bond_result: Dictionary = _service.choose_attack_target(hero_bond, allies, enemies)
	var base_protection := float((no_bond_result["scores"]["e0"] as Dictionary)["protection"])
	var bond_protection := float((bond_result["scores"]["e0"] as Dictionary)["protection"])
	_check(bond_protection > base_protection, "relationship: bond increases ally protection score")
	_check(is_equal_approx(bond_protection, base_protection * 3.0), "relationship: full bond triples protection factor")
	_check(String(bond_result["reason"]) == "protect_allies", "relationship: protection becomes primary reason")
	_check(String(no_bond_result["reason"]) == "counter_threat", "relationship: no bond keeps threat reason")

# Этап N4a: приказы как модификаторы решений (фокус на конкретной цели, защита
# союзника, удержание, отступление, свободная тактика = прежнее поведение).
func _test_battle_orders_context() -> void:
	var hero := _make_hero("h001", 10)
	var enemies: Array[Dictionary] = [
		_make_enemy("e0", 10, 2),
		_make_enemy("e1", 100, 12)
	]
	var base_result: Dictionary = _service.choose_attack_target(hero, [hero], enemies)
	_check(String(base_result["target_id"]) == "e0", "orders: base decision finishes e0")
	var focus_result: Dictionary = _service.choose_attack_target(hero, [hero], enemies, {"order": {"id": "focus_target", "target_id": "e1"}})
	_check(String(focus_result["target_id"]) == "e1", "orders: focus_target explicit target overrides")
	_check(String(focus_result["reason"]) == "commander_focus_order", "orders: focus reason")
	_check(String(focus_result.get("order_id", "")) == "focus_target", "orders: focus result tagged order_id")
	var protect_result: Dictionary = _service.choose_attack_target(hero, [hero], enemies, {"order": {"id": "protect_ally", "target_id": ""}})
	_check(String(protect_result["target_id"]) == "e1", "orders: protect_ally targets threat")
	_check(String(protect_result["reason"]) == "order_protect_ally", "orders: protect reason")
	_check(float((protect_result["components"] as Dictionary).get("order", 0.0)) > 0.0, "orders: protect adds order component")
	var free_result: Dictionary = _service.choose_attack_target(hero, [hero], enemies, {"order": {"id": "free_tactics", "target_id": ""}})
	_check(JSON.stringify(free_result) == JSON.stringify(base_result), "orders: free_tactics equals base decision")
	# Порог лечения способностей зависит от приказа.
	var abilities := {
		"ability_second_wind": {
			"id": "ability_second_wind", "name": "Второе дыхание", "activation": "bonus_action",
			"uses_remaining": 1, "effects": [{"type": "heal", "value": "1d10"}]
		}
	}
	var wounded := _make_hero("h001", 10)
	wounded["hp"] = 60
	wounded["max_hp"] = 100
	_check(String(_service.choose_rpg_ability(wounded, [], enemies, {"abilities": abilities}).get("action", "")) == "none", "orders: free does not heal at 60%")
	var retreat_ability: Dictionary = _service.choose_rpg_ability(wounded, [], enemies, {"abilities": abilities, "order": {"id": "retreat_regroup"}})
	_check(String(retreat_ability.get("ability_id", "")) == "ability_second_wind", "orders: retreat heals at 60%")
	_check(String(retreat_ability.get("order_id", "")) == "retreat_regroup", "orders: ability result tagged order_id")
