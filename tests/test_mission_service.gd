extends SceneTree

const MissionServiceScript = preload("res://scripts/domain/missions/mission_service.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nMissionService tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _run_tests() -> void:
	_test_default_and_normalize_state()
	_test_list_missions_initial_and_malformed()
	_test_battle_victory_progress()
	_test_reach_floor_clamp_and_idempotence()
	_test_win_battles_clamp_and_claimed_skip()
	_test_guild_day_progress()
	_test_invalid_events()
	_test_claim_mission()
	_test_claim_completed()
	_test_inputs_not_mutated_and_determinism()
	_test_summon_and_roster_events()

# Одиночный старт: цели `summon_heroes` (событие summon_result) и
# `party_size` (событие roster_update) из data/missions.json.
func _test_summon_and_roster_events() -> void:
	var service = MissionServiceScript.new()
	var missions: Array = [
		{"id": "m_summon2", "title": "Два призыва", "description": "Описание.", "objective": {"type": "summon_heroes", "required": 2}, "rewards": {"gold": 60}},
		{"id": "m_party3", "title": "Отряд из трёх", "description": "Описание.", "objective": {"type": "party_size", "required": 3}, "rewards": {"gold": 80}},
		{"id": "m_win1", "title": "Победа", "description": "Описание.", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 40}}
	]
	var initial: Dictionary = service.default_state()
	var view: Array[Dictionary] = service.list_missions(missions, initial)
	_check(view.size() == 3, "summon/roster: list includes new objective types")
	if view.size() == 3:
		_check(String(view[0].get("objective_type", "")) == "summon_heroes", "summon/roster: summon objective listed")
		_check(String(view[1].get("objective_type", "")) == "party_size", "summon/roster: party size objective listed")
	# summon_result: +count с ограничением required; другие события не трогают цель.
	var state := {"progress": {}, "claimed": {}}
	var summon_one: Dictionary = service.apply_event(missions, state, {"type": "summon_result", "count": 1})
	_check(bool(summon_one.get("ok", false)) and bool(summon_one.get("changed", false)), "summon event: applied")
	var summon_entry := _progress_entry(summon_one.get("progressed", []), "m_summon2")
	_check(int(summon_entry.get("progress", 0)) == 1 and not bool(summon_entry.get("completed", true)), "summon event: progress 1/2, not completed")
	_check((summon_one.get("state", {}) as Dictionary)["progress"].has("m_summon2"), "summon event: state updated")
	_check(not (summon_one.get("state", {}) as Dictionary)["progress"].has("m_party3"), "summon event: party size objective untouched")
	state = summon_one["state"]
	var summon_two: Dictionary = service.apply_event(missions, state, {"type": "summon_result", "count": 5})
	var summon_done := _progress_entry(summon_two.get("progressed", []), "m_summon2")
	_check(int(summon_done.get("progress", 0)) == 2 and bool(summon_done.get("completed", false)), "summon event: clamped to required and completed")
	_check((summon_two.get("completed", []) as Array).size() == 1, "summon event: one completion reported")
	# Повторное событие после клэмпа не меняет прогресс и не даёт повторного завершения.
	var summon_again: Dictionary = service.apply_event(missions, summon_two["state"], {"type": "summon_result", "count": 3})
	_check(bool(summon_again.get("ok", false)) and not bool(summon_again.get("changed", true)) and (summon_again.get("completed", []) as Array).is_empty(), "summon event: saturated progress is idempotent")
	# roster_update: party_size = max(progress, party_size), ограничение required; reserve_size проверяется.
	var roster_init := {"progress": {}, "claimed": {}}
	var roster_two: Dictionary = service.apply_event(missions, roster_init, {"type": "roster_update", "party_size": 2, "reserve_size": 0})
	var roster_entry := _progress_entry(roster_two.get("progressed", []), "m_party3")
	_check(bool(roster_two.get("ok", false)) and int(roster_entry.get("progress", 0)) == 2 and not bool(roster_entry.get("completed", true)), "roster event: party size 2/3")
	_check(not (roster_two.get("state", {}) as Dictionary)["progress"].has("m_summon2"), "roster event: summon objective untouched")
	var roster_same: Dictionary = service.apply_event(missions, roster_two["state"], {"type": "roster_update", "party_size": 1})
	_check(bool(roster_same.get("ok", false)) and not bool(roster_same.get("changed", true)), "roster event: smaller party does not reduce progress")
	var roster_full: Dictionary = service.apply_event(missions, roster_two["state"], {"type": "roster_update", "party_size": 5, "reserve_size": 3})
	var roster_done := _progress_entry(roster_full.get("progressed", []), "m_party3")
	_check(int(roster_done.get("progress", 0)) == 3 and bool(roster_done.get("completed", false)), "roster event: clamped to required and completed")
	# Некорректные события отклоняются без изменения состояния.
	var invalid_events: Array[Dictionary] = [
		{"type": "summon_result"},
		{"type": "summon_result", "count": 0},
		{"type": "summon_result", "count": 1.5},
		{"type": "summon_result", "count": "1"},
		{"type": "roster_update"},
		{"type": "roster_update", "party_size": 0},
		{"type": "roster_update", "party_size": 2.5},
		{"type": "roster_update", "party_size": 2, "reserve_size": -1},
		{"type": "roster_update", "party_size": 2, "reserve_size": "0"}
	]
	for event in invalid_events:
		var invalid_result: Dictionary = service.apply_event(missions, roster_two["state"], event)
		_check(not bool(invalid_result.get("ok", true)) and String(invalid_result.get("reason", "")) == "invalid_event", "invalid event rejected: %s" % JSON.stringify(event))
		_check(JSON.stringify(invalid_result.get("state", {})) == JSON.stringify(roster_two["state"]), "invalid event leaves state unchanged: %s" % JSON.stringify(event))
	# Цель summon_heroes не реагирует на battle_victory/guild_day, party_size — на summon_result.
	var victory: Dictionary = service.apply_event(missions, roster_two["state"], {"type": "battle_victory", "floor": 4})
	_check(bool(victory.get("ok", false)) and bool(victory.get("changed", false)) and _progress_entry(victory.get("progressed", []), "m_win1").size() > 0, "battle victory still progresses win_battles")
	for entry in (victory.get("progressed", []) as Array):
		var progressed_id := String((entry as Dictionary).get("mission_id", ""))
		_check(progressed_id == "m_win1", "battle victory does not progress summon/party objectives (%s)" % progressed_id)
	# Claimed-задания не получают прогресс повторно.
	var claimed_state := {"progress": {}, "claimed": {"m_summon2": true}}
	var claimed_event: Dictionary = service.apply_event(missions, claimed_state, {"type": "summon_result", "count": 1})
	_check(bool(claimed_event.get("ok", false)) and not (claimed_event.get("state", {}) as Dictionary)["progress"].has("m_summon2"), "claimed summon mission skipped")

func _missions() -> Array:
	return [
		{"id": "m_win1", "title": "Одна победа", "description": "Описание 1.", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 40}},
		{"id": "m_floor3", "title": "Третий этаж", "description": "Описание 2.", "objective": {"type": "reach_floor", "required": 3}, "rewards": {"gold": 60}},
		{"id": "m_guild3", "title": "Три дня", "description": "Описание 3.", "objective": {"type": "guild_days", "required": 3}, "rewards": {"gold": 45}},
		{"id": "m_explore2", "title": "Две разведки", "description": "Описание 4.", "objective": {"type": "explore_successes", "required": 2}, "rewards": {"gold": 35}},
		{"id": "m_win5", "title": "Пять побед", "description": "Описание 5.", "objective": {"type": "win_battles", "required": 5}, "rewards": {"gold": 120}}
	]

func _snapshot(value: Variant) -> String:
	return JSON.stringify(value)

func _progress_entry(entries: Array, mission_id: String) -> Dictionary:
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("mission_id", "")) == mission_id:
			return entry
	return {}

func _test_default_and_normalize_state() -> void:
	var service = MissionServiceScript.new()
	var default_state: Dictionary = service.default_state()
	_check(typeof(default_state.get("progress", null)) == TYPE_DICTIONARY and typeof(default_state.get("claimed", null)) == TYPE_DICTIONARY, "default: progress/claimed maps")
	_check((default_state["progress"] as Dictionary).is_empty() and (default_state["claimed"] as Dictionary).is_empty(), "default: maps empty")
	default_state["progress"]["mutated"] = 5
	_check(service.default_state()["progress"].is_empty(), "default: fresh copy each call")
	_check(service.normalize_state(null) == {"progress": {}, "claimed": {}}, "normalize: null -> default")
	_check(service.normalize_state("bad") == {"progress": {}, "claimed": {}}, "normalize: non-dict -> default")
	_check(service.normalize_state([]) == {"progress": {}, "claimed": {}}, "normalize: array -> default")
	var normalized: Dictionary = service.normalize_state({
		"progress": {" m_win1 ": 2, "m_floor3": 3.0, "neg": -1, "frac": 2.5, "str": "3", "bool": true, "big": 2147483648, "": 4, "  ": 5},
		"claimed": {"m_win1": true, "m_no": false, "m_str": "true", "m_one": 1, "": true},
		"extra": {"ignore": true}
	})
	var progress: Dictionary = normalized["progress"]
	_check(int(progress.get("m_win1", -1)) == 2 and typeof(progress.get("m_win1", null)) == TYPE_INT, "normalize: trim key and int value")
	_check(int(progress.get("m_floor3", -1)) == 3 and typeof(progress.get("m_floor3", null)) == TYPE_INT, "normalize: integral float normalized to int")
	_check(not progress.has("neg") and not progress.has("frac") and not progress.has("str") and not progress.has("bool") and not progress.has("big"), "normalize: invalid progress values dropped")
	_check(not progress.has("") and not progress.has("  "), "normalize: empty keys dropped")
	var claimed: Dictionary = normalized["claimed"]
	_check(bool(claimed.get("m_win1", false)) and claimed.size() == 1, "normalize: only true claimed entries kept")
	var non_string_keys: Dictionary = service.normalize_state({"progress": {1: 2}, "claimed": {2: true}})
	_check((non_string_keys["progress"] as Dictionary).is_empty() and (non_string_keys["claimed"] as Dictionary).is_empty(), "normalize: non-string keys dropped")
	var collided: Dictionary = service.normalize_state({
		"progress": {"m": 1, " m ": 2, "n": 3.0},
		"claimed": {"c": true, " c ": true, "k": true}
	})
	var collided_progress: Dictionary = collided["progress"]
	var collided_claimed: Dictionary = collided["claimed"]
	_check(not collided_progress.has("m") and int(collided_progress.get("n", -1)) == 3, "normalize: colliding progress keys dropped")
	_check(not collided_claimed.has("c") and bool(collided_claimed.get("k", false)) and collided_claimed.size() == 1, "normalize: colliding claimed keys dropped")

func _test_list_missions_initial_and_malformed() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var view: Array[Dictionary] = service.list_missions(missions, service.default_state())
	_check(view.size() == 5, "list: five missions")
	if view.size() == 5:
		var first: Dictionary = view[0]
		_check(String(first.get("mission_id", "")) == "m_win1", "list: order and id")
		_check(String(first.get("title", "")) == "Одна победа", "list: title")
		_check(String(first.get("description", "")) == "Описание 1.", "list: description")
		_check(String(first.get("objective_type", "")) == "win_battles", "list: objective type")
		_check(int(first.get("required", 0)) == 1, "list: required")
		_check(int(first.get("progress", -1)) == 0, "list: initial progress zero")
		_check(not bool(first.get("completed", true)) and not bool(first.get("claimed", true)) and not bool(first.get("claimable", true)), "list: initial flags false")
		_check(int(first.get("reward_gold", 0)) == 40, "list: reward gold")
	var mixed: Array = [
		"not a mission",
		{"id": "", "title": "X", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "bad_type", "title": "X", "description": "D", "objective": {"type": "nope", "required": 1}, "rewards": {"gold": 1}},
		{"id": "bad_required", "title": "X", "description": "D", "objective": {"type": "win_battles", "required": 0}, "rewards": {"gold": 1}},
		{"id": "bad_gold", "title": "X", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": -1}},
		{"id": "no_title", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "empty_title", "title": "  ", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "numeric_title", "title": 7, "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "no_description", "title": "T", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "empty_description", "title": "T", "description": "  ", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "numeric_description", "title": "T", "description": 7, "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 1}},
		{"id": "good", "title": "  Хорошее  ", "description": "  Описание  ", "objective": {"type": "win_battles", "required": 1.0}, "rewards": {"gold": 10.0}},
		{"id": "good", "title": "Дубль", "description": "D2", "objective": {"type": "win_battles", "required": 9}, "rewards": {"gold": 99}}
	]
	var mixed_view: Array[Dictionary] = service.list_missions(mixed, {})
	_check(mixed_view.size() == 1, "list: malformed and duplicate missions skipped")
	if mixed_view.size() == 1:
		var entry: Dictionary = mixed_view[0]
		_check(String(entry.get("mission_id", "")) == "good", "list: valid mission kept")
		_check(String(entry.get("title", "")) == "Хорошее" and String(entry.get("description", "")) == "Описание", "list: title/description trimmed")
		_check(int(entry.get("required", 0)) == 1 and int(entry.get("reward_gold", -1)) == 10, "list: integral floats accepted")
	var claimed_state := {"progress": {}, "claimed": {"m_win1": true}}
	var claimed_view: Array[Dictionary] = service.list_missions(missions, claimed_state)
	_check(int(claimed_view[0].get("progress", -1)) == 1 and bool(claimed_view[0].get("completed", false)) and bool(claimed_view[0].get("claimed", false)) and not bool(claimed_view[0].get("claimable", true)), "list: claimed implies completed and progress=required")

func _test_battle_victory_progress() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var result: Dictionary = service.apply_event(missions, service.default_state(), {"type": "battle_victory", "floor": 2})
	_check(bool(result.get("ok", false)) and bool(result.get("changed", false)), "battle: victory ok and changed")
	_check(String(result.get("event_type", "")) == "battle_victory", "battle: event type echoed")
	var progressed: Array = result.get("progressed", [])
	var completed: Array = result.get("completed", [])
	_check(progressed.size() == 3, "battle: three missions progressed (win1, floor3, win5)")
	_check(completed.size() == 1, "battle: one mission completed")
	var win1 := _progress_entry(progressed, "m_win1")
	_check(not win1.is_empty() and int(win1.get("progress_before", -1)) == 0 and int(win1.get("progress", -1)) == 1 and int(win1.get("required", 0)) == 1, "battle: win1 0->1")
	_check(bool(win1.get("completed", false)) and int(win1.get("reward_gold", 0)) == 40 and String(win1.get("title", "")) == "Одна победа", "battle: win1 completed with reward/title")
	var floor_entry := _progress_entry(progressed, "m_floor3")
	_check(not floor_entry.is_empty() and int(floor_entry.get("progress", -1)) == 2 and not bool(floor_entry.get("completed", true)), "battle: floor3 progress 2/3 not completed")
	var win5 := _progress_entry(progressed, "m_win5")
	_check(not win5.is_empty() and int(win5.get("progress", -1)) == 1 and not bool(win5.get("completed", true)), "battle: win5 progress 1/5")
	_check(String(_progress_entry(completed, "m_win1").get("mission_id", "")) == "m_win1", "battle: completed contains win1")
	_check(_progress_entry(progressed, "m_guild3").is_empty() and _progress_entry(progressed, "m_explore2").is_empty(), "battle: guild missions unaffected")
	var state: Dictionary = result["state"]
	var progress_map: Dictionary = state["progress"]
	_check(int(progress_map.get("m_win1", 0)) == 1 and int(progress_map.get("m_floor3", 0)) == 2 and int(progress_map.get("m_win5", 0)) == 1, "battle: state progress stored")
	_check(not progress_map.has("m_guild3") and not progress_map.has("m_explore2"), "battle: untouched missions absent from progress")
	# Second victory (new floor 3).
	var result2: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": 3})
	var progressed2: Array = result2.get("progressed", [])
	var completed2: Array = result2.get("completed", [])
	_check(progressed2.size() == 2, "battle2: win1 not progressed again; floor3 and win5 progressed")
	_check(completed2.size() == 1 and String((completed2[0] as Dictionary).get("mission_id", "")) == "m_floor3", "battle2: floor3 completed")
	_check(_progress_entry(progressed2, "m_win1").is_empty(), "battle2: completed win1 excluded")
	# Defeat has no mission event path in the service: unknown event type is rejected without changes.
	var defeat: Dictionary = service.apply_event(missions, state, {"type": "battle_defeat"})
	_check(not bool(defeat.get("ok", true)) and String(defeat.get("reason", "")) == "invalid_event", "battle: unknown event rejected")
	_check((defeat["state"] as Dictionary) == service.normalize_state(state), "battle: rejected event does not change state")

func _test_reach_floor_clamp_and_idempotence() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var state: Dictionary = service.default_state()
	var first: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": 2})
	state = first["state"]
	_check(int((state["progress"] as Dictionary).get("m_floor3", 0)) == 2, "floor: progress 2")
	var lower: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": 1})
	_check(int((lower["state"]["progress"] as Dictionary).get("m_floor3", 0)) == 2, "floor: lower floor does not decrease progress")
	var high: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": 50})
	_check(int((high["state"]["progress"] as Dictionary).get("m_floor3", 0)) == 3, "floor: clamps at required")
	_check(_progress_entry(high.get("completed", []), "m_floor3").size() > 0, "floor: completed at clamp")
	var after: Dictionary = service.apply_event(missions, high["state"], {"type": "battle_victory", "floor": 1})
	_check(_progress_entry(after.get("progressed", []), "m_floor3").is_empty(), "floor: already completed not reported again")

func _test_win_battles_clamp_and_claimed_skip() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var state: Dictionary = service.default_state()
	for victory in range(1, 6):
		var result: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": victory + 1})
		state = result["state"]
	_check(int((state["progress"] as Dictionary).get("m_win5", 0)) == 5, "win5: reaches 5")
	var extra: Dictionary = service.apply_event(missions, state, {"type": "battle_victory", "floor": 7})
	_check(_progress_entry(extra.get("progressed", []), "m_win5").is_empty(), "win5: no progress past required")
	_check(not bool(extra.get("changed", true)), "win5: all completed missions make event unchanged")
	# Claimed missions are skipped; missing claimed progress does not regress.
	var claimed_state := {"progress": {"m_win1": 1}, "claimed": {"m_win1": true, "m_floor3": true}}
	var skipped: Dictionary = service.apply_event(missions, claimed_state, {"type": "battle_victory", "floor": 3})
	var skipped_progressed: Array = skipped.get("progressed", [])
	_check(_progress_entry(skipped_progressed, "m_win1").is_empty(), "claimed: win1 not progressed")
	_check(_progress_entry(skipped_progressed, "m_floor3").is_empty(), "claimed: floor3 not progressed without stored progress")
	_check(not (skipped["state"]["progress"] as Dictionary).has("m_floor3"), "claimed: missing progress not created")
	_check(_progress_entry(skipped_progressed, "m_win5").size() > 0, "claimed: unclaimed win5 still progresses")

func _test_guild_day_progress() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var result: Dictionary = service.apply_event(missions, service.default_state(), {"type": "guild_day", "days": 2, "explore_successes": 1})
	_check(bool(result.get("ok", false)) and bool(result.get("changed", false)), "guild: event ok/changed")
	var progressed: Array = result.get("progressed", [])
	var completed: Array = result.get("completed", [])
	_check(progressed.size() == 2 and completed.is_empty(), "guild: two progressed, none completed")
	var guild_entry := _progress_entry(progressed, "m_guild3")
	_check(int(guild_entry.get("progress", -1)) == 2 and not bool(guild_entry.get("completed", true)), "guild: days 2/3")
	var explore_entry := _progress_entry(progressed, "m_explore2")
	_check(int(explore_entry.get("progress", -1)) == 1 and not bool(explore_entry.get("completed", true)), "guild: explore 1/2")
	_check(_progress_entry(progressed, "m_win1").is_empty() and _progress_entry(progressed, "m_floor3").is_empty() and _progress_entry(progressed, "m_win5").is_empty(), "guild: battle missions unaffected")
	var result2: Dictionary = service.apply_event(missions, result["state"], {"type": "guild_day", "days": 1, "explore_successes": 1})
	_check((result2.get("completed", []) as Array).size() == 2, "guild2: both guild missions completed")
	_check(String((result2["completed"][0] as Dictionary).get("mission_id", "")) == "m_guild3" and String((result2["completed"][1] as Dictionary).get("mission_id", "")) == "m_explore2", "guild2: completion order follows content")
	var result3: Dictionary = service.apply_event(missions, result2["state"], {"type": "guild_day", "days": 3, "explore_successes": 5})
	_check(not bool(result3.get("changed", true)) and (result3.get("progressed", []) as Array).is_empty(), "guild3: completed missions unchanged")
	# explore_successes optional; zero successes still advance guild days.
	var no_explore: Dictionary = service.apply_event(missions, service.default_state(), {"type": "guild_day", "days": 3})
	_check(int((no_explore["state"]["progress"] as Dictionary).get("m_guild3", 0)) == 3 and not (no_explore["state"]["progress"] as Dictionary).has("m_explore2"), "guild: omitted explore successes only advance days")
	var zero_explore: Dictionary = service.apply_event(missions, service.default_state(), {"type": "guild_day", "days": 1, "explore_successes": 0})
	_check(int((zero_explore["state"]["progress"] as Dictionary).get("m_guild3", 0)) == 1 and not (zero_explore["state"]["progress"] as Dictionary).has("m_explore2"), "guild: zero explore successes only advance days")

func _test_invalid_events() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var base_state := {"progress": {"m_win1": 1}, "claimed": {}}
	var cases: Array = [
		[null, "null event"],
		["battle_victory", "string event"],
		[{}, "empty event"],
		[{"type": ""}, "empty type"],
		[{"type": "unknown"}, "unknown type"],
		[{"type": "battle_victory"}, "missing floor"],
		[{"type": "battle_victory", "floor": 0}, "floor zero"],
		[{"type": "battle_victory", "floor": -2}, "negative floor"],
		[{"type": "battle_victory", "floor": 1.5}, "fractional floor"],
		[{"type": "battle_victory", "floor": "2"}, "string floor"],
		[{"type": "battle_victory", "floor": true}, "bool floor"],
		[{"type": "guild_day"}, "missing days"],
		[{"type": "guild_day", "days": 0}, "zero days"],
		[{"type": "guild_day", "days": -1}, "negative days"],
		[{"type": "guild_day", "days": 1.5}, "fractional days"],
		[{"type": "guild_day", "days": "1"}, "string days"],
		[{"type": "guild_day", "days": true}, "bool days"],
		[{"type": "guild_day", "days": 1, "explore_successes": -1}, "negative explore successes"],
		[{"type": "guild_day", "days": 1, "explore_successes": 1.5}, "fractional explore successes"],
		[{"type": "guild_day", "days": 1, "explore_successes": "1"}, "string explore successes"],
		[{"type": "guild_day", "days": 1, "explore_successes": true}, "bool explore successes"]
	]
	for case in cases:
		var result: Dictionary = service.apply_event(missions, base_state, case[0])
		_check(not bool(result.get("ok", true)) and String(result.get("reason", "")) == "invalid_event", "invalid: rejects %s" % String(case[1]))
		_check(not bool(result.get("changed", true)) and (result.get("progressed", []) as Array).is_empty() and (result.get("completed", []) as Array).is_empty(), "invalid: no progress for %s" % String(case[1]))
		_check((result["state"] as Dictionary) == service.normalize_state(base_state), "invalid: state unchanged for %s" % String(case[1]))

func _test_claim_mission() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var state := {"progress": {"m_win1": 1, "m_floor3": 2}, "claimed": {}}
	var not_ready: Dictionary = service.claim_mission(missions, state, "m_floor3")
	_check(not bool(not_ready.get("ok", true)) and String(not_ready.get("reason", "")) == "not_completed", "claim: incomplete rejected")
	_check(not (not_ready["state"]["claimed"] as Dictionary).has("m_floor3"), "claim: rejected claim does not mark claimed")
	_check(int(not_ready.get("reward_gold", -1)) == 60 and String(not_ready.get("title", "")) == "Третий этаж", "claim: failure reports title/reward")
	var unknown: Dictionary = service.claim_mission(missions, state, "nope")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "mission_not_found", "claim: unknown mission rejected")
	var empty: Dictionary = service.claim_mission(missions, state, "   ")
	_check(not bool(empty.get("ok", true)) and String(empty.get("reason", "")) == "mission_not_found", "claim: empty id rejected")
	var ok: Dictionary = service.claim_mission(missions, state, "  m_win1  ")
	_check(bool(ok.get("ok", false)) and String(ok.get("reason", "")) == "", "claim: completed mission accepted")
	_check(String(ok.get("mission_id", "")) == "m_win1" and String(ok.get("title", "")) == "Одна победа" and int(ok.get("reward_gold", 0)) == 40, "claim: trims id and reports title/reward")
	_check(bool((ok["state"]["claimed"] as Dictionary).get("m_win1", false)), "claim: state marks claimed")
	_check(not (state["claimed"] as Dictionary).has("m_win1"), "claim: input state not mutated")
	var again: Dictionary = service.claim_mission(missions, ok["state"], "m_win1")
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "already_claimed", "claim: double claim rejected")
	_check(int(again.get("reward_gold", -1)) == 40 and String(again.get("title", "")) == "Одна победа", "claim: already claimed reports title/reward")
	var claimed_without_progress := {"progress": {}, "claimed": {"m_win1": true}}
	var claimed_again: Dictionary = service.claim_mission(missions, claimed_without_progress, "m_win1")
	_check(not bool(claimed_again.get("ok", true)) and String(claimed_again.get("reason", "")) == "already_claimed", "claim: claimed without progress still already_claimed")
	var malformed: Dictionary = service.claim_mission(["bad", {"id": "bad", "objective": {"type": "x", "required": 1}, "rewards": {"gold": 1}}], {"progress": {"bad": 1}, "claimed": {}}, "bad")
	_check(not bool(malformed.get("ok", true)) and String(malformed.get("reason", "")) == "mission_not_found", "claim: malformed mission definitions not claimable")

func _test_claim_completed() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var none: Dictionary = service.claim_completed(missions, service.default_state())
	_check(not bool(none.get("ok", true)) and String(none.get("reason", "")) == "nothing_to_claim", "claim all: nothing when nothing completed")
	_check(int(none.get("count", -1)) == 0 and int(none.get("total_gold", -1)) == 0 and (none.get("missions", []) as Array).is_empty(), "claim all: empty failure payload")
	var state := {
		"progress": {"m_win1": 1, "m_floor3": 3, "m_guild3": 2, "m_win5": 5},
		"claimed": {"m_floor3": true}
	}
	var result: Dictionary = service.claim_completed(missions, state)
	_check(bool(result.get("ok", false)), "claim all: success")
	_check((result.get("missions", []) as Array).size() == 2, "claim all: two unclaimed completed missions in order")
	_check(int(result.get("count", -1)) == 2 and int(result.get("total_gold", -1)) == 160, "claim all: count 2 total 160")
	var entries: Array = result.get("missions", [])
	if entries.size() == 2:
		_check(String((entries[0] as Dictionary).get("mission_id", "")) == "m_win1" and int((entries[0] as Dictionary).get("reward_gold", 0)) == 40, "claim all: first entry win1")
		_check(String((entries[1] as Dictionary).get("mission_id", "")) == "m_win5" and int((entries[1] as Dictionary).get("reward_gold", 0)) == 120, "claim all: second entry win5")
	var claimed_map: Dictionary = result["state"]["claimed"]
	_check(bool(claimed_map.get("m_win1", false)) and bool(claimed_map.get("m_floor3", false)) and bool(claimed_map.get("m_win5", false)), "claim all: all marked claimed")
	_check(not claimed_map.has("m_guild3") and not claimed_map.has("m_explore2"), "claim all: incomplete/untouched not claimed")
	_check(not (state["claimed"] as Dictionary).has("m_win1"), "claim all: input state not mutated")
	var again: Dictionary = service.claim_completed(missions, result["state"])
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "nothing_to_claim", "claim all: repeat gives nothing_to_claim")
	# Malformed/duplicate definitions are skipped and not double counted.
	var mixed: Array = [
		"bad",
		{"id": "dup", "title": "Дубликат 1", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 10}},
		{"id": "dup", "title": "Дубликат 2", "description": "D", "objective": {"type": "win_battles", "required": 1}, "rewards": {"gold": 99}}
	]
	var mixed_result: Dictionary = service.claim_completed(mixed, {"progress": {"dup": 1}, "claimed": {}})
	_check(bool(mixed_result.get("ok", false)) and int(mixed_result.get("total_gold", -1)) == 10 and (mixed_result.get("missions", []) as Array).size() == 1, "claim all: duplicate id counted once")
	_check(String(((mixed_result.get("missions", []) as Array)[0] as Dictionary).get("title", "")) == "Дубликат 1", "claim all: first duplicate definition wins")

func _test_inputs_not_mutated_and_determinism() -> void:
	var service = MissionServiceScript.new()
	var missions := _missions()
	var missions_before := _snapshot(missions)
	var state := {"progress": {"m_win1": 1}, "claimed": {}}
	var state_before := _snapshot(state)
	var event := {"type": "battle_victory", "floor": 3}
	var event_before := _snapshot(event)
	var first: Dictionary = service.apply_event(missions, state, event)
	var second: Dictionary = service.apply_event(missions, state, event)
	_check(_snapshot(missions) == missions_before, "immutability: missions unchanged after apply_event")
	_check(_snapshot(state) == state_before, "immutability: state unchanged after apply_event")
	_check(_snapshot(event) == event_before, "immutability: event unchanged")
	_check(_snapshot(first) == _snapshot(second), "determinism: same inputs give same result")
	var view_a: Array[Dictionary] = service.list_missions(missions, state)
	var view_b: Array[Dictionary] = service.list_missions(missions, state)
	_check(_snapshot(view_a) == _snapshot(view_b), "determinism: list_missions stable")
	_check(_snapshot(missions) == missions_before and _snapshot(state) == state_before, "immutability: list_missions does not mutate inputs")
	var claim_a: Dictionary = service.claim_mission(missions, state, "m_win1")
	var claim_b: Dictionary = service.claim_mission(missions, state, "m_win1")
	_check(_snapshot(claim_a) == _snapshot(claim_b), "determinism: claim_mission stable")
	_check(_snapshot(missions) == missions_before and _snapshot(state) == state_before, "immutability: claim_mission does not mutate inputs")
