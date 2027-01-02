extends SceneTree
## Этап N2: экран «Приключение» — карта этажей: узлы из ContentRegistry
## (floor_001 с названием/сложностью/звёздами-заглушкой 0★ и пометкой «первое
## прохождение»), будущие этажи-заглушки «Скоро» без ложной функциональности,
## «Отправить отряд» → автономная экспедиция N1 на floor_001 (observer),
## отзыв → автономный хаб, «Продолжить на этаже» при сохранении на этаже,
## адаптивность wide/compact, touch-friendly кнопки.

const TEST_DIR := "user://adventure_map_tests"
const SAVE_PATH := "user://adventure_map_tests/save.json"
const NEW_GAME_SEED := 424242

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s" % TEST_DIR)
		quit(1)
		return
	_cleanup()
	await _test_wide_adventure_map()
	_cleanup()
	await _test_saved_on_floor_continue()
	_cleanup()
	await _test_compact_adventure_map()
	_cleanup()
	await _test_progress_stars_ui()
	_cleanup()
	print("\nAdventure map tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(viewport_size: Vector2i) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.upgrade_legacy_save_on_start = false
	# Этап N3a: карта приключений проверяется в состоянии «обучение пройдено»
	# (старт с туториала проверяет test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	game.session.tutorial_done = true
	game._refresh_ui()
	await process_frame
	return {"viewport": viewport, "game": game}

func _free_game(spawned: Dictionary) -> void:
	var viewport = spawned.get("viewport", null)
	var game = spawned.get("game", null)
	if game != null and is_instance_valid(game):
		if game.get_parent() != null:
			game.get_parent().remove_child(game)
		game.free()
	if viewport != null and is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame
	await process_frame

func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)

func _open_adventure(game) -> void:
	var shell = game.view.hub_shell
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame

func _test_wide_adventure_map() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	await _open_adventure(game)
	_check(shell.current_screen() == "adventure", "wide: adventure screen opens from nav (%s)" % shell.current_screen())
	_check(shell._adventure_nodes_row != null and shell._adventure_nodes_row.get_child_count() >= 2, "wide: adventure nodes rendered (%d)" % (shell._adventure_nodes_row.get_child_count() if shell._adventure_nodes_row != null else 0))
	# Узел floor_001: доступный этаж из контента (лагерь не этаж).
	var model_result: Dictionary = game.session.load_world_model("floor_001")
	var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	var floor_name := String(model.get("name", ""))
	_check(not floor_name.is_empty(), "wide: floor_001 model available (%s)" % floor_name)
	_check(not shell.adventure_launch_buttons.has("camp_foothold"), "wide: camp is not an adventure node")
	_check(shell.adventure_launch_buttons.has("floor_001"), "wide: floor_001 node has launch button")
	var node_card: Node = null
	for child in shell._adventure_nodes_row.get_children():
		if child.name == "AdventureNode_floor_001":
			node_card = child
			break
	_check(node_card != null, "wide: floor_001 node card present")
	var labels: Array = []
	if node_card != null:
		_collect_labels(node_card, labels)
	_check(labels.has(floor_name), "wide: node shows floor name (%s) in %s" % [floor_name, str(labels)])
	var has_difficulty := false
	var has_stars := false
	var has_first_clear := false
	var has_n3_note := false
	for text in labels:
		var line := String(text)
		if line.contains("Сложность"):
			has_difficulty = true
		if line.contains("0★") and line.contains("☆"):
			has_stars = true
		if line.contains("Первое прохождение"):
			has_first_clear = true
		if line.contains("N3"):
			has_n3_note = true
	_check(has_difficulty, "wide: node shows difficulty (%s)" % str(labels))
	_check(has_stars, "wide: node shows 0★ stars from floor_progress (%s)" % str(labels))
	_check(has_first_clear, "wide: node marks first clear (%s)" % str(labels))
	# Этап N3b: заглушка «звёзды и забеги — этап N3» убрана — реальные звёзды/мета.
	_check(not has_n3_note, "wide: node has no N3 stub note (%s)" % str(labels))
	_check(not shell.adventure_auto_report_buttons.has("floor_001"), "wide: fresh floor_001 has no auto-report button before first clear")
	var launch_button: Button = shell.adventure_launch_buttons["floor_001"]
	_check(not launch_button.disabled and launch_button.text == "Отправить отряд", "wide: floor_001 launch enabled 'Отправить отряд' (%s)" % launch_button.text)
	_check(launch_button.custom_minimum_size.y >= 48.0 and launch_button.focus_mode == Control.FOCUS_NONE, "wide: launch button touch-friendly ≥48")
	# Заблокированный/будущий этаж — узел-заглушка «Скоро», кнопка недоступна.
	_check(shell.adventure_launch_buttons.has("floor_002"), "wide: future floor placeholder node present")
	var locked_button: Button = shell.adventure_launch_buttons["floor_002"]
	_check(locked_button.disabled and locked_button.text == "Скоро", "wide: future floor disabled 'Скоро' (%s, disabled=%s)" % [locked_button.text, str(locked_button.disabled)])
	_check(not shell.adventure_auto_report_buttons.has("floor_002"), "wide: locked floor_002 has no auto-report button")
	var locked_card: Node = null
	for child in shell._adventure_nodes_row.get_children():
		if child.name == "AdventureNode_floor_002":
			locked_card = child
			break
	var locked_labels: Array = []
	if locked_card != null:
		_collect_labels(locked_card, locked_labels)
	_check(locked_labels.has("Скоро"), "wide: locked node status 'Скоро' (%s)" % str(locked_labels))
	# «Отправить отряд» → автономная экспедиция N1 на floor_001 (observer).
	launch_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "wide: launch opens floor_001 (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and not ws.hub_scene(), "wide: floor_001 runs in observer mode (autonomous expedition)")
	_check(ws.director != null and ws.director.current_status() == "active", "wide: expedition director active")
	_check(ws.observer_hud.visible, "wide: expedition observer HUD visible")
	_check(not shell.is_shell_visible(), "wide: hub shell hidden during floor expedition")
	_check(game.screen_stack.current_id() == "world" and game.world_host.current_world_id() == "floor_001", "wide: screen stack/world host on floor_001")
	_check(String(game.session.get_exploration_state().get("location_ref", "")) == "floors/floor_001", "wide: exploration state location is floor_001")
	# Отзыв отряда (кнопка/клавиша R наблюдателя) → возврат в автономный хаб с каркасом.
	ws.observer_hud.withdraw_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.hub_scene(), "wide: withdraw returns to autonomous camp (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and shell.is_shell_visible(), "wide: returned hub is autonomous with shell")
	await _free_game(spawned)

func _test_saved_on_floor_continue() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	# Этап N3b: активный незавершённый забег на floor_001 (маркер забега + сброс
	# exploration в позицию входа) → карта предлагает «Продолжить на этаже».
	var begun: Dictionary = game.session.begin_or_resume_floor_run("floor_001")
	_check(String(begun.get("action", "")) == "started", "saved: active run started for fixture (%s)" % str(begun.get("action", "")))
	game._refresh_ui()
	await _open_adventure(game)
	var launch_button: Button = shell.adventure_launch_buttons.get("floor_001", null)
	_check(launch_button != null and launch_button.text == "Продолжить на этаже", "saved: floor_001 offers continue (%s)" % (launch_button.text if launch_button != null else "null"))
	_check(not shell.adventure_auto_report_buttons.has("floor_001"), "saved: active run hides auto-report (only after first clear)")
	var card: Node = null
	for child in shell._adventure_nodes_row.get_children():
		if child.name == "AdventureNode_floor_001":
			card = child
			break
	var labels: Array = []
	if card != null:
		_collect_labels(card, labels)
	var has_saved_mark := false
	for text in labels:
		if String(text).contains("Забег №") or String(text).contains("продолжить"):
			has_saved_mark = true
	_check(has_saved_mark, "saved: node marks active run/continue state (%s)" % str(labels))
	if launch_button != null:
		launch_button.pressed.emit()
		await process_frame
		await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001" and ws.is_observer_mode(), "saved: continue launches/restores floor_001 observer (%s)" % ws.current_world_id())
	await _free_game(spawned)

func _test_compact_adventure_map() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450))
	var game = spawned["game"]
	var shell = game.view.hub_shell
	await _open_adventure(game)
	_check(shell.current_screen() == "adventure", "compact: adventure screen open")
	_check(shell._adventure_nodes_row.get_child_count() >= 2, "compact: nodes rendered")
	var launch_button: Button = shell.adventure_launch_buttons.get("floor_001", null)
	_check(launch_button != null and launch_button.size.y >= 48.0, "compact: launch button touch-friendly ≥48 (%.1f)" % (launch_button.size.y if launch_button != null else -1.0))
	var screen_rect: Rect2 = shell._screen_root.get_global_rect()
	_check(screen_rect.size.x <= 800.0 and screen_rect.size.y <= 450.0, "compact: adventure screen fits 800×450 (%.1f×%.1f)" % [screen_rect.size.x, screen_rect.size.y])
	for child in shell._adventure_nodes_row.get_children():
		var card_size: Vector2 = (child as Control).size
		_check(card_size.x <= 800.0, "compact: node card fits width (%.1f)" % card_size.x)
		break
	await _free_game(spawned)

# --- Этап N3b: реальные звёзды/бейджи/кнопки по floor_progress + быстрый отчёт ---

func _test_progress_stars_ui() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var session = game.session
	var shell = game.view.hub_shell
	# Пройденный этаж: first_clear, все 4 сундука + тайник → 3★.
	session.add_world_flags(["floor_001_completed", "secret_passage_open", "opened_chest_corridors", "opened_chest_training", "opened_chest_archive", "opened_chest_secret_vault"])
	session.exploration_state["rooms"]["floors/floor_001/rooms/room_secret_vault"] = {"visited": true, "cleared": false}
	var first: Dictionary = session.apply_world_reward("floors/floor_001/rewards/reward_floor_clear")
	_check(bool(first.get("ok", false)) and int(first.get("stars", 0)) == 3, "progress: first clear computes 3★ (%s)" % str(first.get("stars")))
	game._refresh_ui()
	await _open_adventure(game)
	_check(shell.current_screen() == "adventure", "progress: adventure screen open")
	var labels: Array = []
	var card: Node = null
	for child in shell._adventure_nodes_row.get_children():
		if child.name == "AdventureNode_floor_001":
			card = child
			break
	if card != null:
		_collect_labels(card, labels)
	var has_full_stars := false
	var has_done_badge := false
	for text in labels:
		var line := String(text)
		if line.contains("★★★") and line.contains("3★"):
			has_full_stars = true
		if line == "Пройдено":
			has_done_badge = true
	_check(has_full_stars, "progress: node shows real 3★ from floor_progress (%s)" % str(labels))
	_check(has_done_badge, "progress: node badge 'Пройдено' (%s)" % str(labels))
	var launch_button: Button = shell.adventure_launch_buttons["floor_001"]
	_check(launch_button.text == "Отправить отряд (повторный забег)" and not launch_button.disabled, "progress: launch offers repeat run (%s)" % launch_button.text)
	_check(shell.adventure_auto_report_buttons.has("floor_001"), "progress: auto-report button shown after first clear")
	var auto_button: Button = shell.adventure_auto_report_buttons["floor_001"]
	_check(auto_button.text == "Быстрый отчёт" and not auto_button.disabled, "progress: auto-report enabled without active run (%s, disabled=%s)" % [auto_button.text, str(auto_button.disabled)])
	_check(auto_button.custom_minimum_size.y >= 48.0 and auto_button.focus_mode == Control.FOCUS_NONE, "progress: auto-report button touch-friendly ≥48")
	# floor_002 остаётся «Скоро», но unlocked-механика отмечает прогресс (этаж 1 пройден).
	var floor2_labels: Array = []
	for child in shell._adventure_nodes_row.get_children():
		if child.name == "AdventureNode_floor_002":
			_collect_labels(child, floor2_labels)
	var floor2_progress := false
	for text in floor2_labels:
		if String(text).contains("прогресс открыт"):
			floor2_progress = true
	_check(floor2_progress, "progress: floor_002 unlocked-mechanic notes floor_001 first_clear (%s)" % str(floor2_labels))
	_check((shell.adventure_launch_buttons["floor_002"] as Button).disabled, "progress: floor_002 launch stays disabled (no content)")
	# «Быстрый отчёт» через кнопку карты → оверлей отчёта, награды/мета обновлены.
	var seals_before: int = session.get_zov_seals()
	var gold_before: int = session.gold
	auto_button.pressed.emit()
	await process_frame
	await process_frame
	_check(shell.is_run_report_visible(), "progress: hub report overlay visible after auto-report")
	_check(shell._report_label.text.contains("Повторное прохождение"), "progress: report summary shown (%s)" % shell._report_label.text)
	_check(shell._report_title.text.contains("Быстрый отчёт"), "progress: report title shown (%s)" % shell._report_title.text)
	_check(session.get_zov_seals() == seals_before + 15, "progress: auto-report repeat reward +15 seals (%d -> %d)" % [seals_before, session.get_zov_seals()])
	_check(session.gold > gold_before, "progress: auto-report applied gold consequences (%d -> %d)" % [gold_before, session.gold])
	_check(not session.has_active_floor_run("floor_001"), "progress: auto-report leaves no active run")
	_check(String(session.exploration_state.get("location_ref", "")) == "floors/camp_foothold", "progress: player location context preserved in hub (%s)" % String(session.exploration_state.get("location_ref", "")))
	_check((shell.adventure_launch_buttons["floor_001"] as Button).text == "Отправить отряд (повторный забег)", "progress: map refreshed after auto-report")
	# Закрытие отчёта «В хаб» скрывает оверлей, карта остаётся.
	shell._report_button.pressed.emit()
	await process_frame
	_check(not shell.is_run_report_visible() and shell.current_screen() == "adventure", "progress: report closed, adventure map stays")
	# Повторный отчёт: ширина текста следует за размером каркаса; смена экрана
	# скрывает оверлей (не висит поверх других экранов).
	(shell.adventure_auto_report_buttons["floor_001"] as Button).pressed.emit()
	await process_frame
	await process_frame
	_check(shell.is_run_report_visible(), "progress: report overlay visible on second auto-report")
	_check(absf(shell._report_label.custom_minimum_size.x - maxf(160.0, shell.size.x - 48.0)) < 0.01, "progress: report text width follows shell size (%s vs %s)" % [str(shell._report_label.custom_minimum_size.x), str(shell.size.x)])
	shell.open_screen("hero")
	await process_frame
	_check(not shell.is_run_report_visible() and shell.current_screen() == "hero", "progress: switching screen hides report overlay")
	shell.open_screen("adventure")
	await process_frame
	await _free_game(spawned)
