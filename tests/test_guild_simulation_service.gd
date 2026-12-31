extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")
const GuildSimulationService = preload("res://scripts/domain/guild/guild_simulation_service.gd")

var _passed := 0
var _failed := 0
var _model = CharacterLifeModel.new()
var _life_service = CharacterLifeService.new()
var _service = GuildSimulationService.new()

func _init() -> void:
	_run_tests()
	print("\nGuildSimulationService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_invalid_inputs()
	_test_exhausted_hero_rests()
	_test_activity_goals_progress()
	_test_cycles_and_goal_completion()
	_test_social_and_training_pairs()
	_test_deterministic_and_bounded()
	_test_invalid_activity_entries_skipped()
	_test_legacy_hero()
	_test_odd_social_group_and_lone_social()
	_test_max_cycles_allowed()
	_test_hero_id_validation()
	_test_activity_types_match_life_events()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _activities() -> Array[Dictionary]:
	return [
		{"id": "guild_rest", "type": "rest", "label": "Отдых"},
		{"id": "guild_training", "type": "training", "label": "Тренировка"},
		{"id": "guild_study", "type": "study", "label": "Учёба"},
		{"id": "guild_social", "type": "social", "label": "Общение"},
		{"id": "guild_explore", "type": "explore", "label": "Разведка"}
	]

func _make_hero(id: String, name: String, life_overrides: Dictionary = {}) -> Dictionary:
	var life: Dictionary = _model.default_life()
	if life_overrides.has("traits"):
		for key in (life_overrides["traits"] as Dictionary).keys():
			life["personality"]["traits"][key] = int(life_overrides["traits"][key])
	if life_overrides.has("values"):
		for key in (life_overrides["values"] as Dictionary).keys():
			life["personality"]["values"][key] = int(life_overrides["values"][key])
	if life_overrides.has("state"):
		for key in (life_overrides["state"] as Dictionary).keys():
			life["state"][key] = int(life_overrides["state"][key])
	if life_overrides.has("goals"):
		life["goals"] = (life_overrides["goals"] as Array).duplicate(true)
	return {"id": id, "name": name, "life": life}

func _test_invalid_inputs() -> void:
	var hero := _make_hero("h001", "Тест")
	var heroes: Array[Dictionary] = [hero]
	var before := JSON.stringify(hero)
	var no_heroes: Array[Dictionary] = []
	_check(not bool(_service.simulate(no_heroes, _activities())["ok"]), "invalid: no heroes rejected")
	_check(String(_service.simulate(no_heroes, _activities()).get("reason", "")) == "no_heroes", "invalid: no heroes reason")
	var empty_activities: Array[Dictionary] = []
	_check(String(_service.simulate(heroes, empty_activities)["reason"]) == "no_activities", "invalid: no activities rejected")
	_check(String(_service.simulate(heroes, _activities(), 0)["reason"]) == "invalid_cycles", "invalid: zero cycles rejected")
	_check(String(_service.simulate(heroes, _activities(), -2)["reason"]) == "invalid_cycles", "invalid: negative cycles rejected")
	_check(String(_service.simulate(heroes, _activities(), GuildSimulationService.MAX_CYCLES + 1)["reason"]) == "invalid_cycles", "invalid: too many cycles rejected")
	_check(String(_service.simulate(heroes, _activities(), 1, -1)["reason"]) == "invalid_game_time", "invalid: negative game time rejected")
	var bad_activities: Array[Dictionary] = [{"id": 5, "type": "rest", "label": "L"}]
	_check(String(_service.simulate(heroes, bad_activities, 1)["reason"]) == "no_valid_activities", "invalid: non-string activity fields rejected")
	_check(before == JSON.stringify(hero), "invalid: rejected calls do not mutate heroes")

func _test_exhausted_hero_rests() -> void:
	var hero := _make_hero("h001", "Уставший", {
		"state": {"fatigue": 80, "stress": 60, "mood": 30, "confidence": 30},
		"goals": [{"id": "g_rest", "title": "Отдохнуть", "trigger": "rest", "progress_per_trigger": 20}]
	})
	var heroes: Array[Dictionary] = [hero]
	var report: Dictionary = _service.simulate(heroes, _activities(), 1, 5)
	_check(bool(report["ok"]), "rest: simulation ok")
	_check(int(report["cycles"]) == 1, "rest: one cycle")
	_check(int(report["game_time"]) == 6, "rest: game time advanced")
	_check((report["events"] as Array).size() == 1, "rest: one event")
	var event: Dictionary = report["events"][0]
	_check(String(event["hero_id"]) == "h001" and String(event["type"]) == "rest", "rest: activity chosen")
	_check(String(event["reason"]) == "advances_goal", "rest: goal-driven reason")
	_check(String(event["goal_id"]) == "g_rest", "rest: goal id reported")
	_check(bool(event["applied"]), "rest: event applied")
	_check(int(report["goals_progressed"]) == 1 and int(report["goals_completed"]) == 0, "rest: goal progressed")
	_check(int((event["goals_progressed"] as Array)[0]["progress"]) == 20, "rest: goal at 20")
	var state: Dictionary = hero["life"]["state"]
	_check(int(state["fatigue"]) == 65 and int(state["stress"]) == 52 and int(state["mood"]) == 34, "rest: state effects applied")
	_check(int((report["initiative_counts"] as Dictionary).get("rest", 0)) == 1, "rest: initiative count")
	_check(int(event["game_time"]) == 6, "rest: event game time")

func _test_activity_goals_progress() -> void:
	var study_hero := _make_hero("h_study", "Учёный", {
		"traits": {"curiosity": 100, "patience": 100, "ambition": 100, "courage": 10},
		"goals": [{"id": "g_study", "title": "Учёба", "trigger": "study", "progress_per_trigger": 30}]
	})
	var explore_hero := _make_hero("h_explore", "Разведчик", {
		"traits": {"curiosity": 100, "courage": 100, "independence": 100},
		"goals": [{"id": "g_explore", "title": "Разведка", "trigger": "explore", "progress_per_trigger": 25}]
	})
	var train_hero := _make_hero("h_train", "Боец", {
		"traits": {"ambition": 100, "discipline": 100, "courage": 100, "curiosity": 0, "empathy": 0},
		"goals": [{"id": "g_training", "title": "Тренировка", "trigger": "training", "progress_per_trigger": 20}]
	})
	var heroes: Array[Dictionary] = [study_hero, explore_hero, train_hero]
	var report: Dictionary = _service.simulate(heroes, _activities(), 1)
	_check(bool(report["ok"]), "activity goals: ok")
	_check(int(report["goals_progressed"]) == 3, "activity goals: three goals progressed")
	var by_hero := {}
	for event in report["events"]:
		by_hero[String(event["hero_id"])] = event
	_check(String(by_hero["h_study"]["type"]) == "study", "activity goals: study hero studies")
	_check(String(by_hero["h_explore"]["type"]) == "explore", "activity goals: explorer explores")
	_check(String(by_hero["h_train"]["type"]) == "training", "activity goals: fighter trains")
	_check(int(by_hero["h_study"]["goals_progressed"][0]["progress"]) == 30, "activity goals: study progress 30")
	_check(int(by_hero["h_explore"]["goals_progressed"][0]["progress"]) == 25, "activity goals: explore progress 25")
	_check(int(by_hero["h_train"]["goals_progressed"][0]["progress"]) == 20, "activity goals: training progress 20")
	_check((by_hero["h_study"]["goals_progressed"] as Array)[0]["completed"] == false, "activity goals: not completed yet")
	_check(not bool(by_hero["h_study"]["memory_added"]), "activity goals: routine study adds no memory")

func _test_cycles_and_goal_completion() -> void:
	var hero := _make_hero("h_study", "Учёный", {
		"traits": {"curiosity": 100, "patience": 100, "ambition": 100},
		"goals": [{"id": "g_study", "title": "Учёба", "trigger": "study", "progress_per_trigger": 60}]
	})
	var heroes: Array[Dictionary] = [hero]
	var report: Dictionary = _service.simulate(heroes, _activities(), 2, 10)
	_check(bool(report["ok"]) and int(report["cycles"]) == 2, "cycles: two cycles executed")
	_check((report["events"] as Array).size() == 2, "cycles: two events")
	_check(int(report["game_time"]) == 12, "cycles: game time advanced by cycles")
	_check(int(report["goals_completed"]) == 1, "cycles: goal completed on second cycle")
	var second: Dictionary = report["events"][1]
	_check(int(second["cycle"]) == 2 and int(second["game_time"]) == 12, "cycles: second event time")
	_check(not bool(report["events"][0]["memory_added"]), "cycles: first routine event adds no memory")
	_check(bool(second["memory_added"]), "cycles: goal completion memory reported in memory_added")
	_check(bool((second["goals_progressed"] as Array)[0]["completed"]), "cycles: second entry marked completed")
	_check((second["goals_completed"] as Array) == ["g_study"], "cycles: completed goal id")
	var goal: Dictionary = hero["life"]["goals"][0]
	_check(String(goal["status"]) == "completed" and int(goal["progress"]) == 100, "cycles: goal status completed")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 1 and String(memories[0]["type"]) == "achievement", "cycles: goal completion memory")
	_check(String(memories[0]["context"]) == "goal_completed:g_study", "cycles: memory context")
	_check(int(memories[0]["game_time"]) == 12, "cycles: memory game time")
	var third_report: Dictionary = _service.simulate(heroes, _activities(), 1, 12)
	_check(int(third_report["goals_progressed"]) == 0, "cycles: completed goal no longer progresses")

func _test_social_and_training_pairs() -> void:
	var social_a := _make_hero("h_a", "Общительный А", {
		"traits": {"empathy": 100, "curiosity": 0, "patience": 0, "ambition": 0, "caution": 100},
		"values": {"mutual_aid": 100, "loyalty": 100},
		"state": {"trust_in_commander": 100, "fatigue": 0, "stress": 0}
	})
	var social_b := _make_hero("h_b", "Общительный Б", {
		"traits": {"empathy": 100, "curiosity": 0, "patience": 0, "ambition": 0, "caution": 100},
		"values": {"mutual_aid": 100, "loyalty": 100},
		"state": {"trust_in_commander": 100, "fatigue": 0, "stress": 0}
	})
	var train_a := _make_hero("h_c", "Боец А", {
		"traits": {"ambition": 100, "discipline": 100, "courage": 100, "curiosity": 0, "empathy": 0},
		"values": {"mutual_aid": 0, "loyalty": 0},
		"state": {"trust_in_commander": 0}
	})
	var train_b := _make_hero("h_d", "Боец Б", {
		"traits": {"ambition": 100, "discipline": 100, "courage": 100, "curiosity": 0, "empathy": 0},
		"values": {"mutual_aid": 0, "loyalty": 0},
		"state": {"trust_in_commander": 0}
	})
	var heroes: Array[Dictionary] = [social_a, social_b, train_a, train_b]
	var report: Dictionary = _service.simulate(heroes, _activities(), 1)
	_check(bool(report["ok"]), "pairs: ok")
	var events: Array = report["events"]
	_check(events.size() == 4, "pairs: four events")
	var by_hero := {}
	for event in events:
		by_hero[String(event["hero_id"])] = event
	_check(String(by_hero["h_a"]["type"]) == "social" and String(by_hero["h_b"]["type"]) == "social", "pairs: social heroes socialize")
	_check(String(by_hero["h_a"]["partner_id"]) == "h_b" and String(by_hero["h_b"]["partner_id"]) == "h_a", "pairs: social partners paired")
	_check(bool(by_hero["h_a"]["relationship_applied"]) and bool(by_hero["h_b"]["relationship_applied"]), "pairs: social relationship applied")
	_check(int(social_a["life"]["relationships"]["h_b"]["trust"]) == 2, "pairs: social trust +2")
	_check(int(social_a["life"]["relationships"]["h_b"]["affection"]) == 1, "pairs: social affection +1")
	_check(int(social_a["life"]["relationships"]["h_b"]["gratitude"]) == 1, "pairs: social gratitude +1")
	_check(int(social_b["life"]["relationships"]["h_a"]["trust"]) == 2, "pairs: relationship is bidirectional")
	_check(int(social_a["life"]["state"]["mood"]) == 53 and int(social_a["life"]["state"]["stress"]) == 0, "pairs: social state effects")
	_check(String(by_hero["h_c"]["type"]) == "training" and String(by_hero["h_d"]["type"]) == "training", "pairs: fighters train")
	_check(String(by_hero["h_c"]["partner_id"]) == "h_d" and String(by_hero["h_d"]["partner_id"]) == "h_c", "pairs: training partners paired")
	_check(int(train_a["life"]["relationships"]["h_d"]["trust"]) == 2, "pairs: training trust +2")
	_check(int(train_a["life"]["relationships"]["h_d"]["respect"]) == 1, "pairs: training respect +1")
	_check(int(train_a["life"]["state"]["fatigue"]) == 4 and int(train_a["life"]["state"]["confidence"]) == 52, "pairs: training state effects")
	_check(not bool(by_hero["h_a"]["memory_added"]), "pairs: routine social adds no memory")

func _test_deterministic_and_bounded() -> void:
	var source := _make_hero("h001", "Тест", {
		"traits": {"curiosity": 70, "empathy": 60},
		"goals": [{"id": "g", "title": "Цель", "trigger": "explore", "progress_per_trigger": 20}]
	})
	var first_heroes: Array[Dictionary] = [source.duplicate(true)]
	var second_heroes: Array[Dictionary] = [source.duplicate(true)]
	var first: Dictionary = _service.simulate(first_heroes, _activities(), 3, 0)
	var second: Dictionary = _service.simulate(second_heroes, _activities(), 3, 0)
	_check(JSON.stringify(first) == JSON.stringify(second), "determinism: same input same report")
	_check(JSON.stringify(first_heroes) == JSON.stringify(second_heroes), "determinism: same resulting heroes")
	_check(JSON.stringify(first_heroes) != JSON.stringify([source]), "bounded: simulation mutates hero life via events")
	_check(int(first["game_time"]) == 3, "bounded: game time equals cycles")
	_check((first["events"] as Array).size() == 3, "bounded: one event per cycle")
	var fighter := _make_hero("h_fighter", "Боец")
	fighter["hp"] = 90
	fighter["max_hp"] = 100
	fighter["attack"] = 22
	fighter["defense"] = 8
	fighter["alive"] = true
	var fighter_heroes: Array[Dictionary] = [fighter]
	var report: Dictionary = _service.simulate(fighter_heroes, _activities(), 1)
	_check(bool(report["ok"]), "bounded: simulation ok")
	_check(not report.has("floor") and not report.has("gold") and not report.has("battle"), "bounded: report has no world/battle state")
	_check(int(fighter["hp"]) == 90 and int(fighter["max_hp"]) == 100 and int(fighter["attack"]) == 22 and int(fighter["defense"]) == 8 and bool(fighter["alive"]), "bounded: battle fields untouched")

func _test_invalid_activity_entries_skipped() -> void:
	var hero := _make_hero("h001", "Тест")
	var heroes: Array[Dictionary] = [hero]
	var mixed_activities: Array[Dictionary] = [
		{"id": "bad_type", "type": "battle_victory", "label": "Не активность"},
		{"id": "bad_id", "type": "rest", "label": "L"}
	]
	# "bad_id" is a valid option id, so this call still succeeds and chooses rest.
	var report: Dictionary = _service.simulate(heroes, mixed_activities, 1)
	_check(bool(report["ok"]), "invalid activities: valid entry still works")
	_check(int(report["skipped"]) == 0 and (report["events"] as Array).size() == 1, "invalid activities: one event")
	var all_invalid: Array[Dictionary] = [{"id": "", "type": "rest", "label": "L"}]
	var before := JSON.stringify(hero)
	var failed_report: Dictionary = _service.simulate(heroes, all_invalid, 1)
	_check(not bool(failed_report["ok"]) and String(failed_report["reason"]) == "no_valid_activities", "invalid activities: all-invalid rejected")
	_check((failed_report["events"] as Array).is_empty(), "invalid activities: no events on rejection")
	_check(before == JSON.stringify(hero), "invalid activities: rejection does not mutate hero")

func _test_legacy_hero() -> void:
	var legacy := {"id": "legacy", "name": "Без личности"}
	var heroes: Array[Dictionary] = [legacy]
	var report: Dictionary = _service.simulate(heroes, _activities(), 1)
	_check(bool(report["ok"]), "legacy: simulation ok")
	_check((report["events"] as Array).size() == 1, "legacy: one event")
	_check(bool((report["events"] as Array)[0]["applied"]), "legacy: event applied with default life")
	_check(legacy.has("life") and (legacy["life"]["state"] as Dictionary).size() == 7, "legacy: default life attached on successful event")

func _social_hero(id: String) -> Dictionary:
	return _make_hero(id, "Общительный " + id, {
		"traits": {"empathy": 100, "curiosity": 0, "patience": 0, "ambition": 0},
		"values": {"mutual_aid": 100, "loyalty": 100},
		"state": {"trust_in_commander": 100, "fatigue": 0, "stress": 0}
	})

func _test_odd_social_group_and_lone_social() -> void:
	var a := _social_hero("h_a")
	var b := _social_hero("h_b")
	var c := _social_hero("h_c")
	var group: Array[Dictionary] = [a, b, c]
	var report: Dictionary = _service.simulate(group, _activities(), 1)
	_check(bool(report["ok"]), "odd group: ok")
	var by_hero := {}
	for event in report["events"]:
		by_hero[String(event["hero_id"])] = event
	_check(String(by_hero["h_a"]["partner_id"]) == "h_b" and String(by_hero["h_b"]["partner_id"]) == "h_a", "odd group: first two paired")
	_check(String(by_hero["h_c"]["partner_id"]) == "" and not bool(by_hero["h_c"]["relationship_applied"]), "odd group: third hero has no partner")
	_check((c["life"]["relationships"] as Dictionary).is_empty(), "odd group: third hero has no relationships")
	_check(int(a["life"]["relationships"]["h_b"]["trust"]) == 2, "odd group: pair relationship applied once")
	var lone := _social_hero("h_lone")
	var lone_group: Array[Dictionary] = [lone]
	var lone_report: Dictionary = _service.simulate(lone_group, _activities(), 1)
	var lone_event: Dictionary = lone_report["events"][0]
	_check(String(lone_event["type"]) == "social", "lone social: activity chosen")
	_check(String(lone_event["partner_id"]) == "" and not bool(lone_event["relationship_applied"]), "lone social: no partner or relationship")
	_check((lone["life"]["relationships"] as Dictionary).is_empty(), "lone social: no relationship entries")

func _test_max_cycles_allowed() -> void:
	var hero := _make_hero("h001", "Тест")
	var heroes: Array[Dictionary] = [hero]
	var report: Dictionary = _service.simulate(heroes, _activities(), GuildSimulationService.MAX_CYCLES)
	_check(bool(report["ok"]) and int(report["cycles"]) == GuildSimulationService.MAX_CYCLES, "max cycles: accepted")
	_check((report["events"] as Array).size() == GuildSimulationService.MAX_CYCLES, "max cycles: one event per cycle")
	_check(int(report["game_time"]) == GuildSimulationService.MAX_CYCLES, "max cycles: game time equals cycles")

func _test_hero_id_validation() -> void:
	var missing_id := _make_hero("", "Без id")
	var heroes_missing: Array[Dictionary] = [missing_id]
	var before_missing := JSON.stringify(missing_id)
	_check(String(_service.simulate(heroes_missing, _activities(), 1)["reason"]) == "invalid_heroes", "hero ids: empty id rejected")
	_check(before_missing == JSON.stringify(missing_id), "hero ids: rejection does not mutate hero")
	var dup_a := _make_hero("dup", "Первый")
	var dup_b := _make_hero("dup", "Второй")
	var heroes_dup: Array[Dictionary] = [dup_a, dup_b]
	var before_dup := JSON.stringify(heroes_dup)
	_check(String(_service.simulate(heroes_dup, _activities(), 1)["reason"]) == "invalid_heroes", "hero ids: duplicate ids rejected")
	_check(before_dup == JSON.stringify(heroes_dup), "hero ids: duplicate rejection does not mutate heroes")
	var non_string := {"id": 5, "name": "Числовой id"}
	var heroes_non_string: Array[Dictionary] = [non_string]
	_check(String(_service.simulate(heroes_non_string, _activities(), 1)["reason"]) == "invalid_heroes", "hero ids: non-string id rejected")

func _test_activity_types_match_life_events() -> void:
	for activity_type in CharacterLifeModel.ACTIVITY_TYPES:
		var hero := _make_hero("h_" + activity_type, "Тест " + activity_type)
		var result: Dictionary = _life_service.apply_event(hero, {"type": activity_type})
		_check(bool(result["applied"]), "activity contract: %s event is supported by CharacterLifeService" % activity_type)
