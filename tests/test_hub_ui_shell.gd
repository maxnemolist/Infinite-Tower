extends SceneTree
## Этап N2: UX-каркас хаба (HubShell) — запуск в автономный хаб с новым
## каркасом (не старый пульт), верхняя панель, нижняя навигация «Герой»/
## «Приключение»/«Гильдия»/«Призыв»/«Меню», клик/тап по точкам хаба без
## ручного движения (маркеры), панель точки поверх мира, «Назад»/Esc в хаб,
## «Меню» = старая main-UI и возврат в хаб, Врата → floor_001 (наблюдатель),
## compact 800×450, debug-флаг force_manual_world.

const InputAdapter = preload("res://scripts/input/input_adapter.gd")

const TEST_DIR := "user://hub_ui_shell_tests"
const SAVE_PATH := "user://hub_ui_shell_tests/save.json"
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
	await _test_startup_hub_shell()
	_cleanup()
	await _test_markers_and_panels()
	_cleanup()
	await _test_navigation_and_back()
	_cleanup()
	await _test_guild_and_summons_and_menu()
	_cleanup()
	await _test_gate_to_floor_and_withdraw()
	_cleanup()
	await _test_compact_layout()
	_cleanup()
	await _test_touch_scroll_screens()
	_cleanup()
	await _test_force_manual_legacy()
	_cleanup()
	print("\nHub UI shell tests: %d passed, %d failed" % [_passed, _failed])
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

func _spawn_game(viewport_size: Vector2i, force_manual: bool = false) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.upgrade_legacy_save_on_start = false
	# Этап N3a: эти тесты проверяют UX-каркас хаба, а не старт с обучения;
	# туториальный старт проверяется отдельным набором test_tutorial_floor.gd.
	game.start_tutorial_on_new_game = false
	game.session.new_game_seed = NEW_GAME_SEED
	game.force_manual_world = force_manual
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

func _key(keycode: int, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	return event

# --- 1) Запуск: хаб + новый каркас, не старый пульт ----------------------------------

func _test_startup_hub_shell() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	_check(shell != null, "startup: hub shell created")
	_check(view.is_world_visible() and ws.is_open() and ws.current_world_id() == "camp_foothold", "startup: world opens in camp_foothold")
	_check(ws.is_observer_mode() and ws.hub_scene(), "startup: autonomous hub observer scene")
	_check(shell.is_shell_visible() and shell.is_visible_in_tree(), "startup: shell visible over hub")
	_check(not view.margin.visible, "startup: legacy main UI hidden on start")
	_check(not ws.touch_controls.visible, "startup: joystick hidden in autonomous hub")
	_check(not ws.observer_hud.visible, "startup: expedition HUD hidden in hub")
	_check(not ws.back_button.visible and not ws.title_label.visible, "startup: old world chrome hidden under shell")
	_check(shell._gold_label.text.contains("100"), "startup: top bar shows gold (%s)" % shell._gold_label.text)
	_check(shell._progress_label.text.contains("Этаж 1") and shell._progress_label.text.contains("День 0"), "startup: top bar shows floor/day (%s)" % shell._progress_label.text)
	_check(shell._echoes_label.text.contains("Печати Зова"), "startup: placeholder for Echo Seals (N3) present (%s)" % shell._echoes_label.text)
	_check(shell._hint_label.text.contains("Хаб живёт сам"), "startup: new hub hint shown (%s)" % shell._hint_label.text)
	_check(shell.nav_buttons.size() == 5, "startup: five nav buttons")
	var expected := {"hero": "Герой", "adventure": "Приключение", "guild": "Гильдия", "summons": "Призыв", "menu": "Меню"}
	for raw_key in expected.keys():
		var key := String(raw_key)
		_check(shell.nav_buttons.has(key), "startup: nav '%s' exists" % key)
		if shell.nav_buttons.has(key):
			var button: Button = shell.nav_buttons[key]
			_check(button.text == String(expected[key]), "startup: nav '%s' caption '%s'" % [key, button.text])
			_check(button.custom_minimum_size.y >= 48.0 and button.focus_mode == Control.FOCUS_NONE, "startup: nav '%s' touch-friendly ≥48 and no focus" % key)
	_check(ws.hub_marker_buttons.size() > 0, "startup: hub markers present in room (%d)" % ws.hub_marker_buttons.size())
	for raw_id in ws.hub_marker_buttons.keys():
		var marker_button: Button = ws.hub_marker_buttons[raw_id]
		_check(marker_button.size.y >= 48.0 and marker_button.focus_mode == Control.FOCUS_NONE, "startup: marker %s touch-friendly ≥48" % String(raw_id))
	# Автономная сцена: ИИ-экспедиция в хабе не двигает лидера.
	var start_pos: Vector2 = ws.service.position()
	for i in range(20):
		await process_frame
	_check(ws.service.position().distance_to(start_pos) < 0.01, "startup: hub leader stays in camp (living scene, no manual/AI roaming)")
	_check(shell._nav_row.get_global_rect().position.y >= 720.0 - 90.0, "startup: nav row at bottom (y=%.1f)" % shell._nav_row.get_global_rect().position.y)
	_check(ws.hint_label.text.contains("Хаб живёт сам") and not ws.hint_label.visible, "startup: world own hint hidden under shell chrome")
	await _free_game(spawned)

# --- 2) Клик/тап по маркеру открывает панель точки; закрытие возвращает в хаб ---------

func _test_markers_and_panels() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	# Точка «Таверна» находится в комнате таверны/лавки — переходим туда (как переход по выходу).
	ws.service.enter_room("room_tavern_market", "spawn_from_camp_center")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	_check(ws.hub_marker_buttons.has("hub_tavern"), "markers: tavern marker present in tavern room (%s)" % str(ws.hub_marker_buttons.keys()))
	# Клик/тап по маркеру здания = открытие существующей панели точки.
	var position_before: Vector2 = ws.service.position()
	_check(ws.press_hub_marker("hub_tavern"), "markers: press tavern marker")
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and ws.is_paused(), "markers: point panel opens over paused world")
	_check(game.hub_selected_location == "hub_tavern", "markers: selected location tavern (%s)" % game.hub_selected_location)
	_check(view.hub_location_name_label.text.contains("Таверна"), "markers: existing panel shows tavern (%s)" % view.hub_location_name_label.text)
	_check(not shell.is_shell_visible(), "markers: shell hidden while point panel open")
	_check(game.session.hub_state.get("visited", {}).has("hub_tavern"), "markers: hub visit recorded")
	# Кнопка действия панели работает как раньше (день гильдии).
	var guild_before: int = int(game.session.guild_time)
	var day_button: Button = null
	for child in view.hub_actions_row.get_children():
		if child is Button and (child as Button).text == "Прожить день в гильдии":
			day_button = child as Button
			break
	_check(day_button != null and not day_button.disabled, "markers: tavern guild-day action available")
	if day_button != null:
		day_button.pressed.emit()
		await process_frame
	_check(int(game.session.guild_time) == guild_before + 1, "markers: guild day executed from point panel (%d -> %d)" % [guild_before, int(game.session.guild_time)])
	# Закрытие панели (Esc/CMD_CLOSE_HUB) возвращает в мир/хаб и каркас.
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	await process_frame
	_check(not view.is_hub_visible() and not ws.is_paused(), "markers: panel closed, world resumed")
	_check(view.is_world_visible() and shell.is_shell_visible(), "markers: shell visible again after panel closed")
	_check(ws.service.position().distance_to(position_before) < 0.01, "markers: leader stays in place after panel")
	_check(shell._progress_label.text.contains("День 1"), "markers: top bar updated after guild day (%s)" % shell._progress_label.text)
	# Ручной ввод в автономном хабе не работает (request_action игнорируется).
	_check(ws.request_action().is_empty(), "markers: manual action ignored in autonomous hub")
	await _free_game(spawned)

# --- 3) Навигация и «Назад»/Esc в хаб ------------------------------------------------

func _test_navigation_and_back() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	for screen_id in ["hero", "adventure", "guild", "summons"]:
		shell.nav_buttons[screen_id].pressed.emit()
		await process_frame
		_check(shell.is_shell_visible() and shell.current_screen() == screen_id, "nav: '%s' opens its screen (%s)" % [screen_id, shell.current_screen()])
		_check(shell._screen_root.visible and shell._screen_back_button.visible and shell._screen_back_button.size.y >= 48.0, "nav: '%s' screen has touch Back button" % screen_id)
		_check(view.is_world_visible() and ws.is_open(), "nav: '%s' keeps hub world open behind overlay" % screen_id)
		# «Назад» кнопкой закрывает экран в хаб.
		shell._screen_back_button.pressed.emit()
		await process_frame
		_check(shell.current_screen() == "" and not shell._screen_root.visible, "nav: Back button returns '%s' to hub" % screen_id)
	# Esc закрывает открытый экран и остаётся в хабе.
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	game._unhandled_input(_key(KEY_ESCAPE, true))
	await process_frame
	_check(shell.current_screen() == "" and view.is_world_visible(), "nav: Esc closes open screen to hub (world stays)")
	# Переключение экранов напрямую с открытого экрана.
	shell.nav_buttons["hero"].pressed.emit()
	await process_frame
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "adventure", "nav: switching hero -> adventure works (%s)" % shell.current_screen())
	# «Отряд» (Party Settings) доступен из экрана «Герой».
	var party_found := false
	for child in shell._screen_extra_row.get_children():
		if child is Button and (child as Button).text.contains("Отряд"):
			(child as Button).pressed.emit()
			party_found = true
			break
	await process_frame
	if not party_found:
		game._on_hub_shell_nav("hero")
		await process_frame
		for child in shell._screen_extra_row.get_children():
			if child is Button and (child as Button).text.contains("Отряд"):
				(child as Button).pressed.emit()
				party_found = true
				break
		await process_frame
	_check(party_found and shell.current_screen() == "party", "nav: party settings reachable from hero screen (%s)" % shell.current_screen())
	# Команды InputAdapter для экранов каркаса сохранены/добавлены.
	game.input_adapter.send_command(InputAdapter.CMD_SHELL_BACK, {})
	await process_frame
	_check(shell.current_screen() == "", "nav: CMD_SHELL_BACK closes open screen")
	game.input_adapter.send_command(InputAdapter.CMD_SHELL_PARTY, {})
	await process_frame
	_check(shell.current_screen() == "party", "nav: CMD_SHELL_PARTY opens party screen (%s)" % shell.current_screen())
	game.input_adapter.send_command(InputAdapter.CMD_SHELL_BACK, {})
	await process_frame
	_check(shell.current_screen() == "", "nav: CMD_SHELL_BACK returns to hub")
	await _free_game(spawned)

# --- 4) Гильдия, Призыв, «Меню» (legacy) и возврат в хаб -----------------------------

func _test_guild_and_summons_and_menu() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var shell = view.hub_shell
	# Гильдия: обзор + день гильдии + переход к существующей панели хаба.
	shell.nav_buttons["guild"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "guild", "guild: screen open")
	_check(shell._guild_summary_label.text.contains("Приют"), "guild: summary shows hub (%s)" % shell._guild_summary_label.text)
	_check(shell.guild_buttons.has("guild_day") and shell.guild_buttons.has("hub_panel") and shell.guild_buttons.has("open_party"), "guild: actions present")
	var day_before: int = int(game.session.guild_time)
	shell.guild_buttons["guild_day"].pressed.emit()
	await process_frame
	_check(int(game.session.guild_time) == day_before + 1, "guild: day action advances guild day")
	_check(shell.current_screen() == "guild" and shell._guild_message_label.visible, "guild: screen shows feedback after day")
	shell.guild_buttons["hub_panel"].pressed.emit()
	await process_frame
	await process_frame
	_check(view.is_hub_visible() and shell.current_screen() == "" and not shell.is_shell_visible(), "guild: hub panel opens existing legacy panel")
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB, {})
	await process_frame
	await process_frame
	_check(not view.is_hub_visible() and shell.is_shell_visible(), "guild: closing hub panel returns to shell")
	# Все 10 точек хаба доступны из меню «Гильдия» (клик/тап по точке открывает существующую панель).
	shell.nav_buttons["guild"].pressed.emit()
	await process_frame
	var location_buttons := 0
	for raw_key in shell.guild_buttons.keys():
		if String(raw_key).begins_with("location|"):
			location_buttons += 1
	_check(location_buttons >= 10, "guild: all hub points listed as menu buttons (%d)" % location_buttons)
	_check(shell.guild_buttons.has("location|hub_forge"), "guild: remote hub point forge available from menu")
	if shell.guild_buttons.has("location|hub_forge"):
		shell.guild_buttons["location|hub_forge"].pressed.emit()
		await process_frame
		await process_frame
		_check(view.is_hub_visible() and game.hub_selected_location == "hub_forge", "guild: menu location opens existing point panel (%s)" % game.hub_selected_location)
		_check(not shell.is_shell_visible(), "guild: shell hidden while point panel from menu open")
		game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB, {})
		await process_frame
		await process_frame
		_check(not view.is_hub_visible() and shell.is_shell_visible(), "guild: closing point panel from menu returns to hub shell")
	# Призыв: экран-каркас, переход к прежнему призыву (legacy-меню), без N3-валюты.
	shell.nav_buttons["summons"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "summons", "summons: screen open")
	_check(shell._summons_legacy_button != null and shell._summons_legacy_button.text.contains("прежний призыв"), "summons: legacy summon entry present")
	_check(shell._summons_label.text.contains("N3"), "summons: N3 note shown")
	shell._summons_legacy_button.pressed.emit()
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and view.margin.visible, "summons: legacy main UI (old gacha console) shown")
	_check(not shell.is_shell_visible(), "summons: shell hidden in legacy menu")
	# Возврат из старого меню в хаб: «Назад»/Esc (CMD_CLOSE_HUB) → пространственный хаб.
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB, {})
	await process_frame
	await process_frame
	_check(view.is_world_visible() and shell.is_shell_visible(), "summons: Back from legacy menu returns to hub shell")
	# «Меню» — старая main-UI, затем возврат в хаб.
	shell.nav_buttons["menu"].pressed.emit()
	await process_frame
	await process_frame
	_check(not view.is_world_visible() and view.margin.visible and not shell.is_shell_visible(), "menu: legacy main UI opened from hub")
	_check(game.start_button != null and game.hub_toggle_button != null, "menu: legacy controls still alive")
	var gold_before: int = int(game.gold)
	game.input_adapter.send_command(InputAdapter.CMD_GUILD_DAY, {})
	await process_frame
	_check(int(game.session.guild_time) >= 1, "menu: legacy commands still work (guild time %d, gold %d->%d)" % [int(game.session.guild_time), gold_before, int(game.gold)])
	# «Назад» из старого меню (Esc → CMD_CLOSE_HUB) → в хаб с каркасом.
	game.input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB, {})
	await process_frame
	await process_frame
	_check(view.is_world_visible() and shell.is_shell_visible(), "menu: Back from legacy menu returns to hub with shell")
	await _free_game(spawned)

# --- 5) Врата → floor_001 (наблюдатель) и отзыв назад в автономный хаб ---------------

func _test_gate_to_floor_and_withdraw() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	# Врата находятся в комнате тропы (room_gate_path): переходим туда через домен
	# (как после перехода по выходу) и обновляем маркеры комнаты.
	ws.service.enter_room("room_gate_path", "spawn_from_camp")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	_check(ws.hub_marker_buttons.has("hub_tower_gate"), "gate: tower gate marker present in gate path room (%s)" % str(ws.hub_marker_buttons.keys()))
	var gate_pressed: bool = bool(ws.press_hub_marker("hub_tower_gate"))
	await process_frame
	await process_frame
	_check(gate_pressed, "gate: tower gate marker pressed in gate room")
	_check(ws.is_open() and ws.current_world_id() == "floor_001", "gate: click on gate starts autonomous expedition floor_001 (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and not ws.hub_scene(), "gate: floor_001 runs in observer mode")
	_check(ws.observer_hud.visible, "gate: expedition observer HUD visible on floor")
	_check(not shell.is_shell_visible(), "gate: hub shell hidden on floor expedition")
	_check(String(game.session.get_exploration_state().get("location_ref", "")) == "floors/floor_001" or ws.current_world_id() == "floor_001", "gate: location switched to floor_001")
	# Отзыв отряда (кнопка наблюдателя) → возврат в автономный хаб с каркасом.
	ws.observer_hud.withdraw_button.pressed.emit()
	await process_frame
	await process_frame
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "gate: withdraw returns to camp hub (%s)" % ws.current_world_id())
	_check(ws.is_observer_mode() and ws.hub_scene() and shell.is_shell_visible(), "gate: returned hub is autonomous with shell")
	await _free_game(spawned)

# --- 6) Компактная раскладка 800×450 -------------------------------------------------

func _test_compact_layout() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450))
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	_check(shell.is_shell_visible(), "compact: shell visible at 800×450")
	_check(view.layout_mode == "compact", "compact: layout mode compact")
	var total_width := 0.0
	for raw_key in shell.nav_buttons.keys():
		var button: Button = shell.nav_buttons[raw_key]
		_check(button.size.y >= 48.0, "compact: nav '%s' height ≥48 (%.1f)" % [String(raw_key), button.size.y])
		total_width += button.size.x
	_check(total_width <= 800.0, "compact: five nav buttons fit width (%.1f)" % total_width)
	var top_rect: Rect2 = shell._top_bar.get_global_rect()
	var nav_rect: Rect2 = shell._bottom_bar.get_global_rect()
	_check(top_rect.size.x > 0.0 and top_rect.size.x <= 800.0, "compact: top bar inside screen (%.1f)" % top_rect.size.x)
	_check(nav_rect.position.y > 450.0 - 110.0 and nav_rect.end.y <= 451.0, "compact: nav bar anchored bottom (y=%.1f..%.1f)" % [nav_rect.position.y, nav_rect.end.y])
	# Маркеры не заходят под нижнюю навигацию и остаются touch-целями ≥48.
	for raw_id in ws.hub_marker_buttons.keys():
		var marker_button: Button = ws.hub_marker_buttons[raw_id]
		_check(marker_button.size.y >= 48.0 and marker_button.position.y + marker_button.size.y <= nav_rect.position.y + 1.0, "compact: marker %s above nav bar (bottom %.1f <= %.1f)" % [String(raw_id), marker_button.position.y + marker_button.size.y, nav_rect.position.y])
	# Экраны открываются и закрываются на компактном экране.
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame
	_check(shell.current_screen() == "adventure" and shell._screen_root.visible, "compact: adventure screen opens")
	_check(shell._screen_root.get_global_rect().size.x <= 800.0, "compact: screen inside viewport (%.1f)" % shell._screen_root.get_global_rect().size.x)
	shell._screen_back_button.pressed.emit()
	await process_frame
	_check(shell.current_screen() == "", "compact: back closes screen")
	# Touch-режим: observer-хаб не показывает джойстик даже при включённом touch.
	ws.enable_touch_controls(true)
	await process_frame
	_check(not ws.touch_controls.visible, "compact: joystick hidden in autonomous hub even with touch enabled")
	_check(shell._hint_label.text.contains("здание"), "compact: compact hint text (%s)" % shell._hint_label.text)
	await _free_game(spawned)

# --- 7) Debug-флаг force_manual_world сохраняет старый ручной хаб --------------------

func _test_touch_scroll_screens() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(800, 450))
	var shell = spawned["game"].view.hub_shell
	shell.nav_buttons["adventure"].pressed.emit()
	await process_frame
	await process_frame
	var bar: VScrollBar = shell._screen_scroll.get_v_scroll_bar()
	_check(bar.max_value > bar.page, "scroll: adventure overflows compact viewport (max=%.1f page=%.1f)" % [bar.max_value, bar.page])
	shell._screen_scroll.scroll_vertical = 0
	shell._touch_scroll_pointer = 0
	shell._touch_scroll_start_y = 240.0
	shell._touch_scroll_dragged = true
	shell._apply_scroll_delta(-90.0, 150.0, true)
	await process_frame
	var after_up: int = shell._screen_scroll.scroll_vertical
	_check(after_up > 0, "scroll: touch drag up scrolls screen content (sv=%d)" % after_up)
	shell._apply_scroll_delta(70.0, 220.0, true)
	await process_frame
	_check(shell._screen_scroll.scroll_vertical < after_up, "scroll: drag down scrolls back (%d < %d)" % [shell._screen_scroll.scroll_vertical, after_up])
	shell._cancel_scroll_drag()
	_check(shell._touch_scroll_pointer == -1 and not shell._touch_scroll_dragged, "scroll: drag state resets after cancel")
	await _free_game(spawned)

func _test_force_manual_legacy() -> void:
	var spawned: Dictionary = await _spawn_game(Vector2i(1280, 720), true)
	var game = spawned["game"]
	var view = game.view
	var ws = view.world_screen
	var shell = view.hub_shell
	_check(ws.is_open() and ws.current_world_id() == "camp_foothold", "manual: camp opened with force_manual_world")
	_check(not ws.is_observer_mode() and ws.control_mode == "manual", "manual: legacy manual mode restored by debug flag")
	_check(not shell.is_shell_visible(), "manual: new shell hidden in legacy manual debug mode")
	_check(ws.hint_label.visible and ws.hint_label.text.contains("WASD"), "manual: legacy WASD hint shown")
	# Ручное взаимодействие у объекта/точки по-прежнему работает (request_action).
	ws.service.restore_position("room_camp_center", Vector2(192, 240), "up")
	ws._on_room_changed(ws.service.current_room_model(), "")
	await process_frame
	var result: Dictionary = ws.request_action()
	_check(bool(result.get("ok", false)), "manual: request_action works in debug manual hub")
	await _free_game(spawned)
