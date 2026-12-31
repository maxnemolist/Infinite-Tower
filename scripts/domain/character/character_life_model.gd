extends RefCounted

const TRAIT_KEYS := ["courage", "caution", "pride", "patience", "curiosity", "empathy", "discipline", "ambition", "independence"]
const VALUE_KEYS := ["loyalty", "justice", "duty", "freedom", "glory", "security", "mutual_aid"]
const STATE_KEYS := ["mood", "stress", "fatigue", "confidence", "satisfaction", "trust_in_commander", "motivation"]
const RELATIONSHIP_KEYS := ["trust", "respect", "affection", "rivalry", "tension", "gratitude"]
const MEMORY_TYPES := ["aid", "betrayal", "victory", "defeat", "injustice", "recognition", "humiliation", "conflict", "reconciliation", "achievement", "revelation"]
const GOAL_STATUSES := ["active", "completed", "failed"]
# All triggers are applied by CharacterLifeService.apply_event; activity triggers
# (training/study/social/explore) are also matched by CharacterInitiativeService when a hero
# chooses a guild activity.
const ACTIVITY_TYPES := ["rest", "training", "study", "social", "explore"]
const GOAL_TRIGGERS := ["battle_victory", "battle_defeat", "commander_praise", "commander_unfair", "rest", "shared_training", "training", "study", "social", "explore"]
const PERSONALITY_KEYS := ["traits", "values", "bio", "strengths", "weaknesses", "preferences"]
const GOAL_KEYS := ["id", "title", "description", "progress", "status", "trigger", "progress_per_trigger"]
const MEMORY_KEYS := ["type", "participants", "game_time", "valence", "importance", "context"]

const MAX_GOALS := 5
const MAX_MEMORIES := 20
const MAX_RELATIONSHIPS := 8
const MAX_LIST_ITEMS := 8
const DEFAULT_SCORE := 50
const DEFAULT_STATE := {
	"mood": 50,
	"stress": 0,
	"fatigue": 0,
	"confidence": 50,
	"satisfaction": 50,
	"trust_in_commander": 50,
	"motivation": 50
}

func default_life() -> Dictionary:
	return {
		"personality": {
			"traits": _default_score_map(TRAIT_KEYS, DEFAULT_SCORE),
			"values": _default_score_map(VALUE_KEYS, DEFAULT_SCORE),
			"bio": "",
			"strengths": [],
			"weaknesses": [],
			"preferences": []
		},
		"state": _default_state_map(),
		"goals": [],
		"memories": [],
		"relationships": {}
	}

func ensure_life(hero: Dictionary) -> Dictionary:
	var result := validate(hero.get("life", null), String(hero.get("id", "")))
	if bool(result["ok"]):
		var valid_life: Dictionary = result["life"]
		hero["life"] = valid_life
		return valid_life
	var fallback := default_life()
	hero["life"] = fallback
	return fallback

# True when life looks like the neutral placeholder produced for legacy heroes: default
# personality scores, empty bio/lists/goals (state, memories and relationships are not checked).
func is_neutral_placeholder(raw: Variant) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	var life: Dictionary = raw
	var raw_personality: Variant = life.get("personality", null)
	if typeof(raw_personality) != TYPE_DICTIONARY:
		return false
	var personality: Dictionary = raw_personality
	var raw_traits: Variant = personality.get("traits", null)
	if typeof(raw_traits) != TYPE_DICTIONARY:
		return false
	for key in TRAIT_KEYS:
		if int((raw_traits as Dictionary).get(key, -1)) != DEFAULT_SCORE:
			return false
	var raw_values: Variant = personality.get("values", null)
	if typeof(raw_values) != TYPE_DICTIONARY:
		return false
	for key in VALUE_KEYS:
		if int((raw_values as Dictionary).get(key, -1)) != DEFAULT_SCORE:
			return false
	var raw_bio: Variant = personality.get("bio", null)
	if typeof(raw_bio) != TYPE_STRING or not String(raw_bio).strip_edges().is_empty():
		return false
	for list_field in ["strengths", "weaknesses", "preferences"]:
		var raw_list: Variant = personality.get(list_field, null)
		if typeof(raw_list) != TYPE_ARRAY or not (raw_list as Array).is_empty():
			return false
	var raw_goals: Variant = life.get("goals", null)
	if typeof(raw_goals) != TYPE_ARRAY or not (raw_goals as Array).is_empty():
		return false
	return true

func validate(raw: Variant, source_id: String = "") -> Dictionary:
	if raw == null:
		return {"ok": true, "error": "", "life": default_life()}
	if typeof(raw) != TYPE_DICTIONARY:
		return _invalid("life должен быть объектом")
	var source: Dictionary = raw
	var life := default_life()
	var life_keys := ["personality", "state", "goals", "memories", "relationships"]
	for key in source.keys():
		if not life_keys.has(key):
			return _invalid("неизвестное поле life: %s" % String(key))
	if source.has("personality"):
		var personality_error := _validate_personality(source["personality"], life)
		if not personality_error.is_empty():
			return _invalid(personality_error)
	if source.has("state"):
		var state_error := _validate_score_map(source["state"], STATE_KEYS, life["state"], "state")
		if not state_error.is_empty():
			return _invalid(state_error)
	if source.has("goals"):
		var goals_result := _validate_goals(source["goals"])
		if not bool(goals_result["ok"]):
			return _invalid(String(goals_result["error"]))
		life["goals"] = goals_result["goals"]
	if source.has("memories"):
		var memories_result := _validate_memories(source["memories"])
		if not bool(memories_result["ok"]):
			return _invalid(String(memories_result["error"]))
		life["memories"] = memories_result["memories"]
	if source.has("relationships"):
		var relationships_result := _validate_relationships(source["relationships"], source_id)
		if not bool(relationships_result["ok"]):
			return _invalid(String(relationships_result["error"]))
		life["relationships"] = relationships_result["relationships"]
	return {"ok": true, "error": "", "life": life}

func _validate_personality(raw: Variant, life: Dictionary) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return "personality должен быть объектом"
	var source: Dictionary = raw
	for key in source.keys():
		if not PERSONALITY_KEYS.has(key):
			return "неизвестное поле personality: %s" % String(key)
	var personality: Dictionary = life["personality"]
	if source.has("traits"):
		var traits_error := _validate_score_map(source["traits"], TRAIT_KEYS, personality["traits"], "personality.traits")
		if not traits_error.is_empty():
			return traits_error
	if source.has("values"):
		var values_error := _validate_score_map(source["values"], VALUE_KEYS, personality["values"], "personality.values")
		if not values_error.is_empty():
			return values_error
	if source.has("bio"):
		if typeof(source["bio"]) != TYPE_STRING:
			return "personality.bio должен быть строкой"
		personality["bio"] = String(source["bio"]).strip_edges()
	for list_field in ["strengths", "weaknesses", "preferences"]:
		if source.has(list_field):
			var list_result := _validate_string_list(source[list_field], "personality.%s" % list_field)
			if not bool(list_result["ok"]):
				return String(list_result["error"])
			personality[list_field] = list_result["list"]
	return ""

func _validate_score_map(raw: Variant, allowed_keys: Array, target: Dictionary, label: String) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return "%s должен быть объектом" % label
	var source: Dictionary = raw
	for key in source.keys():
		if not allowed_keys.has(key):
			return "неизвестное поле %s: %s" % [label, String(key)]
		if not _is_integral_number(source[key]):
			return "%s.%s должен быть целым числом" % [label, String(key)]
		var value := int(source[key])
		if value < 0 or value > 100:
			return "%s.%s должен быть в диапазоне 0..100" % [label, String(key)]
		target[key] = value
	return ""

func _validate_string_list(raw: Variant, label: String) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "%s должен быть массивом" % label, "list": []}
	var source: Array = raw
	if source.size() > MAX_LIST_ITEMS:
		return {"ok": false, "error": "%s содержит больше %d элементов" % [label, MAX_LIST_ITEMS], "list": []}
	var result: Array[String] = []
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_STRING or String(source[index]).strip_edges().is_empty():
			return {"ok": false, "error": "%s[%d] должен быть непустой строкой" % [label, index], "list": []}
		result.append(String(source[index]).strip_edges())
	return {"ok": true, "error": "", "list": result}

func _validate_goals(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "goals должен быть массивом", "goals": []}
	var source: Array = raw
	if source.size() > MAX_GOALS:
		return {"ok": false, "error": "goals содержит больше %d целей" % MAX_GOALS, "goals": []}
	var result: Array = []
	var seen_ids := {}
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "goal[%d] должен быть объектом" % index, "goals": []}
		var item: Dictionary = source[index]
		for key in item.keys():
			if not GOAL_KEYS.has(key):
				return {"ok": false, "error": "неизвестное поле goal[%d]: %s" % [index, String(key)], "goals": []}
		for field in ["id", "title"]:
			if not item.has(field) or typeof(item[field]) != TYPE_STRING or String(item[field]).strip_edges().is_empty():
				return {"ok": false, "error": "goal[%d].%s должен быть непустой строкой" % [index, field], "goals": []}
		var goal_id := String(item["id"]).strip_edges()
		if seen_ids.has(goal_id):
			return {"ok": false, "error": "дублирующийся id цели: %s" % goal_id, "goals": []}
		seen_ids[goal_id] = true
		var description := ""
		if item.has("description"):
			if typeof(item["description"]) != TYPE_STRING:
				return {"ok": false, "error": "goal[%d].description должен быть строкой" % index, "goals": []}
			description = String(item["description"]).strip_edges()
		var progress := 0
		if item.has("progress"):
			if not _is_integral_number(item["progress"]):
				return {"ok": false, "error": "goal[%d].progress должен быть целым числом" % index, "goals": []}
			progress = int(item["progress"])
			if progress < 0 or progress > 100:
				return {"ok": false, "error": "goal[%d].progress должен быть в диапазоне 0..100" % index, "goals": []}
		var status := "active"
		if item.has("status"):
			if typeof(item["status"]) != TYPE_STRING or not GOAL_STATUSES.has(String(item["status"])):
				return {"ok": false, "error": "goal[%d].status недопустим" % index, "goals": []}
			status = String(item["status"])
		if status == "completed" and progress != 100:
			return {"ok": false, "error": "goal[%d]: завершённая цель должна иметь progress 100" % index, "goals": []}
		var trigger := ""
		if item.has("trigger"):
			if typeof(item["trigger"]) != TYPE_STRING:
				return {"ok": false, "error": "goal[%d].trigger должен быть строкой" % index, "goals": []}
			trigger = String(item["trigger"]).strip_edges()
			if not trigger.is_empty() and not GOAL_TRIGGERS.has(trigger):
				return {"ok": false, "error": "goal[%d].trigger недопустим: %s" % [index, trigger], "goals": []}
		var progress_per_trigger := 0
		if item.has("progress_per_trigger"):
			if not _is_integral_number(item["progress_per_trigger"]):
				return {"ok": false, "error": "goal[%d].progress_per_trigger должен быть целым числом" % index, "goals": []}
			progress_per_trigger = int(item["progress_per_trigger"])
		if trigger.is_empty():
			if progress_per_trigger != 0:
				return {"ok": false, "error": "goal[%d].progress_per_trigger допустим только вместе с trigger" % index, "goals": []}
		elif progress_per_trigger < 1 or progress_per_trigger > 100:
			return {"ok": false, "error": "goal[%d].progress_per_trigger должен быть в диапазоне 1..100" % index, "goals": []}
		result.append({
			"id": goal_id,
			"title": String(item["title"]).strip_edges(),
			"description": description,
			"progress": progress,
			"status": status,
			"trigger": trigger,
			"progress_per_trigger": progress_per_trigger
		})
	return {"ok": true, "error": "", "goals": result}

func _validate_memories(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return {"ok": false, "error": "memories должен быть массивом", "memories": []}
	var source: Array = raw
	if source.size() > MAX_MEMORIES:
		return {"ok": false, "error": "memories содержит больше %d записей" % MAX_MEMORIES, "memories": []}
	var result: Array = []
	for index in range(source.size()):
		if typeof(source[index]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "memory[%d] должен быть объектом" % index, "memories": []}
		var item: Dictionary = source[index]
		if item.has("type") and typeof(item["type"]) == TYPE_STRING and not MEMORY_TYPES.has(String(item["type"])):
			return {"ok": false, "error": "memory[%d].type недопустим" % index, "memories": []}
		for key in item.keys():
			if not MEMORY_KEYS.has(key):
				return {"ok": false, "error": "неизвестное поле memory[%d]: %s" % [index, String(key)], "memories": []}
		if not item.has("type") or typeof(item["type"]) != TYPE_STRING or not MEMORY_TYPES.has(String(item["type"])):
			return {"ok": false, "error": "memory[%d].type недопустим" % index, "memories": []}
		if not item.has("game_time") or not _is_integral_number(item["game_time"]) or int(item["game_time"]) < 0:
			return {"ok": false, "error": "memory[%d].game_time должен быть неотрицательным целым" % index, "memories": []}
		if not item.has("valence") or not _is_integral_number(item["valence"]) or int(item["valence"]) < -100 or int(item["valence"]) > 100:
			return {"ok": false, "error": "memory[%d].valence должен быть в диапазоне -100..100" % index, "memories": []}
		if not item.has("importance") or not _is_integral_number(item["importance"]) or int(item["importance"]) < 0 or int(item["importance"]) > 100:
			return {"ok": false, "error": "memory[%d].importance должен быть в диапазоне 0..100" % index, "memories": []}
		var participants: Array[String] = []
		if item.has("participants"):
			var participants_result := _validate_string_list(item["participants"], "memory[%d].participants" % index)
			if not bool(participants_result["ok"]):
				return {"ok": false, "error": String(participants_result["error"]), "memories": []}
			var participants_list: Array = participants_result["list"]
			for participant in participants_list:
				participants.append(String(participant))
		var context := ""
		if item.has("context"):
			if typeof(item["context"]) != TYPE_STRING:
				return {"ok": false, "error": "memory[%d].context должен быть строкой" % index, "memories": []}
			context = String(item["context"]).strip_edges()
		result.append({
			"type": String(item["type"]),
			"participants": participants,
			"game_time": int(item["game_time"]),
			"valence": int(item["valence"]),
			"importance": int(item["importance"]),
			"context": context
		})
	return {"ok": true, "error": "", "memories": result}

func _validate_relationships(raw: Variant, source_id: String) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "relationships должен быть объектом", "relationships": {}}
	var source: Dictionary = raw
	if source.size() > MAX_RELATIONSHIPS:
		return {"ok": false, "error": "relationships содержит больше %d связей" % MAX_RELATIONSHIPS, "relationships": {}}
	var result := {}
	for other_id_value in source.keys():
		if typeof(other_id_value) != TYPE_STRING or String(other_id_value).strip_edges().is_empty():
			return {"ok": false, "error": "ключ relationships должен быть непустой строкой", "relationships": {}}
		var other_id := String(other_id_value).strip_edges()
		if not source_id.is_empty() and other_id == source_id:
			return {"ok": false, "error": "герой не может иметь связь с самим собой", "relationships": {}}
		if typeof(source[other_id_value]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "relationships.%s должен быть объектом" % other_id, "relationships": {}}
		var scores := _default_score_map(RELATIONSHIP_KEYS, 0)
		var score_error := _validate_score_map(source[other_id_value], RELATIONSHIP_KEYS, scores, "relationships.%s" % other_id)
		if not score_error.is_empty():
			return {"ok": false, "error": score_error, "relationships": {}}
		result[other_id] = scores
	return {"ok": true, "error": "", "relationships": result}

func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false

func _default_score_map(keys: Array, default_value: int) -> Dictionary:
	var result := {}
	for key in keys:
		result[key] = default_value
	return result

func _default_state_map() -> Dictionary:
	var result := {}
	for key in STATE_KEYS:
		result[key] = int(DEFAULT_STATE[key])
	return result

func _invalid(message: String) -> Dictionary:
	return {"ok": false, "error": message, "life": {}}
