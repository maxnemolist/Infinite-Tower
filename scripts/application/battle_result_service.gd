extends RefCounted

const BASE_VICTORY_GOLD := 30
const VICTORY_GOLD_PER_FLOOR := 5

func victory_gold_reward(floor_number: int) -> int:
	return BASE_VICTORY_GOLD + maxi(1, floor_number) * VICTORY_GOLD_PER_FLOOR

func apply_battle_result(heroes: Array[Dictionary], floor_number: int, gold: int, victory: bool) -> Dictionary:
	for hero in heroes:
		var max_hp := maxi(1, int(hero.get("max_hp", 1)))
		hero["hp"] = max_hp
		hero["alive"] = true
	var new_floor := maxi(1, floor_number)
	var new_gold := maxi(0, gold)
	var reward := 0
	if victory:
		reward = victory_gold_reward(new_floor)
		new_gold += reward
		new_floor += 1
	return {"floor": new_floor, "gold": new_gold, "gold_reward": reward}
