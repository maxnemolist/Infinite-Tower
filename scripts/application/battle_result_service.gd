extends RefCounted

const BASE_VICTORY_GOLD := 30
const VICTORY_GOLD_PER_FLOOR := 5
const BASE_VICTORY_XP := 80
const VICTORY_XP_PER_FLOOR := 30

func victory_gold_reward(floor_number: int, rules: Dictionary = {}) -> int:
	var base_gold := _rule_int(rules, "reward_base_gold", BASE_VICTORY_GOLD)
	var per_floor := _rule_int(rules, "reward_gold_per_floor", VICTORY_GOLD_PER_FLOOR)
	var reward := base_gold + maxi(1, floor_number) * per_floor
	if _is_solo_floor(floor_number, rules):
		reward += maxi(0, _rule_int(rules, "solo_reward_gold_bonus", 0))
	return reward

func victory_xp_reward(floor_number: int, rules: Dictionary = {}) -> int:
	var base_xp := _rule_int(rules, "reward_base_xp", BASE_VICTORY_XP)
	var per_floor := _rule_int(rules, "reward_xp_per_floor", VICTORY_XP_PER_FLOOR)
	var reward := maxi(0, base_xp + maxi(1, floor_number) * per_floor)
	if _is_solo_floor(floor_number, rules):
		reward += maxi(0, _rule_int(rules, "solo_reward_xp_bonus", 0))
	return reward

## Опыт за победу во встрече из мира (этап 4): база + уровень встречи × шаг.
## Детерминированно от данных встречи/правил; не зависит от золота/этажа legacy.
func encounter_xp_reward(encounter_level: int, rules: Dictionary = {}) -> int:
	var base_xp := _rule_int(rules, "reward_base_xp", BASE_VICTORY_XP)
	var per_level := _rule_int(rules, "reward_xp_per_floor", VICTORY_XP_PER_FLOOR)
	return maxi(0, base_xp + maxi(1, encounter_level) * per_level)

# Сольные этажи 1..solo_floor_limit: награда получает data-driven бонус
# (нужен, чтобы одиночный старт копил на первый призыв и оставался в балансе).
func _is_solo_floor(floor_number: int, rules: Dictionary) -> bool:
	var solo_limit := _rule_int(rules, "solo_floor_limit", 0)
	return solo_limit > 0 and floor_number >= 1 and floor_number <= solo_limit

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
