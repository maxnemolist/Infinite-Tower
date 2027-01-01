extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const MissionsLoader = preload("res://scripts/infrastructure/missions_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://missions_persistence_tests"
const TEST_PATH := "user://missions_persistence_tests/missions_save.json"

var _passed := 0
var _failed := 0

class FakeMissionsLoader:
	var missions: Array = []
	var last_error := ""
	var calls := 0
	func load_missions(_path: String = "") -> Array:
		calls += 1
		if missions.is_empty() and last_error.is_empty():
			last_error = "fake missions failure"
		return missions

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nMissionsPersistence tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _write_raw(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _simple_hero(hero_id: String) -> Dictionary:
	return {
		"id": hero_id,
		"name": "Тестовый герой",
		"class": "Воин",
		"level": 1,
		"hp": 100,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": true,
		"xp": 0
	}

func _base_payload() -> Dictionary:
	return {
		"version": 1,
		"schema_version": 2,
		"heroes": [_simple_hero("h001")],
		"floor": 1,
		"gold": 100
	}

func _payload_with_missions(missions_value: Variant) -> Dictionary:
	var payload := _base_payload()
	payload["missions"] = missions_value
	return payload

func _load_raw(payload: Dictionary) -> Dictionary:
	_cleanup()
	if not _write_raw(TEST_PATH, JSON.stringify(payload)):
		return {"__write_failed__": true}
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	return {"status": manager.last_load_status, "loaded": loaded}

func _save_direct(payload: Dictionary) -> Dictionary:
	_cleanup()
	var manager = SaveManagerScript.new(TEST_PATH)
	var ok: bool = manager.save_game(payload)
	return {"ok": ok, "error": manager.last_save_error, "exists": FileAccess.file_exists(TEST_PATH)}

# Legacy-состояние (старый сейв): 5 фиксированных героев, гильдия открыта,
# задания и награды работают на любом этаже. Новая игра (solo start) создаёт
# одного сгенерированного героя и блокирует гильдию до этажа 6.
func _apply_legacy_party(session: GameSession) -> void:
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	session.heroes.clear()
	# Этап N2: активный отряд — 4 героя (лимит 5→4).
	for index in range(mini(party.size(), 4)):
		session.heroes.append(party[index].duplicate(true))
	session.reserve.clear()
	session.solo_start = false
	session.starter_seed = 0
	session.floor_number = 1
	session.gold = 100

func _new_session(path: String = TEST_PATH) -> GameSession:
	_cleanup()
	var session = GameSession.new(path)
	session.new_game_seed = 424242
	session.load_or_create()
	_apply_legacy_party(session)
	return session

func _new_solo_session(path: String = TEST_PATH, seed_value: int = 424242) -> GameSession:
	_cleanup()
	var session = GameSession.new(path)
	session.new_game_seed = seed_value
	session.load_or_create()
	return session

func _reload_session(path: String = TEST_PATH) -> GameSession:
	var session = GameSession.new(path)
	session.load_or_create()
	return session

func _run_tests() -> void:
	_test_save_manager_validation()
	_test_session_defaults_and_roundtrip()
	_test_legacy_saves()
	_test_battle_progress()
	_test_guild_progress()
	_test_claim_mission()
	_test_claim_completed()
	_test_gold_limit()
	_test_missions_unavailable_and_cache()
	_test_persistence_after_claim()
	_test_unknown_keys_limit_does_not_break_save()
	_test_solo_start_gating_and_new_missions()

func _test_save_manager_validation() -> void:
	var default_load := _load_raw(_base_payload())
	_check(int(default_load.get("status", -1)) == SaveManagerScript.LOAD_OK, "save: payload without missions loads")
	if int(default_load.get("status", -1)) == SaveManagerScript.LOAD_OK:
		var loaded_default: Dictionary = default_load["loaded"]
		_check(loaded_default.has("missions"), "save: missing missions normalized into payload")
		var default_missions: Dictionary = loaded_default.get("missions", {})
		_check((default_missions.get("progress", {}) as Dictionary).is_empty() and (default_missions.get("claimed", {}) as Dictionary).is_empty(), "save: default missions is empty progress/claimed")
	var null_load := _load_raw(_payload_with_missions(null))
	_check(int(null_load.get("status", -1)) == SaveManagerScript.LOAD_OK, "save: missions null accepted as default")
	if int(null_load.get("status", -1)) == SaveManagerScript.LOAD_OK:
		_check(((null_load["loaded"] as Dictionary).get("missions", {}) as Dictionary) == {"progress": {}, "claimed": {}}, "save: missions null -> default")
	var valid_load := _load_raw(_payload_with_missions({"progress": {"mission_first_victory": 1, "mission_floor_3": 3}, "claimed": {"mission_first_victory": true}}))
	_check(int(valid_load.get("status", -1)) == SaveManagerScript.LOAD_OK, "save: valid missions accepted")
	if int(valid_load.get("status", -1)) == SaveManagerScript.LOAD_OK:
		var valid_missions: Dictionary = (valid_load["loaded"] as Dictionary).get("missions", {})
		var progress: Dictionary = valid_missions.get("progress", {})
		_check(int(progress.get("mission_first_victory", -1)) == 1 and typeof(progress.get("mission_first_victory", null)) == TYPE_INT, "save: progress int preserved")
		_check(int(progress.get("mission_floor_3", -1)) == 3 and typeof(progress.get("mission_floor_3", null)) == TYPE_INT, "save: progress normalized to int")
		_check(bool((valid_missions.get("claimed", {}) as Dictionary).get("mission_first_victory", false)), "save: claimed preserved")
	# Integral float progress (JSON 3.0) normalized to int.
	_cleanup()
	_write_raw(TEST_PATH, '{"version":1,"schema_version":2,"heroes":[{"id":"h001","name":"T","class":"Воин","level":1,"hp":100,"max_hp":100,"attack":10,"defense":5,"alive":true,"xp":0}],"floor":1,"gold":100,"missions":{"progress":{"m":3.0},"claimed":{"m":true}}}')
	var float_manager = SaveManagerScript.new(TEST_PATH)
	var float_loaded: Dictionary = float_manager.load_game()
	_check(float_manager.last_load_status == SaveManagerScript.LOAD_OK, "save: integral float progress loads")
	if float_manager.last_load_status == SaveManagerScript.LOAD_OK:
		var float_progress: Dictionary = ((float_loaded.get("missions", {}) as Dictionary).get("progress", {}) as Dictionary)
		_check(int(float_progress.get("m", -1)) == 3 and typeof(float_progress.get("m", null)) == TYPE_INT, "save: integral float progress normalized to int")
	var invalid_cases: Array = [
		[[], "missions array"],
		["x", "missions string"],
		[42, "missions number"],
		[true, "missions bool"],
		[{"extra": {}}, "missions unknown field"],
		[{"progress": []}, "progress array"],
		[{"progress": "x"}, "progress string"],
		[{"claimed": []}, "claimed array"],
		[{"claimed": "x"}, "claimed string"],
		[{"progress": {"": 1}}, "progress empty key"],
		[{"progress": {"  ": 1}}, "progress whitespace key"],
		[{"progress": {"m": -1}}, "progress negative"],
		[{"progress": {"m": 1.5}}, "progress fractional"],
		[{"progress": {"m": "1"}}, "progress string value"],
		[{"progress": {"m": true}}, "progress bool value"],
		[{"progress": {"m": null}}, "progress null value"],
		[{"progress": {"m": 2147483648}}, "progress beyond int32"],
		[{"claimed": {"": true}}, "claimed empty key"],
		[{"claimed": {"m": false}}, "claimed false"],
		[{"claimed": {"m": "true"}}, "claimed string"],
		[{"claimed": {"m": 1}}, "claimed number"],
		[{"claimed": {"m": null}}, "claimed null"]
	]
	for case in invalid_cases:
		var load_result := _load_raw(_payload_with_missions(case[0]))
		_check(int(load_result.get("status", -1)) == SaveManagerScript.LOAD_INVALID_STRUCTURE, "save: rejects %s" % String(case[1]))
	# Duplicate after trim (raw JSON preserves both distinct source keys).
	_cleanup()
	_write_raw(TEST_PATH, '{"version":1,"schema_version":2,"heroes":[{"id":"h001","name":"T","class":"Воин","level":1,"hp":100,"max_hp":100,"attack":10,"defense":5,"alive":true,"xp":0}],"floor":1,"gold":100,"missions":{"progress":{"m":1," m ":2}}}')
	var dup_manager = SaveManagerScript.new(TEST_PATH)
	dup_manager.load_game()
	_check(dup_manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "save: rejects progress duplicate after trim")
	_cleanup()
	_write_raw(TEST_PATH, '{"version":1,"schema_version":2,"heroes":[{"id":"h001","name":"T","class":"Воин","level":1,"hp":100,"max_hp":100,"attack":10,"defense":5,"alive":true,"xp":0}],"floor":1,"gold":100,"missions":{"claimed":{"m":true," m ":true}}}')
	var dup_claimed = SaveManagerScript.new(TEST_PATH)
	dup_claimed.load_game()
	_check(dup_claimed.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "save: rejects claimed duplicate after trim")
	# Non-string keys (direct save_game state, not JSON).
	var int_key_state := {"missions": {"progress": {1: 2}, "claimed": {}}}
	var int_key_save := _save_direct(int_key_state)
	_check(not bool(int_key_save["ok"]) and not int_key_save["error"].is_empty() and not bool(int_key_save["exists"]), "save: rejects non-string progress key")
	var int_claimed_state := {"missions": {"progress": {}, "claimed": {2: true}}}
	var int_claimed_save := _save_direct(int_claimed_state)
	_check(not bool(int_claimed_save["ok"]) and not bool(int_claimed_save["exists"]), "save: rejects non-string claimed key")
	# Size limit 256 keys.
	var max_progress := {}
	for index in range(SaveManagerScript.MAX_MISSION_KEYS):
		max_progress["m_%d" % index] = 1
	var max_load := _load_raw(_payload_with_missions({"progress": max_progress}))
	_check(int(max_load.get("status", -1)) == SaveManagerScript.LOAD_OK, "save: accepts max mission progress keys")
	var too_many_progress := max_progress.duplicate()
	too_many_progress["m_extra"] = 1
	var too_many_load := _load_raw(_payload_with_missions({"progress": too_many_progress}))
	_check(int(too_many_load.get("status", -1)) == SaveManagerScript.LOAD_INVALID_STRUCTURE, "save: rejects too many progress keys")
	var max_claimed := {}
	for index in range(SaveManagerScript.MAX_MISSION_KEYS):
		max_claimed["m_%d" % index] = true
	var max_claimed_load := _load_raw(_payload_with_missions({"claimed": max_claimed}))
	_check(int(max_claimed_load.get("status", -1)) == SaveManagerScript.LOAD_OK, "save: accepts max claimed keys")
	var too_many_claimed := max_claimed.duplicate()
	too_many_claimed["m_extra"] = true
	var too_many_claimed_load := _load_raw(_payload_with_missions({"claimed": too_many_claimed}))
	_check(int(too_many_claimed_load.get("status", -1)) == SaveManagerScript.LOAD_INVALID_STRUCTURE, "save: rejects too many claimed keys")
	# save_game with invalid missions fails without writing the file.
	var invalid_save := _save_direct({"missions": {"progress": {"m": -1}, "claimed": {}}})
	_check(not bool(invalid_save["ok"]) and not bool(invalid_save["exists"]), "save: save_game rejects invalid missions state")

func _test_session_defaults_and_roundtrip() -> void:
	var session = _new_session()
	_check(session.missions_state == {"progress": {}, "claimed": {}}, "session: default missions state")
	var content: Array[Dictionary] = session.get_missions()
	_check(content.size() == 9, "session: real mission content loads (9)")
	_check(session.get_missions_error().is_empty(), "session: no missions error")
	var view: Array[Dictionary] = session.get_missions_view()
	_check(view.size() == 9, "session: view has nine missions")
	_check(session.get_claimable_mission_count() == 0, "session: nothing claimable initially")
	if view.size() == 9:
		_check(String(view[0].get("mission_id", "")) == "mission_first_victory" and int(view[0].get("progress", -1)) == 0, "session: first view entry initial")
		_check(String(view[2].get("mission_id", "")) == "mission_solo_milestone" and int(view[2].get("required", -1)) == 6, "session: third view entry is solo milestone (required 6)")
		_check(String(view[3].get("mission_id", "")) == "mission_first_summon" and String(view[3].get("objective_type", "")) == "summon_heroes", "session: fourth view entry is first summon")
		_check(String(view[4].get("mission_id", "")) == "mission_party_of_three" and String(view[4].get("objective_type", "")) == "party_size", "session: fifth view entry is party of three")
	# Save and reload empty state through SaveManager.
	_check(session.save_progress(), "session: save with default missions")
	var reloaded = _new_session()
	_check(reloaded.missions_state == {"progress": {}, "claimed": {}}, "session: default missions persisted/reloaded")
	# Unknown mission ids in save are preserved in state but ignored by view.
	_cleanup()
	var raw_payload := _base_payload()
	raw_payload["missions"] = {"progress": {"unknown_mission": 4, "mission_first_victory": 1}, "claimed": {"unknown_mission": true}}
	_write_raw(TEST_PATH, JSON.stringify(raw_payload))
	var legacy_session = GameSession.new(TEST_PATH)
	legacy_session.load_or_create()
	_check(int((legacy_session.missions_state["progress"] as Dictionary).get("unknown_mission", 0)) == 4, "session: unknown progress key preserved")
	_check(bool((legacy_session.missions_state["claimed"] as Dictionary).get("unknown_mission", false)), "session: unknown claimed key preserved")
	_check(legacy_session.get_claimable_mission_count() == 1, "session: known completed mission still recognized")
	_check(legacy_session.get_missions_view().size() == 9, "session: view ignores unknown mission ids")
	# Unknown ids are dropped when the state is saved with available content.
	_check(legacy_session.save_progress(), "session: save with unknown ids succeeds")
	var after_prune = _reload_session()
	_check(not (after_prune.missions_state["progress"] as Dictionary).has("unknown_mission"), "session: unknown progress pruned on save")
	_check(not (after_prune.missions_state["claimed"] as Dictionary).has("unknown_mission"), "session: unknown claimed pruned on save")
	_check(int(after_prune.missions_state["progress"].get("mission_first_victory", 0)) == 1, "session: known progress kept after pruning")
	_check(after_prune.get_claimable_mission_count() == 1, "session: known completed mission kept after pruning")

func _test_legacy_saves() -> void:
	_cleanup()
	var legacy_v1 := {
		"version": 1,
		"heroes": [_simple_hero("h001")],
		"floor": 1,
		"gold": 100
	}
	_write_raw(TEST_PATH, JSON.stringify(legacy_v1))
	var v1_session = GameSession.new(TEST_PATH)
	v1_session.load_or_create()
	_check(v1_session.missions_state == {"progress": {}, "claimed": {}}, "legacy: v1 save without missions gets default state")
	_check(v1_session.get_missions().size() == 9, "legacy: v1 save still sees mission content")
	_check(not v1_session.solo_start and not v1_session.is_guild_locked(), "legacy: v1 save is not guild locked")
	_check(v1_session.save_progress(), "legacy: v1 save re-saved")
	var manager = SaveManagerScript.new(TEST_PATH)
	var saved: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "legacy: re-saved file is valid")
	_check(int(saved.get("schema_version", 0)) == 3, "legacy: re-saved file schema 3")
	_check(saved.has("exploration") and saved.has("narrative") and saved.has("presentation"), "legacy: re-saved file has v3 sections")
	_check(saved.has("missions") and ((saved["missions"] as Dictionary).get("progress", {}) as Dictionary).is_empty(), "legacy: re-saved file stores default missions")

func _test_battle_progress() -> void:
	var session = _new_session()
	var gold_before: int = session.gold
	var result1: Dictionary = session.apply_battle_result(true, {})
	_check(bool(result1.get("missions", {}).get("ok", false)), "battle: mission report ok")
	_check(bool(result1.get("missions", {}).get("changed", false)), "battle: mission report changed")
	var completed1: Array = result1.get("missions", {}).get("completed", [])
	_check(completed1.size() == 1 and String((completed1[0] as Dictionary).get("mission_id", "")) == "mission_first_victory", "battle: first victory completes first mission")
	_check(int(session.floor_number) == 2, "battle: floor advanced to 2")
	_check(session.gold == gold_before + int(result1.get("gold_reward", 0)), "battle: mission reward not granted automatically")
	var progress: Dictionary = session.missions_state["progress"]
	_check(int(progress.get("mission_first_victory", 0)) == 1 and int(progress.get("mission_floor_3", 0)) == 2 and int(progress.get("mission_five_victories", 0)) == 1, "battle: progress stored after victory")
	_check(int(progress.get("mission_floor_8", 0)) == 2, "battle: deeper floor mission advances to reached floor")
	_check(int(progress.get("mission_solo_milestone", 0)) == 2, "battle: solo milestone advances to reached floor")
	_check(not progress.has("mission_guild_life") and not progress.has("mission_scouts"), "battle: guild missions untouched")
	_check(not progress.has("mission_first_summon") and not progress.has("mission_party_of_three"), "battle: summon and party missions untouched")
	# Defeat changes nothing.
	var state_before: String = JSON.stringify(session.missions_state)
	var defeat: Dictionary = session.apply_battle_result(false, {})
	_check(bool(defeat.get("missions", {}).get("ok", true)), "battle: defeat mission report ok")
	_check(not bool(defeat.get("missions", {}).get("changed", true)) and String(defeat.get("missions", {}).get("event_type", "")) == "battle_defeat", "battle: defeat has no progress")
	_check(JSON.stringify(session.missions_state) == state_before, "battle: defeat does not change missions state")
	# Second victory reaches floor 3 -> mission_floor_3 completed.
	var result2: Dictionary = session.apply_battle_result(true, {})
	var completed2: Array = result2.get("missions", {}).get("completed", [])
	_check(completed2.size() == 1 and String((completed2[0] as Dictionary).get("mission_id", "")) == "mission_floor_3", "battle: floor 3 mission completed on second victory")
	_check(int(session.missions_state["progress"].get("mission_five_victories", 0)) == 2, "battle: win counter increments")
	_check(int(session.missions_state["progress"].get("mission_solo_milestone", 0)) == 3, "battle: solo milestone tracks floor 3")
	for victory in range(3):
		session.apply_battle_result(true, {})
	_check(int(session.missions_state["progress"].get("mission_five_victories", 0)) == 5, "battle: five victories mission reaches required")
	_check(int(session.missions_state["progress"].get("mission_solo_milestone", 0)) == 6, "battle: solo milestone reaches floor 6")
	var sixth: Dictionary = session.apply_battle_result(true, {})
	var sixth_progressed: Array = sixth.get("missions", {}).get("progressed", [])
	for entry in sixth_progressed:
		_check(String((entry as Dictionary).get("mission_id", "")) != "mission_five_victories", "battle: clamp prevents progress above required")
		_check(String((entry as Dictionary).get("mission_id", "")) != "mission_solo_milestone", "battle: clamp prevents solo milestone above required")

func _test_guild_progress() -> void:
	var session = _new_session()
	var report1: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(report1.get("ok", false)), "guild: first cycle ok")
	var mission_report1: Dictionary = report1.get("missions", {})
	_check(bool(mission_report1.get("ok", false)) and bool(mission_report1.get("changed", false)), "guild: mission report ok/changed")
	_check(int(session.missions_state["progress"].get("mission_guild_life", 0)) == 1, "guild: guild day counted")
	var successes1 := 0
	for check in (report1.get("skill_checks", []) as Array):
		if typeof(check) == TYPE_DICTIONARY and bool((check as Dictionary).get("success", false)):
			successes1 += 1
	_check(int(session.missions_state["progress"].get("mission_scouts", 0)) == mini(2, successes1), "guild: explore successes counted (%d)" % successes1)
	_check(int(session.missions_state["progress"].get("mission_first_victory", 0)) == 0, "guild: battle missions untouched by guild day")
	_check(not (session.missions_state["progress"] as Dictionary).has("mission_first_summon") and not (session.missions_state["progress"] as Dictionary).has("mission_party_of_three"), "guild: summon and party missions untouched by guild day")
	session.simulate_guild_cycle(1)
	var report3: Dictionary = session.simulate_guild_cycle(1)
	_check(int(session.missions_state["progress"].get("mission_guild_life", 0)) == 3, "guild: three days complete guild mission")
	var completed3: Array = report3.get("missions", {}).get("completed", [])
	var completed_ids: Array = []
	for entry in completed3:
		completed_ids.append(String((entry as Dictionary).get("mission_id", "")))
	_check(completed_ids.has("mission_guild_life"), "guild: guild mission completion reported on third day")
	var state_after: Dictionary = session.missions_state
	_check(int((state_after["progress"] as Dictionary).get("mission_guild_life", 0)) == 3, "guild: guild progress clamped at required")
	var no_mission_state: String = JSON.stringify(session.missions_state)
	var invalid: Dictionary = session.simulate_guild_cycle(0)
	_check(not bool(invalid.get("ok", true)), "guild: invalid cycles rejected")
	_check(JSON.stringify(session.missions_state) == no_mission_state, "guild: failed cycle does not change missions")
	# Multi-day cycle counts days and exploration together.
	var multi = _new_session()
	var multi_report: Dictionary = multi.simulate_guild_cycle(3)
	_check(bool(multi_report.get("ok", false)), "guild: 3-day cycle ok")
	_check(int(multi.missions_state["progress"].get("mission_guild_life", 0)) == 3, "guild: 3-day cycle completes guild mission")
	var multi_completed: Array = (multi_report.get("missions", {}) as Dictionary).get("completed", [])
	var multi_completed_ids: Array = []
	for entry in multi_completed:
		multi_completed_ids.append(String((entry as Dictionary).get("mission_id", "")))
	_check(multi_completed_ids.has("mission_guild_life"), "guild: report completed contains guild mission")
	_check(JSON.stringify(multi_completed).contains("mission_guild_life"), "guild: completed list serializable with id")

func _test_claim_mission() -> void:
	var session = _new_session()
	var not_ready: Dictionary = session.claim_mission("mission_first_victory")
	_check(not bool(not_ready.get("ok", true)) and String(not_ready.get("reason", "")) == "not_completed", "claim: incomplete mission rejected")
	_check(int(session.gold) == 100 and (session.missions_state["claimed"] as Dictionary).is_empty(), "claim: rejected claim changes nothing")
	session.apply_battle_result(true, {})
	var gold_before: int = session.gold
	var claimed: Dictionary = session.claim_mission("  mission_first_victory  ")
	_check(bool(claimed.get("ok", false)) and String(claimed.get("reason", "")) == "", "claim: completed mission claim ok")
	_check(String(claimed.get("mission_id", "")) == "mission_first_victory" and String(claimed.get("title", "")) == "Первый шаг к вершине" and int(claimed.get("reward_gold", 0)) == 40, "claim: result fields")
	_check(session.gold == gold_before + 40 and int(claimed.get("gold", -1)) == session.gold, "claim: gold increased by reward")
	_check(bool((session.missions_state["claimed"] as Dictionary).get("mission_first_victory", false)), "claim: state marked claimed")
	var again: Dictionary = session.claim_mission("mission_first_victory")
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "already_claimed", "claim: repeat rejected")
	_check(int(session.gold) == gold_before + 40, "claim: repeat does not change gold")
	var unknown: Dictionary = session.claim_mission("no_such_mission")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "mission_not_found", "claim: unknown mission rejected")
	var still_incomplete: Dictionary = session.claim_mission("mission_floor_3")
	_check(not bool(still_incomplete.get("ok", true)) and String(still_incomplete.get("reason", "")) == "not_completed", "claim: second incomplete mission rejected")
	_check(session.get_claimable_mission_count() == 0, "claim: no claimable missions left after claim")
	# Validate state remains saveable and valid.
	_check(session.save_progress(), "claim: save after claim succeeds")
	var reloaded = _reload_session()
	_check(bool((reloaded.missions_state["claimed"] as Dictionary).get("mission_first_victory", false)), "claim: claimed state persisted")
	_check(reloaded.gold == session.gold, "claim: gold persisted")

func _test_claim_completed() -> void:
	var session = _new_session()
	var nothing: Dictionary = session.claim_completed_missions()
	_check(not bool(nothing.get("ok", true)) and String(nothing.get("reason", "")) == "nothing_to_claim", "claim all: nothing when none ready")
	_check(session.gold == 100 and (session.missions_state["claimed"] as Dictionary).is_empty(), "claim all: failure changes nothing")
	session.apply_battle_result(true, {})
	session.apply_battle_result(true, {})
	var gold_before: int = session.gold
	_check(session.get_claimable_mission_count() == 2, "claim all: two missions claimable after two victories")
	var result: Dictionary = session.claim_completed_missions()
	_check(bool(result.get("ok", false)), "claim all: success")
	var entries: Array = result.get("missions", [])
	_check(entries.size() == 2 and int(result.get("count", -1)) == 2 and int(result.get("total_gold", -1)) == 100, "claim all: two missions, total 100")
	if entries.size() == 2:
		_check(String((entries[0] as Dictionary).get("mission_id", "")) == "mission_first_victory" and int((entries[0] as Dictionary).get("reward_gold", 0)) == 40, "claim all: first is first_victory 40")
		_check(String((entries[1] as Dictionary).get("mission_id", "")) == "mission_floor_3" and int((entries[1] as Dictionary).get("reward_gold", 0)) == 60, "claim all: second is floor_3 60")
	_check(session.gold == gold_before + 100 and int(result.get("gold", -1)) == session.gold, "claim all: gold increased by total")
	var claimed: Dictionary = session.missions_state["claimed"]
	_check(bool(claimed.get("mission_first_victory", false)) and bool(claimed.get("mission_floor_3", false)), "claim all: both marked claimed")
	_check(not claimed.has("mission_five_victories"), "claim all: incomplete not claimed")
	_check(session.get_claimable_mission_count() == 0, "claim all: nothing left claimable")
	var repeat: Dictionary = session.claim_completed_missions()
	_check(not bool(repeat.get("ok", true)) and String(repeat.get("reason", "")) == "nothing_to_claim", "claim all: repeat nothing_to_claim")
	_check(session.gold == gold_before + 100, "claim all: repeat does not change gold")

func _test_gold_limit() -> void:
	var session = _new_session()
	session.apply_battle_result(true, {})
	var gold_before: int = session.gold
	session.gold = 2147483647 - 10
	var limited: Dictionary = session.claim_mission("mission_first_victory")
	_check(not bool(limited.get("ok", true)) and String(limited.get("reason", "")) == "gold_limit", "gold limit: single claim rejected")
	_check(session.gold == 2147483647 - 10 and (session.missions_state["claimed"] as Dictionary).is_empty(), "gold limit: single claim changes nothing")
	var limited_all: Dictionary = session.claim_completed_missions()
	_check(not bool(limited_all.get("ok", true)) and String(limited_all.get("reason", "")) == "gold_limit", "gold limit: claim all rejected")
	_check(session.gold == 2147483647 - 10 and (session.missions_state["claimed"] as Dictionary).is_empty(), "gold limit: claim all changes nothing")
	# Exact boundary is allowed.
	session.gold = 2147483647 - 40
	var exact: Dictionary = session.claim_mission("mission_first_victory")
	_check(bool(exact.get("ok", false)) and session.gold == 2147483647, "gold limit: exact int32 boundary accepted")
	# Multi-claim overflow check: two missions total 100, threshold 60 left.
	var multi = _new_session()
	multi.apply_battle_result(true, {})
	multi.apply_battle_result(true, {})
	multi.gold = 2147483647 - 60
	var multi_limited: Dictionary = multi.claim_completed_missions()
	_check(not bool(multi_limited.get("ok", true)) and String(multi_limited.get("reason", "")) == "gold_limit", "gold limit: multi claim total overflow rejected")
	_check((multi.missions_state["claimed"] as Dictionary).is_empty(), "gold limit: multi claim overflow leaves state unchanged")

func _test_missions_unavailable_and_cache() -> void:
	var session = _new_session()
	_check(session.save_progress(), "unavailable: legacy session saved before reload")
	var fake_loader = FakeMissionsLoader.new()
	session.missions_loader = fake_loader
	session.load_or_create()
	_check(fake_loader.calls == 0, "unavailable: loader not called before content access")
	_check(session.get_missions().is_empty(), "unavailable: get_missions returns empty")
	_check(fake_loader.calls == 1, "unavailable: loader called once")
	_check(session.get_missions_error() == "fake missions failure", "unavailable: error exposed")
	_check(fake_loader.calls == 2, "unavailable: failed load not cached (retried)")
	_check(session.get_missions_view().is_empty() and session.get_claimable_mission_count() == 0, "unavailable: view empty")
	var victory: Dictionary = session.apply_battle_result(true, {})
	_check(not bool(victory.get("missions", {}).get("ok", true)) and String(victory.get("missions", {}).get("reason", "")) == "missions_unavailable", "unavailable: battle event reports missions_unavailable")
	_check(session.missions_state == {"progress": {}, "claimed": {}}, "unavailable: no progress stored")
	_check(session.claim_mission("mission_first_victory").get("reason", "") == "missions_unavailable", "unavailable: claim mission rejected safely")
	_check(session.claim_completed_missions().get("reason", "") == "missions_unavailable", "unavailable: claim all rejected safely")
	_check(session.gold == 100 + int(victory.get("gold_reward", 0)), "unavailable: only battle reward received")
	_check(session.save_progress(), "unavailable: session still saves")
	# Retry with a working loader succeeds (failure was not cached).
	session.missions_loader = MissionsLoader.new()
	var content: Array[Dictionary] = session.get_missions()
	_check(content.size() == 9 and session.get_missions_error().is_empty(), "unavailable: retry with working loader succeeds")
	# Fake loader with valid custom content is supported.
	var custom_session = GameSession.new(TEST_PATH)
	var custom_loader = FakeMissionsLoader.new()
	custom_loader.missions = [{"id": "m_custom", "title": "Своё", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 7}}]
	custom_session.missions_loader = custom_loader
	custom_session.load_or_create()
	_check(custom_session.get_missions().size() == 1, "unavailable: custom fake content loads")
	custom_session.apply_battle_result(true, {})
	_check(int(custom_session.missions_state["progress"].get("m_custom", 0)) == 1, "unavailable: custom mission progresses")
	var custom_claim: Dictionary = custom_session.claim_mission("m_custom")
	_check(bool(custom_claim.get("ok", false)) and int(custom_claim.get("reward_gold", 0)) == 7, "unavailable: custom mission claims")
	# Returned content is a deep copy; load_or_create resets cache and error.
	var mutable: Array[Dictionary] = session.get_missions()
	mutable[0]["title"] = "Изменено"
	_check(String(session.get_missions()[0].get("title", "")) != "Изменено", "cache: get_missions returns a copy")
	var failing_again = FakeMissionsLoader.new()
	session.missions_loader = failing_again
	session.load_or_create()
	_check(session.get_missions().is_empty() and session.get_missions_error() == "fake missions failure", "cache: load_or_create resets content cache")
	check_retry_after_reset_success()

func check_retry_after_reset_success() -> void:
	var session = _new_session()
	var mutable: Array[Dictionary] = session.get_missions()
	_check(mutable.size() == 9, "cache: real content loaded")
	mutable[0]["title"] = "Изменено"
	_check(String(session.get_missions()[0].get("title", "")) == "Первый шаг к вершине", "cache: cached content protected from caller mutation")

func _test_persistence_after_claim() -> void:
	var session = _new_session()
	# Build state with progress, completion and claims through public API.
	session.apply_battle_result(true, {})
	session.simulate_guild_cycle(1)
	session.claim_mission("mission_first_victory")
	var expected_state: String = JSON.stringify(session.missions_state)
	var expected_gold: int = session.gold
	_check(session.save_progress(), "persist: save after mixed progress/claims")
	var reloaded = _reload_session()
	_check(JSON.stringify(reloaded.missions_state) == expected_state, "persist: missions state roundtrip")
	_check(reloaded.gold == expected_gold, "persist: gold roundtrip")
	var reloaded_claim: Dictionary = reloaded.claim_mission("mission_first_victory")
	_check(String(reloaded_claim.get("reason", "")) == "already_claimed", "persist: claimed mission remains claimed after reload")
	var view: Array[Dictionary] = reloaded.get_missions_view()
	_check(bool(view[0].get("claimed", false)) and not bool(view[0].get("claimable", true)), "persist: view shows claimed mission")
	_check(view.size() == 9 and int(view[1].get("progress", -1)) == 2, "persist: second mission progress survives reload")

func _test_unknown_keys_limit_does_not_break_save() -> void:
	_cleanup()
	var raw_payload := _base_payload()
	var progress := {}
	var claimed := {}
	for index in range(SaveManagerScript.MAX_MISSION_KEYS):
		progress["unknown_%d" % index] = 1
		claimed["unknown_%d" % index] = true
	raw_payload["missions"] = {"progress": progress, "claimed": claimed}
	_check(_write_raw(TEST_PATH, JSON.stringify(raw_payload)), "limit: raw save written")
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	_check((session.missions_state["progress"] as Dictionary).size() == SaveManagerScript.MAX_MISSION_KEYS, "limit: 256 unknown progress keys loaded")
	var victory: Dictionary = session.apply_battle_result(true, {})
	_check(bool(victory.get("missions", {}).get("ok", false)), "limit: battle event processed")
	_check((session.missions_state["progress"] as Dictionary).size() > SaveManagerScript.MAX_MISSION_KEYS, "limit: in-memory progress grows past 256")
	_check(int(session.missions_state["progress"].get("mission_first_victory", 0)) == 1, "limit: known mission progressed")
	var claimed_result: Dictionary = session.claim_mission("mission_first_victory")
	_check(bool(claimed_result.get("ok", false)), "limit: known mission claimed")
	_check((session.missions_state["claimed"] as Dictionary).size() > SaveManagerScript.MAX_MISSION_KEYS, "limit: in-memory claimed grows past 256")
	_check(session.save_progress(), "limit: save succeeds after pruning unknown keys")
	var reloaded = _reload_session()
	_check((reloaded.missions_state["progress"] as Dictionary).size() <= 32, "limit: saved progress keeps only known missions")
	_check((reloaded.missions_state["claimed"] as Dictionary).size() <= 32, "limit: saved claimed keeps only known missions")
	_check(not (reloaded.missions_state["progress"] as Dictionary).has("unknown_0"), "limit: unknown progress keys pruned")
	_check(not (reloaded.missions_state["claimed"] as Dictionary).has("unknown_0"), "limit: unknown claimed keys pruned")
	_check(int(reloaded.missions_state["progress"].get("mission_first_victory", 0)) == 1, "limit: known progress persisted")
	_check(bool(reloaded.missions_state["claimed"].get("mission_first_victory", false)), "limit: known claim persisted")

func _test_solo_start_gating_and_new_missions() -> void:
	var session := _new_solo_session(TEST_PATH, 424242)
	_check(session.heroes.size() == 1, "solo: new game has one generated hero (got %d)" % session.heroes.size())
	_check(session.reserve.is_empty(), "solo: reserve empty on new game")
	_check(session.floor_number == 1 and session.gold == 100, "solo: floor 1 and 100 gold on new game")
	_check(session.solo_start and session.starter_seed == 424242, "solo: solo flag and injected starter seed")
	_check(session.missions_state == {"progress": {}, "claimed": {}}, "solo: default missions state")
	_check(session.get_missions().size() == 9 and session.get_missions_view().size() == 9, "solo: nine missions available")
	var hero_id := ""
	if not session.heroes.is_empty():
		hero_id = String(session.heroes[0].get("id", ""))
		# Этап H1: новая игра стартует авторским героем из стартового пула (Магнус).
		_check(hero_id == "magnus", "solo: authored starter id magnus (%s)" % hero_id)
		_check(not (session.heroes[0] as Dictionary).has("generation_seed"), "solo: starter is not procedurally generated")
		_check(not ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"].has(hero_id), "solo: starter not from fixed legacy roster")
	_check(session.is_guild_locked(), "solo: guild locked at start")
	# Гильдейские операции отклоняются без изменений состояния.
	var before_state := JSON.stringify({
		"heroes": session.heroes,
		"reserve": session.reserve,
		"gold": session.gold,
		"missions": session.missions_state,
		"gacha": session.gacha_state
	})
	var summon_blocked: Dictionary = session.summon_heroes("", false, 777)
	_check(not bool(summon_blocked.get("ok", true)) and String(summon_blocked.get("reason", "")) == "guild_locked", "solo: summon refused with guild_locked")
	var promote_blocked: Dictionary = session.promote_reserve_hero("any")
	_check(not bool(promote_blocked.get("ok", true)) and String(promote_blocked.get("reason", "")) == "guild_locked", "solo: promote refused with guild_locked")
	var demote_blocked: Dictionary = session.demote_party_hero(hero_id)
	_check(not bool(demote_blocked.get("ok", true)) and String(demote_blocked.get("reason", "")) == "guild_locked", "solo: demote refused with guild_locked")
	var swap_blocked: Dictionary = session.swap_reserve_and_party("a", "b")
	_check(not bool(swap_blocked.get("ok", true)) and String(swap_blocked.get("reason", "")) == "guild_locked", "solo: swap refused with guild_locked")
	var claim_blocked: Dictionary = session.claim_mission("mission_first_victory")
	_check(not bool(claim_blocked.get("ok", true)) and String(claim_blocked.get("reason", "")) == "guild_locked", "solo: single claim refused with guild_locked")
	var claim_all_blocked: Dictionary = session.claim_completed_missions()
	_check(not bool(claim_all_blocked.get("ok", true)) and String(claim_all_blocked.get("reason", "")) == "guild_locked", "solo: claim all refused with guild_locked")
	_check(JSON.stringify({
		"heroes": session.heroes,
		"reserve": session.reserve,
		"gold": session.gold,
		"missions": session.missions_state,
		"gacha": session.gacha_state
	}) == before_state, "solo: refused guild operations change nothing")
	# Сольные этажи копят прогресс заданий.
	var victory1: Dictionary = session.apply_battle_result(true, {})
	_check(bool(victory1.get("missions", {}).get("ok", false)), "solo: battle mission report ok")
	_check(not bool(victory1.get("guild_unlocked_now", true)), "solo: guild not unlocked after floor 1")
	var progress1: Dictionary = session.missions_state["progress"]
	_check(int(progress1.get("mission_first_victory", 0)) == 1, "solo: first victory mission progressed")
	_check(int(progress1.get("mission_floor_3", 0)) == 2, "solo: floor 3 mission tracks reached floor 2")
	_check(int(progress1.get("mission_solo_milestone", 0)) == 2, "solo: solo milestone tracks reached floor 2")
	_check(int(progress1.get("mission_five_victories", 0)) == 1, "solo: win counter progressed")
	_check(not progress1.has("mission_first_summon") and not progress1.has("mission_party_of_three"), "solo: summon/party missions untouched by battle")
	# Награды за задания закрыты до открытия гильдии.
	var blocked_claim: Dictionary = session.claim_mission("mission_first_victory")
	_check(String(blocked_claim.get("reason", "")) == "guild_locked", "solo: completed mission claim refused while locked")
	var blocked_all: Dictionary = session.claim_completed_missions()
	_check(String(blocked_all.get("reason", "")) == "guild_locked", "solo: completed missions claim refused while locked")
	_check(session.gold == 100 + int(victory1.get("gold_reward", 0)) and (session.missions_state.get("claimed", {}) as Dictionary).is_empty(), "solo: refused claim adds no gold and marks nothing")
	# Победы на этажах 2..5 открывают гильдию ровно один раз.
	var unlock_events := 0
	var last_step: Dictionary = {}
	for floor_cleared in range(2, 6):
		var step: Dictionary = session.apply_battle_result(true, {})
		if bool(step.get("guild_unlocked_now", false)):
			unlock_events += 1
		if floor_cleared == 5:
			last_step = step
	_check(unlock_events == 1 and bool(last_step.get("guild_unlocked_now", false)), "solo: guild unlock event fires once on floor 5")
	_check(session.floor_number == 6 and not session.is_guild_locked(), "solo: guild unlocked at floor 6")
	var solo_view := {}
	for entry in session.get_missions_view():
		solo_view[String(entry.get("mission_id", ""))] = entry
	_check(int((solo_view.get("mission_solo_milestone", {}) as Dictionary).get("progress", 0)) == 6 and bool((solo_view.get("mission_solo_milestone", {}) as Dictionary).get("completed", false)), "solo: solo milestone completed at floor 6")
	_check(bool((solo_view.get("mission_five_victories", {}) as Dictionary).get("completed", false)), "solo: five victories mission completed")
	_check(bool((solo_view.get("mission_floor_8", {}) as Dictionary).get("completed", true)) == false and int((solo_view.get("mission_floor_8", {}) as Dictionary).get("progress", 0)) == 6, "solo: floor 8 mission tracks floor 6 without completing")
	# Первые награды после открытия: 40 + 60 + 80 + 120 = 300.
	var claim: Dictionary = session.claim_completed_missions()
	_check(bool(claim.get("ok", false)) and int(claim.get("total_gold", -1)) == 300, "solo: claimable missions total 300 gold after unlock (got %d)" % int(claim.get("total_gold", -1)))
	_check(int(claim.get("count", -1)) == 4, "solo: four missions claimed after unlock")
	# Призыв после открытия продвигает summon_heroes и party_size.
	var gold_before_summon: int = session.gold
	var summon: Dictionary = session.summon_heroes("", false, 20260101)
	_check(bool(summon.get("ok", false)) and session.gold == gold_before_summon - 100, "solo: summon works after unlock and costs 100 (%s)" % String(summon.get("reason", "")))
	var summon_report: Variant = summon.get("missions", null)
	_check(typeof(summon_report) == TYPE_DICTIONARY and bool((summon_report as Dictionary).get("ok", false)), "solo: summon reports mission event")
	var roster_report: Variant = summon.get("roster_missions", null)
	_check(typeof(roster_report) == TYPE_DICTIONARY and bool((roster_report as Dictionary).get("ok", false)), "solo: summon reports roster mission event when hero joins party")
	var party_size_after_summon := session.heroes.size()
	_check(party_size_after_summon >= 2, "solo: summoned hero joins party (%d)" % party_size_after_summon)
	var after_summon := {}
	for entry in session.get_missions_view():
		after_summon[String(entry.get("mission_id", ""))] = entry
	_check(int((after_summon.get("mission_first_summon", {}) as Dictionary).get("progress", 0)) == 1, "solo: first summon mission progressed")
	_check(bool((after_summon.get("mission_first_summon", {}) as Dictionary).get("completed", false)), "solo: first summon mission completed")
	_check(int((after_summon.get("mission_party_of_three", {}) as Dictionary).get("progress", 0)) == party_size_after_summon, "solo: party size mission tracks party size")
	# Добираем отряд до трёх героев детерминированными призывами.
	var attempts := 0
	while session.heroes.size() < 3 and attempts < 12:
		attempts += 1
		var extra: Dictionary = session.summon_heroes("", false, 3000000 + attempts)
		if not bool(extra.get("ok", false)):
			break
	_check(session.heroes.size() == 3, "solo: party reaches three heroes by summons (%d)" % session.heroes.size())
	var after_three := {}
	for entry in session.get_missions_view():
		after_three[String(entry.get("mission_id", ""))] = entry
	_check(int((after_three.get("mission_party_of_three", {}) as Dictionary).get("progress", 0)) == 3, "solo: party of three mission reaches 3")
	_check(bool((after_three.get("mission_party_of_three", {}) as Dictionary).get("completed", false)), "solo: party of three mission completed")
	# Demote/promote возвращают отчёт по событиям состава.
	var last_id := String(session.heroes[session.heroes.size() - 1].get("id", ""))
	var demote: Dictionary = session.demote_party_hero(last_id)
	var demote_report: Variant = demote.get("missions", null)
	_check(bool(demote.get("ok", false)) and typeof(demote_report) == TYPE_DICTIONARY and bool((demote_report as Dictionary).get("ok", false)), "solo: demote works and reports roster mission event")
	var promote: Dictionary = session.promote_reserve_hero(last_id)
	var promote_report: Variant = promote.get("missions", null)
	_check(bool(promote.get("ok", false)) and typeof(promote_report) == TYPE_DICTIONARY and bool((promote_report as Dictionary).get("ok", false)), "solo: promote works and reports roster mission event")
	# Награды за призыв и отряд (60 + 80) доступны после открытия.
	var claim_after: Dictionary = session.claim_completed_missions()
	_check(bool(claim_after.get("ok", false)) and int(claim_after.get("total_gold", -1)) == 60 + 80, "solo: summon and party missions claim 140 gold (got %d)" % int(claim_after.get("total_gold", -1)))
