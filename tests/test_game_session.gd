extends SceneTree

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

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
	_test_guild_simulation()
	_test_guild_mira_training_and_fallback()
	_test_legacy_mira_goal_migration()
	_test_guild_time_backup_recovery()
	_test_legacy_neutral_life_migrated()
	_test_legacy_migration_content_failure()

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
	session.guild_time = 4
	session.floor_number = 5
	session.gold = 300
	session.load_or_create()
	_check(session.heroes.size() == 5, "corrupt: starting party created")
	_check(session.floor_number == 1 and session.gold == 100, "corrupt: defaults restored")
	_check(session.guild_time == 0, "corrupt: guild time reset to 0")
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

func _test_guild_simulation() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.heroes[0]["life"]["state"]["fatigue"] = 90
	session.heroes[0]["life"]["state"]["stress"] = 90
	var lira: Dictionary = session.heroes[1]
	lira["life"]["state"]["fatigue"] = 0
	lira["life"]["state"]["stress"] = 0
	lira["life"]["state"]["mood"] = 50
	lira["life"]["personality"]["traits"]["curiosity"] = 100
	lira["life"]["personality"]["traits"]["courage"] = 100
	lira["life"]["personality"]["traits"]["independence"] = 100
	lira["life"]["personality"]["traits"]["empathy"] = 0
	lira["life"]["personality"]["traits"]["ambition"] = 0
	lira["life"]["personality"]["traits"]["discipline"] = 0
	lira["life"]["personality"]["traits"]["patience"] = 0
	var before_rein := JSON.stringify(session.heroes[0]["life"])
	var report: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(report.get("ok", false)), "guild: cycle report ok")
	_check((report.get("events", []) as Array).size() == 5, "guild: event per hero")
	_check(session.guild_time == 1, "guild: session guild time advanced")
	_check(JSON.stringify(session.heroes[0]["life"]) != before_rein, "guild: hero life changed by activity")
	_check(String(lira["life"]["goals"][0]["id"]) == "goal_lira_horizons" and int(lira["life"]["goals"][0]["progress"]) == 20, "guild: explore activity progressed Lira goal")
	_check(int(report.get("goals_progressed", 0)) >= 1, "guild: report counts progressed goals")
	var invalid_report: Dictionary = session.simulate_guild_cycle(0)
	_check(not bool(invalid_report.get("ok", true)), "guild: zero cycles rejected")
	_check(session.guild_time == 1, "guild: rejected cycle does not change guild time")
	_check(session.save_progress(), "guild: save after simulation")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(int((reloaded.heroes[0]["life"]["state"] as Dictionary)["fatigue"]) < 90, "guild: activity state persisted")
	_check(int((reloaded.heroes[1]["life"]["goals"] as Array)[0]["progress"]) == 20, "guild: goal progress persisted")
	_check(reloaded.guild_time == 1, "guild: guild time persisted")
	session.load_or_create()
	_check(session.guild_time == 1, "guild: reload restores persisted guild time")

class BrokenActivitiesLoader:
	extends RefCounted
	var last_error := "forced failure"

	func load_activities(_path: String = "") -> Array[Dictionary]:
		return []

func _force_training_hero(hero: Dictionary) -> void:
	hero["life"]["state"]["fatigue"] = 0
	hero["life"]["state"]["stress"] = 0
	hero["life"]["state"]["mood"] = 50
	hero["life"]["state"]["confidence"] = 0
	hero["life"]["state"]["trust_in_commander"] = 0
	for key in ["ambition", "discipline", "courage"]:
		hero["life"]["personality"]["traits"][key] = 100
	for key in ["curiosity", "empathy"]:
		hero["life"]["personality"]["traits"][key] = 0
	hero["life"]["personality"]["traits"]["patience"] = 0
	hero["life"]["personality"]["traits"]["caution"] = 0
	hero["life"]["personality"]["traits"]["independence"] = 0
	for key in ["mutual_aid", "loyalty"]:
		hero["life"]["personality"]["values"][key] = 0

func _test_guild_mira_training_and_fallback() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	var mira: Dictionary = session.heroes[3]
	_check(String(mira["id"]) == "h004", "mira: fourth hero is Mira")
	_check(String((mira["life"]["goals"] as Array)[0]["trigger"]) == "training", "mira: content goal trigger is training")
	_force_training_hero(mira)
	var report: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(report.get("ok", false)), "mira: guild cycle ok")
	var mira_event := {}
	for event in report.get("events", []):
		if String(event.get("hero_id", "")) == "h004":
			mira_event = event
	_check(String(mira_event.get("type", "")) == "training", "mira: chooses training")
	_check(String(mira_event.get("reason", "")) == "advances_goal", "mira: training driven by goal")
	_check(String(mira_event.get("goal_id", "")) == "goal_mira_care", "mira: goal id reported")
	_check(int((mira["life"]["goals"] as Array)[0]["progress"]) == 25, "mira: training progressed her goal by 25")
	var fallback_session = GameSession.new(TEST_PATH)
	fallback_session.load_or_create()
	fallback_session.guild_activities_loader = BrokenActivitiesLoader.new()
	_check(fallback_session.guild_activities.is_empty(), "fallback: activities not loaded yet")
	var fallback_report: Dictionary = fallback_session.simulate_guild_cycle(1)
	_check(bool(fallback_report.get("ok", false)), "fallback: cycle works with built-in activities")
	_check(fallback_session.guild_activities.size() == 5, "fallback: five built-in activities used")
	_check((fallback_report.get("events", []) as Array).size() == 5, "fallback: event per hero")

func _test_legacy_mira_goal_migration() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	var mira: Dictionary = session.heroes[3]
	mira["life"]["goals"][0]["trigger"] = "shared_training"
	_check(session.save_progress(), "legacy mira: old save written")
	var loaded = GameSession.new(TEST_PATH)
	loaded.load_or_create()
	var loaded_mira: Dictionary = loaded.heroes[3]
	_check(String(loaded_mira["life"]["goals"][0]["id"]) == "goal_mira_care", "legacy mira: goal preserved")
	_check(String(loaded_mira["life"]["goals"][0]["trigger"]) == "training", "legacy mira: old shared_training trigger migrated to training")
	_force_training_hero(loaded_mira)
	var report: Dictionary = loaded.simulate_guild_cycle(1)
	_check(bool(report.get("ok", false)), "legacy mira: cycle ok after migration")
	_check(int((loaded_mira["life"]["goals"] as Array)[0]["progress"]) == 25, "legacy mira: migrated goal progresses")

func _test_guild_time_backup_recovery() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.guild_time = 3
	_check(session.save_progress(), "guild backup: first save succeeds")
	session.guild_time = 5
	_check(session.save_progress(), "guild backup: second save succeeds")
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if file == null:
		_failed += 1
		printerr("FAIL: unable to corrupt guild backup test save")
		return
	file.store_string("{ broken")
	file.close()
	var recovered = GameSession.new(TEST_PATH)
	recovered.load_or_create()
	_check(recovered.save_manager.last_load_status == recovered.save_manager.LOAD_RECOVERED_FROM_BACKUP, "guild backup: recovered from backup status")
	_check(recovered.guild_time == 3, "guild backup: guild time restored from backup")
	_check(not recovered.load_notice.is_empty(), "guild backup: recovery notice prepared")
	_cleanup()

func _test_legacy_neutral_life_migrated() -> void:
	_cleanup()
	var model = CharacterLifeModel.new()
	var session = GameSession.new(TEST_PATH)
	session.load_or_create()
	session.heroes[0]["life"] = model.default_life()
	var unknown_hero: Dictionary = session.heroes[1].duplicate(true)
	unknown_hero["id"] = "legacy_x"
	unknown_hero["name"] = "Странник"
	unknown_hero["life"] = model.default_life()
	session.heroes[1] = unknown_hero
	session.heroes[2]["life"] = model.default_life()
	session.heroes[2]["life"]["personality"]["bio"] = "Собственная история"
	var modified: Dictionary = model.default_life()
	modified["state"]["mood"] = 30
	modified["memories"] = [{"type": "victory", "participants": ["h005"], "game_time": 1, "valence": 20, "importance": 10, "context": "legacy_memory"}]
	modified["relationships"] = {"h001": {"trust": 5, "respect": 0, "affection": 0, "rivalry": 0, "tension": 0, "gratitude": 0}}
	session.heroes[4]["life"] = modified
	_check(session.save_progress(), "legacy neutral: legacy-style save written")
	var loaded = GameSession.new(TEST_PATH)
	loaded.load_or_create()
	var rein_life: Dictionary = loaded.heroes[0]["life"]
	_check(int((rein_life["personality"]["traits"] as Dictionary).get("courage", -1)) == 82, "legacy neutral: content traits migrated")
	_check(not String((rein_life["personality"] as Dictionary).get("bio", "")).is_empty(), "legacy neutral: content bio migrated")
	_check(int((rein_life["state"] as Dictionary).get("mood", -1)) == 62, "legacy neutral: content state migrated")
	var rein_goals: Array = rein_life["goals"]
	_check(rein_goals.size() == 1 and String((rein_goals[0] as Dictionary).get("id", "")) == "goal_rein_vanguard", "legacy neutral: content goal migrated")
	var unknown_life: Dictionary = loaded.heroes[1]["life"]
	_check(int((unknown_life["personality"]["traits"] as Dictionary).get("courage", -1)) == 50 and (unknown_life["goals"] as Array).is_empty(), "legacy neutral: unknown hero keeps neutral life")
	var modified_life: Dictionary = loaded.heroes[4]["life"]
	_check(not String((modified_life["personality"] as Dictionary).get("bio", "")).is_empty(), "legacy neutral: modified hero gets content personality")
	_check(int((modified_life["state"] as Dictionary).get("mood", -1)) == 30, "legacy neutral: saved state mood preserved")
	_check(int((modified_life["state"] as Dictionary).get("fatigue", -1)) == 0, "legacy neutral: saved state fatigue preserved")
	var modified_memories: Array = modified_life.get("memories", [])
	_check(modified_memories.size() == 1 and String((modified_memories[0] as Dictionary).get("context", "")) == "legacy_memory", "legacy neutral: saved memories preserved")
	var modified_relationships: Dictionary = modified_life.get("relationships", {})
	_check(modified_relationships.has("h001") and int((modified_relationships["h001"] as Dictionary).get("trust", 0)) == 5, "legacy neutral: saved relationships preserved")
	var authored_life: Dictionary = loaded.heroes[2]["life"]
	_check(String((authored_life["personality"] as Dictionary).get("bio", "")) == "Собственная история", "legacy neutral: non-empty bio prevents placeholder migration")
	_check(int((authored_life["personality"]["traits"] as Dictionary).get("courage", -1)) == 50 and (authored_life["goals"] as Array).is_empty(), "legacy neutral: hero with own bio keeps neutral profile")
	var first_snapshot := JSON.stringify(loaded.heroes)
	_check(loaded.save_progress(), "legacy neutral: migrated save written")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(JSON.stringify(reloaded.heroes) == first_snapshot, "legacy neutral: migration idempotent")
	_check(String((reloaded.heroes[4]["life"] as Dictionary)["goals"][0]["id"]) == "goal_bran_order", "legacy neutral: content goal for modified hero migrated")
	_cleanup()
	var edited = GameSession.new(TEST_PATH)
	edited.load_or_create()
	edited.heroes[0]["life"]["personality"]["traits"]["courage"] = 99
	_check(edited.save_progress(), "legacy neutral: edited content save written")
	var edited_loaded = GameSession.new(TEST_PATH)
	edited_loaded.load_or_create()
	_check(int((edited_loaded.heroes[0]["life"]["personality"]["traits"] as Dictionary).get("courage", -1)) == 99, "legacy neutral: non-neutral life untouched")
	_cleanup()

class BrokenContentLoader:
	extends RefCounted
	var last_error := "forced failure"

	func load_starting_party(_path: String = "") -> Array[Dictionary]:
		return []

func _test_legacy_migration_content_failure() -> void:
	_cleanup()
	var model = CharacterLifeModel.new()
	var seed_session = GameSession.new(TEST_PATH)
	seed_session.load_or_create()
	seed_session.heroes[0]["life"] = model.default_life()
	_check(seed_session.save_progress(), "legacy failure: seed save written")
	var session = GameSession.new(TEST_PATH)
	session.hero_content_loader = BrokenContentLoader.new()
	session.load_or_create()
	_check(session.heroes.size() == 5, "legacy failure: saved party still loads")
	_check(int((session.heroes[0]["life"]["personality"]["traits"] as Dictionary).get("courage", -1)) == 50, "legacy failure: neutral life kept when content unavailable")
	_check((session.heroes[0]["life"]["goals"] as Array).is_empty(), "legacy failure: neutral goals kept when content unavailable")
	_check(session.save_progress(), "legacy failure: session still saves")
	session.hero_content_loader = HeroContentLoader.new()
	session.load_or_create()
	_check(int((session.heroes[0]["life"]["personality"]["traits"] as Dictionary).get("courage", -1)) == 82, "legacy failure: retry migrates after loader recovers")
	_check((session.heroes[0]["life"]["goals"] as Array).size() == 1, "legacy failure: retry migrates goals after loader recovers")
	_cleanup()
