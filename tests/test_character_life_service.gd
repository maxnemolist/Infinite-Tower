extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const CharacterLifeService = preload("res://scripts/domain/character/character_life_service.gd")

var _passed := 0
var _failed := 0
var _model = CharacterLifeModel.new()
var _service = CharacterLifeService.new()

func _init() -> void:
	_run_tests()
	print("\nCharacterLifeService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_unknown_event()
	_test_event_id_idempotency()
	_test_battle_victory()
	_test_battle_defeat_and_clamping()
	_test_commander_events()
	_test_rest()
	_test_shared_training_and_asymmetry()
	_test_update_relationship_rules()
	_test_adjust_trait()
	_test_memory_limit_and_pruning()
	_test_goal_progress_from_events()
	_test_goal_completion()
	_test_manual_goal_progress()
	_test_fail_goal()
	_test_add_goal_limits()
	_test_inactive_goal_slot_reuse()
	_test_active_goal_at_100_completes_on_event()
	_test_activity_events()
	_test_unknown_activity_event_never_mutates()
	_test_failed_operations_do_not_create_life()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _make_hero(id: String = "h001") -> Dictionary:
	var life: Dictionary = _model.default_life()
	return {"id": id, "name": "Тест", "life": life}

func _test_unknown_event() -> void:
	var hero := _make_hero()
	var result: Dictionary = _service.apply_event(hero, {"type": "unknown"})
	_check(not bool(result["applied"]), "unknown: not applied")
	_check(String(result["reason"]) == "unknown_event", "unknown: reason")
	_check(int(hero["life"]["state"]["mood"]) == 50, "unknown: state unchanged")
	_check((hero["life"]["memories"] as Array).is_empty(), "unknown: no memory")

func _test_event_id_idempotency() -> void:
	# TD-35 (этап 1): повторное применение того же event_id не меняет состояние.
	var service = CharacterLifeService.new()
	var hero := _make_hero("h001")
	var first: Dictionary = service.apply_event(hero, {"type": "battle_victory", "event_id": "evt-1", "participants": ["h002"], "game_time": 2})
	_check(bool(first["applied"]), "event_id: first application applied")
	var mood_after := int(hero["life"]["state"]["mood"])
	var memories_after := (hero["life"]["memories"] as Array).size()
	var second: Dictionary = service.apply_event(hero, {"type": "battle_victory", "event_id": "evt-1", "participants": ["h002"], "game_time": 2})
	_check(not bool(second["applied"]) and String(second["reason"]) == "duplicate_event", "event_id: duplicate rejected with reason")
	_check(bool(second.get("duplicate", false)) and not bool(second["memory_added"]) and not bool(second["relationship_applied"]), "event_id: duplicate result flags")
	_check(int(hero["life"]["state"]["mood"]) == mood_after and (hero["life"]["memories"] as Array).size() == memories_after, "event_id: duplicate leaves state and memory unchanged")
	_check(service.has_applied_event("h001", "evt-1") and not service.has_applied_event("h002", "evt-1"), "event_id: ledger is per hero")
	var other_hero := _make_hero("h002")
	var other_result: Dictionary = service.apply_event(other_hero, {"type": "battle_victory", "event_id": "evt-1", "participants": ["h001"], "game_time": 2})
	_check(bool(other_result["applied"]), "event_id: same id applies to another hero")
	var next_event: Dictionary = service.apply_event(hero, {"type": "rest", "event_id": "evt-2", "game_time": 3})
	_check(bool(next_event["applied"]), "event_id: different id applies")
	# Обратная совместимость: без event_id события применяются как раньше.
	var repeat_hero := _make_hero("h003")
	_check(bool(service.apply_event(repeat_hero, {"type": "rest"}).get("applied", false)), "event_id: legacy event first apply")
	_check(bool(service.apply_event(repeat_hero, {"type": "rest"}).get("applied", false)), "event_id: legacy event repeats without id")
	# Пустой/нестроковый event_id не включают дедупликацию.
	_check(bool(service.apply_event(repeat_hero, {"type": "rest", "event_id": "  "}).get("applied", false)), "event_id: blank id ignored")
	_check(bool(service.apply_event(repeat_hero, {"type": "rest", "event_id": 42}).get("applied", false)), "event_id: non-string id ignored")
	# Неуспешное применение (неизвестное событие) не фиксирует event_id.
	var unknown: Dictionary = service.apply_event(hero, {"type": "unknown", "event_id": "evt-unknown"})
	_check(not bool(unknown["applied"]) and not service.has_applied_event("h001", "evt-unknown"), "event_id: failed apply not recorded")
	_check(bool(service.apply_event(hero, {"type": "rest", "event_id": "evt-unknown"}).get("applied", false)), "event_id: id still usable after failed apply")
	service.reset_event_ledger()
	_check(not service.has_applied_event("h001", "evt-1"), "event_id: ledger reset clears records")
	_check(bool(service.apply_event(hero, {"type": "battle_victory", "event_id": "evt-1"}).get("applied", false)), "event_id: applies again after reset")
	# Журнал ограничен на героя (вытесняется самая старая запись).
	var capped_service = CharacterLifeService.new()
	var capped_hero := _make_hero("h100")
	for index in range(CharacterLifeService.MAX_EVENT_IDS_PER_HERO + 4):
		capped_service.apply_event(capped_hero, {"type": "rest", "event_id": "cap-%d" % index})
	_check(not capped_service.has_applied_event("h100", "cap-0") and not capped_service.has_applied_event("h100", "cap-3"), "event_id: oldest ledger entries evicted at cap")
	_check(capped_service.has_applied_event("h100", "cap-4"), "event_id: entry after evicted window kept at cap")
	_check(capped_service.has_applied_event("h100", "cap-%d" % (CharacterLifeService.MAX_EVENT_IDS_PER_HERO + 3)), "event_id: newest entry kept at cap")
	# Граница слоя: сервис остаётся чистым доменом (без I/O/сейвов/сессии).
	var source := FileAccess.get_file_as_string("res://scripts/domain/character/character_life_service.gd")
	_check(not source.contains("FileAccess") and not source.contains("DirAccess") and not source.contains("SaveManager") and not source.contains("GameSession"), "event_id: service stays pure domain")

func _test_battle_victory() -> void:
	var hero := _make_hero()
	var result: Dictionary = _service.apply_event(hero, {"type": "battle_victory", "participants": ["h002"], "game_time": 3})
	_check(bool(result["applied"]), "victory: applied")
	_check(bool(result["memory_added"]), "victory: memory added")
	var state: Dictionary = hero["life"]["state"]
	_check(int(state["mood"]) == 55, "victory: mood +5")
	_check(int(state["stress"]) == 3, "victory: stress +3")
	_check(int(state["fatigue"]) == 10, "victory: fatigue +10")
	_check(int(state["confidence"]) == 54, "victory: confidence +4")
	_check(int(state["satisfaction"]) == 53, "victory: satisfaction +3")
	_check(int(state["motivation"]) == 53, "victory: motivation +3")
	_check(int(state["trust_in_commander"]) == 50, "victory: trust unchanged")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 1, "victory: one memory")
	if memories.size() == 1:
		var memory: Dictionary = memories[0]
		_check(String(memory["type"]) == "victory", "victory: memory type")
		_check(int(memory["game_time"]) == 3, "victory: memory game_time")
		_check(int(memory["valence"]) == 40 and int(memory["importance"]) == 30, "victory: memory scores")
		var participants: Array = memory["participants"]
		_check(participants.size() == 2 and String(participants[0]) == "h001" and String(participants[1]) == "h002", "victory: participants")
	var changes: Dictionary = result["state_changes"]
	_check(int(changes.get("mood", 0)) == 5, "victory: reported state changes")
	var hero_high := _make_hero()
	hero_high["life"]["state"]["mood"] = 99
	var clamped: Dictionary = _service.apply_event(hero_high, {"type": "battle_victory"})
	_check(int(hero_high["life"]["state"]["mood"]) == 100, "victory: mood clamped at 100")
	_check(int((clamped["state_changes"] as Dictionary).get("mood", 0)) == 1, "victory: reported clamped delta")

func _test_battle_defeat_and_clamping() -> void:
	var hero := _make_hero()
	hero["life"]["state"]["mood"] = 2
	hero["life"]["state"]["confidence"] = 1
	hero["life"]["state"]["stress"] = 98
	var result: Dictionary = _service.apply_event(hero, {"type": "battle_defeat", "game_time": 5})
	_check(bool(result["applied"]), "defeat: applied")
	var state: Dictionary = hero["life"]["state"]
	_check(int(state["mood"]) == 0, "defeat: mood clamped at 0")
	_check(int(state["confidence"]) == 0, "defeat: confidence clamped at 0")
	_check(int(state["stress"]) == 100, "defeat: stress clamped at 100")
	_check(int(state["fatigue"]) == 12, "defeat: fatigue +12")
	_check(int(state["satisfaction"]) == 47, "defeat: satisfaction -3")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 1 and String((memories[0] as Dictionary)["type"]) == "defeat", "defeat: memory added")
	_check(int((memories[0] as Dictionary)["valence"]) == -30 and int((memories[0] as Dictionary)["importance"]) == 35, "defeat: memory scores")

func _test_commander_events() -> void:
	var hero := _make_hero()
	var praise: Dictionary = _service.apply_event(hero, {"type": "commander_praise"})
	_check(bool(praise["applied"]), "praise: applied")
	_check(int(hero["life"]["state"]["trust_in_commander"]) == 54, "praise: trust +4")
	_check(int(hero["life"]["state"]["confidence"]) == 54, "praise: confidence +4")
	_check(int(hero["life"]["state"]["mood"]) == 55, "praise: mood +5")
	var praise_memory: Dictionary = (hero["life"]["memories"] as Array)[0]
	_check(String(praise_memory["type"]) == "recognition", "praise: recognition memory")
	var unfair: Dictionary = _service.apply_event(hero, {"type": "commander_unfair"})
	_check(bool(unfair["applied"]), "unfair: applied")
	_check(int(hero["life"]["state"]["trust_in_commander"]) == 48, "unfair: trust -6")
	_check(int(hero["life"]["state"]["stress"]) == 4, "unfair: stress +4")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 2 and String((memories[1] as Dictionary)["type"]) == "injustice", "unfair: injustice memory")

func _test_rest() -> void:
	var hero := _make_hero()
	hero["life"]["state"]["stress"] = 5
	hero["life"]["state"]["fatigue"] = 10
	var result: Dictionary = _service.apply_event(hero, {"type": "rest"})
	_check(bool(result["applied"]), "rest: applied")
	_check(not bool(result["memory_added"]), "rest: no memory")
	_check(int(hero["life"]["state"]["stress"]) == 0, "rest: stress clamped at 0")
	_check(int(hero["life"]["state"]["fatigue"]) == 0, "rest: fatigue clamped at 0")
	_check(int(hero["life"]["state"]["mood"]) == 54, "rest: mood +4")
	_check((hero["life"]["memories"] as Array).is_empty(), "rest: memories empty")

func _test_shared_training_and_asymmetry() -> void:
	var hero := _make_hero("h001")
	var other := _make_hero("h002")
	var result: Dictionary = _service.apply_event(hero, {"type": "shared_training", "participant_id": "h002", "game_time": 2})
	_check(bool(result["applied"]), "training: applied")
	_check(bool(result["relationship_applied"]), "training: relationship applied")
	_check(int(hero["life"]["state"]["fatigue"]) == 4, "training: fatigue +4")
	_check(int(hero["life"]["state"]["confidence"]) == 52, "training: confidence +2")
	var rels: Dictionary = hero["life"]["relationships"]
	_check(rels.has("h002"), "training: relationship to h002 exists")
	if rels.has("h002"):
		var rel: Dictionary = rels["h002"]
		_check(int(rel["trust"]) == 3 and int(rel["respect"]) == 2 and int(rel["affection"]) == 1, "training: relationship deltas")
		_check(int(rel["rivalry"]) == 0, "training: other dimensions default")
	_check((other["life"]["relationships"] as Dictionary).is_empty(), "training: relationship is asymmetric")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 1 and String((memories[0] as Dictionary)["type"]) == "achievement", "training: memory added")
	if memories.size() == 1:
		var participants: Array = (memories[0] as Dictionary)["participants"]
		_check(participants.size() == 2 and String(participants[1]) == "h002", "training: memory participants")
	_check(_service.update_relationship(other, "h001", {"trust": 10}), "training: reverse update works")
	var other_rel: Dictionary = other["life"]["relationships"]["h001"]
	_check(int(other_rel["trust"]) == 10, "training: reverse relationship separate")
	_check(int((hero["life"]["relationships"]["h002"] as Dictionary)["trust"]) == 3, "training: original direction unchanged")
	var no_participant: Dictionary = _service.apply_event(_make_hero("h003"), {"type": "shared_training"})
	_check(bool(no_participant["applied"]) and not bool(no_participant["relationship_applied"]), "training: without participant only state/memory")

func _test_update_relationship_rules() -> void:
	var hero := _make_hero("h001")
	_check(not _service.update_relationship(hero, "", {"trust": 5}), "relationship: empty id rejected")
	_check(not _service.update_relationship(hero, "h001", {"trust": 5}), "relationship: self rejected")
	_check(not _service.update_relationship(hero, "h002", {"love": 5}), "relationship: unknown key rejected")
	_check(not _service.update_relationship(hero, "h002", {"trust": "5"}), "relationship: non-int rejected")
	_check((hero["life"]["relationships"] as Dictionary).is_empty(), "relationship: invalid updates do not mutate")
	_check(_service.update_relationship(hero, "h002", {"trust": 70, "tension": 10}), "relationship: valid update")
	_check(_service.update_relationship(hero, "h002", {"trust": 50}), "relationship: clamping update")
	var rel: Dictionary = hero["life"]["relationships"]["h002"]
	_check(int(rel["trust"]) == 100 and int(rel["tension"]) == 10, "relationship: clamped at 100")
	for i in range(7):
		_check(_service.update_relationship(hero, "h%03d" % (3 + i), {"trust": 1}), "relationship: add #%d" % (i + 1))
	_check(not _service.update_relationship(hero, "h999", {"trust": 1}), "relationship: limit enforced")
	_check((hero["life"]["relationships"] as Dictionary).size() == CharacterLifeModel.MAX_RELATIONSHIPS, "relationship: size at limit")

func _test_adjust_trait() -> void:
	var hero := _make_hero()
	_check(_service.adjust_trait(hero, "courage", 20), "trait: valid increase")
	_check(int(hero["life"]["personality"]["traits"]["courage"]) == 70, "trait: value increased")
	_check(_service.adjust_trait(hero, "courage", 50), "trait: clamp increase")
	_check(int(hero["life"]["personality"]["traits"]["courage"]) == 100, "trait: clamped at 100")
	_check(_service.adjust_trait(hero, "courage", -150), "trait: clamp decrease")
	_check(int(hero["life"]["personality"]["traits"]["courage"]) == 0, "trait: clamped at 0")
	_check(not _service.adjust_trait(hero, "unknown", 10), "trait: unknown rejected")
	_check(int(hero["life"]["personality"]["traits"]["courage"]) == 0, "trait: rejected update does not mutate")

func _test_memory_limit_and_pruning() -> void:
	var hero := _make_hero()
	_service.apply_event(hero, {"type": "battle_victory", "game_time": 1})
	for i in range(20):
		_service.apply_event(hero, {"type": "commander_praise", "game_time": i + 2})
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == CharacterLifeModel.MAX_MEMORIES, "memories: capped at max")
	var victories := 0
	for memory in memories:
		if String((memory as Dictionary)["type"]) == "victory":
			victories += 1
	_check(victories == 1, "memories: higher-importance memory kept")

func _test_goal_progress_from_events() -> void:
	var hero := _make_hero("h001")
	var goal := {"id": "g_win", "title": "Победить в испытании", "description": "", "progress": 0, "status": "active", "trigger": "battle_victory", "progress_per_trigger": 25}
	_check(_service.add_goal(hero, goal), "goals: add victory goal")
	var first: Dictionary = _service.apply_event(hero, {"type": "battle_victory", "game_time": 2})
	_check(bool(first["applied"]), "goals: victory applied")
	_check((first["goals_progressed"] as Array).size() == 1, "goals: one goal progressed on victory")
	_check((first["goals_completed"] as Array).is_empty(), "goals: not completed yet")
	var stored: Dictionary = (hero["life"]["goals"] as Array)[0]
	_check(int(stored["progress"]) == 25 and String(stored["status"]) == "active", "goals: progress 25")
	_check(int((hero["life"]["state"] as Dictionary)["mood"]) == 55, "goals: no completion mood bonus yet")
	var rest: Dictionary = _service.apply_event(hero, {"type": "rest", "game_time": 3})
	_check((rest["goals_progressed"] as Array).is_empty(), "goals: unrelated event does not progress")
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 25, "goals: progress unchanged after unrelated event")
	_service.apply_event(hero, {"type": "commander_praise"})
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 25, "goals: praise does not progress victory goal")
	_service.apply_event(hero, {"type": "battle_victory"})
	_service.apply_event(hero, {"type": "battle_victory"})
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 75, "goals: progress accumulates to 75")
	var fourth: Dictionary = _service.apply_event(hero, {"type": "battle_victory", "game_time": 10})
	_check((fourth["goals_completed"] as Array).size() == 1 and String((fourth["goals_completed"] as Array)[0]) == "g_win", "goals: completed at 100")
	_check(String((hero["life"]["goals"] as Array)[0]["status"]) == "completed", "goals: status completed")
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 100, "goals: progress 100")

func _test_goal_completion() -> void:
	var hero := _make_hero("h001")
	var goal := {"id": "g_praise", "title": "Заслужить признание", "trigger": "commander_praise", "progress_per_trigger": 60}
	_check(_service.add_goal(hero, goal), "completion: add goal")
	_service.apply_event(hero, {"type": "commander_praise", "game_time": 1})
	_check((hero["life"]["memories"] as Array).size() == 1, "completion: first praise memory only")
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 60, "completion: progress 60")
	var second: Dictionary = _service.apply_event(hero, {"type": "commander_praise", "game_time": 2})
	_check(bool(second["memory_added"]), "completion: event memory added")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 3, "completion: event memory and goal memory appended")
	if memories.size() == 3:
		_check(String((memories[1] as Dictionary)["type"]) == "recognition", "completion: second event memory is recognition")
		var memory: Dictionary = memories[2]
		_check(String(memory["type"]) == "achievement", "completion: memory type achievement")
		_check(String(memory["context"]) == "goal_completed:g_praise", "completion: memory context")
		_check(int(memory["game_time"]) == 2, "completion: memory game_time")
	var state: Dictionary = hero["life"]["state"]
	_check(int(state["mood"]) == 63, "completion: two praises +5 each + goal +3")
	_check(int(state["confidence"]) == 60, "completion: two praises +4 each + goal +2")
	var state_changes: Dictionary = second["state_changes"]
	_check(int(state_changes.get("mood", 0)) == 8, "completion: reported mood delta includes goal reward")
	_check(int(state_changes.get("confidence", 0)) == 6, "completion: reported confidence delta includes goal reward")
	var after: Dictionary = _service.apply_event(hero, {"type": "commander_praise"})
	_check((after["goals_progressed"] as Array).is_empty(), "completion: completed goal no longer progresses")
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 100, "completion: completed progress stays 100")

func _test_manual_goal_progress() -> void:
	var hero := _make_hero("h001")
	var goal := {"id": "g_manual", "title": "Ручная цель"}
	_check(_service.add_goal(hero, goal), "manual: add goal without trigger")
	var stored: Dictionary = (hero["life"]["goals"] as Array)[0]
	_check(String(stored["trigger"]) == "" and int(stored["progress_per_trigger"]) == 0, "manual: default trigger fields")
	var step: Dictionary = _service.progress_goal(hero, "g_manual", 40, 5)
	_check(bool(step["ok"]) and int(step["progress"]) == 40 and not bool(step["completed"]), "manual: progress 40")
	_check(int((hero["life"]["goals"] as Array)[0]["progress"]) == 40, "manual: stored progress 40")
	var finish: Dictionary = _service.progress_goal(hero, "g_manual", 90, 6)
	_check(bool(finish["ok"]) and int(finish["progress"]) == 100 and bool(finish["completed"]), "manual: clamps to 100 and completes")
	_check(bool(finish["memory_added"]), "manual: completion adds memory")
	_check(int((finish["state_changes"] as Dictionary).get("mood", 0)) == 3, "manual: completion state reward")
	var after: Dictionary = _service.progress_goal(hero, "g_manual", 10)
	_check(not bool(after["ok"]) and String(after["reason"]) == "goal_not_active", "manual: completed goal rejected")
	var missing: Dictionary = _service.progress_goal(hero, "missing", 10)
	_check(not bool(missing["ok"]) and String(missing["reason"]) == "goal_not_found", "manual: missing goal rejected")
	var empty: Dictionary = _service.progress_goal(hero, "", 10)
	_check(not bool(empty["ok"]) and String(empty["reason"]) == "empty_goal_id", "manual: empty id rejected")
	var hero2 := _make_hero("h002")
	_check(_service.add_goal(hero2, {"id": "g_neg", "title": "Проверка спада"}), "manual: add second goal")
	_service.progress_goal(hero2, "g_neg", 20)
	var lower: Dictionary = _service.progress_goal(hero2, "g_neg", -50)
	_check(bool(lower["ok"]) and int(lower["progress"]) == 0 and not bool(lower["completed"]), "manual: negative delta clamps at 0")

func _test_fail_goal() -> void:
	var hero := _make_hero("h001")
	_check(_service.add_goal(hero, {"id": "g_fail", "title": "Провалить цель"}), "fail: add goal")
	_check(_service.fail_goal(hero, "g_fail", 7), "fail: active goal can fail")
	var goal: Dictionary = (hero["life"]["goals"] as Array)[0]
	_check(String(goal["status"]) == "failed", "fail: status failed")
	_check(int(goal["progress"]) == 0, "fail: progress untouched")
	_check(int((hero["life"]["state"] as Dictionary)["mood"]) == 48, "fail: mood -2")
	var memories: Array = hero["life"]["memories"]
	_check(memories.size() == 1, "fail: memory added")
	if memories.size() == 1:
		var memory: Dictionary = memories[0]
		_check(String(memory["type"]) == "defeat", "fail: memory type defeat")
		_check(String(memory["context"]) == "goal_failed:g_fail", "fail: memory context")
		_check(int(memory["game_time"]) == 7, "fail: memory game_time")
	_check(not _service.fail_goal(hero, "g_fail"), "fail: failed goal cannot fail twice")
	_check(not _service.fail_goal(hero, "missing"), "fail: missing goal rejected")

func _test_add_goal_limits() -> void:
	var hero := _make_hero("h001")
	_check(not _service.add_goal(hero, {"id": "bad"}), "add goal: missing title rejected")
	_check((hero["life"]["goals"] as Array).is_empty(), "add goal: rejected goal not stored")
	_check(_service.add_goal(hero, {"id": "g1", "title": "Цель 1"}), "add goal: first added")
	_check(not _service.add_goal(hero, {"id": "g1", "title": "Дубликат"}), "add goal: duplicate id rejected")
	for i in range(2, 6):
		_check(_service.add_goal(hero, {"id": "g%d" % i, "title": "Цель %d" % i}), "add goal: add #%d" % i)
	_check((hero["life"]["goals"] as Array).size() == CharacterLifeModel.MAX_GOALS, "add goal: size at limit")
	_check(not _service.add_goal(hero, {"id": "g6", "title": "Цель 6"}), "add goal: limit enforced")
	var hero2 := _make_hero("h002")
	_check(not _service.add_goal(hero2, {"id": "g7", "title": "Плохой триггер", "trigger": "bad", "progress_per_trigger": 10}), "add goal: invalid trigger rejected")

func _test_inactive_goal_slot_reuse() -> void:
	var hero := _make_hero("h001")
	var failed_first := {"id": "g1", "title": "Цель 1"}
	_check(_service.add_goal(hero, failed_first), "slot: add first goal")
	_check(_service.fail_goal(hero, "g1"), "slot: fail first goal")
	for i in range(2, 6):
		_check(_service.add_goal(hero, {"id": "g%d" % i, "title": "Цель %d" % i}), "slot: add active #%d" % i)
	_check((hero["life"]["goals"] as Array).size() == CharacterLifeModel.MAX_GOALS, "slot: full at max")
	_check(not _service.remove_goal(hero, "g2"), "slot: active goal cannot be removed")
	_check(_service.remove_goal(hero, "g1"), "slot: inactive goal can be removed")
	_check((hero["life"]["goals"] as Array).size() == 4, "slot: removal frees space")
	_check(not _service.remove_goal(hero, "g1"), "slot: removed goal cannot be removed twice")
	_check(not _service.remove_goal(hero, ""), "slot: empty goal id rejected")
	_check(_service.add_goal(hero, {"id": "g6", "title": "Цель 6"}), "slot: new goal fits after removal")
	_check(_service.fail_goal(hero, "g6"), "slot: fail newest goal")
	_check(_service.add_goal(hero, {"id": "g7", "title": "Цель 7"}), "slot: full list auto-archives oldest inactive goal")
	var ids := []
	for goal in hero["life"]["goals"]:
		ids.append(String(goal["id"]))
	_check(not ids.has("g6"), "slot: oldest inactive goal archived automatically")
	_check(ids.has("g7"), "slot: new goal stored after auto-archive")
	_check(not _service.add_goal(hero, {"id": "g8", "title": "Цель 8"}), "slot: all-active list still rejects new goal")

func _test_active_goal_at_100_completes_on_event() -> void:
	var hero := _make_hero("h001")
	_check(_service.add_goal(hero, {"id": "g_ready", "title": "Готова", "progress": 100, "trigger": "battle_victory", "progress_per_trigger": 20}), "at100: add active goal with progress 100")
	var result: Dictionary = _service.apply_event(hero, {"type": "battle_victory", "game_time": 4})
	_check(bool(result["applied"]), "at100: event applied")
	_check((result["goals_completed"] as Array) == ["g_ready"], "at100: goal completed on matching event")
	var goal: Dictionary = (hero["life"]["goals"] as Array)[0]
	_check(String(goal["status"]) == "completed" and int(goal["progress"]) == 100, "at100: status completed and progress 100")
	_check((hero["life"]["memories"] as Array).size() == 2, "at100: event memory plus achievement memory")
	_check(int((hero["life"]["state"] as Dictionary)["confidence"]) == 56, "at100: event +4 and goal +2 confidence")
	var entries: Array = result["goals_progressed"]
	_check(entries.size() == 1 and bool((entries[0] as Dictionary)["completed"]), "at100: progressed entry marked completed")

func _test_activity_events() -> void:
	var train_hero := _make_hero("h_train")
	_check(_service.add_goal(train_hero, {"id": "g_training", "title": "Тренировки", "trigger": "training", "progress_per_trigger": 25}), "activity: add training goal")
	var train_result: Dictionary = _service.apply_event(train_hero, {"type": "training", "game_time": 1})
	_check(bool(train_result["applied"]) and not bool(train_result["memory_added"]), "activity: training applied without memory")
	_check(int(train_hero["life"]["state"]["fatigue"]) == 4, "activity: training fatigue +4")
	_check(int(train_hero["life"]["state"]["confidence"]) == 52 and int(train_hero["life"]["state"]["satisfaction"]) == 51, "activity: training confidence/satisfaction")
	_check(int((train_hero["life"]["goals"] as Array)[0]["progress"]) == 25, "activity: training goal progressed")
	_check((train_hero["life"]["memories"] as Array).is_empty(), "activity: training adds no memory")
	var study_hero := _make_hero("h_study")
	var study_result: Dictionary = _service.apply_event(study_hero, {"type": "study", "game_time": 2})
	_check(bool(study_result["applied"]), "activity: study applied")
	_check(int(study_hero["life"]["state"]["stress"]) == 0 and int(study_hero["life"]["state"]["confidence"]) == 51 and int(study_hero["life"]["state"]["satisfaction"]) == 52, "activity: study state effects with clamping")
	var social_hero := _make_hero("h_social")
	social_hero["life"]["state"]["stress"] = 10
	var social_result: Dictionary = _service.apply_event(social_hero, {"type": "social", "game_time": 3})
	_check(bool(social_result["applied"]), "activity: social applied")
	_check(int(social_hero["life"]["state"]["mood"]) == 53 and int(social_hero["life"]["state"]["stress"]) == 7, "activity: social state effects")
	_check(int(social_hero["life"]["state"]["trust_in_commander"]) == 51, "activity: social trust +1")
	var explore_hero := _make_hero("h_explore")
	var explore_result: Dictionary = _service.apply_event(explore_hero, {"type": "explore", "game_time": 4})
	_check(bool(explore_result["applied"]), "activity: explore applied")
	_check(int(explore_hero["life"]["state"]["mood"]) == 52 and int(explore_hero["life"]["state"]["fatigue"]) == 3 and int(explore_hero["life"]["state"]["confidence"]) == 51, "activity: explore state effects")
	var finish_hero := _make_hero("h_finish")
	finish_hero["life"]["goals"] = [{"id": "g_finish", "title": "Доучиться", "progress": 80, "status": "active", "trigger": "study", "progress_per_trigger": 30}]
	var finish_result: Dictionary = _service.apply_event(finish_hero, {"type": "study", "game_time": 5})
	_check(bool(finish_result["applied"]) and bool(finish_result["memory_added"]), "activity: goal completion memory reported in memory_added")
	_check((finish_result["goals_completed"] as Array) == ["g_finish"], "activity: goal completion reported")
	_check((finish_hero["life"]["memories"] as Array).size() == 1 and String((finish_hero["life"]["memories"] as Array)[0]["type"]) == "achievement", "activity: goal completion memory stored")
	_check(String(finish_hero["life"]["goals"][0]["status"]) == "completed", "activity: goal completed")

func _test_unknown_activity_event_never_mutates() -> void:
	var hero := _make_hero("h001")
	hero["life"]["goals"] = [{"id": "g_study", "title": "Учиться", "trigger": "study", "progress_per_trigger": 30}]
	var before := JSON.stringify(hero)
	var event_result: Dictionary = _service.apply_event(hero, {"type": "unknown_activity"})
	_check(not bool(event_result["applied"]) and String(event_result["reason"]) == "unknown_event", "activity: unknown event rejected")
	_check(before == JSON.stringify(hero), "activity: unknown event does not mutate hero")
	var manual: Dictionary = _service.progress_goal(hero, "g_study", 30, 2)
	_check(bool(manual["ok"]) and int(manual["progress"]) == 30, "activity: manual progress works for study goal")

func _test_failed_operations_do_not_create_life() -> void:
	var legacy := {"id": "legacy", "name": "Без личности"}
	_check(not _service.add_goal(legacy, {"id": "bad"}), "mutate: invalid goal rejected for legacy hero")
	_check(not legacy.has("life"), "mutate: rejected add_goal does not attach default life")
	_check(not bool(_service.progress_goal(legacy, "missing", 10)["ok"]), "mutate: missing goal rejected")
	_check(not legacy.has("life"), "mutate: rejected progress_goal does not attach default life")
	_check(not _service.fail_goal(legacy, "missing"), "mutate: missing goal fail rejected")
	_check(not legacy.has("life"), "mutate: rejected fail_goal does not attach default life")
	_check(not _service.remove_goal(legacy, "missing"), "mutate: missing goal remove rejected")
	_check(not legacy.has("life"), "mutate: rejected remove_goal does not attach default life")
	_check(_service.add_goal(legacy, {"id": "g1", "title": "Цель"}), "mutate: valid add_goal works for legacy hero")
	_check(legacy.has("life") and (legacy["life"]["goals"] as Array).size() == 1, "mutate: successful add_goal attaches life")
