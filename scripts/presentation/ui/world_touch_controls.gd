extends Control
## WorldTouchControls — виртуальный джойстик (слева) и кнопка действия (справа)
## для touch-управления Android (этап 2A; docs/WORLD_EXPLORATION.md).
## Слой Presentation: не знает домена, транслирует касания в InputAdapter
## (`set_touch_axis`, команда CMD_WORLD_ACTION). Скрыт/неактивен без touch
## (десктоп/headless) — включается платформой или `set_touch_enabled(true)`.
## Multi-touch: джойстик и кнопка отслеживаются по независимым индексам касаний.

const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

signal action_pressed

const JOYSTICK_RADIUS := 56.0
const KNOB_RADIUS := 22.0
const ACTION_RADIUS := 36.0
const EDGE_MARGIN := 20.0
const TOUCH_GRAB_SLOP := 24.0
const DEADZONE := 0.15
const JOYSTICK_BASE_COLOR := Color(0.08, 0.11, 0.16, 0.55)
const JOYSTICK_RING_COLOR := Color(0.55, 0.72, 0.85, 0.75)
const JOYSTICK_KNOB_COLOR := Color(0.65, 0.85, 1.0, 0.85)
const ACTION_BASE_COLOR := Color(0.75, 0.52, 0.2, 0.65)
const ACTION_RING_COLOR := Color(1.0, 0.85, 0.5, 0.85)
const ACTION_LABEL := "Действие"

var input_adapter = null
var touch_enabled := false
var _axis := Vector2.ZERO
var _joystick_center := Vector2(76.0, 374.0)
var _action_center := Vector2(744.0, 394.0)
var _joystick_touch_index := -1
var _action_touch_index := -1
var _knob_offset := Vector2.ZERO
var _label: Label
var _action_presses := 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	_label = Label.new()
	_label.text = ACTION_LABEL
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SMALL)
	_label.add_theme_color_override("font_color", Color(1, 0.96, 0.86))
	add_child(_label)
	_layout_for(Vector2(1280.0, 720.0))

func setup(adapter) -> void:
	if input_adapter != null and not is_same(input_adapter, adapter):
		input_adapter.set_touch_axis(Vector2.ZERO)
	input_adapter = adapter
	reset_state()
	if input_adapter != null:
		input_adapter.set_touch_axis(_axis)

## Полный сброс активных касаний и оси (закрытие мира, повторное открытие, тесты).
func reset_state() -> void:
	_reset_state()
	queue_redraw()

## Включение/выключение touch-управления (платформа/тест). При выключении ось сбрасывается.
func set_touch_enabled(enabled: bool) -> void:
	touch_enabled = enabled
	visible = enabled
	if not enabled:
		_reset_state()
	queue_redraw()

func is_touch_enabled() -> bool:
	return touch_enabled

## Пересчёт позиций по доступной области (вызывается WorldScreen при изменении размера).
func layout(available_size: Vector2) -> void:
	_layout_for(available_size)
	queue_redraw()

func _layout_for(available_size: Vector2) -> void:
	var width := maxf(available_size.x, 400.0)
	var height := maxf(available_size.y, 240.0)
	_joystick_center = Vector2(EDGE_MARGIN + JOYSTICK_RADIUS, height - EDGE_MARGIN - JOYSTICK_RADIUS)
	_action_center = Vector2(width - EDGE_MARGIN - ACTION_RADIUS, height - EDGE_MARGIN - ACTION_RADIUS)
	if _label != null:
		_label.size = Vector2(ACTION_RADIUS * 2.0, ACTION_RADIUS * 2.0)
		_label.position = _action_center - _label.size * 0.5

func joystick_center() -> Vector2:
	return _joystick_center

func joystick_radius() -> float:
	return JOYSTICK_RADIUS

func action_center() -> Vector2:
	return _action_center

func action_radius() -> float:
	return ACTION_RADIUS

func current_axis() -> Vector2:
	return _axis

func action_press_count() -> int:
	return _action_presses

func active_touch_count() -> int:
	var count := 0
	if _joystick_touch_index >= 0:
		count += 1
	if _action_touch_index >= 0:
		count += 1
	return count

## Обработка касаний/перетаскиваний (вызывается WorldScreen и тестами).
## Возвращает true, если событие поглощено touch-управлением.
func handle_touch_event(event: InputEvent) -> bool:
	if not touch_enabled:
		return false
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			return _handle_press(touch.index, touch.position)
		return _handle_release(touch.index)
	if event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if drag.index == _joystick_touch_index and _joystick_touch_index >= 0:
			_update_joystick(drag.position)
			return true
		return false
	return false

func _handle_press(index: int, position: Vector2) -> bool:
	if _joystick_touch_index < 0 and position.distance_to(_joystick_center) <= JOYSTICK_RADIUS + TOUCH_GRAB_SLOP:
		_joystick_touch_index = index
		_update_joystick(position)
		return true
	if _action_touch_index < 0 and position.distance_to(_action_center) <= ACTION_RADIUS + TOUCH_GRAB_SLOP:
		_action_touch_index = index
		_action_presses += 1
		if input_adapter != null:
			input_adapter.send_command(InputAdapter.CMD_WORLD_ACTION, {})
		action_pressed.emit()
		queue_redraw()
		return true
	return false

func _handle_release(index: int) -> bool:
	if index == _joystick_touch_index:
		_joystick_touch_index = -1
		_knob_offset = Vector2.ZERO
		_set_axis(Vector2.ZERO)
		queue_redraw()
		return true
	if index == _action_touch_index:
		_action_touch_index = -1
		queue_redraw()
		return true
	return false

func _update_joystick(position: Vector2) -> void:
	var offset := position - _joystick_center
	if offset.length() > JOYSTICK_RADIUS:
		offset = offset.normalized() * JOYSTICK_RADIUS
	_knob_offset = offset
	var raw := offset / JOYSTICK_RADIUS
	if raw.length() < DEADZONE:
		raw = Vector2.ZERO
	elif raw.length() > 1.0:
		raw = raw.normalized()
	_set_axis(raw)
	queue_redraw()

func _set_axis(value: Vector2) -> void:
	_axis = value
	if input_adapter != null:
		input_adapter.set_touch_axis(value)

func _reset_state() -> void:
	_joystick_touch_index = -1
	_action_touch_index = -1
	_knob_offset = Vector2.ZERO
	_set_axis(Vector2.ZERO)

func _draw() -> void:
	draw_circle(_joystick_center, JOYSTICK_RADIUS, JOYSTICK_BASE_COLOR)
	draw_arc(_joystick_center, JOYSTICK_RADIUS, 0.0, TAU, 40, JOYSTICK_RING_COLOR, 2.0, true)
	draw_circle(_joystick_center + _knob_offset, KNOB_RADIUS, JOYSTICK_KNOB_COLOR)
	draw_circle(_action_center, ACTION_RADIUS, ACTION_BASE_COLOR)
	draw_arc(_action_center, ACTION_RADIUS, 0.0, TAU, 36, ACTION_RING_COLOR, 2.0, true)
