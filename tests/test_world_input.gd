extends SceneTree
## Этап 2A: ввод мира (Windows-клавиатура + Android touch).
## InputAdapter: world-команды (движение/действие/назад), старые команды меню
## не затронуты. WorldTouchControls: виртуальный джойстик и кнопка действия,
## multi-touch, адаптивная раскладка wide/compact, скрыт без touch.

const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const WorldTouchControls = preload("res://scripts/presentation/ui/world_touch_controls.gd")
const PixelScale = preload("res://scripts/presentation/world/pixel_scale.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_adapter_constants()
	_test_adapter_world_keys()
	_test_adapter_menu_unchanged()
	_test_adapter_touch_axis()
	_test_touch_controls_visibility_and_layout()
	_test_touch_joystick()
	_test_touch_action_and_multitouch()
	_test_touch_through_adapter()
	_test_touch_reset_state()
	_test_boundaries()
	print("\nWorld input tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _key(keycode: int, pressed: bool, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	event.echo = echo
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

func _test_adapter_constants() -> void:
	_check(InputAdapter.CMD_ENTER_WORLD == "enter_world", "adapter: CMD_ENTER_WORLD")
	_check(InputAdapter.CMD_WORLD_ACTION == "world_action", "adapter: CMD_WORLD_ACTION")
	_check(InputAdapter.CMD_WORLD_BACK == "world_back", "adapter: CMD_WORLD_BACK")
	_check(String(InputAdapter.DEFAULT_KEY_BINDINGS.get(KEY_W, "")) == "enter_world", "adapter: W bound to enter_world in menu")
	_check(InputAdapter.WORLD_MOVE_KEYS.get(KEY_W, "") == "up" and InputAdapter.WORLD_MOVE_KEYS.get(KEY_UP, "") == "up", "adapter: W/Up move up")
	_check(InputAdapter.WORLD_MOVE_KEYS.get(KEY_S, "") == "down" and InputAdapter.WORLD_MOVE_KEYS.get(KEY_DOWN, "") == "down", "adapter: S/Down move down")
	_check(InputAdapter.WORLD_MOVE_KEYS.get(KEY_A, "") == "left" and InputAdapter.WORLD_MOVE_KEYS.get(KEY_LEFT, "") == "left", "adapter: A/Left move left")
	_check(InputAdapter.WORLD_MOVE_KEYS.get(KEY_D, "") == "right" and InputAdapter.WORLD_MOVE_KEYS.get(KEY_RIGHT, "") == "right", "adapter: D/Right move right")

func _test_adapter_world_keys() -> void:
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	_check(adapter.is_world_active(), "world keys: active state")
	_check(adapter.world_axis() == Vector2.ZERO, "world keys: axis starts zero")
	# WASD + стрелки дают одинаковую ось; отпускание сбрасывает.
	_check(adapter.handle_world_key_event(_key(KEY_W, true)), "world keys: W down consumed")
	_check(adapter.world_axis() == Vector2(0, -1), "world keys: W -> up")
	_check(adapter.handle_world_key_event(_key(KEY_W, false)), "world keys: W up consumed")
	_check(adapter.world_axis() == Vector2.ZERO, "world keys: W release -> zero")
	_check(adapter.handle_world_key_event(_key(KEY_LEFT, true)), "world keys: Left down consumed")
	_check(adapter.world_axis() == Vector2(-1, 0), "world keys: Left -> left")
	# Диагональ нормализуется.
	_check(adapter.handle_world_key_event(_key(KEY_UP, true)), "world keys: Up down consumed")
	var diagonal: Vector2 = adapter.world_axis()
	_check(absf(diagonal.length() - 1.0) < 0.001 and diagonal.x < 0.0 and diagonal.y < 0.0, "world keys: diagonal normalized (%s)" % str(diagonal))
	# Противоположные направления гасятся.
	_check(adapter.handle_world_key_event(_key(KEY_RIGHT, true)), "world keys: Right down consumed")
	_check(absf(adapter.world_axis().x) < 0.001 and adapter.world_axis().y < 0.0, "world keys: Left+Right cancel X")
	_check(adapter.handle_world_key_event(_key(KEY_UP, false)), "world keys: Up up consumed")
	_check(adapter.handle_world_key_event(_key(KEY_LEFT, false)), "world keys: Left up consumed")
	_check(adapter.handle_world_key_event(_key(KEY_RIGHT, false)), "world keys: Right up consumed")
	_check(adapter.world_axis() == Vector2.ZERO, "world keys: all released -> zero")
	# Повтор (echo) не дублирует действие и не ломает ось.
	var commands: Array = []
	adapter.command_requested.connect(func(command: String, payload: Dictionary) -> void: commands.append([command, payload]))
	_check(adapter.handle_world_key_event(_key(KEY_W, true, true)), "world keys: echo W still consumed as key")
	_check(adapter.world_axis() == Vector2.ZERO, "world keys: echo does not press movement")
	_check(adapter.handle_world_key_event(_key(KEY_E, true)), "world keys: E consumed")
	_check(adapter.handle_world_key_event(_key(KEY_E, true, true)), "world keys: echo E consumed but ignored")
	_check(adapter.handle_world_key_event(_key(KEY_E, false)), "world keys: E release consumed")
	_check(adapter.handle_world_key_event(_key(KEY_ENTER, true)), "world keys: Enter action")
	_check(adapter.handle_world_key_event(_key(KEY_KP_ENTER, true)), "world keys: KP Enter action")
	_check(adapter.handle_world_key_event(_key(KEY_SPACE, true)), "world keys: Space action")
	_check(adapter.handle_world_key_event(_key(KEY_ESCAPE, true)), "world keys: Escape back")
	_check(adapter.handle_world_key_event(_key(KEY_BACKSPACE, true)), "world keys: Backspace back")
	_check(commands.size() == 6, "world keys: 4 actions + 2 back emitted (%d)" % commands.size())
	var action_count := 0
	var back_count := 0
	for entry in commands:
		if String(entry[0]) == InputAdapter.CMD_WORLD_ACTION:
			action_count += 1
		elif String(entry[0]) == InputAdapter.CMD_WORLD_BACK:
			back_count += 1
	_check(action_count == 4, "world keys: 4 world_action commands (%d)" % action_count)
	_check(back_count == 2, "world keys: 2 world_back commands (%d)" % back_count)
	# Несвязанные клавиши и модификаторы игнорируются.
	_check(not adapter.handle_world_key_event(_key(KEY_F, true)), "world keys: unbound F ignored")
	_check(not adapter.handle_world_key_event(InputEventMouseButton.new()), "world keys: non-key event ignored")
	var modified := _key(KEY_E, true)
	modified.ctrl_pressed = true
	_check(not adapter.handle_world_key_event(modified), "world keys: Ctrl+E ignored")
	# physical_keycode имеет приоритет (русская раскладка: keycode отличается).
	var layout_key := InputEventKey.new()
	layout_key.physical_keycode = KEY_D
	layout_key.keycode = KEY_C
	layout_key.pressed = true
	_check(adapter.handle_world_key_event(layout_key), "world keys: physical key D works on non-Latin layout")
	_check(adapter.world_axis() == Vector2(1, 0), "world keys: layout-independent right axis")
	# Деактивация мира сбрасывает состояние.
	adapter.set_world_active(false)
	_check(not adapter.is_world_active() and adapter.world_axis() == Vector2.ZERO, "world keys: deactivate resets axis")
	adapter.set_world_active(true)
	_check(adapter.world_axis() == Vector2.ZERO, "world keys: stale keys cleared after reactivation")

func _test_adapter_menu_unchanged() -> void:
	var adapter = InputAdapter.new()
	var commands: Array = []
	adapter.command_requested.connect(func(command: String, _payload: Dictionary) -> void: commands.append(command))
	_check(adapter.handle_key_event(_key(KEY_S, true)), "menu: S still bound")
	_check(adapter.handle_key_event(_key(KEY_E, true)), "menu: E still bound (promote reserve)")
	_check(adapter.handle_key_event(_key(KEY_H, true)), "menu: H hub toggle")
	_check(adapter.handle_key_event(_key(KEY_ESCAPE, true)), "menu: Escape close hub")
	_check(adapter.handle_key_event(_key(KEY_W, true)), "menu: W opens world from menu")
	_check(commands == ["save", "promote_reserve", "toggle_hub", "close_hub", "enter_world"], "menu: commands unchanged + enter_world (%s)" % str(commands))
	# В мировом режиме меню-обработчик не вызывается (game.gd роутит ввод в мир).
	_check(not adapter.handle_world_key_event(_key(KEY_H, true)), "menu: H (hub toggle) is not a world key")
	_check(adapter.handle_world_key_event(_key(KEY_S, true)), "menu: S is movement down in world (not save)")
	adapter.handle_world_key_event(_key(KEY_S, false))
	adapter.reset_world_state()
	_check(adapter.world_axis() == Vector2.ZERO, "menu: S movement released")

func _test_adapter_touch_axis() -> void:
	var adapter = InputAdapter.new()
	adapter.set_touch_axis(Vector2(0.5, 0.0))
	_check(adapter.world_axis() == Vector2(0.5, 0.0), "touch axis: analog value preserved")
	adapter.set_touch_axis(Vector2(3.0, 4.0))
	_check(absf(adapter.world_axis().length() - 1.0) < 0.001, "touch axis: clamped to unit length")
	adapter.set_touch_axis(Vector2(NAN, 0.0))
	_check(adapter.world_axis() == Vector2.ZERO, "touch axis: NaN rejected")
	# Touch-ось приоритетнее клавиш, после сброса возвращаются клавиши.
	adapter.handle_world_key_event(_key(KEY_A, true))
	adapter.set_touch_axis(Vector2(0, 1))
	_check(adapter.world_axis() == Vector2(0, 1), "touch axis: overrides held keys")
	adapter.set_touch_axis(Vector2.ZERO)
	_check(adapter.world_axis() == Vector2(-1, 0), "touch axis: keys resume after release")
	adapter.reset_world_state()
	_check(adapter.world_axis() == Vector2.ZERO, "touch axis: reset clears all")

func _test_touch_controls_visibility_and_layout() -> void:
	var controls = WorldTouchControls.new()
	root.add_child(controls)
	_check(not controls.is_touch_enabled(), "touch: disabled by default (desktop/headless)")
	_check(not controls.handle_touch_event(_touch(0, Vector2(76, 374), true)), "touch: disabled ignores events")
	controls.set_touch_enabled(true)
	_check(controls.is_touch_enabled() and controls.visible, "touch: enabled and visible")
	controls.layout(Vector2(1280, 720))
	_check(controls.joystick_center() == Vector2(76, 644), "touch wide: joystick bottom-left (%s)" % str(controls.joystick_center()))
	_check(controls.action_center() == Vector2(1224, 664), "touch wide: action bottom-right (%s)" % str(controls.action_center()))
	check_touch_bounds(controls, Vector2(1280, 720), "wide")
	controls.layout(Vector2(800, 450))
	_check(controls.joystick_center() == Vector2(76, 374), "touch compact: joystick bottom-left (%s)" % str(controls.joystick_center()))
	_check(controls.action_center() == Vector2(744, 394), "touch compact: action bottom-right (%s)" % str(controls.action_center()))
	check_touch_bounds(controls, Vector2(800, 450), "compact")
	controls.set_touch_enabled(false)
	_check(not controls.visible, "touch: hidden when disabled")
	controls.queue_free()

func check_touch_bounds(controls, available: Vector2, label: String) -> void:
	var joy_pos: Vector2 = controls.joystick_center()
	var action_pos: Vector2 = controls.action_center()
	var joy_r: float = controls.joystick_radius()
	var action_r: float = controls.action_radius()
	_check(joy_pos.x - joy_r >= 0.0 and joy_pos.y + joy_r <= available.y, "touch %s: joystick inside screen" % label)
	_check(action_pos.x + action_r <= available.x and action_pos.y + action_r <= available.y, "touch %s: action inside screen" % label)
	_check(joy_pos.distance_to(action_pos) > joy_r + action_r + 8.0, "touch %s: joystick and action do not overlap" % label)

func _test_touch_joystick() -> void:
	var adapter = InputAdapter.new()
	var controls = WorldTouchControls.new()
	root.add_child(controls)
	controls.setup(adapter)
	controls.set_touch_enabled(true)
	controls.layout(Vector2(1280, 720))
	var center: Vector2 = controls.joystick_center()
	# Касание в центре → мёртвая зона.
	_check(controls.handle_touch_event(_touch(0, center, true)), "joystick: touch inside base claimed")
	_check(adapter.world_axis() == Vector2.ZERO, "joystick: center is deadzone")
	_check(controls.active_touch_count() == 1, "joystick: touch tracked")
	# Перетаскивание вправо → ось вправо.
	_check(controls.handle_touch_event(_drag(0, center + Vector2(40, 0))), "joystick: drag handled")
	_check(absf(adapter.world_axis().x - 40.0 / 56.0) < 0.001 and absf(adapter.world_axis().y) < 0.001, "joystick: analog axis right (%.3f)" % adapter.world_axis().x)
	# Перетаскивание за предел радиуса → клампится к 1.
	_check(controls.handle_touch_event(_drag(0, center + Vector2(0, -200))), "joystick: far drag handled")
	_check(adapter.world_axis() == Vector2(0, -1), "joystick: clamped to radius (%s)" % str(adapter.world_axis()))
	_check(controls.handle_touch_event(_drag(0, center + Vector2(-4, 0))), "joystick: drag inside deadzone handled")
	_check(adapter.world_axis() == Vector2.ZERO, "joystick: small offset falls into deadzone")
	# Чужой индекс игнорируется.
	_check(not controls.handle_touch_event(_drag(5, center + Vector2(30, 0))), "joystick: foreign drag index ignored")
	# Отпускание → ось 0.
	_check(controls.handle_touch_event(_touch(0, center + Vector2(30, 0), false)), "joystick: release handled")
	_check(adapter.world_axis() == Vector2.ZERO and controls.active_touch_count() == 0, "joystick: release resets axis")
	_check(not controls.handle_touch_event(_touch(3, Vector2(640, 20), true)), "joystick: touch far from controls ignored")
	# Внешнее касание сброса/выключения обнуляет ось.
	controls.handle_touch_event(_touch(0, center + Vector2(40, 0), true))
	controls.set_touch_enabled(false)
	_check(adapter.world_axis() == Vector2.ZERO, "joystick: disabling resets axis")
	controls.queue_free()

func _test_touch_action_and_multitouch() -> void:
	var adapter = InputAdapter.new()
	var controls = WorldTouchControls.new()
	root.add_child(controls)
	controls.setup(adapter)
	controls.set_touch_enabled(true)
	controls.layout(Vector2(800, 450))
	var commands: Array = []
	adapter.command_requested.connect(func(command: String, _payload: Dictionary) -> void: commands.append(command))
	var joy_center: Vector2 = controls.joystick_center()
	var action_center: Vector2 = controls.action_center()
	# Multi-touch: палец 0 на джойстике, палец 1 на кнопке действия.
	_check(controls.handle_touch_event(_touch(0, joy_center + Vector2(0, -50), true)), "multitouch: joystick press")
	_check(controls.handle_touch_event(_touch(1, action_center, true)), "multitouch: action press")
	_check(controls.action_press_count() == 1 and commands == ["world_action"], "multitouch: action command emitted once")
	_check(controls.active_touch_count() == 2, "multitouch: two active touches")
	_check(adapter.world_axis() == Vector2(0, -50.0 / 56.0), "multitouch: joystick axis kept while action held")
	# Повторное касание кнопки другим пальцем не срабатывает, пока первый удерживается.
	_check(not controls.handle_touch_event(_touch(2, action_center, true)), "multitouch: second action finger ignored")
	_check(controls.action_press_count() == 1, "multitouch: no duplicate action while held")
	# Отпускание кнопки, затем новое нажатие — новое действие.
	_check(controls.handle_touch_event(_touch(1, action_center, false)), "multitouch: action release")
	_check(controls.active_touch_count() == 1, "multitouch: joystick still active")
	_check(controls.handle_touch_event(_touch(1, action_center, true)), "multitouch: action press again")
	_check(controls.action_press_count() == 2 and commands.size() == 2, "multitouch: second action command")
	_check(controls.handle_touch_event(_touch(1, action_center, false)), "multitouch: action release again")
	_check(controls.handle_touch_event(_touch(0, joy_center, false)), "multitouch: joystick release")
	_check(controls.active_touch_count() == 0 and adapter.world_axis() == Vector2.ZERO, "multitouch: all released")
	# Касание рядом с кнопкой (slop) тоже активирует действие.
	_check(controls.handle_touch_event(_touch(3, action_center + Vector2(30, 0), true)), "action: slop area press")
	_check(controls.action_press_count() == 3, "action: slop press counted")
	controls.handle_touch_event(_touch(3, action_center, false))
	controls.queue_free()

func _test_touch_through_adapter() -> void:
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controls = WorldTouchControls.new()
	root.add_child(controls)
	controls.setup(adapter)
	controls.set_touch_enabled(true)
	controls.layout(Vector2(1280, 720))
	var center: Vector2 = controls.joystick_center()
	controls.handle_touch_event(_touch(0, center + Vector2(56, 0), true))
	_check(adapter.world_axis() == Vector2(1, 0), "integration: touch joystick drives InputAdapter axis")
	# Клавиатура и touch согласованы: отпустили touch → клавиши снова работают.
	controls.handle_touch_event(_touch(0, center, false))
	adapter.handle_world_key_event(_key(KEY_D, true))
	_check(adapter.world_axis() == Vector2(1, 0), "integration: keyboard resumes after touch release")
	adapter.handle_world_key_event(_key(KEY_D, false))
	_check(adapter.world_axis() == Vector2.ZERO, "integration: zero after release")
	controls.queue_free()

func _test_touch_reset_state() -> void:
	# M-3: сброс касаний (закрытие мира) не оставляет «залипшую» ось; джойстик снова захватывается.
	var adapter = InputAdapter.new()
	adapter.set_world_active(true)
	var controls = WorldTouchControls.new()
	root.add_child(controls)
	controls.setup(adapter)
	controls.set_touch_enabled(true)
	controls.layout(Vector2(800, 450))
	var center: Vector2 = controls.joystick_center()
	controls.handle_touch_event(_touch(0, center + Vector2(56, 0), true))
	_check(adapter.world_axis().x > 0.9 and controls.active_touch_count() == 1, "reset: joystick held")
	controls.reset_state()
	_check(adapter.world_axis() == Vector2.ZERO, "reset: axis cleared")
	_check(controls.active_touch_count() == 0, "reset: active touches cleared")
	_check(controls.handle_touch_event(_touch(0, center + Vector2(-56, 0), true)), "reset: joystick can be grabbed again with same index")
	_check(adapter.world_axis().x < -0.9, "reset: new axis applied")
	controls.handle_touch_event(_touch(0, center, false))
	_check(adapter.world_axis() == Vector2.ZERO, "reset: released after re-grab")
	# setup() с новым адаптером сбрасывает предыдущее удержание и не переносит ось.
	controls.handle_touch_event(_touch(1, center + Vector2(0, -56), true))
	_check(adapter.world_axis().y < -0.9, "reset: joystick held before re-setup")
	var fresh_adapter = InputAdapter.new()
	controls.setup(fresh_adapter)
	_check(fresh_adapter.world_axis() == Vector2.ZERO and controls.active_touch_count() == 0, "reset: setup resets state and does not leak axis")
	_check(adapter.world_axis() == Vector2.ZERO, "reset: old adapter axis cleared on reset")
	controls.queue_free()

func _test_boundaries() -> void:
	var controls_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/world_touch_controls.gd")
	_check(controls_source.contains("extends Control"), "boundary: touch controls is Control")
	for forbidden in ["ExplorationService", "GameSession", "ContentRegistry", "FileAccess", "TileMapLayer"]:
		_check(not controls_source.contains(forbidden), "boundary: touch controls free of %s" % forbidden)
	var adapter_source := FileAccess.get_file_as_string("res://scripts/input/input_adapter.gd")
	_check(adapter_source.contains("extends RefCounted"), "boundary: input adapter RefCounted")
	for forbidden2 in ["ExplorationService", "ContentRegistry", "FileAccess", "TileMapLayer", "CharacterBody2D"]:
		_check(not adapter_source.contains(forbidden2), "boundary: input adapter free of %s" % forbidden2)
	_check(PixelScale.WORLD_WIDTH == 640, "boundary: pixel scale world width constant")
