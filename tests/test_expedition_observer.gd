extends SceneTree
## Этап N1: режим наблюдателя в WorldScreen (через реальный main.tscn):
## ИИ сам двигается/взаимодействует без ручного ввода, HUD наблюдателя,
## пауза/скорость ×1/×2/×4/приоритеты/отзыв, камера за лидером, пауза при
## диалоге/панели/бое, touch-кнопки вместо джойстика, хаб остаётся ручным (N1).

const InputAdapter = preload("res://scripts/input/input_adapter.gd")

const TEST_DIR := "user://expedition_observer_tests"
const SAVE_WIDE := "user://expedition_observer_tests/wide.json"
const SAVE_COMPACT := "user://expedition_observer_tests/compact.json"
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
	await _test_wide_observer_flow()
	_cleanup()
	await _test_compact_touch_hud()
	_cleanup()
	print("\nExpedition observer tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(viewport_size: Vector2i, save_path: String):
	_cleanup()
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = save_path
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	game.session.new_game_seed = NEW_GAME_SEED
	viewport.add_child(game)
	await process_frame
	await process_frame
	return {"viewport": viewport, "game": game}

func _free_game(spawned: Dictionary) -> void:
	var viewport: SubViewport = spawned["viewport"]
	var game: Node = spawned["game"]
	if is_instance_valid(game) and game.get_parent() != null:
		game.get_parent().remove_child(game)
	if is_instance_valid(game):
		game.free()
	if is_instance_valid(viewport):
		viewport.queue_free()
	await process_frame

func _key(keycode: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

func _open_floor_observer(game) -> bool:
	if not game.view.is_world_visible():
		game.world_toggle_button.pressed.emit()
		await process_frame
		await process_frame
	if not game.view.is_world_visible():
		return false
	game._on_world_travel_requested("floors/floor_001", "")
	await process_frame
	await process_frame
	return game.view.world_screen.is_open() and game.view.world_screen.current_world_id() == "floor_001"

# --- 1280x720: observer по умолчанию, HUD, пауза/скорость/приоритет/отзыв -----------

func _test_wide_observer_flow() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), SAVE_WIDE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	# События экспедиции публикуются в EventBus (подписка до первых тиков ИИ).
	var intents: Array = []
	var priority_events: Array = []
	game.session.event_bus.subscribe("intent_decided", func(payload: Dictionary) -> void: intents.append(payload))
	game.session.event_bus.subscribe("expedition_priority_changed", func(payload: Dictionary) -> void: priority_events.append(payload))
	# 1) Этап N2: хаб (camp_foothold) — автономная сцена (observer без ИИ-беготни):
	# ручной джойстик/HUD экспедиции скрыты, точки открываются маркерами/меню.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "wide: camp world opened")
	_check(ws.is_observer_mode() and ws.control_mode == "observer", "wide: hub opens autonomous observer in N2 (%s)" % ws.control_mode)
	_check(ws.hub_scene(), "wide: camp detected as hub scene")
	_check(not ws.observer_hud.visible, "wide: expedition observer HUD hidden in autonomous hub")
	_check(not ws.touch_controls.visible, "wide: manual joystick hidden in autonomous hub")
	_check(ws.hint_label.text.contains("Хаб живёт сам"), "wide: autonomous hub hint updated (%s)" % ws.hint_label.text)
	_check(game.view.hub_shell != null and game.view.hub_shell.is_shell_visible(), "wide: UX shell visible over autonomous hub")
	# 2) Переход на floor_001 -> наблюдатель/автономная экспедиция по умолчанию.
	game._on_world_travel_requested("floors/floor_001", "")
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "floor_001" and ws.service.current_room_id() == "room_entrance_hall", "wide: floor_001 opened in entrance hall (%s/%s)" % [ws.current_world_id(), ws.service.current_room_id()])
	_check(ws.is_observer_mode() and ws.control_mode == "observer", "wide: floor opens in observer mode by default (%s)" % ws.control_mode)
	_check(ws.director != null and ws.director.current_status() == "active", "wide: ExpeditionDirector created and active")
	_check(ws.observer_hud.visible and ws.observer_hud.is_visible_in_tree(), "wide: observer HUD visible")
	_check(ws.observer_hud.status_text() == ws.director.decision_summary(), "wide: HUD status mirrors director summary (%s)" % ws.observer_hud.status_text())
	_check(not ws.hint_label.visible, "wide: manual hint hidden in observer")
	_check(not ws.touch_controls.visible, "wide: joystick hidden in observer on desktop")
	_check(ws.observer_hud.pause_button.focus_mode == Control.FOCUS_NONE and ws.observer_hud.pause_button.size.y >= 48.0, "wide: HUD pause button touch-friendly")
	_check(ws.touch_controls.is_touch_enabled() == false, "wide: touch controls disabled on desktop")
	# Тайминг: детерминированный fixed-step по скоростям ×1/×2/×4 через _process.
	var ticks0: int = ws.director.ticks()
	ws._observer_accum = 0.0
	ws._process(0.05)
	var ticks_speed1: int = ws.director.ticks()
	_check(ticks_speed1 - ticks0 == 3, "wide: fixed step 1/60 at speed ×1 (0.05s -> 3 ticks, got %d)" % (ticks_speed1 - ticks0))
	ws.set_observer_speed(2.0)
	ws._observer_accum = 0.0
	ws._process(0.05)
	var ticks_speed2: int = ws.director.ticks()
	_check(ticks_speed2 - ticks_speed1 == 6, "wide: speed ×2 doubles ticks (got %d)" % (ticks_speed2 - ticks_speed1))
	ws.set_observer_speed(4.0)
	ws._observer_accum = 0.0
	ws._process(0.05)
	var ticks_speed4: int = ws.director.ticks()
	_check(ticks_speed4 - ticks_speed2 == 12, "wide: speed ×4 quadruples ticks (capped 12/frame, got %d)" % (ticks_speed4 - ticks_speed2))
	ws.set_observer_speed(1.0)
	_check(not ws.set_observer_speed(3.0), "wide: invalid speed 3 rejected")
	_check(ws.observer_speed() == 1.0, "wide: speed stays 1.0")
	# 3) ИИ двигается сам без ручного ввода (реальные кадры _process).
	var start_pos: Vector2 = ws.service.position()
	var frames := 0
	while ws.service.position().distance_to(start_pos) < 24.0 and frames < 240:
		frames += 1
		await process_frame
	_check(ws.service.position().distance_to(start_pos) >= 24.0, "wide: AI moved without manual input (%.1f -> %.1f, %d frames)" % [start_pos.x, ws.service.position().x, frames])
	_check(ws.world_scene.player_body().position == ws.service.position(), "wide: world body synced with AI domain position")
	_check(ws.world_scene.camera_node().position.is_equal_approx(ws.world_scene.clamped_camera_position(ws.service.position())), "wide: camera follows leader")
	_check(intents.size() >= 1, "wide: intent_decided published to EventBus (%d)" % intents.size())
	if intents.size() >= 1:
		var payload: Dictionary = intents[0]
		_check(String(payload.get("hero_id", "")) != "" and String(payload.get("summary", "")) != "", "wide: intent event carries hero/summary")
		var decision: Dictionary = payload.get("decision", {})
		_check(String(decision.get("reason", "")) != "" and String(decision.get("explanation", "")) != "", "wide: decision explainable (reason/explanation)")
	_check(ws.observer_status_text().length() > 0, "wide: HUD status text non-empty (%s)" % ws.observer_status_text())
	# Ручной ввод (E) в observer ничего не делает.
	_check(ws.request_action().is_empty(), "wide: request_action ignored in observer mode")
	# 4) Пауза наблюдателя: кнопка/клавиша, тики не идут.
	_check(ws.toggle_observer_pause() == true and ws.is_observer_paused(), "wide: observer paused")
	_check(ws.observer_hud.pause_button.text == "Продолжить", "wide: pause caption switches to Продолжить")
	var paused_ticks: int = ws.director.ticks()
	for i in range(6):
		await process_frame
	_check(ws.director.ticks() == paused_ticks, "wide: no simulation ticks while paused (%d vs %d)" % [ws.director.ticks(), paused_ticks])
	game._unhandled_input(_key(KEY_SPACE, true))
	await process_frame
	_check(not ws.is_observer_paused() and ws.observer_hud.pause_button.text == "Пауза", "wide: Space resumes observer (%s)" % ws.observer_hud.pause_button.text)
	var resumed_ticks: int = ws.director.ticks()
	for i in range(6):
		await process_frame
	_check(ws.director.ticks() > resumed_ticks, "wide: ticks resume after unpause")
	# Клавиша P также переключает паузу; F — скорость; G — приоритет.
	game._unhandled_input(_key(KEY_P, true))
	await process_frame
	_check(ws.is_observer_paused(), "wide: P pauses observer")
	game._unhandled_input(_key(KEY_P, true))
	await process_frame
	_check(not ws.is_observer_paused(), "wide: P resumes observer")
	game._unhandled_input(_key(KEY_F, true))
	await process_frame
	_check(ws.observer_speed() == 2.0 and ws.observer_hud.speed_button.text.contains("×2"), "wide: F cycles speed to ×2 (%s)" % ws.observer_hud.speed_button.text)
	game._unhandled_input(_key(KEY_F, true))
	game._unhandled_input(_key(KEY_F, true))
	await process_frame
	_check(ws.observer_speed() == 1.0, "wide: F cycles ×2 -> ×4 -> ×1 (%s)" % str(ws.observer_speed()))
	# 5) Приоритеты: клавиша G/кнопка HUD/API, событие и отображение.
	game._unhandled_input(_key(KEY_G, true))
	await process_frame
	_check(ws.current_priority() == "seek_treasure" and ws.observer_hud.priority_button.text.contains("К сокровищам"), "wide: G cycles priority to seek_treasure (%s)" % ws.observer_hud.priority_button.text)
	_check(priority_events.size() >= 1 and String((priority_events[0] as Dictionary).get("priority", "")) == "seek_treasure", "wide: expedition_priority_changed event published")
	_check(ws.set_priority("reach_goal") and ws.current_priority() == "reach_goal", "wide: set_priority reach_goal")
	_check(not ws.set_priority("nonsense"), "wide: unknown priority rejected")
	ws.observer_hud.priority_button.pressed.emit()
	await process_frame
	_check(ws.current_priority() == "retreat" and ws.observer_hud.priority_button.text.contains("Отступить"), "wide: HUD priority button cycles (%s)" % ws.current_priority())
	ws.set_priority("explore_all")
	# 6) Диалог/панель/бой ставят экспедицию на паузу, после закрытия — продолжение.
	ws.show_dialogue("Проверка паузы")
	_check(ws.dialogue_active(), "wide: dialogue shown")
	_check(not ws.observer_hud.visible, "wide: HUD hidden while dialogue pauses expedition")
	var dialogue_ticks: int = ws.director.ticks()
	ws._observer_accum = 0.0
	ws._process(0.2)
	_check(ws.director.ticks() == dialogue_ticks, "wide: dialogue pauses expedition")
	ws.close_dialogue()
	_check(not ws.dialogue_active(), "wide: dialogue closed")
	_check(ws.observer_hud.visible, "wide: HUD visible again after dialogue closed")
	ws._observer_accum = 0.0
	ws._process(0.05)
	_check(ws.director.ticks() > dialogue_ticks, "wide: expedition resumes after dialogue closed")
	ws.set_world_paused(true)
	_check(not ws.observer_hud.visible, "wide: HUD hidden while world paused (panel/battle)")
	ws.set_world_paused(false)
	_check(ws.observer_hud.visible, "wide: HUD visible again after world unpause")
	# 7) Отзыв отряда: возврат в хаб с сохранением прогресса.
	var withdraw_seen := [false]
	ws.withdraw_requested.connect(func() -> void: withdraw_seen[0] = true)
	ws.observer_hud.withdraw_button.pressed.emit()
	await process_frame
	await process_frame
	_check(withdraw_seen[0], "wide: HUD withdraw button emits withdraw_requested")
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "wide: withdraw returns to camp hub (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and ws.hub_scene(), "wide: returned hub is autonomous in N2")
	_check(FileAccess.file_exists(SAVE_WIDE), "wide: withdraw keeps save file")
	var saved_text := FileAccess.get_file_as_string(SAVE_WIDE)
	_check(saved_text.length() > 0 and saved_text.contains("\"schema_version\""), "wide: save file written on withdraw")
	await _free_game(spawned)

# --- 800x450 compact: тач-кнопки наблюдателя вместо джойстика -----------------------

func _test_compact_touch_hud() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450), SAVE_COMPACT)
	var game = spawned["game"]
	var ws = game.view.world_screen
	var opened: bool = await _open_floor_observer(game)
	_check(opened and ws.is_observer_mode(), "compact: floor_001 observer opened")
	if not opened:
		await _free_game(spawned)
		return
	# Даже при включённом touch платформенном флаге джойстик в observer скрыт.
	ws.enable_touch_controls(true)
	await process_frame
	_check(ws.touch_enabled(), "compact: touch platform flag enabled for test")
	_check(not ws.touch_controls.visible, "compact: manual joystick hidden in observer even with touch enabled")
	_check(ws.observer_hud.visible, "compact: observer HUD visible on touch layout")
	var hud = ws.observer_hud
	for button in [hud.pause_button, hud.speed_button, hud.priority_button, hud.withdraw_button]:
		_check(button.visible and button.focus_mode == Control.FOCUS_NONE, "compact: HUD button visible/no focus (%s)" % button.text)
		_check(button.size.y >= 48.0, "compact: HUD button height >= 48 (%s: %.1f)" % [button.text, button.size.y])
		_check(button.position.x >= 0.0 and button.position.x + button.size.x <= 800.0 + 0.1, "compact: HUD button inside width (%s x=%.1f w=%.1f)" % [button.text, button.position.x, button.size.x])
		_check(button.position.y >= 0.0 and button.position.y + button.size.y <= 450.0 + 0.1, "compact: HUD button inside height (%s y=%.1f h=%.1f)" % [button.text, button.position.y, button.size.y])
	# Двухстрочная адаптивная раскладка HUD на узкой ширине (480x360): кнопки
	# не выходят за экран, приоритет переносится на вторую строку.
	ws.observer_hud.layout(Vector2(480.0, 360.0))
	_check(hud.priority_button.position.y > hud.pause_button.position.y, "compact: narrow HUD wraps priority to second row")
	for button in [hud.pause_button, hud.speed_button, hud.priority_button, hud.withdraw_button]:
		_check(button.position.x >= 0.0 and button.position.x + button.size.x <= 480.0 + 0.1, "compact: narrow HUD button inside width (%s x=%.1f w=%.1f)" % [button.text, button.position.x, button.size.x])
		_check(button.position.y + button.size.y <= 360.0 + 0.1, "compact: narrow HUD button inside height (%s y=%.1f h=%.1f)" % [button.text, button.position.y, button.size.y])
	ws.observer_hud.layout(ws.size)
	# Кнопки работают как тач-управление наблюдателя.
	var ticks_before: int = ws.director.ticks()
	hud.pause_button.pressed.emit()
	await process_frame
	_check(ws.is_observer_paused() and hud.pause_button.text == "Продолжить", "compact: touch pause button works")
	hud.pause_button.pressed.emit()
	await process_frame
	_check(not ws.is_observer_paused(), "compact: touch resume button works")
	hud.speed_button.pressed.emit()
	await process_frame
	_check(ws.observer_speed() == 2.0 and hud.speed_button.text.contains("×2"), "compact: touch speed button cycles (%s)" % hud.speed_button.text)
	hud.priority_button.pressed.emit()
	await process_frame
	_check(ws.current_priority() == "seek_treasure", "compact: touch priority button cycles (%s)" % ws.current_priority())
	# ИИ двигается сам в compact.
	var start_pos: Vector2 = ws.service.position()
	var frames := 0
	while ws.service.position().distance_to(start_pos) < 16.0 and frames < 240:
		frames += 1
		await process_frame
	_check(ws.service.position().distance_to(start_pos) >= 16.0, "compact: AI moves autonomously (%d frames)" % frames)
	# Touch-события по свободной области не управляют героем (джойстика нет).
	_check(not ws.handle_input_event(_touch_event(0, Vector2(79, 374), true)), "compact: touch on former joystick area ignored in observer")
	_check(game.input_adapter.world_axis() == Vector2.ZERO, "compact: manual axis not driven in observer")
	ws.enable_touch_controls(false)
	# Отзыв кнопкой HUD в compact.
	hud.withdraw_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold" and ws.hub_scene(), "compact: touch withdraw returns to autonomous hub (%s)" % ws.current_world_id())
	_check(FileAccess.file_exists(SAVE_COMPACT), "compact: withdraw autosaves")
	await _free_game(spawned)

func _touch_event(index: int, position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	return event
