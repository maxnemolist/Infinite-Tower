extends RefCounted

const CharacterInitiativeService = preload("res://scripts/domain/character/character_initiative_service.gd")
const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")

const MAX_CYCLES := 8
const SOCIAL_RELATIONSHIP_DELTA := {"trust": 2, "affection": 1, "gratitude": 1}
const SHARED_TRAINING_RELATIONSHIP_DELTA := {"trust": 2, "respect": 1}

var _initiative_service := CharacterInitiativeService.new()
var _life_service := CharacterLifeService.new()

# Runs `cycles` aggregated guild time steps. Every cycle each hero deterministically picks an
# activity from `activities` via CharacterInitiativeService, then the matching activity event is
# applied to the hero's life through CharacterLifeService. The simulation is bounded, has no
# RNG, never removes heroes/resources and does not touch battle state.
# Report keys: ok, reason, cycles, events[], initiative_counts{}, goals_progressed,
# goals_completed, skipped, game_time (next free game time).
# Event keys: cycle, game_time, hero_id, hero_name, action_id, type, label, reason, explanation,
# goal_id, partner_id, applied, state_changes{}, goals_progressed[], goals_completed[],
# memory_added (includes goal completion memory), relationship_applied.
func simulate(heroes: Array[Dictionary], activities: Array[Dictionary], cycles: int = 1, game_time_start: int = 0) -> Dictionary:
	if cycles < 1 or cycles > MAX_CYCLES:
		return _failure("invalid_cycles")
	if heroes.is_empty():
		return _failure("no_heroes")
	var hero_error := _validate_heroes(heroes)
	if not hero_error.is_empty():
		return _failure(hero_error)
	if activities.is_empty():
		return _failure("no_activities")
	if game_time_start < 0:
		return _failure("invalid_game_time")
	var options := _project_options(activities)
	if options.is_empty():
		return _failure("no_valid_activities")
	var events: Array[Dictionary] = []
	var initiative_counts := {}
	var goals_progressed := 0
	var goals_completed := 0
	var skipped := 0
	var current_time := game_time_start
	for cycle_index in range(cycles):
		current_time = game_time_start + cycle_index + 1
		var choices: Array[Dictionary] = []
		for hero in heroes:
			choices.append(_initiative_service.choose_initiative(hero, options))
		var groups := _group_hero_indexes_by_type(choices)
		for hero_index in range(heroes.size()):
			var hero: Dictionary = heroes[hero_index]
			var choice: Dictionary = choices[hero_index]
			var activity_type := String(choice.get("type", ""))
			if activity_type.is_empty():
				skipped += 1
				continue
			initiative_counts[activity_type] = int(initiative_counts.get(activity_type, 0)) + 1
			var partner := _pick_partner(hero_index, activity_type, groups, heroes)
			var event_payload := {"type": activity_type, "game_time": current_time}
			if not partner.is_empty() and activity_type == "social":
				event_payload["participant_id"] = String(partner.get("id", ""))
				event_payload["participants"] = [String(partner.get("id", ""))]
			var life_result := _life_service.apply_event(hero, event_payload)
			var relationship_applied := false
			var partner_id := ""
			if partner.is_empty():
				pass
			elif activity_type == "social":
				partner_id = String(partner.get("id", ""))
				relationship_applied = _life_service.update_relationship(hero, partner_id, SOCIAL_RELATIONSHIP_DELTA)
			elif activity_type == "training":
				partner_id = String(partner.get("id", ""))
				relationship_applied = _life_service.update_relationship(hero, partner_id, SHARED_TRAINING_RELATIONSHIP_DELTA)
			var progressed: Array = life_result.get("goals_progressed", [])
			var completed: Array = life_result.get("goals_completed", [])
			goals_progressed += progressed.size()
			goals_completed += completed.size()
			events.append({
				"cycle": cycle_index + 1,
				"game_time": current_time,
				"hero_id": String(hero.get("id", "")),
				"hero_name": String(hero.get("name", "")),
				"action_id": String(choice.get("action_id", "")),
				"type": activity_type,
				"label": String(choice.get("label", "")),
				"reason": String(choice.get("reason", "")),
				"explanation": String(choice.get("explanation", "")),
				"goal_id": String(choice.get("goal_id", "")),
				"partner_id": partner_id,
				"applied": bool(life_result.get("applied", false)),
				"state_changes": life_result.get("state_changes", {}),
				"goals_progressed": progressed,
				"goals_completed": completed,
				"memory_added": bool(life_result.get("memory_added", false)),
				"relationship_applied": relationship_applied
			})
	return {
		"ok": true,
		"reason": "",
		"cycles": cycles,
		"events": events,
		"initiative_counts": initiative_counts,
		"goals_progressed": goals_progressed,
		"goals_completed": goals_completed,
		"skipped": skipped,
		"game_time": game_time_start + cycles
	}

func _validate_heroes(heroes: Array[Dictionary]) -> String:
	var seen_ids := {}
	for hero in heroes:
		if typeof(hero) != TYPE_DICTIONARY:
			return "invalid_heroes"
		var raw_id: Variant = hero.get("id", null)
		if typeof(raw_id) != TYPE_STRING:
			return "invalid_heroes"
		var hero_id := String(raw_id).strip_edges()
		if hero_id.is_empty() or seen_ids.has(hero_id):
			return "invalid_heroes"
		seen_ids[hero_id] = true
	return ""

func _project_options(activities: Array[Dictionary]) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	var seen_ids := {}
	for activity in activities:
		if typeof(activity) != TYPE_DICTIONARY:
			continue
		var raw_id: Variant = activity.get("id", null)
		var raw_type: Variant = activity.get("type", null)
		var raw_label: Variant = activity.get("label", null)
		if typeof(raw_id) != TYPE_STRING or typeof(raw_type) != TYPE_STRING or typeof(raw_label) != TYPE_STRING:
			continue
		var option_id := String(raw_id).strip_edges()
		var option_type := String(raw_type).strip_edges()
		var option_label := String(raw_label).strip_edges()
		if option_id.is_empty() or option_label.is_empty():
			continue
		if not CharacterLifeModel.ACTIVITY_TYPES.has(option_type):
			continue
		if seen_ids.has(option_id):
			continue
		seen_ids[option_id] = true
		options.append({"id": option_id, "type": option_type, "label": option_label})
	return options

func _group_hero_indexes_by_type(choices: Array[Dictionary]) -> Dictionary:
	var groups := {}
	for index in range(choices.size()):
		var activity_type := String((choices[index] as Dictionary).get("type", ""))
		if activity_type.is_empty():
			continue
		if not groups.has(activity_type):
			groups[activity_type] = []
		(groups[activity_type] as Array).append(index)
	return groups

# Deterministic pairing inside an activity group: consecutive pairs (0-1, 2-3, ...); a lone hero
# gets no partner. Group order follows the stable heroes order.
func _pick_partner(hero_index: int, activity_type: String, groups: Dictionary, heroes: Array[Dictionary]) -> Dictionary:
	if activity_type != "social" and activity_type != "training":
		return {}
	var group: Array = groups.get(activity_type, [])
	if group.size() < 2:
		return {}
	var position := group.find(hero_index)
	if position < 0:
		return {}
	var pair_start := position - (position % 2)
	if pair_start + 1 >= group.size():
		return {}
	var partner_index := pair_start + 1 if position == pair_start else pair_start
	var partner_hero_index := int(group[partner_index])
	if partner_hero_index == hero_index or partner_hero_index < 0 or partner_hero_index >= heroes.size():
		return {}
	return heroes[partner_hero_index]

func _failure(reason: String) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"cycles": 0,
		"events": [],
		"initiative_counts": {},
		"goals_progressed": 0,
		"goals_completed": 0,
		"skipped": 0,
		"game_time": 0
	}
