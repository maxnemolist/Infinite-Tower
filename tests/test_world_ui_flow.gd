extends SceneTree
## Этап 2A: сквозной поток UI «меню -> мир (лагерь) -> возврат в меню».
## Реальная main.tscn: кнопка «В лагерь», ScreenStack (main -> world),
## WorldHost (монтирование сцены мира в SubViewport 640×360), пиксельный
## масштаб (wide 1280×720 = x2, compact 800×450 = x1 + letterbox), управление
## WASD/стрелки/E/Esc, взаимодействия, переход между комнатами, touch-джойстик
## и кнопка действия, возврат кнопкой «Назад» и повторное открытие.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const NEW_GAME_SEED := 424242
const TEST_DIR := "user://world_ui_tests"
const WIDE_SAVE := "user://world_ui_tests/wide.json"
const COMPACT_SAVE := "user://world_ui_tests/compact.json"
const LEGACY_SAVE := "user://world_ui_tests/legacy.json"
const INVALID_SCENE := "res://tests/fixtures/world_invalid_scene.tscn"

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
	await _test_wide_flow()
	await _test_compact_touch_flow()
	await _test_legacy_save_world_fallback()
	_cleanup()
	print("\nWorld UI flow tests: %d passed, %d failed" % [_passed, _failed])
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
	# Этап N2: legacy-проверки ручного управления миром/хабом — debug-флаг.
	game.force_manual_world = true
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

func _touch(index: int, position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	return event

func _drag(index: int, position: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = position
	return event

# --- Широкий режим 1280x720: полный сценарий ------------------------------------------

func _test_wide_flow() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), WIDE_SAVE)
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	_check(game.world_toggle_button != null, "wide: world button exists in header")
	if game.world_toggle_button != null:
		_check(game.world_toggle_button.text == "В лагерь", "wide: button caption «В лагерь» (%s)" % game.world_toggle_button.text)
		_check(game.world_toggle_button.tooltip_text.contains("Приют Подножия"), "wide: button tooltip mentions camp")
		_check(game.world_toggle_button.custom_minimum_size.y >= 48.0, "wide: button touch height >= 48")
		_check(game.world_toggle_button.focus_mode == Control.FOCUS_NONE, "wide: button no focus")
		_check(not game.world_toggle_button.disabled, "wide: button enabled outside battle")
		_check(game.world_toggle_button.visible, "wide: button visible")
	var ws = game.view.world_screen
	_check(ws != null, "wide: world screen built")
	_check(not game.view.is_world_visible() and not ws.is_open(), "wide: world hidden initially")
	_check(game.screen_stack.current_id() == "main" and game.screen_stack.size() == 1, "wide: screen stack starts at main")
	_check(game.view.main_screen_node().visible, "wide: main screen visible initially")
	_check(not game.world_host.is_world_active(), "wide: world host inactive initially")
	_check(not game.input_adapter.is_world_active(), "wide: input adapter menu mode initially")
	# События EventBus.
	var events: Array = []
	game.session.event_bus.subscribe("world_room_entered", func(payload: Dictionary) -> void: events.append({"name": "room", "payload": payload}))
	game.session.event_bus.subscribe("world_object_interacted", func(payload: Dictionary) -> void: events.append({"name": "interact", "payload": payload}))
	game.session.event_bus.subscribe("npc_talked", func(payload: Dictionary) -> void: events.append({"name": "npc", "payload": payload}))
	game.session.event_bus.subscribe("world_closed", func(payload: Dictionary) -> void: events.append({"name": "closed", "payload": payload}))
	# Кнопка входа в мир.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(game.view.is_world_visible() and ws.is_open(), "wide: world opened by button")
	_check(not game.view.battle_orders_panel.visible and not game.view.compact_battle_orders_bar.visible, "wide: battle orders UI hidden in world (normal HUD)")
	_check(not game.world_toggle_button.is_visible_in_tree(), "wide: main header hidden while world open (ScreenStack)")
	if not ws.is_open():
		await _free_game(spawned)
		return
	_check(game.screen_stack.current_id() == "world" and game.screen_stack.ids() == PackedStringArray(["main", "world"]), "wide: screen stack main->world (%s)" % str(game.screen_stack.ids()))
	_check(not game.view.main_screen_node().visible, "wide: main screen hidden by stack")
	_check(game.world_host.is_world_active() and game.world_host.current_world_id() == "camp_foothold", "wide: WorldHost shows camp_foothold")
	_check(game.world_host.world_node() == ws.world_scene, "wide: WorldHost holds world scene")
	_check(ws.world_scene != null and ws.world_scene.get_parent() == ws.world_viewport, "wide: world scene mounted in SubViewport")
	_check(ws.world_viewport.get_parent() != null and ws.world_viewport.size == Vector2i(640, 360), "wide: world SubViewport 640x360")
	_check(ws.world_viewport.canvas_item_default_texture_filter == Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST, "wide: SubViewport nearest filter")
	_check(ws.world_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "wide: SubViewport rendering while open")
	_check(ws.applied_scale == 2.0 and ws.viewport_rect.size == Vector2(1280, 720) and ws.viewport_rect.position == Vector2.ZERO, "wide: integer scale x2 fills 1280x720 (scale %.2f, size %s, pos %s)" % [ws.applied_scale, str(ws.viewport_rect.size), str(ws.viewport_rect.position)])
	_check(bool(ws.applied_layout.get("integer_scaled", false)), "wide: integer_scaled layout true")
	# Реальное окно (физический размер != логического при stretch canvas_items).
	ws.set_layout_override(Vector2(800, 450))
	_check(ws.applied_scale == 1.0 and ws.viewport_rect.position == Vector2(128, 72) and ws.viewport_rect.size == Vector2(1024, 576), "wide: real 800x450 window -> logical rect (128,72,1024,576) at x1 (pos %s size %s)" % [str(ws.viewport_rect.position), str(ws.viewport_rect.size)])
	_check(ws.applied_logical_factor.is_equal_approx(Vector2(0.625, 0.625)), "wide: logical factor 0.625 (%s)" % str(ws.applied_logical_factor))
	ws.set_layout_override(Vector2(1920, 1080))
	_check(ws.applied_scale == 3.0 and ws.viewport_rect.position == Vector2.ZERO and ws.viewport_rect.size == Vector2(1280, 720), "wide: real 1920x1080 window -> logical fills 1280x720 at physical x3 (pos %s size %s)" % [str(ws.viewport_rect.position), str(ws.viewport_rect.size)])
	ws.set_layout_override(Vector2.ZERO)
	_check(ws.applied_scale == 2.0 and ws.viewport_rect.size == Vector2(1280, 720), "wide: layout override reset restores x2")
	_check(ws.title_label.text == "Приют Подножия", "wide: location title (%s)" % ws.title_label.text)
	_check(ws.room_label.text == "Площадь Приюта", "wide: room label (%s)" % ws.room_label.text)
	_check(ws.hint_label.text.contains("WASD") and ws.hint_label.text.contains("E — действие") and ws.hint_label.text.contains("Esc"), "wide: keyboard hints (%s)" % ws.hint_label.text)
	_check(not ws.touch_enabled(), "wide: touch controls hidden on desktop/headless")
	_check(ws.world_scene.current_room_id() == "room_camp_center", "wide: world scene in camp center")
	_check(ws.world_scene.player_body().position == Vector2(368, 400), "wide: player at spawn (368,400)")
	_check(ws.world_scene.has_authored_sprite() and ws.world_scene.sprite_animation_name() == "idle", "wide: authored Magnus idle")
	_check(game.input_adapter.is_world_active(), "wide: input adapter world mode")
	_check(_has_event(events, "room", "room_id", "room_camp_center"), "wide: world_room_entered published")
	_check(_has_event(events, "room", "spawn_id", "spawn_entry"), "wide: world_room_entered carries entry spawn_id")
	_check(ws.back_button.visible and ws.back_button.text == "Назад", "wide: back button present")
	# Ввод: клавиатура через роутинг game._unhandled_input (D — движение вправо).
	var start_position: Vector2 = ws.service.position()
	game._unhandled_input(_key(KEY_D, true))
	_check(game.input_adapter.world_axis() == Vector2(1, 0), "wide: D routed to world movement")
	var move_start_ms := Time.get_ticks_msec()
	while ws.service.position().x < start_position.x + 1.0 and Time.get_ticks_msec() - move_start_ms < 5000:
		await process_frame
	var move_elapsed_ms := Time.get_ticks_msec() - move_start_ms
	_check(ws.service.position().x > start_position.x + 1.0, "wide: player moved right by real frames (%.2f -> %.2f, %d ms)" % [start_position.x, ws.service.position().x, move_elapsed_ms])
	_check(ws.world_scene.player_body().position == ws.service.position(), "wide: body synced with domain after movement")
	_check(ws.world_scene.sprite_animation_name() == "walk", "wide: walk animation while moving (%s)" % ws.world_scene.sprite_animation_name())
	game._unhandled_input(_key(KEY_D, false))
	await process_frame
	await process_frame
	_check(ws.world_scene.sprite_animation_name() == "idle", "wide: idle animation after release")
	# В мире S — движение вниз, а не сохранение меню (меню-клавиши не срабатывают).
	var saves_before := 0
	game.session.event_bus.subscribe("save_completed", func(_payload: Dictionary) -> void: saves_before += 1)
	game._unhandled_input(_key(KEY_S, true))
	_check(game.input_adapter.world_axis() == Vector2(0, 1), "wide: S moves down in world (not save)")
	game._unhandled_input(_key(KEY_S, false))
	await process_frame
	_check(saves_before == 0, "wide: menu save shortcut not triggered in world")
	# Взаимодействие у костра: подсказка и реплика по E.
	_check(ws.service.restore_position("room_camp_center", Vector2(360, 234), "right"), "wide: teleport near campfire")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	_check(ws.prompt_text() == "E — Отдохнуть у костра", "wide: interaction prompt near campfire (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	_check(ws.dialogue_panel.visible, "wide: dialogue panel visible after E")
	_check(ws.dialogue_text().contains("Костёр"), "wide: campfire dialogue text (%s)" % ws.dialogue_text())
	_check(ws.service.has_flag("rested_at_campfire"), "wide: campfire flag set in domain")
	_check(_has_event(events, "interact", "object_id", "object_campfire"), "wide: world_object_interacted published")
	# Заблокированный проход и отказ взаимодействия показывают обратную связь в панели реплики.
	ws.handle_move_result({"blocked_exit": "no_such_exit"})
	_check(ws.dialogue_panel.visible and ws.dialogue_text() == "Проход закрыт.", "wide: blocked exit shows default feedback (%s)" % ws.dialogue_text())
	ws.handle_move_result({})
	ws._on_interaction({"ok": false, "reason": "requires_not_met"})
	_check(ws.dialogue_panel.visible and ws.dialogue_text().contains("недоступно"), "wide: requires_not_met shows feedback (%s)" % ws.dialogue_text())
	# Реальный переход комнаты движением: к северному выходу и вверх.
	_check(ws.service.restore_position("room_camp_center", Vector2(344, 60), "up"), "wide: teleport near north exit")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	game._unhandled_input(_key(KEY_UP, true))
	var transitioned := false
	var transition_start_ms := Time.get_ticks_msec()
	while Time.get_ticks_msec() - transition_start_ms < 8000:
		await process_frame
		if ws.service.current_room_id() == "room_gate_path":
			transitioned = true
			break
	game._unhandled_input(_key(KEY_UP, false))
	await process_frame
	_check(transitioned, "wide: walked through exit_north into gate_path")
	_check(ws.world_scene.current_room_id() == "room_gate_path", "wide: world scene rebuilt for gate_path")
	_check(ws.room_label.text == "Тропа к Вратам", "wide: room label updated (%s)" % ws.room_label.text)
	_check(ws.world_scene.player_body().position.distance_to(Vector2(372, 164)) < 4.0, "wide: player arrived near spawn_from_camp (%s)" % str(ws.world_scene.player_body().position))
	_check(_has_event(events, "room", "room_id", "room_gate_path"), "wide: world_room_entered for gate_path")
	_check(_has_event(events, "room", "spawn_id", "spawn_from_camp"), "wide: world_room_entered carries transition spawn_id")
	_check(ws.service.interactable_in_range().get("target_id", "") == "npc_gatekeeper", "wide: gatekeeper in range at spawn (%s)" % str(ws.service.interactable_in_range().get("target_id", "")))
	_check(ws.prompt_text().contains("Поговорить со смотрителем"), "wide: gatekeeper prompt (%s)" % ws.prompt_text())
	game._unhandled_input(_key(KEY_E, true))
	await process_frame
	_check(ws.dialogue_text().contains("Магнус"), "wide: gatekeeper dialogue (%s)" % ws.dialogue_text())
	_check(ws.service.has_flag("met_gatekeeper"), "wide: met_gatekeeper flag")
	_check(_has_event(events, "npc", "id", "npc_gatekeeper"), "wide: npc_talked event published")
	var npc_state: Dictionary = game.session.get_npcs_state()
	_check(npc_state.has("floors/camp_foothold/npcs/npc_gatekeeper") and bool((npc_state["floors/camp_foothold/npcs/npc_gatekeeper"] as Dictionary).get("met", false)), "wide: npcs section updated on gatekeeper talk")
	var saved_position: Vector2 = ws.service.position()
	# Возврат в меню кнопкой «Назад».
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not game.view.is_world_visible() and not ws.is_open(), "wide: world closed by back button")
	_check(game.screen_stack.current_id() == "main" and game.screen_stack.size() == 1, "wide: screen stack back to main")
	_check(game.view.main_screen_node().visible, "wide: main screen visible again")
	_check(not game.world_host.is_world_active() and game.world_host.world_node() == null, "wide: WorldHost hidden/detached")
	_check(ws.world_scene == null and ws.world_viewport.get_child_count() == 0, "wide: world scene freed from SubViewport")
	_check(not game.input_adapter.is_world_active() and game.input_adapter.world_axis() == Vector2.ZERO, "wide: input back to menu mode")
	_check(ws.world_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "wide: SubViewport rendering disabled while closed")
	_check(_has_event(events, "closed", "world_id", "camp_foothold"), "wide: world_closed event")
	# Некорректная сцена мира отклоняется до инстанцирования в рантайм-поток.
	var bad_model_result: Dictionary = game.session.load_world_model("camp_foothold")
	var bad_model: Dictionary = (bad_model_result.get("model", {}) as Dictionary).duplicate(true)
	bad_model["scene_path"] = INVALID_SCENE
	var bad_open: bool = ws.open_world({
		"model": bad_model,
		"input_adapter": game.input_adapter,
		"assets": game.view.assets,
		"world_host": game.world_host,
		"event_bus": game.session.event_bus,
		"hero_view": {},
		"hero_id": "h001",
		"hero_name": "Путник",
	})
	_check(not bad_open and ws.last_error == "world_scene_invalid", "wide: invalid world scene rejected (%s)" % ws.last_error)
	_check(not ws.is_open() and not game.view.is_world_visible() and game.screen_stack.current_id() == "main", "wide: failed open leaves menu state intact")
	_check(not game.input_adapter.is_world_active(), "wide: failed open does not leave world input mode")
	# Меню снова работает: этап 7a — «Хаб» открывает пространственный хаб (мир).
	game.hub_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(game.view.is_world_visible() and ws.is_open(), "wide: menu UI works after leaving world (hub opens spatial hub)")
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(not game.view.is_world_visible(), "wide: spatial hub closes by Escape")
	# Повторное открытие (этап 3): сохранённая в сессии комната/позиция/флаги
	# исследования восстанавливаются; выход по Escape.
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and game.screen_stack.current_id() == "world", "wide: world reopens")
	_check(ws.current_world_id() == "camp_foothold" and ws.service.current_room_id() == "room_gate_path", "wide: reopen restores saved room (%s/%s)" % [ws.current_world_id(), ws.service.current_room_id()])
	_check(ws.service.has_flag("rested_at_campfire") and ws.service.has_flag("met_gatekeeper"), "wide: reopen restores exploration flags")
	_check(ws.service.position().distance_to(saved_position) < 0.01, "wide: reopen restores saved position (%s vs %s)" % [str(ws.service.position()), str(saved_position)])
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(not game.view.is_world_visible() and game.screen_stack.current_id() == "main", "wide: Escape closes world")
	# Кнопка мира недоступна во время боя.
	game.battle_running = true
	game._refresh_controls()
	_check(game.world_toggle_button.disabled, "wide: world button disabled during battle")
	game.battle_running = false
	game._refresh_controls()
	_check(not game.world_toggle_button.disabled, "wide: world button enabled again after battle flag cleared")
	await _free_game(spawned)

func _has_event(events: Array, event_name: String, payload_key: String, payload_value: String) -> bool:
	for raw in events:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		if String(entry.get("name", "")) != event_name:
			continue
		var payload: Variant = entry.get("payload", {})
		if typeof(payload) == TYPE_DICTIONARY and String((payload as Dictionary).get(payload_key, "")) == payload_value:
			return true
	return false

# --- Компактный режим 800x450: масштаб 1 + letterbox + touch ----------------------------

func _test_compact_touch_flow() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450), COMPACT_SAVE)
	var game = spawned["game"]
	var ws = game.view.world_screen
	_check(game.world_toggle_button != null and game.world_toggle_button.visible, "compact: world button visible in header")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open(), "compact: world opened")
	if not ws.is_open():
		await _free_game(spawned)
		return
	_check(ws.view_clip.size == Vector2(800, 450), "compact: view area 800x450 (%s)" % str(ws.view_clip.size))
	_check(ws.applied_scale == 1.0 and ws.viewport_rect.size == Vector2(640, 360), "compact: integer scale x1 with 640x360 world (%s)" % str(ws.viewport_rect.size))
	_check(ws.viewport_rect.position == Vector2(80, 45), "compact: letterbox offset (80,45) (%s)" % str(ws.viewport_rect.position))
	_check(bool(ws.applied_layout.get("integer_scaled", false)), "compact: integer_scaled layout")
	_check(ws.world_viewport.size == Vector2i(640, 360), "compact: SubViewport still 640x360")
	_check(ws.back_button.position.x >= 0.0 and ws.back_button.position.x + ws.back_button.size.x <= 800.0, "compact: back button inside screen")
	_check(ws.hint_label.text.contains("WASD"), "compact: keyboard hint when touch disabled")
	# Включаем touch-управление (как на Android).
	ws.enable_touch_controls(true)
	await process_frame
	_check(ws.touch_enabled() and ws.touch_controls.visible, "compact: touch controls enabled for test")
	_check(ws.hint_label.text.contains("Джойстик") and ws.hint_label.text.contains("кнопка"), "compact: touch hint text (%s)" % ws.hint_label.text)
	var joy_center: Vector2 = ws.touch_controls.joystick_center()
	var action_center: Vector2 = ws.touch_controls.action_center()
	_check(joy_center == Vector2(76, 374), "compact: joystick at bottom-left (%s)" % str(joy_center))
	_check(action_center == Vector2(744, 394), "compact: action button at bottom-right (%s)" % str(action_center))
	_check(joy_center.x >= 0.0 and joy_center.y <= 450.0 and action_center.x <= 800.0 and action_center.y <= 450.0, "compact: touch controls inside screen")
	# Касание джойстика через роутинг game._unhandled_input двигает героя.
	var start_x: float = ws.service.position().x
	game._unhandled_input(_touch(0, joy_center + Vector2(56, 0), true))
	_check(game.input_adapter.world_axis().x > 0.9, "compact: joystick press drives right axis (%s)" % str(game.input_adapter.world_axis()))
	var touch_start_ms := Time.get_ticks_msec()
	while ws.service.position().x < start_x + 1.0 and Time.get_ticks_msec() - touch_start_ms < 5000:
		await process_frame
	var touch_elapsed_ms := Time.get_ticks_msec() - touch_start_ms
	_check(ws.service.position().x > start_x + 1.0, "compact: touch joystick moves player (%.2f -> %.2f, %d ms)" % [start_x, ws.service.position().x, touch_elapsed_ms])
	_check(ws.world_scene.sprite_animation_name() == "walk", "compact: walk animation during touch movement")
	game._unhandled_input(_drag(0, joy_center + Vector2(0, -220)))
	_check(game.input_adapter.world_axis().y < -0.9, "compact: joystick drag up (%s)" % str(game.input_adapter.world_axis()))
	game._unhandled_input(_touch(0, joy_center + Vector2(0, -56), false))
	await process_frame
	_check(game.input_adapter.world_axis() == Vector2.ZERO, "compact: joystick release stops")
	await process_frame
	_check(ws.world_scene.sprite_animation_name() == "idle", "compact: idle after touch release")
	# Кнопка действия (касание) у доски объявлений открывает реплику.
	_check(ws.service.restore_position("room_camp_center", Vector2(452, 264), "right"), "compact: teleport near notice board")
	ws.world_scene.apply_room(ws.service.current_room_model(), ws.service.position())
	await process_frame
	_check(ws.prompt_text() == "Кнопка — Прочитать доску объявлений", "compact: touch prompt caption (%s)" % ws.prompt_text())
	game._unhandled_input(_touch(1, action_center, true))
	await process_frame
	_check(ws.dialogue_panel.visible, "compact: dialogue visible after touch action")
	_check(ws.dialogue_text().contains("записки"), "compact: notice board dialogue (%s)" % ws.dialogue_text())
	_check(ws.service.has_flag("read_notice_board"), "compact: notice board flag set by touch action")
	# Этап 7a: Доска заказов — точка хаба (hub_mission_board): в сольной фазе
	# открывается панель точки с подсказкой «Откроется после этажа 5», мир на паузе.
	_check(game.view.is_hub_visible() and game.hub_selected_location == "hub_mission_board", "compact: notice board opens hub panel for hub_mission_board (%s)" % game.hub_selected_location)
	_check(ws.is_paused(), "compact: world paused while hub panel is open")
	_check(ws.dialogue_text().contains("записки") and game.view.hub_location_desc_label.text.contains("Откроется после этажа 5"), "compact: hub panel shows locked hint (got '%s')" % game.view.hub_location_desc_label.text)
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB)
	await process_frame
	_check(not game.view.is_hub_visible() and not ws.is_paused(), "compact: closing hub panel resumes world on same position")
	game._unhandled_input(_touch(1, action_center, false))
	await process_frame
	_check(ws.dialogue_panel.position.x >= 0.0 and ws.dialogue_panel.position.x + ws.dialogue_panel.size.x <= 800.0, "compact: dialogue panel inside screen horizontally (x %.1f w %.1f)" % [ws.dialogue_panel.position.x, ws.dialogue_panel.size.x])
	_check(ws.dialogue_panel.position.y >= 0.0 and ws.dialogue_panel.position.y + ws.dialogue_panel.size.y <= 450.0, "compact: dialogue panel inside screen vertically (y %.1f h %.1f)" % [ws.dialogue_panel.position.y, ws.dialogue_panel.size.y])
	_check(ws.dialogue_panel.size.x <= 800.0 - 32.0 + 0.1, "compact: dialogue panel respects margins (w %.1f)" % ws.dialogue_panel.size.x)
	# M-3: закрытие мира при удерживаемом касании не оставляет «залипшую» ось.
	game._unhandled_input(_touch(2, joy_center + Vector2(56, 0), true))
	_check(game.input_adapter.world_axis().x > 0.9, "compact: joystick held before close")
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not game.view.is_world_visible(), "compact: closed while touch held")
	_check(game.input_adapter.world_axis() == Vector2.ZERO, "compact: axis cleared on close with active touch")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open(), "compact: reopened after touch-held close")
	_check(game.input_adapter.world_axis() == Vector2.ZERO and ws.touch_controls.active_touch_count() == 0, "compact: no stuck touch after reopen")
	ws.enable_touch_controls(true)
	await process_frame
	var joy_again: Vector2 = ws.touch_controls.joystick_center()
	_check(ws.touch_controls.handle_touch_event(_touch(3, joy_again + Vector2(56, 0), true)), "compact: joystick recaptured after reopen")
	_check(game.input_adapter.world_axis().x > 0.9, "compact: joystick axis works after reopen")
	ws.touch_controls.handle_touch_event(_touch(3, joy_again, false))
	await process_frame
	# Выключение touch возвращает клавишную подсказку.
	ws.enable_touch_controls(false)
	await process_frame
	_check(not ws.touch_enabled() and ws.hint_label.text.contains("WASD"), "compact: touch disabled -> keyboard hint")
	# Возврат в меню.
	ws.back_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not game.view.is_world_visible() and game.screen_stack.current_id() == "main" and game.view.main_screen_node().visible, "compact: closed and main visible")
	await _free_game(spawned)

# --- Legacy-сейв (не-authored герои): мир открывается с fallback-спрайтом -------------------

func _test_legacy_save_world_fallback() -> void:
	_cleanup()
	var heroes: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	var manager = SaveManagerScript.new(LEGACY_SAVE)
	_check(manager.save_game({"heroes": heroes, "reserve": [], "floor": 1, "gold": 100}), "legacy world: save written")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = LEGACY_SAVE
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.force_manual_world = true
	game.upgrade_legacy_save_on_start = false
	viewport.add_child(game)
	await process_frame
	await process_frame
	_check(game.session.heroes.size() == 4 and game.session.reserve.size() == 1 and String((game.session.heroes[0] as Dictionary).get("id", "")) == "h001", "legacy world: five legacy heroes loaded as 4 party + 1 reserve")
	_check(game.world_toggle_button != null and not game.world_toggle_button.disabled, "legacy world: world button enabled")
	game.world_toggle_button.pressed.emit()
	await process_frame
	await process_frame
	var ws = game.view.world_screen
	_check(ws.is_open(), "legacy world: world opens for legacy save (%s)" % String(ws.last_error))
	if ws.is_open():
		_check(not ws.world_scene.has_authored_sprite() and ws.world_scene.uses_fallback_sprite(), "legacy world: fallback sprite used for h001")
		_check(ws.world_scene.has_player_visual(), "legacy world: player visible with fallback sprite")
		_check(ws.world_scene.sprite_frame_size() == Vector2(24, 32), "legacy world: fallback frame 24x32 (%s)" % str(ws.world_scene.sprite_frame_size()))
		_check(ws.world_scene.sprite_animation_name() == "idle", "legacy world: fallback idle playing")
		var start: Vector2 = ws.service.position()
		game._unhandled_input(_key(KEY_D, true))
		var legacy_start_ms := Time.get_ticks_msec()
		while ws.service.position().x < start.x + 0.5 and Time.get_ticks_msec() - legacy_start_ms < 5000:
			await process_frame
		var legacy_elapsed_ms := Time.get_ticks_msec() - legacy_start_ms
		_check(ws.world_scene.sprite_animation_name() == "walk", "legacy world: fallback walk animation while moving")
		game._unhandled_input(_key(KEY_D, false))
		await process_frame
		await process_frame
		_check(ws.service.position().x > start.x + 0.5, "legacy world: player moves with fallback visual (%d ms)" % legacy_elapsed_ms)
		_check(ws.world_scene.sprite_animation_name() == "idle", "legacy world: fallback idle after release")
		ws.back_button.pressed.emit()
		await process_frame
		await process_frame
		_check(not game.view.is_world_visible() and game.screen_stack.current_id() == "main", "legacy world: closes back to menu")
	await _free_game({"viewport": viewport, "game": game})
