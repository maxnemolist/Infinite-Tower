extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

var _passed := 0
var _failed := 0
var _model = CharacterLifeModel.new()

func _init() -> void:
	_run_tests()
	print("\nCharacterLifeModel tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_default_life_is_fresh()
	_test_missing_life_migrates_to_defaults()
	_test_valid_partial_life_is_normalized()
	_test_ensure_life_fallbacks()
	_test_neutral_placeholder()
	_test_invalid_cases()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_default_life_is_fresh() -> void:
	var first: Dictionary = _model.default_life()
	_check(first.has("personality") and first.has("state") and first.has("goals") and first.has("memories") and first.has("relationships"), "default: top-level keys")
	var personality: Dictionary = first["personality"]
	var traits: Dictionary = personality["traits"]
	var values: Dictionary = personality["values"]
	var state: Dictionary = first["state"]
	_check(traits.size() == CharacterLifeModel.TRAIT_KEYS.size(), "default: all traits present")
	_check(values.size() == CharacterLifeModel.VALUE_KEYS.size(), "default: all values present")
	_check(state.size() == CharacterLifeModel.STATE_KEYS.size(), "default: all state keys present")
	for key in CharacterLifeModel.TRAIT_KEYS:
		_check(int(traits.get(key, -1)) == 50, "default: trait %s is 50" % key)
	for key in CharacterLifeModel.STATE_KEYS:
		_check(int(state.get(key, -1)) == int(CharacterLifeModel.DEFAULT_STATE[key]), "default: state %s" % key)
	_check((first["goals"] as Array).is_empty(), "default: goals empty")
	_check((first["memories"] as Array).is_empty(), "default: memories empty")
	_check((first["relationships"] as Dictionary).is_empty(), "default: relationships empty")
	traits["courage"] = 1
	state["mood"] = 1
	var second: Dictionary = _model.default_life()
	_check(int(second["personality"]["traits"]["courage"]) == 50, "default: fresh traits per call")
	_check(int(second["state"]["mood"]) == 50, "default: fresh state per call")

func _test_missing_life_migrates_to_defaults() -> void:
	var result: Dictionary = _model.validate(null, "h001")
	_check(bool(result["ok"]), "missing: accepted")
	var life: Dictionary = result["life"]
	_check(int(life["personality"]["traits"]["courage"]) == 50, "missing: default trait")
	_check(int(life["state"]["mood"]) == 50, "missing: default state")

func _test_valid_partial_life_is_normalized() -> void:
	var raw := {
		"personality": {
			"traits": {"courage": 80.0},
			"values": {"loyalty": 70},
			"bio": "  Тестовая история  ",
			"strengths": ["  Смелость  "],
			"weaknesses": ["Гордыня"],
			"preferences": ["Бой"]
		},
		"state": {"stress": 30},
		"goals": [
			{"id": "g1", "title": " Стать сильнее ", "description": " Тренироваться ", "progress": 25.0, "status": "active"}
		],
		"memories": [
			{"type": "victory", "participants": [" h001 ", "h002"], "game_time": 4.0, "valence": 40, "importance": 30, "context": " test "}
		],
		"relationships": {"h002": {"trust": 70.0}}
	}
	var result: Dictionary = _model.validate(raw, "h001")
	_check(bool(result["ok"]), "valid partial: accepted")
	if not bool(result["ok"]):
		return
	var life: Dictionary = result["life"]
	var personality: Dictionary = life["personality"]
	_check(int(personality["traits"]["courage"]) == 80, "valid partial: provided trait")
	_check(int(personality["traits"]["caution"]) == 50, "valid partial: missing trait default")
	_check(int(personality["values"]["loyalty"]) == 70, "valid partial: provided value")
	_check(String(personality["bio"]) == "Тестовая история", "valid partial: bio trimmed")
	var strengths: Array = personality["strengths"]
	_check(strengths.size() == 1 and String(strengths[0]) == "Смелость", "valid partial: strengths trimmed")
	_check(int(life["state"]["stress"]) == 30, "valid partial: provided state")
	_check(int(life["state"]["mood"]) == 50, "valid partial: missing state default")
	var goals: Array = life["goals"]
	_check(goals.size() == 1, "valid partial: one goal")
	if goals.size() == 1:
		var goal: Dictionary = goals[0]
		_check(String(goal["id"]) == "g1" and String(goal["title"]) == "Стать сильнее", "valid partial: goal trimmed")
		_check(int(goal["progress"]) == 25 and String(goal["status"]) == "active", "valid partial: goal progress/status")
		_check(String(goal["trigger"]) == "" and int(goal["progress_per_trigger"]) == 0, "valid partial: goal default trigger")
	var memories: Array = life["memories"]
	_check(memories.size() == 1, "valid partial: one memory")
	if memories.size() == 1:
		var memory: Dictionary = memories[0]
		_check(typeof(memory["game_time"]) == TYPE_INT and int(memory["game_time"]) == 4, "valid partial: memory int")
		var participants: Array = memory["participants"]
		_check(participants.size() == 2 and String(participants[0]) == "h001", "valid partial: memory participants trimmed")
	var relationships: Dictionary = life["relationships"]
	_check(relationships.has("h002"), "valid partial: relationship present")
	if relationships.has("h002"):
		var rel: Dictionary = relationships["h002"]
		_check(int(rel["trust"]) == 70 and int(rel["respect"]) == 0, "valid partial: relationship default dimensions")

func _test_ensure_life_fallbacks() -> void:
	var hero := {"id": "h001", "name": "Тест"}
	var life: Dictionary = _model.ensure_life(hero)
	_check(hero.has("life") and int(life["state"]["mood"]) == 50, "ensure: adds default life")
	var invalid_hero := {"id": "h001", "life": {"state": {"mood": 999}}}
	var fallback: Dictionary = _model.ensure_life(invalid_hero)
	_check(int(fallback["state"]["mood"]) == 50, "ensure: invalid life replaced with default")
	var valid_life: Dictionary = _model.default_life()
	valid_life["state"]["mood"] = 77
	var valid_hero := {"id": "h001", "life": valid_life}
	var kept: Dictionary = _model.ensure_life(valid_hero)
	_check(int(kept["state"]["mood"]) == 77, "ensure: valid life preserved")

func _test_neutral_placeholder() -> void:
	var model = CharacterLifeModel.new()
	var default_life: Dictionary = model.default_life()
	_check(model.is_neutral_placeholder(default_life), "placeholder: default life is neutral")
	_check(not model.is_neutral_placeholder(null), "placeholder: null is not neutral")
	_check(not model.is_neutral_placeholder("life"), "placeholder: string is not neutral")
	var changed_trait: Dictionary = default_life.duplicate(true)
	changed_trait["personality"]["traits"]["courage"] = 60
	_check(not model.is_neutral_placeholder(changed_trait), "placeholder: changed trait is not neutral")
	var changed_value: Dictionary = default_life.duplicate(true)
	changed_value["personality"]["values"]["loyalty"] = 70
	_check(not model.is_neutral_placeholder(changed_value), "placeholder: changed value is not neutral")
	var with_bio: Dictionary = default_life.duplicate(true)
	with_bio["personality"]["bio"] = "История"
	_check(not model.is_neutral_placeholder(with_bio), "placeholder: non-empty bio is not neutral")
	for field in ["strengths", "weaknesses", "preferences"]:
		var with_list: Dictionary = default_life.duplicate(true)
		with_list["personality"][field] = ["Пункт"]
		_check(not model.is_neutral_placeholder(with_list), "placeholder: non-empty %s is not neutral" % field)
	var non_array_list: Dictionary = default_life.duplicate(true)
	non_array_list["personality"]["strengths"] = "не массив"
	_check(not model.is_neutral_placeholder(non_array_list), "placeholder: non-array list is not neutral")
	var with_goal: Dictionary = default_life.duplicate(true)
	with_goal["goals"] = [{"id": "g", "title": "Цель"}]
	_check(not model.is_neutral_placeholder(with_goal), "placeholder: goal is not neutral")
	var with_memory: Dictionary = default_life.duplicate(true)
	with_memory["state"]["mood"] = 30
	with_memory["memories"] = [{"type": "victory", "participants": [], "game_time": 1, "valence": 10, "importance": 10, "context": "legacy"}]
	_check(model.is_neutral_placeholder(with_memory), "placeholder: state/memories do not affect neutrality")

func _test_invalid_cases() -> void:
	var cases: Array[Dictionary] = []
	cases.append({"name": "not object", "life": []})
	cases.append({"name": "unknown top key", "life": {"unknown": {}}})
	cases.append({"name": "personality not object", "life": {"personality": []}})
	cases.append({"name": "unknown personality key", "life": {"personality": {"unknown": 1}}})
	cases.append({"name": "traits not object", "life": {"personality": {"traits": []}}})
	cases.append({"name": "unknown trait", "life": {"personality": {"traits": {"luck": 50}}}})
	cases.append({"name": "trait string", "life": {"personality": {"traits": {"courage": "80"}}}})
	cases.append({"name": "trait above 100", "life": {"personality": {"traits": {"courage": 101}}}})
	cases.append({"name": "trait below 0", "life": {"personality": {"traits": {"courage": -1}}}})
	cases.append({"name": "fractional trait", "life": {"personality": {"traits": {"courage": 50.5}}}})
	cases.append({"name": "bio not string", "life": {"personality": {"bio": 5}}})
	cases.append({"name": "strengths not array", "life": {"personality": {"strengths": "Смелость"}}})
	cases.append({"name": "blank strength", "life": {"personality": {"strengths": ["  "]}}})
	var many: Array = []
	for i in range(9):
		many.append("x")
	cases.append({"name": "too many strengths", "life": {"personality": {"strengths": many}}})
	cases.append({"name": "state not object", "life": {"state": []}})
	cases.append({"name": "unknown state", "life": {"state": {"anger": 50}}})
	cases.append({"name": "state above 100", "life": {"state": {"mood": 101}}})
	cases.append({"name": "state string", "life": {"state": {"mood": "50"}}})
	cases.append({"name": "goals not array", "life": {"goals": {}}})
	var many_goals: Array = []
	for i in range(6):
		many_goals.append({"id": "g%d" % i, "title": "Goal"})
	cases.append({"name": "too many goals", "life": {"goals": many_goals}})
	cases.append({"name": "goal not object", "life": {"goals": ["g1"]}})
	cases.append({"name": "goal unknown key", "life": {"goals": [{"id": "g1", "title": "x", "unknown": 1}]}})
	cases.append({"name": "goal missing title", "life": {"goals": [{"id": "g1"}]}})
	cases.append({"name": "goal blank id", "life": {"goals": [{"id": " ", "title": "x"}]}})
	cases.append({"name": "goal duplicate id", "life": {"goals": [{"id": "g1", "title": "a"}, {"id": "g1", "title": "b"}]}})
	cases.append({"name": "goal progress out of range", "life": {"goals": [{"id": "g1", "title": "x", "progress": 101}]}})
	cases.append({"name": "goal bad status", "life": {"goals": [{"id": "g1", "title": "x", "status": "paused"}]}})
	cases.append({"name": "goal description not string", "life": {"goals": [{"id": "g1", "title": "x", "description": 5}]}})
	cases.append({"name": "goal bad trigger", "life": {"goals": [{"id": "g1", "title": "x", "trigger": "unknown_event", "progress_per_trigger": 10}]}})
	cases.append({"name": "goal trigger not string", "life": {"goals": [{"id": "g1", "title": "x", "trigger": 5, "progress_per_trigger": 10}]}})
	cases.append({"name": "goal progress_per_trigger without trigger", "life": {"goals": [{"id": "g1", "title": "x", "progress_per_trigger": 10}]}})
	cases.append({"name": "goal trigger without progress step", "life": {"goals": [{"id": "g1", "title": "x", "trigger": "battle_victory"}]}})
	cases.append({"name": "goal progress step zero", "life": {"goals": [{"id": "g1", "title": "x", "trigger": "battle_victory", "progress_per_trigger": 0}]}})
	cases.append({"name": "goal progress step above 100", "life": {"goals": [{"id": "g1", "title": "x", "trigger": "battle_victory", "progress_per_trigger": 101}]}})
	cases.append({"name": "goal progress step not int", "life": {"goals": [{"id": "g1", "title": "x", "trigger": "battle_victory", "progress_per_trigger": "20"}]}})
	cases.append({"name": "completed goal progress below 100", "life": {"goals": [{"id": "g1", "title": "x", "status": "completed", "progress": 50}]}})
	cases.append({"name": "memories not array", "life": {"memories": {}}})
	var many_memories: Array = []
	for i in range(21):
		many_memories.append({"type": "victory", "game_time": i, "valence": 10, "importance": 10})
	cases.append({"name": "too many memories", "life": {"memories": many_memories}})
	var valid_memory := {"type": "victory", "game_time": 1, "valence": 10, "importance": 10}
	var bad_memory_type := valid_memory.duplicate(true)
	bad_memory_type["type"] = "unknown"
	cases.append({"name": "bad memory type", "life": {"memories": [bad_memory_type]}})
	var bad_memory_time := valid_memory.duplicate(true)
	bad_memory_time["game_time"] = -1
	cases.append({"name": "negative memory time", "life": {"memories": [bad_memory_time]}})
	var bad_memory_valence := valid_memory.duplicate(true)
	bad_memory_valence["valence"] = 101
	cases.append({"name": "memory valence out of range", "life": {"memories": [bad_memory_valence]}})
	var bad_memory_importance := valid_memory.duplicate(true)
	bad_memory_importance["importance"] = 101
	cases.append({"name": "memory importance out of range", "life": {"memories": [bad_memory_importance]}})
	var bad_memory_key := valid_memory.duplicate(true)
	bad_memory_key["extra"] = 1
	cases.append({"name": "memory unknown key", "life": {"memories": [bad_memory_key]}})
	var bad_memory_participants := valid_memory.duplicate(true)
	bad_memory_participants["participants"] = [5]
	cases.append({"name": "memory bad participants", "life": {"memories": [bad_memory_participants]}})
	cases.append({"name": "relationships not object", "life": {"relationships": []}})
	cases.append({"name": "relationship self", "life": {"relationships": {"h001": {"trust": 50}}}})
	cases.append({"name": "relationship bad key", "life": {"relationships": {"": {"trust": 50}}}})
	cases.append({"name": "relationship not object", "life": {"relationships": {"h002": []}}})
	cases.append({"name": "relationship unknown dimension", "life": {"relationships": {"h002": {"love": 50}}}})
	cases.append({"name": "relationship out of range", "life": {"relationships": {"h002": {"trust": 101}}}})
	var many_relationships := {}
	for i in range(9):
		many_relationships["h%03d" % (i + 1)] = {"trust": 10}
	cases.append({"name": "too many relationships", "life": {"relationships": many_relationships}})
	for test_case in cases:
		var result: Dictionary = _model.validate(test_case["life"], "h001")
		var case_name := String(test_case["name"])
		_check(not bool(result["ok"]), "invalid (%s): rejected" % case_name)
		_check(not String(result["error"]).is_empty(), "invalid (%s): error message" % case_name)
