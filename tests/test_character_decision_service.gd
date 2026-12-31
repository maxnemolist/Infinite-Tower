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
