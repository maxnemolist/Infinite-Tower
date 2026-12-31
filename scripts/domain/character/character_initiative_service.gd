extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const ALLOWED_TYPES := ["rest", "training", "study", "social", "explore"]
const GOAL_BONUS_PER_GOAL := 50.0
const MAX_GOAL_BONUS := 100.0

var _model := CharacterLifeModel.new()

func choose_initiative(hero: Dictionary, options: Array[Dictionary]) -> Dictionary:
	if options.is_empty():
		return {
			"action_id": "",
			"type": "",
			"label": "",
			"score": 0.0,
			"reason": "no_options",
			"goal_id": "",
			"components": {}
		}
	var life := _get_life(hero)
	var base_scores := _base_scores(life)
	var best_result := {}
	var best_score := -1.0
	for option in options:
		if typeof(option) != TYPE_DICTIONARY:
			continue
		var option_type := String(option.get("type", ""))
		var type_score := float(base_scores.get(option_type, 0.0)) if ALLOWED_TYPES.has(option_type) else 0.0
		var goal_match := _matching_goal(life, option_type)
		var goal_count := int(goal_match["count"])
		var goal_bonus := minf(MAX_GOAL_BONUS, GOAL_BONUS_PER_GOAL * float(goal_count))
		var total := type_score + goal_bonus
		var components := {"type_score": type_score, "goal_bonus": goal_bonus}
		var reason := "advances_goal" if goal_bonus > 0.0 else _reason_for_type(option_type)
		var candidate := {
			"action_id": String(option.get("id", "")),
			"type": option_type,
			"label": String(option.get("label", "")),
			"score": total,
			"reason": reason,
			"goal_id": String(goal_match["goal_id"]),
			"components": components
		}
		if total > best_score:
			best_score = total
			best_result = candidate
	if best_result.is_empty():
		return {
			"action_id": "",
			"type": "",
			"label": "",
			"score": 0.0,
			"reason": "no_valid_options",
			"goal_id": "",
			"components": {}
		}
	return best_result

func _get_life(hero: Dictionary) -> Dictionary:
	var result := _model.validate(hero.get("life", null), String(hero.get("id", "")))
	if bool(result["ok"]):
		var life: Dictionary = result["life"]
		return life
	return _model.default_life()

func _base_scores(life: Dictionary) -> Dictionary:
	var traits: Dictionary = life["personality"]["traits"]
	var values: Dictionary = life["personality"]["values"]
	var state: Dictionary = life["state"]
	var fatigue := float(state.get("fatigue", 0))
	var stress := float(state.get("stress", 0))
	var mood := float(state.get("mood", 50))
	var confidence := float(state.get("confidence", 50))
	var trust := float(state.get("trust_in_commander", 50))
	var rest_score := (fatigue + stress) * 0.35 + (100.0 - mood) * 0.10 + (100.0 - confidence) * 0.05
	var training_score := (float(traits.get("ambition", 50)) + float(traits.get("discipline", 50)) + float(traits.get("courage", 50))) / 6.0 + maxf(0.0, 60.0 - fatigue) * 0.10
	var study_score := (float(traits.get("curiosity", 50)) + float(traits.get("patience", 50)) + float(traits.get("ambition", 50))) / 6.0 + (100.0 - stress) * 0.05
	var social_score := (float(traits.get("empathy", 50)) + float(values.get("mutual_aid", 50)) + float(values.get("loyalty", 50))) / 6.0 + trust * 0.05
	var explore_score := (float(traits.get("curiosity", 50)) + float(traits.get("courage", 50)) + float(traits.get("independence", 50))) / 6.0 + confidence * 0.05
	return {
		"rest": rest_score,
		"training": training_score,
		"study": study_score,
		"social": social_score,
		"explore": explore_score
	}

func _matching_goal(life: Dictionary, option_type: String) -> Dictionary:
	if option_type.is_empty():
		return {"count": 0, "goal_id": ""}
	var count := 0
	var first_goal_id := ""
	var best_progress := -1
	for goal in life["goals"]:
		if typeof(goal) != TYPE_DICTIONARY:
			continue
		if String(goal.get("status", "active")) != "active":
			continue
		if not _trigger_matches(option_type, String(goal.get("trigger", ""))):
			continue
		count += 1
		var progress := int(goal.get("progress", 0))
		if progress > best_progress:
			best_progress = progress
			first_goal_id = String(goal.get("id", ""))
	return {"count": count, "goal_id": first_goal_id}

func _trigger_matches(option_type: String, trigger: String) -> bool:
	if option_type == "training":
		return trigger == "training" or trigger == "shared_training"
	return trigger == option_type

func _reason_for_type(option_type: String) -> String:
	match option_type:
		"rest":
			return "needs_rest"
		"training":
			return "trains"
		"study":
			return "studies"
		"social":
			return "socializes"
		"explore":
			return "explores"
	return "available"
