extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")

const TEST_DIR := "user://save_manager_tests"
const TEST_PATH := "user://save_manager_tests/session_test.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nGameSession tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_new_session_from_content()
	_test_battle_results_and_save()
	_test_reload_from_disk()
	_test_corrupt_save_falls_back_to_new_game()
	_test_party_initiatives()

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
		if file_name.begins_with("session_test.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _all_heroes_full(heroes: Array) -> bool:
	for hero in heroes:
		if int(hero.get("hp", -1)) != int(hero.get("max_hp", -2)):
			return false
		if not bool(hero.get("alive", false)):
			return false
	return true

func _test_new_session_from_content() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	_check(session.heroes.size() == 5, "new session: 5 heroes loaded")
	_check(session.floor_number == 1 and session.gold == 100, "new session: default floor and gold")
	_check(session.load_notice.is_empty(), "new session: no notice")
	if session.heroes.size() == 5:
		_check(String(session.heroes[0].get("id", "")) == "h001", "new session: first hero from data")
		_check(String(session.heroes[0].get("rarity", "")) == "R", "new session: rarity from data")
		_check(int(session.heroes[0].get("max_hp", 0)) == 145, "new session: normalized max_hp")
		var life: Dictionary = session.heroes[0].get("life", {})
		_check(int((life.get("personality", {}) as Dictionary).get("traits", {}).get("courage", -1)) == 82, "new session: personality loaded")
		_check(int((life.get("state", {}) as Dictionary).get("mood", -1)) == 62, "new session: state loaded")
		var goals: Array = life.get("goals", [])
		_check(goals.size() == 1 and String((goals[0] as Dictionary).get("id", "")) == "goal_rein_vanguard", "new session: goal loaded")
		_check(int((goals[0] as Dictionary).get("progress", -1)) == 0, "new session: goal starts at 0")

func _test_battle_results_and_save() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.heroes[0]["hp"] = 1
	session.heroes[0]["alive"] = false
	var victory: Dictionary = session.apply_battle_result(true)
	_check(int(victory.get("gold_reward", 0)) == 35, "result: victory reward")
	_check(session.floor_number == 2 and session.gold == 135, "result: victory progress")
	_check(_all_heroes_full(session.heroes), "result: heroes restored after victory")
	_check(int(victory.get("life_events_applied", 0)) == 5, "result: life events applied to party")
	_check(int(victory.get("goals_progressed", -1)) == 1, "result: victory progressed only the battle_victory goal")
	_check(int(victory.get("goals_completed", -1)) == 0, "result: no goal completed in one victory")
	var first_life: Dictionary = session.heroes[0].get("life", {})
	_check(int((first_life.get("state", {}) as Dictionary).get("mood", 0)) == 67, "result: victory changed mood")
	var first_memories: Array = first_life.get("memories", [])
	_check(first_memories.size() == 1 and String((first_memories[0] as Dictionary).get("type", "")) == "victory", "result: victory memory recorded")
	_check(int((first_life.get("goals", []) as Array)[0]["progress"]) == 20, "result: victory goal progress 20")
	session.heroes[0]["hp"] = 0
	session.heroes[0]["alive"] = false
	var defeat: Dictionary = session.apply_battle_result(false)
	_check(int(defeat.get("gold_reward", -1)) == 0, "result: defeat has no reward")
	_check(session.floor_number == 2 and session.gold == 135, "result: defeat keeps progress")
	_check(_all_heroes_full(session.heroes), "result: heroes restored after defeat")
	_check(int(defeat.get("life_events_applied", 0)) == 5, "result: defeat life events applied")
	_check(int(defeat.get("goals_progressed", -1)) == 0, "result: defeat does not progress victory/rest/training goals")
	var after_defeat_life: Dictionary = session.heroes[0].get("life", {})
	_check(int((after_defeat_life.get("state", {}) as Dictionary).get("mood", 0)) == 61, "result: defeat changed mood")
	_check((after_defeat_life.get("memories", []) as Array).size() == 2, "result: defeat memory recorded")
	_check(int((after_defeat_life.get("goals", []) as Array)[0]["progress"]) == 20, "result: defeat keeps goal progress")
	_check(session.save_progress(), "save: session saves progress")
	_check(session.save_manager.revision == 1, "save: revision starts at 1")

func _test_reload_from_disk() -> void:
	_cleanup()
	var first = GameSession.new(TEST_PATH)
	first.load_or_create()
	first.apply_battle_result(true)
	_check(first.save_progress(), "reload: first session saves")
	var second = GameSession.new(TEST_PATH)
	second.load_or_create()
	_check(second.floor_number == 2 and second.gold == 135, "reload: floor and gold restored")
	_check(second.heroes.size() == 5 and _all_heroes_full(second.heroes), "reload: heroes restored")
	_check(second.load_notice.is_empty(), "reload: no warning notice")
	_check(second.save_manager.revision == 1, "reload: metadata revision loaded")
	var reloaded_life: Dictionary = second.heroes[0].get("life", {})
	_check(int((reloaded_life.get("state", {}) as Dictionary).get("mood", 0)) == 67, "reload: life state restored")
	_check((reloaded_life.get("memories", []) as Array).size() == 1, "reload: life memory restored")
	_check(int((reloaded_life.get("goals", []) as Array)[0]["progress"]) == 20, "reload: goal progress restored")

func _test_corrupt_save_falls_back_to_new_game() -> void:
	_cleanup()
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to write corrupt session save")
		return
	file.store_string("{ broken")
	file.close()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	_check(session.heroes.size() == 5, "corrupt: starting party created")
	_check(session.floor_number == 1 and session.gold == 100, "corrupt: defaults restored")
	_check(not session.load_notice.is_empty(), "corrupt: notice prepared for UI")
	_check(session.save_manager.last_load_status == session.save_manager.LOAD_CORRUPT, "corrupt: corrupt status reported")

func _test_party_initiatives() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.heroes[0]["life"]["state"]["fatigue"] = 90
	session.heroes[0]["life"]["state"]["stress"] = 90
	var options: Array[Dictionary] = [
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var before := JSON.stringify(session.heroes)
	var suggestions: Array[Dictionary] = session.suggest_party_initiatives(options)
	_check(suggestions.size() == 5, "initiatives: one suggestion per hero")
	_check(String(suggestions[0].get("hero_id", "")) == "h001", "initiatives: first hero id")
	var first_initiative: Dictionary = suggestions[0].get("initiative", {})
	_check(String(first_initiative.get("action_id", "")) == "opt_rest", "initiatives: exhausted hero chooses rest")
	_check(String(first_initiative.get("reason", "")) == "needs_rest", "initiatives: exhausted hero reason")
	var again: Array[Dictionary] = session.suggest_party_initiatives(options)
	_check(JSON.stringify(suggestions) == JSON.stringify(again), "initiatives: deterministic")
	_check(before == JSON.stringify(session.heroes), "initiatives: suggestions do not mutate heroes")
