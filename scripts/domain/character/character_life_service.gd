extends RefCounted

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const EVENT_EFFECTS := {
	"battle_victory": {
		"state": {"mood": 5, "stress": 3, "fatigue": 10, "confidence": 4, "satisfaction": 3, "motivation": 3},
		"memory": {"type": "victory", "valence": 40, "importance": 30, "context": "battle_victory"}
	},
	"battle_defeat": {
		"state": {"mood": -6, "stress": 8, "fatigue": 12, "confidence": -4, "satisfaction": -3},
		"memory": {"type": "defeat", "valence": -30, "importance": 35, "context": "battle_defeat"}
	},
	"commander_praise": {
		"state": {"mood": 5, "confidence": 4, "trust_in_commander": 4, "motivation": 3},
		"memory": {"type": "recognition", "valence": 30, "importance": 25, "context": "commander_praise"}
	},
	"commander_unfair": {
		"state": {"mood": -5, "stress": 4, "trust_in_commander": -6},
		"memory": {"type": "injustice", "valence": -35, "importance": 35, "context": "commander_unfair"}
	},
	"rest": {
		"state": {"mood": 4, "stress": -8, "fatigue": -15}
	},
	"shared_training": {
		"state": {"fatigue": 4, "confidence": 2},
		"relationship_delta": {"trust": 3, "respect": 2, "affection": 1},
		"memory": {"type": "achievement", "valence": 20, "importance": 20, "context": "shared_training"}
	}
}

var model := CharacterLifeModel.new()

func apply_event(hero: Dictionary, event: Dictionary) -> Dictionary:
	var event_type := String(event.get("type", ""))
	if not EVENT_EFFECTS.has(event_type):
		return {"applied": false, "type": event_type, "reason": "unknown_event", "state_changes": {}, "memory_added": false, "relationship_applied": false}
	var hero_id := String(hero.get("id", ""))
	var effect: Dictionary = EVENT_EFFECTS[event_type]
	var life: Dictionary = model.ensure_life(hero).duplicate(true)
	var state_changes := {}
	var state_effect: Dictionary = effect.get("state", {})
	for key in state_effect.keys():
		var before := int(life["state"].get(key, 0))
		var after := clampi(before + int(state_effect[key]), 0, 100)
		if after != before:
			life["state"][key] = after
			state_changes[key] = after - before
	var relationship_applied := false
	if effect.has("relationship_delta") and event.has("participant_id"):
		var other_id := String(event["participant_id"]).strip_edges()
		if not other_id.is_empty() and other_id != hero_id:
			var rels: Dictionary = life["relationships"]
			if rels.has(other_id) or rels.size() < CharacterLifeModel.MAX_RELATIONSHIPS:
				if not rels.has(other_id):
					rels[other_id] = _empty_relationship_scores()
				var rel: Dictionary = rels[other_id]
				var delta_map: Dictionary = effect["relationship_delta"]
				for key in delta_map.keys():
					rel[key] = clampi(int(rel.get(key, 0)) + int(delta_map[key]), 0, 100)
				relationship_applied = true
	var memory_added := false
	if effect.has("memory"):
		var memory_effect: Dictionary = effect["memory"]
		var participants: Array[String] = []
		if not hero_id.is_empty():
			participants.append(hero_id)
		if event.has("participants") and typeof(event["participants"]) == TYPE_ARRAY:
			var raw_participants: Array = event["participants"]
			for participant in raw_participants:
				if typeof(participant) == TYPE_STRING and not String(participant).strip_edges().is_empty():
					var participant_id := String(participant).strip_edges()
					if not participants.has(participant_id):
						participants.append(participant_id)
		if event.has("participant_id"):
			var participant_id := String(event["participant_id"]).strip_edges()
			if not participant_id.is_empty() and not participants.has(participant_id):
				participants.append(participant_id)
		var context := String(memory_effect.get("context", event_type))
		if event.has("context") and typeof(event["context"]) == TYPE_STRING and not String(event["context"]).strip_edges().is_empty():
			context = String(event["context"]).strip_edges()
		var memory := {
			"type": String(memory_effect["type"]),
			"participants": participants,
			"game_time": maxi(0, int(event.get("game_time", 0))),
			"valence": int(memory_effect["valence"]),
			"importance": int(memory_effect["importance"]),
			"context": context
		}
		var memories: Array = life["memories"]
		memories.append(memory)
		_prune_memories(memories)
		memory_added = true
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return {"applied": false, "type": event_type, "reason": String(validation["error"]), "state_changes": {}, "memory_added": false, "relationship_applied": false}
	hero["life"] = validation["life"]
	return {
		"applied": true,
		"type": event_type,
		"reason": "",
		"state_changes": state_changes,
		"memory_added": memory_added,
		"relationship_applied": relationship_applied
	}

func update_relationship(hero: Dictionary, other_id_value: String, deltas: Dictionary) -> bool:
	var hero_id := String(hero.get("id", ""))
	var other_id := other_id_value.strip_edges()
	if other_id.is_empty() or other_id == hero_id:
		return false
	for key in deltas.keys():
		if not CharacterLifeModel.RELATIONSHIP_KEYS.has(key) or not model._is_integral_number(deltas[key]):
			return false
	var life: Dictionary = model.ensure_life(hero).duplicate(true)
	var rels: Dictionary = life["relationships"]
	if not rels.has(other_id):
		if rels.size() >= CharacterLifeModel.MAX_RELATIONSHIPS:
			return false
		rels[other_id] = _empty_relationship_scores()
	var rel: Dictionary = rels[other_id]
	for key in deltas.keys():
		rel[key] = clampi(int(rel.get(key, 0)) + int(deltas[key]), 0, 100)
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return false
	hero["life"] = validation["life"]
	return true

func adjust_trait(hero: Dictionary, trait_key: String, delta: int) -> bool:
	if not CharacterLifeModel.TRAIT_KEYS.has(trait_key):
		return false
	var life: Dictionary = model.ensure_life(hero).duplicate(true)
	var traits: Dictionary = life["personality"]["traits"]
	traits[trait_key] = clampi(int(traits.get(trait_key, CharacterLifeModel.DEFAULT_SCORE)) + delta, 0, 100)
	var validation := model.validate(life, String(hero.get("id", "")))
	if not bool(validation["ok"]):
		return false
	hero["life"] = validation["life"]
	return true

func _prune_memories(memories: Array) -> void:
	while memories.size() > CharacterLifeModel.MAX_MEMORIES:
		var remove_index := 0
		var lowest_importance := int((memories[0] as Dictionary).get("importance", 0))
		for index in range(1, memories.size()):
			var importance := int((memories[index] as Dictionary).get("importance", 0))
			if importance < lowest_importance:
				lowest_importance = importance
				remove_index = index
		memories.remove_at(remove_index)

func _empty_relationship_scores() -> Dictionary:
	var result := {}
	for key in CharacterLifeModel.RELATIONSHIP_KEYS:
		result[key] = 0
	return result
