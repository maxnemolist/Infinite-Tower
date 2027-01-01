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
	# Встречи из мира (этап 4): победа/поражение во встрече исследования.
	# Идемпотентность — через event_id (encounter:<ref>:battle:win/lose, TD-35);
	# базовые детерминированные последствия (настроение/стресс/усталость/память/
	# отношения с напарником), глубина автономии — этап 6.
	"encounter_victory": {
		"state": {"mood": 5, "stress": 3, "fatigue": 8, "confidence": 4, "satisfaction": 3, "motivation": 3},
		"relationship_delta": {"trust": 2, "respect": 2},
		"memory": {"type": "victory", "valence": 45, "importance": 35, "context": "encounter_victory"}
	},
	"encounter_defeat": {
		"state": {"mood": -7, "stress": 9, "fatigue": 10, "confidence": -5, "satisfaction": -4, "trust_in_commander": -1},
		"relationship_delta": {"trust": 1, "affection": 1},
		"memory": {"type": "defeat", "valence": -35, "importance": 35, "context": "encounter_defeat"}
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
	},
	"training": {
		"state": {"fatigue": 4, "confidence": 2, "satisfaction": 1}
	},
	"study": {
		"state": {"stress": -2, "confidence": 1, "satisfaction": 2}
	},
	"social": {
		"state": {"mood": 3, "stress": -3, "trust_in_commander": 1}
	},
	"explore": {
		"state": {"mood": 2, "fatigue": 3, "confidence": 1}
	}
}

var model := CharacterLifeModel.new()
# TD-35 (этап 1): идемпотентность apply_event по необязательному `event_id`.
# Учёт ведётся в памяти сервиса (hero_id -> {event_id: true}) и НЕ попадает в
# сейв v2 (JSON сейва не меняется, старые сохранения читаются без поля).
# Журнал ограничен MAX_EVENT_IDS_PER_HERO на героя (вытесняется самая старая
# запись), сбрасывается при загрузке/новой игре сессии (вызывает application) и
# вручную (`reset_event_ledger`). Персистентный журнал — в схеме v3 (этап 3).
const MAX_EVENT_IDS_PER_HERO := 256
var _applied_event_ids: Dictionary = {}

# Applies a named life event. If the event carries a non-empty string `event_id`,
# the same event_id is applied at most once per hero for this service instance
# (repeated call returns applied=false, reason="duplicate_event"); events without
# event_id keep the legacy behavior (applied every call). Activity events
# (training/study/social/explore) are routine guild activities; significant group
# events (shared_training with participant_id) additionally shift relationships and memory.
func apply_event(hero: Dictionary, event: Dictionary) -> Dictionary:
	var event_type := String(event.get("type", ""))
	if not EVENT_EFFECTS.has(event_type):
		return {"applied": false, "type": event_type, "reason": "unknown_event", "state_changes": {}, "memory_added": false, "relationship_applied": false, "goals_progressed": [], "goals_completed": []}
	var hero_id := String(hero.get("id", ""))
	var event_id := _event_id_of(event)
	if not event_id.is_empty() and has_applied_event(hero_id, event_id):
		return {"applied": false, "type": event_type, "reason": "duplicate_event", "duplicate": true, "state_changes": {}, "memory_added": false, "relationship_applied": false, "goals_progressed": [], "goals_completed": []}
	var effect: Dictionary = EVENT_EFFECTS[event_type]
	var life: Dictionary = _copy_life(hero)
	var state_effect: Dictionary = effect.get("state", {})
	var state_changes := _add_state_delta(life, state_effect)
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
	var goal_result := _advance_triggered_goals(life, hero_id, event_type, maxi(0, int(event.get("game_time", 0))))
	var goal_state_changes: Dictionary = goal_result["state_changes"]
	for key in goal_state_changes.keys():
		state_changes[key] = int(state_changes.get(key, 0)) + int(goal_state_changes[key])
	if bool(goal_result.get("memory_added", false)):
		memory_added = true
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return {"applied": false, "type": event_type, "reason": String(validation["error"]), "state_changes": {}, "memory_added": false, "relationship_applied": false, "goals_progressed": [], "goals_completed": []}
	hero["life"] = validation["life"]
	if not event_id.is_empty():
		_mark_event_applied(hero_id, event_id)
	return {
		"applied": true,
		"type": event_type,
		"reason": "",
		"state_changes": state_changes,
		"memory_added": memory_added,
		"relationship_applied": relationship_applied,
		"goals_progressed": goal_result["progressed"],
		"goals_completed": goal_result["completed"]
	}

## Идемпотентность (TD-35): применён ли event_id к герою в этом сервисе.
func has_applied_event(hero_id: String, event_id: String) -> bool:
	var normalized_hero := hero_id.strip_edges()
	var normalized_event := event_id.strip_edges()
	if normalized_hero.is_empty() or normalized_event.is_empty():
		return false
	var applied: Variant = _applied_event_ids.get(normalized_hero, null)
	return typeof(applied) == TYPE_DICTIONARY and (applied as Dictionary).has(normalized_event)

## Сброс in-memory журнала применённых событий (новая сессия/тесты).
func reset_event_ledger() -> void:
	_applied_event_ids.clear()

func _event_id_of(event: Dictionary) -> String:
	var raw: Variant = event.get("event_id", null)
	if typeof(raw) != TYPE_STRING:
		return ""
	return String(raw).strip_edges()

func _mark_event_applied(hero_id: String, event_id: String) -> void:
	var normalized_hero := hero_id.strip_edges()
	var normalized_event := event_id.strip_edges()
	if normalized_hero.is_empty() or normalized_event.is_empty():
		return
	var applied: Variant = _applied_event_ids.get(normalized_hero, null)
	if typeof(applied) != TYPE_DICTIONARY:
		applied = {}
		_applied_event_ids[normalized_hero] = applied
	var applied_map: Dictionary = applied
	if not applied_map.has(normalized_event) and applied_map.size() >= MAX_EVENT_IDS_PER_HERO:
		var keys: Array = applied_map.keys()
		if not keys.is_empty():
			applied_map.erase(keys[0])
	applied_map[normalized_event] = true

func add_goal(hero: Dictionary, goal: Dictionary) -> bool:
	var hero_id := String(hero.get("id", ""))
	var life: Dictionary = _copy_life(hero)
	var goals: Array = life["goals"]
	if goals.size() >= CharacterLifeModel.MAX_GOALS:
		if not _remove_oldest_inactive_goal(goals):
			return false
	goals.append(goal.duplicate(true))
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return false
	hero["life"] = validation["life"]
	return true

func remove_goal(hero: Dictionary, goal_id: String) -> bool:
	var hero_id := String(hero.get("id", ""))
	var target_id := goal_id.strip_edges()
	if target_id.is_empty():
		return false
	var life: Dictionary = _copy_life(hero)
	var goals: Array = life["goals"]
	for index in range(goals.size()):
		var goal: Variant = goals[index]
		if typeof(goal) != TYPE_DICTIONARY:
			continue
		if String(goal.get("id", "")) != target_id:
			continue
		if String(goal.get("status", "active")) == "active":
			return false
		goals.remove_at(index)
		var validation := model.validate(life, hero_id)
		if not bool(validation["ok"]):
			return false
		hero["life"] = validation["life"]
		return true
	return false

func progress_goal(hero: Dictionary, goal_id: String, delta: int, game_time: int = 0) -> Dictionary:
	var hero_id := String(hero.get("id", ""))
	if goal_id.is_empty():
		return {"ok": false, "reason": "empty_goal_id", "progress": 0, "completed": false, "state_changes": {}, "memory_added": false}
	var life: Dictionary = _copy_life(hero)
	var found := false
	var goal: Dictionary = {}
	for candidate in life["goals"]:
		if typeof(candidate) == TYPE_DICTIONARY and String(candidate.get("id", "")) == goal_id:
			goal = candidate
			found = true
			break
	if not found:
		return {"ok": false, "reason": "goal_not_found", "progress": 0, "completed": false, "state_changes": {}, "memory_added": false}
	if String(goal.get("status", "active")) != "active":
		return {"ok": false, "reason": "goal_not_active", "progress": int(goal.get("progress", 0)), "completed": false, "state_changes": {}, "memory_added": false}
	var before := int(goal.get("progress", 0))
	var after := clampi(before + delta, 0, 100)
	goal["progress"] = after
	var completed := false
	var state_changes := {}
	var memory_added := false
	if after >= 100:
		var completion := _complete_goal(life, goal, hero_id, game_time)
		completed = true
		state_changes = completion["state_changes"]
		memory_added = bool(completion["memory_added"])
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return {"ok": false, "reason": String(validation["error"]), "progress": before, "completed": false, "state_changes": {}, "memory_added": false}
	hero["life"] = validation["life"]
	return {"ok": true, "reason": "", "progress": after, "completed": completed, "state_changes": state_changes, "memory_added": memory_added}

func fail_goal(hero: Dictionary, goal_id: String, game_time: int = 0) -> bool:
	var hero_id := String(hero.get("id", ""))
	if goal_id.is_empty():
		return false
	var life: Dictionary = _copy_life(hero)
	var goal: Dictionary = {}
	var found := false
	for candidate in life["goals"]:
		if typeof(candidate) == TYPE_DICTIONARY and String(candidate.get("id", "")) == goal_id:
			goal = candidate
			found = true
			break
	if not found or String(goal.get("status", "active")) != "active":
		return false
	goal["status"] = "failed"
	_add_state_delta(life, {"mood": -2})
	var participants: Array[String] = []
	if not hero_id.is_empty():
		participants.append(hero_id)
	var memory := {
		"type": "defeat",
		"participants": participants,
		"game_time": maxi(0, game_time),
		"valence": -20,
		"importance": 25,
		"context": "goal_failed:%s" % goal_id
	}
	var memories: Array = life["memories"]
	memories.append(memory)
	_prune_memories(memories)
	var validation := model.validate(life, hero_id)
	if not bool(validation["ok"]):
		return false
	hero["life"] = validation["life"]
	return true

func update_relationship(hero: Dictionary, other_id_value: String, deltas: Dictionary) -> bool:
	var hero_id := String(hero.get("id", ""))
	var other_id := other_id_value.strip_edges()
	if other_id.is_empty() or other_id == hero_id:
		return false
	for key in deltas.keys():
		if not CharacterLifeModel.RELATIONSHIP_KEYS.has(key) or not model._is_integral_number(deltas[key]):
			return false
	var life: Dictionary = _copy_life(hero)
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
	var life: Dictionary = _copy_life(hero)
	var traits: Dictionary = life["personality"]["traits"]
	traits[trait_key] = clampi(int(traits.get(trait_key, CharacterLifeModel.DEFAULT_SCORE)) + delta, 0, 100)
	var validation := model.validate(life, String(hero.get("id", "")))
	if not bool(validation["ok"]):
		return false
	hero["life"] = validation["life"]
	return true

func _copy_life(hero: Dictionary) -> Dictionary:
	var result := model.validate(hero.get("life", null), String(hero.get("id", "")))
	if bool(result["ok"]):
		return (result["life"] as Dictionary).duplicate(true)
	return model.default_life()

func _remove_oldest_inactive_goal(goals: Array) -> bool:
	for index in range(goals.size()):
		var goal: Variant = goals[index]
		if typeof(goal) != TYPE_DICTIONARY:
			continue
		if String(goal.get("status", "active")) != "active":
			goals.remove_at(index)
			return true
	return false

func _add_state_delta(life: Dictionary, deltas: Dictionary) -> Dictionary:
	var changes := {}
	for key in deltas.keys():
		var before := int(life["state"].get(key, 0))
		var after := clampi(before + int(deltas[key]), 0, 100)
		if after != before:
			life["state"][key] = after
			changes[key] = after - before
	return changes

func _advance_triggered_goals(life: Dictionary, hero_id: String, event_type: String, game_time: int) -> Dictionary:
	var progressed: Array = []
	var completed: Array = []
	var state_changes := {}
	var memory_added := false
	for goal in life["goals"]:
		if typeof(goal) != TYPE_DICTIONARY:
			continue
		if String(goal.get("status", "active")) != "active":
			continue
		if String(goal.get("trigger", "")) != event_type:
			continue
		var step := int(goal.get("progress_per_trigger", 0))
		if step <= 0:
			continue
		var before := int(goal.get("progress", 0))
		var after := mini(100, before + step)
		if after == before and after < 100:
			continue
		goal["progress"] = after
		var entry := {"id": String(goal.get("id", "")), "progress": after, "delta": after - before, "completed": false}
		if after >= 100:
			var completion := _complete_goal(life, goal, hero_id, game_time)
			entry["completed"] = true
			completed.append(String(goal.get("id", "")))
			if bool(completion["memory_added"]):
				memory_added = true
			var completion_changes: Dictionary = completion["state_changes"]
			for key in completion_changes.keys():
				state_changes[key] = int(state_changes.get(key, 0)) + int(completion_changes[key])
		progressed.append(entry)
	return {"progressed": progressed, "completed": completed, "state_changes": state_changes, "memory_added": memory_added}

func _complete_goal(life: Dictionary, goal: Dictionary, hero_id: String, game_time: int) -> Dictionary:
	goal["progress"] = 100
	goal["status"] = "completed"
	var changes := _add_state_delta(life, {"mood": 3, "confidence": 2})
	var participants: Array[String] = []
	if not hero_id.is_empty():
		participants.append(hero_id)
	var memory := {
		"type": "achievement",
		"participants": participants,
		"game_time": maxi(0, game_time),
		"valence": 30,
		"importance": 35,
		"context": "goal_completed:%s" % String(goal.get("id", ""))
	}
	var memories: Array = life["memories"]
	memories.append(memory)
	_prune_memories(memories)
	return {"state_changes": changes, "memory_added": true}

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
