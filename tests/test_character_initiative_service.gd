extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterInitiativeService = preload("res://scripts/domain/character/character_initiative_service.gd")

var _passed := 0
var _failed := 0
var _model = CharacterLifeModel.new()
var _service = CharacterInitiativeService.new()

func _init() -> void:
	_run_tests()
	print("\nCharacterInitiativeService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_no_options()
	_test_exhausted_hero_chooses_rest()
	_test_active_goal_drives_initiative()
	_test_goal_bonus_is_capped()
	_test_study_affinity()
	_test_social_affinity()
	_test_deterministic_and_pure()
	_test_unknown_option_type_and_legacy_hero()
	_test_invalid_options_rejected()
	_test_inactive_goals_ignored()
	_test_goal_id_prefers_highest_progress()
	_test_training_goal_matches_training_option()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _make_hero(traits_override: Dictionary = {}, values_override: Dictionary = {}, state_override: Dictionary = {}, goals: Array = []) -> Dictionary:
	var life: Dictionary = _model.default_life()
	for key in traits_override.keys():
		life["personality"]["traits"][key] = int(traits_override[key])
	for key in values_override.keys():
		life["personality"]["values"][key] = int(values_override[key])
	for key in state_override.keys():
		life["state"][key] = int(state_override[key])
	life["goals"] = goals.duplicate(true)
	return {"id": "h001", "name": "Тест", "life": life}

func _options() -> Array[Dictionary]:
	return [
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "opt_train", "type": "training", "label": "Тренироваться"},
		{"id": "opt_study", "type": "study", "label": "Учиться"},
		{"id": "opt_social", "type": "social", "label": "Общаться"},
		{"id": "opt_explore", "type": "explore", "label": "Исследовать"}
	]

func _test_no_options() -> void:
	var hero := _make_hero()
	var result: Dictionary = _service.choose_initiative(hero, [])
	_check(String(result["action_id"]) == "", "no options: empty action id")
	_check(String(result["reason"]) == "no_options", "no options: reason")

func _test_exhausted_hero_chooses_rest() -> void:
	var hero := _make_hero({}, {}, {"fatigue": 80, "stress": 60, "mood": 30, "confidence": 30})
	var result: Dictionary = _service.choose_initiative(hero, _options())
	_check(String(result["action_id"]) == "opt_rest", "rest: exhausted hero chooses rest")
	_check(String(result["type"]) == "rest", "rest: selected type")
	_check(String(result["reason"]) == "needs_rest", "rest: reason")
	_check(not String(result.get("explanation", "")).is_empty(), "rest: explanation present")
	var components: Dictionary = result["components"]
	_check(float(components.get("goal_bonus", -1.0)) == 0.0, "rest: no goal bonus")
	_check(is_equal_approx(float(result["score"]), 59.5), "rest: score formula")

func _test_active_goal_drives_initiative() -> void:
	var options: Array[Dictionary] = [
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var no_goal_hero := _make_hero()
	var baseline: Dictionary = _service.choose_initiative(no_goal_hero, options)
	_check(String(baseline["action_id"]) == "opt_study", "goal: healthy hero without goal prefers study")
	_check(String(baseline["reason"]) == "studies", "goal: baseline reason")
	var goal_hero := _make_hero({}, {}, {}, [
		{"id": "g_rest", "title": "Восстановить силы", "trigger": "rest", "progress_per_trigger": 25}
	])
	var driven: Dictionary = _service.choose_initiative(goal_hero, options)
	_check(String(driven["action_id"]) == "opt_rest", "goal: active rest goal changes choice to rest")
	_check(String(driven["reason"]) == "advances_goal", "goal: reason advances_goal")
	_check(String(driven["goal_id"]) == "g_rest", "goal: matching goal id reported")
	var components: Dictionary = driven["components"]
	_check(is_equal_approx(float(components.get("goal_bonus", 0.0)), 50.0), "goal: 50 bonus for one matching goal")
	_check(is_equal_approx(float(driven["score"]), 7.5 + 50.0), "goal: total includes type score")

func _test_goal_bonus_is_capped() -> void:
	var goal_hero := _make_hero({}, {}, {}, [
		{"id": "g1", "title": "Цель 1", "trigger": "rest", "progress_per_trigger": 10},
		{"id": "g2", "title": "Цель 2", "trigger": "rest", "progress_per_trigger": 10},
		{"id": "g3", "title": "Цель 3", "trigger": "rest", "progress_per_trigger": 10}
	])
	var options: Array[Dictionary] = [{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"}]
	var result: Dictionary = _service.choose_initiative(goal_hero, options)
	var components: Dictionary = result["components"]
	_check(is_equal_approx(float(components.get("goal_bonus", 0.0)), 100.0), "goal: bonus capped at 100")
	_check(String(result["goal_id"]) == "g1", "goal: first matching goal id on tie")

func _test_study_affinity() -> void:
	var hero := _make_hero(
		{"curiosity": 100, "patience": 100, "ambition": 100, "courage": 20, "discipline": 20, "independence": 50, "empathy": 10},
		{"mutual_aid": 10, "loyalty": 10},
		{"stress": 0, "fatigue": 0, "confidence": 20, "trust_in_commander": 0}
	)
	var options: Array[Dictionary] = [
		{"id": "opt_study", "type": "study", "label": "Учиться"},
		{"id": "opt_explore", "type": "explore", "label": "Исследовать"},
		{"id": "opt_social", "type": "social", "label": "Общаться"}
	]
	var result: Dictionary = _service.choose_initiative(hero, options)
	_check(String(result["action_id"]) == "opt_study", "study: curious hero chooses study")
	_check(String(result["reason"]) == "studies", "study: reason studies")

func _test_social_affinity() -> void:
	var hero := _make_hero(
		{"empathy": 100, "curiosity": 10, "patience": 10, "ambition": 10},
		{"mutual_aid": 100, "loyalty": 100},
		{"trust_in_commander": 100}
	)
	var options: Array[Dictionary] = [
		{"id": "opt_social", "type": "social", "label": "Общаться"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var result: Dictionary = _service.choose_initiative(hero, options)
	_check(String(result["action_id"]) == "opt_social", "social: empathetic hero chooses social")
	_check(String(result["reason"]) == "socializes", "social: reason socializes")
	_check(is_equal_approx(float(result["score"]), 55.0), "social: score formula")

func _test_deterministic_and_pure() -> void:
	var hero := _make_hero({"curiosity": 70}, {}, {"fatigue": 20, "stress": 25}, [
		{"id": "g", "title": "Цель", "trigger": "explore", "progress_per_trigger": 10}
	])
	var options := _options()
	var before := JSON.stringify({"hero": hero, "options": options})
	var first: Dictionary = _service.choose_initiative(hero, options)
	var second: Dictionary = _service.choose_initiative(hero, options)
	_check(JSON.stringify(first) == JSON.stringify(second), "determinism: same inputs same result")
	_check(before == JSON.stringify({"hero": hero, "options": options}), "purity: inputs not mutated")
	_check(String(first["action_id"]) == "opt_explore" and String(first["reason"]) == "advances_goal", "goal: explore goal drives initiative")

func _test_unknown_option_type_and_legacy_hero() -> void:
	var legacy := {"id": "legacy", "name": "Без личности"}
	var options: Array[Dictionary] = [
		{"id": "opt_unknown", "type": "unknown", "label": "Неизвестно"},
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"}
	]
	var result: Dictionary = _service.choose_initiative(legacy, options)
	_check(String(result["action_id"]) == "opt_rest", "legacy: default hero chooses positive-score option")
	_check(String(result["reason"]) == "needs_rest", "legacy: default rest reason")
	_check(not legacy.has("life"), "legacy: actor not mutated")
	var unknown_result: Dictionary = _service.choose_initiative(legacy, [{"id": "opt_unknown", "type": "unknown", "label": "Неизвестно"}])
	_check(String(unknown_result["action_id"]) == "", "unknown: invalid option rejected")
	_check(String(unknown_result["reason"]) == "no_valid_options", "unknown: no_valid_options reason")
	_check(is_equal_approx(float(unknown_result["score"]), 0.0), "unknown: zero score")
	_check(not String(unknown_result["explanation"]).is_empty(), "unknown: explanation present")

func _test_invalid_options_rejected() -> void:
	var goal_hero := _make_hero({}, {}, {}, [
		{"id": "g_event", "title": "Победная цель", "trigger": "battle_victory", "progress_per_trigger": 20}
	])
	var options: Array[Dictionary] = [
		{"id": "bad", "type": "battle_victory", "label": "Не активность"},
		{"id": "", "type": "study", "label": "Пустой id"},
		{"id": "bad_label", "type": "social", "label": 5},
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "dup", "type": "rest", "label": "Первая"},
		{"id": "dup", "type": "study", "label": "Дубликат id"}
	]
	var result: Dictionary = _service.choose_initiative(goal_hero, options)
	_check(String(result["action_id"]) == "opt_rest", "invalid: unknown type cannot win via event goal bonus")
	_check(String(result["reason"]) == "needs_rest", "invalid: valid option selected without goal bonus")
	_check(String(result["goal_id"]) == "", "invalid: event-goal ignored for activity option")
	var empty_id_only: Array[Dictionary] = [{"id": "  ", "type": "rest", "label": "Отдых"}]
	var rejected: Dictionary = _service.choose_initiative(goal_hero, empty_id_only)
	_check(String(rejected["reason"]) == "no_valid_options", "invalid: blank id rejected")
	var non_string_id: Array[Dictionary] = [{"id": 5, "type": "rest", "label": "Отдых"}]
	_check(String(_service.choose_initiative(goal_hero, non_string_id)["reason"]) == "no_valid_options", "invalid: non-string id rejected")

func _test_inactive_goals_ignored() -> void:
	var hero := _make_hero({}, {}, {}, [
		{"id": "g_done", "title": "Завершена", "progress": 100, "status": "completed", "trigger": "rest", "progress_per_trigger": 25},
		{"id": "g_failed", "title": "Провалена", "progress": 10, "status": "failed", "trigger": "rest", "progress_per_trigger": 25}
	])
	var options: Array[Dictionary] = [
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var result: Dictionary = _service.choose_initiative(hero, options)
	_check(String(result["action_id"]) == "opt_study", "inactive goals: completed/failed goals give no bonus")
	_check(String(result["reason"]) == "studies", "inactive goals: baseline reason")
	_check(String(result["goal_id"]) == "", "inactive goals: no goal id reported")

func _test_goal_id_prefers_highest_progress() -> void:
	var hero := _make_hero({}, {}, {}, [
		{"id": "g_low", "title": "Начата", "progress": 10, "status": "active", "trigger": "rest", "progress_per_trigger": 20},
		{"id": "g_high", "title": "Почти готова", "progress": 40, "status": "active", "trigger": "rest", "progress_per_trigger": 20}
	])
	var options: Array[Dictionary] = [{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"}]
	var result: Dictionary = _service.choose_initiative(hero, options)
	_check(String(result["action_id"]) == "opt_rest", "goal id: rest selected")
	_check(String(result["goal_id"]) == "g_high", "goal id: most progressed matching goal reported")
	_check(is_equal_approx(float(result["components"]["goal_bonus"]), 100.0), "goal id: two matching goals capped at 100")

func _test_training_goal_matches_training_option() -> void:
	var hero := _make_hero({}, {}, {}, [
		{"id": "g_training", "title": "Тренировки", "trigger": "training", "progress_per_trigger": 25}
	])
	var options: Array[Dictionary] = [
		{"id": "opt_train", "type": "training", "label": "Тренироваться"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var result: Dictionary = _service.choose_initiative(hero, options)
	_check(String(result["action_id"]) == "opt_train", "training goal: training option selected")
	_check(String(result["reason"]) == "advances_goal", "training goal: reason advances_goal")
	_check(String(result["goal_id"]) == "g_training", "training goal: goal id reported")
	var shared_goal_hero := _make_hero({}, {}, {}, [
		{"id": "g_shared", "title": "Групповые занятия", "trigger": "shared_training", "progress_per_trigger": 25}
	])
	var plain: Dictionary = _service.choose_initiative(shared_goal_hero, options)
	_check(String(plain["reason"]) == "trains" and String(plain["goal_id"]) == "", "training goal: shared_training trigger is not matched by solo training option")
