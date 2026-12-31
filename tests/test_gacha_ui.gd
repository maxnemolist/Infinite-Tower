extends SceneTree

const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const SAVE_DIR := "user://gacha_ui_tests"
const SAVE_PATH := "user://gacha_ui_tests/gacha_ui_save.json"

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
	_test_formatters()
	await _test_ui()
	_cleanup()
	print("\nGachaUI tests: %d passed, %d failed" % [_passed, _failed])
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

func _test_formatters() -> void:
	var formatter = EventLogFormatter.new()
	var header := formatter.format_gacha_summon({
		"banner_name": "Зов Башни",
		"count": 10,
		"total_cost": 900,
		"gold_after": 120
	})
	_check(header == "Призыв «Зов Башни» ×10: потрачено 900 золота (осталось 120).", "format: summon header")
	var default_header := formatter.format_gacha_summon({})
	_check(default_header.contains("Призыв") and default_header.contains("×0"), "format: header fallback")
	var new_line := formatter.format_gacha_result({
		"hero_name": "Тим",
		"rarity": "N",
		"is_new": true,
		"duplicate": false,
		"storage": "reserve"
	})
	_check(new_line == "[N] Тим — новый герой (в резерв)!", "format: new reserve hero line")
	var new_party_line := formatter.format_gacha_result({
		"hero_name": "Кай",
		"rarity": "R",
		"storage": "party"
	})
	_check(new_party_line == "[R] Кай — новый герой (в отряд)!", "format: new party hero line")
	var dup_line := formatter.format_gacha_result({
		"hero_name": "Рейн",
		"rarity": "R",
		"duplicate": true,
		"duplicate_gold": 25
	})
	_check(dup_line == "[R] Рейн — дубликат: +25 золота.", "format: duplicate line")
	var pity_line := formatter.format_gacha_result({
		"hero_name": "Вейла",
		"rarity": "SSR",
		"storage": "reserve",
		"pity": "ssr"
	})
	_check(pity_line.contains("новый герой (в резерв)") and pity_line.contains("Гарантия SSR!"), "format: SSR pity suffix")
	var sr_pity_line := formatter.format_gacha_result({
		"hero_name": "Ная",
		"rarity": "SR",
		"duplicate": true,
		"duplicate_gold": 75,
		"pity": "sr_plus"
	})
	_check(sr_pity_line.contains("дубликат: +75 золота") and sr_pity_line.contains("Гарантия SR+!"), "format: SR+ pity suffix on duplicate")
	var fallback_name := formatter.format_gacha_result({"hero_id": "g123"})
	_check(fallback_name.contains("g123"), "format: result falls back to hero id")
	_check(formatter.gacha_failure_label("not_enough_gold") == "недостаточно золота", "format: failure label")
	_check(formatter.gacha_failure_label("roster_full") == "нет свободного места для новых героев", "format: roster full label")
	_check(formatter.gacha_failure_label("duplicate_limit") == "счётчик дубликатов достиг предела", "format: duplicate limit label")
	_check(formatter.gacha_failure_label("unknown_reason") == "unknown_reason", "format: unknown failure label passthrough")
	var adapter = InputAdapter.new()
	_check(adapter.key_bindings.get(KEY_R, "") == InputAdapter.CMD_SUMMON, "format: key R maps to summon")
	_check(adapter.key_bindings.get(KEY_M, "") == InputAdapter.CMD_SUMMON_MULTI, "format: key M maps to summon multi")
	_check(InputAdapter.CMD_SUMMON == "summon" and InputAdapter.CMD_SUMMON_MULTI == "summon_multi", "format: command names")

func _test_ui() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "ui: main scene loads")
	if scene == null:
		return
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	root.add_child(game)
	await process_frame
	_check(game.hero_container.get_child_count() == 5, "ui: five hero cards")
	_check(game.summon_button != null and game.summon_button.text.contains("100"), "ui: summon button shows single cost")
	_check(game.summon_multi_button != null and game.summon_multi_button.text.contains("900"), "ui: multi summon button shows cost")
	_check(not game.summon_button.disabled and not game.summon_multi_button.disabled, "ui: summon buttons enabled outside battle")
	# Одиночный призыв через кнопку.
	game.summon_button.pressed.emit()
	await process_frame
	var log_text: String = game.log_box.get_parsed_text()
	_check(log_text.contains("Призыв «Зов Башни» ×1: потрачено 100 золота"), "ui: single summon header logged")
	_check(log_text.contains("новый герой") or log_text.contains("дубликат"), "ui: summon result line logged")
	_check(log_text.contains("Прогресс сохранён."), "ui: summon autosaved")
	_check(int(game.gold) < 100 and game.status_label.text.contains("Золото %d" % int(game.gold)), "ui: gold spent and status refreshed")
	var saved: Dictionary = _load_saved()
	_check(not saved.is_empty(), "ui: save file valid after summon")
	var saved_gacha: Dictionary = saved.get("gacha", {})
	_check(int(saved_gacha.get("total_pulls", 0)) == 1, "ui: total_pulls autosaved")
	_check(int(saved.get("gold", -1)) == int(game.gold), "ui: gold autosaved")
	var saved_reserve: Array = saved.get("reserve", [])
	_check(saved_reserve.size() == game.session.reserve.size(), "ui: reserve autosaved")
	_check(saved_reserve.size() <= 4, "ui: reserve holds only new gacha heroes")
	if saved_reserve.size() == 1:
		_check(log_text.contains("новый герой"), "ui: new hero logged when reserve grew")
	if not (saved_gacha.get("duplicates", {}) as Dictionary).is_empty():
		_check(log_text.contains("дубликат"), "ui: duplicate logged when duplicates recorded")
	# Недостаточно золота.
	game.session.gold = 0
	game._refresh_ui()
	game.log_box.clear()
	game.summon_button.pressed.emit()
	await process_frame
	var failure_log: String = game.log_box.get_parsed_text()
	_check(failure_log.contains("Призыв не удался: недостаточно золота"), "ui: insufficient gold logged")
	_check(game.session.gold == 0 and int(game.session.gacha_state.get("total_pulls", 0)) == 1, "ui: failed summon changes nothing")
	# Команды через InputAdapter.
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_SUMMON)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Призыв не удался: недостаточно золота"), "ui: summon command routed")
	game.log_box.clear()
	game.input_adapter.send_command(InputAdapter.CMD_SUMMON_MULTI)
	await process_frame
	_check(game.log_box.get_parsed_text().contains("Призыв не удался: недостаточно золота"), "ui: multi summon command routed")
	# Пакетный призыв.
	game.session.gold = 900
	game._refresh_ui()
	game.log_box.clear()
	game.summon_multi_button.pressed.emit()
	await process_frame
	var multi_log: String = game.log_box.get_parsed_text()
	_check(multi_log.contains("Призыв «Зов Башни» ×10: потрачено 900 золота"), "ui: multi summon header logged")
	_check(multi_log.contains("новый герой") or multi_log.contains("дубликат"), "ui: multi result lines logged")
	_check(multi_log.contains("Прогресс сохранён."), "ui: multi summon autosaved")
	_check(int(game.session.gacha_state.get("total_pulls", 0)) == 11, "ui: total pulls 11 after multi")
	_check(game.heroes.size() == 5, "ui: party still five heroes")
	_check(game.session.reserve.size() <= 4, "ui: reserve only new heroes from pool")
	var saved_multi: Dictionary = _load_saved()
	_check(int((saved_multi.get("gacha", {}) as Dictionary).get("total_pulls", 0)) == 11, "ui: multi pulls persisted")
	_check((saved_multi.get("reserve", []) as Array).size() == game.session.reserve.size(), "ui: reserve persisted after multi")
	_check(int(saved_multi.get("gold", -1)) == int(game.gold), "ui: gold persisted after multi")
	_check(game.status_label.text.contains("Золото %d" % int(game.gold)), "ui: status gold after multi")
	# Во время боя кнопки призыва заблокированы.
	game.battle_running = true
	game._refresh_controls()
	_check(game.summon_button.disabled and game.summon_multi_button.disabled, "ui: summon buttons disabled during battle")
	game.battle_running = false
	game._refresh_controls()
	_check(not game.summon_button.disabled and not game.summon_multi_button.disabled, "ui: summon buttons enabled after battle")
	game.queue_free()
	await process_frame