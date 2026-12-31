extends SceneTree

const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const MissionFormatter = preload("res://scripts/presentation/mission_formatter.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const SAVE_DIR := "user://missions_ui_tests"
const SAVE_PATH := "user://missions_ui_tests/missions_ui_save.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if dir_error != OK and DirAccess.open(SAVE_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [SAVE_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	await process_frame
	_test_formatter()
	await _test_ui()
	_cleanup()
	print("\nMissionsUI tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + file_name))

func _load_saved() -> Dictionary:
	var manager = SaveManagerScript.new(SAVE_PATH)
	var loaded: Dictionary = manager.load_game()
	return loaded if manager.last_load_status == SaveManagerScript.LOAD_OK else {}

func _test_formatter() -> void:
	var formatter = MissionFormatter.new()
	var view := [
		{"mission_id": "m1", "title": "Первое", "description": "Описание первого.", "progress": 1, "required": 1, "completed": true, "claimed": false, "reward_gold": 40},
		{"mission_id": "m2", "title": "Второе", "description": "", "progress": 1, "required": 1, "completed": true, "claimed": true, "reward_gold": 60},
		{"mission_id": "m3", "title": "", "description": "", "progress": 0, "required": 5, "completed": false, "claimed": false, "reward_gold": 0}
	]
	var panel: String = formatter.format_panel(view)
	_check(panel.contains("• Первое: 1/1 (награда: 40 золота) — выполнено, награда доступна"), "format: available reward line")
	_check(panel.contains("  Описание первого."), "format: description line")
	_check(panel.contains("• Второе: 1/1 (награда: 60 золота) — награда получена"), "format: claimed line")
	_check(panel.contains("• m3: 0/5 (награда: 0 золота)"), "format: in-progress line with id fallback")
	_check(formatter.format_panel([]) == "Задания гильдии недоступны.", "format: empty panel fallback")
	_check(formatter.format_panel(["bad", null]) == "Задания гильдии недоступны.", "format: malformed view fallback")
	var clamped_panel: String = formatter.format_panel([{"mission_id": "x", "progress": 9, "required": 2, "completed": true, "reward_gold": -5}])
	_check(clamped_panel.contains("x: 2/2 (награда: 0 золота)"), "format: clamps progress and reward")
	_check(formatter.format_completion({"title": "Первое", "reward_gold": 40}) == "Задание выполнено: «Первое» (награда: 40 золота).", "format: completion with reward")
	_check(formatter.format_completion({"mission_id": "m1", "reward_gold": 0}) == "Задание выполнено: «m1».", "format: completion without reward and id fallback")
	_check(formatter.format_completion({}).contains("«Задание»"), "format: completion fallback title")
	_check(formatter.format_progress({"title": "Пятое", "progress": 2, "required": 5}) == "Задание «Пятое»: 2/5.", "format: progress line")
	_check(formatter.format_progress({"title": "Пятое", "progress": 9, "required": 5}) == "Задание «Пятое»: 5/5.", "format: progress clamps")
	_check(formatter.format_progress({"mission_id": "m5", "progress": 1, "required": 3}) == "Задание «m5»: 1/3.", "format: progress id fallback")
	var claim_line: String = formatter.format_claim_result({
		"missions": [
			{"mission_id": "m1", "title": "Первое", "reward_gold": 40},
			{"mission_id": "m2", "title": "Второе", "reward_gold": 60}
		],
		"total_gold": 100,
		"gold": 250
	})
	_check(claim_line == "Получены награды за задания: «Первое» (+40), «Второе» (+60). Всего золота: +100 (осталось 250).", "format: claim result line")
	_check(formatter.format_claim_result({"missions": [], "total_gold": 0, "gold": 10}) == "", "format: empty claim result")
	_check(formatter.format_claim_result({}) == "", "format: malformed claim result")
	_check(formatter.failure_label("not_completed") == "задание ещё не выполнено", "format: failure not_completed")
	_check(formatter.failure_label("already_claimed") == "награда уже получена", "format: failure already_claimed")
	_check(formatter.failure_label("nothing_to_claim") == "нет готовых наград", "format: failure nothing_to_claim")
	_check(formatter.failure_label("gold_limit") == "запас золота достиг предела", "format: failure gold_limit")
	_check(formatter.failure_label("missions_unavailable") == "каталог заданий недоступен", "format: failure missions_unavailable")
	_check(formatter.failure_label("mission_not_found") == "задание не найдено", "format: failure mission_not_found")
	_check(formatter.failure_label("unknown_reason") == "unknown_reason", "format: unknown failure passthrough")
	var adapter = InputAdapter.new()
	_check(adapter.key_bindings.get(KEY_C, "") == InputAdapter.CMD_CLAIM_MISSIONS, "format: key C maps to claim missions")
	_check(InputAdapter.CMD_CLAIM_MISSIONS == "claim_missions", "format: command constant")

func _key_event(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event

func _test_ui() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "ui: main scene loads")
	if scene == null:
		return
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	root.add_child(game)
	await process_frame
	_check(game.mission_label != null, "ui: mission panel label exists")
	var panel_text: String = game.mission_label.text
	_check(panel_text.contains("• Первый шаг к вершине: 0/1 (награда: 40 золота)"), "ui: panel shows first mission with reward")
	_check(panel_text.contains("Одержите первую победу на этажах Башни."), "ui: panel shows mission description")
	_check(panel_text.contains("• Глубина Башни: 0/8 (награда: 180 золота)"), "ui: panel shows all missions")
	_check(game.claim_missions_button != null, "ui: claim button exists")
	_check(game.claim_missions_button.text == "Забрать награды", "ui: claim button caption without ready rewards")
	_check(game.claim_missions_button.disabled, "ui: claim button disabled initially")
	# First victory completes the first mission (not claimed automatically).
	var victory: Dictionary = game.session.apply_battle_result(true, game.battle_rules)
	var gold_after_victory: int = game.session.gold
	_check(gold_after_victory == 100 + int(victory.get("gold_reward", 0)), "ui: battle reward only before claim")
	game._refresh_ui()
	_check(game.mission_label.text.contains("• Первый шаг к вершине: 1/1 (награда: 40 золота) — выполнено, награда доступна"), "ui: panel shows completed mission")
	_check(game.claim_missions_button.text == "Забрать награды (1)", "ui: claim button shows ready count")
	_check(not game.claim_missions_button.disabled, "ui: claim button enabled when rewards ready")
	# During battle claim is blocked.
	game.battle_running = true
	game._refresh_controls()
	_check(game.claim_missions_button.disabled, "ui: claim button disabled during battle")
	game.log_box.clear()
	game._on_claim_missions()
	game.input_adapter.send_command(InputAdapter.CMD_CLAIM_MISSIONS)
	await process_frame
	_check(game.log_box.get_parsed_text().is_empty(), "ui: claim blocked during battle")
	_check(game.session.gold == gold_after_victory and game.session.get_claimable_mission_count() == 1, "ui: blocked claim changes nothing")
	game.battle_running = false
	game._refresh_ui()
	_check(not game.claim_missions_button.disabled and game.claim_missions_button.text == "Забрать награды (1)", "ui: claim enabled after battle")
	# Claim via button.
	game.log_box.clear()
	game.claim_missions_button.pressed.emit()
	await process_frame
	var claim_log: String = game.log_box.get_parsed_text()
	_check(claim_log.contains("Получены награды за задания: «Первый шаг к вершине» (+40). Всего золота: +40 (осталось %d)." % (gold_after_victory + 40)), "ui: claim result logged")
	_check(claim_log.contains("Прогресс сохранён."), "ui: claim autosaved")
	_check(game.session.gold == gold_after_victory + 40, "ui: claim added reward gold")
	_check(game.mission_label.text.contains("• Первый шаг к вершине: 1/1 (награда: 40 золота) — награда получена"), "ui: panel marks reward received")
	_check(game.claim_missions_button.disabled and game.claim_missions_button.text == "Забрать награды", "ui: claim button disabled after claiming everything")
	var saved: Dictionary = _load_saved()
	_check(not saved.is_empty(), "ui: save file valid after claim")
	var saved_missions: Dictionary = saved.get("missions", {})
	_check(bool((saved_missions.get("claimed", {}) as Dictionary).get("mission_first_victory", false)), "ui: claimed mission persisted")
	_check(int((saved_missions.get("progress", {}) as Dictionary).get("mission_first_victory", 0)) == 1, "ui: mission progress persisted")
	_check(int(saved.get("gold", -1)) == int(game.session.gold), "ui: gold persisted after claim")
	# Command C when nothing is claimable logs a failure and changes nothing.
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_CLAIM_MISSIONS)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Не удалось получить награды: нет готовых наград"), "ui: nothing-to-claim logged")
	_check(game.session.gold == gold_after_victory + 40, "ui: failed claim keeps gold")
	# Guild day advances guild missions and logs progress.
	game.log_box.clear()
	game._on_guild_day()
	await process_frame
	var guild_log: String = game.log_box.get_parsed_text()
	_check(guild_log.contains("День гильдии"), "ui: guild day logged")
	_check(guild_log.contains("Задание «Жизнь гильдии»: 1/3."), "ui: guild mission progress logged")
	_check(guild_log.contains("Прогресс сохранён."), "ui: guild day autosaved")
	_check(game.mission_label.text.contains("• Жизнь гильдии: 1/3 (награда: 45 золота)"), "ui: guild mission progress in panel")
	var gold_after_guild: int = game.session.gold
	# Second battle victory completes the floor-3 mission; key C claims it.
	var victory2: Dictionary = game.session.apply_battle_result(true, game.battle_rules)
	game._refresh_ui()
	_check(game.claim_missions_button.text == "Забрать награды (1)", "ui: floor3 reward ready")
	var gold_before_key_claim: int = game.session.gold
	game.log_box.clear()
	game._unhandled_input(_key_event(KEY_C))
	await process_frame
	var key_log: String = game.log_box.get_parsed_text()
	_check(key_log.contains("Получены награды за задания: «Третий рубеж» (+60)."), "ui: key C claims reward")
	_check(game.session.gold == gold_before_key_claim + 60, "ui: key C added reward gold")
	_check(game.session.get_claimable_mission_count() == 0, "ui: no claimable missions after key claim")
	_check(game.mission_label.text.contains("• Третий рубеж: 3/3 (награда: 60 золота) — награда получена"), "ui: floor3 marked received")
	_check(key_log.contains("Прогресс сохранён."), "ui: key claim autosaved")
	_check(game.session.gold == gold_after_guild + int(victory2.get("gold_reward", 0)) + 60, "ui: total gold matches rewards")
	# Verify save after key claim contains both claimed missions and progress.
	var saved2: Dictionary = _load_saved()
	var saved_claimed2: Dictionary = (saved2.get("missions", {}) as Dictionary).get("claimed", {})
	_check(bool(saved_claimed2.get("mission_first_victory", false)) and bool(saved_claimed2.get("mission_floor_3", false)), "ui: both claims persisted")
	_check(int(saved2.get("gold", -1)) == int(game.session.gold), "ui: gold persisted after key claim")
	game.queue_free()
	await process_frame
