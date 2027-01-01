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
	_test_legacy_party_session_from_content()
	_test_battle_results_and_save()
	_test_reload_from_disk()
	_test_corrupt_save_falls_back_to_new_game()
	_test_party_initiatives()
	_test_guild_simulation()
	_test_guild_skill_checks()
	_test_guild_mira_training_and_fallback()
	_test_legacy_mira_goal_migration()
	_test_guild_time_backup_recovery()
	_test_legacy_neutral_life_migrated()
	_test_legacy_migration_content_failure()
	_test_guild_activities_accessor()
	_test_commander_actions()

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

const FIXED_HERO_IDS := ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"]

func _legacy_party() -> Array[Dictionary]:
	return HeroContentLoader.new().load_starting_party()

# Legacy (pre solo-start) session state: 5 content heroes and unlocked guild.
func _legacy_session(path: String = TEST_PATH):
	var session = GameSession.new(path)
	session.load_or_create()
	session.heroes.clear()
	# Этап N2: активный отряд — 4 героя (лимит 5→4): h001..h004.
	var legacy_entries: Array[Dictionary] = _legacy_party()
	for legacy_index in range(mini(legacy_entries.size(), 4)):
		session.heroes.append(legacy_entries[legacy_index].duplicate(true))
	session.solo_start = false
	session.starter_seed = 0
	return session

func _test_new_session_from_content() -> void:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.new_game_seed = 424242
	session.load_or_create()
	_check(session.heroes.size() == 1, "new session: one authored starter hero loaded")
	_check(session.floor_number == 1 and session.gold == 100, "new session: default floor and gold")
	_check(session.load_notice.is_empty(), "new session: no notice")
	_check(session.solo_start and session.starter_seed == 424242, "new session: solo start flag and injected seed")
	_check(session.reserve.is_empty(), "new session: reserve is empty")
	if session.heroes.size() == 1:
		var starter: Dictionary = session.heroes[0]
		var starter_id := String(starter.get("id", ""))
		# Этап H1: новая игра стартует авторским героем из стартового пула
		# (content/heroes/magnus), а не сгенерированным hero_<hex>.
		_check(starter_id == "magnus" and not FIXED_HERO_IDS.has(starter_id), "new session: authored starter id magnus (%s)" % starter_id)
		_check(not starter.has("generation_seed"), "new session: authored starter has no generation_seed")
		_check(starter.has("rpg") and starter.has("life"), "new session: starter has rpg and life")
		var life: Dictionary = starter.get("life", {})
		_check(not (life.get("personality", {}) as Dictionary).is_empty(), "new session: starter has authored personality")
		_check(not (life.get("state", {}) as Dictionary).is_empty(), "new session: starter has authored state")
		var goals: Array = life.get("goals", [])
		_check(not goals.is_empty(), "new session: starter has authored goals")
		if not goals.is_empty():
			_check(int((goals[0] as Dictionary).get("progress", -1)) == 0, "new session: starter goal starts at 0")

# Этап N2: вариант фикстуры с h005 (Бран) в отряде вместо h004 — для проверок
# личности/целей/командных действий Брана при лимите отряда 4.
func _legacy_session_with_bran(path: String = TEST_PATH):
	var session = GameSession.new(path)
	session.load_or_create()
	session.heroes.clear()
	var legacy_entries: Array[Dictionary] = _legacy_party()
	for legacy_index in [0, 1, 2, 4]:
		if legacy_index < legacy_entries.size():
			session.heroes.append(legacy_entries[legacy_index].duplicate(true))
	session.solo_start = false
	session.starter_seed = 0
	session.floor_number = 1
	session.gold = 100
	return session

func _test_legacy_party_session_from_content() -> void:
	_cleanup()
	var session = _legacy_session()
	_check(session.heroes.size() == 4, "legacy session: 4 content heroes loaded (party limit 4)")
	_check(not session.solo_start and session.starter_seed == 0, "legacy session: not a solo start")
	_check(not session.is_guild_locked(), "legacy session: guild unlocked")
	_check(session.floor_number == 1 and session.gold == 100, "legacy session: default floor and gold")
	if session.heroes.size() == 4:
		_check(String(session.heroes[0].get("id", "")) == "h001", "legacy session: first hero from data")
		_check(String(session.heroes[0].get("rarity", "")) == "R", "legacy session: rarity from data")
		_check(int(session.heroes[0].get("max_hp", 0)) == 145, "legacy session: normalized max_hp")
		var life: Dictionary = session.heroes[0].get("life", {})
		_check(int((life.get("personality", {}) as Dictionary).get("traits", {}).get("courage", -1)) == 82, "legacy session: personality loaded")
		_check(int((life.get("state", {}) as Dictionary).get("mood", -1)) == 62, "legacy session: state loaded")
		var goals: Array = life.get("goals", [])
		_check(goals.size() == 1 and String((goals[0] as Dictionary).get("id", "")) == "goal_rein_vanguard", "legacy session: goal loaded")
		_check(int((goals[0] as Dictionary).get("progress", -1)) == 0, "legacy session: goal starts at 0")
	_check(session.save_progress(), "legacy session: saves with legacy flag")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(reloaded.heroes.size() == 4 and not reloaded.solo_start, "legacy session: reload keeps four heroes and legacy flag")
	_cleanup()

func _test_battle_results_and_save() -> void:
	_cleanup()
	var session = _legacy_session()
	session.heroes[0]["hp"] = 1
	session.heroes[0]["alive"] = false
	var victory: Dictionary = session.apply_battle_result(true)
	_check(int(victory.get("gold_reward", 0)) == 35, "result: victory reward")
	_check(session.floor_number == 2 and session.gold == 135, "result: victory progress")
	_check(_all_heroes_full(session.heroes), "result: heroes restored after victory")
	_check(int(victory.get("life_events_applied", 0)) == 4, "result: life events applied to party")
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
	_check(int(defeat.get("life_events_applied", 0)) == 4, "result: defeat life events applied")
	_check(int(defeat.get("goals_progressed", -1)) == 0, "result: defeat does not progress victory/rest/training goals")
	var after_defeat_life: Dictionary = session.heroes[0].get("life", {})
	_check(int((after_defeat_life.get("state", {}) as Dictionary).get("mood", 0)) == 61, "result: defeat changed mood")
	_check((after_defeat_life.get("memories", []) as Array).size() == 2, "result: defeat memory recorded")
	_check(int((after_defeat_life.get("goals", []) as Array)[0]["progress"]) == 20, "result: defeat keeps goal progress")
	_check(session.save_progress(), "save: session saves progress")
	_check(session.save_manager.revision == 1, "save: revision starts at 1")

func _test_reload_from_disk() -> void:
	_cleanup()
	var first = _legacy_session()
	first.apply_battle_result(true)
	_check(first.save_progress(), "reload: first session saves")
	var second = GameSession.new(TEST_PATH)
	second.load_or_create()
	_check(second.floor_number == 2 and second.gold == 135, "reload: floor and gold restored")
	_check(second.heroes.size() == 4 and _all_heroes_full(second.heroes), "reload: heroes restored")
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
	_check(session.heroes.size() == 1 and session.solo_start and session.starter_seed > 0, "corrupt: single authored starter created")
	if session.heroes.size() == 1:
		var starter_id := String(session.heroes[0].get("id", ""))
		_check(starter_id == "magnus" and not FIXED_HERO_IDS.has(starter_id), "corrupt: starter is authored Magnus, not fixed legacy roster")
		_check(not (session.heroes[0] as Dictionary).has("generation_seed"), "corrupt: starter is not procedurally generated")
	_check(session.floor_number == 1 and session.gold == 100, "corrupt: defaults restored")
	_check(session.guild_time == 0, "corrupt: guild time reset to 0")
	_check(not session.load_notice.is_empty(), "corrupt: notice prepared for UI")
	_check(session.save_manager.last_load_status == session.save_manager.LOAD_CORRUPT, "corrupt: corrupt status reported")

func _test_party_initiatives() -> void:
	_cleanup()
	var session = _legacy_session()
	session.heroes[0]["life"]["state"]["fatigue"] = 90
	session.heroes[0]["life"]["state"]["stress"] = 90
	var options: Array[Dictionary] = [
		{"id": "opt_rest", "type": "rest", "label": "Отдохнуть"},
		{"id": "opt_study", "type": "study", "label": "Учиться"}
	]
	var before := JSON.stringify(session.heroes)
	var suggestions: Array[Dictionary] = session.suggest_party_initiatives(options)
	_check(suggestions.size() == 4, "initiatives: one suggestion per hero")
	_check(String(suggestions[0].get("hero_id", "")) == "h001", "initiatives: first hero id")
	var first_initiative: Dictionary = suggestions[0].get("initiative", {})
	_check(String(first_initiative.get("action_id", "")) == "opt_rest", "initiatives: exhausted hero chooses rest")
	_check(String(first_initiative.get("reason", "")) == "needs_rest", "initiatives: exhausted hero reason")
	var again: Array[Dictionary] = session.suggest_party_initiatives(options)
	_check(JSON.stringify(suggestions) == JSON.stringify(again), "initiatives: deterministic")
	_check(before == JSON.stringify(session.heroes), "initiatives: suggestions do not mutate heroes")

func _test_guild_simulation() -> void:
	_cleanup()
	var session = _legacy_session()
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
	_check((report.get("events", []) as Array).size() == 4, "guild: event per hero")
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

class BrokenRpgLoader:
	extends RefCounted
	var last_error := "forced failure"

	func load_all(_base_dir: String = "") -> Dictionary:
		return {}

func _force_lira_explore(session) -> void:
	var lira: Dictionary = session.heroes[1]
	lira["life"]["state"]["fatigue"] = 0
	lira["life"]["state"]["stress"] = 0
	lira["life"]["personality"]["traits"]["curiosity"] = 100
	lira["life"]["personality"]["traits"]["courage"] = 100
	lira["life"]["personality"]["traits"]["independence"] = 100

func _test_guild_skill_checks() -> void:
	_cleanup()
	var session = _legacy_session()
	_force_lira_explore(session)
	var gold_before: int = int(session.gold)
	var report: Dictionary = session.simulate_guild_cycle(1)
	_check(bool(report.get("ok", false)), "skill: guild cycle ok")
	var checks: Array = report.get("skill_checks", [])
	_check(checks.size() == 1, "skill: one explore check for Lira")
	var check: Dictionary = checks[0] if checks.size() > 0 else {}
	if not check.is_empty():
		_check(String(check.get("hero_id", "")) == "h002" and String(check.get("hero_name", "")) == "Лира", "skill: check identifies Lira")
		_check(String(check.get("skill_id", "")) == "skill_survival" and String(check.get("skill_name", "")) == "Выживание", "skill: survival check fields")
		_check(int(check.get("dc", 0)) == 12 and int(check.get("cycle", 0)) == 1 and int(check.get("game_time", 0)) == 1, "skill: dc/cycle/game time")
		_check(int(check.get("ability_modifier", 0)) == 2 and bool(check.get("proficient", false)) and int(check.get("proficiency_bonus", 0)) == 2, "skill: WIS +2 and PB +2")
		_check(int(check.get("ability_bonus", 0)) == 2 and (check.get("ability_bonus_ids", []) as Array) == ["ability_favored_enemy"], "skill: favored enemy +2 applied")
		_check((check.get("ability_bonus_names", []) as Array) == ["Заклятый враг"], "skill: favored enemy name")
		_check(int(check.get("total_modifier", 0)) == 6, "skill: total modifier +6")
		_check(int(check.get("roll", 0)) >= 1 and int(check.get("roll", 0)) <= 20, "skill: d20 roll range")
		_check(int(check.get("total", 0)) == int(check.get("roll", 0)) + 6, "skill: total = roll + modifier")
		var success := bool(check.get("success", false))
		var reward := int(check.get("reward_gold", 0))
		_check(success == (int(check.get("total", 0)) >= 12), "skill: success flag")
		_check(reward == (10 if success else 0), "skill: reward on success only")
		_check(int(report.get("exploration_gold", -1)) == reward, "skill: report exploration gold")
		_check(session.gold == gold_before + reward, "skill: session gold updated by reward")
	# Детерминизм: новая сессия с теми же условиями даёт тот же бросок и золото.
	var twin = _legacy_session()
	_force_lira_explore(twin)
	var twin_report: Dictionary = twin.simulate_guild_cycle(1)
	var twin_checks: Array = twin_report.get("skill_checks", [])
	_check(twin_checks.size() == 1 and int((twin_checks[0] as Dictionary).get("roll", -1)) == int(check.get("roll", -2)) and twin.gold == session.gold, "skill: deterministic across sessions")
	# Второй день гильдии: время 2, другой seed.
	var second_report: Dictionary = session.simulate_guild_cycle(1)
	var second_checks: Array = second_report.get("skill_checks", [])
	_check(int(session.guild_time) == 2 and second_checks.size() == 1, "skill: second guild day has Lira check")
	if not check.is_empty() and second_checks.size() == 1:
		var second_check: Dictionary = second_checks[0]
		_check(int(second_check.get("game_time", 0)) == 2, "skill: second check uses game time 2")
		_check(int(second_check.get("seed", 0)) != int(check.get("seed", 0)), "skill: seed changes with game time")
		_check(int(second_check.get("ability_bonus", 0)) == 2, "skill: favored enemy bonus kept on second day")
	var gold_after_two: int = int(session.gold)
	_check(session.save_progress(), "skill: save after guild checks")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(int(reloaded.gold) == gold_after_two, "skill: reward gold persisted")
	# Недоступные каталоги: проверки пропускаются, золото не меняется, цикл успешен.
	var broken = GameSession.new(TEST_PATH)
	broken.load_or_create()
	var broken_gold: int = int(broken.gold)
	broken._rpg_catalogs = {}
	broken._rpg_loader = BrokenRpgLoader.new()
	var broken_report: Dictionary = broken.simulate_guild_cycle(1)
	_check(bool(broken_report.get("ok", false)), "skill: cycle ok without catalogs")
	_check((broken_report.get("skill_checks", []) as Array).is_empty() and int(broken_report.get("exploration_gold", -1)) == 0, "skill: checks skipped without catalogs")
	_check(broken.gold == broken_gold, "skill: no gold change without catalogs")
	# Невалидный цикл не добавляет полей проверок и не меняет золото.
	_check(not bool(session.simulate_guild_cycle(0).get("ok", true)), "skill: invalid cycle still rejected")
	# Два дня подряд: проверка на каждый день (время 1 и 2), золото — сумма наград.
	_cleanup()
	var two_session = _legacy_session()
	_force_lira_explore(two_session)
	var two_report: Dictionary = two_session.simulate_guild_cycle(2)
	var two_checks: Array = two_report.get("skill_checks", [])
	_check(two_checks.size() >= 2, "skill: multi-cycle has Lira checks")
	var two_gold := 0
	var seen_times := {}
	for entry in two_checks:
		var two_check: Dictionary = entry
		seen_times[int(two_check.get("game_time", 0))] = true
		_check(int(two_check.get("ability_bonus", 0)) == 2 and int(two_check.get("dc", 0)) == 12, "skill: multi-cycle check fields")
		two_gold += int(two_check.get("reward_gold", 0))
	_check(seen_times.has(1) and seen_times.has(2), "skill: multi-cycle checks use game times 1 and 2")
	_check(two_session.gold == 100 + two_gold and int(two_report.get("exploration_gold", -1)) == two_gold, "skill: multi-cycle gold sum")
	# Clamp золота по int32: отчётный exploration_gold — фактический прирост.
	_cleanup()
	var clamp_session = _legacy_session()
	_force_lira_explore(clamp_session)
	clamp_session.gold = 2147483640
	var clamp_probe: Dictionary = clamp_session.rpg_skill_check_service.explore_check(clamp_session.heroes[1], clamp_session.get_rpg_catalogs(), 1)
	var clamp_reward := int(clamp_probe.get("reward_gold", 0))
	var clamp_expected_gain := mini(clamp_reward, 2147483647 - 2147483640)
	var clamp_report: Dictionary = clamp_session.simulate_guild_cycle(1)
	_check(clamp_session.gold == 2147483640 + clamp_expected_gain and int(clamp_report.get("exploration_gold", -1)) == clamp_expected_gain, "skill: gold clamped at int32 with actual gain")
	# Отсутствие game_time в событии: fallback на guild_time (день цикла).
	_cleanup()
	var fallback_session = _legacy_session()
	fallback_session.guild_time = 3
	var fake_report: Dictionary = {"events": [{"type": "explore", "hero_id": "h002"}]}
	fallback_session._resolve_guild_skill_checks(fake_report)
	var fallback_checks: Array = fake_report.get("skill_checks", [])
	_check(fallback_checks.size() == 1 and int((fallback_checks[0] as Dictionary).get("game_time", -1)) == 3, "skill: missing event game_time falls back to guild_time")
	_cleanup()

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
	var session = _legacy_session()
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
	var fallback_session = _legacy_session()
	fallback_session.guild_activities_loader = BrokenActivitiesLoader.new()
	_check(fallback_session.guild_activities.is_empty(), "fallback: activities not loaded yet")
	var fallback_report: Dictionary = fallback_session.simulate_guild_cycle(1)
	_check(bool(fallback_report.get("ok", false)), "fallback: cycle works with built-in activities")
	_check(fallback_session.guild_activities.size() == 5, "fallback: five built-in activities used")
	_check((fallback_report.get("events", []) as Array).size() == 4, "fallback: event per hero")

func _test_legacy_mira_goal_migration() -> void:
	_cleanup()
	var session = _legacy_session()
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
	var session = _legacy_session_with_bran()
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
	session.heroes[3]["life"] = modified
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
	var modified_life: Dictionary = loaded.heroes[3]["life"]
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
	_check(String((reloaded.heroes[3]["life"] as Dictionary)["goals"][0]["id"]) == "goal_bran_order", "legacy neutral: content goal for modified hero migrated")
	_cleanup()
	var edited = _legacy_session()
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
	var seed_session = _legacy_session()
	seed_session.heroes[0]["life"] = model.default_life()
	_check(seed_session.save_progress(), "legacy failure: seed save written")
	var session = GameSession.new(TEST_PATH)
	session.hero_content_loader = BrokenContentLoader.new()
	session.load_or_create()
	_check(session.heroes.size() == 4, "legacy failure: saved party still loads")
	_check(int((session.heroes[0]["life"]["personality"]["traits"] as Dictionary).get("courage", -1)) == 50, "legacy failure: neutral life kept when content unavailable")
	_check((session.heroes[0]["life"]["goals"] as Array).is_empty(), "legacy failure: neutral goals kept when content unavailable")
	_check(session.save_progress(), "legacy failure: session still saves")
	session.hero_content_loader = HeroContentLoader.new()
	session.load_or_create()
	_check(int((session.heroes[0]["life"]["personality"]["traits"] as Dictionary).get("courage", -1)) == 82, "legacy failure: retry migrates after loader recovers")
	_check((session.heroes[0]["life"]["goals"] as Array).size() == 1, "legacy failure: retry migrates goals after loader recovers")
	_cleanup()

func _test_guild_activities_accessor() -> void:
	_cleanup()
	var session = _legacy_session()
	_check(session.guild_activities.is_empty(), "guild accessor: activities lazy before first use")
	var activities: Array[Dictionary] = session.get_guild_activities()
	_check(activities.size() == 5, "guild accessor: five activities loaded")
	_check(session.guild_activities.size() == 5, "guild accessor: cached on session")
	_check(activities[0].has("type") and activities[0].has("label") and activities[0].has("id"), "guild accessor: entries usable as initiative options")
	var suggestions: Array[Dictionary] = session.suggest_party_initiatives(activities)
	_check(suggestions.size() == 4, "guild accessor: suggestions built from party heroes")
	var first: Dictionary = suggestions[0].get("initiative", {})
	_check(not String(first.get("action_id", "")).is_empty() and not String(first.get("explanation", "")).is_empty(), "guild accessor: initiative has action and explanation")
	_cleanup()

func _test_commander_actions() -> void:
	_cleanup()
	var session = _legacy_session_with_bran()
	session.guild_time = 3
	var rein: Dictionary = session.heroes[0]
	var mood_before := int(rein["life"]["state"]["mood"])
	var trust_before := int(rein["life"]["state"]["trust_in_commander"])
	var praise: Dictionary = session.apply_commander_action(" h001 ", "praise")
	_check(bool(praise.get("ok", false)), "commander: praise ok")
	_check(String(praise.get("action", "")) == "praise" and String(praise.get("event_type", "")) == "commander_praise", "commander: praise action and event type")
	_check(String(praise.get("hero_id", "")) == "h001" and String(praise.get("hero_name", "")) == "Рейн", "commander: hero id trimmed and name reported")
	_check(String(praise.get("reason", "x")) == "", "commander: ok result has empty reason")
	_check(int((praise.get("state_changes", {}) as Dictionary).get("mood", 0)) == 5, "commander: praise mood delta")
	_check(int(rein["life"]["state"]["mood"]) == mini(100, mood_before + 5), "commander: praise applied to mood")
	_check(int(rein["life"]["state"]["trust_in_commander"]) == mini(100, trust_before + 4), "commander: praise applied to trust")
	_check((praise.get("goals_progressed", []) as Array).is_empty(), "commander: praise does not progress battle goals")
	_check(bool(praise.get("memory_added", false)), "commander: praise adds memory")
	var rein_memories: Array = rein["life"]["memories"]
	_check(rein_memories.size() == 1, "commander: one memory recorded")
	var memory: Dictionary = rein_memories[0]
	_check(String(memory.get("type", "")) == "recognition" and String(memory.get("context", "")) == "commander_praise", "commander: memory recognition and praise context")
	_check(int(memory.get("game_time", -1)) == 3, "commander: memory records guild time")
	var reprimand: Dictionary = session.apply_commander_action("h001", "reprimand")
	_check(bool(reprimand.get("ok", false)), "commander: reprimand ok")
	_check(int((reprimand.get("state_changes", {}) as Dictionary).get("trust_in_commander", 0)) == -6, "commander: reprimand trust delta")
	_check(int(rein["life"]["state"]["stress"]) == 22, "commander: reprimand increases stress")
	_check((rein["life"]["memories"] as Array).size() == 2, "commander: reprimand adds memory")
	_check(String((rein["life"]["memories"] as Array)[1].get("type", "")) == "injustice", "commander: reprimand memory type")
	var bran: Dictionary = session.heroes[3]
	bran["life"]["state"]["fatigue"] = 50
	bran["life"]["state"]["stress"] = 40
	var rest: Dictionary = session.apply_commander_action("h005", "rest")
	_check(bool(rest.get("ok", false)), "commander: rest ok")
	_check(int(bran["life"]["state"]["fatigue"]) == 35 and int(bran["life"]["state"]["stress"]) == 32, "commander: rest restores fatigue and stress")
	_check(not bool(rest.get("memory_added", true)), "commander: rest adds no memory")
	var rest_goals: Array = rest.get("goals_progressed", [])
	_check(rest_goals.size() == 1 and String((rest_goals[0] as Dictionary).get("id", "")) == "goal_bran_order", "commander: rest progresses rest-triggered goal")
	_check(int((rest_goals[0] as Dictionary).get("progress", 0)) == 25, "commander: rest goal progress 25")
	_check(not (rest.get("goals_completed", []) as Array).size() > 0, "commander: no goal completed after one rest")
	var elvin: Dictionary = session.heroes[2]
	elvin["life"]["state"]["mood"] = 100
	elvin["life"]["state"]["stress"] = 0
	elvin["life"]["state"]["fatigue"] = 0
	var elvin_snapshot := JSON.stringify(elvin)
	var noop: Dictionary = session.apply_commander_action("h003", "rest")
	_check(not bool(noop.get("ok", true)) and String(noop.get("reason", "")) == "no_effect", "commander: no-effect rest rejected")
	_check(String(noop.get("hero_name", "")) == "Элвин" and String(noop.get("action", "")) == "rest", "commander: no-effect result reports hero and action")
	_check(JSON.stringify(elvin) == elvin_snapshot, "commander: no-effect action leaves hero unchanged")
	var before_snapshot := JSON.stringify(session.heroes)
	var unknown_action: Dictionary = session.apply_commander_action("h001", "dance")
	_check(not bool(unknown_action.get("ok", true)) and String(unknown_action.get("reason", "")) == "unknown_action", "commander: unknown action rejected")
	_check(String(unknown_action.get("action", "")) == "dance" and String(unknown_action.get("event_type", "")) == "", "commander: unknown action echoes action")
	var unknown_hero: Dictionary = session.apply_commander_action("h999", "praise")
	_check(not bool(unknown_hero.get("ok", true)) and String(unknown_hero.get("reason", "")) == "hero_not_found", "commander: unknown hero rejected")
	_check(String(unknown_hero.get("hero_name", "")) == "" and (unknown_hero.get("goals_progressed", []) as Array).is_empty(), "commander: unknown hero empty result")
	var empty_hero: Dictionary = session.apply_commander_action("   ", "praise")
	_check(not bool(empty_hero.get("ok", true)) and String(empty_hero.get("reason", "")) == "hero_not_found", "commander: blank hero id rejected")
	_check(JSON.stringify(session.heroes) == before_snapshot, "commander: failed actions do not mutate heroes")
	_check(session.save_progress(), "commander: save after actions")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(int(reloaded.heroes[0]["life"]["state"]["stress"]) == 22, "commander: state persisted")
	_check((reloaded.heroes[0]["life"]["memories"] as Array).size() == 2, "commander: memories persisted")
	_check(int((reloaded.heroes[3]["life"]["goals"] as Array)[0]["progress"]) == 25, "commander: goal progress persisted")
	_cleanup()
