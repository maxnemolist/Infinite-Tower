extends SceneTree
## Этап N3b: модель забегов этажа, мета-прогресс, звёзды, первое/повторное
## прохождение, сброс забега, отзыв/прерывание, сохранение/загрузка, миграция
## старых сейвов (без floor_progress) и строгая валидация секции.

const GameSessionScript = preload("res://scripts/application/game_session.gd")
const FloorRunRules = preload("res://scripts/domain/exploration/floor_run_rules.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://floor_runs_tests"
const SAVE_PATH := "user://floor_runs_tests/save.json"
const SAVE_RESTART := "user://floor_runs_tests/restart.json"
const SAVE_ABORT := "user://floor_runs_tests/abort.json"
const SAVE_REPEAT := "user://floor_runs_tests/repeat.json"
const SAVE_STARS := "user://floor_runs_tests/stars.json"
const SAVE_MIGRATION := "user://floor_runs_tests/migrate.json"
const SAVE_LEGACY_EMPTY := "user://floor_runs_tests/legacy_empty.json"
const NEW_GAME_SEED := 424242

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_cleanup()
	_test_new_run_reset_and_meta_preserved()
	_cleanup()
	_test_restart_mid_run_keeps_active_run()
	_cleanup()
	_test_abort_recall_and_restart()
	_cleanup()
	_test_first_clear_once_and_repeat_rewards()
	_cleanup()
	_test_unique_items_no_exploit()
	_cleanup()
	_test_stars_criteria()
	_cleanup()
	_test_floor2_unlocked_mechanic()
	_cleanup()
	_test_legacy_save_migration()
	_cleanup()
	_test_save_validation()
	_cleanup()
	_test_guardian_before_seal_not_first_clear()
	_cleanup()
	_test_supersede_other_floor_run()
	_cleanup()
	_test_reward_limits_atomic()
	_cleanup()
	print("\nFloor runs tests: %d passed, %d failed" % [_passed, _failed])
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

func _new_session(path: String = SAVE_PATH):
	var session = GameSessionScript.new(path)
	session.new_game_seed = NEW_GAME_SEED
	session.load_or_create()
	var tut: Dictionary = session.complete_tutorial()
	if not bool(tut.get("ok", false)) and String(tut.get("reason", "")) != "already_done":
		printerr("setup: tutorial failed: %s" % str(tut))
	return session

func _open_chest_flags() -> Array:
	return ["opened_chest_corridors", "opened_chest_training", "opened_chest_archive", "opened_chest_secret_vault"]

# --- 1) Новый забег сбрасывает состояние этажа; мета/туториал/мета-валюты живы ---

func _test_new_run_reset_and_meta_preserved() -> void:
	var session = _new_session(SAVE_PATH)
	var seals_after_tutorial: int = session.zov_seals
	_check(seals_after_tutorial == 150, "meta: tutorial grants 150 seals baseline (%d)" % seals_after_tutorial)
	# Мета/сюжет/туториал/искры/нарратив, которые должны пережить сброс забега.
	session.gold = 500
	session.character_sparks = {"magnus": 10}
	session.narrative_state["flags"]["saga_intro"] = true
	session.add_world_flags(["saga_flag", "tutorial_dummy_done"])
	# Забег 1 (как из Врат/карты): старт фиксирует run_id/runs/базовую линию.
	var run1: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(bool(run1.get("ok", false)) and String(run1.get("action", "")) == "started" and int(run1.get("run_id", 0)) == 1, "reset: run 1 started (%s)" % str(run1))
	session.add_world_flags(["floor_001_completed", "guardian_defeated", "bridge_extended", "secret_passage_open", "opened_chest_corridors", "opened_chest_archive"])
	# Состояние забега (как после исследования/наград).
	session.exploration_state["location_ref"] = "floors/floor_001"
	session.exploration_state["room_ref"] = "floors/floor_001/rooms/room_archive"
	session.exploration_state["position"] = {"x": 136.0, "y": 96.0}
	session.exploration_state["facing"] = "up"
	session.exploration_state["visited_locations"] = ["floors/camp_foothold", "floors/floor_001"]
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_archive"] = {"visited": true, "cleared": false}
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_secret_vault"] = {"visited": true, "cleared": false}
	session.exploration_state["objects"]["floors/floor_001/objects/object_chest_corridors"] = {"state": "used", "interactions": 1}
	session.exploration_state["objects"]["floors/floor_001/objects/object_gear_alpha"] = {"state": "used", "interactions": 1}
	session.exploration_state["encounters"]["floors/floor_001/encounters/encounter_patrol_corridors"] = {"triggered": true, "cleared": true, "trigger_ref": "trigger_patrol_corridors"}
	session.exploration_state["encounters_done"] = ["floors/floor_001/encounters/encounter_patrol_corridors"]
	session.exploration_state["triggers"]["floors/floor_001/triggers/trigger_patrol_corridors"] = true
	session.exploration_state["discovered"]["floors/floor_001/rooms/room_archive"] = true
	# Награда за забег (золото +35, флаг), уникальный предмет (книга) и предмет-кристалл.
	var chest_reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(bool(chest_reward.get("ok", false)), "reset: corridors chest claimed in run 1")
	var archive_reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	_check(bool(archive_reward.get("ok", false)) and session.get_world_items().has("pioneers_tome"), "reset: unique book granted in run 1")
	# Завершение забега 1 (первое прохождение): 2★ (cleared + secret; сундуков 2/4).
	var keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(keeper.get("ok", false)), "reset: keeper encounter completes in run 1")
	var floor_clear: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(floor_clear.get("ok", false)) and bool(floor_clear.get("first_clear_run", false)), "reset: floor clear finalizes first run as first clear")
	_check(int(floor_clear.get("stars", 0)) == 2, "reset: run 1 stars = 2 (cleared + secret, 2/4 chests) got %d" % int(floor_clear.get("stars", 0)))
	var meta1: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(bool(meta1.get("first_clear", false)) and int(meta1.get("clears", 0)) == 1 and int(meta1.get("best_stars", 0)) == 2 and int(meta1.get("runs", 0)) == 1, "reset: meta after run 1 (%s)" % str(meta1))
	_check(session.get_active_floor_run().is_empty(), "reset: no active run after finalize")
	var gold_after_run1: int = session.gold
	var seals_after_run1: int = session.zov_seals
	_check(seals_after_run1 == seals_after_tutorial + 50, "reset: first clear +50 seals (%d -> %d)" % [seals_after_tutorial, seals_after_run1])
	# Сундук-награда не должна дублироваться в том же забеге.
	var again: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(String(again.get("reason", "")) == "already_claimed", "reset: duplicate claim rejected in same run")
	# Забег 2 (повторный, новый заход) → сброс состояния этажа.
	var run2: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(bool(run2.get("ok", false)) and String(run2.get("action", "")) == "started", "reset: new run starts (%s)" % str(run2))
	_check(int(run2.get("run_id", 0)) == 2, "reset: run counter increments to 2 (%d)" % int(run2.get("run_id", 0)))
	var meta2: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(bool(meta2.get("first_clear", false)) and int(meta2.get("clears", 0)) == 1 and int(meta2.get("best_stars", 0)) == 2 and int(meta2.get("runs", 0)) == 2, "reset: meta preserved, runs=2 (%s)" % str(meta2))
	_check(session.has_active_floor_run("floor_001"), "reset: active run marker set")
	# Состояние забега очищено.
	var flags: Dictionary = session.get_exploration_state().get("flags", {})
	for flag_name in ["floor_001_completed", "guardian_defeated", "bridge_extended", "secret_passage_open", "opened_chest_corridors", "opened_chest_archive", "floor_001_cleared", "floor_cleared"]:
		_check(not bool(flags.get(flag_name, false)), "reset: floor flag %s cleared" % flag_name)
	var exp: Dictionary = session.get_exploration_state()
	_check(not (exp.get("rooms", {}) as Dictionary).has("floors/floor_001/rooms/room_archive"), "reset: rooms cleared")
	_check(not (exp.get("rooms", {}) as Dictionary).has("floors/floor_001/rooms/room_secret_vault"), "reset: secret room visit cleared")
	_check(not (exp.get("objects", {}) as Dictionary).has("floors/floor_001/objects/object_chest_corridors"), "reset: objects cleared")
	_check(not (exp.get("encounters", {}) as Dictionary).has("floors/floor_001/encounters/encounter_patrol_corridors"), "reset: encounters cleared")
	_check(not (exp.get("triggers", {}) as Dictionary).has("floors/floor_001/triggers/trigger_patrol_corridors"), "reset: triggers cleared")
	_check(not (exp.get("discovered", {}) as Dictionary).has("floors/floor_001/rooms/room_archive"), "reset: discovered cleared")
	_check((exp.get("encounters_done", []) as Array).is_empty(), "reset: encounters_done cleared")
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest"), "reset: reward claims cleared for new run")
	_check(not session.world_encounter_cleared("floors/floor_001/encounters/encounter_ruin_keeper"), "reset: encounter clears cleared for new run")
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_floor_clear"), "reset: floor clear claim cleared for new run")
	# Позиция — вход/спавн этажа.
	_check(String(exp.get("location_ref", "")) == "floors/floor_001", "reset: location is floor_001 (%s)" % String(exp.get("location_ref", "")))
	_check(String(exp.get("room_ref", "")) == "floors/floor_001/rooms/room_entrance_hall", "reset: room reset to entrance hall (%s)" % String(exp.get("room_ref", "")))
	var pos: Dictionary = exp.get("position", {})
	_check(absf(float(pos.get("x", -1.0)) - 240.0) < 0.01 and absf(float(pos.get("y", -1.0)) - 312.0) < 0.01, "reset: position reset to entry spawn (%s)" % str(pos))
	_check(int(exp.get("run_id", 0)) == 2 and String(exp.get("run_floor_id", "")) == "floor_001", "reset: active run persisted in exploration")
	# Мета/игрок/туториал/сюжет — сохранены.
	var exp_after: Dictionary = session.get_exploration_state()
	var flags_after: Dictionary = exp_after.get("flags", {})
	_check(bool(flags_after.get("saga_flag", false)) and bool(flags_after.get("tutorial_dummy_done", false)), "reset: saga/tutorial flags preserved")
	_check(session.gold == gold_after_run1 and session.zov_seals == seals_after_run1, "reset: gold/seals preserved (%d/%d)" % [session.gold, session.zov_seals])
	_check(int(session.character_sparks.get("magnus", 0)) == 10, "reset: sparks preserved")
	_check(session.tutorial_done == true, "reset: tutorial_done preserved")
	_check(bool((session.narrative_state.get("flags", {}) as Dictionary).get("saga_intro", false)), "reset: narrative preserved")
	_check(session.get_world_items().has("pioneers_tome"), "reset: unique item collection preserved")
	_check((meta2.get("unique_items", {}) as Dictionary).has("pioneers_tome"), "reset: unique item meta preserved")
	# Продолжение активного забега: состояние не сбрасывается.
	session.add_world_flags(["bridge_extended"])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_training_hall"] = {"visited": true, "cleared": false}
	var resumed: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(bool(resumed.get("ok", false)) and String(resumed.get("action", "")) == "resumed" and int(resumed.get("run_id", 0)) == 2, "continue: active run resumes without reset (%s)" % str(resumed))
	_check(session.get_floor_progress_entry("floor_001").get("runs", 0) == 2, "continue: runs counter not incremented on resume")
	_check(bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("bridge_extended", false)), "continue: run flag kept on resume")
	_check((session.get_exploration_state().get("rooms", {}) as Dictionary).has("floors/floor_001/rooms/room_training_hall"), "continue: run room state kept on resume")

# --- 2) Закрытие/перезапуск приложения посреди забега: забег сохраняется ---

func _test_restart_mid_run_keeps_active_run() -> void:
	var session = _new_session(SAVE_RESTART)
	var run1: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(run1.get("action", "")) == "started" and int(run1.get("run_id", 0)) == 1, "restart: run 1 started")
	session.add_world_flags(["floor_001_completed", "opened_chest_corridors", "opened_chest_training", "opened_chest_archive", "opened_chest_secret_vault", "secret_passage_open"])
	var first: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(first.get("ok", false)) and int(first.get("stars", 0)) == 3, "restart: first clear done (3★)")
	var begun: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(begun.get("action", "")) == "started" and int(begun.get("run_id", 0)) == 2, "restart: run 2 started")
	session.add_world_flags(["gear_alpha_on"])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_training_hall"] = {"visited": true, "cleared": false}
	session.exploration_state["location_ref"] = "floors/floor_001"
	session.exploration_state["room_ref"] = "floors/floor_001/rooms/room_training_hall"
	session.exploration_state["position"] = {"x": 208.0, "y": 140.0}
	session.exploration_state["facing"] = "up"
	_check(session.save_progress(), "restart: autosave mid-run succeeds")
	var saved_text := FileAccess.get_file_as_string(SAVE_RESTART)
	_check(saved_text.contains("floor_progress") and saved_text.contains("run_floor_id"), "restart: save has floor_progress + active run marker")
	# Перезапуск: новая сессия с того же файла.
	var reloaded = GameSessionScript.new(SAVE_RESTART)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	_check(reloaded.has_active_floor_run("floor_001"), "restart: active run restored")
	_check(int(reloaded.get_active_floor_run().get("run_id", 0)) == int(begun.get("run_id", 0)), "restart: run id restored")
	var meta: Dictionary = reloaded.get_floor_progress_entry("floor_001")
	_check(bool(meta.get("first_clear", false)) and int(meta.get("best_stars", 0)) == 3 and int(meta.get("runs", 0)) == 2, "restart: meta restored (%s)" % str(meta))
	_check(bool((reloaded.get_exploration_state().get("flags", {}) as Dictionary).get("gear_alpha_on", false)), "restart: run flag restored")
	_check(String(reloaded.get_exploration_state().get("room_ref", "")) == "floors/floor_001/rooms/room_training_hall", "restart: run room restored")
	var resumed: Dictionary = reloaded.begin_or_resume_floor_run("floor_001")
	_check(String(resumed.get("action", "")) == "resumed", "restart: begin_or_resume continues saved run (%s)" % str(resumed))

# --- 3) Отзыв (recall) прерывает забег без наград и не блокирует новый старт ---

func _test_abort_recall_and_restart() -> void:
	var session = _new_session(SAVE_ABORT)
	var begun: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(begun.get("action", "")) == "started", "abort: run started")
	var gold_before: int = session.gold
	var seals_before: int = session.zov_seals
	session.add_world_flags(["gear_alpha_on", "opened_chest_corridors"])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_training_hall"] = {"visited": true, "cleared": false}
	var aborted: Dictionary = session.abort_floor_run("floor_001", "withdraw")
	_check(bool(aborted.get("ok", false)) and String(aborted.get("abort_reason", "")) == "withdraw", "abort: recall aborts active run")
	_check(session.get_active_floor_run().is_empty(), "abort: active run marker cleared")
	_check(not session.has_active_floor_run("floor_001"), "abort: no active run on floor")
	_check(session.gold == gold_before and session.zov_seals == seals_before, "abort: no clear rewards on recall")
	var meta: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(not bool(meta.get("first_clear", false)) and int(meta.get("clears", 0)) == 0, "abort: no first clear recorded")
	var last_run: Dictionary = meta.get("last_run", {})
	_check(String(last_run.get("result", "")) == "aborted" and not bool(last_run.get("cleared", true)), "abort: last_run marked aborted (%s)" % str(last_run))
	_check(bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("gear_alpha_on", false)), "abort: run state kept until next entry")
	var second_abort: Dictionary = session.abort_floor_run("floor_001", "withdraw")
	_check(not bool(second_abort.get("ok", true)) and String(second_abort.get("reason", "")) == "no_active_run", "abort: second abort rejected")
	# Новый заход после отзыва: сброс состояния, новый номер забега, старт не заблокирован.
	var new_run: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(bool(new_run.get("ok", false)) and String(new_run.get("action", "")) == "started", "abort: new run starts after recall (%s)" % str(new_run))
	_check(int(new_run.get("run_id", 0)) == 2, "abort: new run id increments (%d)" % int(new_run.get("run_id", 0)))
	_check(not bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("gear_alpha_on", false)), "abort: next entry resets aborted run state")
	_check(not (session.get_exploration_state().get("rooms", {}) as Dictionary).has("floors/floor_001/rooms/room_training_hall"), "abort: aborted run rooms cleared on next entry")
	_check(int(session.get_floor_progress_entry("floor_001").get("runs", 0)) == 2, "abort: runs counter 2")
	# Прерывание забега на другом этаже при старте нового (один активный забег).
	var third: Dictionary = session.begin_or_resume_floor_run("floor_001", {})
	_check(String(third.get("action", "")) == "resumed", "abort: same floor continues active run")

# --- 4) Первое прохождение один раз; повторные забеги — repeat-награды без уникальной ---

func _test_first_clear_once_and_repeat_rewards() -> void:
	var session = _new_session(SAVE_REPEAT)
	var seals0: int = session.zov_seals
	# Забег 1: все сундуки + тайник + завершение → 3★, первое прохождение.
	session.begin_or_resume_floor_run("floor_001")
	session.add_world_flags(["floor_001_completed", "secret_passage_open"] + _open_chest_flags())
	_check(bool(session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest").get("ok", false)), "repeat: r1 corridors chest")
	_check(bool(session.apply_world_reward("floors/floor_001/rewards/reward_training_chest").get("ok", false)), "repeat: r1 training chest")
	_check(bool(session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest").get("ok", false)), "repeat: r1 archive chest (book)")
	_check(bool(session.apply_world_reward("floors/floor_001/rewards/reward_secret_chest").get("ok", false)), "repeat: r1 secret chest (equipment)")
	var keeper1: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(keeper1.get("ok", false)), "repeat: r1 keeper")
	var gold_before_clear: int = session.gold
	var seals_before_clear: int = session.zov_seals
	var clear1: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear1.get("ok", false)) and not bool(clear1.get("repeat", true)), "repeat: r1 floor clear is first clear")
	_check(int(clear1.get("seals", 0)) == 50 and int(clear1.get("gold", 0)) == 25, "repeat: r1 unique floor_clear reward 50 seals + 25 gold (%s)" % str(clear1.get("seals")))
	_check(session.zov_seals == seals_before_clear + 50 and session.gold == gold_before_clear + 25, "repeat: r1 balances +50/+25")
	_check(int(clear1.get("stars", 0)) == 3 and int(clear1.get("best_stars", 0)) == 3, "repeat: r1 3★ (%s/%s)" % [str(clear1.get("stars")), str(clear1.get("best_stars"))])
	var items_after_run1: Dictionary = session.get_world_items()
	_check(items_after_run1.has("pioneers_tome") and int((items_after_run1["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "repeat: book granted once in r1")
	_check(items_after_run1.has("ruin_blade_stub") and int((items_after_run1["ruin_blade_stub"] as Dictionary).get("quantity", 0)) == 1, "repeat: equipment granted once in r1")
	_check(int((items_after_run1.get("blue_crystal", {}) as Dictionary).get("quantity", 0)) == 1, "repeat: crystal granted in r1")
	_check(session.get_floor_progress_entry("floor_001").get("clears", 0) == 1, "repeat: clears=1 after r1")
	# Забег 2 (повторный): сброс; сундуки снова доступны, но уникальные предметы → золото.
	var run2: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(run2.get("action", "")) == "started" and int(run2.get("run_id", 0)) == 2, "repeat: r2 started")
	var gold_r2: int = session.gold
	var chest_corr: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(bool(chest_corr.get("ok", false)) and int(chest_corr.get("gold", 0)) == 35, "repeat: r2 gold chest repeats (+35)")
	var gold_after_corr: int = session.gold
	var chest_archive: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	_check(bool(chest_archive.get("ok", false)), "repeat: r2 archive chest claimed")
	_check(int(chest_archive.get("items", []).size()) == 0, "repeat: r2 unique book not granted as item")
	_check((chest_archive.get("converted_items", []) as Array).size() == 1 and int(((chest_archive.get("converted_items", []) as Array)[0] as Dictionary).get("gold", 0)) == 50, "repeat: r2 unique book converted to 50 gold (%s)" % str(chest_archive.get("converted_items")))
	_check(session.gold == gold_after_corr + 50, "repeat: r2 archive chest gives only converted gold (no base gold in reward)")
	_check(int((session.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "repeat: book quantity stays 1")
	var chest_secret: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_secret_chest")
	_check(int(chest_secret.get("gold", 0)) == 50 + 50 and (chest_secret.get("items", []) as Array).is_empty(), "repeat: r2 secret chest = 50 gold base + 50 converted equipment (%s)" % str(chest_secret.get("gold")))
	_check(int((session.get_world_items()["ruin_blade_stub"] as Dictionary).get("quantity", 0)) == 1, "repeat: equipment quantity stays 1")
	var chest_training: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_training_chest")
	_check(bool(chest_training.get("ok", false)) and int(chest_training.get("gold", 0)) == 15, "repeat: r2 training chest base gold +15")
	_check(int((session.get_world_items()["blue_crystal"] as Dictionary).get("quantity", 0)) == 2, "repeat: repeatable crystal quantity 2 (%d)" % int((session.get_world_items()["blue_crystal"] as Dictionary).get("quantity", 0)))
	_check(int(session.get_floor_progress_entry("floor_001").get("best_stars", 0)) == 3, "repeat: best_stars kept 3 from r1")
	# Завершение r2: repeat-награда (15 Печатей + 25 золота из floor_runs.repeat_gold), без +50/+25 уникальной.
	var keeper2: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(keeper2.get("ok", false)) and int((keeper2.get("reward", {}) as Dictionary).get("gold", 0)) == 80, "repeat: r2 keeper reward repeatable (gold +80)")
	_check(int((session.get_world_items()["keeper_sigil"] as Dictionary).get("quantity", 0)) == 2, "repeat: repeatable crystal keeper_sigil quantity 2 (%d)" % int((session.get_world_items()["keeper_sigil"] as Dictionary).get("quantity", 0)))
	var seals_before_r2_clear: int = session.zov_seals
	var gold_before_r2_clear: int = session.gold
	session.add_world_flags(["floor_001_completed", "secret_passage_open"] + _open_chest_flags())
	var clear2: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear2.get("ok", false)) and bool(clear2.get("repeat", false)), "repeat: r2 floor clear marked repeat")
	_check(int(clear2.get("seals", 0)) == 15 and int(clear2.get("gold", 0)) == 25, "repeat: r2 repeat reward 15 seals + 25 gold (%s/%s)" % [str(clear2.get("seals")), str(clear2.get("gold"))])
	_check(session.zov_seals == seals_before_r2_clear + 15 and session.gold == gold_before_r2_clear + 25, "repeat: r2 balances +15/+25")
	_check(not bool(clear2.get("first_clear_run", true)), "repeat: r2 is not first clear")
	_check((clear2.get("flags", []) as Array).has("floor_001_cleared"), "repeat: r2 still sets floor cleared flag for the run")
	_check(int(clear2.get("stars", 0)) == 3, "repeat: r2 stars 3 (all chests+secret)")
	var meta2: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(bool(meta2.get("first_clear", false)) and int(meta2.get("clears", 0)) == 2 and int(meta2.get("best_stars", 0)) == 3, "repeat: meta after r2 clears=2 (%s)" % str(meta2))
	# Повторный вызов завершения в том же забеге не дублирует награды/счётчики.
	var dup: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(String(dup.get("reason", "")) == "already_claimed", "repeat: duplicate floor clear rejected")
	_check(session.get_floor_progress_entry("floor_001").get("clears", 0) == 2 and session.zov_seals == seals_before_r2_clear + 15, "repeat: duplicate does not change clears/seals")
	# Забег 3: слабое прохождение (только завершение, без сундуков) → 1★, best_stars=max=3.
	session.begin_or_resume_floor_run("floor_001")
	session.add_world_flags(["floor_001_completed"])
	var clear3: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear3.get("ok", false)) and int(clear3.get("stars", 0)) == 1, "repeat: r3 no chests → 1★ (%s)" % str(clear3.get("stars")))
	_check(int(clear3.get("best_stars", 0)) == 3, "repeat: best_stars=max(3,1)=3 (%s)" % str(clear3.get("best_stars")))
	var meta3: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(int(meta3.get("clears", 0)) == 3 and int(meta3.get("best_stars", 0)) == 3, "repeat: meta clears=3 best=3")
	# Сохранение/загрузка меты и отсутствие повторной выдачи первого прохождения.
	_check(session.save_progress(), "repeat: save ok")
	var reloaded = GameSessionScript.new(SAVE_REPEAT)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	var meta_reloaded: Dictionary = reloaded.get_floor_progress_entry("floor_001")
	_check(bool(meta_reloaded.get("first_clear", false)) and int(meta_reloaded.get("clears", 0)) == 3 and int(meta_reloaded.get("best_stars", 0)) == 3 and int(meta_reloaded.get("runs", 0)) == 3, "repeat: meta survives save/load (%s)" % str(meta_reloaded))
	_check((meta_reloaded.get("unique_items", {}) as Dictionary).has("pioneers_tome") and (meta_reloaded.get("unique_items", {}) as Dictionary).has("ruin_blade_stub"), "repeat: unique items meta survives save/load")
	_check(int((reloaded.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "repeat: book quantity stays 1 after reload")

# --- 5) Уникальные предметы без эксплойта через отменённые забеги ---

func _test_unique_items_no_exploit() -> void:
	var session = _new_session()
	var run1: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(run1.get("action", "")) == "started", "exploit: first run started")
	var gold0: int = session.gold
	var r1: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	_check(bool(r1.get("ok", false)) and (r1.get("items", []) as Array).size() == 1, "exploit: book granted on first attempt")
	var items1: Dictionary = session.get_world_items()
	_check(int((items1.get("pioneers_tome", {}) as Dictionary).get("quantity", 0)) == 1, "exploit: book quantity 1")
	# Отзыв до завершения этажа — этаж НЕ пройден (first_clear=false).
	var aborted: Dictionary = session.abort_floor_run("floor_001", "withdraw")
	_check(bool(aborted.get("ok", false)) and not bool(session.get_floor_progress_entry("floor_001").get("first_clear", false)), "exploit: abort before clear keeps first_clear=false")
	# Новый забег: сундук снова доступен, но книга уже в мета unique_items → золото.
	var run2: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(run2.get("action", "")) == "started", "exploit: second run after abort starts")
	var gold_before_second: int = session.gold
	var r2: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	_check(bool(r2.get("ok", false)) and (r2.get("items", []) as Array).is_empty(), "exploit: no duplicate unique book after abort")
	_check((r2.get("converted_items", []) as Array).size() == 1 and int(r2.get("gold", 0)) == 50 and session.gold == gold_before_second + 50, "exploit: duplicate attempt converted to 50 gold")
	_check(int((session.get_world_items()["pioneers_tome"] as Dictionary).get("quantity", 0)) == 1, "exploit: book quantity still 1")
	# Первое прохождение всё ещё доступно позже: завершение даёт +50 Печатей.
	session.add_world_flags(["floor_001_completed"])
	var seals_before: int = session.zov_seals
	var clear: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear.get("ok", false)) and bool(clear.get("first_clear_run", false)) and session.zov_seals == seals_before + 50, "exploit: first clear still grants unique reward once")
	_check(session.gold >= gold0, "exploit: gold accumulated normally")
	# Проверка lack-of-unique: предмет из награды при first_clear=false и повторном claimed запрещён.
	var dup: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_archive_chest")
	_check(String(dup.get("reason", "")) == "already_claimed", "exploit: same-run duplicate rejected")

# --- 6) Критерии звёзд 1/2/3★ (детерминированно из состояния забега) ---

func _test_stars_criteria() -> void:
	var session = _new_session(SAVE_STARS)
	var model_result: Dictionary = session.load_world_model("floor_001")
	var model: Dictionary = model_result.get("model", {})
	_check(FloorRunRules.is_tower_floor("floor_001", model) and not FloorRunRules.is_tower_floor("tutorial_floor", {"kind": "tower_floor"}) and not FloorRunRules.is_tower_floor("camp_foothold", {"kind": "location"}), "stars: tower floor classifier")
	var chests: Array = FloorRunRules.chest_requirements(model)
	_check(chests.size() == 4, "stars: floor_001 has 4 chests (%d)" % chests.size())
	# 0★: без завершения — даже если открыты все сундуки/тайник.
	var no_clear := FloorRunRules.stars_breakdown("floor_001", model, {"opened_chest_corridors": true, "opened_chest_training": true, "opened_chest_archive": true, "opened_chest_secret_vault": true, "secret_passage_open": true}, ["room_secret_vault"])
	_check(int(no_clear.get("stars", -1)) == 0 and not bool(no_clear.get("cleared", true)), "stars: 0★ without completion")
	# 1★: этаж завершён (флаг печати/floor_001_completed), сундуков/тайника нет.
	var one := FloorRunRules.stars_breakdown("floor_001", model, {"floor_001_completed": true}, [])
	_check(int(one.get("stars", -1)) == 1 and bool(one.get("cleared", false)) and not bool(one.get("all_chests", true)) and not bool(one.get("secret_found", true)), "stars: 1★ cleared only (%s)" % str(one.get("criteria")))
	# 1★: завершение через флаг награды floor_clear (floor_001_cleared).
	var one_alt := FloorRunRules.stars_breakdown("floor_001", model, {"floor_001_cleared": true}, [])
	_check(int(one_alt.get("stars", -1)) == 1, "stars: 1★ via floor_clear reward flag")
	# 1★: 3 из 4 сундуков без тайника.
	var three_chests := FloorRunRules.stars_breakdown("floor_001", model, {"floor_001_completed": true, "opened_chest_corridors": true, "opened_chest_training": true, "opened_chest_archive": true}, [])
	_check(int(three_chests.get("stars", -1)) == 1 and int(three_chests.get("chests_opened", 0)) == 3 and int(three_chests.get("chests_total", 0)) == 4, "stars: 3/4 chests still 1★ (%s)" % str(three_chests.get("chests_opened")))
	# 2★: завершение + тайник найден (флаг secret_passage_open), но сундуков не все.
	var two_secret_flag := FloorRunRules.stars_breakdown("floor_001", model, {"floor_001_completed": true, "secret_passage_open": true}, [])
	_check(int(two_secret_flag.get("stars", -1)) == 2 and bool(two_secret_flag.get("secret_found", false)) and not bool(two_secret_flag.get("all_chests", true)), "stars: 2★ cleared + secret flag (%s)" % str(two_secret_flag.get("criteria")))
	# 2★: завершение + посещена секретная комната (room_secret_vault).
	var two_secret_room := FloorRunRules.stars_breakdown("floor_001", model, {"floor_001_completed": true}, ["room_secret_vault"])
	_check(int(two_secret_room.get("stars", -1)) == 2 and bool(two_secret_room.get("secret_found", false)), "stars: 2★ cleared + secret room visited")
	# 3★: завершение + все 4 сундука (включая тайник) → all_chests + secret_found.
	var all_flags := {"floor_001_completed": true, "secret_passage_open": true, "opened_chest_corridors": true, "opened_chest_training": true, "opened_chest_archive": true, "opened_chest_secret_vault": true}
	var three := FloorRunRules.stars_breakdown("floor_001", model, all_flags, ["room_archive"])
	_check(int(three.get("stars", -1)) == 3 and bool(three.get("all_chests", false)) and bool(three.get("secret_found", false)), "stars: 3★ cleared + all chests + secret (%s)" % str(three.get("criteria")))
	# Детерминизм: повторный расчёт даёт то же самое.
	var three_again := FloorRunRules.stars_breakdown("floor_001", model, all_flags, ["room_archive"])
	_check(three == three_again, "stars: breakdown deterministic")
	# 2★: все сундуки открыты, а secret-флаг/комната не заданы — секрет всё равно
	# засчитан по сундуку тайника? Нет: all_chests требует secret-сундук, а secret
	# найден по флагу открытия secret-сундука только если его флаг в secret_flags;
	# в floor_001 secret_flags = secret_passage_open / opened_chest_secret_vault,
	# поэтому all_chests без них невозможен; проверяем, что one+3chest не даёт 2★.
	# UI-текст звёзд.
	_check(FloorRunRules.stars_text(0) == "☆☆☆ · 0★" and FloorRunRules.stars_text(1) == "★☆☆ · 1★" and FloorRunRules.stars_text(2) == "★★☆ · 2★" and FloorRunRules.stars_text(3) == "★★★ · 3★", "stars: stars_text formats")
	# Через сессию: compute_floor_stars учитывает exploration-состояние и доп. флаги.
	session.begin_or_resume_floor_run("floor_001")
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_secret_vault"] = {"visited": true, "cleared": false}
	var computed: Dictionary = session.compute_floor_stars("floor_001", {"floor_001_completed": true})
	_check(int(computed.get("stars", -1)) == 2, "stars: session computes 2★ (cleared + visited secret room) (%s)" % str(computed.get("stars")))
	# Финализация: best_stars=max; 3★-прогон после 2★-прогона повышает.
	var fin: Dictionary = session._finalize_floor_run("floor_001", model, {"floor_001_completed": true})
	_check(bool(fin.get("ok", false)) and int(fin.get("stars", 0)) == 2 and int(fin.get("best_stars", 0)) == 2, "stars: finalize run1 → 2★ best 2")
	session.begin_or_resume_floor_run("floor_001")
	for flag_name in all_flags.keys():
		session.add_world_flags([flag_name])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_secret_vault"] = {"visited": true, "cleared": false}
	var fin2: Dictionary = session._finalize_floor_run("floor_001", model, all_flags)
	_check(bool(fin2.get("ok", false)) and int(fin2.get("stars", 0)) == 3 and int(fin2.get("best_stars", 0)) == 3, "stars: finalize run2 → 3★ best 3")
	session.begin_or_resume_floor_run("floor_001")
	var fin3: Dictionary = session._finalize_floor_run("floor_001", model, {"floor_001_completed": true})
	_check(bool(fin3.get("ok", false)) and int(fin3.get("stars", 0)) == 1 and int(fin3.get("best_stars", 0)) == 3, "stars: finalize run3 → 1★ best stays 3")
	# Повторный вызов финализации того же run_id не дублирует счётчики.
	session.begin_or_resume_floor_run("floor_001")
	session.add_world_flags(["floor_001_completed"])
	var fin4: Dictionary = session._finalize_floor_run("floor_001", model, {"floor_001_completed": true})
	var run_id4: int = int(fin4.get("run_id", 0))
	_check(bool(fin4.get("ok", false)) and run_id4 > 0, "stars: finalize run4 ok")
	var clears_after_fin4: int = int(session.get_floor_progress_entry("floor_001").get("clears", 0))
	# Прямой повтор финализации с тем же run_id (маркер снят): защита по last_finalized_run_id.
	session.exploration_state["run_floor_id"] = "floor_001"
	session.exploration_state["run_id"] = run_id4
	var fin4_dup: Dictionary = session._finalize_floor_run("floor_001", model, {"floor_001_completed": true})
	_check(not bool(fin4_dup.get("ok", true)) and String(fin4_dup.get("reason", "")) == "already_finalized", "stars: duplicate finalize rejected (%s)" % str(fin4_dup.get("reason")))
	_check(int(session.get_floor_progress_entry("floor_001").get("clears", 0)) == clears_after_fin4, "stars: duplicate finalize does not increment clears")
	session.exploration_state["run_floor_id"] = ""
	session.exploration_state["run_id"] = 0

# --- 7) unlocked-механика этажа 2: открывается прогрессом, но контента нет ---

func _test_floor2_unlocked_mechanic() -> void:
	var session = _new_session()
	_check(not "floor_002" in Array(session.get_world_floor_ids()), "unlock: floor_002 has no content (Скоро)")
	_check(not session.is_floor_progress_unlocked("floor_002"), "unlock: floor_002 progress locked before floor_001 first clear")
	_check(session.is_floor_progress_unlocked("floor_001"), "unlock: floor_001 progress unlock base")
	session.add_world_flags(["floor_001_completed"])
	session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(session.get_floor_progress_entry("floor_001").get("first_clear", false)), "unlock: floor_001 first clear recorded")
	_check(session.is_floor_progress_unlocked("floor_002"), "unlock: floor_002 progress unlocked after floor_001 first clear")
	_check(not "floor_002" in Array(session.get_world_floor_ids()), "unlock: floor_002 still absent in content (node stays locked 'Скоро')")

# --- 8) Миграция старых сейвов (без floor_progress): first_clear/best_stars из флагов ---

func _test_legacy_save_migration() -> void:
	# 8a) Старый сейв с завершённым этажом (все сундуки + тайник) → first_clear=true, 3★.
	var session = _new_session(SAVE_MIGRATION)
	session.add_world_flags(["floor_001_completed", "secret_passage_open"] + _open_chest_flags())
	session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(session.save_progress(), "migration: base save written")
	# Удаляем секцию floor_progress и аддитивные поля забега из exploration — как старый v3-сейв.
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_MIGRATION))
	var root: Dictionary = raw
	root.erase("floor_progress")
	var exploration: Dictionary = root.get("exploration", {})
	for key in ["run_floor_id", "run_id", "run_baseline"]:
		exploration.erase(key)
	root["exploration"] = exploration
	var legacy_path := SAVE_MIGRATION
	_write_json(legacy_path, root)
	var migrated = GameSessionScript.new(legacy_path)
	migrated.new_game_seed = NEW_GAME_SEED
	migrated.load_or_create()
	var meta: Dictionary = migrated.get_floor_progress_entry("floor_001")
	_check(bool(meta.get("first_clear", false)) and int(meta.get("clears", 0)) >= 1, "migration: legacy completed floor → first_clear=true/clears>=1 (%s)" % str(meta))
	_check(int(meta.get("best_stars", 0)) == 3, "migration: legacy stars recomputed 3★ from flags (%d)" % int(meta.get("best_stars", 0)))
	_check(String((meta.get("last_run", {}) as Dictionary).get("result", "")) == "completed", "migration: last_run completed marked (%s)" % str(meta.get("last_run")))
	_check(not migrated.has_active_floor_run("floor_001"), "migration: legacy save has no active run")
	_check(String(migrated.get_exploration_state().get("run_floor_id", "x")) == "" and int(migrated.get_exploration_state().get("run_id", -1)) == 0, "migration: defaults for run fields")
	# 8b) Старый сейв с guardian_defeated (без печати/clear-флага), но всеми
	# сундуками и тайником → first_clear=true, звёзды пересчитаны точно (3★,
	# синтетический clear-флаг для breakdown не пишется в сейв).
	var session2 = _new_session(SAVE_LEGACY_EMPTY)
	session2.add_world_flags(["guardian_defeated", "secret_passage_open"] + _open_chest_flags())
	session2.exploration_state["rooms"]["floors/floor_001/rooms/room_secret_vault"] = {"visited": true, "cleared": false}
	_check(session2.save_progress(), "migration: second base save written")
	var raw2: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_LEGACY_EMPTY))
	var root2: Dictionary = raw2
	root2.erase("floor_progress")
	_write_json(SAVE_LEGACY_EMPTY, root2)
	var migrated2 = GameSessionScript.new(SAVE_LEGACY_EMPTY)
	migrated2.new_game_seed = NEW_GAME_SEED
	migrated2.load_or_create()
	var meta2: Dictionary = migrated2.get_floor_progress_entry("floor_001")
	_check(bool(meta2.get("first_clear", false)) and int(meta2.get("best_stars", 0)) == 3, "migration: guardian_defeated + all chests/secret legacy → 3★ (%s)" % str(meta2))
	_check(int((meta2.get("last_run", {}) as Dictionary).get("stars", 0)) == 3, "migration: legacy last_run stars 3 (%s)" % str(meta2.get("last_run")))
	var mig_flags: Dictionary = migrated2.get_exploration_state().get("flags", {})
	_check(not bool(mig_flags.get("floor_001_completed", false)), "migration: synthetic clear flag not written to save flags")
	# 8c) Старый сейв без завершения → first_clear=false/0★ (без записи меты).
	var session3 = _new_session()
	_check(session3.save_progress(), "migration: third base save written")
	var raw3: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	var root3: Dictionary = raw3
	root3.erase("floor_progress")
	_write_json(SAVE_PATH, root3)
	var migrated3 = GameSessionScript.new(SAVE_PATH)
	migrated3.new_game_seed = NEW_GAME_SEED
	migrated3.load_or_create()
	var meta3: Dictionary = migrated3.get_floor_progress_entry("floor_001")
	_check(not bool(meta3.get("first_clear", true)) and int(meta3.get("best_stars", -1)) == 0 and int(meta3.get("clears", -1)) == 0, "migration: uncompleted legacy stays first_clear=false/0★ (%s)" % str(meta3))
	_check(migrated3.tutorial_done == true and migrated3.zov_seals == 150, "migration: tutorial/seals preserved")
	# Повторное сохранение после миграции пишет секцию floor_progress (схема v3).
	_check(migrated.save_progress(), "migration: save after migration ok")
	var saved_after: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(legacy_path))
	_check(int(saved_after.get("schema_version", 0)) == 3 and saved_after.has("floor_progress"), "migration: schema stays v3 with floor_progress")
	_check((saved_after.get("floor_progress", {}) as Dictionary).has("run_counter"), "migration: run_counter present")

func _write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t"))
	file.close()

# --- 9) Строгая валидация секции floor_progress ---

func _test_save_validation() -> void:
	var session = _new_session()
	_check(session.save_progress(), "validation: baseline save ok")
	# Невалидные значения отклоняются SaveManager (save_progress=false).
	var bad_cases: Array = [
		{"label": "best_stars>3", "apply": func(s): s.floor_progress_state["floors"]["floor_001"] = {"first_clear": true, "clears": 1, "best_stars": 4, "runs": 1, "unique_items": {}, "last_run": {}, "last_finalized_run_id": 0}},
		{"label": "unknown entry field", "apply": func(s): s.floor_progress_state["floors"]["floor_001"] = {"first_clear": true, "hacked": 1}},
		{"label": "run_counter negative", "apply": func(s): s.floor_progress_state["run_counter"] = -5},
		{"label": "floors not object", "apply": func(s): s.floor_progress_state["floors"] = []},
		{"label": "bad floor key", "apply": func(s): s.floor_progress_state["floors"]["Floor-001!"] = {"first_clear": true}},
		{"label": "last_report unknown field", "apply": func(s): s.floor_progress_state["last_report"] = {"mode": "auto", "evil": "x"}},
		{"label": "last_report bad mode", "apply": func(s): s.floor_progress_state["last_report"] = {"mode": "hack"}},
		{"label": "unique_items false", "apply": func(s): s.floor_progress_state["floors"]["floor_001"] = {"unique_items": {"pioneers_tome": false}}}
	]
	for raw_case in bad_cases:
		var case: Dictionary = raw_case
		var backup: Dictionary = session.floor_progress_state.duplicate(true)
		(case["apply"] as Callable).call(session)
		var saved: bool = session.save_progress()
		_check(not saved, "validation: rejects %s" % String(case["label"]))
		session.floor_progress_state = backup
	# Валидная секция после восстановления снова сохраняется; exploration.run_baseline проверяется.
	var backup_exp: Dictionary = session.exploration_state.duplicate(true)
	session.exploration_state["run_baseline"] = {"gold": 1, "seals": 2, "xp": 3}
	session.exploration_state["run_floor_id"] = "floor_001"
	session.exploration_state["run_id"] = 1
	var bad_baseline: bool = session.save_progress()
	_check(not bad_baseline, "validation: incomplete run_baseline rejected")
	session.exploration_state["run_baseline"] = {"gold": 1, "seals": 2, "xp": 3, "sparks": 4}
	_check(session.save_progress(), "validation: valid floor_progress/run_baseline accepted")
	# Активный этаж без номера забега — некорректный (залипший) маркер.
	session.exploration_state["run_id"] = 0
	_check(not session.save_progress(), "validation: active run_floor_id requires run_id >= 1")
	session.exploration_state["run_id"] = 1
	session.exploration_state = backup_exp
	_check(session.save_progress(), "validation: baseline state saves again")

# --- 10) Победа над Хранителем до печати в современном сейве НЕ даёт first_clear ---

func _test_guardian_before_seal_not_first_clear() -> void:
	var session = _new_session()
	var began: Dictionary = session.begin_or_resume_floor_run("floor_001")
	_check(String(began.get("action", "")) == "started", "guardian: run started")
	var keeper: Dictionary = session.complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")
	_check(bool(keeper.get("ok", false)), "guardian: keeper defeated (floor_cleared/guardian_defeated flags)")
	_check(bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("guardian_defeated", false)), "guardian: guardian_defeated flag set")
	_check(not bool(session.get_floor_progress_entry("floor_001").get("first_clear", true)), "guardian: not first clear before seal")
	_check(session.save_progress(), "guardian: save before seal ok")
	var reloaded = GameSessionScript.new(SAVE_PATH)
	reloaded.new_game_seed = NEW_GAME_SEED
	reloaded.load_or_create()
	var meta_reloaded: Dictionary = reloaded.get_floor_progress_entry("floor_001")
	_check(not bool(meta_reloaded.get("first_clear", true)) and int(meta_reloaded.get("clears", -1)) == 0, "guardian: reload does not falsely mark first_clear (%s)" % str(meta_reloaded))
	_check(reloaded.has_active_floor_run("floor_001") and int(reloaded.get_active_floor_run().get("run_id", 0)) == 1, "guardian: active run preserved across reload")
	_check(String((meta_reloaded.get("last_run", {}) as Dictionary).get("result", "")) != "completed", "guardian: last_run not completed before seal")
	# Активация печати после перезагрузки — всё ещё первое прохождение (+50 Печатей).
	var seals_before: int = reloaded.zov_seals
	var gold_before: int = reloaded.gold
	var clear: Dictionary = reloaded.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear.get("ok", false)) and bool(clear.get("first_clear_run", false)), "guardian: seal after reload is first clear (%s)" % str(clear.get("reason")))
	_check(int(clear.get("seals", 0)) == 50 and int(clear.get("gold", 0)) == 25, "guardian: first-clear reward 50 seals + 25 gold (%s/%s)" % [str(clear.get("seals")), str(clear.get("gold"))])
	_check(reloaded.zov_seals == seals_before + 50 and reloaded.gold == gold_before + 25, "guardian: balances +50/+25 applied")
	var meta_after: Dictionary = reloaded.get_floor_progress_entry("floor_001")
	_check(bool(meta_after.get("first_clear", false)) and int(meta_after.get("clears", 0)) == 1 and int(meta_after.get("best_stars", 0)) == 1, "guardian: after seal meta first_clear/clears=1/1★ (%s)" % str(meta_after))
	_check(reloaded.get_active_floor_run().is_empty(), "guardian: run finalized after seal")
	# Сундуки, открытые до победы, учитываются в звёздах и после перезагрузки.
	var session2 = _new_session(SAVE_RESTART)
	session2.begin_or_resume_floor_run("floor_001")
	session2.add_world_flags(["floor_001_completed", "secret_passage_open"] + _open_chest_flags())
	session2.save_progress()
	var reloaded2 = GameSessionScript.new(SAVE_RESTART)
	reloaded2.new_game_seed = NEW_GAME_SEED
	reloaded2.load_or_create()
	var clear2: Dictionary = reloaded2.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear2.get("ok", false)) and int(clear2.get("stars", 0)) == 3 and bool(clear2.get("first_clear_run", false)), "guardian: 4/4 chests+secret across reload → 3★ first clear (%s)" % str(clear2.get("stars")))

# --- 11) Одновременно активен один забег: старт на другом этаже прерывает предыдущий ---

func _test_supersede_other_floor_run() -> void:
	var session = _new_session()
	var real_model: Dictionary = (session.load_world_model("floor_001").get("model", {}) as Dictionary).duplicate(true)
	var first: Dictionary = session.begin_or_resume_floor_run("floor_001", real_model)
	_check(String(first.get("action", "")) == "started" and int(first.get("run_id", 0)) == 1, "supersede: floor_001 run 1 started")
	session.add_world_flags(["gear_alpha_on"])
	var synth_model := {
		"floor_id": "floor_002",
		"kind": "tower_floor",
		"type": "tower_floor",
		"entry": {"room_id": "r1", "spawn_id": "s1"},
		"rooms": {"r1": {"id": "r1", "kind": "room", "spawns": {"s1": Vector2(10.0, 20.0)}, "objects": [], "npcs": [], "triggers": [], "exits": []}},
		"room_order": ["r1"],
		"objects": {},
		"npcs": {},
		"encounters": {},
		"rewards": {}
	}
	var second: Dictionary = session.begin_or_resume_floor_run("floor_002", synth_model)
	_check(bool(second.get("ok", false)) and String(second.get("action", "")) == "started" and int(second.get("run_id", 0)) == 2, "supersede: floor_002 run 2 started (%s)" % str(second))
	var active: Dictionary = session.get_active_floor_run()
	_check(String(active.get("floor_id", "")) == "floor_002" and int(active.get("run_id", 0)) == 2, "supersede: active run is floor_002 (%s)" % str(active))
	var meta1: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(String((meta1.get("last_run", {}) as Dictionary).get("result", "")) == "aborted" and int((meta1.get("last_run", {}) as Dictionary).get("run_id", 0)) == 1, "supersede: previous floor_001 run marked aborted (%s)" % str(meta1.get("last_run")))
	_check(not bool(meta1.get("first_clear", true)) and int(meta1.get("clears", -1)) == 0, "supersede: aborted run gives no first_clear")
	var meta2: Dictionary = session.get_floor_progress_entry("floor_002")
	_check(int(meta2.get("runs", 0)) == 1 and not bool(meta2.get("first_clear", true)), "supersede: floor_002 run counted (%s)" % str(meta2))
	_check(String(session.get_exploration_state().get("location_ref", "")) == "floors/floor_002" and String(session.get_exploration_state().get("room_ref", "")) == "floors/floor_002/rooms/r1", "supersede: entry point of new floor applied")
	var pos: Dictionary = session.get_exploration_state().get("position", {})
	_check(absf(float(pos.get("x", -1.0)) - 10.0) < 0.01 and absf(float(pos.get("y", -1.0)) - 20.0) < 0.01, "supersede: spawn position applied (%s)" % str(pos))
	# Возврат на floor_001: floor_002 прерывается, floor_001 начинается новым забегом (run 3) со сбросом.
	var back: Dictionary = session.begin_or_resume_floor_run("floor_001", real_model)
	_check(String(back.get("action", "")) == "started" and int(back.get("run_id", 0)) == 3, "supersede: floor_001 restarts as run 3 (%s)" % str(back))
	_check(String(session.get_active_floor_run().get("floor_id", "")) == "floor_001", "supersede: active run is floor_001")
	_check(String((session.get_floor_progress_entry("floor_002").get("last_run", {}) as Dictionary).get("result", "")) == "aborted", "supersede: floor_002 run aborted")
	_check(not bool((session.get_exploration_state().get("flags", {}) as Dictionary).get("gear_alpha_on", false)), "supersede: floor_001 run flags reset on new entry")
	_check(String(session.get_exploration_state().get("room_ref", "")) == "floors/floor_001/rooms/room_entrance_hall", "supersede: floor_001 entry room restored")

# --- 12) Лимиты золота/Печатей: атомарный отказ, состояние и мета не меняются ---

func _test_reward_limits_atomic() -> void:
	var session = _new_session()
	session.begin_or_resume_floor_run("floor_001")
	session.gold = 2147483640
	var meta_before: Dictionary = session.get_floor_progress_entry("floor_001")
	var chest_reward: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(not bool(chest_reward.get("ok", true)) and String(chest_reward.get("reason", "")) == "gold_limit", "limits: chest gold_limit rejected (%s)" % str(chest_reward.get("reason")))
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_corridors_chest") and session.gold == 2147483640, "limits: gold_limit keeps chest unclaimed and gold unchanged")
	_check(session.get_floor_progress_entry("floor_001") == meta_before, "limits: gold_limit keeps floor meta unchanged")
	session.gold = 100
	var chest_ok: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_corridors_chest")
	_check(bool(chest_ok.get("ok", false)) and session.gold == 135, "limits: chest works after gold fixed")
	# Лимит Печатей на завершении этажа: нет first_clear, нет финализации, забег активен.
	session.zov_seals = 2147483647 - 10
	session.add_world_flags(["floor_001_completed"])
	var gold_before: int = session.gold
	var clear_limit: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(not bool(clear_limit.get("ok", true)) and String(clear_limit.get("reason", "")) == "seals_limit", "limits: floor clear seals_limit rejected (%s)" % str(clear_limit.get("reason")))
	_check(not session.world_reward_claimed("floors/floor_001/rewards/reward_floor_clear"), "limits: failed clear reward not claimed")
	_check(session.gold == gold_before and session.zov_seals == 2147483647 - 10, "limits: failed clear leaves balances unchanged")
	var meta_after_limit: Dictionary = session.get_floor_progress_entry("floor_001")
	_check(not bool(meta_after_limit.get("first_clear", true)) and int(meta_after_limit.get("clears", -1)) == 0, "limits: failed clear does not finalize/mark first_clear (%s)" % str(meta_after_limit))
	_check(session.has_active_floor_run("floor_001") and int(session.get_active_floor_run().get("run_id", 0)) == 1, "limits: active run kept after failed clear")
	session.zov_seals = 100
	var seals_before_ok: int = session.zov_seals
	var clear_ok: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(clear_ok.get("ok", false)) and bool(clear_ok.get("first_clear_run", false)) and session.zov_seals == seals_before_ok + 50, "limits: clear works after seals fixed (+50 first-clear seals)")
	_check(session.gold == gold_before + 25 and session.get_floor_progress_entry("floor_001").get("clears", 0) == 1, "limits: clear applies +25 gold and clears=1")
