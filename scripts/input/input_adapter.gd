extends RefCounted

signal command_requested(command: String, payload: Dictionary)

const CMD_START_BATTLE := "start_battle"
const CMD_TOGGLE_PAUSE := "toggle_pause"
const CMD_TOGGLE_SPEED := "toggle_speed"
const CMD_FOCUS_TARGET := "focus_target"
# Этап N4a: боевые приказы отряду (5 типов). Payload: {"order": "<order_id>"}.
# Клавиши по умолчанию не заняты — команды идут от кнопок приказов/тестов.
const CMD_BATTLE_ORDER := "battle_order"
const CMD_GUILD_DAY := "guild_day"
const CMD_SAVE := "save"
const CMD_PRAISE := "praise"
const CMD_REPRIMAND := "reprimand"
const CMD_REST := "rest"
const CMD_BUY_ITEM := "buy_item"
const CMD_SELL_ITEM := "sell_item"
const CMD_TRANSFER_ITEM := "transfer_item"
const CMD_SUMMON := "summon"
const CMD_SUMMON_MULTI := "summon_multi"
const CMD_CLAIM_MISSIONS := "claim_missions"
const CMD_PROMOTE_RESERVE := "promote_reserve"
const CMD_DEMOTE_PARTY := "demote_party"
const CMD_TOGGLE_HUB := "toggle_hub"
const CMD_CLOSE_HUB := "close_hub"
# Этап 7a: legacy-панель хаба (диорама HubLobby) как fallback; основная кнопка
# «Хаб»/H открывает пространственный хаб (мир). Панель также открывается
# взаимодействием с точкой хаба в мире; клавиша P — доступ из меню.
const CMD_HUB_PANEL := "hub_panel"
# Обыватели и ремесленники (этап 38): быстрые действия рабочей точки хаба
# (назначить первого свободного жителя профессии / снять последнего
# назначенного). Контекст точки — выбранная точка хаба; клавиши по умолчанию
# не назначены.
const CMD_HUB_CITIZEN_ASSIGN := "hub_citizen_assign"
const CMD_HUB_CITIZEN_UNASSIGN := "hub_citizen_unassign"
# Мир и исследование (этап 2A): вход в мир из меню и world-команды
# (действие/назад). Движение — аналоговая ось `world_axis()` (клавиши WASD/стрелки
# и touch-джойстик); в меню эти клавиши не участвуют в старых командах.
const CMD_ENTER_WORLD := "enter_world"
const CMD_WORLD_ACTION := "world_action"
const CMD_WORLD_BACK := "world_back"
# Этап N2: UX-каркас хаба (навигация/экраны V2.1). Клавиши по умолчанию не
# заняты (управление — кнопками/тапом); команды доступны для скриптов/тестов.
const CMD_SHELL_HERO := "shell_hero"
const CMD_SHELL_PARTY := "shell_party"
const CMD_SHELL_ADVENTURE := "shell_adventure"
const CMD_SHELL_GUILD := "shell_guild"
const CMD_SHELL_SUMMONS := "shell_summons"
const CMD_SHELL_MENU := "shell_menu"
const CMD_SHELL_BACK := "shell_back"

const WORLD_MOVE_KEYS := {
	KEY_W: "up",
	KEY_UP: "up",
	KEY_S: "down",
	KEY_DOWN: "down",
	KEY_A: "left",
	KEY_LEFT: "left",
	KEY_D: "right",
	KEY_RIGHT: "right",
}
const WORLD_ACTION_KEYS := [KEY_E, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const WORLD_BACK_KEYS := [KEY_ESCAPE, KEY_BACKSPACE]

const DEFAULT_KEY_BINDINGS := {
	KEY_ENTER: CMD_START_BATTLE,
	KEY_SPACE: CMD_TOGGLE_PAUSE,
	KEY_T: CMD_TOGGLE_SPEED,
	KEY_F: CMD_FOCUS_TARGET,
	KEY_G: CMD_GUILD_DAY,
	KEY_S: CMD_SAVE,
	KEY_1: CMD_PRAISE,
	KEY_2: CMD_REPRIMAND,
	KEY_3: CMD_REST,
	KEY_B: CMD_BUY_ITEM,
	KEY_V: CMD_SELL_ITEM,
	KEY_N: CMD_TRANSFER_ITEM,
	KEY_R: CMD_SUMMON,
	KEY_M: CMD_SUMMON_MULTI,
	KEY_C: CMD_CLAIM_MISSIONS,
	KEY_E: CMD_PROMOTE_RESERVE,
	KEY_Q: CMD_DEMOTE_PARTY,
	KEY_H: CMD_TOGGLE_HUB,
	KEY_ESCAPE: CMD_CLOSE_HUB,
	KEY_P: CMD_HUB_PANEL,
	KEY_W: CMD_ENTER_WORLD
}

var key_bindings := {}
# Состояние мира: пока мир активен, меню-клавиши не обрабатываются (см. game.gd),
# а этот адаптер принимает world-клавиши/касания и отдаёт ось движения.
var world_active := false
var _world_axis := Vector2.ZERO
var _world_keys := {}
var _touch_axis := Vector2.ZERO

func _init() -> void:
	key_bindings = DEFAULT_KEY_BINDINGS.duplicate()

func set_world_active(active: bool) -> void:
	world_active = active
	if not active:
		reset_world_state()

func is_world_active() -> bool:
	return world_active

func reset_world_state() -> void:
	_world_keys.clear()
	_touch_axis = Vector2.ZERO
	_world_axis = Vector2.ZERO

## Текущая ось движения мира: клавиши (нормализованные) или аналог touch-джойстика.
func world_axis() -> Vector2:
	return _world_axis

## Аналоговый ввод джойстика ([-1..1] по осям; длина ограничивается 1.0).
func set_touch_axis(axis: Vector2) -> void:
	var value := axis
	if not is_finite(value.x) or not is_finite(value.y):
		value = Vector2.ZERO
	if value.length() > 1.0:
		value = value.normalized()
	_touch_axis = value
	_recompute_world_axis()

## World-клавиши: движение (удержание WASD/стрелок), действие (E/Enter/Space),
## назад (Esc/Backspace). Возвращает true, если событие обработано.
func handle_world_key_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_event: InputEventKey = event
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed:
		return false
	var keycode := key_event.physical_keycode
	if keycode == KEY_NONE:
		keycode = key_event.keycode
	if WORLD_MOVE_KEYS.has(keycode):
		var direction := String(WORLD_MOVE_KEYS[keycode])
		if key_event.pressed and not key_event.echo:
			_world_keys[direction] = true
		elif not key_event.pressed:
			_world_keys.erase(direction)
		_recompute_world_axis()
		return true
	if WORLD_ACTION_KEYS.has(keycode):
		if key_event.pressed and not key_event.echo:
			send_command(CMD_WORLD_ACTION, {})
		return true
	if WORLD_BACK_KEYS.has(keycode):
		if key_event.pressed and not key_event.echo:
			send_command(CMD_WORLD_BACK, {})
		return true
	return false

func _recompute_world_axis() -> void:
	var axis := Vector2.ZERO
	if _touch_axis.length() > 0.0001:
		axis = _touch_axis
	else:
		if _world_keys.has("left"):
			axis.x -= 1.0
		if _world_keys.has("right"):
			axis.x += 1.0
		if _world_keys.has("up"):
			axis.y -= 1.0
		if _world_keys.has("down"):
			axis.y += 1.0
		if axis.length() > 1.0:
			axis = axis.normalized()
	_world_axis = axis

func bind_button(button: BaseButton, command: String, payload: Dictionary = {}) -> void:
	if button == null:
		return
	button.pressed.connect(_on_button_pressed.bind(command, payload))

func bind_key(keycode: int, command: String) -> void:
	if keycode == KEY_NONE:
		return
	if command.is_empty():
		key_bindings.erase(keycode)
		return
	key_bindings[keycode] = command

func send_command(command: String, payload: Dictionary = {}) -> void:
	command_requested.emit(command, payload)

# Converts keyboard presses into commands for the game controller. Returns true when the
# event was consumed (mapped to a command); key releases, echo repeats, modified keys and
# unbound keys are ignored. Physical keycode is preferred so letter shortcuts still work
# on non-Latin keyboard layouts (for example Russian).
func handle_key_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_event: InputEventKey = event
	if not key_event.pressed or key_event.echo:
		return false
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed:
		return false
	var keycode := key_event.physical_keycode
	if keycode == KEY_NONE:
		keycode = key_event.keycode
	if not key_bindings.has(keycode):
		return false
	send_command(String(key_bindings[keycode]), {})
	return true

func _on_button_pressed(command: String, payload: Dictionary) -> void:
	command_requested.emit(command, payload)
