extends RefCounted

const BASE_VICTORY_GOLD := 30
const VICTORY_GOLD_PER_FLOOR := 5
const BASE_VICTORY_XP := 60
const VICTORY_XP_PER_FLOOR := 15

func victory_gold_reward(floor_number: int, rules: Dictionary = {}) -> int:
	var base_gold := _rule_int(rules, "reward_base_gold", BASE_VICTORY_GOLD)
	var per_floor := _rule_int(rules, "reward_gold_per_floor", VICTORY_GOLD_PER_FLOOR)
	return base_gold + maxi(1, floor_number) * per_floor

func victory_xp_reward(floor_number: int, rules: Dictionary = {}) -> int:
	var base_xp := _rule_int(rules, "reward_base_xp", BASE_VICTORY_XP)
	var per_floor := _rule_int(rules, "reward_xp_per_floor", VICTORY_XP_PER_FLOOR)
	return maxi(0, base_xp + maxi(1, floor_number) * per_floor)

func apply_battle_result(heroes: Array[Dictionary], floor_number: int, gold: int, victory: bool, rules: Dictionary = {}) -> Dictionary:
	for hero in heroes:
		var max_hp := maxi(1, int(hero.get("max_hp", 1)))
		hero["hp"] = max_hp
		hero["alive"] = true
	var new_floor := maxi(1, floor_number)
	var new_gold := maxi(0, gold)
	var reward := 0
	var reward_xp := 0
	if victory:
		reward = victory_gold_reward(new_floor, rules)
		reward_xp = victory_xp_reward(new_floor, rules)
		new_gold += reward
		new_floor += 1
	return {"floor": new_floor, "gold": new_gold, "gold_reward": reward, "xp_reward": reward_xp}

func _rule_int(rules: Dictionary, key: String, default_value: int) -> int:
	if rules.has(key) and (typeof(rules[key]) == TYPE_INT or typeof(rules[key]) == TYPE_FLOAT):
		return int(rules[key])
	return default_value
