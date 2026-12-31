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
	_test_battle_victory()
	_test_battle_defeat_and_clamping()
	_test_commander_events()
	_test_rest()
	_test_shared_training_and_asymmetry()
	_test_update_relationship_rules()
	_test_adjust_trait()
	_test_memory_limit_and_pruning()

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
