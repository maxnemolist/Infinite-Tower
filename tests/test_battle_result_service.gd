extends SceneTree

const BattleResultService = preload("res://scripts/application/battle_result_service.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nBattleResultService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_victory_reward_and_progress()
	_test_defeat_has_no_reward()
	_test_heroes_are_restored_after_battle()
	_test_floor_is_clamped()
	_test_custom_rules()
	_test_solo_floor_bonus()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _make_hero(id: String, hp: int, alive: bool) -> Dictionary:
	return {
		"id": id,
		"name": "Герой",
		"class": "Воин",
		"level": 1,
		"hp": hp,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": alive,
		"xp": 0
	}

func _test_victory_reward_and_progress() -> void:
	var service = BattleResultService.new()
	var heroes: Array[Dictionary] = [_make_hero("h001", 100, true)]
	_check(service.victory_gold_reward(1) == 35, "reward: floor 1 gives 35")
	_check(service.victory_gold_reward(3) == 45, "reward: floor 3 gives 45")
	_check(service.victory_xp_reward(1) == 110, "reward: floor 1 gives 110 xp")
	_check(service.victory_xp_reward(5) == 230, "reward: floor 5 gives 230 xp")
	var result: Dictionary = service.apply_battle_result(heroes, 1, 100, true)
	_check(int(result.get("floor", 0)) == 2, "victory: floor increments")
	_check(int(result.get("gold", 0)) == 135, "victory: gold increases by reward")
	_check(int(result.get("gold_reward", 0)) == 35, "victory: reward reported")
	_check(int(result.get("xp_reward", 0)) == 110, "victory: xp reward reported")
	_check(int(heroes[0].get("xp", -1)) == 0, "victory: battle result service does not mutate hero xp")
	var result_high: Dictionary = service.apply_battle_result(heroes, 5, 0, true)
	_check(int(result_high.get("floor", 0)) == 6, "victory high floor: floor increments")
	_check(int(result_high.get("gold", 0)) == 55, "victory high floor: gold increases by 55")

func _test_defeat_has_no_reward() -> void:
	var service = BattleResultService.new()
	var heroes: Array[Dictionary] = [_make_hero("h001", 1, true)]
	var result: Dictionary = service.apply_battle_result(heroes, 3, 50, false)
	_check(int(result.get("floor", 0)) == 3, "defeat: floor unchanged")
	_check(int(result.get("gold", 0)) == 50, "defeat: gold unchanged")
	_check(int(result.get("gold_reward", -1)) == 0, "defeat: no reward")
	_check(int(result.get("xp_reward", -1)) == 0, "defeat: no xp reward")

func _test_heroes_are_restored_after_battle() -> void:
	var service = BattleResultService.new()
	var heroes: Array[Dictionary] = [
		_make_hero("h001", 0, false),
		_make_hero("h002", 40, true)
	]
	service.apply_battle_result(heroes, 1, 100, true)
	_check(int(heroes[0]["hp"]) == 100 and bool(heroes[0]["alive"]), "restore: defeated hero restored")
	_check(int(heroes[1]["hp"]) == 100 and bool(heroes[1]["alive"]), "restore: damaged hero restored")

func _test_floor_is_clamped() -> void:
	var service = BattleResultService.new()
	var heroes: Array[Dictionary] = [_make_hero("h001", 100, true)]
	var result: Dictionary = service.apply_battle_result(heroes, 0, -50, true)
	_check(int(result.get("floor", 0)) == 2, "clamp: floor 0 treated as floor 1 and incremented")
	_check(int(result.get("gold", 0)) == 35, "clamp: negative gold clamped before reward")

func _test_custom_rules() -> void:
	var service = BattleResultService.new()
	var rules := {"reward_base_gold": 10, "reward_gold_per_floor": 2, "reward_base_xp": 40, "reward_xp_per_floor": 10}
	var heroes: Array[Dictionary] = [_make_hero("h001", 100, true)]
	_check(service.victory_gold_reward(3, rules) == 16, "custom rules: reward uses loaded values")
	_check(service.victory_xp_reward(3, rules) == 70, "custom rules: xp reward uses loaded values")
	var result: Dictionary = service.apply_battle_result(heroes, 3, 0, true, rules)
	_check(int(result.get("floor", 0)) == 4, "custom rules: floor progress")
	_check(int(result.get("gold", 0)) == 16, "custom rules: gold reward")
	_check(int(result.get("gold_reward", 0)) == 16, "custom rules: reported reward")
	_check(int(result.get("xp_reward", 0)) == 70, "custom rules: reported xp reward")
	var defaults := {"reward_base_gold": 10, "reward_gold_per_floor": 2}
	_check(service.victory_xp_reward(1, defaults) == 110, "custom rules: xp falls back to defaults")

# Одиночный старт: на этажах 1..solo_floor_limit к награде добавляется
# data-driven бонус; после рубежа и без solo_floor_limit — прежние формулы.
func _test_solo_floor_bonus() -> void:
	var service = BattleResultService.new()
	var rules := {
		"reward_base_gold": 30,
		"reward_gold_per_floor": 5,
		"reward_base_xp": 100,
		"reward_xp_per_floor": 45,
		"solo_floor_limit": 5,
		"solo_reward_gold_bonus": 40,
		"solo_reward_xp_bonus": 20
	}
	for floor_number in range(1, 6):
		_check(service.victory_gold_reward(floor_number, rules) == 30 + 5 * floor_number + 40, "solo bonus: floor %d gold reward" % floor_number)
		_check(service.victory_xp_reward(floor_number, rules) == 100 + 45 * floor_number + 20, "solo bonus: floor %d xp reward" % floor_number)
	_check(service.victory_gold_reward(6, rules) == 30 + 5 * 6, "solo bonus: floor 6 has no solo gold bonus")
	_check(service.victory_xp_reward(6, rules) == 100 + 45 * 6, "solo bonus: floor 6 has no solo xp bonus")
	_check(service.victory_gold_reward(5, rules) == 95, "solo bonus: floor 5 gold 95")
	_check(service.victory_xp_reward(5, rules) == 345, "solo bonus: floor 5 xp 345")
	var no_solo := rules.duplicate(true)
	no_solo.erase("solo_floor_limit")
	_check(service.victory_gold_reward(1, no_solo) == 35, "solo bonus: zero limit disables gold bonus")
	_check(service.victory_xp_reward(1, no_solo) == 145, "solo bonus: zero limit disables xp bonus")
	var zero_bonus := rules.duplicate(true)
	zero_bonus["solo_reward_gold_bonus"] = 0
	zero_bonus["solo_reward_xp_bonus"] = 0
	_check(service.victory_gold_reward(2, zero_bonus) == 40, "solo bonus: zero bonus keeps base formula")
	_check(service.victory_xp_reward(2, zero_bonus) == 190, "solo bonus: zero xp bonus keeps base formula")
	var negative_limit := rules.duplicate(true)
	negative_limit["solo_floor_limit"] = 0
	_check(service.victory_gold_reward(1, negative_limit) == 35, "solo bonus: disabled when limit is 0")
