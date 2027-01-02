extends SceneTree
## Этап N3b: быстрый детерминированный автоотчёт по пройденному этажу
## (FloorRunAutoReport): доступность, детерминизм, последствия повторного забега,
## отсутствие уникальной награды первого прохождения, идемпотентность,
## поражение без потери героев, активный забег не ломается, сохранение отчёта.

const GameSessionScript = preload("res://scripts/application/game_session.gd")
const AutoReportScript = preload("res://scripts/application/floor_run_auto_report.gd")

const TEST_DIR := "user://auto_report_tests"
const SAVE_A := "user://auto_report_tests/a.json"
const SAVE_B := "user://auto_report_tests/b.json"
const SAVE_AVAIL := "user://auto_report_tests/avail.json"
const SAVE_ACTIVE := "user://auto_report_tests/active.json"
const SAVE_DEFEAT := "user://auto_report_tests/defeat.json"
const SAVE_FAIL_FRESH := "user://auto_report_tests/fail_fresh.json"
const NEW_GAME_SEED := 424242

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_availability()
	_cleanup()
	_test_active_run_not_broken()
	_cleanup()
	_test_determinism_consequences_and_persistence()
	_cleanup()
	_test_defeat_without_permanent_loss()
	_cleanup()
	print("\nAuto report tests: %d passed, %d failed" % [_passed, _failed])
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
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _fresh_session(path: String):
	var session = GameSessionScript.new(path)
	session.new_game_seed = NEW_GAME_SEED
	session.load_or_create()
	session.complete_tutorial()
	return session

## Подготовка «этаж уже пройден»: забег 1 (без боя-симуляции) — сундук Архива
## (уникальная книга), Хранитель, печать завершения → first_clear=true.
func _prepared_session(path: String):
	var session = _fresh_session(path)
	var book: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	if not bool(book.get("ok", false)):
		printerr("setup: archive chest failed: %s" % str(book))
	var keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	if not bool(keeper.get("ok", false)):
		printerr("setup: keeper failed: %s" % str(keeper))
	var clear: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	if not bool(clear.get("ok", false)):
		printerr("setup: floor clear failed: %s" % str(clear))
	return session

func _total_xp(session) -> int:
	var total := 0
	for raw_hero in session.heroes:
		if typeof(raw_hero) == TYPE_DICTIONARY:
			total += maxi(0, int((raw_hero as Dictionary).get("xp", 0)))
	return total

func _sparks_total(session) -> int:
	var total := 0
	for key in session.character_sparks.keys():
		total += maxi(0, int(session.character_sparks[key]))
	return total

# --- 1) Доступность: только для пройденного этажа Башни и без активного забега ---

func _test_availability() -> void:
	var sim = AutoReportScript.new()
	# Не пройденный этаж → first_clear_required, состояние не меняется.
	var fresh = _fresh_session(SAVE_AVAIL)
	var gold0: int = fresh.gold
	var seals0: int = fresh.zov_seals
	var not_ready: Dictionary = sim.run(fresh, "floor_001")
	_check(not bool(not_ready.get("ok", true)) and String(not_ready.get("reason", "")) == "first_clear_required", "avail: uncompleted floor rejected (%s)" % str(not_ready.get("reason")))
	_check(fresh.gold == gold0 and fresh.zov_seals == seals0 and fresh.get_active_floor_run().is_empty(), "avail: rejected run leaves state untouched")
	_check(fresh.get_floor_progress_entry("floor_001").get("runs", -1) == 0, "avail: rejected run does not increment runs")
	# Не этаж Башни / нет контента / пустой id.
	var camp: Dictionary = sim.run(fresh, "camp_foothold")
	_check(not bool(camp.get("ok", true)) and String(camp.get("reason", "")) == "not_tower_floor", "avail: camp rejected (%s)" % str(camp.get("reason")))
	var tutorial: Dictionary = sim.run(fresh, "tutorial_floor")
	_check(not bool(tutorial.get("ok", true)) and String(tutorial.get("reason", "")) == "not_tower_floor", "avail: tutorial floor rejected (%s)" % str(tutorial.get("reason")))
	var missing_floor: Dictionary = sim.run(fresh, "floor_002")
	_check(not bool(missing_floor.get("ok", true)) and String(missing_floor.get("reason", "")) == "model_unavailable", "avail: floor without content rejected (%s)" % str(missing_floor.get("reason")))
	var empty_floor: Dictionary = sim.run(fresh, "")
	_check(not bool(empty_floor.get("ok", true)) and String(empty_floor.get("reason", "")) == "bad_floor_id", "avail: empty floor id rejected")
	# Пройденный этаж → доступен (полный прогон проверяется ниже).
	var prepared = _prepared_session(SAVE_A)
	var info: Dictionary = prepared.get_floor_run_info("floor_001")
	_check(bool(info.get("first_clear", false)) and bool(info.get("can_auto_report", false)), "avail: prepared floor allows auto-report (%s)" % str(info))

# --- 2) Автоотчёт не ломает активный незавершённый забег ---

func _test_active_run_not_broken() -> void:
	var sim = AutoReportScript.new()
	var session = _prepared_session(SAVE_ACTIVE)
	var begun: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(begun.get("action", "")) == "started", "active: new run started")
	var run_id: int = int(begun.get("run_id", 0))
	session.add_world_flags(["gear_alpha_on"])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_training_hall"] = {"visited": true, "cleared": false}
	session.exploration_state["room_ref"] = "floors/floor_001/rooms/room_training_hall"
	session.exploration_state["position"] = {"x": 208.0, "y": 140.0}
	var gold0: int = session.gold
	var seals0: int = session.zov_seals
	var refused: Dictionary = sim.run(session, "floor_001")
	_check(not bool(refused.get("ok", true)) and String(refused.get("reason", "")) == "active_run", "active: auto-report blocked while run active (%s)" % str(refused.get("reason")))
	_check(session.has_active_floor_run("floor_001") and int(session.get_active_floor_run().get("run_id", 0)) == run_id, "active: run still active with same id")
	_check(bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("gear_alpha_on", false)), "active: run flags untouched")
	_check((session.get_exploration_state().get("rooms", {}) as Dictionary).has("floors/floor_001/rooms/room_training_hall"), "active: run room state untouched")
	_check(String(session.get_exploration_state().get("room_ref", "")) == "floors/floor_001/rooms/room_training_hall", "active: run position context untouched")
	_check(session.gold == gold0 and session.zov_seals == seals0, "active: balances untouched")
	_check(int(session.get_floor_progress_entry("floor_001").get("runs", 0)) == 1, "active: runs counter untouched (only active run counted)")

# --- 3) Детерминизм, последствия повтора, идемпотентность, сохранение отчёта ---

func _test_determinism_consequences_and_persistence() -> void:
	var sim = AutoReportScript.new()
	# Два независимых одинаково подготовленных сохранения.
	var session_a = _prepared_session(SAVE_A)
	var session_b = _prepared_session(SAVE_B)
	_check(session_a.save_progress() and session_b.save_progress(), "determinism: prepared saves written")
	var gold_a0: int = session_a.gold
	var seals_a0: int = session_a.zov_seals
	var xp_a0: int = _total_xp(session_a)
	_check(session_a.get_world_items().has("pioneers_tome") and int((session_a.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "determinism: unique book granted in first clear setup")
	_check(not session_a.get_world_items().has("ruin_blade_stub"), "determinism: equipment not yet granted before auto-report")
	var meta_before: Dictionary = session_a.get_floor_progress_entry("floor_001")
	_check(bool(meta_before.get("first_clear", false)) and int(meta_before.get("clears", 0)) == 1, "determinism: first_clear baseline")
	# Одинаковый seed/состояние → одинаковый отчёт и состояние.
	var result_a: Dictionary = sim.run(session_a, "floor_001")
	var result_b: Dictionary = sim.run(session_b, "floor_001")
	_check(bool(result_a.get("ok", false)) and bool(result_b.get("ok", false)), "determinism: both auto-reports ran (%s/%s)" % [str(result_a.get("reason")), str(result_b.get("reason"))])
	var report_a: Dictionary = result_a.get("report", {})
	var report_b: Dictionary = result_b.get("report", {})
	_check(report_a == report_b, "determinism: identical report for identical seed/state")
	_check(session_a.gold == session_b.gold and session_a.zov_seals == session_b.zov_seals and _total_xp(session_a) == _total_xp(session_b), "determinism: identical resulting balances")
	_check(session_a.get_floor_progress_entry("floor_001") == session_b.get_floor_progress_entry("floor_001"), "determinism: identical meta results (strict, incl. last_run/unique_items)")
	_check(session_a.get_floor_progress() == session_b.get_floor_progress(), "determinism: identical floor_progress incl. last_report")
	# Проверка содержания отчёта.
	_check(bool(report_a.get("cleared", false)) and String(report_a.get("result", "")) == "completed", "report: run completed (%s)" % str(report_a.get("result")))
	_check(String(report_a.get("mode", "")) == "auto" and bool(report_a.get("repeat", false)) and not bool(report_a.get("first_clear", true)), "report: mode auto / repeat, no first clear")
	_check(int(report_a.get("stars", 0)) >= 1 and int(report_a.get("best_stars", 0)) >= int(report_a.get("stars", 0)), "report: stars/best_stars present (%s/%s)" % [str(report_a.get("stars")), str(report_a.get("best_stars"))])
	_check(int(report_a.get("seals_delta", 0)) == 15, "report: repeat seals delta 15 (no +50 first-clear reward) (%s)" % str(report_a.get("seals_delta")))
	_check(int(report_a.get("gold_delta", 0)) > 0 and int(report_a.get("xp_delta", 0)) > 0, "report: gold/xp consequences applied (%s/%s)" % [str(report_a.get("gold_delta")), str(report_a.get("xp_delta"))])
	_check(int(report_a.get("encounters_won", 0)) >= 3 and int(report_a.get("encounters_lost", 0)) == 0, "report: encounters won/lost (%s/%s)" % [str(report_a.get("encounters_won")), str(report_a.get("encounters_lost"))])
	_check(int(report_a.get("chests_total", 0)) == 4 and int(report_a.get("chests_opened", 0)) >= 1 and int(report_a.get("chests_opened", 0)) <= 4, "report: chests opened/total (%s/%s)" % [str(report_a.get("chests_opened")), str(report_a.get("chests_total"))])
	_check(int(report_a.get("rooms_visited", 0)) >= 5 and int(report_a.get("steps", 0)) > 0, "report: rooms/steps present (%s/%s)" % [str(report_a.get("rooms_visited")), str(report_a.get("steps"))])
	_check(int(report_a.get("run_id", 0)) == 1 and int(report_a.get("run_seed", 0)) != 0, "report: run id/seed present (%s/%s)" % [str(report_a.get("run_id")), str(report_a.get("run_seed"))])
	_check(String(report_a.get("summary_text", "")).contains("Быстрый отчёт") and String(report_a.get("summary_text", "")).contains("Повторное прохождение") and String(report_a.get("summary_text", "")).contains("Печати Зова"), "report: deterministic summary text")
	# Последствия совпадают с правилами повтора (начисления применены к сессии).
	_check(session_a.zov_seals == seals_a0 + 15, "consequences: seals +15 applied (%d -> %d)" % [seals_a0, session_a.zov_seals])
	_check(session_a.gold == gold_a0 + int(report_a.get("gold_delta", 0)), "consequences: gold delta matches report (%d + %d = %d)" % [gold_a0, int(report_a.get("gold_delta", 0)), session_a.gold])
	_check(_total_xp(session_a) == xp_a0 + int(report_a.get("xp_delta", 0)), "consequences: xp delta matches report (%d + %d = %d)" % [xp_a0, int(report_a.get("xp_delta", 0)), _total_xp(session_a)])
	# Мета: first_clear остаётся, clears+1, best_stars=max, last_run completed, забег не активен.
	var meta_after: Dictionary = session_a.get_floor_progress_entry("floor_001")
	_check(bool(meta_after.get("first_clear", false)) and int(meta_after.get("clears", 0)) == 2 and int(meta_after.get("runs", 0)) == 1, "consequences: meta first_clear kept, clears=2, runs=1 (%s)" % str(meta_after))
	_check(int(meta_after.get("best_stars", 0)) == maxi(int(meta_before.get("best_stars", 0)), int(report_a.get("stars", 0))), "consequences: best_stars=max")
	_check(int(meta_after.get("last_finalized_run_id", 0)) == int(report_a.get("run_id", -1)), "consequences: last_finalized_run_id recorded")
	var last_run: Dictionary = meta_after.get("last_run", {})
	_check(String(last_run.get("result", "")) == "completed" and bool(last_run.get("cleared", false)) and not bool(last_run.get("first_clear", true)), "consequences: last_run completed, not first clear (%s)" % str(last_run))
	_check(not session_a.has_active_floor_run("floor_001") and session_a.get_active_floor_run().is_empty(), "consequences: no active run after auto-report")
	# Уникальные предметы: на повторе не дублируются (книга остаётся 1 шт.; снаряжение
	# из тайника либо не открыто, либо сконвертировано в золото).
	_check(int((session_a.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "consequences: unique book still quantity 1")
	_check(not session_a.get_world_items().has("ruin_blade_stub"), "consequences: unique equipment not granted on repeat (converted)")
	_check((meta_after.get("unique_items", {}) as Dictionary).has("pioneers_tome"), "consequences: unique_items meta kept")
	_check(not (meta_after.get("unique_items", {}) as Dictionary).has("ruin_blade_stub"), "consequences: repeat does not record unique equipment as granted")
	# Идемпотентность: повторная выдача награды завершения в том же (завершённом) забеге
	# отклоняется, балансы/счётчики не меняются.
	var gold_done: int = session_a.gold
	var seals_done: int = session_a.zov_seals
	var dup_clear: Dictionary = session_a.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(String(dup_clear.get("reason", "")) == "already_claimed" and session_a.gold == gold_done and session_a.zov_seals == seals_done, "idempotence: duplicate clear reward rejected, balances unchanged")
	_check(int(session_a.get_floor_progress_entry("floor_001").get("clears", 0)) == 2, "idempotence: clears not incremented twice")
	# Сохранение: отчёт/мета/балансы/герои переживают загрузку.
	var last_report: Dictionary = session_a.get_last_floor_report()
	_check(last_report == report_a, "persistence: last_report stored in session meta")
	var seals_after: int = session_a.zov_seals
	var gold_after: int = session_a.gold
	var xp_after: int = _total_xp(session_a)
	_check(session_a.save_progress(), "persistence: save_progress ok")
	var reloaded = GameSessionScript.new(SAVE_A)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	_check(reloaded.get_last_floor_report() == report_a, "persistence: last_report restored from save")
	var meta_reloaded: Dictionary = reloaded.get_floor_progress_entry("floor_001")
	_check(bool(meta_reloaded.get("first_clear", false)) and int(meta_reloaded.get("clears", 0)) == 2 and int(meta_reloaded.get("best_stars", 0)) == int(meta_after.get("best_stars", -1)) and int(meta_reloaded.get("runs", 0)) == 1, "persistence: floor meta restored (%s)" % str(meta_reloaded))
	_check(reloaded.zov_seals == seals_after and reloaded.gold == gold_after and _total_xp(reloaded) == xp_after, "persistence: balances/xp restored (%d/%d/%d)" % [reloaded.zov_seals, reloaded.gold, _total_xp(reloaded)])
	_check(not reloaded.has_active_floor_run("floor_001"), "persistence: no active run restored")
	# Повторный автоотчёт (новый забег): снова repeat-награда 15 (не 50), первый
	# clear не повторяется, счётчики растут.
	var seals_before_second: int = reloaded.zov_seals
	var second: Dictionary = sim.run(reloaded, "floor_001")
	_check(bool(second.get("ok", false)), "second: auto-report runs again (%s)" % str(second.get("reason")))
	var report_second: Dictionary = second.get("report", {})
	_check(int(report_second.get("run_id", 0)) == 2 and not bool(report_second.get("first_clear", true)), "second: run_id 2, not first clear")
	_check(int(report_second.get("seals_delta", -1)) == 15 and reloaded.zov_seals == seals_before_second + 15, "second: repeat seals +15 again (no first-clear reward)")
	_check(int(reloaded.get_floor_progress_entry("floor_001").get("clears", 0)) == 3, "second: clears incremented to 3")
	_check(int((reloaded.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "second: unique book never duplicated")
	_check(reloaded.save_progress(), "second: save after second auto-report ok")

# --- 4) Поражение: последствия без постоянной потери героев, отчёт фиксирует ---

func _test_defeat_without_permanent_loss() -> void:
	var sim = AutoReportScript.new()
	var session = _prepared_session(SAVE_DEFEAT)
	# Ослабляем отряд: бойцы гарантированно проигрывают встречи (0 атаки, 1 HP).
	for raw_hero in session.heroes:
		if typeof(raw_hero) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = raw_hero
		hero["hp"] = 1
		hero["max_hp"] = 1
		hero["attack"] = 0
		hero["defense"] = 0
		hero["alive"] = true
		if hero.has("rpg"):
			hero.erase("rpg")
		hero.erase("rpg_abilities")
		hero.erase("rpg_passives")
		hero.erase("rpg_spells")
		hero.erase("rpg_equipment")
	var heroes_before: int = session.heroes.size()
	var hero_ids_before: Array = []
	for raw_hero in session.heroes:
		var hero_entry: Dictionary = raw_hero
		hero_ids_before.append(String(hero_entry.get("id", "")))
	var seals_before: int = session.zov_seals
	var meta_before: Dictionary = session.get_floor_progress_entry("floor_001")
	var result: Dictionary = sim.run(session, "floor_001")
	_check(bool(result.get("ok", false)), "defeat: auto-report executed (%s)" % str(result.get("reason")))
	var run_result: Dictionary = result.get("run_result", {})
	var report: Dictionary = result.get("report", {})
	_check(not bool(run_result.get("cleared", true)) and not bool(report.get("cleared", true)), "defeat: run not cleared")
	_check(String(report.get("result", "")) == "failed" and int(report.get("stars", -1)) == 0, "defeat: report result failed, 0★ (%s/%s)" % [str(report.get("result")), str(report.get("stars"))])
	_check(int(report.get("encounters_lost", 0)) >= 1, "defeat: report records defeats (%s)" % str(report.get("encounters_lost")))
	_check(String(report.get("summary_text", "")).contains("не завершён") and String(report.get("summary_text", "")).contains("Герои не погибают"), "defeat: summary explains failure and no permadeath")
	_check(int(report.get("seals_delta", -1)) == 0 and session.zov_seals == seals_before, "defeat: no clear/repeat seals reward (%d -> %d)" % [seals_before, session.zov_seals])
	var meta_after: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(bool(meta_after.get("first_clear", false)) and int(meta_after.get("clears", 0)) == int(meta_before.get("clears", 0)), "defeat: first_clear/clears unchanged (%s)" % str(meta_after))
	_check(int(meta_after.get("best_stars", 0)) == int(meta_before.get("best_stars", 0)), "defeat: best_stars unchanged")
	_check(int(meta_after.get("runs", 0)) == int(meta_before.get("runs", 0)) + 1, "defeat: failed attempt counted as a run")
	var last_run: Dictionary = meta_after.get("last_run", {})
	_check(String(last_run.get("result", "")) == "aborted" and not bool(last_run.get("cleared", true)), "defeat: last_run marked aborted (%s)" % str(last_run))
	_check(not session.has_active_floor_run("floor_001") and session.get_active_floor_run().is_empty(), "defeat: no active run left (new start not blocked)")
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_floor_clear"), "defeat: floor clear reward not claimed")
	# Постоянной смерти героев нет: состав/герои на месте, флаги alive не сброшены.
	_check(session.heroes.size() == heroes_before, "defeat: party size unchanged (%d)" % session.heroes.size())
	var all_alive := true
	var current_ids: Array = []
	for raw_hero in session.heroes:
		if typeof(raw_hero) != TYPE_DICTIONARY:
			continue
		var hero_entry: Dictionary = raw_hero
		current_ids.append(String(hero_entry.get("id", "")))
		if not bool(hero_entry.get("alive", true)):
			all_alive = false
	_check(current_ids == hero_ids_before, "defeat: same heroes in party")
	_check(all_alive, "defeat: heroes not permanently killed")
	_check(session.get_last_floor_report() == report, "defeat: last_report stored")
	_check(session.save_progress(), "defeat: save after failed report ok")
	var reloaded = GameSessionScript.new(SAVE_DEFEAT)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	_check(String(reloaded.get_last_floor_report().get("result", "")) == "failed" and reloaded.heroes.size() == heroes_before, "defeat: failed report persisted and heroes intact after reload")
	_check(not reloaded.has_active_floor_run("floor_001"), "defeat: no active run after reload")
